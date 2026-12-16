\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ vfs-mp64fs.f — MP64FS binding for the VFS layer
\
\ Bridges the abstract VFS to the Megapad-64 native filesystem
\ (MP64FS).  Every mount owns an explicit, generation-bound KDOS volume;
\ there is no ambient-disk fallback.  Production byte transfer goes only
\ through VOL-READ, VOL-WRITE, and VOL-FLUSH.
\
\ Prefix: VMP-   (public API)
\         _VMP-  (internal helpers)
\
\ Load with:   REQUIRE utils/fs/drivers/vfs-mp64fs.f

PROVIDED akashic-vfs-mp64fs
REQUIRE ../vfs.f
REQUIRE ../../uint-range.f
REQUIRE ../../bitset.f

\ =====================================================================
\  On-disk constants (must match diskutil.py & kdos.f §7.6)
\ =====================================================================

512  CONSTANT _VMP-SECTOR
128  CONSTANT _VMP-MAX-FILES
48   CONSTANT _VMP-ENTRY-SIZE
\ A directory entry holds 24 name bytes, the last of them the NUL that
\ ends a full name, so a name is at most 23 bytes.
23   CONSTANT _VMP-NAME-MAX
12   CONSTANT _VMP-DIR-SECTORS
16    CONSTANT _VMP-MAX-BMAP-SECTORS
65536 CONSTANT _VMP-MAX-SECTORS
255  CONSTANT _VMP-ROOT-PARENT     \ parent=0xFF means root dir

_VMP-MAX-BMAP-SECTORS _VMP-SECTOR *
    CONSTANT _VMP-BMAP-CACHE-SIZE
_VMP-MAX-FILES _VMP-ENTRY-SIZE *
    CONSTANT _VMP-DIR-CACHE-SIZE

\ File types
0 CONSTANT _VMP-T-FREE
1 CONSTANT _VMP-T-RAW
8 CONSTANT _VMP-T-DIR

\ =====================================================================
\  Binding Context Layout
\ =====================================================================
\
\  Allocated from the VFS arena by VMP-INIT, stored in V.BCTX.
\
\    +0      superblock cache   (512 bytes)
\    +512    bitmap cache        (16 × 512 bytes maximum)
\    +8704   directory cache     (128 × 48 = 6144 bytes)
\    +14848  scratch buffer      (512 bytes)
\    +15360  parsed geometry     (6 cells)
\    +15408  dirty-bmap flag     (8 bytes)
\    +15416  dirty-dir flag      (8 bytes)
\    +15424  validated/ready     (8 bytes)
\    +15432  deferred-free map   (16 × 512 bytes maximum)
\    +23624  deferred-free flag  (8 bytes)
\  = 23632 bytes

\ Context field offsets are derived from the format ceilings so the live and
\ deferred-free bitmap caches cannot silently diverge when geometry changes.
   0 CONSTANT _VMP-C.SUPER
_VMP-C.SUPER _VMP-SECTOR + CONSTANT _VMP-C.BMAP
_VMP-C.BMAP _VMP-BMAP-CACHE-SIZE + CONSTANT _VMP-C.DIR
_VMP-C.DIR _VMP-DIR-CACHE-SIZE + CONSTANT _VMP-C.SCRATCH
_VMP-C.SCRATCH _VMP-SECTOR + CONSTANT _VMP-C.TOTAL
_VMP-C.TOTAL 1 CELLS + CONSTANT _VMP-C.DSTART
_VMP-C.DSTART 1 CELLS + CONSTANT _VMP-C.BSTART
_VMP-C.BSTART 1 CELLS + CONSTANT _VMP-C.BN
_VMP-C.BN 1 CELLS + CONSTANT _VMP-C.DIRSTART
_VMP-C.DIRSTART 1 CELLS + CONSTANT _VMP-C.DIRN
_VMP-C.DIRN 1 CELLS + CONSTANT _VMP-C.DBMAP
_VMP-C.DBMAP 1 CELLS + CONSTANT _VMP-C.DDIR
_VMP-C.DDIR 1 CELLS + CONSTANT _VMP-C.READY
_VMP-C.READY 1 CELLS + CONSTANT _VMP-C.PFREE
_VMP-C.PFREE _VMP-BMAP-CACHE-SIZE + CONSTANT _VMP-C.DFREE
_VMP-C.DFREE 1 CELLS + CONSTANT _VMP-CTX-SIZE

\ Accessor: ( vfs -- ctx )
: _VMP-CTX  ( vfs -- ctx )  V.BCTX @ ;

: _VMP-READY?  ( vfs -- flag )
    V.BCTX @ DUP 0= IF DROP FALSE EXIT THEN
    _VMP-C.READY + @ 0<> ;

\ The block layer and VFS intentionally use different structured-error
\ layouts.  Translate at this boundary, retaining the backend ior in the
\ VFS detail field and adding PARTIAL when progress is short.  Callback
\ bodies below use these cells to publish legal partial byte progress.
VARIABLE _VMP-IO-V
VARIABLE _VMP-IO-EXPECTED
VARIABLE _VMP-IO-COMPLETED
VARIABLE _VMP-IO-BACKEND
VARIABLE _VMP-IO-FLAGS
VARIABLE _VMP-IO-REASON

: _VMP-LATCH-STALE  ( -- )
    _VMP-IO-V @ ?DUP IF VFS-L-STALE SWAP V.LIFECYCLE ! THEN ;

: _VMP-MAP-IOR  ( backend-ior -- vfs-ior )
    DUP _VMP-IO-BACKEND !
    0 _VMP-IO-FLAGS !
    _VFS-R-IO _VMP-IO-REASON !
    DUP IF
        DUP IOR>FLAGS
        DUP IOR-F-RETRYABLE AND IF
            VFS-IOR-F-RETRYABLE _VMP-IO-FLAGS +!
        THEN
        DUP IOR-F-PARTIAL AND IF
            VFS-IOR-F-PARTIAL _VMP-IO-FLAGS +!
        THEN
        DUP IOR-F-CORRUPT AND IF
            VFS-IOR-F-CORRUPT _VMP-IO-FLAGS +!
            _VFS-R-CORRUPT _VMP-IO-REASON !
        THEN
        DUP IOR-F-UNSUPPORTED AND IF
            _VFS-R-UNSUPPORTED _VMP-IO-REASON !
        THEN
        DUP IOR-F-READONLY AND IF
            VFS-IOR-F-READONLY _VMP-IO-FLAGS +!
            _VFS-R-READONLY _VMP-IO-REASON !
        THEN
        IOR-F-STALE AND IF
            VFS-IOR-F-STALE _VMP-IO-FLAGS +!
            _VFS-R-STALE _VMP-IO-REASON !
            _VMP-LATCH-STALE
        THEN
    THEN
    _VMP-IO-COMPLETED @ _VMP-IO-EXPECTED @ <> IF
        _VMP-IO-FLAGS @ VFS-IOR-F-PARTIAL OR _VMP-IO-FLAGS !
    THEN
    _VMP-IO-BACKEND @ 0=
    _VMP-IO-COMPLETED @ _VMP-IO-EXPECTED @ = AND IF
        DROP 0 EXIT
    THEN
    DROP
    _VMP-IO-BACKEND @ 0xFFFFFFFF AND
    _VMP-IO-FLAGS @ VFS-IOR-D-VOLUME _VMP-IO-REASON @ VFS-IOR-MAKE ;

: _VMP-VOL-READ  ( dma lba count -- ior )
    DUP _VMP-IO-EXPECTED !
    _VMP-IO-V @ V.VOLUME @ VOL-READ
    SWAP _VMP-IO-COMPLETED ! _VMP-MAP-IOR ;

: _VMP-VOL-WRITE  ( dma lba count -- ior )
    DUP _VMP-IO-EXPECTED !
    _VMP-IO-V @ V.VOLUME @ VOL-WRITE
    SWAP _VMP-IO-COMPLETED ! _VMP-MAP-IOR ;

: _VMP-VOL-FLUSH  ( -- ior )
    0 _VMP-IO-EXPECTED ! 0 _VMP-IO-COMPLETED !
    _VMP-IO-V @ V.VOLUME @ VOL-FLUSH _VMP-MAP-IOR ;

: _VMP-FORMAT-CORRUPT  ( detail -- ior )
    VFS-IOR-F-CORRUPT VFS-IOR-D-FORMAT _VFS-R-CORRUPT VFS-IOR-MAKE ;

: _VMP-PARTIAL-IOR  ( actual ior -- actual ior )
    DUP IF
        OVER 0> IF VFS-IOR-F-PARTIAL 24 LSHIFT OR THEN
    THEN ;

\ =====================================================================
\  Directory Entry Field Readers (operate on dir-cache address)
\ =====================================================================

: _VMP-DE.SEC    ( de -- u16 )    24 + W@ ;
: _VMP-DE.COUNT  ( de -- u16 )    26 + W@ ;
: _VMP-DE.USED   ( de -- u32 )    28 + L@ ;
: _VMP-DE.TYPE   ( de -- u8 )     32 + C@ ;
: _VMP-DE.FLAGS  ( de -- u8 )     33 + C@ ;
: _VMP-DE.PARENT ( de -- u8 )     34 + C@ ;
: _VMP-DE.EXT1S  ( de -- u16 )    44 + W@ ;
: _VMP-DE.EXT1C  ( de -- u16 )    46 + W@ ;

\ Dirent address from slot index + ctx
: _VMP-DIRENT  ( slot ctx -- de )
    _VMP-C.DIR +  SWAP _VMP-ENTRY-SIZE * + ;

\ Name length of a directory entry (find NUL within 24 bytes)
VARIABLE _VMP-NL
: _VMP-NAMELEN  ( de -- len )
    24 _VMP-NL !
    24 0 DO
        DUP I + C@ 0= IF I _VMP-NL ! LEAVE THEN
    LOOP
    DROP _VMP-NL @ ;

\ =====================================================================
\  Bitmap Helpers (operate on ctx bitmap cache)
\ =====================================================================

: _VMP-BITSET  ( ctx -- bitmap logical-bits )
    DUP _VMP-C.BMAP + SWAP _VMP-C.TOTAL + @ ;

: _VMP-BMAP-ALL-SET?  ( start count ctx -- flag )
    _VMP-BITSET 2SWAP BITSET-ALL-SET?
    0= IF DROP FALSE THEN ;

: _VMP-BMAP-ALL-CLEAR?  ( start count ctx -- flag )
    _VMP-BITSET 2SWAP BITSET-ALL-CLEAR?
    0= IF DROP FALSE THEN ;

\ First fit: the lowest data sector that starts COUNT free sectors in the
\ cached bitmap, or -1.  Callers ask for at least one sector.  The bitset
\ search checks the view once and passes full bitmap bytes eight sectors
\ at a time, so the used sectors ahead of the first gap cost little.
: _VMP-FIND-FREE  ( count ctx -- sector | -1 )
    SWAP >R DUP _VMP-BITSET ROT _VMP-C.DSTART + @ R>
    BITSET-FIND-CLEAR-RUN? 0= IF 2DROP -1 EXIT THEN
    0= IF DROP -1 THEN ;

: _VMP-RUN-FREE?  ( start count ctx -- flag )
    DUP _VMP-C.DSTART + @ 3 PICK > IF
        2DROP DROP FALSE EXIT
    THEN
    _VMP-BMAP-ALL-CLEAR? ;

: _VMP-RUN-SET  ( start count ctx -- ior )
    _VMP-BITSET 2SWAP BITSET-RANGE-SET?
    IF 0 ELSE VFS-E-CORRUPT THEN ;

: _VMP-RUN-CLR  ( start count ctx -- ior )
    _VMP-BITSET 2SWAP BITSET-RANGE-CLEAR?
    IF 0 ELSE VFS-E-CORRUPT THEN ;

\ Deallocation is deferred until the directory version that drops the
\ reference is durable.  The pending map has the same bit geometry as BMAP,
\ but set bits mean "clear after the directory publication boundary".
: _VMP-PFREE-BITSET  ( ctx -- bitmap logical-bits )
    DUP _VMP-C.PFREE + SWAP _VMP-C.TOTAL + @ ;

: _VMP-PFREE-RANGE-VALID?  ( start count ctx -- valid? )
    OVER 0= IF 2DROP DROP TRUE EXIT THEN
    _VMP-PFREE-BITSET 2SWAP BITSET-ALL-SET? NIP ;

: _VMP-RUN-DEFER-FREE  ( start count ctx -- ior )
    OVER 0= IF 2DROP DROP 0 EXIT THEN
    DUP _VMP-PFREE-BITSET
    4 PICK 4 PICK BITSET-RANGE-SET?
    0= IF 2DROP DROP VFS-E-CORRUPT EXIT THEN
    NIP NIP
    -1 SWAP _VMP-C.DFREE + ! 0 ;

\ Both maps start at cell offsets in the context, which ARENA-ALLOT? keeps
\ cell-aligned, and span BN whole sectors, so the pending bits clear a cell
\ at a time.  A cell with no pending free leaves its BMAP cell untouched.
: _VMP-APPLY-DEFERRED-FREES  ( ctx -- )
    DUP _VMP-C.DFREE + @ 0= IF DROP EXIT THEN
    DUP _VMP-C.BMAP + OVER _VMP-C.PFREE +       ( ctx bmap pfree )
    2 PICK _VMP-C.BN + @ _VMP-SECTOR * 0 ?DO
        DUP I + @ ?DUP IF
            INVERT 2 PICK I + TUCK @ AND SWAP !
        THEN
    1 CELLS +LOOP
    NIP OVER _VMP-C.BN + @ _VMP-SECTOR * 0 FILL
    0 OVER _VMP-C.DFREE + !
    -1 SWAP _VMP-C.DBMAP + ! ;

VARIABLE _VMZR-START
VARIABLE _VMZR-COUNT
VARIABLE _VMZR-CTX

: _VMP-ZERO-RUN  ( start count ctx -- ior )
    _VMZR-CTX ! _VMZR-COUNT ! _VMZR-START !
    _VMZR-CTX @ _VMP-C.SCRATCH + _VMP-SECTOR 0 FILL
    _VMZR-COUNT @ 0 ?DO
        _VMZR-CTX @ _VMP-C.SCRATCH +
        _VMZR-START @ I + 1 _VMP-VOL-WRITE
        ?DUP IF UNLOOP EXIT THEN
    LOOP
    0 ;

\ =====================================================================
\  Probe  ( sector-0-buf vfs -- flag )
\ =====================================================================
\
\  Check that the first 4 bytes are "MP64" (M=77, P=80, 6=54, 4=52).

: _VMP-PROBE  ( buf vfs -- flag )
    DROP
    DUP     C@  77 = IF
    DUP 1+  C@  80 = IF
    DUP 2 + C@  54 = IF
        3 + C@  52 =
        EXIT
    THEN THEN THEN
    DROP FALSE ;

100 CONSTANT VMP-PROBE-SCORE
CREATE _VMPP-BUF _VMP-SECTOR ALLOT
VARIABLE _VMPP-VOL

: _VMP-PROBE-VOLUME  ( volume -- score ior )
    _VMPP-VOL !
    _VMPP-VOL @ VOL.SECTOR-SIZE _VMP-SECTOR <> IF
        0 0 0 VFS-IOR-D-VOLUME VFS-R-UNSUPPORTED VFS-IOR-MAKE EXIT
    THEN
    0 _VMP-IO-V !
    1 _VMP-IO-EXPECTED !
    _VMPP-BUF 0 1 _VMPP-VOL @ VOL-READ
    SWAP _VMP-IO-COMPLETED ! _VMP-MAP-IOR
    DUP IF 0 SWAP EXIT THEN DROP
    _VMPP-BUF 0 _VMP-PROBE IF VMP-PROBE-SCORE ELSE 0 THEN 0 ;

\ =====================================================================
\  Init  ( vfs -- ior )
\ =====================================================================
\
\  Allocate binding-ctx from the VFS's arena.  DMA-read the
\  superblock (sector 0), validate its disk-derived geometry, then
\  read the complete bitmap and directory into the context caches.

VARIABLE _VMI-V
VARIABLE _VMI-CTX

: _VMP-SB-MARKER   ( ctx -- n ) _VMP-C.SUPER + 4  + W@ ;
: _VMP-SB-TOTAL    ( ctx -- n ) _VMP-C.SUPER + 6  + L@ ;
: _VMP-SB-BSTART   ( ctx -- n ) _VMP-C.SUPER + 10 + W@ ;
: _VMP-SB-BN       ( ctx -- n ) _VMP-C.SUPER + 12 + W@ ;
: _VMP-SB-DIRSTART ( ctx -- n ) _VMP-C.SUPER + 14 + W@ ;
: _VMP-SB-DIRN     ( ctx -- n ) _VMP-C.SUPER + 16 + W@ ;
: _VMP-SB-DSTART   ( ctx -- n ) _VMP-C.SUPER + 18 + W@ ;

VARIABLE _VMGV-CTX
VARIABLE _VMGV-V
: _VMP-GEOMETRY?  ( ctx vfs -- flag )
    _VMGV-V ! _VMGV-CTX !
    _VMGV-CTX @ _VMP-SB-MARKER 1 <> IF FALSE EXIT THEN
    _VMGV-CTX @ _VMP-SB-TOTAL DUP 15 < SWAP _VMP-MAX-SECTORS > OR
        IF FALSE EXIT THEN
    _VMGV-CTX @ _VMP-SB-TOTAL
        _VMGV-V @ V.VOLUME @ VOL.SECTORS <> IF FALSE EXIT THEN
    _VMGV-CTX @ _VMP-SB-BSTART 1 <> IF FALSE EXIT THEN
    _VMGV-CTX @ _VMP-SB-BN DUP 1 < SWAP _VMP-MAX-BMAP-SECTORS > OR
        IF FALSE EXIT THEN
    _VMGV-CTX @ _VMP-SB-TOTAL BITSET-BYTES?
        0= IF DROP FALSE EXIT THEN
        _VMP-SECTOR /MOD SWAP 0<> IF 1+ THEN
        _VMGV-CTX @ _VMP-SB-BN <> IF FALSE EXIT THEN
    _VMGV-CTX @ _VMP-SB-DIRSTART
        _VMGV-CTX @ _VMP-SB-BSTART _VMGV-CTX @ _VMP-SB-BN + <>
        IF FALSE EXIT THEN
    _VMGV-CTX @ _VMP-SB-DIRN _VMP-DIR-SECTORS <> IF FALSE EXIT THEN
    _VMGV-CTX @ _VMP-SB-DSTART
        _VMGV-CTX @ _VMP-SB-DIRSTART _VMGV-CTX @ _VMP-SB-DIRN + <>
        IF FALSE EXIT THEN
    _VMGV-CTX @ _VMP-SB-DSTART _VMGV-CTX @ _VMP-SB-TOTAL >=
        IF FALSE EXIT THEN
    _VMGV-CTX @ _VMP-C.SUPER + 20 + C@ _VMP-MAX-FILES <>
        IF FALSE EXIT THEN
    _VMGV-CTX @ _VMP-C.SUPER + 21 + C@ _VMP-ENTRY-SIZE <>
        IF FALSE EXIT THEN
    TRUE ;

\ Validate every occupied directory entry before VMP-INIT exposes an inode.
\ Later read/write/delete callbacks can then rely on bounded, bitmap-backed
\ extents instead of reinterpreting untrusted disk fields at mutation time.
VARIABLE _VMEV-CTX
VARIABLE _VMEV-DE
VARIABLE _VMPV-CTX
VARIABLE _VMDV-CTX
VARIABLE _VMOV-A
VARIABLE _VMOV-B
VARIABLE _VMDV-OK

: _VMP-RANGES-ALIAS-OR-INVALID?  ( start1 count1 start2 count2 -- flag )
    URANGE-OVERLAP? 0= IF DROP TRUE THEN ;

: _VMP-DIRENTS-OVERLAP?  ( de-a de-b -- flag )
    _VMOV-B ! _VMOV-A !
    _VMOV-A @ _VMP-DE.TYPE _VMP-T-DIR =
    _VMOV-B @ _VMP-DE.TYPE _VMP-T-DIR = OR IF FALSE EXIT THEN
    _VMOV-A @ _VMP-DE.SEC _VMOV-A @ _VMP-DE.COUNT
    _VMOV-B @ _VMP-DE.SEC _VMOV-B @ _VMP-DE.COUNT
    _VMP-RANGES-ALIAS-OR-INVALID? IF TRUE EXIT THEN
    _VMOV-A @ _VMP-DE.SEC _VMOV-A @ _VMP-DE.COUNT
    _VMOV-B @ _VMP-DE.EXT1S _VMOV-B @ _VMP-DE.EXT1C
    _VMP-RANGES-ALIAS-OR-INVALID? IF TRUE EXIT THEN
    _VMOV-A @ _VMP-DE.EXT1S _VMOV-A @ _VMP-DE.EXT1C
    _VMOV-B @ _VMP-DE.SEC _VMOV-B @ _VMP-DE.COUNT
    _VMP-RANGES-ALIAS-OR-INVALID? IF TRUE EXIT THEN
    _VMOV-A @ _VMP-DE.EXT1S _VMOV-A @ _VMP-DE.EXT1C
    _VMOV-B @ _VMP-DE.EXT1S _VMOV-B @ _VMP-DE.EXT1C
    _VMP-RANGES-ALIAS-OR-INVALID? ;

: _VMP-RUN-ALLOCATED?  ( start count ctx -- flag )
    OVER 0= IF 2DROP DROP FALSE EXIT THEN
    DUP _VMP-C.DSTART + @ 3 PICK > IF
        2DROP DROP FALSE EXIT
    THEN
    _VMP-BMAP-ALL-SET? ;

: _VMP-PARENT-VALID?  ( parent ctx -- flag )
    _VMPV-CTX !
    DUP _VMP-ROOT-PARENT = IF DROP TRUE EXIT THEN
    DUP _VMP-MAX-FILES >= IF DROP FALSE EXIT THEN
    _VMPV-CTX @ _VMP-DIRENT
    DUP C@ 0<> SWAP _VMP-DE.TYPE _VMP-T-DIR = AND ;

: _VMP-DIRENT-VALID?  ( de ctx -- flag )
    _VMEV-CTX ! _VMEV-DE !
    _VMEV-DE @ _VMP-DE.PARENT _VMEV-CTX @ _VMP-PARENT-VALID? 0=
        IF FALSE EXIT THEN
    _VMEV-DE @ _VMP-DE.TYPE DUP 0= SWAP 10 > OR IF FALSE EXIT THEN
    _VMEV-DE @ _VMP-DE.TYPE _VMP-T-DIR = IF
        _VMEV-DE @ _VMP-DE.SEC
        _VMEV-DE @ _VMP-DE.COUNT OR
        _VMEV-DE @ _VMP-DE.USED OR
        _VMEV-DE @ _VMP-DE.EXT1S OR
        _VMEV-DE @ _VMP-DE.EXT1C OR 0= EXIT
    THEN
    _VMEV-DE @ _VMP-DE.SEC _VMEV-DE @ _VMP-DE.COUNT _VMEV-CTX @
        _VMP-RUN-ALLOCATED? 0= IF FALSE EXIT THEN
    _VMEV-DE @ _VMP-DE.EXT1S 0= _VMEV-DE @ _VMP-DE.EXT1C 0= <> IF
        FALSE EXIT
    THEN
    _VMEV-DE @ _VMP-DE.EXT1C IF
        _VMEV-DE @ _VMP-DE.EXT1S _VMEV-DE @ _VMP-DE.EXT1C _VMEV-CTX @
        _VMP-RUN-ALLOCATED? 0= IF FALSE EXIT THEN
        _VMEV-DE @ _VMP-DE.SEC _VMEV-DE @ _VMP-DE.COUNT
        _VMEV-DE @ _VMP-DE.EXT1S _VMEV-DE @ _VMP-DE.EXT1C
        _VMP-RANGES-ALIAS-OR-INVALID? IF FALSE EXIT THEN
    THEN
    _VMEV-DE @ _VMP-DE.USED
    _VMEV-DE @ _VMP-DE.COUNT _VMEV-DE @ _VMP-DE.EXT1C +
        _VMP-SECTOR * <= ;

: _VMP-DIRECTORY-VALID?  ( ctx -- flag )
    _VMDV-CTX ! TRUE _VMDV-OK !
    _VMP-MAX-FILES 0 DO
        _VMDV-OK @ 0= IF LEAVE THEN
        I _VMDV-CTX @ _VMP-DIRENT DUP C@ IF
            _VMDV-CTX @ _VMP-DIRENT-VALID? 0= IF
                FALSE _VMDV-OK ! LEAVE
            THEN
            I 1+ _VMP-MAX-FILES < IF
                _VMP-MAX-FILES I 1+ DO
                    J _VMDV-CTX @ _VMP-DIRENT
                    I _VMDV-CTX @ _VMP-DIRENT
                    DUP C@ IF
                        _VMP-DIRENTS-OVERLAP? IF
                            FALSE _VMDV-OK ! LEAVE
                        THEN
                    ELSE
                        2DROP
                    THEN
                LOOP
            THEN
        ELSE
            DROP
        THEN
    LOOP
    _VMDV-OK @ ;

: _VMP-ADOPT-GEOMETRY  ( ctx -- )
    DUP _VMP-SB-TOTAL    OVER _VMP-C.TOTAL + !
    DUP _VMP-SB-DSTART   OVER _VMP-C.DSTART + !
    DUP _VMP-SB-BSTART   OVER _VMP-C.BSTART + !
    DUP _VMP-SB-BN       OVER _VMP-C.BN + !
    DUP _VMP-SB-DIRSTART OVER _VMP-C.DIRSTART + !
    DUP _VMP-SB-DIRN      SWAP _VMP-C.DIRN + ! ;

: _VMP-INIT  ( vfs -- ior )
    _VMI-V !
    _VMI-V @ _VMP-IO-V !
    \ Validate and snapshot the explicit attachment before allocating or I/O.
    _VMI-V @ V.VOLUME @ DUP 0= IF DROP VFS-E-NOVOLUME EXIT THEN
    DUP VOL-STALE? IF
        DROP _VMP-LATCH-STALE
        0 VFS-IOR-F-STALE VFS-IOR-D-VOLUME _VFS-R-STALE VFS-IOR-MAKE
        EXIT
    THEN
    DUP VOL-VALID? 0= IF DROP VFS-E-NOVOLUME EXIT THEN
    DUP VOL.SECTOR-SIZE _VMP-SECTOR <> IF
        DROP 0 0 VFS-IOR-D-VOLUME _VFS-R-UNSUPPORTED VFS-IOR-MAKE EXIT
    THEN
    DUP VOL.COOKIE _VMI-V @ V.VOL-COOKIE !
    VOL.MEDIA-GEN _VMI-V @ V.MEDIA-GEN !
    \ Retain at most one context allocation even when mount fails.
    _VMI-V @ V.BCTX @ ?DUP IF
        _VMI-CTX !
    ELSE
        _VMI-V @ V.ARENA @  _VMP-CTX-SIZE ARENA-ALLOT?
        IF DROP VFS-E-NOMEM EXIT THEN
        DUP _VMI-CTX ! _VMI-V @ V.BCTX !
    THEN
    \ Zero it
    _VMI-CTX @  _VMP-CTX-SIZE  0 FILL
    \ Read superblock (sector 0).  Do not parse bytes after I/O failure.
    _VMI-CTX @ _VMP-C.SUPER +  0  1  _VMP-VOL-READ
    ?DUP IF EXIT THEN
    \ Verify magic
    _VMI-CTX @ _VMP-C.SUPER +  _VMI-V @  _VMP-PROBE 0= IF
        1 0 VFS-IOR-D-FORMAT _VFS-R-UNSUPPORTED VFS-IOR-MAKE EXIT
    THEN
    \ Validate and adopt disk geometry before any variable-size DMA.
    _VMI-CTX @ _VMI-V @ _VMP-GEOMETRY? 0= IF
        2 _VMP-FORMAT-CORRUPT EXIT
    THEN
    _VMI-CTX @ _VMP-ADOPT-GEOMETRY
    \ Read the complete bitmap.
    _VMI-CTX @ _VMP-C.BMAP +
    _VMI-CTX @ _VMP-C.BSTART + @
    _VMI-CTX @ _VMP-C.BN + @  _VMP-VOL-READ
    ?DUP IF EXIT THEN
    \ Read the geometry-selected directory.
    _VMI-CTX @ _VMP-C.DIR +
    _VMI-CTX @ _VMP-C.DIRSTART + @
    _VMI-CTX @ _VMP-C.DIRN + @  _VMP-VOL-READ
    ?DUP IF EXIT THEN
    \ Metadata sectors must all be reserved in the allocation bitmap.
    0 _VMI-CTX @ _VMP-C.DSTART + @ _VMI-CTX @
    _VMP-BMAP-ALL-SET? 0= IF 3 _VMP-FORMAT-CORRUPT EXIT THEN
    _VMI-CTX @ _VMP-DIRECTORY-VALID? 0= IF
        4 _VMP-FORMAT-CORRUPT EXIT
    THEN
    \ Clear dirty flags
    0 _VMI-CTX @ _VMP-C.DBMAP + !
    0 _VMI-CTX @ _VMP-C.DDIR + !
    -1 _VMI-CTX @ _VMP-C.READY + !
    0 ;   \ success

\ =====================================================================
\  VMP-INIT — public wrapper (calls _VMP-INIT + populates root)
\ =====================================================================
\
\  After init, scan the directory for root-level entries and create
\  child inodes under the VFS root.

VARIABLE _VMPI-V
VARIABLE _VMPI-CTX
VARIABLE _VMPI-OLD-CHILD
VARIABLE _VMPI-OLD-COUNT
VARIABLE _VMPI-NEW

: _VMPI-ROLLBACK  ( -- )
    BEGIN
        _VMPI-V @ V.ROOT @ IN.CHILD @
        DUP _VMPI-OLD-CHILD @ <>
    WHILE
        DUP _VMPI-V @ V.ROOT @ _VFS-REMOVE-CHILD
        TRUE _VMPI-V @ _VFS-DENTRY-RELEASE
    REPEAT DROP
    _VMPI-OLD-COUNT @ _VMPI-V @ V.ICOUNT !
    0 _VMPI-CTX @ _VMP-C.READY + ! ;

: VMP-INIT  ( vfs -- ior )
    DUP _VMP-READY? IF DROP 0 EXIT THEN
    \ Core has no remount transition for a constructor that returned an
    \ error.  Preserve that terminal result and avoid a misleading retry.
    DUP V.LAST-IOR @ ?DUP IF NIP EXIT THEN
    DUP _VMP-INIT               ( vfs ior )
    DUP 0<> IF  NIP EXIT  THEN  \ init failed
    DROP                         ( vfs )
    \ Now populate root directory children
    DUP V.BCTX @  _VMPI-CTX !
    _VMPI-V !
    _VMPI-V @ V.ROOT @ IN.CHILD @ _VMPI-OLD-CHILD !
    _VMPI-V @ V.ICOUNT @ _VMPI-OLD-COUNT !
    _VMP-MAX-FILES 0 DO
        I _VMPI-CTX @  _VMP-DIRENT   ( de )
        DUP C@ 0<> IF                \ slot occupied?
            DUP _VMP-DE.PARENT _VMP-ROOT-PARENT = IF   \ root child?
                \ Determine VFS inode type
                DUP _VMP-DE.TYPE _VMP-T-DIR = IF
                    VFS-T-DIR
                ELSE
                    VFS-T-FILE
                THEN                          ( de vfs-type )
                _VMPI-V @  _VFS-INODE-ALLOC   ( de inode )
                DUP 0= IF
                    2DROP _VMPI-ROLLBACK
                    VFS-E-NOMEM UNLOOP EXIT
                THEN
                DUP _VMPI-NEW !
                \ Set name from dir entry (NUL-terminated, max 24 bytes)
                OVER _VMP-NAMELEN             ( de inode namelen )
                >R OVER R>                    ( de inode de namelen )
                _VMPI-V @  _VFS-STR-ALLOC     ( de inode handle )
                DUP 0= IF
                    DROP 2DROP
                    _VMPI-NEW @ TRUE _VMPI-V @ _VFS-DENTRY-RELEASE
                    _VMPI-ROLLBACK
                    VFS-E-NOMEM UNLOOP EXIT
                THEN
                OVER IN.NAME !
                \ Set binding-id = slot index
                I OVER IN.BID !
                \ Set bdata-0 = start_sector, bdata-1 = sec_count
                OVER _VMP-DE.SEC   OVER IN.BDATA !
                OVER _VMP-DE.COUNT OVER IN.BDATA 8 + !
                \ Set file size
                OVER _VMP-DE.USED  OVER IN.SIZE-LO !
                0                  OVER IN.SIZE-HI !
                \ If directory, mark children NOT loaded yet
                DUP IN.TYPE @ VFS-T-DIR = IF
                    0 OVER IN.FLAGS !
                ELSE
                    0 OVER IN.FLAGS !
                THEN
                \ Add to root's child list
                DUP _VMPI-V @ V.ROOT @  _VFS-ADD-CHILD
                \ Bump inode count
                _VMPI-V @ V.ICOUNT DUP @ 1+ SWAP !
                DROP                          ( de )
            THEN
        THEN
        DROP                                  ( )
    LOOP
    \ Mark root as children-loaded
    VFS-IF-CHILDREN
    _VMPI-V @ V.ROOT @ IN.FLAGS DUP @ ROT OR SWAP !
    0 ;   \ success

\ The ABI requires explicit open/release hooks.  MP64FS does not need an
\ additional per-open object: the dentry's current directory-slot id is the
\ complete binding handle.  The slot is reusable after the dentry is retired.
: _VMP-OPEN     ( inode vfs -- cookie ior )  2DROP 0 0 ;
: _VMP-RELEASE  ( cookie inode vfs -- ior )  DROP 2DROP 0 ;
: _VMP-GETATTR  ( inode vfs -- ior )         2DROP 0 ;

\ =====================================================================
\  Readdir  ( inode vfs -- ior )
\ =====================================================================
\
\  For a directory inode, scan the MP64FS directory table for entries
\  whose parent slot matches the inode's binding-id.  Create child
\  inodes for each match.

VARIABLE _VMRD-IN
VARIABLE _VMRD-V
VARIABLE _VMRD-CTX
VARIABLE _VMRD-PID    \ parent dir slot to match
VARIABLE _VMRD-OLD-CHILD
VARIABLE _VMRD-OLD-COUNT
VARIABLE _VMRD-NEW

: _VMRD-ROLLBACK  ( -- )
    BEGIN
        _VMRD-IN @ IN.CHILD @ DUP _VMRD-OLD-CHILD @ <>
    WHILE
        DUP _VMRD-IN @ _VFS-REMOVE-CHILD
        TRUE _VMRD-V @ _VFS-DENTRY-RELEASE
    REPEAT DROP
    _VMRD-OLD-COUNT @ _VMRD-V @ V.ICOUNT ! ;

: _VMP-READDIR  ( inode vfs -- ior )
    DUP _VMP-READY? 0= IF 2DROP VFS-E-BUSY EXIT THEN
    _VMRD-V !  _VMRD-IN !
    _VMRD-V @ V.BCTX @  _VMRD-CTX !
    _VMRD-IN @ IN.CHILD @ _VMRD-OLD-CHILD !
    _VMRD-V @ V.ICOUNT @ _VMRD-OLD-COUNT !
    \ The parent slot to match = this inode's binding-id
    _VMRD-IN @ IN.BID @  _VMRD-PID !
    _VMP-MAX-FILES 0 DO
        I _VMRD-CTX @  _VMP-DIRENT   ( de )
        DUP C@ 0<> IF                \ slot occupied?
            DUP _VMP-DE.PARENT        ( de parent )
            _VMRD-PID @ = IF          \ matches our dir?
                DUP _VMP-DE.TYPE _VMP-T-DIR = IF
                    VFS-T-DIR
                ELSE
                    VFS-T-FILE
                THEN                          ( de vfs-type )
                _VMRD-V @  _VFS-INODE-ALLOC   ( de inode )
                DUP 0= IF
                    2DROP _VMRD-ROLLBACK
                    VFS-E-NOMEM UNLOOP EXIT
                THEN
                DUP _VMRD-NEW !
                OVER _VMP-NAMELEN             ( de inode namelen )
                >R OVER R>                    ( de inode de namelen )
                _VMRD-V @  _VFS-STR-ALLOC
                DUP 0= IF
                    DROP 2DROP
                    _VMRD-NEW @ TRUE _VMRD-V @ _VFS-DENTRY-RELEASE
                    _VMRD-ROLLBACK
                    VFS-E-NOMEM UNLOOP EXIT
                THEN
                OVER IN.NAME !
                I OVER IN.BID !
                OVER _VMP-DE.SEC   OVER IN.BDATA !
                OVER _VMP-DE.COUNT OVER IN.BDATA 8 + !
                OVER _VMP-DE.USED  OVER IN.SIZE-LO !
                0                  OVER IN.SIZE-HI !
                DUP IN.TYPE @ VFS-T-DIR = IF
                    0 OVER IN.FLAGS !
                ELSE
                    0 OVER IN.FLAGS !
                THEN
                DUP _VMRD-IN @  _VFS-ADD-CHILD
                _VMRD-V @ V.ICOUNT DUP @ 1+ SWAP !
                DROP
            THEN
        THEN
        DROP
    LOOP
    0 ;

\ =====================================================================
\  Read  ( buf len offset inode vfs -- actual ior )
\ =====================================================================
\
\  Translate inode bdata (start_sector + sec_count) into disk DMA
\  reads.  Handle partial head/tail sectors via the ctx scratch
\  buffer.  Multi-extent support via ext1.

VARIABLE _VMRR-BUF
VARIABLE _VMRR-LEN
VARIABLE _VMRR-OFF
VARIABLE _VMRR-IN
VARIABLE _VMRR-V
VARIABLE _VMRR-CTX
VARIABLE _VMRR-REM     \ remaining bytes
VARIABLE _VMRR-POS     \ current byte position within file data
VARIABLE _VMRR-SSEC    \ start sector of current extent
VARIABLE _VMRR-NSEC    \ sector count of current extent
VARIABLE _VMRR-ESEC    \ secondary extent start sector
VARIABLE _VMRR-ENSEC   \ secondary extent sector count
VARIABLE _VMRR-ACT     \ actual bytes read so far
VARIABLE _VMRR-SCR     \ scratch buffer address
VARIABLE _VMRR-IOR
VARIABLE _VMRR-FULL-LEFT

\ Map a logical file position to its physical sector across both extents.
: _VMRR-DSEC  ( -- sec )
    _VMRR-POS @ _VMP-SECTOR / DUP
    _VMRR-NSEC @ < IF
        _VMRR-SSEC @ +
    ELSE
        _VMRR-NSEC @ - _VMRR-ESEC @ +
    THEN ;

\ Contiguous sectors remaining in the current extent.
: _VMRR-RUN-SECS  ( -- count )
    _VMRR-POS @ _VMP-SECTOR / DUP
    _VMRR-NSEC @ < IF
        _VMRR-NSEC @ SWAP -
    ELSE
        _VMRR-NSEC @ _VMRR-ENSEC @ + SWAP -
    THEN ;

\ Helper: read head partial sector
VARIABLE _VMRR-CHUNK
: _VMRR-HEAD  ( -- )
    _VMRR-POS @ _VMP-SECTOR MOD  DUP 0= IF DROP EXIT THEN  ( off )
    _VMRR-SCR @ _VMRR-DSEC 1 _VMP-VOL-READ _VMRR-IOR !
    _VMP-IO-COMPLETED @ 0= IF
        DROP _VMRR-IOR @ ?DUP IF THROW THEN EXIT
    THEN
    _VMP-SECTOR OVER -  _VMRR-REM @ MIN  _VMRR-CHUNK !  ( off )
    _VMRR-SCR @ +  _VMRR-BUF @  _VMRR-CHUNK @  CMOVE
    _VMRR-CHUNK @ DUP _VMRR-BUF +!  DUP _VMRR-POS +!
    DUP _VMRR-ACT +!  NEGATE _VMRR-REM +!
    _VMRR-IOR @ ?DUP IF THROW THEN ;

\ Helper: DMA full sectors
VARIABLE _VMRR-BATCH
: _VMRR-FULL  ( -- )
    _VMRR-REM @ _VMP-SECTOR / _VMRR-FULL-LEFT !
    BEGIN _VMRR-FULL-LEFT @ 0> WHILE
        _VMRR-FULL-LEFT @ 255 MIN _VMRR-RUN-SECS MIN _VMRR-BATCH !
        _VMRR-BUF @ _VMRR-DSEC _VMRR-BATCH @ _VMP-VOL-READ
        _VMRR-IOR !
        _VMP-IO-COMPLETED @ _VMP-SECTOR *
        DUP _VMRR-BUF +!
        DUP _VMRR-POS +!
        DUP _VMRR-ACT +!
        NEGATE _VMRR-REM +!
        _VMP-IO-COMPLETED @ NEGATE _VMRR-FULL-LEFT +!
        _VMRR-IOR @ ?DUP IF THROW THEN
    REPEAT ;

\ Helper: read tail partial sector
: _VMRR-TAIL  ( -- )
    _VMRR-REM @ 0= IF EXIT THEN
    _VMRR-SCR @ _VMRR-DSEC 1 _VMP-VOL-READ _VMRR-IOR !
    _VMP-IO-COMPLETED @ 0= IF
        _VMRR-IOR @ ?DUP IF THROW THEN EXIT
    THEN
    _VMRR-SCR @  _VMRR-BUF @  _VMRR-REM @  CMOVE
    _VMRR-REM @ DUP _VMRR-ACT +!
    DUP _VMRR-BUF +!  _VMRR-POS +!
    _VMRR-IOR @ ?DUP IF THROW THEN ;

: _VMRR-TRANSFER  ( -- )
    _VMRR-HEAD _VMRR-FULL _VMRR-TAIL ;

: _VMP-READ  ( buf len offset inode vfs -- actual ior )
    DUP _VMP-READY? 0= IF 2DROP 2DROP DROP 0 VFS-E-BUSY EXIT THEN
    _VMRR-V !  _VMRR-IN !  _VMRR-OFF !  _VMRR-LEN !  _VMRR-BUF !
    _VMRR-V @ _VMP-IO-V !
    _VMRR-OFF @ 0< _VMRR-LEN @ 0< OR IF 0 VFS-E-INVALID EXIT THEN
    _VMRR-V @ V.BCTX @  _VMRR-CTX !
    _VMRR-CTX @ _VMP-C.SCRATCH +  _VMRR-SCR !
    0 _VMRR-ACT !
    \ Load both extents before clamping the request.
    _VMRR-IN @ IN.BDATA @      _VMRR-SSEC !
    _VMRR-IN @ IN.BDATA 8 + @  _VMRR-NSEC !
    _VMRR-IN @ IN.BID @ _VMRR-CTX @ _VMP-DIRENT
    DUP _VMP-DE.EXT1S _VMRR-ESEC !
        _VMP-DE.EXT1C _VMRR-ENSEC !
    \ Clamp len to file size - offset
    _VMRR-IN @ IN.SIZE-LO @  _VMRR-OFF @ -
    DUP 0< IF  DROP 0 0 EXIT  THEN   \ offset past EOF
    _VMRR-LEN @ MIN  _VMRR-LEN !
    \ Corrupt metadata must not read beyond allocated extents.
    _VMRR-NSEC @ _VMRR-ENSEC @ + _VMP-SECTOR * _VMRR-OFF @ -
    0 MAX _VMRR-LEN @ MIN _VMRR-LEN !
    _VMRR-LEN @ 0= IF  0 0 EXIT  THEN
    _VMRR-OFF @  _VMRR-POS !
    _VMRR-LEN @  _VMRR-REM !
    ['] _VMRR-TRANSFER CATCH _VMRR-IOR !
    _VMRR-ACT @ _VMRR-IOR @ _VMP-PARTIAL-IOR ;

\ =====================================================================
\  Write  ( buf len offset inode vfs -- actual ior )
\ =====================================================================

\ Grow a file's allocation to cover a desired byte length.  Prefer an
\ in-place primary extension; otherwise use MP64FS's secondary extent.
VARIABLE _VMG-BYTES
VARIABLE _VMG-IN
VARIABLE _VMG-V
VARIABLE _VMG-CTX
VARIABLE _VMG-DE
VARIABLE _VMG-WANT
VARIABLE _VMG-PCOUNT
VARIABLE _VMG-ESTART
VARIABLE _VMG-ECOUNT
VARIABLE _VMG-ADD
VARIABLE _VMG-START
VARIABLE _VMG-TARGET
VARIABLE _VMG-OLDSTART
VARIABLE _VMG-IOR
VARIABLE _VMM-CTX

\ Relocation has to cross two separately written metadata regions.  These
\ helpers publish one dirty cache and its durability boundary at a time,
\ retaining the dirty bit whenever either the write or FLUSH fails.
: _VMP-PUBLISH-BMAP-CACHE  ( ctx -- ior )
    _VMM-CTX !
    _VMM-CTX @ _VMP-C.DBMAP + @ 0= IF 0 EXIT THEN
    _VMM-CTX @ _VMP-C.BMAP +
    _VMM-CTX @ _VMP-C.BSTART + @
    _VMM-CTX @ _VMP-C.BN + @ _VMP-VOL-WRITE
    ?DUP IF EXIT THEN
    _VMP-VOL-FLUSH ?DUP IF EXIT THEN
    0 _VMM-CTX @ _VMP-C.DBMAP + !
    0 ;

: _VMP-PUBLISH-DIR-CACHE  ( ctx -- ior )
    _VMM-CTX !
    _VMM-CTX @ _VMP-C.DDIR + @ 0= IF 0 EXIT THEN
    _VMM-CTX @ _VMP-C.DIR +
    _VMM-CTX @ _VMP-C.DIRSTART + @
    _VMM-CTX @ _VMP-C.DIRN + @ _VMP-VOL-WRITE
    ?DUP IF EXIT THEN
    _VMP-VOL-FLUSH ?DUP IF EXIT THEN
    0 _VMM-CTX @ _VMP-C.DDIR + !
    0 ;

: _VMP-SETTLE-METADATA  ( ctx -- ior )
    DUP _VMP-PUBLISH-BMAP-CACHE ?DUP IF NIP EXIT THEN
    DUP _VMP-PUBLISH-DIR-CACHE ?DUP IF NIP EXIT THEN
    DUP _VMP-APPLY-DEFERRED-FREES
    _VMP-PUBLISH-BMAP-CACHE ;

: _VMP-RELOCATE-SELECT-NEW  ( -- )
    _VMG-START @ DUP _VMG-IN @ IN.BDATA !
        _VMG-DE @ 24 + W!
    _VMG-TARGET @ DUP _VMG-IN @ IN.BDATA 8 + !
        _VMG-DE @ 26 + W!
    0 _VMG-DE @ 44 + W!
    0 _VMG-DE @ 46 + W!
    -1 _VMG-CTX @ _VMP-C.DDIR + !
    VFS-IF-DIRTY _VMG-IN @ IN.FLAGS DUP @ ROT OR SWAP ! ;

: _VMP-RELOCATE-SELECT-OLD  ( -- )
    _VMG-OLDSTART @ DUP _VMG-IN @ IN.BDATA !
        _VMG-DE @ 24 + W!
    _VMG-PCOUNT @ DUP _VMG-IN @ IN.BDATA 8 + !
        _VMG-DE @ 26 + W!
    _VMG-ESTART @ _VMG-DE @ 44 + W!
    _VMG-ECOUNT @ _VMG-DE @ 46 + W!
    -1 _VMG-CTX @ _VMP-C.DDIR + !
    VFS-IF-DIRTY _VMG-IN @ IN.FLAGS DUP @ ROT OR SWAP ! ;

\ A growing persistence file can exhaust both extent positions while the
\ volume still has ample free space: page and segment files naturally grow
\ in alternating bursts.  Relocate such a file into one larger free run.  The
\ three durable metadata phases always retain every extent referenced by either
\ possible on-disk directory version:
\   1. claim the new run while retaining the old runs,
\   2. switch directory authority to the copied run,
\   3. retire the old runs.
: _VMP-RELOCATE  ( target-sectors -- ior )
    \ Isolate the relocation protocol from unrelated cached mutations.
    _VMG-CTX @ _VMP-SETTLE-METADATA ?DUP IF
        NIP EXIT
    THEN
    DUP _VMG-CTX @ _VMP-FIND-FREE DUP -1 = IF
        2DROP VFS-E-NOSPC EXIT
    THEN
    _VMG-START ! _VMG-TARGET !
    _VMG-IN @ IN.BDATA @ _VMG-OLDSTART !
    _VMG-START @ _VMG-TARGET @ _VMG-CTX @ _VMP-ZERO-RUN
    ?DUP IF EXIT THEN
    _VMG-PCOUNT @ _VMG-ECOUNT @ + 0 ?DO
        I _VMG-PCOUNT @ < IF
            _VMG-IN @ IN.BDATA @ I +
        ELSE
            _VMG-ESTART @ I _VMG-PCOUNT @ - +
        THEN
        _VMG-CTX @ _VMP-C.SCRATCH + SWAP 1 _VMP-VOL-READ
        ?DUP IF UNLOOP EXIT THEN
        _VMG-CTX @ _VMP-C.SCRATCH +
        _VMG-START @ I + 1 _VMP-VOL-WRITE
        ?DUP IF UNLOOP EXIT THEN
    LOOP

    \ Phase one: copied data and the conservative old+new bitmap become
    \ durable together.  A failure rolls back only the cached new claim; the
    \ dirty bit remains set so a later sync can repair a maybe-written bitmap.
    _VMG-START @ _VMG-TARGET @ _VMG-CTX @ _VMP-RUN-SET
    ?DUP IF EXIT THEN
    -1 _VMG-CTX @ _VMP-C.DBMAP + !
    _VMG-CTX @ _VMP-PUBLISH-BMAP-CACHE DUP IF
        >R
        _VMG-START @ _VMG-TARGET @ _VMG-CTX @ _VMP-RUN-CLR
        DROP
        -1 _VMG-CTX @ _VMP-C.DBMAP + !
        R> EXIT
    THEN DROP

    \ Phase two: publish the new directory authority while both runs remain
    \ allocated.  On failure, restore the old cached authority and make a
    \ best-effort compensating publication before reclaiming the new run.
    _VMP-RELOCATE-SELECT-NEW
    _VMG-CTX @ _VMP-PUBLISH-DIR-CACHE DUP IF
        _VMG-IOR !
        _VMP-RELOCATE-SELECT-OLD
        _VMG-CTX @ _VMP-PUBLISH-DIR-CACHE DUP IF
            DROP
        ELSE
            DROP
            _VMG-START @ _VMG-TARGET @ _VMG-CTX @ _VMP-RUN-CLR
            DROP
            -1 _VMG-CTX @ _VMP-C.DBMAP + !
            _VMG-CTX @ _VMP-PUBLISH-BMAP-CACHE DROP
        THEN
        _VMG-IOR @ EXIT
    THEN DROP

    \ Phase three: only after the new directory is durable may the old
    \ allocation be retired.  A failed cleanup is safe and remains retryable.
    _VMG-OLDSTART @ _VMG-PCOUNT @ _VMG-CTX @ _VMP-RUN-CLR
    ?DUP IF EXIT THEN
    -1 _VMG-CTX @ _VMP-C.DBMAP + !
    _VMG-ECOUNT @ IF
        _VMG-ESTART @ _VMG-ECOUNT @ _VMG-CTX @ _VMP-RUN-CLR
        ?DUP IF EXIT THEN
    THEN
    _VMG-CTX @ _VMP-PUBLISH-BMAP-CACHE ;

: _VMP-RELOCATE-GROWTH  ( -- ior )
    _VMG-PCOUNT @ _VMG-ECOUNT @ +
    DUP _VMP-MAX-SECTORS 2 / <= IF 2* THEN
    _VMG-WANT @ MAX DUP _VMG-TARGET !
    _VMP-RELOCATE DUP VFS-IOR-REASON VFS-R-NOSPC = IF
        DROP
        _VMG-TARGET @ _VMG-WANT @ <> IF
            _VMG-WANT @ _VMP-RELOCATE EXIT
        THEN
        VFS-E-NOSPC
    THEN ;

: _VMP-ENSURE  ( bytes inode vfs -- ior )
    _VMG-V ! _VMG-IN ! _VMG-BYTES !
    _VMG-IN @ IN.TYPE @ VFS-T-FILE <> IF VFS-E-ISDIR EXIT THEN
    _VMG-BYTES @ 0= IF 0 EXIT THEN
    _VMG-V @ V.BCTX @ _VMG-CTX !
    _VMG-IN @ IN.BID @ _VMG-CTX @ _VMP-DIRENT DUP _VMG-DE !
    DUP _VMP-DE.COUNT _VMG-PCOUNT !
    DUP _VMP-DE.EXT1S _VMG-ESTART !
        _VMP-DE.EXT1C _VMG-ECOUNT !
    _VMG-BYTES @ _VMP-SECTOR 1- + _VMP-SECTOR / _VMG-WANT !
    _VMG-WANT @ _VMG-PCOUNT @ _VMG-ECOUNT @ + <= IF 0 EXIT THEN
    _VMG-WANT @ _VMG-PCOUNT @ _VMG-ECOUNT @ + - _VMG-ADD !

    _VMG-ECOUNT @ 0> IF
        \ A two-extent file can only grow at the end of extent 1.
        _VMG-ESTART @ _VMG-ECOUNT @ +
        _VMG-ADD @ _VMG-CTX @ _VMP-RUN-FREE? 0= IF
            _VMP-RELOCATE-GROWTH EXIT
        THEN
        _VMG-ESTART @ _VMG-ECOUNT @ +
        _VMG-ADD @ _VMG-CTX @ _VMP-ZERO-RUN ?DUP IF EXIT THEN
        _VMG-ESTART @ _VMG-ECOUNT @ +
        _VMG-ADD @ _VMG-CTX @ _VMP-RUN-SET
        ?DUP IF EXIT THEN
        _VMG-ECOUNT @ _VMG-ADD @ +
        DUP _VMG-ECOUNT ! _VMG-DE @ 46 + W!
    ELSE
        \ First try to keep the file in one contiguous extent.
        _VMG-IN @ IN.BDATA @ _VMG-PCOUNT @ +
        _VMG-ADD @ _VMG-CTX @ _VMP-RUN-FREE? IF
            _VMG-IN @ IN.BDATA @ _VMG-PCOUNT @ +
            _VMG-ADD @ _VMG-CTX @ _VMP-ZERO-RUN ?DUP IF EXIT THEN
            _VMG-IN @ IN.BDATA @ _VMG-PCOUNT @ +
            _VMG-ADD @ _VMG-CTX @ _VMP-RUN-SET
            ?DUP IF EXIT THEN
            _VMG-PCOUNT @ _VMG-ADD @ + DUP _VMG-PCOUNT !
            DUP _VMG-IN @ IN.BDATA 8 + !
                _VMG-DE @ 26 + W!
        ELSE
            \ Fragmented growth becomes the secondary extent.
            _VMG-ADD @ _VMG-CTX @ _VMP-FIND-FREE DUP -1 = IF
                DROP VFS-E-NOSPC EXIT
            THEN
            _VMG-START !
            _VMG-START @ _VMG-ADD @ _VMG-CTX @ _VMP-ZERO-RUN
            ?DUP IF EXIT THEN
            _VMG-START @ _VMG-ADD @ _VMG-CTX @ _VMP-RUN-SET
            ?DUP IF EXIT THEN
            _VMG-START @ _VMG-DE @ 44 + W!
            _VMG-ADD @   _VMG-DE @ 46 + W!
        THEN
    THEN
    -1 _VMG-CTX @ _VMP-C.DBMAP + !
    -1 _VMG-CTX @ _VMP-C.DDIR + !
    VFS-IF-DIRTY _VMG-IN @ IN.FLAGS DUP @ ROT OR SWAP !
    0 ;

\ Zero a logical range before it becomes visible through used_bytes.  Newly
\ allocated sectors are already zero, but an existing on-disk extent may have
\ nonzero bytes beyond its old logical end, so partial sectors use RMW.
VARIABLE _VMZ-POS
VARIABLE _VMZ-REM
VARIABLE _VMZ-IN
VARIABLE _VMZ-V
VARIABLE _VMZ-CTX
VARIABLE _VMZ-SCR
VARIABLE _VMZ-SSEC
VARIABLE _VMZ-NSEC
VARIABLE _VMZ-ESEC
VARIABLE _VMZ-ENSEC
VARIABLE _VMZ-OFF
VARIABLE _VMZ-CHUNK

: _VMZ-DSEC  ( -- sector )
    _VMZ-POS @ _VMP-SECTOR / DUP
    _VMZ-NSEC @ < IF
        _VMZ-SSEC @ +
    ELSE
        _VMZ-NSEC @ - _VMZ-ESEC @ +
    THEN ;

: _VMP-ZERO-VISIBLE  ( offset len inode vfs -- ior )
    _VMZ-V ! _VMZ-IN ! _VMZ-REM ! _VMZ-POS !
    _VMZ-REM @ 0= IF 0 EXIT THEN
    _VMZ-V @ _VMP-IO-V !
    _VMZ-V @ V.BCTX @ DUP _VMZ-CTX ! _VMP-C.SCRATCH + _VMZ-SCR !
    _VMZ-IN @ IN.BDATA @ _VMZ-SSEC !
    _VMZ-IN @ IN.BDATA 8 + @ _VMZ-NSEC !
    _VMZ-IN @ IN.BID @ _VMZ-CTX @ _VMP-DIRENT
    DUP _VMP-DE.EXT1S _VMZ-ESEC ! _VMP-DE.EXT1C _VMZ-ENSEC !
    BEGIN _VMZ-REM @ 0> WHILE
        _VMZ-POS @ _VMP-SECTOR MOD _VMZ-OFF !
        _VMP-SECTOR _VMZ-OFF @ - _VMZ-REM @ MIN _VMZ-CHUNK !
        _VMZ-OFF @ 0= _VMZ-CHUNK @ _VMP-SECTOR = AND IF
            _VMZ-SCR @ _VMP-SECTOR 0 FILL
        ELSE
            _VMZ-SCR @ _VMZ-DSEC 1 _VMP-VOL-READ ?DUP IF EXIT THEN
            _VMZ-SCR @ _VMZ-OFF @ + _VMZ-CHUNK @ 0 FILL
        THEN
        _VMZ-SCR @ _VMZ-DSEC 1 _VMP-VOL-WRITE ?DUP IF EXIT THEN
        _VMZ-CHUNK @ DUP _VMZ-POS +! NEGATE _VMZ-REM +!
    REPEAT
    0 ;

VARIABLE _VMRW-BUF
VARIABLE _VMRW-LEN
VARIABLE _VMRW-OFF
VARIABLE _VMRW-IN
VARIABLE _VMRW-V
VARIABLE _VMRW-CTX
VARIABLE _VMRW-REM
VARIABLE _VMRW-POS
VARIABLE _VMRW-SSEC
VARIABLE _VMRW-NSEC
VARIABLE _VMRW-ESEC
VARIABLE _VMRW-ENSEC
VARIABLE _VMRW-ACT
VARIABLE _VMRW-SCR
VARIABLE _VMRW-IOR
VARIABLE _VMRW-FULL-LEFT
VARIABLE _VMRW-OLD

: _VMRW-DSEC  ( -- sec )
    _VMRW-POS @ _VMP-SECTOR / DUP
    _VMRW-NSEC @ < IF
        _VMRW-SSEC @ +
    ELSE
        _VMRW-NSEC @ - _VMRW-ESEC @ +
    THEN ;

: _VMRW-RUN-SECS  ( -- count )
    _VMRW-POS @ _VMP-SECTOR / DUP
    _VMRW-NSEC @ < IF
        _VMRW-NSEC @ SWAP -
    ELSE
        _VMRW-NSEC @ _VMRW-ENSEC @ + SWAP -
    THEN ;

VARIABLE _VMRW-CHUNK
: _VMRW-HEAD  ( -- )
    _VMRW-POS @ _VMP-SECTOR MOD  DUP 0= IF DROP EXIT THEN
    _VMRW-SCR @ _VMRW-DSEC 1 _VMP-VOL-READ ?DUP IF THROW THEN
    _VMP-SECTOR OVER -  _VMRW-REM @ MIN  _VMRW-CHUNK !
    _VMRW-BUF @  OVER _VMRW-SCR @ +  _VMRW-CHUNK @  CMOVE
    DROP
    _VMRW-SCR @ _VMRW-DSEC 1 _VMP-VOL-WRITE _VMRW-IOR !
    _VMP-IO-COMPLETED @ IF
        _VMRW-CHUNK @ DUP _VMRW-BUF +!  DUP _VMRW-POS +!
        DUP _VMRW-ACT +!  NEGATE _VMRW-REM +!
    THEN
    _VMRW-IOR @ ?DUP IF THROW THEN ;

VARIABLE _VMRW-BATCH
: _VMRW-FULL  ( -- )
    _VMRW-REM @ _VMP-SECTOR / _VMRW-FULL-LEFT !
    BEGIN _VMRW-FULL-LEFT @ 0> WHILE
        _VMRW-FULL-LEFT @ 255 MIN _VMRW-RUN-SECS MIN _VMRW-BATCH !
        _VMRW-BUF @ _VMRW-DSEC _VMRW-BATCH @ _VMP-VOL-WRITE
        _VMRW-IOR !
        _VMP-IO-COMPLETED @ _VMP-SECTOR *
        DUP _VMRW-BUF +!
        DUP _VMRW-POS +!
        DUP _VMRW-ACT +!
        NEGATE _VMRW-REM +!
        _VMP-IO-COMPLETED @ NEGATE _VMRW-FULL-LEFT +!
        _VMRW-IOR @ ?DUP IF THROW THEN
    REPEAT ;

: _VMRW-TAIL  ( -- )
    _VMRW-REM @ 0= IF EXIT THEN
    _VMRW-SCR @ _VMRW-DSEC 1 _VMP-VOL-READ ?DUP IF THROW THEN
    _VMRW-BUF @  _VMRW-SCR @  _VMRW-REM @  CMOVE
    _VMRW-SCR @ _VMRW-DSEC 1 _VMP-VOL-WRITE _VMRW-IOR !
    _VMP-IO-COMPLETED @ IF
        _VMRW-REM @ DUP _VMRW-ACT +!
        DUP _VMRW-BUF +!  _VMRW-POS +!
        0 _VMRW-REM !
    THEN
    _VMRW-IOR @ ?DUP IF THROW THEN ;

: _VMRW-TRANSFER  ( -- )
    _VMRW-HEAD _VMRW-FULL _VMRW-TAIL ;

: _VMRW-PUBLISH  ( -- )
    _VMRW-ACT @ 0= IF EXIT THEN
    \ used_bytes = max(old, offset + bytes durably accepted by volume)
    _VMRW-OFF @ _VMRW-ACT @ +
    _VMRW-IN @ IN.BID @ _VMRW-CTX @ _VMP-DIRENT
    DUP _VMP-DE.USED ROT MAX OVER 28 + L! DROP
    -1 _VMRW-CTX @ _VMP-C.DDIR + !
    _VMRW-IN @ IN.BID @ _VMRW-CTX @ _VMP-DIRENT _VMP-DE.USED
    _VMRW-IN @ IN.SIZE-LO !
    VFS-IF-DIRTY _VMRW-IN @ IN.FLAGS DUP @ ROT OR SWAP ! ;

: _VMP-WRITE  ( buf len offset inode vfs -- actual ior )
    DUP _VMP-READY? 0= IF 2DROP 2DROP DROP 0 VFS-E-BUSY EXIT THEN
    _VMRW-V !  _VMRW-IN !  _VMRW-OFF !  _VMRW-LEN !  _VMRW-BUF !
    _VMRW-V @ _VMP-IO-V !
    _VMRW-OFF @ 0< _VMRW-LEN @ 0< OR IF 0 VFS-E-INVALID EXIT THEN
    _VMRW-LEN @ 0= IF 0 0 EXIT THEN
    _VMRW-V @ V.BCTX @  _VMRW-CTX !
    _VMRW-CTX @ _VMP-C.SCRATCH +  _VMRW-SCR !
    _VMRW-IN @ IN.BID @ _VMRW-CTX @ _VMP-DIRENT
    _VMP-DE.USED _VMRW-OLD !
    0 _VMRW-ACT !
    \ Grow before clamping so ordinary writes are not limited by the
    \ file's creation-time allocation.
    _VMRW-OFF @ _VMRW-LEN @ +
    _VMRW-IN @ _VMRW-V @ _VMP-ENSURE ?DUP IF 0 SWAP EXIT THEN
    _VMRW-IN @ IN.BDATA @      _VMRW-SSEC !
    _VMRW-IN @ IN.BDATA 8 + @  _VMRW-NSEC !
    _VMRW-IN @ IN.BID @ _VMRW-CTX @ _VMP-DIRENT
    DUP _VMP-DE.EXT1S _VMRW-ESEC !
        _VMP-DE.EXT1C _VMRW-ENSEC !
    _VMRW-OFF @ _VMRW-OLD @ > IF
        _VMRW-OLD @ _VMRW-OFF @ _VMRW-OLD @ -
        _VMRW-IN @ _VMRW-V @ _VMP-ZERO-VISIBLE
        ?DUP IF 0 SWAP EXIT THEN
    THEN
    \ If growth failed, retain VFS partial-write semantics.
    _VMRW-NSEC @ _VMRW-ENSEC @ + _VMP-SECTOR *  ( capacity )
    _VMRW-OFF @ _VMRW-LEN @ +  OVER > IF
        \ Clamp to capacity
        _VMRW-OFF @ -  0 MAX  _VMRW-LEN !
    ELSE DROP THEN
    _VMRW-OFF @  _VMRW-POS !
    _VMRW-LEN @  _VMRW-REM !
    ['] _VMRW-TRANSFER CATCH _VMRW-IOR !
    _VMRW-PUBLISH
    _VMRW-ACT @ _VMRW-IOR @ _VMP-PARTIAL-IOR ;

\ =====================================================================
\  Sync  ( inode vfs -- ior )
\ =====================================================================
\
\  Publish allocation claims, directory authority, and deferred frees in that
\  order, with a checked durability boundary between each phase.

VARIABLE _VMSY-V
VARIABLE _VMSY-CTX
VARIABLE _VMSY-IN

: _VMP-SYNC  ( inode vfs -- ior )
    DUP _VMP-READY? 0= IF 2DROP VFS-E-BUSY EXIT THEN
    _VMSY-V !  _VMSY-IN !
    _VMSY-V @ _VMP-IO-V !
    _VMSY-V @ V.BCTX @  _VMSY-CTX !
    _VMSY-CTX @ 0= IF VFS-E-BUSY EXIT THEN
    \ Reflect mutable inode metadata, notably rename, into its current
    \ directory slot before flushing the global cache.
    _VMSY-IN @ DUP 0<> IF
        DUP _VMSY-V @ V.ROOT @ <> IF
            DUP IN.BID @ _VMSY-CTX @ _VMP-DIRENT
            DUP 24 0 FILL
            OVER IN.NAME @ _VFS-STR-GET _VMP-NAME-MAX MIN
            >R OVER R> CMOVE
            0 OVER 40 + L!              \ content changed: CRC unknown
            DROP DROP
            -1 _VMSY-CTX @ _VMP-C.DDIR + !
        ELSE
            DROP
        THEN
    ELSE
        DROP
    THEN
    _VMSY-CTX @ _VMP-SETTLE-METADATA ;

\ =====================================================================
\  Create  ( inode vfs -- ior )
\ =====================================================================
\
\  Allocate a directory slot and disk sectors for a newly created
\  inode.  The VFS layer has already allocated the inode and set
\  its name; we fill in the on-disk structures.

VARIABLE _VMCR-IN
VARIABLE _VMCR-V
VARIABLE _VMCR-CTX
VARIABLE _VMCR-SLOT
VARIABLE _VMCR-NSEC
VARIABLE _VMFS-CTX

\ A directory slot is free while its name is empty.
: _VMP-SLOT-FREE?  ( slot ctx -- flag )  _VMP-DIRENT C@ 0= ;

: _VMP-FIND-FREE-SLOT  ( ctx -- slot | -1 )
    _VMFS-CTX ! -1
    _VMP-MAX-FILES 0 DO
        I _VMFS-CTX @ _VMP-SLOT-FREE? IF
            DROP I LEAVE
        THEN
    LOOP ;

: _VMP-CREATE  ( inode vfs -- ior )
    DUP _VMP-READY? 0= IF 2DROP VFS-E-BUSY EXIT THEN
    _VMCR-V !  _VMCR-IN !
    _VMCR-V @ _VMP-IO-V !
    _VMCR-V @ V.BCTX @  _VMCR-CTX !
    _VMCR-IN @ IN.NAME @ _VFS-STR-GET NIP _VMP-NAME-MAX > IF
        VFS-E-NAMETOOLONG EXIT
    THEN
    \ Find free dir slot
    _VMCR-CTX @ _VMP-FIND-FREE-SLOT  _VMCR-SLOT !
    _VMCR-SLOT @ -1 = IF VFS-E-NOSPC EXIT THEN  \ directory full
    \ Determine sector allocation
    _VMCR-IN @ IN.TYPE @ VFS-T-DIR = IF
        0 _VMCR-NSEC !   \ directories don't get data sectors
    ELSE
        \ Start small; _VMP-WRITE grows into one or two extents.
        1 _VMCR-NSEC !
        _VMCR-NSEC @ _VMCR-CTX @  _VMP-FIND-FREE  ( sector | -1 )
        DUP -1 = IF
            DROP VFS-E-NOSPC EXIT
        THEN
        DUP _VMCR-NSEC @ _VMCR-CTX @ _VMP-ZERO-RUN
        ?DUP IF NIP EXIT THEN
        DUP _VMCR-NSEC @ _VMCR-CTX @ _VMP-RUN-SET
        ?DUP IF NIP EXIT THEN
        _VMCR-IN @ IN.BDATA !           \ bdata-0 = start_sector
        _VMCR-NSEC @  _VMCR-IN @ IN.BDATA 8 + !  \ bdata-1 = sec_count
        -1 _VMCR-CTX @ _VMP-C.DBMAP + !   \ bitmap dirty
    THEN
    \ Build directory entry
    _VMCR-SLOT @  _VMCR-CTX @  _VMP-DIRENT  ( de )
    DUP _VMP-ENTRY-SIZE 0 FILL
    \ Copy name from inode's string handle
    _VMCR-IN @ IN.NAME @  _VFS-STR-GET     ( de addr len )
    _VMP-NAME-MAX MIN                       ( de addr len' )
    >R OVER R> CMOVE                        ( de )
    \ Set fields
    _VMCR-IN @ IN.BDATA @   OVER 24 + W!   \ start_sector
    _VMCR-NSEC @             OVER 26 + W!   \ sec_count
    0                        OVER 28 + L!   \ used_bytes = 0
    _VMCR-IN @ IN.TYPE @ VFS-T-DIR = IF
        _VMP-T-DIR
    ELSE
        _VMP-T-RAW
    THEN                     OVER 32 + C!   \ type
    0                        OVER 33 + C!   \ flags
    \ Parent: find the parent inode's binding-id
    _VMCR-IN @ IN.PARENT @  DUP 0<> IF
        DUP  _VMCR-V @ V.ROOT @  = IF
            DROP _VMP-ROOT-PARENT
        ELSE
            IN.BID @
        THEN
    ELSE
        DROP _VMP-ROOT-PARENT
    THEN                     OVER 34 + C!   \ parent slot
    DROP
    \ Set inode binding-id = slot
    _VMCR-SLOT @  _VMCR-IN @ IN.BID !
    \ Mark dir dirty
    -1 _VMCR-CTX @ _VMP-C.DDIR + !
    0 ;

\ =====================================================================
\  Delete  ( inode vfs -- ior )
\ =====================================================================

VARIABLE _VMDL-IN
VARIABLE _VMDL-V
VARIABLE _VMDL-CTX

: _VMP-DELETE  ( inode vfs -- ior )
    DUP _VMP-READY? 0= IF 2DROP VFS-E-BUSY EXIT THEN
    _VMDL-V !  _VMDL-IN !
    \ A directory slot is MP64FS's only persistent identity.  It has no
    \ generation, so freeing/reusing it while an old FD survives would alias
    \ that FD to a different file.  Fail before changing either cache.
    _VMDL-IN @ D.VNODE @ VN.OPEN-REFS @ IF VFS-E-BUSY EXIT THEN
    _VMDL-V @ V.BCTX @  _VMDL-CTX !
    \ Keep bitmap ownership until the cleared directory entry is durable.
    \ Validate every pending range before changing the first pending bit.
    _VMDL-IN @ IN.BDATA @
    _VMDL-IN @ IN.BDATA 8 + @
    _VMDL-CTX @ _VMP-PFREE-RANGE-VALID?
    0= IF VFS-E-CORRUPT EXIT THEN
    _VMDL-IN @ IN.BID @ _VMDL-CTX @ _VMP-DIRENT
    DUP _VMP-DE.EXT1S
    SWAP _VMP-DE.EXT1C
    _VMDL-CTX @ _VMP-PFREE-RANGE-VALID?
    0= IF VFS-E-CORRUPT EXIT THEN
    _VMDL-IN @ IN.BDATA @
    _VMDL-IN @ IN.BDATA 8 + @
    _VMDL-CTX @ _VMP-RUN-DEFER-FREE
    ?DUP IF EXIT THEN
    _VMDL-IN @ IN.BID @ _VMDL-CTX @ _VMP-DIRENT
    DUP _VMP-DE.EXT1S
    SWAP _VMP-DE.EXT1C
    _VMDL-CTX @ _VMP-RUN-DEFER-FREE
    ?DUP IF EXIT THEN
    \ Clear directory entry
    _VMDL-IN @ IN.BID @  _VMDL-CTX @  _VMP-DIRENT
    _VMP-ENTRY-SIZE 0 FILL
    -1 _VMDL-CTX @ _VMP-C.DDIR + !      \ dir dirty
    0 ;

\ =====================================================================
\  Truncate  ( inode vfs -- ior )
\ =====================================================================
\
\  Resize the allocation and update used_bytes.  Files retain at least
\  one primary sector so a zero-length file remains writable.

VARIABLE _VMTR-IN
VARIABLE _VMTR-V
VARIABLE _VMTR-CTX
VARIABLE _VMTR-DE
VARIABLE _VMTR-WANT
VARIABLE _VMTR-PCOUNT
VARIABLE _VMTR-ESTART
VARIABLE _VMTR-ECOUNT
VARIABLE _VMTR-KEEP-E
VARIABLE _VMTR-OLD

: _VMP-SHRINK  ( bytes inode vfs -- ior )
    _VMTR-V ! _VMTR-IN !
    _VMP-SECTOR 1- + _VMP-SECTOR / 1 MAX _VMTR-WANT !
    _VMTR-V @ V.BCTX @ _VMTR-CTX !
    _VMTR-IN @ IN.BID @ _VMTR-CTX @ _VMP-DIRENT DUP _VMTR-DE !
    DUP _VMP-DE.COUNT _VMTR-PCOUNT !
    DUP _VMP-DE.EXT1S _VMTR-ESTART !
        _VMP-DE.EXT1C _VMTR-ECOUNT !
    _VMTR-WANT @ _VMTR-PCOUNT @ _VMTR-ECOUNT @ + >= IF 0 EXIT THEN
    _VMTR-WANT @ _VMTR-PCOUNT @ >= IF
        _VMTR-WANT @ _VMTR-PCOUNT @ - _VMTR-KEEP-E !
        _VMTR-ESTART @ _VMTR-KEEP-E @ +
        _VMTR-ECOUNT @ _VMTR-KEEP-E @ -
        _VMTR-CTX @ _VMP-RUN-DEFER-FREE
        ?DUP IF EXIT THEN
        _VMTR-KEEP-E @ DUP _VMTR-DE @ 46 + W!
        0= IF 0 _VMTR-DE @ 44 + W! THEN
    ELSE
        \ Both retirements must be admissible before either is pending.
        _VMTR-IN @ IN.BDATA @ _VMTR-WANT @ +
        _VMTR-PCOUNT @ _VMTR-WANT @ -
        _VMTR-CTX @ _VMP-PFREE-RANGE-VALID?
        0= IF VFS-E-CORRUPT EXIT THEN
        _VMTR-ESTART @ _VMTR-ECOUNT @
        _VMTR-CTX @ _VMP-PFREE-RANGE-VALID?
        0= IF VFS-E-CORRUPT EXIT THEN
        _VMTR-IN @ IN.BDATA @ _VMTR-WANT @ +
        _VMTR-PCOUNT @ _VMTR-WANT @ -
        _VMTR-CTX @ _VMP-RUN-DEFER-FREE
        ?DUP IF EXIT THEN
        _VMTR-ESTART @ _VMTR-ECOUNT @
            _VMTR-CTX @ _VMP-RUN-DEFER-FREE
        ?DUP IF EXIT THEN
        _VMTR-WANT @ DUP _VMTR-IN @ IN.BDATA 8 + !
            _VMTR-DE @ 26 + W!
        0 _VMTR-DE @ 44 + W!
        0 _VMTR-DE @ 46 + W!
    THEN
    -1 _VMTR-CTX @ _VMP-C.DDIR + ! 0 ;

: _VMP-TRUNCATE  ( inode vfs -- ior )
    DUP _VMP-READY? 0= IF 2DROP VFS-E-BUSY EXIT THEN
    _VMTR-V ! _VMTR-IN !
    _VMTR-V @ _VMP-IO-V !
    _VMTR-IN @ IN.BID @ _VMTR-V @ V.BCTX @ _VMP-DIRENT
    _VMP-DE.USED _VMTR-OLD !
    _VMTR-IN @ IN.SIZE-LO @ _VMTR-IN @ _VMTR-V @ _VMP-ENSURE
    ?DUP IF EXIT THEN
    _VMTR-IN @ IN.SIZE-LO @ _VMTR-OLD @ > IF
        _VMTR-OLD @ _VMTR-IN @ IN.SIZE-LO @ _VMTR-OLD @ -
        _VMTR-IN @ _VMTR-V @ _VMP-ZERO-VISIBLE
        ?DUP IF EXIT THEN
    THEN
    _VMTR-IN @ IN.SIZE-LO @ _VMTR-IN @ _VMTR-V @ _VMP-SHRINK
    ?DUP IF EXIT THEN
    _VMTR-IN @ IN.BID @ _VMTR-V @ V.BCTX @ _VMP-DIRENT
    _VMTR-IN @ IN.SIZE-LO @ OVER 28 + L!
    DROP
    -1 _VMTR-V @ V.BCTX @ _VMP-C.DDIR + !
    0 ;

\ =====================================================================
\  Rename  ( new-a new-u inode new-parent victim flags vfs -- ior )
\ =====================================================================

VARIABLE _VMRN-A
VARIABLE _VMRN-U
VARIABLE _VMRN-IN
VARIABLE _VMRN-PARENT
VARIABLE _VMRN-VICTIM
VARIABLE _VMRN-V
VARIABLE _VMRN-CTX
VARIABLE _VMRN-PID

: _VMP-RENAME  ( new-a new-u inode new-parent victim flags vfs -- ior )
    _VMRN-V ! DROP _VMRN-VICTIM ! _VMRN-PARENT ! _VMRN-IN !
    _VMRN-U ! _VMRN-A !
    _VMRN-V @ _VMP-READY? 0= IF VFS-E-BUSY EXIT THEN
    _VMRN-U @ 0= IF VFS-E-INVALID EXIT THEN
    _VMRN-U @ _VMP-NAME-MAX > IF VFS-E-NAMETOOLONG EXIT THEN
    _VMRN-PARENT @ IN.TYPE @ VFS-T-DIR <> IF VFS-E-NOTDIR EXIT THEN
    _VMRN-PARENT @ _VMRN-V @ V.ROOT @ = IF
        _VMP-ROOT-PARENT
    ELSE
        _VMRN-PARENT @ IN.BID @ DUP _VMP-MAX-FILES >= IF
            DROP VFS-E-CORRUPT EXIT
        THEN
    THEN _VMRN-PID !
    _VMRN-V @ V.BCTX @ _VMRN-CTX !
    \ Replacement is safe after all source checks: freeing the victim and
    \ publishing the source name/parent only dirties the same cached
    \ metadata transaction that SYNCFS later orders and flushes.
    _VMRN-VICTIM @ ?DUP IF
        _VMRN-V @ _VMP-DELETE ?DUP IF EXIT THEN
    THEN
    _VMRN-IN @ IN.BID @ _VMRN-CTX @ _VMP-DIRENT
    24 0 FILL
    _VMRN-A @
    _VMRN-IN @ IN.BID @ _VMRN-CTX @ _VMP-DIRENT
    _VMRN-U @ CMOVE
    _VMRN-PID @
    _VMRN-IN @ IN.BID @ _VMRN-CTX @ _VMP-DIRENT 34 + C!
    -1 _VMRN-CTX @ _VMP-C.DDIR + !
    0 ;

\ =====================================================================
\  Unmount and operation-table adapters
\ =====================================================================

: _VMP-SYNCFS  ( vfs -- ior )       0 SWAP _VMP-SYNC ;
: _VMP-FSYNC   ( inode vfs -- ior ) _VMP-SYNC ;

\ STATFS: 512-byte blocks, of which the bitmap's clear ones are free, one
\ directory of 128 entries, and names of at most 23 bytes.
VARIABLE _VMSF-OUT
VARIABLE _VMSF-CTX

: _VMP-STATFS  ( buffer bytes vfs -- ior )
    NIP DUP _VMP-READY? 0= IF 2DROP VFS-E-BUSY EXIT THEN
    V.BCTX @ _VMSF-CTX !  _VMSF-OUT !
    _VMSF-OUT @ VFS-STATFS-SIZE 0 FILL
    _VMP-SECTOR _VMSF-OUT @ VSF.BSIZE !
    _VMP-SECTOR _VMSF-OUT @ VSF.FRSIZE !
    _VMSF-CTX @ _VMP-C.TOTAL + @ DUP _VMSF-OUT @ VSF.BLOCKS !
    _VMSF-CTX @ _VMP-BITSET BITSET-COUNT-SET? 0= IF
        2DROP VFS-E-CORRUPT EXIT
    THEN
    - DUP _VMSF-OUT @ VSF.BFREE !  _VMSF-OUT @ VSF.BAVAIL !
    _VMP-MAX-FILES _VMSF-OUT @ VSF.FILES !
    0 _VMP-MAX-FILES 0 DO I _VMSF-CTX @ _VMP-SLOT-FREE? IF 1+ THEN LOOP
    _VMSF-OUT @ VSF.FFREE !
    _VMP-NAME-MAX _VMSF-OUT @ VSF.NAMEMAX !
    0 ;

VARIABLE _VMP-UM-V
: _VMP-UNMOUNT  ( flags vfs -- ior )
    _VMP-UM-V ! DROP
    _VMP-UM-V @ V.BCTX @ 0= IF 0 EXIT THEN
    0 _VMP-UM-V @ _VMP-SYNC ?DUP IF EXIT THEN
    0 _VMP-UM-V @ V.BCTX !
    0 ;

\ =====================================================================
\  Validated binding descriptor
\ =====================================================================

VFS-CAP-PROBE VFS-CAP-MOUNT OR VFS-CAP-UNMOUNT OR
VFS-CAP-READDIR OR VFS-CAP-OPEN OR VFS-CAP-RELEASE OR
VFS-CAP-READ OR VFS-CAP-WRITE OR
VFS-CAP-CREATE OR VFS-CAP-MKDIR OR
VFS-CAP-UNLINK OR VFS-CAP-RMDIR OR
VFS-CAP-RENAME OR VFS-CAP-TRUNCATE OR VFS-CAP-GETATTR OR
VFS-CAP-SYNCFS OR VFS-CAP-FSYNC OR VFS-CAP-STATFS OR
VFS-CAP-ATOMIC-RENAME OR VFS-CAP-CROSSDIR-RENAME OR
VFS-CAP-RENAME-REPLACE OR
CONSTANT VMP-CAPS

CREATE VMP-OPS  VFS-OPS-SIZE ALLOT
VMP-OPS VFS-OPS-SIZE 0 FILL
' _VMP-PROBE-VOLUME VMP-OPS VFS-OP-PROBE    CELLS + !
' VMP-INIT       VMP-OPS VFS-OP-MOUNT    CELLS + !
' _VMP-UNMOUNT   VMP-OPS VFS-OP-UNMOUNT  CELLS + !
' _VMP-READDIR   VMP-OPS VFS-OP-READDIR  CELLS + !
' _VMP-OPEN      VMP-OPS VFS-OP-OPEN     CELLS + !
' _VMP-RELEASE   VMP-OPS VFS-OP-RELEASE  CELLS + !
' _VMP-READ      VMP-OPS VFS-OP-READ     CELLS + !
' _VMP-WRITE     VMP-OPS VFS-OP-WRITE    CELLS + !
' _VMP-CREATE    VMP-OPS VFS-OP-CREATE   CELLS + !
' _VMP-CREATE    VMP-OPS VFS-OP-MKDIR    CELLS + !
' _VMP-DELETE    VMP-OPS VFS-OP-UNLINK   CELLS + !
' _VMP-DELETE    VMP-OPS VFS-OP-RMDIR    CELLS + !
' _VMP-RENAME    VMP-OPS VFS-OP-RENAME   CELLS + !
' _VMP-TRUNCATE  VMP-OPS VFS-OP-TRUNCATE CELLS + !
' _VMP-GETATTR   VMP-OPS VFS-OP-GETATTR  CELLS + !
' _VMP-SYNCFS    VMP-OPS VFS-OP-SYNCFS   CELLS + !
' _VMP-FSYNC     VMP-OPS VFS-OP-FSYNC    CELLS + !
' _VMP-STATFS    VMP-OPS VFS-OP-STATFS   CELLS + !

CREATE VMP-BINDING
VFS-BINDING-MAGIC ,
VFS-BINDING-ABI-MAJOR ,
VFS-BINDING-ABI-MINOR ,
VFS-BINDING-DESC-SIZE ,
VFS-OPS-SIZE ,
VMP-CAPS ,
VFS-BF-NEEDS-VOLUME ,
VMP-OPS ,
0 , 0 ,

\ =====================================================================
\  Convenience: VMP-NEW  ( arena volume -- vfs ior )
\ =====================================================================
\
\  Create and mount a VFS instance bound to exactly this volume.

: VMP-NEW  ( arena volume -- vfs ior )
    VMP-BINDING SWAP VFS-NEW ;
