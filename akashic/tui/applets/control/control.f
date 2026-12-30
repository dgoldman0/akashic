\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Control's command line, result selection and Desk lifecycle. The
\ optional language provider attaches to the same per-instance history.

PROVIDED akashic-tui-control

REQUIRE ../../app-desc.f
REQUIRE ../../app-shell.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../keys.f
REQUIRE ../../region.f
REQUIRE ../../widget.f
REQUIRE ../../widgets/list.f
REQUIRE terminal.f

: _CON-STATUS  ( -- )
    _CON-ST-RST
    _CON-PROMPT-XT @ IF S" Enter submit   Esc back" ELSE
        UTUI-FOCUS _CON-E-ENTRY @ = IF S" Up/Down history   Tab complete"
        ELSE S" Enter open   Ctrl+E type   F5 refresh" THEN
    THEN _CON-ST+
    _CON-NOMEM @ IF _CON-ST-RST S" History incomplete. Out of memory." _CON-ST+ THEN
    _CON-E-STATE @ ?DUP IF S" text" _CON-ST-BUF _CON-ST-U @ UTUI-SET-ATTR THEN
    _CON-ST-RST S" Control" _CON-ST+
    _CON-STATUS-XT @ ?DUP IF S"   " _CON-ST+ EXECUTE THEN
    _CON-WATCHES @ IF S"   Watching " _CON-ST+ _CON-WATCHES @ NUM>STR _CON-ST+ THEN
    S" sbar-title" UTUI-BY-ID ?DUP IF
        S" text" _CON-ST-BUF _CON-ST-U @ UTUI-SET-ATTR
    THEN ;

\ A key or a reply may reach paint before the next timer tick. Request
\ service in Control's own document after dispatch and before that paint.
: _CON-INVALIDATE  ( -- )
    TRUE _CON-REFRESH ! TRUE _CON-CURRENT-INSTANCE @ CINST-SERVICE! ;

: _CON-SYNC  ( -- )
    _CON-LIST @ ?DUP IF
        _CON-COUNT OVER LST-RECOUNT
        DUP LST-REFRESH _CON-SEL @ SWAP LST-SELECT
        _CON-INVALIDATE
    THEN ;

: _CON-HELLO  ( -- )
    S" Getting started" S" Select an app or place to see what you can do. Click the button below or press Enter to open it."
    _CON-GUIDE 0 0 _CON-ADD
    _CON-GUIDE-XT @ ?DUP IF FALSE SWAP EXECUTE THEN ;

: _CON-HELP  ( -- )
    S" Browse" S" :list   :components   :tasks   :services   :clear" _CON-LINE
    S" Select" S" Use a #number or omit it for the selected result." _CON-LINE
    S" Inspect" S" :inspect #2   :watch #2   :unwatch #2   :cancel #3" _CON-LINE
    S" Call" S" :call operation [JSON or #file]   :call #5" _CON-LINE
    S" File" S" :file vfs://place/path   :open #4   :reveal #4" _CON-LINE
    S" Keys" S" Ctrl+R inspect, Ctrl+W watch, Ctrl+K cancel" _CON-LINE
    _CON-GUIDE-XT @ ?DUP IF TRUE SWAP EXECUTE THEN ;

: _CON-LIST-ALL  ( -- )
    _CON-COMPONENTS _CON-TASKS-XT @ ?DUP IF EXECUTE DROP THEN _CON-SERVICES ;

: _CON-CLEAR  ( -- )
    _CON-PROMPT-XT @ IF _CON-FOCUS-ENTRY EXIT THEN
    _CON-PENDING @ IF S" Wait for pending requests or cancel them first" _CON-FAIL EXIT THEN
    _CON-EMPTY _CON-HELLO ;

: _CON-TASK-ACTION  ( cancel? -- )
    _CON-TARGET _CON-ID ROT _CON-TASK-XT @ EXECUTE ;

: _CON-CANCEL  ( -- )
    _CON-KIND CASE
        _CON-TASK OF TRUE _CON-TASK-ACTION ENDOF
        _CON-REQUEST OF _CON-CANCEL-REQUEST ENDOF
        S" Select a pending task or request" _CON-FAIL
    ENDCASE ;

: _CON-ENTRY-LABEL  ( a u -- )
    S" submit" UTUI-BY-ID ?DUP IF -ROT S" text" 2SWAP UTUI-SET-ATTR ELSE 2DROP THEN ;

: _CON-PROMPT-FOR  ( xt label-a label-u -- )
    _CON-ENTRY-W @ 0= IF 2DROP DROP S" Supply an argument in a command" _CON-FAIL EXIT THEN
    _CON-PROMPT-XT @ 0= IF
        _CON-ENTRY-TEXT _CON-SUSPENDED CV-STRING! IF 2DROP DROP _CON-OOM EXIT THEN
    THEN
    _CON-SUBJECT @ _CON-PROMPT-ROW ! ROT _CON-PROMPT-XT !
    _CON-INVALIDATE S" prompt" UTUI-BY-ID ?DUP IF S" text" S" Input >" UTUI-SET-ATTR THEN
    _CON-MSG-RST S" [ " _CON-MSG+ 2DUP _CON-MSG+ S"  ]" _CON-MSG+
    _CON-MSG _CON-ENTRY-LABEL _CON-ENTRY-W @ INP-SET-PLACEHOLDER
    _CON-ENTRY-W @ INP-CLEAR _CON-FOCUS-ENTRY ;

: _CON-INSPECT  ( -- )
    _CON-KIND CASE
        _CON-COMPONENT OF _CON-COMP-DETAIL ENDOF
        _CON-REGISTRY OF _CON-COMPONENTS ENDOF
        _CON-PLACE OF
            _CON-TARGET _CON-GRANT IF ['] _CON-PATH S" Check path" _CON-PROMPT-FOR
            ELSE _CON-STALE THEN
        ENDOF
        _CON-FILE OF _CON-INSPECT-FILE ENDOF
        _CON-TASK OF FALSE _CON-TASK-ACTION ENDOF
        _CON-REQUEST OF _CON-REQUEST-DETAIL ENDOF
        _CON-OP OF _CON-OP-DETAIL ENDOF
        _CON-VALUES OF _CON-EXPAND ENDOF
        S" Select a result with an operation" _CON-FAIL
    ENDCASE ;

: _CON-SUBMIT  ( a u op place|0 -- status )
    _CON-SUBMIT-XT @ ?DUP IF EXECUTE EXIT THEN
    2DROP 2DROP S" No language provider in this Practice" _CON-FAIL -1 ;

: _CON-EVALUATE  ( a u -- )
    _CON-EVAL 0 _CON-SUBMIT DUP _CON-ERROR ! ?DUP IF
        S" Error status" ROT _CON-NUM
    ELSE _CON-SEL @ _CON-AT ?DUP IF _CON-R-KIND + @ _CON-TYPED = IF
        S" Done" S" Line accepted" _CON-LINE
    THEN THEN THEN ;

: _CON-MODULE  ( a u op -- )
    >R DUP IF 2DUP _CON-HASH? 0= IF
        R> 0 _CON-SUBMIT _CON-ERROR ! EXIT
    THEN THEN
    _CON-CHOOSE 0= _CON-KIND _CON-FILE <> OR IF
        R> DROP S" Choose a source file or give a module path" _CON-FAIL EXIT
    THEN
    _CON-TARGET _CON-FILE@ DUP 0= IF DROP 2DROP R> DROP _CON-STALE EXIT THEN
    R> DUP >R SWAP _CON-SUBMIT DUP _CON-ERROR ! 0= R> _CON-BUILD = AND IF
        \ The generated token has its own reference. Keep the original
        \ source selected for Load and for the next interapplet request.
        _CON-SUBJECT @ DUP _CON-SEL ! _CON-LAST-FILE !
    THEN ;
: _CON-LOAD-ARG  ( a u -- ) _CON-LOAD _CON-MODULE ;
: _CON-BUILD-ARG  ( a u -- ) _CON-BUILD _CON-MODULE ;

: _CON-DIRECT  ( args-a args-u verb-a verb-u -- )
    2>R _CON-CHOOSE 0= IF 2R> 2DROP _CON-STALE EXIT THEN 2R>
    2DUP S" :inspect" STR-STR= IF 2DROP _CON-INSPECT EXIT THEN
    2DUP S" :watch" STR-STR= IF 2DROP TRUE _CON-WATCH EXIT THEN
    2DUP S" :unwatch" STR-STR= IF 2DROP FALSE _CON-WATCH EXIT THEN
    2DUP S" :cancel" STR-STR= IF 2DROP _CON-CANCEL EXIT THEN
    2DUP S" :open" STR-STR= IF 2DROP S" resource.open" _CON-SEND-FILE EXIT THEN
    S" :reveal" STR-STR= IF S" resource.reveal" _CON-SEND-FILE EXIT THEN
    S" Unknown command. Use :help" _CON-FAIL ;

: _CON-COMMAND  ( a u -- )
    2DUP S" :list" STR-STR= IF 2DROP _CON-LIST-ALL EXIT THEN
    2DUP S" :components" STR-STR= IF 2DROP _CON-COMPONENTS EXIT THEN
    2DUP S" :services" STR-STR= IF 2DROP _CON-SERVICES EXIT THEN
    2DUP S" :tasks" STR-STR= IF 2DROP _CON-TASKS EXIT THEN
    2DUP S" :help" STR-STR= IF 2DROP _CON-HELP EXIT THEN
    2DUP S" :clear" STR-STR= IF 2DROP _CON-CLEAR EXIT THEN
    BL STR-SPLIT DROP STR-TRIM-L 2SWAP
    2DUP S" :call" STR-STR= IF 2DROP _CON-CALL-NAMED EXIT THEN
    2DUP S" :file" STR-STR= IF 2DROP _CON-RESOURCE _CON-ERROR ! EXIT THEN
    2DUP S" :build" STR-STR= IF 2DROP _CON-BUILD-ARG EXIT THEN
    2DUP S" :load" STR-STR= IF 2DROP _CON-LOAD-ARG EXIT THEN
    _CON-LANGUAGE-XT @ ?DUP IF
        >R 2DUP R> EXECUTE IF 2DROP _CON-EVALUATE EXIT THEN
    THEN
    _CON-DIRECT ;

\ Preserve a Forth definition beginning with ': ' and unprefixed code.
: _CON-INPUT  ( a u -- )
    STR-TRIM DUP 0= IF 2DROP EXIT THEN
    S" Command" 2OVER _CON-TYPED 0 0 _CON-ADD
    DUP 1 > IF OVER C@ [CHAR] : = 2 PICK 1+ C@ BL > AND IF
        _CON-COMMAND EXIT
    THEN THEN _CON-EVALUATE ;

: _CON-BEGIN  ( i -- ) _CON-SUBJECT ! 0 _CON-ERROR ! ;
: _CON-RUN  ( a u xt -- status )
    _CON-SELECTED _CON-BEGIN EXECUTE _CON-SYNC _CON-ERROR @ ;
: CONTROL-EVAL-TEXT  ( addr len instance -- status )
    _CON-ACTIVATE ['] _CON-INPUT _CON-RUN ;
: CONTROL-LOAD-FILE  ( path-a path-u instance -- status )
    _CON-ACTIVATE ['] _CON-LOAD-ARG _CON-RUN ;
: CONTROL-BUILD-FILE  ( path-a path-u instance -- status )
    _CON-ACTIVATE ['] _CON-BUILD-ARG _CON-RUN ;

: _CON-COMMAND-PROMPT  ( -- ) _CON-FOCUS-ENTRY ;
: _CON-USE  ( i -- )
    _CON-BEGIN _CON-KIND 0= IF _CON-COMMAND-PROMPT EXIT THEN
    _CON-KIND _CON-GUIDE = IF _CON-HELP _CON-SYNC EXIT THEN
    _CON-KIND _CON-TYPED = IF _CON-ENTRY-W @ IF _CON-TARGET _CON-TEXT _CON-SET-TEXT _CON-FOCUS-ENTRY THEN EXIT THEN
    _CON-KIND _CON-OP = IF
        _CON-OP@ ?DUP 0= IF _CON-STALE ELSE
            CAP.IN-SCHEMA @ DUP IF CS.TYPE-MASK @ CV-T-NULL CS-TYPE-BIT AND 0= THEN
            IF ['] _CON-CALL S" JSON or #file" _CON-PROMPT-FOR ELSE 0 0 _CON-CALL THEN
        THEN
    ELSE _CON-INSPECT THEN _CON-SYNC ;

: _CON-MENU  ( a u -- ) ['] _CON-COMMAND _CON-RUN DROP ;
: _CON-DO-COMMAND  ( elem -- ) DROP _CON-SELECTED _CON-BEGIN _CON-COMMAND-PROMPT ;
: _CON-DO-LIST  ( elem -- ) DROP S" :list" _CON-MENU ;
: _CON-DO-SERVICES  ( elem -- ) DROP S" :services" _CON-MENU ;
: _CON-DO-TASKS  ( elem -- ) DROP S" :tasks" _CON-MENU _CON-E-BODY @ ?DUP IF UTUI-FOCUS! THEN ;
: _CON-DO-USE  ( elem -- ) DROP _CON-SELECTED _CON-USE ;
: _CON-DO-INSPECT  ( elem -- ) DROP S" :inspect" _CON-MENU ;
: _CON-DO-CANCEL  ( elem -- ) DROP S" :cancel" _CON-MENU ;
: _CON-DO-OPEN  ( elem -- ) DROP S" :open" _CON-MENU ;
: _CON-DO-REVEAL  ( elem -- ) DROP S" :reveal" _CON-MENU ;
: _CON-DO-CLEAR  ( elem -- ) DROP S" :clear" _CON-MENU ;
: _CON-DO-HELP  ( elem -- ) DROP S" :help" _CON-MENU ;
: _CON-DO-QUIT  ( elem -- ) DROP ASHELL-QUIT ;
: _CON-DO-WATCH  ( elem -- )
    DROP _CON-SELECTED _CON-AT DUP IF _CON-R-WATCH + @ THEN
    IF S" :unwatch" ELSE S" :watch" THEN _CON-MENU ;
: _CON-DO-LOAD  ( elem -- )
    DROP _CON-SELECTED _CON-BEGIN _CON-KIND _CON-FILE = IF S" :load" _CON-MENU
    ELSE ['] _CON-LOAD-ARG S" Load module" _CON-PROMPT-FOR THEN ;
: _CON-DO-BUILD  ( elem -- )
    DROP _CON-SELECTED _CON-BEGIN _CON-KIND _CON-FILE = IF S" :build" _CON-MENU
    ELSE ['] _CON-BUILD-ARG S" Build module" _CON-PROMPT-FOR THEN ;

: _CON-ENTRY-DONE  ( -- )
    _CON-PROMPT-XT @ IF
        _CON-INVALIDATE 0 _CON-PROMPT-XT ! _CON-SUSPENDED _CON-STR _CON-SET-TEXT
        _CON-SUSPENDED CV-FREE _CON-PLACEHOLDER S" [ Run ]" _CON-ENTRY-LABEL
        S" prompt" UTUI-BY-ID ?DUP IF S" text" S" Command >" UTUI-SET-ATTR THEN
    ELSE
        _CON-ENTRY-W @ INP-CLEAR _CON-RECALL-RESET
    THEN _CON-FOCUS-ENTRY ;

: _CON-SEND  ( widget -- )
    DROP _CON-ENTRY-TEXT DUP IF
        _CON-PROMPT-XT @ ?DUP IF
            _CON-PROMPT-ROW @ _CON-BEGIN EXECUTE _CON-SYNC
        ELSE ['] _CON-INPUT _CON-RUN DROP THEN
    ELSE 2DROP THEN _CON-ENTRY-DONE ;

: _CON-DO-PAD  ( elem -- ) DROP S" :call pad.document.active" _CON-MENU ;
: _CON-DO-REFRESH  ( elem -- ) DROP _CON-INVALIDATE ;
: _CON-DO-RESULTS  ( elem -- ) DROP _CON-E-BODY @ ?DUP IF UTUI-FOCUS! THEN ;
: _CON-DO-BROWSE  ( elem -- ) DROP _CON-E-NAV @ ?DUP IF UTUI-FOCUS! THEN ;
: _CON-DO-BACK  ( elem -- ) DROP _CON-ENTRY-DONE ;

: _CON-BROWSE  ( -- )
    _CON-NAV @ 0= IF EXIT THEN
    _CON-NAV @ LST-SELECTED _CON-REMEMBER-LINK _CON-LINKS-CLEAR
    S" Start here" _CON-SECTION+
    S" pad.document.active" _CON-OWNER IF
        S" Get file from Pad" ['] _CON-DO-PAD _CON-CHOICE
    THEN
    S" Command guide" ['] _CON-DO-HELP _CON-CHOICE
    S" List system" ['] _CON-DO-LIST _CON-CHOICE
    _CON-BROWSE-WORK _CON-BROWSE-SYSTEM
    _CON-LINK-COUNT _CON-NAV @ LST-ROWS!
    _CON-RESTORE-LINK ;

: _CON-NAV-OPEN  ( i list -- )
    LST-CONTEXT@ _CON-ACTIVATE _CON-LINK@
    DUP _CON-R-KIND + @ CASE
        _CON-SHORTCUT OF _CON-R-ID + @ 0 SWAP EXECUTE _CON-FOCUS-ENTRY ENDOF
        _CON-COMPONENT OF
            _CON-INSTANCE ?DUP IF
                _CON-COMP-ROW _CON-SEL @ _CON-BEGIN _CON-COMP-DETAIL
                0 _CON-DO-RESULTS
            ELSE _CON-STALE THEN
        ENDOF
        _CON-PLACE OF
            _CON-GRANT ?DUP IF
                DUP PLACE-STATUS SWAP _CON-PLACE-ROW
                IF 0 _CON-DO-RESULTS ELSE _CON-SEL @ _CON-USE THEN
            ELSE _CON-STALE THEN
        ENDOF
        _CON-LINK-RESULT OF
            _CON-LINK-INDEX DUP 0< IF DROP _CON-STALE ELSE
                _CON-SEL ! 0 _CON-DO-RESULTS
            THEN
        ENDOF
        NIP
    ENDCASE _CON-SYNC ;

\ The toolbar follows the focused list. A browser action uses the same
\ selection and open callback as Enter and a double-click.
: _CON-BUTTON  ( i -- elem ) CELLS _CON-BUTTONS + @ ;
: _CON-ACTION  ( i -- a ) CELLS _CON-ACTIONS + ;
: _CON-BAR-ADD  ( a u xt -- )
    _CON-BAR-COUNT @ DUP >R _CON-ACTION !
    _CON-MSG-RST S" [ " _CON-MSG+ _CON-MSG+ S"  ]" _CON-MSG+
    R> _CON-BUTTON S" text" _CON-MSG UTUI-SET-ATTR 1 _CON-BAR-COUNT +! ;

: _CON-TOOL  ( elem -- )
    _CON-BAR-COUNT @ 0 ?DO
        DUP I _CON-BUTTON = IF I _CON-ACTION @ UNLOOP _CON-FOCUS-ENTRY EXECUTE EXIT THEN
    LOOP DROP ;

: _CON-DO-LINK  ( elem -- )
    DROP _CON-NAV @ LST-SELECTED DUP _CON-LINK-COUNT U< IF
        _CON-NAV @ _CON-NAV-OPEN
    ELSE DROP THEN ;

: _CON-PREVIEW  ( link -- action-a action-u )
    _CON-MSG-RST DUP _CON-TEXT _CON-MSG+
    DUP _CON-R-KIND + @ _CON-SHORTCUT = IF
        _CON-R-ID + @
        DUP ['] _CON-DO-PAD = IF DROP S" Request file" EXIT THEN
        ['] _CON-DO-HELP = IF S" Show commands" ELSE S" List all" THEN EXIT
    THEN
    S"    " _CON-MSG+
    DUP _CON-R-KIND + @ CASE
        _CON-COMPONENT OF _CON-APP-PREVIEW EXIT ENDOF
        _CON-PLACE OF _CON-PLACE-PREVIEW EXIT ENDOF
        _CON-LINK-RESULT OF _CON-RESULT-PREVIEW EXIT ENDOF
    ENDCASE DROP 0 0 ;

: _CON-BROWSER-BAR  ( i -- )
    _CON-LINK@ _CON-PREVIEW
    S" selection" UTUI-BY-ID S" text" _CON-MSG UTUI-SET-ATTR
    DUP IF ['] _CON-DO-LINK ELSE 2DROP S" Refresh" ['] _CON-DO-REFRESH THEN
    _CON-BAR-ADD ;

: _CON-FILE-BAR  ( row -- )
    _CON-FILE-OPS-XT @ ?DUP IF EXECUTE ELSE DROP FALSE FALSE THEN
    SWAP IF S" Build" ['] _CON-DO-BUILD _CON-BAR-ADD THEN
    IF S" Load" ['] _CON-DO-LOAD _CON-BAR-ADD THEN
    S" Open" ['] _CON-DO-OPEN _CON-BAR-ADD
    S" Reveal" ['] _CON-DO-REVEAL _CON-BAR-ADD ;

: _CON-WATCH-BUTTON  ( row -- )
    _CON-R-WATCH + @ IF S" Stop watching" ELSE S" Watch" THEN
    ['] _CON-DO-WATCH _CON-BAR-ADD ;
: _CON-CANCEL-BUTTON  ( -- ) S" Cancel work" ['] _CON-DO-CANCEL _CON-BAR-ADD ;

: _CON-MAKE-BAR  ( -- )
    _CON-PROMPT-XT @ IF S" Cancel input" ['] _CON-DO-BACK _CON-BAR-ADD EXIT THEN
    _CON-FOCUS-LINK @ DUP 0< IF DROP ELSE _CON-BROWSER-BAR EXIT THEN
    _CON-SELECTED _CON-AT ?DUP IF
        DUP _CON-R-KIND + @ CASE
            _CON-FILE OF _CON-FILE-BAR EXIT ENDOF
            _CON-COMPONENT OF
                S" Operations" ['] _CON-DO-USE _CON-BAR-ADD _CON-WATCH-BUTTON EXIT
            ENDOF
            _CON-OP OF DROP
                S" Inspect" ['] _CON-DO-INSPECT _CON-BAR-ADD
                S" Call" ['] _CON-DO-USE _CON-BAR-ADD EXIT
            ENDOF
            _CON-REQUEST OF
                S" Details" ['] _CON-DO-INSPECT _CON-BAR-ADD
                _CON-R-REQUEST + @ IF _CON-CANCEL-BUTTON THEN EXIT
            ENDOF
            _CON-TASK OF
                DUP _CON-R-DETAIL + @ IF S" Collapse" ELSE S" Inspect task" THEN
                ['] _CON-DO-USE _CON-BAR-ADD
                DUP _CON-ID _CON-POLL-XT @ EXECUTE >R 2DROP R> IF
                    _CON-WATCH-BUTTON _CON-CANCEL-BUTTON
                ELSE DROP THEN EXIT
            ENDOF
            _CON-VALUES OF DROP S" Expand" ['] _CON-DO-USE _CON-BAR-ADD EXIT ENDOF
            _CON-PLACE OF DROP S" Check path" ['] _CON-DO-USE _CON-BAR-ADD EXIT ENDOF
            _CON-REGISTRY OF DROP S" List components" ['] _CON-DO-USE _CON-BAR-ADD EXIT ENDOF
            _CON-TYPED OF DROP S" Edit command" ['] _CON-DO-USE _CON-BAR-ADD EXIT ENDOF
        ENDCASE DROP
    THEN
    S" Commands" ['] _CON-DO-HELP _CON-BAR-ADD
    _CON-TASKS-XT @ IF S" List tasks" ['] _CON-DO-TASKS _CON-BAR-ADD THEN
    _CON-SUBMIT-XT @ IF S" Load module" ['] _CON-DO-LOAD _CON-BAR-ADD THEN ;

: _CON-BAR  ( link-index|-1 -- )
    DUP 0< _CON-FOCUS-LINK @ 0< <> SWAP _CON-FOCUS-LINK !
    _CON-BAR-COUNT @ >R 0 _CON-BAR-COUNT ! _CON-MAKE-BAR
    R> _CON-BAR-COUNT @ <> OR IF
        S" selection" UTUI-BY-ID S" when"
        _CON-FOCUS-LINK @ 0< IF S" =false" ELSE S" =true" THEN UTUI-SET-ATTR
        4 0 DO
            I _CON-BUTTON S" when" I _CON-BAR-COUNT @ < IF S" =true" ELSE S" =false" THEN
            UTUI-SET-ATTR
        LOOP UTUI-RELAYOUT
    THEN ;

: _CON-ACTIVE-LINK  ( -- i|-1 )
    UTUI-FOCUS _CON-E-NAV @ = _CON-PROMPT-XT @ 0= AND IF
        _CON-NAV @ LST-SELECTED DUP _CON-LINK-COUNT U< IF EXIT THEN DROP
    THEN -1 ;

: _CON-LST-OPEN  ( i widget -- ) LST-CONTEXT@ _CON-ACTIVATE _CON-USE ;

: _CON-NEW-LIST  ( elem rgn-var key-xt field-xt -- list )
    2>R >R UTUI-ELEM-RGN RGN-NEW DUP R> ! 2R> LST-NEW
    _CON-CURRENT-INSTANCE @ OVER LST-CONTEXT! ;

: _CON-MOUNT  ( -- )
    S" browser" UTUI-BY-ID DUP _CON-E-NAV !
    _CON-NAV-RGN ['] _CON-NAV-KEY ['] _CON-NAV-FIELD _CON-NEW-LIST
    DUP _CON-NAV ! ['] _CON-NAV-OPEN OVER LST-ON-OPEN
    ['] _CON-NAV-FLAGS OVER LST-ROW-FLAGS! LST-UNTRUSTED OVER LST-MODE!
    _CON-E-NAV @ UTUI-WIDGET-SET

    _CON-E-BODY @ _CON-LIST-RGN ['] _CON-CARD-KEY ['] _CON-CARD-FIELD _CON-NEW-LIST
    DUP _CON-LIST ! ['] _CON-LST-OPEN OVER LST-ON-OPEN
    LST-TEXT-COLUMN _CON-COLUMNS LST-COLUMN-KIND + !
    LST-TEXT-COLUMN _CON-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-KIND + !
    LST-COLUMN-WRAP _CON-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-FLAGS + !
    _CON-COLUMNS 2 2 PICK LST-COLUMNS!
    LST-CARDS LST-UNTRUSTED OR OVER LST-MODE!
    ['] _CON-CARD-STYLE OVER LST-STYLE!
    _CON-E-BODY @ UTUI-WIDGET-SET

    S" entry" UTUI-BY-ID DUP _CON-E-ENTRY !
    UTUI-ELEM-RGN RGN-NEW DUP _CON-ENTRY-RGN !
    0 0 INP-NEW DUP _CON-ENTRY-W ! DUP INP-GROWS!
    ['] _CON-SEND OVER INP-ON-SUBMIT _CON-E-ENTRY @ UTUI-WIDGET-SET
    _CON-PLACEHOLDER _CON-FOCUS-ENTRY

    S" first" UTUI-BY-ID _CON-BUTTONS !
    S" second" UTUI-BY-ID _CON-BUTTONS CELL+ !
    S" third" UTUI-BY-ID _CON-BUTTONS 2 CELLS + !
    S" fourth" UTUI-BY-ID _CON-BUTTONS 3 CELLS + ! ;

: _CON-HIDE  ( a u -- )
    UTUI-BY-ID ?DUP IF S" when" S" =false" UTUI-SET-ATTR THEN ;

: _CON-INIT  ( instance -- )
    _CON-ACTIVATE -1 _CON-SEL ! -1 _CON-SUBJECT ! -1 _CON-RECALL ! -1 _CON-LAST-FILE !
    _CON-SUBMIT-XT @ 0= IF S" build" _CON-HIDE S" load" _CON-HIDE THEN
    S" command" ['] _CON-DO-COMMAND UTUI-DO!
    S" list" ['] _CON-DO-LIST UTUI-DO!
    S" services" ['] _CON-DO-SERVICES UTUI-DO!
    S" tasks" ['] _CON-DO-TASKS UTUI-DO!
    S" use" ['] _CON-DO-USE UTUI-DO!
    S" inspect" ['] _CON-DO-INSPECT UTUI-DO!
    S" cancel" ['] _CON-DO-CANCEL UTUI-DO!
    S" watch" ['] _CON-DO-WATCH UTUI-DO!
    S" open" ['] _CON-DO-OPEN UTUI-DO!
    S" reveal" ['] _CON-DO-REVEAL UTUI-DO!
    S" load" ['] _CON-DO-LOAD UTUI-DO!
    S" build" ['] _CON-DO-BUILD UTUI-DO!
    S" clear" ['] _CON-DO-CLEAR UTUI-DO!
    S" quit" ['] _CON-DO-QUIT UTUI-DO!
    S" help" ['] _CON-DO-HELP UTUI-DO!
    S" submit" ['] _CON-SEND UTUI-DO!
    S" tool" ['] _CON-TOOL UTUI-DO!
    S" refresh" ['] _CON-DO-REFRESH UTUI-DO!
    S" results" ['] _CON-DO-RESULTS UTUI-DO!
    S" browse" ['] _CON-DO-BROWSE UTUI-DO!
    S" control-body" UTUI-BY-ID _CON-E-BODY !
    S" sbar-state" UTUI-BY-ID _CON-E-STATE !
    _CON-E-BODY @ IF _CON-MOUNT THEN ;

\ Desk opens a Practice's lenses in sequence. The first tick sees all
\ of them. Preserve any file already supplied by an incoming intent.
: _CON-UPDATE-VIEW  ( -- )
    _CON-STARTED @ 0= IF
        TRUE _CON-STARTED ! _CON-COUNT 0= IF _CON-HELLO THEN _CON-SYNC
    THEN
    _CON-LIST @ 0= IF EXIT THEN
    _CON-REFRESH @ IF _CON-BROWSE THEN
    _CON-ACTIVE-LINK DUP _CON-FOCUS-LINK @ <>
    _CON-SELECTED _CON-FOCUS-ROW @ <> OR _CON-REFRESH @ OR IF
        _CON-SELECTED _CON-FOCUS-ROW ! _CON-BAR
    ELSE DROP THEN
    UTUI-FOCUS _CON-FOCUS-WDG @ <> _CON-REFRESH @ OR IF
        UTUI-FOCUS _CON-FOCUS-WDG ! _CON-STATUS
    THEN FALSE _CON-REFRESH ! ;

: CONTROL-TICK-CB  ( instance -- )
    _CON-ACTIVATE
    _CON-STARTED @ _CON-NAV @ 0<> AND _CON-NOMEM @ 0= AND IF
        MS@ _CON-NEXT-SCAN @ >= IF
            MS@ 500 + _CON-NEXT-SCAN !
            _CON-SYSTEM-CHANGED? IF
                TRUE _CON-REFRESH ! _CON-CURRENT-INSTANCE @ CINST-TOUCH
            THEN
        THEN
    THEN _CON-UPDATE-VIEW ;

: _CON-ENTRY-KEY  ( code -- consumed? )
    DUP KEY-ESC = IF
        DROP _CON-PROMPT-XT @ IF _CON-ENTRY-DONE ELSE 0 _CON-DO-RESULTS THEN TRUE EXIT
    THEN
    _CON-PROMPT-XT @ IF DROP FALSE EXIT THEN
    CASE
        KEY-UP OF -1 _CON-RECALL-STEP TRUE ENDOF
        KEY-DOWN OF 1 _CON-RECALL-STEP TRUE ENDOF
        KEY-TAB OF _CON-COMPLETE ENDOF
        FALSE SWAP
    ENDCASE ;

: CONTROL-EVENT-CB  ( event instance -- consumed? )
    _CON-ACTIVATE _CON-ENTRY-W @ 0= IF DROP FALSE EXIT THEN
    TRUE _CON-CURRENT-INSTANCE @ CINST-SERVICE!
    UTUI-FOCUS _CON-E-ENTRY @ = IF
        DUP @ KEY-T-SPECIAL = OVER KEY-MODS@ 0= AND IF KEY-CODE@ _CON-ENTRY-KEY EXIT THEN
    ELSE
        UTUI-FOCUS _CON-E-BODY @ = UTUI-FOCUS _CON-E-NAV @ = OR IF
            DUP @ KEY-T-CHAR = OVER KEY-MODS@ KEY-MOD-CTRL KEY-MOD-ALT OR AND 0= AND
            OVER KEY-CODE@ BL >= AND IF _CON-FOCUS-ENTRY THEN
        THEN
    THEN DROP FALSE ;

: CONTROL-SERVICE-CB  ( instance -- worked? )
    DUP CINST-SERVICE? 0= IF DROP FALSE EXIT THEN _CON-ACTIVATE
    _CON-SELECTED _CON-COUNT 1- <> IF _CON-SELECTED ELSE -1 THEN
    _CON-REPLIES _CON-POLL OR IF
        DUP 0< IF DROP ELSE _CON-SEL ! THEN _CON-SYNC TRUE
    ELSE DROP FALSE THEN
    _CON-LIST @ IF _CON-UPDATE-VIEW THEN
    _CON-SERVICE! ;

: CONTROL-REQUEST-CLOSE-CB  ( reason instance -- decision ) 2DROP APP-CLOSE-D-ALLOW ;

: CONTROL-SHUTDOWN-CB  ( instance -- )
    _CON-ACTIVATE
    _CON-E-BODY @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    _CON-LIST @ ?DUP IF LST-FREE 0 _CON-LIST ! THEN
    _CON-LIST-RGN @ ?DUP IF RGN-FREE 0 _CON-LIST-RGN ! THEN
    _CON-E-NAV @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    _CON-NAV @ ?DUP IF LST-FREE 0 _CON-NAV ! THEN
    _CON-NAV-RGN @ ?DUP IF RGN-FREE 0 _CON-NAV-RGN ! THEN
    _CON-E-ENTRY @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    _CON-ENTRY-W @ ?DUP IF INP-FREE 0 _CON-ENTRY-W ! THEN
    _CON-ENTRY-RGN @ ?DUP IF RGN-FREE 0 _CON-ENTRY-RGN ! THEN
    _CON-SUSPENDED CV-FREE _CON-LINKS-CLEAR _CON-LINKS _CON-ITEM-SZ RTAB-FREE
    _CON-EMPTY _CON-URI CV-FREE
    _CON-JSON @ ?DUP IF DUP _CON-JSON CELL+ @ 0 FILL FREE 0 _CON-JSON ! THEN
    _CON-CLOSE-XT @ ?DUP IF EXECUTE 0 _CON-CLOSE-XT ! THEN ;

: _CON-RECEIVE-CB  ( request instance -- status )
    _CON-RECEIVE _CON-SYNC ;

CREATE CONTROL-COMP-DESC COMP-DESC ALLOT

: _CON-ENTRY  ( desc comp bytes init-xt -- )
    >R OVER COMP-DESC-INIT
    OVER COMP.STATE-SIZE !
    S" org.akashic.control" 2 PICK COMP.ID-U ! OVER COMP.ID-A !
    S" 0.2.0" 2 PICK COMP.VERSION-U ! OVER COMP.VERSION-A !
    DUP ['] _CON-RECEIVE-CB _CON-CAPS!
    OVER APP-DESC-INIT OVER APP.COMP-DESC !
    R> OVER APP.INIT-XT !
    ['] CONTROL-EVENT-CB OVER APP.EVENT-XT !
    ['] CONTROL-TICK-CB OVER APP.TICK-XT !
    APP-F-TICK-WHEN-CLEAN OVER APP.FLAGS !
    ['] CONTROL-SERVICE-CB OVER APP.SERVICE-XT !
    ['] CONTROL-SHUTDOWN-CB OVER APP.SHUTDOWN-XT !
    ['] _CON-ACTIVATE OVER APP.ACTIVATE-XT !
    ['] CONTROL-REQUEST-CLOSE-CB OVER APP.REQUEST-CLOSE-XT !
    S" tui/applets/control/control.uidl"
    ROT DUP >R APP.UIDL-FILE-U ! R@ APP.UIDL-FILE-A !
    0 R@ APP.WIDTH ! 0 R@ APP.HEIGHT !
    S" Control" R@ APP.TITLE-U ! R> APP.TITLE-A ! ;

: CONTROL-ENTRY  ( desc -- )
    CONTROL-COMP-DESC _CON-STATE-SIZE ['] _CON-INIT _CON-ENTRY ;

CREATE CONTROL-DESC APP-DESC ALLOT

: CONTROL-RUN  ( -- ) CONTROL-DESC CONTROL-ENTRY CONTROL-DESC ASHELL-RUN ;
