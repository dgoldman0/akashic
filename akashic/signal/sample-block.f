\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Time and representation of complete, interleaved sample frames.
\ One producer owns a stream. Each published block borrows its sample bytes
\ and keeps its own copy of the format and any UTC anchor.

REQUIRE ../utils/uint-range.f
PROVIDED akashic-sample-block

8   CONSTANT SAMPLE-U8
16  CONSTANT SAMPLE-S16LE
24  CONSTANT SAMPLE-S24LE
32  CONSTANT SAMPLE-S32LE
272 CONSTANT SAMPLE-FP16LE
0 CONSTANT SAMPLE-REAL
1 CONSTANT SAMPLE-IQ

: SAMPLE.ENCODING  ( rec -- a )  ;
: SAMPLE.CHANNELS  ( rec -- a )  CELL+ ;
: SAMPLE.LAYOUT    ( rec -- a )  2 CELLS + ;
: SAMPLE.RATE      ( rec -- a )  3 CELLS + ;
: SAMPLE.CLOCK     ( rec -- a )  4 CELLS + ;
: SAMPLE.STRIDE    ( rec -- a )  5 CELLS + ;  \ bytes per frame
: SAMPLE.UTC?      ( rec -- a )  6 CELLS + ;
: SAMPLE.UTC-FRAME ( rec -- a )  7 CELLS + ;
: SAMPLE.UTC-NS    ( rec -- a )  8 CELLS + ;
: SAMPLE.ERROR-NS  ( rec -- a )  9 CELLS + ;  \ UTC uncertainty
10 CELLS CONSTANT _SAMPLE-FORMAT-SIZE
: SAMPLE.NEXT      ( stream -- a )  _SAMPLE-FORMAT-SIZE + ;
11 CELLS CONSTANT SAMPLE-STREAM-SIZE

: SAMPLE.DATA    ( block -- a )  _SAMPLE-FORMAT-SIZE + ;
: SAMPLE.BYTES   ( block -- a )  11 CELLS + ;
: SAMPLE.FIRST   ( block -- a )  12 CELLS + ;
: SAMPLE.FRAMES  ( block -- a )  13 CELLS + ;
: SAMPLE.MISSED  ( block -- a )  14 CELLS + ;  \ missing frames before FIRST
15 CELLS CONSTANT SAMPLE-BLOCK-SIZE

: SAMPLE-WIDTH  ( encoding -- bytes-per-component | 0 )
    CASE
        SAMPLE-U8     OF 1 ENDOF
        SAMPLE-S16LE  OF 2 ENDOF
        SAMPLE-S24LE  OF 3 ENDOF
        SAMPLE-S32LE  OF 4 ENDOF
        SAMPLE-FP16LE OF 2 ENDOF
        0 SWAP
    ENDCASE ;

: SAMPLE-STRIDE  ( encoding channels layout -- bytes-per-frame | 0 )
    DUP SAMPLE-IQ = IF OVER 2 <> IF DROP 2DROP 0 EXIT THEN THEN
    1 U> IF 2DROP 0 EXIT THEN
    SWAP SAMPLE-WIDTH  ( channels width )
    DUP 0= IF NIP EXIT THEN
    OVER 0> 0= IF 2DROP 0 EXIT THEN
    0x7FFFFFFFFFFFFFFF OVER / 2 PICK < IF 2DROP 0 EXIT THEN * ;

: SAMPLE-RESET  ( next-index stream -- )
    \ A restart begins a new sequence on this clock. Re-establish UTC
    \ explicitly if the old frame-to-time relationship still applies.
    DUP SAMPLE.UTC? 4 CELLS 0 FILL SAMPLE.NEXT ! ;

: SAMPLE-INIT  ( encoding channels layout rate clock stream -- ior )
    DUP 0= OVER 7 AND OR IF 2DROP 2DROP 2DROP -24 EXIT THEN
    DUP SAMPLE-STREAM-SIZE URANGE-VALID? 0= IF 2DROP 2DROP 2DROP -24 EXIT THEN
    >R OVER 0> 0= IF 2DROP 2DROP DROP R> DROP -24 EXIT THEN
    4 PICK 4 PICK 4 PICK SAMPLE-STRIDE DUP 0= IF
        DROP 2DROP 2DROP DROP R> DROP -24 EXIT
    THEN
    R@ SAMPLE.STRIDE ! R@ SAMPLE.CLOCK ! R@ SAMPLE.RATE !
    R@ SAMPLE.LAYOUT ! R@ SAMPLE.CHANNELS ! R@ SAMPLE.ENCODING !
    0 R> SAMPLE-RESET 0 ;

: SAMPLE-ANCHOR!  ( frame utc-ns uncertainty-ns stream -- )
    OVER 0< IF -24 THROW THEN
    >R R@ SAMPLE.ERROR-NS ! R@ SAMPLE.UTC-NS ! R@ SAMPLE.UTC-FRAME !
    -1 R> SAMPLE.UTC? ! ;

: _SAMPLE-DISJOINT?  ( a bytes b size -- flag )
    URANGE-OVERLAP? SWAP 0= AND ;

: SAMPLE-BUFFERS?  ( data bytes stream stream-bytes block -- flag )
    \ A file reader embeds the stream and supplies its entire record size.
    DUP 0= OVER 7 AND OR 3 PICK 0= OR 3 PICK 7 AND OR IF
        2DROP 2DROP DROP 0 EXIT
    THEN
    >R 2DUP R@ SAMPLE-BLOCK-SIZE _SAMPLE-DISJOINT? 0= IF 2DROP 2DROP R> DROP 0 EXIT THEN
    2OVER R> SAMPLE-BLOCK-SIZE _SAMPLE-DISJOINT? 0= IF 2DROP 2DROP 0 EXIT THEN
    _SAMPLE-DISJOINT? ;

: _SAMPLE-COUNT  ( bytes stream -- frames | 0 )
    SAMPLE.STRIDE @ DUP 0> IF /MOD SWAP IF DROP 0 THEN ELSE 2DROP 0 THEN ;

: _SAMPLE-ADVANCE  ( first frames stream block -- )
    >R DUP SAMPLE.NEXT @ 3 PICK SWAP - R@ SAMPLE.MISSED !
    >R 2DUP + R> SAMPLE.NEXT ! R@ SAMPLE.FRAMES ! R> SAMPLE.FIRST ! ;

: SAMPLE-PUBLISH  ( addr bytes first-index stream block -- ior )
    4 PICK 4 PICK 3 PICK SAMPLE-STREAM-SIZE 4 PICK SAMPLE-BUFFERS? 0= IF
        2DROP 2DROP DROP -24 EXIT
    THEN
    >R >R OVER R@ _SAMPLE-COUNT  ( addr bytes first frames )
    DUP 0= 4 PICK 0= OR 2 PICK R@ SAMPLE.NEXT @ U< OR IF
        2DROP 2DROP R> R> 2DROP -24 EXIT
    THEN
    2DUP URANGE-VALID? 0= IF 2DROP 2DROP R> R> 2DROP -24 EXIT THEN
    R> R> 2DUP _SAMPLE-FORMAT-SIZE MOVE DUP >R _SAMPLE-ADVANCE
    R@ SAMPLE.BYTES ! R> SAMPLE.DATA ! 0 ;
