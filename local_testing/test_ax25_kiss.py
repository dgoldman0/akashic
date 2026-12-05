"""Byte vectors, bounded writes and incremental KISS over real NIO ports."""

import pytest

from packet_radio_guest import Guest


@pytest.fixture
def g():
    return Guest("net/ax25-ui.f", "net/kiss.f", "net/transports/memory-duplex.f")


def address(call, ssid=0, high=False, last=False):
    return bytes(ord(c) * 2 for c in call.ljust(6)) + bytes([0x60 + ssid * 2 + 128 * high + last])


def test_address_and_frame(g):
    stations = [("APRS", 0, True), ("N0CALL", 15, False),
                ("WIDE1", 1, True), ("WIDE2", 2, False)]
    path = g.reserve(28)
    text = g.reserve(6)
    for i, (call, ssid, high) in enumerate(stations):
        wire = path + 7 * i
        assert g.call("AX25-ADDRESS!", g.put(call.encode()), len(call), ssid, high, wire) == 0
        assert g.read(wire, 7) == address(call, ssid, high)
        assert g.call("AX25-ADDRESS@", wire, text, len(call)-1, results=4) == (len(call), 0, 0, -18)
        assert g.call("AX25-ADDRESS@", wire, text, 6, results=4) == (len(call), ssid, -int(high), 0)
        assert g.read(text, len(call)) == call.encode()
    ui = g.record("AX25-UI-SIZE")
    decoded = g.record("AX25-UI-SIZE")
    for count, ctrl, pid, payload in ((2, 3, 240, b""), (3, 19, 6, b"abc"),
                                       (4, 3, 0xffc1, bytes(range(256)))):
        expected = b"".join(address(*v, last=i == count-1) for i, v in enumerate(stations[:count]))
        expected += bytes([ctrl]) + pid.to_bytes(1 + (pid > 255), "big") + payload
        g.call("AX25-UI!", path, count, ctrl, pid, g.put(payload), len(payload), ui, results=0)
        n = len(expected)
        out = g.put(b"\xa5" * (n + 1))
        assert g.call("AX25-UI-ENCODE", ui, out, n-1, results=2) == (n, -18)
        assert g.read(out, n+1) == b"\xa5" * (n+1)
        assert g.call("AX25-UI-ENCODE", ui, out, n, results=2) == (n, 0)
        assert g.read(out, n+1) == expected + b"\xa5"
        assert g.call("AX25-UI-DECODE", out, n, decoded) == 0
        info = out+n-len(payload)
        assert [g.call("@", decoded + i*8) for i in range(6)] == [out, count, ctrl, pid, info, len(payload)]
        before = g.read(decoded, 48)
        for bad in (expected[:13], b" " + expected[1:], expected[:count*7] + b"\x01\xf0",
                    expected[:count*7] + b"\x03\xff", expected[:count*7] + b"\x03\xf0" + bytes(257)):
            assert g.call("AX25-UI-DECODE", g.put(bad), len(bad), decoded) == -24
            assert g.read(decoded, 48) == before


def kiss_encode(g, data, port):
    addr = g.put(data)
    n = g.call("KISS-WIRE-BYTES", addr, len(data), port)
    out = g.put(b"\xaa" * n)
    assert g.call("KISS-ENCODE", addr, len(data), port, out, n-1, results=2) == (n, -18)
    assert g.read(out, n) == b"\xaa" * n
    assert g.call("KISS-ENCODE", addr, len(data), port, out, n, results=2) == (n, 0)
    return g.read(out, n)


@pytest.mark.parametrize("chunk", [1, 31])
def test_stream_resynchronizes_and_retains_next_frame(g, chunk):
    rx = g.record("KISS-RX-SIZE")
    assert g.call("KISS-RX-INIT", g.reserve(4), 4, g.reserve(chunk), chunk, rx) == 0
    raw = b"\xc0\xdbAB"
    wire = kiss_encode(g, raw, 12)
    assert wire == bytes.fromhex("c0 db dc db dc db dd 41 42 c0")
    stream = b"noise\xc0\x01bad\xc0\x00\xdb\x33\x00\xc0\x00long!\xc0" + wire + kiss_encode(g, b"B", 1)
    addr = g.put(stream)
    offset, frames = 0, []
    while offset < len(stream):
        n = g.call("KISS-FEED", addr+offset, min(chunk, len(stream)-offset), rx)
        assert n > 0
        offset += n
        if g.call("FRAME-BUFFER-READY?", rx):
            frames.append((g.call("@", g.call("KISS.PORT", rx)), g.read(*g.call("FRAME-BUFFER@", rx, results=2))))
            g.call("KISS-RELEASE", rx, results=0)
    assert frames == [(12, raw), (1, b"B")]


def test_split_nio_write_and_disconnect(g):
    ends, ports = [], []
    for _ in range(2):
        end, port = g.record("NMD-ENDPOINT-SIZE"), g.record("NET-IO-PORT-SIZE")
        assert g.call("NMD-ENDPOINT-INIT", g.reserve(3), 3, end) == 0
        ends.append(end)
        ports.append(port)
    assert g.call("NMD-PAIR", *ends) == 0
    for end, port in zip(ends, ports):
        assert g.call("NMD-BIND", end, port) == g.call("NIO-OPEN", port) == 0
    rx, tx = g.record("KISS-RX-SIZE"), g.record("KISS-TX-SIZE")
    assert g.call("KISS-RX-INIT", g.reserve(9), 9, g.reserve(2), 2, rx) == 0
    wire = kiss_encode(g, b"\xc0\xdb", 0) + kiss_encode(g, b"B", 3)
    assert g.call("KISS-TX-START", g.put(wire), len(wire), tx) == 0
    packets = []
    for _ in range(30):
        assert g.call("KISS-WRITE", ports[0], tx) in (0, 4)
        if g.call("KISS-READ", ports[1], rx) == 0:
            packets.append(g.read(*g.call("FRAME-BUFFER@", rx, results=2)))
            g.call("KISS-RELEASE", rx, results=0)
        if len(packets) == 2:
            break
    assert packets == [b"\xc0\xdb", b"B"]
    assert g.call("KISS-TX-START", g.put(wire), len(wire), tx) == 0
    assert g.call("KISS-WRITE", ports[0], tx) == 4
    g.call("NIO-CLOSE", ports[1], results=0)
    stopped = g.call("KISS-WRITE", ports[0], tx)
    assert stopped in (1, 2, 3)
    assert g.call("KISS-WRITE", ports[0], tx) == stopped
