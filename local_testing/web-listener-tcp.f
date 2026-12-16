\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ web-listener-tcp.f - the machine's web listener over KDOS TCP
\
\ Opens Desk's web host (tui/applets/desk/desk-web.f) on TCP port 80 for
\ the authority 10.0.0.2, with one route, GET /hello, and pumps it while
\ the host's scripted TCP peers reach it through the emulated NIC: the
\ first asks for /hello, the second for a path no route takes, and the
\ third stops partway through its request and is reset.  Each printed
\ gate waits for a key, which the host sends once it has installed the
\ next peer or reset.  The route's body is long enough that the response
\ leaves in several sends.

PROVIDED wlt-guest

20000 CONSTANT _WLT-STEP-LIMIT

VARIABLE _wlt-checks
VARIABLE _wlt-stage
VARIABLE _wlt-fail
VARIABLE _wlt-hits
VARIABLE _wlt-cleanups
VARIABLE _wlt-frees
VARIABLE _wlt-steps
VARIABLE _wlt-depth
CREATE _wlt-peer-ip 4 ALLOT
CREATE _wlt-peer-mac 6 ALLOT
CREATE _wlt-host DWEB-SIZE ALLOT
CREATE _wlt-route HLSN-ROUTE-SIZE ALLOT
CREATE _wlt-text 6000 ALLOT
VARIABLE _wlt-text-u

: _wlt-check  ( flag -- )
    1 _wlt-checks +!
    0= IF _wlt-fail @ 0= IF _wlt-stage @ _wlt-fail ! THEN THEN ;

\ The body: "hello from the machine", then lines of letters to 5000 bytes.
: _wlt-fill  ( -- )
    S" hello from the machine" _wlt-text SWAP DUP >R MOVE
    5000 R> DO
        I 64 MOD 63 = IF 10 ELSE I 26 MOD 97 + THEN _wlt-text I + C!
    LOOP
    5000 _wlt-text-u ! ;

: _wlt-source  ( offset scratch requested op -- count source-status )
    DROP ROT
    _wlt-text-u @ OVER - ROT MIN
    DUP 0= IF 2DROP DROP 0 HRESP-SOURCE-S-END EXIT THEN
    >R _wlt-text + SWAP R@ MOVE R> HRESP-SOURCE-S-OK ;

: _wlt-start  ( exchange op context -- outcome )
    2DROP 1 _wlt-hits +!
    DUP HCONN-BODY-DISCARD DROP
    HCONN-RESPONSE@ >R
    200 R@ HRESP-BEGIN 0= _wlt-check
    S" text/plain" R@ HRESP-CONTENT-TYPE 0= _wlt-check
    _wlt-text-u @ 0 ['] _wlt-source R@ HRESP-BODY-SOURCE 0= _wlt-check
    R> HRESP-SEAL 0= _wlt-check
    HROUTE-OUTCOME-RESPONSE ;
: _wlt-poll  ( exchange op context -- outcome ) 2DROP DROP HROUTE-OUTCOME-FAILED ;
: _wlt-cancel  ( exchange op context -- outcome )
    2DROP DROP HROUTE-OUTCOME-CANCELLED ;
: _wlt-cleanup  ( exchange op context -- error ) 2DROP DROP 1 _wlt-cleanups +! 0 ;
: _wlt-free  ( context -- ) DROP 1 _wlt-frees +! ;

: _wlt-network  ( -- )
    TCP-INIT-ALL ARP-CLEAR
    10 0 0 2 IP-SET
    255 255 255 0 NET-MASK IP!
    0 0 0 0 GW-IP IP!
    10 0 0 1 _wlt-peer-ip IP!
    _wlt-peer-mac 6 170 FILL
    _wlt-peer-ip _wlt-peer-mac ARP-INSERT ;

: _wlt-setup  ( -- flag )
    1 _wlt-stage !  _wlt-network _wlt-fill
    2 _wlt-stage !
    _wlt-host DWEB-INIT
    0 S" 10.0.0.2" _wlt-host DWEB-OPEN DWEB-S-OFF = _wlt-check
    80 0 0 _wlt-host DWEB-OPEN DWEB-S-INVALID = _wlt-check
    80 S" bad host" _wlt-host DWEB-OPEN DWEB-S-INVALID = _wlt-check
    80 S" 10.0.0.2" _wlt-host DWEB-OPEN DWEB-S-OK = _wlt-check
    3 _wlt-stage !
    _wlt-route HLSN-ROUTE-INIT
    S" GET" _wlt-route HLSNR.METHOD-U ! _wlt-route HLSNR.METHOD-A !
    S" /hello" _wlt-route HLSNR.PATH-U ! _wlt-route HLSNR.PATH-A !
    8 _wlt-route HLSNR.OPERATION !
    ['] _wlt-start _wlt-route HLSNR.START-XT !
    ['] _wlt-poll _wlt-route HLSNR.POLL-XT !
    ['] _wlt-cancel _wlt-route HLSNR.CANCEL-XT !
    ['] _wlt-cleanup _wlt-route HLSNR.CLEANUP-XT !
    ['] _wlt-free _wlt-route HLSNR.FREE-XT !
    1 _wlt-route HLSNR.OWNER-ID !  1 _wlt-route HLSNR.OWNER-GEN !
    _wlt-route _wlt-host DWEB-LISTENER HLSN-ROUTE-ADD 0= _wlt-check
    _wlt-fail @ 0= ;

\ Pump until the listener has accepted ACCEPTED connections and holds none,
\ or the step limit passes.
: _wlt-settled?  ( accepted -- flag )
    _wlt-host DWEB-LISTENER DUP HLSN-ACCEPTED@ ROT >=
    SWAP HLSN-LIVE@ 0= AND ;

\ Pump until the listener has accepted ACCEPTED connections.
: _wlt-accept-pump  ( accepted -- flag )
    0 _wlt-steps !
    BEGIN
        DUP _wlt-host DWEB-LISTENER HLSN-ACCEPTED@ >
        _wlt-steps @ _WLT-STEP-LIMIT < AND
    WHILE
        _wlt-host DWEB-STEP DROP  1 _wlt-steps +!
    REPEAT
    _wlt-host DWEB-LISTENER HLSN-ACCEPTED@ > 0= ;

: _wlt-pump  ( accepted -- flag )
    0 _wlt-steps !
    BEGIN
        DUP _wlt-settled? 0= _wlt-steps @ _WLT-STEP-LIMIT < AND
    WHILE
        _wlt-host DWEB-STEP DROP  1 _wlt-steps +!
    REPEAT
    _wlt-settled? ;

\ TCBs neither closed nor waiting out their time after a close.
: _wlt-busy-tcbs  ( -- n )
    0 /TCP-MAX-CONN 0 DO
        I TCB-N TCB.STATE @ DUP TCPS-CLOSED <> SWAP TCPS-TIME-WAIT <> AND
        IF 1+ THEN
    LOOP ;

: _wlt-report  ( -- )
    _wlt-fail @ 0= IF
        ." WEB TCP PASS " _wlt-checks @ . CR
    ELSE
        ." WEB TCP FAIL " _wlt-fail @ . ." STEPS " _wlt-steps @ . CR
    THEN
    TX-FLUSH ;

: _WLT-RUN  ( -- )
    0 _wlt-checks ! 0 _wlt-stage ! 0 _wlt-fail !
    0 _wlt-hits ! 0 _wlt-cleanups ! 0 _wlt-frees !
    DEPTH _wlt-depth !
    _wlt-setup 0= IF _wlt-report EXIT THEN
    ." WEB TCP READY" CR TX-FLUSH KEY DROP
    10 _wlt-stage !
    1 _wlt-pump _wlt-check
    _wlt-hits @ 1 = _wlt-check
    ." WEB TCP FIRST DONE" CR TX-FLUSH KEY DROP
    20 _wlt-stage !
    2 _wlt-pump _wlt-check
    _wlt-hits @ 1 = _wlt-check
    ." WEB TCP SECOND DONE" CR TX-FLUSH KEY DROP
    30 _wlt-stage !
    3 _wlt-accept-pump _wlt-check
    _wlt-host DWEB-LISTENER HLSN-LIVE@ 1 = _wlt-check
    ." WEB TCP THIRD HELD" CR TX-FLUSH KEY DROP
    31 _wlt-stage !
    3 _wlt-pump _wlt-check
    _wlt-hits @ 1 = _wlt-check
    \ Let the peers' last segments land, then close.
    40 _wlt-stage !
    200 0 DO _wlt-host DWEB-STEP DROP LOOP
    _wlt-cleanups @ 1 = _wlt-check
    _wlt-host DWEB-CLOSE
    _wlt-frees @ 1 = _wlt-check
    _wlt-host DWEB-OPEN? 0= _wlt-check
    41 _wlt-stage !
    _wlt-busy-tcbs 0= _wlt-check
    KDOSNET-OWNER@ 0= _wlt-check
    DEPTH _wlt-depth @ = _wlt-check
    _wlt-report ;

_WLT-RUN
