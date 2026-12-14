# Exact Bluesky text-record encoder

`akashic/atproto/bluesky-text-record.f` is the state-free record adapter for a
plain-text `app.bsky.feed.post`, with the text's links and tags as rich-text
facets. It emits exactly, without optional whitespace or extra members:

```json
{"$type":"app.bsky.feed.post","text":"...","facets":[...],"createdAt":"..."}
```

The `facets` member appears only when the text has a link or a tag. Each
facet follows `app.bsky.richtext.facet`: an index of UTF-8 byte offsets,
`byteStart` and `byteEnd`, and one feature.

- A **link** is a run of non-blank bytes (blank: space, tab, line feed,
  carriage return) that begins `https://` or `http://` at the text's start,
  after a blank, or after an opening parenthesis, less the punctuation that
  ends a sentence after it (`.,;:!?"')]}`). Its feature,
  `app.bsky.richtext.facet#link`, names the run as its `uri`.
- A **tag** is `#` at the text's start or after a blank, then a run of
  non-blank bytes less that punctuation, not all digits and at most 64
  scalars (the lexicon's 64 graphemes, which a scalar count never exceeds).
  Its feature, `app.bsky.richtext.facet#tag`, names the run without the `#`.

A tag inside a link is part of the link. Mentions are not made here: a
mention names the DID its handle resolves to, which only a lookup over the
network gives.

The output is ready to be passed as the record object to the caller-owned
`create-record-codec.f` / `create-record.f` composition. Record-key generation,
authenticated XRPC, credentials, transport, persistence, embeds, and
moderation remain separate owners.

## API

```forth
BSKY-TEXT-RECORD-MEASURE
  ( text-a text-u workspace -- written status )

BSKY-TEXT-RECORD-MAX
  ( text-u -- bytes )

BSKY-TEXT-RECORD-WORKSPACE-CLEAR
  ( workspace -- status )

BSKY-TEXT-RECORD-ENCODE
  ( epoch-ms text-a text-u destination capacity workspace
    -- written status )
```

The text may be empty. Nonempty text must be valid UTF-8 and at most
`BSKY-TEXT-RECORD-TEXT-MAX` (3,000) raw bytes. The shared JSON writer performs
quote, reverse-solidus, named-control, and `\u00XX` escaping. The lexicon's
other bound, 300 characters (`BSKY-TEXT-RECORD-GRAPHEME-MAX`), is the caller's
to count, since a caller that offers the text to a person counts characters
as it does (`GR-TEXT-COUNT-WITH`); the encoder counts bytes only.

`epoch-ms` is trusted caller-injected Unix wall time. The adapter checks the
range, divides by 1,000, and emits a canonical whole-second UTC value such as
`2024-06-15T15:30:00Z`. It never reads `EPOCH@`, a Streams event timestamp, or
the TID clock. `createdAt` and the repository record key therefore remain
distinct even when their callers use the same trusted time sample.

## Capacity and workspace

`BSKY-TEXT-RECORD-MEASURE` returns the exact encoded body length: it runs the
encoder over a counter rather than a writer, so the measure and the record are
one definition. It counts in the caller's workspace and leaves it cleared. The
smallest body, with empty text, is 75 bytes. `BSKY-TEXT-RECORD-MAX` bounds the
record of any text of a length, for a caller that sizes storage before it has
the text: each text byte takes at most six JSON bytes in the text and again in
a facet's value, the record's own members 87 bytes with the facets' list, and
a text holds at most (length + 1) / 3 facets, since each covers two bytes and
starts the text or follows a blank, each at most 99 bytes beside its value and
its two offsets. For the 3,000-byte ceiling that is 143,087 bytes; a caller that
has the text measures it instead.

The caller supplies an eight-byte-aligned `BSKY-TEXT-RECORD-WORKSPACE-SIZE`
(160-byte) workspace. It contains only operation fields, the facet search's
place, a checked writer descriptor, and a 20-byte timestamp. `ENCODE` measures
the record and checks that the destination holds it before it writes a byte,
so a refusal leaves the destination as it was; it then writes the record
directly into the destination. An internal writer failure, which those checks
rule out, wipes what it wrote.

The complete caller-advertised destination span, text span, and fixed
workspace span are qualified before use. The three spans must be mutually
disjoint; exact adjacency is allowed. A successful or internally admitted
operation wipes the complete workspace. Rejected geometry does not mutate
either destination or workspace.

Because the workspace maximum is derived directly from the protocol text
ceiling and JSON's maximum byte expansion, it is not a connector-instance or
application-capacity limit.

## Statuses

| Status | Meaning |
|---|---|
| `BSKY-TEXT-RECORD-S-OK` | Record published |
| `BSKY-TEXT-RECORD-S-INVALID` | Invalid call shape or workspace alignment |
| `BSKY-TEXT-RECORD-S-CAPACITY` | Destination cannot hold the measured record |
| `BSKY-TEXT-RECORD-S-ALIAS` | Text, destination, and workspace are not disjoint |
| `BSKY-TEXT-RECORD-S-UTF8` | Text is not valid UTF-8 |
| `BSKY-TEXT-RECORD-S-TEXT` | Raw text exceeds 3,000 bytes |
| `BSKY-TEXT-RECORD-S-RANGE` | Epoch or caller span is outside its range |
| `BSKY-TEXT-RECORD-S-PROTECTED` | A required span names protected memory |
| `BSKY-TEXT-RECORD-S-PLATFORM` | The platform could not qualify a span |
| `BSKY-TEXT-RECORD-S-INTERNAL` | A prequalified subordinate operation disagreed |

`BSKY-TEXT-RECORD-STATUS-VALID?` admits exactly this vocabulary. Every failed
encode returns `0 status` and leaves the complete destination unchanged.

## Example

```forth
CREATE _BTR-WORK-RAW BSKY-TEXT-RECORD-WORKSPACE-SIZE 7 + ALLOT
: _BTR-WORK  _BTR-WORK-RAW 7 + -8 AND ;

CREATE _BTR-BODY 512 ALLOT

1718465400123
S" hello from MegaPad"
_BTR-BODY 512 _BTR-WORK
BSKY-TEXT-RECORD-ENCODE
BSKY-TEXT-RECORD-S-OK = IF
    _BTR-BODY SWAP TYPE
ELSE
    DROP
THEN
```

The output uses the exact key order shown above and contains
`"createdAt":"2024-06-15T15:30:00Z"`.
