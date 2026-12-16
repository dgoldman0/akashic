<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Library applet domain package

Status: Library's current prototype domain, persistence, query, service,
projection, and executable lens are implemented under the Desk applet. The
fixed catalog/bank/arena backend has been removed. Documents, collections,
membership edges, history, receipts, and search postings now live in ordered
indexes and immutable chunked blobs over the neutral persistence libraries, and
revision texts live in a content-addressed object store beside them.
This is one current layout, not a compatibility transition: there is no legacy
reader, old-format facade, or migration stack.

Renderer-free fixtures are a test boundary. Nothing in this package gives
Library a product meaning outside the Desk ecosystem.

## Module boundary

- `model.f` defines caller-owned Library entries, receipts, metadata facts,
  collections, and transient content views. It has no VFS or persistence
  policy.
- `document-values.f` prepares canonical create, capture, replacement,
  metadata, lifecycle, restore, and tombstone values. Controllers and
  projections do not manufacture sealed entries directly.
- `index-keys.f` defines Library's bytewise ordered key families. The neutral
  B+tree sees only opaque byte keys and values.
- `persistence-adapter.f` owns Library record layouts, application-root
  meaning, index families, chunked content and metadata ownership, logical
  generations, exact mutations, reclamation participation, and semantic
  compaction.
- `repository.f` alone chooses `/library/*` paths and composes the adapter with
  the neutral store and compaction coordinator. It owns physical open,
  provisioning, inspection, raw export, mirror repair, and recovery.
- `query.f` owns public request, summary, continuation, and page shapes plus
  exact Library search and filter policy.
- `service.f` is the applet's public semantic command/read/query/maintenance
  boundary. It exposes no persistence page, index key, or VFS path.
- `projection-adapter.f` adapts one explicit Library service to the neutral
  resource-owner pool.
- `controller.f`, `view.f`, and `library.f` own activation state, actions,
  rendering/input, and lifecycle composition.

The neutral machinery under `akashic/persistence/` is independently useful:

- `store.f` composes checked page and record files with an A/B atomic root;
- `btree.f` supplies immutable copy-on-write ordered indexes;
- `blob.f` supplies immutable 32 KiB-chunked blobs, which hold Library's
  metadata fact streams;
- `object-store.f` keeps texts named by their SHA3-256, each in a file of its
  own or appended to a pack, checked per 32 KiB chunk;
- `reclaim.f` supplies bounded two-root-fenced page reuse; and
- `compaction.f` coordinates a budgeted two-bank rebuild and publication.

Those libraries know nothing about Library identities, documents, collections,
metadata, queries, or Desk.

## Domain values and invariants

Library has two content classes:

1. A managed document has a Library-generated RID and replaceable current
   content.
2. A capture has a Library-generated RID and immutable copied content with an
   exact admitted origin.

A VFS origin names a file by path, size and digest, and its receipt names how
the capture was made from it. A snapshot (`LIB-IMPORT-VFS-SNAPSHOT`, contract
`org.akashic.library.vfs-snapshot.v1`) copies the file's bytes, so its
content's digest is the origin's. A text capture (`LIB-IMPORT-VFS-TEXT`,
contract `org.akashic.library.vfs-document-text.v1`, the origin's locator
flagged `LIB-VFS-F-TEXT`) holds the file's text as Akashic's document reader
gives it (`media/document-text.f`), as for a PDF: the origin's size and
digest stay the file's bytes, and the content's digest is the text's own.

RIDs and operation keys are distinct. A shared identity directory keeps
document RIDs, collection RIDs, and receipt keys globally disjoint. Equal
content does not imply equal identity. A same-key, same-request retry resolves
to the original RID even after later changes; the same key with different
sealed request facts is an idempotency mismatch.

An entry contains compact current facts and an immutable receipt. Full metadata
is a canonical fact stream:

- every fact is a kind and exact payload with no padding;
- kind/payload order is strict, rejecting alternate order and duplicates;
- tags and derived-from lineage may repeat as distinct sorted facts;
- at most one origin is present; and
- the entry retains the fact byte length, counts, and SHA3-256 digest while the
  complete stream lives as an immutable blob.

Titles are at most 128 UTF-8 bytes, one tag value at most 24, and a collection
title at most 64. Content and metadata lengths are checked signed values rather
than fixed corpus allocations. A caller may materialize a bounded 64 KiB
content window or use range/stream delivery for a larger text.

The logical managed-document history contains every content revision, while
the volume has room: no save or restore removes one. Content, metadata, and
lifecycle revisions are separate facts: metadata or archive changes advance the
domain revision without inventing a content revision. An exact read of a
revision that holds no kept content is `GONE`, never redirected to current.
Restore reads retained immutable bytes and publishes them as a new current
revision; the revision it read stays kept.

Archive preserves identity, receipt, provenance, content, and collection
membership. Tombstone is terminal. It removes current content and sensitive
descriptive state while preserving the RID, deletion facts, and receipt needed
to keep references and operation retries honest. Removing collection
membership never deletes a document.

Collection records contain an exact member count, not an embedded bitmap or
fixed member array. Membership is an ordered `(collection, creation sequence,
RID)` keyset. Create and replacement accept canonical RID sets, reconcile
membership edges, and keep unchanged member order stable.

## Current persistent authority

`repository.f` seals these private roles:

```text
/library/root-0             /library/root-1
/library/pages-0            /library/pages-1
/library/segments-0         /library/segments-1
/library/compact-root-0     /library/compact-root-1
/library/objects/           /library/packs/
```

The two atomic-root records select one physical data bank. Each bank has a
checked page file and append-only checked-record segment. The current
application-root page contains Library logical generation, mutation sequence,
aggregate counts, bootstrap identity, ordered-index roots, reclamation state,
and the object store's next sequence number, youngest pack and spare pack. It
does not contain a fixed catalog.

The adapter maintains ordered indexes for shared identities, current documents,
operation receipts, creation/recency/state/title order, exact tags, body
candidates, collections, membership, and retained history, and five for the
texts: `objects` (each text's location and how many history rows name it),
`references` (digest, RID, domain revision), `age` (creation, RID, domain
revision) for each kept revision that is no longer current, `pending` (texts no
revision names, by the logical generation that let them go), and `packs`.
Current document and collection values are immutable segment records, and a
document record holds its current revision's content facts and text digest
inline. Metadata are immutable blob manifests and chunks. Each revision's text
is in the object store: a file of its own under `objects/`, named by its 64 hex
digits, when it is at least the volume's bytes per inode long and the volume's
names hold 64 bytes, and otherwise a record in the youngest pack under
`packs/`, as every text on MP64FS is. A save writes and syncs its text before
the commit that names it. Reads resolve one atomic root and validate every
page, record, reference, and Library value they traverse, and every text they
read by its chunk checksums and digest.

A text that no revision names any more waits in `pending` until a settle
deletes its pending row in a commit of its own and then unlinks its file;
once that commit is durable, neither root slot names the text. The
repository settles at every open, after a sweep that
first checks that the history, references, objects and age rows agree and
then removes the files a crash left with no committed row: temporary files,
texts written before their commit, and packs begun before their row. Any
other name in either folder fails the open as corrupt, and a crash between a
settle's commit and its unlinks leaves files that the next sweep removes.

When the volume has no room for a save, the Library frees space by deleting
the oldest kept revisions that are no longer current, in age order, so each
document keeps an unbroken run of its newest revisions and a deleted one
reads as gone. A loose text goes once no revision names it. A pack goes
whole: once every non-current revision created before its boundary is gone
and it holds dead records or claimed space past its length, the texts
something still names are copied into the spare pack, which becomes the youngest, the pack waits in `pending` like
a loose text, and a new spare takes the space it freed. Each of the
reclaim's commits is one transaction whose pages come from a pool of
reusable pages that ordinary commits leave alone, 5(2H+1)+30 pages at the
tallest tree's height H, and from pages earlier commits retired, so the
reclaim runs on a volume without a free block. Draining keeps the logical
generation, as the rest of upkeep does. When a batch finds no room, or no
batch is left, the round lets both root slots pass the pages that wait for
them: a fence commit, preceded by an empty logical generation when upkeep
has committed since the last one (the root's QUIET-WAITING flag), so a
client meets CONFLICT after a round only when the round had to publish one.
Every commit's reclaim steps promote pages a fence has passed until the pool
and a step's batch are reusable (`RECLAIM-TX-REFILL!`), the round's commits
too, and once no batch is left the round commits such steps alone until no
waiting page is due; it answers OK only when more pages are then reusable
than the pool and than before. The service runs a save again after each
round that freed files or pages, and answers Storage full
(`LIBRARY-SERVICE-S-NO-SPACE`) once only current revisions and live texts
are left.

Packs are cut at a size S that each open sets from what the Library holds:
a 64th of its texts' bytes, at least a floor from the volume's free bytes
per free file entry and twice its bytes per inode (`LIBPA-PACK-POLICY`;
[the Library's domain](../../../../docs/tui/applets/library/domain.md)
gives the rule, its bounds and sizes). The system settings may ask for a
size, `[desk.library] pack-size-bytes`, which Desk reads as it starts
(`desk-system-settings.f`), its composition gives the Library
(`pack-size-setting.f`) and the controller gives the repository before
each open (`LIBRARY-REPOSITORY-PACK-SIZE!`).
One below the floor is set aside for the Library's own size, and the
applet shows a warning when it opens; one that is not a whole number of
bytes Desk names as it starts. Old packs keep their sizes, and each open
grows the spare pack to the larger of S and the largest append pack a
drain could empty; where the volume lacks the room, upkeep tries again and
answers Storage full.

Provisioning is allowed only when every reserved role is absent. Reopening with
the same bootstrap ID is idempotent; a different ID conflicts. Namespace/type
collisions and partial authority fail closed rather than being adopted or
rewritten.

There is one serialized Library application-root and record layout. The code
does not dispatch among Library format versions or retain the removed
catalog/bank/arena representation. A root of any other format is refused at
open with `LIBPA-S-FORMAT`; the repository stays blocked and the applet shows
"Library format not readable here".

## Scaling and bounded work

Corpus size is not a compile-time document, collection, or membership count.
Ordered trees grow by pages, segment records append, blobs grow by chunks,
texts add files or pack records, and reclamation rotates bounded buckets. Limits are storage, checked integer
geometry, and deliberately bounded synchronous work—not a 128-row catalog.

A logical mutation may touch many index rows. The adapter reserves against the
transaction's reclaim ledgers before each staged step: the tallest staging
tree's copy-on-write path (`2h + 1` pages), a reusable bucket it may empty, one
step, and the application-root and reclaim-finalization reserve. When the next
step no longer fits, the adapter publishes an intermediate physical root,
starts a fresh physical transaction, and continues. An intermediate root keeps
the visible trees and the reclaim state the mutation began from; only the
final publication advances the Library logical generation. Retired pages wait
for the next logical generation to reach both root slots, pages the
mutation itself issued and replaced are free at once, and each staged step
takes one reclaim step that makes fenced pages reusable before the file
grows, so pages are reused rather than appended. There is no arbitrary fixed
row-count staging limit. Upkeep's commits, packing, settling, draining and
the search merge's steps, change no row a reader sees and publish without a
new logical generation, so upkeep never moves the generation a client holds
as its optimistic lock; what they retire waits for the next client mutation,
or on a full volume for the generation the reclaim round publishes.

Other bounded surfaces remain intentional:

- query pages contain at most 32 caller-owned rows;
- adapter range calls, search pieces and merge steps have fixed work buffers;
- body verification streams text chunks and preserves matcher state across
  chunk boundaries;
- content reads may request a bounded range or stream to a caller callback;
- collection reconciliation flushes bounded edge batches while preserving one
  logical result; and
- compaction accepts byte and work allowances, copies one bounded semantic
  unit per step, and publishes the rebuilt bank once; texts stay where they
  are.

Caller-owned descriptors and workspaces make separate repository/service graphs
interleavable. Activation cache slots, page rows, preview bytes, compaction
scratch, and codec buffers are working-set budgets, not corpus capacities.

## Query contract

Corpus search is exact and case-sensitive. Title and body fields use substring
semantics; tags use whole-value equality. The search index narrows the
search set, and every returned document is checked against current
authoritative entry, metadata, collection, and streamed body facts.
Tombstones are never discoverable.

The search index holds each document's distinct bytes and the distinct
three-byte pieces of its title and body, each field padded with two zero
bytes at its end. A one-byte term reads the documents holding that byte. A
two-byte term reads those holding a piece that begins with it; the padding
gives every pair in a text such a piece, a pair at a field's end included. A
longer term reads those holding up to eight of its pieces, spread over the
term. Candidates come in creation order, so `AFTER` and `BEFORE` page every
term the same way.

A save writes its document's run: the pieces the document holds now, and the
pieces the merged blocks hold for it. A search judges a document that has a
run by its run and the others by the blocks, so an edit's removed pieces stop
matching at once. Merge steps fold the runs into the blocks during upkeep,
and after a save while more runs wait than four times the binary logarithm
of the index's rows, at least sixteen. Each merge step is one staged
mutation, so a crash leaves either the step done or the runs as they were,
and it keeps the logical generation, since a search finds the same documents
either way.

Requests can filter lifecycle, kind, media, and exact collection RID. Browse,
collection, and history pages use stable semantic keysets. Corpus and
collection continuations carry creation sequence plus RID; history carries
revision order plus RID. The observed logical generation is diagnostic
provenance, not a conflict token. `AFTER` and `BEFORE` reopen the latest
authority at the captured semantic key, so unrelated mutations do not expose a
physical cursor or invalidate a page.

There is no case folding, Unicode normalization, semantic ranking, OCR,
embedding search, or unbounded result materialization.

## Service and projection boundary

The service owns managed create, capture import, exact content/metadata/
lifecycle replacement, tombstone, retained restore/read/compare, receipt
lookup, collection create/replace/read, bounded queries, inspection, raw
export, mirror repair, and compaction lifecycle. Every consequential mutation
names an exact RID and expected domain/logical state. Public outputs are
caller-owned and publish only after validation and durable reconciliation.

`projection-adapter.f` publishes
`org.akashic.library` /
`org.akashic.library.utf8-content.v1` projections through one explicitly
supplied service. An activation holds at most eight distinct live RID owners
and 64 leases. Managed projections describe, snapshot, and replace; captures
are read-only. Identity acquisition means active current state. Qualified exact
archived revisions remain readable, while tombstoned and pruned revisions keep
their distinct terminal results. Tokens are activation-local and never durable.
A snapshot reads the whole content into a buffer of exactly its size, freed
when the snapshot's handler returns, up to the resource contract's 16 MiB
content bound.

## Failure, inspection, and maintenance

Repository load selects validated atomic-root evidence. A single valid older
slot is a recognized fallback, not silent corruption. Both invalid roots,
future root records, damaged checked pages/segments, ambiguous authority, and
unfinished unsafe compaction states remain explicit and blocked. They never
become an empty writable corpus.

Inspection reports the eight sealed physical roles with exact presence,
length, digest, health, and a SHA3-256 evidence seal. In a loaded Library it
also reports the text files the published root names, the loose texts in
digest order and then the packs in sequence order, which is the order of
their names: their count, their bytes and a digest over each name and
length, with the leftovers the open's sweep would remove; a name the store
did not give makes the health corrupt. Raw export re-inspects that seal and
copies exact bytes in bounded 64 KiB chunks, then frames each text file as
its name's length, its name, its length and its bytes, each length in a
cell; a stale or changed second read fails without publishing a partial
bundle. Repair is deliberately
narrow: it may mirror a fully validated fallback root. It does not salvage,
reset, reinterpret future bytes, or manufacture missing application state.

Compaction rebuilds only live Library evidence through the adapter into the
other data bank. Begin, bounded step, finalize, publish, mirror, cleanup,
abort, and recovery are explicit. A failed or uncertain phase keeps the owner
blocked until the coordinator reaches a safe state.

The Library runs compaction as upkeep. The application root counts the
segment's dead bytes: each replace leaves the document's or collection's
record it replaces, and the metadata blob that new facts or a tombstone
replace. Once the dead bytes reach the live ones and the volume has room
for what a compaction writes, its live records and at most the index as it
stands, `LIBRARY-SERVICE-MAINTAIN` starts one with budgets from those
bytes and takes one step of it each call; the applet's tick calls it.
A step that fails gives the compaction up, and a later call starts
again once one is due. With no compaction under way or due, the call
takes a step of a packing run once the loose texts that only kept
revisions name weigh a pack's size and the volume has that much free:
the run writes them as deltas into a new pack a bounded share of text a
step, then moves them into it in one commit and unlinks their files.
Otherwise it merges the search index's waiting runs, and otherwise a spare
pack the last open could not grow tries again, answering Storage full the
first time it cannot.

## Applet lens and qualification

The executable lens browses/searches active and archived documents, previews a
bounded content prefix, creates and renames managed documents,
archives/unarchives, browses collections, inspects retained history, and pages
in both directions. A later activation reconstructs its first page and preview
from the same durable service. Corrupt and checksummed-future authority are
presented as visible nonwritable states rather than a blank corpus. `UNCERTAIN`
remains an operation or in-memory compaction result; it is not invented as a
durable cold-open UI mode.

Capture import, tombstone, restore/compare, maintenance/raw export, deep Pad
editing, and sibling applet routing remain deferred UI/integration work; their
service implementation is not removed.

Current focused qualification is driven by the `test_library_*_l12.py`
wrappers, `library_managed_two_boot.py`, and these linked profiles. Each
profile carries its own budget, 70 billion steps for the projection
owner and 55 billion for the applet, with an hour of wall time each:

```bash
python3 local_testing/akashic_tui.py smoke \
  --profile library-projection-owner-contracts
python3 local_testing/akashic_tui.py smoke \
  --profile library-applet-functional-contracts
```

Neither qualification path requires ext4 support.
