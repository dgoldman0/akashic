\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Exact streaming sample moments. The low limb is unsigned base 2^32;
\ the signed high limb accommodates every permitted 64-bit sample count.
REQUIRE pcm16.f
REQUIRE ../utils/uint-range.f
REQUIRE ../math/fp32.f
PROVIDED akashic-signal-levels

: S16.COUNT ( m -- a ) ;
: S16.PEAK  ( m -- a ) CELL+ ;
: S16.RAILS ( m -- a ) 2 CELLS + ;
: S16.SUM   ( m -- a ) 3 CELLS + ;
: S16.SUMSQ ( m -- a ) 5 CELLS + ;
7 CELLS CONSTANT S16-METER-SIZE

: S16-METER-RESET ( meter -- ) S16-METER-SIZE 0 FILL ;

: _S16-ACCUMULATE ( delta limb -- )
    DUP >R @ + DUP 0xFFFFFFFF AND R@ !
    DUP 0< IF DROP -1 ELSE 32 RSHIFT THEN R> CELL+ +! ;

: _S16-OBSERVE ( sample meter -- )
    >R DUP ABS R@ S16.PEAK @ MAX R@ S16.PEAK !
    DUP -32768 = OVER 32767 = OR IF 1 R@ S16.RAILS +! THEN
    DUP R@ S16.SUM _S16-ACCUMULATE DUP * R> S16.SUMSQ _S16-ACCUMULATE ;

: S16-METER-ADD ( data frames meter -- ior )
    DUP 0= OVER 7 AND OR IF DROP 2DROP -24 EXIT THEN
    >R DUP 0x3FFFFFFFFFFFFFFF U> IF 2DROP R> DROP -24 EXIT THEN
    DUP IF OVER 0= IF 2DROP R> DROP -24 EXIT THEN THEN
    2DUP 2* R@ S16-METER-SIZE URANGE-OVERLAP? 0= SWAP OR IF
        2DROP R> DROP -24 EXIT THEN
    DUP 0x7FFFFFFFFFFFFFFF R@ S16.COUNT @ - U> IF 2DROP R> DROP -11 EXIT THEN
    DUP R@ S16.COUNT +! 2* OVER + SWAP
    BEGIN 2DUP U> WHILE DUP PCM16-LE@ R@ _S16-OBSERVE 2 + REPEAT
    2DROP R> DROP 0 ;

: _S16-MAG>FLOAT ( low high -- binary32 )
    INT>FP32 0x4F800000 ROT INT>FP32 FP32-FMA ;

: _S16-MOMENT ( limb -- binary32 )
    DUP @ SWAP CELL+ @ DUP 0< IF
        NEGATE OVER IF 1- SWAP 0x100000000 SWAP - SWAP THEN
        _S16-MAG>FLOAT FP32-NEGATE
    ELSE _S16-MAG>FLOAT THEN ;

: _S16-AVERAGE ( limb count -- binary32 )
    DUP 0= IF 2DROP FP32-ZERO EXIT THEN
    INT>FP32 SWAP _S16-MOMENT SWAP FP32-DIV ;

: S16-METER-MEAN ( meter -- binary32 ) DUP S16.SUM SWAP @ _S16-AVERAGE ;
: S16-METER-RMS ( meter -- binary32 ) DUP S16.SUMSQ SWAP @ _S16-AVERAGE FP32-SQRT ;
