<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Cooperative HTTP listener

`akashic/web/http-listener.f` is the general HTTP server a host pumps. One
listener record accepts connections through an acceptor the host gives it,
runs each as an HTTP connection owner (`http-connection-owner.f`), and routes
every request through one router built from the routes its owners register.
Desk hosts one for the machine (`tui/applets/desk/desk-web.f`); a test hosts
one over memory ports. Request parsing, routing and responses stay with the
modules it composes, and it knows no route's meaning. The module keeps no
state of its own: everything lives in the listener record and the heap
blocks it owns.

```forth
REQUIRE web/http-listener.f
```

## Configuration

The host fills an `HLSN-CONFIG-SIZE` record and opens the listener with it:

```forth
config HLSN-CONFIG-INIT
...                                   \ fill the fields below
config listener HLSN-INIT             ( -- status )
```

| Field | Meaning |
| --- | --- |
| `HLSNC.CONTEXT` | The acceptor's context, passed to its three words |
| `HLSNC.ACCEPT-XT` | `( context -- port \| 0 )`: an open NIO port, or 0 when none waits |
| `HLSNC.RELEASE-XT` | `( port context -- )`: the port's connection has ended |
| `HLSNC.POLL-XT` | `( context -- )`: service the transport once, or 0 |
| `HLSNC.HEAD-U` | Bytes of a connection's request head arena; a larger head is answered 431 |
| `HLSNC.RX-U` | Bytes of its receive buffer |
| `HLSNC.REPLY-U` | Bytes of its response header arena |
| `HLSNC.SEND-U` | Bytes of its send scratch, the most one transport action sends |
| `HLSNC.BODY-LIMIT` | The largest request body admitted; 0 admits none |
| `HLSNC.AUTHORITY-A`, `-U` | The host and port a request's `Host` must name |

`HLSN-INIT` copies the record and the authority, which must be one
`HCONN-AUTHORITY?` takes: a host name or IPv4 address, or a bracketed IPv6
address, with an optional port. It answers `HLSN-S-INVALID` for a missing
word, a nonpositive buffer, a negative body limit or a malformed authority,
and `HLSN-S-NOMEM` when the copy cannot be made. A request naming any other
authority is answered 421 by its connection owner. An authority that names
the IPv4 loopback by either of its names, `127.0.0.1` or `localhost` (RFC
6761 section 6.3), also answers to the other with the same port, since a
browser on the same computer reaches the listener by either and a page
served from elsewhere cannot make either name its own.

## Routes and owners

An owner is named by two cells, an id and a generation; Desk uses an
instance's `CINST.ID` and `CINST.GENERATION`. It describes a route in an
`HLSN-ROUTE-SIZE` record and adds it:

```forth
route HLSN-ROUTE-INIT
...                                   \ fill the fields below
route listener HLSN-ROUTE-ADD         ( -- status )
id gen listener HLSN-RELEASE-OWNER    ( -- status )
```

| Field | Meaning |
| --- | --- |
| `HLSNR.METHOD-A`, `-U` | The method, or `*` for any method |
| `HLSNR.PATH-A`, `-U` | The absolute path, without a query |
| `HLSNR.FLAGS` | `HROUTE-F-PREFIX` for a route owning every path its path begins, which then ends in `/` |
| `HLSNR.CONTEXT` | The handler context the four callbacks receive |
| `HLSNR.OPERATION` | Bytes of operation storage each connection gives the route |
| `HLSNR.START-XT` ... `CLEANUP-XT` | The four route callbacks of `http-router-owner.f` |
| `HLSNR.FREE-XT` | `( context -- )`, which frees the context once no connection can reach it, or 0 |
| `HLSNR.OWNER-ID`, `-GEN` | The owner |

`HLSN-ROUTE-ADD` copies the record with its method and path, and from then the
listener owns the handler context. It refuses a route another holds with the
same method, path and kind (`HLSN-S-DUPLICATE`), and one whose method, path,
flags or callbacks the router would refuse (`HLSN-S-INVALID`).
`HLSN-RELEASE-OWNER` takes back every route of the owner; releasing an owner
that holds none changes nothing. With no route, every request is answered 404.

A request reaches an exact route of its method first, then an exact route of
any method, then the longest prefix route of its method, then the longest
prefix route of any method (`http-router-owner.f`). A path no route may name,
such as one with a needless or lower-case percent-encoding, is answered 400.

Routes change the router only between connections. When routes change, the
listener accepts nothing more until no connection is live, then frees the
released routes, giving each context to its free word, and builds the new
router in one heap block. Every connection therefore keeps the router it
started with, and a context is freed exactly once, after the last connection
that could reach it has ended. Releasing an owner that held routes cancels
the live connections, which the following steps end.

## Pumping

```forth
listener HLSN-STEP                    ( -- worked? )
listener HLSN-FINI                    ( -- )
```

`HLSN-STEP` polls the transport, rebuilds the router when it may, accepts at
most one connection, and steps every live connection once; each connection
step makes at most one transport action. It answers true when a connection
was accepted, ended or moved, so a host may pump again at once while work
continues. `HLSN-FINI` cancels every connection and steps until none is
live, then frees every route, the router and the authority; the acceptor's
own transport is the host's to close after it.

Each accepted port gets a connection record from the heap: the connection
owner, its request parser, response writer and match, the receive buffer,
the head and reply arenas, the send scratch, and operation storage as large
as the router's largest route operation. How many connections live at once
follows memory: while a record cannot be had the listener accepts nothing,
counts the refusal (`HLSN-REFUSED@`), and the transport's backlog holds the
connections waiting. `HLSN-LIVE@`, `HLSN-ACCEPTED@` and `HLSN-ROUTES@` report
the live connections, the connections accepted and the routes held.
`HLSN-AUTHORITY$ ( listener -- a u )` returns the listener's copied authority
while it is open, or `0 0` when closed or `0`.

Every response closes its connection (`Connection: close`), so each request
takes a connection of its own.
