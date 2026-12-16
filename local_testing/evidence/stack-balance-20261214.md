<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# The app shell's stack-balance check (2026-12-14)

Streams stage 7's Everyday journey stopped with an unknown execution token
at YIELD?, minutes after the leak that caused it began. Each frame the rich
frame build made afresh left about 411 cells on core 0's data stack, and the
stack grew down through KDOS's dictionary until it overwrote the body of a
deferred word that YIELD? runs (streams-posting-20261214.md). Nothing
checked the stacks while a long word ran. The app shell is the one place
that knows a pass of its loop must leave both stacks where it began, so this
step, the first of the stack guards, has the shell check them at every pass
and after each phase. This note records what the check does, how journeys
read it, the defects it and the language checker named, what it costs, and
the checks and journeys that ran.

## Commits

Akashic, branch stack-balance on main 830fb77de:

| Commit | What it does |
|---|---|
| a218155f2 | The app shell checks core 0's stacks at each pass and phase of its loop |
| 6945cec84 | Journeys fail when the app shell's stack checks find a difference |
| 716fe49bb | UIDL menus, UTUI-HIDE and the APT-1 admission arithmetic keep the stack's depth |
| b77930877 | The text grid and the Agent's device sign-in keep the stack's depth |
| 3d8093372 | TOML's key and escape readers and page reclamation keep the caller's cells |
| 9849f99ce | Library's refusals and its collection copy keep the caller's cells |

The first five were made on main 240a2b239 as 4ea1c8fed, 2cf7ff994,
18ecfb919, 65ac3119f and cb7893634, and moved onto 830fb77de once stage 7
had landed with its fix of the frame build's leak (3f2b837f0). The move
changed no code, test or document; the language checker's ratchet and the
refactor inventory's state hash were measured again at each commit. This
note comes in the commit after them.

## What the check does

docs/tui/app-shell.md, section Stack Balance, is the reference. The run's
first check records the data-stack pointer (R14) and the return-stack
pointer (R15). Each pass compares both with that record as it starts, and
again after the terminal service, input, the posted actions, the service,
the tick and the paint: seven checks a pass, all made by one word,
_ASHELL-STACKS, which the pass calls itself so that every check sees the
return stack at the depth the record saw. The pass keeps its flag of whether
it worked in a variable, so the data stack also stands where the pass began
at every check. The checks read the pointers rather than DEPTH, which is
right only on core 0's foreground.

Cells a phase left on the data stack are removed: the check puts the pointer
back and the loop goes on, and the first such difference in a run is said in
an error notice that names the phase and the count. Cells a phase took, or
any move of the return stack, close the shell with ASHELL-STACK-E-LOST
(-3212) through ASHELL-RUN's teardown, since the cells taken belonged to the
shell or its callers and no check can rebuild the frame it is called from.
The record ASHELL-STACK-FAULTS counts every check that found a difference,
and ASHELL-STACK-PHASE, ASHELL-STACK-DATA and ASHELL-STACK-RETURN keep the
first. The checks have no switch, an exception to strict checks defaulting
off that the shell's document states.

## How a journey reads it

The shared runner, run_physical_desktop_acceptance in
rich_terminal_desktop_acceptance.py, resolves ASHELL-STACK-FAULTS once over
the debugging access it already has and reads that one cell at each new
frame. A difference fails the journey at the first frame after it, with the
phase and the count in the failure; the final guest diagnostics keep the
whole record as shell_stacks, and a difference there, or a record that
cannot be read, fails the journey before it passes. akashic_tui.py accept
drives every profile through this runner: the Desktop's journey, Desk with
one applet, and the Everyday journey, served by the harness or through
Fantasy Engine's command, whose child runs accept --attach.
physical_typing_cadence.py, which drives its own loop, reads the record at
its end and fails as well.

## The first proof

Before the move onto 830fb77de, Desk with Pad in the shipping form ran on
2cf7ff994, whose tree still had the frame build's leak. The journey failed
at its first frame, as it should, after 15.4 s with a peak of 844 MB
(805 MiB) of aggregate resident memory: "the app shell's stack checks found
2 differences; the first: the terminal service left 101 cells on the data
stack". The frame build runs under the terminal service when the service
carries a frame on, as well as under the paint. Pad's 50 menu records left
two cells each through _RUCP-TEXT-FIELD?, and the frame's stage one more,
101 in all; 3f2b837f0 fixed both.

## Defects the check would now stop on

The language checker lists definitions whose result depth varies. One that
leaves a cell on the shell's pass now raises the shell's notice and fails
any journey that meets it, and one that takes a cell closes Desk. Every word
examined from that list was a real defect, none a THROW path or a wrong
stack comment. These were fixed, each with a test that fails on the files
before its fix; most can be reached in the release, and the rest were cheap
to fix beside them:

| Word | File | Leaves or takes | Reached by | Commit |
|---|---|---|---|---|
| _UTUI-H-MENU | tui/uidl-tui.f | takes one | Shift+Down or Ctrl+Down on a focused menu title with no menu open | 716fe49bb |
| UTUI-HIDE (_UTUI-HIDE-ELEM) | tui/uidl-tui.f | leaves one | nothing in the product yet | 716fe49bb |
| _RTAPT-HAF-COUNTS-ARITHMETIC? | tui/rich-terminal/apt1-engine.f | leaves one, at each of 11 product refusals | counts no frame holds | 716fe49bb |
| _RTAPT-GLYPH-RUN-DEFINE-BODY, -REPLACE-BODY | tui/rich-terminal/apt1-engine.f | leaves one | no input reaches it | 716fe49bb |
| _TGRID-NAV-TARGET | tui/widgets/text-grid.f | takes one | an arrow at a grid's edge, in Grid and Daybook | b77930877 |
| ARUNTIME-AUTH-BEGIN, -AUTH-CANCEL | tui/applets/agent/runtime.f | leaves one | starting or cancelling a device sign-in in the Agent's account panel | b77930877 |
| _TU-PARSE-HEX | utils/toml.f | takes one | a bad digit in a `\u` or `\U` escape that TOML-UNESCAPE reads, as Practice enrolment does | 3d8093372 |
| _TOML-EXTRACT-KEY | utils/toml.f | takes one | TOML-KEY?, TOML-EACH-KEY or TOML-IKEY over a line whose key starts with a character no key may start with | 3d8093372 |
| _RCW-ALLOCATE-ID | persistence/reclaim.f | takes one | Library or Streams allocating a page on a store whose free-list bucket cannot be read | 3d8093372 |
| _LIBPIX-TOKEN-CLASS-ABSENT-STAGED, -DIRECTORY-PUT-STAGED | tui/applets/library/persistence-adapter.f | takes one | an invalid RID or class in an applet's request, a Practice script or an Agent tool call, where LIBPI-DIRECTORY-KEY refuses the key | 9849f99ce |
| _LIBPIX-DOCUMENT-REPLACE-ARGS? | tui/applets/library/persistence-adapter.f | leaves one | a replace whose content does not pair with its entry | 9849f99ce |
| _LCAP-DOCUMENT-ARGS | tui/applets/library/capabilities.f | leaves one | a document request with a media type Library does not know | 9849f99ce |
| LIBPA-COLLECTION-COPY | tui/applets/library/persistence-adapter.f | takes one | nothing calls it yet | 9849f99ce |

Eight more words are recorded and not fixed, since nothing in the release
reaches them: ACAT-QUARANTINE (tui/app-catalog.f, leaves one; nothing calls it),
ARUNTIME-ACTIVE-FACET (agent/runtime.f, takes one; nothing calls it),
ATHREAD-DECODE (agent/storage/thread-codec.f, leaves one when memory runs
out while a saved thread loads), _LAPP-CAPABILITY-WORK
(library/controller.f, takes one; every caller checks for a runtime first),
_SRRES-INIT, _SRRES-CLEANUP and _SRRES-ABANDON (streams/rabbit-remote.f,
leave one; only tests load the module) and SPL-RECOMPUTE (widgets/split.f,
leaves one; nothing uses the split widget). Outside the list, five words in
the shell's own path vary only on paths that end in THROW:
_ASHELL-PAINT-CHILD, ASHELL-RUN, _APTAS-KEY-POLL-IMPL, _A1D-RUN-BODY and
APT1-DESK-RUN.

With these fixes the checker's ratchet records 1,150 definitions not
inferred, 90 of them for a result depth that varies, against 1,165 and 106
on 830fb77de. The check itself adds one, _ASHELL-STACKS, which reads the
stack pointers directly.

## Cost

Measured with the production loop words of app-shell.f, built before
(240a2b239) and after the check, on the same fixtures, in both of the
simulator's execution engines, which agreed to the step: a balanced check
costs 26 semantic steps, a quiet pass goes from 405 to 615 steps (+210) and
a pass that ticks and paints from 407 to 626 (+219). The checks run seven
times a pass, never per glyph or per record.

In the screen-profiled Desk with Pad journey below, a typed key's window
took 7.1 to 37.1 million steps for one to three frames, 13.2 million a frame
on average over 18 frames. The profile charges guest steps to words at host
boundaries about 65,536 steps apart, and none of the run's 7,863 boundaries
fell in _ASHELL-STACKS. At 219 steps a pass, a typed frame would need about
600 passes to spend 1% of its steps on the checks.

## Checks

Before the move onto 830fb77de, on 240a2b239:

- Test tool run 20261214-134818.166-e0da: with _ASHELL-STACKS made a
  no-op, the check's tests in test_app_shell_idle.py (fixture phases that
  leave or take cells) and test_app_shell.py (ASHELL-RUN on KDOS) fail.
- Run 20261214-140231.219-078a, 14 units passed for the shell's commit:
  test_app_shell, test_app_shell_idle, the shell's APT-1, dialog-hosting
  and notice units, five Desk units that run the shell and the language
  checker and refactor ratchets.
- Runs 20261214-135640.890-f7ba (the runner's 202 tests, five of them for
  the stack watch) and 20261214-140505.079-0ef1 (7 units that use the
  runner) for the journey gate.
- The fixes in 716fe49bb, b77930877 and 3d8093372 ran as plain pytest in
  slot 2 while another session's closing run held slot 1: 309, 67 and 48
  tests passed, and each new test failed on the files before its fix.

After the move:

- 9849f99ce: each Library case, run alone on the files before the fixes,
  failed; tool run 20261214-173038.066-1e73, 10 units passed.
- The closing run, 20261214-173334.289-2dd2 (--recorded --jobs 3 --memory
  3.5, with patterns for every test the branch adds or changes), from
  17:33 to 19:01: 286 units ran, 285 passed and none failed; one,
  MegaPad's test_live_net.py, skipped all its tests, as it does on a
  machine without the TAP device it needs, and has no pass on record. 794
  unchanged units were skipped. Up to three units ran at once, holding at
  most 1.9 GiB together, and nine ran alone: 11,777 s of unit time in
  5,243 s of wall time, while the journeys below and another session's
  tests used slot 2.

## Journeys after the move

Three journeys ran on 9849f99ce in the shipping form, modules in their
token forms on the ext4 system volume with the user volume, in slot 2
while the closing run held slot 1, so their times include sharing the
machine and the image build. Each one's final record held no difference.

| Journey | Result | Time | Peak aggregate memory | Core 0 steps |
|---|---|---|---|---|
| Desk with Pad, screen profile | PASS | 73.8 s | 928 MB (885 MiB) | 493,301,060 |
| Everyday through the command (--workspace, --journey-build) | PASS, all 74 stages | 348.8 s | 957 MB (913 MiB) | 9,573,222,454 |
| The physical Desktop journey | PASS | 141.7 s | 963 MB (918 MiB) | 1,911,005,946 |

Everyday's stage 74 is where the frame build's leak stopped the guest
before 3f2b837f0.

## Open for steps 2 and 3

The check covers the app shell's loop on core 0. A word that unbalances a
stack outside a pass, on another core, or in a task of its own, and a stack
that overflows within one phase before its check runs, stay unguarded until
step 2 gives KDOS stack limits that the hardware enforces, with -3, -4 and
-5 planned for a stack crossing its bounds, and step 3 checks callbacks
against their declared effects. The language checker's remaining standing
findings, sorted in checker-findings-20261214/SORT.md, are to be fixed
before the release.
