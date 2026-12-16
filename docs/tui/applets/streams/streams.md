<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Streams

**Status:** feed sources and their events run on the SR3 store and the feed
connector, hosted by Desk; posts written in Pad go out through the store's
outbox as the signed-in Bluesky account, offline over recorded exchanges in
the tests; the Bluesky page remains until Bluesky authors become sources;
live HTTP/TLS connectivity and hardware parity remain unearned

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
retained posts with their local context and search; it leaves when Bluesky
authors become sources. Streams also posts as the signed-in Bluesky account. A
post's draft is a Library document that Pad edits against the destination's
limits; Desk shows the person the exact text, and once the person sends it,
Streams' outbox carries it out and Library records the delivery on the
document ([Posting](#posting)).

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
remain separate from the applet's own code: Streams uses the runtime's
connector and event records through its feed connector, its destination makes
a pool for its posts, and Desk hosts no pool. The pool and
route themselves hold no persistence, VFS, durable queue, AT Protocol,
Library/Pad, UI, listener/TLS, or live-network composition; a caller composes
them, as Streams' Bluesky destination composes a pool of heap cells with the
outbox and the AT Protocol ([post-destination.md](post-destination.md)). The precise current boundary and evidence are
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
and Desk hosts their refreshes; Streams' Bluesky destination keeps the posts a
person sends in its outbox. Live HTTP/TLS connectivity, hardware parity, and
SR6 production workload/profile qualification remain unearned.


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
| `streams.destination.send` | `{destination, resource, domain_revision, content_digest, content}` | `{delivery}`, the post's identity locator | External + Persist |
| `streams.delivery.read` | a delivery's identity locator | `{state, reason?, unresolved?}` | Observe |
| `streams.delivery.query` | `{connector, after, limit, wait}` (`change-feed.v1`) | `{changes, next, end, gap}` (up to 16 finished deliveries: `delivered`, `failed`, or `indeterminate`) | Observe |

Streams' owner declares two intents: `resource.send`, answered by
`streams.destination.send`, and `delivery.read`, answered by
`streams.delivery.read` ([Posting](#posting)). `streams.delivery.query`
follows the [change-feed contract](../../../interop/change-feed.md) over a
durable per-connector delivery log (`delivery-log.f`, `/delivery-log.bin` in
Streams' home place, retaining the latest 32 finished deliveries per
connector with atomic replacement and CRC32C envelope) and never loads
`post-destination.f` or `site-publish.f` on watch or poll. A build that
composes Rabbit Burrows adds the four `streams.burrow.*` capabilities.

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

## Posting

Streams posts through two destinations: the signed-in Bluesky account
([post-destination.md](post-destination.md)) and the Practice's static website
([site-publish.md](site-publish.md)), each only where the Practice binds it:
a resource binding with the role `destination` (and additionally `website` for
the static site), which Streams' realize word answers with the destination's
identity locator ([practice-realize.md](../../../runtime/practice-realize.md#streams)).
Everyday binds Bluesky as `bluesky`; Publishing binds both `website` and
`bluesky`. Bluesky's profile is the post lexicon's, plain text of at most 300
characters and 3,000 bytes (`org.akashic.streams/bluesky.post`,
`bluesky-destination.f`). Website's profile is unbounded Markdown
(`org.akashic.streams/site.publish`, `site-destination.f`, `0` grapheme and
byte limits) writing static HTML pages, `/feed.xml` (Atom 1.0), and
`/feed.json` (JSON Feed 1.1) atomically into the bound `site` place, with
optional `/post.html` and `/index.html` overrides from a `templates` place.
Both destinations are later roots (`post-destination.f` and `site-publish.f`)
loaded independently on first use, so checking or publishing to one never loads
the other. The Bluesky destination opens on Streams' sources' store with the
account service Desk lends Streams (`atproto/account-service.f`); the account
lends each post's exchange its signed-in session, so Streams holds no
credential.

The destination, with the XRPC exchange, handle resolution and the record
codecs it needs, is a later root ([later-root.md](../../../utils/later-root.md)):
`streams.f` declares it, the boot loads none of it, and Streams loads it the
first time a person sends a post or reads a delivery, through KDOS's module
loader. It then stays loaded, and each Streams instance opens it on its
store as the instance opens. Streams calls it through the record of entries
the destination leaves as it loads
([post-destination.md](post-destination.md#the-record-of-entries-streams-calls)).
Desk's review of a send asks Streams for its preview before the person can
send, so the preview asks for the load: a notice says that Bluesky posting
is loading, it is painted, and the next tick loads it while the review is
open. A send or a delivery read that comes first loads it at once. A system
that does not carry the destination says that Bluesky posting is not part of
it, and its preview refuses, so Desk shows no review. A load that fails is
rolled back by the loader; a notice says so, the send is refused
(`CBUS-S-FAILED`), and the next send tries the load again. New post and the
Drafts view need only the destination's names and load nothing.

A post's draft is a document of the Practice's drafts collection: the
resource the Practice binds under the role `drafts`. New post (`N` or
`Ctrl+N`) starts a Bluesky draft (or a Website draft when only Website is
bound), and New Website Post (`W` or the `Post` menu) starts a Markdown draft
(`text/markdown`, titled `"Website post"`, written for
`org.akashic.streams/site.publish`). Both ask Library for its status, then
for a new empty document in that collection at the generation Library answered
(`library.document.create`), and then ask Pad for `resource.edit` with the
destination's profile (300/3,000 for Bluesky; `0`/`0` unbounded for Website).
A Practice that binds no matching destination, or no drafts collection, gets a
toast saying which, and nothing is made.

The Drafts view, `D`, lists the drafts waiting to be posted. Streams asks
Library for the collection's state (`library.collection.describe`), then for
its documents at that state, 32 to a page (`library.document.facts`), and
lists each document written for the destination none of whose posts was
delivered, by its title. A draft whose post may have arrived says so on its
card: Library recorded the post as uncertain. Enter opens the selected draft
in Pad with the destination's profile, `N` starts a new post, and `R` reads
the list again. The view says when the Practice binds no Bluesky destination
or no drafts collection, and when Library did not answer.

The person sends a draft from Pad. Pad's Post saves the document and asks
for `resource.send` with the destination's locator, the exact version by its
resource, domain revision and content digest, and its text. Desk holds the
request for the person's review and shows what Streams' preview answers: the
action, naming the account it posts as ("Post to Bluesky as @handle"), and
the exact text. Only when the person sends it does Desk call
`streams.destination.send`, with the request approved. Streams takes the
person's own approved request alone (`CBUS-S-DENIED` for any other principal,
`CBUS-S-NEEDS-APPROVAL` before the review), for its own destination where the
Practice binds it (`CBUS-S-DENIED` otherwise, for the preview too), and the
destination holds the text to its profile and to the version's digest before
the outbox admits it. The answer names the post by its key, the version's
for the account, as an identity locator of `org.akashic.streams`; Pad
follows it through `delivery.read`, which answers `queued`, `sending`,
`delivered`, `uncertain` or `failed`. Sending the same version again answers
the same attempt, and queues it again, with the same bytes, when it failed
before any effect or its outcome is not known.

A post with a mention first waits in Streams while the destination looks its
handles up on the account's PDS, before it reaches the outbox, and
`delivery.read` answers `looking up mentions`. A handle that names no
account, or a lookup with no answer in time, fails the post before anything
is sent: `delivery.read` answers `failed` with a `reason` that names the
handle, such as "@bob.example.com names no account" or "no answer for
@bob.example.com", and `unresolved`, the handle itself; a post Streams could
not keep fails with the reason "Streams could not keep it". Until its
lookups end, such a post is not durable: closing Streams drops it, nothing of
it has left the machine, and `delivery.read` then holds no such post
(`CBUS-S-NOT-FOUND`), which Pad says as not sent. The longest answer,
naming the longest handle in its reason and as unresolved, is 571 bytes of
compact JSON, the bound `delivery.read` declares.

A post that was delivered, or whose arrival is not known, is recorded on its
document. Streams asks Library for `library.document.record-delivery` with
the version, the attempt, the outcome, the destination, and the record's URI
and CID when it was delivered; Library keeps the first record of an attempt.
Streams asks for one record at a time, keeps those still to ask in its
instance, and asks again after 30 seconds when Library does not answer.
Following a finished post through `delivery.read` asks for its record again,
so a delivery whose recording was cut short, by Streams closing, reaches the
document when the post is next followed. Streams asks for every request as
the person (`CPRINC-USER`), since each follows the person's own act, and one
request at a time. While a post is going out, closing Streams is refused with
a toast; a post that waits for the account to lend a session does not hold
Streams open.

## Current applet interaction

Streams has six views: the Timeline, Sources, Drafts, the Bluesky page, a
post's Context, and, in a build with Rabbit, Burrows. The Timeline opens
first. `R` there queues a refresh of every enabled source, `/` searches the
events, `S` or `Ctrl+S` opens Sources, `B` opens the Bluesky page, `N` or
`Ctrl+N` starts a new post, and `D` opens Drafts. Escape returns to the
Timeline from every view but Context, which returns to the Bluesky page.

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
selected post's Context, `/` searches the retained posts, and `N` starts a
new post. Sign in, there or in the Bluesky menu,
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

Search and the actor and source prompts use the shared nonblocking prompt
widget, so the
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
do changes to the selected post. Canceled prompts and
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

Other applets read connector, event, Bluesky item, thread, feed and
selection resources, and a post's delivery, through Desk's ordinary typed
capability path. The Agent's catalog offers `streams.connector.query` and
`streams.connector.read` as observations; no Practice grants the Agent a
post, and `streams.destination.send` refuses any principal but the person.
The public Bluesky refresh is a compatibility surface, not a contract for new
integrations. New
consequential operations must name the exact Streams target and expected
domain state; the current UI row or selection may be observed but must not
retarget an Agent-visible or scheduled mutation. Desk owns discovery,
dispatch, review composition, lifecycle, and machine-serialized external I/O.
Practice owns durable contextual bindings and authority policy, while Streams
validates and owns its operation semantics: a refresh commits only while the
source's connector revision, the instance and the request generation remain
the ones it started with.

The external-I/O service is not itself a Streams capability, and Streams does
not coordinate unrelated applets. Streams accepts and stores no credential:
a post goes out over a session the account Desk holds lends to that post's
exchange alone ([account.md](../../../atproto/account.md)).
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
source's toggle and removal across a relaunch, and that New post and Drafts
say a Practice of Streams alone binds no Bluesky destination.
`test_streams_posting.py` runs Bluesky posting natively: the send's principal,
approval, destination, binding and digest, its preview, a delivery followed,
New post and the Drafts view over answers that stand in for Library and Pad,
each against Practices that lack a binding, and a post whose outcome is not
known recorded on its document. `test_streams_site_publish.py` qualifies
website publishing directly and through Streams' `LATER-ROOT` lazy load,
including Markdown rendering, templates, Atom and JSON Feed decoding,
origin-independent URNs, `site-route.f` serving, Library delivery recording,
New Website Post, and Drafts view.
`test_streams_post_destination.py` and `test_at_bidirectional_vertical.py`
qualify the destination and the outbox's posts over the authenticated
transport double. The optional
`streams-live-public` journey qualifies the public Bluesky path, and
`desktop-streams-vertical` refreshes a reviewed RSS feed over the network
through a binding that connects only to its host. Neither live run is
evidence of Desk-hosted responsiveness or recovery over a real network.
