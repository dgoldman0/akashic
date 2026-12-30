<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# akashic/tui/applets/desk/desk.f — TUI Multi-App Desktop

**Prefix:** `DESK-` (public), `_DESK-` / `_DTH-` / `_HB-` / `_DHBAR-` (internal)  
**Provider:** `akashic-tui-desk`  
**Location:** `akashic/tui/applets/desk/desk.f`  
**Dependencies:** [`app-shell.f`](../../app-shell.md),
[`applet-host/host.f`](../../applet-host.md), [`app-desc.f`](../../app-desc.md),
[`uidl-tui.f`](../../uidl-tui.md), [`screen.f`](../../screen.md),
[`region.f`](../../region.md), [`draw.f`](../../draw.md),
[`keys.f`](../../keys.md), [`color.f`](../../color.md),
[`toml.f`](../../../utils/toml.md), [`app-catalog.f`](../../app-catalog.md),
`app-loader.f`, `app-builder.f`,
[`tls-trust-registry.f`](../../../net/tls-trust-registry.md),
[`external-io.f`](../../../net/external-io.md),
`liraq/uidl.f`

## Why `applets/`?

Most Akashic TUI modules are standalone composable components — each
one provides a self-contained service.  Modules in `applets/` are
*applets*: APP-DESC applications hosted by
[`app-shell.f`](../../app-shell.md) (or by the desk itself).  They
are not independently composable components but complete applications
that depend on the shell lifecycle.

## Overview

Multi-app desktop with dynamic tiling.  Runs as a **normal APP-DESC
applet** inside [`app-shell.f`](../../app-shell.md) — no private
event loop.

The desk delegates all terminal ownership, event dispatch, paint
cycling, and tick timing to the shell:

## Ownership boundary

Desk owns applet installation and catalog policy, tiling/chrome, product
activation sequencing, service composition, typed routing, review surfaces,
and the machine external-I/O lifecycle. Generic child lifecycle, focus state,
UIDL context handling, and dispatch live in the caller-owned
[`applet-host/host.f`](../../applet-host.md). Desk does not own Library records, Daybook
content or time semantics, Agent threads, Grid workbooks, Streams sources or
observations, Practice bindings/authority, or another applet's parsing and
storage merely because it constructs or retains a service. The parts of
an applet package that run while Desk runs are that package's
[residents](../../../runtime/resident.md), which Desk hosts without naming
them.

A focused tile, active applet, selected row/date/cell, handler match, resource
discovery result, or Practice binding is not a mutation target and is not
authority. Consequential routed calls carry the exact domain owner, stable
resource/qualified locator, expected domain revision, and complete operands.
Create/import uses its separately sealed owner/catalog precondition and
idempotency key. Desk may resolve such a durable name to activation-local
services and bindings for a call, but it never persists an `LBIND`, live grant,
component pointer, or XIO handle as domain identity.

## Architecture

```
  app-shell.f           (terminal via term-init.f, event loop, paint cycle)
    └── DESK-DESC       (APP-DESC callbacks)
          ├── Desk policy      → catalog/install, tiling, chrome, services
          └── AHOST state      → child lifecycle, focus, dispatch, UIDL
```

\* Background fill only runs when `_DESK-BG-DIRTY` is set (init,
relayout, resize).  `UTUI-PAINT` only redraws dirty UIDL elements, so an
unconditional fill would wipe content that clean elements wouldn't
repaint.  The flag ensures: fill runs → all elements are dirty (from
relayout) → full repaint over the fill.  Normal paint cycles skip
the fill entirely.

Sub-apps are isolated via per-app **UIDL context** buffers (115,968 bytes,
approximately 113 KiB, each), which save/restore 29 UIDL scalar values and
13 pool arrays. That state now includes the context-owned mounted-canonical
relation head/count and source generation/next-key pool. Semantic
type-definition authority remains in core UIDL modules, not per-applet context
or Desk state.

## Tiling Algorithm

Given **N** visible apps and usable area **W × H** (H = SCR-H − 1 for taskbar):

- **V-pref** (default): `cols = ceil(√N)`, `rows = ceil(N / cols)`
- **H-pref**: `rows = ceil(√N)`, `cols = ceil(N / rows)`
- Tile size: `tw = (W − (cols−1)) / cols`, `th = (H − (rows−1)) / rows`,
  never less than zero
- Last column/row absorbs remainder pixels
- Every visible app gets a tile: relayout walks the slot list itself, with no
  table of visible slots to bound it
- 1-cell dividers drawn between adjacent tiles

Toggle with `DESK-TOGGLE-VH`. Full-frame mode (`DESK-FULLFRAME!`) gives the
focused app the entire usable Desk area and hides its live peers from paint;
the peers retain their ordinary regions and continue ticking. Changing focus
while full-frame is active transfers the expanded region to the new focus.
Each linked child keeps one stable region descriptor; relayout and full-frame
changes update its bounds in place.

Desk communicates only document lifecycle to UIDL-TUI. Before a minimized
child's region may become irrelevant it restores that child's UCTX and calls
`FALSE UTUI-VISIBLE!`. For each visible child, relayout preserves the order
`UTUI-RGN!`, `UTUI-RELAYOUT`, then `TRUE UTUI-VISIBLE!`. Desk does not know
whether an optional projection adapter is installed.

## Slot Structure

The embedded applet host owns one heap-allocated 104-byte `AHS` slot per
sub-app, linked in a singly linked list. Slot IDs are monotonic
(1, 2, 3, …). Desk reads these public fields to assign regions and paint
chrome; it does not implement a second slot lifecycle.

| Offset | Field | Description |
|--------|-------|-------------|
| +0 | `DESC` | APP-DESC pointer |
| +8 | `INST` | Generic component instance |
| +16 | `RGN` | Region handle (0 if no region) |
| +24 | `STATE` | 0=empty, 1=running, 2=minimized, 3=focused |
| +32 | `UCTX` | UIDL context pointer (0 = no UIDL) |
| +40 | `HAS-UIDL` | Flag: app has UIDL? |
| +48 | `NEXT` | → next slot in list (0 = tail) |
| +56 | `ID` | Unique slot ID |
| +64 | `UIDL-BUF` | Shell-loaded UIDL file buffer (0 = none) |
| +72 | `DIRTY` | Child surface needs repaint |
| +80 | `SEEN-REV` | Last painted component revision |
| +88 | `CLOSE-PHASE` | LIVE, QUIESCING, QUIESCED, SHUTDOWN-CLAIMED, or DETACHED |
| +96 | `INIT-STARTED` | Persistent application-init lifecycle boundary |

## ASHELL-QUIT Interception

When a sub-app calls `ASHELL-QUIT`, the generic child dispatcher used by
`DESK-EVENT-CB` intercepts it via the public shell API:

1. Checks `ASHELL-QUIT-PENDING?` (returns true when quit is pending)
2. Calls `ASHELL-CANCEL-QUIT` (re-arms the event loop)
3. Calls `DESK-REQUEST-CLOSE-ID` with `APP-CLOSE-R-QUIT`
4. Returns −1 (consumed) to the shell

ALLOW shuts down and removes the tile.  CANCEL and DEFER preserve its entire
slot, component instance, and UIDL context.  The request and later shutdown
callbacks both run with that child's UIDL context and activation binding live.
Context entry, callback, save, and exit are fault boundaries: any failure while
negotiating is normalized to CANCEL, and the host attempts to leave the child
context before returning. If deactivation fails, the host does not forget or
release the UCTX; it preserves the exact live association for a later retry.

Closing Desk itself is two-phase.  `DESK-REQUEST-CLOSE-CB` queries every
child with `APP-CLOSE-R-HOST-SHUTDOWN` without destroying any of them.  CANCEL
wins over DEFER, and DEFER wins over ALLOW.  Only an all-ALLOW pass lets the
shell enter its pre-close `DESK-QUIESCE-CB`. That callback delegates only to
`AHOST-QUIESCE-ALL`; it must succeed before app-shell closes an optional
terminal owner or calls Desk shutdown. For each initialized child, the generic
host calls `UTUI-QUIESCE` first and then invokes its optional
`APP.QUIESCE-XT`; only both barriers and the final context save succeeding
advance the slot to `QUIESCED`.

A child quiesce refusal stores a noncallable retirement phase and preserves
the exact linked slot, CINST, UCTX, region, UIDL buffer, and projection
attachment. Desk excludes such a slot from tiling, full-frame selection,
activation, relayout, event, tick, and paint paths, and does not mutate its region. After
terminal close succeeds, `DESK-SHUTDOWN-CB` drains the already-quiesced slots.
`UTUI-DETACH`, the sole public final detach for both projection and document,
must succeed before host unlink or any child release; a refusal is a hard gate
before Desk interoperability or Practice teardown. App-shell then quarantines
the complete Desk instance and runs no later destructor.

## Theme System

The desk has 15 colour slot variables (`_DTH-*`) controlling the
desktop background, taskbar, active/minimized/pinned entries, dividers,
and clock.  `_DESK-THEME-DEFAULTS` sets a dark-blue palette.  All slots
can be overridden via a TOML config file under `[desk.theme]`.

| TOML Key | Slot | Default |
|----------|------|---------|
| `taskbar-fg` | Normal taskbar text | 15 (white) |
| `taskbar-bg` | Taskbar background | 17 (dark blue) |
| `active-fg` | Focused slot label | 0 (black) |
| `active-bg` | Focused slot background | 12 (bright blue) |
| `minimized-fg` | Minimized slot label | 8 (dark gray) |
| `minimized-bg` | Minimized slot background | 17 |
| `pinned-fg` | Hotbar pinned entry text | 244 (medium gray) |
| `pinned-bg` | Hotbar pinned background | 0 (black) |
| `divider-fg` | Tile divider lines | 240 (bright gray) |
| `divider-bg` | Divider background | 0 |
| `clock-fg` | Clock text | 14 (cyan) |
| `clock-bg` | Clock background | 17 |
| `desk-bg` | Desktop background (layer 0) | 17 |

Colour values are parsed by `TUI-PARSE-COLOR`: CSS named colours,
`#RRGGBB`, `#RGB`, or raw 0–255 xterm-256 indices.

## Durable Catalog, Hotbar, and Launcher

Desk owns one bounded catalog at `/app-catalog.bin` in Desk's own home
(`PACT-STORE-PLACES`, [places](../../../utils/fs/places.md)).  The catalog copies applet
identity, title, version, and installed-manifest path and durably records the
enabled, pinned, and quarantine flags.  Each of the image's built-ins becomes
a row with the flags the boot installs it with, enabled and built-in, and a
row the catalog already holds keeps its own.  No row says what opens: the
Practice decides that ([entry lenses](#entry-lenses)).
The hotbar shows the first twelve of the lenses the Practice's manifest
offers, in the manifest's order, each through its catalog row, and then of
the catalog's own pinned rows the manifest does not offer, such as a package
a person built and pinned: `<Label>` is available, `[Label]` is running,
`(Label)` is disabled, and `!Label!` is quarantined or failed.  Closing an
applet clears only its live slot; its cached descriptor remains available for a
fast relaunch during the same Desk session.

The running-slot labels at the left edge of the taskbar are also live pointer
targets.  Painting and hit-testing use the same exact label builder, including
the focused `*` and minimized `~` suffixes. Desk measures the running and
pinned names after allowing for the status, numbers, marks and gaps. If
the full names do not fit, Desk divides the remaining cells equally and
shortens each name at a grapheme boundary. The full title stays in the
shell model. The label buffer grows as needed. Desk leaves the model
unbuilt if allocation fails and frees the buffer at shutdown.

While Desk runs, an input anywhere on it that refuses text says why in a
notice (`INP-REFUSE-XT`): "This field is full" when its fixed buffer is full,
or "Not enough memory for that text" when memory cannot hold the text of an
input that grows, such as an applet's command bar.  A left press on one of those labels
focuses that exact slot and restores it first if minimized.  The one-cell
separators between labels are inert.  This does not yet make pinned catalog
entries pointer-launchable; their keyboard/launcher behavior is unchanged.

The taskbar's right end shows Desk's status field, `[label: value]`, one
cell before the row's edge. Desk's own warnings about the Practice come
first: `[Practice: recovery]` or `[Practice: fallback]` while the Practice
is in recovery or fallback, `[Practice: policy]`, `[Practice: manifest]`
or `[Practice: binding]` when the policy, the manifest or the binding record
the head pins is missing or damaged, `[Practice: binding]` too when a place
the Practice binds cannot be used or its folder was missing and made again,
`[Practice: resident]` when a resident that should run did not open,
`[Practice: lens]` when an entry lens did not open, or not on the binding
its row names, and `[Practice: script]` when a script cannot run for a
reason the person must act on: it waits for approval, changed since it was
approved, cannot run here, or follows a feed that is blocked, as the script
runner's view says (Alt+T shows which). Otherwise the field is
the one the
[resident](../../../runtime/resident.md) the Practice gives the status role
publishes, if any: in the development Practice the Agent's, such as
`[Agent: ready]`, with `working`, `review` while a request waits for
approval, `offline`, `error`, `cancelled` or `expired`, and `history error`
when its store failed. Desk keeps the field's room before it lays out the
taskbar's entries, which end one cell clear of it, so a row too full for
every entry still shows the field. Desk's shell model carries it as a
status field with its severity, so a renderer that draws status fields
shows it as one ([shell model](../../shell-model.md)).

`Alt+H` opens a non-blocking modal over the desktop.  It lists every catalog
row and its status.  Up/Down, PgUp/PgDn, Home/End select; Enter focuses an
already-running row or lazily resolves and transactionally launches it; Esc
closes the modal.

The launcher is an ordinary UIDL document (a title, the catalog as a canonical
two-column list of names and statuses, a status line, and a key hint) that
Desk opens in an overlay slot of its applet host and places in a centred box
above the tiles.  Because its catalog is a canonical list, it publishes a rich
item view like any applet's list, and a renderer's SELECT and OPEN item events
select and open rows.  While it is open Desk sends it every key, Esc closes
it, and pointer input outside it is ignored.  An open is only recorded by the
list and carried out by Desk after the host's dispatch returns, so no slot is
launched or closed from inside the launcher's own callbacks.  The overlay
never takes focus or a taskbar entry, and closing it relays out the tiles.  Package resolution is manifest-bound:
`ACE-MANIFEST$`, loaded by `ALOAD-PATH` in the catalog's place.  A package is a machine-code image, so on a system
whose Forth is not compiled to machine code, as in MegaPad's simulator and its
hybrid mode, the loader refuses with `ALOAD-E-UNSUPPORTED` before it reads
anything and the status line says "this system cannot run machine-code
applets"; every other loader failure reads "launch failed".  Desk does not evaluate catalog text or load any
package during catalog activation.  Built-ins bind only when the exact
component ID matches an installed descriptor.  The companion releaser calls
`ALOAD-DESC-FREE` for loader-created package descriptors on replacement or
teardown; static built-in descriptors are never released.

The boot installs the image's applets with `DESK-QUEUE-BUILTIN` before
`DESK-RUN` and opens none of them. A component the image holds that opens
no lens, such as the [script runner](../../../runtime/script-runner.md),
is installed with `DESK-QUEUE-COMPONENT`: Desk trusts it as it trusts a
built-in applet's component, so the Practice's manifest may run its
resident and its policy may lend it services and name it for scheduled
work, and the catalog, the launcher and the hotbar never show it.  Once persisted, a row's flags are
authoritative on later boots.  The built-ins are a table that grows with
what a boot installs; a table memory cannot hold throws ANS -59 (ALLOCATE),
which stops a boot that does not catch it, with the table as it was.  The
built-ins stay for a later `DESK-RUN`.  An applet whose launch memory cannot
finish throws the same code, and the launcher then says "not enough
memory".
Pad's Build & Install workflow receives the live catalog only after activation;
the builder pointer is cleared before the catalog is freed.

## Desk-private service routing

Desk's interoperability endpoint resolves services through an activation-local
registry in Desk component state, a record table that grows with its entries,
so memory bounds it rather than a count. Desk installs sixteen entries, and
each open [resident](../../../runtime/resident.md) adds its exports while it
runs; an entry Desk cannot add because memory ran out stops its activation
with that reason. Each entry borrows an immutable exact service ID and stores
a getter XT `( caller context -- service | 0 )` with its context: 0 for
Desk's own services, the resident's state for a resident's exports. It does
not cache or own the returned service. Lookups are exact byte matches, and an
unknown ID returns `0`. An entry removed by its ID leaves the others in their
order and its record wiped.

Getters evaluate owner availability at lookup time. An unbound external-I/O
service, absent Agent composition, or an inactive or unowned Daybook
document therefore returns `0` without changing the registry. Daybook's
resident's getter lends the owner's `ROFFER`, which pairs that named
resource's exact RID with its owning pool. There is no separate global
resource-pool service. The
registry is private lifecycle-routing metadata, not a general `interop/` registry:
discovery confers no authority, and each domain owner retains its own semantics
and validation.

Desk fills the registry and its lending rules after constructing its service
owners and before publishing the endpoint. During dispatch-quiesced teardown
it wipes and frees both after request cancellation and before deactivating or
freeing those owners. A retained endpoint can consequently expose neither a
stale getter nor a freed service, and the existing owner dependency order
remains unchanged.

## Shared sandbox capability

The sandbox is not a Desk service. When Desk's caller configures it before
activation with `DESK-SANDBOX-CONFIGURE` (a limit policy that bounds every
field, the number of runs at once, a run slice, a per-tick allowance, and the
full cores other than Desk's that run jobs instead), as the product Desktop
composition does, Desk hosts one instance of the shared capability component `org.akashic.sandbox`
([`../../../interop/sandbox-capability.md`](../../../interop/sandbox-capability.md)).
The product Desktop's policy values are listed in
[`../../../sandbox/profile-and-abi.md`](../../../sandbox/profile-and-abi.md)
section 10.3.
Desk registers it beside its applets after registering itself, binds it to
Desk's Context and that policy, and ticks it after pumping the request bus and
before its children. The product Desktop names every full core but Desk's,
which is none on a one-core machine. With worker cores, jobs run on them while
Desk's core sleeps; Desk's per-pass service (`APP.SERVICE-XT`) polls the
capability, so when a worker's IPI wakes Desk the next pass takes the job back
and completes its run without waiting for the tick. Desk gives it module storage in the sandbox's
home, in `/sandbox-catalog.bin` and `/sandbox-pack.bin`; when that store cannot open, the sandbox
still runs without
installed modules. Callers reach it only through ordinary capability
requests: Desk registers its intents, so an applet posts `sandbox.invoke`,
`sandbox.authorize` and the others as it reaches any component, and Desk's
trusted component list includes it, so an Agent catalog row can name it. When a child closes, Desk completes that child's runs as
cancelled before releasing its other resources. At teardown Desk unbinds the
capability, which completes every run still under way, before it cancels the
remaining requests and releases the root Context and Practice state.

### Sandbox screens

Desk shows two screens for the sandbox (`sandbox-surface.f`). Each is an
ordinary UIDL document with a canonical list, opened in a centred overlay
box, one Desk screen at a time, as Desk's
[schedule screens](#schedule-screens) are. Like the launcher, an open screen
gets every key, a press outside it does nothing, and what the user chose is
carried out after the host's dispatch returns, never from inside the screen's
own callbacks.

- **Module access.** When a component asks to use a module revision through
  `org.akashic.sandbox/authorize`, the next tick opens this prompt, unless
  another overlay is open or the user is typing in Desk's prompt. It names the
  component, the module and the revision. Refuse is the first choice, so
  Enter alone refuses, and Esc refuses too; Allow records the grant for the
  current Practice. The prompt answers only the request it shows: if that
  request is cancelled, the prompt closes unanswered, and a later request
  that takes the same run cannot be answered by it.
- **Sandbox modules.** Alt+S lists the installed modules with their states,
  then the grants of the current Practice. R revokes the selected module or
  withdraws the selected grant, D removes the selected module, and the status
  line says how it went, for example that a running module cannot be
  removed. Esc closes it.

A screen's question, status line and fields are built in blocks that grow to
fit what they say; one memory cannot hold reads "(not enough memory to show
this)" rather than a text cut short.

## The agent principal's authority

Desk builds no part of the Agent. The Agent's
[resident](../../../runtime/resident.md)
(`tui/applets/agent/resident.f`) keeps its provider source, runtime,
conversation store, tool gateway and scheduled-run dispatcher while Desk
runs, and lends them to the Agent's lens. Desk keeps what only it knows:
the trusted built-in descriptors, the live instances, the focused slot and
the activation's Context. It compiles an agent's run authority through its
authority service (`interop/run-authority.f`), which it lends, as
`org.akashic.interop.run-authority`, to the component the Practice's policy
names as its agent principal, only while it has the policy the head pins
and the Practice is not in recovery.

The service compiles from the policy (`runtime/practice-policy.f`), not
from component registration or registry enumeration. It fills and checks
the runtime's access profile from the policy's presets, and compiles each
run's frozen authority: a child of the Practice's Context, a Mandate of
the preset's budgets, and a facet allocated for the operations the preset
reaches. Each operation's result bound is the one its owner states on the
capability (`CAP.MAX-RESULT`), narrowed by the row when the row states a
smaller one (`PPOL-RESULT-BOUND`); a row whose owner states none, or that
states more than its owner, fails the compile as an operation whose
effects differ from its row's does. The Agent wraps them in a run record
(`MRUN-FROM-AUTHORITY`, [delegated-call.md](../../../interop/delegated-call.md));
Desk never builds it. The service also hands out
two things only Desk knows: Desk's own registered instance, as which the
Agent's tool requests go out, so a capability that looks its caller up
finds it; and the instance focus is on, which an operation binds first.
The development Practice starts the runtime in `Chat only`; `Practice read
only` adds bounded observations from trusted built-in applet instances,
while `Practice assist` also adds fixed local operations that always
require review. `Practice Library Burrow` keeps Assist's rows except the
sandbox module rows, adds reviewed Streams burrow create, start, and stop
operations, and raises the per-run tool budget from 8 to 12. Each scoped
run receives a freshly compiled Practice Mandate; the selected profile is
policy input and is not itself authority. The development Practice's matrix
is 0 rows for Chat, 13 bounded observations for Read, 23 rows for Assist,
and 24 rows for Library Burrow. Assist and Library Burrow include
`org.akashic.sandbox/test`, which runs sandbox source with no effects.
Assist also includes `org.akashic.sandbox/install`, a reviewed commit, and
`org.akashic.sandbox/invoke`; Library Burrow's rows leave them out, a choice
the release plan's configurations will revisit now that a facet takes the
room its rows need. Compilation still requires each row's exact trusted
built-in descriptor, a live instance and matching operation effects, so a
smaller Desk composition receives only its live subset. Library query/read
and all destructive or external effects remain outside every preset, and the
policy's validator refuses destructive and external effects in any policy.
Without a policy the head pins, Desk lends no authority service: the
Agent's resident makes no tool gateway, the Agent chats, with no tools, and
the status field reads `[Practice: policy]`.

An operation the policy narrows by scope compiles only through what the
Practice binds. For each term of its row the service resolves the bindings
the term names from the binding record Desk holds: a place to its name
while the activation can use it, a resource to the locator its owner
realized and, for a term that names the keys of the resource's exact
state, to that state as the owner's describe word in Desk's owner directory
answers it. It writes the resolved terms into the facet's scope area
([capability-facet.md](../../../interop/capability-facet.md)), sizing the
facet for exactly the rows it takes and their scopes. A term none of whose
bindings resolves leaves its row out of the run's facet, never compiled as
one that reaches what its owner allows, and Desk says the first binding
that left a row out, and the operation the run compiles without, in a
warning notice; a term that keeps one of its bindings leaves nothing out: "Binding away cannot be used, so a run compiles without
test.scope.away." `local_testing/test_desk_scoped_authority.py` runs
Journey C of the Desk ecosystem contract headless over a Practice whose
policy narrows four operations: the scoped compile, a row left out with its
notice, the matcher on the compiled facet, an update in the guest that
revokes one operation while its binding stays, and one that removes a
binding while its resource keeps every byte.

A preset change is rejected while a run or review is active, and the
runtime freezes the compiled facet for the duration of each accepted run.

### A Practice script's authority

The same compile makes a Practice script's authority
([practice-script.md](../../../runtime/practice-script.md)) for Desk's
[broker](schedule-broker.md#a-practice-scripts-runs), which Desk gives its
compile and its words for what a script holds as it opens
(`SBRK-SCRIPTS!`). A script holds exactly the operation rows that name it,
and nothing else of the policy: no preset, no lending, no focus, since it
runs for no one in front of it. The compile runs only while the policy
holds the script exactly as the request names it: the operands the policy
gives it now (`PPOL-SCRIPT-OPERANDS`) are the request's byte for byte, which
is what the person approved, and the request's subject is the script's RID
(`PSCRIPT-RID`). A policy that changed blocks the run as changed until the
person approves again.

- **A run** gets a facet of every row the script holds, a scoped row only
  through its bindings, as above. Each change row is marked as committing
  within the approved permission (`CFENTRY-F-APPROVED`, which this compile
  alone sets), so the shared call path issues its commit grant without a
  review of its own ([delegated-call.md](../../../interop/delegated-call.md)).
  Its Mandate, under the agent principal, carries the script's budgets: its
  time, a tool budget of its calls and its disclosure; the effects its rows
  compiled with; the commit disposition when it holds a change, else read
  only; and no memory or token budget. A row left out is named in a notice
  worded for the script: "Binding away cannot be used, so script Announce
  runs without test.script.away."
- **A watch** of one of the script's triggers gets a facet of the feed the
  trigger follows alone, observe only, narrowed to the one binding the
  trigger names, under a read-only Mandate with no deadline, which lasts
  the activation, and tool and disclosure budgets it never reaches: what it
  observes goes to the runner, never to the script. A watch whose binding
  cannot be used, or whose feed's owner is not running, has nothing to
  watch and is blocked as a binding that cannot be used; the runner says
  so, and Desk gives no notice of its own.

The authority names Desk's own instance as its caller, as the service
names it for the Agent. Its facet's and Mandate's ids are SHA3-256 of the
Practice, the activation's epoch, the script's RID with the run's dispatch
key or the watch's trigger, the child Context's identity, and a tag
(`desk.script.facet`, `desk.script.mandate`, `desk.watch.facet` or
`desk.watch.mandate`). Desk's words for what a script holds say each of
its operations, in the policy's order, as the Agent's reduced tools say
theirs: the capability's own words and, for a scoped row, "Within the
Practice's bindings:" with the bindings' labels.
`local_testing/test_desk_script_authority.py` compiles a script's run and
watches through Desk's compile, and through its broker, in a linked Desk.

The Agent's Access menu offers the presets the Practice's policy holds and
no others. Its UIDL authors an item for each of the four selectors; as the
lens opens, it asks the runtime whether the policy holds each one
(`ARUNTIME-ACCESS-OFFERS?`, which fills a profile through the service and
checks it), and an item whose preset the policy lacks leaves the menu, so a
Practice of three presets shows three. A menu left with none leaves the
menu bar. A runtime without the authority service has no policy to ask: its
menu keeps every item, and each says that access controls need a Desk
scope.

## Recovery

When the Practice activation finds no usable home or no valid head, it
enters recovery and narrows every place of its set to read-only
([places](../../../utils/fs/places.md)). Desk then composes as it does
otherwise: it opens its stores over the read-only places, and each store
that cannot write says why. With no head there is no manifest, so Desk
opens no lens: a person opens an applet from the launcher, which lists
every installed one. Desk opens no [resident](../../../runtime/resident.md)
that needs a Practice, as the Agent's and Daybook's do, and lends no
authority service; `DESK-TRY-LAUNCH` refuses an applet whose component's
resident needs a Practice with `DESK-LAUNCH-E-RECOVERY` (-1420); and it
binds no sandbox capability. Its applet catalog activates read-only,
serving the rows it holds and its built-ins and keeping nothing new, and
the launcher reads "catalog read-only". With no Practice there is no schedule broker, so scheduled runs
are unavailable, and no Daybook document either, since Daybook's resident,
which names the document from the Practice's ID, does not open. The status
field reads `[Practice: recovery]`.
`local_testing/test_desk_recovery.py` checks the composition on a volume
whose home holds no Practice head.

## The Practice's policy

When it activates the Practice, Desk loads the policy its head pins
([practice-policy.md](../../../runtime/practice-policy.md)) from the place
that holds the head, and keeps it for the activation as
`DESK-PRACTICE-POLICY`. When the head names no policy, or no slot holds
the record it names whole, Desk has none, and its status field reads
`[Practice: policy]`; recovery and fallback, which come first, say so
instead. In recovery there is no head and so no policy.

Beside the policy Desk loads the manifest the head pins
([practice-manifest.md](../../../runtime/practice-manifest.md)), as
`DESK-PRACTICE-MANIFEST`. Without one Desk runs no resident and opens no
lens, and the status field reads `[Practice: manifest]` once recovery,
fallback and the policy have had their say.

Beside them Desk loads the binding record the head pins
([practice-binding.md](../../../runtime/practice-binding.md)), as
`DESK-PRACTICE-BINDINGS`: the places and resources the Practice holds by
name. A head whose binding root is zero binds nothing, and Desk then has
no record and says nothing. When the head names a record that no slot holds
whole, Desk has none and the field reads `[Practice: binding]` after the
manifest's warning. Before it opens any resident or applet, Desk gives the
record to the Practice's activation, which takes in the places it binds
(`PACT-BIND`): every instance Desk then makes is given the bound places the
Practice grants its component, and the place with the documents role is
its documents place ([bound places](../../../runtime/practice-binding.md#bound-places-in-the-activation)).
A bound place that cannot be used, or whose folder was missing and made
again, empty, also reads `[Practice: binding]`, and Desk says the first such
place in a warning notice when the Practice activates, by its label and
what happened to it, with how many more need attention. When a resident the manifest names does not open,
memory or the resident having refused it, the field reads
`[Practice: resident]` next, and `[Practice: lens]` after it when an entry
lens did not open. `local_testing/test_desk_bindings.py` checks the
binding record Desk loads, the places its activation takes, what two
components are given, and the warning when a folder is made again or the
record's slot is lost.

## Residents and the services children borrow

Desk creates one resource registry and then, after its own services and the
schedule broker and before any lens, opens the residents the Practice's
manifest names, in order ([resident.md](../../../runtime/resident.md)).
Each resident is the part of a package that runs while Desk runs: Desk
resolves the component to its trusted built-in descriptor, allocates the
state the resident's record asks for, gives it an instance of the component
over that state and an activation record, ticks it on every pass, and lends
its exports while it is open. Desk names no applet in doing so. Daybook's
resident keeps the [Daybook document](../daybook/shared-document.md) under
its owner, its file held in Desk's table of held files, and runs Daybook's
reminders and scheduled runs; a fired reminder's notice reaches Desk through
the notice role the manifest gives it, and Desk shows it as a toast and
marks its children dirty, so an open Daybook shows the new review item.
A resident that answers its component's operations, as Library's does, has
its instance registered while it is open, so an Agent's run reaches those
operations with the lens closed, and so does another applet's intent for an
operation that does not navigate; intents that navigate and the bindings
Desk sends a lens still go to a lens
([resident.md](../../../runtime/resident.md#how-desk-hosts-them)).

An intent an applet posts goes to the one handler that can serve what its
request's locator names: Desk fills the intent's selector from the locator
(`CINT-LOCATOR-SELECTOR`, [intent.md](../../../interop/intent.md#the-selector-a-requests-locator-gives)),
with its resource registry saying which instance projects a resource
reference, so File Explorer's open of a file and Daybook's Edit Source reach
Pad while Library's `resource.open`, which declares Library's owner and the
kind collection, is in the image too. An operation that navigates goes to
the focused lens of that component, or the first open one, or Desk opens
one. An operation that does not, such as a create or a read one applet asks
of another, goes to a lens of the component, else to its resident that
answers its operations, else to an instance Desk starts minimized from its
installed applets, as it starts an owner; Desk neither opens a lens for it
nor moves the focus. An operation whose effects reach outside the machine
(`CAP-E-EXTERNAL`) is held for the person's review first (below), and one
that would also navigate is refused, since a lens it opens would run before
the review.

Children receive borrowed services through their inherited interoperability
endpoint:

| Service ID | Value |
|------------|-------|
| `org.akashic.runtime.context` | Active root Context |
| `org.akashic.runtime.resource-registry` | Activation-local `RREG` |
| `org.akashic.interop.request-bus` | Desk request bus |
| `org.akashic.resource.daybook` | Daybook's resident's owner-lent `ROFFER` (exact RID + owning pool), to every caller |
| `org.akashic.daybook.automations` | Daybook's resident's automation service (`DBSVC`), to Daybook's lens |
| `org.akashic.interop.scheduled-dispatch` | The schedule broker's client, lent to the components the Practice's policy names as sources of scheduled work |
| `org.akashic.runtime.resource-owners` | Desk's [resource owner directory](../../../interop/resource-owners.md), lent to the component the Practice's policy names, Library in the development Practice |
| `org.akashic.atproto.account` | The Bluesky account's sign-in requests, lent to the component the Practice's policy names, Streams in the development Practice |
| `org.akashic.practice.scripts-view` | The Practice's policy record, from which the script runner reads its scripts, triggers and rows, lent to the component the Practice's policy names, the runner in a Practice with scripts; none in recovery |
| `org.akashic.interop.run-authority` | Desk's authority service, lent to the Practice's agent principal |
| `org.akashic.net.external-io` | Machine-owned cooperative external-I/O service |
| `org.akashic.fs.held` | The files that keep the documents owners hold ([held files](../../../utils/fs/held-files.md)), filled from each owner's own file, so an applet reaches such a file through its owner |
| `org.akashic.fs.places` | The asking instance's own place set, made by `PACT-PLACES` from what its descriptor needs and released with the instance ([places](../../../utils/fs/places.md)) |
| `org.akashic.practice.bindings` | The Practice's bindings view, to every component: the binding record the activation took and each binding's state, which grants nothing (`PACT-VIEW`, [bindings view](../../../runtime/practice-binding.md#the-bindings-view)) |
| `org.akashic.web.listener` | The machine's web listener, while Desk's system settings name a port, lent to the components a Practice's lending rows name ([web listener](desk-web.md)) |

The endpoint does not expose the owner instance or a pool independently. A
resource session validates the named offer, copies its RID and pool, retains
the RID, attaches its own exact `LBIND`, and invokes `resource.snapshot` or
`resource.replace` through the bus. If resource activation fails, Desk still
runs, and Daybook's resident withholds the document's offer. A child which
can see the Desk Context must treat an incomplete service set as a blocked
Practice resource; falling back to direct `/daybook.md` access would erase
the distinction this experiment is meant to test.

The external-I/O service serializes bounded machine-network operations whose
platform implementation shares core-0 state. Desk advances it once per Desk
tick independently of whether a child is dirty, clean, focused, or minimized.
It is a lifecycle service, not a raw networking capability: children retain
their own request, parser, transport, and semantic state, and agents do not
receive its submission callbacks. Before freeing a child, Desk cancels or
releases only operations whose instance identity and generation match that
child. Final Desk teardown drains any remaining operation before unbinding the
machine singleton.

The machine's web listener is the same kind of lifecycle service for
inbound HTTP ([desk-web.md](desk-web.md)). When Desk's system settings name
a port under `[desk.web]`, Desk opens it as it starts, after the external-I/O
service, and a port it cannot open leaves Desk running without a listener
and saying so. While the settings open it, Desk's first frame warns that it
is reachable from outside the machine, naming its authority. Each tick
steps the listener while its connections move, up to eight times. A
component the Practice lends it adds routes as its
instance; before Desk frees a child's places it takes back the child's
routes, so no request starts in a place the child no longer holds, and
teardown closes the listener once the residents have closed. Desk names no
route and no applet.

Before creating that service or publishing any interoperability endpoint, Desk
freezes the machine TLS trust registry. Just before the freeze, when it has an
origin, it registers the global root set, which the registry reads from that
origin as it composes ([web-roots.md](../../../net/web-roots.md)); a
registration or composition that fails stops Desk. Modules that pin a private root must register their scoped
contributions before Desk activation; source constructors and applet launch do
not modify trust. Desk teardown unbinds external I/O but does not reset or thaw
the accepted machine snapshot.

Desk closes every retained resource session before entering one dispatch-
quiesced teardown boundary which cancels requests, closes the schedule broker
and then the residents in reverse order, and frees the resource registry,
bus, and component registry in dependency order. Daybook's resident's close
deactivates the document's owner and finishes any unpublished activation
rollback, matched to the exact Context/RREG/CREG tuple it borrowed, while
those dependencies are still live, consuming retryable anchor-release
failures. No new synchronous
dispatch can enter between owner unpublication and bus free. Practice
deactivation is skipped if dependent interoperability teardown throws, so the
Context is not freed from underneath a live or rollback-pending owner.

This is not yet enforced path ownership. File Explorer and arbitrary trusted
native code can still write `/daybook.md` directly, outside the owner's
revision sequence, until ownership follows from place grants (Decided,
2026-11-18; `docs/utils/fs/places.md`, "Who may write a file"). The current
claim is intentionally narrower: Daybook and
Pad sessions coordinate through one Daybook owner by convention. Desk hosts
the resident that runs that owner and routes its offer, but does not acquire
its data or semantic authority.

## Entry lenses

The Practice declares the lenses that form its entry, and Desk realizes
them: it owns their layout, focus and the order it opens them in. When it
activates the Practice, after its own services, the residents and the
host's composition, Desk opens each entry lens of the manifest, in the
manifest's order. It opens a lens through the catalog row of its component,
so the row's enabled and quarantine state and its lazy resolution hold as
they do for an open from the launcher; when the catalog keeps no row for
it, as a catalog read-only by recovery of its own file keeps none for a
built-in new to it, through the image's built-in of that component. A lens
whose component the image does not hold, whose row is disabled or
quarantined, or whose launch is refused does not open; Desk counts it, the
others still open in order, and the status field reads `[Practice: lens]`.
Desk names no applet in doing so.

An entry or offer row may name a binding of the Practice. However Desk
opens that lens, at activation or from the launcher or the hotbar, through
its catalog row or the image's built-in, it sends the lens the binding once
it has opened, as a `resource.open` request from the system principal,
through the capability the lens's own intent table maps that intent to: a
bound place as `vfs://<name>/`, a bound resource as its locator
([a lens on a binding](../../../runtime/practice-binding.md#a-lens-on-a-binding)).
Selecting a lens that is already open only focuses it. A lens with no such
intent, or one that refuses the request, counts as a lens that did not
open, and a warning notice says so. `local_testing/test_desk_bindings.py`
checks the entry lens that opens on its binding, an offered lens opened
from its catalog row and the entry lens closed and opened again, each on
its binding, the bindings view a component reads, and the notices.

Desk offers the manifest's offered lenses on its hotbar, entry lenses
among them, so a person who closes an entry lens can open it again. Without
a manifest, in recovery among other times, Desk opens no lens, and its
hotbar shows only the catalog's own pinned rows.

## Desk's schedule broker

A Daybook schedule may run the Agent, and a Practice script's runs go
through the same broker. Desk keeps the
[schedule broker](schedule-broker.md), over the Practice's permissions at
`/schedule-perms.bin` in Desk's home, in its component state. A resident
registers its component's handler of an action through its activation
record's handler word (`RES-HANDLER!`), and Desk registers it with the
broker only when the Practice's policy names that component for the action
(`PPOL-HANDLERS`), refusing it otherwise. The Agent's resident opens the
Agent's [dispatcher](../agent/dispatch.md), with its run store in the
folder `/agent-runs` of the Agent's home, and registers it as the
[handler of Agent runs](schedule-broker.md#the-agent-as-the-handler-of-agent-runs).

Desk lends the broker's client, `org.akashic.interop.scheduled-dispatch`,
to the components the Practice's policy names as sources of scheduled work.
Daybook's resident takes it for Daybook's automation service, through which
Daybook asks for approvals, hands runs over, and follows them, and gives
the client Daybook's label for a schedule. A store the broker or the
dispatcher cannot use still opens, and says why. In recovery there is no
Practice, so the broker does not open, neither resident does, and
scheduled runs are unavailable.

A run may read one exact version of a document. Desk keeps a
[resource owner directory](../../../interop/resource-owners.md) in which
the applet that runs a document's owner publishes it while it runs. Desk
lets an owner be published only by an instance of the component the
Practice's policy names as its publisher (`PPOL-PUBLISHERS`): in the
development Practice Library publishes `org.akashic.library`, and only
`org.akashic.library.applet` may. Without a policy no component may
publish an owner. The broker attaches a run's
document through Desk's owners (`SBRK-OWNERS!`): Desk finds the document's
owner in the directory, and when its applet is not running, Desk starts it
minimized from the catalog (`AHOST-TRY-LAUNCH-MINIMIZED`): it runs and
ticks, but takes no tile and no focus, and it is not the slot Alt+R
restores. Its INIT publishes the owner before the launch returns, so
nothing waits on a timer. Alt+ the slot's number, or a press on its label,
restores it.

Each Desk tick ticks the residents in the manifest's order, and then the
broker. The Agent's resident pumps its runtime and then its dispatcher,
which takes the end of the run the runtime advanced; Daybook's runs its
service; and the broker then starts the next waiting run once the Agent
is idle. Daybook's service sees what the broker did on its next look, at
most one tick later. The Agent's resident lends the dispatcher to the
Agent's lens alone, as `org.akashic.agent.dispatch`, for its scheduled
runs view.

During dispatch-quiesced teardown Desk closes the broker first, which
cancels the runs in flight while the Agent's resident, whose dispatcher
runs them, is still open, and then the residents in reverse order: the
Agent's withdraws its handler, which the closed broker ignores, and records
how the current run ended; Daybook's gives the client back. The broker
frees each run's child Context once the dispatcher's run record gives it
back as the run ends, after the broker has closed as well as before.

### Schedule screens

Desk shows three screens for scheduled runs (`schedule-surface.f`), ordinary
UIDL documents with a canonical list like the sandbox's, in an overlay
box as tall as the screen allows. Only one Desk screen is open at a time,
and like the launcher an open screen gets every key, a press outside it
does nothing, and what the user chose is carried out after the host's
dispatch returns.

The approval and the shutdown question name the Practice's agent principal,
the component its policy names (`PPOL-PRINCIPAL$`), by the title of that
component's trusted built-in, which Desk binds them with. In the Desktop's
Practice that is the Agent, so they read "Approve a scheduled Agent run"
and "The Agent is not connected now"; a policy that names no principal, or
one the image has no built-in of, gets "agent". Desk spells no applet's
name in them.

- **Approve a scheduled agent run.** When Daybook asks the broker for an
  approval, the next tick opens this screen for the oldest one awaiting an
  answer, unless another overlay is open or the user is typing to the
  Agent; a sandbox access prompt goes first. It shows the schedule's
  title, when it runs, the model with its effort, tier and verbosity, the
  provider, the limits, the document it reads, if any, and the prompt in
  full, each as a card. The document shows as its owner describes it when
  the screen opens: its title, the revision the run reads and its size,
  and whether it has changed since, so that a run would stop for review;
  one whose owner cannot say is named by its revision alone. When the
  agent could not run the schedule, a note says why, first. A allows it,
  and R or Esc refuses. Allow is locked until the view has shown the
  request's last line, and is not offered when the catalog does not offer
  the model or the prompt is too large for it; an agent that only is not
  connected does not stop it, since the run is checked again as it
  starts. Allow checks again before it grants. A grant the
  permission store refuses keeps the screen open, and the status line
  says why. The screen follows the broker: if Daybook asks again for the
  same schedule, the approval shown is withdrawn, and the screen shows
  nothing of it and closes unanswered.
- **Approve a Practice script.** The script runner asks for a script's
  approval the same way, and the screen shows the script's label and
  name, its code by engine, id and version, when it runs, each operation
  it may read or change in its capability's own words with the Practice's
  bindings it lies within, as Desk's words say them (`SBRK-SAY-HELD`), and
  its budgets. A note says why it cannot run: the script runner is not
  running now, which still lets it be allowed, or the policy no longer
  holds the script as it asks, or the request does not name the
  Practice's script, which do not. Allow checks again before it grants.
  A new trigger starts from now: the runner asks its feed where it ends
  before it follows it.
- **Scheduled run permissions.** Alt+P lists the permissions granted,
  each named by its schedule's title or its script's label, which the
  source the schedule or script belongs to gives through the broker's
  client (`SBRK-LABEL`), with when it was
  granted and its limits: a script's time, disclosure and calls
  (`SACT-SAY-GRANT`). R revokes the
  selected one, which cancels any run in flight under it, and the status
  line says how it went. Esc closes it.
- **Practice scripts.** Alt+T opens the scripts the Practice runs
  (`script-surface.f`), read through the view the script runner lends
  under `PSCRIPT-SCREEN$`
  ([script-runner.md](../../../runtime/script-runner.md#the-scripts-screen)),
  so Desk names no script: each script with its state, its triggers with
  the changes waiting and what holds them, and its runs, newest first, with
  their outcomes and notes. Enter opens a run to the calls it made, each
  operation with the bindings its row lies within and its status, never
  content, and Esc goes back, then closes. The keys act on the selected row
  as the view offers there: A asks again for a script's approval, D
  disables or enables it, N runs it now, S stops its run in progress, R runs
  a run that did not complete again, and K skips to now; the status line
  says what came of the key, and the hint line which keys the row takes.
  Without the runner, Alt+T says that no Practice scripts run here.
- **Shut down Desk?** When Desk is asked to close, as Alt+Q asks it,
  while a scheduled run is in flight or waiting (`SBRK-ACTIVE?`), it
  defers the close and asks, in the Desktop's Practice,
  "A scheduled Agent run is in progress or waiting. Shut down anyway? It
  will be cancelled." in place of any overlay open. The question names
  what is in flight (`SBRK-IN-FLIGHT`): "A Practice script's run" for a
  script's, and "A scheduled Agent run and a Practice script's run are in
  progress or waiting ... They will be cancelled." for both. Keep running is the
  first row, so Enter alone keeps Desk running, as Esc does. Shut down
  arms the next close, once, and asks to close again; the applets are
  then asked as usual, and Desk's teardown cancels the runs, which the
  Agent records as cancelled because Desk shut down. Desk itself offers no
  command that closes it; the question guards any close that comes.

## The install question

Something that installs an applet asks the applet builder first
([app-builder.md](../../app-builder.md#the-question-before-an-install)),
since an installed applet is native code with the machine's full authority.
While the builder holds a question, Desk opens its install screen
(`install-surface.f`) as soon as no other screen or prompt is open, ahead of
the sandbox's and the schedules' questions. The screen names the project and
shows the builder's statement of what installing means; its rows are Cancel,
then Install, so Enter alone cancels, and so does Esc. The screen answers the
builder itself and closes, and it closes unanswered if its asker withdraws the
question.

## Reviews of what leaves the machine

An applet's intent for an operation whose effects reach outside the machine,
such as the post Pad asks a destination to send, waits for the person
before the operation's owner takes it. The rule is general: Desk names no
applet, and any lens's request for such an operation goes through it. Desk
asks the handler's preview (`CAP.PREVIEW-XT`, `( request instance -- status
)`) what the operation would do; the preview has no effect and answers a map
`{ action, content }`, a line naming the action, such as the destination and
the account, and the exact text that would leave. An operation with no
preview is refused, as is a request whose arguments fail its input schema or
whose preview refuses it, and the asker frees its request then. Desk clears
the asker's own approval from the request, keeps copies of the two strings
in a table of held requests that grows with them, and opens its review
screen (`review-surface.f`) as soon as no other screen or prompt is open,
after the install question and before the sandbox's and the schedules'
questions, one held request at a time.

The screen is an ordinary UIDL dialog with a canonical list in card mode,
so it lowers to rich output as Desk's other screens do. Its title is the
operation's title. Its first card holds the action and the text, which
breaks into lines at the card's width with its own line feeds kept, shows
as untrusted text, and is never chosen; its rows are Refuse, then Send, so
Enter alone refuses, and so does Esc. On Send, Desk approves the request
(`CBR-APPROVE`) and posts it to the owner on its bus. On Refuse, Desk
completes the request `CBUS-S-DENIED` without posting it (`CBUS-DECLINE`,
[request-bus.md](../../../interop/request-bus.md#a-request-a-router-holds)).
A held request its asker cancels while it waits, and every request still
held when Desk stops, go back `CBUS-S-CANCELLED`.

## The keyring

Desk keeps the machine's passphrase keyring
([passphrase-keyring.md](../../../security/passphrase-keyring.md)) in its
own home, the file `/keyring.bin`, and opens it as it starts. The keyring
holds the root key that sealed secrets are sealed under, behind a
passphrase the user gives once per boot. A Desk with no home, as in
recovery without its volume, has no keyring, and Alt+K says so; a keyring
file that reads as damaged opens in a state of its own, which the screen
names.

- **Keyring.** Alt+K opens a screen (`keyring-surface.f`) in Desk's one
  screen slot. Its status line says what state the keyring is in, and its
  rows offer what that state allows: Set up a passphrase when there is
  none; Unlock, then Start over, when it is locked; Start over alone when
  its file is damaged; Lock now, then Change the passphrase, when it is
  unlocked; and Cancel while a key is being derived, when the status line
  counts the share done. Enter chooses and Esc closes; the screen itself
  asks for nothing and changes nothing, and Desk carries out the choice
  once it has closed.

Desk asks for passphrases in its own prompt, masked: the prompt shows and
publishes mask characters only, and Desk wipes what was typed as soon as
the keyring has taken it. A setup or change asks for the new passphrase
twice under the one label "New keyring passphrase:", the second time with
the empty field saying to type it again, since a rich frame keeps a
field's label as part of what the field is. It takes one of at least 8
characters and goes ahead only when both entries match, at 100,000 PBKDF2
iterations.

Start over is the way back from a lost passphrase or a damaged file. Its
row says that the saved secrets are lost, and so does the empty field of
its first entry; it then asks for a new passphrase as a setup does. The
keyring makes a new id and root key and replaces its file only once the
new key is derived, sealed and written, so Esc on the prompt or Cancel
during the derivation leaves the old keyring as it was. Secrets sealed
under the old root key name the old id, so they read as an unknown key,
never as a wrong passphrase, and the applets that saved them ask for their
sign-ins afresh.

The derivation runs in Desk's
ticks, 1,000 iterations a tick, about 66 ms of MegaPad's time at 100 MHz,
so Desk goes on answering keys; a notice tells how far it has come at its
start and each tenth, and another how it ended. A wrong passphrase is
asked for again.

When something asks the locked keyring for its key, the vault it asks
through answers `CVAULT-S-LOCKED` and the keyring is marked wanted. Desk
then opens the unlock prompt once the user has no other screen or prompt
open, or the setup prompt when no keyring was ever set up; the asker
retries once the keyring is unlocked. Esc on the prompt stops Desk asking
until something asks again. A damaged keyring brings no prompt: a notice
says the file is damaged and that Alt+K can start over.

## The Bluesky account

Desk holds the person's Bluesky account: the owner
([account.md](../../../atproto/account.md)), its sheet and its prompts.
They live in a part of Desk's own, `desk-account.f`, which Desk loads the
first time the account is asked for and then keeps.  No boot loads it: the
owner brings about fifty modules, most of them the AT OAuth library with
its P-256 and DPoP code, that a person who never signs in does not need.

- **Asking.** Alt+B asks for the account's sheet, and so does a sign-in
  an applet asks for through the account service
  (`atproto/account-service.f`, id `org.akashic.atproto.account`), which
  Desk lends to the component the Practice's policy names: in the
  development Practice Streams alone, whose Sign in is I on its Bluesky
  page, or Sign In in its Bluesky menu.  The service only carries the
  request; the sheet opens from Desk's tick once no other screen or prompt
  is open.  The same service carries a borrower's request for the
  signed-in session (`ATAS-LEND`, `ATAS-RETURN`) to the part, which lends it
  to an exchange the borrower owns ([account.md](../../../atproto/account.md#lending-the-session)),
  and names the handle and DID signed in (`ATAS-HANDLE$`, `ATAS-DID$`);
  before the part has loaded there is no session to lend.
- **Loading.** The part is Desk's later root, which `desk.f` declares
  with `LATER-ROOT _DESK-ACCOUNT-ROOT /tui/applets/desk/desk-account.f`
  ([later-root.md](../../../utils/later-root.md)).  Desk asks the module
  source whether it holds the part, as KDOS's loader asks (MegaPad's
  module-source contract); a system without it says that Bluesky sign-in
  is not part of it.  The first time, a notice says that sign-in is
  loading, it is painted, and on the next tick KDOS's module loader
  compiles the part as a boot's REQUIRE does; a load that fails is rolled
  back by the loader and a notice says so.  As it loads, the part
  registers its entries (`DESK-ACCOUNT-PART!`), which Desk calls from its
  tick, its screen service, its overlay placement and its prompt.  The
  image tool reads the declaration, so every image whose boot loads Desk
  carries the part on its system volume beside the boot's modules, in
  token form when they are, since the boot that records token forms loads
  the part last.  A linked image without the system volume does not carry
  it.
- **Sheet.** `account-surface.f` is an overlay dialog titled Bluesky.  It
  says what the account is doing and offers what that allows: Sign in when
  signed out, with the reason the last attempt stopped or, after the
  person signed out, what the account's server did with the request to
  end the session; Cancel while a
  step is under way; while the browser link waits, the link itself, cut at
  the full width of the sheet's list, then Paste the address from the
  browser, Make a new link and Cancel; and when
  signed in, the account's handle, or its DID when it has no verified
  handle, the session's end and why the last check stopped, if it did,
  with Check the session now and Sign out, which a session being opened
  after a restart offers too.  Up/Down choose, Enter chooses, Esc closes; a sign-in
  goes on while the sheet is closed.  The sheet grows with the link, and
  Desk places it again.  Each of the link's rows but the last reaches the
  frame, as text cut at a panel's width does on a terminal, and the rows of
  prose stop short of the last column, so that a copy from the screen, such
  as MegaPad's viewer makes, takes the link whole as one line and keeps the
  prose's line breaks.
- **Prompts.** Sign in closes the sheet and Desk's prompt asks for the
  handle, or a DID; Paste asks for the address the browser ends on.  Both
  are unmasked, and the prompt is wiped once answered.  The sheet then
  opens again on what follows, and a pasted address that is not the
  sign-in's says so.
- **Owner.** The owner's vault is in the folder `bluesky` of Desk's home,
  under Desk's keyring.  While the owner waits for the locked keyring, or
  for one to be set up on a machine that has none yet, the sheet closes
  once so that Desk asks for the passphrase, a new one twice in the second
  case, and opens again when the owner goes on or the passphrase is
  declined.  The owner's
  requests go through Desk's external I/O service, with the part as their
  owner and a KDOS TLS lease of the part's own for HTTPS ports.  A
  composition may lend the account a network of its own with
  `DESK-ACCOUNT-NET!`, a record of a context, the HTTP resource's bind and
  release callbacks and a word that says why no request can go out now;
  the part then binds the owner's ports through it, as Desk with Streams'
  sign-in journey does over a recorded network.  A sign-in
  does not start while the service is not running or, over the part's own
  lease, the machine's network has no gateway, since every request would
  then wait out its time: the
  sheet says at once, as the last attempt's reason, that Desk's network
  service is not running or that the machine is not connected to the
  internet.  A check of the session says the same in a notice.  Sign out
  asks the account's server to end the session only while the clock is set
  and a request can go out; otherwise the sheet says the server was not
  asked, and the session is wiped on the machine either way.  The part reads
  the wall clock for the owner's calendar instants and does not sign in or
  check while the clock is not set.  At shutdown, once Desk has drained its
  external I/O, the part gives the owner up, before the keyring goes; the
  session stays saved.
- **After a restart.**  The part loads on first use, as before.  The owner
  finds its record and opens the saved session once the keyring is
  unlocked, so Desk asks for the passphrase, and Desk checks the session
  as soon as it opens, when the clock is set and the network allows.  The
  person sees the account signed in again with nothing asked but the
  passphrase.

## Lending services

Every lookup through the interoperability endpoint names the instance
asking: `CINST-SERVICE` passes the instance it is given, and a resource
session passes the instance that opens it. An entry in Desk's registry is
shared, lent to every child, or belongs to a component or to Desk itself.
Desk lends an entry that is not shared first by its owner and then by its
lending rules: an instance gets it when its descriptor is the trusted
built-in descriptor of the component the service belongs to, or of a
component a rule lends it to. The trusted descriptor is the one
`_DESK-TRUSTED-COMP` finds, never a descriptor that only claims the id, and
a rule that names a component with no trusted built-in lends to nobody:
- a resident's exports belong to its component, such as
  `org.akashic.agent.*` to `org.akashic.agent` and
  `org.akashic.daybook.automations` to `org.akashic.daybook`;
- Desk's own services go to other components only as the Practice's
  policy says: each service a lending row names (`PPOL-LENDS`), such as
  `org.akashic.runtime.resource-owners` and `org.akashic.atproto.account`,
  to the component the row names, which is `org.akashic.library.applet`
  and `org.akashic.streams` in the development Practice, and
  `org.akashic.practice.scripts-view` to the script runner in a Practice
  with scripts; the broker's
  client, `org.akashic.interop.scheduled-dispatch`, to the sources of
  scheduled work (`PPOL-SOURCES`); and the authority service,
  `org.akashic.interop.run-authority`, to the agent principal.

Without a policy, as in recovery, Desk lends none of its own services
beyond itself. A rule names a service by its ID and holds while the entry
comes and goes; a row that repeats another's rule lends as that one does.
The rules grow with what they hold, as the registry does.

A lookup that names no instance gets only what any child may. The shared
runtime services, such as the root Context, stay open to every child;
narrowing them is the Practice permission work's.

Native applets share one address space, so this keeps each applet to its own
services and names who each service is for. It is not a boundary against
native code that names another instance as itself; the sandbox is that
boundary.

## Settling the volumes when input is quiet

Once input has been quiet for `DESK-SETTLE-QUIET-MS`, 2,000 ms unless Desk's
system settings set `settle-quiet-ms` under `[desk.volumes]`, which Desk's
composition gives it (`tui/desk-system-settings.f`), Desk's tick settles the
volumes once through the
places registry (`PLACES-SETTLE`, [places.md](../../../utils/fs/places.md)):
each attached volume with a settle word makes every completed change
durable and writes its journal home, as the user volume's ext4 driver does
with `EXT4-CHECKPOINT`. A power cut while the person is away then loses
nothing, and the next mount has nothing to replay. Any input arms the next
quiet period. Desk sets aside what a settle answers: a refusal leaves the
changes for the next settle or sync, and a failure once a commit or a
checkpoint has started faults the volume, which then answers that fault to
the applet making the next change, and the applet reports it.

After each settle Desk asks the registry whether a volume's driver holds it
in safe mode for the rest of the session (`PLACES-SAFE-WHY`): the ext4
driver does once a check that only a bug, a dishonest device or another
writer can fail has found corruption. Desk says so once, beside its own
safe mode, in a warning notice that names the volume and the driver's
reason and says that each change now reaches the drive before it returns.
The notice is built in a heap block sized to its parts, which goes back
once it is said; when memory cannot hold the block, a fixed notice says the
same without the parts.

## Config Loading

`DESK-LOAD-CONFIG ( addr len -- )` takes a TOML buffer and loads the theme.

To supply a config before `DESK-RUN`, store the buffer address/length
in `_DESK-CFG-A` / `_DESK-CFG-L`.  `DESK-INIT-CB` will call
`DESK-LOAD-CONFIG` automatically if these are non-zero.

A sample config template is provided in
[desk.toml](../../../../akashic/tui/applets/desk/desk.toml).

## API Reference

### Sub-App Management

| Word | Stack | Description |
|------|-------|-------------|
| `DESK-LAUNCH` | `( desc -- id )` | Launch sub-app from APP-DESC.  Returns slot ID (−1 on failure). |
| `DESK-TRY-LAUNCH` | `( desc -- id ior )` | Transactional launch with an explicit error.  Every known host resource is rolled back on failure. |
| `DESK-CLOSE-ID` | `( id -- )` | Compatibility window-close request; CANCEL/DEFER leave the child live. |
| `DESK-REQUEST-CLOSE-ID` | `( id reason -- decision )` | Negotiate close; ALLOW shuts down/removes, CANCEL/DEFER preserve. |
| `DESK-FOCUS-ID` | `( id -- )` | Focus sub-app by slot ID.  Restores that exact slot if minimized; no-op if not found. |
| `DESK-MINIMIZE-ID` | `( id -- )` | Minimize sub-app (alive but hidden). |
| `DESK-RESTORE` | `( -- )` | Restore last minimized app. |

### Layout

| Word | Stack | Description |
|------|-------|-------------|
| `DESK-RELAYOUT` | `( -- )` | Recompute tile grid. Called automatically on launch/close/minimize, minimized-slot focus/restore, and a focus change in full-frame mode. |
| `DESK-FULLFRAME!` | `( flag -- )` | Toggle full-frame mode, expanding the focused child to the full usable area. |
| `DESK-TOGGLE-VH` | `( -- )` | Toggle V-pref / H-pref tiling. |

### Queries

| Word | Stack | Description |
|------|-------|-------------|
| `DESK-SLOT-COUNT` | `( -- n )` | Number of live slots (all states). |
| `DESK-VCOUNT` | `( -- n )` | Number of visible (non-minimized) slots. |
| `DESK-CATALOG` | `( -- catalog\|0 )` | Active installed-applet catalog. |

### Configuration

| Word | Stack | Description |
|------|-------|-------------|
| `DESK-LOAD-CONFIG` | `( addr len -- )` | Load appearance/theme TOML. |

### Startup

| Word | Stack | Description |
|------|-------|-------------|
| `DESK-QUEUE-BUILTIN` | `( desc flags -- )` | Install one of the image's built-ins, with the catalog flags of a row new to it.  Call before `DESK-RUN`; the Practice's manifest says whether it opens or is offered. |
| `DESK-QUEUE-COMPONENT` | `( comp-desc -- )` | Install a component the image holds that opens no lens, trusted as a built-in.  Call before `DESK-RUN`; a descriptor queued again is kept once. |
| `DESK-HOST-LIFECYCLE!` | `( init-xt fini-xt context -- )` | Before run, set neutral `( host context -- ior )` composition hooks around child hosting; a zero pair selects baseline. |
| `DESK-PACKAGE-RESOLVER!` | `( xt context -- )` | Replace the lazy package resolver; hook is `( entry context -- desc status )`. |
| `DESK-PACKAGE-RELEASER!` | `( xt context -- )` | Before run, set the companion descriptor hook `( desc context -- )`. |
| `DESK-RUN` | `( -- )` | Fill `DESK-DESC`, call `ASHELL-RUN`.  Blocks until shell exits. |

The host-lifecycle and package hook setters are constructor-only. Desk invokes
host composition init after its runtime services and generic `AHOST` are ready
but before Desk opens the entry lenses. After a successful `AHOST-DRAIN`, it invokes the
matching fini before freeing any Desk-owned runtime state. The hooks receive
only the exact host and opaque context; Desk owns no output-backend state and
names no terminal protocol. Init is claimed before callback entry, so fini must
also safely clean a partial init that returned an error or threw. Replacing the resolver clears
the pending releaser, so a custom resolver that allocates descriptors must then
install its matching releaser before `DESK-RUN`.

## Keyboard Shortcuts

All shortcuts require **Alt** modifier:

| Key | Action |
|-----|--------|
| Alt+1 … Alt+9 | Focus slot by ID |
| Alt+Tab | Cycle focus to next visible slot |
| Alt+M | Minimize focused slot |
| Alt+R | Restore last minimized |
| Alt+F | Toggle full-frame mode |
| Alt+L | Toggle V/H tiling preference |
| Alt+W | Close focused slot |
| Alt+H | Open the selectable catalog launcher |
| Ctrl+Space, Alt+A | Open Desk's quick prompt for the resident the Practice gives the prompt role, the Agent's in the development Practice; the resident says why when it cannot take a prompt yet |
| Alt+S | Open the sandbox module inspector |
| Alt+P | Open the scheduled run permissions |
| Alt+T | Open the Practice's scripts: approve, disable, run now, stop, run again or skip to now |
| Alt+K | Open the keyring: set up, unlock, lock, change its passphrase or start over |
| Alt+B | Open the Bluesky account: sign in, check the session or sign out |
| Alt+Q | Shut Desk down, asking first while a scheduled run is in flight or waiting |

Inside the launcher: Up/Down, PgUp/PgDn, Home/End move; Enter, a press on
the selected row, or an OPEN item event focuses or launches; Esc closes it.
The modal consumes input without blocking Desk ticks. The sandbox,
schedule, keyring and Bluesky account screens behave the same way.

Alt+Arrow, Alt+Del, Alt+End, and Alt+PgDn are reserved by&nbsp;the shell
cursor and never reach desk’s event handler.

## Mouse Dispatch

When the shell cursor synthesises a click (or a real mouse event
arrives), `DESK-EVENT-CB` detects the `KEY-T-MOUSE` type via
`ASHELL-MOUSE?` and routes to `_DESK-DISPATCH-MOUSE` before any
keyboard handling.

**Tile hit-test** — `_DESK-TILE-AT ( row col -- slot | 0 )` walks the
linked-list of visible slots and checks whether `(row, col)` falls
within each tile's region bounds.  Saves the region's row, col, h, w
into private variables (`_DTA-RR`/`RC`/`RH`/`RW`) to avoid stack
juggling, then performs four comparisons:
`rr <= row`, `rc <= col`, `rr+rh > row`, `rc+rw > col`.
Returns the first matching slot, or 0 on miss.

**Taskbar dispatch** — a left-button press resolves against the taskbar the
last paint drew.  Normally that is the shell model the paint built, and the
press is hit-tested with `SHM-HIT`, so hit geometry cannot drift from the
visible entries.  A relayout, close or focus change withdraws that model from
rich publication, but the screen still shows it until the next paint, so
presses in between still resolve against it.  A task entry resolves to its
live slot through `_DESK-SHELL-TASK-SLOT`, which rechecks the slot's identity
and generation, and calls `DESK-FOCUS-ID`, consuming the press; focusing a
minimized label restores that exact slot and relayouts.  A pinned launcher
entry opens its catalog entry after its catalog generation is rechecked.  When
the last paint used the fallback painter because the model could not be
built, a press on the taskbar row scans the live-slot labels with
`_DESK-TASKBAR-LEGACY-SLOT-AT`, using the same `_DESK-TASKBAR-LABEL` text and
length the fallback painted.  Separators, blank taskbar cells, and button
releases are not handled by this path.

**Tile dispatch** — `_DESK-DISPATCH-MOUSE` saves the event pointer in
`_DDM-EV`, extracts row/col for hit-testing, then drops the intermediate
values.  A left press focuses the winning tile before switching into its child
context and forwarding the same event to `UTUI-DISPATCH-MOUSE`.  This preserves
child click delivery while ensuring callbacks observe their tile as focused.
The press remains handled when focus changed even if the child has no UIDL or
declines the event.  Releases never change focus.  Focusing an already-visible
tile marks Desk dirty but does not relayout its peers; only restoring a
minimized target requires new tile geometry.  If no tile is hit, the event is
dropped.

## UIDL Context System

Each sub-app with a UIDL document gets a 115,968-byte (approximately 113 KiB)
context buffer that captures:

- **29 scalar values**: element count, attribute count, string position,
  root pointer, subscription count, elem base, doc-loaded flag, state,
  focus pointer, action count, shortcut count, overlay count, saved focus,
  skip-children flag, region handle, six neutral projection-lifecycle values
  (token, status, visibility, attached, quiescing, quiesced), and six menu
  lifecycle values (open menu, saved focus, compact row/height/width/z), plus
  the context-owned mounted-canonical relation head and count.
- **11 pool arrays**: elements (32 KiB), attributes (20 KiB), strings
  (12 KiB), hash (2 KiB), hash-IDs (4 KiB), subscriptions (3 KiB),
  sidecars (24 KiB), actions (1.5 KiB), shortcuts (2 KiB), overlay
  buffer (0.5 KiB), and mounted-source generation/next-key state (4 KiB).
The UCTX system (`UCTX-ALLOC`, `UCTX-FREE`, `UCTX-SAVE`, `UCTX-RESTORE`,
`UCTX-CLEAR`, `UCTX-TOTAL`) is defined in `uidl-tui.f` §18b, which owns
the private variables being serialised. Context storage uses the platform
`ALLOCATE`/`FREE` path, so there is no separate context-pool ceiling.
Because the saved relation head owns a dynamic chain, a UCTX is opaque and
non-copyable. It may be cleared or freed only while inactive; context switching
saves and disowns the old live aliases before restoring a unique new owner.

Desk's request bus runs each capability handler in its own child's
context. The request pump runs in Desk's per-pass service, so a request an
applet's input queued reaches its handler before that pass paints: a
document Daybook or File Explorer hands to Pad opens in the frame that
shows Pad focused. It runs again in Desk's tick, for the requests the
tick's own work queues. Either may run while another child's context is
live, so Desk gives the bus the host's `AHOST-CALL-SCOPED` as its scope
(`CBUS-SCOPE!`): a handler for a child runs activated in that child's
context, may set its own UIDL elements, and a repaint it asks for marks its
tile.

Context switch (`_DESK-CTX-SWITCH`) is a compatibility view of the embedded
host operation. Only one sub-app's context is live at a time. The host uses
the public `ASHELL-CTX-SWITCH` and `ASHELL-CTX-SAVE` APIs; Desk never reaches
shell-private context state or calls `UCTX-SAVE`/`UCTX-RESTORE` directly.

Desk does not gain a terminal event API, mounted-provider registry, or
alternate scene. When the optional projection is attached,
`ASHELL-PAINT-CHILD` observes each ordinary UIDL child draw while that child's
UCTX is live, allowing the generic UIDL-TUI/WDG boundary to record canonical
textareas reached below a caller-mounted widget. Pad and Daybook remain
ordinary applets and acceptance targets for that lower path; they do not
register providers or receive renderer/scene APIs.

This slice supports mounted-canonical relation discovery and private snapshot
enumeration in Desk child UCTX scopes. The ledger records generation-fenced
identity and lifecycle relations in canonical source/root order; the snapshot
revalidates them and freezes effectively visible canonical textareas with
their exact ancestry/source clips. Pad's shared canonical textarea enters by
that generic path, while its custom tabs and panel chrome remain ordinary
residual draw output. Standalone top-level mounted discovery remains deferred
and does not require an applet-specific seam.

## Internal Sections

| § | Title | Description |
|---|-------|-------------|
| 1 | Host aliases | Public `AHS` slot fields used by Desk layout/chrome |
| 2 | DESK Global State | Embedded caller-owned host plus Desk layout prefs |
| 2b | Theme | 15 colour slot variables, defaults, TOML loader |
| 2c | Hotbar | The manifest's offered lenses, then the catalog's pinned rows |
| 2d | Config Loader | `DESK-LOAD-CONFIG` master loader |
| 3 | Host views | Find and count delegation for Desk callers |
| 4 | Visible Slots | Counted by walking the slot list |
| 5 | Tiling Layout Engine | Grid, tile sizes, region assignment, dividers |
| 6 | Context Switching | Compatibility views over applet-host context APIs |
| 7 | Launch & Close | Desk install/catalog policy around host transactions |
| 8 | Focus/Minimize/Restore | Delegation to embedded host state transitions |
| 9 | Taskbar Painter | Shared live-label geometry, per-item styled painting, hotbar + divider |
| 10 | APP-DESC Callbacks | Init, activate, event, tick, paint, close, quiesce, shutdown |
| 10b | Mouse Dispatch | Live-taskbar activation + focus-before-forward tile routing |
| 11 | Descriptor & Entry | `DESK-DESC`, `_DESK-FILL-DESC`, `DESK-RUN` |
| 12 | Guard | `WITH-GUARD` wrappers for concurrency safety |

## Guard-Protected Words

Under `[DEFINED] GUARDED`: `DESK-FOCUS-ID`,
`DESK-MINIMIZE-ID`, `DESK-RESTORE`, `DESK-FULLFRAME!`,
`DESK-TOGGLE-VH`, `DESK-RELAYOUT`, `DESK-SLOT-COUNT`, `DESK-VCOUNT`,
`DESK-PRACTICE`, `DESK-CONTEXT`, and `DESK-RECOVERY?`.

`DESK-RUN`, `DESK-LAUNCH`, `DESK-TRY-LAUNCH`, `DESK-CLOSE-ID`, and
`DESK-REQUEST-CLOSE-ID` are owner-core lifecycle entries and remain unwrapped.
Launch/init and close callbacks may execute arbitrary applet code, so no
metadata guard is retained across them.  Cross-core producers must post these
requests to Desk's owner task.
