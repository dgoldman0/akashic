#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Library's resident holds Library's store, lends it to the lens, and
paces the store's upkeep.

tui/applets/library/resident.f runs in the native simulator over the RAM
volume of the realize suite (test_library_realize.py), whose root is the
home of Library's stores; Library's realize word first makes a store there
holding a collection of two captures, which leaves the store upkeep to
take.  The resident opens over an activation whose store set has that
home, as Desk opens it, with an instance that has no endpoint, so it
publishes nothing.  The suite checks that it opens the store and lends its
runtime through its export; that its first tick looks for upkeep and takes
steps at each tick while upkeep is under way; that once none is, a tick
waits for the next look and costs almost nothing, where a look costs
millions of cycles, as the owner runtime paces upkeep
(LIBRARY-RUNTIME-UPKEEP); and that closing gives the runtime back.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth
from test_library_realize import PRELUDE as REALIZE_PRELUDE

PRELUDE = REALIZE_PRELUDE + r"""
CREATE FI COMP-INST ALLOT  FI COMP-INST 0 FILL
CREATE ACT-RAW RACT-SIZE 7 + ALLOT  ACT-RAW 7 + -8 AND CONSTANT ACT
VARIABLE ST
\ Opens the resident as Desk does: its state zeroed, over an activation
\ whose store set has Library's home.
: T-RESIDENT  ( -- )
    ACT RACT-SIZE 0 FILL  T-SET @ ACT RACT.STORE !  FI ACT RACT.INSTANCE !
    LIBRARY-RESIDENT RES.STATE-SIZE @ DUP ALLOCATE THROW DUP ST ! SWAP 0 FILL
    ACT ST @ LIBRARY-RESIDENT RES-OPEN .
    ST @ _LBR.RUNTIME @ LIBRARY-RUNTIME-READY? .
    FI ST @ 0 LIBRARY-RESIDENT RES-EXPORT RES-EXPORT-GET ST @ _LBR.RUNTIME @ = . CR ;
VARIABLE C0
\ One tick: what it cost in cycles, and whether upkeep is under way.
: T-TICK  ( -- )
    PERF-CYCLES C0 ! ST @ LIBRARY-RESIDENT RES-TICK DROP PERF-CYCLES C0 @ - .
    ST @ _LBR.RUNTIME @ _LOR-UNDER-WAY + @ . CR ;
\ Makes the next look due now.
: T-LOOK-DUE  ( -- ) 0 ST @ _LBR.RUNTIME @ _LOR-NEXT-LOOK + ! ;
: T-RESIDENT-CLOSE  ( -- )
    ST @ LIBRARY-RESIDENT RES-CLOSE ST @ _LBR.RUNTIME @ . ST @ FREE CR ;
"""

SUITE = NativeForth(("tui/applets/library/realize.f", "tui/applets/library/resident.f"),
                    prelude=tuple(PRELUDE.strip().splitlines()),
                    load_steps=8_000_000_000)

# A look runs the store's checks; a tick that waits runs a clock reading.
LOOK_CYCLES = 1_000_000
WAIT_CYCLES = 100_000
TICKS = 8


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def lines_of(forth, program: list[str], max_steps: int = 6_000_000_000) -> list[str]:
    output = forth.run(program, max_steps).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


def test_the_resident_lends_the_store_and_paces_its_upkeep(forth):
    rows = lines_of(forth, [
        'S" # Orbits Kepler." S" /seeds/orbits.md" T-WRITE',
        'S" Moons of Jupiter" S" /seeds/moons.txt" T-WRITE',
        'S" corpus" T-REQ S" /seeds" T-SEED T-REALIZE',
        "T-RESIDENT",
        *["T-TICK"] * TICKS,
        "T-LOOK-DUE T-TICK",
        "T-RESIDENT-CLOSE",
    ])
    assert rows[0] == "0"
    # It opened the store, which is loaded, and lends its runtime.
    assert rows[1] == "0 -1 -1"
    ticks = [tuple(int(n) for n in row.split()) for row in rows[2:2 + TICKS]]
    # The first tick looks; steps follow at each tick while upkeep is
    # under way, and once none is, each tick waits for the next look.
    assert ticks[0][0] > LOOK_CYCLES, ticks
    settled = next(i for i, (_, under_way) in enumerate(ticks) if not under_way)
    assert all(cost > LOOK_CYCLES for cost, _ in ticks[:settled + 1]), ticks
    assert all(cost < WAIT_CYCLES and not under_way
               for cost, under_way in ticks[settled + 1:]), ticks
    assert settled < TICKS - 1, ticks
    # A look that comes due finds nothing under way.
    cost, under_way = (int(n) for n in rows[2 + TICKS].split())
    assert cost > LOOK_CYCLES and not under_way
    # Closed, it gives its runtime back.
    assert rows[3 + TICKS] == "0"
