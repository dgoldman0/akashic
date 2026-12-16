<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Library applet product boundary

Library is the Library-owned corpus of material a user deliberately keeps,
hosted and composed by Desk. It owns
managed documents, immutable captures, metadata, provenance, retained history,
collections, lifecycle, query policy, and resource projections. Its domain and
service can run without a renderer in focused tests; that does not make Library
a standalone product outside Desk.

The current prototype uses scalable ordered indexes, chunked blobs and a
content-addressed object store over the neutral persistence framework. The removed fixed catalog, collection bitmap,
complete-bank, and content-arena design is not retained behind a facade.
There is one current Library layout, no legacy reader, and no migration or
compatibility stack.

## Ownership

Library owns:

- stable Library identities for managed documents, captures, and collections;
- copied content, exact content revisions, content identity, and retained
  history;
- titles, canonical tag/origin/lineage metadata, immutable operation receipts,
  archive state, and terminal tombstones;
- collection membership as stable Library RIDs;
- authoritative Library record/index/blob meanings and logical generations;
- exact corpus, collection, and history query semantics;
- inspection, coherent raw evidence, narrow repair, and semantic compaction;
  and
- admission and lifetime policy for Library resource projections.

Library does not own:

- network acquisition, provider parsing, source credentials, or refresh state;
- Pad editing mechanics, Explorer navigation, Streams source policy, Daybook
  time semantics, Agent conversations, Grid calculation, or Practice
  authority;
- a universal graph, workflow engine, synchronization service, collaboration
  server, OCR/PDF pipeline, or vector database; or
- the neutral mechanics of atomic roots, checked pages/segments, ordered
  indexes, chunked blobs, page reclamation, or two-bank compaction.

Those neutral mechanics live under `akashic/persistence/` and contain no Desk
or Library vocabulary. Library-specific model and persistence adapters remain
under `akashic/tui/applets/library/`.

## Product values

A managed document has a Library-generated RID and mutable current content. A
capture has a Library-generated RID and immutable copied content plus admitted
origin facts. Content equality never substitutes for identity or operation
identity.

A capture of a file names the file by path, size and digest. Its content is
either the file's bytes, copied as they are, or the file's text as Akashic's
document reader gives it, as for a PDF, with each page's start a line
`[page LABEL]`; the receipt says which, by its import method and contract,
and only a copy's content shares the file's digest. Library holds the text
alone: the PDF stays a file in its place, where File Explorer previews it,
and reading it is the document reader's work, not a pipeline of Library's.

Create/import and collection creation use caller-generated operation keys. The
receipt seals the exact initial request. A same-key, same-request retry returns
the original object even after later mutation; a changed request under that key
is an idempotency mismatch. Document RIDs, collection RIDs, and receipt keys
share one collision directory.

Metadata is a canonical immutable fact stream rather than fixed tag/lineage
slots. Facts are strictly ordered by kind and payload; duplicate or alternate
encodings are rejected. It admits any number of distinct tags and derived-from
lineage facts, at most one origin, at most one destination, the name of the
destination profile a draft is written for, and any number of deliveries,
each one exact version a destination took or may have taken with its
receipt. The entry keeps a compact count/digest summary: the counts cover
tags, lineage and origin, and the digest and length cover every fact. A
delivery's payload is a header of cells, the version's domain revision and
content digest, the destination owner's attempt, the outcome and three
lengths, followed by the destination's name, the receipt's URI and its
content identifier.

Managed history keeps every content revision: a save or restore adds one and
removes none, so the volume's free space is what limits it. The entry records
its oldest kept revision, and validation accepts any from the first up to the
current one. Metadata and lifecycle changes advance domain revision without
inventing content revisions. An exact read of a revision that holds no kept
content is `GONE`; it never falls forward to latest. Restore publishes
retained bytes as a new current revision, and the revision it came from stays
kept. A tombstone removes the whole history, however long, in physical steps
that each delete one scratch span of rows.

Archive preserves identity, content, receipt, provenance, history, and
collection membership while excluding the document from active views.
Tombstone is a separate terminal operation that clears content and sensitive
description while preserving enough identity, deletion, and receipt evidence
to keep references and retries honest.

A collection stores its aggregate member count and an ordered membership
keyset. It has no fixed membership bitmap. Removing membership does not delete
a document; archiving or tombstoning a document does not silently rewrite the
independent collection.

Each change to a collection's membership is recorded with it, in the same
mutation: a member added or removed, numbered from 1 in the order the
changes committed, with the member's exact version then and the collection's
domain revision with the change. The collection's record counts them
(`LIBC.CHANGES`, the number of the last), and the adapter numbers each
mutation's changes after the count the collection had and writes the new
count into the record it stages. They are rows of their own tree, keyed by
the collection, the change's number and the member, so a collection's
changes read in order from any number on (`LIBPA-MEMBERSHIP-CHANGES`), and
`library.collection.changes` publishes them as a change feed. Every change
is kept.

## Scale model

The corpus is not bounded by a compiled document, collection, or relationship
count. Durable populations grow through copy-on-write B+tree pages,
append-only checked records, immutable 32 KiB blob chunks, and revision texts
in the object store, each checked per 32 KiB chunk and by its SHA3-256. Physical
page reuse is fenced by both atomic roots and advanced through bounded
reclamation buckets.

The remaining limits are explicit work and interaction bounds:

| Surface | Current bound or behavior |
| --- | --- |
| title | 128 UTF-8 bytes |
| one tag value | 24 UTF-8 bytes |
| collection title | 64 UTF-8 bytes |
| retained content | every revision, while the volume has room |
| query page | at most 32 rows |
| content materialization | bounded range; larger values stream |
| collection membership | ordered keyset, reconciled in bounded batches |
| compaction | caller-supplied byte/work budget per step |
| live projection owners | 8 RIDs and 64 activation-local leases |

These are not enlarged fixed arrays standing in for enterprise data. Query
pages use semantic keyset continuation, body verification streams immutable
content, and compaction copies bounded semantic units into the inactive data
bank.

Large multi-index mutations are staged. Before each step the adapter reserves
room in the transaction's reclaim ledgers for the tallest copy-on-write path
and the next publication. When the room runs out it publishes an intermediate
physical root, which keeps the visible trees and the reclaim state the
mutation began from, and continues in a fresh transaction; only the final
publication advances the logical generation. Pages the mutation issued and
replaced are free at once, since no durable root names them; pages from
before it that it replaced become reusable once both root slots hold its
logical generation, and each staged step makes such pages reusable before the
file grows. Upkeep's commits, packing, settling, draining and the search
merge's steps, change no row a reader sees and keep the logical generation,
so the pages they replace wait for the next client mutation to publish one,
or on a full volume for the reclaim round to. The page file therefore grows
with what the corpus keeps, one mutation's working pages and the pages
upkeep replaced since the last client mutation, not with every save. This
avoids both corpus-proportional memory and an arbitrary
fixed mutation row limit.

## Durable owner

`repository.f` is the sole owner of Library's private topology, a folder
named `library` inside the folder it is given, which is the Library
instance's home folder:

```text
library/root-0             library/root-1
library/pages-0            library/pages-1
library/segments-0         library/segments-1
library/compact-root-0     library/compact-root-1
library/objects/           library/packs/
```

`LIBRARY-REPOSITORY-INIT` takes that folder's volume path first, as the
owner runtime binds it once with `PFOLDER-BIND` (`owner-runtime.f`), and
composes each path of the layout once and keeps it in its record; provisioning makes the `library`
folder inside it. In the linked build and the test sets the home is the
volume's root, so the files are `/library/root-0` and the rest.

The validated A/B root selects one data bank. The application-root page names
Library's logical generation, mutation sequence, aggregate counts, bootstrap
identity, ordered-index roots, reclamation state, the object store's next
sequence number, youngest pack and spare pack, and the weight of the loose
texts that wait for a packing run. Documents, collections,
receipts, membership and its changes, history, search postings, and the
texts' locations, references, ages and pending deletions are index
populations; metadata are
immutable blobs. Each revision's text is a file of its own under `objects/`,
named by its digest, once it is at least the volume's bytes per inode long
and the volume's names hold 64 bytes; shorter texts, and every text on
MP64FS, are appended to the youngest pack under `packs/`. Packing later
moves old loose texts into delta packs there. A history row names its text by
digest and length, so identical texts in two documents or two revisions share
one file. Compaction copies index rows and records and leaves the texts where
they are.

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
reads as gone. A loose text goes once no revision names it. An append pack
goes whole: once every non-current revision created before its boundary is
gone and it holds dead records or claimed space past its length, the texts
something still names are copied into the spare pack, which becomes the
youngest, the pack waits in `pending` like a loose text, and a new spare
takes the space it freed. A delta pack goes as soon as none of its records is
named, with nothing to copy. Each of the
reclaim's commits is one transaction whose pages come from a pool of
reusable pages that ordinary commits leave alone, 5(2H+1)+30 pages at the
tallest tree's height H, and from pages earlier commits retired, so the
reclaim runs on a volume without a free block. A drain changes nothing a
reader sees and keeps the logical generation. Pages that commits keeping the
generation retired wait until both root slots hold the next one, so when a
batch finds no room, or no batch is left, the round publishes what lets the
slots pass every waiting page: a fence commit, preceded by an empty logical
generation when upkeep has committed since the last one. Every commit's
reclaim steps make pages a fence has passed reusable until the pool and a
step's batch are, the round's commits too, and once no batch is left the
round commits such steps alone until no page waiting is due; it answers OK
only when more pages are then reusable than the pool and than before. A
client that passes back the generation its last call reported therefore
meets CONFLICT after a full volume's round only when that round had to
publish one. The service runs a save again after each round that freed
files or pages, and answers Storage full (`LIBRARY-SERVICE-S-NO-SPACE`) once
only current revisions and live texts are left.

Packing turns old loose texts into deltas. A loose text that only kept
revisions no longer current name waits for a packing run in a candidate row of
the `age` tree, keyed after every age row by the newest creation among those
revisions and its digest, and counts at the larger of its file's bytes and the
volume's bytes per inode, since each such file takes an inode. Once the
waiting texts weigh a pack's size S (below) and the volume has S free, the
service's upkeep runs a packing run between other operations
(`LIBRARY-SERVICE-MAINTAIN`, after a compaction under way or due and before
the search merge). The run takes the oldest waiting texts until their weights
reach S and writes them, a sixteenth of S of text a step, into
`packs/tmp-0000000000000000`: document by document, newest first, each
document's newest text whole and each older one as a delta from the one
before it, or whole where the delta saves nothing, until the next record would
take the pack past S. Each text is checked against its digest as it is read,
and each delta is applied back and compared before it is written. The last
step renames the pack to its sequence number, moves the texts' `objects` rows
into it in one commit that keeps the logical generation, since no reader sees
a change, and settles, so the loose files go once that commit is durable. A
text that a revision names again while a run is under way leaves its record
dead. A restore of a delta-packed text, or a save of the same text, gives it a
file of its own again first, so a delta pack never holds a text a current
revision names, and the reclaim never copies one. A text longer than S stays
loose. Reading a delta-packed version rebuilds it from its document's newest
text in that pack, in memory sized by the versions on the way. A fault during
a run leaves at most a temporary pack, a published pack no row names, or files
a settle did not reach, which the next open's sweep removes.

### The size packs are cut at

The size S follows what the Library holds rather than the volume, and each
open sets it. By default it is a 64th of T, the bytes of the texts the
Library holds, each text once at its full length, packed or loose, which
the open's audit sums from the `objects` rows, since each row records its
text's length; it is never below a floor the volume's facts give at that
open. T counts the versions kept, not the bytes deltas store them in, so a
packing run cuts about one pack per S of old text whatever its deltas save,
and where they save much, the spare is a larger share of the bytes stored
than a 64th. The system settings may ask for a size,
`[desk.library] pack-size-bytes` in `system.toml`, 0 leaving it to the
Library; a size at least the floor is taken as it is, and one below it is
set aside for the default, which the applet shows as a warning when it
opens. A volume that keeps every text in a file of its own cuts no pack, so
the setting has nothing to size there. `LIBPA-PACK-POLICY` holds the rule
and the repository applies it after each open's audit
(`OBJS-POLICY!`).

The floor is the larger of two of the volume's facts. The first is its free
bytes over its free file entries, which bounds the count of packs: the packs
an open cuts at S or larger from the bytes free when it opens number at most
the entries free then, so on MP64FS, whose table holds 128 entries, packs
claimed whole use up those bytes no later than those entries. When few
entries remain, the floor rises toward the free bytes, so the spare and the
youngest pack can claim most of what is left. Packs that go during an open
free their bytes and one entry each, and an S smaller than those packs could
cut the freed bytes into more packs than entries; the next open's floor
counts them again. The second is twice the volume's bytes per inode, so a
full pack holds at least two loose texts' worth of bytes and a packing run
is worth the file it makes.

Old packs keep the sizes they were cut at, and every version in them stays
readable. Since S grows with the Library while they keep their sizes, the
number of packs is not steady: it grows with the logarithm of the Library's
growth, about 64 ln(T/T0) packs as its texts grow from T0 bytes to T. On
ext4 that costs a few inodes, and on MP64FS the floor still bounds the
count. The rule for a text longer than S, a pack of its own sized to it on a
volume without sparse files, and the weight that starts a packing run follow
the S of the current open.

The reserve the Library keeps for freeing space is the reclaim's page pool
and one spare pack at the current S. Each open grows the spare in place to
the larger of S and the largest append pack a drain could empty, so a drain
always has room for what it copies, and a new spare is claimed at that size.
Where the volume lacks the room, the spare keeps its size, a drain passes
over the packs larger than it, and the service's upkeep tries again to grow
it once no other step is due, answering Storage full the first time it
cannot, so the applet shows that the volume is full.

The rule gives these sizes on the image tool's volumes, whose ext4 user
volumes have 16 KiB per inode, so their floor is 32 KiB while free bytes
per free inode stay below it. On the Desk Library burrow journey's 32 MiB
MP64FS boot volume, the Library opens with 26.2 MiB and 50 of the table's
128 entries free, so its packs are cut at the floor, 549,611 bytes each,
until T/64 passes that:

| Volume | Floor | S with 1 MiB of texts | S with a large Library |
| --- | --- | --- | --- |
| 64 MiB ext4 user volume | 32 KiB | 32 KiB | 768 KiB with 48 MiB of texts |
| 1 GiB ext4 user volume | 32 KiB | 32 KiB | 12.5 MiB with 800 MiB |
| 64 GiB ext4 user volume | 32 KiB | 32 KiB | 160 MiB with 10 GiB |
| 32 MiB MP64FS boot volume in the burrow journey | 549,611 bytes | 549,611 bytes | the floor while T/64 is below it |

Cold open does not trust that embedded reclamation header by itself. Before a
nonempty workspace becomes ready, the adapter uses two caller-owned bytes per
committed page and fixed caller-owned audit work to prove both valid root-slot
snapshots: one byte records exact ownership and one independently rejects
duplicate structural traversal. Clean roots submit the application root,
reclaim state, and all twenty-one trees; an intermediate root additionally proves
its retained range and the application page its mutation began from. Only a successful audit of the
still selected generation authorizes the next transaction. The supplied map
is an operational memory budget rather than a persisted Library limit; an
undersized map reports capacity without creating a second format or bypass.
The owner runtime (`owner-runtime.f`) supplies independent 1 MiB source and
builder maps, while direct repository deployments size those maps for their authority
and can rebuild the work graph from the reported requirement.

Publication follows the neutral transaction fence: append/check records,
write/read back copy-on-write pages, write/read back the application root, then
replace the atomic root. A failed transaction leaves no new logical authority.
An uncertain publication is reconciled against the selected root before a
caller may retry.

Provisioning happens only when every reserved role is absent. Namespace/type
collisions, partial stores, unknown bootstrap identities, corrupt checked
records, and unsupported future roots fail closed rather than being adopted as
empty state. An application root of another format, older or newer, is refused
at open with `LIBRARY-SERVICE-S-FORMAT`, which the applet shows as "Library
format not readable here"; there is no migration.

## Query and service

Search is exact and case-sensitive. Titles and bodies use substring matching;
tags use whole-value equality. A durable search index narrows the scan, then
Library verifies the current authoritative title, metadata, body, lifecycle,
kind, media, and collection facts before returning a row.

The index holds each document's distinct bytes and the distinct three-byte
pieces of its title and body, padded with two zero bytes, so terms of one,
two, or more bytes all find every document that contains them. A save writes
only its document's run, the pieces it holds now and those the merged blocks
hold for it; searches read waiting runs beside the blocks, so an edit's
removed text stops matching at once. Upkeep merges the runs into the blocks,
and saves merge too once more runs wait than the index's size allows. A merge
changes nothing a search returns, so it keeps the logical generation: a
client that passes back the generation its last call reported is not refused
for upkeep that ran between its calls.

Corpus and collection pages are ordered by creation sequence and RID; history
is ordered by revision and RID. Continuations contain those semantic boundary
keys. The observed logical generation is diagnostic, not a physical cursor or
an optimistic lock, so unrelated mutations do not force page conflicts.

The semantic service exposes:

- managed create and capture import;
- exact content, metadata, lifecycle, and tombstone mutations;
- current, exact, retained, receipt, and collection reads;
- retained compare and restore;
- first/after/before corpus, collection, and history pages;
- bounded content range/stream delivery;
- inspection, mirror repair, and coherent raw export; and
- explicit begin/step/finalize/publish/mirror/cleanup compaction.

Every consequential mutation names a stable RID and expected exact state.
Caller-owned outputs are published only after complete validation, durable
reconciliation, and cleanup. Service APIs expose no VFS path, tree key, page
identifier, or storage cursor.

The Desk-hosted applet component also owns a typed capability facade over
this service, whose ten operations [library.md](library.md#public-capability-surface)
lists, from readiness status and managed-document create to a collection's
change feed. Capability handlers borrow the one live
activation owner and publish only sealed caller-owned value graphs. They do not
provision during status, discover filesystem paths, copy domain state into a
parallel catalog, or expose raw service pointers.

The scoped query/read service operations atomically verify the collection RID,
positive domain revision, and existing collection request seal before query or
membership work. Both see the collection's active text members, managed
documents and captures alike. Exact read additionally verifies member
identity, requested document revision, an active managed document or capture
of a text media type, descriptor size/digest, and UTF-8 content before
publishing any bytes. Its 65,536-byte materialization window is
the existing interaction bound; larger values retain the range/stream service
path. The capability's create request takes its members in a buffer of the
request's own length, as many as the value format's lists hold
(`CV-MAX-CONTAINER-LEN`); the request bus's 65,536-byte canonical argument
bound is the one a request reaches first, and a request past it is refused
when its arguments are sealed.

## Failure and maintenance policy

Repository inspection classifies `OK`, `ABSENT`, recognized root `FALLBACK`,
`CORRUPT`, in-memory/operation `UNCERTAIN`, and checksummed `FUTURE` evidence.
It reports each sealed physical role with exact presence, length, and digest.

Raw export revalidates an inspection seal and copies the exact evidence in
bounded chunks. Changed evidence fails without publishing a partial output.
Repair is intentionally limited to mirroring a fully validated fallback root.
It never guesses through corruption, reinterprets future bytes, adopts an
orphan suffix, resets a corpus, or fabricates domain records.

Compaction rebuilds live semantic evidence into the other data bank under
explicit budgets. Publication changes shared authority once, then mirrors it
before the retired bank can be cleaned. Failed or uncertain compaction remains
blocked until explicit abort or recovery reaches a safe state.

The Library runs compaction as upkeep. The application root counts the
segment's dead bytes: each replace leaves the document's or collection's
record it replaces, and the metadata blob that new facts or a tombstone
replace. Once the dead bytes reach the live ones and the volume has room
for what a compaction writes, its live records and at most the index as it
stands, `LIBRARY-SERVICE-MAINTAIN` starts one with budgets from those
bytes and takes one step of it each call. The holder of the store calls it
on its ticks through `LIBRARY-RUNTIME-UPKEEP` (owner-runtime.f): at each
tick while a compaction is under way or search runs wait, and otherwise
once every five seconds ([library.md](library.md)). A step that fails gives
the compaction up, and a later call starts again once one is due.

At applet initialization, the durable cold states that can be presented are
healthy/fallback, absent, corrupt, or future. `UNCERTAIN` is an operation or
in-memory compaction state, not a durable cold repository health mode; the
applet must not pretend otherwise.

## Projection and other lenses

`projection-adapter.f` exposes `org.akashic.library` resources using
`org.akashic.library.utf8-content.v1`. It receives one explicit Library
service and never consults ambient VFS or UI selection. Managed resources
support describe, snapshot, and exact replace; captures are read-only.
Archived exact locators remain readable while identity acquisition is active
current state only. Tombstoned and pruned locators keep distinct terminal
results.

Pad may become the deep-editing lens and Explorer may reveal a qualified
physical origin, but Library remains semantic owner. A Practice binding can
make a Library resource relevant without copying it or granting implicit
mutation authority. Consequential actions never mean “the selected Library
row” or “the active Pad tab.”

## Current applet surface

The executable applet browses and searches active/archived/all documents,
previews a document's whole content, creates and renames managed documents,
archives/unarchives, browses and filters collections, inspects retained
history, and pages in both directions. It reconstructs the first page and
preview from existing authority on a later activation. Corrupt and future
authority are visibly blocked and nonwritable rather than shown as an empty
corpus.

Capture import, tombstone, retained restore/compare, maintenance/raw export,
deep Pad editing, and sibling routing remain deferred UI/integration work. The
service behavior is preserved; it has not been stripped to match the small
current lens.

For implementation details, see
[`../../../../akashic/tui/applets/library/domain.md`](../../../../akashic/tui/applets/library/domain.md).
