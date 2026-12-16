#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The clipboard keeps every copy while memory allows (utils/clipboard.f).

The clipboard once kept the newest 8 copies in a fixed ring.  Here it keeps
20, finds each by its age, and drops the newest; with memory taken, a copy
takes the room of the oldest entry and keeps the rest, and a copy memory
cannot hold even with every entry freed is refused.  A dropped entry's
bytes are wiped.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth


PRELUDE = r"""
: N.  ( n -- ) . ;
VARIABLE HOGS  CREATE SRC 1024 ALLOT  VARIABLE AT
\ Takes every block memory has, as a chain through each block's first cell.
: HOG  ( -- )
    0 HOGS !
    65536 BEGIN DUP 16 >= WHILE
        DUP ALLOCATE IF DROP 2/ ELSE HOGS @ OVER ! HOGS ! THEN
    REPEAT DROP ;
: UNHOG  ( -- ) BEGIN HOGS @ ?DUP WHILE DUP @ HOGS ! FREE REPEAT ;
\ Copies "c0" through "c(N-1)", each its own entry.
: COPIES  ( n -- )
    0 ?DO
        [CHAR] c SRC C!  I NUM>STR SRC 1+ SWAP DUP >R CMOVE
        SRC R> 1+ CLIP-COPY DROP
    LOOP ;
: ENTRY.  ( n -- ) CLIP-PASTE-N TYPE SPACE ;
\ Whether the U bytes at A are all zero.
: ZERO?  ( a u -- flag ) -1 -ROT 0 ?DO DUP I + C@ IF NIP 0 SWAP THEN LOOP DROP ;
"""

SUITE = NativeForth(
    ("utils/clipboard.f", "utils/string.f"),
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


def test_every_copy_is_kept(forth):
    # 20 copies, past the 8 a ring once held.
    assert run(forth, [
        "CLIP-INIT 20 COPIES CLIP-COUNT N. 0 ENTRY. 19 ENTRY. 20 CLIP-PASTE-N N. N.",
        "CLIP-DROP CLIP-COUNT N. 0 ENTRY.",
    ]) == ["20", "c19", "c0", "0", "0", "19", "c18"]


def test_a_copy_takes_the_room_of_the_oldest(forth):
    # With memory taken, a short copy frees the oldest entry and fits.
    assert run(forth, [
        "CLIP-INIT 19 COPIES HOG S\" fresh\" CLIP-COPY UNHOG N.",
        "CLIP-COUNT N. 0 ENTRY. 18 ENTRY.",
    ]) == ["0", "19", "fresh", "c1"]
    # A copy no freed entry's room can hold empties the clipboard and is
    # refused.
    assert run(forth, [
        "HOG SRC 1000 CLIP-COPY UNHOG N. CLIP-COUNT N.",
        "SRC 1000 CLIP-COPY N. CLIP-COUNT N.",
    ]) == ["-1", "0", "0", "1"]


def test_a_dropped_entry_is_wiped(forth):
    # The free list takes an entry's first 16 bytes; the rest are wiped.
    assert run(forth, [
        "CLIP-INIT SRC 64 65 FILL SRC 64 CLIP-COPY N.",
        "CLIP-PASTE DROP AT ! CLIP-DROP AT @ 16 + 48 ZERO? N. CLIP-COUNT N.",
    ]) == ["0", "-1", "0"]
