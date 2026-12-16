#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""TOML keys of any length (utils/toml.f).

The key extractor once copied every key into a 256-byte buffer without
checking its room, so a longer key wrote past the buffer.  Here bare,
basic-quoted, literal and dotted keys of 300 bytes and a bare key of 5,000
bytes are found whole, a key that shares a long prefix with the one sought
is told apart from it, and the last key extracted lies whole in a buffer
whose room holds it.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth


PRELUDE = r"""
: N.  ( n -- ) NUM>STR TYPE SPACE ;
CREATE DOC 12000 ALLOT  VARIABLE DOC-U
CREATE KEY 6000 ALLOT  VARIABLE KEY-U
: D,  ( c -- ) DOC DOC-U @ + C! 1 DOC-U +! ;
: D$  ( a u -- ) 0 ?DO DUP I + C@ D, LOOP DROP ;
: K,  ( c -- ) KEY KEY-U @ + C! 1 KEY-U +! ;
: KEY$  ( -- a u ) KEY KEY-U @ ;
\ U bytes of C into the sought key, and into the document too.
: KD-RUN  ( u c -- ) SWAP 0 ?DO DUP K, DUP D, LOOP DROP ;
: FRESH  ( -- ) 0 DOC-U ! 0 KEY-U ! ;
: VALUE  ( a u -- n flag ) DOC DOC-U @ 2SWAP TOML-KEY? >R TOML-GET-INT R> ;
\ A line KEY = N, the key written as the sought one is.
: LINE  ( n -- ) S"  = " D$ NUM>STR D$ 10 D, ;
\ Whether the last key extracted lies whole, in a buffer whose room holds
\ it.
: WHOLE?  ( -- flag )
    _TEK-BUF _TEK-POS @ KEY$ COMPARE 0=  _TEK-POS @ _TEK-CAP @ <= AND ;
"""

SUITE = NativeForth(
    ("utils/toml.f",),
    prelude=tuple(PRELUDE.strip().splitlines()),
)


@pytest.fixture()
def forth():
    return SUITE.shared()


def run(forth, lines: list[str]) -> list[str]:
    output = forth.run(lines, 400_000_000).decode("latin-1")
    assert "??" not in output, output[-2000:]
    return output.split()


def test_a_long_bare_key_is_found_whole(forth):
    assert run(forth, [
        "FRESH 300 97 KD-RUN 7 LINE",
        "KEY$ VALUE N. N. WHOLE? N.",
    ]) == ["-1", "7", "-1"]


def test_a_key_sharing_a_long_prefix_is_told_apart(forth):
    # The document holds 299 "a" then "b"; the key sought is 300 "a".
    assert run(forth, [
        "FRESH 299 97 KD-RUN 98 D, 7 LINE 97 K,",
        "KEY$ VALUE N. DROP",
        "FRESH 300 97 KD-RUN 9 LINE",
        "KEY$ VALUE N. N.",
    ]) == ["0", "-1", "9"]


def test_long_quoted_keys_are_found_whole(forth):
    assert run(forth, [
        'FRESH 34 D, 300 120 KD-RUN 34 D, 5 LINE',
        "KEY$ VALUE N. N.",
        "FRESH 39 D, 300 121 KD-RUN 39 D, 6 LINE",
        "KEY$ VALUE N. N. WHOLE? N.",
    ]) == ["-1", "5", "-1", "6", "-1"]


def test_a_long_dotted_key_is_found_whole(forth):
    assert run(forth, [
        "FRESH 200 97 KD-RUN 46 K, 46 D, 200 98 KD-RUN 3 LINE",
        "KEY$ VALUE N. N. KEY-U @ N.",
    ]) == ["-1", "3", "401"]


def test_a_key_of_five_thousand_bytes(forth):
    assert run(forth, [
        "FRESH 5000 107 KD-RUN 11 LINE",
        "KEY$ VALUE N. N. WHOLE? N.",
        # A short key after it is found as before.
        "FRESH 3 99 KD-RUN 2 LINE KEY$ VALUE N. N.",
    ]) == ["-1", "11", "-1", "-1", "2"]
