\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Bell 202 packet transmitter. HDLC supplies chronological bits. NRZI
\ changes frequency on zero and retains both the tone and oscillator phase
\ for one. The symbol clock uses the exact quotient over successive samples.
REQUIRE phase-q15.f
REQUIRE ../net/hdlc.f
PROVIDED akashic-afsk1200-tx

: _AT.RATE ( t -- a ) HDLC-TX-SIZE + ;
: _AT.MARK ( t -- a ) _AT.RATE CELL+ ;
: _AT.SPACE ( t -- a ) _AT.RATE 2 CELLS + ;
: _AT.STEP ( t -- a ) _AT.RATE 3 CELLS + ;
: _AT.PHASE ( t -- a ) _AT.RATE 4 CELLS + ;
: _AT.SYMBOL ( t -- a ) _AT.RATE 5 CELLS + ;
: _AT.LEVEL ( t -- a ) _AT.RATE 6 CELLS + ;
HDLC-TX-SIZE 7 CELLS + CONSTANT AFSK-TX-SIZE

: AFSK-TX-START ( data bytes lead-flags trail-flags rate amplitude tx -- ior )
    DUP AFSK-TX-SIZE FRAME-RECORD? 0= IF DROP 2DROP 2DROP 2DROP -24 EXIT THEN
    >R DUP 1- 32767 U< 0= OVER 4400 <= OR OVER 1200 32 LSHIFT U> OR IF
        2DROP 2DROP 2DROP R> DROP -24 EXIT THEN
    OVER 1200 SWAP PHASE-STEP 2 PICK 2200 SWAP PHASE-STEP = IF
        2DROP 2DROP 2DROP R> DROP -24 EXIT THEN
    5 PICK 5 PICK R@ AFSK-TX-SIZE FRAME-BUFFER-FITS? 0= IF 2DROP 2DROP 2DROP R> DROP -24 EXIT THEN
    3 PICK 0> 3 PICK 0> AND 0= IF 2DROP 2DROP 2DROP R> DROP -24 EXIT THEN
    R@ _AT.LEVEL ! DUP R@ _AT.RATE ! DUP R@ _AT.SYMBOL !
    DUP 1200 SWAP PHASE-STEP DUP R@ _AT.MARK ! R@ _AT.STEP ! 2200 SWAP PHASE-STEP R@ _AT.SPACE !
    0 R@ _AT.PHASE ! R> HDLC-TX-START ;

: _AFSK-TX-SAMPLE ( tx -- sample active? )
    >R R@ _AT.SYMBOL @ R@ _AT.RATE @ >= IF
        R@ HDLC-TX-BIT 0= IF DROP R> DROP 0 0 EXIT THEN
        0= IF R@ _AT.STEP @ R@ _AT.MARK @ = IF R@ _AT.SPACE ELSE R@ _AT.MARK THEN @ R@ _AT.STEP ! THEN
        R@ _AT.RATE @ NEGATE R@ _AT.SYMBOL +!
    THEN
    R@ _AT.PHASE @ DUP R@ _AT.STEP @ PHASE-ADVANCE R@ _AT.PHASE !
    PHASE-SIN-Q15 R@ _AT.LEVEL @ * 32768 / 1200 R> _AT.SYMBOL +! -1 ;

: AFSK-TX-READ ( pcm sample-room tx -- count )
    >R DUP 0x3FFFFFFFFFFFFFFF U> IF -24 THROW THEN
    2DUP 2* R@ AFSK-TX-SIZE FRAME-BUFFER-FITS? 0= IF -24 THROW THEN
    2DUP 2* R@ HDLC-TX-UNREAD FRAME-SEPARATE? 0= IF -24 THROW THEN
    2* OVER + OVER BEGIN 2DUP U> WHILE R@ _AFSK-TX-SAMPLE 0= IF
        DROP NIP SWAP - 2/ R> DROP EXIT THEN OVER W! 2 +
    REPEAT NIP SWAP - 2/ R> DROP ;
