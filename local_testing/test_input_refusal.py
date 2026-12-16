#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""An input says what it refuses, and a growing prompt takes long text
(tui/widgets/input.f, tui/widgets/prompt.f).

Daybook's, Grid's, Library's and Pad's prompts once kept their text in
fixed buffers of 256 to 4,096 bytes and dropped keystrokes past them.  A
prompt that grows takes a 6,000-byte text opened in it, whole.  A fixed
input full of text refuses a keystroke and tells INP-REFUSE-XT it is
full, and typing over its whole selection still fits; a growing one
that memory refuses tells it is memory, with its text as it was, and
takes the same keystroke once memory returns.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth


PRELUDE = r"""
: N.  ( n -- ) . ;
VARIABLE HOGS  VARIABLE W  VARIABLE PR  VARIABLE TOLD  VARIABLE WHY
CREATE EV 24 ALLOT  CREATE SMALL 4 ALLOT  CREATE LONG 6000 ALLOT
\ Takes every block memory has, as a chain through each block's first cell.
: HOG  ( -- )
    0 HOGS !
    65536 BEGIN DUP 16 >= WHILE
        DUP ALLOCATE IF DROP 2/ ELSE HOGS @ OVER ! HOGS ! THEN
    REPEAT DROP ;
: UNHOG  ( -- ) BEGIN HOGS @ ?DUP WHILE DUP @ HOGS ! FREE REPEAT ;
: REFUSED  ( widget reason -- ) WHY ! DROP 1 TOLD +! ;
' REFUSED INP-REFUSE-XT !
: CHAR-KEY  ( cp widget -- )
    >R KEY-T-CHAR EV ! EV 8 + ! 0 EV 16 + ! EV R> WDG-HANDLE DROP ;
: TYPE-RUN  ( n widget -- ) SWAP 0 ?DO I 26 MOD 97 + OVER CHAR-KEY LOOP DROP ;
: TEXT.  ( widget -- ) INP-GET-TEXT TYPE SPACE ;
: LONG-TEXT  ( -- ) 6000 0 DO I 26 MOD 97 + LONG I + C! LOOP ;
"""

SUITE = NativeForth(
    ("tui/widgets/prompt.f",),
    prelude=tuple(PRELUDE.strip().splitlines()),
    external_size=8 << 20,
)


@pytest.fixture()
def forth():
    return SUITE.shared()


def run(forth, lines: list[str]) -> list[str]:
    output = forth.run(lines, 4_000_000_000).decode("latin-1")
    assert "??" not in output, output[-2000:]
    return output.split()


def test_a_growing_prompt_takes_long_text(forth):
    assert run(forth, [
        "80 24 SCR-NEW SCR-USE 23 0 1 40 RGN-NEW 0 0 PRM-NEW DUP PR ! PRM-GROWS!",
        "LONG-TEXT S\" Edit:\" LONG 6000 PR @ PRM-SHOW",
        "PR @ PRM-GET-TEXT NIP N. PR @ PRM-GET-TEXT LONG 6000 COMPARE N.",
    ]) == ["6000", "0"]


def test_a_full_input_says_it_is_full(forth):
    assert run(forth, [
        "0 TOLD ! 23 0 1 40 RGN-NEW SMALL 4 INP-NEW W ! W @ WDG-FOCUS-SET",
        "5 W @ TYPE-RUN W @ TEXT. TOLD @ N. WHY @ INP-R-FULL = N.",
        # Typing over a selection takes the room left once it is gone.
        "W @ _INP-SELECT-ALL 120 W @ CHAR-KEY W @ TEXT. TOLD @ N.",
    ]) == ["abcd", "1", "-1", "x", "1"]


def test_a_growing_input_says_memory_refused_it(forth):
    assert run(forth, [
        "0 TOLD ! 23 0 1 40 RGN-NEW 0 0 INP-NEW W ! W @ INP-GROWS! W @ WDG-FOCUS-SET",
        "64 W @ TYPE-RUN W @ INP-GET-TEXT NIP N. TOLD @ N.",
        # Its 64 bytes are full; the next character needs a larger buffer.
        "HOG 120 W @ CHAR-KEY UNHOG W @ INP-GET-TEXT NIP N.",
        "TOLD @ N. WHY @ INP-R-MEMORY = N.",
        "120 W @ CHAR-KEY W @ INP-GET-TEXT NIP N. TOLD @ N.",
    ]) == ["64", "0", "64", "1", "-1", "65", "1"]
