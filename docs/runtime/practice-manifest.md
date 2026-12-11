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
that entries name by offset and length. Both entries are a component id and
a cell:

| Table | Cell |
|---|---|
| `PMAN-RESIDENTS` | The shell roles (`RES-ROLE-NOTICE`, `-STATUS`, `-PROMPT`, `-FOCUS`) |
| `PMAN-LENSES` | How the Practice uses the lens: `PMAN-LENS-F-ENTRY`, opened when the Practice activates, and `PMAN-LENS-F-OFFER`, offered on Desk's launcher |

`PMAN-VALID? ( record size -- flag )` checks a record whole: its header and
sizes, every string a nonempty UTF-8 string in the string area, known roles
and lens uses, a lens used some way, no component twice in a table, and at
most one resident holding the quick prompt; when it answers false,
`PMAN-REFUSED ( -- table index )` says which entry it refused, or -1 -1 for
the header and sizes. A builder (`PMB`) collects a
description, borrowing its strings (`PMB-RESIDENT+`, `PMB-LENS+`), and
`PMB-BUILD` encodes it into one allocated record and checks it.
`PMAN-RESIDENT? ( component-a component-u record -- roles flag )` answers
whether the manifest runs a component's resident and with which roles, and
`PMAN-LENS? ( component-a component-u record -- flags flag )` whether it
names a component as a lens and how it uses it.

The lenses' table holds the Practice's entry lenses (release plan Part 5a),
which enrollment writes from the description's `[[practice.entry]]` and
`[[practice.offer]]` rows ([practice-enroll.md](practice-enroll.md)): an
entry row opens and is offered, an offer row is only offered. When the
Practice activates, Desk opens each entry lens after the residents, in the
table's order, and offers each offered lens on its launcher
([desk.md](../tui/applets/desk/desk.md#entry-lenses)). The Practice declares
the lenses; Desk owns their layout, focus and the order it opens them in.
A lens row holds its component and how the Practice uses it; a later
format can add the binding the lens opens on (release plan Part 5b).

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
