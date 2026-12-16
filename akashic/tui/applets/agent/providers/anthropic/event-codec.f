\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  event-codec.f - Anthropic Messages streaming event decoder
\ =====================================================================
\  ANTEV-PARSE reads one server-sent event's data, a JSON object whose
\  "type" names the event, into a descriptor.  Strings come back as spans
\  of the event's own text: a string's body between its quotes, still
\  escaped as the API sent it, and an object's whole text.  The spans
\  borrow the data, so a caller uses them before the event's buffer is
\  reused, as the SSE callback does.  No field is copied, so a thinking
\  block's signature, however long, never meets a fixed buffer.
\
\  The events: message_start, content_block_start, content_block_delta,
\  content_block_stop, message_delta, message_stop, ping and error.  Any
\  other type parses as ANTEV-K-UNKNOWN, which a reader ignores, as the
\  API's versioning policy asks.
\ =====================================================================

PROVIDED akashic-ant-event-codec

REQUIRE ../../../../../utils/json.f
REQUIRE ../../../../../utils/string.f

0 CONSTANT ANTEV-K-UNKNOWN
1 CONSTANT ANTEV-K-MESSAGE-START
2 CONSTANT ANTEV-K-BLOCK-START
3 CONSTANT ANTEV-K-BLOCK-DELTA
4 CONSTANT ANTEV-K-BLOCK-STOP
5 CONSTANT ANTEV-K-MESSAGE-DELTA
6 CONSTANT ANTEV-K-MESSAGE-STOP
7 CONSTANT ANTEV-K-PING
8 CONSTANT ANTEV-K-ERROR

\ A content block's type.
0 CONSTANT ANTEV-B-OTHER
1 CONSTANT ANTEV-B-TEXT
2 CONSTANT ANTEV-B-THINKING
3 CONSTANT ANTEV-B-REDACTED
4 CONSTANT ANTEV-B-TOOL-USE
5 CONSTANT ANTEV-B-FALLBACK

\ A delta's type.
0 CONSTANT ANTEV-D-OTHER
1 CONSTANT ANTEV-D-TEXT
2 CONSTANT ANTEV-D-THINKING
3 CONSTANT ANTEV-D-SIGNATURE
4 CONSTANT ANTEV-D-INPUT-JSON

\ Why the message stopped; NONE until a message_delta says.
0 CONSTANT ANTEV-STOP-NONE
1 CONSTANT ANTEV-STOP-END-TURN
2 CONSTANT ANTEV-STOP-MAX-TOKENS
3 CONSTANT ANTEV-STOP-SEQUENCE
4 CONSTANT ANTEV-STOP-TOOL-USE
5 CONSTANT ANTEV-STOP-PAUSE-TURN
6 CONSTANT ANTEV-STOP-REFUSAL
7 CONSTANT ANTEV-STOP-CONTEXT
8 CONSTANT ANTEV-STOP-OTHER

0 CONSTANT ANTEV-S-OK
1 CONSTANT ANTEV-S-INVALID
2 CONSTANT ANTEV-S-FIELD
3 CONSTANT ANTEV-S-TYPE

  0 CONSTANT _ANTEV-KIND
  8 CONSTANT _ANTEV-INDEX
 16 CONSTANT _ANTEV-BLOCK-TYPE
 24 CONSTANT _ANTEV-DELTA-TYPE
 32 CONSTANT _ANTEV-STOP
 40 CONSTANT _ANTEV-BLOCK-A
 48 CONSTANT _ANTEV-BLOCK-U
 56 CONSTANT _ANTEV-VALUE-A
 64 CONSTANT _ANTEV-VALUE-U
 72 CONSTANT _ANTEV-DETAILS-A
 80 CONSTANT _ANTEV-DETAILS-U
 88 CONSTANT _ANTEV-ERROR-TYPE-A
 96 CONSTANT _ANTEV-ERROR-TYPE-U
104 CONSTANT _ANTEV-MESSAGE-A
112 CONSTANT _ANTEV-MESSAGE-U
120 CONSTANT _ANTEV-MODEL-A
128 CONSTANT _ANTEV-MODEL-U
136 CONSTANT ANTHROPIC-EVENT-SIZE

: ANTEV.KIND        ( event -- a ) _ANTEV-KIND + ;
: ANTEV.INDEX       ( event -- a ) _ANTEV-INDEX + ;
: ANTEV.BLOCK-TYPE  ( event -- a ) _ANTEV-BLOCK-TYPE + ;
: ANTEV.DELTA-TYPE  ( event -- a ) _ANTEV-DELTA-TYPE + ;
: ANTEV.STOP        ( event -- a ) _ANTEV-STOP + ;
: ANTEV.BLOCK-A     ( event -- a ) _ANTEV-BLOCK-A + ;
: ANTEV.BLOCK-U     ( event -- a ) _ANTEV-BLOCK-U + ;
: ANTEV.VALUE-A     ( event -- a ) _ANTEV-VALUE-A + ;
: ANTEV.VALUE-U     ( event -- a ) _ANTEV-VALUE-U + ;
: ANTEV.DETAILS-A   ( event -- a ) _ANTEV-DETAILS-A + ;
: ANTEV.DETAILS-U   ( event -- a ) _ANTEV-DETAILS-U + ;
: ANTEV.ERROR-TYPE-A ( event -- a ) _ANTEV-ERROR-TYPE-A + ;
: ANTEV.ERROR-TYPE-U ( event -- a ) _ANTEV-ERROR-TYPE-U + ;
: ANTEV.MESSAGE-A   ( event -- a ) _ANTEV-MESSAGE-A + ;
: ANTEV.MESSAGE-U   ( event -- a ) _ANTEV-MESSAGE-U + ;
: ANTEV.MODEL-A     ( event -- a ) _ANTEV-MODEL-A + ;
: ANTEV.MODEL-U     ( event -- a ) _ANTEV-MODEL-U + ;

\ A content_block_start's whole block, as an object's text.
: ANTEV-BLOCK  ( event -- addr len ) DUP ANTEV.BLOCK-A @ SWAP ANTEV.BLOCK-U @ ;
\ A delta's text, thinking, signature or partial JSON: an escaped body.
: ANTEV-VALUE  ( event -- addr len ) DUP ANTEV.VALUE-A @ SWAP ANTEV.VALUE-U @ ;
\ A message_delta's stop_details object, or 0 0 when it is null or absent.
: ANTEV-DETAILS  ( event -- addr len )
    DUP ANTEV.DETAILS-A @ SWAP ANTEV.DETAILS-U @ ;
\ An error event's error type and message: escaped bodies.
: ANTEV-ERROR-TYPE  ( event -- addr len )
    DUP ANTEV.ERROR-TYPE-A @ SWAP ANTEV.ERROR-TYPE-U @ ;
: ANTEV-MESSAGE  ( event -- addr len )
    DUP ANTEV.MESSAGE-A @ SWAP ANTEV.MESSAGE-U @ ;
\ The model message_start names: an escaped body.
: ANTEV-MODEL  ( event -- addr len ) DUP ANTEV.MODEL-A @ SWAP ANTEV.MODEL-U @ ;

: ANTEV-INIT  ( event -- ) ANTHROPIC-EVENT-SIZE 0 FILL ;

VARIABLE _ANTE-A
VARIABLE _ANTE-U
VARIABLE _ANTE-E
VARIABLE _ANTE-VA
VARIABLE _ANTE-VU
VARIABLE _ANTE-FOUND
VARIABLE _ANTE-IOR

\ The value of OBJECT's field KEY: its span and found, or 0 0 0 when the
\ object lacks it.  A duplicated or unreadable field is FIELD.
: _ANTE-FIELD  ( object-a object-u key-a key-u -- value-a value-u found status )
    JSON-FIELD _ANTE-IOR ! _ANTE-FOUND ! _ANTE-VU ! _ANTE-VA !
    _ANTE-IOR @ IF 0 0 0 ANTEV-S-FIELD EXIT THEN
    _ANTE-VA @ _ANTE-VU @ _ANTE-FOUND @ ANTEV-S-OK ;

\ The body of OBJECT's string field KEY, which it must have.
: ANTEV-STRING-FIELD  ( object-a object-u key-a key-u -- body-a body-u status )
    _ANTE-FIELD ?DUP IF NIP NIP NIP 0 0 ROT EXIT THEN
    0= IF 2DROP 0 0 ANTEV-S-FIELD EXIT THEN
    2DUP JSON-STRING? 0= IF 2DROP 0 0 ANTEV-S-TYPE EXIT THEN
    JSON-GET-STRING ANTEV-S-OK ;

\ The body of OBJECT's string field KEY, or 0 0 when it lacks it or the
\ field is null.
: ANTEV-STRING-FIELD?  ( object-a object-u key-a key-u -- body-a body-u status )
    _ANTE-FIELD ?DUP IF NIP NIP NIP 0 0 ROT EXIT THEN
    0= IF 2DROP 0 0 ANTEV-S-OK EXIT THEN
    2DUP JSON-NULL? IF 2DROP 0 0 ANTEV-S-OK EXIT THEN
    2DUP JSON-STRING? 0= IF 2DROP 0 0 ANTEV-S-TYPE EXIT THEN
    JSON-GET-STRING ANTEV-S-OK ;

\ OBJECT's object field KEY, which it must have.
: ANTEV-OBJECT-FIELD  ( object-a object-u key-a key-u -- value-a value-u status )
    _ANTE-FIELD ?DUP IF NIP NIP NIP 0 0 ROT EXIT THEN
    0= IF 2DROP 0 0 ANTEV-S-FIELD EXIT THEN
    2DUP JSON-OBJECT? 0= IF 2DROP 0 0 ANTEV-S-TYPE EXIT THEN
    ANTEV-S-OK ;

\ The event's "index", which it must have.
: _ANTE-INDEX  ( -- status )
    _ANTE-A @ _ANTE-U @ S" index" _ANTE-FIELD ?DUP IF NIP NIP NIP EXIT THEN
    0= IF 2DROP ANTEV-S-FIELD EXIT THEN
    2DUP JSON-NUMBER? 0= IF 2DROP ANTEV-S-TYPE EXIT THEN
    JSON-GET-NUMBER DUP 0< IF DROP ANTEV-S-TYPE EXIT THEN
    _ANTE-E @ ANTEV.INDEX ! ANTEV-S-OK ;

: _ANTE-KIND  ( addr len -- kind )
    2DUP S" content_block_delta" STR-STR= IF 2DROP ANTEV-K-BLOCK-DELTA EXIT THEN
    2DUP S" content_block_start" STR-STR= IF 2DROP ANTEV-K-BLOCK-START EXIT THEN
    2DUP S" content_block_stop" STR-STR= IF 2DROP ANTEV-K-BLOCK-STOP EXIT THEN
    2DUP S" message_start" STR-STR= IF 2DROP ANTEV-K-MESSAGE-START EXIT THEN
    2DUP S" message_delta" STR-STR= IF 2DROP ANTEV-K-MESSAGE-DELTA EXIT THEN
    2DUP S" message_stop" STR-STR= IF 2DROP ANTEV-K-MESSAGE-STOP EXIT THEN
    2DUP S" ping" STR-STR= IF 2DROP ANTEV-K-PING EXIT THEN
    S" error" STR-STR= IF ANTEV-K-ERROR ELSE ANTEV-K-UNKNOWN THEN ;

: _ANTE-BLOCK-TYPE  ( addr len -- type )
    2DUP S" text" STR-STR= IF 2DROP ANTEV-B-TEXT EXIT THEN
    2DUP S" thinking" STR-STR= IF 2DROP ANTEV-B-THINKING EXIT THEN
    2DUP S" redacted_thinking" STR-STR= IF 2DROP ANTEV-B-REDACTED EXIT THEN
    2DUP S" tool_use" STR-STR= IF 2DROP ANTEV-B-TOOL-USE EXIT THEN
    S" fallback" STR-STR= IF ANTEV-B-FALLBACK ELSE ANTEV-B-OTHER THEN ;

: _ANTE-DELTA-TYPE  ( addr len -- type )
    2DUP S" text_delta" STR-STR= IF 2DROP ANTEV-D-TEXT EXIT THEN
    2DUP S" thinking_delta" STR-STR= IF 2DROP ANTEV-D-THINKING EXIT THEN
    2DUP S" signature_delta" STR-STR= IF 2DROP ANTEV-D-SIGNATURE EXIT THEN
    S" input_json_delta" STR-STR= IF ANTEV-D-INPUT-JSON ELSE ANTEV-D-OTHER THEN ;

: _ANTE-STOP  ( addr len -- stop )
    2DUP S" end_turn" STR-STR= IF 2DROP ANTEV-STOP-END-TURN EXIT THEN
    2DUP S" tool_use" STR-STR= IF 2DROP ANTEV-STOP-TOOL-USE EXIT THEN
    2DUP S" max_tokens" STR-STR= IF 2DROP ANTEV-STOP-MAX-TOKENS EXIT THEN
    2DUP S" stop_sequence" STR-STR= IF 2DROP ANTEV-STOP-SEQUENCE EXIT THEN
    2DUP S" refusal" STR-STR= IF 2DROP ANTEV-STOP-REFUSAL EXIT THEN
    2DUP S" pause_turn" STR-STR= IF 2DROP ANTEV-STOP-PAUSE-TURN EXIT THEN
    S" model_context_window_exceeded" STR-STR= IF
        ANTEV-STOP-CONTEXT
    ELSE
        ANTEV-STOP-OTHER
    THEN ;

VARIABLE _ANTE-OA
VARIABLE _ANTE-OU

: _ANTE-MESSAGE-START  ( -- status )
    _ANTE-A @ _ANTE-U @ S" message" ANTEV-OBJECT-FIELD ?DUP IF NIP NIP EXIT THEN
    S" model" ANTEV-STRING-FIELD? ?DUP IF NIP NIP EXIT THEN
    _ANTE-E @ ANTEV.MODEL-U ! _ANTE-E @ ANTEV.MODEL-A ! ANTEV-S-OK ;

: _ANTE-BLOCK-START  ( -- status )
    _ANTE-INDEX ?DUP IF EXIT THEN
    _ANTE-A @ _ANTE-U @ S" content_block" ANTEV-OBJECT-FIELD ?DUP IF NIP NIP EXIT THEN
    JSON-VALUE-SPAN 2DUP _ANTE-E @ ANTEV.BLOCK-U ! _ANTE-E @ ANTEV.BLOCK-A !
    S" type" ANTEV-STRING-FIELD ?DUP IF NIP NIP EXIT THEN
    _ANTE-BLOCK-TYPE _ANTE-E @ ANTEV.BLOCK-TYPE ! ANTEV-S-OK ;

: _ANTE-DELTA-FIELD  ( type -- addr len )
    CASE
        ANTEV-D-TEXT OF S" text" ENDOF
        ANTEV-D-THINKING OF S" thinking" ENDOF
        ANTEV-D-SIGNATURE OF S" signature" ENDOF
        ANTEV-D-INPUT-JSON OF S" partial_json" ENDOF
        >R 0 0 R>
    ENDCASE ;

: _ANTE-BLOCK-DELTA  ( -- status )
    _ANTE-INDEX ?DUP IF EXIT THEN
    _ANTE-A @ _ANTE-U @ S" delta" ANTEV-OBJECT-FIELD ?DUP IF NIP NIP EXIT THEN
    _ANTE-OU ! _ANTE-OA !
    _ANTE-OA @ _ANTE-OU @ S" type" ANTEV-STRING-FIELD ?DUP IF NIP NIP EXIT THEN
    _ANTE-DELTA-TYPE DUP _ANTE-E @ ANTEV.DELTA-TYPE !
    DUP ANTEV-D-OTHER = IF DROP ANTEV-S-OK EXIT THEN
    _ANTE-DELTA-FIELD _ANTE-OA @ _ANTE-OU @ 2SWAP ANTEV-STRING-FIELD
    ?DUP IF NIP NIP EXIT THEN
    _ANTE-E @ ANTEV.VALUE-U ! _ANTE-E @ ANTEV.VALUE-A ! ANTEV-S-OK ;

: _ANTE-MESSAGE-DELTA  ( -- status )
    _ANTE-A @ _ANTE-U @ S" delta" ANTEV-OBJECT-FIELD ?DUP IF NIP NIP EXIT THEN
    _ANTE-OU ! _ANTE-OA !
    _ANTE-OA @ _ANTE-OU @ S" stop_reason" ANTEV-STRING-FIELD? ?DUP IF NIP NIP EXIT THEN
    DUP IF _ANTE-STOP ELSE 2DROP ANTEV-STOP-NONE THEN
    _ANTE-E @ ANTEV.STOP !
    _ANTE-OA @ _ANTE-OU @ S" stop_details" _ANTE-FIELD ?DUP IF NIP NIP NIP EXIT THEN
    0= IF 2DROP ANTEV-S-OK EXIT THEN
    2DUP JSON-NULL? IF 2DROP ANTEV-S-OK EXIT THEN
    2DUP JSON-OBJECT? 0= IF 2DROP ANTEV-S-TYPE EXIT THEN
    JSON-VALUE-SPAN _ANTE-E @ ANTEV.DETAILS-U ! _ANTE-E @ ANTEV.DETAILS-A !
    ANTEV-S-OK ;

: _ANTE-ERROR  ( -- status )
    _ANTE-A @ _ANTE-U @ S" error" ANTEV-OBJECT-FIELD ?DUP IF NIP NIP EXIT THEN
    _ANTE-OU ! _ANTE-OA !
    _ANTE-OA @ _ANTE-OU @ S" type" ANTEV-STRING-FIELD? ?DUP IF NIP NIP EXIT THEN
    _ANTE-E @ ANTEV.ERROR-TYPE-U ! _ANTE-E @ ANTEV.ERROR-TYPE-A !
    _ANTE-OA @ _ANTE-OU @ S" message" ANTEV-STRING-FIELD? ?DUP IF NIP NIP EXIT THEN
    _ANTE-E @ ANTEV.MESSAGE-U ! _ANTE-E @ ANTEV.MESSAGE-A ! ANTEV-S-OK ;

\ Reads the event in JSON into EVENT.  The JSON is checked against its
\ own length, not the process-wide document limit, since one event can
\ carry a long signature.
: ANTEV-PARSE  ( json-a json-u event -- status )
    _ANTE-E ! _ANTE-U ! _ANTE-A !
    _ANTE-E @ 0= IF ANTEV-S-INVALID EXIT THEN
    _ANTE-E @ ANTEV-INIT
    _ANTE-A @ _ANTE-U @ DUP JSON-VALID-LIMIT? 0= IF ANTEV-S-INVALID EXIT THEN
    _ANTE-A @ _ANTE-U @ JSON-OBJECT? 0= IF ANTEV-S-TYPE EXIT THEN
    _ANTE-A @ _ANTE-U @ S" type" ANTEV-STRING-FIELD ?DUP IF NIP NIP EXIT THEN
    _ANTE-KIND DUP _ANTE-E @ ANTEV.KIND !
    CASE
        ANTEV-K-MESSAGE-START OF _ANTE-MESSAGE-START ENDOF
        ANTEV-K-BLOCK-START OF _ANTE-BLOCK-START ENDOF
        ANTEV-K-BLOCK-DELTA OF _ANTE-BLOCK-DELTA ENDOF
        ANTEV-K-BLOCK-STOP OF _ANTE-INDEX ENDOF
        ANTEV-K-MESSAGE-DELTA OF _ANTE-MESSAGE-DELTA ENDOF
        ANTEV-K-ERROR OF _ANTE-ERROR ENDOF
        >R ANTEV-S-OK R>
    ENDCASE ;
