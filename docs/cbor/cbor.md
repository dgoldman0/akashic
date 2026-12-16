<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# akashic-cbor — CBOR Codec for KDOS / Megapad-64

RFC 8949 CBOR (Concise Binary Object Representation) encoding and
decoding.  Integer-only subset — no floating point.  Includes a
DAG-CBOR extension for AT Protocol / IPLD CID links and map key
ordering.

```forth
REQUIRE cbor.f
REQUIRE dag-cbor.f   \ optional — loads DCBOR-* words
```

`PROVIDED akashic-cbor` / `PROVIDED akashic-dag-cbor` — safe to include
multiple times.

---

## Table of Contents

- [Design Principles](#design-principles)
- [Major Types](#major-types)
- [Encoding](#encoding)
- [Decoding](#decoding)
- [Nesting](#nesting)
- [DAG-CBOR Extension](#dag-cbor-extension)
- [Quick Reference](#quick-reference)
- [Cookbook](#cookbook)
- [Dependencies](#dependencies)

---

## Design Principles

| Principle | Detail |
|---|---|
| **Buffer-based** | Encoder writes to a caller-provided `(dst max)` buffer. Decoder reads from a caller-provided `(addr len)` buffer. |
| **No heap** | All state in `VARIABLE`s — no dynamic allocation. |
| **Nestable** | A word that encodes or decodes a whole item of its own saves and restores both cursors, so it can run inside another user's encoding or decoding. |
| **Zero-copy decode** | `CBOR-NEXT-BSTR` / `CBOR-NEXT-TSTR` return pointers into the input buffer. |
| **Big-endian wire** | Multi-byte integers emitted/read in network byte order per RFC 8949. |
| **Integer-only** | No IEEE 754 float support. Simple values limited to true, false, null. |

---

## Major Types

| Constant | Value | CBOR Type |
|---|---|---|
| `CBOR-MT-UINT` | 0 | Unsigned integer |
| `CBOR-MT-NINT` | 1 | Negative integer |
| `CBOR-MT-BSTR` | 2 | Byte string |
| `CBOR-MT-TSTR` | 3 | Text string |
| `CBOR-MT-ARRAY` | 4 | Array |
| `CBOR-MT-MAP` | 5 | Map |
| `CBOR-MT-TAG` | 6 | Semantic tag |
| `CBOR-MT-SIMPLE` | 7 | Simple / float |

---

## Encoding

### Setup

```forth
CBOR-RESET  ( dst max -- )
```

Set the output buffer.  Must be called before any encoding words.
Resets the write position to 0 and clears the overflow flag.

### Data Items

```forth
CBOR-UINT    ( n -- )         \ Unsigned integer (major 0)
CBOR-NINT    ( n -- )         \ Negative integer (major 1): represents -(1+n)
CBOR-BSTR    ( addr len -- )  \ Byte string (major 2)
CBOR-TSTR    ( addr len -- )  \ Text string (major 3)
CBOR-ARRAY   ( n -- )         \ Array header with n items (major 4)
CBOR-MAP     ( n -- )         \ Map header with n key-value pairs (major 5)
CBOR-TAG     ( n -- )         \ Semantic tag (major 6)
CBOR-TRUE    ( -- )           \ Simple value true  (0xF5)
CBOR-FALSE   ( -- )           \ Simple value false (0xF4)
CBOR-NULL    ( -- )           \ Simple value null  (0xF6)
```

Containers (`CBOR-ARRAY`, `CBOR-MAP`) only write the header.  The
caller must encode exactly `n` items (or `2*n` for maps) after the
header.

A byte or text string's contents move into the buffer with one `CMOVE`
of the part that fits; the rest is dropped and counted, as every byte
past the capacity is, so `CBOR-SIZE` and `CBOR-OK?` report the string
whether or not it fit.

### Result

```forth
CBOR-RESULT  ( -- addr len )
```

Return the encoded bytes so far.  `addr` is the buffer start, `len`
is the bytes written; after an overflow, that is the buffer's capacity.

### Size

```forth
CBOR-SIZE  ( -- n )
```

Return the bytes the encoding has produced so far, the bytes past the
buffer's capacity included: the encoder counts each byte it drops.  An
item encoded into a buffer of 0 bytes therefore measures the buffer it
needs:

```forth
0 0 CBOR-RESET   ( encode the item )   CBOR-SIZE   \ → bytes needed
```

`BLK-ENCODED-SIZE` measures a block this way, and persist.f sizes its
record buffer from that measure.

### Overflow Check

```forth
CBOR-OK?  ( -- flag )
```

Return `TRUE` (-1) if no bytes were dropped during encoding.
`FALSE` (0) if the output buffer overflowed and data was silently
discarded.  Check after encoding to detect truncation; `CBOR-SIZE` then
gives the capacity the encoding needed.

### Argument Encoding

The encoder automatically chooses the most compact representation:

| Value Range | Extra Bytes | Additional Info |
|---|---|---|
| 0–23 | 0 | Value in initial byte |
| 24–255 | 1 | Additional info = 24 |
| 256–65535 | 2 | Additional info = 25 |
| 65536–4294967295 | 4 | Additional info = 26 |
| > 4294967295 | 8 | Additional info = 27 |

---

## Decoding

### Setup

```forth
CBOR-PARSE      ( addr len -- ior )
CBOR-INPUT-OK?  ( -- flag )
```

`CBOR-PARSE` sets the input cursor and clears the decode error.
Returns `0` on success.

The decoder never reads past the input's end.  Each read is checked
against it, and each `CBOR-NEXT-*` word checks that the item has the
major type it reads.  These are decode errors:

- an item, a string or an argument that runs past the end;
- an array count larger than the bytes left, or a map count larger
  than half of them, since every item takes one byte at least;
- an item whose major type is not the one the word reads, and for
  `CBOR-NEXT-BOOL` anything but `true` or `false`;
- a tag with no item after it;
- an additional-info value of 28 to 31, which is reserved or starts an
  indefinite length, a form this subset does not decode.

On a decode error the read position moves to the end, so every later
read finds the input exhausted, and the word that met the error returns
0, or for a string an empty one at the input's end.  `CBOR-INPUT-OK?`
returns `TRUE` (-1) while the input has decoded without a decode error
since `CBOR-PARSE`, and `FALSE` (0) after one.  A word that decodes
untrusted input reads it once its item is read.  Because counts are
checked against the bytes left, a loop over an array's or a map's count
runs no more times than the input has bytes.

### Inspection

```forth
CBOR-TYPE   ( -- major-type )   \ Peek at next item's major type (0-7, or -1 at end)
CBOR-DONE?  ( -- flag )         \ True (-1) if input is exhausted
```

### Reading Items

```forth
CBOR-NEXT-UINT   ( -- n )          \ Decode unsigned integer (major type 0)
CBOR-NEXT-NINT   ( -- n )          \ Decode negative integer argument (1)
CBOR-NEXT-BSTR   ( -- addr len )   \ Decode byte string, pointer into input (2)
CBOR-NEXT-TSTR   ( -- addr len )   \ Decode text string, pointer into input (3)
CBOR-NEXT-ARRAY  ( -- n )          \ Decode array header, return item count (4)
CBOR-NEXT-MAP    ( -- n )          \ Decode map header, return pair count (5)
CBOR-NEXT-TAG    ( -- n )          \ Decode tag number (6)
CBOR-NEXT-BOOL   ( -- flag )       \ Decode boolean (-1 = true, 0 = false)
```

### Skipping

```forth
CBOR-SKIP  ( -- )
```

Skip one complete CBOR data item, including nested arrays, maps,
and tagged items, with the same checks as the words that read them.
`CBOR-SKIP` keeps one count of the items still to skip instead of
recursing into each level: an array adds its items, a map its keys and
values, and a tag the item it tags.  Nesting therefore costs no return
stack, however deep a hostile input goes, and since every pass reads an
item's head, the passes are bounded by the input's length.

---

## Nesting

```forth
CBOR-CURSORS-SIZE  ( -- n )      \ bytes one save takes
CBOR-SAVE          ( addr -- )   \ copy both cursors to addr
CBOR-RESTORE       ( addr -- )   \ make the cursors saved at addr current
```

The encoder keeps one cursor (buffer, capacity, write position and
overflow flag) and the decoder keeps one (input, end, read position and
decode error flag).  A word that encodes or decodes a whole item of its own
can be called between another user's CBOR calls: `BLK-ENCODE` calls
`TX-ENCODE` for each transaction, `BLK-DECODE` calls `TX-DECODE`, and
gossip's status message calls `BLK-HASH` between its array header and
the hash.  Such a word saves both cursors into `CBOR-CURSORS-SIZE`
bytes of its own storage before it starts and restores them when it is
done, so its caller's encoding or decoding carries on where it was and
the caller needs no knowledge of the CBOR work inside.  Each save lives
in the saving word's storage, so words nest as deeply as that storage
allows; a word that could run inside itself would need storage for
each level.

The restore also brings back the caller's overflow flag and decode
error flag, so a nested word's overflow or decode error stays its own
and reaches the caller only through its result, as `TX-ENCODE` and
`BLK-ENCODE` return 0 when their item does not fit.

```forth
CREATE _ITEM-CURSORS  CBOR-CURSORS-SIZE ALLOT
: ITEM-ENCODE  ( buf max -- len )
    _ITEM-CURSORS CBOR-SAVE
    CBOR-RESET  1 CBOR-ARRAY  42 CBOR-UINT
    CBOR-OK? IF CBOR-RESULT NIP ELSE 0 THEN
    _ITEM-CURSORS CBOR-RESTORE ;
```

---

## DAG-CBOR Extension

DAG-CBOR is a restricted CBOR subset used by IPLD and the AT Protocol.

### CID Links

```forth
DCBOR-CID  ( addr len -- )
```

Encode a CID (Content Identifier) link.  Wraps the CID bytes in
tag 42 + byte string with a `0x00` identity multibase prefix:

Wire format: `D8 2A <bstr-head> 00 <cid-bytes...>`

### Map Key Validation

```forth
DCBOR-SORT-MAP  ( -- flag )
```

Validate that the next map in the decoder stream has keys in
DAG-CBOR canonical order.  The caller must have called `CBOR-PARSE`
first.

DAG-CBOR key ordering rules:
1. Shorter keys sort before longer keys
2. Keys of equal length sort lexicographically
3. Duplicate keys are not allowed

Returns `-1` if valid, `0` if invalid, which includes a map that does
not decode: a key that is not a text string, or any other decode error
`CBOR-INPUT-OK?` reports.

---

## Quick Reference

### Encoder

| Word | Stack | Purpose |
|---|---|---|
| `CBOR-RESET` | `( dst max -- )` | Set output buffer |
| `CBOR-UINT` | `( n -- )` | Encode unsigned int |
| `CBOR-NINT` | `( n -- )` | Encode negative int |
| `CBOR-BSTR` | `( addr len -- )` | Encode byte string |
| `CBOR-TSTR` | `( addr len -- )` | Encode text string |
| `CBOR-ARRAY` | `( n -- )` | Array header |
| `CBOR-MAP` | `( n -- )` | Map header |
| `CBOR-TAG` | `( n -- )` | Semantic tag |
| `CBOR-TRUE` | `( -- )` | Encode true |
| `CBOR-FALSE` | `( -- )` | Encode false |
| `CBOR-NULL` | `( -- )` | Encode null |
| `CBOR-RESULT` | `( -- addr len )` | Get encoded bytes |
| `CBOR-SIZE` | `( -- n )` | Bytes the encoding needs, those that did not fit included |
| `CBOR-OK?` | `( -- flag )` | Check for overflow |

### Decoder

| Word | Stack | Purpose |
|---|---|---|
| `CBOR-PARSE` | `( addr len -- ior )` | Set input buffer |
| `CBOR-INPUT-OK?` | `( -- flag )` | No decode error since `CBOR-PARSE`? |
| `CBOR-TYPE` | `( -- major-type )` | Peek next type |
| `CBOR-DONE?` | `( -- flag )` | Input exhausted? |
| `CBOR-NEXT-UINT` | `( -- n )` | Read unsigned int |
| `CBOR-NEXT-NINT` | `( -- n )` | Read negative int argument |
| `CBOR-NEXT-BSTR` | `( -- addr len )` | Read byte string |
| `CBOR-NEXT-TSTR` | `( -- addr len )` | Read text string |
| `CBOR-NEXT-ARRAY` | `( -- n )` | Read array header |
| `CBOR-NEXT-MAP` | `( -- n )` | Read map header |
| `CBOR-NEXT-TAG` | `( -- n )` | Read tag number |
| `CBOR-NEXT-BOOL` | `( -- flag )` | Read boolean |
| `CBOR-SKIP` | `( -- )` | Skip one item |

### Nesting

| Word | Stack | Purpose |
|---|---|---|
| `CBOR-CURSORS-SIZE` | `( -- n )` | Bytes one save takes |
| `CBOR-SAVE` | `( addr -- )` | Save both cursors at addr |
| `CBOR-RESTORE` | `( addr -- )` | Restore the cursors saved at addr |

### DAG-CBOR

| Word | Stack | Purpose |
|---|---|---|
| `DCBOR-CID` | `( addr len -- )` | Encode CID link |
| `DCBOR-SORT-MAP` | `( -- flag )` | Validate map key order |

---

## Cookbook

### Encode a simple map

```forth
CREATE _OB 256 ALLOT
_OB 256 CBOR-RESET
2 CBOR-MAP                    \ map with 2 entries
  S" name" CBOR-TSTR          \ key
  S" Alice" CBOR-TSTR         \ value
  S" age" CBOR-TSTR           \ key
  25 CBOR-UINT                \ value
CBOR-RESULT                   \ → addr len (encoded CBOR)
```

### Decode a CBOR buffer

```forth
CBOR-PARSE DROP
CBOR-TYPE .                    \ → 5 (map)
CBOR-NEXT-MAP .                \ → 2 (pairs)
CBOR-NEXT-TSTR TYPE            \ → name
CBOR-NEXT-TSTR TYPE            \ → Alice
CBOR-NEXT-TSTR TYPE            \ → age
CBOR-NEXT-UINT .               \ → 25
CBOR-INPUT-OK? .               \ → -1 (no decode error)
```

### Encode a CID link (DAG-CBOR)

```forth
_OB 256 CBOR-RESET
CREATE _CID 32 ALLOT    \ assume 32-byte CID hash
_CID 32 DCBOR-CID
CBOR-RESULT              \ → tag(42) + bstr(0x00 + 32 bytes)
```

### Validate DAG-CBOR map ordering

```forth
\ Given a buffer with an encoded map:
buf len CBOR-PARSE DROP
DCBOR-SORT-MAP .         \ → -1 (keys are sorted) or 0 (not sorted)
```

---

## Dependencies

- **cbor.f** — standalone, no dependencies.
- **dag-cbor.f** — requires `cbor.f` (uses `CBOR-TAG`, `_CB-ARG`,
  `_CB-EMIT`, `_CB-EMITCPY`, `CBOR-NEXT-MAP`, `CBOR-NEXT-TSTR`,
  `CBOR-SKIP`).

## Internal State

Encoder variables prefixed `_CB-`:
- `_CB-DST` / `_CB-MAX` / `_CB-POS` — output buffer state
- `_CB-OVF` — overflow flag (set by `_CB-EMIT` when buffer is full)
- `_CB-MT` — scratch for major type in `_CB-ARG`

Decoder variables prefixed `_CB-`:
- `_CB-SRC` / `_CB-END` / `_CB-PTR` — input buffer state
- `_CB-BAD` — decode error flag (set by `_CB-FAIL`, cleared by
  `CBOR-PARSE`)

`CBOR-SAVE` and `CBOR-RESTORE` copy `_CB-DST`, `_CB-MAX`, `_CB-POS`,
`_CB-OVF`, `_CB-SRC`, `_CB-END`, `_CB-PTR` and `_CB-BAD`; `_CB-MT`
holds scratch within one call.

DAG-CBOR variables prefixed `_DCB-`:
- `_DCB-CID-LEN` — scratch for CID encoding
- `_DCB-A1/L1/A2/L2` — key comparison
- `_DCB-PREV-A/L`, `_DCB-CUR-A/L` — sort validation
- `_DCB-PAIRS`, `_DCB-OK` — map validation state
