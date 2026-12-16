<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Library and Streams as the first owners of bound resources (2026-12-12)

Bindings slice B6 makes Library and Streams owners whose resources a
Practice binds, beside Daybook's document: Library realizes a collection,
with captures of the files its seed imports, and describes a collection's
exact state; Streams realizes a feed source from the binding's URL, takes
a list of sources on its source and event queries, and names each event
with its source. Library's resident holds its store and publishes its
owner while no lens of it is open. This note records what the slice
measured and checked, all on 2026-12-12.

## What enrollment costs

The enrollment boot loads the realize module of each package an image
holds. Each figure below enrolls a Practice through the image tool's
`enroll()` on a fresh 64 MiB user volume and counts the enrollment boot's
guest steps in MegaPad's simulator. On the Desktop's Practice:

| Enrollment boot | Steps | Time | Boot alone |
|---|---:|---:|---:|
| Daybook's realize module alone | 52,324,938 | 3.6 s | 3.1 s |
| Daybook's and Streams' modules | 56,869,331 | 3.8 s | 3.2 s |
| Both, the Practice binding a feed | 110,376,546 | 4.2 s | 3.5 s |

Streams' module adds 4.5 million steps, 0.2 s, to every Desktop build's
enrollment, and a bound feed 53 million steps, 0.4 s. The image tool loads
the realize module of each package the image holds a module of, and the
Desktop holds one of Library's, the pack size setting Desk reads, so its
enrollment boot loads Library's realize module too: 59,985,524 steps and
3.7 s with all three modules, against 56,868,385 steps and 3.1 s with
Daybook's and Streams' alone, its enrollment image 143 modules in 29
linked chunks against 117 in 22. On Desk with Library's Practice, over a
volume whose documents place holds the image's six text samples:

| Enrollment boot | Steps | Time | Boot alone |
|---|---:|---:|---:|
| Library's realize module, no collection bound | 56,804,877 | 3.9 s | 3.2 s |
| A collection bound, without a seed | 349,760,804 | 5.3 s | 4.6 s |
| A collection seeded from the six samples | 1,211,687,379 | 9.1 s | 8.4 s |

Making the store and the empty collection costs 293 million steps, and
each of the six captures about 144 million more.

## What Streams' queries cost

An event reference now carries its source's connector resource beside the
event's (D3), and `streams.event.read` checks that the event came from
that source. Timed with the cycle counter inside the Streams applet
contract (`streams-applet.f`, on the emulator), over its five events in
two sources, on the slice's base (cfc187327) and on the slice:

| Request | Before | After |
|---|---:|---:|
| `streams.event.query`, every source, five events | 114,570 cycles | 339,179 cycles |
| `streams.event.read` of the newest event | 208,522 cycles | 235,154 cycles |

A query costs about 45,000 cycles more for each event it lists, for the
source resource it formats, and a read 27,000 more. The slice changes
neither the Agent's gateway nor the schedule broker.

## Library's upkeep, paced

The first run of the new Desk with Library journey passed, but its idle
hold found the session server at 99.1% of a host core over ten seconds,
where the other journeys idle at 4 to 7%, and 2,169,712,989 semantic steps
on core 0 by its end. Library's store takes its upkeep through
`LIBRARY-SERVICE-MAINTAIN`, which the resident called at every one of
Desk's 50 ms ticks, as the lens always has when it holds the store itself.
In the native simulator, over a store the realize word made from the six
samples, a call with nothing due cost 14,160,375 cycles, every time: each
of its checks validates the whole store first, about 1.58 million cycles a
validation. Timed one by one in a later pass:

| Check, with nothing due | Cycles |
|---|---:|
| compaction state | 1,579,461 |
| compaction due | 1,970,709 |
| pack due | 3,547,449 |
| search runs pending | 3,908,569 |
| spare pack short | 1,576,782 |
| the whole call | 14,160,357 |

At twenty ticks a second that is 283 million cycles a second, more than
the machine has. The owner runtime now paces upkeep for whoever holds the
store (`LIBRARY-RUNTIME-UPKEEP`): one step at each tick while a compaction
is under way or search runs wait, and otherwise a look every five seconds,
a hundredth of the cost; the lens takes upkeep the same way when it holds
the store itself. In the native simulator the resident's first tick over a
freshly realized store looked and took a step (39,629,593 cycles), the
second took the last step (43,197,273), the next six waited at 93 cycles
each, and a look that came due found nothing (21,034,737);
`test_library_resident.py` checks that sequence.

| Desk with Library, before the commit | Result | Time | Peak | Idle hold | Steps on core 0 |
|---|---|---:|---:|---:|---:|
| Upkeep at every tick | PASS | 57.8 s | 913 MiB | 99.1% | 2,169,712,989, awake |
| The resident's upkeep paced | PASS | 50.6 s | 850 MiB | 6.2% | 877,450,848, asleep |
| The owner runtime paces it, the journey in its final form | PASS | 81.3 s | 873 MiB | 14.2%, beside a test run | 883,413,579, asleep |

## Checks

| Check | Run | Result |
|---|---|---|
| Journey C with the Library and Streams steps | pytest | PASS, 103 s: the bound collection's and feed's operands filled and refused, and Library's lens works through the resident's runtime |
| The narrow suites the slice reaches, 15 files | pytest | 243 passed, 546 s |
| Library's suites and Journey C again, once the owner runtime paced upkeep | pytest | 16 passed in 7 files, 586 s |
| The language checker's ratchet over the library | direct | counts unchanged |
| The refactor inventory | direct | 783 -> 789 modules, 2,913 -> 2,944 edges, no violation; ratchet and test updated |
| Harness profiles that no pytest wraps, by hand (emulator smoke) | direct | agent-access PASS (131,039,790 steps); streams-persistence-contracts, streams-xio-contracts and desk-external-io PASS; streams-contracts fails 20 of its 581 checks |
| streams-contracts on the slice's base, cfc187327 | direct | the same 20 of 581 fail, so they predate the slice |
| Closing run, `run --recorded --jobs 3 --memory 3.5` with the three new suites | 20261212-154154.462-e56e | 273 units ran: 269 passed, test_live_net skipped all its tests, 3 failed, each a test that pins what the slice changed (Library's module set and the Practice rows a Desk profile may name, the Desktop's realize modules, the wall-clock inventory); the burrow journey 808.6 s and its capstone 779.3 s, both alone, the capstone within its 900 s guard |
| The same, once those three tests take the slice's changes | 20261212-173213.687-63ff | 45 units ran: 44 passed, test_live_net skipped all its tests, 0 failed |
| The three units that list this folder, which this note joins | 20261212-173644.075-7942 | 3 passed |
| Dry run, `run --recorded --dry-run` | 20261212-173648.458-79b8 | 40 would run: 39 always-run units, which start other programs, and test_live_net |

The desktop profiles that load Library or Desk and that no pytest wraps
(desktop-daybook-agent-document, desktop-resource, desktop-local-applet,
desktop-agent, desktop-daybook-agent and its recovery form) are emulator
smokes of 420 to 900 seconds and were not run.

## The journeys on the commit, and the release set (bindings slice B7)

Each journey below ran on Akashic 6eacf31f7, the slice's commit, with
MegaPad d3749d0b, in the shipping form (modules from their token forms on
the system volume, a 64 MiB user volume), under the heavy-run slot, and
left a user volume that e2fsck passes once its journal is replayed. The
release set's run held the other slot beside the first two.

| Journey | Result | Time | Peak | Idle hold | Steps on core 0 |
|---|---|---:|---:|---:|---:|
| Desk with Library | PASS | 50.7 s | 849 MiB | 5.7% | 853,069,867, asleep |
| Desk with Streams | PASS | 54.0 s | 871 MiB | 5.5% | 369,144,732, asleep |
| Desk with Daybook | PASS | 153.9 s | 849 MiB | 5.2% | 411,569,815, asleep |
| The physical Desktop journey, two files of the user volume checked | PASS | 136.6 s | 883 MiB | 7.5% | 1,962,604,407, asleep |

Desk with Daybook peaked at 849 MiB, where it reached 1,403 MiB before
the build freed its in-process boots (build-boot-memory-20261212.md), and
the Desktop journey at 883 MiB against 973 MiB in bindings slice B5's run.

The release set's run on the commit, `run --jobs 3 --memory 3.5`
(20261212-173802.416-7ee6), ran 40 units: the 39 that start other
programs, which run every time, passed, and test_live_net skipped all its
tests; the other 1,011 units of the set were unchanged since their passes
on record.
