<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Delegated calls

A delegated request is one the request bus receives under its agent
principal, on behalf of a run that holds its authority from a Practice: each
tool call an Agent run makes is one. Three interop modules carry such a run
and its calls, so that every caller makes them the same way:

- `akashic/interop/mandate-run.f`, the run record (`MRUN`): the run's
  frozen Mandate and capability facet, its budgets and what it has spent;
- `akashic/interop/run-grant.f`, the run's one-use grants (`RGRANT-ISSUE`);
- `akashic/interop/delegated-call.f`, the call (`DCALL`): one request at a
  time, from the operation a caller names to its measured result.

The Agent's tool gateway holds one call and makes every tool call through it
([provider.md](../tui/applets/agent/provider.md)). The Practice's script
runner, a later part of release plan item 5f, is to be the second caller
([practice-script.md](../runtime/practice-script.md)). What stays with a
caller is how it chooses an operation and how it names each invocation: the
Agent finds a tool by its id among the instances its run reaches, preferring
the focused one, and names a call by its runtime's run and the provider's
call id, while a script names its operation by its place among the rows it
holds.

## The run record

A run record owns copies of one Mandate and its facet
([capability-facet.md](capability-facet.md)); the facet comes last, and the
record is allocated for it. Neither changes, but for the facet's view of a
bound resource, which moves only to the exact state the run's own committed
change produced (`MRUN-STATE-ADVANCE`, below). `MRUN-NEW ( practice-head child-context mandate
facet -- run status )` checks that the four belong together: the Context
belongs to the Practice, the Mandate and the facet name that Practice and
the Context with its generation and epoch, the facet is the one the
Mandate names, and each entry's effects lie within the Mandate's.
`MRUN-FROM-AUTHORITY ( run-id profile service -- run status )` makes one
from what an authority service compiles
([run-authority.f](../../akashic/interop/run-authority.f)). A record owns
its child Context and frees it when it goes, unless the Context is lent
(`MRUN-LENT! ( release-xt release-context run -- )`): then it hands the
Context back through its owner's release word, as a scheduled run hands
Desk's broker the Context it compiled.

`MRUN-ACTIVE?` says whether the run may still act: its Mandate is active and
its deadline, the earlier of the Mandate's expiry and its time budget from
the run's start, has not passed. `MRUN-OP? ( target-id target-generation cap
required-flags run -- entry | 0 )` gives the facet entry that lets an active
run name an operation with the flags asked for. The budgets are counted
here: `MRUN-TOOL-RESERVE` and `MRUN-TOOL-REFUND` a call of the tool budget,
and `MRUN-DISCLOSE-RESERVE`, `MRUN-DISCLOSE-BYTES`, `MRUN-DISCLOSE-REFUND`
and `MRUN-DISCLOSE-LEFT` the bytes of results the run may disclose. Every
change of a record's counters and lifetime shares one guard, so two calls
on different cores cannot both spend the last unit of a budget.

A record counts its holders. `MRUN-FREE` closes it at once, so it grants
nothing more, and each call that holds it (`MRUN-RETAIN`) keeps its memory
until the last one releases it (`MRUN-RELEASE`).

## The grant

The bus lets a delegated request reach its owner only with a one-use grant
bound to that exact request: its epoch, principal, Context, target and
generation, operation and effects, expected revision, invocation, Practice,
Mandate, and the length and digest of its sealed operands. `RGRANT-ISSUE
( grant-flags facet-flags request run bus -- status )` issues one into the
request's handle when the run is active, its facet allows the request's
operation with the facet flags asked for, and the sealed operands lie
within the entry's scope
(`CFENTRY-SCOPE-ALLOWS?`); an operand outside it refuses the grant with
`CBUS-S-DENIED` and the scope error `RGRANT-SCOPE-ERROR$` on the request.
A grant of the observation class (`AGR-F-MANDATE-AUTO`) is only for an
operation that observes; one of the reviewed-commit class
(`AGR-F-REVIEWED-COMMIT`) needs a Mandate whose disposition commits, within
its commit window. A grant lasts a minute (`RGRANT-LIFE-MS`), and never past
the run's deadline. A request made with no run gets its grant without those
checks.

## The call

A call record is `DCALL-SIZE` bytes its holder owns, alone or inside a
record of its own, as the gateway holds one at its start. `DCALL-INIT ( bus
caller call -- )` makes it an idle call on a bus whose requests name
`caller`, a component instance, as their caller, or no caller when it is 0.
`DCALL-MANDATE! ( run call -- status )` binds a run, which the call retains,
and `DCALL-MANDATE-CLEAR ( call -- status )` releases it; both answer
`CBUS-S-BUSY` while the call has a request.

`DCALL-CALL ( instance cap args run-id invocation call -- status )` calls
capability `cap` of `instance`, which the caller found, with `args`, a value
the request copies, for the caller's run `run-id`, under `invocation`, the
request's 32-byte invocation id. Under a bound run it:

1. reserves a call of the tool budget, and the facet entry's result bound,
   or what the disclosure budget has left when that is less; an entry that
   lets the run disclose less than a JSON `null` is refused. Desk's compile
   gives the entry the bound the operation's owner states, narrowed by the
   policy's row ([desk.md](../tui/applets/desk/desk.md#the-agent-principals-authority));
2. copies the arguments and fills the operands the entry's scope determines
   (`CFENTRY-SCOPE-FILL`), so a caller leaves them out;
3. seals the arguments: their type-tagged canonical form's length and
   SHA3-256 digest, which review shows and the grant binds;
4. names the run's Context, epoch, Practice and Mandate, the caller, and the
   target's instance, generation and current revision;
5. has the run issue the grant a call gets at once: the observation class
   for an operation the facet lets the run observe on its own
   (`CFENTRY-F-AUTO-OBSERVE`), or the reviewed-commit class for a change
   the run may commit within an approved permission (`CFENTRY-F-APPROVED`);
6. posts the request, after releasing the call's guard.

The call is then `DCALL-S-QUEUED`. Any refusal on the way gives back what was
reserved and leaves the call idle. With no run bound, the call skips the
budgets, the scope and the grant, names the caller's Context and the bus
authority's epoch, and the bus's policy decides.

A change with neither grant waits for the person: the bus answers it
`CBUS-S-NEEDS-APPROVAL` and the call is `DCALL-S-APPROVAL`, its reservation
kept. `DCALL-RESOLVE ( approved call -- status )` answers the review.
Approval holds only while the sealed arguments still match what was shown
and are small enough to show whole (`DCALL-ARGS-REVIEWABLE?`); the run then
issues the reviewed-commit grant and the request goes on. Denial completes
the call as `CBUS-S-DENIED`. A caller shows what is reviewed through
`DCALL-ARGS-CANONICAL`, `DCALL-ARGS-BYTES`, `DCALL-ARGS-FINGERPRINT` and
`DCALL-ARGS-MATCH?`.

Completion, which the bus runs, measures the result as the compact JSON it
is disclosed in. The run keeps that charge and gets the rest of the
reservation back; a result over the reservation, or one that cannot be
encoded, becomes JSON `null` with the request's success kept, since the
owner may already have committed its effect, and the call's audit flags say
so (`DCALL-AF-SUPPRESSED`). The measuring buffer grows to the result and is
erased and freed after each measure. A request that succeeded
(`CBUS-S-OK`) for an entry the facet holds as a change the run commits
(`CFENTRY-F-REVIEW-COMMIT`) then moves the run's view of the bound resource
the change named to the exact state the owner's result gives
(`MRUN-STATE-ADVANCE ( args result entry run -- n )`, under the run's
guard, through `CFACET-STATE-ADVANCE`), so the run's next call fills the
state its own change produced. A change by anyone else leaves the view
where it was, and the owner refuses the run's next call as stale; a result
suppressed to null moves nothing. The call is then `DCALL-S-COMPLETE`, and
`DCALL.REQUEST` holds the status and result until `DCALL-CLEAR` makes the
call idle again. `DCALL-CANCEL` cancels the request in flight, and
`DCALL-FREE` frees what the call owns and releases its run; for a call
whose request is queued or waits for review it throws
`CBUS-E-DISPATCH-ACTIVE` and frees nothing.

A call's revision (`DCALL.REVISION`) counts its changes, and a holder may
count its own there: the gateway counts its catalog's refreshes with its
call's. Every call record shares one recursive guard, `DCALL-GUARD`, which
completion takes from inside the bus. A holder that keeps state with its
call changes it under the same guard (`xt DCALL-GUARD WITH-GUARD`), and no
word holds the guard while it enters the bus, so completion never meets the
opposite lock order. Request construction allocates, so `DCALL-CALL`
refuses a worker core before it reaches an allocator.

## A change within an approved permission

`CFENTRY-F-APPROVED` marks a facet entry whose changes commit within a
permission the person approved, so a call needs no review of its own; the
bus still sees a reviewed-commit grant, bound to the exact request. Desk's
compile of a script's run sets it, for the changes the script's approved
rows hold ([desk.md](../tui/applets/desk/desk.md)). An entry carries it only together with
`CFENTRY-F-REVIEW-COMMIT`, on effects that navigate, mutate or persist, and
never on destructive or external ones: `CFACET-ADD` refuses it otherwise.
The run's Mandate must still commit, so an approved entry under a read-only
Mandate is refused at the grant.

## Qualification

`local_testing/test_delegated_call.py` makes calls through a call record of
its own, without the Agent: an observation granted, posted, completed and
measured; an approved change that commits without review beside a reviewed
change approved and one denied; the scope's read schema and fill; a result
suppressed over its bound; refusals that leave the call idle and the budget
whole; an approved change under a read-only Mandate; the flag's place in the
facet; the run given back when the call is freed; and, in a second run, an
approved change whose result moves the run's view of the collection it
named, so a listing after it is filled with the new state and answered,
while a change from outside leaves the view where it was and the next
listing refused as stale. `test_agent_run_grant.py`
checks the grant, `test_run_authority.py` the run record, and the Agent's
suites, `test_agent_tool_scope.py` among them, the gateway's calls through
both remote providers.
