\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Rational PCM rate conversion with a reusable, immutable polyphase FIR bank.
\ One converter owns its ring and sample clock. Delivery can stop between
\ any two outputs, including two outputs derived from the same input.
REQUIRE phase-q15.f
REQUIRE ../utils/uint-range.f
PROVIDED akashic-rate-fir

: _RB.IN ( b -- a ) ;
: _RB.OUT ( b -- a ) CELL+ ;
: _RB.TAPS ( b -- a ) 2 CELLS + ;
: _RB.PHASES ( b -- a ) 3 CELLS + ;
: _RB.CUTOFF ( b -- a ) 4 CELLS + ;
: _RB.TABLE ( b -- a ) 5 CELLS + ;

: RATE-BANK-BYTES ( taps phases -- bytes | 0 )
    \ Q16 expresses up to 65,536 distinct sample fractions. The upper
    \ tap bound keeps a Hann-window phase numerator in signed 64 bits.
    DUP 1- 65536 U< 0= 2 PICK 3 < OR 2 PICK 0x7FFFFFFF > OR IF 2DROP 0 EXIT THEN
    * 5 + CELLS ;

: _RB-COEFF ( tap fraction bank -- weight )
    >R OVER 16 LSHIFT R@ _RB.TAPS @ 1- 15 LSHIFT - SWAP - ( tap x-q16 )
    DUP IF DUP R@ _RB.CUTOFF @ * 2/ PHASE-SIN-Q15 65536 * SWAP /
    ELSE DROP R@ _RB.CUTOFF @ 102941 * 65536 / THEN
    SWAP 32 LSHIFT R> _RB.TAPS @ 1- / PHASE-COS-Q15 32767 SWAP - * 65536 / ;

: _RB-ROW ( phase bank -- row )
    >R R@ _RB.TAPS @ * CELLS R> _RB.TABLE + ;

: _RB-SCALE-ROW ( row taps total -- )
    \ Give each phase unity DC gain after coefficient quantization.
    >R 2DUP 2/ CELLS + -ROT CELLS OVER + SWAP R> -ROT
    0 -ROT ?DO OVER I @ 32768 * SWAP / DUP I ! + 1 CELLS +LOOP
    32768 SWAP - NIP SWAP +! ;

: _RB-BUILD-ROW ( phase bank -- usable? )
    >R DUP R@ _RB-ROW SWAP 65536 * R@ _RB.PHASES @ / ( row fraction )
    0 R@ _RB.TAPS @ R> SWAP 0 ?DO ( row fraction sum bank )
        I 3 PICK 2 PICK _RB-COEFF 4 PICK I CELLS + 2DUP ! DROP
        ROT + SWAP
    LOOP >R NIP R> _RB.TAPS @ SWAP ( row taps total )
    DUP 0> IF _RB-SCALE-ROW -1 ELSE DROP 2DROP 0 THEN ;

: RATE-BANK-INIT ( input-rate output-rate taps phases bank room -- ior )
    3 PICK 3 PICK RATE-BANK-BYTES DUP 0= IF DROP 2DROP 2DROP 2DROP -24 EXIT THEN
    2 PICK 0= 3 PICK 7 AND OR 2 PICK 0< OR IF DROP 2DROP 2DROP 2DROP -24 EXIT THEN
    DUP 2 PICK U> IF DROP 2DROP 2DROP 2DROP -18 EXIT THEN
    2 PICK SWAP URANGE-VALID? 0= IF 2DROP 2DROP 2DROP -24 EXIT THEN
    DROP >R 3 PICK 1- 0x7FFFFFFFFFFF U< 3 PICK 1- 0x7FFFFFFFFFFF U< AND 0= IF
        2DROP 2DROP R> DROP -24 EXIT THEN
    3 PICK 3 PICK MIN 58982 * 4 PICK / 0= IF 2DROP 2DROP R> DROP -24 EXIT THEN
    R@ _RB.PHASES ! R@ _RB.TAPS ! 2DUP MIN 58982 * 2 PICK / R@ _RB.CUTOFF !
    R@ _RB.OUT ! R@ _RB.IN !
    R@ _RB.PHASES @ R> SWAP 0 ?DO I OVER _RB-BUILD-ROW 0= IF
        0 SWAP _RB.TAPS ! -24 UNLOOP EXIT THEN
    LOOP DROP 0 ;

: RATE-FIR-BYTES ( bank -- bytes ) _RB.TAPS @ 3 + CELLS ;
: _RF.BANK ( f -- a ) ;
: _RF.DEBT ( f -- a ) CELL+ ;
: _RF.CURSOR ( f -- a ) 2 CELLS + ;
: _RF.RING ( f -- a ) 3 CELLS + ;

: RATE-FIR-RESET ( fir -- )
    DUP _RF.BANK @ >R R@ _RB.OUT @ NEGATE OVER _RF.DEBT !
    0 OVER _RF.CURSOR ! _RF.RING R> _RB.TAPS @ CELLS 0 FILL ;

: RATE-FIR-INIT ( bank fir room -- ior )
    2 PICK DUP 0= SWAP 7 AND OR IF DROP 2DROP -24 EXIT THEN
    2 PICK _RB.TAPS @ 3 < IF DROP 2DROP -24 EXIT THEN
    DUP 0< 2 PICK 0= OR 2 PICK 7 AND OR IF DROP 2DROP -24 EXIT THEN
    2 PICK RATE-FIR-BYTES DUP >R U< IF 2DROP R> DROP -18 EXIT THEN
    2DUP R> ROT DUP _RB.TAPS @ OVER _RB.PHASES @ RATE-BANK-BYTES
    URANGE-OVERLAP? SWAP 0= AND 0= IF 2DROP -24 EXIT THEN
    TUCK _RF.BANK ! RATE-FIR-RESET 0 ;

: RATE-FIR-PUT ( sample fir -- accepted? )
    DUP _RF.DEBT @ 0< 0= IF 2DROP 0 EXIT THEN
    >R DUP -32768 < OVER 32767 > OR IF R> DROP DROP 0 EXIT THEN
    R@ _RF.CURSOR @ DUP CELLS R@ _RF.RING + ROT SWAP !
    IF R@ _RF.CURSOR @ 1- ELSE R@ _RF.BANK @ _RB.TAPS @ 1- THEN R@ _RF.CURSOR !
    R@ _RF.BANK @ _RB.OUT @ R> _RF.DEBT +! -1 ;

: _RF-DOT ( coefs ring count -- sum )
    0 SWAP 0 ?DO 2 PICK I CELLS + @ 2 PICK I CELLS + @ * + LOOP NIP NIP ;

: RATE-FIR-NEXT ( fir -- sample available? )
    DUP _RF.DEBT @ 0< IF DROP 0 0 EXIT THEN
    DUP _RF.BANK @ >R DUP _RF.DEBT @ R@ _RB.PHASES @ * R@ _RB.OUT @ / R@ _RB-ROW
    OVER _RF.CURSOR @ 1+ DUP R@ _RB.TAPS @ = IF DROP 0 THEN ( f row newest )
    R@ _RB.TAPS @ OVER - ( f row newest part )
    2 PICK 2 PICK CELLS 5 PICK _RF.RING + 2 PICK _RF-DOT ( f row newest part sum )
    >R CELLS ROT + SWAP 2 PICK _RF.RING SWAP _RF-DOT R> +
    DUP 0< IF NEGATE 16384 + 32768 / NEGATE ELSE 16384 + 32768 / THEN
    -32768 MAX 32767 MIN SWAP R> _RB.IN @ NEGATE SWAP _RF.DEBT +! -1 ;
