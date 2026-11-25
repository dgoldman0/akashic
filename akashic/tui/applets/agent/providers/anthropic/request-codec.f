\ =====================================================================
\  request-codec.f - Anthropic Messages request JSON projection
\ =====================================================================
\  This provider-specific codec writes a Messages request: the model and
\  its options, the native Agent tool catalog as client tools, and the
\  conversation.  It owns no credential, socket, parser or UI.
\
\  A completed run of this provider leaves the exact messages it sent and
\  received in the model context as one provider item, named
\  ANT-RUN-ITEM$, whose data is {"messages":[...]}.  Later turns send
\  those messages back unchanged, thinking blocks and their signatures
\  included, since the API checks that a thinking block's conversation
\  is the one that produced it.  A run without such an item, one another
\  provider ran or one a scoped history disclosed, goes as its plain user
\  and assistant text.  Tool calls and results outside this provider's
\  items are never sent.
\ =====================================================================

PROVIDED akashic-ant-request

REQUIRE config.f
REQUIRE ../../turn-request.f
REQUIRE ../../tool-gateway.f
REQUIRE ../../tool-wire.f
REQUIRE ../../../../../interop/codecs/json-schema.f
REQUIRE ../../../../../utils/json.f

0 CONSTANT ANTREQ-S-OK
1 CONSTANT ANTREQ-S-INVALID
2 CONSTANT ANTREQ-S-CAPACITY
3 CONSTANT ANTREQ-S-SCHEMA
4 CONSTANT ANTREQ-S-TOOLS

\ The name of the provider item that holds a run's messages.
: ANT-RUN-ITEM$  ( -- addr len ) S" messages" ;

VARIABLE _ANTB-CONFIG
VARIABLE _ANTB-GATEWAY
VARIABLE _ANTB-BUFFER
VARIABLE _ANTB-CAPACITY
VARIABLE _ANTB-ERROR
VARIABLE _ANTB-CAP
CREATE _ANTB-TOOL-NAME ATOOL-WIRE-NAME-CAPACITY ALLOT

\ Records the first failure.  CAPACITY is kept for output that did not
\ fit, which _ANTB-END reports with the length it needs, so a tool name
\ that does not fit its buffer is recorded as a TOOLS failure.
: _ANTB-FAIL  ( status -- )
    DUP ANTREQ-S-CAPACITY = IF DROP ANTREQ-S-TOOLS THEN
    _ANTB-ERROR @ 0= IF _ANTB-ERROR ! ELSE DROP THEN ;

: _ANTB-BEGIN  ( -- )
    0 _ANTB-ERROR !
    JSON-BUILD-RESET
    _ANTB-BUFFER @ _ANTB-CAPACITY @ JSON-SET-OUTPUT ;

\ The length written and OK; or, when the output did not fit, the length
\ it needs and CAPACITY.  Output that failed with room to spare nested too
\ deep, and is INVALID.
: _ANTB-END  ( -- length status )
    _ANTB-ERROR @ ?DUP IF 0 SWAP EXIT THEN
    JSON-OUTPUT-OK? IF JSON-OUTPUT-RESULT NIP ANTREQ-S-OK EXIT THEN
    JSON-OUTPUT-NEED DUP _ANTB-CAPACITY @ > IF ANTREQ-S-CAPACITY EXIT THEN
    DROP 0 ANTREQ-S-INVALID ;

\ Whether the output named is unusable: a capacity below zero, or a
\ capacity with no buffer.  0 0 is no buffer, to measure.
: _ANTB-OUTPUT-BAD?  ( -- flag )
    _ANTB-CAPACITY @ 0< _ANTB-BUFFER @ 0= _ANTB-CAPACITY @ 0<> AND OR ;

VARIABLE _ANTB-EA
VARIABLE _ANTB-EU

\ Writes each element of the JSON array at ARRAY as it is, walking it once.
: _ANTB-WRITE-ELEMENTS  ( array-a array-u -- )
    JSON-ENTER _ANTB-EU ! _ANTB-EA !
    _ANTB-EU @ 0= IF EXIT THEN
    _ANTB-EA @ C@ 93 = IF EXIT THEN
    BEGIN
        _ANTB-EA @ _ANTB-EU @ JSON-VALUE-SPAN JSON-RAW
        _ANTB-EA @ _ANTB-EU @ JSON-NEXT >R _ANTB-EU ! _ANTB-EA ! R>
    0= UNTIL ;

\ =====================================================================
\  Tools
\ =====================================================================

\ A client tool: its wire name, its description, and its input schema.
\ Strict tool use is not asked for, since a strict schema may carry no
\ numeric or length bound and the catalog's schemas do; the provider
\ checks each call's input against the capability's schema itself.
: _ANTB-TOOL-WRITE  ( cap -- )
    _ANTB-CAP !
    _ANTB-CAP @ _ANTB-TOOL-NAME ATOOL-WIRE-NAME-CAPACITY ATOOL-WIRE-NAME
    DUP IF NIP _ANTB-FAIL EXIT THEN DROP
    JSON-{
    S" name" JSON-KEY: _ANTB-TOOL-NAME SWAP JSON-ESTR
    _ANTB-CAP @ CAP.DESC-U @ IF
        S" description" JSON-KEY:
        _ANTB-CAP @ DUP CAP.DESC-A @ SWAP CAP.DESC-U @ JSON-ESTR
    ELSE
        _ANTB-CAP @ CAP.TITLE-U @ IF
            S" description" JSON-KEY:
            _ANTB-CAP @ DUP CAP.TITLE-A @ SWAP CAP.TITLE-U @ JSON-ESTR
        THEN
    THEN
    S" input_schema" JSON-KEY:
    _ANTB-CAP @ CAP.IN-SCHEMA @ CSJSON-STRUCTURAL-INPUT-WRITE
    ?DUP IF DROP ANTREQ-S-SCHEMA _ANTB-FAIL THEN
    JSON-} ;

: _ANTB-TOOLS?  ( -- flag )
    ANTC-F-TOOLS _ANTB-CONFIG @ ANTC-FLAG?
    _ANTB-GATEWAY @ 0<> AND
    _ANTB-GATEWAY @ ?DUP IF ATOOLG-TOOL-N 0> ELSE 0 THEN AND ;

\ The tools, in the gateway's order, which stays the same for a whole
\ conversation unless its catalog changes; the model chooses whether to
\ call one, and may call several at once.
: _ANTB-WRITE-TOOLS  ( -- )
    _ANTB-TOOLS? 0= IF EXIT THEN
    _ANTB-GATEWAY @ ATOOLG-REFRESH ?DUP IF
        DROP ANTREQ-S-TOOLS _ANTB-FAIL EXIT
    THEN
    S" tools" JSON-KEY: JSON-[
    _ANTB-GATEWAY @ ATOOLG-TOOL-N 0 ?DO
        I _ANTB-GATEWAY @ ATOOLG-TOOL-NTH _ANTB-TOOL-WRITE
        _ANTB-ERROR @ IF LEAVE THEN
    LOOP
    JSON-]
    S" tool_choice" JSON-KEY: JSON-{ S" type" S" auto" JSON-KV-ESTR JSON-} ;

\ =====================================================================
\  History
\ =====================================================================

VARIABLE _ANTH-TURN
VARIABLE _ANTH-CTX
VARIABLE _ANTH-N
VARIABLE _ANTH-PA
VARIABLE _ANTH-PU

\ Whether ITEM is this provider's record of a run's messages.
: _ANTH-RUN-ITEM?  ( item -- flag )
    DUP ACTXI.KIND @ ACTX-K-PROVIDER <> IF DROP 0 EXIT THEN
    DUP ACTXI-SOURCE-TEXT _ANTH-PA @ _ANTH-PU @ STR-STR= 0= IF DROP 0 EXIT THEN
    ACTXI-NAME-TEXT ANT-RUN-ITEM$ STR-STR= ;

\ Whether run RUN has this provider's record among the turn's history.
: _ANTH-RUN-KEPT?  ( run -- flag )
    _ANTH-N @ 0 ?DO
        I _ANTH-CTX @ ACTX-NTH DUP _ANTH-RUN-ITEM? IF
            ACTXI.RUN-ID @ OVER = IF DROP -1 UNLOOP EXIT THEN
        ELSE
            DROP
        THEN
    LOOP
    DROP 0 ;

\ A run's recorded messages, each as it was sent or received.
: _ANTH-WRITE-RUN  ( item -- )
    ACTXI-DATA-TEXT ANT-RUN-ITEM$ JSON-FIELD
    IF DROP 2DROP ANTREQ-S-INVALID _ANTB-FAIL EXIT THEN
    0= IF 2DROP ANTREQ-S-INVALID _ANTB-FAIL EXIT THEN
    2DUP JSON-ARRAY? 0= IF 2DROP ANTREQ-S-INVALID _ANTB-FAIL EXIT THEN
    _ANTB-WRITE-ELEMENTS ;

\ A plain user or assistant message, when it has text.
: _ANTH-WRITE-PLAIN  ( item -- )
    DUP ACTXI-DATA-TEXT NIP 0= IF DROP EXIT THEN
    DUP ACTXI.ROLE @ CASE
        AROLE-USER OF S" user" ENDOF
        AROLE-ASSISTANT OF S" assistant" ENDOF
        >R 0 0 R>
    ENDCASE
    DUP 0= IF 2DROP DROP EXIT THEN
    JSON-{ S" role" 2SWAP JSON-KV-ESTR
    S" content" JSON-KEY: ACTXI-DATA-TEXT JSON-ESTR JSON-} ;

: _ANTH-WRITE-ITEM  ( item -- )
    DUP _ANTH-RUN-ITEM? IF _ANTH-WRITE-RUN EXIT THEN
    DUP ACTXI.KIND @ ACTX-K-MESSAGE <> IF DROP EXIT THEN
    DUP ACTXI.RUN-ID @ _ANTH-RUN-KEPT? IF DROP EXIT THEN
    _ANTH-WRITE-PLAIN ;

\ The turn's history, the context before its snapshot boundary, as a JSON
\ array of messages: the length and status, or the length it needs and
\ CAPACITY.  PROVIDER is this provider's id, which its items carry.
: ANT-TURN-HISTORY-JSON  ( turn provider-a provider-u output-a output-u -- length status )
    _ANTB-CAPACITY ! _ANTB-BUFFER ! _ANTH-PU ! _ANTH-PA ! _ANTH-TURN !
    _ANTH-TURN @ ATURN-VALID? 0=
    _ANTH-PU @ 0= OR _ANTB-OUTPUT-BAD? OR IF
        0 ANTREQ-S-INVALID EXIT
    THEN
    _ANTH-TURN @ ATURN.CONTEXT @ _ANTH-CTX !
    _ANTH-TURN @ ATURN.CONTEXT-N @ _ANTH-N !
    _ANTB-BEGIN
    JSON-[
    _ANTH-N @ 0 ?DO
        I _ANTH-CTX @ ACTX-NTH DUP ACTXI-VALID? IF
            _ANTH-WRITE-ITEM
        ELSE
            DROP ANTREQ-S-INVALID _ANTB-FAIL
        THEN
        _ANTB-ERROR @ IF LEAVE THEN
    LOOP
    JSON-] _ANTB-END ;

\ =====================================================================
\  The turn's own message
\ =====================================================================

: _ANTU-TEXT-BLOCK  ( addr len -- )
    JSON-{ S" type" S" text" JSON-KV-ESTR S" text" 2SWAP JSON-KV-ESTR JSON-} ;

VARIABLE _ANTU-TURN

\ The turn's user message: its reference, when it has one, as a note and
\ the reference's text, each a text block of its own ahead of the prompt.
: _ANTU-WRITE  ( -- )
    JSON-{ S" role" S" user" JSON-KV-ESTR
    S" content" JSON-KEY: JSON-[
    _ANTU-TURN @ ATURN-REFERENCE DUP IF
        ATURN-REFERENCE-NOTE$ _ANTU-TEXT-BLOCK _ANTU-TEXT-BLOCK
    ELSE
        2DROP
    THEN
    _ANTU-TURN @ ATURN-PROMPT _ANTU-TEXT-BLOCK
    JSON-] JSON-} ;

\ The run's first messages: a JSON array holding the turn's user message.
: ANT-TURN-RUN-JSON  ( turn output-a output-u -- length status )
    _ANTB-CAPACITY ! _ANTB-BUFFER ! _ANTU-TURN !
    _ANTU-TURN @ ATURN-VALID? 0= _ANTB-OUTPUT-BAD? OR IF
        0 ANTREQ-S-INVALID EXIT
    THEN
    _ANTB-BEGIN JSON-[ _ANTU-WRITE JSON-] _ANTB-END ;

\ The bytes ANT-TURN-RUN-JSON writes for a turn with PROMPT and
\ REFERENCE: the 53 of [{"role":"user","content":[{"type":"text","text":}]}]
\ around the prompt as an escaped JSON string, and with a reference, two
\ more text blocks of 24 bytes each around the note and the reference as
\ escaped strings.  A reference at address 0 counts as REFERENCE-U bytes
\ that need no escaping, the least such text takes.
: ANT-TURN-RUN-U  ( prompt-a prompt-u reference-a reference-u -- bytes )
    DUP 0= IF 2DROP JSON-ESTR-LEN 53 + EXIT THEN
    OVER IF JSON-ESTR-LEN ELSE NIP 2 + THEN
    ATURN-REFERENCE-NOTE$ JSON-ESTR-LEN + 48 +
    -ROT JSON-ESTR-LEN 53 + + ;

\ =====================================================================
\  The request
\ =====================================================================

VARIABLE _ANTR-INPUT-A
VARIABLE _ANTR-INPUT-U
VARIABLE _ANTR-RUN-A
VARIABLE _ANTR-RUN-U
VARIABLE _ANTR-MAX

: _ANTB-WRITE-THINKING  ( -- )
    S" thinking" JSON-KEY: JSON-{ S" type" S" adaptive" JSON-KV-ESTR
    ANTC-F-DROP-MISMATCH _ANTB-CONFIG @ ANTC-FLAG? IF
        S" block_binding" JSON-KEY: JSON-{
        S" prefix_mismatch_behavior" S" drop_block" JSON-KV-ESTR JSON-}
    THEN
    JSON-} ;

: _ANTB-WRITE-OPTIONS  ( -- )
    _ANTB-CONFIG @ ANTC-SYSTEM DUP IF
        S" system" 2SWAP JSON-KV-ESTR
    ELSE
        2DROP
    THEN
    _ANTB-WRITE-THINKING
    _ANTB-CONFIG @ ANTC-EFFORT DUP IF
        S" output_config" JSON-KEY: JSON-{ S" effort" 2SWAP JSON-KV-ESTR JSON-}
    ELSE
        2DROP
    THEN
    ANTC-F-FALLBACKS _ANTB-CONFIG @ ANTC-FLAG? IF
        S" fallbacks" S" default" JSON-KV-ESTR
    THEN
    S" cache_control" JSON-KEY: JSON-{ S" type" S" ephemeral" JSON-KV-ESTR JSON-} ;

\ A Messages request: CONFIG's model and options, MAX-TOKENS, GATEWAY's
\ tools, and the messages of INPUT, the turn's history, followed by those
\ of RUN, the run's own, both JSON arrays of messages.  It streams.
: ANT-MESSAGES-REQUEST-JSON  ( input-a input-u run-a run-u max-tokens config gateway output-a output-u -- length status )
    _ANTB-CAPACITY ! _ANTB-BUFFER ! _ANTB-GATEWAY ! _ANTB-CONFIG ! _ANTR-MAX !
    _ANTR-RUN-U ! _ANTR-RUN-A ! _ANTR-INPUT-U ! _ANTR-INPUT-A !
    _ANTB-CONFIG @ 0= _ANTB-OUTPUT-BAD? OR _ANTR-MAX @ 1 < OR IF
        0 ANTREQ-S-INVALID EXIT
    THEN
    _ANTR-INPUT-A @ _ANTR-INPUT-U @ DUP JSON-VALID-LIMIT? 0= IF
        0 ANTREQ-S-INVALID EXIT
    THEN
    _ANTR-INPUT-A @ _ANTR-INPUT-U @ JSON-ARRAY? 0= IF 0 ANTREQ-S-INVALID EXIT THEN
    _ANTR-RUN-A @ _ANTR-RUN-U @ DUP JSON-VALID-LIMIT? 0= IF
        0 ANTREQ-S-INVALID EXIT
    THEN
    _ANTR-RUN-A @ _ANTR-RUN-U @ JSON-ARRAY? 0= IF 0 ANTREQ-S-INVALID EXIT THEN
    _ANTB-BEGIN JSON-{
    S" model" JSON-KEY: _ANTB-CONFIG @ ANTC-MODEL JSON-ESTR
    S" max_tokens" _ANTR-MAX @ JSON-KV-NUM
    S" stream" -1 JSON-KV-BOOL
    _ANTB-WRITE-OPTIONS
    _ANTB-WRITE-TOOLS
    S" messages" JSON-KEY: JSON-[
        _ANTR-INPUT-A @ _ANTR-INPUT-U @ _ANTB-WRITE-ELEMENTS
        _ANTR-RUN-A @ _ANTR-RUN-U @ _ANTB-WRITE-ELEMENTS
    JSON-]
    JSON-} _ANTB-END ;
