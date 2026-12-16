#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A Practice's manifest, its two slots, and the resident record.

runtime/practice-manifest.f, runtime/vfs-practice-manifest.f and
runtime/resident.f run in the native simulator over a RAM filesystem, with
the development Practice's manifest read from its description
(runtime/practice-enroll.f).  The suite checks that the development
Practice's manifest runs the Agent's and Daybook's residents and names no
lens; that a lens, entry or offered, may name the binding it opens on,
and PMAN-LENS-INDEX finds a lens's row by its component; that PMAN-VALID? refuses
each way a record can break a rule; that a builder refuses what a record may
not hold; that the store accepts only the
slot whose record the head's digest names; and that a resident record is
checked whole, its flags saying whether it needs a Practice and whether it
answers its component's operations, and a notice reaches the host only
with the notice role.
Enrollment's writes, the manifest's among them, are
test_practice_enroll.py's.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth
from test_daybook_automation_store import RAM_VFS
from toolchain.image.desk import DEVELOPMENT_POLICY_FORTH

# Statuses: PMAN-S-*, PRECVFS-S-*.
M_OK, M_INVALID, M_NOMEM = range(3)
S_OK, S_INVALID, S_NONE, S_MISSING, S_IO, S_NOMEM = range(6)

# Shell roles (runtime/resident.f) and lens uses.
NOTICE, STATUS, PROMPT, FOCUS = 1, 2, 4, 8
ENTRY, OFFER = 1, 2

PRELUDE = RAM_VFS + DEVELOPMENT_POLICY_FORTH + r"""
VARIABLE R  VARIABLE RU
CREATE C-RAW 4103 ALLOT  C-RAW 7 + -8 AND CONSTANT C
CREATE PIN 32 ALLOT  CREATE PIN2 32 ALLOT
CREATE MS-RAW PRECVFS-SIZE 7 + ALLOT  MS-RAW 7 + -8 AND CONSTANT MS
CREATE MB-RAW PMB-SIZE 7 + ALLOT  MB-RAW 7 + -8 AND CONSTANT MB
CREATE HS-RAW PHEADVFS-SIZE 7 + ALLOT  HS-RAW 7 + -8 AND CONSTANT HS
CREATE HD-RAW PHEAD-SIZE 7 + ALLOT  HD-RAW 7 + -8 AND CONSTANT HD
\ The development manifest in R and RU, after freeing what they held.
: T-FREE  ( -- ) R @ PMAN-FREE 0 R ! 0 RU ! ;
: T-DEV  ( -- status )
    T-FREE _dev-practice _dev-practice-u PENROLL-READ >R PBND-FREE SWAP PPOL-FREE
    DUP R ! DUP IF PMAN-SIZE@ THEN RU ! R> ;
\ A copy of it in C, to break.
: T-COPY  ( -- ) R @ C RU @ MOVE ;
: C-VALID  ( -- ) C RU @ PMAN-VALID? . ;
: C-RES  ( index -- entry ) PMAN-RESIDENTS C PMAN-ENTRY ;
: C-LENS  ( index -- entry ) PMAN-LENSES C PMAN-ENTRY ;
: C-COUNT  ( table -- a ) 8 * C 24 + + ;
\ Each table: its entries' components and cells.
: T-TABLE  ( table -- )
    DUP R @ PMAN-COUNT 0 ?DO
        I OVER R @ PMAN-COMPONENT$ TYPE SPACE
        I OVER R @ PMAN-ENTRY PMAN-E.ROLES @ . CR
    LOOP DROP ;
: M-PATH-A  ( -- a u ) S" /practice-manifest-a.bin" ;
: M-PATH-B  ( -- a u ) S" /practice-manifest-b.bin" ;
: P-PATH-A  ( -- a u ) S" /practice-policy-a.bin" ;
: H-PATH-A  ( -- a u ) S" /practice-head-a.bin" ;
: H-PATH-B  ( -- a u ) S" /practice-head-b.bin" ;
: T-CLEAN  ( -- )
    M-PATH-A T-RM M-PATH-B T-RM P-PATH-A T-RM H-PATH-A T-RM H-PATH-B T-RM ;
: M-INIT  ( place -- status ) MS PMANVFS-INIT ;
\ A slot's generation, or 0 when it is not there.
: M-GEN  ( a u -- n )
    2DUP T-THERE? 0= IF 2DROP 0 EXIT THEN
    VFS-FF-READ TV @ VFS-OPEN? THROW
    TBUF 32 2 PICK VFS-READ-EXACT THROW VFS-CLOSE TBUF 16 + @ ;
\ Builders that a check runs, whose strings stay where they are.
: T-B  ( -- ) MB PMB-BUILD . . . MB PMB-FREE ;
: T-B-TWICE  ( -- )
    MB PMB-INIT S" a" 0 MB PMB-RESIDENT+ . S" a" 0 MB PMB-RESIDENT+ . T-B ;
: T-B-ROLES  ( -- ) MB PMB-INIT S" a" 16 MB PMB-RESIDENT+ . T-B ;
: T-B-PROMPTS  ( -- )
    MB PMB-INIT S" a" RES-ROLE-PROMPT MB PMB-RESIDENT+ .
    S" b" RES-ROLE-PROMPT MB PMB-RESIDENT+ . T-B ;
: T-B-LENS-NONE  ( -- ) MB PMB-INIT S" a" 0 0 0 MB PMB-LENS+ . T-B ;
: T-B-LENS-NAME  ( -- )
    MB PMB-INIT S" a" PMAN-LENS-F-ENTRY S" Not a name" MB PMB-LENS+ . T-B ;
: T-B-EMPTY  ( -- ) MB PMB-INIT S" " 0 MB PMB-RESIDENT+ . T-B ;
\ One of each, which a record may hold.
: T-B-FULL  ( -- )
    MB PMB-INIT S" r1" RES-ROLE-NOTICE RES-ROLE-PROMPT OR MB PMB-RESIDENT+ .
    S" r2" RES-ROLE-STATUS RES-ROLE-FOCUS OR MB PMB-RESIDENT+ .
    S" l1" PMAN-LENS-F-ENTRY S" docs" MB PMB-LENS+ .
    S" r1" PMAN-LENS-F-ENTRY PMAN-LENS-F-OFFER OR 0 0 MB PMB-LENS+ .
    MB PMB-BUILD DUP . T-FREE IF 2DROP ELSE RU ! R ! THEN MB PMB-FREE ;
\ Flips a byte of a slot's record.
: M-DAMAGE  ( a u -- )
    2DUP VFS-FF-READ TV @ VFS-OPEN? THROW
    DUP VFS-SIZE TLEN ! TBUF TLEN @ 2 PICK VFS-READ-EXACT THROW VFS-CLOSE
    TBUF 40 + DUP C@ 1 XOR SWAP C!
    T-PUT-AT ;
\ A resident record and an activation: a notice reaches T-NOTICE-SEEN.
CREATE RS RES-SIZE ALLOT
CREATE RA RACT-SIZE ALLOT
VARIABLE T-NOTICE-SEEN
: T-OPEN  ( activation state -- status ) 2DROP 0 ;
: T-TICK  ( state -- changed? ) DROP 0 ;
: T-CLOSE  ( state -- ) DROP ;
: T-NOTICE  ( a u ms severity activation -- ) RACT.HOST @ + + + + T-NOTICE-SEEN ! ;
\ The host's focus and handler words, and the resident's shell-role words.
VARIABLE T-FOCUS-SEEN  VARIABLE T-HANDLER-SEEN  VARIABLE T-PROMPT-U
: T-FOCUS  ( activation -- ) RACT.HOST @ T-FOCUS-SEEN ! ;
: T-HANDLER  ( action handler activation -- status )
    RACT.HOST @ + + T-HANDLER-SEEN ! 0 ;
: T-L$  ( -- a u ) S" L" ;
: T-V$  ( -- a u ) S" V" ;
: T-STATUS  ( state -- la lu va vu severity flags ) DROP T-L$ T-V$ 3 1 ;
: T-READY  ( state -- ready? ) 0= ;
: T-PROMPT  ( a u state -- ) DROP NIP T-PROMPT-U ! ;
: T-GET  ( caller state -- service ) + ;
CREATE RX 2 RES-EXPORT-SIZE * ALLOT
: T-X$  ( -- a u ) S" t.x" ;
: T-RS  ( -- )
    16 ['] T-OPEN ['] T-TICK ['] T-CLOSE RS RES-INIT
    T-X$ ['] T-GET RES-X-F-SHARED 0 RX RES-EXPORT!
    T-X$ ['] T-GET 0 1 RX RES-EXPORT!
    RX RS RES.EXPORTS-A ! 2 RS RES.EXPORTS-N ! ;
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


def test_the_development_manifest_runs_the_agents_and_daybooks_residents(forth):
    rows = lines_of(forth, [
        "T-DEV . R @ 0<> . CR",
        "PMAN-RESIDENTS R @ PMAN-COUNT . PMAN-LENSES R @ PMAN-COUNT . CR",
        "PMAN-RESIDENTS T-TABLE",
        "S\" org.akashic.daybook\" R @ PMAN-RESIDENT? . . CR",
        "S\" org.akashic.agent\" R @ PMAN-RESIDENT? . . CR",
    ])
    assert rows[0] == f"{M_OK} -1"
    # The Agent's resident first, with every shell role, then Daybook's,
    # with the notice role; no lens yet.
    assert rows[1] == "2 0"
    assert rows[2] == f"org.akashic.agent {NOTICE | STATUS | PROMPT | FOCUS}"
    assert rows[3] == f"org.akashic.daybook {NOTICE}"
    assert rows[4] == f"-1 {NOTICE}"
    assert rows[5] == f"-1 {NOTICE | STATUS | PROMPT | FOCUS}"


def test_a_record_holds_residents_and_lenses(forth):
    rows = lines_of(forth, [
        "T-B-FULL CR",
        "PMAN-RESIDENTS T-TABLE PMAN-LENSES T-TABLE",
        # The first lens opens on the binding docs, the second on none.
        "0 R @ PMAN-LENS-BINDING$ TYPE SPACE 1 R @ PMAN-LENS-BINDING$ . . CR",
        "T-FREE",
    ])
    assert rows[0] == f"{M_OK} {M_OK} {M_OK} {M_OK} {M_OK}"
    assert rows[1:] == [
        f"r1 {NOTICE | PROMPT}",
        f"r2 {STATUS | FOCUS}",
        f"l1 {ENTRY}",
        f"r1 {ENTRY | OFFER}",
        "docs 0 0",
    ]


def test_an_offered_lens_opens_on_a_binding_and_its_row_is_found(forth):
    rows = lines_of(forth, [
        # An offered lens on the binding docs, and an entry lens on none.
        ': T-B-OFFER  ( -- ) MB PMB-INIT S" l1" PMAN-LENS-F-OFFER S" docs" MB PMB-LENS+ . '
        'S" l2" PMAN-LENS-F-ENTRY 0 0 MB PMB-LENS+ . '
        "MB PMB-BUILD DUP . T-FREE IF 2DROP ELSE RU ! R ! THEN MB PMB-FREE ; T-B-OFFER CR",
        "R @ RU @ PMAN-VALID? . 0 R @ PMAN-LENS-BINDING$ TYPE CR",
        # Each lens row by its component; -1 for a component no lens names.
        'S" l2" R @ PMAN-LENS-INDEX . S" l1" R @ PMAN-LENS-INDEX . '
        'S" r1" R @ PMAN-LENS-INDEX . CR',
        "T-FREE",
    ])
    assert rows[0] == f"{M_OK} {M_OK} {M_OK}"
    assert rows[1] == "-1 docs"
    assert rows[2] == "1 0 -1"


def test_the_record_is_checked_whole(forth):
    """Each change a manifest may not hold makes PMAN-VALID? refuse it."""

    breaks = [
        "C @ 1+ C !",                                       # magic
        "3 C 8 + !",                                        # format
        "C 16 + DUP @ 8 + SWAP !",                          # size field
        "1 PMAN-RESIDENTS C-COUNT +!",                      # counts
        "16 0 C-RES PMAN-E.ROLES !",                        # unknown role
        "C _PMH-STRINGS + @ 0 C-RES PMAN-E.COMPONENT !",    # string past its area
        "0 0 C-RES PMAN-E.COMPONENT 8 + !",                 # empty string
        # A resident with the first lens's binding.
        "0 C-LENS PMAN-E.BINDING 0 C-RES PMAN-E.BINDING 16 MOVE",
        # A lens binding past the string area.
        "C _PMH-STRINGS + @ 0 C-LENS PMAN-E.BINDING !",
    ]
    program = ["T-B-FULL T-COPY C-VALID CR"]
    for change in breaks:
        program.append(f"T-COPY {change} C-VALID CR")
    rows = numbers(forth, program)
    assert rows[0][-1] == -1
    assert rows[1:] == [[0]] * len(breaks)
    assert numbers(forth, ["T-COPY C RU @ 1- PMAN-VALID? . CR"]) == [[0]]


def test_a_builder_refuses_what_a_record_may_not_hold(forth):
    rows = numbers(forth, [
        # An empty builder makes an empty manifest, which runs nothing.
        "MB PMB-INIT MB PMB-BUILD . DUP . DROP DUP 0<> . PMAN-FREE MB PMB-FREE CR",
        "T-B-TWICE CR",         # a component twice
        "T-B-ROLES CR",         # an unknown role
        "T-B-PROMPTS CR",       # two residents take the quick prompt
        "T-B-LENS-NONE CR",     # a lens used no way
        "T-B-EMPTY CR",         # an empty component
        "T-B-LENS-NAME CR",     # a lens binding that is not a name
    ])
    assert rows[0][0] == M_OK and rows[0][2] == -1
    assert rows[1] == [M_OK, M_OK, M_INVALID, 0, 0]
    assert rows[2] == [M_OK, M_INVALID, 0, 0]
    assert rows[3] == [M_OK, M_OK, M_INVALID, 0, 0]
    assert rows[4] == [M_OK, M_INVALID, 0, 0]
    assert rows[5] == [M_OK, M_INVALID, 0, 0]
    assert rows[6] == [M_OK, M_INVALID, 0, 0]


def test_the_store_accepts_only_the_record_the_head_names(forth):
    rows = numbers(forth, [
        "T-CLEAN T-DEV DROP R @ PIN PMAN-DIGEST",
        "TV-PLACE M-INIT . PIN MS PRECVFS-LOAD . MS PRECVFS-RECORD . CR",
        "R @ MS PRECVFS-SAVE . M-PATH-A M-GEN . M-PATH-B M-GEN . CR",
        "MS PRECVFS-CLOSE TV-PLACE M-INIT DROP PIN MS PRECVFS-LOAD . "
        "MS PRECVFS-RECORD RU @ R @ RU @ COMPARE . CR",
        "PIN2 32 0 FILL PIN2 MS PRECVFS-LOAD . 7 PIN2 ! PIN2 MS PRECVFS-LOAD . CR",
        # Damage to the pinned slot leaves no record under its pin.
        "M-PATH-A M-DAMAGE PIN MS PRECVFS-LOAD . CR",
        "MS PRECVFS-CLOSE T-FREE",
    ])
    assert rows == [
        [S_OK, S_MISSING, 0],
        [S_OK, 1, 0],
        [S_OK, 0],
        [S_NONE, S_MISSING],
        [S_MISSING],
    ]


def test_a_resident_record_is_checked_and_its_roles_gate_notices(forth):
    rows = numbers(forth, [
        "T-RS RS RES-VALID? . RS RES-PRACTICE? . CR",
        "T-RS RES-F-PRACTICE RS RES.FLAGS ! RS RES-VALID? . RS RES-PRACTICE? . CR",
        # A resident that answers its component's operations.
        "T-RS RES-F-ANSWERS RS RES.FLAGS ! RS RES-VALID? . RS RES-ANSWERS? . "
        "RS RES-PRACTICE? . CR",
        # Each way a record breaks: magic, a word missing, an unknown flag,
        # an export without a getter or with an unknown flag, no table.
        "T-RS RS RES.MAGIC 0 SWAP ! RS RES-VALID? . "
        "T-RS 0 RS RES.TICK-XT ! RS RES-VALID? . "
        "T-RS 4 RS RES.FLAGS ! RS RES-VALID? . "
        "T-RS 0 1 RS RES-EXPORT RESX.GET-XT ! RS RES-VALID? . "
        "T-RS 2 0 RS RES-EXPORT RESX.FLAGS ! RS RES-VALID? . "
        "T-RS 0 RS RES.EXPORTS-A ! RS RES-VALID? . 0 RES-VALID? . CR",
        # The host's calls reach the record's words.
        "T-RS RA 0 RS RES-OPEN . 3 4 0 RS RES-EXPORT RES-EXPORT-GET . CR",
        # A notice reaches the host only with the notice role.
        "RA RACT-SIZE 0 FILL ' T-NOTICE RA RACT.NOTICE-XT ! 5 RA RACT.HOST ! "
        "0 T-NOTICE-SEEN ! 1 2 3 4 RA RES-NOTICE T-NOTICE-SEEN @ . "
        "RES-ROLE-NOTICE RA RACT.ROLES ! 1 2 3 4 RA RES-NOTICE T-NOTICE-SEEN @ . CR",
    ])
    assert rows == [
        [-1, 0],
        [-1, -1],
        [-1, -1, 0],
        [0, 0, 0, 0, 0, 0, 0],
        [0, 7],
        [0, 15],
    ]


def test_a_residents_shell_roles_and_the_hosts_words(forth):
    rows = lines_of(forth, [
        # Focus reaches the host only with the focus role.
        "RA RACT-SIZE 0 FILL 5 RA RACT.HOST ! ' T-FOCUS RA RACT.FOCUS-XT ! "
        "0 T-FOCUS-SEEN ! RA RES-FOCUS T-FOCUS-SEEN @ . "
        "RES-ROLE-FOCUS RA RACT.ROLES ! RA RES-FOCUS T-FOCUS-SEEN @ . "
        "RES-ROLE-FOCUS RA RES-ROLE? . RES-ROLE-STATUS RA RES-ROLE? . CR",
        # A host with no handler word takes none; one with a word gets the
        # action and the handler with the activation.
        "7 8 RA RES-HANDLER! . ' T-HANDLER RA RACT.HANDLER-XT ! "
        "7 8 RA RES-HANDLER! . T-HANDLER-SEEN @ . CR",
        # A record without shell-role words shows no field, is always
        # ready and takes no prompt.
        "T-RS 0 RS RES-STATUS . . . . . . 1 RS RES-READY . "
        "0 T-PROMPT-U ! S\" abc\" 0 RS RES-PROMPT T-PROMPT-U @ . CR",
        # With them, the host gets the field, the readiness and the text.
        "' T-STATUS RS RES.STATUS-XT ! ' T-READY RS RES.READY-XT ! "
        "' T-PROMPT RS RES.PROMPT-XT ! "
        "0 RS RES-STATUS . . TYPE TYPE SPACE "
        "0 RS RES-READY . 1 RS RES-READY . "
        "S\" abcd\" 0 RS RES-PROMPT T-PROMPT-U @ . CR",
    ])
    assert rows[0].split() == ["0", "5", "-1", "0"]
    assert rows[1].split() == [str(2), "0", "20"]
    assert rows[2].split() == ["0"] * 6 + ["-1", "0"]
    assert rows[3].split() == ["1", "3", "VL", "-1", "0", "4"]
