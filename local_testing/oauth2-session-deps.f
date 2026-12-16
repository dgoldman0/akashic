\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ OAuth-session platform doubles.
\
\ Load this file before the real oauth2/token-set.f and the runner-packaged
\ oauth2/session.f bodies, with oauth2-vault-double.f after it.  It supplies
\ only the small platform contracts those sources need: checked spans,
\ deterministic guards and the RID vocabulary.  A gate whose image already
\ holds the real platform modules loads only the vault double.

PROVIDED o2session-test-deps
PROVIDED akashic-memory-span
PROVIDED akashic-caller-span
PROVIDED akashic-runtime-identity
PROVIDED akashic-guard

\ =====================================================================
\  Checked memory and caller spans
\ =====================================================================

: MSPAN-NONWRAPPING?  ( address length -- flag )
    DUP 0< IF 2DROP 0 EXIT THEN
    >R DUP R@ + SWAP U< 0= R> DROP ;

: MSPAN-OVERLAP?  ( a1 u1 a2 u2 -- flag )
    2OVER MSPAN-NONWRAPPING? 0= IF 2DROP 2DROP 0 EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP 2DROP 0 EXIT THEN
    DUP 0= IF 2DROP 2DROP 0 EXIT THEN
    2 PICK 0= IF 2DROP 2DROP 0 EXIT THEN
    2OVER + >R OVER R> U< >R
    + >R DROP R> U< R> AND ;

0 CONSTANT CALLER-SPAN-S-OK
2 CONSTANT CALLER-SPAN-S-RANGE
3 CONSTANT CALLER-SPAN-S-PROTECTED
4 CONSTANT CALLER-SPAN-S-PLATFORM

: CALLER-SPAN-STATUS-VALID?  ( status -- flag )
    DUP CALLER-SPAN-S-OK = IF DROP -1 EXIT THEN
    DUP CALLER-SPAN-S-RANGE = IF DROP -1 EXIT THEN
    DUP CALLER-SPAN-S-PROTECTED = IF DROP -1 EXIT THEN
    CALLER-SPAN-S-PLATFORM = ;

: CALLER-SPAN-STATUS  ( address length -- status )
    2DUP MSPAN-NONWRAPPING? 0= IF
        2DROP CALLER-SPAN-S-RANGE EXIT
    THEN
    DUP 0> IF
        OVER 0= IF 2DROP CALLER-SPAN-S-RANGE EXIT THEN
    THEN
    2DROP CALLER-SPAN-S-OK ;

\ =====================================================================
\  Deterministic caller-owned spinning guards
\ =====================================================================

32 CONSTANT GUARD-SPIN-SIZE
-257 CONSTANT GUARD-E-NOT-OWNER

: GUARD  ( "name" -- )
    CREATE
        0 , 0 , 0 , 0 ,
    DOES> ;

: GUARD-SPIN?  ( guard -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    24 + @ 0= ;

\ The lifecycle fixture is single-threaded.  A positive depth therefore
\ denotes recursive ownership by that one deterministic execution context.
: GUARD-TRY-ACQUIRE  ( guard -- flag )
    DUP GUARD-SPIN? 0= IF DROP 0 EXIT THEN
    DUP @ DUP 0< IF 2DROP 0 EXIT THEN
    DROP
    1 OVER +!
    DROP -1 ;

: GUARD-ACQUIRE  ( guard -- )
    DUP GUARD-TRY-ACQUIRE 0= IF
        DROP GUARD-E-NOT-OWNER THROW
    THEN
    DROP ;

: GUARD-RELEASE  ( guard -- )
    DUP 0= IF DROP GUARD-E-NOT-OWNER THROW THEN
    DUP @ 0> 0= IF DROP GUARD-E-NOT-OWNER THROW THEN
    -1 SWAP +! ;

: WITH-GUARD  ( ... xt guard -- ... )
    DUP >R GUARD-ACQUIRE
    CATCH
    R> GUARD-RELEASE
    DUP IF THROW THEN
    DROP ;

\ =====================================================================
\  RID vocabulary
\ =====================================================================

32 CONSTANT RID-SIZE

: RID-CLEAR  ( id -- )
    RID-SIZE 0 FILL ;

: RID-COPY  ( source destination -- )
    2DUP = IF 2DROP EXIT THEN
    RID-SIZE CMOVE ;

: RID=  ( first second -- flag )
    2DUP = IF 2DROP -1 EXIT THEN
    DUP 0= IF 2DROP 0 EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    SWAP RID-SIZE ROT RID-SIZE COMPARE 0= ;

: RID-ZERO?  ( id -- flag )
    DUP 0= IF DROP -1 EXIT THEN
    DUP @ 0=
    OVER 8 + @ 0= AND
    OVER 16 + @ 0= AND
    SWAP 24 + @ 0= AND ;

: RID-PRESENT?  ( id -- flag )
    RID-ZERO? 0= ;
