\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  oauth-revocation.f - AT OAuth token revocation with durable P-256 DPoP
\ =====================================================================
\  One revocation request (RFC 7009) for a session's access token, as the
\  AT public client signing out sends it: a form POST to the ready
\  profile's revocation endpoint carrying the token and the client_id,
\  with a DPoP proof from the client's durable key under the
\  authorization server's current nonce, and no Authorization header.
\  The reference client sends the access token the same way, through
\  its DPoP-bound fetch, and ignores whatever the server answers.
\
\  BUILD admits the caller's objects, checks the client selection is the
\  profile's public DPoP-bound client, borrows the issuer-bound nonce,
\  configures the caller's fresh POST for the revocation target, signs
\  the proof (method POST, the target's htu, the caller's iat, the
\  nonce, no ath), and builds the form while the session lends its
\  access token.  The POST is left sealed and not started: the caller
\  binds a port and drives it under its own deadline.  ACCEPT reads the
\  finished POST: the token was revoked, the server set a new nonce
\  (taken into the nonce owner, so that the caller's sole retry carries
\  it), it refused, or it never answered.
\
\  The token travels only in the POST's form and request arenas, which
\  the POST scrubs when it ends; the workspace, which holds the proof and
\  a copy of the key binding, is wiped on every return.  This module
\  keeps no state of its own and reads no clock.
\
\  Public API:
\    AT-OAUTH-REVOKE-INPUT-SIZE  AT-OAUTH-REVOKE-INPUT-CLEAR
\    AT-OAUTH-REVOKE-I.IAT  .VAULT  .CONFIG  .PROFILE  .SESSION
\    AT-OAUTH-REVOKE-I.NONCE-OWNER  .POST  .REQUEST-A  .REQUEST-CAP
\    AT-OAUTH-REVOKE-I.FORM-A  .FORM-CAP  .RESPONSE-A  .RESPONSE-CAP
\    AT-OAUTH-REVOKE-WORKSPACE-SIZE
\    AT-OAUTH-REVOKE-STATUS-VALID?  ( status -- flag )
\    AT-OAUTH-REVOKE-BUILD   ( input workspace -- status )
\    AT-OAUTH-REVOKE-ACCEPT  ( post profile nonce-owner -- outcome )
\ =====================================================================

PROVIDED akashic-at-oauth-revoke

REQUIRE ../utils/caller-span.f
REQUIRE ../security/oauth2/http-post.f
REQUIRE ../security/oauth2/dpop-nonce.f
REQUIRE ../security/oauth2/key-p256.f
REQUIRE ../security/oauth2/session.f
REQUIRE ../security/credential-vault.f
REQUIRE oauth-profile.f
REQUIRE oauth-client.f

\ =====================================================================
\  Statuses and outcomes
\ =====================================================================

0 CONSTANT AT-OAUTH-REVOKE-S-OK
1 CONSTANT AT-OAUTH-REVOKE-S-INVALID    \ an object or span is malformed
2 CONSTANT AT-OAUTH-REVOKE-S-ABSENT     \ the server publishes no endpoint
3 CONSTANT AT-OAUTH-REVOKE-S-PROFILE    \ the profile is not ready
4 CONSTANT AT-OAUTH-REVOKE-S-CONFIG     \ not the public DPoP-bound client
5 CONSTANT AT-OAUTH-REVOKE-S-SESSION    \ the session lent no access token
6 CONSTANT AT-OAUTH-REVOKE-S-NONCE      \ no nonce for this server
7 CONSTANT AT-OAUTH-REVOKE-S-DPOP       \ the proof could not be made
8 CONSTANT AT-OAUTH-REVOKE-S-POST       \ the request could not be built
9 CONSTANT AT-OAUTH-REVOKE-S-INTERNAL

: AT-OAUTH-REVOKE-STATUS-VALID?  ( status -- flag )
    DUP AT-OAUTH-REVOKE-S-OK >=
    SWAP AT-OAUTH-REVOKE-S-INTERNAL <= AND ;

0 CONSTANT AT-OAUTH-REVOKE-O-REVOKED     \ 200: the token is no longer valid
1 CONSTANT AT-OAUTH-REVOKE-O-CHALLENGE   \ 400 or 401 with a new nonce
2 CONSTANT AT-OAUTH-REVOKE-O-REFUSED     \ any other answer
3 CONSTANT AT-OAUTH-REVOKE-O-UNANSWERED  \ no answer came back

\ =====================================================================
\  The caller's input
\ =====================================================================

 0 CONSTANT _ATRV-I-IAT
 8 CONSTANT _ATRV-I-VAULT
16 CONSTANT _ATRV-I-CONFIG
24 CONSTANT _ATRV-I-PROFILE
32 CONSTANT _ATRV-I-SESSION
40 CONSTANT _ATRV-I-NONCE-OWNER
48 CONSTANT _ATRV-I-POST
56 CONSTANT _ATRV-I-REQUEST-A
64 CONSTANT _ATRV-I-REQUEST-CAP
72 CONSTANT _ATRV-I-FORM-A
80 CONSTANT _ATRV-I-FORM-CAP
88 CONSTANT _ATRV-I-RESPONSE-A
96 CONSTANT _ATRV-I-RESPONSE-CAP
104 CONSTANT AT-OAUTH-REVOKE-INPUT-SIZE

: AT-OAUTH-REVOKE-I.IAT  ( input -- field ) _ATRV-I-IAT + ;
: AT-OAUTH-REVOKE-I.VAULT  ( input -- field ) _ATRV-I-VAULT + ;
: AT-OAUTH-REVOKE-I.CONFIG  ( input -- field ) _ATRV-I-CONFIG + ;
: AT-OAUTH-REVOKE-I.PROFILE  ( input -- field ) _ATRV-I-PROFILE + ;
: AT-OAUTH-REVOKE-I.SESSION  ( input -- field ) _ATRV-I-SESSION + ;
: AT-OAUTH-REVOKE-I.NONCE-OWNER  ( input -- field )
    _ATRV-I-NONCE-OWNER + ;
: AT-OAUTH-REVOKE-I.POST  ( input -- field ) _ATRV-I-POST + ;
: AT-OAUTH-REVOKE-I.REQUEST-A  ( input -- field ) _ATRV-I-REQUEST-A + ;
: AT-OAUTH-REVOKE-I.REQUEST-CAP  ( input -- field )
    _ATRV-I-REQUEST-CAP + ;
: AT-OAUTH-REVOKE-I.FORM-A  ( input -- field ) _ATRV-I-FORM-A + ;
: AT-OAUTH-REVOKE-I.FORM-CAP  ( input -- field ) _ATRV-I-FORM-CAP + ;
: AT-OAUTH-REVOKE-I.RESPONSE-A  ( input -- field )
    _ATRV-I-RESPONSE-A + ;
: AT-OAUTH-REVOKE-I.RESPONSE-CAP  ( input -- field )
    _ATRV-I-RESPONSE-CAP + ;

\ =====================================================================
\  The workspace: the input's copy, the key binding, the proof's input,
\  the proof, and the scratch the client check and the signer take in
\  turn.  Wiped on every return.
\ =====================================================================

 0 CONSTANT _ATRVW-PROOF-U
 8 CONSTANT _ATRVW-VIEW         \ the client view, while it is lent
16 CONSTANT _ATRVW-INPUT-OFF
_ATRVW-INPUT-OFF AT-OAUTH-REVOKE-INPUT-SIZE +
    CONSTANT _ATRVW-BINDING-OFF
_ATRVW-BINDING-OFF OAUTH2-P256-KEY-BINDING-SIZE + 7 + -8 AND
    CONSTANT _ATRVW-DPOP-INPUT-OFF
_ATRVW-DPOP-INPUT-OFF OAUTH2-P256-KEY-DPOP-INPUT-SIZE + 7 + -8 AND
    CONSTANT _ATRVW-PROOF-OFF
_ATRVW-PROOF-OFF OAUTH2-DPOP-ES256-MAX-PROOF-BYTES + 7 + -8 AND
    CONSTANT _ATRVW-CHILD-OFF
AT-OAUTH-CLIENT-WORKSPACE-SIZE OAUTH2-P256-KEY-DPOP-WORKSPACE-SIZE MAX
    CONSTANT _ATRVW-CHILD-SIZE
_ATRVW-CHILD-OFF _ATRVW-CHILD-SIZE + 7 + -8 AND
    CONSTANT AT-OAUTH-REVOKE-WORKSPACE-SIZE

: _ATRVW.PROOF-U     ( ws -- field ) _ATRVW-PROOF-U + ;
: _ATRVW.VIEW        ( ws -- field ) _ATRVW-VIEW + ;
: _ATRVW.INPUT       ( ws -- input ) _ATRVW-INPUT-OFF + ;
: _ATRVW.BINDING     ( ws -- binding ) _ATRVW-BINDING-OFF + ;
: _ATRVW.DPOP-INPUT  ( ws -- dpop-input ) _ATRVW-DPOP-INPUT-OFF + ;
: _ATRVW.PROOF       ( ws -- proof ) _ATRVW-PROOF-OFF + ;
: _ATRVW.CHILD       ( ws -- child ) _ATRVW-CHILD-OFF + ;

: _ATRV-IN  ( ws offset -- value )  SWAP _ATRVW.INPUT + @ ;
: _ATRV-POST  ( ws -- post )  _ATRV-I-POST _ATRV-IN ;

: _ATRV-WIPE  ( ws -- )  AT-OAUTH-REVOKE-WORKSPACE-SIZE 0 FILL ;

\ =====================================================================
\  Admission
\ =====================================================================

: _ATRV-FIXED-OK?  ( address size -- flag )
    OVER 0= IF 2DROP 0 EXIT THEN
    OVER 7 AND IF 2DROP 0 EXIT THEN
    CALLER-SPAN-STATUS CALLER-SPAN-S-OK = ;

: _ATRV-SPAN-OK?  ( address length -- flag )
    DUP 0> 0= IF 2DROP 0 EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    CALLER-SPAN-STATUS CALLER-SPAN-S-OK = ;

: _ATRV-ZERO?  ( address length -- flag )
    BEGIN DUP WHILE
        OVER C@ IF 2DROP 0 EXIT THEN
        1 /STRING
    REPEAT
    2DROP -1 ;

\ The POST is fresh: all zero, or the canonical EMPTY descriptor that
\ WIPE leaves, since this module configures it.
: _ATRV-FRESH-POST?  ( post -- flag )
    DUP OAUTH2-HTTP-POST-SIZE _ATRV-ZERO? IF DROP -1 EXIT THEN
    DUP OAUTH2-HTTP-POST-VALID? 0= IF DROP 0 EXIT THEN
    OAUTH2-HTTP-POST-STATE@ OAUTH2-HTTP-POST-STATE-EMPTY = ;

: _ATRV-GEOMETRY  ( input workspace -- status )
    AT-OAUTH-REVOKE-WORKSPACE-SIZE _ATRV-FIXED-OK? 0= IF
        DROP AT-OAUTH-REVOKE-S-INVALID EXIT
    THEN
    >R
    R@ AT-OAUTH-REVOKE-INPUT-SIZE _ATRV-FIXED-OK? 0= IF
        R> DROP AT-OAUTH-REVOKE-S-INVALID EXIT
    THEN
    R@ AT-OAUTH-REVOKE-I.IAT @ 0<
    R@ AT-OAUTH-REVOKE-I.VAULT @ CVAULT-SIZE _ATRV-FIXED-OK? 0= OR
    R@ AT-OAUTH-REVOKE-I.CONFIG @ OAUTH2-CLIENT-CONFIG-SIZE _ATRV-FIXED-OK? 0= OR
    R@ AT-OAUTH-REVOKE-I.PROFILE @ AT-OAUTH-PROFILE-SIZE _ATRV-FIXED-OK? 0= OR
    R@ AT-OAUTH-REVOKE-I.SESSION @ OAUTH2-SESSION-SIZE _ATRV-FIXED-OK? 0= OR
    R@ AT-OAUTH-REVOKE-I.NONCE-OWNER @ OAUTH2-DPOP-NONCE-SIZE _ATRV-FIXED-OK? 0= OR
    R@ AT-OAUTH-REVOKE-I.POST @ OAUTH2-HTTP-POST-SIZE _ATRV-FIXED-OK? 0= OR
    R@ AT-OAUTH-REVOKE-I.REQUEST-A @ R@ AT-OAUTH-REVOKE-I.REQUEST-CAP @
        _ATRV-SPAN-OK? 0= OR
    R@ AT-OAUTH-REVOKE-I.FORM-A @ R@ AT-OAUTH-REVOKE-I.FORM-CAP @
        _ATRV-SPAN-OK? 0= OR
    R@ AT-OAUTH-REVOKE-I.RESPONSE-A @ R@ AT-OAUTH-REVOKE-I.RESPONSE-CAP @
        _ATRV-SPAN-OK? 0= OR
    IF R> DROP AT-OAUTH-REVOKE-S-INVALID EXIT THEN
    R> AT-OAUTH-REVOKE-I.POST @ _ATRV-FRESH-POST? 0= IF
        AT-OAUTH-REVOKE-S-POST EXIT
    THEN
    AT-OAUTH-REVOKE-S-OK ;

\ Once the POST is configured, the objects this request reads or borrows
\ and the workspace must lie apart from it and its arenas.
: _ATRV-APART?  ( address length ws -- flag )
    _ATRV-POST OAUTH2-HTTP-POST-EXTERNAL-SPAN-STATUS OAUTH2-HTTP-POST-S-OK = ;

: _ATRV-POST-GEOMETRY  ( ws -- status )
    >R
    R@ _ATRV-I-VAULT _ATRV-IN CVAULT-SIZE R@ _ATRV-APART?
    R@ _ATRV-I-CONFIG _ATRV-IN OAUTH2-CLIENT-CONFIG-SIZE R@ _ATRV-APART? AND
    R@ _ATRV-I-PROFILE _ATRV-IN AT-OAUTH-PROFILE-SIZE R@ _ATRV-APART? AND
    R@ _ATRV-I-SESSION _ATRV-IN OAUTH2-SESSION-SIZE R@ _ATRV-APART? AND
    R@ _ATRV-I-NONCE-OWNER _ATRV-IN OAUTH2-DPOP-NONCE-SIZE R@ _ATRV-APART? AND
    R@ AT-OAUTH-REVOKE-WORKSPACE-SIZE R@ _ATRV-APART? AND
    R> DROP IF AT-OAUTH-REVOKE-S-OK ELSE AT-OAUTH-REVOKE-S-INVALID THEN ;

: AT-OAUTH-REVOKE-INPUT-CLEAR  ( input -- status )
    DUP AT-OAUTH-REVOKE-INPUT-SIZE _ATRV-FIXED-OK? 0= IF
        DROP AT-OAUTH-REVOKE-S-INVALID EXIT
    THEN
    AT-OAUTH-REVOKE-INPUT-SIZE 0 FILL AT-OAUTH-REVOKE-S-OK ;

\ =====================================================================
\  Building the request
\ =====================================================================

: _ATRV-POST-STATUS  ( post-status -- status )
    OAUTH2-HTTP-POST-S-OK = IF AT-OAUTH-REVOKE-S-OK ELSE AT-OAUTH-REVOKE-S-POST THEN ;

: _ATRV-FIELD  ( name-a name-u value-a value-u ws -- status )
    _ATRV-POST OAUTH2-HTTP-POST-FIELD _ATRV-POST-STATUS ;

\ The session lends its access token: it goes into the form at once.
: _ATRV-ACCESS-CALLBACK  ( token-a token-u ws -- status )
    >R S" token" 2SWAP R> _ATRV-FIELD ;

: _ATRV-PREPARE-PROOF  ( nonce-a nonce-u ws -- )
    >R
    R@ _ATRVW.DPOP-INPUT OAUTH2-P256-KEY-DPOP-INPUT-SIZE 0 FILL
    R@ _ATRVW.DPOP-INPUT OAUTH2-P256-KEY-DPOP-I.NONCE-U !
    R@ _ATRVW.DPOP-INPUT OAUTH2-P256-KEY-DPOP-I.NONCE-A !
    S" POST" R@ _ATRVW.DPOP-INPUT OAUTH2-P256-KEY-DPOP-I.HTM-U !
        R@ _ATRVW.DPOP-INPUT OAUTH2-P256-KEY-DPOP-I.HTM-A !
    R@ _ATRV-POST OAUTH2-HTTP-POST-HTU$
        R@ _ATRVW.DPOP-INPUT OAUTH2-P256-KEY-DPOP-I.HTU-U !
        R@ _ATRVW.DPOP-INPUT OAUTH2-P256-KEY-DPOP-I.HTU-A !
    R@ _ATRV-I-IAT _ATRV-IN R@ _ATRVW.DPOP-INPUT OAUTH2-P256-KEY-DPOP-I.IAT !
    R@ _ATRVW.PROOF R@ _ATRVW.DPOP-INPUT OAUTH2-P256-KEY-DPOP-I.DESTINATION !
    OAUTH2-DPOP-ES256-MAX-PROOF-BYTES
        R@ _ATRVW.DPOP-INPUT OAUTH2-P256-KEY-DPOP-I.CAPACITY !
    R> DROP ;

\ The proof for the request, with no ath: a request to the authorization
\ server presents no access token as its credential.
: _ATRV-SIGN  ( ws -- status )
    >R
    R@ _ATRVW.BINDING OAUTH2-P256-KEY-BINDING-SIZE
    R@ _ATRV-I-VAULT _ATRV-IN R@ _ATRVW.DPOP-INPUT R@ _ATRVW.CHILD
    OAUTH2-P256-KEY-DPOP-PROOF
    OAUTH2-P256-KEY-S-OK <> IF DROP R> DROP AT-OAUTH-REVOKE-S-DPOP EXIT THEN
    DUP 0> 0= OVER OAUTH2-DPOP-ES256-MAX-PROOF-BYTES > OR IF
        DROP R> DROP AT-OAUTH-REVOKE-S-INTERNAL EXIT
    THEN
    R> _ATRVW.PROOF-U ! AT-OAUTH-REVOKE-S-OK ;

\ Under the nonce: configure the POST for the revocation target, sign the
\ proof, then the form, the token first as the session lends it, and seal
\ with the proof and no Authorization.
: _ATRV-NONCE-CALLBACK  ( nonce-a nonce-u generation ws -- status )
    >R DROP
    R@ _ATRV-I-PROFILE _ATRV-IN AT-OAUTH-PROFILE-REVOCATION-TARGET@
    AT-OAUTH-PROFILE-S-OK <> IF
        DROP 2DROP R> DROP AT-OAUTH-REVOKE-S-PROFILE EXIT
    THEN
    R@ _ATRV-I-REQUEST-A _ATRV-IN R@ _ATRV-I-REQUEST-CAP _ATRV-IN
    R@ _ATRV-I-FORM-A _ATRV-IN R@ _ATRV-I-FORM-CAP _ATRV-IN
    R@ _ATRV-I-RESPONSE-A _ATRV-IN R@ _ATRV-I-RESPONSE-CAP _ATRV-IN
    R@ _ATRV-POST OAUTH2-HTTP-POST-CONFIGURE
    OAUTH2-HTTP-POST-S-OK <> IF 2DROP R> DROP AT-OAUTH-REVOKE-S-POST EXIT THEN
    R@ _ATRV-POST-GEOMETRY ?DUP IF NIP NIP R> DROP EXIT THEN
    R@ _ATRV-PREPARE-PROOF
    R@ _ATRV-SIGN ?DUP IF R> DROP EXIT THEN
    OAUTH2-HTTP-POST-KIND-REVOCATION R@ _ATRV-POST OAUTH2-HTTP-POST-BEGIN
    OAUTH2-HTTP-POST-S-OK <> IF R> DROP AT-OAUTH-REVOKE-S-POST EXIT THEN
    ['] _ATRV-ACCESS-CALLBACK R@ R@ _ATRV-I-SESSION _ATRV-IN O2SESSION-WITH-ACCESS
    O2SESSION-S-OK <> IF DROP R> DROP AT-OAUTH-REVOKE-S-SESSION EXIT THEN
    ?DUP IF R> DROP EXIT THEN
    S" client_id" R@ _ATRVW.VIEW @ OAUTH2-CLIENT-VIEW-CLIENT-ID@ R@ _ATRV-FIELD
    ?DUP IF R> DROP EXIT THEN
    R@ _ATRVW.PROOF R@ _ATRVW.PROOF-U @ 0 0 R@ _ATRV-POST OAUTH2-HTTP-POST-SEAL
    OAUTH2-HTTP-POST-S-OK <> IF R> DROP AT-OAUTH-REVOKE-S-POST EXIT THEN
    R@ _ATRV-POST OAUTH2-HTTP-POST-DPOP-INCLUDED?
    R@ _ATRV-POST OAUTH2-HTTP-POST-AUTHORIZATION-INCLUDED? 0= AND
    R> DROP IF AT-OAUTH-REVOKE-S-OK ELSE AT-OAUTH-REVOKE-S-INTERNAL THEN ;

\ The client selection lent by its configuration: the profile's public
\ client, authenticating with none, its tokens DPoP-bound to a key that
\ holds the DPoP role alone.  The rest happens while the view is lent.
: _ATRV-CONFIG-CALLBACK  ( view ws -- status )
    >R
    DUP R@ _ATRV-I-PROFILE _ATRV-IN R@ _ATRVW.CHILD AT-OAUTH-CLIENT-VIEW-ADMIT
    AT-OAUTH-CLIENT-S-OK <> IF DROP R> DROP AT-OAUTH-REVOKE-S-CONFIG EXIT THEN
    DUP OAUTH2-CLIENT-VIEW-AUTH-METHOD@ S" none" COMPARE
    OVER OAUTH2-CLIENT-VIEW-AUTH-ALGORITHM@ NIP OR
    OVER OAUTH2-CLIENT-VIEW-DPOP-BOUND? 0= OR IF
        DROP R> DROP AT-OAUTH-REVOKE-S-CONFIG EXIT
    THEN
    DUP OAUTH2-CLIENT-VIEW-BINDING@
    2DUP OAUTH2-P256-KEY-BINDING-PRESENCE@ OAUTH2-P256-KEY-S-OK <> IF
        DROP 2DROP DROP R> DROP AT-OAUTH-REVOKE-S-CONFIG EXIT
    THEN
    OAUTH2-P256-KEY-BINDING-F-DPOP <>
    OVER OAUTH2-P256-KEY-BINDING-SIZE <> OR IF
        2DROP DROP R> DROP AT-OAUTH-REVOKE-S-CONFIG EXIT
    THEN
    DROP R@ _ATRVW.BINDING OAUTH2-P256-KEY-BINDING-SIZE MOVE
    R@ _ATRVW.VIEW !
    R@ _ATRVW.CHILD _ATRVW-CHILD-SIZE 0 FILL
    ['] _ATRV-NONCE-CALLBACK R@
    R@ _ATRV-I-PROFILE _ATRV-IN AT-OAUTH-PROFILE-ISSUER@
    AT-OAUTH-PROFILE-S-OK <> IF
        2DROP 2DROP R> DROP AT-OAUTH-REVOKE-S-PROFILE EXIT
    THEN
    R@ _ATRV-I-NONCE-OWNER _ATRV-IN OAUTH2-DPOP-NONCE-WITH
    0 R> _ATRVW.VIEW !
    OAUTH2-DPOP-NONCE-S-OK <> IF DROP AT-OAUTH-REVOKE-S-NONCE EXIT THEN ;

: _ATRV-OP  ( input ws -- status )
    DUP _ATRV-WIPE
    TUCK _ATRVW.INPUT AT-OAUTH-REVOKE-INPUT-SIZE MOVE
    DUP _ATRV-I-PROFILE _ATRV-IN AT-OAUTH-PROFILE-REVOCATION-TARGET@ NIP
    DUP AT-OAUTH-PROFILE-S-ABSENT = IF 2DROP AT-OAUTH-REVOKE-S-ABSENT EXIT THEN
    AT-OAUTH-PROFILE-S-OK <> IF DROP AT-OAUTH-REVOKE-S-PROFILE EXIT THEN
    >R R@ _ATRV-I-CONFIG _ATRV-IN ['] _ATRV-CONFIG-CALLBACK R@
    OAUTH2-CLIENT-CONFIG-WITH R> DROP
    OAUTH2-CLIENT-CONFIG-S-OK <> IF DROP AT-OAUTH-REVOKE-S-CONFIG EXIT THEN
    DUP AT-OAUTH-REVOKE-STATUS-VALID? 0= IF DROP AT-OAUTH-REVOKE-S-INTERNAL THEN ;

\ Build one revocation request into the input's fresh POST, sealed and
\ ready to start.  The workspace is wiped whatever happens.
: AT-OAUTH-REVOKE-BUILD  ( input workspace -- status )
    2DUP _ATRV-GEOMETRY ?DUP IF NIP NIP EXIT THEN
    DUP >R ['] _ATRV-OP CATCH
    ?DUP IF DROP 2DROP AT-OAUTH-REVOKE-S-INTERNAL THEN
    R> _ATRV-WIPE ;

\ =====================================================================
\  Reading the answer
\ =====================================================================

\ What the finished POST says.  A 400 or 401 carrying a DPoP nonce is the
\ server's nonce challenge: the nonce replaces the owner's, so that a
\ retry built after it carries the new one.
: AT-OAUTH-REVOKE-ACCEPT  ( post profile nonce-owner -- outcome )
    >R >R
    DUP OAUTH2-HTTP-POST-VALID? 0= IF
        DROP R> R> 2DROP AT-OAUTH-REVOKE-O-UNANSWERED EXIT
    THEN
    DUP OAUTH2-HTTP-POST-STATE@ OAUTH2-HTTP-POST-STATE-RESULT <> IF
        DROP R> R> 2DROP AT-OAUTH-REVOKE-O-UNANSWERED EXIT
    THEN
    DUP OAUTH2-HTTP-POST-OUTCOME@ CASE
        OAUTH2-HTTP-POST-O-SUCCESS OF
            DROP R> R> 2DROP AT-OAUTH-REVOKE-O-REVOKED EXIT
        ENDOF
        OAUTH2-HTTP-POST-O-NONE OF 0 ENDOF
        OAUTH2-HTTP-POST-O-PROTOCOL OF 0 ENDOF
        OAUTH2-HTTP-POST-O-TRANSPORT OF 0 ENDOF
        OAUTH2-HTTP-POST-O-CANCELLED OF 0 ENDOF
        OAUTH2-HTTP-POST-O-CLEANUP OF 0 ENDOF
        OAUTH2-HTTP-POST-O-FAULT OF 0 ENDOF
        >R -1 R>
    ENDCASE
    0= IF DROP R> R> 2DROP AT-OAUTH-REVOKE-O-UNANSWERED EXIT THEN
    DUP OAUTH2-HTTP-POST-HTTP-STATUS@ DUP 400 = SWAP 401 = OR 0= IF
        DROP R> R> 2DROP AT-OAUTH-REVOKE-O-REFUSED EXIT
    THEN
    OAUTH2-HTTP-POST-NONCE@ 0= IF
        2DROP R> R> 2DROP AT-OAUTH-REVOKE-O-REFUSED EXIT
    THEN
    R> AT-OAUTH-PROFILE-ISSUER@ AT-OAUTH-PROFILE-S-OK <> IF
        2DROP 2DROP R> DROP AT-OAUTH-REVOKE-O-REFUSED EXIT
    THEN
    2SWAP R> OAUTH2-DPOP-NONCE-REPLACE
    OAUTH2-DPOP-NONCE-S-OK = IF
        AT-OAUTH-REVOKE-O-CHALLENGE
    ELSE
        AT-OAUTH-REVOKE-O-REFUSED
    THEN ;
