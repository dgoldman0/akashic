<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Enrolling a Practice

A Practice's records, its [policy](practice-policy.md), its
[manifest](practice-manifest.md), its [binding record](practice-binding.md)
and the head that pins them ([practice.md](practice.md)), are written once, by the guest's own Practice
code, from a description: TOML text written as a configuration's `[practice]`
tables are. `akashic/runtime/practice-enroll.f` is the description's one
reader and checker and the one writer of a new Practice.

## When it runs

The image tool enrolls an image's Practice when it builds the home the
Practice lives in (`toolchain/image/enroll.py`). An image spec names its
description (`ImageSpec.practice`): a configuration's `[practice]` tables as
its file holds them ([configuration.md](../image/configuration.md)), or, for
the harness's development images, `toolchain/image/development-practice.toml`.
The build makes a small linked image of its own, with the closure of
`runtime/practice-enroll.f` and the same place declarations as the image's
own boot, puts the description in its boot script byte for byte, and boots it
once in MegaPad's simulator. When the image has a system volume, the boot
reports it too, without mounting it, so the volumes a bound place may name
are the image's. The image also loads the realize module of each package
whose main module the image holds, so the owners of the resources a Practice
binds can realize them ([practice-realize.md](practice-realize.md)); the
build reads nothing of the description to choose them. It loads each
script module the image holds as well, so the guest finds the code id of
each script the Practice names registered
([practice-script.md](practice-script.md)). Its boot enrolls the Practice
into the default place set's home and prints one outcome line, which the
build reads.

- With the user volume, the home is the volume's records place. A fresh
  volume is enrolled when the build makes it. A volume the build keeps goes
  through the update form, which brings its Practice to the description.
  Once the boot has printed its outcome it unmounts the volume, which writes
  the volume's journal home: the volume the build keeps or ships is clean, so
  a machine's first boot replays nothing and tools that read the volume from
  outside find the records. A boot that cannot unmount the volume fails the
  build.
- Without it, the home is the boot volume's root, which every build makes
  anew. The enrollment boot writes the records onto a boot volume of its own,
  and the build carries each file and folder that boot added into the
  image's boot volume as it is, a bound place's folder among them.

A build that records its modules' token forms, as the shipping form does,
enrolls once, before it records: the boot that records the token forms boots
a copy of the user volume the image ships, or carries the files the boot
volume's enrollment added, and enrolls nothing of its own. Its token forms do
not depend on the Practice, but a boot script that reads it, as one that
seeds an applet's records does, finds it there. A kept user volume is copied
as it is and brought to the description afterwards.

A refusal fails the build with the guest's reason, and a fresh user volume
whose enrollment failed is removed, so the next build makes it again. The
build writes none of the records' bytes. The simulator's entropy source is a
deterministic model, which the enrollment boot seeds from the host's random
source, so each home's Practice draws an identity of its own.

The image's own boot writes no Practice. A home without a valid head starts
Desk in recovery, read-only and without the Agent, as a damaged head does. An
image spec that names no description gets a home without a head.

## The words

- `PRACTICE-ENROLL ( desc-a desc-u set -- status )` writes the Practice the
  description describes into SET's home when that home is there and holds
  neither head slot. It runs in this order:
  1. It reads and checks the whole description: its rows, the policy and
     the manifest, and the binding record with a placeholder locator for
     each bound resource, so the record's own checks read every binding
     before any owner writes.
  2. It draws the head's `ID`, 32 bytes from the machine's entropy source
     (`ENTROPY-FILL`).
  3. It takes each bound place: declared as the activation will declare it,
     its writable folder made when it is not there, and its read-only
     folder refused then. A place SET holds under the binding's name is the
     set's own, whose folder its composition made, and a place on a volume
     the boot reported without attaching it, as the system volume, is left
     as it is.
  4. It asks each bound resource's owner to realize it, under that
     identity, in the home of its component's stores, with what its seed
     imports ([practice-realize.md](practice-realize.md)), and refuses an
     answer that is not a locator of the binding's owner.
  5. It writes the policy into its first slot, the manifest into its first
     slot, the binding record, with each owner's locator, into its first
     slot when the description binds a place or a resource, and last the
     head, in both of its slots, so no head ever names a record that is
     not there.

  The head's `CURRENT-ROOT` is the SHA3-256 digest of the description, its
  `GRANT-ROOT`, `MANIFEST-ROOT` and `BINDING-ROOT` the digests of the
  records' bytes, `BINDING-ROOT` zero when nothing is bound; `PREVIOUS-ROOT`
  is zero. A home that holds either head slot is refused: enrollment never
  replaces a Practice.
- `PRACTICE-REENROLL ( desc-a desc-u set -- status )` is the update form.
  It reads the description first, so a description the code now refuses
  fails the update whether or not its text changed. It then compares the
  description's bindings with the binding record the head pins, by name:
  - a binding in both keeps what the Practice holds, a resource the locator
    its owner answered, so its seed does not run again, and takes the
    description's label, roles, grants and access ceiling;
  - a new binding is taken or realized as at enrollment, under the head's
    identity;
  - a binding the description dropped leaves the record, while its folder
    and its resource stay where they are;
  - a name whose kind, owner, volume or folder changed is refused, naming
    both of its definitions, as in `practice.binding[0]: the Practice binds
    'src' to user:/src, not user:/sources; a new name binds a new thing`.
    Data never moves to follow a description.

  It compares the description's scripts with the policy the head pins, by
  name, and writes nothing for them but the policy: a script is new when
  that policy lacks its name, changed when its engine, code id, version,
  budgets or rows digest differ, so the person approves it again, and
  dropped when the description lacks it; a policy whose format the code no
  longer reads holds no script for the comparison
  ([practice-script.md](practice-script.md#when-the-description-changes)).
  A head that pins a binding record no slot holds is refused
  (`PENROLL-S-LOST`), and a read-only Practice takes and realizes nothing,
  so a new resource binding there is refused. While the head's
  `CURRENT-ROOT` is the description's digest and its `GRANT-ROOT`,
  `MANIFEST-ROOT` and `BINDING-ROOT` are the digests of the records the
  description makes, it writes nothing. Otherwise it writes the new
  records into the slots the accepted ones are not in and publishes the head's next
  revision, of the same identity, whose `PREVIOUS-ROOT` is the old current
  root; a crash before the head leaves the old head naming the old records.
  Comparing the records as well as the description's digest matters when
  the records' format changes: a kept volume whose description did not
  change still gets records in the format the running code reads, where
  comparing the digest alone would leave records the code refuses and start
  Desk in recovery. A home with no head slot is enrolled as
  `PRACTICE-ENROLL` enrolls it, and a home whose head slots hold no valid
  head is refused and left as it is, for Desk's recovery. Until a screen
  lets a person change a Practice's rules, the description is their only
  source, so an update overwrites nothing a person chose.
- `PENROLL-READ ( desc-a desc-u -- policy manifest bindings status )`
  reads a description into its records, allocated, which the caller frees
  with `PPOL-FREE`, `PMAN-FREE` and `PBND-FREE`, the binding record 0 when
  the description binds nothing, and writes nothing. It realizes no
  resource, so it refuses a description that binds one: only the owner,
  when the Practice is enrolled, answers a bound resource's locator. Checks that need the
  development Practice's records read them this way
  (`DEVELOPMENT_POLICY_FORTH` in `toolchain/image/desk.py`).
- `PENROLL-REPORT ( status -- )` prints the outcome line: `PRACTICE
  ENROLLED`, `PRACTICE UPDATED` or `PRACTICE CURRENT`, or `PRACTICE REFUSED`
  and why. After `ENROLLED` or `UPDATED` it says what the write did to the
  Practice's scripts when it made one new, changed or dropped, as in
  `PRACTICE UPDATED scripts: notes changed, tidy dropped`; at enrollment
  every script is new. `PENROLL-WHY$ ( -- a u )` gives what the last
  refusal of a description said, and `PENROLL-SCRIPTS$ ( -- a u )` what the
  last write did to the scripts, empty when it did none of that.

The statuses, `PENROLL-S-*`: `OK`, `CURRENT`, `REFUSED` (the description, a
place enrollment cannot take, or an owner's refusal), `HELD` (the home holds
a Practice), `DAMAGED`, `NO-HOME`, `READONLY`, `ENTROPY`, `IO`, `NOMEM` and
`LOST` (no slot holds the binding record the head pins).

## The description

The reader walks the text once. It refuses a table, key or value it does not
know, a key set twice or missing, a table given twice, and a value of the
wrong kind, and says where: the table, the row of an array of tables, and
the key, as in `practice.preset[2].flags: not a preset flag 'context'`. It
then builds the records, whose own checks (`PPOL-VALID?`, `PMAN-VALID?`,
`PBND-VALID?`) say which entry they refuse (`PPOL-REFUSED`, `PMAN-REFUSED`,
`PBND-REFUSED`), and the reader names the row that entry came from, and the
key for a binding's roles, readers and writers, as in
`practice.binding[1].roles: the binding record's checks refuse it`. Strings may hold TOML's escapes, which
the reader decodes; whole numbers are decimal, grouped by underscores if
written so, and at most what a cell holds.

| Table | Keys |
|---|---|
| `[practice]` | `agent`, the component the Practice names as its agent principal |
| `[[practice.entry]]` | `component`, a lens Desk opens in a tile when the Practice activates, in the order of the rows, and offers on its launcher; `binding`, a binding of the Practice the lens opens on |
| `[[practice.offer]]` | `component`, a lens Desk offers on its launcher without opening it; `binding`, a binding of the Practice the lens opens on |
| `[[practice.resident]]` | `component`; `roles`, the shell roles it may take: `notice`, `status`, `prompt`, `focus` |
| `[[practice.preset]]` | `selector`, the Agent's preset: `chat-only`, `practice-read`, `practice-assist` or `practice-library-burrow`; `id`; `label`; `flags`: `chat-history`, `context-observe`, `review-changes`; `effects`; `disposition`: `read-only`, `proposal` or `commit`; the numbers `history-items`, `history-bytes`, `time-ms`, `memory`, `tokens`, `tools` and `disclosure` |
| `[[practice.operation]]` | `component`; `operation`; `effects`; `result`, which only narrows the bound the operation's owner states; `presets`, the selectors of the presets that include it; `scripts`, the names of the scripts that hold it; `scope`, `any` for an operation that reaches whatever its owner allows |
| `[[practice.operation.scope]]` | a term of the `[[practice.operation]]` row before it: `key`, the operand it narrows; `bindings`, the bindings of the Practice every resource that operand names lies within; `revision` and `digest`, the operand keys that carry a bound resource's exact state |
| `[[practice.script]]` | `name`, a place-name of its own in the Practice; `label`; `engine`, `native`; `code`, the code id the script's module registers; the budgets of one run, `steps`, `calls`, `changes`, `time-ms` and `disclosure`; `backlog`, the changes that may wait; and `run-now`, `true` when the person may start it by hand |
| `[[practice.script.trigger]]` | a trigger of the `[[practice.script]]` row before it: `feed`, the operation of the change feed it follows, and `component`, the component that publishes it; `binding`, the binding it follows; `kinds`, the kinds of change that start a run |
| `[[practice.lend]]` | `service`, lent beyond its own component to `component` |
| `[[practice.publisher]]` | `owner`, a resource owner, and `component`, the one that may publish it |
| `[practice.dispatch]` | `sources`, the components that may hand scheduled work to Desk's broker |
| `[[practice.dispatch.handler]]` | `action`, a scheduled action by its catalog name (`SACT-NAMED`, [scheduled-actions.md](../interop/scheduled-actions.md)), and `component`, whose handler runs it |
| `[practice.places]` | `readers` and `writers`, the components that read and that write the Practice's bound places, unless a binding names its own |
| `[[practice.binding]]` | `name` and `label`; `roles`, names components look the binding up by, `documents` among them; and for a place `volume`, `folder`, `access` (`read-only` or `writable`), and its own `readers` and `writers`; or for a resource `owner`, `component`, and its seed: `import`, the file or folder it imports, or `url`, the URL it names, such as a feed's |

A preset needs every key but its `flags` and `effects`, which are empty
when left out: each of its numbers is written out, so none is zero by
omission. How a number is written follows from what the Agent's Mandate
makes of a zero there:

- `time-ms`, `memory` and `tokens` take a positive whole number, or `any`
  for no bound of the preset's own, which the preset holds as 0. A zero time
  budget gives a run no deadline of its own, a zero token budget lets a
  turn's output take the provider's maximum, and nothing meters memory yet:
  the Mandate checks its memory budget only for sign. The reader refuses 0
  for these keys, so a preset is unbounded only where it says `any`.
- `history-items`, `history-bytes` and `tools` take a whole number, 0
  included, where 0 means none: no prior messages, and no tool use, since a
  run's tool reservation refuses a budget below 1. The policy's checks hold
  the history numbers to 0 without `chat-history` and above 0 with it.
- `disclosure` takes a whole number, which the policy's checks hold to at
  least 1 and at least `history-bytes`.

An operation needs its `component`, `operation` and `effects`, names its
holders, the presets in `presets` and the scripts in
`scripts`, at least one of them (`practice.operation[0]: no holder: name a
preset in presets or a script in scripts`), and states its reach: `scope = "any"` when it reaches whatever
its owner allows, or terms in `[[practice.operation.scope]]` tables after
its row, which narrow it to what the Practice binds
([practice-policy.md](practice-policy.md)). The reader refuses a row that
states neither (`practice.operation[0].scope: missing: any, or terms in
[[practice.operation.scope]] tables after the row`), a term with no row
before it, and a term after a row whose scope is `any`. A term needs its
`key` and `bindings`, at least one, each a binding the description binds,
which the reader refuses otherwise (`practice.operation.scope[0].bindings: not a binding of this
Practice 'away'`); its `revision` and `digest` are optional. Each binding
of a term becomes a row of the policy's Scopes table. Effects are `observe`, `navigate`, `mutate`, `persist`,
`destructive` and `external`, of which the policy's checks refuse the last
two until a decision opens them. An operation whose effects are `observe`
alone is an observation the Agent makes on its own; any other is a change a
person reviews before it commits. The largest result an operation answers
is its owner's to state, once, on the operation's capability
(`CAP.MAX-RESULT`), and a row states `result` only to narrow it: a number of
bytes, `locator` for the longest locator a schema admits
(`IRES-VFS-URI-MAX`), or `any`, which narrows nothing, as leaving the key out
does. Desk refuses to compile a row whose bound is larger than its owner's
([desk.md](../tui/applets/desk/desk.md#the-agent-principals-authority)).

A holder holds an operation in at most one row, so the reader refuses a
preset or a script named in two rows of the same operation
(`practice.operation[1].presets: the preset holds this operation in another
row 'practice-read'`); a script that needs a narrower reach than a preset's
takes a row of its own, and a row may name presets and scripts at once.

A script needs every key but `run-now`: each budget is a positive whole
number, written out, so none is unbounded by omission. Its name is a
place-name the Practice gives no other script. Its `engine` is `native`,
whose code is a Forth module that registers the script's step word, and
the reader refuses a `code` that no module the enrollment image loaded
registered (`practice.script[0].code: no module of this image registers
this script's code 'org.example.script'`); the policy takes the version the
module registered. The image tool reads only the scripts' code ids, to
choose their modules
([practice-script.md](practice-script.md#the-image-tools-catalog)).

An operation row's `scripts` may name a script written before or after it.
The reader refuses a name that is no script of the description
(`practice.operation[2].scripts: not a script of this Practice 'notes'`)
and a row that navigates (`practice.operation[2].scripts: a script's
operations never navigate, and this one does 'notes'`).

A trigger belongs to the `[[practice.script]]` row before it and names at
least one kind of change, each by the place-name rule. Its feed must be an
operation its script holds, of the trigger's `component` and `feed`
(`practice.script.trigger[0].feed: its script holds no row of this
operation 'library.collection.changes'`), an observation, with a term over
the binding the trigger follows (`practice.script.trigger[0].binding: its
feed's row has no term over this binding 'corpus'`). A script follows one
feed over one binding in one trigger.

A description with scripts names the script runner,
`org.akashic.practice.scripts`, as a resident, as a source in
`[practice.dispatch]` and as the handler of `practice.script.run`, and
lends it the view of the policy's scripts in a `[[practice.lend]]` row of
`org.akashic.practice.scripts-view`, through which the runner reads its
scripts. The reader refuses it otherwise, naming the first script's row
and what is missing (`practice.script[0]: scripts need their runner as a
resident in [[practice.resident]] 'org.akashic.practice.scripts'`,
`practice.script[0]: scripts need their runner lent the view of their
scripts in [[practice.lend]] 'org.akashic.practice.scripts-view'`).

Each row goes to its builder in the order the text gives it, so the same
description always makes the same records; the memberships of scripts
follow those of presets, once every row is read. The entry and offer rows become
the manifest's lenses, in that order: an entry row with `PMAN-LENS-F-ENTRY`
and `PMAN-LENS-F-OFFER`, an offer row with `PMAN-LENS-F-OFFER`
([practice-manifest.md](practice-manifest.md)). A component named twice
among them is refused by the manifest's checks, and the reader names the
row, as in `practice.offer[0]: the manifest's checks refuse it`. An entry
or offer row's `binding` names a binding the description binds, which the
reader refuses otherwise (`practice.entry[0].binding: not a binding of this
Practice 'work'`); however the lens opens, Desk sends it that binding once
it has opened ([practice-binding.md](practice-binding.md#a-lens-on-a-binding)).
The image tool reads only their components, to
choose the applets whose modules the image holds
([configuration.md](../image/configuration.md)).

The binding tables become the binding record
([practice-binding.md](practice-binding.md)). A binding needs its `name`, a
place-name such as `documents` that is its own in the Practice, and its
`label`, what a person reads for it. A place binding needs its `volume`,
one the machine's composition reports, whose name the reader refuses
otherwise (`practice.binding[0].volume: not one of the image's volumes
'nowhere'`), its `folder`, a path from the volume's root such as
`/documents`, and its `access`, the most any component gets there. Who
reads and who writes a bound place is the Practice's to say: the
`[practice.places]` table's `readers` and `writers` say it for every bound
place, and a place binding that names `readers` or `writers` of its own
names all of them, which replace the default list for that place; a writer
reads as well. A component's own description grants it nothing on a bound
place. A resource binding names the resource's `owner`, at most 64 bytes, and the
`component` whose realize word realizes it when the Practice is enrolled,
which the reader refuses when the image holds no such word
(`practice.binding[1].component: no realize word of this component is in the
image 'org.example.applet'`). Its `import`, when it has one, is the seed:
the locator of a file or a folder in a place the Practice binds,
`vfs://<binding>/<path>`, which the owner reads once, when it makes the
resource; the reader refuses one that names no place binding of the
description. Its `url`, when it has one, is a seed that names a URL, such
as the feed a Streams source follows: each feed is a binding of its own,
and the URL is a short value of the description, not a file's content. The
owner checks the URL, and an owner refuses a seed it does not take, naming
the binding. A place refuses both keys (`practice.binding[0].url: a bound
resource's seed names a URL, a place does not`). The record keeps neither:
a seed is used once, when the owner makes the resource. The record is written only when the description binds a place
or a resource, but the default list is checked either way.
