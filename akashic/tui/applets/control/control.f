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
REQUIRE ../../widgets/prompt.f
REQUIRE requests.f

: _CON-STATUS  ( -- )
    _CON-ST-RST
    S" Enter use | Ctrl+E command" _CON-ST+
    _CON-WATCHES @ IF S"  | Watching " _CON-ST+ _CON-WATCHES @ NUM>STR _CON-ST+ THEN
    _CON-STATUS-XT @ ?DUP IF S"  | " _CON-ST+ EXECUTE THEN
    _CON-NOMEM @ IF _CON-ST-RST S" History incomplete. Out of memory." _CON-ST+ THEN
    _CON-E-STATE @ ?DUP IF S" text" _CON-ST-BUF _CON-ST-U @ UTUI-SET-ATTR THEN ;

: _CON-SYNC  ( -- )
    _CON-LIST @ ?DUP IF
        _CON-COUNT OVER LST-RECOUNT
        DUP LST-REFRESH _CON-SEL @ SWAP LST-SELECT
    THEN _CON-STATUS ;

: _CON-HELLO  ( -- )
    S" Control" S" Type a command or select a result and press Enter." _CON-LINE
    S" Commands" S" :list   :tasks   :services   :help" _CON-LINE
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
    _CON-COMPONENTS _CON-TASKS-XT @ ?DUP IF EXECUTE THEN _CON-SERVICES ;

: _CON-CLEAR  ( -- )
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

: _CON-PROMPT-FOR  ( xt label-a label-u -- )
    _CON-PROMPT @ 0= IF 2DROP DROP S" Supply an argument in a command" _CON-FAIL EXIT THEN
    _CON-SUBJECT @ _CON-PROMPT-ROW ! ROT _CON-PROMPT-XT !
    0 0 _CON-PROMPT @ PRM-SHOW ;

: _CON-INSPECT  ( -- )
    _CON-KIND CASE
        _CON-COMPONENT OF _CON-COMP-DETAIL ENDOF
        _CON-REGISTRY OF _CON-COMPONENTS ENDOF
        _CON-PLACE OF
            _CON-TARGET _CON-GRANT IF ['] _CON-PATH S" Check path:" _CON-PROMPT-FOR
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
    ELSE S" ok" S" ok" _CON-LINE THEN ;

: _CON-MODULE  ( a u op -- )
    >R DUP IF 2DUP _CON-HASH? 0= IF
        R> 0 _CON-SUBMIT _CON-ERROR ! EXIT
    THEN THEN
    _CON-CHOOSE 0= _CON-KIND _CON-FILE <> OR IF
        R> DROP S" Choose a source file or give a module path" _CON-FAIL EXIT
    THEN
    _CON-TARGET _CON-FILE@ DUP 0= IF DROP 2DROP R> DROP _CON-STALE EXIT THEN
    R> SWAP _CON-SUBMIT DUP _CON-ERROR ! 0= IF
        \ Stay on the source after a build so loading it needs no new input.
        _CON-TARGET _CON-GRANT ?DUP IF
            >R S" Source" _CON-TARGET _CON-TEXT _CON-FILE R> _CON-PLACE-ADD
        ELSE _CON-STALE THEN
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
    S" >" 2OVER _CON-LINE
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

: _CON-COMMAND-PROMPT  ( -- ) ['] _CON-INPUT S" Control>" _CON-PROMPT-FOR ;
: _CON-USE  ( i -- )
    _CON-BEGIN _CON-KIND 0= IF _CON-COMMAND-PROMPT EXIT THEN
    _CON-KIND _CON-OP = IF
        _CON-OP@ ?DUP 0= IF _CON-STALE ELSE
            CAP.IN-SCHEMA @ DUP IF CS.TYPE-MASK @ CV-T-NULL CS-TYPE-BIT AND 0= THEN
            IF ['] _CON-CALL S" JSON or #file:" _CON-PROMPT-FOR ELSE 0 0 _CON-CALL THEN
        THEN
    ELSE _CON-INSPECT THEN _CON-SYNC ;

: _CON-MENU  ( a u -- ) ['] _CON-INPUT _CON-RUN DROP ;
: _CON-DO-COMMAND  ( elem -- ) DROP _CON-SELECTED _CON-BEGIN _CON-COMMAND-PROMPT ;
: _CON-DO-LIST  ( elem -- ) DROP S" :list" _CON-MENU ;
: _CON-DO-SERVICES  ( elem -- ) DROP S" :services" _CON-MENU ;
: _CON-DO-TASKS  ( elem -- ) DROP S" :tasks" _CON-MENU ;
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
    ELSE ['] _CON-LOAD-ARG S" Load module:" _CON-PROMPT-FOR THEN ;
: _CON-DO-BUILD  ( elem -- )
    DROP _CON-SELECTED _CON-BEGIN _CON-KIND _CON-FILE = IF S" :build" _CON-MENU
    ELSE ['] _CON-BUILD-ARG S" Build .ft for:" _CON-PROMPT-FOR THEN ;

: _CON-PROMPT-DONE  ( -- )
    0 _CON-PROMPT-XT ! _CON-E-SBAR @ ?DUP IF UIDL-MARK! THEN
    _CON-E-BODY @ ?DUP IF UTUI-FOCUS! THEN ;
: _CON-PROMPT-SUBMIT  ( prompt -- )
    PRM-GET-TEXT DUP IF
        _CON-PROMPT-ROW @ _CON-BEGIN _CON-PROMPT-XT @ EXECUTE _CON-SYNC
    ELSE 2DROP THEN _CON-PROMPT-DONE ;
: _CON-PROMPT-CANCEL  ( prompt -- ) DROP _CON-PROMPT-DONE ;

: _CON-LST-KEY  ( i widget -- key )
    LST-CONTEXT@ _CON-ACTIVATE _CON-BASE @ + 1+ ;
: _CON-LST-OPEN  ( i widget -- ) LST-CONTEXT@ _CON-ACTIVATE _CON-USE ;
: _CON-LST-FIELD  ( i column widget -- a u )
    LST-CONTEXT@ _CON-ACTIVATE
    SWAP _CON-AT ?DUP 0= IF DROP 0 0 EXIT THEN SWAP CASE
        0 OF DUP _CON-R-WATCH + @ IF _CON-REF 1+ ELSE _CON-REF THEN ENDOF
        1 OF _CON-TAG ENDOF
        2 OF _CON-TEXT ENDOF
        NIP 0 0 ROT
    ENDCASE ;

: _CON-COLUMN  ( label-a label-u width index -- )
    LST-COLUMN-SIZE * _CON-COLUMNS + >R
    LST-TEXT-COLUMN R@ LST-COLUMN-KIND + !
    R@ LST-COLUMN-WIDTH + ! R@ LST-COLUMN-LABEL-U + ! R> LST-COLUMN-LABEL-A + ! ;

: _CON-HIDE  ( a u -- )
    UTUI-BY-ID ?DUP IF S" when" S" =false" UTUI-SET-ATTR THEN ;

: _CON-INIT  ( instance -- )
    _CON-ACTIVATE -1 _CON-SEL ! -1 _CON-SUBJECT !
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
    S" control-body" UTUI-BY-ID _CON-E-BODY !
    S" sbar" UTUI-BY-ID _CON-E-SBAR !
    S" sbar-state" UTUI-BY-ID _CON-E-STATE !
    _CON-E-SBAR @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW DUP _CON-PROMPT-RGN !
        0 0 PRM-NEW DUP _CON-PROMPT ! DUP PRM-GROWS!
        ['] _CON-PROMPT-SUBMIT OVER PRM-ON-SUBMIT
        ['] _CON-PROMPT-CANCEL OVER PRM-ON-CANCEL
        15 23 ROT PRM-COLORS!
    THEN
    _CON-E-BODY @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW DUP _CON-LIST-RGN !
        ['] _CON-LST-KEY ['] _CON-LST-FIELD LST-NEW DUP _CON-LIST !
        _CON-CURRENT-INSTANCE @ OVER LST-CONTEXT!
        ['] _CON-LST-OPEN OVER LST-ON-OPEN
        S" Ref" 7 0 _CON-COLUMN S" Kind" 14 1 _CON-COLUMN S" Result" 0 2 _CON-COLUMN
        _CON-COLUMNS 3 2 PICK LST-COLUMNS! LST-UNTRUSTED OVER LST-MODE!
        _CON-E-BODY @ UTUI-WIDGET-SET _CON-E-BODY @ UTUI-FOCUS!
    THEN ;

\ Desk opens the Practice's entry lenses in sequence. Its first tick
\ sees all of them. An intent that opened this lens may already have
\ supplied the first result and selected it for the caller.
: CONTROL-TICK-CB  ( instance -- )
    _CON-ACTIVATE _CON-COUNT 0= IF _CON-LIST-ALL _CON-HELLO _CON-SYNC THEN ;

: CONTROL-EVENT-CB  ( event instance -- consumed? )
    _CON-ACTIVATE
    _CON-PROMPT @ ?DUP IF
        DUP PRM-ACTIVE? IF WDG-HANDLE EXIT THEN DROP
        DUP @ KEY-T-CHAR = OVER KEY-MODS@ KEY-MOD-CTRL KEY-MOD-ALT OR AND 0= AND
        OVER KEY-CODE@ BL >= AND IF
            0 _CON-DO-COMMAND _CON-PROMPT @ WDG-HANDLE EXIT
        THEN
    THEN DROP FALSE ;

: CONTROL-SERVICE-CB  ( instance -- worked? )
    DUP CINST-SERVICE? 0= IF DROP FALSE EXIT THEN _CON-ACTIVATE
    _CON-SELECTED _CON-COUNT 1- <> IF _CON-SELECTED ELSE -1 THEN
    _CON-REPLIES _CON-POLL OR IF
        DUP 0< IF DROP ELSE _CON-SEL ! THEN _CON-SYNC TRUE
    ELSE DROP FALSE THEN ;

: CONTROL-PAINT-CB  ( instance -- )
    _CON-ACTIVATE _CON-PROMPT @ ?DUP 0= IF EXIT THEN
    PRM-ACTIVE? 0= IF EXIT THEN
    _CON-E-SBAR @ ?DUP IF UTUI-ELEM-RGN _CON-PROMPT @ PRM-SET-BOUNDS THEN
    _CON-PROMPT @ WDG-DRAW ;

: CONTROL-REQUEST-CLOSE-CB  ( reason instance -- decision ) 2DROP APP-CLOSE-D-ALLOW ;

: CONTROL-SHUTDOWN-CB  ( instance -- )
    _CON-ACTIVATE
    _CON-E-BODY @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    _CON-LIST @ ?DUP IF LST-FREE 0 _CON-LIST ! THEN
    _CON-LIST-RGN @ ?DUP IF RGN-FREE 0 _CON-LIST-RGN ! THEN
    _CON-PROMPT @ ?DUP IF PRM-FREE 0 _CON-PROMPT ! THEN
    _CON-PROMPT-RGN @ ?DUP IF RGN-FREE 0 _CON-PROMPT-RGN ! THEN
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
    ['] CONTROL-SERVICE-CB OVER APP.SERVICE-XT !
    ['] CONTROL-PAINT-CB OVER APP.PAINT-XT !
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
