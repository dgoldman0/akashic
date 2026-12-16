<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# akashic-clipboard — Clipboard History for KDOS / Megapad-64

A general-purpose clipboard that keeps every copy while memory allows.
Each entry holds an independent, XMEM-allocated byte buffer — no
precious Bank 0 heap space is consumed for content storage.  Content is
untyped bytes — the caller decides semantics.

```forth
REQUIRE clipboard.f
```

`PROVIDED akashic-clipboard` — safe to include multiple times.

---

## Table of Contents

- [Design Principles](#design-principles)
- [Layout](#layout)
- [Initialisation](#initialisation)
- [Copy](#copy)
- [Paste / Query](#paste--query)
- [Drop](#drop)
- [Lifecycle](#lifecycle)
- [Diagnostics](#diagnostics)
- [Quick Reference](#quick-reference)
- [Usage Examples](#usage-examples)

---

## Design Principles

| Principle | Implementation |
|-----------|---------------|
| **Bounded by memory** | Every copy is kept while memory allows.  Newest at logical 0.  When a copy finds no memory, the oldest entries are freed, one at a time, until it fits. |
| **XMEM-backed** | Each entry uses `XMEM-ALLOT?` / `XMEM-FREE-BLOCK`.  No arenas — entries have independent lifetimes.  Keeps Bank 0 heap free. |
| **Wiped** | An entry's bytes are wiped before its block is freed, since a copy may hold a passphrase or a key. |
| **64-byte rounding** | Allocation sizes are rounded up to 64-byte boundaries. |
| **Zero-copy paste** | `CLIP-PASTE` returns a direct pointer into the XMEM buffer.  Valid until that entry is dropped, cleared, or freed to make room. |
| **Untyped** | Content is raw bytes + length.  No MIME types, no metadata. |
| **Single global instance** | KDOS is single-process; one clipboard serves all widgets and apps. |
| **Prefix convention** | Public: `CLIP-`.  Internal: `_CLIP-`. |

---

## Layout

The entries' descriptors live in a record table (`utils/record-table.f`)
on the heap, oldest first, that grows with them.  Each descriptor is 24
bytes:

```
Offset  Size   Field
──────  ─────  ─────────────
+0      8      addr     XMEM pointer to content (0 if empty)
+8      8      len      Content length (bytes)
+16     8      cap      Allocated capacity in bytes (XMEM block size)
```

The XMEM buffers are allocated on demand via `XMEM-ALLOT?` and freed
individually via `XMEM-FREE-BLOCK`.

### Indexing

- **Table index**: position in the table, oldest first.
- **Logical index**: 0 = most recent copy, 1 = previous, etc.
- Conversion: `table index = count - 1 - logical`.

---

## Initialisation

### `CLIP-INIT`

```forth
CLIP-INIT ( -- )
```

Wipe and free every entry and the table, leaving the clipboard empty.
The clipboard starts empty when loaded.  Call explicitly to reset the
clipboard at runtime.

---

## Copy

### `CLIP-COPY`

```forth
CLIP-COPY ( addr len -- ior )
```

Add a copy of `len` bytes from `addr` as the most recent entry, in an
XMEM block of its own.

**Behaviour:**

1. Takes an XMEM block via `XMEM-ALLOT?`, rounded to 64 bytes.
2. Takes room in the table for one more descriptor.
3. When memory refuses either, frees the oldest entry and tries again,
   until it fits or no entry is left.
4. `CMOVE`s the source bytes into the block.
5. Returns `0` on success, `-1` when memory cannot hold the copy even
   with the clipboard empty.

Zero-length copies are permitted — they store an empty entry (no
block) that reads back as `0 0` from `CLIP-PASTE`.

```forth
S" Hello, world!" CLIP-COPY DROP   \ add a 13-byte entry
```

---

## Paste / Query

### `CLIP-PASTE`

```forth
CLIP-PASTE ( -- addr len )
```

Return the most recent clipboard entry.  Returns `0 0` if empty.

The returned `addr` points directly into the XMEM buffer.  It is
valid until that entry is dropped, cleared, or freed to make room for
a later copy.  If you need the data to survive beyond that, copy it
out.

```forth
CLIP-PASTE TYPE    \ print most recent clipboard content
```

### `CLIP-PASTE-N`

```forth
CLIP-PASTE-N ( n -- addr len )
```

Return the Nth most recent entry.  `0 CLIP-PASTE-N` is equivalent
to `CLIP-PASTE`.  Returns `0 0` if `n >= CLIP-COUNT`.

```forth
2 CLIP-PASTE-N TYPE    \ print the entry from 2 copies ago
```

### `CLIP-LEN`

```forth
CLIP-LEN ( -- n )
```

Length of the most recent entry in bytes.  `0` if empty.

### `CLIP-COUNT`

```forth
CLIP-COUNT ( -- n )
```

Number of entries held.

### `CLIP-EMPTY?`

```forth
CLIP-EMPTY? ( -- flag )
```

True if the clipboard has no entries.

---

## Drop

### `CLIP-DROP`

```forth
CLIP-DROP ( -- )
```

Discard the most recent entry — wipe and free its XMEM buffer and
remove it.  No-op if empty.

```forth
CLIP-DROP    \ remove the last thing copied
```

---

## Lifecycle

### `CLIP-CLEAR`

```forth
CLIP-CLEAR ( -- )
```

Free all entries.  Alias for `CLIP-INIT`.

### `CLIP-DESTROY`

```forth
CLIP-DESTROY ( -- )
```

Teardown — free all entries.  Call on application exit.
Alias for `CLIP-INIT`.

---

## Diagnostics

### `.CLIP`

```forth
.CLIP ( -- )
```

Print the clipboard's entries, newest first:

```
Clipboard: count=3
  [0 ] addr=54321 len=13 cap=64
  [1 ] addr=54400 len=7 cap=64
  [2 ] addr=54480 len=256 cap=256
```

---

## Quick Reference

| Word | Stack Effect | Description |
|------|-------------|-------------|
| `CLIP-INIT` | `( -- )` | Free all entries |
| `CLIP-COPY` | `( addr len -- ior )` | Add an entry (copy bytes), freeing the oldest while memory refuses it |
| `CLIP-PASTE` | `( -- addr len )` | Most recent entry (zero-copy) |
| `CLIP-PASTE-N` | `( n -- addr len )` | Nth most recent entry |
| `CLIP-LEN` | `( -- n )` | Length of most recent entry |
| `CLIP-COUNT` | `( -- n )` | Number of entries |
| `CLIP-EMPTY?` | `( -- flag )` | True if empty |
| `CLIP-DROP` | `( -- )` | Discard most recent entry |
| `CLIP-CLEAR` | `( -- )` | Free all entries (= `CLIP-INIT`) |
| `CLIP-DESTROY` | `( -- )` | Teardown (= `CLIP-INIT`) |
| `.CLIP` | `( -- )` | Print the entries |

---

## Usage Examples

### Basic copy/paste

```forth
REQUIRE clipboard.f

CREATE my-buf 256 ALLOT
S" First copy" my-buf SWAP CMOVE
my-buf 10 CLIP-COPY DROP

S" Second copy" my-buf SWAP CMOVE
my-buf 11 CLIP-COPY DROP

CLIP-PASTE TYPE CR          \ → Second copy
1 CLIP-PASTE-N TYPE CR      \ → First copy
CLIP-COUNT .                \ → 2
```

### Integration with a text widget

```forth
\ In a Ctrl+C handler: a copy memory refuses is reported, never lost.
: MY-COPY  ( sel-addr sel-len -- )
    CLIP-COPY IF ." Not enough memory to copy" CR THEN ;

\ In a Ctrl+V handler:
: MY-PASTE  ( -- )
    CLIP-PASTE  DUP 0= IF 2DROP EXIT THEN
    \ ... insert addr len into the edit buffer ...
    ;
```
