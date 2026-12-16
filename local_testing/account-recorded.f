\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ account-recorded.f - a recorded network for Desk's Bluesky account
\
\ Desk with Streams signs in through this network in its journey, as a
\ configuration built for a journey does (toolchain/image/journey.py).  Each
\ request the account part makes leases a port that answers it from
\ recorded documents, so the sign-in's identity, discovery, pushed
\ authorization request, token request and getSession, the sign-out's
\ revocation request, and a post's createRecord on the exchange the
\ account lends Streams, run with no network.
\ Every name and token is synthetic: the account did:plc:abcdefghijklmnop
\ qrstuvwx, alice.example.com, its PDS https://pds.example and its
\ authorization server https://auth.example.  The pushed request's answer
\ names the request by the request's own state, so a journey that reads
\ the link on the screen can make the address the browser would end on.
\ A post's record is answered as created under the key its request names,
\ with one fixed CID.  The network refuses nothing: Desk lends it through
\ DESK-ACCOUNT-NET!.

PROVIDED account-recorded-network

\ A request whole, and a response or document: the owner's requests are
\ within 8 KiB, and these documents within 2 KiB.
8192 CONSTANT _ARN-REQ-CAP
2048 CONSTANT _ARN-DOC-CAP
\ The state the account part sends: 32 bytes of entropy in base64url.
43 CONSTANT _ARN-STATE-U

\ The port, aligned as a port must be for the HTTP POST.
CREATE _arn-port-store NET-IO-PORT-SIZE 7 + ALLOT
: _arn-port  ( -- port )  _arn-port-store 7 + -8 AND ;
CREATE _arn-net DANET-SIZE ALLOT
CREATE _arn-crlf 13 C, 10 C,
CREATE _arn-req _ARN-REQ-CAP ALLOT
CREATE _arn-body _ARN-DOC-CAP ALLOT
CREATE _arn-rsp _ARN-DOC-CAP ALLOT
VARIABLE _arn-req-u
VARIABLE _arn-body-u
VARIABLE _arn-rsp-u
VARIABLE _arn-rsp-pos
VARIABLE _arn-routed
VARIABLE _arn-polls
VARIABLE _arn-f-a
VARIABLE _arn-f-u
VARIABLE _arn-nonce-a
VARIABLE _arn-nonce-u
VARIABLE _arn-digits

: _arn-did$  ( -- a u )  S" did:plc:abcdefghijklmnopqrstuvwx" ;

\ ---- the request ----------------------------------------------------

\ The request's first index of the needle, or -1.
: _arn-find  ( needle-a needle-u -- index|-1 )
    _arn-f-u ! _arn-f-a !
    0
    BEGIN DUP _arn-f-u @ + _arn-req-u @ <= WHILE
        _arn-req OVER + _arn-f-u @ _arn-f-a @ _arn-f-u @ COMPARE 0= IF
            EXIT
        THEN
        1+
    REPEAT
    DROP -1 ;

: _arn-has?  ( needle-a needle-u -- flag )  _arn-find 0< 0= ;

\ ---- documents ------------------------------------------------------

: _arn-c  ( char -- )  _arn-body _arn-body-u @ + C!  1 _arn-body-u +! ;
: _arn-b,  ( a u -- )  _arn-body _arn-body-u @ + SWAP DUP _arn-body-u +! MOVE ;
: _arn-str  ( a u -- )  34 _arn-c _arn-b, 34 _arn-c ;
: _arn-key  ( a u -- )  _arn-str [CHAR] : _arn-c ;
: _arn-,  ( -- )  [CHAR] , _arn-c ;
: _arn-{  ( -- )  0 _arn-body-u !  [CHAR] { _arn-c ;
: _arn-}  ( -- )  [CHAR] } _arn-c ;
: _arn-list1  ( a u -- )  [CHAR] [ _arn-c _arn-str [CHAR] ] _arn-c ;
: _arn-list2  ( a u a u -- )
    [CHAR] [ _arn-c 2SWAP _arn-str _arn-, _arn-str [CHAR] ] _arn-c ;

: _arn-did-doc  ( -- )
    _arn-{
    S" id" _arn-key _arn-did$ _arn-str _arn-,
    S" alsoKnownAs" _arn-key S" at://alice.example.com" _arn-list1 _arn-,
    S" service" _arn-key [CHAR] [ _arn-c [CHAR] { _arn-c
    S" id" _arn-key S" #atproto_pds" _arn-str _arn-,
    S" type" _arn-key S" AtprotoPersonalDataServer" _arn-str _arn-,
    S" serviceEndpoint" _arn-key S" https://pds.example" _arn-str
    _arn-} [CHAR] ] _arn-c
    _arn-} ;

: _arn-rmeta  ( -- )
    _arn-{
    S" resource" _arn-key S" https://pds.example" _arn-str _arn-,
    S" authorization_servers" _arn-key S" https://auth.example" _arn-list1
    _arn-} ;

: _arn-asmeta  ( -- )
    _arn-{
    S" issuer" _arn-key S" https://auth.example" _arn-str _arn-,
    S" authorization_endpoint" _arn-key S" https://auth.example/authorize" _arn-str _arn-,
    S" token_endpoint" _arn-key S" https://auth.example/token" _arn-str _arn-,
    S" revocation_endpoint" _arn-key S" https://auth.example/revoke" _arn-str _arn-,
    S" pushed_authorization_request_endpoint" _arn-key
        S" https://auth.example/par" _arn-str _arn-,
    S" require_pushed_authorization_requests" _arn-key S" true" _arn-b, _arn-,
    S" response_types_supported" _arn-key S" code" _arn-list1 _arn-,
    S" grant_types_supported" _arn-key
        S" authorization_code" S" refresh_token" _arn-list2 _arn-,
    S" code_challenge_methods_supported" _arn-key S" S256" _arn-list1 _arn-,
    S" dpop_signing_alg_values_supported" _arn-key S" ES256" _arn-list1 _arn-,
    S" token_endpoint_auth_methods_supported" _arn-key
        S" none" S" private_key_jwt" _arn-list2 _arn-,
    S" scopes_supported" _arn-key S" atproto" S" transition:generic" _arn-list2 _arn-,
    S" token_endpoint_auth_signing_alg_values_supported" _arn-key
        S" ES256" _arn-list1 _arn-,
    S" authorization_response_iss_parameter_supported" _arn-key S" true" _arn-b, _arn-,
    S" client_id_metadata_document_supported" _arn-key S" true" _arn-b,
    _arn-} ;

\ The pushed request's answer: the request named by its state.
: _arn-par  ( -- )
    _arn-{
    S" request_uri" _arn-key
    34 _arn-c S" urn:ietf:params:oauth:request_uri:" _arn-b,
    S" &state=" _arn-find DUP 0< IF DROP ELSE 7 + _arn-req + _ARN-STATE-U _arn-b, THEN
    34 _arn-c _arn-,
    S" expires_in" _arn-key S" 299" _arn-b,
    _arn-} ;

: _arn-grant  ( -- )
    _arn-{
    S" access_token" _arn-key S" access-1" _arn-str _arn-,
    S" token_type" _arn-key S" DPoP" _arn-str _arn-,
    S" scope" _arn-key S" atproto transition:generic" _arn-str _arn-,
    S" sub" _arn-key _arn-did$ _arn-str _arn-,
    S" refresh_token" _arn-key S" refresh-1" _arn-str _arn-,
    S" expires_in" _arn-key S" 900" _arn-b,
    _arn-} ;

\ The request body's record key, "rkey":", and a created record: its URI
\ under the record key the request names, and its CID.
CREATE _arn-rkey  34 C, CHAR r C, CHAR k C, CHAR e C, CHAR y C, 34 C, CHAR : C, 34 C,
: _arn-created  ( -- )
    _arn-{
    S" uri" _arn-key 34 _arn-c
    S" at://" _arn-b, _arn-did$ _arn-b, S" /app.bsky.feed.post/" _arn-b,
    _arn-rkey 8 _arn-find DUP 0< IF DROP ELSE 8 + _arn-req + 13 _arn-b, THEN
    34 _arn-c _arn-,
    S" cid" _arn-key
        S" bafyreiaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" _arn-str
    _arn-} ;

: _arn-session  ( -- )
    _arn-{
    S" handle" _arn-key S" alice.example.com" _arn-str _arn-,
    S" did" _arn-key _arn-did$ _arn-str
    _arn-} ;

\ ---- responses ------------------------------------------------------

: _arn-out  ( a u -- )  _arn-rsp _arn-rsp-u @ + SWAP DUP _arn-rsp-u +! MOVE ;
: _arn-line  ( a u -- )  _arn-out _arn-crlf 2 _arn-out ;
: _arn-nonce!  ( a u -- )  _arn-nonce-u ! _arn-nonce-a ! ;

\ A response: the status line, the media type, a DPoP nonce when one is
\ set, and the body.
: _arn-respond  ( status-a status-u type-a type-u -- )
    0 _arn-rsp-u ! 0 _arn-rsp-pos !
    2SWAP _arn-line
    S" Content-Type: " _arn-out _arn-line
    _arn-nonce-u @ IF
        S" DPoP-Nonce: " _arn-out _arn-nonce-a @ _arn-nonce-u @ _arn-line
    THEN
    S" Content-Length: " _arn-out _arn-body-u @ NUM>STR _arn-line
    S" Connection: close" _arn-line
    _arn-crlf 2 _arn-out
    _arn-body _arn-body-u @ _arn-out
    0 _arn-nonce-u ! ;

: _arn-json  ( -- )  S" HTTP/1.1 200 OK" S" application/json" _arn-respond ;

: _arn-route  ( -- )
    -1 _arn-routed !
    S" GET /.well-known/atproto-did " _arn-has? IF
        0 _arn-body-u ! _arn-did$ _arn-b,
        S" HTTP/1.1 200 OK" S" text/plain" _arn-respond EXIT
    THEN
    S" GET /did:plc:" _arn-has? IF _arn-did-doc _arn-json EXIT THEN
    S" GET /.well-known/oauth-protected-resource " _arn-has? IF
        _arn-rmeta _arn-json EXIT
    THEN
    S" GET /.well-known/oauth-authorization-server " _arn-has? IF
        _arn-asmeta _arn-json EXIT
    THEN
    S" POST /par " _arn-has? IF
        _arn-par S" par-nonce-1" _arn-nonce!
        S" HTTP/1.1 201 Created" S" application/json" _arn-respond EXIT
    THEN
    S" POST /token " _arn-has? IF
        _arn-grant S" token-nonce-1" _arn-nonce! _arn-json EXIT
    THEN
    S" GET /xrpc/com.atproto.server.getSession " _arn-has? IF
        _arn-session S" pds-nonce-1" _arn-nonce! _arn-json EXIT
    THEN
    S" POST /xrpc/com.atproto.repo.createRecord " _arn-has? IF
        _arn-created S" pds-nonce-1" _arn-nonce! _arn-json EXIT
    THEN
    \ The revocation request: 200 whatever it names, as RFC 7009 answers
    \ a token revoked or already invalid; the body is not read.
    S" POST /revoke " _arn-has? IF
        0 _arn-body-u ! S" HTTP/1.1 200 OK" S" application/json" _arn-respond EXIT
    THEN
    0 _arn-body-u !
    S" HTTP/1.1 404 Not Found" S" text/plain" _arn-respond ;

\ ---- the port and Desk's network record -----------------------------

\ The port opens at once, takes the request whole, and answers it when it
\ is first read.
: _arn-open-start  ( context -- io-status )
    DROP 0 _arn-polls ! 0 _arn-req-u ! 0 _arn-routed ! NIO-S-PENDING ;

: _arn-open-poll  ( context -- io-status )
    DROP 1 _arn-polls +!
    _arn-polls @ 2 >= IF NIO-S-OK ELSE NIO-S-PENDING THEN ;

: _arn-send  ( buffer length context -- count io-status )
    DROP
    _arn-req-u @ OVER + _ARN-REQ-CAP <= IF
        2DUP _arn-req _arn-req-u @ + SWAP MOVE
        DUP _arn-req-u +!
    THEN
    NIP NIO-S-OK ;

: _arn-recv  ( buffer capacity context -- count io-status )
    DROP
    _arn-routed @ 0= IF _arn-route THEN
    _arn-rsp-u @ _arn-rsp-pos @ - MIN
    DUP 0= IF 2DROP 0 NIO-S-EOF EXIT THEN
    _arn-rsp _arn-rsp-pos @ + ROT 2 PICK MOVE
    DUP _arn-rsp-pos +! NIO-S-OK ;

: _arn-nothing  ( context -- ) DROP ;
: _arn-close-start  ( context -- io-status ) DROP NIO-S-PENDING ;
: _arn-close-poll  ( context -- io-status ) DROP NIO-S-OK ;

: _arn-wire  ( -- )
    _arn-port NIO-INIT
    _arn-port _arn-port NIO.CONTEXT !
    ['] _arn-open-start _arn-port NIO.OPEN-START-XT !
    ['] _arn-open-poll _arn-port NIO.OPEN-POLL-XT !
    ['] _arn-send _arn-port NIO.SEND-XT !
    ['] _arn-recv _arn-port NIO.RECV-XT !
    ['] _arn-nothing _arn-port NIO.POLL-XT !
    ['] _arn-nothing _arn-port NIO.CANCEL-XT !
    ['] _arn-close-start _arn-port NIO.CLOSE-START-XT !
    ['] _arn-close-poll _arn-port NIO.CLOSE-POLL-XT ! ;

: _arn-bind  ( target context -- port status )  2DROP _arn-wire _arn-port 0 ;
: _arn-release  ( port context -- status )  2DROP 0 ;
: _arn-refusal  ( context -- reason|0 )  DROP 0 ;

\ Lend Desk's account this network, before the account is first used.
: ACCOUNT-RECORDED-NET  ( -- )
    _arn-net DANET-SIZE 0 FILL
    ['] _arn-bind _arn-net DANET-BIND + !
    ['] _arn-release _arn-net DANET-RELEASE + !
    ['] _arn-refusal _arn-net DANET-REFUSAL + !
    _arn-net DESK-ACCOUNT-NET! ;
