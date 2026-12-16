<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# A Practice's policy

`akashic/runtime/practice-policy.f` defines the record that says what may act
in a Practice, and `akashic/runtime/vfs-practice-policy.f` keeps it beside
the Practice's head. Enrollment writes it from a Practice's description
([practice-enroll.md](practice-enroll.md)).

## What the policy holds

One record holds a Practice's rules:

- the operations its holders may reach: each names a component, an
  operation, its effects, its facet flags, a result bound and its reach;
- the presets: each has the Agent's selector for it (`AAP-PRESET-*` in
  `interop/access-profile.f`) and an access profile's fields: id, label,
  flags, effects, disposition, history items and bytes, time, memory, token,
  tool and disclosure budgets;
- the scripts ([practice-script.md](practice-script.md)): each has a name,
  a label, its engine, the code id its module registers and the version it
  registered, its flags, the budgets of one run (steps, calls, changes,
  time and disclosure) and its backlog;
- the triggers: the change feed each script follows, by the operation it
  holds, the binding it follows and the kinds of change that start a run;
- which holder holds which operation: a preset that includes it, or a
  script that holds it;
- the agent principal: the component the Practice names as its agent;
- lending: a service lent to a component beyond the component it belongs to;
- resource owner publishers: the one component that may publish each owner;
- scheduled work: the components that may hand work to Desk's broker, and
  the component whose handler runs each scheduled action, by its number in
  `interop/scheduled-action.f`;
- scopes: the terms that narrow an operation to what the Practice binds.

An operation's holders are the Agent's presets that include it and the
scripts that hold it. A holder holds an operation in at most one row, so a
row may serve presets and scripts at once, and a script that needs a
narrower reach than a preset's takes a row of its own: the same operation
then stands in two rows. A script holds exactly the rows that name it, and
nothing else of the policy. Its rows observe, mutate and persist, and never
navigate, since it runs with no person in front of it whose focus it could
move. A trigger follows a change feed, an observation its script holds
whose scope has a term over the binding the trigger follows; it is the
Triggers rows of one script that share an operation and a binding, a row
for each kind of change that starts a run. The policy declares a script
and grants its authority; it holds no run, cursor, queue or result, which
the script runner keeps.

Every operation states its reach. One that reaches whatever its owner
allows says so (`PPOL-REACH-ANY`). Any other (`PPOL-REACH-SCOPED`) is
narrowed by terms: a term says that every resource the operand at its key
names, one resource or a list of them, lies within one of the bindings the
term names ([practice-binding.md](practice-binding.md)): a place binding
holds the locators `vfs://<name>/...`, a resource binding the resource it
realized. A term may also name the operand keys that carry a bound
resource's exact state, its domain revision and digest, which the Agent's
gateway fills. A term is the Scopes rows of one operation that share an
operand key, a row for each of its bindings.

The record holds no runtime pointer, execution token, instance, live grant
or user choice. Run-time grants stay where they are recorded: the schedule
permissions in `/schedule-perms.bin` and the sandbox's module grants record
what the user allowed within these rules, and the policy says what may be
allowed at all.

## The record

The record is pointer-free and holds only cells and bytes:

| Part | Contents |
| --- | --- |
| Header, 128 bytes | magic `AKPPOL01`, format 3, the record's size, the count of each of the ten tables, the string area's size, and the principal as a string |
| Operations, 64 bytes each | component and operation id as strings, effects, flags, result bound, reach |
| Presets, 120 bytes each | selector, id and label as strings, then flags, effects, disposition, history items, history bytes, time, memory, token, tool and disclosure budgets |
| Members, 24 bytes each | its holder, a preset (`PPOL-HOLDER-PRESET`) by its selector or a script (`PPOL-HOLDER-SCRIPT`) by its index, and an operation's index |
| Lends, 32 bytes each | service and component as strings |
| Publishers, 32 bytes each | owner and component as strings |
| Sources, 16 bytes each | component as a string |
| Handlers, 24 bytes each | scheduled action number, component as a string |
| Scopes, 72 bytes each | an operation's index; the operand key and a binding's name as strings; the revision and digest keys as strings, each none (offset and length 0) when the term names none |
| Scripts, 120 bytes each | name, label and code id as strings; engine (`PPOL-ENGINE-NATIVE`), version, flags (`PPOL-SCRIPT-F-RUN-NOW`); the steps, calls, changes, time in ms and disclosure bytes of one run, and the backlog |
| Triggers, 48 bytes each | a script's index and an operation's index; a binding's name and a kind of change as strings |
| String area | the strings, which entries name by offset and length |

Every table grows with what it holds, so memory bounds a policy rather than a
count. The limits that stay are those of the interfaces a policy feeds: an
operation id fits a facet entry (`CFENTRY-OP-ID-MAX`), and a preset fits an
access profile, whose id and label hold 1 to 64 bytes.

`PPOL-VALID? ( record size -- flag )` checks a record whole, and when it
answers false `PPOL-REFUSED ( -- table index )` says which entry it refused
(`PPOL-PRINCIPAL-AT` for the principal, -1 -1 for the header and sizes), so
a builder's caller can name the part of its description that entry came
from:

- the header, the format, and sizes that add up exactly;
- every string lies in the string area, holds at least one byte and is UTF-8;
- every operation has effects among observe, navigate, mutate and persist,
  and takes one of two shapes: an observation, with the observe flags and the
  observe effect alone, or a change, with the review flags and a navigating,
  mutating or persisting effect; its result bound is at least 4, and
  narrows the bound the operation's owner states, `PPOL-RESULT-ANY`
  narrowing nothing;
- every preset has a positive selector and an id of its own, and is a valid
  access profile (`AAP-VALID?`);
- every script has a name by the place-name rule, its own among the
  scripts; the native engine and a positive version; no flag but run-now;
  and every budget positive;
- every member names an operation that is there and a holder that fits it:
  a preset that is there, whose effects include the operation's, which
  observes for an observation and has changes reviewed for a change; or a
  script that is there, for an operation that does not navigate;
- no holder holds one operation, the same component and operation id, in
  two rows, and every operation has a holder;
- no lend twice, one publisher per owner, each source once, and one handler
  for each action, each action a positive number;
- every operation's reach is any or scoped, and a scoped one has at least
  one term;
- every scope row names an operation that is there and is scoped, a key, and
  a binding's name by the place-name rule; the rows of one term name its
  revision and digest keys alike, and no binding twice;
- every trigger row names a script that is there and an operation the script
  holds, an observation narrowed by scope with a term over the row's
  binding; its binding and its kind follow the place-name rule; and no row
  appears twice.

The policy's validator checks a term's strings; enrollment checks that each
binding a term names is one of the binding record it writes under the same
head ([practice-enroll.md](practice-enroll.md)), and that each script's
code id is registered by a module the enrollment image loaded, whose
version the Scripts table takes ([practice-script.md](practice-script.md)).

Destructive and external effects are refused whatever a policy says, until a
decision opens them.

A builder collects a description and encodes it: `PPB-INIT`,
`PPB-OPERATION+`, which adds an operation narrowed by scope until
`PPB-REACH-ANY ( operation-index builder -- )` says it reaches what its owner
allows, `PPB-SCOPE+ ( operation-index key-a key-u binding-a binding-u builder
-- index status )` and `PPB-SCOPE-STATE! ( revision-a revision-u digest-a
digest-u index builder -- )` for a scope row and its state keys,
`PPB-PRESET+`, `PPB-INCLUDE ( selector operation-index builder -- status )`,
`PPB-SCRIPT+ ( name-a name-u label-a label-u code-a code-u builder -- index
status )` with `PPB-SCRIPT-ENTRY ( index builder -- entry )`, the builder's
entry of that script, whose engine, version, flags and budgets the caller
sets through the `PPOL-SCRIPT.` fields, `PPB-HOLD ( script-index
operation-index builder -- status )`, `PPB-TRIGGER+ ( script-index
operation-index binding-a binding-u kind-a kind-u builder -- index
status )`, `PPB-PRINCIPAL!`, `PPB-LEND+`,
`PPB-PUBLISHER+`, `PPB-SOURCE+`, `PPB-HANDLER+`, then
`PPB-BUILD ( builder -- record size status )`, which allocates the record and
checks it, and `PPB-FREE`. The builder borrows its strings until the build.
Accessors read a valid record in place: `PPOL-COUNT`, `PPOL-ENTRY`,
`PPOL-STR`, `PPOL-PRESET-FIND`, `PPOL-INCLUDES? ( selector operation-index
record -- flag )`, `PPOL-HOLDS? ( script-index operation-index record --
flag )`, `PPOL-SCRIPT-FIND ( name-a name-u record -- index | -1 )`,
`PPOL-PRESET>PROFILE`, `PPOL-PRINCIPAL$`, and the fields `PPOL-OP.REACH`,
`PPOL-SCOPE.OPERATION`, `PPOL-SCOPE.KEY`, `PPOL-SCOPE.BINDING`,
`PPOL-SCOPE.REVISION`, `PPOL-SCOPE.DIGEST`, `PPOL-MEMBER.KIND`,
`PPOL-MEMBER.HOLDER`, `PPOL-MEMBER.OPERATION`, the `PPOL-SCRIPT.` fields
(`NAME`, `LABEL`, `CODE`, `ENGINE`, `VERSION`, `FLAGS`, `STEPS`, `CALLS`,
`CHANGES`, `TIME-MS`, `DISCLOSURE`, `BACKLOG`) and the `PPOL-TRIGGER.`
fields (`SCRIPT`, `OPERATION`, `BINDING`, `KIND`). `PPOL-DIGEST` gives the
SHA3-256 digest of the record's bytes.

What the person approves of a script is its engine, code id, version and
budgets, and what the policy holds for it beyond its entry: the rows it
holds, with their scopes, and its triggers.
`PPOL-SCRIPT-ROWS-DIGEST ( script-index record dst -- )` gives the
SHA3-256 digest of the latter, its rows digest: a domain tag, then each
operation the script holds, in the policy's order, with its component, id,
effects, flags, result bound, reach and scope rows, then each of its
trigger rows with its feed's component and id, its binding and its kind,
every string as its length and its bytes and every list counted first. No
index goes in, so the same rows give the same digest in another record.
`PPOL-SCRIPTS-SAME? ( i record j other -- flag )` says whether script I of
RECORD and script J of OTHER ask for the same approval: the same engine,
code id, version, budgets and rows digest, whatever their names and
labels.

`PPOL-RESULT-BOUND ( row-bound owner-bound -- bound | 0 )` gives the result
bound an operation compiled from a row takes: the bound its owner states on
the capability (`CAP.MAX-RESULT`), narrowed by the row's when the row states a
smaller one, or 0 when the row cannot compile, because the owner states no
bound or the row states a larger one. Desk's compile takes it for each row.

`PPOL-SCRIPT-EFFECTS ( script-index record -- effects )` gives the effects
of the rows a script holds, together, and `PPOL-SCRIPT-OPERANDS
( script-index record dest cap -- bytes status )` writes the operands of a
run of the script as the catalog lays them out
([scheduled-actions.md](../interop/scheduled-actions.md#a-script-runs-operands)):
its engine, version, those effects, its budgets, its rows digest, its name
and its code id. A destination too small takes nothing, and the status is
`SACT-S-SMALL` with the size needed. The runner asks for its scripts'
approvals with them, and Desk compiles a script's run only while the
policy still gives the request's bytes. `PPOL-ENGINE$ ( engine -- a u )` is
the name a person reads for an engine, "native".

An agent's runtime takes two words as its access policy, with the record as
their data. `PPOL-PROFILE! ( selector profile record -- status )` fills an
access profile with the preset a selector names, borrowing its id and label
from the record, and answers `AAP-S-INVALID`, leaving the profile as it was,
for a selector the record lacks. `PPOL-PROFILE? ( profile record -- flag )`
says whether a profile is still that preset field for field, its id and label
the record's own, so a profile changed after it was filled, or filled from
another record, is refused.

## The two slots

The policy lives in the place that holds the head, in
`/practice-policy-a.bin` and `/practice-policy-b.bin`. Each file holds a
32-byte envelope (magic, format, generation, the record's size) and the
record. The head's `GRANT-ROOT` holds the digest of the accepted record, so
one head names one exact policy. The store is one of
`runtime/vfs-practice-record.f`, which keeps every record a head pins by
digest, bound to the policy's kind by `PPOLVFS-INIT ( place store --
status )`; the [manifest](practice-manifest.md)'s store is the same with
the manifest's kind.

`PRECVFS-LOAD ( pin store -- status )` accepts only a slot whose record has
the digest PIN and passes `PPOL-VALID?`. A slot holding any other record is
not the Practice's policy, whatever its generation: a file changed beside the
head is refused rather than obeyed. The statuses say what the caller has: OK
with the record (`PRECVFS-RECORD`), NONE when the pin is zero, MISSING when
no slot holds the pinned record whole, and NOMEM.

`utils/generation-pair.f` orders the slots. `PRECVFS-SAVE` writes the slot
the accepted record is not in, under the next generation, and syncs the
place; the caller then publishes a head that names the new record's digest.
A crash between the two leaves the old head naming the old record in the
other slot. A store that has loaded nothing writes slot A, so load before
saving except into a place that holds no policy yet.

## Desk

Desk loads the policy the head pins when it activates the Practice and keeps
it for the activation (`DESK-PRACTICE-POLICY`). In recovery there is no head
and so no policy. When the head names no policy, or no slot holds the record
it names, Desk has none, and its status field reads `[Practice: policy]`.

Desk's authority service (`interop/run-authority.f`) works from the
Practice's policy and binding record, not from component registration. It
fills and checks the Agent's access profile with `PPOL-PROFILE!` and
`PPOL-PROFILE?`, and compiles each run's frozen authority: a child of the
Practice's Context, a facet allocated for the operations the run's preset
includes, each bound to a live instance of the exact trusted built-in its row
names, and a Mandate of the preset's budgets. A scoped row compiles only
through its bindings: each term's bindings resolve from the binding record
Desk holds, a place to its name while the activation can use it, a resource
to the locator its owner realized, and for a term that names the keys of
the resource's exact state, to that state as the owner's describe word
answers it ([resource-owners.md](../interop/resource-owners.md)): a Library
collection's domain revision and request seal, which Library's
collection-scoped reads take, from Library's describe word. A term over the
Streams sources a Practice binds fills the list operand Streams' source and
event queries take, and narrows an event read by the source its reference
names ([streams.md](../tui/applets/streams/streams.md)). The
facet carries the resolved terms in its scope area
([capability-facet.md](../interop/capability-facet.md)). A term none of
whose bindings resolves leaves its row out of the facet, and Desk says the
first binding that could not be used and the operation the run compiles
without in a warning notice, such as "Binding away cannot be used, so a run
compiles without test.scope.away." A scoped row never compiles as one that
reaches what its owner allows.

Desk takes the rest of its rules about components from the policy too, and
names no applet of its own. It lends each service a lending row names to the
component the row names, the broker's client to the sources of scheduled
work, and the authority service to the agent principal; it lets only the
publisher a row names publish each resource owner in its directory; and its
broker takes a resident's handler of a scheduled action only when the policy
names that resident's component for the action. Without a policy Desk lends
none of its own services beyond itself, no component may publish an owner,
the broker takes no handler, and with no authority service the Agent's
resident makes no tool gateway, so the Agent chats with no tools.

## The development Practice

Development images enroll the development Practice, whose description is
`toolchain/image/development-practice.toml`, through the same enrollment
step as a configuration's ([practice-enroll.md](practice-enroll.md)). Its
policy holds the operations and presets the Desktop's Agent has reached, the
Agent as the agent principal, the resource owner directory lent to Library
and the Bluesky account's sign-in to Streams, Library as the publisher of
its documents' owner, Daybook as the source of scheduled work, and the
Agent as the handler of scheduled Agent runs. Chat only reaches no
operation, Practice read only reaches 13 observations, Practice assist 23
operations and Practice Library Burrow 24.
