#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Daybook's use of Desk's system time zone (utils/system-tz.f).

Verifies on the native simulator:
1. Daybook's "today" (_DB-NOW-DAY) follows the system time zone across UTC
   date boundaries (west of UTC, east of UTC, and DST), and handles an unset
   clock (0 with negative offset) cleanly without underflowing or trapping.
2. A fresh Daybook automation store (_DBAS-FRESH) seeds its default zone
   from the system time zone, which DBAV-DEFAULT-ZONE$ and
   daybook.reminder.create inherit when a request leaves zone empty.
3. Daybook's own default-zone override (DBAO-DEFAULT-ZONE!) persists across
   reopens even when the system time zone changes, and per-automation zones
   stay independent.
4. Reading [desk.clock] time-zone from a real MP64FS settings disk through
   DSET-APPLY drives both _DB-NOW-DAY and a fresh Daybook automation store.
"""

from __future__ import annotations

import calendar
from datetime import datetime, timezone
from pathlib import Path

import pytest

from diskutil import FTYPE_TEXT, MP64FS
from native_forth import NativeForth
from simulator.platform import create_address_space
from simulator.runtime import MegaForthRuntime
from simulator.storage import HostedStorageService
from test_daybook_automation_store import RAM_VFS
from test_textarea import MEGAPAD_ROOT
from toolchain.image.closure import dependency_order

ROOT = Path(__file__).resolve().parents[1]
SYSTEM_TOML = (ROOT / "akashic/tui/applets/desk/system.toml").read_text(encoding="utf-8")


def epoch_s(*fields: int) -> int:
    return calendar.timegm(datetime(*fields, tzinfo=timezone.utc).timetuple())


def epoch_ms(*fields: int) -> int:
    return epoch_s(*fields) * 1000


PRELUDE = RAM_VFS + r"""
CREATE OW-RAW DBAO-SIZE 7 + ALLOT  OW-RAW 7 + -8 AND CONSTANT OW
CREATE CAL 32 ALLOT  CAL 32 7 FILL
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
: O-OPEN-FRESH  ( -- )
    OW DBAO-VALID? IF OW DBAO-CLOSE DROP THEN
    T-OPS-RESET OW DBAO-SIZE 0 FILL TV-PLACE T-PATH OW DBAO-INIT DROP O-WIPE
    OW DBAO-OPEN DROP ;
: O-REOPEN  ( -- )
    OW DBAO-VALID? IF OW DBAO-CLOSE DROP THEN
    T-OPS-RESET OW DBAO-SIZE 0 FILL TV-PLACE T-PATH OW DBAO-INIT DROP
    OW DBAO-OPEN DROP ;
: H-ZONE.  ( -- ) OW DBAO-STORE DBAS-HEADER DBAS-H.ZONE DBAS-FIELD$ TYPE CR ;
VARIABLE A-SLOT
: A-TEXT  ( a u key-a key-u -- ) A-SLOT @ RA CV-MAP-SLOT! THROW CV-STRING! THROW 1 A-SLOT +! ;
: A-BEGIN  ( -- )
    RA CV-FREE 6 RA CV-MAP! THROW 0 A-SLOT !
    CAL REF RREF-INIT REF RREF.ID RID-SIZE MOVE
    S" calendar" 0 RA CV-MAP-SLOT! THROW REF SWAP IRES-RREF! THROW 1 A-SLOT ! ;
: CREATE-REM.  ( now -- )
    >R RA CAL R> OW RR DBRC-CREATE . CR ;
: CREATED-ZONE.  ( -- )
    S" schedule" RR CV-MAP-FIND DUP CV-DATA@ SWAP CV-LEN@ RIDX FMT-HEX-DECODE DROP
    RIDX OW DBAO-FIND DBAS-S.ZONE DBAS-FIELD$ TYPE CR ;
"""


def _build_req(when: str, zone: str, key: str) -> str:
    """Compile one request definition so every S\" literal keeps its own bytes."""
    return (
        f': T-REQ  A-BEGIN S" {when}" S" when" A-TEXT S" {zone}" S" zone" A-TEXT '
        f'S" once" S" repeat" A-TEXT S" Check mail" S" title" A-TEXT '
        f'S" {key}" S" create_key" A-TEXT ; T-REQ'
    )

SUITE = NativeForth(
    ("tui/applets/daybook/daybook.f",),
    prelude=tuple(PRELUDE.strip().splitlines()),
)


@pytest.fixture(scope="module")
def machine():
    return SUITE.shared()


def run_lines(machine, lines: list[str]) -> list[str]:
    out = machine.run(lines, 100_000_000).decode("latin-1")
    assert "??" not in out, out[-2000:]
    return [line.strip() for line in out.replace("\r", "").split("\n") if line.strip()]


def test_daybook_now_day_follows_system_time_zone(machine) -> None:
    """_DB-NOW-DAY reports the calendar date in the system time zone."""
    # 2026-12-16 02:00:00 UTC is still 2026-12-15 in EST (-5h),
    # already 2026-12-16 in UTC and JST (+9h).
    machine.runtime.rtc.set_epoch_ms(epoch_ms(2026, 12, 16, 2, 0))
    lines = run_lines(machine, [
        "SYSTZ-RESET _DB-NOW-DAY . CR",
        'S" EST5EDT,M3.2.0,M11.1.0" SYSTZ-SET . _DB-NOW-DAY . CR',
        'S" JST-9" SYSTZ-SET . _DB-NOW-DAY . CR',
    ])
    assert int(lines[0]) == epoch_s(2026, 12, 16)
    assert lines[1] == f"0 {epoch_s(2026, 12, 15)}"
    assert lines[2] == f"0 {epoch_s(2026, 12, 16)}"

    # 2026-07-15 20:00:00 UTC is 2026-07-16 05:00 in JST (+9h) and
    # 2026-07-15 16:00 in EDT (-4h, daylight saving active).
    machine.runtime.rtc.set_epoch_ms(epoch_ms(2026, 7, 15, 20, 0))
    lines = run_lines(machine, [
        'S" EST5EDT,M3.2.0,M11.1.0" SYSTZ-SET . _DB-NOW-DAY . CR',
        'S" JST-9" SYSTZ-SET . _DB-NOW-DAY . CR',
    ])
    assert lines[0] == f"0 {epoch_s(2026, 7, 15)}"
    assert lines[1] == f"0 {epoch_s(2026, 7, 16)}"

    # Clock at 0 with negative offset falls back cleanly to 0 (1970-01-01).
    machine.runtime.rtc.set_epoch_ms(0)
    lines = run_lines(machine, [
        'S" EST5" SYSTZ-SET . _DB-NOW-DAY . CR',
        "SYSTZ-RESET",
    ])
    assert lines[0] == "0 0"


def test_fresh_store_and_reminder_inherit_system_zone_while_overrides_persist(machine) -> None:
    """A fresh automation store starts in Desk's system time zone; Daybook's
    explicit default-zone override persists on disk when the system zone later
    changes; and a per-reminder zone overrides both."""
    now = epoch_ms(2026, 10, 10, 12, 0)
    lines = run_lines(machine, [
        'S" EST5EDT,M3.2.0,M11.1.0" SYSTZ-SET DROP',
        "O-OPEN-FRESH H-ZONE.",
        # Empty zone operand inherits the fresh store's seeded system zone.
        _build_req("2026-10-12 09:00", "", "k1"),
        f"{now} CREATE-REM.",
        "CREATED-ZONE.",
        # Explicit per-reminder zone overrides the store default.
        _build_req("2026-10-12 09:00", "UTC0", "k2"),
        f"{now} CREATE-REM.",
        "CREATED-ZONE.",
        # Daybook's own default-zone override persists on disk.
        ': T-DZ  S" CET-1CEST,M3.5.0,M10.5.0/3" OW DBAO-DEFAULT-ZONE! . CR ; T-DZ',
        "H-ZONE.",
        # System time zone moves to Tokyo, then store reopens from disk:
        # Daybook's persisted override stays in force.
        'S" JST-9" SYSTZ-SET DROP',
        "O-REOPEN H-ZONE.",
        # A brand-new store on an empty disk picks up the new system zone.
        "O-OPEN-FRESH H-ZONE.",
        "SYSTZ-RESET",
    ])
    assert lines == [
        "EST5EDT,M3.2.0,M11.1.0",
        "0",
        "EST5EDT,M3.2.0,M11.1.0",
        "0",
        "UTC0",
        "0",
        "CET-1CEST,M3.5.0,M10.5.0/3",
        "CET-1CEST,M3.5.0,M10.5.0/3",
        "JST-9",
    ]


def test_settings_disk_time_zone_drives_daybook_end_to_end() -> None:
    """[desk.clock] time-zone in system.toml on a real MP64FS settings disk
    sets utils/system-tz.f via DSET-APPLY, which directly drives Daybook's
    _DB-NOW-DAY and fresh automation store default zone."""
    fs = MP64FS(total_sectors=64)
    fs.format()
    configured = SYSTEM_TOML.replace(
        'time-zone = ""\n', 'time-zone = "EST5EDT,M3.2.0,M11.1.0"\n'
    )
    fs.inject_file("system.toml", configured.encode(), ftype=FTYPE_TEXT)

    runtime = MegaForthRuntime(
        memory=create_address_space(external_size=128 << 20),
        execution_backend="native",
        settings_storage=HostedStorageService(bytes(fs.img), write_protected=True),
    )
    runtime.evaluate((MEGAPAD_ROOT / "kdos.f").read_bytes(), source_name="kdos.f")
    runtime.evaluate(b"ENTER-USERLAND", source_name="init")
    roots = ("tui/desk-system-settings.f", "tui/applets/daybook/daybook.f")
    for module in dependency_order(ROOT / "akashic", roots):
        text = (ROOT / "akashic" / module).read_text()
        text = "\n".join(
            line for line in text.splitlines()
            if not line.strip().startswith(("REQUIRE ", "PROVIDED "))
        )
        runtime.evaluate(text.encode(), source_name=module, step_budget=40_000_000)
    runtime.drain_uart_output()

    # 2026-12-16 02:00:00 UTC -> 2026-12-15 in EST5EDT.
    runtime.rtc.set_epoch_ms(epoch_ms(2026, 12, 16, 2, 0))
    runtime.evaluate(
        b"DSET-APPLY DSET-TIME-ZONE-VALID @ _DB-NOW-DAY",
        source_name="apply-check",
        step_budget=40_000_000,
    )
    valid, today = runtime.main_context.data.snapshot()
    runtime.main_context.data.clear()
    assert valid != 0
    assert today == epoch_s(2026, 12, 15)

    runtime.evaluate(
        b"CREATE _T-VW DBAV-SIZE 7 + ALLOT _T-VW 7 + -8 AND CONSTANT _TVW "
        b"0 _TVW DBAV-INIT _TVW DBAV-DEFAULT-ZONE$",
        source_name="view-zone",
        step_budget=40_000_000,
    )
    addr, length = runtime.main_context.data.snapshot()
    runtime.main_context.data.clear()
    assert runtime.memory.read_bytes(addr, length).decode() == "EST5EDT,M3.2.0,M11.1.0"
