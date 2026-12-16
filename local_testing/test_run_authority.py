#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A run's authority from a Practice's policy, and facets sized to their rows.

interop/capability-facet.f, interop/run-authority.f, interop/
mandate-run.f and runtime/practice-policy.f run in the native simulator,
with the development Practice's policy.  The suite checks that a facet takes
the room its entries need, past the 24 a facet once held, and refuses one
more without changing a byte; that a run record carries its facet at its
end and is allocated for it; that the policy fills an access profile with a
preset and says whether a profile is still that preset, its strings the
record's own; that an authority service runs its host's callbacks and
refuses for a host that gave it none; and that MRUN-FROM-AUTHORITY wraps
what a service compiles in the Agent's own run, answers the service's
refusals with the run's statuses, and frees what it was handed on every
path.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth
from toolchain.image.desk import DEVELOPMENT_POLICY_FORTH

# MRUN-S-*, AAP-S-*, CFACET-S-*, AUTHSVC-S-*.
RUN_OK, RUN_INVALID, RUN_NOMEM, RUN_DENIED = 0, 1, 2, 5
AAP_OK, AAP_INVALID, AAP_UNAVAILABLE = 0, 1, 3
FACET_FULL = 2
AUTH_DENIED = 3

PRELUDE = DEVELOPMENT_POLICY_FORTH + r"""
CREATE HD-RAW PHEAD-SIZE 7 + ALLOT  HD-RAW 7 + -8 AND CONSTANT HD
HD PHEAD-INIT HD PHEAD.ID 32 4 FILL HD PHEAD.CURRENT-ROOT 32 9 FILL
VARIABLE ROOT  777 CTX-NEW THROW ROOT !  HD ROOT @ CTX.PRACTICE !
VARIABLE POL  _dev-policy THROW POL !
CREATE PF-RAW AGENT-ACCESS-PROFILE-SIZE 7 + ALLOT  PF-RAW 7 + -8 AND CONSTANT PF
CREATE PG-RAW AGENT-ACCESS-PROFILE-SIZE 7 + ALLOT  PG-RAW 7 + -8 AND CONSTANT PG
CREATE MD-RAW MAND-SIZE 7 + ALLOT  MD-RAW 7 + -8 AND CONSTANT MD
CREATE AS-RAW AUTHSVC-SIZE 7 + ALLOT  AS-RAW 7 + -8 AND CONSTANT AS
CREATE ZS-RAW AUTHSVC-SIZE 7 + ALLOT  ZS-RAW 7 + -8 AND CONSTANT ZS
CREATE SNAP 4096 ALLOT
VARIABLE CHILD  VARIABLE FCT  VARIABLE RUN  VARIABLE CP  VARIABLE AV
\ Bytes ALLOCATE can still hand out: the bank-0 heap, the unused tail of
\ external memory and every reclaimed external block.
: AVAILABLE  ( -- u )
    HEAP-FREE-BYTES XMEM-FREE +
    XMEM-FL @ BEGIN ?DUP WHILE DUP @ ROT + SWAP 8 + @ REPEAT ;
\ A child of ROOT, active, in CHILD.
: CHILD-NEW  ( -- )
    ROOT @ CTX-CHILD-NEW THROW DUP CHILD !
    CTX.FLAGS DUP @ CTX-F-ACTIVE OR SWAP ! ;
\ A facet with room for N entries, allocated, for a run in CHILD, in FCT.
: FACET-NEW  ( n -- )
    DUP CFACET-BYTES ALLOCATE THROW FCT !
    FCT @ CFACET-INIT
    FCT @ CFACET.ID 32 21 FILL
    HD PHEAD.ID FCT @ CFACET.PRACTICE-ID RID-COPY
    ROOT @ CTX.EPOCH @ FCT @ CFACET.EPOCH !
    CHILD @ CTX.ID @ FCT @ CFACET.CONTEXT-ID !
    CHILD @ CTX.GENERATION @ FCT @ CFACET.CONTEXT-GEN !
    1 FCT @ CFACET.REVISION ! ;
\ Operation I's name, one letter of its own after "op.".
CREATE OPB 4 ALLOT
: OP0$  ( -- a u ) S" op.A" ;
OP0$ OPB SWAP MOVE
: OP$  ( i -- a u ) [CHAR] A + OPB 3 + C! OPB 4 ;
\ Lets the run observe operation I of target 5, generation 1.
: ADD1  ( i -- status )
    >R 5 1 CAP-E-OBSERVE CFENTRY-F-INVOKE CFENTRY-F-AUTO-OBSERVE OR 4096
    R> OP$ FCT @ CFACET-ADD ;
: FACET-FILL  ( n -- ) 0 ?DO I ADD1 THROW LOOP ;
\ The run's read-only Mandate over FCT in CHILD.
: MANDATE!  ( -- )
    MD MAND-INIT
    MD MAND.ID 32 22 FILL
    HD PHEAD.ID MD MAND.PRACTICE-ID RID-COPY
    FCT @ CFACET.ID MD MAND.INPUT-FACET-ID RID-COPY
    FCT @ CFACET.ID MD MAND.DISCLOSURE-FACET-ID RID-COPY
    ROOT @ CTX.EPOCH @ MD MAND.ACTIVATION-EPOCH !
    CPRINC-AGENT MD MAND.PRINCIPAL !
    CHILD @ CTX.ID @ MD MAND.CONTEXT-ID !
    CHILD @ CTX.GENERATION @ MD MAND.CONTEXT-GENERATION !
    CAP-E-OBSERVE MD MAND.EFFECTS !
    MAND-D-READ-ONLY MD MAND.DISPOSITION !
    600000 MD MAND.TIME-BUDGET-MS !
    4 MD MAND.TOOL-BUDGET !
    4096 MD MAND.DISCLOSURE-BUDGET ! ;
\ A run of N entries made directly, in RUN; the status.
: RUN-OF  ( n -- status )
    CHILD-NEW DUP FACET-NEW FACET-FILL MANDATE!
    HD CHILD @ MD FCT @ MRUN-NEW SWAP RUN ! ;
\ Whether the run's facet is FCT's bytes.
: SAME-FACET?  ( -- flag )
    RUN @ MRUN.FACET FCT @ CFACET-SIZE@ FCT @ OVER COMPARE 0= ;
\ The host's compile, as Desk runs its own: a child, a facet of ROOM
\ entries and the Mandate.  MODE refuses instead (1 NOMEM, 2 DENIED, 3
\ INVALID), or names another Practice in the Mandate (4).
VARIABLE MODE  VARIABLE ROOM  VARIABLE SEEN-RUN  VARIABLE SEEN-PROFILE
: T-COMPILE  ( run-id profile record -- child mandate facet status )
    DROP SEEN-PROFILE ! SEEN-RUN !
    MODE @ 1 = IF 0 0 0 AUTHSVC-S-NOMEM EXIT THEN
    MODE @ 2 = IF 0 0 0 AUTHSVC-S-DENIED EXIT THEN
    MODE @ 3 = IF 0 0 0 AUTHSVC-S-INVALID EXIT THEN
    CHILD-NEW ROOM @ FACET-NEW ROOM @ FACET-FILL MANDATE!
    MODE @ 4 = IF 99 MD MAND.PRACTICE-ID ! THEN
    CHILD @ MD FCT @ AUTHSVC-S-OK ;
' PPOL-PROFILE! ' PPOL-PROFILE? ' T-COMPILE POL @ AS AUTHSVC-INIT
\ A run made from the service for run ID under PF, in RUN; the status.
: FROM  ( run-id -- status ) PF AS MRUN-FROM-AUTHORITY SWAP RUN ! ;
"""

SUITE = NativeForth(("interop/mandate-run.f",
                     "runtime/practice-enroll.f",
                     "interop/policy.f"),
                    prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def lines_of(forth, program: list[str], max_steps: int = 400_000_000) -> list[str]:
    output = forth.run(program, max_steps).decode("latin-1")
    assert "??" not in output and "not found" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


def numbers(forth, program: list[str]) -> list[list[int]]:
    return [[int(token) for token in line.split()] for line in lines_of(forth, program)]


def test_a_facet_takes_the_room_its_entries_need(forth):
    rows = numbers(forth, [
        "0 CFACET-BYTES . 1 CFACET-BYTES . 30 CFACET-BYTES . CFACET-HEADER-SIZE . CR",
        # Thirty entries, more than the 24 a facet once held.
        "CHILD-NEW 30 FACET-NEW FCT @ CFACET-CAPACITY . FCT @ CFACET-SIZE@ . "
        "30 FACET-FILL FCT @ CFACET.COUNT @ . FCT @ CFACET-VALID? . CR",
        # One more is refused, and the facet keeps every byte.
        "FCT @ SNAP FCT @ CFACET-SIZE@ MOVE 30 ADD1 . "
        "FCT @ FCT @ CFACET-SIZE@ SNAP OVER COMPARE . CR",
        # A count past its room, a size other than a header and whole
        # entries, or less than a header, is not a facet.
        "31 FCT @ CFACET.COUNT ! FCT @ CFACET-VALID? . 30 FCT @ CFACET.COUNT ! "
        "FCT @ CFACET-SIZE@ 1+ FCT @ CFACET.SIZE ! FCT @ CFACET-VALID? . "
        "CFACET-HEADER-SIZE 8 - FCT @ CFACET.SIZE ! FCT @ CFACET-VALID? . "
        "30 CFACET-BYTES FCT @ CFACET.SIZE ! FCT @ CFACET-VALID? . CR",
        "FCT @ FREE CHILD @ CTX-FREE",
        # A facet with no room is a facet, and takes no entry.
        "CHILD-NEW 0 FACET-NEW FCT @ CFACET-VALID? . 0 ADD1 . "
        "FCT @ CFACET.COUNT @ . FCT @ FREE CHILD @ CTX-FREE CR",
    ])
    assert rows == [
        [144, 272, 3984, 144],
        [30, 3984, 30, -1],
        [FACET_FULL, 0],
        [0, 0, 0, -1],
        [-1, FACET_FULL, 0],
    ]


@pytest.mark.parametrize("entries", [0, 3, 30])
def test_a_run_carries_its_facet_at_its_end(forth, entries):
    rows = numbers(forth, [
        f"AVAILABLE AV ! {entries} RUN-OF . "
        "RUN @ MRUN.SIZE @ FCT @ MRUN-BYTES = . SAME-FACET? . "
        "RUN @ MRUN.FACET CFACET.COUNT @ . RUN @ MRUN-STRUCTURAL-VALID? . CR",
        # A run whose size is not its facet's is not a run.
        "8 RUN @ MRUN.SIZE +! RUN @ MRUN-STRUCTURAL-VALID? . "
        "-8 RUN @ MRUN.SIZE +! RUN @ MRUN-STRUCTURAL-VALID? . CR",
        # Freeing the run frees it and its child; the facet was the caller's.
        "RUN @ MRUN-FREE FCT @ FREE AVAILABLE AV @ - . CR",
    ])
    assert rows == [
        [RUN_OK, -1, -1, entries, -1],
        [0, -1],
        [0],
    ]


def test_the_policy_fills_and_checks_profiles(forth):
    rows = lines_of(forth, [
        "1 PF POL @ PPOL-PROFILE! . PF POL @ PPOL-PROFILE? . PF AAP-ID$ TYPE CR",
        "2 PF POL @ PPOL-PROFILE! . PF POL @ PPOL-PROFILE? . PF AAP-ID$ TYPE CR",
        "3 PF POL @ PPOL-PROFILE! . PF POL @ PPOL-PROFILE? . PF AAP-ID$ TYPE CR",
        "4 PF POL @ PPOL-PROFILE! . PF POL @ PPOL-PROFILE? . PF AAP-ID$ TYPE CR",
        # A selector the policy lacks leaves the profile as it was.
        "PF PG AGENT-ACCESS-PROFILE-SIZE MOVE 5 PF POL @ PPOL-PROFILE! . "
        "PF AGENT-ACCESS-PROFILE-SIZE PG AGENT-ACCESS-PROFILE-SIZE COMPARE . CR",
        # A profile changed after it was filled is not the preset, even when
        # it is still a profile.
        "0 PF AAP.TOOL-BUDGET ! PF AAP-VALID? . PF POL @ PPOL-PROFILE? . "
        "0 POL @ PPOL-PROFILE? . CR",
        # One filled from a copy of the record names the copy's strings.
        "POL @ PPOL-SIZE@ ALLOCATE THROW CP ! POL @ CP @ POL @ PPOL-SIZE@ MOVE "
        "2 PF CP @ PPOL-PROFILE! . PF CP @ PPOL-PROFILE? . PF POL @ PPOL-PROFILE? . "
        "CP @ FREE CR",
    ])
    assert rows == [
        f"{AAP_OK} -1 desk.chat-only",
        f"{AAP_OK} -1 desk.practice-read",
        f"{AAP_OK} -1 desk.practice-assist",
        f"{AAP_OK} -1 desk.practice-library-burrow",
        f"{AAP_INVALID} 0",
        "-1 0 0",
        f"{AAP_OK} -1 0",
    ]


def test_the_service_runs_its_hosts_callbacks(forth):
    rows = numbers(forth, [
        "AS AUTHSVC-VALID? . 2 PF AS AUTHSVC-PRESET . PF AS AUTHSVC-PROFILE? . "
        "5 PF AS AUTHSVC-PRESET . CR",
        # A service its host never filled refuses everything.
        "ZS AUTHSVC-SIZE 0 FILL ZS AUTHSVC-VALID? . 0 AUTHSVC-VALID? . "
        "1 PF ZS AUTHSVC-PRESET . PF ZS AUTHSVC-PROFILE? . "
        "7 PF ZS AUTHSVC-COMPILE . . . . CR",
    ])
    assert rows == [
        [-1, AAP_OK, -1, AAP_INVALID],
        [0, 0, AAP_UNAVAILABLE, 0, AUTH_DENIED, 0, 0, 0],
    ]


def test_a_run_from_the_authority_is_the_agents_own(forth):
    rows = numbers(forth, [
        "1 PF AS AUTHSVC-PRESET DROP 0 MODE ! 3 ROOM ! AVAILABLE AV ! 41 FROM . "
        "RUN @ MRUN-ACTIVE? . RUN @ MRUN.CONTEXT @ CHILD @ = . "
        "RUN @ MRUN.CONTEXT @ CTX.PRACTICE @ HD = . "
        "RUN @ MRUN.FACET CFACET.COUNT @ . SEEN-RUN @ . SEEN-PROFILE @ PF = . CR",
        # The run keeps its own copy; freeing it gives back all the service
        # and the run took.
        "RUN @ MRUN.MANDATE MAND.ID MD MAND.ID RID= . "
        "RUN @ MRUN-FREE AVAILABLE AV @ - . CR",
    ])
    assert rows == [
        [RUN_OK, -1, -1, -1, 3, 41, -1],
        [-1, 0],
    ]


def test_the_services_refusals_and_a_refused_run_free_what_was_made(forth):
    rows = numbers(forth, [
        "1 PF AS AUTHSVC-PRESET DROP 3 ROOM ! AVAILABLE AV ! "
        "1 MODE ! 42 FROM . RUN @ . 2 MODE ! 43 FROM . RUN @ . "
        "3 MODE ! 44 FROM . RUN @ . CR",
        # The Mandate names another Practice: the run refuses, and the child
        # and the facet the service compiled are freed.
        "4 MODE ! 45 FROM . RUN @ . AVAILABLE AV @ - . 0 MODE ! CR",
    ])
    assert rows == [
        [RUN_NOMEM, 0, RUN_DENIED, 0, RUN_INVALID, 0],
        [RUN_INVALID, 0, 0],
    ]
