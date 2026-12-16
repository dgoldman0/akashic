# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""An addressed station built from the shared UI codec, frame FIFO and modem."""

from packet_audio import Modem


class Station(Modem):
    def __init__(self, call, ssid, rate, *, clock=1, capacity=300, roots=(), booted=None):
        super().__init__(rate, capacity=capacity, clock=clock,
                         roots=("net/ax25-port.f", "net/kiss.f", "net/transports/serial-console.f", *roots), booted=booted)
        g = self.g
        self.call, self.ssid = call, ssid
        self.ui = g.record("AX25-UI-SIZE")
        self.path = g.reserve(14)
        self.desc = g.record("FRAME-DESC-SIZE")
        self.storage = g.reserve(capacity)
        self.out = g.reserve(capacity)
        port_bytes = g.call("FRAME-PORT-BYTES", 1)
        self.queue = g.reserve(port_bytes)
        assert g.call("FRAME-PORT-INIT", 6, 1, self.queue, port_bytes) == 0
        self.serial = g.record("NET-IO-PORT-SIZE")
        assert g.call("SERIAL-CONSOLE-BIND", self.serial) == g.call("NIO-OPEN", self.serial) == 0

    def encode(self, destination, dest_ssid, payload):
        g = self.g
        for ptr, call, ssid, high in ((self.path, destination, dest_ssid, 1),
                                      (self.path+7, self.call, self.ssid, 0)):
            assert g.call("AX25-ADDRESS!", g.put(call.encode()), len(call), ssid, high, ptr) == 0
        g.call("AX25-UI!", self.path, 2, 3, 240, g.put(payload), len(payload), self.ui, results=0)
        n, status = g.call("AX25-UI-ENCODE", self.ui, self.out, self.capacity, results=2)
        assert status == 0
        return g.read(self.out, n)

    def offer(self, buffer, last_sample=None, *, room=None):
        g = self.g
        assert g.call("FRAME-INIT", self.storage, self.capacity if room is None else room,
                      0, self.clock, 0, self.desc) == 0
        if last_sample is not None:
            g.call("FRAME-SAMPLE!", last_sample, self.clock, self.desc, results=0)
        return g.call("AX25-PORT-OFFER", buffer, self.ui, self.desc, self.queue)

    def take(self):
        g = self.g
        desc, size, status = g.call("FRAME-TAKE", self.capacity, self.queue, results=3)
        assert status == 0 and desc == self.desc
        return g.read(g.call("@", desc), size)

    def deliver(self, buffer, last_sample):
        assert self.offer(buffer, last_sample) == 0
        assert self.g.call("@", self.g.call("FRAME.SAMPLE-INDEX", self.desc)) == last_sample
        return self.take()

    def kiss_write(self, raw):
        g = self.g
        data = g.put(raw)
        size = g.call("KISS-WIRE-BYTES", data, len(raw), 0)
        wire = g.reserve(size)
        assert g.call("KISS-ENCODE", data, len(raw), 0, wire, size, results=2) == (size, 0)
        tx = g.record("KISS-TX-SIZE")
        assert g.call("KISS-TX-START", wire, size, tx) == 0
        assert g.call("KISS-WRITE", self.serial, tx) == 0
        return g.machine.drain_uart_output()

    def kiss_receive(self, wire):
        g = self.g
        rx = g.record("KISS-RX-SIZE")
        assert g.call("KISS-RX-INIT", g.reserve(self.capacity), self.capacity, g.reserve(3), 3, rx) == 0
        g.machine.inject_uart_input(wire)
        for _ in range(len(wire)+1):
            if g.call("KISS-READ", self.serial, rx) == 0:
                assert self.offer(rx) == 0
                return self.take()
        raise AssertionError("serial interface did not deliver a complete KISS data frame")
