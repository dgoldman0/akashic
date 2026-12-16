# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Exercise the two-way monitor inside Akashic. Python supplies recording bytes."""
import io
import struct
import wave

import pytest

from packet_radio_guest import Guest


FRAME = bytes.fromhex("82a0a4a64040609c60868298986303f0") + b"\x00\xc0\xdb"
RATE = 8000
PRELUDE = (
    "VARIABLE t-write",
    ": t-copy ( block context -- ior ) DROP DUP SAMPLE.DATA @ SWAP SAMPLE.BYTES @"
    " DUP >R t-write @ SWAP MOVE R> t-write +! 0 ;",
    ": t-copy-xt ['] t-copy ;",
)


def open_monitor(guest, frames=31, history=8000):
    mon, status = guest.call("PMON-NEW", RATE, 300, history, frames, results=2)
    assert status == 0 and mon
    guest.call("PMON-ORIGIN!", 7, 17, mon, results=0)
    return mon


def field(g, record, name):
    return g.call("@", g.call(name, record))


def render(g, mon, pcm, frame=FRAME, first=0):
    g.call("!", pcm, g.call("t-write"), results=0)
    assert g.call("PMON-TX-START", g.put(frame), len(frame), 8, 3, 10000, first, 23, mon) == 0
    seen, err = g.call("PMON-RENDER", 567, g.call("t-copy-xt"), 0, mon, results=2)
    assert err == 0 and seen
    end = g.call("@", g.call("t-write")) - pcm
    assert 0 < end <= 16000 and end % 2 == 0
    assert field(g, seen, "OBS.DIRECTION") == 1
    assert field(g, seen, "FRAME.SAMPLE-INDEX") == first + end // 2 - 1
    return g.read(pcm, end)


def test_guest_renders_and_replays_a_complete_wave_recording():
    g = Guest("radio/monitor-file.f", prelude=PRELUDE)
    mon = open_monitor(g)
    pcm = g.reserve(16000)
    first = render(g, mon, pcm)
    second = render(g, mon, pcm, FRAME + b"2", len(first) // 2)
    audio = io.BytesIO()
    with wave.open(audio, "wb") as wav:
        wav.setparams((1, 2, RATE, 0, "NONE", ""))
        wav.writeframes(first + second)
    data = audio.getvalue()
    arena, err = g.call("ARENA-NEW", 65536, g.call("A-XMEM"), results=2)
    assert err == 0
    vfs, err = g.call("VFS-NEW", arena, g.call("VFS-RAM-BINDING"), 0, results=2)
    assert err == 0
    name = b"/capture.wav"
    path = g.put(name), len(name)
    assert g.call("VFS-CREATE", *path, vfs)
    fd = g.call("VFS-OPEN", *path, vfs)
    assert g.call("VFS-WRITE-EXACT", g.put(data), len(data), fd) == 0
    assert g.call("VFS-CLOSE?", fd) == 0
    # One guest command opens the file, runs the modem and closes the file.
    previous = g.call_steps
    g.call_steps = 5_000_000
    try:
        assert g.call("PMON-INSPECT-FILE", *path, vfs, 91, mon) == 0
    finally:
        g.call_steps = previous
    lines = g.machine.drain_uart_output().decode("ascii").splitlines()
    assert len(lines) == 2
    for line, frame, lower, upper in zip(
        lines, (FRAME, FRAME+b"2"), (0, len(first)//2), (len(first)//2, (len(first)+len(second))//2)
    ):
        prefix, encoded = line.split("sample ")
        assert prefix.split() == ["RX", "N0CALL-1", ">", "APRS", "port", "7", "clock", "91"]
        sample, octets = encoded.strip().split(maxsplit=1)
        assert lower < int(sample) < upper
        assert bytes.fromhex(octets) == frame
    g.call("PMON-FREE", mon, results=0)


def test_external_observation_and_gap_never_invent_samples():
    g = Guest("radio/packet-monitor.f")
    mon = open_monitor(g, frames=2, history=4)
    buf = g.put(struct.pack("<3h", -32768, 3, 32767))
    assert g.call("PMON-FEED", buf, 4, 0, 7, mon) == 0
    assert g.call("PMON-FEED", buf, 2, 3, 7, mon) == -29
    assert g.call("PMON-RX-NEXT", 0, mon, results=2) == (0, 0)
    assert g.call("PMON-FEED", buf+4, 2, 3, 7, mon) == 0
    assert g.call("PMON-RX-NEXT", 0, mon, results=2) == (0, 0)
    hist = g.call("PMON-RX-HISTORY", mon)
    assert g.call("HISTORY-SPAN", 2, 1, 7, hist, results=3) == (0, 1, g.call("HISTORY-GAP"))
    obs, err = g.call("PMON-EXTERNAL", g.put(FRAME), len(FRAME), 0, 3, 9, 123, mon, results=2)
    assert err == 0 and field(g, obs, "FRAME.SAMPLED?") == 0
    assert field(g, obs, "FRAME.PORT") == 3 and field(g, obs, "FRAME.ARRIVAL-NS") == 123
    assert g.read(field(g, obs, "FRAME.DATA"), len(FRAME)) == FRAME
    g.call("PMON-FREE", mon, results=0)


@pytest.mark.parametrize("geometry", [(0, 20, 10, 2), (RATE, 0, 10, 2),
                                     (RATE, 20, 0, 2), (RATE, 20, 10, 0)])
def test_invalid_monitor_geometry(geometry):
    g = Guest("radio/packet-monitor.f")
    before = g.call("HEAP-FREE-BYTES")
    assert g.call("PMON-NEW", *geometry, results=2) == (0, -24)
    assert g.call("HEAP-FREE-BYTES") == before
