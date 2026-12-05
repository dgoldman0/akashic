\ Sine and cosine of a modulo-2^32 turn, in signed Q15.
\ Each knot is round(32767 * sin(pi*i/128)), i = 0..64. Interpolation
\ uses the remaining 24 phase bits. The table is immutable after load.
PROVIDED akashic-phase-q15
CREATE _PHASE-QUARTER
0 , 804 , 1608 , 2410 , 3212 , 4011 , 4808 , 5602 ,
6393 , 7179 , 7962 , 8739 , 9512 , 10278 , 11039 , 11793 ,
12539 , 13279 , 14010 , 14732 , 15446 , 16151 , 16846 , 17530 ,
18204 , 18868 , 19519 , 20159 , 20787 , 21403 , 22005 , 22594 ,
23170 , 23731 , 24279 , 24811 , 25329 , 25832 , 26319 , 26790 ,
27245 , 27683 , 28105 , 28510 , 28898 , 29268 , 29621 , 29956 ,
30273 , 30571 , 30852 , 31113 , 31356 , 31580 , 31785 , 31971 ,
32137 , 32285 , 32412 , 32521 , 32609 , 32678 , 32728 , 32757 ,
32767 ,
: _PHASE-SIN-QUARTER ( phase -- amplitude )
    DUP 24 RSHIFT CELLS _PHASE-QUARTER + DUP @ >R
    SWAP 0xFFFFFF AND DUP IF SWAP CELL+ @ R@ - * 24 RSHIFT ELSE NIP THEN R> + ;
: PHASE-SIN-Q15 ( phase -- amplitude )
    DUP 0x3FFFFFFF AND OVER 0x40000000 AND IF 0x40000000 SWAP - THEN
    _PHASE-SIN-QUARTER SWAP 0x80000000 AND IF NEGATE THEN ;
: PHASE-COS-Q15 ( phase -- amplitude ) 0x40000000 + PHASE-SIN-Q15 ;
: PHASE-STEP ( hertz sample-rate -- increment ) >R 32 LSHIFT R> / ;
: PHASE-ADVANCE ( phase step -- phase' ) + 0xFFFFFFFF AND ;
: PCM16-LE@ ( address -- sample ) W@ 32768 XOR 32768 - ;
