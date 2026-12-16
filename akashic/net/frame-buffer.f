\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Caller-owned assembly space for one incoming frame. A complete frame
\ remains borrowed by its consumer until FRAME-BUFFER-RESET. Exceeding the
\ supplied capacity discards the entire candidate until its next boundary;
\ FRAME-BUFFER-OVERSIZE@ counts those candidates.
REQUIRE ../utils/uint-range.f
PROVIDED akashic-frame-buffer

5 CELLS CONSTANT FRAME-BUFFER-SIZE
: FB.DATA     ( b -- a ) ;
: FB.CAPACITY ( b -- a ) CELL+ ;
: FB.LENGTH   ( b -- a ) 2 CELLS + ;
: FB.STATE    ( b -- a ) 3 CELLS + ;
: FB.OVERSIZE ( b -- a ) 4 CELLS + ;
0 CONSTANT FB-COLLECT
1 CONSTANT FB-READY
2 CONSTANT FB-DISCARD

: FRAME-SPAN? ( a bytes -- flag )
    2DUP URANGE-VALID? >R 0= SWAP 0<> OR R> AND ;
: FRAME-SEPARATE? ( a bytes b size -- flag )
    URANGE-OVERLAP? SWAP 0= AND ;
: FRAME-RECORD? ( a bytes -- flag )
    OVER 0= 2 PICK 7 AND OR IF 2DROP 0 EXIT THEN URANGE-VALID? ;

: FRAME-BUFFER-FITS? ( data capacity owner size -- flag )
    2DUP FRAME-RECORD? >R 2OVER FRAME-SPAN? R> AND >R
    FRAME-SEPARATE? R> AND ;

: FRAME-BUFFER-RESET ( b -- )
    0 OVER FB.LENGTH ! FB-COLLECT SWAP FB.STATE ! ;

: FRAME-BUFFER-INIT ( data capacity b -- ior )
    >R 2DUP R@ FRAME-BUFFER-SIZE FRAME-BUFFER-FITS? 0= IF 2DROP R> DROP -24 EXIT THEN
    R@ FB.CAPACITY ! R@ FB.DATA ! 0 R@ FB.OVERSIZE ! R> FRAME-BUFFER-RESET 0 ;

: FRAME-BUFFER-BYTE ( byte b -- )
    DUP FB.STATE @ IF 2DROP EXIT THEN
    DUP FB.LENGTH @ OVER FB.CAPACITY @ = IF
        1 OVER FB.OVERSIZE +! FB-DISCARD SWAP FB.STATE ! DROP EXIT THEN
    >R R@ FB.DATA @ R@ FB.LENGTH @ + C! 1 R> FB.LENGTH +! ;
: FRAME-BUFFER-OVERSIZE@ ( b -- count ) FB.OVERSIZE @ ;

: FRAME-BUFFER@ ( b -- addr bytes ) DUP FB.DATA @ SWAP FB.LENGTH @ ;
: FRAME-BUFFER-READY? ( b -- flag ) FB.STATE @ FB-READY = ;
