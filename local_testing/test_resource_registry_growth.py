#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The resource registry's entries grow with what it holds (resource-registry.f).

The registry once held 64 publications inline.  Here one registry
publishes 100 live instances, finds and resolves each one again, removes
entries from the middle and both ends while the rest stay resolvable, and
gives its table back to memory with its last entry.  A publication that
needs a larger table memory cannot hold is refused with RREG-S-NOMEM and
leaves the registry as it was.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth


OK, NOMEM, DUPLICATE, NOT_FOUND = 0, 2, 3, 4

PRELUDE = r"""
: N.  ( n -- ) NUM>STR TYPE SPACE ;
VARIABLE CTX  VARIABLE CREG  VARIABLE RREG  VARIABLE INSTS  VARIABLE RIDS
VARIABLE HOGS
100 CONSTANT LIVE
CREATE DESC COMP-DESC ALLOT
CREATE REF RREF-SIZE ALLOT
: INST  ( i -- inst ) 8 * INSTS @ + @ ;
: RID  ( i -- rid ) RID-SIZE * RIDS @ + ;
: SETUP  ( -- )
    7 CTX-NEW DROP CTX !  CTX-F-ACTIVE CTX @ CTX.FLAGS !
    CREG-NEW DROP CREG !
    DESC COMP-DESC-INIT
    S" org.akashic.test.rreg" DESC COMP.ID-U ! DESC COMP.ID-A !
    S" 1.0.0" DESC COMP.VERSION-U ! DESC COMP.VERSION-A !
    DESC CREG @ CREG-TYPE+ DROP
    LIVE 8 * ALLOCATE DROP INSTS !  LIVE RID-SIZE * ALLOCATE DROP RIDS !
    LIVE 0 DO
        DESC CINST-NEW DROP DUP I 8 * INSTS @ + ! CREG @ CREG-INST+ DROP
        I RID RID-CLEAR  I 1+ I RID !
    LOOP
    CREG @ CTX @ RREG-NEW DROP RREG ! ;
SETUP
: PUBLISH  ( i -- status ) DUP RID SWAP INST CTX @ RREG @ RREG-PUBLISH ;
: UNPUBLISH  ( i -- status ) RID CTX @ RREG @ RREG-UNPUBLISH ;
: PUBLISH-ALL  ( -- ) LIVE 0 DO I PUBLISH N. LOOP ;
\ Whether entry I resolves to its own instance.
: LIVE?  ( i -- flag )
    DUP RID CTX @ REF RREG @ RREG-REF 0= SWAP
    REF CTX @ RREG @ RREG-RESOLVE 0= SWAP ROT INST = AND AND ;
: ALL-LIVE?  ( -- flag ) -1 LIVE 0 DO I LIVE? AND LOOP ;
: SHAPE.  ( -- ) RREG @ RREG.COUNT @ N. RREG @ RREG-VALID? N. ;
\ Whether every entry but the first, the 51st and the last still resolves.
: KEPT?  ( -- flag ) -1 99 1 DO I 50 <> IF I LIVE? AND THEN LOOP ;
: EMPTY  ( -- ) 99 1 DO I 50 <> IF I UNPUBLISH DROP THEN LOOP ;
: EIGHT  ( -- ) 8 0 DO I PUBLISH DROP LOOP ;
: EIGHT-LIVE?  ( -- flag ) -1 8 0 DO I LIVE? AND LOOP ;
: TABLE.  ( -- ) RREG @ RREG.ENTRIES @ 0<> N. RREG @ RREG.ENTRIES RTAB.ROOM @ N. ;
\ Takes every block memory has, as a chain through each block's first cell.
: HOG  ( -- )
    0 HOGS !
    65536 BEGIN DUP 16 >= WHILE
        DUP ALLOCATE IF DROP 2/ ELSE HOGS @ OVER ! HOGS ! THEN
    REPEAT DROP ;
: UNHOG  ( -- ) BEGIN HOGS @ ?DUP WHILE DUP @ HOGS ! FREE REPEAT ;
"""

SUITE = NativeForth(
    ("runtime/resource-registry.f",),
    prelude=tuple(PRELUDE.strip().splitlines()),
    external_size=8 << 20,
)


@pytest.fixture()
def forth():
    return SUITE.shared()


def run(forth, lines: list[str]) -> list[str]:
    output = forth.run(lines, 4_000_000_000).decode()
    assert "??" not in output, output[-2000:]
    return output.split()


def test_publications_past_the_old_bound(forth):
    assert run(forth, ["PUBLISH-ALL"]) == [str(OK)] * 100
    assert run(forth, ["SHAPE. ALL-LIVE? N."]) == ["100", "-1", "-1"]
    # A resource or an instance already published is refused.
    assert run(forth, ["0 PUBLISH N. 0 RID 1 INST CTX @ RREG @ RREG-PUBLISH N."]) == [
        str(DUPLICATE), str(DUPLICATE)]


def test_unpublishing_keeps_the_rest_and_gives_the_table_back(forth):
    run(forth, ["PUBLISH-ALL"])
    # The middle, then the last, then the first.
    assert run(forth, ["50 UNPUBLISH N. 99 UNPUBLISH N. 0 UNPUBLISH N."]) == [
        str(OK), str(OK), str(OK)]
    assert run(forth, ["SHAPE. 50 UNPUBLISH N."]) == ["97", "-1", str(NOT_FOUND)]
    assert run(forth, ["KEPT? N. 50 LIVE? N. 0 LIVE? N."]) == ["-1", "0", "0"]
    # With its last entry gone, the registry holds no table.
    assert run(forth, ["EMPTY SHAPE. TABLE."]) == ["0", "-1", "0", "0"]
    assert run(forth, ["7 PUBLISH N. SHAPE. 7 LIVE? N."]) == [str(OK), "1", "-1", "-1"]


def test_a_publication_memory_cannot_hold_is_refused(forth):
    # Eight entries fill the first table, so a ninth must grow it.
    run(forth, ["EIGHT"])
    assert run(forth, ["SHAPE. TABLE."]) == ["8", "-1", "-1", "8"]
    assert run(forth, ["HOG 8 PUBLISH UNHOG N. SHAPE. TABLE."]) == [
        str(NOMEM), "8", "-1", "-1", "8"]
    assert run(forth, ["EIGHT-LIVE? N. 8 LIVE? N."]) == ["-1", "0"]
    assert run(forth, ["8 PUBLISH N. SHAPE. 8 LIVE? N."]) == [str(OK), "9", "-1", "-1"]
