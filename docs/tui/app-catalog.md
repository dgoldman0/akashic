<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Durable applet catalog

`akashic/tui/app-catalog.f` owns the installed-applet index at
`/app-catalog.bin`.  Only memory bounds how many rows it holds.  It uses a
strict version-two binary codec: exact file length, CRC-32, canonical zero
padding, valid UTF-8, one built-in/package kind bit, known flags only, and
unique nonempty component IDs.  Decode rejects trailing data and publishes no
partial candidate, and a file of any other version is invalid.  A file of N
rows takes `ACAT-FILE-BYTES` of N bytes, a 64-byte header and 464 bytes a row.
A row's flags are its policy, enabled, pinned and quarantined, and its kind,
built-in or package.

The live and candidate tables lie on the heap with the same room, which
doubles when a row needs it, 8 rows at least; the codec buffer takes the
length of the file it reads or writes.  An entry's address therefore holds
until the next row is added.  A row, a file or a table memory cannot hold is
refused with `ACAT-S-NOMEM`, and the catalog stays as it was.

Catalog mutations copy the live table into a candidate, encode it, and publish
it through `VREPL-REPLACE`.  Live memory changes only after the replacement's
commit point.  An uncertain replacement or invalid on-disk catalog enters
read-only recovery rather than guessing which state won.  A catalog over a
place it cannot write, as in a Practice's recovery, activates read-only: it
serves the rows it holds and its built-ins, and every mutation answers
`ACAT-S-READONLY` without touching the file.

Each 496-byte runtime row contains a 464-byte persistent prefix (flags,
quarantine reason, lengths, and fixed copied buffers for ID, title, version,
and installed-manifest path) plus runtime-only descriptor, load state, error,
and Desk slot fields.  Callers should use `ACE-ID$`, `ACE-TITLE$`,
`ACE-VERSION$`, `ACE-MANIFEST$`, `ACE.FLAGS`, `ACE.DESC`, `ACE.STATE`,
`ACE.ERROR`, and `ACE.SLOT` rather than depending on offsets.

## Main API

| Word | Stack | Meaning |
|---|---|---|
| `ACAT-NEW` | `( place -- catalog status )` | Allocate a catalog that keeps `/app-catalog.bin` in the place. A file the place cannot bind leaves the catalog to activate in recovery. |
| `ACAT-PLACE` | `( catalog -- place )` | The catalog's place, where installed packages' manifests and images are too. |
| `ACAT-ACTIVATE` | `( catalog -- status )` | Recover VREPL state and strictly load the target.  Missing is an empty usable catalog.  Over a place it cannot write, the catalog is read-only. |
| `ACAT-BIND-BUILTIN` | `( desc default-flags catalog -- status )` | Bind by exact descriptor component ID; a missing row is committed first. |
| `ACAT-UPSERT-PACKAGE` | `( ia iu ta tu va vu ma mu flags catalog -- status )` | Insert or transactionally update copied package metadata. |
| `ACAT-INSTALL-PACKAGE` | same | Alias of package upsert. |
| `ACAT-SET-FLAGS` | `( flags entry catalog -- status )` | Persist policy flags without changing kind. |
| `ACAT-QUARANTINE` | `( reason entry catalog -- status )` | Persist quarantine and disable the row. |
| `ACAT-RESOLVER!` | `( xt context catalog -- )` | Set lazy hook `( entry context -- desc status )`. |
| `ACAT-RELEASER!` | `( xt context catalog -- )` | Set its companion ownership hook `( desc context -- )`. |
| `ACAT-RESOLVE` | `( entry catalog -- desc status )` | Enforce policy, resolve lazily, validate APP-DESC and exact component ID, then cache. |
| `ACAT-ENCODE` | `( buffer capacity catalog -- length status )` | Encode the live table. |
| `ACAT-DECODE` | `( buffer length catalog -- status )` | Strictly decode and atomically replace the live table on success. |

Package upsert rejects a built-in ID collision.  Updating a package whose
`ACE.SLOT` is live returns `ACAT-S-BUSY`; a closed update replaces metadata and
clears its cached runtime descriptor only after persistence succeeds.  Existing
enabled/pinned/quarantine policy and quarantine reason survive an update.  No
row says what opens: Desk opens the entry lenses the Practice's manifest names
([desk.md](applets/desk/desk.md#entry-lenses)), each through its row.  The
catalog owns copies of all strings, so source/manifest buffers can be released
after a successful call.

Package descriptors returned by the resolver are cached until a successful
closed-package replacement or catalog teardown.  The releaser is called once
at that boundary and also discards a resolver result that fails descriptor or
exact-ID validation.  Failed persistence retains both the old row and cached
descriptor.  Built-in/static descriptors never pass through the releaser.

The module never evaluates manifest text and never loads an image.  Desk's
default resolver passes the copied `ACE-MANIFEST$` to the trusted-local app
loader only when a person's open or an entry lens actually opens a package,
and its companion releaser calls `ALOAD-DESC-FREE`.
