\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  messages.f - Native Anthropic Messages Agent provider
\ =====================================================================
\  The provider is a cooperative state machine over net/io-port.  It
\  performs no host bridging and imports no Desk, TUI, emulator or Python
\  code.  Each request is POST /v1/messages with stream true; the reply
\  arrives as server-sent events, which the event codec reads.
\
\  A run keeps its own messages: the user's turn, each assistant message
\  as it was received, and each user message of tool results it sent.
\  Every request sends the turn's history and then those messages, so the
\  conversation only ever grows at its end.  An assistant message is
\  rebuilt from its stream block by block: each block's text as the
\  content_block_start event gave it, with the text, thinking, signature
\  or input its deltas brought written into it, still escaped as the API
\  sent it.  Thinking blocks go back exactly so.  When the run ends, its
\  messages enter the model context as one provider item, which later
\  turns send back unchanged (request-codec.f).
\
\  Every request of a run offers the tools of the turn's gateway
\  (ATURN.TOOL-GATEWAY), continuations after tool results included, and
\  each call's capability is found in that gateway; a turn without one is
\  offered no tools.  A response that stops for tool use may hold several
\  tool_use blocks.  The provider hands the runtime one call at a time,
\  makes the result of any call it cannot run an error result of its own,
\  and sends every result in one user message once the last is in.  A
\  refusal, an error event, a reply cut off by its limit, or a response
\  the stream does not finish fails the run, and the runtime drops the run
\  from the context.
\
\  With server-side fallback (config.f), a response can hold fallback
\  blocks, each where one model gave way to another.  Before the last of
\  them only text and fallback blocks are kept, as the API asks; the
\  thinking and tool calls of a model that declined are dropped.
\ =====================================================================

PROVIDED akashic-ant-messages

REQUIRE config.f
REQUIRE request-codec.f
REQUIRE event-codec.f
REQUIRE ../../provider.f
REQUIRE ../../tool-gateway.f
REQUIRE ../../tool-wire.f
REQUIRE ../../../../../interop/request-bus.f
REQUIRE ../../../../../interop/codecs/capability-json.f
REQUIRE ../../../../../net/http-request.f
REQUIRE ../../../../../net/http-stream.f
REQUIRE ../../../../../net/sse.f

: ANTHROPIC-PROVIDER-ID$  ( -- addr len ) S" org.akashic.agent.anthropic" ;

0 CONSTANT ANTR-STATE-OFFLINE
1 CONSTANT ANTR-STATE-IDLE
2 CONSTANT ANTR-STATE-SENDING
3 CONSTANT ANTR-STATE-RECEIVING
4 CONSTANT ANTR-STATE-WAITING-TOOL
5 CONSTANT ANTR-STATE-ERROR
6 CONSTANT ANTR-STATE-OPENING
7 CONSTANT ANTR-STATE-CLOSING

0 CONSTANT _ANTR-CLOSE-NONE
1 CONSTANT _ANTR-CLOSE-RESPONSE
2 CONSTANT _ANTR-CLOSE-SEND-RETRY

0 CONSTANT ANTR-S-OK
1 CONSTANT ANTR-S-INVALID
2 CONSTANT ANTR-S-NOMEM
3 CONSTANT ANTR-S-AUTH
4 CONSTANT ANTR-S-TRANSPORT
5 CONSTANT ANTR-S-PROTOCOL
6 CONSTANT ANTR-S-CAPACITY
7 CONSTANT ANTR-S-TOOL
8 CONSTANT ANTR-S-BUSY
9 CONSTANT ANTR-S-MODEL     \ the turn names a model the provider cannot run

\ Only memory bounds a turn's history, its run's messages, the response
\ being assembled, the request body, an HTTP error's body and a tool's
\ output, the capability JSON that goes to the model as a result's text;
\ each grows to what it holds.
1024  CONSTANT ANTR-WIRE-FIRST     \ the head buffer's first size; it doubles
4096  CONSTANT ANTR-RECV-CAPACITY
128   CONSTANT ANTR-CALL-ID-CAPACITY

\ =====================================================================
\  Growable buffers
\ =====================================================================
\  A buffer record is three cells: its address, its capacity, and the
\  bytes in use.  It starts empty with no memory.

24 CONSTANT ANTG-SIZE

: ANTG.A    ( gbuf -- a ) ;
: ANTG.CAP  ( gbuf -- a ) 8 + ;
: ANTG.U    ( gbuf -- a ) 16 + ;

: ANTG  ( gbuf -- addr len ) DUP ANTG.A @ SWAP ANTG.U @ ;

\ Zeroes and frees the buffer's memory, and leaves it empty.
: ANTG-FREE  ( gbuf -- )
    DUP ANTG.A @ ?DUP IF
        DUP 2 PICK ANTG.CAP @ 0 FILL FREE
    THEN
    ANTG-SIZE 0 FILL ;

: ANTG-CLEAR  ( gbuf -- ) 0 SWAP ANTG.U ! ;

VARIABLE _ANTGR-G
VARIABLE _ANTGR-NEED
VARIABLE _ANTGR-NEW

\ Room for NEED more bytes: the buffer grows to at least twice its size,
\ keeping what it holds.  ANTR-S-NOMEM leaves it as it was.
: ANTG-RESERVE  ( need gbuf -- status )
    _ANTGR-G ! _ANTGR-G @ ANTG.U @ + _ANTGR-NEED !
    _ANTGR-NEED @ _ANTGR-G @ ANTG.CAP @ > 0= IF ANTR-S-OK EXIT THEN
    _ANTGR-G @ ANTG.CAP @ 2* 256 MAX _ANTGR-NEED @ MAX _ANTGR-NEED !
    _ANTGR-NEED @ ALLOCATE IF DROP ANTR-S-NOMEM EXIT THEN _ANTGR-NEW !
    _ANTGR-NEW @ _ANTGR-NEED @ 0 FILL
    _ANTGR-G @ ANTG.A @ ?DUP IF
        _ANTGR-NEW @ _ANTGR-G @ ANTG.U @ MOVE
        _ANTGR-G @ ANTG.A @ _ANTGR-G @ ANTG.CAP @ 0 FILL
        _ANTGR-G @ ANTG.A @ FREE
    THEN
    _ANTGR-NEW @ _ANTGR-G @ ANTG.A !
    _ANTGR-NEED @ _ANTGR-G @ ANTG.CAP !
    ANTR-S-OK ;

VARIABLE _ANTGA-A
VARIABLE _ANTGA-U
VARIABLE _ANTGA-G

: ANTG-APPEND  ( addr len gbuf -- status )
    _ANTGA-G ! _ANTGA-U ! _ANTGA-A !
    _ANTGA-U @ 0= IF ANTR-S-OK EXIT THEN
    _ANTGA-U @ _ANTGA-G @ ANTG-RESERVE ?DUP IF EXIT THEN
    _ANTGA-A @ _ANTGA-G @ ANTG.A @ _ANTGA-G @ ANTG.U @ + _ANTGA-U @ CMOVE
    _ANTGA-U @ _ANTGA-G @ ANTG.U +!
    ANTR-S-OK ;

CREATE _ANTG-CHAR 1 ALLOT

: ANTG-CHAR  ( c gbuf -- status ) SWAP _ANTG-CHAR C! _ANTG-CHAR 1 ROT ANTG-APPEND ;

\ Makes the buffer an empty JSON array.
: ANTG-ARRAY-EMPTY  ( gbuf -- status )
    DUP ANTG-CLEAR S" []" ROT ANTG-APPEND ;

VARIABLE _ANTGE-A
VARIABLE _ANTGE-U
VARIABLE _ANTGE-G

\ Appends the JSON value ITEM to the JSON array the buffer holds.
: ANTG-ARRAY+  ( item-a item-u gbuf -- status )
    _ANTGE-G ! _ANTGE-U ! _ANTGE-A !
    _ANTGE-G @ ANTG.U @ 2 < IF ANTR-S-INVALID EXIT THEN
    _ANTGE-U @ 1+ _ANTGE-G @ ANTG-RESERVE ?DUP IF EXIT THEN
    -1 _ANTGE-G @ ANTG.U +!
    _ANTGE-G @ ANTG.U @ 1 > IF 44 _ANTGE-G @ ANTG-CHAR DROP THEN
    _ANTGE-A @ _ANTGE-U @ _ANTGE-G @ ANTG-APPEND DROP
    93 _ANTGE-G @ ANTG-CHAR DROP
    ANTR-S-OK ;

\ Swaps two buffers' memory.
: ANTG-SWAP  ( gbuf-a gbuf-b -- )
    ANTG-SIZE 0 DO
        OVER I + @ OVER I + @ 3 PICK I + ! OVER I + !
    8 +LOOP 2DROP ;

VARIABLE _ANTGK-G

\ Appends "KEY": to the buffer, for a key that needs no escaping.
: ANTG-KEY  ( key-a key-u gbuf -- status )
    _ANTGK-G ! 34 _ANTGK-G @ ANTG-CHAR >R
    _ANTGK-G @ ANTG-APPEND R> OR
    34 _ANTGK-G @ ANTG-CHAR OR
    58 _ANTGK-G @ ANTG-CHAR OR ;

\ =====================================================================
\  Provider and session records
\ =====================================================================

  0 CONSTANT _ANTR-C-PROVIDER
  8 CONSTANT _ANTR-C-PORT
 16 CONSTANT _ANTR-C-STATE
 24 CONSTANT _ANTR-C-SESSION
 32 CONSTANT _ANTR-C-QUEUE
 40 CONSTANT _ANTR-C-LAST-STATUS
 48 CONSTANT _ANTR-C-CLOSE-ACTION
 56 CONSTANT _ANTR-C-DESIGNATE-XT   \ ( designation config context -- status )
 64 CONSTANT _ANTR-C-DESIGNATE-CONTEXT
 72 CONSTANT _ANTR-C-CONFIG
_ANTR-C-CONFIG ANTHROPIC-CONFIG-SIZE + CONSTANT _ANTR-C-EVENT
_ANTR-C-EVENT AGENT-EVENT-SIZE + CONSTANT ANTHROPIC-PROVIDER-CONTEXT-SIZE

: ANTR-C.PROVIDER     ( context -- a ) _ANTR-C-PROVIDER + ;
: ANTR-C.PORT         ( context -- a ) _ANTR-C-PORT + ;
: ANTR-C.STATE        ( context -- a ) _ANTR-C-STATE + ;
: ANTR-C.SESSION      ( context -- a ) _ANTR-C-SESSION + ;
: ANTR-C.QUEUE        ( context -- a ) _ANTR-C-QUEUE + ;
: ANTR-C.LAST-STATUS  ( context -- a ) _ANTR-C-LAST-STATUS + ;
: ANTR-C.CLOSE-ACTION ( context -- a ) _ANTR-C-CLOSE-ACTION + ;
: ANTR-C.DESIGNATE-XT ( context -- a ) _ANTR-C-DESIGNATE-XT + ;
: ANTR-C.DESIGNATE-CONTEXT ( context -- a ) _ANTR-C-DESIGNATE-CONTEXT + ;
: ANTR-C.CONFIG       ( context -- config ) _ANTR-C-CONFIG + ;
: ANTR-C.EVENT        ( context -- event ) _ANTR-C-EVENT + ;

  0 CONSTANT _ANTR-S-CONTEXT
  8 CONSTANT _ANTR-S-QUEUE
 16 CONSTANT _ANTR-S-RUN-ID
 24 CONSTANT _ANTR-S-SEQUENCE
 32 CONSTANT _ANTR-S-RUN-STARTED
 40 CONSTANT _ANTR-S-STREAM-DONE    \ message_stop arrived
 48 CONSTANT _ANTR-S-STOP           \ the ANTEV-STOP- the response gave
 56 CONSTANT _ANTR-S-HTTP-CODE
 64 CONSTANT _ANTR-S-HTTP-OK
 72 CONSTANT _ANTR-S-ERROR-POSTED
 80 CONSTANT _ANTR-S-THREAD-ID
 88 CONSTANT _ANTR-S-SEND-RETRIED
 96 CONSTANT _ANTR-S-CONFIG         \ the configuration its requests use
104 CONSTANT _ANTR-S-MAX-TOKENS
112 CONSTANT _ANTR-S-GATEWAY        \ the turn's tool gateway, or 0
120 CONSTANT _ANTR-S-BLOCK-OPEN     \ the open block's index, or -1
128 CONSTANT _ANTR-S-BLOCK-TYPE
136 CONSTANT _ANTR-S-CALLS-N        \ the response's tool_use blocks
144 CONSTANT _ANTR-S-CALL-I         \ the one at hand
152 CONSTANT _ANTR-S-TOOL-PENDING
160 CONSTANT _ANTR-S-RESULT-READY
168 CONSTANT _ANTR-S-CAP
176 CONSTANT _ANTR-S-CALL-U
184 CONSTANT _ANTR-S-TOOL-OUTPUT-U
192 CONSTANT _ANTR-S-WIRE           \ the request's head
_ANTR-S-WIRE ANTG-SIZE + CONSTANT _ANTR-S-BODY      \ its body, lent to it
_ANTR-S-BODY ANTG-SIZE + CONSTANT _ANTR-S-INPUT     \ the turn's history
_ANTR-S-INPUT ANTG-SIZE + CONSTANT _ANTR-S-RUN      \ the run's messages
_ANTR-S-RUN ANTG-SIZE + CONSTANT _ANTR-S-CONTENT    \ the response's blocks
_ANTR-S-CONTENT ANTG-SIZE + CONSTANT _ANTR-S-START  \ the open block's start
_ANTR-S-START ANTG-SIZE + CONSTANT _ANTR-S-ACC      \ its text, thinking or input
_ANTR-S-ACC ANTG-SIZE + CONSTANT _ANTR-S-SIG        \ its signature
_ANTR-S-SIG ANTG-SIZE + CONSTANT _ANTR-S-RESULTS    \ this round's tool results
_ANTR-S-RESULTS ANTG-SIZE + CONSTANT _ANTR-S-TMP    \ scratch
_ANTR-S-TMP ANTG-SIZE + CONSTANT _ANTR-S-REFUSAL    \ a refusal's account
_ANTR-S-REFUSAL ANTG-SIZE + CONSTANT _ANTR-S-PENDING \ text not yet shown
_ANTR-S-PENDING ANTG-SIZE + CONSTANT _ANTR-S-ERROR-BODY \ an HTTP error's body
_ANTR-S-ERROR-BODY ANTG-SIZE + CONSTANT _ANTR-S-REQUEST
_ANTR-S-REQUEST HTTP-REQUEST-SIZE + CONSTANT _ANTR-S-HTTP
_ANTR-S-HTTP HSTR-PARSER-SIZE + CONSTANT _ANTR-S-SSE
_ANTR-S-SSE SSE-PARSER-SIZE + CONSTANT _ANTR-S-EVENT
_ANTR-S-EVENT ANTHROPIC-EVENT-SIZE + CONSTANT _ANTR-S-ARGS
_ANTR-S-ARGS CV-SIZE + CONSTANT _ANTR-S-TOOL-OUTPUT   \ its address and room
_ANTR-S-TOOL-OUTPUT 16 + CONSTANT _ANTR-S-RECV
_ANTR-S-RECV ANTR-RECV-CAPACITY + CONSTANT _ANTR-S-CALL-ID
_ANTR-S-CALL-ID ANTR-CALL-ID-CAPACITY + CONSTANT ANTHROPIC-SESSION-SIZE

: ANTR-S.CONTEXT       ( session -- a ) _ANTR-S-CONTEXT + ;
: ANTR-S.QUEUE         ( session -- a ) _ANTR-S-QUEUE + ;
: ANTR-S.RUN-ID        ( session -- a ) _ANTR-S-RUN-ID + ;
: ANTR-S.SEQUENCE      ( session -- a ) _ANTR-S-SEQUENCE + ;
: ANTR-S.RUN-STARTED   ( session -- a ) _ANTR-S-RUN-STARTED + ;
: ANTR-S.STREAM-DONE   ( session -- a ) _ANTR-S-STREAM-DONE + ;
: ANTR-S.STOP          ( session -- a ) _ANTR-S-STOP + ;
: ANTR-S.HTTP-CODE     ( session -- a ) _ANTR-S-HTTP-CODE + ;
: ANTR-S.HTTP-OK       ( session -- a ) _ANTR-S-HTTP-OK + ;
: ANTR-S.ERROR-POSTED  ( session -- a ) _ANTR-S-ERROR-POSTED + ;
: ANTR-S.THREAD-ID     ( session -- a ) _ANTR-S-THREAD-ID + ;
: ANTR-S.SEND-RETRIED  ( session -- a ) _ANTR-S-SEND-RETRIED + ;
: ANTR-S.CONFIG        ( session -- a ) _ANTR-S-CONFIG + ;
: ANTR-S.MAX-TOKENS    ( session -- a ) _ANTR-S-MAX-TOKENS + ;
: ANTR-S.BLOCK-OPEN    ( session -- a ) _ANTR-S-BLOCK-OPEN + ;
: ANTR-S.BLOCK-TYPE    ( session -- a ) _ANTR-S-BLOCK-TYPE + ;
: ANTR-S.CALLS-N       ( session -- a ) _ANTR-S-CALLS-N + ;
: ANTR-S.CALL-I        ( session -- a ) _ANTR-S-CALL-I + ;
: ANTR-S.TOOL-PENDING  ( session -- a ) _ANTR-S-TOOL-PENDING + ;
: ANTR-S.RESULT-READY  ( session -- a ) _ANTR-S-RESULT-READY + ;
: ANTR-S.CAP           ( session -- a ) _ANTR-S-CAP + ;
: ANTR-S.CALL-U        ( session -- a ) _ANTR-S-CALL-U + ;
: ANTR-S.TOOL-OUTPUT-U ( session -- a ) _ANTR-S-TOOL-OUTPUT-U + ;
: ANTR-S.GATEWAY       ( session -- a ) _ANTR-S-GATEWAY + ;
: ANTR-S.WIRE          ( session -- gbuf ) _ANTR-S-WIRE + ;
: ANTR-S.BODY          ( session -- gbuf ) _ANTR-S-BODY + ;
: ANTR-S.INPUT         ( session -- gbuf ) _ANTR-S-INPUT + ;
: ANTR-S.RUN           ( session -- gbuf ) _ANTR-S-RUN + ;
: ANTR-S.CONTENT       ( session -- gbuf ) _ANTR-S-CONTENT + ;
: ANTR-S.START         ( session -- gbuf ) _ANTR-S-START + ;
: ANTR-S.ACC           ( session -- gbuf ) _ANTR-S-ACC + ;
: ANTR-S.SIG           ( session -- gbuf ) _ANTR-S-SIG + ;
: ANTR-S.RESULTS       ( session -- gbuf ) _ANTR-S-RESULTS + ;
: ANTR-S.TMP           ( session -- gbuf ) _ANTR-S-TMP + ;
: ANTR-S.REFUSAL       ( session -- gbuf ) _ANTR-S-REFUSAL + ;
: ANTR-S.PENDING       ( session -- gbuf ) _ANTR-S-PENDING + ;
: ANTR-S.REQUEST       ( session -- request ) _ANTR-S-REQUEST + ;
: ANTR-S.HTTP          ( session -- parser ) _ANTR-S-HTTP + ;
: ANTR-S.SSE           ( session -- parser ) _ANTR-S-SSE + ;
: ANTR-S.EVENT         ( session -- event ) _ANTR-S-EVENT + ;
: ANTR-S.ARGS          ( session -- value ) _ANTR-S-ARGS + ;
: ANTR-S.TOOL-OUTPUT   ( session -- buffer ) _ANTR-S-TOOL-OUTPUT + @ ;
: ANTR-S.TOOL-OUT      ( session -- cell ) _ANTR-S-TOOL-OUTPUT + ;

\ Gives back the tool output's buffer, wiped.
: _ANTR-TOOL-OUT-FREE  ( session -- )
    ANTR-S.TOOL-OUT DUP @ ?DUP IF OVER CELL+ @ 0 FILL DUP @ FREE THEN
    0 OVER ! 0 SWAP CELL+ ! ;

\ Room for NEED bytes of tool output, what it held not kept.
: _ANTR-TOOL-ROOM  ( need session -- status )
    ANTR-S.TOOL-OUT >R
    DUP R@ CELL+ @ > 0= IF DROP R> DROP ANTR-S-OK EXIT THEN
    DUP ALLOCATE IF 2DROP R> DROP ANTR-S-NOMEM EXIT THEN
    R@ @ ?DUP IF DUP R@ CELL+ @ 0 FILL FREE THEN
    R@ ! R> CELL+ ! ANTR-S-OK ;
: ANTR-S.RECV          ( session -- buffer ) _ANTR-S-RECV + ;
: ANTR-S.ERROR-BODY    ( session -- gbuf ) _ANTR-S-ERROR-BODY + ;
: ANTR-S.CALL-ID       ( session -- buffer ) _ANTR-S-CALL-ID + ;

\ The configuration SESSION's requests use.
: ANTR-SESSION-CONFIG  ( session -- config ) ANTR-S.CONFIG @ ;

\ The run's messages so far, and the turn's history, as JSON arrays.
: ANTR-SESSION-RUN  ( session -- addr len ) ANTR-S.RUN ANTG ;
: ANTR-SESSION-INPUT  ( session -- addr len ) ANTR-S.INPUT ANTG ;

DEFER _ANTR-HTTP-HEADERS
DEFER _ANTR-HTTP-BODY
DEFER _ANTR-SSE-EVENT
DEFER _ANTR-CLOSE-RESULT

: _ANTR-SESSION-BUFFERS-FREE  ( session -- )
    DUP ANTR-S.WIRE ANTG-FREE
    DUP ANTR-S.BODY ANTG-FREE
    DUP ANTR-S.INPUT ANTG-FREE
    DUP ANTR-S.RUN ANTG-FREE
    DUP ANTR-S.CONTENT ANTG-FREE
    DUP ANTR-S.START ANTG-FREE
    DUP ANTR-S.ACC ANTG-FREE
    DUP ANTR-S.SIG ANTG-FREE
    DUP ANTR-S.RESULTS ANTG-FREE
    DUP ANTR-S.TMP ANTG-FREE
    DUP ANTR-S.PENDING ANTG-FREE
    DUP ANTR-S.ERROR-BODY ANTG-FREE
    DUP _ANTR-TOOL-OUT-FREE
    ANTR-S.REFUSAL ANTG-FREE ;

\ Doubles the head buffer, and starts the request over in it.
: _ANTR-WIRE-GROW  ( session -- status )
    >R R@ ANTR-S.WIRE ANTG.CAP @ 1+ R@ ANTR-S.WIRE ANTG-RESERVE
    ?DUP IF R> DROP EXIT THEN
    R@ ANTR-S.WIRE ANTG.A @ R@ ANTR-S.WIRE ANTG.CAP @
    R> ANTR-S.REQUEST HREQ-INIT IF ANTR-S-NOMEM ELSE ANTR-S-OK THEN ;

VARIABLE _ANTRN-S

: _ANTR-SESSION-NEW  ( context queue run-id -- session status )
    >R >R >R
    ANTHROPIC-SESSION-SIZE ALLOCATE
    DUP IF R> DROP R> DROP R> DROP 2DROP 0 ANTR-S-NOMEM EXIT THEN
    DROP DUP _ANTRN-S ! ANTHROPIC-SESSION-SIZE 0 FILL
    R> _ANTRN-S @ ANTR-S.CONTEXT !
    _ANTRN-S @ ANTR-S.CONTEXT @ ANTR-C.CONFIG _ANTRN-S @ ANTR-S.CONFIG !
    R> _ANTRN-S @ ANTR-S.QUEUE !
    R> _ANTRN-S @ ANTR-S.RUN-ID !
    1 _ANTRN-S @ ANTR-S.SEQUENCE !
    -1 _ANTRN-S @ ANTR-S.BLOCK-OPEN !
    ANTR-WIRE-FIRST _ANTRN-S @ ANTR-S.WIRE ANTG-RESERVE
    _ANTRN-S @ ANTR-S.CONTENT ANTG-ARRAY-EMPTY OR
    _ANTRN-S @ ANTR-S.RESULTS ANTG-ARRAY-EMPTY OR IF
        _ANTRN-S @ _ANTR-SESSION-BUFFERS-FREE
        _ANTRN-S @ FREE 0 ANTR-S-NOMEM EXIT
    THEN
    _ANTRN-S @ ANTR-S.WIRE ANTG.A @ _ANTRN-S @ ANTR-S.WIRE ANTG.CAP @
    _ANTRN-S @ ANTR-S.REQUEST HREQ-INIT IF
        _ANTRN-S @ _ANTR-SESSION-BUFFERS-FREE
        _ANTRN-S @ FREE 0 ANTR-S-NOMEM EXIT
    THEN
    _ANTRN-S @ ANTR-S.HTTP HSTR-INIT
    ['] _ANTR-HTTP-HEADERS _ANTRN-S @ ANTR-S.HTTP HSTR-ON-HEADERS!
    ['] _ANTR-HTTP-BODY _ANTRN-S @ ANTR-S.HTTP HSTR-ON-BODY!
    _ANTRN-S @ _ANTRN-S @ ANTR-S.HTTP HSTR-CONTEXT!
    _ANTRN-S @ ANTR-S.SSE SSE-INIT
    ['] _ANTR-SSE-EVENT _ANTRN-S @ _ANTRN-S @ ANTR-S.SSE SSE-ON-EVENT!
    _ANTRN-S @ ANTR-S.EVENT ANTEV-INIT
    _ANTRN-S @ ANTR-S.ARGS CV-INIT
    _ANTRN-S @ ANTR-S-OK ;

: _ANTR-SESSION-FREE  ( session -- )
    ?DUP IF
        DUP ANTR-S.CONFIG @ OVER ANTR-S.CONTEXT @ ANTR-C.CONFIG <> IF
            DUP ANTR-S.CONFIG @ DUP ANTC-FREE DUP ANTHROPIC-CONFIG-SIZE 0 FILL FREE
        THEN
        DUP ANTR-S.SSE SSE-RELEASE
        DUP _ANTR-SESSION-BUFFERS-FREE
        DUP ANTR-S.ARGS CV-FREE
        DUP ANTHROPIC-SESSION-SIZE 0 FILL
        FREE
    THEN ;

\ =====================================================================
\  Agent events
\ =====================================================================

VARIABLE _ANTRE-KIND
VARIABLE _ANTRE-NA
VARIABLE _ANTRE-NU
VARIABLE _ANTRE-DA
VARIABLE _ANTRE-DU
VARIABLE _ANTRE-C

: _ANTR-EVENT-BEGIN  ( kind context -- event )
    _ANTRE-C ! _ANTRE-KIND !
    _ANTRE-C @ ANTR-C.EVENT DUP AEV-FREE
    _ANTRE-KIND @ OVER AEV.KIND !
    _ANTRE-C @ ANTR-C.SESSION @ DUP IF
        DUP ANTR-S.RUN-ID @ 2 PICK AEV.RUN-ID !
        DUP ANTR-S.SEQUENCE @ 2 PICK AEV.SEQUENCE !
        1 SWAP ANTR-S.SEQUENCE +!
    ELSE
        DROP
    THEN ;

: _ANTR-EMIT-STRING  ( kind name-a name-u data-a data-u context -- status )
    _ANTRE-C ! _ANTRE-DU ! _ANTRE-DA ! _ANTRE-NU ! _ANTRE-NA !
    _ANTRE-KIND !
    _ANTRE-KIND @ _ANTRE-C @ _ANTR-EVENT-BEGIN
    _ANTRE-NU @ IF
        _ANTRE-NA @ _ANTRE-NU @ 2 PICK AEV.NAME CV-STRING! IF
            AEV-FREE ANTR-S-NOMEM EXIT
        THEN
    THEN
    _ANTRE-DU @ IF
        _ANTRE-DA @ _ANTRE-DU @ 2 PICK AEV.DATA CV-STRING! IF
            AEV-FREE ANTR-S-NOMEM EXIT
        THEN
    THEN
    _ANTRE-C @ ANTR-C.QUEUE @ AEQ-POST ;

VARIABLE _ANTRT-S
VARIABLE _ANTRT-CAP

: _ANTR-EMIT-TOOL  ( cap session -- status )
    _ANTRT-S ! _ANTRT-CAP !
    _ANTRT-S @ ANTR-S.CONTEXT @ _ANTRE-C !
    AEV-TOOL-CALL _ANTRE-C @ _ANTR-EVENT-BEGIN
    _ANTRT-CAP @ CAP-ID 2 PICK AEV.NAME CV-STRING! IF
        AEV-FREE ANTR-S-NOMEM EXIT
    THEN
    _ANTRT-S @ ANTR-S.ARGS OVER AEV.DATA CV-COPY IF
        AEV-FREE ANTR-S-NOMEM EXIT
    THEN
    _ANTRT-S @ ANTR-S.CALL-ID _ANTRT-S @ ANTR-S.CALL-U @
    2 PICK AEV.CALL-ID CV-STRING! IF
        AEV-FREE ANTR-S-NOMEM EXIT
    THEN
    _ANTRE-C @ ANTR-C.QUEUE @ AEQ-POST ;

: _ANTR-ENSURE-RUN-STARTED  ( session -- status )
    DUP ANTR-S.RUN-STARTED @ IF DROP ANTR-S-OK EXIT THEN
    -1 OVER ANTR-S.RUN-STARTED !
    ANTR-S.CONTEXT @ >R
    AEV-RUN-STARTED 0 0 0 0 R> _ANTR-EMIT-STRING ;

VARIABLE _ANTRERR-A
VARIABLE _ANTRERR-U
VARIABLE _ANTRERR-C

: _ANTR-MARK-ERROR  ( message-a message-u context -- status )
    _ANTRERR-C ! _ANTRERR-U ! _ANTRERR-A !
    ANTR-STATE-ERROR _ANTRERR-C @ ANTR-C.STATE !
    _ANTRERR-C @ ANTR-C.SESSION @ ?DUP IF
        DUP ANTR-S.ERROR-POSTED @ IF DROP ANTR-S-PROTOCOL EXIT THEN
        -1 SWAP ANTR-S.ERROR-POSTED !
    THEN
    AEV-ERROR 0 0 _ANTRERR-A @ _ANTRERR-U @
    _ANTRERR-C @ _ANTR-EMIT-STRING DROP
    ANTR-S-PROTOCOL ;

\ =====================================================================
\  Error accounts
\ =====================================================================
\  An account is written into the session's scratch buffer: the API's
\  error type and message, or a refusal's category and explanation.

VARIABLE _ANTRA-S

: _ANTRA+  ( addr len -- ) _ANTRA-S @ ANTR-S.TMP ANTG-APPEND DROP ;

\ An escaped JSON string body, unescaped onto the account.
: _ANTRA-BODY+  ( body-a body-u -- )
    DUP 0= IF 2DROP EXIT THEN
    DUP _ANTRA-S @ ANTR-S.TMP ANTG-RESERVE IF 2DROP EXIT THEN
    _ANTRA-S @ ANTR-S.TMP DUP ANTG.A @ SWAP ANTG.U @ +
    OVER JSON-UNESCAPE-CHECKED IF DROP EXIT THEN
    _ANTRA-S @ ANTR-S.TMP ANTG.U +! ;

: _ANTRA-BEGIN  ( session -- ) DUP _ANTRA-S ! ANTR-S.TMP ANTG-CLEAR ;

: _ANTRA  ( -- addr len ) _ANTRA-S @ ANTR-S.TMP ANTG ;

\ "Anthropic TYPE: MESSAGE", from an error's escaped type and message.
: _ANTRA-ERROR  ( type-a type-u message-a message-u session -- addr len )
    _ANTRA-BEGIN 2SWAP
    S" Anthropic " _ANTRA+
    DUP IF _ANTRA-BODY+ ELSE 2DROP S" error" _ANTRA+ THEN
    DUP IF S" : " _ANTRA+ _ANTRA-BODY+ ELSE 2DROP THEN
    _ANTRA ;

VARIABLE _ANTRR-DA
VARIABLE _ANTRR-DU

\ What a refusal says: its category and its explanation, from the
\ stop_details the response's message_delta carried.
: _ANTRA-REFUSAL  ( session -- addr len )
    DUP _ANTRA-BEGIN ANTR-S.REFUSAL ANTG _ANTRR-DU ! _ANTRR-DA !
    S" Claude declined the request" _ANTRA+
    _ANTRR-DU @ IF
        _ANTRR-DA @ _ANTRR-DU @ S" category" ANTEV-STRING-FIELD?
        IF 2DROP ELSE
            DUP IF S"  (" _ANTRA+ _ANTRA-BODY+ S" )" _ANTRA+ ELSE 2DROP THEN
        THEN
        _ANTRR-DA @ _ANTRR-DU @ S" explanation" ANTEV-STRING-FIELD?
        IF 2DROP ELSE
            DUP IF S" : " _ANTRA+ _ANTRA-BODY+ ELSE 2DROP THEN
        THEN
    THEN
    _ANTRA ;

VARIABLE _ANTRH-EA
VARIABLE _ANTRH-EU

\ Whether BODY is the API's error object, {"type":"error","error":{...}};
\ when it is, its account is written.
: _ANTRA-API-ERROR?  ( body-a body-u -- flag )
    DUP 0= IF 2DROP 0 EXIT THEN
    2DUP DUP JSON-VALID-LIMIT? 0= IF 2DROP 0 EXIT THEN
    2DUP JSON-OBJECT? 0= IF 2DROP 0 EXIT THEN
    S" error" ANTEV-OBJECT-FIELD IF 2DROP 0 EXIT THEN
    _ANTRH-EU ! _ANTRH-EA !
    _ANTRH-EA @ _ANTRH-EU @ S" type" ANTEV-STRING-FIELD? IF 2DROP 0 EXIT THEN
    _ANTRH-EA @ _ANTRH-EU @ S" message" ANTEV-STRING-FIELD?
    IF 2DROP 2DROP 0 EXIT THEN
    _ANTRA-S @ _ANTRA-ERROR 2DROP -1 ;

\ What a reply that is not an event stream says: the API's error, or the
\ HTTP status when its body is not the API's error object.
: _ANTRA-HTTP  ( session -- addr len )
    DUP _ANTRA-BEGIN
    DUP ANTR-S.ERROR-BODY ANTG ROT DROP
    _ANTRA-API-ERROR? IF _ANTRA EXIT THEN
    S" Anthropic HTTP request failed with status " _ANTRA+
    _ANTRA-S @ ANTR-S.HTTP-CODE @ NUM>STR _ANTRA+ _ANTRA ;

\ =====================================================================
\  Content blocks
\ =====================================================================

VARIABLE _ANTP-KA
VARIABLE _ANTP-KU
VARIABLE _ANTP-VA
VARIABLE _ANTP-VU
VARIABLE _ANTP-SA
VARIABLE _ANTP-SU
VARIABLE _ANTP-D
VARIABLE _ANTP-QUOTE
VARIABLE _ANTP-FA
VARIABLE _ANTP-FU

: _ANTP-C+  ( c -- status ) _ANTP-D @ ANTG-CHAR ;
: _ANTP+  ( addr len -- status ) _ANTP-D @ ANTG-APPEND ;

: _ANTP-VALUE+  ( -- status )
    _ANTP-QUOTE @ IF 34 _ANTP-C+ ?DUP IF EXIT THEN THEN
    _ANTP-VA @ _ANTP-VU @ _ANTP+ ?DUP IF EXIT THEN
    _ANTP-QUOTE @ IF 34 _ANTP-C+ EXIT THEN
    ANTR-S-OK ;

\ Writes the object SOURCE onto DEST with its field KEY's value made
\ VALUE: a string whose escaped body VALUE is when QUOTE? is set, else
\ VALUE's own JSON text.  A source without the field gains it at its end.
: _ANT-PATCH  ( key-a key-u value-a value-u quote? source-a source-u dest -- status )
    _ANTP-D ! _ANTP-SU ! _ANTP-SA ! _ANTP-QUOTE !
    _ANTP-VU ! _ANTP-VA ! _ANTP-KU ! _ANTP-KA !
    _ANTP-SA @ _ANTP-SU @ _ANTP-KA @ _ANTP-KU @ JSON-FIELD
    IF 2DROP DROP ANTR-S-PROTOCOL EXIT THEN
    IF
        _ANTP-FU ! _ANTP-FA !
        _ANTP-SA @ _ANTP-FA @ _ANTP-SA @ - _ANTP+ ?DUP IF EXIT THEN
        _ANTP-VALUE+ ?DUP IF EXIT THEN
        _ANTP-FA @ _ANTP-FU @ + _ANTP-SA @ _ANTP-SU @ + OVER - _ANTP+ EXIT
    THEN
    2DROP
    _ANTP-SA @ _ANTP-SU @ 1- _ANTP+ ?DUP IF EXIT THEN
    44 _ANTP-C+ ?DUP IF EXIT THEN
    34 _ANTP-C+ ?DUP IF EXIT THEN
    _ANTP-KA @ _ANTP-KU @ _ANTP+ ?DUP IF EXIT THEN
    34 _ANTP-C+ ?DUP IF EXIT THEN
    58 _ANTP-C+ ?DUP IF EXIT THEN
    _ANTP-VALUE+ ?DUP IF EXIT THEN
    125 _ANTP-C+ ;

\ A finished block joins the response's content.  An empty text block is
\ left out: the API takes no empty text block back.
: _ANT-FINISH-TEXT  ( session -- status )
    DUP ANTR-S.ACC ANTG.U @ 0= IF DROP ANTR-S-OK EXIT THEN
    >R R@ ANTR-S.TMP ANTG-CLEAR
    S" text" R@ ANTR-S.ACC ANTG -1 R@ ANTR-S.START ANTG R@ ANTR-S.TMP _ANT-PATCH
    ?DUP IF R> DROP EXIT THEN
    R@ ANTR-S.TMP ANTG R> ANTR-S.CONTENT ANTG-ARRAY+ ;

: _ANT-FINISH-THINKING  ( session -- status )
    >R R@ ANTR-S.TMP ANTG-CLEAR
    S" thinking" R@ ANTR-S.ACC ANTG -1 R@ ANTR-S.START ANTG R@ ANTR-S.TMP _ANT-PATCH
    ?DUP IF R> DROP EXIT THEN
    R@ ANTR-S.START ANTG-CLEAR
    S" signature" R@ ANTR-S.SIG ANTG -1 R@ ANTR-S.TMP ANTG R@ ANTR-S.START _ANT-PATCH
    ?DUP IF R> DROP EXIT THEN
    R@ ANTR-S.START ANTG R> ANTR-S.CONTENT ANTG-ARRAY+ ;

\ A tool call's input is the JSON its deltas spelled out, an object; one
\ with no deltas is the empty object.
: _ANT-FINISH-TOOL  ( session -- status )
    >R R@ ANTR-S.ACC ANTG.U @ 0= IF
        S" {}" R@ ANTR-S.ACC ANTG-APPEND ?DUP IF R> DROP EXIT THEN
    THEN
    R@ ANTR-S.ACC ANTG 2DUP DUP JSON-VALID-LIMIT? 0= IF
        2DROP R> DROP ANTR-S-PROTOCOL EXIT
    THEN
    JSON-OBJECT? 0= IF R> DROP ANTR-S-PROTOCOL EXIT THEN
    R@ ANTR-S.TMP ANTG-CLEAR
    S" input" R@ ANTR-S.ACC ANTG 0 R@ ANTR-S.START ANTG R@ ANTR-S.TMP _ANT-PATCH
    ?DUP IF R> DROP EXIT THEN
    R@ ANTR-S.TMP ANTG R> ANTR-S.CONTENT ANTG-ARRAY+ ;

\ A block that arrives whole, as a redacted thinking or a fallback block
\ does, joins the content as its start gave it.
: _ANT-FINISH-WHOLE  ( session -- status )
    DUP ANTR-S.START ANTG ROT ANTR-S.CONTENT ANTG-ARRAY+ ;

: _ANT-BLOCK-FINISH  ( session -- status )
    DUP ANTR-S.BLOCK-TYPE @ CASE
        ANTEV-B-TEXT OF _ANT-FINISH-TEXT ENDOF
        ANTEV-B-THINKING OF _ANT-FINISH-THINKING ENDOF
        ANTEV-B-TOOL-USE OF _ANT-FINISH-TOOL ENDOF
        >R _ANT-FINISH-WHOLE R>
    ENDCASE ;

: _ANT-TYPE?  ( element-a element-u type-a type-u -- flag )
    2SWAP S" type" ANTEV-STRING-FIELD IF 2DROP 2DROP 0 EXIT THEN
    STR-STR= ;

: _ANT-KEEP-BEFORE-FALLBACK?  ( element-a element-u -- flag )
    2DUP S" text" _ANT-TYPE? IF 2DROP -1 EXIT THEN
    S" fallback" _ANT-TYPE? ;

VARIABLE _ANTF-S
VARIABLE _ANTF-A
VARIABLE _ANTF-U

\ A fallback block marks where a model that declined gave way to the
\ next.  Before it, only text and fallback blocks are kept.
: _ANT-FALLBACK-BOUNDARY  ( session -- status )
    _ANTF-S !
    _ANTF-S @ ANTR-S.TMP ANTG-ARRAY-EMPTY ?DUP IF EXIT THEN
    _ANTF-S @ ANTR-S.CONTENT ANTG JSON-ENTER _ANTF-U ! _ANTF-A !
    _ANTF-U @ IF _ANTF-A @ C@ 93 <> IF
        BEGIN
            _ANTF-A @ _ANTF-U @ JSON-VALUE-SPAN
            2DUP _ANT-KEEP-BEFORE-FALLBACK? IF
                _ANTF-S @ ANTR-S.TMP ANTG-ARRAY+ ?DUP IF EXIT THEN
            ELSE
                2DROP
            THEN
            _ANTF-A @ _ANTF-U @ JSON-NEXT >R _ANTF-U ! _ANTF-A ! R>
        0= UNTIL
    THEN THEN
    _ANTF-S @ ANTR-S.TMP _ANTF-S @ ANTR-S.CONTENT ANTG-SWAP
    ANTR-S-OK ;

\ =====================================================================
\  Stream events
\ =====================================================================

VARIABLE _ANTK-S
VARIABLE _ANTK-E

: _ANTK-FAIL  ( message-a message-u -- status )
    _ANTK-S @ ANTR-S.CONTEXT @ _ANTR-MARK-ERROR DROP 1 ;

: _ANTK-NOMEM  ( -- status ) S" Anthropic response exceeded memory" _ANTK-FAIL ;

: _ANTK-INDEX?  ( -- flag )
    _ANTK-E @ ANTEV.INDEX @ _ANTK-S @ ANTR-S.BLOCK-OPEN @ = ;

: _ANTK-MESSAGE-START  ( -- status )
    _ANTK-S @ _ANTR-ENSURE-RUN-STARTED IF 1 ELSE 0 THEN ;

: _ANTK-BLOCK-START  ( -- status )
    _ANTK-S @ ANTR-S.BLOCK-OPEN @ 0< 0= IF
        S" Anthropic stream opened a block inside another" _ANTK-FAIL EXIT
    THEN
    _ANTK-E @ ANTEV.INDEX @ _ANTK-S @ ANTR-S.BLOCK-OPEN !
    _ANTK-E @ ANTEV.BLOCK-TYPE @ _ANTK-S @ ANTR-S.BLOCK-TYPE !
    _ANTK-S @ ANTR-S.START ANTG-CLEAR
    _ANTK-S @ ANTR-S.ACC ANTG-CLEAR
    _ANTK-S @ ANTR-S.SIG ANTG-CLEAR
    _ANTK-E @ ANTEV-BLOCK _ANTK-S @ ANTR-S.START ANTG-APPEND IF _ANTK-NOMEM EXIT THEN
    _ANTK-E @ ANTEV.BLOCK-TYPE @ ANTEV-B-FALLBACK = IF
        _ANTK-S @ _ANT-FALLBACK-BOUNDARY IF _ANTK-NOMEM EXIT THEN
    THEN
    0 ;

\ The text of a text delta, unescaped and kept to be shown.  What one poll
\ of the stream brings goes to the runtime as one event (_ANTR-FLUSH-TEXT):
\ one read can hold dozens of small deltas, more than the event queue
\ holds.
: _ANTK-SHOW  ( body-a body-u -- status )
    _ANTK-S @ _ANTR-ENSURE-RUN-STARTED IF 2DROP 1 EXIT THEN
    DUP _ANTK-S @ ANTR-S.PENDING ANTG-RESERVE IF 2DROP _ANTK-NOMEM EXIT THEN
    _ANTK-S @ ANTR-S.PENDING DUP ANTG.A @ SWAP ANTG.U @ +
    OVER JSON-UNESCAPE-CHECKED IF
        DROP S" Anthropic sent text that is not valid JSON" _ANTK-FAIL EXIT
    THEN
    _ANTK-S @ ANTR-S.PENDING ANTG.U +! 0 ;

: _ANTK-WRONG-DELTA  ( -- status )
    S" Anthropic sent a delta its block cannot take" _ANTK-FAIL ;

: _ANTK-ACC+  ( body-a body-u -- status )
    _ANTK-S @ ANTR-S.ACC ANTG-APPEND IF _ANTK-NOMEM ELSE 0 THEN ;

\ A tool call's input arrives as pieces of JSON text, each a string.
: _ANTK-INPUT+  ( body-a body-u -- status )
    DUP _ANTK-S @ ANTR-S.ACC ANTG-RESERVE IF 2DROP _ANTK-NOMEM EXIT THEN
    _ANTK-S @ ANTR-S.ACC DUP ANTG.A @ SWAP ANTG.U @ +
    OVER JSON-UNESCAPE-CHECKED IF
        DROP S" Anthropic sent tool input that is not valid JSON" _ANTK-FAIL EXIT
    THEN
    _ANTK-S @ ANTR-S.ACC ANTG.U +! 0 ;

: _ANTK-BLOCK?  ( type -- flag ) _ANTK-S @ ANTR-S.BLOCK-TYPE @ = ;

: _ANTK-BLOCK-DELTA  ( -- status )
    _ANTK-INDEX? 0= IF S" Anthropic sent a delta for no open block" _ANTK-FAIL EXIT THEN
    _ANTK-E @ ANTEV.DELTA-TYPE @ CASE
        ANTEV-D-TEXT OF
            ANTEV-B-TEXT _ANTK-BLOCK? 0= IF _ANTK-WRONG-DELTA ELSE
                _ANTK-E @ ANTEV-VALUE _ANTK-ACC+ ?DUP 0= IF
                    _ANTK-E @ ANTEV-VALUE _ANTK-SHOW
                THEN
            THEN
        ENDOF
        ANTEV-D-THINKING OF
            ANTEV-B-THINKING _ANTK-BLOCK? 0= IF _ANTK-WRONG-DELTA ELSE
                _ANTK-E @ ANTEV-VALUE _ANTK-ACC+
            THEN
        ENDOF
        ANTEV-D-SIGNATURE OF
            ANTEV-B-THINKING _ANTK-BLOCK? 0= IF _ANTK-WRONG-DELTA ELSE
                _ANTK-E @ ANTEV-VALUE _ANTK-S @ ANTR-S.SIG ANTG-APPEND
                IF _ANTK-NOMEM ELSE 0 THEN
            THEN
        ENDOF
        ANTEV-D-INPUT-JSON OF
            ANTEV-B-TOOL-USE _ANTK-BLOCK? 0= IF _ANTK-WRONG-DELTA ELSE
                _ANTK-E @ ANTEV-VALUE _ANTK-INPUT+
            THEN
        ENDOF
        >R S" Anthropic sent a delta this provider cannot keep" _ANTK-FAIL R>
    ENDCASE ;

: _ANTK-BLOCK-STOP  ( -- status )
    _ANTK-INDEX? 0= IF S" Anthropic closed a block that was not open" _ANTK-FAIL EXIT THEN
    _ANTK-S @ _ANT-BLOCK-FINISH IF S" Anthropic sent a block this provider cannot keep" _ANTK-FAIL EXIT THEN
    -1 _ANTK-S @ ANTR-S.BLOCK-OPEN ! 0 ;

: _ANTK-MESSAGE-DELTA  ( -- status )
    _ANTK-E @ ANTEV.STOP @ ?DUP IF _ANTK-S @ ANTR-S.STOP ! THEN
    _ANTK-E @ ANTEV-DETAILS DUP IF
        _ANTK-S @ ANTR-S.REFUSAL ANTG-CLEAR
        _ANTK-S @ ANTR-S.REFUSAL ANTG-APPEND IF _ANTK-NOMEM EXIT THEN
    ELSE
        2DROP
    THEN
    0 ;

: _ANTK-MESSAGE-STOP  ( -- status )
    _ANTK-S @ ANTR-S.BLOCK-OPEN @ 0< 0= IF
        S" Anthropic ended the message inside a block" _ANTK-FAIL EXIT
    THEN
    -1 _ANTK-S @ ANTR-S.STREAM-DONE ! 0 ;

: _ANTK-ERROR  ( -- status )
    _ANTK-E @ ANTEV-ERROR-TYPE _ANTK-E @ ANTEV-MESSAGE _ANTK-S @ _ANTRA-ERROR
    _ANTK-FAIL ;

: _ANTR-SSE-EVENT-R  ( parser session -- status )
    _ANTK-S ! SSE-DATA _ANTK-S @ ANTR-S.EVENT DUP _ANTK-E ! ANTEV-PARSE IF
        S" Invalid Anthropic stream event" _ANTK-FAIL EXIT
    THEN
    _ANTK-E @ ANTEV.KIND @ CASE
        ANTEV-K-BLOCK-DELTA OF _ANTK-BLOCK-DELTA ENDOF
        ANTEV-K-BLOCK-START OF _ANTK-BLOCK-START ENDOF
        ANTEV-K-BLOCK-STOP OF _ANTK-BLOCK-STOP ENDOF
        ANTEV-K-MESSAGE-START OF _ANTK-MESSAGE-START ENDOF
        ANTEV-K-MESSAGE-DELTA OF _ANTK-MESSAGE-DELTA ENDOF
        ANTEV-K-MESSAGE-STOP OF _ANTK-MESSAGE-STOP ENDOF
        ANTEV-K-ERROR OF _ANTK-ERROR ENDOF
        >R 0 R>
    ENDCASE ;

' _ANTR-SSE-EVENT-R IS _ANTR-SSE-EVENT

\ =====================================================================
\  HTTP
\ =====================================================================

VARIABLE _ANTRHH-S

: _ANTR-HTTP-HEADERS-R  ( parser session -- status )
    _ANTRHH-S ! HSTR.CODE @ DUP _ANTRHH-S @ ANTR-S.HTTP-CODE !
    200 = _ANTRHH-S @ ANTR-S.HTTP-OK !
    _ANTRHH-S @ ANTR-S.ERROR-BODY ANTG-CLEAR 0 ;

' _ANTR-HTTP-HEADERS-R IS _ANTR-HTTP-HEADERS

: _ANTR-SSE-FAIL  ( status session -- status )
    >R
    CASE
        SSE-S-LINE-OVERFLOW OF S" Anthropic stream line exceeded memory" ENDOF
        SSE-S-DATA-OVERFLOW OF S" Anthropic stream event exceeded memory" ENDOF
        SSE-S-EVENT-OVERFLOW OF S" Anthropic stream event name exceeded its bound" ENDOF
        SSE-S-ID-OVERFLOW OF S" Anthropic stream event id exceeded its bound" ENDOF
        SSE-S-CALLBACK OF S" Anthropic stream event handling failed" ENDOF
        SSE-S-CANCELLED OF S" Anthropic stream was cancelled" ENDOF
        S" Anthropic stream parsing failed" ROT
    ENDCASE
    R> ANTR-S.CONTEXT @ _ANTR-MARK-ERROR DROP 1 ;

VARIABLE _ANTRHB-S
VARIABLE _ANTRHB-A
VARIABLE _ANTRHB-U
VARIABLE _ANTRHB-STATUS

\ An event stream feeds the SSE parser.  Any other reply keeps the first
\ bytes of its body, which hold the API's error object.
: _ANTR-HTTP-BODY-R  ( parser session -- status )
    _ANTRHB-S ! HSTR-BODY-SLICE _ANTRHB-U ! _ANTRHB-A !
    _ANTRHB-S @ ANTR-S.HTTP-OK @ IF
        _ANTRHB-A @ _ANTRHB-U @ _ANTRHB-S @ ANTR-S.SSE SSE-FEED
        DUP SSE-S-OK = IF DROP 0 EXIT THEN
        _ANTRHB-STATUS !
        _ANTRHB-S @ ANTR-S.CONTEXT @ ANTR-C.STATE @
        ANTR-STATE-ERROR = IF 1 EXIT THEN
        _ANTRHB-STATUS @ _ANTRHB-S @ _ANTR-SSE-FAIL EXIT
    THEN
    _ANTRHB-A @ _ANTRHB-U @ _ANTRHB-S @ ANTR-S.ERROR-BODY ANTG-APPEND
    IF 1 ELSE 0 THEN ;

' _ANTR-HTTP-BODY-R IS _ANTR-HTTP-BODY

\ =====================================================================
\  Requests
\ =====================================================================

VARIABLE _ANTRP-S
VARIABLE _ANTRP-C
VARIABLE _ANTRP-OPEN-STATUS
CREATE _ANTRP-BETAS 96 ALLOT
VARIABLE _ANTRP-BETAS-U

: _ANTR-AUTH-CB  ( secret-a secret-u session -- status )
    >R S" x-api-key" 2SWAP R> ANTR-S.REQUEST HREQ-SECRET-HEADER ;

\ The beta features the session's configuration asks for, a comma list.
: _ANTR-BETAS  ( -- addr len )
    0 _ANTRP-BETAS-U !
    ANTC-F-FALLBACKS _ANTRP-S @ ANTR-S.CONFIG @ ANTC-FLAG? IF
        ANTC-BETA-FALLBACKS$ DUP >R _ANTRP-BETAS SWAP CMOVE
        R> _ANTRP-BETAS-U !
    THEN
    ANTC-F-DROP-MISMATCH _ANTRP-S @ ANTR-S.CONFIG @ ANTC-FLAG? IF
        _ANTRP-BETAS-U @ IF 44 _ANTRP-BETAS _ANTRP-BETAS-U @ + C! 1 _ANTRP-BETAS-U +! THEN
        ANTC-BETA-BINDING$ DUP >R _ANTRP-BETAS _ANTRP-BETAS-U @ + SWAP CMOVE
        R> _ANTRP-BETAS-U +!
    THEN
    _ANTRP-BETAS _ANTRP-BETAS-U @ ;

\ A failure building the head: CAPACITY when the head buffer was too
\ small, or else STATUS.
: _ANTR-HEAD-FAIL  ( status -- status )
    _ANTRP-S @ ANTR-S.REQUEST HREQ.STATUS @ HREQ-S-CAPACITY = IF
        DROP ANTR-S-CAPACITY
    THEN ;

: _ANTR-HEADER  ( name-a name-u value-a value-u -- status )
    _ANTRP-S @ ANTR-S.REQUEST HREQ-HEADER
    IF ANTR-S-PROTOCOL _ANTR-HEAD-FAIL ELSE ANTR-S-OK THEN ;

\ Builds the request's head around the body it lends.  The API key goes
\ into the head only for the moment the credential lends it.
: _ANTR-BUILD-HEAD  ( -- status )
    _ANTRP-S @ ANTR-S.REQUEST HREQ-CLEAR
    S" POST" _ANTRP-S @ ANTR-S.CONFIG @ ANTC-PATH
    _ANTRP-S @ ANTR-S.REQUEST HREQ-BEGIN
    IF ANTR-S-PROTOCOL _ANTR-HEAD-FAIL EXIT THEN
    S" Host" _ANTRP-S @ ANTR-S.CONFIG @ ANTC-HOST _ANTR-HEADER ?DUP IF EXIT THEN
    S" Content-Type" S" application/json" _ANTR-HEADER ?DUP IF EXIT THEN
    S" Accept" S" text/event-stream" _ANTR-HEADER ?DUP IF EXIT THEN
    S" User-Agent" S" Akashic/1" _ANTR-HEADER ?DUP IF EXIT THEN
    S" anthropic-version" ANTC-API-VERSION$ _ANTR-HEADER ?DUP IF EXIT THEN
    _ANTR-BETAS DUP IF
        S" anthropic-beta" 2SWAP _ANTR-HEADER ?DUP IF EXIT THEN
    ELSE
        2DROP
    THEN
    _ANTRP-S @ ANTR-S.REQUEST HREQ-CONNECTION-CLOSE
    IF ANTR-S-PROTOCOL _ANTR-HEAD-FAIL EXIT THEN
    ['] _ANTR-AUTH-CB _ANTRP-S @
    _ANTRP-C @ ANTR-C.PROVIDER @ APROV-AUTH AAUTH-WITH-ACCESS
    AAUTH-S-OK <> IF ANTR-S-AUTH _ANTR-HEAD-FAIL EXIT THEN
    _ANTRP-S @ ANTR-S.BODY ANTG
    _ANTRP-S @ ANTR-S.REQUEST HREQ-BODY-REF
    IF ANTR-S-PROTOCOL _ANTR-HEAD-FAIL EXIT THEN
    ANTR-S-OK ;

: _ANTR-RESET-RESPONSE  ( session -- )
    DUP ANTR-S.HTTP HSTR-RESET
    DUP ANTR-S.SSE SSE-RESET
    DUP 0 SWAP ANTR-S.HTTP-CODE !
    DUP 0 SWAP ANTR-S.HTTP-OK !
    DUP ANTR-S.ERROR-BODY ANTG-CLEAR
    DUP 0 SWAP ANTR-S.STREAM-DONE !
    DUP ANTEV-STOP-NONE SWAP ANTR-S.STOP !
    DUP -1 SWAP ANTR-S.BLOCK-OPEN !
    DUP ANTR-S.REFUSAL ANTG-CLEAR
    ANTR-S.CONTENT ANTG-ARRAY-EMPTY DROP ;

\ Opens the transport and builds the request, growing the head buffer
\ until the head fits.
: _ANTR-PREPARE-WIRE  ( session -- status )
    DUP _ANTRP-S ! ANTR-S.CONTEXT @ _ANTRP-C !
    _ANTRP-C @ ANTR-C.PORT @ NIO-OPEN-START DUP _ANTRP-OPEN-STATUS !
    DUP NIO-S-OK = SWAP NIO-S-PENDING = OR 0= IF
        ANTR-S-TRANSPORT EXIT
    THEN
    BEGIN _ANTR-BUILD-HEAD DUP ANTR-S-CAPACITY = WHILE
        DROP _ANTRP-S @ _ANTR-WIRE-GROW ?DUP IF EXIT THEN
    REPEAT
    ?DUP IF EXIT THEN
    _ANTRP-S @ _ANTR-RESET-RESPONSE
    _ANTRP-OPEN-STATUS @ NIO-S-PENDING = IF
        ANTR-STATE-OPENING
    ELSE
        ANTR-STATE-SENDING
    THEN
    _ANTRP-C @ ANTR-C.STATE !
    ANTR-S-OK ;

\ Writes the request's body: the turn's history and the run's messages.
: _ANTR-ENCODE-BODY  ( -- length status )
    _ANTRP-S @ ANTR-S.INPUT ANTG _ANTRP-S @ ANTR-S.RUN ANTG
    _ANTRP-S @ ANTR-S.MAX-TOKENS @ _ANTRP-S @ ANTR-S.CONFIG @
    _ANTRP-S @ ANTR-S.GATEWAY @
    _ANTRP-S @ ANTR-S.BODY ANTG.A @ _ANTRP-S @ ANTR-S.BODY ANTG.CAP @
    ANT-MESSAGES-REQUEST-JSON ;

: _ANTR-PREPARE-REQUEST  ( session -- status )
    DUP _ANTRP-S ! ANTR-S.CONTEXT @ _ANTRP-C !
    0 _ANTRP-S @ ANTR-S.SEND-RETRIED !
    _ANTRP-S @ ANTR-S.BODY ANTG-CLEAR
    BEGIN _ANTR-ENCODE-BODY DUP ANTREQ-S-CAPACITY = WHILE
        DROP _ANTRP-S @ ANTR-S.BODY ANTG-RESERVE ?DUP IF EXIT THEN
    REPEAT
    IF DROP ANTR-S-INVALID EXIT THEN
    _ANTRP-S @ ANTR-S.BODY ANTG.U !
    _ANTRP-S @ _ANTR-PREPARE-WIRE ;

\ =====================================================================
\  Ending a session
\ =====================================================================

VARIABLE _ANTRF-C
VARIABLE _ANTRF-S

: _ANTR-RELEASE-SESSION  ( context -- )
    DUP _ANTRF-C ! ANTR-C.SESSION @ _ANTRF-S !
    _ANTRF-S @ _ANTR-SESSION-FREE
    0 _ANTRF-C @ ANTR-C.SESSION !
    _ANTR-CLOSE-NONE _ANTRF-C @ ANTR-C.CLOSE-ACTION ! ;

: _ANTR-CANCEL-SESSION  ( context -- status )
    DUP ANTR-C.PORT @ NIO-CANCEL NIO-S-CANCELLED = IF
        DROP ANTR-S-OK EXIT
    THEN
    DUP ANTR-STATE-ERROR SWAP ANTR-C.STATE !
    APROV-S-ERROR SWAP ANTR-C.PROVIDER @ APROV.STATE !
    ANTR-S-TRANSPORT ;

: _ANTR-DROP-SESSION  ( context -- status )
    DUP _ANTR-CANCEL-SESSION ?DUP IF NIP EXIT THEN
    _ANTR-RELEASE-SESSION ANTR-S-OK ;

\ =====================================================================
\  Messages of the run
\ =====================================================================

VARIABLE _ANTM-S
VARIABLE _ANTM-G
VARIABLE _ANTM-T

\ Appends to the run a message of ROLE, a plain word, whose content is
\ the JSON array the buffer CONTENT holds.
: _ANT-RUN-MESSAGE+  ( role-a role-u content-gbuf session -- status )
    _ANTM-S ! _ANTM-G !
    _ANTM-S @ ANTR-S.TMP DUP _ANTM-T ! ANTG-CLEAR
    123 _ANTM-T @ ANTG-CHAR >R
    S" role" _ANTM-T @ ANTG-KEY R> OR >R
    34 _ANTM-T @ ANTG-CHAR R> OR >R
    _ANTM-T @ ANTG-APPEND R> OR >R
    34 _ANTM-T @ ANTG-CHAR R> OR >R
    44 _ANTM-T @ ANTG-CHAR R> OR >R
    S" content" _ANTM-T @ ANTG-KEY R> OR >R
    _ANTM-G @ ANTG _ANTM-T @ ANTG-APPEND R> OR >R
    125 _ANTM-T @ ANTG-CHAR R> OR
    IF ANTR-S-NOMEM EXIT THEN
    _ANTM-T @ ANTG _ANTM-S @ ANTR-S.RUN ANTG-ARRAY+ ;

\ The response's assistant message joins the run, unless it is empty.
: _ANT-ASSISTANT+  ( session -- status )
    DUP ANTR-S.CONTENT ANTG.U @ 2 > 0= IF DROP ANTR-S-OK EXIT THEN
    >R S" assistant" R@ ANTR-S.CONTENT R> _ANT-RUN-MESSAGE+ ;

\ The round's tool results join the run as one user message.
: _ANT-RESULTS+  ( session -- status )
    >R S" user" R@ ANTR-S.RESULTS R@ _ANT-RUN-MESSAGE+ ?DUP IF R> DROP EXIT THEN
    R> ANTR-S.RESULTS ANTG-ARRAY-EMPTY ;

VARIABLE _ANTTR-S
VARIABLE _ANTTR-CA
VARIABLE _ANTTR-CU
VARIABLE _ANTTR-ERROR

: _ANTTR-WRITE  ( -- )
    JSON-{
    S" type" S" tool_result" JSON-KV-ESTR
    S" tool_use_id" JSON-KEY:
    _ANTTR-S @ ANTR-S.CALL-ID _ANTTR-S @ ANTR-S.CALL-U @ JSON-ESTR
    S" content" JSON-KEY: _ANTTR-CA @ _ANTTR-CU @ JSON-ESTR
    _ANTTR-ERROR @ IF S" is_error" -1 JSON-KV-BOOL THEN
    JSON-} ;

VARIABLE _ANTJ-XT
VARIABLE _ANTJ-G

\ Writes what XT builds with the JSON builder into GBUF, which it empties
\ and grows to hold it: XT runs once to measure, once to write.
: _ANT-BUILD  ( xt gbuf -- status )
    _ANTJ-G ! _ANTJ-XT !
    JSON-BUILD-RESET 0 0 JSON-SET-OUTPUT _ANTJ-XT @ EXECUTE JSON-OUTPUT-NEED
    _ANTJ-G @ ANTG-CLEAR _ANTJ-G @ ANTG-RESERVE ?DUP IF EXIT THEN
    JSON-BUILD-RESET _ANTJ-G @ DUP ANTG.A @ SWAP ANTG.CAP @ JSON-SET-OUTPUT
    _ANTJ-XT @ EXECUTE
    JSON-OUTPUT-OK? 0= IF ANTR-S-CAPACITY EXIT THEN
    JSON-OUTPUT-RESULT NIP _ANTJ-G @ ANTG.U ! ANTR-S-OK ;

\ Appends the result of the call at hand to the round's results: CONTENT
\ as its text, marked as an error when ERROR? is set.
: _ANT-RESULT+  ( content-a content-u error? session -- status )
    _ANTTR-S ! _ANTTR-ERROR ! _ANTTR-CU ! _ANTTR-CA !
    ['] _ANTTR-WRITE _ANTTR-S @ ANTR-S.TMP _ANT-BUILD ?DUP IF EXIT THEN
    _ANTTR-S @ ANTR-S.TMP ANTG _ANTTR-S @ ANTR-S.RESULTS ANTG-ARRAY+ ;

\ =====================================================================
\  Tool calls
\ =====================================================================

VARIABLE _ANTC-S
VARIABLE _ANTC-A
VARIABLE _ANTC-U
VARIABLE _ANTC-I
VARIABLE _ANTC-N
VARIABLE _ANTC-FA
VARIABLE _ANTC-FU

\ The response's INDEX-th tool_use block, 0 0 past the last, and how many
\ it has.
: _ANT-CALL-SCAN  ( index session -- element-a element-u count )
    _ANTC-S ! _ANTC-I ! 0 _ANTC-N ! 0 _ANTC-FA ! 0 _ANTC-FU !
    _ANTC-S @ ANTR-S.CONTENT ANTG JSON-ENTER _ANTC-U ! _ANTC-A !
    _ANTC-U @ IF _ANTC-A @ C@ 93 <> IF
        BEGIN
            _ANTC-A @ _ANTC-U @ JSON-VALUE-SPAN 2DUP S" tool_use" _ANT-TYPE? IF
                _ANTC-N @ _ANTC-I @ = IF _ANTC-FU ! _ANTC-FA ! ELSE 2DROP THEN
                1 _ANTC-N +!
            ELSE
                2DROP
            THEN
            _ANTC-A @ _ANTC-U @ JSON-NEXT >R _ANTC-U ! _ANTC-A ! R>
        0= UNTIL
    THEN THEN
    _ANTC-FA @ _ANTC-FU @ _ANTC-N @ ;

: _ANT-ID-CHAR?  ( c -- flag )
    DUP 48 >= OVER 57 <= AND IF DROP -1 EXIT THEN
    DUP 65 >= OVER 90 <= AND IF DROP -1 EXIT THEN
    DUP 97 >= OVER 122 <= AND IF DROP -1 EXIT THEN
    DUP 45 = SWAP 95 = OR ;

\ A tool_use id the API gave: letters, digits, underscores and hyphens.
: _ANT-ID?  ( addr len -- flag )
    DUP 0= OVER ANTR-CALL-ID-CAPACITY > OR IF 2DROP 0 EXIT THEN
    0 ?DO
        DUP I + C@ _ANT-ID-CHAR? 0= IF DROP 0 UNLOOP EXIT THEN
    LOOP
    DROP -1 ;

VARIABLE _ANTCP-S
VARIABLE _ANTCP-A
VARIABLE _ANTCP-U
VARIABLE _ANTCP-CAP

\ The capability the tool_use block ELEMENT calls, its arguments decoded
\ into the session's ARGS and its id kept, or 0 when the call cannot run:
\ then the call's result is already an error the model reads.
: _ANT-CALL-PREPARE  ( element-a element-u session -- cap|0 status )
    _ANTCP-S ! _ANTCP-U ! _ANTCP-A !
    _ANTCP-A @ _ANTCP-U @ S" id" ANTEV-STRING-FIELD IF 2DROP 0 ANTR-S-PROTOCOL EXIT THEN
    2DUP _ANT-ID? 0= IF 2DROP 0 ANTR-S-PROTOCOL EXIT THEN
    DUP _ANTCP-S @ ANTR-S.CALL-U ! _ANTCP-S @ ANTR-S.CALL-ID SWAP CMOVE
    _ANTCP-A @ _ANTCP-U @ S" name" ANTEV-STRING-FIELD IF 2DROP 0 ANTR-S-PROTOCOL EXIT THEN
    _ANTCP-S @ ANTR-S.GATEWAY @ ATOOLG-WIRE-FIND DUP _ANTCP-CAP ! 0= IF
        S" No tool of that name is available." -1 _ANTCP-S @ _ANT-RESULT+ 0 SWAP EXIT
    THEN
    _ANTCP-S @ ANTR-S.ARGS DUP CV-FREE CV-INIT
    _ANTCP-A @ _ANTCP-U @ S" input" JSON-FIELD IF 2DROP DROP 0 ANTR-S-PROTOCOL EXIT THEN
    0= IF 2DROP 0 ANTR-S-PROTOCOL EXIT THEN
    _ANTCP-CAP @ _ANTCP-S @ ANTR-S.GATEWAY @ ATOOLG-CAP-SCHEMA
    _ANTCP-S @ ANTR-S.ARGS CAPJSON-DECODE-INPUT IF
        S" The tool's input does not match its schema." -1 _ANTCP-S @ _ANT-RESULT+
        0 SWAP EXIT
    THEN
    _ANTCP-CAP @ ANTR-S-OK ;

VARIABLE _ANTN-S
VARIABLE _ANTN-C

\ Hands the runtime the next call that can run, or, once every call has
\ its result, sends the results and continues the run.
: _ANTR-NEXT-CALL  ( session -- status )
    DUP _ANTN-S ! ANTR-S.CONTEXT @ _ANTN-C !
    BEGIN _ANTN-S @ ANTR-S.CALL-I @ _ANTN-S @ ANTR-S.CALLS-N @ < WHILE
        _ANTN-S @ ANTR-S.CALL-I @ _ANTN-S @ _ANT-CALL-SCAN DROP
        _ANTN-S @ _ANT-CALL-PREPARE ?DUP IF NIP EXIT THEN
        ?DUP IF
            DUP _ANTN-S @ ANTR-S.CAP !
            -1 _ANTN-S @ ANTR-S.TOOL-PENDING !
            0 _ANTN-S @ ANTR-S.RESULT-READY !
            ANTR-STATE-WAITING-TOOL _ANTN-C @ ANTR-C.STATE !
            _ANTN-S @ _ANTR-EMIT-TOOL EXIT
        THEN
        1 _ANTN-S @ ANTR-S.CALL-I +!
    REPEAT
    _ANTN-S @ _ANT-RESULTS+ ?DUP IF EXIT THEN
    0 _ANTN-S @ ANTR-S.CAP !
    _ANTN-S @ ANTR-S.ARGS DUP CV-FREE CV-INIT
    _ANTN-S @ _ANTR-PREPARE-REQUEST ;

\ =====================================================================
\  Connection, turns and cancellation
\ =====================================================================

VARIABLE _ANTRC-C
VARIABLE _ANTRC-Q

: _ANTR-CONNECT  ( queue context -- status )
    _ANTRC-C ! _ANTRC-Q !
    _ANTRC-C @ ANTR-C.PORT @ 0= IF ANTR-S-TRANSPORT EXIT THEN
    _ANTRC-C @ ANTR-C.PROVIDER @ APROV-AUTH AAUTH-READY? 0= IF
        ANTR-S-AUTH EXIT
    THEN
    _ANTRC-Q @ _ANTRC-C @ ANTR-C.QUEUE !
    ANTR-STATE-IDLE _ANTRC-C @ ANTR-C.STATE !
    APROV-S-READY _ANTRC-C @ ANTR-C.PROVIDER @ APROV.STATE !
    AEV-CONNECTED 0 0 S" Anthropic Messages provider ready"
    _ANTRC-C @ _ANTR-EMIT-STRING ;

: _ANTR-DISCONNECT  ( queue context -- )
    _ANTRC-C ! _ANTRC-Q !
    _ANTRC-C @ ANTR-C.SESSION @ IF
        _ANTRC-C @ _ANTR-DROP-SESSION IF EXIT THEN
    THEN
    ANTR-STATE-OFFLINE _ANTRC-C @ ANTR-C.STATE !
    APROV-S-OFFLINE _ANTRC-C @ ANTR-C.PROVIDER @ APROV.STATE !
    AEV-DISCONNECTED 0 0 S" Provider disconnected"
    _ANTRC-C @ _ANTR-EMIT-STRING DROP
    \ The queue is the runtime's, which may free it now.
    0 _ANTRC-C @ ANTR-C.QUEUE ! ;

\ Gives SESSION its own configuration for the model DESIGNATION names: a
\ copy of the provider's that its designator configures, an ARSET-
\ status.  A provider without a designator runs no designated turn.
: _ANTR-DESIGNATE  ( designation session -- status )
    DUP ANTR-S.CONTEXT @ ANTR-C.DESIGNATE-XT @ 0= IF 2DROP ANTR-S-MODEL EXIT THEN
    ANTHROPIC-CONFIG-SIZE ALLOCATE IF DROP 2DROP ANTR-S-NOMEM EXIT THEN
    OVER ANTR-S.CONTEXT @ ANTR-C.CONFIG OVER ANTC-COPY IF
        DUP ANTC-FREE FREE 2DROP ANTR-S-NOMEM EXIT
    THEN
    2DUP SWAP ANTR-S.CONFIG !
    SWAP ANTR-S.CONTEXT @
    DUP ANTR-C.DESIGNATE-CONTEXT @ SWAP ANTR-C.DESIGNATE-XT @ EXECUTE
    DUP ARSET-S-OK = IF DROP ANTR-S-OK EXIT THEN
    ARSET-S-CAPACITY = IF ANTR-S-CAPACITY ELSE ANTR-S-MODEL THEN ;

VARIABLE _ANTRS-T
VARIABLE _ANTRS-Q
VARIABLE _ANTRS-C
VARIABLE _ANTRS-S
VARIABLE _ANTRS-STATUS

: _ANTR-ENCODE-HISTORY  ( -- length status )
    _ANTRS-T @ _ANTRS-C @ ANTR-C.PROVIDER @ DUP APROV.ID-A @ SWAP APROV.ID-U @
    _ANTRS-S @ ANTR-S.INPUT DUP ANTG.A @ SWAP ANTG.CAP @ ANT-TURN-HISTORY-JSON ;

: _ANTR-ENCODE-RUN  ( -- length status )
    _ANTRS-T @ _ANTRS-S @ ANTR-S.RUN DUP ANTG.A @ SWAP ANTG.CAP @
    ANT-TURN-RUN-JSON ;

\ Writes the turn's history and the run's first message, each into a
\ buffer grown to hold it.
: _ANTR-WRITE-TURN  ( -- status )
    BEGIN _ANTR-ENCODE-HISTORY DUP ANTREQ-S-CAPACITY = WHILE
        DROP _ANTRS-S @ ANTR-S.INPUT ANTG-RESERVE ?DUP IF EXIT THEN
    REPEAT
    IF DROP ANTR-S-INVALID EXIT THEN
    _ANTRS-S @ ANTR-S.INPUT ANTG.U !
    BEGIN _ANTR-ENCODE-RUN DUP ANTREQ-S-CAPACITY = WHILE
        DROP _ANTRS-S @ ANTR-S.RUN ANTG-RESERVE ?DUP IF EXIT THEN
    REPEAT
    IF DROP ANTR-S-INVALID EXIT THEN
    _ANTRS-S @ ANTR-S.RUN ANTG.U ! ANTR-S-OK ;

\ The reply's limit: the configuration's, or the turn's when it asks for
\ less.
: _ANTR-MAX-TOKENS  ( -- n )
    _ANTRS-S @ ANTR-S.CONFIG @ ANTC.MAX-TOKENS @
    _ANTRS-T @ ATURN.MAX-OUTPUT @ DUP 0> IF MIN ELSE DROP THEN ;

: _ANTR-START-FAIL  ( status -- status )
    _ANTRS-STATUS !
    _ANTRS-C @ _ANTR-DROP-SESSION ?DUP IF EXIT THEN
    ANTR-STATE-IDLE _ANTRS-C @ ANTR-C.STATE !
    _ANTRS-STATUS @ ;

: _ANTR-START  ( turn queue context -- status )
    _ANTRS-C ! _ANTRS-Q ! _ANTRS-T !
    _ANTRS-C @ ANTR-C.STATE @ ANTR-STATE-IDLE <> IF ANTR-S-BUSY EXIT THEN
    _ANTRS-T @ ATURN-VALID? 0= IF ANTR-S-INVALID EXIT THEN
    _ANTRS-T @ ATURN.TOOL-GATEWAY @ ?DUP IF
        ATOOLG-WIRE-NAMES-VALID? 0= IF ANTR-S-TOOL EXIT THEN
    THEN
    _ANTRS-C @ _ANTRS-Q @ _ANTRS-T @ ATURN.RUN-ID @ _ANTR-SESSION-NEW
    DUP IF NIP EXIT THEN DROP DUP _ANTRS-S !
    _ANTRS-C @ ANTR-C.SESSION !
    _ANTRS-T @ ATURN.THREAD-ID @ _ANTRS-S @ ANTR-S.THREAD-ID !
    _ANTRS-T @ ATURN.TOOL-GATEWAY @ _ANTRS-S @ ANTR-S.GATEWAY !
    _ANTRS-T @ ATURN.DESIGNATION @ ?DUP IF
        _ANTRS-S @ _ANTR-DESIGNATE ?DUP IF _ANTR-START-FAIL EXIT THEN
    THEN
    _ANTR-MAX-TOKENS _ANTRS-S @ ANTR-S.MAX-TOKENS !
    _ANTR-WRITE-TURN ?DUP IF _ANTR-START-FAIL EXIT THEN
    _ANTRS-S @ _ANTR-PREPARE-REQUEST ?DUP IF _ANTR-START-FAIL EXIT THEN
    ANTR-S-OK ;

VARIABLE _ANTRX-RUN
VARIABLE _ANTRX-C

: _ANTR-CANCEL  ( run-id queue context -- status )
    _ANTRX-C ! DROP _ANTRX-RUN !
    _ANTRX-C @ ANTR-C.SESSION @ DUP 0= IF DROP ANTR-S-OK EXIT THEN
    DUP ANTR-S.RUN-ID @ _ANTRX-RUN @ <> IF DROP ANTR-S-INVALID EXIT THEN
    DUP ANTR-S.HTTP HSTR-CANCEL
    DUP ANTR-S.SSE SSE-CANCEL
    _ANTRX-C @ _ANTR-CANCEL-SESSION ?DUP IF NIP EXIT THEN
    DUP ANTR-S.CONTEXT @ >R
    AEV-CANCELLED 0 0 S" Run cancelled" R@ _ANTR-EMIT-STRING DROP
    DROP R> _ANTR-RELEASE-SESSION
    ANTR-STATE-IDLE _ANTRX-C @ ANTR-C.STATE !
    ANTR-S-OK ;

VARIABLE _ANTRTR-RUN
VARIABLE _ANTRTR-NA
VARIABLE _ANTRTR-NU
VARIABLE _ANTRTR-V
VARIABLE _ANTRTR-STATUS
VARIABLE _ANTRTR-C
VARIABLE _ANTRTR-S

\ Optional error reason string carried in _ANTRTR-V when status bears no result.
: _ANTR-TOOL-ERR$  ( -- a u )
    _ANTRTR-V @ DUP 0= IF 0 EXIT THEN
    DUP CV-TYPE@ CV-T-STRING <> IF DROP 0 0 EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@ ;

\ The text of a result that bears none: its status and error reason, as JSON.
: _ANTR-TOOL-STATUS-JSON  ( status session -- status )
    _ANTRTR-S ! _ANTRTR-STATUS !
    _ANTR-TOOL-ERR$ DUP IF JSON-ESTR-LEN 80 + ELSE 2DROP 64 THEN
    DUP _ANTRTR-S @ _ANTR-TOOL-ROOM ?DUP IF NIP EXIT THEN
    JSON-BUILD-RESET
    _ANTRTR-S @ ANTR-S.TOOL-OUTPUT SWAP JSON-SET-OUTPUT
    JSON-{
    S" ok" 0 JSON-KV-BOOL
    S" status" _ANTRTR-STATUS @ JSON-KV-NUM
    _ANTR-TOOL-ERR$ DUP IF S" error" 2SWAP JSON-KV-ESTR ELSE 2DROP THEN
    JSON-}
    JSON-OUTPUT-OK? 0= IF ANTR-S-CAPACITY EXIT THEN
    JSON-OUTPUT-RESULT NIP _ANTRTR-S @ ANTR-S.TOOL-OUTPUT-U !
    ANTR-S-OK ;

\ The runtime's result for the call at hand.  A failure goes to the model
\ as an error result, which it can read and answer.
: _ANTR-TOOL-RESULT  ( run-id name-a name-u value status queue context -- status )
    _ANTRTR-C ! DROP _ANTRTR-STATUS ! _ANTRTR-V !
    _ANTRTR-NU ! _ANTRTR-NA ! _ANTRTR-RUN !
    _ANTRTR-C @ ANTR-C.SESSION @ DUP 0= IF DROP ANTR-S-INVALID EXIT THEN
    DUP _ANTRTR-S ! ANTR-S.RUN-ID @ _ANTRTR-RUN @ <> IF ANTR-S-INVALID EXIT THEN
    _ANTRTR-S @ ANTR-S.TOOL-PENDING @ 0= IF ANTR-S-INVALID EXIT THEN
    _ANTRTR-S @ ANTR-S.RESULT-READY @ IF ANTR-S-INVALID EXIT THEN
    _ANTRTR-S @ ANTR-S.CAP @ CAP-ID
    _ANTRTR-NA @ _ANTRTR-NU @ STR-STR= 0= IF ANTR-S-INVALID EXIT THEN
    _ANTRTR-STATUS @ CBUS-RESULT-BEARING? IF
        _ANTRTR-V @ _ANTRTR-S @ ANTR-S.TOOL-OUT IVJSON-ENCODE-GROWN
        ?DUP IF NIP IVJSON-E-NOMEM = IF ANTR-S-NOMEM ELSE ANTR-S-CAPACITY THEN EXIT THEN
        _ANTRTR-S @ ANTR-S.TOOL-OUTPUT-U !
    ELSE
        _ANTRTR-STATUS @ _ANTRTR-S @ _ANTR-TOOL-STATUS-JSON ?DUP IF EXIT THEN
    THEN
    _ANTRTR-S @ ANTR-S.TOOL-OUTPUT _ANTRTR-S @ ANTR-S.TOOL-OUTPUT-U @
    _ANTRTR-STATUS @ CBUS-RESULT-BEARING? 0= _ANTRTR-S @ _ANT-RESULT+
    ?DUP IF EXIT THEN
    -1 _ANTRTR-S @ ANTR-S.RESULT-READY !
    AEV-TOOL-RESULT 0 0
    _ANTRTR-S @ ANTR-S.TOOL-OUTPUT _ANTRTR-S @ ANTR-S.TOOL-OUTPUT-U @
    _ANTRTR-C @ _ANTR-EMIT-STRING ;

\ =====================================================================
\  Polling
\ =====================================================================

VARIABLE _ANTRPOL-Q
VARIABLE _ANTRPOL-C
VARIABLE _ANTRPOL-S
VARIABLE _ANTRPOL-PUMP
VARIABLE _ANTRPF-STATUS
VARIABLE _ANTRPF-A
VARIABLE _ANTRPF-U

\ Fails the run with MESSAGE, drops its session, and answers STATUS.
: _ANTR-POLL-FAIL  ( status message-a message-u -- status )
    _ANTRPF-U ! _ANTRPF-A ! _ANTRPF-STATUS !
    _ANTRPF-A @ _ANTRPF-U @ _ANTRPOL-C @ _ANTR-MARK-ERROR DROP
    _ANTRPOL-C @ _ANTR-DROP-SESSION ?DUP IF EXIT THEN
    ANTR-STATE-IDLE _ANTRPOL-C @ ANTR-C.STATE !
    _ANTRPF-STATUS @ ;

: _ANTR-POLL-OPENING  ( -- status )
    _ANTRPOL-C @ ANTR-C.PORT @ NIO-OPEN-POLL DUP NIO-S-PENDING = IF
        DROP ANTR-S-OK EXIT
    THEN
    NIO-S-OK = IF
        ANTR-STATE-SENDING _ANTRPOL-C @ ANTR-C.STATE !
        ANTR-S-OK EXIT
    THEN
    ANTR-S-TRANSPORT S" Anthropic transport open failed" _ANTR-POLL-FAIL ;

: _ANTR-BEGIN-CLOSE  ( close-action -- status )
    _ANTRPOL-C @ ANTR-C.CLOSE-ACTION !
    ANTR-STATE-CLOSING _ANTRPOL-C @ ANTR-C.STATE !
    _ANTRPOL-C @ ANTR-C.PORT @ NIO-CLOSE-START _ANTR-CLOSE-RESULT ;

: _ANTR-POLL-SENDING  ( -- status )
    _ANTRPOL-C @ ANTR-C.PORT @ _ANTRPOL-S @ ANTR-S.REQUEST
    HREQ-SEND-STEP DUP HREQ-PUMP-DONE = IF
        DROP _ANTRPOL-S @ ANTR-S.REQUEST HREQ-CLEAR
        ANTR-STATE-RECEIVING _ANTRPOL-C @ ANTR-C.STATE !
        ANTR-S-OK EXIT
    THEN
    DUP HREQ-PUMP-IDLE = SWAP HREQ-PUMP-PROGRESS = OR IF
        ANTR-S-OK EXIT
    THEN
    _ANTRPOL-S @ ANTR-S.SEND-RETRIED @ 0= IF
        -1 _ANTRPOL-S @ ANTR-S.SEND-RETRIED !
        _ANTR-CLOSE-SEND-RETRY _ANTR-BEGIN-CLOSE EXIT
    THEN
    ANTR-S-TRANSPORT S" Anthropic request send failed" _ANTR-POLL-FAIL ;

: _ANTR-POLL-RETRY-WIRE  ( -- status )
    _ANTRPOL-S @ _ANTR-PREPARE-WIRE ?DUP IF
        S" Failed to rebuild the Anthropic request" _ANTR-POLL-FAIL EXIT
    THEN
    ANTR-S-OK ;

\ A run that cannot post its end drops its session quietly: the queue that
\ would carry the error is what failed.
: _ANTR-FINISH-FAIL  ( status -- status )
    >R _ANTRPOL-C @ _ANTR-DROP-SESSION ?DUP IF R> DROP EXIT THEN
    ANTR-STATE-IDLE _ANTRPOL-C @ ANTR-C.STATE ! R> ;

VARIABLE _ANTRI-T

\ The run's item: {"messages":[...]}, every message of the run.
: _ANTR-RUN-ITEM  ( session -- status )
    DUP ANTR-S.BODY DUP _ANTRI-T ! ANTG-CLEAR
    123 _ANTRI-T @ ANTG-CHAR >R
    ANT-RUN-ITEM$ _ANTRI-T @ ANTG-KEY R> OR >R
    ANTR-SESSION-RUN _ANTRI-T @ ANTG-APPEND R> OR >R
    125 _ANTRI-T @ ANTG-CHAR R> OR IF ANTR-S-NOMEM ELSE ANTR-S-OK THEN ;

\ The run's messages, which later turns send back, enter the model
\ context, then the run ends.
: _ANTR-FINISH-RUN  ( -- status )
    _ANTRPOL-S @ _ANT-ASSISTANT+ ?DUP IF
        S" Claude's reply could not be kept" _ANTR-POLL-FAIL EXIT
    THEN
    _ANTRPOL-S @ _ANTR-RUN-ITEM ?DUP IF
        S" Claude's reply could not be kept" _ANTR-POLL-FAIL EXIT
    THEN
    _ANTRPOL-S @ _ANTR-ENSURE-RUN-STARTED ?DUP IF _ANTR-FINISH-FAIL EXIT THEN
    AEV-CONTEXT-ITEM ANT-RUN-ITEM$ _ANTRPOL-S @ ANTR-S.BODY ANTG
    _ANTRPOL-C @ _ANTR-EMIT-STRING ?DUP IF _ANTR-FINISH-FAIL EXIT THEN
    AEV-MESSAGE-DONE 0 0 0 0 _ANTRPOL-C @ _ANTR-EMIT-STRING
    ?DUP IF _ANTR-FINISH-FAIL EXIT THEN
    AEV-RUN-DONE 0 0 0 0 _ANTRPOL-C @ _ANTR-EMIT-STRING
    ?DUP IF _ANTR-FINISH-FAIL EXIT THEN
    _ANTRPOL-C @ _ANTR-RELEASE-SESSION
    ANTR-STATE-IDLE _ANTRPOL-C @ ANTR-C.STATE !
    ANTR-S-OK ;

\ A response that stops for tool use joins the run, and its calls begin.
: _ANTR-BEGIN-TOOLS  ( -- status )
    _ANTRPOL-S @ _ANT-ASSISTANT+ ?DUP IF
        S" Claude's tool calls could not be kept" _ANTR-POLL-FAIL EXIT
    THEN
    -1 _ANTRPOL-S @ _ANT-CALL-SCAN NIP NIP DUP _ANTRPOL-S @ ANTR-S.CALLS-N !
    0= IF
        ANTR-S-PROTOCOL S" Claude stopped for a tool call it did not make"
        _ANTR-POLL-FAIL EXIT
    THEN
    0 _ANTRPOL-S @ ANTR-S.CALL-I !
    _ANTRPOL-S @ ANTR-S.RESULTS ANTG-ARRAY-EMPTY DROP
    _ANTRPOL-S @ _ANTR-NEXT-CALL ?DUP IF
        S" Claude's tool calls could not be answered" _ANTR-POLL-FAIL EXIT
    THEN
    ANTR-S-OK ;

: _ANTR-POLL-AFTER-RESPONSE-CLOSE  ( -- status )
    _ANTRPOL-S @ ANTR-S.HTTP-CODE @ 200 <> IF
        ANTR-S-PROTOCOL _ANTRPOL-S @ _ANTRA-HTTP _ANTR-POLL-FAIL EXIT
    THEN
    _ANTRPOL-S @ ANTR-S.STREAM-DONE @ 0= IF
        ANTR-S-PROTOCOL S" Anthropic stream ended before its message did"
        _ANTR-POLL-FAIL EXIT
    THEN
    _ANTRPOL-S @ ANTR-S.STOP @ CASE
        ANTEV-STOP-END-TURN OF _ANTR-FINISH-RUN ENDOF
        ANTEV-STOP-SEQUENCE OF _ANTR-FINISH-RUN ENDOF
        ANTEV-STOP-TOOL-USE OF _ANTR-BEGIN-TOOLS ENDOF
        ANTEV-STOP-REFUSAL OF
            ANTR-S-PROTOCOL _ANTRPOL-S @ _ANTRA-REFUSAL _ANTR-POLL-FAIL
        ENDOF
        ANTEV-STOP-MAX-TOKENS OF
            ANTR-S-PROTOCOL S" Claude's reply reached its output limit before it finished"
            _ANTR-POLL-FAIL
        ENDOF
        ANTEV-STOP-CONTEXT OF
            ANTR-S-PROTOCOL S" The conversation is longer than the model's context window"
            _ANTR-POLL-FAIL
        ENDOF
        >R ANTR-S-PROTOCOL S" Anthropic stopped the reply for a reason this provider does not handle"
        _ANTR-POLL-FAIL R>
    ENDCASE ;

: _ANTR-POLL-RESPONSE-DONE  ( -- status )
    _ANTRPOL-S @ ANTR-S.SSE SSE-EOF DROP
    _ANTR-CLOSE-RESPONSE _ANTR-BEGIN-CLOSE ;

: _ANTR-CLOSE-RESULT-R  ( nio-status -- status )
    DUP NIO-S-PENDING = IF DROP ANTR-S-OK EXIT THEN
    NIO-S-OK <> IF
        ANTR-S-TRANSPORT S" Anthropic transport close failed" _ANTR-POLL-FAIL EXIT
    THEN
    _ANTRPOL-C @ ANTR-C.CLOSE-ACTION @
    _ANTR-CLOSE-NONE _ANTRPOL-C @ ANTR-C.CLOSE-ACTION !
    DUP _ANTR-CLOSE-RESPONSE = IF
        DROP _ANTR-POLL-AFTER-RESPONSE-CLOSE EXIT
    THEN
    _ANTR-CLOSE-SEND-RETRY = IF
        _ANTR-POLL-RETRY-WIRE EXIT
    THEN
    ANTR-S-TRANSPORT S" Anthropic close completed without a continuation"
    _ANTR-POLL-FAIL ;

' _ANTR-CLOSE-RESULT-R IS _ANTR-CLOSE-RESULT

\ Shows the text the stream brought since the last poll, as one event.
: _ANTR-FLUSH-TEXT  ( session -- status )
    DUP ANTR-S.PENDING ANTG.U @ 0= IF DROP ANTR-S-OK EXIT THEN
    >R AEV-TEXT-DELTA 0 0 R@ ANTR-S.PENDING ANTG
    R@ ANTR-S.CONTEXT @ _ANTR-EMIT-STRING
    R> ANTR-S.PENDING ANTG-CLEAR ;

: _ANTR-POLL-CLOSING  ( -- status )
    _ANTRPOL-C @ ANTR-C.PORT @ NIO-CLOSE-POLL _ANTR-CLOSE-RESULT ;

: _ANTR-POLL-RECEIVING  ( -- status )
    _ANTRPOL-S @ DUP ANTR-S.HTTP
    _ANTRPOL-C @ ANTR-C.PORT @ ROT ANTR-S.RECV
    ANTR-RECV-CAPACITY HSTR-PUMP
    _ANTRPOL-PUMP !
    _ANTRPOL-PUMP @ _ANTRPOL-C @ ANTR-C.LAST-STATUS !
    _ANTRPOL-C @ ANTR-C.STATE @ ANTR-STATE-ERROR = IF
        _ANTRPOL-C @ _ANTR-DROP-SESSION ?DUP IF EXIT THEN
        ANTR-STATE-IDLE _ANTRPOL-C @ ANTR-C.STATE !
        ANTR-S-PROTOCOL EXIT
    THEN
    _ANTRPOL-S @ _ANTR-FLUSH-TEXT IF
        ANTR-S-PROTOCOL S" Claude's reply could not be shown" _ANTR-POLL-FAIL EXIT
    THEN
    _ANTRPOL-PUMP @ DUP HSTR-PUMP-IDLE =
    SWAP HSTR-PUMP-PROGRESS = OR IF ANTR-S-OK EXIT THEN
    _ANTRPOL-PUMP @ HSTR-PUMP-DONE <> IF
        _ANTRPOL-PUMP @ HSTR-PUMP-PARSER-ERROR = IF
            ANTR-S-PROTOCOL S" Anthropic response parser failed"
        ELSE
            ANTR-S-TRANSPORT S" Anthropic transport failed"
        THEN
        _ANTR-POLL-FAIL EXIT
    THEN
    _ANTR-POLL-RESPONSE-DONE ;

: _ANTR-POLL-WAITING  ( -- status )
    _ANTRPOL-S @ ANTR-S.RESULT-READY @ 0= IF ANTR-S-OK EXIT THEN
    0 _ANTRPOL-S @ ANTR-S.TOOL-PENDING !
    0 _ANTRPOL-S @ ANTR-S.RESULT-READY !
    1 _ANTRPOL-S @ ANTR-S.CALL-I +!
    _ANTRPOL-S @ _ANTR-NEXT-CALL ?DUP IF
        S" Failed to continue after the tool results" _ANTR-POLL-FAIL EXIT
    THEN
    ANTR-S-OK ;

: _ANTR-POLL  ( queue context -- status )
    _ANTRPOL-C ! _ANTRPOL-Q !
    _ANTRPOL-C @ ANTR-C.SESSION @ DUP 0= IF DROP ANTR-S-OK EXIT THEN
    _ANTRPOL-S !
    _ANTRPOL-C @ ANTR-C.STATE @ CASE
        ANTR-STATE-OPENING OF _ANTR-POLL-OPENING ENDOF
        ANTR-STATE-CLOSING OF _ANTR-POLL-CLOSING ENDOF
        ANTR-STATE-ERROR OF ANTR-S-TRANSPORT ENDOF
        ANTR-STATE-WAITING-TOOL OF _ANTR-POLL-WAITING ENDOF
        ANTR-STATE-SENDING OF _ANTR-POLL-SENDING ENDOF
        ANTR-STATE-RECEIVING OF _ANTR-POLL-RECEIVING ENDOF
        >R ANTR-S-OK R>
    ENDCASE ;

\ The input a turn with PROMPT, REFERENCE and no history takes, and the
\ room for it, which only memory bounds.
: _ANTR-INPUT  ( prompt-a prompt-u reference-a reference-u context -- used capacity )
    DROP ANT-TURN-RUN-U -1 ;

\ =====================================================================
\  The provider
\ =====================================================================

: ANTHROPIC-PROVIDER-CONFIG  ( provider -- config | 0 )
    DUP 0= IF EXIT THEN APROV.CONTEXT @ ANTR-C.CONFIG ;

\ The designator that configures a copy of the provider's configuration
\ for a turn that names its model: ( designation config context -- status ),
\ an ARSET- status.
: ANTHROPIC-PROVIDER-DESIGNATOR!  ( designator context provider -- )
    APROV.CONTEXT @ >R
    R@ ANTR-C.DESIGNATE-CONTEXT ! R> ANTR-C.DESIGNATE-XT ! ;

: ANTHROPIC-PROVIDER-FREE  ( provider -- )
    DUP 0= IF DROP EXIT THEN
    DUP APROV.CONTEXT @ ?DUP IF
        DUP ANTR-C.SESSION @ IF
            DUP _ANTR-DROP-SESSION IF 2DROP EXIT THEN
        THEN
        DUP ANTR-C.EVENT AEV-FREE
        DUP ANTR-C.CONFIG ANTC-FREE
        DUP ANTHROPIC-PROVIDER-CONTEXT-SIZE 0 FILL FREE
    THEN
    FREE ;

VARIABLE _ANTRNEW-CONFIG
VARIABLE _ANTRNEW-AUTH
VARIABLE _ANTRNEW-PORT
VARIABLE _ANTRNEW-P
VARIABLE _ANTRNEW-C

: ANTHROPIC-PROVIDER-NEW  ( config auth port -- provider status )
    _ANTRNEW-PORT ! _ANTRNEW-AUTH ! _ANTRNEW-CONFIG !
    0 _ANTRNEW-P ! 0 _ANTRNEW-C !
    _ANTRNEW-AUTH @ 0= IF 0 ANTR-S-AUTH EXIT THEN
    AGENT-PROVIDER-SIZE ALLOCATE
    DUP IF 2DROP 0 ANTR-S-NOMEM EXIT THEN
    DROP DUP _ANTRNEW-P ! APROV-INIT
    ANTHROPIC-PROVIDER-CONTEXT-SIZE ALLOCATE
    DUP IF 2DROP _ANTRNEW-P @ FREE 0 ANTR-S-NOMEM EXIT THEN
    DROP DUP _ANTRNEW-C ! ANTHROPIC-PROVIDER-CONTEXT-SIZE 0 FILL
    _ANTRNEW-P @ _ANTRNEW-C @ ANTR-C.PROVIDER !
    _ANTRNEW-PORT @ _ANTRNEW-C @ ANTR-C.PORT !
    _ANTRNEW-CONFIG @ ?DUP IF
        _ANTRNEW-C @ ANTR-C.CONFIG ANTC-COPY IF
            _ANTRNEW-C @ ANTR-C.CONFIG ANTC-FREE
            _ANTRNEW-C @ FREE _ANTRNEW-P @ FREE 0 ANTR-S-NOMEM EXIT
        THEN
    ELSE
        _ANTRNEW-C @ ANTR-C.CONFIG ANTC-INIT
    THEN
    _ANTRNEW-C @ ANTR-C.EVENT AEV-INIT
    _ANTRNEW-C @ _ANTRNEW-P @ APROV.CONTEXT !
    _ANTRNEW-AUTH @ _ANTRNEW-P @ APROV.AUTH !
    ANTHROPIC-PROVIDER-ID$ _ANTRNEW-P @ APROV.ID-U ! _ANTRNEW-P @ APROV.ID-A !
    APROV-PF-REMOTE _ANTRNEW-P @ APROV.FLAGS !
    APROV-F-STREAMING APROV-F-TOOLS OR APROV-F-CANCEL OR APROV-F-AUTH OR
    APROV-F-CONTEXT OR
    _ANTRNEW-P @ APROV.FEATURES !
    ['] _ANTR-CONNECT _ANTRNEW-P @ APROV.CONNECT-XT !
    ['] _ANTR-DISCONNECT _ANTRNEW-P @ APROV.DISCONNECT-XT !
    ['] _ANTR-START _ANTRNEW-P @ APROV.START-XT !
    ['] _ANTR-CANCEL _ANTRNEW-P @ APROV.CANCEL-XT !
    ['] _ANTR-POLL _ANTRNEW-P @ APROV.POLL-XT !
    ['] _ANTR-TOOL-RESULT _ANTRNEW-P @ APROV.TOOL-RESULT-XT !
    ['] ANTHROPIC-PROVIDER-FREE _ANTRNEW-P @ APROV.FREE-XT !
    ['] _ANTR-INPUT _ANTRNEW-P @ APROV.INPUT-XT !
    _ANTRNEW-P @ ANTR-S-OK ;
