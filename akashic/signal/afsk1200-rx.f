\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Noncoherent Bell 202 receiver. A sliding symbol-length window measures
\ both quadratures of each tone. Transitions correct a fractional symbol
\ clock. Only the sign of the decided energy difference reaches NRZI.
REQUIRE phase-q15.f
REQUIRE sample-block.f
REQUIRE ../net/hdlc.f
PROVIDED akashic-afsk1200-rx

\ Resolve the byte offset from the receiver base when each field is compiled.
: _AR.RATE ( r -- a ) [ HDLC-RX-SIZE ] LITERAL + ;
: _AR.RING ( r -- a ) [ HDLC-RX-SIZE CELL+ ] LITERAL + ;
: _AR.BYTES ( r -- a ) [ HDLC-RX-SIZE 2 CELLS + ] LITERAL + ;
: _AR.MARK-STEP ( r -- a ) [ HDLC-RX-SIZE 3 CELLS + ] LITERAL + ;
: _AR.SPACE-STEP ( r -- a ) [ HDLC-RX-SIZE 4 CELLS + ] LITERAL + ;
: _AR.CURSOR ( r -- a ) [ HDLC-RX-SIZE 5 CELLS + ] LITERAL + ;
: _AR.MARK ( r -- a ) [ HDLC-RX-SIZE 6 CELLS + ] LITERAL + ;
: _AR.SPACE ( r -- a ) [ HDLC-RX-SIZE 7 CELLS + ] LITERAL + ;
: _AR.MARK-IQ ( r -- a ) [ HDLC-RX-SIZE 8 CELLS + ] LITERAL + ;
: _AR.SPACE-IQ ( r -- a ) [ HDLC-RX-SIZE 10 CELLS + ] LITERAL + ;
: _AR.TONE ( r -- a ) [ HDLC-RX-SIZE 12 CELLS + ] LITERAL + ;
: _AR.SYMBOL ( r -- a ) [ HDLC-RX-SIZE 13 CELLS + ] LITERAL + ;
: _AR.LAST ( r -- a ) [ HDLC-RX-SIZE 14 CELLS + ] LITERAL + ;
: _AR.TIMED ( r -- a ) [ HDLC-RX-SIZE 15 CELLS + ] LITERAL + ;
: AFSK-RX-CLOCK ( r -- a ) [ HDLC-RX-SIZE 16 CELLS + ] LITERAL + ;
: AFSK-RX-NEXT ( r -- a ) [ HDLC-RX-SIZE 17 CELLS + ] LITERAL + ;
HDLC-RX-SIZE 18 CELLS + CONSTANT AFSK-RX-SIZE

: AFSK-RX-RING-BYTES ( rate -- bytes | 0 )
    \ With at most 65,535 Q15 products per sum, I^2 + Q^2 fits a signed cell.
    DUP 4400 <= OVER 65535 1200 * 599 + > OR IF DROP 0 EXIT THEN
    600 + 1200 / 4 CELLS * ;

: AFSK-RX-RESET ( r -- )
    DUP HDLC-RX-RESET DUP _AR.RING @ OVER _AR.BYTES @ 0 FILL
    _AR.CURSOR 13 CELLS 0 FILL ;

: AFSK-RX-INIT ( packet capacity ring room rate rx -- ior )
    >R DUP AFSK-RX-RING-BYTES DUP 0= 3 PICK 2 PICK U< OR 3 PICK 0< OR IF
        2DROP 2DROP 2DROP R> DROP -24 EXIT THEN
    3 PICK OVER FRAME-RECORD? 0= IF 2DROP 2DROP 2DROP R> DROP -24 EXIT THEN
    3 PICK OVER R@ AFSK-RX-SIZE FRAME-BUFFER-FITS? 0= IF 2DROP 2DROP 2DROP R> DROP -24 EXIT THEN
    5 PICK 5 PICK R@ AFSK-RX-SIZE FRAME-BUFFER-FITS? 0= IF 2DROP 2DROP 2DROP R> DROP -24 EXIT THEN
    5 PICK 5 PICK 5 PICK 3 PICK FRAME-SEPARATE? 0= IF 2DROP 2DROP 2DROP R> DROP -24 EXIT THEN
    R@ _AR.BYTES ! DUP R@ _AR.RATE ! DUP 1200 SWAP PHASE-STEP R@ _AR.MARK-STEP !
    2200 SWAP PHASE-STEP R@ _AR.SPACE-STEP ! DROP R@ _AR.RING !
    R@ HDLC-RX-INIT DROP R> AFSK-RX-RESET 0 ;

: _AFSK-MIX+ ( value slot sum -- )
    >R 2DUP @ - R> +! ! ;

: _AFSK-ENERGY ( sums -- squared )
    DUP @ DUP * SWAP CELL+ @ DUP * + ;

: _AFSK-IQ ( sample phase slot sums -- energy )
    \ Both quadratures use this ring slot and the adjacent pair of running sums.
    2>R 2DUP PHASE-SIN-Q15 * 32768 / 2R@ _AFSK-MIX+
    PHASE-COS-Q15 * 32768 / 2R> DUP >R SWAP CELL+ SWAP CELL+ _AFSK-MIX+
    R> _AFSK-ENERGY ;

: _AFSK-PHASE@+ ( step phase-cell -- previous )
    DUP @ >R SWAP R@ PHASE-ADVANCE SWAP ! R> ;

: _AFSK-SLOT@+ ( r -- slot )
    DUP _AR.CURSOR >R R@ @ OVER _AR.RING @ OVER + -ROT ( slot r byte-offset )
    4 CELLS + DUP ROT _AR.BYTES @ = IF DROP 0 THEN R> ! ;

: _AFSK-DETECT ( sample r -- tone )
    >R R@ _AFSK-SLOT@+ 2DUP ( sample slot sample slot )
    R@ _AR.MARK-STEP @ R@ _AR.MARK _AFSK-PHASE@+ SWAP R@ _AR.MARK-IQ _AFSK-IQ
    -ROT 2 CELLS + R@ _AR.SPACE-STEP @ R@ _AR.SPACE _AFSK-PHASE@+ SWAP R> _AR.SPACE-IQ _AFSK-IQ > ;

: _AFSK-RX-SAMPLE ( sample r -- ready? )
    DUP >R _AFSK-DETECT DUP R@ _AR.TONE @ <> IF
        DUP R@ _AR.TONE ! R@ _AR.RATE @ 2/ R@ _AR.SYMBOL @ - 3 / R@ _AR.SYMBOL +!
    THEN
    R@ _AR.SYMBOL @ 1200 + DUP R@ _AR.RATE @ >= IF
        R@ _AR.RATE @ - R@ _AR.SYMBOL !
        DUP R@ _AR.LAST @ = 1 AND SWAP R@ _AR.LAST ! R> HDLC-RX-BIT
    ELSE R> _AR.SYMBOL ! DROP 0 THEN ;

: _AFSK-BLOCK? ( block rx -- flag )
    OVER SAMPLE-BLOCK-SIZE FRAME-RECORD? 0= IF 2DROP 0 EXIT THEN
    >R DUP SAMPLE.RATE @ R@ _AR.RATE @ =
    OVER SAMPLE.ENCODING @ SAMPLE-S16LE = AND OVER SAMPLE.CHANNELS @ 1 = AND
    OVER SAMPLE.LAYOUT @ SAMPLE-REAL = AND OVER SAMPLE.STRIDE @ 2 = AND
    OVER SAMPLE.FRAMES @ 0x3FFFFFFFFFFFFFFF U> 0= AND
    OVER SAMPLE.BYTES @ 2 PICK SAMPLE.FRAMES @ 2* = AND
    OVER SAMPLE.FIRST @ 2 PICK SAMPLE.FRAMES @ URANGE-VALID? AND
    OVER SAMPLE.DATA @ 2 PICK SAMPLE.BYTES @ FRAME-SPAN? AND
    OVER SAMPLE.DATA @ 2 PICK SAMPLE.BYTES @ R@ AFSK-RX-SIZE FRAME-SEPARATE? AND
    OVER SAMPLE.DATA @ 2 PICK SAMPLE.BYTES @ R@ _AR.RING @ R@ _AR.BYTES @ FRAME-SEPARATE? AND
    OVER SAMPLE.DATA @ 2 PICK SAMPLE.BYTES @ R@ FB.DATA @ R@ FB.CAPACITY @ FRAME-SEPARATE? AND
    SWAP SAMPLE-BLOCK-SIZE R> AFSK-RX-SIZE FRAME-SEPARATE? AND ;

: AFSK-RX-BLOCK ( block offset rx -- consumed ior )
    DUP AFSK-RX-SIZE FRAME-RECORD? 0= IF DROP 2DROP 0 -24 EXIT THEN
    >R OVER R@ _AFSK-BLOCK? 0= IF 2DROP R> DROP 0 -24 EXIT THEN
    2DUP SWAP SAMPLE.FRAMES @ U> IF 2DROP R> DROP 0 -24 EXIT THEN
    R@ FRAME-BUFFER-READY? IF 2DROP R> DROP 0 0 EXIT THEN
    2DUP SWAP SAMPLE.FIRST @ + R@ AFSK-RX-NEXT @ <>
    2 PICK SAMPLE.CLOCK @ R@ AFSK-RX-CLOCK @ <> OR R@ _AR.TIMED @ 0= OR IF
        R@ AFSK-RX-RESET OVER SAMPLE.CLOCK @ R@ AFSK-RX-CLOCK !
        2DUP SWAP SAMPLE.FIRST @ + R@ AFSK-RX-NEXT ! -1 R@ _AR.TIMED !
    THEN
    OVER SAMPLE.FRAMES @ OVER - >R 2* SWAP SAMPLE.DATA @ + R> 2* OVER + OVER
    BEGIN 2DUP U> WHILE DUP PCM16-LE@ R@ _AFSK-RX-SAMPLE IF 2 + NIP SWAP - 2/ DUP R> AFSK-RX-NEXT +! 0 EXIT THEN
        2 +
    REPEAT NIP SWAP - 2/ DUP R> AFSK-RX-NEXT +! 0 ;
