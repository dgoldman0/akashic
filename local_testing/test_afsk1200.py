# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Independent tone, symbol-clock and sample-block checks of the Bell 202 modem."""

import math
import struct
import pytest

from packet_audio import Modem
from test_hdlc import FLAG, frame_bits


@pytest.mark.parametrize("rate", [44100, 48000])
def test_fractional_clock_continuous_phase_and_receiver(rate):
    m = Modem(rate)
    body = bytes.fromhex("82a0a4a64040609c60868298986303f048656c6c6fff007e")
    signal = m.transmit(body)
    assert m.transmit(body, chunks=[1, 13, 247, 480]) == signal
    data = struct.unpack(f"<{len(signal)//2}h", signal)
    bits = FLAG*12 + frame_bits(body) + FLAG*3
    assert len(data) == math.ceil(len(bits) * rate / 1200)
    phase, mark, symbol = 0.0, True, -1
    max_error = 0
    for i, actual in enumerate(data):
        bit = i*1200 // rate
        if bit != symbol:
            symbol = bit
            if bits[bit] == 0:
                mark = not mark
        want = 12000*math.sin(phase)
        max_error = max(max_error, abs(want-actual))
        phase = (phase+2*math.pi*(1200 if mark else 2200)/rate) % (2*math.pi)
    assert max_error < 4
    prefix = bytes(2*(rate//1200+11))
    assert [f for f, _ in m.receive(prefix + signal, chunks=[37, 127, 1, 480])] == [body]


def test_silence_gap_drops_partial_and_acquires_next():
    m = Modem(48000)
    signal = m.transmit(b"sample clock continuity")
    assert m.receive(bytes(4000)) == []
    middle = len(signal)//4*2
    assert m.receive(signal[:middle]) == []
    assert m.receive(signal[middle:], gap=13) == []
    assert [p for p, _ in m.receive(signal)] == [b"sample clock continuity"]


def test_profile_on_the_hosted_machine():
    import json
    import os
    from pathlib import Path
    from packet_radio_guest import Guest
    from packet_modem_profile import ROOTS, WORK, profile_setup

    report = {}
    for name, prepare, word in WORK:
        g = Guest(*ROOTS, prelude=profile_setup())
        for init in prepare:
            g.call(init, results=0)
        before = g.steps
        g.call(word, results=0)
        steps = g.steps-before
        assert steps > 48
        report[name] = dict(samples=48, semantic_steps=steps, per_sample=steps/48)
    if directory := os.environ.get("AKASHIC_RADIO_REPORT_DIR"):
        Path(directory, "hosted-steps.json").write_text(json.dumps(report, indent=2)+"\n")
