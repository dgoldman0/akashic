\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ http-listener.f - a cooperative HTTP listener over the routes of owners
\ =====================================================================
\ One listener record accepts connections through an acceptor its host
\ gives it and runs each as an HTTP connection owner
\ (http-connection-owner.f) over a router built from the routes that
\ owners register.  It is the general server a host pumps: Desk hosts one
\ for the machine, and a test hosts one over memory ports.  Routing,
\ requests and responses stay with the modules it composes; it knows no
\ route's meaning.
\
\ Routes.  An owner, named by two cells (an id and a generation), adds a
\ route with HLSN-ROUTE-ADD from a route record it fills (HLSN-ROUTE-*),
\ and HLSN-RELEASE-OWNER takes back every route it added.  The listener
\ copies each route's method and path and takes over its handler context:
\ once the route is gone and no connection can reach it, the listener
\ gives the context to the route's FREE word ( context -- ), when it has
\ one.  The router is rebuilt when routes change and no connection is
\ live, so every connection keeps the router it started with; until the
\ rebuild the listener accepts nothing.  HLSN-RELEASE-OWNER cancels the
\ live connections, which further steps then end.  With no route, every
\ request is answered 404.
\
\ Connections.  Each accepted port gets a connection record of its own
\ from the heap: the connection owner, its request parser, response writer
\ and match, a receive buffer, head and reply arenas, send scratch, and
\ route operation storage as large as the router's largest operation.
\ The host's configuration sizes the buffers.  How many connections live
\ at once follows memory: while a record cannot be had the listener
\ accepts nothing, and the transport's backlog holds the rest.
\
\ The acceptor, with the context the configuration names:
\   ACCEPT   ( context -- port | 0 )  an open NIO port, or 0 for none
\   RELEASE  ( port context -- )       the port's connection has ended
\   POLL     ( context -- )            service the transport once, or 0
\
\ HLSN-STEP polls the transport, rebuilds the router when it may, accepts
\ at most one connection, and steps every live connection once; each
\ connection step makes at most one transport action.  The listener keeps
\ no module state.
\ =====================================================================

PROVIDED akashic-web-http-listener

REQUIRE ../utils/memory-span.f
REQUIRE ../net/io-port.f
REQUIRE http-connection-owner.f

0 CONSTANT HLSN-S-OK
1 CONSTANT HLSN-S-INVALID
2 CONSTANT HLSN-S-STATE
3 CONSTANT HLSN-S-NOMEM
4 CONSTANT HLSN-S-DUPLICATE

0 CONSTANT HLSN-STATE-FREE
1 CONSTANT HLSN-STATE-OPEN
2 CONSTANT HLSN-STATE-CLOSED

: _HLSN-ALIGN  ( u -- u' ) 7 + -8 AND ;

\ ---------------------------------------------------------------------
\ The host's configuration, copied into the listener at HLSN-INIT.
\ ---------------------------------------------------------------------

( kind: hlsn-accept xt( context -- port ) )
( kind: hlsn-release xt( port context -- ) )
( kind: hlsn-poll xt( context -- ) )
 0 CONSTANT _HLSNC-CONTEXT
 8 CONSTANT _HLSNC-ACCEPT-XT  ( holds: hlsn-accept )
16 CONSTANT _HLSNC-RELEASE-XT ( holds: hlsn-release )
24 CONSTANT _HLSNC-POLL-XT    ( holds: hlsn-poll )
32 CONSTANT _HLSNC-HEAD-U
40 CONSTANT _HLSNC-RX-U
48 CONSTANT _HLSNC-REPLY-U
56 CONSTANT _HLSNC-SEND-U
64 CONSTANT _HLSNC-BODY-LIMIT
72 CONSTANT _HLSNC-AUTHORITY-A
80 CONSTANT _HLSNC-AUTHORITY-U
88 CONSTANT HLSN-CONFIG-SIZE

\ The acceptor's context and words; the bytes of a connection's request
\ head arena (a larger head is answered 431), receive buffer, response
\ header arena and send scratch; the largest request body admitted; and
\ the Host authority a request must name, which the listener copies.
: HLSNC.CONTEXT     ( config -- a ) _HLSNC-CONTEXT + ;
: HLSNC.ACCEPT-XT   ( config -- a ) _HLSNC-ACCEPT-XT + ;
: HLSNC.RELEASE-XT  ( config -- a ) _HLSNC-RELEASE-XT + ;
: HLSNC.POLL-XT     ( config -- a ) _HLSNC-POLL-XT + ;
: HLSNC.HEAD-U      ( config -- a ) _HLSNC-HEAD-U + ;
: HLSNC.RX-U        ( config -- a ) _HLSNC-RX-U + ;
: HLSNC.REPLY-U     ( config -- a ) _HLSNC-REPLY-U + ;
: HLSNC.SEND-U      ( config -- a ) _HLSNC-SEND-U + ;
: HLSNC.BODY-LIMIT  ( config -- a ) _HLSNC-BODY-LIMIT + ;
: HLSNC.AUTHORITY-A ( config -- a ) _HLSNC-AUTHORITY-A + ;
: HLSNC.AUTHORITY-U ( config -- a ) _HLSNC-AUTHORITY-U + ;

: HLSN-CONFIG-INIT  ( config -- ) HLSN-CONFIG-SIZE 0 FILL ;

\ ---------------------------------------------------------------------
\ A route as an owner gives it (HLSN-ROUTE-ADD copies the record).
\ ---------------------------------------------------------------------

  0 CONSTANT _HLSNR-METHOD-A
  8 CONSTANT _HLSNR-METHOD-U
 16 CONSTANT _HLSNR-PATH-A
 24 CONSTANT _HLSNR-PATH-U
 32 CONSTANT _HLSNR-FLAGS
 40 CONSTANT _HLSNR-CONTEXT
 48 CONSTANT _HLSNR-OPERATION
 56 CONSTANT _HLSNR-START-XT
 64 CONSTANT _HLSNR-POLL-XT
 72 CONSTANT _HLSNR-CANCEL-XT
 80 CONSTANT _HLSNR-CLEANUP-XT
( kind: hlsn-free xt( context -- ) )
 88 CONSTANT _HLSNR-FREE-XT  ( holds: hlsn-free )
 96 CONSTANT _HLSNR-OWNER-ID
104 CONSTANT _HLSNR-OWNER-GEN
112 CONSTANT HLSN-ROUTE-SIZE

\ The method ("*" for any) and path, HROUTE-F-PREFIX for a route owning
\ every path its path begins, the handler context and the bytes of its
\ operation, the four callbacks of http-router-owner.f, the word that
\ frees the context once no connection can reach it (or 0), and the
\ owner's id and generation.
: HLSNR.METHOD-A   ( route -- a ) _HLSNR-METHOD-A + ;
: HLSNR.METHOD-U   ( route -- a ) _HLSNR-METHOD-U + ;
: HLSNR.PATH-A     ( route -- a ) _HLSNR-PATH-A + ;
: HLSNR.PATH-U     ( route -- a ) _HLSNR-PATH-U + ;
: HLSNR.FLAGS      ( route -- a ) _HLSNR-FLAGS + ;
: HLSNR.CONTEXT    ( route -- a ) _HLSNR-CONTEXT + ;
: HLSNR.OPERATION  ( route -- a ) _HLSNR-OPERATION + ;
: HLSNR.START-XT   ( route -- a ) _HLSNR-START-XT + ;
: HLSNR.POLL-XT    ( route -- a ) _HLSNR-POLL-XT + ;
: HLSNR.CANCEL-XT  ( route -- a ) _HLSNR-CANCEL-XT + ;
: HLSNR.CLEANUP-XT ( route -- a ) _HLSNR-CLEANUP-XT + ;
: HLSNR.FREE-XT    ( route -- a ) _HLSNR-FREE-XT + ;
: HLSNR.OWNER-ID   ( route -- a ) _HLSNR-OWNER-ID + ;
: HLSNR.OWNER-GEN  ( route -- a ) _HLSNR-OWNER-GEN + ;

: HLSN-ROUTE-INIT  ( route -- ) HLSN-ROUTE-SIZE 0 FILL ;

\ A route the listener holds: a link, the route record, then its method
\ and path bytes.
: _HLR.ROUTE  ( held -- route ) 8 + ;

\ ---------------------------------------------------------------------
\ The listener record, which its host owns.
\ ---------------------------------------------------------------------

  0 CONSTANT _HLSN-STATE
  8 CONSTANT _HLSN-CONFIG
_HLSN-CONFIG HLSN-CONFIG-SIZE + CONSTANT _HLSN-ROUTES
_HLSN-ROUTES  8 + CONSTANT _HLSN-RETIRED
_HLSN-ROUTES 16 + CONSTANT _HLSN-DIRTY
_HLSN-ROUTES 24 + CONSTANT _HLSN-ROUTER
_HLSN-ROUTES 32 + CONSTANT _HLSN-CONNECTIONS
_HLSN-ROUTES 40 + CONSTANT _HLSN-LIVE
_HLSN-ROUTES 48 + CONSTANT _HLSN-SPARE
_HLSN-ROUTES 56 + CONSTANT _HLSN-SPARE-U
_HLSN-ROUTES 64 + CONSTANT _HLSN-ACCEPTED
_HLSN-ROUTES 72 + CONSTANT _HLSN-REFUSED
_HLSN-ROUTES 80 + CONSTANT _HLSN-WORKED
_HLSN-ROUTES 88 + CONSTANT HLSN-SIZE

: HLSN.STATE        ( listener -- a ) _HLSN-STATE + ;
: HLSN.CONFIG       ( listener -- config ) _HLSN-CONFIG + ;
: HLSN.ROUTES       ( listener -- a ) _HLSN-ROUTES + ;
: HLSN.RETIRED      ( listener -- a ) _HLSN-RETIRED + ;
: HLSN.DIRTY        ( listener -- a ) _HLSN-DIRTY + ;
: HLSN.ROUTER       ( listener -- a ) _HLSN-ROUTER + ;
: HLSN.CONNECTIONS  ( listener -- a ) _HLSN-CONNECTIONS + ;
: HLSN.LIVE         ( listener -- a ) _HLSN-LIVE + ;
: HLSN.SPARE        ( listener -- a ) _HLSN-SPARE + ;
: HLSN.SPARE-U      ( listener -- a ) _HLSN-SPARE-U + ;
: HLSN.ACCEPTED     ( listener -- a ) _HLSN-ACCEPTED + ;
: HLSN.REFUSED      ( listener -- a ) _HLSN-REFUSED + ;
: HLSN.WORKED       ( listener -- a ) _HLSN-WORKED + ;

\ Connections live, routes held, connections accepted, and accepts put
\ off because no connection record could be had.
: HLSN-LIVE@      ( listener -- n ) HLSN.LIVE @ ;
: HLSN-ACCEPTED@  ( listener -- n ) HLSN.ACCEPTED @ ;
: HLSN-REFUSED@   ( listener -- n ) HLSN.REFUSED @ ;
: HLSN-ROUTES@  ( listener -- n )
    0 SWAP HLSN.ROUTES @ BEGIN ?DUP WHILE SWAP 1+ SWAP @ REPEAT ;
: HLSN-OPEN?  ( listener -- flag ) HLSN.STATE @ HLSN-STATE-OPEN = ;

\ The authority the listener keeps for Host checks while open, or empty.
: HLSN-AUTHORITY$  ( listener -- a u )
    DUP 0= IF DROP 0 0 EXIT THEN
    DUP HLSN-OPEN? 0= IF DROP 0 0 EXIT THEN
    HLSN.CONFIG DUP HLSNC.AUTHORITY-A @ SWAP HLSNC.AUTHORITY-U @ ;

\ ---------------------------------------------------------------------
\ A connection record: a link, its port, its size, a mark of progress,
\ then the connection owner and what it holds.
\ ---------------------------------------------------------------------

 0 CONSTANT _HLC-NEXT
 8 CONSTANT _HLC-PORT
16 CONSTANT _HLC-SIZE
24 CONSTANT _HLC-PROGRESS
32 CONSTANT _HLC-HCONN
_HLC-HCONN HTTP-CONNECTION-OWNER-SIZE + _HLSN-ALIGN CONSTANT _HLC-REQUEST
_HLC-REQUEST WEB-HTTP-REQUEST-STREAM-SIZE + _HLSN-ALIGN
    CONSTANT _HLC-RESPONSE
_HLC-RESPONSE HTTP-RESPONSE-WRITER-SIZE + _HLSN-ALIGN CONSTANT _HLC-MATCH
_HLC-MATCH HROUTER-MATCH-SIZE + _HLSN-ALIGN CONSTANT _HLC-HEAD

: _HLC.PORT      ( record -- a ) _HLC-PORT + ;
: _HLC.SIZE      ( record -- a ) _HLC-SIZE + ;
: _HLC.PROGRESS  ( record -- a ) _HLC-PROGRESS + ;
: _HLC.HCONN     ( record -- connection ) _HLC-HCONN + ;
: _HLC.REQUEST   ( record -- request ) _HLC-REQUEST + ;
: _HLC.RESPONSE  ( record -- response ) _HLC-RESPONSE + ;
: _HLC.MATCH     ( record -- match ) _HLC-MATCH + ;
: _HLC.HEAD      ( record -- a ) _HLC-HEAD + ;

\ The offsets of the regions the configuration sizes, in a record.
: _HLC-REPLY  ( listener -- offset )
    HLSN.CONFIG HLSNC.HEAD-U @ _HLSN-ALIGN _HLC-HEAD + ;
: _HLC-SEND  ( listener -- offset )
    DUP _HLC-REPLY SWAP HLSN.CONFIG HLSNC.REPLY-U @ _HLSN-ALIGN + ;
: _HLC-RX  ( listener -- offset )
    DUP _HLC-SEND SWAP HLSN.CONFIG HLSNC.SEND-U @ _HLSN-ALIGN + ;
: _HLC-OPERATION  ( listener -- offset )
    DUP _HLC-RX SWAP HLSN.CONFIG HLSNC.RX-U @ _HLSN-ALIGN + ;

\ The largest operation of the listener's router.
: _HLSN-OPERATION-U  ( listener -- bytes )
    HLSN.ROUTER @ ?DUP IF HROUTER-MAX-OPERATION-SIZE@ ELSE 0 THEN ;

\ The bytes of a connection record under the current router.
: _HLSN-RECORD-U  ( listener -- bytes )
    DUP _HLC-OPERATION SWAP _HLSN-OPERATION-U _HLSN-ALIGN + ;

\ ---------------------------------------------------------------------
\ Configuration and routes
\ ---------------------------------------------------------------------

: _HLSN-CONFIG?  ( config -- flag )
    DUP 0= IF EXIT THEN
    DUP HLSNC.ACCEPT-XT @ 0= IF DROP 0 EXIT THEN
    DUP HLSNC.RELEASE-XT @ 0= IF DROP 0 EXIT THEN
    DUP HLSNC.HEAD-U @ 0> 0= IF DROP 0 EXIT THEN
    DUP HLSNC.RX-U @ 0> 0= IF DROP 0 EXIT THEN
    DUP HLSNC.REPLY-U @ 0> 0= IF DROP 0 EXIT THEN
    DUP HLSNC.SEND-U @ 0> 0= IF DROP 0 EXIT THEN
    DUP HLSNC.BODY-LIMIT @ 0< IF DROP 0 EXIT THEN
    DUP HLSNC.AUTHORITY-U @ 0> 0= IF DROP 0 EXIT THEN
    DUP HLSNC.AUTHORITY-A @ 0= IF DROP 0 EXIT THEN
    DUP HLSNC.AUTHORITY-A @ OVER HLSNC.AUTHORITY-U @ MSPAN-NONWRAPPING? 0= IF
        DROP 0 EXIT
    THEN
    DUP HLSNC.AUTHORITY-A @ SWAP HLSNC.AUTHORITY-U @ HCONN-AUTHORITY? ;

\ Open LISTENER with a copy of CONFIG and of its authority.  The first
\ step builds a router with no route.
: HLSN-INIT  ( config listener -- status )
    OVER _HLSN-CONFIG? 0= IF 2DROP HLSN-S-INVALID EXIT THEN
    DUP 0= IF 2DROP HLSN-S-INVALID EXIT THEN
    DUP HLSN-SIZE 0 FILL
    2DUP HLSN.CONFIG HLSN-CONFIG-SIZE MOVE NIP
    DUP HLSN.CONFIG HLSNC.AUTHORITY-U @ ALLOCATE IF
        DROP DUP HLSN-SIZE 0 FILL DROP HLSN-S-NOMEM EXIT
    THEN
    OVER HLSN.CONFIG HLSNC.AUTHORITY-A @ OVER
        3 PICK HLSN.CONFIG HLSNC.AUTHORITY-U @ MOVE
    OVER HLSN.CONFIG HLSNC.AUTHORITY-A !
    -1 OVER HLSN.DIRTY !
    HLSN-STATE-OPEN SWAP HLSN.STATE !
    HLSN-S-OK ;

: _HLSN-ROUTE?  ( route -- flag )
    DUP 0= IF EXIT THEN
    DUP HLSNR.METHOD-A @ OVER HLSNR.METHOD-U @ HROUTER-METHOD? 0= IF
        DROP 0 EXIT
    THEN
    DUP HLSNR.PATH-A @ OVER HLSNR.PATH-U @ HROUTER-PATH? 0= IF
        DROP 0 EXIT
    THEN
    DUP HLSNR.FLAGS @ HROUTE-F-PREFIX INVERT AND IF DROP 0 EXIT THEN
    DUP HLSNR.FLAGS @ HROUTE-F-PREFIX AND IF
        DUP HLSNR.PATH-A @ OVER HLSNR.PATH-U @ + 1- C@ [CHAR] / <> IF
            DROP 0 EXIT
        THEN
    THEN
    DUP HLSNR.OPERATION @ 0< IF DROP 0 EXIT THEN
    DUP HLSNR.START-XT @ 0= IF DROP 0 EXIT THEN
    DUP HLSNR.POLL-XT @ 0= IF DROP 0 EXIT THEN
    DUP HLSNR.CANCEL-XT @ 0= IF DROP 0 EXIT THEN
    HLSNR.CLEANUP-XT @ 0<> ;

: _HLSN-SPAN=  ( a1 u1 a2 u2 -- flag )
    ROT OVER <> IF DROP 2DROP 0 EXIT THEN
    0 ?DO
        OVER I + C@ OVER I + C@ <> IF 2DROP 0 UNLOOP EXIT THEN
    LOOP
    2DROP -1 ;

\ Whether two routes take the same requests: one method, path and kind.
: _HLSN-SAME-ROUTE?  ( route other -- flag )
    OVER HLSNR.FLAGS @ OVER HLSNR.FLAGS @ <> IF 2DROP 0 EXIT THEN
    OVER HLSNR.METHOD-A @ 2 PICK HLSNR.METHOD-U @
    2 PICK HLSNR.METHOD-A @ 3 PICK HLSNR.METHOD-U @ _HLSN-SPAN= 0= IF
        2DROP 0 EXIT
    THEN
    OVER HLSNR.PATH-A @ ROT HLSNR.PATH-U @
    ROT DUP HLSNR.PATH-A @ SWAP HLSNR.PATH-U @ _HLSN-SPAN= ;

: _HLSN-HELD?  ( route listener -- flag )
    HLSN.ROUTES @ BEGIN ?DUP WHILE
        2DUP _HLR.ROUTE _HLSN-SAME-ROUTE? IF 2DROP -1 EXIT THEN
        @
    REPEAT
    DROP 0 ;

\ Add the route ROUTE describes, owned by its owner.  The listener copies
\ the record and its strings and takes over its context; the router takes
\ it once no connection is live.
: HLSN-ROUTE-ADD  ( route listener -- status )
    DUP HLSN-OPEN? 0= IF 2DROP HLSN-S-STATE EXIT THEN
    OVER _HLSN-ROUTE? 0= IF 2DROP HLSN-S-INVALID EXIT THEN
    2DUP _HLSN-HELD? IF 2DROP HLSN-S-DUPLICATE EXIT THEN
    OVER HLSNR.METHOD-U @ 2 PICK HLSNR.PATH-U @ + 8 + HLSN-ROUTE-SIZE +
    ALLOCATE IF DROP 2DROP HLSN-S-NOMEM EXIT THEN    ( route listener held )
    2 PICK OVER _HLR.ROUTE HLSN-ROUTE-SIZE MOVE
    DUP _HLR.ROUTE HLSN-ROUTE-SIZE +                 ( route listener held bytes )
    3 PICK HLSNR.METHOD-A @ OVER 5 PICK HLSNR.METHOD-U @ MOVE
    DUP 2 PICK _HLR.ROUTE HLSNR.METHOD-A !
    3 PICK HLSNR.METHOD-U @ +
    3 PICK HLSNR.PATH-A @ OVER 5 PICK HLSNR.PATH-U @ MOVE
    OVER _HLR.ROUTE HLSNR.PATH-A !                   ( route listener held )
    OVER HLSN.ROUTES @ OVER !
    OVER HLSN.ROUTES !
    -1 SWAP HLSN.DIRTY ! DROP HLSN-S-OK ;

\ ---------------------------------------------------------------------
\ Connections
\ ---------------------------------------------------------------------

\ The connection's mark of progress: its state and the bytes it has read
\ and sent.  A step that changes it did work.
: _HLC-MARK  ( record -- n )
    DUP _HLC.HCONN HCONN-STATE@ 16 LSHIFT
    OVER _HLC.HCONN HCONN.RX-OFFSET @ +
    OVER _HLC.HCONN HCONN.RX-U @ 8 LSHIFT +
    OVER _HLC.RESPONSE HRESP-HEADER-SENT@ 24 LSHIFT +
    SWAP _HLC.RESPONSE HRESP-BODY-SENT@ 32 LSHIFT + ;

\ Give a connection's port back to the acceptor, then wipe and free its
\ record.
: _HLSN-RETIRE-CONN  ( record listener -- )
    OVER _HLC.PORT @ OVER HLSN.CONFIG HLSNC.CONTEXT @
    2 PICK HLSN.CONFIG HLSNC.RELEASE-XT @ CATCH IF 2DROP THEN
    -1 SWAP HLSN.LIVE +!
    DUP DUP _HLC.SIZE @ 0 FILL FREE ;

\ Step every live connection once, retiring those that ended.
: _HLSN-STEP-CONNECTIONS  ( listener -- )
    DUP HLSN.CONNECTIONS
    BEGIN DUP @ ?DUP WHILE
        DUP _HLC-MARK >R
        DUP _HLC.HCONN HCONN-STEP DROP
        DUP _HLC.HCONN HCONN-TERMINAL? IF
            R> DROP
            DUP @ 2 PICK !
            2 PICK _HLSN-RETIRE-CONN
            -1 2 PICK HLSN.WORKED !
        ELSE
            DUP _HLC-MARK R> <> IF -1 3 PICK HLSN.WORKED ! THEN
            NIP
        THEN
    REPEAT
    2DROP ;

: _HLSN-FREE-SPARE  ( listener -- )
    DUP HLSN.SPARE @ ?DUP IF FREE THEN
    0 OVER HLSN.SPARE ! 0 SWAP HLSN.SPARE-U ! ;

\ A connection record for the next accept, kept while no port comes.
: _HLSN-SPARE  ( listener -- record | 0 )
    DUP HLSN.SPARE @ ?DUP IF NIP EXIT THEN
    DUP _HLSN-RECORD-U DUP ALLOCATE IF
        2DROP 1 SWAP HLSN.REFUSED +! 0 EXIT
    THEN                                    ( listener bytes record )
    SWAP 2 PICK HLSN.SPARE-U !
    DUP ROT HLSN.SPARE ! ;

\ Build a connection over PORT in RECORD and start it.
: _HLSN-CONNECT  ( port record listener -- status )
    >R
    DUP R@ HLSN.SPARE-U @ 0 FILL
    R@ HLSN.SPARE-U @ OVER _HLC.SIZE !
    TUCK _HLC.PORT !                        ( record )
    DUP _HLC.HEAD R@ HLSN.CONFIG HLSNC.HEAD-U @
    R@ HLSN.CONFIG HLSNC.BODY-LIMIT @ 0 0 5 PICK _HLC.REQUEST WREQ-INIT
    WREQ-S-PENDING <> IF DROP R> DROP HCONN-S-INVALID EXIT THEN
    DUP R@ _HLC-REPLY + R@ HLSN.CONFIG HLSNC.REPLY-U @
    2 PICK R@ _HLC-SEND + R@ HLSN.CONFIG HLSNC.SEND-U @
    4 PICK _HLC.RESPONSE HRESP-INIT
    HRESP-S-OK <> IF DROP R> DROP HCONN-S-INVALID EXIT THEN
    DUP _HLC.REQUEST OVER _HLC.RESPONSE 2 PICK _HLC.MATCH
    R@ HLSN.ROUTER @ 4 PICK _HLC.PORT @
    5 PICK R@ _HLC-RX + R@ HLSN.CONFIG HLSNC.RX-U @
    \ A router whose routes need no operation storage gives none.
    R@ _HLSN-OPERATION-U DUP IF 8 PICK R@ _HLC-OPERATION + ELSE 0 THEN SWAP
    R@ HLSN.CONFIG HLSNC.AUTHORITY-A @ R@ HLSN.CONFIG HLSNC.AUTHORITY-U @
    11 PICK _HLC.HCONN HCONN-INIT
    HCONN-S-PENDING <> IF DROP R> DROP HCONN-S-INVALID EXIT THEN
    _HLC.HCONN HCONN-START R> DROP ;

\ Accept at most one connection, when the router is current.
: _HLSN-ACCEPT  ( listener -- )
    DUP HLSN.DIRTY @ IF DROP EXIT THEN
    DUP HLSN.ROUTER @ 0= IF DROP EXIT THEN
    DUP _HLSN-SPARE ?DUP 0= IF DROP EXIT THEN    ( listener record )
    OVER HLSN.CONFIG HLSNC.CONTEXT @
    2 PICK HLSN.CONFIG HLSNC.ACCEPT-XT @ CATCH IF DROP 0 THEN
    ?DUP 0= IF 2DROP EXIT THEN                   ( listener record port )
    0 3 PICK HLSN.SPARE !
    2DUP SWAP 4 PICK _HLSN-CONNECT
    HCONN-S-PENDING <> IF                        ( listener record port )
        2 PICK HLSN.CONFIG HLSNC.CONTEXT @
        3 PICK HLSN.CONFIG HLSNC.RELEASE-XT @ CATCH IF 2DROP THEN
        DUP 2 PICK HLSN.SPARE-U @ 0 FILL FREE DROP EXIT
    THEN
    DROP                                         ( listener record )
    OVER HLSN.CONNECTIONS @ OVER !
    OVER HLSN.CONNECTIONS !
    1 OVER HLSN.LIVE +!  1 OVER HLSN.ACCEPTED +!
    -1 SWAP HLSN.WORKED ! ;

\ ---------------------------------------------------------------------
\ The router
\ ---------------------------------------------------------------------

\ Give a held route's context to its FREE word and free the route.
: _HLSN-ROUTE-FREE  ( held -- )
    DUP _HLR.ROUTE HLSNR.FREE-XT @ ?DUP IF
        OVER _HLR.ROUTE HLSNR.CONTEXT @ SWAP CATCH IF DROP THEN
    THEN
    FREE ;

: _HLSN-FREE-RETIRED  ( listener -- )
    DUP HLSN.RETIRED @
    BEGIN ?DUP WHILE DUP @ SWAP _HLSN-ROUTE-FREE REPEAT
    0 SWAP HLSN.RETIRED ! ;

: _HLSN-FREE-ROUTER  ( listener -- )
    DUP HLSN.ROUTER @ ?DUP IF FREE THEN 0 SWAP HLSN.ROUTER ! ;

\ The routes' count and their method and path bytes.
: _HLSN-ROUTE-BYTES  ( listener -- count bytes )
    0 0 ROT HLSN.ROUTES @
    BEGIN ?DUP WHILE
        DUP _HLR.ROUTE HLSNR.METHOD-U @ OVER _HLR.ROUTE HLSNR.PATH-U @ +
        ROT + ROT 1+ SWAP ROT @
    REPEAT ;

\ Add a held route to ROUTER.
: _HLSN-ROUTER-ADD  ( held router -- status )
    >R _HLR.ROUTE
    DUP HLSNR.METHOD-A @ OVER HLSNR.METHOD-U @
    2 PICK HLSNR.PATH-A @ 3 PICK HLSNR.PATH-U @
    4 PICK HLSNR.CONTEXT @ 5 PICK HLSNR.OPERATION @
    6 PICK HLSNR.START-XT @ 7 PICK HLSNR.POLL-XT @
    8 PICK HLSNR.CANCEL-XT @ 9 PICK HLSNR.CLEANUP-XT @
    10 PICK HLSNR.FLAGS @ HROUTE-F-PREFIX AND IF
        R@ HROUTER-ADD-PREFIX
    ELSE
        R@ HROUTER-ADD
    THEN
    NIP R> DROP ;

\ A sealed router over the held routes, in one heap block: the router
\ record, its entries and its string arena.  0 when memory refuses.
: _HLSN-BUILD-ROUTER  ( listener -- router | 0 )
    DUP _HLSN-ROUTE-BYTES 1 MAX SWAP 1 MAX SWAP   ( listener count bytes )
    OVER HROUTER-ENTRY-BYTES OVER + HROUTER-SIZE + ALLOCATE IF
        DROP 2DROP DROP 0 EXIT
    THEN                                          ( listener count bytes block )
    >R R@ HROUTER-SIZE + 2 PICK                   ( l count bytes entries count )
    2DUP HROUTER-ENTRY-BYTES + 3 PICK R@ HROUTER-INIT
    NIP NIP HROUTER-S-OK <> IF DROP R> FREE 0 EXIT THEN
    HLSN.ROUTES @
    BEGIN ?DUP WHILE
        DUP R@ _HLSN-ROUTER-ADD HROUTER-S-OK <> IF
            DROP R> FREE 0 EXIT
        THEN
        @
    REPEAT
    R@ HROUTER-SEAL HROUTER-S-OK <> IF R> FREE 0 EXIT THEN
    R> ;

\ When routes changed and no connection is live: free the routes no
\ connection can reach and rebuild the router.
: _HLSN-REBUILD  ( listener -- )
    DUP HLSN.DIRTY @ 0= IF DROP EXIT THEN
    DUP HLSN.LIVE @ IF DROP EXIT THEN
    DUP _HLSN-FREE-RETIRED
    DUP _HLSN-FREE-SPARE
    DUP _HLSN-FREE-ROUTER
    DUP _HLSN-BUILD-ROUTER ?DUP 0= IF DROP EXIT THEN
    OVER HLSN.ROUTER !
    0 SWAP HLSN.DIRTY ! ;

\ ---------------------------------------------------------------------
\ Pumping, release and close
\ ---------------------------------------------------------------------

: _HLSN-POLL  ( listener -- )
    HLSN.CONFIG DUP HLSNC.POLL-XT @ ?DUP IF
        SWAP HLSNC.CONTEXT @ SWAP CATCH IF DROP THEN
    ELSE
        DROP
    THEN ;

\ One pump: poll the transport, rebuild the router when it may, accept at
\ most one connection, and step every live connection once.  WORKED? when
\ a connection was accepted, ended, or moved.
: HLSN-STEP  ( listener -- worked? )
    DUP HLSN-OPEN? 0= IF DROP 0 EXIT THEN
    0 OVER HLSN.WORKED !
    DUP _HLSN-POLL
    DUP _HLSN-REBUILD
    DUP _HLSN-ACCEPT
    DUP _HLSN-STEP-CONNECTIONS
    HLSN.WORKED @ ;

\ Cancel every live connection; further steps end them.
: _HLSN-CANCEL-ALL  ( listener -- )
    HLSN.CONNECTIONS @
    BEGIN ?DUP WHILE DUP _HLC.HCONN HCONN-CANCEL DROP @ REPEAT ;

\ Take back every route of the owner ID GEN.  When it had any, the live
\ connections are cancelled, which further steps end; the router is
\ rebuilt without the routes once none is live, and their contexts freed.
: HLSN-RELEASE-OWNER  ( id gen listener -- status )
    DUP HLSN-OPEN? 0= IF DROP 2DROP HLSN-S-STATE EXIT THEN
    DUP HLSN-ROUTES@ >R >R R@ HLSN.ROUTES       ( id gen link )
    BEGIN DUP @ ?DUP WHILE                       ( id gen link held )
        DUP _HLR.ROUTE HLSNR.OWNER-ID @ 4 PICK =
        OVER _HLR.ROUTE HLSNR.OWNER-GEN @ 4 PICK = AND IF
            DUP @ 2 PICK !
            R@ HLSN.RETIRED @ OVER ! R@ HLSN.RETIRED !
            -1 R@ HLSN.DIRTY !
        ELSE
            NIP
        THEN
    REPEAT
    DROP 2DROP
    R> DUP HLSN-ROUTES@ R> < IF _HLSN-CANCEL-ALL ELSE DROP THEN
    HLSN-S-OK ;

\ Close the listener: cancel and end every connection, free every route,
\ the router and the authority.  The acceptor's own transport is the
\ host's to close afterwards.
: HLSN-FINI  ( listener -- )
    DUP HLSN-OPEN? 0= IF DROP EXIT THEN
    DUP _HLSN-CANCEL-ALL
    BEGIN DUP HLSN.LIVE @ WHILE
        DUP _HLSN-POLL DUP _HLSN-STEP-CONNECTIONS
    REPEAT
    DUP HLSN.ROUTES @ BEGIN ?DUP WHILE DUP @ SWAP _HLSN-ROUTE-FREE REPEAT
    0 OVER HLSN.ROUTES !
    DUP _HLSN-FREE-RETIRED
    DUP _HLSN-FREE-SPARE
    DUP _HLSN-FREE-ROUTER
    DUP HLSN.CONFIG HLSNC.AUTHORITY-A @ ?DUP IF FREE THEN
    HLSN-STATE-CLOSED SWAP HLSN.STATE ! ;
