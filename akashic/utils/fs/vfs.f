\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ vfs.f — Abstract VFS data structure for KDOS Forth
\
\ Each VFS instance keeps its fixed records in a KDOS arena of its own:
\ the descriptor, the file-descriptor pool, the pool and index records,
\ and a RAM binding's file buffers.  Its cache of entries, vnodes, names
\ and index buckets takes pages from the heap as it grows, up to the
\ instance's cache budget, and gives back each page eviction empties.
\ VFS-DESTROY frees the pages and then the arena.
\
\ The VFS is a pure in-memory dentry tree with shared vnodes, a file-
\ descriptor pool, string pool, and path resolver.  It knows
\ nothing about sectors, DMA, MMIO, or any on-disk format.
\ Actual byte transfer is delegated to a binding — a separate
\ module that connects a VFS instance to a backing store.
\
\ VFS-RAM-BINDING supplies the in-memory implementation.
\
\ Prefix: VFS-   (public API)
\         _VFS-  (internal helpers)
\
\ Load with:   REQUIRE utils/fs/vfs.f

PROVIDED akashic-vfs
REQUIRE ../../text/utf8.f
REQUIRE ../memory-span.f

\ =====================================================================
\  Constants — Type Tags
\ =====================================================================

1 CONSTANT VFS-T-FILE
2 CONSTANT VFS-T-DIR
3 CONSTANT VFS-T-SYMLINK
4 CONSTANT VFS-T-SPECIAL

\ Inode flags (bit masks)
1 CONSTANT VFS-IF-DIRTY        \ inode has unsync'd mutations
2 CONSTANT VFS-IF-CHILDREN     \ children have been loaded
4 CONSTANT VFS-IF-PINNED       \ not eligible for eviction
8 CONSTANT VFS-IF-EVICTABLE    \ explicitly marked evictable

\ FD flags (bit masks)
1 CONSTANT VFS-FF-READ
2 CONSTANT VFS-FF-WRITE
4 CONSTANT VFS-FF-APPEND

\ Attribute update mask.  Size changes deliberately remain VFS-TRUNCATE.
1  CONSTANT VFS-SA-MODE
2  CONSTANT VFS-SA-UID
4  CONSTANT VFS-SA-GID
8  CONSTANT VFS-SA-ATIME
16 CONSTANT VFS-SA-MTIME
32 CONSTANT VFS-SA-CTIME
64 CONSTANT VFS-SA-RDEV
VFS-SA-MODE VFS-SA-UID OR VFS-SA-GID OR VFS-SA-ATIME OR
VFS-SA-MTIME OR VFS-SA-CTIME OR VFS-SA-RDEV OR
CONSTANT VFS-SA-ALL

1 CONSTANT VFS-XATTR-CREATE
2 CONSTANT VFS-XATTR-REPLACE

\ VFS instance flags (bit masks)
1 CONSTANT VFS-F-RO            \ read-only
2 CONSTANT VFS-F-DIRTY         \ has unsync'd state
4 CONSTANT VFS-F-MOUNTED       \ registered in mount table
\ The instance's completed mutations reach the medium at the next sync
\ rather than when they return, so VFS-CAPS@ leaves
\ VFS-CAP-DURABLE-MUTATIONS out although its binding sets it.  The driver
\ sets and clears it as the mount changes its mode.
8 CONSTANT VFS-F-DEFER-DURABLE

\ =====================================================================
\  Sizes
\ =====================================================================

80  CONSTANT VFS-INODE-SIZE    \ compatibility name: dentry record
192 CONSTANT VFS-VNODE-SIZE
64  CONSTANT VFS-FD-SIZE
88  CONSTANT VFS-ATTR-SIZE
VFS-ATTR-SIZE CONSTANT VFS-SETATTR-REQ-SIZE
96  CONSTANT VFS-STATFS-SIZE

\ Path resolution has one bounded expansion workspace and follows at most
\ forty symbolic links, matching the conventional POSIX traversal ceiling.
4096 CONSTANT VFS-PATH-MAX
\ An entry name is at most 255 bytes, ext4's limit.  A volume may take
\ fewer, and says so through STATFS (VFS-NAME-LIMIT).
255  CONSTANT VFS-NAME-MAX
40   CONSTANT VFS-SYMLINK-MAX

\ Final-component policy for VFS-RESOLVE-POLICY?.  Intermediate symbolic
\ links are always followed; only the terminal component is selectable.
0 CONSTANT VFS-RP-FOLLOW-FINAL
1 CONSTANT VFS-RP-NOFOLLOW-FINAL

\ Binding-neutral special-device identity.  Filesystem drivers translate
\ their native encoding into this stable 32-bit-major/32-bit-minor form.
: VFS-RDEV-MAKE   ( major minor -- rdev )
    0xFFFFFFFF AND SWAP 0xFFFFFFFF AND 32 LSHIFT OR ;
: VFS-RDEV-MAJOR  ( rdev -- major )  32 RSHIFT 0xFFFFFFFF AND ;
: VFS-RDEV-MINOR  ( rdev -- minor )  0xFFFFFFFF AND ;

\ Binding ABI 1 is a validated descriptor plus a fixed operation-table
\ prefix.  There is deliberately no compatibility path for the former raw
\ ten-XT table.
0x564653424E443031 CONSTANT VFS-BINDING-MAGIC  \ "VFSBND01"
1 CONSTANT VFS-BINDING-ABI-MAJOR
0 CONSTANT VFS-BINDING-ABI-MINOR
80 CONSTANT VFS-BINDING-DESC-SIZE
27 CONSTANT VFS-OP-COUNT
VFS-OP-COUNT CELLS CONSTANT VFS-OPS-SIZE

\ Default pool sizes
256 CONSTANT _VFS-FD-DEFAULT   \ default FD pool slots

\ Every block the cache takes from the heap is one page of _VFS-PAGE bytes
\ (see Cache Pages).  A slab page is a one-cell header, which points at the
\ next page, 0 for the last, and as many slots as fit after it: 51
\ dentries in a dentry page, 21 vnodes in a vnode page.
4096 CONSTANT _VFS-PAGE
_VFS-PAGE 8 - VFS-INODE-SIZE / CONSTANT _VFS-SLAB-SLOTS
_VFS-PAGE CONSTANT _VFS-SLAB-SIZE
_VFS-PAGE 8 - VFS-VNODE-SIZE / CONSTANT _VFS-VSLAB-SLOTS
_VFS-PAGE CONSTANT _VFS-VSLAB-SIZE

\ The cache budget.  An entry takes about 320 bytes of the cache: its
\ dentry, its vnode, a short name and its share of the index buckets.
\ The eviction mark is the budget over that, so a longer name makes an
\ entry take more.  A new instance's budget is one thirty-second of the
\ heap free when it is made, and never less than 256 entries' worth.
320 CONSTANT _VFS-ENTRY-BYTES
32  CONSTANT _VFS-BUDGET-SHARE
256 _VFS-ENTRY-BYTES * CONSTANT _VFS-BUDGET-MIN

\ =====================================================================
\  Binding operation slots and capabilities
\ =====================================================================

 0 CONSTANT VFS-OP-PROBE
 1 CONSTANT VFS-OP-MOUNT
 2 CONSTANT VFS-OP-UNMOUNT
 3 CONSTANT VFS-OP-LOOKUP
 4 CONSTANT VFS-OP-READDIR
 5 CONSTANT VFS-OP-OPEN
 6 CONSTANT VFS-OP-RELEASE
 7 CONSTANT VFS-OP-READ
 8 CONSTANT VFS-OP-WRITE
 9 CONSTANT VFS-OP-CREATE
10 CONSTANT VFS-OP-MKDIR
11 CONSTANT VFS-OP-UNLINK
12 CONSTANT VFS-OP-RMDIR
13 CONSTANT VFS-OP-RENAME
14 CONSTANT VFS-OP-TRUNCATE
15 CONSTANT VFS-OP-GETATTR
16 CONSTANT VFS-OP-SETATTR
17 CONSTANT VFS-OP-LINK
18 CONSTANT VFS-OP-SYMLINK
19 CONSTANT VFS-OP-READLINK
20 CONSTANT VFS-OP-SYNCFS
21 CONSTANT VFS-OP-FSYNC
22 CONSTANT VFS-OP-LISTXATTR
23 CONSTANT VFS-OP-GETXATTR
24 CONSTANT VFS-OP-SETXATTR
25 CONSTANT VFS-OP-REMOVEXATTR
26 CONSTANT VFS-OP-STATFS

: _VFS-OP-BIT  ( slot -- mask )  1 SWAP LSHIFT ;

1  0 LSHIFT CONSTANT VFS-CAP-PROBE
1  1 LSHIFT CONSTANT VFS-CAP-MOUNT
1  2 LSHIFT CONSTANT VFS-CAP-UNMOUNT
1  3 LSHIFT CONSTANT VFS-CAP-LOOKUP
1  4 LSHIFT CONSTANT VFS-CAP-READDIR
1  5 LSHIFT CONSTANT VFS-CAP-OPEN
1  6 LSHIFT CONSTANT VFS-CAP-RELEASE
1  7 LSHIFT CONSTANT VFS-CAP-READ
1  8 LSHIFT CONSTANT VFS-CAP-WRITE
1  9 LSHIFT CONSTANT VFS-CAP-CREATE
1 10 LSHIFT CONSTANT VFS-CAP-MKDIR
1 11 LSHIFT CONSTANT VFS-CAP-UNLINK
1 12 LSHIFT CONSTANT VFS-CAP-RMDIR
1 13 LSHIFT CONSTANT VFS-CAP-RENAME
1 14 LSHIFT CONSTANT VFS-CAP-TRUNCATE
1 15 LSHIFT CONSTANT VFS-CAP-GETATTR
1 16 LSHIFT CONSTANT VFS-CAP-SETATTR
1 17 LSHIFT CONSTANT VFS-CAP-LINK
1 18 LSHIFT CONSTANT VFS-CAP-SYMLINK
1 19 LSHIFT CONSTANT VFS-CAP-READLINK
1 20 LSHIFT CONSTANT VFS-CAP-SYNCFS
1 21 LSHIFT CONSTANT VFS-CAP-FSYNC
1 22 LSHIFT CONSTANT VFS-CAP-LISTXATTR
1 23 LSHIFT CONSTANT VFS-CAP-GETXATTR
1 24 LSHIFT CONSTANT VFS-CAP-SETXATTR
1 25 LSHIFT CONSTANT VFS-CAP-REMOVEXATTR
1 26 LSHIFT CONSTANT VFS-CAP-STATFS
1 32 LSHIFT CONSTANT VFS-CAP-ATOMIC-RENAME
1 33 LSHIFT CONSTANT VFS-CAP-CROSSDIR-RENAME
1 34 LSHIFT CONSTANT VFS-CAP-RENAME-REPLACE
1 35 LSHIFT CONSTANT VFS-CAP-SPARSE
1 36 LSHIFT CONSTANT VFS-CAP-DATA-ONLY-FSYNC
1 37 LSHIFT CONSTANT VFS-CAP-STABLE-HANDLES
\ ATOMIC-RENAME and RENAME-REPLACE describe a rename while the machine
\ runs.  DURABLE-MUTATIONS describes what a power cut leaves, in two parts.
\ A mutating callback that returns success has recorded its whole effect
\ on the medium behind a completed flush, so the next mount has it without
\ a later SYNCFS or FSYNC; the count WRITE returns is the bytes kept.  And
\ the mount after a power cut finds each CREATE, MKDIR, LINK, SYMLINK,
\ UNLINK, RMDIR and RENAME entire or absent: a RENAME over an existing
\ name leaves that name on the old file or on the new one, never on
\ neither.  The claim does not make a WRITE over existing bytes
\ all-or-nothing.  An instance whose mutations become durable only at its
\ next sync sets VFS-F-DEFER-DURABLE, and VFS-CAPS@ then leaves the bit out.
1 38 LSHIFT CONSTANT VFS-CAP-DURABLE-MUTATIONS
\ ATOMIC-MUTATIONS is the second part alone: the mount after a power cut
\ finds each of those namespace callbacks entire or absent, and the
\ effects of a prefix of the completed callbacks, while a callback is
\ durable only after the next SYNCFS or FSYNC.  A binding that claims
\ DURABLE-MUTATIONS claims this too.
1 39 LSHIFT CONSTANT VFS-CAP-ATOMIC-MUTATIONS

1 CONSTANT VFS-BF-NEEDS-VOLUME
2 CONSTANT VFS-BF-CASE-INSENSITIVE
4 CONSTANT VFS-BF-READ-ONLY
8 CONSTANT VFS-BF-STABLE-IDS

: VB.MAGIC      ;
: VB.MAJOR      8 + ;
: VB.MINOR      16 + ;
: VB.DESC-SIZE  24 + ;
: VB.OPS-SIZE   32 + ;
: VB.CAPS       40 + ;
: VB.FLAGS      48 + ;
: VB.OPS        56 + ;
: VB.NAME       64 + ;
: VB.NAME-LEN   72 + ;

\ Structured result: reason[15:0], domain[23:16], flags[31:24], and
\ backend detail[63:32].
0 CONSTANT VFS-IOR-D-CORE
1 CONSTANT VFS-IOR-D-VOLUME
2 CONSTANT VFS-IOR-D-BINDING
3 CONSTANT VFS-IOR-D-FORMAT

1 CONSTANT VFS-IOR-F-RETRYABLE
2 CONSTANT VFS-IOR-F-PARTIAL
4 CONSTANT VFS-IOR-F-CORRUPT
8 CONSTANT VFS-IOR-F-STALE
16 CONSTANT VFS-IOR-F-READONLY

: VFS-IOR-MAKE  ( detail flags domain reason -- ior )
    0xFFFF AND >R
    0xFF AND 16 LSHIFT
    SWAP 0xFF AND 24 LSHIFT OR
    SWAP 0xFFFFFFFF AND 32 LSHIFT OR
    R> OR ;
: VFS-IOR-REASON  ( ior -- u )  0xFFFF AND ;
: VFS-IOR-DOMAIN  ( ior -- u )  16 RSHIFT 0xFF AND ;
: VFS-IOR-FLAGS   ( ior -- u )  24 RSHIFT 0xFF AND ;
: VFS-IOR-DETAIL  ( ior -- u )  32 RSHIFT ;

1  CONSTANT VFS-R-INVALID
2  CONSTANT VFS-R-NOENT
3  CONSTANT VFS-R-EXISTS
4  CONSTANT VFS-R-NOTDIR
5  CONSTANT VFS-R-ISDIR
6  CONSTANT VFS-R-NOTEMPTY
7  CONSTANT VFS-R-READONLY
8  CONSTANT VFS-R-NOSPC
9  CONSTANT VFS-R-IO
10 CONSTANT VFS-R-CORRUPT
11 CONSTANT VFS-R-UNSUPPORTED
12 CONSTANT VFS-R-CONFLICT
13 CONSTANT VFS-R-STALE
14 CONSTANT VFS-R-BUSY
15 CONSTANT VFS-R-OVERFLOW
16 CONSTANT VFS-R-BADF
17 CONSTANT VFS-R-NAMETOOLONG
18 CONSTANT VFS-R-LOOP
19 CONSTANT VFS-R-XDEV
20 CONSTANT VFS-R-NOMEM
21 CONSTANT VFS-R-NOVOLUME

\ Private spellings remain source-compatible with pre-ABI-1 adapters.
VFS-R-INVALID     CONSTANT _VFS-R-INVALID
VFS-R-NOENT       CONSTANT _VFS-R-NOENT
VFS-R-EXISTS      CONSTANT _VFS-R-EXISTS
VFS-R-NOTDIR      CONSTANT _VFS-R-NOTDIR
VFS-R-ISDIR       CONSTANT _VFS-R-ISDIR
VFS-R-NOTEMPTY    CONSTANT _VFS-R-NOTEMPTY
VFS-R-READONLY    CONSTANT _VFS-R-READONLY
VFS-R-NOSPC       CONSTANT _VFS-R-NOSPC
VFS-R-IO          CONSTANT _VFS-R-IO
VFS-R-CORRUPT     CONSTANT _VFS-R-CORRUPT
VFS-R-UNSUPPORTED CONSTANT _VFS-R-UNSUPPORTED
VFS-R-CONFLICT    CONSTANT _VFS-R-CONFLICT
VFS-R-STALE       CONSTANT _VFS-R-STALE
VFS-R-BUSY        CONSTANT _VFS-R-BUSY
VFS-R-OVERFLOW    CONSTANT _VFS-R-OVERFLOW
VFS-R-BADF        CONSTANT _VFS-R-BADF
VFS-R-NAMETOOLONG CONSTANT _VFS-R-NAMETOOLONG
VFS-R-LOOP        CONSTANT _VFS-R-LOOP
VFS-R-XDEV        CONSTANT _VFS-R-XDEV
VFS-R-NOMEM       CONSTANT _VFS-R-NOMEM
VFS-R-NOVOLUME    CONSTANT _VFS-R-NOVOLUME

0 0 VFS-IOR-D-CORE _VFS-R-INVALID     VFS-IOR-MAKE CONSTANT VFS-E-INVALID
0 0 VFS-IOR-D-CORE _VFS-R-NOENT       VFS-IOR-MAKE CONSTANT VFS-E-NOENT
0 0 VFS-IOR-D-CORE _VFS-R-EXISTS      VFS-IOR-MAKE CONSTANT VFS-E-EXISTS
0 0 VFS-IOR-D-CORE _VFS-R-NOTDIR      VFS-IOR-MAKE CONSTANT VFS-E-NOTDIR
0 0 VFS-IOR-D-CORE _VFS-R-ISDIR       VFS-IOR-MAKE CONSTANT VFS-E-ISDIR
0 0 VFS-IOR-D-CORE _VFS-R-NOTEMPTY    VFS-IOR-MAKE CONSTANT VFS-E-NOTEMPTY
0 VFS-IOR-F-READONLY VFS-IOR-D-CORE _VFS-R-READONLY VFS-IOR-MAKE CONSTANT VFS-E-READONLY
0 0 VFS-IOR-D-CORE _VFS-R-NOSPC       VFS-IOR-MAKE CONSTANT VFS-E-NOSPC
0 0 VFS-IOR-D-CORE _VFS-R-IO          VFS-IOR-MAKE CONSTANT VFS-E-IO
0 VFS-IOR-F-CORRUPT VFS-IOR-D-CORE _VFS-R-CORRUPT VFS-IOR-MAKE CONSTANT VFS-E-CORRUPT
0 0 VFS-IOR-D-CORE _VFS-R-UNSUPPORTED VFS-IOR-MAKE CONSTANT VFS-E-UNSUPPORTED
0 0 VFS-IOR-D-CORE _VFS-R-CONFLICT    VFS-IOR-MAKE CONSTANT VFS-E-CONFLICT
0 VFS-IOR-F-STALE VFS-IOR-D-CORE _VFS-R-STALE VFS-IOR-MAKE CONSTANT VFS-E-STALE
0 0 VFS-IOR-D-CORE _VFS-R-BUSY        VFS-IOR-MAKE CONSTANT VFS-E-BUSY
0 0 VFS-IOR-D-CORE _VFS-R-OVERFLOW    VFS-IOR-MAKE CONSTANT VFS-E-OVERFLOW
0 0 VFS-IOR-D-CORE _VFS-R-BADF        VFS-IOR-MAKE CONSTANT VFS-E-BADF
0 0 VFS-IOR-D-CORE _VFS-R-NAMETOOLONG VFS-IOR-MAKE CONSTANT VFS-E-NAMETOOLONG
0 0 VFS-IOR-D-CORE _VFS-R-LOOP        VFS-IOR-MAKE CONSTANT VFS-E-LOOP
0 0 VFS-IOR-D-CORE _VFS-R-XDEV        VFS-IOR-MAKE CONSTANT VFS-E-XDEV
0 0 VFS-IOR-D-CORE _VFS-R-NOMEM       VFS-IOR-MAKE CONSTANT VFS-E-NOMEM
0 0 VFS-IOR-D-CORE _VFS-R-NOVOLUME    VFS-IOR-MAKE CONSTANT VFS-E-NOVOLUME

\ =====================================================================
\  VFS Descriptor Layout
\ =====================================================================
\
\    +0   binding       validated ABI-1 binding descriptor
\    +8   flags         VFS-F-RO, VFS-F-DIRTY, …
\   +16   inode-slab    first dentry page address
\   +24   inode-free    free-list head across dentry pages
\   +32   inode-count   live (allocated) inodes
\   +40   inode-hwm     the eviction mark, the budget in entries
\   +48   fd-pool       FD slot array base
\   +56   fd-free       FD free-list head
\   +64   fd-max        number of FD slots
\   +72   root-inode    root directory inode
\   +80   cwd-inode     current working directory inode
\   +88   str-pool      string pool record
\   +96   str-ptr       next free byte in the newest pool chunk
\  +104   str-end       end of the newest pool chunk
\  +112   binding-ctx   opaque pointer for binding's private state
\  +120   arena         back-pointer to owning arena
\  +128   volume        explicit volume object (0 only for no-volume binding)
\  +136   volume-cookie immutable attachment identity
\  +144   media-gen     generation captured at mount
\  +152   last-ior      last dispatch result or retained postcommit diagnostic
\  +160   lifecycle     VFS-L-* state
\  +168   open-count    live file descriptors
\  +176   vnode-free    reusable vnode records
\  +184   vnode-count   live vnode records
\  +192   next-bid      next synthetic binding id (RAM and synthetic bindings)
\  +200   cache-index   the name and identity indexes' records
\  +208   vnode-slab    first vnode page address
\  +216   budget        heap bytes the cache may take before eviction
\  +224   cache-bytes   heap bytes the cache holds: pages, chunks, buckets
\  +232   no-space      results that refused a write for want of room

240 CONSTANT VFS-DESC-SIZE

: V.BINDING    ;              \ +0
: V.FLAGS      8 + ;          \ +8
: V.ISLAB      16 + ;         \ +16
: V.IFREE      24 + ;         \ +24
: V.ICOUNT     32 + ;         \ +32
: V.IHWM       40 + ;         \ +40
: V.FDPOOL     48 + ;         \ +48
: V.FDFREE     56 + ;         \ +56
: V.FDMAX      64 + ;         \ +64
: V.ROOT       72 + ;         \ +72
: V.CWD        80 + ;         \ +80
: V.STR-POOL   88 + ;         \ +88
: V.STR-PTR    96 + ;         \ +96
: V.STR-END    104 + ;        \ +104
: V.BCTX       112 + ;        \ +112
: V.ARENA      120 + ;        \ +120
: V.VOLUME     128 + ;        \ +128
: V.VOL-COOKIE 136 + ;        \ +136
: V.MEDIA-GEN  144 + ;        \ +144
: V.LAST-IOR   152 + ;        \ +152
: V.LIFECYCLE  160 + ;        \ +160
: V.OPEN-COUNT 168 + ;        \ +168
: V.VFREE      176 + ;        \ +176
: V.VCOUNT     184 + ;        \ +184
: V.NEXT-BID   192 + ;        \ +192 (RAM and synthetic bindings)
: V.INDEX      200 + ;        \ +200
: V.VSLAB      208 + ;        \ +208
: V.BUDGET     216 + ;        \ +216
: V.CACHE-BYTES 224 + ;       \ +224
: V.NOSPC      232 + ;        \ +232

0 CONSTANT VFS-L-NEW
1 CONSTANT VFS-L-MOUNTED
2 CONSTANT VFS-L-UNMOUNTING
3 CONSTANT VFS-L-UNMOUNTED
4 CONSTANT VFS-L-STALE

\ A dentry has one name and parent and points at a shared vnode.  This split
\ makes hard links and unlink-while-open representable.  A directory's
\ children form a list linked both ways, so a child leaves it in constant
\ time, and the name index files each listed child under its parent and
\ name (see Cache Index).
: D.CHILD      ;
: D.SIBLING    8 + ;
: D.PARENT     16 + ;
: D.VNODE      24 + ;
: D.NAME       32 + ;
: D.FLAGS      40 + ;
: D.PREV       48 + ;          \ previous sibling, 0 for the first child
: D.OWNER      56 + ;
: D.ALIAS      D.OWNER ;       \ retired spelling; ABI 1 stores owner VFS
: D.HNEXT      64 + ;          \ next dentry in its name-index bucket
: D.HASH       72 + ;          \ hash it is filed under, 0 when unfiled

1 CONSTANT VFS-DF-UNLINKED

\ Vnode fields retain the old metadata offsets where practical so legacy
\ IN.* source accessors can dereference through D.VNODE.  VN.NEXT links a
\ free vnode to the next free one, and a live vnode to the next in its
\ identity-index bucket.
: VN.NEXT      ;
: VN.TYPE      8 + ;
: VN.SIZE-LO   16 + ;
: VN.SIZE-HI   24 + ;
: VN.MODE      32 + ;
: VN.MTIME     40 + ;
: VN.CTIME     48 + ;
: VN.UID       56 + ;
: VN.GID       64 + ;
: VN.NLINK     72 + ;
: VN.BID       80 + ;
: VN.BDATA     88 + ;
: VN.FLAGS     104 + ;
: VN.ATIME     112 + ;
: VN.ATIME-NS  120 + ;
: VN.MTIME-NS  128 + ;
: VN.CTIME-NS  136 + ;
: VN.BLOCKS    144 + ;
: VN.OPEN-REFS 152 + ;
: VN.DREFS     160 + ;
: VN.GEN       168 + ;
: VN.RDEV      176 + ;
: VN.HASH      184 + ;         \ hash it is filed under, 0 when unfiled

\ Binding-neutral SETATTR request.  A binding commits these values first;
\ the VFS publishes selected fields into the shared vnode only on success.
: VA.MASK       ;
: VA.MODE       8 + ;
: VA.UID        16 + ;
: VA.GID        24 + ;
: VA.ATIME      32 + ;
: VA.ATIME-NS   40 + ;
: VA.MTIME      48 + ;
: VA.MTIME-NS   56 + ;
: VA.CTIME      64 + ;
: VA.CTIME-NS   72 + ;
: VA.RDEV       80 + ;

\ Binding-neutral STATFS result.  Counts are unsigned 64-bit cells.
: VSF.BSIZE     ;
: VSF.FRSIZE    8 + ;
: VSF.BLOCKS    16 + ;
: VSF.BFREE     24 + ;
: VSF.BAVAIL    32 + ;
: VSF.FILES     40 + ;
: VSF.FFREE     48 + ;
: VSF.NAMEMAX   56 + ;
: VSF.FLAGS     64 + ;
: VSF.FSID-LO   72 + ;
: VSF.FSID-HI   80 + ;
: VSF.RESERVED  88 + ;

\ =====================================================================
\  Compatibility inode accessors
\ =====================================================================
\
\  IN.* names a dentry field directly, or a vnode field through D.VNODE.

: IN.CHILD      D.CHILD ;
: IN.TYPE       D.VNODE @ VN.TYPE ;
: IN.SIZE-LO    D.VNODE @ VN.SIZE-LO ;
: IN.SIZE-HI    D.VNODE @ VN.SIZE-HI ;
: IN.MODE       D.VNODE @ VN.MODE ;
: IN.MTIME      D.VNODE @ VN.MTIME ;
: IN.CTIME      D.VNODE @ VN.CTIME ;
: IN.PARENT     D.PARENT ;
: IN.SIBLING    D.SIBLING ;
: IN.NAME       D.NAME ;
: IN.BID        D.VNODE @ VN.BID ;
: IN.BDATA      D.VNODE @ VN.BDATA ;
: IN.FLAGS      D.VNODE @ VN.FLAGS ;

\ =====================================================================
\  File Descriptor Layout (8 cells = 64 bytes)
\ =====================================================================
\
\    +0   inode         pointer to referenced inode
\    +8   cursor-lo     byte offset low cell
\   +16   cursor-hi     byte offset high cell
\   +24   flags         VFS-FF-READ, VFS-FF-WRITE, …
\   +32   vfs           back-pointer to owning VFS instance
\   +40   binding-cookie
\   +48   attachment-generation snapshot
\   +56   next-free     free-list chain (when not in use)

: FD.INODE     ;              \ +0
: FD.CUR-LO    8 + ;          \ +8
: FD.CUR-HI    16 + ;         \ +16
: FD.FLAGS     24 + ;         \ +24
: FD.VFS       32 + ;         \ +32
: FD.COOKIE    40 + ;         \ +40
: FD.GEN       48 + ;         \ +48
: FD.FREE      56 + ;         \ +56

\ =====================================================================
\  Private state
\ =====================================================================
\
\  Everything this module defines from here on lies after this mark, so
\  a library that must not let caller memory alias the VFS's own state
\  checks a span against the range that starts here.

CREATE _VFS-PRIVATE-BEGIN 0 ALLOT

\ =====================================================================
\  Binding validation and dispatch helpers
\ =====================================================================

: _VFS-XT  ( slot vfs -- xt )
    V.BINDING @ VB.OPS @
    SWAP CELLS +     \ offset to slot
    @ ;              \ fetch xt

\ The binding's capabilities, less DURABLE-MUTATIONS while the instance
\ defers durability to its next sync (VFS-F-DEFER-DURABLE).
: VFS-CAPS@  ( vfs -- mask )
    DUP V.BINDING @ VB.CAPS @
    SWAP V.FLAGS @ VFS-F-DEFER-DURABLE AND IF
        VFS-CAP-DURABLE-MUTATIONS INVERT AND
    THEN ;

: VFS-HAS?  ( capability vfs -- flag )
    VFS-CAPS@ AND 0<> ;

: _VFS-HAS-OP?  ( slot vfs -- flag )
    >R _VFS-OP-BIT R> VFS-HAS? ;

: _VFS-RESULT  ( ior vfs -- ior )
    OVER OVER V.LAST-IOR !
    OVER VFS-IOR-REASON VFS-R-NOSPC = IF 1 SWAP V.NOSPC +! ELSE DROP THEN ;

\ How many results refused a write for want of room.  A caller whose
\ own status does not say why it failed compares the count before and
\ after.
: VFS-NOSPC-COUNT@  ( vfs -- count )  V.NOSPC @ ;

: _VFS-MOUNTED?  ( vfs -- flag )
    V.LIFECYCLE @ VFS-L-MOUNTED = ;

VARIABLE _VRY-V
VARIABLE _VRY-VOL

: _VFS-ATTACHMENT-CURRENT?  ( vfs -- flag )
    _VRY-V !
    _VRY-V @ V.BINDING @ VB.FLAGS @ VFS-BF-NEEDS-VOLUME AND 0= IF
        TRUE EXIT
    THEN
    _VRY-V @ V.VOLUME @ DUP 0= IF DROP FALSE EXIT THEN _VRY-VOL !
    _VRY-VOL @ VOL-VALID? 0= IF FALSE EXIT THEN
    _VRY-VOL @ VOL-STALE? IF FALSE EXIT THEN
    _VRY-VOL @ VOL.COOKIE _VRY-V @ V.VOL-COOKIE @ =
    _VRY-VOL @ VOL.MEDIA-GEN _VRY-V @ V.MEDIA-GEN @ = AND ;

: _VFS-READY  ( vfs -- ior )
    DUP V.LIFECYCLE @ DUP VFS-L-STALE = IF
        2DROP VFS-E-STALE EXIT
    THEN
    VFS-L-MOUNTED <> IF DROP VFS-E-BUSY EXIT THEN
    DUP _VFS-ATTACHMENT-CURRENT? 0= IF
        VFS-L-STALE OVER V.LIFECYCLE !
        VFS-E-STALE SWAP _VFS-RESULT EXIT
    THEN
    DROP 0 ;

VARIABLE _VBV-B
VARIABLE _VBV-CAPS
VARIABLE _VBV-OPS

: VFS-BINDING-VALID?  ( binding -- flag )
    DUP 0= IF DROP FALSE EXIT THEN _VBV-B !
    _VBV-B @ VB.MAGIC @ VFS-BINDING-MAGIC <> IF FALSE EXIT THEN
    \ Major is exact.  ABI-1 minors are additive: sizes and caps select the
    \ prefix this core understands, so VB.MINOR is intentionally not gated.
    _VBV-B @ VB.MAJOR @ VFS-BINDING-ABI-MAJOR <> IF FALSE EXIT THEN
    _VBV-B @ VB.DESC-SIZE @ VFS-BINDING-DESC-SIZE < IF FALSE EXIT THEN
    _VBV-B @ VB.OPS-SIZE @ VFS-OPS-SIZE < IF FALSE EXIT THEN
    _VBV-B @ VB.OPS @ DUP 0= IF DROP FALSE EXIT THEN _VBV-OPS !
    _VBV-B @ VB.CAPS @ _VBV-CAPS !
    \ ABI 1 namespace matching is byte-sensitive.  Reject the folding claim
    \ until the core has one pinned canonicalization rule for both its cache
    \ and binding LOOKUP results.
    _VBV-B @ VB.FLAGS @ VFS-BF-CASE-INSENSITIVE AND IF FALSE EXIT THEN
    VFS-OP-COUNT 0 DO
        _VBV-CAPS @ I _VFS-OP-BIT AND IF
            _VBV-OPS @ I CELLS + @ 0= IF FALSE UNLOOP EXIT THEN
        THEN
    LOOP
    \ Known ABI-1 semantic claims must have their operation prerequisites.
    _VBV-CAPS @ VFS-CAP-ATOMIC-RENAME VFS-CAP-CROSSDIR-RENAME OR
        VFS-CAP-RENAME-REPLACE OR AND IF
        _VBV-CAPS @ VFS-CAP-RENAME AND 0= IF FALSE EXIT THEN
    THEN
    _VBV-CAPS @ VFS-CAP-DATA-ONLY-FSYNC AND IF
        _VBV-CAPS @ VFS-CAP-FSYNC AND 0= IF FALSE EXIT THEN
    THEN
    \ Durable mutations are atomic ones made durable as they complete.
    _VBV-CAPS @ VFS-CAP-DURABLE-MUTATIONS AND IF
        _VBV-CAPS @ VFS-CAP-ATOMIC-MUTATIONS AND 0= IF FALSE EXIT THEN
    THEN
    _VBV-B @ VB.FLAGS @ VFS-BF-STABLE-IDS AND IF
        _VBV-CAPS @ VFS-CAP-GETATTR AND 0= IF FALSE EXIT THEN
    THEN
    _VBV-CAPS @ VFS-CAP-STABLE-HANDLES AND IF
        _VBV-B @ VB.FLAGS @ VFS-BF-STABLE-IDS AND 0= IF FALSE EXIT THEN
        _VBV-CAPS @ VFS-CAP-GETATTR AND 0= IF FALSE EXIT THEN
    THEN
    TRUE ;

100 CONSTANT VFS-PROBE-MAX
VARIABLE _VPR-BINDING
VARIABLE _VPR-VOLUME
VARIABLE _VPR-SCORE
VARIABLE _VPR-IOR

: VFS-PROBE  ( binding volume -- score ior )
    _VPR-VOLUME ! _VPR-BINDING !
    _VPR-BINDING @ VFS-BINDING-VALID? 0= IF 0 VFS-E-INVALID EXIT THEN
    _VPR-BINDING @ VB.CAPS @ VFS-CAP-PROBE AND 0= IF
        0 VFS-E-UNSUPPORTED EXIT
    THEN
    _VPR-BINDING @ VB.FLAGS @ VFS-BF-NEEDS-VOLUME AND
    _VPR-VOLUME @ 0= AND IF 0 VFS-E-NOVOLUME EXIT THEN
    _VPR-VOLUME @ ?DUP IF
        DUP VOL-VALID? 0= IF DROP 0 VFS-E-INVALID EXIT THEN
        VOL-STALE? IF 0 VFS-E-STALE EXIT THEN
    THEN
    _VPR-VOLUME @
    _VPR-BINDING @ VB.OPS @ VFS-OP-PROBE CELLS + @ EXECUTE
    _VPR-IOR ! _VPR-SCORE !
    _VPR-IOR @ IF 0 _VPR-IOR @ EXIT THEN
    _VPR-SCORE @ 0< _VPR-SCORE @ VFS-PROBE-MAX > OR IF
        0 VFS-E-CORRUPT EXIT
    THEN
    _VPR-SCORE @ 0 ;

\ =====================================================================
\  Read-Only Stub (for read-only bindings)
\ =====================================================================

: _VFS-RO-STUB  ( ... -- -1 )
    ." read-only filesystem" CR  -1 ;

\ =====================================================================
\  Cache Pages
\ =====================================================================
\
\  The cache takes its memory from the heap a page at a time: dentry and
\  vnode pages, name chunks, and the indexes' segments and directories.
\  V.CACHE-BYTES counts what it holds.  Every page is one ALLOCATE of
\  _VFS-PAGE bytes, whatever it holds.  KDOS's heap takes the first free
\  block that fits a request, splits off what is left, and never joins
\  free blocks again, so pages of several sizes would leave the heap
\  pieces that serve none: a dentry page taking the hole a vnode page left
\  sends the vnode page to fresh memory, mount after mount.  A page given
\  back serves the next page of any kind whole, and a request smaller than
\  a page, such as a caller's buffer, finds its own hole.  ALLOCATE serves
\  core 0 only; a lookup on another core that needs a page gets none, and
\  its operation VFS-E-NOMEM.

\ _VFS-PAGE-NEW ( bytes vfs -- addr | 0 )   A page for the cache.
: _VFS-PAGE-NEW  ( bytes vfs -- addr | 0 )
    COREID IF 2DROP 0 EXIT THEN
    >R DUP ALLOCATE IF 2DROP R> DROP 0 EXIT THEN
    SWAP R> V.CACHE-BYTES +! ;

\ _VFS-PAGE-FREE ( addr bytes vfs -- )   Give a page of the cache back.
: _VFS-PAGE-FREE  ( addr bytes vfs -- )
    V.CACHE-BYTES SWAP NEGATE SWAP +!  FREE ;

\ =====================================================================
\  String Pool
\ =====================================================================
\
\  The pool holds the names the cache keeps.  It grows from the heap in
\  chunks as names arrive.  A released name goes onto the free list of its
\  capacity, which the next name of that capacity takes first, so rename
\  and cache churn reuse entries instead of growing the pool; a chunk
\  whose names are all released goes back to the heap after an eviction
\  pass (_VFS-STR-GIVE-BACK).
\
\  Pool record, at V.STR-POOL:
\    +0   newest chunk; a chunk's first cell links the chunk before it,
\         its second its size, its third where its entries end (for the
\         newest chunk V.STR-PTR says), and its entries follow
\    +8   live entries
\   +16   bytes of chunk storage the pool holds
\   +24   free-list heads for capacities 8, 16, ... 256, then one for
\         larger capacities
\
\  String entry layout:
\    +0   capacity in high 32 bits, len in low 32 bits (1 cell)
\    +8   refcount  (1 cell)
\   +16   bytes     (ALIGN8(len) payload, at least 8)
\
\  Handle = address of entry.  Handle 0 = null sentinel.  A free entry's
\  first payload cell links the next entry of its list.  New entries come
\  from the newest chunk, between V.STR-PTR and V.STR-END.

_VFS-PAGE CONSTANT _VFS-STR-CHUNK
32 CONSTANT _VFS-STR-CLASSES
_VFS-STR-CLASSES 1+ CELLS 24 + CONSTANT _VFS-STR-POOL-SIZE

: _VFS-STR-LIVE  ( vfs -- entries )  V.STR-POOL @ 8 + @ ;
: _VFS-STR-HELD  ( vfs -- bytes )  V.STR-POOL @ 16 + @ ;

\ The free-list head for entries of CAPACITY.
: _VFS-STR-FREE-HEAD  ( capacity vfs -- address )
    V.STR-POOL @ 24 + SWAP
    DUP _VFS-STR-CLASSES 8 * U> IF
        DROP _VFS-STR-CLASSES
    ELSE
        8 / 1-
    THEN CELLS + ;

VARIABLE _VSA-SRC
VARIABLE _VSA-LEN
VARIABLE _VSA-REQ
VARIABLE _VSA-CAP
VARIABLE _VSA-PREV
VARIABLE _VSA-SIZE
VARIABLE _VSA-V

\ Write the header, one reference and the bytes into the entry at HANDLE,
\ whose capacity _VSA-CAP holds, and count it live.
: _VFS-STR-INIT  ( handle -- handle )
    DUP _VSA-LEN @ _VSA-CAP @ 32 LSHIFT OR SWAP !
    1 OVER 8 + !
    DUP 16 + _VSA-CAP @ 0 FILL
    _VSA-LEN @ IF
        _VSA-SRC @ OVER 16 + _VSA-LEN @ CMOVE
    THEN
    1 _VSA-V @ V.STR-POOL @ 8 + +! ;

\ Unlink the first free entry of capacity at least _VSA-REQ from the list
\ at HEAD, or answer 0.  A class list holds one capacity, so its head
\ serves; the list of larger capacities is searched in order.  An entry
\ that is not free, or whose capacity is not aligned, ends the search.
: _VFS-STR-TAKE  ( head -- handle | 0 )
    DUP _VSA-PREV ! @
    BEGIN DUP WHILE
        DUP 8 + @ IF DROP 0 EXIT THEN
        DUP @ 32 RSHIFT DUP 7 AND IF 2DROP 0 EXIT THEN
        DUP _VSA-REQ @ U< 0= IF
            _VSA-CAP !
            DUP 16 + @ _VSA-PREV @ !
            EXIT
        THEN DROP
        16 + DUP _VSA-PREV ! @
    REPEAT ;

\ A new entry from the newest chunk's unused end, or 0 when it has no room.
: _VFS-STR-BUMP  ( -- handle | 0 )
    _VSA-V @ V.STR-PTR @ DUP 0= IF EXIT THEN
    DUP _VSA-REQ @ 16 + +
    DUP _VSA-V @ V.STR-END @ U> IF 2DROP 0 EXIT THEN
    _VSA-V @ V.STR-PTR !
    _VSA-REQ @ _VSA-CAP ! ;

\ Take a chunk from the heap with room for an entry of _VSA-REQ bytes, and
\ at least _VFS-STR-CHUNK bytes, and make it the newest.  The chunk that
\ was newest keeps where its entries end.
: _VFS-STR-GROW  ( -- flag )
    _VSA-REQ @ 40 + _VFS-STR-CHUNK MAX _VSA-SIZE !
    _VSA-SIZE @ _VSA-V @ _VFS-PAGE-NEW DUP 0= IF EXIT THEN
    _VSA-V @ V.STR-PTR @ ?DUP IF _VSA-V @ V.STR-POOL @ @ 16 + ! THEN
    _VSA-V @ V.STR-POOL @ @ OVER !
    _VSA-SIZE @ OVER 8 + !
    DUP 24 + OVER 16 + !
    DUP _VSA-V @ V.STR-POOL @ !
    DUP 24 + _VSA-V @ V.STR-PTR !
    _VSA-SIZE @ + _VSA-V @ V.STR-END !
    _VSA-SIZE @ _VSA-V @ V.STR-POOL @ 16 + +!
    TRUE ;

\ With the heap full, a free entry of a larger capacity serves.
: _VFS-STR-TAKE-LARGER  ( -- handle | 0 )
    _VSA-REQ @ _VFS-STR-CLASSES 8 * U> IF 0 EXIT THEN
    _VSA-REQ @ 8 +
    BEGIN DUP _VFS-STR-CLASSES 8 * U> 0= WHILE
        DUP _VSA-V @ _VFS-STR-FREE-HEAD _VFS-STR-TAKE
        ?DUP IF NIP EXIT THEN
        8 +
    REPEAT
    _VSA-V @ _VFS-STR-FREE-HEAD _VFS-STR-TAKE ;

\ A name entry for the bytes at SRC-A: a free entry of its capacity, the
\ newest chunk's room, a new chunk, or with the heap full a larger free
\ entry; 0 when none is left.
: _VFS-STR-ALLOC  ( src-a src-u vfs -- handle )
    _VSA-V ! _VSA-LEN ! _VSA-SRC !
    _VSA-LEN @ 0<
    _VSA-LEN @ 0xFFFFFFFF U> OR IF 0 EXIT THEN
    _VSA-LEN @ 7 + -8 AND 8 MAX _VSA-REQ !
    _VSA-REQ @ _VSA-V @ _VFS-STR-FREE-HEAD _VFS-STR-TAKE
    ?DUP IF _VFS-STR-INIT EXIT THEN
    _VFS-STR-BUMP ?DUP IF _VFS-STR-INIT EXIT THEN
    _VFS-STR-GROW IF
        _VFS-STR-BUMP ?DUP IF _VFS-STR-INIT EXIT THEN
    THEN
    _VFS-STR-TAKE-LARGER DUP IF _VFS-STR-INIT THEN ;

: _VFS-STR-GET  ( handle -- addr len )
    DUP 0= IF  0 EXIT  THEN
    DUP 16 + SWAP @ 0xFFFFFFFF AND ;

: _VFS-STR-REF  ( handle -- )
    DUP 0= IF  DROP EXIT  THEN
    DUP 8 + @ 1+  SWAP 8 + ! ;

VARIABLE _VSR-H
VARIABLE _VSR-V

\ Drop one reference to HANDLE.  The last one returns the entry to the
\ free list of its capacity.
: _VFS-STR-RELEASE  ( handle vfs -- )
    _VSR-V ! _VSR-H !
    _VSR-H @ 0= IF EXIT THEN
    _VSR-H @ 8 + DUP @ 1- DUP ROT !
    IF EXIT THEN
    _VSR-H @ @ 32 RSHIFT _VSR-V @ _VFS-STR-FREE-HEAD
    DUP @ _VSR-H @ 16 + !
    _VSR-H @ SWAP !
    -1 _VSR-V @ V.STR-POOL @ 8 + +! ;

\ _VFS-STR-CHUNK-END ( chunk vfs -- end )   Where CHUNK's entries end.
: _VFS-STR-CHUNK-END  ( chunk vfs -- end )
    2DUP V.STR-POOL @ @ = IF NIP V.STR-PTR @ EXIT THEN
    DROP 16 + @ ;

\ _VFS-STR-CHUNK-FREE? ( chunk vfs -- flag )   No entry of CHUNK is live.
: _VFS-STR-CHUNK-FREE?  ( chunk vfs -- flag )
    OVER SWAP _VFS-STR-CHUNK-END SWAP 24 +
    BEGIN 2DUP U> WHILE
        DUP 8 + @ IF 2DROP FALSE EXIT THEN
        DUP @ 32 RSHIFT + 16 +
    REPEAT 2DROP TRUE ;

VARIABLE _VSB-V
VARIABLE _VSB-C
VARIABLE _VSB-PREV
VARIABLE _VSB-N

\ _VFS-STR-RELIST ( vfs -- )
\   File every free entry of the pool's chunks on its capacity's list
\   again, once chunks have gone back to the heap.
: _VFS-STR-RELIST  ( vfs -- )
    _VSB-V !
    _VSB-V @ V.STR-POOL @ 24 + _VFS-STR-CLASSES 1+ CELLS 0 FILL
    _VSB-V @ V.STR-POOL @ @
    BEGIN ?DUP WHILE
        DUP _VSB-C !
        DUP _VSB-V @ _VFS-STR-CHUNK-END SWAP 24 +
        BEGIN 2DUP U> WHILE
            DUP 8 + @ 0= IF
                DUP @ 32 RSHIFT _VSB-V @ _VFS-STR-FREE-HEAD
                2DUP @ SWAP 16 + !  OVER SWAP !
            THEN
            DUP @ 32 RSHIFT + 16 +
        REPEAT 2DROP
        _VSB-C @ @
    REPEAT ;

\ _VFS-STR-GIVE-BACK ( vfs -- )
\   Give back to the heap every chunk but the newest whose entries are all
\   free, then file the free entries left on their lists again.
: _VFS-STR-GIVE-BACK  ( vfs -- )
    DUP _VSB-V !  V.STR-POOL @ ?DUP 0= IF EXIT THEN
    @ ?DUP 0= IF EXIT THEN
    DUP _VSB-PREV !  @
    0 _VSB-N !
    BEGIN ?DUP WHILE
        DUP _VSB-C !
        DUP _VSB-V @ _VFS-STR-CHUNK-FREE? IF
            @ _VSB-PREV @ !
            _VSB-C @ 8 + @ NEGATE _VSB-V @ V.STR-POOL @ 16 + +!
            _VSB-C @ DUP 8 + @ _VSB-V @ _VFS-PAGE-FREE
            -1 _VSB-N !
            _VSB-PREV @ @
        ELSE
            DUP _VSB-PREV !  @
        THEN
    REPEAT
    _VSB-N @ IF _VSB-V @ _VFS-STR-RELIST THEN ;

: _VFS-STR-MATCH?  ( c-addr u handle -- flag )
    DUP 0= IF  DROP 2DROP FALSE EXIT  THEN
    _VFS-STR-GET             ( c-addr u addr2 len2 )
    ROT OVER <> IF           \ lengths differ
        2DROP DROP FALSE EXIT
    THEN                     ( c-addr addr2 len )
    DUP 0= IF  DROP 2DROP TRUE EXIT  THEN
    >R SWAP R>               ( addr2 c-addr len )
    0 DO
        OVER I + C@
        OVER I + C@
        <> IF  2DROP FALSE UNLOOP EXIT  THEN
    LOOP
    2DROP TRUE ;

\ =====================================================================
\  Cache Index
\ =====================================================================
\
\  Two hash indexes keep the cache's searches independent of its size.
\  The name index finds a listed child from its parent and name, and the
\  identity index finds a live vnode from its binding id and generation.
\  An entry carries its own chain link and the hash it was filed under,
\  so filing needs no storage beyond the entry, and removal finds the
\  entry's bucket from that hash even when the entry's key has changed
\  since.  A filed hash has its top bit set, so a zero hash cell marks an
\  entry that no index holds.
\
\  An index grows by linear hashing.  Once its entries outnumber its
\  buckets, each filing splits the bucket the split pointer names between
\  itself and a partner one round above it, so the table grows a bucket
\  at a time and is never rehashed whole.  Buckets live in segments of
\  _VFS-IX-SEGMENT cells, one cache page each, taken from the heap as the
\  table reaches them.  The directory of segment addresses starts as one
\  page, room for _VFS-IX-DIR-INITIAL segments; a table past that, some
\  quarter of a million buckets, doubles it, giving the old directory back.
\  A split that finds the heap full is skipped: searches stay exact while
\  chains lengthen, and later filings retry the split.  The buckets stay at
\  the table's largest size until VFS-DESTROY, about sixteen bytes for each
\  entry the cache held at once, and each index holds at least a page of
\  them and a page of directory.
\
\  Index record:
\    +0   offset of the chain link within an entry
\    +8   offset of the filed hash within an entry
\   +16   filed entries
\   +24   round size, a power of two; buckets in use number round + split
\   +32   split pointer, the next bucket to split
\   +40   segment directory
\   +48   directory capacity, in segments
\
\  V.INDEX holds the name index's record, and the identity index's record
\  follows it.

\ A segment of 512 buckets, and a directory of 512 segments, fill a page.
9 CONSTANT _VFS-IX-SEGMENT-SHIFT
1 _VFS-IX-SEGMENT-SHIFT LSHIFT CONSTANT _VFS-IX-SEGMENT
_VFS-PAGE 8 / CONSTANT _VFS-IX-DIR-INITIAL
56 CONSTANT _VFS-IX-SIZE
1 63 LSHIFT CONSTANT _VFS-IX-FILED

: _VIX.LINK      ;
: _VIX.HASH      8 + ;
: _VIX.ENTRIES   16 + ;
: _VIX.ROUND     24 + ;
: _VIX.SPLIT     32 + ;
: _VIX.DIR       40 + ;
: _VIX.DIR-CAP   48 + ;

: _VFS-NAME-INDEX   ( vfs -- index )  V.INDEX @ ;
: _VFS-VNODE-INDEX  ( vfs -- index )  V.INDEX @ _VFS-IX-SIZE + ;

0xCBF29CE484222325 CONSTANT _VFS-FNV-BASIS
0x100000001B3 CONSTANT _VFS-FNV-PRIME

\ Spread every bit of X into the low bits that choose a bucket, as
\ MurmurHash3's 64-bit finalizer does.
: _VFS-MIX  ( x -- hash )
    DUP 33 RSHIFT XOR 0xFF51AFD7ED558CCD *
    DUP 33 RSHIFT XOR 0xC4CEB9FE1A85EC53 *
    DUP 33 RSHIFT XOR ;

\ The name index's hash for the name at C-ADDR in PARENT: FNV-1a over the
\ name's bytes, begun from the parent's address.
: _VFS-NAME-HASH  ( c-addr u parent -- hash )
    _VFS-FNV-BASIS XOR _VFS-FNV-PRIME * -ROT
    0 ?DO
        DUP I + C@ ROT XOR _VFS-FNV-PRIME * SWAP
    LOOP
    DROP _VFS-MIX ;

\ The identity index's hash for a binding id and generation.
: _VFS-VNODE-HASH  ( bid generation -- hash )
    0x9E3779B97F4A7C15 * XOR _VFS-MIX ;

\ The head cell of bucket BUCKET.
: _VFS-IX-CELL  ( bucket index -- address )
    _VIX.DIR @ OVER _VFS-IX-SEGMENT-SHIFT RSHIFT CELLS + @
    SWAP _VFS-IX-SEGMENT 1- AND CELLS + ;

\ The head cell of the bucket that holds HASH: the hash's low bits below
\ the round size, or one bit more when that bucket has already split.
: _VFS-IX-BUCKET  ( hash index -- address )
    >R DUP R@ _VIX.ROUND @ 1- AND
    DUP R@ _VIX.SPLIT @ U< IF
        DROP R@ _VIX.ROUND @ 2* 1- AND
    ELSE
        NIP
    THEN
    R> _VFS-IX-CELL ;

VARIABLE _VIXG-S
VARIABLE _VIXG-X
VARIABLE _VIXG-V

\ Give the index its segment SEGMENT, doubling the directory first when
\ the directory is full.  FALSE when the heap has no room; a directory
\ already doubled stays in use.
: _VFS-IX-GROW  ( segment index vfs -- flag )
    _VIXG-V ! _VIXG-X ! _VIXG-S !
    _VIXG-S @ _VIXG-X @ _VIX.DIR-CAP @ U< 0= IF
        _VIXG-X @ _VIX.DIR-CAP @ 2* CELLS _VIXG-V @ _VFS-PAGE-NEW
        DUP 0= IF EXIT THEN
        DUP _VIXG-X @ _VIX.DIR-CAP @ 2* CELLS 0 FILL
        _VIXG-X @ _VIX.DIR @ OVER _VIXG-X @ _VIX.DIR-CAP @ CELLS MOVE
        _VIXG-X @ _VIX.DIR @ _VIXG-X @ _VIX.DIR-CAP @ CELLS
            _VIXG-V @ _VFS-PAGE-FREE
        _VIXG-X @ _VIX.DIR !
        _VIXG-X @ _VIX.DIR-CAP DUP @ 2* SWAP !
    THEN
    _VFS-IX-SEGMENT CELLS _VIXG-V @ _VFS-PAGE-NEW
    DUP 0= IF EXIT THEN
    DUP _VFS-IX-SEGMENT CELLS 0 FILL
    _VIXG-X @ _VIX.DIR @ _VIXG-S @ CELLS + !
    TRUE ;

VARIABLE _VIXS-X
VARIABLE _VIXS-V
VARIABLE _VIXS-OLD
VARIABLE _VIXS-NEW
VARIABLE _VIXS-E

\ Split the bucket the split pointer names.  Its entries whose hash has
\ the round's bit set move to the partner bucket, a round above it, and
\ the rest stay.  The pointer then advances, and a finished round
\ doubles the round size.  A partner that starts a segment needs one
\ from the arena; without it the split waits for a later filing.
: _VFS-IX-SPLIT  ( index vfs -- )
    _VIXS-V ! _VIXS-X !
    _VIXS-X @ _VIX.ROUND @ _VIXS-X @ _VIX.SPLIT @ +
    DUP _VFS-IX-SEGMENT 1- AND 0= IF
        DUP _VFS-IX-SEGMENT-SHIFT RSHIFT _VIXS-X @ _VIXS-V @ _VFS-IX-GROW
        0= IF DROP EXIT THEN
    THEN
    _VIXS-X @ _VFS-IX-CELL _VIXS-NEW !
    _VIXS-X @ _VIX.SPLIT @ _VIXS-X @ _VFS-IX-CELL _VIXS-OLD !
    _VIXS-OLD @ @ 0 _VIXS-OLD @ !
    BEGIN ?DUP WHILE
        DUP _VIXS-E !
        _VIXS-X @ _VIX.LINK @ + @
        _VIXS-E @ _VIXS-X @ _VIX.HASH @ + @ _VIXS-X @ _VIX.ROUND @ AND IF
            _VIXS-NEW
        ELSE
            _VIXS-OLD
        THEN @
        DUP @ _VIXS-E @ _VIXS-X @ _VIX.LINK @ + !
        _VIXS-E @ SWAP !
    REPEAT
    1 _VIXS-X @ _VIX.SPLIT +!
    _VIXS-X @ _VIX.SPLIT @ _VIXS-X @ _VIX.ROUND @ = IF
        0 _VIXS-X @ _VIX.SPLIT !
        _VIXS-X @ _VIX.ROUND DUP @ 2* SWAP !
    THEN ;

VARIABLE _VIXA-E
VARIABLE _VIXA-X

\ File ENTRY under HASH in INDEX, then split a bucket when the entries
\ outnumber the buckets.
: _VFS-IX-ADD  ( entry hash index vfs -- )
    >R _VIXA-X ! _VFS-IX-FILED OR SWAP _VIXA-E !
    DUP _VIXA-E @ _VIXA-X @ _VIX.HASH @ + !
    _VIXA-X @ _VFS-IX-BUCKET
    DUP @ _VIXA-E @ _VIXA-X @ _VIX.LINK @ + !
    _VIXA-E @ SWAP !
    1 _VIXA-X @ _VIX.ENTRIES +!
    _VIXA-X @ _VIX.ENTRIES @
    _VIXA-X @ _VIX.ROUND @ _VIXA-X @ _VIX.SPLIT @ + U> IF
        _VIXA-X @ R@ _VFS-IX-SPLIT
    THEN
    R> DROP ;

VARIABLE _VIXR-E
VARIABLE _VIXR-X

\ Take ENTRY out of INDEX.  An entry that no index holds stays as it is.
: _VFS-IX-REMOVE  ( entry index -- )
    _VIXR-X ! _VIXR-E !
    _VIXR-E @ _VIXR-X @ _VIX.HASH @ + @ ?DUP 0= IF EXIT THEN
    _VIXR-X @ _VFS-IX-BUCKET
    BEGIN
        DUP @ ?DUP 0= IF DROP EXIT THEN
        DUP _VIXR-E @ <>
    WHILE
        NIP _VIXR-X @ _VIX.LINK @ +
    REPEAT
    _VIXR-X @ _VIX.LINK @ + @ SWAP !
    0 _VIXR-E @ _VIXR-X @ _VIX.HASH @ + !
    -1 _VIXR-X @ _VIX.ENTRIES +! ;

VARIABLE _VIXI-X
VARIABLE _VIXI-V

\ Set up the index record at INDEX for entries whose chain link and filed
\ hash sit at the given offsets: one segment of buckets and a directory
\ with room for _VFS-IX-DIR-INITIAL.  FALSE when the heap has no room.
: _VFS-IX-INIT  ( link-offset hash-offset index vfs -- flag )
    _VIXI-V ! _VIXI-X !
    _VIXI-X @ _VIX.HASH !
    _VIXI-X @ _VIX.LINK !
    0 _VIXI-X @ _VIX.ENTRIES !
    _VFS-IX-SEGMENT _VIXI-X @ _VIX.ROUND !
    0 _VIXI-X @ _VIX.SPLIT !
    _VFS-IX-DIR-INITIAL CELLS _VIXI-V @ _VFS-PAGE-NEW
    DUP 0= IF EXIT THEN
    DUP _VFS-IX-DIR-INITIAL CELLS 0 FILL
    _VIXI-X @ _VIX.DIR !
    _VFS-IX-DIR-INITIAL _VIXI-X @ _VIX.DIR-CAP !
    0 _VIXI-X @ _VIXI-V @ _VFS-IX-GROW ;

VARIABLE _VIXF-X
VARIABLE _VIXF-V

\ Give INDEX's segments and directory back to the heap.
: _VFS-IX-RELEASE  ( index vfs -- )
    _VIXF-V ! _VIXF-X !
    _VIXF-X @ _VIX.DIR @ 0= IF EXIT THEN
    _VIXF-X @ _VIX.DIR-CAP @ 0 ?DO
        _VIXF-X @ _VIX.DIR @ I CELLS + @ ?DUP IF
            _VFS-IX-SEGMENT CELLS _VIXF-V @ _VFS-PAGE-FREE
        THEN
    LOOP
    _VIXF-X @ _VIX.DIR @ _VIXF-X @ _VIX.DIR-CAP @ CELLS _VIXF-V @ _VFS-PAGE-FREE
    0 _VIXF-X @ _VIX.DIR ! ;

\ File CHILD in the name index under its name and parent.
: _VFS-NAME-FILE  ( child -- )
    DUP D.NAME @ _VFS-STR-GET 2 PICK D.PARENT @ _VFS-NAME-HASH
    OVER D.OWNER @ DUP _VFS-NAME-INDEX SWAP _VFS-IX-ADD ;

: _VFS-NAME-UNFILE  ( child -- )
    DUP D.HASH @ 0= IF DROP EXIT THEN
    DUP D.OWNER @ _VFS-NAME-INDEX _VFS-IX-REMOVE ;

\ File VNODE in the identity index under its binding id and generation.
\ A vnode without a binding id, or one already filed, stays as it is.
: _VFS-VNODE-FILE  ( vnode vfs -- )
    OVER VN.BID @ 0= IF 2DROP EXIT THEN
    OVER VN.HASH @ IF 2DROP EXIT THEN
    >R DUP VN.BID @ OVER VN.GEN @ _VFS-VNODE-HASH
    R@ _VFS-VNODE-INDEX R> _VFS-IX-ADD ;

: _VFS-VNODE-UNFILE  ( vnode vfs -- )
    OVER VN.HASH @ 0= IF 2DROP EXIT THEN
    _VFS-VNODE-INDEX _VFS-IX-REMOVE ;

\ =====================================================================
\  Inode Zero / Slab Init
\ =====================================================================

: _VFS-ZERO-INODE  ( inode -- )
    VFS-INODE-SIZE 0 FILL ;

: _VFS-ZERO-FD  ( fd -- )
    VFS-FD-SIZE 0 FILL ;

\ _VFS-SLAB-INIT ( slab-addr vfs -- )
\   Initialise a slab page whose next-page header was set by the caller:
\   zero its slots, build the free-list through them and prepend it to
\   VFS.IFREE.  A dentry on the free list is zero but for its link cell,
\   and an allocated one holds its owner VFS, so D.OWNER tells the two
\   apart.
VARIABLE _VSI-A
VARIABLE _VSI-V

: _VFS-SLAB-INIT  ( slab-addr vfs -- )
    _VSI-V !  _VSI-A !
    \ First inode slot starts at slab-addr + 8 (after header)
    _VSI-A @ 8 +  _VSI-A !
    _VSI-A @ _VFS-SLAB-SLOTS VFS-INODE-SIZE * 0 FILL
    \ Chain slots: each slot.+0 = address of next slot
    _VFS-SLAB-SLOTS 1- 0 DO
        _VSI-A @  VFS-INODE-SIZE +    \ next slot addr
        _VSI-A @ !                    \ current.+0 = next
        _VSI-A @  VFS-INODE-SIZE +  _VSI-A !
    LOOP
    \ Last slot.+0 = current VFS free-list head (append to chain)
    _VSI-V @ V.IFREE @  _VSI-A @ !
    \ VFS free-list head = first slot of this slab
    _VSI-V @ V.ISLAB @  8 +  _VSI-V @ V.IFREE ! ;

\ _VFS-FD-INIT ( vfs -- )
\   Build free-list through the FD pool.
VARIABLE _VFI-A

: _VFS-FD-INIT  ( vfs -- )
    DUP V.FDPOOL @  _VFI-A !
    V.FDMAX @ 1- 0 DO
        _VFI-A @  VFS-FD-SIZE +       \ next slot addr
        _VFI-A @ FD.FREE !            \ current.free = next
        _VFI-A @  VFS-FD-SIZE +  _VFI-A !
    LOOP
    0  _VFI-A @ FD.FREE !             \ last slot.free = 0
    ;

\ =====================================================================
\  Dentry and vnode allocation
\ =====================================================================

\ _VFS-SLAB-GROW ( vfs -- flag )
\   Take a new dentry page from the heap and link it.
VARIABLE _VSG-V
VARIABLE _VSG-S

: _VFS-SLAB-GROW  ( vfs -- flag )
    _VSG-V !
    _VFS-SLAB-SIZE _VSG-V @ _VFS-PAGE-NEW DUP 0= IF EXIT THEN _VSG-S !
    \ Link: new-page.next = old slab head
    _VSG-V @ V.ISLAB @   _VSG-S @ !
    \ New page becomes slab head
    _VSG-S @  _VSG-V @ V.ISLAB !
    \ Init free-list within the new page
    _VSG-S @ _VSG-V @ _VFS-SLAB-INIT
    TRUE ;

VARIABLE _VDA-V

: _VFS-DENTRY-ALLOC  ( vfs -- dentry | 0 )
    DUP _VDA-V !
    DUP V.IFREE @
    DUP 0= IF
        DROP DUP _VFS-SLAB-GROW 0= IF DROP 0 EXIT THEN
        DUP V.IFREE @
        DUP 0= IF NIP EXIT THEN
    THEN                         ( vfs dentry )
    DUP @ ROT V.IFREE !
    DUP _VFS-ZERO-INODE
    _VDA-V @ OVER D.OWNER !
    ;

VARIABLE _VVG-V
VARIABLE _VVG-S

\ _VFS-VSLAB-GROW ( vfs -- flag )
\   Take a vnode page from the heap and put its slots on the free list.
\   A free vnode is zero but for its link, as a released one is.
: _VFS-VSLAB-GROW  ( vfs -- flag )
    _VVG-V !
    _VFS-VSLAB-SIZE _VVG-V @ _VFS-PAGE-NEW DUP 0= IF EXIT THEN _VVG-S !
    _VVG-S @ _VFS-VSLAB-SIZE 0 FILL
    _VVG-V @ V.VSLAB @ _VVG-S @ !  _VVG-S @ _VVG-V @ V.VSLAB !
    _VFS-VSLAB-SLOTS 0 DO
        _VVG-S @ 8 + I VFS-VNODE-SIZE * +
        _VVG-V @ V.VFREE @ OVER VN.NEXT !  _VVG-V @ V.VFREE !
    LOOP TRUE ;

VARIABLE _VVA-TY
VARIABLE _VVA-V
VARIABLE _VVA-VN

: _VFS-VNODE-ALLOC  ( type vfs -- vnode | 0 )
    _VVA-V ! _VVA-TY !
    _VVA-V @ V.VFREE @ 0= IF
        _VVA-V @ _VFS-VSLAB-GROW 0= IF 0 EXIT THEN
    THEN
    _VVA-V @ V.VFREE @ DUP VN.NEXT @ _VVA-V @ V.VFREE !
    DUP _VVA-VN ! VFS-VNODE-SIZE 0 FILL
    _VVA-TY @ _VVA-VN @ VN.TYPE !
    1 _VVA-VN @ VN.NLINK !
    1 _VVA-VN @ VN.DREFS !
    _VVA-V @ V.VCOUNT DUP @ 1+ SWAP !
    _VVA-VN @ ;

VARIABLE _VIA-TY
VARIABLE _VIA-V
VARIABLE _VIA-D

: _VFS-INODE-ALLOC  ( type vfs -- inode | 0 )
    _VIA-V ! _VIA-TY !
    _VIA-V @ _VFS-DENTRY-ALLOC DUP 0= IF EXIT THEN _VIA-D !
    _VIA-TY @ _VIA-V @ _VFS-VNODE-ALLOC DUP 0= IF
        _VIA-D @ _VFS-ZERO-INODE
        _VIA-V @ V.IFREE @ _VIA-D @ !
        _VIA-D @ _VIA-V @ V.IFREE !
        0 EXIT
    THEN
    _VIA-D @ D.VNODE !
    _VIA-D @ ;

VARIABLE _VFR-VN
VARIABLE _VFR-V

: _VFS-VNODE-MAYBE-FREE  ( vnode vfs -- )
    _VFR-V ! _VFR-VN !
    \ NLINK is persistent filesystem metadata, not a cache reference.  An
    \ evicted vnode with no dentries or opens must be reclaimable even while
    \ its on-disk link count remains nonzero.
    _VFR-VN @ VN.OPEN-REFS @ 0<>
    _VFR-VN @ VN.DREFS @ 0<> OR IF EXIT THEN
    _VFR-VN @ _VFR-V @ _VFS-VNODE-UNFILE
    VFS-VNODE-SIZE _VFR-VN @ SWAP 0 FILL
    _VFR-V @ V.VFREE @ _VFR-VN @ VN.NEXT !
    _VFR-VN @ _VFR-V @ V.VFREE !
    _VFR-V @ V.VCOUNT DUP @ 1- SWAP ! ;

VARIABLE _VDF-D
VARIABLE _VDF-V
VARIABLE _VDF-DROP-LINK
VARIABLE _VDF-VN

: _VFS-DENTRY-RELEASE  ( dentry drop-link? vfs -- )
    _VDF-V ! _VDF-DROP-LINK ! _VDF-D !
    _VDF-D @ D.VNODE @ _VDF-VN !
    _VDF-D @ D.NAME @ _VDF-V @ _VFS-STR-RELEASE
    _VDF-DROP-LINK @ IF -1 _VDF-VN @ VN.NLINK +! THEN
    -1 _VDF-VN @ VN.DREFS +!
    _VDF-D @ _VFS-ZERO-INODE
    _VDF-V @ V.IFREE @ _VDF-D @ !
    _VDF-D @ _VDF-V @ V.IFREE !
    _VDF-VN @ _VDF-V @ _VFS-VNODE-MAYBE-FREE ;

: _VFS-INODE-FREE  ( inode vfs -- )
    >R TRUE R> _VFS-DENTRY-RELEASE ;

: _VFS-INODE-EVICT  ( inode vfs -- )
    >R FALSE R> _VFS-DENTRY-RELEASE ;

\ =====================================================================
\  Giving cache pages back
\ =====================================================================
\
\  After an eviction pass the cache gives back to the heap each dentry
\  page that holds no dentry, each vnode page that holds no vnode, and
\  each name chunk but the newest that holds no name, and links what is
\  free in the pages left into the free lists again.  A dentry is free
\  when it has no owner, a vnode when no dentry or open file holds it and
\  it has no type, and a name when nothing refers to it: the same tests
\  that put them on the free lists, so an entry an operation is building
\  is never taken for a free one.

VARIABLE _VGB-V
VARIABLE _VGB-P
VARIABLE _VGB-PREV
VARIABLE _VGB-N

: _VFS-SLAB-LIVE?  ( page -- flag )
    8 + _VFS-SLAB-SLOTS 0 DO
        DUP I VFS-INODE-SIZE * + D.OWNER @ IF DROP TRUE UNLOOP EXIT THEN
    LOOP DROP FALSE ;

: _VFS-VNODE-FREE?  ( vnode -- flag )
    DUP VN.DREFS @ OVER VN.OPEN-REFS @ OR SWAP VN.TYPE @ OR 0= ;

: _VFS-VSLAB-LIVE?  ( page -- flag )
    8 + _VFS-VSLAB-SLOTS 0 DO
        DUP I VFS-VNODE-SIZE * + _VFS-VNODE-FREE? 0= IF
            DROP TRUE UNLOOP EXIT
        THEN
    LOOP DROP FALSE ;

\ _VFS-PAGE-HOLDS? ( address length first-cell bytes -- flag )
\   Whether ADDRESS and LENGTH lie inside the slots of one page of the
\   chain FIRST-CELL heads, each page BYTES long with its link first.  A
\   caller about to read through a pointer it was handed proves with this
\   that the pointer names the cache's own memory: the cache keeps its
\   entries in heap pages, outside the instance's arena.
: _VFS-PAGE-HOLDS?  ( address length first-cell bytes -- flag )
    >R @ >R
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP R> R> 2DROP FALSE EXIT THEN
    R>                                    ( address length page ; R: bytes )
    BEGIN DUP WHILE
        2 PICK OVER 8 + U< 0= IF
            2 PICK 2 PICK + OVER R@ + U> 0= IF
                DROP 2DROP R> DROP TRUE EXIT
            THEN
        THEN
        @
    REPEAT
    DROP 2DROP R> DROP FALSE ;

\ _VFS-HOLDS-DENTRY? ( dentry vfs -- flag )   In one of VFS's dentry pages.
: _VFS-HOLDS-DENTRY?  ( dentry vfs -- flag )
    >R VFS-INODE-SIZE R> V.ISLAB _VFS-SLAB-SIZE _VFS-PAGE-HOLDS? ;

\ _VFS-HOLDS-VNODE? ( vnode vfs -- flag )   In one of VFS's vnode pages.
: _VFS-HOLDS-VNODE?  ( vnode vfs -- flag )
    >R VFS-VNODE-SIZE R> V.VSLAB _VFS-VSLAB-SIZE _VFS-PAGE-HOLDS? ;

\ _VFS-PAGES-GIVE-BACK ( first-cell bytes live-xt vfs -- freed? )
\   Unlink and free each page of the chain whose first page FIRST-CELL
\   names that LIVE-XT ( page -- flag ) finds empty.  TRUE when any went.
VARIABLE _VGB-BYTES
VARIABLE _VGB-XT
: _VFS-PAGES-GIVE-BACK  ( first-cell bytes live-xt vfs -- freed? )
    _VGB-V ! _VGB-XT ! _VGB-BYTES !  DUP _VGB-PREV !
    0 _VGB-N !
    @ BEGIN ?DUP WHILE
        DUP _VGB-P !
        DUP _VGB-XT @ EXECUTE IF
            _VGB-PREV !  _VGB-P @ @
        ELSE
            @ _VGB-PREV @ !
            _VGB-P @ _VGB-BYTES @ _VGB-V @ _VFS-PAGE-FREE
            -1 _VGB-N !
            _VGB-PREV @ @
        THEN
    REPEAT
    _VGB-N @ ;

\ Link the free dentries of the pages left into the free list again.
: _VFS-SLAB-RELINK  ( vfs -- )
    DUP _VGB-V !  0 SWAP V.IFREE !
    _VGB-V @ V.ISLAB @
    BEGIN ?DUP WHILE
        DUP 8 + _VFS-SLAB-SLOTS 0 DO
            DUP I VFS-INODE-SIZE * + DUP D.OWNER @ 0= IF
                _VGB-V @ V.IFREE @ OVER !  _VGB-V @ V.IFREE !
            ELSE DROP THEN
        LOOP DROP
        @
    REPEAT ;

\ Link the free vnodes of the pages left into the free list again.
: _VFS-VSLAB-RELINK  ( vfs -- )
    DUP _VGB-V !  0 SWAP V.VFREE !
    _VGB-V @ V.VSLAB @
    BEGIN ?DUP WHILE
        DUP 8 + _VFS-VSLAB-SLOTS 0 DO
            DUP I VFS-VNODE-SIZE * + DUP _VFS-VNODE-FREE? IF
                _VGB-V @ V.VFREE @ OVER VN.NEXT !  _VGB-V @ V.VFREE !
            ELSE DROP THEN
        LOOP DROP
        @
    REPEAT ;

\ _VFS-CACHE-GIVE-BACK ( vfs -- )
\   Give back the pages an eviction pass emptied.  Only core 0 frees, as
\   only core 0 allocates.
: _VFS-CACHE-GIVE-BACK  ( vfs -- )
    COREID IF DROP EXIT THEN
    >R
    R@ V.ISLAB _VFS-SLAB-SIZE ['] _VFS-SLAB-LIVE? R@ _VFS-PAGES-GIVE-BACK
        IF R@ _VFS-SLAB-RELINK THEN
    R@ V.VSLAB _VFS-VSLAB-SIZE ['] _VFS-VSLAB-LIVE? R@ _VFS-PAGES-GIVE-BACK
        IF R@ _VFS-VSLAB-RELINK THEN
    R> _VFS-STR-GIVE-BACK ;

\  An operation that takes a new entry and then refuses gives back, with
\  the entry, each dentry or vnode page its allocation added, so the
\  refusal leaves those pages and their free lists as it found them.
\  The operation notes the first page of each chain before it allocates
\  (_VFS-SLAB-MARK) and hands the note back when it refuses
\  (_VFS-SLAB-UNGROW).  A page in front of the noted one that holds
\  nothing leaves its chain, its slots leave the free list, and it goes
\  back to the heap.  A name chunk or index segment the operation added
\  stays, as after any removal: the pool keeps its newest chunk, and an
\  index keeps the buckets it split.

VARIABLE _VFSP-LO
VARIABLE _VFSP-HI

\ _VFS-FREE-SPLICE ( lo hi free-cell -- )
\   Take off the free list that FREE-CELL heads each entry from LO up to,
\   not including, HI.  A free dentry or vnode keeps its free-list link
\   in its first cell.
: _VFS-FREE-SPLICE  ( lo hi free-cell -- )
    ROT _VFSP-LO !  SWAP _VFSP-HI !
    BEGIN DUP @ ?DUP WHILE                  ( cell entry )
        DUP _VFSP-LO @ _VFSP-HI @ WITHIN IF
            @ OVER !
        ELSE
            NIP
        THEN
    REPEAT DROP ;

VARIABLE _VUG-MARK
VARIABLE _VUG-CELL
VARIABLE _VUG-FREE
VARIABLE _VUG-BYTES
VARIABLE _VUG-XT
VARIABLE _VUG-V

\ _VFS-CHAIN-UNGROW ( mark first-cell free-cell bytes live-xt vfs -- )
\   Give back each page in front of MARK on the chain FIRST-CELL heads
\   that LIVE-XT ( page -- flag ) finds empty, its slots first taken off
\   the free list FREE-CELL heads.
: _VFS-CHAIN-UNGROW  ( mark first-cell free-cell bytes live-xt vfs -- )
    _VUG-V ! _VUG-XT ! _VUG-BYTES ! _VUG-FREE ! _VUG-CELL ! _VUG-MARK !
    BEGIN
        _VUG-CELL @ @ DUP _VUG-MARK @ <> OVER 0<> AND
    WHILE                                   ( page )
        DUP _VUG-XT @ EXECUTE IF
            _VUG-CELL !
        ELSE
            DUP DUP _VUG-BYTES @ + _VUG-FREE @ _VFS-FREE-SPLICE
            DUP @ _VUG-CELL @ !
            _VUG-BYTES @ _VUG-V @ _VFS-PAGE-FREE
        THEN
    REPEAT DROP ;

\ _VFS-SLAB-MARK ( vfs -- imark vmark )
\   The first dentry and vnode pages, noted before an operation takes an
\   entry.
: _VFS-SLAB-MARK  ( vfs -- imark vmark )
    DUP V.ISLAB @ SWAP V.VSLAB @ ;

\ _VFS-SLAB-UNGROW ( imark vmark vfs -- )
\   Give back the empty dentry and vnode pages added since _VFS-SLAB-MARK
\   noted IMARK and VMARK.  Only core 0 frees, as only core 0 allocates.
: _VFS-SLAB-UNGROW  ( imark vmark vfs -- )
    COREID IF DROP 2DROP EXIT THEN
    >R
    R@ V.VSLAB R@ V.VFREE _VFS-VSLAB-SIZE ['] _VFS-VSLAB-LIVE? R@
    _VFS-CHAIN-UNGROW
    R@ V.ISLAB R@ V.IFREE _VFS-SLAB-SIZE ['] _VFS-SLAB-LIVE? R>
    _VFS-CHAIN-UNGROW ;

VARIABLE _VCRL-V

\ _VFS-CACHE-RELEASE ( vfs -- )
\   Give every page of the cache back to the heap: the dentry and vnode
\   pages, the name chunks, and the index buckets with their directories.
\   What is left of the instance lies in its arena.  Another core leaves
\   the pages where they are, as it cannot free them.
: _VFS-CACHE-RELEASE  ( vfs -- )
    COREID IF DROP EXIT THEN
    _VCRL-V !
    _VCRL-V @ V.ISLAB @ BEGIN ?DUP WHILE
        DUP @ SWAP _VFS-SLAB-SIZE _VCRL-V @ _VFS-PAGE-FREE
    REPEAT  0 _VCRL-V @ V.ISLAB !  0 _VCRL-V @ V.IFREE !
    _VCRL-V @ V.VSLAB @ BEGIN ?DUP WHILE
        DUP @ SWAP _VFS-VSLAB-SIZE _VCRL-V @ _VFS-PAGE-FREE
    REPEAT  0 _VCRL-V @ V.VSLAB !  0 _VCRL-V @ V.VFREE !
    _VCRL-V @ V.STR-POOL @ ?DUP IF
        DUP @ BEGIN ?DUP WHILE
            DUP @ SWAP DUP 8 + @ _VCRL-V @ _VFS-PAGE-FREE
        REPEAT
        _VFS-STR-POOL-SIZE 0 FILL
        0 _VCRL-V @ V.STR-PTR !  0 _VCRL-V @ V.STR-END !
    THEN
    _VCRL-V @ V.INDEX @ ?DUP IF
        DUP _VCRL-V @ _VFS-IX-RELEASE
        _VFS-IX-SIZE + _VCRL-V @ _VFS-IX-RELEASE
    THEN ;

\ =====================================================================
\  FD Alloc / Free
\ =====================================================================

: _VFS-FD-ALLOC  ( vfs -- fd | 0 )
    DUP V.FDFREE @
    DUP 0= IF  NIP EXIT  THEN    \ pool exhausted
    DUP FD.FREE @  ROT V.FDFREE !  \ pop free-list
    DUP _VFS-ZERO-FD ;

: _VFS-FD-FREE  ( fd vfs -- )
    >R
    DUP _VFS-ZERO-FD
    R@ V.FDFREE @  OVER FD.FREE !  \ fd.free = old head
    R> V.FDFREE !                   \ head = fd
    ;

\ =====================================================================
\  Ramdisk binding — ABI 1
\ =====================================================================
\
\  The ramdisk binding stores file content in binding-data cell 0
\  as a pointer to an arena-allocated buffer, and cell 1 as the
\  allocated capacity.  Reads/writes copy bytes from/to that buffer.
\
\  This binding is selected explicitly with VFS-RAM-BINDING.

: _VFS-RAM-MOUNT     ( vfs -- ior )         DROP 0 ;
: _VFS-RAM-UNMOUNT   ( flags vfs -- ior )   2DROP 0 ;
: _VFS-RAM-OPEN      ( inode vfs -- cookie ior )  2DROP 0 0 ;
: _VFS-RAM-RELEASE   ( cookie inode vfs -- ior )  2DROP DROP 0 ;

\ VFS-TRUNCATE publishes the requested logical size before dispatching to
\ a binding.  The RAM binding uses the saved old size to preserve/zero the
\ right byte ranges transactionally.  The public operation below owns these
\ variables; the VFS guard makes the one active truncate visible here.
VARIABLE _VTR-FD
VARIABLE _VTR-SIZE
VARIABLE _VTR-OLD-SIZE
VARIABLE _VTR-OLD-SIZE-HI
VARIABLE _VTR-VN
VARIABLE _VTR-SCAN-FD

\ RAM binding-data is an allocation pair, never a logical-length pair.
\   IN.BDATA @       backing buffer (0 only when capacity is 0)
\   IN.BDATA 8 + @   allocated capacity in bytes
\ Arena allocations are eight-byte aligned, so rejecting a larger request
\ before the allocator's internal `7 +` also closes integer wraparound.
0x7FFFFFFFFFFFFFF8 CONSTANT _VFS-RAM-CAP-MAX
4096 CONSTANT _VFS-RAM-CAP-MIN

VARIABLE _VRB-PTR
VARIABLE _VRB-CAP
VARIABLE _VRB-VS
VARIABLE _VRB-BASE
VARIABLE _VRB-END
VARIABLE _VRB-BUF-END

: _VFS-RAM-SPAN?  ( address length -- flag )
    DUP 0<> IF OVER 0= IF 2DROP FALSE EXIT THEN THEN
    MSPAN-NONWRAPPING? ;

: _VFS-RAM-BUFFER?  ( pointer capacity vfs -- flag )
    _VRB-VS ! _VRB-CAP ! _VRB-PTR !
    _VRB-CAP @ 0< IF FALSE EXIT THEN
    _VRB-PTR @ 0= IF _VRB-CAP @ 0= EXIT THEN
    _VRB-CAP @ 0= IF FALSE EXIT THEN
    _VRB-PTR @ _VRB-CAP @ _VFS-RAM-SPAN? 0= IF FALSE EXIT THEN
    _VRB-VS @ V.ARENA @ A.BASE @ DUP 0= IF DROP FALSE EXIT THEN
    _VRB-BASE !
    _VRB-VS @ V.ARENA @ A.SIZE @ DUP 0< IF DROP FALSE EXIT THEN
    _VRB-BASE @ + DUP _VRB-BASE @ U< IF DROP FALSE EXIT THEN
    _VRB-END !
    _VRB-PTR @ _VRB-BASE @ U< IF FALSE EXIT THEN
    _VRB-PTR @ _VRB-CAP @ + _VRB-BUF-END !
    _VRB-BUF-END @ _VRB-END @ U> 0= ;

VARIABLE _VRG-REQUIRED
VARIABLE _VRG-PRESERVE
VARIABLE _VRG-IN
VARIABLE _VRG-VS
VARIABLE _VRG-PTR
VARIABLE _VRG-CAP
VARIABLE _VRG-NEW

: _VFS-RAM-NEXT-CAP  ( required current -- capacity|0 )
    _VRG-CAP ! _VRG-REQUIRED !
    _VRG-REQUIRED @ DUP 0< SWAP _VFS-RAM-CAP-MAX > OR IF 0 EXIT THEN
    _VRG-CAP @ DUP 0< SWAP _VFS-RAM-CAP-MAX > OR IF 0 EXIT THEN
    _VRG-CAP @ 0= IF
        _VFS-RAM-CAP-MIN
    ELSE
        _VRG-CAP @ _VFS-RAM-CAP-MAX 2/ > IF
            _VRG-REQUIRED @
        ELSE
            _VRG-CAP @ 2*
        THEN
    THEN
    _VRG-REQUIRED @ MAX
    DUP _VFS-RAM-CAP-MAX > IF DROP 0 EXIT THEN
    7 + -8 AND ;

\ Ensure a RAM inode has `required` bytes of backing capacity.  Growth is
\ copy-on-grow within the bump arena: the old allocation remains authoritative
\ until a fully zeroed replacement has preserved all live bytes.  Failed
\ allocation therefore changes neither pointer nor capacity nor content.
: _VFS-RAM-ENSURE  ( required preserve-u inode vfs -- ior )
    _VRG-VS ! _VRG-IN ! _VRG-PRESERVE ! _VRG-REQUIRED !
    _VRG-REQUIRED @ 0< _VRG-PRESERVE @ 0< OR IF -1 EXIT THEN
    _VRG-IN @ IN.BDATA @ _VRG-PTR !
    _VRG-IN @ IN.BDATA 8 + @ _VRG-CAP !
    _VRG-PTR @ _VRG-CAP @ _VRG-VS @ _VFS-RAM-BUFFER? 0= IF -1 EXIT THEN
    _VRG-PRESERVE @ _VRG-CAP @ > IF -1 EXIT THEN
    _VRG-REQUIRED @ _VRG-CAP @ <= IF 0 EXIT THEN
    _VRG-REQUIRED @ _VRG-CAP @ _VFS-RAM-NEXT-CAP
    DUP 0= IF DROP -1 EXIT THEN _VRG-NEW !
    _VRG-VS @ V.ARENA @ _VRG-NEW @ ARENA-ALLOT?
    IF DROP -1 EXIT THEN
    DUP _VRG-NEW @ 0 FILL
    _VRG-PTR @ ?DUP IF
        OVER _VRG-PRESERVE @ MOVE
    THEN
    DUP _VRG-IN @ IN.BDATA !
    _VRG-NEW @ _VRG-IN @ IN.BDATA 8 + !
    DROP 0 ;

\ Ramdisk READ — copy from arena buffer to user buffer.
VARIABLE _VRR-BUF
VARIABLE _VRR-LEN
VARIABLE _VRR-OFF
VARIABLE _VRR-IN

: _VFS-RAM-READ  ( buf len off inode vfs -- actual )
    _VRB-VS ! _VRR-IN ! _VRR-OFF ! _VRR-LEN ! _VRR-BUF !
    _VRR-LEN @ 0< _VRR-OFF @ 0< OR IF 0 EXIT THEN
    _VRR-LEN @ 0= IF 0 EXIT THEN
    _VRR-BUF @ _VRR-LEN @ _VFS-RAM-SPAN? 0= IF 0 EXIT THEN
    _VRR-IN @ IN.SIZE-LO @ DUP 0< IF DROP 0 EXIT THEN
    _VRR-IN @ IN.BDATA 8 + @ > IF 0 EXIT THEN
    _VRR-IN @ IN.BDATA @ _VRR-IN @ IN.BDATA 8 + @
        _VRB-VS @ _VFS-RAM-BUFFER? 0= IF 0 EXIT THEN
    _VRR-OFF @ _VRR-IN @ IN.SIZE-LO @ >= IF 0 EXIT THEN
    _VRR-IN @ IN.SIZE-LO @ _VRR-OFF @ - _VRR-LEN @ MIN _VRR-LEN !
    _VRR-IN @ IN.BDATA @ DUP 0= IF DROP 0 EXIT THEN
    _VRR-OFF @ + _VRR-BUF @ _VRR-LEN @ MOVE
    _VRR-LEN @ ;

\ Ramdisk WRITE — copy from user buffer to arena buffer.
VARIABLE _VRW-BUF
VARIABLE _VRW-LEN
VARIABLE _VRW-OFF
VARIABLE _VRW-IN
VARIABLE _VRW-VS
VARIABLE _VRW-END
VARIABLE _VRW-OLD-SIZE

: _VFS-RAM-WRITE  ( buf len off inode vfs -- actual )
    _VRW-VS ! _VRW-IN ! _VRW-OFF ! _VRW-LEN ! _VRW-BUF !
    _VRW-LEN @ 0< _VRW-OFF @ 0< OR IF 0 EXIT THEN
    _VRW-LEN @ 0= IF 0 EXIT THEN
    _VRW-BUF @ _VRW-LEN @ _VFS-RAM-SPAN? 0= IF 0 EXIT THEN
    _VRW-OFF @ _VRW-LEN @ + DUP _VRW-END !
    _VRW-OFF @ U< IF 0 EXIT THEN
    _VRW-IN @ IN.SIZE-LO @ DUP _VRW-OLD-SIZE !
    DUP 0< IF DROP 0 EXIT THEN
    _VRW-IN @ IN.BDATA 8 + @ > IF 0 EXIT THEN
    _VRW-IN @ IN.BDATA @ _VRW-IN @ IN.BDATA 8 + @
        _VRW-VS @ _VFS-RAM-BUFFER? 0= IF 0 EXIT THEN
    _VRW-END @ _VRW-OLD-SIZE @ _VRW-IN @ _VRW-VS @ _VFS-RAM-ENSURE
    IF 0 EXIT THEN
    \ The zero-tail invariant makes ordinary contiguous extension safe;
    \ explicitly clear a sparse gap because shrink/regrow may reuse capacity.
    _VRW-OFF @ _VRW-OLD-SIZE @ > IF
        _VRW-IN @ IN.BDATA @ _VRW-OLD-SIZE @ +
        _VRW-OFF @ _VRW-OLD-SIZE @ - 0 FILL
    THEN
    _VRW-BUF @ _VRW-IN @ IN.BDATA @ _VRW-OFF @ + _VRW-LEN @ MOVE
    _VRW-LEN @ ;

' _VFS-RAM-READ CONSTANT _VFS-RAM-READ-RAW
' _VFS-RAM-WRITE CONSTANT _VFS-RAM-WRITE-RAW

: _VFS-RAM-READ  ( buf len off inode vfs -- actual ior )
    _VFS-RAM-READ-RAW EXECUTE 0 ;

VARIABLE _VRWC-LEN
: _VFS-RAM-WRITE  ( buf len off inode vfs -- actual ior )
    3 PICK _VRWC-LEN !
    _VFS-RAM-WRITE-RAW EXECUTE
    DUP 0= _VRWC-LEN @ 0> AND IF VFS-E-NOMEM ELSE 0 THEN ;

: _VFS-RAM-READDIR   ( inode vfs -- ior )  2DROP 0 ;
: _VFS-RAM-SYNCFS    ( vfs -- ior )        DROP 0 ;
: _VFS-RAM-FSYNC     ( inode vfs -- ior )  2DROP 0 ;
: _VFS-RAM-GETATTR   ( inode vfs -- ior )  2DROP 0 ;

VARIABLE _VRCI-IN
VARIABLE _VRCI-V
: _VFS-RAM-CREATE    ( inode vfs -- ior )
    _VRCI-V ! _VRCI-IN !
    _VRCI-IN @ IN.BID @ 0= IF
        _VRCI-V @ V.NEXT-BID @ DUP _VRCI-IN @ IN.BID !
        1+ _VRCI-V @ V.NEXT-BID !
    THEN
    VFS-IF-PINNED _VRCI-IN @ IN.FLAGS DUP @ ROT OR SWAP !
    0 ;

: _VFS-RAM-UNLINK    ( inode vfs -- ior )  2DROP 0 ;
: _VFS-RAM-RENAME    ( new-a new-u inode new-parent victim flags vfs -- ior )
    2DROP 2DROP 2DROP DROP 0 ;
: _VFS-RAM-LINK      ( new-dentry target vfs -- ior )
    2DROP DROP 0 ;

VARIABLE _VRT-IN
VARIABLE _VRT-VS
VARIABLE _VRT-NEW-SIZE
VARIABLE _VRT-KEEP

: _VFS-RAM-TRUNCATE  ( inode vfs -- ior )
    _VRT-VS ! _VRT-IN !
    _VRT-IN @ IN.SIZE-LO @ _VRT-NEW-SIZE !
    _VRT-NEW-SIZE @ 0< _VTR-OLD-SIZE @ 0< OR IF -1 EXIT THEN
    _VRT-IN @ IN.BDATA @ _VRT-IN @ IN.BDATA 8 + @
        _VRT-VS @ _VFS-RAM-BUFFER? 0= IF -1 EXIT THEN
    _VTR-OLD-SIZE @ _VRT-IN @ IN.BDATA 8 + @ > IF -1 EXIT THEN
    _VRT-NEW-SIZE @ _VTR-OLD-SIZE @ MIN _VRT-KEEP !
    _VRT-NEW-SIZE @ _VRT-KEEP @ _VRT-IN @ _VRT-VS @ _VFS-RAM-ENSURE
    IF -1 EXIT THEN
    _VRT-IN @ IN.BDATA @ ?DUP IF
        _VRT-NEW-SIZE @ +
        _VRT-IN @ IN.BDATA 8 + @ _VRT-NEW-SIZE @ - 0 FILL
    THEN
    0 ;

' _VFS-RAM-TRUNCATE CONSTANT _VFS-RAM-TRUNCATE-RAW
: _VFS-RAM-TRUNCATE  ( inode vfs -- ior )
    _VFS-RAM-TRUNCATE-RAW EXECUTE IF VFS-E-NOMEM ELSE 0 THEN ;

VFS-CAP-MOUNT VFS-CAP-UNMOUNT OR
VFS-CAP-READDIR OR VFS-CAP-OPEN OR VFS-CAP-RELEASE OR
VFS-CAP-READ OR VFS-CAP-WRITE OR VFS-CAP-CREATE OR VFS-CAP-MKDIR OR
VFS-CAP-UNLINK OR VFS-CAP-RMDIR OR VFS-CAP-RENAME OR
VFS-CAP-TRUNCATE OR VFS-CAP-GETATTR OR VFS-CAP-LINK OR
VFS-CAP-SYNCFS OR VFS-CAP-FSYNC OR VFS-CAP-ATOMIC-RENAME OR
VFS-CAP-CROSSDIR-RENAME OR VFS-CAP-RENAME-REPLACE OR
VFS-CAP-STABLE-HANDLES OR CONSTANT VFS-RAM-CAPS

CREATE VFS-RAM-OPS  VFS-OPS-SIZE ALLOT
VFS-RAM-OPS VFS-OPS-SIZE 0 FILL
' _VFS-RAM-MOUNT     VFS-RAM-OPS VFS-OP-MOUNT    CELLS + !
' _VFS-RAM-UNMOUNT   VFS-RAM-OPS VFS-OP-UNMOUNT  CELLS + !
' _VFS-RAM-READDIR   VFS-RAM-OPS VFS-OP-READDIR  CELLS + !
' _VFS-RAM-OPEN      VFS-RAM-OPS VFS-OP-OPEN     CELLS + !
' _VFS-RAM-RELEASE   VFS-RAM-OPS VFS-OP-RELEASE  CELLS + !
' _VFS-RAM-READ      VFS-RAM-OPS VFS-OP-READ     CELLS + !
' _VFS-RAM-WRITE     VFS-RAM-OPS VFS-OP-WRITE    CELLS + !
' _VFS-RAM-CREATE    VFS-RAM-OPS VFS-OP-CREATE   CELLS + !
' _VFS-RAM-CREATE    VFS-RAM-OPS VFS-OP-MKDIR    CELLS + !
' _VFS-RAM-UNLINK    VFS-RAM-OPS VFS-OP-UNLINK   CELLS + !
' _VFS-RAM-UNLINK    VFS-RAM-OPS VFS-OP-RMDIR    CELLS + !
' _VFS-RAM-RENAME    VFS-RAM-OPS VFS-OP-RENAME   CELLS + !
' _VFS-RAM-TRUNCATE  VFS-RAM-OPS VFS-OP-TRUNCATE CELLS + !
' _VFS-RAM-GETATTR   VFS-RAM-OPS VFS-OP-GETATTR  CELLS + !
' _VFS-RAM-LINK      VFS-RAM-OPS VFS-OP-LINK     CELLS + !
' _VFS-RAM-SYNCFS    VFS-RAM-OPS VFS-OP-SYNCFS   CELLS + !
' _VFS-RAM-FSYNC     VFS-RAM-OPS VFS-OP-FSYNC    CELLS + !

CREATE VFS-RAM-BINDING
VFS-BINDING-MAGIC ,
VFS-BINDING-ABI-MAJOR ,
VFS-BINDING-ABI-MINOR ,
VFS-BINDING-DESC-SIZE ,
VFS-OPS-SIZE ,
VFS-RAM-CAPS ,
VFS-BF-STABLE-IDS ,
VFS-RAM-OPS ,
0 , 0 ,

\ =====================================================================
\  VFS-NEW — Create a new VFS instance
\ =====================================================================
\
\  ( arena binding volume -- vfs ior )
\
\  Allocates from the arena:
\    1. VFS descriptor (VFS-DESC-SIZE bytes)
\    2. FD pool (256 × 64 = 16384 bytes)
\    3. String pool record (_VFS-STR-POOL-SIZE bytes)
\    4. Cache index records
\  and from the heap the first dentry page, each index's directory and
\  first segment, the root's vnode page and the first name chunk; the
\  cache grows from the heap after that, and a RAM binding's file buffers
\  from the arena.  The cache budget starts at _VFS-BUDGET-SHARE of the
\  heap free, at least _VFS-BUDGET-MIN.  A failure gives back what the
\  call took from both.  Creates root directory inode (type VFS-T-DIR,
\  name "/").

VARIABLE _VN-AR
VARIABLE _VN-BINDING
VARIABLE _VN-VOLUME
VARIABLE _VN-VFS
VARIABLE _VN-IOR
VARIABLE _VN-ENTRY-PTR

: _VFS-NEW-ROLLBACK  ( -- vfs ior )
    _VN-VFS @ ?DUP IF _VFS-CACHE-RELEASE THEN
    _VN-ENTRY-PTR @ _VN-AR @ A.PTR !
    0 VFS-E-NOMEM ;

\ _VFS-HEAP-FREE ( -- u )   Bytes the heap has free for ALLOCATE.
: _VFS-HEAP-FREE  ( -- u )  XMEM? IF XMEM-FREE ELSE HEAP-FREE-BYTES THEN ;

\ _VFS-BUDGET! ( bytes vfs -- )   Set the cache budget and the mark it
\   gives, the budget in entries.
: _VFS-BUDGET!  ( bytes vfs -- )
    SWAP 0 MAX 2DUP SWAP V.BUDGET !
    _VFS-ENTRY-BYTES / SWAP V.IHWM ! ;

: VFS-NEW  ( arena binding volume -- vfs ior )
    _VN-VOLUME ! _VN-BINDING ! _VN-AR !
    _VN-BINDING @ VFS-BINDING-VALID? 0= IF
        0 VFS-E-INVALID EXIT
    THEN
    _VN-BINDING @ VB.FLAGS @ VFS-BF-NEEDS-VOLUME AND
    _VN-VOLUME @ 0= AND IF 0 VFS-E-NOVOLUME EXIT THEN
    _VN-VOLUME @ ?DUP IF
        DUP VOL-VALID? 0= IF DROP 0 VFS-E-INVALID EXIT THEN
        VOL-STALE? IF 0 VFS-E-STALE EXIT THEN
    THEN
    VFS-CAP-MOUNT _VN-BINDING @ VB.CAPS @ AND 0= IF
        0 VFS-E-UNSUPPORTED EXIT
    THEN
    VFS-CAP-UNMOUNT _VN-BINDING @ VB.CAPS @ AND 0= IF
        0 VFS-E-UNSUPPORTED EXIT
    THEN
    _VN-AR @ A.PTR @ _VN-ENTRY-PTR !

    \ 1. Allocate descriptor.  It starts zeroed, so a rollback finds no
    \    page it did not take.
    0 _VN-VFS !
    _VN-AR @ VFS-DESC-SIZE ARENA-ALLOT?
    IF DROP _VFS-NEW-ROLLBACK EXIT THEN
    DUP VFS-DESC-SIZE 0 FILL  _VN-VFS !

    \ Store binding, explicit attachment, and arena.
    _VN-BINDING @ _VN-VFS @ V.BINDING !
    _VN-AR @   _VN-VFS @ V.ARENA !
    0          _VN-VFS @ V.FLAGS !
    0          _VN-VFS @ V.BCTX !
    _VN-VOLUME @ _VN-VFS @ V.VOLUME !
    _VN-VOLUME @ ?DUP IF
        DUP VOL.COOKIE _VN-VFS @ V.VOL-COOKIE !
        VOL.MEDIA-GEN _VN-VFS @ V.MEDIA-GEN !
    ELSE
        0 _VN-VFS @ V.VOL-COOKIE !
        0 _VN-VFS @ V.MEDIA-GEN !
    THEN
    0 _VN-VFS @ V.LAST-IOR !
    VFS-L-NEW _VN-VFS @ V.LIFECYCLE !
    0 _VN-VFS @ V.OPEN-COUNT !
    0 _VN-VFS @ V.VFREE !
    0 _VN-VFS @ V.VCOUNT !
    2 _VN-VFS @ V.NEXT-BID !
    _VN-BINDING @ VB.FLAGS @ VFS-BF-READ-ONLY AND IF
        VFS-F-RO _VN-VFS @ V.FLAGS !
    THEN
    _VN-VOLUME @ ?DUP IF
        VOL.FLAGS VOL-F-READONLY AND IF
            VFS-F-RO _VN-VFS @ V.FLAGS DUP @ ROT OR SWAP !
        THEN
    THEN

    \ 2. The first dentry page, from the heap, and the cache budget
    _VFS-SLAB-SIZE _VN-VFS @ _VFS-PAGE-NEW
    DUP 0= IF DROP _VFS-NEW-ROLLBACK EXIT THEN
    _VN-VFS @ V.ISLAB !
    0 _VN-VFS @ V.ISLAB @ !
    0  _VN-VFS @ V.IFREE !
    0  _VN-VFS @ V.ICOUNT !
    _VFS-HEAP-FREE _VFS-BUDGET-SHARE / _VFS-BUDGET-MIN MAX
        _VN-VFS @ _VFS-BUDGET!

    \ Init slab free-list
    _VN-VFS @ V.ISLAB @  _VN-VFS @  _VFS-SLAB-INIT

    \ 3. Allocate FD pool
    _VN-AR @ _VFS-FD-DEFAULT VFS-FD-SIZE * ARENA-ALLOT?
    IF DROP _VFS-NEW-ROLLBACK EXIT THEN
    _VN-VFS @ V.FDPOOL !
    _VFS-FD-DEFAULT  _VN-VFS @ V.FDMAX !
    _VN-VFS @ V.FDPOOL @  _VN-VFS @ V.FDFREE !

    \ Init FD free-list
    _VN-VFS @  _VFS-FD-INIT

    \ 4. String pool record.  Its chunks come from the heap as names
    \    arrive, beginning with the root's.
    _VN-AR @ _VFS-STR-POOL-SIZE ARENA-ALLOT?
    IF DROP _VFS-NEW-ROLLBACK EXIT THEN
    DUP _VFS-STR-POOL-SIZE 0 FILL
    _VN-VFS @ V.STR-POOL !
    0 _VN-VFS @ V.STR-PTR !
    0 _VN-VFS @ V.STR-END !

    \ 5. Cache index: the name and identity indexes' records, each with
    \    its first segment of buckets.
    _VN-AR @ _VFS-IX-SIZE 2* ARENA-ALLOT?
    IF DROP _VFS-NEW-ROLLBACK EXIT THEN
    DUP _VFS-IX-SIZE 2* 0 FILL
    _VN-VFS @ V.INDEX !
    0 D.HNEXT 0 D.HASH _VN-VFS @ _VFS-NAME-INDEX _VN-VFS @ _VFS-IX-INIT
    0= IF _VFS-NEW-ROLLBACK EXIT THEN
    0 VN.NEXT 0 VN.HASH _VN-VFS @ _VFS-VNODE-INDEX _VN-VFS @ _VFS-IX-INIT
    0= IF _VFS-NEW-ROLLBACK EXIT THEN

    \ 6. Create root directory inode
    VFS-T-DIR  _VN-VFS @  _VFS-INODE-ALLOC  ( root-inode )
    DUP 0= IF DROP _VFS-NEW-ROLLBACK EXIT THEN
    DUP  _VN-VFS @ V.ROOT !
    DUP  _VN-VFS @ V.CWD !
    \ Name = "/"
    S" /"  _VN-VFS @  _VFS-STR-ALLOC
    DUP 0= IF
        DROP DROP _VFS-NEW-ROLLBACK EXIT
    THEN
    OVER IN.NAME !
    \ Root has no parent
    0  OVER IN.PARENT !
    1  OVER IN.BID !
    \ Mark children not loaded (binding will populate later)
    VFS-IF-PINNED OVER IN.FLAGS !
    DROP

    \ Increment inode count
    _VN-VFS @ V.ICOUNT @  1+  _VN-VFS @ V.ICOUNT !

    \ Mount only after a complete core descriptor exists.  Failed mount
    \ leaves the returned VFS inspectable but not usable.
    _VN-VFS @ VFS-OP-MOUNT _VN-VFS @ _VFS-XT EXECUTE _VN-IOR !
    _VN-IOR @ IF
        _VN-IOR @ _VN-VFS @ V.LAST-IOR !
        _VN-VFS @ _VN-IOR @ EXIT
    THEN
    VFS-L-MOUNTED _VN-VFS @ V.LIFECYCLE !
    \ The mount has given the root its binding id.
    _VN-VFS @ V.ROOT @ D.VNODE @ _VN-VFS @ _VFS-VNODE-FILE
    _VN-VFS @ 0 ;

\ =====================================================================
\  VFS-DESTROY — Tear down a VFS instance
\ =====================================================================
\
\  ( vfs -- )
\
\  Force-unmounts through the binding, gives the cache's pages back to
\  the heap, then destroys the arena, which reclaims the descriptor, the
\  FDs and a RAM binding's buffers in bulk.

1 CONSTANT VFS-UNMOUNT-F-FORCE

VARIABLE _VUM-FLAGS
VARIABLE _VUM-V

: VFS-UNMOUNT  ( flags vfs -- ior )
    _VUM-V ! _VUM-FLAGS !
    _VUM-V @ V.LIFECYCLE @ VFS-L-UNMOUNTED = IF 0 EXIT THEN
    _VUM-V @ V.LIFECYCLE @ VFS-L-STALE = IF VFS-E-STALE EXIT THEN
    _VUM-V @ V.LIFECYCLE @ VFS-L-MOUNTED <> IF VFS-E-BUSY EXIT THEN
    _VUM-V @ V.OPEN-COUNT @ 0<>
    _VUM-FLAGS @ VFS-UNMOUNT-F-FORCE AND 0= AND IF VFS-E-BUSY EXIT THEN
    \ Never dispatch through a closed, rebound, or generation-drifted volume.
    \ Checked operations latch the same terminal state through _VFS-READY.
    _VUM-V @ _VFS-ATTACHMENT-CURRENT? 0= IF
        VFS-L-STALE _VUM-V @ V.LIFECYCLE !
        VFS-E-STALE _VUM-V @ _VFS-RESULT EXIT
    THEN
    VFS-L-UNMOUNTING _VUM-V @ V.LIFECYCLE !
    _VUM-FLAGS @ _VUM-V @
    VFS-OP-UNMOUNT _VUM-V @ _VFS-XT EXECUTE
    DUP IF
        DUP VFS-IOR-REASON VFS-R-STALE =
        _VUM-V @ V.LIFECYCLE @ VFS-L-STALE = OR IF
            VFS-L-STALE _VUM-V @ V.LIFECYCLE !
        ELSE
            VFS-L-MOUNTED _VUM-V @ V.LIFECYCLE !
        THEN
        _VUM-V @ _VFS-RESULT EXIT
    THEN
    VFS-L-UNMOUNTED _VUM-V @ V.LIFECYCLE !
    _VUM-V @ _VFS-RESULT ;

: VFS-DESTROY  ( vfs -- )
    DUP >R VFS-UNMOUNT-F-FORCE SWAP VFS-UNMOUNT DROP
    R@ _VFS-CACHE-RELEASE
    R> V.ARENA @ ARENA-DESTROY ;

\ =====================================================================
\  Path Resolution
\ =====================================================================
\
\  VFS-RESOLVE ( c-addr u vfs -- inode | 0 )
\
\  Iterative path resolver.  Walks "/"-delimited components from root (if
\  leading "/") or cwd, lazily populates directories, and expands bounded
\  symbolic-link targets.  The checked policy API selects whether the final
\  symbolic link is followed; intermediate links are always followed.

\ -- Forward reference for auto-eviction hook --
\    _VFS-EVICT is defined later; we defer through a variable.
VARIABLE _VFS-EVICT-XT   \ filled once _VFS-EVICT exists
VARIABLE _VFS-READLINK-XT \ filled once VFS-READLINK exists
: _VFS-MAYBE-EVICT  ( vfs -- )
    DUP V.ICOUNT @
    OVER V.IHWM @  > IF
        _VFS-EVICT-XT @ EXECUTE
    ELSE  DROP  THEN ;

\ -- Helper: ensure children are loaded --
: _VFS-ENSURE-CHILDREN?  ( dir-inode vfs -- ior )
    OVER IN.FLAGS @ VFS-IF-CHILDREN AND IF 2DROP 0 EXIT THEN
    DUP _VFS-READY ?DUP IF >R 2DROP R> EXIT THEN
    VFS-OP-READDIR OVER _VFS-HAS-OP? 0= IF
        2DROP VFS-E-UNSUPPORTED EXIT
    THEN
    2DUP VFS-OP-READDIR OVER _VFS-XT EXECUTE
    ?DUP IF >R 2DROP R> EXIT THEN
    DROP IN.FLAGS DUP @ VFS-IF-CHILDREN OR SWAP ! 0 ;

: _VFS-ENSURE-CHILDREN  ( dir-inode vfs -- )
    _VFS-ENSURE-CHILDREN? ?DUP IF THROW THEN ;

\ -- Helper: find child by name in a directory inode --
\    The name index's bucket for the name and directory holds the child,
\    if the directory lists one by that name.
VARIABLE _VFC-A
VARIABLE _VFC-U
VARIABLE _VFC-DIR
VARIABLE _VFC-H

: _VFS-FIND-CHILD  ( c-addr u dir-inode -- child-inode | 0 )
    _VFC-DIR ! _VFC-U ! _VFC-A !
    _VFC-A @ _VFC-U @ _VFC-DIR @ _VFS-NAME-HASH _VFS-IX-FILED OR _VFC-H !
    _VFC-H @ _VFC-DIR @ D.OWNER @ _VFS-NAME-INDEX _VFS-IX-BUCKET @
    BEGIN DUP WHILE
        DUP D.HASH @ _VFC-H @ = IF
            DUP D.PARENT @ _VFC-DIR @ = IF
                _VFC-A @ _VFC-U @ 2 PICK D.NAME @ _VFS-STR-MATCH?
                IF EXIT THEN
            THEN
        THEN
        D.HNEXT @
    REPEAT ;

: _VFS-DENTRY-OWNED?  ( dentry vfs -- flag )
    OVER 0= IF 2DROP FALSE EXIT THEN
    SWAP D.OWNER @ = ;

\ A name is 1 to 255 bytes over a non-null, non-wrapping span, holds no
\ NUL or `/`, and is neither `.` nor `..`.
: _VFS-VALID-NAME?  ( c-addr u -- flag )
    DUP 0= IF 2DROP FALSE EXIT THEN
    DUP 0< IF 2DROP FALSE EXIT THEN
    DUP VFS-NAME-MAX > IF 2DROP FALSE EXIT THEN
    OVER 0= IF 2DROP FALSE EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP FALSE EXIT THEN
    DUP 1 = IF
        OVER C@ [CHAR] . = IF 2DROP FALSE EXIT THEN
    THEN
    DUP 2 = IF
        OVER C@ [CHAR] . =
        2 PICK 1+ C@ [CHAR] . = AND IF 2DROP FALSE EXIT THEN
    THEN
    DUP 0 ?DO
        OVER I + C@ DUP 0= SWAP [CHAR] / = OR IF
            2DROP FALSE UNLOOP EXIT
        THEN
    LOOP
    2DROP TRUE ;

\ -- Child lookup --
\    Path resolution, VFS-LOOKUP and the namespace checks find a named child
\    of a directory the same way.  A cached dentry answers first.  On a
\    miss, a binding with targeted LOOKUP finds that one name and publishes
\    its dentry; a READDIR-only binding loads the complete directory, after
\    which a name the cache still lacks is absent.  An absent name answers
\    0 and an ior whose reason is VFS-R-NOENT.  These steps leave
\    V.LAST-IOR alone; only the public VFS-LOOKUP records its dispatch.
VARIABLE _VUC-A
VARIABLE _VUC-U
VARIABLE _VUC-DIR
VARIABLE _VUC-V
VARIABLE _VUC-D

\ A READDIR-only binding's child: load the complete directory, then find
\ the name among its cached children.
: _VFS-LOADED-CHILD?  ( c-addr u dir vfs -- child ior )
    OVER SWAP _VFS-ENSURE-CHILDREN? ?DUP IF >R 2DROP DROP 0 R> EXIT THEN
    _VFS-FIND-CHILD DUP IF 0 ELSE VFS-E-NOENT THEN ;

\ The binding's answer for a name the cache lacks.  A LOOKUP callback runs
\ only on a ready VFS and a valid name, and its dentry must be a live
\ dentry of this VFS, a child of DIR, holding exactly the name.
: _VFS-UNCACHED-CHILD?  ( c-addr u dir vfs -- child ior )
    VFS-OP-LOOKUP OVER _VFS-HAS-OP? 0= IF _VFS-LOADED-CHILD? EXIT THEN
    _VUC-V ! _VUC-DIR ! _VUC-U ! _VUC-A !
    _VUC-V @ _VFS-READY ?DUP IF 0 SWAP EXIT THEN
    _VUC-A @ _VUC-U @ _VFS-VALID-NAME? 0= IF 0 VFS-E-INVALID EXIT THEN
    _VUC-A @ _VUC-U @ _VUC-DIR @ _VUC-V @
    VFS-OP-LOOKUP _VUC-V @ _VFS-XT EXECUTE
    ?DUP IF NIP 0 SWAP EXIT THEN
    DUP _VUC-D ! 0= IF 0 VFS-E-CORRUPT EXIT THEN
    _VUC-D @ D.VNODE @ 0= IF 0 VFS-E-CORRUPT EXIT THEN
    _VUC-D @ _VUC-V @ _VFS-DENTRY-OWNED? 0= IF 0 VFS-E-XDEV EXIT THEN
    _VUC-D @ IN.PARENT @ _VUC-DIR @ <> IF 0 VFS-E-CORRUPT EXIT THEN
    _VUC-A @ _VUC-U @ _VUC-D @ IN.NAME @ _VFS-STR-MATCH? 0= IF
        0 VFS-E-CORRUPT EXIT
    THEN
    _VUC-D @ 0 ;

: _VFS-CHILD?  ( c-addr u dir vfs -- child ior )
    >R 2 PICK 2 PICK 2 PICK _VFS-FIND-CHILD ?DUP IF
        R> DROP NIP NIP NIP 0 EXIT
    THEN
    R> _VFS-UNCACHED-CHILD? ;

\ Resolution's step: an absent name answers 0, and any other failure
\ throws its ior to the resolver's caller.
: _VFS-RESOLVE-CHILD  ( c-addr u dir vfs -- child | 0 )
    _VFS-CHILD? ?DUP IF
        DUP VFS-IOR-REASON VFS-R-NOENT = IF 2DROP 0 EXIT THEN
        NIP THROW
    THEN ;

\ -- Path-resolution state.  Expansion alternates between two fixed buffers,
\    so a READLINK target can be joined to the unconsumed suffix without
\    overwriting either source.  The public guard serializes this state in
\    guarded builds, matching the rest of the core's temporary variables.
CREATE _VR-PATH-A VFS-PATH-MAX ALLOT
CREATE _VR-PATH-B VFS-PATH-MAX ALLOT
VARIABLE _VR-A       \ original path address
VARIABLE _VR-U       \ original path length
VARIABLE _VR-BUF     \ active expansion buffer
VARIABLE _VR-S       \ scan pointer into active path
VARIABLE _VR-E       \ end of active path
VARIABLE _VR-V       \ vfs
VARIABLE _VR-IN      \ current directory/dentry
VARIABLE _VR-CS      \ component start
VARIABLE _VR-CL      \ component length
VARIABLE _VR-POLICY  \ terminal-link policy
VARIABLE _VR-LINKS   \ followed links in this resolution
VARIABLE _VR-CHILD   \ component lookup result
VARIABLE _VR-NEXT    \ inactive expansion buffer
VARIABLE _VR-REM-U   \ unconsumed suffix length
VARIABLE _VR-TARGET-U
VARIABLE _VR-JOIN-U
VARIABLE _VR-NEW-U
VARIABLE _VR-RL-ACT
VARIABLE _VR-RL-IOR
VARIABLE _VR-IOR     \ checked resolver's structural failure

: _VFS-RESOLVE-TRIM  ( -- )
    BEGIN _VR-E @ _VR-S @ > WHILE
        _VR-E @ 1- C@ [CHAR] / = IF
            -1 _VR-E +!
        ELSE
            EXIT
        THEN
    REPEAT ;

: _VFS-RESOLVE-NEXT-BUFFER  ( -- address )
    _VR-BUF @ _VR-PATH-A = IF _VR-PATH-B ELSE _VR-PATH-A THEN ;

: _VFS-RESOLVE-DOT?  ( -- flag )
    _VR-CL @ 1 = IF _VR-CS @ C@ [CHAR] . = ELSE FALSE THEN ;

: _VFS-RESOLVE-DOTDOT?  ( -- flag )
    _VR-CL @ 2 = IF
        _VR-CS @ C@ [CHAR] . =
        _VR-CS @ 1+ C@ [CHAR] . = AND
    ELSE
        FALSE
    THEN ;

\ Replace the active path with link-target[/]unconsumed-suffix.  Relative
\ targets continue at the link's containing directory (_VR-IN); absolute
\ targets restart from root.  Returning false leaves a structured reason in
\ _VR-IOR.
: _VFS-RESOLVE-FOLLOW?  ( -- flag )
    _VR-LINKS @ VFS-SYMLINK-MAX >= IF
        VFS-E-LOOP _VR-IOR ! FALSE EXIT
    THEN
    1 _VR-LINKS +!
    _VFS-READLINK-XT @ 0= IF
        VFS-E-UNSUPPORTED _VR-IOR ! FALSE EXIT
    THEN

    0 0 _VR-CHILD @ _VR-V @ _VFS-READLINK-XT @ EXECUTE
    _VR-RL-IOR ! _VR-TARGET-U !
    _VR-RL-IOR @ IF
        _VR-RL-IOR @ _VR-IOR ! FALSE EXIT
    THEN
    _VR-TARGET-U @ 0= IF
        VFS-E-NOENT _VR-IOR ! FALSE EXIT
    THEN
    _VR-TARGET-U @ VFS-PATH-MAX > IF
        VFS-E-NAMETOOLONG _VR-IOR ! FALSE EXIT
    THEN

    _VFS-RESOLVE-NEXT-BUFFER DUP _VR-NEXT !
    _VR-TARGET-U @ _VR-CHILD @ _VR-V @
    _VFS-READLINK-XT @ EXECUTE
    _VR-RL-IOR ! _VR-RL-ACT !
    _VR-RL-IOR @ IF
        _VR-RL-IOR @ _VR-IOR ! FALSE EXIT
    THEN
    _VR-RL-ACT @ _VR-TARGET-U @ <> IF
        VFS-E-CORRUPT _VR-IOR ! FALSE EXIT
    THEN

    _VR-E @ _VR-S @ - _VR-REM-U !
    0 _VR-JOIN-U !
    _VR-REM-U @ 0> IF
        _VR-NEXT @ _VR-TARGET-U @ 1- + C@ [CHAR] / <>
        _VR-S @ C@ [CHAR] / <> AND IF
            1 _VR-JOIN-U !
        THEN
    THEN
    _VR-TARGET-U @ _VR-JOIN-U @ + _VR-REM-U @ + DUP _VR-NEW-U !
    VFS-PATH-MAX > IF
        VFS-E-NAMETOOLONG _VR-IOR ! FALSE EXIT
    THEN
    _VR-JOIN-U @ IF
        [CHAR] / _VR-NEXT @ _VR-TARGET-U @ + C!
    THEN
    _VR-REM-U @ IF
        _VR-S @
        _VR-NEXT @ _VR-TARGET-U @ + _VR-JOIN-U @ +
        _VR-REM-U @ MOVE
    THEN

    _VR-NEXT @ C@ [CHAR] / = IF
        _VR-V @ V.ROOT @ _VR-IN !
    THEN
    _VR-NEXT @ DUP _VR-BUF ! DUP _VR-S !
    _VR-NEW-U @ + _VR-E !
    _VFS-RESOLVE-TRIM
    TRUE ;

\ Resolve one ordinary component, following it when it is an intermediate
\ symbolic link or the selected policy follows a terminal symbolic link.
: _VFS-RESOLVE-COMPONENT?  ( -- flag )
    _VR-IN @ IN.TYPE @ VFS-T-DIR <> IF
        VFS-E-NOTDIR _VR-IOR ! FALSE EXIT
    THEN
    _VR-CS @ _VR-CL @ _VR-IN @ _VR-V @ _VFS-RESOLVE-CHILD
    DUP 0= IF DROP FALSE EXIT THEN _VR-CHILD !
    _VR-CHILD @ IN.TYPE @ VFS-T-SYMLINK = IF
        _VR-S @ _VR-E @ <
        _VR-POLICY @ VFS-RP-FOLLOW-FINAL = OR IF
            _VFS-RESOLVE-FOLLOW? EXIT
        THEN
    THEN
    _VR-CHILD @ _VR-IN ! TRUE ;

: _VFS-RESOLVE-POLICY  ( c-addr u policy vfs -- inode | 0 )
    _VR-V ! _VR-POLICY ! _VR-U ! _VR-A !
    0 _VR-IOR ! 0 _VR-LINKS !
    _VR-POLICY @ VFS-RP-FOLLOW-FINAL <
    _VR-POLICY @ VFS-RP-NOFOLLOW-FINAL > OR IF
        VFS-E-INVALID _VR-IOR ! 0 EXIT
    THEN
    _VR-U @ 0< IF VFS-E-INVALID _VR-IOR ! 0 EXIT THEN
    _VR-U @ VFS-PATH-MAX > IF VFS-E-NAMETOOLONG _VR-IOR ! 0 EXIT THEN
    _VR-U @ 0> IF
        _VR-A @ 0= IF VFS-E-INVALID _VR-IOR ! 0 EXIT THEN
        _VR-A @ _VR-U @ MSPAN-NONWRAPPING? 0= IF
            VFS-E-INVALID _VR-IOR ! 0 EXIT
        THEN
    THEN
    _VR-V @ _VFS-MAYBE-EVICT
    _VR-U @ 0= IF _VR-V @ V.CWD @ EXIT THEN

    _VR-A @ _VR-PATH-A _VR-U @ MOVE
    _VR-PATH-A DUP _VR-BUF ! DUP _VR-S !
    _VR-U @ + _VR-E !
    _VR-S @ C@ [CHAR] / = IF
        _VR-V @ V.ROOT @ _VR-IN !
    ELSE
        _VR-V @ V.CWD @ _VR-IN !
    THEN
    _VFS-RESOLVE-TRIM

    BEGIN _VR-S @ _VR-E @ < WHILE
        _VR-S @ _VR-CS !
        0 _VR-CL !
        BEGIN
            _VR-S @ _VR-E @ < IF
                _VR-S @ C@ [CHAR] / <> IF
                    1 _VR-CL +!
                    1 _VR-S +!
                    FALSE
                ELSE
                    TRUE
                THEN
            ELSE
                TRUE
            THEN
        UNTIL
        _VR-S @ _VR-E @ < IF
            _VR-S @ C@ [CHAR] / = IF 1 _VR-S +! THEN
        THEN

        _VR-CL @ IF
            _VFS-RESOLVE-DOT? IF
                \ Dot retains the current directory.
            ELSE
                _VFS-RESOLVE-DOTDOT? IF
                    _VR-IN @ IN.PARENT @
                    DUP 0= IF DROP _VR-V @ V.ROOT @ THEN
                    _VR-IN !
                ELSE
                    _VFS-RESOLVE-COMPONENT? 0= IF 0 EXIT THEN
                THEN
            THEN
        THEN
    REPEAT
    _VR-IN @ ;

: VFS-RESOLVE  ( c-addr u vfs -- inode | 0 )
    >R VFS-RP-FOLLOW-FINAL R> _VFS-RESOLVE-POLICY ;

VARIABLE _VRQ-A
VARIABLE _VRQ-U
VARIABLE _VRQ-POLICY
VARIABLE _VRQ-V
VARIABLE _VRQ-IN

: _VFS-RESOLVE?-BODY  ( -- )
    _VRQ-A @ _VRQ-U @ _VRQ-POLICY @ _VRQ-V @
    _VFS-RESOLVE-POLICY _VRQ-IN ! ;

: VFS-RESOLVE-POLICY?  ( c-addr u policy vfs -- inode ior )
    _VRQ-V ! _VRQ-POLICY ! _VRQ-U ! _VRQ-A !
    _VRQ-POLICY @ VFS-RP-FOLLOW-FINAL <
    _VRQ-POLICY @ VFS-RP-NOFOLLOW-FINAL > OR IF
        0 VFS-E-INVALID EXIT
    THEN
    _VRQ-U @ 0< IF 0 VFS-E-INVALID EXIT THEN
    _VRQ-U @ VFS-PATH-MAX > IF 0 VFS-E-NAMETOOLONG EXIT THEN
    _VRQ-U @ 0> IF
        _VRQ-A @ 0= IF 0 VFS-E-INVALID EXIT THEN
        _VRQ-A @ _VRQ-U @ MSPAN-NONWRAPPING? 0= IF
            0 VFS-E-INVALID EXIT
        THEN
    THEN
    _VRQ-V @ _VFS-READY ?DUP IF 0 SWAP EXIT THEN
    0 _VRQ-IN !
    ['] _VFS-RESOLVE?-BODY CATCH ?DUP IF 0 SWAP EXIT THEN
    _VRQ-IN @ DUP 0= IF
        DROP 0 _VR-IOR @ DUP 0= IF DROP VFS-E-NOENT THEN
    ELSE
        0
    THEN ;

: VFS-RESOLVE?  ( c-addr u vfs -- inode ior )
    >R VFS-RP-FOLLOW-FINAL R> VFS-RESOLVE-POLICY? ;

\ =====================================================================
\  VFS-OPEN / VFS-CLOSE
\ =====================================================================

VARIABLE _VOQ-A
VARIABLE _VOQ-U
VARIABLE _VOQ-FLAGS
VARIABLE _VOQ-V
VARIABLE _VOQ-IN
VARIABLE _VOQ-FD
VARIABLE _VOQ-COOKIE
VARIABLE _VOQ-IOR

: _VFS-OPEN?-CALL  ( -- )
    _VOQ-IN @ _VOQ-V @
    VFS-OP-OPEN _VOQ-V @ _VFS-XT EXECUTE
    _VOQ-IOR ! _VOQ-COOKIE ! ;

: VFS-OPEN?  ( c-addr u flags vfs -- fd ior )
    _VOQ-V ! _VOQ-FLAGS ! _VOQ-U ! _VOQ-A !
    _VOQ-V @ _VFS-READY ?DUP IF 0 SWAP EXIT THEN
    _VOQ-FLAGS @ VFS-FF-READ VFS-FF-WRITE OR VFS-FF-APPEND OR
    INVERT AND IF 0 VFS-E-INVALID EXIT THEN
    _VOQ-FLAGS @ VFS-FF-READ VFS-FF-WRITE OR AND 0= IF
        0 VFS-E-INVALID EXIT
    THEN
    _VOQ-FLAGS @ VFS-FF-WRITE AND IF
        _VOQ-V @ V.FLAGS @ VFS-F-RO AND IF 0 VFS-E-READONLY EXIT THEN
    THEN
    _VOQ-A @ _VOQ-U @ _VOQ-V @ VFS-RESOLVE?
    DUP IF NIP 0 SWAP EXIT THEN DROP _VOQ-IN !
    _VOQ-FLAGS @ VFS-FF-APPEND AND IF
        _VOQ-IN @ IN.SIZE-HI @ 0<> _VOQ-IN @ IN.SIZE-LO @ 0< OR IF
            0 VFS-E-OVERFLOW EXIT
        THEN
    THEN
    VFS-OP-OPEN _VOQ-V @ _VFS-HAS-OP? 0= IF
        0 VFS-E-UNSUPPORTED EXIT
    THEN
    _VOQ-V @ _VFS-FD-ALLOC DUP 0= IF 0 VFS-E-NOMEM EXIT THEN _VOQ-FD !
    0 _VOQ-COOKIE ! 0 _VOQ-IOR !
    ['] _VFS-OPEN?-CALL CATCH ?DUP IF
        _VOQ-FD @ _VOQ-V @ _VFS-FD-FREE
        0 SWAP EXIT
    THEN
    _VOQ-IOR @ ?DUP IF
        _VOQ-FD @ _VOQ-V @ _VFS-FD-FREE
        0 SWAP EXIT
    THEN
    _VOQ-IN @ _VOQ-FD @ FD.INODE !
    _VOQ-FLAGS @ VFS-FF-APPEND AND IF
        _VOQ-IN @ IN.SIZE-LO @
    ELSE
        0
    THEN _VOQ-FD @ FD.CUR-LO !
    0 _VOQ-FD @ FD.CUR-HI !
    _VOQ-FLAGS @ _VOQ-FD @ FD.FLAGS !
    _VOQ-V @ _VOQ-FD @ FD.VFS !
    _VOQ-COOKIE @ _VOQ-FD @ FD.COOKIE !
    _VOQ-V @ V.MEDIA-GEN @ _VOQ-FD @ FD.GEN !
    1 _VOQ-IN @ D.VNODE @ VN.OPEN-REFS +!
    1 _VOQ-V @ V.OPEN-COUNT +!
    _VOQ-FD @ 0 ;

\ VFS-OPEN ( c-addr u vfs -- fd | 0 )
\   Open a file on VFS for reading and writing, or for reading alone when
\   VFS is read-only.  0 when the path names nothing; any other failure
\   throws its ior.
: VFS-OPEN  ( c-addr u vfs -- fd | 0 )
    DUP V.FLAGS @ VFS-F-RO AND IF
        VFS-FF-READ
    ELSE
        VFS-FF-READ VFS-FF-WRITE OR
    THEN SWAP VFS-OPEN?
    DUP 0= IF DROP EXIT THEN
    DUP VFS-IOR-REASON _VFS-R-NOENT = IF 2DROP 0 EXIT THEN
    NIP THROW ;

VARIABLE _VDFQ-D
VARIABLE _VDFQ-V

: _VFS-DENTRY-HAS-FD?  ( dentry vfs -- flag )
    _VDFQ-V ! _VDFQ-D !
    _VDFQ-V @ V.FDPOOL @
    _VDFQ-V @ V.FDMAX @ 0 DO
        DUP I VFS-FD-SIZE * + FD.INODE @ _VDFQ-D @ = IF
            DROP TRUE UNLOOP EXIT
        THEN
    LOOP
    DROP FALSE ;

VARIABLE _VCQ-FD
VARIABLE _VCQ-V
VARIABLE _VCQ-IN
VARIABLE _VCQ-IOR

: _VFS-CLOSE?-CALL  ( -- )
    _VCQ-FD @ FD.COOKIE @ _VCQ-IN @ _VCQ-V @
    VFS-OP-RELEASE _VCQ-V @ _VFS-XT EXECUTE _VCQ-IOR ! ;

: VFS-CLOSE?  ( fd -- ior )
    DUP 0= IF DROP VFS-E-BADF EXIT THEN _VCQ-FD !
    _VCQ-FD @ FD.VFS @ DUP 0= IF DROP VFS-E-BADF EXIT THEN _VCQ-V !
    _VCQ-FD @ FD.INODE @ DUP 0= IF DROP VFS-E-BADF EXIT THEN _VCQ-IN !
    0 _VCQ-IOR !
    VFS-OP-RELEASE _VCQ-V @ _VFS-HAS-OP? IF
        ['] _VFS-CLOSE?-CALL CATCH ?DUP IF _VCQ-IOR ! THEN
    THEN
    -1 _VCQ-IN @ D.VNODE @ VN.OPEN-REFS +!
    -1 _VCQ-V @ V.OPEN-COUNT +!
    _VCQ-FD @ _VCQ-V @ _VFS-FD-FREE
    _VCQ-IN @ D.FLAGS @ VFS-DF-UNLINKED AND IF
        _VCQ-IN @ _VCQ-V @ _VFS-DENTRY-HAS-FD? 0= IF
            _VCQ-IN @ FALSE _VCQ-V @ _VFS-DENTRY-RELEASE
        THEN
    THEN
    _VCQ-IOR @ ;

: VFS-CLOSE  ( fd -- )
    VFS-CLOSE? ?DUP IF THROW THEN ;

\ =====================================================================
\  VFS-READ / VFS-WRITE
\ =====================================================================
\
\  Canonical calls return both progress and a structured ior.  Legal partial
\  progress advances the cursor even when the same call reports an error.

VARIABLE _VRD-FD
VARIABLE _VRD-ACT
VARIABLE _VRD-IOR
VARIABLE _VRD-BUF
VARIABLE _VRD-LEN
VARIABLE _VRD-V

: VFS-READ?  ( buf len fd -- actual ior )
    _VRD-FD ! _VRD-LEN ! _VRD-BUF !
    _VRD-FD @ 0= IF 0 VFS-E-BADF EXIT THEN
    _VRD-FD @ FD.VFS @ DUP 0= IF DROP 0 VFS-E-BADF EXIT THEN _VRD-V !
    _VRD-V @ _VFS-READY ?DUP IF 0 SWAP EXIT THEN
    _VRD-FD @ FD.FLAGS @ VFS-FF-READ AND 0= IF 0 VFS-E-BADF EXIT THEN
    _VRD-FD @ FD.INODE @ IN.TYPE @ VFS-T-DIR = IF 0 VFS-E-ISDIR EXIT THEN
    _VRD-FD @ FD.CUR-HI @ 0<> _VRD-FD @ FD.CUR-LO @ 0< OR IF
        0 VFS-E-OVERFLOW EXIT
    THEN
    _VRD-LEN @ 0< IF 0 VFS-E-INVALID EXIT THEN
    _VRD-LEN @ 0> _VRD-BUF @ 0= AND IF 0 VFS-E-INVALID EXIT THEN
    _VRD-FD @ FD.GEN @ _VRD-V @ V.MEDIA-GEN @ <> IF 0 VFS-E-STALE EXIT THEN
    VFS-OP-READ _VRD-V @ _VFS-HAS-OP? 0= IF 0 VFS-E-UNSUPPORTED EXIT THEN
    _VRD-FD @ FD.CUR-LO @ _VRD-LEN @ +
    DUP 0< IF DROP 0 VFS-E-OVERFLOW EXIT THEN
    _VRD-FD @ FD.CUR-LO @ U< IF 0 VFS-E-OVERFLOW EXIT THEN
    _VRD-BUF @ _VRD-LEN @
    _VRD-FD @ FD.CUR-LO @
    _VRD-FD @ FD.INODE @
    _VRD-V @
    VFS-OP-READ _VRD-V @ _VFS-XT EXECUTE
    _VRD-IOR ! _VRD-ACT !
    _VRD-ACT @ 0< _VRD-ACT @ _VRD-LEN @ > OR IF
        0 VFS-E-CORRUPT EXIT
    THEN
    _VRD-FD @ FD.CUR-LO @  _VRD-ACT @ +
    _VRD-FD @ FD.CUR-LO !
    _VRD-IOR @ _VRD-V @ _VFS-RESULT DROP
    _VRD-ACT @ _VRD-IOR @ ;

: VFS-READ  ( buf len fd -- actual )
    VFS-READ? ?DUP IF THROW THEN ;

VARIABLE _VWR-FD
VARIABLE _VWR-ACT
VARIABLE _VWR-IOR
VARIABLE _VWR-BUF
VARIABLE _VWR-LEN
VARIABLE _VWR-V

: VFS-WRITE?  ( buf len fd -- actual ior )
    _VWR-FD ! _VWR-LEN ! _VWR-BUF !
    _VWR-FD @ 0= IF 0 VFS-E-BADF EXIT THEN
    _VWR-FD @ FD.VFS @ DUP 0= IF DROP 0 VFS-E-BADF EXIT THEN _VWR-V !
    _VWR-V @ _VFS-READY ?DUP IF 0 SWAP EXIT THEN
    _VWR-FD @ FD.FLAGS @ VFS-FF-WRITE AND 0= IF 0 VFS-E-BADF EXIT THEN
    _VWR-FD @ FD.INODE @ IN.TYPE @ VFS-T-DIR = IF 0 VFS-E-ISDIR EXIT THEN
    _VWR-FD @ FD.CUR-HI @ 0<> _VWR-FD @ FD.CUR-LO @ 0< OR IF
        0 VFS-E-OVERFLOW EXIT
    THEN
    _VWR-V @ V.FLAGS @ VFS-F-RO AND IF 0 VFS-E-READONLY EXIT THEN
    _VWR-LEN @ 0< IF 0 VFS-E-INVALID EXIT THEN
    _VWR-LEN @ 0> _VWR-BUF @ 0= AND IF 0 VFS-E-INVALID EXIT THEN
    _VWR-FD @ FD.GEN @ _VWR-V @ V.MEDIA-GEN @ <> IF 0 VFS-E-STALE EXIT THEN
    VFS-OP-WRITE _VWR-V @ _VFS-HAS-OP? 0= IF 0 VFS-E-UNSUPPORTED EXIT THEN
    _VWR-FD @ FD.FLAGS @ VFS-FF-APPEND AND IF
        _VWR-FD @ FD.INODE @ IN.SIZE-HI @ 0<>
        _VWR-FD @ FD.INODE @ IN.SIZE-LO @ 0< OR IF
            0 VFS-E-OVERFLOW EXIT
        THEN
        _VWR-FD @ FD.INODE @ IN.SIZE-LO @ _VWR-FD @ FD.CUR-LO !
    THEN
    _VWR-FD @ FD.CUR-LO @ _VWR-LEN @ +
    DUP 0< IF DROP 0 VFS-E-OVERFLOW EXIT THEN
    _VWR-FD @ FD.CUR-LO @ U< IF 0 VFS-E-OVERFLOW EXIT THEN
    _VWR-BUF @ _VWR-LEN @
    _VWR-FD @ FD.CUR-LO @
    _VWR-FD @ FD.INODE @
    _VWR-V @
    VFS-OP-WRITE _VWR-V @ _VFS-XT EXECUTE
    _VWR-IOR ! _VWR-ACT !
    _VWR-ACT @ 0< _VWR-ACT @ _VWR-LEN @ > OR IF
        0 VFS-E-CORRUPT EXIT
    THEN
    _VWR-ACT @ 0> IF
        _VWR-FD @ FD.CUR-LO @ _VWR-ACT @ +
        _VWR-FD @ FD.CUR-LO !
        _VWR-FD @ FD.CUR-LO @
        _VWR-FD @ FD.INODE @ IN.SIZE-LO @
        > IF
            _VWR-FD @ FD.CUR-LO @
            _VWR-FD @ FD.INODE @ IN.SIZE-LO !
            VFS-IF-DIRTY
            _VWR-FD @ FD.INODE @ IN.FLAGS DUP @ ROT OR SWAP !
            VFS-F-DIRTY _VWR-V @ V.FLAGS DUP @ ROT OR SWAP !
        THEN
    THEN
    _VWR-IOR @ _VWR-V @ _VFS-RESULT DROP
    _VWR-ACT @ _VWR-IOR @ ;

: VFS-WRITE  ( buf len fd -- actual )
    VFS-WRITE? ?DUP IF THROW THEN ;

\ VFS-READ-EXACT / VFS-WRITE-EXACT
\   Complete a requested transfer across legal partial progress.  A zero,
\   negative, or overlong result before completion fails structurally.  The
\   descriptor cursor remains advanced by any progress made before failure.

VARIABLE _VRE-A
VARIABLE _VRE-REM
VARIABLE _VRE-FD
VARIABLE _VRE-ACT
VARIABLE _VRE-POS

: VFS-READ-EXACT  ( buf len fd -- ior )
    _VRE-FD ! _VRE-REM ! _VRE-A !
    _VRE-REM @ 0< IF VFS-E-INVALID EXIT THEN
    _VRE-REM @ 0> _VRE-A @ 0= AND IF VFS-E-INVALID EXIT THEN
    BEGIN _VRE-REM @ 0> WHILE
        _VRE-FD @ FD.CUR-LO @ _VRE-POS !
        _VRE-A @ _VRE-REM @ _VRE-FD @ VFS-READ?
        DUP IF NIP EXIT THEN DROP DUP _VRE-ACT !
        DUP 0= OVER 0< OR SWAP _VRE-REM @ > OR IF
            _VRE-POS @ _VRE-FD @ FD.CUR-LO ! VFS-E-IO EXIT THEN
        _VRE-ACT @ _VRE-A +!
        _VRE-ACT @ NEGATE _VRE-REM +!
    REPEAT
    0 ;

VARIABLE _VWE-A
VARIABLE _VWE-REM
VARIABLE _VWE-FD
VARIABLE _VWE-ACT
VARIABLE _VWE-POS

: VFS-WRITE-EXACT  ( buf len fd -- ior )
    _VWE-FD ! _VWE-REM ! _VWE-A !
    _VWE-REM @ 0< IF VFS-E-INVALID EXIT THEN
    _VWE-REM @ 0> _VWE-A @ 0= AND IF VFS-E-INVALID EXIT THEN
    BEGIN _VWE-REM @ 0> WHILE
        _VWE-FD @ FD.CUR-LO @ _VWE-POS !
        _VWE-A @ _VWE-REM @ _VWE-FD @ VFS-WRITE?
        DUP IF NIP EXIT THEN DROP DUP _VWE-ACT !
        DUP 0= OVER 0< OR SWAP _VWE-REM @ > OR IF
            _VWE-POS @ _VWE-FD @ FD.CUR-LO ! VFS-E-IO EXIT THEN
        _VWE-ACT @ _VWE-A +!
        _VWE-ACT @ NEGATE _VWE-REM +!
    REPEAT
    0 ;

\ =====================================================================
\  VFS-SEEK / VFS-REWIND / VFS-TELL / VFS-SIZE
\ =====================================================================

VARIABLE _VSK-POS
VARIABLE _VSK-FD
VARIABLE _VSK-V

: VFS-SEEK?  ( pos fd -- ior )
    _VSK-FD ! _VSK-POS !
    _VSK-FD @ 0= IF VFS-E-BADF EXIT THEN
    _VSK-FD @ FD.VFS @ DUP 0= IF DROP VFS-E-BADF EXIT THEN _VSK-V !
    _VSK-V @ _VFS-READY ?DUP IF EXIT THEN
    _VSK-POS @ 0< IF VFS-E-OVERFLOW EXIT THEN
    _VSK-POS @ _VSK-FD @ FD.CUR-LO !
    0 _VSK-FD @ FD.CUR-HI !
    0 ;

: VFS-SEEK    ( pos fd -- )       VFS-SEEK? ?DUP IF THROW THEN ;
: VFS-REWIND  ( fd -- )          0 SWAP VFS-SEEK ;
: VFS-TELL    ( fd -- pos )      FD.CUR-LO @ ;
: VFS-SIZE    ( fd -- size )     FD.INODE @ IN.SIZE-LO @ ;

\ VFS-TRUNCATE ( size fd -- ior )
\   Set a file's logical size and notify its backing store.  Every live
\   descriptor for the same vnode in this VFS is clamped on success.
VARIABLE _VTR-V

: _VTR-CLAMP-VNODE-CURSORS  ( -- )
    _VTR-V @ V.FDPOOL @
    _VTR-V @ V.FDMAX @ 0 DO
        DUP I VFS-FD-SIZE * + DUP _VTR-SCAN-FD !
        FD.VFS @ _VTR-V @ = IF
            _VTR-SCAN-FD @ FD.INODE @ ?DUP IF
                D.VNODE @ _VTR-VN @ = IF
                    _VTR-SCAN-FD @ FD.CUR-HI @
                    _VTR-SCAN-FD @ FD.CUR-LO @ _VTR-SIZE @ U> OR IF
                        _VTR-SIZE @ _VTR-SCAN-FD @ FD.CUR-LO !
                    THEN
                    0 _VTR-SCAN-FD @ FD.CUR-HI !
                THEN
            THEN
        THEN
    LOOP
    DROP ;

: VFS-TRUNCATE  ( size fd -- ior )
    _VTR-FD ! _VTR-SIZE !
    _VTR-FD @ 0= IF VFS-E-BADF EXIT THEN
    _VTR-SIZE @ 0< IF VFS-E-OVERFLOW EXIT THEN
    _VTR-FD @ FD.VFS @ DUP 0= IF DROP VFS-E-BADF EXIT THEN _VTR-V !
    _VTR-V @ _VFS-READY ?DUP IF EXIT THEN
    _VTR-FD @ FD.FLAGS @ VFS-FF-WRITE AND 0= IF VFS-E-BADF EXIT THEN
    _VTR-FD @ FD.INODE @ IN.TYPE @ VFS-T-DIR = IF VFS-E-ISDIR EXIT THEN
    _VTR-FD @ FD.INODE @ D.VNODE @ _VTR-VN !
    _VTR-V @ V.FLAGS @ VFS-F-RO AND IF VFS-E-READONLY EXIT THEN
    _VTR-FD @ FD.GEN @ _VTR-V @ V.MEDIA-GEN @ <> IF VFS-E-STALE EXIT THEN
    VFS-OP-TRUNCATE _VTR-V @ _VFS-HAS-OP? 0= IF VFS-E-UNSUPPORTED EXIT THEN
    \ A file already SIZE long has nothing to change: it answers at once,
    \ asks no binding and marks nothing dirty, as when a store's first save
    \ truncates its new, empty file to zero.
    _VTR-FD @ FD.INODE @ DUP IN.SIZE-LO @ _VTR-SIZE @ =
    SWAP IN.SIZE-HI @ 0= AND IF 0 EXIT THEN
    _VTR-FD @ FD.INODE @ IN.SIZE-LO @ _VTR-OLD-SIZE !
    _VTR-FD @ FD.INODE @ IN.SIZE-HI @ _VTR-OLD-SIZE-HI !
    _VTR-SIZE @ _VTR-FD @ FD.INODE @ IN.SIZE-LO !
    0 _VTR-FD @ FD.INODE @ IN.SIZE-HI !
    \ Clear the prior diagnostic before dispatch.  A binding that has already
    \ committed the requested size may return callback success while retaining
    \ a later checkpoint error here; do not erase that durable-progress
    \ diagnostic on the generic success path.
    0 _VTR-V @ V.LAST-IOR !
    _VTR-FD @ FD.INODE @
    _VTR-V @
    VFS-OP-TRUNCATE _VTR-V @ _VFS-XT EXECUTE
    DUP IF
        _VTR-OLD-SIZE @ _VTR-FD @ FD.INODE @ IN.SIZE-LO !
        _VTR-OLD-SIZE-HI @ _VTR-FD @ FD.INODE @ IN.SIZE-HI !
        _VTR-V @ _VFS-RESULT EXIT
    THEN DROP
    VFS-IF-DIRTY
    _VTR-FD @ FD.INODE @ IN.FLAGS DUP @ ROT OR SWAP !
    VFS-F-DIRTY _VTR-V @ V.FLAGS DUP @ ROT OR SWAP !
    _VTR-CLAMP-VNODE-CURSORS
    0 ;

\ =====================================================================
\  Inode Tree Mutation Helpers
\ =====================================================================

\ A directory lists its children first to last through D.SIBLING, and back
\ through D.PREV.  A listed child is filed in the name index, and leaves
\ the list, and with it the index, before its dentry is released.
VARIABLE _VLC-C
VARIABLE _VLC-P

\ _VFS-LINK-CHILD ( child parent -- )
\   Put child first in parent's child list.
: _VFS-LINK-CHILD  ( child parent -- )
    _VLC-P ! _VLC-C !
    _VLC-P @ _VLC-C @ D.PARENT !
    0 _VLC-C @ D.PREV !
    _VLC-P @ D.CHILD @ DUP _VLC-C @ D.SIBLING !
    ?DUP IF _VLC-C @ SWAP D.PREV ! THEN
    _VLC-C @ _VLC-P @ D.CHILD ! ;

\ _VFS-UNLINK-CHILD ( child parent -- )
\   Take child out of parent's child list.  A child the list does not hold
\   stays as it is.
: _VFS-UNLINK-CHILD  ( child parent -- )
    _VLC-P ! _VLC-C !
    _VLC-C @ D.PREV @ ?DUP IF
        _VLC-C @ D.SIBLING @ SWAP D.SIBLING !
    ELSE
        _VLC-P @ D.CHILD @ _VLC-C @ <> IF EXIT THEN
        _VLC-C @ D.SIBLING @ _VLC-P @ D.CHILD !
    THEN
    _VLC-C @ D.SIBLING @ ?DUP IF _VLC-C @ D.PREV @ SWAP D.PREV ! THEN
    0 _VLC-C @ D.PREV !
    0 _VLC-C @ D.SIBLING ! ;

\ _VFS-ADD-CHILD ( child parent -- )
\   List child first in parent and file it under its name.
: _VFS-ADD-CHILD  ( child parent -- )
    OVER >R _VFS-LINK-CHILD R> _VFS-NAME-FILE ;

\ _VFS-REMOVE-CHILD ( child parent -- )
\   Unfile child and take it out of parent's list.
: _VFS-REMOVE-CHILD  ( child parent -- )
    OVER _VFS-NAME-UNFILE _VFS-UNLINK-CHILD ;

\ _VFS-UNCACHE-CHILD ( child parent vfs -- )
\   Remove a child that leaves the cache while its name stays on the
\   backing store, as eviction and VFS-CACHE-DROP do.  On a binding with
\   targeted LOOKUP the parent's cached children are then incomplete, so
\   the parent loses VFS-IF-CHILDREN and its next listing runs READDIR
\   again.  A READDIR-only binding's parent keeps the flag, since its
\   READDIR builds a listing without consulting cached names.
: _VFS-UNCACHE-CHILD  ( child parent vfs -- )
    VFS-OP-LOOKUP SWAP _VFS-HAS-OP? IF
        DUP IN.FLAGS DUP @ VFS-IF-CHILDREN INVERT AND SWAP !
    THEN
    _VFS-REMOVE-CHILD ;

\ =====================================================================
\  VFS-MKFILE / VFS-MKDIR / VFS-RM
\ =====================================================================

\ The dentry that holds a new name in PARENT, or 0 when the name is absent.
\ A binding with targeted LOOKUP answers through the dentry cache and then
\ its LOOKUP, as path resolution does, so no other name of the parent is
\ loaded.  A READDIR-only binding loads the complete directory and answers
\ from the cache.
: _VFS-NAME-HOLDER?  ( c-addr u parent vfs -- dentry|0 ior )
    VFS-OP-LOOKUP OVER _VFS-HAS-OP? IF
        _VFS-CHILD?
    ELSE
        _VFS-LOADED-CHILD?
    THEN
    DUP IF
        DUP VFS-IOR-REASON VFS-R-NOENT = IF 2DROP 0 0 THEN
    THEN ;

\ Whether DIR may lose its name as an empty directory, as far as the cache
\ shows: a cached child refuses it with VFS-E-NOTEMPTY.  A READDIR-only
\ binding loads the complete directory first, so its cache shows every
\ child.  A LOOKUP binding's cache may hold only some, and its RMDIR or
\ RENAME callback proves the directory empty on its backing store.
: _VFS-EMPTY-DIR?  ( dir vfs -- ior )
    VFS-OP-LOOKUP OVER _VFS-HAS-OP? 0= IF
        2DUP _VFS-ENSURE-CHILDREN? ?DUP IF NIP NIP EXIT THEN
    THEN
    DROP IN.CHILD @ IF VFS-E-NOTEMPTY ELSE 0 THEN ;

VARIABLE _VMK-V
VARIABLE _VMK-IN
VARIABLE _VMK-IOR
VARIABLE _VMK-A
VARIABLE _VMK-U
VARIABLE _VMK-IM
VARIABLE _VMK-VM

\ Give back the pages this create's allocation added.
: _VMK-UNGROW  ( -- )  _VMK-IM @ _VMK-VM @ _VMK-V @ _VFS-SLAB-UNGROW ;

: VFS-MKFILE?  ( c-addr u vfs -- inode ior )
    _VMK-V ! _VMK-U ! _VMK-A !
    _VMK-V @ _VFS-READY ?DUP IF 0 SWAP EXIT THEN
    _VMK-V @ V.FLAGS @ VFS-F-RO AND IF 0 VFS-E-READONLY EXIT THEN
    VFS-OP-CREATE _VMK-V @ _VFS-HAS-OP? 0= IF 0 VFS-E-UNSUPPORTED EXIT THEN
    _VMK-A @ _VMK-U @ _VFS-VALID-NAME? 0= IF 0 VFS-E-INVALID EXIT THEN
    _VMK-A @ _VMK-U @ _VMK-V @ V.CWD @ _VMK-V @ _VFS-NAME-HOLDER?
    ?DUP IF NIP 0 SWAP EXIT THEN
    IF 0 VFS-E-EXISTS EXIT THEN
    \ Allocate new inode
    _VMK-V @ _VFS-SLAB-MARK _VMK-VM ! _VMK-IM !
    VFS-T-FILE _VMK-V @ _VFS-INODE-ALLOC   ( inode )
    DUP 0= IF _VMK-UNGROW VFS-E-NOMEM EXIT THEN
    \ Set name
    _VMK-A @ _VMK-U @ _VMK-V @ _VFS-STR-ALLOC ( inode handle )
    DUP 0= IF
        DROP DUP _VMK-V @ _VFS-INODE-FREE
        DROP _VMK-UNGROW 0 VFS-E-NOMEM EXIT
    THEN
    OVER IN.NAME !                           ( inode )
    \ Zero size
    0 OVER IN.SIZE-LO !
    0 OVER IN.SIZE-HI !
    0 OVER IN.FLAGS !
    DUP _VMK-IN !
    \ Add to cwd
    DUP _VMK-V @ V.CWD @  _VFS-ADD-CHILD
    \ Notify binding
    DUP _VMK-V @ VFS-OP-CREATE _VMK-V @ _VFS-XT EXECUTE _VMK-IOR !
    _VMK-IOR @ IF
        DROP
        _VMK-IN @ _VMK-V @ V.CWD @ _VFS-REMOVE-CHILD
        _VMK-IN @ _VMK-V @ _VFS-INODE-FREE
        _VMK-UNGROW
        0 _VMK-IOR @ EXIT
    THEN
    \ The binding has given the new vnode its identity.
    DUP D.VNODE @ _VMK-V @ _VFS-VNODE-FILE
    \ Increment count
    _VMK-V @ V.ICOUNT DUP @ 1+ SWAP !
    VFS-F-DIRTY _VMK-V @ V.FLAGS DUP @ ROT OR SWAP !
    0 ;

: VFS-MKFILE  ( c-addr u vfs -- inode | 0 )
    VFS-MKFILE? DUP 0= IF DROP EXIT THEN
    DUP VFS-IOR-REASON DUP _VFS-R-EXISTS =
    SWAP _VFS-R-READONLY = OR IF 2DROP 0 EXIT THEN
    NIP THROW ;

: VFS-MKDIR  ( c-addr u vfs -- ior )
    _VMK-V ! _VMK-U ! _VMK-A !
    _VMK-V @ _VFS-READY ?DUP IF EXIT THEN
    _VMK-V @ V.FLAGS @ VFS-F-RO AND IF VFS-E-READONLY EXIT THEN
    VFS-OP-MKDIR _VMK-V @ _VFS-HAS-OP? 0= IF VFS-E-UNSUPPORTED EXIT THEN
    _VMK-A @ _VMK-U @ _VFS-VALID-NAME? 0= IF VFS-E-INVALID EXIT THEN
    _VMK-A @ _VMK-U @ _VMK-V @ V.CWD @ _VMK-V @ _VFS-NAME-HOLDER?
    ?DUP IF NIP EXIT THEN
    IF VFS-E-EXISTS EXIT THEN
    _VMK-V @ _VFS-SLAB-MARK _VMK-VM ! _VMK-IM !
    VFS-T-DIR _VMK-V @ _VFS-INODE-ALLOC    ( inode )
    DUP 0= IF DROP _VMK-UNGROW VFS-E-NOMEM EXIT THEN
    _VMK-A @ _VMK-U @ _VMK-V @ _VFS-STR-ALLOC ( inode handle )
    DUP 0= IF
        DROP DUP _VMK-V @ _VFS-INODE-FREE
        DROP _VMK-UNGROW VFS-E-NOMEM EXIT
    THEN
    OVER IN.NAME !
    0 OVER IN.SIZE-LO !
    0 OVER IN.SIZE-HI !
    VFS-IF-CHILDREN OVER IN.FLAGS !  \ empty dir = children loaded
    DUP _VMK-IN !
    DUP _VMK-V @ V.CWD @  _VFS-ADD-CHILD
    DUP _VMK-V @ VFS-OP-MKDIR _VMK-V @ _VFS-XT EXECUTE _VMK-IOR !
    _VMK-IOR @ IF
        DROP
        _VMK-IN @ _VMK-V @ V.CWD @ _VFS-REMOVE-CHILD
        _VMK-IN @ _VMK-V @ _VFS-INODE-FREE
        _VMK-UNGROW
        _VMK-IOR @ EXIT
    THEN
    DUP D.VNODE @ _VMK-V @ _VFS-VNODE-FILE
    _VMK-V @ V.ICOUNT DUP @ 1+ SWAP !
    VFS-F-DIRTY _VMK-V @ V.FLAGS DUP @ ROT OR SWAP !
    DROP 0 ;                     \ ior = 0 (success)

\ Rename is one binding operation followed by one cache publication.  The
\ old tree remains authoritative until the callback succeeds.
1 CONSTANT VFS-RN-NOREPLACE

VARIABLE _VRN-A
VARIABLE _VRN-U
VARIABLE _VRN-IN
VARIABLE _VRN-V
VARIABLE _VRN-PARENT
VARIABLE _VRN-OLD-PARENT
VARIABLE _VRN-HANDLE
VARIABLE _VRN-VICTIM
VARIABLE _VRN-FLAGS
VARIABLE _VRN-WALK
VARIABLE _VRN-DEPTH

: VFS-RENAME-AT  ( new-a new-u inode new-parent flags vfs -- ior )
    _VRN-V ! _VRN-FLAGS ! _VRN-PARENT ! _VRN-IN ! _VRN-U ! _VRN-A !
    _VRN-V @ _VFS-READY ?DUP IF EXIT THEN
    _VRN-V @ V.FLAGS @ VFS-F-RO AND IF VFS-E-READONLY EXIT THEN
    VFS-OP-RENAME _VRN-V @ _VFS-HAS-OP? 0= IF VFS-E-UNSUPPORTED EXIT THEN
    _VRN-FLAGS @ VFS-RN-NOREPLACE INVERT AND IF VFS-E-INVALID EXIT THEN
    _VRN-IN @ _VRN-V @ _VFS-DENTRY-OWNED? 0= IF VFS-E-XDEV EXIT THEN
    _VRN-PARENT @ _VRN-V @ _VFS-DENTRY-OWNED? 0= IF VFS-E-XDEV EXIT THEN
    _VRN-IN @ D.FLAGS @ VFS-DF-UNLINKED AND IF VFS-E-NOENT EXIT THEN
    _VRN-PARENT @ D.FLAGS @ VFS-DF-UNLINKED AND IF VFS-E-NOENT EXIT THEN
    _VRN-A @ _VRN-U @ _VFS-VALID-NAME? 0= IF VFS-E-INVALID EXIT THEN
    _VRN-IN @ IN.PARENT @ DUP 0= IF DROP VFS-E-INVALID EXIT THEN
    _VRN-OLD-PARENT !
    _VRN-OLD-PARENT @ _VRN-V @ _VFS-DENTRY-OWNED? 0= IF
        VFS-E-XDEV EXIT
    THEN
    _VRN-OLD-PARENT @ D.FLAGS @ VFS-DF-UNLINKED AND IF
        VFS-E-NOENT EXIT
    THEN
    _VRN-IN @ D.NAME @ _VFS-STR-GET _VRN-OLD-PARENT @
    _VFS-FIND-CHILD _VRN-IN @ <> IF VFS-E-STALE EXIT THEN
    _VRN-PARENT @ IN.TYPE @ VFS-T-DIR <> IF VFS-E-NOTDIR EXIT THEN
    _VRN-OLD-PARENT @ _VRN-PARENT @ <> IF
        _VRN-V @ VFS-CAPS@ VFS-CAP-CROSSDIR-RENAME AND 0= IF
            VFS-E-UNSUPPORTED EXIT
        THEN
    THEN
    _VRN-A @ _VRN-U @ _VRN-PARENT @ _VRN-V @ _VFS-NAME-HOLDER?
    ?DUP IF NIP EXIT THEN
    DUP _VRN-IN @ = IF DROP 0 EXIT THEN _VRN-VICTIM !
    _VRN-VICTIM @ IF
        _VRN-VICTIM @ D.VNODE @ _VRN-IN @ D.VNODE @ = IF 0 EXIT THEN
        _VRN-FLAGS @ VFS-RN-NOREPLACE AND IF VFS-E-EXISTS EXIT THEN
        _VRN-V @ VFS-CAPS@ VFS-CAP-RENAME-REPLACE AND 0= IF
            VFS-E-UNSUPPORTED EXIT
        THEN
        _VRN-VICTIM @ _VRN-V @ V.CWD @ = IF VFS-E-BUSY EXIT THEN
        _VRN-VICTIM @ IN.TYPE @ VFS-T-DIR = IF
            _VRN-VICTIM @ _VRN-V @ _VFS-EMPTY-DIR? ?DUP IF EXIT THEN
        THEN
        _VRN-IN @ IN.TYPE @ VFS-T-DIR =
        _VRN-VICTIM @ IN.TYPE @ VFS-T-DIR = <> IF VFS-E-CONFLICT EXIT THEN
    THEN
    \ A directory cannot be moved beneath itself.
    _VRN-IN @ IN.TYPE @ VFS-T-DIR = IF
        _VRN-PARENT @ _VRN-WALK !
        0 _VRN-DEPTH !
        BEGIN _VRN-WALK @ WHILE
            _VRN-DEPTH @ _VRN-V @ V.ICOUNT @ U< 0= IF
                VFS-E-CORRUPT EXIT
            THEN
            _VRN-WALK @ _VRN-V @ _VFS-DENTRY-OWNED? 0= IF
                VFS-E-XDEV EXIT
            THEN
            _VRN-WALK @ D.FLAGS @ VFS-DF-UNLINKED AND IF
                VFS-E-NOENT EXIT
            THEN
            _VRN-WALK @ _VRN-IN @ = IF VFS-E-INVALID EXIT THEN
            _VRN-WALK @ IN.PARENT @ _VRN-WALK !
            1 _VRN-DEPTH +!
        REPEAT
    THEN
    _VRN-A @ _VRN-U @ _VRN-V @ _VFS-STR-ALLOC _VRN-HANDLE !
    _VRN-HANDLE @ 0= IF VFS-E-NOMEM EXIT THEN
    0 _VRN-V @ V.LAST-IOR !
    _VRN-A @ _VRN-U @ _VRN-IN @ _VRN-PARENT @ _VRN-VICTIM @
    _VRN-FLAGS @ _VRN-V @
    VFS-OP-RENAME _VRN-V @ _VFS-XT EXECUTE
    DUP IF
        _VRN-HANDLE @ _VRN-V @ _VFS-STR-RELEASE
        _VRN-V @ _VFS-RESULT EXIT
    THEN
    DROP
    _VRN-VICTIM @ IF
        _VRN-VICTIM @ _VRN-PARENT @ _VFS-REMOVE-CHILD
        -1 _VRN-VICTIM @ D.VNODE @ VN.NLINK +!
        _VRN-VICTIM @ _VRN-V @ _VFS-DENTRY-HAS-FD? IF
            VFS-DF-UNLINKED _VRN-VICTIM @ D.FLAGS !
        ELSE
            _VRN-VICTIM @ FALSE _VRN-V @ _VFS-DENTRY-RELEASE
        THEN
        _VRN-V @ V.ICOUNT DUP @ 1- SWAP !
    THEN
    \ The dentry is refiled under its new name; it keeps its place in
    \ the list unless it moves to another parent.
    _VRN-IN @ _VFS-NAME-UNFILE
    _VRN-OLD-PARENT @ _VRN-PARENT @ <> IF
        _VRN-IN @ _VRN-OLD-PARENT @ _VFS-UNLINK-CHILD
        _VRN-IN @ _VRN-PARENT @ _VFS-LINK-CHILD
    THEN
    _VRN-IN @ IN.NAME @ _VRN-V @ _VFS-STR-RELEASE
    _VRN-HANDLE @ _VRN-IN @ IN.NAME !
    _VRN-IN @ _VFS-NAME-FILE
    VFS-IF-DIRTY _VRN-IN @ IN.FLAGS DUP @ ROT OR SWAP !
    VFS-F-DIRTY _VRN-V @ V.FLAGS DUP @ ROT OR SWAP !
    0 ;

: VFS-RENAME  ( new-a new-u inode vfs -- ior )
    >R DUP 0= IF DROP R> DROP VFS-E-INVALID EXIT THEN
    DUP IN.PARENT @ VFS-RN-NOREPLACE R> VFS-RENAME-AT ;

VARIABLE _VLN-A
VARIABLE _VLN-U
VARIABLE _VLN-TARGET
VARIABLE _VLN-PARENT
VARIABLE _VLN-V
VARIABLE _VLN-D
VARIABLE _VLN-H
VARIABLE _VLN-IM
VARIABLE _VLN-VM

: _VLN-UNGROW  ( -- )  _VLN-IM @ _VLN-VM @ _VLN-V @ _VFS-SLAB-UNGROW ;

: VFS-LINK  ( name-a name-u target parent vfs -- dentry ior )
    _VLN-V ! _VLN-PARENT ! _VLN-TARGET ! _VLN-U ! _VLN-A !
    _VLN-V @ _VFS-READY ?DUP IF 0 SWAP EXIT THEN
    _VLN-V @ V.FLAGS @ VFS-F-RO AND IF 0 VFS-E-READONLY EXIT THEN
    VFS-OP-LINK _VLN-V @ _VFS-HAS-OP? 0= IF 0 VFS-E-UNSUPPORTED EXIT THEN
    _VLN-TARGET @ _VLN-V @ _VFS-DENTRY-OWNED? 0= IF 0 VFS-E-XDEV EXIT THEN
    _VLN-PARENT @ _VLN-V @ _VFS-DENTRY-OWNED? 0= IF 0 VFS-E-XDEV EXIT THEN
    _VLN-TARGET @ D.FLAGS @ VFS-DF-UNLINKED AND IF
        0 VFS-E-NOENT EXIT
    THEN
    _VLN-PARENT @ D.FLAGS @ VFS-DF-UNLINKED AND IF
        0 VFS-E-NOENT EXIT
    THEN
    _VLN-TARGET @ IN.TYPE @ VFS-T-DIR = IF 0 VFS-E-ISDIR EXIT THEN
    _VLN-PARENT @ IN.TYPE @ VFS-T-DIR <> IF 0 VFS-E-NOTDIR EXIT THEN
    _VLN-A @ _VLN-U @ _VFS-VALID-NAME? 0= IF 0 VFS-E-INVALID EXIT THEN
    _VLN-A @ _VLN-U @ _VLN-PARENT @ _VLN-V @ _VFS-NAME-HOLDER?
    ?DUP IF NIP 0 SWAP EXIT THEN
    IF 0 VFS-E-EXISTS EXIT THEN
    _VLN-V @ _VFS-SLAB-MARK _VLN-VM ! _VLN-IM !
    _VLN-V @ _VFS-DENTRY-ALLOC DUP 0= IF VFS-E-NOMEM EXIT THEN _VLN-D !
    _VLN-A @ _VLN-U @ _VLN-V @ _VFS-STR-ALLOC DUP 0= IF
        DROP _VLN-D @ _VFS-ZERO-INODE
        _VLN-V @ V.IFREE @ _VLN-D @ !
        _VLN-D @ _VLN-V @ V.IFREE !
        _VLN-UNGROW
        0 VFS-E-NOMEM EXIT
    THEN _VLN-H !
    _VLN-H @ _VLN-D @ D.NAME !
    _VLN-TARGET @ D.VNODE @ DUP _VLN-D @ D.VNODE !
    1 OVER VN.NLINK +! 1 SWAP VN.DREFS +!
    _VLN-PARENT @ _VLN-D @ D.PARENT !
    _VLN-D @ _VLN-TARGET @ _VLN-V @
    VFS-OP-LINK _VLN-V @ _VFS-XT EXECUTE
    DUP IF
        _VLN-D @ TRUE _VLN-V @ _VFS-DENTRY-RELEASE
        _VLN-UNGROW
        0 SWAP EXIT
    THEN DROP
    _VLN-D @ _VLN-PARENT @ _VFS-ADD-CHILD
    _VLN-V @ V.ICOUNT DUP @ 1+ SWAP !
    VFS-F-DIRTY _VLN-V @ V.FLAGS DUP @ ROT OR SWAP !
    _VLN-D @ 0 ;

\ Cache-population helpers for READDIR/LOOKUP.  Stable BID+generation is the
\ vnode identity key; loading another on-disk hard link attaches a new dentry
\ without inventing another vnode or changing persistent NLINK metadata.
VARIABLE _VFV-BID
VARIABLE _VFV-GEN
VARIABLE _VFV-H

\ The live vnode with this identity, from the identity index's bucket for
\ it.
: _VFS-FIND-VNODE  ( bid generation vfs -- vnode | 0 )
    >R _VFV-GEN ! _VFV-BID !
    _VFV-BID @ _VFV-GEN @ _VFS-VNODE-HASH _VFS-IX-FILED OR _VFV-H !
    _VFV-H @ R> _VFS-VNODE-INDEX _VFS-IX-BUCKET @
    BEGIN DUP WHILE
        DUP VN.HASH @ _VFV-H @ = IF
            DUP VN.BID @ _VFV-BID @ =
            OVER VN.GEN @ _VFV-GEN @ = AND IF EXIT THEN
        THEN
        VN.NEXT @
    REPEAT ;

: _VFS-DENTRY-ABANDON  ( dentry vfs -- )
    >R
    DUP _VFS-ZERO-INODE
    R@ V.IFREE @ OVER !
    R> V.IFREE ! ;

VARIABLE _VCDN-A
VARIABLE _VCDN-U
VARIABLE _VCDN-TYPE
VARIABLE _VCDN-BID
VARIABLE _VCDN-GEN
VARIABLE _VCDN-PARENT
VARIABLE _VCDN-V
VARIABLE _VCDN-D
VARIABLE _VCDN-VN
VARIABLE _VCDN-H
VARIABLE _VCDN-IM
VARIABLE _VCDN-VM

: _VCDN-UNGROW  ( -- )  _VCDN-IM @ _VCDN-VM @ _VCDN-V @ _VFS-SLAB-UNGROW ;

: VFS-CACHE-DENTRY  ( name-a name-u type bid generation parent vfs -- dentry ior )
    _VCDN-V ! _VCDN-PARENT ! _VCDN-GEN ! _VCDN-BID !
    _VCDN-TYPE ! _VCDN-U ! _VCDN-A !
    _VCDN-PARENT @ 0= _VCDN-BID @ 0= OR IF 0 VFS-E-INVALID EXIT THEN
    _VCDN-PARENT @ _VCDN-V @ _VFS-DENTRY-OWNED? 0= IF
        0 VFS-E-XDEV EXIT
    THEN
    _VCDN-PARENT @ IN.TYPE @ VFS-T-DIR <> IF 0 VFS-E-NOTDIR EXIT THEN
    _VCDN-TYPE @ VFS-T-FILE < _VCDN-TYPE @ VFS-T-SPECIAL > OR IF
        0 VFS-E-INVALID EXIT
    THEN
    _VCDN-A @ _VCDN-U @ _VFS-VALID-NAME? 0= IF 0 VFS-E-INVALID EXIT THEN
    _VCDN-A @ _VCDN-U @ _VCDN-PARENT @ _VFS-FIND-CHILD DUP IF
        DUP IN.TYPE @ _VCDN-TYPE @ <> IF DROP 0 VFS-E-CORRUPT EXIT THEN
        DUP D.VNODE @ DUP VN.BID @ _VCDN-BID @ =
        SWAP VN.GEN @ _VCDN-GEN @ = AND IF 0 EXIT THEN
        DROP 0 VFS-E-CONFLICT EXIT
    THEN DROP
    _VCDN-V @ _VFS-SLAB-MARK _VCDN-VM ! _VCDN-IM !
    _VCDN-BID @ _VCDN-GEN @ _VCDN-V @ _VFS-FIND-VNODE
    DUP IF
        DUP VN.TYPE @ _VCDN-TYPE @ <> IF DROP 0 VFS-E-CORRUPT EXIT THEN
        _VCDN-VN !
        _VCDN-V @ _VFS-DENTRY-ALLOC DUP 0= IF VFS-E-NOMEM EXIT THEN
        _VCDN-D !
        _VCDN-A @ _VCDN-U @ _VCDN-V @ _VFS-STR-ALLOC DUP 0= IF
            DROP _VCDN-D @ _VCDN-V @ _VFS-DENTRY-ABANDON
            _VCDN-UNGROW
            0 VFS-E-NOMEM EXIT
        THEN _VCDN-H !
        _VCDN-H @ _VCDN-D @ D.NAME !
        _VCDN-VN @ _VCDN-D @ D.VNODE !
        1 _VCDN-VN @ VN.DREFS +!
    ELSE
        DROP
        _VCDN-TYPE @ _VCDN-V @ _VFS-INODE-ALLOC DUP 0= IF
            _VCDN-UNGROW VFS-E-NOMEM EXIT
        THEN _VCDN-D !
        _VCDN-BID @ _VCDN-D @ IN.BID !
        _VCDN-GEN @ _VCDN-D @ D.VNODE @ VN.GEN !
        _VCDN-A @ _VCDN-U @ _VCDN-V @ _VFS-STR-ALLOC DUP 0= IF
            DROP _VCDN-D @ _VCDN-V @ _VFS-INODE-FREE
            _VCDN-UNGROW
            0 VFS-E-NOMEM EXIT
        THEN _VCDN-D @ IN.NAME !
        _VCDN-D @ D.VNODE @ _VCDN-V @ _VFS-VNODE-FILE
    THEN
    _VCDN-D @ _VCDN-PARENT @ _VFS-ADD-CHILD
    _VCDN-V @ V.ICOUNT DUP @ 1+ SWAP !
    _VCDN-D @ 0 ;

VARIABLE _VCDD-D
VARIABLE _VCDD-V

: VFS-CACHE-DROP  ( dentry vfs -- ior )
    _VCDD-V ! _VCDD-D !
    _VCDD-D @ 0= IF VFS-E-INVALID EXIT THEN
    _VCDD-D @ _VCDD-V @ _VFS-DENTRY-OWNED? 0= IF VFS-E-XDEV EXIT THEN
    _VCDD-D @ D.VNODE @ 0= IF VFS-E-INVALID EXIT THEN
    _VCDD-D @ _VCDD-V @ V.ROOT @ = IF VFS-E-INVALID EXIT THEN
    _VCDD-D @ IN.PARENT @ DUP 0= IF DROP VFS-E-INVALID EXIT THEN
    _VCDD-D @ _VCDD-V @ _VFS-DENTRY-HAS-FD? IF
        DROP
        VFS-E-BUSY EXIT
    THEN
    _VCDD-D @ SWAP _VCDD-V @ _VFS-UNCACHE-CHILD
    _VCDD-D @ _VCDD-V @ _VFS-INODE-EVICT
    _VCDD-V @ V.ICOUNT DUP @ 1- SWAP !
    0 ;

VARIABLE _VLK-A
VARIABLE _VLK-U
VARIABLE _VLK-PARENT
VARIABLE _VLK-V

\ A cached name answers without dispatch.  Otherwise the child step asks
\ the binding, and a binding with targeted LOOKUP has its callback's
\ result recorded in V.LAST-IOR.
: VFS-LOOKUP  ( name-a name-u parent vfs -- dentry ior )
    _VLK-V ! _VLK-PARENT ! _VLK-U ! _VLK-A !
    _VLK-V @ _VFS-READY ?DUP IF 0 SWAP EXIT THEN
    _VLK-PARENT @ 0= IF 0 VFS-E-INVALID EXIT THEN
    _VLK-PARENT @ _VLK-V @ _VFS-DENTRY-OWNED? 0= IF 0 VFS-E-XDEV EXIT THEN
    _VLK-PARENT @ IN.TYPE @ VFS-T-DIR <> IF 0 VFS-E-NOTDIR EXIT THEN
    _VLK-A @ _VLK-U @ _VFS-VALID-NAME? 0= IF 0 VFS-E-INVALID EXIT THEN
    _VLK-A @ _VLK-U @ _VLK-PARENT @ _VFS-FIND-CHILD ?DUP IF 0 EXIT THEN
    _VLK-A @ _VLK-U @ _VLK-PARENT @ _VLK-V @ _VFS-UNCACHED-CHILD?
    VFS-OP-LOOKUP _VLK-V @ _VFS-HAS-OP? IF _VLK-V @ _VFS-RESULT THEN ;

\ =====================================================================
\  Ext4-facing metadata, symlink, xattr, and statfs dispatch
\ =====================================================================

: _VFS-BUFFER?  ( a u -- flag )
    DUP 0< IF 2DROP FALSE EXIT THEN
    DUP 0= IF 2DROP TRUE EXIT THEN
    OVER 0= IF 2DROP FALSE EXIT THEN
    MSPAN-NONWRAPPING? ;

: _VFS-XATTR-NAME?  ( a u -- flag )
    DUP 0= IF 2DROP FALSE EXIT THEN
    DUP 255 > IF 2DROP FALSE EXIT THEN
    _VFS-BUFFER? ;

: _VFS-ACTUAL-VALID?  ( actual capacity -- flag )
    OVER 0< IF 2DROP FALSE EXIT THEN
    DUP 0= IF 2DROP TRUE EXIT THEN
    U> 0= ;

VARIABLE _VGA-IN
VARIABLE _VGA-V

: VFS-GETATTR  ( inode vfs -- ior )
    _VGA-V ! _VGA-IN !
    _VGA-IN @ 0= IF VFS-E-INVALID EXIT THEN
    _VGA-V @ _VFS-READY ?DUP IF EXIT THEN
    _VGA-IN @ _VGA-V @ _VFS-DENTRY-OWNED? 0= IF VFS-E-XDEV EXIT THEN
    VFS-OP-GETATTR _VGA-V @ _VFS-HAS-OP? 0= IF VFS-E-UNSUPPORTED EXIT THEN
    _VGA-IN @ _VGA-V @
    VFS-OP-GETATTR _VGA-V @ _VFS-XT EXECUTE
    _VGA-V @ _VFS-RESULT ;

VARIABLE _VSA-ATTR
VARIABLE _VSA-MASK
VARIABLE _VSA-IN
VARIABLE _VSA-V
VARIABLE _VSA-VN

: VFS-SETATTR  ( attr inode vfs -- ior )
    _VSA-V ! _VSA-IN ! _VSA-ATTR !
    _VSA-ATTR @ 0= _VSA-IN @ 0= OR IF VFS-E-INVALID EXIT THEN
    _VSA-ATTR @ VFS-ATTR-SIZE _VFS-BUFFER? 0= IF VFS-E-INVALID EXIT THEN
    _VSA-ATTR @ VA.MASK @ _VSA-MASK !
    _VSA-MASK @ VFS-SA-ALL INVERT AND IF VFS-E-INVALID EXIT THEN
    _VSA-V @ _VFS-READY ?DUP IF EXIT THEN
    _VSA-IN @ _VSA-V @ _VFS-DENTRY-OWNED? 0= IF VFS-E-XDEV EXIT THEN
    _VSA-V @ V.FLAGS @ VFS-F-RO AND IF VFS-E-READONLY EXIT THEN
    VFS-OP-SETATTR _VSA-V @ _VFS-HAS-OP? 0= IF VFS-E-UNSUPPORTED EXIT THEN
    \ Clear the prior diagnostic before dispatch.  A binding that has already
    \ committed the requested attributes may return callback success while
    \ retaining a later checkpoint error here; publish the committed vnode
    \ projection without erasing that durable-progress diagnostic.
    0 _VSA-V @ V.LAST-IOR !
    _VSA-ATTR @ _VSA-IN @ _VSA-V @
    VFS-OP-SETATTR _VSA-V @ _VFS-XT EXECUTE
    DUP IF _VSA-V @ _VFS-RESULT EXIT THEN DROP
    _VSA-IN @ D.VNODE @ _VSA-VN !
    _VSA-MASK @ VFS-SA-MODE AND IF
        _VSA-ATTR @ VA.MODE @ _VSA-VN @ VN.MODE !
    THEN
    _VSA-MASK @ VFS-SA-UID AND IF
        _VSA-ATTR @ VA.UID @ _VSA-VN @ VN.UID !
    THEN
    _VSA-MASK @ VFS-SA-GID AND IF
        _VSA-ATTR @ VA.GID @ _VSA-VN @ VN.GID !
    THEN
    _VSA-MASK @ VFS-SA-ATIME AND IF
        _VSA-ATTR @ VA.ATIME @ _VSA-VN @ VN.ATIME !
        _VSA-ATTR @ VA.ATIME-NS @ _VSA-VN @ VN.ATIME-NS !
    THEN
    _VSA-MASK @ VFS-SA-MTIME AND IF
        _VSA-ATTR @ VA.MTIME @ _VSA-VN @ VN.MTIME !
        _VSA-ATTR @ VA.MTIME-NS @ _VSA-VN @ VN.MTIME-NS !
    THEN
    _VSA-MASK @ VFS-SA-CTIME AND IF
        _VSA-ATTR @ VA.CTIME @ _VSA-VN @ VN.CTIME !
        _VSA-ATTR @ VA.CTIME-NS @ _VSA-VN @ VN.CTIME-NS !
    THEN
    _VSA-MASK @ VFS-SA-RDEV AND IF
        _VSA-ATTR @ VA.RDEV @ _VSA-VN @ VN.RDEV !
    THEN
    VFS-IF-DIRTY _VSA-IN @ IN.FLAGS DUP @ ROT OR SWAP !
    VFS-F-DIRTY _VSA-V @ V.FLAGS DUP @ ROT OR SWAP !
    0 ;

VARIABLE _VSL-TA
VARIABLE _VSL-TU
VARIABLE _VSL-NA
VARIABLE _VSL-NU
VARIABLE _VSL-PARENT
VARIABLE _VSL-V
VARIABLE _VSL-D
VARIABLE _VSL-H
VARIABLE _VSL-IM
VARIABLE _VSL-VM

: _VSL-UNGROW  ( -- )  _VSL-IM @ _VSL-VM @ _VSL-V @ _VFS-SLAB-UNGROW ;

: VFS-SYMLINK  ( target-a target-u name-a name-u parent vfs -- inode ior )
    _VSL-V ! _VSL-PARENT ! _VSL-NU ! _VSL-NA ! _VSL-TU ! _VSL-TA !
    _VSL-V @ _VFS-READY ?DUP IF 0 SWAP EXIT THEN
    _VSL-V @ V.FLAGS @ VFS-F-RO AND IF 0 VFS-E-READONLY EXIT THEN
    VFS-OP-SYMLINK _VSL-V @ _VFS-HAS-OP? 0= IF
        0 VFS-E-UNSUPPORTED EXIT
    THEN
    _VSL-PARENT @ 0= IF 0 VFS-E-INVALID EXIT THEN
    _VSL-PARENT @ _VSL-V @ _VFS-DENTRY-OWNED? 0= IF 0 VFS-E-XDEV EXIT THEN
    _VSL-PARENT @ IN.TYPE @ VFS-T-DIR <> IF 0 VFS-E-NOTDIR EXIT THEN
    _VSL-NA @ _VSL-NU @ _VFS-VALID-NAME? 0= IF 0 VFS-E-INVALID EXIT THEN
    _VSL-TA @ _VSL-TU @ _VFS-BUFFER? 0= IF 0 VFS-E-INVALID EXIT THEN
    _VSL-NA @ _VSL-NU @ _VSL-PARENT @ _VSL-V @ _VFS-NAME-HOLDER?
    ?DUP IF NIP 0 SWAP EXIT THEN
    IF 0 VFS-E-EXISTS EXIT THEN
    _VSL-V @ _VFS-SLAB-MARK _VSL-VM ! _VSL-IM !
    VFS-T-SYMLINK _VSL-V @ _VFS-INODE-ALLOC
    DUP 0= IF _VSL-UNGROW VFS-E-NOMEM EXIT THEN _VSL-D !
    _VSL-NA @ _VSL-NU @ _VSL-V @ _VFS-STR-ALLOC DUP 0= IF
        DROP _VSL-D @ _VSL-V @ _VFS-INODE-FREE
        _VSL-UNGROW
        0 VFS-E-NOMEM EXIT
    THEN _VSL-H !
    _VSL-H @ _VSL-D @ IN.NAME !
    _VSL-TU @ _VSL-D @ IN.SIZE-LO !
    _VSL-PARENT @ _VSL-D @ IN.PARENT !
    _VSL-TA @ _VSL-TU @ _VSL-D @ _VSL-V @
    VFS-OP-SYMLINK _VSL-V @ _VFS-XT EXECUTE
    DUP IF
        _VSL-D @ _VSL-V @ _VFS-INODE-FREE
        _VSL-UNGROW
        0 SWAP EXIT
    THEN DROP
    _VSL-D @ D.VNODE @ _VSL-V @ _VFS-VNODE-FILE
    _VSL-D @ _VSL-PARENT @ _VFS-ADD-CHILD
    _VSL-V @ V.ICOUNT DUP @ 1+ SWAP !
    VFS-F-DIRTY _VSL-V @ V.FLAGS DUP @ ROT OR SWAP !
    _VSL-D @ 0 ;

VARIABLE _VRL-BUF
VARIABLE _VRL-CAP
VARIABLE _VRL-IN
VARIABLE _VRL-V
VARIABLE _VRL-ACT
VARIABLE _VRL-IOR

: VFS-READLINK  ( buf capacity inode vfs -- actual ior )
    _VRL-V ! _VRL-IN ! _VRL-CAP ! _VRL-BUF !
    _VRL-IN @ 0= IF 0 VFS-E-INVALID EXIT THEN
    _VRL-V @ _VFS-READY ?DUP IF 0 SWAP EXIT THEN
    _VRL-IN @ _VRL-V @ _VFS-DENTRY-OWNED? 0= IF 0 VFS-E-XDEV EXIT THEN
    _VRL-IN @ IN.TYPE @ VFS-T-SYMLINK <> IF 0 VFS-E-INVALID EXIT THEN
    VFS-OP-READLINK _VRL-V @ _VFS-HAS-OP? 0= IF
        0 VFS-E-UNSUPPORTED EXIT
    THEN
    _VRL-BUF @ _VRL-CAP @ _VFS-BUFFER? 0= IF 0 VFS-E-INVALID EXIT THEN
    _VRL-BUF @ _VRL-CAP @ _VRL-IN @ _VRL-V @
    VFS-OP-READLINK _VRL-V @ _VFS-XT EXECUTE
    _VRL-IOR ! _VRL-ACT !
    _VRL-ACT @ _VRL-CAP @ _VFS-ACTUAL-VALID? 0= IF
        0 VFS-E-CORRUPT EXIT
    THEN
    _VRL-IOR @ _VRL-V @ _VFS-RESULT DROP
    _VRL-ACT @ _VRL-IOR @ ;

' VFS-READLINK _VFS-READLINK-XT !

VARIABLE _VLX-BUF
VARIABLE _VLX-CAP
VARIABLE _VLX-IN
VARIABLE _VLX-V
VARIABLE _VLX-ACT
VARIABLE _VLX-IOR

: VFS-LISTXATTR  ( buf capacity inode vfs -- actual ior )
    _VLX-V ! _VLX-IN ! _VLX-CAP ! _VLX-BUF !
    _VLX-IN @ 0= IF 0 VFS-E-INVALID EXIT THEN
    _VLX-V @ _VFS-READY ?DUP IF 0 SWAP EXIT THEN
    _VLX-IN @ _VLX-V @ _VFS-DENTRY-OWNED? 0= IF 0 VFS-E-XDEV EXIT THEN
    VFS-OP-LISTXATTR _VLX-V @ _VFS-HAS-OP? 0= IF
        0 VFS-E-UNSUPPORTED EXIT
    THEN
    _VLX-BUF @ _VLX-CAP @ _VFS-BUFFER? 0= IF 0 VFS-E-INVALID EXIT THEN
    _VLX-BUF @ _VLX-CAP @ _VLX-IN @ _VLX-V @
    VFS-OP-LISTXATTR _VLX-V @ _VFS-XT EXECUTE
    _VLX-IOR ! _VLX-ACT !
    _VLX-ACT @ _VLX-CAP @ _VFS-ACTUAL-VALID? 0= IF
        0 VFS-E-CORRUPT EXIT
    THEN
    _VLX-IOR @ _VLX-V @ _VFS-RESULT DROP
    _VLX-ACT @ _VLX-IOR @ ;

VARIABLE _VGX-NA
VARIABLE _VGX-NU
VARIABLE _VGX-BUF
VARIABLE _VGX-CAP
VARIABLE _VGX-IN
VARIABLE _VGX-V
VARIABLE _VGX-ACT
VARIABLE _VGX-IOR

: VFS-GETXATTR  ( name-a name-u buf capacity inode vfs -- actual ior )
    _VGX-V ! _VGX-IN ! _VGX-CAP ! _VGX-BUF ! _VGX-NU ! _VGX-NA !
    _VGX-IN @ 0= IF 0 VFS-E-INVALID EXIT THEN
    _VGX-V @ _VFS-READY ?DUP IF 0 SWAP EXIT THEN
    _VGX-IN @ _VGX-V @ _VFS-DENTRY-OWNED? 0= IF 0 VFS-E-XDEV EXIT THEN
    VFS-OP-GETXATTR _VGX-V @ _VFS-HAS-OP? 0= IF
        0 VFS-E-UNSUPPORTED EXIT
    THEN
    _VGX-NA @ _VGX-NU @ _VFS-XATTR-NAME? 0= IF 0 VFS-E-INVALID EXIT THEN
    _VGX-BUF @ _VGX-CAP @ _VFS-BUFFER? 0= IF 0 VFS-E-INVALID EXIT THEN
    _VGX-NA @ _VGX-NU @ _VGX-BUF @ _VGX-CAP @ _VGX-IN @ _VGX-V @
    VFS-OP-GETXATTR _VGX-V @ _VFS-XT EXECUTE
    _VGX-IOR ! _VGX-ACT !
    _VGX-ACT @ _VGX-CAP @ _VFS-ACTUAL-VALID? 0= IF
        0 VFS-E-CORRUPT EXIT
    THEN
    _VGX-IOR @ _VGX-V @ _VFS-RESULT DROP
    _VGX-ACT @ _VGX-IOR @ ;

VARIABLE _VSX-NA
VARIABLE _VSX-NU
VARIABLE _VSX-VA
VARIABLE _VSX-VU
VARIABLE _VSX-FLAGS
VARIABLE _VSX-IN
VARIABLE _VSX-V

: VFS-SETXATTR  ( name-a name-u value-a value-u flags inode vfs -- ior )
    _VSX-V ! _VSX-IN ! _VSX-FLAGS ! _VSX-VU ! _VSX-VA ! _VSX-NU ! _VSX-NA !
    _VSX-IN @ 0= IF VFS-E-INVALID EXIT THEN
    _VSX-V @ _VFS-READY ?DUP IF EXIT THEN
    _VSX-IN @ _VSX-V @ _VFS-DENTRY-OWNED? 0= IF VFS-E-XDEV EXIT THEN
    _VSX-V @ V.FLAGS @ VFS-F-RO AND IF VFS-E-READONLY EXIT THEN
    VFS-OP-SETXATTR _VSX-V @ _VFS-HAS-OP? 0= IF VFS-E-UNSUPPORTED EXIT THEN
    _VSX-NA @ _VSX-NU @ _VFS-XATTR-NAME? 0= IF VFS-E-INVALID EXIT THEN
    _VSX-VA @ _VSX-VU @ _VFS-BUFFER? 0= IF VFS-E-INVALID EXIT THEN
    _VSX-FLAGS @ VFS-XATTR-CREATE VFS-XATTR-REPLACE OR INVERT AND IF
        VFS-E-INVALID EXIT
    THEN
    _VSX-FLAGS @ VFS-XATTR-CREATE VFS-XATTR-REPLACE OR = IF
        VFS-E-INVALID EXIT
    THEN
    _VSX-NA @ _VSX-NU @ _VSX-VA @ _VSX-VU @ _VSX-FLAGS @
    _VSX-IN @ _VSX-V @
    VFS-OP-SETXATTR _VSX-V @ _VFS-XT EXECUTE
    DUP IF _VSX-V @ _VFS-RESULT EXIT THEN DROP
    VFS-IF-DIRTY _VSX-IN @ IN.FLAGS DUP @ ROT OR SWAP !
    VFS-F-DIRTY _VSX-V @ V.FLAGS DUP @ ROT OR SWAP !
    0 _VSX-V @ _VFS-RESULT ;

VARIABLE _VRX-NA
VARIABLE _VRX-NU
VARIABLE _VRX-IN
VARIABLE _VRX-V

: VFS-REMOVEXATTR  ( name-a name-u inode vfs -- ior )
    _VRX-V ! _VRX-IN ! _VRX-NU ! _VRX-NA !
    _VRX-IN @ 0= IF VFS-E-INVALID EXIT THEN
    _VRX-V @ _VFS-READY ?DUP IF EXIT THEN
    _VRX-IN @ _VRX-V @ _VFS-DENTRY-OWNED? 0= IF VFS-E-XDEV EXIT THEN
    _VRX-V @ V.FLAGS @ VFS-F-RO AND IF VFS-E-READONLY EXIT THEN
    VFS-OP-REMOVEXATTR _VRX-V @ _VFS-HAS-OP? 0= IF
        VFS-E-UNSUPPORTED EXIT
    THEN
    _VRX-NA @ _VRX-NU @ _VFS-XATTR-NAME? 0= IF VFS-E-INVALID EXIT THEN
    _VRX-NA @ _VRX-NU @ _VRX-IN @ _VRX-V @
    VFS-OP-REMOVEXATTR _VRX-V @ _VFS-XT EXECUTE
    DUP IF _VRX-V @ _VFS-RESULT EXIT THEN DROP
    VFS-IF-DIRTY _VRX-IN @ IN.FLAGS DUP @ ROT OR SWAP !
    VFS-F-DIRTY _VRX-V @ V.FLAGS DUP @ ROT OR SWAP !
    0 _VRX-V @ _VFS-RESULT ;

VARIABLE _VSF-BUF
VARIABLE _VSF-SIZE
VARIABLE _VSF-V

: VFS-STATFS  ( statfs-buffer bytes vfs -- ior )
    _VSF-V ! _VSF-SIZE ! _VSF-BUF !
    _VSF-V @ _VFS-READY ?DUP IF EXIT THEN
    VFS-OP-STATFS _VSF-V @ _VFS-HAS-OP? 0= IF VFS-E-UNSUPPORTED EXIT THEN
    _VSF-SIZE @ VFS-STATFS-SIZE < IF VFS-E-OVERFLOW EXIT THEN
    _VSF-BUF @ _VSF-SIZE @ _VFS-BUFFER? 0= IF VFS-E-INVALID EXIT THEN
    _VSF-BUF @ _VSF-SIZE @ _VSF-V @
    VFS-OP-STATFS _VSF-V @ _VFS-XT EXECUTE
    _VSF-V @ _VFS-RESULT ;

CREATE _VNL-STATFS VFS-STATFS-SIZE ALLOT

\ VFS-NAME-LIMIT ( vfs -- n )
\   The longest entry name the volume takes: the NAMEMAX its STATFS
\   answers, or VFS-NAME-MAX when it answers none in 1 to VFS-NAME-MAX.
: VFS-NAME-LIMIT  ( vfs -- n )
    >R _VNL-STATFS VFS-STATFS-SIZE R> VFS-STATFS IF VFS-NAME-MAX EXIT THEN
    _VNL-STATFS VSF.NAMEMAX @
    DUP 1 < OVER VFS-NAME-MAX > OR IF DROP VFS-NAME-MAX THEN ;

\ =====================================================================
\  VFS-CREATE -- path-aware file creation
\ =====================================================================

VARIABLE _VCR-A
VARIABLE _VCR-U
VARIABLE _VCR-V
VARIABLE _VCR-OLD-CWD
VARIABLE _VCR-SPLIT
VARIABLE _VCR-PARENT

: _VCR-RESTORE  ( -- )
    _VCR-OLD-CWD @ _VCR-V @ V.CWD ! ;

\ VFS-CREATE ( path-a path-u vfs -- inode | 0 )
\   Create a file at an absolute or relative path.  Parent directories
\   must already exist.  Existing paths and trailing slashes fail.
: VFS-CREATE  ( path-a path-u vfs -- inode | 0 )
    _VCR-V ! _VCR-U ! _VCR-A !
    _VCR-V @ V.FLAGS @ VFS-F-RO AND IF 0 EXIT THEN
    _VCR-U @ 0= IF 0 EXIT THEN
    _VCR-A @ _VCR-U @ 1- + C@ [CHAR] / = IF 0 EXIT THEN
    _VCR-V @ V.CWD @ _VCR-OLD-CWD !
    _VCR-A @ _VCR-U @ VFS-RP-NOFOLLOW-FINAL _VCR-V @
    _VFS-RESOLVE-POLICY ?DUP IF
        DROP _VCR-RESTORE 0 EXIT
    THEN
    -1 _VCR-SPLIT !
    _VCR-U @ 0 DO
        _VCR-A @ I + C@ [CHAR] / = IF I _VCR-SPLIT ! THEN
    LOOP
    _VCR-SPLIT @ 0< IF
        _VCR-OLD-CWD @ _VCR-PARENT !
    ELSE
        _VCR-SPLIT @ 0= IF
            _VCR-A @ 1
        ELSE
            _VCR-A @ _VCR-SPLIT @
        THEN
        _VCR-V @ VFS-RESOLVE
        DUP 0= IF DROP _VCR-RESTORE 0 EXIT THEN
        DUP IN.TYPE @ VFS-T-DIR <> IF DROP _VCR-RESTORE 0 EXIT THEN
        _VCR-PARENT !
    THEN
    _VCR-PARENT @ _VCR-V @ V.CWD !
    _VCR-SPLIT @ 0< IF
        _VCR-A @ _VCR-U @
    ELSE
        _VCR-A @ _VCR-SPLIT @ 1+ +
        _VCR-U @ _VCR-SPLIT @ 1+ -
    THEN
    _VCR-V @ VFS-MKFILE
    _VCR-RESTORE ;

VARIABLE _VRM-V
VARIABLE _VRM-IN
VARIABLE _VRM-IOR

: VFS-RM  ( c-addr u vfs -- ior )
    _VRM-V !
    _VRM-V @ _VFS-READY ?DUP IF >R 2DROP R> EXIT THEN
    _VRM-V @ V.FLAGS @ VFS-F-RO AND IF 2DROP VFS-E-READONLY EXIT THEN
    VFS-RP-NOFOLLOW-FINAL _VRM-V @ VFS-RESOLVE-POLICY?
    DUP IF NIP EXIT THEN DROP _VRM-IN !
    \ Don't delete root
    _VRM-IN @ _VRM-V @ V.ROOT @ = IF VFS-E-INVALID EXIT THEN
    \ Removing cwd would leave V.CWD naming a detached dentry.
    _VRM-IN @ _VRM-V @ V.CWD @ = IF VFS-E-BUSY EXIT THEN
    \ Don't delete non-empty directories
    _VRM-IN @ IN.TYPE @ VFS-T-DIR = IF
        VFS-OP-RMDIR _VRM-V @ _VFS-HAS-OP? 0= IF VFS-E-UNSUPPORTED EXIT THEN
        _VRM-IN @ _VRM-V @ _VFS-EMPTY-DIR? ?DUP IF EXIT THEN
        VFS-OP-RMDIR
    ELSE
        VFS-OP-UNLINK _VRM-V @ _VFS-HAS-OP? 0= IF VFS-E-UNSUPPORTED EXIT THEN
        VFS-OP-UNLINK
    THEN
    _VRM-IN @ _VRM-V @ ROT _VRM-V @ _VFS-XT EXECUTE
    DUP _VRM-IOR ! IF _VRM-IOR @ EXIT THEN
    \ Unlink from parent
    _VRM-IN @  _VRM-IN @ IN.PARENT @  _VFS-REMOVE-CHILD
    -1 _VRM-IN @ D.VNODE @ VN.NLINK +!
    _VRM-IN @ _VRM-V @ _VFS-DENTRY-HAS-FD? IF
        VFS-DF-UNLINKED _VRM-IN @ D.FLAGS !
    ELSE
        _VRM-IN @ FALSE _VRM-V @ _VFS-DENTRY-RELEASE
    THEN
    \ Decrement count
    _VRM-V @ V.ICOUNT DUP @ 1- SWAP !
    VFS-F-DIRTY _VRM-V @ V.FLAGS DUP @ ROT OR SWAP !
    0 ;                          \ ior = 0 (success)

\ =====================================================================
\  VFS-DIR / VFS-CD / VFS-STAT
\ =====================================================================

: VFS-DIR  ( vfs -- )
    DUP V.CWD @                  ( vfs cwd )
    SWAP                         ( cwd vfs )
    2DUP _VFS-ENSURE-CHILDREN   ( cwd vfs )
    NIP                          ( vfs )
    V.CWD @ IN.CHILD @          ( first-child )
    BEGIN
        DUP 0<> WHILE
        DUP IN.TYPE @ CASE
            VFS-T-DIR  OF  ." [DIR]  " ENDOF
            VFS-T-FILE OF  ."        " ENDOF
            VFS-T-SYMLINK OF ." [LNK]  " ENDOF
            ."  ???   "
        ENDCASE
        DUP IN.NAME @ _VFS-STR-GET TYPE
        DUP IN.TYPE @ VFS-T-FILE = IF
            ."   " DUP IN.SIZE-LO @ .
        THEN
        CR
        IN.SIBLING @
    REPEAT
    DROP ;

VARIABLE _VCD-A
VARIABLE _VCD-U
VARIABLE _VCD-V

: VFS-CD?  ( c-addr u vfs -- ior )
    _VCD-V ! _VCD-U ! _VCD-A !
    _VCD-V @ _VFS-READY ?DUP IF EXIT THEN
    _VCD-A @ _VCD-U @ _VCD-V @ VFS-RESOLVE?
    DUP IF NIP EXIT THEN DROP
    DUP IN.TYPE @ VFS-T-DIR <> IF DROP VFS-E-NOTDIR EXIT THEN
    _VCD-V @ V.CWD ! 0 ;

: VFS-CD  ( c-addr u vfs -- ior )
    VFS-CD? IF -1 ELSE 0 THEN ;

: VFS-STAT  ( c-addr u vfs -- )
    >R VFS-RP-NOFOLLOW-FINAL R@ _VFS-RESOLVE-POLICY
                                ( inode | 0  R: vfs )
    R> DROP
    DUP 0= IF  DROP ." not found" CR EXIT  THEN
    ." Name:  " DUP IN.NAME @ _VFS-STR-GET TYPE CR
    ." Type:  " DUP IN.TYPE @ CASE
        VFS-T-FILE    OF  ." file"    ENDOF
        VFS-T-DIR     OF  ." dir"     ENDOF
        VFS-T-SYMLINK OF  ." symlink" ENDOF
        ." special"
    ENDCASE CR
    ." Size:  " DUP IN.SIZE-LO @ . CR
    ." Mode:  " DUP IN.MODE @ . CR
    ." Flags: " IN.FLAGS @ . CR ;

\ =====================================================================
\  VFS-SYNC — Binding-owned filesystem durability boundary
\ =====================================================================
\
\  ( vfs -- ior )
\
\  Calls SYNCFS once so the binding owns ordering, then clears cached dirty
\  observations only after success.

VARIABLE _VSY-V
VARIABLE _VSY-P      \ current slab page
VARIABLE _VSY-I      \ slot index
VARIABLE _VSY-IN     \ inode address
VARIABLE _VSY-IOR    \ accumulated ior

: VFS-SYNC  ( vfs -- ior )
    _VSY-V !
    _VSY-V @ _VFS-READY ?DUP IF EXIT THEN
    VFS-OP-SYNCFS _VSY-V @ _VFS-HAS-OP? 0= IF VFS-E-UNSUPPORTED EXIT THEN
    _VSY-V @ VFS-OP-SYNCFS _VSY-V @ _VFS-XT EXECUTE
    DUP IF _VSY-V @ _VFS-RESULT EXIT THEN DROP
    \ Binding-owned ordering and durability completed.  Only now may the
    \ generic cache clear dirty observations.
    _VSY-V @ V.ISLAB @  _VSY-P !      \ first slab page
    BEGIN  _VSY-P @ 0<>  WHILE
        _VFS-SLAB-SLOTS 0 DO
            _VSY-P @ 8 + I VFS-INODE-SIZE * +  _VSY-IN !
            _VSY-IN @ D.OWNER @ IF       \ an allocated dentry
                _VSY-IN @ IN.FLAGS @ VFS-IF-DIRTY INVERT AND
                _VSY-IN @ IN.FLAGS !
            THEN
        LOOP
        _VSY-P @ @ _VSY-P !
    REPEAT
    _VSY-V @ V.FLAGS @ VFS-F-DIRTY INVERT AND _VSY-V @ V.FLAGS !
    0 _VSY-V @ _VFS-RESULT ;

\ VFS-BARRIER ( vfs -- ior )
\   Make the volume's completed changes durable before the next ones: a
\   VFS-SYNC, which a binding with VFS-CAP-DURABLE-MUTATIONS does not
\   need, since each of its changes is on the medium when its call
\   returns.  A save or a copy takes the barriers between its steps here.
: VFS-BARRIER  ( vfs -- ior )
    DUP VFS-CAPS@ VFS-CAP-DURABLE-MUTATIONS AND IF DROP 0 EXIT THEN
    VFS-SYNC ;

VARIABLE _VFY-FD
VARIABLE _VFY-V

: VFS-FSYNC  ( fd -- ior )
    DUP 0= IF DROP VFS-E-BADF EXIT THEN _VFY-FD !
    _VFY-FD @ FD.VFS @ DUP 0= IF DROP VFS-E-BADF EXIT THEN _VFY-V !
    _VFY-V @ _VFS-READY ?DUP IF EXIT THEN
    VFS-OP-FSYNC _VFY-V @ _VFS-HAS-OP? 0= IF VFS-E-UNSUPPORTED EXIT THEN
    _VFY-FD @ FD.INODE @ _VFY-V @
    VFS-OP-FSYNC _VFY-V @ _VFS-XT EXECUTE
    DUP IF _VFY-V @ _VFS-RESULT EXIT THEN DROP
    _VFY-FD @ FD.INODE @ IN.FLAGS @ VFS-IF-DIRTY INVERT AND
    _VFY-FD @ FD.INODE @ IN.FLAGS !
    0 _VFY-V @ _VFS-RESULT ;

\ =====================================================================
\  Eviction — Reclaim inodes when count exceeds high-water mark
\ =====================================================================
\
\  _VFS-EVICT ( vfs -- )
\
\  Called automatically by VFS-OPEN / VFS-RESOLVE when inode-count
\  exceeds inode-hwm, the cache budget in entries.  A binding without
\  targeted LOOKUP returns at once: it could not bring an evicted name
\  back, so none of its dentries is evictable.  Otherwise walks all slab
\  pages; for each live inode that is:
\     - NOT the active CWD
\     - NOT pinned (VFS-IF-PINNED clear)
\     - NOT dirty  (VFS-IF-DIRTY clear) — already sync'd
\     - NOT held by an open FD, whatever its type
\     - NOT a directory that still has child inodes
\
\  Evicted directory inodes get VFS-IF-CHILDREN cleared so the
\  binding re-populates on next access, and the parent of every evicted
\  dentry loses VFS-IF-CHILDREN, since its cached children are then
\  incomplete.
\
\  Strategy: single pass, evict up to (count - hwm/2) inodes to
\  avoid thrashing on the boundary, then give back to the heap the pages
\  the pass emptied (_VFS-CACHE-GIVE-BACK).

VARIABLE _VEV-V
VARIABLE _VEV-P       \ slab page
VARIABLE _VEV-IN      \ inode
VARIABLE _VEV-GOAL    \ how many to evict
VARIABLE _VEV-EVICTED \ evicted so far

\ _VFS-EVICT-INODE ( inode vfs -- flag )
\   Attempt to evict a single inode.  Returns TRUE if evicted.  The
\   binding has targeted LOOKUP, which _VFS-EVICT checks once per pass.
: _VFS-EVICT-INODE  ( inode vfs -- flag )
    >R
    DUP R@ V.CWD @ = IF
        R> 2DROP FALSE EXIT       \ active CWD is a live VFS reference
    THEN
    DUP IN.FLAGS @  VFS-IF-PINNED AND IF
        R> 2DROP FALSE EXIT       \ pinned — skip
    THEN
    DUP IN.FLAGS @  VFS-IF-DIRTY AND IF
        R> 2DROP FALSE EXIT       \ dirty — must sync first
    THEN
    \ An open descriptor holds its dentry: a file's, or a directory's.
    DUP R@ _VFS-DENTRY-HAS-FD? IF
        R> 2DROP FALSE EXIT
    THEN
    \ Directory with no children remaining? Clear loaded flag.
    DUP IN.TYPE @  VFS-T-DIR = IF
        DUP IN.CHILD @ 0= IF
            \ Directory is empty (children already removed or never
            \ populated).  Clear VFS-IF-CHILDREN so binding reloads.
            DUP IN.FLAGS @
            VFS-IF-CHILDREN INVERT AND
            OVER IN.FLAGS !
        ELSE
            \ Has child inodes — can't evict
            R> 2DROP FALSE EXIT
        THEN
    THEN
    \ Safe to evict — unlink from parent & free
    DUP IN.PARENT @ ?DUP IF
        OVER SWAP R@ _VFS-UNCACHE-CHILD
    THEN
    DUP R@ _VFS-INODE-EVICT
    R@ V.ICOUNT DUP @ 1- SWAP !
    R> DROP DROP TRUE ;

: _VFS-EVICT  ( vfs -- )
    VFS-OP-LOOKUP OVER _VFS-HAS-OP? 0= IF DROP EXIT THEN
    _VEV-V !
    \ Calculate goal: evict down to hwm/2
    _VEV-V @ V.ICOUNT @
    _VEV-V @ V.IHWM @  2 /  -
    DUP 0< IF  DROP 0  THEN
    _VEV-GOAL !
    0 _VEV-EVICTED !

    _VEV-V @ V.ISLAB @  _VEV-P !
    BEGIN
        _VEV-P @ 0<>
        _VEV-EVICTED @ _VEV-GOAL @ <  AND
    WHILE
        _VFS-SLAB-SLOTS 0 DO
            _VEV-EVICTED @ _VEV-GOAL @ >= IF  LEAVE  THEN
            _VEV-P @ 8 + I VFS-INODE-SIZE * +  _VEV-IN !
            _VEV-IN @ D.OWNER @ IF       \ an allocated dentry
                _VEV-IN @ _VEV-V @  _VFS-EVICT-INODE IF
                    _VEV-EVICTED @ 1+  _VEV-EVICTED !
                THEN
            THEN
        LOOP
        _VEV-P @ @  _VEV-P !
    REPEAT
    _VEV-V @ _VFS-CACHE-GIVE-BACK ;

\ VFS-SET-CACHE-BUDGET ( bytes vfs -- )
\   Set how many heap bytes the instance's cache may take before an
\   eviction pass; the eviction mark is the budget in entries of
\   _VFS-ENTRY-BYTES.  The next lookup past the mark evicts.
: VFS-SET-CACHE-BUDGET  ( bytes vfs -- )  _VFS-BUDGET! ;

\ VFS-CACHE-BUDGET ( vfs -- bytes )   The instance's cache budget.
: VFS-CACHE-BUDGET  ( vfs -- bytes )  V.BUDGET @ ;

\ VFS-CACHE-BYTES ( vfs -- bytes )   Heap bytes the cache holds now.
: VFS-CACHE-BYTES  ( vfs -- bytes )  V.CACHE-BYTES @ ;

\ VFS-INODE-PATH ( inode buf cap -- len )
\   The path of INODE, "/a/b/c", from the root down the whole parent
\   chain, and its length.  When the path is longer than CAP, nothing is
\   written and LEN is the length a buffer needs, so a caller compares LEN
\   with CAP and never sees a cut path.
VARIABLE _VIP-IN  VARIABLE _VIP-BUF  VARIABLE _VIP-POS

\ The length of INODE's path: a slash and a name for each ancestor below
\ the root, or the root's single slash.
: _VFS-INODE-PATH-LEN  ( inode -- len )
    0 SWAP
    BEGIN DUP IN.PARENT @ 0<> WHILE
        DUP IN.NAME @ _VFS-STR-GET NIP 1+ ROT + SWAP
        IN.PARENT @
    REPEAT
    DROP DUP 0= IF DROP 1 THEN ;

: VFS-INODE-PATH  ( inode buf cap -- len )
    >R _VIP-BUF ! DUP _VIP-IN !
    _VFS-INODE-PATH-LEN DUP R> > IF EXIT THEN
    DUP _VIP-POS !
    _VIP-IN @ IN.PARENT @ 0= IF 47 _VIP-BUF @ C! EXIT THEN
    \ Each name ends where the one below it begins, so the deepest goes
    \ last in the buffer and the walk writes from the end back.
    _VIP-IN @
    BEGIN DUP IN.PARENT @ 0<> WHILE
        DUP IN.NAME @ _VFS-STR-GET               ( len inode a u )
        DUP NEGATE _VIP-POS +!
        _VIP-BUF @ _VIP-POS @ + SWAP CMOVE
        -1 _VIP-POS +!  47 _VIP-BUF @ _VIP-POS @ + C!
        IN.PARENT @
    REPEAT
    DROP ;

\ -- Patch forward reference now that _VFS-EVICT is defined --
' _VFS-EVICT  _VFS-EVICT-XT !

\ VFS-TRANSACTION ( xt -- ... )
\   Execute an arbitrary multi-call VFS operation as one exclusion region.
\   The guarded build replaces this fallback with a recursive _vfs-guard
\   wrapper below.  Results and THROW behavior are those of xt.
: VFS-TRANSACTION  ( xt -- ... )
    EXECUTE ;

\ =====================================================================
\  Guard Section (opt-in concurrency)
\ =====================================================================
\
\  If GUARDED is defined and true, wrap public words in a mutex.
\  Field accessors (V.* IN.* FD.*) are pure offset arithmetic
\  and are NOT guarded.

[DEFINED] GUARDED [IF] GUARDED [IF]
REQUIRE ../../concurrency/guard.f
GUARD _vfs-guard

' VFS-PROBE        CONSTANT _vfs-probe-xt
' VFS-NEW          CONSTANT _vfs-new-xt
' VFS-DESTROY      CONSTANT _vfs-destroy-xt
' VFS-UNMOUNT      CONSTANT _vfs-unmount-xt
' VFS-RESOLVE      CONSTANT _vfs-resolve-xt
' VFS-RESOLVE?     CONSTANT _vfs-resolveq-xt
' VFS-RESOLVE-POLICY? CONSTANT _vfs-resolve-policyq-xt
' VFS-OPEN         CONSTANT _vfs-open-xt
' VFS-OPEN?        CONSTANT _vfs-openq-xt
' VFS-CLOSE        CONSTANT _vfs-close-xt
' VFS-CLOSE?       CONSTANT _vfs-closeq-xt
' VFS-READ         CONSTANT _vfs-read-xt
' VFS-READ?        CONSTANT _vfs-readq-xt
' VFS-WRITE        CONSTANT _vfs-write-xt
' VFS-WRITE?       CONSTANT _vfs-writeq-xt
' VFS-READ-EXACT   CONSTANT _vfs-read-exact-xt
' VFS-WRITE-EXACT  CONSTANT _vfs-write-exact-xt
' VFS-SEEK?        CONSTANT _vfs-seekq-xt
' VFS-SEEK         CONSTANT _vfs-seek-xt
' VFS-REWIND       CONSTANT _vfs-rewind-xt
' VFS-TELL         CONSTANT _vfs-tell-xt
' VFS-SIZE         CONSTANT _vfs-size-xt
' VFS-TRUNCATE     CONSTANT _vfs-truncate-xt
' VFS-MKFILE       CONSTANT _vfs-mkfile-xt
' VFS-CREATE       CONSTANT _vfs-create-xt
' VFS-MKDIR        CONSTANT _vfs-mkdir-xt
' VFS-RENAME       CONSTANT _vfs-rename-xt
' VFS-RENAME-AT    CONSTANT _vfs-rename-at-xt
' VFS-LINK         CONSTANT _vfs-link-xt
' VFS-CACHE-DENTRY CONSTANT _vfs-cache-dentry-xt
' VFS-CACHE-DROP   CONSTANT _vfs-cache-drop-xt
' VFS-LOOKUP       CONSTANT _vfs-lookup-xt
' VFS-GETATTR      CONSTANT _vfs-getattr-xt
' VFS-SETATTR      CONSTANT _vfs-setattr-xt
' VFS-SYMLINK      CONSTANT _vfs-symlink-xt
' VFS-READLINK     CONSTANT _vfs-readlink-xt
' VFS-LISTXATTR    CONSTANT _vfs-listxattr-xt
' VFS-GETXATTR     CONSTANT _vfs-getxattr-xt
' VFS-SETXATTR     CONSTANT _vfs-setxattr-xt
' VFS-REMOVEXATTR  CONSTANT _vfs-removexattr-xt
' VFS-STATFS       CONSTANT _vfs-statfs-xt
' VFS-NAME-LIMIT   CONSTANT _vfs-name-limit-xt
' VFS-RM           CONSTANT _vfs-rm-xt
' VFS-DIR          CONSTANT _vfs-dir-xt
' VFS-CD?          CONSTANT _vfs-cdq-xt
' VFS-CD           CONSTANT _vfs-cd-xt
' VFS-STAT         CONSTANT _vfs-stat-xt
' VFS-SYNC         CONSTANT _vfs-sync-xt
' VFS-BARRIER      CONSTANT _vfs-barrier-xt
' VFS-FSYNC        CONSTANT _vfs-fsync-xt
' VFS-SET-CACHE-BUDGET CONSTANT _vfs-set-budget-xt
' VFS-CACHE-BUDGET CONSTANT _vfs-budget-xt
' VFS-CACHE-BYTES  CONSTANT _vfs-cache-bytes-xt
' VFS-INODE-PATH   CONSTANT _vfs-inode-path-xt
' VFS-TRANSACTION  CONSTANT _vfs-transaction-xt

: VFS-PROBE        _vfs-probe-xt    _vfs-guard WITH-GUARD ;
: VFS-NEW          _vfs-new-xt      _vfs-guard WITH-GUARD ;
: VFS-DESTROY      _vfs-destroy-xt  _vfs-guard WITH-GUARD ;
: VFS-UNMOUNT      _vfs-unmount-xt  _vfs-guard WITH-GUARD ;
: VFS-RESOLVE      _vfs-resolve-xt  _vfs-guard WITH-GUARD ;
: VFS-RESOLVE?     _vfs-resolveq-xt _vfs-guard WITH-GUARD ;
: VFS-RESOLVE-POLICY? _vfs-resolve-policyq-xt _vfs-guard WITH-GUARD ;
: VFS-OPEN         _vfs-open-xt     _vfs-guard WITH-GUARD ;
: VFS-OPEN?        _vfs-openq-xt    _vfs-guard WITH-GUARD ;
: VFS-CLOSE        _vfs-close-xt    _vfs-guard WITH-GUARD ;
: VFS-CLOSE?       _vfs-closeq-xt   _vfs-guard WITH-GUARD ;
: VFS-READ         _vfs-read-xt     _vfs-guard WITH-GUARD ;
: VFS-READ?        _vfs-readq-xt    _vfs-guard WITH-GUARD ;
: VFS-WRITE        _vfs-write-xt    _vfs-guard WITH-GUARD ;
: VFS-WRITE?       _vfs-writeq-xt   _vfs-guard WITH-GUARD ;
: VFS-READ-EXACT   _vfs-read-exact-xt _vfs-guard WITH-GUARD ;
: VFS-WRITE-EXACT  _vfs-write-exact-xt _vfs-guard WITH-GUARD ;
: VFS-SEEK?        _vfs-seekq-xt    _vfs-guard WITH-GUARD ;
: VFS-SEEK         _vfs-seek-xt     _vfs-guard WITH-GUARD ;
: VFS-REWIND       _vfs-rewind-xt   _vfs-guard WITH-GUARD ;
: VFS-TELL         _vfs-tell-xt     _vfs-guard WITH-GUARD ;
: VFS-SIZE         _vfs-size-xt     _vfs-guard WITH-GUARD ;
: VFS-TRUNCATE     _vfs-truncate-xt _vfs-guard WITH-GUARD ;
: VFS-MKFILE       _vfs-mkfile-xt   _vfs-guard WITH-GUARD ;
: VFS-CREATE       _vfs-create-xt   _vfs-guard WITH-GUARD ;
: VFS-MKDIR        _vfs-mkdir-xt    _vfs-guard WITH-GUARD ;
: VFS-RENAME       _vfs-rename-xt   _vfs-guard WITH-GUARD ;
: VFS-RENAME-AT    _vfs-rename-at-xt _vfs-guard WITH-GUARD ;
: VFS-LINK         _vfs-link-xt     _vfs-guard WITH-GUARD ;
: VFS-CACHE-DENTRY _vfs-cache-dentry-xt _vfs-guard WITH-GUARD ;
: VFS-CACHE-DROP   _vfs-cache-drop-xt _vfs-guard WITH-GUARD ;
: VFS-LOOKUP       _vfs-lookup-xt   _vfs-guard WITH-GUARD ;
: VFS-GETATTR      _vfs-getattr-xt  _vfs-guard WITH-GUARD ;
: VFS-SETATTR      _vfs-setattr-xt  _vfs-guard WITH-GUARD ;
: VFS-SYMLINK      _vfs-symlink-xt  _vfs-guard WITH-GUARD ;
: VFS-READLINK     _vfs-readlink-xt _vfs-guard WITH-GUARD ;
: VFS-LISTXATTR    _vfs-listxattr-xt _vfs-guard WITH-GUARD ;
: VFS-GETXATTR     _vfs-getxattr-xt _vfs-guard WITH-GUARD ;
: VFS-SETXATTR     _vfs-setxattr-xt _vfs-guard WITH-GUARD ;
: VFS-REMOVEXATTR  _vfs-removexattr-xt _vfs-guard WITH-GUARD ;
: VFS-STATFS       _vfs-statfs-xt   _vfs-guard WITH-GUARD ;
: VFS-NAME-LIMIT   _vfs-name-limit-xt _vfs-guard WITH-GUARD ;
: VFS-RM           _vfs-rm-xt       _vfs-guard WITH-GUARD ;
: VFS-DIR          _vfs-dir-xt      _vfs-guard WITH-GUARD ;
: VFS-CD?          _vfs-cdq-xt      _vfs-guard WITH-GUARD ;
: VFS-CD           _vfs-cd-xt       _vfs-guard WITH-GUARD ;
: VFS-STAT         _vfs-stat-xt     _vfs-guard WITH-GUARD ;
: VFS-SYNC         _vfs-sync-xt     _vfs-guard WITH-GUARD ;
: VFS-BARRIER      _vfs-barrier-xt  _vfs-guard WITH-GUARD ;
: VFS-FSYNC        _vfs-fsync-xt    _vfs-guard WITH-GUARD ;
: VFS-SET-CACHE-BUDGET _vfs-set-budget-xt _vfs-guard WITH-GUARD ;
: VFS-CACHE-BUDGET _vfs-budget-xt   _vfs-guard WITH-GUARD ;
: VFS-CACHE-BYTES  _vfs-cache-bytes-xt _vfs-guard WITH-GUARD ;
: VFS-INODE-PATH   _vfs-inode-path-xt _vfs-guard WITH-GUARD ;
: VFS-TRANSACTION  _vfs-transaction-xt _vfs-guard WITH-GUARD ;

[THEN] [THEN]
