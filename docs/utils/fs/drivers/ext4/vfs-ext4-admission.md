<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# ext4 admission foundation

`akashic/utils/fs/drivers/ext4/vfs-ext4-admission.f` is an internal dependency of
the public [`vfs-ext4.f`](../vfs-ext4.md) facade. It is not a second driver or a
separate binding. Load ext4 through the facade:

```forth
REQUIRE utils/fs/drivers/vfs-ext4.f
```

The admission unit owns the shared pinned on-disk constants and base binding-
context layout, structured ext4 errors, the checked CRC32C adapter, checked
volume reads and writes, probe helpers, checked unsigned arithmetic,
sparse-super geometry, and primary-super validation. Its base layout includes
opaque pointer/span ownership for the facade-defined XC operation record but
does not interpret that record's schema or policy. It depends directly on
`vfs.f` and `math/crc.f` and has no dependency or callback into the facade.
The internal
[`vfs-ext4-descriptor.f`](vfs-ext4-descriptor.md) unit consumes that foundation
to authenticate, verify, and checksum group descriptors. The independent
[`vfs-ext4-bitmap.f`](vfs-ext4-bitmap.md) unit combines admitted geometry,
descriptor evidence, checked reads and CRCs, and exact generic bitset queries
for allocation-bitmap admission. The independent
[`vfs-ext4-inode.f`](vfs-ext4-inode.md) unit consumes the admitted inode
layout, arithmetic, and CRC adapter for stack-only record decoding,
special-device representation, and encoding. The independent
[`vfs-ext4-xattr.f`](vfs-ext4-xattr.md) unit uses admitted checked reads,
context geometry, and the CRC adapter to authenticate and restamp external
xattr blocks without moving entry parsing, allocation, reference-count, or
transaction policy out of the facade. The independent
[`vfs-ext4-orphan.f`](vfs-ext4-orphan.md) unit owns the orphan-file block tail
magic and consumes admitted geometry, identity, workspace, and checked CRCs
for stack-only checksum verification and restamping. The independent
[`vfs-ext4-backups.f`](vfs-ext4-backups.md) unit uses the admitted superblock
and descriptor services to authenticate sparse-super copies. The independent
[`vfs-ext4-dirhash.f`](vfs-ext4-dirhash.md) unit consumes the admitted
superblock hash seed and flags for checked directory-name hashing. The
independent [`vfs-ext4-dirent.f`](vfs-ext4-dirent.md) unit consumes the checked
CRC adapter, context geometry, typed errors, and that name-byte predicate for
linear directory-block validation and checksum encoding. The independent
[`vfs-ext4-jbd2-codec.f`](vfs-ext4-jbd2-codec.md) unit consumes the checked CRC
adapter plus admitted context geometry and journal seed for raw JBD2 checksum
validation and encoding. The independent
[`vfs-ext4-jbd2-map.f`](vfs-ext4-jbd2-map.md) unit consumes admitted journal
geometry, checked block I/O, typed errors, and the VFS arena available through
the admission closure for logical mapping, mapped I/O, and ring stepping. The
independent [`vfs-ext4-jbd2-revoke.f`](vfs-ext4-jbd2-revoke.md) unit consumes
admitted filesystem bounds, journal workspace layout, typed errors, and that
arena for recovery revoke allocation and indexing. None of these units calls
back into later filesystem policy.

Checked block reads also serve proof scopes. A read-only proof can name one
metadata block many times: the filesystem-wide owner scan checks every block
another inode maps, and each check reloads that group's descriptor page and
bitmap. While `_EXT4-PROOF-SCOPE-OPEN ( ctx -- )` holds a scope open for one
context, `_EXT4-READ-BLOCK` serves a block the scope has already read from a
private copy and leaves the same checked-I/O evidence the original read left.
`_EXT4-PROOF-SCOPE-CLOSE`, a new open, and every write through
`_EXT4-WRITE-SECTORS` discard all copies and start a new generation, so a scope
reads each block from media at most once and no copy outlives the scope or a
write. The copy area is 16 KiB; its slot count follows the mounted block size,
and a full area evicts its least recently used copy. A miss reads from media,
so the area's size limits only how much repetition is removed, never what a
proof can read. The facade opens scopes around the owner scan and around each
mount authentication. Every write through `_EXT4-WRITE-SECTORS` also adds one
to `_EXT4-MAP-EPOCH`, which the facade's validated maps and standing reloads
compare, so a map validation or reload that passed before a write is repeated
after it. Before the write reaches the volume, `_EXT4-WRITE-SECTORS` passes
its first sector and sector count to the write watch whose execution token
the facade stores in `_EXT4-WRITE-WATCH-XT`, `( lba count -- )`. The
facade's watch counts the writes that meet the orphan file or a backup, so a
validation of either that no counted write has followed stands across
epochs (see
[the facade's reload text](../vfs-ext4.md#private-transaction-staging-and-durable-emission)).
`_EXT4-NOTE-SECTORS ( lba count -- )` shows sectors to all of these, the
epoch, the views, the watch and the proof scope, without a write; the
facade calls it when a committed image of a home enters or leaves its
overlay, which changes what a read of the home answers.
`_EXT4-BYTES=?` and `_EXT4-BYTES-ZERO?` answer through `COMPARE`, which the
BIOS runs as one machine-code loop: two spans are equal when `COMPARE` finds
them so, and a span is zero when every byte of it is
([`BYTES-FILLED?`](../../../byte-fill.md)). A length of zero or less answers
true. Their answers are those of a byte loop, whatever the spans' alignment.

Every block read for a VFS read callback also passes a read gate. While one of
the facade's read callbacks runs, `_EXT4-RG-ARMED` is set, and
`_EXT4-READ-BLOCK` runs the gate whose execution token the facade stores in
`_EXT4-RG-XT`, `( block ctx -- ior )`, after its bounds check and before it
consults a proof-scope copy or the medium. A nonzero ior is the read's answer.
The facade's gate refuses the metadata homes a torn checkpoint left
unfinished, and every block after a commit that failed the writer's own check
as it published (see
[the facade's fault text](../vfs-ext4.md#private-transaction-staging-and-durable-emission)).
Reads outside a read callback, the writer's and the mount's among them, never
run the gate. After the gate, `_EXT4-READ-BLOCK` asks the facade's committed
overlay, whose lookup the facade stores in `_EXT4-OV-XT`,
`( block ctx -- image|0 ior )`: a writer that keeps committed transactions in
the journal holds the newest committed image of each of their homes, and the
read serves that image before a view, a proof-scope copy or the medium (see
[the facade's text](../vfs-ext4.md#kept-transactions-and-the-committed-overlay)).
While `_EXT4-RB-MEDIA` is set, as it is through a checkpoint, reads pass the
overlay by and see the medium.

Most mutable scratch in this unit is private to admission. Ten cells remain
an intentional temporary cross-module surface: `_EXT4-IO-VFS` and
`_EXT4-IO-VOL` identify the callback-selected checked I/O session, while
`_EXT4-IO-EXPECTED` and `_EXT4-IO-COMPLETED` preserve write-attempt evidence
consumed by later durability code. The facade's read callbacks set
`_EXT4-RG-ARMED`, and the facade stores its gate in `_EXT4-RG-XT`, its
overlay lookup in `_EXT4-OV-XT`, and sets `_EXT4-RB-MEDIA` through a
checkpoint. The
descriptor unit reads `_EXT4-PS-GENERATION` so that a descriptor verified
inside a scope is forgotten when the scope's copies are. The facade's validated
maps, standing reloads, static-role table and primary-homes proof read
`_EXT4-MAP-EPOCH`, and the journal-map unit's writes and the emitter's ordered
data to fresh blocks keep it. They are implementation state, not public API,
and remain documented facade coupling rather than a backwards dependency into
admission. They are outside the bounded CREATE/HTree context pilot; a later
feature must justify any separate lifetime migration.

Physical extraction does not change the profile, error precedence, or
cold-source qualification model. Packaging and the real-image harness resolve
admission, descriptor loading, bitmap admission, inode-record formatting,
external-xattr block authentication, orphan-file block checksums, backup
authority, directory hashing, the linear directory-entry codec, the JBD2
checksum codec, the JBD2 map service, the JBD2 recovery revoke index, and the
facade in production order and continue to compile the aggregate closure in
source mode.
