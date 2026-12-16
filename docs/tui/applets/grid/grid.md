<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Grid

Grid is Akashic's small spreadsheet and CSV workspace. It runs standalone with
`GRID-RUN` or inside Desk through `GRID-ENTRY`.

**Provider:** `akashic-tui-grid`

## Ownership and exact targeting

Grid owns workbook, sheet, cell, range, formula, recalculation, and tabular
import/export semantics. The current implementation has one worksheet backed
by `/grid.csv`; named native workbooks and durable workbook identity are
later Grid work, not Library or Desk state. Grid does not own Library metadata,
corpus indexing, scheduling, provenance graphs, or a general database.

The selected cell is local UI state and may be exposed only as an observation.
It is not a consequential mutation target. A general or Agent-visible edit
must name the exact workbook, sheet, coordinate/range, complete value/formula
operands, and expected domain revision. The current
`grid.cell.set-selected` compatibility surface depends on hidden selection and
must not be widened; Gate 10A replaces it with exact-target operations. Gate 1
changes no capability or runtime behavior.

An eventual “Collect in Library” action copies one explicit admitted UTF-8
CSV/text export into a new immutable Library capture. It neither transfers the
Grid workbook to Library nor lets Library become a spreadsheet owner. Opening
that capture as a workbook would be an explicit Grid import with a new
Grid-owned identity.

## Worksheet

A worksheet holds the cells that have text, in as many rows and columns as
they need. Columns are named by letters as spreadsheets name them: `A` to `Z`,
then `AA`, `AB` and on to `ZZ`, `AAA`. Each cell with text is one record of a
table kept in row order, then column order, and its text lies on the heap, as
long as it is; a cell with no text takes no memory. Memory bounds a sheet. Its
positions stop only where the canonical text grid's 32-bit coordinates do:
4,294,967,294 rows, and 357,913,940 columns, the most that fit at the widest
cell width after the widest row header. Only visible rows and columns are
painted. Headers remain fixed while selection movement adjusts the viewport,
so the same widget works full-screen and in a compact Desk tile.

Cells retain their source text and a cached integer result. The formula bar
always shows the selected cell's source while formula cells display their
result in the sheet. Errors render as `#ERR` without preventing unrelated cells
from evaluating.

The visible worksheet uses the canonical `TGRID` widget. One caller-owned,
double-banked `USCOL-F-TEXT-GRID` value supplies ordinary CELL drawing,
selection, and renderer-neutral capture. Each bank lies on the heap and grows
to the largest model it has had to hold; a model memory cannot hold leaves the
widget showing the last one and says once that memory ran out. The model
declares the sheet's extent as its used rows and columns or the view's end,
whichever is further. An item's key holds its place, the header row and the
row header counting as row and column 0, so cell keys remain stable across
scrolling and resize. Text, number, computed formula result, and error cells
carry explicit roles; the renderer never evaluates formulas or discovers a
role by parsing the display string. Header roles cannot be selected. A primary
pointer press or rich whole-cell PLACE selects the same cell as keyboard
navigation, and editing continues through the existing prompt and actions.
Quoted line breaks and other source controls are projected as display
replacement characters without changing the saved cell source.

The formula bar is the panel's first row: one read-only TEXT field through
the shared field widget (`tui/widgets/field.f`), so a rich terminal gets it
as a field and CELL draws it from the same model. Its label is the selected
cell's name, from the second column, and its value the cell's source from
the ninth column to one before the row's end, as a display shows it: a
quoted line break or other control shows as a replacement character. Each
change to the sheet or the panel's width binds a new revision of it; a
panel too narrow for one cell of source shows no bar. A name longer than six
characters moves the value two columns past it. The model's bank is sized to
the name and the source. The grid begins one row below it, with a row header
as wide as the largest row number shown and a space, four columns at least,
and data columns ten cells wide below a 60-column panel width, or twelve cells
wide otherwise. Logical column spans
preserve those unequal widths and their hit rectangles. The full selected
cell, including its trailing spacer, is highlighted; text retains that spacer.
CELL rendering uses the shared widget's role and selection attributes. The
widget keeps Grid's colours for unselected cells: numbers in colour 81,
formula results in 42 and errors in 203; the selected cell is drawn in
reverse video instead.
Unchanged draws reuse the bound model. Edits, selection, viewport changes,
and resize rebuild an inactive bank and publish it only after validation.
Plain CELL mode remains complete when typed rich cells are unsupported.

## Formulas

Formulas begin with `=` and currently support:

- signed integer literals;
- cell references by name, such as `A1`, `AB12` or `aa3`;
- `+`, `-`, `*`, and `/` with normal precedence;
- parentheses;
- inclusive ranges through `SUM(A1:B4)`;
- recursive references and cycle detection.

Division by zero, malformed expressions, invalid references, and cycles produce
`#ERR`. Dependency walks are bounded to 20 cells. A cycle and an acyclic chain
that exceeds that bound are tracked as distinct internal errors, and neither
can write beyond the evaluator stacks. Recalculation is scalar and
deterministic. It clears evaluation marks, then evaluates each cell that holds
text while resolving referenced cells on demand. `SUM` walks the records in its
range, so a range over rows that hold few cells costs what those cells cost.

## CSV Persistence

`/grid.csv` is both the native first-slice document and the interchange format.
The reader handles quoted fields, doubled quotes, commas, LF/CRLF records,
quoted line breaks, and empty cells. A field and a sheet take as many bytes,
rows and columns as the file gives them. Import is intentionally strict:
quotes may only open at the start of a field, and only a delimiter, record
ending, or end-of-file may follow a closing quote. Lone CR bytes, unclosed
quotes, junk after a closing quote, invalid UTF-8, and a field past the last
row or column a sheet addresses are rejected rather than clipped or
reinterpreted.

Reload first recovers any interrupted replacement, reads the file's size and
then exactly that many bytes into a buffer of that size, and decodes each field
in place. It builds the new sheet in a table of its own, which replaces the
current one only once the whole file is read; a malformed file, or one memory
cannot hold, frees what was built. A failed reload therefore keeps the current
sheet and its dirty state, and says when memory was the cause. It also blocks
saves, preventing a malformed, unread or uncertain external source from being
overwritten until a clean recovery and reload succeeds.

The exact-read path runs inside a caller-owned access scope (`vfs-access.f`),
which owns the file descriptor and restores the volume's current directory.
The scope relinquishes descriptor ownership before it closes, so a close that
takes effect and then throws cannot be retried. A cleanup fault becomes a load
I/O failure: CSV validation and model publication do not run, the sheet and
dirty state are preserved, and saves remain source-blocked until a clean
reload.

Edits mark the sheet unsaved and repaint immediately. An edit memory cannot
hold leaves the cell unchanged and says so. `Ctrl+S` measures the CSV, writes
it into a buffer of exactly that size, which goes back when the save ends, and
uses checked staged replacement: the candidate is written, read back, synced,
and published without truncating the live file first. A sheet whose CSV
memory cannot hold is not saved, and Grid says memory was short.
Failures known to have rolled back leave the sheet dirty and immediately
retryable; only an ambiguous/corrupt replacement state blocks another save
until recovery and reload succeed.
`Ctrl+R` confirms before discarding unsaved edits, reloads, and recalculates.
Closing a dirty Grid also requires confirmation through the app lifecycle close
contract; the quit action itself only requests closure, so it cannot prompt a
second time.

## Keys

| Key | Action |
|---|---|
| Arrow keys | Move one cell |
| Tab / Shift+Tab | Move right or left |
| Page Up / Page Down | Move one visible page |
| Home / End | First or last used column |
| Enter or F2 | Edit the selected cell |
| Printable character | Replace the selected cell and begin editing |
| Delete | Clear the selected cell |
| Ctrl+G | Go to an A1 cell name |
| F9 | Recalculate |
| Ctrl+S | Save `/grid.csv` |
| Ctrl+R | Reload `/grid.csv` |
| Ctrl+Q | Quit standalone Grid |

## Public Words

| Word | Stack | Purpose |
|---|---|---|
| `GRID-ENTRY` | `( desc -- )` | Fill an application descriptor for Desk |
| `GRID-RUN` | `( -- )` | Run Grid in the shared app shell |

## Verification

`python3 local_testing/akashic_tui.py smoke --profile grid` edits `D2` to
`=B2*C2+5`, asserts the result `41`, asserts that `SUM(D2:D3)` updates to `91`,
checks that the formula bar shows the edited source, saves and reloads the
sheet, verifies quoted CSV and formula source in live
MP64FS bytes, reports a self-reference as `#ERR`, recovers after clearing it,
and checks the results after terminal resize.

`python3 local_testing/akashic_tui.py smoke --profile grid-eval` checks the
dependency-stack boundary, a maximum-depth chain, an over-depth chain, cycle
classification, and recovery on recalculation, then a sheet with columns past
`Z`, rows a million apart and at the last row a sheet addresses, a `SUM` over a
range that holds few cells, and a 300-byte cell.

`python3 local_testing/akashic_tui.py smoke --profile grid-contracts` exercises
strict CSV acceptance and rejection, fields, rows and columns past the old
64-by-16 sheet and its 40-byte cells, a writer whose buffer is exactly the
CSV's size, a 98,305-byte source read whole, short-read preservation, source blocking, failed-sync rollback,
retry-after-rollback, replacement-artifact cleanup, and close-callback
registration in a live MP64 image. It injects an after-effect throw from
descriptor close and verifies single-attempt cleanup, descriptor free-list
integrity, and preservation of the dirty model under that fault.

## Deliberate Next Steps

The larger Grid design still includes exact-target capabilities, named
open/save-as workbooks, typed values, dependency-directed incremental
recalculation, more aggregate functions, range selection and undo, multiple
sheets, row/column operations, sorting/filtering, charts, and a versioned
workbook format. CSV remains the portable interchange boundary as those
arrive.
