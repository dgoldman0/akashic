<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# akashic-vfs-mp64fs — volume-bound MP64FS

This binding connects the VFS to the Megapad-64 native filesystem. It is a
validated VFS ABI 1 binding and requires one explicit KDOS volume. It never
falls back to the ambient disk and all media traffic goes through
`VOL-READ`, `VOL-WRITE`, and `VOL-FLUSH`.

```forth
REQUIRE utils/fs/drivers/vfs-mp64fs.f
```

`PROVIDED akashic-vfs-mp64fs` makes repeated inclusion safe.

## Mounting

```forth
CREATE bd  /BLOCK-DEVICE ALLOT
CREATE vol /VOLUME ALLOT

bd BD-OPEN THROW
bd vol VOL-RAW THROW

524288 A-XMEM ARENA-NEW THROW CONSTANT fs-arena
fs-arena vol VMP-NEW THROW CONSTANT fs
```

`VMP-NEW ( arena volume -- vfs ior )` constructs the VFS and invokes the
binding's mount callback. A separate `VMP-INIT` call is not required;
`VMP-INIT ( vfs -- ior )` remains an idempotent compatibility entrypoint.
The same API accepts a checked `VOL-SLICE`, so filesystem LBA zero is volume
LBA zero rather than parent-device LBA zero.

Marker 1 volumes may contain 15 through 65,536 512-byte sectors (through
32 MiB). The allocation bitmap is derived as
`ceil(total_sectors / 4096)`, from one through sixteen sectors. Each mount
reserves a fixed, caller-arena-bounded 23,632-byte binding context: one maximum
8 KiB live bitmap cache, one independent maximum 8 KiB deferred-free cache,
the fixed directory and superblock caches, one scratch sector, and parsed
state. Smaller volumes retain the same bounded context but read, scan, and
publish only their geometry-selected bitmap sectors.

Mount validates all of the following before exposing files:

- the volume descriptor, cookie, media generation, and 512-byte sector size;
- MP64FS magic, marker, and exact `super.total_sectors == VOL.SECTORS`;
- bitmap/directory geometry and metadata reservations;
- every occupied directory entry and both of its possible extents;
- primary/secondary non-overlap within a file and exclusive sector ownership
  between files.

The binding stores the attachment snapshot in `V.VOL-COOKIE` and
`V.MEDIA-GEN`. Core preflight catches attachment changes before dispatch.
If a volume operation reports stale media after that preflight, the driver
atomically changes the VFS lifecycle to `VFS-L-STALE` before returning the
error.

## Binding descriptor

`VMP-BINDING` is the public validated descriptor and `VMP-OPS` is its
27-slot operation table. The descriptor has `VFS-BF-NEEDS-VOLUME` and
advertises probe, mount, unmount, directory enumeration, open/release,
read/write, create/mkdir, unlink/rmdir, rename, truncate, getattr, syncfs,
fsync, and statfs.

`STATFS` reports 512-byte blocks, the volume's sectors as its blocks and the
bitmap's clear sectors as free, its 128 directory entries as files and the
empty ones as free, and a name limit of 23 bytes. Create and rename refuse a
longer name with `VFS-E-NAMETOOLONG`, and `VFS-NAME-LIMIT` gives the 23 to
code that names files on a volume it did not mount, such as the replacement
and copy libraries.

MP64FS directory slots are reusable and have no generation number. Therefore
the binding intentionally does **not** advertise `VFS-CAP-STABLE-HANDLES` or
`VFS-BF-STABLE-IDS`. Unlinking an open file returns `VFS-E-BUSY`; replacing
an open rename victim does the same before either cached directory entry is
changed. This prevents an old FD from aliasing a newly reused slot or extent.

MP64FS has no journal: it keeps its bitmap and directory in a cache and
writes them back as separate regions. The binding therefore leaves
`VFS-CAP-DURABLE-MUTATIONS` clear, and
[checked replacement](../vfs-replace.md) publishes a save here through its
marker, its backup and a sync after each step.

`PROBE` has the ABI shape `( volume -- score ior )`. It reads sector zero only
through that supplied volume, returns `VMP-PROBE-SCORE` (100) for `MP64`, zero
for a clean nonmatch, and a structured volume-domain ior for checked I/O
failure. It performs no mount allocation or mutation.

A constructor mount failure is terminal for that returned `VFS-L-NEW` object,
matching the core's lack of a remount transition. `VMP-INIT` returns the saved
`V.LAST-IOR` on a compatibility retry without allocating another context.
Root-population rollback clears the context's ready marker before the failure
is returned.

## I/O and errors

Read and write callbacks use the VFS ABI shape:

```forth
_VMP-READ   ( buf len offset dentry vfs -- actual ior )
_VMP-WRITE  ( buf len offset dentry vfs -- actual ior )
```

Partial head and tail sectors use the context scratch sector. Full sectors are
transferred directly, splitting at MP64FS's optional second extent. The driver
counts completed sectors before returning a failure, so `actual` remains
meaningful. An error after any progress has `VFS-IOR-F-PARTIAL`.

KDOS volume iors are translated at the binding boundary:

- VFS domain is `VFS-IOR-D-VOLUME` for transport, media, and attachment
  failures;
- the backend ior's meaningful low 32 bits are retained in
  `VFS-IOR-DETAIL`;
- retryable, partial, corrupt, stale, and read-only flags are mapped to their
  VFS equivalents;
- decoded on-disk validation failures use `VFS-IOR-D-FORMAT` and a corrupt
  or unsupported reason.

Callers can use `VFS-READ?` and `VFS-WRITE?` to receive progress and the
structured ior without throwing.

## Persistence and mutation

The binding caches the superblock, allocation bitmap, directory table, and one
scratch sector in its arena context. File growth prefers the primary extent
and uses the format's single secondary extent when necessary. If both extents
are present and blocked, growth relocates the file into a larger free run:
bytes are copied first, then relocation crosses three checked durability
boundaries. It claims the new run while retaining the old extents, switches
directory authority, and only then retires the old extents. A crash or checked
I/O failure at any prefix therefore leaves every extent referenced by the
possible on-disk directory allocated. If directory publication and its
best-effort compensating rollback both fail, the conservative bitmap may retain
the copied run as unreachable allocation rather than risk reusing live data.
Rename updates the existing reusable directory slot and parent byte in the
same cached metadata transaction.

Bitmap admission and mutation use the shared checked LSB0 bitset algebra with
`total_sectors` as the logical bit count. The on-disk bitmap remains rounded to
whole 512-byte sectors, but its final padding bits are neither allocatable nor
counted by logical queries, and shared mutations do not normalize them. The
driver retains contiguous first-fit search policy from the data start, exact
on-disk sector-count validation, dirty-state publication, and
full-physical-span persistence. Its search is one shared
`BITSET-FIND-CLEAR-RUN?` call, which checks the cached view once and passes
full bitmap bytes eight sectors at a time, so the allocated sectors ahead of
the first gap cost little.
Malformed internal run geometry is reported as corruption before an immediate
claim or retirement can publish dependent extent state.

Free sectors are zeroed through `VOL-WRITE` before the bitmap or extent fields
claim them. A seek gap and truncate growth are likewise zeroed before
`used_bytes` advances, including the invisible tail of a pre-existing partial
sector. If zeroing fails, the old logical size remains published; harmless
zeroed free space or extra zeroed allocation may remain cached, but stale bytes
cannot become readable.

Delete and shrink record removed sectors in a mount-local deferred-free bitmap
instead of immediately clearing their allocation bits. `VFS-SYNC` dispatches
`SYNCFS`, which publishes current and newly added allocation claims, then the
directory cache, then deferred allocation retirements, with a checked
`VOL-FLUSH` boundary after every dirty phase. Thus mixed create/delete batches
also pass through a conservative bitmap that claims every extent referenced by
either directory version. A failed phase retains the remaining dirty or
deferred state for retry. If the mount itself is lost after directory
publication but before retirement, those now-unreachable sectors remain
conservatively allocated rather than becoming unsafe reusable space. Unmount
reports sync failure rather than silently discarding it. Delete and multi-run
shrink validate every pending range before setting the first pending-free bit;
an empty optional extent remains a no-op. Applying pending frees stays a
driver-local operation over the rounded physical bitmap because it owns that
durability transition and padding cleanup rather than generic bit semantics.
It works a cell at a time: both maps start at cell offsets in the
cell-aligned context and span whole sectors.

## On-disk layout

| Region | Contents |
|---|---|
| volume sector 0 | `MP64` superblock and geometry |
| sector 1 onward | one through sixteen allocation-bitmap sectors |
| next 12 sectors | 128 directory entries × 48 bytes |
| remaining sectors | file extents |

A directory entry stores a 24-byte NUL-padded name, which holds a name of at
most 23 bytes (`_VMP-NAME-MAX`), primary sector/count,
used-byte count, type, parent slot, and optional secondary sector/count.
Directory parent `0xFF` denotes the VFS root. The u16 extent starts make sector
65,535 the final representable LBA, so 65,536 sectors is marker 1's natural
capacity ceiling rather than an arbitrary adapter limit.

## Public reference

```forth
VMP-BINDING          ( -- binding )
VMP-OPS              ( -- ops )
VMP-PROBE-SCORE      ( -- 100 )
VMP-NEW              ( arena volume -- vfs ior )
VMP-INIT             ( vfs -- ior )  \ compatibility; mount is automatic

_VMP-PROBE-VOLUME    ( volume -- score ior )
_VMP-READDIR         ( dentry vfs -- ior )
_VMP-READ            ( buf len off dentry vfs -- actual ior )
_VMP-WRITE           ( buf len off dentry vfs -- actual ior )
_VMP-CREATE          ( dentry vfs -- ior )
_VMP-DELETE          ( dentry vfs -- ior )
_VMP-RENAME          ( name-a name-u dentry parent victim flags vfs -- ior )
_VMP-TRUNCATE        ( dentry vfs -- ior )
_VMP-SYNCFS          ( vfs -- ior )
_VMP-FSYNC           ( dentry vfs -- ior )
_VMP-STATFS          ( statfs-buffer bytes vfs -- ior )
_VMP-UNMOUNT         ( flags vfs -- ior )
```
