<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# A frame's work follows what changed — design, 2026-10-19

Status: proposed on 2026-10-19. On 2026-10-25 it was extended with a thin
rich path: checks that run when they can find something (part 3), a safe
mode (part 4), an occasional full refresh (part 8), and one projection with
two drivers (parts 9 and 10). On 2026-10-27 it gained part 6b, which drops
a frame Desk sends but never shows when a document is handed to Pad, and
part 7 took on three faults part 6 found. Each part is approved on its
own. Every part is done, the last on 2026-11-01. Decisions lists what is
settled.

Earlier work: [KEYSTROKE-FRAME-WORK.md](KEYSTROKE-FRAME-WORK.md)
(2026-10-14, all seven parts done),
[PER-KEY-FRAME-REPEATS.md](PER-KEY-FRAME-REPEATS.md) (2026-09-28) and
part 10 of the [rich experience plan](RICH-EXPERIENCE-PLAN.md)
(2026-10-11). KEYSTROKE-FRAME-WORK ends: "Going further than that needs the
snapshot itself to follow change." This design is that step. Parts 3, 4 and
8 to 10 rest on [the check measurement](../../local_testing/evidence/rich-path-checks-20261025.md)
of 2026-10-25.

## Summary

A character typed into Pad on the rich Desktop costs the guest about 19
million steps a frame, and about 16 million of them build the frame
(`_RTHP-PREPARE-LIVE`), measured in part 0. The earlier designs removed work
that repeated within a frame. What is left follows the number of items on
the screen, not what changed: at a quarter of the area, a key still cost
three quarters as much in October, and in part 0 the same kind of edit in
Pad cost half as much on a Desk showing only Pad as on one showing five
applications.

A typed letter changes one text area, the caret and the status line. Each
frame still:

- recaptures all six semantic families of the edited document (menus,
  collections, data graphics, status fields, fields and dialogs), because
  projection marks a document changed whenever its application finishes a
  draw;
- re-validates in depth the stored slices of every other visible document
  before reusing them;
- lowers every control, instrument and series on the screen again, except
  menus whose epochs match, and the engine admits each one;
- compares every item with the acknowledged frame;
- builds, checks and freezes Desk's shell batch for the whole screen.

Desk's shell producer builds its batch, a second candidate for the whole
screen, from the first. So each DELTA frame builds the whole screen twice,
admits it twice, plans residual glyphs twice and compares twice with an
acknowledged bank, and the aggregate passes through five whole copies on the
way: RUHA's bank, the producer's arena, its target bank, the shell's work
space and the shell's frozen bank.

Checks take 9.85 million of those 16 million steps, by the check
measurement. Only about 0.1 million of that can find something on any
frame: whether a draw, owner or acknowledgement is still current, and
whether the items fit what the terminal accepted. The rest checks items
that have not changed, proves again a memory layout that has not moved, or
checks what the same frame or an earlier one already checked. About half of
all the checking can find only a bug that wrote where it should not.

Only one signal finer than "this document drew" exists: the CELL rows a draw
changed. Part 10 of the rich experience plan uses it, so residual glyphs are
planned again only on changed rows.

What changed inside a document is not known, because nothing keeps it. A
canonical widget's dirty bit means "needs redraw"; the draw clears it before
projection runs, and UIDL never reads it. Several widget words change what a
widget shows without setting it. UIDL's own element marks drive repaint
only, and the paint clears them too. So a change made outside UIDL's own
event dispatch, by an application callback, a tick, a prompt action or one
widget's callback changing another, is invisible to UIDL. Applications work
around that by marking their own elements after changing a widget, and Pad
goes further: it checks its editor's dirty bit itself, and reads and writes
the text area's private fields through offsets copied from `textarea.f`.
That is a design violation in its own right. Canonical widgets are meant to
carry their meaning below the applet layer.

This design does three things.

- **Change is counted where it happens,** in the canonical widgets (part 2)
  and in UIDL's elements (part 5). Applications stop bridging change, since
  a widget's change then reaches UIDL, CELL and the rich path by itself
  (part 6).
- **Each check runs when it can find something** (part 3). State and fit
  are checked on every frame. New data is checked once, when an item
  changes. Memory layout is proved when memory is lent, allocated or grows.
  The checks that can find only a bug that wrote where it should not run in
  tests and in safe mode.
- **The frame follows change** (part 9). One projection, fed by the change
  counts, lowers only the elements that changed into one candidate, with
  Desk's chrome in the same projection. The renderer keeps one acknowledged
  frame, and the changes themselves are the DELTA.

The full path stays, as one of two drivers over the same capture, check and
lowering code. The change driver visits the elements that changed. The full
driver visits every element, as today's path does. It builds complete frames
(STARTs), and three more things use it:

- **safe mode** (part 4) runs the full driver, with every check, on every
  frame of an ordinary session, and sends its result. The screen then
  always shows the live state, whether or not a change was reported, and
  the rich path's own records are checked again on every frame.
- **the occasional full refresh** (part 8) captures every visible document
  in full in normal mode at a bounded interval, as the full driver's
  capture does, and compares the capture with what the screen was built
  from. A difference is a missed change: it is reported, and safe mode
  sends it, so a missed change can stay on screen for one interval at most.
- **the shadow check** (part 1) runs it beside the change driver in tests,
  as it runs today's full path beside today's shortcuts, and compares the
  two byte for byte.

**Target:** a typed letter's frame build falls from about 16 million steps,
part 0's baseline, to about 2 million. This is an estimate, and each part
replaces it with measurement. Frames that change more, such as an
application switch or a dialog opening, gain less, because more of their
inputs change. Safe mode costs about what today's path costs.

Part 0 found two more things this design takes on. Outside typing, painting
the CELL screen costs about as much as building the rich frame, and a third
to over half of that painting fills backgrounds that were just filled; part
7 stops it. And the adapter's banks are fixed at 19.1 MiB while its
snapshots use tens of KiB; part 9 removes them.

## Rules

Kept from earlier work:

- The rich-terminal rules in the workspace AGENTS.md. The same applet
  sources, UIDL documents, mounted widgets and draw lifecycle serve CELL and
  rich output. One renderer-neutral projection comes from the ordinary draw
  lifecycle and covers Desk's chrome, UIDL renderers, mounted widgets and
  applet painting. The renderer owns representation, allocation within the
  caller's bounds, clipping and presentation. CELL stays the complete
  fallback. No applet gains a terminal API or scene.
- Remove only work that is provably repeated. The proof comes from the
  module that owns the data, and a digest is not a proof. Checks follow
  their own rule, below.
- Storage is sized from what the screen and content need now, and grows on
  demand, by negotiation with the terminal where the terminal's space is
  concerned. Nothing reserves a guessed maximum.

New:

- **Each check runs at the moment it can find something new** (part 3).
  This replaces the rule that every boundary check stays at every boundary.
  Normal sessions give up one thing: the per-frame checks that notice a bug
  writing where it should not. Safe mode and tests keep them.
- **Storage the rich path takes from a memory source** needs no proof that
  it lies apart from other live storage. That rests on the allocator's
  contract that live blocks do not overlap. Storage a caller lends is proved
  apart when it is lent.
- **Change is counted by its owner.** A stage skips rebuilding an item only
  when the counters of all its inputs are unchanged. Each counter belongs to
  its input's owner: a widget's to the widget, an element's to UIDL, a row's
  to the screen.
- **When every change is counted, the terminal receives exactly the frames
  and operations the full path would send.** The shadow check tests this on
  every frame of every test run.
- **A missed change gives a stale screen, never an unsafe one.** If an owner
  fails to move a counter, the screen shows old content, but every item a
  frame sends has passed its first check. The shadow check finds such misses
  in tests, and it is on in every test of this work. The occasional full
  refresh finds those in what applications show in ordinary sessions,
  reports them and turns safe mode on, which sends the change.
- **Applications do not report change to the rich path.** The counters live
  in canonical widgets and UIDL. Applications go on changing their state
  through the ordinary widget and UIDL words. Where a widget shows data it
  borrows from the application, such as a list's rows, the widget's own
  ordinary word says that the data changed, as `TREE-REFRESH` does today.
  CELL needs that word as much as the rich path does.

## Where change is known today

This section describes the code on 2026-10-19. Part 2 has since fixed the
silent widget words, the reads that change state and Pad's reads of the
text area's fields, and part 6 removed the bridges applications kept,
described below.

| Signal | Owner | Meaning | Read by |
| --- | --- | --- | --- |
| Widget dirty bit | `widget.f` | needs redraw; cleared by the draw | the old event loop (`event.f:158`) and Pad |
| Widget revisions | input, document, dialog, prompt, picture, field model | each narrower than "anything shown changed" (below) | their own widgets, the picture snapshot, the producer |
| UIDL element mark | `uidl.f`, `uidl-tui.f` | needs repaint; cleared by the paint | `UTUI-PAINT` |
| Mounted source generation | `uidl-tui.f` | a mounted widget was swapped or detached | the collection and data-graphics captures |
| Applet instance revision (`CINST-TOUCH`) | `runtime/instance.f` | the applet's slot needs a paint | the applet host |
| RUHA document record dirty | `uidl-hybrid-adapter.f` | the document's application drew | RUHA |
| CELL touched and damage rows | the CELL backend | rows written, rows changed | the CELL feed; the residual planners through `ROW-DAMAGE` |

Six widgets already keep a revision, each for a narrower purpose. Input's
moves on every visible change, which is what this design needs. Document's
holds back failed reads. Dialog's moves on relayout and scrolling, not on a
button's state. Prompt's follows its label and bounds. Picture's names which
picture is shown. The field model's revision is a staleness token the
application issues.

Widget words that change what a widget shows without setting its dirty bit:

- base: `WDG-HIDE`, `WDG-ENABLE`, and UIDL's focus sync, which writes the
  focus bit directly (`uidl-tui.f:393-399`; explorer does the same at
  `explorer.f:154-157`);
- text area: `TXTA-SELECT-ALL`, `TXTA-BIND-GB` and `TXTA-UNBIND-GB`,
  `TXTA-GUTTER!`, `TXTA-ADJUST-SCROLL`, a move that clears the selection and
  then stops at a boundary (`textarea.f:719-769`), and a mouse release that
  clears an empty selection;
- tabs: `TAB-ADD`; menu: `MNU-ITEM-ENABLE`, `MNU-ITEM-DISABLE`,
  `MNU-ITEM-CHECK`; tree: `TREE-UNTRUSTED!`, `TREE-CONTEXT!`; explorer:
  `EXPL-SHOW-HIDDEN!`; scroll: `SCRL-INDICATORS`; picture: `PICT-CLAIM!`,
  `PICT-RICH-FAILED!`; split: `SPL-RECOMPUTE`; canvas: every drawing word.

Reads that change state: list and tree settle their selection and scroll
inside queries and inside their own capture (`LST-SELECTED`,
`LST-SCROLL-INFO`, `LST-ITEM-VIEW-CAPTURE`, `TREE-SELECTED`,
`TREE-SELECTED-KEY`, `TREE-SCROLL-INFO`, `TREE-ITEM-VIEW-CAPTURE`).

Data a widget borrows and cannot see change: a list's rows come from the
application's callbacks, and `LST-RECOUNT` returns early when the count is
the same; tab labels and status bar text are borrowed pointers. A text
grid's model is borrowed too, but applications rebuild it and bind it again,
which the widget sees.

On UIDL's side, `UIDL-NOTIFY` and the state tree's `_ST-NOTIFY` exist but
nothing calls them, so a `bind=` never marks its element. That is UIDL's
documented contract: the application calls `UIDL-DIRTY!` after changing bound
state. This design keeps that contract.

How applications bridged change until part 6:

- Pad checks its editor's dirty bit in its paint callback and redraws the
  panel or one row itself (`pad.f:2731-2768`): "Its model may change from
  app-level prompt actions that bypass UIDL's normal focused-element
  invalidation, so bridge widget dirtiness here." It routes editor keys around
  UIDL (`pad.f:2723-2727`), because UIDL's dispatch would mark and refill the
  whole editor area for each character. It reads and writes the text area's
  cursor, scroll, selection anchor, gap buffer and undo fields through
  offsets copied from `textarea.f` (`pad.f:129-136`): for buffer switches,
  range selection, undo, redo and cursor placement, and to read the text
  around the cursor. After `TXTA-SELECT-ALL`, which is silent, it sets the
  dirty bit itself.
- File Explorer: "UIDL repaints an element only when it is marked dirty, so a
  change made here, rather than through the element's own input, marks its
  element" (`fexplorer.f:537-543`).
- Grid, Sound Lab, Worlds, Observatory, Daybook, the Agent, Library and
  Streams each have an invalidate helper that sets their panel's dirty bit,
  which nothing reads, and marks the element that hosts it, which is what
  works.
- Desk's launcher sets its list's rows again and marks the list's element
  only when the row count changes (`desk.f:2550-2557`), so a change of
  content at the same count is not painted until something else marks the
  list. The sandbox and schedule surfaces do the same, with a refresh flag
  for content (`sandbox-surface.f:373-381`, `schedule-surface.f:531-543`).

## Part 0. Measure the changed frames now — measure

The last breakdown is from 2026-10-14, before fields, dialogs, notices,
status fields and plots landed. Before any change, on main:

- the typing run, `physical_typing_cadence.py run --screen-profile`, with
  every call chain kept (`MEGAPAD_PROFILE_CHAINS=0
  MEGAPAD_PROFILE_CHAIN_DEPTH=0`), read with `screen_change_profile.py`;
- Desk with one application, `physical_desktop_acceptance.py --applet NAME
  --screen-profile`, for Pad, Daybook, Sound Lab, Observatory and File
  Explorer;
- for each changed frame, the frame build by stage, in the tables of
  KEYSTROKE-FRAME-WORK, and the memory RUHA, the producer and the shell hold.

These numbers set the targets the later parts are measured against.

**Done** on 2026-10-19
(`local_testing/evidence/frames-follow-change-part0-20261019.md`), read with
the new `local_testing/frame_build_stages.py`. A typing burst frame costs
19.16 million steps, 16.13 million of them its build: the snapshot 3.78
million, the producer's candidate 3.56 million, the comparison 1.60 million,
and the shell's batch, freeze, emission and per-dispatch checks 6.75
million. Desk with one application builds a DELTA interaction's frames in
7.5 to 10.9 million steps on average and a START's in 18.3 to 23.5 million.
The adapter's banks are 19.1 MiB, fixed when Desk starts, and its snapshots
used 12 to 40 KiB; part 9 removes the banks. Outside typing, Desk's painting
costs about as much as the frame build, and a third to over half of it is
repeated background fills, which part 7 removes. The CELL flush outside the
producer took 51 to 488 million steps over a run, which this design leaves
out.

## Part 1. A shadow check of every shortcut — test tool

**Change.** A switch, off by default (`tui/rich-terminal/frame-shadow.f`).
While it is on, each shortcut the frame build takes also runs its full path,
into storage that does not feed the frame, and the two results must be byte
for byte equal:

- the snapshot adapter captures every visible document live, before its
  ordinary capture reuses unchanged documents' slices and passes over
  documents known to be empty;
- the screen producer plans every row after a plan that kept a held plan
  or copied the runs of unchanged rows, and plans a document's menu
  controls afresh after copying them from the acknowledged bank;
- the shell plans a whole region after copying its unchanged rows' runs.

The shortcut's result is the one the frame goes on with, so a run sends
exactly the frames it would send with the check off. Each difference is
counted, and the first one kept: its stage, its item, the first byte that
differs and the draw. Each later part puts its own shortcuts under the check
as it adds them.

**Where it runs.** `--shadow-check` on `physical_desktop_acceptance.py`,
`physical_typing_cadence.py` and `akashic_tui.py` turns it on at boot. Such
a run fails when it ends if the check found a difference, skipped a
comparison for want of memory, or was asked for and not on. Unit tests turn
it on directly. It never runs in an ordinary session, and while it is off
each shortcut costs one test of the switch.

**Why first.** Every later part is checked by it from its first commit. It
also checks today's shortcuts on real frames: the adapter's reuse of
unchanged documents, the producer's held plans, row damage and menu reuse,
and the shell's row reuse.

**Done** on 2026-10-24 (06c0532d, d59b8e3a, 8c615beb, with the counts by
stage in a1c5d5fb). With the check on, the typing run, Desk with each of ten
applications and the canonical Desktop journey made 9,709 comparisons, with
every stage taking and checking its shortcut in every run, and found no
difference. See the [evidence](../../local_testing/evidence/frames-follow-change-part1-20261024.md).

## Part 2. Widgets count their changes — design, fixes a violation

**Change.**

- The widget header gains a revision. `WDG-DIRTY` moves it, and so does every
  base word that changes what any widget shows: show, hide, enable, disable,
  and setting or clearing focus. The dirty bit keeps its meaning for painting.
- Every word that changes what a canonical widget shows moves its revision.
  The silent words listed above are fixed, and UIDL's and explorer's focus
  syncs go through the base words. `scroll.f` and `split.f`, which nothing
  loads, are left as they are.
- Input's revision already means this, so it becomes the base revision. The
  other existing revisions keep their narrower meanings.
- A widget that shows others, such as a prompt's input or an explorer's
  tree, counts their changes in its own revision. A reader of any widget's
  revision then needs no knowledge of which widgets hold others.
- A query or a capture changes nothing. List and tree settle their selection
  and scroll in the words that change rows, selection or size.
- A widget that shows borrowed data has one ordinary word that says the data
  changed. Lists gain one, since `LST-RECOUNT` returns early on an equal
  count. Tabs and the status bar take their setters again for changed text.
- The text area gains public words for everything Pad reaches into its fields
  for: saving and restoring its view on a buffer switch, selecting a range,
  undo, redo, placing the cursor, and reading its text, cursor and selection.
  It also paints only the rows its last change touched when nothing else
  changed, as Pad's fast path does today through `TXTA-DRAW-ROWS`, so that
  saving stays in the widget.
- UIDL reads widgets only through their public words. Each widget that UIDL
  mounts gains a word that says whether a widget is a genuine one of its
  kind, for UIDL's checks of mounted widgets, and UIDL reads regions,
  buffers and sizes through the widgets' own words.

**Tests.**

- For every canonical widget that something uses (list, tree, tabs, text
  area, input, prompt, dialog, picture, text grid, field, data graphics,
  explorer, canvas, media and the document view): each public word that
  changes it moves the revision, including a change that reaches a widget it
  holds, and the widget then draws exactly what a fresh widget in the same
  state draws; each query and capture moves nothing.
- A structural test fails when a module outside a widget's file reads or
  writes that widget's fields by offset.

**Done** on 2026-10-25 (73147730 to 944630df). Each word that changes what
one of the fifteen kinds shows moves its revision, and the per-widget test
checks every such word. The text area now judges which rows Pad's typing
changed, and UIDL reads widgets through their public words, which the
structural test enforces. Testing found and removed two kinds of false
change: paints that marked a change, which sent a shown prompt's field
again on every frame, and a focus sync in Pad that redrew its whole editor
on every typed frame. With the shadow check on, Desk with the applications
each slice touched, the typing run and the canonical Desktop journey found
no difference. A typed letter's burst frame took 1.3 million more steps to
build at the end than at the start, 16.69 million against 15.37, most of
it in span-set proofs that split their query because other storage now
lies between the spans they prove; part 2 changed none of them. See the
[evidence](../../local_testing/evidence/frames-follow-change-part2-20261025.md).

## Part 3. Checks run when they can find something — a trade

**Today.** Every check runs at every boundary on every frame. The check
measurement sorts the checks of a typed letter's frame build by when they
can find something new:

- **state and fit,** 0.10 million steps a burst frame: whether a draw, owner
  or acknowledgement is still current, and whether the items fit what the
  terminal accepted. These can find something on every frame.
- **item checks,** 1.74 million: the items a frame sends, checked when a
  capture reads them or the engine admits them. These can find something
  when an item changes.
- **handover proofs,** 2.95 million: headers, and spans proved apart from
  other storage, at every entry, several times a frame. Their answer can
  change only when memory is lent, allocated or grows. Their cost also
  follows memory layout: a proof splits its query wherever other storage
  lies between the spans it proves, and in part 2's typing runs the
  span-set proofs took 0.7 to 2.2 million steps a burst frame as
  allocations moved.
- **repeats,** 5.08 million: checks of data that nothing has written since
  it was last checked, or that the frame has just built from parts it
  checked. These can find only a bug that wrote where it should not.

**Where each check runs**, once this design is done:

| Group | Today | Normal mode | Safe mode | Tests |
| --- | --- | --- | --- | --- |
| State and fit | every frame | every frame | every frame | every frame |
| Item checks | every item, every frame | each changed item, once | every item, every frame | each changed item, and every item through the shadow check |
| Handover proofs | at every entry, several times a frame | when memory is lent, allocated or grows | every frame | as in normal mode, and every frame in the tests of the proofs |
| Repeats | every frame | off | every frame | off, and every frame in the tests of the checks |
| Full rebuild | every frame, with some reuse | never; a full capture at each full refresh | every frame | every frame, beside the change driver |

This part moves the handover proofs and the repeats. The item checks follow
change once part 9 builds only what changed; until then they visit every
item on every frame, because the build does.

The item checks a thin frame keeps are the record and text checks of the
items that changed, about 0.07 million steps for a typed letter's controls
in the measurement, and the captures' checks of the elements that changed.
Text that reaches the wire is still read once for valid UTF-8 and for the
characters the wire refuses.

Input that comes back from the terminal is checked as it is today, in every
mode: the owner, generation and frame a click or key names, and the control
it names in that frame.

**Change.** The repeats go behind a switch, every-frame checks
(`tui/check-mode.f`). It is off, so compositions and tests run in normal
mode, unless something turns it on: a test of the checks it holds, safe
mode, or a diagnostic run (`--every-frame-checks`). The handover proofs run
when storage is lent, allocated or grows, instead of at every entry.
Storage taken from a memory source is no longer proved apart from other
live storage.

**Kind.** A trade, not a removal of repeated work. Normal sessions stop
noticing a bug that writes into the rich path's memory between handovers.
Safe mode keeps those checks, and the tests of them turn them on
(decision 4).

**Effect.** The check measurement's rows put the saving at about 8 million
steps of a typed letter's 16 million. This part needs no change counts, so
it comes straight after part 2.

**Done** on 2026-10-25 (fc62e45f to 5baf027d). The switch is
`tui/check-mode.f`, off unless a test of its checks, safe mode or
`--every-frame-checks` turns it on. The first slice made RUHA's
record and banks one block, so that no other storage can lie between them;
the span-set proofs that memory layout had split fell from 2.15 million
steps a burst frame to 0.55. Eight slices then moved the repeats and the
per-frame handover proofs behind the switch. Each keeps, in both modes, the
state and fit checks, the identity of each record a step reads, the shapes
of the spans its arithmetic uses, the bounds of the writes it makes, and
the engine's admission of each item the frame sends. A typed letter's burst
frame build fell from 16.69 million steps at the end of part 2 to 9.62, and
all its steps from 19.59 million to 11.36. Cheaper frames let the guest
answer every key with a frame of its own, 18 rather than 15, so the burst's
total fell less, from 294 million steps to 205. With every-frame checks on,
the frame build took 15.41 million, about its cost before the switch. The
shadow check found no difference in any run in either mode, and the
canonical Desktop journey passed with it, without it, and with it and
every-frame checks. Checks still take 3.48 million of the frame build: the
item checks, 1.78 million, which follow change once part 9 builds only what
changed; the engine's admission of the shell's batch and the planner's
bounds on its writes, 0.76 million; UIDL-TUI's rechecks of its cached
relations, about 0.2 million, which part 5 replaces; and handover proofs,
0.54 million, most of them the public admissions' and the captures' proofs
of the spans they are given. See the
[evidence](../../local_testing/evidence/frames-follow-change-part3-20261025.md).

## Part 4. Safe mode — safety

**What it does.** Every frame goes through the full path with every check
on, and the full path's result is what the terminal receives. The screen
shows the live state of every element, whether or not anything reported a
change, and every check of the rich path's memory runs on every frame. Until
part 9 builds the two drivers, the full path is today's build with its reuse
shortcuts off, which is what the shadow check already runs beside them.

**What it costs.** About twice normal mode's cost, since it reuses nothing
and runs every check. At the end of the part an isolated character took
41.96 million steps in safe mode against 20.31 in normal mode, more than the
26 million the path took before part 3, against the target of about 2
million for a thin frame.

**How it is turned on** (decision 6):

- a key in Desk's system settings, kept across sessions on a read-only
  volume that nothing inside Desk can change (decision 10);
- a boot option;
- by itself, when the thin path meets an anomaly: a handover proof that
  fails, or, from part 8, a full refresh that finds a missed change. Desk
  then says that it is in safe mode, and records why. A first check that
  refuses outside data, such as a file's broken text, is not an anomaly.

The handover proofs are the snapshot adapter's, that its banks lie apart
from a document's storage and an owner's, when it installs, when its host
starts and when a document attaches; and the screen producer's, the
shell's and the engine's, that a block Desk's memory source hands them as
they grow lies apart from what they hold. One that fails names what it
found damaged. Desk's owner of the rich terminal says in a notice that
safe mode is on and why, once, and says once more the first time a check
names damage while safe mode is on; the guest's diagnostics record the
reason and the first damaged structure. A notice takes room for its parts,
so the names it gives go out whole; when memory cannot hold it, the notice
says a short fixed text that is true without them. Desk without a rich terminal has
no safe mode to speak of, and loads none of it.

**What it cannot do.** Safe mode makes the screen match what the
applications hold. It cannot make an application's own data right, and it
cannot stop a native application that means harm, since such an application
shares Desk's memory.

**Why keep it.** A missed change is silent. The old picture is valid, so
every check passes and nothing looks wrong. Suppose an approval application
shows a payment of 1,200 with an Approve button. An update from the server
changes the held amount to 120,000, through a path that, by a bug, does not
move the list's revision. In normal mode the screen keeps showing 1,200 until
that row changes again or the next refresh, and an approver who clicks
Approve approves 120,000. In safe mode the next frame is built from the held
record, so the screen shows 120,000 before anyone can act on the old figure.
Where a wrong screen costs more than the steps, such as approvals,
operations consoles or audits, safe mode is worth its cost.

A second danger is memory damage. A bug in a native application can
overwrite part of the rich path's memory, such as its record of the frame
the terminal holds, which later frames build on and which tells a click
which control it reached. In normal mode nothing checks that record again,
so the damage can spread into what the screen shows or where a click goes.
In safe mode the rich path's records are checked on every frame and every
frame is rebuilt from the live state. A check that catches the damage names
the damaged structure and refuses what would have been built on it. A frame
whose build finds damage is shown as plain text, and the next draw tries
rich again with every check. When the damage is in the record of the frame
on screen, the DELTA that would start from it is refused, and the frame goes
out whole, built from the live state, which reads nothing from the damaged
record; until then no click is routed through it. Damage to the terminal
engine's own records stops the session, as any broken engine record does,
since nothing can be sent safely without them.

These checks prove each record's structure: its sizes, offsets, spans and
links. Damage that leaves a record well formed but changes what it holds,
such as the text of one run in the record of the frame on screen, passes
them, and a DELTA built on that record could then leave the old text on the
screen. So that record is sealed (decision 9). In safe mode the record of a
frame takes the CRC-64 of what it holds, from the CRC engine, when the
frame is sent, and a DELTA or a click uses the record only while it still
matches. A CRC-64 finds every run of damage up to 64 bits long, and other
damage all but once in about 2^63 times. A record without a seal is not
used either, and nothing is named: one sent before safe mode was on, or
one sealed while the task held the CRC engine for something else. The
next frame then goes out whole.

**Change.** The switch, and the ways to turn it on.

**Effect.** None in normal mode. In safe mode, about today's cost.

**Tests.** A unit test damages a record of the acknowledged frame, and
expects safe mode to catch it on the next frame, refuse the DELTA built on
it, send the frame whole and name the structure, and to route no click
through it.

**Done** on 2026-10-26 (Akashic be9a8c80 to 75a5c9e5, MegaPad e5b4ae34 to
1833d16f). Safe mode is `CHK-SAFE-MODE` in `tui/check-mode.f`, which keeps
the first reason it is given for the session. Desk's system settings ask
for it in `system.toml` on the settings disk, MegaPad's second storage unit,
whose medium is write-protected. KDOS opens that disk's volume read-only,
and Desk mounts its filesystem for one read before it builds its first frame
(`tui/desk-system-settings.f`). MegaPad gained the second controller in the
emulator, the simulator, the BIOS, KDOS and the RTL, and the two
controllers share the disk's one DMA port. `--safe-mode` asks for safe
mode at boot, and a handover proof that fails turns it on by itself. The
rich terminal's owner then says in a warning notice that safe mode is on
and why. In safe mode the five reuse shortcuts are off, every
check runs and names the structure it finds damaged, a damaged build is
shown as plain text, and the bank of the frame on screen is sealed with the
CRC engine's CRC-64. The physical runs found two defects the unit tests
could not: the shell's seals overwrote the extension record its record
embeds, and the settings read left Desk without a current filesystem. Two
more were found on the way: a shell click that had read the wrong bank
since part 3, and a test journey that dropped a key the terminal held back.
The canonical Desktop journey passed with the shadow check, making 4,692
comparisons and finding no difference, without it, and with the settings
asking for safe mode, where it compared nothing, since nothing was reused.
Normal mode costs what it did at part 3's end, a burst frame build of 9.63
million steps. In safe mode an isolated character costs 41.96 million, about
twice normal mode's 20.31, of which the seal takes 2.23 million. See the
[evidence](../../local_testing/evidence/frames-follow-change-part4-20261026.md).

## Part 5. UIDL sees its widgets' changes and counts its own — design, fixes a violation

**Change.**

- Each UIDL element gets a revision. It moves when the element itself
  changes: its attributes (`UTUI-SET-ATTR`, `UTUI-CHECKED!`), its widget
  (`UTUI-WIDGET-SET`), its children, its layout, its visibility and its
  focus, and on the application's `UIDL-DIRTY!`. Marking for repaint alone,
  such as a dirty parent marking its children so they paint over its
  background, does not move it.
- The two writers that set the dirty bit without the hook
  (`_UTUI-DIRTY-CHILDREN`, `UTUI-INVALIDATE`) are paint-only marks and stay
  so; every change goes through the counted path.
- UIDL keeps, for each element that hosts a widget, materialized or mounted,
  the widget revision it last painted. A paint pass paints an element whose
  widget's revision moved, as if it were marked. A widget's change also asks
  for that pass through the hook `UIDL-DIRTY!` uses, so its slot repaints.
- A key a focused widget consumes no longer marks the whole element; the
  widget's own revision and its own partial paint cover it. Pad's reason for
  routing keys around UIDL goes with that.

**Tests.** Changing a mounted widget from outside UIDL's dispatch, from a
callback, a tick or another widget's callback, repaints it with no
application code; a paint-only mark moves no element revision.

**Done** on 2026-10-27 (d852aa27 to 7607b145). Each UIDL element has a
revision, `UIDL-REVISION`: the stamp of its last change, from one count that
every document and context shares, so a revision is never taken twice.
uidl.f counts the changes it makes and UIDL-TUI those it owns;
`UIDL-TOUCH` counts a change, `UIDL-MARK!` only repaints, and `UIDL-DIRTY!`
does both. For each element that hosts a widget, UIDL keeps the widget's
revision as it last painted it. The paint pass paints an element whose
widget moved, with a `<scroll>` around it first, and every revision move asks
for a paint through widget.f's change hook, except under `UTUI-PAINTING`,
which the shell's paints and the rich side's picture claims run under. The
applet host turns a request a child's tick raises into that child's slot. A
key or pointer event a widget consumed and counted marks nothing, and a
clean element first tries its widget's partial draw: canonical kinds
register drawers, and the text area's draws a typed character's row. Three
defects were found on the way: `UIDL-MOVE-ELEM` passed its arguments to the
link the wrong way round; part 4's settings documentation used renderer
words in a neutral document; and until 7607b145 the rich side's picture
claims asked for a paint from their own context, which sent two STARTs for
nothing in the canonical journey. A typed letter costs what it did at part
4's end, a burst frame build of 9.64 million steps, since Pad still bridges
its editor until part 6. The canonical journey passed with the shadow check,
making 4,621 comparisons and finding no difference, and without it, with 37
and 38 STARTs against part 4's 39. The STARTs those runs left out are ones
Desk sends but never shows where Pad opens a document, which go out only
when the key's paint comes before the tick that opens the document; part
6b removes them. Under the same conditions part 4's code and the final code
sent the same 128 presents. The UIDL-TUI rechecks of cached
relations, about 0.2 million steps, stay for part 9, which stops the
captures they run in. See the
[evidence](../../local_testing/evidence/frames-follow-change-part5-20261027.md).

## Part 6. Applications stop bridging change — cleanup

After parts 2 and 5, each application loses the code that only carries
widget changes to UIDL:

- Pad: the paint-time dirty check and row redraw, and the key routing around
  UIDL. Its copied text area offsets went in part 2. Its editor is its own
  composite panel, whose revision does not follow the text area inside it,
  so the panel must count the text area's changes and draw typed rows
  alone, or the text area must be mounted itself, for UIDL to see and
  paint typing.
- File Explorer: its dirty helpers.
- Grid, Sound Lab, Worlds, Observatory, Daybook, the Agent, Library and
  Streams: each invalidate helper shrinks to what the application's own
  state needs.
- Desk's launcher, sandbox and schedule surfaces: their row-count tests and
  refresh flags give way to the list's own word for changed rows, so the
  launcher also shows a change of content at the same count.

Each application is checked with its own tests and Desk with that
application. This part follows part 5 directly, so the design violation is
fixed in full before parts 7 to 10 change the paint pass and the frame
build.

**Done** on 2026-10-27 (2ece3986 to b330a58e). Pad's editor is now the
canonical tab strip and text area, each mounted on its own region of the
editor area, so UIDL lays them out, focuses the text area, gives it its
keys and paints each as it changes, and a typed character redraws its row
through the text area's partial draw. Mounting them was chosen over a panel
that counts its children's changes, which could not draw a typed row alone.
Two general capabilities came with it: an element authored
`focusable=false` takes no focus while a press still reaches its widget,
and `TXTA-ON-CARET!` tells a text area's owner when an event moves its
caret. File Explorer's element helpers and shell calls went, and the eight
panel applets' invalidate helpers kept only the panel's own count, its
rebuilds and its status. Where an applet draws its prompt over the status
bar, the status bar is marked with `UIDL-MARK!` once the prompt closes,
which repaints without counting a change. Desk's launcher, sandbox and
schedule screens tell their lists when rows change, so the launcher now
shows an entry's new state at the same count. A partial drawer declines a
widget that only carries its kind's number, since applets' panels reuse the
media and document numbers. Two calls stay for reasons of their own: the
Agent's after it opens a review dialog from its tick, since opening a
dialog counts no change, and Daybook's instance touches, which drawing no
longer needs but resource references read. A typed letter's Desk painting
fell from 1.04 to 0.80 million steps a frame; its frame build is unchanged,
and Desk's own frame is now most of Desk's painting, which part 9b takes
up. Desk with each applet committed part 5's frames, or differed by timing,
which two pairs of runs comparing the code before and after a slice showed
window by window. The canonical journey passed with the shadow check,
making 4,692 comparisons and finding no difference, and without it, each
run with 39 STARTs, the START never shown at both handoffs to Pad included,
which part 6b removes. See the
[evidence](../../local_testing/evidence/frames-follow-change-part6-20261027.md).

## Part 6b. A document handed to Pad opens before Desk paints — speed-up

**Today.** Daybook's Ctrl+O and File Explorer's open hand a document to Pad
through Desk's intent route. The route runs inside the sending applet's
input handling: it focuses Pad at once and queues the request on Desk's bus,
and Pad's handler opens the document only when Desk's next tick pumps the
bus. The pass that handled the input usually paints first, so Desk builds
Pad focused with its old document and sends it as a START, since a refocused
task cannot go out as a DELTA. By the time the terminal has answered that
START, Desk's tick has opened the document and painted again, and the screen
producer stages a replacement from the newer draw instead of revealing the
first. That first START is built and sent but never shown: in part 5's runs
it cost about 37 million guest steps and 122 KB at the Daybook handoff, and
50 million steps and 166 KB at File Explorer's. Only when Desk's
50-millisecond tick has already fallen due by the time the input's pass
reaches it does the document open first, under one START, so the canonical
journey sends 37 to 39 STARTs as the timing falls.

**Change.** Desk delivers the requests an input queued in the same pass,
before that pass paints. Each pass runs the shell's service step, for work
due now, after input and before the tick and the paint; Desk pumps its bus
there as well as in its tick, so a handoff's request reaches Pad's handler
before the first paint after the input. The route still focuses Pad at once,
and that paint shows Pad focused with the document. Requests queued during a
tick keep the tick's own pump.

**Tests.** A key that queues `resource.open` from Daybook has Pad's handler
run before the pass that handled it paints, and that pass paints once. The
canonical journey then sends one START at each handoff to Pad, whatever the
timing, with its checks of the new tab and its text passing, and Desk with
Daybook and with File Explorer pass.

**Effect.** At each handoff to Pad, one frame build and one START fewer
where the input's paint used to come first: about 37 million guest steps and
122 KB at Daybook's, and 50 million steps and 166 KB at File Explorer's.
Other requests an input queues are delivered before its paint in the same
way. A terminal without the rich path no longer shows the frame in between,
Pad focused with its old document, either.

**Done** on 2026-10-27 (411a8d67). Desk's per-pass service pumps its bus as
well as its tick, and reports work when the pump delivered a request. A
check in Desk's suite has the service deliver a queued request and fails
without the pump. The canonical journey sent 37 STARTs in each of three
runs, with the shadow check, without it and profiled with a pinned hash
seed, where part 6's runs each sent 39. Against part 6's profiled run, 77
of 79 input windows committed the same presents; at the two handoffs the
START never shown is gone, and the frame shown, the same to the byte, is on
screen 0.64 seconds sooner at Daybook's and 0.86 at File Explorer's. The
two windows took 43.7 and 53.9 million guest steps fewer, and the journey
sent 288,150 bytes fewer. In the interval after the key, Desk's service ran
Pad's open handler before the pass painted. Desk with Daybook, the Agent,
File Explorer and Pad passed with the shadow check. See the
[evidence](../../local_testing/evidence/frames-follow-change-part6b-20261027.md).

## Part 7. A repaint fills each cell once — exact speed-up

**Today.**

- When a document repaints, each container element fills its whole
  rectangle with blanks before its children draw (`_UTUI-FILL-BG`,
  `uidl-tui.f:1010`), and each child container fills its own rectangle
  again. Nested containers cover largely the same cells.
- A fill (`DRW-FILL-RECT`, `draw.f:582`) draws its rectangle a row at a time
  through `DRW-HLINE`. Each row takes its own borrow of the screen's back
  plane, and each cell its own store into the plane.
- In File Explorer's item open in part 0, the root, the split, the region,
  the tab set and the scroll area filled for 24.1 million of the painting's
  30.9 million steps; the widgets themselves drew for 6.4 million. Over part
  0's runs, fills took 15 to 455 million steps a run, a third to over half
  of Desk's painting, which outside typing costs about as much as the frame
  build.

**Change.**

- A fill leaves alone every row whose cells, and the residue the draw
  records for them, already hold byte for byte what the fill would write.
  Each row is checked with block compares, and only rows that differ are
  written.
- A fill takes one borrow of the back plane for all its rows.

**Proof.** A row left alone already holds what writing it would store, in
its cells and its residue. The CELL damage plan comes out the same: a row
this fill does not write was either untouched since the last commit, and so
equal to the front, or written earlier in the frame and still marked as
touched. The tests compare the screen, the residue and the damage plan of
whole paints, with and without the check, over seeded documents with nested
containers, styles, wide characters and clips. The shadow check compares
the rich frames.

**Effect.** Most of the repeated fills. This is CELL-side work, done on
every repaint whether the terminal is rich or not, so it helps the
simulator and the chip alike. Parts 2, 5 and 6 cut how often whole
documents repaint; this part cuts what each repaint costs. It comes after
parts 5 and 6 because it changes the same paint pass.

### Then three faults part 6 found

Part 6 found three faults that its own work did not need fixed. They are
fixed at the end of this part, after the fill change, each with its own
tests and Desk runs (decision 12).

- **Opening a dialog asks for no paint.** `_DLG-OPEN` makes a dialog the
  one its application shows, and the host paints it over the application,
  but nothing asks for that paint. A dialog opened from a key shows
  because the host marks the slot of any key an application handled. One
  opened from a tick, a request or a service pass shows only if something
  else in that pass asks for a paint. The Agent works around this with an
  `ASHELL-DIRTY!` after it opens its review dialog from its tick. Inside
  Desk that call marks no slot. The dialog shows only because the runtime
  revision that brought the review also counts a change to the Agent's
  panel in the same tick. **Change:** opening a dialog moves the dialog's
  revision, so it asks for a paint as any widget's change has done since
  part 5, and the Agent's call goes. **Tests:** a dialog an application
  opens from its tick, with nothing else changed, paints in that pass.
- **The Agent's account panel stays on screen under its prompt.** The
  Agent draws its account panel over its body from its paint callback. Its
  own panel draws only its background while the account panel or the run
  settings show. Opening the prompt hides them without counting a change
  to the Agent's panel, so nothing repaints the body. The account panel's
  cells then stay until something else repaints. This was found by reading
  the code, and it predates part 6. **Change:** hiding an overlay that
  shows counts a change to the Agent's panel, since its drawing changes.
  **Tests:** with the account panel or the run settings showing, opening
  the prompt repaints the body.
- **File Explorer sends STARTs the terminal never shows.** In part 6's
  runs Desk with File Explorer sent ten such STARTs, 222,683 bytes, and part
  5's code did the same. They came after one key, three document scrolls
  and two tab switches that show pictures. Each was staged, and a newer
  draw completed before it was revealed. The producer then built and sent
  a START from the newer draw instead (`_RTHP-REVEAL-STALE`).
  **Change:** this part's profiled runs of Desk with File Explorer show
  which draws overtake each START and what work lies behind them. The fix
  removes that cause, as part 6b did for the handoff to Pad. If the cause
  cannot be removed, the choice comes back for a decision. **Tests:** they
  follow the cause; Desk with File Explorer then sends no START the
  terminal never shows.

**Done** on 2026-10-27 (cb62b4a8, 919dcb7d, 41b03497, 76435b62 and
95a4b849). A fill takes one borrow of the back plane for its rectangle. For
a narrow character it checks each row's cells, residue and provenance with
block compares and leaves alone a row that already holds what it would
write. A row that differs is stored whole with block stores when no cell
it replaces is half of a wide pair, and one over half of a pair goes
through `DRW-HLINE`, which repairs the pair. Every row still counts as
touched. The first version, which only left rows alone, made fills a fifth
cheaper at best and Sound Lab's dearer, since the rows a fill must write
are most of its cost: a region repaints over what its widget drew, a root
over the previous frame. With the stores, fills fell by 90 to 95% in Desk
with Pad, Daybook, Sound Lab, Observatory and File Explorer, and Desk's
painting by 56 to 87%; the typing run's fills fell from 29.6 to 2.7
million steps, and a typed letter's Desk painting from 0.92 to 0.79
million. Each pair committed the same presents in every window, except
File Explorer's, whose five differing windows end on the same presents and
differ in frames stepped work overtook. A test compares the fill with the
one it replaced from 96 seeded states and over seeded documents, plane by
plane and flush by flush.

Then the three faults part 6 found. Opening a dialog moves its revision,
so it asks for its paint wherever it opens, and the Agent's call after its
review dialog went. Hiding the Agent's account panel or run settings
counts a change to its panel, so the body repaints under the prompt. File
Explorer's STARTs never shown had three causes. A scroll's detents were
painted one at a time: the shell now paints an input event the terminal
owner gives in steps once it is whole, through a new `held` callback in
the owner interface, so each scroll sends one START, on screen 0.3 to 0.4
seconds sooner, and a text sent as one event paints once. A document's
loading in slices after a tab switch sends a START for each stage the view
shows, and the next stage often overtakes it; those frames stay (decision
13), five to nine a run. A notice's expiry just as the next key arrives is
a race between two changes, which nothing removes. The canonical journey
passed with the shadow check, 4,361 comparisons and no difference, and
without it. Profiled against part 6b's end with a pinned hash seed, it
took 3,479 million steps instead of 3,762: Desk's painting fell from 337
to 126 million and fills from 174 to 12.5 million. Sixty of its 79 windows
committed the same presents; four texts went out in one DELTA instead of
two, and the other differences are the sizes of the disk image's source
files, which differ between commits. See the
[evidence](../../local_testing/evidence/frames-follow-change-part7-20261027.md).

## Part 8. The occasional full refresh — safety

**When.** In normal mode, once input has been quiet for a second, and at
least once every five seconds while a rich screen is shown (decision 7), at
a moment when no paint is pending. It draws nothing (decision 14): a draw
that changed nothing still sends a frame in the ordinary case, a
one-operation revision fence, since the wire forbids an empty DELTA, so a
refresh that drew would send one each time, even when it found nothing. A check
takes a while, and input that came during it is bound to the frame on
screen: the owner reads the terminal again after a check, so that input
reaches the application before anything later in the pass draws.

**What it does.** It captures every visible document in full, as the full
path does, into the snapshot adapter's spare bank, and compares the capture
with the snapshot the screen was built from. Every change counted since
that snapshot has asked for a paint, so with none pending the two agree;
any difference is a missed change. The refresh then records a report that
names the application, the family and the element, with the element's
revision, which did not move, and turns safe mode on (decision 6). The next
frame is built in full from live state and goes out whole, which sends the
change.

**What it bounds.** A missed change in what an application shows stays on
screen for one interval at most, and every such change leaves a report that
points at the code that failed to count it. The producers' reuse of screen
rows builds from the screen's own cells, which the check does not capture
again; the shadow check keeps covering that reuse in tests.

**What it costs.** One full capture of the visible documents per check,
6.2 million steps in the typing run and about 8.0 million in the Desktop
journey, where more documents show, and nothing on the wire unless it finds
a missed change.

**Change.** The check, its timing in the rich terminal's owner, its report,
and a missed change as a reason for safe mode.

**Tests.** A unit test changes a widget's borrowed data without its change
word, and expects the next check to find the change and report it, safe
mode to turn on, and the next capture to hold the change.

**Done** on 2026-10-27 (ab0e4429 and 19b4b765). The check runs as above;
it found no missed change in Desk with any application or in the Desktop
journey, which made 79 or 80 checks a run. Its cost is twice the plan's
estimate: a check is one capture of every visible document, without the
reuse the frame build has. In the typing run the one check added 6.2
million steps to 429.7 million; in the profiled journey 80 checks added
634 million to 3,479 million, while the frame build and every present but
a few cells of File Explorer's size column stayed the same. Desk with
Streams found a fault: a check, about 8 million steps, could be running
when a click arrived, and a tick and paint later in the same pass then drew
a frame in which nothing changed, which sent nothing but made the click
stale, so Streams never got it. The owner now reads the terminal again
after a check, so such input comes before the rest of the pass. That a
draw which changes and sends nothing makes the frame on screen stale for
input stays an open defect, older than this part. The record is
`local_testing/evidence/frames-follow-change-part8-20261027.md`.

## Part 9. One projection, two drivers — repeat, with memory

This is the part that makes the frame follow change. It needs the change
counts of parts 2 and 5. Both drivers use the same capture, check and
lowering code. They differ in which elements they visit and in where their
result goes.

### What a frame build does now

A typed letter's burst frame took 9.63 million steps to build at 4f4c935a,
measured with the typing run at the start of this part. Three layers each
rebuild the whole screen and then compare it with the frame on screen:

- The snapshot adapter captures a document whole, every family of it,
  whenever the document painted, and copies the others: 1.59 million.
- The screen producer copies the snapshot, lowers every root again,
  numbering identities by position (control *i* is the first object plus
  *i*), admits every item, packs a target bank, and joins that bank's
  controls to the acknowledged bank's by their keys, renumbering them to
  the acknowledged identities: 4.22 million.
- Desk's shell copies every one of those items into its regions, plans the
  glyph runs of every region again, copying those of rows no draw changed,
  admits the whole batch again, freezes it into a bank, and compares the
  bank with its acknowledged one: 3.58 million. Its comparison is what goes
  on the wire. The producer's only decides whether the frame can be a DELTA
  and lends the shell its identities.

Block moves cost almost nothing in this profile; the steps go to visiting
every item, to check it, copy it with its pointers rebased, or compare it.
Two more facts shape the change driver. No root can be lowered alone
today: identities, text cursors and claims run across roots, and each lane
checks a root against every claim placed before it. And the counters of
parts 2 and 5 do not yet cover everything a capture reads (below).

### What a root's capture reads

The change driver's unit is a root: the menus of a document, a collection
root (a text area, text grid, tab set or item view), a data-graphics root, a
status field, a field, or the dialog a document shows. Its key is the one
the comparison already joins controls by: the document, source, index,
subkey, lifecycle and scope.

Element revisions come from one count every document shares, so a root
whose element, ancestors and the descendants it reads carry no revision
newer than the frame's has not changed in UIDL. Widgets count their own
changes. A capture also reads what nothing counts yet, and each must be
counted by its owner or compared directly:

- the regions of mounted widgets, which carry no counter;
- which widgets a document mounts, and their keys, which change only when a
  draw observes them;
- data-graphics and field models an application edits in place;
- which prompt is a document's overlay, and the screen's size;
- whether a dialog is shown, and the count of dialog-element changes that
  element dialogs embed, which every document shares;
- Desk's shell model, whose epoch counts paints rather than changes.

### The change driver

- **What changed.** The change driver reads the revisions that parts 2 and
  5 add: each canonical widget's, and each UIDL element's. It compares
  directly what is not counted (above), the shell model included, and reads
  each document's geometry, visibility, focus and occlusion, and the CELL
  rows a draw changed (`ROW-DAMAGE`).
- **What the projection keeps.** For each element that projects, the
  projection keeps the revisions it last projected and the wire items they
  became (decision 8).
- **A frame.** The driver visits only the elements whose revisions moved.
  It captures each into scratch, checks what it captured, lowers it, checks
  that the items fit what the terminal accepted, and compares them with the
  items that element sent before. The items that differ, and their
  operations, go into the pending change set. Residual glyphs are planned
  once, for damaged rows only.
- **One candidate.** Desk's chrome (panes, taskbar bands and status) comes
  from the shell model through the same projection. The shell's second
  candidate, its work space and its frozen banks go. How application items
  are placed in their pane regions within one candidate needs its own look
  (9b).
- **The renderer.** The renderer keeps the acknowledged frame, with its items
  and input targets. The DELTA is the pending change set, so no comparison of
  the whole screen is needed. On ACK the change set is applied to the
  acknowledged frame. When a change cannot go out as a DELTA, for the reasons
  that send a START today (a refocused task, storage growth, moving pictures,
  changed instruments, changed membership), the full driver builds a START.

### The full driver

The full driver visits every element. It captures, checks and lowers each,
builds a complete candidate, and compares it with the acknowledged frame
through today's comparison, which then decides between a DELTA and a START.
STARTs, safe mode and the shadow check use it, and the full refresh uses
its capture (decision 14).

### Slices

Laid out on 2026-10-28, once the snapshot, the producer and the shell had
been read for this part, in the order decision 15 chose: one record of the
frame before the change driver.

- **9a.1. Change detection.** Each snapshot records, for each root, what
  its capture read: the newest revision among the elements it reads, its
  widget's and its model's revisions, and the facts compared directly. The
  producer keeps these facts with each target bank, so the frame on screen
  keeps the facts it was built from, and a pass over the visible documents
  finds the roots that changed since. Nothing acts on the pass's answer
  yet. With the shadow check on, every control, status field or instrument
  the comparison finds changed must belong to a root the pass found
  changed, or the run fails; each frame also counts the roots found changed
  and those whose items changed. The gaps listed above are closed here, so
  the change driver starts from detection the journeys have checked.
  **Done** on 2026-10-28 (cce2ade3). The facts are `tui/uidl-root-facts.f`
  and `RUHA-ROOT-FACTS@`; the judge sits in the comparison. With the shadow
  check on, the typing run, Desk with each of the ten applications and the
  canonical journey passed, and the judge found every changed item's root
  moved: 90 items in the journey, whose comparisons held 2,554 roots of
  which 132 changed. A typed frame changed about two of its 32 roots. Three
  gaps remain: a data-graphics model edited in place, which applications
  rebind instead; Desk's shell model, for 9b; and pictures, which carry no
  facts yet. Normal mode is unchanged. See the
  [evidence](../../local_testing/evidence/frames-follow-change-part9a1-20261028.md).
- **9a.2. A document's families captured into scratch.** The snapshot
  adapter captures chosen families of one shown document into a caller's
  scratch, through the capture words and work spans the snapshot uses, and
  records the facts of the roots it captured, without publishing anything.
  Lowering one root alone comes with the change driver (9a.3), since 9b
  changes where the items go. **Done** on 2026-10-28: `RUHA-CAPTURE-FAMILIES`.
  A family captured into scratch is the snapshot's slice byte for byte, and
  its facts are the facts pass's. Within a family every root is captured;
  capturing one root of several is left for later. Nothing on the frame's
  path calls it yet.
- **9b. One record of the frame.** Desk's chrome comes from the shell model
  through the same projection, as one candidate. The shell's second
  candidate, its work space and its frozen banks go. Before 9b the
  producer planned runs for its own one-region candidate and admitted it,
  and in Desk that candidate was never sent: the shell planned the runs
  again for each region and admitted its batch, which was. Yet about ten
  things in Desk's paths read the producer's runs or admission: the family
  strips, the request for terminal space, the owner's sizing, the
  candidate's currency and identity frontier, the comparison's fence, and
  the next frame's reuse of runs. In three steps, each sending what it sent
  before. **Done** on 2026-10-29 with 9b.3.3e: a typed letter's burst frame
  builds in 7.34 million steps against 9.63 at the start of this part,
  sending the same 18 DELTAs and bytes, and the shell's work space and
  banks are gone; in the canonical journey the producer's two extension
  blocks hold 120,072 bytes each and its scratch block 104,032.
  - **9b.1. One admission and one set of runs.** With the shell installed,
    the producer no longer plans runs for its own candidate or admits it.
    Each reader moves to the batch or to the candidate itself: the request
    for space follows the batch's admission; the fixed check and the
    identity frontier read the candidate; the shell takes the rows to plan
    again and the Z of the candidate's region from the producer; and the
    producer's comparison matches the applications' items without pairing
    runs or needing a fence of its own. The producer plans and admits its
    own candidate only before the owner opens, which that admission sizes,
    and when the shell cannot build its batch: the candidate built alone is
    cut down family by family, as one going out alone is, and offered to
    the shell again, and goes out alone if the shell still cannot build.
    The family strips thus still follow the producer's own admission until
    the producer builds the batch itself (9b.3).
    Estimated saving: about 1.6 million steps of a typed letter's frame.
    **Done** on 2026-10-28 (4cdfcbd3, d423d746, e840181f). The first runs
    found that the producer's admission had also grown the engine's working
    storage, refused a control the shell's DELTA cannot carry, asked the
    terminal for space inside a DELTA, and refused draws while nothing was
    shown; the DELTA path now does the first three itself, and the
    empty-frame state builds alone. A typed letter's burst frame builds in
    7.78 million steps against 9.63, sending the same 18 DELTAs and bytes.
    Desk with each of the ten applications and the canonical journey passed
    with the shadow check. Against the same runs before 9b.1, with the hash
    seed pinned for the two whose frames vary between runs, they sent the
    same presents but for one START that File Explorer overtook before
    showing it, which reads as timing. See the
    [evidence](../../local_testing/evidence/frames-follow-change-part9b1-20261028.md).
  - **9b.2. One bank.** The batch freezes into the producer's bank, beside
    the controls, keys and input targets the producer keeps, and the
    shell's own banks go. The shell's part of the frame, its batch with the
    model copy, taskbar correlations and actions and pane membership a
    click on the chrome reads, goes into one of two extension blocks the
    producer owns, and the pending bank names it; from then on it is
    published, sealed, kept and retired with the bank, so pairing the two
    records, the shell's roles for its banks and its seals go. The blocks
    lie outside the arena, whose layout fixes the banks' size, and grow to
    what a part needs and half again, as the shell's banks did. The shell
    keeps its work space until 9b.3.
    **Done** on 2026-10-28 (9852b10a, ceabef49). The shell freezes its part
    into the extension block the frame on screen does not name, and the
    pending bank names it; the shell's roles, banks, seals and pairing
    checks are gone, and with every check on the bank's seal covers the
    part. A typed letter's frame builds in the same 7.78 million steps and
    sends the same 18 DELTAs and bytes. Desk with each of the ten
    applications and the canonical journey passed with the shadow check,
    sending the presents 9b.1's runs sent. The blocks came to the banks'
    size less the smaller header's share; in File Explorer, Desk's memory
    source held 88 bytes less. The journey in safe mode found that since
    9b.1 the shell had handed the planner an empty glyph plan that still
    named the producer's old banks, which every check refuses, so the shell
    refused each frame of Desk's until the producer had built it alone, and
    Desk stopped a minute in. ceabef49 gives the planner no banks then, and
    the journey passed in safe mode with no damage named. See the
    [evidence](../../local_testing/evidence/frames-follow-change-part9b2-20261028.md).
  - **9b.3. One build.** Desk's batch is built once, from one copy of each
    item: the shell's work space, its second copy of every application
    item and its second comparison of them go. The two number items in
    different orders today: the producer numbers its instruments, statics
    and runs straight after the applications' controls, and the shell,
    whose own controls must follow those, moves the statics and
    instruments up past them as it copies them, while its regions and
    panes are numbered after the producer's instrument regions and
    statics. Building once needs one order, so 9b.3 goes in three steps
    (decision 16), each showing the frames it showed before. **Done** on
    2026-10-29 with 9b.3.3e:
    - **9b.3.1. Numbering in the batch's order.** Once the producer has
      lowered the applications' controls, the shell counts the controls it
      adds after them, the taskbar's, Desk's prompt and the notice, and the
      producer numbers its instruments, statics and runs past them, so
      every item carries the identity the batch sends. The shell stops
      moving identities and numbers its status and panes straight after
      the producer's objects.
      **Done** on 2026-10-28 (5a8a514b). A new extension event, PLAN, comes
      in every build; the planner counts its controls before it numbers
      anything, so the count needs neither outputs nor pane eligibility.
      Statics and instruments carry the identities they carried on the
      wire before; the panes and the shell's runs take smaller ones. A
      typed letter's burst frame builds in 7.82 million steps against 7.78,
      the count's cost, and sends the same 18 DELTAs and bytes; the
      canonical journey passed with the shadow check, sending the same
      presents, and in safe mode.
    - **9b.3.2. The shell builds in the producer's storage.** The shell's
      work space goes, and the shell owns no storage. It builds each
      candidate in a scratch block the producer owns beside its extension
      blocks, which grows from Desk's memory source as they do, and plans
      each region's glyph runs in the producer's glyph banks, which sit
      unused while the shell is installed. The producer forgets its held
      plan once the shell plans there, and the shell no longer hands the
      planner that plan as a reference. A candidate built alone sends the
      runs packed in its bank, which the shell's planning leaves alone.
      The freeze stays until 9b.3.3 builds the batch where it is kept.
      **Done** on 2026-10-28 (038b1dbf). The scratch block and the
      extension blocks grow through one word, and a candidate going out
      alone sends the runs its bank packed. A typed letter's burst frame
      builds in 7.83 million steps against 7.82 and sends the same 18
      DELTAs and bytes. The canonical journey passed with the shadow
      check, 4,111 comparisons without a difference, sending the same
      presents, and in safe mode with no damage named. In that journey
      the scratch block grew to 389,208 bytes, of which a build used at
      most 230,464; the shell's work space had held 4.4 MB on 2026-10-18.
    - **9b.3.3. One copy and one comparison.** The producer's bank keeps
      the one copy of each application item, laid out as the batch needs
      it, and the shell's part keeps Desk's chrome and points at the
      bank's items (decision 17). The producer's comparison of the
      applications' items stays the one comparison of them, and the shell
      compares only its own. In five steps, each showing the frames it
      showed before. **Done** on 2026-10-29 with 9b.3.3e:
      - **9b.3.3a. Real addresses in the bank.** The bank keeps statics'
        text, instruments' units and series' samples as addresses into its
        own copies, as it already keeps controls' text, where it now keeps
        offsets.
        **Done** on 2026-10-29 (6e2829ee). The comparison now compares each
        of those references as its offset into its own bank, and the
        unchanged shortcut's clone moves them with the controls' text. A
        typed letter's burst frame builds in 7.80 million steps against
        7.83 and sends the same 18 DELTAs and bytes; the canonical journey
        passed with the shadow check, 4,111 comparisons without a
        difference, sending the same presents, and in safe mode.
      - **9b.3.3b. Regions in the bank.** The shell writes into the pending
        bank the region its batch gives each application control and
        static, and the producer's comparison and its reuse of menus and
        statics stop requiring the frame on screen's items to lie in the
        producer's own region. A bank the shell's preparation did not
        finish keeps the producer's region.
        **Done** on 2026-10-29 (39729da2). The shell writes the regions once
        its part is frozen and named. The frame build is unchanged at 7.80
        million steps a typed letter; the typing run, made while other work
        loaded the machine, merged two keystrokes into one frame, so its
        burst sent 17 DELTAs. The canonical journey passed with the shadow
        check, 4,111 comparisons without a difference, sending the same
        presents, and in safe mode.
      - **9b.3.3c. The part points at the bank.** The shell's batch takes
        the applications' controls, statics, instruments and series from
        the pending bank, each pane's controls with the span of the bank's
        text they use, instead of copying them, for a START as for a
        DELTA. The freeze copies only the shell's own spans, and the
        part's checks accept application spans in the bank that names the
        part.
        **Done** on 2026-10-29 (fe547a74, 0bf837c1, 024a97e6). A
        document's menu text lies in the bank in its snapshot's record
        order, while the control planner places the menu controls parents
        first, so a family batch now takes its text in any order inside its
        span, and with every-frame checks on it proves that no two texts
        share a byte. Once the batch's spans alternated between the scratch
        block and the bank, proving them apart turned quadratic, so the
        shell's preflight leaves that proof, and the kept range's shape, to
        every-frame checks. A typed letter's burst frame builds in 7.66
        million steps against 7.80 and sends the same 18 DELTAs and bytes.
        The canonical journey passed with the shadow check, 4,111
        comparisons without a difference, sending the same presents, and in
        safe mode with no damage named. In that journey the shell's part
        needs 106,104 bytes against 201,400 and each extension block holds
        152,896 bytes against 236,536; the scratch block grew to 291,888
        bytes, of which a build used at most 167,280, against 389,208 and
        230,464 in 9b.3.2's journey; the memory source holds 264,600 bytes
        less.
      - **9b.3.3d. One comparison.** A DELTA replaces the application items
        the producer's comparison found changed, and compares only the
        shell's own items.
        **Done** on 2026-10-29 (66b1eff6). The shell hands the batch DELTA
        emitter what the producer's comparison found: the controls its
        sealed plan lists, as indexes in each family, and the instruments
        and series as unchanged. The emitter replaces those controls
        without comparing any, and compares the shell's own items and the
        applications' statics; the producer looks for the statics' changes
        in a comparison built for the shell only when the root facts' judge
        needs them. Safe mode takes the plan too, since the plan reuses
        nothing an earlier frame built. A new shadow stage compares every
        item the plan settles. A typed letter's burst frame builds in 7.54
        million steps against 7.66, the shell's emission taking 0.07
        million against 0.19, and sends the same 18 DELTAs and bytes. The
        canonical journey passed with the shadow check, 14,237 comparisons
        without a difference, 10,126 of them the new stage's, sending the
        same presents, and in safe mode with no damage named.
      - **9b.3.3e. The part built where it is kept.** The shell writes its
        part straight into the free extension block, so the freeze goes.
        The model copy, the catalog and its regions, the batch record, each
        family's plan, the shell's own items and text, and the glyph runs
        are taken from that block as the build makes them, and the scratch
        block keeps only work no frame reads afterwards. Two things learn
        their size only as the build ends, and each is written into the
        part once then: the family vector, which the build grows in the
        scratch block family by family, and the planner's correlations,
        actions and membership. A DELTA's build leaves room after a glyph
        family's runs for the tombstones its mapping adds, so the mapping
        writes them in place. A part need not be dense: its check asks that
        each span lie inside the part, or in the bank that names it, apart
        from every other. The family clone goes.
        **Done** on 2026-10-29 (a1609c80). A build that cannot finish leaves
        bytes in the free block, which no bank names, so only the part of
        the frame on screen must stay as it was. A typed letter's burst
        frame builds in 7.34 million steps against 7.54, the part's finish
        costing nothing the profile shows where the freeze took 0.20
        million, and sends the same 18 DELTAs and bytes. The canonical
        journey passed with the shadow check, 14,217 comparisons without a
        difference, sending the same presents, and in safe mode with no
        damage named. In that journey the part still needs 106,104 bytes;
        each extension block holds 120,072 bytes against 152,896, and the
        scratch block grew to 104,032 bytes, of which a build used at most
        70,016, against 291,888 and 167,280; the memory source holds 253,504
        bytes less.
- **9a.3. The change driver.** When only roots' contents changed, and
  nothing about the documents' places or the shell model did, the driver
  captures and lowers the changed roots into scratch, takes each item's
  identity from the frame on screen, checks the changed items, plans glyph
  runs for the damaged rows once, and sends the changes as the DELTA. The
  pending record is a copy of the acknowledged one with the changes written
  in, so the next frame and every click read it as they read a built one.
  Any other frame goes to the full driver.
  Read on 2026-10-29, once 9b was done, the three layers set what the
  driver has to work with. A typed letter's frame of 7.34 million steps
  spends 1.60 million on the snapshot, mostly in capturing the painted
  document again, 2.33 million in the producer's lowering, packing and
  comparison, and 3.09 million in Desk's shell, 1.78 million of it in
  admitting its whole batch again and 0.98 million in glyph runs. Root
  facts come only from a published snapshot, and a family's capture visits
  its whole document. Identities are positional, one text cursor runs
  across roots, and every lane checks a root against the claims placed
  before it, so a changed root can be lowered alone only where its control
  count, claim and family presence stay those of the frame on screen. A
  copied record must keep each family's text dense and its bank's layout
  exact, so a text that changes length moves what follows it. A part that
  went out as a DELTA no longer satisfies the batch admission's order of
  identities, so a copied part is checked item by item where it changed.
  And the producer marks the menu rows of the frame on screen damaged on
  every frame, so every pane with a menubar plans glyph runs again.
  The driver builds on what the frame on screen keeps, so safe mode, which
  reuses nothing an earlier frame built, always takes the full driver, and
  with the shadow check on both drivers run and the records they build are
  compared. In three steps, each sending what it sent before, the layer
  that costs most first:
  - **9a.3a. Desk's part follows change.** When the shell model equals the
    acknowledged one but for the fields a DELTA may change, and the
    producer's comparison makes the frame a DELTA, the shell copies its
    part from the frame on screen instead of building it. The copy keeps
    every family of the shell's own that did not change, points the
    applications' families at the pending bank's records, builds again only
    the prompt, notice or status whose model bytes changed, and plans glyph
    runs again only in regions with damaged rows; the producer marks a menu
    row damaged only where the menus' claims changed. The shell checks
    what it built again, item by item and family by family, where today it
    admits the whole batch, and the emitter is told which of the shell's
    own items changed, as it is told the applications' controls. A shadow
    stage builds the part in full as well and compares the two batches.
    Two of its pieces are **done** (2026-10-29). A DELTA's batch is
    admitted again only with every-frame checks on (51ffe491), since its
    emission sends only the items that differ from the frame on screen and
    the engine checks each in full as it is sent: a typed letter's frame
    built in 5.34 million steps against 7.34. Each bank now keeps the
    rectangle of every claim, the menus' first, so a menu's rows are
    planned again only where a menu's claim changed (029f9109). Measured
    beside a second run of 51ffe491, which built in 5.55 million, the frame
    builds in 5.18 million and the shell's glyph plans take 0.35 million
    against 0.71; runs of one commit differ by about 0.2 million, so steps
    are compared in pairs run together. Each step sent the same 18 DELTAs
    and bytes, and the canonical journey passed after each with the shadow
    check, 14,193 comparisons without a difference, sending the same
    presents, and in safe mode. The copy of the part waits. The shell's
    DELTA now costs 1.07 million, 0.35 million of it planning the rows
    that changed, which the copy plans too, while the producer's lowering,
    packing and comparison cost 2.32 million and the snapshot 1.61. By the
    rule above, 9a.3b comes next, and the copy returns when the shell's
    layer again costs most.
    Read once 9a.3c.2 was done: the shell's layer, 0.94 million steps of a
    typed letter's 2.81, costs as much as the snapshot again. Of it, 0.34
    million plan glyph runs again on the rows marked damaged and 0.22
    million copy the runs of every other row from the frame on screen,
    though a typed letter changes no glyph run at all: the rows its CELL
    paint changed lie under the text area's and the status field's claims,
    and a residual plan reads BACK only in cells no claim covers, the
    preserved residue under a menu's claim, whose changes the projection
    damage marks, and nothing under any other claim. So the third piece:
    a row the CELL paint changed is marked damaged only where a cell no
    claim of the candidate covers differs from the frame on screen, which
    a comparison of those cells shows. Where the candidate's claims differ
    from the acknowledged ones, every row a claim of either covers is
    marked as before. The shadow check's glyph stages compare the plans
    with plans built whole. The runs read the residue only under the
    menus' claims, so a row whose residue changed is marked only where a
    menu's claim covers it. **Done** on 2026-10-30 (f9f7386c, 801f46cb).
    A changed row finds its changed span by halving, and one claim
    covering it settles the row; the first version swept each row's
    unclaimed spans against every claim and cost 0.13 million. A typed
    letter's frame builds in 2.49 million steps against 2.81 for ca6decf5,
    each run apart; the shell's batch takes 0.64 million against 0.94, its
    glyph work 0.33 million, most of it copying the runs of the rows on
    screen, and the producer's marking 0.02 million. It sends the same 18
    DELTAs and bytes. With the shadow check, the typing run made 3,771
    comparisons without a difference and the canonical journey 14,491,
    1,380 of them the shell's glyph stage's, sending the same presents;
    the journey passed in safe mode.
    Read once the third piece was done: of the shell's 0.64 million steps,
    its glyph work takes 0.33 million, 0.19 million of it copying the runs
    of the frame on screen one at a time, about 375 steps for each of
    Desk's 506, though in a typed letter's frame no row is damaged. A region
    none of whose rows is damaged keeps every run of the family on screen.
    Copied row by row they all come, in their order, and their text comes
    whole at the same offsets, since every family lays its text down in run
    order from its start, each reference following the one before, as the
    batch check requires. So the fourth piece: such a region copies the
    runs, their references and the text each in one block, and numbers the
    runs as a copy row by row numbers them. The shadow check's glyph stage
    compares each such region with its whole plan, as it compares a region
    copied row by row. **Done** on 2026-10-30 (3cf5ff42). A typed letter's
    frame builds in 2.27 million steps against 2.49 for 801f46cb, each run
    apart; the shell's batch takes 0.39 million against 0.64, its glyph
    work 0.09 million against 0.33. It sends the same 18 DELTAs and bytes.
    With the shadow check, the typing run made 3,521 comparisons without a
    difference, 364 of them the shell's glyph stage's, and the canonical
    journey 14,491, 1,380 of them the glyph stage's, keeping 250 regions
    whole and sending the same presents; the journey passed in safe mode.
    The snapshot, at 0.91 million, again costs most, then the producer's
    candidate and copy at 0.65 million. Of the shell's 0.39 million, 0.20
    million plans the shell model again, which the copy of the part would
    take from the frame on screen.
  - **9a.3b. The producer follows change.** The producer keeps each bank's
    root facts in normal mode too. When the facts show that only some
    roots' contents moved, with every document in its place, the same roots
    and families and unchanged claims, it lowers only the moved roots, takes
    their identities from the bank on screen, writes their items into a
    copy of that bank, moving what follows a text that changed length, and
    seals the plan from the items that differ. Its full lowering, packing
    and comparison go for such frames. A shadow stage builds the bank in
    full as well and compares the two byte for byte.
    Read on 2026-10-29, once 9a.3a's first two pieces were done. Of a typed
    letter's 2.32 million steps in the producer, the comparison takes 1.03
    million: 0.33 million sorting the two banks' controls by identity and
    joining them, 0.35 million checking every control against its partner,
    and 0.10 million moving the pending bank to the identities, regions
    and content revisions on screen. Packing takes 0.27 million, and
    lowering 1.02 million: 0.49 million packing collections' content, 0.40
    million of it the text areas', and 0.17 million the status fields. The
    root facts of a typed frame's 32 roots cost 0.10 million, and about two
    roots move: the text area and the status field. In steps, each sending
    what it sent before. **Done** on 2026-10-29 with 9a.3b.3b: a typed
    letter's frame builds in 3.33 million steps against 5.18 when 9a.3b
    began, the producer's candidate and bank taking 0.59 million against
    2.32.
    - **9a.3b.1. The comparison follows the facts.** The producer keeps
      each bank's root facts in normal mode too, in storage it grows from
      its memory source. When the bank on screen kept the facts its own
      comparison proved, and the candidate's controls carry the identities
      of that bank's controls in the same places, each control takes the
      identity of the control in its place, as sorting and joining the two
      banks would give, and the pending bank keeps the sorted index of the
      bank on screen. Only the controls of roots whose facts moved are
      checked against their partners, since the controls of a root whose
      facts did not move are those on screen. The bank is still packed from the
      candidate and moved to the identities, regions and revisions on
      screen as before. Safe mode and every other frame take the full
      comparison, and with the shadow check on both run, on copies of one
      packed bank, and must give the same bank byte for byte and the same
      plan. **Done** on 2026-10-29 (0c89280e, ddd92813). A menu's
      correlations keep their source order while its controls lie in graph
      order, so the pairing compares correlations place by place and takes
      each one's control place on screen from the kept index. A typed
      letter's frame builds in 4.72 million steps against 5.18 for
      029f9109, run beside it, the comparison in 0.47 million against
      1.03, and it sends the same 18 DELTAs and bytes. The canonical
      journey passed with the shadow check, 14,368 comparisons without a
      difference, 175 of them the comparison stage's: 35 comparisons
      followed the facts and checked 189 controls between them. It sent the
      same presents and bytes, and passed in safe mode. The root facts
      blocks hold 14,592 bytes of the memory source in that journey.
    - **9a.3b.2. The bank is a copy.** Read once 9a.3b.1 was done: a
      typed letter's packing, 0.30 million steps, most of it finding the
      input targets again, and what remains of the comparison, 0.47 million
      in passes over every control, now cost more than lowering the roots
      whose facts did not move. When a comparison would follow the facts
      and each moved root's controls keep their count, places, identities
      and targets, the pending bank is a copy of the bank on screen with
      the moved roots' items written in from the candidate, each in the
      identity and region of the item it replaces, every text after one
      that changed length moved, and each input target given the revision
      the full path gives it. The candidate is still lowered whole, so the
      shell reads what it reads today; its packing and comparison go for
      such frames. With the shadow check on, the full packing and
      comparison run first, and the copy must equal their bank byte for
      byte and their plan. **Done** on 2026-10-29 (95f0bba7). The copy
      takes collections and status fields that moved, with each moved
      collection a text root; a field's input target keeps the revision its
      content carries. A typed letter's frame builds in 4.19 million steps
      against 4.72 for ddd92813, run beside it, the copy taking 0.23
      million where packing and comparing took 0.77, and it sends the same
      18 DELTAs and bytes. The canonical journey passed with the shadow
      check, 14,478 comparisons without a difference, 110 of them the copy
      stage's from 22 copies, each writing one moved control; it sent the
      same presents, and passed in safe mode.
    - **9a.3b.3. Only the moved roots are lowered.** A root whose facts did
      not move keeps the items of the bank on screen, and only the moved
      roots are lowered from the snapshot. The claims and counts the shell
      reads come from the bank on screen, which then keeps its claims whole
      rather than their rectangles alone. A shadow stage lowers the
      candidate whole as well and compares the two banks.
      Read once 9a.3b.2 was done. Of a typed letter's 1.09 million steps in
      the candidate, the text area's content takes 0.35 million. Most of
      the rest goes to roots whose facts did not move: 0.16 million to the
      status fields' lane, most of it checking each field against every
      claim placed before it, 0.11 million to the item views' content and
      0.16 million to the menus, their claims and the fields; the root facts
      take 0.10 million and the pictures 0.08. Everything after the
      lowering reads the candidate: the shell takes its claims, counts and
      plans, the candidate's checks prove its numbering and where each
      lane's text and claims begin, and the copy packs it. So the candidate
      itself is taken from the bank on screen, each item numbered and
      stamped as a full lowering numbers and stamps it, and the moved roots
      are lowered into it in place. In two steps, each sending what it sent
      before. **Done** on 2026-10-29 with 9a.3b.3b:
      - **9a.3b.3a. The bank keeps whole claims.** Each bank keeps every
        claim whole, the menus' first, where it kept their rectangles. It
        also records where its fields' and dialogs' text and claims began,
        where its claims before the instruments and before the status fields
        ended, and the features the terminal had negotiated. The rows
        planned again are still found from the claims' rectangles.
        **Done** on 2026-10-29 (9bb1785b). The bank header grows to 448
        bytes, and each control, instrument and status field reserves an
        80-byte claim where it reserved a 32-byte rectangle, so the
        canonical journey's arena holds 162,736 bytes more. The journey
        passed with the shadow check, 14,478 comparisons without a
        difference, sending the same presents, and in safe mode.
      - **9a.3b.3b. The candidate from the bank on screen.** The candidate
        is unpacked from the bank on screen when a comparison would follow
        the facts, only text roots and status fields moved, every document
        lies where it lay, the bank was built under the same features and
        surface, and it holds no instruments, series or pictures. The unpack
        takes the bank's controls, correlations, text, status fields and
        claims, with their counts and where each lane began. Each moved root
        is then lowered alone into its place, its content packed where the
        old lay and the text after it moved. It must keep its kind,
        visibility, rectangle, depth and identity, so that its claim, and
        every check of a later root against the claims before it, stay what
        they were on screen; otherwise the candidate is lowered in full. The
        copy then builds the pending bank as before. With the shadow check
        on, the candidate is lowered in full as well, and the two
        candidates must be the same byte for byte.
        **Done** on 2026-10-29 (f8b1e5bf, 552660a5, da32dc95). Since a
        menu's correlations keep their source order while its controls lie
        in graph order, the unpack renumbers each correlation by the
        identity of the control it names. A typed letter's frame builds in
        3.33 million steps against 4.19 for 9bb1785b, run beside it, the
        candidate taking 0.40 million where the full lowering took 1.09,
        and it sends the same 18 DELTAs and bytes. With the shadow check,
        the typing run made 3,771 comparisons without a difference, 182 of
        them the new stage's, from 14 candidates taken from the bank. The
        canonical journey passed with the shadow check, 14,491 comparisons
        without a difference, sending the same presents, and in safe mode.
        Only one of its frames took its candidate from the bank: from
        Sound Lab's first frame on, 55 of the journey's 65 checked
        frames, the bank on screen holds instruments, which the unpack
        leaves to the full lowering.
    Other kinds of root, such as menus, tab sets and dialogs, take the copy
    once an ordinary use needs it; until then a frame that moves one takes
    the full driver.
  - **9a.3c. Capture follows change.** A document that painted is captured
    only where it changed: a family whose roots did not change keeps the
    slices of its last capture, and a pass over the whole document is made
    once rather than by each family in turn. A shadow stage captures the
    document whole as well and compares the slices.
    Read once 9a.3b was done. Of a typed letter's 3.33 million steps, the
    snapshot takes 1.56 million, the most of any layer; Desk's shell takes
    0.92 million and the producer's candidate and bank 0.59 million. Nearly
    all of the snapshot, 1.51 million, captures the one document that
    painted, Pad's: 0.46 million for its collections, 0.39 million its
    menus, 0.36 million its status fields, 0.17 million its dialogs, though
    it shows none, 0.08 million its fields and 0.03 million its data
    graphics. Only a collection and a status field changed. Building the
    snapshot around the capture costs about 0.1 million, so capturing into
    scratch without it, as this step first planned, would save little on
    its own; that moves to 9a.4, where it lets RUHA's banks go. Much of the
    capture is passes over the whole document that one family makes after
    another: the menus, the collections and the dialogs each walk the
    resolved tree, about 0.15 million a walk, and the status fields resolve
    every element, 0.18 million, to find their few labels. In steps, each
    sending what it sent before:
    - **9a.3c.1. Two families resolve only their own elements.** The
      status fields test each element's shape first and resolve only their
      labels. The dialogs, which show at most one dialog element, take it
      from a pass over the dialog elements alone, each resolved from itself
      to the root as the tree walk would resolve it, where they walked the
      whole tree. Each family's capture reads only its own elements and
      their ancestors, so resolving every other element added nothing to
      it. **Done** on 2026-10-29 (49215a25, ca206b79). The dialogs find
      their element through a new pass of UIDL-TUI's over the elements of
      one type, `UTUI-RESOLVED-TYPE-EACH`. A typed letter's status fields
      take 0.17 million steps against 0.36 and its dialogs 0.01 million
      against 0.15, so the snapshot takes 1.29 million against 1.61. The
      frame builds in 3.17 million steps against 3.48 for da32dc95, each
      run apart, and sends the same 18 DELTAs and bytes. The canonical
      journey passed after each piece with the shadow check, 14,491
      comparisons without a difference, sending the same presents, and in
      safe mode.
    - **9a.3c.2. The menus keep their slice.** Read once 9a.3c.1 was done:
      the menus and the collections still walk the resolved tree, 0.52
      million steps between them, of which their visitors take 0.25
      million, so one walk for both would save about 0.13 million, while a
      typed letter's menus, 0.39 million, do not change at all. Their
      capture reads only element revisions' worth of state: UIDL and
      UIDL-TUI count every change to the menus' texts, structure, layout,
      visibility, focus and opening on the elements they touch, as the
      menus' root facts already rely on, and the revisions come from one
      count that every document shares and nothing resets. So a painted
      document's menus take the slice of the snapshot before when that
      slice was captured, or so kept, at a count no element it records,
      nor any ancestor of one, nor any child of one of its menus, has
      passed since, and every menubar the document holds has a record. A
      row comes or goes only among a menu's children, and a menubar can
      appear anywhere. The check reads those revisions and the element
      types, and the count is kept with the generation of the snapshot
      whose slice it describes. Safe mode and the shadow check's full
      capture capture the menus as before, and the shadow check compares
      the two snapshots. **Done** on 2026-10-30 (ca6decf5). The check is
      `URF-MENUS-SINCE?`, which costs less than the profile shows. A typed
      letter's frame no longer captures its menus, so the snapshot takes
      0.91 million steps against 1.29; the frame builds in 2.81 million
      against 3.17 for ca206b79, each run apart, and sends the same 18
      DELTAs and bytes. With the shadow check, the typing run made 3,771
      comparisons without a difference, and the canonical journey 14,491,
      1,176 of them the snapshot stage's, keeping the menus 64 times and
      sending the same presents; the journey passed in safe mode. Desk's
      shell, at 0.94 million, now costs as much as the snapshot.
    - **9a.3c.3. The relations are checked once a capture.** Read once
      9a.3c.2 and 9a.3a's fourth piece were done: of a typed letter's 2.27
      million steps the snapshot takes 0.91 million, and 0.30 million of
      that checks the document's relations, the records that mount widgets
      on its elements. Each family's capture, and each proof that a
      family's storage lies apart from the document's, first checks every
      relation by a pass over the whole element pool, 0.24 million steps in
      all, and the collections' pass checks each relation again as it
      reaches it, 0.06 million. The proofs take 0.10 million beside the
      checks they make. The families a typed letter does not change, the
      fields, the data graphics and the dialogs, cost 0.13 million between
      them, nearly all of it these checks and proofs, so keeping their
      slices would save little that checking once does not. Between the
      families' passes nothing runs but the captures, which call no
      application code and write only RUHA's banks and work spans, each
      proved apart from UIDL's storage, so nothing the check reads changes
      between them. So a painted document's capture checks its relations
      once, under UIDL-TUI's guard, and its families' passes find them
      checked. Every-frame checks, the shadow check's full capture, the
      full refresh and safe mode check them in every pass, and the shadow
      check compares the two captures. **Done** on 2026-10-30 (1be26e64).
      UIDL-TUI's `UTUI-HOLD` runs the families' captures under its guard
      with the relations checked once. A typed letter's frame builds in
      2.02 million steps against 2.27 for 8a55bbb5, each run apart; the
      snapshot takes 0.66 million against 0.91, and its relation checks
      too few steps for the profile to show. It sends the same 18 DELTAs
      and bytes. With the shadow check, the typing run made 3,521
      comparisons without a difference, 210 of them the snapshot stage's,
      and the canonical journey 14,491, 1,176 of them the snapshot
      stage's, sending the same presents; the journey passed in safe mode.
      The snapshot and the producer's candidate and copy now cost about
      the same, 0.66 and 0.65 million. A family whose roots did not change
      keeps its slice, and the menus and the collections share one walk
      when both are captured, once an ordinary frame needs it; the other
      families' roots read widget and model revisions, which count apart
      from the elements' count, so keeping their slices needs each root's
      facts from its last capture.
- **9a.4. RUHA's storage grows to need.** Read once 9a.3 was done: Desk
  carves RUHA's storage as it loads, 20.0 million bytes in one block. The
  two snapshot banks take 17.5 million of it, each family's span sized for
  every document at every UIDL limit. The work spans take 2.5 million, the
  collections' work sized for every collection descriptor a bank could
  hold. The journeys' snapshots used 12 to 40 KiB (part 0). This step was
  first to drop the snapshot and capture into scratch. But most frames
  still go through the full lowering, which lowers every document's
  capture: in the canonical journey, 55 of the 65 checked frames hold
  instruments, which keep them off the change driver. Without the snapshot
  the full driver would capture every visible document again, and a
  capture of every visible document cost 6.2 million steps in the typing
  run and about 8 million in the journey (part 8). So the snapshot stays
  the record of the captures the frame on screen was built from, which a
  clean document's next snapshot copies, and its fixed storage goes. RUHA
  takes Desk's memory source and keeps both banks and its work spans in
  one block of its own, each span with a capacity of its own, and Desk
  carves only RUHA's record and its document records. A build that runs
  short in a family is made again once that family's spans have doubled,
  with the work spans their capacities require, so a document falls back
  only when the memory source refuses. Growing copies the snapshot on
  screen into the new block and moves its spans there, so it stays
  readable, and the new block is proved apart from other storage as the
  producer's blocks are. Every family keeps storage, so the families a
  caller could leave without banks go, and so does 9a.2's capture into
  scratch, which nothing on the frame's path calls. The shadow check's full
  capture and the full refresh grow the same way. It sends what it sent
  before. **Done** on 2026-10-30 (53ab9ef7, 689c3793, 64aa38fb). Desk's
  storage at load falls by 20,044,256 bytes, and its setup takes 114,240
  bytes from its memory source for RUHA's first block, which its uninstall
  gives back. In the canonical journey the block grew 16 times, to 702,632
  bytes, and the last snapshot used 107,042 of them for six documents. A
  growth doubles the short families' spans, since a capture answers
  CAPACITY without saying how much it needs, and builds the draw again,
  reusing each clean document's slices. The builders of the collection and
  data-graphics captures lie in the block too, beside the spans each
  capture proves with its builder, so each proof stays one query: with the
  builders still in RUHA's record, the snapshot's span-set proofs rose from
  0.05 to 0.18 million steps a typed letter. A typed letter's frame builds
  in 2.02 million steps, the snapshot in 0.66, as at e5908dc7, sending the
  same 18 DELTAs and bytes. With the shadow check the typing run made 3,271
  comparisons and the canonical journey 14,491, 1,176 of them the snapshot
  stage's, without a difference; the journey committed 49 DELTAs, 37
  STARTs, 36 CONTINUEs and one NONE, as at 9a.1, and passed in safe mode.
- **9c. The rest of the DELTA.** The other changes the terminal accepts in
  a DELTA go through the change driver as well, such as controls that come
  or go within what a DELTA may carry. The whole-screen comparison remains
  for the full driver alone.
  Read once 9a.4 was done, in a plain canonical journey made with a copy of
  the producer that counted why the change driver's two steps passed over
  each frame. The candidate was taken from the bank on screen in one frame
  of 86, and the bank on screen was copied in 22 frames of 67. The rest
  went to the full driver because:
  - the frame on screen had gone out as a START, whose bank keeps no root
    facts: 35 candidates and 25 copies;
  - the bank on screen held instruments or series, which the candidate
    from the bank leaves to the full lowering: 41 candidates;
  - a root of a family other than the collections and the status fields
    moved, a menu, tab set, dialog, field or data graphic: 2 candidates and
    10 copies;
  - controls came or went: 4 copies;
  - and for 13 frames, a bank on screen that was not this screen's, a
    document that moved, or pairing that failed.
  9c takes them in this order, each piece sending what it sent before:
  - **9c.0.** The producer counts why each step of the change driver passes
    over a frame, as it counts why a DELTA is refused, and the acceptance
    tool records the counts.
  - **9c.1. Every bank keeps its facts.** A START's bank keeps the root
    facts and the pairing index of its controls, as a DELTA's bank does, so
    the frame after a START can take the change driver. **Done** on
    2026-10-30 (b87932c1 counts, a98d543c facts). In the canonical journey
    with the shadow check, a bank on screen without facts now turns away 1
    candidate and 1 copy, against 35 and 25; the copy is taken 26 times
    against 22, and the candidate from the bank twice. Those frames now stop
    at the later checks: instruments or series turn away 70 candidates, a
    moved root of another family 17 copies and 3 candidates, and a changed
    control count 12 copies. The journey made 14,589 comparisons without a
    difference and sent the same presents, and passed in safe mode; the
    typing run made 4,771, against 3,271, and a typed letter still builds
    in 2.02 million steps.
  - **9c.2. Controls that come or go.** A frame in which an application's
    controls came or went goes out as a DELTA that defines the new controls
    and drops the gone ones, where it went out as a START. RETAINED-1
    carries CONTROL_DEFINE, CONTROL_DROP, REGION_DEFINE and REGION_DROP in
    a DELTA, and the terminal applies them, but the producers sent none of
    them in one: the comparison refused a control that went, a frame built
    for Desk's shell refused a new control, fields and dialogs had to keep
    their counts, and Desk's shell required a DELTA to keep its catalog,
    its families and each family's count. The copy of the bank on screen,
    which pairs controls by place, turned these frames away first (code 6)
    and the comparison then refused them, so teaching the copy alone would
    have taken none of them.
    Read in a plain canonical journey made with a copy of the producer that
    recorded each refused comparison's controls by kind: of 18 refusals, 12
    were refused only because controls came or went. An application's
    prompt opened in 4 and closed in 3, a dialog with its two buttons
    opened in 1 and closed in 1, an item view went in 2 and a tab came in
    1. With dialogs negotiated, the prompt or dialog an application opens
    lies in a modal region over its pane, so 9 of the 12 also bring or
    remove that region. The other 6 refusals keep their STARTs: the frame
    on screen was the first after its storage grew (2), its instruments
    changed (1), or its statics changed (3).
    - **9c.2a. Within the regions on screen.** When the counts differ the
      comparison pairs the controls by identity, plans each control that
      went as a drop and each new one as a definition, whose identity lies
      above the frame on screen's, and does so for a frame built for
      Desk's shell too. Desk's shell gives each application control the
      identity the comparison gave it, and a family of application
      controls may gain or lose controls: the family emitter defines,
      replaces and drops them by identity. The producer's own DELTA drops
      as well. The APT-1 engine, whose control drop answered UNSUPPORTED,
      captures each drop as it captures a replacement, staging the
      resulting targets, and takes the control out of its ledger when the
      terminal accepts the transaction. The root facts' judge holds each
      control that went to a root that went or moved. This takes the item
      views going and the tab coming, 3 frames. **Done** on 2026-10-30
      (e4ad55fc comparison, shell and family emitter; 8ff2cf07 engine
      drops). In the canonical journey with the shadow check the 3 frames
      go out as DELTAs, with 2 drops and 1 definition: 52 DELTAs and 34
      STARTs, against 49 and 37 before 9c.2a. The journey made 25,285
      comparisons without a difference, and passed in safe mode with 52
      DELTAs and 35 STARTs. A typed letter builds in 1.92 million steps,
      and the typing run with the shadow check made 7,227 comparisons
      without a difference.
    - **9c.2b. Overlays that open or close.** Fields and dialogs may come
      and go in the comparison. Desk's shell keeps the identity of each
      region the frame on screen has by its part in the screen, gives a
      new modal region an identity above the frontier, and defines that
      region with its controls; a modal region that went is dropped after
      its controls. The shell's modal regions come last in its catalog,
      and the overlay panes' screens, Desk's prompt and the notice each
      take a z of their own above them, so stacking no longer rests on
      region identities and the other regions keep theirs. In a DELTA a
      modal region keeps the identity of the one over the same pane,
      found by its clip. The family emitter turns the difference between
      the two catalogs into region drops and definitions, after the
      controls that went and before those defined, once it has proved
      that every family pairing in place keeps its region. The engine
      gains REGION-DROP, which the terminal already applies, and a DELTA's
      definitions may name a region the same DELTA defines. This takes the
      9 frames of prompts and dialogs. **Done** on 2026-10-31 (ac1e73f1
      engine region drops; 0384f5e7 comparison, shell and family emitter;
      52e39747 and 5156bd47 two faults the slice exposed). In the
      canonical journey with the shadow check the 9 frames go out as
      DELTAs: 61 DELTAs and 25 STARTs, against 52 and 34 before 9c.2b,
      with 8 control drops and 10 definitions, against 2 and 1. The
      journey made 29,163 comparisons without a difference, and passed in
      safe mode with 61 DELTAs and 26 STARTs. A typed letter builds in
      2.05 million steps, and 9c.2a's code, measured again in the same
      session, in 2.03 million. The profile records one call chain every
      65,536 steps, so a burst frame's figure carries about four percent,
      and 9c.2a's 1.92 million was a low reading. The typing run with the
      shadow check made 7,227 comparisons without a difference.
    - **9c.2c. The copy pairs by identity.** The two snapshots' root facts
      pair their roots by identity, so a root may come or go; a root both
      hold moved when its facts did or its family's part came or went with
      the bank. When the roots or the number of controls differ, the copy
      of the bank on screen joins its controls by identity, as the
      comparison does, and the facts decide each pairing: a control of a
      root that came is defined under its fresh identity, a control of a
      root that went is dropped, a control of an unmoved root both hold
      keeps its partner's identity unchecked, and a moved root's controls
      are text roots checked against their partners. The input targets
      follow the pending controls in the pack's order, a paired control
      taking its partner's on screen and a new one the target the pack's
      own words build for it, so these frames skip the target pack (decision
      19); the sections are packed once for the join and again past the
      targets counted. The shadow check compares the copy's bank, plan and
      kept facts with the full comparison's. A throwaway diagnostic in a
      plain canonical journey found that 10 of the 12 frames whose control
      count changed would follow the facts with roots paired by identity;
      the other 2 moved a data-graphics root. **Done** on 2026-10-31
      (2b41d953 the copy by identity; 3c9e1119 the facts' order proved
      once). In the canonical journey with the shadow check the copy took
      34 frames, against 26, 8 of them by identity, of the 10 the
      diagnostic expected; its pairing turned away 11, against 5. The
      journey sent the same
      presents, 61 DELTAs and 25 STARTs, made 29,211 comparisons without a
      difference, 204 of them of a copy, and passed in safe mode with 61
      DELTAs and 26 STARTs. A typed letter builds in 2.05 million steps,
      and the typing run with the shadow check made 7,651 comparisons
      without a difference.
  - **9c.4. Instruments and series.** The candidate from the bank carries
    the instruments and series of the bank on screen, lowering again only
    those whose roots moved. It comes before 9c.3 (decision 21): a
    throwaway diagnostic in a plain canonical journey after 9c.2c found
    that of the 70 candidates turned away because the bank on screen held
    instruments or series, 41 moved nothing else, so 9c.4 alone takes
    them; in 15 a menu, field or dialog root moved as well, and in 14 the
    facts did not pair. As built, the candidate takes the bank's instrument
    regions, instruments with their correlations and units, and series
    with their correlations and samples when no data-graphics root moved,
    numbered as a full lowering numbers them, and the shadow check compares
    them with a full lowering's. Each bank records the graphs its candidate
    left out because the terminal could not take them, and a bank that
    left any out is not taken, since it does not keep them. A moved
    data-graphics root still has the frame lowered in full; 9c.5 lowers it
    alone. **Done**
    on 2026-10-31 (fb083de9; 76190dd5 an instrument's claim keeps the
    generation of its data graphics, a difference the shadow check found).
    In the canonical journey with the shadow check the candidate was taken
    from the bank 35 times, against 2, and the journey sent the same
    presents, 61 DELTAs and 25 STARTs, with 29,885 comparisons without a
    difference, 700 of them of a candidate from the bank. It passed in
    safe mode with 61 DELTAs and 26 STARTs, a typed letter builds in 1.97
    million steps, and the typing run with the shadow check made 6,908
    comparisons without a difference.
  - **9c.3. The other families' roots.** A moved menu, tab set, dialog or
    field root is lowered alone, as a moved collection or status field is,
    and the copy of the bank on screen checks that root's controls against
    their partners and builds their input targets again (decision 20). The
    same diagnostic found the candidate turning away 3 frames for such a
    root, a menu, a field and a dialog, while the copy turned away 19:
    fields 10, menus 6, a dialog 1 and several families 2. It comes in
    three pieces, the fields first, then the menus, then the dialogs and
    tab sets.
    - **9c.3a. Fields.** The candidate lowers a moved field alone, in its
      control's place, by the field lane's own writer, with the lane's
      counts pointed at that place, and the field keeps its kind,
      visibility, depth and rectangle. The copy checks a moved field
      against its partner, by place or by identity, and builds its input
      target again by the pack's own field words. **Done** on 2026-11-01
      (4bcd163b). In the canonical journey with the shadow check the copy
      took 44 frames, against 34, and turned away 9 for a moved root of
      another family, against 19; the journey sent the same presents, 61
      DELTAs and 25 STARTs, and made 29,965 comparisons without a
      difference, 264 of them of a copy and 720 of a candidate from the
      bank. The candidate was taken from the bank 36 times, against 35:
      most frames whose field moved were turned away instead by the
      candidate's check that the bank on screen numbers its controls by
      place (code 17, 11 against 3), which a bank whose DELTA defined or
      dropped controls no longer does until the next START. Safe mode
      passed with 60 DELTAs and 27 STARTs and the same refusal counts as
      before, taking neither path; a typed letter builds in 2.07 million
      steps, and the typing run with the shadow check made 6,046
      comparisons without a difference.
    - **9c.3b. A bank numbered by identity.** The candidate takes a bank
      whose DELTA defined or dropped controls, which keeps the identities
      on screen until the next START, numbering each control, parent and
      correlation by place as a full lowering does, through the bank's
      identities found in their places (decision 22). As built, one pass
      proves whether the bank is numbered by place, in which case each
      identity a parent or correlation names lies at its number; otherwise
      each is sought where its number lies moved as far as the last one
      found for the same purpose lay from its own, then at the place of the
      control naming it or before it, then through the bank. **Done** on
      2026-11-01 (0b34d004; 70a3b6f4 a bank numbered by place mapped by
      number again, which the first search made cost about 33,000 steps of
      each typed letter). In the canonical journey with the shadow check
      the candidate was taken from the bank 46 times, against 36, and code
      17 turned none away, against 11; one of those frames stops instead at
      a moved root the candidate does not lower yet (code 20, 7 against 6).
      The journey sent the same presents, 61 DELTAs and 25 STARTs, and made
      30,165 comparisons without a difference, 920 of them of a
      candidate from the bank. Safe mode passed with 61 DELTAs and 26
      STARTs, taking neither path; a typed letter builds in 2.07
      million steps, and the typing run with the shadow check made
      6,046 comparisons without a difference.
    - **9c.3c. Menus.** A moved menus root is lowered alone, and the copy
      builds the menus' targets again. A throwaway diagnostic in a plain
      canonical journey after 9c.3b found the menus alone moved in 6 of
      the candidate's 8 frames turned away for a root of another family
      and 6 of the copy's 9, with as many menu controls as on screen; in 5
      of each their claims changed, as a menu opening or closing changes
      them, while every claim after the menus stayed as it was. As built,
      the copy checks a moved menu control against its partner whatever
      state it shows, pairs by identity, since the menus' targets may
      change in number, and builds those targets again by the pack's own
      walk of the menus. The candidate plans the document's menus again in
      their place and builds their claims again by the full lowering's own
      words; claims that changed take the old ones' place only when no
      claim of the fields, dialogs or status fields, whose lanes check each
      rectangle against the claims before it, meets the old or the new,
      and none of those lanes was refused. **Done** on 2026-11-01
      (9795569b). In the canonical journey with the shadow check the copy
      took 49 frames, against 44, 13 of them by identity, and the
      candidate was taken from the bank 51 times, against 46; each took 5
      of the 6 frames whose menus alone moved, the candidate turning one
      away at a moved root it does not lower and the copy one at its
      pairing. The journey sent the same presents, 61 DELTAs and 25
      STARTs, and made 30,295 comparisons without a difference, 294 of
      them of a copy and 1,020 of a candidate from the bank. Safe mode
      passed with 60 DELTAs and 27 STARTs, taking neither path; a typed
      letter builds in 2.07 million steps, as before, and the typing run
      with the shadow check made 6,477 comparisons without a difference.
    - **9c.3d. Dialogs and tab sets.** A moved dialog or tab set root is
      lowered alone, and the copy checks its controls and builds their
      targets again. A throwaway diagnostic in a plain canonical journey
      after 9c.3c found all 8 of the candidate's refusals at its moved
      roots to be tab sets, and 9 of the copy's 12 at its pairing a moved
      tab set it did not write in; a dialog alone moved in one frame on
      each side. As built, the candidate lowers a moved tab set by the
      collection lane's writer, with as many tabs, and a moved dialog by
      the dialog lane's measure and writer, with as many buttons shown,
      each with the lane's counts pointed at its place; the copy writes in
      their controls and builds their targets again by the pack's words,
      in their places or under their partners' identities, a tab set's
      right after the pairing while the candidate's controls still lie at
      their numbers. **Done** on 2026-11-01 (ea541cc4 tab sets; 28b363cc
      dialogs, with the candidate's tab sets, which ea541cc4 turned away
      by reading a tab set's native entry before its geometry, as a second
      diagnostic found). In the canonical journey with the shadow check
      the copy took 57 frames, against 49, and the candidate was taken
      from the bank 58 times, against 51; each now turns away only a
      moved data-graphics root at the facts, and the candidate 2 tab set
      frames at their lowering. The journey sent the same presents, 61
      DELTAs and 25 STARTs, and made 30,483 comparisons without a
      difference, 342 of them of a copy and 1,160 of a candidate from the
      bank. Safe mode passed with 61 DELTAs and 26 STARTs, taking neither
      path; a typed letter builds in 2.07 million steps, as before, and
      the typing run with the shadow check made 6,046 comparisons without
      a difference.
  - **9c.5. A moved data-graphics root.** It is lowered alone into the
    candidate, its instruments and series in their places, after 9c.3
    (decision 23). As built, the candidate lowers every document's
    instruments and series again by the instrument lane's own builder when
    a data-graphics root moved, building their claims past its own; those
    claims must be the bank's, so the status fields' claims after them,
    and those fields' checks against the claims before them, stay as they
    were, and the base claims are then checked against them as the lane's
    caller checks them after a full lowering. The copy of the bank on
    screen, which makes DELTAs only, still turns such a frame away.
    **Done** on 2026-11-01 (7563cde6). In the canonical journey's one
    frame in which data graphics moved, the number of their claims
    changes, which would move the status fields' claims after them, so
    the candidate turns it away there (code 19); a throwaway diagnostic
    found that cause. With the shadow check the journey sent the same
    presents, 61 DELTAs and 25 STARTs, and made 30,483 comparisons
    without a difference, 342 of them of a copy and 1,160 of a candidate
    from the bank, which was taken 58 times and the copy 57, as before.
    Safe mode passed with 61 DELTAs and 26 STARTs; a typed letter builds
    in 2.02 million steps, against 2.07 at 9c.3d, a difference inside the
    profile's sampling, and the typing run with the shadow check made
    5,615 comparisons without a difference.

**Proof.** The change driver passes over an element only when none of the
counters it keeps for that element has moved. A capture reads only the
element's state, its widget's state, and the document's geometry,
visibility, focus and occlusion. Each is counted by its owner on every
change (parts 2 and 5) or compared directly, once 9a.1 has closed the gaps
listed above, so equal counters give an equal capture. Lowering an equal
capture with the same region geometry, claims and negotiated features gives
equal items, and the projection compares geometry, claims and features
itself. The shadow check compares the two drivers on every frame of every
test, and the full refresh finds in ordinary sessions what a missed count
left stale.

**Effect.** A typed letter's frame build, 9.63 million steps at the start
of this part, falls toward the target of about 2 million, an estimate each
slice replaces with measurement. RUHA's banks, 19.1 MiB, and the shell's
work space are freed. The shell's banks become the screen producer's
extension blocks, of about the same size, since the frame on screen needs its
record.

**End of part.** Done on 2026-11-01, at d1db8bc9. The canonical Desktop
journey passed with the shadow check, making 30,483 comparisons without a
difference; without it, sending the same presents and bytes; and in safe
mode, which took neither of the change driver's paths. Desk with each
application passed with the shadow check, nine of them at 7563cde6, since
d1db8bc9 changes only the Agent's panel. A typed letter's frame builds in
2.05 million steps, and the typing run with the shadow check made 7,339
comparisons without a difference. Desk with the Agent had failed the shadow
check at 7563cde6: the Agent's transcript changed a card in place, as a
streaming reply does, without its list counting the change, so the candidate
from the bank on screen kept the card's earlier text, and d1db8bc9 has the
Agent's panel tell the list of each change to the conversation it shows. The
end of part's test selection, the rich-terminal set and every test that
reads a file part 9 changed, 176 files, ran one file at a time: 4,829 tests
passed in 161 files, and 15 standalone drivers, from which pytest collects
nothing, were not run. The evidence is
`local_testing/evidence/frames-follow-change-part9-20261101.md`.

## Part 10. Today's structure retires — cleanup

Once the change driver passes the typing run, Desk with every application
and the full Desktop journey with the shadow check, and safe mode passes the
same journeys, the structures part 9 replaced are removed. Nothing is kept
for compatibility. The full driver remains the one full path.

Read once part 9 was done. Part 9 removed most of what it replaced in its
own slices: RUHA's fixed banks (9a.4), the shell's banks, work space,
second admission and second comparison (9b), and 9a.2's capture into
scratch. What was left of today's structure is the reuse each layer had
built into the full path before part 9, the shortcuts part 1 put under the
shadow check. The snapshot adapter's reuse of an unchanged document's
slices now follows counted change (9a.3c), and the producer's and the
shell's reuse of the runs of rows no draw touched is the change driver's
own residual glyph planning. But the full lowering still copied a
document's menu controls from the bank on screen when their records
matched, a shortcut the change driver had replaced and safe mode turned
off. In three steps:

- **10a. Every full lowering plans each document's menus.** The menu reuse
  goes, with its shadow-check stage (decision 24). A profiled typing run
  with the shadow check, whose menu stage planned each reused document
  afresh beside the reuse, measured a document's planning at about 123,000
  steps against about 9,000 for its reuse: about 0.5 million steps more
  for each frame the full driver builds on the canonical Desktop, a START
  or a frame the change driver turns away. A typed letter, which the
  change driver takes, builds as before. **Done** on 2026-11-01
  (6e5047a2).
- **10b. The snapshot adapter keeps no menu epochs.** Each document entry
  carried two menu epochs, which the adapter derived at each capture by
  comparing every menu record with the prior snapshot's and carried
  through reuse. Their one reader was the menu reuse; the producer only
  checked their shape, and the full refresh compared them after comparing
  the menus' slices themselves. The cells and their lineage go, a
  document entry shrinks from 312 bytes to 296, and the adapter's ABI
  becomes 13. **Done** on 2026-11-01 (48321db6). The producer's directory
  strips, which wrote the status fields', fields' and dialogs' cells at
  literal offsets, name them by the adapter's words, as do the test
  harnesses that had literal offsets too.
- **10c. What part 9 left unused.** Two variables, one each in the region
  catalog and the shell producer. **Done** on 2026-11-01 (3d916720).

**End of part.** Done on 2026-11-01, at 3d916720. Desk with each of the
ten applications and the canonical Desktop journey passed with the shadow
check, the journey making 29,058 comparisons without a difference, part 9's
30,483 less the 1,425 of the menu stage that went; the journey passed
without the check, with the same presents and bytes, and in safe mode. A
typed letter's burst frame builds in 2.05 million steps, as at the end of
part 9, and the typing run with the shadow check made 5,420 comparisons
without a difference. The isolated letter, which goes through the full
lowering, built its frame in 6.49 million steps against 5.90 at the last
commit before the part, the difference being the menus planned afresh. The
evidence is
`local_testing/evidence/frames-follow-change-part10-20261101.md`.

## Memory

On the canonical Desktop at 280 × 84 the producer holds about 19 MB from
Desk's memory source, 13.5 MB of it its arena, and the shell about 5 MB: two
237 KB banks and a 4.4 MB work space (`final-guest-diagnostics.json`,
2026-10-18). With one application, in part 0, the producer held 14.3 to
15.4 MiB and the shell 4.2 to 4.4 MiB. The rich Desktop machine has 384 MiB
of external memory, and about 178 MiB of its general partition is free once
the system and Desk have loaded (`akashic_tui.py`). Until 9a.4 Desk carved
RUHA's banks when it started, 19.1 MiB, and its snapshots used 12 to 40 KiB
of them in part 0's runs.

Part 9 frees RUHA's fixed banks (9a.4) and the shell's work space (9b.3).
9a.4 has RUHA take one block from Desk's memory source, which grows to what
its snapshots need and up to as much again: in the canonical journey it came
to 702,632 bytes, its last snapshot using 107,042. 9b.2 moved the shell's
two banks into the screen producer's extension blocks, which grow by the
banks' rule from a part 40 bytes smaller; in the canonical journey each came
to 236,536 bytes. 9b.3.2 replaced the work space with a scratch block the
producer owns, which grew to 389,208 bytes in that journey, and moved the
glyph slots that made up most of the work space into the producer's glyph
banks, which shell mode had left unused. Part 9 also adds the projection's
record of what each element last projected, sized from the elements on the
screen, and the pending change set, sized from one frame's changes. The
other blocks grow from Desk's memory source to what the screen needs and
half again, as the engine's does. Each part reports what it adds or frees.

## Order and checks

The parts run in their numbered order. Parts 3 and 4 need no change counts,
so they come straight after part 2. Part 6 follows part 5 directly
(decision 2), and part 7 follows both because it changes the same paint
pass. Part 6b follows part 6 (decision 11), and part 7 ends with three
fixes part 6 found (decision 12).

| Part | Content | State |
| --- | --- | --- |
| 0 | Measure the changed frames now | done |
| 1 | A shadow check of every shortcut | done |
| 2 | Widgets count their changes | done |
| 3 | Checks run when they can find something | done |
| 4 | Safe mode | done |
| 5 | UIDL sees its widgets' changes and counts its own | done |
| 6 | Applications stop bridging change | done |
| 6b | A document handed to Pad opens before Desk paints | done |
| 7 | A repaint fills each cell once, then three faults part 6 found | done |
| 8 | The occasional full refresh | done |
| 9 | One projection, two drivers, in slices 9a.1 to 9c | done |
| 10 | Today's structure retires | done |

For each slice:

- unit and byte-oracle tests, with the shadow check on;
- guest steps a key and wire operations a key from the typing run, before
  and after;
- Desk with Pad, and with each application the slice touches;
- the refactor ratchet, since every slice changes Forth state.

At the end of each part, the full Desktop journey runs once with the shadow
check on and once without it, as regression, one run at a time under the
existing guards. From part 4 on, a part that changes safe mode or the full
path also runs the journey once in safe mode.

## Expected effect

Millions of steps in a typed letter's burst frame, from the check
measurement, whose frame build of 16.16 million matches part 0's 16.13
million. During part 2 the same frame build took 15.4 to 16.7 million,
most of the difference in handover proofs that memory layout made split.
The figures after part 3 were measured at 5baf027d; those after part 9 are
estimates.

| | Today | After part 3 | After part 9 |
| --- | ---: | ---: | ---: |
| Checks | 9.85 | 3.48 | about 0.2 |
| Building, copying and comparing | 6.28 | 6.08 | about 2 |
| Fit | 0.03 | 0.05 | 0.03 |
| Frame build | 16.16 | 9.62 | about 2 |

Part 4 left normal mode as it was: at its end the frame build took 9.63
million. Part 3 was estimated to leave 1.9 million of checks and left 3.48. The
engine's admission of the shell's batch, the glyph planner's bounds on its
writes, UIDL-TUI's rechecks of its relations, and the public admissions'
and captures' proofs of the spans they are given stayed, for the reasons in
its evidence. After part 3, the item checks still visit every item on every
frame. Part 9 makes them follow change.

Steps a frame also count Desk's painting and the terminal service, about 3
million together. A typed letter repaints one row, so part 7 changes little
here; its gain is in frames that repaint whole documents.

## Not in this design

- **More kinds of DELTA.** About 40% of the canonical journey's changed
  frames still go out as STARTs: a refocused task or Desk's status
  appearing, the first frame after storage grows, pictures that appear,
  and pictures that move or clip while scrolling, changed instruments, and
  changes in control or dialog membership. Most need the terminal to accept
  more kinds of change in a DELTA. The full driver builds each START, so a
  START gains from part 3 but keeps a whole-screen build, emission and
  identities.
- **Applications' own work,** such as a Worlds step's repaint, or Sound Lab's
  render and its CELL waveform.
- **The CELL flush:** the changed cells' path through the CELL layers, 51 to
  488 million steps over part 0's runs. It needs its own design.
- **The simulator host's work:** decoding, composition and the viewer.
- **A text area capturing only its changed lines,** and the STX1 item patch
  on the wire that would carry them.
- **Bound state marking its elements by itself.** UIDL's contract keeps the
  application's `UIDL-DIRTY!` after it changes bound state.

## Decisions

Taken on 2026-10-19:

1. **The shadow check.** It is a committed switch, off by default, that
   tests and diagnostic runs turn on, so it also runs under the physical
   launcher, which refuses uncommitted sources (part 1).
2. **When applications stop bridging.** Part 6 follows part 5 directly, so
   the design violation is fixed in full before parts 7 to 10 change the
   paint pass and the frame build.

Taken on 2026-10-25:

3. **How the frame follows change.** Through one projection with a change
   driver and a full driver, and one candidate (part 9). Safe mode, the
   full refresh and the shadow check use the full driver. Parts 3 and 4
   come straight after part 2.
4. **Where checks run.** The table in part 3 replaces the rule that every
   boundary check stays at every boundary. Normal sessions then stop
   noticing a bug that writes into the rich path's memory between handovers,
   and safe mode keeps those checks. Tests run in normal mode too, except
   the tests of the checks normal mode skips, which turn every-frame checks
   on.
5. **Part 2's tests and containers.** The per-widget tests cover the
   widgets something uses: list, tree, tabs, text area, input, prompt,
   dialog, picture, text grid, field, data graphics, explorer and canvas,
   and the media widget and document view, which File Explorer's preview
   and Pad's file sidebar use. UIDL moves its reads of widget fields behind
   the widgets' own words within part 2, so that the structural test covers
   UIDL too. A widget that shows others counts their changes in its own
   revision, rather than UIDL reading the inner widgets' revisions beside
   it.

6. **How safe mode turns on** (part 4). All three ways: a key in Desk's
   configuration file that nothing inside Desk can change, a boot option,
   and an anomaly, by itself. Desk then says that it is in safe mode, and
   records why.
7. **The refresh interval** (part 8). A full refresh once input has been
   quiet for one second, and at least one every five seconds while the
   screen is shown. Both are settings.

Taken on 2026-10-26:

8. **What the projection keeps** (part 9). Only the revisions each element
   last projected and the wire items they became, with content captured
   into scratch when it changes, in every mode. A renderer-neutral copy of
   each element's content would cost memory and give no current renderer
   anything it reads; safe mode builds every frame from live state, so it
   would not read one either. The snapshot adapter's record of the captures
   the frame on screen was built from is not the projection's, and it stays
   (9a.4, 2026-10-30): the full driver lowers every document's capture, and
   a document that did not change has its capture copied from it rather
   than taken again. Its storage grows to what the snapshots need.
9. **What safe mode trusts of the frame on screen** (part 4). Its record is
   sealed. In safe mode the record of a frame takes a hardware CRC when the
   frame is sent, and the CRC is checked before the next DELTA or click uses
   the record. A record that no longer matches is damage: the frame goes
   out whole. When safe mode turns on during a session, the record of the
   frame on screen has no seal, so the next frame goes out whole as well.
10. **Where the configuration key lives** (part 4). On a small volume of
    Desk's system settings, which KDOS mounts read-only and only the host
    changes, by rebuilding or editing the image. MegaPad takes a second,
    write-protected disk for it.

Taken on 2026-10-27:

11. **The frame a handoff to Pad never shows** (part 6b). It goes, after
    part 6. Part 5's runs found it: Desk focuses Pad while handling the
    sender's input and opens the document at its next tick, so the input's
    paint usually sends a START that the next draw overtakes before it is
    shown.
12. **Three faults part 6 found** (part 7). They are fixed at the end of
    part 7: opening a dialog asks for no paint, the Agent's account panel
    stays on screen under its prompt, and File Explorer sends STARTs the
    terminal never shows.
13. **A document's loading frames** (part 7). They stay. After a tab
    switch, File Explorer's document view reads the document, makes each
    figure's picture file and decodes it, a bounded slice a service pass,
    and each slice that changes the view paints. Each such frame goes out
    as a START, since a change that brings a picture goes out whole, and
    the next slice's frame often overtakes it before the terminal's answer
    is read: five, five and nine STARTs in part 7's three runs of Desk
    with File Explorer. They are the document's real stages, text before
    pictures, and a quicker answer from the terminal shows more of them.
    Holding a document's frames until its slices finish would hide that
    progress on every link. Each costs a whole START only because a change
    that brings a picture goes out whole, which more kinds of DELTA,
    outside this design, would change.
14. **How the full refresh checks** (part 8). It checks without drawing:
    at a moment when no paint is pending, it captures every visible
    document in full and compares the capture with the snapshot the screen
    was built from, and sends nothing unless they differ. Riding a draw, as
    part 8 first planned, would have sent a frame at every refresh, since
    every draw sends one. Comparing a full build with the frame on screen
    also cannot tell a missed change from a counted one not yet sent, so
    such a refresh would have run the shadow check's comparisons beside an
    ordinary build, about two builds a refresh. The check costs one capture.
    It does not check the producers' reuse of screen rows again, which the
    shadow check covers in tests. Of decision 3, the refresh keeps the full
    driver's capture alone.

Taken on 2026-10-28:

15. **The order of part 9's slices.** One record of the frame comes before
    the change driver: 9a.1, 9a.2, 9b, 9a.3, 9a.4, 9c. In Desk the frame on
    the wire is the shell's batch, while the producer's bank is the record
    that clicks on an application's controls, and the next DELTA, read. A
    change driver built before 9b would have had to write both records and
    send its changes in the shell's identities, and 9b would then have
    removed that half of it. 9b also removes the second admission, the
    second glyph planning and the second copy and comparison of every item,
    an estimated 2 to 3 million of a typed letter's 9.63 million steps, on
    STARTs as well as DELTAs.
16. **How 9b.3 goes.** In full, before the change driver, in the steps
    above. A smaller 9b.3 would only have moved the shell's glyph slots
    into the producer's unused glyph banks, freeing about 4 MB, and left
    one copy of each item and one comparison to part 10. It would have
    reached the change driver sooner, but the driver would then have
    written each change into both copies, and part 10 would have removed
    that half of it.
17. **Which record keeps the one copy** (9b.3.3). The producer's bank,
    laid out as the batch needs it, with the shell's part pointing at its
    items. The part could have kept every item instead, with the bank
    keeping only keys and input targets once the shell is installed, as
    this plan first said. The producer's comparison, about 3,600 lines,
    would then have read items from the bank without the shell and from
    the part with it, and the two modes would have stored application
    items differently. With the bank, the comparison of application items
    stays as it is, and with or without the shell a change to an
    application item is written in one place, which the change driver
    needs.

Taken on 2026-10-30:

18. **How a frame whose controls come or go goes out** (9c.2). As a DELTA
    that defines the new controls and drops those that went, with Desk's
    shell widening its DELTA to carry them: its catalog gains and loses the
    applications' modal regions, and its families of application controls
    change their counts. Teaching only the copy of the bank on screen to
    pair such frames would have taken none of them, since the comparison
    and Desk's shell each refused them. The APT-1 engine gains control and
    region drops, which RETAINED-1 and the terminal already carry.

Taken on 2026-10-31:

19. **How the copy takes a frame whose roots came or went** (9c.2c). It
    pairs the controls, the roots and the input targets by identity, and
    builds targets only for new controls, so such a frame is not packed
    for its targets. Letting the comparison follow the facts when it pairs
    by identity would have needed less new code, but every such frame
    would still have been packed in full for its targets.
20. **What 9c.3 covers.** Both the candidate from the bank on screen and
    the copy of it: a moved menu, field, dialog or tab set root is lowered
    alone, and the copy checks its controls against their partners and
    builds their targets again. The candidate alone would have taken 3 of
    the canonical journey's frames, since most frames with such a root also
    have instruments on screen, while the copy turned away 19 for the same
    cause, each then packed and compared in full.
21. **The order of 9c.3 and 9c.4.** 9c.4 first: it takes 41 frames on its
    own, and neither piece depends on the other.

Taken on 2026-11-01:

22. **A bank numbered by identity** (9c.3b). The candidate from the bank
    takes it, finding each of the bank's identities in its place, before
    the menus and the dialogs. Since 9c.2 a DELTA that defines or drops
    controls leaves the bank numbered by identity until the next START, so
    the candidate, which took only a bank numbered by place, turned away
    every frame after one, 11 in the canonical journey after 9c.3a,
    typing into a prompt a DELTA opened among them.
23. **A moved data-graphics root** (9c.5). It is lowered alone into the
    candidate after 9c.3, as fields are, though a frame whose instruments
    changed goes out as a START: a live plot then pays only for the
    graphs that changed, not for a full lowering beside its START.
24. **The full lowering's menu reuse** (10a). It is removed, so a full frame
    is built the same way in normal and safe mode, and the reuse's mapping
    of the bank's menu identities by place, which a bank numbered by
    identity does not keep, goes with it. Keeping it, with its identities
    mapped as the candidate from the bank maps them, would have kept about
    0.5 million steps of each frame the full driver builds on the canonical
    Desktop, at the price of a second way to build a full frame.
