#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""tui/applets/desk/review-surface.f: Desk's review of what leaves.

The suite drives the screen's state without a screen, as Desk binds it:
the card that holds what the operation would do and its exact text, which
the selection passes over, then Refuse, then Send; the choice each row and
Escape keep for Desk; and the title and text the screen shows, borrowed
from Desk.  Desk's holding and sending of the request run in test_desk.py;
the overlay's drawing runs in Desk's smokes.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth


PRELUDE = r"""
CREATE RS-RAW _RVS-SIZE 7 + ALLOT  RS-RAW 7 + -8 AND CONSTANT RS
CREATE RI COMP-INST ALLOT  RI COMP-INST 0 FILL  RS RI CINST.STATE !
VARIABLE RRGN  VARIABLE RLIST
: TITLE$  ( -- a u ) S" Send post" ;
: ACTION$  ( -- a u ) S" Post to Bluesky as @alice.test" ;
: TEXT$  ( -- a u ) S" First line" ;
\ The screen's state, bound as Desk binds it, with its list.
: SCREEN-ON  ( -- )
    RS _RVS-SIZE 0 FILL
    TITLE$ ACTION$ TEXT$ 0 RI RVS-BIND
    0 0 8 60 RGN-NEW DUP RRGN !
    ['] _RVS-KEY ['] _RVS-FIELD LST-NEW DUP RLIST !
    LST-CARDS LST-UNTRUSTED OR OVER LST-MODE!
    ['] _RVS-ROW OVER LST-ROW-FLAGS!
    ['] _RVS-OPENED OVER LST-ON-OPEN
    _RVS-COLUMNS 2 2 PICK LST-COLUMNS!
    RS OVER LST-CONTEXT!  3 OVER LST-ROWS!  1 OVER LST-SELECT  RS _RVS.LIST ! ;
: SCREEN-OFF  ( -- )
    RLIST @ ?DUP IF LST-FREE THEN 0 RLIST !  0 RS _RVS.LIST !
    RRGN @ ?DUP IF RGN-FREE THEN 0 RRGN ! ;
: ROWS.  ( -- )
    3 0 DO I 0 RLIST @ _RVS-FIELD TYPE ." /" I 1 RLIST @ _RVS-FIELD TYPE ." |" LOOP CR ;
: FLAGS.  ( -- ) 3 0 DO I RLIST @ _RVS-ROW . LOOP CR ;
: OPEN-ROW  ( index -- ) RLIST @ _RVS-OPENED ;
: CHOICE.  ( -- ) RI RVS-CHOICE . CR ;
CREATE EV 24 ALLOT
: EV!  ( code -- ev ) KEY-T-SPECIAL EV ! EV 8 + ! 0 EV 16 + ! EV ;
\ A key the screen takes, and one the list takes, as UIDL gives it.
: KEY-EV  ( code -- handled? ) EV! RI _RVS-EVENT ;
: LIST-KEY  ( code -- ) EV! RLIST @ WDG-HANDLE DROP ;
"""

SUITE = NativeForth(("tui/applets/desk/review-surface.f",),
                    prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def run(forth, lines: list[str]) -> list[str]:
    output = forth.run(lines, 400_000_000).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.rstrip() for line in output.replace("\r", "").split("\n")
            if line.strip()]


def test_the_review_shows_the_action_and_the_text_then_refuse_first(forth):
    rows = run(forth, [
        "SCREEN-ON ROWS. FLAGS. RLIST @ LST-SELECTED . CHOICE.",
        # The selection passes over the text's card: up from Refuse stays.
        "KEY-UP LIST-KEY RLIST @ LST-SELECTED . KEY-DOWN LIST-KEY "
        "RLIST @ LST-SELECTED . CR SCREEN-OFF",
        # The title and the text are the screen's once it is shown.
        "SCREEN-ON RS _RVS.TITLE-A @ RS _RVS.TITLE-U @ TYPE CR SCREEN-OFF",
    ])
    assert rows == [
        "Post to Bluesky as @alice.test/First line|Refuse/|Send/|",
        f"{8} 0 0",
        "1 0",
        "1 2",
        "Send post",
    ]


def test_each_answer_is_kept_for_desk(forth):
    rows = run(forth, [
        "SCREEN-ON 1 OPEN-ROW CHOICE. SCREEN-OFF",
        "SCREEN-ON 2 OPEN-ROW CHOICE. SCREEN-OFF",
        # Escape refuses; another key leaves the choice to the list.
        "SCREEN-ON KEY-ESC KEY-EV . CHOICE. SCREEN-OFF",
        "SCREEN-ON KEY-DOWN KEY-EV . CHOICE. SCREEN-OFF",
    ])
    assert rows == ["1", "2", "-1 1", "0 0"]
