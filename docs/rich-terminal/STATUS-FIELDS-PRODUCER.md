<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Structured status publication

`hybrid-screen-producer.f` lowers the ordinary `USF` status fields captured by
`USFSN` and `RUHA` into the engine's static STATUS_FIELD lane. It preserves the
one-row field rectangle, explicit label/value split, authored text, severity
and emphasis. There is no application-name or text-pattern inference. Ordinary
CELL drawing remains the fallback and does not depend on negotiation.

## Composition and bounds

The constructors take `max-status-native` immediately after
`max-data-graphics-native` (and before `max-field-native`,
`max-dialog-native` and `max-pictures`):

```forth
RTHP-STORAGE-BYTES
  ( max-documents max-records max-source-text max-collection-native
    max-data-graphics-native max-status-native max-field-native
    max-dialog-native max-pictures max-cols max-rows -- bytes|0 )

RTHP-INIT
  ( adapter facade arena-a arena-u max-documents max-records max-source-text
    max-collection-native max-data-graphics-native max-status-native
    max-field-native max-dialog-native max-pictures max-cols max-rows
    owner owner-generation
    region first-object first-series producer -- scb-status )
```

Zero selects no status bank. The bound is an aligned unsigned 32-bit byte
capacity; zero is valid. Each native field needs at least the 72-byte USF header,
so `max-status-native / 72` bounds the descriptor, object and correlation counts.
There is no independent hardcoded field-count limit.

The producer reserves separate status descriptor and native source banks,
208-byte static records, a dense label/value text bank, and 40-byte source
correlations. Each possible object adds one claim, the corresponding residual
planner events, and that claim kept whole in each target bank. Both immutable target
banks reserve used static records, correlations and text. All capacities enter
the same checked storage calculation and owner/preflight accounting as the
older families. The embedded hybrid/admission records and target headers grow
without overlapping neighboring records.

## Publication and fallback

The source import checks exact aggregate and per-document slices before
copying. A missing STATUS_FIELDS capability or insufficient local status bank
omits the entire status source lane before object IDs, claims or output text
are assigned. The status output follows controls and instruments in the object
namespace; residual glyphs follow status. Status objects share the base content
region. No region or pane geometry changes are introduced here.

Only fully contained one-row fields are published. Hidden or partially clipped
fields keep their ordinary representation. Local capacity refusal rolls back
the complete status claim suffix, then rebuilds residual glyphs. An opaque
provider refusal first retries without status before removing an older
optional family. Every rebuilt family combination also gets its status-free
retry, including the final menu-plus-residual candidate. Invalid source remains
invalid rather than being recategorized as an unsupported optional feature.

Frozen identity order does not establish the final painter of overlapping
semantic roots. Two overlapping status fields therefore fall back together.
The viewer paints each region's popups last and checks their hits first.
The producer can therefore keep fields, buttons, status fields, dividers
and scrollbars beneath a popup from their own document. It checks the
menu claim against the frozen open menu and its children. The bar,
closed titles and other documents in the same layer receive no such
exception.

An unresolved overlap with a menu, collection or instrument rectangle
refuses the candidate. Retaining the older claim could hide the
ordinary status pixels. For an active rich owner, the existing empty hidden
START and reveal acknowledgement retire the old rich plane before the complete
CELL frame becomes authoritative.

## Lifetime and reuse

Packed static strings are addresses into their bank's own immutable text
section, not borrowed pointers. Each correlation preserves document attachment, source
index, mounted generation, relation root key and native field key. An unchanged
clone moves each string to the clone's own text section. A retained DELTA keeps the status lane
when its identities, geometry and roles match; normalization then preserves
the acknowledged IDs and base region, and each field whose severity, emphasis,
label or value changed is replaced in place with STATIC-REPLACE, which reads
its text from the bank. Pad's line and column readout therefore no
longer forces a complete replacement on every caret move. A changed identity,
geometry or role still uses a complete retained replacement.

Fixed-candidate validation checks the exact static admission totals, canonical
empty spans, dense owned text, sequential IDs, field geometry and matching claim
rectangles before emission. STATUS_FIELD remains noninteractive; it adds no
input target or host-side state mutation.

## Executed qualification

The focused producer suite executes production Forth words on both Python and
native simulator backends. Its 54 cases cover authored slots and UTF-8, exact
claims and IDs, capability absence, independent local capacity, malformed source
slices, invalid USF state, clipping and hidden fallback, overlapping roots,
immutable packed text, reuse and normalization, fixed-candidate mutations, and
legacy zero-capacity sizing. The overlap test feeds the real lowering refusal
into the production active-owner blank/reveal state machine with a scripted
provider, and verifies retirement only after acknowledgement.

The existing instrument reuse, glyph growth and blank-frame suites also pass
(168 cases). These bounded tests do not replace the composed Desk run or claim
physical display, UART, audio or socket qualification.

## Desktop qualification

STATUS_FIELDS passed the complete Desk journey on 2026-09-30 and is selected
in the rich Desktop profile (`desktop-apt1`). The run used
`local_testing/run_headless_grid_acceptance.py`. It starts Desk through the
real `megapad.main --mode simulator --executor native` entry point, replaces
only the Unix listener with in-process dispatch, and composes into an SDL
dummy sink. It does not cover sockets, a physical display, audio or UART.

All 52 journey stages passed, including menus, the launcher, list selection,
rename by drag, edit and cancel, Unicode input in Pad and Daybook, and link
following. Every pane published authored status fields, Sound Lab's once it
had launched, and their values changed during the journey. The combined
[shell run](DESK-SHELL-COMPOSITION.md#desktop-qualification) repeated these
checks. Both runs predate in-place STATIC-REPLACE inside a DELTA, which the
focused suite covers.

These acceptance rules came out of the run and remain in force:

- A typed status value is evidence of authored state only. It never counts
  as visible text in marker checks.
- File Explorer's selected path and Pad's caret readout may come from an
  exact authored STATUS_FIELD in that pane's ordinary status row.
- Row checks use exact pane bounds, not proportional tile bounds. Desk
  reserves divider cells, and the ordinary menu, body and status stack leaves
  the pane's last row unused. Prompt checks exclude the dividers but still
  reject unexpected text inside the prompt.
- The initial ready check covers the five applets present at start. Sound
  Lab's status fields are required at the final snapshot, after its launch.
- A failure or a long wait saves the actual offer and composed image for
  replay.

The producer's storage, including its STATUS_FIELD banks, is no longer sized
up front: it starts small and grows from Desk's memory as the screen and its
content need.

From the Akashic checkout, with the paired MegaPad native extensions built:

```sh
python local_testing/run_headless_grid_acceptance.py \
  --megapad-root /path/to/megapad --output build/status-qualification \
  --require-status-fields
```
