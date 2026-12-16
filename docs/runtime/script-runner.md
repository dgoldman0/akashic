<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# The script runner

The script runner runs a Practice's scripts (release plan item 5f): it
follows each approved script's change feeds, records each change as a run,
calls the script's step and makes every call the script asks for, under
the authority Desk's broker compiles from the script's own rows. A script
holds nothing and calls nothing itself; the runner holds its cursors, its
waiting changes and its run records, and the Practice holds none of them.
[practice-script.md](practice-script.md) covers how a Practice declares a
script and how a script's code reaches the machine.

Three modules make it up, under `akashic/runtime/scripts/`:

| Module | What it holds |
|---|---|
| `runner.f` | the runner: its scripts and watches, the run loop and the handler of `practice.script.run` |
| `store.f` | its store: each script's record and trigger cursors, and a file per run |
| `view.f` | the scripts screen's view of it, which Desk's scripts screen reads |
| `resident.f` | its component, `org.akashic.practice.scripts`, with a resident and no lens |

## The component and its resident

The runner is a component of its own, `PSCRIPTS-COMPONENT`, whose id is
`PSCRIPT-RUNNER$`. It has a resident, `PSCRIPTS-RESIDENT`, and no lens or
capability. An image whose Practice names scripts holds `resident.f` and
installs the component in Desk with `DESK-QUEUE-COMPONENT` before Desk runs
([desk.md](../tui/applets/desk/desk.md)); the image tool does both
(`toolchain/image/scripts.py`'s `RUNNER_MODULE` and `RUNNER_COMPONENT`).
Desk then trusts the component as it trusts a built-in applet's. The
Practice names it four times, and enrollment refuses a Practice with
scripts that leaves one out
([practice-script.md](practice-script.md#the-registry)): as a resident with
the notice role, as a source of scheduled work, as the handler of the action
`practice.script.run`, and in a lending row for the view of its scripts:

```toml
[[practice.lend]]
service = "org.akashic.practice.scripts-view"
component = "org.akashic.practice.scripts"
```

The resident needs a Practice (`RES-F-PRACTICE`). `PSRN-OPEN ( activation
runner -- status )` opens the runner over its activation record:
it takes the services Desk lends its instance (the scripts view, which is
the policy record; the scheduled-dispatch client; the registry; the request
bus; the bindings), makes a row for each script of the policy and a watch
for each trigger, opens its store in its home and brings the store to the
policy, registers its handler and gives the client its label word.
`PSRN-TICK ( runner -- changed? )` moves it on and answers whether what it
shows changed; `PSRN-CLOSE ( runner -- )` closes it. A runner without the
scripts view opens and does nothing; one whose store cannot be used opens,
and each script says why it cannot run.

## The store

`store.f` keeps the runner's records in its home (`PSST-` words), as checked
records written through a replacement (`akashic/utils/checked-record.f`,
`vfs-replace.f`), so a cut-off write leaves the last whole file:

- `/script-runner.bin` holds the store's identity, 32 random bytes drawn at
  its first save, the next run serial, the number of ended runs kept per
  script (32, as Daybook's store keeps), each script's record and each
  trigger's cursor. A script's record names its RID, the digest of its
  approved form, the permission the person granted and its revision, the
  record's own revision, which moves on when the approved form changes,
  and whether the person disabled it. A trigger's record names its
  script, its key, its cursor, the end its feed last gave, and whether its
  feed reported a gap, whether more changes waited than the backlog, and
  whether its cursor has its first place.
- `/script-runs/r<serial>` holds one run: its serial, phase (waiting,
  started or ended), outcome and reason, its script, its dispatch key, the
  change it serves and that change's identity, its trigger, its
  permission and revision, its kind (on time or by hand), when it was
  recorded, started and ended, its steps, calls and changes, its last
  note, what started it in typed JSON, and its log. A log entry names the
  call's operation by its place among the script's rows, its status, and
  whether it changed something or its result was suppressed; it never
  holds content.

One serial counts the store's runs and names each file. When the state
file is gone the serial continues past the last run file, and a store with
no state file takes its identity from its first run. Pruning keeps the
retain count of ended runs per script and never removes a run whose
outcome is indeterminate until the person has run it again.

## Scripts and their approval

The runner asks the broker how each script stands, with a request that
names no occurrence: the Practice, the store's identity, the script's RID
and record revision, the permission its record names, the digests of the
script's operands and triggers, its label as the title, when it runs in
words ("When Inbox reports added; by hand"), and its operands. As it opens
it asks the person, through the broker, to approve each script that has no
standing permission, and its notice says how many wait ("1 script waits
for your approval"). An answer is taken on the next tick: a permission
granted is recorded in the script's record. A script whose approved form
changed is asked about again; one the person refused or revoked waits
until the person approves it again (`PSRN-APPROVE`).

The client answers the permissions' generation (`SDSP-GRANTS`), so the
runner learns of a revocation without a timer: when it moves, each script
is asked how it stands again, and one no longer approved closes its
watches. The client keeps one label word per source (`SDSP-LABEL!`), and
the runner's names its scripts' permissions on Desk's list by their
labels ([scheduled-actions.md](../interop/scheduled-actions.md)).

## Watching a feed

While a script is approved and enabled, the runner holds one request of
each trigger's change feed open, under the watch authority the broker
compiles for that trigger alone (`SDSP-WATCH`): a facet with the trigger's
feed row, observe only, narrowed to the binding the trigger follows. The
runner copies the broker's Mandate and facet into a run record of its own
(`MRUN-NEW`) and gives the child Context back with the broker's release word
(`MRUN-LENT!`) when the watch closes. The feed's input is `after`, the
trigger's cursor, `limit`, the room left in the script's backlog, and `wait`
true; the scope fills the operand naming the bound resource. A trigger with
no cursor yet first asks with `limit` 0, and the end the owner answers
becomes its cursor, so a new script starts from now.

Every feed follows the change-feed contract
([change-feed.md](../interop/change-feed.md)): the owner answers
`changes`, `next`, `end` and `gap`, and each change is a map with its
`kind`, its cursor `at`, the `resource` it concerns with its
`domain_revision`, and the owner's own fields. The runner checks each
answer against the contract for the limit its request asked
(`CFEED-CHECK`) before it reads anything of it. Each change of a kind the
trigger names becomes a waiting run of its script, in order, and the
cursor moves to `next` once they are recorded. A change's identity is the
SHA3-256 digest of a tag, the trigger's key and the typed form of its
`at`, so a change already recorded is not recorded again. With more
changes waiting than the backlog, the trigger holds and the runner says so;
with `gap` true, it marks the trigger and says changes were missed. A watch
that fails, because a binding cannot be used, the owner is not running,
its answer is outside the contract or the store refused it, is blocked and
named in a notice, and is sent again when the components running change,
never on a timer. The notice for a binding that cannot be used names it
("Binding Inbox cannot be used, so script Scripted does not run."); for any
other reason it says the script stopped following the binding ("Script
Scripted stopped following Inbox; see its scripts screen"), and the
trigger's row on the scripts screen says why. An owner completes a held
request as cancelled when the runner asks, and before it closes.

## Runs

The runner hands the broker its oldest waiting run when no run goes, one
at a time across the Practice's scripts (`SDSP-SUBMIT`), with the run's
serial as the occurrence and its dispatch key (`SDSP-KEY` of the store's
identity, the script's RID and the serial). The broker compiles the run's
authority from the script's rows and calls the runner's handler, which
starts the run: it copies the Mandate and facet into a run record, takes
the child Context until the run ends, marks the run started in its file
and answers the run's key as its RID.

Each step, the runner calls the script's step word with `{ trigger,
state, result, left }` under `CATCH`. `trigger` is what started the run, as
its file keeps it: `{ kind, binding, feed, change }` for a change, or
`{ kind: "run-now" }` by hand. `left` holds the steps, calls, changes and
disclosure bytes the run has left. The answer is a map of `state`, `call`,
`done` and `note` and nothing else, at most the script's disclosure budget
as compact JSON. `call` names an operation by its place among the rows the
script holds, with its input. The operands the row's scope fills, such as
a bound collection with its revision and seal, are the runner's to name:
an input that names one, as a create naming a collection of its own
choosing would, is refused as denied by the scope ("The run's scope fills
collection; a script leaves it out"), and the script reads that at its
next step. The runner reads the rest of the input against the schema the
scope leaves to the script, and makes the call through the shared call
path (`DCALL-CALL`, [delegated-call.md](../interop/delegated-call.md))
under the run's record, which fills, seals and grants it as an Agent's
tool call is. A change enters the run's log, marked as sent, before it is
sent. The invocation id is the SHA3-256 digest of a tag, the script's RID,
the change's identity and the call's place in the run, so running a change
again repeats each call's identity.
The result reaches the next step as `{ ok: true, value }`, or as
`{ ok: false, status, error }` for a call the scope, the grant or the owner
refused; a no-effect replay reads as ok.

A run ends completed when its step says it is done; failed when the step
traps or answers a value outside the contract, or names an operation the
script does not hold or an input its schema refuses; ran out of its steps,
calls, changes, time or disclosure, where a call is made only while a step
is left to read its result; cancelled when the person stops it, its
permission is revoked or Desk shuts down; and indeterminate when a change
it sent was cut off. A run that changed something says so with its note
("Scripted: Noted a"), and one that did not complete says why ("Scripted
stopped: ran out: out of changes"). A run cut off before its end by Desk
stopping, whether Desk shuts down or the runner finds it left started
when it next opens, ends indeterminate when it had made a change or had
one in flight, and cancelled otherwise; the person may run either again.

## What the person does

These words act on a script by its place in the policy's Scripts table,
and on a run by its serial; the scripts screen's view calls them. Each
answers `PSRN-S-OK`, or `PSRN-S-INVALID`, `PSRN-S-STATE` or
`PSRN-S-STORE`.

| Word | What it does |
|---|---|
| `PSRN-APPROVAL ( i runner -- approval why )` | how script I stands: `PSRN-A-APPROVED`, `ASKING`, `NEEDED` or `UNAVAILABLE`, with a reason |
| `PSRN-APPROVE ( i runner -- status )` | asks the person again to approve a script that needs it |
| `PSRN-ENABLE ( on? i runner -- status )` | disables a script, which keeps its cursors and waiting runs and closes its watches, or enables it |
| `PSRN-RUN-NOW ( i runner -- status )` | records a run by hand, for a script whose row says `run-now` |
| `PSRN-RUN-AGAIN ( serial runner -- status )` | records a new run of an ended run's change; an indeterminate run run again is settled |
| `PSRN-STOP ( runner -- status )` | stops the run in progress, as cancelled by the person |
| `PSRN-SKIP ( i runner -- status )` | ends a script's waiting runs as cancelled by the person and moves each trigger to its feed's last end, forgetting a gap and a held backlog |

## The scripts screen

Desk shows the scripts on Alt+T ([desk.md](../tui/applets/desk/desk.md))
through a view the runner lends, so Desk names no script. The resident's
state holds the runner and, after it, its view (`view.f`, `PSRV-`), and the
resident exports the view's record under `PSCRIPT-SCREEN$` while it runs.
The record is the contract `runtime/practice-script.f` defines
([practice-script.md](practice-script.md#the-scripts-screens-view)): rows
of text, each row's actions, an action carried out, a revision and whether
a script needs the person.

In the list, each script has a row, "Scripted: approved", with its state:
approved, waiting for your approval, needs your approval, changed and
needing it again, its permission revoked, refused, or cannot run and why,
then "; disabled" and "; running" when so. Each of its triggers has a row,
"When Inbox reports added: 0 waiting", with "more wait than its backlog",
"changes were missed" or "blocked" and why when so. Each run the store
keeps of it has a row, newest first: "#1 completed - Noted a", or waiting,
running, or how it ended and why, "(by hand)" for one the person started,
and its note. A script's row offers Approve when it needs the person's
approval, Disable or Enable, Run now when its policy lets the person run it
and it is approved and enabled, Stop while its run goes, and Skip to now
while changes wait or a trigger holds or missed some, which its triggers'
rows offer as well. A run's row opens it, and offers Run again when it
ended any way but completed. A run opened shows "Run #1: completed - Noted
a" and a row for each call it made, "1. test.feed.note within Notes: ok, a
change": the operation, the bindings its row lies within, its status, and
whether it was a change or its result was withheld; its rows offer Back.

The view's revision is the runner's plus a count of runs opened and
closed, so Desk repaints the screen whenever what it shows changes. It asks
for the person's attention while a script waits for approval, changed
since it was approved, cannot run here, or follows a feed that is blocked,
and Desk's status field then reads `[Practice: script]`; a script the
person refused, revoked or disabled asks for nothing.

## Closing

As Desk shuts down, the broker cancels the runs in flight before any
resident closes, and the runner ends the run in progress as cancelled.
A call an owner still holds, the run's or a watch's, is given up with
`DCALL-ABANDON`: the request is cancelled, stops naming the call and
frees itself once its owner completes it, so nothing the runner frees
stays named by the bus. Then the runner withdraws its handler and its
label word, frees what it holds and closes its store.

## Checks

`local_testing/test_script_store.py` holds the store to its layout and
rules on a RAM volume; `test_ivjson_typed.py` the typed form a run keeps;
`test_practice_scripts.py` the development scripts, among them `scripted`,
which asks for the calls its change lists; `test_delegated_call.py` the
call given up while its owner holds it; `test_change_feed.py` the
change-feed contract each answer is checked against.
`test_script_runner.py` runs the runner in a linked Desk on the emulator
with a test owner whose feed follows the contract and holds a wait until a
change commits: approval refused and granted, a change leading to a note
and its notice, a call outside the script's scope refused at the grant, a
run out of its changes, a step that traps, one that answers outside the
step contract, an operation the script does not hold, Run again answered
as a replay, Run now, a script disabled and enabled, a backlog held and
skipped, a permission revoked and asked for again from the scripts screen,
the view's rows and actions with a run opened to its call, a run stopped
while its owner holds its call, a feed's answer outside the change-feed
contract blocking its watch, `[Practice: script]` while the script waits
for approval, and a teardown that gives back the heap and extended memory
it found.
`test_practice_script_journey.py` is the mechanism's own journey over
Library, in a linked Desk on the emulator run three times in one boot: a
Practice binds two Library collections, Inbox and Notes, and the
capture-note script follows Library's change feed over Inbox. It checks
the approval and its refusal; a capture filed into Inbox leading to one
note in Notes whose lineage names it; a call into Inbox refused by the
run's scope; Run again answered as a replay with no effect; a capture
filed while the script is disabled, run once it is enabled; revoking,
which stops it until it is approved again; a run Desk stopped before any
change, offered again and run, and one stopped after its change, left
indeterminate; and, once the Practice no longer runs Library's resident,
the watch blocked because Inbox's binding cannot be used, with its
notice, then sent again and held by Library's lens when the lens opens.
Each run's teardown gives back the stack, heap and extended memory it
found.
