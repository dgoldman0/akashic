<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Caller-owned applet host

`akashic/tui/applet-host/host.f` contains the reusable mechanics for hosting
multiple `APP-DESC` children inside one TUI application. It is not a desktop,
window manager, catalog, or product service container.

The caller embeds one `AHOST-SIZE` state block and supplies:

- the live component registry and endpoint assigned to new child instances;
- a relayout callback;
- an owner-resource release callback; and
- a closed-slot projection callback.

An optional `AHOST-UIDL-READY!` callback plus opaque composition context may
attach an optional derived projection after UIDL load and initial region
assignment, before application init. This is an outer-composition hook into
UIDL-TUI's private attach seam; the host neither selects nor names the adapter.
A zero callback is the baseline configuration.

A host may also expose its caller-authored ordinary shell model through
`AHOST-SHELL-MODEL!` and `AHOST-SHELL-MODEL@`. The caller paints from that
immutable model, then calls `AHOST-SHELL-DRAW-COMPLETE`; an optional
`AHOST-SHELL-OBSERVE!` callback copies it synchronously after child and chrome
paint. This seam does not depend on the last active child UIDL context.
Passing a null model detaches before caller storage retires. See
[shell-model.md](shell-model.md) for the bank lifetime and ordinary model API.


Those callbacks carry the caller context stored by `AHOST-CONTEXT!`. The host
imports no applet and knows no service ID, catalog entry, package format,
hotbar, theme, or concrete layout policy.

The descriptor, registry, endpoint, callback execution tokens, and callback
context are borrowed and must outlive every hosted child. The host owns each
created component instance, slot, UIDL context, and retained UIDL file buffer
until rollback or close releases it. The relayout callback owns initial region
allocation and subsequent bounds updates. A linked child keeps the same region
descriptor identity for its lifetime, allowing the optional composition hook
to borrow that exact handle; the host frees it only after final detach.

The relayout callback is required before launch. A missing callback, or one
that returns without assigning a region to the new slot, is rejected with
`AHOST-LAUNCH-E-RELAYOUT` and fully rolled back before inline or file-backed
UIDL can load. The other callbacks may be zero when their facilities are not
present.

Host state is caller-owned, but operations are not reentrant. The module uses
shared operation frames internally, matching the single-threaded callback
model of the current TUI runtime; callers must not enter another host operation
from a host callback or interleave one across a yield.

## Owned mechanics

The host owns linked 120-byte `AHS-SIZE` child slots and their descriptor
instance, stable region handle, display state, monotonic host ID, UIDL context,
retained file buffer, dirty/revision state, close phase, persistent
application-init boundary, overlay flag, and the reason of a close the child
deferred to a question. It provides:

- transactional `AHOST-TRY-LAUNCH` with first-error-preserving rollback;
- fail-closed per-child and all-child close negotiation;
- source-safe, fail-closed finalization and retryable ordered host draining;
- focus, minimize, restore, list lookup and counts; and
- child mouse/key routing, ticking, dirty/revision tracking and painting.

Fault containment applies to transactional launch rollback, close negotiation,
ordered finalization, and draining. Event, tick, and paint callback throws
still propagate to the outer shell exactly as they did in Desk; this module is
not a per-child exception sandbox.

Normal launch does not install an app descriptor into a product catalog or
type policy. Desk performs `DESK-INSTALL` before calling the host and updates
its catalog only after a successful host launch. Likewise, the host invokes
Desk's injected callbacks during cleanup without importing Desk.

## Principal API

| Word | Stack | Purpose |
| --- | --- | --- |
| `AHOST-INIT` | `( host -- )` | Clear caller-owned state and start IDs at one |
| `AHOST-REGISTRY!` | `( registry host -- )` | Set the live-instance registry |
| `AHOST-ENDPOINT!` | `( endpoint host -- )` | Set the endpoint assigned to children |
| `AHOST-CONTEXT!` | `( context host -- )` | Set callback context |
| `AHOST-RELAYOUT!` | `( xt host -- )` | Set `( context -- )` relayout callback |
| `AHOST-RELEASE!` | `( xt host -- )` | Set `( instance context -- ior )` owner-release callback |
| `AHOST-CLOSED!` | `( xt host -- )` | Set `( slot-id context -- )` projection callback |
| `AHOST-UIDL-READY!` | `( xt context host -- )` | Set the neutral post-UIDL, pre-app-init composition hook |
| `AHOST-TRY-LAUNCH` | `( desc host -- id ior )` | Launch one already-installed descriptor transactionally |
| `AHOST-TRY-LAUNCH-OVERLAY` | `( desc host -- id ior )` | Launch a descriptor as an overlay slot |
| `AHOST-TRY-LAUNCH-MINIMIZED` | `( desc host -- id ior )` | Launch a descriptor as a minimized slot, with no tile and no focus |
| `AHOST-REQUEST-CLOSE-ID` | `( id reason host -- decision )` | Negotiate and, on ALLOW, finalize one child |
| `AHOST-REQUEST-CLOSE-ALL` | `( reason host -- decision )` | Negotiate every child without partial teardown |
| `AHOST-SHUTDOWN-PENDING?` | `( host -- flag )` | Whether the host's shutdown waits on its children's questions |
| `AHOST-QUIESCE-ALL` | `( host -- ior )` | Run `UTUI-QUIESCE` and then the descriptor barrier for each child |
| `AHOST-DRAIN` | `( host -- ior )` | Retire children in order, stopping when no safe progress is possible |
| `AHOST-FOCUS-ID` | `( id host -- )` | Focus or restore one child |
| `AHOST-MINIMIZE-ID` | `( id host -- )` | Minimize one child and select another visible child |
| `AHOST-RESTORE` | `( host -- )` | Restore the last minimized child |
| `AHOST-DISPATCH-KEY` | `( event host -- handled? )` | Route a key to the focused child |
| `AHOST-DISPATCH-KEY-ID` | `( event id host -- handled? )` | Route a key to one child, such as an overlay |
| `AHOST-DISPATCH-MOUSE` | `( event host -- handled? )` | Hit-test and route a child mouse event; focused child wins overlapping regions |
| `AHOST-TICK` | `( host -- )` | Tick eligible live children |
| `AHOST-SERVICE` | `( host -- worked? )` | Give each live child's UIDL document its pending media work (`UTUI-SERVICE`), run the descriptor's service (`APP.SERVICE-XT`) of each child whose instance asks for it (`CINST-F-SERVICE`, set with `CINST-SERVICE!`), in the child's context, and mark a child whose document or revision changed for repaint; at once false when no picture is decoding, no document view has work and no instance asks for service |
| `AHOST-PAINT` | `( paint-all fullframe host -- )` | Paint eligible visible children |
| `AHOST-FIND-INSTANCE` | `( instance host -- slot \| 0 )` | The live slot holding an instance |
| `AHOST-CALL-SCOPED` | `( xt instance host -- )` | Run xt as the instance's own callbacks run: activated, in its slot's UIDL context, a repaint it asks for marking the slot |

`AHS.*` words expose slot fields needed by a concrete layout/chrome owner.
They do not transfer ownership. Host lifecycle operations remain owner-core
work because app callbacks can throw, yield, or request close.

### Deferred closes and the host's shutdown

A child that answers a close request with `APP-CLOSE-D-DEFER` usually asks a
question first, such as whether to discard unsaved work. The slot remembers
the request's reason until that question is answered. While the question is
open, a later close request does not ask the child again: it defers, and a
shutdown's reason (`APP-CLOSE-R-HOST-SHUTDOWN`) replaces the remembered one.

A quit the child asks for from its answer becomes a close request for its
slot, as any quit from the child does, and the child, having agreed, closes.
When its dialog closes without that quit, the close is declined.

`AHOST-REQUEST-CLOSE-ALL` with `APP-CLOSE-R-HOST-SHUTDOWN` that defers leaves
the host's shutdown pending (`AHOST-SHUTDOWN-PENDING?`). Each child that then
agrees closes at once, and when the last child still asking agrees, the host
calls `ASHELL-QUIT`, so its owner asks to close every child again and goes on
with its shutdown. A child that declines abandons the shutdown: no further
quit follows, and another child's open question answers only that child's own
close. The shutdown also ends whenever a close of every child allows or
cancels.

Each slot advances independently through `LIVE`, `QUIESCING`, `QUIESCED`,
`SHUTDOWN-CLAIMED`, and `DETACHED`. Quiesce first makes the slot noncallable,
then calls `UTUI-QUIESCE` and optional `APP.QUIESCE-XT` in that order.
`QUIESCED` is published only after the final UCTX save also succeeds. Refusal
leaves the complete linked slot and exact borrowed graph intact. Shutdown is
claimed before arbitrary application code and is never repeated;
`UTUI-DETACH`, the sole public final detach for both projection and document,
must succeed before unlink, notification, or any owned-resource release.

`AHOST-TICK` ticks each live child that is dirty, or that asks to be ticked
while clean (`APP-F-TICK-WHEN-CLEAN`). A child whose instance a caller
touched (`CINST-TOUCH`) since it was last painted is dirty; a shown one that
turns dirty so asks the shell to paint, once, so a change that came between
passes, such as a reply that completes a request, is drawn in the next pass.
A child that touches its own instance while it ticks, to have a change of
its own drawn, or whose tick marks a UIDL element or changes a widget, which
asks for a paint, is marked dirty at once and asks the shell to paint, so the
paint that follows the tick in the same pass draws it. A dirty child that has
not been painted, such as a minimized one, does not ask again.

Code that runs for a child from outside its callbacks, such as a capability
handler the request bus calls from its owner's tick, would otherwise run in
whichever child's UIDL context is live, and the elements it set would be
that child's. `AHOST-CALL-SCOPED` runs it as the child's own callbacks run:
activated and in its slot's UIDL context, with a repaint its UIDL asks for
marking the slot dirty. A child context live before is live again after,
even when xt throws; with none live before, the slot's context stays
current, as after a paint. An instance that no live slot with UIDL holds,
such as the host's own, runs xt as it is. A request bus takes it as its
scope ([`../interop/request-bus.md`](../interop/request-bus.md)).

Ordinary layouts keep child regions disjoint. A concrete owner may overlap
them for presentation, as Desk does in full-frame mode. In that case pointer
hit-testing tries the focused visible child first, matching key routing and
paint ownership; otherwise list order determines the first containing slot.

A child launched with `AHOST-TRY-LAUNCH-MINIMIZED` starts as a minimized
slot, as the user would leave one: it runs, is ticked and has its document,
but takes no tile and no focus. It lays out as a running slot while its INIT
runs, so it has a region to load its UIDL into, and then gives up its tile.
It is not the slot `AHOST-RESTORE` restores next, which stays the one the
user last minimized; focusing it by its ID restores it.

An overlay slot, launched with `AHOST-TRY-LAUNCH-OVERLAY`, is a child the
owner places above the others, such as Desk's catalog launcher. The owner's
relayout gives it a region like any child. `AHOST-PAINT` paints overlays after
every other slot, even in full-frame presentation, inside `DRW-OVERLAY`, so
any document beneath falls back to residual output wherever the overlay
covers it, unless the renderer puts the overlay in a layer above it; the
rich adapter passes over the overlay's own document, the final writer of
its cells. An overlay repaints completely (`ASHELL-REPAINT-CHILD`)
whenever it is dirty or a slot below it painted in the same pass. Pointer
hit-testing tries overlays first, the later one on top. An overlay never takes
focus: `AHOST-FOCUS-ID` and `AHOST-MINIMIZE-ID` refuse it, a press on it does
not focus it, and its owner sends it keys with `AHOST-DISPATCH-KEY-ID`. Its ID
comes from a separate range counting down from -2, below the failed-launch ID
-1, so opening an overlay never changes the numbers ordinary children receive.

A pointer press goes to the child under it and is held there: that child's
drags and release follow it even after the pointer leaves the tile. A
primary press, or a text position that places a caret, also focuses the
child. The event then goes to the child's `APP.EVENT-XT` first, as keys do,
because an application paints overlays such as its prompt above its UIDL
elements. The handler takes only events for those overlays and returns the
rest, and `UTUI-DISPATCH-POINTER` then hit-tests, focuses, and forwards to the
mounted widget under the press.

`AHOST-SHELL-OBSERVER@ ( -- callback context )` lets optional consumers avoid
replacing another observer. `AHOST-STORAGE-DISJOINT? ( address bytes -- flag )`
protects the host module's scratch; the caller separately protects each live
host, slot and component state. See [shell-snapshot.md](shell-snapshot.md) for
the completed top-level consumer and its explicit install/uninstall lifetime.
