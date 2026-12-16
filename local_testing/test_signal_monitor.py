# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Rolling history and native PCM meters through the public guest interfaces."""
import math
import struct

import pytest

from packet_radio_guest import Guest


@pytest.fixture(scope="module")
def guest():
    return Guest("signal/sample-history.f", "signal/levels.f")


class History:
    def __init__(self, g, capacity):
        self.g = g
        self.room = g.call("HISTORY-BYTES", capacity)
        self.h = g.reserve(self.room)
        self.stream = g.record("SAMPLE-STREAM-SIZE")
        self.block = g.record("SAMPLE-BLOCK-SIZE")
        assert g.call("HISTORY-INIT", capacity, self.h, self.room) == 0
        self.clock(17)

    def clock(self, clock, rate=48000):
        assert self.g.call("SAMPLE-INIT", 16, 1, 0, rate, clock, self.stream) == 0
        self.identifier = clock

    def push(self, first, samples):
        data = struct.pack(f"<{len(samples)}h", *samples)
        g = self.g
        assert g.call("SAMPLE-PUBLISH", g.put(data), len(data), first, self.stream, self.block) == 0
        assert g.call("HISTORY-PUSH", self.block, self.h) == 0

    def spans(self, index, length, clock=None):
        g = self.g
        clock = self.identifier if clock is None else clock
        found = []
        while length:
            addr, n, status = g.call("HISTORY-SPAN", index, length, clock, self.h, results=3)
            assert 0 < n <= length
            values = list(struct.unpack(f"<{n}h", g.read(addr, 2*n))) if status == 0 else [status] * n
            if status:
                assert addr == 0
            found.extend((status, x) for x in values)
            index += n
            length -= n
        return found


@pytest.mark.parametrize("room", [1, 7, 8, 11, 16, 33])
def test_ring_matches_sparse_clock_model(guest, room):
    h = History(guest, room)
    model = {}
    next_frame = 0
    for gap, size in ((0, 1), (0, 6), (2, 1), (3, 5), (0, 18), (41, 3), (4, 2), (0, 1)):
        first = next_frame + gap
        samples = [((i*509+first*137) % 65536) - 32768 for i in range(size)]
        h.push(first, samples)
        model.update(enumerate(samples, first))
        next_frame = first + size
        expected = []
        for i in range(next_frame + 2):
            if i < next_frame - room:
                expected.append((2, 2))
            elif i >= next_frame:
                expected.append((3, 3))
            elif i in model:
                expected.append((0, model[i]))
            else:
                expected.append((1, 1))
        assert h.spans(0, len(expected)) == expected


def test_restart_high_indices_and_invalid_inputs(guest):
    g = guest
    h = History(g, 11)
    h.push(0, [-32768, 30000, 30001, 32767])
    assert h.spans(0, 4) == [(0, n) for n in (-32768, 30000, 30001, 32767)]
    untouched = g.read(h.h, h.room)
    assert g.call("HISTORY-INIT", 12, h.h, h.room) == -24
    assert g.call("HISTORY-PUSH", h.block, h.h) == -24
    assert g.read(h.h, h.room) == untouched
    for args in ((0, 0), (-2, 3)):
        assert g.call("HISTORY-SPAN", *args, 17, h.h, results=3) == (0, 0, -24)
    # The counters are unsigned. Cross the signed boundary on a new epoch.
    h.clock(18, 44100)
    first = (1 << 63) - 2
    h.push(first, [11, 12, 13, 14])
    h.push(first+7, [15, 16])
    assert h.spans(first, 9) == [(0,11), (0,12), (0,13), (0,14), (1,1), (1,1), (1,1), (0,15), (0,16)]
    assert h.spans(0, 2, clock=17) == [(4,4)]*2
    h.clock(18, 96000)
    data = g.put(b"\x01\x00")
    assert g.call("SAMPLE-PUBLISH", data, 2, first+9, h.stream, h.block) == 0
    unchanged = g.read(h.h, h.room)
    assert g.call("HISTORY-PUSH", h.block, h.h) == -24
    assert g.read(h.h, h.room) == unchanged


def test_bad_geometry_preserves_history(guest):
    g = guest
    h = History(g, 10)
    h.push(0, [5, 6, 7])
    h.push(4, [8])
    before = g.read(h.h, h.room)
    for field, value in (("SAMPLE.DATA", h.h), ("SAMPLE.FRAMES", -1),
                         ("SAMPLE.STRIDE", 1), ("SAMPLE.MISSED", 20)):
        addr = g.call(field, h.block)
        old = g.call("@", addr)
        g.call("!", value, addr, results=0)
        assert g.call("HISTORY-PUSH", h.block, h.h) == -24
        g.call("!", old, addr, results=0)
    assert g.read(h.h, h.room) == before
    assert g.call("HISTORY-BYTES", 1 << 62) == 0


def test_meter_preserves_full_count_and_small_negative_means(guest):
    g = guest
    meter = g.record("S16-METER-SIZE")
    g.call("S16-METER-RESET", meter, results=0)
    data = g.put(struct.pack("<3h", -32768, 32767, 0))
    assert g.call("S16-METER-ADD", data, 3, meter) == 0
    assert as_float(g.call("S16-METER-MEAN", meter)) == pytest.approx(-1/3)
    g.call("!", (1 << 63)-1, meter, results=0)
    before = g.read(meter, g.call("S16-METER-SIZE"))
    assert g.call("S16-METER-ADD", data, 1, meter) == -11
    assert g.read(meter, len(before)) == before


def as_float(bits):
    return struct.unpack("<f", struct.pack("<I", bits))[0]


def limbs(g, addr):
    return g.call("@", addr) + (g.call("@", addr+8) << 32)


@pytest.mark.parametrize("sizes", [(9,), (1,)*9, (4,1,4)])
def test_meter_exact_across_partitions(guest, sizes):
    g = guest
    vals = [-32768,32767,-2,1,0,-32768,32767,-32768,-32768]
    meter = g.record("S16-METER-SIZE")
    g.call("S16-METER-RESET", meter, results=0)
    assert g.call("S16-METER-RMS", meter) == g.call("S16-METER-MEAN", meter) == 0
    data = g.put(struct.pack("<9h", *vals))
    offset = 0
    for n in sizes:
        assert g.call("S16-METER-ADD", data+offset*2, n, meter) == 0
        offset += n
    assert [g.call("@", g.call(k, meter)) for k in ("S16.COUNT","S16.PEAK","S16.RAILS")] == [9,32768,6]
    assert limbs(g, g.call("S16.SUM", meter)) == sum(vals)
    assert limbs(g, g.call("S16.SUMSQ", meter)) == sum(v*v for v in vals)
    assert as_float(g.call("S16-METER-MEAN", meter)) == pytest.approx(sum(vals)/9)
    assert as_float(g.call("S16-METER-RMS", meter)) == pytest.approx(math.sqrt(sum(v*v for v in vals)/9))
    before = g.read(meter, g.call("S16-METER-SIZE"))
    assert g.call("S16-METER-ADD", meter, 1, meter) == -24
    assert g.call("S16-METER-ADD", data, -1, meter) == -24
    assert g.call("S16-METER-ADD", 0, 0, meter) == 0
    assert g.read(meter, len(before)) == before
