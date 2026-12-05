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
