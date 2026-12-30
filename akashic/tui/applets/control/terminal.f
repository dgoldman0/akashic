\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Control's system browser and terminal. The browser carries identities
\ and grants of its own. It consumes no numbers in the command history.

PROVIDED akashic-tui-control-terminal

REQUIRE requests.f
REQUIRE ../../widgets/input.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../widgets/list.f
REQUIRE ../../../text/text-style.f

13 CONSTANT _CON-LINK-RESULT

: _CON-LINK-COUNT  ( -- n ) _CON-LINKS RTAB-COUNT@ ;
: _CON-LINK@  ( index -- row ) _CON-LINKS _CON-ITEM-SZ RTAB-NTH ;

: _CON-LINKS-CLEAR  ( -- )
    _CON-LINK-COUNT 0 ?DO I _CON-LINK@ _CON-RELEASE LOOP
    _CON-LINK-COUNT _CON-LINK-BASE +! 0 _CON-LINKS RTAB.COUNT ! ;

: _CON-LINK  ( a u kind id gen -- )
    _CON-LINKS _CON-ITEM-SZ RTAB-RESERVE IF 2DROP DROP 2DROP _CON-OOM EXIT THEN
    _CON-LINK-COUNT _CON-LINKS _CON-ITEM-SZ RTAB-INSERT >R
    R@ _CON-R-GEN + ! R@ _CON-R-ID + ! R@ _CON-R-KIND + !
    _CON-PLACES R@ _CON-R-SET + !
    R> _CON-R-TEXT + CV-STRING! IF _CON-OOM THEN ;
: _CON-SECTION+  ( a u -- ) _CON-SECTION 0 0 _CON-LINK ;
: _CON-CHOICE  ( a u xt -- ) _CON-SHORTCUT SWAP 0 _CON-LINK ;

\ Known display names for the shell's components. External components
\ retain the name they registered, including the namespace.
: _CON-NAME  ( inst -- a u )
    _CON-COMP-ID
    2DUP S" org.akashic.pad" STR-STR= IF 2DROP S" Pad" EXIT THEN
    2DUP S" org.akashic.fexplorer" STR-STR= IF 2DROP S" File Explorer" EXIT THEN
    2DUP S" org.akashic.agent" STR-STR= IF 2DROP S" Agent" EXIT THEN
    2DUP S" org.akashic.desk" STR-STR= IF 2DROP S" Desk" EXIT THEN
    2DUP S" org.akashic.sandbox" STR-STR= IF 2DROP S" Sandbox" EXIT THEN
    2DUP S" org.akashic.control" STR-STR= IF 2DROP S" Control" EXIT THEN
    2DUP S" org.akashic.grid" STR-STR= IF 2DROP S" Grid" EXIT THEN
    2DUP S" org.akashic.daybook" STR-STR= IF 2DROP S" Daybook" EXIT THEN
    2DUP S" org.akashic.streams" STR-STR= IF 2DROP S" Streams" EXIT THEN
    2DUP S" org.akashic.library" STR-STR= IF 2DROP S" Library" THEN ;

\ Keep the selection on the same instance or grant when another section
\ grows. A new row at the old screen position may run a different action.
: _CON-REMEMBER-LINK  ( i -- kind id gen )
    DUP _CON-LINK-COUNT U< IF
        _CON-LINK@ DUP _CON-R-KIND + @ SWAP _CON-ID
    ELSE DROP 0 0 0 THEN ;
: _CON-RESTORE-LINK  ( kind id gen -- )
    _CON-LINK-COUNT 0 ?DO
        I _CON-LINK@ DUP _CON-R-KIND + @ 4 PICK =
        OVER _CON-R-ID + @ 4 PICK = AND
        SWAP _CON-R-GEN + @ 2 PICK = AND IF
            I _CON-NAV @ LST-SELECT LEAVE
        THEN
    LOOP DROP 2DROP ;

: _CON-BROWSE-SYSTEM  ( -- )
    0 _CON-RUNNING-N !
    _CON-REG ?DUP IF
        S" Running" _CON-SECTION+
        _CON-LINK-COUNT _CON-RUNNING-START !
        DUP CREG.INST-N @ _CON-RUNNING-N !
        DUP CREG.INST-N @ 0 ?DO
            I OVER CREG-INST-NTH >R
            R@ _CON-NAME _CON-COMPONENT R@ CINST.ID @ R> CINST.GENERATION @ _CON-LINK
        LOOP DROP
    THEN
    _CON-PLACES DUP _CON-SHOWN-SET ! ?DUP IF
        S" Places" _CON-SECTION+
        DUP PLSET-REVISION DUP _CON-SHOWN-REV ! >R PLSET-FIRST BEGIN DUP WHILE
            DUP PLACE-LABEL _CON-PLACE 3 PICK R@ _CON-LINK PLACE-NEXT
        REPEAT DROP R> DROP
    THEN ;

\ Membership can change while the terminal is idle. Compare identities
\ as well as counts, since a close and an open can share one interval.
: _CON-SYSTEM-CHANGED?  ( -- flag )
    _CON-PLACES DUP _CON-SHOWN-SET @ <> IF DROP TRUE EXIT THEN
    ?DUP IF PLSET-REVISION _CON-SHOWN-REV @ <> IF TRUE EXIT THEN THEN
    _CON-REG ?DUP 0= IF _CON-RUNNING-N @ 0<> EXIT THEN
    DUP CREG.INST-N @ _CON-RUNNING-N @ <> IF DROP TRUE EXIT THEN
    _CON-RUNNING-N @ 0 ?DO
        I OVER CREG-INST-NTH I _CON-RUNNING-START @ + _CON-LINK@ _CON-ID
        2 PICK CINST.GENERATION @ <> SWAP ROT CINST.ID @ <> OR IF
            DROP TRUE UNLOOP EXIT
        THEN
    LOOP DROP FALSE ;

: _CON-BROWSE-WORK  ( -- )
    _CON-LAST-FILE @ _CON-AT ?DUP IF
        S" Recent file" _CON-SECTION+
        _CON-TEXT BEGIN 2DUP [CHAR] / STR-INDEX DUP 0< IF DROP FALSE
        ELSE 1+ /STRING TRUE THEN WHILE REPEAT
        _CON-LINK-RESULT _CON-LAST-FILE @ _CON-BASE @ _CON-LINK
    THEN
    _CON-BROWSE-TASKS-XT @ ?DUP IF EXECUTE THEN ;

: _CON-NAV-KEY  ( i list -- key )
    LST-CONTEXT@ _CON-ACTIVATE _CON-LINK-BASE @ + 1+ ;
: _CON-NAV-FIELD  ( i col list -- a u )
    LST-CONTEXT@ _CON-ACTIVATE DROP _CON-LINK@ _CON-TEXT ;
: _CON-NAV-FLAGS  ( i list -- flags )
    LST-CONTEXT@ _CON-ACTIVATE _CON-LINK@ _CON-R-KIND + @
    _CON-SECTION = IF LST-ROW-SECTION ELSE 0 THEN ;

: _CON-LINK-INDEX  ( link -- i|-1 )
    _CON-ID _CON-BASE @ = OVER _CON-AT 0<> AND IF EXIT THEN DROP -1 ;

\ Describe the browser item without allocating a result, changing the
\ terminal selection, or sending a request. Opening resolves it again.
: _CON-APP-PREVIEW  ( link -- action-a action-u )
    _CON-INSTANCE ?DUP 0= IF S" Unavailable" _CON-MSG+ 0 0 EXIT THEN
    CINST-DESC COMP.CAPS-N @ DUP NUM>STR _CON-MSG+
    DUP 1 = IF S"  operation" ELSE S"  operations" THEN _CON-MSG+
    IF S" Show operations" ELSE S" Show details" THEN ;

: _CON-PLACE-PREVIEW  ( link -- action-a action-u )
    _CON-GRANT ?DUP 0= IF S" Unavailable" _CON-MSG+ 0 0 EXIT THEN
    DUP PLACE-STATUS IF PLACE-WHY _CON-MSG+ S" Show details" EXIT THEN
    PLACE-WRITABLE? IF S" Writable" ELSE S" Read-only" THEN _CON-MSG+
    S" Check path" ;

: _CON-RESULT-PREVIEW  ( link -- action-a action-u )
    _CON-LINK-INDEX _CON-AT ?DUP 0= IF S" Unavailable" _CON-MSG+ 0 0 EXIT THEN
    DUP _CON-TAG _CON-MSG+ S"  " _CON-MSG+ DUP _CON-REF _CON-MSG+
    _CON-R-KIND + @ _CON-TASK = IF S" Show task" ELSE S" Show file" THEN ;

\ Text is read afresh for the selected file or live request. Raw command
\ output is never interpreted as a status or a task result.
: _CON-CARD-KEY  ( i list -- key )
    LST-CONTEXT@ _CON-ACTIVATE _CON-BASE @ + 1+ ;

: _CON-CAPTION  ( row -- a u )
    >R _CON-MSG-RST
    R@ _CON-R-KIND + @ CASE
        _CON-TYPED OF S" Command >" _CON-MSG+ ENDOF
        _CON-TASK OF S" Task    " _CON-MSG+ R@ _CON-TAG _CON-MSG+ ENDOF
        _CON-FILE OF
            R@ _CON-TAG _CON-MSG+
            R@ _CON-R-DETAIL + @ DUP 0< IF DROP ELSE
                S"     " _CON-MSG+ NUM>STR _CON-MSG+ S"  bytes" _CON-MSG+
            THEN
        ENDOF
        _CON-REQUEST OF S" Request    " _CON-MSG+ R@ _CON-TAG _CON-MSG+ ENDOF
        _CON-OP OF
            R@ _CON-R-VALUE + DUP CV-TYPE@ CV-T-STRING = IF
                _CON-STR _CON-MSG+ S"     " _CON-MSG+
            ELSE DROP THEN R@ _CON-TAG _CON-MSG+
        ENDOF
        R@ _CON-TAG _CON-MSG+
    ENDCASE
    R@ _CON-R-KIND + @ 1 _CON-VALUES 1+ WITHIN IF
        S"     " _CON-MSG+ R@ _CON-REF _CON-MSG+
        R@ _CON-R-WATCH + @ IF S"     Watching" _CON-MSG+ THEN
    THEN R> DROP _CON-MSG ;

: _CON-CARD-FIELD  ( i col list -- a u )
    LST-CONTEXT@ _CON-ACTIVATE SWAP _CON-ITEM
    SWAP IF _CON-TEXT ELSE _CON-CAPTION THEN ;

: _CON-LOOK  ( row column -- meaning )
    IF
        DUP _CON-R-KIND + @ _CON-TYPED = IF DROP TSTY-CODE EXIT THEN
        _CON-TAG S" Output" STR-STR= IF TSTY-STRONG ELSE TSTY-PLAIN THEN EXIT
    THEN
    DUP _CON-TAG S" Error" STR-STR= OVER _CON-TAG S" Refused" STR-STR= OR
    OVER _CON-TAG S" Failed" STR-STR= OR IF DROP TSTY-ERROR EXIT THEN
    _CON-R-KIND + @ CASE
        _CON-TYPED OF TSTY-KEYWORD ENDOF
        _CON-FILE OF TSTY-LINK ENDOF
        _CON-TASK OF TSTY-STRONG ENDOF
        _CON-OP OF TSTY-LINK ENDOF
        TSTY-HEADING SWAP
    ENDCASE ;

: _CON-CARD-STYLE  ( text-a text-u map row col list -- styled? )
    LST-CONTEXT@ _CON-ACTIVATE SWAP _CON-ITEM SWAP _CON-LOOK
    ?DUP IF >R SWAP R> FILL DROP TRUE ELSE DROP 2DROP FALSE THEN ;

: _CON-FOCUS-ENTRY  ( -- )
    _CON-E-ENTRY @ ?DUP IF UTUI-FOCUS! THEN ;
: _CON-ENTRY-TEXT  ( -- a u ) _CON-ENTRY-W @ INP-GET-TEXT ;
: _CON-SET-TEXT  ( a u -- ) _CON-ENTRY-W @ INP-SET-TEXT ;
: _CON-PLACEHOLDER  ( -- )
    _CON-SUBMIT-XT @ IF S" Type a command, Forth or Uroko. Try :help"
    ELSE S" Type a command. Try :help" THEN
    _CON-ENTRY-W @ INP-SET-PLACEHOLDER ;

\ History only contains lines a person entered. Up and Down skip
\ results. Stepping past the newest command restores the unfinished line.
: _CON-RECALL-RESET  ( -- ) -1 _CON-RECALL ! _CON-DRAFT CV-FREE ;
: _CON-RECALL-STEP  ( direction -- )
    _CON-RECALL @ DUP 0< IF
        DROP DUP 0> IF DROP EXIT THEN
        _CON-ENTRY-TEXT _CON-DRAFT CV-STRING! IF DROP _CON-OOM EXIT THEN
        _CON-COUNT
    THEN
    BEGIN OVER + DUP _CON-COUNT U< WHILE
        DUP _CON-ITEM _CON-R-KIND + @ _CON-TYPED = IF
            DUP _CON-RECALL ! _CON-ITEM _CON-TEXT _CON-SET-TEXT DROP EXIT
        THEN
    REPEAT NIP _CON-COUNT = IF
        _CON-DRAFT _CON-STR _CON-SET-TEXT _CON-RECALL-RESET
    THEN ;

\ Complete colon commands or a live capability after ":call ". A Tab
\ with a complete word still moves focus to the next widget.
: _CON-MATCH  ( prefix-a prefix-u a u -- )
    2OVER 2OVER 2SWAP STR-STARTS? 0= IF 2DROP 2DROP EXIT THEN
    2SWAP 2DROP
    _CON-MATCH-N @ IF
        DUP _CON-MATCH-U @ MIN 0 ?DO
            OVER I + C@ _CON-MATCH-A @ I + C@ <> IF I _CON-MATCH-U ! LEAVE THEN
        LOOP _CON-MATCH-U @ MIN _CON-MATCH-U ! DROP
    ELSE _CON-MATCH-U ! _CON-MATCH-A ! THEN
    1 _CON-MATCH-N +! ;

: _CON-COMMANDS  ( -- a u )
    S" :list :components :services :tasks :inspect :watch :unwatch :cancel :call :file :open :reveal :help :clear" ;
: _CON-MATCH-WORDS  ( prefix-a prefix-u a u -- )
    BEGIN DUP WHILE
        BL STR-SPLIT DROP 2>R 2OVER 2SWAP _CON-MATCH 2R>
    REPEAT 2DROP 2DROP ;
: _CON-MATCH-OPS  ( a u -- )
    _CON-REG ?DUP 0= IF 2DROP EXIT THEN
    DUP CREG.INST-N @ 0 ?DO
        I OVER CREG-INST-NTH CINST-DESC
        DUP COMP.CAPS-N @ 0 ?DO
            I OVER COMP-CAP-NTH CAP-ID 5 PICK 5 PICK 2SWAP _CON-MATCH
        LOOP DROP
    LOOP DROP 2DROP ;
: _CON-COMPLETE  ( -- handled? )
    0 _CON-MATCH-N !
    _CON-ENTRY-TEXT 2DUP S" :" STR-STARTS? 0= IF 2DROP FALSE EXIT THEN
    2DUP S" :call " STR-STARTS? IF
        6 /STRING DUP >R _CON-MATCH-OPS
        _CON-MATCH-N @ 0= _CON-MATCH-U @ R> <= OR IF FALSE EXIT THEN
        _CON-MSG-RST S" :call " _CON-MSG+ _CON-MATCH-A @ _CON-MATCH-U @ _CON-MSG+
        _CON-MSG _CON-SET-TEXT TRUE EXIT
    THEN
    DUP >R 2DUP _CON-COMMANDS _CON-MATCH-WORDS
    _CON-SUBMIT-XT @ IF S" :build :load :forth :uroko" _CON-MATCH-WORDS ELSE 2DROP THEN
    _CON-MATCH-N @ 0= _CON-MATCH-U @ R> <= OR IF FALSE EXIT THEN
    _CON-MATCH-A @ _CON-MATCH-U @ _CON-SET-TEXT TRUE ;
