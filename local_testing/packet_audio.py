# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Buffer and sample-clock adapters for the public guest modem interfaces."""

from itertools import cycle

from packet_radio_guest import Guest


class Modem:
    def __init__(self, rate, *, capacity=512, block_frames=480, clock=1, roots=(), booted=None):
        self.g = g = Guest("signal/afsk1200-rx.f", "signal/afsk1200-tx.f", "net/ax25-ui.f", *roots, booted=booted)
        self.rate, self.capacity, self.clock = rate, capacity, clock
        self.block_frames = block_frames
        self.tx, self.rx = g.record("AFSK-TX-SIZE"), g.record("AFSK-RX-SIZE")
        self.stream, self.block = g.record("SAMPLE-STREAM-SIZE"), g.record("SAMPLE-BLOCK-SIZE")
        self.pcm = g.reserve(block_frames * 2)
        self.packet = g.reserve(capacity)
        size = g.call("AFSK-RX-RING-BYTES", rate)
        assert g.call("AFSK-RX-INIT", self.packet, capacity, g.reserve(size), size, rate, self.rx) == 0
        assert g.call("SAMPLE-INIT", 16, 1, 0, rate, clock, self.stream) == 0
        self.index = 0

    def transmit(self, frame, *, lead=12, trail=3, amplitude=12000, chunks=None):
        g = self.g
        assert g.call("AFSK-TX-START", g.put(frame), len(frame), lead, trail,
                      self.rate, amplitude, self.tx) == 0
        out = bytearray()
        for room in cycle(chunks or [self.block_frames]):
            assert 0 < room <= self.block_frames
            n = g.call("AFSK-TX-READ", self.pcm, room, self.tx)
            out.extend(g.read(self.pcm, 2*n))
            if n < room:
                return bytes(out)

    def receive(self, pcm, *, chunks=None, gap=0, deliver=None):
        g = self.g
        self.index += gap
        position, packets = 0, []
        for room in cycle(chunks or [self.block_frames]):
            data = pcm[position:position+2*room]
            if not data:
                break
            assert len(data) % 2 == 0 and 0 < room <= self.block_frames
            g.machine.memory.write_bytes(self.pcm, data)
            assert g.call("SAMPLE-PUBLISH", self.pcm, len(data), self.index, self.stream, self.block) == 0
            offset = 0
            while offset < len(data)//2:
                n, status = g.call("AFSK-RX-BLOCK", self.block, offset, self.rx, results=2)
                assert status == 0 and n > 0
                offset += n
                if g.call("FRAME-BUFFER-READY?", self.rx):
                    if deliver:
                        packet = deliver(self.rx, self.index+offset-1)
                    else:
                        packet = g.read(*g.call("FRAME-BUFFER@", self.rx, results=2))
                    if packet is not None:
                        packets.append((packet, self.index+offset))
                    assert g.call("@", g.call("AFSK-RX-NEXT", self.rx)) == self.index+offset
                    g.call("HDLC-RELEASE", self.rx, results=0)
            position += len(data)
            self.index += len(data)//2
        return packets
