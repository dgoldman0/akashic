#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The component registry's tables grow with what they hold (registry.f).

The registry once held 32 component types and 64 live instances, and a
component 64 capabilities.  Here one registry takes 100 types and 300
instances, finds each one again, removes instances from the middle and
the end, and stays valid throughout, its instance table going back to
memory with its last instance; a component declares 200
capabilities, each found by its id; and a request for room no memory can
hold is refused with CREG-E-NOMEM and leaves the registry as it was.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth


PRELUDE = r"""
: N.  ( n -- ) NUM>STR TYPE SPACE ;
VARIABLE REG  VARIABLE DESCS  VARIABLE IDS  VARIABLE INSTS  VARIABLE CAPS  VARIABLE CAP-IDS
100 CONSTANT TYPES  300 CONSTANT LIVE  200 CONSTANT CAP-N
CREATE ONE COMP-DESC ALLOT
\ "t" or "c" and four digits, written at ADDR.
: ID!  ( n c addr -- ) TUCK C! 1+ 4 0 DO OVER 10 MOD 48 + OVER 3 I - + C! SWAP 10 / SWAP LOOP 2DROP ;
: DESC  ( i -- desc ) COMP-DESC * DESCS @ + ;
: ID  ( i -- a ) 8 * IDS @ + ;
: INST  ( i -- a ) 8 * INSTS @ + ;
: SETUP  ( -- )
    CREG-NEW DROP REG !
    TYPES COMP-DESC * ALLOCATE DROP DESCS !  TYPES 8 * ALLOCATE DROP IDS !
    LIVE 8 * ALLOCATE DROP INSTS !
    TYPES 0 DO
        I DESC COMP-DESC-INIT  I 116 I ID ID!
        I ID I DESC COMP.ID-A !  5 I DESC COMP.ID-U !
    LOOP ;
SETUP
: ADD-TYPES  ( -- ) TYPES 0 DO I DESC REG @ CREG-TYPE+ N. LOOP ;
: FIND-TYPES  ( -- flag )
    -1 TYPES 0 DO I ID 5 REG @ CREG-TYPE-FIND I DESC = AND LOOP ;
: ADD-LIVE  ( -- )
    LIVE 0 DO I TYPES MOD DESC CINST-NEW DROP DUP I INST ! REG @ CREG-INST+ N. LOOP ;
: FIND-LIVE  ( -- flag )
    -1 LIVE 0 DO
        I INST @ DUP CINST.ID @ SWAP CINST.GENERATION @ REG @ CREG-INST-FIND
        I INST @ = AND
    LOOP ;
: SHAPE.  ( -- )
    REG @ CREG.TYPE-N @ N. REG @ CREG.INST-N @ N. REG @ CREG-VALID? N. ;
\ A component of CAP-N capabilities, copies of one with ids of their own.
: CAP  ( i -- cap ) CAP-DESC * CAPS @ + ;
: CAP-ID  ( i -- a ) 8 * CAP-IDS @ + ;
: CAPS!  ( -- )
    CAP-N CAP-DESC * ALLOCATE DROP CAPS !  CAP-N 8 * ALLOCATE DROP CAP-IDS !
    CAP-N 0 DO
        I CAP CAP-DESC-INIT CAP-K-COMMAND I CAP CAP.KIND !
        I 99 I CAP-ID ID!  I CAP-ID I CAP CAP.ID-A !  5 I CAP CAP.ID-U !
    LOOP
    ONE COMP-DESC-INIT S" org.akashic.test.many-caps" ONE COMP.ID-U ! ONE COMP.ID-A !
    0 CAP ONE COMP.CAPS-A !  CAP-N ONE COMP.CAPS-N ! ;
: KEPT?  ( -- flag )
    -1 299 1 DO
        I 150 <> IF
            I INST @ DUP CINST.ID @ SWAP CINST.GENERATION @ REG @ CREG-INST-FIND
            I INST @ = AND
        THEN
    LOOP ;
: EMPTY  ( -- ) LIVE 0 DO I INST @ REG @ CREG-INST- DROP LOOP ;
: CAPS-FOUND  ( -- flag )
    -1 CAP-N 0 DO I CAP-ID 5 ONE COMP-CAP-FIND I CAP = AND LOOP ;
"""

SUITE = NativeForth(
    ("runtime/registry.f",),
    prelude=tuple(PRELUDE.strip().splitlines()),
)


@pytest.fixture()
def forth():
    return SUITE.shared()


def run(forth, lines: list[str]) -> list[str]:
    output = forth.run(lines, 4_000_000_000).decode()
    assert "??" not in output, output[-2000:]
    return output.split()


def test_types_and_instances_past_the_old_bounds(forth):
    assert run(forth, ["ADD-TYPES"]) == ["0"] * 100
    assert run(forth, ["ADD-LIVE"]) == ["0"] * 300
    assert run(forth, ["SHAPE."]) == ["100", "300", "-1"]
    assert run(forth, ["FIND-TYPES N. FIND-LIVE N."]) == ["-1", "-1"]
    # A type and an instance already there are refused as duplicates.
    assert run(forth, ["0 DESC REG @ CREG-TYPE+ N. 0 INST @ REG @ CREG-INST+ N."]) == ["3", "3"]


def test_removing_instances_keeps_the_rest(forth):
    run(forth, ["ADD-TYPES", "ADD-LIVE"])
    # The middle, then the last, then the first.
    assert run(forth, ["150 INST @ REG @ CREG-INST- N. 299 INST @ REG @ CREG-INST- N. "
                       "0 INST @ REG @ CREG-INST- N."]) == ["0", "0", "0"]
    assert run(forth, ["SHAPE."]) == ["100", "297", "-1"]
    assert run(forth, ["150 INST @ REG @ CREG-INST- N."]) == ["4"]   # NOT-FOUND
    assert run(forth, ["KEPT? N."]) == ["-1"]
    # With its last instance gone, the registry holds no instance table.
    assert run(forth, ["EMPTY SHAPE. REG @ CREG.INST-CAP @ N. REG @ CREG.INSTANCES N."]) == [
        "100", "0", "-1", "0", "0"]


def test_room_memory_cannot_hold_is_refused(forth):
    run(forth, ["ADD-TYPES"])
    assert run(forth, ["1152921504606846976 REG @ CREG-TYPE-ROOM N. SHAPE."]) == [
        "1", "100", "0", "-1"]
    assert run(forth, ["1152921504606846976 REG @ CREG-INST-ROOM N. SHAPE."]) == [
        "1", "100", "0", "-1"]
    assert run(forth, ["FIND-TYPES N."]) == ["-1"]


def test_a_component_of_many_capabilities(forth):
    run(forth, ["CAPS!"])
    assert run(forth, ["ONE COMP-CAPS-VALID? N. CAPS-FOUND N."]) == ["-1", "-1"]
    assert run(forth, ["ONE REG @ CREG-TYPE+ N."]) == ["0"]
