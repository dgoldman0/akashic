\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  credential.f - In-memory credential ownership
\ =====================================================================
\  Credentials are opaque secret containers. Callers may replace, clear, or
\  borrow a credential through a callback; there is deliberately no pointer
\  getter. This module does not persist, encrypt, prompt for, or transmit data.
\  Each secret lives in a buffer of exactly its length, so only memory
\  bounds it, and every buffer a secret leaves is zeroed before it is freed.
\  SET allocates, which KDOS does on core 0.
\ =====================================================================

PROVIDED akashic-credential

0 CONSTANT CRED-STATE-EMPTY
1 CONSTANT CRED-STATE-PRESENT

0 CONSTANT CRED-S-OK
1 CONSTANT CRED-S-INVALID
2 CONSTANT CRED-S-NOMEM        \ memory cannot hold the secret
3 CONSTANT CRED-S-ABSENT
4 CONSTANT CRED-S-OVERLAP
5 CONSTANT CRED-S-CALLBACK
6 CONSTANT CRED-S-PLATFORM     \ SET ran on a core other than core 0

 0 CONSTANT _CRED-STATE
 8 CONSTANT _CRED-LENGTH
16 CONSTANT _CRED-GENERATION
24 CONSTANT _CRED-FLAGS
32 CONSTANT _CRED-USES
40 CONSTANT _CRED-LAST-STATUS
48 CONSTANT _CRED-SECRET    \ the secret's buffer, or 0
56 CONSTANT CREDENTIAL-SIZE

: CRED.STATE       ( credential -- a ) _CRED-STATE + ;
: CRED.LENGTH      ( credential -- a ) _CRED-LENGTH + ;
: CRED.GENERATION  ( credential -- a ) _CRED-GENERATION + ;
: CRED.FLAGS       ( credential -- a ) _CRED-FLAGS + ;
: CRED.USES        ( credential -- a ) _CRED-USES + ;
: CRED.LAST-STATUS ( credential -- a ) _CRED-LAST-STATUS + ;
: _CRED-SECRET-A   ( credential -- a ) _CRED-SECRET + @ ;

\ Zeroes the secret's buffer over its length, frees it, and leaves none.
: _CRED-WIPE  ( credential -- )
    DUP _CRED-SECRET-A ?DUP IF
        DUP 2 PICK CRED.LENGTH @ 0 FILL FREE
    THEN
    0 OVER _CRED-SECRET + ! 0 SWAP CRED.LENGTH ! ;

: CRED-INIT  ( credential -- )
    CREDENTIAL-SIZE 0 FILL ;

: CRED-NEW  ( -- credential ior )
    CREDENTIAL-SIZE ALLOCATE
    DUP IF EXIT THEN
    DROP DUP CRED-INIT 0 ;

: CRED-FREE  ( credential -- )
    ?DUP IF DUP _CRED-WIPE DUP CREDENTIAL-SIZE 0 FILL FREE THEN ;

: CRED-PRESENT?  ( credential -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    CRED.STATE @ CRED-STATE-PRESENT = ;

VARIABLE _CREDR-P

: _CRED-RESULT  ( status credential -- status )
    _CREDR-P ! DUP _CREDR-P @ CRED.LAST-STATUS ! ;

VARIABLE _CREDS-A
VARIABLE _CREDS-U
VARIABLE _CREDS-P

\ A source may be the credential's own secret, which SET copies before it
\ frees it, but not the descriptor.
: _CRED-SOURCE-OVERLAP?  ( -- flag )
    _CREDS-A @ _CREDS-P @ CREDENTIAL-SIZE + <
    _CREDS-A @ _CREDS-U @ + _CREDS-P @ > AND ;

: CRED-SET  ( source length credential -- status )
    _CREDS-P ! _CREDS-U ! _CREDS-A !
    _CREDS-P @ 0= IF CRED-S-INVALID EXIT THEN
    _CREDS-A @ 0= _CREDS-U @ 0> 0= OR IF
        CRED-S-INVALID _CREDS-P @ _CRED-RESULT EXIT
    THEN
    _CRED-SOURCE-OVERLAP? IF CRED-S-OVERLAP _CREDS-P @ _CRED-RESULT EXIT THEN
    COREID IF CRED-S-PLATFORM _CREDS-P @ _CRED-RESULT EXIT THEN
    _CREDS-U @ ALLOCATE IF
        DROP CRED-S-NOMEM _CREDS-P @ _CRED-RESULT EXIT
    THEN
    _CREDS-A @ OVER _CREDS-U @ CMOVE
    _CREDS-P @ _CRED-WIPE
    _CREDS-P @ _CRED-SECRET + !
    _CREDS-U @ _CREDS-P @ CRED.LENGTH !
    CRED-STATE-PRESENT _CREDS-P @ CRED.STATE !
    1 _CREDS-P @ CRED.GENERATION +!
    CRED-S-OK _CREDS-P @ _CRED-RESULT ;

: CRED-CLEAR  ( credential -- )
    DUP 0= IF DROP EXIT THEN
    DUP _CRED-WIPE
    DUP CRED-STATE-EMPTY SWAP CRED.STATE !
    DUP CRED-S-OK SWAP CRED.LAST-STATUS !
    1 SWAP CRED.GENERATION +! ;

VARIABLE _CREDW-P
VARIABLE _CREDW-XT
VARIABLE _CREDW-CONTEXT
VARIABLE _CREDW-RESULT

: _CRED-WITH-INNER  ( -- )
    _CREDW-P @ _CRED-SECRET-A _CREDW-P @ CRED.LENGTH @
    _CREDW-CONTEXT @ _CREDW-XT @ EXECUTE _CREDW-RESULT ! ;

: CRED-WITH  ( callback context credential -- status )
    _CREDW-P ! _CREDW-CONTEXT ! _CREDW-XT !
    _CREDW-P @ 0= IF CRED-S-INVALID EXIT THEN
    _CREDW-P @ CRED-PRESENT? 0= IF
        CRED-S-ABSENT _CREDW-P @ _CRED-RESULT EXIT
    THEN
    0 _CREDW-RESULT !
    1 _CREDW-P @ CRED.USES +!
    ['] _CRED-WITH-INNER CATCH IF
        CRED-S-CALLBACK _CREDW-P @ _CRED-RESULT EXIT
    THEN
    _CREDW-RESULT @ _CREDW-P @ _CRED-RESULT ;

\ The descriptor owns persistent secret bytes, but callback scratch is shared.
\ Cooperative callers may switch between calls; preemptive callers must
\ serialize mutation and CRED-WITH.
