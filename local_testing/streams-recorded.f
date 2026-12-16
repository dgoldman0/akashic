\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ streams-recorded.f - a feed binding that answers with a recorded feed
\
\ Desk with Streams alone, and a configuration built for a journey
\ (toolchain/image/journey.py), refresh their sources through this
\ binding: the port each fetch leases answers any request with the
\ recorded RSS document, read once from the applet's origin, as a 200
\ response, so the refresh, its commit and the Timeline's events run
\ without a network.

PROVIDED streams-recorded-binding

CREATE _srb-port NET-IO-PORT-SIZE ALLOT
CREATE _srb-binding STREAMS-FEED-BINDING-SIZE ALLOT
CREATE _srb-crlf 13 C, 10 C,
VARIABLE _srb-polls
VARIABLE _srb-fd
VARIABLE _srb-doc-a
VARIABLE _srb-doc-u
VARIABLE _srb-resp-a
VARIABLE _srb-resp-u
VARIABLE _srb-resp-pos

: _srb-open-start  ( context -- io-status )
    DROP 0 _srb-polls ! NIO-S-PENDING ;

: _srb-open-poll  ( context -- io-status )
    DROP 1 _srb-polls +!
    _srb-polls @ 2 >= IF NIO-S-OK ELSE NIO-S-PENDING THEN ;

\ The request is taken whole and not kept.
: _srb-send  ( buffer length context -- count io-status )
    DROP NIP NIO-S-OK ;

: _srb-recv  ( buffer capacity context -- count io-status )
    DROP _srb-resp-u @ _srb-resp-pos @ - MIN
    DUP 0= IF 2DROP 0 NIO-S-EOF EXIT THEN
    _srb-resp-a @ _srb-resp-pos @ + ROT 2 PICK CMOVE
    DUP _srb-resp-pos +! NIO-S-OK ;

: _srb-nothing  ( context -- ) DROP ;
: _srb-close-start  ( context -- io-status ) DROP NIO-S-PENDING ;
: _srb-close-poll  ( context -- io-status ) DROP NIO-S-OK ;

: _srb-port-install  ( -- )
    _srb-port NIO-INIT
    _srb-port _srb-port NIO.CONTEXT !
    ['] _srb-open-start _srb-port NIO.OPEN-START-XT !
    ['] _srb-open-poll _srb-port NIO.OPEN-POLL-XT !
    ['] _srb-send _srb-port NIO.SEND-XT !
    ['] _srb-recv _srb-port NIO.RECV-XT !
    ['] _srb-nothing _srb-port NIO.POLL-XT !
    ['] _srb-nothing _srb-port NIO.CANCEL-XT !
    ['] _srb-close-start _srb-port NIO.CLOSE-START-XT !
    ['] _srb-close-poll _srb-port NIO.CLOSE-POLL-XT ! ;

: _srb-resp,  ( a u -- )
    _srb-resp-a @ _srb-resp-u @ + SWAP DUP _srb-resp-u +! CMOVE ;
: _srb-line,  ( a u -- ) _srb-resp, _srb-crlf 2 _srb-resp, ;

\ A 200 response carrying the recorded document.
: _srb-respond  ( -- )
    0 _srb-resp-u ! 0 _srb-resp-pos !
    S" HTTP/1.1 200 OK" _srb-line,
    S" Content-Type: application/rss+xml" _srb-line,
    S" Content-Length: " _srb-resp, _srb-doc-u @ NUM>STR _srb-line,
    S" Connection: close" _srb-line,
    _srb-crlf 2 _srb-resp,
    _srb-doc-a @ _srb-doc-u @ _srb-resp, ;

: _srb-bind  ( target context -- port status )
    2DROP _srb-respond _srb-port-install _srb-port 0 ;
: _srb-release  ( port context -- status ) 2DROP 0 ;
: _srb-new  ( -- context status ) 0 0 ;
: _srb-free  ( context -- status ) DROP 0 ;

' _srb-new _srb-binding STREAMS-FEED-BINDING-NEW + !
' _srb-bind _srb-binding STREAMS-FEED-BINDING-BIND + !
' _srb-release _srb-binding STREAMS-FEED-BINDING-RELEASE + !
' _srb-free _srb-binding STREAMS-FEED-BINDING-FREE + !

\ Read the recorded document at PATH from INSTANCE's origin, once, with
\ room beside it for the response's head.
: _srb-load  ( path-a path-u instance -- flag )
    _srb-doc-a @ IF DROP 2DROP -1 EXIT THEN
    >R VFS-FF-READ R> CINST-ORIGIN PLACE-OPEN IF DROP 0 EXIT THEN
    _srb-fd !
    _srb-fd @ VFS-SIZE DUP _srb-doc-u !
    DUP 0< IF DROP _srb-fd @ VFS-CLOSE 0 EXIT THEN
    DUP 256 + ALLOCATE IF 2DROP _srb-fd @ VFS-CLOSE 0 EXIT THEN
    _srb-resp-a !
    ALLOCATE IF DROP _srb-fd @ VFS-CLOSE 0 EXIT THEN
    _srb-doc-a !
    _srb-doc-a @ _srb-doc-u @ _srb-fd @ VFS-READ-EXACT
    _srb-fd @ VFS-CLOSE
    0= ;

\ Lend INSTANCE the recorded binding, before its init opens its sources.
: STREAMS-RECORDED-BIND  ( path-a path-u instance -- )
    DUP >R _srb-load 0= ABORT" Streams recorded feed load failed"
    _srb-binding R> CINST-STATE STREAMS-FEED-BINDING-STATE!
    FEEDSRC-S-OK <> ABORT" Streams recorded binding refused" ;
