#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Run web/http-listener.f over memory ports, for checks of its routes.

An acceptor hands the listener one server end of a memory pair at a time
(net/transports/memory-duplex.f).  A check writes a request to the client
end, pumps the listener, and reads what came back.  ACCEPTOR is the Forth
that does so: SETUP opens the listener LSN for the authority site.test,
and EXCHANGE runs one request.  Guest runs a suite's lines on one shared
native machine and places strings in its memory, and the reply helpers
read an HTTP/1.1 response.
"""

from __future__ import annotations

import re

from native_forth import NativeForth


ACCEPTOR = r"""
: OK?  ( status -- ) IF ." SETFAIL" CR THEN ;
\ The acceptor: CONNECT makes a memory pair and leaves its server end for
\ the next accept; the check drives the client end, which CLIENT names.
4096 CONSTANT RING
VARIABLE PENDING  VARIABLE RELEASED  VARIABLE CLIENT
: P.CLIENT  ( pair -- endpoint ) ;
: P.SERVER  ( pair -- endpoint ) NMD-ENDPOINT-SIZE + ;
: P.CPORT  ( pair -- port ) NMD-ENDPOINT-SIZE 2* + ;
: P.SPORT  ( pair -- port ) P.CPORT NET-IO-PORT-SIZE + ;
: P.RINGS  ( pair -- a ) P.SPORT NET-IO-PORT-SIZE + ;
: PAIR-BYTES  ( -- u ) 0 P.RINGS RING 2* + ;
: CONNECT  ( -- )
    PAIR-BYTES ALLOCATE OK? DUP PAIR-BYTES 0 FILL DUP CLIENT !
    DUP P.RINGS RING 2 PICK P.CLIENT NMD-ENDPOINT-INIT OK?
    DUP P.RINGS RING + RING 2 PICK P.SERVER NMD-ENDPOINT-INIT OK?
    DUP P.CLIENT OVER P.SERVER NMD-PAIR OK?
    DUP P.CLIENT OVER P.CPORT NMD-BIND OK?
    DUP P.SERVER OVER P.SPORT NMD-BIND OK?
    DUP P.CPORT NIO-OPEN OK? DUP P.SPORT NIO-OPEN OK?
    P.SPORT PENDING ! ;
: ACCEPT-PORT  ( context -- port | 0 ) DROP PENDING @ 0 PENDING ! ;
: RELEASE-PORT  ( port context -- ) 2DROP 1 RELEASED +! ;
: DISCONNECT  ( -- )
    CLIENT @ DUP P.CLIENT OVER P.SERVER NMD-PAIR-FINI DROP FREE 0 CLIENT ! ;

CREATE CONFIG HLSN-CONFIG-SIZE ALLOT
CREATE LSN HLSN-SIZE ALLOT
: AUTH$  ( -- a u ) S" site.test" ;
: SETUP  ( -- )
    CONFIG HLSN-CONFIG-INIT
    ['] ACCEPT-PORT CONFIG HLSNC.ACCEPT-XT !
    ['] RELEASE-PORT CONFIG HLSNC.RELEASE-XT !
    1024 CONFIG HLSNC.HEAD-U ! 256 CONFIG HLSNC.RX-U !
    512 CONFIG HLSNC.REPLY-U ! 64 CONFIG HLSNC.SEND-U !
    AUTH$ CONFIG HLSNC.AUTHORITY-U ! CONFIG HLSNC.AUTHORITY-A !
    CONFIG LSN HLSN-INIT OK? 0 RELEASED ! ;
SETUP

\ Write the U bytes at A to the client end.
: SEND$  ( a u -- )
    BEGIN DUP WHILE
        2DUP CLIENT @ P.CPORT NIO-SEND OK? TUCK - >R + R>
    REPEAT 2DROP ;
CREATE GOT RING ALLOT  VARIABLE GOT-U
: PUMP  ( n -- ) 0 ?DO LSN HLSN-STEP DROP LOOP ;
\ Read what the client end holds.
: TAKE  ( -- )
    0 GOT-U !
    BEGIN
        GOT GOT-U @ + RING GOT-U @ - CLIENT @ P.CPORT NIO-RECV
        SWAP DUP GOT-U +! 0= SWAP NIO-S-OK <> OR
    UNTIL ;
\ Show what came back between markers, each CR as \r.
: SHOW  ( -- )
    ." {{REPLY:" GOT GOT-U @ 0 ?DO
        DUP I + C@ DUP 13 = IF DROP ." \r" ELSE EMIT THEN
    LOOP DROP ." :REPLY}}" CR ;
\ One exchange: connect, send REQUEST, pump N times, show the reply.
: EXCHANGE  ( request-a request-u n -- )
    >R CONNECT SEND$ R> PUMP TAKE SHOW DISCONNECT ;
"""

STRING_BYTES = 8192


def suite(roots: tuple[str, ...], *prelude: str) -> NativeForth:
    """A native suite over ROOTS and memory ports, with the acceptor and
    then PRELUDE loaded."""

    lines = [*ACCEPTOR.strip().splitlines()]
    for part in prelude:
        lines.extend(part.strip().splitlines())
    return NativeForth((*roots, "net/transports/memory-duplex.f"), prelude=tuple(lines))


class Guest:
    """A suite's shared machine, the strings placed in its memory, and its
    replies."""

    def __init__(self, forth: NativeForth) -> None:
        self.forth = forth.shared()
        output = self.run([f"{STRING_BYTES} ALLOCATE OK? DUP . CONSTANT STRINGS CR"])
        self.strings = int(output.split()[0])
        self.cursor = 0
        self.placed: dict[bytes, str] = {}

    def run(self, lines: list[str], max_steps: int = 2_000_000_000) -> str:
        output = self.forth.run(lines, max_steps).decode("utf-8", "replace")
        assert "??" not in output, output[-3000:]
        assert "SETFAIL" not in output, output[-3000:]
        return output.replace("\r", "")

    def text(self, value: str | bytes) -> str:
        """The address and length of VALUE, placed once in guest memory."""
        data = value.encode() if isinstance(value, str) else value
        if data not in self.placed:
            address = self.strings + self.cursor
            self.forth.runtime.memory.write_bytes(address, data)
            self.cursor = (self.cursor + len(data) + 8) & ~7
            assert self.cursor < STRING_BYTES
            self.placed[data] = f"{address} {len(data)}"
        return self.placed[data]

    def exchange(self, request: str, pumps: int = 200) -> str:
        output = self.run([f"{self.text(request)} {pumps} EXCHANGE"])
        return replies(output)[0]


def replies(output: str) -> list[str]:
    found = re.findall(r"\{\{REPLY:(.*?):REPLY\}\}", output, re.S)
    assert found, output
    return [reply.replace("\\r", "\r") for reply in found]


def get(path: str, method: str = "GET", host: str = "site.test") -> str:
    return f"{method} {path} HTTP/1.1\r\nHost: {host}\r\n\r\n"


def status(reply: str) -> int:
    return int(reply.split(" ", 2)[1])


def header(reply: str, name: str) -> str | None:
    """The value of the response header NAME, or None."""

    head = reply.split("\r\n\r\n", 1)[0]
    for line in head.split("\r\n")[1:]:
        field, _, value = line.partition(":")
        if field.lower() == name.lower():
            return value.strip()
    return None


def body(reply: str) -> str:
    return reply.split("\r\n\r\n", 1)[1]
