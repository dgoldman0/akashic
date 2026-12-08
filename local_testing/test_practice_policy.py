#!/usr/bin/env python3
"""A Practice's policy record, its two slots and the development Practice.

runtime/practice-policy.f, runtime/vfs-practice-policy.f and
runtime/practice-development.f run in the native simulator over a RAM
filesystem.  The suite checks that the development Practice's policy holds
the Agent's operations and presets exactly as Desk's closed catalog and
access policy had them, with its relations; that PPOL-VALID? refuses each
way a record can break a rule; that a builder refuses what a record may not
hold; that the store accepts only the slot whose record the head's digest
names, writes the other slot under the next generation and refuses a
damaged or substituted record; and that development provisioning writes the
policy and then the head that pins it, into a blank home only.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth
from test_daybook_automation_store import RAM_VFS

# Statuses: PPOL-S-*, PPOLVFS-S-*, PDEV-S-*.
P_OK, P_INVALID, P_NOMEM = range(3)
S_OK, S_INVALID, S_NONE, S_MISSING, S_IO, S_NOMEM = range(6)
DEV_OK = 0

# The selectors of the Agent's four presets.
CHAT, READ, ASSIST, BURROW = 1, 2, 3, 4

# Capability effects (interop/capability.f).
OBSERVE, NAVIGATE, MUTATE, PERSIST, DESTRUCTIVE, EXTERNAL = 1, 2, 4, 8, 16, 32
ANY = (1 << 63) - 1

# The Agent's operations as Desk's closed catalog held them, in its order:
# component, operation, effects, result bound ("uri" for IRES-VFS-URI-MAX),
# and the presets that include it.
RAB = (READ, ASSIST, BURROW)
AB = (ASSIST, BURROW)
OPERATIONS = (
    ("org.akashic.daybook", "daybook.agenda.markdown", OBSERVE, ANY, RAB),
    ("org.akashic.daybook", "daybook.source", OBSERVE, "uri", RAB),
    ("org.akashic.pad", "pad.document.active", OBSERVE, "uri", RAB),
    ("org.akashic.pad", "pad.document.text", OBSERVE, ANY, RAB),
    ("org.akashic.fexplorer", "fexplorer.resource.selected", OBSERVE, "uri", RAB),
    ("org.akashic.fexplorer", "fexplorer.preview.text", OBSERVE, ANY, RAB),
    ("org.akashic.grid", "grid.cell.selected", OBSERVE, ANY, RAB),
    ("org.akashic.grid", "grid.workbook.csv", OBSERVE, ANY, RAB),
    ("org.akashic.grid", "grid.source", OBSERVE, "uri", RAB),
    ("org.akashic.streams", "streams.connector.query", OBSERVE, ANY, RAB),
    ("org.akashic.streams", "streams.connector.read", OBSERVE, ANY, RAB),
    ("org.akashic.daybook", "daybook.task.capture", MUTATE | PERSIST, 8, AB),
    ("org.akashic.pad", "pad.document.open", NAVIGATE, "uri", AB),
    ("org.akashic.fexplorer", "fexplorer.resource.reveal", NAVIGATE, "uri", AB),
    ("org.akashic.grid", "grid.cell.set-selected", MUTATE, ANY, AB),
    ("org.akashic.grid", "grid.workbook.save", PERSIST, 8, AB),
    ("org.akashic.library.applet", "library.status", OBSERVE, 56, RAB),
    ("org.akashic.library.applet", "library.document.create", MUTATE | PERSIST, 357, AB),
    ("org.akashic.library.applet", "library.collection.create", MUTATE | PERSIST, 270, AB),
    ("org.akashic.streams", "streams.burrow.create", MUTATE, 806, (BURROW,)),
    ("org.akashic.streams", "streams.burrow.status", OBSERVE, 744, RAB),
    ("org.akashic.streams", "streams.burrow.start", MUTATE, 806, (BURROW,)),
    ("org.akashic.streams", "streams.burrow.stop", MUTATE, 806, (BURROW,)),
    ("org.akashic.sandbox", "org.akashic.sandbox/test", OBSERVE, ANY, AB),
    ("org.akashic.sandbox", "org.akashic.sandbox/install", PERSIST, ANY, (ASSIST,)),
    ("org.akashic.sandbox", "org.akashic.sandbox/invoke", OBSERVE, ANY, (ASSIST,)),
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

PRELUDE = RAM_VFS + r"""
VARIABLE R  VARIABLE RU
CREATE C-RAW 65543 ALLOT  C-RAW 7 + -8 AND CONSTANT C
CREATE PIN 32 ALLOT  CREATE PIN2 32 ALLOT
CREATE PS-RAW PPOLVFS-SIZE 7 + ALLOT  PS-RAW 7 + -8 AND CONSTANT PS
CREATE PB-RAW PPB-SIZE 7 + ALLOT  PB-RAW 7 + -8 AND CONSTANT PB
CREATE PF-RAW AGENT-ACCESS-PROFILE-SIZE 7 + ALLOT  PF-RAW 7 + -8 AND CONSTANT PF
CREATE HS-RAW PHEADVFS-SIZE 7 + ALLOT  HS-RAW 7 + -8 AND CONSTANT HS
CREATE HD-RAW PHEAD-SIZE 7 + ALLOT  HD-RAW 7 + -8 AND CONSTANT HD
\ The development policy in R and RU, after freeing what they held.
: T-FREE  ( -- ) R @ PPOL-FREE 0 R ! 0 RU ! ;
: T-DEV  ( -- status )
    T-FREE PRACTICE-DEV-POLICY SWAP DUP R ! DUP IF PPOL-SIZE@ THEN RU ! ;
: T-COUNTS  ( -- ) 7 0 DO I R @ PPOL-COUNT . LOOP CR ;
\ A copy of it in C, to break.
: T-COPY  ( -- ) R @ C RU @ MOVE ;
: C-VALID  ( -- ) C RU @ PPOL-VALID? . ;
: C-OP  ( index -- entry ) PPOL-OPERATIONS C PPOL-ENTRY ;
: C-PRESET  ( index -- entry ) PPOL-PRESETS C PPOL-ENTRY ;
: C-MEMBER  ( index -- entry ) PPOL-MEMBERS C PPOL-ENTRY ;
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
\ A set whose home is the RAM filesystem's root, as a Desktop's is.
: T-HOMESET-NEW  ( -- set )
    S" tv" PLACES-VOLUME THROW
    >R S" tv-home" S" /" PLACE-WRITABLE R> PLACES-DECLARE THROW
    PLSET-NEW THROW >R PLACE-WRITABLE SWAP R@ PLSET-GRANT THROW
    R@ PLSET-HOME! R> ;
T-HOMESET-NEW CONSTANT T-HOMESET
\ Builders that a check runs, whose strings stay where they are.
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

SUITE = NativeForth(("runtime/practice-development.f",),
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


def uri_max(forth) -> int:
    return numbers(forth, ["IRES-VFS-URI-MAX . CR"])[0][0]


def test_the_development_policy_holds_the_agents_matrix_exactly(forth):
    rows = lines_of(forth, [
        "T-DEV . R @ 0<> . CR",
        "T-COUNTS",
        "T-OPS",
    ])
    assert rows[0] == f"{P_OK} -1"
    # 26 operations, 4 presets, 60 memberships, 2 lends, 1 publisher, 1
    # source and 1 handler.
    assert rows[1] == "26 4 60 2 1 1 1"
    bound = uri_max(forth)
    observe_flags = numbers(forth, ["PPOL-OBSERVE-FLAGS . PPOL-REVIEW-FLAGS . CR"])[0]
    expected = []
    for component, operation, effects, result, _presets in OPERATIONS:
        flags = observe_flags[0] if effects == OBSERVE else observe_flags[1]
        result = bound if result == "uri" else result
        expected.append(f"{component} {operation} {effects} {flags} {result}")
    assert rows[2:] == expected


def test_each_preset_reaches_the_operations_it_reached(forth):
    rows = numbers(forth, ["T-DEV DROP T-MATRIX"])
    matrix = {row[0]: row[1:] for row in rows}
    for selector in (CHAT, READ, ASSIST, BURROW):
        wanted = [index for index, row in enumerate(OPERATIONS) if selector in row[4]]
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
        "org.akashic.atproto.account org.akashic.streams",
        "org.akashic.library org.akashic.library.applet",
        "org.akashic.daybook",
        f"{agent_run} org.akashic.agent",
    ]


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
        "0 C-OP PPOL-OP.ID 1 C-OP PPOL-OP.ID 16 MOVE",      # same operation twice
        "65 0 C-OP PPOL-OP.ID 8 + !",                       # id past a facet entry
        "C _PPH-STRINGS + @ 0 C-OP PPOL-OP.COMPONENT !",    # string past its area
        "0 0 C-OP PPOL-OP.COMPONENT 8 + !",                 # empty string
        "0 0 C-PRESET PPOL-PRESET.SELECTOR !",              # no selector
        "2 0 C-PRESET PPOL-PRESET.SELECTOR !",              # selector twice
        "0 C-PRESET PPOL-PRESET.ID 1 C-PRESET PPOL-PRESET.ID 16 MOVE",
        "4 0 C-PRESET _PPP-TOOL-BUDGET + !",                # chat with tools
        "99 0 C-MEMBER !",                                  # no such preset
        "26 0 C-MEMBER 8 + !",                              # no such operation
        "-1 0 C-MEMBER 8 + !",
        "0 C-MEMBER 1 C-MEMBER 16 MOVE",                    # a member twice
        "2 0 C-MEMBER ! 11 0 C-MEMBER 8 + !",               # a change in Read
        "0 PPOL-LENDS C-NTH 1 PPOL-LENDS C-NTH 32 MOVE",    # a lend twice
        "0 PPOL-HANDLERS C-NTH PPOL-HANDLER.ACTION 0 SWAP !",
        "0 C _PPH-PRINCIPAL + 8 + ! 5 C _PPH-PRINCIPAL + !",  # principal half there
    ]
    program = ["T-DEV DROP T-COPY C-VALID CR"]
    for change in breaks:
        program.append(f"T-COPY {change} C-VALID CR")
    rows = numbers(forth, program)
    assert rows[0] == [-1]
    assert rows[1:] == [[0]] * len(breaks)
    # A copy one byte short is refused as well.
    assert numbers(forth, ["T-DEV DROP T-COPY C RU @ 1- PPOL-VALID? . CR"]) == [[0]]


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
    ])
    assert rows[0][0] == P_OK and rows[0][2] == -1
    assert rows[1] == [P_OK, 0, P_INVALID, 0, 0]
    assert rows[2] == [P_OK, P_OK, P_INVALID, 0, 0]
    assert rows[3] == [P_OK, P_OK, P_INVALID, 0, 0]


def test_the_store_accepts_only_the_record_the_head_names(forth):
    rows = numbers(forth, [
        "T-CLEAN T-DEV DROP R @ PIN PPOL-DIGEST",
        # A home with no policy: the store loads nothing under any pin.
        "TV-PLACE P-INIT . PIN PS PPOLVFS-LOAD . PS PPOLVFS-RECORD . CR",
        # Saved, it is in slot A under generation 1, and loads by its digest.
        "R @ PS PPOLVFS-SAVE . P-PATH-A P-GEN . P-PATH-B P-GEN . CR",
        "PS PPOLVFS-CLOSE TV-PLACE P-INIT DROP PIN PS PPOLVFS-LOAD . "
        "PS PPOLVFS-RECORD RU @ R @ RU @ COMPARE . CR",
        # A pin of zeros names no policy; any other digest is missing.
        "PIN2 32 0 FILL PIN2 PS PPOLVFS-LOAD . 7 PIN2 ! PIN2 PS PPOLVFS-LOAD . CR",
        "PS PPOLVFS-CLOSE T-FREE",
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
        "TV-PLACE P-INIT DROP R @ PS PPOLVFS-SAVE DROP",
        # A different policy: Chat only alone.
        "1 R @ PPOL-PRESET-FIND R @ PF PPOL-PRESET>PROFILE "
        "PB PPB-INIT 1 PF PB PPB-PRESET+ DROP PB PPB-BUILD DROP "
        "T-FREE RU ! R ! PB PPB-FREE R @ PIN2 PPOL-DIGEST",
        # Loaded under the first pin, the save goes to slot B, generation 2.
        "PIN PS PPOLVFS-LOAD . R @ PS PPOLVFS-SAVE . "
        "P-PATH-A P-GEN . P-PATH-B P-GEN . CR",
        # Until a head names the new digest, the first record stays the one.
        "PIN PS PPOLVFS-LOAD . PS PPOLVFS-RECORD PPOL-PRESETS SWAP PPOL-COUNT . "
        "PIN2 PS PPOLVFS-LOAD . PS PPOLVFS-RECORD PPOL-PRESETS SWAP PPOL-COUNT . CR",
        # Damage to the pinned slot leaves no record under its pin.
        "P-PATH-B P-DAMAGE PIN2 PS PPOLVFS-LOAD . PIN PS PPOLVFS-LOAD . CR",
        "PS PPOLVFS-CLOSE T-FREE",
    ])
    assert rows == [
        [S_OK, S_OK, 1, 2],
        [S_OK, 4, S_OK, 1],
        [S_MISSING, S_OK],
    ]


def test_a_read_only_place_refuses_a_save(forth):
    rows = numbers(forth, [
        "T-CLEAN T-DEV DROP TV-RO-PLACE P-INIT . R @ PS PPOLVFS-SAVE . "
        "P-PATH-A T-THERE? . T-FREE CR",
    ])
    assert rows == [[S_OK, S_IO, 0]]


def test_development_provisioning_writes_a_blank_home_only(forth):
    rows = numbers(forth, [
        "T-CLEAN T-DEV DROP R @ PIN PPOL-DIGEST T-FREE",
        "T-HOMESET PRACTICE-DEV-PROVISION . "
        "P-PATH-A P-GEN . H-PATH-A T-THERE? . H-PATH-B T-THERE? . CR",
        # The head pins the policy's digest, and both load.
        "TV-PLACE HS PHEADVFS-INIT . HD HS PHEADVFS-LOAD . "
        "HD PHEAD.GRANT-ROOT PIN RID= . HD PHEAD.ID @ . HD PHEAD.CURRENT-ROOT @ . CR",
        "TV-PLACE P-INIT DROP HD PHEAD.GRANT-ROOT PS PPOLVFS-LOAD . PS PPOLVFS-CLOSE CR",
        # A home with a head is left as it is.
        "T-HOMESET PRACTICE-DEV-PROVISION . P-PATH-A P-GEN . P-PATH-B P-GEN . CR",
        # So is a home whose head slots are damaged: that is recovery's.
        "T-CLEAN TBUF 8 0 FILL 8 TLEN ! H-PATH-B T-PUT-AT "
        "T-HOMESET PRACTICE-DEV-PROVISION . P-PATH-A P-GEN . CR",
    ])
    assert rows == [
        [DEV_OK, 1, -1, -1],
        [0, 0, -1, 1, 2],
        [S_OK],
        [DEV_OK, 1, 0],
        [DEV_OK, 0],
    ]
