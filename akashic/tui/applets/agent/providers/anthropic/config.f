\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  config.f - Native Anthropic Messages provider configuration
\ =====================================================================
\  Configuration owns only non-secret endpoint, model and request text.
\  The API key is supplied independently through the provider-auth port.
\  The host keeps the 253 bytes a DNS name may have, and an effort is one
\  of the API's words; the path, the model and the system prompt are text
\  fields (config-text.f), sized to their values.  ANTC-COPY copies a
\  configuration with copies of its own, and ANTC-FREE frees them.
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
REQUIRE ../../config-text.f

0 CONSTANT ANTC-S-OK
1 CONSTANT ANTC-S-INVALID
2 CONSTANT ANTC-S-CAPACITY
3 CONSTANT ANTC-S-NOMEM

1 CONSTANT ANTC-F-TOOLS
2 CONSTANT ANTC-F-FALLBACKS
4 CONSTANT ANTC-F-DROP-MISMATCH

253   CONSTANT ANTC-HOST-CAPACITY      \ a DNS name's longest
16    CONSTANT ANTC-EFFORT-CAPACITY

: ANTC-API-VERSION$  ( -- addr len ) S" 2026-10-21" ;
: ANTC-BETA-FALLBACKS$  ( -- addr len ) S" server-side-fallback-2026-07-01" ;
: ANTC-BETA-BINDING$  ( -- addr len ) S" thinking-binding-controls-2026-08-01" ;

 0 CONSTANT _ANTC-HOST-U
 8 CONSTANT _ANTC-EFFORT-U
16 CONSTANT _ANTC-PORT
24 CONSTANT _ANTC-TLS
32 CONSTANT _ANTC-FLAGS
40 CONSTANT _ANTC-MAX-TOKENS
48 CONSTANT _ANTC-PATH
_ANTC-PATH CTEXT-SIZE + CONSTANT _ANTC-MODEL
_ANTC-MODEL CTEXT-SIZE + CONSTANT _ANTC-SYSTEM
_ANTC-SYSTEM CTEXT-SIZE + CONSTANT _ANTC-HOST-BUF
_ANTC-HOST-BUF ANTC-HOST-CAPACITY 7 + -8 AND + CONSTANT _ANTC-EFFORT-BUF
_ANTC-EFFORT-BUF ANTC-EFFORT-CAPACITY + CONSTANT ANTHROPIC-CONFIG-SIZE

: ANTC.HOST-U      ( config -- a ) _ANTC-HOST-U + ;
: ANTC.EFFORT-U    ( config -- a ) _ANTC-EFFORT-U + ;
: ANTC.PATH        ( config -- field ) _ANTC-PATH + ;
: ANTC.MODEL       ( config -- field ) _ANTC-MODEL + ;
: ANTC.SYSTEM      ( config -- field ) _ANTC-SYSTEM + ;
: ANTC.PORT        ( config -- a ) _ANTC-PORT + ;
: ANTC.TLS         ( config -- a ) _ANTC-TLS + ;
: ANTC.FLAGS       ( config -- a ) _ANTC-FLAGS + ;
: ANTC.MAX-TOKENS  ( config -- a ) _ANTC-MAX-TOKENS + ;
: ANTC.HOST-BUF    ( config -- a ) _ANTC-HOST-BUF + ;
: ANTC.EFFORT-BUF  ( config -- a ) _ANTC-EFFORT-BUF + ;

: ANTC-HOST    ( config -- addr len ) DUP ANTC.HOST-BUF SWAP ANTC.HOST-U @ ;
: ANTC-PATH    ( config -- addr len ) ANTC.PATH CTEXT ;
: ANTC-MODEL   ( config -- addr len ) ANTC.MODEL CTEXT ;
: ANTC-EFFORT  ( config -- addr len ) DUP ANTC.EFFORT-BUF SWAP ANTC.EFFORT-U @ ;
: ANTC-SYSTEM  ( config -- addr len ) ANTC.SYSTEM CTEXT ;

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
    DUP 0= IF 2DROP 0 EXIT THEN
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

\ Copies valid UTF-8 text into the text field FIELD.
: _ANTC-TEXT!  ( addr len field -- status )
    >R
    OVER 0= OVER 0> AND IF 2DROP R> DROP ANTC-S-INVALID EXIT THEN
    DUP IF 2DUP UTF8-VALID? 0= IF 2DROP R> DROP ANTC-S-INVALID EXIT THEN THEN
    R> CTEXT! IF ANTC-S-NOMEM ELSE ANTC-S-OK THEN ;

: ANTC-PATH!  ( addr len config -- status )
    _ANTCV! _ANTCV-A @ _ANTCV-U @ _ANTC-PATH? 0= IF ANTC-S-INVALID EXIT THEN
    _ANTCV-A @ _ANTCV-U @ _ANTCV-C @ ANTC.PATH _ANTC-TEXT! ;

: ANTC-MODEL!  ( addr len config -- status )
    _ANTCV! _ANTCV-U @ 0= IF ANTC-S-INVALID EXIT THEN
    _ANTCV-A @ _ANTCV-U @ _ANTCV-C @ ANTC.MODEL _ANTC-TEXT! ;

\ An empty effort sends none, and the model runs at its own default.
: ANTC-EFFORT!  ( addr len config -- status )
    _ANTCV! _ANTCV-A @ _ANTCV-U @ _ANTC-EFFORT? 0= IF ANTC-S-INVALID EXIT THEN
    _ANTCV-A @ _ANTCV-U @ _ANTCV-C @ ANTC.EFFORT-BUF
    ANTC-EFFORT-CAPACITY _ANTCV-C @ ANTC.EFFORT-U _ANTC-STRING! ;

: ANTC-SYSTEM!  ( addr len config -- status )
    _ANTCV! _ANTCV-A @ _ANTCV-U @ _ANTCV-C @ ANTC.SYSTEM _ANTC-TEXT! ;

\ Gives back the configuration's own text.
: ANTC-FREE  ( config -- )
    DUP ANTC.PATH CTEXT-FREE DUP ANTC.MODEL CTEXT-FREE ANTC.SYSTEM CTEXT-FREE ;

\ DESTINATION becomes a copy of SOURCE, its text copies of its own.
\ ANTC-S-NOMEM leaves it with no text of its own, for ANTC-FREE.
: ANTC-COPY  ( source destination -- status )
    TUCK ANTHROPIC-CONFIG-SIZE CMOVE
    DUP ANTC.PATH CTEXT-DUP OVER ANTC.MODEL CTEXT-DUP OR
    SWAP ANTC.SYSTEM CTEXT-DUP OR IF ANTC-S-NOMEM ELSE ANTC-S-OK THEN ;

VARIABLE _ANTCI-C

\ Claude Opus 5.5 at medium effort, the API's own default for it, set
\ explicitly so the request never relies on a default that can change.
\ max_tokens leaves room for the model's thinking as well as its reply.
: ANTC-INIT  ( config -- )
    DUP _ANTCI-C ! ANTHROPIC-CONFIG-SIZE 0 FILL
    S" api.anthropic.com" _ANTCI-C @ ANTC-HOST! DROP
    S" /v1/messages" _ANTCI-C @ ANTC.PATH CTEXT-BORROW!
    S" claude-opus-5-5" _ANTCI-C @ ANTC.MODEL CTEXT-BORROW!
    S" medium" _ANTCI-C @ ANTC-EFFORT! DROP
    AGENT-INSTRUCTIONS$ _ANTCI-C @ ANTC.SYSTEM CTEXT-BORROW!
    443 _ANTCI-C @ ANTC.PORT !
    -1 _ANTCI-C @ ANTC.TLS !
    ANTC-F-TOOLS ANTC-F-FALLBACKS OR ANTC-F-DROP-MISMATCH OR
    _ANTCI-C @ ANTC.FLAGS !
    64000 _ANTCI-C @ ANTC.MAX-TOKENS ! ;
