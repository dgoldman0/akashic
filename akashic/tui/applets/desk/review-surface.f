\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  review-surface.f - Desk's review of what leaves the machine
\ =====================================================================
\  An overlay Desk opens above its tiles when an applet asks, through an
\  intent, for an operation whose effects reach outside the machine
\  (CAP-E-EXTERNAL), such as a post Pad asks a destination to send.  Desk
\  holds the request and shows what the operation's handler says it
\  would do, from its preview: a line naming the action, and the exact
\  text that would leave.  It is an ordinary UIDL dialog with a canonical
\  list in card mode, so it lowers to rich output like Desk's other
\  screens: its first card holds the action and the text, which breaks
\  into lines at the card's width with its own line feeds kept, and is
\  never chosen; its other rows are Refuse, then Send, so Enter alone
\  refuses, and so does Escape.  The text comes from outside Desk, so the
\  list shows it as untrusted text.
\
\  The screen keeps the person's answer, which Desk reads with RVS-CHOICE
\  after each key and each tick.  Desk carries the answer out, and closes
\  the screen once there is one, or once the request it shows was
\  withdrawn.
\
\  Public API:
\    RVS-DESC     ( -- desc )
\    RVS-OVERLAY? ( desc -- flag )
\    RVS-BOX      ( desc -- row col h w )
\    RVS-BIND     ( title-a title-u action-a action-u text-a text-u
\                   style-xt instance -- )
\    RVS-CHOICE   ( instance -- choice )   RVS-C-NONE, -REFUSE or -SEND
\ =====================================================================

PROVIDED akashic-desk-review-ui

REQUIRE ../../app-desc.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../region.f
REQUIRE ../../keys.f
REQUIRE ../../widgets/list.f

\ =====================================================================
\  State
\ =====================================================================

\ What the person chose.  The rows are the text, Refuse, then Send.
0 CONSTANT RVS-C-NONE
1 CONSTANT RVS-C-REFUSE
2 CONSTANT RVS-C-SEND

  0 CONSTANT _RVS-STYLE
  8 CONSTANT _RVS-LIST
 16 CONSTANT _RVS-LIST-RGN
 24 CONSTANT _RVS-E-LIST
 32 CONSTANT _RVS-CHOICE
 40 CONSTANT _RVS-ACTION-A     \ what the handler would do, borrowed from Desk
 48 CONSTANT _RVS-ACTION-U
 56 CONSTANT _RVS-TEXT-A       \ the exact text that would leave, borrowed
 64 CONSTANT _RVS-TEXT-U
 72 CONSTANT _RVS-TITLE-A      \ the operation's title, borrowed
 80 CONSTANT _RVS-TITLE-U
 88 CONSTANT _RVS-SHOWN        \ the title and the text are on the screen
 96 CONSTANT _RVS-SIZE

: _RVS.STYLE     ( s -- a ) _RVS-STYLE + ;
: _RVS.LIST      ( s -- a ) _RVS-LIST + ;
: _RVS.LIST-RGN  ( s -- a ) _RVS-LIST-RGN + ;
: _RVS.E-LIST    ( s -- a ) _RVS-E-LIST + ;
: _RVS.CHOICE    ( s -- a ) _RVS-CHOICE + ;
: _RVS.ACTION-A  ( s -- a ) _RVS-ACTION-A + ;
: _RVS.ACTION-U  ( s -- a ) _RVS-ACTION-U + ;
: _RVS.TEXT-A    ( s -- a ) _RVS-TEXT-A + ;
: _RVS.TEXT-U    ( s -- a ) _RVS-TEXT-U + ;
: _RVS.TITLE-A   ( s -- a ) _RVS-TITLE-A + ;
: _RVS.TITLE-U   ( s -- a ) _RVS-TITLE-U + ;
: _RVS.SHOWN     ( s -- a ) _RVS-SHOWN + ;

\ =====================================================================
\  Rows
\ =====================================================================

: _RVS-KEY  ( index widget -- key ) DROP 1+ ;

\ The text's card: the action, then the text; Refuse; Send.
: _RVS-FIELD  ( index column widget -- a u )
    LST-CONTEXT@ ROT                                ( column s index )
    CASE
        0 OF
            SWAP IF DUP _RVS.TEXT-A @ SWAP _RVS.TEXT-U @
            ELSE DUP _RVS.ACTION-A @ SWAP _RVS.ACTION-U @ THEN
        ENDOF
        1 OF DROP IF S" " ELSE S" Refuse" THEN ENDOF
        >R DROP IF S" " ELSE S" Send" THEN R>
    ENDCASE ;

\ The text's card is never chosen.
: _RVS-ROW  ( index widget -- flags ) DROP 0= IF LST-ROW-INERT ELSE 0 THEN ;

: _RVS-OPENED  ( index widget -- )
    LST-CONTEXT@ SWAP 1 = IF RVS-C-REFUSE ELSE RVS-C-SEND THEN
    SWAP _RVS.CHOICE ! ;

\ =====================================================================
\  Overlay lifecycle
\ =====================================================================

: _RVS-UIDL  ( -- a u )
    S" <uidl arrange=stack><dialog id=screen><label id=hint/><region id=rows/></dialog></uidl>" ;

: _RVS-HINT$  ( -- a u ) S" Up/Down choose  Enter answer  Esc refuse" ;

: _RVS-STYLE-ALL  ( s -- )
    _RVS.STYLE @ ?DUP IF UTUI-EACH-ELEM THEN ;

\ Activation runs with the overlay's UIDL context current, before each of
\ its events, ticks and paints: the screen takes the title and the text
\ Desk bound the first time.
: _RVS-ACTIVATE  ( instance -- )
    CINST-STATE >R
    R@ _RVS-STYLE-ALL
    R@ _RVS.SHOWN @ 0= IF
        -1 R@ _RVS.SHOWN !
        S" screen" UTUI-BY-ID ?DUP IF
            S" title" R@ _RVS.TITLE-A @ R@ _RVS.TITLE-U @ UTUI-SET-ATTR
        THEN
        R@ _RVS.LIST @ ?DUP IF LST-REFRESH THEN
    THEN
    R> DROP ;

\ Two columns: a card's first line, and the text under it, which wraps.
CREATE _RVS-COLUMNS LST-COLUMN-SIZE 2 * ALLOT

: _RVS-COLUMNS-INIT  ( -- )
    _RVS-COLUMNS LST-COLUMN-SIZE 2 * 0 FILL
    LST-TEXT-COLUMN _RVS-COLUMNS LST-COLUMN-KIND + !
    LST-TEXT-COLUMN _RVS-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-KIND + !
    LST-COLUMN-WRAP _RVS-COLUMNS LST-COLUMN-SIZE + LST-COLUMN-FLAGS + ! ;

: _RVS-INIT  ( instance -- )
    CINST-STATE >R
    R@ _RVS-SIZE 0 FILL
    S" hint" UTUI-BY-ID ?DUP IF S" text" _RVS-HINT$ UTUI-SET-ATTR THEN
    S" rows" UTUI-BY-ID DUP R@ _RVS.E-LIST ! 0= IF R> DROP EXIT THEN
    R@ _RVS.E-LIST @ UTUI-ELEM-RGN RGN-NEW DUP R@ _RVS.LIST-RGN !
    ['] _RVS-KEY ['] _RVS-FIELD LST-NEW
    LST-CARDS LST-UNTRUSTED OR OVER LST-MODE!
    ['] _RVS-ROW OVER LST-ROW-FLAGS!
    ['] _RVS-OPENED OVER LST-ON-OPEN
    DUP R@ _RVS.LIST !
    _RVS-COLUMNS 2 ROT LST-COLUMNS!
    R@ R@ _RVS.LIST @ LST-CONTEXT!
    3 R@ _RVS.LIST @ LST-ROWS!
    1 R@ _RVS.LIST @ LST-SELECT
    R@ _RVS.LIST @ R@ _RVS.E-LIST @ UTUI-WIDGET-SET
    R@ _RVS.E-LIST @ UTUI-FOCUS!
    R> DROP ;

: _RVS-SHUTDOWN  ( instance -- )
    CINST-STATE >R
    R@ _RVS.E-LIST @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    R@ _RVS.LIST @ ?DUP IF LST-FREE THEN
    R@ _RVS.LIST-RGN @ ?DUP IF RGN-FREE THEN
    R> _RVS-SIZE 0 FILL ;

: _RVS-EV-TYPE  ( ev -- type ) @ ;
: _RVS-EV-CODE  ( ev -- code ) 8 + @ ;

\ Escape refuses; every other key goes to the list.
: _RVS-EVENT  ( ev instance -- handled? )
    CINST-STATE >R
    DUP _RVS-EV-TYPE KEY-T-SPECIAL = IF
        DUP _RVS-EV-CODE KEY-ESC = IF
            DROP RVS-C-REFUSE R> _RVS.CHOICE ! -1 EXIT
        THEN
    THEN
    DROP R> DROP 0 ;

\ =====================================================================
\  Descriptor and Desk's interface
\ =====================================================================

CREATE RVS-DESC APP-DESC ALLOT
CREATE _RVS-COMP COMP-DESC ALLOT

: _RVS-SETUP  ( -- )
    _RVS-COLUMNS-INIT
    _RVS-COMP COMP-DESC-INIT
    S" org.akashic.desk.review" _RVS-COMP COMP.ID-U ! _RVS-COMP COMP.ID-A !
    S" 1.0.0" _RVS-COMP COMP.VERSION-U ! _RVS-COMP COMP.VERSION-A !
    _RVS-SIZE _RVS-COMP COMP.STATE-SIZE !
    RVS-DESC APP-DESC-INIT
    _RVS-COMP RVS-DESC APP.COMP-DESC !
    S" Review" RVS-DESC APP.TITLE-U ! RVS-DESC APP.TITLE-A !
    ['] _RVS-INIT RVS-DESC APP.INIT-XT !
    ['] _RVS-SHUTDOWN RVS-DESC APP.SHUTDOWN-XT !
    ['] _RVS-ACTIVATE RVS-DESC APP.ACTIVATE-XT !
    ['] _RVS-EVENT RVS-DESC APP.EVENT-XT !
    _RVS-UIDL RVS-DESC APP.UIDL-U ! RVS-DESC APP.UIDL-A ! ;

_RVS-SETUP

: RVS-OVERLAY?  ( desc -- flag )  RVS-DESC = ;

\ The centred box the review takes: as tall as the screen allows less the
\ taskbar and a row each side, as wide as a reading column.
: RVS-BOX  ( desc -- row col h w )
    DROP SCR-H 3 - 8 MAX
    SCR-W 4 - 76 MIN DUP 24 < IF DROP SCR-W 2 - THEN
    OVER SCR-H SWAP - 1- 2 / 0 MAX
    OVER SCR-W SWAP - 2 / 0 MAX
    2SWAP ;

\ Binds a launched review: its TITLE, what the handler would do, ACTION,
\ and the exact TEXT, each borrowed from Desk while the screen is open.
\ STYLE-XT ( elem -- ) styles each element, or is 0.
: RVS-BIND  ( title-a title-u action-a action-u text-a text-u style-xt instance -- )
    CINST-STATE >R
    R@ _RVS.STYLE !
    R@ _RVS.TEXT-U ! R@ _RVS.TEXT-A !
    R@ _RVS.ACTION-U ! R@ _RVS.ACTION-A !
    R@ _RVS.TITLE-U ! R@ _RVS.TITLE-A !
    0 R> _RVS.SHOWN ! ;

\ What the person chose, or RVS-C-NONE while they choose.
: RVS-CHOICE  ( instance -- choice ) CINST-STATE _RVS.CHOICE @ ;
