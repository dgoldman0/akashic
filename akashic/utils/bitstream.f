\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Incremental octet packing. Each reader or writer owns a BITSTREAM-SIZE
\ record. A writer retains even a full octet until the transport accepts it.

PROVIDED akashic-bitstream

0 CONSTANT BITS-LSB-FIRST
1 CONSTANT BITS-MSB-FIRST
3 CELLS CONSTANT BITSTREAM-SIZE

: _BITS-OCTET  ( stream -- addr )  CELL+ ;
: BITS-COUNT@  ( stream -- count )  2 CELLS + @ ;
: _BITS-COUNT!  ( count stream -- )  2 CELLS + ! ;

: BITS-RESET  ( stream -- )
    0 OVER _BITS-OCTET !  0 SWAP _BITS-COUNT! ;

: BITS-INIT  ( order stream -- )
    DUP 0= OVER 7 AND OR 2 PICK 1 U> OR IF -24 THROW THEN
    SWAP OVER ! BITS-RESET ;

: BITR-FEED  ( octet valid-bits reader -- accepted? )
    >R
    DUP 1- 8 U< 2 PICK 255 U> 0= AND R@ BITS-COUNT@ 0= AND IF
        R@ _BITS-COUNT! R> _BITS-OCTET ! -1
    ELSE
        2DROP R> DROP 0
    THEN ;

: BITR-NEXT  ( reader -- bit available? )
    DUP BITS-COUNT@ 0= IF DROP 0 0 EXIT THEN
    >R R@ _BITS-OCTET @
    R@ @ BITS-LSB-FIRST = IF DUP 1 AND SWAP 1 RSHIFT
    ELSE DUP 7 RSHIFT 1 AND SWAP 1 LSHIFT 255 AND THEN
    R@ _BITS-OCTET ! R@ BITS-COUNT@ 1- R> _BITS-COUNT! -1 ;

: BITW-PUT  ( bit writer -- accepted? )
    DUP BITS-COUNT@ 8 = 2 PICK 1 U> OR IF 2DROP 0 EXIT THEN
    >R R@ BITS-COUNT@
    R@ @ BITS-MSB-FIRST = IF 7 SWAP - THEN
    LSHIFT R@ _BITS-OCTET @ OR R@ _BITS-OCTET !
    R@ BITS-COUNT@ 1+ R> _BITS-COUNT! -1 ;

: BITW-PEEK  ( writer -- octet valid-bits )
    DUP _BITS-OCTET @ SWAP BITS-COUNT@ ;

: BITW-ACK  ( writer -- )  BITS-RESET ;
