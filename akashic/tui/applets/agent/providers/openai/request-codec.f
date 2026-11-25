\ =====================================================================
\  request-codec.f - OpenAI Responses request JSON projection
\ =====================================================================
\  This provider-specific codec projects the native Agent tool catalog into
\  Responses function tools. It owns no credential, socket, parser, or UI.
\ =====================================================================

PROVIDED akashic-agent-openai-request-codec

REQUIRE config.f
REQUIRE ../../turn-request.f
REQUIRE ../../tool-gateway.f
REQUIRE ../../tool-wire.f
REQUIRE ../../../../../interop/codecs/json-schema.f
REQUIRE ../../../../../utils/json.f

0 CONSTANT OAIREQ-S-OK
1 CONSTANT OAIREQ-S-INVALID
2 CONSTANT OAIREQ-S-CAPACITY
3 CONSTANT OAIREQ-S-SCHEMA
4 CONSTANT OAIREQ-S-TOOLS

VARIABLE _OAIB-CONFIG
VARIABLE _OAIB-GATEWAY
VARIABLE _OAIB-BUFFER
VARIABLE _OAIB-CAPACITY
VARIABLE _OAIB-ERROR
VARIABLE _OAIB-CAP
CREATE _OAIB-TOOL-NAME ATOOL-WIRE-NAME-CAPACITY ALLOT

\ Records the first failure.  CAPACITY is kept for output that did not
\ fit, which _OAIB-END reports with the length it needs, so a tool name
\ that does not fit its buffer is recorded as a TOOLS failure.
: _OAIB-FAIL  ( status -- )
    DUP OAIREQ-S-CAPACITY = IF DROP OAIREQ-S-TOOLS THEN
    _OAIB-ERROR @ 0= IF _OAIB-ERROR ! ELSE DROP THEN ;

: _OAIB-TOOL-WRITE  ( cap -- )
    _OAIB-CAP !
    _OAIB-CAP @ _OAIB-TOOL-NAME ATOOL-WIRE-NAME-CAPACITY ATOOL-WIRE-NAME
    DUP IF NIP _OAIB-FAIL EXIT THEN DROP
    JSON-{
    S" type" S" function" JSON-KV-ESTR
    S" name" JSON-KEY: _OAIB-TOOL-NAME SWAP JSON-ESTR
    _OAIB-CAP @ CAP.DESC-U @ IF
        S" description" JSON-KEY:
        _OAIB-CAP @ DUP CAP.DESC-A @ SWAP CAP.DESC-U @ JSON-ESTR
    ELSE
        _OAIB-CAP @ CAP.TITLE-U @ IF
            S" description" JSON-KEY:
            _OAIB-CAP @ DUP CAP.TITLE-A @ SWAP CAP.TITLE-U @ JSON-ESTR
        THEN
    THEN
    S" parameters" JSON-KEY:
    _OAIB-CAP @ CAP.IN-SCHEMA @ CSJSON-STRUCTURAL-INPUT-WRITE
    ?DUP IF DROP OAIREQ-S-SCHEMA _OAIB-FAIL THEN
    S" strict" _OAIB-CAP @ CAP.IN-SCHEMA @ CSJSON-STRICT? JSON-KV-BOOL
    JSON-} ;

: _OAIB-TOOLS?  ( -- flag )
    _OAIB-CONFIG @ OAIC.FLAGS @ OAIC-F-TOOLS AND 0<>
    _OAIB-GATEWAY @ 0<> AND
    _OAIB-GATEWAY @ ?DUP IF ATOOLG-TOOL-N 0> ELSE 0 THEN AND ;

: _OAIB-PREPARE-TOOLS  ( -- flag )
    _OAIB-TOOLS? 0= IF 0 EXIT THEN
    _OAIB-GATEWAY @ ATOOLG-REFRESH ?DUP IF
        DROP OAIREQ-S-TOOLS _OAIB-FAIL 0 EXIT
    THEN
    -1 ;

: _OAIB-WRITE-TOOL-ARRAY  ( -- )
    _OAIB-GATEWAY @ ATOOLG-TOOL-N 0 ?DO
        I _OAIB-GATEWAY @ ATOOLG-TOOL-NTH _OAIB-TOOL-WRITE
        _OAIB-ERROR @ IF LEAVE THEN
    LOOP ;

: _OAIB-WRITE-TOOLS  ( -- )
    _OAIB-PREPARE-TOOLS 0= IF EXIT THEN
    S" parallel_tool_calls" 0 JSON-KV-BOOL
    S" tools" JSON-KEY: JSON-[
    _OAIB-WRITE-TOOL-ARRAY
    JSON-] ;

: _OAIB-WRITE-LITE-PREFIX  ( -- )
    _OAIB-CONFIG @ OAIC-RESPONSES-LITE? 0= IF EXIT THEN
    JSON-{
    S" type" S" additional_tools" JSON-KV-ESTR
    S" role" S" developer" JSON-KV-ESTR
    S" tools" JSON-KEY: JSON-[
    _OAIB-PREPARE-TOOLS IF _OAIB-WRITE-TOOL-ARRAY THEN
    JSON-] JSON-}
    _OAIB-CONFIG @ OAIC-INSTRUCTIONS DUP IF
        JSON-{
        S" type" S" message" JSON-KV-ESTR
        S" role" S" developer" JSON-KV-ESTR
        S" content" JSON-KEY: JSON-[ JSON-{
        S" type" S" input_text" JSON-KV-ESTR
        S" text" 2SWAP JSON-KV-ESTR
        JSON-} JSON-] JSON-}
    ELSE
        2DROP
    THEN ;

: _OAIB-WRITE-REASONING  ( -- )
    _OAIB-CONFIG @ OAIC-EFFORT NIP
    _OAIB-CONFIG @ OAIC-SUMMARY NIP OR
    _OAIB-CONFIG @ OAIC-RESPONSES-LITE? OR 0= IF EXIT THEN
    S" reasoning" JSON-KEY: JSON-{
    _OAIB-CONFIG @ OAIC-EFFORT DUP IF
        S" effort" 2SWAP JSON-KV-ESTR
    ELSE
        2DROP
    THEN
    _OAIB-CONFIG @ OAIC-SUMMARY DUP IF
        S" summary" 2SWAP JSON-KV-ESTR
    ELSE
        2DROP
    THEN
    _OAIB-CONFIG @ OAIC-RESPONSES-LITE? IF
        S" context" S" all_turns" JSON-KV-ESTR
    THEN
    JSON-} ;

: _OAIB-WRITE-OPTIONALS  ( -- )
    _OAIB-WRITE-REASONING
    _OAIB-CONFIG @ OAIC-TIER DUP IF
        S" service_tier" 2SWAP JSON-KV-ESTR
    ELSE
        2DROP
    THEN
    _OAIB-CONFIG @ OAIC-VERBOSITY DUP IF
        S" text" JSON-KEY: JSON-{
        S" verbosity" 2SWAP JSON-KV-ESTR JSON-}
    ELSE
        2DROP
    THEN ;

: _OAIB-WRITE-SETTINGS  ( -- )
    _OAIB-CONFIG @ OAIC-RESPONSES-LITE? 0= IF
        _OAIB-CONFIG @ OAIC-INSTRUCTIONS DUP IF
            S" instructions" 2SWAP JSON-KV-ESTR
        ELSE
            2DROP
        THEN
    THEN
    S" stream" -1 JSON-KV-BOOL
    S" store" _OAIB-CONFIG @ OAIC.FLAGS @ OAIC-F-STORE AND 0<>
    JSON-KV-BOOL
    _OAIB-CONFIG @ OAIC.FLAGS @ OAIC-F-STORE AND 0= IF
        S" include" JSON-KEY: JSON-[
        S" reasoning.encrypted_content" JSON-ESTR JSON-]
    THEN
    _OAIB-WRITE-OPTIONALS
    _OAIB-CONFIG @ OAIC-RESPONSES-LITE? IF
        S" parallel_tool_calls" 0 JSON-KV-BOOL
    ELSE
        _OAIB-WRITE-TOOLS
    THEN ;

: _OAIB-BEGIN  ( -- )
    0 _OAIB-ERROR !
    JSON-BUILD-RESET
    _OAIB-BUFFER @ _OAIB-CAPACITY @ JSON-SET-OUTPUT ;

\ The length written and OK; or, when the output did not fit, the length
\ it needs and CAPACITY.  Output that failed with room to spare nested too
\ deep, and is INVALID.
: _OAIB-END  ( -- length status )
    _OAIB-ERROR @ ?DUP IF 0 SWAP EXIT THEN
    JSON-OUTPUT-OK? IF JSON-OUTPUT-RESULT NIP OAIREQ-S-OK EXIT THEN
    JSON-OUTPUT-NEED DUP _OAIB-CAPACITY @ > IF OAIREQ-S-CAPACITY EXIT THEN
    DROP 0 OAIREQ-S-INVALID ;

\ Whether the output named is unusable: a capacity below zero, or a
\ capacity with no buffer.  0 0 is no buffer, to measure.
: _OAIB-OUTPUT-BAD?  ( -- flag )
    _OAIB-CAPACITY @ 0< _OAIB-BUFFER @ 0= _OAIB-CAPACITY @ 0<> AND OR ;

: _OAIB-WRITE-ARRAY  ( json-a json-u -- )
    JSON-ENTER
    2DUP JSON-COUNT 0 ?DO
        2DUP I JSON-NTH JSON-VALUE-SPAN JSON-RAW
    LOOP
    2DROP ;

VARIABLE _OAITR-TURN
VARIABLE _OAITR-PA
VARIABLE _OAITR-PU
VARIABLE _OAITR-ITEM
VARIABLE _OAITR-WIRE-U
VARIABLE _OAITR-WIRE-STATUS
CREATE _OAITR-WIRE-NAME ATOOL-WIRE-NAME-CAPACITY ALLOT

: _OAITR-SOURCE?  ( item -- flag )
    ACTXI-SOURCE-TEXT _OAITR-PA @ _OAITR-PU @ STR-STR= ;

: _OAITR-ROLE  ( role -- addr len flag )
    CASE
        AROLE-USER OF S" user" -1 ENDOF
        AROLE-ASSISTANT OF S" assistant" -1 ENDOF
        AROLE-SYSTEM OF S" system" -1 ENDOF
        >R 0 0 0 R>
    ENDCASE ;

: _OAITR-WRITE-MESSAGE  ( item -- )
    DUP ACTXI.ROLE @ _OAITR-ROLE 0= IF 2DROP DROP EXIT THEN
    >R >R
    JSON-{
    S" role" JSON-KEY: R> R> JSON-ESTR
    S" content" JSON-KEY: ACTXI-DATA-TEXT JSON-ESTR
    JSON-} ;

: _OAITR-WRITE-TOOL-CALL  ( item -- )
    DUP ACTXI-NAME-TEXT
    _OAITR-WIRE-NAME ATOOL-WIRE-NAME-CAPACITY ATOOL-ID-WIRE-NAME
    _OAITR-WIRE-STATUS ! _OAITR-WIRE-U !
    _OAITR-WIRE-STATUS @ IF
        DROP _OAITR-WIRE-STATUS @ _OAIB-FAIL EXIT
    THEN
    JSON-{
    S" type" S" function_call" JSON-KV-ESTR
    S" call_id" JSON-KEY: DUP ACTXI-CALL-ID-TEXT JSON-ESTR
    S" name" JSON-KEY: _OAITR-WIRE-NAME _OAITR-WIRE-U @ JSON-ESTR
    S" arguments" JSON-KEY: ACTXI-DATA-TEXT JSON-ESTR
    JSON-} ;

: _OAITR-WRITE-TOOL-RESULT  ( item -- )
    JSON-{
    S" type" S" function_call_output" JSON-KV-ESTR
    S" call_id" JSON-KEY: DUP ACTXI-CALL-ID-TEXT JSON-ESTR
    S" output" JSON-KEY: ACTXI-DATA-TEXT JSON-ESTR
    JSON-} ;

: _OAITR-WRITE-ITEM  ( item -- )
    DUP _OAITR-ITEM ! ACTXI.KIND @ CASE
        ACTX-K-MESSAGE OF _OAITR-ITEM @ _OAITR-WRITE-MESSAGE ENDOF
        ACTX-K-TOOL-CALL OF
            _OAITR-ITEM @ _OAITR-SOURCE? IF
                _OAITR-ITEM @ _OAITR-WRITE-TOOL-CALL
            THEN
        ENDOF
        ACTX-K-TOOL-RESULT OF
            _OAITR-ITEM @ _OAITR-SOURCE? IF
                _OAITR-ITEM @ _OAITR-WRITE-TOOL-RESULT
            THEN
        ENDOF
        ACTX-K-PROVIDER OF
            _OAITR-ITEM @ _OAITR-SOURCE? IF
                _OAITR-ITEM @ ACTXI-DATA-TEXT JSON-RAW
            THEN
        ENDOF
    ENDCASE ;

\ A turn's reference goes to the model as a user item of its own, ahead
\ of the prompt: the note, then the text, each an input text.
: _OAITR-WRITE-REFERENCE  ( -- )
    _OAITR-TURN @ ATURN-REFERENCE DUP 0= IF 2DROP EXIT THEN
    JSON-{
    S" role" S" user" JSON-KV-ESTR
    S" content" JSON-KEY: JSON-[
    JSON-{ S" type" S" input_text" JSON-KV-ESTR
    S" text" ATURN-REFERENCE-NOTE$ JSON-KV-ESTR JSON-}
    JSON-{ S" type" S" input_text" JSON-KV-ESTR
    S" text" JSON-KEY: JSON-ESTR JSON-}
    JSON-] JSON-} ;

\ The bytes OAI-TURN-INPUT-JSON writes for a turn with PROMPT, REFERENCE
\ and no history: the 28 of [{"role":"user","content":}] around the prompt
\ as an escaped JSON string, and with a reference, the 88 of its item
\ around the note and its text as escaped strings, and a comma.  A
\ reference at address 0 counts as REFERENCE-U bytes that need no
\ escaping, the least text that long takes.
: OAI-TURN-INPUT-U  ( prompt-a prompt-u reference-a reference-u -- bytes )
    DUP 0= IF 2DROP JSON-ESTR-LEN 28 + EXIT THEN
    OVER IF JSON-ESTR-LEN ELSE NIP 2 + THEN
    ATURN-REFERENCE-NOTE$ JSON-ESTR-LEN + 88 +
    -ROT JSON-ESTR-LEN 28 + + ;

: OAI-TURN-INPUT-JSON  ( turn provider-a provider-u output-a output-u -- length status )
    _OAIB-CAPACITY ! _OAIB-BUFFER ! _OAITR-PU ! _OAITR-PA ! _OAITR-TURN !
    _OAITR-TURN @ ATURN-VALID? 0=
    _OAITR-PU @ 0= OR _OAIB-OUTPUT-BAD? OR IF
        0 OAIREQ-S-INVALID EXIT
    THEN
    _OAIB-BEGIN
    JSON-[
    _OAITR-TURN @ ATURN.CONTEXT-N @ 0 ?DO
        I _OAITR-TURN @ ATURN.CONTEXT @ ACTX-NTH DUP ACTXI-VALID? IF
            _OAITR-WRITE-ITEM
        ELSE
            DROP OAIREQ-S-INVALID _OAIB-FAIL LEAVE
        THEN
    LOOP
    _OAITR-WRITE-REFERENCE
    JSON-{
    S" role" S" user" JSON-KV-ESTR
    S" content" JSON-KEY: _OAITR-TURN @ ATURN-PROMPT JSON-ESTR
    JSON-}
    JSON-] _OAIB-END ;

VARIABLE _OAIS-INPUT-A
VARIABLE _OAIS-INPUT-U

: OAI-RESPONSES-START-INPUT-JSON  ( input config gateway output -- length status )
    _OAIB-CAPACITY ! _OAIB-BUFFER ! _OAIB-GATEWAY ! _OAIB-CONFIG !
    _OAIS-INPUT-U ! _OAIS-INPUT-A !
    _OAIB-CONFIG @ 0= _OAIB-OUTPUT-BAD? OR IF
        0 OAIREQ-S-INVALID EXIT
    THEN
    _OAIS-INPUT-U @ 0= IF 0 OAIREQ-S-INVALID EXIT THEN
    _OAIS-INPUT-A @ _OAIS-INPUT-U @ DUP JSON-VALID-LIMIT? 0= IF
        0 OAIREQ-S-INVALID EXIT
    THEN
    _OAIS-INPUT-A @ _OAIS-INPUT-U @ JSON-ARRAY? 0= IF
        0 OAIREQ-S-INVALID EXIT
    THEN
    _OAIB-BEGIN JSON-{
    S" model" JSON-KEY: _OAIB-CONFIG @ OAIC-MODEL JSON-ESTR
    S" input" JSON-KEY: JSON-[
    _OAIB-WRITE-LITE-PREFIX
    _OAIS-INPUT-A @ _OAIS-INPUT-U @ _OAIB-WRITE-ARRAY
    JSON-]
    _OAIB-WRITE-SETTINGS
    JSON-} _OAIB-END ;

VARIABLE _OAICN-INPUT-A
VARIABLE _OAICN-INPUT-U
VARIABLE _OAICN-HISTORY-A
VARIABLE _OAICN-HISTORY-U
VARIABLE _OAICN-CALL-A
VARIABLE _OAICN-CALL-U
VARIABLE _OAICN-OUTPUT-A
VARIABLE _OAICN-OUTPUT-U
VARIABLE _OAICN-ITEM-A
VARIABLE _OAICN-ITEM-U

: OAI-RESPONSES-CONTINUE-JSON  ( input history call output config gateway buffer -- length status )
    _OAIB-CAPACITY ! _OAIB-BUFFER ! _OAIB-GATEWAY ! _OAIB-CONFIG !
    _OAICN-OUTPUT-U ! _OAICN-OUTPUT-A !
    _OAICN-CALL-U ! _OAICN-CALL-A !
    _OAICN-HISTORY-U ! _OAICN-HISTORY-A !
    _OAICN-INPUT-U ! _OAICN-INPUT-A !
    _OAIB-CONFIG @ 0= _OAIB-OUTPUT-BAD? OR IF
        0 OAIREQ-S-INVALID EXIT
    THEN
    _OAICN-INPUT-U @ 0= _OAICN-CALL-U @ 0= OR IF
        0 OAIREQ-S-INVALID EXIT
    THEN
    _OAICN-CALL-A @ _OAICN-CALL-U @ UTF8-VALID? 0=
    _OAICN-OUTPUT-A @ _OAICN-OUTPUT-U @ UTF8-VALID? 0= OR IF
        0 OAIREQ-S-INVALID EXIT
    THEN
    _OAICN-INPUT-A @ _OAICN-INPUT-U @ DUP JSON-VALID-LIMIT? 0= IF
        0 OAIREQ-S-INVALID EXIT
    THEN
    _OAICN-INPUT-A @ _OAICN-INPUT-U @ JSON-ARRAY? 0= IF
        0 OAIREQ-S-INVALID EXIT
    THEN
    _OAICN-HISTORY-A @ _OAICN-HISTORY-U @ DUP JSON-VALID-LIMIT? 0= IF
        0 OAIREQ-S-INVALID EXIT
    THEN
    _OAICN-HISTORY-A @ _OAICN-HISTORY-U @ JSON-ARRAY? 0= IF
        0 OAIREQ-S-INVALID EXIT
    THEN
    _OAIB-BEGIN JSON-{
    S" model" JSON-KEY: _OAIB-CONFIG @ OAIC-MODEL JSON-ESTR
    S" input" JSON-KEY: JSON-[
        _OAIB-WRITE-LITE-PREFIX
        _OAICN-INPUT-A @ _OAICN-INPUT-U @ _OAIB-WRITE-ARRAY
        _OAICN-HISTORY-A @ _OAICN-HISTORY-U @ _OAIB-WRITE-ARRAY
        JSON-{
        S" type" S" function_call_output" JSON-KV-ESTR
        S" call_id" JSON-KEY: _OAICN-CALL-A @ _OAICN-CALL-U @ JSON-ESTR
        S" output" JSON-KEY:
        _OAICN-OUTPUT-A @ _OAICN-OUTPUT-U @ JSON-ESTR
        JSON-}
    JSON-]
    _OAIB-WRITE-SETTINGS
    JSON-} _OAIB-END ;
