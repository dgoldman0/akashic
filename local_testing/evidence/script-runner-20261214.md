<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# The script runner (2026-12-14)

Release plan item 5f, slice S4: the runner of a Practice's scripts
(`docs/runtime/script-runner.md`), its store, its resident, the
development script that checks it follows, and Desk's screen of the
scripts. The runner follows each approved script's change feeds, records
each change as a run before the broker sees it, calls the script's step
and makes each call the script asks for through the shared call path under
the authority Desk's broker compiles from the script's rows. The runner's
first checks were taken on Akashic b731ac597 with its changes applied; the
screen's checks, the costs, the profiles and the journeys on b59dce2fb over
main 74152bae6; Stop's checks on 211301302; and the closing run on
23e86bb1b, which adds Part 6's P6.10 over S4's commits; all with MegaPad
d3749d0b.

## The checks

`test_script_runner.py` builds a linked Desk with the runner, the
development script `scripted` and Daybook's realize module, over a
Practice that binds Daybook's document as `inbox` and two folders,
`notes` and `away`, and runs it on the emulator. A test owner, an entry
lens, answers a change feed over `inbox` that holds a request until a
change commits, a change narrowed to `notes` that answers a repeated
invocation as a replay with no effect, and a count. The driver ticks Desk
itself and checks, in 81 checks of the scenario and three of the
teardown:

- the runner opens with the Practice and asks the person, through the
  broker, to approve its one script, with its label and "When Inbox
  reports added; by hand", and says that one script waits; the person
  refuses, asks again, and grants it;
- the watch asks where the feed ends, then holds a wait from there, under a
  child Context the broker lends;
- a change whose plan makes a note completes, with one change in its log
  and the notice "Scripted: Noted a"; a note outside the script's scope is
  refused at the grant, logged as denied, and the script, told so, stops;
  three notes against a budget of two run out ("Scripted stopped: ran out:
  out of changes"); a step that traps fails as trapped; one that answers an
  integer fails as invalid; an operation the script does not hold fails as
  invalid with no call made; after each run the broker's count of lent
  Contexts is back to the watch's one;
- Run again of the first run repeats its call's invocation id, and the
  owner answers it as a replay with no effect; Run now completes with no
  call;
- disabled, the watch's request is cancelled and its Context given back;
  a change made meanwhile runs once the script is enabled;
- with five changes waiting and a backlog of three, three run and the
  trigger holds, with its notice; skipping to now moves its cursor to the
  feed's end;
- revoked, the script needs approval again, its watch closes and a later
  change does not run; approved again, it follows from its cursor, runs the
  change made meanwhile and holds a wait when Desk closes;
- Desk's teardown gives back the stack depth, the heap and the extended
  memory it found, but for the pages the boot volume's cache keeps, once
  the test frees its owner's changes and the development script's last
  answer, which are the test's.

The run took 49 seconds of wall time in slot 2 (`pytest-ad-r13`). With
the scripts screen (aaee634b0) the suite also reads the view's rows and
actions after the runs, opens run #1 to its one call and goes back, reads
Desk's status field while the script waits for approval and once it is
approved, and, after the revoke, opens the screen through Desk, has A ask
for the approval again and closes it, in 46 seconds. With Stop
(211301302), the test owner holds a count while asked to; a run asking for
it waits in its call, with the broker lending the watch's Context and the
run's; Stop through the view ends it cancelled by the person, the owner
gives the call up on its asker's cancel, the runner frees the call and
goes idle, and the broker lends one Context again: 121 checks of the
scenario and the teardown's three, in 46 seconds (`pytest-ad-stop1`).

`test_script_store.py` holds the store's layout and rules on a RAM volume
(11 tests), `test_ivjson_typed.py` the typed form read back (13),
`test_practice_scripts.py` the development scripts, `scripted` among them,
with its plan, its stop, trap and invalid entries and its note
(`test_the_scripted_script_asks_for_what_its_change_lists`), and
`test_delegated_call.py` a call given up while its owner holds the request:
it is cancelled, stops naming the call, gives its reservation and its run
back, and frees itself when the owner completes it, with the heap whole.

## What the checks found

- **A run started without its step word.** The handler copied the
  script's place but not its step word into the run, so the first step
  called address 0, which restarts the machine. The restarted boot found
  the files the first boot had written, a permission granted and a run
  started, and its own first check failed against them; the output of the
  first boot never reached the capture, since the restart discards what
  the UART had not sent. The store's files at boot, and a test probe that
  listed the volume at the top of the autoexec, showed what had happened.
  The handler now copies the step word, and a run with none traps without
  a call.
- **The development script read its entry's flags from the wrong cell.**
  `S" trap" OVER` named the string's address, not the entry, so trap and
  invalid were never seen; the checker accepts the word, whose stack shape
  is right. Its unit test found it; `2 PICK` names the entry.
- **The runner's text buffers were freed through their own address.** A
  free of the record's address, not the buffer it holds, ended the teardown
  with `XMEM-FREE: misaligned`; the test now takes that message as a
  failure marker.
- **The teardown kept what the module's scratch values held**, the last
  watch's arguments and step's input, which the close now frees.
- **A call an owner holds outlives the runner.** An owner that is a
  resident closing after the runner, or one that never completes, would
  still name the runner's call record. `DCALL-ABANDON` gives such a call up:
  the request is cancelled and frees itself once its owner completes it.
- **The screen's list took a cell that was not its own.** Its region,
  made and kept without a copy for the list, left `LST-NEW` to take a cell
  below its arguments, and the teardown's stack depth check failed; the
  region is passed as `LST-NEW` asks.
- **Desk looked the view up on every paint.** The costs below found the
  status field scanning Desk's service table for the runner's view as it
  painted, 6,312 cycles a paint in a Desk without scripts; Desk now finds
  the view once its residents open (b59dce2fb).
- **The wall-clock ledger did not name the runner.**
  `test_interval_timers.py` lists every module that reads the wall clock,
  with the reason each needs calendar time rather than uptime. The runner
  reads `DT-NOW-MS` in one word, `_PSRN-NOW`, once the clock is set, to
  stamp a run's record with when it was recorded, started and ended:
  calendar instants the store keeps across a restart. A run's time budget
  is its Mandate run's deadline, which `MS@` measures. The closing run
  found the entry missing; 9859228e3 adds it, and the runner's code is
  unchanged.

## The checker's counts

The library's ratchet gains 413 definitions with the runner, 409 of them
inferred. Four are not inferred, each for what the runner does by design:
the step word called under `CATCH`, in the word that catches it (an input
xt) and in the step that hands it the word its run keeps (an unknown one);
the release word of a watch's authority, called when its run record
cannot be made; and the client's label words, called from the table it
keeps. The scripts screen adds 96 definitions, 95 of them inferred: each
slot of the view's record declares the effect of the word it holds, and
only Desk's call of the export's getter, as for every service Desk looks
up, stays unknown. Finding the view once adds one more, inferred. No
finding or mismatch is added.

## What it costs

An Agent's tool call takes the same guest steps with S4 as without it.
`tool_call_steps.py` (session Z's notes) counted ten calls of each kind in
the native simulator, with PYTHONHASHSEED=0, on main 74152bae6 and on S4's
branch, each twice: ten unscoped observations take 2,592,664 steps, ten
scoped observations with the fill 5,355,144, and ten reviewed changes
1,709,084, the same on both trees. S4 adds `DCALL-ABANDON` to the call
path's module and calls it only as a holder closes.

The emulator gives the guest a cycle counter (`PERF-CYCLES`) and no step
counter, so the runner's own costs were read in guest cycles, inside
`test_script_runner.py`'s scenario, by a probe that wraps the runner's
resident's OPEN and TICK words before Desk runs (`measure_runner.py`,
session AD's notes):

| What | Calls | Guest cycles |
|---|---:|---:|
| The runner's OPEN, its store opened and brought to the policy | 1 a boot | 1,801,000 |
| Its first ten ticks, through the first look, the approval and the watch's first probe | 10 | 4,690,293 |
| A tick with nothing to do, the watch held | once a Desk pass | 1,911 |
| The whole scenario, 13 runs among 143 ticks | 143 | 166,655,797 |
| Desk's status value while it paints, with the runner | once a paint | 2,652 |
| of which the view's attention word | once a paint | 855 |
| Desk's lookup of the view in its service table | once as the residents open | 6,616 |
| A lookup of an id the table does not hold | | 6,312 |
| An empty word through the probe's loop, its own cost | | 36 |

Before b59dce2fb, Desk's status field looked the view up on every paint,
6,312 cycles a paint in a Desk without scripts; Desk now finds the view
once its residents open and reads one cell as it paints. An image whose
Practice names no script, which is every configuration fantasy-engine
ships today, holds no runner: its boot adds the policy's script view to
Desk's service table and one failed lookup as the residents open.

## The closing run

The closing run was shared with Part 6's P6.10, the Agent's citations,
built over S4's four commits: run 20261214-031741.528-a24d,
`run --recorded --jobs 3 --memory 3.5` with S4's patterns
(`test_script_runner`, `test_script_store`, `test_ivjson_typed`,
`test_desk_script_wiring_structure`) and P6.10's (`test_agent_citations`),
on Akashic 23e86bb1b, fantasy-engine f7e76ec, LM1 650c2d5 and MegaPad
d3749d0b, over 1,071 units. It ran 356 units in 1 hour 26 minutes: 354
passed, the runner suite among them in 50.9 seconds; MegaPad's
`test_live_net.py` skipped all its tests; and `test_interval_timers.py`
failed, beside other units and alone, on the ledger entry the runner
lacked. The other 715 units were skipped as unchanged since a pass on
record. With 9859228e3, `test_interval_timers.py` passes on S4's branch,
its six tests in 2.4 seconds (plain pytest, `pytest-ad-timers1`).

S4's own closing run on b59dce2fb, 20261214-021120.606-e8ea, was stopped
after 57 units, 56 passed and one whose tests all skipped, when the two
closing runs were joined: P6.10 changes interop modules that nearly every
unit loads, so a run after S4 alone would have been repeated nearly whole.

## The slice's other checks

The harness profiles the slice's modules reach that no pytest runs, with
agent-access, interop-construction-contracts, agent, agent-security and
agent-provider-ui-commands, ran by hand on b59dce2fb in slot 2: 30 of 31
passed. desktop-agent failed as it has on main since 2026-10-11, with the
same message ("Agent did not open Access before the reviewed tool
journey") and the same 34,855 bytes of output; the eight desktop-apt1-*
profiles the modules reach were left out, since the smoke driver refuses
them by design.

The journeys ran on b59dce2fb in the shipping form, in slot 2, while
closing run e8ea's three jobs ran in slot 1, and passed: Desk with the
Agent in 76.5 s (peak 868 MiB, the processes together 910 MB), Desk with
Library in 38.9 s (905 MiB, 949 MB), Everyday built and served through the
fantasy-engine command in 165.6 s (857 MiB, 901 MB), and the full physical
Desktop in 143.8 s (931 MiB, 976 MB). No configuration's Practice names a
script, so none of them holds the runner; they run Desk's ecosystem with
the slice's changes to Desk.
