#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The machine's web listener over KDOS TCP, through the emulated NIC.

Desk's web host (tui/applets/desk/desk-web.f) composes the HTTP listener
(web/http-listener.f) with KDOS TCP's inbound connections
(net/transports/kdos-tcp-inbound.f).  The guest program
web-listener-tcp.f opens it on port 80 with one route, GET /hello, and
pumps it.  Scripted TCP peers here reach it through MegaPad's NIC test
seam, with no network device:

- the first asks for /hello and reads the whole response, which leaves in
  several sends, then sees the machine close and closes in turn;
- the second asks for a path no route takes and is answered 404;
- the third stops partway through its request and resets the connection,
  which the listener ends without starting the route;
- the host refuses a port with no authority or a malformed one, and once
  closed it holds no socket or TCP connection but those waiting out their
  time after a close.
"""

from __future__ import annotations

import sys
import tempfile
import time
import unittest
from pathlib import Path
from typing import Any


LOCAL_TESTING = Path(__file__).resolve().parent
GUEST_SOURCE = LOCAL_TESTING / "web-listener-tcp.f"
PROFILE_NAME = "web-listener-tcp-qualification"
READY_MARKER = "WEB TCP READY"
FIRST_MARKER = "WEB TCP FIRST DONE"
SECOND_MARKER = "WEB TCP SECOND DONE"
THIRD_MARKER = "WEB TCP THIRD HELD"
PASS_MARKER = "WEB TCP PASS"
FAIL_MARKER = "WEB TCP FAIL"

sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402
from kdos_tls_memory_peer import (  # noqa: E402
    GUEST_IP,
    MEGAPAD_MAC,
    PEER_IP,
    PEER_MAC,
    TCP_ACK,
    TCP_FIN,
    TCP_PSH,
    TCP_RST,
    TCP_SYN,
    build_tcp_frame,
    parse_tcp_frame,
)
from kdos_tls_vertical_harness import (  # noqa: E402
    EXT_MEM_SIZE,
    TOTAL_WALL_TIMEOUT_S,
    guest_failures as _guest_failures,
    run_until as _run_until,
)


def _body() -> bytes:
    text = bytearray(b"hello from the machine")
    for index in range(len(text), 5000):
        text.append(10 if index % 64 == 63 else 97 + index % 26)
    return bytes(text)


BODY = _body()
HELLO_RESPONSE = (
    b"HTTP/1.1 200 OK\r\n"
    b"Content-Type: text/plain\r\n"
    b"Content-Length: 5000\r\n"
    b"Connection: close\r\n"
    b"\r\n" + BODY
)


class PlainTcpPeer:
    """A strict scripted TCP client for one connection to the listener.

    It sends its request once the handshake completes, acknowledges what
    the machine sends, and answers the machine's FIN with its own.  With
    STOP_AFTER set it sends only that many bytes of the request and waits
    for reset() instead.  Protocol surprises are kept in errors; NIC
    callbacks never raise.
    """

    WINDOW = 8192

    def __init__(self, request: bytes, client_port: int, client_isn: int,
                 stop_after: int | None = None, server_port: int = 80) -> None:
        self.request = request
        self.client_port = client_port
        self.server_port = server_port
        self.client_next = (client_isn + 1) & 0xFFFFFFFF
        self.client_isn = client_isn
        self.stop_after = stop_after
        self.server_next: int | None = None
        self.synack_seen = False
        self.response = bytearray()
        self.server_fin_seen = False
        self.client_fin_sent = False
        self.client_fin_acked = False
        self.reset_sent = False
        self.server_reset_seen = False
        self.errors: list[str] = []

    @property
    def key(self) -> tuple[int, int]:
        return (self.client_port, self.server_port)

    def inject_syn(self, nic: Any) -> None:
        frame = build_tcp_frame(MEGAPAD_MAC, PEER_MAC, PEER_IP, GUEST_IP,
                                self.client_port, self.server_port,
                                self.client_isn, 0, TCP_SYN, self.WINDOW)
        if not nic.inject_frame(frame):
            self.errors.append("nic refused the SYN")

    def reset(self, nic: Any) -> None:
        self._segment(nic, b"", TCP_RST | TCP_ACK)
        self.reset_sent = True

    def on_frame(self, nic: Any, frame: dict[str, Any]) -> None:
        flags = frame["flags"]
        payload = frame["payload"]
        if flags & TCP_RST:
            self.server_reset_seen = True
            if not self.reset_sent:
                self.errors.append(f"server reset: {frame['seq']}")
            return
        if self.reset_sent:
            return
        if flags & TCP_SYN:
            if self.synack_seen or not flags & TCP_ACK or frame["ack"] != self.client_next:
                self.errors.append(f"unexpected SYN: {frame['flags']:#x} {frame['ack']}")
                return
            self.synack_seen = True
            self.server_next = (frame["seq"] + 1) & 0xFFFFFFFF
            self._segment(nic, b"", TCP_ACK)
            request = self.request if self.stop_after is None else self.request[:self.stop_after]
            self._segment(nic, request, TCP_ACK | TCP_PSH)
            return
        if self.server_next is None:
            self.errors.append("segment before the handshake")
            return
        if frame["seq"] != self.server_next:
            self.errors.append(f"sequence {frame['seq']} where {self.server_next} was due")
            self._segment(nic, b"", TCP_ACK)
            return
        if self.client_fin_sent and frame["ack"] == self.client_next:
            self.client_fin_acked = True
        self.response.extend(payload)
        self.server_next = (self.server_next + len(payload)) & 0xFFFFFFFF
        if flags & TCP_FIN:
            self.server_next = (self.server_next + 1) & 0xFFFFFFFF
            self.server_fin_seen = True
            self._segment(nic, b"", TCP_ACK | TCP_FIN)
            self.client_fin_sent = True
        elif payload:
            self._segment(nic, b"", TCP_ACK)

    def _segment(self, nic: Any, payload: bytes, flags: int) -> None:
        frame = build_tcp_frame(MEGAPAD_MAC, PEER_MAC, PEER_IP, GUEST_IP,
                                self.client_port, self.server_port,
                                self.client_next, self.server_next or 0,
                                flags, self.WINDOW, payload)
        if not nic.inject_frame(frame):
            self.errors.append(f"nic refused a segment: {flags:#x}")
            return
        self.client_next = (self.client_next + len(payload)) & 0xFFFFFFFF
        if flags & (TCP_FIN | TCP_SYN):
            self.client_next = (self.client_next + 1) & 0xFFFFFFFF


class PeerMux:
    """Routes the machine's frames to the peer whose connection they are."""

    def __init__(self) -> None:
        self.peers: dict[tuple[int, int], PlainTcpPeer] = {}
        self.errors: list[str] = []

    def add(self, peer: PlainTcpPeer) -> None:
        self.peers[peer.key] = peer

    def callback(self, nic: Any):
        def on_tx(raw_frame: Any) -> None:
            try:
                frame = parse_tcp_frame(raw_frame)
                if frame is None:
                    return
                if frame["src_ip"] != GUEST_IP or frame["dst_ip"] != PEER_IP:
                    self.errors.append(f"addresses {frame['src_ip']} {frame['dst_ip']}")
                    return
                peer = self.peers.get((frame["dport"], frame["sport"]))
                if peer is None:
                    self.errors.append(f"frame for no peer: {frame['dport']}")
                    return
                peer.on_frame(nic, frame)
            except Exception as error:  # Keep emulator callbacks safe.
                self.errors.append(f"callback: {error!r}")
        return on_tx

    def state(self) -> str:
        lines = [f"mux errors={self.errors!r}"]
        for key, peer in self.peers.items():
            lines.append(
                f"peer {key}: synack={peer.synack_seen} fin={peer.server_fin_seen} "
                f"fin-acked={peer.client_fin_acked} reset={peer.server_reset_seen} "
                f"response={bytes(peer.response[:120])!r}... ({len(peer.response)} bytes) "
                f"errors={peer.errors!r}"
            )
        return "\n".join(lines)


def _autoexec() -> str:
    return "\n".join((
        "\\ autoexec.f - the web listener over KDOS TCP",
        "ENTER-USERLAND",
        "REQUIRE tui/applets/desk/desk-web.f",
        "REQUIRE local_testing/web-listener-tcp.f",
        "TX-FLUSH",
    )) + "\n"


def _profile() -> object:
    return harness.Profile(
        roots=("tui/applets/desk/desk-web.f",),
        resources=(),
        autoexec=_autoexec(),
        ready_markers=(PASS_MARKER,),
        stable_markers=(PASS_MARKER,),
        failure_markers=(
            FAIL_MARKER,
            "STACK ",
            "dictionary full",
            "Module not found",
            "Path component not found",
            "? (not found)",
        ),
        initial_files=(("local_testing/web-listener-tcp.f", GUEST_SOURCE.read_bytes()),),
        linked=False,
        requires_network=False,
        include_large_sample=False,
    )


def _request(path: str) -> bytes:
    return f"GET {path} HTTP/1.1\r\nHost: 10.0.0.2\r\n\r\n".encode()


class TestWebListenerTcp(unittest.TestCase):
    """Three peers through one listener, each to its end."""

    def test_requests_reach_the_route_and_end_cleanly(self) -> None:
        profile = _profile()
        previous = harness.PROFILES.get(PROFILE_NAME)
        harness.PROFILES[PROFILE_NAME] = profile
        try:
            with tempfile.TemporaryDirectory(prefix="akashic-web-listener-tcp-") as directory:
                image = harness.build_image(PROFILE_NAME, Path(directory) / "tcp.img")
                with harness.MachineSession.from_bios(
                    harness.MEGAPAD_ROOT / "bios.asm",
                    storage_image=image,
                    cols=120,
                    rows=40,
                    batch_steps=500_000,
                    ext_mem_size=EXT_MEM_SIZE,
                    num_cores=1,
                ) as machine:
                    mux = PeerMux()
                    nic = machine.system.nic
                    nic.on_tx_frame = mux.callback(nic)
                    steps = [0]
                    started = time.monotonic()
                    deadline = started + TOTAL_WALL_TIMEOUT_S

                    def until(marker: str) -> None:
                        try:
                            _run_until(machine, profile, marker, deadline=deadline, steps=steps)
                        except Exception as error:
                            self.fail(f"{error}\n{mux.state()}\n{machine.raw_text()[-2000:]}")

                    machine.boot()
                    until(READY_MARKER)

                    first = PlainTcpPeer(_request("/hello"), 50000, 1999)
                    mux.add(first)
                    first.inject_syn(nic)
                    machine.send_text("x")
                    until(FIRST_MARKER)
                    self.assertEqual(bytes(first.response), HELLO_RESPONSE, mux.state())
                    self.assertTrue(first.server_fin_seen, mux.state())

                    second = PlainTcpPeer(_request("/missing"), 50001, 2999)
                    mux.add(second)
                    second.inject_syn(nic)
                    machine.send_text("x")
                    until(SECOND_MARKER)
                    self.assertTrue(
                        bytes(second.response).startswith(b"HTTP/1.1 404 Not Found\r\n"),
                        mux.state(),
                    )
                    self.assertIn(b"Content-Length: 0\r\n", bytes(second.response))

                    third = PlainTcpPeer(_request("/hello"), 50002, 3999, stop_after=20)
                    mux.add(third)
                    third.inject_syn(nic)
                    machine.send_text("x")
                    until(THIRD_MARKER)
                    self.assertEqual(bytes(third.response), b"", mux.state())
                    third.reset(nic)
                    machine.send_text("x")
                    until(PASS_MARKER)

                    raw = machine.raw_text()
                    self.assertNotIn(FAIL_MARKER, raw, mux.state())
                    self.assertFalse(_guest_failures(profile, machine), raw[-2000:])
                    self.assertFalse(mux.errors, mux.state())
                    for peer in (first, second, third):
                        self.assertFalse(peer.errors, mux.state())
                    self.assertTrue(first.client_fin_acked, mux.state())
                    self.assertTrue(second.client_fin_acked, mux.state())
                    print(
                        f"web listener over TCP: PASS ({steps[0]:,} guest steps, "
                        f"{time.monotonic() - started:.2f}s)"
                    )
        finally:
            if previous is None:
                harness.PROFILES.pop(PROFILE_NAME, None)
            else:
                harness.PROFILES[PROFILE_NAME] = previous


if __name__ == "__main__":
    unittest.main()
