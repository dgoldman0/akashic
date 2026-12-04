# Streams

**Status:** older applet behavior plus complete deterministic SR2 runtime and
offline SR3 operational durability; applet and live-system composition remain
unearned

**Forward product contract:**
[`information-integration.md`](information-integration.md)

**SR0 inventory and disposition:**
[`sr0-reconciliation.md`](sr0-reconciliation.md)

**SR1 core and qualification:**
[`sr1-storage-free-core.md`](sr1-storage-free-core.md)

**SR2 bounded runtime:**
[`sr2-runtime-shape.md`](sr2-runtime-shape.md)

**SR3 operational durability:**
[`sr3-operational-durability.md`](sr3-operational-durability.md)

**Architectural reset:**
[Streams architectural reset handoff](../../../../../prototype_archive/STREAMS_ARCHITECTURAL_RESET_HANDOFF.md)

This document describes what the current prototype actually does. It is not
the forward product definition. Streams is now defined as bidirectional
internet-data infrastructure: connectors, bounded events, flows, queues,
attempts, input, output, delivery, and reconciliation. Library remains the
owner of deliberately retained documents and corpus behavior.

The storage-free SR2 runtime is the qualified implementation of that
replacement direction. It provides caller-owned input, output, and
bidirectional connectors; exact bounded event envelopes; external segmented
payload carriers that grow within a budget; cells whose geometry the caller
supplies; a measured execution pool that makes its cells on demand; and
separate ingress/egress attempt truth. The pool holds as many cells as its
callers' in-flight limits and memory allow, refuses past a declared limit, and
admits larger bodies without putting a repeated payload buffer in every flow.
Deterministic mocks qualify exact input → transform → output, two interleaved
flows, shared-connector serialization, full/one-over refusal, cancellation,
timeout, stale state, failed-before, failed-after-known-effect,
indeterminate-effect, integrity, isolation, and exactly-once cleanup behavior.

The cooperative HTTP composition admits fragmented requests, leases runtime
cells made for the route, transforms exact events, and sends each terminal
egress through the caller-owned general web response layer before retirement
and teardown. Its closing gate interleaves compact and standard cells, carries
a 4,097-byte body without enlarging the compact cell, refuses a third request
past the route's in-flight limit of two, and cancels a stalled peer without
crossing into the successful request; the route gate also carries one 1 MiB
body into a cell that grows to hold it. The runtime and route remain
deliberately standalone from the current applet: `streams.f` does not require
them, Desk does not host them, and no applet capability exposes them. They have
no persistence, VFS, durable queue, AT Protocol, Library/Pad, UI, listener/TLS,
or live-network composition. The precise current boundary and evidence are
recorded in [`sr2-runtime-shape.md`](sr2-runtime-shape.md).

The current SR3 operational spool implements one bounded durable egress outbox
over the neutral persistence substrate. It atomically accepts exact payload
snapshots, revision-checks ready-to-active dispatch, commits terminal effect
truth and deterministic receipts, permits only declared exact-idempotent
same-attempt requeue, refuses stale configuration, and cold-recovers
interrupted active work as visible indeterminate truth. It retires one
policy-eligible terminal attempt in a revision-checked publication while
pinning uncertain or cleanup-failed work and reporting exact cleanup-failure
and uncompacted-cleanup counts. Its ceiling is the volume's room, measured at
each admission so that compaction can always copy the store, with the user's
item and byte caps below it; finished attempts stay until an admission needs
their room or the user's terminal age passes.

The caller-owned operational dispatcher now snapshots an exact SR2
output-ready result into that outbox and dispatches accepted work through a
fitting cell without persisting runtime addresses. The finite current-shape
compactor rebuilds the exact live set in the inactive bank, publishes and
mirrors it, removes all physical bytes from the old bank, and cold-reopens the
selected bank. The composed gate begins with nonempty bank 0 and empty bank 1;
after cleanup, bank 0's page and segment files each report zero bytes, bank
1's are nonempty, the durable generation has advanced once, and cold physical
audit retains exactly two terminal attempts, 4,104 payload bytes, one
zero-byte remote receipt, one cleanup-failed terminal, and zero uncompacted
cleanups.

The spool also keeps the subscription checkpoints of ingress connectors:
what each source last listed, so that a refresh can mark items new, changed
or seen. The feed connector ([`feed-connector.md`](feed-connector.md))
refreshes an RSS, Atom or JSON Feed source over the general HTTP resource
exchange into such a checkpoint; its qualification runs offline over a
scripted port.

This completes SR3's deterministic offline boundary. The structural gate
passes 24 checks; admission passes 986 assertions in 1,417,699,627 guest steps
and 102.12 seconds; delivery/recovery/cleanup passes 455 assertions in
1,150,260,673 guest steps and 89.76 seconds; subscriptions pass 181 assertions in
1,254,511,026 guest steps and 93.91 seconds; and the composed first and cold
boots pass in 777,475,503 guest steps and 43.18 seconds, then 901,974,484
guest steps and 50.94 seconds. These linked gates ran sequentially with one
guest core, 128 MiB of external memory, and their checked-in step ceilings. `streams.f` still does not require
the operational modules, no applet capability exposes them, Desk does not host
them, and live HTTP/TLS, live connectivity, hardware parity, and SR6 production
workload/profile qualification remain unearned.

The current prototype is still primarily a Bluesky-shaped reader plus a
configured-source acquisition path. Its first end-to-end configured-source
slice can manually refresh one exact enabled RSS, Atom, or JSON Feed source
revision through Desk external I/O, retain immutable observation versions in a
replacement store, suppress exact unchanged versions, and recover an
interrupted accepted attempt truthfully. The durable multi-kind source
registry, sanitized source resources, watched-page codecs, retained Bluesky
page, partial-thread navigation, local search, and crash-recoverable
unpublished draft remain alongside that path.

Ordinary `STREAMS-ENTRY` remains offline even when Desk exposes external I/O:
it installs no concrete configured-source provider factory, and source
recovery or Observe calls never start network work. `streams-online.f` is the
explicit composition edge. Its default configured factory admits every
enabled syndication source, because each feed's host proves itself with a
certificate chain to the machine's global root set; a deployment may inject a
factory with a narrower reviewed policy instead. Source creation, applet
launch, and refresh cannot add or widen trust. Credentials, scheduling,
notification providers, outputs, and publication are not implemented by the
current applet. Their correct forward ownership and sequencing are recorded in
[information-integration.md](information-integration.md).

The former L13 scalable configured-source authority, four-index topology,
retention policy, and cold one-way cutover are cancelled product work. Their
modules and tests were removed; git history keeps the design and its salvage
evidence.

Normal launches start with no feed and recover the draft stored by the
preceding launch. The host qualification harness alone injects a hand-authored
synthetic page under `/testing/streams/`; `timeline.json` is test input, not a
runtime fallback or library data source.

The five `streams.draft.*` capabilities and the draft file
`streams-draft.bin` remain behavior-compatible for recovery and possible explicit export if real user
content is identified. New code must not build output delivery, saved sets,
Library access, or generic text storage on that surface. Future output uses
connector/event/delivery contracts, not the draft. The exact Gate 0 revision-7
record is a deterministic compatibility fixture and possible export witness,
not proof that a migration is required. Library must not read the path or
codec.

Streams is a peer applet, not an inter-applet coordinator. Desk hosts target
discovery, capability dispatch, review composition, and applet lifecycle.
Practice retains durable contextual bindings and authority policy; Streams
still validates and owns each operation over its state. This shared boundary
does not make Streams a universal workflow engine.

## Current capability surface

Every capability has a distinct bounded input and output schema. Map schemas
are closed, every declared field is required, retained-feed lists are capped
at eight items, and configured-source lists are capped at sixteen identities.
Outputs are owned `CV` graphs rather than newline or field-delimited strings,
so external text cannot be interpreted as protocol structure.

| Capability | Input | Output | Effect |
| --- | --- | --- | --- |
| `streams.selection.current` | `null` | `null \| resource` | Observe |
| `streams.item.read` | item `resource` | item map | Observe |
| `streams.thread.read` | item `resource` | partial-context map with ordered resource list | Observe |
| `streams.feed.read` | `null` | feed-page map with ordered resource list | Observe |
| `streams.search.local` | string, at most 96 bytes | query map with ordered resource list | Observe |
| `streams.draft.create` | `{text}` | draft map | Mutate + Persist |
| `streams.draft.read` | draft `resource` | draft map | Observe |
| `streams.draft.replace` | `{resource, expected_revision, text}` | draft map | Mutate + Persist |
| `streams.draft.validate` | draft `resource` | validation map | Observe |
| `streams.draft.current` | `null` | `null \| resource` | Observe |
| `streams.feed.refresh` | actor string | `{actor, accepted, request_generation, state}` | External |
| `streams.source.query` | `null` | ordered source-resource list | Observe |
| `streams.source.read` | source `resource` | sanitized source map | Observe |
| `streams.source.set-enabled` | `{resource, enabled}` | sanitized source map | Mutate + Persist |
| `streams.source.refresh` | `{resource, expected_revision}` | `{resource, source_revision, accepted, request_generation, state}` | Persist + External |

Every row above describes current prototype or compatibility behavior, not the
forward Streams capability target. The draft rows remain unchanged until an
explicit compatibility retirement, with a separately gated and verified
Library migration only if actual user content is found.

An item map contains `resource`, `provider`, `provenance`, `cid`, `author`,
`text`, `created_at`, `indexed_at`, `counts`, `reply`, and `reason`. `author`
and `counts` are nested maps. `reply` is either `null` or a map containing the
exact retained `root` and `parent` resources. Feed, thread, and search results
contain bounded ordered lists of item resources. Callers dereference only the
items they need through `streams.item.read`, which provides one canonical item
shape and avoids duplicating complete item graphs in aggregate results.

`streams.feed.refresh` acknowledges only that Desk accepted and serialized the
start. Its `request_generation` is also exposed by `streams.feed.read`; callers
observe that feed resource for `refreshing`, retained success, or retained
error state. An accepted start is not a claim that cooperative transport open,
HTTP, graceful connection close, decode, or model commit has completed.
Refresh returns `CBUS-S-NOT-FOUND` unless both an explicitly composed provider
and Desk external-I/O service are present.

`streams.source.refresh` accepts only an exact positive RREF whose revision
also equals `expected_revision` and the current enabled syndication source.
Its acknowledgement means that the exact source attempt was durably recorded
before submission to Desk XIO; it does not claim remote success. The request
generation identifies the serialized local operation. Later
`streams.source.read` calls report `accepted`, `succeeded`, `failed`,
`cancelled`, or `indeterminate` from the retained attempt head.

`streams.selection.current` returns a null value when there is no valid
selection; absence is not an error. Item, feed, and thread maps report
`provenance: "public.api.bsky.app"`, `"injected"`, or `"none"` according to
the retained source. Feed state is one of `refreshing`, `public-retained`,
`injected-retained`, `retained`, `retained-after-refresh-error`,
`retained-after-decode-error`, or `unavailable`. Old items remain readable
while a refresh is active. Thread reads report `complete: false` because one
retained author-feed page is not a complete conversation fetch. Feed reads
also expose the retained cursor and last accepted request generation. Local
search reports the scope `retained`.

## Current configured sources

Normal lifecycle initialization binds `streams-sources.bin` in Streams' home
folder and recovers a pointer-free registry of at most sixteen sources. A source has a stable local
RID, a positive domain revision, kind and format, exact UTF-8 label, endpoint
and provider configuration, enabled state, manual or bounded interval policy,
and explicit redirect, response, page, observation, and retained-revision
limits. The first implemented kinds are syndication, watched page,
notification, and the existing public-Bluesky adapter shape. The manual
acquisition slice supports only enabled syndication sources and deliberately
requires its implemented one-page, sixteen-observation, four-version policy;
other valid registry policies remain configuration-only until their retention
semantics are implemented.

HTTPS source configuration is not TLS provisioning. The machine trusts the
global TLS root set (`docs/net/web-roots.md`), so a feed's host proves itself
with its own certificate chain, and the default configured factory's policy,
`STREAMS-SYNDICATION-OPEN?`, admits every enabled syndication source. HRES
still admits only absolute HTTPS targets and same-origin redirects, and the
KDOS TLS transport's address policy only public IPv4 destinations. A
composition may instead pass a narrower reviewed policy, which associates
the complete source snapshot with its canonical host and port, to
`STREAMS-CONFIGURED-SYNDICATION-NEW-AUTHORIZED`; authorization is rechecked
both during pure configuration and at the physical bind, and ordinary
Streams never receives the policy or the trust builder.

The owner API provides bounded count/read/create/replace/enable/remove methods.
Creation ignores caller-supplied identity and generates a nonzero 32-byte RID;
replacement, enable, and removal require the exact source revision. Mutations
copy live state to an instance-local candidate, apply one checked change,
persist expected generation `N` to `N+1`, and publish the candidate only after
the replacement store commits. Direct owner mutations advance the component
owner revision exactly once; a no-op enable does not.

Only a proven-absent source record authorizes a fresh generation-zero registry.
Valid state is loaded transactionally without advancing the component
revision. Corrupt or future-format data, I/O failure, and uncertain replacement
recovery preserve the evidence and block mutation instead of manufacturing an
empty registry. The physical path is one VFS singleton, so simultaneous live
Streams instances resolve competing writes as explicit optimistic conflicts;
they are not silently merged or reloaded.

`streams.source.query` returns only semantic RREFs. `streams.source.read`
returns the exact requested revision (or current revision when the RREF uses
revision zero) as a closed fourteen-field projection containing label, kind,
format, enabled state, refresh policy, and declared bounds. It deliberately
omits endpoint and provider-configuration bytes. Its acquisition state is
`never refreshed` when no attempt head exists and otherwise projects the
retained state of the latest exact-source attempt. `blocked` means the durable
observation record could not be admitted safely and no retained attempt or
observation is projected. `unavailable` means configured acquisition failed
before it could establish an owned observation checkpoint. Neither state is
reported as `never refreshed`.

`streams.source.set-enabled` takes an exact positive source revision and a
boolean. It persists and returns the same sanitized projection without
starting acquisition. A stale revision fails, and a request that already
matches the retained enabled state is rejected before request-bus commit so a
redundant Agent call cannot manufacture a component revision. This capability
is intentionally absent from Desk's ordinary Observe and assist facets; it is
available only to an explicitly constructed operator facet with a reviewed
grant for the exact target and operands. Source create, general replace, and
remove remain direct owner/UI operations in this slice.

`streams.source.refresh` is likewise absent from ordinary Observe and assist
facets. An explicit operator facet may grant the exact sealed source revision.
The handler persists `accepted` before XIO submission. A synchronously
terminal submission failure is still returned as an accepted local attempt so
the caller can observe its durable terminal outcome rather than mistake it for
an operation that never began.

The reusable syndication family decodes JSON Feed 1/1.1, RSS 2.0, and Atom
1.0 documents into format-specific models sized to their content: records,
strings and lists come from a chunk arena the caller gives, within the budget
the caller sets, and past that budget a decode answers a capacity status
rather than cutting anything short. The family then exposes a deliberately
narrow shared item projection. Streams' decoder sets the budget at a half of
the heap's free bytes at each decode and makes a candidate for every item a
page holds. A separate reusable media-type parser validates syntax without
choosing policy, and a readable-text projector turns UTF-8 plain text or a
strict inert HTML subset into caller-owned text without a DOM or active-content
path.

Streams composes those latter boundaries into its V1 watched-page snapshot. Its
policy admits `text/plain` or `text/html`, case-insensitively, with either no
parameters or exactly one `charset=utf-8` parameter. Raw input is capped at
128 KiB, the media-type field at 1 KiB, and normalized text at 8 KiB. The
snapshot records raw and normalized SHA3-256 digests plus a model seal, and
commits only after parsing, projection, and hashing succeed. Actual watched-page
fixtures qualify meaningful-content equivalence, content changes, plain-text
changes, and malformed-input preservation. These are transactional codecs, not
yet wired acquisition providers or evidence that configured HTTP acquisition,
observation persistence, scheduling, notifications, outputs, or Outbox are
complete.

## Current manual-refresh observation store

Normal lifecycle now owns an exactly 131,072-byte (128 KiB), pointer-free
observation checkpoint behind the optimistic replacement record
`streams-observation.bin` in Streams' home folder. Ordinary offline Streams still loads and recovers
that state but cannot start external work. A configured online owner copies the
checkpoint, records `accepted`, saves it, and only then submits the operation
to Desk XIO. Terminal failure preserves prior observations. Successful decode
is applied to another checkpoint copy, lower transport cleanup must succeed,
and the replacement must commit before the new checkpoint is published.

The checkpoint retains one latest attempt head for each of sixteen exact
sources, forty-eight immutable observation versions with at most sixteen per
source and four per provider-native key, sixty-four exact-key heads, and one
owned aggregate string blob. A decoded batch contains at most eight
candidates. The latest attempt accounts for `new`, `revised`, `unchanged`, and
rejected candidates; there are no separate retained attempt-history or
sighting arrays in this first slice.

`BEGIN`, `TERMINAL`, and `APPLY` are transactional checkpoint operations.
`BEGIN` creates the active accepted head. `TERMINAL` closes a failed,
cancelled, stale, cleanup-failed, or indeterminate attempt without modifying
last-good observations. `APPLY` closes a successful attempt while updating
immutable versions and exact-key heads. On relaunch, a durably accepted head
with no terminal record is changed to `indeterminate` and saved before the
checkpoint is exposed.

The whole checkpoint, its CRC included, is validated where its bytes arrive
from the volume or become the base of a change: each load, the entry to
`BEGIN`, `TERMINAL`, `APPLY` and relaunch recovery, `APPLY`'s result, and
each save before it writes. The owner's live checkpoint only ever receives
bytes validated there, so `STREAMS-REFRESH-OWNER-VALID?`, which Streams asks
on every tick and before each read, checks the live checkpoint's header
alone. A stray write into the live checkpoint is therefore caught before
anything builds on it or saves it, not on the tick it happens.

Each deduplication head is keyed by the source RID, exact source-identity
namespace digest, provider kind, native-identity kind, and exact admitted
native-identity bytes. The source identity is therefore part of equality: the
checkpoint performs no cross-source deduplication. A changed value advances
the same stable observation RID to its next revision; an unchanged candidate
creates no version or duplicate body and only advances exact-key provenance.

Retention uses deterministic checkpoint sequence rather than provider
timestamps or wall-clock order. Each observation admits at most 8 KiB of
content, but all content shares the checkpoint's aggregate blob, so declared
per-record maxima are not promised simultaneously. If a semantically valid
success batch cannot fit, `APPLY` rejects the candidate and the owner records a
terminal capacity attempt while prior observations and exact-key heads remain
unchanged. Malformed input or a rejected `APPLY` transaction preserves the
entire current checkpoint.
Model seals and digests detect accidental corruption; they do not authenticate
a source, content, or acquisition result.

The durable source-store V1 format still has no metadata saying that an
observation companion was ever established. A missing observation record is
therefore treated as the legitimate never-refreshed state; Streams cannot yet
distinguish that case from external loss of a previously established companion
and makes no stronger pair-loss claim. A durable pair marker and migration are
required before that old format could distinguish the cases; SR0 does not
authorize adding them to continue the compatibility model.

## Current local-draft compatibility

This section is a compatibility record for the frozen legacy owner. The draft
is not the model for future Streams outputs or retained findings. If actual
user content is identified, its migration must be non-destructive and
idempotent, preserve the original record as recovery evidence, and use a
Streams-owned adapter plus ordinary typed Library operations. If no real data
exists, SR6 may retire the compatibility owner without building a migration
framework, after explicit approval.

The current target-scoped draft has the stable resource
`streams:draft:local` and the shape `{resource, revision, text}`. Creation is
rejected with `CBUS-S-BUSY` while that resource already exists. Replacement
requires the exact current draft revision and returns
`CBUS-S-STALE-REVISION` before changing state when it does not match. The
proposed result is fully allocated away from the caller's result, the next
revision is persisted, and only then are the in-memory draft and result graph
committed. Allocation or save failure therefore preserves the previous draft,
caller result, draft revision, and owner revision.
`streams.draft.current` returns this resource whenever the draft exists,
including drafts created from the applet UI, and returns null before creation.
The status-bar editor starts from the current text, commits through the same
bounded revision-safe mutation used by the capability handlers, accepts an
explicitly empty local draft, and wipes its input buffer on submit or cancel.
Cancel leaves the current draft and both revisions unchanged.

Normal app initialization binds the instance's home folder once
(`PFOLDER-BIND`), opens the singleton `streams-draft.bin` there and
resolves any interrupted VREPL replacement before accepting edits. In the
linked build and the test sets the home is the volume's root, so the draft,
source and observation files keep their paths there. A missing
record is an ordinary writable empty state. A complete record restores its
exact UTF-8 bytes and positive revision without advancing the component owner
revision. Corrupt or future-format records, I/O failure, and uncertain
recovery leave the reading and navigation surface available but visibly block
draft overwrites. Once a save fails, the applet likewise blocks later writes
until a fresh lifecycle can establish a safe store state. A zero-filled
component instance that has not run `STREAMS-INIT-CB` remains deliberately
volatile; that mode exists for direct component contracts and controlled
embedding, not for normal app launches.

Validation is local and non-publishing. Its result reports `local_valid`,
`byte_count`, `publishability: "unchecked"`, `external_effect: "none"`, and a
nullable `problem`. This draft revision is part of the Streams resource
contract; it is separate from the component revision used by Desk's request
bus for owner-level optimistic concurrency.

## Current applet interaction

The `Sources` menu, `S`, or `Ctrl+S` opens the standalone source manager.
Users can add syndication feeds and watched pages using a conservative
printable-ASCII `https://` spelling, inspect label, kind, format, enabled
state, revision, endpoint, latest attempt counts, and latest retained title,
move an independent per-instance selection, and enable or disable the selected
exact revision. `R` and the `Refresh_Selected_Source` menu action submit the
same exact selected-source operation used by the typed capability. Creation
uses manual, bounded defaults and does not fetch by itself. Removal captures
the selected RID and revision before it asks, in a confirm dialog whose
default is Cancel; a selection change or concurrent update cannot redirect
the confirmed action.
In this milestone `R` accepts only enabled syndication sources; watched pages
remain configurable but receive a precise unsupported-kind notice and no
refresh-owner mutation.
Storage corruption, unsupported formats, uncertain replacement recovery, and
I/O failure preserve the durable evidence but block source management and
source reads until an explicit recovery or fresh lifecycle proves safe state.
Opening Sources preserves the retained feed selection, open context, and draft.
Returning to Timeline intentionally closes that context while preserving the
feed selection and draft. Labels and endpoints are rendered as untrusted text.
The sources are cards on the shared list widget, published as a `CARDS` item
view: a source's card holds its label, its kind, format and revision, its
endpoint, its last refresh, and its latest retained title, and carries a
check box that is checked while the source is enabled. Space, a press on the
box, or a renderer's `CHECK` event switches that exact source on or off, as
`E` and Enter do for the selected one. Burrows are cards too: the Burrow, its
state, collection, scope, profile, peers and services, and its cleanup and
last result; `G` and `X` act on the selected one. Both lists fill the view
below its heading and follow the per-instance selection.

Search and draft editing use the shared nonblocking prompt widget, so the applet
continues to route paint, resize, and close decisions through its ordinary
lifecycle. Local search trims its query, rejects values above 96 UTF-8 bytes,
records the bounded query and match count, selects the first author/text match,
and reports empty, unavailable, unmatched, and successful outcomes distinctly.
Timeline and Context are card lists, one per view, built on the shared list
widget in its card and untrusted-text modes. A card is one post: its author
and time, its text, and `reply` when it replies. Web links in the text are
marked as links (`SYN-SCAN-URLS`), so CELL draws them in the palette's link
look and a rich terminal receives them as `LINK` style runs. Each list is
published as a `CARDS` item view. Streams' selected item stays the truth: the
shown list follows it, and reports a new selection or an open back, so arrow
keys, Page Up and Down, Home and End, a press, the wheel, and a renderer's
`SELECT`, `OPEN` and `SCROLL` events all move the same selection. Opening a
card, like Enter, opens its Context. Each list keeps its own view, so moving
in Context leaves the timeline where it was, and the wheel may scroll the
selected card out of view until the selection or the list's height changes.
The lists sit between their view's heading and the result panel and draft
footer, count only complete cards, and show the selected card when their
height or rows change, including at compact terminal heights.
Opening Context copies the selected item's root identity into per-instance
state and keeps that anchor until the user returns to Timeline or a reload
removes every retained member. Its list holds only feed-ordered items with
that root, skipping interleaved conversations, and starts at its first card
each time a context is opened. A successful reload preserves the selected
resource when possible, otherwise selects the first surviving member of the
anchored context; it exits Context rather than displaying an unrelated item
when no member survives. `streams.thread.read` uses separate capability
scratch and never changes the open UI root, selection, or viewport.

Provider and user-controlled author, timestamp, post, resource, and draft text
all pass through the TUI's untrusted-text renderer. Newlines, controls,
nonspacing/joining codepoints, and width-2 glyphs are projected to one visible
replacement cell; they cannot move the physical terminal cursor outside the
logical field. Source UTF-8 remains unchanged, and clipping never truncates an
arbitrary byte sequence.

Successful feed loads advance the component owner revision. A failed reload
also advances it when a previously healthy retained feed becomes observably
`retained-after-decode-error`. Explicit refresh state transitions likewise
advance the owner revision. UI draft commits and changes to the selected resource
advance the owner revision exactly once; canceled prompts and clamped/no-op
movement do not. Capability draft handlers use the underlying mutation path
without touching the owner themselves because Desk's request bus performs that
commit for successful mutating calls.

## Current integration and qualification boundary

Other applets can currently read explicit item, thread, feed, selection, draft,
and sanitized source resources through Desk's ordinary typed capability path.
The draft replacement and legacy public refresh paths are compatibility
surfaces, not contracts for new integrations. New consequential operations
must name the exact Streams target and expected domain state; current UI row or
selection may be observed but must not retarget an Agent-visible or scheduled
mutation. Desk owns discovery, dispatch, review composition, lifecycle, and
machine-serialized external I/O. Practice owns durable contextual bindings and
authority policy, while Streams validates and owns its operation semantics.
In the current explicit configured composition, Streams owns provider
admission, HTTP policy, feed decode, observation deduplication, and durable
attempt/observation commit. A composed instance commits a completion only when
instance, source, owner, and request generations remain exact. This is a
description of the compatibility implementation, not a requirement that the
replacement event/flow runtime retain its observation corpus.

The external-I/O service is not itself a Streams capability, and Streams does
not coordinate unrelated applets. When a live Streams target exists, Desk's
curated Observe facet may expose only `streams.source.query` and
`streams.source.read`, with the normal 4 KiB result ceiling and exact target
generation. It grants neither endpoint/configuration disclosure nor source
mutation, refresh, staging, dispatch, or any external effect. Public reads
require no app password, and Streams accepts or stores no credential.
Authenticated AT Protocol operations and publication are currently
unimplemented. General caller-owned AT Protocol/PDS machinery belongs under
`akashic/atproto/`; future Streams input and output connectors compose it, with
Bluesky as one application profile.

The deterministic `streams-refresh-owner-contracts` gate covers durable
acceptance-before-XIO, decode/apply commit, exact deduplication, stale and
cancelled completion, cleanup quarantine, boot recovery, and releasable
offline/factory-failure ownership. `streams-manual-refresh-contracts` composes
the applet with Desk's real serialized XIO service and a deterministic
provider, then proves typed and UI initiation, exact source-revision
projection, failure retention, relaunch recovery, and offline applet teardown
without performing network work. `streams-syndication-http-contracts` seals
the exact configured source/host authorization boundary and bounded outbound
HTTP request, including the generic JSON Feed media spelling.

The optional `streams-configured-refresh-live` gate performs one successful
fetch of the bounded public `foo-dogsquared.github.io` More Contentful RSS
feed through the machine's global root set, DNS, TCP,
authenticated TLS 1.3, bounded HTTP, decode, durable owner commit, cleanup,
and owner release/reinitialization durability. This live gate
is deliberately provider-to-owner; `streams-manual-refresh-contracts` owns the
separate Streams-online and Desk-XIO composition evidence. The live gate does
not require a second public fetch to remain unchanged; deterministic contracts
prove that case. The separate legacy `streams-live-public` journey continues
to qualify the public Bluesky component path. Neither live gate is evidence of
the still-pending Desk-hosted responsiveness/recovery journey.
The connector's complete live certificate/signature phases also lack a
measured per-poll CPU ceiling, and TLS-context cleanup is not yet proof that all
machine-global KDOS TLS/cryptographic scratch has been sanitized.
