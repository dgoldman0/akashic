<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# KDOS TLS lease

`akashic/net/transports/kdos-tls-lease.f` lends HTTPS ports to the HTTP
resource exchange ([`http-resource.md`](http-resource.md)) one hop at a time,
over one KDOS TLS adapter ([`kdos-tls.md`](kdos-tls.md)). The HTTP resource
leases a connected port for each hop through its owner's bind and release
callbacks; a lease is those two callbacks over one adapter. Streams' online
composition gives each open instance a lease, and its feed sources' fetches
borrow the lease's port in turn.

```forth
KTLEASE-SIZE  ( -- bytes )

KTLEASE-INIT     ( lease -- status )
KTLEASE-BIND     ( target lease -- port status )
KTLEASE-RELEASE  ( port lease -- status )
KTLEASE-FREE     ( lease -- status )
```

`KTLEASE-INIT` sets up a lease in `KTLEASE-SIZE` bytes of the caller's, with
an adapter of its own from the heap. `KTLEASE-BIND` is the HTTP resource's
bind callback: it configures the adapter for the hop's host and port and
lends the adapter's port, which the resource then opens, uses and closes.
`KTLEASE-RELEASE` is the release callback: the lease takes its port back
once the resource has closed it. `KTLEASE-FREE` gives the adapter back; it
answers `KTLEASE-S-BUSY` while a hop holds the port.

One lease serves one hop at a time, so the resources that share it fetch in
turn, as an owner that runs one external I/O operation at a time does; a
second bind while a hop holds the port answers `KTLEASE-S-BUSY`. The adapter
keeps KDOS TLS's default address policy, which admits public IPv4
destinations, and the trust its certificate checks use is the machine's. A
composition that allows fewer destinations gives the HTTP resource its own
bind callback, which checks the target and then calls `KTLEASE-BIND`.

A release that finds the port or the adapter not cleanly closed records the
failure and answers `KTLEASE-S-TRANSPORT`, and the lease binds nothing more:
its owner frees it and makes another. Calls are serialized on core 0, the
network owner.

| Status | Meaning |
| --- | --- |
| `KTLEASE-S-OK` | Done. |
| `KTLEASE-S-INVALID` | Not a lease, not a valid target, or a port the lease did not lend. |
| `KTLEASE-S-BUSY` | A hop holds the port. |
| `KTLEASE-S-TRANSPORT` | The adapter could not be configured, or a release found it not cleanly closed. |
| `KTLEASE-S-NOMEM` | No memory for the adapter. |
