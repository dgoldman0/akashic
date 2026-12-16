# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Check fixed-point oscillator interpolation at knots and on both sides of zero."""

import math
import random

from packet_radio_guest import Guest


def test_sine_and_cosine_preserve_quantized_magnitudes():
    width = 1 << 24
    turn = 1 << 32
    knots = [round(32767 * math.sin(math.tau * i / 256)) for i in range(256)]

    def expected(phase):
        interval, fraction = divmod(phase % turn, width)
        left = abs(knots[interval])
        right = abs(knots[(interval + 1) % len(knots)])
        magnitude = (left * (width - fraction) + right * fraction) // width
        return -magnitude if interval >= 128 else magnitude

    guest = Guest("signal/phase-q15.f")
    rng = random.Random(21760)
    phases = [-1, -turn - 1, 3 * turn, (1 << 63) - 1, -(1 << 63)]
    for i in range(256):
        fractions = (0, 1, 2, width // 2 - 1, width // 2, width // 2 + 1,
                     width - 2, width - 1, rng.randrange(width), rng.randrange(width))
        phases.extend(i * width + fraction for fraction in fractions)

    for phase in phases:
        assert guest.call("PHASE-SIN-Q15", phase) == expected(phase)
        assert guest.call("PHASE-COS-Q15", phase) == expected(phase + turn // 4)
