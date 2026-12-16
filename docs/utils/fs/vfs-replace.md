<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Checked VFS replacement

`vfs-replace.f` provides a bounded, crash-recoverable way to replace an
application file without truncating the live inode first.

```forth
REQUIRE utils/fs/vfs-replace.f
```

The module writes the candidate beside the target and reads it back. It then
publishes the candidate in the way the filesystem under the target allows:
by one rename over the target where a rename survives a power cut whole, and
otherwise through a durable rollback intent, a backup of the old target and
a sync after each step. It is intended for owner-side persistence such as
Desk applet text resources.

## Filesystem contract

Each descriptor owns four reserved absolute paths in one directory:

| Path | Purpose |
|---|---|
| target | Application-visible file |
| stage | Candidate written and read back before mutation of the target |
| backup | Old target during publication through the marker |
| marker | Fixed 64-byte, checksummed rollback intent |

Publication by one rename creates neither the backup nor the marker. Their
names stay reserved, since recovery inspects all four on every filesystem.

Paths are copied into the descriptor, cannot contain empty, `.` or `..`
components, and must be pairwise distinct. They follow the rules of the
volume the descriptor works on: a path is at most `VFS-PATH-MAX` (4,096) bytes,
and each name in it at most as long as the volume takes, which
`VFS-NAME-LIMIT` reads from the volume's `STATFS`. On ext4 a name may be 255
bytes; on MP64FS, whose directory entry holds 23 name bytes, it may be 23. A
path that breaks its volume's rule is refused with `VREPL-S-INVALID` when the
paths are set, before anything is written.

The descriptor is `VREPL-SIZE`, 96 bytes, and keeps the four paths end to end
in one block of heap memory allocated at their lengths when they are set. A
new set of paths replaces the block, and `VREPL-FINI` gives it back; an owner
calls `VREPL-FINI` before it lets go of a descriptor, as a store does when it
closes for good and an applet when it shuts down. A path of the full 4,096
bytes therefore costs its bytes only in the descriptors that hold one.

The four paths are private to one replacement descriptor. Applications must
not open them as ordinary resources or share them between targets.
Any existing target or companion must be a regular VFS file; a directory or
special-inode collision fails closed without mutation.

Resolution follows intermediate symbolic links under the ordinary VFS path
contract, but it never follows the terminal target, stage, backup, or marker
name.  Before a missing terminal name can be treated as absent, the shared
lexical parent must resolve successfully to a directory.  A terminal symbolic
link, a non-directory parent, or an unresolved parent therefore reports
recovery state without reading, renaming, or deleting the redirected object.

The marker checksum is corruption detection, not a MAC. A sandbox must deny
untrusted applets direct mutation of all companion paths; otherwise an applet
that can rewrite transaction metadata can defeat the recovery protocol. The
resource owner is the only semantic writer to the target and its companions.

`VREPL-DERIVE-PATHS!` reserves the `.s-`, `.b-`, and `.m-` filename prefixes
and derives fixed 23-byte companion names in the target directory from
SHA3-256 of the full target path. Every volume takes a name of 23 bytes, so the
companions fit wherever the target does, whatever the length of the target's
own name. Derivation is stable, not a claim of
collision-proof identity: owners must register one descriptor per canonical
target and must not permit two live descriptors to claim the same companions.
A target using a reserved prefix is rejected so it cannot masquerade as an
artifact.

## Protocol and commit point

`VREPL-REPLACE` begins the same way on every filesystem:

1. Recover any prior transaction.
2. Run the optional owner-supplied precondition.
3. Create the stage file and continue writes until every requested byte has
   been accepted. A zero, negative, or overlong write fails.
4. Reopen the stage and compare its exact length and every byte with the
   caller's source buffer.

It then asks the filesystem under the target what a power cut leaves there,
by reading the binding's capabilities, and publishes the stage in one of two
ways. Both stay, because a writable place may sit on either kind of
filesystem, and applets call the same word on both.

### Publication by one rename

A binding that sets `VFS-CAP-ATOMIC-MUTATIONS` and `VFS-CAP-RENAME-REPLACE`
leaves each namespace mutation whole or absent across a power cut, never a
later one without an earlier one, and renames over an existing file as one
such mutation; the [VFS contract](vfs.md#operation-table) states both
promises. ext4's staged-write binding is the binding that sets them.

5. Rename the stage over the target with `VFS-RENAME-AT`. The rename is the
   commit point.
6. Take a barrier (`VFS-BARRIER`), which makes the rename durable where
   mutations reach the medium only at a sync and answers at once where they
   reach it as they return.

The barrier after the verified stage made its bytes durable before the
rename, and the rename moves the name from the old file to the new one as
one mutation, on ext4 one journal transaction, so the save needs no marker
and no backup. A power cut before the rename's commit block reaches
the medium leaves the old target, or no target on a first save, and a stage
that recovery removes. A power cut after it leaves the new target and no
companion. The driver frees the old file's storage before the rename
returns, and the next mount's recovery frees it when the power cut came
first.

A refused rename has changed nothing. The routine removes the stage and
returns `VREPL-S-IO`, or `VREPL-S-RECOVERY` when the stage cannot be removed
either, as on a volume that a fault has turned read-only. A barrier that
fails after the rename returns `VREPL-S-UNCERTAIN`: a power cut may then
leave the old file or the new one. This publication never returns
`VREPL-S-COMMITTED-CLEANUP`.

The rename takes a target that another descriptor holds open as its victim,
and that descriptor goes on reading the old bytes. On ext4 the old file then
waits in the orphan file until the descriptor closes, and the volume takes
every other write meanwhile. A second save in that interval writes its stage
and renames it over the first save's file, which nothing holds, so that victim
drains at once beside the record the open file keeps; a sync lands the journal
with the record in place, and the descriptor's close drains it.
`local_testing/test_vfs_replace_ext4.py` holds that behavior.

### Publication through the marker and the backup

Every other binding, MP64FS and the RAM binding among them, publishes through
the steps built for a filesystem without a journal:

5. Take a barrier after the stage.
6. Create and read back the marker, then take a barrier. It records whether
   the target existed, the new length and CRC-32, the first 128 bits of
   SHA3-256 over the target path, and a CRC-32 of the marker record.
7. If a target existed, rename it to the backup name and take a barrier.
8. Rename the stage to the target name and take a barrier.
9. Remove the marker and take a barrier. This successful barrier is the
   commit point.
10. Remove the backup and take a barrier as post-commit cleanup.

A barrier is `VFS-BARRIER` ([vfs.md](vfs.md#sync-and-eviction)): a `VFS-SYNC`
on these bindings, whose changes reach the medium only at a sync.

Before the commit point, a durable marker means recovery rolls back. After
the commit point, no marker means the visible target wins and any remaining
backup is cleanup state.

This ordering is not a claim that the underlying filesystem is power-loss
atomic. A barrier there dispatches the binding's `SYNCFS` operation. A
disk-backed binding owns the durability semantics of `SYNCFS`, per-file
`FSYNC`, and lifecycle `UNMOUNT`; each successful durability path must finish
at a successful `VOL-FLUSH`. MP64FS writes its cached bitmap and directory
regions separately, so a torn sector or corrupt filesystem metadata can still
require lower-level repair. A failed write or flush keeps the binding dirty
and prevents the protocol from advancing its commit point.

`VFS-RAM-BINDING` deliberately implements `SYNCFS`, `FSYNC`, and `UNMOUNT` as
a no-op durability boundary. RAM-backed fixtures therefore verify ordering,
error propagation, and recovery decisions, not persistence across power loss.
Above the binding-owned lower boundary, the primitive guarantees checked
writes and a deterministic recovery policy for every state it publishes.

A binding that sets `VFS-CAP-ATOMIC-MUTATIONS` without
`VFS-CAP-RENAME-REPLACE` has no rename that can take the target as its
victim. It publishes through the marker and the backup, and with
`VFS-CAP-DURABLE-MUTATIONS` each barrier answers at once without a sync,
since each step is on the medium when it returns. The copy library ([vfs-copy.md](vfs-copy.md)) takes its barriers
through the same word, so a save and a copy order their steps by one rule.

### Cost on ext4

Both publications were measured on the exact emulator on 2026-11-15, on the
64 MiB test fixture volume with a 2 KiB `/doc.txt`, a mount arena of 524,288
bytes and a writer profile of 16 metadata, 16 data and 2 revoke credits. Each
row is the emulator's own count for the one interpreted line that ran
`VREPL-REPLACE`, with every row returning status 0. Seconds are system cycles
divided by 10^8, the processor time of a 100 MHz device; the emulator
completes storage transfers and flushes at once, so a device's storage
latency comes on top. Writes are 1 KiB blocks, and transactions are the JBD2
commit blocks among them.

| Case | Publication | Instructions | Cycles | Seconds | Writes | Flushes | Transactions | Syncs |
|---|---|---|---|---|---|---|---|---|
| Existing 2 KiB, new 2 KiB | one rename | 129.6 M | 165.6 M | 1.66 | 112 | 61 | 5 | 0 |
| | marker and backup | 385.9 M | 494.8 M | 4.95 | 319 | 210 | 12 | 6 |
| Existing 2 KiB, new 64 KiB | one rename | 206.6 M | 263.9 M | 2.64 | 234 | 94 | 8 | 0 |
| | marker and backup | 464.3 M | 594.7 M | 5.95 | 441 | 243 | 15 | 6 |
| Existing 64 KiB, new 64 KiB | one rename | 205.7 M | 262.7 M | 2.63 | 236 | 94 | 8 | 0 |
| | marker and backup | 463.0 M | 593.2 M | 5.93 | 441 | 243 | 15 | 6 |
| File absent, new 2 KiB | one rename | 66.9 M | 85.8 M | 0.86 | 70 | 39 | 3 | 0 |
| | marker and backup | 251.8 M | 323.0 M | 3.23 | 217 | 140 | 8 | 4 |

A save by one rename over an existing file takes five transactions: the
stage's create, its write, the rename, and two that drain the old file from
the orphan file. A first save takes the first three. A 64 KiB stage is
written in four transactions of 16 data blocks, the writer profile's data
credit, where 2 KiB takes one.

Every row began on a volume whose journal a sync had just landed clean, so
each includes the journal's activation, which the note below measured at
2.1 M cycles, 6 writes and 6 flushes for a single write. Publication by one
rename leaves the journal active, and the next save starts there: a second
2 KiB save over the 2 KiB file, with no sync in between, cost 157.2 M
cycles, 108 writes and 55 flushes. A save that is the first write of its
mount also carries the driver's ownership proof, which the note measured at
35.4 M cycles.

The marker rows are the measurement recorded in
[`user-volume-20261115.md`](../../../local_testing/evidence/user-volume-20261115.md),
taken at Akashic `86d817ea`, when every binding published through the
marker. The rename rows were taken by that note's method at Akashic
`dd275371` with MegaPad `5dd6fe1e`. A run of the same commit with the
capability cleared on the mounted binding took the marker protocol and
reproduced the note's four rows in every column, so the protocol costs on
ext4 what it did before the choice existed.

The volume's size was not varied. The note measured a single overwrite and
a sync at 4.6 times their 64 MiB cost on a 256 MiB volume, through
computation that grows with the volume, so both publications are expected
to cost more there; neither was run on a larger volume.

## A replacement bound for reading

`VREPL-READ-ONLY!` marks a descriptor read-only, and `PLACE-VREPL!` marks the
one it binds for reading ([places.md](places.md)): a store that keeps its
file through a replacement on a read-only place holds such a descriptor. A
read-only replacement changes nothing. `VREPL-REPLACE` answers
`VREPL-S-READ-ONLY` before it looks at the files, and `VREPL-RECOVER` only says
whether the target as found is the committed file:

| State found | Recovery's answer on a read-only replacement |
|---|---|
| no companion, or a stage or backup beside the target, or a stage alone | `VREPL-S-OK`; the stale companions stay |
| a marker | `VREPL-S-READ-ONLY`; only a rollback settles it |
| a backup where the target is missing | `VREPL-S-READ-ONLY`; only restoring it settles it |
| a namespace that breaks the contract | `VREPL-S-RECOVERY`, as on a writable replacement |

A store that receives `VREPL-S-READ-ONLY` says so in its own answer, so a
person sees that the place is read-only rather than that the save failed. The
same descriptor marked writable again recovers and saves as usual.

## Recovery states

`VREPL-RECOVER` is safe to run at activation before opening the target. One
recovery serves both publications, because it decides by the files it finds
and a volume shows which publication left them: a marker or a backup exists
only where the marker protocol ran.

| Durable state | Recovery decision |
|---|---|
| target + stage, no marker | Keep target; delete stale stage |
| stage alone: no target, backup or marker | Delete the stage; the target stays absent |
| target + stage + valid marker | Marker says old target is still live; delete stage and marker |
| backup + stage + valid marker | Restore backup to target; delete stage and marker |
| target + backup + valid marker | Publication was not committed; delete candidate target and restore backup |
| target + backup, no marker | Publication committed; keep target and delete backup |
| missing target + backup, no marker | Restore the known backup |
| marker says original was absent | Delete candidate target/stage and restore absence |
| corrupt or short marker | Fail closed; retain target, stage, and backup for inspection |
| valid marker claiming an old target, but no provable target or backup | Fail closed as recovery-required |

Recovery never deletes a known backup in an ambiguous marked state.

A power cut during publication by one rename leaves one of three states: the
target as it was, with or without a stage beside it; a stage alone, when the
save was the file's first; or the new target. The first two rows settle the
states that hold a stage, and the others need nothing. On a binding with
`VFS-CAP-DURABLE-MUTATIONS` recovery leaves out its syncs as the save does,
since each removal and rename is on the medium when it returns.

## API

Allocate `VREPL-SIZE` bytes for each descriptor.

```forth
CREATE document-save VREPL-SIZE ALLOT
document-save VREPL-SIZE 0 FILL

my-vfs document-save VREPL-INIT THROW

S" /notes.txt" document-save VREPL-DERIVE-PATHS! THROW

text-address text-length document-save VREPL-REPLACE

document-save VREPL-FINI DROP
```

### `VREPL-INIT`

```forth
VREPL-INIT  ( vfs replacement -- status )
```

Initialize a caller-owned descriptor for one VFS. A descriptor that is valid
already gives back the block its paths hold first, so a descriptor can be
pointed at another volume; memory that was never a descriptor must not happen
to hold a descriptor's magic and volume cells, which a cleared buffer never
does. A descriptor in the middle of an operation answers `VREPL-S-BUSY`.

### `VREPL-FINI`

```forth
VREPL-FINI  ( replacement -- status )
```

Give back the block that holds the descriptor's paths and clear the
descriptor, which `VREPL-INIT` then makes ready again. It answers
`VREPL-S-INVALID` for memory that holds no valid descriptor, which changes
nothing, and `VREPL-S-BUSY` during an operation.

### `VREPL-DERIVE-PATHS!`

```forth
VREPL-DERIVE-PATHS!  ( target-a target-u replacement -- status )
```

Validate and copy an absolute target path, then deterministically derive its
stage, backup, and marker in the same directory:

```text
.s-<20 lowercase base32 characters>
.b-<20 lowercase base32 characters>
.m-<20 lowercase base32 characters>
```

Each companion component is 23 bytes, a name every volume takes, and
encodes the first 100 SHA3-256 bits. Derivation fails if the parent plus 23
bytes would exceed `VFS-PATH-MAX`, or if the volume takes names shorter than
23 bytes. Re-instantiating a descriptor with the same target produces the
same paths, which allows activation-time recovery without persisting
descriptor memory.

The truncated digest provides a 100-bit chosen-target second-preimage space,
not absolute uniqueness. If a valid marker names a different target, recovery
fails closed as marker corruption; ambiguous artifacts and known backups are
retained. Owner-side canonical-target registration is still required to stop
aliases or duplicate live descriptors before mutation. The CRC-32 fields only
detect accidental data/record corruption and are not namespace identity.

### `VREPL-PATHS!`

```forth
VREPL-PATHS!
  ( target-a target-u stage-a stage-u backup-a backup-u
    marker-a marker-u replacement -- status )
```

Validate and copy the four reserved paths. Configuration is rejected while
an operation is active. This manual form remains available for bindings or
owners with their own artifact namespace; all four paths must still be
pairwise distinct and share one parent.

### Reading the paths

```forth
VREPL-TARGET$       ( replacement -- a u )
VREPL-STAGE$  VREPL-BACKUP$  VREPL-MARKER$   ( replacement -- a u )
VREPL-FOLDER$       ( replacement -- a u )
VREPL-TARGET-NAME$  VREPL-STAGE-NAME$        ( replacement -- a u )
```

The four paths, the folder they share (`/` for the root), and the final names
of the target and the stage. The strings lie in the descriptor's block and
last until its paths are set again or it is given back. The copy library names
its stage and its destination's folder through these words.

### `VREPL-PRECONDITION!`

```forth
VREPL-PRECONDITION!  ( xt data replacement -- status )
```

Set or clear the optional callback. `xt` has stack effect:

```forth
( target-inode|0 data -- status )
```

Zero accepts; nonzero or `THROW` becomes `VREPL-S-CONFLICT`. The callback is
borrowed, owner-side, and must not mutate the inode. Passing `xt = 0` disables
the check.

VFS does not expose a portable per-file revision. Resource owners that have
an authoritative revision compare it here. This hook is a precondition, not
a substitute for routing every semantic writer through the same owner.
`VFS-TRANSACTION` excludes unrelated callers of guarded public VFS words, but
an unguarded build or code bypassing the public API has no such boundary.

### `VREPL-READ-ONLY!`

```forth
VREPL-READ-ONLY!  ( flag replacement -- status )
```

Mark the descriptor read-only with a true flag, or writable with 0. Setting
the paths keeps the mark. "A replacement bound for reading" above gives what a
read-only descriptor answers.

### `VREPL-RECOVER`

```forth
VREPL-RECOVER  ( replacement -- status )
```

Resolve a prior transaction according to the table above. A successful
rollback returns `VREPL-S-ROLLED-BACK`; a clean or post-commit cleanup state
returns `VREPL-S-OK`.

### `VREPL-REPLACE`

```forth
VREPL-REPLACE  ( data length replacement -- status )
```

Replace the target with exactly `length` bytes. The source buffer must remain
valid until the call returns. Zero-length files are supported. The bounded
read-back verification buffer contains caller bytes while the operation is in
flight; public `VREPL-REPLACE` and `VREPL-RECOVER` wipe its full capacity on
ordinary, status-failure, and exception paths before returning or rethrowing.

A replacement whose writes the volume had no room for publishes nothing
and answers `VREPL-S-IO`. When the volume's no-space count moved during
it, `VREPL-REPLACE` asks the volume's reclaim hooks
([vfs-reclaim.md](vfs-reclaim.md)) to free space and runs again while
they free some.

## Status values

| Constant | Value | Meaning |
|---|---:|---|
| `VREPL-S-OK` | 0 | Clean success |
| `VREPL-S-ROLLED-BACK` | 1 | Recovery restored the pre-transaction state |
| `VREPL-S-COMMITTED-CLEANUP` | 2 | New target committed; backup cleanup remains |
| `VREPL-S-INVALID` | 3 | Invalid descriptor, paths, or arguments |
| `VREPL-S-IO` | 4 | I/O failed while the old state remained recoverable |
| `VREPL-S-CONFLICT` | 5 | Owner precondition rejected the target |
| `VREPL-S-BUSY` | 6 | Recursive use of the same descriptor |
| `VREPL-S-RECOVERY` | 7 | Ambiguous state retained for recovery/inspection |
| `VREPL-S-MARKER-CORRUPT` | 8 | Marker is short, corrupt, or belongs to another target |
| `VREPL-S-UNCERTAIN` | 9 | Sync failed after the commit point: removing the marker, or the barrier after the rename |
| `VREPL-S-READ-ONLY` | 10 | The replacement is read-only, and the operation needed a change |
| `VREPL-S-NOMEM` | 11 | No heap memory was left for the descriptor's paths |

`VREPL-S-COMMITTED-CLEANUP` is a committed save: the resource owner should
advance its revision and schedule `VREPL-RECOVER` to remove the backup.
`VREPL-S-UNCERTAIN` must not be silently treated as either old or new; reload
the filesystem and recover before accepting another write. Only publication
through the marker returns `VREPL-S-COMMITTED-CLEANUP`; both publications
can return `VREPL-S-UNCERTAIN`.

## Concurrency boundary

Public entry points share a cross-core recursive guard, so module scratch
buffers and descriptor configuration cannot race with another replacement
call. An operation also rejects recursive replacement, including a different
descriptor invoked by a precondition, because the implementation has one
bounded scratch/intent workspace.

The entire recovery or replacement sequence runs inside `VFS-TRANSACTION`,
and every step names the descriptor's own VFS. In a `GUARDED` build the
transaction excludes unrelated public VFS callers for the whole sequence.
Owner serialization remains
defense in depth and the semantic authority boundary: worker cores may prepare
immutable output buffers, but the owner core performs precondition, mutation,
sync, recovery, and revision publication. In an unguarded build,
`VFS-TRANSACTION` is only a plain execution wrapper and owner serialization is
mandatory for safety.
