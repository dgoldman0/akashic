<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# The feed writer (2026-12-13)

Release plan Part 6's slice P6.6 adds Atom and JSON Feed writers to
Akashic's syndication code, so that Streams' publishing connector (P6.7) can
write the site's feed.  Akashic's feed code only read feeds until now.

## What it does

`syndication/atom-writer.f` and `syndication/json-feed-writer.f` write the
models their readers read into: the Atom feed record of `ATOM-FEED-DECODE`
and the JSON Feed record of `JSON-FEED-DECODE`.  Each also has words that
build such a model from nothing in a chunk arena the caller owns, copying
every string in, since P6.7 holds posts rather than a decoded feed.  A
writer checks the whole model first, refusing as missing a required element
that is absent, as unsupported what the format or version cannot carry, and
as invalid text and values a feed cannot carry, and only then writes, so a
refusal writes nothing.  Output goes into the caller's memory with no bound
but its size: a document that does not fit answers capacity with the exact
size it needs, and a destination of that size holds it.
`docs/syndication/writers.md` gives the words, the refusals and the output
rules.

The Atom writer writes through the markup builder of `markup/xml.f`, which
had no caller and two defects: it wrote attribute values unescaped, and on
overflow it set markup's error and lost the size the document needed.  It now
escapes attribute values, writes CR as a character reference in text and
tab, line feed and CR as references in attribute values, which a reader's
end-of-line handling and attribute normalization would otherwise change,
and counts bytes past its buffer.  The Atom reader trims XML white space from
both ends of every value, so the writer writes white space at either end of
a value as character references, which keeps a title such as "  A  " whole
through Akashic's reader and any other.  The JSON Feed writer holds JSON's
builder of `utils/json.f` for the whole document.

The checks a feed needs for outside readers use shared words where they
belong: `DT-RFC3339?` and `DT-RFC3339-ANY-CASE?` in `utils/datetime.f` read
an RFC 3339 date-time, Atom's with upper-case T and Z; `URI-IRI?` and
`URI-IRI-REFERENCE?` in `net/uri.f` screen IRIs; `MTYPE-PARSE` in
`net/media-type.f` parses media types.  Building an entry clears the index
table a decode built, and `ATOM.FEED.ENTRY` and `SYN.FEED.ENTRY` now walk the
list when that table is absent, so they find a built feed's entries.

The language checker found one defect while the slice was built:
`ATOM-FEED-NEW` left three cells instead of two when given no arena.  It now
drops the arena first, and a check covers it.

## Choices

- The writers live in files of their own, so images that only read feeds
  load nothing more.
- The XML escaping is the markup builder's, repaired, rather than a second
  escaper in the syndication package; it had no other caller.
- Content in the Atom builder takes the value of its type attribute and
  gets the kind the reader would give it, so a built model cannot hold a
  kind and type the reader would not produce.
- A version 1 JSON Feed carries one author, the singular `author` its
  format has; more is refused as unsupported rather than written as the 1.1
  array under a version 1 header.
- Dates in JSON Feed take T and Z of either case, as RFC 3339's grammar
  does, while Atom takes upper case only, as RFC 4287 asks.

## Checks

Slot 1 held another session's closing run, so the suites ran under plain
pytest in slot 2.

| Check | Result |
|---|---|
| `test_syndication_writer.py`, the new suite on the native runtime | 74 passed in about 1 s |
| The same suite with white space at a value's start written plainly, and again with tab and line feed in attribute values written plainly | failed in the built-feed check and the markup builder check, as it should; both files restored |
| `test_datetime.py`, with 29 RFC 3339 cases | 3 passed |
| `test_streams_recorded_feeds.py`, `test_parser_paths.py`, `test_streams_feed_connector.py`: the readers, the markup reader and Streams' feed connector over the changed accessors | 14 passed in 259.7 s |
| The source rules: line delimiters, the line bound, check mode, private words, the functional baseline, the checker ratchet, persistence boundaries | passed |
| The new suite, `test_datetime.py`, `test_language_checker_ratchet.py` and `test_refactor_inventory.py` together on the final tree | 96 passed in 43.9 s |

The recorded feeds of `fixtures/syndication/` each decode, write, decode
again to a model equal field by field to the first, and write again to the
same bytes; Python's XML and JSON readers find every value the recording
holds in the written document.  Feeds built from nothing, with every field
and every kind of content, give back exact strings to both readers: markup
characters, quotes, CR, tab and line feed in text and attributes, white
space at either end of a value, `]]>`, controls and NUL in JSON, and text
beyond the Basic Multilingual Plane.  Each refusal the writers document has
a case that writes nothing, and a destination one byte short of a document
answers capacity with the document's exact size.

The refactor inventory gains the two writers and their nine requires: 798
modules and 2,993 edges on the slice's first base, 799 and 3,003 on main
b731ac597, where it landed.  The language checker counts 163 definitions more,
every one inferred and matching its comment, and no count of its findings
moves.

## Closing checks

The slice shares P6.8's closing run, recorded in that slice's evidence
note, `web-listener-20261213.md`: runs 20261213-232720.546-d623 and
20261214-010710.184-3d1f, in which `test_syndication_writer.py` passed in
1.0 s and every reader and markup suite the slice reaches passed.
