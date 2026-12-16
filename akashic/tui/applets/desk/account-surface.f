\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  account-surface.f - Desk's sheet for the Bluesky account
\ =====================================================================
\  An overlay Desk opens above its tiles with Alt+B, or when an applet
\  asks through the account service: an ordinary UIDL dialog with a
\  status line, a key hint and a canonical list, so it lowers to rich
\  output like any applet's list.  The status line names what the
\  account is doing.  The list's rows say more, then offer what the
\  account's phase allows:
\
\    signed out                Sign in
\    finding, asking,
\    finishing, checking       Cancel
\    waiting                   Paste the address, Make a new link, Cancel
\    signed in, opening        Check the session now, Sign out
\
\  The sheet shows the view Desk's account part keeps current each tick
\  (ACSV-SIZE): the owner's phase and reason, its handle and DID, its link
\  and when its session ends.  It acts on nothing itself: the part calls
\  ACS-SERVICE after each key and each tick, and once it says to close,
\  carries out ACS-CHOSEN, asking for a handle or an address in Desk's
\  prompt.  Escape closes the sheet; a sign-in under way goes on.
\
\  The text rows are the view's prose, broken after a space to fit the
\  list's width, and the browser link, cut at that width and not at its
\  punctuation.  Each of the link's rows but the last fills the list from
\  frame to frame, as text cut at a panel's width does on a terminal, so
\  that a copy from the screen takes the link whole, as one line.  The
\  text rows are inert: the selection, a press and a renderer's item
\  events pass over them, so Up and Down move among the actions only, and
\  Enter chooses one.  The sheet's
\  height follows its rows: Desk places it again when
\  ACS-HEIGHT-CHANGED? says so.
\
\  Public API:
\    ACS-DESC       ( -- desc )
\    ACS-OVERLAY?   ( desc -- flag )
\    ACS-BOX        ( desc -- row col h w )
\    ACS-BIND       ( view style-xt instance -- )
\    ACS-REFRESH    ( instance -- )   the view moved
\    ACS-SERVICE    ( instance -- close? )
\    ACS-CHOSEN     ( instance -- action )
\    ACS-HEIGHT-CHANGED? ( -- flag )
\    ACS-REASON$    ( reason -- a u )  why an attempt stopped, or nothing
\  The view: ACSV.PHASE, ACSV.REASON, ACSV.END-MS, ACSV.HANDLE-A,
\  ACSV.HANDLE-U, ACSV.LINK-A, ACSV.LINK-U, ACSV.DID-A and ACSV.DID-U,
\  ACSV-SIZE bytes.  The
\  reason is the owner's, or one of Desk's own for an attempt it refuses
\  before the owner starts it: ACS-R-NO-SERVICE, while Desk's network
\  service is not running, and ACS-R-NO-ROUTE, while the machine's
\  network has no way out to a public host.  After the person signs out,
\  the reason says what the account's server did with the request to
\  end the session, and the sheet says it as it is, not as an attempt
\  that stopped.
\  The actions: ACS-NONE, after Escape, then ACS-SIGN-IN, ACS-PASTE,
\  ACS-NEW-LINK, ACS-CANCEL, ACS-CHECK and ACS-SIGN-OUT.
\ =====================================================================

PROVIDED akashic-desk-account-ui

REQUIRE ../../app-desc.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../region.f
REQUIRE ../../keys.f
REQUIRE ../../widgets/list.f
REQUIRE ../../../utils/string.f
REQUIRE ../../../utils/datetime.f
REQUIRE ../../../atproto/handle.f
REQUIRE ../../../atproto/did.f
REQUIRE ../../../atproto/account-vocabulary.f

\ =====================================================================
\  The view and the actions
\ =====================================================================

 0 CONSTANT _ACSV-PHASE
 8 CONSTANT _ACSV-REASON
16 CONSTANT _ACSV-END-MS
24 CONSTANT _ACSV-HANDLE-A
32 CONSTANT _ACSV-HANDLE-U
40 CONSTANT _ACSV-LINK-A
48 CONSTANT _ACSV-LINK-U
56 CONSTANT _ACSV-DID-A
64 CONSTANT _ACSV-DID-U
72 CONSTANT ACSV-SIZE

: ACSV.PHASE     ( view -- a ) _ACSV-PHASE + ;
: ACSV.REASON    ( view -- a ) _ACSV-REASON + ;
: ACSV.END-MS    ( view -- a ) _ACSV-END-MS + ;
: ACSV.HANDLE-A  ( view -- a ) _ACSV-HANDLE-A + ;
: ACSV.HANDLE-U  ( view -- a ) _ACSV-HANDLE-U + ;
: ACSV.LINK-A    ( view -- a ) _ACSV-LINK-A + ;
: ACSV.LINK-U    ( view -- a ) _ACSV-LINK-U + ;
: ACSV.DID-A     ( view -- a ) _ACSV-DID-A + ;
: ACSV.DID-U     ( view -- a ) _ACSV-DID-U + ;

\ Desk's own reasons, numbered apart from the owner's
\ (account-vocabulary.f).
64 CONSTANT ACS-R-NO-SERVICE
65 CONSTANT ACS-R-NO-ROUTE

0 CONSTANT ACS-NONE
1 CONSTANT ACS-SIGN-IN
2 CONSTANT ACS-PASTE
3 CONSTANT ACS-NEW-LINK
4 CONSTANT ACS-CANCEL
5 CONSTANT ACS-CHECK
6 CONSTANT ACS-SIGN-OUT

\ The action of action row INDEX in PHASE, or ACS-NONE past them.
: _ACS-ACTION  ( index phase -- action )
    CASE
        ATACCT-SIGNED-OUT OF 0= IF ACS-SIGN-IN ELSE ACS-NONE THEN ENDOF
        ATACCT-WAITING OF
            CASE
                0 OF ACS-PASTE ENDOF
                1 OF ACS-NEW-LINK ENDOF
                2 OF ACS-CANCEL ENDOF
                >R ACS-NONE R>
            ENDCASE
        ENDOF
        ATACCT-SIGNED-IN OF
            CASE
                0 OF ACS-CHECK ENDOF
                1 OF ACS-SIGN-OUT ENDOF
                >R ACS-NONE R>
            ENDCASE
        ENDOF
        ATACCT-OPENING OF
            CASE
                0 OF ACS-CHECK ENDOF
                1 OF ACS-SIGN-OUT ENDOF
                >R ACS-NONE R>
            ENDCASE
        ENDOF
        ATACCT-SIGNING-OUT OF DROP ACS-NONE ENDOF
        >R 0= IF ACS-CANCEL ELSE ACS-NONE THEN R>
    ENDCASE ;

: _ACS-ACTION-N  ( phase -- n )
    CASE
        ATACCT-WAITING OF 3 ENDOF
        ATACCT-SIGNED-IN OF 2 ENDOF
        ATACCT-OPENING OF 2 ENDOF
        ATACCT-SIGNING-OUT OF 0 ENDOF
        >R 1 R>
    ENDCASE ;

: _ACS-ACTION$  ( action -- a u )
    CASE
        ACS-SIGN-IN OF S" Sign in" ENDOF
        ACS-PASTE OF S" Paste the address from the browser" ENDOF
        ACS-NEW-LINK OF S" Make a new link" ENDOF
        ACS-CANCEL OF S" Cancel" ENDOF
        ACS-CHECK OF S" Check the session now" ENDOF
        ACS-SIGN-OUT OF S" Sign out" ENDOF
        >R 0 0 R>
    ENDCASE ;

\ What the account is doing, for the status line.
: _ACS-PHASE$  ( phase -- a u )
    CASE
        ATACCT-SIGNED-OUT OF S" Not signed in to Bluesky" ENDOF
        ATACCT-FINDING OF S" Finding the account and its server" ENDOF
        ATACCT-ASKING OF S" Asking the server for a sign-in link" ENDOF
        ATACCT-WAITING OF S" Waiting for the browser" ENDOF
        ATACCT-FINISHING OF S" Finishing the sign-in" ENDOF
        ATACCT-SIGNED-IN OF S" Signed in to Bluesky" ENDOF
        ATACCT-CHECKING OF S" Checking the session" ENDOF
        ATACCT-SIGNING-OUT OF S" Signing out" ENDOF
        ATACCT-OPENING OF S" Opening the saved session" ENDOF
        >R 0 0 R>
    ENDCASE ;

\ Why the last attempt stopped, as the person reads it, or nothing.
: ACS-REASON$  ( reason -- a u )
    CASE
        ACS-R-NO-SERVICE OF S" Desk's network service is not running." ENDOF
        ACS-R-NO-ROUTE OF S" This machine is not connected to the internet." ENDOF
        ATACCT-R-NOT-FOUND OF S" No account was found by that name." ENDOF
        ATACCT-R-SERVER OF
            S" The account's server refused the sign-in or answered wrongly." ENDOF
        ATACCT-R-NETWORK OF
            S" The network failed, or the server did not answer in time." ENDOF
        ATACCT-R-DECLINED OF S" The sign-in was declined in the browser." ENDOF
        ATACCT-R-GRANT OF
            S" The server granted another account, or less than a sign-in needs." ENDOF
        ATACCT-R-RENEWAL OF
            S" The session could not be renewed, so it was signed out." ENDOF
        ATACCT-R-STORE OF S" The session could not be kept in the vault." ENDOF
        ATACCT-R-LOCKED OF S" The keyring is locked." ENDOF
        ATACCT-R-MEMORY OF S" Not enough memory was left for the sign-in." ENDOF
        ATACCT-R-ENDED OF S" The two-week session ended." ENDOF
        ATACCT-R-LOST OF
            S" The session saved before the restart could not be opened, so it was signed out." ENDOF
        ATACCT-R-OUT-REVOKED OF
            S" Signed out. The account's server accepted the request to end the session." ENDOF
        ATACCT-R-OUT-REFUSED OF
            S" Signed out on this machine. The account's server refused the request to end the session." ENDOF
        ATACCT-R-OUT-UNANSWERED OF
            S" Signed out on this machine. The account's server did not answer the request to end the session." ENDOF
        ATACCT-R-OUT-NO-ENDPOINT OF
            S" Signed out on this machine. The account's server offers no way to end the session from here." ENDOF
        ATACCT-R-OUT-UNASKED OF
            S" Signed out on this machine. The account's server was not asked to end the session." ENDOF
        >R 0 0 R>
    ENDCASE ;

\ Whether REASON tells what signing out found at the server.
: _ACS-OUT-REASON?  ( reason -- flag )
    ATACCT-R-OUT-REVOKED ATACCT-R-OUT-UNASKED 1+ WITHIN ;

: _ACS-HINT$  ( -- a u ) S" Up/Down choose  Enter select  Esc close" ;

\ =====================================================================
\  State
\ =====================================================================

\ The sentence that names the account: the longest handle or DID, and the
\ rest.
AT-HANDLE-LENGTH-MAX DID-LENGTH-MAX MAX 48 + CONSTANT _ACS-LINE-MAX

  0 CONSTANT _ACS-VIEW
  8 CONSTANT _ACS-STYLE
 16 CONSTANT _ACS-LIST
 24 CONSTANT _ACS-LIST-RGN
 32 CONSTANT _ACS-E-LIST
 40 CONSTANT _ACS-E-STATUS
 48 CONSTANT _ACS-CHOSEN     \ the action chosen, ACS-NONE until one is
 56 CONSTANT _ACS-DONE       \ an action was chosen, or Escape closed it
 64 CONSTANT _ACS-PHASE      \ the phase the rows were made for
 72 CONSTANT _ACS-FIRST      \ the row of the first action
 80 CONSTANT _ACS-STALE      \ the view moved since the rows were made
 88 CONSTANT _ACS-LINE-U
 96 CONSTANT _ACS-LINE-AT
_ACS-LINE-AT _ACS-LINE-MAX + CONSTANT _ACS-SIZE

: _ACS.VIEW      ( s -- a ) _ACS-VIEW + ;
: _ACS.STYLE     ( s -- a ) _ACS-STYLE + ;
: _ACS.LIST      ( s -- a ) _ACS-LIST + ;
: _ACS.LIST-RGN  ( s -- a ) _ACS-LIST-RGN + ;
: _ACS.E-LIST    ( s -- a ) _ACS-E-LIST + ;
: _ACS.E-STATUS  ( s -- a ) _ACS-E-STATUS + ;
: _ACS.CHOSEN    ( s -- a ) _ACS-CHOSEN + ;
: _ACS.DONE      ( s -- a ) _ACS-DONE + ;
: _ACS.PHASE     ( s -- a ) _ACS-PHASE + ;
: _ACS.FIRST     ( s -- a ) _ACS-FIRST + ;
: _ACS.STALE     ( s -- a ) _ACS-STALE + ;
: _ACS.LINE-U    ( s -- a ) _ACS-LINE-U + ;
: _ACS.LINE      ( s -- a ) _ACS-LINE-AT + ;

: _ACS-VIEW-PHASE  ( s -- phase )
    _ACS.VIEW @ ?DUP IF ACSV.PHASE @ ELSE ATACCT-SIGNED-OUT THEN ;

\ Appends A U to the sheet's sentence, as far as it has room.
: _ACS-SAY+  ( a u s -- )
    >R _ACS-LINE-MAX R@ _ACS.LINE-U @ - MIN 0 MAX
    R@ _ACS.LINE R@ _ACS.LINE-U @ + SWAP DUP >R MOVE
    R> R> _ACS.LINE-U +! ;

: _ACS-MONTH$  ( month -- a u )
    1- 0 MAX 11 MIN 3 * S" JanFebMarAprMayJunJulAugSepOctNovDec" DROP + 3 ;

\ "Signed in as @HANDLE until 18 Dec." in the sheet's sentence, or the
\ DID for an account with no verified handle; the date is the session's
\ end, in UTC.
: _ACS-SIGNED-IN-LINE  ( s -- )
    >R 0 R@ _ACS.LINE-U !
    S" Signed in as " R@ _ACS-SAY+
    R@ _ACS.VIEW @ DUP ACSV.HANDLE-U @ IF
        S" @" R@ _ACS-SAY+
        DUP ACSV.HANDLE-A @ SWAP ACSV.HANDLE-U @ R@ _ACS-SAY+
    ELSE
        DUP ACSV.DID-A @ SWAP ACSV.DID-U @ R@ _ACS-SAY+
    THEN
    R@ _ACS.VIEW @ ACSV.END-MS @ 1000 / DT-EPOCH-S>YMD
    DT-STATUS-VALID? IF
        S"  until " R@ _ACS-SAY+
        NUM>STR R@ _ACS-SAY+  S"  " R@ _ACS-SAY+
        _ACS-MONTH$ R@ _ACS-SAY+ DROP
    ELSE
        2DROP DROP
    THEN
    S" ." R> _ACS-SAY+ ;

\ =====================================================================
\  The rows
\ =====================================================================
\  One walk lays the rows out at a width, for counting them and for the
\  text of one: prose is broken after a space short of the last column,
\  the link is cut at the width, a blank row parts them from the actions,
\  and each action takes a row.  Only text cut at the width reaches the
\  last column, so a copy from the screen joins exactly the rows that
\  were cut and keeps the line breaks of the rest.

VARIABLE _ACW-ROW     \ the next row
VARIABLE _ACW-W       \ the width rows are fitted to
VARIABLE _ACW-XT      \ ( a u row kind -- ) for each row, or 0 to count
VARIABLE _ACW-S       \ the sheet's state
VARIABLE _ACF-A

\ The kinds of row: text, and an action.
0 CONSTANT _ACS-K-TEXT
1 CONSTANT _ACS-K-ACTION

: _ACS-W  ( -- w ) _ACW-W @ 1 MAX ;

: _ACS-ROW  ( a u kind -- )
    _ACW-XT @ ?DUP IF >R _ACW-ROW @ SWAP R> EXECUTE ELSE DROP 2DROP THEN
    1 _ACW-ROW +! ;

: _ACS-BLANK  ( -- ) 0 0 _ACS-K-TEXT _ACS-ROW ;

\ A U cut into rows of the width.
: _ACS-HARD  ( a u -- )
    BEGIN DUP WHILE
        2DUP _ACS-W MIN _ACS-K-TEXT _ACS-ROW
        DUP _ACS-W MIN /STRING
    REPEAT 2DROP ;

\ The bytes of A U a row takes, and the bytes it uses up: the row ends
\ before the last space that lets it fit short of the last column, or a
\ word longer than that is cut at the width.
: _ACS-BREAK  ( a u -- line-u skip-u )
    DUP _ACS-W < IF NIP DUP EXIT THEN
    DROP _ACF-A !
    _ACS-W 1- BEGIN DUP 0> WHILE
        _ACF-A @ OVER + C@ 32 = IF DUP 1+ EXIT THEN
        1-
    REPEAT
    DROP _ACS-W DUP ;

: _ACS-PROSE  ( a u -- )
    BEGIN DUP WHILE
        2DUP _ACS-BREAK >R  2 PICK SWAP _ACS-K-TEXT _ACS-ROW  R> /STRING
    REPEAT 2DROP ;

\ The account's sentence, then why its last step stopped, if one did.
: _ACS-ACCOUNT-ROWS  ( view -- )
    _ACW-S @ DUP _ACS-SIGNED-IN-LINE
    DUP _ACS.LINE SWAP _ACS.LINE-U @ _ACS-PROSE
    ACSV.REASON @ ACS-REASON$ ?DUP IF _ACS-PROSE ELSE DROP THEN ;

: _ACS-BODY  ( -- )
    _ACW-S @ _ACS.VIEW @ ?DUP 0= IF EXIT THEN >R
    R@ ACSV.PHASE @ CASE
        ATACCT-SIGNED-OUT OF
            R@ ACSV.REASON @ ACS-REASON$ DUP IF
                R@ ACSV.REASON @ _ACS-OUT-REASON? 0= IF
                    S" The last attempt stopped:" _ACS-PROSE
                THEN
                _ACS-PROSE
            ELSE 2DROP THEN
        ENDOF
        ATACCT-WAITING OF
            S" Open this link in a browser, sign in, and approve http://localhost:"
            _ACS-PROSE _ACS-BLANK
            R@ ACSV.LINK-A @ R@ ACSV.LINK-U @ _ACS-HARD _ACS-BLANK
            S" The browser then shows a page that does not load. Copy its whole address, then choose Paste."
            _ACS-PROSE
        ENDOF
        ATACCT-SIGNED-IN OF R@ _ACS-ACCOUNT-ROWS ENDOF
        ATACCT-OPENING OF R@ _ACS-ACCOUNT-ROWS ENDOF
    ENDCASE
    R> DROP ;

: _ACS-ACTIONS  ( -- )
    _ACW-S @ _ACS-VIEW-PHASE DUP _ACS-ACTION-N 0 ?DO
        I OVER _ACS-ACTION _ACS-ACTION$ _ACS-K-ACTION _ACS-ROW
    LOOP DROP ;

\ The rows of sheet S at width W, each handed to XT, or counted when XT
\ is 0; and the row of the first action.
: _ACS-WALK  ( s w xt -- rows first )
    _ACW-XT ! _ACW-W ! _ACW-S !  0 _ACW-ROW !
    _ACS-BODY _ACW-ROW @ IF _ACS-BLANK THEN
    _ACW-ROW @ _ACS-ACTIONS
    _ACW-ROW @ SWAP ;

\ The text of one row, found by a walk that keeps only that row.
VARIABLE _ACR-WANT
VARIABLE _ACR-A
VARIABLE _ACR-U
: _ACS-KEEP  ( a u row kind -- )
    DROP _ACR-WANT @ = IF _ACR-U ! _ACR-A ! ELSE 2DROP THEN ;

: _ACS-ROW$  ( index s w -- a u )
    ROT _ACR-WANT !  0 _ACR-A ! 0 _ACR-U !
    ['] _ACS-KEEP _ACS-WALK 2DROP
    _ACR-A @ _ACR-U @ ;

\ The width the list's text takes: its region's whole width, where a list
\ of one text column draws its rows, in CELL and rich alike.
: _ACS-LIST-W  ( s -- w )
    _ACS.LIST-RGN @ ?DUP IF RGN-W 1 MAX ELSE 1 THEN ;

\ =====================================================================
\  The list
\ =====================================================================

\ A row's key: an action's own code past every text row's, which
\ number from one.
: _ACS-KEY  ( index widget -- key )
    LST-CONTEXT@ >R
    DUP R@ _ACS.FIRST @ < IF R> DROP 1+ EXIT THEN
    R@ _ACS.FIRST @ - R> _ACS-VIEW-PHASE _ACS-ACTION 1000000 + ;

: _ACS-FIELD  ( index column widget -- a u )
    NIP LST-CONTEXT@ DUP _ACS-LIST-W _ACS-ROW$ ;

\ The action of list row INDEX, or ACS-NONE on a text row.
: _ACS-ROW-ACTION  ( index s -- action )
    >R R@ _ACS.FIRST @ - DUP 0< IF DROP R> DROP ACS-NONE EXIT THEN
    R> _ACS-VIEW-PHASE _ACS-ACTION ;

: _ACS-CHOOSE  ( index s -- )
    >R R@ _ACS-ROW-ACTION
    DUP ACS-NONE = IF DROP R> DROP EXIT THEN
    R@ _ACS.CHOSEN !  -1 R> _ACS.DONE ! ;

\ The text rows are inert: only the actions take the selection.
: _ACS-ROW-FLAGS  ( index widget -- flags )
    LST-CONTEXT@ _ACS.FIRST @ < IF LST-ROW-INERT ELSE 0 THEN ;

\ Enter on an action's row, or an OPEN on it, chooses its action, and the
\ sheet closes.
: _ACS-OPENED  ( index widget -- )  LST-CONTEXT@ _ACS-CHOOSE ;

\ Makes the rows for the view, the first action selected.
: _ACS-ROWS  ( s -- )
    DUP _ACS-VIEW-PHASE OVER _ACS.PHASE !
    0 OVER _ACS.STALE !
    DUP _ACS.LIST @ ?DUP 0= IF DROP EXIT THEN >R
    DUP DUP _ACS-LIST-W 0 _ACS-WALK          ( s rows first )
    ROT _ACS.FIRST !
    R@ LST-ROWS!
    R@ LST-COUNT IF
        R@ LST-CONTEXT@ _ACS.FIRST @ R@ LST-COUNT 1- MIN R@ LST-SELECT
    THEN
    R> LST-REFRESH ;

\ Up and Down move the selection among the actions, as far as they go.
: _ACS-MOVE  ( delta s -- )
    DUP _ACS.LIST @ ?DUP 0= IF 2DROP EXIT THEN >R
    R@ LST-COUNT 0= IF DROP R> 2DROP EXIT THEN
    R@ LST-SELECTED ROT +
    OVER _ACS.FIRST @ MAX  R@ LST-COUNT 1- MIN
    R> LST-SELECT DROP ;

\ =====================================================================
\  Overlay lifecycle
\ =====================================================================

: _ACS-UIDL  ( -- a u )
    S" <uidl arrange=stack><dialog id=screen title=Bluesky><label id=status/><label id=hint/><region id=rows/></dialog></uidl>" ;

: _ACS-STYLE-ALL  ( s -- )
    _ACS.STYLE @ ?DUP IF UTUI-EACH-ELEM THEN ;

: _ACS-STATUS!  ( s -- )
    DUP _ACS.E-STATUS @ ?DUP 0= IF DROP EXIT THEN
    SWAP _ACS-VIEW-PHASE _ACS-PHASE$
    >R >R S" text" R> R> UTUI-SET-ATTR ;

\ The sheet Desk's box was last computed for, and its rows then.
VARIABLE _ACS-CURRENT
VARIABLE _ACS-BOXED

\ Activation runs with the overlay's UIDL context current, before each of
\ its events, ticks and paints.  It keeps the style current and, when
\ the view has moved, makes the rows and the status line again.
: _ACS-ACTIVATE  ( instance -- )
    CINST-STATE >R
    R@ _ACS-STYLE-ALL
    R@ _ACS.STALE @ R@ _ACS-VIEW-PHASE R@ _ACS.PHASE @ <> OR IF
        R@ _ACS-ROWS  R@ _ACS-STATUS!
    THEN
    R> DROP ;

CREATE _ACS-COLUMNS LST-COLUMN-SIZE ALLOT

: _ACS-COLUMNS-INIT  ( -- )
    _ACS-COLUMNS LST-COLUMN-SIZE 0 FILL
    LST-TEXT-COLUMN _ACS-COLUMNS LST-COLUMN-KIND + ! ;

: _ACS-INIT  ( instance -- )
    CINST-STATE >R
    R@ _ACS-SIZE 0 FILL
    S" status" UTUI-BY-ID R@ _ACS.E-STATUS !
    S" hint" UTUI-BY-ID ?DUP IF S" text" _ACS-HINT$ UTUI-SET-ATTR THEN
    S" rows" UTUI-BY-ID DUP R@ _ACS.E-LIST ! 0= IF R> DROP EXIT THEN
    R@ _ACS.E-LIST @ UTUI-ELEM-RGN RGN-NEW DUP R@ _ACS.LIST-RGN !
    ['] _ACS-KEY ['] _ACS-FIELD LST-NEW
    ['] _ACS-OPENED OVER LST-ON-OPEN
    ['] _ACS-ROW-FLAGS OVER LST-ROW-FLAGS!
    LST-UNTRUSTED OVER LST-MODE!
    DUP R@ _ACS.LIST !
    _ACS-COLUMNS 1 ROT LST-COLUMNS!
    R@ R@ _ACS.LIST @ LST-CONTEXT!
    R@ _ACS.LIST @ R@ _ACS.E-LIST @ UTUI-WIDGET-SET
    R@ _ACS.E-LIST @ UTUI-FOCUS!
    R> DROP ;

: _ACS-SHUTDOWN  ( instance -- )
    CINST-STATE >R
    R@ _ACS.E-LIST @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    R@ _ACS.LIST @ ?DUP IF LST-FREE THEN
    R@ _ACS.LIST-RGN @ ?DUP IF RGN-FREE THEN
    R@ _ACS-CURRENT @ = IF 0 _ACS-CURRENT ! THEN
    R> _ACS-SIZE 0 FILL ;

: _ACS-EV-TYPE  ( ev -- type ) @ ;
: _ACS-EV-CODE  ( ev -- code ) 8 + @ ;

\ Escape closes the sheet choosing nothing; Up and Down move among the
\ actions and Enter chooses the selected one.  Every other key goes to
\ the list.
: _ACS-EVENT  ( ev instance -- handled? )
    CINST-STATE >R
    DUP _ACS-EV-TYPE KEY-T-SPECIAL <> IF DROP R> DROP 0 EXIT THEN
    _ACS-EV-CODE CASE
        KEY-ESC OF ACS-NONE R@ _ACS.CHOSEN !  -1 R@ _ACS.DONE ! ENDOF
        KEY-UP OF -1 R@ _ACS-MOVE ENDOF
        KEY-DOWN OF 1 R@ _ACS-MOVE ENDOF
        KEY-ENTER OF
            R@ _ACS.LIST @ ?DUP IF LST-SELECTED R@ _ACS-CHOOSE THEN
        ENDOF
        >R R> DROP R> DROP 0 EXIT
    ENDCASE
    R> DROP -1 ;

\ =====================================================================
\  Descriptor and Desk's interface
\ =====================================================================

CREATE ACS-DESC APP-DESC ALLOT
CREATE _ACS-COMP COMP-DESC ALLOT

: _ACS-SETUP  ( -- )
    _ACS-COLUMNS-INIT
    _ACS-COMP COMP-DESC-INIT
    S" org.akashic.desk.account" _ACS-COMP COMP.ID-U ! _ACS-COMP COMP.ID-A !
    S" 1.0.0" _ACS-COMP COMP.VERSION-U ! _ACS-COMP COMP.VERSION-A !
    _ACS-SIZE _ACS-COMP COMP.STATE-SIZE !
    ACS-DESC APP-DESC-INIT
    _ACS-COMP ACS-DESC APP.COMP-DESC !
    S" Bluesky" ACS-DESC APP.TITLE-U ! ACS-DESC APP.TITLE-A !
    ['] _ACS-INIT ACS-DESC APP.INIT-XT !
    ['] _ACS-SHUTDOWN ACS-DESC APP.SHUTDOWN-XT !
    ['] _ACS-ACTIVATE ACS-DESC APP.ACTIVATE-XT !
    ['] _ACS-EVENT ACS-DESC APP.EVENT-XT !
    _ACS-UIDL ACS-DESC APP.UIDL-U ! ACS-DESC APP.UIDL-A ! ;

_ACS-SETUP

: ACS-OVERLAY?  ( desc -- flag )  ACS-DESC = ;

\ The sheet's width: a reading column, or the screen less its edges.
: _ACS-BOX-W  ( -- w )
    SCR-W 4 - 76 MIN DUP 24 < IF DROP SCR-W 2 - THEN ;

\ The list's rows at the box's width: the dialog's frame takes a column
\ each side, and the list the rest.
: _ACS-ROWS-AT-BOX  ( s -- rows )  _ACS-BOX-W 2 - 0 _ACS-WALK DROP ;

\ The centred box the sheet takes: its frame, the status and hint lines,
\ and the list's rows.
: ACS-BOX  ( desc -- row col h w )
    DROP
    _ACS-CURRENT @ ?DUP IF _ACS-ROWS-AT-BOX ELSE 2 THEN
    DUP _ACS-BOXED !  4 +  SCR-H 2 - MIN 5 MAX
    _ACS-BOX-W
    OVER SCR-H SWAP - 1- 2 / 0 MAX
    OVER SCR-W SWAP - 2 / 0 MAX
    2SWAP ;

\ Whether the open sheet needs more or fewer rows than its box was made
\ for, so that Desk places it again.
: ACS-HEIGHT-CHANGED?  ( -- flag )
    _ACS-CURRENT @ ?DUP 0= IF 0 EXIT THEN
    _ACS-ROWS-AT-BOX _ACS-BOXED @ <> ;

\ Binds a launched sheet to VIEW.  STYLE-XT ( elem -- ) styles each
\ element, or is 0.
: ACS-BIND  ( view style-xt instance -- )
    CINST-STATE >R
    R@ _ACS.STYLE ! R@ _ACS.VIEW !
    R@ _ACS-CURRENT !
    R@ _ACS-ROWS  R@ _ACS-STATUS!
    R> DROP ;

\ The view moved: the rows and the status line are made again before the
\ sheet next paints.
: ACS-REFRESH  ( instance -- )  CINST-STATE -1 SWAP _ACS.STALE ! ;

\ Whether Desk should close the sheet: an action was chosen or Escape
\ pressed.  Desk calls it after the host dispatches each key and on each
\ tick, never from inside the sheet's own callbacks.
: ACS-SERVICE  ( instance -- close? )  CINST-STATE _ACS.DONE @ 0<> ;

\ What the person chose, for Desk to carry out once the sheet closes.
: ACS-CHOSEN  ( instance -- action )  CINST-STATE _ACS.CHOSEN @ ;
