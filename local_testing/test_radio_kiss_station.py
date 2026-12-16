# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Drive the KDOS station through the guest UART and a backpressured byte port."""
from radio_station_transport import short_port
from radio_mail_volume import MailVolume
from radio_station_endpoint import ax25_call, packet


def kiss(raw, port=3):
    payload = bytes([port << 4]) + raw
    return b"\xc0" + payload.replace(b"\xdb", b"\xdb\xdd").replace(b"\xc0", b"\xdb\xdc") + b"\xc0"


class Link(MailVolume):
    def __init__(self, local=b"NOCALL", ssid=0, **kwargs):
        super().__init__(roots=("radio/kiss-station.f", "net/transports/serial-console.f",
                                "net/transports/memory-duplex.f"), **kwargs)
        g = self.g
        self.path = g.put(ax25_call(b"APRS", high=True) + ax25_call(local, ssid, last=True))
        self.link, err = self.durable_call("KST-NEW", self.path, 2, 3, 7, 600, self.d, 6, results=2)
        assert err == 0 and self.link
        self.station = g.call("KST-STATION", self.link)
        self.serial = g.record("NET-IO-PORT-SIZE")
        assert g.call("SERIAL-CONSOLE-BIND", self.serial) == 0
        assert g.call("NIO-OPEN", self.serial) == 0
        assert g.call("KST-ATTACH", self.serial, self.link) == 0

    def poll(self, now, transmit=True):
        return self.durable_call("KST-POLL-AT", now, now * 1000, -int(transmit), self.link, results=2)

    def queue(self, expires=200):
        return self.durable_call("STATION-QUEUE", *self.span(b"NOCALL"), *self.span(b"Testing"),
                                 *self.span(b"003"), 10, expires, 30, self.station, results=2)


def test_guest_uart_receive_only_then_duplicate_after_restart():
    request = kiss(packet(b"N0CALL", b":NOCALL   :Testing{003", 14))
    ack = kiss(packet(b"NOCALL", b":N0CALL-14:ack003"))
    station = Link()
    machine = station.g.machine
    machine.inject_uart_input(kiss(packet(b"N0CALL", b":NOCALL   :Wrong port{004", 14), 2) + request[:7])
    assert station.poll(11, False) == (0, 0)
    assert station.poll(11, False) == (4, 0)
    machine.inject_uart_input(request[7:])
    assert station.poll(12, False) == (0, 0)
    assert machine.drain_uart_output() == b""
    assert station.call("COUNTS", results=3) == (1, 0, 0)
    address, n, err = station.call("PAYLOAD", 1, results=3)
    assert err == 0 and station.g.read(address, n) == packet(b"N0CALL", b":NOCALL   :Testing{003", 14)
    reopened = Link(files=station.files())
    reopened.g.machine.inject_uart_input(request)
    assert reopened.poll(41) == (0, 0)
    assert reopened.g.machine.drain_uart_output() == ack
    assert reopened.call("COUNTS", results=3) == (1, 0, 0)
    assert reopened.g.call("KST-FREE", reopened.link, results=0) == ()


def test_short_write_disconnect_retry_and_peer_acknowledgement():
    sender = Link(b"N0CALL", 14)
    g = sender.g
    peer = short_port(g, sender.link)
    assert sender.queue() == (1, 0)
    assert g.call("KST-ATTACH", sender.link, sender.link) == -24
    assert sender.poll(10) == (4, 0)
    assert sender.call("ATTEMPT", 1, 1, results=4) == (10, 0, 1, 0)
    buf = g.reserve(3)
    assert g.call("NIO-RECV", buf, 3, peer, results=2) == (3, 0)
    request = kiss(packet(b"N0CALL", b":NOCALL   :Testing{003", 14))
    assert g.read(buf, 3) == request[:3]
    assert g.call("KST-ATTACH", 0, sender.link) == 0
    assert sender.poll(39) == (4, 0)
    assert g.call("KST-ATTACH", g.record("NET-IO-PORT-SIZE"), sender.link) == -24
    peer = short_port(g, sender.link)
    wire = bytearray()
    for _ in range((len(request) + 2) // 3):
        status, err = sender.poll(40)
        assert err == 0
        n, err = g.call("NIO-RECV", buf, 3, peer, results=2)
        assert err == 0
        wire += g.read(buf, n)
        assert status == (0 if len(wire) == len(request) else 4)
    assert wire == request
    assert sender.call("ATTEMPT", 1, 1, results=4) == (10, 0, 1, 0)
    assert sender.call("ATTEMPT", 1, 2, results=4) == (40, 40, 2, 0)
    assert g.call("KST-ATTACH", sender.serial, sender.link) == 0
    g.machine.inject_uart_input(kiss(packet(b"NOCALL", b":N0CALL-14:ack003")))
    assert sender.poll(41) == (0, 0)
    assert sender.call("STATUS", 1, results=5) == (3, 2, 41, 200, 0)
    assert g.machine.drain_uart_output() == b""


def test_detached_expiry_and_invalid_port():
    station = Link(b"N0CALL", 14)
    assert station.queue(expires=15) == (1, 0)
    assert station.durable_call("KST-POLL", -1, station.link, results=2) == (2, -24)
    assert station.g.machine.drain_uart_output() == b""
    assert station.call("STATUS", 1, results=5) == (0, 0, 10, 15, 0)
    assert station.g.call("KST-ATTACH", 0, station.link) == 0
    assert station.poll(16) == (4, 0)
    assert station.call("STATUS", 1, results=5) == (5, 0, 16, 15, 0)
    assert station.g.call("KST-NEW", station.path, 2, 16, 7, 600, station.d, 6, results=2) == (0, -24)


def test_expiry_at_a_blocked_serial_port_depends_on_whether_a_byte_was_sent():
    for prefill in (b"old", b""):
        sender = Link(b"N0CALL", 14)
        g = sender.g
        peer = short_port(g, sender.link, prefill=prefill)
        assert sender.queue(expires=12) == (1, 0)
        assert sender.poll(11) == (4, 0)
        buf = g.reserve(3)
        assert g.call("NIO-RECV", buf, 3, peer, results=2) == (3, 0)
        wire = bytearray(g.read(buf, 3))
        if prefill:
            assert wire == prefill
            assert sender.poll(12) == (4, 0)
            assert g.call("NIO-RECV", buf, 3, peer, results=2) == (0, 0)
            assert sender.call("STATUS", 1, results=5)[:2] == (5, 1)
            assert sender.call("ATTEMPT", 1, 1, results=4) == (11, 12, 7, 0)
        else:
            request = kiss(packet(b"N0CALL", b":NOCALL   :Testing{003", 14))
            while len(wire) < len(request):
                status, err = sender.poll(12)
                assert err == 0
                n, err = g.call("NIO-RECV", buf, 3, peer, results=2)
                assert err == 0 and n > 0
                wire += g.read(buf, n)
            assert wire == request and status == 0
            assert sender.call("ATTEMPT", 1, 1, results=4) == (11, 12, 2, 0)



def test_unusable_frames_neither_fail_the_poll_nor_skip_its_transmit_turn():
    sender = Link(b"N0CALL", 14)
    g = sender.g
    assert sender.queue() == (1, 0)
    connected = ax25_call(b"N0CALL", 14) + ax25_call(b"NOCALL", last=True) + b"\x00\xf0hello"
    g.machine.inject_uart_input(kiss(connected))
    assert sender.poll(11) == (0, 0)
    assert g.machine.drain_uart_output() == kiss(packet(b"N0CALL", b":NOCALL   :Testing{003", 14))
    assert sender.call("ATTEMPT", 1, 1, results=4) == (11, 11, 2, 0)
    oversize = b"\xc0\x30" + bytes(range(1, 0xc0)) * 2 + b"\xc0"
    g.machine.inject_uart_input(kiss(packet(b"NOCALL", b":N0CALL-14:bad{123456"))
                                + b"\xc0\x30\xdb\x33\xc0" + b"\xc0\x31cmd\xc0" + oversize
                                + kiss(packet(b"NOCALL", b":N0CALL-14:hello{7")))
    for _ in range(8):
        status, err = sender.poll(12)
        assert err == 0 and status in (0, 4)
    assert g.call("STATION-DISCARDS", sender.station, results=2) == (2, -24)
    assert g.call("KST-RX-DISCARDS", sender.link, results=2) == (2, 1)
    assert sender.call("COUNTS", results=3) == (1, 1, 0)
    assert g.machine.drain_uart_output() == kiss(packet(b"N0CALL", b":NOCALL   :ack7", 14))
