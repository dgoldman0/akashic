\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ CRC-16/X-25 (also called IBM-SDLC), the frame check for AX.25 and PPP.
\ The updating words take the uncomplemented remainder. No shared state.

REQUIRE ../utils/uint-range.f
PROVIDED akashic-crc16-x25

0xFFFF CONSTANT X25-INITIAL
0xF0B8 CONSTANT X25-GOOD-RESIDUE

: X25-BYTE  ( remainder octet -- remainder' )
    \ Fold the low octet with the reflected polynomial 0x8408.
    OVER XOR 255 AND DUP 4 LSHIFT 255 AND XOR
    DUP 8 LSHIFT OVER 3 LSHIFT XOR SWAP 4 RSHIFT XOR
    SWAP 8 RSHIFT XOR 0xFFFF AND ;

: X25-UPDATE  ( remainder addr bytes -- remainder' )
    2DUP URANGE-VALID? 0= IF -24 THROW THEN
    DUP IF OVER 0= IF -24 THROW THEN THEN
    OVER + SWAP ?DO I C@ X25-BYTE LOOP ;

: X25-FINAL  ( remainder -- fcs )  0xFFFF XOR ;
: X25-FCS  ( addr bytes -- fcs )  X25-INITIAL -ROT X25-UPDATE X25-FINAL ;

: X25-FCS!  ( fcs addr -- )
    \ The low octet travels first, even at an odd memory address.
    2DUP C! 1+ SWAP 8 RSHIFT SWAP C! ;

: X25-FRAME?  ( addr bytes-including-fcs -- flag )
    DUP 2 < IF 2DROP 0 EXIT THEN
    X25-INITIAL -ROT X25-UPDATE X25-GOOD-RESIDUE = ;
