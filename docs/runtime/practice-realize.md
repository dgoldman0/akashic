<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Realizing a bound resource

A Practice may bind a resource of an owner: a Library collection, a Streams
feed source, Daybook's document ([practice-binding.md](practice-binding.md)). The
resource must exist in the owner's own store, with what the Practice starts
it with, before anything uses it, and only the owner's code writes that
store. So when a Practice is enrolled, and when an update adds the binding,
enrollment asks the owner to realize it: to make or find the resource and to
answer the qualified locator the binding record keeps
([qualified locators](../interop/qualified-locator.md)).
`akashic/runtime/practice-realize.f` is the contract between them.

## The registry

An owner's package holds a realize module, `<package>/realize.f`, which
registers the component's realize word when it loads:

```forth
: _DBZ-COMPONENT$  ( -- a u )  S" org.akashic.daybook" ;
_DBZ-COMPONENT$ ' DAYBOOK-REALIZE PREALIZE-REGISTER
```

`PREALIZE-REGISTER ( component-a component-u xt -- )` borrows the
component's id for good, so the owner passes a string its own definition
holds. `PREALIZE-FIND ( component-a component-u -- xt | 0 )` answers the word
registered last for a component. Enrollment names no owner: it finds the
word through the component a binding names, and refuses a binding whose
component registered none. The image tool puts the realize module of each
package whose main module an image holds, the module named after the
package's folder such as `tui/applets/library/library.f`, into that image's
enrollment boot (`realize_modules` in `toolchain/image/enroll.py`), without
reading the Practice's description; the image itself does not load it. An
image that holds only another module of a package, as the Desktop holds
Library's pack size setting for Desk, holds none of the package's work, so
its enrollment boot does without the package's realize module. An image
that names a realize module itself, as a check of an owner's realization
may, brings it too.

## The request

A realize word takes a request, `( request -- status )`, of `PRQ-SIZE`
bytes:

| Field | What it holds |
|---|---|
| `PRQ.ID` | the address of the Practice's identity, `RID-SIZE` bytes |
| `PRQ.STORE` | the place set of the component's stores, as an activation's `PACT-STORE-PLACES` gives it (`PACT-STORE-SET`); `PRQ-HOME` is its home, where the owner keeps its store |
| `PRQ-NAME$`, `PRQ-LABEL$` | the binding's name and the label a person reads |
| `PRQ-OWNER$` | the owner the binding names |
| `PRQ.RECORD`, `PRQ.INDEX` | the binding record enrollment checks and the binding's index among its resources; `PRQ-ROLE? ( role-a role-u request -- flag )` says whether the Practice gives the binding a role |
| `PRQ.IMPORT`, `PRQ-PATH$` | the place and the path in it that the binding's seed imports, or 0 and an empty path |
| `PRQ-URL$` | the URL the binding's seed names, its `url` key, or an empty string |
| `PRQ.LOCATOR` | `QLOC-SIZE` bytes the owner fills with its answer |
| `PRQ-WHY!`, `PRQ-WHY$` | what a refusal says, a string that outlives the call |

The strings are enrollment's, lent for the call. The word makes or finds the
resource under the owner's own identity rule, adds what the seed gives when
it makes the resource, and fills the locator; or it answers a status. An
owner refuses a seed it does not take: Daybook's and Library's take a file,
Streams' a URL. An owner that realizes more than one kind of resource tells
them apart by the roles the Practice gives the binding, as Streams tells a
destination from a feed.

- `PREALIZE-S-OK`, with the locator filled;
- `PREALIZE-S-REFUSED`, with what it says set through `PRQ-WHY!`;
- `PREALIZE-S-IO`, when its store could not be written;
- `PREALIZE-S-NOMEM`.

Enrollment refuses an answer that is not a valid locator of the binding's
owner, and names the binding in its outcome line for every refusal, the
owner's reason after it. A seed runs once: at enrollment, or at the update
that adds the binding; an update keeps the locator of a binding the
Practice holds and does not ask its owner again
([practice-enroll.md](practice-enroll.md)).

## Daybook

`akashic/tui/applets/daybook/realize.f` realizes Daybook's document, the
owner `org.akashic.daybook` of the component `org.akashic.daybook`. The
document is the one Daybook's resident opens inside Desk: its identity is
the SHA3-256 of the Practice's identity and `org.akashic.resource.daybook`
(`DAYBOOK-DOCUMENT-RID`), and it lives in the file `SDOC-PATH$`,
`/daybook.md`, of the home of Daybook's stores
(`akashic/tui/applets/daybook/document-name.f`, which the resident, the
owner and the realize word share). A seed that imports a file gives the
document its first content, a sample day for one, written through a checked
replacement as the owner writes it, when the home holds no document yet; a
document already there is the person's and stays. The seed's file must be
UTF-8 text of at most `SDOC-MAX-BYTES`, 32,768 bytes, as the owner's own
replacement requires. The answer is the document's identity locator.

## Streams

`akashic/tui/applets/streams/realize.f` realizes a feed source, the owner
`org.akashic.streams` of the component `org.akashic.streams`, for a binding
whose seed is the feed's URL. The source is one of the feed sources in the
sources' store of the home of Streams' stores
([feed-sources.md](../tui/applets/streams/feed-sources.md)), under a
connector id drawn from the Practice's identity and the binding's name
(`STREAMS-BOUND-SOURCE-ID`: the SHA3-256 of the identity, the tag
`org.akashic.streams.bound-source` and the name), so each feed is a binding
of its own and the binding finds the same source every time. A new source
takes the URL and the binding's label, and does not refresh as Streams
opens until the person says so; a source already there is the person's and
stays as it is. The word refuses a binding without a URL, a seed that
imports a file, and a URL the HTTP resource does not take. The answer is
the source's identity locator, whose identity is the connector id Streams'
connector resources name.

A binding that takes the role `destination` and has no seed is Streams'
Bluesky destination, the signed-in account's posting connector
([post-destination.md](../tui/applets/streams/post-destination.md)), unless it
also takes the role `website`. Its records are written once an account posts,
so the word writes nothing and answers the destination's identity locator,
whose identity (`SPDEST-DESTINATION-ID`,
`akashic/tui/applets/streams/bluesky-destination.f`) is the same in every
Practice; it refuses a seed for a destination.

A binding that takes the role `website` (typically alongside `destination`) and
has no seed is Streams' static-site publishing destination
([site-publish.md](../tui/applets/streams/site-publish.md)). The word writes
nothing and answers its identity locator (`SWDEST-DESTINATION-ID`,
`akashic/tui/applets/streams/site-destination.f`), refusing any seed.

## Library

`akashic/tui/applets/library/realize.f` realizes a collection, the owner
`org.akashic.library` of the component `org.akashic.library.applet`. It
opens Library's store in the home of Library's stores
([owner-runtime.f](../tui/applets/library/library.md#the-store-and-its-owners)),
making the store when the home holds none, and looks for the collection
whose identity is drawn from the Practice's identity and the binding's
name. When there is none, it makes it, titled with the binding's label, at
most a collection title's 64 bytes, with what the seed imports as its
members: the file the seed's locator names, or the files directly in the
folder it names, in the order of their names. Each becomes a capture made
through Library's own import, titled with the file's name, Markdown for a
`.md` file, CSV for a `.csv` file and plain text otherwise, whose origin is
the file as `/<place>/<path>`; a file must be UTF-8 text. A PDF, a file that
starts `%PDF-` ([kind.md](../media/kind.md)), becomes a capture of its text
instead, read by Akashic's PDF reader with each page's start a line
`[page LABEL]` ([document-text.md](../media/document-text.md)): plain text
whose origin is the PDF file, flagged as the file's text, with the file's
size and digest. A citation can then name an exact capture revision and a
page, while the PDF stays in its place, where File Explorer previews it. A
PDF that needs a password, or that the reader cannot read, is refused, each
with why. A capture's
identity is drawn from the binding and the file's path, so an enrollment
that stopped part of the way finds the captures it made. A collection
already there is the person's and stays as it is. The word refuses a URL
seed. The answer is the collection's identity locator; Library's describe
word answers the collection's exact state when a scope needs it. Once the
store is open, the word's work over it, the store's close included, is one
call over Library's repository
([library.md](../tui/applets/library/library.md#the-store-and-its-owners)):
the repository's whole structure is checked once for it, and every check
after that answers from the one.

## Qualification

`local_testing/test_practice_enroll.py` registers a test owner and checks
enrollment's side: the order (places, then owners, then records), the
request an owner gets, refusals named by their binding, and the update's
comparison. `local_testing/test_daybook_realize.py` checks Daybook's word.
`local_testing/test_image_configuration.py` builds a configuration whose
Practice binds Daybook's document with a seed imported from a folder of the
user volume, and reads the document the realize word wrote.
`local_testing/test_streams_realize.py` checks Streams' word and
`local_testing/test_library_realize.py` Library's, with Library's describe
word; `local_testing/test_desk_scoped_authority.py` enrolls a Practice that
binds both and compiles scopes over them inside Desk.
