<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# akashic-vfs — validated virtual-filesystem contract

`vfs.f` provides the VFS core for KDOS. It separates namespace entries
(dentries) from shared file identity and metadata (vnodes), dispatches
filesystem work through a validated binding descriptor, and carries an
explicit KDOS volume attachment when a binding needs block storage. An
instance keeps its fixed records in the arena its caller gives it, and its
cache of entries and names takes pages from the heap within a budget (see
[Sync and eviction](#sync-and-eviction)).

```forth
REQUIRE utils/fs/vfs.f
```

The module provides `akashic-vfs`. ABI 1 is the only binding ABI: the former
raw ten-XT table is not accepted.

Callers that need exact CWD/FD cleanup plus complete, prefix, ranged,
or callback-streamed reads should use the policy-neutral
[`vfs-access.f` layer](vfs-access.md). Replacement protocols, fixed record
envelopes, and domain stores remain separate higher-level concerns.

The writable ext4 deployment status is **controlled/trusted-local preview**.
The explicitly staged binding is not a general-purpose, multi-user, or drop-in
writable ext4 filesystem. Its per-operation `production-closed` descriptions
below name qualification of the real implementation inside exact envelopes,
not general production readiness. The ordinary ext4 binding remains the
read-only interoperability surface.

The ext4 implementation provides an ordinary checksummed read-only binding and
an explicit staged-write binding with production-closed durable paths for:
initialized overwrite, strict append inside an initialized partial EOF block,
allocation-backed fill of complete in-size holes, allocation-backed growth
from exact aligned EOF, bounded `CREATE` and `MKDIR`, retained-block and
one-block-release `TRUNCATE`, regular-file `UNLINK` across its nonfinal,
direct-final, and orphan-backed closed/open lifetimes, canonical empty-directory
`RMDIR`, and bounded hard `LINK`. The staged binding
advertises `VFS-CAP-LINK` and installs its callback in ABI slot 17; the ordinary
binding remains read-only and leaves that slot null. Both descriptors are
described by the [`akashic-vfs-ext4` contract](drivers/vfs-ext4.md) and remain
constrained by the
ratified [`akashic-ext4-rw-v1` profile](ext4-compatibility-profile.md). These are
real ABI-1 production capabilities inside their documented envelope, not toy or
provisional models; they do not claim that the complete writable profile is
implemented.

The current staged worktree additionally advertises `VFS-CAP-SETATTR` for its
focused-qualified linked-regular-file scalar slice; the ordinary ext4 binding
remains read-only with a null slot. This production-closed claim is confined to
that documented scalar envelope and does not imply broader metadata or xattr
coverage.

Allocation-backed hole fill and aligned-EOF growth currently require
authenticated 1 KiB filesystem geometry, 256-byte inodes, a linked regular file
with an unmapped target and either an authenticated inline depth-zero extent
root or a resident depth-one root whose authenticated indexes each name one
checksum-valid external leaf, and one nonempty target per block-bounded
callback. Aligned growth
additionally requires exact no-gap block-aligned EOF. A depth-zero spare-slot
insertion or exact initialized coalescing edit uses an exact `4/1/0`
transaction: it orders one fully initialized zero-backed data block before
journal authority and journals the allocation bitmap, primary GDT, primary
superblock, and inode after-images.

The depth-one form chooses the governing leaf from the root's logical
intervals, reauthenticates that leaf and the inode authority, and inserts into
the selected leaf with spare capacity or coalesces in place. That edit uses
exact `5/1/0`: the data
allocation bitmap, primary GDT, primary superblock, existing leaf, and inode
are the five metadata homes. The leaf is checksummed again, and an edit that
changes its first logical key repairs only the corresponding resident index key
in the inode. Unselected leaves remain byte-exact and their preexisting index
pairs remain value-exact. The edit allocates only the new data block, so on
1 KiB geometry `i_blocks` rises by two 512-byte sectors and free space falls by
one. A root at its four-index resident capacity remains writable while the
selected leaf can insert or coalesce.

When the selected leaf is saturated, the new mapping cannot coalesce, and the
resident root has an unused index slot, the operation allocates another leaf
and splits the sorted 85-entry result into checksummed 42- and 43-entry leaves.
The resident depth-one root inserts the new adjacent index without changing its
depth. Its exact deduplicated transaction is
`6/1/0` through `8/1/0`: the ordinary accounting and inode homes, the replaced
existing leaf, the new leaf, and any distinct bitmap/GDT homes needed by the
new leaf allocation. The data and new leaf consume two filesystem blocks, so
1 KiB `i_blocks` rises by four 512-byte sectors and free space falls by two.
A saturated unmergeable selected leaf under an already full resident root is a
typed unsupported depth-growth boundary, not physical `NOSPC`.

A saturated four-entry root whose new mapping cannot coalesce instead grows to
one checksummed external leaf. The operation allocates a second block for that
leaf, moves the four old extents plus the new extent into it, and rewrites the
inline root as one depth-one index. Its exact transaction is the deduplicated
`5/1/0`, `6/1/0`, or `7/1/0` topology formed by the data and leaf allocation
bitmaps/GDT blocks, the primary superblock, leaf, and inode homes. A containing
caller profile may be larger, but the callback begins only the measured exact
credit; a four-metadata profile refuses this five-or-more-home form with
`NOSPC` after one callback clock sample but before transaction activation or
media I/O. Root growth consumes two filesystem blocks, so 1 KiB `i_blocks`
rises by four 512-byte sectors and free space falls by two. Signed credit keeps
all allocation forms commit-granular.

Gaps and mixed overwrite/growth refuse before clock sampling or media I/O. Each
callback is block-bounded; a larger qualified request returns short progress,
and `VFS-WRITE-EXACT` chains independently durable callbacks. Mapped or
unwritten targets and trees deeper than one external-leaf level remain
structural refusals. Insufficient root-topology profile capacity is
measured after that allocation callback's clock sample but before activation
or media I/O; the
ordinary `4/1/0` floor for a partial-tail crossing request is preflighted before
its first callback. Linked hole fill and growth create no orphan state.
Broader write and recovery cases advance from reachable evidence while full
`akashic-ext4-rw-v1` production capability remains the release goal. The
existing multi-leaf depth-one ratchet is closed through target-leaf selection,
selected-key repair, in-place editing under a full root, and selected-leaf
splitting while the root retains index capacity. The staged binding also
publishes crash-closed regular-file `CREATE`. It allocates one inode from the
parent's group or the next with one free, making an `INODE_UNINIT` group ready
with its first inode, and inserts an empty root-owned mode-0666 file into
authenticated slack in either a one-block linear directory or an existing
depth-zero HTree leaf. If the hash-selected leaf is full, the same operation
may split it under the bound seeded half-MD4 policy while the depth-zero HTree
root retains an entry slot. It hashes and stably sorts the old live records
with the pending name, rewrites the old
leaf and one newly allocated checksummed leaf, inserts their separator into
the checksummed root, and grows the parent by exactly one filesystem block.
The admitted parent maps are either an inline depth-zero extent root or a
singleton resident depth-one root naming one checksummed external extent leaf;
the EOF extent must either coalesce with the new block or leave an extent slot
for it. Exact credit follows the deduplicated homes. The canonical depth-one
qualification uses ten metadata homes, while the same topology in a
nine-metadata profile refuses without activation or media writes. A full,
otherwise admitted one-block linear parent is converted atomically into a
canonical depth-zero HTree root and two packed leaves. Conversion allocates
exactly two blocks, builds a one-to-three-entry
inline parent extent root according to physical adjacency, and derives exact
`8/0/0` through `12/0/0` credit from the distinct inode, directory, bitmap,
descriptor, and primary-superblock homes. Directory xattrs/default ACLs and
non-root credential policy still refuse before
publication. The staged binding also publishes strict same-block shrink
`TRUNCATE` as exact `2/0/0`, one-block release to zero through the modern-
orphan cleanup path, all three regular-file `UNLINK` lifetimes, bounded one-
block `MKDIR`, and bounded `RMDIR` of the exact canonical empty child produced
by MKDIR. UNLINK admits an authenticated linear parent or a depth-zero or
singleton depth-one HTree parent. The indexed form substitutes its selected
leaf for the linear directory home while leaving the root, optional DX node,
extent map, other leaves, and parent geometry immutable. MKDIR may likewise
insert into a linear parent or authenticated existing slack in either admitted
HTree depth; its indexed form retains its exact nine roles, allocates only the
child inode/block, and leaves the HTree topology and parent map/size/sector
accounting immutable. RMDIR admits a linear, depth-zero HTree, or singleton
depth-one HTree parent while retaining the exact canonical empty one-block
child contract. The indexed form mutates only its selected leaf; root, optional
DX node, extent map, and siblings remain immutable. It releases the inode and
directory block, decrements parent links and `used_dirs`, and revokes the
unchanged freed child block under the unchanged nine semantic roles and exact
`6/0/1` through `8/0/1` transaction; the canonical topology is 7 META + 1
REVOKE. Depth-positive truncation and indexed LINK/MKDIR splitting or growth
remain outside those envelopes. Bounded `RENAME` now admits a
regular file in one parent, a regular file across parents, a regular file
over an existing regular file in either case, and the existing
canonical empty-directory cross-parent move when each participating parent is
independently linear, depth-zero HTree, or singleton depth-one HTree. An
indexed same-parent move may edit one selected leaf or move between two
selected leaves; a cross-parent move may mix the admitted parent shapes. A
same-leaf name that fits its authenticated record is rewritten in place;
otherwise the selected leaf or leaves are rebuilt from authenticated snapshots
under an aggregate compact-fit proof. They do not split or grow a leaf, edit
an HTree interval key, or change a root, DX node, extent map, sibling leaf, or
parent geometry. Same-parent regular moves bind three semantic roles when both names
use one leaf and four when they use two; cross-parent regular and directory
moves bind five and six respectively. Same-parent directory moves and
multi-node HTree parents remain gated for RENAME. Public regular CREATE carries the first HTree root-depth transition through the
operation-owned sealed plan, exact home certificate, emission, and checkpoint.
Ordinary staged CREATE can then mutate authenticated slack after a fresh mount
of the resulting singleton depth-one tree. A committed tear in the new DX-node
home replays all 11 homes before a write-free byte-stable remount.
Bounded hard `LINK` adds one typed dirent, increments target `nlink`
and ctime, and updates parent mtime/ctime in an exact deduplicated `2/0/0` or
`3/0/0` transaction. Five focused LINK qualifications cover same- and
cross-parent success, W7 precommit rollback, W17 committed replay, zero-write
refusals, external filesystem checks, and a write-free byte-stable remount. The
first indexed-LINK happy-path qualification reuses existing slack in admitted
depth-zero and singleton depth-one parents under the unchanged exact three-role
target-inode, parent-inode, selected-leaf plan. The root, optional DX node,
extent map, other leaves, parent size, and parent sector count remain immutable.
Indexed-MKDIR happy paths qualify the selected-leaf edit and unchanged eight-
home transaction at depth zero and through the singleton depth-one root-growth
DX node. One combined full-leaf test proves exact no-growth refusal, complete
public/cache rollback, and byte-identical zero-write media for both LINK and
MKDIR.
The public HTree root-growth plan now also refuses exact one-
short credit and an unrelated root owner without writes or flushes.
Representative committed replay and stable singleton depth-one CREATE are
qualified. Existing indexed CREATE/root-growth replay plus the linear LINK and
MKDIR crash matrices close the unchanged namespace-insertion recovery protocol
compositionally. Regular-file UNLINK now uses the same authenticated depth-zero
and singleton depth-one parent authority for all existing lifetimes. Its
selected-leaf substitution adds no home role or recovery branch, so prior
linear UNLINK lifetime/recovery evidence composes with the indexed authority;
only one representative singleton-depth-one direct-final success is newly
claimed. Indexed RMDIR first proves the canonical child block has zero hits in
the complete parent map, then proves the selected leaf has one hit before the
paired parent-leaf/child-block owner scan. One same-session singleton-depth-one
`MKDIR` followed by `RMDIR` passed in 625.48 host seconds; structural and
source-load/plan-core checks also pass. Existing linear RMDIR recovery and
indexed topology evidence compose, so no new indexed crash, refusal, external-
tool, or stable-remount clone is claimed. Indexed RENAME follows the same lean
qualification rule. One source-built session covers a singleton-depth-one
same-parent cross-leaf regular move with exact homes
`[283, 281, 1357, 1497]` under `4/0/0`, then a linear-to-indexed cross-parent
regular move with exact homes `[279, 278, 281, 1345, 1497]` under `5/0/0`.
Existing linear RENAME recovery and indexed-parent authority evidence compose;
no new crash, refusal, external-tool, or stable-remount matrix is claimed for
this extension. Together with indexed insertion, UNLINK, and RMDIR, this
draft-closes the namespace/deletion vertical. Indexed LINK/MKDIR splitting and
growth remain gated. One representative retained-block TRUNCATE now composes
beneath the singleton-depth-one root-growth parent. An exact `3/0/0` LINK stage
first publishes inode 14 as `linked.txt` in the indexed parent and unmounts. A
fresh mount of that image then uses TRUNCATE's unchanged exact `2/0/0` data-
block/inode-home transaction through the new name. The selected leaf retains
exactly the LINK after-image and every other parent HTree/map home remains
byte-exact, so TRUNCATE adds no directory-mutation authority or recovery
branch. The linked-regular-file scalar SETATTR slice is now focused-qualified;
xattr mutation remains next.
HTree depth grows independently when an operation or a pinned corpus requires
it. The
ordinary operation-specific cuts retain their earlier contract: W7 candidate
tears return zero, while committed W22 inode-home tears publish progress and
replay four metadata homes without rewriting ordered data. In the distinct
root-growth topology, a W23 tear of the newly allocated leaf home is recovered
by replaying all five metadata homes, again without rewriting ordered data. A
committed tear of the new leaf in the exact-six split topology replays the data
accounting, primary superblock, both leaves, and inode in their six-home order,
also without rewriting ordered data. The following ordinary remount is
write-free and byte-stable.

## Quick start

```forth
524288 A-XMEM ARENA-NEW IF -1 THROW THEN CONSTANT my-arena
my-arena VFS-RAM-BINDING 0 VFS-NEW ?DUP IF THROW THEN CONSTANT my-vfs

S" readme.txt" my-vfs VFS-MKFILE DROP

S" readme.txt" my-vfs VFS-OPEN CONSTANT fd
S" Hello" fd VFS-WRITE DROP
fd VFS-REWIND

CREATE buf 64 ALLOT
buf 64 fd VFS-READ .
fd VFS-CLOSE

0 my-vfs VFS-UNMOUNT ?DUP IF THROW THEN
my-vfs VFS-DESTROY
```

`VFS-RAM-BINDING` needs no volume. A disk binding sets
`VFS-BF-NEEDS-VOLUME` and receives a valid `vol` object:

```forth
arena binding vol VFS-NEW  ( -- vfs ior )
```

## Object model

A public value historically called an “inode” is now a dentry. A dentry owns
one name and one parent and points to a shared vnode. Multiple hard-link
dentries therefore share size, timestamps, binding identity, data, link count,
and open-reference state.

### Dentry (`VFS-INODE-SIZE` = 80)

`VFS-INODE-SIZE` remains as a source-compatibility name for the dentry size.

| Accessor | Offset | Meaning |
|---|---:|---|
| `D.CHILD` | 0 | First child or slab free-list link |
| `D.SIBLING` | 8 | Next sibling |
| `D.PARENT` | 16 | Parent dentry |
| `D.VNODE` | 24 | Shared vnode |
| `D.NAME` | 32 | Refcounted string handle |
| `D.FLAGS` | 40 | Dentry flags |
| `D.PREV` | 48 | Previous sibling, 0 for a first child |
| `D.OWNER` | 56 | Owning VFS instance (`D.ALIAS` is a retired spelling) |
| `D.HNEXT` | 64 | Next dentry in its name-index bucket |
| `D.HASH` | 72 | Hash the name index filed it under, 0 when unfiled |

`VFS-DF-UNLINKED` marks a dentry removed from the namespace but retained by
an open FD. It is reaped after the final close.

### Vnode (`VFS-VNODE-SIZE` = 192)

| Accessor | Meaning |
|---|---|
| `VN.NEXT` | Next free vnode, or next vnode in its identity-index bucket |
| `VN.TYPE` | `VFS-T-FILE`, `VFS-T-DIR`, `VFS-T-SYMLINK`, or `VFS-T-SPECIAL` |
| `VN.SIZE-LO`, `VN.SIZE-HI` | Logical size |
| `VN.MODE`, `VN.UID`, `VN.GID`, `VN.RDEV` | POSIX metadata |
| `VN.ATIME`, `VN.MTIME`, `VN.CTIME` | Timestamp seconds |
| `VN.ATIME-NS`, `VN.MTIME-NS`, `VN.CTIME-NS` | Timestamp nanoseconds |
| `VN.NLINK` | Namespace link count |
| `VN.BID` | Stable binding identity |
| `VN.BDATA` | Two binding-private cells |
| `VN.FLAGS` | Dirty/loaded/pinned state |
| `VN.BLOCKS` | Allocated-block count |
| `VN.OPEN-REFS`, `VN.DREFS` | Lifetime references |
| `VN.GEN` | Binding generation |
| `VN.HASH` | Hash the identity index filed it under, 0 when unfiled |

`VN.RDEV` uses a binding-neutral representation: the unsigned major number is
stored in bits 32–63 and the unsigned minor number in bits 0–31. Filesystem
drivers translate their native device encoding with `VFS-RDEV-MAKE`; consumers
can use `VFS-RDEV-MAJOR` and `VFS-RDEV-MINOR` without knowing that encoding.

Legacy `IN.*` accessors remain usable. Namespace accessors (`IN.CHILD`,
`IN.PARENT`, `IN.SIBLING`, `IN.NAME`) address the dentry; metadata accessors
such as `IN.SIZE-LO`, `IN.MODE`, `IN.BID`, `IN.BDATA`, and `IN.FLAGS`
dereference its vnode.

### File descriptor (`VFS-FD-SIZE` = 64)

| Accessor | Meaning |
|---|---|
| `FD.INODE` | Retained dentry |
| `FD.CUR-LO`, `FD.CUR-HI` | Cursor |
| `FD.FLAGS` | `VFS-FF-READ`, `VFS-FF-WRITE`, `VFS-FF-APPEND` |
| `FD.VFS` | Owning VFS |
| `FD.COOKIE` | Cookie returned by binding `OPEN` |
| `FD.GEN` | Attachment generation captured at open |
| `FD.FREE` | Pool free-list link |

The default pool contains 256 FDs.

## Lifecycle and volume attachment

```forth
VFS-PROBE     ( binding volume -- score ior )
VFS-NEW       ( arena binding volume -- vfs ior )
VFS-UNMOUNT   ( flags vfs -- ior )
VFS-DESTROY   ( vfs -- )
```

Every word takes the instance it works on, and there is no current
instance: the caller keeps the instance `VFS-NEW` answers and hands it to
the code that needs it. Code that works in an applet's files names a
[place](places.md) instead, and the place answers its instance.

`VFS-NEW` validates the descriptor before allocating. A binding must advertise
`MOUNT` and `UNMOUNT`. If it sets `VFS-BF-NEEDS-VOLUME`, `volume` must pass
`VOL-VALID?` and must not pass `VOL-STALE?`.

`VFS-PROBE` is the pre-mount format-selection call. It performs the same
descriptor and supplied-volume validation, refuses an unadvertised `PROBE`
without invoking its XT, and returns a score from 0 through
`VFS-PROBE-MAX` (100). A successful callback outside that range is treated as
corrupt. Probe must inspect only the supplied volume and must not mutate it.

Before mount, the core records:

- `V.VOLUME`: the exact volume object;
- `V.VOL-COOKIE`: `VOL.COOKIE` at attachment;
- `V.MEDIA-GEN`: `VOL.MEDIA-GEN` at attachment.

Every checked operation verifies the required volume, cookie, and media
generation. Drift changes the lifecycle to `VFS-L-STALE`; that state is
terminal and subsequent operations return `VFS-E-STALE`.

Read-only authority is cumulative. `VFS-BF-READ-ONLY` or
`VOL-F-READONLY` sets `VFS-F-RO` on the new VFS even when the other layer is
writable. No binding can use a writable descriptor to weaken a read-only
volume attachment.

`VFS-NEW` takes from the arena the descriptor (`VFS-DESC-SIZE`, 240 bytes),
the FD pool, the name pool's record and the two index records; a RAM
binding's file buffers come from the arena later. From the heap it takes the
first dentry page, each index's directory and first segment, the root's
vnode page and the first name chunk. Pre-mount capacity failures, of either,
return `0 VFS-E-NOMEM`, give the heap pages back and restore the arena bump
pointer to its entry value. A mount callback failure returns the complete,
inspectable VFS plus its ior, but does not publish it as mounted.

Ordinary unmount returns `VFS-E-BUSY` while FDs are open. Pass
`VFS-UNMOUNT-F-FORCE` only when abandoning those handles is intentional. A
successful unmount callback runs once. A callback error restores mounted state
except when stale was returned or latched, in which case stale remains
terminal. Unmount checks the attachment before callback dispatch; drift latches
stale without issuing I/O through a closed or rebound volume.

`VFS-DESTROY` force-unmounts, gives every page of the cache back to the heap
and destroys the arena. It cannot report the unmount result; callers needing a
reportable durability boundary must call `VFS-SYNC` and `VFS-UNMOUNT` first.
An instance dropped by `ARENA-DESTROY` alone keeps its cache pages from the
heap.

Lifecycle values are `VFS-L-NEW`, `VFS-L-MOUNTED`,
`VFS-L-UNMOUNTING`, `VFS-L-UNMOUNTED`, and `VFS-L-STALE`.

## Structured results

Canonical APIs return a packed VFS ior. Zero means success.

```text
63                       32 31       24 23       16 15          0
+--------------------------+-----------+-----------+-------------+
| backend detail (u32)     | flags u8  | domain u8 | reason u16  |
+--------------------------+-----------+-----------+-------------+
```

```forth
VFS-IOR-MAKE    ( detail flags domain reason -- ior )
VFS-IOR-DETAIL  ( ior -- u32 )
VFS-IOR-FLAGS   ( ior -- u8 )
VFS-IOR-DOMAIN  ( ior -- u8 )
VFS-IOR-REASON  ( ior -- u16 )
```

`VFS-IOR-MAKE` masks every input to its documented width. Disk bindings
translate KDOS block/volume results: the underlying low 32 bits belong in
detail, while domain, reason, and flags use the VFS encoding.

Domains are `VFS-IOR-D-CORE`, `VFS-IOR-D-VOLUME`,
`VFS-IOR-D-BINDING`, and `VFS-IOR-D-FORMAT`. Flags include
`VFS-IOR-F-RETRYABLE`, `VFS-IOR-F-PARTIAL`, `VFS-IOR-F-CORRUPT`,
`VFS-IOR-F-STALE`, and `VFS-IOR-F-READONLY`.

Stable reason constants are:

| Constant | Meaning |
|---|---|
| `VFS-R-INVALID` | Invalid argument or operation |
| `VFS-R-NOENT` | Entry absent |
| `VFS-R-EXISTS` | Entry already exists |
| `VFS-R-NOTDIR`, `VFS-R-ISDIR` | Type mismatch |
| `VFS-R-NOTEMPTY` | Directory not empty |
| `VFS-R-READONLY` | Mutation forbidden |
| `VFS-R-NOSPC`, `VFS-R-NOMEM` | Storage or memory exhaustion |
| `VFS-R-IO`, `VFS-R-CORRUPT` | I/O or integrity failure |
| `VFS-R-UNSUPPORTED` | Capability absent |
| `VFS-R-CONFLICT` | Incompatible replacement |
| `VFS-R-STALE` | Attachment no longer current |
| `VFS-R-BUSY` | Lifecycle/resource busy |
| `VFS-R-OVERFLOW` | Range or representability failure |
| `VFS-R-BADF` | Invalid FD/access mode |
| `VFS-R-NAMETOOLONG` | Name exceeds contract |
| `VFS-R-LOOP` | Link/path loop |
| `VFS-R-XDEV` | Cross-filesystem operation |
| `VFS-R-NOVOLUME` | Required volume absent |

Prebuilt core iors use the `VFS-E-*` spelling, for example
`VFS-E-NOENT`, `VFS-E-UNSUPPORTED`, and `VFS-E-STALE`.

The VFS counts the results that refused a write for want of room,
`VFS-NOSPC-COUNT@ ( vfs -- u )`. A caller whose own status does not say
why it failed, such as a checked replacement that answers IO, compares the
count before and after; [vfs-reclaim.md](vfs-reclaim.md) describes how
such a save asks the volume's owners to free space and runs again.

## Paths and file I/O

### Canonical checked API

```forth
VFS-RESOLVE?          ( path-a path-u vfs -- inode ior )
VFS-RESOLVE-POLICY?   ( path-a path-u policy vfs -- inode ior )
VFS-LOOKUP            ( name-a name-u parent vfs -- inode ior )
VFS-OPEN?             ( path-a path-u flags vfs -- fd ior )
VFS-CLOSE?            ( fd -- ior )
VFS-READ?             ( buf len fd -- actual ior )
VFS-WRITE?            ( buf len fd -- actual ior )
VFS-SEEK?             ( position fd -- ior )
VFS-CD?               ( path-a path-u vfs -- ior )
VFS-TRUNCATE          ( size fd -- ior )
VFS-FSYNC             ( fd -- ior )
```

`VFS-RESOLVE?` checks lifecycle and attachment before returning even a cached
entry or root. It preserves errors from lazy `READDIR`, returns
`VFS-E-NOTDIR` when an intermediate component is not a directory, and returns
`VFS-E-NOENT` only when traversal completed without finding the entry.
Absolute paths start at root, relative paths at cwd, and `.`/`..` have their
usual meaning. A nonempty path requires a non-null, non-wrapping memory span;
an empty path intentionally resolves to cwd. Paths and expanded link targets
are bounded by `VFS-PATH-MAX` (4096 bytes).

`VFS-RESOLVE?` follows both intermediate and terminal symbolic links. Relative
targets start at the directory containing the link, absolute targets restart
at root, and the unconsumed path suffix is then resolved against that target.
Traversal follows at most `VFS-SYMLINK-MAX` (40) links and returns
`VFS-E-LOOP` at the bound. `READLINK` failures are preserved; an empty target
resolves as `VFS-E-NOENT`, and an expansion beyond `VFS-PATH-MAX` returns
`VFS-E-NAMETOOLONG`.

`VFS-RESOLVE-POLICY?` makes terminal-link treatment explicit. Pass
`VFS-RP-FOLLOW-FINAL` for the default behavior or
`VFS-RP-NOFOLLOW-FINAL` to return the terminal symlink dentry itself.
Intermediate links are followed under both policies. `OPEN` and `CD` follow
their terminal link; unlink, create-existence checks, and `VFS-STAT` select
no-follow so they continue to address the named namespace object.

Name lookup and resolution check the dentry cache first. On a cached-name
miss, they use targeted binding `LOOKUP` when advertised; otherwise they load
the complete directory through `READDIR` and treat a remaining miss as
authoritative `VFS-E-NOENT`. Other binding errors are preserved. A cached hit
never invokes either binding callback. Resolution's own lookups leave
`V.LAST-IOR` unchanged; a public `VFS-LOOKUP` that reaches a binding's
`LOOKUP` records its result there.

`VFS-READ?` and `VFS-WRITE?` return progress and error together. Legal partial
progress advances the cursor even when the same call returns a nonzero ior.
Bindings must set `VFS-IOR-F-PARTIAL` when applicable. The core rejects a
negative or overlong `actual` as corruption.

`VFS-OPEN?` catches a binding `OPEN` exception and returns its exact nonzero
code only after returning the provisional FD to the pool; no descriptor or
open reference is published. `VFS-CLOSE?` likewise catches a binding
`RELEASE` exception, retires the open reference, returns the FD to the pool,
and then reports the exact code. A release exception may have happened after
the backend took effect, so callers must not retry the same FD. The scoped
access layer applies that exact-once rule across CWD restoration.

Positions and logical sizes are currently restricted to nonnegative one-cell
values (`0 .. 2^63-1`). `VFS-SEEK?`, truncate, checked I/O, and append reject a
high-bit value or nonzero high cursor/size cell before dispatch. Append selects
the vnode's current EOF under the VFS guard.

`VFS-READ-EXACT` and `VFS-WRITE-EXACT` repeat checked calls until the requested
length completes. Zero progress before completion returns `VFS-E-IO`; a
binding error is returned unchanged after any legal progress.

### Source-compatible conveniences

```forth
VFS-RESOLVE      ( path-a path-u vfs -- inode|0 )
VFS-OPEN         ( path-a path-u vfs -- fd|0 )
VFS-CLOSE        ( fd -- )
VFS-READ         ( buf len fd -- actual )
VFS-WRITE        ( buf len fd -- actual )
VFS-SEEK         ( position fd -- )
VFS-CD           ( path-a path-u vfs -- 0|-1 )
```

These retain older stack shapes. `VFS-RESOLVE` uses the same terminal-follow
policy as `VFS-RESOLVE?`. The I/O/seek/close forms throw a structured ior.
`VFS-OPEN` requests read access only when its VFS is read-only, and
read/write access otherwise. New code should use the checked forms when it
must inspect the error class.

Cursor helpers are `VFS-REWIND`, `VFS-TELL`, and `VFS-SIZE`.

`VFS-INODE-PATH ( inode buf cap -- len )` writes a dentry's absolute path,
`/a/b/c`, walking its whole parent chain, and answers the path's length.
When the path is longer than CAP it writes nothing and LEN is the room a
buffer needs, so a caller compares LEN with CAP; a path never comes back
cut.

## Namespace operations

```forth
VFS-MKFILE?    ( name-a name-u vfs -- inode ior )
VFS-MKDIR      ( name-a name-u vfs -- ior )
VFS-CREATE     ( path-a path-u vfs -- inode|0 )
VFS-LINK       ( name-a name-u target parent vfs -- dentry ior )
VFS-SYMLINK    ( target-a target-u name-a name-u parent vfs -- inode ior )
VFS-RENAME-AT  ( new-a new-u inode new-parent flags vfs -- ior )
VFS-RENAME     ( new-a new-u inode vfs -- ior )
VFS-RM         ( path-a path-u vfs -- ior )
```

Names are nonempty, at most `VFS-NAME-MAX` (255) bytes, contain neither `/`
nor NUL, and cannot be exactly `.` or `..`. Their memory span must be non-null
and non-wrapping. Leading or trailing dots in other names are legal. A volume
may take shorter names than the VFS does: its binding then refuses a longer one
with `VFS-E-NAMETOOLONG` and reports its limit through `STATFS`.

```forth
VFS-NAME-LIMIT ( vfs -- n )
```

`VFS-NAME-LIMIT` answers the `VSF.NAMEMAX` the volume's `STATFS` reports, or
`VFS-NAME-MAX` when the binding has no `STATFS`, its call fails, or the field
lies outside 1 to 255. MP64FS reports 23 bytes, the name its directory entry
holds; ext4 reports 255. Code that names files for a volume it did not mount,
as the replacement and copy libraries do, asks this word.

Before a namespace mutation, the VFS finds the dentry that holds the new name
in its parent the way resolution finds a child. `VFS-MKFILE?`, `VFS-MKDIR`,
`VFS-LINK`, and `VFS-SYMLINK` refuse a held name with `VFS-E-EXISTS`, and
`VFS-RENAME-AT` takes the holder as its victim. On a binding with targeted
`LOOKUP` the check asks the cache and then `LOOKUP` for that one name, and
`VFS-E-NOENT` from `LOOKUP` means the name is absent; the parent's other names
stay uncached, so work and cache memory follow the names an operation touches
rather than the size of its parent. A `READDIR`-only binding loads the
parent's complete listing first and answers from the cache. These checks leave
`V.LAST-IOR` unchanged.

`VFS-RM` of a directory and a directory victim of `VFS-RENAME-AT` refuse with
`VFS-E-NOTEMPTY` when the directory has a cached child. A `READDIR`-only
binding's directory is loaded first, so its cache shows every child. A
`LOOKUP` binding's cache may hold only some of them, so the VFS leaves the
proof of emptiness to the binding's `RMDIR` or `RENAME` callback, which must
refuse a directory that still holds a name.

`VFS-LINK` creates a second dentry for the target vnode. Directories cannot be
hard-linked, and a namespace-detached target or parent returns `VFS-E-NOENT`
without binding dispatch. Before the binding callback, the provisional dentry
shares the target vnode and the core has provisionally incremented `VN.NLINK`
and `VN.DREFS`; callback refusal releases the dentry, restores both counts, and
returns its name entry to the reusable string pool. The dentry is attached
and `V.ICOUNT` increments only after callback success. Removing one name
decrements `VN.NLINK` without invalidating other names or open FDs. Every
dentry carries an owner tag; link, rename, metadata, and cache helpers reject a
dentry from another VFS with `VFS-E-XDEV` before binding dispatch.

`VFS-RENAME-AT` supports cross-directory moves, replacement, and
`VFS-RN-NOREPLACE`. Cross-directory requests require
`VFS-CAP-CROSSDIR-RENAME`, and replacement requires
`VFS-CAP-RENAME-REPLACE`; unknown flag bits are rejected before binding
dispatch. Namespace-detached source, old-parent, and new-parent dentries are
also rejected. The binding operation completes before the cached tree is
published, and callback failure restores the exact old tree while returning
the reserved new-name entry to the reusable pool. Before dispatch the core
clears `V.LAST-IOR`; callback failure records its ior there, while callback
success preserves any postcommit diagnostic retained by the binding.
Replacing an open destination unlinks its dentry but retains the old vnode
until close. Replacing `V.CWD` is rejected with `VFS-E-BUSY`. Renaming onto a
distinct hard-link dentry for the same vnode is a no-op, including under
`VFS-RN-NOREPLACE`, that retains both names and the link count. Directory
cycles, replacement of a nonempty directory, which the emptiness rule above
decides, and file/directory type conflicts are rejected. Repeated successful
renames reuse released name entries of the same capacity, so rename churn does
not grow the name pool.

`VFS-RM` rejects the root with `VFS-E-INVALID` and the dentry currently held
in `V.CWD` with `VFS-E-BUSY` before binding dispatch. This prevents a
successful `RMDIR` callback from leaving the VFS current-directory pointer
attached to a released cache object. Under the emptiness rule above, a
directory with a cached child is rejected before its `RMDIR` callback as well.

`VFS-SYMLINK` is capability-gated. ABI 1 exposes the operation for ext4-class
bindings, but the RAM binding intentionally does not advertise it. Bindings
that publish symlink dentries must advertise `VFS-CAP-READLINK` for traversal;
otherwise resolving through one returns `VFS-E-UNSUPPORTED`. To inspect a
link without following it, resolve with `VFS-RP-NOFOLLOW-FINAL` and pass the
returned dentry to `VFS-READLINK`.

`VFS-DIR` lists cwd and `VFS-STAT` prints cached metadata.

## Metadata, symlinks, xattrs, and statfs

```forth
VFS-GETATTR      ( inode vfs -- ior )
VFS-SETATTR      ( attr-request inode vfs -- ior )
VFS-READLINK     ( buf capacity inode vfs -- actual ior )
VFS-LISTXATTR    ( buf capacity inode vfs -- actual ior )
VFS-GETXATTR     ( name-a name-u buf capacity inode vfs -- actual ior )
VFS-SETXATTR     ( name-a name-u value-a value-u flags inode vfs -- ior )
VFS-REMOVEXATTR  ( name-a name-u inode vfs -- ior )
VFS-STATFS       ( statfs-buffer bytes vfs -- ior )
```

Every word checks readiness and its capability before invoking an XT.
Mutating forms also enforce read-only policy. An absent capability returns
`VFS-E-UNSUPPORTED` without invoking a populated-but-unadvertised slot.

### SETATTR request (`VFS-SETATTR-REQ-SIZE` = 88)

| Accessor | Meaning |
|---|---|
| `VA.MASK` | Selected fields |
| `VA.MODE`, `VA.UID`, `VA.GID` | Mode and ownership |
| `VA.ATIME`, `VA.ATIME-NS` | Access time |
| `VA.MTIME`, `VA.MTIME-NS` | Modification time |
| `VA.CTIME`, `VA.CTIME-NS` | Change time |
| `VA.RDEV` | Special-device identity |

Mask bits are `VFS-SA-MODE`, `VFS-SA-UID`, `VFS-SA-GID`,
`VFS-SA-ATIME`, `VFS-SA-MTIME`, `VFS-SA-CTIME`, and `VFS-SA-RDEV`.
The core clears `V.LAST-IOR` immediately before callback dispatch. A callback
error leaves the shared-vnode projection unchanged and records that error in
`V.LAST-IOR`. Only callback success publishes selected values and marks the
shared vnode and mount dirty. A selected zero is an update, while unselected
fields remain unchanged. A binding whose transaction is already committed may
return callback success while retaining a later checkpoint error in
`V.LAST-IOR`; the core publishes the committed values and does not erase that
diagnostic. Size changes use `VFS-TRUNCATE` rather than SETATTR.

Xattr names are 1–255 bytes. SET flags are zero, `VFS-XATTR-CREATE`, or
`VFS-XATTR-REPLACE`; CREATE and REPLACE cannot be combined. A null buffer with
zero capacity is a size query for READLINK/LISTXATTR/GETXATTR, so `actual` may
exceed zero in that case. With a nonzero capacity, `actual` cannot exceed it.

### STATFS result (`VFS-STATFS-SIZE` = 96)

The stable fields are `VSF.BSIZE`, `VSF.FRSIZE`, `VSF.BLOCKS`, `VSF.BFREE`,
`VSF.BAVAIL`, `VSF.FILES`, `VSF.FFREE`, `VSF.NAMEMAX`, `VSF.FLAGS`,
`VSF.FSID-LO`, and `VSF.FSID-HI`. `VSF.RESERVED` is zero for ABI 1.
`VSF.NAMEMAX` is the longest entry name the volume takes, which
`VFS-NAME-LIMIT` reads.

## Sync and eviction

```forth
VFS-SYNC       ( vfs -- ior )
VFS-BARRIER    ( vfs -- ior )
VFS-FSYNC      ( fd -- ior )
VFS-SET-CACHE-BUDGET  ( bytes vfs -- )
VFS-CACHE-BUDGET      ( vfs -- bytes )
VFS-CACHE-BYTES       ( vfs -- bytes )
```

`VFS-SYNC` invokes the binding's `SYNCFS` exactly once. The binding owns data,
metadata, journal, and flush ordering. Only after success does the generic
cache clear dirty observations. `VFS-FSYNC` delegates one vnode durability
operation and clears that vnode's dirty flag only on success. Read-only policy
does not forbid sync of state dirtied before the policy change.

`VFS-BARRIER` is the step a multi-step save or copy takes between two changes
whose order must survive a power cut. It answers 0 at once on an instance
whose `VFS-CAPS@` holds `VFS-CAP-DURABLE-MUTATIONS`, whose every completed
change is already on the medium, and is `VFS-SYNC` on any other. The checked replacement and the copy
library both take their barriers through it.

The cache takes its memory from the heap, `ALLOCATE`, a page at a time, and
every page is 4,096 bytes whatever it holds: a dentry page holds 51 dentries,
a vnode page 21 vnodes, a name chunk names, an index segment 512 buckets and
an index directory 512 segments. `VFS-CACHE-BYTES` counts what it holds.
KDOS's heap takes the first free block that fits a request, splits off the
rest, and never joins free blocks again. Pages of several sizes therefore
leave it pieces that serve no later request: a dentry page that took the hole
a vnode page left sent the next vnode page to fresh memory on every mount, so
a volume mounted and unmounted again and again grew the heap by a page each
time. With one size, a page given back serves the next page of any kind
whole, and a caller's smaller block, such as a read buffer, finds its own
hole. An instance's indexes hold at least a page of buckets and a page of
directory each, 16 KiB in all; a directory doubles only past 512 segments,
about a quarter of a million buckets. A page the heap refuses returns
`VFS-E-NOMEM` without publishing a partial namespace mutation. `ALLOCATE`
serves core 0 only, so a lookup on another core that needs a page fails the
same way.

Each instance has a cache budget, the heap bytes its cache may take before
eviction. It starts at a thirty-second of the heap free when `VFS-NEW` runs,
and at least 256 entries' worth; `VFS-SET-CACHE-BUDGET` sets another. An
entry takes about 320 bytes (`_VFS-ENTRY-BYTES`): its dentry, its vnode, a
short name and its share of the index buckets. The eviction mark is the
budget in such entries, so entries with long names take more than the budget
counts.

Each new page retains the older-page link so sync and eviction walk the
complete cache. A new page's slots start zeroed, and a released dentry is
zeroed but for its free-list link, so the walks tell a free slot by its zero
`D.OWNER` without searching the free list. Once the cache holds more dentries
than the mark, each path resolution starts an eviction pass, which walks the
slab and evicts eligible dentries until the count falls to half the mark, and
then gives back to the heap each dentry page that holds no dentry, each vnode
page that holds no vnode, and each name chunk but the newest that holds no
name, linking what is free in the pages left into the free lists again. An
operation that takes a new entry and then refuses, as a create does when its
binding refuses it or its name finds no room, gives back with the entry each
dentry or vnode page its allocation added, so a create refused at a full slab
leaves the pages and their free lists as it found them. A name chunk or index
segment it added stays, as after any removal. A
listing loads a whole folder, so a folder larger than the mark is cached
whole and evicted at the next lookup after it. Eviction removes cached
dentries without changing backend link counts. It runs only for bindings with
targeted `LOOKUP`, which can bring an evicted name back on its own. On a
`READDIR`-only binding the pass returns before it walks the slab, so the
binding keeps its complete enumeration and its resolutions skip the walk.
RAM-created vnodes are pinned because RAM `READDIR` cannot reconstruct them.
Eviction never takes the current directory, a pinned or dirty vnode's dentry,
a directory that still has cached children, or a dentry an open descriptor
holds, whether it names a file or a directory. A child it removes leaves its
parent's cached children incomplete, so the parent loses `VFS-IF-CHILDREN`:
the parent's next listing runs `READDIR` again, and the evicted name returns
through `LOOKUP` with its binding identity.

The name pool grows the same way, a chunk of at least 4 KiB at a time as
names arrive, and a folder lists in full however many names it holds. A
released name goes onto the free list of its capacity, in 8-byte classes up
to 256 bytes and one list for longer names, and the next name of that
capacity takes it first, so cache churn and repeated renames reuse entries
without growing the pool. With the heap full, a free entry of a larger
capacity serves; without one the allocation returns `VFS-E-NOMEM`. A binding
whose load fails rolls back by releasing the dentries it cached, which
releases their names; no binding touches the pool's fields.

Two hash indexes keep the cache's searches independent of its size. The name
index files every listed child under its parent and name, and finds a cached
child for path resolution, `VFS-LOOKUP`, the namespace checks and
`VFS-CACHE-DENTRY`. The identity index files a vnode under its `BID` and
generation once the VFS publishes that identity: the root's after mount, a
new vnode's in `VFS-CACHE-DENTRY`, and a created file's, directory's or
symlink's after the binding's callback succeeds. A vnode leaves the index when
it is freed. MP64FS and FAT build their listings themselves and never search
the identity index. A directory's children are linked both ways, so a child
leaves the list in constant time, and a rename keeps the child's place unless
it moves to another directory. Finding a child, finding a vnode and removing
a child therefore cost the same however many names are cached, and caching a
folder of N names costs time in proportion to N. Each index grows by linear
hashing: once its entries outnumber its buckets, each new entry splits one
bucket, so the table never rehashes whole. Buckets come from the heap in
segments of 64, recorded in a directory that doubles when it fills and gives
the old one back. A split that finds the heap full is skipped; searches stay
exact while chains lengthen, so the index never makes an operation fail. The
buckets stay at the table's largest size until `VFS-DESTROY`, about 16 bytes
for each entry the cache held at once.

Bindings populate lookup/readdir results through:

```forth
VFS-CACHE-DENTRY
  ( name-a name-u type bid generation parent vfs -- dentry ior )
VFS-CACHE-DROP
  ( dentry vfs -- ior )
```

`VFS-CACHE-DENTRY` keys vnode identity by the nonzero `BID` plus generation,
which it looks up in the identity index. Loading a second on-disk hard-link
name therefore attaches another dentry to the existing vnode rather than
duplicating metadata. The helper does not
change persistent `VN.NLINK`; the binding publishes the authoritative link
count from disk. `VFS-CACHE-DROP` removes only the cache reference and returns
busy for an open dentry. On a binding with targeted `LOOKUP`, the dropped
child's parent loses `VFS-IF-CHILDREN`, as it does when eviction removes a
child. Once the last dentry and open reference disappears, the vnode is
reclaimable even while its on-disk link count is nonzero.

Known deferred invariant: dropping a child manually from a `READDIR`-only
parent leaves that parent's `VFS-IF-CHILDREN` completeness flag set. The
MP64FS and FAT `READDIR` build a listing without consulting the names already
cached, so running one again over a partial cache would duplicate them. A
later lookup can therefore treat the reduced cache as a still-complete
enumeration and return stale `VFS-E-NOENT` without invoking `READDIR` again.
Automatic eviction stays disabled for these bindings; callers must not use
manual cache drop on them as a namespace-refresh mechanism until their
`READDIR` reconciles with cached names.

## Binding ABI 1

### Descriptor (`VFS-BINDING-DESC-SIZE` = 80)

| Accessor | Meaning |
|---|---|
| `VB.MAGIC` | `VFS-BINDING-MAGIC` (`VFSBND01`) |
| `VB.MAJOR`, `VB.MINOR` | ABI version 1.0 |
| `VB.DESC-SIZE` | Descriptor bytes, at least 80 |
| `VB.OPS-SIZE` | Operation prefix bytes, at least `VFS-OPS-SIZE` |
| `VB.CAPS` | Operation and semantic capabilities |
| `VB.FLAGS` | Binding policy flags |
| `VB.OPS` | 27-cell operation table |
| `VB.NAME`, `VB.NAME-LEN` | Optional diagnostic name |

Treat shared descriptors and operation tables as immutable. Tests or fault
injectors must copy both and repoint `VB.OPS` before modification.

`VFS-BINDING-VALID?` checks magic, major, minimum sizes, nonzero ops pointer,
and every advertised operation bit. If an operation is advertised, its XT
must be nonzero. A nonzero XT without its cap remains unreachable and returns
unsupported through public dispatch. It also rejects contradictory semantic
claims: rename semantics require `RENAME`, data-only fsync requires `FSYNC`,
stable IDs require `GETATTR`, and stable handles require both stable IDs and
`GETATTR`.

The ABI major is an exact compatibility boundary. A different major is
rejected. Minor revisions within major 1 may add descriptor or operation-table
suffixes while preserving the ABI-1 prefix; older cores accept that prefix by
using the minimum sizes and capability bits and ignore additions they do not
understand. This is forward negotiation, not a second legacy runtime ABI.

Binding flags are `VFS-BF-NEEDS-VOLUME`, `VFS-BF-CASE-INSENSITIVE`,
`VFS-BF-READ-ONLY`, and `VFS-BF-STABLE-IDS`.

ABI 1 cache matching is byte-sensitive. `VFS-BF-CASE-INSENSITIVE` is defined
for a future pinned folding contract but is rejected by descriptor validation
today; a binding must not advertise it.

### Operation table

The operation cap is `1 << slot` and uses the corresponding `VFS-CAP-*` name.

| Slot | Operation | Callback stack effect |
|---:|---|---|
| 0 | `PROBE` | `( volume -- score ior )` |
| 1 | `MOUNT` | `( vfs -- ior )` |
| 2 | `UNMOUNT` | `( flags vfs -- ior )` |
| 3 | `LOOKUP` | `( name-a name-u parent vfs -- dentry ior )` |
| 4 | `READDIR` | `( directory vfs -- ior )` |
| 5 | `OPEN` | `( inode vfs -- cookie ior )` |
| 6 | `RELEASE` | `( cookie inode vfs -- ior )` |
| 7 | `READ` | `( buf len offset inode vfs -- actual ior )` |
| 8 | `WRITE` | `( buf len offset inode vfs -- actual ior )` |
| 9 | `CREATE` | `( dentry vfs -- ior )` |
| 10 | `MKDIR` | `( dentry vfs -- ior )` |
| 11 | `UNLINK` | `( dentry vfs -- ior )` |
| 12 | `RMDIR` | `( dentry vfs -- ior )` |
| 13 | `RENAME` | `( new-a new-u inode new-parent victim flags vfs -- ior )` |
| 14 | `TRUNCATE` | `( inode vfs -- ior )` |
| 15 | `GETATTR` | `( inode vfs -- ior )` |
| 16 | `SETATTR` | `( attr-request inode vfs -- ior )` |
| 17 | `LINK` | `( new-dentry target vfs -- ior )` |
| 18 | `SYMLINK` | `( target-a target-u new-dentry vfs -- ior )` |
| 19 | `READLINK` | `( buf capacity inode vfs -- actual ior )` |
| 20 | `SYNCFS` | `( vfs -- ior )` |
| 21 | `FSYNC` | `( inode vfs -- ior )` |
| 22 | `LISTXATTR` | `( buf capacity inode vfs -- actual ior )` |
| 23 | `GETXATTR` | `( name-a name-u buf capacity inode vfs -- actual ior )` |
| 24 | `SETXATTR` | `( name-a name-u value-a value-u flags inode vfs -- ior )` |
| 25 | `REMOVEXATTR` | `( name-a name-u inode vfs -- ior )` |
| 26 | `STATFS` | `( statfs-buffer bytes vfs -- ior )` |

`PROBE` returns a score from 0 through 100 and performs no mutation. `LOOKUP`
publishes a successful result with `VFS-CACHE-DENTRY`; the public dispatcher
verifies that its vnode, parent, and exact byte name match the request, and
resolution and the namespace checks apply the same verification. A binding
that advertises `LOOKUP` receives `READDIR` for directories some of whose
names are already cached, after a lookup, an eviction, or a drop. It publishes
every name through `VFS-CACHE-DENTRY`, which returns the cached dentry for a
name already present.

`READDIR` must not publish partial cache state as complete. The core sets
`VFS-IF-CHILDREN` only when the callback returns zero; an error remains
retryable. Mutation callbacks must either complete their backend transaction
or return an error before the core publishes the cache change.

`TRUNCATE` sees the requested logical size already staged in the vnode; the
core restores the prior size if the callback fails. Before dispatch the core
clears `V.LAST-IOR`. A binding that has durably committed the new size may
return callback success while storing a later checkpoint failure there; the
success path preserves that diagnostic instead of overwriting it. SETATTR
instead receives a separate request. It follows the same diagnostic rule:
clear immediately before dispatch, publish selected vnode fields only after
callback success, and preserve any binding-retained postcommit failure.

Semantic caps are `VFS-CAP-ATOMIC-RENAME`,
`VFS-CAP-CROSSDIR-RENAME`, `VFS-CAP-RENAME-REPLACE`,
`VFS-CAP-SPARSE`, `VFS-CAP-DATA-ONLY-FSYNC`,
`VFS-CAP-STABLE-HANDLES`, `VFS-CAP-DURABLE-MUTATIONS`, and
`VFS-CAP-ATOMIC-MUTATIONS`. For an ext4
binding, `VN.BID` should be the inode
number and `VN.GEN` the inode generation so cache reload and hard-link aliases
retain one shared vnode identity.

`VFS-CAP-DURABLE-MUTATIONS` (bit 38) states what a power cut leaves on the
binding's medium. `VFS-CAP-ATOMIC-RENAME` and `VFS-CAP-RENAME-REPLACE`
describe a rename while the machine runs, and MP64FS and the RAM binding set
them as ext4 does, so they tell a caller nothing about a power cut. A binding
that sets `DURABLE-MUTATIONS` makes two promises:

1. A mutating callback that returns success has recorded its whole effect on
   the medium behind a completed flush. The next mount has that effect with
   no `SYNCFS` or `FSYNC` after the callback. This holds for `WRITE`,
   `CREATE`, `MKDIR`, `LINK`, `SYMLINK`, `UNLINK`, `RMDIR`, `RENAME`,
   `TRUNCATE`, `SETATTR`, `SETXATTR`, and `REMOVEXATTR`; the count `WRITE`
   returns is the number of bytes recorded.
2. A power cut during `CREATE`, `MKDIR`, `LINK`, `SYMLINK`, `UNLINK`,
   `RMDIR`, or `RENAME` leaves the callback's whole effect or none of it,
   once the next mount has recovered the volume. A `RENAME` over an existing
   name therefore leaves that name on the old file or on the new one.

The second promise covers names. A `WRITE` over existing bytes stays outside
it: a power cut during one may leave some of its blocks new and the rest old.
Storage that a removed file or a rename's victim still held at the cut is
freed by the mount's recovery.

`VFS-CAP-ATOMIC-MUTATIONS` (bit 39) is the second promise alone, with an
order: a power cut leaves each of those namespace callbacks whole or absent,
and the effects of a prefix of the completed callbacks, while a callback's
effect is durable only after the next `SYNCFS` or `FSYNC`. A binding that
sets `DURABLE-MUTATIONS` sets `ATOMIC-MUTATIONS` too, which
`VFS-BINDING-VALID?` requires.

The bits are the binding's, but an instance may make its mutations durable
only at its next sync, as ext4's normal mode does; it then sets
`VFS-F-DEFER-DURABLE` in its flags, and `VFS-CAPS@`, which a caller reads
the capabilities with, leaves `DURABLE-MUTATIONS` out. Where that bit is
set, steps whose order must survive a power cut need no `VFS-SYNC` between
them (`VFS-BARRIER` makes that choice). Where `ATOMIC-MUTATIONS` and
`VFS-CAP-RENAME-REPLACE` are set, a file can be replaced by renaming a
finished copy over it; [`vfs-replace.f`](vfs-replace.md) publishes a save
that way, with a barrier after the rename. Of the bindings in this tree
only ext4's staged-write binding sets the two bits, for the reason its
[contract](drivers/vfs-ext4.md#current-staged-writes) gives. MP64FS, FAT,
the read-only ext4 binding and the RAM binding leave them clear.

`VFS-CAP-SPARSE` describes read and logical-mapping semantics: the binding can
represent existing holes and return zeroes for unmapped ranges without treating
them as allocated data. It does not advertise hole creation, sparse-write
allocation, file growth, or truncate behavior. Those mutations require their
own operation capability and binding-specific admission contract. In
particular, a binding may truthfully advertise `SPARSE` while its `WRITE`
operation accepts only already allocated initialized blocks.

## RAM binding

`VFS-RAM-BINDING` and `VFS-RAM-OPS` are defined by `vfs.f`. RAM files keep a
buffer pointer and capacity in `IN.BDATA`. Growth is copy-on-grow: allocation
and copying complete before the new pointer is published. Sparse gaps and
newly exposed truncate bytes are zeroed.

The RAM binding supports mount/unmount, readdir, open/release, read/write,
create/mkdir, unlink/rmdir, rename, truncate, getattr, hard link, syncfs, and
fsync. It truthfully leaves lookup, setattr, symlink/readlink, xattrs, and
statfs unadvertised, and it leaves `VFS-CAP-DURABLE-MUTATIONS` clear because
it has no medium for a power cut to spare. Operation-specific public calls
return
`VFS-E-UNSUPPORTED`; `VFS-LOOKUP` can still answer from the dentry cache or
the advertised complete-directory `READDIR` fallback without pretending the
binding has targeted lookup.

## Concurrency

When `GUARDED` is defined and true, public words are wrapped by a recursive VFS
guard. `VFS-TRANSACTION ( xt -- ... )` holds that exclusion region across a
multi-call operation and preserves results/throws. Without `GUARDED`, it is a
plain `EXECUTE` compatibility fallback.

Bindings must preserve their own internal lock order. A binding must not hold
a cache/vnode lock while waiting on the controller in an order that can invert
the VFS guard or volume/device serialization.
