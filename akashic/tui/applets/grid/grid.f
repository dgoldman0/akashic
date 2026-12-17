\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  grid.f - Persistent worksheet with formulas and CSV interchange
\ =====================================================================
\  A sheet keeps the cells that hold text, each as long as its text, in
\  as many rows and columns as they need; memory bounds them.  Columns are
\  named by letters as spreadsheets name them: A to Z, then AA, AB and on.
\  Cell source text is persisted in /grid.csv. Formulas begin with '='
\  and support integer literals, A1 references, parentheses, + - * /, and
\  SUM(A1:B4).
\
\  Entry: GRID-ENTRY ( desc -- )  for Desk
\         GRID-RUN   ( -- )       standalone
\ =====================================================================

PROVIDED akashic-tui-grid

REQUIRE ../../widgets/prompt.f
REQUIRE ../../widgets/dialog.f
REQUIRE ../../widgets/text-grid.f
REQUIRE ../../widgets/field.f
REQUIRE ../../app-desc.f
REQUIRE ../../app-shell.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../draw.f
REQUIRE ../../region.f
REQUIRE ../../keys.f
REQUIRE ../../widget.f
REQUIRE ../../../utils/fs/vfs.f
REQUIRE ../../../utils/fs/vfs-access.f
REQUIRE ../../../utils/fs/vfs-replace.f
REQUIRE ../../../utils/fs/place-replace.f
REQUIRE ../../../utils/string.f
REQUIRE ../../../utils/buffer-writer.f
REQUIRE ../../../utils/record-table.f
REQUIRE ../../../text/utf8.f
REQUIRE ../../../runtime/state-layout.f
REQUIRE ../../../interop/capability.f
REQUIRE ../../../interop/endpoint.f
REQUIRE ../../../interop/resource.f
REQUIRE ../../../interop/place-resource.f

20 CONSTANT _GRID-EVAL-DEPTH
_GRID-EVAL-DEPTH CONSTANT _GRID-PARSE-DEPTH

\ Where a sheet's positions stop: the canonical text grid it is shown
\ through counts rows and cell columns in 32 bits (semantic-
\ collections.f).  A row shows under the header row, so the last row's
\ place and the sheet's height below the header must fit; a column shows
\ at its place times the widest cell, after the widest row header, a
\ ten-digit row number and a space.  Memory bounds a sheet long before.
0xFFFFFFFE CONSTANT _GRID-ROW-LIMIT
12 CONSTANT _GRID-CELL-W-MAX
11 CONSTANT _GRID-HDR-W-MAX
0xFFFFFFFF _GRID-HDR-W-MAX - _GRID-CELL-W-MAX / CONSTANT _GRID-COL-LIMIT

\ Room for a cell's name, at most seven letters and ten digits, and for a
\ header's text, at most a cell width or a row header width.
24 CONSTANT _GRID-NAME-ROOM
16 CONSTANT _GRID-HEADER-ROOM

\ The formula bar is one read-only TEXT field aligned with the worksheet
\ across the panel's first row: the selected cell's name in its label at
\ column 1 and the cell's source, as a display shows it, in its value
\ starting at the first data column (_GRID-HDR-W), or one column after a
\ longer name, through the right edge of the visible worksheet.
1 CONSTANT _GRID-FBAR-NAME-COL

\ A cell that holds text is one record of the sheet's table, which keeps
\ its records in row order, then column order, by their keys.  The text
\ lies on the heap, as long as it is.  A cell with no text has no record.
 0 CONSTANT _GC-KEY       \ the row in the high 32 bits, the column below
 8 CONSTANT _GC-VALUE
16 CONSTANT _GC-STATUS
24 CONSTANT _GC-MARK
32 CONSTANT _GC-TEXT
40 CONSTANT _GC-LEN
48 CONSTANT _GRID-REC-SZ

0  CONSTANT _GRID-ST-TEXT
1  CONSTANT _GRID-ST-NUMBER
2  CONSTANT _GRID-ST-FORMULA
-1 CONSTANT _GRID-ST-ERROR
-2 CONSTANT _GRID-ST-CYCLE
-3 CONSTANT _GRID-ST-DEPTH

: _GRID-ST-ERROR?  ( status -- flag ) 0< ;

0 CONSTANT _GRID-PRM-NONE
1 CONSTANT _GRID-PRM-EDIT
2 CONSTANT _GRID-PRM-GOTO

0 CONSTANT _GRID-L-S-OK
1 CONSTANT _GRID-L-S-MISSING
2 CONSTANT _GRID-L-S-IO
4 CONSTANT _GRID-L-S-INVALID
5 CONSTANT _GRID-L-S-CAPACITY
7 CONSTANT _GRID-L-S-RECOVERY
8 CONSTANT _GRID-L-S-NOMEM

VARIABLE _GRID-CURRENT-STATE
0 _GRID-CURRENT-STATE !
VARIABLE _GRID-CURRENT-INSTANCE
0 _GRID-CURRENT-INSTANCE !
CMP-LAYOUT-BEGIN

_GRID-CURRENT-STATE RTAB-SIZE CMP-FIELD: _GRID-SHEET
_GRID-CURRENT-STATE CMP-CELL: _GRID-IO-BUF
_GRID-CURRENT-STATE CMP-CELL: _GRID-IO-U
_GRID-CURRENT-STATE CMP-CELL: _GRID-IO-ROOM
_GRID-CURRENT-STATE CMP-CELL: _GRID-MAX-ROW
_GRID-CURRENT-STATE CMP-CELL: _GRID-MAX-COL
_GRID-CURRENT-STATE CMP-CELL: _GRID-SEL-ROW
_GRID-CURRENT-STATE CMP-CELL: _GRID-SEL-COL
_GRID-CURRENT-STATE CMP-CELL: _GRID-SCROLL-ROW
_GRID-CURRENT-STATE CMP-CELL: _GRID-SCROLL-COL
_GRID-CURRENT-STATE CMP-CELL: _GRID-DIRTY
\ Set when the user agreed to discard unsaved changes and close, so the
\ close Grid then asks for goes ahead.
_GRID-CURRENT-STATE CMP-CELL: _GRID-DISCARD-ARMED
_GRID-CURRENT-STATE VFA-SCOPE-SIZE CMP-FIELD: _GRID-LOAD-SCOPE
_GRID-CURRENT-STATE VREPL-SIZE CMP-FIELD: _GRID-REPLACE
_GRID-CURRENT-STATE CMP-CELL: _GRID-SOURCE-BLOCKED
_GRID-CURRENT-STATE CBW-SIZE CMP-FIELD: _GRID-IO-WRITER

\ ---------------------------------------------------------------------
\ The sheet's table
\ ---------------------------------------------------------------------

: _GRID-KEY  ( row col -- key )  SWAP 32 LSHIFT OR ;
: _GRID-KEY-ROW  ( key -- row )  32 RSHIFT ;
: _GRID-KEY-COL  ( key -- col )  0xFFFFFFFF AND ;

\ Record INDEX of TABLE.
: _GRID-NTH  ( index table -- record )  _GRID-REC-SZ RTAB-NTH ;

\ _GRID-FIND-IN ( key table -- index found? )
\   Where KEY is among TABLE's records, or where it belongs.  Keys compare
\   unsigned, since a row's 32 bits reach a key's top bit.
VARIABLE _GF-KEY
VARIABLE _GF-TABLE

: _GRID-FIND-IN  ( key table -- index found? )
    _GF-TABLE ! _GF-KEY !
    0 _GF-TABLE @ RTAB-COUNT@
    BEGIN 2DUP < WHILE
        2DUP + 1 RSHIFT
        DUP _GF-TABLE @ _GRID-NTH @
        DUP _GF-KEY @ = IF DROP NIP NIP -1 EXIT THEN
        _GF-KEY @ U< IF 1+ ROT DROP SWAP ELSE NIP THEN
    REPEAT
    DROP 0 ;

\ The record of the cell at ROW COL, or 0 when the cell holds no text.
: _GRID-CELL  ( row col -- record|0 )
    _GRID-KEY _GRID-SHEET _GRID-FIND-IN
    IF _GRID-SHEET _GRID-NTH ELSE DROP 0 THEN ;

: _GRID-REC-TEXT  ( record -- addr len )
    DUP _GC-TEXT + @ SWAP _GC-LEN + @ ;

\ The text of the cell at ROW COL, empty when it holds none.
: _GRID-SOURCE@  ( row col -- addr len )
    _GRID-CELL ?DUP IF _GRID-REC-TEXT ELSE 0 0 THEN ;

\ Free each record's text, then the records.
: _GRID-TABLE-FREE  ( table -- )
    DUP RTAB-COUNT@ 0 ?DO
        I OVER _GRID-NTH _GC-TEXT + @ FREE
    LOOP
    _GRID-REC-SZ RTAB-FREE ;

: _GRID-CLEAR-MODEL  ( -- )
    _GRID-SHEET _GRID-TABLE-FREE
    0 _GRID-MAX-ROW ! 0 _GRID-MAX-COL ! ;

\ _GRID-PUT ( addr len row col table -- status )
\   Give the cell at ROW COL of TABLE a copy of the text, or take its
\   record away when the text is empty.  _GRID-L-S-NOMEM, with the table
\   as it was, when memory cannot hold the copy or the record.
VARIABLE _GS-A
VARIABLE _GS-U
VARIABLE _GS-KEY
VARIABLE _GS-TABLE
VARIABLE _GS-I
VARIABLE _GS-NEW

: _GRID-PUT  ( addr len row col table -- status )
    _GS-TABLE ! _GRID-KEY _GS-KEY ! _GS-U ! _GS-A !
    _GS-KEY @ _GS-TABLE @ _GRID-FIND-IN SWAP _GS-I !
    _GS-U @ 0= IF
        IF
            _GS-I @ _GS-TABLE @ _GRID-NTH _GC-TEXT + @ FREE
            _GS-I @ _GS-TABLE @ _GRID-REC-SZ RTAB-DELETE
        THEN
        _GRID-L-S-OK EXIT
    THEN
    _GS-U @ ALLOCATE IF 2DROP _GRID-L-S-NOMEM EXIT THEN _GS-NEW !
    _GS-A @ _GS-NEW @ _GS-U @ CMOVE
    DUP IF
        _GS-I @ _GS-TABLE @ _GRID-NTH _GC-TEXT + @ FREE
    ELSE
        1 _GS-TABLE @ _GRID-REC-SZ RTAB-ROOM IF
            DROP _GS-NEW @ FREE _GRID-L-S-NOMEM EXIT
        THEN
        _GS-I @ _GS-TABLE @ _GRID-REC-SZ RTAB-INSERT
        _GS-KEY @ SWAP _GC-KEY + !
    THEN DROP
    _GS-I @ _GS-TABLE @ _GRID-NTH >R
    _GS-NEW @ R@ _GC-TEXT + !
    _GS-U @ R@ _GC-LEN + !
    0 R@ _GC-VALUE + !
    _GRID-ST-TEXT R@ _GC-STATUS + !
    0 R> _GC-MARK + !
    _GRID-L-S-OK ;

: _GRID-SET-CELL  ( addr len row col -- status )
    _GRID-SHEET _GRID-PUT ;

\ Taking a record away needs no memory.
: _GRID-CLEAR-CELL  ( row col -- )
    0 0 2SWAP _GRID-SET-CELL DROP ;

\ The last row and column that hold text, 0 0 when none does.
: _GRID-RECALC-MAX  ( -- )
    0 _GRID-MAX-ROW ! 0 _GRID-MAX-COL !
    _GRID-SHEET RTAB-COUNT@ 0 ?DO
        I _GRID-SHEET _GRID-NTH @
        DUP _GRID-KEY-ROW _GRID-MAX-ROW @ MAX _GRID-MAX-ROW !
        _GRID-KEY-COL _GRID-MAX-COL @ MAX _GRID-MAX-COL !
    LOOP ;

\ ---------------------------------------------------------------------
\ The I/O buffer
\ ---------------------------------------------------------------------

\ A load or a save takes a buffer of the bytes it moves, and gives it
\ back when it ends.
: _GRID-IO-DROP  ( -- )
    _GRID-IO-BUF @ ?DUP IF FREE THEN
    0 _GRID-IO-BUF ! 0 _GRID-IO-ROOM ! 0 _GRID-IO-U ! ;

\ _GRID-IO-TAKE ( bytes -- ior )
\   A buffer of BYTES, none for 0; nonzero when memory cannot hold it.
: _GRID-IO-TAKE  ( bytes -- ior )
    _GRID-IO-DROP
    DUP 0= IF EXIT THEN
    DUP ALLOCATE IF 2DROP -1 EXIT THEN
    _GRID-IO-BUF ! _GRID-IO-ROOM ! 0 ;

\ ---------------------------------------------------------------------
\ CSV reader
\ ---------------------------------------------------------------------

\ The reader decodes each field in place, over source it has read: a
\ field's text never takes more bytes than its source, so the text it
\ writes stays behind the byte it reads.  It builds the sheet in a table
\ of its own, which the sheet takes only once the whole source is read.
CREATE _GRID-NEW-SHEET RTAB-SIZE ALLOT
_GRID-NEW-SHEET RTAB-SIZE 0 FILL
VARIABLE _GCSV-POS
VARIABLE _GCSV-W
VARIABLE _GCSV-FIELD
VARIABLE _GCSV-ROW
VARIABLE _GCSV-COL
VARIABLE _GCSV-CH
VARIABLE _GCSV-STATE
VARIABLE _GCSV-ROW-STARTED
VARIABLE _GCSV-STATUS

0 CONSTANT _GCSV-ST-START
1 CONSTANT _GCSV-ST-UNQUOTED
2 CONSTANT _GCSV-ST-QUOTED
3 CONSTANT _GCSV-ST-AFTER-QUOTE

\ The next field starts where the reader is.
: _GCSV-FIELD-RESET  ( -- )
    _GCSV-POS @ DUP _GCSV-W ! _GCSV-FIELD ! ;

\ The parser is deliberately strict.  It never clips a decoded field.
: _GCSV-FAIL  ( status -- flag )
    _GCSV-STATUS ! 0 ;

: _GCSV-FIELD-CHAR  ( c -- )
    _GRID-IO-BUF @ _GCSV-W @ + C!  1 _GCSV-W +! ;

\ A field past the last row or column a sheet can address refuses the
\ whole source.
: _GCSV-FIELD-FINISH  ( -- flag )
    _GCSV-ROW @ _GRID-ROW-LIMIT U< 0=
    _GCSV-COL @ _GRID-COL-LIMIT U< 0= OR IF
        _GRID-L-S-CAPACITY _GCSV-FAIL EXIT
    THEN
    _GCSV-W @ _GCSV-FIELD @ - ?DUP IF
        _GRID-IO-BUF @ _GCSV-FIELD @ + SWAP
        _GCSV-ROW @ _GCSV-COL @ _GRID-NEW-SHEET _GRID-PUT
        ?DUP IF _GCSV-FAIL EXIT THEN
    THEN
    1 _GCSV-COL +! _GCSV-FIELD-RESET -1 ;

: _GCSV-ROW-FINISH  ( -- flag )
    _GCSV-FIELD-FINISH 0= IF 0 EXIT THEN
    1 _GCSV-ROW +! 0 _GCSV-COL ! 0 _GCSV-ROW-STARTED !
    _GCSV-ST-START _GCSV-STATE ! -1 ;

: _GCSV-RECORD-CR  ( -- )
    _GCSV-POS @ 1+ _GRID-IO-U @ >= IF
        _GRID-L-S-INVALID _GCSV-FAIL DROP EXIT
    THEN
    _GRID-IO-BUF @ _GCSV-POS @ + 1+ C@ 10 <> IF
        _GRID-L-S-INVALID _GCSV-FAIL DROP EXIT
    THEN
    _GCSV-ROW-FINISH IF 2 _GCSV-POS +! THEN ;

: _GCSV-QUOTED-CR  ( -- )
    _GCSV-POS @ 1+ _GRID-IO-U @ >= IF
        _GRID-L-S-INVALID _GCSV-FAIL DROP EXIT
    THEN
    _GRID-IO-BUF @ _GCSV-POS @ + 1+ C@ 10 <> IF
        _GRID-L-S-INVALID _GCSV-FAIL DROP EXIT
    THEN
    13 _GCSV-FIELD-CHAR 10 _GCSV-FIELD-CHAR
    2 _GCSV-POS +! ;

: _GCSV-STEP-START  ( -- )
    _GCSV-CH @ CASE
        [CHAR] " OF
            -1 _GCSV-ROW-STARTED !
            _GCSV-ST-QUOTED _GCSV-STATE ! 1 _GCSV-POS +!
        ENDOF
        [CHAR] , OF
            -1 _GCSV-ROW-STARTED !
            _GCSV-FIELD-FINISH IF 1 _GCSV-POS +! THEN
        ENDOF
        10 OF _GCSV-ROW-FINISH IF 1 _GCSV-POS +! THEN ENDOF
        13 OF _GCSV-RECORD-CR ENDOF
        _GCSV-CH @ _GCSV-FIELD-CHAR
        -1 _GCSV-ROW-STARTED !
        _GCSV-ST-UNQUOTED _GCSV-STATE ! 1 _GCSV-POS +!
    ENDCASE ;

: _GCSV-STEP-UNQUOTED  ( -- )
    _GCSV-CH @ CASE
        [CHAR] " OF _GRID-L-S-INVALID _GCSV-FAIL DROP ENDOF
        [CHAR] , OF
            _GCSV-FIELD-FINISH IF
                _GCSV-ST-START _GCSV-STATE ! 1 _GCSV-POS +!
            THEN
        ENDOF
        10 OF _GCSV-ROW-FINISH IF 1 _GCSV-POS +! THEN ENDOF
        13 OF _GCSV-RECORD-CR ENDOF
        _GCSV-CH @ _GCSV-FIELD-CHAR 1 _GCSV-POS +!
    ENDCASE ;

: _GCSV-STEP-QUOTED  ( -- )
    _GCSV-CH @ [CHAR] " = IF
        _GCSV-POS @ 1+ _GRID-IO-U @ < IF
            _GRID-IO-BUF @ _GCSV-POS @ + 1+ C@ [CHAR] " = IF
                [CHAR] " _GCSV-FIELD-CHAR 2 _GCSV-POS +!
                EXIT
            THEN
        THEN
        _GCSV-ST-AFTER-QUOTE _GCSV-STATE ! 1 _GCSV-POS +! EXIT
    THEN
    _GCSV-CH @ 13 = IF _GCSV-QUOTED-CR EXIT THEN
    _GCSV-CH @ _GCSV-FIELD-CHAR 1 _GCSV-POS +! ;

: _GCSV-STEP-AFTER-QUOTE  ( -- )
    _GCSV-CH @ CASE
        [CHAR] , OF
            _GCSV-FIELD-FINISH IF
                _GCSV-ST-START _GCSV-STATE ! 1 _GCSV-POS +!
            THEN
        ENDOF
        10 OF _GCSV-ROW-FINISH IF 1 _GCSV-POS +! THEN ENDOF
        13 OF _GCSV-RECORD-CR ENDOF
        _GRID-L-S-INVALID _GCSV-FAIL DROP
    ENDCASE ;

\ _GRID-SCAN-CSV ( -- status )
\   Read the I/O buffer's CSV into the new table.
: _GRID-SCAN-CSV  ( -- status )
    0 _GCSV-POS ! 0 _GCSV-ROW ! 0 _GCSV-COL !
    0 _GCSV-ROW-STARTED ! 0 _GCSV-STATUS !
    _GCSV-ST-START _GCSV-STATE ! _GCSV-FIELD-RESET
    _GRID-IO-BUF @ _GRID-IO-U @ UTF8-VALID? 0= IF
        _GRID-L-S-INVALID EXIT
    THEN
    BEGIN
        _GCSV-POS @ _GRID-IO-U @ < _GCSV-STATUS @ 0= AND
    WHILE
        _GRID-IO-BUF @ _GCSV-POS @ + C@ _GCSV-CH !
        _GCSV-STATE @ CASE
            _GCSV-ST-START OF _GCSV-STEP-START ENDOF
            _GCSV-ST-UNQUOTED OF _GCSV-STEP-UNQUOTED ENDOF
            _GCSV-ST-QUOTED OF _GCSV-STEP-QUOTED ENDOF
            _GCSV-ST-AFTER-QUOTE OF _GCSV-STEP-AFTER-QUOTE ENDOF
            _GRID-L-S-INVALID _GCSV-FAIL DROP
        ENDCASE
    REPEAT
    _GCSV-STATUS @ ?DUP IF EXIT THEN
    _GCSV-STATE @ _GCSV-ST-QUOTED = IF _GRID-L-S-INVALID EXIT THEN
    _GCSV-ROW-STARTED @ IF
        _GCSV-FIELD-FINISH 0= IF _GCSV-STATUS @ EXIT THEN
    THEN
    _GRID-L-S-OK ;

\ _GRID-PARSE-CSV ( -- status )
\   The sheet takes the CSV's cells, with its last row and column, and
\   gives up its own.  A malformed source, or one memory cannot hold,
\   leaves the sheet as it was.
: _GRID-PARSE-CSV  ( -- status )
    _GRID-NEW-SHEET RTAB-SIZE 0 FILL
    _GRID-SCAN-CSV DUP IF
        _GRID-NEW-SHEET _GRID-TABLE-FREE EXIT
    THEN DROP
    _GRID-CLEAR-MODEL
    _GRID-NEW-SHEET _GRID-SHEET RTAB-SIZE MOVE
    _GRID-NEW-SHEET RTAB-SIZE 0 FILL
    _GRID-RECALC-MAX
    _GRID-L-S-OK ;

VARIABLE _GRID-LOAD-STATUS

\ The whole source, into a buffer of its size.
: _GRID-READ-FILE-BODY  ( -- )
    _GRID-REPLACE VREPL-TARGET$ VFS-FF-READ _GRID-LOAD-SCOPE VFA-SCOPE-OPEN?
    DUP IF
        VFS-IOR-REASON VFS-R-NOENT = IF
            _GRID-L-S-MISSING
        ELSE
            _GRID-L-S-IO
        THEN
        _GRID-LOAD-STATUS ! DROP EXIT
    THEN
    DROP
    DUP VFA-FILE-SIZE? IF 2DROP _GRID-L-S-IO _GRID-LOAD-STATUS ! EXIT THEN
    _GRID-IO-TAKE IF DROP _GRID-L-S-NOMEM _GRID-LOAD-STATUS ! EXIT THEN
    _GRID-IO-BUF @ _GRID-IO-ROOM @ ROT VFA-READ-FILE?
    IF DROP _GRID-L-S-IO _GRID-LOAD-STATUS ! EXIT THEN
    _GRID-IO-U !
    _GRID-L-S-OK _GRID-LOAD-STATUS ! ;

: _GRID-READ-FILE  ( -- status )
    _GRID-L-S-IO _GRID-LOAD-STATUS !
    ['] _GRID-READ-FILE-BODY _GRID-LOAD-SCOPE VFA-SCOPE-CALL
    OR IF _GRID-L-S-IO ELSE _GRID-LOAD-STATUS @ THEN ;

: _GRID-RECOVER  ( -- status )
    _GRID-REPLACE VREPL-RECOVER
    DUP VREPL-S-OK = IF DROP _GRID-L-S-OK EXIT THEN
    DUP VREPL-S-ROLLED-BACK = IF DROP _GRID-L-S-OK EXIT THEN
    VREPL-S-COMMITTED-CLEANUP = IF
        _GRID-L-S-OK ELSE _GRID-L-S-RECOVERY
    THEN ;

\ A source that could not be read blocks saving over it until a load
\ succeeds; one memory could not hold is kept from the same loss.
: _GRID-LOAD  ( -- status )
    _GRID-RECOVER DUP IF -1 _GRID-SOURCE-BLOCKED ! EXIT THEN DROP
    _GRID-READ-FILE DUP _GRID-L-S-MISSING = IF
        DROP _GRID-IO-DROP _GRID-CLEAR-MODEL 0 _GRID-SOURCE-BLOCKED !
        _GRID-L-S-OK EXIT
    THEN
    DUP IF _GRID-IO-DROP -1 _GRID-SOURCE-BLOCKED ! EXIT THEN DROP
    _GRID-PARSE-CSV _GRID-IO-DROP
    DUP IF -1 ELSE 0 THEN _GRID-SOURCE-BLOCKED ! ;

\ ---------------------------------------------------------------------
\ Formula parser
\ ---------------------------------------------------------------------

VARIABLE _GP-SRC
VARIABLE _GP-LEN
VARIABLE _GP-POS
VARIABLE _GP-OK
VARIABLE _GP-DEPTH

CREATE _GP-SAVE-SRC _GRID-PARSE-DEPTH CELLS ALLOT
CREATE _GP-SAVE-LEN _GRID-PARSE-DEPTH CELLS ALLOT
CREATE _GP-SAVE-POS _GRID-PARSE-DEPTH CELLS ALLOT
CREATE _GP-SAVE-OK  _GRID-PARSE-DEPTH CELLS ALLOT

: _GP-PUSH  ( -- flag )
    _GP-DEPTH @ _GRID-PARSE-DEPTH >= IF 0 EXIT THEN
    _GP-SRC @ _GP-SAVE-SRC _GP-DEPTH @ CELLS + !
    _GP-LEN @ _GP-SAVE-LEN _GP-DEPTH @ CELLS + !
    _GP-POS @ _GP-SAVE-POS _GP-DEPTH @ CELLS + !
    _GP-OK  @ _GP-SAVE-OK  _GP-DEPTH @ CELLS + !
    1 _GP-DEPTH +! -1 ;

: _GP-POP  ( -- )
    _GP-DEPTH @ 0= IF EXIT THEN
    -1 _GP-DEPTH +!
    _GP-SAVE-SRC _GP-DEPTH @ CELLS + @ _GP-SRC !
    _GP-SAVE-LEN _GP-DEPTH @ CELLS + @ _GP-LEN !
    _GP-SAVE-POS _GP-DEPTH @ CELLS + @ _GP-POS !
    _GP-SAVE-OK  _GP-DEPTH @ CELLS + @ _GP-OK ! ;

: _GP-PEEK  ( -- c | -1 )
    _GP-POS @ _GP-LEN @ >= IF -1 EXIT THEN
    _GP-SRC @ _GP-POS @ + C@ ;

: _GP-ADV  ( -- )
    _GP-POS @ _GP-LEN @ < IF 1 _GP-POS +! THEN ;

: _GP-SKIP-WS  ( -- )
    BEGIN _GP-PEEK DUP BL = OVER 9 = OR WHILE DROP _GP-ADV REPEAT DROP ;

: _GP-DIGIT?  ( c -- flag )
    DUP [CHAR] 0 >= SWAP [CHAR] 9 <= AND ;

: _GP-UPPER  ( c -- c' )
    DUP [CHAR] a >= OVER [CHAR] z <= AND IF 32 - THEN ;

VARIABLE _GP-EXPECT-CH
: _GP-EXPECT  ( c -- flag )
    _GP-EXPECT-CH ! _GP-SKIP-WS
    _GP-PEEK _GP-EXPECT-CH @ = IF _GP-ADV -1 EXIT THEN
    0 _GP-OK ! 0 ;

VARIABLE _GP-NUM-ACC
: _GP-PARSE-NUMBER  ( -- n )
    0 _GP-NUM-ACC !
    BEGIN _GP-PEEK DUP _GP-DIGIT? WHILE
        [CHAR] 0 - _GP-NUM-ACC @ 10 * + _GP-NUM-ACC ! _GP-ADV
    REPEAT DROP _GP-NUM-ACC @ ;

VARIABLE _GP-COORD-COL
VARIABLE _GP-COORD-ROW
VARIABLE _GP-COORD-DIGITS

: _GP-LETTER?  ( c -- flag )
    _GP-UPPER DUP [CHAR] A >= SWAP [CHAR] Z <= AND ;

\ _GP-PARSE-COORD ( -- row col flag )
\   A cell's name: its column's letters, counted as spreadsheets count
\   them (A is the first column, Z the 26th, AA the 27th), then its row's
\   number.  A name past the last row or column a sheet addresses names
\   no cell.
: _GP-PARSE-COORD  ( -- row col flag )
    _GP-SKIP-WS
    _GP-PEEK _GP-LETTER? 0= IF 0 0 0 EXIT THEN
    0 _GP-COORD-COL !
    BEGIN _GP-PEEK _GP-LETTER? WHILE
        _GP-PEEK _GP-UPPER [CHAR] A - 1+
            _GP-COORD-COL @ 26 * + _GP-COORD-COL !
        _GP-ADV
        _GP-COORD-COL @ _GRID-COL-LIMIT > IF 0 0 0 EXIT THEN
    REPEAT
    0 _GP-COORD-ROW ! 0 _GP-COORD-DIGITS !
    BEGIN _GP-PEEK DUP _GP-DIGIT? WHILE
        [CHAR] 0 - _GP-COORD-ROW @ 10 * + _GP-COORD-ROW !
        1 _GP-COORD-DIGITS +! _GP-ADV
        _GP-COORD-ROW @ _GRID-ROW-LIMIT > IF 0 0 0 EXIT THEN
    REPEAT DROP
    _GP-COORD-DIGITS @ 0= IF 0 0 0 EXIT THEN
    _GP-COORD-ROW @ 0= IF 0 0 0 EXIT THEN
    _GP-COORD-ROW @ 1- _GP-COORD-COL @ 1- -1 ;

: _GP-SUM-START?  ( -- flag )
    _GP-LEN @ _GP-POS @ - 4 < IF 0 EXIT THEN
    _GP-SRC @ _GP-POS @ + C@ _GP-UPPER [CHAR] S <> IF 0 EXIT THEN
    _GP-SRC @ _GP-POS @ + 1+ C@ _GP-UPPER [CHAR] U <> IF 0 EXIT THEN
    _GP-SRC @ _GP-POS @ + 2 + C@ _GP-UPPER [CHAR] M <> IF 0 EXIT THEN
    _GP-SRC @ _GP-POS @ + 3 + C@ [CHAR] ( = ;

VARIABLE _GRID-EVAL-XT
: _GRID-REF-EVAL  ( row col -- value ok )
    _GRID-EVAL-XT @ EXECUTE ;

\ _GRID-SUM-RANGE ( rlo rhi clo chi -- sum )
\   The sum of the range's cells that hold text, as the evaluator reads
\   them; a cell with none counts 0.  The walk goes through the sheet's
\   records from the range's first cell, and keeps its place on the
\   stacks, since a cell it reads may hold a SUM of its own.
: _GRID-SUM-ONE  ( key -- value ok )
    DUP _GRID-KEY-ROW SWAP _GRID-KEY-COL _GRID-REF-EVAL ;

: _GRID-SUM-RANGE  ( rlo rhi clo chi -- sum )
    2>R
    OVER 2R@ DROP _GRID-KEY _GRID-SHEET _GRID-FIND-IN DROP
    ROT DROP 0 SWAP
    BEGIN
        DUP _GRID-SHEET RTAB-COUNT@ < 0= IF DROP NIP 2R> 2DROP EXIT THEN
        DUP _GRID-SHEET _GRID-NTH @
        DUP _GRID-KEY-ROW 4 PICK U> IF 2DROP NIP 2R> 2DROP EXIT THEN
        DUP _GRID-KEY-COL 2R@ 1+ WITHIN IF
            _GRID-SUM-ONE IF ROT + SWAP ELSE DROP 0 _GP-OK ! THEN
        ELSE DROP THEN
        1+
    AGAIN ;

VARIABLE _GPS-R1
VARIABLE _GPS-C1
VARIABLE _GPS-R2
VARIABLE _GPS-C2

: _GP-PARSE-SUM  ( -- value )
    4 _GP-POS +!
    _GP-PARSE-COORD 0= IF 2DROP 0 _GP-OK ! 0 EXIT THEN
    _GPS-C1 ! _GPS-R1 !
    [CHAR] : _GP-EXPECT 0= IF 0 EXIT THEN
    _GP-PARSE-COORD 0= IF 2DROP 0 _GP-OK ! 0 EXIT THEN
    _GPS-C2 ! _GPS-R2 !
    [CHAR] ) _GP-EXPECT DROP
    _GPS-R1 @ _GPS-R2 @ MIN  _GPS-R1 @ _GPS-R2 @ MAX
    _GPS-C1 @ _GPS-C2 @ MIN  _GPS-C1 @ _GPS-C2 @ MAX
    _GRID-SUM-RANGE ;

VARIABLE _GP-EXPR-XT
: _GP-EXPR  ( -- value ) _GP-EXPR-XT @ EXECUTE ;

: _GP-PARSE-PRIMARY  ( -- value )
    _GP-SKIP-WS
    _GP-PEEK DUP [CHAR] ( = IF
        DROP _GP-ADV _GP-EXPR [CHAR] ) _GP-EXPECT DROP EXIT
    THEN
    DUP _GP-DIGIT? IF DROP _GP-PARSE-NUMBER EXIT THEN
    DROP
    _GP-SUM-START? IF _GP-PARSE-SUM EXIT THEN
    _GP-PARSE-COORD 0= IF
        2DROP 0 _GP-OK ! _GP-ADV 0 EXIT
    THEN
    _GRID-REF-EVAL 0= IF DROP 0 _GP-OK ! 0 THEN ;

: _GP-PARSE-FACTOR  ( -- value )
    _GP-SKIP-WS _GP-PEEK
    DUP [CHAR] - = IF DROP _GP-ADV RECURSE NEGATE EXIT THEN
    DUP [CHAR] + = IF DROP _GP-ADV RECURSE EXIT THEN
    DROP _GP-PARSE-PRIMARY ;

: _GP-PARSE-TERM  ( -- value )
    _GP-PARSE-FACTOR
    BEGIN
        _GP-SKIP-WS _GP-PEEK DUP [CHAR] * = OVER [CHAR] / = OR
    WHILE
        _GP-ADV _GP-PARSE-FACTOR SWAP
        \ WHILE admitted only * and /.
        [CHAR] * = IF
            *
        ELSE
            DUP 0= IF 2DROP 0 0 _GP-OK ! ELSE / THEN
        THEN
    REPEAT DROP ;

: _GP-PARSE-EXPR  ( -- value )
    _GP-PARSE-TERM
    BEGIN
        _GP-SKIP-WS _GP-PEEK DUP [CHAR] + = OVER [CHAR] - = OR
    WHILE
        _GP-ADV _GP-PARSE-TERM SWAP
        \ WHILE admitted only + and -.
        [CHAR] + = IF + ELSE - THEN
    REPEAT DROP ;

' _GP-PARSE-EXPR _GP-EXPR-XT !

\ The dependency stack and its parallel error stack have one shared,
\ explicit capacity.  _GE-PUSH checks that capacity before either write.
CREATE _GE-CELL-STACK _GRID-EVAL-DEPTH CELLS ALLOT
CREATE _GE-ERROR-STACK _GRID-EVAL-DEPTH CELLS ALLOT
VARIABLE _GE-DEPTH
VARIABLE _GE-VALUE
VARIABLE _GE-STATUS
VARIABLE _GE-OK

: _GE-PUSH  ( cell -- cell flag )
    _GE-DEPTH @ DUP 0< SWAP _GRID-EVAL-DEPTH >= OR IF 0 EXIT THEN
    DUP _GE-CELL-STACK _GE-DEPTH @ CELLS + !
    _GRID-ST-ERROR _GE-ERROR-STACK _GE-DEPTH @ CELLS + !
    1 _GE-DEPTH +! -1 ;

: _GE-CELL@  ( -- cell )
    _GE-CELL-STACK _GE-DEPTH @ 1- CELLS + @ ;

: _GE-ERROR@  ( -- status )
    _GE-DEPTH @ 0= IF _GRID-ST-ERROR EXIT THEN
    _GE-ERROR-STACK _GE-DEPTH @ 1- CELLS + @ ;

: _GE-NOTE-ERROR  ( status -- )
    _GE-DEPTH @ 0= IF DROP EXIT THEN
    _GE-ERROR-STACK _GE-DEPTH @ 1- CELLS +
    DUP @ _GRID-ST-ERROR = IF ! ELSE 2DROP THEN ;

: _GE-POP  ( -- )
    _GE-DEPTH @ 0> IF -1 _GE-DEPTH +! THEN ;

: _GE-FINISH  ( value status ok -- value ok )
    _GE-OK ! _GE-STATUS ! _GE-VALUE !
    _GE-VALUE @ _GE-CELL@ _GC-VALUE + !
    _GE-STATUS @ _GE-CELL@ _GC-STATUS + !
    2 _GE-CELL@ _GC-MARK + !
    _GE-POP
    _GE-OK @ 0= IF _GE-STATUS @ _GE-NOTE-ERROR THEN
    _GE-VALUE @ _GE-OK @ ;

VARIABLE _GP-RESULT
VARIABLE _GP-RESULT-OK

: _GRID-EVAL-FORMULA  ( addr len -- value ok )
    _GP-PUSH 0= IF
        2DROP _GRID-ST-DEPTH _GE-NOTE-ERROR 0 0 EXIT
    THEN
    _GP-LEN ! _GP-SRC ! 0 _GP-POS ! -1 _GP-OK !
    _GP-EXPR _GP-RESULT !
    _GP-SKIP-WS
    _GP-POS @ _GP-LEN @ <> IF 0 _GP-OK ! THEN
    _GP-OK @ _GP-RESULT-OK !
    _GP-POP
    _GP-RESULT @ _GP-RESULT-OK @ ;

\ ---------------------------------------------------------------------
\ Cell evaluator with cycle detection
\ ---------------------------------------------------------------------

: _GRID-EVAL-CELL  ( row col -- value ok )
    _GRID-CELL DUP 0= IF DROP 0 -1 EXIT THEN    \ a cell with no text is 0
    DUP _GC-MARK + @ 2 = IF
        DUP _GC-STATUS + @ DUP _GRID-ST-ERROR? IF
            _GE-NOTE-ERROR DROP 0 0 EXIT
        THEN
        DROP _GC-VALUE + @ -1 EXIT
    THEN
    DUP _GC-MARK + @ 1 = IF
        _GRID-ST-CYCLE OVER _GC-STATUS + !
        2 SWAP _GC-MARK + !
        _GRID-ST-CYCLE _GE-NOTE-ERROR 0 0 EXIT
    THEN
    _GE-PUSH 0= IF
        _GRID-ST-DEPTH OVER _GC-STATUS + !
        2 SWAP _GC-MARK + !
        _GRID-ST-DEPTH _GE-NOTE-ERROR 0 0 EXIT
    THEN
    DROP
    1 _GE-CELL@ _GC-MARK + !
    _GE-CELL@ _GC-TEXT + @ C@ [CHAR] = = IF
        _GE-CELL@ _GC-TEXT + @ 1+
        _GE-CELL@ _GC-LEN + @ 1- _GRID-EVAL-FORMULA
        0= IF DROP 0 _GE-ERROR@ 0 _GE-FINISH
        ELSE _GRID-ST-FORMULA -1 _GE-FINISH THEN
        EXIT
    THEN
    _GE-CELL@ _GRID-REC-TEXT STR>NUM
    IF _GRID-ST-NUMBER -1 _GE-FINISH
    ELSE DROP 0 _GRID-ST-TEXT -1 _GE-FINISH THEN ;

' _GRID-EVAL-CELL _GRID-EVAL-XT !

\ Evaluating cells changes no record's place, so the walks by index hold.
: _GRID-RECALCULATE  ( -- )
    0 _GE-DEPTH ! 0 _GP-DEPTH !
    _GRID-SHEET RTAB-COUNT@ 0 ?DO
        0 I _GRID-SHEET _GRID-NTH _GC-MARK + !
    LOOP
    _GRID-SHEET RTAB-COUNT@ 0 ?DO
        I _GRID-SHEET _GRID-NTH @
        DUP _GRID-KEY-ROW SWAP _GRID-KEY-COL _GRID-EVAL-CELL 2DROP
    LOOP
    _GRID-RECALC-MAX ;

\ ---------------------------------------------------------------------
\ CSV writer
\ ---------------------------------------------------------------------

: _GIO-SYNC-LENGTH  ( -- )
    _GRID-IO-WRITER CBW-LENGTH@ _GRID-IO-U ! ;

: _GIO-APPEND  ( addr len -- )
    _GRID-IO-WRITER CBW-APPEND DROP
    _GIO-SYNC-LENGTH ;

: _GIO-CHAR  ( c -- )
    _GRID-IO-WRITER CBW-CHAR DROP
    _GIO-SYNC-LENGTH ;

VARIABLE _GQ-A
VARIABLE _GQ-U

: _GRID-CSV-QUOTE?  ( addr len -- flag )
    _GQ-U ! _GQ-A !
    _GQ-U @ 0 ?DO
        _GQ-A @ I + C@ DUP [CHAR] , = OVER [CHAR] " = OR
        OVER 10 = OR SWAP 13 = OR IF -1 UNLOOP EXIT THEN
    LOOP 0 ;

: _GRID-CSV-FIELD!  ( addr len -- )
    2DUP _GRID-CSV-QUOTE? 0= IF _GIO-APPEND EXIT THEN
    [CHAR] " _GIO-CHAR
    _GQ-U ! _GQ-A !
    _GQ-U @ 0 ?DO
        _GQ-A @ I + C@ DUP _GIO-CHAR
        [CHAR] " = IF [CHAR] " _GIO-CHAR THEN
    LOOP
    [CHAR] " _GIO-CHAR ;

\ The bytes a text takes as a CSV field: quoted, with each quote
\ doubled, when it holds a comma, a quote or a line break.
: _GRID-CSV-FIELD-BYTES  ( addr len -- bytes )
    2DUP _GRID-CSV-QUOTE? 0= IF NIP EXIT THEN
    DUP 2 + -ROT
    0 ?DO
        DUP I + C@ [CHAR] " = IF SWAP 1+ SWAP THEN
    LOOP DROP ;

\ The bytes the sheet takes as CSV: each row up to the last that holds
\ text, each with every column up to the last, so a comma between two
\ fields and a line break after the last, and the cells' fields.
: _GRID-CSV-BYTES  ( -- bytes )
    _GRID-MAX-ROW @ 1+ _GRID-MAX-COL @ 1+ *
    _GRID-SHEET RTAB-COUNT@ 0 ?DO
        I _GRID-SHEET _GRID-NTH _GRID-REC-TEXT _GRID-CSV-FIELD-BYTES +
    LOOP ;

\ _GRID-SERIALIZE ( -- status )
\   The sheet as CSV, in an I/O buffer of its size; the records come in
\   the order the fields go out.  _GRID-L-S-NOMEM when memory cannot
\   hold the buffer.
: _GRID-SERIALIZE  ( -- status )
    _GRID-RECALC-MAX
    _GRID-CSV-BYTES _GRID-IO-TAKE IF _GRID-L-S-NOMEM EXIT THEN
    _GRID-IO-BUF @ _GRID-IO-ROOM @ _GRID-IO-WRITER CBW-INIT IF
        _GRID-IO-DROP _GRID-L-S-INVALID EXIT
    THEN
    0
    _GRID-MAX-ROW @ 1+ 0 ?DO
        _GRID-MAX-COL @ 1+ 0 ?DO
            DUP _GRID-SHEET RTAB-COUNT@ < IF
                DUP _GRID-SHEET _GRID-NTH DUP @ J I _GRID-KEY = IF
                    _GRID-REC-TEXT _GRID-CSV-FIELD! 1+
                ELSE DROP THEN
            THEN
            I _GRID-MAX-COL @ < IF [CHAR] , _GIO-CHAR THEN
        LOOP
        10 _GIO-CHAR
    LOOP DROP
    _GIO-SYNC-LENGTH
    _GRID-IO-WRITER CBW-STATUS@ CBW-S-OK = IF _GRID-L-S-OK EXIT THEN
    _GRID-IO-DROP _GRID-L-S-INVALID ;

VARIABLE _GRID-SAVE-IOR

: _GRID-WRITE  ( -- ior )
    _GRID-SOURCE-BLOCKED @ IF _GRID-L-S-RECOVERY EXIT THEN
    _GRID-IO-BUF @ _GRID-IO-U @ _GRID-REPLACE VREPL-REPLACE
    DUP VREPL-S-OK = IF DROP 0 EXIT THEN
    DUP VREPL-S-COMMITTED-CLEANUP = IF DROP 0 EXIT THEN
    \ A verified rollback or pre-publication I/O failure leaves the old
    \ target authoritative and the in-memory sheet retryable.  Only states
    \ whose winning generation is ambiguous block another save until load
    \ recovery succeeds.
    DUP VREPL-S-RECOVERY =
    OVER VREPL-S-MARKER-CORRUPT = OR
    OVER VREPL-S-UNCERTAIN = OR IF
        -1 _GRID-SOURCE-BLOCKED !
    THEN ;

\ ---------------------------------------------------------------------
\ UI state and status helpers
\ ---------------------------------------------------------------------

_GRID-CURRENT-STATE CMP-CELL: _GRID-E-BODY
_GRID-CURRENT-STATE CMP-CELL: _GRID-E-SBAR
_GRID-CURRENT-STATE CMP-CELL: _GRID-E-SBAR-CELL
_GRID-CURRENT-STATE CMP-CELL: _GRID-E-SBAR-STATE

_GRID-CURRENT-STATE 40 CMP-FIELD: _GRID-PANEL
_GRID-CURRENT-STATE CMP-CELL: _GRID-PANEL-RGN
_GRID-CURRENT-STATE CMP-CELL: _GRID-TGRID-WIDGET
_GRID-CURRENT-STATE CMP-CELL: _GRID-TGRID-RGN
_GRID-CURRENT-STATE CMP-CELL: _GRID-TGRID-DIRTY
_GRID-CURRENT-STATE CMP-CELL: _GRID-TGRID-ACTIVE-A
_GRID-CURRENT-STATE CMP-CELL: _GRID-TGRID-ACTIVE-U
_GRID-CURRENT-STATE CMP-CELL: _GRID-TGRID-BOUND-W
_GRID-CURRENT-STATE CMP-CELL: _GRID-TGRID-BOUND-H
_GRID-CURRENT-STATE CMP-CELL: _GRID-TGRID-BOUND-CELL-W
\ The worksheet's models are built in two banks on the heap, each grown to
\ the model it must hold: the widget shows one while the next is built in
\ the other.  Binding checks a model with work that grows the same way.
\ Each is a block: its address, then the bytes it holds.
_GRID-CURRENT-STATE 16 CMP-FIELD: _GRID-TGRID-BANK-A
_GRID-CURRENT-STATE 16 CMP-FIELD: _GRID-TGRID-BANK-B
_GRID-CURRENT-STATE 16 CMP-FIELD: _GRID-TGRID-WORK
\ Set while the last model would not fit in memory, so that one notice
\ says so.
_GRID-CURRENT-STATE CMP-CELL: _GRID-TGRID-SHORT
_GRID-CURRENT-STATE USCOL-BUILDER-SIZE CMP-FIELD: _GRID-TGRID-BUILDER
_GRID-CURRENT-STATE USCOL-SUMMARY-SIZE CMP-FIELD: _GRID-TGRID-SUMMARY

_GRID-CURRENT-STATE CMP-CELL: _GRID-FBAR-WIDGET
_GRID-CURRENT-STATE CMP-CELL: _GRID-FBAR-RGN
_GRID-CURRENT-STATE CMP-CELL: _GRID-FBAR-DIRTY
_GRID-CURRENT-STATE CMP-CELL: _GRID-FBAR-ACTIVE-A
_GRID-CURRENT-STATE CMP-CELL: _GRID-FBAR-REVISION
_GRID-CURRENT-STATE CMP-CELL: _GRID-FBAR-BOUND-W
_GRID-CURRENT-STATE CMP-CELL: _GRID-FBAR-BOUND-VAL-AT
_GRID-CURRENT-STATE 16 CMP-FIELD: _GRID-FBAR-BANK-A
_GRID-CURRENT-STATE 16 CMP-FIELD: _GRID-FBAR-BANK-B
_GRID-CURRENT-STATE CMP-CELL: _GRID-FBAR-SHORT
_GRID-CURRENT-STATE UFLD-BUILDER-SIZE CMP-FIELD: _GRID-FBAR-BUILDER

_GRID-CURRENT-STATE CMP-CELL: _GRID-PROMPT
_GRID-CURRENT-STATE CMP-CELL: _GRID-PROMPT-RGN
_GRID-CURRENT-STATE CMP-CELL: _GRID-PROMPT-MODE
_GRID-CURRENT-STATE 4 CMP-FIELD: _GRID-CHAR-BUF

_GRID-CURRENT-STATE _GRID-NAME-ROOM CMP-FIELD: _GRID-NAME-BUF
VARIABLE _GN-L
VARIABLE _GN-U

\ _GRID-COL-LETTERS ( col -- addr len )
\   A column's letters, counted as spreadsheets count them.  They go in
\   from the end of the name's room, the last first, then move to its
\   start.
: _GRID-COL-LETTERS  ( col -- addr len )
    _GRID-NAME-ROOM _GN-U !
    1+ BEGIN DUP WHILE
        1- 26 /MOD SWAP [CHAR] A +
        -1 _GN-U +! _GRID-NAME-BUF _GN-U @ + C!
    REPEAT DROP
    _GRID-NAME-ROOM _GN-U @ - _GN-L !
    _GRID-NAME-BUF _GN-U @ + _GRID-NAME-BUF _GN-L @ MOVE
    _GRID-NAME-BUF _GN-L @ ;

\ A cell's name: its column's letters, then its row's number.
: _GRID-CELL-NAME  ( row col -- addr len )
    _GRID-COL-LETTERS 2DROP
    1+ NUM>STR DUP >R
    _GRID-NAME-BUF _GN-L @ + SWAP MOVE
    _GRID-NAME-BUF _GN-L @ R> + ;

_GRID-CURRENT-STATE 72 CMP-FIELD: _GRID-STATE-BUF
_GRID-CURRENT-STATE CMP-CELL: _GRID-STATE-U
VARIABLE _GSA-A
VARIABLE _GSA-U
VARIABLE _GSA-N

: _GSTATE-RESET  ( -- ) 0 _GRID-STATE-U ! ;

: _GSTATE-APPEND  ( addr len -- )
    _GSA-U ! _GSA-A !
    72 _GRID-STATE-U @ - 0 MAX _GSA-U @ MIN _GSA-N !
    _GSA-A @ _GRID-STATE-BUF _GRID-STATE-U @ + _GSA-N @ CMOVE
    _GSA-N @ _GRID-STATE-U +! ;

: _GRID-UPDATE-STATUS  ( -- )
    _GRID-E-SBAR-CELL @ ?DUP IF
        S" text" _GRID-SEL-ROW @ _GRID-SEL-COL @ _GRID-CELL-NAME
        UTUI-SET-ATTR
    THEN
    _GSTATE-RESET S" Grid  |  " _GSTATE-APPEND
    _GRID-SEL-ROW @ _GRID-SEL-COL @ _GRID-CELL
    ?DUP IF _GC-STATUS + @ ELSE _GRID-ST-TEXT THEN
    CASE
        _GRID-ST-DEPTH OF S" Depth" _GSTATE-APPEND ENDOF
        _GRID-ST-CYCLE OF S" Cycle" _GSTATE-APPEND ENDOF
        _GRID-ST-ERROR OF S" Error" _GSTATE-APPEND ENDOF
        _GRID-ST-FORMULA OF S" Formula" _GSTATE-APPEND ENDOF
        _GRID-ST-NUMBER OF S" Number" _GSTATE-APPEND ENDOF
        S" Text" _GSTATE-APPEND
    ENDCASE
    S"   |  " _GSTATE-APPEND
    _GRID-SOURCE-BLOCKED @ IF
        _GRID-DIRTY @ IF S" Source blocked / Unsaved"
        ELSE S" Source blocked" THEN
    ELSE
        _GRID-DIRTY @ IF S" Unsaved" ELSE S" Saved" THEN
    THEN _GSTATE-APPEND
    _GRID-E-SBAR-STATE @ ?DUP IF
        S" text" _GRID-STATE-BUF _GRID-STATE-U @ UTUI-SET-ATTR
    THEN ;

: _GRID-INVALIDATE  ( -- )
    -1 _GRID-TGRID-DIRTY ! -1 _GRID-FBAR-DIRTY !
    _GRID-PANEL WDG-DIRTY
    _GRID-UPDATE-STATUS ;

\ _GRID-SAVE ( -- ior )
\   Write the sheet over its source: 0, or a replace status, which is
\   VREPL-S-NOMEM when memory cannot hold the sheet's CSV.  The save gives
\   its buffer back whatever the outcome.
: _GRID-SAVE  ( -- ior )
    _GRID-SERIALIZE ?DUP IF
        _GRID-L-S-NOMEM = IF VREPL-S-NOMEM ELSE VREPL-S-INVALID THEN
    ELSE
        _GRID-WRITE
    THEN
    _GRID-SAVE-IOR !
    _GRID-IO-DROP
    _GRID-SAVE-IOR @ 0= IF 0 _GRID-DIRTY ! THEN
    _GRID-INVALIDATE
    _GRID-SAVE-IOR @ ;

: _GRID-COMMIT  ( -- )
    -1 _GRID-DIRTY !
    _GRID-INVALIDATE ;

\ ---------------------------------------------------------------------
\ Prompt and navigation
\ ---------------------------------------------------------------------

VARIABLE _GRID-SHOW-MODE
VARIABLE _GRID-SHOW-LA
VARIABLE _GRID-SHOW-LU
VARIABLE _GRID-SHOW-IA
VARIABLE _GRID-SHOW-IU

: _GRID-SHOW-PROMPT  ( mode label-a label-u initial-a initial-u -- )
    _GRID-SHOW-IU ! _GRID-SHOW-IA ! _GRID-SHOW-LU ! _GRID-SHOW-LA !
    _GRID-SHOW-MODE !
    _GRID-PROMPT @ 0= IF EXIT THEN
    _GRID-SHOW-MODE @ _GRID-PROMPT-MODE !
    _GRID-SHOW-LA @ _GRID-SHOW-LU @
    _GRID-SHOW-IA @ _GRID-SHOW-IU @ _GRID-PROMPT @ PRM-SHOW ;

: _GRID-BEGIN-EDIT  ( -- )
    _GRID-PRM-EDIT S" Edit cell:"
    _GRID-SEL-ROW @ _GRID-SEL-COL @ _GRID-SOURCE@ _GRID-SHOW-PROMPT ;

: _GRID-BEGIN-REPLACE  ( addr len -- )
    >R >R _GRID-PRM-EDIT S" Edit cell:" R> R> _GRID-SHOW-PROMPT ;

: _GRID-BEGIN-GOTO  ( -- )
    _GRID-PRM-GOTO S" Go to cell:"
    _GRID-SEL-ROW @ _GRID-SEL-COL @ _GRID-CELL-NAME
    _GRID-SHOW-PROMPT ;

\ A name typed to go to a cell is read as a formula reads one, and names
\ a cell only when nothing follows it.
: _GRID-NAME>COORD  ( addr len -- row col flag )
    STR-TRIM _GP-LEN ! _GP-SRC ! 0 _GP-POS !
    _GP-PARSE-COORD 0= IF 2DROP 0 0 0 EXIT THEN
    _GP-POS @ _GP-LEN @ <> IF 2DROP 0 0 0 EXIT THEN
    -1 ;

_GRID-CURRENT-STATE CMP-CELL: _GRID-CELL-W
_GRID-CURRENT-STATE CMP-CELL: _GRID-HDR-W
_GRID-CURRENT-STATE CMP-CELL: _GRID-VIS-COLS
_GRID-CURRENT-STATE CMP-CELL: _GRID-VIS-ROWS
_GRID-CURRENT-STATE CMP-CELL: _GRID-PW
_GRID-CURRENT-STATE CMP-CELL: _GRID-PH

CMP-LAYOUT-SIZE CONSTANT _GRID-STATE-SIZE

: _GRID-ACTIVATE  ( instance -- )
    DUP _GRID-CURRENT-INSTANCE !
    CINST-STATE _GRID-CURRENT-STATE ! ;

\ The row header holds the largest row number shown and a space, in four
\ cells at least; the columns shown fill the rest of the panel.
: _GRID-COL-METRICS  ( -- )
    _GRID-SCROLL-ROW @ _GRID-VIS-ROWS @ + NUM>STR NIP 1+ 4 MAX
        _GRID-HDR-W !
    _GRID-PW @ _GRID-HDR-W @ - _GRID-CELL-W @ / 1 MAX _GRID-COL-LIMIT MIN
        _GRID-VIS-COLS ! ;

: _GRID-METRICS  ( -- )
    _GRID-PANEL WDG-REGION DUP RGN-W _GRID-PW ! RGN-H _GRID-PH !
    _GRID-PW @ 60 < IF 10 ELSE 12 THEN _GRID-CELL-W !
    _GRID-PH @ 2 - 1 MAX _GRID-ROW-LIMIT MIN _GRID-VIS-ROWS !
    _GRID-COL-METRICS ;

\ The view follows the selection.  Its rows settle first: the row
\ header's width, and so the columns that fit, follow the rows shown.
: _GRID-ENSURE-VISIBLE  ( -- )
    \ An enlarged viewport must not retain an old origin beyond the sheet.
    _GRID-SCROLL-ROW @ _GRID-ROW-LIMIT _GRID-VIS-ROWS @ - MIN
        _GRID-SCROLL-ROW !
    _GRID-SEL-ROW @ _GRID-SCROLL-ROW @ < IF
        _GRID-SEL-ROW @ _GRID-SCROLL-ROW !
    THEN
    _GRID-SEL-ROW @ _GRID-SCROLL-ROW @ _GRID-VIS-ROWS @ + >= IF
        _GRID-SEL-ROW @ _GRID-VIS-ROWS @ - 1+ 0 MAX _GRID-SCROLL-ROW !
    THEN
    _GRID-COL-METRICS
    _GRID-SCROLL-COL @ _GRID-COL-LIMIT _GRID-VIS-COLS @ - MIN
        _GRID-SCROLL-COL !
    _GRID-SEL-COL @ _GRID-SCROLL-COL @ < IF
        _GRID-SEL-COL @ _GRID-SCROLL-COL !
    THEN
    _GRID-SEL-COL @ _GRID-SCROLL-COL @ _GRID-VIS-COLS @ + >= IF
        _GRID-SEL-COL @ _GRID-VIS-COLS @ - 1+ 0 MAX _GRID-SCROLL-COL !
    THEN ;

VARIABLE _GM-DR
VARIABLE _GM-DC

: _GRID-MOVE  ( delta-row delta-col -- )
    _GM-DC ! _GM-DR !
    _GRID-SEL-ROW @ _GM-DR @ + 0 MAX _GRID-ROW-LIMIT 1- MIN _GRID-SEL-ROW !
    _GRID-SEL-COL @ _GM-DC @ + 0 MAX _GRID-COL-LIMIT 1- MIN _GRID-SEL-COL !
    _GRID-METRICS _GRID-ENSURE-VISIBLE _GRID-INVALIDATE ;

\ ---------------------------------------------------------------------
\ Heap blocks
\ ---------------------------------------------------------------------

\ A block is two cells: the address of storage on the heap, and the
\ bytes it holds.
\ _GRID-BLOCK-ROOM ( need block -- ok? )
\   Make the block hold NEED bytes: when it holds fewer, give its storage
\   back and take NEED bytes, or twice what it held when that is more.
\   Its bytes do not carry over.  False, with no storage, when memory
\   cannot hold it.
: _GRID-BLOCK-ROOM  ( need block -- ok? )
    2DUP 8 + @ > 0= IF 2DROP -1 EXIT THEN
    DUP 8 + @ 2* ROT MAX
    OVER @ ?DUP IF FREE THEN
    0 2 PICK ! 0 2 PICK 8 + !
    DUP ALLOCATE IF 2DROP DROP 0 EXIT THEN
    2 PICK ! SWAP 8 + ! -1 ;

: _GRID-BLOCK-FREE  ( block -- )
    DUP @ ?DUP IF FREE THEN
    0 OVER ! 0 SWAP 8 + ! ;

\ A view memory cannot hold says so once, and again only after it has
\ fit since.
: _GRID-SHORT-NOTE  ( flag-cell -- )
    DUP @ IF DROP EXIT THEN
    -1 SWAP !
    S" Not enough memory to show the sheet" 3000 ASHELL-TOAST-ERROR ;

\ ---------------------------------------------------------------------
\ Worksheet drawing
\ ---------------------------------------------------------------------

\ Logical columns use CELL-column units: the row header's width, then
\ ten or twelve for each data column.  The widget region has the exact
\ same extent as the viewport, so both CELL drawing and rich placement
\ preserve the original partition without assuming equal-width logical
\ columns.
VARIABLE _GRID-TG-DEST
VARIABLE _GRID-TG-U
VARIABLE _GRID-TG-ROW
VARIABLE _GRID-TG-COL
VARIABLE _GRID-TG-CELL
VARIABLE _GRID-TG-TEXT-A
VARIABLE _GRID-TG-TEXT-U
VARIABLE _GRID-TG-ROLE
VARIABLE _GRID-TG-W
VARIABLE _GRID-TG-H
VARIABLE _GRID-TG-I
CREATE _GRID-TG-HEADER _GRID-HEADER-ROOM ALLOT

\ A model memory cannot hold leaves the worksheet showing its last one.
100 CONSTANT _GRID-TGRID-S-NOMEM

\ An item's key holds its place: the header row is row 0 and the row
\ header column 0, so a cell's key holds its row and its column, each one
\ on, and no key is 0.
: _GRID-TGRID-KEY  ( logical-row logical-column -- key )
    1+ SWAP 32 LSHIFT OR ;

: _GRID-TGRID-CELL-KEY  ( row column -- key )
    1+ SWAP 1+ SWAP _GRID-TGRID-KEY ;

: _GRID-TGRID-INACTIVE  ( -- block )
    _GRID-TGRID-ACTIVE-A @ _GRID-TGRID-BANK-A @ = IF
        _GRID-TGRID-BANK-B
    ELSE
        _GRID-TGRID-BANK-A
    THEN ;

: _GRID-TGRID-LAYOUT  ( -- )
    _GRID-VIS-COLS @ _GRID-CELL-W @ * _GRID-HDR-W @ + _GRID-TG-W !
    _GRID-VIS-ROWS @ 1+ _GRID-TG-H !
    _GRID-PANEL-RGN @ DUP RGN-ROW 1+ SWAP RGN-COL
        _GRID-TG-H @ _GRID-TG-W @ _GRID-TGRID-RGN @ RGN-BOUNDS! ;

\ The sheet as the worksheet shows it: the rows and columns up to the
\ last that hold text, or to the view's end when that is further.
: _GRID-TGRID-EXTENT-ROWS  ( -- rows )
    _GRID-SHEET RTAB-COUNT@ IF _GRID-MAX-ROW @ 1+ ELSE 0 THEN
    _GRID-SCROLL-ROW @ _GRID-VIS-ROWS @ + MAX ;

: _GRID-TGRID-EXTENT-COLS  ( -- columns )
    _GRID-SHEET RTAB-COUNT@ IF _GRID-MAX-COL @ 1+ ELSE 0 THEN
    _GRID-SCROLL-COL @ _GRID-VIS-COLS @ + MAX ;

\ A column header's letters end at the middle of its cells.
: _GRID-TGRID-COLUMN-TEXT  ( column -- addr len )
    _GRID-COL-LETTERS
    _GRID-TG-HEADER _GRID-HEADER-ROOM 32 FILL
    _GRID-CELL-W @ 2 / 1+ OVER - 0 MAX
    DUP >R _GRID-TG-HEADER + SWAP DUP >R MOVE
    _GRID-TG-HEADER 2R> + ;

: _GRID-TGRID-COLUMNS  ( -- status )
    0 0 _GRID-TGRID-KEY _GRID-SCROLL-ROW @
        _GRID-SCROLL-COL @ _GRID-CELL-W @ * 1 _GRID-HDR-W @
        USCOL-ROLE-COLUMN-HEADER 0 0 0
        _GRID-TGRID-BUILDER USCOL-TEXT-ITEM
    DUP IF EXIT THEN DROP
    _GRID-VIS-COLS @ 0 ?DO
        _GRID-SCROLL-COL @ I + _GRID-TG-COL !
        0 _GRID-TG-COL @ 1+ _GRID-TGRID-KEY
            _GRID-SCROLL-ROW @
            _GRID-TG-COL @ _GRID-CELL-W @ * _GRID-HDR-W @ +
            1 _GRID-CELL-W @ USCOL-ROLE-COLUMN-HEADER 0
            _GRID-TG-COL @ _GRID-TGRID-COLUMN-TEXT
            _GRID-TGRID-BUILDER USCOL-TEXT-ITEM
        DUP IF UNLOOP EXIT THEN DROP
    LOOP USCOL-S-OK ;

\ A row header's number ends a cell before the header's edge.
: _GRID-TGRID-ROW-HEADER  ( -- status )
    _GRID-TG-ROW @ 1+ NUM>STR
        _GRID-TG-TEXT-U ! _GRID-TG-TEXT-A !
    _GRID-TG-HEADER _GRID-HEADER-ROOM 32 FILL
    _GRID-TG-TEXT-A @
        _GRID-TG-HEADER _GRID-HDR-W @ 1- _GRID-TG-TEXT-U @ - +
        _GRID-TG-TEXT-U @ MOVE
    _GRID-TG-ROW @ 1+ 0 _GRID-TGRID-KEY
        _GRID-TG-ROW @ 1+
        _GRID-SCROLL-COL @ _GRID-CELL-W @ * 1 _GRID-HDR-W @
        USCOL-ROLE-ROW-HEADER 0 _GRID-TG-HEADER _GRID-HDR-W @ 1-
        _GRID-TGRID-BUILDER USCOL-TEXT-ITEM ;

\ What a cell shows, from its record, or nothing when it has none.  The
\ item copies the text as a single line shows it (USCOL-TEXT-ITEM).
: _GRID-TGRID-CELL-TEXT  ( record|0 -- )
    DUP _GRID-TG-CELL !
    USCOL-ROLE-CONTENT _GRID-TG-ROLE !
    0 _GRID-TG-TEXT-A ! 0 _GRID-TG-TEXT-U !
    ?DUP 0= IF EXIT THEN
    DUP _GRID-REC-TEXT _GRID-TG-TEXT-U ! _GRID-TG-TEXT-A !
    _GC-STATUS + @ DUP _GRID-ST-ERROR? IF
        DROP USCOL-ROLE-ERROR _GRID-TG-ROLE !
        S" #ERR" _GRID-TG-TEXT-U ! _GRID-TG-TEXT-A ! EXIT
    THEN
    DUP _GRID-ST-FORMULA = IF
        DROP USCOL-ROLE-FORMULA _GRID-TG-ROLE !
        _GRID-TG-CELL @ _GC-VALUE + @ NUM>STR
            _GRID-TG-TEXT-U ! _GRID-TG-TEXT-A ! EXIT
    THEN
    _GRID-ST-NUMBER = IF USCOL-ROLE-NUMBER _GRID-TG-ROLE ! THEN ;

\ The record of the cell being built, when the walk through the row's
\ records has reached it.
: _GRID-TGRID-NEXT-RECORD  ( -- record|0 )
    _GRID-TG-I @ _GRID-SHEET RTAB-COUNT@ < 0= IF 0 EXIT THEN
    _GRID-TG-I @ _GRID-SHEET _GRID-NTH
    DUP @ _GRID-TG-ROW @ _GRID-TG-COL @ _GRID-KEY = IF
        1 _GRID-TG-I +! EXIT
    THEN DROP 0 ;

\ Each row's cells come from the sheet's records in that row: one search
\ finds the first at or after the row's first column shown.
: _GRID-TGRID-CELLS  ( -- status )
    _GRID-VIS-ROWS @ 0 ?DO
        _GRID-SCROLL-ROW @ I + _GRID-TG-ROW !
        _GRID-TGRID-ROW-HEADER DUP IF UNLOOP EXIT THEN DROP
        _GRID-TG-ROW @ _GRID-SCROLL-COL @ _GRID-KEY
            _GRID-SHEET _GRID-FIND-IN DROP _GRID-TG-I !
        _GRID-VIS-COLS @ 0 ?DO
            _GRID-SCROLL-COL @ I + _GRID-TG-COL !
            _GRID-TGRID-NEXT-RECORD _GRID-TGRID-CELL-TEXT
            _GRID-TG-ROW @ _GRID-TG-COL @ _GRID-TGRID-CELL-KEY
                _GRID-TG-ROW @ 1+
                _GRID-TG-COL @ _GRID-CELL-W @ * _GRID-HDR-W @ +
                1 _GRID-CELL-W @ _GRID-TG-ROLE @ 0
                _GRID-TG-TEXT-A @ _GRID-TG-TEXT-U @
                _GRID-TGRID-BUILDER USCOL-TEXT-ITEM
            DUP IF UNLOOP UNLOOP EXIT THEN DROP
        LOOP
    LOOP USCOL-S-OK ;

\ Build the worksheet's model into storage of ROOM bytes at DESTINATION,
\ or measure it with 0 0.
: _GRID-TGRID-BUILD-INTO  ( destination room -- bytes status )
    _GRID-TGRID-BUILDER USCOL-BUILDER-INIT ?DUP IF 0 SWAP EXIT THEN
    USCOL-F-TEXT-GRID 1 0 0 _GRID-TG-H @ _GRID-TG-W @
        USCOL-STATE-VISIBLE USCOL-STATE-ENABLED OR
        _GRID-TGRID-BUILDER USCOL-TEXT-BEGIN ?DUP IF 0 SWAP EXIT THEN
    USCOL-CONTENT-READ-ONLY _GRID-TGRID-EXTENT-ROWS 1+
        _GRID-TGRID-EXTENT-COLS _GRID-CELL-W @ * _GRID-HDR-W @ +
        _GRID-SCROLL-ROW @ _GRID-SCROLL-COL @ _GRID-CELL-W @ *
        _GRID-TG-H @ _GRID-TG-W @
        _GRID-TGRID-BUILDER USCOL-TEXT-SHAPE ?DUP IF 0 SWAP EXIT THEN
    _GRID-SEL-ROW @ _GRID-SEL-COL @ _GRID-TGRID-CELL-KEY 0 0 0
        _GRID-TGRID-BUILDER USCOL-TEXT-POSITIONS ?DUP IF 0 SWAP EXIT THEN
    _GRID-TGRID-COLUMNS ?DUP IF 0 SWAP EXIT THEN
    _GRID-TGRID-CELLS ?DUP IF 0 SWAP EXIT THEN
    _GRID-TGRID-BUILDER USCOL-TEXT-END ?DUP IF 0 SWAP EXIT THEN
    _GRID-TGRID-BUILDER USCOL-BUILDER-FINISH ;

\ The model goes into the bank the widget does not show.  A bank too small
\ for it, or not yet taken, is measured for and grown first.
: _GRID-TGRID-REBUILD  ( -- status )
    _GRID-TGRID-WIDGET @ 0= IF USCOL-S-UNAVAILABLE EXIT THEN
    _GRID-TGRID-INACTIVE DUP _GRID-TG-DEST !
    8 + @ IF
        _GRID-TG-DEST @ DUP @ SWAP 8 + @ _GRID-TGRID-BUILD-INTO
    ELSE
        0 USCOL-S-CAPACITY
    THEN
    DUP USCOL-S-CAPACITY = IF
        2DROP 0 0 _GRID-TGRID-BUILD-INTO ?DUP IF NIP EXIT THEN
        _GRID-TG-DEST @ _GRID-BLOCK-ROOM 0= IF
            _GRID-TGRID-S-NOMEM EXIT
        THEN
        _GRID-TG-DEST @ DUP @ SWAP 8 + @ _GRID-TGRID-BUILD-INTO
    THEN
    ?DUP IF NIP EXIT THEN _GRID-TG-U !
    _GRID-TG-DEST @ @ _GRID-TG-U @ USCOL-VALIDATION-WORK-BYTES
        ?DUP IF NIP EXIT THEN
    _GRID-TGRID-WORK _GRID-BLOCK-ROOM 0= IF _GRID-TGRID-S-NOMEM EXIT THEN
    _GRID-TG-DEST @ @ _GRID-TG-U @
        _GRID-TGRID-WORK @ _GRID-TGRID-WORK 8 + @ _GRID-TGRID-SUMMARY
        _GRID-TGRID-WIDGET @ TGRID-BIND
    DUP IF EXIT THEN DROP
    _GRID-TG-DEST @ @ _GRID-TGRID-ACTIVE-A !
    _GRID-TG-U @ _GRID-TGRID-ACTIVE-U !
    _GRID-TG-W @ _GRID-TGRID-BOUND-W !
    _GRID-TG-H @ _GRID-TGRID-BOUND-H !
    _GRID-CELL-W @ _GRID-TGRID-BOUND-CELL-W !
    0 _GRID-TGRID-DIRTY !
    0 _GRID-TGRID-SHORT !
    USCOL-S-OK ;

: _GRID-TGRID-ENSURE  ( -- )
    _GRID-TGRID-WIDGET @ 0= IF EXIT THEN
    _GRID-METRICS _GRID-ENSURE-VISIBLE _GRID-TGRID-LAYOUT
    _GRID-TGRID-DIRTY @
    _GRID-TG-W @ _GRID-TGRID-BOUND-W @ <> OR
    _GRID-TG-H @ _GRID-TGRID-BOUND-H @ <> OR
    _GRID-CELL-W @ _GRID-TGRID-BOUND-CELL-W @ <> OR IF
        _GRID-TGRID-REBUILD
        DUP _GRID-TGRID-S-NOMEM = IF
            DROP _GRID-TGRID-SHORT _GRID-SHORT-NOTE EXIT
        THEN
        USCOL-S-OK <> ABORT" grid: canonical worksheet rebuild"
    THEN ;

\ A selected item is a cell: its key holds the row and column one on.
: _GRID-TGRID-SELECTED  ( item-key widget -- )
    DROP DUP 32 RSHIFT 1- _GRID-SEL-ROW !
    0xFFFFFFFF AND 2 - _GRID-SEL-COL !
    _GRID-INVALIDATE ;

: _GRID-TGRID-SCROLLED  ( steps widget -- )
    DROP 0 _GRID-MOVE ;

\ ---------------------------------------------------------------------
\ Formula bar
\ ---------------------------------------------------------------------

VARIABLE _GRID-FB-NAME-U
VARIABLE _GRID-FB-DEST

: _GRID-FBAR-INACTIVE  ( -- block )
    _GRID-FBAR-ACTIVE-A @ _GRID-FBAR-BANK-A @ = IF
        _GRID-FBAR-BANK-B
    ELSE
        _GRID-FBAR-BANK-A
    THEN ;

\ The formula bar matches the visible worksheet width (clamped to the
\ panel).  The source starts at the first data column (_GRID-HDR-W), or
\ one column after a longer cell name, and extends to the right edge of
\ the visible worksheet.  With no room for one cell of it, there is no bar.
: _GRID-FBAR-W  ( -- cells )
    _GRID-VIS-COLS @ _GRID-CELL-W @ * _GRID-HDR-W @ + _GRID-PW @ MIN ;

: _GRID-FBAR-VALUE-AT  ( -- column )
    _GRID-FBAR-NAME-COL _GRID-FB-NAME-U @ + 1+ _GRID-HDR-W @ MAX ;

: _GRID-FBAR-VALUE-W  ( -- cells ) _GRID-FBAR-W _GRID-FBAR-VALUE-AT - ;

\ The model's bytes: its header, then the name and the source as a
\ display shows it, each padded to eight bytes.
: _GRID-FBAR-BYTES  ( -- bytes status )
    _GRID-SEL-ROW @ _GRID-SEL-COL @ _GRID-SOURCE@ USF-DISPLAY-BYTES
    ?DUP IF EXIT THEN
    7 + -8 AND _GRID-FB-NAME-U @ 7 + -8 AND + UFLD-HEADER-SIZE + 0 ;

: _GRID-FBAR-BUILD  ( destination room -- bytes status )
    _GRID-FBAR-BUILDER UFLD-BUILDER-INIT ?DUP IF 0 SWAP EXIT THEN
    1 UFLD-K-TEXT _GRID-FBAR-REVISION @ _GRID-FBAR-W 1
        UFLD-STATE-VISIBLE UFLD-STATE-ENABLED OR UFLD-F-READ-ONLY
        _GRID-FBAR-BUILDER UFLD-BEGIN ?DUP IF 0 SWAP EXIT THEN
    0 _GRID-FBAR-NAME-COL 1 _GRID-FB-NAME-U @
    0 _GRID-FBAR-VALUE-AT 1 _GRID-FBAR-VALUE-W
        _GRID-FBAR-BUILDER UFLD-SLOTS ?DUP IF 0 SWAP EXIT THEN
    _GRID-SEL-ROW @ _GRID-SEL-COL @ _GRID-CELL-NAME
        _GRID-FBAR-BUILDER UFLD-LABEL ?DUP IF 0 SWAP EXIT THEN
    _GRID-SEL-ROW @ _GRID-SEL-COL @ _GRID-SOURCE@
        _GRID-FBAR-BUILDER UFLD-TEXT-DISPLAY ?DUP IF 0 SWAP EXIT THEN
    _GRID-FBAR-BUILDER UFLD-FINISH ;

: _GRID-FBAR-UNBIND  ( -- )
    _GRID-FBAR-WIDGET @ ?DUP IF FLD-UNBIND THEN
    0 _GRID-FBAR-ACTIVE-A ! 0 _GRID-FBAR-BOUND-W ! 0 _GRID-FBAR-BOUND-VAL-AT ! ;

\ Each model is a new revision, built into the bank the widget does not
\ show, grown first when the model needs more, and bound before it
\ becomes the active one.  A model memory cannot hold leaves no bar.
: _GRID-FBAR-REBUILD  ( -- ready? )
    1 _GRID-FBAR-REVISION +!
    _GRID-FBAR-BYTES IF DROP _GRID-FBAR-UNBIND 0 EXIT THEN
    _GRID-FBAR-INACTIVE DUP _GRID-FB-DEST ! _GRID-BLOCK-ROOM 0= IF
        _GRID-FBAR-UNBIND _GRID-FBAR-SHORT _GRID-SHORT-NOTE 0 EXIT
    THEN
    _GRID-FB-DEST @ DUP @ SWAP 8 + @ _GRID-FBAR-BUILD
    IF DROP _GRID-FBAR-UNBIND 0 EXIT THEN
    _GRID-FB-DEST @ @ SWAP _GRID-FBAR-WIDGET @ FLD-BIND
    IF _GRID-FBAR-UNBIND 0 EXIT THEN
    _GRID-FB-DEST @ @ _GRID-FBAR-ACTIVE-A !
    _GRID-FBAR-W _GRID-FBAR-BOUND-W !
    _GRID-FBAR-VALUE-AT _GRID-FBAR-BOUND-VAL-AT !
    0 _GRID-FBAR-DIRTY !
    0 _GRID-FBAR-SHORT ! -1 ;

\ Place the bar across the worksheet width on the panel's first row, and
\ bind the selected cell again when the sheet or geometry has changed.
: _GRID-FBAR-ENSURE  ( -- ready? )
    _GRID-FBAR-WIDGET @ 0= IF 0 EXIT THEN
    _GRID-SEL-ROW @ _GRID-SEL-COL @ _GRID-CELL-NAME NIP _GRID-FB-NAME-U !
    _GRID-FBAR-VALUE-W 0> 0= IF _GRID-FBAR-UNBIND 0 EXIT THEN
    _GRID-PANEL-RGN @ DUP RGN-ROW SWAP RGN-COL 1 _GRID-FBAR-W
        _GRID-FBAR-RGN @ RGN-BOUNDS!
    _GRID-FBAR-ACTIVE-A @ 0<> _GRID-FBAR-DIRTY @ 0= AND
    _GRID-FBAR-BOUND-W @ _GRID-FBAR-W = AND
    _GRID-FBAR-BOUND-VAL-AT @ _GRID-FBAR-VALUE-AT = AND IF -1 EXIT THEN
    _GRID-FBAR-REBUILD ;

: _GRID-PANEL-DRAW  ( widget -- )
    DROP _GRID-METRICS _GRID-ENSURE-VISIBLE _GRID-TGRID-ENSURE
    253 233 0 DRW-STYLE!
    32 0 0 _GRID-PH @ _GRID-PW @ DRW-FILL-RECT
    _GRID-FBAR-ENSURE IF _GRID-FBAR-WIDGET @ _GRID-PANEL-RGN @ WDG-DRAW-IN THEN
    255 60 CELL-A-BOLD DRW-STYLE!
    32 1 0 1 _GRID-TGRID-WIDGET @ IF _GRID-TG-W @ ELSE _GRID-PW @ THEN
        DRW-FILL-RECT
    253 233 0 DRW-STYLE!
    _GRID-TGRID-WIDGET @ ?DUP IF
        _GRID-PANEL-RGN @ WDG-DRAW-IN
    THEN
    DRW-STYLE-RESET ;

\ ---------------------------------------------------------------------
\ Input handling and actions
\ ---------------------------------------------------------------------

VARIABLE _GRID-H-WIDGET

: _GRID-TGRID-POINTER?  ( event -- flag )
    16 + @ DUP 16 RSHIFT SWAP 0xFFFF AND
    _GRID-TGRID-RGN @
    DUP RGN-COL ROT SWAP - OVER RGN-W U< >R
    DUP RGN-ROW ROT SWAP - SWAP RGN-H U<
    R> AND ;

: _GRID-CLEAR-SELECTED  ( -- )
    _GRID-SEL-ROW @ _GRID-SEL-COL @ _GRID-CLEAR-CELL
    _GRID-RECALCULATE _GRID-COMMIT ;

: _GRID-PANEL-HANDLE  ( event widget -- consumed? )
    _GRID-H-WIDGET !
    DUP @ KEY-T-MOUSE = IF
        _GRID-TGRID-WIDGET @ 0= IF DROP 0 EXIT THEN
        _GRID-TGRID-ENSURE
        DUP _GRID-TGRID-POINTER? 0= IF DROP 0 EXIT THEN
        _GRID-TGRID-WIDGET @ WDG-HANDLE EXIT
    THEN
    DUP @ KEY-T-SPECIAL = IF
        8 + @ CASE
            KEY-LEFT OF 0 -1 _GRID-MOVE -1 EXIT ENDOF
            KEY-RIGHT OF 0 1 _GRID-MOVE -1 EXIT ENDOF
            KEY-UP OF -1 0 _GRID-MOVE -1 EXIT ENDOF
            KEY-DOWN OF 1 0 _GRID-MOVE -1 EXIT ENDOF
            KEY-PGUP OF _GRID-VIS-ROWS @ NEGATE 0 _GRID-MOVE -1 EXIT ENDOF
            KEY-PGDN OF _GRID-VIS-ROWS @ 0 _GRID-MOVE -1 EXIT ENDOF
            KEY-HOME OF 0 _GRID-SEL-COL ! _GRID-METRICS _GRID-ENSURE-VISIBLE _GRID-INVALIDATE -1 EXIT ENDOF
            KEY-END OF _GRID-MAX-COL @ _GRID-SEL-COL ! _GRID-METRICS _GRID-ENSURE-VISIBLE _GRID-INVALIDATE -1 EXIT ENDOF
            KEY-TAB OF 0 1 _GRID-MOVE -1 EXIT ENDOF
            KEY-BACKTAB OF 0 -1 _GRID-MOVE -1 EXIT ENDOF
            KEY-ENTER OF _GRID-BEGIN-EDIT -1 EXIT ENDOF
            KEY-F2 OF _GRID-BEGIN-EDIT -1 EXIT ENDOF
            KEY-DEL OF _GRID-CLEAR-SELECTED -1 EXIT ENDOF
        ENDCASE
        0 EXIT
    THEN
    DUP @ KEY-T-CHAR = IF
        DUP 16 + @ 0= IF
            8 + @ DUP 32 >= OVER 126 <= AND IF
                _GRID-CHAR-BUF C!
                _GRID-CHAR-BUF 1 _GRID-BEGIN-REPLACE
                -1 EXIT
            THEN
            DROP 0 EXIT                  \ the event's cell is spent
        THEN
    THEN
    DROP 0 ;

: _GRID-PANEL-INIT  ( rgn -- )
    DUP _GRID-PANEL-RGN !
    _GRID-PANEL 31 ROT
    ['] _GRID-PANEL-DRAW ['] _GRID-PANEL-HANDLE WDG-INIT ;

VARIABLE _GRID-SUB-A
VARIABLE _GRID-SUB-U
VARIABLE _GRID-SUB-MODE

\ The prompt painted over the status bar's row and has just gone inactive.
\ The status bar repaints that whole row, or its cells would keep the
\ prompt's paint, in CELL and as foreground over the document.
: _GRID-PROMPT-SUBMIT  ( prompt -- )
    _GRID-E-SBAR @ ?DUP IF UIDL-MARK! THEN
    PRM-GET-TEXT _GRID-SUB-U ! _GRID-SUB-A !
    _GRID-PROMPT-MODE @ _GRID-SUB-MODE !
    _GRID-PRM-NONE _GRID-PROMPT-MODE !
    _GRID-SUB-MODE @ CASE
        _GRID-PRM-EDIT OF
            _GRID-SUB-A @ _GRID-SUB-U @
            _GRID-SEL-ROW @ _GRID-SEL-COL @ _GRID-SET-CELL IF
                S" Not enough memory for this cell; it is unchanged"
                3000 ASHELL-TOAST-ERROR
            ELSE
                _GRID-RECALCULATE _GRID-COMMIT
            THEN
        ENDOF
        _GRID-PRM-GOTO OF
            _GRID-SUB-A @ _GRID-SUB-U @ _GRID-NAME>COORD
            IF
                _GRID-SEL-COL ! _GRID-SEL-ROW !
                _GRID-METRICS _GRID-ENSURE-VISIBLE
            ELSE
                2DROP S" Invalid cell name" 1800 ASHELL-TOAST-WARNING
            THEN
        ENDOF
    ENDCASE
    _GRID-E-BODY @ ?DUP IF UTUI-FOCUS! THEN
    _GRID-INVALIDATE ;

: _GRID-PROMPT-CANCEL  ( prompt -- )
    _GRID-E-SBAR @ ?DUP IF UIDL-MARK! THEN
    DROP _GRID-PRM-NONE _GRID-PROMPT-MODE !
    _GRID-E-BODY @ ?DUP IF UTUI-FOCUS! THEN
    _GRID-INVALIDATE ;

: _GRID-DO-SAVE  ( elem -- )
    DROP _GRID-SAVE ?DUP IF
        DUP VREPL-S-READ-ONLY = IF
            DROP S" Grid's place is read-only" 2200 ASHELL-TOAST-WARNING
            EXIT
        THEN
        VREPL-S-NOMEM = IF
            S" Not enough memory to save Grid" 2500 ASHELL-TOAST-ERROR
        ELSE
            S" Grid save failed" 1500 ASHELL-TOAST-ERROR
        THEN
    ELSE S" Grid saved" 1500 ASHELL-TOAST THEN ;

: _GRID-LOAD-ERROR-TOAST  ( status -- )
    DUP _GRID-L-S-NOMEM = IF
        DROP S" Not enough memory to open the Grid source; current sheet kept"
        3000 ASHELL-TOAST-ERROR EXIT
    THEN
    DUP _GRID-L-S-RECOVERY = IF
        DROP S" Grid recovery failed; current sheet kept"
        3000 ASHELL-TOAST-ERROR EXIT
    THEN
    DUP _GRID-L-S-CAPACITY = IF
        DROP S" Grid source has more rows or columns than a sheet can address"
        3000 ASHELL-TOAST-ERROR EXIT
    THEN
    DUP _GRID-L-S-INVALID = IF
        DROP S" Grid source is malformed; current sheet kept"
        3000 ASHELL-TOAST-ERROR EXIT
    THEN
    DROP S" Grid read failed; current sheet kept" 2800 ASHELL-TOAST-ERROR ;

: _GRID-RELOAD-NOW  ( -- )
    _GRID-LOAD DUP IF
        _GRID-LOAD-ERROR-TOAST
    ELSE
        DROP _GRID-RECALCULATE 0 _GRID-DIRTY !
        _GRID-INVALIDATE S" Grid reloaded" 1400 ASHELL-TOAST
    THEN ;

: _GRID-RELOAD-CONFIRMED  ( confirmed? context -- )
    DROP IF _GRID-RELOAD-NOW THEN ;

: _GRID-DO-RELOAD  ( elem -- )
    DROP
    _GRID-DIRTY @ 0= IF _GRID-RELOAD-NOW EXIT THEN
    S" Reload Grid and discard unsaved changes?" S" Discard"
        ['] _GRID-RELOAD-CONFIRMED 0 DLG-CONFIRM DROP ;

: _GRID-DO-EDIT  ( elem -- ) DROP _GRID-BEGIN-EDIT ;
: _GRID-DO-CLEAR-CELL  ( elem -- ) DROP _GRID-CLEAR-SELECTED ;

: _GRID-DO-CLEAR-SHEET  ( elem -- )
    DROP _GRID-CLEAR-MODEL _GRID-RECALCULATE
    0 _GRID-SEL-ROW ! 0 _GRID-SEL-COL ! _GRID-COMMIT ;

: _GRID-DO-RECALC  ( elem -- )
    DROP _GRID-RECALCULATE _GRID-INVALIDATE
    S" Recalculated" 1000 ASHELL-TOAST ;

: _GRID-DO-GOTO  ( elem -- ) DROP _GRID-BEGIN-GOTO ;
: _GRID-DO-QUIT  ( elem -- ) DROP ASHELL-QUIT ;
: _GRID-DO-ABOUT  ( elem -- )
    DROP S" Grid - CSV worksheet with live integer formulas" 2600 ASHELL-TOAST ;

VARIABLE _GRID-SOURCE-REQ
VARIABLE _GRID-INIT-LOAD-STATUS

: _GRID-SOURCE-COMPLETE  ( request -- )
    DUP CBR.STATUS @ CBUS-S-OK <> IF
        S" Could not route the Grid source" 2000 ASHELL-TOAST-ERROR
    THEN
    CBR-FREE ;

: _GRID-POST-SOURCE-INTENT  ( intent-a intent-u -- )
    CBR-NEW DUP IF
        2DROP 2DROP S" Could not allocate source request" 1800 ASHELL-TOAST-ERROR EXIT
    THEN
    DROP _GRID-SOURCE-REQ !
    CPRINC-COMPONENT _GRID-SOURCE-REQ @ CBR.PRINCIPAL !
    S" /grid.csv" _GRID-CURRENT-INSTANCE @ CINST-HOME
        _GRID-SOURCE-REQ @ CBR.ARGS IRES-PLACE! IF
        2DROP _GRID-SOURCE-REQ @ CBR-FREE EXIT
    THEN
    ['] _GRID-SOURCE-COMPLETE _GRID-SOURCE-REQ @ CBR.COMPLETE-XT !
    _GRID-SOURCE-REQ @ _GRID-CURRENT-INSTANCE @ CINST-POST-INTENT
    DUP CBUS-S-OK <> IF
        DROP _GRID-SOURCE-REQ @ CBR-FREE
        S" Source routing is unavailable outside Desk" 1800 ASHELL-TOAST-WARNING
    ELSE DROP THEN ;

: _GRID-DO-EDIT-SOURCE  ( elem -- )
    DROP S" resource.open" _GRID-POST-SOURCE-INTENT ;

: _GRID-DO-REVEAL-SOURCE  ( elem -- )
    DROP S" resource.reveal" _GRID-POST-SOURCE-INTENT ;

\ ---------------------------------------------------------------------
\ App lifecycle
\ ---------------------------------------------------------------------

: GRID-INIT-CB  ( instance -- )
    _GRID-ACTIVATE
    \ The sheet starts with no cells, and its buffers and banks are taken
    \ as they are needed.
    _GRID-SHEET RTAB-SIZE 0 FILL
    0 _GRID-IO-BUF ! 0 _GRID-IO-ROOM ! 0 _GRID-IO-U !
    _GRID-TGRID-BANK-A 16 0 FILL _GRID-TGRID-BANK-B 16 0 FILL
    _GRID-TGRID-WORK 16 0 FILL 0 _GRID-TGRID-SHORT !
    _GRID-FBAR-BANK-A 16 0 FILL _GRID-FBAR-BANK-B 16 0 FILL
    0 _GRID-FBAR-SHORT !
    0 _GRID-PROMPT ! 0 _GRID-PROMPT-RGN ! 0 _GRID-PANEL-RGN !
    0 _GRID-TGRID-WIDGET ! 0 _GRID-TGRID-RGN !
    0 _GRID-TGRID-ACTIVE-A ! 0 _GRID-TGRID-ACTIVE-U !
    0 _GRID-TGRID-BOUND-W ! 0 _GRID-TGRID-BOUND-H !
    0 _GRID-TGRID-BOUND-CELL-W ! -1 _GRID-TGRID-DIRTY !
    0 _GRID-FBAR-WIDGET ! 0 _GRID-FBAR-RGN ! -1 _GRID-FBAR-DIRTY !
    0 _GRID-FBAR-ACTIVE-A ! 0 _GRID-FBAR-REVISION ! 0 _GRID-FBAR-BOUND-W !
    0 _GRID-FBAR-BOUND-VAL-AT !
    _GRID-PRM-NONE _GRID-PROMPT-MODE !
    0 _GRID-SEL-ROW ! 0 _GRID-SEL-COL !
    0 _GRID-SCROLL-ROW ! 0 _GRID-SCROLL-COL ! 0 _GRID-DIRTY !
    0 _GRID-SOURCE-BLOCKED !
    1 _GRID-VIS-COLS ! 1 _GRID-VIS-ROWS !
    \ Grid keeps /grid.csv in its home.
    S" /grid.csv" _GRID-CURRENT-INSTANCE @ CINST-HOME DUP PLACE-WRITABLE?
        _GRID-REPLACE PLACE-VREPL!
    0<> ABORT" grid: its home cannot keep /grid.csv"
    _GRID-REPLACE VREPL.VFS @ _GRID-LOAD-SCOPE VFA-SCOPE-INIT
    0<> ABORT" grid: access scope initialization failed"
    _GRID-CLEAR-MODEL
    S" grid-body" UTUI-BY-ID _GRID-E-BODY !
    S" sbar" UTUI-BY-ID _GRID-E-SBAR !
    S" sbar-cell" UTUI-BY-ID _GRID-E-SBAR-CELL !
    S" sbar-state" UTUI-BY-ID _GRID-E-SBAR-STATE !
    _GRID-LOAD _GRID-INIT-LOAD-STATUS ! _GRID-RECALCULATE

    _GRID-E-SBAR @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW DUP _GRID-PROMPT-RGN !
        0 0 PRM-NEW DUP _GRID-PROMPT ! DUP PRM-GROWS!
        ['] _GRID-PROMPT-SUBMIT OVER PRM-ON-SUBMIT
        ['] _GRID-PROMPT-CANCEL OVER PRM-ON-CANCEL
        15 23 ROT PRM-COLORS!
    THEN
    _GRID-E-BODY @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW _GRID-PANEL-INIT
        _GRID-METRICS _GRID-ENSURE-VISIBLE
        _GRID-PANEL-RGN @ 1 0 1 1 RGN-SUB DUP _GRID-TGRID-RGN !
        TGRID-NEW DUP _GRID-TGRID-WIDGET !
        ['] _GRID-TGRID-SELECTED OVER TGRID-ON-SELECT
        ['] _GRID-TGRID-SCROLLED OVER TGRID-ON-SCROLL
        1 OVER TGRID-CELL-INSET!
        -1 SWAP TGRID-FILL-SELECTION!
        _GRID-TGRID-ENSURE
        _GRID-PANEL-RGN @ 0 0 1 1 RGN-SUB DUP _GRID-FBAR-RGN !
        FLD-NEW DUP _GRID-FBAR-WIDGET ! >R 253 236 0 R> FLD-STYLE!
        _GRID-PANEL _GRID-E-BODY @ UTUI-WIDGET-SET
    THEN
    S" save" ['] _GRID-DO-SAVE UTUI-DO!
    S" reload" ['] _GRID-DO-RELOAD UTUI-DO!
    S" edit-cell" ['] _GRID-DO-EDIT UTUI-DO!
    S" clear-cell" ['] _GRID-DO-CLEAR-CELL UTUI-DO!
    S" clear-sheet" ['] _GRID-DO-CLEAR-SHEET UTUI-DO!
    S" recalculate" ['] _GRID-DO-RECALC UTUI-DO!
    S" goto" ['] _GRID-DO-GOTO UTUI-DO!
    S" quit" ['] _GRID-DO-QUIT UTUI-DO!
    S" about" ['] _GRID-DO-ABOUT UTUI-DO!
    S" edit-source" ['] _GRID-DO-EDIT-SOURCE UTUI-DO!
    S" reveal-source" ['] _GRID-DO-REVEAL-SOURCE UTUI-DO!
    _GRID-E-BODY @ ?DUP IF UTUI-FOCUS! THEN
    _GRID-UPDATE-STATUS
    _GRID-INIT-LOAD-STATUS @ ?DUP IF _GRID-LOAD-ERROR-TOAST THEN ;

: GRID-EVENT-CB  ( event instance -- consumed? )
    _GRID-ACTIVATE
    _GRID-PROMPT @ ?DUP IF
        DUP PRM-ACTIVE? IF WDG-HANDLE EXIT THEN DROP
    THEN
    \ Pointer input is the prompt's or UIDL's; the panel gets it through UIDL.
    DUP @ KEY-T-MOUSE = IF DROP 0 EXIT THEN
    _UTUI-MENU-OPEN @ IF DROP 0 EXIT THEN
    _GRID-PANEL WDG-HANDLE ;

: GRID-PAINT-CB  ( instance -- )
    _GRID-ACTIVATE
    _GRID-PROMPT @ ?DUP 0= IF EXIT THEN
    DUP PRM-ACTIVE? 0= IF DROP EXIT THEN DROP
    _GRID-E-SBAR @ ?DUP IF UTUI-ELEM-RGN _GRID-PROMPT @ PRM-SET-BOUNDS THEN
    _GRID-PROMPT @ WDG-DRAW ;

: GRID-TICK-CB  ( instance -- ) _GRID-ACTIVATE ;

: _GRID-CLOSE-CONFIRMED  ( confirmed? context -- )
    DROP IF -1 _GRID-DISCARD-ARMED ! ASHELL-QUIT THEN ;

\ Unsaved changes defer the close to a question; agreeing to discard them
\ asks to close again, and that close goes ahead.
: GRID-REQUEST-CLOSE-CB  ( reason instance -- decision )
    _GRID-ACTIVATE DROP
    _GRID-DIRTY @ 0= IF APP-CLOSE-D-ALLOW EXIT THEN
    _GRID-DISCARD-ARMED @ IF
        0 _GRID-DISCARD-ARMED ! APP-CLOSE-D-ALLOW EXIT
    THEN
    S" Close Grid and discard unsaved changes?" S" Discard"
        ['] _GRID-CLOSE-CONFIRMED 0 DLG-CONFIRM
    IF APP-CLOSE-D-DEFER ELSE APP-CLOSE-D-CANCEL THEN ;

: GRID-SHUTDOWN-CB  ( instance -- )
    _GRID-ACTIVATE
    _GRID-REPLACE VREPL-FINI DROP
    _GRID-E-BODY @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    _GRID-PROMPT @ ?DUP IF PRM-FREE THEN
    _GRID-PROMPT-RGN @ ?DUP IF RGN-FREE THEN
    _GRID-TGRID-WIDGET @ ?DUP IF TGRID-FREE THEN
    _GRID-TGRID-RGN @ ?DUP IF RGN-FREE THEN
    _GRID-FBAR-WIDGET @ ?DUP IF FLD-FREE THEN
    _GRID-FBAR-RGN @ ?DUP IF RGN-FREE THEN
    _GRID-PANEL-RGN @ ?DUP IF RGN-FREE THEN
    \ The widgets that borrowed the banks are gone.
    _GRID-TGRID-BANK-A _GRID-BLOCK-FREE _GRID-TGRID-BANK-B _GRID-BLOCK-FREE
    _GRID-TGRID-WORK _GRID-BLOCK-FREE
    _GRID-FBAR-BANK-A _GRID-BLOCK-FREE _GRID-FBAR-BANK-B _GRID-BLOCK-FREE
    _GRID-CLEAR-MODEL _GRID-IO-DROP
    0 _GRID-PROMPT !
    0 _GRID-TGRID-WIDGET ! 0 _GRID-TGRID-RGN !
    0 _GRID-TGRID-ACTIVE-A ! 0 _GRID-TGRID-ACTIVE-U !
    0 _GRID-FBAR-WIDGET ! 0 _GRID-FBAR-RGN ! 0 _GRID-FBAR-ACTIVE-A !
    0 _GRID-PROMPT-RGN ! 0 _GRID-PANEL-RGN ! ;

CREATE _GRID-CELL-TEXT-SCHEMA CS-SIZE ALLOT
CREATE _GRID-CSV-SCHEMA CS-SIZE ALLOT
CREATE _GRID-RESOURCE-SCHEMA CS-SIZE ALLOT
CREATE _GRID-NULL-SCHEMA CS-SIZE ALLOT
CREATE _GRID-BOOL-SCHEMA CS-SIZE ALLOT
5 CONSTANT _GRID-CAP-COUNT
CREATE GRID-CAPS _GRID-CAP-COUNT CAP-DESC * ALLOT
: GRID-CAP-SET       ( -- cap ) GRID-CAPS ;
: GRID-CAP-SELECTED  ( -- cap ) GRID-CAPS CAP-DESC + ;
: GRID-CAP-CSV       ( -- cap ) GRID-CAPS CAP-DESC 2 * + ;
: GRID-CAP-SOURCE    ( -- cap ) GRID-CAPS CAP-DESC 3 * + ;
: GRID-CAP-SAVE      ( -- cap ) GRID-CAPS CAP-DESC 4 * + ;

\ A value memory could not hold is reported as memory.
: _GRID-CV-STATUS  ( ior -- status )
    ?DUP 0= IF CBUS-S-OK EXIT THEN
    CV-E-NOMEM = IF CBUS-S-NOMEM ELSE CBUS-S-FAILED THEN ;

: _GRID-CAP-SET-HANDLER  ( request instance -- status )
    _GRID-ACTIVATE
    DUP CBR.ARGS DUP CV-DATA@ SWAP CV-LEN@
    _GRID-SEL-ROW @ _GRID-SEL-COL @ _GRID-SET-CELL IF
        DROP CBUS-S-NOMEM EXIT
    THEN
    _GRID-RECALCULATE _GRID-COMMIT
    DUP CBR.ARGS DUP CV-DATA@ SWAP CV-LEN@
    ROT CBR.RESULT CV-STRING! _GRID-CV-STATUS ;

: _GRID-CAP-SELECTED-HANDLER  ( request instance -- status )
    _GRID-ACTIVATE
    _GRID-SEL-ROW @ _GRID-SEL-COL @ _GRID-SOURCE@
    ROT CBR.RESULT CV-STRING! _GRID-CV-STATUS ;

\ The CSV goes out as a string of the interop value format, which holds
\ up to CV-MAX-STRING-LEN bytes.
: _GRID-CAP-CSV-HANDLER  ( request instance -- status )
    _GRID-ACTIVATE
    _GRID-SERIALIZE ?DUP IF
        NIP _GRID-L-S-NOMEM = IF CBUS-S-NOMEM ELSE CBUS-S-FAILED THEN EXIT
    THEN
    _GRID-IO-BUF @ _GRID-IO-U @ ROT CBR.RESULT CV-STRING!
    _GRID-IO-DROP _GRID-CV-STATUS ;

: _GRID-CAP-SOURCE-HANDLER  ( request instance -- status )
    _GRID-ACTIVATE
    S" /grid.csv" ROT CBR.RESULT
        _GRID-CURRENT-INSTANCE @ CINST-HOME SWAP IRES-PLACE!
    IF CBUS-S-FAILED ELSE CBUS-S-OK THEN ;

: _GRID-CAP-SAVE-HANDLER  ( request instance -- status )
    _GRID-ACTIVATE
    _GRID-SAVE DUP 0= ROT CBR.RESULT CV-BOOL!
    ?DUP 0= IF CBUS-S-OK EXIT THEN
    VREPL-S-NOMEM = IF CBUS-S-NOMEM ELSE CBUS-S-FAILED THEN ;

: _GRID-CAP-SETUP  ( -- )
    _GRID-CELL-TEXT-SCHEMA CS-INIT
    CV-T-STRING _GRID-CELL-TEXT-SCHEMA CS-ALLOW!
    _GRID-CSV-SCHEMA CS-INIT
    CV-T-STRING _GRID-CSV-SCHEMA CS-ALLOW!
    _GRID-RESOURCE-SCHEMA CS-INIT
    CV-T-RESOURCE _GRID-RESOURCE-SCHEMA CS-ALLOW!
    IRES-VFS-URI-MAX _GRID-RESOURCE-SCHEMA CS-MAX-LEN!
    _GRID-NULL-SCHEMA CS-INIT
    CV-T-NULL _GRID-NULL-SCHEMA CS-ALLOW!
    _GRID-BOOL-SCHEMA CS-INIT
    CV-T-BOOL _GRID-BOOL-SCHEMA CS-ALLOW!

    GRID-CAP-SET CAP-DESC-INIT
    CAP-K-COMMAND GRID-CAP-SET CAP.KIND !
    S" grid.cell.set-selected"
    GRID-CAP-SET CAP.ID-U ! GRID-CAP-SET CAP.ID-A !
    S" Set selected cell"
    GRID-CAP-SET CAP.TITLE-U ! GRID-CAP-SET CAP.TITLE-A !
    S" Replace the selected cell source and recalculate dependents"
    GRID-CAP-SET CAP.DESC-U ! GRID-CAP-SET CAP.DESC-A !
    _GRID-CELL-TEXT-SCHEMA GRID-CAP-SET CAP.IN-SCHEMA !
    _GRID-CELL-TEXT-SCHEMA GRID-CAP-SET CAP.OUT-SCHEMA !
    CAP-E-MUTATE GRID-CAP-SET CAP.EFFECTS !
    CAP-F-NEEDS-TARGET GRID-CAP-SET CAP.FLAGS !
    CAP-RESULT-ANY GRID-CAP-SET CAP.MAX-RESULT !
    ['] _GRID-CAP-SET-HANDLER GRID-CAP-SET CAP.HANDLER-XT !

    GRID-CAP-SELECTED CAP-DESC-INIT
    CAP-K-RESOURCE GRID-CAP-SELECTED CAP.KIND !
    S" grid.cell.selected"
    GRID-CAP-SELECTED CAP.ID-U ! GRID-CAP-SELECTED CAP.ID-A !
    S" Selected cell"
    GRID-CAP-SELECTED CAP.TITLE-U ! GRID-CAP-SELECTED CAP.TITLE-A !
    S" Read the selected cell source"
    GRID-CAP-SELECTED CAP.DESC-U ! GRID-CAP-SELECTED CAP.DESC-A !
    _GRID-CELL-TEXT-SCHEMA GRID-CAP-SELECTED CAP.OUT-SCHEMA !
    CAP-E-OBSERVE GRID-CAP-SELECTED CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR CAP-F-CONTEXT-DEFAULT OR
    GRID-CAP-SELECTED CAP.FLAGS !
    CAP-RESULT-ANY GRID-CAP-SELECTED CAP.MAX-RESULT !
    ['] _GRID-CAP-SELECTED-HANDLER GRID-CAP-SELECTED CAP.HANDLER-XT !

    GRID-CAP-CSV CAP-DESC-INIT
    CAP-K-RESOURCE GRID-CAP-CSV CAP.KIND !
    S" grid.workbook.csv"
    GRID-CAP-CSV CAP.ID-U ! GRID-CAP-CSV CAP.ID-A !
    S" Workbook CSV"
    GRID-CAP-CSV CAP.TITLE-U ! GRID-CAP-CSV CAP.TITLE-A !
    S" Read the used worksheet range as CSV"
    GRID-CAP-CSV CAP.DESC-U ! GRID-CAP-CSV CAP.DESC-A !
    _GRID-CSV-SCHEMA GRID-CAP-CSV CAP.OUT-SCHEMA !
    CAP-E-OBSERVE GRID-CAP-CSV CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR GRID-CAP-CSV CAP.FLAGS !
    CAP-RESULT-ANY GRID-CAP-CSV CAP.MAX-RESULT !
    ['] _GRID-CAP-CSV-HANDLER GRID-CAP-CSV CAP.HANDLER-XT !

    GRID-CAP-SOURCE CAP-DESC-INIT
    CAP-K-RESOURCE GRID-CAP-SOURCE CAP.KIND !
    S" grid.source"
    GRID-CAP-SOURCE CAP.ID-U ! GRID-CAP-SOURCE CAP.ID-A !
    S" Grid source"
    GRID-CAP-SOURCE CAP.TITLE-U ! GRID-CAP-SOURCE CAP.TITLE-A !
    S" Read the durable workbook resource"
    GRID-CAP-SOURCE CAP.DESC-U ! GRID-CAP-SOURCE CAP.DESC-A !
    _GRID-RESOURCE-SCHEMA GRID-CAP-SOURCE CAP.OUT-SCHEMA !
    CAP-E-OBSERVE GRID-CAP-SOURCE CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR GRID-CAP-SOURCE CAP.FLAGS !
    IRES-VFS-URI-MAX GRID-CAP-SOURCE CAP.MAX-RESULT !
    ['] _GRID-CAP-SOURCE-HANDLER GRID-CAP-SOURCE CAP.HANDLER-XT !

    GRID-CAP-SAVE CAP-DESC-INIT
    CAP-K-COMMAND GRID-CAP-SAVE CAP.KIND !
    S" grid.workbook.save"
    GRID-CAP-SAVE CAP.ID-U ! GRID-CAP-SAVE CAP.ID-A !
    S" Save workbook"
    GRID-CAP-SAVE CAP.TITLE-U ! GRID-CAP-SAVE CAP.TITLE-A !
    S" Persist the current worksheet to its CSV source"
    GRID-CAP-SAVE CAP.DESC-U ! GRID-CAP-SAVE CAP.DESC-A !
    _GRID-NULL-SCHEMA GRID-CAP-SAVE CAP.IN-SCHEMA !
    _GRID-BOOL-SCHEMA GRID-CAP-SAVE CAP.OUT-SCHEMA !
    CAP-E-PERSIST GRID-CAP-SAVE CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR GRID-CAP-SAVE CAP.FLAGS !
    \ true or false, as compact JSON.
    8 GRID-CAP-SAVE CAP.MAX-RESULT !
    ['] _GRID-CAP-SAVE-HANDLER GRID-CAP-SAVE CAP.HANDLER-XT ! ;

CREATE GRID-COMP-DESC COMP-DESC ALLOT

: _GRID-COMP-SETUP  ( -- )
    _GRID-CAP-SETUP
    GRID-COMP-DESC COMP-DESC-INIT
    \ Grid keeps its sheet in its home.
    PLACES-NEED-HOME GRID-COMP-DESC COMP.PLACE-NEEDS !
    S" org.akashic.grid"
    GRID-COMP-DESC COMP.ID-U ! GRID-COMP-DESC COMP.ID-A !
    S" 1.0.0"
    GRID-COMP-DESC COMP.VERSION-U ! GRID-COMP-DESC COMP.VERSION-A !
    _GRID-STATE-SIZE GRID-COMP-DESC COMP.STATE-SIZE !
    GRID-CAPS GRID-COMP-DESC COMP.CAPS-A !
    _GRID-CAP-COUNT GRID-COMP-DESC COMP.CAPS-N ! ;

: GRID-ENTRY  ( desc -- )
    _GRID-COMP-SETUP
    DUP APP-DESC-INIT
    GRID-COMP-DESC      OVER APP.COMP-DESC !
    ['] GRID-INIT-CB OVER APP.INIT-XT !
    ['] GRID-EVENT-CB OVER APP.EVENT-XT !
    ['] GRID-TICK-CB OVER APP.TICK-XT !
    ['] GRID-PAINT-CB OVER APP.PAINT-XT !
    ['] GRID-SHUTDOWN-CB OVER APP.SHUTDOWN-XT !
    ['] _GRID-ACTIVATE OVER APP.ACTIVATE-XT !
    ['] GRID-REQUEST-CLOSE-CB OVER APP.REQUEST-CLOSE-XT !
    S" tui/applets/grid/grid.uidl"
    ROT DUP >R APP.UIDL-FILE-U ! R@ APP.UIDL-FILE-A !
    0 R@ APP.WIDTH ! 0 R@ APP.HEIGHT !
    S" Grid" R@ APP.TITLE-U ! R> APP.TITLE-A ! ;

CREATE GRID-DESC APP-DESC ALLOT

: GRID-RUN  ( -- )
    GRID-DESC GRID-ENTRY
    GRID-DESC ASHELL-RUN ;
