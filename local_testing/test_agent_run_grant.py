#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""One-use grants for a delegated run's requests (interop/run-grant.f).

A run grants a request its facet allows with the flags asked for, while
its Mandate is active; a grant on the Mandate's say alone is only for
observing; a grant lasts a minute and never past the run's deadline; and
it is bound to the exact request, so the bus consumes it once.  A second
run's facet narrows its find to the place work (interop/capability-facet.f):
the run grants a find inside work, and refuses one in another place or on
a path that climbs out of work, setting the scope's error on the request.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth


PRELUDE = r"""
CREATE HD-RAW PHEAD-SIZE 7 + ALLOT  HD-RAW 7 + -8 AND CONSTANT HD
VARIABLE ROOT  VARIABLE CHILD  VARIABLE AM
CREATE MD-RAW MAND-SIZE 7 + ALLOT  MD-RAW 7 + -8 AND CONSTANT MD
CREATE FC-RAW 3 CFACET-BYTES 7 + ALLOT  FC-RAW 7 + -8 AND CONSTANT FC
HD PHEAD-INIT HD PHEAD.ID 32 4 FILL HD PHEAD.CURRENT-ROOT 32 9 FILL
777 CTX-NEW THROW ROOT !  HD ROOT @ CTX.PRACTICE !
\ Two operations on target 5, generation 1: one that observes, one that
\ mutates.
CREATE READ-CAP CAP-DESC ALLOT  READ-CAP CAP-DESC-INIT
CREATE WRITE-CAP CAP-DESC ALLOT  WRITE-CAP CAP-DESC-INIT
CREATE SAVE-CAP CAP-DESC ALLOT  SAVE-CAP CAP-DESC-INIT
: READ$  ( -- a u ) S" doc.read" ;  : WRITE$  ( -- a u ) S" doc.write" ;
: SAVE$  ( -- a u ) S" doc.save" ;
SAVE$ SAVE-CAP CAP.ID-U ! SAVE-CAP CAP.ID-A !
CAP-E-MUTATE SAVE-CAP CAP.EFFECTS !  CAP-K-COMMAND SAVE-CAP CAP.KIND !
CFENTRY-F-INVOKE CFENTRY-F-REVIEW-COMMIT OR CONSTANT REVIEWED
READ$ READ-CAP CAP.ID-U ! READ-CAP CAP.ID-A !
CAP-E-OBSERVE READ-CAP CAP.EFFECTS !  CAP-K-RESOURCE READ-CAP CAP.KIND !
WRITE$ WRITE-CAP CAP.ID-U ! WRITE-CAP CAP.ID-A !
CAP-E-MUTATE WRITE-CAP CAP.EFFECTS !  CAP-K-COMMAND WRITE-CAP CAP.KIND !
CFENTRY-F-INVOKE CFENTRY-F-AUTO-OBSERVE OR CONSTANT AUTO-READ
\ A run whose facet lets it read target 5 automatically, invoke a write
\ of it, and save it on review; its Mandate is read-only.
: AUTHORITY  ( -- )
    ROOT @ CTX-CHILD-NEW THROW DUP CHILD !
    CTX.FLAGS DUP @ CTX-F-ACTIVE OR SWAP !
    3 FC CFACET-INIT
    FC CFACET.ID 32 21 FILL
    HD PHEAD.ID FC CFACET.PRACTICE-ID RID-COPY
    ROOT @ CTX.EPOCH @ FC CFACET.EPOCH !
    CHILD @ CTX.ID @ FC CFACET.CONTEXT-ID !
    CHILD @ CTX.GENERATION @ FC CFACET.CONTEXT-GEN !
    1 FC CFACET.REVISION !
    5 1 CAP-E-OBSERVE AUTO-READ 4096 READ$ FC CFACET-ADD THROW
    5 1 CAP-E-MUTATE CFENTRY-F-INVOKE 4096 WRITE$ FC CFACET-ADD THROW
    5 1 CAP-E-MUTATE REVIEWED 4096 SAVE$ FC CFACET-ADD THROW
    MD MAND-INIT
    MD MAND.ID 32 22 FILL
    HD PHEAD.ID MD MAND.PRACTICE-ID RID-COPY
    FC CFACET.ID MD MAND.INPUT-FACET-ID RID-COPY
    FC CFACET.ID MD MAND.DISCLOSURE-FACET-ID RID-COPY
    ROOT @ CTX.EPOCH @ MD MAND.ACTIVATION-EPOCH !
    CPRINC-AGENT MD MAND.PRINCIPAL !
    CHILD @ CTX.ID @ MD MAND.CONTEXT-ID !
    CHILD @ CTX.GENERATION @ MD MAND.CONTEXT-GENERATION !
    CAP-E-OBSERVE CAP-E-MUTATE OR MD MAND.EFFECTS !
    MAND-D-READ-ONLY MD MAND.DISPOSITION !
    600000 MD MAND.TIME-BUDGET-MS !
    4096 MD MAND.DISCLOSURE-BUDGET !
    HD CHILD @ MD FC MRUN-NEW THROW AM ! ;
AUTHORITY
CREATE SECRET 32 ALLOT  SECRET 32 7 FILL
VARIABLE BUS  VARIABLE TAB  VARIABLE BARE
: BUSES  ( -- )
    0 0 CBUS-NEW THROW BUS !  777 SECRET AHT-NEW THROW TAB !
    TAB @ BUS @ CBUS-AUTHORITY!  0 0 CBUS-NEW THROW BARE ! ;
BUSES
VARIABLE REQ
CBR-NEW THROW REQ !
\ The request: the Agent asks CAP of target ID, generation 1.
: ASK  ( cap id -- )
    REQ @ CBR.TARGET-ID ! 1 REQ @ CBR.TARGET-GEN ! REQ @ CBR.CAP !
    CPRINC-AGENT REQ @ CBR.PRINCIPAL !
    CHILD @ CTX.ID @ REQ @ CBR.CONTEXT-ID !
    CHILD @ CTX.GENERATION @ REQ @ CBR.CONTEXT-GEN !
    777 REQ @ CBR.EPOCH !
    MD MAND.ID REQ @ CBR.MANDATE-ID RID-COPY
    REQ @ CBR.INVOCATION-ID 32 9 FILL
    REQ @ CBR.HANDLE IH-INIT ;
: ISSUE  ( grant-flags facet-flags -- status ) REQ @ AM @ BUS @ RGRANT-ISSUE ;
CREATE BIND AUTH-BINDING-SIZE ALLOT
\ The bus consuming the request's grant now: the grant and the status.
: CONSUME  ( -- grant status )
    REQ @ BIND CBR-AUTH-BIND! THROW
    MS@ BIND REQ @ CBR.HANDLE TAB @ AHT-CONSUME ;
\ A second run, whose facet narrows a find of target 5 to the place work.
CREATE FIND-CAP CAP-DESC ALLOT  FIND-CAP CAP-DESC-INIT
CREATE S-RES CS-SIZE ALLOT  S-RES CS-INIT CV-T-RESOURCE S-RES CS-ALLOW!
: FIND$  ( -- a u ) S" doc.find" ;
FIND$ FIND-CAP CAP.ID-U ! FIND-CAP CAP.ID-A !
CAP-E-OBSERVE FIND-CAP CAP.EFFECTS !  CAP-K-RESOURCE FIND-CAP CAP.KIND !
S-RES FIND-CAP CAP.IN-SCHEMA !
CREATE W-RAW CFSW-SIZE 7 + ALLOT  W-RAW 7 + -8 AND CONSTANT W
CREATE MD2-RAW MAND-SIZE 7 + ALLOT  MD2-RAW 7 + -8 AND CONSTANT MD2
VARIABLE FS  VARIABLE CHILD2  VARIABLE AM2  VARIABLE SAT  VARIABLE SU
: SCOPED-FACET  ( -- )
    W CFSW-INIT W CFSW-SPAN-BEGIN
    S" value" 0 0 0 0 W CFSW-TERM-BEGIN S" work" S" Work" W CFSW-PLACE+
    W CFSW-SPAN-END SU ! SAT !
    1 W CFSW-BYTES NIP CFACET-SCOPED-BYTES ALLOCATE THROW FS !
    1 W CFSW-BYTES NIP FS @ CFACET-SCOPED-INIT
    W CFSW-BYTES FS @ CFACET-SCOPE SWAP MOVE  W CFSW-FREE
    FS @ CFACET.ID 32 23 FILL  HD PHEAD.ID FS @ CFACET.PRACTICE-ID RID-COPY
    ROOT @ CTX.EPOCH @ FS @ CFACET.EPOCH !  1 FS @ CFACET.REVISION !
    CHILD2 @ CTX.ID @ FS @ CFACET.CONTEXT-ID !
    CHILD2 @ CTX.GENERATION @ FS @ CFACET.CONTEXT-GEN !
    5 1 CAP-E-OBSERVE AUTO-READ 4096 FIND$ FS @ CFACET-ADD THROW
    0 FS @ CFACET-NTH DUP SU @ SWAP CFENTRY.SCOPE-U ! SAT @ SWAP CFENTRY.SCOPE-AT ! ;
: AUTHORITY2  ( -- )
    ROOT @ CTX-CHILD-NEW THROW DUP CHILD2 !
    CTX.FLAGS DUP @ CTX-F-ACTIVE OR SWAP !
    SCOPED-FACET
    MD MD2 MAND-SIZE MOVE  MD2 MAND.ID 32 24 FILL
    FS @ CFACET.ID MD2 MAND.INPUT-FACET-ID RID-COPY
    FS @ CFACET.ID MD2 MAND.DISCLOSURE-FACET-ID RID-COPY
    CHILD2 @ CTX.ID @ MD2 MAND.CONTEXT-ID !
    CHILD2 @ CTX.GENERATION @ MD2 MAND.CONTEXT-GENERATION !
    HD CHILD2 @ MD2 FS @ MRUN-NEW THROW AM2 ! ;
AUTHORITY2
\ The request: the Agent asks the second run's find of target 5, with the
\ resource A U as its operand.
: ASK2  ( a u -- )
    REQ @ CBR.ARGS DUP CV-FREE CV-RESOURCE! THROW
    FIND-CAP 5 ASK
    CHILD2 @ CTX.ID @ REQ @ CBR.CONTEXT-ID !
    CHILD2 @ CTX.GENERATION @ REQ @ CBR.CONTEXT-GEN !
    MD2 MAND.ID REQ @ CBR.MANDATE-ID RID-COPY
    0 0 0 REQ @ CBR-ERROR! ;
: ISSUE2  ( -- status ) AGR-F-MANDATE-AUTO AUTO-READ REQ @ AM2 @ BUS @ RGRANT-ISSUE ;
: SCOPE-ERROR?  ( -- flag )
    REQ @ CBR.ERROR-A @ REQ @ CBR.ERROR-U @ RGRANT-SCOPE-ERROR$ STR-STR= ;
: OK?  ( status -- flag ) CBUS-S-OK = ;
: DENIED?  ( status -- flag ) CBUS-S-DENIED = ;
: INVALID?  ( status -- flag ) CBUS-S-INVALID = ;
"""

SUITE = NativeForth(("interop/run-grant.f",),
                    prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def run(forth, lines: list[str]) -> list[list[int]]:
    output = forth.run(lines, 400_000_000).decode("latin-1")
    assert "??" not in output and "not found" not in output, output[-2000:]
    return [[int(cell) for cell in line.split()]
            for line in output.replace("\r", "").split("\n") if line.strip()]


def test_a_run_grants_what_its_facet_allows(forth):
    rows = run(forth, [
        # Reading target 5 on the Mandate's say: the grant is in the
        # request's handle, bound to it, for a minute, and consumed once.
        "READ-CAP 5 ASK AGR-F-MANDATE-AUTO AUTO-READ ISSUE OK? . "
        "REQ @ CBR.HANDLE IH-VALID? . CONSUME OK? . DUP AGR.FLAGS @ AGR-F-MANDATE-AUTO = . "
        "AGR.EXPIRES @ MS@ - DUP 60000 <= SWAP 59000 > AND . "
        "CONSUME NIP OK? . DEPTH . CR",
        # The bus refuses the grant for any other request.
        "READ-CAP 5 ASK AGR-F-MANDATE-AUTO AUTO-READ ISSUE DROP "
        "REQ @ CBR.MANDATE-ID RID-CLEAR CONSUME NIP OK? . DEPTH . CR",
    ])
    assert rows == [[-1, -1, -1, -1, -1, 0, 0], [0, 0]]


def test_a_run_grants_nothing_else(forth):
    rows = run(forth, [
        # Another target, or flags the facet entry lacks.
        "READ-CAP 6 ASK AGR-F-MANDATE-AUTO AUTO-READ ISSUE DENIED? . "
        "REQ @ CBR.HANDLE IH-VALID? . "
        "READ-CAP 5 ASK AGR-F-REVIEWED-COMMIT CFENTRY-F-INVOKE CFENTRY-F-REVIEW-COMMIT OR "
        "ISSUE DENIED? . CR",
        # On the Mandate's say alone, a mutation is not granted, though
        # the facet lets the run invoke it.
        "WRITE-CAP 5 ASK AGR-F-MANDATE-AUTO CFENTRY-F-INVOKE ISSUE DENIED? . "
        "REQ @ CBR.HANDLE IH-VALID? . DEPTH . CR",
        # A reviewed commit the facet allows still needs the Mandate's
        # commit window, and a read-only Mandate has none.
        "SAVE-CAP 5 ASK AGR-F-REVIEWED-COMMIT REVIEWED ISSUE DENIED? . "
        "REQ @ CBR.HANDLE IH-VALID? . DEPTH . CR",
    ])
    assert rows == [[-1, 0, -1], [-1, 0, 0], [-1, 0, 0]]


def test_a_grant_ends_with_its_run(forth):
    rows = run(forth, [
        # A deadline sooner than a minute ends the grant with it.
        "READ-CAP 5 ASK MS@ 5000 + AM @ MRUN.DEADLINE-MS ! "
        "AGR-F-MANDATE-AUTO AUTO-READ ISSUE OK? . "
        "CONSUME OK? . AGR.EXPIRES @ AM @ MRUN.DEADLINE-MS @ = . CR",
        # A run past its deadline grants nothing.
        "READ-CAP 5 ASK -1 AM @ MRUN.DEADLINE-MS ! "
        "AGR-F-MANDATE-AUTO AUTO-READ ISSUE DENIED? . "
        "0 AM @ MRUN.DEADLINE-MS ! DEPTH . CR",
    ])
    assert rows == [[-1, -1, -1], [-1, 0]]


def test_what_a_grant_needs(forth):
    rows = run(forth, [
        # With no run, a request gets its grant without a Mandate's checks.
        "READ-CAP 6 ASK AGR-F-MANDATE-AUTO AUTO-READ REQ @ 0 BUS @ RGRANT-ISSUE OK? . "
        "CONSUME NIP OK? . CR",
        # A bus without an authority, or no request, gets none.
        "READ-CAP 5 ASK AGR-F-MANDATE-AUTO AUTO-READ REQ @ AM @ BARE @ RGRANT-ISSUE INVALID? . "
        "AGR-F-MANDATE-AUTO AUTO-READ 0 AM @ BUS @ RGRANT-ISSUE INVALID? . "
        "AGR-F-MANDATE-AUTO AUTO-READ REQ @ AM @ 0 RGRANT-ISSUE INVALID? . DEPTH . CR",
    ])
    assert rows == [[-1, -1], [-1, -1, -1, 0]]


@pytest.mark.parametrize(
    ("operand", "granted"),
    [
        ('S" vfs://work/notes/a.txt"', True),
        ('S" vfs://work/"', True),
        ('S" vfs://site/a.txt"', False),
        ('S" vfs://work/../a.txt"', False),
        ('S" akashic:resource:0303030303030303030303030303030303030303030303030303030303030303?revision=0"', False),
    ],
)
def test_a_run_grants_only_operands_within_its_scope(forth, operand, granted):
    rows = run(forth, [
        f": T-ASK {operand} ASK2 ; T-ASK ISSUE2 DUP OK? . DENIED? . "
        "REQ @ CBR.HANDLE IH-VALID? . SCOPE-ERROR? . DEPTH . CR",
    ])
    if granted:
        assert rows == [[-1, 0, -1, 0, 0]]
    else:
        assert rows == [[0, -1, 0, -1, 0]]


def test_a_facet_without_scopes_takes_any_operand(forth):
    rows = run(forth, [
        # The first run's read has no scope: an operand anywhere is its own.
        ': T-ARG S" vfs://site/a.txt" REQ @ CBR.ARGS DUP CV-FREE CV-RESOURCE! THROW ; '
        "T-ARG READ-CAP 5 ASK AGR-F-MANDATE-AUTO AUTO-READ ISSUE OK? . CONSUME NIP OK? . CR",
    ])
    assert rows == [[-1, -1]]
