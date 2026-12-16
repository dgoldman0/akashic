\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Index selected fields of an already validated JSON object in one pass.
\ The caller supplies a (decoded-name n -- index|-1) classifier and room for
\ COUNT pairs. Results borrow the document. Duplicate selected names fail.
REQUIRE json.f
REQUIRE byte-buffer.f
PROVIDED akashic-json-fields

: JFIELDS-BYTES ( fields -- n ) DUP 0x07FFFFFFFFFFFFFF U> IF -24 THROW THEN 2 CELLS * ;
: JFIELDS@ ( index table -- value-a value-u ) SWAP 2 CELLS * + 2@ ;
: _JFS-ESCAPED? ( a n -- f )
    OVER + SWAP BEGIN 2DUP U> WHILE DUP C@ 92 = IF 2DROP -1 EXIT THEN 1+ REPEAT 2DROP 0 ;
: _JFS-NAME ( a n scratch -- a' n' )
    >R 2DUP _JFS-ESCAPED? IF
        0 R@ RTAB.COUNT ! DUP R@ BBUF-SPACE OVER JSON-UNESCAPE-CHECKED THROW R@ BBUF$ DROP SWAP THEN R> DROP ;
: _JFS-SLOT ( name n state -- addr|0 )
    >R R@ _JFS-NAME R@ BBUF-SIZE + CELL+ @ EXECUTE
    DUP -1 = IF DROP 0 ELSE DUP R@ BBUF-SIZE + @ U< 0= IF -24 THROW THEN
        2 CELLS * R@ BBUF-SIZE + 2 CELLS + @ + THEN R> DROP ;
: _JFS-READ ( object n state -- )
    >R 2DUP JSON-OBJECT? 0= IF -24 THROW THEN JSON-ENTER
    BEGIN JSON-EACH-KEY WHILE
        R@ _JFS-SLOT >R 2DUP JSON-VALUE-SPAN
        R@ IF R@ 2@ OR IF -24 THROW THEN 2DUP R@ 2! THEN
        NIP /STRING JSON-SKIP-WS R> DROP REPEAT 2DROP 2DROP R> DROP ;
: JFIELDS-READ ( obj n count classifier-xt table -- ior )
    2 PICK 0x07FFFFFFFFFFFFFF U> OVER 0= OR OVER 7 AND 0<> OR
    2 PICK 0= OR IF DROP 2DROP 2DROP -24 EXIT THEN
    4 PICK 4 PICK 2 PICK 5 PICK JFIELDS-BYTES URANGE-OVERLAP? 0= SWAP OR IF DROP 2DROP 2DROP -24 EXIT THEN
    BBUF-SIZE 3 CELLS + ALLOCATE ?DUP IF >R 2DROP 2DROP 2DROP R> EXIT THEN
    DUP >R BBUF-SIZE 3 CELLS + 0 FILL R@ BBUF-SIZE + 2 CELLS + !
    R@ BBUF-SIZE + CELL+ ! DUP R@ BBUF-SIZE + ! JFIELDS-BYTES
    R@ BBUF-SIZE + 2 CELLS + @ SWAP 0 FILL
    R@ ['] _JFS-READ CATCH DUP IF >R DROP 2DROP R> THEN R@ BBUF-FREE R> FREE ;
