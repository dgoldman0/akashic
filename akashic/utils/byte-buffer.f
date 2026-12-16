\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Heap-backed append-only bytes. The caller zero-initializes the descriptor
\ and releases it with BBUF-FREE. A returned span lasts until the next grow.
REQUIRE record-table.f
REQUIRE uint-range.f
PROVIDED akashic-byte-buffer

RTAB-SIZE CONSTANT BBUF-SIZE
: BBUF$ ( b -- a u ) DUP @ SWAP RTAB-COUNT@ ;
: BBUF-FREE ( b -- ) 1 RTAB-FREE ;
: BBUF-SPACE ( n b -- dest )
    >R DUP 0< IF -24 THROW THEN DUP 0x7FFFFFFFFFFFFFFF R@ RTAB-COUNT@ - U> IF -18 THROW THEN
    DUP R@ 1 RTAB-ROOM IF -59 THROW THEN
    R@ BBUF$ + SWAP R> RTAB.COUNT +! ;
: BBUF-APPEND ( a n b -- )
    >R 2DUP URANGE-VALID? 0= IF -24 THROW THEN
    2DUP R@ BBUF-SIZE URANGE-OVERLAP? 0= SWAP OR IF -24 THROW THEN
    2DUP R@ @ R@ RTAB.ROOM @ URANGE-OVERLAP? 0= SWAP OR IF -24 THROW THEN
    DUP R> BBUF-SPACE SWAP MOVE ;
: BBUF-BYTE ( byte b -- ) 1 SWAP BBUF-SPACE C! ;
