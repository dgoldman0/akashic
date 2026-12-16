\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  text-delta.f - Copy and insert deltas between two byte strings
\ =====================================================================
\  A delta rebuilds a target string from a base string.  It is a run of
\  instructions, each a copy of bytes the base holds or an insert of
\  bytes the delta carries:
\
\      0 offset length   copy LENGTH bytes of the base from OFFSET
\      1 length bytes    insert the LENGTH bytes that follow
\
\  Numbers are unsigned varints, seven bits a byte, low first, at most
\  nine bytes.
\
\  TDELTA-ENCODE finds the runs the target shares with the base by
\  hashing each 16-byte block of the base into a table, rolling the same
\  hash along the target, and growing each match both ways.  The table
\  is sized by the base and allocated for the call; the delta goes to a
\  buffer the caller gives, and a delta that would not fit answers
\  PERSIST-S-CAPACITY, so a caller that offers no more than the target's
\  own length learns when a delta saves nothing.  TDELTA-APPLY checks
\  every instruction against the base, the delta and the output, and
\  answers PERSIST-S-CORRUPT for one that falls outside them or for a
\  result of any other length than the caller expects.
\
\  Each call borrows a TDELTA-WORK-SIZE workspace; there is no module
\  state.
\ =====================================================================

PROVIDED akashic-persist-text-delta

REQUIRE core.f

16 CONSTANT TDELTA-BLOCK

0 CONSTANT _TDE-COPY
1 CONSTANT _TDE-INSERT

\ The multiplier of the rolling hash.
0x100000001B3 CONSTANT _TDE-M

 0 CONSTANT _TDW-BASE-A
 8 CONSTANT _TDW-BASE-U
16 CONSTANT _TDW-TGT-A
24 CONSTANT _TDW-TGT-U
32 CONSTANT _TDW-OUT-A
40 CONSTANT _TDW-OUT-CAP
48 CONSTANT _TDW-OUT-U
56 CONSTANT _TDW-TABLE-A
64 CONSTANT _TDW-MASK
72 CONSTANT _TDW-POWER
80 CONSTANT _TDW-I
88 CONSTANT _TDW-INS
96 CONSTANT _TDW-H
104 CONSTANT _TDW-P
112 CONSTANT _TDW-LEN
120 CONSTANT _TDW-STATUS
128 CONSTANT _TDW-END
136 CONSTANT TDELTA-WORK-SIZE

: _TDW.BASE-A   ( work -- a ) _TDW-BASE-A + ;
: _TDW.BASE-U   ( work -- a ) _TDW-BASE-U + ;
: _TDW.TGT-A    ( work -- a ) _TDW-TGT-A + ;
: _TDW.TGT-U    ( work -- a ) _TDW-TGT-U + ;
: _TDW.OUT-A    ( work -- a ) _TDW-OUT-A + ;
: _TDW.OUT-CAP  ( work -- a ) _TDW-OUT-CAP + ;
: _TDW.OUT-U    ( work -- a ) _TDW-OUT-U + ;
: _TDW.TABLE-A  ( work -- a ) _TDW-TABLE-A + ;
: _TDW.MASK     ( work -- a ) _TDW-MASK + ;
: _TDW.POWER    ( work -- a ) _TDW-POWER + ;
: _TDW.I        ( work -- a ) _TDW-I + ;
: _TDW.INS      ( work -- a ) _TDW-INS + ;
: _TDW.H        ( work -- a ) _TDW-H + ;
: _TDW.P        ( work -- a ) _TDW-P + ;
: _TDW.LEN      ( work -- a ) _TDW-LEN + ;
: _TDW.STATUS   ( work -- a ) _TDW-STATUS + ;
: _TDW.END      ( work -- a ) _TDW-END + ;

\ The hash of the block at A.
: _TDE-HASH  ( a -- h )
    0 SWAP TDELTA-BLOCK 0 ?DO DUP I + C@ ROT _TDE-M * + SWAP LOOP DROP ;

\ The multiplier's power for the byte that leaves a block-long window.
: _TDE-POWER  ( -- n ) 1 TDELTA-BLOCK 1- 0 ?DO _TDE-M * LOOP ;

: _TDE-SLOT  ( h work -- a )
    >R DUP 29 RSHIFT XOR R@ _TDW.MASK @ AND CELLS R> _TDW.TABLE-A @ + ;

\ Append byte C to the delta; false when the buffer is full.
: _TDE-BYTE  ( c work -- flag )
    >R
    R@ _TDW.OUT-U @ R@ _TDW.OUT-CAP @ < 0= IF DROP R> DROP 0 EXIT THEN
    R@ _TDW.OUT-A @ R@ _TDW.OUT-U @ + C!
    1 R> _TDW.OUT-U +! -1 ;

: _TDE-VARINT  ( u work -- flag )
    >R
    BEGIN DUP 127 U> WHILE
        DUP 127 AND 128 OR R@ _TDE-BYTE 0= IF DROP R> DROP 0 EXIT THEN
        7 RSHIFT
    REPEAT
    R> _TDE-BYTE ;

: _TDE-FULL  ( work -- ) PERSIST-S-CAPACITY SWAP _TDW.STATUS ! ;

\ Emit an insert of the target's bytes from INS to I.
: _TDE-EMIT-INSERT  ( work -- )
    >R
    R@ _TDW.I @ R@ _TDW.INS @ - DUP 0= IF DROP R> DROP EXIT THEN
    _TDE-INSERT R@ _TDE-BYTE 0= IF DROP R> _TDE-FULL EXIT THEN
    DUP R@ _TDE-VARINT 0= IF DROP R> _TDE-FULL EXIT THEN
    DUP R@ _TDW.OUT-U @ + R@ _TDW.OUT-CAP @ > IF DROP R> _TDE-FULL EXIT THEN
    R@ _TDW.TGT-A @ R@ _TDW.INS @ + R@ _TDW.OUT-A @ R@ _TDW.OUT-U @ + 2 PICK MOVE
    R> _TDW.OUT-U +! ;

: _TDE-EMIT-COPY  ( work -- )
    >R
    _TDE-COPY R@ _TDE-BYTE 0= IF R> _TDE-FULL EXIT THEN
    R@ _TDW.P @ R@ _TDE-VARINT 0= IF R> _TDE-FULL EXIT THEN
    R@ _TDW.LEN @ R@ _TDE-VARINT 0= IF R> _TDE-FULL EXIT THEN
    R> DROP ;

\ Index each whole block of the base by its hash, keeping the first block
\ of each: a match taken from the earliest copy can run furthest forward,
\ so a text that repeats itself still costs one copy of the same text.
: _TDE-INDEX  ( work -- )
    >R 0
    BEGIN DUP TDELTA-BLOCK + R@ _TDW.BASE-U @ > 0= WHILE
        R@ _TDW.BASE-A @ OVER + _TDE-HASH R@ _TDE-SLOT
        DUP @ IF DROP ELSE OVER 1+ SWAP ! THEN
        TDELTA-BLOCK +
    REPEAT
    DROP R> DROP ;

\ Whether the target block at I matches the base block the table names
\ for its hash; P is that block's offset.
: _TDE-HIT?  ( work -- flag )
    >R
    R@ _TDW.H @ R@ _TDE-SLOT @ DUP 0= IF R> DROP EXIT THEN
    1- DUP R@ _TDW.P !
    R@ _TDW.BASE-A @ + R@ _TDW.TGT-A @ R@ _TDW.I @ + TDELTA-BLOCK TUCK COMPARE 0=
    R> DROP ;

\ Grow the match at P and I forward, then back over the pending insert.
: _TDE-EXTEND  ( work -- )
    >R
    TDELTA-BLOCK R@ _TDW.LEN !
    BEGIN
        R@ _TDW.P @ R@ _TDW.LEN @ + R@ _TDW.BASE-U @ <
        R@ _TDW.I @ R@ _TDW.LEN @ + R@ _TDW.TGT-U @ < AND IF
            R@ _TDW.BASE-A @ R@ _TDW.P @ + R@ _TDW.LEN @ + C@
            R@ _TDW.TGT-A @ R@ _TDW.I @ + R@ _TDW.LEN @ + C@ =
        ELSE 0 THEN
    WHILE 1 R@ _TDW.LEN +! REPEAT
    BEGIN
        R@ _TDW.I @ R@ _TDW.INS @ > R@ _TDW.P @ 0> AND IF
            R@ _TDW.BASE-A @ R@ _TDW.P @ + 1- C@
            R@ _TDW.TGT-A @ R@ _TDW.I @ + 1- C@ =
        ELSE 0 THEN
    WHILE
        -1 R@ _TDW.I +! -1 R@ _TDW.P +! 1 R@ _TDW.LEN +!
    REPEAT
    R> DROP ;

: _TDE-REHASH  ( work -- )
    >R
    R@ _TDW.I @ TDELTA-BLOCK + R@ _TDW.TGT-U @ > IF R> DROP EXIT THEN
    R@ _TDW.TGT-A @ R@ _TDW.I @ + _TDE-HASH R> _TDW.H ! ;

\ Move the window one byte along the target.
: _TDE-ROLL  ( work -- )
    >R
    R@ _TDW.H @
    R@ _TDW.TGT-A @ R@ _TDW.I @ + C@ R@ _TDW.POWER @ * -
    _TDE-M *
    R@ _TDW.TGT-A @ R@ _TDW.I @ + TDELTA-BLOCK + C@ +
    R@ _TDW.H ! 1 R> _TDW.I +! ;

: _TDE-SCAN  ( work -- )
    >R
    0 R@ _TDW.I ! 0 R@ _TDW.INS ! R@ _TDE-REHASH
    BEGIN
        R@ _TDW.I @ TDELTA-BLOCK + R@ _TDW.TGT-U @ > 0=
        R@ _TDW.STATUS @ 0= AND
    WHILE
        R@ _TDE-HIT? IF
            R@ _TDE-EXTEND
            R@ _TDE-EMIT-INSERT
            R@ _TDE-EMIT-COPY
            R@ _TDW.LEN @ R@ _TDW.I +!
            R@ _TDW.I @ R@ _TDW.INS !
            R@ _TDE-REHASH
        ELSE
            R@ _TDW.I @ TDELTA-BLOCK + R@ _TDW.TGT-U @ < IF
                R@ _TDE-ROLL
            ELSE
                R@ _TDW.TGT-U @ R@ _TDW.I !
            THEN
        THEN
    REPEAT
    R@ _TDW.STATUS @ 0= IF
        R@ _TDW.TGT-U @ R@ _TDW.I ! R@ _TDE-EMIT-INSERT
    THEN
    R> DROP ;

\ The table: the smallest power of two of cells at least the base's
\ blocks.
: _TDE-TABLE-CELLS  ( work -- n )
    _TDW.BASE-U @ TDELTA-BLOCK / 1 MAX
    1 BEGIN 2DUP > WHILE 2* REPEAT NIP ;

\ Write to OUT the delta that rebuilds TARGET from BASE: its length, or
\ PERSIST-S-CAPACITY when it would not fit OUT-CAP bytes or the table
\ cannot be allocated.
: TDELTA-ENCODE
  ( base-a base-u target-a target-u out-a out-cap work -- out-u status )
    >R
    R@ _TDW.OUT-CAP ! R@ _TDW.OUT-A ! R@ _TDW.TGT-U ! R@ _TDW.TGT-A !
    R@ _TDW.BASE-U ! R@ _TDW.BASE-A !
    0 R@ _TDW.OUT-U ! PERSIST-S-OK R@ _TDW.STATUS !
    R@ _TDW.OUT-CAP @ 0< R@ _TDW.TGT-U @ 0< OR R@ _TDW.BASE-U @ 0< OR IF
        0 PERSIST-S-INVALID R> DROP EXIT
    THEN
    R@ _TDE-TABLE-CELLS DUP 1- R@ _TDW.MASK !
    CELLS DUP ALLOCATE IF 2DROP 0 PERSIST-S-CAPACITY R> DROP EXIT THEN
    DUP R@ _TDW.TABLE-A ! SWAP 0 FILL
    _TDE-POWER R@ _TDW.POWER !
    R@ _TDE-INDEX
    R@ _TDE-SCAN
    R@ _TDW.TABLE-A @ FREE
    R@ _TDW.STATUS @ ?DUP IF 0 SWAP R> DROP EXIT THEN
    R@ _TDW.OUT-U @ PERSIST-S-OK R> DROP ;

\ ---------------------------------------------------------------------
\ Applying
\ ---------------------------------------------------------------------
\ The work's TGT fields hold the output and its expected length, P the
\ delta cursor and END its end, I the bytes written.

\ The varint at the delta cursor: VALID? false past the delta's end or
\ when it runs past nine bytes.
: _TDA-VARINT  ( work -- u valid? )
    >R 0 0
    BEGIN
        R@ _TDW.P @ R@ _TDW.END @ < 0= OVER 56 > OR IF
            2DROP 0 0 R> DROP EXIT
        THEN
        R@ _TDW.P @ C@ 1 R@ _TDW.P +!
        DUP 127 AND 2 PICK LSHIFT 3 ROLL OR ROT ROT
        128 AND
    WHILE
        7 +
    REPEAT
    DROP -1 R> DROP ;

: _TDA-COPY  ( work -- flag )
    >R
    R@ _TDA-VARINT 0= IF DROP R> DROP 0 EXIT THEN
    R@ _TDA-VARINT 0= IF 2DROP R> DROP 0 EXIT THEN
    OVER R@ _TDW.BASE-U @ U> IF 2DROP R> DROP 0 EXIT THEN
    R@ _TDW.BASE-U @ 2 PICK - OVER U< IF 2DROP R> DROP 0 EXIT THEN
    R@ _TDW.TGT-U @ R@ _TDW.I @ - OVER U< IF 2DROP R> DROP 0 EXIT THEN
    SWAP R@ _TDW.BASE-A @ + R@ _TDW.TGT-A @ R@ _TDW.I @ + 2 PICK MOVE
    R> _TDW.I +! -1 ;

: _TDA-INSERT  ( work -- flag )
    >R
    R@ _TDA-VARINT 0= IF DROP R> DROP 0 EXIT THEN
    R@ _TDW.END @ R@ _TDW.P @ - OVER U< IF DROP R> DROP 0 EXIT THEN
    R@ _TDW.TGT-U @ R@ _TDW.I @ - OVER U< IF DROP R> DROP 0 EXIT THEN
    R@ _TDW.P @ R@ _TDW.TGT-A @ R@ _TDW.I @ + 2 PICK MOVE
    DUP R@ _TDW.P +! R> _TDW.I +! -1 ;

\ Rebuild into OUT, exactly OUT-U bytes, the target the delta describes
\ against BASE.
: TDELTA-APPLY  ( base-a base-u delta-a delta-u out-a out-u work -- status )
    >R
    R@ _TDW.TGT-U ! R@ _TDW.TGT-A !
    OVER + R@ _TDW.END ! R@ _TDW.P !
    R@ _TDW.BASE-U ! R@ _TDW.BASE-A !
    0 R@ _TDW.I !
    BEGIN R@ _TDW.P @ R@ _TDW.END @ < WHILE
        R@ _TDW.P @ C@ 1 R@ _TDW.P +!
        DUP _TDE-COPY = IF
            DROP R@ _TDA-COPY
        ELSE
            _TDE-INSERT = IF R@ _TDA-INSERT ELSE 0 THEN
        THEN
        0= IF R> DROP PERSIST-S-CORRUPT EXIT THEN
    REPEAT
    R@ _TDW.I @ R> _TDW.TGT-U @ = IF PERSIST-S-OK ELSE PERSIST-S-CORRUPT THEN ;
