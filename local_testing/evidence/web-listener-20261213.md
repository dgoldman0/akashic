<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# The site's web server (2026-12-13)

Release plan Part 6's slice P6.8 gives the machine a web listener that Desk
hosts and a Streams route that serves a bound place read-only, as design
decision C5 (a) has it: the site is static files in the place a Practice
binds with the role `site`, Streams writes it, File Explorer reads it, and
the route only reads.  Until now the cooperative HTTP substrate of `web/`
could run one request on a port someone else had opened, and nothing owned a
listener or served a place.

## What it does

`web/http-listener.f` is the general server a host pumps.  It accepts ports
through an acceptor its host gives it, runs a connection owner for each over
a router built from the routes its owners register, and takes a route's
context over once the route is added, freeing it after the last connection
that could reach it has ended.  Routes change the router only between
connections, so every connection keeps the router it started with.  How many
connections live at once follows memory, and the transport's backlog holds
the rest.  `net/transports/kdos-tcp-inbound.f` listens on a KDOS TCP port and
gives each accepted connection as an NIO port, holding the machine's network
token for one lower call at a time.  `tui/applets/desk/desk-web.f` composes
the two; Desk opens it as it starts when its system settings name a port,
lends it as `org.akashic.web.listener` only to the components a Practice's
lending rows name, steps it from its tick, takes a child's routes back before
it frees the child's places, and closes it at teardown.

`tui/applets/streams/site-route.f` serves the site.  As Streams opens it asks
Desk for the listener and finds the place the binding with the role `site`
names in its own place set; with both it adds one route that takes every
path and method.  `GET` and `HEAD` of a file answer its bytes and length with
the media type its name gives (`web/content-type.f`), a path ending in `/`
serves the folder's `index.html`, a folder named without its slash is
redirected to it, and every other method is answered 405 with
`Allow: GET, HEAD`.  Decoded paths with `.` or `..` segments, empty segments,
NUL or backslash are answered 404, and the place refuses any path or link
that leaves its folder.

The router gained prefix routes and routes of any method
(`HROUTER-ADD-PREFIX`, method `*`), with the order exact route of the method,
exact route of any method, longest prefix of the method, longest prefix of
any method.  The response writer gained `HRESP-OMIT-BODY` for `HEAD`.  The
connection owner answers 400, not 500, for a request path no route may name,
and offers `HCONN-AUTHORITY?`, which the listener uses to refuse a malformed
authority when it opens.

Two latent defects surfaced and are fixed.  The request parser dropped its
request descriptor after a valid percent-encoded triplet in a target, so any
target with an escape such as `%C3%A9` underflowed the stack; no check had
sent one.  The response writer's flags mask did not cover the new flag; that
one was the slice's own and never shipped.

## Choices

- The listener's port and authority are Desk's system settings, `[desk.web]
  listen-port` and `authority`, which a configuration sets through its
  `[desk.*]` tables.  No shipped configuration sets a port, so no listener
  runs by default.  The authority is required with a port, since the
  connection owner refuses every request whose `Host` names another, and
  the browser's `Host` carries the host port a forward chose.
- Desk owns the service and lends it only by a Practice's lending rows, so a
  Practice decides whether its site is served.
- The route finds the site by the binding role `site` in the bindings view,
  and reads it only through Streams' own place set, which holds it only when
  the Practice's grants give it to Streams.
- The route lives while Streams runs.  A Streams resident would keep the site
  served with the lens closed; that belongs to the Publishing Practice's
  manifest (P6.9).
- The listener owns each route's context, since Desk frees an applet's places
  only after the applet has shut down, and a connection can outlive the
  release of its route by a few steps.
- Desk steps the listener while its connections move, up to eight times a
  tick, as its request bus pumps up to eight requests.
- Desk's listener admits no request body, since no route on it takes one.
- The media types are a module of their own in `web/`.  `web/middleware.f`
  keeps its private extension table until it leaves with the rest of the
  earlier global server, as `docs/web/http-ownership.md` plans.

## Limits that remain

Every response closes its connection, so each request takes a connection of
its own.  KDOS keeps a connection the machine closed first in TIME-WAIT for
`TCP-2MSL`, 60 s, and sizes its pool of TCBs once at boot
(`NET-TABLES-INIT`): a quarter of the free extended memory at 238,520 bytes
a connection, at most 256, which a machine of 384 MiB reaches by that
arithmetic.  The listener can therefore answer about 256 requests a minute,
about four a second, on a shipped machine.  One person reading the site
stays far below that; a crawler or many visitors would reach it.
Persistent connections in the connection owner, letting the client close
first, or a TCB pool that grows with need would lift it.  The figure of 16 that P6.8's commit message
gives is the value `/TCP-MAX-CONN` holds before `NET-TABLES-INIT` sizes the
pool.  Nothing in the Desk-level open path, with a
port set and a lending row naming a component, is exercised by a check yet:
the TCP vertical runs Desk's web host module, not Desk.  P6.9's journey,
with Part 4's forwarded port, is where that path runs end to end.

## Checks

Slot 1 held another session's closing run, so the suites ran under plain
pytest in slot 2.

| Check | Result |
|---|---|
| `test_web_http_listener.py`: routes by method, path and prefix, 400 and 421 before routing, release and free exactly once, two connections side by side, `HEAD` | 7 passed |
| `test_streams_site_route.py`: the site route over a place on a RAM volume, with links out of the place and within it | 8 passed |
| The same suite with the route's dot-segment check removed | failed: `/docs/../about.html` answered 200; restored |
| `test_web_listener_tcp.py`: Desk's web host over KDOS TCP through the emulated NIC, three scripted peers (a 5,000-byte response in several sends, a 404, a reset mid-request) and a clean close | 1 passed, 137,320,646 guest steps in 5.2 s |
| `test_web_http_primitives.py`, the SR2 route, runtime and static suites, the TLS inbound vertical and failures, with the three new suites | 31 passed; the SR2 pressure gate failed on its pinned router geometry |
| `test_streams_sr2_http_pressure.py` after the gate's geometry moved from 208 to 216 bytes for the router and 55,752 to 55,760 for the composition | 1 passed in 38.7 s |
| `test_desk_system_settings.py` with the web listener's settings, `test_streams_home_folder.py`, `test_desk_host_characterization.py` | 27 passed in 63.0 s |
| The checker ratchet, the refactor inventory, the functional ledger and the source rules | passed |
| The three new suites and the TLS inbound vertical after the typed-slot declarations | 17 passed in 13.5 s |

The router's entries grow from 80 to 88 bytes for their flags, which moves
the SR2 pressure gate's pinned geometry and `docs/tui/applets/streams/
sr2-runtime-shape.md`.  The refactor inventory gains the five modules and
fifteen requires (804 modules and 3,018 edges on main b731ac597, where the
slice landed), and Desk's service namespace
and the functional ledger gain `org.akashic.web.listener`.  The checker
counts 193 definitions more, every one inferred, after the listener's
acceptor and free slots and the TCP transport's operation input were
declared with their effects; the parser's fix takes one word off its count
of loops that change the stack depth.

## Closing checks

P6.6 and P6.8 share one closing run, through the test selection tool in
slot 1 with three units at once within 3.5 GiB, the recorded set with the
four test files the slices add.  It ran on bebe72902, the slices rebased
onto main b731ac597 with the TCB figure corrected.

| Check | Run | Result |
|---|---|---|
| The closing run on bebe72902 | 20261213-232720.546-d623 | 374 units ran, 13,741 s of work in 5,610 s: 372 passed, `test_live_net` skipped all its tests as it does with no network, and `test_desk_service_table_contracts.py` failed, alone as beside others; 692 unchanged units skipped |
| The same after 66d6d4eb5, which enters the web listener's service only while it listens | 20261214-010710.184-3d1f | 84 units ran, 2,700 s of work in 1,637 s: 83 passed, among them the service table contract, and `test_live_net` skipped all its tests; 982 unchanged units skipped |
| The dry run after it | (dry run) | would run 42 units, the 41 that always run and `test_live_net` |

The failure was the service table contract's pin of the services Desk
enters in production, 13, which P6.8's unconditional entry of
`org.akashic.web.listener` made 14.  The listener is optional, so Desk now
enters its service only while the listener listens, as residents' exports
are there only while the residents run; a component that asks finds nothing
either way when no port is set.

The journeys ran in slot 2 in the shipping form, through the RSS sampler
beside the journey's own aggregate figure, first on bebe72902 and again on
66d6d4eb5 after the fix:

| Journey | Commit | Result, wall time, peak aggregate RSS |
|---|---|---|
| Everyday through the command (`--through-command`, `--workspace`, `--journey-build`) | bebe72902 | PASS, 168.2 s, 919,031,808 bytes |
| The physical Desktop journey (`--system-volume --token-modules --user-volume`) | bebe72902 | PASS, 133.1 s, 986,345,472 bytes |
| Everyday through the command | 66d6d4eb5 | PASS, 163.5 s, 901,529,600 bytes |
| The physical Desktop journey | 66d6d4eb5 | PASS, 133.1 s, 956,633,088 bytes |

Every journey's user volume passes e2fsck once its journal is replayed.  No
shipped configuration sets the listener's port, so the journeys show that
Desk, Streams and Everyday run as before with the listener off; the open
path waits for P6.9's journey and Part 4's forwarded port, as above.
