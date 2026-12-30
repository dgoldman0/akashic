<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# akashic/tui/uidl-tui.f — UIDL TUI Backend

**Layer:** 8  
**Lines:** ~2875  
**Prefix:** `UTUI-` (public), `_UTUI-` (internal)  
**Provider:** `akashic-tui-uidl-tui`  
**Dependencies:** `uidl.f`, `uidl-semantic.f`, `uidl-chrome.f`, `state-tree.f`, `lel.f`,
`screen.f`, `draw.f`, `box.f`, `region.f`, `layout.f`, `keys.f`,
`widgets/tree.f`, `css/css.f`, `color.f`

## Overview

The TUI rendering backend for UIDL.  Installs real `render-xt`,
`event-xt`, and `layout-xt` implementations into the Element Registry,
then provides focus management, hit-testing, dirty-rect repaint,
action dispatch, shortcut registration, and the subscription-driven
reactive loop.  Operates directly on the UIDL element tree with no
DOM intermediary.

```forth
REQUIRE tui/uidl-tui.f
```

`PROVIDED akashic-tui-uidl-tui` — safe to include multiple times.

---

## Table of Contents

- [Design Overview](#design-overview)
- [Sidecar Layout](#sidecar-layout)
- [Sidecar Field Accessors](#sidecar-field-accessors)
- [Style Packing](#style-packing)
- [Proxy Region](#proxy-region)
- [Widget Materialization](#widget-materialization)
- [Lifecycle](#lifecycle)
- [Focus Management](#focus-management)
- [Hit Testing](#hit-testing)
- [Paint & Layout](#paint--layout)
- [Positioned Element Resolution](#positioned-element-resolution)
- [Resolved Projection State](#resolved-projection-state)
- [Subscription Wiring](#subscription-wiring)
- [Event Dispatch](#event-dispatch)
- [Dialog Management](#dialog-management)
- [Actions & Shortcuts](#actions--shortcuts)
- [Dynamic DOM Mutation](#dynamic-dom-mutation)
- [Attribute Mutation](#attribute-mutation)
- [Checked Menu Items](#checked-menu-items)
- [Widget Attachment](#widget-attachment)
- [Element Region Accessor](#element-region-accessor)
- [Automatic Dirty Propagation](#automatic-dirty-propagation)
- [CSS Style Attributes](#css-style-attributes)
- [Element-Specific Rendering](#element-specific-rendering)
- [Guard Wrappers](#guard-wrappers)
- [Quick Reference](#quick-reference)
- [Cookbook](#cookbook)
- [See Also](#see-also)

---

## Design Overview

| Principle | Detail |
|---|---|
| **One sidecar per element** | Every UIDL element receives a 96-byte sidecar in a parallel array, indexed by pool position. |
| **No DOM intermediary** | The backend reads UIDL elements directly — no N.AUX, no DOM node walk. |
| **Adapter, not materialization** | Most widget types (status, split, scroll) are rendered inline by adapter words that read UIDL attributes. Only `tree`, `tabs`, `input`, `textarea`, and `media` allocate widget state. |
| **Sidecar wptr** | The `+48` cell in each sidecar holds an optional widget-struct pointer (tree widget, input, textarea, media widget, manually attached widget) or mini state block (tabs active index). `+80` records whether that pointer belongs to UIDL or the caller. Zero `wptr` means "no widget state". |
| **Proxy region** | A single static 40-byte region (`_UTUI-PROXY-RGN`) is synced from sidecar geometry before calling widget `_*-DRAW` / `_*-HANDLE`. Safe because the TUI is single-threaded. |
| **Dynamic DOM** | `UTUI-ADD-ELEM` and `UTUI-REMOVE-ELEM` wrap the base UIDL tree operations with sidecar allocation, style resolution, materialization, and dirty propagation. Apps manipulate the tree like JavaScript's `appendChild` / `removeChild`. |
| **Auto-dirty** | `_UTUI-NEEDS-PAINT` flag is set by any DOM / widget mutation. The shell converts this to `ASHELL-DIRTY!` at tick and paint time — apps never call `ASHELL-DIRTY!`. |
| **Derived projection** | An optional composition-installed adapter observes the same UIDL/UCTX lifecycle. UIDL-TUI owns visibility, publish, quiesce, and final detach; applications and hosts do not select or name a renderer. |
| **Neutral resolved state** | Projection code reads resolved geometry and explicit style through a copied 72-byte public record. The record contains no sidecar pointer, widget state, renderer identity, or packed TSC word. |
| **Shared label value** | CELL label paint calls `UIDL-TEXT@`, the same neutral value resolver used by UIDL semantic snapshots. Each render hook remains inside nested UIDL, LEL, and state observations through borrowed-value consumption and the clean mark; the outer UIDL observation also excludes semantic scratch writers. Binding precedence and string/integer/boolean coercion therefore do not vary by output path. Snapshots copy exact current text; renderer allocation is derived below UIDL and can never truncate or reject CELL output. |
| **Packed style is internal** | FG (8 bits) + BG (8 bits) + attrs (16 bits) + text-align (2 bits) + position (2 bits) + z-index (8 bits) are packed into one sidecar cell at `+40`. Public resolved-state capture decodes the relevant values into explicit fields instead of making this encoding part of another ABI. |
| **CSS inheritance** | `_UTUI-RESOLVE-STYLES-REC` propagates inheritable properties (fg, bg, attrs, text-align — bits 0-33) from parent to child before resolving the child's `style=`. Non-inheritable properties (position, z-index) are preserved from prelayout. |
| **Registry patching** | `UTUI-INSTALL-XTS` sets render/event/layout XTs via the public `EL-SET-RENDER` / `EL-SET-EVENT` / `EL-SET-LAYOUT` API and `UIDL-T-*` type-id constants. Each chrome element type gets its own adapter. External code uses the same API — no library modification needed. |
| **Guard safety** | When `GUARDED` is defined, all public words are serialized through `_utui-guard`. |

---

## Sidecar Layout

Each sidecar is 96 bytes (12 cells), stored in the parallel array
`_UTUI-SIDECARS` (capacity: 256 elements).

| Offset | Field | Type | Description |
|--------|-------|------|-------------|
| +0 | `flags` | bitfield | HAS / VIS / FOC / HIDE and shared sidecar flags |
| +8 | `row` | u | Computed screen row |
| +16 | `col` | u | Computed screen column |
| +24 | `width` | u | Width in character cells |
| +32 | `height` | u | Height in character cells |
| +40 | `style` | packed | FG(8), BG(8), attrs(16), text-align(2), position(2), z-index(8) |
| +48 | `wptr` | address | Widget struct pointer or mini state block (0 = none) |
| +56 | `padding` | packed | PT(8), PR(8), PB(8), PL(8) in bits 0-31 |
| +64 | `offsets` | packed | top(16s), right(16s), bottom(16s), left(16s) |
| +72 | `margin` | packed | MT(8), MR(8), MB(8), ML(8) in bits 0-31 |
| +80 | `wowner` | enum | 0 = UIDL-owned allocation, 1 = caller-owned attachment |
| +88 | `runtime` | bitfield | UIDL-TUI runtime state; bit 0 persistently suppresses paint without changing layout participation, and bit 1 is a menu item's checked state |

### Sidecar Flag Bits

| Constant | Value | Description |
|----------|-------|-------------|
| `_UTUI-SCF-HAS` | 1 | Sidecar allocated |
| `_UTUI-SCF-VIS` | 2 | Visible |
| `_UTUI-SCF-FOC` | 4 | Focused |
| `_UTUI-SCF-HIDE` | 128 | display:none |

### Element → Sidecar Mapping

```forth
_UTUI-SC-IDX   ( elem -- idx )   \ (elem - _UDL-ELEMS) / _UDL-ELEMSZ
_UTUI-SIDECAR  ( elem -- sc )    \ idx * 96 + _UTUI-SIDECARS
```

`_UTUI-ELEM-BASE` is set to `_UDL-ELEMS` during `UTUI-LOAD`.

---

## Sidecar Field Accessors

All take a sidecar address.

### Getters — `( sc -- value )`

| Word | Field |
|------|-------|
| `_UTUI-SC-ROW@` | screen row |
| `_UTUI-SC-COL@` | screen column |
| `_UTUI-SC-W@` | width |
| `_UTUI-SC-H@` | height |
| `_UTUI-SC-STYLE@` | packed style |
| `_UTUI-SC-FLAGS@` | flags |
| `_UTUI-SC-WPTR@` | widget pointer / state block |

### Setters — `( value sc -- )`

| Word | Field |
|------|-------|
| `_UTUI-SC-ROW!` | screen row |
| `_UTUI-SC-COL!` | screen column |
| `_UTUI-SC-W!` | width |
| `_UTUI-SC-H!` | height |
| `_UTUI-SC-STYLE!` | packed style |
| `_UTUI-SC-FLAGS!` | flags |
| `_UTUI-SC-WPTR!` | widget pointer / state block |

### Predicates

| Word | Stack | Description |
|------|-------|-------------|
| `_UTUI-SC-VIS?` | `( sc -- flag )` | Is the VIS flag set? |

---

## Style Packing

A single cell encodes foreground, background, attributes, and
layout-affecting properties:

```
bits  0– 7:  FG colour index   (0–255)
bits  8–15:  BG colour index   (0–255)
bits 16–31:  Cell attributes    (bold, italic, etc.)
bits 32–33:  text-align         (0=left, 1=center, 2=right)
bits 34–35:  position           (0=static, 1=absolute, 2=fixed)
bits 36–43:  z-index            (unsigned 0–255)
bits 44–51:  shared border index
bits 52–63:  reserved
```

| Word | Stack | Description |
|------|-------|-------------|
| `_UTUI-PACK-STYLE` | `( fg bg attrs -- packed )` | Pack three values (bits 0-31) |
| `_UTUI-UNPACK-STYLE` | `( packed -- fg bg attrs )` | Extract fg, bg, attrs |
| `_UTUI-APPLY-STYLE` | `( sc -- )` | Read sidecar style and call `DRW-STYLE!` |
| `_UTUI-INHERIT-MASK` | `( -- mask )` | Constant `0x3FFFFFFFF` — inheritable bits |

Default style: `253 236 0` (light gray on dark gray, no attributes).

### CSS Inheritance

`_UTUI-RESOLVE-STYLES-REC` performs a preorder depth-first walk.
After resolving a parent's own `style=`, the inheritable bits
(fg, bg, attrs, text-align — bits 0-33) are copied into each
child's sidecar *before* resolving the child's `style=`.
Non-inheritable properties (position bits 34-35 and z-index bits 36-43)
are preserved from the prelayout pass.

This means:
- A child with no `style=` inherits its parent's fg/bg/attrs/text-align
- A child with `style="color:1"` overrides only fg; bg and attrs inherit
- Inheritance flows through arbitrary depth
- The root element receives `_UTUI-DEFAULT-STYLE` (fg=253, bg=236, no attrs)

### Public Style Accessors

Convenience words to read the resolved style from an element
(available after `UTUI-LOAD` returns):

| Word | Stack | Description |
|------|-------|-------------|
| `UTUI-SC-FG@` | `( elem -- fg )` | Computed foreground colour (0-255) |
| `UTUI-SC-BG@` | `( elem -- bg )` | Computed background colour (0-255) |
| `UTUI-SC-ATTRS@` | `( elem -- attrs )` | Computed attributes (bold, etc.) |

```forth
S" status" UTUI-BY-ID ?DUP IF
    DUP UTUI-SC-FG@ .    \ e.g. 75
    UTUI-SC-BG@ .        \ e.g. 234
THEN
```

---

## Proxy Region

```forth
CREATE _UTUI-PROXY-RGN-MEM  _RGN-DESC-SIZE 7 + ALLOT
_UTUI-PROXY-RGN-MEM 7 + -8 AND CONSTANT _UTUI-PROXY-RGN
```

A single cell-aligned static region shared by all materialized widgets. Before
calling any widget's `_*-DRAW` or `_*-HANDLE`, the proxy is synced
from the current sidecar:

```forth
_UTUI-SYNC-PROXY  ( sc -- )
```

Copies row, col, height, width from the sidecar into
`_UTUI-PROXY-RGN` and parents the proxy to the UIDL document region. The
proxy is then passed to `RGN-USE`, so widget draw code keeps its own
region-relative coordinate origin while the region layer intersects its
screen-absolute clip with the document on all four edges.

Tree and other materialized widgets store `_UTUI-PROXY-RGN` as
their `WDG-REGION` (+8).

---

## Action buttons

Give an action a label and a command, for example
`<action text="Run" do="submit" default="true"/>`. The toolbar supplies
the rectangle. The cell renderer adds brackets when they fit. The rich
renderer receives the label and button state through the ordinary
[snapshot](uidl-dialog-snapshot.md). Both routes dispatch the same
command. `disabled="true"` keeps the button visible and prevents
activation. `default="true"` identifies the primary action. An action
with just a command and key binding stays out of the layout.

## Widget Materialization

Five types of UIDL elements need heap-allocated state beyond the
sidecar (tree, tabs, input, textarea, media); a caller may also attach its
own borrowed widget:

| Element | wptr contents | Size | Lifecycle |
|---------|---------------|------|-----------|
| `<tree>` | Full `TREE-NEW` widget struct | 168 bytes, plus its expanded-key set | `TREE-NEW` at load, `TREE-FREE` at detach |
| `<tabs>` | 8-byte state block (1 cell: active index) | 8 bytes | `ALLOCATE` at load, `FREE` at detach |
| `<input>` | `INP-NEW` widget struct + 256-byte buffer | varies | `INP-NEW` at load/add, free buffer+struct at detach/remove |
| `<textarea>` | `TXTA-NEW` widget struct + 4096-byte buffer | varies | `TXTA-NEW` at load/add, free buffer+struct at detach/remove |
| `<media>` | `MEDIA-NEW` widget struct, its views sized to the file shown, from `MEDIA-HEAP` | varies | `MEDIA-NEW` at load/add, `MEDIA-FREE` at detach/remove |
| `<region>` (manual) | Any widget attached via `UTUI-WIDGET-SET` | varies | App owns and frees it; UIDL only clears the borrowed pointer |

All other element types (status, split, scroll, dialog, etc.) use
inline adapters that read UIDL attributes directly — `wptr` stays 0.

### _UTUI-MATERIALIZE-ONE — `( elem -- )`

Materialize a single element by type dispatch.  Used by both the bulk
`_UTUI-MATERIALIZE` walk and the dynamic `UTUI-ADD-ELEM`.

| Type | Action |
|------|--------|
| tree | Sync proxy region, `TREE-NEW` with 5 UIDL callbacks, store at wptr |
| input | Allocate 256-byte buffer, `INP-NEW`, set text=/placeholder= attrs |
| textarea | Allocate 4096-byte buffer, `TXTA-NEW`, set text= attr |
| media | `MEDIA-NEW` on the proxy region with `MEDIA-HEAP`; a visual `<rep>` with `src=` opens that file from the place given by `UTUI-FILES!`, its `text=` the pictures' text alternative |
| tabs | Allocate 8 bytes, zero (active = 0) |
| other | No-op |

### _UTUI-DEMATERIALIZE-ONE — `( elem -- )`

Release the widget attached to a single element. Used by both the bulk
`_UTUI-DEMATERIALIZE` and `UTUI-REMOVE-ELEM`. UIDL-owned pointers are
freed by element type; caller-owned pointers installed with
`UTUI-WIDGET-SET` are only detached.

| Type | Action |
|------|--------|
| tree | `TREE-FREE` |
| input / textarea | `FREE` buffer (widget+40), `FREE` descriptor |
| media | `MEDIA-FREE`: close the file, free its views and descriptor |
| other | `FREE` (generic heap block) |
| caller-owned | Clear `wptr`; do not dereference or free |

Always zeroes the `wptr` and returns its ownership marker to the UIDL default.

### _UTUI-MATERIALIZE — `( -- )`

DFS walk of the UIDL tree after layout.  For each element:
- **tree:** syncs proxy region, calls `TREE-NEW` with five UIDL
  tree-walk callbacks (`_UTUI-TREE-CHILD`, `_UTUI-TREE-NEXT`,
  `_UTUI-TREE-LABEL`, `_UTUI-TREE-LEAF?`, `_UTUI-TREE-KEY`), stores
  widget at wptr.
- **tabs:** allocates 8 bytes, zeroes it (active = 0), stores at wptr.
- **input:** `_UTUI-MAT-INPUT` allocates a 256-byte buffer, creates the input
  widget, and applies `text=` and `placeholder=`.
- **textarea:** `_UTUI-MAT-TXTA` creates the textarea widget and applies
  `text=` from UIDL attributes.
- **media:** `_UTUI-MAT-MEDIA` creates the media widget
  ([media.md](widgets/media.md)).  An authored visual `<rep src=...>` shows
  that file from the place the document's files are read from, with the
  rep's `text=` as the pictures' text alternative; otherwise the app gives
  it a file with `MEDIA-OPEN-VFS` through `UTUI-WIDGET@`.  `UTUI-FILES!
  ( place | 0 -- )` names that place for the documents loaded after it.
  `ASHELL-LOAD-UIDL` names the place it read the document from for the
  length of the load, which for an app is its origin; a document loaded
  with no place opens no `src` file.

Called by `UTUI-LOAD` after `UTUI-RELAYOUT`.

### _UTUI-DEMATERIALIZE — `( -- )`

DFS walk.  For each element whose wptr ≠ 0:
- **UIDL-owned tree:** calls `TREE-FREE`.
- **other UIDL-owned state:** releases it according to element type.
- **caller-owned attachment:** clears the borrowed pointer without freeing it.
- Zeroes the wptr cell.

Called by `UTUI-DETACH` before `_UTUI-SC-CLEAR-ALL`.

### UIDL Tree Callbacks

These adapt UIDL traversal to the tree widget's callback protocol:

| Word | Stack | Description |
|------|-------|-------------|
| `_UTUI-TREE-CHILD` | `( node -- child\|0 )` | → `UIDL-FIRST-CHILD` |
| `_UTUI-TREE-NEXT` | `( node -- sib\|0 )` | → `UIDL-NEXT-SIB` |
| `_UTUI-TREE-LABEL` | `( node -- addr len )` | `label=` attr, fallback `text=`, fallback `"?"` |
| `_UTUI-TREE-LEAF?` | `( node -- flag )` | `UIDL-FIRST-CHILD 0=` |
| `_UTUI-TREE-KEY` | `( parent-key node -- key )` | The element's index plus one: nonzero, unique and stable while the document is loaded |

---

## Lifecycle

### UTUI-LOAD — `( xml-a xml-u rgn -- flag )`

Parse a UIDL XML document and prepare the TUI backend:

1. Store root region
2. Call `UIDL-PARSE`
3. Set `_UTUI-ELEM-BASE` to pool base
4. Clear sidecars and action table
5. Run `UTUI-RELAYOUT` (compute geometry for all elements)
6. Run `_UTUI-MATERIALIZE` (allocate tree/tabs/input/textarea/media state)
7. Wire subscriptions (`_UTUI-WIRE-SUBS`)
8. Set initial focus via `UTUI-FOCUS-NEXT`

Returns `-1` on success, `0` on parse failure.

A document's media read the files their `src` names from the place
`UTUI-FILES! ( place | 0 -- )` last named; `ASHELL-LOAD-UIDL` names the
place it read the document from for the length of its load.

A successful load establishes only the authoritative UIDL document. An outer
composition may then call the private `_UTUI-PROJECTION-ATTACH` with a
call-borrowed document binding; `UTUI-LOAD` neither selects an adapter nor
retains that binding.

### Optional projection lifecycle

The ordinary lower-layer lifecycle is renderer-neutral:

| Word | Stack | Description |
|------|-------|-------------|
| `UTUI-VISIBLE!` | `( visible -- )` | Store document visibility and immediately synchronize projection geometry. A false value supplies no region to the adapter. |
| `UTUI-QUIESCE` | `( -- status )` | Cross the retryable pre-shutdown source barrier. Success prevents later publish or relayout callbacks while preserving the token needed for final detach. |
| `UTUI-DETACH` | `( -- )` | Sole public final-detach entry. It requires projection detach to succeed before clearing any UIDL-owned state. |

Composition alone installs and enters the adapter through
`_UTUI-PROJECTION-ADAPTER! ( context attach project relayout quiesce detach -- flag )`
and `_UTUI-PROJECTION-ATTACH ( document-binding visible -- status )`. Both are
private `_UTUI-` words: Desk, app-shell, applet-host, and applications do not
call them. There are no renderer-named compatibility aliases and no public
projection-status getter; hosts act on the status returned by the lifecycle
operation they invoke. A relayout callback occurs only after prelayout,
ordinary layout, resolved styles, positioned-element resolution, and final
open-menu geometry have all completed.

An optional composition-owned `_UTUI-PAINT-LAYER-OBSERVER!` installs one pure
`( elem -- replaceable? )` classifier. Each ordinary element render invokes
it inside the same UIDL/LEL/state observation. Selected paint uses the generic
replacement-layer scope, preserving the screen's underlying ordinary pixels
without changing the fallback draw. Classifying each render also covers dirty
children under clean overlay parents. The observer retains no element pointers,
does not paint or yield, and is not stored in UCTX or called by applications.

### UTUI-DETACH — `( -- )`

Tear down the TUI backend:

1. Quiesce if necessary and complete the private projection-adapter detach;
   any refusal throws before UIDL state changes
2. Run `_UTUI-DEMATERIALIZE` (free UIDL-owned state and detach borrowed widgets)
3. Clear sidecars
4. Clear action table and shortcut table
5. Reset subscriptions
6. Zero focus, loaded flag, root region, and projection lifecycle state

### UTUI-BIND-STATE — `( st -- )`

Bind a state-tree instance.  All `bind=` and `when=` expressions
will evaluate against this state tree.

### UTUI-INSTALL-XTS — `( -- )`

Set render/event/layout execution tokens for all chrome element types
using the public `EL-SET-RENDER` / `EL-SET-EVENT` / `EL-SET-LAYOUT`
API with `UIDL-T-*` type-id constants (e.g. `UIDL-T-TABS`,
`UIDL-T-SPLIT`, `UIDL-T-STATUS`, `UIDL-T-TREE`, `UIDL-T-SCROLL`,
`UIDL-T-DIALOG`, `UIDL-T-MENU`, `UIDL-T-TOAST`, etc.).
Called once at load time.

> **Historical note:** Before the extensibility refactor this word
> used private `_UTUI-INST-R/E/L` helpers that performed string
> lookups.  Those helpers have been deleted; all registration now
> goes through the type-id based public API.

### UTUI-WIDGET@ — `( elem -- wptr | 0 )`

Return the widget struct pointer stored in the element's sidecar
`wptr` cell (+48).  Returns 0 if the element has no materialized
widget.  Useful for accessing widget-specific state (e.g. obtaining
a textarea's cursor position via `TXTA-CURSOR-LINE`).

> **Note:** Widget pointers are only valid after the first
> `UTUI-PAINT` call, which triggers materialization.  Calling
> `UTUI-WIDGET@` before painting returns 0.

---

## Focus Management

| Word | Stack | Description |
|------|-------|-------------|
| `UTUI-FOCUS` | `( -- elem\|0 )` | Get currently focused element |
| `UTUI-FOCUS!` | `( elem -- )` | Set focus to element; updates sidecar FOC flags |
| `UTUI-FOCUS-NEXT` | `( -- )` | Advance focus to next focusable element (DFS order) |
| `UTUI-FOCUS-PREV` | `( -- )` | Move focus to previous focusable element |

Focusability is determined by the `EL-F-FOCUS` bit in the element's
registry definition, and an element with a mounted widget is focusable as
well. An element authored `focusable=false` is never focusable: neither a
press nor Tab moves focus to it, and a press still goes to its mounted
widget. Pad's tab strip is one, so a click on a tab leaves the keys with
the editor. `UTUI-FOCUS!` clears the old element's FOC flag and sets the
new one's.

---

## Hit Testing

### UTUI-HIT-TEST — `( row col -- elem | 0 )`

Walk all elements and return the deepest (last in DFS order) whose
sidecar geometry contains the given screen coordinates.  Returns 0
if no element is hit.

---

## Paint & Layout

### UTUI-INVALIDATE — `( -- )`

Mark the whole document for the next `UTUI-PAINT` without requesting a shell
repaint.  It sets the root's dirty flag directly, and a dirty root marks its
children as it paints, so every element repaints.  A caller uses it when it
repaints a document that something else drew over, as the applet host does
for an overlay slot through `ASHELL-REPAINT-CHILD`.

### UTUI-PAINT — `( -- )`

Full repaint cycle:

1. Publish the optional derived projection from the same authoritative dirty
   state that CELL will consume.
2. Activate the document region and render with document-relative coordinates.
   Materialized widgets retain their own local coordinate origin through a
   document-parented proxy, while partially off-tile output is clipped to the
   UIDL root on the top, left, bottom, and right rather than the full screen.
3. Walk UIDL in two passes: normal flow first, then sorted overlay groups.
   Invisible ancestors and closed menus prune their complete subtrees in both
   passes.
4. Restore `RGN-ROOT` after the complete paint cycle.

### UTUI-SERVICE — `( -- worked? )`

Work that no input announces. Each `<media>` element whose picture is still
decoding, or whose document needs a part read or a picture's file made,
advances one bounded slice (`MEDIA-SERVICE`). A media widget whose view
changed counts the change in its own revision, which asks for a paint, and
the paint pass repaints its element, which nothing marks. Returns true when any
slice ran, so the caller's loop takes another pass instead of sleeping, and
returns false at once when no picture anywhere is decoding (`PICT-WORK?`)
and no document view has work (`DOCV-WORK?`). The app
shell calls it each pass for its document, and `AHOST-SERVICE` for each
applet's, with that document's context active.

### UTUI-RELAYOUT — `( -- )`

Recompute the complete resolved layout/style state for all elements. Every
relayout uses this order:

1. Clear the previously derived geometry/style fields while preserving mounted
   widget ownership, focus, explicit hidden state, and AUX6 runtime visibility
2. Prelayout style resolution (`display`, `position`, box model, and other
   layout inputs)
3. Normal layout against the root region (`dock`, `flex`, `stack`, `flow`,
   `grid`, and custom layout words)
4. Resolved styles (palette colours, attributes, alignment, and
   z-index)
5. Absolute and fixed positioning
6. Final open-menu overlay geometry, admitted row placement, and effective
   z-index. Items and separators may occupy rows; only items enter keyboard
   navigation. `when=false`, `display:none`, positioned, and unsupported
   children gain neither dropdown rows nor visibility. Every row keeps a
   two-cell mark column before its text, so a dropdown is its widest label
   and six cells wide.
7. Projection geometry notification

The projection callback therefore never observes a mixture of new flow
geometry and stale resolved style or positioned geometry. Layout-specific
handlers include:

| Handler | Element | Behaviour |
|---------|---------|-----------|
| `_UTUI-LAYOUT-TABS` | `<tabs>` | Horizontal tab bar + content pane |
| `_UTUI-LAYOUT-MBAR` | `<menubar>` | Horizontal layout: each `<menu>` child placed at parent row, advancing column by label-length + 2, height 1 |
| `_UTUI-LAYOUT-DLG` | `<dialog>` | Keeps the rectangle its parent gives it; inside its frame a leaf child takes a row and a container the rows the children after it leave, a row at least |

The ordinary stack layout reserves a row for every leaf child, so a
container after a leaf loses that leaf's row a second time: a document of
a menu bar, a body and a status bar leaves a blank row under its status
bar. The dialog layout counts only the children after a container.

---

## Positioned Element Resolution

After flow layout (§7/§11) and style resolution (§16b), positioned elements
are resolved by `_UTUI-RESOLVE-POSITIONED` (§7b). During flow layout,
elements with `position: absolute` or `position: fixed` are skipped — they
don't participate in normal flow. This pass places them after all static
geometry is known and before projection receives its geometry notification.

### Coordinate Frames

| Position | Reference Frame |
|----------|----------------|
| `absolute` (1) | Parent sidecar row/col.  Falls back to root region if no parent. |
| `fixed` (2) | Root region row/col (screen-relative). |

### Offset Application

The four CSS offsets (`top`, `right`, `bottom`, `left`) are stored as
signed 16-bit values packed into the sidecar `+64` cell.  After
determining the reference frame:

- **Row** = base-row + top-offset
- **Col** = base-col + left-offset
- **Width**: explicit CSS width if set, else `parent-width − left − right` (min 1)
- **Height**: explicit CSS height if set, else `parent-height − top − bottom` (min 1)

### Internal Words

| Word | Stack | Description |
|------|-------|-------------|
| `_UTUI-RESOLVE-POS-ELEM` | `( elem -- )` | Resolve one element.  No-op for `position: static`. |
| `_UTUI-RESOLVE-POSITIONED` | `( -- )` | DFS walk; call `_UTUI-RESOLVE-POS-ELEM` on every element. |

This is part of every `UTUI-RELAYOUT`, including the initial relayout during
`UTUI-LOAD`; materialization follows the complete initial pipeline.

---

## Resolved Projection State

UIDL-TUI publishes resolved layout and style through a renderer-neutral,
copied record. Optional projection adapters consume this seam; they do not
read `_UTUI-SIDECAR`, retain a TSC address, or copy the packed TSC style cell.
Consequently the candidate ABI is independent of the internal sidecar layout
and of any CELL-versus-rich rendering choice.

### Status

| Constant | Value | Meaning |
|----------|------:|---------|
| `UTUI-RESOLVED-S-OK` | 0 | The element has a complete resolved layout/style state. |
| `UTUI-RESOLVED-S-UNAVAILABLE` | 1 | The element is valid and live but currently has no resolved `HAS` sidecar. This is normal for a descendant of an unlaid-out hidden subtree. |
| `UTUI-RESOLVED-S-INVALID` | 2 | Element identity, resolved style, destination span, capacity, or storage aliasing is invalid. |

`UTUI-RESOLVED-STATUS-VALID? ( status -- flag )` recognizes exactly these three
values. On a non-OK capture, the returned visibility flag is zero. Validation
and resolution failures detected before publication leave the destination
unchanged. A trapped memory fault during the record's sequential stores also
returns `INVALID`, but cannot promise that an already completed store is
rolled back; callers must supply valid writable storage.

### Copied record

`UTUI-RESOLVED-BYTES ( -- bytes )` returns 72. The record consists of
nine explicit cells:

| Offset | Field | Meaning |
|-------:|-------|---------|
| +0 | `row` | Absolute screen row |
| +8 | `column` | Absolute screen column |
| +16 | `height` | Resolved height in cells |
| +24 | `width` | Resolved width in cells |
| +32 | `foreground` | Resolved foreground palette index |
| +40 | `background` | Resolved background palette index |
| +48 | `attributes` | Explicit non-glyph style attributes |
| +56 | `horizontal alignment` | Left, centre, or right alignment |
| +64 | `z-index` | Effective paint-group z-index |

The record contains no pointer or borrowed string. In particular, the TSC
widget pointer, ownership state, padding/offset packing, position bits, and
glyph-only CELL state cannot escape through this API. Palette indices are the
resolved UIDL-TUI palette values; renderer-specific colour conversion is
a later materialization concern.

The rectangle is always the full absolute sidecar rectangle. It is never
clipped to the root region: a partially clipped, fully offscreen, zero-width,
or zero-height element retains its truthful geometry whenever capture returns
`UTUI-RESOLVED-S-OK`.

### Capture and validation

| Word | Stack | Description |
|------|-------|-------------|
| `UTUI-ELEM-RESOLVED-STATE@` | `( elem -- visible status )` | Return effective paintability without copying the record. |
| `UTUI-ELEM-RESOLVED-CAPTURE` | `( elem destination available -- visible status )` | Copy one complete record when status is OK. |
| `UTUI-RESOLVED-VALID?` | `( record available -- flag )` | Validate a copied record and its available byte count. |
| `UTUI-RESOLVED-OBSERVE` | `( i*x xt -- j*x )` | Run a compound reader under one UIDL-TUI observation. |
| `UTUI-RESOLVED-TREE-EACH` | `( visitor-xt -- status )` | Visit the complete live tree once in authored preorder under one coherent resolved-state observation. |
| `UTUI-RESOLVED-TYPE-EACH` | `( type visitor-xt -- status )` | Visit the live elements of one type in pool order, each resolved alone from itself to the root as the tree walk resolves it. |
| `UTUI-HOLD` | `( i*x xt -- j*x )` | Run a reader that makes several observations of one document with the document's relations checked once for all of them. |
| `UTUI-STORAGE-DISJOINT?` | `( a u -- flag )` | Validate that a caller span is nonempty, nonwrapping, and disjoint from UIDL-TUI, UIDL, state-tree, and active root-region storage. |

The destination passed to capture must provide at least
`UTUI-RESOLVED-BYTES` bytes and satisfy `UTUI-STORAGE-DISJOINT?`. Validation,
storage preflight, source resolution, and the final copy are exception-contained:
a fault returns false or `UTUI-RESOLVED-S-INVALID` and scrubs capture scratch.
Ordinary validation failures occur before any destination store.
Compound projection reads use `UTUI-RESOLVED-OBSERVE`, so resolved projection
state and all copied records come from one serialized UIDL-TUI state rather
than separate sidecar observations.

The tree visitor has this stack effect:

```
( elem source-index sibling-ordinal local-visible effective-visible
  resolved available -- )
```

Each live element is visited exactly once in authored preorder, including
elements that occupy non-contiguous stable pool indices after mutation. The
walk rejects duplicate visits, unreachable live entries, invalid parent
backlinks, cycles, and malformed resolved state. `elem` and `resolved` are
call-borrowed. The visitor must synchronously copy any value it retains and
must not yield, mutate UIDL or application state, or invoke lifecycle or action
callbacks.

Recursive tree observation and the single-element resolved-state readers are
refused with `UTUI-RESOLVED-S-INVALID` while the visitor is active. This keeps
the borrowed record and root geometry stable for the complete traversal;
ordinary neutral UIDL semantic reads remain available inside the callback.

`available` is exactly `UTUI-RESOLVED-BYTES` when the complete resolved lineage
is available. A live descendant of an unlaid-out subtree is still visited, but
receives zero `available`, a zeroed borrowed record, and false effective
visibility. The visitor can therefore validate the whole neutral hierarchy in
one pass without treating an ordinary unavailable sidecar as malformed.

The returned `visible` flag means effective paintability, not merely the
element's local VIS bit. It requires all of the following:

- the element and every ancestor are visible;
- the element is not a suppressed descendant of a closed menu; and
- its full rectangle has a positive-area intersection with the root region.

Partial clipping therefore preserves `visible`, while zero-area and wholly
offscreen rectangles do not. This visibility result is separate from record
availability: an OK record can truthfully describe geometry that is not
currently paintable.

The tree visitor reports both meanings. `effective-visible` is the same
paintability result described above. `local-visible` is renderer-neutral local
application visibility. For ordinary elements it follows the sidecar
visibility predicate. For an admitted menu item or separator it deliberately
ignores the VIS bit cleared merely because its menu is closed, while still
honouring `when`, `display:none`, `visibility:hidden`, runtime hiding, and menu
row admission. A retained menu can consequently remain a truthful high-level
control while its dropdown is not currently painted.

The recorded z-index is also effective. Descendants inherit the outermost
ancestor whose dialog or positive z causes Pass 1 to defer that subtree; this
is paint-group order, not the numeric maximum of descendant z values. Document
minimize/restore remains a projection-lifecycle state controlled by
`UTUI-VISIBLE!`; it is not baked into per-element visibility or the copied
resolved record.

---

## Subscription Wiring

`_UTUI-WIRE-SUBS` (§12) performs a depth-first walk of the entire
UIDL tree, registering two things per element:

1. **Reactive bindings** — if the element has a `bind=` attribute,
   `UIDL-SUBSCRIBE` is called so the element re-evaluates when the
   bound state-tree key changes.
2. **Keyboard shortcuts** — if the element has a `key=` attribute,
   `_UTUI-REG-SHORTCUT` parses the key descriptor (e.g.
   `"Ctrl+S"`, `"Alt+F1"`) and adds the element to the shortcut
   table.

Both the subscription pool and shortcut table are cleared at the
start of the walk (`UIDL-RESET-SUBS`, `_UTUI-SHORT-CLEAR`), so
wiring is idempotent and safe to re-run.

### Key Descriptor Format

The `key=` attribute accepts descriptors like:

```
key="Ctrl+S"        → Ctrl modifier + 's'
key="Alt+F1"        → Alt modifier + F1
key="Enter"         → Enter, no modifier
key="Ctrl+Shift+Z" → Ctrl+Shift + 'z'
```

Modifier prefixes (`Ctrl+`, `Alt+`, `Shift+`) are stripped and
ORed into a modifier mask.  The remainder is matched against named
keys (`F1`–`F12`, `Tab`, `Enter`, `Escape`, `Delete`, `Insert`,
`Home`, `End`, `PageUp`, `PageDown`, arrow keys) or taken as a
literal character code.

### Internal Words

| Word | Stack | Description |
|------|-------|-------------|
| `_UTUI-WIRE-SUBS` | `( -- )` | DFS walk: subscribe bindings + register shortcuts. |
| `_UTUI-REG-SHORTCUT` | `( elem -- )` | Parse `key=` attr and add to shortcut table (max 64). |
| `_UTUI-SHORT-MATCH` | `( key-code mod-mask -- elem \| 0 )` | Look up a shortcut match. |
| `_UTUI-SHORT-CLEAR` | `( -- )` | Zero-fill the shortcut table. |

Called once during `UTUI-LOAD`, after materialization.

### UTUI-DISPATCH-KEY — `( ev -- handled? )`

1. Tab and Shift+Tab move focus, and so do the arrows when the focused
   element has no mounted widget of its own
2. Escape closes an open menu, before any shortcut sees it, so an
   application may bind Escape to a cancel of its own
3. Check global shortcut table
4. If focused element exists, call its `event-xt` from the registry;
   Enter or Space on a focusable element fires its `do=` action
5. Return `-1` if consumed, `0` otherwise

### UTUI-DISPATCH-MOUSE — `( row col btn -- handled? )`

1. `UTUI-HIT-TEST` to find element under cursor
2. If found and focusable, set focus and dispatch click event
3. Return `-1` if consumed, `0` otherwise

---

## Dialog Management

A `<dialog>` is a framed container. It keeps the rectangle its parent's
layout gives it, so a document whose root holds only a dialog is that
dialog. It paints its background, a single-line frame and its title (the
`title` attribute) on the frame's top edge, and its children stack inside
the frame. Its leading `<label>` children, one row each, are its message;
the children after them are its contents. Like any dialog it paints in the
overlay pass, at z 255 unless its style says otherwise. Desk's own screens
are such documents.

| Word | Stack | Description |
|------|-------|---------|
| `UTUI-SHOW-DIALOG` | `( id-a id-l -- )` | Legacy wrapper — delegates to `UTUI-SHOW` |
| `UTUI-HIDE-DIALOG` | `( id-a id-l -- )` | Legacy wrapper — delegates to `UTUI-HIDE` |
| `UTUI-EACH-ELEM` | `( xt -- )` | Run `xt ( elem -- )` on every element, each before its children; `xt` must not change the tree |
| `UTUI-DIALOG-REVISION` | `( -- n )` | A revision that grows whenever a dialog is laid out or its title or one of its labels is set; a capture of a dialog element takes it |

---

## Overlay System

Any UIDL element with `z-index > 0` or type `<dialog>` is treated
as an overlay.  Overlays are managed via `UTUI-SHOW` / `UTUI-HIDE`
(generic versions, not dialog-specific).

### UTUI-SHOW — `( id-a id-l -- )`

Show an overlay element by string ID:

1. Save current focus to `_UTUI-SAVED-FOCUS`
2. Set `VIS` flag on the element and all its descendants
3. Mark the entire subtree dirty for repaint
4. Move focus to the first focusable descendant (if any)

### UTUI-HIDE — `( id-a id-l -- )`

Hide an overlay element by string ID:

1. Snapshot the overlay's bounding rectangle
2. Clear `VIS` flag on the element and all its descendants
3. Dirty-rect scan: mark all visible base-layer elements whose
   bounding rect overlaps the overlay as dirty
4. Clear the overlay's screen area (`DRW-CLEAR-RECT`)
5. Restore focus to the saved element (if it's still visible)

### A document's overlay, for projection

A document may show one foreground overlay its own paint draws over it:
the prompt it opened, painted as its overlay field, or the dialog it asked,
which its host paints after everything the document paints. An optional
projection reads where that overlay is, so the document beneath it keeps
its semantics everywhere the overlay does not reach.

| Word | Stack | Description |
|------|-------|---------|
| `UTUI-OVERLAY-FIELD-ROOT@` | `( -- row col height width found? )` | The screen cells of the document's overlay field, if it has one |
| `UTUI-OVERLAY-ROOT@` | `( -- row col height width found? )` | The screen cells of the document's overlay: the dialog it shows, as its last paint laid it out, else its overlay field |
| `UTUI-OVERLAY-KIND@` | `( -- kind )` | Which overlay `UTUI-OVERLAY-ROOT@` gives: `UTUI-OVERLAY-DIALOG`, `UTUI-OVERLAY-FIELD`, or `UTUI-OVERLAY-NONE` |

### How Overlay Paint Works

The paint cycle (`UTUI-PAINT`) uses a two-pass approach:

- **Pass 1**: DFS walk paints normal-flow elements (z-index 0).
  When an overlay is encountered (z-index > 0 or dialog), the
  element is deferred to the overlay buffer and its **entire
  subtree is skipped** in Pass 1.
- **Pass 2**: Deferred overlays are sorted by z-index (ascending)
  and painted as **complete subtrees** (element + all descendants
  in tree order).

This ensures:
- Overlay children don't paint under base content in Pass 1
- Overlay backgrounds don't overwrite children painted too early
- Higher z-index overlays draw on top of lower ones

### Internal Words

| Word | Stack | Description |
|------|-------|---------|
| `_UTUI-SHOW-ELEM` | `( elem -- )` | Show by element pointer |
| `_UTUI-HIDE-ELEM` | `( elem -- )` | Hide by element pointer |
| `_UTUI-VIS-SUBTREE!` | `( flag elem -- )` | Set/clear immediate VIS and durable AUX6 runtime visibility on elem + descendants |
| `_UTUI-DIRTY-SUBTREE` | `( elem -- )` | Mark elem + descendants dirty |
| `_UTUI-DIRTY-RECT` | `( row col h w -- )` | Dirty all visible elements overlapping rect |
| `_UTUI-PAINT-SUBTREE` | `( elem -- )` | DFS paint of elem + descendants (Pass 2) |
| `_UTUI-SKIP-SUBTREE` | `( elem -- next\|0 )` | Advance DFS past all descendants |
| `_UTUI-SKIP-CHILDREN` | `( -- addr )` | Variable: flag for Pass 1 subtree skip |
| `_UTUI-SAVED-FOCUS` | `( -- addr )` | Variable: stashed focus for overlay |

### Usage Example

```xml
<uidl>
<region arrange="stack">
  <label text="Main content"/>
  <group id="popup" style="z-index:10; color:1; background-color:4">
    <label text="Popup message!"/>
    <action id="close" text="OK" do="close"/>
  </group>
</region>
</uidl>
```

```forth
\ Show the popup — it paints on top, focus jumps inside
S" popup" UTUI-SHOW

\ Later, hide it — base content repaints automatically
S" popup" UTUI-HIDE
```

---

## Actions & Shortcuts

### UTUI-DO! — `( do-a do-l xt -- )`

Register a named action.  When an element with a matching
`do=` attribute is activated, the xt is called. Registration copies the exact
action name into the current document context; it never retains the caller's
string address and hash equality is not treated as identity. Register actions
after `UTUI-LOAD`, because loading a document clears the previous document's
action arena.

---

## Dynamic DOM Mutation

The base `uidl.f` has `UIDL-ADD-ELEM` and `UIDL-REMOVE-ELEM`, but
they only manipulate the element tree (nodes, pointers, attributes).
The TUI backend is unaware of raw additions — no sidecar, no style,
no materialization, no paint.

The TUI-aware wrappers handle the full lifecycle:

### UTUI-ADD-ELEM — `( parent type -- elem | 0 )`

Create a new child element under *parent* with element type *type*.
Returns the new element address, or 0 if the element pool is full.

Steps performed:
1. `UIDL-ADD-ELEM` — allocate node in tree
2. `_UTUI-SC-ALLOC` — zero-fill sidecar, set HAS flag
3. `_UTUI-INHERIT-PARENT-STYLE` — seed inheritable CSS bits from parent
4. `_UTUI-RESOLVE-STYLE` — run CSS cascade for the element
5. `_UTUI-MATERIALIZE-ONE` — create widget if needed
6. Set VIS flag in sidecar
7. `UIDL-DIRTY!` on parent — triggers relayout
8. `_UTUI-NEEDS-PAINT ON` — framework auto-repaints

```forth
\ Add a label child dynamically
S" my-group" UTUI-BY-ID  UIDL-T-LABEL  UTUI-ADD-ELEM
DUP S" text" S" New item" UTUI-SET-ATTR
```

### UTUI-REMOVE-ELEM — `( elem -- )`

Remove an element from the tree and free all associated resources.

Steps performed:
1. `_UTUI-DEMATERIALIZE-ONE` — free widget if any
2. `UIDL-DIRTY!` on parent — triggers relayout
3. `_UTUI-SC-FREE` — zero sidecar
4. `UIDL-REMOVE-ELEM` — unlink and zero node
5. `_UTUI-NEEDS-PAINT ON`

---

## Attribute Mutation

### UTUI-SET-ATTR — `( elem name-a name-l val-a val-l -- )`

Set an attribute on an element with automatic dirty propagation.
Wraps `UIDL-SET-ATTR` and then calls `UIDL-DIRTY!` on the element.

Apps should always use `UTUI-SET-ATTR` instead of raw `UIDL-SET-ATTR`
to ensure the framework knows about the change and repaints.

```forth
S" title" UTUI-BY-ID  S" text" S" Hello World"  UTUI-SET-ATTR
```

This is the Forth equivalent of JavaScript's `element.setAttribute()`
— it modifies the DOM and the engine notices.

---

## Checked Menu Items

A menu `<item>` can be checked. Its authored `checked` attribute seeds its
state when `UTUI-LOAD` loads the document: `checked=true` starts checked, and
any other value or none unchecked. The state itself is the item's runtime
checked bit. The application owns what an item means, so activating an item
checks nothing by itself: the item's action sets the state it stands for.

```xml
<item id="view-hidden" text="Show Hidden Files" do="toggle-hidden" checked="false"/>
```

Every row of a CELL dropdown keeps a two-cell mark column before its label,
whichever items are checked, and a checked item's check mark (U+2713) goes
there. A menu snapshot carries the state as
`UMSN-F-CHECKED`, and the retained menu item as `RTE-CONTROL-CHECKED`.

### UTUI-CHECKED! — `( flag elem -- )`

Check or uncheck a menu item. The item repaints when its state changes. Any
other element is left as it is. Checking writes no attribute, so it never
uses UIDL's string pool.

### UTUI-CHECKED? — `( elem -- flag )`

Whether `elem` is a checked menu item. An item `UTUI-ADD-ELEM` adds after the
document loads starts unchecked.

---

## Widget Attachment

### UTUI-WIDGET-SET — `( wptr elem -- )`

Attach an app-created widget to a `<region>` element.  The widget
pointer is stored in the element's sidecar `wptr` field.  On the
next paint, `_UTUI-RENDER-REGION` automatically detects the attached
widget, syncs a proxy region from the sidecar geometry, and calls
the widget's `draw-xt` — the app never paints.

The pointer is borrowed: ownership stays with the app. `UTUI-DETACH`
and `UTUI-REMOVE-ELEM` clear the attachment but never free or otherwise
dereference it. The app must release heap-backed widgets in its shutdown
callback. Pass 0 as *wptr* to detach a widget from an element explicitly.

```forth
\ In app init callback:
EXPL-NEW _pad-expl-w !
_pad-expl-w @  S" sb-tree" UTUI-BY-ID  UTUI-WIDGET-SET

\ Detach later:
0  S" sb-tree" UTUI-BY-ID  UTUI-WIDGET-SET
```

### Paint Integration for Attached Widgets

When `_UTUI-RENDER-REGION` encounters an element with a non-zero
wptr, it:

1. Fills the background
2. Syncs `_UTUI-PROXY-RGN` from the `_UR-*` temp vars
3. Calls `RGN-USE` on the proxy
4. Calls the widget's `draw-xt` (via `_WDG-O-DRAW-XT`)
5. Restores the document region so later UIDL siblings remain clipped to the
   same tile; the enclosing paint cycle resets to `RGN-ROOT`

The app never needs a `PAINT-XT` callback.  Widget state changes
propagate automatically through `UIDL-DIRTY!` → `_UTUI-NEEDS-PAINT`
→ `ASHELL-DIRTY!`.

---

## Element Region Accessor

### UTUI-ELEM-RGN — `( elem -- row col h w )`

Return the computed screen geometry of an element from its sidecar.
Useful for positioning popups, cursors, or other elements relative
to a UIDL element without reaching into sidecar internals.

```forth
S" sidebar" UTUI-BY-ID UTUI-ELEM-RGN   \ ( row col h w )
```

This convenience accessor exposes geometry only. Projection adapters use the
resolved-state API, which copies geometry, explicit style,
effective visibility, and effective z under one observation.

---

## Automatic Dirty Propagation

`_UTUI-NEEDS-PAINT` is a global flag in `uidl-tui.f`.  It is set
whenever any UIDL element is dirtied, via a hook variable
(`_UDL-DIRTY-HOOK`) installed in `UIDL-DIRTY!` and `UIDL-MARK!`, and
whenever a widget's revision moves outside a paint, via the widget change
hook (`WDG-CHANGE-HOOK!`).

For each element that hosts a widget, a materialized input, text area, tree
or media widget, or one mounted on a region or group, UIDL keeps the
widget's revision as it last painted it.  The paint pass paints an element
whose widget's revision has moved as if it were marked, counting no change
to the element, and a `<scroll>` around it first, since its thumb shows the
widget's offset and its fill covers the widget.  A widget changed outside
UIDL's dispatch therefore repaints with no application code.  A `<tabs>`
keeps its state in the same sidecar cell, which is no widget.

Such an element in the normal flow, under no `<scroll>`, first tries the
widget's partial draw (`WDG-DRAW-CHANGED?`): nothing marked it, so the screen
still holds the widget's last draw, and a typed character redraws only the
text area's row.  A widget whose kind has no partial drawer, or a change the
drawer does not cover, paints as if marked.  A key, or a pointer event, the
focused element's widget consumed marks the element only when the widget
counted no change: an element with no widget, or a widget that counts
nothing, is marked as before.

`UTUI-PAINTING ( i*x xt -- j*x )` runs a paint so that the widgets it
changes ask for no paint pass of their own: a paint shows what it changes,
such as a canvas it draws on, and asking again would paint for ever.  The
shell runs its whole paint under it, UIDL's, the application's and the
dialog's, for the root and for each child it paints.

The flag is also set explicitly by:
- `UTUI-ADD-ELEM`
- `UTUI-REMOVE-ELEM`
- `UTUI-WIDGET-SET`

`UTUI-SET-ATTR` compares an existing value before writing it. Setting an
attribute to the value it already has is a no-op and does not request a
repaint or consume additional UIDL string-pool space.

The shell checks `_UTUI-NEEDS-PAINT` after `TICK-XT` and at the
start of `_ASHELL-PAINT`, converting it to `ASHELL-DIRTY!`.  The applet
host checks it around each child's tick, service pass and scoped call, and
marks that child's slot for repaint.  Apps never need to call
`ASHELL-DIRTY!` themselves.

### Internal Helpers (Sidecar Management)

| Word | Stack | Description |
|------|-------|-------------|
| `_UTUI-SC-ALLOC` | `( elem -- )` | Zero-fill sidecar slot, set HAS flag |
| `_UTUI-SC-FREE` | `( elem -- )` | Zero-fill sidecar slot |
| `_UTUI-INHERIT-PARENT-STYLE` | `( elem -- )` | Seed sidecar with parent's inheritable CSS bits |

---

## CSS Style Attributes

When an element carries a `style="…"` attribute in the UIDL markup,
`UTUI-LOAD` resolves the inline CSS declarations into the element's
sidecar after the layout pass completes.  Resolution is a depth-first
walk of the full element tree (`_UTUI-RESOLVE-STYLES-REC`), so
parent styles are applied before children.

### Supported Properties

| CSS Property | Sidecar Effect | Value Syntax |
|--------------|---------------|--------------|
| `color` | FG byte (bits 0–7) of packed style | `#RGB`, `#RRGGBB`, named colour, integer 0-255 |
| `background-color` | BG byte (bits 8–15) of packed style | `#RGB`, `#RRGGBB`, named colour, integer 0-255 |
| `font-weight` | Bold bit (bit 16) in attrs | `bold` (case-insensitive) |
| `text-align` | Bits 24-25 of packed style | `left`, `center`, `right` |
| `width` | Sidecar W field | Integer (cells) or `N%` of parent W |
| `height` | Sidecar H field | Integer (cells) or `N%` of parent H |
| `position` | Bits 26-27 of style (prelayout) | `static`, `absolute`, `fixed` |
| `z-index` | Bits 28-35 of style (prelayout) | Integer 0-255 |
| `display` | HIDE flag in sidecar flags (prelayout) | `none` |
| `padding` | Sidecar padding field (prelayout) | 1-4 integer values |
| `margin` | Sidecar margin field (prelayout) | 1-4 integer values |

Colours are parsed by `TUI-PARSE-COLOR` from [color.f](color.md) —
all 148 CSS named colours, `#RRGGBB` / `#RGB` hex notation, and
raw integer palette indices (0-255) are accepted.  Percentage
dimensions are resolved against the parent element's already-computed
sidecar size (`width: 50%` on a child whose parent has W = 80 →
child W = 40).

Properties marked **(prelayout)** are resolved before the layout pass;
all others are resolved after layout.

**Inheritable properties**: `color`, `background-color`, `font-weight`,
`text-align`.  These propagate from parent to child automatically.

**Non-inheritable properties**: `position`, `z-index`, `display`,
`padding`, `margin`, `width`, `height`.  These apply only to the
element that declares them.

### Resolution Flow

```
UTUI-LOAD
  ├── Parse UIDL markup
  ├── Allocate sidecars
  ├── UTUI-RELAYOUT
  │     ├── _UTUI-RESET-RESOLVED
  │     ├── _UTUI-PRELAYOUT-STYLES  ← position, display, padding, margin
  │     ├── _UTUI-DO-LAYOUT-REC     ← geometry pass (row/col/w/h)
  │     ├── _UTUI-RESOLVE-STYLES    ← post-layout CSS with inheritance
  │     ├── _UTUI-RESOLVE-POSITIONED
  │     ├── _UTUI-FINALIZE-MENU     ← open dropdown geometry/items/z, if any
  │     └── _UTUI-PROJECTION-RELAYOUT
  └── Materialize widgets and wire subscriptions

_UTUI-RESOLVE-STYLES
        └── _UTUI-RESOLVE-STYLES-REC (preorder DFS)
              ├── _UTUI-RESOLVE-ELEM-STYLE on parent
              │     ├── CSS-DECL-FIND "color"            → TUI-PARSE-COLOR → fg
              │     ├── CSS-DECL-FIND "background-color" → TUI-PARSE-COLOR → bg
              │     ├── CSS-DECL-FIND "font-weight"      → bold bit
              │     ├── CSS-DECL-FIND "text-align"       → align bits
              │     ├── CSS-DECL-FIND "width"            → CSS-PARSE-NUMBER → sidecar W
              │     └── CSS-DECL-FIND "height"           → CSS-PARSE-NUMBER → sidecar H
              ├── Extract inheritable bits (mask 0x3FFFFFFFF)
              └── For each child:
                    ├── Seed child sidecar with parent's inheritable bits
                    └── Recurse (_UTUI-RESOLVE-STYLES-REC on child)
```

### UIDL Example

```xml
<panel id="status" style="color:#5fafff; background-color:#1c1c1c; font-weight:bold">
  <label style="width:50%">Left half</label>
  <label style="color:white">Right text</label>
</panel>
```

After `UTUI-LOAD`, the status panel's sidecar has:

- FG = palette index of `#5fafff` (75)
- BG = palette index of `#1c1c1c` (234)
- Bold bit set

Both child labels **inherit** the panel's FG, BG, and bold via
CSS inheritance.  The first label then has `width: 50%` which
halves its sidecar W field.  The second label overrides only FG
to white (231) — BG and bold are still inherited from the parent.

### Internal Words

| Word | Stack | Description |
|------|-------|-------------|
| `_UTUI-RESOLVE-STYLES` | `( -- )` | Entry point: walk from `UIDL-ROOT` |
| `_UTUI-RESOLVE-STYLES-REC` | `( elem -- )` | Recursive DFS — inherits, resolves, recurses |
| `_UTUI-RESOLVE-ELEM-STYLE` | `( elem -- )` | Read `style=`, apply each CSS declaration |
| `_UTUI-CSS-SET-FG` | `( val-a val-u -- )` | Parse colour → FG bits |
| `_UTUI-CSS-SET-BG` | `( val-a val-u -- )` | Parse colour → BG bits |
| `_UTUI-CSS-SET-BOLD` | `( val-a val-u -- )` | Check for `bold` → attrs bit 16 |
| `_UTUI-CSS-SET-ALIGN` | `( val-a val-u -- )` | Parse text-align → bits 32-33 |
| `_UTUI-CSS-SET-POSITION` | `( val-a val-u -- )` | Parse position → bits 34-35 |
| `_UTUI-CSS-SET-ZINDEX` | `( val-a val-u -- )` | Parse z-index → bits 36-43 |
| `_UTUI-CSS-SET-DISPLAY` | `( val-a val-u -- )` | Parse display:none → HIDE flag |
| `_UTUI-CSS-SET-DIM` | `( val-a val-u pdim off -- )` | Parse number+unit → sidecar W or H |
| `_UTUI-CSS-SET-PAD` | `( val-a val-u -- )` | Parse padding shorthand → sidecar |
| `_UTUI-CSS-SET-MARGIN` | `( val-a val-u -- )` | Parse margin shorthand → sidecar |

---

## Element-Specific Rendering

Each chrome element type has dedicated render, event, and layout
adapter words installed via `UTUI-INSTALL-XTS`.

### Tree (`UIDL-T-TREE`)

| Phase | Adapter | Behaviour |
|-------|---------|-----------|
| Render | `_UTUI-RENDER-TREE` | Fills bg, syncs proxy region, calls `_TREE-DRAW` via wptr |
| Event | `_UTUI-H-TREE` | Syncs proxy, delegates to `_TREE-HANDLE` via wptr |
| Layout | (stack) | Standard stack layout |

The tree widget struct is fully materialized via `TREE-NEW` during
`_UTUI-MATERIALIZE`.  The five UIDL tree callbacks
(`_UTUI-TREE-CHILD`, etc.) let the widget walk the UIDL element
tree as if it were its own node graph.

### Tabs (`UIDL-T-TABS`)

| Phase | Adapter | Behaviour |
|-------|---------|-----------|
| Render | `_UTUI-RENDER-TABS` | Fills bg, draws `label=` per child with active highlight, each label its width in cells plus a gap; underline on row 1 |
| Event | `_UTUI-H-TABS` | Left/Right keys switch active tab index in wptr state |
| Layout | `_UTUI-LAYOUT-TABS` | 2-row header; active tab child gets content area (row+2, col, w, h-2); inactive children get 0×0 |

State: 8-byte block at wptr, single cell holding the active tab
index (0-based).  Inline adapter — no `TAB-NEW` widget allocated.

`UTUI-TAB-SELECT ( index elem -- )` selects a tab programmatically,
clamps the index to the available children, relayouts the document,
and marks the tab element dirty.  This is the supported way for an
applet to keep a tabbed preview in sync with another control.

### Split (`UIDL-T-SPLIT`)

| Phase | Adapter | Behaviour |
|-------|---------|-----------|
| Render | `_UTUI-RENDER-SPLIT` | Reads `ratio=` attr (default 50), draws `│` divider at computed column |
| Event | (stub) | Not interactive |
| Layout | (stack) | Standard stack layout |

Pure inline adapter — no widget struct.

### Status (`UIDL-T-STATUS`)

| Phase | Adapter | Behaviour |
|-------|---------|-----------|
| Render | `_UTUI-RENDER-STATUS` | Fills 1-row bg, first child's text left-aligned, last child's text right-aligned |
| Event | (stub) | Not interactive |
| Layout | (stack) | Standard stack layout |

Pure inline adapter — reads child element `text=` attributes.

### Scroll (`UIDL-T-SCROLL`)

| Phase | Adapter | Behaviour |
|-------|---------|-----------|
| Render | `_UTUI-RENDER-SCROLL` | Fills bg (scroll indicators TODO) |
| Event | (stub) | Not yet wired |
| Layout | (stack) | Standard stack layout |

Scroll indicators are planned but not yet implemented.

### Input (`UIDL-T-INPUT`)

| Phase | Adapter | Behaviour |
|-------|---------|----------|
| Render | `_UTUI-RENDER-INPUT` | Fills bg, syncs proxy region + focus, delegates to `_INP-DRAW` via wptr |
| Event | `_UTUI-H-INPUT` | Syncs proxy + focus, delegates to `_INP-HANDLE` via wptr |
| Layout | (stack) | Standard stack layout |

Materialized via `_UTUI-MAT-INPUT`: allocates a 256-byte buffer,
calls `INP-NEW`, sets `text=` and `placeholder=` from UIDL attrs.
Dematerialization frees the buffer (widget+40) then the descriptor.

### Textarea (`UIDL-T-TEXTAREA`)

| Phase | Adapter | Behaviour |
|-------|---------|----------|
| Render | `_UTUI-RENDER-TEXTAREA` | Fills bg, syncs proxy region + focus, delegates to `_TXTA-DRAW` via wptr |
| Event | `_UTUI-H-TEXTAREA` | Syncs proxy + focus, delegates to `_TXTA-HANDLE` via wptr |
| Layout | (stack) | Standard stack layout |

Materialized via `_UTUI-MAT-TXTA`: allocates a 4096-byte buffer,
calls `TXTA-NEW`, sets `text=` from UIDL attrs.
Dematerialization frees the buffer (widget+40) then the descriptor.

### Collection, Dialog, Menu, Toast

Menu has complete render, event, and layout adapters (`_UTUI-RENDER-MENU`,
`_UTUI-H-MENU`, `_UTUI-LAYOUT-MENU`). Dialog renders and lays out
(`_UTUI-RENDER-DLG`, `_UTUI-LAYOUT-DLG`), and Collection renders as a list
(`_UTUI-RENDER-LIST`); their event handlers (`_UTUI-H-DIALOG`,
`_UTUI-H-LIST`) are still no-ops. Toast has no UIDL adapter; shell toasts use
`ASHELL-TOAST`.

---

## Semantic collection boundary

UIDL-TUI owns resolved element geometry and UCTX lifecycle, but does not own a
generic semantic envelope, collection entry codec, provider registry, or
semantic event route. Renderer-neutral values live below this layer in
`semantic-collections.f`; a canonical widget constructs them from the same
state its ordinary draw and event words use.

During `UTUI-RESOLVED-TREE-EACH`, the visitor-scoped collection words recognize
the callback's exact UIDL-owned canonical `<textarea>` or authored `<tabs>`.
`<textarea>` materializes a `TXTA` and contributes `TEXT_AREA`; `<tabs>` uses
its ordinary inline active-index state and contributes one `TABSET` from its
immediate `<tab>` children. A `<media>` element is the view it shows: while
it shows text its materialized `TXTA` contributes `TEXT_AREA` exactly as a
`<textarea>` does, while it shows a document its document view contributes
`DOCUMENT` (`DOCV-DOCUMENT-CAPTURE`), while it shows the document's
contents their tree contributes the `ITEM_VIEW` it gives, a `TREE`
(`TREE-ITEM-VIEW-CAPTURE`), and a picture or the facts view stays ordinary
CELL paint. Pictures, an element's own or the figures of the
document it shows, reach the rich side through the
[picture snapshot](uidl-picture-snapshot.md) instead.
There is no authored `<text-grid>` materialization path. The visitor
refreshes the fixed proxy region and focus, then measures or
copies without returning an owned pointer, starting another observation,
drawing, or invoking an applet callback. Caller-mounted replacements return
`UNSUPPORTED` on this direct visitor path.

An authored tabset is admitted only when every immediate child is a `<tab>`
with a nonempty `label`. Child identity is the stable UIDL pool index plus one,
order is authored sibling order, and optional `key` text becomes the neutral
shortcut. Selection uses the same child-count-clamped active-index helper as
ordinary tab layout, paint, and input. The semantic root claims the full width
and at most the first two positive rows—the exact label plus underline header,
not the active content panel. A malformed root stays entirely residual.

The separate all-widget storage query scans direct canonical textareas, a
media element's descriptor and the text area, document view or contents'
tree it shows (with the document's records and the contents of the blocks
in view, or its contents and the entries' next siblings), and
tab state plus
genuine caller-mounted collection widgets regardless of visibility,
so upper caller banks cannot overwrite hidden live widget or borrowed model
storage. `uidl-collection-snapshot.f` uses the public visitor seam for direct
textareas and tabsets and a separate private relation seam for mounted
canonical `TEXT_AREA`, `TEXT_GRID`, `TABSET`, data-graphics, list and tree
widgets; attachment and publication authority stay above both.

Caller-mounted composites gain identity through a separate, generic relation
ledger. While an optional projection is attached, `UTUI-DRAW-OBSERVE` runs the
ordinary widget draw under the common `WDG` draw observer. A genuine canonical
`TXTA`, `TGRID`, `TAB`, data-graphics, `LST`, or `TREE` widget reached
below a caller-mounted UIDL widget is associated with the unique mounted
source found through region ancestry.
Mounted widget identity is the pair `(kind, instance)`, for example
`(TEXT_AREA, TXTA instance token)`, `(TABSET, TAB instance token)`,
`(LIST, LST instance token)`, or `(TREE, TREE instance token)`.
The kind is required because each canonical widget owns its own
process-lifetime token sequence; a list and a tree both publish an
`ITEM_VIEW` collection, so they are separate kinds. The retained relation also carries the source
index and generation and its assigned source-local root key. Widget pointers
remain private to the UI owner and are never a published identity.

A successful full draw transaction replaces that mounted source's relation set;
partial canonical draws can add an exact relation, and widget replacement,
subtree removal, or final detach invalidates the affected source state. This
generation fence prevents a retired root key from aliasing a later attachment.
The live relation chain is kept in strict unsigned `(source-index, root-key)`
order, with one generation for all roots of a source, and belongs to exactly
one active UCTX.

While the same outer resolved observation is held, a private iterator
revalidates every relation against the current UIDL source, caller attachment,
source generation, exact `(family, instance)`, and region ancestry. It resolves
effective visibility and exposes only pointer-free source index, generation,
root key, and a borrowed resolved record to the snapshot visitor. Private
current-item capture dispatches generically by the retained kind: `TXTA`
produces `TEXT_AREA`, `TGRID` produces `TEXT_GRID`, `TAB` produces
`TABSET`, and `LST` and `TREE` produce `ITEM_VIEW`. In every case the widget returns its complete origin and extent,
exact ancestry-and-source clip, and renderer-neutral `USCOL` entry; no relation
or widget pointer crosses that scope. This is the mounted path used by
`uidl-collection-snapshot.f`.
Applications register no provider and receive no renderer or scene API.

`TGRID` is the canonical authority for the live grid widget state. It binds one
deeply validated renderer-neutral `TEXT_GRID` model and uses that same model for
ordinary CELL drawing, directional selection/input, and generic capture.
Daybook's ordinary wide month calendar is the first mounted grid consumer:
Daybook builds and binds the calendar model, then its normal `TGRID` draw makes
the root discoverable. Daybook supplies no capture callback and owns no
terminal-facing description.

Generation zero is reserved for a never-activated source and `-1` means
exhausted. Every other cell can identify a lifecycle epoch, including values
after signed wrap; current attachment is proven separately, and consumers
compare generation for equality rather than inferring ordering from its sign.

---

## UIDL Context (UCTX) System

Defined in §18b of `uidl-tui.f`. Provides per-app serialisation of 32 global
UIDL/UTUI values and 13 copied pool arrays. The complete context is 115,968
bytes, approximately 113 KiB.
The scalars include six neutral
projection-lifecycle values: token, status, visibility, attached, quiescing,
and quiesced, plus the open-menu pointer, saved focus, and compact rectangle/z
needed to keep menu state context-local, and the prompt the last observed draw
painted over the document with that prompt's instance, and the dialog its
application shows. The final two scalar slots hold the mounted-canonical
relation head and count. A context freed or cleared with a dialog still open
frees the dialog without answering it. The eleventh pool is the 4,096-byte
mounted-source generation/next-key table, the twelfth the 2,048-byte table
of element revisions (`UIDL-REVISION`), and the thirteenth the 2,048-byte
table of the revision each hosted widget had when UIDL last painted it. The
count the element revisions are stamped from is shared by every context and
is not saved.
Projection-adapter context and callbacks are composition authority and never
enter a UCTX. There is no mounted-provider table or callback borrow. The
dynamic relation chain belongs to exactly one UCTX through its saved head/count,
so context buffers are opaque and non-copyable. This context machinery lives in
`uidl-tui.f` because it must enumerate every private `_UDL-*` and `_UTUI-*`
variable and manage that live alias ownership.

| Word | Stack | Description |
|------|-------|-------------|
| `UCTX-ALLOC` | `( -- ctx \| 0 )` | Allocate one context through the platform allocator. Returns 0 on failure. |
| `UCTX-FREE` | `( ctx -- )` | Release an inactive context, including its saved relation chain, through the platform allocator. A live context or active draw observation is rejected. |
| `UCTX-SAVE` | `( ctx -- )` | Save the 32 values, 13 pools, and dynamic relation aliases to the exact live owner. Draw observation must be quiescent. |
| `UCTX-RESTORE` | `( ctx -- )` | Restore an inactive context only when the live globals are disowned, then make `ctx` their unique owner. |
| `UCTX-CLEAR` | `( ctx -- )` | Release saved relations and zero-fill an inactive context buffer. A live context or active draw observation is rejected. |
| `UCTX-LIVE?` | `( ctx -- flag )` | Report whether `ctx` owns the relation aliases exposed through the live UIDL globals. |
| `UCTX-LIVE-DISOWN` | `( -- )` | After saving, remove the live aliases without freeing the chain now owned by that context. Draw observation must be quiescent. |
| `UCTX-TOTAL` | `( -- n )` | Exact byte size of one context (115,968). |

Used by `app-shell.f` (§1: `ASHELL-CTX-SWITCH`, `ASHELL-CTX-SAVE`) and by
`applet-host/host.f`, which allocates and releases the UCTX buffers that Desk
children enter through the shell APIs. Desk does not manipulate UCTX storage
directly.

---

## Region Setter

| Word | Stack | Description |
|------|-------|-------------|
| `UTUI-RGN!` | `( rgn -- )` | Set the root region for the current UIDL document.  Used by desk when reassigning tile regions. |

---

## Guard Wrappers

When `GUARDED` is defined, bounded state access and mutation words use the
single `_utui-guard`:

`UTUI-BIND-STATE`, `UTUI-FOCUS`,
`UTUI-FOCUS!`, `UTUI-FOCUS-NEXT`, `UTUI-FOCUS-PREV`,
`UTUI-HIT-TEST`, `UTUI-BY-ID`, `UTUI-DETACH`, `UTUI-DO!`,
`UTUI-SHOW-DIALOG`, `UTUI-HIDE-DIALOG`,
`UTUI-ADD-ELEM`, `UTUI-REMOVE-ELEM`, `UTUI-SET-ATTR`,
`UTUI-WIDGET-SET`, `UTUI-ELEM-RGN`, `UTUI-WIDGET@`,
`UTUI-INSTALL-XTS`.

The resolved-state readers use the same ownership boundary.
`UTUI-RESOLVED-OBSERVE` intentionally holds the UIDL-TUI observation
while its supplied XT performs any number of state queries and captures;
callers must not yield or invoke mutating lifecycle operations from that XT.
`UTUI-RESOLVED-TREE-EACH` additionally holds one UIDL semantic, LEL, and state
observation for the complete walk. Its visitor has the same no-yield and
no-mutation restriction and must not recursively enter another resolved or
semantic observation.
`UTUI-HOLD` runs an XT that makes several such observations of one document,
as the rich side's capture of a document does family by family. It holds the
guard until the XT returns and checks the document's mounted relations once;
while the hold lasts, in the context it checked them in, each observation's
own check finds them checked. The XT must not run application code or write
storage other than what it proves apart from UIDL-TUI's. When the relations
do not hold as the hold begins, nothing is held and each observation checks
them itself.
`UTUI-VISITED-COLLECTION-CAPTURE` and
`UTUI-VISITED-COLLECTION-STORAGE-DISJOINT?` are valid only inside that exact
visitor for its exact element. `UTUI-COLLECTION-STORAGE-DISJOINT?` starts one
coherent observation and scans every live collection source, including hidden
direct textareas and tab state plus mounted text-area, text-grid, tab,
data-graphics, list, or tree widgets. In guarded builds the visitor words reacquire the recursive UIDL-TUI
guard without starting a nested resolved walk.

The callback-driving lifecycle entries `UTUI-LOAD`, `UTUI-PAINT`,
`UTUI-DRAW-OBSERVE`, `UTUI-RELAYOUT`, `UTUI-VISIBLE!`, `UTUI-QUIESCE`,
`UTUI-DISPATCH-KEY`, `UTUI-DISPATCH-MOUSE`, and `UTUI-TAB-SELECT`
deliberately run unwrapped on the current UI owner core. `UTUI-DETACH` does the
same when an adapter is installed. These entries can execute registered
layout, render, widget, app action, or projection code; an outer `_utui-guard`
would otherwise remain held if that code opened a modal dialog or yielded.
Cross-core callers must post lifecycle, render, and input requests to the
owner instead of invoking these entries concurrently.

Desk/App Shell dispatch is UIDL-direct and has no DOM-event or `FOC-DISPATCH`
intermediary. Those alternate dispatch stacks are outside this ownership
boundary.

`UTUI-SHOW` and `UTUI-HIDE` are **not** guarded — they are thin
wrappers that delegate to the guarded `UTUI-SHOW-DIALOG` and
`UTUI-HIDE-DIALOG`.

---

## Quick Reference

```
UTUI-LOAD              ( xml-a xml-u rgn -- flag )   Parse UIDL, build sidecars + widgets
UTUI-VISIBLE!          ( visible -- )                 Synchronize document visibility and projection geometry
UTUI-QUIESCE           ( -- status )                  Cross the retryable pre-shutdown projection barrier
UTUI-DETACH            ( -- )                        Final projection detach, then free UIDL state and sidecars
UTUI-BIND-STATE        ( st -- )                     Bind state-tree for expressions
UTUI-INSTALL-XTS       ( -- )                        Patch Element Registry with TUI adapters
UTUI-PAINT             ( -- )                        Full repaint
UTUI-RELAYOUT          ( -- )                        Recompute all geometry
UTUI-RGN!             ( rgn -- )                     Set root region
UTUI-DISPATCH-KEY      ( ev -- handled? )            Dispatch keyboard event
UTUI-DISPATCH-MOUSE    ( row col btn -- handled? )   Dispatch mouse event
UTUI-FOCUS             ( -- elem | 0 )               Get focused element
UTUI-FOCUS!            ( elem -- )                   Set focused element
UTUI-FOCUS-NEXT        ( -- )                        Advance focus (DFS)
UTUI-FOCUS-PREV        ( -- )                        Retreat focus (DFS)
UTUI-HIT-TEST          ( row col -- elem | 0 )       Deepest element at screen pos
UTUI-BY-ID             ( id-a id-l -- elem | 0 )     Look up element by ID
UTUI-WIDGET@           ( elem -- wptr | 0 )          Get widget pointer from element sidecar
UTUI-TAB-SELECT        ( index elem -- )             Select and lay out a tab
UTUI-ADD-ELEM          ( parent type -- elem | 0 )    Create child with sidecar + style + materialize
UTUI-REMOVE-ELEM       ( elem -- )                    Dematerialize + free sidecar + unlink
UTUI-SET-ATTR          ( elem na nl va vl -- )         Set attribute with auto-dirty
UTUI-WIDGET-SET        ( wptr elem -- )                Attach/detach caller-owned widget to region element
UTUI-ELEM-RGN          ( elem -- row col h w )         Computed screen geometry from sidecar
UTUI-RESOLVED-BYTES ( -- bytes )                   Exact copied resolved-record size (72)
UTUI-RESOLVED-STATUS-VALID? ( status -- flag )             Validate a resolved-state status
UTUI-ELEM-RESOLVED-STATE@ ( elem -- visible status ) Query effective paintability and availability
UTUI-ELEM-RESOLVED-CAPTURE ( elem dst avail -- visible status ) Copy a resolved projection state
UTUI-RESOLVED-VALID? ( record avail -- flag )       Validate a copied resolved record
UTUI-RESOLVED-OBSERVE ( i*x xt -- j*x )            Run compound resolved reads in one observation
UTUI-RESOLVED-TREE-EACH ( visitor-xt -- status )   Visit one coherent resolved tree in authored order
UTUI-RESOLVED-TYPE-EACH ( type visitor-xt -- status ) Visit one type's live elements, each resolved alone
UTUI-HOLD ( i*x xt -- j*x )                       Check the relations once for several observations
UTUI-STORAGE-DISJOINT? ( a u -- flag )                 Check caller storage against UIDL-TUI storage
UTUI-VISITED-COLLECTION-CAPTURE ( key dst cap builder elem -- bytes status ) Capture the current canonical visitor value
UTUI-VISITED-COLLECTION-STORAGE-DISJOINT? ( a u elem -- flag status ) Check one current visitor source
UTUI-COLLECTION-STORAGE-DISJOINT? ( a u -- flag status ) Check every live collection source
UTUI-DRAW-OBSERVE     ( body-xt -- status )          Observe one ordinary child draw for mounted canonical collection relations
UTUI-DO!               ( do-a do-l xt -- )           Register named action
UTUI-SHOW              ( id-a id-l -- )              Show overlay (set VIS, dirty, focus)
UTUI-HIDE              ( id-a id-l -- )              Hide overlay (clear VIS, dirty-rect, restore focus)
UTUI-SHOW-DIALOG       ( id-a id-l -- )              Show dialog by ID (legacy wrapper)
UTUI-HIDE-DIALOG       ( id-a id-l -- )              Hide dialog by ID (legacy wrapper)
UTUI-SC-FG@            ( elem -- fg )                Computed foreground colour
UTUI-SC-BG@            ( elem -- bg )                Computed background colour
UTUI-SC-ATTRS@         ( elem -- attrs )             Computed attributes
UCTX-ALLOC             ( -- ctx | 0 )               Allocate context buffer (115,968 bytes)
UCTX-FREE              ( ctx -- )                    Free an inactive context and its saved relations
UCTX-SAVE              ( ctx -- )                    Save globals, pools, and relation aliases to the live owner
UCTX-RESTORE           ( ctx -- )                    Restore a context into disowned live globals
UCTX-CLEAR             ( ctx -- )                    Clear an inactive context and its saved relations
UCTX-LIVE?             ( ctx -- flag )               Test unique ownership of the live aliases
UCTX-LIVE-DISOWN       ( -- )                        Disown saved live aliases before another restore
UCTX-TOTAL             ( -- n )                      Context buffer byte size (115968)
```

---

## Cookbook

### Load a UIDL document

```forth
REQUIRE tui/uidl-tui.f

\ Create root region (full terminal)
0 0 24 80 RGN-NEW CONSTANT my-rgn

\ Parse and display
S" <uidl><region id='main'><label text='Hello'/></region></uidl>"
my-rgn UTUI-LOAD  .  \ -1 on success
```

### Bind a state tree and repaint

```forth
ST-NEW CONSTANT my-st
my-st S" title" S" Akashic" ST-SET-PATH-STR

my-st UTUI-BIND-STATE
UTUI-PAINT
```

### Dispatch keyboard input

```forth
BEGIN
    KEY-READ              \ ( event )
    UTUI-DISPATCH-KEY     \ ( handled? )
    DROP
    UTUI-PAINT
AGAIN
```

### Register an action handler

```forth
: my-save  ( -- )  ." Saved!" CR ;
S" save" ['] my-save UTUI-DO!
```

### Show/hide an overlay

```forth
\ Any element with z-index or type=dialog
S" popup" UTUI-SHOW    \ shows, dirties, captures focus
S" popup" UTUI-HIDE    \ hides, clear-rects, restores focus
```

### Show/hide a dialog (legacy)

```forth
\ In UIDL: <dialog id="help-dlg"> ... </dialog>
S" help-dlg" UTUI-SHOW-DIALOG   \ delegates to UTUI-SHOW
\ later:
S" help-dlg" UTUI-HIDE-DIALOG   \ delegates to UTUI-HIDE
```

### Clean up

```forth
UTUI-DETACH
my-rgn RGN-FREE
```

---

## See Also

- [uidl.md](../liraq/uidl.md) — UIDL document model and element registry
- [color.md](color.md) — Shared RGB → xterm-256 color resolution
- [widget.md](widget.md) — Widget common header
- [region.md](region.md) — Region primitives
- [draw.md](draw.md) — Draw engine
- [tree.md](widgets/tree.md) — Tree widget (materialized by UIDL-TUI)
- [media.md](widgets/media.md) — Media widget (materialized from `<media>`)
- [picture.md](widgets/picture.md) — Picture widget, the media widget's picture view
- [tabs.md](widgets/tabs.md) — Tabs widget
- [status.md](widgets/status.md) — Status bar widget
- [scroll.md](widgets/scroll.md) — Scroll viewport widget
