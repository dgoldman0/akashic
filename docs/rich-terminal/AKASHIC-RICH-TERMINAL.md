<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Akashic rich-terminal engine and UIDL output contract

Status: normative implementation contract and historical qualification record
for the Phase 3 Akashic rich-terminal mode and its UIDL output integration. The
selected Desk composition advertises
`RET_CORE | RET_INSTRUMENT | RET_CONTROLS | RET_CONTROL_COLLECTIONS |
RET_CONTROL_ITEMS`, plus the Desk producer families of section 0.5, and
implements one draw-keyed aggregate projection of every visible attached
UCTX. It extends the historically qualified semantic UIDL
menus plus residual `GLYPH_RUN` coverage with canonical text and tab
collections, canonical list and tree item views, and canonical
`DATA_GRAPHICS` instruments. Initial or uncertain surfaces use hidden
replacement and reveal; compatible later draws use `RET_DELTA` against the exact
target whose transaction the terminal accepted (`TX_RESULT`).

As historical menu-plus-residual qualification, a local pygame journey at
Akashic `d24540e` with MegaPad `c7045d6` passed the
complete Desk frame, Pad's real semantic File menu activation/open/close path,
a real Pad edit, a real Daybook task insertion and date navigation, and the
ordinary Daybook-to-Pad shared-resource handoff. It qualifies those exact
committed heads, including the eleven optimization commits through `e754ac1`,
at the host presentation API boundary `pygame.display.flip()`. The selected
Desk/Pad/Daybook contractual checkpoint is closed for that historical
menu-plus-residual path. This is not proof of physical UART delivery, panel
scanout, e-paper refresh, touch, or the newer semantic collection vertical.

The current semantic-collections path observes
Pad's mounted editor and authored output `TXTA` values as `TEXT_AREA` roots,
Pad's canonical buffer tabs as `TABSET`/`TAB`, and Daybook's canonical `TGRID`
as `TEXT_GRID` through the same ordinary direct-or-mounted draw relation and
collection snapshot. RUHA carries all three frozen graph shapes, while the
neutral engine, APT-1 bridge, hybrid producer, claim path, aggregate
accounting, and acknowledged input route lower the complete collection family.
Collection capability bit 9 is active in the selected source/profile. A
collection-only local X11 journey at Akashic `dd27f34` with MegaPad `29bdfd6`
historically qualified Pad edit, Daybook grid navigation, the ordinary
shared-source open into Pad, sparse tab append, and acknowledged activation of
the original Pad tab.

The current full vertical additionally freezes ordinary `DATA_GRAPHICS` and
lowers `READOUT`, `METER`, and `STATUS` through the neutral `INSTRUMENT` family.
Akashic `4b6a475` with MegaPad `29bdfd6` passed nineteen complete local X11
offers through exact sink acknowledgement, continued through the ordinary Desk
launcher overlay into a normally launched Sound Lab, rendered its exact 8/2/3
instrument family, and preserved the exercised Pad editor/tab and Daybook grid
state across legitimate full-replacement wire-ID rebasing. The exact evidence
is recorded in
`local_testing/evidence/rich-desktop-full-vertical-acceptance-20260902.md`.

The item-view slice freezes the canonical `LST` and `TREE` widgets as
`ITEM_VIEW` (`LIST`, `TABLE`, or `TREE`), lowers them through the neutral
`CONTROL-ITEMS` family, and returns the terminal's revision-bound item events
by key through the ordinary widget event path. File Explorer's folder tree
and detail table are the first consumers. Desk's catalog launcher is the
second: a Desk-owned UIDL document holding a canonical list, opened in an
applet-host overlay slot. At Akashic `e41d668` with MegaPad `465a6ad`, the
physical Desktop journey selected and opened a file in File Explorer and
launched Sound Lab from the launcher through item events
(`local_testing/evidence/item-views-journey-20260927.md`).

The cross-consumer planning inventory for the next semantic expansion is
`DESK-RICH-TERMINAL-ECOSYSTEM-INVENTORY.md`. It distinguishes the qualified
collection/instrument paths, remaining terminal-complete but Akashic-missing
data-object families, and genuinely absent generic controls across the current
Desktop and adjacent ordinary applets. It is not a capability claim or
acceptance record.

This document defines the Akashic architecture, storage, ownership, projection,
and lifecycle contract for optional rich-terminal output. It does not define
APT-1 byte encoding. The mirrored `APT-1-WIRE.md`, `APT-1-RETAINED-1.md`, and
ownership ledgers define terminal protocol identity, transactions, reset, and
retirement.

The transactional CELL output path remains independently specified by
`AKASHIC-CELL-BACKEND.md`. Rich-terminal mode adds an optional retained
projection of the same UIDL/UCTX interface already rendered into cells. It does
not create a second application UI model, replace the cell screen, or weaken
ANSI fallback.

## 0. Current implementation status and next qualification

### 0.1 Near-term execution order

The hybrid CELL/retained architecture is fixed: CELL remains the complete
mandatory fallback; retained-only updates are valid when CELL is unchanged;
and complete replacement is reserved for initial construction, reset, resize,
or genuinely uncertain topology. The retained-availability handoff and ordinary
`TX_RESULT`-baselined delta path are implemented. Incremental producer cost is the
active work: unchanged UIDL document slices, acknowledged residual rows, stable
glyph identities, immutable retry totals, compact changed-item plans, bounded
draw-plane borrows, and touched-row CELL admission are now reused rather than
rediscovered.

With the historical menu-plus-residual display-backed vertical passed, the
six-stage continuation has this durable status:

1. **Closed:** complete the ordinary Desk/Pad/Daybook gate, including Daybook
   navigation and its shared-source handoff into Pad. The qualifying evidence
   is `local_testing/evidence/rich-desktop-daybook-pad-acceptance-20260830.md`.
2. **Closed:** add bounded, opt-in guest-instruction observation and run it on
   that real journey. The valid profile is bound to Akashic `c5f2271` and
   MegaPad `6a9f10e`; its evidence is
   `local_testing/evidence/rich-desktop-phase-profile-20260830.md`.
3. **Closed:** the conservative certified-unchanged representation fast path
   is implemented at Akashic `f60811e`. On the isolated committed-head rerun,
   the exact pixel- and text-identical interaction fell from 69.5M to 44.0M
   retired guest instructions while retaining the real revision, transaction,
   composition, and ACK lifecycle. Evidence is recorded in
   `local_testing/evidence/rich-desktop-unchanged-fast-path-20260830.md`.
4. **Closed:** Pad and Daybook are acceptance targets, never collection
   providers. Applet-specific private
   semantic snapshot providers are removed. Their canonical `TXTA`/`TGRID`
   widgets now expose `TEXT_AREA`/`TEXT_GRID`, and Pad's canonical `TAB` widget
   exposes its root/descendant graph, through ordinary drawing, generic direct-
   or-mounted discovery, one collection snapshot/aggregate, and generic
   collection lowering. Desk
   derives semantic-control/object bounds and resulting provider quotas from
   the same native-bank density calculation, then routes acknowledged tab
   targets back as ordinary mouse input. Collection capability bit 9 is active
   in the selected source/profile. The collection-only Desk composition and
   ordinary Pad/Daybook interactions first passed at Akashic `dd27f34` with
   MegaPad `29bdfd6`. The full vertical at `4b6a475`/`29bdfd6` requalified that
   route and preserved the exact authored tab graph, edited Pad state, and
   navigated Daybook state while complete retained rebuilds legitimately
   assigned fresh wire IDs. It also exercised the ordinary Desk overlay and
   launched Sound Lab's complete `READOUT`/`METER`/`STATUS` family. Refusal
   continues to leave the complete residual route. Evidence is
   `local_testing/evidence/rich-desktop-full-vertical-acceptance-20260902.md`.
5. **Queued:** retain the already-implemented claim-aware acknowledged-row
   reuse and add terminal-owned damage/cadence policy for the intended e-paper
   sink. Do not duplicate the existing row-reuse path merely to satisfy this
   milestone.
6. **Open physical boundary:** close and measure the physical 115,200-baud UART
   plus panel baseline before selecting compression or a faster negotiated
   transport.

On 2026-09-26 the [rich experience plan](RICH-EXPERIENCE-PLAN.md) was placed
ahead of stages 5 and 6, which concern the e-paper sink and the physical link.
A CELL-less "pure rich" mode, or semantic families and terminal expansion
outside that plan, must not displace this sequence without new end-to-end
evidence.

### 0.2 Guest phase-evidence boundary

`tui/rich-terminal/phase-profile.f` now publishes one private packed 64-bit
diagnostic event. Its low byte is a stable phase ID and its high 56 bits are a
transition sequence. Markers bracket aggregate snapshot acquisition, snapshot
import, control and claim planning, residual planning, reserve/wrap, hybrid
preflight, candidate validation, target packing, delta comparison and
normalization, RTAPT capture, commit precheck, final RTAPT audit, and retained
wire encoding. `OTHER` covers code outside those regions. Every public producer
entry, failure exit, and ACK wait returns to `OTHER`; CELL-only publication is
not charged to retained wire encoding.

The event is neither application state nor a terminal payload. MegaPad knows
only a caller-resolved complete eight-byte span in mapped guest memory and does
not name Akashic phases. Natural alignment is deliberately not required:
MegaPad Forth `VARIABLE` cells follow variable-length dictionary headers, while
the architecture supports 64-bit access at those addresses. The physical
acceptance client resolves `_RTPROF-EVENT` only after validating the first real
retained offer, while that exact offer is withholding its ACK. It then starts
MegaPad's generic observer with the current machine generation and a
caller-selected record bound. The default is 4,096 retained transitions; the
diagnostic host ceiling is 65,536. Reset, a generation mismatch, an invalid
span, or an inactive machine refuses attachment.

The observer samples after each exact guest retirement batch. Each observed
boundary is consequently an instruction interval, not a point: the phase may
have changed anywhere between the prior and current cumulative step count. A
sequence jump truthfully records coalesced transitions without inventing their
phases. Overflow retains the first bounded records and counts later dropped
records and transitions. A read or event error freezes only profiling and
cannot pause or fail the guest.

The first offer's pre-screen status is an ordered lower boundary, not a guest
freeze. While that offer withholds its ACK, guest work may retire
during the Forth lookup and observer-start RPC. The measurement therefore
begins at the observer's own exact returned step and batch identity and records
the nonnegative attachment lag from the earlier first-offer status. A changed
event sequence across lookup and attachment is likewise expected; the
observer's batch-quiescent initial snapshot owns the measurement identity. If
attachment lands inside a named phase, its in-window residency begins exactly
at the measurement boundary and is labelled as a truncated initial visit.
Lifecycle completeness describes only this half-open measurement window, not
the truncated phase's unmeasured pre-window lifetime. A sequence may advance
between lookup and attachment, but it may not regress or change phase without
advancing; either condition refuses the diagnostic as a wrong or inconsistent
storage identity.

The measurement ends at the final qualifying offer's status sampled before
that offer was fetched and selected-sink acknowledged; later post-ACK guest work
is excluded even though the observer is stopped afterward. Performance trace
schema v2 keeps the raw observer snapshot beside derived lower/upper residency
bounds. It marks attribution incomplete for coalescing, dropped records,
straddling end intervals, an open terminal phase, an observer error, or an
unproven lifecycle. These are retired guest instructions, not virtual cycles,
RTL clocks, or an emulator CPI model.

The instrumentation, host arithmetic, and one complete sequential profiled
journey are green at Akashic `c5f2271` with MegaPad `6a9f10e`. The run used:

```text
python local_testing/akashic_tui.py accept --profile desktop-apt1 \
  --phase-profile --phase-profile-max-events 4096
```

The 933.0M-instruction baseline window had a complete marker lifecycle, no
drops or observer errors, and 246 coalesced transitions, so its attribution is
bounded rather than exact. Delta comparison accounted for 257--268M
instructions and hybrid preflight for 159.5--170.5M. Offers 1 and 2 had exact
matching complete, retained-only, and retained-text hashes despite advancing
all three scope revisions; the second offer still spent 38.5--40.5M in those
two phases. This justified the conservative Step 3 fast path, but not a broad
bypass: logical revision, transaction, offer, physical composition, and exact
ACK must still advance. The baseline raw-evidence interpretation and hashes
are recorded in
`local_testing/evidence/rich-desktop-phase-profile-20260830.md`.

The isolated committed-head rerun at Akashic `f60811e` and MegaPad `3d7d819`
passed the same twelve-offer journey. The exact unchanged offer gap fell from
69.5M to 44.0M instructions, a 25.5M or 36.7% reduction, and one complete
control/claim/residual/preflight/pack/delta visit disappeared. The cold path to
the first offer grew by about 5M instructions; the complete route through the
last offer was effectively flat at 5,025M versus 5,024.5M because later
transient publication timing varied in both directions. This is therefore a
measured unchanged-interaction optimization, not a blanket end-to-end speedup.
The rerun boundary, hashes, and limitations are recorded in
`local_testing/evidence/rich-desktop-unchanged-fast-path-20260830.md`.

### 0.3 Recorded display-backed qualification

The checked-in APT-1 Desk composition reaches the retained path through
`tui/rich-terminal/uidl-hybrid-adapter.f` and
`tui/rich-terminal/hybrid-screen-producer.f`. The adapter captures a complete,
draw-keyed directory of menu, collection, and `DATA_GRAPHICS` semantics from
every visible attached UCTX. It consults the ordinary screen's final-writer
provenance and atomically omits a document's semantic slices when a later
foreground overlay touches that document, leaving both its pixels and hit area
to residual coverage for that draw. The producer combines accepted controls and
instruments with maximal residual glyph spans from the same completed ordinary
draw. The first or structurally uncertain candidate is built hidden and
revealed atomically. A compatible later candidate is compared only with the
exact target whose transaction the terminal accepted, preserves its retained control,
instrument, and glyph identities, and emits only changed replacements in a
`RET_DELTA`. An ordinary draw that is retained-identical still receives a real
revision through one idempotent replacement fence. Glyph normalization first
preserves matching row/column anchors, then reuses unused acknowledged slots.
It may append additional visible glyphs when the active contiguous glyph
namespace ends exactly at the owner object frontier, every semantic control
matches the acknowledged graph, and neither bank carries instruments. New
glyph definitions receive consecutive frontier IDs after changed replacements;
no speculative slots are allocated. Earlier or simultaneous control growth,
control removal, and other uncertain provenance, identity, topology, or capacity
still require complete hidden replacement with fresh retained-wire identities.

The compact delayed plan tags each glyph ordinal as DEFINE or REPLACE. Before
emission it revalidates both target banks, draw/content/attempt stamps, the
complete ascending set of appended IDs, and each operation's side of the
acknowledged frontier. Capturing, sealing, refusing, or cancelling that plan
does not consume IDs. Only the exact accepted `TX_RESULT` publishes the new
frontier, derived from all control and glyph IDs in the accepted bank. Packed
bank capacity includes the aligned per-row menu-coverage bitmap when deciding
whether an older glyph-slot topology still fits.

The earlier `screen-plane.f` one-object-per-cell bootstrap is no longer
composed. A full-screen one-object-per-cell frame is specifically forbidden as
product proof.

The collection-only journey at Akashic `dd27f34` with MegaPad `29bdfd6`
historically passed the same selected X11 physical boundary with canonical
`TEXT_AREA`, `TEXT_GRID`, `TABSET`, and `TAB` output active. Its sparse
Daybook-source append and immediate acknowledged reactivation reused the active
Pad identities because both updates were compatible deltas.

The full journey at Akashic `4b6a475` with MegaPad `29bdfd6` continued through
the ordinary Desk launcher and a normally launched Sound Lab. It accepted one
nonempty instrument region containing exactly eight `READOUT`, two `METER`, and
three `STATUS` objects, while final-writer overlay occlusion prevented hidden
document semantics from competing with residual foreground pixels. The final
frame preserved Pad's exact edited `TEXT_AREA`, authored two-tab graph and
selection, and Daybook's exact navigated `TEXT_GRID` state even though complete
retained replacements had legitimately rebased their wire IDs. Its exact
revisions, command, hashes, and limitations are recorded in
`local_testing/evidence/rich-desktop-full-vertical-acceptance-20260902.md`.

Implementation is not acceptance evidence by itself. The recorded
`d24540e`/`c7045d6` pygame journey showed the exact hybrid frame, activated
Pad's real File menu through revision-bound normal input, published its open and
closed states, edited Pad, inserted a Daybook task, navigated to a different
date, and opened the exact shared Daybook source in Pad through the ordinary
capability route. Every next input followed the exact newer post-flip offer
acknowledgement. This rerun qualifies those exact committed heads for the
selected Desk/Pad/Daybook checkpoint. Custom editor, calendar, and Desk areas
remain truthfully visible through residual spans until their own generic
semantic families land.

The earlier optimization rerun at `eedcfb9`/`4f074ae` and the
`3404fe9`/`8941782` baseline both used a
280x84 X11 viewer, a 360-second timeout, 0.75-second action delay, zero hold,
and `pygame.display.flip()` acknowledgement. Their traces are explicitly
non-normative, but the guest step and decoded-wire counters show where the
optimization tranche helped:

| Measurement | Baseline | `eedcfb9` | Change |
| --- | ---: | ---: | ---: |
| First-offer guest steps | 3.770B | 4.0865B | +8.4% |
| Post-first-offer guest steps | 948.0M | 715.5M | -24.5% |
| Total guest steps | 4.718B | 4.802B | +1.8% |
| Post-first-offer decoded frames | 1,386 | 221 | -84.1% |
| Post-first-offer decoded bytes | 190,131 | 24,541 | -87.1% |
| Total decoded frames | 2,818 | 1,653 | -41.3% |
| Total decoded bytes | 934,353 | 768,763 | -17.7% |
| Complete offers | 10 | 9 | -1 |
| Acceptance elapsed time | 181.465 s | 180.895 s | -0.3% |

The exact per-offer counters, viewer timing scopes, and derived UART lower
bounds are retained once in the non-normative
[`2026-08-30 optimization-rerun evidence`](../../local_testing/evidence/rich-desktop-optimization-rerun-20260830.md).

The later checkpoint-closing run adds Daybook navigation and the shared-source
handoff, so it is not a like-for-like member of that optimization comparison.
Its exact heads, invocation, milestone hashes, final scope, and boundary are
recorded in the
[`2026-08-30 Daybook-to-Pad acceptance evidence`](../../local_testing/evidence/rich-desktop-daybook-pad-acceptance-20260830.md).

The retained-identical Pad focus/activation-source revision now advances
without republishing the complete forest: total `OBJECT_DEFINE` frames fell
from 2,042 to 1,021 and `CONTROL_DEFINE` frames from 284 to 142.
Post-first-offer work and traffic are therefore materially lower. The first
offer was observed after 316.5M more guest steps, however, so the cold
end-to-end journey is not a compute-speed win and its single-run wall time is
effectively flat. The trace does not separate cold source compilation, initial
projection, and observation lag. The first offer still has 809 draws and
exactly 1,432 decoded frames / 744,222 bytes, so the later observation must not
be attributed to steady-state wire publication without a separate
measurement. Most of the post-first saving is the Pad focus/activation-source
stage itself, which fell from 284.5M to 69.0M guest steps. From the successful
activation-source milestone onward, the remaining journey fell only from
663.5M to 646.5M steps (-2.6%). This aggregate rerun cannot assign an
independent gain to each of the eleven commits.

### 0.4 Timing and usability interpretation

`Guest steps` above are retired MP64 instructions. They are neither the
emulator's deterministic virtual cycles nor clocks of a particular RTL or
silicon implementation. Acceptance elapsed time is host monotonic time for the
scripted journey and includes deliberate action delays, emulation, projection,
composition, acknowledgement, and observation. It is consequently useful for
regression comparison under the same configuration, but is not a prediction of
device response time.

The eight post-first actions retired 69.0--123.0 million instructions,
averaging 89.4 million. At the current 100 MHz target and even a four-clock
simple-instruction floor, that range projects to at least 2.76--4.92 seconds
before longer operations or memory stalls; guest execution would dominate the
corresponding post-first UART lower bounds. As a different arithmetic scenario,
a future 2 GHz MegaPad implementation sustaining 1--2 average CPI would spend
roughly 35--123 ms on that guest work, allowing transport or panel refresh to
become dominant. That CPI is an RTL/ASIC and memory-system target owned by
MegaPad, not a property Akashic can assert and not a reason to make the
instruction-level emulator reproduce pipeline bubbles. The current portable
RTL does not claim it.

Transport and presentation are separate latency terms. The current reference
viewer consumes complete UART batches in process and does not pace 115,200-baud
line time. At 8N1, the current 744,222-byte first offer has a derived no-gap
serialization lower bound of 64.60 seconds at 115,200 baud or 7.442 seconds at
1,000,000 baud. All post-first traffic totals 24,541 bytes: 2.13 seconds or
245 ms respectively, with individual updates at 0--601 ms or 0--69 ms. These
are not measurements and omit replies, scheduling, backpressure, composition,
and display refresh.

The pygame run proves host display-API submission and exact revision-bound
input ordering. It does not measure scanout, optical completion, touch
latency, or e-paper settling. A physical e-paper qualification must acknowledge
only after controller completion and the required settle interval, and should
record effective link throughput, projection and composition p50/p95/max,
offer-to-physical-ACK time, coalesced or superseded revisions, refresh mode,
and panel settle time. Until then the path proves the right safety and
authority semantics, not a claim that the physical product already feels
instantaneous.

A saved or precompiled Forth dictionary can reduce cold source-build time, but
does not reduce the interaction counts above once the same compiled words are
loaded. Steady-state improvement comes from Akashic/software and code-generation
work, MegaPad execution throughput, transport efficiency, and display policy;
those are related but distinct optimization layers.

The intended product producer is one renderer-neutral **hybrid projection**
derived from the ordinary UIDL and draw lifecycle:

1. capture real semantic controls wherever an ordinary core UIDL type or
   canonical reusable widget supplies renderer-independent meaning, and
   capture generic instruments from the same ordinary mounted-widget path;
2. consult final-writer provenance and atomically withhold every semantic slice
   of a document touched by later foreground paint;
3. resolve which visible pixels the remaining accepted semantic roots claim,
   respecting ordinary clipping and paint order;
4. paint the same ordinary frame through the existing TUI draw boundary; and
5. emit maximal row-local, equal-style residual glyph spans only for visible
   cells not claimed by an accepted semantic root.

Menus, menu items, dialogs, text areas, text grids, selection/focus state, and
other real controls must not be flattened to glyphs merely because the
horizontal GLYPH_RUN path exists. Conversely, a custom draw surface does not
acquire invented semantics. Pad's canonical editor/output `TXTA` values and
Daybook's canonical `TGRID` now have generic renderer-neutral snapshots, as
does Pad's canonical buffer `TAB` widget. Their surrounding chrome, Pad gutter,
and Daybook agenda continue through residual spans. The selected source/profile
activates collection capability. Sound Lab's ordinary mounted
`DATA_GRAPHICS` model supplies the selected instrument family through the same
generic capture boundary. If an endpoint lacks a semantic capability or
admission refuses a graph, that graph's ordinary cells remain completely
covered by residual spans. A later ordinary foreground overlay likewise moves
the whole intersected document to residual ownership for that draw rather than
leaving stale semantic targets beneath it.

UIDL-TUI does not expose a mounted-widget semantic-provider registry, borrowed
callback/context table, parallel content revision, or semantic dispatch API.
Those mechanisms would force an application or mounted widget to maintain a
second description beside its ordinary UI lifecycle. The generic lower seam
starts with an ordinary core UIDL type or canonical reusable widget:
that implementation may automatically project zero or more stable-keyed,
pointer-free semantic objects from the same state it already draws, without
splitting the widget or inventing a terminal-only UIDL node.

Pointer input reaches the ordinary widgets by two routes, both eligible only
after the exact complete composite has been physically acknowledged:

- Raw `POINTER` input addresses CELL and residual content. The APT-1 shell
  turns presses, releases, primary-button drags (`KEY-MOUSE-DRAG`, with Shift
  carried as SGR's modifier bit), and wheel steps into ordinary mouse events.
  The applet host routes a press to the tile under it and captures that tile,
  so the drag and release that follow reach the same tile and hit-test where
  the press landed. Only a primary press moves focus; the wheel never does.
  The child's own event callback then sees the event first, as it does keys,
  and takes it only for an overlay it paints itself, such as its prompt.
  Otherwise `UTUI-DISPATCH-POINTER` keeps the established click behavior for
  primary presses and hands every other code to the widget mounted under the
  hit cell.
- A `CONTROL_EVENT` names a retained control and an intent. The hybrid
  producer's acknowledged target bank records menus, menu items, tabs, and
  visible enabled `TEXT_AREA`/`TEXT_GRID` roots with their kinds, and
  `RTHP-CONTROL-TARGET@` resolves an intent only against a control whose kind
  accepts it, returning the target's cell and content revision. A
  collection's content revision is the aggregate epoch of the frame that last
  changed its body; an unchanged body keeps its revision and is not resent.
  `ACTIVATE` becomes an ordinary primary press at the target cell, as before.
  `PLACE` and `EXTEND` must name that content revision; they become
  `KEY-MOUSE-TEXT-PLACE`/`KEY-MOUSE-TEXT-EXTEND` at the root's first cell,
  which routes them through Desk, host focus, and UIDL focus to the canonical
  widget, carrying the item key and scalar offset in `KEY-MOUSE-TEXT-KEY` and
  `KEY-MOUSE-TEXT-OFFSET`. The widget interprets its own key (a text area's
  key is its line plus one; a grid's is the item key) and clamps it to its
  current state. `SCROLL` becomes one ordinary wheel step per detent there.

The canonical text area places the caret, extends the selection (drag or
Shift), and scrolls three lines per wheel step, moving a caret the viewport
leaves to its nearest visible line. The text grid selects the available
content item under a press or named by `PLACE`, and passes wheel steps to its
owner's scroll callback, since the owner decides which rows it shows; Daybook
moves its date a week per step. Input fields place the caret under a press
and select by dragging from a press made in them, so an application prompt
in Desk takes clicks and drags. Lists, trees, the file explorer, and Desk's
taskbar and launcher take presses and wheel steps through the same ordinary
handlers they use for CELL terminals, which now report drags too (xterm mode
1002). The physical Desktop journey exercises both routes, from a taskbar
click to a drag in File Explorer's rename prompt, a mouse selection in Pad,
and a wheel step over Daybook's calendar
(`local_testing/evidence/pointer-journey-20260926.md` and
`local_testing/evidence/pointer-followups-20260926.md`).

This is the intended smart-terminal boundary, not a second application UI.
Applications still own one ordinary widget tree and one ordinary draw/event
lifecycle. A canonical reusable widget may expose a bounded semantic subtree or forest
because its real user-visible parts can have distinct identities and actions;
the terminal chooses their representation and derives its own hit geometry.
The projection is copied state, never a mirrored mutable DOM, renderer-specific
scene, or alternate Pad/Daybook implementation. Semantic input returns through
that same ordinary tree rather than mutating copied terminal state. CELL
remains the complete fallback, and final-raster damage remains authoritative
for physical displays.

A semantic claim is exclusive for the selected rich renderer. The semantic
root owns rich representation inside its final visible claim, and an
interactive control owns only the hit target authorized by its exact
acknowledged offer; the residual encoder must skip that area. Noninteractive
instruments do not acquire an invented application event path. If the terminal
lacks the semantic family, capture refuses it, or admission cannot represent
it, the area remains unclaimed and therefore receives ordinary residual glyph
coverage. The authoritative UIDL/widget state, focus, action dispatch, and
CELL fallback remain unchanged in both cases.

The former `akashic/tui/rich-terminal/uidl-projector.f`, `uidl-driver.f`, and
`screen-plane.f` prototypes are removed. Their useful lifecycle and identity
ideas were forward-refactored into the live aggregate adapter, claim planners,
and hybrid producer. They must not be revived or installed as parallel product
paths.

Candidate work is linear and has one validation authority. Construction
produces one canonical key order and one frozen candidate; admission performs
one full validation traversal and records the checked counts, extents, quotas,
and identity correlations consumed by later adapter and publisher stages.
Those stages must not rescan the same complete candidate. When bytes remain in
a caller-owned mutable bank, one final mutation-safety validation immediately
before seal/publication is required. It is the only permitted repeated full
traversal; copying into an immutable engine-owned attempt bank removes the need
for it. Uniqueness and stable-ID reuse use a linear merge over canonical keys,
not prior-item searches, repeated-minimum scans, or other quadratic work.

The detailed hybrid candidate contract is
[UIDL-PROJECTION-CANDIDATE.md](UIDL-PROJECTION-CANDIDATE.md). If a later section
of this document describes the earlier LABEL-only driver or the superseded
per-cell screen bootstrap as the product projection, this section and that
candidate contract take precedence.

### 0.5 Rich Desk producer families

The rich Desktop profile (`desktop-apt1`) also selects `RET_GRID_CELLS`,
`RET_STATUS_FIELDS`, `RET_FIELDS`, `RET_SERIES`, `RET_PANES`,
`RET_TASKBARS` and `RET_DIALOGS`. These families publish the semantic state the host's
`flowing` appearance needs, while Desk's pane geometry, application behavior
and complete CELL drawing stay unchanged. MegaPad supplies the negotiated
contract for each family. Appearance remains the host's choice: the viewer's
`reference` appearance is the default and `flowing` is opt-in.

| Family | State | Details |
| --- | --- | --- |
| Typed grid cells (`GRID_CELLS`) | Qualified and selected. An acknowledged PLACE selects a cell through Grid's ordinary selection. | [Desktop qualification](GRID-CELLS-ADMISSION.md#desktop-qualification) |
| `STATUS_FIELDS` | Qualified and selected. A DELTA replaces a changed field in place. | [Desktop qualification](STATUS-FIELDS-PRODUCER.md#desktop-qualification) |
| `FIELDS` | Qualified and selected, with ADJUST, clamping, choice wrap, ACTIVATE and prompt fallback. | [Desktop qualification](FIELD-PRODUCER.md#desktop-qualification) |
| `SERIES` and `WAVEFORM` | Qualified and selected. Complete histories match their source sample by sample, and a selection redraw keeps their identities. | [Desktop qualification](SERIES-PRODUCER.md#desktop-qualification) |
| `PANE` and `TASKBAR`/`TASK`/`LAUNCHER` | Qualified and selected, with task focus, minimize, restore and launcher activation. A changed draw with the acknowledged shell layout goes out as a retained DELTA. | [Desktop qualification](DESK-SHELL-COMPOSITION.md#desktop-qualification), [shell producer](SHELL-SCREEN-PRODUCER.md) |
| `DIALOGS` (`DIALOG`, `BUTTON` and modal regions) | Selected. A prompt or a dialog takes a modal region over its pane. A dialog goes out as a `DIALOG` with a `BUTTON` for each answer, and `ACTIVATE` on a button answers it. | [dialog lane](DIALOG-PRODUCER.md), [shell producer](SHELL-SCREEN-PRODUCER.md) |

Each family but `DIALOGS` passed a headless Desk run on 2026-09-30, with
in-process dispatch and an SDL dummy sink. `DIALOGS` was checked on
2026-10-15 through the physical viewer, with Desk and Pad and with Desk and
File Explorer, each answering its application's confirm question. Those runs predate shell DELTA publication
and in-place status replacement inside a DELTA. The physical Desktop journey
has not yet been run with these families; it is part of the final step of
the [cleanup plan](RICH-DESK-CLEANUP-PLAN.md).
`local_testing/run_headless_grid_acceptance.py` reproduces the runs. It
requires a clean shutdown, records both repository heads and tracked-diff
hashes, and writes `result.json`, the prepared image, the acknowledged
offers and the composed images.

The families follow these rules:

- Ordinary shared widgets and Desk's host state own the meaning. Applets use
  their normal widget and model APIs and never gain terminal writers or
  retained scenes.
- Capture follows the completed draw lifecycle, copies borrowed state into
  the immutable attempt, and makes exact paint claims. Everything unclaimed
  goes to the residual glyph producer.
- No text pattern, painted title or application name supplies a missing
  role. Shell ownership and actions come from Desk's canonical shell model
  at the completed draw boundary, never from the last active child UCTX.
- An unsupported or refused family leaves the complete ordinary display and
  the other supported rich families in place, and claims no cells for
  objects it will not emit.
- Captured labels, models and samples are owned copies that outlive
  asynchronous publication. Reuse needs the existing identity and content
  proofs; there is no draw-time host inference.
- Input stays bound to the acknowledged generation, frame and content
  revision. The ordinary application performs edits, selection, focus,
  restore, launch, clamping, wrapping and redraw.
- Source and storage limits are caller-derived and checked in the existing
  admission pass.
- A capability is selected only after its whole producer and return path
  pass the paired checks.

Each family's focused tests execute ordinary widget and model code and the
production Forth producer, through the paired MegaPad Make supervisor with
an absolute Akashic test path, `MEGAPAD_ROOT` pointing at the paired
checkout and a separate runtime namespace. Host decoders and the compositor
check wire bytes and geometry independently. The tests cover canonical
publication, capability absence, malformed or over-capacity refusal,
unchanged CELL output or documented typed styling, geometry and clipping,
owner and generation invalidation, and acknowledged input where it applies.
New model bounds need exact quota and accounting tests. Desk acceptance must
identify the actual producer objects and exercise the input each one
accepts.

## 1. Non-negotiable architecture

UIDL is the sole application-facing UI description. A hosted component owns its
ordinary domain state and uses the existing UIDL element tree, bindings,
subscriptions, semantic widgets, dirtying, layout, focus, and event mechanisms.
The same `UCTX` owns that UI for the complete activation lifetime.

The implementation has three layers. One generic, consumer-neutral Akashic
engine contract owns retained lifecycle for one live enhanced terminal
session. The current `RTAPT` provider implements that contract over APT-1 with
caller-bounded storage and has no knowledge of `AHOST`, `AHS`, CINST, UCTX,
Desk, or any applet. An explicit composition may use that engine outside Desk
and UIDL-TUI without acquiring a second protocol or session implementation.

An immutable caller-owned `RTE` facade is the operation boundary above a
concrete provider. The landed facade exposes neutral status, owner,
transaction, region, GLYPH_RUN definition/replacement and plan preflight,
update-state observation, and storage-disjoint operations plus one opaque
provider context. Genuine semantic control families extend this neutral
boundary as their contracts land; UIDL code must not encode a menu or another
control as a misleading GROUP or GLYPH_RUN. Only the provider bridge names both
vocabularies; generic UIDL code neither names nor loads `RTAPT`.

Above it, UIDL-TUI owns a renderer-neutral optional-projection lifecycle. The
selected aggregate adapter implements that lifecycle's private adapter table
and adapts UIDL semantics for the generic engine facade. Desk and the applet host
express only document visibility, quiesce, and final detach through ordinary
UIDL-TUI words; they neither select the adapter nor name its provider. A
Desk-owned UIDL context, when present, follows the same lifecycle as a child
UCTX; Desk UI code does not author a retained scene manually.

The following are forbidden application interfaces:

* retained-backend or APT discovery through `IEND.SERVICE-XT`;
* applet acquisition of a rich-terminal broker, scope, owner, or lease;
* applet calls that begin, define, update, commit, abort, step, replay, or retire
  a terminal scene;
* applet-visible session, epoch, owner, region, object, resource, series,
  revision, transaction, opcode, frame, or terminal-capacity identities; and
* a handwritten projection controller maintained beside an applet's UIDL.

There is therefore no rich-terminal service identifier and no rich-terminal
endpoint per Desk or per applet. The mode/output backend is an internal
composition capability, not an application-visible object. "Global" in this
contract means only that one internal backend serializes one terminal session.
It is held by the explicit composition and UIDL host, not published as
application authority.

Retained terminal state is a derived output materialization. The UIDL tree,
semantic widget state, and bound application state remain authoritative. The
backend may keep a bounded copied projection recipe, dirty state, mappings, and
wire tombstones so that transport is incremental and reset is replayable. That
cache is not a second application-owned scene and has no independent mutation
API.

"Storage" in this contract means only caller-provided volatile memory for that
derived output cache and its finite wire-owner lifecycle. It is not document or
application persistence, a recovery database, or a second application layer.
Reconstruction after terminal reset, resize, or loss re-derives output from
authoritative UIDL; it never reconstructs application state from terminal data.

### 1.1 Proof boundaries and product value

This contract is deliberately stronger than a conventional ANSI or rich
terminal driver. A conventional interface commonly proves that bytes or draw
commands were accepted by a buffer. That is enough for a synchronous display
whose terminal owns all later consequences; it is not enough for mutable
retained state, reconnect/replay, a slow asynchronous physical panel, or touch
whose meaning depends on exactly what the user could see.

The proof-like records are not interchangeable:

| Boundary | Distinct question it answers |
| --- | --- |
| Session and epoch | Does this message still belong to the current attachment? |
| Admission and credit | Can the complete operation fit without hidden unbounded storage? |
| Transaction and revision | Did one complete logical model change commit atomically? |
| Immutable offer and sink acknowledgement | Did this exact composite cross the selected sink's documented completion boundary? |
| Revision-bound input | Was this action interpreted against the exact image and hit map actually made input-eligible? |

Equivalent mechanisms appear separately in retained graphics, presentation
fences, flow-controlled protocols, and replicated-state systems, but this
end-to-end chain is not baseline terminal-interface industry practice. The
design intentionally spends more engineering effort to preserve authority
across guest, transport, renderer, physical display, and input. Deduplication
should remove repeated assertions or evidence copies; it must not collapse two
records that answer different questions.

That chain enables behavior a stripped-down terminal driver cannot safely
promise: latest-complete-view coalescing while e-paper is busy; touch bound to
the exact completed panel revision; bounded backpressure without guest
reentrancy; deterministic reconnect and replay after loss; renderer-neutral
CELL fallback plus semantic output; and evidence that distinguishes model
commit, host presentation, UART delivery, and physical panel completion.

## 2. Authority and identity

The generic engine is the sole Akashic component allowed to emit retained wire
frames. It owns discovery state, the shared rich-terminal update transaction and
revision domain, resource-upload serialization, wire-owner lifecycle, replay,
and retirement. The APT shell remains the sole owner of the PT session and
terminal input; the engine consumes that session's public ABI and never creates
another UART reader, writer, or service loop.

`RUHA` represents each attached UCTX with one bounded local record containing
the exact host-owned slot address, captured `AHS.ID`, UCTX address, visibility,
resolved region geometry, lifecycle state, and a nonzero private attachment
token. The adapter re-proves that the slot still belongs to its installed host,
retains the captured ID and UCTX, has UIDL, and remains callable before using
that record. Focus, tile position, an `id=` string, a region pointer, or a UIDL
element pointer alone grants no authority.

These document records own no wire scene or object identities. At a completed
draw they contribute copied menu, collection, and `DATA_GRAPHICS` snapshots
plus directory entries to one aggregate candidate. The screen-level hybrid
producer alone owns the configured wire owner and generation, base and derived
instrument regions, and control/instrument/glyph target banks.
Neither attachment tokens nor UCTX addresses cross the provider boundary.
Wire owner/item identities may rotate after reset, and item identities may
rebase on complete retained replacement, without changing the live UCTX or
renderer-neutral semantic identity.

Terminal reset, replay, resize, or loss of terminal cache must not mutate UIDL,
widget state, application state, documents, media, samples, or any other domain
state. Conversely, retained terminal state is never authoritative input to an
applet.

## 3. Internal status values

The host/backend boundary uses these stable ordinary status values:

| Value | Name | Meaning |
| ---: | --- | --- |
| 0 | `RTE-S-OK` | The host operation or projection was accepted. |
| 1 | `RTE-S-WOULD-BLOCK` | No downstream progress is currently possible; retry from the host loop. |
| 2 | `RTE-S-UNAVAILABLE` | No usable negotiated retained backend or required semantic family exists. |
| 3 | `RTE-S-CAPACITY` | Caller-owned capacity cannot store the candidate or a checked limit cannot establish eligibility/admit materialization. |
| 4 | `RTE-S-STALE` | The UCTX, activation binding, source revision, or terminal materialization is no longer current. |
| 5 | `RTE-S-INVALID` | An argument, semantic snapshot, storage configuration, state transition, or callback result is invalid. |
| 6 | `RTE-S-SESSION-LOST` | The enhanced session crossed a structural loss boundary. |
| 7 | `RTE-S-SOURCE` | A semantic resource or series source failed, such as a picture file the terminal could not decode. |

These statuses do not throw through an applet callback and are not returned to
application rich-terminal code, because no such code exists. Local attachment
and aggregate-capture status leaves application state intact. Only `INVALID`
and `SESSION_LOST` are sticky backend-global failures. Final `CAPACITY` and
`UNAVAILABLE` candidate refusals refuse only the completed draw they were
built for: CELL shows that draw, and the next completed draw is tried again.
`SOURCE` remains a distinct semantic failure and is never relabeled as
transport pressure. A post-`OPEN` structural loss never makes raw ANSI output
safe.

In the APT-1 composition, that first fatal result is also a neutral
publisher fault latch. It survives ordinary scheduler calls so a later call
cannot silently turn a failed output lifecycle back into apparent success.
This persistence is only an in-memory status latch: it owns no UIDL or
application data, and it is cleared only by whole-publisher reconstruction or
final retirement. Synchronized teardown may still poll and settle work that
was already admitted; the latch grants no authority to start new publication
during teardown.

`RTE-S-WOULD-BLOCK` is transport progress, not local projection-capacity
failure. Already accepted desired state remains accepted while egress is
blocked. Optional instrument planning or exact admission may discard the whole
instrument family, restore its tentative claims to residual output, and retry
through the existing bounded family fallback. Once that normalization is
exhausted, a final `RTE-S-CAPACITY` or `RTE-S-UNAVAILABLE` refusal means the
completed draw cannot be shown rich; repeating it cannot change that, and it
is neither transport backpressure nor a publisher failure. The producer
records that draw and does not build it again; a newer completed draw is
tried. Before owner admission, a refused draw leaves UCTX and CELL state
unchanged and the producer waiting. The same holds when the terminal refuses
the owner itself: the producer records the draw that asked, keeps CELL, and
asks again only for a newer completed draw, never on every service turn. An
open that could not even be queued is simply sent again. Once an owner is open, the rich frame is
replaced by an empty one: the CELL offer waits while a hidden replacement with
no operation is sealed and published, and that replacement's zero-operation
reveal is carried with the CELL frame, so the newer CELL frame and the empty
retained scene appear at one boundary and no newer CELL frame ever shows under
the older rich one. The acknowledged reveal retires the rich frame's input
targets and comparison baseline. The owner stays open with nothing retained,
CELL shows each draw, and the first later draw that can be shown rich returns
through a full hidden replacement and reveal. A snapshot with no visible
document to publish is such a draw. Validation and preflight refusal are
fail-before-owner-mutation; refusal after capture begins cancels the partial
retained transaction and preserves or retires the exact aggregate owner
according to its recorded lifecycle phase.

## 4. Generic engine construction and caller-owned storage

The live consumer-neutral facade in
`akashic/tui/rich-terminal/engine.f` exposes one immutable provider context
and the operations required by the hybrid producer:

```forth
RTE-FACADE-BYTES
RTE-VALID?
RTE-STORAGE-DISJOINT?
RTE-STATUS@
RTE-UPDATE-STATE@

RTE-LIMITS-BYTES
RTE-LIMITS-VALID?
RTE-LIMITS@

RTE-HYBRID-PLAN-BYTES
RTE-HYBRID-ADMISSION-BYTES
RTE-INSTRUMENT-BYTES
RTE-INSTRUMENT-PLAN-BYTES
RTE-INSTRUMENT-REGION-BYTES
RTE-INSTRUMENT-PLAN-ITEM-BYTES
RTE-INSTRUMENT-VALID?
RTE-INSTRUMENT-PLAN-VALID?
RTE-HYBRID-PREFLIGHT
RTE-CONTROL-PREFLIGHT
RTE-GLYPH-RUN-PREFLIGHT

RTE-OWNER-OPEN
RTE-OWNER-STATE@
RTE-OWNER-RESIZE
RTE-OWNER-QUOTAS@
RTE-ADMISSION-NEEDS@
RTE-STORAGE-GROW
RTE-RETAINED-BEGIN
RTE-REGION-DEFINE
RTE-INSTRUMENT-DEFINE
RTE-CONTROL-DEFINE
RTE-CONTROL-REPLACE
RTE-CONTROL-DROP
RTE-REGION-DROP
RTE-GLYPH-RUN-DEFINE
RTE-GLYPH-RUN-REPLACE
RTE-RETAINED-SEAL
RTE-RETAINED-CANCEL
RTE-OWNER-DROP

RTE-STATIC-DEFINE
RTE-STATIC-REPLACE
RTE-RESOURCE-UPLOAD
RTE-RESOURCE-WANTS@
RTE-RESOURCE-FEED
RTE-RESOURCE-DROP
RTE-RESOURCE-CANCEL
RTE-PIXELS-ASK
RTE-PIXELS@
RTE-JOB@
RTE-JOB-CLEAR
```

The facade owns no storage, transport, host, UCTX, Desk, or application
authority. The provider behind it may own working storage that grows:
`RTE-STORAGE-GROW` asks it to grow that storage to what its last admission
needed, from a memory source its caller attached (`RTAPT-MEMORY!` for the
APT-1 engine), and answers OK, CAPACITY with the bytes asked for and held,
BUSY while a capture is open, or UNSUPPORTED when nothing needs to grow. The APT-1 bridge is the only module that names both `RTE` and
`RTAPT`; generic UIDL capture and the hybrid producer do not depend on
provider opcodes or layouts. Public byte-count words, validators, and
storage-disjoint queries are the ABI authority. Documentation must not freeze
private descriptor offsets or copy an obsolete facade size. A provider's
storage-disjoint callback decides by overlap alone: when it accepts a range,
it accepts every part of that range. Family admission and emission rely on
this to prove a batch's spans with one query over their enclosure.

Pictures cross the facade as one provider job at a time: an upload of an
immutable resource, as raw RGBA8 pixels or as a file in a format the
terminal decodes (`RTE-LIMITS-PICTURE?`), a drop, or a question of how many
pixels a cell rectangle covers. The owner holds each picture's decoded size,
width times height times four, whatever format it was sent in. A producer queues one, keeps
stepping the provider until `RTE-JOB@` reports it DONE or FAILED, reads the
outcome and clears it. An upload names its length but holds none of its
bytes: once the terminal has begun it, the job WANTS each chunk in turn,
`RTE-RESOURCE-WANTS@` says where the chunk starts and the most it may carry,
and the producer reads that much and hands it over with `RTE-RESOURCE-FEED`.
The producer may reuse its block once the job asks again or ends, so it never
holds a whole picture. When the terminal refuses an upload's bytes as no
picture of the size it named, the outcome is `SOURCE`. Updates run between
the job's frames: one may begin while the job is QUEUED or WANTS, and the
job's next frame waits for it to end, so an upload never holds up the
screen. The two take turns. The step that takes an
update's answer sends the job's next frame at once, before another update can
begin, so a screen that changes every pass still lets the upload through. The
step that takes one of the job's own answers sends nothing, and the shell
paints before it steps again, so a frame waits behind at most one of the
job's frames. While one of them awaits its answer no update may begin, and a
producer prepares no frame then. An `IMAGE` static then shows a committed
resource in a cell rectangle, fitted and painted over the renderer's own
backdrop ([STATUS-FIELD-ADMISSION.md](STATUS-FIELD-ADMISSION.md)). The screen
producer runs these jobs for the pictures ordinary `<media>` elements show
([PICTURES-PRODUCER.md](PICTURES-PRODUCER.md)).

The current neutral object vocabulary is `CONTROL`, `INSTRUMENT`, `STATIC`
and `GLYPH_RUN`. A `STATIC` is a status field or, as an `IMAGE` static, a
picture.
`CONTROL` represents real menu bars, menus, items, separators, `TEXT_AREA`,
`TEXT_GRID`, `TABSET`, `TAB`, `ITEM_VIEW`, and `DOCUMENT` with
renderer-independent state and hierarchy. Text roots, item views, documents,
and tab root/descendant graphs share one collection-family boundary without
changing menu validation. An `ITEM_VIEW` carries one ITM1 item collection and
also needs the neutral `CONTROL-ITEMS` family (APT-1 `RET_CONTROL_ITEMS`). Its
control record adds a field total, so the record's scalars and the ITM1
header's column count fix the exact content length, as the item, UTF-8, and
run totals fix STX1's. A `DOCUMENT` carries one DOC1 document, the blocks a
document view shows, and needs the neutral `CONTROL-DOCUMENTS` family (APT-1
`RET_CONTROL_DOCUMENTS`). A `DIALOG` carries one DLG1 title, message and
severity, and a `BUTTON` one BTN1 set of roles; both need the neutral
`DIALOGS` family (APT-1 `RET_DIALOGS`), which modal regions need too
([DIALOG-ADMISSION.md](DIALOG-ADMISSION.md)).
`INSTRUMENT` represents renderer-neutral `READOUT`, `METER`, and `STATUS`
objects frozen from ordinary canonical `DATA_GRAPHICS` models.
`GLYPH_RUN` represents unclaimed ordinary draw output. One hybrid plan binds
their exact surface, source generation, control and instrument plans, text
references, copied text/unit banks, and candidate attempt. The glyph text bank
holds four bytes a cell, the most a cell of one scalar needs, and a
configuration without instruments reserves owner UTF-8 on the same assumption.
Characters of several scalars can outgrow it: that frame is refused for
`CAPACITY`. A cell the retained plane cannot show, a blinking one or one wider
than a glyph run, refuses the frame as `UNAVAILABLE`. Neither is an invalid
contract.
`RTE-HYBRID-PREFLIGHT` validates that complete immutable combination and
returns a checked admission summary; it does not reserve an owner, mutate
provider state, or emit wire.

After successful preflight, the producer opens one aggregate screen owner and
captures a hidden replacement or active delta through the same facade. Initial,
reset, resize, topology-changing, and otherwise uncertain candidates use
replacement and reveal. A compatible candidate begins the retained transaction
in delta mode through `RTE-RETAINED-BEGIN`, replaces the controls,
instruments and glyph runs that changed, defines the controls that came, and
drops those that went (`RTE-CONTROL-DROP`). Seal or commit failure
advances neither CELL nor retained authority. Exact owner drop or confirmed
session destruction is required before owner storage can be reused.

`RTE-LIMITS@` copies one coherent current-epoch neutral capability snapshot.
The selected Desktop policy currently advertises exactly
`RET_CORE | RET_RGBA_IMAGE | RET_INSTRUMENT | RET_SERIES | RET_CONTROLS |
RET_CONTROL_COLLECTIONS | RET_CONTROL_ITEMS | RET_STATUS_FIELDS |
RET_FIELDS | RET_GRID_CELLS | RET_CONTROL_DOCUMENTS`, with `RET_PANES |
RET_TASKBARS` from the shell's quotas (section 0.5); vector and cadence
families remain unadvertised. Complete `AREA | GRID | TABSET | TAB` control
support, complete `ITEM_VIEW` support for every ITM1 role and item event,
complete `DOCUMENT` support for DOC1 and its SCROLL and FOLLOW events, and
complete `READOUT | METER | STATUS` instrument support must be present. Their composition
with the ordinary Desktop passed the selected local physical boundary at
`4b6a475`/`29bdfd6`; implementation alone remains insufficient evidence for a
new family or consumer.
Limits and caller-supplied spans, rather than a compiled objects-per-applet or
strings-per-control constant, bound owners, objects, operations, text, payload,
and update bytes.

The aggregate owner's frame-independent region, object, and UTF-8 quotas are
the intersection of those caller-derived producer maxima and the negotiated
limits. Exact hybrid preflight independently proves each concrete candidate
against both bounds, so this intersection cannot truncate an admitted frame
and does not need a second static admission policy. Instrument-capable
configurations reserve the negotiated UTF-8 ceiling because formatted readout
length has no finite source-native bound. This reservation calculation is
scoped to the selected one-live-aggregate-owner Desktop composition; it is not
a general multi-owner quota allocator.

The opt-in composition in `tui/desk-apt1.f` derives all volatile provider,
aggregate-adapter, and hybrid-producer storage from its selected maximum
surface, installed-document capacity, UIDL element capacity, and UIDL string
capacity. It owns one screen owner, one base retained region, and
caller-derived instrument regions. Construction preflights every checked
multiplication/addition, alignment, nonwrapping span, and pairwise storage
overlap before publishing live state. Attach, capture, publication, replay, and
teardown then allocate no hidden heap or XMEM storage.

Caller-owned candidate bytes are copied or held behind an exact immutable
attempt correlation. Public entry points perform constant-time descriptor,
phase, generation, and alias checks. A final full validation is permitted only
where a caller-owned mutable bank remains publication authority; an
engine-owned immutable copy instead uses its generation and seal. Refusal
leaves the selected candidate and all admitted storage valid for the precise
retry or fallback path described by the producer.

The engine's fixed geometry is proved once and kept. That proof covers its
record, its session record, and its four banks: each span's shape, and their
overlaps with each other and with every span the session borrowed. It is kept
with an exact copy of every field the proof read and the session's
`PT-LAYOUT-SERIAL@`. Later checks accept it again only while all of those are
unchanged, so an engine or session initialized again is proved again from
scratch. Only the engine's own storage check keeps a proof; the stack-only
authority query accepts a kept proof but never keeps one. The bounded tails
of the mutable banks are still checked every time.

A retained DELTA comparison keeps the facts it proved about the bank it
built: every glyph slot canonical, the visible count, the lowest object ID,
and the identity-sorted control index. Only that exact bank's publication
hands them to the active role; any other publication leaves none, and
abandoning the pending bank drops them. A bank built for Desk's shell that
goes out as a START keeps the same facts, so the frame after it may follow
them: it holds no glyph slots, and its controls' index is sorted by identity
as the comparison sorts a pending bank's. In safe mode a START keeps none.
The next comparison uses them only for
that exact bank, and still proves its object IDs one exact slot permutation
and its control IDs below the new namespace. This rests on two facts the
producer maintains: normalization after the audit writes only object IDs and
canonical tombstones, and no producer word writes a bank while it is active.

Controls may come and go between the two banks, for a candidate built for
Desk's shell as for any other. The comparison then sorts and joins them by
identity: a pending control that no control on screen matches is defined
under the fresh identity its candidate gave it, past the producer's object
frontier, and a control on screen that no pending control matches is
dropped. The sealed plan lists the definitions with the controls that
changed, by their places in the pending bank, and the drops by their places
on screen (`_RTHP-DELTA-PLAN-DROPS@`). The producer's own DELTA and Desk's
shell send the drops first, so the room they held is free for the
definitions. The APT-1 engine captures each drop as it captures a
replacement: the dropped control's items and UTF-8 bytes leave the owner's
resulting targets, and its identity leaves the shared object count. A drop
names a control on screen that no earlier operation of the transaction
replaced, dropped, or took as a parent, and no later definition or
replacement takes it as one. Its ledger entry goes when the terminal accepts
the transaction, and a cancel keeps it. The terminal, which holds every
control's parent, refuses a drop that would leave a control on screen
without its parent.

The engine also lets a DELTA define a region with the controls in it, above
the regions on screen, and drop a region on screen after the controls in it
(`RTE-REGION-DROP`). It counts regions without a ledger of them: a drop
names a region the terminal acknowledged, once, the room it held is free
for a region defined after it, and its identity stays used. The commit's
audit refuses a drop of a region the transaction writes into, and a write
into a region it dropped; the terminal refuses a drop of a region that
still holds a control or object. Fields and dialogs come and go so too: a
prompt or a dialog an application opens is defined, and Desk's shell
defines the modal region it lies in first; one that closes is dropped, and
its region after it. A change in the number of menu controls still needs
the frame replaced whole.

A comparison of a candidate built for Desk's shell whose bank on screen kept
those facts, and whose controls each carry, with their own correlation in
their place, the identity of the control in the same place on screen, pairs
each control with that control. Sorting and joining the two banks would give
the same pairing, since the kept index proved the identities on screen
unique, and the pending bank keeps that index as its own. The producer also
keeps the root facts of each bank's snapshot (`RUHA-ROOT-FACTS@`), and pairs
the roots of two snapshots by identity, so a root may come or go. A root both
hold moved when its facts did, or when the two candidates differ in carrying
its family's optional part. A comparison that pairs its controls by place
checks against its partner only a control whose root is new or moved: the
controls of the others are those on screen. Safe mode always takes the full
comparison. With the shadow check on, both run on copies of one packed bank
and must give the same bank, plan and kept facts.

When such a comparison would follow the facts and, of the roots both
snapshots hold, only menus, collections, fields, dialogs and status fields
moved, the pending bank is instead a copy of the bank on screen with the
moved roots' items written in, and is neither packed afresh nor compared.
When the facts name the same roots in the same order, the controls are as
many and no document's menus moved, the copy takes the bank on screen's
input targets, a text root's target with its control's content revision and
any other but a field's with the candidate's content epoch, as packing and
the comparison would give them. The candidate's sections are copied as the
pack copies them, and each control and correlation takes the identity,
region and parent of the one in its place on screen. A moved root's controls
must be text roots, tab sets, tabs, fields, dialogs or buttons whose
correlations, identities and places, and states shown and enabled, are those
on screen, each checked against its partner as the comparison checks a pair;
a moved field's input target, a moved tab set's tabs' targets, or a moved
dialog's and its buttons', are built again as packing builds them, in the
places their targets on screen hold, and an unmoved text root keeps the
content revision on screen. The pending bank keeps the bank on screen's
sorted index, and the plan lists the controls that changed.

Otherwise the copy joins the controls by identity, as the comparison does,
and the facts decide each pairing: a control of a root that came is defined
under the fresh identity its candidate gave it, a control of a root that
went is dropped, a control of a root both hold that did not move keeps its
partner's identity, and a moved root's controls are menus' controls, text
roots, tab sets, tabs, fields, dialogs or buttons checked against their
partners, a field's, tab's, dialog's or button's target built again under
its partner's identity. A moved menu control, tab, dialog or button may
change the state it shows, as a menu opening does, so the menus' targets,
which then change in number, are all built again by packing's own walk of
the menus, each paired control's under its partner's identity. The input
targets follow the pending controls in the order packing gives them, a
paired control taking its partner's target on screen and a new one the
target packing's own words build for it, so the frame is not packed for its
targets; since the packed sections follow the targets, the copy packs the
sections once for the join and again past the targets it counted. The
pending bank keeps its own sorted index. Any other frame is packed and
compared. With the shadow check on, the copy is built and kept, then the
frame is packed and compared in full, and where the copy made a DELTA the
two must give the same bank, plan and kept facts.

Such a frame's candidate is itself taken from the bank on screen when only
menus, text roots, tab sets, fields, dialogs, status fields and data
graphics moved, every document lies where it lay, and that bank was built
for the same owner, surface and features, holds no runs or pictures, and
left out no graph the terminal could not take, which the bank records but
does not keep. Each bank keeps every claim whole, where each lane's text and
claims began, and the features it was built under, so the candidate can be
unpacked from it: its controls, correlations and their text, its instrument
regions, instruments with their correlations and units, and series with
their correlations and samples, its status fields with theirs, and its
claims. Each item is numbered as a full lowering numbers it, the controls
from the candidate's first object by place, the instruments from the first
identity past the controls Desk's shell adds, the instrument regions from
the one past the candidate's region and the series from its first series,
and stamped with its snapshot's generation and content epoch. A bank whose
DELTA defined or dropped controls keeps the identities on screen until the
next START, so the unpack finds in the bank the place of each identity a
parent or correlation names. When no data-graphics root moved, the
instruments and series are those the snapshot would lower; when one did,
they are lowered again by the instrument lane's own builder, their claims,
which must be those the bank holds, checked against the base claims as after
a full lowering, and the frame goes out as a START. Each moved root is then
lowered alone into its place by its lane's own words, a text root's content,
a field's label and FDC1 content, a tab set's tabs with their labels and
shortcuts, or a dialog's title, DLG1 content and buttons, packed where the
old lay with the text after it moved, and it must keep its kind, visibility,
rectangle, depth and identity, a tab set its count of tabs and a dialog its
count of buttons shown, so its claim and the check of every later root
against the claims before it stay as they were on screen. A document's moved
menus are planned again in their place from the snapshot's records, which
must be as many with as much text as on screen, and their claims built again
by the words the full lowering uses. Claims that changed, as a menu opening
or closing changes them, replace the old ones, the later claims moving with
them, only when no claim of the fields, dialogs and status fields, whose
lanes check each rectangle against the claims before it, meets the old or
the new, and none of those lanes was refused, so each of their checks gives
what it gave. Any other frame is lowered in full. With the shadow check on,
the frame is lowered in full as well, and the two candidates, their fields,
spans and plans, must be the same byte for byte.

The former LABEL plan, per-binding materializer, and per-cell producer layouts
were development prototypes and are not part of this contract. Their copied
offset inventories have been removed rather than retained as a second,
contradictory ABI. Git history remains the design-history source.

## 5. UIDL semantic projection contract

This section describes the semantic half of the hybrid candidate, not a
semantic-only scene. Semantic capture and ordinary drawing happen within the
same UCTX revision and normal paint lifecycle. The planner first selects
supported semantic items, then derives their final visible claims, and only
after ordinary painting derives residual glyph spans from unclaimed cells.
Neither half may independently enumerate the application UI.

### 5.1 One semantic tree, multiple output paths

UIDL element semantics are backend-neutral. The existing UIDL-TUI renderer
continues to paint the CELL/ANSI representation. The rich integration observes
reviewed core UIDL elements during the resolved-tree walk and exact canonical
widgets during their ordinary `WDG` draw. It does not replace the CELL render
XT, introduce a second document, or require a second draw.

Every retained-capable semantic element or widget has:

1. a complete CELL rendering usable on baseline ANSI and CELL-1 terminals;
2. one caller-bounded backend-neutral semantic observation derived from the
   same state used by ordinary draw;
3. generic snapshot, validation, and lowering below the containing application;
   and
4. the ordinary UIDL binding, subscription, dirty, layout, focus, and event
   behavior appropriate to that element.

Existing semantic elements such as containers, labels, `media`, `canvas`,
`range`, `indicator`, and `status` may gain retained projectors where their
meaning is sufficiently defined. New readout, meter, plot, waveform, image, or
other rich types are added as semantic UIDL elements/widgets, with real CELL
fallbacks. They are not raw aliases for APT opcodes or wire object families.

Semantic observation is not limited to text-like elements or to elements whose
ordinary renderer happens to draw text. Existing high-level chrome such as
menubars, menus, items, dialogs, text areas, and text grids is projected as
controls only when the corresponding neutral snapshot and terminal capability
are real. Mounted `TXTA` and `TGRID` instances are discovered through one
generic canonical-widget relation maintained by ordinary draw. A renderer must
never infer a control merely by recognizing glyphs in the final screen.

There is no generic `<rich-terminal>` or `<apt>` escape hatch, raw scene
element, owner attribute, terminal ID attribute, or transaction element. A
generic canvas does not become an arbitrary retained command stream. A richer
projector is valid only when a semantic element defines enough backend-neutral
meaning for both CELL and retained renderers.

Supported and admitted semantic items own their final visible claim in the
rich plane. Ordinary fallback paint is still produced for CELL, but the hybrid
residual encoder excludes claimed cells so the rich compositor does not render
or hit-test two representations of one control. Unsupported or refused
semantic items make no claim; their normal drawing therefore remains visible
through the residual path.

### 5.2 Semantic identity, retained-wire identity, and geometry

Within one attached UCTX, the backend derives stable projection identity from
the element's pool index and an explicit semantic subkey when one element owns
several retained items. `id=` remains the human-facing UIDL identity and must
be unique when supplied, but it is not hashed into wire authority.

Renderer-neutral semantic identity and retained-wire identity are distinct. An
unchanged semantic element retains its private wire identities only while a
compatible candidate advances the exact acknowledged target through
`RET_DELTA`. `RET_REPLACE_START` begins with an empty retained graph, so a
recreated control, instrument, or glyph receives a fresh monotone wire ID even
within the same owner generation. Cross-replacement application continuity is
therefore established from the held attachment/source lineage and exact
renderer-neutral bounds and state, never from numeric wire-ID equality. UIDL
document teardown ends semantic identity. A new UCTX never inherits it even if
the new document reuses every `id=` string.

Bounds come from resolved UIDL layout and are copied into the candidate
relative to its root. The selected candidate metadata carries the positive
root height and width used to normalize and validate those bounds. When a
materializer submits that neutral geometry, the RTAPT provider converts it
directly to the retained profile's signed-origin, positive-extent
`CELL_RECT32` form and carries the resolved physical clip separately; it does
not normalize, clamp, or crop the retained geometry. Region movement
changes the private owner region. A compatible `RET_DELTA` may update derived
object geometry while preserving semantic-element and current-target wire
identities; any layout change that requires complete replacement rebases the
wire IDs. Applications do not maintain parallel coordinates.

### 5.3 Static and dynamic state

The projector classifies semantic snapshots into:

* static definition state: kind, relationships, formatting, style, labels,
  units, axes, immutable vector geometry, and renderer-independent semantic
  bounds;
* layout state: resolved bounds, clipping, stacking, and visibility inherited
  from UIDL layout; and
* dynamic state: current scalar values, status, media revision, series source
  revision/history, and ordinary element visibility.

These revisions are tracked separately. A scalar, status, or sample-only UIDL
update cannot mark an unchanged static definition dirty. Relayout cannot mint
new renderer-neutral semantic identities; if it requires complete retained
replacement, the new graph nevertheless receives fresh wire IDs. Reset
invalidates terminal materialization, not the classification or UCTX identity.

UIDL dirtying is the only ordinary projection trigger. Applets update bound
state or semantic widget state and use the existing `UIDL-DIRTY!` path. They do
not separately notify the retained backend. The projector must still compare
semantic revisions so a conservatively dirtied ancestor cannot cause unchanged
definitions to be retransmitted.

### 5.4 Semantic resources and series

Image/media and series data belong to their semantic UIDL widget models. Their
snapshot APIs are backend-neutral and usable by CELL renderers, retained
projectors, tests, or future output backends. Application code may populate
those ordinary models; it never implements an APT callback or passes a terminal
descriptor.

A resource snapshot contains semantic format, dimensions, exact byte length,
monotonically increasing source revision, and a bounded pull source. A
picture is raw row-major sRGB straight-alpha RGBA8 with no row padding, whose
byte length is checked `width * height * 4`, or a QOI, PNG or JPEG file the
terminal decodes, sent as it is. The backend calls the source only into its
owned staging span, copies or consumes output before return, and retains no
returned byte pointer.

A series snapshot declares semantic sample format, timestamp mode, capacity,
current count, time-axis metadata, monotonically increasing source revision,
and a bounded pull source. The source writes complete records into backend-owned
staging, makes positive progress until the declared count is exhausted, returns
stale without output for an obsolete revision, performs no allocation or
blocking work, and never calls back into UIDL or the backend.

The semantic widget must keep the exact current revision reproducible while its
UCTX is live and that revision remains current. A newer widget revision
supersedes incomplete old work at a transaction-safe boundary. The backend may
pull a source in bounded chunks, but terminal publication of one semantic
history remains atomic under the admitted transaction bounds.

Resource replacement uses a fresh increasing private wire resource ID, uploads
and commits the candidate, atomically replaces surviving references, then
drops the old unreferenced resource. The previous terminal resource remains
authoritative through any failed read, upload, decode, or replacement.
Admitted capacity includes the required old/new overlap.

The backend quiesces every retained source context synchronously before the
host calls arbitrary application shutdown or frees application state. No source
callback is permitted after quiesce succeeds.

## 6. UIDL-TUI projection lifecycle and aggregate adapter

UIDL-TUI's public host-facing lifecycle remains renderer-neutral:

```forth
UTUI-VISIBLE!  ( visible -- )
UTUI-QUIESCE   ( -- status )
UTUI-DETACH    ( -- )
```

Outer composition alone installs and enters the private optional-projection
seam:

```forth
_UTUI-PROJECTION-ADAPTER!
    ( context attach project relayout quiesce detach -- flag )
_UTUI-PROJECTION-ATTACH
    ( document-binding visible -- status )
```

Desk, app-shell, applet-host, and applets neither choose a provider nor receive
terminal authority. Installation is immutable. Attach borrows the exact live
document binding for the synchronous call and stores only a private opaque
token in the active UCTX.

The selected implementation of that seam is
`tui/rich-terminal/uidl-hybrid-adapter.f` (`RUHA`). It keeps a local record
for each attached document in storage its caller lends it, and double-buffered
banks of the aggregate's directory and of each family's descriptors and
native values in one block it takes from its caller's memory source and
grows as captures need. It does not open a terminal owner,
inspect CELL values, call the `RTE` facade, or publish retained objects. Those
responsibilities belong to the one screen-level hybrid producer.

### 6.1 Attach and local authority

Composition installs `RUHA` and binds its neutral
`RUHA-AHOST-UIDL-READY` callback through the existing applet-host hook. Attach
validates the exact host, slot identity, UCTX, region, and visibility tuple,
allocates one preconfigured local record, and returns a nonzero generation
token. Reuse, foreign-host tuples, stale slots, mismatched UCTXs, and exhausted
caller capacity fail without changing aggregate or wire state.

The token names only local attachment state. It is not a wire owner, object,
region, or capability. Every visible nonempty or foreground-occluded document
in the current Desk is accounted for in one aggregate screen candidate. The
selected composition owns one wire owner, one base retained region, and
caller-derived instrument regions.

### 6.2 Project and completed-draw aggregation

Project and relayout mark only the corresponding document record dirty. At one
completed ordinary draw boundary, `RUHA-SNAPSHOT-FOR@` assembles every visible
attached document with a nonempty menu, collection, or `DATA_GRAPHICS` forest
into the inactive aggregate bank. Dirty documents are recaptured through the
normal UIDL/canonical-widget snapshot paths, but for their menus: a dirty
document's menus keep the slice of the snapshot before while no element the
menus read, nor an ancestor, nor a child of one of its menus, has changed
since the count of element changes kept with that slice, and every menubar
the document holds has a record (`URF-MENUS-SINCE?`). Safe mode, the shadow
check's full capture and the full refresh capture the menus always.
A dirty document's families are captured under one check of its relations
(`UTUI-HOLD`), since nothing but the captures runs between their passes;
with every-frame checks on, and in those full captures, each family's passes
check the relations themselves.
Known-empty documents add nothing. An unchanged document slice may be reused
only after complete UMSN,
UCSN, and UDGSN validation of its prior directory and six payload spans. A
slice that no longer fits behind the documents captured earlier in the same
draw is not reused; that document is captured afresh and falls back within the
space that is left.
Capture switches through each exact UCTX without retaining a borrowed
application pointer.

The ordinary screen's final-writer plane is checked before semantic capture. A
document touched by later foreground paint contributes a directory-only
identity with all semantic slices zero and remains dirty, so residual output
owns its pixels and hit area for that draw and exposure forces a fresh capture.
A document's own overlay, the prompt it opens or the dialog it shows, is the
exception: when it is all the foreground paint over the document and the
terminal negotiated the feature that shows it, fields for a prompt or
dialogs for a dialog, the document keeps every root, those it meets too,
and the producer puts the overlay in the layer above them
([OVERLAY-LAYERS.md](OVERLAY-LAYERS.md)). An overlay pane, such as Desk's
launcher or one of its screens, is the other: with dialogs negotiated and
Desk's shell to give it a region of its own, a tile beneath it keeps every
root, and the overlay pane's document lies in the layer above. A draw whose
candidate lost the overlay above roots kept beneath it goes out as CELL.
Other foreground paint keeps the document-level rule.

An aggregate content epoch is collision-free provenance, not a hash. A new
snapshot inherits the prior epoch only when every visible nonempty document
uses its exact validated prior slice, no live capture occurs, and the complete
directory plus all six payload totals remain identical. Otherwise the
snapshot's new generation becomes a new content epoch. Revision equality alone
never certifies unchanged content.

Directory entries preserve attachment token, slot identity, surface geometry,
exact menu-record/text, collection-descriptor/native, and
data-graphics-descriptor/native slices, plus exact and topology-only menu
lineage. Publication fills complete snapshot metadata and changes the active
bank selector last. Capture failure leaves the previous bank available only
for private reuse; it cannot be borrowed as the requested newer draw. The
hybrid producer synchronously copies the exact draw-keyed snapshot into its own
attempt before asynchronous owner work begins.

Between draws, `RUHA-REFRESH-CHECK` checks the snapshot for the occasional
full refresh (§9.2). When the screen has not drawn since the snapshot was
taken, it captures every visible document live into the inactive bank, under
the snapshot's own generation, as the shadow check's full capture does, and
compares the capture with the snapshot document by document and family by
family. It publishes nothing: the active bank, the generation, the last draw
and its status stay as they were, and the records' flags, which a capture
stages, are put back. A difference is a change nothing reported, and
`RUHA-RC-*` name the first: its family, its document's owner and slot, and,
where the family says which element a record came from, the element's index,
id and revision.

The producer then plans menu controls, generically lowers `TEXT_AREA`,
`TEXT_GRID`, `TABSET`, and `TAB` to their exact neutral control kinds, lowers
`ITEM_VIEW` to the `ITEM_VIEW` control kind with its ITM1 body when the
terminal negotiated `CONTROL-ITEMS` and `DOCUMENT` to the `DOCUMENT` control
kind with its DOC1 body when it negotiated `CONTROL-DOCUMENTS` (otherwise
each stays residual), lowers
selected `DATA_GRAPHICS` values to `READOUT`, `METER`, and `STATUS`, plans
exclusive root claims, and builds one row-major residual glyph plane from the
same completed CELL draw. Controls, instruments, and residual spans are
admitted and published as one candidate, never as independently advancing
producers. Capability absence or family refusal leaves those cells on the
complete residual path.

### 6.3 Relayout, visibility, and refusal

`UTUI-VISIBLE!` and relayout update the local document record and invalidate
any aggregate snapshot that no longer describes the current geometry. Hidden
documents contribute neither controls nor claims; their application and CELL
state remain authoritative. Restore recaptures the latest ordinary document at
a later completed draw.

A family that refuses one document's content, whether for its own capacity,
nothing it can publish, or content it cannot validate, does not refuse the
aggregate. That document contributes the same directory-only identity with
zero semantic slices as a covered document, stays dirty so the next draw
captures it again, and its ordinary cells take the residual path. Within a
family, a root that its own widget cannot publish is left out alone. Neither
grants a partial rectangle or blank reservation. A reused slice that no longer
fits is captured afresh, so it falls back the same way. A refusal of the
adapter's own banks, a family result that breaks its contract, or `STALE`
still leaves that draw without an aggregate candidate, and complete CELL
fallback remains available. A bank refusal, like a snapshot with no visible
document to publish, is a draw the producer shows as CELL (section 3). Provider
admission or transport refusal occurs later at the screen producer and cannot
mutate an individual UCTX or invent a per-document wire owner.

### 6.4 Pre-shutdown quiesce

Quiesce is host-owned and runs before arbitrary `APP.SHUTDOWN`. It invalidates
the aggregate snapshot, changes the exact local attachment from attached to
quiesced, and makes later project/relayout calls stale. `RUHA` owns no resource
or series callbacks, so this boundary retains no application callback or source
pointer. Repeated quiesce for the exact token is idempotent.

A quiesce refusal prevents application shutdown and preserves the complete host
tuple for retry or quarantine. It never frees UCTX, CINST, region, UIDL, widget,
or slot state speculatively.

### 6.5 Detach and aggregate retirement

Final `UTUI-DETACH` runs after successful quiesce and application shutdown but
before UCTX, CINST, region, or host-slot free. The adapter invalidates the
aggregate and clears the exact local attachment record. Only then may UIDL-TUI
clear the document and the host free its state.

Individual document detach creates no wire tombstone because individual
documents do not own wire scenes. The one aggregate screen owner is rebuilt
from the remaining visible attachments. Final product teardown retires that
owner through the screen producer and provider before the facade, PT session,
or ANSI ownership is released. A failure at either local detach or aggregate
owner retirement preserves the smallest exact retry authority and blocks unsafe
free.

### 6.6 Generic applet-host composition seam

The generic applet host names no rich-terminal engine or wire protocol. An
explicit product composition may configure one neutral `AHOST` callback plus
an opaque, separately owned context:

```forth
AHOST-UIDL-READY!  ( xt context host -- )
\ xt                ( host slot context -- ior )
AHOST-QUIESCE-ALL  ( host -- ior )
```

Desk exposes only the constructor boundary
`DESK-HOST-LIFECYCLE! ( init-xt fini-xt context -- )`; both callbacks use
`( host context -- ior )`. After its generic host and runtime services are
initialized but before launching any child, Desk invokes composition init,
which may install the exact `AHOST-UIDL-READY!` callback pair. Immediately
after `AHOST-DRAIN` succeeds and before freeing any Desk runtime state, it
invokes composition fini so the callback and every borrowed host pointer can
be removed. It does not inspect the context, name an output backend, or
allocate composition storage. A fini refusal hard-gates every later Desk
destructor. Desk claims the init phase before entering the callback, so the
matching fini is also invoked after an init refusal or throw; composition fini
must therefore be safe and idempotent for every partially initialized state.

The host invokes the callback exactly once for a launch after ordinary UIDL
load and initial region assignment have succeeded, while the exact UCTX is
active, and before crossing the application-initialization boundary. A zero
callback is the baseline configuration. The callback may capture the exact
binding and enter UIDL-TUI's private projection attach, but the host neither
allocates adapter state nor learns the callback context's type. A callback
refusal enters normal transactional launch rollback.

Each linked slot records an independent retirement phase: `LIVE`, `QUIESCING`,
`QUIESCED`, `SHUTDOWN-CLAIMED`, or `DETACHED`. `AHS.STATE` remains the ordinary
running/minimized/focused state so authority validation sees the original live
tuple through final detach. On the first close attempt the host stores
`QUIESCING` before calling `UTUI-QUIESCE` and, for a child which crossed
application init, invoking its optional `APP.QUIESCE-XT`. Only both barriers
plus the final UCTX save succeeding store `QUIESCED`. A refusal preserves the
linked slot, ID, CINST, UCTX, region, UIDL buffer, projection attachment, and
exact activation tuple. The slot becomes noncallable: focus, input, tick, paint, and
application close callbacks must not reach it, while a later host
quiesce/drain attempt may retry the barrier.

After quiesce succeeds, the host stores `SHUTDOWN-CLAIMED` before activation or
`APP.SHUTDOWN`, so a thrown shutdown callback is never repeated. It then runs
`UTUI-DETACH`, the sole public final detach for both projection and document,
with the exact UCTX restored. `AHS.HAS-UIDL` remains true until that detach
succeeds. A detach refusal preserves every child
resource and returns a not-closed result; it cannot trigger relayout or a drain
spin. Only `DETACHED` authorizes owner-resource release, unlink, callback
notification, and freeing the UIDL buffer, UCTX, region, CINST, and slot.

Aggregate close negotiation treats a slot already past `LIVE` as previously
approved, without invoking application code. The outer lifecycle owner then
retries `AHOST-QUIESCE-ALL` and maps an actual barrier refusal to its own defer
or quarantine state. Any relayout implementation that walks `AHS` directly
must skip noncallable slots completely; in particular it must not activate the
slot, replace or free its retained region, or run ordinary UIDL relayout while
retirement is unresolved.

## 7. Frame projection and atomic publication

UIDL-TUI CELL painting remains the universal path. In the rich composition,
painting a dirty attached UCTX also stages its retained projection. The global
screen flush and internal retained backend then serialize through the one APT
output publisher and the one shared transaction-ID/revision clock.

When one logical UI frame changes both CELL and retained state, the unified
output publisher commits the applicable CELL spans/cursor and retained
operations in one atomic terminal update transaction, delimited on the APT-1
wire by `PRESENT_BEGIN` and `PRESENT_COMMIT`. A failed combined commit cannot
advance the screen front buffer or the retained materialization independently.
A frame with no retained changes remains an ordinary valid CELL transaction; a
retained-only update may use `CELL_NONE` under the wire recovery rules.
When a completed draw is retained-identical but still requires a new physical
revision, the producer uses one idempotent replacement of an acknowledged
retained slot as the nonempty `RET_DELTA` revision fence. It prefers a canonical
invisible glyph slot and falls back to an unchanged control or visible glyph;
only a model with no reusable object may take complete replacement instead.

When that retained identity is already certified before reconstruction, the
producer may clone the validated used prefix of the exact accepted
(`TX_RESULT`) bank into the inactive bank and proceed directly to that same
revision fence. The certificate additionally requires current limits, an exact
front-draw binding, a non-forced screen plan, and zero damage in every CELL row.
Packed control label and shortcut pointers are rebased into the inactive
bank's copied-text span. Any failed proof leaves the active bank untouched and
falls through to the ordinary full candidate path.

`PRESENT_BEGIN`, `PRESENT_COMMIT`, and `presentation_epoch` are frozen APT-1
wire names only. There is no protocol object or Akashic architectural layer
called a Presentation; the Akashic concepts here are retained materialization,
transactions, and unified publication.

The backend serializes dependencies before references and preserves static
definition/drop ordering. It may coalesce superseded scalar, visibility, and
complete source revisions before publication. It may not coalesce across owner
generation, reorder around definition/drop, invent series samples, or split an
ordinary semantic update into terminal-visible partial state.

The CELL representation remains complete even when a retained counterpart is
visible. Retained projection may enrich, overlay, or replace physical treatment
inside its owned region according to the renderer contract, but loss or absence
of the optional rich-terminal path leaves a usable UI rather than a blank
reserved area.

## 8. Bounded backend service and cadence

Only the terminal/Desk owner loop advances publication. The selected producer
is entered through the unified publisher callbacks:

```forth
RTHP-STEP
  ( cols rows generation work-budget producer
    -- status more-work? output-needed? )
RTHP-PREPARE
  ( cols rows generation producer -- status )
```

`work-budget` is a positive composition-selected service bound. The producer
returns truthful quiescent, more-work, output-needed, backpressure, or
structural status. It never spins until credit appears, waits for a response,
allocates a resend buffer, recursively pumps Desk, or calls `PT-SERVICE` as a
second session owner.

The service owns the discovery-transition obligation. On `AVAILABLE`, it
requests one neutral flush, whose offer gives the unified publisher the exact
current screen without resending the cells the initial snapshot carried, and
schedules complete initial aggregate materialization; after reset it
schedules the same complete replay in the new epoch. A terminal `CELL-ONLY` answer leaves local attachments
and application lifecycle intact but never schedules `OWNER_OPEN`.

Fairness applies at protocol-safe boundaries. Once the session-global immutable
resource upload is open, it completes or aborts before another upload,
transaction, or lifecycle request begins. A large image or series cannot
permanently starve current scalar/readout changes in other UCTXs.

Physical display cadence is a renderer policy over committed global revisions,
not an application API. UIDL/widget updates retain their own domain timestamps;
cadence never invents sample timing. Input is delivered only against the exact
sink-completed revision as required by RETAINED-1.

The owner loop sleeps with `IDLE-UNTIL` when a pass finds nothing to do, so
every layer reports work that no input interrupt will announce. The shell asks
the terminal owner's `pending` callback (`_APTAS-PENDING`). That callback
reports the rest of a text or pointer event, bytes retained before the
enhanced switch, and `APTSCB-PENDING?`. `APTSCB-PENDING?` combines
`PT-SERVICE-PENDING?` with the attached publisher's `PENDING` callback.
`_RTAPTSCB-WORK-PENDING?` reports a latched fault, the producer's latest
`more-work?` observation, and `RTAPT-WORK-PENDING?`, which is true when the
engine's next step would publish queued lifecycle work or a queued job's next
frame. An `output-needed?` observation is already a screen flush request,
which the shell sees as paint due. Everything else, including completions, credit and discovery answers,
arrives as UART input and ends the sleep. A producer that reports more work
while it waits for credit keeps the loop awake until the credit arrives.

### 8.1 Slow-refresh and e-paper endpoints

The intended physical terminal may be an e-paper display, including a future
touch-capable full-color panel. Such a sink can remain busy far longer than one
guest draw. Protocol parsing, credit, lifecycle settlement, and logical commits
continue while renderer cadence coalesces superseded display opportunities to
the newest immutable complete composite. Coalescing may skip an intermediate
physical image; it may not merge model revisions, acknowledge an image that was
not presented, or make pending controls input-eligible.

The selected renderer owns panel representation and all device-specific
policy: damage planning, partial versus full refresh, ghosting cleanup,
controller waveform selection, color conversion, rasterization, clipping,
buffer allocation within caller-provided bounds, and the final transfer to the
panel. UIDL, Desk, Pad, Daybook, and the generic projection contain none of
those decisions.

For a real e-paper endpoint, display acknowledgement occurs only after the
driver's sink-specific completion boundary, such as the controller's exact
busy-to-ready transition plus any required settling rule. Touch for a revision
is accepted only after that boundary and is resolved against the hit map for
that exact completed composite. While a newer logical composite or panel
refresh is pending, the sink may retain only bounded raw intent or withhold
input. It may normalize that intent only under the RETAINED-1 rule against the
exact completed revision; it must not route a touch against either superseded
or unseen state.

The current pygame acceptance sink acknowledges after `pygame.display.flip()`.
That is useful host presentation-API evidence, but it does not establish panel
scanout, optical update completion, or an e-paper controller completion.
Documentation and
artifacts must name that weaker boundary accurately.

## 9. Composition and host order

Any explicit rich product composition may construct the generic engine and
bind an appropriate consumer adapter. The Desktop APT-1 profile does so from
`tui/desk-apt1.f`, binding the hybrid producer through UIDL-TUI's private
lifecycle seam. This is product composition, not engine ownership by Desk. A
standalone shell or another non-UIDL Akashic consumer may compose the same
engine without loading Desk or UIDL-TUI. The baseline `desktop` profile does
not load the APT-1 engine or construct rich-terminal state.

The deployment boundary is strict. MegaPad owns the optional boot-loaded
`rich-terminal.f`; a rich product profile loads it before any Akashic
rich module. Akashic never source-`REQUIRE`s or copies that module. Its rich
modules consume only the already-loaded public PT ABI. Baseline profiles load
neither the optional PT module nor the Akashic rich modules, so their source
closure, startup, storage, and output behavior remain unaffected.

The Desktop leaf constructs its concrete layers in dependency order: PT
session, neutral `APTSCB`, caller-bounded `RTAPT`, immutable `RTE` facade,
unified `RTAPTSCB` publisher attachment, the draw-keyed `RUHA` aggregate
adapter, the `RTHP` hybrid producer, and finally the `APTAS` shell owner. Desk
sizes aggregate directory, menu record/text, collection descriptor/native,
`DATA_GRAPHICS` descriptor/native, control/instrument plan, claim,
residual-span, and frozen-attempt storage from its installed-document, semantic
model, and screen bounds. The producer installs one hybrid `STEP`/`PREPARE`
contribution in the existing publisher seam; it does not create another
session or application scene. Setup and release continue to publish explicit
phases so a constructor or destructor refusal retains the smallest exact retry
authority rather than clearing an uncertain terminal-output lifecycle.

The name `desk-apt1.f` identifies that opt-in product composition, not a second
Desk implementation or a rich Desk behavior. Both baseline and APT-1 products
load the same `applets/desk/desk.f`; Desk supplies only neutral host-lifecycle
hooks. App descriptors, UCTX, UIDL trees, and Desk layout behavior do not
branch on regular versus rich rendering.

Desk and applets remain ordinary, renderer-neutral UIDL producers. They do not
call the APT-1 adapter, select a terminal renderer, or own the output
materializer. `desk-apt1.f` is the outer product leaf that binds the neutral
UIDL lifecycle callbacks to the APT-1 output adapter; that binding does not add
a rich variant to Desk or any lower-level component.

UIDL-TUI now presents `UTUI-VISIBLE!`, `UTUI-QUIESCE`, and `UTUI-DETACH` to
Desk, app-shell, and applet-host. Those layers contain no adapter or provider
choice. The `_UTUI-PROJECTION-*` attach/install seam is private to outer
composition, where backend choice remains; no compatibility aliases preserve
the former renderer-specific lower-layer surface.
The leaf disarms Desk's pending constructor tuple after each `DESK-RUN`
attempt, including a throw; a quarantined instance keeps its already-copied
tuple, while a later plain Desk constructor cannot resurrect a partial rich
composition after the outer storage was released.

The selected product profile supplies the explicit retained capability
listed in section 0.5 and capacities derived from its maximum screen, UIDL, collection,
and `DATA_GRAPHICS` bounds. The `RTE` facade and RTAPT provider admit the exact
combined control/instrument/glyph plan, one aggregate owner, its regions,
current UTF-8 and unit usage, and complete update arithmetic before
`OWNER_OPEN`. Unsupported feature families remain unadvertised and their
content remains ordinary CELL/residual output.

The unified `RTAPTSCB` bridge admits one immutable, caller-bounded neutral
output producer. `RTHP-STEP` reconciles an already admitted result, captures
the newest complete draw-keyed aggregate, preflights it, opens or retires the
aggregate owner, and schedules hidden START, reveal, or active DELTA work.
A step that acts first proves the whole producer with `RTHP-VALID?`. A step
while the acknowledged frame is live has nothing to do, so it checks only the
producer's identity and the surface; the bridge calls it on every service
turn. `RTHP-PREPARE` correlates and freezes the contribution for the exact
authoritative CELL offer. Once the producer is bound, the bridge invokes it on
every CELL offer. The screen offers `NONE` for a persistent neutral request
only while its CELL plane is unchanged, so the bridge sends what the producer
sealed for it as a PRESENT with no CELL cells, and the flush completes having
sent nothing when the producer sealed nothing or no producer is bound. `STEP`
schedules such a request, and prepare's draw/generation checks prevent an
unrelated flush from manufacturing retained state.

On the unavailable-to-available discovery edge, the screen adapter requests
one neutral flush. Its offer gives the unified publisher the exact current
surface, from which the producer starts, without resending the CELL plane the
initial snapshot carried; a cell changed since goes in the same offer as a
delta. Initial materialization is a hidden complete build followed by reveal. After the exact
accepted `TX_RESULT`, the producer publishes its immutable target bank as the
sole comparison baseline and control-input resolver. `TX_RESULT` is the host's
logical commit into its retained model; the wire carries no display
acknowledgement to the guest. Input still reaches that bank only for the
physically presented revision: the host admits input only after the selected
sink acknowledges the exact composite, and the guest rejects any other model
revision. Compatible later draws emit
compact changed control/instrument/glyph replacements; retained-identical
draws emit one idempotent replacement fence. A stale or structurally uncertain
target is cancelled and recaptured through the complete replacement path.

The bridge carries canonical `more-work` and `output-needed` observations,
schedules no recursive service loop, and latches the first fatal neutral
producer or engine result across ordinary scheduling. Reconstruction or final
retirement clears that latch. Synchronized teardown may settle already-admitted
work but cannot use settlement to admit new work. None of these callbacks
executes applet code or stores application state.

Retained discovery is not a hosted-UCTX launch gate. Desk composition,
autostart, local RUHA attachment, ordinary application initialization, and the
first complete UIDL/CELL draw may precede discovery. A final `CELL-ONLY`
answer preserves those lifecycles and opens no retained owner; applets see no
different service table.

The host lifecycle order is:

1. allocate/register the activation, UCTX, and region;
2. load UIDL and perform initial layout;
3. build the immutable exact host-binding descriptor, attach internally, and
   store the returned token only in host-private slot state;
4. run ordinary application initialization and state/widget binding;
5. paint CELL and project retained semantics from the same active UCTX;
6. publish through the shared frame transaction;
7. on geometry change, run UIDL relayout then retained relayout;
8. before `APP.SHUTDOWN`, call `UTUI-QUIESCE`, then the application's declared
   `APP.QUIESCE-XT`, and record retryable retirement, refusing shutdown if
   either callback-detachment barrier is not proven;
9. after all hosted UCTXs are source-free, close the optional terminal owner
   and prove ANSI safety;
10. run application shutdown, then `UTUI-DETACH` while the exact host tuple is
    still live; and
11. free UCTX, activation, region, and host slot.

The top-level shell performs step 8 as a two-part barrier: it first calls
`UTUI-QUIESCE` for its own UIDL document, if present, then invokes the neutral
`APP.QUIESCE-XT ( instance -- ior )` descriptor callback. Desk implements that
callback only by calling `AHOST-QUIESCE-ALL`, which applies the same ordering
to every child. A refusal or throw is a hard pre-terminal close gate. The shell
preserves its descriptor, instance, UIDL, active UCTX,
root region, terminal owner, posted work, and screen state in quarantine and
runs no later destructor. The same quarantine rule applies if terminal close,
application shutdown, or `UTUI-DETACH` fails. A quarantined top-level
lifecycle is not repaired by the retained backend's APT soft reset, an
`ASHELL-RUN` retry, or terminal-owner release, and the shell exposes no
in-process clear API. It requires an externally confirmed attachment hard
reset/drain followed by fresh module or image initialization. The shell never
repeats an arbitrary shutdown callback after claiming it.

The host must save a mutated active UCTX before switching away. Retained
projection cannot depend on unsaved global UIDL pools belonging to some other
active child. It either runs while the exact UCTX is active or reads a validated
saved snapshot through UCTX-owned accessors.

### 9.1 Desk's system settings

The rich Desk composition reads Desk's system settings as it starts, before
it builds its first frame: `DSET-APPLY` in `tui/desk-system-settings.f` reads
[system.toml](../../akashic/tui/applets/desk/system.toml) from the settings
disk, through the one-read mount of `tui/platform/settings-disk.f`. The
settings disk is MegaPad's second storage unit, whose medium is
write-protected, so only the host changes it, by rebuilding or editing the
settings image; `akashic_tui.py build --settings-safe-mode` writes it asking
for safe mode. The settings hold three keys under `[desk.rich-terminal]`:
`safe-mode`, which turns safe mode on (`tui/check-mode.f`) with the system
settings as its reason, and `full-refresh-quiet-ms` and
`full-refresh-interval-ms`, the times of the occasional full refresh (§9.2),
1,000 and 5,000 ms when absent. One more key, `local-access` under
`[desk.network]`, says that the machine may reach the host computer and its
local network, which MegaPad's network refuses otherwise; while it is true,
Desk's first frame carries a warning notice for ten seconds, at every start.
`pack-size-bytes` under `[desk.library]` is the size in bytes the Library
cuts its packs at, 0 or absent leaving the size to the Library
([its domain](../tui/applets/library/domain.md)); Desk's composition
(`tui/desk-apt1.f`) gives it to the Library
(`tui/applets/library/pack-size-setting.f`), whose open sets aside
a size below the volume's floor and says so in a warning. Settings that are
absent, unreadable or malformed ask for nothing: they are outside data, not
an anomaly. A pack size that is not a whole number of bytes is the one
exception: it too leaves the size to the Library, and Desk's first frame
names it in a warning notice, since the Library would otherwise size its
packs without a word. `settle-quiet-ms` under `[desk.volumes]` is how long
input must be quiet before Desk settles the volumes, 2,000 ms when absent
or not a whole number of milliseconds above zero; the composition gives it
to Desk ([desk.md](../tui/applets/desk/desk.md#settling-the-volumes-when-input-is-quiet)).
`listen-port` under `[desk.web]` is the TCP port of the machine's web
listener, a whole number from 1 to 65535, with 0, an absent key or another
value opening none, and `authority` the host and port a request's `Host`
header must name; the composition gives both to Desk, which opens the
listener as it starts and, when a set port has no well-formed authority or
cannot be listened on, runs without it and says so in a warning notice
([desk-web.md](../tui/applets/desk/desk-web.md)). The fantasy-engine command writes both at each run of a configuration that
forwards the listener's port. While they open the listener, Desk's first
frame warns that it is reachable from outside the machine at the authority;
with local access on as well, the one notice says both.
`time-zone` under `[desk.clock]` is the machine's local time zone as a POSIX
TZ rule string (`utils/posix-tz.f`), empty or absent leaving `UTC0`;
`DSET-APPLY` validates and publishes it into `utils/system-tz.f`, which
Daybook uses for "today" and as the initial default zone of a fresh
automations store while keeping its own persisted default-automation and
per-automation overrides. A non-empty value that is not a POSIX TZ string
leaves `UTC0` active and Desk's first frame names it in a warning notice.
Unless a configuration pins `[desk.clock] time-zone`, each run of the
fantasy-engine command seeds it from the host computer's local time zone.
The baseline Desk reads none of this. The same file holds `safe-mode` under
`[user-volume]`, which the boot reads itself, through the settings disk's
`SETDISK-BOOL?`, before it mounts the user volume, since the volume mounts
before Desk reads its settings: true mounts the volume in safe mode, where
each change is durable when its call returns and the driver runs the
checks that can only find a bug, and false or absent in normal mode, where
each save makes its changes durable
([user-volume.md](../utils/fs/user-volume.md#journal-mode)).

### 9.2 The occasional full refresh

A change whose owner fails to count it leaves the rich screen showing old
content, since the frame build reuses what an earlier draw captured. The
occasional full refresh (`tui/rich-terminal/frame-refresh.f`) bounds how long
that lasts. Once input has been quiet for `full-refresh-quiet-ms`, and at
least once every `full-refresh-interval-ms` while a rich screen is shown, the
rich terminal's owner runs a check at a moment when no paint is pending and
no part of an input event is held back: its pass service asks the shell's
`ASHELL-PAINT-PENDING?`, and its `deadline` callback wakes the shell's loop
when the next check falls due. A check takes a while, and input that came
during it is bound to the frame on screen, so the owner's service runs
again after a check and the pass's poll gives that input before a tick or
paint later in the pass can draw past that frame. Desk registers its snapshot adapter's
`RUHA-REFRESH-CHECK` (§6.2). Every change counted since the snapshot asked
for a paint, so with none pending the snapshot and a live capture agree, and
nothing is sent. When they differ, the refresh keeps a report of the first
difference, naming the application, the family and the element with its
revision, and turns safe mode on with a missed change as its reason. The
report keeps the application's title and the element's id whole, in copies
on the heap; a copy memory cannot hold is left out and the report says so
(`RFSH-NAMES-SHORT`). The
next frame is then built in full from live state and goes out whole, and the
owner's notice says where the change was missed. The check compares what the
documents hold; the producers' reuse of screen rows, which they build from
the screen's own cells, is checked by the shadow check in tests. In safe mode
every frame is built in full already, so no check runs.

## 10. Reset, replay, and loss

The backend privately tracks session identity and the frozen wire field
`presentation_epoch`; that field name does not introduce a Presentation object
or layer. A successful soft reset invalidates terminal materialization and
private wire identities, not live UCTX attachments.

On an accepted reset boundary, the backend:

1. abandons old-epoch transmission and chunk progress;
2. marks every live region, resource, definition, layout property, and dynamic
   property as not materialized;
3. clears only tombstones whose old retained terminal state is now proven absent;
4. obtains or retains a complete current aggregate snapshot of every visible
   live UCTX; and
5. schedules hidden reconstruction and atomic reveal through a new generation
   of the one aggregate screen owner.

Replay order for the aggregate candidate is region, immutable resources,
series definitions, static groups/objects, layout, current
scalars/status/visibility, current complete series history, then reveal.
Dependencies precede references. A reset during resource or series transfer
restarts that transfer from zero in the new epoch.

Copied static and latest dynamic recipes may be used when their UCTX and source
revisions are still exact. Otherwise the generic projector regenerates them
from the authoritative live UCTX. No retained terminal state or raw frame archive is
authoritative. Hidden UCTXs defer replay until restore; detached UCTXs are
never replayed.

CELL snapshot reconstruction and retained reconstruction are separate dirty
obligations sharing one session epoch. Clearing the CELL snapshot latch cannot
clear retained replay. A structural loss after binary `OPEN` freezes ordinary
publication and follows APT quarantine; it never selects raw ANSI on the same
uncertain attachment.

## 11. Phase boundary and completion

UIDL/UCTX integration is Phase 3, not deferred work. Phase 3 does not ship an
application-facing rich-terminal broker as a bridge and does not require any
applet to maintain terminal-specific output state.

The first complete vertical is the canonical Desk with Pad and Daybook both
launched and live. It uses the same applet descriptors, ordinary UIDL
documents, mounted widgets, application state, Desk tiling/focus/input loop,
and normal TUI draw lifecycle in baseline and rich compositions. Without
applet APT imports, terminal-mode branches, renderer reservations, or direct
scene calls, it must demonstrate:

* complete CELL fallback;
* automatic UCTX attach and exact owner admission;
* one renderer-neutral rich projection derived from the ordinary TUI draw
  lifecycle, covering Desk chrome, UIDL renderers, mounted widgets, and applet
  painting reached through the normal draw boundary;
* dynamic bound-state updates without retransmitting unchanged definitions;
* stable renderer-neutral semantic keys and exact state across relayout and
  minimize/restore, with retained-wire IDs reused only across compatible
  acknowledged deltas and legitimately rebased by complete replacement;
* atomic CELL plus retained publication where both change;
* physical display of every nonempty plane in the selected immutable composite
  before its revision becomes input-eligible;
* reset reconstruction from live UCTX semantics;
* allocation-free detach and exact owner retirement before UCTX free;
* visible canonical Pad tab state, with one acknowledged activation returned
  through the ordinary Desk/widget event route;
* a visible Pad editor whose real edit and caret/state change are supplied by
  the rich path; and
* a visible Daybook month/agenda whose real navigation or selection change is
  supplied by the rich path, followed by the ordinary Daybook-to-Pad shared
  resource route.

Focused generic semantic/draw fixtures may qualify bounded implementation
slices while the backend is being built, but no fixture is the vertical.
Closure uses unchanged production applet sources rather than a handwritten
projection. Pad and Daybook are acceptance applications, not protocol object
types or semantic providers: no particular applet is built into the
architecture or protocol. Custom applet panels require no semantic adapter;
their completed ordinary draw remains rich-visible through residual
`GLYPH_RUN`s. Optional semantics arise only when their UIDL type or canonical
reusable widget supplies the same meaning for every applet that uses it.

Image/resource lifecycle remains part of Phase 3 closure when the composition
advertises that semantic family. A stock image can qualify codec mechanics but
cannot replace the generic UIDL media lifecycle, fallback, reset, and detach
journey.

### 11.1 Desk, Pad, Daybook, overlay, and Sound Lab acceptance checkpoint

The accepted cross-repository path is the real product composition:

```text
Desk + ordinary UIDL renderers + mounted-widget/app draw state
  -> renderer-neutral candidate and stable semantic identities
  -> RTE/RTAPT materializer
  -> unified CELL/retained publisher
  -> MegaPad PT wire and retained model
  -> immutable composite
  -> production compositor/view sink pixels
```

The current product path is the aggregate hybrid producer: ordinary UIDL menu
controls, canonical Pad `TEXT_AREA` roots plus `TABSET`/`TAB`, canonical
Daybook `TEXT_GRID`, canonical `DATA_GRAPHICS` instruments, and unclaimed
residual glyph spans admitted under one screen owner and published through the
unified CELL/retained transaction. Collection and instrument graphs arrive by
generic direct-or-mounted discovery, snapshot, and family lowering. Ordinary
final-writer provenance atomically suppresses semantic slices occluded by a
later overlay so residual output exclusively owns the covered pixels and hit
area. The per-cell screen and LABEL-only experiments are uncomposed residue and
provide no current acceptance authority.

The recorded `d24540e`/`c7045d6` pygame journey reached the complete Desk,
semantic Pad File menu, Pad edit, Daybook task, date-navigation, and
Daybook-to-Pad shared-source milestones through the historical
menu-plus-residual path. The task's unique marker was required inside Daybook
tile 2, absent from that tile after normal `Right` navigation, and present with
the Daybook heading inside Pad tile 0 after Daybook's ordinary `Ctrl+O` action.
This qualifies those exact committed heads, including the eleven Akashic
optimization commits through `e754ac1`, but it is not semantic AREA|GRID
or TABSET|TAB acceptance evidence.

The collection-only `dd27f34`/`29bdfd6` acceptance historically used the
complete visible Desk frame, both applets live through their normal
descriptors, Pad's substantive editor supplied by its admitted `TEXT_AREA`, its
visible tab state supplied by its admitted `TABSET`/`TAB` graph, Daybook's
substantive calendar supplied by its admitted `TEXT_GRID`, an acknowledged Pad
tab activation, a real Pad edit, a real Daybook navigation, and the normal
shared-resource handoff from Daybook to Pad.

The current `4b6a475`/`29bdfd6` acceptance re-ran that path and continued
through the ordinary Desk launcher overlay into a normally launched Sound Lab.
Its final acknowledged frame contained the exact 8 `READOUT`, 2 `METER`, and 3
`STATUS` product graph in one nonempty instrument region and preserved Pad's
edited text, authored two-tab graph and selected original tab, plus Daybook's
navigated grid state across complete retained replacements. Those replacements
legitimately assigned new retained-wire IDs; continuity was matched by stable
outer lineage, authored bounds, complete revision-free semantic state, and
nonregressing content revision. Every substantive Desk/editor/calendar/
instrument plane selected for rich output survived owner admission,
publication, the immutable offer boundary, and physical composition. Ordinary
keyboard and tab-target interactions were sent only after every nonempty
selected plane crossed the selected sink's exact completion boundary and that
exact complete composite was acknowledged.

Direct AREA|GRID item-hit input is not part of this checkpoint:
`SEMANTIC-CONTENT-1` deliberately defines no such item records. Their absence
does not block collection capability or this ordinary keyboard-input journey.

CELL remains complete and authoritative fallback. It covers terminal
unavailability or a refused aggregate attempt, but a frame whose substantive
Desk, editor, or calendar pixels came only from CELL does not qualify the rich
path. A byte transcript, active retained model, promoted composite, one
control, or
applet-specific scene likewise does not complete the checkpoint.

The renderer-neutral boundary may expose semantic text, layout, state, and
generic draw operations. Physical font choice, pixel geometry, clipping,
alpha, rasterization, buffering, and composition remain MegaPad work. A true
cross-renderer content maximum may be generic UIDL behavior; a retained text
reservation is not and must be derived below UIDL from current content and
caller-provided bounds.

This checkpoint did not weaken the capability contract. At this checkpoint
the checked-in production policy advertised exactly
`RET_CORE | RET_INSTRUMENT | RET_CONTROLS | RET_CONTROL_COLLECTIONS`, and the
terminal model and renderer must implement the complete advertised menu,
`TEXT_AREA`, `TEXT_GRID`, `TABSET`, `TAB`, `READOUT`, `METER`, and `STATUS`
families. The current Akashic projection emits that complete selected subset;
its tab route, ordinary overlay composition, and Sound Lab instrument route
passed the selected local physical checkpoint. `VECTOR`, `IMAGE`, `SERIES`, and
`CADENCE` remain unadvertised until their complete families exist end to end. A
focused fixture is lower-stack development evidence, not a substitute for the
ordinary Desktop journey.

### 11.2 Qualification gate around vertical closure

Before the historical menu-plus-residual vertical closed, each bounded
implementation slice was qualified only with seconds-scale structural tests,
byte-oracle tests, focused state-machine units, and deterministic off-screen
compositor units appropriate to that slice. No single-control or
applet-specific selector defined the vertical; the explicitly authorized
canonical Pygame journey at `d24540e`/`c7045d6` supplied the missing
end-to-end evidence for that historical path.

The collection-only `dd27f34`/`29bdfd6` pass historically lifted the selected
semantic collection extension. The `4b6a475`/`29bdfd6` pass now lifts the full
selected menu/collection/instrument and ordinary-overlay vertical at the local
X11 presentation boundary. It does not qualify physical UART delivery, a
hardware panel, reset/resize, persistence, sustained cadence, unadvertised
semantic families, or a renderer matrix. Those remain separate, sequential
gates. Later semantic tranches return to focused seconds-scale evidence until
their complete ecosystem journey is ready.

## 12. Current conformance cases

The deduplicated lightweight contract suite must prove:

1. baseline Desktop constructs no retained backend, while `desktop-apt1` owns
   exactly one internal PT session, one aggregate screen owner, and no
   application-visible terminal service;
2. negative discovery preserves complete CELL/ANSI behavior and opens no wire
   owner, while the unavailable-to-available edge forces the exact current
   surface through the unified publisher once;
3. multiple live UCTXs receive distinct generation-checked local attachment
   tokens and enter one draw-keyed aggregate directory without receiving
   distinct wire scenes;
4. unregistered, unlinked, reused, detached, foreign-host, mismatched slot/UCTX,
   or stale-token authority is rejected before aggregate or wire mutation;
5. every configuration multiplication, addition, alignment, span, and overlap
   failure occurs before caller storage changes, while exact negotiated-limit
   refusal opens no owner;
6. canonical menu snapshots become parent-first neutral controls; canonical Pad
   `TEXT_AREA` roots, Daybook `TEXT_GRID`, and Pad's `TABSET`/`TAB` graph lower
   through the generic collection boundary; canonical `DATA_GRAPHICS` graphs
   lower through the generic instrument boundary; accepted paint claims are
   exclusive; final-writer overlay occlusion atomically returns covered document
   slices to residual ownership; and every remaining visible cell belongs to one
   maximal residual glyph span with neither a coverage gap nor duplicate rich
   representation;
7. the checked-in product advertises exactly the families listed in section
   0.5, and unsupported families contribute no misleading object or blank
   reserved area;
8. initial/reset/uncertain candidates remain hidden until complete reveal and
   exact sink acknowledgement; semantic control input and ordinary Pad/Daybook
   keyboard input before that acknowledgement or against another revision are
   rejected;
9. compatible later draws compare only with the exact
   target accepted by `TX_RESULT`, preserve that target's
   control/instrument/glyph wire identities only for the compatible
   `RET_DELTA`, and emit only its compact changed plan; uncertain provenance or
   topology takes complete replacement, assigns fresh monotone wire IDs, and
   preserves application continuity through renderer-neutral lineage and state
   rather than ID equality;
10. a retained-identical completed draw emits exactly one idempotent replacement
    fence rather than an empty delta or complete redefinition;
11. screen writes union conservative TOUCHED rows, DELTA admission derives a
    distinct exact DAMAGE plan, refusal retains both maps and cached totals, and
    accepted front advancement alone copies DAMAGE rows and retires TOUCHED;
12. unchanged UIDL document slices and acknowledged residual rows are reused
    only under their exact draw, generation, attachment, screen-front, claim,
    and immutable-plan correlations; malformed correlation falls back to
    ordinary recapture;
13. CELL and retained state in a mixed update advance atomically or neither
    does, and downstream backpressure causes no spin, loss, reordering, hidden
    allocation, or input-authority drift;
14. phase markers preserve the Forth stack, remain private to the generic rich
    pipeline, return to `OTHER` before every exit and wait, and the opt-in host
    observer preserves raw bounded intervals while refusing stale generations,
    malformed events, or falsely exact attribution;
15. reset or resize invalidates old targets, publishes complete CELL fallback,
    reconstructs derived output from current UCTX state, and acknowledges the
    new complete composite before input resumes;
16. quiesce makes every local attachment noncallable before application
    shutdown, final detach scrubs all host pointers before state free, and final
    product teardown retires the one aggregate owner or preserves its exact
    retry authority; and
17. no production applet imports APT/rich-terminal modules, discovers a retained
    service, stores a terminal scope, or issues a scene operation.

The recorded pygame journey at Akashic `d24540e` with MegaPad `c7045d6`
provides historical menu-plus-residual cross-layer evidence, including the
optimization tranche through `e754ac1`, for the Desk, semantic Pad File, Pad
edit, Daybook task and navigation, and ordinary Daybook-to-Pad shared-resource
milestones. The later collection-only `dd27f34`/`29bdfd6` journey provides the
corresponding historical evidence for semantic `TEXT_AREA`, `TEXT_GRID`,
`TABSET`, and `TAB`, including exact acknowledged tab activation. The current
`4b6a475`/`29bdfd6` journey requalifies those families across retained-wire ID
rebasing and adds ordinary final-writer overlay composition plus Sound Lab's
complete `READOUT`/`METER`/`STATUS` instrument graph. Its evidence is
`local_testing/evidence/rich-desktop-full-vertical-acceptance-20260902.md`.
Reset, sustained cadence, physical UART delivery, and hardware-panel completion
remain sequential qualification work. They may not justify larger hidden
capacities, weakened teardown, or an application-specific rich-terminal path.
