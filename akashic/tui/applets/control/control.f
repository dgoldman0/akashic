\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Control owns navigation, selection, prompt and scrollback. A session
\ provider can extend the instance state and supply the console callbacks.
\ All views share Desk's ordinary UIDL, list, prompt and draw lifecycle.

PROVIDED akashic-tui-control

REQUIRE ../../app-desc.f
REQUIRE ../../app-shell.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../keys.f
REQUIRE ../../region.f
REQUIRE ../../widget.f
REQUIRE ../../widgets/list.f
REQUIRE ../../widgets/prompt.f
REQUIRE ../../../runtime/state-layout.f
REQUIRE ../../../utils/string.f
REQUIRE ../../../interop/place-resource.f
REQUIRE ../../../interop/capability.f
REQUIRE ../../../runtime/registry.f
REQUIRE ../../../utils/record-table.f

\ =====================================================================
\  Constants and per-instance Desk state layout
\ =====================================================================

256 CONSTANT _CON-MAX-ROWS
 16 CONSTANT _CON-TAG-CAP
160 CONSTANT _CON-TEXT-CAP
192 CONSTANT _CON-ROW-SZ     \ +0 tag-u, +8 text-u, +16 tag[16], +32 text[160]

  0 CONSTANT _CON-R-TAG-U
  8 CONSTANT _CON-R-TEXT-U
 16 CONSTANT _CON-R-TAG
 32 CONSTANT _CON-R-TEXT

  256 CONSTANT _CON-PROMPT-CAP

0 CONSTANT _CON-PRM-NONE
1 CONSTANT _CON-PRM-EVAL
2 CONSTANT _CON-PRM-LOAD
3 CONSTANT _CON-PRM-BUILD
4 CONSTANT _CON-PRM-PATH

0 CONSTANT _CON-CONSOLE
1 CONSTANT _CON-ACTIVITY
2 CONSTANT _CON-SERVICES
3 CONSTANT _CON-INSPECT

\ A selectable row copies its label and holds a kind and an identity pair.
\ Never call through an instance or service pointer kept by the display.
1 CONSTANT _CON-COMPONENT
2 CONSTANT _CON-TASK
3 CONSTANT _CON-PLACE
4 CONSTANT _CON-REGISTRY
_CON-ROW-SZ 3 CELLS + CONSTANT _CON-ITEM-SZ

VARIABLE _CON-CURRENT-STATE
0 _CON-CURRENT-STATE !
VARIABLE _CON-CURRENT-INSTANCE
0 _CON-CURRENT-INSTANCE !

CMP-LAYOUT-BEGIN
_CON-CURRENT-STATE CMP-CELL: _CON-E-BODY
_CON-CURRENT-STATE CMP-CELL: _CON-E-SBAR
_CON-CURRENT-STATE CMP-CELL: _CON-E-STATE
_CON-CURRENT-STATE CMP-CELL: _CON-LIST
_CON-CURRENT-STATE CMP-CELL: _CON-LIST-RGN
_CON-CURRENT-STATE LST-COLUMN-SIZE 2 * CMP-FIELD: _CON-COLUMNS
_CON-CURRENT-STATE CMP-CELL: _CON-PROMPT
_CON-CURRENT-STATE CMP-CELL: _CON-PROMPT-RGN
_CON-CURRENT-STATE CMP-CELL: _CON-PROMPT-MODE
_CON-CURRENT-STATE _CON-PROMPT-CAP CMP-FIELD: _CON-PROMPT-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-ROWS-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-ROW-N
_CON-CURRENT-STATE 128 CMP-FIELD: _CON-ST-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-ST-U
_CON-CURRENT-STATE 256 CMP-FIELD: _CON-MSG-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-MSG-U
_CON-CURRENT-STATE CMP-CELL: _CON-SUBMIT-XT  \ ( a u mode -- status )
_CON-CURRENT-STATE CMP-CELL: _CON-LABEL-XT   \ ( mode -- a u )
_CON-CURRENT-STATE CMP-CELL: _CON-STATUS-XT  \ ( -- ) append to status
_CON-CURRENT-STATE CMP-CELL: _CON-CLOSE-XT   \ ( -- )
_CON-CURRENT-STATE CMP-CELL: _CON-TASKS-XT   \ ( -- ) append task rows
_CON-CURRENT-STATE CMP-CELL: _CON-TASK-XT    \ ( id serial cancel? -- ) append detail
_CON-CURRENT-STATE CMP-CELL: _CON-VIEW
_CON-CURRENT-STATE RTAB-SIZE CMP-FIELD: _CON-ITEMS
_CON-CURRENT-STATE CMP-CELL: _CON-KIND
_CON-CURRENT-STATE CMP-CELL: _CON-ID
_CON-CURRENT-STATE CMP-CELL: _CON-GEN
_CON-CURRENT-STATE CMP-CELL: _CON-SET
_CON-CURRENT-STATE CMP-CELL: _CON-NOMEM
CMP-LAYOUT-SIZE CONSTANT _CON-STATE-SIZE

: _CON-ACTIVATE  ( instance -- )
    DUP _CON-CURRENT-INSTANCE !
    CINST-STATE _CON-CURRENT-STATE ! ;

\ =====================================================================
\  Small per-instance string builders
\ =====================================================================

: _CON-ST-RST  ( -- )  0 _CON-ST-U ! ;
: _CON-ST+  ( a u -- )
    128 _CON-ST-U @ - MIN 0 MAX
    DUP 0= IF 2DROP EXIT THEN
    DUP >R _CON-ST-BUF _CON-ST-U @ + SWAP MOVE R> _CON-ST-U +! ;

: _CON-MSG-RST  ( -- )  0 _CON-MSG-U ! ;
: _CON-MSG+  ( a u -- )
    256 _CON-MSG-U @ - MIN 0 MAX
    DUP 0= IF 2DROP EXIT THEN
    DUP >R _CON-MSG-BUF _CON-MSG-U @ + SWAP MOVE R> _CON-MSG-U +! ;

\ =====================================================================
\  Transcript ring storage (bounded 256 lines)
\ =====================================================================

: _CON-ROW-ADDR  ( idx -- addr )
    _CON-ROW-SZ * _CON-ROWS-BUF @ + ;

VARIABLE _CON-LOG-TA
VARIABLE _CON-LOG-TU
VARIABLE _CON-LOG-XA
VARIABLE _CON-LOG-XU

: _CON-WRITE-ROW  ( tag-a tag-u text-a text-u row -- )
    >R
    _CON-TEXT-CAP MIN 0 MAX _CON-LOG-XU ! _CON-LOG-XA !
    _CON-TAG-CAP  MIN 0 MAX _CON-LOG-TU ! _CON-LOG-TA !
    _CON-LOG-TU @ R@ _CON-R-TAG-U + !
    _CON-LOG-XU @ R@ _CON-R-TEXT-U + !
    _CON-LOG-TU @ 0> IF
        _CON-LOG-TA @ R@ _CON-R-TAG + _CON-LOG-TU @ MOVE
    THEN
    _CON-LOG-XU @ 0> IF
        _CON-LOG-XA @ R@ _CON-R-TEXT + _CON-LOG-XU @ MOVE
    THEN
    R> DROP ;

: _CON-LOG-ROW  ( tag-a tag-u text-a text-u -- )
    _CON-ROWS-BUF @ 0= IF 2DROP 2DROP EXIT THEN
    _CON-ROW-N @ _CON-MAX-ROWS >= IF
        1 _CON-ROW-ADDR 0 _CON-ROW-ADDR _CON-MAX-ROWS 1- _CON-ROW-SZ * MOVE
        _CON-MAX-ROWS 1- _CON-ROW-N !
    THEN
    _CON-ROW-N @ _CON-ROW-ADDR _CON-WRITE-ROW
    1 _CON-ROW-N +! ;

\ Activity and Services use a growing table independent of the transcript.
\ Taking a fresh snapshot never consumes an outstanding result.
: _CON-ITEM  ( i -- row ) _CON-ITEMS _CON-ITEM-SZ RTAB-NTH ;
: _CON-COUNT  ( -- n )
    _CON-VIEW @ _CON-CONSOLE = IF _CON-ROW-N @ ELSE _CON-ITEMS RTAB-COUNT@ THEN ;
: _CON-ROW  ( i -- row )
    _CON-VIEW @ _CON-CONSOLE = IF _CON-ROW-ADDR ELSE _CON-ITEM THEN ;

: _CON-ADD  ( tag-a tag-u text-a text-u kind id gen -- )
    _CON-ITEMS _CON-ITEM-SZ RTAB-RESERVE IF
        2DROP DROP 2DROP 2DROP TRUE _CON-NOMEM ! EXIT
    THEN
    _CON-ITEMS RTAB-COUNT@ _CON-ITEMS _CON-ITEM-SZ RTAB-INSERT >R
    R@ _CON-ROW-SZ + 2 CELLS + !
    R@ _CON-ROW-SZ + CELL+ !
    R@ _CON-ROW-SZ + !
    R> _CON-WRITE-ROW ;

: _CON-LINE  ( tag-a tag-u a u -- ) 0 0 0 _CON-ADD ;
: _CON-NUM  ( tag-a tag-u n -- ) NUM>STR _CON-LINE ;
: _CON-MSG  ( -- a u ) _CON-MSG-BUF _CON-MSG-U @ ;
: _CON-STALE  ( -- ) S" Changed" S" Selection unavailable. Refresh the list." _CON-LINE ;
: _CON-RESET  ( view -- )
    _CON-VIEW ! 0 _CON-ITEMS RTAB.COUNT ! FALSE _CON-NOMEM ! ;

: _CON-REG  ( -- reg | 0 )
    S" org.akashic.runtime.registry" _CON-CURRENT-INSTANCE @ CINST-SERVICE ;
: _CON-PLACES  ( -- set | 0 )
    S" org.akashic.fs.places" _CON-CURRENT-INSTANCE @ CINST-SERVICE ;
: _CON-COMP-ID  ( inst -- a u )
    CINST-DESC DUP COMP.ID-A @ SWAP COMP.ID-U @ ;
: _CON-COMP-STATE  ( inst -- a u )
    DUP CINST.LAST-ERROR @ IF DROP S" Error" EXIT THEN
    CINST-SERVICE? IF S" Work due" ELSE S" Open" THEN ;

: _CON-COMP-ROW  ( inst -- )
    >R _CON-MSG-RST R@ _CON-COMP-ID _CON-MSG+
    S"  #" _CON-MSG+ R@ CINST.ID @ NUM>STR _CON-MSG+
    R@ _CON-COMP-STATE _CON-MSG _CON-COMPONENT
    R@ CINST.ID @ R> CINST.GENERATION @ _CON-ADD ;

: _CON-COMP-DETAIL  ( -- )
    _CON-REG ?DUP 0= IF _CON-STALE EXIT THEN
    _CON-ID @ _CON-GEN @ ROT CREG-INST-FIND ?DUP 0= IF _CON-STALE EXIT THEN
    >R S" Component" R@ _CON-COMP-ID _CON-LINE
    S" Instance" R@ CINST.ID @ _CON-NUM
    S" Generation" R@ CINST.GENERATION @ _CON-NUM
    S" State" R@ _CON-COMP-STATE _CON-LINE
    S" Revision" R@ CINST.REVISION @ _CON-NUM
    S" Last error" R@ CINST.LAST-ERROR @ _CON-NUM
    R> CINST-DESC >R
    S" Version" R@ COMP.VERSION-A @ R@ COMP.VERSION-U @ _CON-LINE
    S" State size" _CON-MSG-RST R@ COMP.STATE-SIZE @ NUM>STR _CON-MSG+
    S"  bytes" _CON-MSG+ _CON-MSG _CON-LINE
    S" Capabilities" R@ COMP.CAPS-N @ _CON-NUM
    R> DUP COMP.CAPS-N @ 0 ?DO
        I OVER COMP-CAP-NTH ?DUP IF
            S" Declared" ROT DUP CAP.ID-A @ SWAP CAP.ID-U @ _CON-LINE
        THEN
    LOOP DROP ;

: _CON-ACTIVITY-ROWS  ( -- )
    _CON-TASKS-XT @ ?DUP IF EXECUTE THEN
    _CON-REG ?DUP IF
        DUP CREG.INST-N @ 0 ?DO I OVER CREG-INST-NTH ?DUP IF _CON-COMP-ROW THEN LOOP
        DROP
    ELSE
        S" Registry" S" Component list unavailable" _CON-LINE
    THEN
    _CON-COUNT 0= IF S" Activity" S" No active instances or tasks" _CON-LINE THEN ;

: _CON-PLACE-ROW  ( place -- )
    >R _CON-MSG-RST R@ PLACE-NAME _CON-MSG+
    S"  - " _CON-MSG+
    R@ PLACE-STATUS IF R@ PLACE-WHY _CON-MSG+ ELSE
        S" Check path" _CON-MSG+
        R@ PLACE-WRITABLE? IF S"  (writable)" ELSE S"  (read-only)" THEN _CON-MSG+
    THEN
    S" Places" _CON-MSG _CON-PLACE R> _CON-SET @ PLSET-REVISION _CON-ADD ;

: _CON-SERVICE-ROWS  ( -- )
    _CON-PLACES DUP _CON-SET ! IF
        _CON-SET @ PLSET-FIRST BEGIN DUP WHILE
            DUP _CON-SET @ PLSET-HOME <> OVER _CON-SET @ PLSET-ORIGIN <> AND
            IF DUP _CON-PLACE-ROW THEN
            PLACE-NEXT
        REPEAT DROP
        _CON-SET @ PLSET-HOME ?DUP IF _CON-PLACE-ROW THEN
        _CON-SET @ PLSET-ORIGIN ?DUP IF
            DUP _CON-SET @ PLSET-HOME = IF DROP ELSE _CON-PLACE-ROW THEN
        THEN
    THEN
    _CON-REG IF
        S" Registry" S" List live components" _CON-REGISTRY 0 0 _CON-ADD
    THEN
    _CON-COUNT 0= IF S" Services" S" No services available" _CON-LINE THEN ;

\ The grant address is only an identity until the caller's endpoint
\ returns the same set, revision and membership. Recheck on submission.
: _CON-GRANT  ( -- place | 0 )
    _CON-PLACES DUP 0= IF EXIT THEN
    DUP _CON-SET @ <> IF DROP 0 EXIT THEN
    DUP PLSET-REVISION _CON-GEN @ <> IF DROP 0 EXIT THEN
    _CON-ID @ SWAP PLSET-MEMBER? IF _CON-ID @ ELSE 0 THEN ;

: _CON-PATH-RESULT  ( a u -- )
    _CON-GRANT ?DUP 0= IF 2DROP _CON-STALE EXIT THEN
    >R S" Place" R@ PLACE-NAME _CON-LINE
    S" Path" 2OVER _CON-LINE
    R> PLACE-RESOLVE ?DUP IF
        NIP DUP VFS-E-NOENT = IF DROP S" Result" S" Path not found" _CON-LINE
        ELSE S" Error" ROT _CON-NUM THEN EXIT
    THEN
    DUP IN.TYPE @ VFS-T-DIR = IF DROP S" Result" S" Folder found" _CON-LINE EXIT THEN
    IN.SIZE-LO @ _CON-MSG-RST S" File found, " _CON-MSG+
    NUM>STR _CON-MSG+ S"  bytes" _CON-MSG+
    S" Result" _CON-MSG _CON-LINE ;

: _CON-UPDATE-STATUS  ( -- )
    _CON-ST-RST
    _CON-VIEW @ CASE
        _CON-ACTIVITY OF S" Activity | Enter inspect | Ctrl+R refresh" _CON-ST+ ENDOF
        _CON-SERVICES OF S" Services | Enter use | Ctrl+R refresh" _CON-ST+ ENDOF
        _CON-INSPECT OF S" Inspect | Ctrl+Y activity | Ctrl+S services" _CON-ST+ ENDOF
        _CON-CONSOLE OF _CON-STATUS-XT @ ?DUP IF EXECUTE THEN ENDOF
    ENDCASE
    _CON-NOMEM @ IF _CON-ST-RST S" Out of memory. List incomplete." _CON-ST+ THEN
    _CON-E-STATE @ ?DUP IF
        S" text" _CON-ST-BUF _CON-ST-U @ UTUI-SET-ATTR
    THEN ;

: _CON-SYNC-VIEW  ( -- )
    _CON-LIST @ ?DUP IF
        _CON-VIEW @ _CON-CONSOLE = IF LST-LOG ELSE 0 THEN
        LST-UNTRUSTED OR OVER LST-MODE!
        _CON-COUNT OVER LST-ROWS!
        WDG-DIRTY
    THEN
    _CON-UPDATE-STATUS ;

: _CON-SHOW-ACTIVITY  ( -- )
    _CON-ACTIVITY _CON-RESET _CON-ACTIVITY-ROWS _CON-SYNC-VIEW ;
: _CON-SHOW-SERVICES  ( -- )
    _CON-SERVICES _CON-RESET _CON-SERVICE-ROWS _CON-SYNC-VIEW ;
: _CON-SHOW-CONSOLE  ( -- )
    _CON-SUBMIT-XT @ 0= IF S" No console session in this Practice" 2600 ASHELL-TOAST EXIT THEN
    _CON-CONSOLE _CON-RESET _CON-SYNC-VIEW ;

: _CON-DETAIL  ( cancel? -- )
    _CON-INSPECT _CON-RESET
    _CON-KIND @ _CON-TASK = IF
        _CON-ID @ _CON-GEN @ ROT _CON-TASK-XT @ EXECUTE
    ELSE DROP _CON-COMP-DETAIL THEN
    _CON-SYNC-VIEW ;

: _CON-SUBMIT  ( a u mode -- status )
    _CON-SUBMIT-XT @ ?DUP IF EXECUTE EXIT THEN
    DROP 2DROP -1 ;

: _CON-PREFIX?  ( addr len pre-a pre-u -- flag )
    2 PICK OVER < IF 2DROP 2DROP FALSE EXIT THEN
    DUP >R 2SWAP DROP R> STR-STR= ;

: _CON-CLEAR  ( -- )
    0 _CON-ROW-N !
    S" [info]" S" Transcript cleared" _CON-LOG-ROW
    _CON-SYNC-VIEW ;

: _CON-EVAL-CORE  ( addr len -- status )
    DUP 1 < IF 2DROP 0 EXIT THEN
    S" >" 2OVER _CON-LOG-ROW
    2DUP S" :clear" STR-STR= IF
        2DROP _CON-CLEAR 0 EXIT
    THEN
    2DUP S" :load " _CON-PREFIX? IF
        SWAP 6 + SWAP 6 - _CON-PRM-LOAD _CON-SUBMIT
        _CON-SYNC-VIEW EXIT
    THEN
    2DUP S" :build " _CON-PREFIX? IF
        SWAP 7 + SWAP 7 - _CON-PRM-BUILD _CON-SUBMIT
        _CON-SYNC-VIEW EXIT
    THEN
    _CON-PRM-EVAL _CON-SUBMIT
    DUP 0= IF
        S" ok" S" ok" _CON-LOG-ROW
    ELSE
        _CON-MSG-RST S" Error status " _CON-MSG+
        DUP NUM>STR _CON-MSG+
        S" [err]" _CON-MSG-BUF _CON-MSG-U @ _CON-LOG-ROW
    THEN
    _CON-SYNC-VIEW ;

\ =====================================================================
\  Session input and transcript
\ =====================================================================

: CONTROL-EVAL-TEXT  ( addr len instance -- status )
    _CON-ACTIVATE _CON-EVAL-CORE ;

: CONTROL-LOAD-FILE  ( path-a path-u instance -- status )
    _CON-ACTIVATE _CON-PRM-LOAD _CON-SUBMIT _CON-SYNC-VIEW ;

: CONTROL-BUILD-FILE  ( path-a path-u instance -- status )
    _CON-ACTIVATE _CON-PRM-BUILD _CON-SUBMIT _CON-SYNC-VIEW ;

: CONTROL-ROW-COUNT@  ( instance -- n )
    _CON-ACTIVATE _CON-ROW-N @ ;

: CONTROL-ROW-TAG@  ( idx instance -- addr len )
    _CON-ACTIVATE
    DUP _CON-ROW-N @ U< 0= IF DROP 0 0 EXIT THEN
    _CON-ROW-ADDR DUP _CON-R-TAG + SWAP _CON-R-TAG-U + @ ;

: CONTROL-ROW-TEXT@  ( idx instance -- addr len )
    _CON-ACTIVATE
    DUP _CON-ROW-N @ U< 0= IF DROP 0 0 EXIT THEN
    _CON-ROW-ADDR DUP _CON-R-TEXT + SWAP _CON-R-TEXT-U + @ ;

\ =====================================================================
\  Canonical LST widget callbacks & prompt handlers
\ =====================================================================

: _CON-LST-KEY  ( index widget -- key )
    LST-CONTEXT@ _CON-ACTIVATE 1+ ;

: _CON-LST-FIELD  ( index column widget -- addr len )
    LST-CONTEXT@ _CON-ACTIVATE
    SWAP DUP _CON-COUNT U< 0= IF 2DROP 0 0 EXIT THEN
    _CON-ROW SWAP IF
        DUP _CON-R-TEXT + SWAP _CON-R-TEXT-U + @
    ELSE
        DUP _CON-R-TAG + SWAP _CON-R-TAG-U + @
    THEN ;

: _CON-COLUMNS-INIT  ( -- )
    _CON-COLUMNS LST-COLUMN-SIZE 2 * 0 FILL
    LST-TEXT-COLUMN _CON-COLUMNS LST-COLUMN-KIND + !
    S" Kind" _CON-COLUMNS LST-COLUMN-LABEL-U + ! _CON-COLUMNS LST-COLUMN-LABEL-A + !
    13 _CON-COLUMNS LST-COLUMN-WIDTH + !
    _CON-COLUMNS LST-COLUMN-SIZE +
    LST-TEXT-COLUMN OVER LST-COLUMN-KIND + !
    S" Detail" 2 PICK LST-COLUMN-LABEL-U + ! OVER LST-COLUMN-LABEL-A + !
    DROP ;

: _CON-SHOW-PROMPT  ( mode label-a label-u -- )
    _CON-PROMPT @ 0= IF 2DROP DROP EXIT THEN
    ROT _CON-PROMPT-MODE !
    0 0 _CON-PROMPT @ PRM-SHOW ;

: _CON-OPEN  ( index -- )
    _CON-VIEW @ _CON-CONSOLE = _CON-VIEW @ _CON-INSPECT = OR IF DROP EXIT THEN
    DUP _CON-COUNT U< 0= IF DROP EXIT THEN
    _CON-ITEM _CON-ROW-SZ +
    DUP @ _CON-KIND ! CELL+ DUP @ _CON-ID ! CELL+ @ _CON-GEN !
    _CON-KIND @ CASE
        _CON-COMPONENT OF FALSE _CON-DETAIL ENDOF
        _CON-TASK OF FALSE _CON-DETAIL ENDOF
        _CON-REGISTRY OF _CON-SHOW-ACTIVITY ENDOF
        _CON-PLACE OF
            _CON-GRANT ?DUP IF
                DUP PLACE-STATUS IF PLACE-WHY 2600 ASHELL-TOAST ELSE
                    DROP _CON-PRM-PATH S" Check path:" _CON-SHOW-PROMPT
                THEN
            ELSE
                _CON-INSPECT _CON-RESET _CON-STALE _CON-SYNC-VIEW
            THEN
        ENDOF
    ENDCASE ;

: _CON-LST-OPEN  ( index widget -- ) LST-CONTEXT@ _CON-ACTIVATE _CON-OPEN ;
: _CON-DO-OPEN  ( elem -- ) DROP _CON-LIST @ ?DUP IF LST-SELECTED _CON-OPEN THEN ;
: _CON-DO-ACTIVITY  ( elem -- ) DROP _CON-SHOW-ACTIVITY ;
: _CON-DO-SERVICES  ( elem -- ) DROP _CON-SHOW-SERVICES ;
: _CON-DO-CONSOLE  ( elem -- ) DROP _CON-SHOW-CONSOLE ;
: _CON-DO-REFRESH  ( elem -- )
    DROP _CON-VIEW @ CASE
        _CON-ACTIVITY OF _CON-SHOW-ACTIVITY ENDOF
        _CON-SERVICES OF _CON-SHOW-SERVICES ENDOF
        _CON-INSPECT OF
            _CON-KIND @ _CON-PLACE = IF _CON-SHOW-SERVICES ELSE FALSE _CON-DETAIL THEN
        ENDOF
    ENDCASE ;
: _CON-DO-CANCEL  ( elem -- )
    DROP _CON-VIEW @ _CON-INSPECT = _CON-KIND @ _CON-TASK = AND IF
        TRUE _CON-DETAIL
    ELSE S" Inspect a pending task first" 2400 ASHELL-TOAST THEN ;

: _CON-PROMPT-FOR  ( mode -- )
    _CON-SHOW-CONSOLE
    _CON-LABEL-XT @ ?DUP IF OVER SWAP EXECUTE _CON-SHOW-PROMPT EXIT THEN
    DROP ;

: _CON-DO-EVAL   ( elem -- ) DROP _CON-PRM-EVAL  _CON-PROMPT-FOR ;
: _CON-DO-LOAD   ( elem -- ) DROP _CON-PRM-LOAD  _CON-PROMPT-FOR ;
: _CON-DO-BUILD  ( elem -- ) DROP _CON-PRM-BUILD _CON-PROMPT-FOR ;
: _CON-DO-CLEAR  ( elem -- ) DROP _CON-SHOW-CONSOLE _CON-CLEAR ;
: _CON-DO-QUIT   ( elem -- ) DROP ASHELL-QUIT ;
: _CON-DO-ABOUT  ( elem -- )
    DROP S" Control - Inspect activity and use available services" 2600 ASHELL-TOAST ;

: _CON-PROMPT-SUBMIT  ( prompt -- )
    PRM-GET-TEXT
    _CON-E-SBAR @ ?DUP IF UIDL-MARK! THEN
    _CON-PROMPT-MODE @ >R
    _CON-PRM-NONE _CON-PROMPT-MODE !
    DUP IF
        R@ _CON-PRM-PATH = IF
            _CON-INSPECT _CON-RESET _CON-PATH-RESULT _CON-SYNC-VIEW
        ELSE
            R@ _CON-PRM-EVAL = IF _CON-EVAL-CORE DROP
            ELSE R@ _CON-SUBMIT DROP _CON-SYNC-VIEW THEN
        THEN
    ELSE 2DROP THEN
    R> DROP
    _CON-E-BODY @ ?DUP IF UTUI-FOCUS! THEN ;

: _CON-PROMPT-CANCEL  ( prompt -- )
    DROP _CON-PRM-NONE _CON-PROMPT-MODE !
    _CON-E-SBAR @ ?DUP IF UIDL-MARK! THEN
    _CON-E-BODY @ ?DUP IF UTUI-FOCUS! THEN ;

\ =====================================================================
\  AppShell / Desk Lifecycle Callbacks
\ =====================================================================

: _CON-HIDE  ( id-a id-u -- )
    UTUI-BY-ID ?DUP IF S" when" S" =false" UTUI-SET-ATTR THEN ;

: _CON-INIT  ( instance -- )
    _CON-ACTIVATE
    0 _CON-E-BODY ! 0 _CON-E-SBAR ! 0 _CON-E-STATE !
    0 _CON-LIST ! 0 _CON-LIST-RGN !
    0 _CON-PROMPT ! 0 _CON-PROMPT-RGN ! _CON-PRM-NONE _CON-PROMPT-MODE !
    0 _CON-ROWS-BUF ! 0 _CON-ROW-N !
    _CON-SUBMIT-XT @ IF
        _CON-MAX-ROWS _CON-ROW-SZ * ALLOCATE THROW _CON-ROWS-BUF !
        S" [info]" S" Console ready. Enter to evaluate, Ctrl+O load, Ctrl+B build" _CON-LOG-ROW
    ELSE
        S" console-menu" _CON-HIDE S" console-view" _CON-HIDE
    THEN
    _CON-TASK-XT @ 0= IF S" task-cancel" _CON-HIDE THEN
    S" activity"    ['] _CON-DO-ACTIVITY UTUI-DO!
    S" services"    ['] _CON-DO-SERVICES UTUI-DO!
    S" console"     ['] _CON-DO-CONSOLE  UTUI-DO!
    S" open"        ['] _CON-DO-OPEN     UTUI-DO!
    S" refresh"     ['] _CON-DO-REFRESH  UTUI-DO!
    S" cancel-task" ['] _CON-DO-CANCEL   UTUI-DO!
    S" eval"        ['] _CON-DO-EVAL  UTUI-DO!
    S" load-module" ['] _CON-DO-LOAD  UTUI-DO!
    S" build-module" ['] _CON-DO-BUILD UTUI-DO!
    S" clear"       ['] _CON-DO-CLEAR UTUI-DO!
    S" quit"        ['] _CON-DO-QUIT  UTUI-DO!
    S" about"       ['] _CON-DO-ABOUT UTUI-DO!

    S" control-body" UTUI-BY-ID _CON-E-BODY !
    S" sbar"         UTUI-BY-ID _CON-E-SBAR !
    S" sbar-state"   UTUI-BY-ID _CON-E-STATE !

    _CON-E-SBAR @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW DUP _CON-PROMPT-RGN !
        _CON-PROMPT-BUF _CON-PROMPT-CAP PRM-NEW DUP _CON-PROMPT !
        ['] _CON-PROMPT-SUBMIT OVER PRM-ON-SUBMIT
        ['] _CON-PROMPT-CANCEL OVER PRM-ON-CANCEL
        15 23 ROT PRM-COLORS!
    THEN
    _CON-E-BODY @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW DUP _CON-LIST-RGN !
        ['] _CON-LST-KEY ['] _CON-LST-FIELD LST-NEW DUP _CON-LIST !
        _CON-CURRENT-INSTANCE @ OVER LST-CONTEXT!
        ['] _CON-LST-OPEN OVER LST-ON-OPEN
        _CON-COLUMNS-INIT
        _CON-COLUMNS 2 2 PICK LST-COLUMNS!
        DUP _CON-E-BODY @ UTUI-WIDGET-SET
        _CON-E-BODY @ UTUI-FOCUS!
        DROP
    THEN
    _CON-SUBMIT-XT @ IF _CON-SHOW-CONSOLE ELSE _CON-SHOW-ACTIVITY THEN ;

: CONTROL-INIT-CB  ( instance -- ) _CON-INIT ;

: CONTROL-EVENT-CB  ( event instance -- consumed? )
    _CON-ACTIVATE
    _CON-PROMPT @ ?DUP IF
        DUP PRM-ACTIVE? IF
            WDG-HANDLE EXIT
        THEN
        DROP
    THEN
    DUP @ KEY-T-SPECIAL = IF
        DUP 8 + @ KEY-ENTER = _CON-VIEW @ _CON-CONSOLE = AND IF
            DROP 0 _CON-DO-EVAL -1 EXIT
        THEN
    THEN
    DROP 0 ;

: CONTROL-TICK-CB  ( instance -- )  DROP ;

: CONTROL-PAINT-CB  ( instance -- )
    _CON-ACTIVATE
    _CON-PROMPT @ ?DUP 0= IF EXIT THEN
    DUP PRM-ACTIVE? 0= IF DROP EXIT THEN DROP
    _CON-E-SBAR @ ?DUP IF UTUI-ELEM-RGN _CON-PROMPT @ PRM-SET-BOUNDS THEN
    _CON-PROMPT @ WDG-DRAW ;

: CONTROL-REQUEST-CLOSE-CB  ( reason instance -- decision )
    2DROP APP-CLOSE-D-ALLOW ;

: CONTROL-SHUTDOWN-CB  ( instance -- )
    _CON-ACTIVATE
    _CON-E-BODY @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    _CON-LIST @ ?DUP IF LST-FREE 0 _CON-LIST ! THEN
    _CON-LIST-RGN @ ?DUP IF RGN-FREE 0 _CON-LIST-RGN ! THEN
    _CON-PROMPT @ ?DUP IF PRM-FREE 0 _CON-PROMPT ! THEN
    _CON-PROMPT-RGN @ ?DUP IF RGN-FREE 0 _CON-PROMPT-RGN ! THEN
    _CON-ITEMS _CON-ITEM-SZ RTAB-FREE
    _CON-ROWS-BUF @ ?DUP IF FREE 0 _CON-ROWS-BUF ! THEN
    _CON-CLOSE-XT @ ?DUP IF EXECUTE 0 _CON-CLOSE-XT ! THEN ;

CREATE CONTROL-COMP-DESC COMP-DESC ALLOT

: _CON-ENTRY  ( desc comp bytes init-xt -- )
    >R OVER COMP-DESC-INIT
    OVER COMP.STATE-SIZE !
    S" org.akashic.control" 2 PICK COMP.ID-U ! OVER COMP.ID-A !
    S" 0.1.0" 2 PICK COMP.VERSION-U ! OVER COMP.VERSION-A !
    OVER APP-DESC-INIT
    OVER APP.COMP-DESC !
    R> OVER APP.INIT-XT !
    ['] CONTROL-EVENT-CB OVER APP.EVENT-XT !
    ['] CONTROL-TICK-CB OVER APP.TICK-XT !
    ['] CONTROL-PAINT-CB OVER APP.PAINT-XT !
    ['] CONTROL-SHUTDOWN-CB OVER APP.SHUTDOWN-XT !
    ['] _CON-ACTIVATE OVER APP.ACTIVATE-XT !
    ['] CONTROL-REQUEST-CLOSE-CB OVER APP.REQUEST-CLOSE-XT !
    S" tui/applets/control/control.uidl"
    ROT DUP >R APP.UIDL-FILE-U ! R@ APP.UIDL-FILE-A !
    0 R@ APP.WIDTH ! 0 R@ APP.HEIGHT !
    S" Control" R@ APP.TITLE-U ! R> APP.TITLE-A ! ;

: CONTROL-ENTRY  ( desc -- )
    CONTROL-COMP-DESC _CON-STATE-SIZE ['] CONTROL-INIT-CB _CON-ENTRY ;

CREATE CONTROL-DESC APP-DESC ALLOT

: CONTROL-RUN  ( -- )
    CONTROL-DESC CONTROL-ENTRY
    CONTROL-DESC ASHELL-RUN ;
