<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Resource owner directory

`akashic/interop/resource-owners.f` maps the owner id a
[qualified locator](qualified-locator.md) names (`QLOC-OWNER$`) to what
attaches a locator through that owner: its acquisition root and attach
word. The attach word has
[`RACQ-ATTACH`](resource-acquisition.md)'s effect,
`( locator root context rreg binding result -- status )`.

The component instance that runs an owner publishes it while it runs and
withdraws it as it stops. An owner id has one publication at a time. A
publication names its instance by id and generation, so a later instance
never replaces or withdraws an earlier one's. Only an instance that is held
may publish: one the component registry holds, as the instances requests
reach are, or one an optional holder holds, `( id generation context --
held? )`, which the host names with `ROWN-HOLDER!` for instances it keeps
live outside the registry, such as the instance a resident runs with
([resident.md](../runtime/resident.md)). A publication whose instance is no
longer held is dropped when it is next looked up, so an owner that stopped
without withdrawing is never reached.

The instance that publishes an owner may also name its describe word,
which answers a resource's current exact state:
`( locator root result -- status )`. It fills RESULT, a qualified locator,
with LOCATOR's resource in exact mode, its domain revision, digest and
projection as they stand now, and answers 0, or anything else when it
cannot say. `ROWN-DESCRIBER!` names it, for the instance whose publication
stands; a new publication starts without one, and the same instance
publishing again keeps it. `ROWN-DESCRIBE` asks it, with the publication's
root. Desk's authority service asks it for a bound resource whose
operation's scope carries the resource's exact state
([practice-policy.md](../runtime/practice-policy.md#desk)), and takes the
answer only when it is an exact locator of the same owner and resource.

An optional policy decides who may publish what:
`( owner-a owner-u instance context -- allowed? )`. Desk's policy lets
only the component the Practice's policy names as an owner's publisher
publish it, and only from an instance of that trusted built-in:
`org.akashic.library` only from `org.akashic.library.applet`.

The directory borrows each root, grows as owners publish, and is
caller-owned and caller-serialized.

| Word | Effect |
|---|---|
| `ROWN-SIZE` | `( -- u )` |
| `ROWN-INIT` | `( registry directory -- )` |
| `ROWN-FREE` | `( directory -- )` |
| `ROWN-POLICY!` | `( xt context directory -- )` |
| `ROWN-HOLDER!` | `( xt context directory -- )` |
| `ROWN-COUNT@` | `( directory -- n )` |
| `ROWN-PUBLISH` | `( owner-a owner-u root attach-xt instance directory -- status )` |
| `ROWN-WITHDRAW` | `( owner-a owner-u instance directory -- status )` |
| `ROWN-FIND` | `( owner-a owner-u directory -- entry\|0 )` |
| `ROWN-E.ROOT` `ROWN-E.ATTACH-XT` | `( entry -- a )` |
| `ROWN-ATTACH` | `( locator context rreg binding result directory -- status )` |
| `ROWN-DESCRIBER!` | `( owner-a owner-u xt instance directory -- status )` |
| `ROWN-DESCRIBE` | `( locator result directory -- status )` |

Statuses are `ROWN-S-OK`, `-INVALID`, `-TAKEN` (another instance publishes
that owner), `-NOT-FOUND`, `-NOMEM` and `-REFUSED` (the policy does not
allow it). An owner id is 1 to `QLOC-OWNER-MAX` bytes, as a locator can
carry. `ROWN-ATTACH` answers `RACQ-S-UNAVAILABLE` when no instance
publishes the owner the locator names, and `RACQ-S-INVALID` for a value
that is not a locator; otherwise it answers what the owner's attach word
answers. `ROWN-DESCRIBER!` answers `ROWN-S-NOT-FOUND` when no publication
of the owner stands and `ROWN-S-TAKEN` when another instance's does;
`ROWN-DESCRIBE` answers `ROWN-S-INVALID` for a value that is not a locator
and `ROWN-S-NOT-FOUND` when no publication of its owner stands or the
publication names no describe word, and otherwise what the describe word
answers.

## Users

Desk keeps one directory and lends it as the service
`org.akashic.runtime.resource-owners`, only to Library. Desk's holder holds
the instances its open residents run with, so a resident may publish an
owner it holds. Library publishes its projection root there, with its
describe word, from its resident while Desk runs when the Practice names
the resident, and otherwise from its live lens while its service is open,
and withdraws it before its service closes
([library.md](../tui/applets/library/library.md)). Desk's authority service
describes bound resources through it, and Desk's schedule broker attaches a
scheduled run's document through it, starting the owning applet minimized
when no one publishes its owner.

## Qualification

`local_testing/test_resource_owners.py` (native executor) checks
publishing, finding and withdrawing; what a publication must carry; that
one instance holds an owner and a later instance with the same id cannot
take it over; the policy; an owner whose instance is gone; growth past the
table's first room; attaching through the published owner; who names a
publication's describe word, what describing through it gives the word,
and that a new publication starts without one; and that an instance the
holder holds publishes while it is held, and its publication is dropped
once it is not.
