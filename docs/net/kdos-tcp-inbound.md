<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Inbound KDOS TCP transport

`akashic/net/transports/kdos-tcp-inbound.f` listens on a KDOS TCP port and
gives each connection it accepts as an open NIO byte stream (`net/io-port.f`).
Its three words make the acceptor of an HTTP listener
(`web/http-listener.f`), with the listener record as their context; Desk's
web host composes them that way (`tui/applets/desk/desk-web.f`).

```forth
REQUIRE net/transports/kdos-tcp-inbound.f

port listener KDOSTCPL-OPEN            ( -- status )
listener KDOSTCPL-ACCEPT-PORT          ( -- nio-port | 0 )
nio-port listener KDOSTCPL-RELEASE-PORT ( -- )
listener KDOSTCPL-POLL                 ( -- )
listener KDOSTCPL-CLOSE                ( -- status )
```

`listener` addresses `KDOSTCPL-SIZE` bytes the caller owns.
`KDOSTCPL-OPEN` takes a port from 1 to 65535 and opens, binds and listens on
one KDOS TCP socket; it answers `KDOSTCP-S-INVALID` for another port,
`KDOSTCP-S-BUSY` while another owner holds the network, and
`KDOSTCP-S-LOWER` when KDOS refuses the socket, the port or the listen.

## The network, one call at a time

Each lower call runs inside one claim of the machine's network token
(`net/kdos-network-owner.f`, `KDOSNET-WITH`), never across a connection's
life, so the machine's other transports interleave with every connection.
A network another owner holds answers as waiting: a receive or send moves
nothing yet, and a reset is tried again later.

## Accepted connections

`KDOSTCPL-ACCEPT-PORT` dequeues one completed connection from the socket's
backlog and answers its open port, or 0 when none waits, the network is busy
or no connection record can be had. Each connection takes a record from the
heap: its NIO port first, so the port's address is the record's, then the
accepted socket. The port behaves as follows:

- a receive answers the bytes the socket holds, nothing yet while the
  connection stands, the end once the peer has closed its side and every
  byte is read, and failure once the connection is reset or gone;
- a send answers the bytes the socket took;
- a close sends FIN once every byte is sent, waiting up to
  `KDOSTCP-CLOSE-TIMEOUT-MS` (2,000 ms) for that and resetting the
  connection after, which counts as a failed close;
- a cancel resets the connection at once;
- a poll runs the machine's TCP service once (`TCP-POLL`).

`KDOSTCPL-RELEASE-PORT` takes a port back once its connection has ended: it
resets the socket if the port still holds one and frees the record. A reset
that meets a busy network leaves the record lingering on the listener, and
each `KDOSTCPL-POLL` runs the TCP service and tries the lingering resets
again. `KDOSTCPL-CLOSE` closes the listening socket, which KDOS resets with
what waits in its backlog; the HTTP listener over it ends its connections
first.

A connection the machine closes first waits out TCP's quiet time in KDOS
(`TCP-2MSL`, 60 s) before its TCB is reused. KDOS sizes its pool of TCBs
once, as networking loads at boot (`NET-TABLES-INIT`): a quarter of the free
extended memory at 238,520 bytes for each connection's TCB, TLS context, TLS
receive workspace and two sockets, and at most 256, which a machine of
384 MiB reaches by that arithmetic. A server that closes every connection
after one response, as the HTTP listener does, can therefore answer about as
many connections in any minute as the pool holds.
