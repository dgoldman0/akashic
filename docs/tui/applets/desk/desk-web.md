<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# The machine's web listener

`akashic/tui/applets/desk/desk-web.f` is the web host Desk keeps in its
state: one HTTP listener (`web/http-listener.f`) over a KDOS TCP port
(`net/transports/kdos-tcp-inbound.f`). Desk opens it when its system
settings name a port, and only then enters the service
`org.akashic.web.listener`, which it lends only to the components a
Practice's lending rows name; it pumps the listener from its tick, takes an
instance's routes back when the instance goes, and closes it at teardown
([desk.md](desk.md)). A component serves on it by adding routes as its
instance, as Streams serves the site ([site route](../streams/site-route.md)).

```forth
REQUIRE tui/applets/desk/desk-web.f

host DWEB-INIT                                    ( -- )
port authority-a authority-u host DWEB-OPEN      ( -- status )
host DWEB-LISTENER                                ( -- listener | 0 )
host DWEB-STEP                                    ( -- worked? )
id gen host DWEB-RELEASE-OWNER                    ( -- )
host DWEB-CLOSE                                   ( -- )
```

## Settings

Desk's system settings (`tui/applets/desk/system.toml` on the settings disk,
read by `tui/desk-system-settings.f`) hold the listener's two values:

```toml
[desk.web]
listen-port = 0
authority = ""
```

`listen-port` is the TCP port, from 1 to 65535, or 0 for no listener.
`authority` is the host and port a request's `Host` header must name, as
the browser reaches the listener; a request naming any other is answered
421, except that an authority naming the IPv4 loopback, `127.0.0.1` or
`localhost`, answers to both names with its port. A configuration sets
neither itself: its `[[network.forward]]` table names the port, and each run
of the fantasy-engine command takes a port of the host's `127.0.0.1`,
forwards it to the listener's, and writes both values, the authority
`127.0.0.1:PORT`, before the machine starts
([image configuration](../../../image/configuration.md)). Desk's composition
reads them with `DSET-WEB-PORT` and `DSET-WEB-AUTHORITY` and gives them to
Desk with `DESK-WEB-SETTINGS!` before Desk starts.

While the settings open the listener, a port with an authority, Desk's
first frame warns that it is reachable from outside the machine at that
authority, as it warns of local access, at every start
(`DSET-START-WARNING`, `tui/desk-system-settings.f`). One notice holds both
warnings when both apply, the listener's first, since Desk shows one notice
at a time.

`DWEB-OPEN` answers `DWEB-S-OFF` for port 0, `DWEB-S-INVALID` for a port with
no authority or a malformed one, `DWEB-S-NETWORK` when the port cannot be
listened on, and `DWEB-S-NOMEM` when the listener cannot be made; Desk shows
`DWEB-WARNING`'s text for the last three and runs without a listener.

## Connections

Each connection's request head may take as many bytes as the request
parser's request-line limit (`WREQ-DEFAULT-REQUEST-LINE-LIMIT`, 8,192), and
so may its response header block. A connection receives into 2,048 bytes and
sends at most 4,096 bytes a step. Requests carry no body, since no route on
the listener takes one: one with a body is answered 413 before routing.

Under the user-mode network nothing outside the machine reaches the port
except through the host's forward, which listens on `127.0.0.1` alone; any
program on the host, another account's included, can reach the listener
there. On a bridged network the host's network reaches it.
