# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Measured gain, stopband rejection and rational scheduling for mono PCM."""

import json
import math
import os
from pathlib import Path
import pytest

from packet_radio_guest import Guest


def make(g, src, dst, taps=64, phases=32):
    n = g.call("RATE-BANK-BYTES", taps, phases)
    bank = g.reserve(n)
    assert g.call("RATE-BANK-INIT", src, dst, taps, phases, bank, n-1) == -18
    assert g.call("RATE-BANK-INIT", src, dst, taps, phases, bank, n) == 0
    size = g.call("RATE-FIR-BYTES", bank)
    fir = g.reserve(size)
    assert g.call("RATE-FIR-INIT", bank, fir, size) == 0
    return fir


def convert(g, fir, samples):
    g.call("RATE-FIR-RESET", fir, results=0)
    out = []
    for x in samples:
        assert g.call("RATE-FIR-PUT", x, fir)
        while True:
            y, ready = g.call("RATE-FIR-NEXT", fir, results=2)
            if not ready:
                break
            out.append(y)
    return out


@pytest.mark.parametrize("src,dst,stop", [(48000, 44100, 23500), (48000, 16000, 12000), (44100, 48000, None)])
def test_bank_gain_rejection_and_timing(src, dst, stop):
    g = Guest("signal/rate-fir.f")
    fir = make(g, src, dst)
    values = convert(g, fir, [10000]*310)
    assert len(values) == (309*dst)//src+1
    assert set(values[100:]) == {10000}

    def gain(tone):
        n = 2400
        samples = [round(12000*math.sin(2*math.pi*tone*i/src)) for i in range(n)]
        out = convert(g, fir, samples)
        assert len(out) == ((n-1)*dst)//src+1
        settled = out[96:]
        return 10*math.log10(max(1e-12, sum(v*v for v in settled)/len(settled)/(12000**2/2)))

    passband = gain(2200)
    assert abs(passband) < 0.1
    stopband = gain(stop) if stop else None
    assert stopband is None or stopband < -45
    directory = os.environ.get("AKASHIC_RADIO_REPORT_DIR")
    if directory:
        metrics = dict(source_rate=src, output_rate=dst, taps=64, phases=32,
                       pass_hz=2200, pass_db=passband, stop_hz=stop, stop_db=stopband)
        Path(directory, f"fir-{src}-{dst}.json").write_text(json.dumps(metrics, indent=2)+"\n")


def test_pending_output_and_independent_ring():
    g = Guest("signal/rate-fir.f")
    fir = make(g, 16000, 48000)
    assert g.call("RATE-FIR-PUT", 100, fir)
    assert g.call("RATE-FIR-PUT", 200, fir) == 0
    assert g.call("RATE-FIR-NEXT", fir, results=2)[1]
    assert g.call("RATE-FIR-PUT", 200, fir)
    assert [g.call("RATE-FIR-NEXT", fir, results=2)[1] for _ in range(4)] == [-1, -1, -1, 0]


def test_tile_dot_with_operand_transfer():
    # Compare exactly one 64-tap output with a circular history that wraps.
    # Both timed words receive the same coefficient row and two history spans.
    g = Guest("signal/rate-fir.f", "math/simd.f", prelude=(
        "128 HBW-ALLOT CONSTANT t-coefs",
        "128 HBW-ALLOT CONSTANT t-history",
        ": t-pack SWAP 0 ?DO OVER I CELLS + @ OVER I 2* + W! LOOP 2DROP ;",
        ": t-tile >R OVER 64 t-coefs t-pack",
        "  DUP R@ CELLS + 64 R@ - t-history t-pack R@ 64 R> - 2* t-history + t-pack DROP",
        "  I16-MODE t-coefs t-history TILE-DOT t-coefs 64 + t-history 64 + TILE-DOT + ;",
        ": t-scalar >R 2DUP R@ CELLS + 64 R@ - _RF-DOT -ROT",
        "  SWAP 64 R@ - CELLS + SWAP R> _RF-DOT + ;",
    ))
    bank_size = g.call("RATE-BANK-BYTES", 64, 32)
    bank = g.reserve(bank_size)
    assert g.call("RATE-BANK-INIT", 48000, 44100, 64, 32, bank, bank_size) == 0
    row = g.call("_RB-ROW", 17, bank)
    # t-pack converts a cell vector into two adjacent 32-lane signed tiles.
    # Costs include that conversion on every output and the reduction of both tiles.
    import struct
    data = [round(18000*math.sin(2*math.pi*i*2200/48000)) for i in range(64)]
    weights = struct.unpack("<64q", g.read(row, 64*8))
    assert all(-32768 <= v <= 32767 for v in weights)
    history = g.put(struct.pack("<64q", *data))
    head = 19
    expected = sum(v*data[(head+i)%64] for i, v in enumerate(weights))
    counts = {}
    for word in ("t-scalar", "t-tile"):
        before = g.steps
        assert g.call(word, row, history, head) == expected
        counts[word] = g.steps-before
    if directory := os.environ.get("AKASHIC_RADIO_REPORT_DIR"):
        Path(directory, "fir-tile.json").write_text(json.dumps(counts, indent=2)+"\n")
