<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# akashic/tui/widgets/textarea.f — Multi-line Text Area Widget

**Layer:** 4B  
**Prefix:** `TXTA-` (public), `_TXTA-` (internal)  
**Provider:** `akashic-tui-textarea`  
**Dependencies:** `widget.f`, `draw.f`, `semantic-collections.f`,
`style-palette.f`, `keys.f`, `utf8.f`, `grapheme.f`, `text-row.f`,
`text-style.f`, `gap-buf.f`, `undo.f`, `cell-width.f`

## Overview

A multi-line text editor widget with vertical scrolling, cursor
movement (left/right/up/down/home/end/page-up/page-down), word-level
movement (Ctrl+Left / Ctrl+Right), text insertion, deletion
(backspace and forward-delete), Enter for newline insertion, and an
on-change callback that fires after every edit operation.

The widget can use a caller-provided flat byte buffer or a bound canonical gap
buffer. In either mode `0x0A` is the line separator and the same ordinary draw,
cursor, selection, scroll, and input state is authoritative.

A flat buffer refuses an insert or a whole text that would overflow it, and
reports the refusal as memory refusals are reported below. A caller that
wants the text to grow gives the widget a larger buffer holding the same text
with `TXTA-BUFFER!`, before the edit or when told of the refusal, as Daybook's
prompt editor does; the caret, selection and scroll stay.

A gap buffer grows with its text, so only memory bounds it. An edit whose
text the gap buffer, or whose record the bound undo state, cannot hold for
want of memory is refused whole: the text, the caret and the selection stay
as they were, the change callback is not told, `TXTA-REFUSED?` answers true
until an edit succeeds, and the refusal callback set with `TXTA-ON-REFUSE`
is told. An insert whose record the history refuses is taken out again,
which needs no memory. Typing or pasting over a selection replaces it as
one edit or not at all: the room for the insert is taken before the
selection is deleted, and when the history then refuses the insert's
record, the deletion is taken back (`UNDO-RETRACT`) and the selection
restored. `TXTA-SET-TEXT` refuses a whole text the same way as an edit.

## Characters and Cells

Text follows the shared text rules (`docs/rich-terminal/APT-1-TEXT.md`,
through [text-row](../../text/text-row.md)). A character is a grapheme
cluster: an accent built from a combining mark, an emoji sequence, or a flag
is one character. The caret moves over whole characters, and Backspace and
Delete remove whole characters. An edit that joins the characters on both
sides of the caret, as a base typed before a lone combining mark does, leaves
the caret on the joined character's boundary.

Each line is one bidi paragraph of automatic direction. Its characters take
their widths in cells, in visual order: a wide character takes two cells, and
right-to-left runs are reordered, mirrored, and joined. A left-to-right line
starts at the text viewport's left edge; a right-to-left line is mirrored and
starts at its right edge. The horizontal scroll moves each line away from its
own start edge, and the line is clipped to the text viewport, never drawing
into the gutter. A line of printable ASCII needs no layout.

The focused caret marks its character in reverse video, both cells of a wide
one, or at a line's end a reversed blank just past the content on the end
side: right of a left-to-right line, left of a right-to-left one. A selection
marks whole characters. A click on a character names its start; past the
content, the end side names the line's end and the start side its start.

## Styles and Links

An optional style source says what each part of a line means. It has the
shape `( line-a line-u map -- )` and fills `map[0..line-u)` with one meaning
per byte from [text-style](../../text/text-style.md), 0 for plain text; the
scanners of [syntax](../../text/syntax.md) have that shape. A character takes
the meaning of its first byte. Lines are styled only as they are drawn,
published, or clicked, so a text area without a style source pays nothing.

CELL draws each meaning in the look the widget's palette
([style-palette](../style-palette.md)) gives it: the meaning's colour, with
its attributes added to the drawing style's. Plain text keeps the drawing
style, and a selection or caret adds reverse video on top of a look. Each
line is drawn in one call, whether it is printable ASCII or laid out.

The published `TEXT_AREA` entry carries each carried row's style runs,
counted in Unicode scalars, from the same style source, so CELL and a rich
renderer show the same meanings.

The owner may also mark the text from one byte offset to its end with one
meaning (`TXTA-MARK-FROM!`), as Pad marks the text past what a destination
takes with `TSTY-ERROR`. The mark goes into the same map after the style
source has filled it, so CELL draws it and the published rows carry it
alike. A text area with no style source styles only the lines the mark
reaches, each from plain text. A changed mark draws the widget whole, since
it can change rows the typing did not.

Ctrl and a primary press on a character a link covers follows the link
instead of placing the caret, as does a renderer's `KEY-MOUSE-TEXT-FOLLOW`
at a link. The widget calls its follow word with the link's line, the byte
offset of the press in that line, and the widget. The follow word looks up
the target and decides what happens; the line stays valid only until it
calls another textarea word, so it copies what it needs first. A plain press
on a link places the caret, so the link's text can still be edited.

## Descriptor Layout (264 bytes)

| Offset | Field | Type | Description |
|--------|-------|------|-------------|
| +0..+39 | header | widget header | Standard 5-cell header, type=`WDG-T-TEXTAREA` |
| +40 | buf-a | address | Pointer to text buffer |
| +48 | buf-cap | u | Buffer capacity in bytes |
| +56 | buf-len | u | Current text length in bytes |
| +64 | cursor | u | Cursor position (byte offset into buffer) |
| +72 | scroll-y | u | Vertical scroll offset (line index of first visible row) |
| +80 | on-change | xt | Change callback xt (0 = none); `( widget -- )` |
| +88 | selection anchor | i | Byte offset, or -1 when absent |
| +96 | gap buffer | address | Bound `GB` handle, or 0 for flat mode |
| +104 | undo state | address | Bound undo handle, or 0 |
| +112 | style source | xt | Marks what each byte of a line means, or 0 |
| +120 | gutter hook | xt | Optional gutter-paint hook |
| +128 | gutter width | u | Columns reserved before editor content |
| +136 | scroll-x | u | Horizontal scroll in cells, from each line's start edge |
| +144 | instance | u | Nonzero process-lifetime identity for this widget allocation |
| +152 | palette | address | CELL look of each meaning, or 0 for `SPAL-DEFAULT` |
| +160 | follow word | xt | Follows a link, or 0 |
| +168 | drawn revision | i | The revision its last draw showed, or -1 before the first |
| +176 | drawn place | u | Its region's row and column at that draw, as one cell |
| +184 | drawn size | u | Its region's height and width at that draw, as one cell |
| +192 | typed from | i | The revision the typing since that draw began at |
| +200 | typed to | i | The revision after the last of that typing |
| +208 | typed first | u | The first viewport row that typing changed |
| +216 | typed end | u | The row after its last, equal to the first for none |
| +224 | caret word | xt | Told when an event moves the caret or the selection, or 0 |
| +232 | refusal word | xt | Told when memory refuses an edit or a whole text, or 0 |
| +240 | refused | flag | The last edit or whole text was refused for want of memory |
| +248 | mark from | i | The text from this byte offset to its end is marked, or -1 |
| +256 | mark meaning | u | The meaning the mark gives it |

## API Reference

### Constructor / Destructor

| Word | Stack | Description |
|------|-------|-------------|
| `TXTA-NEW` | `( rgn buf-a buf-cap -- widget )` | Allocate + init; empty, cursor at 0, scroll at 0 |
| `TXTA-FREE` | `( widget -- )` | Free the descriptor (not the buffer) |

### Content

| Word | Stack | Description |
|------|-------|-------------|
| `TXTA-SET-TEXT` | `( text-a text-u widget -- )` | Set text, cursor at end; a text longer than a flat buffer, or one a gap buffer cannot hold for want of memory, is refused with `TXTA-REFUSED?` true |
| `TXTA-GET-TEXT` | `( widget -- addr len )` | Allocate a contiguous text snapshot; caller must `FREE` `addr`; `0 0` when memory cannot hold it |
| `TXTA-LENGTH` | `( widget -- u )` | Bytes of text held, in either mode |
| `TXTA-BUFFER@` | `( widget -- buf cap )` | The flat buffer `TXTA-NEW` or `TXTA-BUFFER!` gave the widget, so that the caller that owns it can free it |
| `TXTA-BUFFER!` | `( buf cap widget -- flag )` | Move a flat-mode widget to `cap` bytes at `buf` that already hold its text; false, changing nothing, in GB mode or when `cap` is less than the text |
| `TXTA-CLEAR` | `( widget -- )` | Clear buffer, reset cursor and scroll |

### Cursor and Identity Queries

| Word | Stack | Description |
|------|-------|-------------|
| `TXTA-CURSOR-LINE` | `( widget -- n )` | 0-based line number of cursor position |
| `TXTA-CURSOR-COL` | `( widget -- n )` | Characters before the caret on its line |
| `TXTA-CURSOR-CELL` | `( widget -- n )` | Cells from the caret line's start edge to the caret |
| `TXTA-CURSOR-X` | `( widget -- x )` | The caret's column in the text viewport after the gutter, scrolled |
| `TXTA-INSTANCE@` | `( widget -- token )` | Stable, nonpointer identity for this allocation's lifetime; not a document or renderer key |
| `TXTA-GENUINE?` | `( widget -- flag )` | A live text area this module made, by its type, draw and handle words, identity and region. Pure and unguarded, for UIDL's checks of a mounted widget |

### Caret, Selection, and View

These are the words an owner uses for the caret, the selection and the
view; each that changes one moves the widget's revision (`WDG-REVISION`).

| Word | Stack | Description |
|------|-------|-------------|
| `TXTA-CURSOR@` | `( widget -- offset )` | The caret's byte offset in the text |
| `TXTA-CURSOR!` | `( offset widget -- )` | Put the caret at `offset`, kept within the text, and drop any selection |
| `TXTA-SELECT` | `( start end widget -- )` | Select from `start` to `end`, kept within the text, with the caret at `end` |
| `TXTA-SELECT-ALL` | `( widget -- )` | Select the whole text |
| `TXTA-SELECTION?` | `( widget -- flag )` | A selection is active |
| `TXTA-GET-SEL` | `( widget -- addr len \| 0 0 )` | The selected text; in GB mode a copy of the whole selection, valid until the next call, and 0 0 when memory cannot hold it |
| `TXTA-DEL-SEL` | `( widget -- flag )` | Delete the selected text; true when there was one |
| `TXTA-SCROLL-Y@` | `( widget -- line )` | The first text line in view |
| `TXTA-SCROLL-X@` | `( widget -- n )` | The horizontal scroll in cells |
| `TXTA-SCROLL-X!` | `( n widget -- )` | Set the horizontal scroll |
| `TXTA-VIEW@` | `( widget -- cursor scroll-y anchor )` | The caret, the first line in view and the selection's anchor or -1, kept while other text is bound |
| `TXTA-VIEW!` | `( cursor scroll-y anchor widget -- )` | Show a view `TXTA-VIEW@` gave over the text bound now, the caret and anchor kept within it |
| `TXTA-UNDO` / `TXTA-REDO` | `( widget -- )` | Undo or redo the last edit, as Ctrl+Z and Ctrl+Y do, with a gap buffer and an undo state bound |

### Drawing Only What Changed

| Word | Stack | Description |
|------|-------|-------------|
| `TXTA-CHANGED-ROWS` | `( widget -- first count )` | The viewport rows typing changed since the last draw, when it changed only them; `count` is 0 otherwise |
| `TXTA-DRAW-ROWS` | `( first count widget -- )` | Draw only those viewport rows over a screen that holds the last draw, and clean the widget |
| `TXTA-ADJUST-SCROLL` | `( widget -- )` | Scroll to keep the caret in view, as a draw does |

A typed character changes its row, and a line break at the end of the text
changes its row and the next, when the insert is the widget's only change:
no selection is replaced, neither scroll moves, and nothing else moves the
revision before the next draw.  The widget keeps those rows with the
revision and region of its last draw, and `TXTA-CHANGED-ROWS` names them
only while all three still hold; anything else asks for a whole draw.
The text area registers these two as its kind's partial drawer
(`WDG-PARTIAL!`), so an owner that knows its screen holds the last draw,
such as UIDL painting a clean `<textarea>` whose widget changed, redraws a
typed character's row through `WDG-DRAW-CHANGED?`.

### Text Sources

| Word | Stack | Description |
|------|-------|-------------|
| `TXTA-BIND-GB` | `( gb widget -- )` | Show a gap buffer's text (GB mode); the caller keeps it |
| `TXTA-UNBIND-GB` | `( widget -- )` | Go back to the flat buffer |
| `TXTA-GB@` | `( widget -- gb \| 0 )` | The gap buffer bound, or 0 in flat mode |
| `TXTA-BIND-UNDO` | `( ud widget -- )` | Record edits in an undo state; the caller keeps it |
| `TXTA-UNBIND-UNDO` | `( widget -- )` | Stop recording edits |

### Callbacks, Styles, and Links

| Word | Stack | Description |
|------|-------|-------------|
| `TXTA-ON-CHANGE` | `( xt widget -- )` | Set on-change callback; `( widget -- )` |
| `TXTA-STYLE!` | `( xt widget -- )` | Set the style source `( line-a line-u map -- )`, or 0 |
| `TXTA-PALETTE!` | `( palette widget -- )` | Set the CELL palette, or 0 for the default |
| `TXTA-MARK-FROM!` | `( off meaning widget -- )` | Mark the text from byte offset `off`, a character's first byte, to its end with `meaning`, over the style source's; -1 marks none |
| `TXTA-ON-FOLLOW!` | `( xt widget -- )` | Set the follow word `( line-a line-u pos widget -- )`, or 0 |
| `TXTA-ON-CARET!` | `( xt widget -- )` | Set the caret word `( widget -- )`, or 0 |
| `TXTA-ON-REFUSE` | `( xt widget -- )` | Set the refusal word `( widget -- )`, told when a fixed buffer or memory refuses an edit, or 0 |
| `TXTA-REFUSED?` | `( widget -- flag )` | The last edit or whole text was refused: it did not fit a fixed buffer, or memory could not hold it |

The caret word runs after an event the text area takes moves its caret or
its selection, so an owner's status line showing the caret's place can
change in the same frame as the caret. An edit also moves the caret, and
calls the change word first, from inside the event; a word the owner calls
itself, such as `TXTA-CURSOR!`, tells nothing, since the owner knows.

### Renderer-neutral text-area observation

| Word | Stack | Description |
|------|-------|-------------|
| `TXTA-TEXT-AREA-MEASURE` | `( root-key builder widget -- bytes status )` | Exact measure of one native `TEXT_AREA` entry |
| `TXTA-TEXT-AREA-CAPTURE` | `( root-key dst cap builder widget -- bytes status )` | Copy one exact pointer-free entry into caller storage |
| `TXTA-TEXT-AREA-STORAGE-DISJOINT?` | `( address bytes widget -- flag )` | Check caller storage against the complete live textarea source graph |

Both words run the same allocation-free build path. The root is local to the
widget region: row 0, the gutter column, region height, and region width minus
the gutter. The upper lifecycle owner supplies attachment identity and later
translates/clips that local root into its selected retained region.

The entry carries the logical viewport rows plus any off-viewport caret or
selection-anchor row. Line keys are stable coordinate keys `line + 1`. Each
row is published as CELL shows it (`UTF8-SAFE-COPY` in
[utf8](../../text/utf8.md)): bytes that are not UTF-8,
C0 controls other than TAB, and DEL become U+FFFD, one for each unit
`UTF8-DECODE` reads, so a file that is not text, such as a binary file Pad
opens, still publishes a valid row. Cursor and anchor offsets count those
published scalars; a position inside a well-formed character is refused.
Columns count cells: the widest line's width, or the scrolled viewport's right
edge when that is further. Flat lines are read in place and gap-buffer lines
through one line copy, with no 1,024-byte scratch limit or whole-document
flatten. The caller still performs the one deep collection validation before
freezing or publication.

Before either measure or copy, the producer validates the widget and region,
the flat buffer or complete gap-buffer descriptor/backing spans, its own
module scratch, and—when gap-backed—the lower gap-buffer module's complete
shared scratch span. Gap-buffer line count and packed line starts are then
correlated with the logical byte scan: line zero starts at zero, every later
start strictly increases within content and immediately follows an LF, and the
indexed count equals the actual row count. No `GB-LINE-*` or position query
consumes the index before this proof. Invalid, wrapping, unaligned, stale, or
aliased source graphs fail closed.

### Key Handling (via `WDG-HANDLE`)

| Key | Action |
|-----|--------|
| Printable char | Insert at cursor |
| Backspace / Ctrl-H | Delete the character before the cursor |
| Delete | Delete the character at the cursor |
| Left / Right | Move the cursor one character in logical order |
| Up / Down | Move to the adjacent line, keeping the caret's viewport column |
| Home | Move cursor to start of line |
| End | Move cursor to end of line |
| Enter / CR | Insert newline (`0x0A`) |
| Page Up | Move up by viewport-height lines (clamp to top), keeping the viewport column |
| Page Down | Move down by viewport-height lines (clamp to last line), keeping the viewport column |
| Ctrl+Left | Move cursor left to start of previous word |
| Ctrl+Right | Move cursor right to end of next word |

### Pointer Handling (via `WDG-HANDLE`)

A pointer cell maps back through the default layout, one logical line per
row laid out as [Characters and Cells](#characters-and-cells) says. A cell in
the gutter means the text viewport's first column; a cell above or below the
viewport, reached by a drag, clamps to its first or last row.

| Event | Action |
|-------|--------|
| Primary press | Place the caret and clear the selection |
| Shift + primary press | Move the caret, keeping or starting the selection anchor |
| Ctrl + primary press on a link | Follow the link; elsewhere, place the caret |
| Drag | Extend the selection to the cell |
| Release | Drop a selection that ended empty |
| Wheel | Scroll three lines; a caret the view leaves moves to the nearest visible line, keeping its viewport column |
| `KEY-MOUSE-TEXT-PLACE` | Place the caret at `KEY-MOUSE-TEXT-KEY` (line + 1) and `KEY-MOUSE-TEXT-OFFSET` |
| `KEY-MOUSE-TEXT-EXTEND` | Extend the selection to that text position |
| `KEY-MOUSE-TEXT-FOLLOW` | Follow the link at that text position, if one is still there |

The three text codes carry a position that a rich renderer took from its own
layout, so they need no cell mapping. They clamp to the current text, and an
offset inside a character names that character's start.

## Internal Words

| Word | Stack | Description |
|------|-------|-------------|
| `_TXTA-CURSOR-LINE` | `( -- n )` | Line index (0-based) of cursor position |
| `_TXTA-LINE-COUNT` | `( -- n )` | Total number of lines in the buffer |
| `_TXTA-SOL` | `( line -- off )` | Start-of-line byte offset for line N |
| `_TXTA-EOL` | `( line -- off )` | End-of-line byte offset for line N |
| `_TXTA-LINE-OFF` | `( line -- off len )` | Start offset and length of line N |
| `_TXTA-CURSOR-COL` | `( -- n )` | Scalars before the cursor on its line |
| `_TXTA-COL-OFF` | `( line-off scalars -- off )` | Byte offset that many scalars into a line |
| `_TXTA-L-PREP` | `( line -- ok? )` | Take a line's text and lay it out unless it is printable ASCII |
| `_TXTA-L-CARET-V` | `( byte-off -- v )` | Visual column where the caret shows (APT-1-TEXT 9.2) |
| `_TXTA-L-V>BYTE` | `( v -- byte-off )` | Position a visual column names (APT-1-TEXT 9.1) |
| `_TXTA-L-ORIGIN` | `( -- x )` | Text viewport column of the prepared line's visual column 0 |
| `_TXTA-PREV-CHAR` / `_TXTA-NEXT-CHAR` | `( -- off )` | Character boundary before or after the cursor |
| `_TXTA-SNAP` | `( off forward? -- off' )` | Move an offset inside a character to its end or start |
| `_TXTA-VERT` | `( line -- off )` | Position on a line under the caret's viewport column |
| `_TXTA-INSERT` | `( cp -- )` | Insert codepoint at cursor, shift tail |
| `_TXTA-DELETE` | `( -- )` | Forward-delete at cursor |
| `_TXTA-BACKSPACE` | `( -- )` | Delete before cursor |
| `_TXTA-LEFT` | `( -- )` | Move cursor back one character |
| `_TXTA-RIGHT` | `( -- )` | Move cursor forward one character |
| `_TXTA-HOME` | `( -- )` | Move cursor to start of current line |
| `_TXTA-END` | `( -- )` | Move cursor to end of current line |
| `_TXTA-UP` | `( -- )` | Move cursor to the previous line, keeping its viewport column |
| `_TXTA-DOWN` | `( -- )` | Move cursor to the next line, keeping its viewport column |
| `_TXTA-PGUP` | `( -- )` | Move cursor up by viewport-height lines |
| `_TXTA-PGDN` | `( -- )` | Move cursor down by viewport-height lines |
| `_TXTA-IS-WORD-CHAR` | `( byte -- flag )` | True if byte is alphanumeric or underscore |
| `_TXTA-WORD-LEFT` | `( -- )` | Move cursor to start of previous word |
| `_TXTA-WORD-RIGHT` | `( -- )` | Move cursor past end of next word |
| `_TXTA-FIRE-CHANGE` | `( -- )` | Invoke on-change callback if set |
| `_TXTA-SCROLL-ADJ` | `( -- )` | Scroll so the caret's line and cell are visible |
| `_TXTA-DRAW-LINE` | `( row -- )` | Draw one visible line at terminal row |
| `_TXTA-L-STYLE` | `( -- )` | Style the prepared line through the style source |
| `_TXTA-LINK?` | `( off -- flag )` | Whether a link covers the character at an offset |
| `_TXTA-FOLLOW` | `( off -- followed? )` | Follow the link at an offset through the follow word |
| `_TXTA-DRAW` | `( widget -- )` | Full draw: scroll-adjust, draw all visible rows |
| `_TXTA-HANDLE` | `( event widget -- consumed? )` | The handler: takes an event, then tells the caret word if it moved the caret or the selection |
| `_TXTA-HANDLE-EVENT` | `( event widget -- consumed? )` | Key and pointer dispatch |

## UIDL-TUI Integration

When a UIDL `<textarea>` element is materialized by the UIDL-TUI
backend (`uidl-tui.f`), the following happens:

1. **Materialization** (`_UTUI-MAT-TXTA`): Allocates a 4096-byte
   buffer; calls `TXTA-NEW`; sets initial text from the `text=`
   attribute if present; stores the widget pointer in the element's
   sidecar `wptr` cell.

2. **Render** (`_UTUI-RENDER-TEXTAREA`): Syncs the proxy region from
   `_UR-*` layout vars, propagates focus state from sidecar to
   widget flags, delegates to `_TXTA-DRAW`.

3. **Events** (`_UTUI-H-TEXTAREA`): Syncs proxy region and focus
   from sidecar, delegates to `_TXTA-HANDLE`.

4. **Dematerialization**: Frees the buffer (read from widget+40),
   then frees the widget descriptor via `TXTA-FREE`.

## Design Notes

- **Buffer is caller-owned.** The descriptor stores a pointer to the
  caller's buffer. `TXTA-FREE` frees only the descriptor, not the
  buffer. When used through UIDL-TUI, both are freed during
  dematerialization.
- **Characters, not bytes.** The caret stays on character boundaries,
  and widths and columns count cells. If a line cannot be laid out for
  lack of memory, movement falls back to scalar boundaries.
- **Vertical scroll.** `_TXTA-SCROLL-ADJ` ensures the cursor's line
  is within the visible region. The scroll offset is a line index.
- **Line splitting.** Lines are separated by `0x0A` bytes. Flat mode scans
  sequentially; gap-buffer mode uses its maintained line index.
- **Module VARIABLE pattern.** Internal words use `_TXTA-W` to avoid
  passing the widget pointer on every call. `_TXTA-DRAW`,
  `_TXTA-HANDLE`, `TXTA-CURSOR-LINE`, and `TXTA-CURSOR-COL` set it
  at entry.
- **KDOS CMOVE note.** Uses `CMOVE ( src dst u -- )` with non-standard
  argument order per KDOS convention.
- **KDOS FREE note.** `TXTA-FREE` uses `FREE` without `DROP` (KDOS
  FREE is `( addr -- )`, not standard `( addr -- ior )`).
- **On-change callback.** `_TXTA-FIRE-CHANGE` is called at the end
  of `_TXTA-INSERT`, `_TXTA-DELETE`, and `_TXTA-BACKSPACE`. The
  callback receives the widget pointer: `( widget -- )`. It is safe
  to not set a callback (xt = 0 means no call).
- **Word movement.** `_TXTA-WORD-LEFT` and `_TXTA-WORD-RIGHT` use a
  two-phase skip: first skip non-word characters, then skip word
  characters (or vice-versa). Word characters are `a-z`, `A-Z`,
  `0-9`, and `_`.
- **Page movement.** Page Up/Down move by the widget region height
  (`WDG-REGION RGN-H`) lines, clamped to the document bounds.

## See Also

- [input.md](input.md) — Single-line input widget (same buffer model)
- [widget.md](../widget.md) — Base widget header and protocol
- [uidl-tui.md](../uidl-tui.md) — UIDL-TUI backend integration
