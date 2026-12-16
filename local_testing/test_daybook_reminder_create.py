#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""daybook/reminder-create.f: daybook.reminder.create's reminder.

The suite drives the operation's create over an automation owner on a RAM
filesystem with explicit clock values, as the owner's own suite does.
Each request is a map of the six operands.  It checks the reminder the
operands describe (its title, zone, repeat, first date and time and its
action), the answer { schedule, revision }, the same request again under
the same key, the same key with another request, a calendar the
automations do not serve, the zone left empty for the automations'
default, and each operand refused with its reason: a date or time that is
not one, a repeat by another name, an empty title or key, a zone that is
not a POSIX zone, a reminder that would never come due, and an unset
clock.
"""

from __future__ import annotations

import calendar
from datetime import datetime, timezone

import pytest

from native_forth import NativeForth
from test_daybook_automation_store import RAM_VFS

OK, INVALID, NOT_FOUND, FAILED = 0, 1, 2, 10
REMINDER = 1
ONCE, DAILY, WEEKLY = 0, 1, 2


def ms(*fields: int) -> int:
    return calendar.timegm(datetime(*fields, tzinfo=timezone.utc).timetuple()) * 1000


def local(*fields: int) -> int:
    """Local seconds: a local date and time encoded as if it were UTC."""

    return calendar.timegm(datetime(*fields, tzinfo=timezone.utc).timetuple())


NOW = ms(2026, 10, 10, 12)

PRELUDE = RAM_VFS + r"""
CREATE OW-RAW DBAO-SIZE 7 + ALLOT  OW-RAW 7 + -8 AND CONSTANT OW
CREATE CAL 32 ALLOT  CAL 32 7 FILL
CREATE OTHER 32 ALLOT  OTHER 32 8 FILL
CREATE RA-RAW CV-SIZE 7 + ALLOT  RA-RAW 7 + -8 AND CONSTANT RA
CREATE RR-RAW CV-SIZE 7 + ALLOT  RR-RAW 7 + -8 AND CONSTANT RR
CREATE REF-RAW RREF-SIZE 7 + ALLOT  REF-RAW 7 + -8 AND CONSTANT REF
CREATE RIDX 32 ALLOT
RA CV-INIT  RR CV-INIT  DBRC-SETUP
: O-WIPE  ( -- )
    T-PATH T-RM
    OW DBAO-STORE _DBAS.REPL VREPL-STAGE$ T-RM
    OW DBAO-STORE _DBAS.REPL VREPL-BACKUP$ T-RM
    OW DBAO-STORE _DBAS.REPL VREPL-MARKER$ T-RM ;
\ An open owner over no file, whose automations start schedules in UTC.
: O-FRESH  ( -- )
    OW DBAO-VALID? IF OW DBAO-CLOSE DROP THEN
    T-OPS-RESET OW DBAO-SIZE 0 FILL TV-PLACE T-PATH OW DBAO-INIT DROP O-WIPE
    OW DBAO-OPEN DROP ;
\ The six operands, the calendar CAL-ID's reference and the rest as texts.
VARIABLE A-SLOT
: A-TEXT  ( a u key-a key-u -- ) A-SLOT @ RA CV-MAP-SLOT! THROW CV-STRING! THROW 1 A-SLOT +! ;
: A-BEGIN  ( cal-id -- )
    RA CV-FREE 6 RA CV-MAP! THROW 0 A-SLOT !
    REF RREF-INIT REF RREF.ID RID-SIZE MOVE
    S" calendar" 0 RA CV-MAP-SLOT! THROW REF SWAP IRES-RREF! THROW 1 A-SLOT ! ;
\ Creates the request A-BEGIN and the texts made, into RR, at NOW.
: CREATE.  ( now -- )
    >R RA CAL R> OW RR DBRC-CREATE . ;
\ The schedule the answer names: its identity from the answer's hex.
: ANSWER-RID  ( -- rid )
    S" schedule" RR CV-MAP-FIND DUP CV-DATA@ SWAP CV-LEN@ RIDX FMT-HEX-DECODE DROP RIDX ;
: REV.  ( -- ) S" revision" RR CV-MAP-FIND CV-DATA@ . ;
: SCHED  ( -- schedule ) ANSWER-RID OW DBAO-FIND ;
: SCHED.  ( -- )
    SCHED DUP DBAS-S.ACTION @ . DUP DBAS-S.REVISION @ .
    DUP DBAS-S.RULE DBREC.FREQ @ . DUP DBAS-S.RULE DBREC.WEEKDAYS @ .
    DUP DBAS-S.RULE DBREC.START @ . DBAS-S.NEXT-UTC @ . ;
: TITLE$  ( -- a u ) SCHED DBAS-S.TITLE DBAS-FIELD$ ;
: ZONE$  ( -- a u ) SCHED DBAS-S.ZONE DBAS-FIELD$ ;
: COUNT.  ( -- ) OW DBAO-STORE DBAS-SCHEDULE-COUNT@ . ;
"""

SUITE = NativeForth(("tui/applets/daybook/reminder-create.f",),
                    prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def run(forth, lines: list[str], max_steps: int = 8_000_000_000) -> str:
    output = forth.run(lines, max_steps).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return output.replace("\r", "")


def numbers(text: str) -> list[list[int]]:
    return [[int(token) for token in line.split()] for line in text.split("\n") if line.strip()]


def request(when: str = "2026-10-11 09:00", zone: str = "UTC0", repeat: str = "daily",
            title: str = "Water the plants", key: str = "water-1", calendar: str = "CAL") -> str:
    """A definition that builds one request; the strings are compiled so
    each keeps its own bytes."""

    return (f': T-REQ  {calendar} A-BEGIN S" {when}" S" when" A-TEXT S" {zone}" S" zone" A-TEXT '
            f'S" {repeat}" S" repeat" A-TEXT S" {title}" S" title" A-TEXT '
            f'S" {key}" S" create_key" A-TEXT ; T-REQ')


def test_a_reminder_from_its_operands(forth):
    """The operands make one reminder: its title, zone, daily repeat from its
    first date and time, which comes due next, and the answer names it at
    revision 1.  The same request under the same key answers it again."""

    out = run(forth, [
        "O-FRESH",
        request(),
        f"{NOW} CREATE. CR",
        "SCHED. REV. CR",
        "TITLE$ TYPE CR",
        "ZONE$ TYPE CR",
        f"{NOW} CREATE. COUNT. SCHED DBAS-S.REVISION @ . CR",
    ])
    lines = out.strip().split("\n")
    assert numbers(lines[0]) == [[OK]]
    start = local(2026, 10, 11, 9)
    assert numbers(lines[1]) == [[REMINDER, 1, DAILY, 0, start, start, 1]]
    assert lines[2] == "Water the plants"
    assert lines[3] == "UTC0"
    assert numbers(lines[4]) == [[OK, 1, 1]]


def test_the_same_key_with_another_request_is_refused(forth):
    out = run(forth, [
        "O-FRESH", request(), f"{NOW} CREATE. CR",
        request(title="Feed the cat"), f"{NOW} CREATE. COUNT. CR",
        "DBRC-REASON$ TYPE CR",
    ])
    lines = out.strip().split("\n")
    assert numbers(lines[0]) == [[OK]]
    assert numbers(lines[1]) == [[FAILED, 1]]
    assert lines[2] == "The create key made another reminder"


def test_another_calendar_is_not_these_automations(forth):
    out = run(forth, [
        "O-FRESH", request(calendar="OTHER"), f"{NOW} CREATE. COUNT. CR",
        "DBRC-REASON$ TYPE CR",
    ])
    lines = out.strip().split("\n")
    assert numbers(lines[0]) == [[NOT_FOUND, 0]]
    assert lines[1] == "The calendar is not the one these automations serve"


def test_an_empty_zone_is_the_automations_default_and_weekdays_repeat(forth):
    """With the zone left empty the reminder takes the zone the automations
    start schedules in; weekdays repeat Monday to Friday; a T may join the
    date and the time."""

    out = run(forth, [
        "O-FRESH",
        ': T-ZONE  S" CET-1" OW DBAO-DEFAULT-ZONE! . ; T-ZONE CR',
        request(when="2026-10-12T07:30", zone="", repeat="weekdays", key="w"),
        f"{NOW} CREATE. CR",
        "SCHED. CR",
        "ZONE$ TYPE CR",
    ])
    lines = out.strip().split("\n")
    assert numbers(lines[0]) == [[OK]]
    assert numbers(lines[1]) == [[OK]]
    start = local(2026, 10, 12, 7, 30)
    action, revision, freq, weekdays, got_start, next_utc = numbers(lines[2])[0]
    assert (action, revision, freq, weekdays, got_start) == (REMINDER, 1, WEEKLY, 62, start)
    assert next_utc == start - 3600  # 07:30 at UTC+1
    assert lines[3] == "CET-1"


@pytest.mark.parametrize(("operands", "status", "reason"), [
    ({"when": "2026-13-01 09:00"}, INVALID, "When is YYYY-MM-DD HH:MM"),
    ({"when": "09:00"}, INVALID, "When is YYYY-MM-DD HH:MM"),
    ({"when": "2026-10-11 9:00 "}, INVALID, "When is YYYY-MM-DD HH:MM"),
    ({"when": "2026-10-11_09:00"}, INVALID, "When is YYYY-MM-DD HH:MM"),
    ({"repeat": "hourly"}, INVALID, "Repeat is once, daily, weekdays, weekly, monthly or yearly"),
    ({"title": ""}, INVALID, "The title is empty or too long"),
    ({"key": ""}, INVALID, "The create key is empty"),
    ({"zone": "Not a zone!"}, INVALID, "The zone is not a POSIX zone"),
    ({"when": "2026-10-09 09:00", "repeat": "once"}, INVALID,
     "The reminder would never come due"),
])
def test_each_operand_is_refused_with_its_reason(forth, operands, status, reason):
    out = run(forth, [
        "O-FRESH", request(**operands), f"{NOW} CREATE. COUNT. CR", "DBRC-REASON$ TYPE CR",
    ])
    lines = out.strip().split("\n")
    assert numbers(lines[0]) == [[status, 0]]
    assert lines[1] == reason


def test_an_unset_clock_creates_nothing(forth):
    out = run(forth, [
        "O-FRESH", request(), "DBAO-CLOCK-UNSET CREATE. COUNT. CR", "DBRC-REASON$ TYPE CR",
    ])
    lines = out.strip().split("\n")
    assert numbers(lines[0]) == [[FAILED, 0]]
    assert lines[1] == "The clock is not set"


def test_the_operation_s_schemas(forth):
    """The input is a map of the six operands, each required; the answer a
    map of the schedule's identity and revision."""

    out = run(forth, [
        "DBRC-IN-SCHEMA CS.FIELD-N @ . DBRC-OUT-SCHEMA CS.FIELD-N @ . CR",
        ': T-KEYS  DBRC-IN-SCHEMA CS.FIELDS @ 6 0 DO DUP I CS-FIELD-SIZE * + '
        'DUP CSF.KEY-A @ SWAP CSF.KEY-U @ TYPE SPACE LOOP DROP ; T-KEYS CR',
    ])
    lines = out.strip().split("\n")
    assert numbers(lines[0]) == [[6, 2]]
    assert lines[1].split() == ["calendar", "when", "zone", "repeat", "title", "create_key"]
