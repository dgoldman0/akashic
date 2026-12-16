\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ vfs-ext4-bitmap.f — exact ext4 allocation-bitmap admission
\
\ Internal dependency of the vfs-ext4.f public facade.

PROVIDED akashic-ext4-bitmap
REQUIRE ../../../bitset.f
REQUIRE vfs-ext4-admission.f
REQUIRE vfs-ext4-descriptor.f

\ =====================================================================
\  Exact group geometry
\ =====================================================================

VARIABLE _EXT4-GBC-GROUP
VARIABLE _EXT4-GBC-CTX
VARIABLE _EXT4-GBC-START

: _EXT4-GROUP-BLOCK-COUNT  ( group ctx -- blocks ior )
    _EXT4-GBC-CTX ! DUP _EXT4-GBC-GROUP !
    _EXT4-GBC-CTX @ 0= IF DROP 0 VFS-E-INVALID EXIT THEN
    _EXT4-GBC-GROUP @
    _EXT4-GBC-CTX @ _EXT4-C.GROUPS + @ U< 0= IF
        DROP 0 EXT4-D-BOUNDS _EXT4-CORRUPT EXIT
    THEN
    DROP
    _EXT4-GBC-GROUP @ _EXT4-GBC-CTX @ _EXT4-C.BPG + @ _EXT4-UMUL?
    DUP IF NIP 0 SWAP EXIT THEN DROP
    _EXT4-GBC-CTX @ _EXT4-C.FIRST + @ _EXT4-UADD?
    DUP IF NIP 0 SWAP EXIT THEN DROP DUP _EXT4-GBC-START !
    _EXT4-GBC-CTX @ _EXT4-C.BLOCKS + @ U< 0= IF
        0 EXT4-D-BOUNDS _EXT4-CORRUPT EXIT
    THEN
    _EXT4-GBC-CTX @ _EXT4-C.BLOCKS + @ _EXT4-GBC-START @ -
    _EXT4-GBC-CTX @ _EXT4-C.BPG + @ MIN 0 ;

VARIABLE _EXT4-GIC-GROUP
VARIABLE _EXT4-GIC-CTX
VARIABLE _EXT4-GIC-FIRST

: _EXT4-GROUP-INODE-COUNT  ( group ctx -- inodes ior )
    _EXT4-GIC-CTX ! DUP _EXT4-GIC-GROUP !
    _EXT4-GIC-CTX @ 0= IF DROP 0 VFS-E-INVALID EXIT THEN
    _EXT4-GIC-GROUP @
    _EXT4-GIC-CTX @ _EXT4-C.GROUPS + @ U< 0= IF
        DROP 0 EXT4-D-BOUNDS _EXT4-CORRUPT EXIT
    THEN
    DROP
    _EXT4-GIC-GROUP @ _EXT4-GIC-CTX @ _EXT4-C.IPG + @ _EXT4-UMUL?
    DUP IF NIP 0 SWAP EXIT THEN DROP DUP _EXT4-GIC-FIRST !
    _EXT4-GIC-CTX @ _EXT4-C.INODES + @ U< 0= IF
        0 EXT4-D-BOUNDS _EXT4-CORRUPT EXIT
    THEN
    _EXT4-GIC-CTX @ _EXT4-C.INODES + @ _EXT4-GIC-FIRST @ -
    _EXT4-GIC-CTX @ _EXT4-C.IPG + @ MIN 0 ;

VARIABLE _EXT4-GBR-GROUP
VARIABLE _EXT4-GBR-CTX
VARIABLE _EXT4-GBR-COUNT

\ Return the exact half-open physical interval owned by one block group.
\ Reuse the canonical short-last-group calculation and keep every address
\ operation checked so sizing cannot wrap malformed geometry into a match.
: _EXT4-GROUP-BLOCK-RANGE  ( group ctx -- first count ior )
    _EXT4-GBR-CTX ! _EXT4-GBR-GROUP !
    _EXT4-GBR-GROUP @ _EXT4-GBR-CTX @ _EXT4-GROUP-BLOCK-COUNT
    DUP IF NIP 0 0 ROT EXIT THEN DROP _EXT4-GBR-COUNT !
    _EXT4-GBR-GROUP @
    _EXT4-GBR-CTX @ _EXT4-C.BPG + @ _EXT4-UMUL?
    DUP IF NIP 0 0 ROT EXIT THEN DROP
    _EXT4-GBR-CTX @ _EXT4-C.FIRST + @ _EXT4-UADD?
    DUP IF NIP 0 0 ROT EXIT THEN DROP
    _EXT4-GBR-COUNT @ 0 ;

\ =====================================================================
\  Authenticated bitmap reads and raw allocation evidence
\ =====================================================================

: _EXT4-BLOCK-BITMAP-CRC  ( bitmap ctx -- crc ior )
    DUP _EXT4-C.SEED + @ _EXT4-CRC-START
    _EXT4-C.BPG + @ 8 / _EXT4-CRC-ADD ?DUP IF 0 SWAP EXIT THEN
    _EXT4-CRC@ 0 ;

: _EXT4-INODE-BITMAP-CRC  ( bitmap ctx -- crc ior )
    DUP _EXT4-C.SEED + @ _EXT4-CRC-START
    _EXT4-C.IPG + @ 8 / _EXT4-CRC-ADD ?DUP IF 0 SWAP EXIT THEN
    _EXT4-CRC@ 0 ;

VARIABLE _EXT4-LBB-GROUP
VARIABLE _EXT4-LBB-CTX
VARIABLE _EXT4-LBB-HOME
VARIABLE _EXT4-LBB-STORED

: _EXT4-LOAD-BLOCK-BITMAP  ( group ctx -- bitmap-home ior )
    _EXT4-LBB-CTX ! DUP _EXT4-LBB-GROUP !
    _EXT4-LBB-GROUP @ _EXT4-LBB-CTX @ _EXT4-LOAD-DESC
    ?DUP IF NIP 0 SWAP EXIT THEN
    _EXT4-GD-FLAGS @ _EXT4-BG-BLOCK-UNINIT AND IF
        DROP 0 EXT4-D-BITMAP-CHECKSUM _EXT4-CORRUPT EXIT
    THEN
    DROP
    _EXT4-LBB-CTX @ _EXT4-C.DESC + DUP
    _EXT4-GD.BLOCK-BITMAP-LO + L@ DUP _EXT4-LBB-HOME !
    SWAP _EXT4-GD.BLOCK-CSUM-LO + W@
    _EXT4-LBB-CTX @ _EXT4-C.DESC + _EXT4-GD.BLOCK-CSUM-HI + W@
    16 LSHIFT OR _EXT4-LBB-STORED ! DROP
    _EXT4-LBB-HOME @ _EXT4-LBB-CTX @ _EXT4-READ-VIEWED
    ?DUP IF 0 SWAP EXIT THEN
    _EXT4-LBB-CTX @ _EXT4-C.BLOCK + _EXT4-LBB-CTX @
    _EXT4-BLOCK-BITMAP-CRC ?DUP IF NIP 0 SWAP EXIT THEN
    _EXT4-LBB-STORED @ <> IF
        0 EXT4-D-BITMAP-CHECKSUM _EXT4-CORRUPT EXIT
    THEN
    _EXT4-LBB-HOME @ 0 ;

VARIABLE _EXT4-LIB-GROUP
VARIABLE _EXT4-LIB-CTX
VARIABLE _EXT4-LIB-HOME
VARIABLE _EXT4-LIB-STORED

: _EXT4-LOAD-INODE-BITMAP  ( group ctx -- bitmap-home ior )
    _EXT4-LIB-CTX ! DUP _EXT4-LIB-GROUP !
    _EXT4-LIB-GROUP @ _EXT4-LIB-CTX @ _EXT4-LOAD-DESC
    ?DUP IF NIP 0 SWAP EXIT THEN
    _EXT4-GD-FLAGS @ _EXT4-BG-INODE-UNINIT AND IF
        DROP 0 EXT4-D-BITMAP-CHECKSUM _EXT4-CORRUPT EXIT
    THEN
    DROP
    _EXT4-LIB-CTX @ _EXT4-C.DESC + DUP
    _EXT4-GD.INODE-BITMAP-LO + L@ DUP _EXT4-LIB-HOME !
    SWAP _EXT4-GD.INODE-CSUM-LO + W@
    _EXT4-LIB-CTX @ _EXT4-C.DESC + _EXT4-GD.INODE-CSUM-HI + W@
    16 LSHIFT OR _EXT4-LIB-STORED ! DROP
    _EXT4-LIB-HOME @ _EXT4-LIB-CTX @ _EXT4-READ-BLOCK
    ?DUP IF 0 SWAP EXIT THEN
    _EXT4-LIB-CTX @ _EXT4-C.BLOCK + _EXT4-LIB-CTX @
    _EXT4-INODE-BITMAP-CRC ?DUP IF NIP 0 SWAP EXIT THEN
    _EXT4-LIB-STORED @ <> IF
        0 EXT4-D-BITMAP-CHECKSUM _EXT4-CORRUPT EXIT
    THEN
    _EXT4-LIB-HOME @ 0 ;

\ =====================================================================
\  Lazy BLOCK_UNINIT bitmaps
\ =====================================================================

VARIABLE _EXT4-UB-GROUP
VARIABLE _EXT4-UB-BUF
VARIABLE _EXT4-UB-CTX
VARIABLE _EXT4-UB-FIRST
VARIABLE _EXT4-UB-COUNT
VARIABLE _EXT4-UB-SPAN

\ Mark the part of one metadata interval that falls inside the group.
: _EXT4-UB-MARK  ( first count -- ior )
    OVER + _EXT4-UB-FIRST @ _EXT4-UB-COUNT @ + MIN
    SWAP _EXT4-UB-FIRST @ MAX
    2DUP U> 0= IF 2DROP 0 EXIT THEN
    TUCK - SWAP _EXT4-UB-FIRST @ - SWAP
    _EXT4-UB-BUF @ _EXT4-UB-COUNT @ 2SWAP BITSET-RANGE-SET? 0= IF
        EXT4-D-BOUNDS _EXT4-CORRUPT EXIT
    THEN
    0 ;

\ Build the bitmap a BLOCK_UNINIT group stands for, as the kernel's
\ ext4_init_block_bitmap does: the backup superblock, descriptor table and
\ reserved descriptor blocks when sparse_super puts a copy in the group,
\ every bitmap and inode table that a descriptor places inside it, and set
\ padding past a short last group.  The descriptor's free count must equal
\ the clear bits that leaves, or the group's accounting is corrupt and
\ nothing may be allocated from it.  BUFFER holds one filesystem block.
: _EXT4-BUILD-UNINIT-BLOCK-BITMAP  ( group buffer ctx -- ior )
    _EXT4-UB-CTX ! _EXT4-UB-BUF ! _EXT4-UB-GROUP !
    _EXT4-UB-GROUP @ _EXT4-UB-CTX @ _EXT4-GROUP-BLOCK-RANGE
    ?DUP IF NIP NIP EXIT THEN
    _EXT4-UB-COUNT ! _EXT4-UB-FIRST !
    _EXT4-UB-BUF @ _EXT4-UB-CTX @ _EXT4-C.BSIZE + @ 0 FILL
    _EXT4-UB-GROUP @ _EXT4-SPARSE-GROUP? IF
        _EXT4-UB-FIRST @
        _EXT4-UB-GROUP @ _EXT4-UB-CTX @ _EXT4-BACKUP-END OVER -
        _EXT4-UB-MARK ?DUP IF EXIT THEN
    THEN
    _EXT4-UB-CTX @ _EXT4-C.GROUPS + @ 0 ?DO
        I _EXT4-UB-CTX @ _EXT4-LOAD-DESC ?DUP IF UNLOOP EXIT THEN
        _EXT4-GD-SPAN @ _EXT4-UB-SPAN !
        _EXT4-UB-CTX @ _EXT4-C.DESC + _EXT4-GD.BLOCK-BITMAP-LO + L@ 1
        _EXT4-UB-MARK ?DUP IF UNLOOP EXIT THEN
        _EXT4-UB-CTX @ _EXT4-C.DESC + _EXT4-GD.INODE-BITMAP-LO + L@ 1
        _EXT4-UB-MARK ?DUP IF UNLOOP EXIT THEN
        _EXT4-UB-CTX @ _EXT4-C.DESC + _EXT4-GD.INODE-TABLE-LO + L@
        _EXT4-UB-SPAN @ _EXT4-UB-MARK ?DUP IF UNLOOP EXIT THEN
    LOOP
    _EXT4-UB-BUF @ _EXT4-UB-CTX @ _EXT4-C.BSIZE + @ 8 *
    _EXT4-UB-COUNT @ OVER OVER - BITSET-RANGE-SET? 0= IF
        EXT4-D-BOUNDS _EXT4-CORRUPT EXIT
    THEN
    _EXT4-UB-GROUP @ _EXT4-UB-CTX @ _EXT4-LOAD-DESC ?DUP IF EXIT THEN
    _EXT4-UB-BUF @ _EXT4-UB-COUNT @ BITSET-COUNT-SET? 0= IF
        DROP EXT4-D-BOUNDS _EXT4-CORRUPT EXIT
    THEN
    _EXT4-UB-COUNT @ SWAP -
    _EXT4-UB-CTX @ _EXT4-C.DESC + DUP _EXT4-GD.FREE-BLOCKS-LO + W@
    SWAP _EXT4-GD.FREE-BLOCKS-HI + W@ 16 LSHIFT OR <> IF
        EXT4-D-GEOMETRY _EXT4-CORRUPT EXIT
    THEN
    0 ;

VARIABLE _EXT4-US-BLOCK
VARIABLE _EXT4-US-GROUP
VARIABLE _EXT4-US-CTX

\ Whether BLOCK of BLOCK_UNINIT group GROUP, whose descriptor is the one
\ loaded, is set in the bitmap the group stands for, as the kernel's
\ ext4_init_block_bitmap sets it: the backup superblock, descriptor table
\ and reserved descriptor blocks of a sparse group, and the group's own
\ bitmaps and inode table where they lie in it.  The answer takes no read.
\ _EXT4-BUILD-UNINIT-BLOCK-BITMAP also sets a bitmap or inode table that
\ another group's descriptor places here, which mke2fs never leaves in an
\ uninitialized group, so this answer is never the more permissive.
: _EXT4-UNINIT-BLOCK-SET?  ( block group ctx -- set? ior )
    _EXT4-US-CTX ! _EXT4-US-GROUP ! _EXT4-US-BLOCK !
    _EXT4-US-GROUP @ _EXT4-SPARSE-GROUP? IF
        _EXT4-US-GROUP @ _EXT4-US-CTX @ _EXT4-GROUP-BLOCK-RANGE
        ?DUP IF NIP NIP FALSE SWAP EXIT THEN
        DROP _EXT4-US-BLOCK @ OVER - SWAP
        _EXT4-US-GROUP @ _EXT4-US-CTX @ _EXT4-BACKUP-END SWAP -
        U< IF TRUE 0 EXIT THEN
    THEN
    _EXT4-US-CTX @ _EXT4-C.DESC +
    DUP _EXT4-GD.BLOCK-BITMAP-LO + L@ _EXT4-US-BLOCK @ =
    OVER _EXT4-GD.INODE-BITMAP-LO + L@ _EXT4-US-BLOCK @ = OR
    SWAP _EXT4-GD.INODE-TABLE-LO + L@ _EXT4-US-BLOCK @ SWAP -
    _EXT4-GD-SPAN @ U< OR 0 ;

VARIABLE _EXT4-UR-FIRST
VARIABLE _EXT4-UR-COUNT
VARIABLE _EXT4-UR-GROUP
VARIABLE _EXT4-UR-CTX

\ Whether every block of the COUNT blocks from FIRST, all in BLOCK_UNINIT
\ group GROUP, is set in the bitmap the group stands for.
: _EXT4-UNINIT-RANGE-SET?  ( first count group ctx -- set? ior )
    _EXT4-UR-CTX ! _EXT4-UR-GROUP ! _EXT4-UR-COUNT ! _EXT4-UR-FIRST !
    _EXT4-UR-GROUP @ _EXT4-UR-CTX @ _EXT4-LOAD-DESC
    ?DUP IF FALSE SWAP EXIT THEN
    BEGIN _EXT4-UR-COUNT @ WHILE
        _EXT4-UR-FIRST @ _EXT4-UR-GROUP @ _EXT4-UR-CTX @
        _EXT4-UNINIT-BLOCK-SET? ?DUP IF NIP FALSE SWAP EXIT THEN
        0= IF FALSE 0 EXIT THEN
        1 _EXT4-UR-FIRST +! -1 _EXT4-UR-COUNT +!
    REPEAT
    TRUE 0 ;

VARIABLE _EXT4-UI-BUF
VARIABLE _EXT4-UI-CTX
VARIABLE _EXT4-UI-BYTES

\ Build the bitmap an INODE_UNINIT group stands for, as the kernel's
\ ext4_read_inode_bitmap does: every inode of the group clear, and every
\ bit after them set to the end of the block.  As in ext4_mark_bitmap_end,
\ the bits up to the next byte boundary are set one at a time and whole
\ bytes fill the rest.  BUFFER holds one filesystem block.
: _EXT4-BUILD-UNINIT-INODE-BITMAP  ( buffer ctx -- ior )
    _EXT4-UI-CTX ! _EXT4-UI-BUF !
    _EXT4-UI-CTX @ _EXT4-C.IPG + @ 7 + 8 / DUP _EXT4-UI-BYTES !
    _EXT4-UI-CTX @ _EXT4-C.BSIZE + @ U> IF
        EXT4-D-GEOMETRY _EXT4-CORRUPT EXIT
    THEN
    _EXT4-UI-BUF @ _EXT4-UI-BYTES @ 0 FILL
    _EXT4-UI-BUF @ _EXT4-UI-BYTES @ +
    _EXT4-UI-CTX @ _EXT4-C.BSIZE + @ _EXT4-UI-BYTES @ - 255 FILL
    _EXT4-UI-BUF @ _EXT4-UI-BYTES @ 8 *
    _EXT4-UI-CTX @ _EXT4-C.IPG + @
    _EXT4-UI-BYTES @ 8 * OVER - BITSET-RANGE-SET? 0= IF
        EXT4-D-BOUNDS _EXT4-CORRUPT EXIT
    THEN
    0 ;

VARIABLE _EXT4-BA-BLOCK
VARIABLE _EXT4-BA-CTX
VARIABLE _EXT4-BA-GROUP
VARIABLE _EXT4-BA-INDEX
VARIABLE _EXT4-BA-GROUP-BLOCKS

\ Whether the medium's block bitmap marks PHYSICAL-BLOCK allocated, or for a
\ BLOCK_UNINIT group the bitmap the group stands for (_EXT4-UNINIT-BLOCK-SET?),
\ in which only the group's static metadata is allocated, such as the
\ reserved descriptor blocks the resize inode maps in a sparse group.
: _EXT4-BLOCK-ALLOCATED?  ( physical-block ctx -- allocated? ior )
    _EXT4-BA-CTX ! DUP _EXT4-BA-BLOCK !
    DUP _EXT4-BA-CTX @ _EXT4-C.FIRST + @ U<
    SWAP _EXT4-BA-CTX @ _EXT4-C.BLOCKS + @ >= OR IF
        FALSE EXT4-D-BOUNDS _EXT4-CORRUPT EXIT
    THEN
    _EXT4-BA-BLOCK @ _EXT4-BA-CTX @ _EXT4-C.FIRST + @ -
    _EXT4-BA-CTX @ _EXT4-C.BPG + @ /MOD
    _EXT4-BA-GROUP ! _EXT4-BA-INDEX !
    _EXT4-BA-GROUP @ _EXT4-BA-CTX @ _EXT4-GROUP-BLOCK-COUNT
    DUP IF NIP FALSE SWAP EXIT THEN DROP _EXT4-BA-GROUP-BLOCKS !
    _EXT4-BA-GROUP @ _EXT4-BA-CTX @ _EXT4-LOAD-DESC
    ?DUP IF FALSE SWAP EXIT THEN
    _EXT4-GD-FLAGS @ _EXT4-BG-BLOCK-UNINIT AND IF
        _EXT4-BA-BLOCK @ _EXT4-BA-GROUP @ _EXT4-BA-CTX @
        _EXT4-UNINIT-BLOCK-SET? EXIT
    THEN
    _EXT4-BA-CTX @ _EXT4-C.DESC + _EXT4-GD.BLOCK-BITMAP-LO + L@
    _EXT4-BA-CTX @ _EXT4-READ-VIEWED ?DUP IF FALSE SWAP EXIT THEN
    _EXT4-BA-CTX @ _EXT4-C.BLOCK +
    _EXT4-BA-GROUP-BLOCKS @ _EXT4-BA-INDEX @ BITSET-TEST? 0= IF
        DROP FALSE EXT4-D-BOUNDS _EXT4-CORRUPT EXIT
    THEN
    0 ;
