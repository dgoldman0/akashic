#!/usr/bin/env python3
"""Desk's tables and texts sized to what they hold (desk.f, sandbox-surface.f).

Desk once kept 32 built-ins and 8 startup launches and dropped the rest
without a word, tiled at most 64 visible slots, cut a taskbar title at 128
bytes, and its sandbox screens cut the question at 192 bytes and every
other line at 160.  Here the tables grow with what a boot queues, and a
queue memory cannot hold throws ANS -59, which Desk words as memory; a
taskbar label holds its title's first ten cells whatever their bytes; a
screen's line holds all it says, or says that memory ran short; and an
input that refuses text, anywhere on the Desk, says why.
"""

from __future__ import annotations

import re
from pathlib import Path

import pytest

from native_forth import NativeForth


ROOT = Path(__file__).resolve().parents[1]
DESK = ROOT / "akashic" / "tui" / "applets" / "desk" / "desk.f"

PRELUDE = r"""
: N.  ( n -- ) . ;
VARIABLE HOGS
\ Takes every block memory has, as a chain through each block's first cell.
: HOG  ( -- )
    0 HOGS !
    65536 BEGIN DUP 16 >= WHILE
        DUP ALLOCATE IF DROP 2/ ELSE HOGS @ OVER ! HOGS ! THEN
    REPEAT DROP ;
: UNHOG  ( -- ) BEGIN HOGS @ ?DUP WHILE DUP @ HOGS ! FREE REPEAT ;
: TOAST$  ( -- a u ) _ASHELL-TOAST-MSG 2@ ;
CREATE PROBES 128 ALLOT
\ N built-ins, each a distinct address with its index as its flags.
: QUEUE-BUILTINS  ( n -- ) 0 ?DO PROBES I + I DESK-QUEUE-BUILTIN LOOP ;
: BUILTIN?  ( i -- flag )
    DUP _DESK-BUILTIN-ENTRY DUP @ 2 PICK PROBES + =
    SWAP 8 + @ ROT = AND ;
: QUEUE-LAUNCHES  ( n -- ) 0 ?DO PROBES 64 + I + DESK-QUEUE-LAUNCH LOOP ;
: LAUNCH?  ( i -- flag ) DUP _DESK-PEND-NTH SWAP PROBES 64 + + = ;
: ALL?  ( n xt -- flag )
    -1 ROT 0 ?DO OVER I SWAP EXECUTE AND LOOP NIP ;
: TRY-LAUNCH  ( desc -- ior ) ['] DESK-QUEUE-LAUNCH CATCH DUP IF NIP THEN ;
\ Launches of a built-in until the startup queue has no room left.
: FILL-PENDING  ( desc -- )
    BEGIN _DESK-PENDING RTAB.COUNT @ _DESK-PENDING RTAB.ROOM @ < WHILE
        DUP DESK-QUEUE-LAUNCH
    REPEAT DROP ;
\ A title of twelve cells, each an e with twenty combining acute accents:
\ 41 bytes a cell.
CREATE T-TITLE 600 ALLOT
: ACCENTED  ( -- a u )
    T-TITLE 12 0 DO
        [CHAR] e OVER C! 1+
        20 0 DO 0xCC OVER C! 1+ 0x81 OVER C! 1+ LOOP
    LOOP T-TITLE - T-TITLE SWAP ;
CREATE T-APP APP-DESC ALLOT
VARIABLE T-SLOT
\ A focused slot, id 7, of an applet with that title.
: SLOT-NEW  ( -- )
    AHS-SIZE ALLOCATE THROW DUP AHS-SIZE 0 FILL T-SLOT !
    T-APP APP-DESC-INIT ACCENTED T-APP APP.TITLE-U ! T-APP APP.TITLE-A !
    T-APP T-SLOT @ _SL-DESC !  7 T-SLOT @ _SL-ID !
    _ST-FOCUSED T-SLOT @ _SL-STATE ! ;
CREATE T-SXS _SXS-SIZE ALLOT
T-SXS _SXS-SIZE 0 FILL
: SAY-LONG  ( -- ) 30 0 DO S" ten bytes." T-SXS _SXS-SAY LOOP ;
: LINE$  ( -- a u ) T-SXS _SXS.STATUS _SXT$ ;
"""

SUITE = NativeForth(
    ("tui/applets/desk/desk.f",),
    system_modules=("networking.f",),
    prelude=tuple(PRELUDE.strip().splitlines()),
    load_steps=3_000_000_000,
)


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def run(forth, lines: list[str]) -> str:
    output = forth.run(lines, 4_000_000_000).decode("utf-8", "replace")
    assert "??" not in output, output[-2000:]
    return output


def values(output: str) -> dict[str, str]:
    return dict(re.findall(r"(\w[\w-]*)=(\S*)", output))


def test_the_queues_grow_with_what_a_boot_queues(forth):
    # Forty built-ins, past the old 32, and twelve launches, past the old
    # 8, each kept in order; a launch's descriptor is a built-in too.
    out = values(run(forth, [
        "40 QUEUE-BUILTINS 12 QUEUE-LAUNCHES",
        '." builtins=" _DESK-BUILTIN-COUNT N.',
        '." kept=" 40 \' BUILTIN? ALL? N.',
        '." launches=" _DESK-PEND-COUNT N.',
        '." in-order=" 12 \' LAUNCH? ALL? N.',
        # A descriptor queued again keeps its one row.
        "PROBES 3 + 99 DESK-QUEUE-BUILTIN",
        '." again=" _DESK-BUILTIN-COUNT N. 3 BUILTIN? ." first=" N.',
    ]))
    assert out == {
        "builtins": "52", "kept": "-1", "launches": "12",
        "in-order": "-1", "again": "52", "first": "-1",
    }


def test_a_queue_memory_cannot_hold_throws(forth):
    # With no memory left, a launch whose queue needs more room throws ANS
    # -59, and both queues stay as they were.  The descriptor is already a
    # built-in, so only the startup queue needs room.  The launcher words
    # that code as memory.
    out = values(run(forth, [
        "PROBES 100 + DESK-QUEUE-LAUNCH PROBES 100 + FILL-PENDING",
        "_DESK-BUILTIN-COUNT _DESK-PEND-COUNT",
        "HOG PROBES 100 + TRY-LAUNCH UNHOG",
        '." ior=" N.',
        '." launches-kept=" _DESK-PEND-COUNT = N.',
        '." builtins-kept=" _DESK-BUILTIN-COUNT = N.',
        '." later=" PROBES 100 + TRY-LAUNCH N.',
    ]))
    assert out == {
        "ior": "-59", "launches-kept": "-1", "builtins-kept": "-1",
        "later": "0",
    }
    assert "<not enough memory>" in run(forth, [
        '." <" -59 _DESK-CATALOG-STATUS$ TYPE ." >"',
    ])


def test_a_taskbar_label_holds_ten_cells_whatever_their_bytes(forth):
    # Ten cells of 41 bytes each, 410 bytes, where the old buffer kept 128.
    out = values(run(forth, [
        "SLOT-NEW T-SLOT @ _DESK-TASKBAR-LABEL",
        '2DUP ." bytes=" NIP N. ." cells=" GR-SWIDTH N.',
        'T-SLOT @ _DESK-TASKBAR-LABEL DROP 3 ." head=" TYPE',
    ]))
    assert out == {"bytes": "415", "cells": "15", "head": "[7:"}


def test_a_screen_line_holds_all_it_says_or_says_memory_ran_short(forth):
    out = values(run(forth, [
        "T-SXS _SXS-SAID SAY-LONG",
        '." said=" LINE$ NIP N.',
        "T-SXS _SXS-SAID HOG T-TITLE 600 T-SXS _SXS-SAY UNHOG",
        '." short=" LINE$ S" (not enough memory to show this)" COMPARE N.',
        "T-SXS _SXS-SAID S\" ok\" T-SXS _SXS-SAY",
        '." after=" LINE$ TYPE SPACE',
        '." removed=" 0 T-SXS _SXS-MODULE$ TYPE SPACE',
    ]))
    assert out == {
        "said": "300", "short": "0", "after": "ok", "removed": "(removed)",
    }


def test_an_input_that_refuses_text_says_why(forth):
    out = run(forth, [
        '0 INP-R-MEMORY _DESK-INPUT-REFUSED ." <" TOAST$ TYPE ." >"',
        '0 INP-R-FULL _DESK-INPUT-REFUSED ." <" TOAST$ TYPE ." >"',
    ])
    assert "<Not enough memory for that text>" in out
    assert "<This field is full>" in out
    # Desk tells every input's refusal while it runs, and stops when it
    # shuts down.
    source = DESK.read_text()
    init = source[source.index(": DESK-INIT-CB"):]
    init = init[:init.index(";")]
    assert "['] _DESK-INPUT-REFUSED INP-REFUSE-XT !" in init
    shutdown = source[source.index(": DESK-SHUTDOWN-CB"):]
    assert "0 INP-REFUSE-XT !" in shutdown[:shutdown.index(";")]
