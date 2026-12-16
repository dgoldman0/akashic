#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Pad's texts sized to what they hold (pad.f).

Pad's output panel once kept 4,096 bytes and dropped what followed without
a word; its search results cut each line at 96 bytes and stopped at a
reserve; the text it searched for was cut at 512 bytes.  Here the output
holds what memory allows and says when memory ran short, a search reports
every match with its whole line, and a search text of any length is kept
whole or, when memory cannot keep it, refused with the old one kept.  A
document is read whole in place, for a save or a capability's answer,
with its gap back at the caret afterwards.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth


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
_PAD-STATE-SIZE ALLOCATE THROW CONSTANT T-PAD
\ A Pad state with its output and an editor over one untitled document.
: FRESH  ( -- )
    T-PAD _PAD-STATE-SIZE 0 FILL  T-PAD _PAD-CURRENT-STATE !
    _PAD-INIT-BUF-TABLE _PAD-OUTPUT-INIT
    80 20 SCR-NEW SCR-USE
    0 0 10 40 RGN-NEW _PAD-DUMMY-BUF _PAD-DUMMY-CAP TXTA-NEW _PAD-TXTA !
    _PAD-BUF-OPEN DROP ;
: OUT$  ( -- a u ) _PAD-OUT-GB @ GB-PRE ;
: LINES  ( a u -- n ) 0 -ROT 0 ?DO DUP I + C@ 10 = IF SWAP 1+ SWAP THEN LOOP DROP ;
: TOAST$  ( -- a u ) _ASHELL-TOAST-MSG 2@ ;
CREATE BIG 20000 ALLOT
\ U bytes of BIG: letters, a newline after each 79.
: BIG-TEXT  ( u -- a u )
    DUP 0 ?DO I 80 MOD 79 = IF 10 ELSE I 26 MOD 97 + THEN BIG I + C! LOOP
    BIG SWAP ;
\ N lines of 80 bytes said in the output.
: SAY-LINES  ( n -- ) 0 ?DO 80 BIG-TEXT _PAD-OUTPUT-APPEND LOOP ;
\ 120 lines of 79 bytes that begin with "needle", then one of 300 bytes
\ that ends with it.
: NEEDLES  ( -- a u )
    9600 BIG-TEXT 2DROP
    120 0 DO S" needle" BIG I 80 * + SWAP CMOVE LOOP
    BIG 9600 + 300 [CHAR] z FILL  S" needle" BIG 9890 + SWAP CMOVE
    BIG 9900 ;
"""

SUITE = NativeForth(
    ("tui/applets/pad/pad.f",),
    prelude=tuple(PRELUDE.strip().splitlines()),
    external_size=32 << 20,
    load_steps=3_000_000_000,
)


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def run(forth, lines: list[str]) -> list[str]:
    output = forth.run(lines, 4_000_000_000).decode("latin-1")
    assert "??" not in output, output[-2000:]
    return output.split()


def test_the_output_holds_all_that_is_said(forth):
    # 12,000 bytes of output, three times the old 4,096, all kept.
    assert run(forth, [
        "FRESH 150 SAY-LINES",
        "OUT$ NIP N. OUT$ LINES N. _PAD-OUTPUT-SHORT @ N.",
        "_PAD-OUTPUT-RESET OUT$ NIP N.",
    ]) == ["12000", "150", "0", "0"]


def test_output_memory_cannot_hold_is_refused_and_told(forth):
    # An append memory refuses is refused with every one after it, so the
    # output keeps the text up to there, and showing it says why.  A reset
    # starts afresh.
    assert run(forth, [
        "FRESH S\" first\" _PAD-OUTPUT-APPEND",
        "HOG 4000 BIG-TEXT _PAD-OUTPUT-APPEND UNHOG",
        "_PAD-OUTPUT-SHORT @ N. S\" later\" _PAD-OUTPUT-APPEND OUT$ TYPE SPACE",
        "_PAD-OUTPUT-SHOW TOAST$ S\" Not enough memory for all of the output\" COMPARE N.",
        "_PAD-OUTPUT-RESET _PAD-OUTPUT-SHORT @ N.",
        "S\" again\" _PAD-OUTPUT-APPEND OUT$ TYPE",
    ]) == ["-1", "first", "0", "0", "again"]


def test_a_search_reports_every_match_with_its_whole_line(forth):
    # 120 matching lines of 79 bytes and one of 300: a report of more than
    # 4,096 bytes, each line whole, with no note of omitted matches.
    out = run(forth, [
        "FRESH NEEDLES _PAD-TXTA @ TXTA-SET-TEXT",
        "S\" needle\" _PAD-SEARCH-OPEN! N. _PAD-SEARCH-REPORT N.",
        "OUT$ LINES N. OUT$ NIP 4096 > N. _PAD-OUTPUT-SHORT @ N.",
        "OUT$ BIG 9600 + 300 STR-STR-CONTAINS N.",
        "OUT$ S\" omitted\" STR-STR-CONTAINS N.",
    ])
    assert out == ["-1", "121", "122", "-1", "0", "-1", "0"]


def test_a_search_text_is_kept_whole_or_refused(forth):
    # A search text of 1,000 bytes, twice the old 512, is kept whole; one
    # memory cannot keep is refused with a warning and the old one kept.
    assert run(forth, [
        # The notice takes its room before memory runs out.
        "FRESH S\" a notice as long as any this test expects Pad to give\" 1 ASHELL-TOAST",
        "1000 BIG-TEXT _PAD-SEARCH-CURRENT! N.",
        "_PAD-SEARCH-QUERY$ BIG 1000 COMPARE N.",
        "HOG 3000 BIG-TEXT _PAD-SEARCH-OPEN! N. UNHOG",
        "_PAD-SEARCH-QUERY-U @ N. _PAD-SEARCH-SCOPE @ _PAD-SEARCH-CURRENT = N.",
        "TOAST$ S\" Not enough memory to search for that text\" COMPARE N.",
    ]) == ["-1", "0", "0", "1000", "-1", "0"]


def test_a_document_is_read_whole_in_place(forth):
    # The text a save or an answer reads is the whole document, with no
    # copy of it, and the gap goes back to the caret afterwards.
    assert run(forth, [
        "FRESH S\" hello world\" _PAD-TXTA @ TXTA-SET-TEXT",
        "5 _PAD-TXTA @ TXTA-CURSOR!",
        "_PAD-TEXT-WHOLE TYPE SPACE _PAD-TXTA @ TXTA-GB@ GB-CURSOR N.",
        "_PAD-TEXT-DONE _PAD-TXTA @ TXTA-GB@ GB-CURSOR N.",
    ]) == ["hello", "world", "11", "5"]
