<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Request-bus handler outcomes

`akashic/interop/request-bus.f` serializes capability dispatch through the
semantic owner. Policy, authority, target generation, expected revision, and
input-schema checks all complete before the handler runs. Handler results then
cross the output-schema and component-revision boundary while the same owner
guard remains held.

Two handler statuses are result-bearing:

- `CBUS-S-OK` reports a committed operation. The bus validates `CBR.RESULT`
  against `CAP.OUT-SCHEMA`, advances the component revision for state-changing
  effect classes, writes the resulting revision to `CBR.ACTUAL-REV`, and
  commits a running Agent Practice turn.
- `CBUS-S-NO-EFFECT` reports a completed operation that deliberately published
  no new owner state. The bus still validates and retains `CBR.RESULT`, writes
  the unchanged component revision to `CBR.ACTUAL-REV`, and never calls
  `CINST-TOUCH`. A running effectful Agent Practice turn becomes
  `PTURN-S-REJECTED`, records `CBUS-S-NO-EFFECT` in `PTURN.STATUS`, and receives
  its completion time in the same dispatch.

`CBUS-RESULT-BEARING? ( status -- flag )` is the public closed classifier for
these two outcomes. Adapters that translate owner results into another status
domain should use it to distinguish a typed no-effect receipt from an ordinary
failure, then inspect their application receipt to choose the precise external
status.

`NO-EFFECT` is not an authority or schema shortcut. A malformed output changes
the request result to `CBUS-S-FAILED` and frees the rejected value. Every other
non-result-bearing handler or bus status also frees `CBR.RESULT`; effectful
Agent failures follow the existing failed/indeterminate Practice-turn rules.

## Queue

`CBUS-POST` queues a request on the bus for `CBUS-PUMP`, which dispatches
queued requests in the order they were posted. The queue is a ring of
request addresses on the heap that doubles when it fills, 8 requests at
least, keeping their order, so only memory bounds how many requests wait.
When memory cannot hold a larger ring, the post answers `CBUS-S-NOMEM`,
counts the refusal in `CBUS.DROPPED` and leaves the request as it was, so
its requester may post it again. A request already queued, running or
deferred answers `CBUS-S-BUSY`. `CBUS-FREE` wipes and frees the ring with
the bus.

## Handler scope

A host may run every handler of a bus inside a scope of its own:
`CBUS-SCOPE! ( xt context bus -- )`. After every dispatch check the bus
calls `xt ( handler-xt instance context -- )` in place of the handler, and
xt executes `handler-xt` as the host runs that instance's own callbacks.
Desk gives its applet host's `AHOST-CALL-SCOPED`
([`../tui/applet-host.md`](../tui/applet-host.md)), so a handler runs in its
own applet's UIDL context and may set its own elements, whichever applet's
context was live when the request pump ran. A throw from the handler
unwinds through the scope and fails the request as it would without one.
`0 0 bus CBUS-SCOPE!` removes the scope; a bus without one calls each
handler directly.

## Deferred completion

A handler for long-running work may return `CBUS-S-ACCEPTED`: its owner keeps
the request and completes it later. Only an observe-only capability
(`CAP-E-OBSERVE`) may do this, because it publishes no owner revision and needs
no Practice turn. Any other effect class that returns `ACCEPTED` fails with
`CBUS-S-FAILED` and an error code of `CBUS-S-ACCEPTED`. All dispatch checks and
any authority consumption have already happened when the handler runs.

An accepted request keeps `CBR.STATUS` at `CBUS-S-ACCEPTED`, carries
`CBR-F-DEFERRED`, and stays busy. It cannot be reset, queued or dispatched
again, and its completion callback does not run yet. Its requester must not
free it until the callback has run. `CBR-DEFERRED?` reports the state, and the
requester asks for cancellation with `CBR-CANCEL` as usual.

The owner finishes the request with
`CBUS-COMPLETE-DEFERRED ( status request instance -- ior )`:

- `INSTANCE` must be the request's target, and `STATUS` a final status, not
  `ACCEPTED`. Otherwise the call returns `CBUS-S-INVALID` and changes nothing.
  It also refuses a request that is no longer deferred, so a request completes
  once.
- A result-bearing status crosses `CAP.OUT-SCHEMA` exactly as at dispatch. A
  malformed result becomes `CBUS-S-FAILED`, and the bus frees it.
- A result-bearing completion records the owner's unchanged revision in
  `CBR.ACTUAL-REV`.
- The requester's callback runs after the bus guard is released. The owner
  must not touch the request after the call.

An owner polls `CBR-CANCEL-REQUESTED?` and completes a cancelled request,
normally with `CBUS-S-CANCELLED`. An owner that is closing must first complete
every request it still holds.

## A request a router holds

A router may hold a request it was given before posting it, as Desk holds a
send for the person's review. While it holds the request, the request is
idle on no bus, and its requester treats it as in flight until its callback
runs, as for any posted request. When the router posts it, the bus takes it
as usual. When the router declines it instead, because the person refused it
or its asker withdrew it, `CBUS-DECLINE ( status request -- )` completes it
without a dispatch: the result is emptied, `STATUS` and the end time are
recorded, and the requester's callback runs. A request queued, running or
deferred on a bus is left alone.

The generic result and revision contract and the Agent turn terminal-state
contract are qualified separately and must be run sequentially:

```bash
python3 local_testing/test_request_bus_reentrancy.py
python3 local_testing/akashic_tui.py smoke \
  --profile practice-contracts --max-steps 800000000 --timeout 60
```
