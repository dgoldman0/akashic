# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Compare chronological guest bits with separate CCITT and stuffing oracles."""

import binascii
import pytest
from packet_radio_guest import Guest


def lsb(octet):
    return [(octet >> n) & 1 for n in range(8)]


FLAG = lsb(0x7e)
REVERSE = bytes(int(f"{n:08b}"[::-1], 2) for n in range(256))


def frame_bits(body, damage=False):
    check = binascii.crc_hqx(body.translate(REVERSE), 0xffff)
    fcs = bytes(REVERSE[x] ^ 255 for x in check.to_bytes(2, "big"))
    if damage:
        fcs = bytes([fcs[0] ^ 2, fcs[1]])
    bits, run = [], 0
    for value in body + fcs:
        for bit in lsb(value):
            bits.append(bit)
            run = run + 1 if bit else 0
            if run == 5:
                bits.append(0)
                run = 0
    return bits


@pytest.fixture(scope="module")
def g():
    return Guest("net/hdlc.f", prelude=(
        ": t-tx >R OVER + OVER BEGIN 2DUP U> WHILE R@ HDLC-TX-BIT 0= IF DROP NIP SWAP - R> DROP EXIT THEN OVER C! 1+ REPEAT NIP SWAP - R> DROP ;",
        ": t-rx >R OVER + OVER BEGIN 2DUP U> R@ FRAME-BUFFER-READY? 0= AND WHILE DUP C@ R@ HDLC-RX-BIT DROP 1+ REPEAT NIP SWAP - R> DROP ;",
    ))


@pytest.mark.parametrize("body", [b"", b"\xff", bytes(range(256)), bytes.fromhex("fffff8f07e7d")])
def test_exact_bits_and_borrowed_packet(g, body):
    want = FLAG*2 + frame_bits(body) + FLAG*3
    tx = g.record("HDLC-TX-SIZE")
    assert g.call("HDLC-TX-START", g.put(body), len(body), 2, 3, tx) == 0
    out = g.reserve(97)
    observed = bytearray()
    while True:
        count = g.call("t-tx", out, 97, tx)
        observed.extend(g.read(out, count))
        if count < 97:
            break
    assert observed == bytes(want)
    rx = g.record("HDLC-RX-SIZE")
    assert g.call("HDLC-RX-INIT", g.reserve(len(body)), len(body), rx) == 0
    stream = bytes([1, 0, 1] + want)
    addr = g.put(stream)
    consumed = 0
    while not g.call("FRAME-BUFFER-READY?", rx):
        n = g.call("t-rx", addr+consumed, min(33, len(stream)-consumed), rx)
        assert n > 0
        consumed += n
    assert consumed == len(stream)-16
    assert g.read(*g.call("FRAME-BUFFER@", rx, results=2)) == body


def test_shared_flag_bad_check_abort_capacity_and_next_good(g):
    body = b"ok"
    stream = FLAG + frame_bits(b"no", True) + FLAG + [1]*9 + FLAG
    stream += frame_bits(b"too long") + FLAG + frame_bits(body) + FLAG + frame_bits(b"B") + FLAG
    rx = g.record("HDLC-RX-SIZE")
    assert g.call("HDLC-RX-INIT", g.reserve(2), 2, rx) == 0
    addr = g.put(bytes(stream))
    offset, frames = 0, []
    while offset < len(stream):
        offset += g.call("t-rx", addr+offset, len(stream)-offset, rx)
        if g.call("FRAME-BUFFER-READY?", rx):
            frames.append(g.read(*g.call("FRAME-BUFFER@", rx, results=2)))
            g.call("HDLC-RELEASE", rx, results=0)
    assert frames == [body, b"B"]
    # "too long" outgrew the two-byte room; the damaged "no" is shorter than any frame.
    assert g.call("FRAME-BUFFER-OVERSIZE@", rx) == 1
    assert g.call("HDLC-RX-FAILED@", rx) == 0


def test_damaged_frames_count_from_the_shortest_frame_length(g):
    shortest = g.call("HDLC-FRAME-MIN")
    assert shortest == 15
    stream = FLAG + frame_bits(b"A" * 16, True) + FLAG + frame_bits(b"B" * 14, True) + FLAG
    stream += frame_bits(b"C" * 16) + [0] + FLAG + frame_bits(b"D" * 15) + FLAG
    rx = g.record("HDLC-RX-SIZE")
    assert g.call("HDLC-RX-INIT", g.reserve(32), 32, rx) == 0
    addr = g.put(bytes(stream))
    offset, frames = 0, []
    while offset < len(stream):
        offset += g.call("t-rx", addr+offset, len(stream)-offset, rx)
        if g.call("FRAME-BUFFER-READY?", rx):
            frames.append(g.read(*g.call("FRAME-BUFFER@", rx, results=2)))
            g.call("HDLC-RELEASE", rx, results=0)
    assert frames == [b"D" * 15]
    # The damaged A and the misaligned C count; B is shorter than any frame.
    assert g.call("HDLC-RX-FAILED@", rx) == 2
    assert g.call("FRAME-BUFFER-OVERSIZE@", rx) == 0
