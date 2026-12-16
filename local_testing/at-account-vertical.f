\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ The Bluesky account owner's vertical.
\
\ One owner signs in as the localhost OAuth client over a scripted network:
\ the handle's well-known address, its DID document, the PDS's protected
\ resource metadata and its authorization server's metadata, a pushed
\ authorization request that first meets a DPoP nonce challenge, the
\ pasted answer (wrong state, wrong issuer, not an address, then the right
\ one), a token request that also meets the challenge, and getSession.  It
\ then checks the session, renews a lapsed access token, loses a refused
\ renewal, sees a denial and another account's grant refused, and signs
\ out.  Signed in again, it is given up and set up anew over the same
\ folder, as across a restart: it opens the saved session once the keyring
\ is unlocked, finds the account's servers again for a renewal, signs out
\ when the session's two weeks are over, and signs out of a session it has
\ not yet opened.  Signing out of a session asks the server to revoke its
\ access token first: after a nonce challenge the server takes it; it
\ refuses; it closes the connection without an answer; and a server that
\ publishes no revocation endpoint is not asked.  Every name, token and
\ key is synthetic.  The transport seam wires each TLS adapter's port to
\ the scripted server below; the crypto seam makes deterministic proofs.

REQUIRE at-xrpc-auth-read-test.f

PROVIDED at-account-vertical

1700000000000 CONSTANT _ACV-T0
16384 CONSTANT _ACV-REQ-CAP
16384 CONSTANT _ACV-RSP-CAP

VARIABLE _acv-checks
VARIABLE _acv-fails
VARIABLE _acv-depth
VARIABLE _acv-now

CREATE _acv-account-store ATACCT-SIZE 7 + ALLOT
\ A borrower's exchange, which the account lends its session to.
CREATE _acv-lent-store AT-XRPC-EXCHANGE-SIZE 7 + ALLOT
CREATE _acv-lent-req AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN ALLOT
CREATE _acv-lent-body 1024 ALLOT
CREATE _acv-service-store XIO-SERVICE-SIZE 7 + ALLOT
CREATE _acv-port-store NET-IO-PORT-SIZE 7 + ALLOT
\ The account's vault has a RAM volume of its own: every sign-in seals
\ new records, and the RAM file system does not reuse what it frees.
CREATE _acv-ops VFS-OPS-SIZE ALLOT
CREATE _acv-binding-desc VFS-BINDING-DESC-SIZE ALLOT
VARIABLE _acv-arena
VARIABLE _acv-vfs

: _acv-account  ( -- account )  _acv-account-store 7 + -8 AND ;
: _acv-service  ( -- service )  _acv-service-store 7 + -8 AND ;
: _acv-port  ( -- port )  _acv-port-store 7 + -8 AND ;

: _acv-assert  ( flag -- )
    1 _acv-checks +!
    0= IF
        1 _acv-fails +!
        ." AT ACCOUNT ASSERT " _acv-checks @ . CR TX-FLUSH
    THEN ;

: _acv-status  ( actual expected -- )
    2DUP <> IF
        ." AT ACCOUNT STATUS actual/expected " 2DUP SWAP . . CR TX-FLUSH
    THEN
    = _acv-assert ;

: _acv-stack  ( -- )
    DEPTH _acv-depth @ <> IF
        ." AT ACCOUNT STACK " DEPTH . CR TX-FLUSH
    THEN
    DEPTH _acv-depth @ = _acv-assert ;

\ =====================================================================
\  The scripted network
\ =====================================================================

CREATE _acv-req _ACV-REQ-CAP ALLOT
CREATE _acv-rsp _ACV-RSP-CAP ALLOT
CREATE _acv-crlf 13 C, 10 C,
CREATE _acv-digits 24 ALLOT
CREATE _acv-state 48 ALLOT
VARIABLE _acv-req-u
VARIABLE _acv-rsp-u
VARIABLE _acv-rsp-pos
VARIABLE _acv-routed
VARIABLE _acv-polls
VARIABLE _acv-nonce-a
VARIABLE _acv-nonce-u
VARIABLE _acv-state-u
VARIABLE _acv-f-a
VARIABLE _acv-f-u
VARIABLE _acv-par-count
VARIABLE _acv-token-count
VARIABLE _acv-refresh-count
VARIABLE _acv-refresh-1-seen
VARIABLE _acv-session-count
VARIABLE _acv-unrouted
\ 0 grants this account; 1 grants another account; 2 refuses renewals.
VARIABLE _acv-token-mode
\ The handle's HTTPS address: the GETs it answered, and whether it knows
\ no account, as for a handle published only through DNS.
VARIABLE _acv-handle-gets
VARIABLE _acv-handle-missing
\ The scripted name server: 0 knows no record (NXDOMAIN); 1 answers each
\ _atproto query with the account's DID.  The queries it answered.
VARIABLE _acv-dns-mode
VARIABLE _acv-dns-queries
VARIABLE _acv-dns-a
VARIABLE _acv-dns-u
\ Every request the scripted server answered, and a count to compare.
VARIABLE _acv-requests
VARIABLE _acv-mark
\ The session's end before a restart.
VARIABLE _acv-end
\ The revocation endpoint: 0 meets a first request with a nonce challenge
\ and takes the retry; 1 refuses with 503; 2 closes the connection with
\ no answer.  The requests it saw, whether each was as the reference
\ client sends one, and whether the metadata leaves the endpoint out.
VARIABLE _acv-revoke-mode
VARIABLE _acv-revoke-count
VARIABLE _acv-revoke-ok
VARIABLE _acv-no-revocation

: _acv-did$  ( -- a u )  S" did:plc:abcdefghijklmnopqrstuvwx" ;

\ The request's first index of the needle, or -1.
: _acv-find  ( needle-a needle-u -- index|-1 )
    _acv-f-u ! _acv-f-a !
    0
    BEGIN DUP _acv-f-u @ + _acv-req-u @ <= WHILE
        _acv-req OVER + _acv-f-u @ _acv-f-a @ _acv-f-u @ COMPARE 0= IF
            EXIT
        THEN
        1+
    REPEAT
    DROP -1 ;

: _acv-has?  ( needle-a needle-u -- flag )  _acv-find 0< 0= ;

: _acv-out  ( a u -- )
    _acv-rsp _acv-rsp-u @ + SWAP DUP _acv-rsp-u +! MOVE ;

: _acv-line  ( a u -- )  _acv-out _acv-crlf 2 _acv-out ;

: _acv-number  ( n -- )
    DUP 0= IF DROP S" 0" _acv-out EXIT THEN
    0 SWAP
    BEGIN DUP WHILE
        10 /MOD SWAP [CHAR] 0 +
        ROT DUP >R _acv-digits + C! R> 1+ SWAP
    REPEAT
    DROP
    BEGIN DUP WHILE 1- DUP _acv-digits + 1 _acv-out REPEAT
    DROP ;

: _acv-nonce!  ( a u -- )  _acv-nonce-u ! _acv-nonce-a ! ;

\ A response: the status line, the media type, a DPoP nonce when one is
\ set, and the body in the profile fixture's body buffer.
: _acv-respond  ( status-a status-u type-a type-u -- )
    0 _acv-rsp-u ! 0 _acv-rsp-pos !
    2SWAP _acv-line
    S" Content-Type: " _acv-out _acv-line
    _acv-nonce-u @ IF
        S" DPoP-Nonce: " _acv-out _acv-nonce-a @ _acv-nonce-u @ _acv-line
    THEN
    S" Content-Length: " _acv-out _atopt-body-u @ _acv-number
    _acv-crlf 2 _acv-out
    S" Connection: close" _acv-line
    _acv-crlf 2 _acv-out
    _atopt-body _atopt-body-u @ _acv-out
    0 _acv-nonce-u ! ;

: _acv-ok-json  ( -- )  S" HTTP/1.1 200 OK" S" application/json" _acv-respond ;

: _acv-error-body  ( error-a error-u -- )
    _atopt-reset-body _atopt-lbrace
    S" error" _atopt-key _atopt-string
    _atopt-rbrace ;

: _acv-route-handle  ( -- )
    1 _acv-handle-gets +!
    _atopt-reset-body
    _acv-handle-missing @ IF
        S" 404 page not found" _atopt-text
        S" HTTP/1.1 404 Not Found" S" text/plain" _acv-respond EXIT
    THEN
    _acv-did$ _atopt-text
    S" HTTP/1.1 200 OK" S" text/plain" _acv-respond ;

: _acv-route-did  ( -- )
    _atopt-reset-body _atopt-lbrace
    S" id" _atopt-key _acv-did$ _atopt-string _atopt-comma
    S" alsoKnownAs" _atopt-key _atopt-lbracket
    S" at://alice.example.com" _atopt-string _atopt-rbracket _atopt-comma
    S" service" _atopt-key _atopt-lbracket _atopt-lbrace
    S" id" _atopt-key S" #atproto_pds" _atopt-string _atopt-comma
    S" type" _atopt-key S" AtprotoPersonalDataServer" _atopt-string
    _atopt-comma
    S" serviceEndpoint" _atopt-key S" https://pds.example" _atopt-string
    _atopt-rbrace _atopt-rbracket
    _atopt-rbrace
    _acv-ok-json ;

: _acv-route-rmeta  ( -- )
    _atopt-rmeta-defaults _atopt-build-rmeta _acv-ok-json ;

\ The authorization server publishes a revocation endpoint, as bsky.social
\ does, unless a stage leaves it out.
: _acv-route-asmeta  ( -- )
    _atopt-as-defaults
    _acv-no-revocation @ 0= IF
        S" https://auth.example/revoke" _atopt-revocation-u ! _atopt-revocation-a !
    THEN
    _atopt-build-asmeta _acv-ok-json ;

\ The authorization transaction's state, from the request's form.
: _acv-capture-state  ( -- )
    S" &state=" _acv-find DUP 0< IF DROP EXIT THEN
    7 + _acv-req + _acv-state O2CODE-STATE-SIZE MOVE
    O2CODE-STATE-SIZE _acv-state-u ! ;

: _acv-route-par  ( -- )
    1 _acv-par-count +!
    _acv-capture-state
    _acv-par-count @ 1 = IF
        S" use_dpop_nonce" _acv-error-body S" par-nonce-1" _acv-nonce!
        S" HTTP/1.1 400 Bad Request" S" application/json" _acv-respond EXIT
    THEN
    _atopt-reset-body _atopt-lbrace
    S" request_uri" _atopt-key
    S" urn:ietf:params:oauth:request_uri:req-1" _atopt-string _atopt-comma
    S" expires_in" _atopt-key S" 299" _atopt-text
    _atopt-rbrace
    S" par-nonce-2" _acv-nonce!
    S" HTTP/1.1 201 Created" S" application/json" _acv-respond ;

: _acv-grant-body  ( access-a access-u refresh-a refresh-u -- )
    _atopt-reset-body _atopt-lbrace
    S" access_token" _atopt-key 2SWAP _atopt-string _atopt-comma
    S" token_type" _atopt-key S" DPoP" _atopt-string _atopt-comma
    S" scope" _atopt-key S" atproto transition:generic" _atopt-string
    _atopt-comma
    S" sub" _atopt-key
    _acv-token-mode @ 1 = IF
        S" did:plc:zyxwvutsrqponmlkjihgfedc"
    ELSE
        _acv-did$
    THEN
    _atopt-string _atopt-comma
    S" refresh_token" _atopt-key _atopt-string _atopt-comma
    S" expires_in" _atopt-key S" 900" _atopt-text
    _atopt-rbrace ;

: _acv-route-token  ( -- )
    1 _acv-token-count +!
    S" grant_type=refresh_token" _acv-has? IF
        1 _acv-refresh-count +!
        S" refresh_token=refresh-1" _acv-has? IF 1 _acv-refresh-1-seen +! THEN
        _acv-token-mode @ 2 = IF
            S" invalid_grant" _acv-error-body S" token-nonce-3" _acv-nonce!
            S" HTTP/1.1 400 Bad Request" S" application/json" _acv-respond
            EXIT
        THEN
        S" access-2" S" refresh-2" _acv-grant-body
        S" token-nonce-3" _acv-nonce! _acv-ok-json EXIT
    THEN
    _acv-token-count @ 1 = IF
        S" use_dpop_nonce" _acv-error-body S" token-nonce-1" _acv-nonce!
        S" HTTP/1.1 400 Bad Request" S" application/json" _acv-respond EXIT
    THEN
    S" access-1" S" refresh-1" _acv-grant-body
    S" token-nonce-2" _acv-nonce! _acv-ok-json ;

: _acv-route-session  ( -- )
    1 _acv-session-count +!
    _atopt-reset-body _atopt-lbrace
    S" handle" _atopt-key S" alice.example.com" _atopt-string _atopt-comma
    S" did" _atopt-key _acv-did$ _atopt-string
    _atopt-rbrace
    S" pds-nonce-1" _acv-nonce! _acv-ok-json ;

\ A revocation request as the reference client sends one: the session's
\ access token and the client in the form, a DPoP proof made for the
\ endpoint under NONCE with no ath, and no Authorization, while the
\ session is still held.  The crypto seam keeps the last proof's input.
: _acv-revoke-request?  ( nonce-a nonce-u -- flag )
    _O2PKD-DPOP-NONCE-A @ _O2PKD-DPOP-NONCE-U @ COMPARE 0=
    S" token=access-1&client_id=http%3A%2F%2Flocalhost%3Fscope%3Datproto%2520transition%253Ageneric"
    _acv-has? AND
    S" DPoP: deterministic-dpop-proof" _acv-has? AND
    S" Authorization:" _acv-has? 0= AND
    _O2PKD-DPOP-HTM-A @ _O2PKD-DPOP-HTM-U @ S" POST" COMPARE 0= AND
    _O2PKD-DPOP-HTU-A @ _O2PKD-DPOP-HTU-U @ S" https://auth.example/revoke"
    COMPARE 0= AND
    _O2PKD-DPOP-TOKEN-U @ 0= AND
    _acv-account ATACC.SESSION-GEN @ 0<> AND ;

\ The first request carries the nonce the token's grant left; a retry,
\ the one the challenge set.
: _acv-route-revoke  ( -- )
    1 _acv-revoke-count +!
    _acv-revoke-count @ 1 = IF S" token-nonce-2" ELSE S" revoke-nonce-1" THEN
    _acv-revoke-request? 0= IF 0 _acv-revoke-ok ! THEN
    _atopt-reset-body
    _acv-revoke-mode @ 2 = IF 0 _acv-rsp-u ! 0 _acv-rsp-pos ! EXIT THEN
    _acv-revoke-mode @ 1 = IF
        S" HTTP/1.1 503 Service Unavailable" S" text/plain" _acv-respond EXIT
    THEN
    _acv-revoke-count @ 1 = IF
        S" use_dpop_nonce" _acv-error-body S" revoke-nonce-1" _acv-nonce!
        S" HTTP/1.1 400 Bad Request" S" application/json" _acv-respond EXIT
    THEN
    S" HTTP/1.1 200 OK" S" application/json" _acv-respond ;

: _acv-route  ( -- )
    -1 _acv-routed !  1 _acv-requests +!
    S" GET /.well-known/atproto-did " _acv-has? IF _acv-route-handle EXIT THEN
    S" GET /did:plc:" _acv-has? IF _acv-route-did EXIT THEN
    S" GET /.well-known/oauth-protected-resource " _acv-has? IF
        _acv-route-rmeta EXIT
    THEN
    S" GET /.well-known/oauth-authorization-server " _acv-has? IF
        _acv-route-asmeta EXIT
    THEN
    S" POST /par " _acv-has? IF _acv-route-par EXIT THEN
    S" POST /token " _acv-has? IF _acv-route-token EXIT THEN
    S" POST /revoke " _acv-has? IF _acv-route-revoke EXIT THEN
    S" GET /xrpc/com.atproto.server.getSession " _acv-has? IF
        _acv-route-session EXIT
    THEN
    1 _acv-unrouted +!
    _atopt-reset-body
    S" HTTP/1.1 404 Not Found" S" text/plain" _acv-respond ;

\ The scripted name server's answer to a query, in the adapter's arena:
\ the query's header and question, as a response, then a TXT record for
\ the question's name when it knows one.
: _acv-dns-txt$  ( -- a u )  S" did=did:plc:abcdefghijklmnopqrstuvwx" ;
: _acv-dns-c,  ( byte -- )  _acv-dns-a @ _acv-dns-u @ + C!  1 _acv-dns-u +! ;

: _acv-dns  ( query-a query-u arena -- response-u )
    1 _acv-dns-queries +!
    _acv-dns-a !  DUP _acv-dns-u !  _acv-dns-a @ SWAP MOVE
    _acv-dns-a @ 2 + DUP C@ 128 OR SWAP C!
    _acv-dns-mode @ 0= IF 131 _acv-dns-a @ 3 + C!  _acv-dns-u @ EXIT THEN
    128 _acv-dns-a @ 3 + C!  1 _acv-dns-a @ 7 + C!
    192 _acv-dns-c, 12 _acv-dns-c,  0 _acv-dns-c, 16 _acv-dns-c,
    0 _acv-dns-c, 1 _acv-dns-c,
    0 _acv-dns-c, 0 _acv-dns-c, 1 _acv-dns-c, 44 _acv-dns-c,
    0 _acv-dns-c, _acv-dns-txt$ NIP 1+ _acv-dns-c,
    _acv-dns-txt$ NIP _acv-dns-c,
    _acv-dns-txt$ _acv-dns-a @ _acv-dns-u @ + SWAP DUP _acv-dns-u +! MOVE
    _acv-dns-u @ ;

\ The port's callbacks: open at once, take the request whole, answer it
\ when it is first read.
: _acv-open-start  ( context -- io-status )
    DROP 0 _acv-polls ! 0 _acv-req-u ! 0 _acv-routed ! NIO-S-PENDING ;

: _acv-open-poll  ( context -- io-status )
    DROP 1 _acv-polls +!
    _acv-polls @ 2 >= IF NIO-S-OK ELSE NIO-S-PENDING THEN ;

: _acv-send  ( buffer length context -- count io-status )
    DROP
    _acv-req-u @ OVER + _ACV-REQ-CAP <= IF
        2DUP _acv-req _acv-req-u @ + SWAP MOVE
        DUP _acv-req-u +!
    THEN
    NIP NIO-S-OK ;

: _acv-recv  ( buffer capacity context -- count io-status )
    DROP
    _acv-routed @ 0= IF _acv-route THEN
    _acv-rsp-u @ _acv-rsp-pos @ - MIN
    DUP 0= IF 2DROP 0 NIO-S-EOF EXIT THEN
    _acv-rsp _acv-rsp-pos @ + ROT 2 PICK MOVE
    DUP _acv-rsp-pos +! NIO-S-OK ;

: _acv-nothing  ( context -- ) DROP ;
: _acv-close-start  ( context -- io-status ) DROP NIO-S-PENDING ;
: _acv-close-poll  ( context -- io-status ) DROP NIO-S-OK ;

: _acv-wire  ( port -- )
    DUP NIO-INIT
    DUP DUP NIO.CONTEXT !
    ['] _acv-open-start OVER NIO.OPEN-START-XT !
    ['] _acv-open-poll OVER NIO.OPEN-POLL-XT !
    ['] _acv-send OVER NIO.SEND-XT !
    ['] _acv-recv OVER NIO.RECV-XT !
    ['] _acv-nothing OVER NIO.POLL-XT !
    ['] _acv-nothing OVER NIO.CANCEL-XT !
    ['] _acv-close-start OVER NIO.CLOSE-START-XT !
    ['] _acv-close-poll SWAP NIO.CLOSE-POLL-XT ! ;

\ The owner's HTTPS port binding: every hop leases the scripted port.
: _acv-bind  ( target context -- port status )
    2DROP _acv-port DUP _acv-wire 0 ;

: _acv-release  ( port context -- status )  2DROP 0 ;

\ =====================================================================
\  Driving the owner
\ =====================================================================

\ What the owner and the scripted server report, when a drive stalls.
: _acv-diag  ( -- )
    ." AT ACCOUNT DIAG phase " _acv-account ATACCT-PHASE@ .
    ." reason " _acv-account ATACCT-REASON@ .
    ." detail " _acv-account ATACC.DETAIL @ .
    ." step " _acv-account ATACC.STEP @ .
    ." busy " _acv-account ATACCT-BUSY? .
    ." par " _acv-par-count @ . ." token " _acv-token-count @ .
    ." session " _acv-session-count @ . ." unrouted " _acv-unrouted @ .
    CR TX-FLUSH ;

\ Step the I/O service and the owner until the predicate holds.  Each
\ stage stops where its sealed vault writes, about 80 million steps each,
\ keep it within the stage's ceiling.
: _acv-until  ( predicate-xt -- flag )
    1000
    BEGIN DUP WHILE
        1-
        _acv-service XIO-TICK
        _acv-now @ _acv-account ATACCT-TICK DROP
        OVER EXECUTE IF 2DROP -1 EXIT THEN
    REPEAT
    2DROP _acv-diag 0 ;

VARIABLE _acv-goal
: _acv-at-goal?  ( -- flag )
    _acv-account ATACCT-PHASE@ _acv-goal @ =
    _acv-account ATACCT-BUSY? 0= AND ;

\ Until the owner rests in PHASE.
: _acv-run  ( phase -- flag )  _acv-goal ! ['] _acv-at-goal? _acv-until ;

\ The renewal's points: claimed, the token request out, committed and
\ ready to confirm; signing out with the session wiped.
: _acv-claimed?  ( -- flag )  _acv-account ATACC.AFTER @ 1 = ;
: _acv-sending?  ( -- flag )
    _acv-account ATACCT-BUSY? _acv-account ATACC.STEP @ 3 = AND ;
: _acv-committed?  ( -- flag )
    _acv-account ATACCT-BUSY? 0= _acv-account ATACC.AFTER @ -1 = AND ;
: _acv-wiped?  ( -- flag )
    _acv-account ATACCT-PHASE@ ATACCT-SIGNING-OUT =
    _acv-account ATACC.SESSION-GEN @ 0= AND ;

: _acv-sign-in-counts  ( -- )
    0 _acv-par-count ! 0 _acv-token-count ! 0 _acv-state-u ! ;

: _acv-begin  ( identifier-a identifier-u -- )
    _acv-sign-in-counts
    _acv-now @ _acv-account ATACCT-BEGIN ATACCT-S-OK _acv-status
    ATACCT-WAITING _acv-run _acv-assert
    _acv-par-count @ 2 = _acv-assert
    _acv-state-u @ O2CODE-STATE-SIZE = _acv-assert ;

\ The pasted answer, built in parts.
CREATE _acv-answer 512 ALLOT
VARIABLE _acv-answer-u

: _acv-a,  ( a u -- )
    _acv-answer _acv-answer-u @ + SWAP DUP _acv-answer-u +! MOVE ;
: _acv-a-start  ( -- )  0 _acv-answer-u ! S" http://127.0.0.1/?state=" _acv-a, ;
: _acv-a-state  ( -- )  _acv-state _acv-state-u @ _acv-a, ;
: _acv-a-iss  ( -- )  S" &iss=https%3A%2F%2Fauth.example" _acv-a, ;
: _acv-answer!  ( -- status )
    _acv-answer _acv-answer-u @ _acv-now @ _acv-account ATACCT-ANSWER ;

: _acv-right-answer  ( -- )
    _acv-a-start _acv-a-state _acv-a-iss S" &code=code-1" _acv-a,
    _acv-answer! ATACCT-S-OK _acv-status ;

\ =====================================================================
\  Stages
\ =====================================================================

: _ACV-SETUP  ( -- )
    _ATXR-SETUP
    0 _acv-checks ! 0 _acv-fails ! DEPTH _acv-depth !
    0 _acv-unrouted ! 0 _acv-session-count ! 0 _acv-refresh-count !
    0 _acv-refresh-1-seen ! 0 _acv-token-mode !
    _ACV-T0 _acv-now !
    16777216 A-XMEM ARENA-NEW 0 _acv-status _acv-arena !
    VFS-RAM-OPS _acv-ops VFS-OPS-SIZE CMOVE
    VFS-RAM-BINDING _acv-binding-desc VFS-BINDING-DESC-SIZE CMOVE
    _acv-ops _acv-binding-desc VB.OPS !
    _acv-arena @ _acv-binding-desc 0 VFS-NEW 0 _acv-status
    DUP 0<> _acv-assert _acv-vfs !
    S" acct" _acv-vfs @ VFS-MKDIR 0 _acv-status
    _acv-service XIO-SERVICE-SIZE 0 FILL
    _acv-service XIO-SERVICE-INIT XIO-S-OK _acv-status
    ['] _acv-wire ACVT-WIRE-XT !
    ['] _acv-dns ACVT-DNS-XT !  0 _acv-dns-mode !
    0 _acv-revoke-mode !  0 _acv-revoke-count !  0 _acv-no-revocation !
    \ The machine signs in first with no keyring yet: the keyring is
    \ opened again over a file that is not there.
    _atxr-keyring @ KEYRING-FINI
    S" /keyring-fresh" _atxr-place @ _atxr-keyring @ KEYRING-INIT
        KEYRING-S-OK _acv-status
    _atxr-keyring @ KEYRING-STATE@ KEYRING-ABSENT = _acv-assert
    _acv-vfs @ S" /acct" _atxr-keyring @ _acv-account ATACCT-INIT
        ATACCT-S-OK _acv-status
    _acv-service 1 1 0 ['] _acv-bind ['] _acv-release _acv-account
        ATACCT-BIND! ATACCT-S-OK _acv-status
    _acv-account ATACCT-PHASE@ ATACCT-SIGNED-OUT = _acv-assert
    _acv-stack ;

\ The sign-in waits for the keyring, which it has asked for.
: _acv-wants-keyring?  ( -- flag )
    _acv-account ATACCT-REASON@ ATACCT-R-LOCKED =
    _atxr-keyring @ KEYRING-WANTED? AND ;

\ A handle as a person types it finds the account and its server; on a
\ machine with no keyring yet it waits until one is set up; the request
\ meets the nonce challenge once; the link is the server's.
: _ACV-SIGN-IN-LINK  ( -- )
    _acv-sign-in-counts
    S"  @Alice.Example.com " _acv-now @ _acv-account ATACCT-BEGIN
        ATACCT-S-OK _acv-status
    ['] _acv-wants-keyring? _acv-until _acv-assert
    _acv-account ATACCT-PHASE@ ATACCT-ASKING = _acv-assert
    _atxr-passphrase _ATXR-KEYRING-ITERATIONS _atxr-keyring @
        KEYRING-SETUP KEYRING-S-PENDING _acv-status
    _atxr-keyring-run KEYRING-S-OK _acv-status
    _atxr-keyring @ KEYRING-WANTED? 0= _acv-assert
    ATACCT-WAITING _acv-run _acv-assert
    _acv-par-count @ 2 = _acv-assert
    _acv-state-u @ O2CODE-STATE-SIZE = _acv-assert
    _acv-account ATACCT-HANDLE$ S" alice.example.com" COMPARE 0= _acv-assert
    _acv-account ATACCT-DID$ _acv-did$ COMPARE 0= _acv-assert
    _acv-account ATACCT-LINK$
    2DUP S" https://auth.example/authorize?" _atxr-contains? _acv-assert
    2DUP S" client_id=http%3A%2F%2Flocalhost%3Fscope%3Datproto%2520transition%253Ageneric"
        _atxr-contains? _acv-assert
    S" request_uri=urn%3Aietf%3Aparams%3Aoauth%3Arequest_uri%3Areq-1"
        _atxr-contains? _acv-assert
    _acv-unrouted @ 0= _acv-assert
    _acv-stack ;

\ Addresses that are not this sign-in's leave it waiting; the right one,
\ blanks and all and without its scheme, finishes it.
: _ACV-ANSWERS  ( -- )
    _acv-a-start S" AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA" _acv-a,
    _acv-a-iss S" &code=code-1" _acv-a,
    _acv-answer! ATACCT-S-ANSWER _acv-status
    _acv-a-start _acv-a-state S" &iss=https%3A%2F%2Fother.example" _acv-a,
    S" &code=code-1" _acv-a,
    _acv-answer! ATACCT-S-ANSWER _acv-status
    S" https://bsky.app/" _acv-now @ _acv-account ATACCT-ANSWER
        ATACCT-S-ANSWER _acv-status
    _acv-account ATACCT-PHASE@ ATACCT-WAITING = _acv-assert
    _acv-account ATACCT-REASON@ ATACCT-R-ANSWER = _acv-assert

    0 _acv-answer-u ! S"   127.0.0.1/?state=" _acv-a, _acv-a-state _acv-a-iss
    S" &code=code-1  " _acv-a,
    _acv-answer! ATACCT-S-OK _acv-status
    _acv-account ATACCT-PHASE@ ATACCT-FINISHING = _acv-assert
    ATACCT-SIGNED-IN _acv-run _acv-assert
    _acv-token-count @ 2 = _acv-assert
    _acv-session-count @ 1 = _acv-assert
    _acv-account ATACCT-REASON@ ATACCT-R-NONE = _acv-assert
    _acv-account ATACCT-SESSION-END@
        _ACV-T0 ATACCT-SESSION-MS + = _acv-assert
    _acv-stack ;

\ A check before the access token lapses asks getSession only.
: _ACV-CHECK-FRESH  ( -- )
    _acv-now @ _acv-account ATACCT-CHECK ATACCT-S-OK _acv-status
    ATACCT-SIGNED-IN _acv-run _acv-assert
    _acv-refresh-count @ 0= _acv-assert
    _acv-session-count @ 2 = _acv-assert
    _acv-stack ;

\ After it lapses the refresh token renews it first, a stage per durable
\ step: the claim, the token lent and sent, the rotated grant committed,
\ and getSession over the new token.
: _acv-lent  ( -- exchange )  _acv-lent-store 7 + -8 AND ;
: _acv-lent-state  ( -- state )  _acv-lent AT-XRPC-EXCHANGE-STATE@ DROP ;

\ Signed in, the account lends its session to a borrower's exchange,
\ which is bound to it until given back; lending it again changes
\ nothing.  It is lent again, and kept, for the refused renewal below.
: _ACV-LEND  ( -- )
    _acv-lent-req AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN _acv-lent-body 1024
        _acv-lent AT-XRPC-EXCHANGE-INIT
        AT-XRPC-EXCHANGE-S-OK _acv-status
    _acv-lent _acv-account ATACCT-LEND ATACCT-S-OK _acv-status
    _acv-lent-state AT-XRPC-EXCHANGE-STATE-BOUND = _acv-assert
    _acv-lent _acv-account ATACCT-LEND ATACCT-S-OK _acv-status
    _acv-account _AC-LENT-N 1 = _acv-assert
    _acv-lent _acv-account ATACCT-RETURN ATACCT-S-OK _acv-status
    _acv-lent-state AT-XRPC-EXCHANGE-STATE-IDLE = _acv-assert
    _acv-account _AC-LENT-N 0= _acv-assert
    _acv-lent _acv-account ATACCT-RETURN ATACCT-S-INVALID _acv-status
    _acv-lent _acv-account ATACCT-LEND ATACCT-S-OK _acv-status
    _acv-stack ;

: _ACV-RENEW-CLAIM  ( -- )
    _acv-now @ 901000 + _acv-now !
    _acv-now @ _acv-account ATACCT-CHECK ATACCT-S-OK _acv-status
    ['] _acv-claimed? _acv-until _acv-assert
    _acv-stack ;

: _ACV-RENEW-SEND  ( -- )
    ['] _acv-sending? _acv-until _acv-assert
    _acv-stack ;

: _ACV-RENEW-COMMIT  ( -- )
    ['] _acv-committed? _acv-until _acv-assert
    _acv-refresh-count @ 1 = _acv-assert
    _acv-refresh-1-seen @ 1 = _acv-assert
    _acv-stack ;

: _ACV-RENEW-CONFIRM  ( -- )
    ATACCT-SIGNED-IN _acv-run _acv-assert
    _acv-session-count @ 3 = _acv-assert
    _acv-account ATACCT-REASON@ ATACCT-R-NONE = _acv-assert
    _acv-stack ;

\ A refused renewal signs out: the lent refresh token may not be lent
\ again.  The session's tokens are wiped, then the key is revoked.
: _ACV-REFUSED-CLAIM  ( -- )
    2 _acv-token-mode !
    _acv-now @ 901000 + _acv-now !
    _acv-now @ _acv-account ATACCT-CHECK ATACCT-S-OK _acv-status
    ['] _acv-claimed? _acv-until _acv-assert
    _acv-stack ;

: _ACV-REFUSED-SEND  ( -- )
    ['] _acv-sending? _acv-until _acv-assert
    _acv-stack ;

: _ACV-REFUSED  ( -- )
    ['] _acv-wiped? _acv-until _acv-assert
    _acv-refresh-count @ 2 = _acv-assert
    _acv-account ATACCT-REASON@ ATACCT-R-RENEWAL = _acv-assert
    _acv-account ATACCT-DID$ NIP 0= _acv-assert
    _acv-stack ;

: _ACV-REFUSED-OUT  ( -- )
    ATACCT-SIGNED-OUT _acv-run _acv-assert
    \ The sign-out unbound the exchange lent the session before wiping it,
    \ and a signed-out account has none to lend.
    _acv-lent-state AT-XRPC-EXCHANGE-STATE-IDLE = _acv-assert
    _acv-account _AC-LENT-N 0= _acv-assert
    _acv-lent _acv-account ATACCT-LEND ATACCT-S-SIGNED-OUT _acv-status
    _acv-account ATACCT-REASON@ ATACCT-R-RENEWAL = _acv-assert
    _acv-account ATACCT-LINK$ NIP 0= _acv-assert
    0 _acv-token-mode !
    _acv-stack ;

\ A new sign-in, as far as its link.
: _ACV-LINK  ( -- )
    S" alice.example.com" _acv-begin
    _acv-stack ;

\ The person declines in the browser.
: _ACV-DECLINED  ( -- )
    _acv-a-start _acv-a-state _acv-a-iss S" &error=access_denied" _acv-a,
    _acv-answer! ATACCT-S-OK _acv-status
    _acv-account ATACCT-PHASE@ ATACCT-SIGNING-OUT = _acv-assert
    ATACCT-SIGNED-OUT _acv-run _acv-assert
    _acv-account ATACCT-REASON@ ATACCT-R-DECLINED = _acv-assert
    _acv-stack ;

\ The server grants another account than the one asked for.
: _ACV-OTHER-ACCOUNT  ( -- )
    1 _acv-token-mode !
    _acv-right-answer
    ATACCT-SIGNED-OUT _acv-run _acv-assert
    _acv-token-count @ 2 = _acv-assert
    _acv-account ATACCT-REASON@ ATACCT-R-GRANT = _acv-assert
    0 _acv-token-mode !
    _acv-stack ;

\ A DID as the identifier finds the same account and its verified handle.
: _ACV-DID-LINK  ( -- )
    _acv-did$ _acv-begin
    _acv-account ATACCT-HANDLE$ S" alice.example.com" COMPARE 0= _acv-assert
    _acv-stack ;

: _ACV-DID-SIGN-IN  ( -- )
    _acv-right-answer
    ATACCT-SIGNED-IN _acv-run _acv-assert
    _acv-stack ;

\ Whether the account's record is in its folder.
: _acv-record?  ( -- flag )
    S" /acct/account" VFS-FF-READ _acv-vfs @ VFS-OPEN? IF DROP 0 EXIT THEN
    VFS-CLOSE? DROP -1 ;

\ The sign-in's record is written in the tick after getSession confirms.
: _acv-saved?  ( -- flag )  _acv-account ATACC.SAVED @ 1 = ;

: _ACV-SAVED  ( -- )
    ['] _acv-saved? _acv-until _acv-assert
    _acv-record? _acv-assert
    _acv-account ATACCT-SESSION-END@ _acv-end !
    _acv-stack ;

\ A restart: the owner is given up and set up again over the same folder.
: _acv-again  ( -- )
    _acv-account ATACCT-FINI ATACCT-S-OK _acv-status
    _acv-vfs @ S" /acct" _atxr-keyring @ _acv-account ATACCT-INIT
        ATACCT-S-OK _acv-status
    _acv-service 1 1 0 ['] _acv-bind ['] _acv-release _acv-account
        ATACCT-BIND! ATACCT-S-OK _acv-status ;

\ After a reboot the keyring is locked.  The account finds its saved
\ session, shows it at once, and waits for the keyring it has asked for.
: _ACV-RESTART  ( -- )
    _atxr-keyring @ KEYRING-LOCK
    _acv-again
    _acv-account ATACCT-PHASE@ ATACCT-OPENING = _acv-assert
    _acv-account ATACCT-HANDLE$ S" alice.example.com" COMPARE 0= _acv-assert
    _acv-account ATACCT-DID$ _acv-did$ COMPARE 0= _acv-assert
    _acv-account ATACCT-SESSION-END@ _acv-end @ = _acv-assert
    ['] _acv-wants-keyring? _acv-until _acv-assert
    _acv-account ATACCT-PHASE@ ATACCT-OPENING = _acv-assert
    _acv-stack ;

\ Unlocked, the session opens from the vault with no request.
: _ACV-REOPENED  ( -- )
    _acv-requests @ _acv-mark !
    _atxr-unlock
    ATACCT-SIGNED-IN _acv-run _acv-assert
    _acv-requests @ _acv-mark @ = _acv-assert
    _acv-account ATACCT-REASON@ ATACCT-R-NONE = _acv-assert
    _acv-stack ;

\ Its access token has lapsed: a check finds the account again from its
\ DID (its document, its handle, the PDS's and the authorization server's
\ metadata), then renews the token with the saved refresh token.
: _ACV-REOPEN-CLAIM  ( -- )
    0 _acv-refresh-count ! 0 _acv-refresh-1-seen ! 0 _acv-session-count !
    _acv-requests @ _acv-mark !
    _acv-now @ 901000 + _acv-now !
    _acv-now @ _acv-account ATACCT-CHECK ATACCT-S-OK _acv-status
    ['] _acv-claimed? _acv-until _acv-assert
    _acv-requests @ _acv-mark @ - 4 = _acv-assert
    _acv-stack ;

: _ACV-REOPEN-COMMIT  ( -- )
    ['] _acv-committed? _acv-until _acv-assert
    _acv-refresh-count @ 1 = _acv-assert
    _acv-refresh-1-seen @ 1 = _acv-assert
    _acv-stack ;

: _ACV-REOPEN-CONFIRM  ( -- )
    ATACCT-SIGNED-IN _acv-run _acv-assert
    _acv-session-count @ 1 = _acv-assert
    _acv-account ATACCT-REASON@ ATACCT-R-NONE = _acv-assert
    _acv-account ATACCT-HANDLE$ S" alice.example.com" COMPARE 0= _acv-assert
    _acv-account ATACC.SAVED @ 1 = _acv-assert
    _acv-stack ;

\ A restart with the keyring unlocked opens the session without asking.
: _ACV-RESTART-2  ( -- )
    _acv-again
    _acv-account ATACCT-PHASE@ ATACCT-OPENING = _acv-assert
    ATACCT-SIGNED-IN _acv-run _acv-assert
    _atxr-keyring @ KEYRING-WANTED? 0= _acv-assert
    _acv-stack ;

\ After its two weeks a check signs the session out, its record first.
: _ACV-ENDED  ( -- )
    _acv-account ATACCT-SESSION-END@ _acv-now !
    _acv-now @ _acv-account ATACCT-CHECK ATACCT-S-OK _acv-status
    _acv-account ATACCT-PHASE@ ATACCT-SIGNING-OUT = _acv-assert
    ['] _acv-wiped? _acv-until _acv-assert
    _acv-record? 0= _acv-assert
    _acv-stack ;

: _ACV-ENDED-OUT  ( -- )
    ATACCT-SIGNED-OUT _acv-run _acv-assert
    _acv-account ATACCT-REASON@ ATACCT-R-ENDED = _acv-assert
    _acv-stack ;

\ Signing out of a session saved before a restart and not yet opened:
\ the account and its record go at once, then the session is opened, so
\ that its tokens can be wiped, once the keyring is unlocked.
: _ACV-RESTART-OUT  ( -- )
    _atxr-keyring @ KEYRING-LOCK
    _acv-again
    _acv-account ATACCT-PHASE@ ATACCT-OPENING = _acv-assert
    0 _acv-revoke-count !
    -1 _acv-account ATACCT-SIGN-OUT ATACCT-S-OK _acv-status
    _acv-account ATACCT-PHASE@ ATACCT-SIGNING-OUT = _acv-assert
    _acv-account ATACCT-HANDLE$ NIP 0= _acv-assert
    ['] _acv-wants-keyring? _acv-until _acv-assert
    _acv-record? 0= _acv-assert
    _acv-stack ;

\ Opened and its tokens wiped; the key goes next.
: _acv-logged-out?  ( -- flag )
    _acv-account ATACCT-PHASE@ ATACCT-SIGNING-OUT =
    _acv-account ATACC.OPEN @ 0= AND
    _acv-account ATACC.SESSION-GEN @ 0= AND
    _acv-account ATACC.KEY-GEN @ 0<> AND ;

: _ACV-RESTART-WIPED  ( -- )
    _atxr-unlock
    ['] _acv-logged-out? _acv-until _acv-assert
    _acv-stack ;

\ Signed out; its server was not asked, since this run never found it.
\ Set up again, the account finds nothing saved.
: _ACV-RESTART-SIGNED-OUT  ( -- )
    ATACCT-SIGNED-OUT _acv-run _acv-assert
    _acv-account ATACCT-REASON@ ATACCT-R-OUT-UNASKED = _acv-assert
    _acv-revoke-count @ 0= _acv-assert
    _acv-again
    _acv-account ATACCT-PHASE@ ATACCT-SIGNED-OUT = _acv-assert
    _acv-account ATACC.BLOCK @ 0= _acv-assert
    _acv-stack ;

\ Signing out of a session asks its server first, before the session is
\ wiped here.  The asking is over once no request runs or is left.
: _acv-asked?  ( -- flag )
    _acv-account ATACC.REVOKE @ 0= _acv-account ATACCT-BUSY? 0= AND ;

: _acv-sign-out  ( mode -- )
    _acv-revoke-mode !  0 _acv-revoke-count !  -1 _acv-revoke-ok !
    -1 _acv-account ATACCT-SIGN-OUT ATACCT-S-OK _acv-status
    _acv-account ATACCT-PHASE@ ATACCT-SIGNING-OUT = _acv-assert
    ['] _acv-asked? _acv-until _acv-assert
    _acv-account ATACCT-PHASE@ ATACCT-SIGNING-OUT = _acv-assert
    _acv-account ATACC.SESSION-GEN @ 0<> _acv-assert ;

\ The first request meets the nonce challenge; the retry under the new
\ nonce is taken.  Both carried the token, the client and the proof.
: _ACV-REVOKED  ( -- )
    0 _acv-sign-out
    _acv-revoke-count @ 2 = _acv-assert
    _acv-revoke-ok @ _acv-assert
    _acv-account ATACCT-REASON@ ATACCT-R-OUT-REVOKED = _acv-assert
    _acv-stack ;

\ Then the session is wiped and the key revoked, as without the server.
: _acv-out-done  ( reason -- )
    ['] _acv-wiped? _acv-until _acv-assert
    _acv-account ATACCT-REASON@ = _acv-assert ;

: _ACV-REVOKED-WIPED  ( -- )  ATACCT-R-OUT-REVOKED _acv-out-done _acv-stack ;

: _acv-signed-out  ( reason -- )
    ATACCT-SIGNED-OUT _acv-run _acv-assert
    _acv-account ATACCT-REASON@ = _acv-assert
    _acv-record? 0= _acv-assert
    _acv-account ATACC.BLOCK @ 0= _acv-assert ;

: _ACV-REVOKED-OUT  ( -- )  ATACCT-R-OUT-REVOKED _acv-signed-out _acv-stack ;

\ A server that refuses is asked once; signing out goes on.
: _ACV-REVOKE-REFUSED  ( -- )
    1 _acv-sign-out
    _acv-revoke-count @ 1 = _acv-assert
    _acv-revoke-ok @ _acv-assert
    _acv-account ATACCT-REASON@ ATACCT-R-OUT-REFUSED = _acv-assert
    _acv-stack ;

: _ACV-REFUSED-WIPED  ( -- )  ATACCT-R-OUT-REFUSED _acv-out-done _acv-stack ;
: _ACV-REFUSED-SIGNED-OUT  ( -- )  ATACCT-R-OUT-REFUSED _acv-signed-out _acv-stack ;

\ A server that closes the connection without an answer: signing out goes
\ on, and says no answer came.
: _ACV-REVOKE-SILENT  ( -- )
    2 _acv-sign-out
    _acv-revoke-count @ 1 = _acv-assert
    _acv-revoke-ok @ _acv-assert
    _acv-account ATACCT-REASON@ ATACCT-R-OUT-UNANSWERED = _acv-assert
    0 _acv-revoke-mode !
    _acv-stack ;

: _ACV-SILENT-WIPED  ( -- )  ATACCT-R-OUT-UNANSWERED _acv-out-done _acv-stack ;
: _ACV-SILENT-SIGNED-OUT  ( -- )  ATACCT-R-OUT-UNANSWERED _acv-signed-out _acv-stack ;

\ A server whose metadata names no revocation endpoint is not asked.
: _ACV-NE-LINK  ( -- )  -1 _acv-no-revocation !  _ACV-LINK ;

: _ACV-NO-ENDPOINT  ( -- )
    0 _acv-sign-out
    _acv-revoke-count @ 0= _acv-assert
    _acv-account ATACCT-REASON@ ATACCT-R-OUT-NO-ENDPOINT = _acv-assert
    0 _acv-no-revocation !
    _acv-stack ;

: _ACV-NE-WIPED  ( -- )  ATACCT-R-OUT-NO-ENDPOINT _acv-out-done _acv-stack ;
: _ACV-NE-SIGNED-OUT  ( -- )  ATACCT-R-OUT-NO-ENDPOINT _acv-signed-out _acv-stack ;

\ A handle whose HTTPS address knows no account stops the sign-in with no
\ account found, its address asked once.
: _ACV-UNKNOWN-HANDLE  ( -- )
    -1 _acv-handle-missing !  0 _acv-handle-gets !
    S" nobody.example.com" _acv-now @ _acv-account ATACCT-BEGIN
        ATACCT-S-OK _acv-status
    ATACCT-SIGNED-OUT _acv-run _acv-assert
    _acv-account ATACCT-REASON@ ATACCT-R-NOT-FOUND = _acv-assert
    _acv-handle-gets @ 1 = _acv-assert
    _acv-stack ;

\ A handle that only DNS verifies, as bsky.app is: its HTTPS address knows
\ no account, and its _atproto record names the DID, so it signs in by
\ handle with no HTTPS request for it.  The person then declines.
: _ACV-DNS-HANDLE  ( -- )
    -1 _acv-handle-missing !  1 _acv-dns-mode !
    0 _acv-handle-gets !  0 _acv-dns-queries !
    S" alice.example.com" _acv-begin
    _acv-account ATACCT-HANDLE$ S" alice.example.com" COMPARE 0= _acv-assert
    _acv-account ATACCT-DID$ _acv-did$ COMPARE 0= _acv-assert
    _acv-handle-gets @ 0= _acv-assert
    _acv-dns-queries @ 1 = _acv-assert
    0 _acv-handle-missing !  0 _acv-dns-mode !
    _ACV-DECLINED ;

\ A DID whose handle's HTTPS address knows no account goes on to the link
\ without a verified handle; the person then declines in the browser.
: _ACV-UNVERIFIED-DID  ( -- )
    -1 _acv-handle-missing !  0 _acv-handle-gets !
    _acv-did$ _acv-begin
    _acv-account ATACCT-HANDLE$ NIP 0= _acv-assert
    _acv-handle-gets @ 1 = _acv-assert
    0 _acv-handle-missing !
    _ACV-DECLINED ;

: _ACV-FINISH  ( -- )
    _acv-account ATACCT-FINI ATACCT-S-OK _acv-status
    _acv-service XIO-SERVICE-FINI XIO-S-OK _acv-status
    _acv-unrouted @ 0= _acv-assert
    _atxr-fails @ 0= _acv-assert
    _acv-stack
    _acv-fails @ IF
        ." AT ACCOUNT FAIL checks/fails " _acv-checks @ . _acv-fails @ . CR
    ELSE
        ." AT ACCOUNT VERTICAL PASS " _acv-checks @ . CR
    THEN
    TX-FLUSH ;
