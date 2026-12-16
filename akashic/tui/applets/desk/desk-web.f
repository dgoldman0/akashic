\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ desk-web.f - the machine's web listener, which Desk hosts
\ =====================================================================
\ Desk hosts one HTTP listener (web/http-listener.f) for the machine when
\ its system settings name a port: [desk.web] listen-port, with
\ [desk.web] authority, the host and port a request's Host header must
\ name.  The listener accepts KDOS TCP connections on the port
\ (net/transports/kdos-tcp-inbound.f).  Desk lends it as the service
\ org.akashic.web.listener only to the components a Practice's lending
\ rows name.  A component adds its routes as an owner, its instance's id
\ and generation, and Desk takes them back when the instance goes.  Desk
\ pumps the listener every tick and knows no route.
\
\ Each connection's request head may take as many bytes as the request
\ parser's request-line limit, and so may its response header block;
\ requests carry no body, since no route on this listener takes one.
\
\ A host record of DWEB-SIZE bytes:
\   DWEB-OPEN          ( port authority-a authority-u host -- status )
\   DWEB-LISTENER      ( host -- listener | 0 )
\   DWEB-STEP          ( host -- worked? )
\   DWEB-RELEASE-OWNER ( id gen host -- )
\   DWEB-CLOSE         ( host -- )
\ The settings Desk's composition gives Desk before it runs:
\   DESK-WEB-SETTINGS! ( port authority-a authority-u -- )
\ =====================================================================

PROVIDED akashic-desk-web

REQUIRE ../../../web/http-listener.f
REQUIRE ../../../net/transports/kdos-tcp-inbound.f

0 CONSTANT DWEB-S-OK
1 CONSTANT DWEB-S-OFF          \ no port is set
2 CONSTANT DWEB-S-INVALID      \ the port has no authority, or a malformed one
3 CONSTANT DWEB-S-NETWORK      \ the port could not be listened on
4 CONSTANT DWEB-S-NOMEM        \ the listener could not be made

\ The bytes a connection receives into and sends from at each step.
2048 CONSTANT _DWEB-RX-U
4096 CONSTANT _DWEB-SEND-U

 0 CONSTANT _DWEB-OPEN
 8 CONSTANT _DWEB-TCP
_DWEB-TCP KDOSTCPL-SIZE + CONSTANT _DWEB-CONFIG
_DWEB-CONFIG HLSN-CONFIG-SIZE + CONSTANT _DWEB-LISTENER
_DWEB-LISTENER HLSN-SIZE + CONSTANT DWEB-SIZE

: _DWEB.OPEN      ( host -- a ) _DWEB-OPEN + ;
: _DWEB.TCP       ( host -- tcp ) _DWEB-TCP + ;
: _DWEB.CONFIG    ( host -- config ) _DWEB-CONFIG + ;
: _DWEB.LISTENER  ( host -- listener ) _DWEB-LISTENER + ;

: DWEB-INIT  ( host -- ) DWEB-SIZE 0 FILL ;

: DWEB-OPEN?  ( host -- flag ) _DWEB.OPEN @ 0<> ;

\ The listener, while the host has one open.
: DWEB-LISTENER  ( host -- listener | 0 )
    DUP DWEB-OPEN? IF _DWEB.LISTENER ELSE DROP 0 THEN ;

\ Listen on PORT, 1 to 65535, for requests naming AUTHORITY, which the
\ listener copies.  A port of 0 opens nothing.
: DWEB-OPEN  ( port authority-a authority-u host -- status )
    >R
    2 PICK 0= IF 2DROP DROP R> DROP DWEB-S-OFF EXIT THEN
    DUP 0= IF 2DROP DROP R> DROP DWEB-S-INVALID EXIT THEN
    2DUP HCONN-AUTHORITY? 0= IF 2DROP DROP R> DROP DWEB-S-INVALID EXIT THEN
    R@ DWEB-INIT
    R@ _DWEB.CONFIG HLSN-CONFIG-INIT
    R@ _DWEB.CONFIG HLSNC.AUTHORITY-U !  R@ _DWEB.CONFIG HLSNC.AUTHORITY-A !
    R@ _DWEB.TCP KDOSTCPL-OPEN IF R> DROP DWEB-S-NETWORK EXIT THEN
    R@ _DWEB.TCP R@ _DWEB.CONFIG HLSNC.CONTEXT !
    ['] KDOSTCPL-ACCEPT-PORT R@ _DWEB.CONFIG HLSNC.ACCEPT-XT !
    ['] KDOSTCPL-RELEASE-PORT R@ _DWEB.CONFIG HLSNC.RELEASE-XT !
    ['] KDOSTCPL-POLL R@ _DWEB.CONFIG HLSNC.POLL-XT !
    WREQ-DEFAULT-REQUEST-LINE-LIMIT R@ _DWEB.CONFIG HLSNC.HEAD-U !
    WREQ-DEFAULT-REQUEST-LINE-LIMIT R@ _DWEB.CONFIG HLSNC.REPLY-U !
    _DWEB-RX-U R@ _DWEB.CONFIG HLSNC.RX-U !
    _DWEB-SEND-U R@ _DWEB.CONFIG HLSNC.SEND-U !
    0 R@ _DWEB.CONFIG HLSNC.BODY-LIMIT !
    R@ _DWEB.CONFIG R@ _DWEB.LISTENER HLSN-INIT IF
        R@ _DWEB.TCP KDOSTCPL-CLOSE DROP R> DROP DWEB-S-NOMEM EXIT
    THEN
    -1 R> _DWEB.OPEN ! DWEB-S-OK ;

\ One pump of the listener, while it is open.
: DWEB-STEP  ( host -- worked? )
    DUP DWEB-OPEN? 0= IF DROP 0 EXIT THEN _DWEB.LISTENER HLSN-STEP ;

\ Take back every route of the owner ID GEN.
: DWEB-RELEASE-OWNER  ( id gen host -- )
    DUP DWEB-OPEN? 0= IF DROP 2DROP EXIT THEN
    _DWEB.LISTENER HLSN-RELEASE-OWNER DROP ;

\ End every connection, free every route, and stop listening.
: DWEB-CLOSE  ( host -- )
    DUP DWEB-OPEN? 0= IF DROP EXIT THEN
    DUP _DWEB.LISTENER HLSN-FINI
    DUP _DWEB.TCP KDOSTCPL-CLOSE DROP
    DWEB-INIT ;

\ What Desk says at its start when a set port could not be listened on.
: DWEB-WARNING  ( status -- a u )
    DUP DWEB-S-INVALID = IF
        DROP S" The web listener's port has no well-formed authority; no listener runs." EXIT
    THEN
    DWEB-S-NETWORK = IF
        S" The web listener could not listen on its port; no listener runs." EXIT
    THEN
    S" The web listener could not be made; no listener runs." ;

VARIABLE _DESK-WEB-PORT
VARIABLE _DESK-WEB-AUTH-A
VARIABLE _DESK-WEB-AUTH-U
0 _DESK-WEB-PORT !  0 _DESK-WEB-AUTH-A !  0 _DESK-WEB-AUTH-U !

\ The web listener's port and authority, which Desk's composition reads
\ from the system settings; Desk opens the listener with them as it
\ starts, and the authority must last until then.
: DESK-WEB-SETTINGS!  ( port authority-a authority-u -- )
    _DESK-WEB-AUTH-U ! _DESK-WEB-AUTH-A ! _DESK-WEB-PORT ! ;

: DESK-WEB-SETTINGS  ( -- port authority-a authority-u )
    _DESK-WEB-PORT @ _DESK-WEB-AUTH-A @ _DESK-WEB-AUTH-U @ ;
