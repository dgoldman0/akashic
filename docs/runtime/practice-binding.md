<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# A Practice's bindings

A Practice's binding record names what the Practice holds, each thing under
a name unique in the Practice: a place, which is a folder of one of the
machine's volumes, or one resource of one owner, such as a Library
collection or a Streams source, by the qualified locator its owner answered
when it realized the resource. `akashic/runtime/practice-binding.f` defines
the record; `akashic/runtime/vfs-practice-binding.f` keeps it in
`/practice-bindings-a.bin` and `/practice-bindings-b.bin` beside the head,
and the head's `BINDING-ROOT` pins the record's SHA3-256 digest, as its
`GRANT-ROOT` pins the policy ([practice.md](practice.md)). A head whose
binding root is zero binds nothing, and that is a valid Practice.

A binding grants nothing by being there. It makes a place or a resource the
Practice's own and gives it a name that components and the Practice's other
records can use. Who may act on it stays the policy's to say, and who reads
and who writes a bound place is the binding record's own to say, through
grants the Practice writes in its description. The policy can also narrow an
operation it grants to bindings by name, so an Agent run reaches only what
they hold ([practice-policy.md](practice-policy.md)).

## Who reads and who writes a bound place

The Practice decides it. Its description gives one default list of readers
and writers for its bound places (`[practice.places]`), and each place
binding may name a list of its own instead (its `readers` and `writers`),
which replaces the default for that place: the web server alone reads a
site, for example. A component's declared needs (`COMP.PLACE-NEEDS`) grant
nothing on a bound place; they still say what the component does. A writer
reads as well, and no grant is wider than the place's own ceiling, its
`access`.

In the record the default list is grants whose place is `PBND-DEFAULT`
(-1), and a place that names its own readers and writers carries
`PBND-PLACE-F-OWN` and grants of its own. `PBND-ACCESS` answers what the
record gives a component on a bound place: the access of its grant among
the place's own when the place names its list, else among the default
grants, never wider than the place's ceiling, and -1 when no grant names
the component. The places composition declares at boot, the origin, the
documents place and the home, keep the grants their holders' needs give
them ([places](../utils/fs/places.md)).

## The record

The record is pointer-free: a header of cells (magic, format, the record's
size, each table's count and the string area's size), four tables of
fixed-size entries in a fixed order, and a string area that entries name by
offset and length.

| Table | Entry |
|---|---|
| Places (`PBND-PLACES`) | name, label, the volume's name, the folder, the access ceiling (`PLACE-READ-ONLY` or `PLACE-WRITABLE`), flags (`PBND-PLACE-F-OWN`) |
| Grants (`PBND-GRANTS`) | a place's index, or `PBND-DEFAULT`; a component; the access it gets |
| Resources (`PBND-RESOURCES`) | name, label, the owner's id, the component that runs the owner, and the locator the owner realized, in fields: the resource's identity, the mode, the domain revision, the digest's kind, the digest and the projection |
| Roles (`PBND-ROLES`) | a binding's table and index, and the role's name |

Roles are names components look bindings up by. The runtime reads one,
`documents`, the place where a person's documents go, which at most one
place takes; the rest are the components': `modules` for the Workshop's
console, `site` for a web server, `calendar`, `corpus`, `feed`.

The record holds no pointer, instance, lens binding, acquisition token, live
grant, user choice or sample content. A resource's realized locator lies in
fields of its own, which `PBND-QLOC!` builds back into a qualified locator
([qualified locators](../interop/qualified-locator.md)), so an export never
carries one by accident.

`PBND-VALID? ( record size -- flag )` checks a record whole: the header and
the sizes; every string inside the string area, nonempty and UTF-8, a
resource's projection none for an identity locator; binding names that
follow the place-name rule and are unique across places and resources; each
place's volume name by the same rule, its folder by the rule
`PLACES-DECLARE` applies (`PLACE-FOLDER-VALID?`), a known access and known
flags; grants for the default or for a place that names its own list, with
a known access no wider than that place's ceiling, one per component and
place; resources whose fields make a locator `QLOC-VALID?` takes, an
identity locator holding no revision, digest kind, digest or projection;
roles by the place-name rule, for a binding that is there, none given twice
to one binding, and the documents role on one place at most.
`PBND-REFUSED ( -- table index )` says where the last refusal was.

Every table grows with what it holds, so memory bounds a record. The limits
that stay belong to interfaces: a binding or role name and a volume's name
follow the place-name rule (1 to 255 bytes), a folder fits `VFS-PATH-MAX`,
an owner's id and a projection fit the qualified locator's 64 bytes.

## Words

- Builder: `PBB-INIT ( builder -- )`; `PBB-BINDING+ ( name-a name-u
  label-a label-u table builder -- index status )`, a place or a resource;
  `PBB-PLACE! ( volume-a volume-u folder-a folder-u access flags index
  builder -- )`; `PBB-RESOURCE! ( component-a component-u locator index
  builder -- )`, which takes the owner and the realized fields from a valid
  locator; `PBB-GRANT+ ( place component-a component-u access builder --
  status )`; `PBB-ROLE+ ( table index role-a role-u builder -- status )`;
  `PBB-COUNT ( table builder -- n )`; `PBB-BUILD ( builder -- record size
  status )`, which encodes and checks the record and answers the builder's
  first refusal; `PBB-FREE ( builder -- )`. The builder borrows its strings
  until the build.
- Reading a valid record in place: `PBND-COUNT ( table record -- n )`,
  `PBND-ENTRY ( index table record -- entry )`, `PBND-STR ( field record --
  a u )`, the field words `PBND-E.NAME`, `PBND-E.LABEL`, `PBND-P.*`,
  `PBND-G.*`, `PBND-R.*` and `PBND-O.*`, `PBND-NAME$` and `PBND-LABEL$
  ( index table record -- a u )`.
- `PBND-FIND ( name-a name-u record -- table index )`, the binding of a
  name, or -1 -1.
- `PBND-ROLE-NEXT ( role-a role-u at record -- table index at' )`, the
  first binding at or after role entry AT that holds the role, and where to
  ask again; -1 -1 -1 when none is left.
- `PBND-OWNER-NEXT ( owner-a owner-u at record -- index at' )`, the first
  resource at or after resource AT that is the owner's, and where to ask
  again; -1 -1 when none is left.
- The view: `PBVIEW-INIT ( view -- )`, empty; `PBVIEW-SET ( record states
  view -- )`; `PBVIEW-VALID? ( view -- flag )`; `PBVIEW-RECORD ( view --
  record | 0 )`; `PBVIEW-STATE ( table index view -- status flags )`,
  `VFS-E-INVALID` 0 for a binding the view does not hold.
- `PBND-ACCESS ( component-a component-u place record -- access )`.
- `PBND-QLOC! ( index record locator -- status )`.
- `PBND-DIGEST ( record dst -- )`, `PBND-SIZE@`, `PBND-FREE`.
- The store: `PBNDVFS-INIT ( place store -- status )`, then the
  `PRECVFS-*` words of `runtime/vfs-practice-record.f`.

## Where a binding comes from

Enrollment writes the record from the description's `[practice.places]` and
`[[practice.binding]]` tables ([practice-enroll.md](practice-enroll.md)),
when the description binds a place or a resource; the default list is
checked even when nothing is bound. A place binding's volume must be one the
machine's composition reports; the guest refuses one the image lacks.
Enrollment makes a writable bound folder that is not there and refuses a
read-only one. A resource binding is realized by its owner's code when the
Practice is enrolled ([practice-realize.md](practice-realize.md)): the
realize word the binding's component registered makes or finds the resource
in the owner's own store, adds what the binding's seed gives, a file or a
folder it imports or a URL it names, and answers the locator the record
keeps: Daybook's document, a Library collection of captures, a Streams feed
source. The guest refuses a resource binding whose
component has no realize word in the image, and names the component.

Every development image's Practice binds the documents place of the form it
is built in, with the documents role: the user volume's `documents` place,
or without a user volume the boot volume's one place, `files`
(`documents_binding` in `toolchain/image/build.py`). The binding names the
place the image's boot declares.

Desk loads the record when the Practice activates, beside the policy and
the manifest, and keeps it as `DESK-PRACTICE-BINDINGS`. When the head names
a record that no slot holds whole, Desk has none and its status field reads
`[Practice: binding]`, after the policy's and the manifest's warnings
([desk.md](../tui/applets/desk/desk.md)).

## Bound places in the activation

Desk gives the record to its Practice's activation as soon as it has loaded
it, before it opens a resident or composes an applet, and the activation
takes in the places it binds (`PACT-BIND ( record pact -- status )`,
`runtime/practice-activation.f`). For each place binding it finds the
volume by its name, declares the place over the folder at its ceiling, or
finds it declared that way already (`PLACES-DECLARE-SAME`), labels it, and
holds it at that access, read-only in a read-only Practice. A binding that
names one of the places the boot declared and the activation's set holds,
as every development image's documents binding does, names the boot's
place; who reads and who writes it stays as the holders' needs say, since
the boot's own places keep their grants by need.

| A place binding's state | What the activation does | What a person sees |
|---|---|---|
| The folder is there on an attached volume | holds the place | nothing |
| The folder is missing, the volume attached and the place writable | makes the folder again, empty (`PBND-STATE-F-MADE`) | `[Practice: binding]` and a notice naming the binding |
| The volume is missing or its mount refused, or a read-only folder is absent | holds the place with its status, so a holder given it sees why and every call through it fails | `[Practice: binding]` and a notice naming the binding |
| The name is declared otherwise | the binding is unavailable and no set holds it | `[Practice: binding]` and a notice naming the binding |
| Recovery | binds nothing: there is no head and so no record | `[Practice: recovery]` |

`PACT-BOUND ( index pact -- place status flags )` gives a place binding's
state: the place, or 0 when the binding is unavailable; the reason it
cannot be used, or 0; and `PBND-STATE-F-MADE` and `PBND-STATE-F-BOOT`.
`PACT-BINDINGS-SHORT ( pact -- n )` counts the place bindings that cannot be
used or whose folder was made again, which Desk shows as
`[Practice: binding]`. When the Practice activates, Desk also says the first
of them in a warning notice, by its label and what happened to it, as in
"Bound place Documents: its folder was missing and is made again, empty.",
with how many more need attention when there are more. `PACT-UNBIND` drops
the bound places before the record is freed, and the activation's end drops
them too; declarations last the boot, so the next activation finds its
places again.

`PACT-PLACES` then gives an instance the bound places the Practice grants
its component (`PBND-ACCESS`), each at that access and never wider than the
activation holds it, after the places its needs give it of the boot's
places. A component the Practice's lists do not name gets no bound place,
whatever its needs, and a component whose list names it gets the place
whatever its needs. The place with the documents role is the instance's
documents place when its set holds it: where Pad starts an untitled document
and File Explorer opens. Pad and File Explorer write the boot's documents
place too, as their needs say; the role chooses where they start. A locator
naming a bound place, `vfs://<name>/...`, resolves in every set that holds
it, and File Explorer lists the bound places its set holds as rows of their
own, with the reason one cannot be used.

## The bindings view

Desk lends every component `org.akashic.practice.bindings`, a view of the
binding record its Practice's activation took and of each binding's state
there (`PACT-VIEW`, `runtime/practice-activation.f`). A component reads the
record in place through the view, `PBVIEW-RECORD`, and looks a binding up
by its name (`PBND-FIND`), by a role it holds (`PBND-ROLE-NEXT`) or by its
owner (`PBND-OWNER-NEXT`); `PBVIEW-STATE` gives a binding's state, for a
place what `PACT-BOUND` gives without the place itself: 0 or why the place
cannot be used, and its `PBND-STATE-F-*` flags. A resource binding has no
state of its own in the view, 0 0: the activation does not ask its owner
whether the resource is still there. A binding the view does not hold, in
an empty view or past its table's count, answers `VFS-E-INVALID` 0. The view
is the activation's and lasts as long as it does: it is empty until the
activation binds a record, in recovery and when the head's binding record is
lost, and again once Desk unbinds it.

A lookup grants nothing. A bound place reaches a component only in the
place set Desk gives it, at the access the Practice grants, and every call
on a bound resource still goes through the request bus under the policy.
No applet reads the view yet. It is where owners and lenses find what a
Practice binds for them: Library the collections bound as `corpus`, Streams
the sources bound as `feed`, and the Workshop's console the places bound as
`modules`.

## A lens on a binding

An entry or offer row of the Practice's manifest may name a binding
([practice-manifest.md](practice-manifest.md), format 2). However Desk opens
that lens, when the Practice activates or from its launcher, it sends the
lens the binding once the lens has opened, as a `resource.open` request: a
bound place as `vfs://<name>/`, the root of the place, and a bound resource
as the locator `PBND-QLOC!` builds. So an offered lens opens on its binding
as an entry lens does, and so does an entry lens a person closed and opened
again. The request goes through the capability the lens's component maps
`resource.open` to in its own intent table, as Pad's maps it to its open
capability, and comes from the system principal, so the bus's policy
decides it as it decides any request. Desk names no lens and chooses no
handler: the row names the lens, and the lens's own table names its
capability. Selecting a lens that is already open focuses it and sends
nothing, and an applet Desk starts minimized to publish its resource owner
is not opened as a lens.

When the lens has no such intent, the binding is not in the record or is
unavailable, or the lens refuses the request, Desk counts the lens with the
entry lenses that did not open, so the status field reads
`[Practice: lens]`, and says so in a warning notice: "A lens did not open on
the binding the Practice gives it."
