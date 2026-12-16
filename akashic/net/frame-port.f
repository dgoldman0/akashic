\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ A bounded FIFO of whole frames. Each slot holds a descriptor reference.
\ Successful offer transfers the descriptor and its payload to the port.
\ Successful receive transfers both to the consumer, including after close.

REQUIRE ../concurrency/channel.f
REQUIRE ../utils/uint-range.f
PROVIDED akashic-frame-port

: FRAME.DATA         ( frame -- a )  ;
: FRAME.LENGTH       ( frame -- a )  CELL+ ;
: FRAME.PORT         ( frame -- a )  2 CELLS + ;
: FRAME.SOURCE       ( frame -- a )  3 CELLS + ;
: FRAME.ARRIVAL-NS   ( frame -- a )  4 CELLS + ;  \ host monotonic time
: FRAME.SAMPLED?     ( frame -- a )  5 CELLS + ;
: FRAME.SAMPLE-CLOCK ( frame -- a )  6 CELLS + ;
: FRAME.SAMPLE-INDEX ( frame -- a )  7 CELLS + ;
8 CELLS CONSTANT FRAME-DESC-SIZE

: _FRAME-SPAN?  ( addr bytes -- flag )
    2DUP URANGE-VALID? >R 0= SWAP 0<> OR R> AND ;

: _FRAME-RECORD?  ( frame -- flag )
    DUP 0= OVER 7 AND OR IF DROP 0 EXIT THEN FRAME-DESC-SIZE URANGE-VALID? ;

: _FRAME-PAYLOAD?  ( addr bytes frame -- flag )
    DUP _FRAME-RECORD? 0= IF DROP 2DROP 0 EXIT THEN
    >R 2DUP _FRAME-SPAN? 0= IF 2DROP R> DROP 0 EXIT THEN
    R> FRAME-DESC-SIZE URANGE-OVERLAP? SWAP 0= AND ;

: FRAME-INIT  ( addr bytes port-id source-id arrival-ns frame -- ior )
    >R 4 PICK 4 PICK R@ _FRAME-PAYLOAD? 0= IF 2DROP 2DROP DROP R> DROP -24 EXIT THEN
    R@ FRAME.ARRIVAL-NS ! R@ FRAME.SOURCE ! R@ FRAME.PORT !
    R@ FRAME.LENGTH ! R@ FRAME.DATA ! 0 R@ FRAME.SAMPLED? !
    0 R@ FRAME.SAMPLE-CLOCK ! 0 R> FRAME.SAMPLE-INDEX ! 0 ;

: FRAME-SAMPLE!  ( index clock frame -- )
    >R R@ FRAME.SAMPLE-CLOCK ! R@ FRAME.SAMPLE-INDEX ! -1 R> FRAME.SAMPLED? ! ;

: FRAME-PORT-BYTES  ( capacity -- bytes | 0 )  1 CELLS SWAP CHAN-BYTES ;

: FRAME-PORT-INIT  ( lock# capacity storage bytes -- ior )
    >R >R 1 CELLS SWAP R> R> CHAN-INIT ;

: FRAME-OFFER  ( frame port -- status )
    OVER _FRAME-RECORD? 0= IF 2DROP -24 EXIT THEN
    OVER DUP FRAME.DATA @ OVER FRAME.LENGTH @ ROT _FRAME-PAYLOAD? 0= IF 2DROP -24 EXIT THEN
    CHAN-OFFER ;
: FRAME-CLOSE  ( port -- )  CHAN-CLOSE ;
: _FRAME-LENGTH@  ( frame -- bytes )  FRAME.LENGTH @ ;

: FRAME-TAKE  ( room port -- frame bytes status )
    OVER 0< IF 2DROP 0 0 -24 EXIT THEN
    ['] _FRAME-LENGTH@ SWAP CHAN-TAKE-FIT ;

: FRAME-RECV  ( dest room port -- frame bytes status )
    >R 2DUP _FRAME-SPAN? 0= IF 2DROP R> DROP 0 0 -24 EXIT THEN
    R> FRAME-TAKE DUP CHAN-OK <> IF >R ROT DROP R> EXIT THEN
    DROP >R DUP FRAME.DATA @ ROT R@ MOVE R> CHAN-OK ;
