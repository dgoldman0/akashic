<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Agent Provider and Source Contracts

Akashic's Agent applet separates a live provider from the environment that
constructs it. Both contracts are native, internally provider-neutral, and
renderer-free so they can be tested directly. They remain Agent applet-owned
code inside the Desk/TUI ecosystem; renderer independence does not make Agent
a standalone product domain.

## Provider

`akashic/tui/applets/agent/provider.f` defines `APROV`, the live behavior used by
`ARUNTIME`. A provider owns its active sessions and implements connection,
streaming, cancellation, approval, tool-result, and optional authentication
callbacks.

Authentication is deliberately generic:

| Word | Stack | Description |
|---|---|---|
| `APROV-AUTH` | `( provider -- auth \| 0 )` | Borrow the provider's `AAUTH` port |
| `AAUTH-READY?` | `( auth -- flag )` | Report whether an access credential is usable |
| `AAUTH-PENDING?` | `( auth -- flag )` | Report a starting, login-pending, or refreshing operation |
| `AAUTH-BEGIN` / `AAUTH-CANCEL` | `( auth -- status )` | Start or cancel an account login |
| `AAUTH-POLL` | `( auth -- status )` | Advance a pending authentication operation |
| `AAUTH-SECRET-SET` | `( secret-a secret-u auth -- status )` | Replace an opaque direct-provider secret |
| `AAUTH-WITH-ACCESS` | `( callback context auth -- status )` | Borrow access bytes only for one callback |
| `AAUTH-REFRESH` / `AAUTH-LOGOUT` | `( auth -- status )` | Rotate account tokens or clear authentication |

Providers that expose this port set `APROV-F-AUTH`. Its method mask,
state, account metadata, and callbacks cover direct secrets, device login, and
future account systems without naming a vendor. A local provider can omit it.

`ARUNTIME-AUTH-SET`, `ARUNTIME-AUTH-CLEAR`, `ARUNTIME-AUTH-PRESENT?`,
`ARUNTIME-AUTH-BEGIN`, and `ARUNTIME-AUTH-CANCEL` coordinate user operations
with provider connection state. The runtime pumps pending auth before model
and tool work. Secret replacement, logout, and login start are rejected while
a run or review is active.

Model and run options are also provider-neutral. A provider may expose a
borrowed `ARSET` port through `APROV.RUN-SETTINGS`; descriptors and strings
remain provider-owned until its revision changes.

| Word | Stack | Description |
|---|---|---|
| `APROV-RUN-SETTINGS` | `( provider -- settings \| 0 )` | Borrow the provider's optional `ARSET` port |
| `ARSET-REFRESH` / `ARSET-POLL` | `( settings -- status )` | Start or advance model discovery |
| `ARSET-MODEL-NTH` | `( index settings -- model \| 0 )` | Borrow one discovered model descriptor |
| `ARSET-MODEL!` | `( index settings -- status )` | Select a model |
| `ARSET-EFFORT!` / `ARSET-TIER!` | `( index settings -- status )` | Select a model-supported reasoning effort or service tier |
| `ARSET-VERBOSITY!` | `( verbosity settings -- status )` | Select provider-supported text verbosity |

`ARUNTIME-RUN-SETTINGS-REFRESH`, `ARUNTIME-MODEL!`,
`ARUNTIME-EFFORT!`, `ARUNTIME-TIER!`, and `ARUNTIME-VERBOSITY!` reject
changes during a run or review. Desk and Agent render these choices without
depending on Anthropic, Codex, OpenAI, or any particular model slug.

### Designations

A turn runs on the selected model unless it names another in a designation.
A designation (`AGENT-RUN-DESIGNATION-SIZE`, the `ARDES.` fields) names a
model, an effort and a tier by id, and a verbosity. It borrows its strings. A
scheduled run keeps one from when it was approved, so it runs on exactly the
model the user approved, whatever is selected when it runs. An empty effort
names none, for a model that has none. An empty tier asks for no service
tier.

`ATURN.DESIGNATION` holds a turn's designation, or 0 for the selection. A
provider running a designated turn leaves the selection as it was.

| Word | Stack | Description |
|---|---|---|
| `ARSET-DESIGNATION` | `( designation settings -- model\|0 status )` | The model the catalog offers for exactly what the designation names |
| `ARSET-FIND-MODEL` | `( id-a id-u settings -- model \| 0 )` | The model with an id |
| `ARMODEL-FIND-EFFORT` / `ARMODEL-FIND-TIER` | `( id-a id-u model -- index )` | A choice's index by id, or -1 |
| `ARMODEL-SELECTED-EFFORT` / `ARMODEL-SELECTED-TIER` | `( model -- choice \| 0 )` | The model's selected choice |

`ARSET-DESIGNATION` answers OK only when all of these hold:
- the model is in the catalog;
- its effort is one of the model's, or none for a model with none;
- its tier is none or one of the model's;
- its verbosity is automatic, or the model lets a run choose one.

Otherwise it answers `ARSET-S-UNSUPPORTED`. The answer is `ARSET-S-PENDING`
while the catalog is not ready, and `ARSET-S-INVALID` for a missing argument
or a verbosity outside the `ARVERB-` values.

A provider without a catalog runs no designated turn. The scripted
provider checks a designation against the catalog its source gives it, as
the device-flow source does. `SCRIPTED-LAST-RUN` reports the model, effort,
tier and verbosity its last turn ran on; `test_agent_designation.py` covers
designations and the scripted provider.

Disabling any one of the guarded behaviors in designations, the input room,
the Responses engine's designated sessions and the Codex designator makes a
native test or a smoke fail, except one. `ARMODEL-SELECTED-EFFORT` checks
for no model before it reads one. Without that check it reads low memory,
which is zero in the simulator, so the answer comes out the same.

### Events

A provider posts its events into the runtime's queue (`event.f`), which the
runtime reads on its pump. The queue's ring doubles as it fills, so only
memory bounds how many events wait. A post the queue cannot make room for
is refused with `AEQ-S-NOMEM` and counted in `AEQ.DROPPED`; the runtime
reads the count, and the run whose events were refused fails with "The
provider's events were lost: memory ran out." A provider holds the queue
from connect to disconnect and clears it when it disconnects, since the
runtime may free it then; a post with no queue is refused with
`AEQ-S-INVALID`. `test_agent_event_queue.py` covers the queue and the
runtime's reading of it.

### Tools

`ATURN.TOOL-GATEWAY` holds the tool gateway whose catalog a turn's model is
offered, or 0 for none. The runtime sets it to its own gateway
(`ARUNTIME-TOOL-GATEWAY!`) for a chat turn and to 0 for a run in a
conversation of its own, such as a scheduled run. A remote provider sends
that catalog with every request of the run, the continuations after tool
results included, and finds the capability a call names in the same
gateway, so a turn without one sends no tools and no tool choice, and a
call its model makes anyway names no tool on offer. A turn whose catalog
gives two capabilities one wire name (`tool-wire.f`), or cannot be read,
does not start: the provider answers `ANTR-S-TOOL` or `OAIR-S-TOOL`.
The gateway's catalog is a table that doubles as it fills, so it holds
every capability the registry offers the caller; only memory bounds it.
`test_agent_turn_tools.py` covers both remote providers, a catalog of 101
capabilities included.

A run whose facet narrows a tool by scope
([capability-facet.md](../../../interop/capability-facet.md)) has that tool
reduced in its gateway's catalog: shown with the schema the scope's fill
leaves (`CFENTRY-SCOPE-SCHEMA`), without the operands the scope fills and
an input the scope fills whole as one that takes no arguments, and
described with its own description and " Within
the Practice's bindings: " and the labels of the bindings it lies within,
as in "Read a collection. Within the Practice's bindings: Corpus." Each
provider writes a tool's schema and description from the gateway
(`ATOOLG-CAP-SCHEMA ( cap gateway -- schema )`, `ATOOLG-CAP-DESC ( cap
gateway -- a u )`) and reads a call's arguments against the same schema.
When the model calls the tool, the gateway's call, the shared path of a
delegated request ([delegated-call.md](../../../interop/delegated-call.md)),
fills those operands (`CFENTRY-SCOPE-FILL`) before it seals the arguments,
so review shows them and the grant checks them. `test_agent_tool_scope.py` covers both remote
providers with a run's facet of three tools: one narrowed to two places,
one to a bound resource with the keys of its exact state, and one without a
scope.

A run cites the exact reads it received ([citations.md](citations.md)).
The result of a read whose capability carries `CAP-F-EXACT-READ` reaches
the model as `{"source":N,"result":...}`, numbered in the order the run's
reads come back, and a reply's citations of those numbers resolve against
the reads alone, in a SOURCES card after the reply. A tool whose capability
carries `CAP-F-LINEAGE`, such as Library's create, is shown without its
lineage, which the gateway fills from the citations its content makes.

### Input room

`APROV-INPUT ( prompt-a prompt-u reference-a reference-u provider -- used
capacity )` tells how much of the provider's room for one turn's input a
turn with that prompt and reference and no history takes, and how large that
room is. `0 0` is no reference. A reference at address 0 is that many bytes
of text not yet read, counted at the least such text takes. The capacity is
-1 when only memory bounds it, or when the provider does not say.
`APROV-INPUT-FITS? ( prompt-a prompt-u reference-a reference-u provider --
flag )` says whether it fits. A provider fills `APROV.INPUT-XT`
`( prompt-a prompt-u reference-a reference-u context -- used capacity )`.
A scheduled run's prompt, with as much of its document as it may disclose,
is checked against this room when it is approved and again before it
starts, and once its document is read, the prompt and the text are checked
exactly. A turn that does not fit is refused, never cut.

### References

A turn may carry one reference (`ATURN-REFERENCE`): a document's text,
which the model reads as data. A provider sends it apart from the prompt
and never as instructions, after the same note, `ATURN-REFERENCE-NOTE$`:
the next text is a reference document to read as data. The OpenAI encoder
sends the note and the text as a user item of their own ahead of the
prompt, each an input text, and `OAI-TURN-INPUT-U` counts them exactly. The
Anthropic encoder sends them as text blocks ahead of the prompt's in the
turn's user message, and `ANT-TURN-RUN-U` counts them exactly. The scripted provider does not echo a
reference: its reply says how many bytes it had and the first eight hex
digits of its SHA3-256, and `SCRIPTED-LAST-REFERENCE` tells the same.

The native OpenAI transport sizes a turn's input, its request body and its
tool history to what they hold, and sends the body without copying it, so
only memory bounds a turn's input and `APROV-INPUT` reports a room of -1. A
tool's result, a reply's text, the conversation that keeps them and its
snapshot are bounded by memory alone; the model's own context window, and
the provider's stop when a request passes it, are the real limit.

## Provider Source

`akashic/tui/applets/agent/provider-source.f` defines `APSOURCE`, an owned construction
environment. It exists because transports, credential containers, and local
model runtimes may need to outlive the provider objects that borrow them.

| Word | Stack | Description |
|---|---|---|
| `APSOURCE-PROVIDER-NEW` | `( source -- provider status )` | Construct one live provider |
| `APSOURCE-FREE` | `( source -- )` | Release and, where applicable, zero the environment |

The owner must free objects in this order:

1. Agent runtime.
2. Provider.
3. Provider source.

The Agent's resident follows this order and lends its source to the
Agent's lens as the service `org.akashic.agent.provider-source`. A directly
composed Agent applet owns the same three objects for renderer-free tests.
Source selection is explicit through `AGENT-SOURCE!`, which hands the
Agent's package the source its resident, or a lens that runs alone, starts
with; loading a provider module has no selection side effect.

`providers/offline.f`, `providers/devtools/scripted.f`, and the Anthropic,
OpenAI and Codex sources supply sources through the same contract. There
is no parallel global factory path. The scripted
provider's replies depend only on the prompt. After echoing it, a prompt
that begins `call NAME INPUT` asks for the tool NAME with INPUT, the rest
of the prompt, a JSON object (an empty one when the prompt ends at the
name), which it reads with the schema the turn shows the tool with, as a
real provider reads a model's input; an input the schema refuses is said
so, and a tool the turn does not offer is asked for with the text as
given. A call followed by ` then call NAME INPUT` asks for that next tool
once the first one's result comes back, in the same run, and so on along
the prompt; a call followed by ` then say TEXT` goes on with TEXT as more
of the reply once its result comes back, and the run finishes, as a model
replies after reading. One that begins `tools` is told the names of the
tools the turn offers, in the gateway's order. Otherwise a prompt naming a "source"
or a "task" asks for a tool, one naming an "approval" asks for an
approval, and one naming "linger" keeps the run open, saying nothing more,
until it is cancelled. Any other prompt completes. A journey drives the
Agent's tools through the first two, and writes a draft into a collection
and then lists the collection in one run
(local_testing/rich_terminal_everyday_journey.py).

## A Choice of Providers

`akashic/tui/applets/agent/provider-choice.f` makes a provider source out of
other sources, each under the label the run settings show, so the user can
pick the provider the Agent runs. `APCH-SOURCE-NEW` makes an empty choice,
and `APCH-ADD ( label-a label-u source choice -- status )` gives it each
source, which it owns from then on and frees with itself. Sources are added
before the choice's provider is made.

The choice's provider makes every source's provider at once and runs the
chosen one, the first until another is chosen: each call of the provider
port goes to it, and after each call the choice's own port record takes on
its id, features, flags, account and run settings, and its state. A run's
items therefore carry the id of the provider that ran it. Each provider
keeps its own key, catalog and selection while another is chosen, and each
turn brings its own tools (see Tools), whichever provider runs it.

| Word | Stack | Description |
|---|---|---|
| `APROV-CHOICE` | `( provider -- choice \| 0 )` | The choice a provider runs for, from `APROV.CHOICE` |
| `ARUNTIME-PROVIDER-CHOICE` | `( runtime -- choice \| 0 )` | The choice the runtime's provider runs for |
| `ARUNTIME-PROVIDER!` | `( index runtime -- status )` | Choose the provider that runs the next turn |
| `APCH-N` / `APCH-LABEL` / `APCH-SELECTED` | | The providers, their labels and the one chosen |

`ARUNTIME-PROVIDER!` answers with the run settings' statuses, like the
setting words above: it is refused while a run or review is active, and
otherwise disconnects the provider chosen before and connects the new one
as the runtime does at start, once its account and settings are ready. The
run settings view shows a choice as its first field, Provider, above the
chosen provider's own fields, and `APCH.REVISION` grows with each change so
the view follows it. A provider of its own shows the view as before.

## Desk Access Profiles

`interop/access-profile.f` owns the profile record, structural validation,
and stable selector vocabulary used by Agent's controls. A Practice's policy
(`runtime/practice-policy.f`, described in `docs/runtime/practice-policy.md`)
holds its presets as data, with their `desk.*` identities, budgets and
effects: `PPOL-PROFILE!` fills a profile with the preset a selector names, and
`PPOL-PROFILE?` says whether a profile is still that preset, field for field,
its id and label the policy's own. Desk keeps an authority service
(`interop/run-authority.f`) over the policy its Practice's head pins and lends
it to the Practice's agent principal, whose resident gives the runtime its
preset, validator and Mandate factory from it. Selection is
staged in runtime-owned memory and copied into the live profile only after
both checks succeed; later reads and each run's compilation repeat the exact
check, so a structurally valid mutation cannot expand authority.

The runtime holds the visible Agent access choice, from the presets Desk's
authority service gives the Agent's resident, and Desk compiles it into a
fresh Practice Mandate for each run. The profile is policy input, not authority by itself: the
compiled facet pins each operation to one trusted built-in component descriptor
and one live instance, while the capability bus still checks and consumes its
sealed grant. Changing the visible profile during a run or review is rejected,
and a scoped run fails closed when the authority service refuses it. Without a
policy the head pins, Desk lends no authority service and the Agent's resident
makes no tool gateway: the Agent chats, the provider is offered no tools, and
Desk's status field reads `[Practice: policy]`.

The policy's operations are the closed input to that compilation. Applets and
packages cannot add rows; only Practice code writes a policy, and the head
pins its digest. Each row fixes the component identity, operation identity,
effects, review/disclosure flags, and the presets that include it, and may
narrow the result bound the operation's owner states on its capability
(`CAP.MAX-RESULT`). Desk still omits a row unless the exact trusted built-in
descriptor has a live instance whose capability effects match the row, so
the rows neither discover components nor create authority. A run's facet
is allocated for the rows its preset reaches and their scopes
(`CFACET-SCOPED-BYTES`), and the run record (`MRUN`, made by
`MRUN-FROM-AUTHORITY` from what the service compiles;
[delegated-call.md](../../../interop/delegated-call.md)) carries it at its
end, so memory alone bounds how many a preset may reach.

The Agent's resident starts the runtime in **Chat only**. The development
Practice (`toolchain/image/development-practice.toml`), which every
development image enrolls when it is built, holds these presets:

| Profile | Full-Desk rows | Tool calls | Disclosure bytes | Agent-visible authority |
|---|---:|---:|---:|---|
| Chat only | 0 | 0 | 8192 | Bounded prior user/assistant turns; no applet capabilities |
| Practice read only | 13 | 4 | 32768 | Chat history plus bounded Daybook, Pad, Files, Grid, Streams and Library status observations; no mutation |
| Practice assist | 23 | 8 | 49152 | The read facet plus fixed local navigation, ordinary applet changes, reviewed Library document/collection creation, and sandbox modules: tested, installed after review, and invoked |
| Practice Library Burrow | 24 | 12 | 49152 | The read facet, Assist's changes and Library creation, sandbox tests, and reviewed Streams burrow create, start, and stop operations |

The row counts are maxima for a complete Desk composition; a run omits rows for
trusted applets or operations that are not live. Library document query/read is
intentionally absent because those potentially large values are staged through
Desk context rather than exposed as ambient Agent tools. Every non-observation
row requires one visible local review. Destructive and external effects are not
present in any preset, and the policy's validator refuses them in any policy.

Observation entries set no bound of their own on a result
(`PPOL-RESULT-ANY`), so a scoped run discloses results up to what its
disclosure budget has left. Prior history stays at 12 messages and 4096
bytes, and the prompt grows to what is typed or pasted.
Each run also receives a ten-minute wall-time budget, a profile-specific tool
count, and an aggregate disclosure budget. Token and memory fields are zero
because those meters are not yet implemented; the UI and documentation must
not imply that they are enforced.

One run record is the accounting and lifetime owner for every call bound to
that run, the gateway's among them. A call retains it while bound, so closing
the owner immediately disables new authority but defers physical reclamation
until the last call releases its reference. A chat run's record owns its child Context and frees it when it
goes. A scheduled run's Context stays Desk's broker's: the record is lent it
(`MRUN-LENT!`) and, when it goes after the run has ended, gives it back
through the broker's release word, and the broker frees it. Tool reservations, disclosure reservations and refunds, active
checks, and lifecycle transitions share one exception-safe accounting guard.
Consequently, two calls on different cores cannot each spend the last unit
of the same budget. Heap-owning run record and gateway construction, and call
construction, are core-0 operations; worker entry is rejected before an
allocator-backed path is reached.

The gateway's call reserves the operation's result allowance before a request
can run: the facet entry's own bound, or what the run's disclosure budget has
left (`MRUN-DISCLOSE-LEFT`) when that is less; a run with less left
than a JSON `null` is refused. Completion measures the exact compact IVJSON
delivered to provider context, retains that actual charge, and refunds the
unused reservation; a source's result goes to the model inside the wrapper
that names its number, and the runtime charges the wrapper's bytes besides
([citations.md](citations.md)); terminal failure and pre-dispatch rollback refund the
outstanding reservation. An unencodable or over-limit handler result is
replaced with bounded JSON `null` after a successful effect rather than
inviting a duplicate retry. The measurement buffer grows to the result
being measured (`IVJSON-ENCODE-GROWN`), and is erased whole and freed on
success, codec failure, and exception.
Both `CBUS-S-OK` and `CBUS-S-NO-EFFECT` are result-bearing completions. The
call measures and charges either result, the model context and provider keep
the actual typed receipt, and the transcript marks the reviewed operation
complete while retaining the raw bus status. `NO-EFFECT` is therefore visible
as successful convergence, not rewritten to `OK`; only the owner decides that
no new revision or component touch occurred.

The call's guard, `DCALL-GUARD`, under which the gateway also changes its
catalog, is held only while preparing or transitioning an owned
request. The resulting request/bus continuation is carried per call, and the
guard is released before `CBUS-POST` or `CBUS-DISPATCH`. Completion may
therefore enter call state while the capability bus is held without forming
the opposite call-to-bus lock order.

Agent shows each local or provider review in a dialog of its own over the
transcript, starting at the review's first row. The dialog lays out every
review line itself, and exact values show each space as U+00B7 so that no byte
hides at the end of a line. Approval with F6 stays locked until the dialog has
shown the review's last row for the review as it stands: a change to the
request, the gateway revision, or the runtime revision locks it again. F7 can
deny without granting or traversing the request.

The run's grant (`RGRANT-ISSUE`, interop/run-grant.f) checks a request's
sealed operands against its facet entry's scope with
`CFENTRY-SCOPE-ALLOWS?` after the entry's flags, and refuses one outside
it with `CBUS-S-DENIED`, setting `RGRANT-SCOPE-ERROR$` as the request's
error. The bus consumes a grant only for the operands it was issued for, so
nothing changes them after the check. The refused call reaches the model and
the run's transcript as every refused call does, its denied status
(`{"ok":false,"status":5}`).

Reviewed local operands are sealed when the gateway's call creates its owned
request.
The canonical form is recursively type-tagged IVJSON, so native distinctions
such as `STRING` versus `RESOURCE` remain visible and hash differently even
when their payload text is identical. The one-shot authority grant ABI is
version 2 and binds the canonical byte length and SHA3-256 digest. At the
serialized target-owner boundary, Desk consumes that grant and recomputes the
seal before entering the applet handler; mutation after review is denied and
the consumed grant cannot be replayed. Canonical encoding and seal operations
are guarded, while allocated audit bytes remain caller-owned rather than a
borrowed global buffer.

Review capacity is the existing 65,536-byte canonical-argument contract of
the request bus. The gateway and Agent review JSON capacities derive from
that one bound; the UI's 262,144-byte visible scratch is the exact 4x
worst-case escaping allowance. Model context writes a tool call's and a
tool result's JSON into buffers grown to hold them, as the providers and
the Scripted provider write a result's output, so only memory bounds a
result. Focused exact-full and one-byte-short checks guard canonical
encoding and gateway review. The review renderer fills its exact
262,144-byte worst-case visible arena while an adjacent digest sentinel
proves that expansion stays in bounds.

## Conversation Store

Provider ownership is independent of transcript ownership.
`tui/applets/agent/conversation-store.f` defines the Agent-local `ACSTORE` port, and
`ARUNTIME-CONVERSATION-STORE!` transfers one store to a runtime. Desk and the
directly tested Agent applet compose the native VFS adapter from
`tui/applets/agent/storage/vfs-conversation.f`; providers never open transcript files.

A run writes into the runtime's run conversation, `ARUNTIME-RUN-CONV`: its
messages, its model context, the provider's events and its end all go there.
A chat run's run conversation is the chat conversation, which the store
persists. A run with a conversation of its own saves nothing into the chat
conversation's store while it runs. Chat history, persistence and clearing
always concern the chat conversation. Scheduled runs are such runs; see
[dispatch.md](dispatch.md).

The runtime must be freed before its provider and provider source. A borrowed
VFS must remain alive until after the runtime has released its store. See
[persistence.md](persistence.md) for the format, recovery behavior, and current
single-conversation boundary.
