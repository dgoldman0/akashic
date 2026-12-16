<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Streams SR2 bounded runtime shape

**Status:** complete; runtime shape, cooperative HTTP, and connection
isolation/pressure are deterministically qualified

**Qualified:** 2026-07-25

**Implementation:**
[`runtime-profile.f`](../../../../akashic/tui/applets/streams/runtime-profile.f),
[`payload-carrier.f`](../../../../akashic/tui/applets/streams/payload-carrier.f),
[`flow-core.f`](../../../../akashic/tui/applets/streams/flow-core.f), and
[`execution-pool.f`](../../../../akashic/tui/applets/streams/execution-pool.f),
with cells made from the heap by
[`heap-cell.f`](../../../../akashic/tui/applets/streams/heap-cell.f)

**HTTP composition:**
[`http-route.f`](../../../../akashic/tui/applets/streams/http-route.f) and
[`http-ownership.md`](../../../web/http-ownership.md)

**Normative product contract:**
[`information-integration.md`](information-integration.md)

## Landed runtime

The first SR2 landing replaced the unreleased SR1 single-inline-buffer layout
with a caller-owned, bounded execution runtime. A flow remains one active
transfer cell so its state and attempt truth stay simple, and an execution
pool makes cells as transfers need them. Its caller supplies the pool
descriptor and four callbacks that share one context: MAKE builds a sealed,
idle cell for a request, DISPOSE wipes and frees one, and ALLOC and FREE hold
the pool's table of live cells, which starts with four entries when the
first cell goes live and doubles whenever it is full.

`STREAMS-EXECUTION-POOL-ACQUIRE` names the flow or route asking, with the
in-flight limit it declares (zero for none) and the bytes its transfer needs
each way. An asker that already holds that many live cells is refused `FULL`,
and no other count refuses. MAKE answers `NOMEM` when memory refuses, and a
MAKE that throws counts the same; it answers `CAPACITY` when the request asks
more than its caller allows. The pool takes a made cell only when it is idle,
its carriers' budgets hold the bytes asked for, and it shares no mutable byte
with the pool or with another live cell, and it gives the cell a pool-wide,
strictly increasing lease. `STREAMS-EXECUTION-POOL-RELEASE` takes back that
exact flow and lease once the flow is idle again and hands the cell to
DISPOSE; a DISPOSE that fails answers `CLEANUP`, and the cell has left the
pool either way. `STREAMS-EXECUTION-POOL-FINISH` gives the table back once no
cell is live.

Payload bytes, segment tables, and connector-operation bytes are external to
the 1,896-byte flow descriptor. A payload carrier presents ordered,
caller-supplied segments as one logical byte string. Append fills segments in
order; seal records the exact logical length and SHA3-256 digest; copy and
digest calls revalidate integrity; close wipes when requested and performs an
owned release exactly once. Failed appends and failed carrier-to-carrier copies
restore the prior packed length and clear call scratch.

A carrier can also grow to what it carries. `STREAMS-PAYLOAD-GROWTH!` gives a
READY carrier a grow callback, `GROW ( bytes context -- address status )`, a
byte budget, and the number of entries its caller's segment table holds. An
append that needs more room than the segments hold asks the callback for one
more segment, twice the size of the last one or the bytes still needed if
more, never past the budget in all, and records it in the table's next entry,
so the carrier's memory stays the caller's. Past the budget, or with the table
full, the append answers `STREAMS-PAYLOAD-S-CAPACITY`; a callback that refuses
or throws answers `STREAMS-PAYLOAD-S-NOMEM`, and memory the callback gives that
meets the descriptor, the table, a segment or the appended bytes answers
`STREAMS-PAYLOAD-S-INVALID`. Each leaves the carrier as it was. An append
from another carrier first checks that the source fits the destination's
budget, then grows the destination segment by segment as it copies; a refused
growth rolls the whole append back. A flow reports a carrier's refusal of
memory as `STREAMS-FLOW-S-NOMEM`. The caller's release frees what the
callback gave. Thirty-two table entries of doubling segments from 4 KiB cover
more bytes than the machine has memory.

HTTP and other incremental producers reserve ingress with
`STREAMS-FLOW-INGRESS-BEGIN`, append exact slices with
`STREAMS-FLOW-INGRESS-APPEND`, and publish acceptance only through
`STREAMS-FLOW-INGRESS-COMMIT`. `STREAMS-FLOW-INGRESS-ABORT` cancels an
unpublished reservation and leaves its advanced generation stale. The
complete-event `STREAMS-FLOW-ADMIT` surface uses those same internal
reserve/copy/commit operations; it is not a second body representation or
alternate admission path.

A cell takes the shape its caller gives it. `STREAMS-FLOW-WORKSPACE!` binds a
flow to two distinct bound carriers and an operation span of at least one
byte, and each connector's declared operation size must fit that span. The
runtime names one size, `STREAMS-RUNTIME-SEGMENT-BYTES`: the 4,096 bytes a
growing carrier starts from, a tuning value that bounds nothing. It names no
payload or operation ceiling. A carrier's budget, which
`STREAMS-PAYLOAD-BUDGET@` reports, is what a growing carrier may reach, else
what its segments hold. The pool checks a made cell's carriers against it,
and a flow checks a reservation's declared length against it, so a carrier
takes its segments as the bytes arrive rather than being sized for them in
advance.

`heap-cell.f` makes cells that way from a caller-owned template, which gives
every cell made from it the same connectors, transform, timeout, revision,
output media and flow identity, and may set the most each way that one
transfer can ask for. One heap block holds the flow, both carrier descriptors
with their 32-entry segment tables, a 4,096-byte first segment each way, and
an operation span as large as the larger of the two connectors' declared
operation sizes. Each carrier grows through `ALLOCATE` to the bytes asked for
that way; disposal wipes and frees what grew, then the block. The contracts
also hand out cells of two fixed shapes of their own: a compact cell with one
4,096-byte segment each way and a 256-byte operation span, and a standard cell
with four such segments each way and 512 bytes.

A flow's timeout is any positive number of milliseconds. Each ingress or
egress reservation sets its deadline to the clock reading plus the timeout,
and a reservation whose deadline would pass the largest signed cell is
refused as `CAPACITY` before it changes the flow, so a deadline never wraps.

## Ownership and isolation

Each carrier seals its segment-table address and every segment data/capacity
pair separately from mutable used lengths. A monotonic carrier binding epoch
changes whenever that geometry is initialized again. A flow snapshots both
carrier epochs along with its workspace addresses, and the pool records what
each live cell was made as. Direct table mutation, later flow reset, or
carrier retarget therefore invalidates the binding instead of silently
changing a live cell. The pool takes a made cell only apart from its own
descriptor and table and from every live cell's flow, carrier descriptors,
segment tables, payload byte regions, operation workspace and connector
storage. Two cells may deliberately share the same connector descriptor, but
partially overlapping connector descriptors are invalid. A cell that MAKE
hands back while it is live already is refused and left alone; any other
refused cell goes back to DISPOSE.

One connector serializes its `START`, `POLL`, `CANCEL`, and `CLEANUP`
callbacks through connector-owned busy state. Re-entry through another cell
using that connector returns `BUSY`; it cannot corrupt the first callback's
operation workspace or transfer truth. Different cells still progress
independently, and only the exact flow and lease give a cell back.

Ingress and egress attempts continue to preserve the SR1 distinctions among
failed-before, failed-after-known-effect, cancelled, stale, timed out, and
indeterminate work. Payload integrity failure cannot overwrite primary effect
truth; a failure discovered during close remains separately visible as a
cleanup error. Healthy carrier-backed events and sealed payloads remain
readable and immutable after terminal publication. Exact retirement resets
and wipes both carriers, expires those events, clears operation storage, and
only then lets the pool give the cell back.

## Measured live memory

The runtime reports workspace cost through
`STREAMS-EXECUTION-FLOW-RUNTIME-BYTES` and
`STREAMS-EXECUTION-POOL-RUNTIME-BYTES@`. A cell counts its flow, its two
carrier descriptors, segment tables, payload byte regions, and operation
workspace as it stands when asked, so a carrier that has grown counts its new
segments. The pool counts its descriptor, its table, and every live cell;
shared connector descriptors are not charged repeatedly. The figures below
measure the contracts' fixed shapes.

| Qualified shape | Live bytes |
| --- | ---: |
| One compact cell | 10,952 |
| One standard cell | 35,928 |
| Pool at the pressure gate's peak: descriptor, four-entry table, one compact and one standard cell | 47,360 |
| One connection-private HTTP bundle | 2,592 |
| Three connection-private bundles in the pressure gate | 7,776 |
| Pressure composition: pool at its peak, three bundles, shared router/config/connectors | 55,760 |

The 1,896-byte flow descriptor contains event and attempt metadata but no
inline body buffer and no inline connector-operation buffer. Capacity changes
therefore change caller-supplied workspaces, not every flow descriptor.
Connection-private measurement includes the owner, request and response
descriptors, route match, I/O port, route operation, authority, and their
header/RX/send arenas. The pressure total counts the shared router, route
config, and two connector descriptors once. Mock wire-input, capture, and
fixture-control buffers are test transport data rather than live server
storage and are excluded.

## Cooperative HTTP journey

The second SR2 landing adds strict incremental request framing, copied
caller-owned routing, bounded pull-source responses, and one cooperative
connection owner under general `web/` ownership. Streams contributes only the
admitted route, pool, event metadata, transform, attempt truth, and
per-connection route operation. Listener acceptance, TLS, keep-alive, Desk
hosting, and durable work remain outside this slice.

`POST /hooks/demo` now crosses one already-open mock port as fragmented HTTP,
asks the pool for a cell made for the route, incrementally commits the exact
JSON body, runs one
explicit transform and output attempt, and returns the exact transformed JSON
through partial response sends. The route retains the terminal egress only
while the response pull source can reach it, pinning the carrier generation
separately from the flow generation used for cancellation and retirement.
Connection cleanup then retires and wipes the exact flow generation, releases
the lease, wipes route-operation storage, and closes the port.

The route and connection owner admit only complete non-overlapping caller
geometry. Body limits, header arenas, receive/send scratch, route capacity,
operation arenas, and cell geometry are supplied by the composition;
there is no process-global request, route, response, connection, admission, or
4 KiB body ceiling. A route may declare how many connections hold a cell at
once, or none, so that memory decides. Its pool's in-flight refusal and a
refusal of memory are HTTP 503, and a body larger than the composition's MAKE
allows is 413.

## Connection isolation and pressure

The closing SR2 landing schedules three independent connection owners over one
sealed router and one pool, behind a route that declares two connections in
flight. The contract's MAKE gives a small request the compact cell, which
reaches a deliberately stalled response send, and an interleaved 4,097-byte
request the standard cell, which crosses the 4,096-byte segment boundary and
reaches its independent response. While both cells are live, a third request
is refused as HTTP `503` by the route's in-flight limit, before MAKE is asked
and without touching either active flow. The refusal completes while both
leases remain held.

Cancelling the stalled peer retires only its exact flow generation and cancels
only its port while the successful peer remains live and unchanged; that peer
then completes independently. The gate exits with zero active leases, both
cells idle and given back, empty and wiped carriers and connector-operation
workspaces, wiped
route operations, closed successful ports, an exactly cancelled slow port,
preserved connector descriptors, and no event, attempt, payload, response, or
callback-state crossover.

The closing linked gate records 517 guest assertions. The stalled compact
owner takes 60 cooperative owner steps, the 4,097-byte standard owner takes
148, and the refused owner takes 30; peak pool occupancy is two. The complete
one-core emulator run takes 277,065,228 guest steps in 35.7 seconds with
128 MiB of external memory. These are deterministic fixture and emulator
observations, not a supported production latency claim.

## Clean prerelease replacement

SR2 removes the old one-slot capacity constants, inline payload fields, inline
operation field, semantic-free descriptor padding, SR1 fixture, and SR1 static
suite in the same cutover. There is no alternate layout, adapter, migration,
deprecation path, old-layout reader, or ABI selector. Runtime descriptors use
only current-build structural checks to reject uninitialized or wrongly sized
caller memory. They are never persisted.

## Qualification

[`test_streams_sr2_runtime.py`](../../../../local_testing/test_streams_sr2_runtime.py)
builds the focused linked image and reaches `STREAMS SR2 RUNTIME PASS`. Its
deterministic fixture requalifies inherited connector, event, transform,
attempt, cancellation, timeout, stale-state, uncertain-effect, and cleanup
truth, then adds:

- exact compact and standard bounds, including a 16,384-byte ingress and its
  one-byte-over refusal;
- carrier growth from one 4,096-byte segment to 1 MiB in sixteen appends;
  refusal of the next byte, and of an append that a budget one byte short
  cannot hold whole; the budget the carrier reports with and without growth;
  a refusing grow callback; offered memory the carrier already holds; growth
  settings refused for a short table, a budget below the segments, a context
  without a callback, or a carrier past `READY`; and close releasing what
  grew;
- a timeout of the largest cell accepted, and a day-long timeout refused one
  millisecond past the last clock reading whose deadline fits and admitted at
  that reading;
- fragmented direct ingress whose attempt remains unpublished until commit,
  plus abort, stale-generation, capacity, and cancellation rollback;
- an 8,192-byte transform path producing an 8,195-byte egress;
- segmented append, whole-payload digest, integrity failure, wipe, failed-copy
  scratch cleanup, and cross-segment rollback;
- cells made on demand and disposed at release: a declared in-flight limit
  refused as `FULL` without a MAKE call, a table that doubles from four
  entries to eight, memory refused, a throwing MAKE, a size past the maker's
  most, a live cell handed back and left alone, a made cell sharing a live
  cell's carrier refused and disposed, a failing disposer, `FINISH`, live
  measured memory, stale-lease rejection, and an 8 KiB transfer through a
  cell whose carriers grow from 4 KiB;
- two interleaved flows and shared-connector callback re-entry; and
- post-terminal payload reads, stale-retirement preservation, and exact
  retirement wipe of both carriers and connector-operation storage.

[`test_web_http_primitives.py`](../../../../local_testing/test_web_http_primitives.py)
qualifies strict fragmented framing, hostile framing refusal, copied routing,
bounded response construction, source faults, partial sends, cancellation,
and completion precedence.
[`test_streams_sr2_http_route.py`](../../../../local_testing/test_streams_sr2_http_route.py)
qualifies the first complete request-to-response journey, including exact
metadata/body transformation, live terminal response-source reads, partial
transport acknowledgement, exact retirement, the cell's wipe before its
disposal, operation wipe, and port close; and one JSON body of exactly 1 MiB,
read 4 KiB at a time into a cell whose ingress carrier grows from 4 KiB to
hold it, checked at both ends without being copied, and answered with its
length.
[`test_streams_sr2_http_pressure.py`](../../../../local_testing/test_streams_sr2_http_pressure.py)
qualifies the closing interleaved pressure journey: a MAKE that gives compact
and standard cells, a 4,097-byte exact body, two active leases under the
route's in-flight limit of two, one-over `503`, a
stalled/cancelled peer, an independently successful response, and exhaustive
isolation and teardown checks.

[`test_streams_sr2_static.py`](../../../../local_testing/test_streams_sr2_static.py)
keeps both the four-module runtime and HTTP composition dependency closures
storage-free, rejects top-level mutable storage, requires the external
workspace and caller-owned HTTP lifecycle surfaces, proves the SR1 files were
replaced, and rejects prerelease compatibility, migration, deprecation, or ABI
layers.

SR2 earns the bounded runtime portion of `offline-contract`, HTTP
`protocol-framing`, deterministic cooperative transport, and the
request/response form of `bidirectional-flow`, including two-connection
pressure and cancellation. It does not earn applet or Desk composition,
listener/TLS hosting, live connectivity, or hardware parity. It adds no VFS
path, durable queue, spool, outbox, retry record, or other persistence; those
are SR3 work.
