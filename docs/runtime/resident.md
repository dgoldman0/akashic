# Residents

Some of an applet package's work has to run while Desk runs, whether its
lens is open or not: Daybook's reminders fire on time with Daybook closed,
and its document's owner serves Pad's view of the same document. That part
of the package is its resident. A component descriptor names the code its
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
| `RES.TICK-XT` | `( state -- )`, once on every pass of the host's loop |
| `RES.CLOSE-XT` | `( state -- )`, after an `OPEN` that answered 0 |
| `RES.FLAGS` | `RES-F-PRACTICE`: it needs a Practice |
| `RES.EXPORTS-A`, `RES.EXPORTS-N` | The services it exports |

An export (`RES-EXPORT-SIZE` bytes) holds a service id and a getter
`( caller state -- service | 0 )`, with `RES-X-F-SHARED` when any caller
may borrow the service. Without that flag only an instance of the
component's own trusted built-in descriptor may, so a resident's services
reach its own lens without any lending rule. `RES-VALID?` checks a record
whole: its magic, every word named, known flags and each export.
`RES-OPEN`, `RES-TICK`, `RES-CLOSE` and `RES-EXPORT-GET` are the host's
calls into it.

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
| `RACT.HOST`, `RACT.NOTICE-XT` | The host's notice word and its context |

The instance is made with `CINST-NEW-OVER`, which takes the caller's state
and runs none of the descriptor's state words; the host does not register it,
so no request routes to it. The shell roles are `RES-ROLE-NOTICE`,
`RES-ROLE-STATUS`, `RES-ROLE-PROMPT` and `RES-ROLE-FOCUS`: showing a notice,
publishing a status field, taking the host's quick prompt and asking the host
to focus its lens. `RES-NOTICE` shows a notice only for a resident the
manifest gives the notice role and does nothing otherwise. Desk acts on the
notice role; the status, prompt and focus roles are part of the manifest's
format, and Desk gives them no host word yet.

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

Each Desk tick ticks the residents in the manifest's order, after the
Agent's runtime and dispatcher and before the schedule broker. Desk closes
them in reverse order inside its dispatch-quiesced teardown, after the
broker, which cancels the runs in flight first, and frees the state, the
instance, the store set and the activation record it made for each.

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
