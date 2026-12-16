\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Bounded replay of integer PCM WAV and explicitly described raw samples.
\ The reader borrows a live media source. Its sample stream occupies the
\ beginning of the record, so callers can inspect the format or attach UTC.
\ Fixed scratch holds a chunk header or the sixteen PCM format bytes.

REQUIRE ../media/source.f
REQUIRE ../signal/sample-block.f
PROVIDED akashic-wav-source

: _WVS-SOURCE  ( r -- a )  SAMPLE-STREAM-SIZE + ;
: WAV-DATA-OFFSET@  ( r -- offset )  _WVS-SOURCE CELL+ @ ;
: _WVS-OFFSET  ( r -- a )  _WVS-SOURCE CELL+ ;
: _WVS-FRAMES  ( r -- a )  _WVS-SOURCE 2 CELLS + ;
: WAV-FRAMES@  ( r -- n )  _WVS-FRAMES @ ;
: _WVS-END     ( r -- a )  _WVS-SOURCE 3 CELLS + ;
: _WVS-BUF     ( r -- a )  _WVS-SOURCE 4 CELLS + ;
SAMPLE-STREAM-SIZE 6 CELLS + CONSTANT WAV-READER-SIZE
-24 CONSTANT WAV-E-FORMAT
-18 CONSTANT WAV-E-SPACE

: _WVS-GET  ( offset bytes reader -- scratch )
    >R R@ _WVS-BUF -ROT SWAP R@ _WVS-SOURCE @ MEDSRC-READ? THROW
    R> _WVS-BUF ;

: _WVS-HEADER  ( reader -- )
    >R 0 12 R@ _WVS-GET
    DUP L@ 0x46464952 <> OVER 8 + L@ 0x45564157 <> OR IF WAV-E-FORMAT THROW THEN
    4 + L@ 8 + DUP 12 < OVER R@ _WVS-SOURCE @ MEDSRC-SIZE@ U> OR IF WAV-E-FORMAT THROW THEN
    R> _WVS-END ! ;

: _WVS-FORMAT  ( offset length reader -- )
    >R 16 < R@ SAMPLE.STRIDE @ 0<> OR IF WAV-E-FORMAT THROW THEN
    16 R@ _WVS-GET
    DUP W@ 1 <> IF WAV-E-FORMAT THROW THEN
    DUP 14 + W@ DUP 32 U> IF WAV-E-FORMAT THROW THEN
    OVER 2 + W@ SAMPLE-REAL 3 PICK 4 + L@ R@ SAMPLE.CLOCK @ R@ SAMPLE-INIT THROW
    DUP 12 + W@ R@ SAMPLE.STRIDE @ <>
    SWAP 8 + L@ R@ SAMPLE.STRIDE @ R@ SAMPLE.RATE @ * <> OR IF WAV-E-FORMAT THROW THEN
    R> DROP ;

: _WVS-DATA  ( offset length reader -- )
    >R R@ _WVS-FRAMES @ -1 <> IF WAV-E-FORMAT THROW THEN
    R@ _WVS-FRAMES ! R> _WVS-OFFSET ! ;

: _WVS-CHUNK  ( offset reader -- next-offset )
    >R DUP R@ _WVS-END @ SWAP - 8 < IF WAV-E-FORMAT THROW THEN
    DUP 8 R@ _WVS-GET DUP L@ SWAP 4 + L@  ( offset id len )
    ROT 8 + SWAP  ( id body len )
    2DUP + DUP R@ _WVS-END @ U> IF WAV-E-FORMAT THROW THEN
    DUP R@ _WVS-END @ <> IF OVER 1 AND + THEN
    -ROT 3 ROLL  ( next body len id )
    CASE
        0x20746D66 OF R@ _WVS-FORMAT ENDOF
        0x61746164 OF R@ _WVS-DATA ENDOF
        >R 2DROP R>
    ENDCASE R> DROP ;

: _WVS-FINISH  ( reader -- )
    DUP _WVS-FRAMES @ OVER SAMPLE.STRIDE @
    OVER 0< OVER 0= OR IF WAV-E-FORMAT THROW THEN
    /MOD SWAP IF WAV-E-FORMAT THROW THEN SWAP _WVS-FRAMES ! ;

: _WVS-PARSE  ( reader -- )
    >R R@ _WVS-HEADER 12
    BEGIN DUP R@ _WVS-END @ U< WHILE R@ _WVS-CHUNK REPEAT DROP
    R> _WVS-FINISH ;

: _WVS-STORAGE?  ( source reader -- flag )
    DUP 0= OVER 7 AND OR IF 2DROP 0 EXIT THEN
    >R MEDSRC-SIZE R> WAV-READER-SIZE URANGE-OVERLAP? SWAP 0= AND ;

: WAV-SOURCE-OPEN  ( source clock reader -- ior )
    2 PICK OVER _WVS-STORAGE? 0= IF DROP 2DROP WAV-E-FORMAT EXIT THEN
    >R R@ WAV-READER-SIZE 0 FILL R@ SAMPLE.CLOCK !
    DUP MEDSRC-VALID? 0= IF DROP R> DROP WAV-E-FORMAT EXIT THEN
    R@ _WVS-SOURCE ! -1 R@ _WVS-FRAMES !
    R@ ['] _WVS-PARSE CATCH DUP IF NIP 0 R@ _WVS-SOURCE ! THEN R> DROP ;

: PCM-SOURCE-OPEN  ( source encoding channels layout rate clock reader -- ior )
    6 PICK OVER _WVS-STORAGE? 0= IF DROP 2DROP 2DROP 2DROP WAV-E-FORMAT EXIT THEN
    DUP >R WAV-READER-SIZE 0 FILL
    R@ SAMPLE-INIT ?DUP IF NIP R> DROP EXIT THEN
    DUP MEDSRC-VALID? 0= IF DROP R> DROP WAV-E-FORMAT EXIT THEN
    DUP MEDSRC-SIZE@ R@ _WVS-FRAMES !
    R@ ['] _WVS-FINISH CATCH DUP IF NIP NIP R> DROP EXIT THEN
    DROP R> _WVS-SOURCE ! 0 ;

: WAV-SOURCE-SEEK  ( frame reader -- ior )
    DUP _WVS-SOURCE @ 0= IF 2DROP WAV-E-FORMAT EXIT THEN
    2DUP WAV-FRAMES@ U> IF 2DROP WAV-E-FORMAT EXIT THEN
    SAMPLE.NEXT ! 0 ;

: _WVS-READ  ( dest bytes reader -- ior )
    >R R@ SAMPLE.NEXT @ R@ SAMPLE.STRIDE @ * R@ WAV-DATA-OFFSET@ +
    R> _WVS-SOURCE @ MEDSRC-READ? ;

: WAV-SOURCE-READ  ( dest room block reader -- frames ior )
    \ Only complete frames fit. EOF is (0 0); a short buffer is retryable.
    \ The three caller-owned spans are disjoint. A failed device read may
    \ touch the destination but never publishes a block or advances NEXT.
    2OVER 2 PICK WAV-READER-SIZE 5 PICK SAMPLE-BUFFERS? 0= IF
        2DROP 2DROP 0 WAV-E-FORMAT EXIT
    THEN
    DUP _WVS-SOURCE @ 0= IF 2DROP 2DROP 0 WAV-E-FORMAT EXIT THEN
    >R SWAP R@ SAMPLE.STRIDE @ /  ( dest block fit )
    R@ WAV-FRAMES@ R@ SAMPLE.NEXT @ -
    DUP 0= IF 2DROP 2DROP R> DROP 0 0 EXIT THEN
    MIN DUP 0= IF DROP 2DROP R> DROP 0 WAV-E-SPACE EXIT THEN
    2 PICK 0= IF DROP 2DROP R> DROP 0 WAV-E-FORMAT EXIT THEN
    R@ SAMPLE.STRIDE @ * ROT SWAP  ( block dest bytes )
    2DUP R@ _WVS-READ ?DUP IF >R 2DROP DROP R> R> DROP 0 SWAP EXIT THEN
    R@ SAMPLE.NEXT @ R> 4 ROLL DUP >R SAMPLE-PUBLISH
    DUP IF R> DROP 0 SWAP ELSE R> SAMPLE.FRAMES @ SWAP THEN ;
