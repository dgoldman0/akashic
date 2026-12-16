<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Practice ownership and current boundary

Status: current prototype boundary. The runtime persists one minimal accepted
Practice head; it does not yet implement a catalog of named Practices or the
complete product surface described here.

A Practice answers: what activity am I in, what resources and roots are bound
into it, and what exact attenuated authority may act? It is durable contextual
structure, not a container that absorbs every product's records.

## Practice owns

- stable Practice identity and the accepted durable head;
- selected semantic root/resource bindings and vocabulary roots;
- candidate, attenuated, authorized, and revoked facets/authority policy;
- entry-lens declarations for an activity, separate from shell geometry; and
- recovery/read-only state and the minimum facts required for safe activation.

Practice does not own Library content or metadata, Streams sources or
observations, Daybook entries or schedule history, Grid workbooks, Agent
threads, arbitrary VFS trees, Desk layout/focus, or live provider/XIO state.
It is neither a universal knowledge base nor a workflow database.

## Binding, authority, and hosting are distinct

A durable Practice binding stores stable semantic RREF/root facts. It never
stores an activation-local `LBIND`, component pointer/generation, acquisition
token, live grant, or handler choice. A binding makes a resource relevant and
nameable; it does not copy the resource into Practice and does not grant read,
replace, refresh, delete, schedule, or external-effect authority.

Authority is declared and attenuated separately, then Desk and the Agent
runtime compile an exact live facet under the selected preset and Mandate.
Discovery, installation, visibility, a binding, or a preset is not by itself a
grant. A policy row may narrow its operation to bindings: its scope names the
bindings an operand's resources must lie within, and the compiled facet then
carries those bindings' resolved places and resources, so a binding bounds
authority the policy grants without granting any
([practice-policy.md](practice-policy.md)).

Practice owns which lenses form an entry into an activity. Desk owns the
validated shell layout, focus order, activation sequencing, and lifecycle that
realize those declarations. Desk may host Practice-scoped services, but it
does not thereby own the bound domain records.

## Exact targets

Consequential operations name the domain owner, stable target, complete
operands, and expected domain state. They may not depend on the current
Streams row, selected Daybook date, selected Grid cell, active Pad tab, focused
applet, or another hidden UI selection. Create/import instead uses its sealed
owner/catalog precondition plus an idempotency key. A qualified persistent
locator may be resolved to a live `LBIND` for a call, but failure never falls
forward to latest or ambient VFS access.

## Current implementation boundary

The landed runtime uses the fixed `/practice-head-a.bin` and
`/practice-head-b.bin` pair, in the home of the place set the Practice
activates over, for one minimal accepted head. It carries identity
and revision plus current/previous, binding, cell, grant, manifest, schema,
export root, retention policy, and activation policy. This is not a
multi-Practice catalog, naming UI, layout store, domain database, or general
resource browser.

A Practice is written once, from a description, by enrollment
([practice-enroll.md](practice-enroll.md)): when the image tool builds the
home it lives in, the guest's own Practice code reads the description,
draws the head's identity from the machine's entropy source, makes the
folders the Practice binds, has the owner of each resource it binds realize
that resource in the owner's own store ([practice-realize.md](practice-realize.md)),
and writes the policy, the manifest and, when the description binds
anything, the binding record, and last the head, whose current root is the
description's digest. A rebuild that keeps the home brings the Practice to
its description under a new head revision of the same identity whenever the
description, or the records it reads into, differ from those the head pins;
a binding the Practice holds keeps what it holds, and a new one is realized
then.
Nothing at boot writes a Practice, so a home without a valid head starts
Desk in recovery.

The head's grant root pins the Practice's policy, its rules for what may
act: the SHA3-256 digest of the policy record kept in `/practice-policy-a.bin`
and `/practice-policy-b.bin` beside the head ([practice-policy.md](practice-policy.md)).
A change writes the new record into the slot the accepted one is not in and
then publishes a head that names its digest, so every change to the rules is
a new head revision, and a record changed beside the head is refused. Desk
loads the policy when it activates the Practice and says when it has none.
Desk's rules about components come from it: which component gets each
service Desk lends across components, which component may publish each
resource owner, which components hand work to Desk's schedule broker and
whose handler runs each scheduled action, and which component is the agent
principal its authority service serves. Desk itself names no applet. The
policy also declares the Practice's scripts, the triggers that start them
and the rows each may call ([practice-script.md](practice-script.md)): the
Practice grants a script its authority and never owns its workflow, whose
cursors, queue and runs the script runner keeps.

The head's manifest root pins the Practice's manifest the same way, in
`/practice-manifest-a.bin` and `/practice-manifest-b.bin`
([practice-manifest.md](practice-manifest.md)): the residents Desk runs, in
order, with the shell roles each may take, and the lenses the Practice opens
or offers. A component's resident runs only when the manifest names it
([resident.md](resident.md)), and Desk opens the entry lenses after the
residents, in the manifest's order, and offers the offered ones on its
launcher; nothing else opens an applet when the Practice activates.

The head's binding root pins the Practice's binding record the same way, in
`/practice-bindings-a.bin` and `/practice-bindings-b.bin`
([practice-binding.md](practice-binding.md)): the places and resources the
Practice holds by name, the roles components look them up by, and who reads
and who writes each bound place, which the Practice decides through one
default list of readers and writers that each place binding may replace with
its own. A binding grants nothing by being there, and a component's
declared needs grant nothing on a bound place. A head whose binding root is
zero binds nothing. Desk loads the record beside the policy and the
manifest, and the activation takes the places it binds, so each component
is given those the Practice grants it; Desk says when the head names a
record it cannot load or a bound place cannot be used. The three
records' slots are stores of `runtime/vfs-practice-record.f`, bound to each
record's kind.

The store delegates only two-slot generation ordering and inactive publication
to `utils/generation-pair.f`. Practice still owns its exact record bytes,
paths, semantic head validation, status translation, fallback evidence, and
readonly recovery policy. Equal-generation records are accepted only when the
decoded heads are identical and deterministically select slot A; divergent
valid records fail closed as split-brain recovery evidence without publishing
either generation as authority. Semantic rejection records its generation in
the dedicated evidence field; when the older candidate is accepted, the
generation pair reclassifies and publishes that fallback consistently. A save
adopts the next generation in memory only after the inactive file has been
written and the place's sync succeeds.
Pair candidates retain stable descriptor identity while decoded heads remain
transient Practice-owned buffers used only for comparison and copying. Thus a
published selection cannot expose a head pointer after that buffer is freed.

L4 changes no persisted Practice bytes, paths, public word signatures,
activation order, or applet functionality. `PHEADVFS-SIZE` grows because the
current adapter directly embeds its caller-owned pair and candidates; callers
recompile against that current size, with no obsolete-size facade. RAM
authority now fails closed: split-brain evidence is separate from the
generation pair, and semantic fallback leaves every pair publication field
describing the accepted candidate. Multiple Practices, catalog/path design,
selection UI, entry-lens restoration, and richer inspection remain later
focused work; the prototype does not retain an obsolete parallel generation
implementation or a legacy compatibility path.

## Direction: several Practices at once

Not built. Desk holds one activation at a time; this section sets the
direction for the several Practices left to later work above.

- Closing a Practice ends its session and everything it started: the applet
  instances it opened, the Streams connectors that monitor for it, and any
  service it hosts. Monitoring that has to continue belongs to a Practice
  that stays open.
- A Practice decides how it presents itself. It can show its applets, or an
  integrated view of its own with the applets running unseen beneath it. The
  system always lists the Practices that are running, so each one can be
  found and closed.
- Each Practice runs its own instances of the applets it uses. Separate
  instances keep one Practice's records, connectors and grants out of
  another's reach by construction, at the cost of the memory each instance
  holds. Machine services, such as the external-I/O gate Desk hosts, stay
  single and serialize their users.
- A device that serves one holder at a time, such as an audio input or a
  core set aside for a receiver, belongs to one Practice until that Practice
  releases it. A second Practice that asks for it is refused visibly.
- Every request between components carries its Practice's identity, and a
  request that crosses Practices is refused. Scheduled-action permissions
  already refuse another Practice's ([schedule permission](schedule-permission.md));
  the request bus and the other capability paths take the same check.
- Each Practice runs within memory and processor budgets, so a Practice in
  the background cannot starve the one in front.

Already in place: each activation keeps its records in the home of its own
place set, starts a fresh epoch and root Context, and restores no grants,
handles, queues or runtime pointers from its head; consequential operations
name exact targets, never focus or selection, so the Practice in front cannot
steer one in the background; and ending an activation releases the places it
gave its component instances.

To build: several activations in Desk with their lifecycle and switching;
the catalog, selection and entry-view restoration; per-Practice applet
instances; Practice identity and the cross-Practice refusal on every request
path; arbitration of exclusive devices; per-Practice budgets; and a system
view of the running Practices.

The two risks to design against are leakage, where one Practice's records or
authority reach another, and unseen action, where a Practice in the
background acts without the user noticing. Separate instances and
Practice-tagged requests answer the first; the list of running Practices and
the rule that closing a Practice ends everything it started answer the
second. The built-in head validator checks structure alone, so a Practice
whose head comes from elsewhere should run only behind a validator backed by
a trust anchor.
