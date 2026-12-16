\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  session.f - Durable provider-neutral OAuth 2 session ownership
\ =====================================================================
\  One caller-owned object binds an immutable OAuth client/profile identity
\  and issuer to one RID-addressed credential-vault record.  Access and
\  optional identity tokens are hydrated into the embedded token owner.
\  Refresh credentials remain only in the sealed record and the operation
\  buffer used by the durable refresh protocol.
\
\  Refresh use has three durable phases:
\    ACTIVE -> REFRESH-CLAIMED -> REFRESH-EXPOSED -> ACTIVE
\  CLAIMED may be aborted before exposure.  EXPOSED cannot return to ACTIVE
\  with the old credential: only committing a replacement grant,
\  reauthorizing, or revoking resolves it.  Every transition is persisted
\  before it is published in memory or exposed to an external callback.
\
\  This module owns no provider discovery, browser, HTTP, DPoP algorithm,
\  DPoP key, nonce, clock, AT Protocol, Streams, UI, or root key.
\ =====================================================================

PROVIDED akashic-oauth2-session

REQUIRE ../credential-vault.f
REQUIRE token-set.f
REQUIRE ../../runtime/identity.f
REQUIRE ../../utils/memory-span.f
REQUIRE ../../utils/caller-span.f
REQUIRE ../../concurrency/guard.f

\ =====================================================================
\  Public status, phase, flag, and capacity vocabulary
\ =====================================================================

0  CONSTANT O2SESSION-S-OK
1  CONSTANT O2SESSION-S-INVALID
2  CONSTANT O2SESSION-S-CAPACITY
3  CONSTANT O2SESSION-S-ABSENT
4  CONSTANT O2SESSION-S-REVOKED
5  CONSTANT O2SESSION-S-CONFLICT
6  CONSTANT O2SESSION-S-STATE
7  CONSTANT O2SESSION-S-BUSY
8  CONSTANT O2SESSION-S-CALLBACK
9  CONSTANT O2SESSION-S-LOCKED
10 CONSTANT O2SESSION-S-ENTROPY
11 CONSTANT O2SESSION-S-CRYPTO
12 CONSTANT O2SESSION-S-AUTH
13 CONSTANT O2SESSION-S-CORRUPT
14 CONSTANT O2SESSION-S-UNSUPPORTED
15 CONSTANT O2SESSION-S-IO
16 CONSTANT O2SESSION-S-RECOVERY
17 CONSTANT O2SESSION-S-ROLLBACK
18 CONSTANT O2SESSION-S-RANGE
19 CONSTANT O2SESSION-S-PROTECTED
20 CONSTANT O2SESSION-S-PLATFORM
21 CONSTANT O2SESSION-S-INTERNAL
22 CONSTANT O2SESSION-S-FORMAT
23 CONSTANT O2SESSION-S-CACHE

: O2SESSION-STATUS-VALID?  ( status -- flag )
    DUP O2SESSION-S-OK >= SWAP O2SESSION-S-CACHE <= AND ;

0 CONSTANT O2SESSION-PHASE-EMPTY
1 CONSTANT O2SESSION-PHASE-ACTIVE
2 CONSTANT O2SESSION-PHASE-REFRESH-CLAIMED
3 CONSTANT O2SESSION-PHASE-REFRESH-EXPOSED

1 CONSTANT O2SESSION-GRANT-F-REFRESH
2 CONSTANT O2SESSION-GRANT-F-SCOPE
4 CONSTANT O2SESSION-GRANT-F-ID
8 CONSTANT O2SESSION-GRANT-F-EXPIRY
15 CONSTANT _O2S-GRANT-F-KNOWN

\ No value has a fixed capacity.  The session keeps each one in a buffer
\ of its own length, and the sealed record packs them, so the vault's
\ secret capacity, which its caller chose, bounds the whole record.

\ The credential kind is authenticated by credential-vault.f and is never
\ caller-selected.  ASCII "O2SESS01".
0x4F32534553533031 CONSTANT O2SESSION-CREDENTIAL-KIND

\ =====================================================================
\  Caller-owned configuration and grant descriptors
\ =====================================================================

 0 CONSTANT _O2SC-VAULT
 8 CONSTANT _O2SC-RID
16 CONSTANT _O2SC-BINDING-A
24 CONSTANT _O2SC-BINDING-U
32 CONSTANT _O2SC-ISSUER-A
40 CONSTANT _O2SC-ISSUER-U
48 CONSTANT O2SESSION-CONFIG-SIZE

: O2SESSION-C.VAULT      ( config -- field ) _O2SC-VAULT + ;
: O2SESSION-C.RID        ( config -- field ) _O2SC-RID + ;
: O2SESSION-C.BINDING-A  ( config -- field ) _O2SC-BINDING-A + ;
: O2SESSION-C.BINDING-U  ( config -- field ) _O2SC-BINDING-U + ;
: O2SESSION-C.ISSUER-A   ( config -- field ) _O2SC-ISSUER-A + ;
: O2SESSION-C.ISSUER-U   ( config -- field ) _O2SC-ISSUER-U + ;

 0 CONSTANT _O2SG-ACCESS-A
 8 CONSTANT _O2SG-ACCESS-U
16 CONSTANT _O2SG-TYPE-A
24 CONSTANT _O2SG-TYPE-U
32 CONSTANT _O2SG-REFRESH-A
40 CONSTANT _O2SG-REFRESH-U
48 CONSTANT _O2SG-SCOPE-A
56 CONSTANT _O2SG-SCOPE-U
64 CONSTANT _O2SG-ID-A
72 CONSTANT _O2SG-ID-U
80 CONSTANT _O2SG-EXPIRES
88 CONSTANT _O2SG-FLAGS
96 CONSTANT O2SESSION-GRANT-SIZE

: O2SESSION-G.ACCESS-A    ( grant -- field ) _O2SG-ACCESS-A + ;
: O2SESSION-G.ACCESS-U    ( grant -- field ) _O2SG-ACCESS-U + ;
: O2SESSION-G.TOKEN-TYPE-A
  ( grant -- field ) _O2SG-TYPE-A + ;
: O2SESSION-G.TOKEN-TYPE-U
  ( grant -- field ) _O2SG-TYPE-U + ;
: O2SESSION-G.REFRESH-A   ( grant -- field ) _O2SG-REFRESH-A + ;
: O2SESSION-G.REFRESH-U   ( grant -- field ) _O2SG-REFRESH-U + ;
: O2SESSION-G.SCOPE-A     ( grant -- field ) _O2SG-SCOPE-A + ;
: O2SESSION-G.SCOPE-U     ( grant -- field ) _O2SG-SCOPE-U + ;
: O2SESSION-G.ID-A        ( grant -- field ) _O2SG-ID-A + ;
: O2SESSION-G.ID-U        ( grant -- field ) _O2SG-ID-U + ;
: O2SESSION-G.EXPIRES-AT-MS
  ( grant -- field ) _O2SG-EXPIRES + ;
: O2SESSION-G.FLAGS       ( grant -- field ) _O2SG-FLAGS + ;

\ =====================================================================
\  Canonical durable record
\ =====================================================================

0x414B4F3253455331 CONSTANT _O2SR-MAGIC  \ "AKO2SES1"
2 CONSTANT _O2SR-VERSION
128 CONSTANT O2SESSION-RECORD-HEADER-SIZE

  0 CONSTANT _O2SR-H-MAGIC
  8 CONSTANT _O2SR-H-VERSION
 16 CONSTANT _O2SR-H-HEADER-U
 24 CONSTANT _O2SR-H-TOTAL-U
 32 CONSTANT _O2SR-H-PHASE
 40 CONSTANT _O2SR-H-FLAGS
 48 CONSTANT _O2SR-H-BINDING-U
 56 CONSTANT _O2SR-H-ISSUER-U
 64 CONSTANT _O2SR-H-TYPE-U
 72 CONSTANT _O2SR-H-SCOPE-U
 80 CONSTANT _O2SR-H-ACCESS-U
 88 CONSTANT _O2SR-H-REFRESH-U
 96 CONSTANT _O2SR-H-ID-U
104 CONSTANT _O2SR-H-EXPIRES
112 CONSTANT _O2SR-H-RESERVED0
120 CONSTANT _O2SR-H-RESERVED1

\ The header is followed by the binding, issuer, token type, scope,
\ access token, refresh token and ID token, packed in that order, each
\ exactly as long as the header says, so the record ends at its total.

\ =====================================================================
\  Caller-owned session object
\ =====================================================================

0x4F3253455353494F CONSTANT _O2S-MAGIC-VALUE  \ "O2SESSIO"

1  CONSTANT _O2S-F-CONFIGURED
2  CONSTANT _O2S-F-BUSY
4  CONSTANT _O2S-F-VAULT-BLOCKED
8  CONSTANT _O2S-F-REVOKED
16 CONSTANT _O2S-F-CACHE-ERROR
31 CONSTANT _O2S-F-KNOWN

  0 CONSTANT _O2S-MAGIC
  8 CONSTANT _O2S-FLAGS
 16 CONSTANT _O2S-LAST-STATUS
 24 CONSTANT _O2S-VAULT
 32 CONSTANT _O2S-GENERATION
 40 CONSTANT _O2S-PHASE
 48 CONSTANT _O2S-RECORD-FLAGS
 56 CONSTANT _O2S-EXPIRES
 64 CONSTANT _O2S-BINDING-U
 72 CONSTANT _O2S-ISSUER-U
 80 CONSTANT _O2S-TYPE-U
 88 CONSTANT _O2S-SCOPE-U
 96 CONSTANT _O2S-CALLBACK-XT
104 CONSTANT _O2S-CALLBACK-CONTEXT
112 CONSTANT _O2S-CALLBACK-RESULT
120 CONSTANT _O2S-CALLBACK-STATUS
128 CONSTANT _O2S-OP-GRANT
136 CONSTANT _O2S-OP-EXPECTED
144 CONSTANT _O2S-OP-GENERATION
152 CONSTANT _O2S-OP-KIND
160 CONSTANT _O2S-OP-RESULT
168 CONSTANT _O2S-OP-STATUS
176 CONSTANT _O2S-RESERVED0
184 CONSTANT _O2S-RESERVED1
192 CONSTANT _O2S-GUARD
224 CONSTANT _O2S-HEADER-SIZE

\ The binding, issuer, published token type and scope live in buffers of
\ their own length, their lengths in the header above.  The record buffer
\ holds the sealed record an operation loaded or adopted, the new buffer
\ the record being built; both are as long as their records.
_O2S-HEADER-SIZE CONSTANT _O2S-RID
_O2S-RID RID-SIZE + CONSTANT _O2S-BINDING-A
_O2S-BINDING-A 8 + CONSTANT _O2S-ISSUER-A
_O2S-ISSUER-A 8 + CONSTANT _O2S-TYPE-A
_O2S-TYPE-A 8 + CONSTANT _O2S-SCOPE-A
_O2S-SCOPE-A 8 + CONSTANT _O2S-RECORD-A
_O2S-RECORD-A 8 + CONSTANT _O2S-RECORD-U
_O2S-RECORD-U 8 + CONSTANT _O2S-NEW-A
_O2S-NEW-A 8 + CONSTANT _O2S-NEW-U
_O2S-NEW-U 8 + CONSTANT _O2S-NEW-POS
_O2S-NEW-POS 8 + CONSTANT _O2S-TOKENS
_O2S-TOKENS OAUTH2-TOKEN-SET-SIZE +
    CONSTANT OAUTH2-SESSION-SIZE

: _O2S.MAGIC             ( session -- field ) _O2S-MAGIC + ;
: _O2S.FLAGS             ( session -- field ) _O2S-FLAGS + ;
: _O2S.LAST-STATUS       ( session -- field ) _O2S-LAST-STATUS + ;
: _O2S.VAULT             ( session -- field ) _O2S-VAULT + ;
: _O2S.GENERATION        ( session -- field ) _O2S-GENERATION + ;
: _O2S.PHASE             ( session -- field ) _O2S-PHASE + ;
: _O2S.RECORD-FLAGS      ( session -- field ) _O2S-RECORD-FLAGS + ;
: _O2S.EXPIRES           ( session -- field ) _O2S-EXPIRES + ;
: _O2S.BINDING-U         ( session -- field ) _O2S-BINDING-U + ;
: _O2S.ISSUER-U          ( session -- field ) _O2S-ISSUER-U + ;
: _O2S.TYPE-U            ( session -- field ) _O2S-TYPE-U + ;
: _O2S.SCOPE-U           ( session -- field ) _O2S-SCOPE-U + ;
: _O2S.CALLBACK-XT       ( session -- field ) _O2S-CALLBACK-XT + ;
: _O2S.CALLBACK-CONTEXT  ( session -- field )
    _O2S-CALLBACK-CONTEXT + ;
: _O2S.CALLBACK-RESULT   ( session -- field )
    _O2S-CALLBACK-RESULT + ;
: _O2S.CALLBACK-STATUS   ( session -- field )
    _O2S-CALLBACK-STATUS + ;
: _O2S.OP-GRANT          ( session -- field ) _O2S-OP-GRANT + ;
: _O2S.OP-EXPECTED       ( session -- field ) _O2S-OP-EXPECTED + ;
: _O2S.OP-GENERATION     ( session -- field )
    _O2S-OP-GENERATION + ;
: _O2S.OP-KIND           ( session -- field ) _O2S-OP-KIND + ;
: _O2S.OP-RESULT         ( session -- field ) _O2S-OP-RESULT + ;
: _O2S.OP-STATUS         ( session -- field ) _O2S-OP-STATUS + ;
: _O2S.GUARD             ( session -- guard ) _O2S-GUARD + ;

: _O2S.RID               ( session -- address ) _O2S-RID + ;
: _O2S.BINDING           ( session -- address ) _O2S-BINDING-A + @ ;
: _O2S.ISSUER            ( session -- address ) _O2S-ISSUER-A + @ ;
: _O2S.TYPE              ( session -- address ) _O2S-TYPE-A + @ ;
: _O2S.SCOPE             ( session -- address ) _O2S-SCOPE-A + @ ;
: _O2S.RECORD            ( session -- address ) _O2S-RECORD-A + @ ;
: _O2S.RECORD-U          ( session -- field ) _O2S-RECORD-U + ;
: _O2S.TOKENS            ( session -- tokens ) _O2S-TOKENS + ;

\ =====================================================================
\  Buffers of their own length, zeroed before they are freed
\ =====================================================================

\ A buffer of U bytes: OK, CAPACITY when memory cannot hold it, or
\ PLATFORM off core 0, where KDOS allocates.
: _O2S-NEW  ( u -- address status )
    COREID IF DROP 0 O2SESSION-S-PLATFORM EXIT THEN
    ALLOCATE IF DROP 0 O2SESSION-S-CAPACITY ELSE O2SESSION-S-OK THEN ;

\ Zeroes the buffer CELL names over the length at U-CELL, frees it, and
\ leaves both cells empty.
: _O2S-WIPE-BUFFER  ( cell u-cell -- )
    OVER @ ?DUP IF OVER @ 0 FILL THEN
    OVER @ ?DUP IF FREE THEN
    0 SWAP ! 0 SWAP ! ;

\ A copy of SOURCE in a buffer of its own length, named by CELL with its
\ length at U-CELL; an empty source leaves both empty.
: _O2S-COPY-NEW  ( address length cell u-cell -- status )
    >R >R
    DUP 0= IF 2DROP 0 R> ! 0 R> ! O2SESSION-S-OK EXIT THEN
    DUP _O2S-NEW ?DUP IF >R 2DROP DROP R> R> DROP R> DROP EXIT THEN
    DUP R> ! OVER R> ! SWAP MOVE O2SESSION-S-OK ;

: _O2S-WIPE-RECORD  ( session -- )
    DUP _O2S-RECORD-A + SWAP _O2S-RECORD-U + _O2S-WIPE-BUFFER ;

: _O2S-WIPE-NEW  ( session -- )
    DUP _O2S-NEW-A + OVER _O2S-NEW-U + _O2S-WIPE-BUFFER
    0 SWAP _O2S-NEW-POS + ! ;

: _O2S-WIPE-IMMUTABLE  ( session -- )
    DUP _O2S-BINDING-A + OVER _O2S.BINDING-U _O2S-WIPE-BUFFER
    DUP _O2S-ISSUER-A + SWAP _O2S.ISSUER-U _O2S-WIPE-BUFFER ;

: _O2S-WIPE-METADATA  ( session -- )
    DUP _O2S-TYPE-A + OVER _O2S.TYPE-U _O2S-WIPE-BUFFER
    DUP _O2S-SCOPE-A + SWAP _O2S.SCOPE-U _O2S-WIPE-BUFFER ;

\ The new record becomes the record: the one it replaces is zeroed and
\ freed.
: _O2S-ADOPT-NEW  ( session -- )
    DUP _O2S-WIPE-RECORD
    DUP _O2S-NEW-A + @ OVER _O2S-RECORD-A + !
    DUP _O2S-NEW-U + @ OVER _O2S-RECORD-U + !
    0 OVER _O2S-NEW-A + ! 0 OVER _O2S-NEW-U + !
    0 SWAP _O2S-NEW-POS + ! ;

\ =====================================================================
\  Primitive admission and canonical-integer helpers
\ =====================================================================

: _O2S-CALLER>STATUS  ( caller-status -- status )
    DUP CALLER-SPAN-S-OK = IF DROP O2SESSION-S-OK EXIT THEN
    DUP CALLER-SPAN-S-RANGE = IF DROP O2SESSION-S-RANGE EXIT THEN
    DUP CALLER-SPAN-S-PROTECTED = IF
        DROP O2SESSION-S-PROTECTED EXIT
    THEN
    DROP O2SESSION-S-PLATFORM ;

: _O2S-ADMIT-SPAN  ( address length -- status )
    CALLER-SPAN-STATUS _O2S-CALLER>STATUS ;

: _O2S-PHASE-VALID?  ( phase -- flag )
    DUP O2SESSION-PHASE-ACTIVE =
    OVER O2SESSION-PHASE-REFRESH-CLAIMED = OR
    SWAP O2SESSION-PHASE-REFRESH-EXPOSED = OR ;

: _O2S-BE64!  ( nonnegative-u destination -- )
    >R
    DUP 56 RSHIFT 255 AND R@      C!
    DUP 48 RSHIFT 255 AND R@ 1+   C!
    DUP 40 RSHIFT 255 AND R@ 2 +  C!
    DUP 32 RSHIFT 255 AND R@ 3 +  C!
    DUP 24 RSHIFT 255 AND R@ 4 +  C!
    DUP 16 RSHIFT 255 AND R@ 5 +  C!
    DUP  8 RSHIFT 255 AND R@ 6 +  C!
        255 AND R@ 7 + C!
    R> DROP ;

: _O2S-BE64@  ( source -- nonnegative-u )
    >R
    R@     C@ 56 LSHIFT
    R@ 1+  C@ 48 LSHIFT OR
    R@ 2 + C@ 40 LSHIFT OR
    R@ 3 + C@ 32 LSHIFT OR
    R@ 4 + C@ 24 LSHIFT OR
    R@ 5 + C@ 16 LSHIFT OR
    R@ 6 + C@  8 LSHIFT OR
    R> 7 + C@ OR ;

: _O2S-BE64-NONNEGATIVE?  ( source -- flag )
    C@ 0x80 AND 0= ;

\ A buffer and its length agree: present exactly when the length is
\ positive, and no length is negative.
: _O2S-BUFFER-SHAPE?  ( address length -- flag )
    DUP 0< IF 2DROP 0 EXIT THEN
    IF 0<> ELSE 0= THEN ;

: _O2S-FLAG-CONSISTENT?
  ( address length bit flags -- flag )
    AND IF
        NIP 0> EXIT
    THEN
    SWAP 0= SWAP 0= AND ;

\ =====================================================================
\  Descriptor clearing and grant preflight
\ =====================================================================

: O2SESSION-CONFIG-CLEAR  ( config -- status )
    DUP O2SESSION-CONFIG-SIZE _O2S-ADMIT-SPAN
    ?DUP IF NIP EXIT THEN
    O2SESSION-CONFIG-SIZE 0 FILL
    O2SESSION-S-OK ;

: O2SESSION-GRANT-CLEAR  ( grant -- status )
    DUP O2SESSION-GRANT-SIZE _O2S-ADMIT-SPAN
    ?DUP IF NIP EXIT THEN
    O2SESSION-GRANT-SIZE 0 FILL
    O2SESSION-S-OK ;

: _O2S-GRANT-SPAN-STATUS
  ( address length required? grant session -- status )
    >R
    3 PICK 3 PICK _O2S-ADMIT-SPAN ?DUP IF
        >R 2DROP 2DROP R> R> DROP EXIT
    THEN
    1 PICK IF
        2 PICK 0= IF
            2DROP 2DROP R> DROP
            O2SESSION-S-ABSENT EXIT
        THEN
    THEN
    NIP
    2 PICK 2 PICK 2 PICK O2SESSION-GRANT-SIZE
    MSPAN-OVERLAP? IF
        2DROP DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    2 PICK 2 PICK R@ OAUTH2-SESSION-SIZE MSPAN-OVERLAP? IF
        2DROP DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    2DROP DROP R> DROP O2SESSION-S-OK ;

: _O2S-GRANT-STATUS  ( grant session -- status )
    >R
    DUP O2SESSION-GRANT-SIZE _O2S-ADMIT-SPAN
    ?DUP IF NIP R> DROP EXIT THEN
    DUP O2SESSION-GRANT-SIZE
    R@ OAUTH2-SESSION-SIZE MSPAN-OVERLAP? IF
        DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    DUP O2SESSION-G.FLAGS @
    DUP 0< IF
        2DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    DUP _O2S-GRANT-F-KNOWN INVERT AND IF
        2DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    DROP

    DUP O2SESSION-G.ACCESS-A @
    OVER O2SESSION-G.ACCESS-U @
    -1 3 PICK R@
    _O2S-GRANT-SPAN-STATUS ?DUP IF
        >R DROP R> R> DROP EXIT
    THEN

    DUP O2SESSION-G.TOKEN-TYPE-A @
    OVER O2SESSION-G.TOKEN-TYPE-U @
    -1 3 PICK R@
    _O2S-GRANT-SPAN-STATUS ?DUP IF
        >R DROP R> R> DROP EXIT
    THEN

    DUP O2SESSION-G.REFRESH-A @
    OVER O2SESSION-G.REFRESH-U @
    0 3 PICK R@
    _O2S-GRANT-SPAN-STATUS ?DUP IF
        >R DROP R> R> DROP EXIT
    THEN
    DUP O2SESSION-G.REFRESH-A @
    OVER O2SESSION-G.REFRESH-U @
    O2SESSION-GRANT-F-REFRESH
    3 PICK O2SESSION-G.FLAGS @
    _O2S-FLAG-CONSISTENT? 0= IF
        DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN

    DUP O2SESSION-G.SCOPE-A @
    OVER O2SESSION-G.SCOPE-U @
    0 3 PICK R@
    _O2S-GRANT-SPAN-STATUS ?DUP IF
        >R DROP R> R> DROP EXIT
    THEN
    DUP O2SESSION-G.SCOPE-A @
    OVER O2SESSION-G.SCOPE-U @
    O2SESSION-GRANT-F-SCOPE
    3 PICK O2SESSION-G.FLAGS @
    _O2S-FLAG-CONSISTENT? 0= IF
        DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN

    DUP O2SESSION-G.ID-A @
    OVER O2SESSION-G.ID-U @
    0 3 PICK R@
    _O2S-GRANT-SPAN-STATUS ?DUP IF
        >R DROP R> R> DROP EXIT
    THEN
    DUP O2SESSION-G.ID-A @
    OVER O2SESSION-G.ID-U @
    O2SESSION-GRANT-F-ID
    3 PICK O2SESSION-G.FLAGS @
    _O2S-FLAG-CONSISTENT? 0= IF
        DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN

    DUP O2SESSION-G.EXPIRES-AT-MS @
    DUP 0< IF
        2DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    OVER O2SESSION-G.FLAGS @
    O2SESSION-GRANT-F-EXPIRY AND IF
        DROP
    ELSE
        IF
            DROP R> DROP O2SESSION-S-INVALID EXIT
        THEN
    THEN

    DROP R> DROP O2SESSION-S-OK ;

\ =====================================================================
\  Record header, validation, and construction
\ =====================================================================

: _O2S-R-H@  ( offset session -- value )
    _O2S.RECORD + _O2S-BE64@ ;

: _O2S-R-H!  ( value offset session -- )
    _O2S.RECORD + _O2S-BE64! ;

: _O2S-RECORD-NUMERIC-SHAPE?  ( session -- flag )
    >R
    R@ _O2S.RECORD _O2SR-H-MAGIC + _O2S-BE64-NONNEGATIVE?
    R@ _O2S.RECORD _O2SR-H-VERSION + _O2S-BE64-NONNEGATIVE? AND
    R@ _O2S.RECORD _O2SR-H-HEADER-U + _O2S-BE64-NONNEGATIVE? AND
    R@ _O2S.RECORD _O2SR-H-TOTAL-U + _O2S-BE64-NONNEGATIVE? AND
    R@ _O2S.RECORD _O2SR-H-PHASE + _O2S-BE64-NONNEGATIVE? AND
    R@ _O2S.RECORD _O2SR-H-FLAGS + _O2S-BE64-NONNEGATIVE? AND
    R@ _O2S.RECORD _O2SR-H-BINDING-U + _O2S-BE64-NONNEGATIVE? AND
    R@ _O2S.RECORD _O2SR-H-ISSUER-U + _O2S-BE64-NONNEGATIVE? AND
    R@ _O2S.RECORD _O2SR-H-TYPE-U + _O2S-BE64-NONNEGATIVE? AND
    R@ _O2S.RECORD _O2SR-H-SCOPE-U + _O2S-BE64-NONNEGATIVE? AND
    R@ _O2S.RECORD _O2SR-H-ACCESS-U + _O2S-BE64-NONNEGATIVE? AND
    R@ _O2S.RECORD _O2SR-H-REFRESH-U + _O2S-BE64-NONNEGATIVE? AND
    R@ _O2S.RECORD _O2SR-H-ID-U + _O2S-BE64-NONNEGATIVE? AND
    R@ _O2S.RECORD _O2SR-H-EXPIRES + _O2S-BE64-NONNEGATIVE? AND
    R@ _O2S.RECORD _O2SR-H-RESERVED0 + _O2S-BE64-NONNEGATIVE? AND
    R> _O2S.RECORD _O2SR-H-RESERVED1 + _O2S-BE64-NONNEGATIVE? AND ;

: _O2S-RECORD-HEADER-VALID?  ( session -- flag )
    DUP _O2S-RECORD-NUMERIC-SHAPE? 0= IF DROP 0 EXIT THEN
    DUP _O2SR-H-MAGIC SWAP _O2S-R-H@ _O2SR-MAGIC <> IF
        DROP 0 EXIT
    THEN
    DUP _O2SR-H-VERSION SWAP _O2S-R-H@ _O2SR-VERSION <> IF
        DROP 0 EXIT
    THEN
    DUP _O2SR-H-HEADER-U SWAP _O2S-R-H@
    O2SESSION-RECORD-HEADER-SIZE <> IF DROP 0 EXIT THEN
    DUP _O2SR-H-TOTAL-U SWAP _O2S-R-H@
    OVER _O2S.RECORD-U @ <> IF DROP 0 EXIT THEN
    DUP _O2SR-H-PHASE SWAP _O2S-R-H@
    _O2S-PHASE-VALID? 0= IF DROP 0 EXIT THEN
    DUP _O2SR-H-FLAGS SWAP _O2S-R-H@
    DUP _O2S-GRANT-F-KNOWN INVERT AND IF
        2DROP 0 EXIT
    THEN
    DROP
    DUP _O2SR-H-RESERVED0 SWAP _O2S-R-H@ IF DROP 0 EXIT THEN
    DUP _O2SR-H-RESERVED1 SWAP _O2S-R-H@ IF DROP 0 EXIT THEN
    DROP -1 ;

\ The packed fields, each where the one before it ends.
: _O2S-R-AFTER  ( address length-offset session -- address' )
    _O2S-R-H@ + ;
: _O2S-R.BINDING  ( session -- address )
    _O2S.RECORD O2SESSION-RECORD-HEADER-SIZE + ;
: _O2S-R.ISSUER  ( session -- address )
    DUP >R _O2S-R.BINDING _O2SR-H-BINDING-U R> _O2S-R-AFTER ;
: _O2S-R.TYPE  ( session -- address )
    DUP >R _O2S-R.ISSUER _O2SR-H-ISSUER-U R> _O2S-R-AFTER ;
: _O2S-R.SCOPE  ( session -- address )
    DUP >R _O2S-R.TYPE _O2SR-H-TYPE-U R> _O2S-R-AFTER ;
: _O2S-R.ACCESS  ( session -- address )
    DUP >R _O2S-R.SCOPE _O2SR-H-SCOPE-U R> _O2S-R-AFTER ;
: _O2S-R.REFRESH  ( session -- address )
    DUP >R _O2S-R.ACCESS _O2SR-H-ACCESS-U R> _O2S-R-AFTER ;
: _O2S-R.ID  ( session -- address )
    DUP >R _O2S-R.REFRESH _O2SR-H-REFRESH-U R> _O2S-R-AFTER ;

\ The length of field INDEX: 0 binding, 1 issuer, 2 token type, 3 scope,
\ 4 access, 5 refresh, 6 ID.
: _O2S-RECORD-LENGTH@  ( index session -- length )
    SWAP 8 * _O2SR-H-BINDING-U + SWAP _O2S-R-H@ ;

\ The binding, issuer, token type and access token are present, no field
\ is longer than the record, and the fields fill it exactly.
: _O2S-RECORD-LENGTHS-VALID?  ( session -- flag )
    0 OVER _O2S-RECORD-LENGTH@ 0>
    1 2 PICK _O2S-RECORD-LENGTH@ 0> AND
    2 2 PICK _O2S-RECORD-LENGTH@ 0> AND
    4 2 PICK _O2S-RECORD-LENGTH@ 0> AND
    0= IF DROP 0 EXIT THEN
    O2SESSION-RECORD-HEADER-SIZE
    7 0 DO
        I 2 PICK _O2S-RECORD-LENGTH@
        DUP 3 PICK _O2S.RECORD-U @ U> IF 2DROP DROP 0 UNLOOP EXIT THEN
        +
    LOOP
    SWAP _O2S.RECORD-U @ = ;

: _O2S-RECORD-FLAGS-VALID?  ( session -- flag )
    >R
    _O2SR-H-FLAGS R@ _O2S-R-H@
    O2SESSION-GRANT-F-REFRESH AND 0<>
    _O2SR-H-REFRESH-U R@ _O2S-R-H@ 0<> = 0= IF
        R> DROP 0 EXIT
    THEN
    _O2SR-H-FLAGS R@ _O2S-R-H@
    O2SESSION-GRANT-F-SCOPE AND 0<>
    _O2SR-H-SCOPE-U R@ _O2S-R-H@ 0<> = 0= IF
        R> DROP 0 EXIT
    THEN
    _O2SR-H-FLAGS R@ _O2S-R-H@
    O2SESSION-GRANT-F-ID AND 0<>
    _O2SR-H-ID-U R@ _O2S-R-H@ 0<> = 0= IF
        R> DROP 0 EXIT
    THEN
    _O2SR-H-FLAGS R@ _O2S-R-H@
    O2SESSION-GRANT-F-EXPIRY AND 0= IF
        _O2SR-H-EXPIRES R@ _O2S-R-H@ IF
            R> DROP 0 EXIT
        THEN
    THEN
    _O2SR-H-PHASE R@ _O2S-R-H@
    O2SESSION-PHASE-ACTIVE <> IF
        _O2SR-H-FLAGS R@ _O2S-R-H@
        O2SESSION-GRANT-F-REFRESH AND 0= IF
            R> DROP 0 EXIT
        THEN
    THEN
    R> DROP -1 ;

: _O2S-RECORD-BINDING-VALID?  ( session -- flag )
    >R
    R@ _O2S-R.BINDING
    _O2SR-H-BINDING-U R@ _O2S-R-H@
    R@ _O2S.BINDING R@ _O2S.BINDING-U @
    COMPARE 0= IF
        R@ _O2S-R.ISSUER
        _O2SR-H-ISSUER-U R@ _O2S-R-H@
        R@ _O2S.ISSUER R@ _O2S.ISSUER-U @
        COMPARE 0=
    ELSE
        0
    THEN
    R> DROP ;

: _O2S-RECORD-VALID?  ( session -- flag )
    DUP _O2S.RECORD 0= IF DROP 0 EXIT THEN
    DUP _O2S.RECORD-U @ O2SESSION-RECORD-HEADER-SIZE U< IF DROP 0 EXIT THEN
    DUP _O2S-RECORD-HEADER-VALID? 0= IF DROP 0 EXIT THEN
    DUP _O2S-RECORD-LENGTHS-VALID? 0= IF DROP 0 EXIT THEN
    DUP _O2S-RECORD-FLAGS-VALID? 0= IF DROP 0 EXIT THEN
    _O2S-RECORD-BINDING-VALID? ;

\ =====================================================================
\  Session shape, initialization, locking, and cleanup
\ =====================================================================

: _O2S-INITIALIZED?  ( session -- flag )
    DUP _O2S.MAGIC @ _O2S-MAGIC-VALUE =
    SWAP _O2S.GUARD GUARD-SPIN? AND ;

: _O2S-IMMUTABLE-SHAPE?  ( session -- flag )
    DUP _O2S.BINDING-U @ 0> 0= IF DROP 0 EXIT THEN
    DUP _O2S.ISSUER-U @ 0> 0= IF DROP 0 EXIT THEN
    DUP _O2S.BINDING 0= IF DROP 0 EXIT THEN
    DUP _O2S.ISSUER 0= IF DROP 0 EXIT THEN
    _O2S.RID RID-PRESENT? ;

: _O2S-PUBLISHED-SHAPE?  ( session -- flag )
    >R
    R@ _O2S.FLAGS @
    _O2S-F-VAULT-BLOCKED _O2S-F-CACHE-ERROR OR AND IF
        R@ _O2S.PHASE @ O2SESSION-PHASE-EMPTY =
        R@ _O2S.TYPE-U @ 0= AND
        R@ _O2S.SCOPE-U @ 0= AND
        R> DROP EXIT
    THEN
    R@ _O2S.FLAGS @ _O2S-F-REVOKED AND IF
        R@ _O2S.PHASE @ O2SESSION-PHASE-EMPTY =
        R@ _O2S.TYPE-U @ 0= AND
        R@ _O2S.SCOPE-U @ 0= AND
        R> DROP EXIT
    THEN
    R@ _O2S.GENERATION @ 0= IF
        R@ _O2S.PHASE @ O2SESSION-PHASE-EMPTY =
        R@ _O2S.TYPE-U @ 0= AND
        R@ _O2S.SCOPE-U @ 0= AND
        R> DROP EXIT
    THEN
    R@ _O2S.PHASE @ _O2S-PHASE-VALID? 0= IF
        R> DROP 0 EXIT
    THEN
    R@ _O2S.TYPE-U @ 0> 0= IF R> DROP 0 EXIT THEN
    R@ _O2S.SCOPE-U @ 0< IF R> DROP 0 EXIT THEN
    R@ _O2S.RECORD-FLAGS @
    DUP 0< IF DROP R> DROP 0 EXIT THEN
    DUP _O2S-GRANT-F-KNOWN INVERT AND IF
        DROP R> DROP 0 EXIT
    THEN
    DUP O2SESSION-GRANT-F-SCOPE AND 0<>
    R@ _O2S.SCOPE-U @ 0<> = 0= IF
        DROP R> DROP 0 EXIT
    THEN
    DUP O2SESSION-GRANT-F-EXPIRY AND 0= IF
        R@ _O2S.EXPIRES @ IF
            DROP R> DROP 0 EXIT
        THEN
    THEN
    R@ _O2S.PHASE @ O2SESSION-PHASE-ACTIVE <> IF
        O2SESSION-GRANT-F-REFRESH AND 0= IF
            R> DROP 0 EXIT
        THEN
    ELSE
        DROP
    THEN
    R@ _O2S.TYPE R@ _O2S.TYPE-U @ _O2S-BUFFER-SHAPE? 0= IF
        R> DROP 0 EXIT
    THEN
    R@ _O2S.SCOPE R@ _O2S.SCOPE-U @ _O2S-BUFFER-SHAPE?
    R> DROP ;

: _O2S-OBJECT-STATUS  ( session -- status )
    DUP OAUTH2-SESSION-SIZE _O2S-ADMIT-SPAN
    ?DUP IF NIP EXIT THEN
    DUP _O2S-INITIALIZED? 0= IF
        DROP O2SESSION-S-INVALID EXIT
    THEN
    DUP _O2S.FLAGS @
    DUP _O2S-F-CONFIGURED AND 0= IF
        2DROP O2SESSION-S-INVALID EXIT
    THEN
    DUP _O2S-F-KNOWN INVERT AND IF
        2DROP O2SESSION-S-INVALID EXIT
    THEN
    DROP
    DUP _O2S.VAULT @ 0= IF DROP O2SESSION-S-INVALID EXIT THEN
    DUP _O2S-IMMUTABLE-SHAPE? 0= IF
        DROP O2SESSION-S-INVALID EXIT
    THEN
    _O2S-PUBLISHED-SHAPE? IF
        O2SESSION-S-OK
    ELSE
        O2SESSION-S-INVALID
    THEN ;

: _O2S-CLEAR-TRANSIENT  ( session -- )
    DUP _O2S-CALLBACK-XT + 96 0 FILL
    DUP _O2S-WIPE-NEW
    _O2S-WIPE-RECORD ;

: _O2S-CLEAR-PUBLISHED  ( session -- )
    >R
    R@ _O2S.TOKENS O2TOK-CLEAR? DROP
    R@ _O2S-WIPE-METADATA
    0 R@ _O2S.PHASE !
    0 R@ _O2S.RECORD-FLAGS !
    0 R@ _O2S.EXPIRES !
    R> DROP ;

: _O2S-OP-BEGIN  ( session -- status )
    DUP _O2S-OBJECT-STATUS ?DUP IF NIP EXIT THEN
    DUP _O2S.GUARD GUARD-TRY-ACQUIRE 0= IF
        DROP O2SESSION-S-BUSY EXIT
    THEN
    DUP _O2S.FLAGS @ _O2S-F-BUSY AND IF
        DUP _O2S.GUARD GUARD-RELEASE
        DROP O2SESSION-S-BUSY EXIT
    THEN
    DUP _O2S.FLAGS DUP @ _O2S-F-BUSY OR SWAP !
    DROP O2SESSION-S-OK ;

: _O2S-FINISH  ( status session -- status )
    >R
    DUP O2SESSION-STATUS-VALID? 0= IF
        DROP O2SESSION-S-INTERNAL
    THEN
    DUP R@ _O2S.LAST-STATUS !
    R@ _O2S-CLEAR-TRANSIENT
    R@ _O2S.FLAGS DUP @ _O2S-F-BUSY INVERT AND SWAP !
    R@ _O2S.GUARD GUARD-RELEASE
    R> DROP ;

: _O2S-CONFIG-SOURCE-STATUS
  ( address length config session -- status )
    >R
    2 PICK 2 PICK _O2S-ADMIT-SPAN ?DUP IF
        >R 2DROP DROP R> R> DROP EXIT
    THEN
    1 PICK 0= IF
        2DROP DROP R> DROP O2SESSION-S-ABSENT EXIT
    THEN
    2 PICK 2 PICK 2 PICK O2SESSION-CONFIG-SIZE
    MSPAN-OVERLAP? IF
        2DROP DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    2 PICK 2 PICK R@ OAUTH2-SESSION-SIZE MSPAN-OVERLAP? IF
        2DROP DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    2 PICK 2 PICK 2 PICK O2SESSION-C.VAULT @ CVAULT-SIZE
    MSPAN-OVERLAP? IF
        2DROP DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    2DROP DROP R> DROP O2SESSION-S-OK ;

: _O2S-CONFIG-STATUS  ( config session -- status )
    >R
    DUP O2SESSION-CONFIG-SIZE _O2S-ADMIT-SPAN
    ?DUP IF NIP R> DROP EXIT THEN
    R@ OAUTH2-SESSION-SIZE _O2S-ADMIT-SPAN
    ?DUP IF NIP R> DROP EXIT THEN
    DUP O2SESSION-CONFIG-SIZE
    R@ OAUTH2-SESSION-SIZE MSPAN-OVERLAP? IF
        DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    DUP O2SESSION-C.VAULT @ ?DUP 0= IF
        DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    DUP CVAULT-VALID? 0= IF
        2DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    DUP CVAULT-SECRET-CAPACITY@
    DUP IF
        >R 2DROP DROP R>
        CVAULT-S-BUSY = IF
            R> DROP O2SESSION-S-BUSY
        ELSE
            R> DROP O2SESSION-S-INVALID
        THEN
        EXIT
    THEN
    DROP
    DUP O2SESSION-RECORD-HEADER-SIZE U< IF
        2DROP DROP R> DROP O2SESSION-S-CAPACITY EXIT
    THEN
    DROP
    DUP CVAULT-SIZE
    R@ OAUTH2-SESSION-SIZE MSPAN-OVERLAP? IF
        2DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    DUP CVAULT-SIZE 3 PICK O2SESSION-CONFIG-SIZE
    MSPAN-OVERLAP? IF
        2DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    DROP

    DUP O2SESSION-C.RID @ ?DUP 0= IF
        DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    DUP RID-SIZE _O2S-ADMIT-SPAN ?DUP IF
        >R 2DROP R> R> DROP EXIT
    THEN
    DUP RID-PRESENT? 0= IF
        2DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    DUP RID-SIZE R@ OAUTH2-SESSION-SIZE MSPAN-OVERLAP? IF
        2DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    DUP RID-SIZE 3 PICK O2SESSION-CONFIG-SIZE
    MSPAN-OVERLAP? IF
        2DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    DUP RID-SIZE 3 PICK O2SESSION-C.VAULT @ CVAULT-SIZE
    MSPAN-OVERLAP? IF
        2DROP R> DROP O2SESSION-S-INVALID EXIT
    THEN
    DROP

    DUP O2SESSION-C.BINDING-A @
    OVER O2SESSION-C.BINDING-U @
    2 PICK R@
    _O2S-CONFIG-SOURCE-STATUS ?DUP IF
        >R DROP R> R> DROP EXIT
    THEN
    DUP O2SESSION-C.ISSUER-A @
    OVER O2SESSION-C.ISSUER-U @
    2 PICK R@
    _O2S-CONFIG-SOURCE-STATUS ?DUP IF
        >R DROP R> R> DROP EXIT
    THEN
    DROP R> DROP O2SESSION-S-OK ;

: O2SESSION-INIT  ( config session -- status )
    2DUP _O2S-CONFIG-STATUS ?DUP IF
        >R 2DROP R> EXIT
    THEN
    DUP _O2S-INITIALIZED? IF
        2DROP O2SESSION-S-INVALID EXIT
    THEN
    >R
    R@ OAUTH2-SESSION-SIZE 0 FILL
    DUP O2SESSION-C.BINDING-A @ OVER O2SESSION-C.BINDING-U @
    R@ _O2S-BINDING-A + R@ _O2S.BINDING-U _O2S-COPY-NEW ?DUP IF
        NIP R@ _O2S-WIPE-IMMUTABLE R@ OAUTH2-SESSION-SIZE 0 FILL
        R> DROP EXIT
    THEN
    DUP O2SESSION-C.ISSUER-A @ OVER O2SESSION-C.ISSUER-U @
    R@ _O2S-ISSUER-A + R@ _O2S.ISSUER-U _O2S-COPY-NEW ?DUP IF
        NIP R@ _O2S-WIPE-IMMUTABLE R@ OAUTH2-SESSION-SIZE 0 FILL
        R> DROP EXIT
    THEN
    _O2S-MAGIC-VALUE R@ _O2S.MAGIC !
    _O2S-F-CONFIGURED R@ _O2S.FLAGS !
    O2SESSION-S-OK R@ _O2S.LAST-STATUS !
    DUP O2SESSION-C.VAULT @ R@ _O2S.VAULT !
    O2SESSION-C.RID @ R@ _O2S.RID RID-SIZE MOVE
    R@ _O2S.TOKENS O2TOK-INIT?
    DUP O2TOK-S-OK <> IF
        DROP R@ _O2S-WIPE-IMMUTABLE R@ OAUTH2-SESSION-SIZE 0 FILL
        R> DROP O2SESSION-S-INTERNAL EXIT
    THEN
    DROP R> DROP O2SESSION-S-OK ;

\ =====================================================================
\  Dependency-status mapping and durable record loading
\ =====================================================================

: _O2S-CVAULT>STATUS  ( vault-status -- status )
    CASE
        CVAULT-S-OK OF O2SESSION-S-OK ENDOF
        CVAULT-S-INVALID OF O2SESSION-S-INVALID ENDOF
        CVAULT-S-CAPACITY OF O2SESSION-S-CAPACITY ENDOF
        CVAULT-S-ABSENT OF O2SESSION-S-ABSENT ENDOF
        CVAULT-S-REVOKED OF O2SESSION-S-REVOKED ENDOF
        CVAULT-S-CONFLICT OF O2SESSION-S-CONFLICT ENDOF
        CVAULT-S-LOCKED OF O2SESSION-S-LOCKED ENDOF
        CVAULT-S-CALLBACK OF O2SESSION-S-CALLBACK ENDOF
        CVAULT-S-ENTROPY OF O2SESSION-S-ENTROPY ENDOF
        CVAULT-S-CRYPTO OF O2SESSION-S-CRYPTO ENDOF
        CVAULT-S-AUTH OF O2SESSION-S-AUTH ENDOF
        CVAULT-S-CORRUPT OF O2SESSION-S-CORRUPT ENDOF
        CVAULT-S-UNSUPPORTED OF O2SESSION-S-UNSUPPORTED ENDOF
        CVAULT-S-IO OF O2SESSION-S-IO ENDOF
        CVAULT-S-RECOVERY OF O2SESSION-S-RECOVERY ENDOF
        CVAULT-S-BUSY OF O2SESSION-S-BUSY ENDOF
        CVAULT-S-ROLLBACK OF O2SESSION-S-ROLLBACK ENDOF
        CVAULT-S-RANGE OF O2SESSION-S-RANGE ENDOF
        CVAULT-S-PROTECTED OF O2SESSION-S-PROTECTED ENDOF
        CVAULT-S-PLATFORM OF O2SESSION-S-PLATFORM ENDOF
        CVAULT-S-INTERNAL OF O2SESSION-S-INTERNAL ENDOF
        O2SESSION-S-INTERNAL SWAP
    ENDCASE ;

: _O2S-TOKEN>STATUS  ( token-status -- status )
    CASE
        O2TOK-S-OK OF O2SESSION-S-OK ENDOF
        O2TOK-S-INVALID OF O2SESSION-S-INVALID ENDOF
        O2TOK-S-CAPACITY OF O2SESSION-S-CAPACITY ENDOF
        O2TOK-S-ABSENT OF O2SESSION-S-ABSENT ENDOF
        O2TOK-S-BUSY OF O2SESSION-S-BUSY ENDOF
        O2TOK-S-CALLBACK OF O2SESSION-S-CALLBACK ENDOF
        O2TOK-S-STALE OF O2SESSION-S-STATE ENDOF
        O2TOK-S-RANGE OF O2SESSION-S-RANGE ENDOF
        O2TOK-S-PROTECTED OF O2SESSION-S-PROTECTED ENDOF
        O2TOK-S-PLATFORM OF O2SESSION-S-PLATFORM ENDOF
        O2SESSION-S-INTERNAL SWAP
    ENDCASE ;

: _O2S-MARK-VAULT-RESULT  ( vault-status session -- status )
    >R
    DUP CVAULT-S-REVOKED = IF
        R@ _O2S-CLEAR-PUBLISHED
        R@ _O2S.OP-GENERATION @ R@ _O2S.GENERATION !
        R@ _O2S.FLAGS DUP @
        _O2S-F-VAULT-BLOCKED _O2S-F-CACHE-ERROR OR INVERT AND
        _O2S-F-REVOKED OR SWAP !
        _O2S-CVAULT>STATUS R> DROP EXIT
    THEN
    R@ _O2S.VAULT @ CVAULT-BLOCKED? IF
        R@ _O2S-CLEAR-PUBLISHED
        R@ _O2S.FLAGS DUP @
        _O2S-F-REVOKED _O2S-F-CACHE-ERROR OR INVERT AND
        _O2S-F-VAULT-BLOCKED OR SWAP !
    THEN
    _O2S-CVAULT>STATUS
    R> DROP ;

: _O2S-MARK-LOCAL-FORMAT  ( session -- status )
    >R
    R@ _O2S-CLEAR-PUBLISHED
    R@ _O2S.OP-GENERATION @ R@ _O2S.GENERATION !
    R@ _O2S.FLAGS DUP @
    _O2S-F-VAULT-BLOCKED _O2S-F-REVOKED OR INVERT AND
    _O2S-F-CACHE-ERROR OR SWAP !
    R> DROP O2SESSION-S-FORMAT ;

: _O2S-VAULT-CONSUMER
  \ ( secret-a secret-u kind generation session -- consumer-result )
    >R
    DUP R@ _O2S.OP-GENERATION ! DROP
    DUP R@ _O2S.OP-KIND ! DROP
    DUP O2SESSION-RECORD-HEADER-SIZE U< IF
        2DROP R> DROP O2SESSION-S-FORMAT EXIT
    THEN
    R@ _O2S-WIPE-RECORD
    DUP _O2S-NEW ?DUP IF >R DROP 2DROP R> R> DROP EXIT THEN
    DUP R@ _O2S-RECORD-A + ! OVER R@ _O2S-RECORD-U + !
    SWAP MOVE
    R> DROP O2SESSION-S-OK ;

: _O2S-LOAD  ( session -- status )
    >R
    R@ _O2S.RID
    ['] _O2S-VAULT-CONSUMER R@
    R@ _O2S.VAULT @ CVAULT-WITH
    R@ _O2S.OP-STATUS !
    R@ _O2S.OP-RESULT !
    R@ _O2S.OP-KIND !
    R@ _O2S.OP-GENERATION !

    R@ _O2S.OP-STATUS @ DUP CVAULT-S-OK <> IF
        R@ _O2S-MARK-VAULT-RESULT R> DROP EXIT
    THEN
    DROP
    R@ _O2S.OP-RESULT @ ?DUP IF
        O2SESSION-S-FORMAT = IF
            R@ _O2S-MARK-LOCAL-FORMAT
        ELSE
            R@ _O2S.OP-RESULT @
        THEN
        R> DROP EXIT
    THEN
    R@ _O2S.OP-KIND @ O2SESSION-CREDENTIAL-KIND <> IF
        R@ _O2S-MARK-LOCAL-FORMAT R> DROP EXIT
    THEN
    R@ _O2S-RECORD-VALID? 0= IF
        R@ _O2S-MARK-LOCAL-FORMAT R> DROP EXIT
    THEN
    R> DROP O2SESSION-S-OK ;

: _O2S-LOAD-EXPECTED  ( expected-generation session -- status )
    >R
    DUP R@ _O2S.OP-EXPECTED !
    DROP
    R@ _O2S-LOAD ?DUP IF R> DROP EXIT THEN
    R@ _O2S.OP-GENERATION @ R@ _O2S.OP-EXPECTED @ = IF
        O2SESSION-S-OK
    ELSE
        O2SESSION-S-CONFLICT
    THEN
    R> DROP ;

\ =====================================================================
\  Packed record construction
\ =====================================================================

\ Takes a new record buffer of TOTAL bytes with its header zeroed: OK,
\ CAPACITY when the vault's secret capacity or memory cannot hold it, or
\ PLATFORM.
: _O2S-NEW-RECORD  ( total session -- status )
    >R
    R@ _O2S.VAULT @ CVAULT-SECRET-CAPACITY@
    ?DUP IF NIP NIP _O2S-CVAULT>STATUS R> DROP EXIT THEN
    OVER U< IF DROP R> DROP O2SESSION-S-CAPACITY EXIT THEN
    R@ _O2S-WIPE-NEW
    DUP _O2S-NEW ?DUP IF NIP NIP R> DROP EXIT THEN
    DUP O2SESSION-RECORD-HEADER-SIZE 0 FILL
    R@ _O2S-NEW-A + ! R@ _O2S-NEW-U + !
    O2SESSION-RECORD-HEADER-SIZE R@ _O2S-NEW-POS + !
    R> DROP O2SESSION-S-OK ;

: _O2S-NEW-H!  ( value offset session -- )
    _O2S-NEW-A + @ + _O2S-BE64! ;

: _O2S-NEW-APPEND  ( address length session -- )
    >R
    DUP 0= IF 2DROP R> DROP EXIT THEN
    R@ _O2S-NEW-A + @ R@ _O2S-NEW-POS + @ + SWAP
    DUP R@ _O2S-NEW-POS + +! MOVE
    R> DROP ;

\ The header every record version 2 begins with, the lengths after it.
: _O2S-NEW-HEAD!  ( phase flags session -- )
    >R
    _O2SR-MAGIC _O2SR-H-MAGIC R@ _O2S-NEW-H!
    _O2SR-VERSION _O2SR-H-VERSION R@ _O2S-NEW-H!
    O2SESSION-RECORD-HEADER-SIZE _O2SR-H-HEADER-U R@ _O2S-NEW-H!
    R@ _O2S-NEW-U + @ _O2SR-H-TOTAL-U R@ _O2S-NEW-H!
    _O2SR-H-FLAGS R@ _O2S-NEW-H!
    _O2SR-H-PHASE R@ _O2S-NEW-H!
    R@ _O2S.BINDING-U @ _O2SR-H-BINDING-U R@ _O2S-NEW-H!
    R@ _O2S.ISSUER-U @ _O2SR-H-ISSUER-U R@ _O2S-NEW-H!
    R> DROP ;

\ A complete grant as a new record in PHASE: the header, the session's
\ binding and issuer, then the grant's fields.
: _O2S-RECORD-BUILD  ( grant phase session -- status )
    >R
    O2SESSION-RECORD-HEADER-SIZE
    R@ _O2S.BINDING-U @ + R@ _O2S.ISSUER-U @ +
    2 PICK O2SESSION-G.TOKEN-TYPE-U @ +
    2 PICK O2SESSION-G.SCOPE-U @ +
    2 PICK O2SESSION-G.ACCESS-U @ +
    2 PICK O2SESSION-G.REFRESH-U @ +
    2 PICK O2SESSION-G.ID-U @ +
    R@ _O2S-NEW-RECORD ?DUP IF NIP NIP R> DROP EXIT THEN
    OVER O2SESSION-G.FLAGS @ R@ _O2S-NEW-HEAD!
    DUP O2SESSION-G.TOKEN-TYPE-U @ _O2SR-H-TYPE-U R@ _O2S-NEW-H!
    DUP O2SESSION-G.SCOPE-U @ _O2SR-H-SCOPE-U R@ _O2S-NEW-H!
    DUP O2SESSION-G.ACCESS-U @ _O2SR-H-ACCESS-U R@ _O2S-NEW-H!
    DUP O2SESSION-G.REFRESH-U @ _O2SR-H-REFRESH-U R@ _O2S-NEW-H!
    DUP O2SESSION-G.ID-U @ _O2SR-H-ID-U R@ _O2S-NEW-H!
    DUP O2SESSION-G.EXPIRES-AT-MS @ _O2SR-H-EXPIRES R@ _O2S-NEW-H!
    R@ _O2S.BINDING R@ _O2S.BINDING-U @ R@ _O2S-NEW-APPEND
    R@ _O2S.ISSUER R@ _O2S.ISSUER-U @ R@ _O2S-NEW-APPEND
    DUP O2SESSION-G.TOKEN-TYPE-A @ OVER O2SESSION-G.TOKEN-TYPE-U @
        R@ _O2S-NEW-APPEND
    DUP O2SESSION-G.SCOPE-A @ OVER O2SESSION-G.SCOPE-U @ R@ _O2S-NEW-APPEND
    DUP O2SESSION-G.ACCESS-A @ OVER O2SESSION-G.ACCESS-U @
        R@ _O2S-NEW-APPEND
    DUP O2SESSION-G.REFRESH-A @ OVER O2SESSION-G.REFRESH-U @
        R@ _O2S-NEW-APPEND
    DUP O2SESSION-G.ID-A @ SWAP O2SESSION-G.ID-U @ R@ _O2S-NEW-APPEND
    R@ _O2S-ADOPT-NEW
    R> DROP O2SESSION-S-OK ;

\ =====================================================================
\  Cache hydration and completion helpers
\ =====================================================================

: _O2S-MARK-CACHE-ERROR  ( session -- status )
    >R
    R@ _O2S-CLEAR-PUBLISHED
    R@ _O2S.OP-GENERATION @ R@ _O2S.GENERATION !
    R@ _O2S.FLAGS DUP @
    _O2S-F-VAULT-BLOCKED _O2S-F-REVOKED OR INVERT AND
    _O2S-F-CACHE-ERROR OR SWAP !
    R> DROP O2SESSION-S-CACHE ;

: _O2S-HYDRATE  ( session -- status )
    >R
    R@ _O2S.TOKENS O2TOK-CLEAR?
    O2TOK-S-OK <> IF
        R@ _O2S-MARK-CACHE-ERROR R> DROP EXIT
    THEN

    R@ _O2S-R.ID
    _O2SR-H-ID-U R@ _O2S-R-H@
    R@ _O2S-R.ACCESS
    _O2SR-H-ACCESS-U R@ _O2S-R-H@
    R@ _O2S-R.REFRESH 0
    _O2SR-H-EXPIRES R@ _O2S-R-H@
    R@ _O2S.TOKENS O2TOK-SET
    O2TOK-S-OK <> IF
        R@ _O2S-MARK-CACHE-ERROR R> DROP EXIT
    THEN

    R@ _O2S-WIPE-METADATA
    R@ _O2S-R.TYPE _O2SR-H-TYPE-U R@ _O2S-R-H@
    R@ _O2S-TYPE-A + R@ _O2S.TYPE-U _O2S-COPY-NEW IF
        R@ _O2S-MARK-CACHE-ERROR R> DROP EXIT
    THEN
    R@ _O2S-R.SCOPE _O2SR-H-SCOPE-U R@ _O2S-R-H@
    R@ _O2S-SCOPE-A + R@ _O2S.SCOPE-U _O2S-COPY-NEW IF
        R@ _O2S-MARK-CACHE-ERROR R> DROP EXIT
    THEN
    _O2SR-H-PHASE R@ _O2S-R-H@ R@ _O2S.PHASE !
    _O2SR-H-FLAGS R@ _O2S-R-H@ R@ _O2S.RECORD-FLAGS !
    _O2SR-H-EXPIRES R@ _O2S-R-H@ R@ _O2S.EXPIRES !
    R@ _O2S.OP-GENERATION @ R@ _O2S.GENERATION !
    R@ _O2S.FLAGS DUP @
    _O2S-F-VAULT-BLOCKED _O2S-F-REVOKED OR
    _O2S-F-CACHE-ERROR OR INVERT AND SWAP !
    R> DROP O2SESSION-S-OK ;

: _O2S-ZERO-GENERATION  ( status -- 0 status )
    0 SWAP ;

: _O2S-ZERO-OPEN  ( status -- 0 0 status )
    >R 0 0 R> ;

: _O2S-ZERO-CALLBACK  ( status -- 0 0 status )
    >R 0 0 R> ;

: _O2S-COMPLETE-GENERATION
  ( status session -- generation status )
    >R
    R@ _O2S.GENERATION @
    1 PICK R@ _O2S-FINISH
    >R >R DROP R> R>
    R> DROP ;

: _O2S-COMPLETE-OPEN
  ( status session -- generation phase status )
    >R
    R@ _O2S.GENERATION @
    R@ _O2S.PHASE @
    2 PICK R@ _O2S-FINISH
    >R >R >R DROP R> R> R>
    R> DROP ;

: _O2S-PUBLISHED-STATUS  ( session -- status )
    DUP _O2S.FLAGS @ _O2S-F-VAULT-BLOCKED AND IF
        DROP O2SESSION-S-RECOVERY EXIT
    THEN
    DUP _O2S.FLAGS @ _O2S-F-REVOKED AND IF
        DROP O2SESSION-S-REVOKED EXIT
    THEN
    DUP _O2S.FLAGS @ _O2S-F-CACHE-ERROR AND IF
        DROP O2SESSION-S-CACHE EXIT
    THEN
    DUP _O2S.GENERATION @ 0= IF
        DROP O2SESSION-S-ABSENT EXIT
    THEN
    _O2S.PHASE @ _O2S-PHASE-VALID? IF
        O2SESSION-S-OK
    ELSE
        O2SESSION-S-INVALID
    THEN ;

\ =====================================================================
\  Durable install, open, reauthorization, and memory lifecycle
\ =====================================================================

: O2SESSION-INSTALL  ( grant session -- generation status )
    2DUP _O2S-GRANT-STATUS ?DUP IF
        >R 2DROP R> _O2S-ZERO-GENERATION EXIT
    THEN
    DUP >R
    R@ _O2S-OP-BEGIN ?DUP IF
        >R 2DROP R> R> DROP _O2S-ZERO-GENERATION EXIT
    THEN
    DROP
    O2SESSION-PHASE-ACTIVE R@ _O2S-RECORD-BUILD ?DUP IF
        R@ _O2S-COMPLETE-GENERATION R> DROP EXIT
    THEN
    R@ _O2S-RECORD-VALID? 0= IF
        O2SESSION-S-INTERNAL R@ _O2S-COMPLETE-GENERATION
        R> DROP EXIT
    THEN

    R@ _O2S.RID O2SESSION-CREDENTIAL-KIND
    R@ _O2S.RECORD R@ _O2S.RECORD-U @
    R@ _O2S.VAULT @ CVAULT-CREATE
    R@ _O2S.OP-STATUS !
    R@ _O2S.OP-GENERATION !
    R@ _O2S.OP-STATUS @ DUP CVAULT-S-OK <> IF
        R@ _O2S-MARK-VAULT-RESULT
        R@ _O2S-COMPLETE-GENERATION
        R> DROP EXIT
    THEN
    DROP
    R@ _O2S-HYDRATE
    R@ _O2S-COMPLETE-GENERATION
    R> DROP ;

: O2SESSION-OPEN  ( session -- generation phase status )
    DUP >R
    R@ _O2S-OP-BEGIN ?DUP IF
        R> DROP NIP _O2S-ZERO-OPEN EXIT
    THEN
    DROP
    R@ _O2S-CLEAR-PUBLISHED
    0 R@ _O2S.GENERATION !
    R@ _O2S.FLAGS DUP @
    _O2S-F-REVOKED _O2S-F-CACHE-ERROR OR INVERT AND SWAP !
    R@ _O2S-LOAD
    DUP IF
        R@ _O2S-COMPLETE-OPEN R> DROP EXIT
    THEN
    DROP
    R@ _O2S-HYDRATE
    R@ _O2S-COMPLETE-OPEN
    R> DROP ;

: O2SESSION-REAUTHORIZE
  ( grant expected-generation session -- generation status )
    2 PICK OVER _O2S-GRANT-STATUS ?DUP IF
        >R 2DROP DROP R> _O2S-ZERO-GENERATION EXIT
    THEN
    OVER 0> 0= IF
        2DROP DROP
        O2SESSION-S-INVALID _O2S-ZERO-GENERATION EXIT
    THEN
    DUP >R
    R@ _O2S-OP-BEGIN ?DUP IF
        >R 2DROP DROP R> R> DROP
        _O2S-ZERO-GENERATION EXIT
    THEN
    2 PICK R@ _O2S.OP-GRANT !
    OVER R@ _O2S.OP-EXPECTED !
    2DROP DROP
    R@ _O2S.OP-EXPECTED @ R@ _O2S-LOAD-EXPECTED
    ?DUP IF
        R@ _O2S-COMPLETE-GENERATION
        R> DROP EXIT
    THEN
    R@ _O2S.OP-GRANT @ O2SESSION-PHASE-ACTIVE
    R@ _O2S-RECORD-BUILD ?DUP IF
        R@ _O2S-COMPLETE-GENERATION R> DROP EXIT
    THEN
    R@ _O2S-RECORD-VALID? 0= IF
        O2SESSION-S-INTERNAL R@ _O2S-COMPLETE-GENERATION
        R> DROP EXIT
    THEN

    R@ _O2S.RID R@ _O2S.OP-EXPECTED @
    R@ _O2S.RECORD R@ _O2S.RECORD-U @
    R@ _O2S.VAULT @ CVAULT-REPLACE
    R@ _O2S.OP-STATUS !
    R@ _O2S.OP-GENERATION !
    R@ _O2S.OP-STATUS @ DUP CVAULT-S-OK <> IF
        R@ _O2S-MARK-VAULT-RESULT
        R@ _O2S-COMPLETE-GENERATION
        R> DROP EXIT
    THEN
    DROP
    R@ _O2S-HYDRATE
    R@ _O2S-COMPLETE-GENERATION
    R> DROP ;

: O2SESSION-CLOSE  ( session -- status )
    DUP >R
    R@ _O2S-OP-BEGIN ?DUP IF
        R> DROP NIP EXIT
    THEN
    DROP
    R@ _O2S-CLEAR-PUBLISHED
    0 R@ _O2S.GENERATION !
    R@ _O2S.FLAGS DUP @
    _O2S-F-VAULT-BLOCKED _O2S-F-REVOKED OR
    _O2S-F-CACHE-ERROR OR INVERT AND SWAP !
    O2SESSION-S-OK R@ _O2S-FINISH
    R> DROP ;

: O2SESSION-FINI  ( session -- status )
    DUP _O2S-OBJECT-STATUS ?DUP IF NIP EXIT THEN
    DUP _O2S.GUARD GUARD-TRY-ACQUIRE 0= IF
        DROP O2SESSION-S-BUSY EXIT
    THEN
    DUP _O2S.FLAGS @ _O2S-F-BUSY AND IF
        DUP _O2S.GUARD GUARD-RELEASE
        DROP O2SESSION-S-BUSY EXIT
    THEN
    DUP >R
    DROP
    R@ _O2S.TOKENS O2TOK-CLEAR?
    O2TOK-S-OK <> IF
        R@ _O2S.GUARD GUARD-RELEASE
        R> DROP O2SESSION-S-BUSY EXIT
    THEN
    R@ _O2S-WIPE-IMMUTABLE
    R@ _O2S-WIPE-METADATA
    R@ _O2S-WIPE-NEW
    R@ _O2S-WIPE-RECORD
    0 R@ _O2S.MAGIC !
    0 R@ _O2S.FLAGS !
    R@ _O2S.GUARD GUARD-RELEASE
    R@ OAUTH2-SESSION-SIZE 0 FILL
    R> DROP O2SESSION-S-OK ;

\ =====================================================================
\  Exact callback containment
\ =====================================================================

-3301 CONSTANT _O2S-E-CALLBACK-STACK
0x4F325343414C4C31 CONSTANT _O2S-CALLBACK-CANARY \ "O2SCALL1"

: _O2S.RESERVED0  ( session -- field ) _O2S-RESERVED0 + ;
: _O2S.RESERVED1  ( session -- field ) _O2S-RESERVED1 + ;

: _O2S-CALLBACK-INVOKE  ( session -- callback-result )
    >R
    DEPTH R@ _O2S.RESERVED0 !
    _O2S-CALLBACK-CANARY
    R@
    R@ _O2S.OP-GRANT @
    R@ _O2S.OP-EXPECTED @
    R@ _O2S.CALLBACK-CONTEXT @
    R@ _O2S.CALLBACK-XT @ EXECUTE
    DEPTH R@ _O2S.RESERVED0 @ 3 + <> IF
        _O2S-E-CALLBACK-STACK THROW
    THEN
    2 PICK _O2S-CALLBACK-CANARY <> IF
        _O2S-E-CALLBACK-STACK THROW
    THEN
    1 PICK R@ <> IF
        _O2S-E-CALLBACK-STACK THROW
    THEN
    >R 2DROP R>
    R> DROP ;

: _O2S-CALLBACK-SAFE  ( session -- callback-result status )
    ['] _O2S-CALLBACK-INVOKE CATCH
    DUP IF
        2DROP 0 O2SESSION-S-CALLBACK
    ELSE
        DROP O2SESSION-S-OK
    THEN ;

: _O2S-TOKEN-BRIDGE
  ( address length session -- token-callback-status )
    >R
    R@ _O2S.OP-EXPECTED !
    R@ _O2S.OP-GRANT !
    R@ _O2S-CALLBACK-SAFE
    R@ _O2S.CALLBACK-STATUS !
    R@ _O2S.CALLBACK-RESULT !
    R> DROP O2TOK-S-OK ;

: _O2S-COMPLETE-CALLBACK
  ( status session -- callback-result status )
    >R
    R@ _O2S.CALLBACK-RESULT @
    1 PICK R@ _O2S-FINISH
    >R >R DROP R> R>
    R> DROP ;

: _O2S-COMPLETE-REFRESH-CALLBACK
  ( status session -- generation callback-result status )
    >R
    R@ _O2S.GENERATION @
    R@ _O2S.CALLBACK-RESULT @
    2 PICK R@ _O2S-FINISH
    >R >R >R DROP R> R> R>
    R> DROP ;

: _O2S-WITH-TOKEN
  \ ( callback callback-context token-selector session
  \   -- callback-result status )
    >R
    2 PICK 0= IF
        2DROP DROP R> DROP
        0 O2SESSION-S-INVALID EXIT
    THEN
    R@ _O2S-OP-BEGIN ?DUP IF
        >R 2DROP DROP R> R> DROP
        0 SWAP EXIT
    THEN
    R@ _O2S-PUBLISHED-STATUS ?DUP IF
        >R
        2DROP DROP
        R> R@ _O2S-COMPLETE-CALLBACK
        R> DROP EXIT
    THEN
    2 PICK R@ _O2S.CALLBACK-XT !
    1 PICK R@ _O2S.CALLBACK-CONTEXT !
    0 R@ _O2S.CALLBACK-RESULT !
    O2SESSION-S-OK R@ _O2S.CALLBACK-STATUS !

    DUP 1 = IF
        2DROP DROP
        ['] _O2S-TOKEN-BRIDGE R@
        R@ _O2S.TOKENS O2TOK-WITH-ACCESS
    ELSE
        DUP 2 = IF
            2DROP DROP
            ['] _O2S-TOKEN-BRIDGE R@
            R@ _O2S.TOKENS O2TOK-WITH-ID
        ELSE
            2DROP DROP O2TOK-S-INVALID
        THEN
    THEN
    DUP O2TOK-S-OK <> IF
        _O2S-TOKEN>STATUS
        0 R@ _O2S.CALLBACK-RESULT !
        DUP R@ _O2S.CALLBACK-STATUS !
    ELSE
        DROP R@ _O2S.CALLBACK-STATUS @
    THEN
    R@ _O2S-COMPLETE-CALLBACK
    R> DROP ;

: O2SESSION-WITH-ACCESS
  ( callback callback-context session -- callback-result status )
    1 SWAP _O2S-WITH-TOKEN ;

: O2SESSION-WITH-ID
  ( callback callback-context session -- callback-result status )
    2 SWAP _O2S-WITH-TOKEN ;

\ =====================================================================
\  Durable refresh phase transitions
\ =====================================================================

: _O2S-PHASE-TRANSITION
  ( expected-generation required-phase new-phase session -- status )
    >R
    2 PICK R@ _O2S.OP-EXPECTED !
    OVER R@ _O2S.RESERVED0 !
    DUP R@ _O2S.RESERVED1 !
    2DROP DROP

    R@ _O2S.FLAGS @
    _O2S-F-VAULT-BLOCKED _O2S-F-REVOKED OR
    _O2S-F-CACHE-ERROR OR AND IF
        R> DROP O2SESSION-S-STATE EXIT
    THEN
    R@ _O2S.GENERATION @ R@ _O2S.OP-EXPECTED @ <> IF
        R> DROP O2SESSION-S-CONFLICT EXIT
    THEN
    R@ _O2S.PHASE @ R@ _O2S.RESERVED0 @ <> IF
        R> DROP O2SESSION-S-STATE EXIT
    THEN

    R@ _O2S-LOAD ?DUP IF R> DROP EXIT THEN
    R@ _O2S.OP-GENERATION @
    R@ _O2S.OP-EXPECTED @ <> IF
        R> DROP O2SESSION-S-CONFLICT EXIT
    THEN
    _O2SR-H-PHASE R@ _O2S-R-H@
    R@ _O2S.RESERVED0 @ <> IF
        R> DROP O2SESSION-S-STATE EXIT
    THEN
    R@ _O2S.RESERVED1 @ O2SESSION-PHASE-ACTIVE <> IF
        _O2SR-H-FLAGS R@ _O2S-R-H@
        O2SESSION-GRANT-F-REFRESH AND 0= IF
            R> DROP O2SESSION-S-ABSENT EXIT
        THEN
    THEN
    R@ _O2S.RESERVED1 @
    _O2SR-H-PHASE R@ _O2S-R-H!
    R@ _O2S-RECORD-VALID? 0= IF
        R> DROP O2SESSION-S-INTERNAL EXIT
    THEN

    R@ _O2S.RID R@ _O2S.OP-EXPECTED @
    R@ _O2S.RECORD R@ _O2S.RECORD-U @
    R@ _O2S.VAULT @ CVAULT-REPLACE
    R@ _O2S.OP-STATUS !
    R@ _O2S.OP-GENERATION !
    R@ _O2S.OP-STATUS @ DUP CVAULT-S-OK <> IF
        R@ _O2S-MARK-VAULT-RESULT R> DROP EXIT
    THEN
    DROP
    R@ _O2S.OP-GENERATION @ R@ _O2S.GENERATION !
    R@ _O2S.RESERVED1 @ R@ _O2S.PHASE !
    R> DROP O2SESSION-S-OK ;

: _O2S-REFRESH-TRANSITION
  \ ( expected-generation required-phase new-phase session
  \   -- generation status )
    DUP >R
    R@ _O2S-OP-BEGIN ?DUP IF
        >R 2DROP 2DROP R> R> DROP
        _O2S-ZERO-GENERATION EXIT
    THEN
    DROP
    R@ _O2S-PHASE-TRANSITION
    R@ _O2S-COMPLETE-GENERATION
    R> DROP ;

: O2SESSION-REFRESH-CLAIM
  ( expected-generation session -- generation status )
    OVER 0> 0= IF
        2DROP O2SESSION-S-INVALID _O2S-ZERO-GENERATION EXIT
    THEN
    O2SESSION-PHASE-ACTIVE
    O2SESSION-PHASE-REFRESH-CLAIMED
    ROT _O2S-REFRESH-TRANSITION ;

: O2SESSION-REFRESH-ABORT
  ( expected-generation session -- generation status )
    OVER 0> 0= IF
        2DROP O2SESSION-S-INVALID _O2S-ZERO-GENERATION EXIT
    THEN
    O2SESSION-PHASE-REFRESH-CLAIMED
    O2SESSION-PHASE-ACTIVE
    ROT _O2S-REFRESH-TRANSITION ;

: O2SESSION-REFRESH-EXPOSE
  \ ( callback callback-context expected-generation session
  \   -- generation callback-result status )
    3 PICK 0= IF
        2DROP 2DROP
        O2SESSION-S-INVALID _O2S-ZERO-CALLBACK EXIT
    THEN
    1 PICK 0> 0= IF
        2DROP 2DROP
        O2SESSION-S-INVALID _O2S-ZERO-CALLBACK EXIT
    THEN
    DUP >R
    R@ _O2S-OP-BEGIN ?DUP IF
        >R 2DROP 2DROP R> R> DROP
        _O2S-ZERO-CALLBACK EXIT
    THEN
    DROP
    2 PICK R@ _O2S.CALLBACK-XT !
    OVER R@ _O2S.CALLBACK-CONTEXT !
    DUP R@ _O2S.OP-EXPECTED !
    2DROP DROP
    0 R@ _O2S.CALLBACK-RESULT !

    R@ _O2S.OP-EXPECTED @
    O2SESSION-PHASE-REFRESH-CLAIMED
    O2SESSION-PHASE-REFRESH-EXPOSED
    R@ _O2S-PHASE-TRANSITION
    DUP IF
        R@ _O2S-COMPLETE-REFRESH-CALLBACK
        R> DROP EXIT
    THEN
    DROP

    R@ _O2S-R.REFRESH R@ _O2S.OP-GRANT !
    _O2SR-H-REFRESH-U R@ _O2S-R-H@
    R@ _O2S.OP-EXPECTED !
    R@ _O2S-CALLBACK-SAFE
    R@ _O2S.CALLBACK-STATUS !
    R@ _O2S.CALLBACK-RESULT !
    R@ _O2S.CALLBACK-STATUS @
    R@ _O2S-COMPLETE-REFRESH-CALLBACK
    R> DROP ;

\ =====================================================================
\  Refresh commit, revocation, and blocked-vault recovery
\ =====================================================================

\ The scope, refresh token and ID token the next record takes: the
\ grant's when it carries one, else the loaded record's.
: _O2S-NEXT-SCOPE  ( grant session -- address length )
    OVER O2SESSION-G.FLAGS @ O2SESSION-GRANT-F-SCOPE AND IF
        DROP DUP O2SESSION-G.SCOPE-A @ SWAP O2SESSION-G.SCOPE-U @ EXIT
    THEN
    NIP DUP _O2S-R.SCOPE SWAP _O2SR-H-SCOPE-U SWAP _O2S-R-H@ ;

: _O2S-NEXT-REFRESH  ( grant session -- address length )
    OVER O2SESSION-G.FLAGS @ O2SESSION-GRANT-F-REFRESH AND IF
        DROP DUP O2SESSION-G.REFRESH-A @ SWAP O2SESSION-G.REFRESH-U @ EXIT
    THEN
    NIP DUP _O2S-R.REFRESH SWAP _O2SR-H-REFRESH-U SWAP _O2S-R-H@ ;

: _O2S-NEXT-ID  ( grant session -- address length )
    OVER O2SESSION-G.FLAGS @ O2SESSION-GRANT-F-ID AND IF
        DROP DUP O2SESSION-G.ID-A @ SWAP O2SESSION-G.ID-U @ EXIT
    THEN
    NIP DUP _O2S-R.ID SWAP _O2SR-H-ID-U SWAP _O2S-R-H@ ;

\ The next record: the grant's token type and access token, its refresh,
\ scope and ID tokens or the loaded record's, its expiry or none, ACTIVE.
: _O2S-REFRESH-APPLY  ( grant session -- status )
    >R
    _O2SR-H-FLAGS R@ _O2S-R-H@
    OVER O2SESSION-G.FLAGS @ DUP
    O2SESSION-GRANT-F-REFRESH O2SESSION-GRANT-F-SCOPE OR
    O2SESSION-GRANT-F-ID OR AND
    ROT OR O2SESSION-GRANT-F-EXPIRY INVERT AND
    SWAP O2SESSION-GRANT-F-EXPIRY AND OR R@ _O2S.OP-RESULT !
    O2SESSION-RECORD-HEADER-SIZE
    R@ _O2S.BINDING-U @ + R@ _O2S.ISSUER-U @ +
    OVER O2SESSION-G.TOKEN-TYPE-U @ +
    OVER R@ _O2S-NEXT-SCOPE NIP +
    OVER O2SESSION-G.ACCESS-U @ +
    OVER R@ _O2S-NEXT-REFRESH NIP +
    OVER R@ _O2S-NEXT-ID NIP +
    R@ _O2S-NEW-RECORD ?DUP IF NIP R> DROP EXIT THEN
    O2SESSION-PHASE-ACTIVE R@ _O2S.OP-RESULT @ R@ _O2S-NEW-HEAD!
    DUP O2SESSION-G.TOKEN-TYPE-U @ _O2SR-H-TYPE-U R@ _O2S-NEW-H!
    DUP R@ _O2S-NEXT-SCOPE NIP _O2SR-H-SCOPE-U R@ _O2S-NEW-H!
    DUP O2SESSION-G.ACCESS-U @ _O2SR-H-ACCESS-U R@ _O2S-NEW-H!
    DUP R@ _O2S-NEXT-REFRESH NIP _O2SR-H-REFRESH-U R@ _O2S-NEW-H!
    DUP R@ _O2S-NEXT-ID NIP _O2SR-H-ID-U R@ _O2S-NEW-H!
    R@ _O2S.OP-RESULT @ O2SESSION-GRANT-F-EXPIRY AND IF
        DUP O2SESSION-G.EXPIRES-AT-MS @
    ELSE
        0
    THEN _O2SR-H-EXPIRES R@ _O2S-NEW-H!
    R@ _O2S.BINDING R@ _O2S.BINDING-U @ R@ _O2S-NEW-APPEND
    R@ _O2S.ISSUER R@ _O2S.ISSUER-U @ R@ _O2S-NEW-APPEND
    DUP O2SESSION-G.TOKEN-TYPE-A @ OVER O2SESSION-G.TOKEN-TYPE-U @
        R@ _O2S-NEW-APPEND
    DUP R@ _O2S-NEXT-SCOPE R@ _O2S-NEW-APPEND
    DUP O2SESSION-G.ACCESS-A @ OVER O2SESSION-G.ACCESS-U @
        R@ _O2S-NEW-APPEND
    DUP R@ _O2S-NEXT-REFRESH R@ _O2S-NEW-APPEND
    R@ _O2S-NEXT-ID R@ _O2S-NEW-APPEND
    R@ _O2S-ADOPT-NEW
    R@ _O2S-RECORD-VALID? IF
        O2SESSION-S-OK
    ELSE
        O2SESSION-S-INTERNAL
    THEN
    R> DROP ;

: _O2S-REFRESH-COMMIT-BODY  ( session -- status )
    >R
    R@ _O2S.FLAGS @
    _O2S-F-VAULT-BLOCKED _O2S-F-REVOKED OR
    _O2S-F-CACHE-ERROR OR AND IF
        R> DROP O2SESSION-S-STATE EXIT
    THEN
    R@ _O2S.GENERATION @ R@ _O2S.OP-EXPECTED @ <> IF
        R> DROP O2SESSION-S-CONFLICT EXIT
    THEN
    R@ _O2S.PHASE @ O2SESSION-PHASE-REFRESH-EXPOSED <> IF
        R> DROP O2SESSION-S-STATE EXIT
    THEN

    R@ _O2S-LOAD ?DUP IF R> DROP EXIT THEN
    R@ _O2S.OP-GENERATION @
    R@ _O2S.OP-EXPECTED @ <> IF
        R> DROP O2SESSION-S-CONFLICT EXIT
    THEN
    _O2SR-H-PHASE R@ _O2S-R-H@
    O2SESSION-PHASE-REFRESH-EXPOSED <> IF
        R> DROP O2SESSION-S-STATE EXIT
    THEN
    R@ _O2S.OP-GRANT @ R@ _O2S-REFRESH-APPLY
    ?DUP IF R> DROP EXIT THEN

    R@ _O2S.RID R@ _O2S.OP-EXPECTED @
    R@ _O2S.RECORD R@ _O2S.RECORD-U @
    R@ _O2S.VAULT @ CVAULT-REPLACE
    R@ _O2S.OP-STATUS !
    R@ _O2S.OP-GENERATION !
    R@ _O2S.OP-STATUS @ DUP CVAULT-S-OK <> IF
        R@ _O2S-MARK-VAULT-RESULT R> DROP EXIT
    THEN
    DROP
    R@ _O2S-HYDRATE
    R> DROP ;

: O2SESSION-REFRESH-COMMIT
  ( grant expected-generation session -- generation status )
    2 PICK OVER _O2S-GRANT-STATUS ?DUP IF
        >R 2DROP DROP R> _O2S-ZERO-GENERATION EXIT
    THEN
    OVER 0> 0= IF
        2DROP DROP
        O2SESSION-S-INVALID _O2S-ZERO-GENERATION EXIT
    THEN
    DUP >R
    R@ _O2S-OP-BEGIN ?DUP IF
        >R 2DROP DROP R> R> DROP
        _O2S-ZERO-GENERATION EXIT
    THEN
    2 PICK R@ _O2S.OP-GRANT !
    OVER R@ _O2S.OP-EXPECTED !
    2DROP DROP
    R@ _O2S-REFRESH-COMMIT-BODY
    R@ _O2S-COMPLETE-GENERATION
    R> DROP ;

: O2SESSION-LOGOUT
  ( expected-generation session -- generation status )
    OVER 0> 0= IF
        2DROP O2SESSION-S-INVALID _O2S-ZERO-GENERATION EXIT
    THEN
    DUP >R
    R@ _O2S-OP-BEGIN ?DUP IF
        >R 2DROP R> R> DROP _O2S-ZERO-GENERATION EXIT
    THEN
    OVER R@ _O2S.OP-EXPECTED !
    2DROP
    R@ _O2S.OP-EXPECTED @ R@ _O2S-LOAD-EXPECTED
    ?DUP IF
        R@ _O2S-COMPLETE-GENERATION
        R> DROP EXIT
    THEN
    R@ _O2S.RID R@ _O2S.OP-EXPECTED @
    R@ _O2S.VAULT @ CVAULT-REVOKE
    R@ _O2S.OP-STATUS !
    R@ _O2S.OP-GENERATION !
    R@ _O2S.OP-STATUS @ DUP CVAULT-S-OK <> IF
        R@ _O2S-MARK-VAULT-RESULT
        R@ _O2S-COMPLETE-GENERATION
        R> DROP EXIT
    THEN
    DROP
    R@ _O2S-CLEAR-PUBLISHED
    R@ _O2S.OP-GENERATION @ R@ _O2S.GENERATION !
    R@ _O2S.FLAGS DUP @
    _O2S-F-VAULT-BLOCKED _O2S-F-CACHE-ERROR OR INVERT AND
    _O2S-F-REVOKED OR SWAP !
    O2SESSION-S-OK R@ _O2S-COMPLETE-GENERATION
    R> DROP ;

: O2SESSION-RECOVER  ( session -- generation phase status )
    DUP >R
    R@ _O2S-OP-BEGIN ?DUP IF
        R> DROP NIP _O2S-ZERO-OPEN EXIT
    THEN
    DROP
    R@ _O2S.RID R@ _O2S.VAULT @ CVAULT-RECOVER
    R@ _O2S.OP-STATUS !
    R@ _O2S.OP-RESULT !
    R@ _O2S.OP-GENERATION !

    R@ _O2S.OP-STATUS @ DUP CVAULT-S-OK = IF
        DROP
        R@ _O2S.OP-RESULT @ CVAULT-STATE-PRESENT <> IF
            O2SESSION-S-INTERNAL
            R@ _O2S-COMPLETE-OPEN R> DROP EXIT
        THEN
        R@ _O2S-LOAD
        DUP IF
            R@ _O2S-COMPLETE-OPEN R> DROP EXIT
        THEN
        DROP
        R@ _O2S-HYDRATE
        R@ _O2S-COMPLETE-OPEN R> DROP EXIT
    THEN
    R@ _O2S-MARK-VAULT-RESULT
    R@ _O2S-COMPLETE-OPEN
    R> DROP ;

\ =====================================================================
\  State inspection and nonsecret metadata borrows
\ =====================================================================

: O2SESSION-VALID?  ( session -- flag )
    _O2S-OBJECT-STATUS O2SESSION-S-OK = ;

: O2SESSION-STATE@
  ( session -- generation phase status )
    DUP >R
    R@ _O2S-OP-BEGIN ?DUP IF
        R> DROP NIP _O2S-ZERO-OPEN EXIT
    THEN
    DROP
    R@ _O2S-PUBLISHED-STATUS
    R@ _O2S-COMPLETE-OPEN
    R> DROP ;

: _O2S-COMPLETE-EXPIRY
  ( status session -- expires-at-ms known? status )
    >R
    DUP O2SESSION-S-OK = IF
        R@ _O2S.EXPIRES @
        R@ _O2S.RECORD-FLAGS @
        O2SESSION-GRANT-F-EXPIRY AND 0<>
    ELSE
        0 0
    THEN
    2 PICK R@ _O2S-FINISH
    >R >R >R DROP R> R> R>
    R> DROP ;

: O2SESSION-EXPIRY@
  ( session -- expires-at-ms known? status )
    DUP >R
    R@ _O2S-OP-BEGIN ?DUP IF
        R> DROP NIP
        >R 0 0 R> EXIT
    THEN
    DROP
    R@ _O2S-PUBLISHED-STATUS
    R@ _O2S-COMPLETE-EXPIRY
    R> DROP ;

: O2SESSION-EXPIRED?
  ( now-ms session -- expired? known? status )
    >R
    DUP 0< IF
        DROP R> DROP 0 0 O2SESSION-S-INVALID EXIT
    THEN
    R@ O2SESSION-EXPIRY@
    DUP IF
        >R 2DROP DROP
        0 0 R> R> DROP EXIT
    THEN
    DROP
    DUP 0= IF
        DROP 2DROP
        R> DROP 0 0 O2SESSION-S-OK EXIT
    THEN
    DROP
    U< 0=
    -1 O2SESSION-S-OK
    R> DROP ;

: _O2S-WITH-METADATA
  \ ( callback callback-context selector session
  \   -- callback-result status )
    >R
    2 PICK 0= IF
        2DROP DROP R> DROP
        0 O2SESSION-S-INVALID EXIT
    THEN
    R@ _O2S-OP-BEGIN ?DUP IF
        >R 2DROP DROP R> R> DROP
        0 SWAP EXIT
    THEN
    2 PICK R@ _O2S.CALLBACK-XT !
    1 PICK R@ _O2S.CALLBACK-CONTEXT !
    DUP R@ _O2S.OP-RESULT !
    2DROP DROP
    0 R@ _O2S.CALLBACK-RESULT !

    R@ _O2S.OP-RESULT @
    CASE
        0 OF
            R@ _O2S.RID R@ _O2S.OP-GRANT !
            RID-SIZE R@ _O2S.OP-EXPECTED !
            O2SESSION-S-OK
        ENDOF
        1 OF
            R@ _O2S.BINDING R@ _O2S.OP-GRANT !
            R@ _O2S.BINDING-U @ R@ _O2S.OP-EXPECTED !
            O2SESSION-S-OK
        ENDOF
        2 OF
            R@ _O2S.ISSUER R@ _O2S.OP-GRANT !
            R@ _O2S.ISSUER-U @ R@ _O2S.OP-EXPECTED !
            O2SESSION-S-OK
        ENDOF
        3 OF
            R@ _O2S-PUBLISHED-STATUS DUP IF
            ELSE
                DROP
                R@ _O2S.TYPE R@ _O2S.OP-GRANT !
                R@ _O2S.TYPE-U @ R@ _O2S.OP-EXPECTED !
                O2SESSION-S-OK
            THEN
        ENDOF
        4 OF
            R@ _O2S-PUBLISHED-STATUS DUP IF
            ELSE
                DROP
                R@ _O2S.SCOPE-U @ 0= IF
                    O2SESSION-S-ABSENT
                ELSE
                    R@ _O2S.SCOPE R@ _O2S.OP-GRANT !
                    R@ _O2S.SCOPE-U @ R@ _O2S.OP-EXPECTED !
                    O2SESSION-S-OK
                THEN
            THEN
        ENDOF
        O2SESSION-S-INVALID SWAP
    ENDCASE
    DUP IF
        R@ _O2S-COMPLETE-CALLBACK R> DROP EXIT
    THEN
    DROP
    R@ _O2S-CALLBACK-SAFE
    R@ _O2S.CALLBACK-STATUS !
    R@ _O2S.CALLBACK-RESULT !
    R@ _O2S.CALLBACK-STATUS @
    R@ _O2S-COMPLETE-CALLBACK
    R> DROP ;

: O2SESSION-WITH-RID
  ( callback callback-context session -- callback-result status )
    0 SWAP _O2S-WITH-METADATA ;

: O2SESSION-WITH-BINDING
  ( callback callback-context session -- callback-result status )
    1 SWAP _O2S-WITH-METADATA ;

: O2SESSION-WITH-ISSUER
  ( callback callback-context session -- callback-result status )
    2 SWAP _O2S-WITH-METADATA ;

: O2SESSION-WITH-TOKEN-TYPE
  ( callback callback-context session -- callback-result status )
    3 SWAP _O2S-WITH-METADATA ;

: O2SESSION-WITH-SCOPE
  ( callback callback-context session -- callback-result status )
    4 SWAP _O2S-WITH-METADATA ;

\ =====================================================================
\  Compile-time geometry assertions
\ =====================================================================

: _O2S-GEOMETRY-ABORT  ( -- )
    ." OAuth2 session geometry mismatch" CR ABORT ;

1 CELLS 8 <> [IF]
    _O2S-GEOMETRY-ABORT
[THEN]

_O2SG-FLAGS 8 + O2SESSION-GRANT-SIZE <> [IF]
    _O2S-GEOMETRY-ABORT
[THEN]

_O2SR-H-RESERVED1 8 + O2SESSION-RECORD-HEADER-SIZE <> [IF]
    _O2S-GEOMETRY-ABORT
[THEN]

_O2S-GUARD GUARD-SPIN-SIZE + _O2S-HEADER-SIZE <> [IF]
    _O2S-GEOMETRY-ABORT
[THEN]

_O2S-TOKENS OAUTH2-TOKEN-SET-SIZE +
    OAUTH2-SESSION-SIZE <> [IF]
    _O2S-GEOMETRY-ABORT
[THEN]
