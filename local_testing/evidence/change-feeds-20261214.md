<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Change feeds and the scripts' journey over Library (2026-12-14)

Release plan item 5f, slice S5: Practice scripts gain their first real
trigger. Change feeds follow one contract, which the script runner checks
every answer against; enrollment requires the runner's lending row;
Library records each collection's membership changes and publishes them as
a change feed, holding a request that waits until a change commits; and the
mechanism's own journey (design section 11.3) runs a script over Library in
a linked Desk. This note records what the slice's checks ran and showed,
what the change feed costs, and the journeys.

## Commits

Akashic, branch scripts-s5 on main c94eff303:

| Commit | What it does |
|---|---|
| 39dc5d91a | Change feeds follow one contract, which the script runner checks every answer against |
| 03486a4fc | Enrollment requires a Practice with scripts to lend its runner the view of them |
| 50a8e96ba | The capture-note script, and a runner whose scope refusals and shutdown cuts read as the design says |
| fb2b237d4 | Library keeps each collection's membership changes and publishes them as a change feed |
| 7fcbd5cf8 | The mechanism's own journey: a Practice's script follows Library's feed in a linked Desk |
| 62a1daf00 | The packaging test counts the change-feed contract and the record table among Library's requires |

The first three were built and checked over main 240a2b239 and the next two
over 830fb77de; the branch moved onto each new main as it landed: onto
830fb77de, onto 53fa1c1f1, where each commit's ratchet figures were
measured again and the closing run ran (its commits there were 0d3c691be,
b838e48ab, d3c31a54f, 510f23998, d68eef884 and 71b8d463d), and onto
c94eff303, which changes only the journey runner's window handling. This
note and local_testing/measure_change_feeds.py, which measured the costs
below, come in the commit after them. fantasy-engine: no change of the
slice's; the workspace follows its master, 996ecc6 until the last move and
then 9ba75e7, whose lock names c94eff303.

## Library's feed

A collection's membership changes are rows of a twenty-first index tree,
keyed by the collection, the change's number and the member; a row holds
the kind, added or removed, the member's domain revision and content digest
when it changed, and the collection's domain revision with the change (56
bytes, under the tree's 64-byte value bound, which is why the member sits in
the key). The adapter writes them in the staged mutation that changes the
membership, a collection created with members, a replacement of its members
or one member added, so they commit with it or not at all. The collection's
record counts them (LIBC.CHANGES), the store's format moves to AKLPA019, and
compaction and the cold audit carry the tree as they carry the others.

`library.collection.changes` answers them by the change-feed contract: at
most 32 to a page, a change's number as its cursor, and gap always false,
since Library keeps every change. Its largest result, 10,350 bytes of
compact JSON, is 79 bytes of the answer's own and 32 changes of 320 bytes
with the commas between them; the suite measures both encodings at their
longest, numbers of 19 digits and a removal. A request that waits while
nothing follows its cursor is held by the resident or the lens that
answered it, looked at once per tick by the store's logical generation, and
completed once a change commits, or as cancelled when its asker cancels it
or its holder closes.

## What it costs

Native machine, guest steps (semantic steps of local_testing's NativeForth),
over the realize suite's store with Library's resident open, against the
commit before Library's part, exported with `git archive`; index counters
from a second, fresh call of each kind, since the counters' own reads check
the whole index work (local_testing/measure_change_feeds.py):

| Operation | Before (steps) | After (steps) | Added | Index reads, writes, comparisons added |
|---|---|---|---|---|
| a capability create into a collection | 43,418,716; 44,808,642; 45,895,197 | 44,815,434; 46,126,234; 47,234,656 | 1.40M, 1.32M, 1.34M (3.0%) | +1, +1, +9 to +13 |
| a capture imported through the service and added to a collection | 58,035,970; 59,011,537; 60,641,772 | 59,514,805; 60,515,686; 62,121,991 | 1.48M, 1.50M, 1.48M (2.5%) | +1 to +3, +2 to +3, +15 to +21 |

The rows go on the change tree's copy-on-write path: one more page read and
one more page write per mutation, two or three as the tree's leaves split.

| Held waits | Steps | Whole checks of the store |
|---|---|---|
| Library's feed tick, no request held | 285 | 0 |
| the tick with one request held while nothing commits | 888 | 0 |
| a request held as it reaches Library | 5.46M to 5.64M | 1 |
| the tick answering a held request after a commit | 3.65M to 3.82M | 1 |
| library.status, for scale | 1.85M | 1 |

The resident's tick after a commit also takes Library's upkeep, 16M to 22M
steps with one whole check in these runs; the slice does not change it.

On the emulator, the journey's first run measures one change from its
commit to its run: 2 of Desk's ticks and 38.1M cycles to the run's start,
with 3 calls over Library's store (the held wait answered, the next wait
held, the upkeep's look), and 7 ticks and 196.4M cycles from start to end,
with 4 (the scope's description of Inbox, the read, the status and the
create into Notes).

## Checks

Steps 1 and 2 ran over main 240a2b239, through the test tool in slot 1:
test_change_feed.py in run 20261214-074319.595-8ef5; the runner's suite,
enrollment's, the policy's, Desk's script authority and the two ratchets in
20261214-074753.568-9a76, where the image configuration's suite failed on
the index of the lending row it appends and then passed in
20261214-075121.690-a506; capture-note's suite, the image configuration and
the ratchets in 20261214-080546.696-cefd, where the runner's suite failed on
one check of its own new case, which expected a refused call missing from
the run's call count, and passed with it corrected in
20261214-080857.239-d876. interop-construction-contracts passed by hand in
slot 2 (21 s).

Library's part and the journey ran over 830fb77de while another session's
closing run held slot 1, so their first checks were plain pytest in slot 2:
the new suite, test_library_collection_changes.py (8 passed, after it caught
its own tick's lost loop index as a stack underflow and a replacement's
missing member count); Library's capability, boundary, create-boundary,
collection-value, persistence and collection suites with the resident's
answers and the destinations (22 passed in 8 min 25 s); the scale model (27
passed); and Library's compaction, restore, full, service, upkeep and
objects suites with the first of the pack suite's (12 passed in 24 min 22
s). Once slot 1 was free, run 20261214-190121.529-97cc passed the pack and
query suites, the persistence boundaries, the new suite and the scale
model.

On 53fa1c1f1, run 20261214-192400.553-fa0f passed the eleven Library
suites the slice shares with that landing's Library fixes, among them its
test_library_stack_depth.py. The closing run, 20261214-192747.652-0f81 on
d68eef884, ran 265 units with three at once within 3.5 GiB, 13,141 s of
units in 6,077 s of wall time: 263 passed, test_live_net skipped all its
tests, and test_akashic_tui_packaging.py failed, since it holds Library's
modules to their direct requires and the capabilities now require the
change-feed contract and the capability work the record table. The commit
after the journey names both; the test passed in run
20261214-211008.127-92fd and the two units that read it in
20261214-211203.521-9b22, and the dry run after them would run the 41
units that always run and test_live_net.

The language checker infers every one of the slice's 102 new definitions
over the library, with no category moved; the refactor inventory holds 818
modules and 3,114 edges.

Moved onto c94eff303, the dry run flagged nine units beyond the ones that
always run: each reads the journey runner's files that commit changed or
the packaging test this slice changed. Run 20261214-211636.797-b2ae passed
all nine, and the dry run after it would run the 41 units that always run
and test_live_net. With the workspace's fantasy-engine at 9ba75e7 as well,
it flags nothing more of the slice's.

## The journey

`test_practice_script_journey.py` runs a linked Desk three times in one boot
over a Practice that binds Inbox and Notes and declares capture-note. It
failed twice on its own expectations before it passed: it checked a note's
title as "A note on" the capture's, where capture-note titles a note as the
capture and writes "A note on" in its text; and, asked to close with a run
in flight, Desk asks the person whether to shut down anyway, which the
suite did not answer, so the first run sat at the question until its step
budget ran out, while the run it meant to cut completed. The suite now
checks that Desk asks, then chooses Shut down as the person would. It then
passed: 135 checks, 4,710,021,867 steps and 356 s of its smoke.

## Journeys

The three journeys ran on d68eef884 in the shipping form, modules in their
token forms on the ext4 system volume with the user volume, in slot 2 while
the closing run held slot 1, so their times include sharing the machine and
the image build. Each passed, and each one's final record of the app
shell's stack checks held no difference: no fault, no cell left or taken.

| Journey | Result | Time | Peak aggregate memory | Core 0 steps |
|---|---|---|---|---|
| Desk with Library | PASS | 48.1 s | 963 MB (919 MiB) | 505,434,954 |
| Everyday through the command (--workspace, --journey-build) | PASS | 360.5 s | 942 MB (898 MiB) | 9,551,144,774 |
| The physical Desktop journey | PASS | 146.0 s | 993 MB (947 MiB) | 1,919,498,497 |

d68eef884 is the slice's journey commit on 53fa1c1f1; the tip differs
from it by the packaging test's two names and c94eff303's window handling,
which touch no guest code. The same three passed on d505c4ecb, the slice's
tip before it moved onto 53fa1c1f1, whose shell had no stack checks yet:
Desk with Library in 43.0 s at a peak of 951 MB, Everyday in 346.9 s at
940 MB, and the Desktop in 136.2 s at 994 MB.

## Not run

The Desktop emulator smoke desktop-daybook-agent-document is the one
harness profile Library's change reaches with no pytest wrapper; it was not
run, under the standing deferral of emulator smokes, and the physical
journeys cover Library on the simulator.
