\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Read the central directory of a single-disk stored ZIP. Member ranges
\ borrow the caller's media source. Check the local header and its filename
\ before exposing any payload. Release the directory with ZIPR-FREE.
REQUIRE source.f
REQUIRE ../utils/string.f
PROVIDED akashic-zip-stored-reader

: _ZR.SRC ( z -- a ) ;
: _ZR.DIR ( z -- a ) CELL+ ;
: _ZR.BYTES ( z -- a ) 2 CELLS + ;
: _ZR.OFF ( z -- a ) 3 CELLS + ;
: _ZR.COUNT ( z -- a ) 4 CELLS + ;
: _ZR.POS ( z -- a ) 5 CELLS + ;
: _ZR.INDEX ( z -- a ) 6 CELLS + ;
: ZIPR-NAME$ ( z -- a n ) 7 CELLS + 2@ ;
: _ZR.NAME ( z -- pair ) 7 CELLS + ;
: ZIPR-OFFSET@ ( z -- n ) 9 CELLS + @ ;
: ZIPR-SIZE@ ( z -- n ) 10 CELLS + @ ;
: ZIPR-CRC@ ( z -- crc ) 11 CELLS + @ ;
: _ZR.LOCAL ( z -- a ) 12 CELLS + ;
: _ZR.FLAGS ( z -- a ) 13 CELLS + ;
: _ZR.WIDE ( z -- a ) 14 CELLS + ;
: _ZR.HEAD ( z -- a ) 15 CELLS + ;
0 _ZR.HEAD 80 + CONSTANT ZIPR-SIZE

: ZIPR-FREE ( z -- ) DUP _ZR.DIR @ ?DUP IF FREE THEN ZIPR-SIZE 0 FILL ;
: ZIPR-REWIND ( z -- ) 0 OVER _ZR.POS ! 0 SWAP _ZR.INDEX ! ;
: _ZR-READ ( a u off z -- ) _ZR.SRC @ MEDSRC-READ? THROW ;
: _ZR-TAIL? ( a remaining -- flag )
    OVER L@ 0x06054B50 <> IF 2DROP 0 EXIT THEN SWAP 20 + W@ 22 + = ;
: _ZR-FIND-TAIL ( scratch bytes -- offset )
    DUP 22 - BEGIN 2DUP - 3 PICK 2 PICK + SWAP _ZR-TAIL? IF NIP NIP EXIT THEN
        DUP 0= IF -24 THROW THEN 1- AGAIN ;
: _ZR-LONG-TAIL ( source-bytes z -- tail-offset )
    >R DUP 65557 MIN DUP ALLOCATE THROW R@ _ZR.DIR ! TUCK -
    2DUP R@ _ZR.DIR @ -ROT R@ _ZR-READ
    OVER R@ _ZR.DIR @ SWAP _ZR-FIND-TAIL
    DUP R@ _ZR.DIR @ + R@ _ZR.HEAD 22 MOVE + NIP
    R@ _ZR.DIR @ FREE 0 R> _ZR.DIR ! ;
: _ZR-TAIL ( z -- tail-offset )
    >R R@ _ZR.SRC @ MEDSRC-SIZE@ DUP 22 U< IF -24 THROW THEN
    22 - DUP R@ _ZR.HEAD 22 ROT R@ _ZR-READ
    R@ _ZR.HEAD 22 _ZR-TAIL? IF R> DROP EXIT THEN
    22 + R> _ZR-LONG-TAIL ;
: _ZR-ZIP64-TAIL ( classic-tail z -- zip64-tail )
    >R DUP 20 U< IF -24 THROW THEN 20 - R@ _ZR.HEAD 20 2 PICK R@ _ZR-READ
    R@ _ZR.HEAD DUP L@ 0x07064B50 <> OVER 4 + L@ 0<> OR OVER 16 + L@ 1 <> OR IF -24 THROW THEN
    8 + @ 2DUP U< IF -24 THROW THEN TUCK - DUP 56 U< IF -24 THROW THEN
    R@ _ZR.HEAD 56 3 PICK R@ _ZR-READ R@ _ZR.HEAD
    DUP L@ 0x06064B50 <> OVER 16 + @ 0<> OR IF -24 THROW THEN
    DUP 4 + @ 2 PICK 12 - <> IF -24 THROW THEN NIP
    DUP 24 + @ OVER 32 + @ <> IF -24 THROW THEN
    DUP 32 + @ R@ _ZR.COUNT ! DUP 40 + @ R@ _ZR.BYTES ! 48 + @ R> _ZR.OFF ! ;
: _ZR-GEOMETRY? ( boundary z -- f )
    >R R@ _ZR.OFF @ 2DUP U< IF 2DROP R> DROP 0 EXIT THEN - R> _ZR.BYTES @ = ;
: _ZR-OPEN ( source z -- )
    >R DUP MEDSRC-VALID? 0= IF -24 THROW THEN R@ _ZR.SRC !
    R@ _ZR-TAIL R@ _ZR.HEAD
    DUP 4 + L@ IF -24 THROW THEN
    DUP 8 + W@ OVER 10 + W@ <> IF -24 THROW THEN
    DUP 10 + W@ R@ _ZR.COUNT ! DUP 12 + L@ R@ _ZR.BYTES ! 16 + L@ R@ _ZR.OFF !
    DUP R@ _ZR-GEOMETRY? 0= IF R@ _ZR-ZIP64-TAIL DUP R@ _ZR-GEOMETRY? 0= IF -24 THROW THEN THEN DROP
    R@ _ZR.COUNT @ R@ _ZR.BYTES @ 46 / U> IF -24 THROW THEN
    R@ _ZR.BYTES @ ?DUP IF DUP ALLOCATE THROW DUP R@ _ZR.DIR ! SWAP
        R@ _ZR.OFF @ R@ _ZR-READ THEN R> DROP ;
: ZIPR-OPEN ( source empty-z -- ior )
    DUP >R ZIPR-SIZE 0 FILL R@ ['] _ZR-OPEN CATCH DUP IF
        >R 2DROP R> R@ ZIPR-FREE THEN R> DROP ;
: _ZR-NAME-MATCH ( local-name-offset z -- )
    >R 0 BEGIN DUP R@ ZIPR-NAME$ NIP U< WHILE
        R@ ZIPR-NAME$ NIP OVER - 48 MIN >R
        2R@ DROP _ZR.HEAD R@ 3 PICK 3 PICK + 2R@ DROP _ZR-READ
        2R@ DROP _ZR.HEAD R@ 2R@ DROP ZIPR-NAME$ DROP 3 PICK + R@ COMPARE IF -24 THROW THEN
        R> + REPEAT 2DROP R> DROP ;
: _ZR-EXTRA64 ( extras n -- payload bytes )
    BEGIN DUP WHILE DUP 4 U< IF -24 THROW THEN OVER 2 + W@ OVER 4 - U> IF -24 THROW THEN
        OVER W@ 1 = IF DROP DUP 4 + SWAP 2 + W@ EXIT THEN OVER 2 + W@ 4 + /STRING
    REPEAT -24 THROW ;
: _ZR-TAKE64 ( a n -- a' n' u )
    DUP 8 U< IF -24 THROW THEN OVER @ DUP 0< IF -24 THROW THEN >R 8 /STRING R> ;
: _ZR-CENTRAL-SIZES ( central z -- )
    >R DUP 24 + L@ R@ 10 CELLS + ! DUP 42 + L@ R@ _ZR.LOCAL !
    DUP 24 + L@ 0xFFFFFFFF = OVER 20 + L@ 0xFFFFFFFF = OR
    OVER 42 + L@ 0xFFFFFFFF = OR IF
        DUP 46 + OVER 28 + W@ + OVER 30 + W@ _ZR-EXTRA64
        2 PICK 24 + L@ 0xFFFFFFFF = IF _ZR-TAKE64 R@ 10 CELLS + ! THEN
        2 PICK 20 + L@ DUP 0xFFFFFFFF = IF DROP _ZR-TAKE64 THEN R@ ZIPR-SIZE@ <> IF -24 THROW THEN
        2 PICK 42 + L@ 0xFFFFFFFF = IF _ZR-TAKE64 R@ _ZR.LOCAL ! THEN 2DROP
    ELSE DUP 20 + L@ R@ ZIPR-SIZE@ <> IF -24 THROW THEN THEN DROP R> DROP ;
: _ZR-LOCAL-SIZE? ( value z -- f )
    >R DUP 0= R@ _ZR.FLAGS @ 8 AND 0<> AND SWAP R> ZIPR-SIZE@ = OR ;
: _ZR-DESCRIPTOR? ( offset z -- f )
    >R R@ _ZR.WIDE @ IF 20 ELSE 12 THEN
    OVER R@ _ZR.OFF @ U> 2 PICK R@ _ZR.OFF @ SWAP - 2 PICK U< OR IF 2DROP R> DROP 0 EXIT THEN
    R@ _ZR.HEAD SWAP ROT R@ _ZR-READ R@ _ZR.HEAD
    DUP L@ R@ ZIPR-CRC@ <> IF DROP R> DROP 0 EXIT THEN
    4 + R@ _ZR.WIDE @ IF DUP @ SWAP 8 + @ ELSE DUP L@ SWAP 4 + L@ THEN
    R@ ZIPR-SIZE@ = SWAP R> ZIPR-SIZE@ = AND ;
: _ZR-DESCRIPTOR ( z -- )
    >R R@ ZIPR-OFFSET@ R@ ZIPR-SIZE@ + DUP R@ _ZR-DESCRIPTOR? IF DROP R> DROP EXIT THEN
    R@ _ZR.OFF @ OVER - 4 U< IF -24 THROW THEN R@ _ZR.HEAD 4 2 PICK R@ _ZR-READ
    R@ _ZR.HEAD L@ 0x08074B50 <> IF -24 THROW THEN 4 + R> _ZR-DESCRIPTOR? 0= IF -24 THROW THEN ;
: _ZR-LOCAL64 ( extra-offset bytes z -- )
    >R OVER + SWAP BEGIN 2DUP U> WHILE
        2DUP - 4 U< IF -24 THROW THEN R@ _ZR.HEAD 4 2 PICK R@ _ZR-READ
        R@ _ZR.HEAD 2 + W@ 2 PICK 2 PICK - 4 - OVER U< IF -24 THROW THEN
        R@ _ZR.HEAD W@ 1 = IF DUP 16 U< IF -24 THROW THEN DROP
            R@ _ZR.HEAD 16 2 PICK 4 + R@ _ZR-READ 2DROP
            R@ _ZR.HEAD @ R@ _ZR-LOCAL-SIZE? R@ _ZR.HEAD 8 + @ R> _ZR-LOCAL-SIZE? AND 0= IF -24 THROW THEN EXIT
        THEN 4 + + REPEAT -24 THROW ;
: _ZR-MEMBER ( central z -- )
    >R DUP 8 + W@ DUP R@ _ZR.FLAGS ! 0x0808 INVERT AND OVER 10 + W@ OR IF -24 THROW THEN
    DUP 34 + W@ IF -24 THROW THEN
    DUP R@ _ZR-CENTRAL-SIZES DUP 16 + L@ R@ 11 CELLS + !
    DUP 46 + OVER 28 + W@ R@ _ZR.NAME 2!
    R@ _ZR.LOCAL @ R@ _ZR.OFF @ OVER U< IF -24 THROW THEN
    R@ _ZR.OFF @ OVER - 30 U< IF -24 THROW THEN DUP R@ _ZR.HEAD 30 ROT R@ _ZR-READ
    R@ _ZR.HEAD DUP L@ 0x04034B50 <> IF -24 THROW THEN
    DUP 6 + L@ 3 PICK 8 + L@ <> IF -24 THROW THEN
    DUP 14 + L@ DUP R@ ZIPR-CRC@ <> SWAP 0<> R@ _ZR.FLAGS @ 8 AND 0= OR AND IF -24 THROW THEN
    DUP 26 + W@ R@ ZIPR-NAME$ NIP <> IF -24 THROW THEN
    DUP 28 + W@ 2 PICK 30 + R@ ZIPR-NAME$ NIP + DUP 2 PICK + R@ 9 CELLS + !
    2 PICK 22 + L@ 0xFFFFFFFF = DUP R@ _ZR.WIDE ! IF 2 PICK 18 + L@ 0xFFFFFFFF <> IF -24 THROW THEN SWAP R@ _ZR-LOCAL64
    ELSE 2DROP DUP 18 + L@ R@ _ZR-LOCAL-SIZE? OVER 22 + L@ R@ _ZR-LOCAL-SIZE? AND 0= IF -24 THROW THEN THEN
    DROP 30 + R@ _ZR-NAME-MATCH DROP
    R@ ZIPR-OFFSET@ R@ _ZR.OFF @ OVER U< IF -24 THROW THEN
    R@ _ZR.OFF @ SWAP - R@ ZIPR-SIZE@ U< IF -24 THROW THEN
    R@ _ZR.FLAGS @ 8 AND IF R@ _ZR-DESCRIPTOR THEN R> DROP ;
: _ZR-NEXT ( z -- more? )
    >R R@ _ZR.POS @ R@ _ZR.BYTES @ SWAP -
    R@ _ZR.INDEX @ R@ _ZR.COUNT @ = IF IF -24 THROW THEN R> DROP 0 EXIT THEN
    DUP 46 U< IF -24 THROW THEN R@ _ZR.DIR @ R@ _ZR.POS @ +
    DUP L@ 0x02014B50 <> IF -24 THROW THEN
    DUP 28 + W@ OVER 30 + W@ + OVER 32 + W@ + 46 +
    DUP 3 PICK U> IF -24 THROW THEN R@ _ZR.POS +! NIP R@ _ZR-MEMBER
    1 R> _ZR.INDEX +! -1 ;
: ZIPR-NEXT ( z -- more? ior )
    ['] _ZR-NEXT CATCH DUP IF NIP 0 SWAP THEN ;
