\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  resolve-handle.f - The DID a handle names, asked of the account's PDS
\ =====================================================================
\  One caller-owned owner asks the PDS that one bound authenticated XRPC
\  exchange addresses for com.atproto.identity.resolveHandle: GET
\  /xrpc/com.atproto.identity.resolveHandle?handle=<handle>, the handle
\  in lower case (handle.f).  The PDS answers 200 with {"did": ...},
\  which the owner checks against the DID syntax (did.f) and keeps, or
\  400 when the handle names no account.  The request reaches only the
\  signed-in person's own server, never the domain a handle names.
\
\  The exchange, its arenas and the XIO operation are the caller's, and
\  the exchange stays bound between lookups: XIO-WIPE leaves it ready for
\  the next PREPARE.  The owner holds the request's target and the DID it
\  read, until the next PREPARE or the wipe.  RESULT@ answers what the
\  lookup found: RESOLVED with the DID; UNKNOWN when the PDS says the
\  handle names no account; FAILED when the exchange or its answer
\  failed, or the lookup was cancelled.
\
\  Public API:
\    AT-RESOLVE-HANDLE-SIZE  AT-RESOLVE-HANDLE-ANSWER-MAX
\    AT-RESOLVE-HANDLE-INIT        ( exchange owner -- status )
\    AT-RESOLVE-HANDLE-PREPARE     ( iat handle-a handle-u owner -- status )
\    AT-RESOLVE-HANDLE-XIO-START   ( operation owner -- step-status )
\    AT-RESOLVE-HANDLE-XIO-POLL    ( operation owner -- step-status )
\    AT-RESOLVE-HANDLE-XIO-CANCEL  ( operation owner -- )
\    AT-RESOLVE-HANDLE-XIO-WIPE    ( operation owner -- )
\    AT-RESOLVE-HANDLE-RESULT@     ( owner -- did-a did-u outcome )
\ =====================================================================

PROVIDED akashic-at-resolve-handle

REQUIRE ../utils/json.f
REQUIRE ../net/http-target.f
REQUIRE ../net/external-io.f
REQUIRE xrpc-exchange.f
REQUIRE handle.f
REQUIRE did.f

0 CONSTANT AT-RESOLVE-HANDLE-S-OK
1 CONSTANT AT-RESOLVE-HANDLE-S-INVALID
2 CONSTANT AT-RESOLVE-HANDLE-S-STATE
3 CONSTANT AT-RESOLVE-HANDLE-S-HANDLE
4 CONSTANT AT-RESOLVE-HANDLE-S-TARGET
5 CONSTANT AT-RESOLVE-HANDLE-S-XRPC

\ What a lookup found.
0 CONSTANT AT-RESOLVE-HANDLE-PENDING
1 CONSTANT AT-RESOLVE-HANDLE-RESOLVED
2 CONSTANT AT-RESOLVE-HANDLE-UNKNOWN    \ the PDS says it names no account
3 CONSTANT AT-RESOLVE-HANDLE-FAILED     \ no answer, or one not understood

-4791 CONSTANT AT-RESOLVE-HANDLE-XERR-STATE
-4792 CONSTANT AT-RESOLVE-HANDLE-XERR-XRPC
-4793 CONSTANT AT-RESOLVE-HANDLE-XERR-ANSWER

0x314C444853525441 CONSTANT _ATRH-MAGIC-VALUE   \ "ATRSHDL1"

0 CONSTANT _ATRH-IDLE
1 CONSTANT _ATRH-PREPARED
2 CONSTANT _ATRH-ACTIVE
3 CONSTANT _ATRH-DONE

: _ATRH-PATH$  ( -- a u ) S" /xrpc/com.atproto.identity.resolveHandle?handle=" ;
\ The largest answer the owner reads, which sizes the exchange's body
\ arena: the DID, escaped at most six bytes a byte, with room for the
\ object around it.  A longer answer is not one.
DID-LENGTH-MAX 6 * 256 + CONSTANT AT-RESOLVE-HANDLE-ANSWER-MAX

 0 CONSTANT _ATRH-MAGIC
 8 CONSTANT _ATRH-STATE
16 CONSTANT _ATRH-EXCHANGE
24 CONSTANT _ATRH-OUTCOME
32 CONSTANT _ATRH-DID-U
40 CONSTANT _ATRH-URI-U
48 CONSTANT _ATRH-TARGET
_ATRH-TARGET HTARGET-SIZE + 7 + -8 AND CONSTANT _ATRH-URI
_ATRH-URI HTARGET-URI-CAPACITY + 7 + -8 AND CONSTANT _ATRH-DID
_ATRH-DID DID-LENGTH-MAX + 7 + -8 AND CONSTANT AT-RESOLVE-HANDLE-SIZE

: _ATRH.STATE     ( owner -- a ) _ATRH-STATE + ;
: _ATRH.EXCHANGE  ( owner -- a ) _ATRH-EXCHANGE + ;
: _ATRH.OUTCOME   ( owner -- a ) _ATRH-OUTCOME + ;
: _ATRH.DID-U     ( owner -- a ) _ATRH-DID-U + ;
: _ATRH.URI-U     ( owner -- a ) _ATRH-URI-U + ;
: _ATRH.TARGET    ( owner -- target ) _ATRH-TARGET + ;
: _ATRH.URI       ( owner -- a ) _ATRH-URI + ;
: _ATRH.DID       ( owner -- a ) _ATRH-DID + ;

: _ATRH-VALID?  ( owner -- flag )
    DUP 0= IF EXIT THEN
    DUP 7 AND IF DROP 0 EXIT THEN
    _ATRH-MAGIC + @ _ATRH-MAGIC-VALUE = ;

: AT-RESOLVE-HANDLE-INIT  ( exchange owner -- status )
    DUP 0= OVER 7 AND OR IF 2DROP AT-RESOLVE-HANDLE-S-INVALID EXIT THEN
    OVER AT-XRPC-EXCHANGE-VALID? 0= IF 2DROP AT-RESOLVE-HANDLE-S-INVALID EXIT THEN
    DUP AT-RESOLVE-HANDLE-SIZE 0 FILL
    TUCK _ATRH.EXCHANGE !
    _ATRH-IDLE OVER _ATRH.STATE !
    _ATRH-MAGIC-VALUE SWAP _ATRH-MAGIC + !
    AT-RESOLVE-HANDLE-S-OK ;

VARIABLE _ATRP-O

\ The target: the PDS's origin, the method's path and the handle, lower
\ case, at the owner's URI.
: _ATRH-URI!  ( handle-a handle-u -- status )
    _ATRP-O @ _ATRH.EXCHANGE @ AT-XRPC-EXCHANGE-RESOURCE@ IF
        2DROP 2DROP AT-RESOLVE-HANDLE-S-TARGET EXIT
    THEN                                     ( ha hu oa ou )
    DUP _ATRH-PATH$ NIP + 3 PICK + HTARGET-URI-CAPACITY > IF
        2DROP 2DROP AT-RESOLVE-HANDLE-S-TARGET EXIT
    THEN
    DUP >R _ATRP-O @ _ATRH.URI SWAP MOVE R>
    _ATRH-PATH$ 2 PICK _ATRP-O @ _ATRH.URI + SWAP MOVE
    _ATRH-PATH$ NIP +                        ( ha hu at )
    DUP >R _ATRP-O @ _ATRH.URI + HTARGET-URI-CAPACITY R@ -
        AT-HANDLE-NORMALIZE
    IF R> 2DROP AT-RESOLVE-HANDLE-S-HANDLE EXIT THEN
    R> + _ATRP-O @ _ATRH.URI-U !
    _ATRP-O @ _ATRH.URI _ATRP-O @ _ATRH.URI-U @ _ATRP-O @ _ATRH.TARGET
        HTARGET-PARSE HTARGET-S-OK <> IF AT-RESOLVE-HANDLE-S-TARGET EXIT THEN
    AT-RESOLVE-HANDLE-S-OK ;

\ AT-RESOLVE-HANDLE-PREPARE ( iat handle-a handle-u owner -- status )
\   Prepares the lookup of HANDLE, its proof stamped IAT, seconds.
: AT-RESOLVE-HANDLE-PREPARE  ( iat handle-a handle-u owner -- status )
    DUP _ATRH-VALID? 0= IF 2DROP 2DROP AT-RESOLVE-HANDLE-S-INVALID EXIT THEN
    DUP _ATRH.STATE @ _ATRH-IDLE <> IF 2DROP 2DROP AT-RESOLVE-HANDLE-S-STATE EXIT THEN
    _ATRP-O !
    2DUP AT-HANDLE-VALIDATE IF 2DROP DROP AT-RESOLVE-HANDLE-S-HANDLE EXIT THEN
    0 _ATRP-O @ _ATRH.DID-U !
    AT-RESOLVE-HANDLE-PENDING _ATRP-O @ _ATRH.OUTCOME !
    _ATRH-URI! ?DUP IF NIP EXIT THEN
    AT-XRPC-METHOD-GET _ATRP-O @ _ATRH.TARGET 0 0 0 0
        _ATRP-O @ _ATRH.EXCHANGE @ AT-XRPC-EXCHANGE-PREPARE
    IF AT-RESOLVE-HANDLE-S-XRPC EXIT THEN
    _ATRH-PREPARED _ATRP-O @ _ATRH.STATE !
    AT-RESOLVE-HANDLE-S-OK ;

\ The lookup ends with OUTCOME.
: _ATRH-END  ( outcome owner -- )
    TUCK _ATRH.OUTCOME ! _ATRH-DONE SWAP _ATRH.STATE ! ;

: _ATRH-FAIL  ( xerr operation owner -- step-status )
    AT-RESOLVE-HANDLE-FAILED SWAP _ATRH-END
    XIOO.ERROR ! XIO-STEP-FAILED ;

: AT-RESOLVE-HANDLE-XIO-START  ( operation owner -- step-status )
    DUP _ATRH-VALID? 0= IF
        DROP AT-RESOLVE-HANDLE-XERR-STATE SWAP XIOO.ERROR ! XIO-STEP-FAILED EXIT
    THEN
    DUP _ATRH.STATE @ _ATRH-PREPARED <> IF
        AT-RESOLVE-HANDLE-XERR-STATE ROT ROT _ATRH-FAIL EXIT
    THEN
    2DUP _ATRH.EXCHANGE @ AT-XRPC-EXCHANGE-XIO-START
    XIO-STEP-PENDING <> IF AT-RESOLVE-HANDLE-XERR-XRPC ROT ROT _ATRH-FAIL EXIT THEN
    _ATRH-ACTIVE SWAP _ATRH.STATE ! DROP XIO-STEP-PENDING ;

VARIABLE _ATRA-O

\ The answer's DID, kept at the owner's DID: true when it is one.
: _ATRH-ANSWER  ( body-a body-u -- flag )
    DUP AT-RESOLVE-HANDLE-ANSWER-MAX > IF 2DROP 0 EXIT THEN
    2DUP DUP 1+ JSON-VALID-LIMIT? 0= IF 2DROP 0 EXIT THEN
    S" did" JSON-FIELD IF 2DROP DROP 0 EXIT THEN
    0= IF 2DROP 0 EXIT THEN
    2DUP JSON-STRING? 0= IF 2DROP 0 EXIT THEN
    JSON-GET-STRING
    _ATRA-O @ _ATRH.DID DID-LENGTH-MAX JSON-UNESCAPE-CHECKED IF DROP 0 EXIT THEN
    DUP _ATRA-O @ _ATRH.DID-U !
    _ATRA-O @ _ATRH.DID SWAP DID-VALIDATE DID-S-OK = ;

: AT-RESOLVE-HANDLE-XIO-POLL  ( operation owner -- step-status )
    DUP _ATRH-VALID? 0= IF
        DROP AT-RESOLVE-HANDLE-XERR-STATE SWAP XIOO.ERROR ! XIO-STEP-FAILED EXIT
    THEN
    DUP _ATRH.STATE @ _ATRH-ACTIVE <> IF
        AT-RESOLVE-HANDLE-XERR-STATE ROT ROT _ATRH-FAIL EXIT
    THEN
    2DUP _ATRH.EXCHANGE @ AT-XRPC-EXCHANGE-XIO-POLL
    DUP XIO-STEP-PENDING = IF DROP 2DROP XIO-STEP-PENDING EXIT THEN
    XIO-STEP-SUCCEEDED <> IF
        \ 400 names no account; anything else is no answer.
        DUP _ATRH.EXCHANGE @ AT-XRPC-EXCHANGE-HTTP-CODE@ 0= SWAP 400 = AND IF
            AT-RESOLVE-HANDLE-UNKNOWN SWAP _ATRH-END
            0 SWAP XIOO.ERROR ! XIO-STEP-SUCCEEDED EXIT
        THEN
        AT-RESOLVE-HANDLE-XERR-XRPC ROT ROT _ATRH-FAIL EXIT
    THEN
    DUP _ATRA-O !
    DUP _ATRH.EXCHANGE @ AT-XRPC-EXCHANGE-BODY@ IF
        2DROP AT-RESOLVE-HANDLE-XERR-ANSWER ROT ROT _ATRH-FAIL EXIT
    THEN
    _ATRH-ANSWER 0= IF
        0 OVER _ATRH.DID-U !
        AT-RESOLVE-HANDLE-XERR-ANSWER ROT ROT _ATRH-FAIL EXIT
    THEN
    AT-RESOLVE-HANDLE-RESOLVED OVER _ATRH-END
    SWAP XIOO.RESULT ! XIO-STEP-SUCCEEDED ;

: AT-RESOLVE-HANDLE-XIO-CANCEL  ( operation owner -- )
    DUP _ATRH-VALID? 0= IF 2DROP EXIT THEN
    DUP _ATRH.STATE @ DUP _ATRH-PREPARED = SWAP _ATRH-ACTIVE = OR IF
        AT-RESOLVE-HANDLE-FAILED OVER _ATRH-END
    THEN
    _ATRH.EXCHANGE @ ['] AT-XRPC-EXCHANGE-XIO-CANCEL CATCH
    IF 2DROP THEN ;

: AT-RESOLVE-HANDLE-XIO-WIPE  ( operation owner -- )
    DUP _ATRH-VALID? 0= IF 2DROP EXIT THEN
    >R
    R@ _ATRH.EXCHANGE @ ['] AT-XRPC-EXCHANGE-XIO-WIPE CATCH
    IF 2DROP THEN
    R@ _ATRH.TARGET HTARGET-INIT
    R@ _ATRH.URI HTARGET-URI-CAPACITY 0 FILL 0 R@ _ATRH.URI-U !
    R@ _ATRH.DID DID-LENGTH-MAX 0 FILL 0 R@ _ATRH.DID-U !
    _ATRH-IDLE R> _ATRH.STATE ! ;

\ AT-RESOLVE-HANDLE-RESULT@ ( owner -- did-a did-u outcome )
\   What the lookup found, its DID while RESOLVED.
: AT-RESOLVE-HANDLE-RESULT@  ( owner -- did-a did-u outcome )
    DUP _ATRH-VALID? 0= IF DROP 0 0 AT-RESOLVE-HANDLE-FAILED EXIT THEN
    DUP _ATRH.OUTCOME @ AT-RESOLVE-HANDLE-RESOLVED = IF
        DUP _ATRH.DID OVER _ATRH.DID-U @ ROT _ATRH.OUTCOME @ EXIT
    THEN
    0 0 ROT _ATRH.OUTCOME @ ;
