<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# akashic/tui/widget.f — Widget Common Header

**Layer:** 4A  
**Lines:** 234  
**Prefix:** `WDG-` (public), `_WDG-` (internal)  
**Provider:** `akashic-tui-widget`  
**Dependencies:** `region.f`

## Overview

Every TUI widget shares a uniform 5-cell header at offset +0.
This file defines the header layout, type constants, flag constants,
flag manipulation words, the revision that counts a widget's changes, and
polymorphic dispatch (`WDG-DRAW`, `WDG-HANDLE`).

Widget-specific data starts at offset +40 in each widget type.
The common header lets the event loop and focus manager iterate
widgets generically without knowing the concrete type.

## Widget Header (5 cells = 40 bytes)

| Offset | Field | Type | Description |
|--------|-------|------|-------------|
| +0 | type | constant | `WDG-T-*` type tag |
| +8 | region | address | Region this widget occupies |
| +16 | draw-xt | xt | `( widget -- )` — draw into region |
| +24 | handle-xt | xt | `( event widget -- consumed? )` — handle input |
| +32 | flags | bitmask and count | Bits 0-15: visibility, focus, dirty, disabled. Bits 16-63: the revision |

Only a widget's own module reads or writes its fields by offset, the
header's included. A module that implements a widget kind fills its header,
with `WDG-INIT` or by offset, and reads it. Everything else, UIDL and
applications included, uses the words below and each widget's own words. A
module that checks a widget it did not make proves the header's span,
`WDG-HEADER-SIZE` bytes, before reading the header through them, and a
widget of a canonical kind is checked by that kind's own word, such as
`TXTA-GENUINE?`.

## The revision

`WDG-REVISION` counts the changes to what a widget shows, so that anything
holding a copy of what it showed, such as UIDL's paint or a renderer's
snapshot, can tell whether the copy still holds. `WDG-DIRTY` moves it, and
so does each base word that changes a flag. Each widget's own words that
change what it shows move it too. A revision that has not moved means that
nothing the widget shows has changed. One that has moved may still show the
same, as when a canvas dot is set again; most setters compare first and
move nothing when given what the widget already has.

The dirty flag keeps its meaning for painting: a draw clears it, and
`WDG-FLAG!` can set it alone, to paint again without a change. Drawing,
querying and capturing move the revision only where they settle the
widget's view, and a view that moves is a change. The input field and the
text area scroll to keep the caret in view before they draw, the input
field also before it reports what it shows, and a dialog lays itself out in
its host's bounds before it paints. A paint never marks a widget dirty only
to make it draw, since `WDG-DRAW` draws a visible widget whether or not it
is dirty.

A widget that shows other widgets counts their changes in its own revision,
so a reader never needs to know what a widget holds. The prompt shows its
input, the explorer its tree and its rename input, and the media widget its
view. Each keeps the inner revisions it last counted, and moves its own when
one of them has moved: after it passes on a key, after it draws, and in its
own words that change an inner widget. A word that gives it another inner
widget marks it itself.

A widget word that may mark once per dot or glyph, while its module's guard
is held, uses `_WDG-CHANGED`, which is `WDG-DIRTY` without the guard a
`GUARDED` build wraps around it.

The revision shares the flags cell, so a flag and the revision change in one
store. It counts from 0 when the widget is made and wraps after 2^48
changes. Only `widget.f` writes the flags cell after a widget is made.

Each move of a revision calls the change hook, which `WDG-CHANGE-HOOK!`
sets. UIDL's backend sets it to ask for a paint pass, so a widget changed
anywhere, in a callback, a tick or another widget's callback, is painted
again with no word from the application. UIDL keeps the revision of each
widget an element hosts as it last painted it, and repaints the element
when the revision has moved.

## Type Constants

| Constant | Value | Widget |
|----------|-------|--------|
| `WDG-T-LABEL` | 1 | Static text label |
| `WDG-T-INPUT` | 2 | Text input field |
| `WDG-T-LIST` | 3 | Scrollable list |
| `WDG-T-MENU` | 4 | Menu bar & dropdowns |
| `WDG-T-PROGRESS` | 5 | Progress bar / spinner |
| `WDG-T-TABLE` | 6 | Tabular data display |
| `WDG-T-DIALOG` | 7 | Modal dialog box |
| `WDG-T-TABS` | 8 | Tabbed panels |
| `WDG-T-SPLIT` | 9 | Split pane |
| `WDG-T-SCROLL` | 10 | Scroll container |
| `WDG-T-TREE` | 11 | Tree view |
| `WDG-T-STATUS` | 12 | Status bar |
| `WDG-T-TOAST` | 13 | Toast notification |
| `WDG-T-CANVAS` | 14 | Braille dot canvas |

## Flag Constants

| Constant | Value | Description |
|----------|-------|-------------|
| `WDG-F-VISIBLE` | 1 | Widget is visible |
| `WDG-F-FOCUSED` | 2 | Widget has input focus |
| `WDG-F-DIRTY` | 4 | Widget needs redraw |
| `WDG-F-DISABLED` | 8 | Widget ignores input |

## API Reference

### Header Accessors

| Word | Stack | Description |
|------|-------|-------------|
| `WDG-HEADER-SIZE` | `( -- 40 )` | The header's size in bytes, for proving a header's span |
| `WDG-INIT` | `( addr type rgn draw-xt handle-xt -- )` | Fill a caller-owned header; sets flags to VISIBLE \| DIRTY |
| `WDG-TYPE` | `( widget -- type )` | Get type constant |
| `WDG-REGION` | `( widget -- rgn )` | Get region |
| `WDG-FLAGS` | `( widget -- flags )` | Get the raw flags cell, revision included |
| `WDG-REVISION` | `( widget -- n )` | How many times what the widget shows has changed |

### Flag Queries

| Word | Stack | Description |
|------|-------|-------------|
| `WDG-VISIBLE?` | `( widget -- flag )` | Is visible? |
| `WDG-FOCUSED?` | `( widget -- flag )` | Has focus? |
| `WDG-DIRTY?` | `( widget -- flag )` | Needs redraw? |
| `WDG-DISABLED?` | `( widget -- flag )` | Is disabled? |

### Flag Mutation

| Word | Stack | Description |
|------|-------|-------------|
| `WDG-SHOW` | `( widget -- )` | Set VISIBLE + DIRTY |
| `WDG-HIDE` | `( widget -- )` | Clear VISIBLE |
| `WDG-ENABLE` | `( widget -- )` | Clear DISABLED |
| `WDG-DISABLE` | `( widget -- )` | Set DISABLED + DIRTY |
| `WDG-FLAG!` | `( on? flag widget -- )` | Set or clear one flag, for owners that keep a widget's state in step with their own |
| `WDG-DIRTY` | `( widget -- )` | What the widget shows changed: move the revision and set DIRTY |
| `WDG-CLEAN` | `( widget -- )` | Clear DIRTY flag |
| `WDG-FOCUS-SET` | `( widget -- )` | Set FOCUSED + DIRTY without changing focus-chain membership |
| `WDG-FOCUS-CLR` | `( widget -- )` | Clear FOCUSED and set DIRTY without changing focus-chain membership |

Each of these words that changes a flag other than DIRTY moves the revision
and sets DIRTY. Setting a flag a widget already has moves nothing.

### Polymorphic Dispatch

| Word | Stack | Description |
|------|-------|-------------|
| `WDG-DRAW` | `( widget -- )` | If visible: activate region, call draw-xt, clear dirty |
| `WDG-DRAW-CHANGED?` | `( widget -- drew? )` | For an owner whose screen still holds the widget's last draw: draw only what changed, through its kind's partial drawer, and return true; return false, having drawn nothing, when it is hidden, its kind has none or the change is not one it covers |
| `WDG-PARTIAL!` | `( xt type -- )` | Register a canonical kind's partial drawer, `( widget -- drew? )` |
| `WDG-HANDLE` | `( event widget -- consumed? )` | If not disabled: call handle-xt |

A canonical kind that can draw only what changed since its last draw
registers a partial drawer for its type. The drawer draws just that, onto a
screen that still holds the widget's last draw, and reports it through
`WDG-DRAW-PARTIAL-COMPLETE`, or draws nothing and returns false; the owner
then draws the widget whole. The table follows the canonical kinds, up to
`WDG-T-DOCUMENT`. A type number is not a kind's alone: an application's own
widget may carry one, as several applets' panels carry the media and
document numbers, so a drawer declines a widget that does not draw as its
kind does. The text area registers one for typing.

## Design Notes

- **No DEFER/IS.** Polymorphism uses execution tokens stored in
  descriptor fields. Each widget type's constructor sets draw-xt
  and handle-xt to its own internal words.
- **draw-xt signature:** `( widget -- )`. The region is already
  activated by `WDG-DRAW` before calling draw-xt.
- **handle-xt signature:** `( event widget -- consumed? )`. Returns
  TRUE (-1) if the event was consumed, FALSE (0) otherwise.
- **UI-owner dispatch:** in a `GUARDED` build, bounded header access and flag
  mutation retain `_wdg-guard`. `WDG-DRAW` and `WDG-HANDLE` deliberately run
  unwrapped on the UI owner core because they execute widget-provided code.
  Cross-core callers must post render/input work to that owner rather than
  invoking polymorphic callbacks concurrently.
- **Default flags:** New widgets are VISIBLE + DIRTY. Not FOCUSED
  (focus is managed by the focus chain in Layer 5).
