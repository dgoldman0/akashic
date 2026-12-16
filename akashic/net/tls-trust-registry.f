\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  tls-trust-registry.f - One composed machine TLS trust bundle
\ =====================================================================
\  Trusted boot code registers contribution emitters.  The machine owner
\  invokes every emitter into one MPTA version 2 image, grown to what they
\  contribute, and loads KDOS exactly once before external I/O is exposed.
\  There is deliberately no thaw or live-update path, and ordinary applet
\  code never receives the active builder.
\
\  Two kinds of record reach the builder.  MTRUST-ANCHOR+ adds a scoped
\  anchor, a private root that binds the hosts its scope names.
\  MTRUST-WEB-ROOTS+ adds the global root set, only as the exact bundle
\  whose SHA-256 web-roots/web-roots-pin.f pins: the roots NSS trusts for
\  TLS servers, generated from NSS's certdata.txt with Mozilla's distrust
\  dates and NSS's imposed name constraints.  No other path adds a global
\  anchor.
\ =====================================================================

PROVIDED akashic-net-tls-trust-registry

REQUIRE ../math/sha3.f
REQUIRE ../math/sha256.f
REQUIRE ../utils/memory-span.f
REQUIRE web-roots/web-roots-pin.f

0 CONSTANT MTRUST-S-OK
1 CONSTANT MTRUST-S-INVALID
2 CONSTANT MTRUST-S-FROZEN
3 CONSTANT MTRUST-S-CONFLICT
4 CONSTANT MTRUST-S-CAPACITY
5 CONSTANT MTRUST-S-CONTRIBUTOR
6 CONSTANT MTRUST-S-PLATFORM
7 CONSTANT MTRUST-S-DIVERGED
8 CONSTANT MTRUST-S-STATE

-4201 CONSTANT MTRUST-D-EMITTER-STACK
-4202 CONSTANT MTRUST-D-EMITTER-BUILDER

0 CONSTANT MTRUST-STATE-OPEN
1 CONSTANT MTRUST-STATE-BUILDING
2 CONSTANT MTRUST-STATE-FROZEN
3 CONSTANT MTRUST-STATE-FAILED

96 CONSTANT MTRUST-CONTRIBUTOR-ID-CAPACITY
18 CONSTANT _MTRUST-RECORD-HEADER      \ flags, scope, constraints, cert, date
4096 CONSTANT _MTRUST-FIRST-CAPACITY   \ grows by doubling

0x4252544D CONSTANT _MTRUST-BUILDER-MAGIC  \ "MTRB" in memory

  0 CONSTANT _MTC-ID-U
  8 CONSTANT _MTC-EMIT-XT
 16 CONSTANT _MTC-CONTEXT
 24 CONSTANT _MTC-ID
120 CONSTANT _MTC-SIZE

: _MTC.ID-U     ( contributor -- a ) _MTC-ID-U + ;
: _MTC.EMIT-XT  ( contributor -- a ) _MTC-EMIT-XT + ;
: _MTC.CONTEXT  ( contributor -- a ) _MTC-CONTEXT + ;
: _MTC.ID       ( contributor -- a ) _MTC-ID + ;

 0 CONSTANT _MTB-MAGIC
 8 CONSTANT _MTB-BUFFER
16 CONSTANT _MTB-CAPACITY
24 CONSTANT _MTB-POSITION
32 CONSTANT _MTB-COUNT
40 CONSTANT MTRUST-BUILDER-SIZE

: _MTB.MAGIC     ( builder -- a ) _MTB-MAGIC + ;
: _MTB.BUFFER    ( builder -- a ) _MTB-BUFFER + ;
: _MTB.CAPACITY  ( builder -- a ) _MTB-CAPACITY + ;
: _MTB.POSITION  ( builder -- a ) _MTB-POSITION + ;
: _MTB.COUNT     ( builder -- a ) _MTB-COUNT + ;

CREATE _MTRUST-BUILDER MTRUST-BUILDER-SIZE ALLOT
CREATE _MTRUST-DIGEST 32 ALLOT
CREATE _MTRUST-ROOTS-DIGEST 32 ALLOT

_MTRUST-BUILDER MTRUST-BUILDER-SIZE 0 FILL

VARIABLE _MTRUST-STATE
VARIABLE _MTRUST-CONTRIBUTORS        \ the table, grown by doubling
VARIABLE _MTRUST-CONTRIBUTOR-CAP
VARIABLE _MTRUST-CONTRIBUTOR-N
VARIABLE _MTRUST-GENERATION
VARIABLE _MTRUST-ANCHOR-N
VARIABLE _MTRUST-LAST-STATUS
VARIABLE _MTRUST-LAST-DETAIL
VARIABLE _MTRUST-BUFFER
VARIABLE _MTRUST-ROOTS-IN            \ the root set joined this build

MTRUST-STATE-OPEN _MTRUST-STATE !
0 _MTRUST-CONTRIBUTORS !
0 _MTRUST-CONTRIBUTOR-CAP !
0 _MTRUST-CONTRIBUTOR-N !
0 _MTRUST-GENERATION !
0 _MTRUST-ANCHOR-N !
MTRUST-S-OK _MTRUST-LAST-STATUS !
0 _MTRUST-LAST-DETAIL !
0 _MTRUST-BUFFER !
0 _MTRUST-ROOTS-IN !

: MTRUST-STATE@       ( -- state ) _MTRUST-STATE @ ;
: MTRUST-FROZEN?      ( -- flag ) MTRUST-STATE@ MTRUST-STATE-FROZEN = ;
: MTRUST-GENERATION@  ( -- generation ) _MTRUST-GENERATION @ ;
: MTRUST-COUNT@       ( -- count ) _MTRUST-ANCHOR-N @ ;
: MTRUST-LAST-STATUS@ ( -- status ) _MTRUST-LAST-STATUS @ ;
: MTRUST-LAST-DETAIL@ ( -- detail ) _MTRUST-LAST-DETAIL @ ;

: _MTRUST-CONTRIBUTOR@  ( index -- contributor )
    _MTC-SIZE * _MTRUST-CONTRIBUTORS @ + ;

VARIABLE _MTRR-ID-A
VARIABLE _MTRR-ID-U
VARIABLE _MTRR-EMIT-XT
VARIABLE _MTRR-CONTEXT
VARIABLE _MTRR-NEW

: _MTRR-ID-MATCH?  ( contributor -- flag )
    DUP _MTC.ID-U @ _MTRR-ID-U @ <> IF DROP 0 EXIT THEN
    DUP _MTC.ID SWAP _MTC.ID-U @
    _MTRR-ID-A @ _MTRR-ID-U @ COMPARE 0= ;

\ Room for one more contributor: the table doubles, from eight.
: _MTRR-ROOM  ( -- status )
    _MTRUST-CONTRIBUTOR-N @ _MTRUST-CONTRIBUTOR-CAP @ < IF
        MTRUST-S-OK EXIT
    THEN
    _MTRUST-CONTRIBUTOR-CAP @ 2* 8 MAX
    DUP _MTC-SIZE * ALLOCATE IF 2DROP MTRUST-S-CAPACITY EXIT THEN
    _MTRR-NEW !
    _MTRUST-CONTRIBUTORS @ ?DUP IF
        DUP _MTRR-NEW @ _MTRUST-CONTRIBUTOR-N @ _MTC-SIZE * CMOVE FREE
    THEN
    _MTRR-NEW @ _MTRUST-CONTRIBUTORS !
    _MTRUST-CONTRIBUTOR-CAP !
    MTRUST-S-OK ;

\ Register one trusted preboot emitter.  Repeating the same ID, callback,
\ and context is idempotent; reusing an ID for different code is rejected.
\ emit-xt has stack effect ( builder context -- status ).
: MTRUST-REGISTER  ( id-a id-u emit-xt context -- status )
    _MTRR-CONTEXT ! _MTRR-EMIT-XT ! _MTRR-ID-U ! _MTRR-ID-A !
    COREID IF MTRUST-S-INVALID EXIT THEN
    _MTRUST-STATE @ MTRUST-STATE-OPEN <> IF
        _MTRUST-STATE @ MTRUST-STATE-FROZEN = IF
            MTRUST-S-FROZEN
        ELSE
            MTRUST-S-STATE
        THEN EXIT
    THEN
    _MTRR-ID-A @ 0= _MTRR-ID-U @ 0> 0= OR
    _MTRR-ID-U @ MTRUST-CONTRIBUTOR-ID-CAPACITY > OR
    _MTRR-EMIT-XT @ 0= OR IF MTRUST-S-INVALID EXIT THEN
    _MTRUST-CONTRIBUTOR-N @ 0 ?DO
        I _MTRUST-CONTRIBUTOR@ DUP _MTRR-ID-MATCH? IF
            DUP _MTC.EMIT-XT @ _MTRR-EMIT-XT @ =
            SWAP _MTC.CONTEXT @ _MTRR-CONTEXT @ = AND IF
                MTRUST-S-OK
            ELSE
                MTRUST-S-CONFLICT
            THEN
            UNLOOP EXIT
        THEN
        DROP
    LOOP
    _MTRR-ROOM ?DUP IF EXIT THEN
    _MTRUST-CONTRIBUTOR-N @ _MTRUST-CONTRIBUTOR@ >R
    _MTRR-ID-U @ R@ _MTC.ID-U !
    _MTRR-EMIT-XT @ R@ _MTC.EMIT-XT !
    _MTRR-CONTEXT @ R@ _MTC.CONTEXT !
    _MTRR-ID-A @ R@ _MTC.ID _MTRR-ID-U @ CMOVE
    R> DROP
    1 _MTRUST-CONTRIBUTOR-N +!
    MTRUST-S-OK ;

: _MTR-BE16@  ( addr -- u )
    DUP C@ 8 LSHIFT SWAP 1+ C@ OR ;

: _MTR-BE32@  ( addr -- u )
    DUP C@ 24 LSHIFT OVER 1+ C@ 16 LSHIFT OR
    OVER 2 + C@ 8 LSHIFT OR SWAP 3 + C@ OR ;

VARIABLE _MTR-BE64-A
: _MTR-BE64@  ( addr -- u )
    _MTR-BE64-A ! 0
    8 0 DO 8 LSHIFT _MTR-BE64-A @ I + C@ OR LOOP ;

\ The length of the record at addr, from its header.
: _MTR-RECORD-U  ( addr -- u )
    DUP 2 + _MTR-BE16@ OVER 4 + _MTR-BE16@ +
    SWAP 6 + _MTR-BE32@ + _MTRUST-RECORD-HEADER + ;

: _MTB-INIT  ( buffer capacity builder -- )
    >R
    _MTRUST-BUILDER-MAGIC R@ _MTB.MAGIC !
    R@ _MTB.CAPACITY ! R@ _MTB.BUFFER !
    16 R@ _MTB.POSITION !
    0 R@ _MTB.COUNT !
    R@ _MTB.BUFFER @ 16 0 FILL
    R> DROP ;

: _MTB-FINI  ( builder -- )
    MTRUST-BUILDER-SIZE 0 FILL ;

VARIABLE _MTBR-NEED
VARIABLE _MTBR-NEW
VARIABLE _MTBR-CAP

\ Room for need more bytes: the buffer doubles, or grows to the need.
: _MTB-ROOM  ( need builder -- status )
    >R
    R@ _MTB.POSITION @ + DUP _MTBR-NEED !
    R@ _MTB.CAPACITY @ <= IF R> DROP MTRUST-S-OK EXIT THEN
    R@ _MTB.CAPACITY @ 2* _MTBR-NEED @ MAX _MTBR-CAP !
    _MTBR-CAP @ ALLOCATE IF DROP R> DROP MTRUST-S-CAPACITY EXIT THEN
    _MTBR-NEW !
    R@ _MTB.BUFFER @ _MTBR-NEW @ R@ _MTB.POSITION @ CMOVE
    R@ _MTB.BUFFER @ FREE
    _MTBR-NEW @ DUP R@ _MTB.BUFFER ! _MTRUST-BUFFER !
    _MTBR-CAP @ R> _MTB.CAPACITY !
    MTRUST-S-OK ;

: _MTB-C,  ( byte builder -- )
    DUP >R _MTB.BUFFER @ R@ _MTB.POSITION @ + C!
    1 R> _MTB.POSITION +! ;

: _MTB-U16,  ( value builder -- )
    >R
    DUP 8 RSHIFT 255 AND R@ _MTB-C,
    255 AND R> _MTB-C, ;

: _MTB-U32,  ( value builder -- )
    >R
    DUP 24 RSHIFT 255 AND R@ _MTB-C,
    DUP 16 RSHIFT 255 AND R@ _MTB-C,
    DUP 8 RSHIFT 255 AND R@ _MTB-C,
    255 AND R> _MTB-C, ;

: _MTB-U64,  ( value builder -- )
    >R
    DUP 32 RSHIFT R@ _MTB-U32,
    0xFFFFFFFF AND R> _MTB-U32, ;

VARIABLE _MTBB-A
VARIABLE _MTBB-U
VARIABLE _MTBB-B

: _MTB-BYTES,  ( addr len builder -- )
    _MTBB-B ! _MTBB-U ! _MTBB-A !
    _MTBB-A @ _MTBB-B @ _MTB.BUFFER @
    _MTBB-B @ _MTB.POSITION @ + _MTBB-U @ CMOVE
    _MTBB-U @ _MTBB-B @ _MTB.POSITION +! ;

VARIABLE _MTRD-A1
VARIABLE _MTRD-U1
VARIABLE _MTRD-A2
VARIABLE _MTRD-U2

: _MTR-ASCII-LOWER  ( c -- c' )
    DUP 65 >= OVER 90 <= AND IF 32 + THEN ;

: _MTR-DNS-IEQUAL?  ( a1 u1 a2 u2 -- flag )
    _MTRD-U2 ! _MTRD-A2 ! _MTRD-U1 ! _MTRD-A1 !
    _MTRD-U1 @ _MTRD-U2 @ <> IF 0 EXIT THEN
    _MTRD-U1 @ 0 ?DO
        _MTRD-A1 @ I + C@ _MTR-ASCII-LOWER
        _MTRD-A2 @ I + C@ _MTR-ASCII-LOWER <> IF
            0 UNLOOP EXIT
        THEN
    LOOP
    -1 ;

VARIABLE _MTBV-BUILDER
VARIABLE _MTBV-POS
VARIABLE _MTBV-END

\ The builder's metadata and every record it holds are in bounds.
: _MTB-STRUCTURE?  ( builder -- flag )
    _MTBV-BUILDER !
    _MTBV-BUILDER @ _MTB.BUFFER @ 0= IF 0 EXIT THEN
    _MTBV-BUILDER @ _MTB.POSITION @
    DUP 16 < SWAP _MTBV-BUILDER @ _MTB.CAPACITY @ > OR IF 0 EXIT THEN
    _MTBV-BUILDER @ _MTB.COUNT @ DUP 0< SWAP 65535 > OR IF 0 EXIT THEN
    _MTBV-BUILDER @ _MTB.BUFFER @ DUP 16 + _MTBV-POS !
    _MTBV-BUILDER @ _MTB.POSITION @ + _MTBV-END !
    _MTBV-BUILDER @ _MTB.COUNT @ 0 ?DO
        _MTBV-END @ _MTBV-POS @ - _MTRUST-RECORD-HEADER < IF
            0 UNLOOP EXIT
        THEN
        _MTBV-POS @ _MTR-BE16@ TTAF-SUBDOMAINS INVERT AND IF
            0 UNLOOP EXIT
        THEN
        _MTBV-POS @ 2 + _MTR-BE16@ 253 > IF 0 UNLOOP EXIT THEN
        _MTBV-POS @ 6 + _MTR-BE32@ DUP 1 < SWAP 8192 > OR IF
            0 UNLOOP EXIT
        THEN
        _MTBV-POS @ _MTR-RECORD-U
        DUP _MTBV-END @ _MTBV-POS @ - > IF DROP 0 UNLOOP EXIT THEN
        _MTBV-POS +!
    LOOP
    _MTBV-POS @ _MTBV-END @ = ;

: _MTRUST-ACTIVE-BUILDER?  ( -- flag )
    _MTRUST-STATE @ MTRUST-STATE-BUILDING <> IF 0 EXIT THEN
    _MTRUST-BUILDER _MTB.MAGIC @ _MTRUST-BUILDER-MAGIC <> IF
        0 EXIT
    THEN
    _MTRUST-BUILDER _MTB.BUFFER @ _MTRUST-BUFFER @ <> IF 0 EXIT THEN
    _MTRUST-BUILDER _MTB-STRUCTURE? ;

\ The builder argument is the active builder of a composition in progress.
: _MTRUST-BUILDER-OK?  ( builder -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    _MTRUST-BUILDER <> IF 0 EXIT THEN
    _MTRUST-ACTIVE-BUILDER? ;

VARIABLE _MTBD-CERT-A
VARIABLE _MTBD-CERT-U
VARIABLE _MTBD-SCOPE-A
VARIABLE _MTBD-SCOPE-U
VARIABLE _MTBD-FLAGS
VARIABLE _MTBD-POS

\ A scoped record with the same flags, scope (ignoring ASCII case) and
\ certificate bytes is already in the builder.
: _MTB-EXACT-DUPLICATE?  ( cert-a cert-u scope-a scope-u flags builder -- flag )
    >R _MTBD-FLAGS ! _MTBD-SCOPE-U ! _MTBD-SCOPE-A !
    _MTBD-CERT-U ! _MTBD-CERT-A !
    R@ _MTB.BUFFER @ 16 + _MTBD-POS !
    R> _MTB.COUNT @ 0 ?DO
        _MTBD-POS @ _MTR-BE16@ _MTBD-FLAGS @ =
        _MTBD-POS @ 2 + _MTR-BE16@ _MTBD-SCOPE-U @ = AND
        _MTBD-POS @ 6 + _MTR-BE32@ _MTBD-CERT-U @ = AND IF
            _MTBD-POS @ _MTRUST-RECORD-HEADER + _MTBD-SCOPE-U @
            _MTBD-SCOPE-A @ _MTBD-SCOPE-U @ _MTR-DNS-IEQUAL? IF
                _MTBD-POS @ _MTRUST-RECORD-HEADER + _MTBD-SCOPE-U @ +
                _MTBD-POS @ 4 + _MTR-BE16@ +
                _MTBD-CERT-U @ _MTBD-CERT-A @ _MTBD-CERT-U @ COMPARE 0= IF
                    -1 UNLOOP EXIT
                THEN
            THEN
        THEN
        _MTBD-POS @ _MTR-RECORD-U _MTBD-POS +!
    LOOP
    0 ;

VARIABLE _MTBA-CERT-A
VARIABLE _MTBA-CERT-U
VARIABLE _MTBA-SCOPE-A
VARIABLE _MTBA-SCOPE-U
VARIABLE _MTBA-FLAGS
VARIABLE _MTBA-BUILDER

\ Append one scoped anchor, a private root that binds the hosts its scope
\ names, to the active builder.  This performs bounded structural checks;
\ KDOS remains the authoritative X.509/CA validator at the single final
\ load boundary.
: MTRUST-ANCHOR+  ( cert-a cert-u scope-a scope-u flags builder -- status )
    _MTBA-BUILDER ! _MTBA-FLAGS ! _MTBA-SCOPE-U ! _MTBA-SCOPE-A !
    _MTBA-CERT-U ! _MTBA-CERT-A !
    _MTBA-BUILDER @ _MTRUST-BUILDER-OK? 0= IF MTRUST-S-INVALID EXIT THEN
    _MTBA-CERT-A @ 0= _MTBA-CERT-U @ 128 < OR
    _MTBA-CERT-U @ 8192 > OR IF MTRUST-S-INVALID EXIT THEN
    _MTBA-SCOPE-A @ 0= _MTBA-SCOPE-U @ 0> 0= OR
    _MTBA-SCOPE-U @ 253 > OR IF MTRUST-S-INVALID EXIT THEN
    _MTBA-FLAGS @ TTAF-SUBDOMAINS INVERT AND IF MTRUST-S-INVALID EXIT THEN
    _MTBA-SCOPE-A @ _MTBA-SCOPE-U @ 0 DNS-NAME-VALID? 0=
    IF MTRUST-S-INVALID EXIT THEN
    _MTBA-BUILDER @ _MTB.COUNT @ 65535 >= IF MTRUST-S-CAPACITY EXIT THEN
    _MTBA-CERT-A @ _MTBA-CERT-U @
    _MTBA-SCOPE-A @ _MTBA-SCOPE-U @ _MTBA-FLAGS @ _MTBA-BUILDER @
    _MTB-EXACT-DUPLICATE? IF MTRUST-S-CONFLICT EXIT THEN
    _MTRUST-RECORD-HEADER _MTBA-SCOPE-U @ + _MTBA-CERT-U @ +
    _MTBA-BUILDER @ _MTB-ROOM ?DUP IF EXIT THEN
    _MTBA-FLAGS @ _MTBA-BUILDER @ _MTB-U16,
    _MTBA-SCOPE-U @ _MTBA-BUILDER @ _MTB-U16,
    0 _MTBA-BUILDER @ _MTB-U16,
    _MTBA-CERT-U @ _MTBA-BUILDER @ _MTB-U32,
    0 _MTBA-BUILDER @ _MTB-U64,
    _MTBA-SCOPE-A @ _MTBA-SCOPE-U @ _MTBA-BUILDER @ _MTB-BYTES,
    _MTBA-CERT-A @ _MTBA-CERT-U @ _MTBA-BUILDER @ _MTB-BYTES,
    1 _MTBA-BUILDER @ _MTB.COUNT +!
    MTRUST-S-OK ;

\ =====================================================================
\  The global root set
\ =====================================================================
\  MTRUST-WEB-ROOTS+ ( bundle-a bundle-u builder -- status ) adds the
\  pinned root set's records, once per composition: the bundle must be
\  exactly WEB-ROOTS-BYTES long, hash to WEB-ROOTS-SHA256, and hold
\  WEB-ROOTS-COUNT global records.  The caller keeps the bytes in place
\  for the call.

VARIABLE _MTWR-A
VARIABLE _MTWR-U
VARIABLE _MTWR-BUILDER
VARIABLE _MTWR-POS
VARIABLE _MTWR-END

\ Every record of the pinned bundle is global and in bounds.
: _MTWR-RECORDS?  ( -- flag )
    _MTWR-A @ 16 + _MTWR-POS !
    _MTWR-A @ _MTWR-U @ + _MTWR-END !
    WEB-ROOTS-COUNT 0 ?DO
        _MTWR-END @ _MTWR-POS @ - _MTRUST-RECORD-HEADER < IF
            0 UNLOOP EXIT
        THEN
        _MTWR-POS @ _MTR-BE16@ _MTWR-POS @ 2 + _MTR-BE16@ OR IF
            0 UNLOOP EXIT
        THEN
        _MTWR-POS @ _MTR-RECORD-U
        DUP _MTWR-END @ _MTWR-POS @ - > IF DROP 0 UNLOOP EXIT THEN
        _MTWR-POS +!
    LOOP
    _MTWR-POS @ _MTWR-END @ = ;

: MTRUST-WEB-ROOTS+  ( bundle-a bundle-u builder -- status )
    _MTWR-BUILDER ! _MTWR-U ! _MTWR-A !
    COREID IF MTRUST-S-INVALID EXIT THEN
    _MTWR-BUILDER @ _MTRUST-BUILDER-OK? 0= IF MTRUST-S-INVALID EXIT THEN
    _MTRUST-ROOTS-IN @ IF MTRUST-S-CONFLICT EXIT THEN
    _MTWR-A @ 0= _MTWR-U @ WEB-ROOTS-BYTES <> OR IF
        MTRUST-S-INVALID EXIT
    THEN
    _MTWR-A @ _MTWR-U @ MSPAN-NONWRAPPING? 0= IF MTRUST-S-INVALID EXIT THEN
    _MTWR-A @ _MTWR-U @ _MTRUST-ROOTS-DIGEST SHA256-HASH IF
        MTRUST-S-PLATFORM EXIT
    THEN
    _MTRUST-ROOTS-DIGEST 32 WEB-ROOTS-SHA256 32 COMPARE IF
        MTRUST-S-INVALID EXIT
    THEN
    _MTWR-A @ 4 + _MTR-BE16@ TLS-TRUST-FORMAT <>
    _MTWR-A @ 6 + _MTR-BE16@ WEB-ROOTS-COUNT <> OR IF
        MTRUST-S-INVALID EXIT
    THEN
    _MTRUST-BUILDER _MTB.COUNT @ WEB-ROOTS-COUNT + 65535 > IF
        MTRUST-S-CAPACITY EXIT
    THEN
    _MTWR-RECORDS? 0= IF MTRUST-S-INVALID EXIT THEN
    _MTWR-U @ 16 - _MTWR-BUILDER @ _MTB-ROOM ?DUP IF EXIT THEN
    _MTWR-A @ 16 + _MTWR-U @ 16 - _MTWR-BUILDER @ _MTB-BYTES,
    WEB-ROOTS-COUNT _MTWR-BUILDER @ _MTB.COUNT +!
    -1 _MTRUST-ROOTS-IN !
    MTRUST-S-OK ;

VARIABLE _MTRCE-CONTRIBUTOR
VARIABLE _MTRCE-STATUS
VARIABLE _MTRCE-IOR
VARIABLE _MTRCE-DEPTH

: _MTR-CALL-EMITTER-INNER  ( -- )
    _MTRUST-BUILDER
    _MTRCE-CONTRIBUTOR @ _MTC.CONTEXT @
    _MTRCE-CONTRIBUTOR @ _MTC.EMIT-XT @ EXECUTE
    _MTRCE-STATUS ! ;

\ Runs a contributor's emitter under CATCH and repairs the stack after it
\ by design: cells an emitter leaves are dropped down to the depth measured
\ before the call, so callers see ( contributor -- status ) while the
\ body's own depth follows what the emitter left, which no fixed effect
\ can state.
: _MTR-CALL-EMITTER  ( contributor -- status )
    _MTRCE-CONTRIBUTOR !
    DEPTH _MTRCE-DEPTH !
    MTRUST-S-CONTRIBUTOR _MTRCE-STATUS !
    ['] _MTR-CALL-EMITTER-INNER CATCH _MTRCE-IOR !
    DEPTH _MTRCE-DEPTH @ <> IF
        BEGIN DEPTH _MTRCE-DEPTH @ > WHILE DROP REPEAT
        MTRUST-D-EMITTER-STACK _MTRUST-LAST-DETAIL !
        MTRUST-S-CONTRIBUTOR EXIT
    THEN
    _MTRCE-IOR @ ?DUP IF
        _MTRUST-LAST-DETAIL ! MTRUST-S-CONTRIBUTOR EXIT
    THEN
    _MTRCE-STATUS @ DUP IF
        _MTRUST-LAST-DETAIL ! MTRUST-S-CONTRIBUTOR
    THEN ;

: _MTR-BUILD-HEADER  ( -- )
    _MTRUST-BUFFER @ >R
    77 R@ C! 80 R@ 1+ C! 84 R@ 2 + C! 65 R@ 3 + C!
    TLS-TRUST-FORMAT DUP 8 RSHIFT 255 AND R@ 4 + C! 255 AND R@ 5 + C!
    _MTRUST-BUILDER _MTB.COUNT @ DUP 8 RSHIFT 255 AND R@ 6 + C!
    255 AND R@ 7 + C!
    R@ 8 + 8 0 FILL
    R> DROP ;

: _MTR-HASH-INNER  ( -- )
    _MTRUST-BUFFER @ _MTRUST-BUILDER _MTB.POSITION @
    _MTRUST-DIGEST SHA3-256-HASH ;

VARIABLE _MTR-LOAD-STATUS
: _MTR-LOAD-INNER  ( -- )
    _MTRUST-BUFFER @ _MTRUST-BUILDER _MTB.POSITION @
    TLS-TRUST-LOAD _MTR-LOAD-STATUS ! ;

: _MTR-KDOS-MATCH?  ( -- flag )
    TLS-TRUST-VERSION @ TLS-TRUST-FORMAT =
    TLS-TRUST-COUNT @ _MTRUST-ANCHOR-N @ = AND
    TLS-TRUST-GENERATION @ _MTRUST-GENERATION @ = AND ;

: _MTR-FREEZE-BUILD  ( -- status )
    _MTRUST-BUFFER @ _MTRUST-FIRST-CAPACITY _MTRUST-BUILDER _MTB-INIT
    _MTRUST-CONTRIBUTOR-N @ 0 ?DO
        I _MTRUST-CONTRIBUTOR@ _MTR-CALL-EMITTER ?DUP IF UNLOOP EXIT THEN
        _MTRUST-ACTIVE-BUILDER? 0= IF
            MTRUST-D-EMITTER-BUILDER _MTRUST-LAST-DETAIL !
            MTRUST-S-CONTRIBUTOR UNLOOP EXIT
        THEN
    LOOP
    _MTR-BUILD-HEADER
    ['] _MTR-HASH-INNER CATCH ?DUP IF
        _MTRUST-LAST-DETAIL ! MTRUST-S-PLATFORM EXIT
    THEN
    _MTRUST-DIGEST _MTRUST-BUFFER @ 8 + 8 CMOVE
    _MTRUST-DIGEST _MTR-BE64@ _MTRUST-GENERATION !
    MTRUST-S-PLATFORM _MTR-LOAD-STATUS !
    ['] _MTR-LOAD-INNER CATCH ?DUP IF
        _MTRUST-LAST-DETAIL ! MTRUST-S-PLATFORM EXIT
    THEN
    _MTR-LOAD-STATUS @ ?DUP IF
        _MTRUST-LAST-DETAIL ! MTRUST-S-PLATFORM EXIT
    THEN
    _MTRUST-BUILDER _MTB.COUNT @ _MTRUST-ANCHOR-N !
    _MTR-KDOS-MATCH? 0= IF MTRUST-S-DIVERGED EXIT THEN
    MTRUST-STATE-FROZEN _MTRUST-STATE !
    MTRUST-S-OK ;

VARIABLE _MTR-FREEZE-RESULT

: _MTR-FREEZE-BUILD-INNER  ( -- )
    _MTR-FREEZE-BUILD _MTR-FREEZE-RESULT ! ;

\ Freeze is one-way for the machine boot.  A repeated call verifies the
\ already-loaded KDOS snapshot and never performs a replacement load.
: MTRUST-FREEZE  ( -- status )
    COREID IF MTRUST-S-INVALID EXIT THEN
    _MTRUST-STATE @ MTRUST-STATE-FROZEN = IF
        _MTR-KDOS-MATCH? IF MTRUST-S-OK ELSE MTRUST-S-DIVERGED THEN
        DUP _MTRUST-LAST-STATUS ! EXIT
    THEN
    _MTRUST-STATE @ MTRUST-STATE-OPEN <> IF
        MTRUST-S-STATE DUP _MTRUST-LAST-STATUS ! EXIT
    THEN
    MTRUST-STATE-BUILDING _MTRUST-STATE !
    0 _MTRUST-GENERATION ! 0 _MTRUST-ANCHOR-N ! 0 _MTRUST-LAST-DETAIL !
    0 _MTRUST-ROOTS-IN !
    _MTRUST-FIRST-CAPACITY ALLOCATE DUP IF
        2DROP
        TLS-TRUST-RESET
        MTRUST-STATE-FAILED _MTRUST-STATE !
        MTRUST-S-CAPACITY DUP _MTRUST-LAST-STATUS ! EXIT
    THEN
    DROP _MTRUST-BUFFER !
    MTRUST-S-PLATFORM _MTR-FREEZE-RESULT !
    ['] _MTR-FREEZE-BUILD-INNER CATCH ?DUP IF
        _MTRUST-LAST-DETAIL ! MTRUST-S-PLATFORM _MTR-FREEZE-RESULT !
    THEN
    _MTRUST-BUILDER _MTB-FINI
    _MTRUST-BUFFER @ FREE 0 _MTRUST-BUFFER !
    _MTR-FREEZE-RESULT @ DUP MTRUST-S-OK <> IF
        TLS-TRUST-RESET
        0 _MTRUST-GENERATION ! 0 _MTRUST-ANCHOR-N !
        MTRUST-STATE-FAILED _MTRUST-STATE !
    THEN
    DUP _MTRUST-LAST-STATUS ! ;
