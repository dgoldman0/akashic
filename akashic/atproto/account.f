\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  account.f - a Bluesky account, signed in as a localhost OAuth client
\ =====================================================================
\  The account owner signs one person in to their Bluesky account, keeps
\  the session, renews it and signs out.  It is the AT OAuth profile's
\  localhost client: nothing is hosted.  Sign-in runs in steps:
\
\    finding    the handle or DID is resolved to a DID document and PDS,
\               and the PDS's authorization server is discovered;
\    asking     a pushed authorization request (PAR) is sent with PKCE
\               and a DPoP proof from a key kept in the credential vault;
\    waiting    the browser link is ready; the person opens it, approves,
\               and pastes back the address the browser ends on;
\    finishing  the code is exchanged for DPoP-bound tokens, which the
\               durable session seals in the vault, and getSession
\               confirms them.
\
\  Signed in, a check renews the access token when it has lapsed and asks
\  getSession again; a renewal that fails signs out, as the session's
\  refresh protocol requires.  Signing out asks the session's server to
\  revoke its access token when the server publishes a way to, then wipes
\  the session and revokes the DPoP key, so tokens bound to it can no
\  longer be used, whatever the server answered.
\
\  A signed-in account keeps a record in its folder: its DID and handle,
\  the session's end, and what opening the vault's records again needs.
\  After a restart ATACCT-INIT finds the record and the account opens its
\  session from the vault, once the keyring is unlocked; the next check
\  finds the account's servers again from its DID.
\
\  Every network step is one external I/O operation, stepped by
\  ATACCT-TICK from the caller's loop.  The caller lends its I/O service
\  and owner identity, an HTTPS port binding (as the HTTP resource
\  contract states it), the keyring the vault's key comes from, and a
\  folder for the vault.  The caller also reads the clocks: NOW is
\  milliseconds of calendar time, which tokens, proofs and the session's
\  end are stamped with.  The owner keeps no state outside its object
\  and its folder.
\
\  Signed in, the account lends its session to an XRPC exchange another
\  component owns (ATACCT-LEND), as its own getSession exchange uses it:
\  the exchange is bound to the account's vault, client configuration,
\  profile and session, and leases its ports through the account's port
\  binding, so the borrower's requests carry the session's DPoP-bound
\  token while the credentials stay here.  The account keeps the
\  exchanges it lent until each is given back (ATACCT-RETURN).  A
\  sign-out, or a renewal that fails, unbinds each one before the
\  session is wiped, waiting a tick at a time for one still in flight.
\
\  Public API:
\    ATACCT-SIZE  ATACCT-INIT  ATACCT-BIND!  ATACCT-FINI
\    ATACCT-BEGIN  ATACCT-TICK  ATACCT-ANSWER  ATACCT-CHECK
\    ATACCT-SIGN-OUT  ATACCT-CANCEL
\    ATACCT-PHASE@  ATACCT-REASON@  ATACCT-BUSY?  ATACCT-LINK$
\    ATACCT-HANDLE$  ATACCT-DID$  ATACCT-SESSION-END@
\    ATACCT-LEND  ATACCT-RETURN
\ =====================================================================

PROVIDED akashic-at-account

REQUIRE identity-hres.f
REQUIRE oauth-profile-hres.f
REQUIRE oauth-par-p256.f
REQUIRE oauth-authorization.f
REQUIRE oauth-token-p256.f
REQUIRE oauth-revocation.f
REQUIRE xrpc-exchange.f
REQUIRE get-session-response.f
REQUIRE ../net/external-io.f
REQUIRE ../net/http-resource.f
REQUIRE ../net/transports/kdos-dns.f
REQUIRE ../utils/chunk-arena.f
REQUIRE ../security/passphrase-keyring.f
REQUIRE ../security/credential-vault.f
REQUIRE ../security/oauth2/session.f
REQUIRE ../security/oauth2/key-p256.f
REQUIRE ../math/entropy.f
REQUIRE ../security/jose/base64url.f
REQUIRE ../utils/fs/vfs-replace.f
REQUIRE ../utils/record-table.f
REQUIRE account-vocabulary.f

\ The localhost client: its identifier declares the scope it asks for,
\ and its redirect is the profile's default.  transition:generic is the
\ scope bsky.social lists; granular permissions may replace it once a
\ signed-in test shows the server grants and enforces them.
: ATACCT-CLIENT-ID$  ( -- a u )
    S" http://localhost?scope=atproto%20transition%3Ageneric" ;
: ATACCT-REDIRECT$  ( -- a u )  S" http://127.0.0.1/" ;
: ATACCT-SCOPE$  ( -- a u )  S" atproto transition:generic" ;

\ An untrusted public client's session lasts at most two weeks.
1209600000 CONSTANT ATACCT-SESSION-MS
\ A step's time on the network: visible policy, not capacity.
30000 CONSTANT ATACCT-STEP-MS

\ =====================================================================
\  The caller's object
\ =====================================================================

0x4154414343543031 CONSTANT _ATACC-MAGIC-VALUE  \ "ATACCT01"

  0 CONSTANT _ATACC-MAGIC
  8 CONSTANT _ATACC-PHASE
 16 CONSTANT _ATACC-REASON
 24 CONSTANT _ATACC-STEP        \ the step queued or running, 0 none
 32 CONSTANT _ATACC-RUNNING     \ true while its operation is submitted
 40 CONSTANT _ATACC-ATTEMPT     \ 0 first, 1 the sole nonce retry
 48 CONSTANT _ATACC-SERVICE
 56 CONSTANT _ATACC-OWNER-ID
 64 CONSTANT _ATACC-OWNER-GEN
 72 CONSTANT _ATACC-REQUEST-GEN
 80 CONSTANT _ATACC-BIND-CTX
 88 CONSTANT _ATACC-BIND-XT
 96 CONSTANT _ATACC-RELEASE-XT
104 CONSTANT _ATACC-VFS
112 CONSTANT _ATACC-ROOT-A
120 CONSTANT _ATACC-ROOT-U
128 CONSTANT _ATACC-KEYRING
136 CONSTANT _ATACC-BLOCK       \ the heap block below, while in use
144 CONSTANT _ATACC-NOW         \ the caller's latest calendar ms
152 CONSTANT _ATACC-PORT        \ a post's leased port
160 CONSTANT _ATACC-SESSION-GEN
168 CONSTANT _ATACC-SESSION-END
176 CONSTANT _ATACC-LINK-U
184 CONSTANT _ATACC-HANDLE-U
192 CONSTANT _ATACC-DID-U
200 CONSTANT _ATACC-NONCE-U     \ a challenge nonce for the PAR retry
208 CONSTANT _ATACC-TOKEN-MS    \ when the token request was built
216 CONSTANT _ATACC-AFTER       \ the step that follows a refresh
224 CONSTANT _ATACC-VAULT-OPEN
232 CONSTANT _ATACC-DETAIL      \ the lower status of the last failure
240 CONSTANT _ATACC-KEY-GEN     \ the DPoP key's vault generation
248 CONSTANT _ATACC-SAVED       \ the record: 0 none, 1 saved, 2 to save
256 CONSTANT _ATACC-OPEN        \ opening: 0 open, 1 key, 2 session, 3 abort
264 CONSTANT _ATACC-THEN-CHECK  \ a check asked for while opening
272 CONSTANT _ATACC-ISSUER-U
280 CONSTANT _ATACC-DNS         \ a DNS exchange's heap block, while one runs
288 CONSTANT _ATACC-REVOKE      \ signing out at the server: 0 no, 1 ask, 2 retry
296 CONSTANT _ATACC-REVOKE-UNTIL \ when asking the server gives up, in MS@ time
304 CONSTANT _ATACC-LENT        \ the exchanges lent the session, a record table
_ATACC-LENT RTAB-SIZE + CONSTANT ATACCT-SIZE

: ATACC.MAGIC        ( account -- field ) _ATACC-MAGIC + ;
: ATACC.PHASE        ( account -- field ) _ATACC-PHASE + ;
: ATACC.REASON       ( account -- field ) _ATACC-REASON + ;
: ATACC.STEP         ( account -- field ) _ATACC-STEP + ;
: ATACC.RUNNING      ( account -- field ) _ATACC-RUNNING + ;
: ATACC.ATTEMPT      ( account -- field ) _ATACC-ATTEMPT + ;
: ATACC.SERVICE      ( account -- field ) _ATACC-SERVICE + ;
: ATACC.OWNER-ID     ( account -- field ) _ATACC-OWNER-ID + ;
: ATACC.OWNER-GEN    ( account -- field ) _ATACC-OWNER-GEN + ;
: ATACC.REQUEST-GEN  ( account -- field ) _ATACC-REQUEST-GEN + ;
: ATACC.BIND-CTX     ( account -- field ) _ATACC-BIND-CTX + ;
: ATACC.BIND-XT      ( account -- field ) _ATACC-BIND-XT + ;
: ATACC.RELEASE-XT   ( account -- field ) _ATACC-RELEASE-XT + ;
: ATACC.VFS          ( account -- field ) _ATACC-VFS + ;
: ATACC.ROOT-A       ( account -- field ) _ATACC-ROOT-A + ;
: ATACC.ROOT-U       ( account -- field ) _ATACC-ROOT-U + ;
: ATACC.KEYRING      ( account -- field ) _ATACC-KEYRING + ;
: ATACC.BLOCK        ( account -- field ) _ATACC-BLOCK + ;
: ATACC.NOW          ( account -- field ) _ATACC-NOW + ;
: ATACC.PORT         ( account -- field ) _ATACC-PORT + ;
: ATACC.SESSION-GEN  ( account -- field ) _ATACC-SESSION-GEN + ;
: ATACC.SESSION-END  ( account -- field ) _ATACC-SESSION-END + ;
: ATACC.LINK-U       ( account -- field ) _ATACC-LINK-U + ;
: ATACC.HANDLE-U     ( account -- field ) _ATACC-HANDLE-U + ;
: ATACC.DID-U        ( account -- field ) _ATACC-DID-U + ;
: ATACC.NONCE-U      ( account -- field ) _ATACC-NONCE-U + ;
: ATACC.TOKEN-MS     ( account -- field ) _ATACC-TOKEN-MS + ;
: ATACC.AFTER        ( account -- field ) _ATACC-AFTER + ;
: ATACC.VAULT-OPEN   ( account -- field ) _ATACC-VAULT-OPEN + ;
: ATACC.DETAIL       ( account -- field ) _ATACC-DETAIL + ;
: ATACC.KEY-GEN      ( account -- field ) _ATACC-KEY-GEN + ;
: ATACC.SAVED        ( account -- field ) _ATACC-SAVED + ;
: ATACC.OPEN         ( account -- field ) _ATACC-OPEN + ;
: ATACC.THEN-CHECK   ( account -- field ) _ATACC-THEN-CHECK + ;
: ATACC.ISSUER-U     ( account -- field ) _ATACC-ISSUER-U + ;
: ATACC.DNS          ( account -- field ) _ATACC-DNS + ;
: ATACC.REVOKE       ( account -- field ) _ATACC-REVOKE + ;
: ATACC.REVOKE-UNTIL ( account -- field ) _ATACC-REVOKE-UNTIL + ;

\ =====================================================================
\  The heap block a sign-in and a session use
\ =====================================================================
\  One block holds every object a sign-in, a check or a renewal works
\  with.  It is taken when a sign-in begins and kept while signed in, and
\  it is wiped before it goes back, since it holds tokens and keys.
\  Request and response arenas are the caller's bound for one exchange.

8192  CONSTANT _ACB-REQUEST-CAP
4096  CONSTANT _ACB-FORM-CAP
16384 CONSTANT _ACB-RESPONSE-CAP
256   CONSTANT _ACB-NONCE-CAP
256   CONSTANT _ACB-HANDLE-CAP
2048  CONSTANT _ACB-DID-CAP
1024  CONSTANT _ACB-URI-CAP

\ The account's record: a header, then the DID, the handle, the issuer
\ and the authorization server's last DPoP nonce.
128 CONSTANT _ACR-HEADER
_ACR-HEADER _ACB-DID-CAP + _ACB-HANDLE-CAP + O2CODE-ISSUER-CAPACITY +
OAUTH2-DPOP-NONCE-CAPACITY + CONSTANT _ACR-CAP

\ The XRPC request arena holds the head with its DPoP proof; a longer
\ access token makes the exchange build the head in a buffer of its own.
AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN 8192 + CONSTANT _ACB-XREQ-CAP

\ Every step's workspace is used one at a time.
AT-OAUTH-PAR-P256-WORKSPACE-SIZE
AT-OAUTH-PAR-WORKSPACE-SIZE MAX
AT-OAUTH-AUTHORIZATION-WORKSPACE-SIZE MAX
AT-OAUTH-TOKEN-WORKSPACE-SIZE MAX
AT-OAUTH-TOKEN-P256-WORKSPACE-SIZE MAX
AT-OAUTH-HRES-WORKSPACE-SIZE MAX
O2CODE-WORKSPACE-SIZE MAX
OAUTH2-P256-KEY-DPOP-WORKSPACE-SIZE MAX
AT-GETSESSION-WORKSPACE-SIZE MAX
AT-OAUTH-CLIENT-WORKSPACE-SIZE MAX
AT-OAUTH-REVOKE-WORKSPACE-SIZE MAX
    CONSTANT _ACB-WORK-SIZE

: _ACB-ALIGN  ( offset -- offset' )  7 + -8 AND ;

0
DUP CONSTANT _ACB-CONFIG     OAUTH2-CLIENT-CONFIG-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-CINPUT     OAUTH2-CLIENT-CONFIG-INPUT-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-PROFILE    AT-OAUTH-PROFILE-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-IDRESULT   ATID-RESULT-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-IDRESOLVER ATID-RESOLVER-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-CODE       O2CODE-TRANSACTION-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-TREQ       O2TREQ-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-NONCE      OAUTH2-DPOP-NONCE-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-VCONFIG    CVAULT-CONFIG-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-VAULT      CVAULT-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-BACKING
    CVAULT-SECRET-CAPACITY-MAX CVAULT-BACKING-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-SCONFIG    O2SESSION-CONFIG-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-SESSION    OAUTH2-SESSION-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-SLOT       OAUTH2-P256-KEY-SLOT-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-BINDING    OAUTH2-P256-KEY-BINDING-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-VAULT-ID   RID-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-KEY-RID    RID-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-SESSION-RID RID-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-WORK       _ACB-WORK-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-PINPUT     AT-OAUTH-PAR-P256-INPUT-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-TINPUT     AT-OAUTH-TOKEN-P256-INPUT-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-RINPUT     AT-OAUTH-REVOKE-INPUT-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-LINK       AT-OAUTH-AUTHORIZATION-URL-CAPACITY + _ACB-ALIGN
DUP CONSTANT _ACB-OP         XIO-OP-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-HSPEC      HRES-SPEC-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-HRES       HTTP-RESOURCE-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-POST       OAUTH2-HTTP-POST-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-PREQ       _ACB-REQUEST-CAP + _ACB-ALIGN
DUP CONSTANT _ACB-PFORM      _ACB-FORM-CAP + _ACB-ALIGN
DUP CONSTANT _ACB-PRSP       _ACB-RESPONSE-CAP + _ACB-ALIGN
DUP CONSTANT _ACB-XRPC       AT-XRPC-EXCHANGE-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-XREQ       _ACB-XREQ-CAP + _ACB-ALIGN
DUP CONSTANT _ACB-XBODY      _ACB-RESPONSE-CAP + _ACB-ALIGN
DUP CONSTANT _ACB-XTARGET    HTARGET-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-URI        _ACB-URI-CAP + _ACB-ALIGN
DUP CONSTANT _ACB-NONCE-BUF  _ACB-NONCE-CAP + _ACB-ALIGN
DUP CONSTANT _ACB-CORR       O2CODE-STATE-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-RAW        32 + _ACB-ALIGN
DUP CONSTANT _ACB-HANDLE     _ACB-HANDLE-CAP + _ACB-ALIGN
DUP CONSTANT _ACB-DID        _ACB-DID-CAP + _ACB-ALIGN
DUP CONSTANT _ACB-ISSUER     O2CODE-ISSUER-CAPACITY + _ACB-ALIGN
DUP CONSTANT _ACB-REPL       VREPL-SIZE + _ACB-ALIGN
DUP CONSTANT _ACB-PATH       VFS-PATH-MAX + _ACB-ALIGN
DUP CONSTANT _ACB-RECORD     _ACR-CAP + _ACB-ALIGN
CONSTANT _ACB-SIZE

: _AC-PART  ( account offset -- address )  SWAP ATACC.BLOCK @ + ;
: _AC.CONFIG      ( account -- a ) _ACB-CONFIG _AC-PART ;
: _AC.CINPUT      ( account -- a ) _ACB-CINPUT _AC-PART ;
: _AC.PROFILE     ( account -- a ) _ACB-PROFILE _AC-PART ;
: _AC.IDRESULT    ( account -- a ) _ACB-IDRESULT _AC-PART ;
: _AC.IDRESOLVER  ( account -- a ) _ACB-IDRESOLVER _AC-PART ;
: _AC.CODE        ( account -- a ) _ACB-CODE _AC-PART ;
: _AC.TREQ        ( account -- a ) _ACB-TREQ _AC-PART ;
: _AC.NONCE       ( account -- a ) _ACB-NONCE _AC-PART ;
: _AC.VCONFIG     ( account -- a ) _ACB-VCONFIG _AC-PART ;
: _AC.VAULT       ( account -- a ) _ACB-VAULT _AC-PART ;
: _AC.BACKING     ( account -- a ) _ACB-BACKING _AC-PART ;
: _AC.SCONFIG     ( account -- a ) _ACB-SCONFIG _AC-PART ;
: _AC.SESSION     ( account -- a ) _ACB-SESSION _AC-PART ;
: _AC.SLOT        ( account -- a ) _ACB-SLOT _AC-PART ;
: _AC.BINDING     ( account -- a ) _ACB-BINDING _AC-PART ;
: _AC.VAULT-ID    ( account -- a ) _ACB-VAULT-ID _AC-PART ;
: _AC.KEY-RID     ( account -- a ) _ACB-KEY-RID _AC-PART ;
: _AC.SESSION-RID ( account -- a ) _ACB-SESSION-RID _AC-PART ;
: _AC.WORK        ( account -- a ) _ACB-WORK _AC-PART ;
: _AC.PINPUT      ( account -- a ) _ACB-PINPUT _AC-PART ;
: _AC.TINPUT      ( account -- a ) _ACB-TINPUT _AC-PART ;
: _AC.RINPUT      ( account -- a ) _ACB-RINPUT _AC-PART ;
: _AC.LINK        ( account -- a ) _ACB-LINK _AC-PART ;
: _AC.OP          ( account -- a ) _ACB-OP _AC-PART ;
: _AC.HSPEC       ( account -- a ) _ACB-HSPEC _AC-PART ;
: _AC.HRES        ( account -- a ) _ACB-HRES _AC-PART ;
: _AC.POST        ( account -- a ) _ACB-POST _AC-PART ;
: _AC.PREQ        ( account -- a ) _ACB-PREQ _AC-PART ;
: _AC.PFORM       ( account -- a ) _ACB-PFORM _AC-PART ;
: _AC.PRSP        ( account -- a ) _ACB-PRSP _AC-PART ;
: _AC.XRPC        ( account -- a ) _ACB-XRPC _AC-PART ;
: _AC.XREQ        ( account -- a ) _ACB-XREQ _AC-PART ;
: _AC.XBODY       ( account -- a ) _ACB-XBODY _AC-PART ;
: _AC.XTARGET     ( account -- a ) _ACB-XTARGET _AC-PART ;
: _AC.URI         ( account -- a ) _ACB-URI _AC-PART ;
: _AC.NONCE-BUF   ( account -- a ) _ACB-NONCE-BUF _AC-PART ;
: _AC.CORR        ( account -- a ) _ACB-CORR _AC-PART ;
: _AC.RAW         ( account -- a ) _ACB-RAW _AC-PART ;
: _AC.HANDLE      ( account -- a ) _ACB-HANDLE _AC-PART ;
: _AC.DID         ( account -- a ) _ACB-DID _AC-PART ;
: _AC.ISSUER      ( account -- a ) _ACB-ISSUER _AC-PART ;
: _AC.REPL        ( account -- a ) _ACB-REPL _AC-PART ;
: _AC.PATH        ( account -- a ) _ACB-PATH _AC-PART ;
: _AC.RECORD      ( account -- a ) _ACB-RECORD _AC-PART ;

\ =====================================================================
\  Object life
\ =====================================================================

VARIABLE _ACT-A      \ the account the current call works on
VARIABLE _ACT-RENEW  \ whether the token step in hand is a renewal
VARIABLE _ACS-A      \ the account a step is submitted for

: ATACCT-VALID?  ( account -- flag )
    DUP 0= IF EXIT THEN
    ATACC.MAGIC @ _ATACC-MAGIC-VALUE = ;

\ Lend the owner its external I/O service with the identity that service
\ checks, and the HTTPS port binding its requests lease ports through.
: ATACCT-BIND!
  \ ( service owner-id owner-gen bind-ctx bind-xt release-xt account
  \   -- status )
    DUP ATACCT-VALID? 0= IF 2DROP 2DROP 2DROP DROP ATACCT-S-INVALID EXIT THEN
    >R
    R@ ATACC.RELEASE-XT ! R@ ATACC.BIND-XT ! R@ ATACC.BIND-CTX !
    R@ ATACC.OWNER-GEN ! R@ ATACC.OWNER-ID ! R> ATACC.SERVICE !
    ATACCT-S-OK ;

: _AC-BOUND?  ( account -- flag )
    DUP ATACC.SERVICE @ 0<> OVER ATACC.BIND-XT @ 0<> AND
    SWAP ATACC.RELEASE-XT @ 0<> AND ;

\ The block, zeroed; or 0 when memory cannot hold it.
: _AC-BLOCK-TAKE  ( account -- flag )
    DUP ATACC.BLOCK @ IF DROP -1 EXIT THEN
    _ACB-SIZE ALLOCATE IF 2DROP 0 EXIT THEN
    DUP _ACB-SIZE 0 FILL
    SWAP ATACC.BLOCK ! -1 ;

\ Wipe the block's secrets and give it back.  The vault and session are
\ closed first when they are open.
: _AC-BLOCK-DROP  ( account -- )
    DUP ATACC.BLOCK @ 0= IF DROP EXIT THEN
    DUP ATACC.VAULT-OPEN @ IF
        DUP _AC.SESSION O2SESSION-VALID? IF
            DUP _AC.SESSION O2SESSION-CLOSE DROP
            DUP _AC.SESSION O2SESSION-FINI DROP
        THEN
        DUP _AC.VAULT CVAULT-FINI DROP
        0 OVER ATACC.VAULT-OPEN !
    THEN
    DUP _AC.POST OAUTH2-HTTP-POST-WIPE DROP
    DUP ATACC.BLOCK @ _ACB-SIZE 0 FILL
    DUP ATACC.BLOCK @ FREE
    0 SWAP ATACC.BLOCK ! ;

\ =====================================================================
\  Small helpers
\ =====================================================================

: _AC-NOW-S  ( account -- seconds )  ATACC.NOW @ 1000 / ;

: _AC-LOWER  ( a u -- )
    0 ?DO
        DUP I + C@ DUP [CHAR] A >= OVER [CHAR] Z <= AND IF 32 + THEN
        OVER I + C!
    LOOP
    DROP ;

\ Copy text into a part, keeping its length; false when it does not fit.
: _AC-COPY  ( src-a src-u dst-a dst-cap length-field -- flag )
    >R
    2 PICK < IF 2DROP DROP R> DROP 0 EXIT THEN
    OVER R> !
    SWAP MOVE -1 ;

\ Durable numbers are big-endian, as in the vault's records.
: _AC-BE64!  ( u a -- )
    8 0 DO  OVER 56 I 8 * - RSHIFT 255 AND  OVER I + C!  LOOP 2DROP ;

: _AC-BE64@  ( a -- u )
    0 SWAP 8 0 DO  SWAP 8 LSHIFT OVER I + C@ OR SWAP  LOOP DROP ;

\ A fresh correlation value: 32 bytes of entropy in base64url.
: _AC-CORRELATION  ( account -- flag )
    >R
    R@ _AC.RAW 32 ENTROPY-FILL ENTROPY-S-OK <> IF R> DROP 0 EXIT THEN
    R@ _AC.RAW 32 R@ _AC.CORR O2CODE-STATE-SIZE JOSE-B64URL-ENCODE
    R@ _AC.RAW 32 0 FILL
    R> DROP
    JOSE-B64URL-S-OK = SWAP O2CODE-STATE-SIZE = AND ;

\ =====================================================================
\  The account's record
\ =====================================================================
\  A signed-in account keeps a plain file, "account" in its folder,
\  replaced whole through a checked replacement: the DID and handle, the
\  session's end, the vault records of the DPoP key and the session, the
\  authorization server's issuer and its last DPoP nonce.  The tokens and
\  the key stay sealed in the vault; a handle and a DID are public names,
\  and the record identifiers already name the vault's files.  The nonce
\  is kept because a token request needs one from the server it goes to:
\  a stale one draws the server's nonce challenge, whose sole retry
\  carries a fresh one.  Numbers are big-endian 64-bit cells:
\
\    0 magic "ATACSAV1"   8 version 1   16 total size   24 session end
\    32 DID length   40 handle length   48 issuer length   56 nonce length
\    64 DPoP key record   96 session record   128 the values, in order

0x4154414353415631 CONSTANT _ACR-MAGIC
1 CONSTANT _ACR-VERSION
 8 CONSTANT _ACR-VERSION-AT
16 CONSTANT _ACR-TOTAL
24 CONSTANT _ACR-END
32 CONSTANT _ACR-DID-U
40 CONSTANT _ACR-HANDLE-U
48 CONSTANT _ACR-ISSUER-U
56 CONSTANT _ACR-NONCE-U
64 CONSTANT _ACR-KEY-RID
96 CONSTANT _ACR-SESSION-RID

VARIABLE _ACR-AT     \ where the next value goes, or comes from
VARIABLE _ACR-U

: _ACR@  ( offset account -- u )  _AC.RECORD + _AC-BE64@ ;
: _ACR!  ( u offset account -- )  _AC.RECORD + _AC-BE64! ;

\ The record's path: the account's folder and "/account".
: _AC-RECORD-PATH  ( account -- a u ok? )
    >R
    R@ ATACC.ROOT-U @ DUP _ACR-U !
    9 + VFS-PATH-MAX > IF R> _AC.PATH 0 0 EXIT THEN
    R@ ATACC.ROOT-A @ R@ _AC.PATH _ACR-U @ MOVE
    _ACR-U @ IF
        R@ _AC.PATH _ACR-U @ + 1- C@ [CHAR] / = IF -1 _ACR-U +! THEN
    THEN
    S" /account" R@ _AC.PATH _ACR-U @ + SWAP DUP _ACR-U +! MOVE
    R> _AC.PATH _ACR-U @ -1 ;

\ The block's replacement, pointed at the record; false when it cannot be.
: _AC-REPL-START  ( account -- ok? )
    >R
    R@ _AC.REPL VREPL-SIZE 0 FILL
    R@ ATACC.VFS @ R@ _AC.REPL VREPL-INIT VREPL-S-OK <> IF R> DROP 0 EXIT THEN
    R@ _AC-RECORD-PATH 0= IF 2DROP R> _AC.REPL VREPL-FINI DROP 0 EXIT THEN
    R@ _AC.REPL VREPL-DERIVE-PATHS! VREPL-S-OK <> IF
        R> _AC.REPL VREPL-FINI DROP 0 EXIT
    THEN
    R> DROP -1 ;

: _AC-RECORD-PUT  ( a u account -- )
    _AC.RECORD _ACR-AT @ + SWAP DUP _ACR-AT +! MOVE ;

\ The nonce owner's borrow: the nonce goes into the record.
: _AC-NONCE-PUT  ( nonce-a nonce-u generation account -- nonce-u )
    NIP OVER >R _AC-RECORD-PUT R> ;

\ The record, made in the block: its length, or 0 when the server's
\ nonce cannot be borrowed.
: _AC-RECORD-MAKE  ( account -- u )
    >R
    R@ _AC.RECORD _ACR-HEADER 0 FILL
    _ACR-HEADER _ACR-AT !
    R@ _AC.DID R@ ATACC.DID-U @ R@ _AC-RECORD-PUT
    R@ _AC.HANDLE R@ ATACC.HANDLE-U @ R@ _AC-RECORD-PUT
    R@ _AC.ISSUER R@ ATACC.ISSUER-U @ R@ _AC-RECORD-PUT
    ['] _AC-NONCE-PUT R@ R@ _AC.ISSUER R@ ATACC.ISSUER-U @ R@ _AC.NONCE
    OAUTH2-DPOP-NONCE-WITH
    OAUTH2-DPOP-NONCE-S-OK <> OVER 0= OR IF DROP R> DROP 0 EXIT THEN
    _ACR-NONCE-U R@ _ACR!
    _ACR-MAGIC 0 R@ _ACR!
    _ACR-VERSION _ACR-VERSION-AT R@ _ACR!
    _ACR-AT @ _ACR-TOTAL R@ _ACR!
    R@ ATACC.SESSION-END @ _ACR-END R@ _ACR!
    R@ ATACC.DID-U @ _ACR-DID-U R@ _ACR!
    R@ ATACC.HANDLE-U @ _ACR-HANDLE-U R@ _ACR!
    R@ ATACC.ISSUER-U @ _ACR-ISSUER-U R@ _ACR!
    R@ _AC.KEY-RID R@ _AC.RECORD _ACR-KEY-RID + RID-SIZE MOVE
    R@ _AC.SESSION-RID R@ _AC.RECORD _ACR-SESSION-RID + RID-SIZE MOVE
    R> DROP _ACR-AT @ ;

\ Write the record.  When it cannot be written the session goes on, and
\ a restart signs the account out.
: _AC-RECORD-SAVE  ( account -- )
    >R
    R@ _AC-RECORD-MAKE ?DUP IF
        R@ _AC-REPL-START IF
            R@ _AC.RECORD SWAP R@ _AC.REPL VREPL-REPLACE
            R@ _AC.REPL VREPL-FINI DROP
            DUP VREPL-S-OK <> IF DUP R@ ATACC.DETAIL ! THEN
            VREPL-S-OK = IF 1 ELSE 0 THEN
        ELSE
            DROP 0
        THEN
    ELSE
        0
    THEN
    R> ATACC.SAVED ! ;

\ Whether the U bytes read are a whole record of this version.
: _AC-RECORD-SOUND?  ( u account -- flag )
    >R
    0 R@ _ACR@ _ACR-MAGIC =
    _ACR-VERSION-AT R@ _ACR@ _ACR-VERSION = AND
    _ACR-TOTAL R@ _ACR@ 2 PICK = AND
    _ACR-DID-U R@ _ACR@ 1 _ACB-DID-CAP 1+ WITHIN AND
    _ACR-HANDLE-U R@ _ACR@ _ACB-HANDLE-CAP 1+ U< AND
    _ACR-ISSUER-U R@ _ACR@ 1 O2CODE-ISSUER-CAPACITY 1+ WITHIN AND
    _ACR-NONCE-U R@ _ACR@ 1 OAUTH2-DPOP-NONCE-CAPACITY 1+ WITHIN AND
    DUP IF
        SWAP _ACR-HEADER _ACR-DID-U R@ _ACR@ + _ACR-HANDLE-U R@ _ACR@ +
        _ACR-ISSUER-U R@ _ACR@ + _ACR-NONCE-U R@ _ACR@ + = AND
    ELSE
        NIP
    THEN
    R> DROP ;

\ The record's next value, LENGTH bytes, copied to DST.
: _AC-RECORD-NEXT  ( dst length account -- )
    _AC.RECORD _ACR-AT @ + ROT ROT DUP _ACR-AT +! MOVE ;

\ The record read, checked whole, into the account's parts; the nonce
\ stays in the record until the session is open.
: _AC-RECORD-TAKE  ( u account -- ok? )
    2DUP _AC-RECORD-SOUND? 0= IF 2DROP 0 EXIT THEN
    NIP >R
    _ACR-HEADER _ACR-AT !
    _ACR-DID-U R@ _ACR@ DUP R@ ATACC.DID-U !
        R@ _AC.DID SWAP R@ _AC-RECORD-NEXT
    _ACR-HANDLE-U R@ _ACR@ DUP R@ ATACC.HANDLE-U !
        R@ _AC.HANDLE SWAP R@ _AC-RECORD-NEXT
    _ACR-ISSUER-U R@ _ACR@ DUP R@ ATACC.ISSUER-U !
        R@ _AC.ISSUER SWAP R@ _AC-RECORD-NEXT
    _ACR-END R@ _ACR@ R@ ATACC.SESSION-END !
    R@ _AC.RECORD _ACR-KEY-RID + R@ _AC.KEY-RID RID-SIZE MOVE
    R@ _AC.RECORD _ACR-SESSION-RID + R@ _AC.SESSION-RID RID-SIZE MOVE
    R> DROP -1 ;

\ Read the record into the block, after settling a replacement a restart
\ cut short; true when it holds a saved session.
: _AC-RECORD-LOAD  ( account -- ok? )
    >R
    R@ _AC-REPL-START 0= IF R> DROP 0 EXIT THEN
    R@ _AC.REPL VREPL-RECOVER
    R@ _AC.REPL VREPL-FINI DROP
    DUP VREPL-S-OK = OVER VREPL-S-ROLLED-BACK = OR
    SWAP VREPL-S-COMMITTED-CLEANUP = OR 0= IF R> DROP 0 EXIT THEN
    R@ _AC-RECORD-PATH 0= IF 2DROP R> DROP 0 EXIT THEN
    VFS-FF-READ R@ ATACC.VFS @ VFS-OPEN? IF DROP R> DROP 0 EXIT THEN
    DUP VFS-SIZE DUP _ACR-HEADER < OVER _ACR-CAP > OR IF
        DROP VFS-CLOSE? DROP R> DROP 0 EXIT
    THEN
    R@ _AC.RECORD OVER 3 PICK VFS-READ-EXACT
    ROT VFS-CLOSE? DROP
    IF DROP R> DROP 0 EXIT THEN
    R> _AC-RECORD-TAKE ;

\ Remove the record: the account is no longer kept.
: _AC-RECORD-REMOVE  ( account -- )
    DUP _AC-RECORD-PATH IF ROT ATACC.VFS @ VFS-RM DROP ELSE 2DROP DROP THEN ;

\ The record's handle and nonce, as last written or read.
: _AC-RECORD-HANDLE$  ( account -- a u )
    >R R@ _AC.RECORD _ACR-HEADER + _ACR-DID-U R@ _ACR@ +
    _ACR-HANDLE-U R> _ACR@ ;

: _AC-RECORD-NONCE$  ( account -- a u )
    >R R@ _AC.RECORD _ACR-HEADER +
    _ACR-DID-U R@ _ACR@ + _ACR-HANDLE-U R@ _ACR@ + _ACR-ISSUER-U R@ _ACR@ +
    _ACR-NONCE-U R> _ACR@ ;

\ Set up an account over a folder for its vault and record, a keyring the
\ vault's key comes from, and the volume that holds them.  When the
\ folder holds a session saved before a restart, the account opens it in
\ its next ticks; otherwise it is signed out.
: ATACCT-INIT  ( vfs root-a root-u keyring account -- status )
    DUP 0= IF 2DROP 2DROP DROP ATACCT-S-INVALID EXIT THEN
    >R
    R@ ATACCT-SIZE 0 FILL
    R@ ATACC.KEYRING !
    R@ ATACC.ROOT-U ! R@ ATACC.ROOT-A !
    R@ ATACC.VFS !
    _ATACC-MAGIC-VALUE R@ ATACC.MAGIC !
    R@ _AC-BLOCK-TAKE 0= IF R> DROP ATACCT-S-NOMEM EXIT THEN
    R@ _AC-RECORD-LOAD IF
        1 R@ ATACC.SAVED !  1 R@ ATACC.OPEN !
        ATACCT-OPENING R> ATACC.PHASE !  ATACCT-S-OK EXIT
    THEN
    R> _AC-BLOCK-DROP ATACCT-S-OK ;

\ =====================================================================
\  The vault, the DPoP key, the client and the session
\ =====================================================================

\ A fixed vault identity, so the vault the account sealed is the one it
\ opens again.
: _AC-VAULT-ID!  ( account -- )
    _AC.VAULT-ID RID-SIZE 0x41 FILL ;

: _AC-VAULT-OPEN  ( account -- status )
    DUP ATACC.VAULT-OPEN @ IF DROP CVAULT-S-OK EXIT THEN
    >R
    R@ _AC-VAULT-ID!
    R@ _AC.VCONFIG CVAULT-CONFIG-CLEAR DROP
    R@ ATACC.ROOT-A @ R@ _AC.VCONFIG CVAULT-C.ROOT !
    R@ ATACC.ROOT-U @ R@ _AC.VCONFIG CVAULT-C.ROOT-U !
    CVAULT-SECRET-CAPACITY-MAX R@ _AC.VCONFIG CVAULT-C.SECRET-CAPACITY !
    R@ _AC.BACKING R@ _AC.VCONFIG CVAULT-C.BACKING !
    CVAULT-SECRET-CAPACITY-MAX CVAULT-BACKING-SIZE
        R@ _AC.VCONFIG CVAULT-C.BACKING-U !
    R@ ATACC.VFS @ R@ _AC.VCONFIG CVAULT-C.VFS !
    R@ _AC.VAULT-ID R@ _AC.VCONFIG CVAULT-C.VAULT-ID !
    R@ ATACC.KEYRING @ KEYRING-ID DROP R@ _AC.VCONFIG CVAULT-C.KEY-ID !
    ['] KEYRING-RESOLVER R@ _AC.VCONFIG CVAULT-C.RESOLVER-XT !
    R@ ATACC.KEYRING @ R@ _AC.VCONFIG CVAULT-C.RESOLVER-CONTEXT !
    R@ _AC.VCONFIG R@ _AC.VAULT CVAULT-INIT
    DUP CVAULT-S-OK = IF -1 R@ ATACC.VAULT-OPEN ! THEN
    R> DROP ;

\ A fresh DPoP key for this sign-in, and the binding that names it.
: _AC-KEY-NEW  ( account -- key-status )
    >R
    R@ _AC.KEY-RID R@ _AC.VAULT CVAULT-RID-NEW CVAULT-S-OK <> IF
        R> DROP OAUTH2-P256-KEY-S-INTERNAL EXIT
    THEN
    R@ _AC.WORK OAUTH2-P256-KEY-DPOP-WORKSPACE-SIZE 0 FILL
    R@ _AC.KEY-RID R@ _AC.VAULT R@ _AC.SLOT R@ _AC.WORK
    OAUTH2-P256-KEY-PROVISION-DPOP
    DUP OAUTH2-P256-KEY-S-OK <> IF NIP R> DROP EXIT THEN
    DROP R@ ATACC.KEY-GEN !
    R@ _AC.BINDING OAUTH2-P256-KEY-BINDING-CLEAR DROP
    0 R@ _AC.SLOT R> _AC.BINDING OAUTH2-P256-KEY-BINDING-INIT ;

: _AC-PAIR!  ( a u address-field length-field -- )
    >R OVER R@ ! NIP ! R> DROP ;

\ The localhost client's selection, bound to the DPoP key.
: _AC-CONFIG-BUILD  ( account -- config-status )
    >R
    R@ _AC.CONFIG OAUTH2-CLIENT-CONFIG-WIPE DROP
    R@ _AC.CINPUT OAUTH2-CLIENT-CONFIG-INPUT-CLEAR DROP
    R@ _AC.BINDING OAUTH2-P256-KEY-BINDING-SIZE
        R@ _AC.CINPUT OAUTH2-CLIENT-CONFIG-I.BINDING-A
        R@ _AC.CINPUT OAUTH2-CLIENT-CONFIG-I.BINDING-U _AC-PAIR!
    ATACCT-CLIENT-ID$
        R@ _AC.CINPUT OAUTH2-CLIENT-CONFIG-I.CLIENT-ID-A
        R@ _AC.CINPUT OAUTH2-CLIENT-CONFIG-I.CLIENT-ID-U _AC-PAIR!
    ATACCT-REDIRECT$
        R@ _AC.CINPUT OAUTH2-CLIENT-CONFIG-I.REDIRECT-URI-A
        R@ _AC.CINPUT OAUTH2-CLIENT-CONFIG-I.REDIRECT-URI-U _AC-PAIR!
    ATACCT-SCOPE$
        R@ _AC.CINPUT OAUTH2-CLIENT-CONFIG-I.SCOPE-A
        R@ _AC.CINPUT OAUTH2-CLIENT-CONFIG-I.SCOPE-U _AC-PAIR!
    S" none"
        R@ _AC.CINPUT OAUTH2-CLIENT-CONFIG-I.AUTH-METHOD-A
        R@ _AC.CINPUT OAUTH2-CLIENT-CONFIG-I.AUTH-METHOD-U _AC-PAIR!
    0 0
        R@ _AC.CINPUT OAUTH2-CLIENT-CONFIG-I.AUTH-ALGORITHM-A
        R@ _AC.CINPUT OAUTH2-CLIENT-CONFIG-I.AUTH-ALGORITHM-U _AC-PAIR!
    OAUTH2-CLIENT-CONFIG-F-NATIVE OAUTH2-CLIENT-CONFIG-F-REFRESH OR
    OAUTH2-CLIENT-CONFIG-F-DPOP-BOUND OR
        R@ _AC.CINPUT OAUTH2-CLIENT-CONFIG-I.FLAGS !
    R@ _AC.CINPUT R> _AC.CONFIG OAUTH2-CLIENT-CONFIG-INIT ;

\ The durable session over the vault: its record, bound to the client and
\ to the issuer of the authorization server that granted it.
: _AC-SESSION-CONFIG  ( account -- session-status )
    >R
    R@ _AC.SCONFIG O2SESSION-CONFIG-CLEAR DROP
    R@ _AC.VAULT R@ _AC.SCONFIG O2SESSION-C.VAULT !
    R@ _AC.SESSION-RID R@ _AC.SCONFIG O2SESSION-C.RID !
    R@ _AC.BINDING R@ _AC.SCONFIG O2SESSION-C.BINDING-A !
    OAUTH2-P256-KEY-BINDING-SIZE R@ _AC.SCONFIG O2SESSION-C.BINDING-U !
    R@ _AC.ISSUER R@ _AC.SCONFIG O2SESSION-C.ISSUER-A !
    R@ ATACC.ISSUER-U @ R@ _AC.SCONFIG O2SESSION-C.ISSUER-U !
    R@ _AC.SCONFIG R> _AC.SESSION O2SESSION-INIT ;

\ A sign-in's session: a new record, under the ready profile's issuer.
: _AC-SESSION-INIT  ( account -- session-status )
    >R
    R@ _AC.SESSION-RID R@ _AC.VAULT CVAULT-RID-NEW CVAULT-S-OK <> IF
        R> DROP O2SESSION-S-INTERNAL EXIT
    THEN
    R@ _AC.PROFILE AT-OAUTH-PROFILE-ISSUER@ DROP
    DUP O2CODE-ISSUER-CAPACITY > IF 2DROP R> DROP O2SESSION-S-CAPACITY EXIT THEN
    DUP R@ ATACC.ISSUER-U ! R@ _AC.ISSUER SWAP MOVE
    R> _AC-SESSION-CONFIG ;

\ =====================================================================
\  Opening a session saved before a restart
\ =====================================================================
\  One vault read a tick: the DPoP key, then the session.  Opening needs
\  the keyring alone: while the keyring is locked it waits, as a sign-in
\  does, for the passphrase the vault's asking brings.  A session whose
\  records are gone, or were sealed under another keyring, is lost.  A
\  renewal claimed before the restart is given back; one whose refresh
\  token was already lent may not lend it again, and signs out.

0 CONSTANT _ACO-ON        \ the step went on
1 CONSTANT _ACO-WAIT      \ it waits for the keyring
2 CONSTANT _ACO-LOST      \ the saved session cannot be opened
3 CONSTANT _ACO-STORE     \ the vault failed; tried again when asked
4 CONSTANT _ACO-EXPOSED   \ open, but its refresh token was lent

: _AC-GONE-KEY?  ( key-status -- flag )
    DUP OAUTH2-P256-KEY-S-ABSENT = OVER OAUTH2-P256-KEY-S-REVOKED = OR
    OVER OAUTH2-P256-KEY-S-AUTH = OR OVER OAUTH2-P256-KEY-S-FORMAT = OR
    OVER OAUTH2-P256-KEY-S-KEY = OR OVER OAUTH2-P256-KEY-S-MISMATCH = OR
    SWAP OAUTH2-P256-KEY-S-CORRUPT = OR ;

: _AC-GONE-SESSION?  ( session-status -- flag )
    DUP O2SESSION-S-ABSENT = OVER O2SESSION-S-REVOKED = OR
    OVER O2SESSION-S-AUTH = OR OVER O2SESSION-S-FORMAT = OR
    SWAP O2SESSION-S-CORRUPT = OR ;

\ A failed step's outcome.  The vault answers locked while the keyring is
\ unlocked when the record was sealed under another keyring.
: _AC-OPEN-OUTCOME  ( locked? gone? account -- outcome )
    ROT IF
        NIP ATACC.KEYRING @ KEYRING-STATE@ KEYRING-UNLOCKED =
        IF _ACO-LOST ELSE _ACO-WAIT THEN EXIT
    THEN
    DROP IF _ACO-LOST ELSE _ACO-STORE THEN ;

\ The DPoP key from its record, and the client selection bound to it.
: _AC-OPEN-KEY  ( account -- outcome )
    >R
    R@ ATACC.KEYRING @ KEYRING-STATE@ KEYRING-ABSENT = IF R> DROP _ACO-LOST EXIT THEN
    R@ _AC-VAULT-OPEN CVAULT-S-OK <> IF R> DROP _ACO-STORE EXIT THEN
    R@ _AC.WORK OAUTH2-P256-KEY-DPOP-WORKSPACE-SIZE 0 FILL
    R@ _AC.KEY-RID R@ _AC.VAULT R@ _AC.SLOT R@ _AC.WORK
    OAUTH2-P256-KEY-SLOT-LOAD-DPOP
    DUP OAUTH2-P256-KEY-S-OK <> IF
        NIP DUP OAUTH2-P256-KEY-S-LOCKED = SWAP _AC-GONE-KEY?
        R> _AC-OPEN-OUTCOME EXIT
    THEN
    DROP R@ ATACC.KEY-GEN !
    R@ _AC.BINDING OAUTH2-P256-KEY-BINDING-CLEAR DROP
    0 R@ _AC.SLOT R@ _AC.BINDING OAUTH2-P256-KEY-BINDING-INIT
    OAUTH2-P256-KEY-S-OK <> IF R> DROP _ACO-STORE EXIT THEN
    R@ _AC-CONFIG-BUILD OAUTH2-CLIENT-CONFIG-S-OK <> IF R> DROP _ACO-STORE EXIT THEN
    2 R> ATACC.OPEN ! _ACO-ON ;

\ The nonce the record kept, for the token requests that follow.
: _AC-NONCE-RESTORE  ( account -- ok? )
    >R
    R@ _AC.NONCE OAUTH2-DPOP-NONCE-SIZE 0 FILL
    R@ _AC.ISSUER R@ ATACC.ISSUER-U @ R@ _AC-RECORD-NONCE$ R> _AC.NONCE
    OAUTH2-DPOP-NONCE-INIT OAUTH2-DPOP-NONCE-S-OK = ;

\ The session from its record, under the issuer that granted it.
: _AC-OPEN-SESSION  ( account -- outcome )
    >R
    R@ _AC.SESSION O2SESSION-VALID? 0= IF
        R@ _AC-SESSION-CONFIG O2SESSION-S-OK <> IF R> DROP _ACO-STORE EXIT THEN
    THEN
    R@ _AC.SESSION O2SESSION-OPEN
    DUP O2SESSION-S-OK <> IF
        NIP NIP DUP O2SESSION-S-LOCKED = SWAP _AC-GONE-SESSION?
        R> _AC-OPEN-OUTCOME EXIT
    THEN
    DROP SWAP R@ ATACC.SESSION-GEN !
    R@ _AC.TREQ O2TREQ-INIT
    R@ _AC-NONCE-RESTORE 0= IF DROP 0 R> ATACC.OPEN ! _ACO-LOST EXIT THEN
    DUP O2SESSION-PHASE-REFRESH-CLAIMED = IF DROP 3 R> ATACC.OPEN ! _ACO-ON EXIT THEN
    0 R> ATACC.OPEN !
    O2SESSION-PHASE-REFRESH-EXPOSED = IF _ACO-EXPOSED ELSE _ACO-ON THEN ;

\ A renewal claimed before the restart: nothing was lent, so it goes back.
: _AC-OPEN-ABORT  ( account -- outcome )
    >R
    R@ ATACC.SESSION-GEN @ R@ _AC.SESSION O2SESSION-REFRESH-ABORT
    O2SESSION-S-OK <> IF DROP R> DROP _ACO-STORE EXIT THEN
    R@ ATACC.SESSION-GEN !  0 R> ATACC.OPEN ! _ACO-ON ;

: _AC-OPEN-STEP  ( account -- outcome )
    DUP ATACC.OPEN @ CASE
        1 OF _AC-OPEN-KEY ENDOF
        2 OF _AC-OPEN-SESSION ENDOF
        3 OF _AC-OPEN-ABORT ENDOF
        >R DROP _ACO-ON R>
    ENDCASE ;

\ Waiting for the keyring, a step goes on only once it is unlocked.
: _AC-KEYRING-WAIT?  ( account -- flag )
    DUP ATACC.REASON @ ATACCT-R-LOCKED =
    SWAP ATACC.KEYRING @ KEYRING-STATE@ KEYRING-UNLOCKED <> AND ;

\ Signing out of a session not yet opened opens it first, so that its
\ tokens can be wiped; it waits for the keyring.  A session that cannot
\ be opened is left in the vault as it is.
: _AC-OPEN-OUT  ( account -- )
    >R
    R@ _AC-KEYRING-WAIT? IF R> DROP EXIT THEN
    R@ _AC-OPEN-STEP
    DUP _ACO-WAIT = IF DROP ATACCT-R-LOCKED R> ATACC.REASON ! EXIT THEN
    ATACCT-R-NONE R@ ATACC.REASON !
    DUP _ACO-LOST = SWAP _ACO-STORE = OR IF 0 R@ ATACC.OPEN ! THEN
    R> DROP ;

\ ---------------------------------------------------------------------
\  The exchanges lent the session
\ ---------------------------------------------------------------------

: _AC-LENT  ( account -- table ) _ATACC-LENT + ;
: _AC-LENT-N  ( account -- n ) _AC-LENT RTAB-COUNT@ ;
: _AC-LENT-NTH  ( index account -- exchange ) _AC-LENT 8 RTAB-NTH @ ;

\ The index of EXCHANGE among those lent, or -1.
: _AC-LENT-INDEX  ( exchange account -- index | -1 )
    DUP _AC-LENT-N 0 ?DO
        2DUP I SWAP _AC-LENT-NTH = IF 2DROP I UNLOOP EXIT THEN
    LOOP
    2DROP -1 ;

\ Whether EXCHANGE has let the session go: it no longer holds it, is no
\ longer valid, or was unbound now.  One a request holds has not.
: _AC-LEND-LET-GO?  ( exchange -- flag )
    DUP AT-XRPC-EXCHANGE-VALID? 0= IF DROP -1 EXIT THEN
    DUP AT-XRPC-EXCHANGE-STATE@ DROP AT-XRPC-EXCHANGE-STATE-IDLE = IF
        DROP -1 EXIT
    THEN
    AT-XRPC-EXCHANGE-UNBIND AT-XRPC-EXCHANGE-S-BUSY <> ;

\ Forgets each lent exchange that no longer holds the session.
: _AC-LENDS-SWEEP  ( account -- )
    DUP _AC-LENT-N
    BEGIN DUP 0> WHILE
        1- 2DUP SWAP _AC-LENT-NTH
        DUP AT-XRPC-EXCHANGE-VALID? IF
            AT-XRPC-EXCHANGE-STATE@ DROP AT-XRPC-EXCHANGE-STATE-IDLE =
        ELSE
            DROP -1
        THEN
        IF 2DUP SWAP _AC-LENT 8 RTAB-DELETE THEN
    REPEAT
    2DROP ;

\ Unbinds each lent exchange that no request holds and forgets it: true
\ once none is left.
: _AC-LENDS-RELEASE  ( account -- none-left? )
    DUP _AC-LENT-N
    BEGIN DUP 0> WHILE
        1- 2DUP SWAP _AC-LENT-NTH _AC-LEND-LET-GO? IF
            2DUP SWAP _AC-LENT 8 RTAB-DELETE
        THEN
    REPEAT
    DROP _AC-LENT-N 0= ;

\ Signed out, for REASON: what the sheet shows goes at once, and the
\ vault's records go over the next ticks.
: _AC-SIGNED-OUT  ( reason account -- )
    >R R@ ATACC.REASON !
    0 R@ ATACC.STEP ! 0 R@ ATACC.AFTER ! 0 R@ ATACC.ATTEMPT !
    0 R@ ATACC.LINK-U ! 0 R@ ATACC.HANDLE-U ! 0 R@ ATACC.DID-U !
    0 R@ ATACC.NONCE-U ! 0 R@ ATACC.SESSION-END ! 0 R@ ATACC.THEN-CHECK !
    0 R@ ATACC.REVOKE ! 0 R@ ATACC.REVOKE-UNTIL !
    R@ ATACC.BLOCK @ IF ATACCT-SIGNING-OUT ELSE ATACCT-SIGNED-OUT THEN
    R> ATACC.PHASE ! ;

\ A step failed for REASON.  A sign-in stops and is forgotten; a check
\ goes back to signed in with the reason shown.
: _AC-FAIL  ( reason account -- )
    DUP ATACC.PHASE @ ATACCT-CHECKING = IF
        >R R@ ATACC.REASON ! 0 R@ ATACC.STEP ! 0 R@ ATACC.AFTER !
        ATACCT-SIGNED-IN R> ATACC.PHASE ! EXIT
    THEN
    _AC-SIGNED-OUT ;

\ Whether the token request in hand is a renewal.
: _AC-REFRESHING?  ( account -- flag )
    _AC.TREQ O2TREQ-KIND@ DROP O2TREQ-KIND-REFRESH = ;

\ A token step failed.  A renewal's refresh token was lent and may have
\ left, and the session may not lend it again, so the account is signed
\ out; a sign-in's request simply stops.  Whether the step renews was
\ taken when it began, since answering a response may end the request.
: _AC-TOKEN-FAIL  ( reason account -- )
    DUP _AC.TREQ O2TREQ-ABANDON DROP
    _ACT-RENEW @ IF NIP ATACCT-R-RENEWAL SWAP _AC-SIGNED-OUT EXIT THEN
    _AC-FAIL ;

: _AC-SERVICE-FREE?  ( account -- flag )
    ATACC.SERVICE @ DUP XIO-ACTIVE? SWAP XIOS.RETAINED @ 0<> OR 0= ;

\ =====================================================================
\  One network step as one external I/O operation
\ =====================================================================

1 CONSTANT _ACS-GET       \ identity or metadata, through the resource
2 CONSTANT _ACS-PAR       \ the pushed authorization request
3 CONSTANT _ACS-TOKEN     \ a token request: a code, or a renewal
4 CONSTANT _ACS-SESSION   \ getSession, through the XRPC exchange
5 CONSTANT _ACS-DNS       \ a DNS exchange the identity resolver asked for
6 CONSTANT _ACS-REVOKE    \ the session's access token, revoked at its server

\ The post's operation callbacks: lease a port for its target, start it,
\ poll it to its result; give the port back when it is wiped.
: _AC-POST-STEP  ( post-status -- step-status )
    DUP OAUTH2-HTTP-POST-S-PENDING = IF DROP XIO-STEP-PENDING EXIT THEN
    OAUTH2-HTTP-POST-S-OK = IF XIO-STEP-SUCCEEDED ELSE XIO-STEP-FAILED THEN ;

: _AC-POST-XSTART  ( operation account -- step-status )
    NIP >R
    R@ _AC.POST OAUTH2-HTTP-POST-TARGET@ R@ ATACC.BIND-CTX @
    R@ ATACC.BIND-XT @ EXECUTE
    ?DUP IF NIP R@ ATACC.DETAIL ! R> DROP XIO-STEP-FAILED EXIT THEN
    DUP 0= IF DROP R> DROP XIO-STEP-FAILED EXIT THEN
    DUP R@ ATACC.PORT !
    R@ _AC.POST OAUTH2-HTTP-POST-START
    DUP R> ATACC.DETAIL ! _AC-POST-STEP ;

: _AC-POST-XPOLL  ( operation account -- step-status )
    NIP _AC.POST OAUTH2-HTTP-POST-POLL _AC-POST-STEP ;

: _AC-POST-XCANCEL  ( operation account -- )
    NIP _AC.POST OAUTH2-HTTP-POST-CANCEL DROP ;

: _AC-POST-XWIPE  ( operation account -- )
    NIP DUP ATACC.PORT @ ?DUP IF
        OVER ATACC.BIND-CTX @ 2 PICK ATACC.RELEASE-XT @ EXECUTE DROP
        0 OVER ATACC.PORT !
    THEN
    DROP ;

\ A DNS exchange's adapter and response arena come from the heap for the
\ exchange alone, since a response may take the largest message DNS
\ allows; the machine's name server answers it.
KDOSDNS-SIZE 7 + -8 AND CONSTANT _ACD-ADAPTER-SPAN
_ACD-ADAPTER-SPAN KDOSDNS-RESPONSE-MAX + 8 + CONSTANT _ACD-SIZE

: _AC-DNS-ADAPTER  ( block -- adapter )  7 + -8 AND ;
: _AC-DNS-ARENA  ( block -- arena )  _AC-DNS-ADAPTER _ACD-ADAPTER-SPAN + ;

: _AC-DNS-STEP  ( dns-status account -- step-status )
    OVER KDOSDNS-S-PENDING = IF 2DROP XIO-STEP-PENDING EXIT THEN
    OVER KDOSDNS-S-OK = IF 2DROP XIO-STEP-SUCCEEDED EXIT THEN
    ATACC.DETAIL ! XIO-STEP-FAILED ;

: _AC-DNS-XSTART  ( operation account -- step-status )
    NIP >R
    _ACD-SIZE ALLOCATE IF DROP R> DROP XIO-STEP-FAILED EXIT THEN
    DUP _AC-DNS-ARENA KDOSDNS-RESPONSE-MAX 2 PICK _AC-DNS-ADAPTER KDOSDNS-INIT
    ?DUP IF R@ ATACC.DETAIL ! FREE R> DROP XIO-STEP-FAILED EXIT THEN
    R@ ATACC.DNS !
    R@ _AC.IDRESOLVER ATID-DNS-QUERY$
    ?DUP IF NIP NIP R@ ATACC.DETAIL ! R> DROP XIO-STEP-FAILED EXIT THEN
    DNS-SERVER-IP R@ ATACC.DNS @ _AC-DNS-ADAPTER KDOSDNS-START
    R> _AC-DNS-STEP ;

: _AC-DNS-XPOLL  ( operation account -- step-status )
    NIP DUP ATACC.DNS @ _AC-DNS-ADAPTER KDOSDNS-POLL SWAP _AC-DNS-STEP ;

: _AC-DNS-XCANCEL  ( operation account -- )
    NIP ATACC.DNS @ ?DUP IF _AC-DNS-ADAPTER KDOSDNS-CANCEL DROP THEN ;

\ The exchange's block goes back once its adapter is wiped; an adapter
\ whose cleanup is uncertain keeps its block, which still names it.
: _AC-DNS-XWIPE  ( operation account -- )
    NIP DUP ATACC.DNS @ ?DUP IF
        DUP _AC-DNS-ADAPTER KDOSDNS-WIPE KDOSDNS-S-OK = IF FREE ELSE DROP THEN
    THEN
    0 SWAP ATACC.DNS ! ;

VARIABLE _ACS-UNTIL  \ a deadline the next submit takes, or 0 for a step's

\ Configure and submit the step's operation.  Its deadline is a step's
\ time from now, unless the caller set _ACS-UNTIL.
: _AC-SUBMIT  ( context start poll cancel wipe account -- flag )
    _ACS-A !
    _ACS-A @ _AC.OP XIO-OP-INIT
    1 _ACS-A @ ATACC.REQUEST-GEN +!
    >R >R >R >R >R
    _ACS-A @ ATACC.SERVICE @ _ACS-A @ ATACC.OWNER-ID @
    _ACS-A @ ATACC.OWNER-GEN @ _ACS-A @ ATACC.REQUEST-GEN @
    _ACS-UNTIL @ ?DUP 0= IF MS@ ATACCT-STEP-MS + THEN  0 _ACS-UNTIL !
    R> R> R> R> R>
    _ACS-A @ _AC.OP XIO-OP-CONFIGURE
    ?DUP 0= IF _ACS-A @ ATACC.SERVICE @ _ACS-A @ _AC.OP XIO-SUBMIT THEN
    ?DUP IF
        _ACS-A @ ATACC.DETAIL ! _ACS-A @ _AC.OP XIO-OP-INIT 0 EXIT
    THEN
    -1 _ACS-A @ ATACC.RUNNING ! -1 ;

\ A GET of one target through the HTTP resource, under the identity or
\ the OAuth metadata policy.
: _AC-GET  ( target identity? account -- flag )
    >R
    R@ _AC.HRES HTTP-RESOURCE-SIZE 0 FILL
    R@ _AC.HRES HRES-INIT
    R@ _AC.HSPEC HRES-SPEC-INIT
    SWAP HTARGET-URI$ R@ _AC.HSPEC HRES-SPEC-TARGET! ?DUP IF
        R@ ATACC.DETAIL ! DROP R> DROP 0 EXIT
    THEN
    IF
        S" */*" R@ _AC.HSPEC HRES-SPEC-ACCEPT! DROP
        R@ _AC.HSPEC ATID-HRES-SPEC-POLICY!
    ELSE
        S" application/json" R@ _AC.HSPEC HRES-SPEC-ACCEPT! DROP
        R@ _AC.HSPEC AT-OAUTH-HRES-SPEC-POLICY!
    THEN
    ?DUP IF R@ ATACC.DETAIL ! R> DROP 0 EXIT THEN
    R@ ATACC.BIND-CTX @ R@ ATACC.BIND-XT @ R@ ATACC.RELEASE-XT @
        R@ _AC.HSPEC HRES-SPEC-BINDING!
    ?DUP IF R@ ATACC.DETAIL ! R> DROP 0 EXIT THEN
    R@ _AC.HSPEC HRES-SPEC-SEAL ?DUP IF R@ ATACC.DETAIL ! R> DROP 0 EXIT THEN
    R@ _AC.HSPEC 0 CARENA-HEAP-FREE 2 / 1 MAX R@ _AC.HRES HRES-CONFIGURE
    ?DUP IF R@ ATACC.DETAIL ! R> DROP 0 EXIT THEN
    _ACS-GET R@ ATACC.STEP !
    R@ _AC.HRES ['] HRES-XIO-START ['] HRES-XIO-POLL
    ['] HRES-XIO-CANCEL ['] HRES-XIO-WIPE R> _AC-SUBMIT ;

\ After an operation has ended: take a success, then reset the operation,
\ which wipes the step's resource or post.
: _AC-OP-END  ( account -- )
    >R
    R@ _AC.OP XIOO.STATE @ XIO-STATE-SUCCEEDED = IF
        R@ ATACC.SERVICE @ R@ ATACC.OWNER-ID @ R@ ATACC.OWNER-GEN @
        R@ ATACC.REQUEST-GEN @ R@ _AC.OP XIO-TAKE 2DROP
    THEN
    R@ _AC.OP XIOO.STATE @ XIO-STATE-RESET <> IF
        R@ ATACC.SERVICE @ R@ _AC.OP XIO-RESET DROP
    THEN
    0 R> ATACC.RUNNING ! ;

\ =====================================================================
\  Finding: identity, then the authorization server
\ =====================================================================

\ A DNS query with a fresh transaction ID; when entropy or the query
\ fails, so does the action, and the resolver tries the handle's HTTPS
\ address instead.
: _AC-DNS-QUERY  ( account -- )
    >R
    R@ _AC.RAW 2 ENTROPY-FILL ENTROPY-S-OK = IF
        R@ _AC.RAW C@ 8 LSHIFT R@ _AC.RAW 1+ C@ OR
        R@ _AC.IDRESOLVER ATID-DNS-QUERY-BUILD ATID-S-OK = IF R> DROP EXIT THEN
    THEN
    R> _AC.IDRESOLVER ATID-ACTION-FAIL DROP ;

: _AC-DNS-SEND  ( account -- )
    >R _ACS-DNS R@ ATACC.STEP !
    R@ ['] _AC-DNS-XSTART ['] _AC-DNS-XPOLL ['] _AC-DNS-XCANCEL
    ['] _AC-DNS-XWIPE R@ _AC-SUBMIT
    0= IF ATACCT-R-NETWORK R@ _AC-FAIL THEN
    R> DROP ;

\ The identity's next action: a DNS exchange for a handle's _atproto
\ record, a GET, the profile's start, or failure.
: _AC-ID-NEXT  ( account -- )
    >R
    R@ _AC.IDRESOLVER ATID-ACTION@ DROP
    DUP ATID-A-DNS-QUERY = IF
        DROP R@ _AC-DNS-QUERY
        R@ _AC.IDRESOLVER ATID-ACTION@ DROP
    THEN
    DUP ATID-A-DNS-EXCHANGE = IF DROP R> _AC-DNS-SEND EXIT THEN
    DUP ATID-A-HANDLE-HTTPS = OVER ATID-A-DID-DOCUMENT = OR IF
        DROP
        R@ _AC.IDRESOLVER ATID-HTTP-TARGET@ DROP
        -1 R@ _AC-GET 0= IF ATACCT-R-NETWORK R@ _AC-FAIL THEN
        R> DROP EXIT
    THEN
    ATID-A-DONE <> IF ATACCT-R-NOT-FOUND R> _AC-FAIL EXIT THEN
    R@ _AC.IDRESULT ATID-HANDLE@ ATID-S-OK = IF
        R@ _AC.HANDLE _ACB-HANDLE-CAP R@ ATACC.HANDLE-U _AC-COPY DROP
    ELSE
        2DROP 0 R@ ATACC.HANDLE-U !
    THEN
    R@ _AC.IDRESULT ATID-DID@ DROP
        R@ _AC.DID _ACB-DID-CAP R@ ATACC.DID-U _AC-COPY DROP
    R@ _AC.PROFILE AT-OAUTH-PROFILE-INIT DROP
    R@ _AC.IDRESULT R@ _AC.PROFILE AT-OAUTH-PROFILE-BEGIN
    AT-OAUTH-PROFILE-S-OK <> IF ATACCT-R-NOT-FOUND R> _AC-FAIL EXIT THEN
    R@ _AC.PROFILE AT-OAUTH-PROFILE-RESOURCE-METADATA-TARGET@ DROP
    0 R@ _AC-GET 0= IF ATACCT-R-NETWORK R@ _AC-FAIL THEN
    R> DROP ;

\ Found again for a check after a restart: the authorization server must
\ be the one that granted the session, else the session is lost; a
\ handle that changed is saved.
: _AC-FOUND-AGAIN  ( account -- )
    >R
    0 R@ ATACC.STEP !
    R@ _AC.PROFILE AT-OAUTH-PROFILE-ISSUER@ DROP
    R@ _AC.ISSUER R@ ATACC.ISSUER-U @ COMPARE IF
        ATACCT-R-LOST R> _AC-SIGNED-OUT EXIT
    THEN
    R@ ATACC.SAVED @ 1 = IF
        R@ _AC.HANDLE R@ ATACC.HANDLE-U @ R@ _AC-RECORD-HANDLE$ COMPARE IF
            2 R@ ATACC.SAVED !
        THEN
    THEN
    R> DROP ;

\ A DNS exchange has ended: its response goes to the resolver.  When the
\ exchange failed, or the resolver could not take the response, the
\ action fails and the resolver tries the handle's HTTPS address.
: _AC-DNS-DONE  ( account -- )
    >R
    R@ _AC.OP XIOO.STATE @ XIO-STATE-SUCCEEDED = IF
        R@ ATACC.DNS @ _AC-DNS-ADAPTER KDOSDNS-RESPONSE$
        KDOSDNS-S-OK = IF
            R@ _AC.IDRESOLVER ATID-DNS-RESPONSE! DROP
        ELSE
            2DROP
        THEN
    THEN
    R@ _AC.IDRESOLVER ATID-ACTION@ DROP ATID-A-DNS-EXCHANGE = IF
        R@ _AC.IDRESOLVER ATID-ACTION-FAIL DROP
    THEN
    R@ _AC-OP-END
    R> _AC-ID-NEXT ;

\ A GET has ended: hand it to the resolver or the profile and go on.
: _AC-GET-DONE  ( account -- )
    >R
    R@ _AC.OP XIOO.STATE @ XIO-STATE-SUCCEEDED <> IF
        R@ _AC.OP XIOO.ERROR @ R@ ATACC.DETAIL !
        R@ _AC-OP-END ATACCT-R-NETWORK R> _AC-FAIL EXIT
    THEN
    R@ _AC.PROFILE AT-OAUTH-PROFILE-PHASE@ DROP
    DUP AT-OAUTH-PROFILE-PHASE-RESOURCE-METADATA = IF
        DROP
        R@ _AC.HRES R@ _AC.WORK R@ _AC.PROFILE AT-OAUTH-HRES-RESOURCE!
        R@ _AC-OP-END
        AT-OAUTH-PROFILE-S-OK <> IF ATACCT-R-NOT-FOUND R> _AC-FAIL EXIT THEN
        R@ _AC.PROFILE
            AT-OAUTH-PROFILE-AUTHORIZATION-SERVER-METADATA-TARGET@ DROP
        0 R@ _AC-GET 0= IF ATACCT-R-NETWORK R@ _AC-FAIL THEN
        R> DROP EXIT
    THEN
    AT-OAUTH-PROFILE-PHASE-AUTHORIZATION-SERVER-METADATA = IF
        R@ _AC.HRES R@ _AC.WORK R@ _AC.PROFILE
            AT-OAUTH-HRES-AUTHORIZATION-SERVER!
        R@ _AC-OP-END
        AT-OAUTH-PROFILE-S-OK <> IF ATACCT-R-NOT-FOUND R> _AC-FAIL EXIT THEN
        R@ _AC.PROFILE AT-OAUTH-PROFILE-READY? 0= IF
            ATACCT-R-NOT-FOUND R> _AC-FAIL EXIT
        THEN
        R@ ATACC.PHASE @ ATACCT-CHECKING = IF R> _AC-FOUND-AGAIN EXIT THEN
        ATACCT-ASKING R@ ATACC.PHASE !
        0 R> ATACC.STEP ! EXIT
    THEN
    \ An exchange that ended without an answer the resolver can take, as
    \ when the server says it has no such document, fails the resolver's
    \ action: the resolver then falls back as the identity core says,
    \ rather than asking for the same document again.
    R@ _AC.HRES HRES-RESULT-VALID? IF
        R@ _AC.HRES R@ _AC.IDRESOLVER ATID-HRES-RESPONSE! DROP
    ELSE
        R@ _AC.IDRESOLVER ATID-ACTION-FAIL DROP
    THEN
    R@ _AC-OP-END
    R> _AC-ID-NEXT ;

\ =====================================================================
\  Asking: the pushed authorization request
\ =====================================================================

\ A fresh post and arenas for the next request.
: _AC-POST-FRESH  ( account -- )
    DUP _AC.POST OAUTH2-HTTP-POST-WIPE DROP
    DUP _AC.POST OAUTH2-HTTP-POST-SIZE 0 FILL
    DUP _AC.PREQ _ACB-REQUEST-CAP 0 FILL
    DUP _AC.PFORM _ACB-FORM-CAP 0 FILL
    _AC.PRSP _ACB-RESPONSE-CAP 0 FILL ;

: _AC-SEND-POST  ( step account -- )
    >R R@ ATACC.STEP !
    R@ ['] _AC-POST-XSTART ['] _AC-POST-XPOLL ['] _AC-POST-XCANCEL
    ['] _AC-POST-XWIPE R@ _AC-SUBMIT
    0= IF ATACCT-R-NETWORK R@ _AC-FAIL THEN
    R> DROP ;

\ The login hint is what the person typed, resolved: the handle, or the
\ DID when the account has no verified handle.
: _AC-PAR-INPUT  ( account -- )
    >R
    R@ _AC.PINPUT AT-OAUTH-PAR-P256-INPUT-CLEAR DROP
    R@ ATACC.HANDLE-U @ ?DUP IF
        R@ _AC.HANDLE SWAP
    ELSE
        R@ _AC.DID R@ ATACC.DID-U @
    THEN
    R@ _AC.PINPUT AT-OAUTH-PAR-P256-I.LOGIN-U !
    R@ _AC.PINPUT AT-OAUTH-PAR-P256-I.LOGIN-A !
    R@ ATACC.NONCE-U @ IF R@ _AC.NONCE-BUF R@ ATACC.NONCE-U @ ELSE 0 0 THEN
    R@ _AC.PINPUT AT-OAUTH-PAR-P256-I.NONCE-U !
    R@ _AC.PINPUT AT-OAUTH-PAR-P256-I.NONCE-A !
    R@ _AC-NOW-S R@ _AC.PINPUT AT-OAUTH-PAR-P256-I.IAT !
    R@ _AC.VAULT R@ _AC.PINPUT AT-OAUTH-PAR-P256-I.VAULT !
    R@ _AC.CONFIG R@ _AC.PINPUT AT-OAUTH-PAR-P256-I.CONFIG !
    R@ _AC.PROFILE R@ _AC.PINPUT AT-OAUTH-PAR-P256-I.PROFILE !
    R@ _AC.CODE R@ _AC.PINPUT AT-OAUTH-PAR-P256-I.TRANSACTION !
    R@ _AC.POST R@ _AC.PINPUT AT-OAUTH-PAR-P256-I.POST !
    R@ _AC.PREQ R@ _AC.PINPUT AT-OAUTH-PAR-P256-I.REQUEST-A !
    _ACB-REQUEST-CAP R@ _AC.PINPUT AT-OAUTH-PAR-P256-I.REQUEST-CAP !
    R@ _AC.PFORM R@ _AC.PINPUT AT-OAUTH-PAR-P256-I.FORM-A !
    _ACB-FORM-CAP R@ _AC.PINPUT AT-OAUTH-PAR-P256-I.FORM-CAP !
    R@ _AC.PRSP R@ _AC.PINPUT AT-OAUTH-PAR-P256-I.RESPONSE-A !
    _ACB-RESPONSE-CAP R> _AC.PINPUT AT-OAUTH-PAR-P256-I.RESPONSE-CAP ! ;

\ The first attempt makes the sign-in's DPoP key, its client selection and
\ its authorization transaction; both attempts build and send the request.
\ While the keyring is locked the attempt waits: the vault asked the
\ keyring for its key, which tells Desk to ask for the passphrase.  A
\ machine with no keyring yet has no key for the vault to name, so the
\ attempt asks the keyring's resolver itself, which tells Desk to have one
\ set up, and waits the same way.
: _AC-ASK  ( account -- )
    >R
    R@ ATACC.KEYRING @ KEYRING-STATE@ KEYRING-UNLOCKED <>
    R@ ATACC.REASON @ ATACCT-R-LOCKED = AND IF R> DROP EXIT THEN
    R@ ATACC.KEYRING @ KEYRING-STATE@ KEYRING-ABSENT = IF
        R@ ATACC.KEYRING @ >R R@ KEYRING-ID 0 0 R> KEYRING-RESOLVER DROP
        ATACCT-R-LOCKED R> ATACC.REASON ! EXIT
    THEN
    R@ _AC-VAULT-OPEN CVAULT-S-OK <> IF ATACCT-R-STORE R> _AC-FAIL EXIT THEN
    R@ ATACC.ATTEMPT @ 0= IF
        R@ ATACC.KEY-GEN @ 0= IF
            R@ _AC-KEY-NEW
            DUP OAUTH2-P256-KEY-S-LOCKED = IF
                DROP ATACCT-R-LOCKED R> ATACC.REASON ! EXIT
            THEN
            OAUTH2-P256-KEY-S-OK <> IF ATACCT-R-STORE R> _AC-FAIL EXIT THEN
        THEN
        ATACCT-R-NONE R@ ATACC.REASON !
        R@ _AC-CONFIG-BUILD OAUTH2-CLIENT-CONFIG-S-OK <> IF
            ATACCT-R-STORE R> _AC-FAIL EXIT
        THEN
        R@ _AC.CODE O2CODE-INIT
        R@ _AC.CONFIG R@ _AC.PROFILE R@ _AC.CODE R@ _AC.WORK
        AT-OAUTH-PAR-PREPARE
        AT-OAUTH-PAR-S-OK <> IF ATACCT-R-SERVER R> _AC-FAIL EXIT THEN
    THEN
    R@ _AC-POST-FRESH
    R@ _AC-PAR-INPUT
    R@ _AC.WORK _ACB-WORK-SIZE 0 FILL
    R@ _AC.PINPUT R@ _AC.WORK AT-OAUTH-PAR-P256-BUILD
    DUP R@ ATACC.DETAIL !
    AT-OAUTH-PAR-S-OK <> IF ATACCT-R-SERVER R> _AC-FAIL EXIT THEN
    _ACS-PAR R> _AC-SEND-POST ;

\ The browser link, from the accepted request.
: _AC-LAUNCH  ( account -- )
    >R
    R@ _AC.CONFIG R@ _AC.PROFILE R@ _AC-NOW-S R@ _AC.CODE
    R@ _AC.LINK AT-OAUTH-AUTHORIZATION-URL-CAPACITY R@ _AC.WORK
    AT-OAUTH-AUTHORIZATION-LAUNCH
    AT-OAUTH-AUTHORIZATION-S-OK <> IF
        DROP ATACCT-R-SERVER R> _AC-FAIL EXIT
    THEN
    R@ ATACC.LINK-U !
    0 R@ ATACC.STEP ! ATACCT-R-NONE R@ ATACC.REASON !
    ATACCT-WAITING R> ATACC.PHASE ! ;

\ The request has ended.  A first refusal that carries a DPoP nonce is
\ the nonce challenge: the sole retry sends a fresh proof under it.
: _AC-PAR-DONE  ( account -- )
    >R
    R@ _AC.OP XIOO.STATE @ XIO-STATE-SUCCEEDED <> IF
        R@ _AC-OP-END ATACCT-R-NETWORK R> _AC-FAIL EXIT
    THEN
    R@ _AC.POST R@ _AC-NOW-S R@ _AC.PROFILE R@ _AC.CODE R@ _AC.WORK
    AT-OAUTH-PAR-ACCEPT
    AT-OAUTH-PAR-S-OK = IF
        R@ _AC.NONCE OAUTH2-DPOP-NONCE-SIZE 0 FILL
        R@ _AC.PROFILE AT-OAUTH-PROFILE-ISSUER@ DROP 2SWAP
        R@ _AC.NONCE OAUTH2-DPOP-NONCE-INIT DROP
        R@ _AC-OP-END
        R> _AC-LAUNCH EXIT
    THEN
    2DROP
    R@ ATACC.ATTEMPT @ 0=
    R@ _AC.POST OAUTH2-HTTP-POST-HTTP-STATUS@ DUP 400 = SWAP 401 = OR AND IF
        R@ _AC.POST OAUTH2-HTTP-POST-NONCE@ IF
            R@ _AC.NONCE-BUF _ACB-NONCE-CAP R@ ATACC.NONCE-U _AC-COPY IF
                1 R@ ATACC.ATTEMPT !
                R@ _AC-OP-END 0 R> ATACC.STEP ! EXIT
            THEN
        ELSE
            2DROP
        THEN
    THEN
    R@ _AC-OP-END ATACCT-R-SERVER R> _AC-FAIL ;

\ =====================================================================
\  Waiting: the address the browser ended on
\ =====================================================================

VARIABLE _ACP-A
VARIABLE _ACP-U

: _AC-TRIM  ( a u -- a' u' )
    BEGIN DUP IF OVER C@ BL <= ELSE 0 THEN WHILE 1 /STRING REPEAT
    BEGIN DUP IF 2DUP + 1- C@ BL <= ELSE 0 THEN WHILE 1- REPEAT ;

\ The text after PREFIX and true, or the text and false.
: _AC-STRIP  ( a u prefix-a prefix-u -- a' u' flag )
    _ACP-U ! _ACP-A !
    DUP _ACP-U @ < IF 0 EXIT THEN
    OVER _ACP-U @ _ACP-A @ _ACP-U @ COMPARE IF 0 EXIT THEN
    _ACP-U @ /STRING -1 ;

: _AC-BEFORE-HASH  ( a u -- a u' )
    DUP 0 ?DO
        OVER I + C@ [CHAR] # = IF DROP I UNLOOP EXIT THEN
    LOOP ;

\ The pasted address: blanks trimmed, with or without its scheme, then
\ the exact redirect this sign-in sent and its query.  The authorization
\ transaction checks the query's state and issuer.  An address that is
\ not this sign-in's leaves the sign-in waiting; a denial ends it.
: ATACCT-ANSWER  ( a u now-ms account -- status )
    DUP ATACCT-VALID? 0= IF 2DROP 2DROP ATACCT-S-INVALID EXIT THEN
    DUP ATACC.PHASE @ ATACCT-WAITING <> IF
        2DROP 2DROP ATACCT-S-BUSY EXIT
    THEN
    DUP _ACT-A ! ATACC.NOW !
    _AC-TRIM
    S" http://" _AC-STRIP DROP
    ATACCT-REDIRECT$ 7 /STRING _AC-STRIP 0= IF
        2DROP ATACCT-R-ANSWER _ACT-A @ ATACC.REASON ! ATACCT-S-ANSWER EXIT
    THEN
    S" ?" _AC-STRIP 0= IF
        2DROP ATACCT-R-ANSWER _ACT-A @ ATACC.REASON ! ATACCT-S-ANSWER EXIT
    THEN
    _AC-BEFORE-HASH
    _ACT-A @ _AC.CODE _ACT-A @ _AC.WORK O2CODE-ACCEPT-CALLBACK
    DUP O2CODE-S-OK = IF
        DROP _ACT-A @ >R
        0 R@ ATACC.STEP ! 0 R@ ATACC.ATTEMPT ! 0 R@ ATACC.LINK-U !
        ATACCT-R-NONE R@ ATACC.REASON !
        ATACCT-FINISHING R> ATACC.PHASE ! ATACCT-S-OK EXIT
    THEN
    O2CODE-S-DENIED = IF
        ATACCT-R-DECLINED _ACT-A @ _AC-FAIL ATACCT-S-OK EXIT
    THEN
    ATACCT-R-ANSWER _ACT-A @ ATACC.REASON ! ATACCT-S-ANSWER ;

\ =====================================================================
\  Finishing: the token request and the session
\ =====================================================================

: _AC-TOKEN-INPUT  ( account -- )
    >R
    R@ _AC.TINPUT AT-OAUTH-TOKEN-P256-INPUT-CLEAR DROP
    R@ _AC-NOW-S R@ _AC.TINPUT AT-OAUTH-TOKEN-P256-I.IAT !
    R@ _AC.VAULT R@ _AC.TINPUT AT-OAUTH-TOKEN-P256-I.VAULT !
    R@ _AC.CONFIG R@ _AC.TINPUT AT-OAUTH-TOKEN-P256-I.CONFIG !
    R@ _AC.PROFILE R@ _AC.TINPUT AT-OAUTH-TOKEN-P256-I.PROFILE !
    R@ _AC.TREQ R@ _AC.TINPUT AT-OAUTH-TOKEN-P256-I.TOKEN-REQUEST !
    R@ _AC.NONCE R@ _AC.TINPUT AT-OAUTH-TOKEN-P256-I.NONCE-OWNER !
    R@ _AC.POST R@ _AC.TINPUT AT-OAUTH-TOKEN-P256-I.POST !
    R@ _AC.PREQ R@ _AC.TINPUT AT-OAUTH-TOKEN-P256-I.REQUEST-A !
    _ACB-REQUEST-CAP R@ _AC.TINPUT AT-OAUTH-TOKEN-P256-I.REQUEST-CAP !
    R@ _AC.PFORM R@ _AC.TINPUT AT-OAUTH-TOKEN-P256-I.FORM-A !
    _ACB-FORM-CAP R@ _AC.TINPUT AT-OAUTH-TOKEN-P256-I.FORM-CAP !
    R@ _AC.PRSP R@ _AC.TINPUT AT-OAUTH-TOKEN-P256-I.RESPONSE-A !
    _ACB-RESPONSE-CAP R> _AC.TINPUT AT-OAUTH-TOKEN-P256-I.RESPONSE-CAP ! ;

\ Build and send the token request the request object holds.  The time
\ the request leaves is the base its tokens' lifetimes count from.
: _AC-TOKEN-SEND  ( account -- )
    >R
    R@ _AC-REFRESHING? _ACT-RENEW !
    R@ _AC-POST-FRESH
    R@ _AC-TOKEN-INPUT
    R@ ATACC.NOW @ R@ ATACC.TOKEN-MS !
    R@ _AC.WORK _ACB-WORK-SIZE 0 FILL
    R@ _AC.TINPUT R@ _AC.WORK AT-OAUTH-TOKEN-P256-BUILD
    DUP R@ ATACC.DETAIL !
    AT-OAUTH-TOKEN-S-OK <> IF ATACCT-R-SERVER R> _AC-TOKEN-FAIL EXIT THEN
    _ACS-TOKEN R> _AC-SEND-POST ;

\ The code's exchange begins: the session over the vault, then the token
\ request captured from the authorization transaction.
: _AC-FINISH-START  ( account -- )
    >R
    R@ _AC-SESSION-INIT O2SESSION-S-OK <> IF
        ATACCT-R-STORE R> _AC-FAIL EXIT
    THEN
    R@ _AC.TREQ O2TREQ-INIT
    R@ _AC.CONFIG R@ _AC.PROFILE R@ _AC.CODE R@ _AC.TREQ R@ _AC.WORK
    AT-OAUTH-TOKEN-PREPARE
    AT-OAUTH-TOKEN-S-OK <> IF ATACCT-R-SERVER R> _AC-FAIL EXIT THEN
    R> _AC-TOKEN-SEND ;

\ The grant callbacks: install a sign-in's tokens, or commit a renewal's.
: _AC-GRANT-INSTALL  ( grant account -- result )
    >R R@ _AC.SESSION O2SESSION-INSTALL
    DUP O2SESSION-S-OK = IF
        SWAP R@ ATACC.SESSION-GEN !
        R@ ATACC.NOW @ ATACCT-SESSION-MS + R@ ATACC.SESSION-END !
    ELSE
        NIP
    THEN
    R> DROP ;

: _AC-GRANT-COMMIT  ( grant account -- result )
    >R R@ ATACC.SESSION-GEN @ R@ _AC.SESSION O2SESSION-REFRESH-COMMIT
    DUP O2SESSION-S-OK = IF SWAP R@ ATACC.SESSION-GEN ! ELSE NIP THEN
    R> DROP ;

\ The token request has ended.  A first 400 or 401 may be the nonce
\ challenge, which claims the sole retry; anything else is the answer.
\ A grant refused at admission names another account than the one asked
\ for, or less than the atproto scope.
: _AC-TOKEN-DONE  ( account -- )
    >R
    R@ _AC-REFRESHING? _ACT-RENEW !
    R@ _AC.OP XIOO.STATE @ XIO-STATE-SUCCEEDED <> IF
        R@ _AC-OP-END ATACCT-R-NETWORK R> _AC-TOKEN-FAIL EXIT
    THEN
    R@ _AC.POST OAUTH2-HTTP-POST-HTTP-STATUS@ DUP 400 = SWAP 401 = OR
    R@ _AC.TREQ O2TREQ-PHASE@ DROP O2TREQ-PHASE-FIRST-AWAITING = AND IF
        R@ _AC.CONFIG R@ _AC.PROFILE R@ _AC.TREQ R@ _AC.POST R@ _AC.NONCE
        R@ _AC.WORK AT-OAUTH-TOKEN-ACCEPT-NONCE-CHALLENGE
        R@ _AC-OP-END
        AT-OAUTH-TOKEN-S-OK = IF 0 R> ATACC.STEP ! EXIT THEN
        ATACCT-R-SERVER R> _AC-TOKEN-FAIL EXIT
    THEN
    R@ ATACC.TOKEN-MS @ R@ _AC.CONFIG R@ _AC.PROFILE R@ _AC.TREQ R@ _AC.POST
    R@ _AC.NONCE
    _ACT-RENEW @ IF ['] _AC-GRANT-COMMIT ELSE ['] _AC-GRANT-INSTALL THEN
    R@ R@ _AC.WORK AT-OAUTH-TOKEN-ACCEPT-SUCCESS
    R@ _AC-OP-END
    R@ _AC-POST-FRESH
    DUP AT-OAUTH-TOKEN-S-OK <> IF
        NIP AT-OAUTH-TOKEN-S-GRANT = IF ATACCT-R-GRANT ELSE ATACCT-R-SERVER THEN
        _ACT-RENEW @ IF DROP ATACCT-R-RENEWAL R> _AC-SIGNED-OUT EXIT THEN
        R> _AC-FAIL EXIT
    THEN
    DROP
    DUP R@ ATACC.DETAIL !
    O2SESSION-S-OK <> IF
        _ACT-RENEW @ IF ATACCT-R-RENEWAL R> _AC-SIGNED-OUT EXIT THEN
        ATACCT-R-STORE R> _AC-FAIL EXIT
    THEN
    _ACT-RENEW @ IF -1 R@ ATACC.AFTER ! THEN
    0 R> ATACC.STEP ! ;

\ =====================================================================
\  Confirming: getSession over the session's DPoP-bound token
\ =====================================================================

VARIABLE _ACX-U

\ The PDS's getSession address, from the profile's resource origin.
: _AC-XTARGET  ( account -- flag )
    >R
    R@ _AC.PROFILE AT-OAUTH-PROFILE-RESOURCE@ IF 2DROP R> DROP 0 EXIT THEN
    DUP _ACB-URI-CAP 64 - > IF 2DROP R> DROP 0 EXIT THEN
    DUP _ACX-U !
    R@ _AC.URI SWAP MOVE
    S" /xrpc/com.atproto.server.getSession"
    R@ _AC.URI _ACX-U @ + SWAP DUP _ACX-U +! MOVE
    R@ _AC.XTARGET HTARGET-INIT
    R@ _AC.URI _ACX-U @ R@ _AC.XTARGET HTARGET-PARSE
    R> DROP HTARGET-S-OK = ;

: _AC-CONFIRM  ( account -- )
    >R
    R@ _AC-XTARGET 0= IF ATACCT-R-SERVER R> _AC-FAIL EXIT THEN
    R@ _AC.XRPC AT-XRPC-EXCHANGE-VALID? 0= IF
        R@ _AC.XREQ _ACB-XREQ-CAP R@ _AC.XBODY _ACB-RESPONSE-CAP
        R@ _AC.XRPC AT-XRPC-EXCHANGE-INIT
        IF ATACCT-R-MEMORY R> _AC-FAIL EXIT THEN
    THEN
    R@ _AC.VAULT R@ _AC.CONFIG R@ _AC.PROFILE R@ _AC.SESSION
    R@ _AC.XRPC AT-XRPC-EXCHANGE-BIND
    IF ATACCT-R-STORE R> _AC-FAIL EXIT THEN
    \ getSession leases its port through the caller's binding too.
    R@ ATACC.BIND-CTX @ R@ ATACC.BIND-XT @ R@ ATACC.RELEASE-XT @
    R@ _AC.XRPC AT-XRPC-EXCHANGE-PORTS! IF
        R@ _AC.XRPC AT-XRPC-EXCHANGE-UNBIND DROP
        ATACCT-R-SERVER R> _AC-FAIL EXIT
    THEN
    R@ _AC-NOW-S AT-XRPC-METHOD-GET R@ _AC.XTARGET 0 0 0 0
    R@ _AC.XRPC AT-XRPC-EXCHANGE-PREPARE IF
        R@ _AC.XRPC AT-XRPC-EXCHANGE-UNBIND DROP
        ATACCT-R-SERVER R> _AC-FAIL EXIT
    THEN
    _ACS-SESSION R@ ATACC.STEP !
    R@ _AC.XRPC ['] AT-XRPC-EXCHANGE-XIO-START ['] AT-XRPC-EXCHANGE-XIO-POLL
    ['] AT-XRPC-EXCHANGE-XIO-CANCEL ['] AT-XRPC-EXCHANGE-XIO-WIPE R@ _AC-SUBMIT
    0= IF R@ _AC.XRPC AT-XRPC-EXCHANGE-UNBIND DROP ATACCT-R-NETWORK R@ _AC-FAIL THEN
    R> DROP ;

\ getSession has ended: its DID must be the profile's.
: _AC-SESSION-DONE  ( account -- )
    >R
    R@ _AC.OP XIOO.STATE @ XIO-STATE-SUCCEEDED = IF
        R@ _AC.XRPC AT-XRPC-EXCHANGE-HTTP-CODE@ DROP 200 = IF
            R@ _AC.XRPC AT-XRPC-EXCHANGE-BODY@ DROP
            R@ _AC.PROFILE R@ _AC.WORK AT-GETSESSION-ADMIT
            AT-GETSESSION-S-OK =
        ELSE 0 THEN
    ELSE 0 THEN
    R@ _AC-OP-END
    R@ _AC.XRPC AT-XRPC-EXCHANGE-UNBIND DROP
    IF
        R@ ATACC.PHASE @ ATACCT-FINISHING = IF 2 R@ ATACC.SAVED ! THEN
        0 R@ ATACC.STEP ! 0 R@ ATACC.AFTER !
        ATACCT-R-NONE R@ ATACC.REASON !
        ATACCT-SIGNED-IN R> ATACC.PHASE ! EXIT
    THEN
    ATACCT-R-SERVER R> _AC-FAIL ;

\ =====================================================================
\  Checking: renew a lapsed access token, then getSession
\ =====================================================================

\ Whether the access token has lapsed by the caller's clock.
: _AC-LAPSED?  ( account -- flag )
    DUP _AC.SESSION O2SESSION-EXPIRY@
    IF 2DROP DROP 0 EXIT THEN
    0= IF DROP DROP 0 EXIT THEN
    SWAP ATACC.NOW @ <= ;

\ The session lends its refresh token once: capture it into the request.
: _AC-EXPOSED  ( refresh-a refresh-u account -- result )
    >R R@ _AC.CORR R@ _AC.CONFIG R@ _AC.PROFILE R@ _AC.TREQ R@ _AC.WORK
    AT-OAUTH-TOKEN-PREPARE-REFRESH
    R> DROP ;

\ Renewal, first tick: claim the refresh.  A session without a refresh
\ token is only confirmed.
: _AC-CLAIM  ( account -- )
    >R
    R@ _AC-CORRELATION 0= IF ATACCT-R-SERVER R> _AC-FAIL EXIT THEN
    R@ _AC.TREQ O2TREQ-CLEAR? DROP
    R@ ATACC.SESSION-GEN @ R@ _AC.SESSION O2SESSION-REFRESH-CLAIM
    DUP O2SESSION-S-ABSENT = IF 2DROP -1 R> ATACC.AFTER ! EXIT THEN
    O2SESSION-S-OK <> IF DROP ATACCT-R-STORE R> _AC-FAIL EXIT THEN
    R@ ATACC.SESSION-GEN !
    1 R> ATACC.AFTER ! ;

\ Renewal, second tick: the session lends its refresh token into a token
\ request, which goes out.  Once the token was lent, a failure signs out:
\ the session may not lend it again.
: _AC-EXPOSE-SEND  ( account -- )
    >R
    0 R@ ATACC.AFTER !
    ['] _AC-EXPOSED R@ R@ ATACC.SESSION-GEN @ R@ _AC.SESSION
    O2SESSION-REFRESH-EXPOSE
    DUP O2SESSION-S-OK = OVER O2SESSION-S-CALLBACK = OR IF
        2 PICK R@ ATACC.SESSION-GEN !
    THEN
    O2SESSION-S-OK <> IF
        2DROP ATACCT-R-RENEWAL R> _AC-SIGNED-OUT EXIT
    THEN
    NIP AT-OAUTH-TOKEN-S-OK <> IF
        ATACCT-R-RENEWAL R> _AC-SIGNED-OUT EXIT
    THEN
    R> _AC-TOKEN-SEND ;

\ A check of a session opened after a restart first finds the account
\ again from its DID: the DID document, the PDS and its authorization
\ server, whose issuer must still be the session's.
: _AC-FIND-AGAIN  ( account -- )
    >R
    R@ _AC.PROFILE AT-OAUTH-PROFILE-INIT DROP
    R@ _AC.IDRESULT ATID-RESULT-INIT DROP
    R@ _AC.IDRESOLVER ATID-RESOLVER-CLEAR DROP
    R@ _AC.DID R@ ATACC.DID-U @ R@ _AC.IDRESULT R@ _AC.IDRESOLVER ATID-BEGIN-DID
    ATID-S-OK <> IF ATACCT-R-NOT-FOUND R> _AC-FAIL EXIT THEN
    R> _AC-ID-NEXT ;

\ A check's next step: find the account again, confirm, lend the claimed
\ token, resend after the nonce challenge, or decide whether the access
\ token has lapsed.
: _AC-CHECK-NEXT  ( account -- )
    DUP _AC.PROFILE AT-OAUTH-PROFILE-READY? 0= IF _AC-FIND-AGAIN EXIT THEN
    DUP ATACC.AFTER @ -1 = IF _AC-CONFIRM EXIT THEN
    DUP ATACC.AFTER @ 1 = IF _AC-EXPOSE-SEND EXIT THEN
    DUP _AC.TREQ O2TREQ-PHASE@ DROP O2TREQ-PHASE-RETRY-READY = IF
        _AC-TOKEN-SEND EXIT
    THEN
    DUP _AC-LAPSED? 0= IF -1 OVER ATACC.AFTER ! _AC-CONFIRM EXIT THEN
    _AC-CLAIM ;

: _AC-FINISH-NEXT  ( account -- )
    DUP _AC.TREQ O2TREQ-PHASE@ DROP
    DUP O2TREQ-PHASE-EMPTY = IF DROP _AC-FINISH-START EXIT THEN
    O2TREQ-PHASE-RETRY-READY = IF _AC-TOKEN-SEND EXIT THEN
    _AC-CONFIRM ;

\ A check begins: after the session's two weeks it signs out instead.
: _AC-CHECK-START  ( account -- )
    DUP ATACC.NOW @ OVER ATACC.SESSION-END @ >= IF
        ATACCT-R-ENDED SWAP _AC-SIGNED-OUT EXIT
    THEN
    0 OVER ATACC.STEP ! 0 OVER ATACC.AFTER ! ATACCT-R-NONE OVER ATACC.REASON !
    ATACCT-CHECKING SWAP ATACC.PHASE ! ;

\ Opening, a step a tick.  Waiting for the keyring, it goes on once the
\ keyring is unlocked; after a vault failure it waits until a check asks
\ again.  Once open the account is signed in, or checked at once when a
\ check was asked while it opened.
: _AC-OPEN-TICK  ( account -- changed? )
    >R
    R@ ATACC.REASON @ ATACCT-R-STORE = IF R> DROP 0 EXIT THEN
    R@ _AC-KEYRING-WAIT? IF R> DROP 0 EXIT THEN
    R@ _AC-OPEN-STEP CASE
        _ACO-ON OF
            ATACCT-R-NONE R@ ATACC.REASON !
            R@ ATACC.OPEN @ 0= IF
                ATACCT-SIGNED-IN R@ ATACC.PHASE !
                R@ ATACC.THEN-CHECK @ IF
                    0 R@ ATACC.THEN-CHECK !  R@ _AC-CHECK-START
                THEN
            THEN
        ENDOF
        _ACO-WAIT OF ATACCT-R-LOCKED R@ ATACC.REASON ! ENDOF
        _ACO-STORE OF ATACCT-R-STORE R@ ATACC.REASON ! ENDOF
        _ACO-EXPOSED OF ATACCT-R-RENEWAL R@ _AC-SIGNED-OUT ENDOF
        _ACO-LOST OF 0 R@ ATACC.OPEN ! ATACCT-R-LOST R@ _AC-SIGNED-OUT ENDOF
    ENDCASE
    R> DROP -1 ;

\ =====================================================================
\  Signing out: the server first, then this machine
\ =====================================================================
\  When the person signs out of a session, its server is first asked to
\  revoke the session's access token (RFC 7009), as the reference client
\  does, when the profile found in this run names a revocation endpoint.
\  It is best effort: one request, and the sole retry a nonce challenge
\  allows, all within one step's time from when the asking began.  The
\  session is then wiped and its key revoked whatever the server
\  answered, and the reason says what the server did.

\ The asking is over, for REASON; the post and its arenas, which carried
\ the token, are wiped.
: _AC-REVOKE-END  ( reason account -- )
    >R R@ ATACC.REASON !  0 R@ ATACC.REVOKE !  0 R@ ATACC.STEP !
    R> _AC-POST-FRESH ;

: _AC-REVOKE-INPUT  ( account -- )
    >R
    R@ _AC.RINPUT AT-OAUTH-REVOKE-INPUT-CLEAR DROP
    R@ _AC-NOW-S R@ _AC.RINPUT AT-OAUTH-REVOKE-I.IAT !
    R@ _AC.VAULT R@ _AC.RINPUT AT-OAUTH-REVOKE-I.VAULT !
    R@ _AC.CONFIG R@ _AC.RINPUT AT-OAUTH-REVOKE-I.CONFIG !
    R@ _AC.PROFILE R@ _AC.RINPUT AT-OAUTH-REVOKE-I.PROFILE !
    R@ _AC.SESSION R@ _AC.RINPUT AT-OAUTH-REVOKE-I.SESSION !
    R@ _AC.NONCE R@ _AC.RINPUT AT-OAUTH-REVOKE-I.NONCE-OWNER !
    R@ _AC.POST R@ _AC.RINPUT AT-OAUTH-REVOKE-I.POST !
    R@ _AC.PREQ R@ _AC.RINPUT AT-OAUTH-REVOKE-I.REQUEST-A !
    _ACB-REQUEST-CAP R@ _AC.RINPUT AT-OAUTH-REVOKE-I.REQUEST-CAP !
    R@ _AC.PFORM R@ _AC.RINPUT AT-OAUTH-REVOKE-I.FORM-A !
    _ACB-FORM-CAP R@ _AC.RINPUT AT-OAUTH-REVOKE-I.FORM-CAP !
    R@ _AC.PRSP R@ _AC.RINPUT AT-OAUTH-REVOKE-I.RESPONSE-A !
    _ACB-RESPONSE-CAP R> _AC.RINPUT AT-OAUTH-REVOKE-I.RESPONSE-CAP ! ;

\ The next request, or the end of the asking: with no session or key left
\ to ask with, no port binding, or no profile found in this run, the
\ server is not asked; a server that publishes no revocation endpoint
\ cannot be.  While another operation holds the I/O service the request
\ waits, until the time is spent.
: _AC-REVOKE-SEND  ( account -- )
    >R
    R@ ATACC.REVOKE-UNTIL @ 0= IF
        MS@ ATACCT-STEP-MS + R@ ATACC.REVOKE-UNTIL !
    THEN
    R@ ATACC.VAULT-OPEN @ 0= R@ ATACC.SESSION-GEN @ 0= OR
    R@ ATACC.KEY-GEN @ 0= OR R@ _AC-BOUND? 0= OR
    R@ _AC.PROFILE AT-OAUTH-PROFILE-READY? 0= OR IF
        ATACCT-R-OUT-UNASKED R> _AC-REVOKE-END EXIT
    THEN
    R@ _AC.PROFILE AT-OAUTH-PROFILE-REVOCATION-TARGET@ NIP
    AT-OAUTH-PROFILE-S-OK <> IF ATACCT-R-OUT-NO-ENDPOINT R> _AC-REVOKE-END EXIT THEN
    \ Time spent before a first request means the server was not asked;
    \ before the retry, that it refused the first.
    MS@ R@ ATACC.REVOKE-UNTIL @ - 0< 0= IF
        R@ ATACC.REVOKE @ 1 = IF ATACCT-R-OUT-UNASKED ELSE ATACCT-R-OUT-REFUSED THEN
        R> _AC-REVOKE-END EXIT
    THEN
    R@ _AC-SERVICE-FREE? 0= IF R> DROP EXIT THEN
    R@ _AC-POST-FRESH
    R@ _AC-REVOKE-INPUT
    R@ _AC.WORK _ACB-WORK-SIZE 0 FILL
    R@ _AC.RINPUT R@ _AC.WORK AT-OAUTH-REVOKE-BUILD
    DUP R@ ATACC.DETAIL !
    IF ATACCT-R-OUT-UNASKED R> _AC-REVOKE-END EXIT THEN
    _ACS-REVOKE R@ ATACC.STEP !
    R@ ATACC.REVOKE-UNTIL @ _ACS-UNTIL !
    R@ ['] _AC-POST-XSTART ['] _AC-POST-XPOLL ['] _AC-POST-XCANCEL
    ['] _AC-POST-XWIPE R@ _AC-SUBMIT
    0= IF ATACCT-R-OUT-UNASKED R@ _AC-REVOKE-END THEN
    R> DROP ;

\ The request has ended.  A first nonce challenge leaves the sole retry,
\ under the server's new nonce, to the next tick; any other end is the
\ outcome.
: _AC-REVOKE-DONE  ( account -- )
    >R
    R@ _AC.OP XIOO.STATE @ XIO-STATE-SUCCEEDED = IF
        R@ _AC.POST R@ _AC.PROFILE R@ _AC.NONCE AT-OAUTH-REVOKE-ACCEPT
    ELSE
        AT-OAUTH-REVOKE-O-UNANSWERED
    THEN
    R@ _AC-OP-END
    CASE
        AT-OAUTH-REVOKE-O-REVOKED OF ATACCT-R-OUT-REVOKED ENDOF
        AT-OAUTH-REVOKE-O-CHALLENGE OF
            R@ ATACC.REVOKE @ 1 = IF
                2 R@ ATACC.REVOKE !  0 R@ ATACC.STEP !  R> DROP EXIT
            THEN
            ATACCT-R-OUT-REFUSED
        ENDOF
        AT-OAUTH-REVOKE-O-REFUSED OF ATACCT-R-OUT-REFUSED ENDOF
        >R ATACCT-R-OUT-UNANSWERED R>
    ENDCASE
    R> _AC-REVOKE-END ;

\ One step of signing out per tick, since each seals or revokes a vault
\ record or asks the server: remove the account's record, so that a
\ restart finds no session; open a session not yet opened; ask its
\ server to revoke it, when the person signed out; wipe the session's
\ sealed tokens, then revoke the DPoP key so a token still bound to it
\ cannot be used again, then give the block back.
: _AC-SIGN-OUT-NEXT  ( account -- )
    >R
    \ The exchanges lent the session let it go before it is wiped.
    R@ _AC-LENDS-RELEASE 0= IF R> DROP EXIT THEN
    R@ ATACC.SAVED @ IF
        R@ _AC-RECORD-REMOVE  0 R> ATACC.SAVED ! EXIT
    THEN
    R@ ATACC.OPEN @ IF R> _AC-OPEN-OUT EXIT THEN
    R@ ATACC.REVOKE @ IF R> _AC-REVOKE-SEND EXIT THEN
    R@ ATACC.VAULT-OPEN @ IF
        R@ ATACC.SESSION-GEN @ ?DUP IF
            R@ _AC.SESSION O2SESSION-LOGOUT 2DROP
            0 R@ ATACC.SESSION-GEN ! R> DROP EXIT
        THEN
        R@ ATACC.KEY-GEN @ ?DUP IF
            R@ _AC.KEY-RID SWAP R@ _AC.VAULT CVAULT-REVOKE 2DROP
            0 R@ ATACC.KEY-GEN ! R> DROP EXIT
        THEN
    THEN
    0 R@ ATACC.SESSION-GEN ! 0 R@ ATACC.KEY-GEN !
    R@ _AC-BLOCK-DROP
    ATACCT-SIGNED-OUT R> ATACC.PHASE ! ;

\ =====================================================================
\  The public words
\ =====================================================================

\ Advance the account: finish the step whose operation has ended, or
\ start what the phase needs next when the I/O service is free.  NOW is
\ the caller's calendar time in milliseconds.
: ATACCT-TICK  ( now-ms account -- changed? )
    DUP ATACCT-VALID? 0= IF 2DROP 0 EXIT THEN
    DUP _ACT-A ! TUCK ATACC.NOW !
    DUP ATACC.RUNNING @ IF
        DUP _AC.OP XIOO.STATE @ XIO-STATE-ACTIVE = IF DROP 0 EXIT THEN
        DUP _AC.OP XIO-CLEANUP-PENDING? IF DROP 0 EXIT THEN
        DUP ATACC.STEP @ CASE
            _ACS-GET OF _AC-GET-DONE ENDOF
            _ACS-PAR OF _AC-PAR-DONE ENDOF
            _ACS-TOKEN OF _AC-TOKEN-DONE ENDOF
            _ACS-SESSION OF _AC-SESSION-DONE ENDOF
            _ACS-DNS OF _AC-DNS-DONE ENDOF
            _ACS-REVOKE OF _AC-REVOKE-DONE ENDOF
            NIP
        ENDCASE
        -1 EXIT
    THEN
    DUP ATACC.PHASE @ ATACCT-SIGNING-OUT = IF _AC-SIGN-OUT-NEXT -1 EXIT THEN
    DUP ATACC.PHASE @ ATACCT-OPENING = IF _AC-OPEN-TICK EXIT THEN
    DUP ATACC.PHASE @ ATACCT-SIGNED-IN = OVER ATACC.SAVED @ 2 = AND IF
        _AC-RECORD-SAVE -1 EXIT
    THEN
    DUP ATACC.STEP @ IF DROP 0 EXIT THEN
    DUP _AC-SERVICE-FREE? 0= IF DROP 0 EXIT THEN
    DUP ATACC.PHASE @ CASE
        ATACCT-FINDING OF _AC-ID-NEXT -1 ENDOF
        ATACCT-ASKING OF _AC-ASK -1 ENDOF
        ATACCT-FINISHING OF _AC-FINISH-NEXT -1 ENDOF
        ATACCT-CHECKING OF _AC-CHECK-NEXT -1 ENDOF
        >R DROP 0 R>
    ENDCASE ;

\ Begin signing in as IDENTIFIER: a handle, with or without its "@", or a
\ DID.  The first step starts at the next tick.
: ATACCT-BEGIN  ( identifier-a identifier-u now-ms account -- status )
    DUP ATACCT-VALID? 0= IF 2DROP 2DROP ATACCT-S-INVALID EXIT THEN
    DUP ATACC.PHASE @ ATACCT-SIGNED-OUT <> IF
        2DROP 2DROP ATACCT-S-BUSY EXIT
    THEN
    DUP _AC-BOUND? 0= IF 2DROP 2DROP ATACCT-S-OFFLINE EXIT THEN
    DUP _ACT-A ! ATACC.NOW !
    _AC-TRIM S" @" _AC-STRIP DROP
    DUP 0= IF 2DROP ATACCT-S-INVALID EXIT THEN
    _ACT-A @ _AC-BLOCK-TAKE 0= IF 2DROP ATACCT-S-NOMEM EXIT THEN
    _ACT-A @ >R
    0 R@ ATACC.REASON ! 0 R@ ATACC.STEP ! 0 R@ ATACC.ATTEMPT !
    0 R@ ATACC.NONCE-U ! 0 R@ ATACC.LINK-U ! 0 R@ ATACC.AFTER !
    0 R@ ATACC.SESSION-GEN ! 0 R@ ATACC.KEY-GEN ! 0 R@ ATACC.DID-U !
    \ The identifier as typed, a handle's letters in lower case, held in
    \ the DID's part until the resolver has taken it.
    R@ _AC.DID _ACB-DID-CAP R@ ATACC.DID-U _AC-COPY 0= IF
        R@ _AC-BLOCK-DROP R> DROP ATACCT-S-INVALID EXIT
    THEN
    R@ _AC.DID R@ ATACC.DID-U @ S" did:" _AC-STRIP NIP NIP
    DUP 0= IF R@ _AC.DID R@ ATACC.DID-U @ _AC-LOWER THEN
    R@ _AC.PROFILE AT-OAUTH-PROFILE-INIT DROP
    R@ _AC.IDRESULT ATID-RESULT-INIT DROP
    R@ _AC.IDRESOLVER ATID-RESOLVER-CLEAR DROP
    R@ _AC.DID R@ ATACC.DID-U @ ROT IF
        R@ _AC.IDRESULT R@ _AC.IDRESOLVER ATID-BEGIN-DID
    ELSE
        R@ _AC.IDRESULT R@ _AC.IDRESOLVER ATID-BEGIN-HANDLE
    THEN
    R@ _AC.DID R@ ATACC.DID-U @ 0 FILL 0 R@ ATACC.DID-U !
    ATID-S-OK <> IF R@ _AC-BLOCK-DROP R> DROP ATACCT-S-INVALID EXIT THEN
    ATACCT-FINDING R> ATACC.PHASE !
    ATACCT-S-OK ;

\ Check a signed-in account: renew its access token when it has lapsed,
\ then ask getSession.  After the session's two weeks it signs out.  A
\ check asked while a saved session opens follows the opening, and one
\ that a vault failure stopped tries it again.
: ATACCT-CHECK  ( now-ms account -- status )
    DUP ATACCT-VALID? 0= IF 2DROP ATACCT-S-INVALID EXIT THEN
    DUP _AC-BOUND? 0= IF 2DROP ATACCT-S-OFFLINE EXIT THEN
    TUCK ATACC.NOW !
    DUP ATACC.PHASE @ ATACCT-OPENING = IF
        -1 OVER ATACC.THEN-CHECK !
        DUP ATACC.REASON @ ATACCT-R-STORE = IF
            ATACCT-R-NONE SWAP ATACC.REASON !
        ELSE
            DROP
        THEN
        ATACCT-S-OK EXIT
    THEN
    DUP ATACC.PHASE @ ATACCT-SIGNED-IN <> IF DROP ATACCT-S-BUSY EXIT THEN
    _AC-CHECK-START ATACCT-S-OK ;

\ Sign out, or abandon a sign-in.  Refused while a step runs: cancel
\ first.  With SERVER? true, a session's server is asked to end it before
\ it is wiped here; the caller passes false when no request can go out,
\ and the reason then says the server was not asked.
: ATACCT-SIGN-OUT  ( server? account -- status )
    DUP ATACCT-VALID? 0= IF 2DROP ATACCT-S-INVALID EXIT THEN
    DUP ATACC.RUNNING @ IF 2DROP ATACCT-S-BUSY EXIT THEN
    DUP ATACC.PHASE @ ATACCT-SIGNING-OUT = IF 2DROP ATACCT-S-OK EXIT THEN
    >R
    R@ ATACC.SESSION-GEN @ 0<> R@ ATACC.OPEN @ 0<> OR 0= IF
        DROP ATACCT-R-NONE R> _AC-SIGNED-OUT ATACCT-S-OK EXIT
    THEN
    DUP 0= IF ATACCT-R-OUT-UNASKED ELSE ATACCT-R-NONE THEN R@ _AC-SIGNED-OUT
    IF 1 R@ ATACC.REVOKE ! THEN
    R> DROP ATACCT-S-OK ;

\ Stop the step under way.  True once no operation holds the I/O
\ service; until its cleanup has run the caller asks again.  A sign-in
\ under way is abandoned, a renewal under way signs out, and a check
\ otherwise goes back to signed in.
: ATACCT-CANCEL  ( account -- idle? )
    DUP ATACCT-VALID? 0= IF DROP -1 EXIT THEN
    DUP ATACC.PHASE @ ATACCT-OPENING = IF 0 SWAP ATACC.THEN-CHECK ! -1 EXIT THEN
    DUP ATACC.RUNNING @ IF
        DUP _AC.OP XIOO.STATE @ XIO-STATE-ACTIVE = IF
            DUP ATACC.SERVICE @ OVER _AC.OP XIO-CANCEL DROP
        THEN
        DUP _AC.OP XIOO.STATE @ XIO-STATE-ACTIVE =
        OVER _AC.OP XIO-CLEANUP-PENDING? OR IF DROP 0 EXIT THEN
        DUP ATACC.STEP @ _ACS-SESSION = IF
            DUP _AC.XRPC AT-XRPC-EXCHANGE-UNBIND DROP
        THEN
        DUP _AC-OP-END
        DUP ATACC.STEP @ _ACS-REVOKE = IF ATACCT-R-OUT-UNANSWERED OVER _AC-REVOKE-END THEN
    THEN
    DUP ATACC.PHASE @ DUP ATACCT-SIGNED-IN = OVER ATACCT-SIGNED-OUT = OR
    SWAP ATACCT-SIGNING-OUT = OR IF DROP -1 EXIT THEN
    DUP _AC-REFRESHING? IF ATACCT-R-RENEWAL SWAP _AC-SIGNED-OUT -1 EXIT THEN
    DUP ATACC.AFTER @ 1 = IF
        DUP ATACC.SESSION-GEN @ OVER _AC.SESSION O2SESSION-REFRESH-ABORT
        O2SESSION-S-OK = IF OVER ATACC.SESSION-GEN ! ELSE DROP THEN
    THEN
    ATACCT-R-NONE SWAP _AC-FAIL -1 ;

\ Give the account up: its block is wiped and freed, and the vault and
\ session close.  The caller cancels first.
: ATACCT-FINI  ( account -- status )
    DUP ATACCT-VALID? 0= IF DROP ATACCT-S-INVALID EXIT THEN
    DUP ATACC.RUNNING @ IF DROP ATACCT-S-BUSY EXIT THEN
    DUP _AC-LENDS-RELEASE 0= IF DROP ATACCT-S-BUSY EXIT THEN
    DUP _AC-LENT 8 RTAB-FREE
    DUP _AC-BLOCK-DROP
    ATACCT-SIZE 0 FILL ATACCT-S-OK ;

: ATACCT-PHASE@   ( account -- phase )   ATACC.PHASE @ ;
: ATACCT-REASON@  ( account -- reason )  ATACC.REASON @ ;
: ATACCT-BUSY?    ( account -- flag )    ATACC.RUNNING @ 0<> ;
: ATACCT-SESSION-END@  ( account -- ms ) ATACC.SESSION-END @ ;

\ The browser link while waiting for the answer.
: ATACCT-LINK$  ( account -- a u )
    DUP ATACC.LINK-U @ ?DUP IF >R _AC.LINK R> ELSE DROP 0 0 THEN ;

\ The verified handle, once found; empty when the account has none.
: ATACCT-HANDLE$  ( account -- a u )
    DUP ATACC.PHASE @ ATACCT-FINDING = IF DROP 0 0 EXIT THEN
    DUP ATACC.HANDLE-U @ ?DUP IF >R _AC.HANDLE R> ELSE DROP 0 0 THEN ;

: ATACCT-DID$  ( account -- a u )
    DUP ATACC.DID-U @ ?DUP IF >R _AC.DID R> ELSE DROP 0 0 THEN ;

\ Lend the signed-in session to EXCHANGE, an XRPC exchange another
\ component owns, initialized and idle: it is bound to the account's
\ vault, client configuration, profile and session, and leases its ports
\ through the account's binding.  SIGNED-OUT when there is no session to
\ lend, BUSY while the account is not simply signed in, as while it
\ renews the session; INVALID for an exchange that cannot be bound.
: ATACCT-LEND  ( exchange account -- status )
    DUP ATACCT-VALID? 0= IF 2DROP ATACCT-S-INVALID EXIT THEN
    DUP ATACC.PHASE @ ATACCT-SIGNED-IN <> IF
        DUP ATACC.PHASE @ ATACCT-SIGNED-OUT = IF 2DROP ATACCT-S-SIGNED-OUT EXIT THEN
        2DROP ATACCT-S-BUSY EXIT
    THEN
    DUP ATACC.STEP @ IF 2DROP ATACCT-S-BUSY EXIT THEN
    DUP _AC-BOUND? 0= IF 2DROP ATACCT-S-OFFLINE EXIT THEN
    DUP _AC-LENDS-SWEEP
    2DUP _AC-LENT-INDEX 0< 0= IF 2DROP ATACCT-S-OK EXIT THEN
    DUP _AC-LENT 8 RTAB-RESERVE IF 2DROP ATACCT-S-NOMEM EXIT THEN
    >R
    R@ _AC.VAULT R@ _AC.CONFIG R@ _AC.PROFILE R@ _AC.SESSION 4 PICK
        AT-XRPC-EXCHANGE-BIND IF R> 2DROP ATACCT-S-INVALID EXIT THEN
    R@ ATACC.BIND-CTX @ R@ ATACC.BIND-XT @ R@ ATACC.RELEASE-XT @ 3 PICK
        AT-XRPC-EXCHANGE-PORTS! IF
        AT-XRPC-EXCHANGE-UNBIND DROP R> DROP ATACCT-S-INVALID EXIT
    THEN
    R@ _AC-LENT-N R@ _AC-LENT 8 RTAB-INSERT !
    R> DROP ATACCT-S-OK ;

\ EXCHANGE gives the session back: it is unbound and forgotten.  BUSY
\ while a request still holds it; INVALID for one not lent.
: ATACCT-RETURN  ( exchange account -- status )
    DUP ATACCT-VALID? 0= IF 2DROP ATACCT-S-INVALID EXIT THEN
    2DUP _AC-LENT-INDEX DUP 0< IF DROP 2DROP ATACCT-S-INVALID EXIT THEN
    ROT _AC-LEND-LET-GO? 0= IF 2DROP ATACCT-S-BUSY EXIT THEN
    SWAP _AC-LENT 8 RTAB-DELETE ATACCT-S-OK ;

