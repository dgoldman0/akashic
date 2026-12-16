\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ KISS data frames. The caller owns the decoded packet and transport window
\ separately so multiple frames from one read can be drained without loss.
REQUIRE frame-buffer.f
REQUIRE io-port.f
PROVIDED akashic-kiss

192 CONSTANT KISS-FEND
219 CONSTANT KISS-FESC
: _KISS-SPECIAL? ( byte -- flag ) DUP KISS-FEND = SWAP KISS-FESC = OR ;
: _KISS-SIZE+ ( size byte -- size' ) _KISS-SPECIAL? IF 2 ELSE 1 THEN + ;
: _KISS-EMIT ( cursor byte -- cursor' )
    DUP _KISS-SPECIAL? IF KISS-FESC 2 PICK C! SWAP 1+ SWAP
        KISS-FEND = IF 220 ELSE 221 THEN
    THEN OVER C! 1+ ;

: KISS-WIRE-BYTES ( data bytes port-number -- size | 0 )
    DUP 16 U< 0= IF DROP 2DROP 0 EXIT THEN
    >R 2DUP FRAME-SPAN? 0= OVER 0x3FFFFFFFFFFFFFFD U> OR IF 2DROP R> DROP 0 EXIT THEN
    OVER + SWAP 2 R> 4 LSHIFT _KISS-SIZE+ -ROT ?DO I C@ _KISS-SIZE+ LOOP ;

: KISS-ENCODE ( data bytes port-number dest capacity -- required ior )
    2DUP FRAME-SPAN? 0= IF 2DROP DROP 2DROP 0 -24 EXIT THEN
    >R >R 2 PICK 2 PICK 2 PICK KISS-WIRE-BYTES DUP 0= IF
        2DROP 2DROP R> R> 2DROP 0 -24 EXIT THEN
    R> R> 2 PICK U< IF DROP >R DROP 2DROP R> -18 EXIT THEN
    4 PICK 4 PICK 2 PICK 4 PICK FRAME-SEPARATE? 0= IF 2DROP DROP 2DROP 0 -24 EXIT THEN
    SWAP >R KISS-FEND OVER C! 1+ SWAP 4 LSHIFT _KISS-EMIT
    -ROT OVER + SWAP ?DO I C@ _KISS-EMIT LOOP KISS-FEND SWAP C! R> 0 ;

\ An outstanding write borrows the encoded bytes. A terminal transport
\ status is sticky; a reconnect starts with a newly encoded complete frame.
3 CELLS CONSTANT KISS-TX-SIZE
: KISS-TX-START ( wire bytes tx -- ior )
    >R 2DUP R@ KISS-TX-SIZE FRAME-BUFFER-FITS? 0= IF 2DROP R> DROP -24 EXIT THEN
    R@ CELL+ ! R@ ! 0 R> 2 CELLS + ! 0 ;

: KISS-TX-REMAINING$ ( tx -- wire bytes ) DUP @ SWAP CELL+ @ ;
: KISS-WRITE ( port tx -- nio-status )
    DUP 2 CELLS + @ ?DUP IF >R 2DROP R> EXIT THEN
    DUP CELL+ @ 0= IF 2DROP NIO-S-OK EXIT THEN
    >R R@ @ R@ CELL+ @ ROT NIO-SEND DUP IF
        DUP NIO-S-PENDING <> IF DUP R@ 2 CELLS + ! THEN NIP R> DROP EXIT
    THEN DROP DUP R@ +! NEGATE R@ CELL+ +!
    R> CELL+ @ IF NIO-S-PENDING ELSE NIO-S-OK THEN ;

: _KISS-MODE ( r -- a ) FRAME-BUFFER-SIZE + ;
: KISS.PORT ( r -- a ) _KISS-MODE CELL+ ;
: _KISS-ESC ( r -- a ) _KISS-MODE 2 CELLS + ;
: _KISS-WINDOW ( r -- a ) _KISS-MODE 3 CELLS + ;
: _KISS-ROOM ( r -- a ) _KISS-MODE 4 CELLS + ;
: _KISS-START ( r -- a ) _KISS-MODE 5 CELLS + ;
: _KISS-LEFT ( r -- a ) _KISS-MODE 6 CELLS + ;
: _KISS-MALFORMED ( r -- a ) _KISS-MODE 7 CELLS + ;
FRAME-BUFFER-SIZE 8 CELLS + CONSTANT KISS-RX-SIZE

: KISS-RX-INIT ( packet capacity window room rx -- ior )
    >R 2DUP R@ KISS-RX-SIZE FRAME-BUFFER-FITS? 0= OVER 0= OR IF
        2DROP 2DROP R> DROP -24 EXIT THEN
    2OVER R@ KISS-RX-SIZE FRAME-BUFFER-FITS? 0= IF 2DROP 2DROP R> DROP -24 EXIT THEN
    2OVER 2OVER FRAME-SEPARATE? 0= IF 2DROP 2DROP R> DROP -24 EXIT THEN
    R@ KISS-RX-SIZE 0 FILL R@ _KISS-ROOM ! R@ _KISS-WINDOW ! R> FRAME-BUFFER-INIT ;

: KISS-RELEASE ( rx -- )
    DUP FRAME-BUFFER-RESET 1 OVER _KISS-MODE ! 0 SWAP _KISS-ESC ! ;
\ Frames dropped through their closing delimiter: a broken escape or a
\ type other than data, and frames longer than the packet storage.
: KISS-RX-DISCARDS ( rx -- malformed oversize )
    DUP _KISS-MALFORMED @ SWAP FRAME-BUFFER-OVERSIZE@ ;
: _KISS-REFUSE ( rx -- ) 1 OVER _KISS-MALFORMED +! 0 SWAP _KISS-MODE ! ;

: _KISS-OCTET ( byte rx -- )
    OVER KISS-FEND = IF
        NIP DUP _KISS-MODE @ 2 = OVER _KISS-ESC @ 0= AND OVER FB.STATE @ 0= AND IF
            FB-READY SWAP FB.STATE !
        ELSE KISS-RELEASE THEN EXIT
    THEN
    DUP _KISS-MODE @ 0= IF 2DROP EXIT THEN
    DUP _KISS-ESC @ IF
        0 OVER _KISS-ESC ! SWAP CASE
            220 OF KISS-FEND ENDOF 221 OF KISS-FESC ENDOF
            DROP _KISS-REFUSE EXIT
        ENDCASE SWAP
    ELSE OVER KISS-FESC = IF NIP -1 SWAP _KISS-ESC ! EXIT THEN THEN
    DUP _KISS-MODE @ 1 = IF
        OVER 15 AND IF NIP _KISS-REFUSE EXIT THEN
        2 OVER _KISS-MODE ! SWAP 4 RSHIFT SWAP KISS.PORT !
    ELSE FRAME-BUFFER-BYTE THEN ;

: KISS-FEED ( data bytes rx -- consumed )
    >R 2DUP FRAME-SPAN? 0= IF -24 THROW THEN
    OVER + OVER BEGIN 2DUP U> R@ FRAME-BUFFER-READY? 0= AND WHILE
        DUP C@ R@ _KISS-OCTET 1+
    REPEAT NIP SWAP - R> DROP ;

: KISS-READ ( port rx -- nio-status )
    DUP FRAME-BUFFER-READY? IF 2DROP NIO-S-OK EXIT THEN
    >R R@ _KISS-LEFT @ 0= IF
        R@ _KISS-WINDOW @ R@ _KISS-ROOM @ ROT NIO-RECV DUP IF
            DUP NIO-S-PENDING <> IF R@ KISS-RELEASE 0 R@ _KISS-MODE ! THEN
            NIP R> DROP EXIT
        THEN DROP R@ _KISS-LEFT ! R@ _KISS-WINDOW @ R@ _KISS-START !
    ELSE DROP THEN
    R@ _KISS-START @ R@ _KISS-LEFT @ R@ KISS-FEED DUP R@ _KISS-START +!
    NEGATE R@ _KISS-LEFT +! R> FRAME-BUFFER-READY? IF NIO-S-OK ELSE NIO-S-PENDING THEN ;
