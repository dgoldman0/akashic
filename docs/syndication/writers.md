<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Atom and JSON Feed writers

`syndication/atom-writer.f` and `syndication/json-feed-writer.f` write
feeds.  Each writes the model its format's reader reads into: the Atom
writer the feed record `ATOM-FEED-DECODE` fills (`syndication/atom.f`), the
JSON Feed writer the record `JSON-FEED-DECODE` fills
(`syndication/model.f`).  A feed either writer produces reads back through
Akashic's own reader to the model it was written from, field for field, and
parses in any XML or JSON reader.  Streams' publishing connector, not yet
built (release plan Part 6, P6.7), is to write the site's feed with them.

```forth
REQUIRE syndication/atom-writer.f
REQUIRE syndication/json-feed-writer.f
```

`PROVIDED akashic-atom-writer` and `PROVIDED akashic-json-feed-writer`.

## Building a model

A caller that holds no decoded feed builds one.  `ATOM-FEED-NEW ( arena --
feed status )` and `JSON-FEED-NEW ( version arena -- feed status )` carve an
empty feed record from a chunk arena (`utils/chunk-arena.f`) the caller
owns, and name that arena in `SYN-ARENA` as a decode does.  Every word below
copies its text into that arena, so the model borrows nothing from the
caller, and a record a word adds starts zeroed, its texts and lists empty.
Past the arena's budget a word answers `SYN-S-CAPACITY`.  Building, like
decoding, is non-reentrant: build one model at a time.

Atom words, each answering a status unless shown otherwise:

| Record | Words |
|---|---|
| feed | `ATOM-FEED-ID!` `ATOM-FEED-UPDATED!` `ATOM-FEED-LANG!` `( a u feed )`; `ATOM-FEED-TITLE!` `ATOM-FEED-SUBTITLE!` `ATOM-FEED-RIGHTS!` `( a u kind feed )`; `ATOM-FEED-AUTHOR+` `ATOM-FEED-LINK+` `ATOM-FEED-CATEGORY+` `ATOM-FEED-ENTRY+` `( feed -- record status )` |
| entry | `ATOM-ENTRY-ID!` `ATOM-ENTRY-UPDATED!` `ATOM-ENTRY-PUBLISHED!` `( a u entry )`; `ATOM-ENTRY-TITLE!` `ATOM-ENTRY-SUMMARY!` `( a u kind entry )`; `ATOM-ENTRY-CONTENT!` `( a u type-a type-u entry )`; `ATOM-ENTRY-CONTENT-SRC!` `( src-a src-u type-a type-u entry )`; `ATOM-ENTRY-AUTHOR+` `ATOM-ENTRY-LINK+` `ATOM-ENTRY-CATEGORY+` `( entry -- record status )` |
| person | `ATOM-PERSON-NAME!` `ATOM-PERSON-EMAIL!` `ATOM-PERSON-URI!` |
| link | `ATOM-LINK-REL!` `ATOM-LINK-HREF!` `ATOM-LINK-TYPE!` `ATOM-LINK-HREFLANG!` `ATOM-LINK-TITLE!` `ATOM-LINK-LENGTH!` |
| category | `ATOM-CATEGORY-TERM!` `ATOM-CATEGORY-SCHEME!` `ATOM-CATEGORY-LABEL!` |

A text construct's kind is `ATOM-TEXT-TEXT` or `ATOM-TEXT-HTML`.
`ATOM-ENTRY-CONTENT!` takes the content's text and the value of its `type`
attribute, empty for none, and gives the content the kind the reader would:
text for no type or `text`, HTML for `html`, XHTML for `xhtml` (which the
writer refuses, as the reader does), and media for any media type.  A link a
builder adds starts with `rel` `alternate`, which is what the reader records
for a link that names no rel.

JSON Feed words:

| Record | Words |
|---|---|
| feed | `SYN-FEED-TITLE!` `SYN-FEED-HOME-URL!` `SYN-FEED-FEED-URL!` `SYN-FEED-NEXT-URL!` `SYN-FEED-DESCRIPTION!` `( a u feed )`; `SYN-FEED-AUTHOR+` `SYN-FEED-ENTRY+` `( feed -- record status )` |
| item | `SYN-ENTRY-ID!` `SYN-ENTRY-URL!` `SYN-ENTRY-TITLE!` `SYN-ENTRY-SUMMARY!` `SYN-ENTRY-PUBLISHED!` `SYN-ENTRY-MODIFIED!` `SYN-ENTRY-CONTENT-TEXT!` `SYN-ENTRY-CONTENT-HTML!` `SYN-ENTRY-TAG+` `( a u item )`; `SYN-ENTRY-AUTHOR+` `SYN-ENTRY-ATTACHMENT+` `( item -- record status )` |
| author | `SYN-AUTHOR-NAME!` `SYN-AUTHOR-URL!` `SYN-AUTHOR-AVATAR!` |
| attachment | `SYN-ATTACHMENT-URL!` `SYN-ATTACHMENT-MIME!` `SYN-ATTACHMENT-TITLE!` `SYN-ATTACHMENT-DURATION!`; `SYN-ATTACHMENT-BYTES! ( n attachment -- )` |

A version is `SYN-VERSION-JSON-FEED-1` or `SYN-VERSION-JSON-FEED-1_1`.  The
content words name their representation in the item's `CONTENT-REP`, as the
decoder does for the field it read, and the size and duration words set the
attachment's flags.  A duration is the text of a JSON number, such as `1800`
or `92.5`, kept exactly.

Adding an entry clears the index table a decode built, and
`ATOM.FEED.ENTRY` and `SYN.FEED.ENTRY` then walk the entry list, so they
find entries a builder added.

## Writing

`ATOM-FEED-ENCODE ( feed dest-a dest-u -- count status )` and
`JSON-FEED-ENCODE ( feed dest-a dest-u -- count status )` write a feed into
the caller's memory, bounded by nothing but its size.  `SYN-S-OK` gives the
bytes written.  `SYN-S-CAPACITY` gives the bytes the whole document needs,
and the destination then holds its first bytes; a destination of `0 0`
measures a document, and a destination of the measured size holds it.  Any
other status refuses the model with a count of zero and writes nothing,
since each writer checks the whole model before it writes a byte.  The
destination must lie apart from the model's arena.

The Atom writer writes through the markup builder (`markup/xml.f`), which
escapes markup characters, writes CR as `&#13;`, and writes tab, line feed
and CR in attribute values as references.  White space at either end of a
value goes as character references too, because the Atom reader trims the
ends of every value it reads.  The document opens with an XML declaration
naming UTF-8, and every element stands on a line of its own.

The JSON Feed writer holds JSON's builder (`utils/json.f`) for the whole
document and writes compact JSON.  A string may hold any Unicode text,
controls and NUL included, which the builder escapes.  Version 1 writes the
singular `author` its format has, so a version 1 feed or item carries one
author; version 1.1 writes the `authors` array.

## What a feed cannot carry

The Atom writer refuses, before writing:

| Status | Cause |
|---|---|
| `SYN-S-MISSING` | a feed's or entry's id, title or updated; an author for the feed or else for every entry; an entry's content or else an alternate link; the summary RFC 4287 asks of content out of line or in Base64 |
| `SYN-S-UNSUPPORTED` | XHTML text or content |
| `SYN-S-INVALID` | text that is not UTF-8 or holds a character XML 1.0 does not allow; an id that is not an absolute IRI; a date that is not an RFC 3339 date-time with upper-case T and Z; a link, URI or source that is no IRI reference; a rel that is neither a name nor an IRI; a type that is no media type, or is composite; a language that is no language tag; a length that is no number; an e-mail address with no `@`; content whose type and kind disagree, binary content not in Base64, or text beside a source; two entries with one id; two alternate links with one type and language; a kind the model does not define |

The JSON Feed writer refuses:

| Status | Cause |
|---|---|
| `SYN-S-MISSING` | an item's id or content; an attachment's url or mime_type |
| `SYN-S-UNSUPPORTED` | a version other than 1 and 1.1; more than one author on a version 1 feed or item |
| `SYN-S-INVALID` | text that is not UTF-8; a URL that is no IRI reference; a date that is not an RFC 3339 date-time (T and Z of either case); a mime_type that is no media type; an author with neither name, url nor avatar; a size below zero; a duration that is no non-negative JSON number standing alone; content or attachment fields their flags do not name; a feed_url equal to next_url; two items with one id |

Dates go through `DT-RFC3339?` and `DT-RFC3339-ANY-CASE?`
(`utils/datetime.f`), IRIs through `URI-IRI?` and `URI-IRI-REFERENCE?`
(`net/uri.f`), and media types through `MTYPE-PARSE` (`net/media-type.f`).
These are syntax checks: an IRI's authority and path are not parsed, and a
second of 60 passes as RFC 3339 allows it for a leap second.

## State

Each writer keeps module state, as the decoders do, and is non-reentrant:
write on one context.  After writing, the markup builder's output names no
buffer and JSON's builder writes to the console again, so neither keeps a
pointer into the caller's memory.

## Qualification

`local_testing/test_syndication_writer.py` runs on the native runtime.  The
recorded feeds of `local_testing/fixtures/syndication/` decode, write,
decode again to a model equal field by field to the first, and write again
to the same bytes, and Python's XML and JSON readers find every recorded
value in the written document.  Feeds built from nothing, with every field
and kind of content and strings that need escaping, give back their exact
strings to both readers.  Each refusal above has a case that writes
nothing, and a destination one byte short answers capacity with the exact
size.
