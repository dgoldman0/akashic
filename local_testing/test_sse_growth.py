#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The event-stream parser's line and data buffers grow to what they hold.

A model's signed record of its reasoning arrives as one event far longer
than a fixed buffer would hold, so net/sse.f grows its line and data
buffers on demand, keeps them across SSE-RESET and frees them in
SSE-RELEASE.  These checks feed an event of 100,000 data bytes in pieces
that split it anywhere, then events of several data lines, and check what
the dispatch callback receives, what the parser keeps, and that a parser
whose buffers were released grows them again.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth


PRELUDE = r"""
: N.  ( n -- ) NUM>STR TYPE ;
VARIABLE P  VARIABLE HITS  VARIABLE SUM  VARIABLE LEN
CREATE NAME 128 ALLOT  VARIABLE NAME-U
: ON-EVENT  ( parser context -- status )
    DROP 1 HITS +!
    DUP SSE-EVENT DUP NAME-U ! NAME SWAP CMOVE
    SSE-DATA DUP LEN ! 0 SUM ! 0 ?DO DUP I + C@ SUM +! LOOP DROP SSE-S-OK ;
SSE-NEW DROP P !
' ON-EVENT 0 P @ SSE-ON-EVENT!
262144 ALLOCATE DROP CONSTANT BUF
VARIABLE AT  VARIABLE TOTAL  VARIABLE CHUNK  VARIABLE ST
: FEED  ( total chunk -- )
    CHUNK ! TOTAL ! 0 AT ! SSE-S-OK ST !
    BEGIN AT @ TOTAL @ < ST @ 0= AND WHILE
        BUF AT @ + TOTAL @ AT @ - CHUNK @ MIN P @ SSE-FEED ST !
        CHUNK @ AT +!
    REPEAT ;
: SEEN.  ( -- ) ST @ N. SPACE HITS @ N. SPACE NAME NAME-U @ TYPE SPACE LEN @ N. SPACE SUM @ N. CR ;
: BUF.  ( -- ) BUF N. CR ;
"""

SUITE = NativeForth(("net/sse.f", "utils/string.f"),
                   prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture()
def forth():
    return SUITE.shared()


def run(forth, lines: list[str]) -> list[str]:
    output = forth.run(lines, 2_000_000_000).decode("utf-8").replace("\r", "")
    assert "??" not in output, output[-2000:]
    return [line for line in output.split("\n") if line.strip()]


def feed(forth, stream: bytes, chunk: int) -> list[str]:
    address = int(run(forth, ["BUF."])[-1])
    forth.runtime.memory.write_bytes(address, stream)
    return run(forth, ["0 HITS !", f"{len(stream)} {chunk} FEED SEEN."])[-1].split()


def test_an_event_far_past_a_fixed_buffer_arrives_whole(forth):
    data = bytes(65 + (index * 7) % 26 for index in range(100_000))
    stream = b"event: big\ndata: " + data + b"\n\n"
    assert feed(forth, stream, 4093) == ["0", "1", "big", "100000", str(sum(data))]
    assert run(forth, ["P @ SSE.DATA-CAP @ 100000 > N. P @ SSE.LINE-CAP @ 100000 > N. CR"]) == [
        "-1-1"]

    # A reset starts the stream over and keeps the buffers grown.
    assert run(forth, ["P @ SSE.DATA-CAP @ P @ SSE-RESET P @ SSE.DATA-CAP @ = N. CR"]) == ["-1"]


def test_several_data_lines_join_and_a_released_parser_grows_again(forth):
    stream = b"event: joined\ndata: first\r\ndata:second\ndata\n\n"
    joined = b"first\nsecond\n"
    assert feed(forth, stream, 5) == ["0", "1", "joined", str(len(joined)), str(sum(joined))]

    assert run(forth, [
        "P @ SSE-RELEASE P @ SSE.DATA-A @ N. P @ SSE.DATA-CAP @ N.",
        "P @ SSE.LINE-A @ N. P @ SSE.LINE-CAP @ N. CR",
    ]) == ["0000"]
    data = b"x" * 3000
    assert feed(forth, b"data: " + data + b"\n\n", 977) == [
        "0", "1", "message", "3000", str(sum(data))]
    assert run(forth, ["P @ SSE.DATA-CAP @ 3000 > N. CR"]) == ["-1"]
