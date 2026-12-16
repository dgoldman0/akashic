\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ site-route.f - Streams' route serving a bound place read-only
\ =====================================================================
\ Streams serves the place a Practice binds with the role "site" over the
\ machine's web listener (web/http-listener.f), which Desk hosts and lends
\ only to the components a Practice's lending row names.  The route only
\ reads: GET and HEAD of the place's files, through the place set the
\ Practice grants Streams, where no path or symbolic link leaves the place
\ (utils/fs/places.f).  Streams writes the site and File Explorer reads
\ it; the route never opens a file to write it.
\
\ A request's path, its query dropped, is percent-decoded; the request
\ parser has already refused a path whose escapes stand for a slash, a
\ backslash, a control byte or an unreserved byte.  A decoded path with a
\ NUL or a backslash, a "." or ".." segment, or an empty segment but the
\ last is answered 404, as is one longer than a VFS path.  A path ending
\ in "/" names that folder's index.html.  A folder named without its
\ trailing slash is answered 301 to the slashed path, and anything else
\ that is no file 404.  A file goes with the media type its name gives
\ (web/content-type.f) and its exact length; HEAD gets the same header
\ block with no body.  Any other method is answered 405 with Allow: GET,
\ HEAD.
\
\ SSITE-SERVE adds the route for an owner.  From then the listener owns
\ the route's context and frees it once no connection can reach the
\ route; the owner withdraws it with HLSN-RELEASE-OWNER.
\ =====================================================================

PROVIDED akashic-streams-site-route

REQUIRE ../../../web/http-listener.f
REQUIRE ../../../web/content-type.f
REQUIRE ../../../utils/string.f
REQUIRE ../../../utils/fs/places.f
REQUIRE ../../../runtime/practice-binding.f

0 CONSTANT SSITE-S-OK
1 CONSTANT SSITE-S-NOMEM
2 CONSTANT SSITE-S-REFUSED

\ The role a binding takes to be served as the site.
: SSITE-ROLE$  ( -- a u ) S" site" ;

\ The route's context: the place it serves, then the route record
\ SSITE-SERVE fills, which the listener copies.
 0 CONSTANT _SSC-PLACE
 8 CONSTANT _SSC-ROUTE
_SSC-ROUTE HLSN-ROUTE-SIZE + CONSTANT _SSC-SIZE

\ A connection's operation: the open file, its length, and the decoded
\ path, with room after it for index.html.
 0 CONSTANT _SSO-FD
 8 CONSTANT _SSO-SIZE
16 CONSTANT _SSO-PATH-U
24 CONSTANT _SSO-PATH
_SSO-PATH VFS-PATH-MAX + 16 + CONSTANT SSITE-OPERATION-SIZE

: _SSO.FD      ( op -- a ) _SSO-FD + ;
: _SSO.SIZE    ( op -- a ) _SSO-SIZE + ;
: _SSO.PATH-U  ( op -- a ) _SSO-PATH-U + ;
: _SSO.PATH    ( op -- a ) _SSO-PATH + ;
: _SSO-PATH$   ( op -- a u ) DUP _SSO.PATH SWAP _SSO.PATH-U @ ;

\ ---------------------------------------------------------------------
\ The request's path
\ ---------------------------------------------------------------------

\ The request target's path, before any query.
: _SSITE-TARGET-PATH  ( exchange -- a u )
    HCONN-REQUEST@ WREQ-TARGET
    2DUP [CHAR] ? STR-INDEX DUP 0< IF DROP ELSE NIP THEN ;

: _SSITE-HEX  ( c -- n )
    DUP [CHAR] 9 <= IF [CHAR] 0 - ELSE [CHAR] A - 10 + THEN ;

\ Decode the request path A U into the operation's path; 0 when it is
\ longer than a VFS path.  The parser took the target, so every % has two
\ upper-case hex digits after it.
: _SSITE-DECODE  ( a u op -- flag )
    >R 0 R@ _SSO.PATH-U !
    BEGIN DUP WHILE
        R@ _SSO.PATH-U @ VFS-PATH-MAX >= IF 2DROP R> DROP 0 EXIT THEN
        OVER C@ [CHAR] % = IF
            OVER 1+ C@ _SSITE-HEX 16 *  2 PICK 2 + C@ _SSITE-HEX +
            >R 3 - SWAP 3 + SWAP R>
        ELSE
            OVER C@ >R 1- SWAP 1+ SWAP R>
        THEN
        R@ _SSO.PATH R@ _SSO.PATH-U @ + C!  1 R@ _SSO.PATH-U +!
    REPEAT
    2DROP R> DROP -1 ;

: _SSITE-DOTS?  ( seg-a seg-u -- flag )
    DUP 1 = IF DROP C@ [CHAR] . = EXIT THEN
    DUP 2 = IF DROP DUP C@ [CHAR] . = SWAP 1+ C@ [CHAR] . = AND EXIT THEN
    2DROP 0 ;

\ Whether a decoded path names something a site may hold: it begins
\ with "/", holds no NUL or backslash, and no segment is "." or "..",
\ nor empty but the last.
: _SSITE-SAFE?  ( a u -- flag )
    DUP 0= IF 2DROP 0 EXIT THEN
    OVER C@ [CHAR] / <> IF 2DROP 0 EXIT THEN
    OVER 1+ 0                                   ( a u seg-a seg-u )
    2 PICK 1 ?DO
        3 PICK I + C@
        DUP 0= OVER 92 = OR IF DROP 2DROP 2DROP 0 UNLOOP EXIT THEN
        [CHAR] / = IF
            DUP 0= IF 2DROP 2DROP 0 UNLOOP EXIT THEN
            2DUP _SSITE-DOTS? IF 2DROP 2DROP 0 UNLOOP EXIT THEN
            2DROP OVER I + 1+ 0
        ELSE
            1+
        THEN
    LOOP
    _SSITE-DOTS? 0= NIP NIP ;

\ ---------------------------------------------------------------------
\ Responses
\ ---------------------------------------------------------------------

\ A response with no body, with the header field NAME when NAME is not
\ empty, sealed.
: _SSITE-BARE  ( name-a name-u value-a value-u code exchange -- outcome )
    HCONN-RESPONSE@ >R
    R@ HRESP-BEGIN IF 2DROP 2DROP R> DROP HROUTE-OUTCOME-FAILED EXIT THEN
    2 PICK IF
        R@ HRESP-HEADER-FIELD IF R> DROP HROUTE-OUTCOME-FAILED EXIT THEN
    ELSE
        2DROP 2DROP
    THEN
    0 0 0 R@ HRESP-BODY-SOURCE IF R> DROP HROUTE-OUTCOME-FAILED EXIT THEN
    R> HRESP-SEAL IF HROUTE-OUTCOME-FAILED ELSE HROUTE-OUTCOME-RESPONSE THEN ;

: _SSITE-NOT-FOUND  ( exchange -- outcome ) >R 0 0 0 0 404 R> _SSITE-BARE ;

: _SSITE-NOT-ALLOWED  ( exchange -- outcome )
    >R S" Allow" S" GET, HEAD" 405 R> _SSITE-BARE ;

\ 301 to the request's path with a slash after it, written into the
\ operation's path.
: _SSITE-REDIRECT  ( exchange op -- outcome )
    OVER _SSITE-TARGET-PATH                         ( exchange op a u )
    DUP VFS-PATH-MAX >= IF 2DROP DROP _SSITE-NOT-FOUND EXIT THEN
    2 PICK _SSO.PATH SWAP DUP >R MOVE               ( exchange op )
    [CHAR] / OVER _SSO.PATH R@ + C!
    _SSO.PATH R> 1+ S" Location" 2SWAP 301 5 ROLL _SSITE-BARE ;

\ The response body: the open file's bytes from OFFSET.
: SSITE-READ  ( offset scratch requested op -- count source-status )
    _SSO.FD @ >R
    ROT R@ VFS-SEEK? IF 2DROP R> DROP 0 HRESP-SOURCE-S-FAILED EXIT THEN
    R> VFS-READ? IF DROP 0 HRESP-SOURCE-S-FAILED EXIT THEN
    DUP IF HRESP-SOURCE-S-OK ELSE HRESP-SOURCE-S-END THEN ;

\ ---------------------------------------------------------------------
\ The route's callbacks
\ ---------------------------------------------------------------------

: _SSITE-METHOD?  ( exchange a u -- flag )
    ROT HCONN-REQUEST@ WREQ-METHOD STR-STR= ;

\ The type of the entry the operation's path names in PLACE, after a
\ final symbolic link, or 0 when there is none in the place.
: _SSITE-TYPE  ( op place -- type )
    >R _SSO-PATH$ R> PLACE-RESOLVE IF DROP 0 EXIT THEN IN.TYPE @ ;

: _SSITE-INDEX  ( op -- )
    >R S" index.html" R@ _SSO.PATH R@ _SSO.PATH-U @ + SWAP
    DUP R> _SSO.PATH-U +! MOVE ;

\ Open the file and build its response, GET's or HEAD's.
: _SSITE-FILE  ( exchange op place -- outcome )
    >R DUP _SSO-PATH$ VFS-FF-READ R> PLACE-OPEN IF
        2DROP _SSITE-NOT-FOUND EXIT
    THEN
    OVER _SSO.FD !                                  ( exchange op )
    DUP _SSO.FD @ VFS-SIZE OVER _SSO.SIZE !
    OVER HCONN-RESPONSE@ >R
    200 R@ HRESP-BEGIN IF 2DROP R> DROP HROUTE-OUTCOME-FAILED EXIT THEN
    DUP _SSO-PATH$ WEB-CONTENT-TYPE R@ HRESP-CONTENT-TYPE IF
        2DROP R> DROP HROUTE-OUTCOME-FAILED EXIT
    THEN
    DUP _SSO.SIZE @ OVER ['] SSITE-READ R@ HRESP-BODY-SOURCE IF
        2DROP R> DROP HROUTE-OUTCOME-FAILED EXIT
    THEN
    DROP S" HEAD" _SSITE-METHOD? IF
        R@ HRESP-OMIT-BODY IF R> DROP HROUTE-OUTCOME-FAILED EXIT THEN
    THEN
    R> HRESP-SEAL IF HROUTE-OUTCOME-FAILED ELSE HROUTE-OUTCOME-RESPONSE THEN ;

: SSITE-START  ( exchange op context -- outcome )
    _SSC-PLACE + @ >R
    OVER HCONN-BODY-DISCARD DROP
    OVER S" GET" _SSITE-METHOD? >R OVER S" HEAD" _SSITE-METHOD? R> OR 0= IF
        DROP R> DROP _SSITE-NOT-ALLOWED EXIT
    THEN
    OVER _SSITE-TARGET-PATH 2 PICK _SSITE-DECODE 0= IF
        DROP R> DROP _SSITE-NOT-FOUND EXIT
    THEN
    DUP _SSO-PATH$ _SSITE-SAFE? 0= IF DROP R> DROP _SSITE-NOT-FOUND EXIT THEN
    DUP _SSO-PATH$ + 1- C@ [CHAR] / = IF DUP _SSITE-INDEX THEN
    DUP R@ _SSITE-TYPE CASE
        VFS-T-FILE OF R> _SSITE-FILE ENDOF
        VFS-T-DIR OF R> DROP _SSITE-REDIRECT ENDOF
        DROP DROP R> DROP _SSITE-NOT-FOUND 0
    ENDCASE ;

\ START answers at once, so the connection never polls the route.
: SSITE-POLL  ( exchange op context -- outcome )
    2DROP DROP HROUTE-OUTCOME-FAILED ;

: SSITE-CANCEL  ( exchange op context -- outcome )
    2DROP DROP HROUTE-OUTCOME-CANCELLED ;

: SSITE-CLEANUP  ( exchange op context -- error )
    DROP NIP DUP _SSO.FD @ ?DUP IF VFS-CLOSE? ELSE 0 THEN
    0 ROT _SSO.FD ! ;

: SSITE-FREE  ( context -- ) DUP _SSC-SIZE 0 FILL FREE ;

\ ---------------------------------------------------------------------
\ Serving
\ ---------------------------------------------------------------------

\ Serve PLACE read-only on LISTENER as a route of the owner ID GEN, which
\ takes every method and path and answers as the header says.
: SSITE-SERVE  ( listener place id gen -- status )
    _SSC-SIZE ALLOCATE IF DROP 2DROP 2DROP SSITE-S-NOMEM EXIT THEN
    DUP _SSC-SIZE 0 FILL
    3 ROLL OVER _SSC-PLACE + !                      ( listener id gen context )
    DUP _SSC-ROUTE + >R
    R@ HLSNR.CONTEXT !
    R@ HLSNR.OWNER-GEN ! R@ HLSNR.OWNER-ID !         ( listener )
    S" *" R@ HLSNR.METHOD-U ! R@ HLSNR.METHOD-A !
    S" /" R@ HLSNR.PATH-U ! R@ HLSNR.PATH-A !
    HROUTE-F-PREFIX R@ HLSNR.FLAGS !
    SSITE-OPERATION-SIZE R@ HLSNR.OPERATION !
    ['] SSITE-START R@ HLSNR.START-XT !
    ['] SSITE-POLL R@ HLSNR.POLL-XT !
    ['] SSITE-CANCEL R@ HLSNR.CANCEL-XT !
    ['] SSITE-CLEANUP R@ HLSNR.CLEANUP-XT !
    ['] SSITE-FREE R@ HLSNR.FREE-XT !
    R@ SWAP HLSN-ROUTE-ADD IF
        R> HLSNR.CONTEXT @ SSITE-FREE SSITE-S-REFUSED EXIT
    THEN
    R> DROP SSITE-S-OK ;

\ The place of SET that the binding with the role "site" names in the
\ Practice's bindings VIEW, or 0 when no binding takes the role or SET
\ does not hold its place.
: SSITE-PLACE  ( view set -- place | 0 )
    DUP 0= IF NIP EXIT THEN
    SWAP PBVIEW-RECORD ?DUP 0= IF DROP 0 EXIT THEN    ( set record )
    SSITE-ROLE$ 0 3 PICK PBND-ROLE-NEXT DROP          ( set record table index )
    OVER PBND-PLACES <> OVER 0< OR IF 2DROP 2DROP 0 EXIT THEN
    NIP PBND-PLACES ROT PBND-NAME$ ROT PLSET-FIND ;
