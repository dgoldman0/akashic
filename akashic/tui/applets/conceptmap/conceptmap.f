\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  conceptmap.f - Study Concept Map Desk Applet (Parts 9d & 9f)
\ =====================================================================
\  Interactive Study knowledge graph over knowledge/concept-map.f:
\    - Allocates concepts with live LM-1 managed-data handles inside
\      short CHIPLET-OBJ-OPEN/CLOSE windows when CHIPLET-MANAGED? is
\      true, degrading cleanly on single-engine MegaPad.
\    - Computes score-guided link suggestions via SSEARCH-KERNEL-SIMILAR
\      and SSEARCH-RANK (CMAP-SUGGEST-LINKS) and learns on-machine from
\      user accept/reject feedback (CMAP-FEEDBACK).
\    - Renders exclusively through ordinary UIDL and canonical widgets
\      (SECTIONS list, prompt, confirm dialog, status bar).
\    - Persists durably in the applet's home place (/conceptmap.txt)
\      through VREPL staged atomic replacement.
\    - Releases every managed handle and registered tile scorer on
\      shutdown via CMAP-CLOSE and CHIPLET-OWNER-RELEASE.
\
\  Entry: CONCEPTMAP-ENTRY ( desc -- )  for Desk
\         CONCEPTMAP-RUN   ( -- )       standalone
\ =====================================================================

PROVIDED akashic-tui-conceptmap

REQUIRE ../../app-desc.f
REQUIRE ../../app-shell.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../keys.f
REQUIRE ../../region.f
REQUIRE ../../widget.f
REQUIRE ../../widgets/list.f
REQUIRE ../../widgets/prompt.f
REQUIRE ../../widgets/dialog.f
REQUIRE ../../../knowledge/concept-map.f
REQUIRE ../../../runtime/chiplet-bridge.f
REQUIRE ../../../runtime/state-layout.f
REQUIRE ../../../utils/string.f
REQUIRE ../../../utils/fs/place-replace.f
REQUIRE ../../../utils/fs/vfs-access.f

\ =====================================================================
\  Constants and per-instance Desk state layout
\ =====================================================================

64  CONSTANT _CMA-MAX-CONCEPTS
256 CONSTANT _CMA-MAX-LINKS
8   CONSTANT _CMA-MAX-SUGG
360 CONSTANT _CMA-MAX-ROWS
192 CONSTANT _CMA-PROMPT-CAP
16384 CONSTANT _CMA-IO-CAP

0 CONSTANT _CMA-RK-HEADING
1 CONSTANT _CMA-RK-CONCEPT
2 CONSTANT _CMA-RK-SUGG
3 CONSTANT _CMA-RK-LINK
4 CONSTANT _CMA-RK-INERT

VARIABLE _CMA-CURRENT-STATE
0 _CMA-CURRENT-STATE !
VARIABLE _CMA-CURRENT-INSTANCE
0 _CMA-CURRENT-INSTANCE !

CMP-LAYOUT-BEGIN
_CMA-CURRENT-STATE CMP-CELL: _CMA-MAP-RAW
_CMA-CURRENT-STATE CMP-CELL: _CMA-MAP
_CMA-CURRENT-STATE CMP-CELL: _CMA-OID
_CMA-CURRENT-STATE CMP-CELL: _CMA-OGEN
_CMA-CURRENT-STATE CMP-CELL: _CMA-TARGET-ID
_CMA-CURRENT-STATE CMP-CELL: _CMA-LAST-REJ
_CMA-CURRENT-STATE CMP-CELL: _CMA-SUGG-N
_CMA-CURRENT-STATE _CMA-MAX-SUGG 8 * CMP-FIELD: _CMA-SUGG-IDS
_CMA-CURRENT-STATE _CMA-MAX-SUGG 8 * CMP-FIELD: _CMA-SUGG-SCR
_CMA-CURRENT-STATE CMP-CELL: _CMA-ROW-N
_CMA-CURRENT-STATE _CMA-MAX-ROWS 8 * CMP-FIELD: _CMA-ROW-KIND
_CMA-CURRENT-STATE _CMA-MAX-ROWS 8 * CMP-FIELD: _CMA-ROW-DATA
_CMA-CURRENT-STATE CMP-CELL: _CMA-DIRTY
_CMA-CURRENT-STATE CMP-CELL: _CMA-DISCARD-ARMED
_CMA-CURRENT-STATE CMP-CELL: _CMA-HOME-OK
_CMA-CURRENT-STATE CMP-CELL: _CMA-E-BODY
_CMA-CURRENT-STATE CMP-CELL: _CMA-E-TITLE
_CMA-CURRENT-STATE CMP-CELL: _CMA-E-STATE
_CMA-CURRENT-STATE CMP-CELL: _CMA-LIST
_CMA-CURRENT-STATE CMP-CELL: _CMA-LIST-RGN
_CMA-CURRENT-STATE CMP-CELL: _CMA-PROMPT
_CMA-CURRENT-STATE CMP-CELL: _CMA-PROMPT-RGN
_CMA-CURRENT-STATE LST-COLUMN-SIZE 2 * CMP-FIELD: _CMA-COLUMNS
_CMA-CURRENT-STATE _CMA-PROMPT-CAP CMP-FIELD: _CMA-PROMPT-BUF
_CMA-CURRENT-STATE VREPL-SIZE CMP-FIELD: _CMA-REPLACE
_CMA-CURRENT-STATE VFA-SCOPE-SIZE CMP-FIELD: _CMA-LOAD-SCOPE
_CMA-CURRENT-STATE 128 CMP-FIELD: _CMA-ST-BUF
_CMA-CURRENT-STATE CMP-CELL: _CMA-ST-U
_CMA-CURRENT-STATE 160 CMP-FIELD: _CMA-CELL0-BUF
_CMA-CURRENT-STATE CMP-CELL: _CMA-CELL0-U
_CMA-CURRENT-STATE 96 CMP-FIELD: _CMA-CELL1-BUF
_CMA-CURRENT-STATE CMP-CELL: _CMA-CELL1-U
CMP-LAYOUT-SIZE CONSTANT _CMA-STATE-SIZE

: _CMA-ACTIVATE  ( instance -- )
    DUP _CMA-CURRENT-INSTANCE !
    CINST-STATE _CMA-CURRENT-STATE ! ;

: _CMA-FILE$  ( -- a u )  S" /conceptmap.txt" ;

\ =====================================================================
\  Small string formatting helpers (per-instance scratch)
\ =====================================================================

: _CMA-ST-RST  ( -- )  0 _CMA-ST-U ! ;
: _CMA-ST+  ( a u -- )
    128 _CMA-ST-U @ - MIN 0 MAX
    DUP 0= IF 2DROP EXIT THEN
    DUP >R _CMA-ST-BUF _CMA-ST-U @ + SWAP MOVE R> _CMA-ST-U +! ;

: _CMA-C0-RST  ( -- )  0 _CMA-CELL0-U ! ;
: _CMA-C0+  ( a u -- )
    160 _CMA-CELL0-U @ - MIN 0 MAX
    DUP 0= IF 2DROP EXIT THEN
    DUP >R _CMA-CELL0-BUF _CMA-CELL0-U @ + SWAP MOVE R> _CMA-CELL0-U +! ;

: _CMA-C1-RST  ( -- )  0 _CMA-CELL1-U ! ;
: _CMA-C1+  ( a u -- )
    96 _CMA-CELL1-U @ - MIN 0 MAX
    DUP 0= IF 2DROP EXIT THEN
    DUP >R _CMA-CELL1-BUF _CMA-CELL1-U @ + SWAP MOVE R> _CMA-CELL1-U +! ;

: _CMA-REL$  ( rel -- a u )
    CASE
        CMAP-REL-ORBITS    OF S" orbits" ENDOF
        CMAP-REL-PART-OF   OF S" part-of" ENDOF
        CMAP-REL-DERIVES   OF S" derives" ENDOF
        CMAP-REL-CONTRASTS OF S" contrasts" ENDOF
        >R S" related" R>
    ENDCASE ;

\ =====================================================================
\  Status bar, suggestions, and sectioned row-map builder
\ =====================================================================

: _CMA-UPDATE-STATUS  ( -- )
    _CMA-E-TITLE @ ?DUP IF S" text" S" Concept Map" UTUI-SET-ATTR THEN
    _CMA-MAP @ 0= IF EXIT THEN
    _CMA-ST-RST
    _CMA-MAP @ CMAP-CONCEPT-COUNT NUM>STR _CMA-ST+
    S" c " _CMA-ST+
    _CMA-MAP @ CMAP-LINK-COUNT NUM>STR _CMA-ST+
    S" l | " _CMA-ST+
    CHIPLET-MANAGED? IF S" LM-1" ELSE S" local" THEN _CMA-ST+
    S"  | w=" _CMA-ST+
    0 _CMA-MAP @ CMAP-WEIGHT@ NUM>STR _CMA-ST+ S" ," _CMA-ST+
    1 _CMA-MAP @ CMAP-WEIGHT@ NUM>STR _CMA-ST+ S" ," _CMA-ST+
    2 _CMA-MAP @ CMAP-WEIGHT@ NUM>STR _CMA-ST+ S" ," _CMA-ST+
    3 _CMA-MAP @ CMAP-WEIGHT@ NUM>STR _CMA-ST+
    _CMA-DIRTY @ IF S"  *" _CMA-ST+ THEN
    _CMA-E-STATE @ ?DUP IF
        S" text" _CMA-ST-BUF _CMA-ST-U @ UTUI-SET-ATTR
    THEN ;

: _CMA-PUSH-ROW  ( kind data -- )
    _CMA-ROW-N @ _CMA-MAX-ROWS >= IF 2DROP EXIT THEN
    _CMA-ROW-N @ 8 * >R
    _CMA-ROW-DATA R@ + !
    _CMA-ROW-KIND R> + !
    1 _CMA-ROW-N +! ;

: _CMA-REFRESH-SUGG  ( -- )
    0 _CMA-SUGG-N !
    _CMA-MAP @ 0= IF EXIT THEN
    _CMA-MAP @ CMAP-CONCEPT-COUNT 2 < IF EXIT THEN
    _CMA-TARGET-ID @ DUP 1 < SWAP _CMA-MAP @ CMAP-CONCEPT-COUNT > OR IF
        1 _CMA-TARGET-ID !
    THEN
    _CMA-TARGET-ID @
    _CMA-SUGG-IDS _CMA-SUGG-SCR
    _CMA-MAX-SUGG
    _CMA-MAP @ CMAP-SUGGEST-LINKS
    0= IF _CMA-SUGG-N ! ELSE DROP 0 _CMA-SUGG-N ! THEN ;

: _CMA-REBUILD-ROWS  ( -- )
    0 _CMA-ROW-N !
    _CMA-MAP @ 0= IF EXIT THEN
    \ Section 0: CONCEPTS
    _CMA-RK-HEADING 0 _CMA-PUSH-ROW
    _CMA-MAP @ CMAP-CONCEPT-COUNT DUP 0= IF
        DROP _CMA-RK-INERT 0 _CMA-PUSH-ROW
    ELSE
        0 ?DO _CMA-RK-CONCEPT I 1+ _CMA-PUSH-ROW LOOP
    THEN
    \ Section 1: SUGGESTIONS
    _CMA-RK-HEADING 1 _CMA-PUSH-ROW
    _CMA-SUGG-N @ DUP 0= IF
        DROP _CMA-RK-INERT 1 _CMA-PUSH-ROW
    ELSE
        0 ?DO _CMA-RK-SUGG I _CMA-PUSH-ROW LOOP
    THEN
    \ Section 2: LINKS
    _CMA-RK-HEADING 2 _CMA-PUSH-ROW
    _CMA-MAP @ CMAP-LINK-COUNT DUP 0= IF
        DROP _CMA-RK-INERT 2 _CMA-PUSH-ROW
    ELSE
        0 ?DO _CMA-RK-LINK I _CMA-PUSH-ROW LOOP
    THEN
    _CMA-LIST @ ?DUP IF
        _CMA-ROW-N @ OVER LST-RECOUNT
        LST-REFRESH
    THEN
    _CMA-UPDATE-STATUS ;

: _CMA-SYNC-VIEW  ( -- )
    _CMA-REFRESH-SUGG
    _CMA-REBUILD-ROWS ;

\ =====================================================================
\  Canonical List callbacks (key, row flags, columns, select, open)
\ =====================================================================

: _CMA-ROW-KIND@  ( idx -- kind )
    DUP 0< OVER _CMA-ROW-N @ >= OR IF DROP _CMA-RK-INERT EXIT THEN
    8 * _CMA-ROW-KIND + @ ;

: _CMA-ROW-DATA@  ( idx -- data )
    DUP 0< OVER _CMA-ROW-N @ >= OR IF DROP 0 EXIT THEN
    8 * _CMA-ROW-DATA + @ ;

: _CMA-LST-KEY  ( index widget -- key )
    LST-CONTEXT@ _CMA-ACTIVATE
    DUP _CMA-ROW-KIND@ 1000 * SWAP _CMA-ROW-DATA@ + 1+ ;

: _CMA-LST-ROW-FLAGS  ( index widget -- flags )
    LST-CONTEXT@ _CMA-ACTIVATE
    _CMA-ROW-KIND@ CASE
        _CMA-RK-HEADING OF LST-ROW-SECTION ENDOF
        _CMA-RK-INERT   OF LST-ROW-INERT ENDOF
        >R 0 R>
    ENDCASE ;

: _CMA-HEADING-TEXT  ( sec -- a u )
    CASE
        0 OF S" CONCEPTS" ENDOF
        1 OF S" SUGGESTIONS" ENDOF
        >R S" LINKS" R>
    ENDCASE ;

: _CMA-INERT-TEXT  ( sec -- a u )
    CASE
        0 OF S" No concepts yet (press Ctrl+N to add)" ENDOF
        1 OF S" No link suggestions (select a concept with 2+ concepts)" ENDOF
        >R S" No accepted links yet" R>
    ENDCASE ;

VARIABLE _CMAF-IDX
VARIABLE _CMAF-SRC
VARIABLE _CMAF-DST
VARIABLE _CMAF-REL
VARIABLE _CMAF-W

: _CMA-FIELD-COL0  ( idx -- a u )
    DUP _CMA-ROW-KIND@ CASE
        _CMA-RK-HEADING OF _CMA-ROW-DATA@ _CMA-HEADING-TEXT ENDOF
        _CMA-RK-INERT   OF _CMA-ROW-DATA@ _CMA-INERT-TEXT ENDOF
        _CMA-RK-CONCEPT OF
            _CMA-ROW-DATA@ _CMA-MAP @ CMAP-CONCEPT-TITLE@
        ENDOF
        _CMA-RK-SUGG OF
            _CMA-C0-RST
            S" -> " _CMA-C0+
            _CMA-ROW-DATA@ 8 * _CMA-SUGG-IDS + @
            _CMA-MAP @ CMAP-CONCEPT-TITLE@ _CMA-C0+
            _CMA-CELL0-BUF _CMA-CELL0-U @
        ENDOF
        _CMA-RK-LINK OF
            _CMA-C0-RST
            _CMA-ROW-DATA@ _CMA-MAP @ CMAP-LINK@ IF
                DROP _CMAF-W ! _CMAF-REL ! _CMAF-DST ! _CMAF-SRC !
                _CMAF-SRC @ _CMA-MAP @ CMAP-CONCEPT-TITLE@ _CMA-C0+
                S"  <-> " _CMA-C0+
                _CMAF-DST @ _CMA-MAP @ CMAP-CONCEPT-TITLE@ _CMA-C0+
            ELSE
                2DROP 2DROP DROP
            THEN
            _CMA-CELL0-BUF _CMA-CELL0-U @
        ENDOF
        >R DROP S" " R>
    ENDCASE ;

: _CMA-FIELD-COL1  ( idx -- a u )
    DUP _CMA-ROW-KIND@ CASE
        _CMA-RK-CONCEPT OF
            _CMA-ROW-DATA@ _CMAF-IDX !
            _CMA-C1-RST
            S" #" _CMA-C1+ _CMAF-IDX @ NUM>STR _CMA-C1+
            S"  deg=" _CMA-C1+ _CMAF-IDX @ _CMA-MAP @ CMAP-DEGREE NUM>STR _CMA-C1+
            _CMAF-IDX @ _CMA-MAP @ CMAP-CONCEPT-HANDLE@ IF
                S"  LM-1" _CMA-C1+
            ELSE
                S"  local" _CMA-C1+
            THEN
            _CMAF-IDX @ _CMA-TARGET-ID @ = IF S"  *" _CMA-C1+ THEN
            _CMA-CELL1-BUF _CMA-CELL1-U @
        ENDOF
        _CMA-RK-SUGG OF
            _CMA-ROW-DATA@ _CMAF-IDX !
            _CMA-C1-RST
            S" score " _CMA-C1+
            _CMAF-IDX @ 8 * _CMA-SUGG-SCR + @ NUM>STR _CMA-C1+
            _CMA-CELL1-BUF _CMA-CELL1-U @
        ENDOF
        _CMA-RK-LINK OF
            _CMA-C1-RST
            _CMA-ROW-DATA@ _CMA-MAP @ CMAP-LINK@ IF
                DROP _CMAF-W ! _CMAF-REL ! 2DROP
                _CMAF-REL @ _CMA-REL$ _CMA-C1+
                S"  (" _CMA-C1+ _CMAF-W @ NUM>STR _CMA-C1+ S" )" _CMA-C1+
            ELSE
                2DROP 2DROP DROP
            THEN
            _CMA-CELL1-BUF _CMA-CELL1-U @
        ENDOF
        >R DROP S" " R>
    ENDCASE ;

: _CMA-LST-FIELD  ( index column widget -- addr len )
    LST-CONTEXT@ _CMA-ACTIVATE
    0= IF _CMA-FIELD-COL0 ELSE _CMA-FIELD-COL1 THEN ;

\ =====================================================================
\  Interactive operations: add concept, accept/reject suggestion, feedback
\ =====================================================================

: CONCEPTMAP-ADD-CONCEPT  ( title-a title-u text-a text-u -- id|0 status )
    _CMA-MAP @ 0= IF 2DROP 2DROP 0 CMAP-S-CLOSED EXIT THEN
    2>R S" " 0 2R> _CMA-MAP @ CMAP-CONCEPT-ADD
    DUP CMAP-S-OK = IF
        OVER _CMA-TARGET-ID !
        -1 _CMA-DIRTY !
        _CMA-SYNC-VIEW
    THEN ;

VARIABLE _CMAA-CID
VARIABLE _CMAA-SCR
VARIABLE _CMAA-NEG

: _CMA-PICK-CONTRAST  ( accepted-id -- neg-id|0 )
    _CMA-LAST-REJ @ DUP 0> IF
        DUP 2 PICK <> OVER _CMA-TARGET-ID @ <> AND IF NIP EXIT THEN
    THEN
    DROP
    _CMA-SUGG-N @ 0 ?DO
        I 8 * _CMA-SUGG-IDS + @
        DUP 2 PICK <> OVER _CMA-TARGET-ID @ <> AND IF
            NIP UNLOOP EXIT
        THEN
        DROP
    LOOP
    DROP 0 ;

: CONCEPTMAP-ACCEPT-SUGGESTION  ( sugg-idx -- status )
    _CMA-MAP @ 0= IF DROP CMAP-S-CLOSED EXIT THEN
    DUP 0< OVER _CMA-SUGG-N @ >= OR IF DROP CMAP-S-NOT-FOUND EXIT THEN
    DUP 8 * _CMA-SUGG-IDS + @ _CMAA-CID !
    8 * _CMA-SUGG-SCR + @ _CMAA-SCR !
    _CMA-TARGET-ID @ _CMAA-CID @ CMAP-REL-RELATED _CMAA-SCR @ TRUE
    _CMA-MAP @ CMAP-LINK-ADD
    DUP CMAP-S-OK <> IF EXIT THEN
    DROP
    _CMAA-CID @ _CMA-PICK-CONTRAST ?DUP IF
        _CMAA-NEG !
        _CMA-TARGET-ID @ _CMAA-CID @ _CMAA-NEG @ _CMA-MAP @ CMAP-FEEDBACK 2DROP
    THEN
    0 _CMA-LAST-REJ !
    -1 _CMA-DIRTY !
    _CMA-SYNC-VIEW
    CMAP-S-OK ;

: CONCEPTMAP-REJECT-SUGGESTION  ( sugg-idx -- status )
    _CMA-MAP @ 0= IF DROP CMAP-S-CLOSED EXIT THEN
    DUP 0< OVER _CMA-SUGG-N @ >= OR IF DROP CMAP-S-NOT-FOUND EXIT THEN
    8 * _CMA-SUGG-IDS + @ _CMAA-NEG !
    _CMAA-NEG @ _CMA-LAST-REJ !
    _CMA-SUGG-N @ 0 ?DO
        I 8 * _CMA-SUGG-IDS + @ DUP _CMAA-NEG @ <> IF
            _CMA-TARGET-ID @ SWAP _CMAA-NEG @ _CMA-MAP @ CMAP-FEEDBACK 2DROP
            LEAVE
        ELSE
            DROP
        THEN
    LOOP
    -1 _CMA-DIRTY !
    _CMA-SYNC-VIEW
    CMAP-S-OK ;

: _CMA-LST-SELECT  ( index widget -- )
    LST-CONTEXT@ _CMA-ACTIVATE
    DUP _CMA-ROW-KIND@ _CMA-RK-CONCEPT = IF
        _CMA-ROW-DATA@ DUP _CMA-TARGET-ID @ <> IF
            _CMA-TARGET-ID !
            0 _CMA-LAST-REJ !
            _CMA-SYNC-VIEW
        ELSE
            DROP
        THEN
    ELSE
        DROP
    THEN ;

: _CMA-LST-OPEN  ( index widget -- )
    LST-CONTEXT@ _CMA-ACTIVATE
    DUP _CMA-ROW-KIND@ CASE
        _CMA-RK-CONCEPT OF
            _CMA-ROW-DATA@ _CMA-TARGET-ID !
            0 _CMA-LAST-REJ !
            _CMA-SYNC-VIEW
        ENDOF
        _CMA-RK-SUGG OF
            _CMA-ROW-DATA@ CONCEPTMAP-ACCEPT-SUGGESTION 0= IF
                S" Link accepted and weights updated" 1800 ASHELL-TOAST
            THEN
        ENDOF
        >R DROP R>
    ENDCASE ;

\ =====================================================================
\  Durable persistence (/conceptmap.txt via VREPL atomic replacement)
\ =====================================================================

VARIABLE _CMAS-BUF
VARIABLE _CMAS-U
VARIABLE _CMAS-SRC
VARIABLE _CMAS-DST
VARIABLE _CMAS-REL
VARIABLE _CMAS-W

: _CMAS-EMIT  ( c -- )
    _CMAS-U @ _CMA-IO-CAP >= IF DROP EXIT THEN
    _CMAS-BUF @ _CMAS-U @ + C!  1 _CMAS-U +! ;

: _CMAS-TYPE  ( a u -- )
    _CMA-IO-CAP _CMAS-U @ - MIN 0 MAX
    DUP 0= IF 2DROP EXIT THEN
    DUP >R _CMAS-BUF @ _CMAS-U @ + SWAP MOVE R> _CMAS-U +! ;

: _CMAS-CLEAN-TYPE  ( a u -- )
    0 ?DO
        DUP I + C@
        DUP 10 = OVER 13 = OR OVER [CHAR] | = OR IF DROP 32 THEN
        _CMAS-EMIT
    LOOP
    DROP ;

: _CMA-SAVE  ( -- ok? )
    _CMA-MAP @ 0= IF FALSE EXIT THEN
    _CMA-HOME-OK @ 0= IF FALSE EXIT THEN
    _CMA-IO-CAP ALLOCATE IF DROP FALSE EXIT THEN _CMAS-BUF !
    0 _CMAS-U !
    \ Weights line: W w0 w1 w2 w3
    S" W " _CMAS-TYPE
    0 _CMA-MAP @ CMAP-WEIGHT@ NUM>STR _CMAS-TYPE 32 _CMAS-EMIT
    1 _CMA-MAP @ CMAP-WEIGHT@ NUM>STR _CMAS-TYPE 32 _CMAS-EMIT
    2 _CMA-MAP @ CMAP-WEIGHT@ NUM>STR _CMAS-TYPE 32 _CMAS-EMIT
    3 _CMA-MAP @ CMAP-WEIGHT@ NUM>STR _CMAS-TYPE 10 _CMAS-EMIT
    \ Concepts: C rev|title|uri
    _CMA-MAP @ CMAP-CONCEPT-COUNT 0 ?DO
        S" C " _CMAS-TYPE
        I 1+ _CMA-MAP @ CMAP-CONCEPT-REV@ NUM>STR _CMAS-TYPE
        [CHAR] | _CMAS-EMIT
        I 1+ _CMA-MAP @ CMAP-CONCEPT-TITLE@ _CMAS-CLEAN-TYPE
        [CHAR] | _CMAS-EMIT
        I 1+ _CMA-MAP @ CMAP-CONCEPT-URI@ _CMAS-CLEAN-TYPE
        10 _CMAS-EMIT
    LOOP
    \ Links: L src dst rel weight
    _CMA-MAP @ CMAP-LINK-COUNT 0 ?DO
        I _CMA-MAP @ CMAP-LINK@ IF
            DROP _CMAS-W ! _CMAS-REL ! _CMAS-DST ! _CMAS-SRC !
            S" L " _CMAS-TYPE
            _CMAS-SRC @ NUM>STR _CMAS-TYPE 32 _CMAS-EMIT
            _CMAS-DST @ NUM>STR _CMAS-TYPE 32 _CMAS-EMIT
            _CMAS-REL @ NUM>STR _CMAS-TYPE 32 _CMAS-EMIT
            _CMAS-W @ NUM>STR _CMAS-TYPE 10 _CMAS-EMIT
        ELSE
            2DROP 2DROP DROP
        THEN
    LOOP
    _CMAS-BUF @ _CMAS-U @ _CMA-REPLACE VREPL-REPLACE
    _CMAS-BUF @ FREE
    0= DUP IF 0 _CMA-DIRTY ! _CMA-UPDATE-STATUS THEN ;

\ Parse signed integer from ( a u -- n rest-a rest-u ok? )
VARIABLE _CMAP-NEG
VARIABLE _CMAP-ACC
: _CMA-PARSE-INT  ( a u -- n a' u' ok? )
    BEGIN DUP 0> IF OVER C@ 32 = ELSE 0 THEN WHILE 1 /STRING REPEAT
    DUP 0= IF 0 ROT ROT FALSE EXIT THEN
    0 _CMAP-NEG ! 0 _CMAP-ACC !
    OVER C@ [CHAR] - = IF -1 _CMAP-NEG ! 1 /STRING THEN
    DUP 0= IF 0 ROT ROT FALSE EXIT THEN
    OVER C@ DUP [CHAR] 0 < SWAP [CHAR] 9 > OR IF 0 ROT ROT FALSE EXIT THEN
    BEGIN
        DUP 0> IF OVER C@ DUP [CHAR] 0 >= SWAP [CHAR] 9 <= AND ELSE 0 THEN
    WHILE
        OVER C@ [CHAR] 0 - _CMAP-ACC @ 10 * + _CMAP-ACC !
        1 /STRING
    REPEAT
    _CMAP-ACC @ _CMAP-NEG @ IF NEGATE THEN -ROT TRUE ;

\ Split string at first '|' -> ( head-a head-u tail-a tail-u )
VARIABLE _CMASP-A
VARIABLE _CMASP-U
: _CMA-SPLIT-BAR  ( a u -- head-a head-u tail-a tail-u )
    _CMASP-U ! _CMASP-A !
    _CMASP-U @ 0 ?DO
        _CMASP-A @ I + C@ [CHAR] | = IF
            _CMASP-A @ I
            _CMASP-A @ I + 1+
            _CMASP-U @ I - 1-
            UNLOOP EXIT
        THEN
    LOOP
    _CMASP-A @ _CMASP-U @ _CMASP-A @ _CMASP-U @ + 0 ;

VARIABLE _CMAL-REV
VARIABLE _CMAL-TA
VARIABLE _CMAL-TU
VARIABLE _CMAL-UA
VARIABLE _CMAL-UU
VARIABLE _CMAL-S
VARIABLE _CMAL-D
VARIABLE _CMAL-R

: _CMA-PARSE-LINE  ( a u -- )
    DUP 3 < IF 2DROP EXIT THEN
    OVER C@ CASE
        [CHAR] W OF
            2 /STRING
            _CMA-PARSE-INT 0= IF DROP 2DROP EXIT THEN
            >R _CMA-PARSE-INT 0= IF DROP 2DROP R> DROP EXIT THEN
            >R _CMA-PARSE-INT 0= IF DROP 2DROP R> R> 2DROP EXIT THEN
            >R _CMA-PARSE-INT 0= IF DROP 2DROP R> R> R> 2DROP DROP EXIT THEN
            NIP NIP
            3 _CMA-MAP @ CMAP-WEIGHT! DROP
            R> 2 _CMA-MAP @ CMAP-WEIGHT! DROP
            R> 1 _CMA-MAP @ CMAP-WEIGHT! DROP
            R> 0 _CMA-MAP @ CMAP-WEIGHT! DROP
        ENDOF
        [CHAR] C OF
            2 /STRING
            _CMA-SPLIT-BAR 2>R
            _CMA-PARSE-INT IF _CMAL-REV ! 2DROP ELSE DROP 2DROP 0 _CMAL-REV ! THEN
            2R> _CMA-SPLIT-BAR _CMAL-UU ! _CMAL-UA ! _CMAL-TU ! _CMAL-TA !
            _CMAL-TU @ 0> IF
                _CMAL-TA @ _CMAL-TU @ _CMAL-UA @ _CMAL-UU @ _CMAL-REV @
                _CMAL-TA @ _CMAL-TU @ _CMA-MAP @ CMAP-CONCEPT-ADD 2DROP
            THEN
        ENDOF
        [CHAR] L OF
            2 /STRING
            _CMA-PARSE-INT 0= IF DROP 2DROP EXIT THEN _CMAL-S !
            _CMA-PARSE-INT 0= IF DROP 2DROP EXIT THEN _CMAL-D !
            _CMA-PARSE-INT 0= IF DROP 2DROP EXIT THEN _CMAL-R !
            _CMA-PARSE-INT 0= IF DROP 2DROP EXIT THEN
            NIP NIP
            _CMAL-S @ _CMAL-D @ _CMAL-R @ ROT TRUE _CMA-MAP @ CMAP-LINK-ADD DROP
        ENDOF
        >R 2DROP R>
    ENDCASE ;

VARIABLE _CMAR-BUF
VARIABLE _CMAR-U
VARIABLE _CMAR-OK

: _CMA-READ-BODY  ( -- )
    0 _CMAR-OK !
    _CMA-REPLACE VREPL-TARGET$ VFS-FF-READ _CMA-LOAD-SCOPE VFA-SCOPE-OPEN?
    IF DROP EXIT THEN
    _CMAR-BUF @ _CMA-IO-CAP ROT VFA-READ-FILE?
    IF DROP EXIT THEN
    _CMAR-U !
    -1 _CMAR-OK ! ;

VARIABLE _CMAP-CUR
VARIABLE _CMAP-END
VARIABLE _CMAP-BOL

: _CMA-LOAD-BUFFER  ( addr len -- )
    OVER + _CMAP-END !
    DUP _CMAP-CUR ! _CMAP-BOL !
    BEGIN _CMAP-CUR @ _CMAP-END @ < WHILE
        _CMAP-CUR @ C@ 10 = IF
            _CMAP-BOL @ _CMAP-CUR @ OVER -
            DUP 0> IF
                2DUP + 1- C@ 13 = IF 1- THEN
            THEN
            _CMA-PARSE-LINE
            _CMAP-CUR @ 1+ _CMAP-BOL !
        THEN
        1 _CMAP-CUR +!
    REPEAT
    _CMAP-BOL @ _CMAP-CUR @ OVER -
    DUP 0> IF _CMA-PARSE-LINE ELSE 2DROP THEN ;

: _CMA-RESET-MAP  ( -- ok? )
    _CMA-MAP @ ?DUP IF CMAP-CLOSE DROP 0 _CMA-MAP ! THEN
    _CMA-MAP-RAW @ ?DUP IF FREE 0 _CMA-MAP-RAW ! THEN
    _CMA-MAX-CONCEPTS _CMA-MAX-LINKS CMAP-MEASURE
    DUP 64 + ALLOCATE IF 2DROP FALSE EXIT THEN
    DUP _CMA-MAP-RAW !
    SWAP _CMA-MAX-CONCEPTS _CMA-MAX-LINKS
    _CMA-OID @ _CMA-OGEN @ CMAP-INIT
    0<> IF
        DROP _CMA-MAP-RAW @ FREE 0 _CMA-MAP-RAW ! FALSE EXIT
    THEN
    _CMA-MAP !
    1 _CMA-TARGET-ID !
    0 _CMA-LAST-REJ !
    0 _CMA-SUGG-N !
    TRUE ;

: _CMA-LOAD  ( -- ok? )
    _CMA-HOME-OK @ 0= IF FALSE EXIT THEN
    _CMA-REPLACE VREPL-RECOVER DROP
    _CMA-IO-CAP ALLOCATE IF DROP FALSE EXIT THEN _CMAR-BUF !
    0 _CMAR-U ! 0 _CMAR-OK !
    ['] _CMA-READ-BODY _CMA-LOAD-SCOPE VFA-SCOPE-CALL OR IF
        0 _CMAR-OK !
    THEN
    _CMAR-OK @ IF
        _CMA-RESET-MAP IF
            _CMAR-BUF @ _CMAR-U @ _CMA-LOAD-BUFFER
            0 _CMA-DIRTY !
            _CMA-SYNC-VIEW
        ELSE
            0 _CMAR-OK !
        THEN
    THEN
    _CMAR-BUF @ FREE
    _CMAR-OK @ ;

\ =====================================================================
\  Non-blocking New Concept prompt
\ =====================================================================

: _CMA-PROMPT-SUBMIT  ( text-a text-u widget -- )
    DROP
    _CMA-PROMPT @ ?DUP IF PRM-HIDE THEN
    DUP 0= IF 2DROP EXIT THEN
    _CMA-SPLIT-BAR
    CONCEPTMAP-ADD-CONCEPT 0= IF
        DROP S" Concept added" 1500 ASHELL-TOAST
    ELSE
        DROP S" Could not add concept" 1800 ASHELL-TOAST-ERROR
    THEN ;

: _CMA-PROMPT-CANCEL  ( widget -- )
    DROP _CMA-PROMPT @ ?DUP IF PRM-HIDE THEN ;

: _CMA-OPEN-NEW-PROMPT  ( -- )
    _CMA-PROMPT @ 0= IF EXIT THEN
    S" Concept (Title | notes): " S" " _CMA-PROMPT @ PRM-SHOW ;

\ =====================================================================
\  UIDL menu / shortcut actions
\ =====================================================================

: _CMA-DO-NEW  ( elem -- )  DROP _CMA-OPEN-NEW-PROMPT ;

: _CMA-DO-SUGGEST  ( elem -- )
    DROP _CMA-SYNC-VIEW
    S" Suggestions refreshed" 1400 ASHELL-TOAST ;

: _CMA-DO-ACCEPT  ( elem -- )
    DROP
    _CMA-LIST @ 0= IF EXIT THEN
    _CMA-LIST @ LST-SELECTED DUP 0< IF DROP EXIT THEN
    DUP _CMA-ROW-KIND@ _CMA-RK-SUGG <> IF
        DROP
        _CMA-SUGG-N @ 0> IF
            0 CONCEPTMAP-ACCEPT-SUGGESTION 0= IF
                S" Top suggestion accepted" 1600 ASHELL-TOAST
            THEN
        ELSE
            S" No suggestion to accept" 1600 ASHELL-TOAST-WARNING
        THEN
        EXIT
    THEN
    _CMA-ROW-DATA@ CONCEPTMAP-ACCEPT-SUGGESTION 0= IF
        S" Link accepted and weights updated" 1800 ASHELL-TOAST
    THEN ;

: _CMA-DO-REJECT  ( elem -- )
    DROP
    _CMA-LIST @ 0= IF EXIT THEN
    _CMA-LIST @ LST-SELECTED DUP 0< IF DROP EXIT THEN
    DUP _CMA-ROW-KIND@ _CMA-RK-SUGG <> IF
        DROP
        _CMA-SUGG-N @ 0> IF
            0 CONCEPTMAP-REJECT-SUGGESTION 0= IF
                S" Top suggestion rejected" 1600 ASHELL-TOAST
            THEN
        ELSE
            S" No suggestion to reject" 1600 ASHELL-TOAST-WARNING
        THEN
        EXIT
    THEN
    _CMA-ROW-DATA@ CONCEPTMAP-REJECT-SUGGESTION 0= IF
        S" Suggestion rejected and weights updated" 1800 ASHELL-TOAST
    THEN ;

: _CMA-DO-RESET-WEIGHTS  ( elem -- )
    DROP
    _CMA-MAP @ ?DUP IF
        CMAP-RESET-WEIGHTS DROP
        -1 _CMA-DIRTY !
        _CMA-SYNC-VIEW
        S" Scorer weights reset to defaults" 1600 ASHELL-TOAST
    THEN ;

: _CMA-DO-SAVE  ( elem -- )
    DROP
    _CMA-SAVE IF
        S" Concept map saved" 1500 ASHELL-TOAST
    ELSE
        S" Could not save concept map" 1800 ASHELL-TOAST-ERROR
    THEN ;

: _CMA-RELOAD-CONFIRMED  ( confirmed? ctx -- )
    _CMA-ACTIVATE
    IF _CMA-LOAD IF S" Concept map reloaded" 1500 ASHELL-TOAST THEN THEN ;

: _CMA-DO-RELOAD  ( elem -- )
    DROP
    _CMA-DIRTY @ 0= IF
        _CMA-LOAD IF S" Concept map reloaded" 1500 ASHELL-TOAST THEN EXIT
    THEN
    S" Reload concept map and discard unsaved changes?" S" Reload"
    ['] _CMA-RELOAD-CONFIRMED _CMA-CURRENT-INSTANCE @ DLG-CONFIRM DROP ;

: _CMA-DO-QUIT  ( elem -- )  DROP ASHELL-QUIT ;

: _CMA-DO-ABOUT  ( elem -- )
    DROP
    S" Study Concept Map keeps concepts on LM-1 managed data and suggests links through score-guided search."
    DLG-INFO DROP ;

\ =====================================================================
\  Applet lifecycle callbacks & Desk descriptor
\ =====================================================================

: _CMA-COLUMNS-INIT  ( -- )
    _CMA-COLUMNS LST-COLUMN-SIZE 2 * 0 FILL
    LST-TEXT-COLUMN _CMA-COLUMNS LST-COLUMN-KIND + !
    0 _CMA-COLUMNS LST-COLUMN-WIDTH + !
    LST-TEXT-COLUMN _CMA-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-KIND + !
    30 _CMA-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-WIDTH + ! ;

: _CMA-HOME-INIT  ( -- )
    0 _CMA-HOME-OK !
    _CMA-CURRENT-INSTANCE @ CINST-HOME DUP 0= IF DROP EXIT THEN
    DUP PLACE-VFS _CMA-LOAD-SCOPE VFA-SCOPE-INIT IF DROP EXIT THEN
    _CMA-FILE$ OVER DUP PLACE-WRITABLE? _CMA-REPLACE PLACE-VREPL!
    NIP 0= IF -1 _CMA-HOME-OK ! THEN ;

: CONCEPTMAP-INIT-CB  ( instance -- )
    _CMA-ACTIVATE
    0 _CMA-MAP-RAW ! 0 _CMA-MAP ! 0 _CMA-DIRTY ! 0 _CMA-DISCARD-ARMED !
    0 _CMA-ROW-N ! 0 _CMA-SUGG-N ! 1 _CMA-TARGET-ID ! 0 _CMA-LAST-REJ !
    0 _CMA-LIST ! 0 _CMA-LIST-RGN ! 0 _CMA-PROMPT ! 0 _CMA-PROMPT-RGN !
    _CMA-CURRENT-INSTANCE @ CINST.ID @ DUP 1 < IF DROP 1 THEN _CMA-OID !
    _CMA-CURRENT-INSTANCE @ CINST.GENERATION @ DUP 1 < IF DROP 1 THEN _CMA-OGEN !
    S" save"          ['] _CMA-DO-SAVE          UTUI-DO!
    S" reload"        ['] _CMA-DO-RELOAD        UTUI-DO!
    S" new-concept"   ['] _CMA-DO-NEW           UTUI-DO!
    S" suggest"       ['] _CMA-DO-SUGGEST       UTUI-DO!
    S" accept"        ['] _CMA-DO-ACCEPT        UTUI-DO!
    S" reject"        ['] _CMA-DO-REJECT        UTUI-DO!
    S" reset-weights" ['] _CMA-DO-RESET-WEIGHTS UTUI-DO!
    S" quit"          ['] _CMA-DO-QUIT          UTUI-DO!
    S" about"         ['] _CMA-DO-ABOUT         UTUI-DO!
    S" cmap-body"  UTUI-BY-ID _CMA-E-BODY !
    S" sbar-title" UTUI-BY-ID _CMA-E-TITLE !
    S" sbar-state" UTUI-BY-ID _CMA-E-STATE !
    _CMA-HOME-INIT
    _CMA-RESET-MAP DROP
    _CMA-E-BODY @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW
        DUP _CMA-LIST-RGN !
        ['] _CMA-LST-KEY ['] _CMA-LST-FIELD LST-NEW DUP _CMA-LIST !
        _CMA-COLUMNS-INIT
        _CMA-COLUMNS 2 OVER LST-COLUMNS!
        ['] _CMA-LST-ROW-FLAGS OVER LST-ROW-FLAGS!
        ['] _CMA-LST-SELECT OVER LST-ON-SELECT
        ['] _CMA-LST-OPEN OVER LST-ON-OPEN
        _CMA-CURRENT-INSTANCE @ OVER LST-CONTEXT!
        DUP _CMA-E-BODY @ UTUI-WIDGET-SET
        _CMA-E-BODY @ UTUI-FOCUS!
        DROP
        _CMA-LIST-RGN @ RGN-ROW _CMA-LIST-RGN @ RGN-H + 1- 0 MAX
        _CMA-LIST-RGN @ RGN-COL 1 _CMA-LIST-RGN @ RGN-W 1 MAX RGN-NEW
        DUP _CMA-PROMPT-RGN !
        _CMA-PROMPT-BUF _CMA-PROMPT-CAP PRM-NEW DUP _CMA-PROMPT !
        ['] _CMA-PROMPT-SUBMIT OVER PRM-ON-SUBMIT
        ['] _CMA-PROMPT-CANCEL OVER PRM-ON-CANCEL
        DROP
    THEN
    _CMA-LOAD DROP
    _CMA-SYNC-VIEW ;

: CONCEPTMAP-EVENT-CB  ( event instance -- consumed? )
    _CMA-ACTIVATE
    _CMA-PROMPT @ ?DUP IF
        DUP PRM-ACTIVE? IF
            WDG-HANDLE EXIT
        THEN
        DROP
    THEN
    DUP @ KEY-T-CHAR = IF
        DUP 16 + @ 0= IF
            DUP 8 + @ CASE
                [CHAR] a OF DROP 0 _CMA-DO-ACCEPT -1 EXIT ENDOF
                [CHAR] x OF DROP 0 _CMA-DO-REJECT -1 EXIT ENDOF
            ENDCASE
        THEN
    THEN
    DROP 0 ;

: CONCEPTMAP-TICK-CB  ( instance -- )  DROP ;

: CONCEPTMAP-PAINT-CB  ( instance -- )
    _CMA-ACTIVATE
    _CMA-PROMPT @ ?DUP 0= IF EXIT THEN
    DUP PRM-ACTIVE? 0= IF DROP EXIT THEN DROP
    _CMA-LIST-RGN @ ?DUP IF
        DUP RGN-ROW OVER RGN-H + 1- 0 MAX
        OVER RGN-COL 1 3 PICK RGN-W 1 MAX
        _CMA-PROMPT @ PRM-SET-BOUNDS DROP
    THEN
    _CMA-PROMPT @ WDG-DRAW ;

: _CMA-CLOSE-CONFIRMED  ( confirmed? ctx -- )
    _CMA-ACTIVATE IF -1 _CMA-DISCARD-ARMED ! ASHELL-QUIT THEN ;

: CONCEPTMAP-REQUEST-CLOSE-CB  ( reason instance -- decision )
    _CMA-ACTIVATE DROP
    _CMA-DIRTY @ 0= IF APP-CLOSE-D-ALLOW EXIT THEN
    _CMA-DISCARD-ARMED @ IF
        0 _CMA-DISCARD-ARMED ! APP-CLOSE-D-ALLOW EXIT
    THEN
    S" Close Concept Map and discard unsaved changes?" S" Close"
    ['] _CMA-CLOSE-CONFIRMED _CMA-CURRENT-INSTANCE @ DLG-CONFIRM
    IF APP-CLOSE-D-DEFER ELSE APP-CLOSE-D-CANCEL THEN ;

: CONCEPTMAP-SHUTDOWN-CB  ( instance -- )
    _CMA-ACTIVATE
    _CMA-MAP @ ?DUP IF CMAP-CLOSE DROP 0 _CMA-MAP ! THEN
    _CMA-OID @ _CMA-OGEN @ CHIPLET-OWNER-RELEASE DROP
    _CMA-MAP-RAW @ ?DUP IF FREE 0 _CMA-MAP-RAW ! THEN
    _CMA-E-BODY @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    _CMA-LIST @ ?DUP IF LST-FREE 0 _CMA-LIST ! THEN
    _CMA-LIST-RGN @ ?DUP IF RGN-FREE 0 _CMA-LIST-RGN ! THEN
    _CMA-PROMPT @ ?DUP IF PRM-FREE 0 _CMA-PROMPT ! THEN
    _CMA-PROMPT-RGN @ ?DUP IF RGN-FREE 0 _CMA-PROMPT-RGN ! THEN
    _CMA-HOME-OK @ IF _CMA-REPLACE VREPL-FINI DROP THEN
    0 _CMA-HOME-OK ! ;

: CONCEPTMAP-MAP@  ( instance -- map|0 )
    _CMA-ACTIVATE _CMA-MAP @ ;

CREATE CONCEPTMAP-COMP-DESC COMP-DESC ALLOT

: _CMA-COMP-SETUP  ( -- )
    CONCEPTMAP-COMP-DESC COMP-DESC-INIT
    PLACES-NEED-HOME CONCEPTMAP-COMP-DESC COMP.PLACE-NEEDS !
    S" org.akashic.conceptmap"
    CONCEPTMAP-COMP-DESC COMP.ID-U ! CONCEPTMAP-COMP-DESC COMP.ID-A !
    S" 0.1.0"
    CONCEPTMAP-COMP-DESC COMP.VERSION-U ! CONCEPTMAP-COMP-DESC COMP.VERSION-A !
    _CMA-STATE-SIZE CONCEPTMAP-COMP-DESC COMP.STATE-SIZE ! ;

: CONCEPTMAP-ENTRY  ( desc -- )
    _CMA-COMP-SETUP
    DUP APP-DESC-INIT
    CONCEPTMAP-COMP-DESC OVER APP.COMP-DESC !
    ['] CONCEPTMAP-INIT-CB OVER APP.INIT-XT !
    ['] CONCEPTMAP-EVENT-CB OVER APP.EVENT-XT !
    ['] CONCEPTMAP-TICK-CB OVER APP.TICK-XT !
    ['] CONCEPTMAP-PAINT-CB OVER APP.PAINT-XT !
    ['] CONCEPTMAP-SHUTDOWN-CB OVER APP.SHUTDOWN-XT !
    ['] _CMA-ACTIVATE OVER APP.ACTIVATE-XT !
    ['] CONCEPTMAP-REQUEST-CLOSE-CB OVER APP.REQUEST-CLOSE-XT !
    S" tui/applets/conceptmap/conceptmap.uidl"
    ROT DUP >R APP.UIDL-FILE-U ! R@ APP.UIDL-FILE-A !
    0 R@ APP.WIDTH ! 0 R@ APP.HEIGHT !
    S" Concept Map" R@ APP.TITLE-U ! R> APP.TITLE-A ! ;

CREATE CONCEPTMAP-DESC APP-DESC ALLOT

: CONCEPTMAP-RUN  ( -- )
    CONCEPTMAP-DESC CONCEPTMAP-ENTRY
    CONCEPTMAP-DESC ASHELL-RUN ;
