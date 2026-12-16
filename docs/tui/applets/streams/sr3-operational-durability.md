<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Streams SR3 operational durability

**Status:** all three landings are implemented and qualified; SR3 is complete
for its deterministic offline operational-durability boundary

**Scope:** one bounded durable egress outbox over the neutral persistence
substrate, with exact payload snapshots, restart and delivery truth, receipts,
and finite retention, and beside it the subscription checkpoints of ingress
connectors

**Qualified predecessor:**
[`sr2-runtime-shape.md`](sr2-runtime-shape.md)

**Normative product contract:**
[`information-integration.md`](information-integration.md)

**Controlling sequence:**
[Streams architectural reset handoff](../../../../../prototype_archive/STREAMS_ARCHITECTURAL_RESET_HANDOFF.md)

## Milestone boundary

SR2 already qualifies the caller-owned active-cell pool, segmented payload
carriers, exact attempt/effect distinctions, and cooperative HTTP
request-to-response journey. It deliberately adds no durable queue, retry
record, VFS path, or restart behavior. Those completed SR2 properties are
inputs to this milestone, not evidence that SR3 is complete.

SR3 adds only the operational persistence needed to continue, deliver,
reconcile, and inspect bounded flows. The first durable slice is one egress
outbox. It is not a document repository, an observation corpus, an archive,
or a general workflow database. An ingress queue may later use the same
contract, but it is not required to prove this first slice and must not be
simulated by changing the meaning of the egress records.

Ingress connectors keep continuation facts in the same store. Each has one
subscription checkpoint, which remembers what its source last listed so that
the next refresh can tell new items from changed, unchanged and returning
ones. A checkpoint holds the items' identities and fingerprints, not their
content: it is neither an ingress queue nor an observation corpus.

The durable spool and the active-cell pool are separate authorities:

- an SR2 cell owns one currently executing transfer and its caller-supplied
  live workspaces;
- the SR3 outbox owns accepted semantic work across process lifetime; and
- dispatch temporarily acquires exact durable work into a fitting active cell
  without persisting the cell, carrier, operation workspace, callback, or any
  other runtime address.

Increasing either capacity does not increase the other. A full active pool
pauses or refuses dispatch while accepted outbox work remains durable. A full
outbox refuses new durable acceptance even when an active cell is free.

## Neutral substrate and Streams ownership

The outbox is a Streams consumer of the existing neutral
[`persistence/`](../../../../akashic/persistence/) substrate:

- `PSTORE` supplies checked page/segment storage, one transactional proposal,
  and A/B checked-root publication;
- the copy-on-write B+tree supplies bounded ordered indexes;
- `PBLOB` stores an exact payload as immutable checked chunks and a manifest;
- reclaim tracks pages retired by committed index/root replacement; and
- bounded two-bank compaction is the physical path for removing unreachable
  records and payload chunks from finite storage.

These layers do not acquire Streams vocabulary or policy. Streams supplies
its own paths, current application-root encoding, semantic record encoders,
index keys, capacity counters, retention rules, recovery decisions, and
dispatch policy. Reusing this substrate does not revive or rename the rejected
four-tree source/observation repository.

Logical deletion alone is not a claim that disk space was recovered. Removing
an outbox item makes its semantic records and blob unreachable in a committed
Streams root and retires replaced B+tree pages through reclaim. Segment
records and blob chunks become physically reusable only after a bounded
compaction publishes a new bank containing the live set and safely retires
the old bank. Operational status distinguishes the exact count of terminal
cleanups whose append-only records have not yet been compacted from completed
physical reclamation; it does not misreport those items as reclaimed bytes or
pages.

## Pointer-free semantic state

All durable records are encoded from values. They may contain stable local
identities, revisions, bounded strings or byte fields, digests, lengths,
ordinals, timestamps, state/reason codes, and neutral persistent references.
They never contain Forth addresses, runtime descriptor images, active-cell
leases or generations, carrier segment tables, callback execution tokens,
VFS descriptor addresses, or borrowed spans.

The current durable model has the following semantic families:

| Record | Required meaning |
| --- | --- |
| Connector configuration | Stable connector identity, positive configuration revision, direction, protocol/profile and one pinned endpoint identity/seal, the user's optional byte and queue limits, retry and timeout policy, declared idempotency contract, lifecycle policy, and an opaque credential reference rather than secret bytes; no allowlist mode is admitted without a durable allowlist authority |
| Flow configuration | Stable flow identity and positive revision, exact connector identities/revisions, one bounded route/transform description, enable state, and admitted operational policy |
| Checkpoint | One ingress connector's identity and the revision it refreshed under; the content refresh number and the identity of the previous content's checkpoint; when the last refresh and the last content refresh committed, and whether the last refresh brought content or the source's "not modified"; and three checked `PBLOB`s with their lengths and digests: the protocol's resume cursor (for a feed, its validators and the effective URI they came from), the newest item's title, and the latest items, each item's identity digest, fingerprint and first-listed time, in increasing identity order |
| Departed item | The connector and item identity digests as its key; the item's fingerprint and when content refreshes first and last listed it |
| Outbox attempt | Stable attempt, event, connector, flow, correlation, and idempotency identities; admitted connector/flow revisions, endpoint seal, protocol/profile/media, and receipt policy/limit; payload length, SHA3-256 digest, and `PBLOB`; distinct accepted and current-ready ordering; dispatch/retry counts; current transfer/effect truth; and an optional receipt identity plus checked record reference |
| Receipt | Stable receipt and attempt identities; request seal and payload length/digest; connector/flow identities and revisions; protocol/profile; acknowledgement/delivery identities and times; bounded protocol result; and optional remote receipt/correlation bytes bound by their exact lengths, a digest, and one checked `PBLOB` containing receipt bytes followed by correlation bytes |

An ingress connector feeds a subscription rather than the outbox: it
declares no queue limits, receipt policy or idempotency contract. A flow's
output connector is always an egress one, and no connector changes direction
across revisions.

An ingress connector may carry a description: one checked `PBLOB` in its
record's reserved bytes holding a label and a URL, sized to them, and a flag
that says the source refreshes when its owner opens. Its endpoint seal is
then the SHA3-256 of the URL, so a changed URL is a new revision.
`STREAMS-SPOOL-CONNECTOR-PUT` writes a description's blob and fills the
record's description fields before it installs the record;
`STREAMS-SPOOL-CONNECTOR@` reads a connector's record back,
`STREAMS-SPOOL-CONNECTOR-NEXT` lists the connectors in identity order,
`STREAMS-SPOOL-FLOW@` reads a flow's record back,
`STREAMS-SPOOL-ADMITTED@` reads the attempt an exact admission made under a
connector's idempotency key, for a producer whose next request for the same
work would differ from its first, and
`STREAMS-SPOOL-BLOB-READ` reads a range of any checked blob the store holds,
a description's or a checkpoint's. `STREAMS-SPOOL-CONNECTOR-REMOVE` removes
an ingress connector that no flow names, with its subscription head and its
departed rows, in transactions of a bounded number of rows each, and its head,
usage and configuration rows last. A cold audit checks each description's
blob as it checks a checkpoint's, and compaction carries it.

The cold audit's span is the caller's. An open whose span cannot hold the
audit of the store it finds is refused with `STREAMS-SPOOL-S-CAPACITY`, and
`STREAMS-SPOOL-AUDIT-NEED@` then gives the span it needs, so an owner can grow
its span with the store and open again.

Connector and flow records are operational configuration, not authored
documents. Checkpoints are continuation facts, not content history. Attempts
and receipts are bounded delivery evidence, not a searchable publication
archive. Fields not needed for configuration, continuation, delivery,
reconciliation, or bounded inspection do not belong in these formats.

## One current durable shape

The Streams application root and every semantic record identify one exact
current shape with a Streams-specific kind, exact encoded length, required
reserved-zero fields, and an integrity check or checked containing record as
appropriate. The root also names the exact index roots, current counters,
capacity policy, retention state, and store identity needed to validate the
complete authority.

The store has nine bound physical trees: the one egress-outbox index set,
which is connector configuration, flow configuration, checkpoints, attempt
directory, shared ready/active dispatch ordering, terminal retention
ordering, idempotency, and shared operational usage, and the departed items
of subscriptions. The usage tree has distinct key families. A
connector row carries its retained item count and retained payload bytes; a
flow row carries its active count. The application root separately carries
the global item/payload totals and retained receipt count/bytes. Usage-tree
cardinality is exactly connector-configuration cardinality plus
flow-configuration cardinality, including canonical zero-valued rows.
Root receipt bytes mean the exact logical remote-receipt plus
remote-correlation bytes retained through receipt `PBLOB`s; the fixed
512-byte semantic-record cost is bounded by the shape rather than charged to
that logical byte counter. A connector receipt policy of `NONE` admits the
semantic receipt record needed for local effect truth but requires those
remote-evidence lengths and bytes to remain zero. `BOUNDED` permits remote
evidence within the limit snapshotted into the attempt: the user's limit when
one is set, else what memory let the connector read. The root rejects a
receipt count above terminal count, nonzero receipt bytes with zero receipts,
or counts past a cap the user set.

Cold open accepts only the current shape and validates the complete reachable
root before exposing configuration, queue counts, payload bytes, or delivery
state. It recomputes connector and flow usage from the reachable attempts and
their states, and requires exact agreement with every persisted usage row and
the root totals. Every attempt that names a receipt must resolve its checked
record reference and match the receipt identity, attempt identity, request
seal, payload facts, configuration identities/revisions, and admitted
protocol/profile; receipt evidence length must also fit the admitted receipt
limit. A retained attempt or checkpoint, and a temporarily stale flow
reference, may name a positive revision less than or equal to the current
same-ID configuration: a lower revision is valid historical/stale truth that
hot authorization refuses, while a revision above the current configuration
is an impossible future reference and therefore corruption. Every
checkpoint must name an ingress connector and read its three blobs back to
their lengths and digests; every departed row must name a connector that has
a checkpoint, and the rows must number exactly the root's departed-item
count. Unknown kinds,
unknown shapes, malformed lengths, nonzero reserved
fields, invalid enum values, counter/index disagreement, bad blob
descriptors, corrupt checked records, and invalid references fail closed as
damaged or unknown-format state. They are never treated as an empty outbox and
never skipped as if the affected work did not exist.

This is self-identification for validation, not a compatibility ladder. Before
the first supported release, changing the shape atomically replaces this
prototype and its fixtures. No old-shape reader, schema selector, migration
service, dual write, fallback decoder, or legacy record remains. If real
user-created prototype data is later found, it is explicitly inventoried and
exported before replacement rather than silently imposing a permanent reader.

## Capacity and exact acceptance

The outbox holds what its volume has room for. Its store keeps accepted work
in its own page and segment files, so an item takes bytes for its payload
blob, records and index rows, and no file entries; an MP64FS volume's
128-entry table does not bound it. Room is measured as each admission starts,
from the volume's free bytes F and the store's committed active bytes A.
Compaction copies the live set, at most A, into free space before the old
bank's bytes go, so an admission may append X bytes only while the volume
keeps that copy's room afterwards: F - X >= A + X, that is X <= (F - A) / 2.
A payload larger than this room is refused before anything is written. The
admission then stages its blob, records, index pages and reclaim ledger, and
before committing compares its exact growth with the room its start
measured; past it, the proposal is aborted and the item refused, as
`FULL-BYTES` when the item would fit without its payload and as `FULL-ITEMS`
when even its records would not. F is taken at each admission rather than
once per open because other applications write the same volume. A volume
whose file system gives no free figure, such as the RAM volume of the focused
gates, leaves the bound to the store's own refusals.

The user may set lower ceilings: an item cap and a payload-byte cap on the
outbox, and an item cap and a byte cap on each connector's share, each 0 for
none. A set cap counts every accepted item until its committed logical
retirement, and the snapshotted payload length of each. Admission preflights
the caps with overflow-safe arithmetic before starting publication. The item
that reaches a cap exactly is accepted; the next item, or a one-byte payload
over the remaining byte allowance, is refused as capacity with no attempt
identity exposed, no accepted status, and no mutation of current authority.
Item and byte caps are tested independently as well as together, and the
room at its exact boundaries: an admission fits with room equal to the growth
a refusal named, and one byte less refuses it.

The capacity report names what a refusal needs. Beside the counts and the
user's caps it carries the volume's free bytes, the store's committed bytes,
the room one admission may take now, and, after a refusal for room, what
that admission needed: its growth or payload in bytes, or an item under the
user's item cap. A connector's request, response, payload and receipt
byte limits and a flow's payload and output limits are the user's as well, 0
for none; without one, a transfer that brings stored bytes into memory, as
dispatch does when it fills a cell, may take half the heap's free bytes at
that moment.

Hot admission reads and transactionally updates the persisted connector usage
row rather than rescanning retained attempts. Flow active usage is likewise
updated with the state transition that acquires or releases active work. The
full cold-open recomputation is the integrity proof for those hot-path
counters, not an alternate source of live authority.

One `PSTORE` transaction forms the acceptance boundary. It must:

1. write and transactionally validate the exact payload through `PBLOB`;
2. encode the stable attempt identity and semantic outbox record that names
   that blob, exact length, digest, destination, configuration revisions,
   correlation, and idempotency facts;
3. update the required ordered indexes, global capacity counters, and exact
   connector usage row; and
4. publish one new validated Streams application root.

The API reports **durably accepted** only after the complete proposal is known
to be the selected durable root. A prepublication failure leaves the previous
root authoritative. A maybe-effect publication result is not rewritten as
accepted or rejected from volatile state: the live owner reports uncertain
publication and cold recovery selects and validates the independently checked
root. Recovery then observes either the complete old state with no attempt or
the complete new state with payload and attempt together. It must never expose
an attempt without its exact snapshot, a snapshot without its attempt and
capacity charge, or a partially updated index.

Accepted means only that Streams has durably accepted the declared local work.
It never means that a remote effect began, succeeded, or was acknowledged.

## Dispatch, effect, and retry truth

Recovery and dispatch preserve at least these visible states:

| State | Durable truth |
| --- | --- |
| Accepted | The exact payload snapshot and attempt identity are committed locally; no remote success is implied |
| Active | Dispatch of that exact attempt began under the recorded connector/flow revisions |
| Acknowledged/delivered | The declared effect and its bounded receipt are committed |
| Failed before effect | The connector established that no external effect occurred |
| Failed after known effect | The connector established that the effect occurred even though later transport or cleanup failed |
| Cancelled | Cancellation truth is committed without erasing any stronger effect evidence |
| Stale | The recorded connector/flow revision no longer authorizes dispatch; the item is not silently retargeted |
| Indeterminate | A crash, cancellation, transport loss, or missing acknowledgement leaves external-effect truth uncertain |

Primary delivery/effect truth is monotonic. Later cleanup failure is recorded
separately and cannot downgrade known delivery to failure or uncertainty. A
lost acknowledgement or interrupted active dispatch is not rewritten as
“not sent.” Cold recovery turns any item whose pre-crash effect cannot be
proved into visible indeterminate work unless durable protocol evidence
already establishes a stronger terminal state.

Every retry names the original immutable payload length, digest, `PBLOB`
snapshot, attempt identity, destination, correlation, and idempotency facts.
It never follows a newer Library/Pad revision, a newer transient carrier, or
a changed connector revision. A stale configuration requires an explicit new
attempt under the new revision rather than retargeting the old one.

Accepted ordering is immutable admission history. Ready ordering is a distinct
monotonic sequence allocated on initial admission and again on every requeue;
a retry therefore joins the current tail and cannot regain its original queue
priority.

An indeterminate effect is not automatically retried by default. Automatic
retry is permitted only when the recorded connector configuration declares a
safe idempotency contract for that exact operation and the retry preserves the
same admitted idempotency identity. Under that declaration, remote
deduplication and the durable receipt/state transition must prevent a
committed effect from being duplicated. Without it, the item remains
operator-visible for reconciliation or an explicitly reviewed new action.

## Retention, cleanup, and finite storage

Finished attempts stay while the outbox has room for them. When an admission
is refused because the outbox has reached the user's item or byte cap or the
volume's room, or because the volume refused one of its writes as full,
whatever filled it, room is needed: the oldest finished attempt whose cleanup
is safe becomes due whatever its age, and a cleanup must take it, while
indeterminate, uncertain-effect and cleanup-failed attempts stay pinned for
operator attention. Pinned and unfinished work is never due, so when no
finished attempt is safe the admission keeps refusing with its need named.
Room stays needed until an admission fits or the spool reopens, as it does
after compaction has freed what the cleanups left behind, so a caller
retires the oldest eligible attempts, compacts where the volume was short,
and admits again. Without that need a finished attempt is due only by the
user's terminal age, when one is set. Indeterminate work is never silently
expired as successful, failed-before, or absent.

Cleanup is another committed state transition. It first removes the item and
its secondary index entries from the current application root, decrements the
exact item and payload-byte counters, and records any required cleanup truth.
Only then may the attempt record, receipt, and blob be unreachable. Reclaim
handles retired pages under its two-root fence; compaction later copies the
bounded live set and physically retires unreachable segment/blob storage.

Capacity reporting therefore exposes current retained item count, current
retained logical payload bytes, the user's caps and whether either is
reached, the volume's room and what a refused admission needed, the exact
cleanup-failed terminal count, and the exact uncompacted-cleanup count. Reclaim reports retired/reusable B+tree pages
separately. Storage damage, unknown format, uncertain publication, and cleanup
uncertainty remain distinct from ordinary full capacity.

## Subscription checkpoints

A refresh of an ingress connector publishes the subscription's next
checkpoint in one transaction. Its latest blob replaces the previous one,
the items it no longer lists become departed rows, and an item listed again
loses its row, so a row exists only for an item the source has dropped. The
writes therefore follow a feed's size and churn rather than its history: a
refresh that lists the same items rewrites only the head and its blobs.

A refresh may name more departures than one transaction's page budget takes.
The commit then writes them first, in transactions of their own. Until the
head commits, the previous latest blob still lists those items, and readers
resolve an identity against the latest blob before the rows, so a refresh
that stops partway leaves the subscription as it was. A returning item whose
row the budget leaves in place stays shadowed by the latest blob until a
later departure overwrites the row or cleanup removes it.

A source that answers "not modified" changes no items. The head records the
refresh's time and the validators the answer carried, and keeps its order,
title and latest items.

A refresh's blobs come under the admission's room rule: past the room, the
refresh is refused before it writes, with the bytes it needed recorded as
the outbox's need is. While room is needed, departed rows are due, the
longest unseen first, and `STREAMS-SPOOL-DEPARTED-CLEANUP` removes a batch of
them in one transaction; the latest refresh's items are never due.
Compaction copies each head with its three blobs, and every departed row,
into the new bank.

## Reviewable landing sequence

SR3 is divided into three informative landings. Each landing advanced the one
current implementation directly, and closeout removed displaced prerelease
paths rather than preserving parallel implementations.

### Landing 1 — Current outbox shape and atomic admission — qualified

Implement the Streams persistence adapter, current root and semantic codecs,
one egress-outbox index set, exact payload snapshot, global and per-connector
item/byte counters, and
single-transaction acceptance boundary. Qualify exact-full and each one-over
case, interrupted publication, cold open, current-shape validation, corrupt
records, unknown shape, and no partial payload/attempt visibility.

This landing may report only durable local acceptance. It does not claim
dispatch, remote delivery, automatic retry, receipts, or completed retention.

The current-shape codecs, the trees' authority, exact `PBLOB` snapshots,
single-transaction admission, capacity boundaries, interrupted publication,
and cold semantic/physical audits are implemented in the standalone
operational spool. The focused admission gate, with the volume's room at
its exact boundaries, passes 986 assertions in 1,418,797,366 guest steps and
99.86 seconds; the record gate passes in 95,513,476 guest steps.

### Landing 2 — Recovery and delivery evidence — qualified

Add durable active/terminal transitions, effect truth, exact-byte dispatch,
receipts, restart classification, stale-revision refusal, and the declared
safe-idempotency retry rule. Qualify crash points before effect, after effect
but before acknowledgement publication, and after receipt publication;
exact retry bytes; same-key idempotent retry; no automatic unsafe retry; and
operator-visible indeterminate work.

This landing proves the durable attempt lifecycle against deterministic mock
connectors. It does not by itself claim Desk hosting, live connectivity, or
physical retention completion.

The spool now selects the oldest ready attempt, revision-checks activation,
persists monotonic effect truth and deterministic receipts, streams the exact
payload and remote evidence, safely requeues only the same attempt under exact
idempotency, refuses stale configuration, and converts cold active work into
visible indeterminate truth. The final focused delivery/recovery/cleanup gate
passes 455 assertions in 1,151,374,954 guest steps and 87.74 seconds,
including transaction cleanup on flow saturation, cross-record evidence-time
refusal, convergence replay without reinvoking the receipt source, unsafe
retry refusal, terminal cleanup, and final cold receipt preservation.

### Landing 3 — SR2 composition and finite retirement — qualified

Compose one exact SR2 egress result into outbox acceptance without persisting
runtime descriptors. Dispatch accepted work through a fitting active cell,
preserve active-pool/outbox backpressure independence, and complete terminal
retention, logical cleanup, reclaim, and bounded compaction. Qualify cold
restart across the composed journey, outbox-full behavior while runtime cells
are free, runtime-full behavior while the outbox remains authoritative,
receipt inspection, and truthful physical retirement.

The caller-owned operational dispatcher now snapshots one exact SR2
output-ready result into durable acceptance, validates durable authority before
runtime acquisition, dispatches through a fitting active cell, and preserves
independent runtime-pool and outbox pressure. A caller whose output connector
returns a receipt names a receipt hook (`STREAMS-OPDISPATCH-RECEIPT!`), which
fills a delivered or acknowledged completion's remote receipt from the
connector's evidence before the terminal truth commits; a hook that cannot
leaves the attempt without one rather than hold its terminal truth back.
Streams' Bluesky destination ([post-destination.md](post-destination.md))
admits posts directly and carries them out through this dispatcher, with the
record's URI and CID as each delivered attempt's receipt. Terminal retirement selects the
oldest policy-eligible item, pins cleanup failures and uncertain effects,
enforces oldest-safe order while room is needed, and removes the
selected attempt with its terminal, idempotency, and usage rows in one
revision-checked publication. Item, payload, receipt, remote-evidence,
connector-usage, cleanup-failure, and uncompacted-cleanup counters remain exact
across cold open.

The finite caller-owned compactor consumes only the current operational shape.
It walks the four primary families, copies live payload and receipt blobs
incrementally, and derives all dispatch, terminal, idempotency, and usage
indexes into the inactive bank. In the composed qualification, bank 0 begins
with nonempty page and segment files while bank 1 is empty. The bounded build
takes more than one step and copies more than the surviving 4,097-byte payload;
finalize, publish, mirror, and cleanup advance the durable generation exactly
once, select bank 1, leave bank 1's page and segment files nonempty, and remove
all physical bytes from bank 0's page and segment files. A normal cold open
then adopts bank 1 and passes the physical audit with the cleaned attempt
absent, two terminal attempts and 4,104 payload bytes retained, one zero-byte
remote receipt, one cleanup-failed terminal, no active or ready work, and zero
uncompacted cleanups.

The composed gate passes its first boot in 786,667,208 guest steps and 42.97
seconds, then its fresh cold process in 923,140,025 guest steps and 50.94
seconds, where it also checks the room its MP64FS volume reports at the cold
reopen and after compaction, and reads a subscription's head and departed
row, and a described connector's label and URL, after the cold audit and
again after compaction. The subscription gate passes 261 assertions in
1,825,378,712 guest steps and 136.58 seconds. The
structural gate passes 24 checks. Every linked gate ran sequentially with one
guest core, 128 MiB of external memory, and its checked-in step ceiling:
5,000,000,000 for admission, delivery and subscriptions, 4,000,000,000 for
the composed gate.

## Sequential qualification plan

Qualification proceeds from cheap structural evidence to focused linked
emulator evidence. Test suites are never run in parallel.

All six stages below are qualified.

1. Host/static checks cover dependency closure, current-shape-only codecs,
   pointer-free records, exact constants, and no observation-repository
   imports.
2. The focused atomic-admission gate covers fresh provision, exact-full and
   one-over user caps, the volume's room at its exact boundaries, interrupted
   publication, corrupt/unknown state, and cold root selection.
3. The focused recovery/delivery gate covers every attempt/effect state,
   exact retry bytes, receipts, idempotency, cancellation, staleness, and
   visible indeterminate work, plus cleanup in oldest-safe order while room
   is needed, the terminal age otherwise, pinned uncertainty, exact
   counter/index deletion, and cold reduced-live-set reconciliation.
4. The focused subscription gate covers content refreshes with new,
   changed, departed and returning items, a "not modified" refresh, refusals
   of malformed tables, stale revisions and egress connectors, a departure
   larger than one transaction, room pressure with the longest unseen rows
   retired first, and a cold reopen that audits the result.
5. The composed SR2-to-outbox restart gate covers independent runtime
   and durable capacity pressure, the room an MP64FS volume reports across a
   cold reopen and after compaction, terminal cleanup, reclaim, and finite
   physical compaction, with a subscription's head and departed row read
   after the cold audit and again after compaction.
6. The architecture inventory and milestone closeout checks run after the
   focused gates pass.

Each linked gate uses one worker, checked-in step and memory ceilings, bounded
fixtures, and measured guest steps and workspace/storage cost. Heavy gates run
sequentially. Live network, Desk, and hardware witnesses are not substitutes
for deterministic fault and restart evidence and remain unearned unless
separately qualified.

## SR3 exit

SR3 meets its exit: cold restart either resumes accepted work or truthfully
terminalizes it; exact retry bytes and receipts survive restart; indeterminate
effects follow the connector's declared idempotency rule; and full, damaged,
unknown-format, uncertain-publication, cleanup, and finite physical-retirement
states are reported without silent loss. Queued payload remains an operational
Streams snapshot and is never presented as a Library document.

This completion does not make `streams.f` require the operational modules,
expose them as an applet capability, host them through Desk, or award live
HTTP/TLS, live-connectivity, hardware-parity, or SR6 production
workload/profile evidence.
