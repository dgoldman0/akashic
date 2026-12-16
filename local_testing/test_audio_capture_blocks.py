# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Exercise the capture word through real guest memory and the hosted MMIO table."""

from packet_radio_guest import Guest


def test_capture_publishes_only_complete_blocks_and_marks_gaps_and_clock_changes():
    g = Guest("audio/input.f")
    device = g.machine.memory.mmio.audio_input
    stream = g.record("SAMPLE-STREAM-SIZE")
    block = g.record("SAMPLE-BLOCK-SIZE")
    pcm = g.reserve(16)
    assert g.call("AUDIO-IN-INIT", stream) == 0

    def field(name):
        return g.call("@", g.call("SAMPLE." + name, block))

    def take(room):
        return g.call("AUDIO-IN-READ", pcm, room, stream, block)

    assert take(16) == 1
    one = device.attach(48000, 1, 8)
    assert device.offer(one, 0, b"abcdefgh", 1000)
    original = g.read(0, 8)
    assert g.call("AUDIO-IN-READ", 0, 8, stream, block) == -24
    assert g.read(0, 8) == original
    assert take(6) == -18
    assert g.call("AUDIO-IN-READ", stream, 8, stream, block) == -24
    assert take(16) == 0
    assert (g.read(pcm, 8), field("CLOCK"), field("FIRST"), field("MISSED")) == (
        b"abcdefgh", one, 0, 0)
    assert device.offer(one, 15, b"abcd", 2000) and take(16) == 0
    assert (field("FIRST"), field("MISSED")) == (15, 11)
    device.detach(one)
    two = device.attach(44100, 2, 8)
    assert device.offer(two, 0, b"stereo12", 3000) and take(16) == 0
    assert (field("CLOCK"), field("RATE"), field("CHANNELS"), field("FRAMES"),
            field("MISSED")) == (two, 44100, 2, 2, 0)
