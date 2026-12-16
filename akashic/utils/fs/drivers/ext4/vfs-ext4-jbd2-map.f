\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ vfs-ext4-jbd2-map.f — ext4 JBD2 logical-to-physical map services
\
\ Internal dependency of the vfs-ext4.f public facade.

PROVIDED akashic-ext4-jbd2-map
REQUIRE vfs-ext4-admission.f

VARIABLE _EXT4-JW-CTX
VARIABLE _EXT4-JW-MAXLEN
VARIABLE _EXT4-JW-SLOTS
VARIABLE _EXT4-JW-MAP-BYTES
VARIABLE _EXT4-JW-BYTES

\ Allocate the exact journal snapshot, a power-of-two uniqueness table at no
\ more than one-half load, and a copy of the two, which confirms the
\ snapshot's memo (_EXT4-JOURNAL-MAP-COPY).  These are arena capacity, not
\ format limits.  A failed mount may be retried on the same VFS, so an
\ existing allocation is accepted only when its complete geometry matches
\ the journal inode exactly.
: _EXT4-ENSURE-JOURNAL-WORKSPACE  ( maxlen ctx -- ior )
    _EXT4-JW-CTX ! DUP _EXT4-JW-MAXLEN !
    DUP 0= IF DROP EXT4-D-JOURNAL _EXT4-CORRUPT EXIT THEN
    DUP 0xFFFFFFFF U> IF
        DROP EXT4-D-JOURNAL _EXT4-UNSUPPORTED EXIT
    THEN
    DROP
    1 _EXT4-JW-SLOTS !
    BEGIN
        _EXT4-JW-SLOTS @ _EXT4-JW-MAXLEN @ 2* U<
    WHILE
        _EXT4-JW-SLOTS @ 2* _EXT4-JW-SLOTS !
    REPEAT
    _EXT4-JW-MAXLEN @ CELLS _EXT4-JW-MAP-BYTES !
    _EXT4-JW-MAP-BYTES @ _EXT4-JW-SLOTS @ CELLS +
    DUP _EXT4-JW-MAP-BYTES @ U< IF
        DROP EXT4-D-JOURNAL _EXT4-UNSUPPORTED EXIT
    THEN
    DUP 2* DUP _EXT4-JW-BYTES ! U> IF
        EXT4-D-JOURNAL _EXT4-UNSUPPORTED EXIT
    THEN
    _EXT4-JW-CTX @ _EXT4-C.J.MAP + @ IF
        _EXT4-JW-CTX @ _EXT4-C.J.MAP-CAPACITY + @
        _EXT4-JW-MAXLEN @ =
        _EXT4-JW-CTX @ _EXT4-C.J.MAP-HASH-SLOTS + @
        _EXT4-JW-SLOTS @ = AND
        _EXT4-JW-CTX @ _EXT4-C.J.MAP + @ _EXT4-JW-MAP-BYTES @ +
        _EXT4-JW-CTX @ _EXT4-C.J.MAP-HASH + @ = AND IF
            0 EXIT
        THEN
        EXT4-D-JOURNAL _EXT4-CORRUPT EXIT
    THEN
    _EXT4-JW-CTX @ _EXT4-C.J.MAP-HASH + @
    _EXT4-JW-CTX @ _EXT4-C.J.MAP-CAPACITY + @ OR
    _EXT4-JW-CTX @ _EXT4-C.J.MAP-HASH-SLOTS + @ OR IF
        EXT4-D-JOURNAL _EXT4-CORRUPT EXIT
    THEN
    _EXT4-JW-CTX @ _EXT4-C.ARENA + @
    _EXT4-JW-BYTES @ ARENA-ALLOT? IF DROP VFS-E-NOMEM EXIT THEN
    DUP _EXT4-JW-CTX @ _EXT4-C.J.MAP + !
    _EXT4-JW-MAP-BYTES @ +
    _EXT4-JW-CTX @ _EXT4-C.J.MAP-HASH + !
    _EXT4-JW-MAXLEN @
    _EXT4-JW-CTX @ _EXT4-C.J.MAP-CAPACITY + !
    _EXT4-JW-SLOTS @
    _EXT4-JW-CTX @ _EXT4-C.J.MAP-HASH-SLOTS + !
    0 ;

\ The copy of the map and the table, which follows the table in the same
\ allocation, in their order.
: _EXT4-JOURNAL-MAP-COPY  ( ctx -- copy )
    DUP _EXT4-C.J.MAP-HASH + @ SWAP _EXT4-C.J.MAP-HASH-SLOTS + @ CELLS + ;

: _EXT4-JOURNAL-MAP@  ( logical ctx -- physical )
    _EXT4-C.J.MAP + @ SWAP CELLS + @ ;

VARIABLE _EXT4-JMH-CTX
VARIABLE _EXT4-JMH-KEY
VARIABLE _EXT4-JMH-SLOT

\ A journal occupies contiguous physical runs, so the block number itself
\ would fill one run of adjacent slots and send every lookup that lands in
\ it probing to the run's end.  Multiplying by an odd 64-bit constant and
\ taking bits above the low 32 spreads adjacent blocks across the table.
\ Membership and uniqueness are unchanged; only the first probed slot moves.
0x5851F42D4C957F2D CONSTANT _EXT4-JMH-MIX

: _EXT4-JMH-START  ( physical ctx -- )
    _EXT4-JMH-CTX ! DUP _EXT4-JMH-KEY !
    _EXT4-JMH-MIX * 32 RSHIFT
    _EXT4-JMH-CTX @ _EXT4-C.J.MAP-HASH-SLOTS + @ 1- AND
    _EXT4-JMH-SLOT ! ;

: _EXT4-JOURNAL-MAP-UNIQUE?  ( physical ctx -- flag )
    _EXT4-JMH-START
    _EXT4-JMH-CTX @ _EXT4-C.J.MAP-HASH-SLOTS + @ 0 DO
        _EXT4-JMH-CTX @ _EXT4-C.J.MAP-HASH + @
        _EXT4-JMH-SLOT @ CELLS + DUP @ DUP 0= IF
            DROP _EXT4-JMH-KEY @ SWAP ! TRUE UNLOOP EXIT
        THEN
        _EXT4-JMH-KEY @ = IF DROP FALSE UNLOOP EXIT THEN
        DROP
        _EXT4-JMH-SLOT @ 1+
        _EXT4-JMH-CTX @ _EXT4-C.J.MAP-HASH-SLOTS + @ 1- AND
        _EXT4-JMH-SLOT !
    LOOP
    FALSE ;

: _EXT4-JOURNAL-DATA?  ( physical ctx -- flag )
    _EXT4-JMH-START
    _EXT4-JMH-CTX @ _EXT4-C.J.MAP-HASH-SLOTS + @ 0 DO
        _EXT4-JMH-CTX @ _EXT4-C.J.MAP-HASH + @
        _EXT4-JMH-SLOT @ CELLS + @ DUP 0= IF
            DROP FALSE UNLOOP EXIT
        THEN
        _EXT4-JMH-KEY @ = IF TRUE UNLOOP EXIT THEN
        _EXT4-JMH-SLOT @ 1+
        _EXT4-JMH-CTX @ _EXT4-C.J.MAP-HASH-SLOTS + @ 1- AND
        _EXT4-JMH-SLOT !
    LOOP
    FALSE ;

VARIABLE _EXT4-JR-LOGICAL
VARIABLE _EXT4-JR-CTX
VARIABLE _EXT4-JWB-BUF

: _EXT4-READ-JBLOCK  ( logical ctx -- ior )
    _EXT4-JR-CTX ! DUP _EXT4-JR-LOGICAL !
    _EXT4-JR-CTX @ 0= IF DROP VFS-E-INVALID EXIT THEN
    _EXT4-JR-CTX @ _EXT4-C.J.MAXLEN + @ U< 0= IF
        EXT4-D-JOURNAL _EXT4-CORRUPT EXIT
    THEN
    _EXT4-JR-LOGICAL @ _EXT4-JR-CTX @ _EXT4-JOURNAL-MAP@
    _EXT4-JR-CTX @ _EXT4-READ-BLOCK ;

\ A write to the journal keeps the map epoch once the mount's ownership
\ proof stands: every block of the journal is then inode 8's data alone,
\ which no map validation reads.
: _EXT4-WRITE-JBLOCK  ( buffer logical ctx -- ior )
    _EXT4-JR-CTX ! _EXT4-JR-LOGICAL ! _EXT4-JWB-BUF !
    _EXT4-JR-CTX @ 0= IF VFS-E-INVALID EXIT THEN
    _EXT4-JWB-BUF @ 0= IF VFS-E-INVALID EXIT THEN
    _EXT4-JR-LOGICAL @
    _EXT4-JR-CTX @ _EXT4-C.J.MAXLEN + @ U< 0= IF
        EXT4-D-JOURNAL _EXT4-CORRUPT EXIT
    THEN
    _EXT4-MAP-EPOCH @ >R
    _EXT4-JWB-BUF @
    _EXT4-JR-LOGICAL @ _EXT4-JR-CTX @ _EXT4-JOURNAL-MAP@
    _EXT4-JR-CTX @ _EXT4-WRITE-BLOCK
    _EXT4-JR-CTX @ _EXT4-C.OWNERSHIP + @ -1 = IF
        R> _EXT4-MAP-EPOCH !
    ELSE
        R> DROP
    THEN ;

VARIABLE _EXT4-JN-BLOCK
VARIABLE _EXT4-JN-CTX

: _EXT4-JOURNAL-NEXT  ( logical ctx -- next )
    _EXT4-JN-CTX ! _EXT4-JN-BLOCK !
    _EXT4-JN-BLOCK @ 1+ DUP
    _EXT4-JN-CTX @ _EXT4-C.J.MAXLEN + @ >= IF
        DROP _EXT4-JN-CTX @ _EXT4-C.J.FIRST + @
    THEN ;

VARIABLE _EXT4-JADV-POS
VARIABLE _EXT4-JADV-COUNT
VARIABLE _EXT4-JADV-CTX

: _EXT4-JOURNAL-ADVANCE  ( logical count ctx -- logical )
    _EXT4-JADV-CTX ! _EXT4-JADV-COUNT ! _EXT4-JADV-POS !
    _EXT4-JADV-COUNT @ 0 ?DO
        _EXT4-JADV-POS @ _EXT4-JADV-CTX @ _EXT4-JOURNAL-NEXT
        _EXT4-JADV-POS !
    LOOP
    _EXT4-JADV-POS @ ;
