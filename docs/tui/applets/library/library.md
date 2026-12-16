<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Library applet

Library is a single-instance Desk lens over the applet-owned semantic service.
It owns activation-local view and working state, not a second catalog or
storage implementation. It works through an owner runtime of the store
(below), whose repository lays out its own files in the home's folder; the
lens names none of them and never uses a selected row as ambient mutation
authority.

## The store and its owners

`owner-runtime.f` holds the persistence graph one owner of Library's store
works through, in one block of extended memory: the page caches, the
repository's guards, the repository and its work, the service and its work,
and the repository's buffers and cold-open audit maps.
`LIBRARY-RUNTIME-OPEN ( home runtime -- status )` binds the home's folder,
makes the graph and loads the store, answering ABSENT when the home holds
none yet; `LIBRARY-RUNTIME-MAKE` provisions and bootstraps an absent store;
`LIBRARY-RUNTIME-LOAD` loads it again; `LIBRARY-RUNTIME-CLOSE` closes it. A
read-only home's store reads and refuses every change.

`LIBRARY-RUNTIME-UPKEEP ( runtime -- status )` takes the store's upkeep as
the tick of whoever holds the store calls it: one step at each tick while a
compaction is under way or search runs wait to be merged, and otherwise one
look every `LIBRARY-UPKEEP-LOOK-MS` milliseconds, five seconds, and at the
first call. A look runs the service's checks, each of which validates the
store first, about twenty million cycles in all; at each of Desk's 50 ms
ticks that would keep the machine from ever idling. A packing step can find
nothing it may pack yet, as on a volume without a pack's room, so packing
takes a step at each look. A step the store refuses waits for the next look.

Three owners open one. Library's resident (`resident.f`) runs while Desk
runs when the Practice's manifest names Library: it opens the store over
the home of Library's stores, publishes the documents' owner, takes the
store's upkeep on Desk's ticks through `LIBRARY-RUNTIME-UPKEEP`, and lends
its runtime to Library's own lens
as `org.akashic.library.runtime`. The lens then works through the lent
runtime and neither opens, publishes nor closes it, so the store's files
have one owner at a time; without a resident, the lens opens a runtime of
its own and publishes the owner itself while it runs. Library's realize
word (`realize.f`) opens one in a Practice's enrollment boot.

Each call into the store checks the repository's whole structure once, at
its start, about 1.7 million cycles: every service operation, every
accessor, an upkeep look, a capability call and the realize word's work over
the store it opened each run as one call, between
`LIBRARY-REPOSITORY-CALL-BEGIN` and `LIBRARY-REPOSITORY-CALL-END`, and the
checks the words within it make answer from that one through a few cells of
the repository and its work. Calls
nest, the inner one taking the outer one's check, and the next call checks
again, so a structure damaged between two calls is refused at the second's
start. An operation that changes the structure itself, the store's load,
provisioning and bootstrap, compaction and the read-only mark, makes the
next check within its call whole again; what the store's status refuses, a
blocked, corrupt, uncertain or unreadable store, every operation still reads
as it starts. `LIBRARY-REPOSITORY-CHECKS` counts the whole checks; an idle
upkeep look costs about 3.7 million cycles.

## A Practice's collections

A Practice may bind a Library collection, a resource of the owner
`org.akashic.library` that `org.akashic.library.applet` realizes when the
Practice is enrolled: a collection titled with the binding's label, made in
the home of Library's stores with captures of the files its seed imports
([practice-realize.md](../../../runtime/practice-realize.md#library)).

The owner's publication names Library's describe word (`describe.f`), which
answers a collection's exact state: an exact locator of the collection
with its domain revision and its request seal as a semantic-state digest,
under the state contract `org.akashic.library.collection-seal.v1`. Desk's
authority service asks it for a bound collection when an operation's scope
carries the collection's exact state, as `library.document.query` and
`library.document.read` take it, so the Agent's gateway fills the
collection, its revision and its seal for the run
([practice-policy.md](../../../runtime/practice-policy.md)). With Library's
resident running, the owner, and so the describe word, is there while
Library's lens is closed.

## Implemented lens

The default Active view presents one bounded semantic page and a local
selection. The user can:

- reload authoritative state and page forward or backward;
- browse Active, Archived, or All documents;
- run exact, case-sensitive title/body/tag search or clear it;
- list collections and filter the corpus by an exact collection RID;
- create a managed text document and rename its title;
- archive or unarchive it; and
- inspect its retained content-revision history.

Selection, search text, filters, keyset continuation, preview offset, and
history position are lens state. A mutation copies the selected summary's
stable RID and exact domain revision into a service request. Pages carry
semantic creation/revision keys rather than persistence cursors, so unrelated
mutations do not invalidate navigation.

Preview shows the whole content: the controller has the service deliver it
into a block of its size, wiped and freed when the selection changes or
Library closes, and content memory cannot hold is refused as "Working
capacity reached". This applet is not a deep editor.

## Creation, reopen, and blocked state

A create becomes a complete prepared request with its generated operation key
before provisioning or dispatch. `Retry Pending Create` resubmits that exact
request. It neither rebuilds a request from changed prompts nor treats equal
content as equal identity. Closing Library would lose a pending create's
operation key, so the close asks first in a confirm dialog whose default is
Cancel; Discard abandons the create and closes.

Initialization opens the existing repository before considering first-use
provisioning. A later applet activation reconstructs its first page, selection,
exact target revision, and preview from durable Library authority. Corrupt or
checksummed-future authority remains visibly blocked and nonwritable; it is not
presented as an empty new corpus. `UNCERTAIN` is an operation/cleanup result or
in-memory compaction state, not a durable cold-open mode. Reload is an explicit
authoritative refresh and never implicitly retries a pending mutation.

The source-defined bootstrap ID makes development activations address the same
prototype corpus. It is not a user, account, synchronization, or migration
identity. The current prototype has one storage layout and no compatibility or
legacy reader.

## Public capability surface

The live `org.akashic.library.applet` component owns ten typed
capabilities: status, managed-document create, collection create, exact
collection-scoped document query, exact collection-scoped document read,
collection open, the collection-scoped page of documents' destinations
and deliveries, the record of a delivery, a collection's exact state, and
a collection's change feed.
They execute over the service and repository of whoever holds the store: the
lens, or Library's resident while the Practice runs it, which answers them
itself with the lens closed
([resident.md](../../../runtime/resident.md#librarys-resident)). There is no
headless duplicate Library, capability-only catalog, raw service-pointer
escape, or ambient selected-row authority.

A create may name the collection the document goes into, and its lineage:
the exact versions of Library documents it derives from, each as a
document's resource, domain revision and content digest, the fields
library.document.read answers, in the form
[exact-version.md](../../../interop/exact-version.md) defines; its
capability carries `CAP-F-LINEAGE`, so an Agent's run fills the lineage
from the reads its content cites ([citations.md](../agent/citations.md)). Library checks that it holds each cited
version, current or retained, records each as a derived-from fact holding
the version's exact locator under Library's projection contract, and adds
the document to the collection after creating it
(`LIBRARY-SERVICE-ADD-COLLECTION-MEMBER`, which reads the collection's
member set and replaces it at the revision it read, as one owner). A
collection Library does not hold, a version it does not hold and a version
named twice are refused before anything is written; the same invocation
again adds a document its first call left outside the collection, and
otherwise changes nothing. A scope on the collection operand narrows an
Agent's creates to a bound collection, and fills it when the scope binds
one. A create into a collection answers, beside the document's receipt, the
collection's domain revision once the document has joined it and its
request seal, which joining keeps, under `collection_domain_revision` and
`request_digest`, the keys a collection-scoped query or read takes; a run
whose own create committed reads the collection next at that state
([capability-facet.md](../../../interop/capability-facet.md#a-runs-own-writes)).

A create may also name the destination the document is written for:
`destination`, the name of a destination's profile, 1 to 128 bytes of
UTF-8, such as `org.akashic.streams/bluesky.post`.  Library keeps it as the
document's one destination fact, after its lineage, so an applet that opens
the document again finds the rules it was written under from the
destination's owner, which keeps the profile.  Streams' New post creates
its drafts this way.

`library.document.facts` reads one exact collection-scoped page of
documents, taking the query's operands, and gives each document's
resource, domain revision and title, the destination it is written for or
null, and its deliveries.  A delivery is one exact version of the document
that a destination took, or may have taken: the version's domain revision
and content digest, the destination owner's attempt, its outcome,
`delivered` or `uncertain`, the destination's name, and the receipt's URI
and content identifier, empty for an uncertain one.
`library.document.record-delivery` records one: it names the version, the
attempt, the outcome, the destination and the receipt.  Library checks
that it holds the version, current or retained, where a version no newer
than the document whose bytes are the current ones counts as held, since a
recorded delivery itself moves the domain revision and keeps the content;
it adds the delivery to the document's facts in their canonical order as
the document's next domain revision, and the same delivery again changes
nothing.  A delivered one needs a receipt URI, and an uncertain one has no
receipt.  `library.collection.describe` answers a collection's domain
revision, request seal and title, the exact state a collection-scoped
query takes.

`library.collection.changes` is a collection's change feed, by the
change-feed contract ([change-feed.md](../../../interop/change-feed.md)),
which a Practice's script follows ([script-runner.md](../../../runtime/script-runner.md)).
Each member added to the collection or removed from it is a change of the
kind `added` or `removed`, numbered from 1 in the order the changes
committed, and a change's number is its cursor `at`. Its request names the
collection under `collection`, which a scope over a bound collection
fills, and the contract's `after`, `limit` and `wait`; Library reads a
cursor as a whole number, null as 0, and refuses a string or a number past
the collection's last change. A change gives the member's exact locator and
domain revision when it changed under `resource` and `domain_revision`, the
keys a read takes, its content digest then under `content_digest`, and the
collection's domain revision with the change under
`collection_domain_revision`. An answer holds at most 32 changes, the
query's page, and Library keeps every change, so `gap` is always false. A
request that waits while nothing follows its cursor is held: Library
answers it `CBUS-S-ACCEPTED`, and whoever answered it, the resident or the
lens, keeps it in its capability work and looks at it again only once the
store's logical generation has moved on, so a held request costs a tick
one read of a cell while nothing commits (`LIBRARY-FEEDS-TICK`). It
completes once a change follows its cursor, as cancelled when its asker
cancels it, which the tick also looks for, and as cancelled when its
holder closes (`LIBRARY-FEEDS-CLOSE`). Library declares no intent for it:
a script reaches it under its Practice's rows.

Another applet reaches Library's status, create, the facts page, the
record of a delivery and a collection's description through Desk: Library
declares each as an intent of the operation's own id, by its owner and no
kind, so Desk routes the request to Library's lens or, with the lens closed,
to Library's resident, and opens no lens for it. Streams' New post reads
the status for the generation its create names.

Collection open is Library's `resource.open`, which declares the owner
`org.akashic.library` and the kind `collection`, so Desk sends it a
qualified locator of Library's and nothing else
([intent.md](../../../interop/intent.md#the-selector-a-requests-locator-gives)).
It shows the collection in the lens as choosing it among the collections
does: every document of every state, filtered to it. A lens row of the
Practice's manifest that names a collection binding therefore opens Library
on that collection, however the lens opens.

Status does not provision an absent Library. The two creates derive resource
and operation identities independently from the invocation, preserve Library's
logical-generation and domain-revision rules, and distinguish a fresh write
from exact no-effect replay. Query and read verify the supplied collection RID,
current collection revision, existing request seal, and membership inside the
Library owner before publishing a result. They see every active text member
of the collection, managed documents and captures alike, a PDF's text
capture included, so a Practice's corpus of captured sources can be read:
a capture's one content revision reads as a managed document's current
one. A read answers the version it read with its title, and carries
`CAP-F-EXACT-READ`: its result names an exact version and gives its text,
which an Agent's run can cite ([citations.md](../agent/citations.md)).
They are suitable for a separately attenuated read-only projection; they
are not automatically exposed to an ordinary Agent facet.

Each operation states the largest result it answers, in bytes of compact
JSON (`CAP.MAX-RESULT`): 56 for status, 490 for a document create's receipt
with the collection's state, 270 for a collection create's, 4 for
collection open's `null`, 144 for a recorded delivery's document and
revision, 636 for a collection's state with its title of 64 bytes, each
escaped as far as JSON escapes a byte, and 10,350 for a page of 32
changes, each at most 320 bytes, a removal whose numbers have 19 digits,
with every locator at its longest; query, read and the facts page state no
bound of their own.

Capability create accepts managed text of any length the value format and
the request bus's 65,536-byte canonical arguments carry; a request past that
bound is refused when its arguments are sealed. Capability read materializes
up to the existing 65,536-byte Library content window, the bound the
library-read-v1 profile publishes, and returns precise output-capacity
failure above it. Larger Library values remain available through the
service's bounded range/stream interfaces; neither capability bound limits
durable corpus population or removes those service operations.

## Commands

| Key | Action |
| --- | --- |
| Ctrl+R | Reload authoritative Library state |
| Ctrl+F | Search the current corpus scope |
| Ctrl+Shift+F | Clear search and restart at the first page |
| Ctrl+N | Create a managed document |
| Ctrl+Shift+R | Retry the exact pending create request |
| F2 | Rename the selected record's title |
| Ctrl+G | Schedule an Agent run that reads the selected document's exact version |
| Ctrl+H | Inspect retained content history for the selected managed document |
| Backspace | Return from History or Collections |
| Page Up / Page Down | Move to the previous or next bounded page |
| Shift+Up / Shift+Down | Scroll the selected item's content preview |
| Ctrl+Q | Quit the executable lens |

Active/Archived/All, Collections, Archive/Unarchive, and About are also
available from the menu bar.

## Scheduled Agent runs

Inside Desk, whoever holds Library's store publishes its documents' owner,
`org.akashic.library`, in Desk's
[resource owner directory](../../../interop/resource-owners.md)
(`owner-publish.f`): Library's resident while Desk runs, when the Practice
names it, or else the live lens each time its service opens, whether or not
its store exists yet, so a store its first document makes is reachable at
once. The owner is a projection root over that service, reached through
Desk's root Context, registries and request bus, whose attach word is
`LIBRARY-PROJECTION-ATTACH` and whose describe word is `LIBRARY-DESCRIBE`.
The publisher withdraws the owner, and closes the root, before its service
closes; a root that still holds a document is kept rather than freed under
it. Outside Desk, or when Desk does not lend those services, nothing is
published.

Ctrl+G (Document, Schedule Agent Run) sends the selected document's exact
version, the one its preview read, to Daybook through Desk as the intent
`agent-run.schedule`. Its locator names the owner, the document, its domain
revision and content digest, and the projection
`org.akashic.library.utf8-content.v1`. Daybook then begins a scheduled
Agent run that reads that version. When the run starts, Desk's broker
attaches the document through Library's owner, starting Library minimized
when no one publishes it, and lets it go once the run has read it.

## Deferred UI and integration

The service already owns capture import, tombstones, retained restore/compare,
inspection, mirror repair, coherent raw export, and bounded compaction. The
current lens does not expose those operations. Pad/projection routing, Explorer
reveal, Streams collection, Library's own `resource.open` on a collection,
multi-library selection, and multiple concurrent applet instances also
remain separate work.

Search remains exact and case-sensitive; there is no normalization, semantic
ranking, OCR, embedding search, or unbounded result materialization. Pressure
to bypass the service or duplicate durable state is a backend-contract issue,
not permission for a UI-only workaround.

See [`domain.md`](domain.md) for the ownership, storage, scale, and failure
boundaries.
