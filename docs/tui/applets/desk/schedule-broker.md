<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Desk's schedule broker

`akashic/tui/applets/desk/schedule-broker.f` (`SBRK-`) starts the
scheduled work a source hands over, Daybook in the development Practice,
and only work a user approved. It keeps the
[schedule permissions](../../../runtime/schedule-permission.md) and answers
the source through the
[dispatch contract](../../../interop/scheduled-actions.md#the-dispatch-contract).
A [handler](../../../interop/scheduled-actions.md#the-handler) for each
kind of action starts that action's runs: the component the Practice's
policy names for the action registers it through Desk. An Agent run's
authority comes from its permission alone; a Practice script's from the
script's rows in the Practice's policy, through the compile Desk uses for
an agent's preset (below).

A broker belongs to one Practice: its head, its root Context, and the
filesystem holding its permissions at `/schedule-perms.bin`. Neither the
source nor a handler sees the other. Desk lends the broker's client
record, as `org.akashic.interop.scheduled-dispatch`, to the components its
Practice's policy names as sources of scheduled work, and Daybook's
resident takes it; a handler gets plain requests and the authority the
broker compiled.

## Operations

```forth
SBRK-SIZE          ( -- bytes )
SBRK-INIT          ( place head context broker -- status )
SBRK-FINI          ( broker -- )
SBRK-VALID?        ( broker -- flag )
SBRK-STORE         ( broker -- store )
SBRK-CLIENT        ( broker -- client )
SBRK-HANDLER+      ( action handler owner broker -- status )
SBRK-HANDLER-      ( action owner broker -- )
SBRK-OWNERS!       ( xt context broker -- )
SBRK-SCRIPTS!      ( compile-xt say-xt context broker -- )
SBRK-TICK          ( broker -- )
SBRK-ASKING        ( broker -- id request | 0 0 )
SBRK-ANSWER        ( id allowed? now broker -- status )
SBRK-VET           ( request broker -- reason|0 )
SBRK-SAY-HELD      ( request index append context broker -- kind )
SBRK-REVOKE        ( rid broker -- status )
SBRK-IN-FLIGHT     ( action broker -- flag )
SBRK-ACTIVE?       ( broker -- flag )
SBRK-LENT          ( broker -- n )
SBRK-LABEL         ( rid broker -- address length )
SBRK-NOW           ( -- now )
```

`SBRK-INIT` takes a valid Practice head and its own root Context (the
Context's Practice must be that head), then opens the permissions in the
place. The
broker works whatever state the permissions are in, so a damaged file can
say why. The status is the store's: `SPERM-S-BLOCKED` for a file that
blocked the store, and `SPERM-S-INVALID` or `SPERM-S-STATE` for bad
arguments or a broker already open.

`SBRK-STORE` is the permission store, for listing. `SBRK-CLIENT` is the
client record a source of scheduled work takes. `SBRK-LABEL` names a
schedule by its RID with the label words the sources gave the client
(`SDSP-LABEL!`), the first that names it, or 0 0, for the screens that
list permissions, and
`SBRK-NOW` is the wall clock as those screens take it, in milliseconds,
or -1 while it is not set. The caller owns the `SBRK-SIZE`-byte,
cell-aligned broker and serializes every call; Desk calls it from its own
loop.

## Handlers by action

`SBRK-HANDLER+ ( action handler owner broker -- status )` registers a
handler record for a scheduled action, on behalf of `owner`, which alone
may withdraw it; the same owner registering again replaces its handler.
Desk registers one, with the component's trusted descriptor as its owner,
only for the resident of the component its Practice names for the action
([resident.md](../../../runtime/resident.md)). It answers in `SDSP-S-`
statuses:

| Answer | When |
|---|---|
| ok | The handler is registered. |
| invalid | No handler runs the action (only automatic actions are dispatched), the record is not a handler, or the owner is 0. |
| unavailable | The broker is closed. |
| refused | Another owner holds the action. |
| no memory | The table of handlers could not grow. |

`SBRK-HANDLER- ( action owner broker -- )` withdraws the owner's handler
for the action; a closed broker, an action with no handler and another
owner's handler are left as they are. The handlers are a table that grows
with them, and closing the broker drops it.

The broker calls the handler of a run's action. Start and vet take a
request, which names its action. Idle? is asked of the handler of a
waiting run's action. Status and cancel take a dispatch key: for a run the
broker remembers, its action's handler answers; for any other, each
handler is asked in turn until one knows the key, since a run of an
earlier session lives only in its handler's store. Models has no action,
and only Agent runs name a model, so the handler of Agent runs answers it.
A record that is missing, damaged or moved has no words, and a run whose
action has no handler cannot start.

### The Agent as the handler of Agent runs

The Agent's [dispatcher](../agent/dispatch.md) fills its own handler of
Agent runs: `ADISP-HANDLER-INIT ( dispatch handler -- )` makes the
dispatcher its context, and the dispatcher's own words its words. Each has
the stack the broker gives its handler's word:

| Handler word | The dispatcher's |
|---|---|
| start | `ADISP-START-UNDER` |
| status | `ADISP-STATUS` |
| cancel | `ADISP-CANCEL` |
| models | `ADISP-MODELS` |
| idle? | `ADISP-IDLE?` |
| vet | `ADISP-VET` |

`ADISP-START-UNDER` wraps the authority in a run record
([delegated-call.md](../../../interop/delegated-call.md)), which borrows the
broker's child Context and gives it back through the broker's release word
once the run has ended. The Agent's
[resident](../../../runtime/resident.md) registers the handler through
its activation record (`RES-HANDLER!`) as it opens, and withdraws it as it
closes; Desk registers it with the broker, under the Agent's trusted
component descriptor as its owner, only when the Practice's policy names
the Agent for Agent runs.

## The client

| Word | What the broker does |
|---|---|
| submit | Checks the request and starts its run (below). A dispatch key the broker already knows is answered as status, so one occurrence handed over twice is one run. |
| status | Answers a run it holds, and asks the handlers about any other. |
| cancel | Ends a waiting run itself, cancelled by you. A run that already ended at the broker is left as it is. It asks the run's handler to cancel any other run it holds, and the handlers in turn about a run it does not. |
| ask | Records an approval for Desk's user (below). |
| asked | Gives an approval's answer. |
| check | Says how a request that names no occurrence stands. |
| models | Asks the handler of Agent runs. |
| describe | Attaches the document a locator names through its owner, describes it as Desk itself, and lets it go at once. Desk's approval and Daybook's new runs show what it says. |
| watch | Compiles a script trigger's watch authority while the script's request stands approved (below). |
| grants | Answers the permission store's generation, which moves on with each grant and revoke, so a source knows when to ask again how its requests stand. |

### How a request stands

A request stands as `SPERM-MATCH` answers in Desk's Practice. One
exception: a permission whose limits differ from the ones the request's
operands carry has changed. The operand digest binds both, so they differ
only when the permission file was altered past its checks.

### Starting a run

A submitted request must be one `SDSP-REQUEST-OK?` accepts as a hand-over.
Anything else is invalid. The broker then:
1. Checks that the request's permission stands. If it does not, the run is
   blocked:

   | Standing | Reason |
   |---|---|
   | none | not approved |
   | withdrawn | revoked |
   | changed | changed |
   | another Practice | another Practice |
   | unavailable | Agent unavailable, or script runner unavailable for a script's run |

2. Attaches the document the request names, if any, for the run's start
   (below). One that cannot be attached ends the run.
3. Compiles the run's authority. A script's run gets it from Desk's
   compile (below); an Agent run's comes from its permission alone, never
   from a chat preset:
   - a new active child of the Practice's root Context, with no
     filesystem, bindings or facets;
   - a capability facet with no entries but, for a run with a document,
     two: describing and taking a snapshot of that one document,
     automatically, for what the permission lets it disclose;
   - a read-only Mandate for the Agent, with the permission's effects
     (none, or observing its document) and its time and disclosure
     limits, and no tool, memory or token budget.

   The Mandate's and the facet's IDs are SHA3-256 of the Practice, the
   activation's epoch, the dispatch key, the child Context's ID and
   generation, and a tag (`desk.schedule.mandate` or
   `desk.schedule.facet`). An authority that cannot be made, or a Practice
   head that is no longer valid, fails as an internal error; one memory
   cannot hold is blocked as out of room.
4. Offers the run to the handler of its action in an authority record
   (`SDSP-AUTH.`): the head, the child Context, the Mandate, the facet,
   the broker's release word with the broker as its context, and the
   caller, 0 for an Agent run. Then it releases the document, and frees a
   script run's facet, which the handler has copied.

An answer other than the five above blocks the run as its handler being
unavailable, the Agent or the script runner, as does a run whose action
has no handler.

### A Practice script's runs

Desk sets its words for scripts with `SBRK-SCRIPTS! ( compile-xt say-xt
context broker -- )`; a closed broker is left as it is. Desk's compile,
`( request trigger authority context -- outcome reason )`, checks first
that the Practice's policy holds the script the request names exactly as
the request names it: the operands the policy gives the script now are
the request's byte for byte, and the request's subject is the script's RID
(`PSCRIPT-RID`). A script the policy no longer holds so has changed, and its
run is blocked as changed; a subject that is not the script's RID, or a
trigger that is not one of the script's, is invalid. With `authority` 0 it
only checks. Otherwise, for `trigger` -1, it compiles a run's authority
with the compile Desk uses for an agent's preset
([desk.md](desk.md#a-practice-scripts-authority)), and for a trigger that
trigger's watch, into `authority`: its child Context, its facet, Desk's
instance as its caller, and the Mandate at the record's Mandate field, which
the broker points at its own. On a failure Desk has freed what it made. A
script run whose authority cannot be compiled ends as Desk says; without
Desk's compile no script runs, and the run fails as an internal error.

The broker owns what Desk compiled. It holds a run's child Context as it
holds an Agent run's, and frees the run's facet once start has answered. A
watch, which the runner asks for through the client's watch word
(`SDSP-WATCH`), compiles only while the request, which names no
occurrence, stands approved; any other standing is answered with nothing
compiled. Its child Context is lent, counted by `SBRK-LENT`, until the
runner gives it back with the release word, and its Mandate and facet stay
the broker's until its next compile of a script's authority, or until it
closes, so the runner copies them. A watch Desk cannot compile answers
invalid, or nomem for no room.

`SBRK-VET` checks a script's request with Desk's compile before it asks the
handler, so the approval says when the policy no longer holds the script
as the request names it. Desk's second word, `( request index append context
desk-context -- kind )`, says one operation of those the script holds, in
its capability's own words with the bindings it lies within;
`SBRK-SAY-HELD ( request index append context broker -- kind )` calls it for
Desk's approval: 1 for an observation, 2 for a change, or 0 when there is
no operation `index`, or no such word.

### A run's child Context

The broker owns every child Context it compiles. When start answers
anything but started, the handler has already dropped its references to
the Context, and the broker frees it at once. A run that started keeps
its Context with its handler until the run has ended and nothing of the
handler's refers to it any more; the handler then gives it back with the
release word, `( child release-context -- )`, and the broker frees it.
So the broker hears of every run's end, a cancelled run's too, and frees
each Context itself. `SBRK-LENT ( broker -- n )` counts the Contexts it
has lent and not yet had back. A Context given back after the broker has
closed, as a run it cancelled at shutdown ends, is freed all the same. When the broker blocks or ends a run itself, the response
names the request's permission and revision and Desk's Practice, and holds
no run and no summary. That way Daybook clears its approval only when the
refusal is about the permission it holds.

### A run's document

A run holds its document only while it starts. The broker attaches the
document with the Practice's root Context through the word Desk sets with
`SBRK-OWNERS!` ( locator binding result context -- status ), an
[`RACQ-ATTACH`](../../../interop/resource-acquisition.md) status. Desk's word
finds the document's owner in its
[owner directory](../../../interop/resource-owners.md), starting the owning
applet minimized when it is not running. The broker makes a
[resource client](../../../interop/resource-client.md) for the attachment
on the root Context and lends it to start. Once start answers, whatever
it answered, the broker releases the document. An owner that will not
release it yet is asked again at the start of each `SBRK-TICK`; one whose
owner has gone has nothing left to release.

| Attaching | The run ends |
|---|---|
| The approved version is gone, or the document changed under the same revision | stopped for review: the document changed |
| No room | blocked: out of room |
| No owners set, no such document, or anything else | blocked: document unavailable |

### Waiting runs

A run the handler answers waiting stays with the broker, holding a copy of
its request. Runs wait in the order they were handed over. Each
`SBRK-TICK` goes through them and offers a waiting run again, as above,
once no run of its action waits ahead of it and its action's handler is
idle. So a waiting run is checked again, and gets a freshly compiled
authority, only when it can start.
- A run that starts lets go of its request.
- A run the handler answers waiting again keeps its place, and the runs of
  its action behind it are not offered, so none of them can go first.
- A run that is refused, or that the handler ends without naming a run,
  ends at the broker, and the handler gives up its place.
- A run the handler ends while naming a run is the handler's. Status asks
  the handler about it.

### Remembering runs

The broker remembers the runs of this session until their source hears how
they ended:
- A waiting run answers waiting.
- A run the broker ended is told once, and then forgotten.
- A started run is asked about through its action's handler. It is
  forgotten once the handler says it ended in full, or that it knows no
  such run.

The handler keeps the record of each run it started, and the handlers are
asked in turn about a run the broker does not remember.

## Approvals

Ask takes a request that `SPERM-GRANTABLE?` accepts in Desk's Practice.
Anything else is invalid, and nothing is recorded. The broker keeps a copy
of the request and answers pending with the approval's id. Ids count up
from 1.

Approvals wait in the order they were asked for. `SBRK-ASKING` gives the
oldest one awaiting an answer, with its request; the pointer stays valid
until the broker is next called. Desk shows that request, and
`SBRK-VET` says why it could not run: a reason, or 0. A script's request
is checked first against the policy, as above; then the handler of its
action says. Without a handler, or one with no vet word, the Agent, or the
script runner, is unavailable.

If the same schedule of the same store is asked about again, the broker
withdraws the approval still awaiting an answer for it. An approval that
was already answered keeps its answer.

`SBRK-ANSWER` records the user's answer. `now` is the wall clock in
milliseconds, or -1 when it is not set.
- Allow grants the request's permission in Desk's Practice with
  `SPERM-GRANT`. If the store refuses the grant, the approval keeps
  waiting, and the status is the store's.
- Refuse records a refusal.
- An id that is unknown, or already answered, is `SPERM-S-NOT-FOUND`.

Asked answers pending while the user has not answered. After that it gives
the answer once, then forgets the approval:
- allowed, with the response naming the permission, its revision and the
  Practice;
- refused;
- gone, for an approval that was withdrawn, or that it no longer knows.

## Revoking, closing, and what is in flight

`SBRK-REVOKE` revokes a permission through the store. If that write fails,
the status is the store's and nothing else changes. Otherwise every run in
flight under the permission is cancelled, as revoked:
- a waiting run ends at the broker, and gives up its place;
- the handler cancels a run that started.

`SBRK-IN-FLIGHT ( action broker -- flag )` answers whether a run of an
action, or of any action for 0, is in flight: waiting, or started and not
ended as far as its handler says. Ended, too long to tell, or unknown all
count as over. Any other answer, or no handler, counts as in flight.
`SBRK-ACTIVE?` asks it for any action, and Desk's shutdown question names
what is in flight: an agent's run, a script's run, or both.

`SBRK-FINI` cancels every run in flight, because Desk shut down, in the same
way revoking does. It then frees what the broker holds, the table of
handlers with it, and closes the store. The handlers give back the
Contexts of the runs it cancelled as those runs end.

## Qualification

`local_testing/test_schedule_broker.py` runs on the native simulator over a
RAM filesystem, with a fake handler registered for Agent runs. The fake
keeps the child Context of a run it started until the test gives it back
through the broker's release word, as an Agent run's record does once the
run has ended. The suite checks:
- the lifecycle and its refusals;
- registering and withdrawing a handler, and a run whose action has none;
- approvals, their answers and order, and the one a repeated ask
  withdraws;
- grants the store refuses;
- each standing;
- every refusal before the handler is offered a run, including handler
  records that are not one;
- the authority a run gets, and its IDs against hashlib;
- each answer the handler can give;
- waiting runs, which start in order once the handler is idle and are
  checked again as they start;
- cancelling, revoking and closing;
- what counts as in flight;
- that the broker frees the child Context of a run that did not start as
  soon as start answers, with nothing it allocated left, and that of a run
  that started only once its handler gives it back, before or after the
  broker closed;
- with a stand-in for Desk's compile that records what it is asked: the
  authority a script run gets, its facet freed once start answers and
  nothing left of a run that did not start; Desk's refusal, no compile and
  no handler; the approval's check of a script; a watch compiled only
  while its request stands approved, lent until given back, and each of
  its refusals; what a script holds in Desk's words; and the runs in
  flight by action.

`local_testing/test_desk_script_authority.py` compiles a script's
authority through Desk's own compile and broker, in a linked Desk on the
emulator.

`local_testing/test_desk_schedule_agent.py` joins the broker to the
Agent's real dispatcher through `ADISP-HANDLER-INIT`, over a real runtime
and scripted provider, and asks and hands over through the client, as
Daybook does: a run approved, started and followed to its end, whose
child Context comes back to the broker as it ends; the model list; why a
schedule could not run; asking about one while another runs; a run
waiting behind chat; revoking a run, whose Context comes back as well;
and closing the broker with runs in flight, then asking a new broker about
them.

A sweep on 2026-10-11, while the broker had one handler, found that
disabling any one of 147 guarded behaviors of the broker, or of the 7 the
adapter sets, made a test fail, except one; the handlers by action and the
release of child Contexts came later and were not swept.
`SBRK-ANSWER` checks for an unknown id before it reads the approval. Without
that check, it reads the state of a null approval from low memory, which
happens not to say pending, so the answer is still not found.
