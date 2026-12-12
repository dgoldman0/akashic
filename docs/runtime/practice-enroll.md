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
are the image's. Its boot enrolls the Practice into the default
place set's home and prints one outcome line, which the build reads.

- With the user volume, the home is the volume's records place. A fresh
  volume is enrolled when the build makes it. A volume the build keeps goes
  through the update form, which brings its Practice to the description.
- Without it, the home is the boot volume's root, which every build makes
  anew. The enrollment boot writes the records onto a boot volume of its own,
  and the build carries each file that boot added into the image's boot
  volume as it is.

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
  neither head slot: the policy into its first slot, the manifest into its
  first slot, the binding record into its first slot when the description
  binds a place or a resource, and last the head, in both of its slots, so
  no head ever names a record that is not there. The head's `ID` is 32
  bytes from the machine's entropy source (`ENTROPY-FILL`); its
  `CURRENT-ROOT` is the SHA3-256 digest of the description, its
  `GRANT-ROOT`, `MANIFEST-ROOT` and `BINDING-ROOT` the digests of the
  records' bytes, `BINDING-ROOT` zero when nothing is bound; `PREVIOUS-ROOT`
  is zero. A home that
  holds either head slot is refused: enrollment never replaces a Practice.
- `PRACTICE-REENROLL ( desc-a desc-u set -- status )` is the update form.
  It reads the description first, so a description the code now refuses
  fails the update whether or not its text changed. While the head's
  `CURRENT-ROOT` is the description's digest and its `GRANT-ROOT`,
  `MANIFEST-ROOT` and `BINDING-ROOT` are the digests of the records the
  description reads into, it writes nothing. Otherwise it writes the new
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
  the description binds nothing, and writes nothing. Checks that need the
  development Practice's records read them this way
  (`DEVELOPMENT_POLICY_FORTH` in `toolchain/image/desk.py`).
- `PENROLL-REPORT ( status -- )` prints the outcome line: `PRACTICE
  ENROLLED`, `PRACTICE UPDATED` or `PRACTICE CURRENT`, or `PRACTICE REFUSED`
  and why. `PENROLL-WHY$ ( -- a u )` gives what the last refusal of a
  description said.

The statuses, `PENROLL-S-*`: `OK`, `CURRENT`, `REFUSED` (the description),
`HELD` (the home holds a Practice), `DAMAGED`, `NO-HOME`, `READONLY`,
`ENTROPY`, `IO` and `NOMEM`.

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
| `[[practice.offer]]` | `component`, a lens Desk offers on its launcher without opening it |
| `[[practice.resident]]` | `component`; `roles`, the shell roles it may take: `notice`, `status`, `prompt`, `focus` |
| `[[practice.preset]]` | `selector`, the Agent's preset: `chat-only`, `practice-read`, `practice-assist` or `practice-library-burrow`; `id`; `label`; `flags`: `chat-history`, `context-observe`, `review-changes`; `effects`; `disposition`: `read-only`, `proposal` or `commit`; the numbers `history-items`, `history-bytes`, `time-ms`, `memory`, `tokens`, `tools` and `disclosure` |
| `[[practice.operation]]` | `component`; `operation`; `effects`; `result`; `presets`, the selectors of the presets that include it |
| `[[practice.lend]]` | `service`, lent beyond its own component to `component` |
| `[[practice.publisher]]` | `owner`, a resource owner, and `component`, the one that may publish it |
| `[practice.dispatch]` | `sources`, the components that may hand scheduled work to Desk's broker |
| `[[practice.dispatch.handler]]` | `action`, a scheduled action by its catalog name (`SACT-NAMED`, [scheduled-actions.md](../interop/scheduled-actions.md)), and `component`, whose handler runs it |
| `[practice.places]` | `readers` and `writers`, the components that read and that write the Practice's bound places, unless a binding names its own |
| `[[practice.binding]]` | `name` and `label`; `roles`, names components look the binding up by, `documents` among them; and for a place `volume`, `folder`, `access` (`read-only` or `writable`), and its own `readers` and `writers`; or for a resource `owner` and `component` |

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

An operation needs its `component`, `operation`, `effects` and
`result`. Effects are `observe`, `navigate`, `mutate`, `persist`,
`destructive` and `external`, of which the policy's checks refuse the last
two until a decision opens them. An operation whose effects are `observe`
alone is an observation the Agent makes on its own; any other is a change a
person reviews before it commits. A result bound is a number of bytes,
`locator` for the longest locator a schema admits (`IRES-VFS-URI-MAX`), or
`any` for no bound of the operation's own.

Each row goes to its builder in the order the text gives it, so the same
description always makes the same records. The entry and offer rows become
the manifest's lenses, in that order: an entry row with `PMAN-LENS-F-ENTRY`
and `PMAN-LENS-F-OFFER`, an offer row with `PMAN-LENS-F-OFFER`
([practice-manifest.md](practice-manifest.md)). A component named twice
among them is refused by the manifest's checks, and the reader names the
row, as in `practice.offer[0]: the manifest's checks refuse it`. An entry
row's `binding` names a binding the description binds, which the reader
refuses otherwise (`practice.entry[0].binding: not a binding of this
Practice 'work'`); once the lens has opened, Desk sends it that binding
([practice-binding.md](practice-binding.md#an-entry-lens-on-a-binding)). An
offer row names no binding. The image tool reads only their components, to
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
place. A resource binding names the resource's `owner` and the `component`
whose code realizes it when the Practice is enrolled; no owner realizes one
yet, so the reader refuses resource bindings and names the owner. The
record is written only when the description binds a place or a resource,
but the default list is checked either way.
