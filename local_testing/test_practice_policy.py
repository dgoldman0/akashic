#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A Practice's policy record, its two slots and the development Practice.

runtime/practice-policy.f and runtime/vfs-practice-policy.f run in the
native simulator over a RAM filesystem, with the development Practice's
policy read from its description (runtime/practice-enroll.f).  The suite
checks that the development Practice's policy holds the Agent's operations
and presets exactly as Desk's closed catalog and access policy had them,
with its relations, its rows leaving each result bound to its owner; that a
row's bound only narrows the owner's; that a policy with scripts holds their
entries, the
rows each holder holds, one operation in two rows for two holders, and the
triggers, and that a script's rows digest names its rows and triggers by
content, not by index; that PPOL-VALID? refuses each way a record can break
a rule, a script's, a member's and a trigger's among them; that a builder
refuses what a record may not hold; and that the store accepts only the
slot whose record the head's digest names, writes the other slot under the
next generation and refuses a damaged or substituted record.  Enrollment's
writes are test_practice_enroll.py's.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth
from test_daybook_automation_store import RAM_VFS
from toolchain.image.desk import DEVELOPMENT_POLICY_FORTH
from toolchain.image.forth import _forth_byte_buffer

# Statuses: PPOL-S-*, PPOLVFS-S-*.
P_OK, P_INVALID, P_NOMEM = range(3)
S_OK, S_INVALID, S_NONE, S_MISSING, S_IO, S_NOMEM = range(6)

# The selectors of the Agent's four presets.
CHAT, READ, ASSIST, BURROW = 1, 2, 3, 4

# Capability effects (interop/capability.f).
OBSERVE, NAVIGATE, MUTATE, PERSIST, DESTRUCTIVE, EXTERNAL = 1, 2, 4, 8, 16, 32
ANY = (1 << 63) - 1

# The Agent's operations as Desk's closed catalog held them, in its order:
# component, operation, effects, and the presets that include it.  Their
# result bounds are their owners' to state (CAP.MAX-RESULT), so no row
# narrows one.
RAB = (READ, ASSIST, BURROW)
AB = (ASSIST, BURROW)
OPERATIONS = (
    ("org.akashic.daybook", "daybook.agenda.markdown", OBSERVE, RAB),
    ("org.akashic.daybook", "daybook.source", OBSERVE, RAB),
    ("org.akashic.pad", "pad.document.active", OBSERVE, RAB),
    ("org.akashic.pad", "pad.document.text", OBSERVE, RAB),
    ("org.akashic.fexplorer", "fexplorer.resource.selected", OBSERVE, RAB),
    ("org.akashic.fexplorer", "fexplorer.preview.text", OBSERVE, RAB),
    ("org.akashic.grid", "grid.cell.selected", OBSERVE, RAB),
    ("org.akashic.grid", "grid.workbook.csv", OBSERVE, RAB),
    ("org.akashic.grid", "grid.source", OBSERVE, RAB),
    ("org.akashic.streams", "streams.connector.query", OBSERVE, RAB),
    ("org.akashic.streams", "streams.connector.read", OBSERVE, RAB),
    ("org.akashic.daybook", "daybook.task.capture", MUTATE | PERSIST, AB),
    ("org.akashic.pad", "pad.document.open", NAVIGATE, AB),
    ("org.akashic.fexplorer", "fexplorer.resource.reveal", NAVIGATE, AB),
    ("org.akashic.grid", "grid.cell.set-selected", MUTATE, AB),
    ("org.akashic.grid", "grid.workbook.save", PERSIST, AB),
    ("org.akashic.library.applet", "library.status", OBSERVE, RAB),
    ("org.akashic.library.applet", "library.document.create", MUTATE | PERSIST, AB),
    ("org.akashic.library.applet", "library.collection.create", MUTATE | PERSIST, AB),
    ("org.akashic.streams", "streams.burrow.create", MUTATE, (BURROW,)),
    ("org.akashic.streams", "streams.burrow.status", OBSERVE, RAB),
    ("org.akashic.streams", "streams.burrow.start", MUTATE, (BURROW,)),
    ("org.akashic.streams", "streams.burrow.stop", MUTATE, (BURROW,)),
    ("org.akashic.sandbox", "org.akashic.sandbox/test", OBSERVE, AB),
    ("org.akashic.sandbox", "org.akashic.sandbox/install", PERSIST, (ASSIST,)),
    ("org.akashic.sandbox", "org.akashic.sandbox/invoke", OBSERVE, (ASSIST,)),
)
# Each preset: id, label, flags, effects, disposition, tool budget,
# disclosure budget; every one keeps 12 history items in 4096 bytes for
# 600000 ms with no memory or token budget.
CHANGE = OBSERVE | NAVIGATE | MUTATE | PERSIST
PRESETS = (
    (CHAT, "desk.chat-only", "Chat only", 1, 0, 1, 0, 8192),
    (READ, "desk.practice-read", "Practice read only", 3, OBSERVE, 1, 4, 32768),
    (ASSIST, "desk.practice-assist", "Practice assist", 7, CHANGE, 3, 8, 49152),
    (BURROW, "desk.practice-library-burrow", "Practice Library Burrow", 7, CHANGE,
     3, 12, 49152),
)

# A Practice with two scripts.  File follows the feed of the inbox, a
# place binding, for added and removed members, and creates notes; Tidy
# creates notes and reads them through the row Practice read holds too.
# Operation 0 is the feed, 1 the create, 2 the read; the members are
# Practice read's of 2, then File's of 0 and 1, then Tidy's of 1 and 2.
RUNNER = """
[[practice.resident]]
component = "org.akashic.practice.scripts"
roles = ["notice"]

[practice.dispatch]
sources = ["org.akashic.practice.scripts"]

[[practice.dispatch.handler]]
action = "practice.script.run"
component = "org.akashic.practice.scripts"

[[practice.lend]]
service = "org.akashic.practice.scripts-view"
component = "org.akashic.practice.scripts"
"""
SCRIPTED = """[practice]
agent = "org.akashic.agent"
""" + RUNNER + """
[[practice.binding]]
name = "inbox"
label = "Inbox"
volume = "tv"
folder = "/inbox"
access = "writable"

[[practice.binding]]
name = "notes"
label = "Notes"
volume = "tv"
folder = "/notes"
access = "writable"

[[practice.preset]]
selector = "practice-read"
id = "desk.read"
label = "Read"
flags = ["chat-history", "context-observe"]
effects = ["observe"]
disposition = "read-only"
history-items = 4
history-bytes = 1024
time-ms = 60000
memory = "any"
tokens = 2048
tools = 2
disclosure = 4096

[[practice.script]]
name = "file"
label = "File new captures"
engine = "native"
code = "org.test.script"
steps = 4
calls = 3
changes = 1
time-ms = 60000
disclosure = 65536
backlog = 16

[[practice.script.trigger]]
feed = "test.inbox.changes"
component = "org.test.owner"
binding = "inbox"
kinds = ["added", "removed"]

[[practice.script]]
name = "tidy"
label = "Tidy the notes"
engine = "native"
code = "org.test.script"
steps = 2
calls = 1
changes = 1
time-ms = 1000
disclosure = 4096
backlog = 4
run-now = true

[[practice.operation]]
component = "org.test.owner"
operation = "test.inbox.changes"
effects = ["observe"]
result = "any"
scripts = ["file"]

[[practice.operation.scope]]
key = "place"
bindings = ["inbox"]

[[practice.operation]]
component = "org.test.owner"
operation = "test.note.create"
effects = ["mutate", "persist"]
result = "any"
scripts = ["file", "tidy"]

[[practice.operation.scope]]
key = "place"
bindings = ["notes"]

[[practice.operation]]
component = "org.test.owner"
operation = "test.note.read"
effects = ["observe"]
result = "any"
presets = ["practice-read"]
scripts = ["tidy"]
scope = "any"
"""

PRELUDE = RAM_VFS + DEVELOPMENT_POLICY_FORTH + _forth_byte_buffer("SCRIPTED", SCRIPTED) + r"""
\ The scripts' code: a step that answers nothing, registered as the
\ module of a script registers its step.
: T-STEP  ( input -- output status ) DROP 0 0 ;
: T-CODE$  ( -- a u ) S" org.test.script" ;
T-CODE$ 1 ' T-STEP PSCRIPT-REGISTER
VARIABLE R  VARIABLE RU
CREATE C-RAW 65543 ALLOT  C-RAW 7 + -8 AND CONSTANT C
CREATE PIN 32 ALLOT  CREATE PIN2 32 ALLOT
CREATE PS-RAW PRECVFS-SIZE 7 + ALLOT  PS-RAW 7 + -8 AND CONSTANT PS
CREATE PB-RAW PPB-SIZE 7 + ALLOT  PB-RAW 7 + -8 AND CONSTANT PB
CREATE PF-RAW AGENT-ACCESS-PROFILE-SIZE 7 + ALLOT  PF-RAW 7 + -8 AND CONSTANT PF
CREATE HS-RAW PHEADVFS-SIZE 7 + ALLOT  HS-RAW 7 + -8 AND CONSTANT HS
CREATE HD-RAW PHEAD-SIZE 7 + ALLOT  HD-RAW 7 + -8 AND CONSTANT HD
\ The development policy in R and RU, after freeing what they held.
: T-FREE  ( -- ) R @ PPOL-FREE 0 R ! 0 RU ! ;
: T-DEV  ( -- status )
    T-FREE _dev-policy SWAP DUP R ! DUP IF PPOL-SIZE@ THEN RU ! ;
\ The policy a description reads into, in R and RU.
: T-POLICY  ( a u -- status )
    T-FREE PENROLL-READ >R PBND-FREE PMAN-FREE DUP R ! DUP IF PPOL-SIZE@ THEN RU ! R> ;
: T-SCRIPTED  ( -- status ) SCRIPTED SCRIPTED-u T-POLICY ;
: T-COUNTS  ( -- ) 10 0 DO I R @ PPOL-COUNT . LOOP CR ;
\ A copy of it in C, to break.
: T-COPY  ( -- ) R @ C RU @ MOVE ;
: C-VALID  ( -- ) C RU @ PPOL-VALID? . ;
: C-OP  ( index -- entry ) PPOL-OPERATIONS C PPOL-ENTRY ;
: C-PRESET  ( index -- entry ) PPOL-PRESETS C PPOL-ENTRY ;
: C-MEMBER  ( index -- entry ) PPOL-MEMBERS C PPOL-ENTRY ;
: C-SCOPE  ( index -- entry ) PPOL-SCOPES C PPOL-ENTRY ;
: C-SCRIPT  ( index -- entry ) PPOL-SCRIPTS C PPOL-ENTRY ;
: C-TRIGGER  ( index -- entry ) PPOL-TRIGGERS C PPOL-ENTRY ;
: C-NTH  ( index table -- entry ) C PPOL-ENTRY ;
: C-COUNT  ( table -- a ) 8 * C 24 + + ;
: T-STR  ( field record -- ) PPOL-STR TYPE ;
\ Every operation: component, id, effects, flags, bound; then each
\ preset's operations, by index.
: T-OPS  ( -- )
    PPOL-OPERATIONS R @ PPOL-COUNT 0 ?DO
        I PPOL-OPERATIONS R @ PPOL-ENTRY
        DUP PPOL-OP.COMPONENT R @ T-STR SPACE
        DUP PPOL-OP.ID R @ T-STR SPACE
        DUP PPOL-OP.EFFECTS @ . DUP PPOL-OP.FLAGS @ . PPOL-OP.MAX-RESULT @ . CR
    LOOP ;
: T-MATRIX  ( -- )
    5 1 DO
        I . PPOL-OPERATIONS R @ PPOL-COUNT 0 ?DO
            J I R @ PPOL-INCLUDES? IF I . THEN
        LOOP CR
    LOOP ;
: T-PRESET  ( selector -- )
    R @ PPOL-PRESET-FIND DUP 0= IF . CR EXIT THEN
    R @ PF PPOL-PRESET>PROFILE
    PF AAP.PRESET @ . PF AAP-ID$ TYPE SPACE PF AAP-LABEL$ TYPE SPACE
    PF AAP.FLAGS @ . PF AAP.EFFECTS @ . PF AAP.DISPOSITION @ .
    PF AAP.TOOL-BUDGET @ . PF AAP.DISCLOSURE-BUDGET @ .
    PF AAP.HISTORY-ITEMS @ . PF AAP.HISTORY-BYTES @ . PF AAP.TIME-BUDGET-MS @ .
    PF AAP.MEMORY-BUDGET @ . PF AAP.TOKEN-BUDGET @ . PF AAP-VALID? . CR ;
\ The relations: principal, lends, publishers, sources, handlers.
: T-RELATIONS  ( -- )
    R @ PPOL-PRINCIPAL$ TYPE CR
    PPOL-LENDS R @ PPOL-COUNT 0 ?DO
        I PPOL-LENDS R @ PPOL-ENTRY
        DUP PPOL-LEND.SERVICE R @ T-STR SPACE PPOL-LEND.COMPONENT R @ T-STR CR
    LOOP
    PPOL-PUBLISHERS R @ PPOL-COUNT 0 ?DO
        I PPOL-PUBLISHERS R @ PPOL-ENTRY
        DUP PPOL-PUB.OWNER R @ T-STR SPACE
        PPOL-PUB.COMPONENT R @ T-STR CR
    LOOP
    PPOL-SOURCES R @ PPOL-COUNT 0 ?DO
        I PPOL-SOURCES R @ PPOL-ENTRY PPOL-SOURCE.COMPONENT R @ T-STR CR
    LOOP
    PPOL-HANDLERS R @ PPOL-COUNT 0 ?DO
        I PPOL-HANDLERS R @ PPOL-ENTRY
        DUP PPOL-HANDLER.ACTION @ . PPOL-HANDLER.COMPONENT R @ T-STR CR
    LOOP ;
\ Each script: name, label, code, engine, version, flags and budgets;
\ each member: kind, holder, operation; each trigger: script, operation,
\ binding and kind.
: T-SCRIPTS  ( -- )
    PPOL-SCRIPTS R @ PPOL-COUNT 0 ?DO
        I PPOL-SCRIPTS R @ PPOL-ENTRY
        DUP PPOL-SCRIPT.NAME R @ T-STR SPACE DUP PPOL-SCRIPT.LABEL R @ T-STR SPACE
        DUP PPOL-SCRIPT.CODE R @ T-STR SPACE
        DUP PPOL-SCRIPT.ENGINE @ . DUP PPOL-SCRIPT.VERSION @ . DUP PPOL-SCRIPT.FLAGS @ .
        DUP PPOL-SCRIPT.STEPS @ . DUP PPOL-SCRIPT.CALLS @ . DUP PPOL-SCRIPT.CHANGES @ .
        DUP PPOL-SCRIPT.TIME-MS @ . DUP PPOL-SCRIPT.DISCLOSURE @ .
        PPOL-SCRIPT.BACKLOG @ . CR
    LOOP ;
: T-MEMBERS  ( -- )
    PPOL-MEMBERS R @ PPOL-COUNT 0 ?DO
        I PPOL-MEMBERS R @ PPOL-ENTRY
        DUP PPOL-MEMBER.KIND @ . DUP PPOL-MEMBER.HOLDER @ . PPOL-MEMBER.OPERATION @ .
    LOOP CR ;
: T-TRIGGERS  ( -- )
    PPOL-TRIGGERS R @ PPOL-COUNT 0 ?DO
        I PPOL-TRIGGERS R @ PPOL-ENTRY
        DUP PPOL-TRIGGER.SCRIPT @ . DUP PPOL-TRIGGER.OPERATION @ .
        DUP PPOL-TRIGGER.BINDING R @ T-STR SPACE PPOL-TRIGGER.KIND R @ T-STR CR
    LOOP ;
\ Script N, then the operations it holds, by index.
: T-HELD  ( n -- )
    DUP . PPOL-OPERATIONS R @ PPOL-COUNT 0 ?DO DUP I R @ PPOL-HOLDS? IF I . THEN LOOP DROP CR ;
\ A script's rows digest, the first 8 bytes as a number, and the policy
\ kept in RK for comparing, its size in RKU.
CREATE DG 32 ALLOT
VARIABLE RK  VARIABLE RKU
: T-ROWS  ( index -- ) R @ DG PPOL-SCRIPT-ROWS-DIGEST DG @ . ;
: T-KEEP  ( -- ) RK @ PPOL-FREE R @ RK ! RU @ RKU ! 0 R ! 0 RU ! ;
: T-SAME  ( i j -- ) >R R @ R> RK @ PPOL-SCRIPTS-SAME? . ;
: P-PATH-A  ( -- a u ) S" /practice-policy-a.bin" ;
: P-PATH-B  ( -- a u ) S" /practice-policy-b.bin" ;
: H-PATH-A  ( -- a u ) S" /practice-head-a.bin" ;
: H-PATH-B  ( -- a u ) S" /practice-head-b.bin" ;
: T-CLEAN  ( -- )
    P-PATH-A T-RM P-PATH-B T-RM H-PATH-A T-RM H-PATH-B T-RM ;
: P-INIT  ( place -- status ) PS PPOLVFS-INIT ;
\ A slot's generation, or 0 when it is not there.
: P-GEN  ( a u -- n )
    2DUP T-THERE? 0= IF 2DROP 0 EXIT THEN
    VFS-FF-READ TV @ VFS-OPEN? THROW
    TBUF 32 2 PICK VFS-READ-EXACT THROW VFS-CLOSE TBUF 16 + @ ;
\ Builders that a check runs, whose strings stay where they are.
\ An operation no holder holds.
: T-B-UNHELD  ( -- )
    PB PPB-INIT S" c" S" a.b" CAP-E-OBSERVE PPOL-OBSERVE-FLAGS 8 PB PPB-OPERATION+ . .
    0 PB PPB-REACH-ANY PB PPB-BUILD . . . PB PPB-FREE ;
\ A script and a feed it holds, then a trigger of it with the same
\ binding and kind twice.
: T-B-SCRIPT  ( n -- )
    PB PPB-INIT
    S" c" S" a.feed" CAP-E-OBSERVE PPOL-OBSERVE-FLAGS 8 PB PPB-OPERATION+ 2DROP
    0 S" key" S" box" PB PPB-SCOPE+ 2DROP
    S" sweep" S" Sweep" S" org.test.script" PB PPB-SCRIPT+ . .
    0 PB PPB-SCRIPT-ENTRY >R PPOL-ENGINE-NATIVE R@ PPOL-SCRIPT.ENGINE !
    1 R@ PPOL-SCRIPT.VERSION ! 1 R@ PPOL-SCRIPT.STEPS ! 1 R@ PPOL-SCRIPT.CALLS !
    1 R@ PPOL-SCRIPT.CHANGES ! 1 R@ PPOL-SCRIPT.TIME-MS ! 1 R@ PPOL-SCRIPT.DISCLOSURE !
    1 R> PPOL-SCRIPT.BACKLOG !
    0 0 PB PPB-HOLD .
    0 ?DO 0 0 S" box" S" added" PB PPB-TRIGGER+ . . LOOP
    PB PPB-BUILD . . DUP 0<> . PPOL-FREE PB PPB-FREE ;
: T-B-EMPTY-COMPONENT  ( -- )
    PB PPB-INIT S" " S" a.b" CAP-E-OBSERVE PPOL-OBSERVE-FLAGS 8 PB PPB-OPERATION+ . .
    PB PPB-BUILD . . . PB PPB-FREE ;
: T-B-PUBLISHERS  ( -- )
    PB PPB-INIT S" o" S" c1" PB PPB-PUBLISHER+ . S" o" S" c2" PB PPB-PUBLISHER+ .
    PB PPB-BUILD . . . PB PPB-FREE ;
: T-B-SOURCES  ( -- )
    PB PPB-INIT S" s" PB PPB-SOURCE+ . S" s" PB PPB-SOURCE+ .
    PB PPB-BUILD . . . PB PPB-FREE ;
\ Flips a byte of a slot's record.
: P-DAMAGE  ( a u -- )
    2DUP VFS-FF-READ TV @ VFS-OPEN? THROW
    DUP VFS-SIZE TLEN ! TBUF TLEN @ 2 PICK VFS-READ-EXACT THROW VFS-CLOSE
    TBUF 40 + DUP C@ 1 XOR SWAP C!
    T-PUT-AT ;
"""

SUITE = NativeForth(("runtime/practice-enroll.f",),
                    prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def lines_of(forth, program: list[str], max_steps: int = 2_000_000_000) -> list[str]:
    output = forth.run(program, max_steps).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


def numbers(forth, program: list[str]) -> list[list[int]]:
    return [[int(token) for token in line.split()] for line in lines_of(forth, program)]


def test_the_development_policy_holds_the_agents_matrix_exactly(forth):
    rows = lines_of(forth, [
        "T-DEV . R @ 0<> . CR",
        "T-COUNTS",
        "T-OPS",
    ])
    assert rows[0] == f"{P_OK} -1"
    # 26 operations, 4 presets, 60 memberships, 3 lends, 1 publisher, 1
    # source and 1 handler; no scope, script or trigger.
    assert rows[1] == "26 4 60 3 1 1 1 0 0 0"
    observe_flags = numbers(forth, ["PPOL-OBSERVE-FLAGS . PPOL-REVIEW-FLAGS . CR"])[0]
    expected = []
    for component, operation, effects, _presets in OPERATIONS:
        flags = observe_flags[0] if effects == OBSERVE else observe_flags[1]
        expected.append(f"{component} {operation} {effects} {flags} {ANY}")
    assert rows[2:] == expected


def test_a_rows_result_bound_narrows_its_owners(forth):
    """The bound an operation compiles with is its owner's, narrowed by a
    smaller one its row states; an owner that states none, or a row that
    states more, cannot compile."""

    rows = numbers(forth, [
        "PPOL-RESULT-ANY 56 PPOL-RESULT-BOUND . 30 56 PPOL-RESULT-BOUND . "
        "56 56 PPOL-RESULT-BOUND . 57 56 PPOL-RESULT-BOUND . CR",
        "30 0 PPOL-RESULT-BOUND . PPOL-RESULT-ANY 0 PPOL-RESULT-BOUND . "
        "30 -1 PPOL-RESULT-BOUND . CR",
        "30 CAP-RESULT-ANY PPOL-RESULT-BOUND . "
        "PPOL-RESULT-ANY CAP-RESULT-ANY PPOL-RESULT-BOUND . CR",
    ])
    assert rows == [[56, 30, 56, 0], [0, 0, 0], [30, ANY]]


def test_each_preset_reaches_the_operations_it_reached(forth):
    rows = numbers(forth, ["T-DEV DROP T-MATRIX"])
    matrix = {row[0]: row[1:] for row in rows}
    for selector in (CHAT, READ, ASSIST, BURROW):
        wanted = [index for index, row in enumerate(OPERATIONS) if selector in row[3]]
        assert matrix[selector] == wanted
    # Chat reaches nothing; Read 13 observations; Assist 23; Burrow 24.
    assert [len(matrix[selector]) for selector in (CHAT, READ, ASSIST, BURROW)] == [
        0, 13, 23, 24]


def test_the_presets_and_relations(forth):
    rows = lines_of(forth, [
        "T-DEV DROP 1 T-PRESET 2 T-PRESET 3 T-PRESET 4 T-PRESET 5 T-PRESET",
        "T-RELATIONS",
        "SACT-AGENT-RUN . CR",
    ])
    for row, preset in zip(rows[:4], PRESETS):
        selector, ident, label, flags, effects, disposition, tools, disclosure = preset
        assert row == (f"{selector} {ident} {label} {flags} {effects} {disposition} "
                       f"{tools} {disclosure} 12 4096 600000 0 0 -1")
    # No preset under selector 5.
    assert rows[4] == "0"
    agent_run = rows[-1]
    assert rows[5:-1] == [
        "org.akashic.agent",
        "org.akashic.runtime.resource-owners org.akashic.library.applet",
        "org.akashic.runtime.resource-owners org.akashic.pad",
        "org.akashic.atproto.account org.akashic.streams",
        "org.akashic.library org.akashic.library.applet",
        "org.akashic.daybook",
        f"{agent_run} org.akashic.agent",
    ]


def test_a_policy_holds_its_scripts_their_rows_and_their_triggers(forth):
    """A script's entry holds the version its module registered; each row
    names its holders, a preset by selector and a script by index, and a
    row may serve both; a trigger is a row for each kind of change."""

    rows = lines_of(forth, [
        "T-SCRIPTED . R @ RU @ PPOL-VALID? . CR",
        "T-COUNTS",
        "T-SCRIPTS",
        "T-MEMBERS",
        "T-TRIGGERS",
        "0 T-HELD 1 T-HELD 2 T-HELD",
        "AAP-PRESET-PRACTICE-READ 2 R @ PPOL-INCLUDES? . AAP-PRESET-PRACTICE-READ 1 R @ PPOL-INCLUDES? . CR",
        "S\" tidy\" R @ PPOL-SCRIPT-FIND . S\" sweep\" R @ PPOL-SCRIPT-FIND . CR",
        "PPOL-HOLDER-PRESET . PPOL-HOLDER-SCRIPT . PPOL-ENGINE-NATIVE . PPOL-SCRIPT-F-RUN-NOW . CR",
    ])
    assert rows[0] == f"{P_OK} -1"
    # 3 operations, 1 preset, 5 memberships, the runner's lend, no
    # publisher, 1 source, 1 handler, 2 scope rows, 2 scripts and 2 trigger
    # rows.
    assert rows[1] == "3 1 5 1 0 1 1 2 2 2"
    assert rows[2] == "file File new captures org.test.script 1 1 0 4 3 1 60000 65536 16"
    assert rows[3] == "tidy Tidy the notes org.test.script 1 1 1 2 1 1 1000 4096 4"
    preset, script = numbers(forth, ["PPOL-HOLDER-PRESET . PPOL-HOLDER-SCRIPT . CR"])[0]
    assert rows[4].split() == [str(n) for n in (
        preset, READ, 2, script, 0, 0, script, 0, 1, script, 1, 1, script, 1, 2)]
    assert rows[5:7] == ["0 0 inbox added", "0 0 inbox removed"]
    # File holds the feed and the create; Tidy the create and the read; no
    # script 2.
    assert rows[7:10] == ["0 0 1", "1 1 2", "2"]
    assert rows[10] == "-1 0"
    assert rows[11] == "1 -1"


def test_a_scripts_rows_digest_names_its_rows_and_triggers(forth):
    """The rows digest covers the rows a script holds, with their scopes,
    and its triggers, by content: a row added that the script does not
    hold leaves it as it was, a changed term or kind changes it.  The same
    approval also needs the same engine, code, version and budgets, and
    takes no notice of a label."""

    def policy(name: str, text: str) -> list[str]:
        return [*_forth_byte_buffer(name, text).splitlines(),
                f"{name} {name}-u T-POLICY . 0 T-ROWS 1 T-ROWS CR"]

    other = (
        '[[practice.operation]]\ncomponent = "org.test.owner"\noperation = "test.other"\n'
        'effects = ["observe"]\nresult = "any"\npresets = ["practice-read"]\nscope = "any"\n\n'
    )
    first_script = '[[practice.script]]\nname = "file"'
    unrelated = SCRIPTED.replace(first_script, other + first_script, 1)
    assert unrelated != SCRIPTED
    rows = lines_of(forth, [
        *policy("V0", SCRIPTED), "T-KEEP",
        *policy("V1", unrelated), "0 0 T-SAME 1 1 T-SAME 0 1 T-SAME CR",
        *policy("V2", SCRIPTED.replace('bindings = ["notes"]', 'bindings = ["inbox"]')),
        *policy("V3", SCRIPTED.replace('kinds = ["added", "removed"]', 'kinds = ["added"]')),
        *policy("V4", SCRIPTED.replace("steps = 4", "steps = 5")), "0 0 T-SAME 1 1 T-SAME CR",
        *policy("V5", SCRIPTED.replace("File new captures", "File captures")),
        "0 0 T-SAME CR",
        "RK @ PPOL-FREE 0 RK ! T-FREE",
    ])
    base = rows[0].split()
    assert base[0] == str(P_OK)
    file_digest, tidy_digest = base[1], base[2]
    assert file_digest != tidy_digest
    # A row only Practice read holds, before the scripts, moves every
    # index and changes neither digest nor approval.
    assert rows[1].split() == [str(P_OK), file_digest, tidy_digest]
    assert rows[2] == "-1 -1 0"
    # The create's term over another binding changes both scripts' rows.
    changed = rows[3].split()
    assert changed[1] != file_digest and changed[2] != tidy_digest
    # A kind dropped from File's trigger changes File's alone.
    kinds = rows[4].split()
    assert kinds[1] != file_digest and kinds[2] == tidy_digest
    # A budget leaves the rows as they were, and asks for a new approval.
    assert rows[5].split() == [str(P_OK), file_digest, tidy_digest]
    assert rows[6] == "0 -1"
    # A label is not part of what the person approves.
    assert rows[8] == "-1"


def test_the_record_is_checked_whole(forth):
    """Each change a policy may not hold makes PPOL-VALID? refuse it."""

    breaks = [
        "C @ 1+ C !",                                       # magic
        "2 C 8 + !",                                        # format
        "C 16 + DUP @ 8 + SWAP !",                          # size field
        "1 PPOL-OPERATIONS C-COUNT +!",                     # counts
        "0 C-OP PPOL-OP.EFFECTS DUP @ CAP-E-DESTRUCTIVE OR SWAP !",
        "0 C-OP PPOL-OP.EFFECTS DUP @ CAP-E-EXTERNAL OR SWAP !",
        "CAP-E-MUTATE 0 C-OP PPOL-OP.EFFECTS !",            # observation changes
        "PPOL-OBSERVE-FLAGS 11 C-OP PPOL-OP.FLAGS !",       # change unreviewed
        "CAP-E-OBSERVE 11 C-OP PPOL-OP.EFFECTS !",          # reviewed observation
        "0 0 C-OP PPOL-OP.EFFECTS !",                       # no effect
        "3 0 C-OP PPOL-OP.MAX-RESULT !",                    # bound below 4
        "0 C-OP PPOL-OP.ID 1 C-OP PPOL-OP.ID 16 MOVE",      # one holder, one operation twice
        "65 0 C-OP PPOL-OP.ID 8 + !",                       # id past a facet entry
        "C _PPH-STRINGS + @ 0 C-OP PPOL-OP.COMPONENT !",    # string past its area
        "0 0 C-OP PPOL-OP.COMPONENT 8 + !",                 # empty string
        "0 0 C-PRESET PPOL-PRESET.SELECTOR !",              # no selector
        "2 0 C-PRESET PPOL-PRESET.SELECTOR !",              # selector twice
        "0 C-PRESET PPOL-PRESET.ID 1 C-PRESET PPOL-PRESET.ID 16 MOVE",
        "4 0 C-PRESET _PPP-TOOL-BUDGET + !",                # chat with tools
        "99 0 C-MEMBER PPOL-MEMBER.HOLDER !",               # no such preset
        "3 0 C-MEMBER PPOL-MEMBER.KIND !",                  # no such kind of holder
        "PPOL-HOLDER-SCRIPT 0 C-MEMBER PPOL-MEMBER.KIND !", # no such script
        "26 0 C-MEMBER PPOL-MEMBER.OPERATION !",            # no such operation
        "-1 0 C-MEMBER PPOL-MEMBER.OPERATION !",
        "0 C-MEMBER 1 C-MEMBER 24 MOVE",                    # a member twice
        "2 0 C-MEMBER PPOL-MEMBER.HOLDER ! 11 0 C-MEMBER PPOL-MEMBER.OPERATION !",  # a change in Read
        "0 PPOL-LENDS C-NTH 1 PPOL-LENDS C-NTH 32 MOVE",    # a lend twice
        "0 PPOL-HANDLERS C-NTH PPOL-HANDLER.ACTION 0 SWAP !",
        "0 C _PPH-PRINCIPAL + 8 + ! 5 C _PPH-PRINCIPAL + !",  # principal half there
        "2 0 C-OP PPOL-OP.REACH !",                         # no such reach
        "PPOL-REACH-SCOPED 0 C-OP PPOL-OP.REACH !",         # scoped, with no term
    ]
    program = ["T-DEV DROP T-COPY C-VALID CR"]
    for change in breaks:
        program.append(f"T-COPY {change} C-VALID CR")
    rows = numbers(forth, program)
    assert rows[0] == [-1]
    assert rows[1:] == [[0]] * len(breaks)
    # A copy one byte short is refused as well.
    assert numbers(forth, ["T-DEV DROP T-COPY C RU @ 1- PPOL-VALID? . CR"]) == [[0]]


def test_a_records_scripts_members_and_triggers_are_checked(forth):
    """Each change a policy with scripts may not hold makes PPOL-VALID?
    refuse it: a script's name, engine, version, flags and budgets, a
    script's member, and each part of a trigger."""

    breaks = [
        "0 C-SCRIPT PPOL-SCRIPT.LABEL 0 C-SCRIPT PPOL-SCRIPT.NAME 16 MOVE",   # no place-name
        "0 C-SCRIPT PPOL-SCRIPT.NAME 1 C-SCRIPT PPOL-SCRIPT.NAME 16 MOVE",    # one name twice
        "2 0 C-SCRIPT PPOL-SCRIPT.ENGINE !",                                  # no such engine
        "0 0 C-SCRIPT PPOL-SCRIPT.VERSION !",                                 # no version
        "2 0 C-SCRIPT PPOL-SCRIPT.FLAGS !",                                   # no such flag
        "0 0 C-SCRIPT PPOL-SCRIPT.STEPS !",                                   # each budget 0
        "0 0 C-SCRIPT PPOL-SCRIPT.CALLS !",
        "0 0 C-SCRIPT PPOL-SCRIPT.CHANGES !",
        "0 0 C-SCRIPT PPOL-SCRIPT.TIME-MS !",
        "0 0 C-SCRIPT PPOL-SCRIPT.DISCLOSURE !",
        "0 1 C-SCRIPT PPOL-SCRIPT.BACKLOG !",
        "2 1 C-MEMBER PPOL-MEMBER.HOLDER !",                                  # no such script
        "-1 1 C-MEMBER PPOL-MEMBER.HOLDER !",
        "CAP-E-NAVIGATE 1 C-OP PPOL-OP.EFFECTS !",                            # a script navigates
        "0 1 C-MEMBER 2 C-MEMBER 24 MOVE",                                    # File holds the feed twice
        "2 0 C-TRIGGER PPOL-TRIGGER.SCRIPT !",                                # no such script
        "3 0 C-TRIGGER PPOL-TRIGGER.OPERATION !",                             # no such operation
        "1 0 C-TRIGGER PPOL-TRIGGER.SCRIPT !",                                # a feed Tidy does not hold
        "1 0 C-TRIGGER PPOL-TRIGGER.OPERATION !",                             # a feed that changes
        "1 C-SCOPE PPOL-SCOPE.BINDING 0 C-TRIGGER PPOL-TRIGGER.BINDING 16 MOVE",  # no term over it
        "0 C-SCRIPT PPOL-SCRIPT.LABEL 0 C-TRIGGER PPOL-TRIGGER.KIND 16 MOVE",  # no kind's name
        "0 C-TRIGGER PPOL-TRIGGER.KIND 1 C-TRIGGER PPOL-TRIGGER.KIND 16 MOVE",  # a row twice
    ]
    program = ["T-SCRIPTED DROP T-COPY C-VALID CR"]
    for change in breaks:
        program.append(f"T-COPY {change} C-VALID CR")
    # File may hold the read as well, which Tidy and Practice read hold:
    # one more holder of the same row.
    program.append("T-COPY 0 4 C-MEMBER PPOL-MEMBER.HOLDER ! C-VALID CR T-FREE")
    rows = numbers(forth, program)
    assert rows[0] == [-1]
    assert rows[1:-1] == [[0]] * len(breaks)
    assert rows[-1] == [-1]


def test_a_builder_refuses_what_a_record_may_not_hold(forth):
    rows = numbers(forth, [
        # An empty builder makes an empty policy, which reaches nothing.
        "PB PPB-INIT PB PPB-BUILD . DUP . DROP DUP 0<> . PPOL-FREE CR",
        # An operation whose component is empty fails the build.
        "T-B-EMPTY-COMPONENT CR",
        # Two publishers for one owner.
        "T-B-PUBLISHERS CR",
        # One source twice.
        "T-B-SOURCES CR",
        # An operation no preset includes and no script holds.
        "T-B-UNHELD CR",
        # A script with a trigger row, and with the same row twice.
        "1 T-B-SCRIPT CR",
        "2 T-B-SCRIPT CR",
    ])
    assert rows[0][0] == P_OK and rows[0][2] == -1
    assert rows[1] == [P_OK, 0, P_INVALID, 0, 0]
    assert rows[2] == [P_OK, P_OK, P_INVALID, 0, 0]
    assert rows[3] == [P_OK, P_OK, P_INVALID, 0, 0]
    assert rows[4] == [P_OK, 0, P_INVALID, 0, 0]
    # Each word's answers in order: the script's status and index, the
    # holding's status, each trigger row's status and index, then the
    # build's status, the record's size and whether it made one.
    assert rows[5][:6] == [P_OK, 0, P_OK, P_OK, 0, P_OK] and rows[5][7] == -1
    assert rows[6] == [P_OK, 0, P_OK, P_OK, 0, P_OK, 1, P_INVALID, 0, 0]


def test_the_store_accepts_only_the_record_the_head_names(forth):
    rows = numbers(forth, [
        "T-CLEAN T-DEV DROP R @ PIN PPOL-DIGEST",
        # A home with no policy: the store loads nothing under any pin.
        "TV-PLACE P-INIT . PIN PS PRECVFS-LOAD . PS PRECVFS-RECORD . CR",
        # Saved, it is in slot A under generation 1, and loads by its digest.
        "R @ PS PRECVFS-SAVE . P-PATH-A P-GEN . P-PATH-B P-GEN . CR",
        "PS PRECVFS-CLOSE TV-PLACE P-INIT DROP PIN PS PRECVFS-LOAD . "
        "PS PRECVFS-RECORD RU @ R @ RU @ COMPARE . CR",
        # A pin of zeros names no policy; any other digest is missing.
        "PIN2 32 0 FILL PIN2 PS PRECVFS-LOAD . 7 PIN2 ! PIN2 PS PRECVFS-LOAD . CR",
        "PS PRECVFS-CLOSE T-FREE",
    ])
    assert rows == [
        [S_OK, S_MISSING, 0],
        [S_OK, 1, 0],
        [S_OK, 0],
        [S_NONE, S_MISSING],
    ]


def test_a_save_writes_the_other_slot_and_the_head_decides(forth):
    rows = numbers(forth, [
        "T-CLEAN T-DEV DROP R @ PIN PPOL-DIGEST",
        "TV-PLACE P-INIT DROP R @ PS PRECVFS-SAVE DROP",
        # A different policy: Chat only alone.
        "1 R @ PPOL-PRESET-FIND R @ PF PPOL-PRESET>PROFILE "
        "PB PPB-INIT 1 PF PB PPB-PRESET+ DROP PB PPB-BUILD DROP "
        "T-FREE RU ! R ! PB PPB-FREE R @ PIN2 PPOL-DIGEST",
        # Loaded under the first pin, the save goes to slot B, generation 2.
        "PIN PS PRECVFS-LOAD . R @ PS PRECVFS-SAVE . "
        "P-PATH-A P-GEN . P-PATH-B P-GEN . CR",
        # Until a head names the new digest, the first record stays the one.
        "PIN PS PRECVFS-LOAD . PS PRECVFS-RECORD PPOL-PRESETS SWAP PPOL-COUNT . "
        "PIN2 PS PRECVFS-LOAD . PS PRECVFS-RECORD PPOL-PRESETS SWAP PPOL-COUNT . CR",
        # Damage to the pinned slot leaves no record under its pin.
        "P-PATH-B P-DAMAGE PIN2 PS PRECVFS-LOAD . PIN PS PRECVFS-LOAD . CR",
        "PS PRECVFS-CLOSE T-FREE",
    ])
    assert rows == [
        [S_OK, S_OK, 1, 2],
        [S_OK, 4, S_OK, 1],
        [S_MISSING, S_OK],
    ]


def test_a_read_only_place_refuses_a_save(forth):
    rows = numbers(forth, [
        "T-CLEAN T-DEV DROP TV-RO-PLACE P-INIT . R @ PS PRECVFS-SAVE . "
        "P-PATH-A T-THERE? . T-FREE CR",
    ])
    assert rows == [[S_OK, S_IO, 0]]
