\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  http-buffered.f - Cooperative bounded HTTP exchange over a native port
\ =====================================================================
\  The caller owns the request, port, and response-body buffer. This module
\  owns only parser state, a small receive scratch buffer, and an inflater
\  record.
\
\  A caller that asks for gzip with HBUF-GZIP! gets a body whose one
\  Content-Encoding is gzip inflated into its buffer as it arrives, the
\  buffer serving as the inflater's window.  The bytes as sent and the
\  bytes inflated each count against the buffer's capacity, and the body
\  must be exactly one whole gzip member.  The caller still sends its own
\  Accept-Encoding and admits the response's Content-Encoding.
\
\  An exchange made with HBUF-INIT-GROWING starts with no body buffer and
\  grows one of its own to what the body holds, as sent or as inflated:
\  twice the size or the need and 4 KiB at least, moving the body into it
\  and wiping the one it left.  A gzip body's inflater is told where its
\  output moved (INFL-MOVED), so the buffer stays its window.
\  HBUF-BUDGET! sets the most bytes the body may take, as sent and as
\  inflated; without one the parser's body limit bounds the body as sent
\  and memory bounds it as inflated.  HBUF-BODY-FREE wipes and frees the
\  buffer.
\ =====================================================================

PROVIDED akashic-http-buffered

REQUIRE http-request.f
REQUIRE http-stream.f
REQUIRE ../utils/inflate.f

0 CONSTANT HBUF-S-OK
1 CONSTANT HBUF-S-PENDING
2 CONSTANT HBUF-S-INVALID
3 CONSTANT HBUF-S-CAPACITY
4 CONSTANT HBUF-S-TRANSPORT
5 CONSTANT HBUF-S-PROTOCOL
6 CONSTANT HBUF-S-BUSY
7 CONSTANT HBUF-S-CANCELLED

1 CONSTANT HBUF-F-PERSISTENT
2 CONSTANT HBUF-F-GZIP
4 CONSTANT HBUF-F-GROWS        \ the body buffer grows to an identity body
8 CONSTANT _HBUF-F-OWNS        \ the body buffer is one the exchange grew into

\ How the body came.
0 CONSTANT HBUF-C-IDENTITY
1 CONSTANT HBUF-C-GZIP

\ Why the body was refused.
0 CONSTANT HBUF-B-OK
1 CONSTANT HBUF-B-CAPACITY      \ as sent or as inflated, past the buffer
2 CONSTANT HBUF-B-DAMAGED       \ a gzip body the inflater refused
3 CONSTANT HBUF-B-TRAILING      \ bytes after a gzip body's member
4 CONSTANT HBUF-B-CUT           \ a gzip body that ended inside its member

0 CONSTANT HBUF-STATE-IDLE
1 CONSTANT HBUF-STATE-SENDING
2 CONSTANT HBUF-STATE-RECEIVING
3 CONSTANT HBUF-STATE-DONE
4 CONSTANT HBUF-STATE-ERROR
5 CONSTANT HBUF-STATE-CANCELLED
6 CONSTANT HBUF-STATE-OPENING
7 CONSTANT HBUF-STATE-CLOSING

4096 CONSTANT HBUF-RECV-CAPACITY

  0 CONSTANT _HBUF-PORT
  8 CONSTANT _HBUF-REQUEST
 16 CONSTANT _HBUF-STATE
 24 CONSTANT _HBUF-LAST-STATUS
 32 CONSTANT _HBUF-BODY-A
 40 CONSTANT _HBUF-BODY-CAP
 48 CONSTANT _HBUF-BODY-U
 56 CONSTANT _HBUF-HTTP-CODE
 64 CONSTANT _HBUF-FLAGS
 72 CONSTANT _HBUF-CODING
 80 CONSTANT _HBUF-BODY-STATUS
 88 CONSTANT _HBUF-BUDGET
 96 CONSTANT _HBUF-PARSER
_HBUF-PARSER HSTR-PARSER-SIZE + CONSTANT _HBUF-RECV
_HBUF-RECV HBUF-RECV-CAPACITY + CONSTANT _HBUF-INFL
_HBUF-INFL INFL-SIZE + CONSTANT HTTP-BUFFERED-SIZE

: HBUF.PORT        ( exchange -- a ) _HBUF-PORT + ;
: HBUF.REQUEST     ( exchange -- a ) _HBUF-REQUEST + ;
: HBUF.STATE       ( exchange -- a ) _HBUF-STATE + ;
: HBUF.LAST-STATUS ( exchange -- a ) _HBUF-LAST-STATUS + ;
: HBUF.BODY-A      ( exchange -- a ) _HBUF-BODY-A + ;
: HBUF.BODY-CAP    ( exchange -- a ) _HBUF-BODY-CAP + ;
: HBUF.BODY-U      ( exchange -- a ) _HBUF-BODY-U + ;
: HBUF.HTTP-CODE   ( exchange -- a ) _HBUF-HTTP-CODE + ;
: HBUF.FLAGS       ( exchange -- a ) _HBUF-FLAGS + ;
: HBUF.CODING      ( exchange -- a ) _HBUF-CODING + ;
: HBUF.BODY-STATUS ( exchange -- a ) _HBUF-BODY-STATUS + ;
: HBUF.BUDGET      ( exchange -- a ) _HBUF-BUDGET + ;
: HBUF.PARSER      ( exchange -- parser ) _HBUF-PARSER + ;
: HBUF.RECV        ( exchange -- buffer ) _HBUF-RECV + ;
: HBUF.INFL        ( exchange -- infl ) _HBUF-INFL + ;

: HBUF-CODING@       ( exchange -- coding ) HBUF.CODING @ ;
: HBUF-BODY-STATUS@  ( exchange -- status ) HBUF.BODY-STATUS @ ;

VARIABLE _HBUFH-P
VARIABLE _HBUFH-X

\ Whether the response's one Content-Encoding names gzip.
: _HBUF-GZIP-CODED?  ( parser -- flag )
    >R S" content-encoding" R@ HSTR-HEADER-COUNT 1 <> IF
        R> DROP 0 EXIT
    THEN
    S" content-encoding" R> HSTR-HEADER 0= IF 2DROP 0 EXIT THEN
    2DUP S" gzip" STR-STRI= IF 2DROP -1 EXIT THEN
    S" x-gzip" STR-STRI= ;

: _HBUF-HEADERS  ( parser exchange -- status )
    _HBUFH-X ! _HBUFH-P !
    _HBUFH-P @ HSTR.CODE @ _HBUFH-X @ HBUF.HTTP-CODE !
    _HBUFH-X @ HBUF.FLAGS @ HBUF-F-GZIP AND IF
        _HBUFH-P @ _HBUF-GZIP-CODED? IF
            HBUF-C-GZIP _HBUFH-X @ HBUF.CODING !
            0 0 INFL-W-GZIP _HBUFH-X @ HBUF.INFL INFL-INIT
        THEN
    THEN 0 ;

VARIABLE _HBUFB-P
VARIABLE _HBUFB-X
VARIABLE _HBUFB-A
VARIABLE _HBUFB-U

\ Refuse the body for REASON; the parser stops on the nonzero status.
: _HBUF-REFUSE  ( reason -- 1 )
    _HBUFB-X @ HBUF.BODY-STATUS ! 1 ;

VARIABLE _HBUFG-X
VARIABLE _HBUFG-NEED
VARIABLE _HBUFG-NEW

\ Whether the body buffer can hold NEED bytes: it can, or the exchange
\ grows and takes one that can, within its budget, with the body so far
\ moved into it and the buffer it left wiped, and freed when the
\ exchange's own.  A gzip body's inflater learns where its output went.
: _HBUF-ROOM  ( need exchange -- flag )
    _HBUFG-X ! _HBUFG-NEED !
    _HBUFG-NEED @ _HBUFG-X @ HBUF.BODY-CAP @ > 0= IF -1 EXIT THEN
    _HBUFG-X @ HBUF.FLAGS @ HBUF-F-GROWS AND 0= IF 0 EXIT THEN
    _HBUFG-X @ HBUF.BUDGET @ ?DUP IF _HBUFG-NEED @ < IF 0 EXIT THEN THEN
    _HBUFG-X @ HBUF.BODY-CAP @ 2* _HBUFG-NEED @ MAX 4096 MAX
    _HBUFG-X @ HBUF.BUDGET @ ?DUP IF MIN THEN _HBUFG-NEED !
    _HBUFG-NEED @ ALLOCATE IF DROP 0 EXIT THEN _HBUFG-NEW !
    _HBUFG-X @ HBUF.BODY-A @ ?DUP IF
        DUP _HBUFG-NEW @ _HBUFG-X @ HBUF.BODY-U @ CMOVE
        DUP _HBUFG-X @ HBUF.BODY-CAP @ 0 FILL
        _HBUFG-X @ HBUF.FLAGS @ _HBUF-F-OWNS AND IF FREE ELSE DROP THEN
    THEN
    _HBUFG-NEW @ _HBUFG-X @ HBUF.BODY-A !
    _HBUFG-NEED @ _HBUFG-X @ HBUF.BODY-CAP !
    _HBUFG-X @ HBUF.FLAGS DUP @ _HBUF-F-OWNS OR SWAP !
    _HBUFG-X @ HBUF.CODING @ HBUF-C-GZIP = IF
        _HBUFG-NEW @ _HBUFG-X @ HBUF.INFL INFL-MOVED
    THEN
    -1 ;

: _HBUF-COPY  ( -- status )
    _HBUFB-X @ HBUF.BODY-U @ _HBUFB-U @ +
    _HBUFB-X @ _HBUF-ROOM 0= IF HBUF-B-CAPACITY _HBUF-REFUSE EXIT THEN
    _HBUFB-A @ _HBUFB-X @ HBUF.BODY-A @
    _HBUFB-X @ HBUF.BODY-U @ + _HBUFB-U @ CMOVE
    _HBUFB-U @ _HBUFB-X @ HBUF.BODY-U +! 0 ;

\ The most bytes a body may take as sent: the buffer's capacity, or a
\ growing exchange's budget, or with no budget all a cell counts.
: _HBUF-SENT-MAX  ( exchange -- bytes )
    DUP HBUF.FLAGS @ HBUF-F-GROWS AND 0= IF HBUF.BODY-CAP @ EXIT THEN
    HBUF.BUDGET @ ?DUP 0= IF 0x7FFFFFFFFFFFFFFF THEN ;

\ Inflate a slice of a gzip body into the buffer after the bytes before.
\ When the inflated body fills the buffer with more to give, a growing
\ exchange takes a larger one (_HBUF-ROOM) and inflates the rest of the
\ slice into it.  A full buffer still takes a slice that gives nothing,
\ such as the member's trailer, so a body may fill its budget exactly.
: _HBUF-INFLATE  ( -- status )
    _HBUFB-X @ HBUF.INFL INFL-DONE? IF HBUF-B-TRAILING _HBUF-REFUSE EXIT THEN
    _HBUFB-P @ HSTR.BODY-TOTAL @ _HBUFB-U @ +
    _HBUFB-X @ _HBUF-SENT-MAX > IF HBUF-B-CAPACITY _HBUF-REFUSE EXIT THEN
    BEGIN
        _HBUFB-A @ _HBUFB-U @
        _HBUFB-X @ HBUF.BODY-A @ _HBUFB-X @ HBUF.BODY-U @ +
        _HBUFB-X @ HBUF.BODY-CAP @ _HBUFB-X @ HBUF.BODY-U @ -
        _HBUFB-X @ HBUF.INFL INFL-FEED           ( in-used out-used status )
        SWAP _HBUFB-X @ HBUF.BODY-U +!           ( in-used status )
        DUP INFL-S-FULL = IF
            DROP DUP _HBUFB-A +! NEGATE _HBUFB-U +!
            _HBUFB-X @ HBUF.BODY-U @ 1+ _HBUFB-X @ _HBUF-ROOM 0= IF
                HBUF-B-CAPACITY _HBUF-REFUSE EXIT
            THEN
        ELSE
            DUP INFL-S-MORE = IF 2DROP 0 EXIT THEN
            INFL-S-DONE = IF
                _HBUFB-U @ < IF HBUF-B-TRAILING _HBUF-REFUSE ELSE 0 THEN EXIT
            THEN
            DROP HBUF-B-DAMAGED _HBUF-REFUSE EXIT
        THEN
    AGAIN ;

: _HBUF-BODY  ( parser exchange -- status )
    _HBUFB-X ! _HBUFB-P !
    _HBUFB-P @ HSTR-BODY-SLICE _HBUFB-U ! _HBUFB-A !
    _HBUFB-X @ HBUF.CODING @ HBUF-C-GZIP = IF
        _HBUF-INFLATE
    ELSE
        _HBUF-COPY
    THEN ;

\ A gzip body ends with its member; a body of no bytes is empty.
: _HBUF-BODY-ENDED?  ( exchange -- flag )
    DUP HBUF.CODING @ HBUF-C-GZIP <> IF DROP -1 EXIT THEN
    DUP HBUF.INFL INFL-DONE? IF DROP -1 EXIT THEN
    DUP HBUF.PARSER HSTR.BODY-TOTAL @ 0= IF DROP -1 EXIT THEN
    HBUF-B-CUT SWAP HBUF.BODY-STATUS ! 0 ;

VARIABLE _HBUFI-X

: _HBUF-INIT  ( body-a body-capacity -- status )
    _HBUFI-X @ HBUF.BODY-CAP ! _HBUFI-X @ HBUF.BODY-A !
    _HBUFI-X @ HBUF.PARSER HSTR-INIT
    ['] _HBUF-HEADERS _HBUFI-X @ HBUF.PARSER HSTR-ON-HEADERS!
    ['] _HBUF-BODY _HBUFI-X @ HBUF.PARSER HSTR-ON-BODY!
    _HBUFI-X @ _HBUFI-X @ HBUF.PARSER HSTR-CONTEXT!
    HBUF-STATE-IDLE _HBUFI-X @ HBUF.STATE !
    HBUF-S-OK ;

: HBUF-INIT  ( body-a body-capacity exchange -- status )
    DUP _HBUFI-X ! HTTP-BUFFERED-SIZE 0 FILL
    OVER 0= OVER 0> 0= OR IF 2DROP HBUF-S-INVALID EXIT THEN
    _HBUF-INIT ;

\ An exchange with no body buffer, which grows one of its own to what the
\ body holds (HBUF-F-GROWS); HBUF-BODY-FREE gives it back.
: HBUF-INIT-GROWING  ( exchange -- status )
    DUP _HBUFI-X ! HTTP-BUFFERED-SIZE 0 FILL
    HBUF-F-GROWS _HBUFI-X @ HBUF.FLAGS !
    0 0 _HBUF-INIT ;

\ Wipes and frees a body buffer the exchange grew into, which leaves it
\ with none; a caller's buffer stays the caller's.
: HBUF-BODY-FREE  ( exchange -- )
    DUP HBUF.FLAGS @ _HBUF-F-OWNS AND 0= IF DROP EXIT THEN
    DUP HBUF.BODY-A @ OVER HBUF.BODY-CAP @ 0 FILL
    DUP HBUF.BODY-A @ FREE
    0 OVER HBUF.BODY-A ! 0 OVER HBUF.BODY-CAP ! 0 OVER HBUF.BODY-U !
    HBUF.FLAGS DUP @ _HBUF-F-OWNS INVERT AND SWAP ! ;

\ The most bytes a growing exchange's body may take, as sent and as
\ inflated.  0, as HBUF-INIT-GROWING leaves it, sets none, leaving the
\ parser's body limit and memory to bound the body.
: HBUF-BUDGET!  ( bytes exchange -- ) HBUF.BUDGET ! ;

: HBUF-PERSISTENT!  ( flag exchange -- )
    SWAP IF
        HBUF.FLAGS DUP @ HBUF-F-PERSISTENT OR SWAP !
    ELSE
        HBUF.FLAGS DUP @ HBUF-F-PERSISTENT INVERT AND SWAP !
    THEN ;

: HBUF-GZIP!  ( flag exchange -- )
    SWAP IF
        HBUF.FLAGS DUP @ HBUF-F-GZIP OR SWAP !
    ELSE
        HBUF.FLAGS DUP @ HBUF-F-GZIP INVERT AND SWAP !
    THEN ;

: _HBUF-MESSAGE-RESET  ( exchange -- )
    DUP HBUF.PARSER HSTR-RESET
    DUP HBUF.BODY-A @ OVER HBUF.BODY-CAP @ 0 FILL
    DUP 0 SWAP HBUF.BODY-U !
    DUP 0 SWAP HBUF.HTTP-CODE !
    DUP 0 SWAP HBUF.REQUEST !
    DUP HBUF-C-IDENTITY SWAP HBUF.CODING !
    DUP HBUF-B-OK SWAP HBUF.BODY-STATUS !
    DUP HBUF.INFL INFL-SIZE 0 FILL
    DUP HBUF-S-OK SWAP HBUF.LAST-STATUS !
    HBUF-STATE-IDLE SWAP HBUF.STATE ! ;

: HBUF-RESET  ( exchange -- )
    DUP HBUF.PORT @ 0= IF _HBUF-MESSAGE-RESET EXIT THEN
    DUP HBUF.PORT @ NIO-CANCEL NIO-S-CANCELLED = IF
        DUP 0 SWAP HBUF.PORT !
        _HBUF-MESSAGE-RESET EXIT
    THEN
    DUP _HBUF-MESSAGE-RESET
    DUP HBUF-S-TRANSPORT SWAP HBUF.LAST-STATUS !
    HBUF-STATE-ERROR SWAP HBUF.STATE ! ;

VARIABLE _HBUFS-REQ
VARIABLE _HBUFS-PORT
VARIABLE _HBUFS-X

: HBUF-START  ( request port exchange -- status )
    _HBUFS-X ! _HBUFS-PORT ! _HBUFS-REQ !
    _HBUFS-X @ 0= _HBUFS-REQ @ 0= OR _HBUFS-PORT @ 0= OR IF
        HBUF-S-INVALID EXIT
    THEN
    _HBUFS-X @ HBUF.STATE @ DUP HBUF-STATE-OPENING =
    OVER HBUF-STATE-SENDING = OR
    OVER HBUF-STATE-RECEIVING = OR
    SWAP HBUF-STATE-CLOSING = OR IF HBUF-S-BUSY EXIT THEN
    _HBUFS-X @ HBUF.FLAGS @ HBUF-F-PERSISTENT AND
    _HBUFS-X @ HBUF.STATE @ HBUF-STATE-DONE = AND
    _HBUFS-X @ HBUF.PORT @ _HBUFS-PORT @ = AND
    _HBUFS-PORT @ NIO.OPEN-STATE @ NIO-OPEN-STATE-OPEN = AND IF
        _HBUFS-X @ _HBUF-MESSAGE-RESET
    ELSE
        _HBUFS-X @ HBUF-RESET
        _HBUFS-X @ HBUF.PORT @ IF HBUF-S-TRANSPORT EXIT THEN
        _HBUFS-PORT @ _HBUFS-X @ HBUF.PORT !
        _HBUFS-REQ @ _HBUFS-X @ HBUF.REQUEST !
        _HBUFS-PORT @ NIO-OPEN-START DUP NIO-S-PENDING = IF
            DROP HBUF-STATE-OPENING _HBUFS-X @ HBUF.STATE !
            HBUF-S-PENDING DUP _HBUFS-X @ HBUF.LAST-STATUS ! EXIT
        THEN
        DUP NIO-S-CANCELLED = IF
            DROP _HBUFS-PORT @ NIO-CANCEL NIO-S-CANCELLED = IF
                0 _HBUFS-X @ HBUF.PORT !
                HBUF-STATE-CANCELLED _HBUFS-X @ HBUF.STATE !
                HBUF-S-CANCELLED DUP _HBUFS-X @ HBUF.LAST-STATUS ! EXIT
            THEN
            HBUF-STATE-ERROR _HBUFS-X @ HBUF.STATE !
            HBUF-S-TRANSPORT DUP _HBUFS-X @ HBUF.LAST-STATUS ! EXIT
        THEN
        NIO-S-OK <> IF
            _HBUFS-PORT @ NIO-CANCEL NIO-S-CANCELLED = IF
                0 _HBUFS-X @ HBUF.PORT !
            THEN
            HBUF-STATE-ERROR _HBUFS-X @ HBUF.STATE !
            HBUF-S-TRANSPORT DUP _HBUFS-X @ HBUF.LAST-STATUS ! EXIT
        THEN
    THEN
    _HBUFS-REQ @ _HBUFS-X @ HBUF.REQUEST !
    HBUF-STATE-SENDING _HBUFS-X @ HBUF.STATE !
    HBUF-S-PENDING DUP _HBUFS-X @ HBUF.LAST-STATUS ! ;

VARIABLE _HBUFP-X
VARIABLE _HBUFP-PUMP
VARIABLE _HBUFP-REUSE-X

: _HBUF-PEER-REUSABLE?  ( exchange -- flag )
    DUP _HBUFP-REUSE-X !
    DUP HBUF.FLAGS @ HBUF-F-PERSISTENT AND 0= IF DROP 0 EXIT THEN
    DUP HBUF.REQUEST @ HREQ.FLAGS @ HREQ-F-CONNECTION-CLOSE AND IF DROP 0 EXIT THEN
    DUP HBUF.PORT @ NIO.OPEN-STATE @ NIO-OPEN-STATE-OPEN <> IF DROP 0 EXIT THEN
    DUP HBUF.PARSER HSTR.BODY-MODE @ HSTR-BODY-CLOSE = IF DROP 0 EXIT THEN
    HBUF.PARSER HSTR.VERSION @ 11 <> IF 0 EXIT THEN
    S" connection" _HBUFP-REUSE-X @ HBUF.PARSER HSTR-HEADER-COUNT
    DUP 1 > IF DROP 0 EXIT THEN
    0= IF -1 EXIT THEN
    S" connection" _HBUFP-REUSE-X @ HBUF.PARSER HSTR-HEADER IF
        S" close" HTTP-COMMA-TOKEN? 0=
    ELSE
        2DROP -1
    THEN ;

: _HBUF-CANCEL-PORT  ( exchange -- flag )
    DUP HBUF.PORT @ 0= IF DROP -1 EXIT THEN
    DUP HBUF.PORT @ NIO-CANCEL NIO-S-CANCELLED = IF
        DUP 0 SWAP HBUF.PORT ! DROP -1
    ELSE
        DROP 0
    THEN ;

: _HBUF-PUBLISH-CANCELLED  ( exchange -- status )
    DUP HBUF.PARSER HSTR-CANCEL
    DUP _HBUF-CANCEL-PORT IF
        DUP HBUF-STATE-CANCELLED SWAP HBUF.STATE !
        HBUF-S-CANCELLED DUP ROT HBUF.LAST-STATUS !
    ELSE
        DUP HBUF-STATE-ERROR SWAP HBUF.STATE !
        HBUF-S-TRANSPORT DUP ROT HBUF.LAST-STATUS !
    THEN ;

: _HBUF-FAIL  ( status exchange -- status )
    >R R@ _HBUF-CANCEL-PORT 0= IF DROP HBUF-S-TRANSPORT THEN
    DUP R@ HBUF.LAST-STATUS !
    HBUF-STATE-ERROR R@ HBUF.STATE !
    R> DROP ;

: _HBUF-PUBLISH-DONE  ( exchange -- status )
    DUP HBUF-STATE-DONE SWAP HBUF.STATE !
    HBUF-S-OK DUP ROT HBUF.LAST-STATUS ! ;

VARIABLE _HBUFC-X
VARIABLE _HBUFC-STATUS

: _HBUF-CLOSE-RESULT  ( nio-status exchange -- status )
    _HBUFC-X ! _HBUFC-STATUS !
    _HBUFC-STATUS @ NIO-S-PENDING = IF
        HBUF-STATE-CLOSING _HBUFC-X @ HBUF.STATE !
        HBUF-S-PENDING DUP _HBUFC-X @ HBUF.LAST-STATUS ! EXIT
    THEN
    _HBUFC-STATUS @ NIO-S-OK = IF
        0 _HBUFC-X @ HBUF.PORT !
        _HBUFC-X @ _HBUF-PUBLISH-DONE EXIT
    THEN
    _HBUFC-STATUS @ NIO-S-CANCELLED = IF
        0 _HBUFC-X @ HBUF.PORT !
        HBUF-STATE-CANCELLED _HBUFC-X @ HBUF.STATE !
        HBUF-S-CANCELLED DUP _HBUFC-X @ HBUF.LAST-STATUS ! EXIT
    THEN
    HBUF-S-TRANSPORT _HBUFC-X @ _HBUF-FAIL ;

: _HBUF-CLOSE-START  ( exchange -- status )
    DUP HBUF.PORT @ ?DUP IF
        NIO-CLOSE-START SWAP _HBUF-CLOSE-RESULT
    ELSE
        _HBUF-PUBLISH-DONE
    THEN ;

: _HBUF-CLOSE-POLL  ( exchange -- status )
    DUP HBUF.PORT @ ?DUP IF
        NIO-CLOSE-POLL SWAP _HBUF-CLOSE-RESULT
    ELSE
        HBUF-S-TRANSPORT SWAP _HBUF-FAIL
    THEN ;

: HBUF-POLL  ( exchange -- status )
    DUP _HBUFP-X ! HBUF.STATE @ HBUF-STATE-OPENING = IF
        _HBUFP-X @ HBUF.PORT @ NIO-OPEN-POLL
        DUP NIO-S-PENDING = IF DROP HBUF-S-PENDING EXIT THEN
        DUP NIO-S-OK = IF
            DROP HBUF-STATE-SENDING _HBUFP-X @ HBUF.STATE !
            HBUF-S-PENDING EXIT
        THEN
        NIO-S-CANCELLED = IF
            _HBUFP-X @ _HBUF-PUBLISH-CANCELLED EXIT
        THEN
        HBUF-S-TRANSPORT _HBUFP-X @ _HBUF-FAIL EXIT
    THEN
    _HBUFP-X @ HBUF.STATE @ HBUF-STATE-CLOSING = IF
        _HBUFP-X @ _HBUF-CLOSE-POLL EXIT
    THEN
    _HBUFP-X @ HBUF.STATE @ HBUF-STATE-SENDING = IF
        _HBUFP-X @ HBUF.PORT @ _HBUFP-X @ HBUF.REQUEST @ HREQ-SEND-STEP
        DUP _HBUFP-PUMP !
        DUP HREQ-PUMP-DONE = IF
            DROP HBUF-STATE-RECEIVING _HBUFP-X @ HBUF.STATE !
            HBUF-S-PENDING EXIT
        THEN
        DUP HREQ-PUMP-IDLE = SWAP HREQ-PUMP-PROGRESS = OR IF
            HBUF-S-PENDING EXIT
        THEN
        _HBUFP-PUMP @ HREQ-PUMP-CANCELLED = IF
            _HBUFP-X @ _HBUF-PUBLISH-CANCELLED EXIT
        THEN
        HBUF-S-TRANSPORT _HBUFP-X @ _HBUF-FAIL EXIT
    THEN
    _HBUFP-X @ HBUF.STATE @ HBUF-STATE-RECEIVING = IF
        _HBUFP-X @ HBUF.PARSER _HBUFP-X @ HBUF.PORT @
        _HBUFP-X @ HBUF.RECV HBUF-RECV-CAPACITY HSTR-PUMP
        DUP _HBUFP-PUMP !
        DUP HSTR-PUMP-IDLE = SWAP HSTR-PUMP-PROGRESS = OR IF
            HBUF-S-PENDING EXIT
        THEN
        _HBUFP-PUMP @ HSTR-PUMP-DONE = IF
            _HBUFP-X @ _HBUF-BODY-ENDED? 0= IF
                HBUF-S-PROTOCOL _HBUFP-X @ _HBUF-FAIL EXIT
            THEN
            _HBUFP-X @ _HBUF-PEER-REUSABLE? 0= IF
                _HBUFP-X @ _HBUF-CLOSE-START EXIT
            THEN
            _HBUFP-X @ _HBUF-PUBLISH-DONE EXIT
        THEN
        _HBUFP-PUMP @ HSTR-PUMP-CANCELLED = IF
            _HBUFP-X @ _HBUF-PUBLISH-CANCELLED EXIT
        THEN
        _HBUFP-PUMP @ HSTR-PUMP-PARSER-ERROR = IF
            HBUF-S-PROTOCOL _HBUFP-X @ _HBUF-FAIL EXIT
        THEN
        HBUF-S-TRANSPORT _HBUFP-X @ _HBUF-FAIL EXIT
    THEN
    _HBUFP-X @ HBUF.STATE @ HBUF-STATE-DONE = IF HBUF-S-OK EXIT THEN
    _HBUFP-X @ HBUF.STATE @ HBUF-STATE-CANCELLED = IF
        HBUF-S-CANCELLED EXIT
    THEN
    _HBUFP-X @ HBUF.STATE @ HBUF-STATE-ERROR = IF
        _HBUFP-X @ HBUF.LAST-STATUS @ EXIT
    THEN
    HBUF-S-INVALID ;

: HBUF-CANCEL  ( exchange -- status )
    _HBUF-PUBLISH-CANCELLED HBUF-S-CANCELLED = IF
        HBUF-S-OK
    ELSE
        HBUF-S-TRANSPORT
    THEN ;
