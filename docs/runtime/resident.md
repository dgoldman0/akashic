<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Residents

Some of an applet package's work has to run while Desk runs, whether its
lens is open or not: Daybook's reminders fire on time with Daybook closed,
and its document's owner serves Pad's view of the same document; the
Agent's runtime keeps a chat going and runs scheduled work with the
Agent's lens closed. That part of the package is its resident. A component descriptor names the code its
resident runs (`COMP.RESIDENT`, [instance.f](../../akashic/runtime/instance.f));
the Practice's [manifest](practice-manifest.md) alone decides whether it
runs. Desk hosts residents generically and names none of them.

## The resident record

`runtime/resident.f` defines the record a package compiles with its
component:

| Field | Meaning |
|---|---|
| `RES.STATE-SIZE` | Bytes of state the host allocates and zeroes for the resident |
| `RES.OPEN-XT` | `( activation state -- status )`, 0 when it opened |
| `RES.TICK-XT` | `( state -- changed? )`, once on every pass of the host's loop; true when what the host shows may have changed, so the host repaints |
| `RES.CLOSE-XT` | `( state -- )`, after an `OPEN` that answered 0 |
| `RES.FLAGS` | `RES-F-PRACTICE`: it needs a Practice; `RES-F-ANSWERS`: its instance answers its component's operations |
| `RES.EXPORTS-A`, `RES.EXPORTS-N` | The services it exports |
| `RES.STATUS-XT` | `( state -- label-a label-u value-a value-u severity flags )`: the status field the host shows for it, with a status field's severity and flags, or 0 for none |
| `RES.READY-XT` | `( state -- ready? )`: whether the host's quick prompt may ask now; a resident that says no tells the person why itself; 0 when it always may |
| `RES.PROMPT-XT` | `( a u state -- )`: takes the prompt's text, which the host wipes once the word returns; 0 when it takes none |

An export (`RES-EXPORT-SIZE` bytes) holds a service id and a getter
`( caller state -- service | 0 )`, with `RES-X-F-SHARED` when any caller
may borrow the service. Without that flag only an instance of the
component's own trusted built-in descriptor may, so a resident's services
reach its own lens without any lending rule. `RES-VALID?` checks a record
whole: its magic, every word named, known flags and each export.
`RES-OPEN`, `RES-TICK`, `RES-CLOSE` and `RES-EXPORT-GET` are the host's
calls into it, and `RES-STATUS`, `RES-READY` and `RES-PROMPT` its calls into
the shell roles, each answering as a resident without that word would: no
field, ready, and nothing taken.

## The activation record

The host passes `OPEN` an activation record (`RACT-SIZE` bytes), which stays
valid until `CLOSE` returns:

| Field | Meaning |
|---|---|
| `RACT.HEAD` | The Practice head, 0 in recovery |
| `RACT.CONTEXT` | The root Context |
| `RACT.PLACES` | The place set the component works in (`PACT-PLACES`) |
| `RACT.STORE` | The place set that keeps the component's records (`PACT-STORE-PLACES` by its id) |
| `RACT.INSTANCE` | An instance of the component over the resident's state, through whose endpoint it looks services up as any child does (`CINST-SERVICE`) |
| `RACT.ROLES` | The shell roles the manifest gives it |
| `RACT.HOST` | The host's own context, which its words read here |
| `RACT.NOTICE-XT` | The host's notice word `( a u ms severity activation -- )` |
| `RACT.FOCUS-XT` | The host's word that focuses the lens of the resident's component, if one is open `( activation -- )` |
| `RACT.HANDLER-XT` | The host's word that registers the component's handler of a scheduled action as the Practice's policy allows, or withdraws it for a handler of 0 `( action handler activation -- status )` |

The host's words take the activation record, so the host knows the
component of the resident that calls them. The instance is made with
`CINST-NEW-OVER`, which takes the caller's state and runs none of the
descriptor's state words; the host registers it only for a resident that
answers its component's operations, and routes no intent to it. The shell roles are `RES-ROLE-NOTICE`, `RES-ROLE-STATUS`,
`RES-ROLE-PROMPT` and `RES-ROLE-FOCUS`: showing a notice, publishing a
status field, taking the host's quick prompt and asking the host to focus
its lens. `RES-NOTICE` and `RES-FOCUS` act only for a resident the
manifest gives that role and do nothing otherwise, and Desk checks the
focus role again itself. Desk asks `RES.STATUS-XT` only of the first open
resident with the status role, and `RES.READY-XT` and `RES.PROMPT-XT` only
of the one with the prompt role; the manifest lets at most one take the
prompt. `RES-HANDLER! ( action handler activation -- status )` registers
the component's handler of a scheduled action
([handler](../interop/scheduled-actions.md#the-handler)); Desk registers
it with its broker only when the Practice's policy names that component
for the action, and answers `SDSP-S-REFUSED` otherwise, or
`SDSP-S-UNAVAILABLE` while it has no broker.

## How Desk hosts them

Desk opens the residents after its own services, the schedule broker among
them, and before any lens, so a lens that opens finds its resident ready. It
takes the manifest's residents in order, resolves each component to the
exact trusted built-in descriptor of the image's built-in list, as it does
for authority, and opens the resident record that descriptor names. A
component the image does not hold and one whose descriptor names no
resident are passed over. A resident that should run but does not open,
because memory refused what Desk makes for it, its `OPEN` refused, or the
registry refused one of its exports, is closed if it opened and counted,
and Desk's status field reads `[Practice: resident]` once recovery,
fallback, the policy and the manifest have had their say. While a resident
is open Desk enters its exports in its service registry, each belonging to
the resident's component, with the resident's state as the getter's
context, and takes them out before the resident closes.

A resident whose record carries `RES-F-ANSWERS` answers its component's
operations itself. Once it has opened, Desk registers its instance in its
component registry, so the request bus routes a request there as to any
instance, and the capability's handler finds the resident's state through
the instance; Desk takes the instance out of the registry before the
resident closes. A run's authority binds each operation to the focused lens
of its component, or else to the first live implementation, and since the
residents open before any lens that is the resident's instance: an Agent's
run reaches the operation whether or not the lens is open, and the lens
closing mid-run leaves it standing. An intent another applet posts for an
operation that does not navigate, such as a create or a read it asks of an
owner, goes to a lens of the component when one is open and else to the
resident, so Streams reaches Library's operations with Library's lens
closed. An intent that navigates, and the bindings Desk sends a lens, go to
a lens all the same (`_DESK-LENS-BY-DESC`), so a navigation never lands on a
resident. The instance of any other resident is not in
the registry, so no request reaches it. Desk's owner directory holds a
resident's instance either way (`ROWN-HOLDER!`,
[resource-owners.md](../interop/resource-owners.md)), so a resident that
holds an owner's store may publish that owner.

Each Desk tick ticks the residents in the manifest's order and then the
schedule broker, and repaints the applets when a resident says what Desk
shows may have changed. Desk closes them in reverse order inside its
dispatch-quiesced teardown, after the broker, which cancels the runs in
flight first, and frees the state, the instance, the store set and the
activation record it made for each.

In recovery Desk opens no resident that needs a Practice, and
`DESK-TRY-LAUNCH` refuses a lens whose component's resident needs one with
`DESK-LAUNCH-E-RECOVERY`.

## Daybook's resident

Daybook's package holds the first resident
([daybook/resident.f](../../akashic/tui/applets/daybook/resident.f)). It
needs a Practice and exports two services:

- `org.akashic.resource.daybook`, the Daybook document's offer, to every
  caller;
- `org.akashic.daybook.automations`, the reminders and scheduled runs, to
  Daybook's lens.

Its `OPEN` names the document by the SHA3-256 digest of the Practice's
identity and `org.akashic.resource.daybook`, activates its owner over the
Context and the resource and component registries Desk lends, with its file
in Daybook's home, and holds that file in Desk's table of held files. It
opens the reminders in the same home and, when the Practice names Daybook as
a source of scheduled work, takes the broker's client and gives it
Daybook's label for a schedule. Its `TICK` runs the reminders and passes a
fired reminder's notice, for eight seconds, to the notice role. Its `CLOSE`
gives the client back, closes the reminders and deactivates the owner.

## The Agent's resident

The Agent's package holds the second resident
([agent/resident.f](../../akashic/tui/applets/agent/resident.f)). It needs a
Practice, takes every shell role in the development Practice, and exports
five services to the Agent's lens alone: `org.akashic.agent.runtime`,
`.tool-gateway`, `.provider-source`, `.access-profile` and `.dispatch`.

Its `OPEN` takes the provider source handed to the package before Desk
runs (`AGENT-SOURCE!`), or makes the offline one, then the provider and
the runtime, whose conversations it keeps in the Agent's home. When Desk
lends it the authority service the Practice gives its agent principal
(`org.akashic.interop.run-authority`), it makes the tool gateway over the
registry and request bus it borrows, as the caller that service hands out,
which is Desk's own registered instance, and takes the runtime's Mandate
factory and access presets from that service, starting with the preset
chosen before (`AGENT-ACCESS-PRESET!`). Without the service the Agent
chats with no tools. It opens the dispatcher, with its run store in the
Agent's home, and registers it as the handler of Agent runs. Memory that
refuses a part makes `OPEN` give back what it made and answer.

Its `TICK` tells the gateway which instance focus is on, as the authority
service names it, pumps the runtime and then the dispatcher, and answers
that the applets repaint when the runtime moved. Its `CLOSE` withdraws the
handler, closes the dispatcher, keeps the runtime's preset for its next
opening, and frees the runtime, the gateway, the provider and the source.

With its roles it publishes the Agent's status field (`[Agent: ready]`,
`working`, `review` emphasized while a request waits for approval,
`offline`, `error`, `cancelled`, `expired`, or `history error`); takes the
quick prompt's text and sends it, saying with a notice that the request
started, that memory ran out for the conversation, or that the Agent is
busy; and, when the provider needs a sign-in it does not have or its models
are not ready, says so with a notice and asks Desk to focus the Agent's
lens instead of letting the prompt ask.

## Library's resident

Library's package holds the third resident
([library/resident.f](../../akashic/tui/applets/library/resident.f)). It
does not need a Practice of its own, though only a Practice's manifest
runs it, and exports `org.akashic.library.runtime`, its owner runtime, to
Library's lens alone. Its `OPEN` opens Library's store in the home of
Library's stores (`owner-runtime.f`), leaving a home without a store as it
is, and when the store's graph opens publishes Library's documents' owner
from its instance, with Library's attach and describe words
([library.md](../tui/applets/library/library.md)). So the owner is there,
and a collection the Practice binds can be described, while Library's lens
is closed; the lens works through the lent runtime instead of opening the
store again. Its `TICK` takes the store's upkeep as the owner runtime paces
it (`LIBRARY-RUNTIME-UPKEEP`): a step at each tick while upkeep is under
way, and otherwise a look every five seconds, so a Desk with Library's
resident idles as one without it does. Its `CLOSE` withdraws the owner,
closes the store and gives the runtime back.

It answers Library's operations (`RES-F-ANSWERS`), so an Agent's run reads
and writes Library with the lens closed. Its `OPEN` also takes a capability
work of its own, and a request that reaches its instance runs Library's
handler over the resident's runtime and that work
(`LIBRARY-RESIDENT-CONTEXT`); `library.collection.open`, which shows a
collection in the lens, it refuses, since it shows nothing.

## The script runner's resident

The script runner's component holds the fourth resident
([scripts/resident.f](../../akashic/runtime/scripts/resident.f)), and the
component has no lens: the boot of an image whose Practice names scripts
installs it with `DESK-QUEUE-COMPONENT`. It needs a Practice and exports
the scripts screen's view under `PSCRIPT-SCREEN$`, which Desk reads for
its scripts screen and its status field; its state is the runner and the
view after it. Its `OPEN` opens the runner over the activation record: it takes
the view of the policy's scripts and the broker's client Desk lends it,
opens the runner's store in the home of its stores, and registers the
runner as the handler of `practice.script.run` through `RACT.HANDLER-XT`.
Its `TICK` moves the runner on and answers whether what it shows changed;
its notices go to the notice role. Its `CLOSE` gives up any call an owner
still holds, withdraws the handler and the label word and closes the
store ([script-runner.md](script-runner.md)).
