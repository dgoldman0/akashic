# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Guest station fixture and independent AX.25 wire vectors."""
from radio_mail_volume import MailVolume


class Endpoint(MailVolume):
    def __init__(self, call, ssid=0, *, roots=(), **kwargs):
        roots = ("radio/station.f", "net/kiss.f", *roots)
        super().__init__(roots=roots, **kwargs)
        g = self.g
        self.call_name, self.ssid = call, ssid
        self.path = g.reserve(14)
        for offset, name, number, high in [(0, b"APRS", 0, 1), (7, call, ssid, 0)]:
            assert g.call("AX25-ADDRESS!", *self.span(name), number, high, self.path + offset) == 0
        size = g.call("FRAME-PORT-BYTES", 2)
        self.queue = g.reserve(size)
        assert g.call("FRAME-PORT-INIT", 6, 2, self.queue, size) == 0
        self.st = g.record("STATION-SIZE")
        assert self.durable_call("STATION-OPEN", self.path, 2, 3, 7, self.queue, 600, self.d, self.st) == 0

    def station(self, name, *args, results=1):
        return self.durable_call("STATION-"+name, *args, self.st, results=results)

    def arm(self, room=None):
        g = self.g
        size = g.call("STATION-FRAME-MAX") if room is None else room
        assert self.station("OUTPUT!", g.reserve(size), size, g.record("FRAME-DESC-SIZE"), 54321) == 0

    def take(self):
        g = self.g
        frame, n, status = g.call("FRAME-TAKE", 300, self.queue, results=3)
        if status == 1:
            return None
        assert status == 0
        assert g.call("@", g.call("FRAME.PORT", frame)) == 3
        return g.read(g.call("@", frame), n)

    def receive(self, raw, now, *, port=3):
        g = self.g
        desc = g.record("FRAME-DESC-SIZE")
        assert g.call("FRAME-INIT", *self.span(raw), port, 8, 12345, desc) == 0
        result = self.station("RECEIVE", desc, now, results=2)
        assert g.read(g.call("@", desc), len(raw)) == raw
        return result

    def queue_text(self, peer=b"NOCALL", text=b"Testing", number=b"003", *, now=10, expires=200):
        return self.station("QUEUE", *self.span(peer), *self.span(text), *self.span(number),
                            now, expires, 30, results=2)

    def kiss(self, raw):
        g = self.g
        data, n = self.span(raw)
        size = g.call("KISS-WIRE-BYTES", data, n, 3)
        out = g.reserve(size)
        assert g.call("KISS-ENCODE", data, n, 3, out, size, results=2) == (size, 0)
        return g.read(out, size)

    def unkiss(self, wire):
        g = self.g
        rx = g.record("KISS-RX-SIZE")
        assert g.call("KISS-RX-INIT", g.reserve(300), 300, g.reserve(8), 8, rx) == 0
        assert g.call("KISS-FEED", *self.span(wire), rx) == len(wire)
        assert g.call("FRAME-BUFFER-READY?", rx)
        assert g.call("@", g.call("KISS.PORT", rx)) == 3
        return g.read(*g.call("FRAME-BUFFER@", rx, results=2))


def ax25_call(name, ssid=0, *, last=False, high=False):
    return bytes(c << 1 for c in name.ljust(6, b" ")) + bytes([96 | ssid << 1 | last | high << 7])


def packet(peer, info, ssid=0):
    return ax25_call(b"APRS", high=True) + ax25_call(peer, ssid, last=True) + b"\x03\xf0" + info
