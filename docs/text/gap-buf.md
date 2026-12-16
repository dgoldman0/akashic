<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# akashic-gap-buf — Gap Buffer with Integrated Line Index

Efficient text-editing buffer.  Insert and delete at the cursor are
O(1) amortised; moving the cursor is O(distance).  A line-start
index is maintained incrementally after edits for fast line ↔ offset
mapping; whole-document replacement performs a bounded rebuild.

```forth
REQUIRE text/gap-buf.f
```

`PROVIDED akashic-gap-buf` — safe to include multiple times.

---

## Table of Contents

- [Design Principles](#design-principles)
- [Descriptor Layout](#descriptor-layout)
- [Constructor / Destructor](#constructor--destructor)
- [Cursor & Movement](#cursor--movement)
- [Insert](#insert)
- [Delete](#delete)
- [Bulk Operations](#bulk-operations)
- [Segment Access](#segment-access)
- [Line Queries](#line-queries)
- [Quick Reference](#quick-reference)
- [Dependencies](#dependencies)

---

## Design Principles

| Principle | Implementation |
|-----------|---------------|
| **Gap buffer** | `[pre-content][gap][post-content]` — insert/delete at cursor = gap boundary manipulation. |
| **Bounded by memory** | Descriptor, byte buffer and line index lie on the heap.  Growth doubles the room, or takes what an edit needs when that is more, and wipes and frees the superseded block, so typing allocates only when the room doubles. |
| **Refusal, not abort** | An insert or replacement memory cannot hold changes nothing and leaves `GB-REFUSED?` true; `GB-ROOM` takes a replacement's room ahead of it. |
| **Integrated line index** | Packed-u32 offsets, grown with the same rule before any edit that needs more lines. |
| **UTF-8 aware** | `GB-INS-CP`, `GB-DEL-CP`, `GB-BS-CP` handle multi-byte codepoints. |
| **Prefix convention** | Public: `GB-`. Internal: `_GB-`. |

---

## Descriptor Layout

56 bytes (7 cells):

| Offset | Field | Description |
|--------|-------|-------------|
| +0 | `buf` | Byte buffer |
| +8 | `cap` | Total buffer capacity |
| +16 | `gs` | Gap start = logical cursor position |
| +24 | `ge` | Gap end (exclusive) |
| +32 | `lidx` | Line-start offset array (packed u32 entries) |
| +40 | `lcap` | Line index capacity (entries) |
| +48 | `lcnt` | Line count (always ≥ 1) |

Physical layout:

```
[content A][.....gap.....][content B]
^0         ^gs            ^ge        ^cap
```

Content length = `cap - (ge - gs)`.

---

## Constructor / Destructor

### GB-NEW

```
( cap -- gb ior )
```

Allocate a new gap buffer on the heap with a first room of `cap` bytes,
1 at least.  The buffer starts empty (gap spans the entire capacity) and
its line index holds one line at offset 0.  When memory cannot hold the
descriptor, the buffer or the index, `GB-NEW` answers `0 -1` and keeps
nothing.

### GB-FREE

```
( gb -- )
```

Wipe and free the byte buffer, then free the line index and the
descriptor.  A zero handle is ignored.

```forth
4096 GB-NEW ABORT" gap buffer allocation failed" CONSTANT text-gb
\ ... use it ...
text-gb GB-FREE
```

### GB-REFUSED?

```
( -- flag )
```

True when the last `GB-INS` or `GB-SET` was refused because memory could
not give the room it needed.  A refused edit changes nothing: content,
cursor and line index stay as they were.  Each insert or replacement sets
the flag afresh.

---

## Cursor & Movement

### GB-CURSOR

```
( gb -- n )
```

Current cursor position (= gap start, a logical byte offset).

### GB-MOVE!

```
( pos gb -- )
```

Move the cursor to logical position `pos`.  Clamped to
`[0, GB-LEN]`.  Physically shifts bytes across the gap.

---

## Insert

### GB-INS

```
( addr u gb -- )
```

Insert `u` bytes at the cursor.  The line index and the gap take their
room first (`GB-INSERT-ROOM`); the buffer doubles, or takes what the insert needs when that
is more.  Advances the cursor past the inserted text and updates the
affected portion of the line index.  An insert memory cannot hold is
refused with nothing changed and `GB-REFUSED?` true.  The bytes must not
lie in the buffer itself, whose old block a growth wipes and frees.

### GB-INSERT-ROOM

```
( addr u gb -- flag )
```

Take the room an insert of the `u` bytes at `addr` needs, in the line index
and the gap, keeping the text; false, with the buffer as it was, when memory
cannot give it.  `GB-INS` takes it itself; a caller that changes the text
between taking the room and inserting, as a text area replacing a selection
does, takes it first.

### GB-INS-CP

```
( cp gb -- )
```

Insert a single Unicode codepoint, UTF-8 encoded.  Uses
`UTF8-ENCODE` into a 4-byte scratch buffer then calls `GB-INS`.

```forth
4096 GB-NEW DROP  ( gb )
S" Hello" OVER GB-INS
[CHAR] ! OVER GB-INS-CP
\ Content: "Hello!"
```

---

## Delete

### GB-DEL

```
( n gb -- del-addr del-u )
```

Delete `n` bytes forward from the cursor.  Returns a pointer to the
deleted bytes (valid until the next mutating call).  Clamped to
available bytes after cursor.

### GB-BS

```
( n gb -- del-addr del-u )
```

Delete `n` bytes backward from the cursor (backspace).  Returns a
pointer to deleted bytes.  Clamped to bytes before cursor.

### GB-DEL-CP

```
( gb -- del-addr del-u )
```

Delete one codepoint forward.  Uses the lead byte at `buf[ge]` to
determine the UTF-8 sequence length.

### GB-BS-CP

```
( gb -- del-addr del-u )
```

Delete one codepoint backward.  Scans back over continuation bytes
to find the codepoint start.

---

## Bulk Operations

### GB-SET

```
( addr u gb -- )
```

Replace all content, taking its room through `GB-ROOM` first, and
rebuild the line index.  A replacement memory cannot hold is refused with
the old content kept and `GB-REFUSED?` true.

### GB-ROOM

```
( addr u gb -- flag )
```

Take the room a `GB-SET` of the `u` bytes at `addr` needs, keeping the
present content, so that the `GB-SET` that follows cannot be refused.
False, with the buffer as it was, when memory cannot give the room.  A
caller that must change other state between taking the room and replacing
the text, as Pad does before it commits a shared document, takes the room
first and replaces the text after.

### GB-CLEAR

```
( gb -- )
```

Remove all content (reset to empty: `gs = 0`, `ge = cap`, 1 line).

### GB-FLATTEN

```
( dest gb -- u )
```

Copy all content to a contiguous destination buffer.  Returns the
content length.  Does not modify the gap buffer.

```forth
CREATE flat 8192 ALLOT
flat my-gb GB-FLATTEN   ( u )
\ flat now holds the full text
```

---

## Segment Access

### GB-PRE

```
( gb -- addr u )
```

Content before the gap (bytes `0` to `gs-1`).  Points into the
internal buffer — valid until the next mutating call.

### GB-POST

```
( gb -- addr u )
```

Content after the gap (bytes `ge` to `cap-1`).

### GB-BYTE@

```
( pos gb -- c )
```

Read the logical byte at position `pos`.  Transparent gap
translation: `pos < gs` reads `buf[pos]`; `pos >= gs` reads
`buf[pos + gap-size]`.

---

## Line Queries

### GB-LINES

```
( gb -- n )
```

Number of lines (always ≥ 1).  Newlines (`0x0A`) delimit lines.

### GB-LINE-OFF

```
( line# gb -- off )
```

Byte offset of the start of line `line#` (0-based).

### GB-LINE-LEN

```
( line# gb -- u )
```

Byte length of line `line#` excluding the trailing newline.

### GB-CURSOR-LINE

```
( gb -- line# )
```

Line number containing the cursor (0-based).  Uses binary search
over the line-start index — O(log n).

### GB-POS-LINE-COL

```
( byte-offset gb -- line scalar-column )
```

Resolve an arbitrary logical byte position without moving the cursor,
flattening the buffer, or allocating storage.  The position is clamped to
`[0, GB-LEN]`; the returned line is zero-based and the column counts UTF-8
scalar sequences from that line's indexed start.  This supports independent
anchors and selections as well as the live cursor.

### GB-CURSOR-COL

```
( gb -- col )
```

Column of the cursor as a codepoint count from the start of its
line.  Walks codepoints from the line start to the cursor position.

```forth
my-gb GB-CURSOR-LINE   \ → 5  (6th line)
my-gb GB-CURSOR-COL    \ → 12 (13th codepoint)
```

---

## Quick Reference

| Word | Stack | Description |
|------|-------|-------------|
| `GB-NEW` | `( cap -- gb ior )` | Create a heap gap buffer with `cap` bytes' first room |
| `GB-FREE` | `( gb -- )` | Wipe and free the text, the line index and the descriptor |
| `GB-REFUSED?` | `( -- flag )` | The last insert or replacement was refused for want of memory |
| `GB-ROOM` | `( addr u gb -- flag )` | Take the room a replacement by that text needs |
| `GB-INSERT-ROOM` | `( addr u gb -- flag )` | Take the room an insert of that text needs |
| `GB-LEN` | `( gb -- u )` | Content length |
| `GB-CURSOR` | `( gb -- n )` | Cursor position |
| `GB-BYTE@` | `( pos gb -- c )` | Logical byte access |
| `GB-MOVE!` | `( pos gb -- )` | Move cursor |
| `GB-INS` | `( addr u gb -- )` | Insert bytes |
| `GB-INS-CP` | `( cp gb -- )` | Insert codepoint |
| `GB-DEL` | `( n gb -- a u )` | Delete forward |
| `GB-BS` | `( n gb -- a u )` | Delete backward |
| `GB-DEL-CP` | `( gb -- a u )` | Delete 1 CP forward |
| `GB-BS-CP` | `( gb -- a u )` | Delete 1 CP backward |
| `GB-SET` | `( addr u gb -- )` | Replace all content |
| `GB-CLEAR` | `( gb -- )` | Clear all content |
| `GB-FLATTEN` | `( dest gb -- u )` | Copy to flat buffer |
| `GB-COPY` | `( off dest u gb -- copied )` | Copy one bounded logical range |
| `GB-PRE` | `( gb -- addr u )` | Content before gap |
| `GB-POST` | `( gb -- addr u )` | Content after gap |
| `GB-LINES` | `( gb -- n )` | Line count |
| `GB-LINE-OFF` | `( line# gb -- off )` | Line start offset |
| `GB-LINE-LEN` | `( line# gb -- u )` | Line byte length |
| `GB-POS-LINE-COL` | `( byte-offset gb -- line scalar-column )` | Resolve an arbitrary logical position without moving the gap |
| `GB-CURSOR-LINE` | `( gb -- line# )` | Cursor's line |
| `GB-CURSOR-COL` | `( gb -- col )` | Cursor's column |
| `GB-STORAGE-DISJOINT?` | `( address bytes -- flag )` | Prove caller storage cannot alias any gap-buffer module scratch |

---

## Dependencies

- `text/utf8.f` — `UTF8-ENCODE`, `UTF8-DECODE`, `_UTF8-SEQLEN`, `_UTF8-CONT?`
- `utils/memory-span.f` — checked, non-wrapping interval and overlap predicates
- KDOS memory primitives — `ALLOCATE`, `FREE`, `L@`, `L!`

## Consumers

- `text/undo.f` — records edits against gap buffer
- `text/search.f` — searches over gap buffer content
- Akashic Pad — primary document buffer

## Internal State

Module-level `VARIABLE`s prefixed `_GB-`:

- `_GB-T` — current gap buffer handle (set by most public words)
- `_GB-D` — delta value for move / grow operations
- `_GB-LF-LO`, `_GB-LF-HI`, `_GB-LF-MID` — line-index binary search cursors

`GB-STORAGE-DISJOINT?` conservatively covers all of this storage, including
range-copy temporaries and the optional guard.  It is a pure preflight query
and intentionally does not acquire that guard: acquiring it before rejecting
a caller span that aliases the guard would itself corrupt the span.  The
stateful operations are not reentrant without the `GUARDED` guard section.
