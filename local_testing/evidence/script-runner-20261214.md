# The script runner (2026-12-14)

Release plan item 5f, slice S4: the runner of a Practice's scripts
(`docs/runtime/script-runner.md`), its store, its resident and the
development script that checks it follows. The runner follows each
approved script's change feeds, records each change as a run before the
broker sees it, calls the script's step and makes each call the script
asks for through the shared call path under the authority Desk's broker
compiles from the script's rows. These notes were taken on Akashic
b731ac597 with the runner's changes applied, and MegaPad d3749d0b.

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

The run took 49 seconds of wall time in slot 2 (`pytest-ad-r13`).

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

## The checker's counts

The library's ratchet gains 413 definitions, 409 of them inferred. Four
are not inferred, each for what the runner does by design: the step word
called under `CATCH`, in the word that catches it (an input xt) and in
the step that hands it the word its run keeps (an unknown one); the
release word of a watch's authority, called when its run record cannot be
made; and the client's label words, called from the table it keeps. No
finding or mismatch is added.
