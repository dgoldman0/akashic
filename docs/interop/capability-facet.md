<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Capability facets

A capability facet (`akashic/interop/capability-facet.f`) says which
operations a run may name: each entry is one operation of one live
instance, bound to the instance's generation, with the exact effects it
may have, its flags (visible, invoke, observe on its own, commit after
review, commit within an approved permission, disclose its result) and the
most result it may disclose. The facet grants nothing by itself. Desk's
authority service compiles one for each Agent run from the Practice's
policy ([practice-policy.md](../runtime/practice-policy.md)), the run record
(`MRUN`, [delegated-call.md](delegated-call.md)) copies it whole, and the
request bus still checks and consumes a grant for every request the run
makes.

An entry may also carry a scope: terms that narrow its operation to what
the Practice binds ([practice-binding.md](../runtime/practice-binding.md)).
A term says that every resource the operand at its key names, one resource
or a list of them, lies within one of the term's values: a place, by its
name, or a resource, by its owner and identity. A term may name the
operand keys that carry a bound resource's exact state, its domain
revision and digest.

## The format (ABI 4)

A facet is one pointer-free allocation:

| Part | Contents |
|---|---|
| Header, 144 bytes | magic `CFCT`, ABI 4, the facet's size, its identity, the Practice's identity, the activation's epoch, the run's Context and its generation, the facet's revision, the count of its entries, flags (0), and the bytes of its scope area |
| Entries, 128 bytes each | target instance and generation, effects, flags, result bound, the operation's id (at most `CFENTRY-OP-ID-MAX`, 64 bytes, of UTF-8), and its scope's span in the scope area, as an offset and a length, 0 0 for none |
| Scope area | the spans, one for each scoped entry |

The facet's size follows from the entries it has room for and its scope
area: `CFACET-SCOPED-BYTES ( capacity scope-u -- u )`, and `CFACET-BYTES
( capacity -- u )` for a facet without scopes. `CFACET-SCOPED-INIT
( capacity scope-u facet -- )` and `CFACET-INIT ( capacity facet -- )` make
an empty facet of that size, and `CFACET-SCOPE ( facet -- a )` is where its
scope area starts, after the room for every entry. A compiler makes a
facet with room for exactly the entries it adds and their scopes, so
memory, not a count, bounds a facet. `CFACET-ADD` adds an entry,
`CFACET-NTH` and `CFACET-FIND` read them, and `CFACET-VALID?` checks the
facet whole: the header, the sizes, every entry, and every span, which
must lie in the scope area on a cell and parse.

`CFACET-ADD` also checks how an entry's flags go together. An entry that
observes on its own (`CFENTRY-F-AUTO-OBSERVE`) only observes and never
commits after review. An entry whose changes commit within a permission
the person approved (`CFENTRY-F-APPROVED`), so that a call of it needs no
review of its own, also commits after review (`CFENTRY-F-REVIEW-COMMIT`),
and its effects navigate, mutate or persist and are neither destructive nor
external. The shared call path issues such an entry's reviewed-commit grant
when the call is made ([delegated-call.md](delegated-call.md)). Desk's
compile of a Practice script's run, under the script's standing
permission, alone sets it
([desk.md](../tui/applets/desk/desk.md#a-practice-scripts-authority)).

A span is cells and strings padded to a cell. It holds the count of its
terms, then each term: its key's, revision key's and digest key's lengths
and the count of its values, then the three strings, then the values. A
value is its kind (`CFSCOPE-K-PLACE` or `CFSCOPE-K-RESOURCE`), its label's
and name's lengths, and for a resource its domain revision, its digest's
kind, its 32-byte identity and its 32-byte digest, which a place leaves
zero; then its name, a place's name or a resource's owner, and its label,
what a person reads for the binding. `CFSCOPE-SPAN-VALID? ( a u -- flag )`
checks a span: at least one term, each with a key and at least one value,
every string UTF-8 and at most `CFSCOPE-STRING-MAX`, 65,535 bytes, the
interface limit of a key, a name or a label, and nothing after the last
term. `CFENTRY-SCOPE ( entry facet -- term n )` gives an entry's first term
and its count, 0 0 for an entry without a scope, and `CFENTRY-SCOPE-LABELS
( xt entry facet -- )` gives XT ( a u -- ) the label of each binding the
scope lies within, once each. `CFENTRY-WITHIN$ ( -- a u )` is the words a
scoped operation's description adds before those labels, "Within the
Practice's bindings:", which the Agent's reduced tools and Desk's approval
of a script both say.

## Writing scopes

A compiler writes each entry's span with a scope writer (`CFSW-SIZE`
bytes), which grows as it writes, so it never needs to know the sizes
first:

```forth
W CFSW-INIT
W CFSW-SPAN-BEGIN
S" value" 0 0 0 0 W CFSW-TERM-BEGIN
S" work" S" Work" W CFSW-PLACE+
W CFSW-SPAN-END   ( at u )
```

`CFSW-TERM-BEGIN ( key-a key-u rev-a rev-u dig-a dig-u writer -- )` starts
a term, `CFSW-PLACE+ ( name-a name-u label-a label-u writer -- )` adds a
place and `CFSW-RESOURCE+ ( locator label-a label-u writer -- )` a
resource, from its qualified locator ([qualified-locator.md](qualified-locator.md)):
its owner, its identity and, for an exact locator, its domain revision and
digest. `CFSW-TERM-N` counts the term's values, and `CFSW-TERM-DROP` and
`CFSW-SPAN-DROP` drop a term or a span that holds nothing it can use.
`CFSW-SPAN-END ( writer -- at u )` gives the span's place among the
writer's bytes. Once every span is written, the compiler makes the facet
with room for `CFSW-BYTES`, copies them into its scope area, gives each
entry its span (`CFENTRY.SCOPE-AT`, `CFENTRY.SCOPE-U`), and frees the
writer (`CFSW-FREE`). `CFSW-STATUS` is `CFACET-S-FULL` once memory refused
the writer room.

## The matcher

One definition serves every caller. An operand is a field of a request's
arguments, a map; an input that is not a map is one operand, under the key
`value`, as the tools' JSON projection names it (`CFSCOPE-VALUE-KEY$`).

- `CFENTRY-SCOPE-ALLOWS? ( args schema entry facet -- flag )` says whether
  the arguments lie within the entry's scope: for each term, the operand at
  its key names one of its values, or for a list every element names one
  and the list holds at least one; and where the term names the keys of the
  exact state, the operands under them hold a bound resource's domain
  revision and its digest, as hexadecimal text or as bytes. A place matches
  a locator `vfs://<name>/<path>` whose path climbs no folder: no name of it
  is `..`. A resource matches a resource reference with its identity, or a
  qualified locator with its owner and identity. An entry without a scope
  allows any arguments.
- `CFENTRY-SCOPE-FILLS? ( key-a key-u schema entry facet -- flag )` says
  whether the scope fills the operand at a key: a term's key, when the term
  holds one resource and the field takes a resource, or the term holds only
  resources and the field takes a list; or the key of a resource's revision
  or digest. A place is never filled, since a path in it is the caller's to
  choose.
- `CFENTRY-SCOPE-FILL ( args schema entry facet -- status )` writes those
  operands into the arguments: a term's one resource, or every resource of
  the term into a list, over what was there, and then the exact state of
  the resource its operand names. It answers 0, or `CV-E-NOMEM` when memory
  refused them, and the caller checks the arguments whole, as it checks any.
- `CFENTRY-SCOPE-SCHEMA ( schema entry facet -- schema' | 0 )` gives the
  schema a call's arguments are read with once the scope fills those
  operands: a copy of the input schema without the fields it fills
  (`CS-WITHOUT` in `interop/schema.f`, which the Agent's gateway also uses
  to show a tool without its lineage), which the caller frees, a schema that takes no arguments for an input that is
  not a map and is filled whole, or 0 for the input schema itself when the
  scope fills none of it or memory refused the copy.

The Agent's tool gateway shows the model each tool its run's facet scopes
with that schema and the labels of its bindings in its description. The
shared call path ([delegated-call.md](delegated-call.md)) fills those
operands when the tool is called, before the arguments are sealed for
review, and the run's grant checks them with `CFENTRY-SCOPE-ALLOWS?`
([provider.md](../tui/applets/agent/provider.md)).
A facet's scope is frozen with it: a binding's resource that changes after
the run starts is read at the state the run sealed, unless the run's own
change moved it (below). Desk's broker compiles a scheduled Agent run's
facet from its permission alone, with entries for its one document and no
scope, and a script's run and watches through Desk's own compile, with the
scopes of the rows the script holds; Streams' Rabbit profiles compile
facets of their own, without scopes.

## A run's own writes

When a change the run itself made commits, the owner's result may give the
new exact state of the bound resource the change named, under the keys a
term carrying that resource's state takes: Library's create into a
collection answers the collection's `collection_domain_revision` and
`request_digest` once the document has joined it
([library.md](../tui/applets/library/library.md#public-capability-surface)).
`CFACET-STATE-ADVANCE ( args result entry facet -- n )` moves the facet's
view there. For each term of the change's entry whose operand in `args`
names one bound resource, every term of the facet that carries that
resource's exact state takes the revision and digest `result` gives under
its own keys, where the view held an exact state and `result` gives every
key the term names; a digest is 64 lowercase hexadecimal digits or its 32
bytes. It answers how many values moved, and the facet's revision counts
each advance that moved one. A resource bound by its identity alone stays
so, and a change that names a resource no term carries, or a result that
is not a map, moves nothing. The shared call path makes the advance once a
run's change has committed ([delegated-call.md](delegated-call.md#the-call)),
so the run reads its own writes; a change by anyone else still leaves the
view stale, and the owner refuses it. The state the change produced holds
whatever the resource took before it, from the run or from outside: the
owner applied the change to the resource as it then was, and its result
names that state exactly.

## Qualification

`local_testing/test_capability_facet_scope.py` writes two scoped entries
and checks the facet's checks, the matcher on places, paths, resources,
lists and exact state, and the fill. `test_run_authority.py` checks the
sizes, `test_agent_run_grant.py` the grant's check, `test_agent_tool_scope.py`
the gateway's reduced tools and fill through both remote providers,
`test_delegated_call.py` the read schema and the fill for a caller of its
own, the flags that go with `CFENTRY-F-APPROVED` and a run that reads its
own writes, and `test_desk_scoped_authority.py` Desk's compile of a
Practice's scopes. A fourth facet in `test_capability_facet_scope.py` moves
the view of the resource a committed change named: in every term carrying
its state, with the list's fill and check following it, and not for a
result without each key, a revision below 1, a result that is not a map or
a resource bound by its identity alone.
