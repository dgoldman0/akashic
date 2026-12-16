\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  event.f - Provider-neutral agent events and their queue
\ =====================================================================

PROVIDED akashic-agent-event

REQUIRE ../../../interop/value.f

1  CONSTANT AEV-CONNECTED
2  CONSTANT AEV-DISCONNECTED
3  CONSTANT AEV-RUN-STARTED
4  CONSTANT AEV-TEXT-DELTA
5  CONSTANT AEV-MESSAGE-DONE
6  CONSTANT AEV-TOOL-CALL
7  CONSTANT AEV-TOOL-RESULT
8  CONSTANT AEV-APPROVAL
9  CONSTANT AEV-RUN-DONE
10 CONSTANT AEV-ERROR
11 CONSTANT AEV-CANCELLED
12 CONSTANT AEV-CONTEXT-ITEM

 0 CONSTANT _AEV-KIND
 8 CONSTANT _AEV-RUN-ID
16 CONSTANT _AEV-SEQUENCE
24 CONSTANT _AEV-FLAGS
32 CONSTANT _AEV-NAME
72 CONSTANT _AEV-DATA
112 CONSTANT _AEV-CALL-ID
152 CONSTANT AGENT-EVENT-SIZE

: AEV.KIND      ( event -- a ) _AEV-KIND + ;
: AEV.RUN-ID    ( event -- a ) _AEV-RUN-ID + ;
: AEV.SEQUENCE  ( event -- a ) _AEV-SEQUENCE + ;
: AEV.FLAGS     ( event -- a ) _AEV-FLAGS + ;
: AEV.NAME      ( event -- value ) _AEV-NAME + ;
: AEV.DATA      ( event -- value ) _AEV-DATA + ;
: AEV.CALL-ID   ( event -- value ) _AEV-CALL-ID + ;

: AEV-INIT  ( event -- ) AGENT-EVENT-SIZE 0 FILL ;

: AEV-FREE  ( event -- )
    DUP AEV.NAME CV-FREE
    DUP AEV.DATA CV-FREE
    DUP AEV.CALL-ID CV-FREE
    AEV-INIT ;

: AEV-MOVE  ( source destination -- )
    DUP AEV-FREE
    >R DUP R@ AGENT-EVENT-SIZE CMOVE
    AGENT-EVENT-SIZE 0 FILL
    R> DROP ;

\ The queue keeps its events in a ring that doubles as it fills, so only
\ memory bounds how many wait.  A post it cannot make room for is refused
\ with AEQ-S-NOMEM and counted in AEQ.DROPPED, which the runtime reads: the
\ run whose events were refused fails, and says why.
0 CONSTANT AEQ-S-OK
1 CONSTANT AEQ-S-NOMEM
2 CONSTANT AEQ-S-INVALID    \ no queue to post to

 0 CONSTANT _AEQ-HEAD
 8 CONSTANT _AEQ-TAIL
16 CONSTANT _AEQ-COUNT
24 CONSTANT _AEQ-DROPPED
32 CONSTANT _AEQ-RING          \ the ring's events, or 0
40 CONSTANT _AEQ-CAP           \ how many the ring has room for
48 CONSTANT AEQ-SIZE

: AEQ.HEAD     ( queue -- a ) _AEQ-HEAD + ;
: AEQ.TAIL     ( queue -- a ) _AEQ-TAIL + ;
: AEQ.COUNT    ( queue -- a ) _AEQ-COUNT + ;
: AEQ.DROPPED  ( queue -- a ) _AEQ-DROPPED + ;
: AEQ.RING     ( queue -- a ) _AEQ-RING + ;
: AEQ.CAP      ( queue -- a ) _AEQ-CAP + ;

: AEQ-NEW  ( -- queue ior )
    AEQ-SIZE ALLOCATE
    DUP IF EXIT THEN
    DROP DUP AEQ-SIZE 0 FILL 0 ;

: AEQ-NTH  ( index queue -- event )
    AEQ.RING @ SWAP AGENT-EVENT-SIZE * + ;

VARIABLE _AEQF-Q

: AEQ-FREE  ( queue -- )
    DUP 0= IF DROP EXIT THEN
    DUP _AEQF-Q !
    _AEQF-Q @ AEQ.CAP @ 0 ?DO I _AEQF-Q @ AEQ-NTH AEV-FREE LOOP
    _AEQF-Q @ AEQ.RING @ ?DUP IF FREE THEN
    FREE ;

VARIABLE _AEQG-Q
VARIABLE _AEQG-CAP
VARIABLE _AEQG-NEW

\ A ring of twice the room, 16 events at least, holding the waiting events
\ in order from its start; AEQ-S-NOMEM leaves the queue as it was.
: _AEQ-GROW  ( queue -- status )
    _AEQG-Q ! _AEQG-Q @ AEQ.CAP @ 2* 16 MAX _AEQG-CAP !
    _AEQG-CAP @ AGENT-EVENT-SIZE * ALLOCATE IF DROP AEQ-S-NOMEM EXIT THEN
    _AEQG-NEW !
    _AEQG-NEW @ _AEQG-CAP @ AGENT-EVENT-SIZE * 0 FILL
    _AEQG-Q @ AEQ.COUNT @ 0 ?DO
        _AEQG-Q @ AEQ.TAIL @ I + _AEQG-Q @ AEQ.CAP @ MOD _AEQG-Q @ AEQ-NTH
        _AEQG-NEW @ I AGENT-EVENT-SIZE * + AGENT-EVENT-SIZE CMOVE
    LOOP
    _AEQG-Q @ AEQ.RING @ ?DUP IF FREE THEN
    _AEQG-NEW @ _AEQG-Q @ AEQ.RING !
    _AEQG-CAP @ _AEQG-Q @ AEQ.CAP !
    0 _AEQG-Q @ AEQ.TAIL !
    _AEQG-Q @ AEQ.COUNT @ _AEQG-Q @ AEQ.HEAD !
    AEQ-S-OK ;

VARIABLE _AEQP-EVENT
VARIABLE _AEQP-QUEUE

: AEQ-POST  ( event queue -- status )
    _AEQP-QUEUE ! _AEQP-EVENT !
    _AEQP-QUEUE @ 0= IF AEQ-S-INVALID EXIT THEN
    _AEQP-QUEUE @ AEQ.COUNT @ _AEQP-QUEUE @ AEQ.CAP @ >= IF
        _AEQP-QUEUE @ _AEQ-GROW IF
            1 _AEQP-QUEUE @ AEQ.DROPPED +! AEQ-S-NOMEM EXIT
        THEN
    THEN
    _AEQP-EVENT @
    _AEQP-QUEUE @ AEQ.HEAD @ _AEQP-QUEUE @ AEQ-NTH AEV-MOVE
    _AEQP-QUEUE @ AEQ.HEAD @ 1+ _AEQP-QUEUE @ AEQ.CAP @ MOD
    _AEQP-QUEUE @ AEQ.HEAD !
    1 _AEQP-QUEUE @ AEQ.COUNT +!
    AEQ-S-OK ;

VARIABLE _AEQO-DEST
VARIABLE _AEQO-QUEUE

: AEQ-POP  ( destination queue -- flag )
    _AEQO-QUEUE ! _AEQO-DEST !
    _AEQO-QUEUE @ AEQ.COUNT @ 0= IF 0 EXIT THEN
    _AEQO-QUEUE @ AEQ.TAIL @ _AEQO-QUEUE @ AEQ-NTH
    _AEQO-DEST @ AEV-MOVE
    _AEQO-QUEUE @ AEQ.TAIL @ 1+ _AEQO-QUEUE @ AEQ.CAP @ MOD
    _AEQO-QUEUE @ AEQ.TAIL !
    -1 _AEQO-QUEUE @ AEQ.COUNT +!
    -1 ;
