\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  agent-auth.f - Non-blocking provider account panel
\ =====================================================================
\  This is a TUI projection of the provider-neutral auth/runtime ports.
\  It never owns credentials, auth protocol state, the runtime, or its region.
\ =====================================================================

PROVIDED akashic-tui-agent-auth

REQUIRE ../../../widget.f
REQUIRE ../../../draw.f
REQUIRE ../../../keys.f
REQUIRE ../../../region.f
REQUIRE ../../../widgets/list.f
REQUIRE ../runtime.f

40  CONSTANT _AAUP-RUNTIME
48  CONSTANT _AAUP-AUTH-REVISION
56  CONSTANT _AAUP-LAST-STATUS
64  CONSTANT _AAUP-CLOSE-XT
72  CONSTANT _AAUP-LIST
80  CONSTANT _AAUP-LIST-RGN
88  CONSTANT _AAUP-COLS
168 CONSTANT AGENT-AUTH-PANEL-SIZE

: AAUTHP.RUNTIME       ( panel -- a ) _AAUP-RUNTIME + ;
: AAUTHP.AUTH-REVISION ( panel -- a ) _AAUP-AUTH-REVISION + ;
: AAUTHP.LAST-STATUS   ( panel -- a ) _AAUP-LAST-STATUS + ;
: AAUTHP.CLOSE-XT      ( panel -- a ) _AAUP-CLOSE-XT + ;

VARIABLE _AAUP-W
VARIABLE _AAUP-H
VARIABLE _AAUP-P
VARIABLE _AAUP-AUTH
VARIABLE _AAUP-ROW
VARIABLE _AAUP-COL

: _AAUP-VAL$  ( value -- a u )
    DUP CV-TYPE@ CV-T-STRING = IF
        DUP CV-DATA@ SWAP CV-LEN@
    ELSE
        DROP 0 0
    THEN ;

: _AAUP-ROW-COUNT  ( panel -- n )
    AAUTHP.RUNTIME @ ARUNTIME-AUTH ?DUP 0= IF 2 EXIT THEN
    AAUTH.STATE @ CASE
        AAUTH-STATE-SIGNED-OUT OF 3 ENDOF
        AAUTH-STATE-STARTING   OF 2 ENDOF
        AAUTH-STATE-PENDING    OF 4 ENDOF
        AAUTH-STATE-READY      OF 4 ENDOF
        AAUTH-STATE-REFRESHING OF 2 ENDOF
        AAUTH-STATE-ERROR      OF 3 ENDOF
        2 SWAP
    ENDCASE ;

: _AAUP-KEY  ( index widget -- key )
    DROP 1+ ;

: _AAUP-FIELD-SIGNED-OUT  ( index col -- a u )
    _AAUP-AUTH @ AAUTH.METHODS @ AAUTH-M-DEVICE AND IF
        IF
            CASE
                0 OF S" No account is connected." ENDOF
                1 OF S" Start sign-in" ENDOF
                2 OF S" Start sign-in   Close" ENDOF
                >R 0 0 R>
            ENDCASE
        ELSE
            CASE
                0 OF S" Status" ENDOF
                1 OF S" Sign in" ENDOF
                2 OF S" Actions" ENDOF
                >R 0 0 R>
            ENDCASE
        THEN EXIT
    THEN
    IF
        CASE
            0 OF S" No account is connected." ENDOF
            1 OF S" This provider accepts a private credential." ENDOF
            2 OF S" Close" ENDOF
            >R 0 0 R>
        ENDCASE
    ELSE
        CASE
            0 OF S" Status" ENDOF
            1 OF S" Note" ENDOF
            2 OF S" Actions" ENDOF
            >R 0 0 R>
        ENDCASE
    THEN ;

: _AAUP-FIELD-PENDING  ( index col -- a u )
    IF
        CASE
            0 OF S" Browser authorization is pending." ENDOF
            1 OF _AAUP-AUTH @ AAUTH.VERIFY-URI _AAUP-VAL$ ENDOF
            2 OF _AAUP-AUTH @ AAUTH.USER-CODE _AAUP-VAL$ ENDOF
            3 OF S" Waiting for authorization   Cancel   Close" ENDOF
            >R 0 0 R>
        ENDCASE
    ELSE
        CASE
            0 OF S" Status" ENDOF
            1 OF S" Address" ENDOF
            2 OF S" Code" ENDOF
            3 OF S" Actions" ENDOF
            >R 0 0 R>
        ENDCASE
    THEN ;

: _AAUP-FIELD-READY  ( index col -- a u )
    IF
        CASE
            0 OF S" Connected" ENDOF
            1 OF _AAUP-AUTH @ AAUTH.ACCOUNT-LABEL _AAUP-VAL$ ENDOF
            2 OF _AAUP-AUTH @ AAUTH.PLAN _AAUP-VAL$ ENDOF
            3 OF S" Close   Sign out" ENDOF
            >R 0 0 R>
        ENDCASE
    ELSE
        CASE
            0 OF S" Status" ENDOF
            1 OF S" Account" ENDOF
            2 OF S" Plan" ENDOF
            3 OF S" Actions" ENDOF
            >R 0 0 R>
        ENDCASE
    THEN ;

: _AAUP-FIELD-ERROR  ( index col -- a u )
    IF
        CASE
            0 OF S" Sign-in failed" ENDOF
            1 OF _AAUP-AUTH @ AAUTH.ERROR _AAUP-VAL$ ENDOF
            2 OF S" Retry sign-in   Close" ENDOF
            >R 0 0 R>
        ENDCASE
    ELSE
        CASE
            0 OF S" Status" ENDOF
            1 OF S" Detail" ENDOF
            2 OF S" Actions" ENDOF
            >R 0 0 R>
        ENDCASE
    THEN ;

: _AAUP-FIELD-SIMPLE  ( index col a u footer-a footer-u -- a u )
    2>R 2>R
    IF
        0= IF 2R> 2R> 2DROP ELSE 2R> 2DROP 2R> THEN
    ELSE
        2R> 2DROP 2R> 2DROP
        0= IF S" Status" ELSE S" Actions" THEN
    THEN ;

: _AAUP-FIELD  ( index col widget -- a u )
    LST-CONTEXT@ DUP _AAUP-P ! AAUTHP.RUNTIME @ ARUNTIME-AUTH DUP _AAUP-AUTH !
    0= IF
        S" This provider has no account interface." S" Close"
        _AAUP-FIELD-SIMPLE EXIT
    THEN
    _AAUP-AUTH @ AAUTH.STATE @ CASE
        AAUTH-STATE-SIGNED-OUT OF _AAUP-FIELD-SIGNED-OUT ENDOF
        AAUTH-STATE-STARTING   OF
            S" Contacting the sign-in service..." S" Cancel   Close"
            _AAUP-FIELD-SIMPLE
        ENDOF
        AAUTH-STATE-PENDING    OF _AAUP-FIELD-PENDING ENDOF
        AAUTH-STATE-READY      OF _AAUP-FIELD-READY ENDOF
        AAUTH-STATE-REFRESHING OF
            S" Refreshing account access..." S" Cancel   Close"
            _AAUP-FIELD-SIMPLE
        ENDOF
        AAUTH-STATE-ERROR      OF _AAUP-FIELD-ERROR ENDOF
        >R S" Account access is unavailable." S" Close" _AAUP-FIELD-SIMPLE R>
    ENDCASE ;

: _AAUP-SYNC-LIST  ( panel -- )
    DUP _AAUP-LIST + @ ?DUP 0= IF DROP EXIT THEN
    SWAP _AAUP-ROW-COUNT OVER LST-ROWS!
    LST-REFRESH ;

: _AAUP-DRAW  ( panel -- )
    DUP _AAUP-P ! WDG-REGION DUP RGN-W _AAUP-W ! RGN-H _AAUP-H !
    253 234 0 DRW-STYLE!
    32 0 0 _AAUP-H @ _AAUP-W @ DRW-FILL-RECT
    _AAUP-P @ _AAUP-LIST + @ ?DUP IF
        _AAUP-P @ _AAUP-ROW-COUNT OVER LST-COUNT <> IF
            _AAUP-P @ _AAUP-ROW-COUNT OVER LST-ROWS!
        THEN
        _AAUP-P @ WDG-REGION DUP RGN-ROW SWAP DUP RGN-COL SWAP
            DUP RGN-H SWAP RGN-W
            _AAUP-P @ _AAUP-LIST-RGN + @ RGN-BOUNDS!
        253 234 0 DRW-STYLE! DRW-STYLE-SAVE
        _AAUP-P @ WDG-REGION WDG-DRAW-IN
    THEN
    DRW-STYLE-RESET ;

: _AAUP-CLOSE  ( panel -- )
    DUP WDG-HIDE
    DUP AAUTHP.CLOSE-XT @ ?DUP IF EXECUTE ELSE DROP THEN ;

VARIABLE _AAUP-H-P
VARIABLE _AAUP-H-E
VARIABLE _AAUP-H-CODE

: _AAUP-BEGIN  ( panel -- )
    DUP _AAUP-H-P ! AAUTHP.RUNTIME @ ARUNTIME-AUTH-BEGIN
    _AAUP-H-P @ AAUTHP.LAST-STATUS !
    _AAUP-H-P @ DUP _AAUP-SYNC-LIST WDG-DIRTY ;

: _AAUP-ACTION  ( code panel -- consumed? )
    _AAUP-H-P ! _AAUP-H-CODE !
    _AAUP-H-P @ AAUTHP.RUNTIME @ ARUNTIME-AUTH DUP 0= IF
        DROP -1 EXIT
    THEN
    AAUTH.STATE @ _AAUP-H-E !
    _AAUP-H-CODE @ DUP [CHAR] c = SWAP [CHAR] C = OR IF
        _AAUP-H-E @ DUP AAUTH-STATE-STARTING =
        OVER AAUTH-STATE-PENDING = OR
        SWAP AAUTH-STATE-REFRESHING = OR IF
            _AAUP-H-P @ AAUTHP.RUNTIME @ ARUNTIME-AUTH-CANCEL
            _AAUP-H-P @ AAUTHP.LAST-STATUS !
            _AAUP-H-P @ DUP _AAUP-SYNC-LIST WDG-DIRTY
        THEN
        -1 EXIT
    THEN
    _AAUP-H-CODE @ DUP [CHAR] l = SWAP [CHAR] L = OR IF
        _AAUP-H-E @ AAUTH-STATE-READY = IF
            _AAUP-H-P @ AAUTHP.RUNTIME @ ARUNTIME-AUTH-CLEAR
            _AAUP-H-P @ AAUTHP.LAST-STATUS !
            _AAUP-H-P @ DUP _AAUP-SYNC-LIST WDG-DIRTY
        THEN
        -1 EXIT
    THEN
    0 ;

: _AAUP-HANDLE  ( event panel -- consumed? )
    _AAUP-H-P ! DUP _AAUP-H-E !
    DUP KEY-IS-SPECIAL? IF
        KEY-CODE@ CASE
            KEY-ESC OF _AAUP-H-P @ _AAUP-CLOSE -1 ENDOF
            KEY-ENTER OF
                _AAUP-H-P @ AAUTHP.RUNTIME @ ARUNTIME-AUTH DUP 0= IF
                    DROP -1
                ELSE
                    AAUTH.STATE @ DUP AAUTH-STATE-SIGNED-OUT =
                    OVER AAUTH-STATE-ERROR = OR IF
                        DROP _AAUP-H-P @ _AAUP-BEGIN
                    ELSE
                        AAUTH-STATE-READY = IF _AAUP-H-P @ _AAUP-CLOSE THEN
                    THEN
                    -1
                THEN
            ENDOF
            0 SWAP
        ENDCASE
        EXIT
    THEN
    KEY-IS-CHAR? IF
        _AAUP-H-E @ KEY-CODE@ _AAUP-H-P @ _AAUP-ACTION EXIT
    THEN
    0 ;

VARIABLE _AAUP-N-RUNTIME
VARIABLE _AAUP-N-RGN

: AAUTHP-NEW  ( runtime region -- panel )
    _AAUP-N-RGN ! _AAUP-N-RUNTIME !
    AGENT-AUTH-PANEL-SIZE ALLOCATE
    0<> ABORT" AAUTHP-NEW: alloc failed"
    DUP AGENT-AUTH-PANEL-SIZE 0 FILL
    DUP WDG-T-AGENT-AUTH _AAUP-N-RGN @
    ['] _AAUP-DRAW ['] _AAUP-HANDLE WDG-INIT
    _AAUP-N-RUNTIME @ OVER AAUTHP.RUNTIME !
    DUP AAUTHP.RUNTIME @ ARUNTIME-AUTH ?DUP IF
        AAUTH.REVISION @ OVER AAUTHP.AUTH-REVISION !
    THEN
    DUP _AAUP-COLS + >R
    LST-TEXT-COLUMN R@ LST-COLUMN-KIND + !
    S" Agent account" R@ LST-COLUMN-LABEL-U + ! R@ LST-COLUMN-LABEL-A + !
    14 R@ LST-COLUMN-WIDTH + !
    LST-TEXT-COLUMN R@ LST-COLUMN-SIZE + LST-COLUMN-KIND + !
    0 R> LST-COLUMN-SIZE + LST-COLUMN-WIDTH + !
    _AAUP-N-RGN @ 0 0 1 1 RGN-SUB DUP 2 PICK _AAUP-LIST-RGN + !
    ['] _AAUP-KEY ['] _AAUP-FIELD LST-NEW DUP 2 PICK _AAUP-LIST + !
    LST-LOG LST-UNTRUSTED OR OVER LST-MODE!
    OVER _AAUP-COLS + 2 2 PICK LST-COLUMNS!
    OVER OVER LST-CONTEXT!
    DROP
    DUP _AAUP-SYNC-LIST
    DUP WDG-HIDE ;

: AAUTHP-SHOW  ( panel -- )
    0 OVER AAUTHP.LAST-STATUS ! DUP _AAUP-SYNC-LIST WDG-SHOW ;

: AAUTHP-ACTIVE?  ( panel -- flag ) WDG-VISIBLE? ;

: AAUTHP-SYNC  ( panel -- changed? )
    DUP _AAUP-P ! AAUTHP.RUNTIME @ ARUNTIME-AUTH DUP 0= IF
        DROP 0 EXIT
    THEN
    AAUTH.REVISION @ DUP _AAUP-P @ AAUTHP.AUTH-REVISION @ = IF
        DROP 0 EXIT
    THEN
    _AAUP-P @ AAUTHP.AUTH-REVISION !
    _AAUP-P @ DUP _AAUP-SYNC-LIST WDG-DIRTY -1 ;

: AAUTHP-ON-CLOSE  ( xt panel -- ) AAUTHP.CLOSE-XT ! ;

: AAUTHP-FREE  ( panel -- )
    DUP _AAUP-LIST + @ ?DUP IF LST-FREE THEN
    DUP _AAUP-LIST-RGN + @ ?DUP IF RGN-FREE THEN
    FREE ;
