<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# A Practice's manifest

A Practice's manifest names the components it runs: the
[residents](resident.md) Desk opens before any lens, in order, each with the
shell roles it may take, and the lenses the Practice opens or offers. The
head's manifest root (`PHEAD.MANIFEST-ROOT`) pins the record's exact bytes
by their SHA3-256 digest, so one head names one manifest, as its grant root
names one [policy](practice-policy.md).

## The record

`runtime/practice-manifest.f` defines it. The record is pointer-free: a
header of cells (magic, format, size, each table's count and the string
area's size), the residents' table, the lenses' table and a string area
that entries name by offset and length. Both entries are a component id, a
cell and a binding's name, which only a lens gives:

| Table | Cell |
|---|---|
| `PMAN-RESIDENTS` | The shell roles (`RES-ROLE-NOTICE`, `-STATUS`, `-PROMPT`, `-FOCUS`) |
| `PMAN-LENSES` | How the Practice uses the lens: `PMAN-LENS-F-ENTRY`, opened when the Practice activates, and `PMAN-LENS-F-OFFER`, offered on Desk's launcher |

A lens, entry or offered, may name a binding of the Practice
([practice-binding.md](practice-binding.md)), the place or the resource it
opens on. The record's format is 2 since lens entries gained the binding; a
record of format 1 is refused as any invalid record is, and the update of a
kept volume writes its records again in the format the running code reads
([practice-enroll.md](practice-enroll.md)).

`PMAN-VALID? ( record size -- flag )` checks a record whole: its header and
sizes, every string a nonempty UTF-8 string in the string area, known roles
and lens uses, a lens used some way, a binding's name by the place-name rule
and on a lens only, no component twice in a table, and at most one
resident holding the quick prompt; when it answers false,
`PMAN-REFUSED ( -- table index )` says which entry it refused, or -1 -1 for
the header and sizes. A builder (`PMB`) collects a
description, borrowing its strings (`PMB-RESIDENT+ ( component-a
component-u roles builder -- status )`, `PMB-LENS+ ( component-a
component-u flags binding-a binding-u builder -- status )`, the binding 0 0
for none), and `PMB-BUILD` encodes it into one allocated record and checks
it.
`PMAN-RESIDENT? ( component-a component-u record -- roles flag )` answers
whether the manifest runs a component's resident and with which roles, and
`PMAN-LENS? ( component-a component-u record -- flags flag )` whether it
names a component as a lens and how it uses it,
`PMAN-LENS-INDEX ( component-a component-u record -- index | -1 )` which
lens row names a component, and `PMAN-LENS-BINDING$ ( index record -- a u )`
the binding lens INDEX opens on, or 0 0.

The lenses' table holds the Practice's entry lenses (release plan Part 5a),
which enrollment writes from the description's `[[practice.entry]]` and
`[[practice.offer]]` rows ([practice-enroll.md](practice-enroll.md)): an
entry row opens and is offered, an offer row is only offered. When the
Practice activates, Desk opens each entry lens after the residents, in the
table's order, and offers each offered lens on its launcher
([desk.md](../tui/applets/desk/desk.md#entry-lenses)). The Practice declares
the lenses; Desk owns their layout, focus and the order it opens them in.
An entry or offer row may name the binding the lens opens on: however the
lens opens, when the Practice activates or from Desk's launcher, Desk sends
it the binding as a `resource.open` request once it has opened
([practice-binding.md](practice-binding.md#a-lens-on-a-binding)).

## Its two slots

`runtime/vfs-practice-manifest.f` keeps the record in
`/practice-manifest-a.bin` and `/practice-manifest-b.bin` beside the head,
as a store of [vfs-practice-record.f](../../akashic/runtime/vfs-practice-record.f)
bound to the manifest's kind (`PMANVFS-INIT`). The policy's slots use the
same store with the policy's kind: a load accepts only a slot whose record
has the pinned digest and passes the record's validator, and a save writes
the slot the accepted record is not in, under the next generation, before
the caller publishes a head that names its digest.

## When Desk has none

Desk loads the manifest when it activates the Practice, beside the policy,
and keeps it as `DESK-PRACTICE-MANIFEST`. When the head names no manifest,
or no slot holds the record it names whole, Desk runs no resident and opens
no lens, and its status field reads `[Practice: manifest]`; recovery,
fallback and a missing policy, which come first, say so instead.

## The development Practice

Development images enroll the development Practice
(`toolchain/image/development-practice.toml`,
[practice-enroll.md](practice-enroll.md)). Its manifest runs two residents:
the Agent's, with every shell role (notice, status, prompt and focus), and
then Daybook's, with the notice role. Its file names no lens: each
development composition adds the lenses of the applets its image holds,
each applet with a tile an entry lens and any other an offered one, in
their order (`desktop_practice` in `toolchain/image/desk.py`).
