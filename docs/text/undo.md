<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# akashic-undo — Undo / Redo System for Gap Buffer

One history of edit records with coalescing: the steps before its
position can be undone, the newest last, and the steps from it on can be
redone.  Consecutive same-type, adjacent edits merge into a single
undoable action (sequential typing / backspacing).  Undo and redo move
the position — no copying and no allocation.

```forth
REQUIRE text/undo.f
```

`PROVIDED akashic-undo` — safe to include multiple times.

---

## Table of Contents

- [Design Principles](#design-principles)
- [Edit Types](#edit-types)
- [Descriptor Layout](#descriptor-layout)
- [Constructor / Destructor](#constructor--destructor)
- [Recording Edits](#recording-edits)
- [Undo / Redo](#undo--redo)
- [Coalescing](#coalescing)
- [Quick Reference](#quick-reference)
- [Dependencies](#dependencies)

---

## Design Principles

| Principle | Implementation |
|-----------|---------------|
| **One history** | A record table of steps and a position between the undoable and the redoable ones. |
| **Edit coalescing** | Sequential typing / deleting merges into one record. |
| **Move semantics** | Undo/redo moves the position — no allocation. |
| **Bounded by memory** | Every step is kept while memory allows.  A new record that finds no memory takes it from the steps that could be redone and then from the oldest steps, one at a time. |
| **Refusal, not abort** | A record memory cannot hold even with the history empty is refused, so the caller can refuse the edit itself. |
| **Wiped copies** | Every copy of text is wiped before it is freed. |
| **Prefix convention** | Public: `UNDO-`. Internal: `_UD-` (state), `_UE-` (entry). |

---

## Edit Types

| Constant | Value | Description |
|----------|-------|-------------|
| `UNDO-T-INS` | 0 | Text was inserted |
| `UNDO-T-DEL` | 1 | Text was deleted |

---

## Descriptor Layout

### Undo State (40 bytes / 5 cells)

| Offset | Field | Description |
|--------|-------|-------------|
| +0 | `history` | Record table (`utils/record-table.f`) of entry addresses, oldest first: array, count, room |
| +24 | `position` | The steps before it can be undone; the steps from it on can be redone |
| +32 | `coal` | Coalescing flag (−1 = on, 0 = off) |

### Undo Entry (40 bytes / 5 cells)

| Offset | Field | Description |
|--------|-------|-------------|
| +0 | `type` | `UNDO-T-INS` or `UNDO-T-DEL` |
| +8 | `pos` | Byte offset in buffer |
| +16 | `len` | Byte count |
| +24 | `data` | `ALLOCATE`'d copy of affected bytes |
| +32 | `dcap` | Allocated capacity of data buffer |

---

## Constructor / Destructor

### UNDO-NEW

```
( -- ud ior )
```

Allocate a new undo state.  The history starts empty and takes its
first room with its first step; coalescing starts enabled.  When memory
cannot hold it, `UNDO-NEW` answers `0 -1` and keeps nothing.

### UNDO-FREE

```
( ud -- )
```

Wipe and free every step's copy of text, the steps, the history's table
and the descriptor.

```forth
UNDO-NEW ABORT" undo allocation failed"  ( ud )
\ ... record edits, undo, redo ...
UNDO-FREE
```

---

## Recording Edits

### UNDO-PUSH

```
( type pos addr u ud -- flag )
```

Record an edit.  Drops the steps that could be redone (any new edit
after undo discards them).  Attempts to coalesce with the newest step;
a step whose copy memory cannot grow is left as it was.  If coalescing
fails, creates a new step.  A new step that finds no memory takes it
from the steps that could be redone and then from the oldest steps, one
at a time, so the history keeps every step while memory allows.  Answers
true when the edit is recorded and false when even an empty history
cannot hold the record.  A record that coalesces within its copy's room
takes no memory, so typing allocates only when a record starts or its
room doubles.

```forth
\ After inserting "Hi" at position 0:
UNDO-T-INS  0  S" Hi"  my-ud  UNDO-PUSH  ( flag )

\ After deleting 3 bytes at position 5:
UNDO-T-DEL  5  deleted-addr 3  my-ud  UNDO-PUSH  ( flag )
```

### UNDO-PUSH-AFTER

```
( type pos addr u ud -- flag )
```

Record an edit that completes the newest step, as an insert completes
the deletion of the selection it replaces.  It is `UNDO-PUSH`, except
that its room never comes from that newest step, so when it is refused
the step is still there for `UNDO-RETRACT` to take back.

---

## Undo / Redo

### UNDO-UNDO

```
( gb ud -- flag )
```

Undo the most recent edit.  Reverses the operation on the gap
buffer: an insert is undone by deleting; a delete is undone by
re-inserting the saved bytes.  The step can then be redone.
Returns `−1` if an edit was undone, `0` if nothing to undo.  When the
gap buffer refuses the re-insert for want of memory, `UNDO-UNDO` returns
`0` with the step where it was and the buffer and its cursor as they
were; `UNDO-CAN-UNDO?` tells the two answers apart.

### UNDO-REDO

```
( gb ud -- flag )
```

Re-apply the most recently undone edit.  Returns `−1` if applied, `0`
if nothing to redo or if the gap buffer refused the re-insert, which
keeps the step where it was and the buffer and its cursor as they were.

Both operations break coalescing — the next `UNDO-PUSH` will start a
new entry.

### UNDO-RETRACT

```
( gb ud -- flag )
```

Undo the newest step and forget it, so it cannot be redone: what an
editor does to take back an edit it could not finish.  `0` when nothing
can be undone or the buffer refuses the re-insert.

### UNDO-CAN-UNDO?

```
( ud -- flag )
```

True if a step can be undone.

### UNDO-CAN-REDO?

```
( ud -- flag )
```

True if a step can be redone.

---

## Coalescing

Consecutive `UNDO-PUSH` calls merge into a single entry when all of
these hold:

1. **Same edit type** (both insert or both delete)
2. **Adjacent position** — for insert: new `pos = old pos + old len`;
   for backspace-delete: `new pos + new len = old pos`;
   for forward-delete: `new pos = old pos`
3. **No newline** in the new data
4. **Coalescing enabled** (not broken)

Coalescing breaks automatically on:

- **Newline** in the edited text
- **Cursor jump** (non-adjacent position)
- **Undo or redo** execution
- **Explicit break** via `UNDO-BREAK`

### UNDO-BREAK

```
( ud -- )
```

Force a coalescing break.  The next `UNDO-PUSH` starts a fresh entry.

### UNDO-CLEAR

```
( ud -- )
```

Wipe and free every step; the history keeps its table's room.

---

## Quick Reference

| Word | Stack | Description |
|------|-------|-------------|
| `UNDO-T-INS` | `( -- 0 )` | Edit type: insert |
| `UNDO-T-DEL` | `( -- 1 )` | Edit type: delete |
| `UNDO-NEW` | `( -- ud ior )` | Create undo state |
| `UNDO-FREE` | `( ud -- )` | Free undo state |
| `UNDO-PUSH` | `( type pos addr u ud -- flag )` | Record edit, shedding the oldest steps while memory refuses it |
| `UNDO-PUSH-AFTER` | `( type pos addr u ud -- flag )` | Record edit that completes the newest step, which it never sheds |
| `UNDO-UNDO` | `( gb ud -- flag )` | Undo last edit |
| `UNDO-REDO` | `( gb ud -- flag )` | Redo last undo |
| `UNDO-RETRACT` | `( gb ud -- flag )` | Undo the newest step and forget it |
| `UNDO-CLEAR` | `( ud -- )` | Forget every step |
| `UNDO-BREAK` | `( ud -- )` | Break coalescing |
| `UNDO-CAN-UNDO?` | `( ud -- flag )` | Undo available? |
| `UNDO-CAN-REDO?` | `( ud -- flag )` | Redo available? |

---

## Dependencies

- `text/gap-buf.f` — `GB-MOVE!`, `GB-INS`, `GB-DEL` (used by undo/redo execution)
- `utils/record-table.f` — the history's table

## Consumers

- Akashic Pad — per-document undo state

## Internal State

Module-level `VARIABLE`s:

- `_UD-T` — current undo-state handle
- `_UD-KEEP` — the newest steps the push under way may not shed
- `_UDO-E`, `_UDO-GB`, `_UDO-AT` — entry, gap buffer and the cursor to restore during undo/redo execution
- `_UC-TYPE`, `_UC-POS`, `_UC-ADDR`, `_UC-LEN`, `_UC-E` — coalescing temporaries
- `_UE-A` through `_UE-D` — entry construction temporaries

Not reentrant without the `GUARDED` guard section.
