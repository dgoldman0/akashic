# Streams

**Status:** feed sources and their events run on the SR3 store and the feed
connector, hosted by Desk; the Bluesky page and the local draft remain until
Bluesky authors become sources and posting moves to Pad; live HTTP/TLS
connectivity and hardware parity remain unearned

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

**Feed connector and feed sources:**
[`feed-connector.md`](feed-connector.md),
[`feed-sources.md`](feed-sources.md)

**Architectural reset:**
[Streams architectural reset handoff](../../../../../prototype_archive/STREAMS_ARCHITECTURAL_RESET_HANDOFF.md)

Streams follows the user's feeds. Each feed is a source: an input connector
in the SR3 store in Streams' home folder, whose subscription checkpoint
remembers what the feed last listed. Streams opens on its Timeline, which
shows the items of every source's last refresh, newest first, marked New or
Changed against what the source listed before. A source refreshes when the
user asks, or as Streams opens when the user set it to; refreshes run one at a
time through Desk's external I/O service, and closing Streams cancels a fetch
under way. Beside the Timeline, the Bluesky page shows one public author's
retained posts with their local context and search, and a local draft keeps
one unpublished post. Those two leave when Bluesky authors become sources and
posting moves to Pad.

The rest of this document describes what the current applet does. It is not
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
body into a cell that grows to hold it. The execution pool and the route
remain standalone from the applet: Streams uses the runtime's connector and
event records through its feed connector, and Desk hosts no pool. The pool and
route have no persistence, VFS, durable queue, AT Protocol, Library/Pad, UI,
listener/TLS, or live-network composition. The precise current boundary and evidence are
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
passes 24 checks; admission passes 986 assertions in 1,418,797,366 guest steps
and 99.86 seconds; delivery/recovery/cleanup passes 455 assertions in
1,151,374,954 guest steps and 87.74 seconds; subscriptions pass 261 assertions in
1,825,378,712 guest steps and 136.58 seconds; and the composed first and cold
boots pass in 786,667,208 guest steps and 42.97 seconds, then 923,140,025
guest steps and 50.94 seconds. These linked gates ran sequentially with one
guest core, 128 MiB of external memory, and their checked-in step ceilings.
Streams' feed sources keep their connectors and subscriptions in this store,
and Desk hosts their refreshes; live HTTP/TLS connectivity, hardware parity,
and SR6 production workload/profile qualification remain unearned.


## Feed sources and the Timeline

Streams opens its sources' store as its instance opens, in the folder of its
home (`utils/fs/place-folder.f`): four files, `streams-ops-p`,
`streams-ops-s`, `streams-ops-ra` and `streams-ops-rb`, made as Streams
first opens there. The owner ([`feed-sources.md`](feed-sources.md)) lists the
sources from their connector records; each source's card needs no fetch,
since its subscription's head holds when its last refresh committed, how many
items it listed and the newest one's title. A home bound only for reading
lists the sources and refuses every change; a missing home leaves the sources
unavailable, and the views say so.

A source is a feed's HTTPS URL with a label, which starts as the URL's host,
and two settings: whether it is enabled, and whether it refreshes when Streams
opens. Every change is the source's next revision. Removing a source removes
its connector, its subscription and its items.

A refresh needs a port binding, which the composition lends. The ordinary
entry, `STREAMS-ENTRY`, lends none, so its sources show what they last held
and a refresh is refused as offline. `streams-online.f` lends each open
instance a lease over KDOS TLS ([`../../../net/kdos-tls-lease.md`](../../../net/kdos-tls-lease.md)),
and a composition may lend its own binding instead through
`STREAMS-ONLINE-ENTRY-WITH-BINDING`; a binding is a table of four tokens,
`STREAMS-FEED-BINDING-NEW`, `-BIND`, `-RELEASE` and `-FREE`, which Streams
asks for a binding as an instance opens and gives back as it closes. The
machine trusts the global TLS root set (`docs/net/web-roots.md`), so a feed's
host proves itself with its own certificate chain; the HTTP resource admits
only HTTPS targets, and the KDOS TLS adapter only public IPv4 destinations. A
composition that allows fewer hosts checks the target in its own bind
callback before it calls `KTLEASE-BIND`. Adding a source, launching Streams
and refreshing cannot add or widen trust.

Each refresh runs as one external I/O operation on Desk's service, through
the source's feed connector ([`feed-connector.md`](feed-connector.md)): a
conditional request while Streams holds the content's items, the body sized
to what the feed holds, and one atomic commit of the subscription's next
publication before Desk's service gives the result up. A failed, timed-out
or cancelled refresh records how it ended and leaves the subscription as it
was. The source's card then says how its last refresh went: the items it
listed with how many are new and how many changed, that the feed was
unchanged, why the fetch failed, or that the store needs more room (with the
bytes it needs) or the feed was too large for memory.

The Timeline's events are the items of each source's last content refresh in
this session, newest first by when their subscriptions first listed them.
Each event's card shows its mark, New or Changed, its source's label and its
time as the feed gives it, its title, and its link, marked as a link. A
relaunched Streams shows each source's newest title on its card and no events
until a refresh; an item listed again is Seen, not New.

## Current capability surface

Every capability has a distinct input and output schema. Map schemas are
closed and every declared field is required. Lists of Bluesky posts are capped
at the eight a page requests; lists of connectors and events hold as many as
the store does. Outputs are owned `CV` graphs rather than newline or
field-delimited strings, so external text cannot be interpreted as protocol
structure.

| Capability | Input | Output | Effect |
| --- | --- | --- | --- |
| `streams.connector.query` | `{sources}`: `null`, every source, or a list of connector resources | ordered connector-resource list | Observe |
| `streams.connector.read` | connector `resource` | connector map | Observe |
| `streams.connector.configure` | `{resource \| null, label, url, refresh_on_open}` | connector map | Mutate + Persist |
| `streams.connector.set-enabled` | `{resource, enabled}` | connector map | Mutate + Persist |
| `streams.connector.refresh` | connector `resource` | connector map | Persist + External |
| `streams.event.query` | `{sources}`: `null`, every source, or a list of connector resources | ordered list of event references | Observe |
| `streams.event.read` | event reference `{resource, source}` | event map | Observe |
| `streams.event.search` | string, at most 96 bytes | query map with an ordered list of event references | Observe |
| `streams.selection.current` | `null` | `null \| resource` | Observe |
| `streams.item.read` | item `resource` | item map | Observe |
| `streams.thread.read` | item `resource` | partial-context map with ordered resource list | Observe |
| `streams.feed.read` | `null` | feed-page map with ordered resource list | Observe |
| `streams.search.local` | string, at most 96 bytes | query map with ordered resource list | Observe |
| `streams.feed.refresh` | actor string | `{actor, accepted, request_generation, state}` | External |
| `streams.draft.create` | `{text}` | draft map | Mutate + Persist |
| `streams.draft.read` | draft `resource` | draft map | Observe |
| `streams.draft.replace` | `{resource, expected_revision, text}` | draft map | Mutate + Persist |
| `streams.draft.validate` | draft `resource` | validation map | Observe |
| `streams.draft.current` | `null` | `null \| resource` | Observe |

A build that composes Rabbit Burrows adds the four `streams.burrow.*`
capabilities.

### Connectors and events

A connector resource names a source's connector id at its revision. A read
with revision 0 reads the current revision; a change and a refresh take an
exact positive revision, and a stale one is refused with
`CBUS-S-STALE-REVISION`. The connector map holds `resource`, `revision`,
`label`, `kind` (`feed`), `enabled`, `refresh_on_open`, `state` (`idle`,
`queued` or `refreshing`), `last_outcome` and `last_detail` (how this
session's last refresh ended), `refreshed_at_ms`, `item_count` and
`latest_title`. It holds no URL: an Observe reader learns a source's label,
never its endpoint, which may carry a private feed's token.

`streams.connector.configure` adds a source when `resource` is null, and
otherwise gives the named revision its next revision with the label, URL and
refresh-on-open setting it is given. `streams.connector.set-enabled` enables
or disables an exact revision; asking for the setting a source already has is
refused, so the request bus never counts it as a change.
`streams.connector.refresh` queues a refresh of an enabled source's exact
revision and answers with its map in the `queued` state; it is refused as not
found when the instance has no binding. Each change's result is built and
checked before the store commits, so a refused change exposes no result and
a committed one needs nothing after. These commands are absent from Desk's
ordinary Observe and assist facets.

A query of sources or of events names the sources it asks about under its
key `sources`: `null` for every source, or a list of connector resources,
each of a source the store holds, at its current revision when its revision
is not 0; a source the store does not hold is refused as not found. The
connector query lists the sources it names in the store's order, and the
event query the events of those sources, newest first. Each list, the one
a query takes and the one it answers, holds at most what a value's list
holds (`CV-MAX-CONTAINER-LEN`), so a provider's tool can show its bound and
the Agent's tool gateway offers the queries. A Practice's scope fills the
list with the sources it binds, so a run reads those sources and no others
([practice-policy.md](../../../runtime/practice-policy.md)).

An event resource names an event's identity, the SHA3-256 of its source's
connector id and its item's identity, at its source's content refresh number;
a later content refresh of that source makes the reference stale, and
revision 0 reads the event whatever its refresh. The event capabilities
give and take an event's reference, a map of that `resource` and its
`source`, the source's connector resource, since the event's identity alone
does not say which source it came from; a read names both, and an event
that did not come from the source it names is not found. So a scope over
the sources a Practice binds narrows event reads too. The event map holds
`resource`, `source` (its connector resource), `source_label`, `mark` (`new`,
`changed` or `seen`), `title`, `link`, `published`, `first_listed_ms` and
`body`. `streams.event.search` finds events by their title, link or body,
ignoring ASCII case, and reports the scope `latest-refresh`.

### The Bluesky page

The Bluesky page holds one retained page of a public author's posts, which
`streams.feed.refresh` asks Desk to fetch through the public provider, or a
page an injected source loads. An item map contains `resource`, `provider`, `provenance`, `cid`, `author`,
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

## Current local-draft compatibility

This section is a compatibility record for the frozen legacy owner. The draft
is not the model for future Streams outputs or retained findings. If actual
user content is identified, its migration must be non-destructive and
idempotent, preserve the original record as recovery evidence, and use a
Streams-owned adapter plus ordinary typed Library operations. The draft
retires when posting moves to Pad, where drafts are Library documents.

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
linked build and the test sets the home is the volume's root, so the draft
and the sources' store keep their paths there. A missing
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

Streams has five views: the Timeline, Sources, the Bluesky page, a post's
Context, and, in a build with Rabbit, Burrows. The Timeline opens first. `R`
there queues a refresh of every enabled source, `/` searches the events, `S`
or `Ctrl+S` opens Sources, `B` opens the Bluesky page, and `C` or `Ctrl+N`
edits the draft. Escape returns to the Timeline from every view but Context,
which returns to the Bluesky page.

In Sources, `F` asks for a feed's HTTPS URL and adds it, labelled with its
host and enabled; `R` queues a refresh of the selected source, `E` and Enter
enable or disable it, `O` sets whether it refreshes when Streams opens, `N`
renames it, and `D` removes it. Removal captures the selected source's id and
revision before it asks, in a confirm dialog whose default is Cancel; a
selection change or a concurrent change cannot redirect the confirmed action.
The sources are cards on the shared list widget, published as a `CARDS` item
view: a source's card holds its label, its kind and revision and whether it
refreshes as Streams opens, its URL, how its last refresh went, and its
newest title, and carries a check box that is checked while the source is
enabled. Space, a press on the box, or a renderer's `CHECK` event switches
that source on or off. Burrows are cards too: the Burrow, its state,
collection, scope, profile, peers and services, and its cleanup and last
result; `G` and `X` act on the selected one.

The Timeline's events and the Bluesky page's posts are card lists as well.
Web links in a post's text and an event's link are marked as links
(`SYN-SCAN-URLS`), so CELL draws them in the palette's link look and a rich
terminal receives them as `LINK` style runs. On the Bluesky page, `A` sets the
public actor, `I` signs in, `R` refreshes the page, `T` or Enter opens the
selected post's Context, `/` searches the retained posts, and `C` edits the
draft, which shows below the posts.  Sign in, there or in the Bluesky menu,
asks Desk for the Bluesky account's sheet through the account service Desk
lends Streams (`atproto/account-service.f`); Desk holds the account and its
sign-in ([desk.md](../desk/desk.md)), and Streams without Desk says that
signing in needs it. Streams' selected post stays the truth: the shown list
follows it, and reports a new selection or an open back, so arrow keys, Page
Up and Down, Home and End, a press, the wheel, and a renderer's `SELECT`,
`OPEN` and `SCROLL` events all move the same selection. Each list keeps its
own view.

Opening Context copies the selected post's root identity into per-instance
state and keeps that anchor until the user returns to the Bluesky page or a
reload removes every retained member. Its list holds only feed-ordered items
with that root, skipping interleaved conversations, and starts at its first
card each time a context is opened. A successful reload preserves the
selected resource when possible, otherwise selects the first surviving member
of the anchored context; it exits Context rather than displaying an unrelated
item when no member survives. `streams.thread.read` uses separate capability
scratch and never changes the open UI root, selection, or viewport.

Search and draft editing use the shared nonblocking prompt widget, so the
applet continues to route paint, resize, and close decisions through its
ordinary lifecycle. Search trims its query, rejects values above 96 UTF-8
bytes, selects the first match, and reports empty, unavailable, unmatched,
and successful outcomes distinctly.

Provider, feed and user-controlled text all pass through the TUI's
untrusted-text renderer. Newlines, controls, nonspacing/joining codepoints,
and width-2 glyphs are projected to one visible replacement cell; they cannot
move the physical terminal cursor outside the logical field. Source UTF-8
remains unchanged, and clipping never truncates an arbitrary byte sequence.

A source's change, a refresh that ends, a successful Bluesky load and an
explicit refresh state transition advance the component owner revision, as
do UI draft commits and changes to the selected post. Canceled prompts and
clamped or no-op movement do not. Capability handlers that change state do not
touch the owner themselves, because Desk's request bus commits successful
mutating calls.

### Feeds a Practice binds

A Practice binds each feed it follows as a resource of the owner
`org.akashic.streams`, whose seed is the feed's URL. Streams' realize word
makes the source in its sources' store when the Practice is enrolled, under
a connector id drawn from the Practice's identity and the binding's name,
and answers the source's locator
([practice-realize.md](../../../runtime/practice-realize.md#streams)).

### The site a Practice binds

When a Practice binds a place with the role `site` and grants it to
Streams, and lends Streams Desk's web listener (`org.akashic.web.listener`),
Streams serves that place read-only while it runs: `GET` and `HEAD` of its
files, with a folder's `index.html` for a path ending in `/`
([site route](site-route.md)). Streams releases the route as it closes.
Without the binding, the grant or the lending row it serves nothing.

## Current integration and qualification boundary

Other applets read connector, event, Bluesky item, thread, feed, selection
and draft resources through Desk's ordinary typed capability path. The
Agent's catalog offers `streams.connector.query` and `streams.connector.read`
as observations. The draft replacement and the public Bluesky refresh are
compatibility surfaces, not contracts for new integrations. New
consequential operations must name the exact Streams target and expected
domain state; the current UI row or selection may be observed but must not
retarget an Agent-visible or scheduled mutation. Desk owns discovery,
dispatch, review composition, lifecycle, and machine-serialized external I/O.
Practice owns durable contextual bindings and authority policy, while Streams
validates and owns its operation semantics: a refresh commits only while the
source's connector revision, the instance and the request generation remain
the ones it started with.

The external-I/O service is not itself a Streams capability, and Streams does
not coordinate unrelated applets. Streams accepts and stores no credential;
authenticated AT Protocol operations and publication are not part of the
current applet, and the account owner that will bring them is planned work.
General caller-owned AT Protocol/PDS machinery belongs under `akashic/atproto/`.
Watching a web page for changes is not part of this release; a later
connector kind could bring it.

`test_streams_applet.py` qualifies the applet over its feed sources: a
Streams instance whose endpoint lends it a home folder and an external I/O
service, and whose composition lends it a scripted port, adds sources through
the user's action and the configure capability, refreshes them one at a time,
reads them back through the connector and event capabilities, changes them,
relaunches with one refreshing as it opens, and closes during a fetch.
`test_streams_feed_sources.py` qualifies the owner, `test_streams_feed_connector.py`
the connector, and the SR3 units the store. Desk with Streams alone, in the
rich terminal journey, opens the Bluesky page and a context, then adds a
source, refreshes it through a binding that answers with a recorded feed,
switches it off by its check box, and finds the feed's items marked New on the
Timeline; the `desktop-streams` composition checks the sources' store, a
source's toggle and removal, and the draft across a relaunch. The optional
`streams-live-public` journey qualifies the public Bluesky path, and
`desktop-streams-vertical` refreshes a reviewed RSS feed over the network
through a binding that connects only to its host. Neither live run is
evidence of Desk-hosted responsiveness or recovery over a real network.
