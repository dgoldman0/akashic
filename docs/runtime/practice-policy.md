# A Practice's policy

`akashic/runtime/practice-policy.f` defines the record that says what may act
in a Practice, `akashic/runtime/vfs-practice-policy.f` keeps it beside the
Practice's head, and `akashic/runtime/practice-development.f` holds the
Practice development images start with.

## What the policy holds

One record holds a Practice's rules:

- the operations the Agent's presets may reach: each names a component, an
  operation, its effects, its facet flags and a result bound;
- the presets: each has the Agent's selector for it (`AAP-PRESET-*` in
  `interop/access-profile.f`) and an access profile's fields: id, label,
  flags, effects, disposition, history items and bytes, time, memory, token,
  tool and disclosure budgets;
- which preset includes which operation;
- the agent principal: the component the Practice names as its agent;
- lending: a service lent to a component beyond the component it belongs to;
- resource owner publishers: the one component that may publish each owner;
- scheduled work: the components that may hand work to Desk's broker, and
  the component whose handler runs each scheduled action, by its number in
  `interop/scheduled-action.f`.

The record holds no runtime pointer, execution token, instance, live grant
or user choice. Run-time grants stay where they are recorded: the schedule
permissions in `/schedule-perms.bin` and the sandbox's module grants record
what the user allowed within these rules, and the policy says what may be
allowed at all.

## The record

The record is pointer-free and holds only cells and bytes:

| Part | Contents |
| --- | --- |
| Header, 104 bytes | magic `AKPPOL01`, format 1, the record's size, the count of each of the seven tables, the string area's size, and the principal as a string |
| Operations, 56 bytes each | component and operation id as strings, effects, flags, result bound |
| Presets, 120 bytes each | selector, id and label as strings, then flags, effects, disposition, history items, history bytes, time, memory, token, tool and disclosure budgets |
| Members, 16 bytes each | a preset's selector and an operation's index |
| Lends, 32 bytes each | service and component as strings |
| Publishers, 32 bytes each | owner and component as strings |
| Sources, 16 bytes each | component as a string |
| Handlers, 24 bytes each | scheduled action number, component as a string |
| String area | the strings, which entries name by offset and length |

Every table grows with what it holds, so memory bounds a policy rather than a
count. The limits that stay are those of the interfaces a policy feeds: an
operation id fits a facet entry (`CFENTRY-OP-ID-MAX`), and a preset fits an
access profile, whose id and label hold 1 to 64 bytes.

`PPOL-VALID? ( record size -- flag )` checks a record whole:

- the header, the format, and sizes that add up exactly;
- every string lies in the string area, holds at least one byte and is UTF-8;
- every operation has effects among observe, navigate, mutate and persist,
  and takes one of two shapes: an observation, with the observe flags and the
  observe effect alone, or a change, with the review flags and a navigating,
  mutating or persisting effect; its result bound is at least 4; no
  operation appears twice;
- every preset has a positive selector and an id of its own, and is a valid
  access profile (`AAP-VALID?`);
- every member names a preset and an operation that are there, once, and the
  operation fits the preset: its effects are among the preset's, an
  observation needs a preset that observes, and a change one that has
  changes reviewed;
- no lend twice, one publisher per owner, each source once, and one handler
  for each action, each action a positive number.

Destructive and external effects are refused whatever a policy says, until a
decision opens them.

A builder collects a description and encodes it: `PPB-INIT`,
`PPB-OPERATION+`, `PPB-PRESET+`, `PPB-INCLUDE`, `PPB-PRINCIPAL!`,
`PPB-LEND+`, `PPB-PUBLISHER+`, `PPB-SOURCE+`, `PPB-HANDLER+`, then
`PPB-BUILD ( builder -- record size status )`, which allocates the record and
checks it, and `PPB-FREE`. The builder borrows its strings until the build.
Accessors read a valid record in place: `PPOL-COUNT`, `PPOL-ENTRY`,
`PPOL-STR`, `PPOL-PRESET-FIND`, `PPOL-INCLUDES?`, `PPOL-PRESET>PROFILE`,
`PPOL-PRINCIPAL$`. `PPOL-DIGEST` gives the SHA3-256 digest of the record's
bytes.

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

Desk's authority service (`interop/run-authority.f`) works from the policy
alone. It fills and checks the Agent's access profile with `PPOL-PROFILE!`
and `PPOL-PROFILE?`, and compiles each run's frozen authority: a child of the
Practice's Context, a facet allocated for the operations the run's preset
includes, each bound to a live instance of the exact trusted built-in its row
names, and a Mandate of the preset's budgets.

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

Development images enroll no Practice of their own. Their boot calls
`PRACTICE-DEV-PROVISION ( set -- status )` over the default place set, which
writes the development Practice into a home that is there and holds no head:
the policy into its first slot, then the head, whose identity is the number
1 in its first cell, with the number 2 as its current root, and whose
`GRANT-ROOT` pins the policy. A home that holds either head slot is left as
it is, so a damaged Practice stays Desk's recovery work, and a home that is
not there is not blank media.

`PRACTICE-DEV-POLICY ( -- record status )` builds its policy: the
operations and presets the Desktop's Agent has reached, the Agent as the
agent principal, the resource owner directory lent to Library and the
Bluesky account's sign-in to Streams, Library as the publisher of its
documents' owner, Daybook as the source of scheduled work, and the Agent as
the handler of scheduled Agent runs. Chat only reaches no operation, Practice
read only reaches 13 observations, Practice assist 23 operations and
Practice Library Burrow 24.
