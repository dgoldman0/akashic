<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Practice scripts

A Practice may add scripts: small programs that act for its activity when
something they follow changes (release plan item 5f, decision 43). A
Practice declares each script in its policy and grants its authority there;
the script itself holds nothing. A script never calls an operation: the
script runner, a component of its own that Desk hosts as a resident, makes
every call a script asks for, under the authority the policy grants that
script, and keeps each script's cursors, waiting changes and run records.
The Practice holds no run, cursor, queue or result. A Practice declares
its scripts, enrollment checks them and writes them into the policy, Desk's
broker asks the person to approve each and compiles its authority, and the
runner ([script-runner.md](script-runner.md)) follows its change feeds and
runs it. A change feed is an owner's observation that follows the
change-feed contract ([change-feed.md](../interop/change-feed.md)); Library
publishes `library.collection.changes` and Streams publishes
`streams.delivery.query`.

`akashic/runtime/practice-script.f` is the registry through which a native
script's code reaches the machine, and names the runner's component.
This note covers the registry, how a description names a script, and the
image tool's catalog of the scripts it ships. The policy's tables are in
[practice-policy.md](practice-policy.md), the description's in
[practice-enroll.md](practice-enroll.md).

## A script is a step

A script is a function from one value to one value, its step, and the
runner is built to that contract. The runner calls the step with
what started the run, the state the script kept from its last step, the
result of the call it asked for last, and what the run's budgets have
left. The script answers with the state it keeps, the operation it asks
for next, by its place among the rows it holds, with its input, or none,
whether the run is over, and a short note for the run's history. The
runner reads each call against the operation's schema, fills the operands
the row's scope determines, seals them, issues the one-use grant and sends
the request, through the call path it shares with the Agent
([delegated-call.md](../interop/delegated-call.md)); the result reaches the
script at its next step, and [script-runner.md](script-runner.md#runs)
gives each value's keys. A step given
the same input asks for the same call, so running a change again repeats
each call's identity, and an owner answers a repeated create as a
no-effect replay.

## The registry

A native script is a Forth module in an Akashic package that registers its
step word when it loads, as an owner's realize module registers its realize
word ([practice-realize.md](practice-realize.md)):

```forth
: _SDONE-CODE$  ( -- a u ) S" org.akashic.script.devtools.done" ;
_SDONE-CODE$ 1 ' SCRIPT-DONE-STEP PSCRIPT-REGISTER
```

`PSCRIPT-REGISTER ( id-a id-u version xt -- )` registers XT, whose effect is
`( input -- output status )` over interop values
([value.md](../interop/value.md)), as the step word of the script whose
code id ID names, at VERSION, a positive number. It borrows the code id for
good, so a script passes a string its own definition holds, and a later
registration of a code id is found first. `PSCRIPT-FIND ( id-a id-u --
version xt )` answers the version and step word registered last for a code
id, or `0 0`.

A module states its version when it registers, and the person's approval
of a script names that version, so a module whose behaviour changes takes a
new one. Enrollment refuses a script whose code id no loaded module
registered, and writes the registered version into the policy's Scripts
table, so one policy names one exact version of each script's code.

`PSCRIPT-RID ( practice-id name-a name-u dst -- )` gives a script's RID:
the SHA3-256 digest of the Practice's RID, the tag
`org.akashic.practice.script` and the script's name. It lasts as long as
the name. The script's schedule permission names the script by it, as its
subject's schedule, and the ids of its runs' authority derive from it
([desk.md](../tui/applets/desk/desk.md#a-practice-scripts-authority)).

`PSCRIPT-RUNNER$ ( -- a u )` is the runner's component id,
`org.akashic.practice.scripts`. A Practice with scripts names it as a
resident in its manifest, as a source of scheduled work and as the handler
of the scheduled action `practice.script.run`
([scheduled-actions.md](../interop/scheduled-actions.md)), and lends it the
view of the policy's scripts, `PSCRIPT-VIEW$ ( -- a u )`,
`org.akashic.practice.scripts-view`, in a lending row; enrollment refuses
a description that names scripts without all four.

## The scripts screen's view

Desk shows a Practice's scripts, and acts on them, through a view the
runner lends under `PSCRIPT-SCREEN$ ( -- a u )`,
`org.akashic.practice.scripts-screen`, so Desk names no script and no
runner ([script-runner.md](script-runner.md#the-scripts-screen)). The view
is a record of `PSCV-SIZE` bytes over a context the runner keeps, made
with `PSCV-INIT ( context rows-xt row-xt actions-xt act-xt revision-xt
attention-xt view -- )` and checked with `PSCV-VALID? ( view -- flag )`.
Its words are called through the record:

| Word | What it answers |
|---|---|
| `PSCV-ROWS ( view -- n )` | how many rows it shows |
| `PSCV-ROW ( i view -- a u )` | row I's text, which stays put until the view's next call |
| `PSCV-ACTIONS ( i view -- mask )` | what row I offers: `PSCV-A-APPROVE`, `DISABLE`, `ENABLE`, `RUN-NOW`, `STOP`, `RUN-AGAIN`, `SKIP`, `OPEN` (a run to its calls) and `BACK`, one bit each |
| `PSCV-ACT ( action i view -- status )` | carries out an action row I offers: `PSCV-S-OK`, `PSCV-S-NOT-NOW` when the row does not offer it or its state refuses it, or `PSCV-S-STORE` when the scripts' records could not be written |
| `PSCV-REVISION ( view -- n )` | a number that moves whenever anything it shows changes |
| `PSCV-ATTENTION? ( view -- flag )` | whether a script cannot run for a reason the person must act on, which Desk shows as `[Practice: script]` |

## Declaring a script

A `[[practice.script]]` row names a script, the code id its module
registers, its engine and the budgets of one run; each
`[[practice.script.trigger]]` row after it names a change feed the script
follows; and each operation row the script may call names the script in
its `scripts` list, beside the Agent's presets in `presets`. A Practice
whose script follows the members added to a bound Library collection
declares it so, with the development script's code standing in for a
script of its own; the change feed it names is Library's
`library.collection.changes`, narrowed by its scope to the collection the
trigger follows.

```toml
[[practice.resident]]
component = "org.akashic.practice.scripts"
roles = ["notice"]

[practice.dispatch]
sources = ["org.akashic.practice.scripts"]

[[practice.dispatch.handler]]
action = "practice.script.run"
component = "org.akashic.practice.scripts"

[[practice.lend]]
service = "org.akashic.practice.scripts-view"
component = "org.akashic.practice.scripts"

[[practice.script]]
name = "notes"
label = "Notes for new captures"
engine = "native"
code = "org.akashic.script.devtools.done"
steps = 3
calls = 2
changes = 1
time-ms = 60000
disclosure = 65536
backlog = 32

[[practice.script.trigger]]
feed = "library.collection.changes"
component = "org.akashic.library.applet"
binding = "corpus"
kinds = ["added"]

[[practice.operation]]
component = "org.akashic.library.applet"
operation = "library.collection.changes"
effects = ["observe"]
scripts = ["notes"]

[[practice.operation.scope]]
key = "collection"
bindings = ["corpus"]
```

A script's name is its own in the Practice, by the place-name rule; it
names the script's cursors and its permission, so it stays the script's for
good. A script holds exactly the rows that name it. Its rows observe,
mutate and persist, and never navigate, since a script runs with no person
in front of it; destructive and external effects stay refused for every
holder. A trigger's feed must be an observation its script holds, narrowed
by a term over the binding the trigger follows, so a script learns of a
change only through an operation its own rows grant.

The budgets bound one run: `steps`, the calls of the step; `calls`, the
operations it calls, observations included; `changes`, those of them that
change something; `time-ms`, its wall time; and `disclosure`, the bytes of
results handed to the script. `backlog` bounds a trigger: how many changes
may wait before the script stops and asks. Each is a positive whole number,
written out. `run-now = true` lets the person start the script by hand.

## When the description changes

The update boot of a kept volume rewrites the policy when the description
changes and writes nothing else for scripts. It compares the description's
scripts with the policy the head pinned, by name, and its outcome line says
which are new, which ask for the person's approval again because their
code, version, rows, triggers or budgets changed, and which the description
dropped, such as `PRACTICE UPDATED scripts: notes changed, tidy dropped`.
The approval follows from the policy itself, as Desk's broker is to read
it: a script stands as changed until the person approves it again, a
trigger keeps its cursor while its feed, component and binding stay, and a
dropped script's permission stays on Desk's list, matching nothing, until
the person revokes it.

## The image tool's catalog

`toolchain/image/scripts.py` holds the scripts the image tool ships, by
code id, each with its module and step word, as `toolchain/image/desk.py`
holds the applets. A configuration's reader takes the code id of each
`[[practice.script]]` row, and nothing else of the table, refuses one the
catalog lacks, and composes the module of each script the Practice names:
the image holds it, and its boot loads it before Desk runs. A Practice that
names scripts also brings the runner's module (`RUNNER_MODULE`), and the
boot installs its component in Desk (`RUNNER_COMPONENT`,
`DESK-QUEUE-COMPONENT`). The image's enrollment boot loads every script
module the image holds, so the guest finds each code id registered
([configuration.md](../image/configuration.md)).

| Code id | Module | What it does |
|---|---|---|
| `org.akashic.script.devtools.done` | `scripts/devtools/done.f` | answers at its first step that the run is over, asking for no call: a script for checks of the mechanism |
| `org.akashic.script.devtools.scripted` | `scripts/devtools/scripted.f` | asks, step by step, for the calls the change that started its run lists under `plan`, each an operation's place among its rows with its input, keeping its place as its state, and is done after the last with the change's note; an entry may make the step trap or answer outside the contract: a script for checks of the runner |
| `org.akashic.script.devtools.capture-note` | `scripts/devtools/capture-note.f` | for a member added to the Library collection its trigger follows, reads it, asks for Library's status and creates a note titled as the member, "A note on" it, whose lineage names the exact version read, in the collection its create row is scoped to; a member titled "Here: ..." asks for its note in its own collection instead. Its rows, in order: the feed, `library.document.read`, `library.status` and `library.document.create`: a script for checks of the mechanism on Library |
| `org.akashic.script.delivery-draft` | `scripts/delivery-draft.f` | for a finished `delivered` entry on the destination its trigger follows (`streams.delivery.query`), reads that exact published Library document revision, asks Library for its `logical_generation`, strips any leading Markdown `# ` H1, and creates a plain-text Bluesky-sized draft (`<= 300` graphemes, `<= 3000` bytes) in the bound `drafts` collection with destination `org.akashic.streams/bluesky.post` and exact-version lineage. Its rows, in order: `streams.delivery.query`, `library.document.read`, `library.status`, and `library.document.create` |

Every script in the catalog passes Uroko's checker
([checker.md](../language/checker.md)) under the strict bar of release plan
decision 32: each word of its module has its stack effect worked out from
its code all the way down, no effect mismatches its stack comment, and the
step word's effect is `( input -- output status )`.
`local_testing/test_practice_scripts.py` holds the catalog to that bar, as a
test and a ratchet hold the rest of the library, until MegaPad's `uroko.f`
checks each definition on the machine as it closes. The checker proves the
stack contract, not containment: a native script is trusted code, as every
native applet is (decision 40), and code a person does not trust waits for
the sandbox engine.

The same test holds each shipped script's source digest for each version
its module has registered, in `local_testing/practice_scripts.json`, and
fails a source that changed under a version already recorded, since the
person's approval names the version.
