\ =====================================================================
\  config.f - Native Anthropic Messages provider configuration
\ =====================================================================
\  Configuration owns only non-secret endpoint, model and request text.
\  The API key is supplied independently through the provider-auth port.
\
\  Requests speak API version 2026-10-21.  Two optional request features
\  are flags: FALLBACKS asks the API to retry a request its safety
\  classifiers refuse on the model Anthropic recommends for the refusal's
\  category (beta server-side-fallback-2026-07-01), and DROP-MISMATCH asks
\  it to drop a replayed thinking block whose conversation changed, rather
\  than refuse the request (beta thinking-binding-controls-2026-08-01).
\  The model catalog sets FALLBACKS for the models that have server-side
\  fallback and clears it for the others (models.f).
\ =====================================================================

PROVIDED akashic-ant-config

REQUIRE ../../../../../text/utf8.f
REQUIRE ../../instructions.f

0 CONSTANT ANTC-S-OK
1 CONSTANT ANTC-S-INVALID
2 CONSTANT ANTC-S-CAPACITY

1 CONSTANT ANTC-F-TOOLS
2 CONSTANT ANTC-F-FALLBACKS
4 CONSTANT ANTC-F-DROP-MISMATCH

64    CONSTANT ANTC-HOST-CAPACITY
128   CONSTANT ANTC-PATH-CAPACITY
96    CONSTANT ANTC-MODEL-CAPACITY
16    CONSTANT ANTC-EFFORT-CAPACITY
32768 CONSTANT ANTC-SYSTEM-CAPACITY

: ANTC-API-VERSION$  ( -- addr len ) S" 2026-10-21" ;
: ANTC-BETA-FALLBACKS$  ( -- addr len ) S" server-side-fallback-2026-07-01" ;
: ANTC-BETA-BINDING$  ( -- addr len ) S" thinking-binding-controls-2026-08-01" ;

 0 CONSTANT _ANTC-HOST-U
 8 CONSTANT _ANTC-PATH-U
16 CONSTANT _ANTC-MODEL-U
24 CONSTANT _ANTC-SYSTEM-U
32 CONSTANT _ANTC-EFFORT-U
40 CONSTANT _ANTC-PORT
48 CONSTANT _ANTC-TLS
56 CONSTANT _ANTC-FLAGS
64 CONSTANT _ANTC-MAX-TOKENS
72 CONSTANT _ANTC-MAX-TEXT
80 CONSTANT _ANTC-HOST-BUF
_ANTC-HOST-BUF ANTC-HOST-CAPACITY + CONSTANT _ANTC-PATH-BUF
_ANTC-PATH-BUF ANTC-PATH-CAPACITY + CONSTANT _ANTC-MODEL-BUF
_ANTC-MODEL-BUF ANTC-MODEL-CAPACITY + CONSTANT _ANTC-EFFORT-BUF
_ANTC-EFFORT-BUF ANTC-EFFORT-CAPACITY + CONSTANT _ANTC-SYSTEM-BUF
_ANTC-SYSTEM-BUF ANTC-SYSTEM-CAPACITY + CONSTANT ANTHROPIC-CONFIG-SIZE

: ANTC.HOST-U      ( config -- a ) _ANTC-HOST-U + ;
: ANTC.PATH-U      ( config -- a ) _ANTC-PATH-U + ;
: ANTC.MODEL-U     ( config -- a ) _ANTC-MODEL-U + ;
: ANTC.SYSTEM-U    ( config -- a ) _ANTC-SYSTEM-U + ;
: ANTC.EFFORT-U    ( config -- a ) _ANTC-EFFORT-U + ;
: ANTC.PORT        ( config -- a ) _ANTC-PORT + ;
: ANTC.TLS         ( config -- a ) _ANTC-TLS + ;
: ANTC.FLAGS       ( config -- a ) _ANTC-FLAGS + ;
: ANTC.MAX-TOKENS  ( config -- a ) _ANTC-MAX-TOKENS + ;
: ANTC.MAX-TEXT    ( config -- a ) _ANTC-MAX-TEXT + ;
: ANTC.HOST-BUF    ( config -- a ) _ANTC-HOST-BUF + ;
: ANTC.PATH-BUF    ( config -- a ) _ANTC-PATH-BUF + ;
: ANTC.MODEL-BUF   ( config -- a ) _ANTC-MODEL-BUF + ;
: ANTC.EFFORT-BUF  ( config -- a ) _ANTC-EFFORT-BUF + ;
: ANTC.SYSTEM-BUF  ( config -- a ) _ANTC-SYSTEM-BUF + ;

: ANTC-HOST    ( config -- addr len ) DUP ANTC.HOST-BUF SWAP ANTC.HOST-U @ ;
: ANTC-PATH    ( config -- addr len ) DUP ANTC.PATH-BUF SWAP ANTC.PATH-U @ ;
: ANTC-MODEL   ( config -- addr len ) DUP ANTC.MODEL-BUF SWAP ANTC.MODEL-U @ ;
: ANTC-EFFORT  ( config -- addr len ) DUP ANTC.EFFORT-BUF SWAP ANTC.EFFORT-U @ ;
: ANTC-SYSTEM  ( config -- addr len ) DUP ANTC.SYSTEM-BUF SWAP ANTC.SYSTEM-U @ ;

: ANTC-FLAG?  ( flag config -- set? ) ANTC.FLAGS @ AND 0<> ;

: _ANTC-HOST-CHAR?  ( c -- flag )
    DUP 48 >= OVER 57 <= AND IF DROP -1 EXIT THEN
    DUP 65 >= OVER 90 <= AND IF DROP -1 EXIT THEN
    DUP 97 >= OVER 122 <= AND IF DROP -1 EXIT THEN
    DUP 45 = SWAP 46 = OR ;

: _ANTC-HOST?  ( addr len -- flag )
    DUP 0= OVER ANTC-HOST-CAPACITY > OR IF 2DROP 0 EXIT THEN
    0 ?DO
        DUP I + C@ _ANTC-HOST-CHAR? 0= IF DROP 0 UNLOOP EXIT THEN
    LOOP
    DROP -1 ;

: _ANTC-PATH?  ( addr len -- flag )
    DUP 0= OVER ANTC-PATH-CAPACITY > OR IF 2DROP 0 EXIT THEN
    OVER C@ 47 <> IF 2DROP 0 EXIT THEN
    0 ?DO
        DUP I + C@ DUP 33 < SWAP 126 > OR IF DROP 0 UNLOOP EXIT THEN
    LOOP
    DROP -1 ;

\ An effort is a lower-case word, as the API names its levels.
: _ANTC-EFFORT?  ( addr len -- flag )
    DUP ANTC-EFFORT-CAPACITY > IF 2DROP 0 EXIT THEN
    0 ?DO
        DUP I + C@ DUP 97 < SWAP 122 > OR IF DROP 0 UNLOOP EXIT THEN
    LOOP
    DROP -1 ;

VARIABLE _ANTCS-A
VARIABLE _ANTCS-U
VARIABLE _ANTCS-D
VARIABLE _ANTCS-CAP
VARIABLE _ANTCS-LEN

: _ANTC-STRING!  ( source-a source-u dest capacity length-cell -- status )
    _ANTCS-LEN ! _ANTCS-CAP ! _ANTCS-D ! _ANTCS-U ! _ANTCS-A !
    _ANTCS-U @ _ANTCS-CAP @ > IF ANTC-S-CAPACITY EXIT THEN
    _ANTCS-A @ 0= _ANTCS-U @ 0> AND IF ANTC-S-INVALID EXIT THEN
    _ANTCS-U @ IF
        _ANTCS-A @ _ANTCS-U @ UTF8-VALID? 0= IF ANTC-S-INVALID EXIT THEN
    THEN
    _ANTCS-D @ _ANTCS-CAP @ 0 FILL
    _ANTCS-U @ IF _ANTCS-A @ _ANTCS-D @ _ANTCS-U @ CMOVE THEN
    _ANTCS-U @ _ANTCS-LEN @ !
    ANTC-S-OK ;

VARIABLE _ANTCV-C
VARIABLE _ANTCV-A
VARIABLE _ANTCV-U

: _ANTCV!  ( addr len config -- ) _ANTCV-C ! _ANTCV-U ! _ANTCV-A ! ;

: ANTC-HOST!  ( addr len config -- status )
    _ANTCV! _ANTCV-A @ _ANTCV-U @ _ANTC-HOST? 0= IF ANTC-S-INVALID EXIT THEN
    _ANTCV-A @ _ANTCV-U @ _ANTCV-C @ ANTC.HOST-BUF
    ANTC-HOST-CAPACITY _ANTCV-C @ ANTC.HOST-U _ANTC-STRING! ;

: ANTC-PATH!  ( addr len config -- status )
    _ANTCV! _ANTCV-A @ _ANTCV-U @ _ANTC-PATH? 0= IF ANTC-S-INVALID EXIT THEN
    _ANTCV-A @ _ANTCV-U @ _ANTCV-C @ ANTC.PATH-BUF
    ANTC-PATH-CAPACITY _ANTCV-C @ ANTC.PATH-U _ANTC-STRING! ;

: ANTC-MODEL!  ( addr len config -- status )
    _ANTCV! _ANTCV-U @ 0= IF ANTC-S-INVALID EXIT THEN
    _ANTCV-A @ _ANTCV-U @ _ANTCV-C @ ANTC.MODEL-BUF
    ANTC-MODEL-CAPACITY _ANTCV-C @ ANTC.MODEL-U _ANTC-STRING! ;

\ An empty effort sends none, and the model runs at its own default.
: ANTC-EFFORT!  ( addr len config -- status )
    _ANTCV! _ANTCV-A @ _ANTCV-U @ _ANTC-EFFORT? 0= IF ANTC-S-INVALID EXIT THEN
    _ANTCV-A @ _ANTCV-U @ _ANTCV-C @ ANTC.EFFORT-BUF
    ANTC-EFFORT-CAPACITY _ANTCV-C @ ANTC.EFFORT-U _ANTC-STRING! ;

: ANTC-SYSTEM!  ( addr len config -- status )
    _ANTCV! _ANTCV-A @ _ANTCV-U @ _ANTCV-C @ ANTC.SYSTEM-BUF
    ANTC-SYSTEM-CAPACITY _ANTCV-C @ ANTC.SYSTEM-U _ANTC-STRING! ;

VARIABLE _ANTCI-C

\ Claude Opus 5.5 at medium effort, the API's own default for it, set
\ explicitly so the request never relies on a default that can change.
\ max_tokens leaves room for the model's thinking as well as its reply;
\ MAX-TEXT bounds the reply's text bytes, so one reply stays composable
\ with the bounded transcript inside the conversation snapshot.
: ANTC-INIT  ( config -- )
    DUP _ANTCI-C ! ANTHROPIC-CONFIG-SIZE 0 FILL
    S" api.anthropic.com" _ANTCI-C @ ANTC-HOST! DROP
    S" /v1/messages" _ANTCI-C @ ANTC-PATH! DROP
    S" claude-opus-5-5" _ANTCI-C @ ANTC-MODEL! DROP
    S" medium" _ANTCI-C @ ANTC-EFFORT! DROP
    AGENT-INSTRUCTIONS$ _ANTCI-C @ ANTC-SYSTEM! DROP
    443 _ANTCI-C @ ANTC.PORT !
    -1 _ANTCI-C @ ANTC.TLS !
    ANTC-F-TOOLS ANTC-F-FALLBACKS OR ANTC-F-DROP-MISMATCH OR
    _ANTCI-C @ ANTC.FLAGS !
    64000 _ANTCI-C @ ANTC.MAX-TOKENS !
    49152 _ANTCI-C @ ANTC.MAX-TEXT ! ;
