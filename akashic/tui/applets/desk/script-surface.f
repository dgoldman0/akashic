\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  script-surface.f - Desk's screen of a Practice's scripts
\ =====================================================================
\  An overlay Desk opens above its tiles on Alt+T: the scripts the
\  Practice runs, read through the view the script runner lends under
\  PSCRIPT-SCREEN$ (runtime/practice-script.f), so Desk names no script
\  and no runner.  Its rows are the view's own: each script with its
\  state, its triggers with the changes waiting, and its runs with their
\  outcomes and notes.  Enter opens a run to the calls it made, each
\  operation with what it lies within and its status, and Escape goes
\  back, then closes.  The keys act on the selected row, as the view
\  offers there: A approves, D disables or enables, N runs now, S stops
\  the run in progress, R runs a run again and K skips to now.  The
\  status line says what came of the last key, and the hint line which
\  keys the selected row takes.
\
\  The overlay is an ordinary UIDL document with a canonical list, so it
\  lowers to rich output like any applet's list.  Desk launches it, binds
\  it to the view, sends it every key while it is open, and after each
\  key and each tick calls SCRS-SERVICE, which carries out what the user
\  chose outside the overlay's own callbacks, follows the view's
\  revision so the rows stay current, and says whether to close.
\
\  Public API:
\    SCRS-DESC      ( -- desc )
\    SCRS-OVERLAY?  ( desc -- flag )
\    SCRS-BOX       ( desc -- row col h w )
\    SCRS-BIND      ( view style-xt instance -- )
\    SCRS-SERVICE   ( instance -- close? )
\ =====================================================================

PROVIDED akashic-desk-script-surface

REQUIRE ../../app-desc.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../region.f
REQUIRE ../../keys.f
REQUIRE ../../widgets/list.f
REQUIRE ../../../runtime/practice-script.f

\ =====================================================================
\  State
\ =====================================================================

  0 CONSTANT _SCRS-VIEW
  8 CONSTANT _SCRS-STYLE
 16 CONSTANT _SCRS-LIST
 24 CONSTANT _SCRS-LIST-RGN
 32 CONSTANT _SCRS-E-LIST
 40 CONSTANT _SCRS-E-STATUS
 48 CONSTANT _SCRS-E-HINT
 56 CONSTANT _SCRS-ACTION     \ the action the user chose, 0 for none
 64 CONSTANT _SCRS-ROW        \ and the row it was chosen on
 72 CONSTANT _SCRS-DONE       \ the user closed the screen
 80 CONSTANT _SCRS-SEEN       \ the view's revision the rows show
 88 CONSTANT _SCRS-SHOWN      \ whether the status line shows its text
 96 CONSTANT _SCRS-STATUS-A   \ the status line, a text this module holds
104 CONSTANT _SCRS-STATUS-U
112 CONSTANT _SCRS-HINT-U     \ the hint's length, in the buffer after it
120 CONSTANT _SCRS-HINT       \ 160 bytes
_SCRS-HINT 160 + CONSTANT _SCRS-SIZE

: _SCRS.VIEW      ( s -- a ) _SCRS-VIEW + ;
: _SCRS.STYLE     ( s -- a ) _SCRS-STYLE + ;
: _SCRS.LIST      ( s -- a ) _SCRS-LIST + ;
: _SCRS.LIST-RGN  ( s -- a ) _SCRS-LIST-RGN + ;
: _SCRS.E-LIST    ( s -- a ) _SCRS-E-LIST + ;
: _SCRS.E-STATUS  ( s -- a ) _SCRS-E-STATUS + ;
: _SCRS.E-HINT    ( s -- a ) _SCRS-E-HINT + ;
: _SCRS.ACTION    ( s -- a ) _SCRS-ACTION + ;
: _SCRS.ROW       ( s -- a ) _SCRS-ROW + ;
: _SCRS.DONE      ( s -- a ) _SCRS-DONE + ;
: _SCRS.SEEN      ( s -- a ) _SCRS-SEEN + ;
: _SCRS.SHOWN     ( s -- a ) _SCRS-SHOWN + ;
: _SCRS.STATUS-A  ( s -- a ) _SCRS-STATUS-A + ;
: _SCRS.STATUS-U  ( s -- a ) _SCRS-STATUS-U + ;
: _SCRS.HINT-U    ( s -- a ) _SCRS-HINT-U + ;
: _SCRS.HINT      ( s -- a ) _SCRS-HINT + ;

\ The view, or 0 when the screen is not bound to a valid one.
: _SCRS-VIEW@  ( s -- view | 0 )
    _SCRS.VIEW @ DUP IF DUP PSCV-VALID? 0= IF DROP 0 THEN THEN ;

: _SCRS-ROWS  ( s -- n ) _SCRS-VIEW@ ?DUP IF PSCV-ROWS ELSE 0 THEN ;

\ The actions row INDEX offers, or 0.
: _SCRS-ACTIONS  ( index s -- mask )
    _SCRS-VIEW@ ?DUP 0= IF DROP 0 EXIT THEN
    OVER 0< IF 2DROP 0 EXIT THEN
    2DUP PSCV-ROWS < 0= IF 2DROP 0 EXIT THEN
    PSCV-ACTIONS ;

\ The selected row, or -1.
: _SCRS-SELECTED  ( s -- index )
    _SCRS.LIST @ ?DUP IF LST-SELECTED ELSE -1 THEN ;

\ Sets the status line to A U, a text that lasts, and has it shown.
: _SCRS-SAY  ( a u s -- )
    TUCK _SCRS.STATUS-U ! TUCK _SCRS.STATUS-A ! 0 SWAP _SCRS.SHOWN ! ;

\ =====================================================================
\  The rows
\ =====================================================================

: _SCRS-KEY  ( index widget -- key ) DROP 1+ ;

: _SCRS-FIELD  ( index column widget -- address length )
    NIP LST-CONTEXT@ _SCRS-VIEW@ ?DUP 0= IF DROP 0 0 EXIT THEN
    2DUP PSCV-ROWS < 0= IF 2DROP 0 0 EXIT THEN
    PSCV-ROW ;

\ Enter opens the selected run to its calls, when the view offers it.
: _SCRS-OPENED  ( index widget -- )
    LST-CONTEXT@ 2DUP _SCRS-ACTIONS PSCV-A-OPEN AND 0= IF 2DROP EXIT THEN
    TUCK _SCRS.ROW ! PSCV-A-OPEN SWAP _SCRS.ACTION ! ;

\ The rows moved, or what they show did: the list keeps its place as far
\ as its rows allow.
: _SCRS-REFRESH  ( s -- )
    DUP _SCRS-VIEW@ ?DUP IF PSCV-REVISION OVER _SCRS.SEEN ! THEN
    DUP _SCRS.LIST @ ?DUP 0= IF DROP EXIT THEN
    >R _SCRS-ROWS R@ LST-RECOUNT R> LST-REFRESH ;

\ =====================================================================
\  The hint
\ =====================================================================

: _SCRS-HINT+  ( a u s -- )
    >R R@ _SCRS.HINT-U @ OVER + 160 > IF 2DROP R> DROP EXIT THEN
    R@ _SCRS.HINT R@ _SCRS.HINT-U @ + SWAP DUP R> _SCRS.HINT-U +! MOVE ;

\ The keys the selected row takes, then how to leave.
: _SCRS-HINT!  ( s -- )
    0 OVER _SCRS.HINT-U !
    S" Up/Down choose" 2 PICK _SCRS-HINT+
    DUP _SCRS-SELECTED OVER _SCRS-ACTIONS            ( s mask )
    DUP PSCV-A-APPROVE AND IF S"   A approve" 3 PICK _SCRS-HINT+ THEN
    DUP PSCV-A-DISABLE AND IF S"   D disable" 3 PICK _SCRS-HINT+ THEN
    DUP PSCV-A-ENABLE AND IF S"   D enable" 3 PICK _SCRS-HINT+ THEN
    DUP PSCV-A-RUN-NOW AND IF S"   N run now" 3 PICK _SCRS-HINT+ THEN
    DUP PSCV-A-STOP AND IF S"   S stop" 3 PICK _SCRS-HINT+ THEN
    DUP PSCV-A-RUN-AGAIN AND IF S"   R run again" 3 PICK _SCRS-HINT+ THEN
    DUP PSCV-A-SKIP AND IF S"   K skip to now" 3 PICK _SCRS-HINT+ THEN
    DUP PSCV-A-OPEN AND IF S"   Enter calls" 3 PICK _SCRS-HINT+ THEN
    PSCV-A-BACK AND IF S"   Esc back" ELSE S"   Esc close" THEN ROT _SCRS-HINT+ ;

\ =====================================================================
\  Overlay lifecycle
\ =====================================================================

: _SCRS-UIDL  ( -- a u )
    S" <uidl arrange=stack><dialog id=screen title=Scripts><label id=status/><label id=hint/><region id=rows/></dialog></uidl>" ;

CREATE _SCRS-COLUMNS LST-COLUMN-SIZE ALLOT

: _SCRS-COLUMNS-INIT  ( -- )
    _SCRS-COLUMNS LST-COLUMN-SIZE 0 FILL
    LST-TEXT-COLUMN _SCRS-COLUMNS LST-COLUMN-KIND + !
    LST-COLUMN-WRAP _SCRS-COLUMNS LST-COLUMN-FLAGS + ! ;

: _SCRS-STYLE-ALL  ( s -- )
    _SCRS.STYLE @ ?DUP IF UTUI-EACH-ELEM THEN ;

\ Activation runs with the overlay's UIDL context current, before each of
\ its events, ticks and paints.  It keeps the style, the rows, the hint
\ and the status line current.
: _SCRS-ACTIVATE  ( instance -- )
    CINST-STATE >R
    R@ _SCRS-STYLE-ALL
    R@ _SCRS-VIEW@ ?DUP IF PSCV-REVISION R@ _SCRS.SEEN @ <> IF R@ _SCRS-REFRESH THEN THEN
    R@ _SCRS.E-HINT @ ?DUP IF
        R@ _SCRS-HINT! S" text" R@ _SCRS.HINT R@ _SCRS.HINT-U @ UTUI-SET-ATTR
    THEN
    R@ _SCRS.SHOWN @ 0= IF
        -1 R@ _SCRS.SHOWN !
        R@ _SCRS.E-STATUS @ ?DUP IF
            S" text" R@ _SCRS.STATUS-A @ R@ _SCRS.STATUS-U @ UTUI-SET-ATTR
        THEN
    THEN
    R> DROP ;

: _SCRS-INIT  ( instance -- )
    CINST-STATE >R
    R@ _SCRS-SIZE 0 FILL
    -1 R@ _SCRS.SHOWN !
    S" status" UTUI-BY-ID R@ _SCRS.E-STATUS !
    S" hint" UTUI-BY-ID R@ _SCRS.E-HINT !
    S" rows" UTUI-BY-ID DUP R@ _SCRS.E-LIST ! 0= IF R> DROP EXIT THEN
    R@ _SCRS.E-LIST @ UTUI-ELEM-RGN RGN-NEW DUP R@ _SCRS.LIST-RGN !
    ['] _SCRS-KEY ['] _SCRS-FIELD LST-NEW
    LST-CARDS LST-UNTRUSTED OR OVER LST-MODE!
    ['] _SCRS-OPENED OVER LST-ON-OPEN
    DUP R@ _SCRS.LIST !
    _SCRS-COLUMNS 1 ROT LST-COLUMNS!
    R@ R@ _SCRS.LIST @ LST-CONTEXT!
    R@ _SCRS.LIST @ R@ _SCRS.E-LIST @ UTUI-WIDGET-SET
    R@ _SCRS.E-LIST @ UTUI-FOCUS!
    R> DROP ;

: _SCRS-SHUTDOWN  ( instance -- )
    CINST-STATE >R
    R@ _SCRS.E-LIST @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    R@ _SCRS.LIST @ ?DUP IF LST-FREE THEN
    R@ _SCRS.LIST-RGN @ ?DUP IF RGN-FREE THEN
    R> _SCRS-SIZE 0 FILL ;

: _SCRS-EV-TYPE  ( ev -- type ) @ ;
: _SCRS-EV-CODE  ( ev -- code ) 8 + @ ;
: _SCRS-EV-PLAIN?  ( ev -- flag )
    16 + @ KEY-MOD-CTRL KEY-MOD-ALT OR AND 0= ;

\ The actions key C names, lowercase, or 0: D names both disable and
\ enable, and the selected row offers one of them.
: _SCRS-KEY-ACTION  ( c -- action )
    CASE
        [CHAR] a OF PSCV-A-APPROVE ENDOF
        [CHAR] d OF PSCV-A-DISABLE PSCV-A-ENABLE OR ENDOF
        [CHAR] n OF PSCV-A-RUN-NOW ENDOF
        [CHAR] s OF PSCV-A-STOP ENDOF
        [CHAR] r OF PSCV-A-RUN-AGAIN ENDOF
        [CHAR] k OF PSCV-A-SKIP ENDOF
        >R 0 R>
    ENDCASE ;

\ Escape goes back from a run's calls, and otherwise closes the screen.
\ A key the selected row takes chooses its action; every other key goes
\ to the list.
: _SCRS-EVENT  ( ev instance -- handled? )
    CINST-STATE >R
    DUP _SCRS-EV-TYPE KEY-T-SPECIAL = IF
        DUP _SCRS-EV-CODE KEY-ESC = IF
            DROP
            0 R@ _SCRS-ACTIONS PSCV-A-BACK AND IF
                0 R@ _SCRS.ROW ! PSCV-A-BACK R@ _SCRS.ACTION !
            ELSE
                -1 R@ _SCRS.DONE !
            THEN
            R> DROP -1 EXIT
        THEN
    THEN
    DUP _SCRS-EV-TYPE KEY-T-CHAR = OVER _SCRS-EV-PLAIN? AND IF
        DUP _SCRS-EV-CODE 32 OR _SCRS-KEY-ACTION
        R@ _SCRS-SELECTED R@ _SCRS-ACTIONS AND ?DUP IF
            R@ _SCRS.ACTION ! R@ _SCRS-SELECTED R@ _SCRS.ROW !
            DROP R> DROP -1 EXIT
        THEN
    THEN
    DROP R> DROP 0 ;

\ =====================================================================
\  Descriptor and Desk's interface
\ =====================================================================

CREATE SCRS-DESC APP-DESC ALLOT
CREATE _SCRS-COMP COMP-DESC ALLOT

: _SCRS-SETUP  ( -- )
    _SCRS-COLUMNS-INIT
    _SCRS-COMP COMP-DESC-INIT
    S" org.akashic.desk.scripts" _SCRS-COMP COMP.ID-U ! _SCRS-COMP COMP.ID-A !
    S" 1.0.0" _SCRS-COMP COMP.VERSION-U ! _SCRS-COMP COMP.VERSION-A !
    _SCRS-SIZE _SCRS-COMP COMP.STATE-SIZE !
    SCRS-DESC APP-DESC-INIT
    _SCRS-COMP SCRS-DESC APP.COMP-DESC !
    S" Scripts" SCRS-DESC APP.TITLE-U ! SCRS-DESC APP.TITLE-A !
    ['] _SCRS-INIT SCRS-DESC APP.INIT-XT !
    ['] _SCRS-SHUTDOWN SCRS-DESC APP.SHUTDOWN-XT !
    ['] _SCRS-ACTIVATE SCRS-DESC APP.ACTIVATE-XT !
    ['] _SCRS-EVENT SCRS-DESC APP.EVENT-XT !
    _SCRS-UIDL SCRS-DESC APP.UIDL-U ! SCRS-DESC APP.UIDL-A ! ;

_SCRS-SETUP

: SCRS-OVERLAY?  ( desc -- flag ) SCRS-DESC = ;

\ The centred box the screen takes: as tall as the screen allows less
\ the taskbar and a row each side, as wide as a reading column.
: SCRS-BOX  ( desc -- row col h w )
    DROP SCR-H 3 - 6 MAX
    SCR-W 4 - 76 MIN DUP 24 < IF DROP SCR-W 2 - THEN
    OVER SCR-H SWAP - 1- 2 / 0 MAX
    OVER SCR-W SWAP - 2 / 0 MAX
    2SWAP ;

\ Binds a launched screen to VIEW, a scripts screen's view.  STYLE-XT
\ ( elem -- ) styles each element, or is 0.
: SCRS-BIND  ( view style-xt instance -- )
    CINST-STATE >R
    R@ _SCRS.STYLE ! R@ _SCRS.VIEW !
    R@ _SCRS-VIEW@ 0= IF
        S" The scripts cannot be shown" R@ _SCRS-SAY
    ELSE
        R@ _SCRS-ROWS 0= IF S" The Practice has no scripts" ELSE S" " THEN R@ _SCRS-SAY
    THEN
    R> _SCRS-REFRESH ;

\ What came of an action, in words.
: _SCRS-SAID$  ( status action -- a u )
    SWAP CASE
        PSCV-S-OK OF
            CASE
                PSCV-A-APPROVE OF S" Asked: answer the approval to allow it" ENDOF
                PSCV-A-DISABLE OF S" Disabled: it keeps its place and follows nothing" ENDOF
                PSCV-A-ENABLE OF S" Enabled" ENDOF
                PSCV-A-RUN-NOW OF S" Run now: it runs once its turn comes" ENDOF
                PSCV-A-STOP OF S" Stopping the run" ENDOF
                PSCV-A-RUN-AGAIN OF S" Run again: it runs once its turn comes" ENDOF
                PSCV-A-SKIP OF S" Skipped to now" ENDOF
                >R S" " R>
            ENDCASE
        ENDOF
        PSCV-S-STORE OF DROP S" Not done: the scripts' records cannot be written" ENDOF
        >R DROP S" Not done: not now" R>
    ENDCASE ;

\ Carries out what the user chose, follows the view's revision so the
\ rows stay current, and says whether Desk should close the screen.
\ Desk calls it after the host dispatches each key and on each tick,
\ never from inside the overlay's callbacks.
: SCRS-SERVICE  ( instance -- close? )
    CINST-STATE
    DUP _SCRS.DONE @ IF DROP -1 EXIT THEN
    DUP _SCRS-VIEW@ 0= IF DROP 0 EXIT THEN
    DUP _SCRS.ACTION @ ?DUP IF
        0 2 PICK _SCRS.ACTION !
        OVER _SCRS.ROW @ 2 PICK _SCRS-ACTIONS AND ?DUP IF   ( s action )
            DUP 2 PICK _SCRS.ROW @ 3 PICK _SCRS-VIEW@ PSCV-ACT    ( s action status )
            OVER DUP PSCV-A-OPEN = SWAP PSCV-A-BACK = OR IF
                2DROP S" " 2 PICK _SCRS-SAY
            ELSE
                SWAP _SCRS-SAID$ 2 PICK _SCRS-SAY
            THEN
        ELSE
            S" Not done: not on this row" 2 PICK _SCRS-SAY
        THEN
    THEN
    DUP _SCRS-VIEW@ PSCV-REVISION OVER _SCRS.SEEN @ <> IF DUP _SCRS-REFRESH THEN
    DROP 0 ;
