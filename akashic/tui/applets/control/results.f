\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ One history for commands, language output and the objects they return.
\ A reference is a sequence number within one Control instance. A row
\ address is valid only until the next append. A row never owns a grant.

PROVIDED akashic-tui-control-results

REQUIRE ../../../runtime/state-layout.f
REQUIRE ../../../utils/string.f
REQUIRE ../../../utils/record-table.f
REQUIRE ../../../interop/place-resource.f
REQUIRE ../../../interop/endpoint.f
REQUIRE ../../widgets/list.f

1 CONSTANT _CON-COMPONENT
2 CONSTANT _CON-TASK
3 CONSTANT _CON-PLACE
4 CONSTANT _CON-REGISTRY
5 CONSTANT _CON-FILE
6 CONSTANT _CON-OP
7 CONSTANT _CON-REQUEST
8 CONSTANT _CON-VALUES

1 CONSTANT _CON-EVAL
2 CONSTANT _CON-LOAD
3 CONSTANT _CON-BUILD

\ The number and tag are short display fields. The complete text, including
\ a capability name or a file locator, lives in the owned value.
 0 CONSTANT _CON-R-KIND
 8 CONSTANT _CON-R-ID
16 CONSTANT _CON-R-GEN
24 CONSTANT _CON-R-SET
32 CONSTANT _CON-R-REQUEST
40 CONSTANT _CON-R-WATCH
48 CONSTANT _CON-R-REV
56 CONSTANT _CON-R-REF-U
64 CONSTANT _CON-R-REF       \ # and up to 20 decimal digits
88 CONSTANT _CON-R-TAG-U
96 CONSTANT _CON-R-TAG       \ applet labels of up to 16 bytes
112 CONSTANT _CON-R-TEXT
112 CV-SIZE + CONSTANT _CON-R-VALUE
_CON-R-VALUE CV-SIZE + CONSTANT _CON-ITEM-SZ

VARIABLE _CON-CURRENT-STATE
VARIABLE _CON-CURRENT-INSTANCE

CMP-LAYOUT-BEGIN
_CON-CURRENT-STATE CMP-CELL: _CON-E-BODY
_CON-CURRENT-STATE CMP-CELL: _CON-E-SBAR
_CON-CURRENT-STATE CMP-CELL: _CON-E-STATE
_CON-CURRENT-STATE CMP-CELL: _CON-LIST
_CON-CURRENT-STATE CMP-CELL: _CON-LIST-RGN
_CON-CURRENT-STATE LST-COLUMN-SIZE 3 * CMP-FIELD: _CON-COLUMNS
_CON-CURRENT-STATE CMP-CELL: _CON-PROMPT
_CON-CURRENT-STATE CMP-CELL: _CON-PROMPT-RGN
_CON-CURRENT-STATE CMP-CELL: _CON-PROMPT-XT
_CON-CURRENT-STATE CMP-CELL: _CON-PROMPT-ROW
_CON-CURRENT-STATE 128 CMP-FIELD: _CON-ST-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-ST-U
_CON-CURRENT-STATE IRES-VFS-URI-MAX 128 + CMP-FIELD: _CON-MSG-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-MSG-U
_CON-CURRENT-STATE CMP-CELL: _CON-SUBMIT-XT  \ ( a u op place|0 -- status )
_CON-CURRENT-STATE CMP-CELL: _CON-LANGUAGE-XT \ ( verb-a verb-u -- supported? )
_CON-CURRENT-STATE CMP-CELL: _CON-GUIDE-XT    \ ( help? -- ) provider hints
_CON-CURRENT-STATE CMP-CELL: _CON-STATUS-XT  \ ( -- ) append provider status
_CON-CURRENT-STATE CMP-CELL: _CON-CLOSE-XT
_CON-CURRENT-STATE CMP-CELL: _CON-TASKS-XT   \ ( -- ) append owned tasks
_CON-CURRENT-STATE CMP-CELL: _CON-TASK-XT    \ ( id serial cancel? -- )
_CON-CURRENT-STATE CMP-CELL: _CON-POLL-XT    \ ( id serial -- tag-a tag-u live? )
_CON-CURRENT-STATE RTAB-SIZE CMP-FIELD: _CON-ITEMS
_CON-CURRENT-STATE CMP-CELL: _CON-BASE
_CON-CURRENT-STATE CMP-CELL: _CON-SEL
_CON-CURRENT-STATE CMP-CELL: _CON-SUBJECT
_CON-CURRENT-STATE CMP-CELL: _CON-PENDING
_CON-CURRENT-STATE CMP-CELL: _CON-WATCHES
_CON-CURRENT-STATE CMP-CELL: _CON-NEXT-POLL
_CON-CURRENT-STATE CMP-CELL: _CON-NOMEM
_CON-CURRENT-STATE CMP-CELL: _CON-ERROR
_CON-CURRENT-STATE CV-SIZE CMP-FIELD: _CON-URI
_CON-CURRENT-STATE 2 CELLS CMP-FIELD: _CON-JSON
CMP-LAYOUT-SIZE CONSTANT _CON-STATE-SIZE

: _CON-ACTIVATE  ( instance -- )
    DUP _CON-CURRENT-INSTANCE ! CINST-STATE _CON-CURRENT-STATE ! ;

: _CON-ST-RST  ( -- ) 0 _CON-ST-U ! ;
: _CON-ST+  ( a u -- )
    128 _CON-ST-U @ - MIN 0 MAX
    DUP >R _CON-ST-BUF _CON-ST-U @ + SWAP MOVE R> _CON-ST-U +! ;
: _CON-MSG-RST  ( -- ) 0 _CON-MSG-U ! ;
: _CON-MSG+  ( a u -- )
    IRES-VFS-URI-MAX 128 + _CON-MSG-U @ - MIN 0 MAX
    DUP >R _CON-MSG-BUF _CON-MSG-U @ + SWAP MOVE R> _CON-MSG-U +! ;
: _CON-MSG  ( -- a u ) _CON-MSG-BUF _CON-MSG-U @ ;

: _CON-COUNT  ( -- n ) _CON-ITEMS RTAB-COUNT@ ;
: _CON-ITEM  ( i -- row ) _CON-ITEMS _CON-ITEM-SZ RTAB-NTH ;
: _CON-AT  ( i -- row|0 ) DUP _CON-COUNT U< IF _CON-ITEM ELSE DROP 0 THEN ;
: _CON-TARGET  ( -- row|0 ) _CON-SUBJECT @ _CON-AT ;
: _CON-KIND  ( -- kind ) _CON-TARGET DUP IF _CON-R-KIND + @ THEN ;
: _CON-ID  ( row -- id gen ) DUP _CON-R-ID + @ SWAP _CON-R-GEN + @ ;
: _CON-STR  ( value -- a u ) DUP CV-DATA@ SWAP CV-LEN@ ;
: _CON-TEXT  ( row -- a u ) _CON-R-TEXT + _CON-STR ;
: _CON-TAG  ( row -- a u ) DUP _CON-R-TAG + SWAP _CON-R-TAG-U + @ ;
: _CON-REF  ( row -- a u ) DUP _CON-R-REF + SWAP _CON-R-REF-U + @ ;
: _CON-TAG!  ( a u row -- )
    >R 16 MIN DUP R@ _CON-R-TAG-U + ! R> _CON-R-TAG + SWAP MOVE ;
: _CON-NUMBER!  ( i row -- )
    >R _CON-BASE @ + 1+ NUM>STR
    [CHAR] * R@ _CON-R-REF + 1+ 2 PICK + C!
    DUP 1+ R@ _CON-R-REF-U + !
    [CHAR] # R@ _CON-R-REF + C!
    R> _CON-R-REF + 1+ SWAP MOVE ;

: _CON-OOM  ( -- ) TRUE _CON-NOMEM ! -1 _CON-ERROR ! ;
: _CON-ADD  ( tag-a tag-u text-a text-u kind id gen -- )
    _CON-ITEMS _CON-ITEM-SZ RTAB-RESERVE IF
        2DROP DROP 2DROP 2DROP _CON-OOM EXIT
    THEN
    _CON-COUNT DUP _CON-SEL !
    _CON-ITEMS _CON-ITEM-SZ RTAB-INSERT >R
    R@ _CON-R-GEN + ! R@ _CON-R-ID + ! R@ _CON-R-KIND + !
    R@ _CON-R-TEXT + CV-STRING! IF
        2DROP R> DROP _CON-SEL @ _CON-ITEMS _CON-ITEM-SZ RTAB-DELETE
        _CON-OOM EXIT
    THEN
    R@ _CON-TAG! _CON-SEL @ R> _CON-NUMBER! ;

: _CON-LINE  ( tag-a tag-u a u -- ) 0 0 0 _CON-ADD ;

\ The list paints a single line per row. Preserve interior blank lines
\ from a document or a program and consume CRLF as one line ending.
: _CON-LINES  ( tag-a tag-u a u -- )
    DUP 0= IF _CON-LINE EXIT THEN
    BEGIN DUP WHILE
        10 STR-SPLIT DROP 2>R
        DUP IF 2DUP + 1- C@ 13 = IF 1- THEN THEN
        2OVER 2SWAP _CON-LINE 2R>
    REPEAT 2DROP 2DROP ;

: _CON-NUM  ( tag-a tag-u n -- ) NUM>STR _CON-LINE ;
: _CON-FAIL  ( a u -- ) -1 _CON-ERROR ! S" Refused" 2SWAP _CON-LINE ;
: _CON-STALE  ( -- )
    -1 _CON-ERROR ! S" Changed" S" Selection unavailable. List it again." _CON-LINE ;

: _CON-SERVICE!  ( -- )
    _CON-PENDING @ _CON-WATCHES @ OR _CON-CURRENT-INSTANCE @ CINST-SERVICE! ;

\ A pending request is owned by Desk. On close its eventual completion
\ frees the envelope without touching the former caller's state.
: _CON-RELEASE  ( row -- )
    DUP _CON-R-REQUEST + @ ?DUP IF
        DUP CBR.FLAGS @ CBR-F-COMPLETE AND IF CBR-FREE
        ELSE ['] CBR-FREE OVER CBR.COMPLETE-XT ! CBR-CANCEL THEN
    THEN
    DUP _CON-R-TEXT + CV-FREE _CON-R-VALUE + CV-FREE ;

: _CON-EMPTY  ( -- )
    _CON-COUNT 0 ?DO I _CON-ITEM _CON-RELEASE LOOP
    _CON-COUNT _CON-BASE +! _CON-ITEMS _CON-ITEM-SZ RTAB-FREE
    0 _CON-PENDING ! 0 _CON-WATCHES ! _CON-SERVICE!
    -1 _CON-SEL ! -1 _CON-SUBJECT ! FALSE _CON-NOMEM ! ;

: _CON-SELECTED  ( -- i )
    _CON-LIST @ ?DUP IF LST-SELECTED ELSE _CON-SEL @ THEN ;

\ A # reference never falls back to the current selection. Compare the
\ original digits too, so overflow or a partial number cannot alias a row.
: _CON-INDEX  ( a u -- i|-1 )
    DUP 2 < IF 2DROP -1 EXIT THEN
    2DUP 1- SWAP 1+ SWAP STR>NUM 0= IF DROP 2DROP -1 EXIT THEN
    _CON-BASE @ - 1- DUP _CON-AT ?DUP 0= IF DROP 2DROP -1 EXIT THEN
    SWAP >R _CON-REF STR-STR= IF R> ELSE R> DROP -1 THEN ;

: _CON-HASH?  ( a u -- flag ) IF C@ [CHAR] # = ELSE DROP FALSE THEN ;
: _CON-CHOOSE  ( a u -- ok? )
    DUP IF _CON-INDEX _CON-SUBJECT ! ELSE 2DROP THEN _CON-TARGET 0<> ;

: CONTROL-ROW-COUNT@  ( instance -- n ) _CON-ACTIVATE _CON-COUNT ;
: CONTROL-ROW-TAG@  ( idx instance -- a u )
    _CON-ACTIVATE _CON-AT ?DUP IF _CON-TAG ELSE 0 0 THEN ;
: CONTROL-ROW-TEXT@  ( idx instance -- a u )
    _CON-ACTIVATE _CON-AT ?DUP IF _CON-TEXT ELSE 0 0 THEN ;
