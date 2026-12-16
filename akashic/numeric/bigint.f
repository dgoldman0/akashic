\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Signed integers in caller storage. The signed limb count precedes the
\ magnitude, least significant limb first, with 32 value bits per cell.
\ A zero count represents zero. See docs/numeric/bigint.md.
PROVIDED akashic-numeric-bigint
REQUIRE ../utils/memory-span.f

: NBI-LIMBS  ( n -- count )  @ ABS ;
: NBI-BYTES  ( capacity -- bytes|0 )
    DUP 0x7FFFFFFFFFFFFFFF 3 RSHIFT 1- U> IF DROP 0 ELSE 1+ CELLS THEN ;
: _NBI-LIMB  ( index n -- addr )  SWAP 1+ CELLS + ;
: NBI-LIMB@  ( index n -- u )
    2DUP NBI-LIMBS U< IF _NBI-LIMB @ ELSE 2DROP 0 THEN ;
: NBI-BITS  ( n -- magnitude-bits )
    DUP NBI-LIMBS DUP 0= IF NIP EXIT THEN
    1- TUCK SWAP _NBI-LIMB @ SWAP 32 * SWAP
    BEGIN DUP WHILE 1 RSHIFT SWAP 1+ SWAP REPEAT DROP ;
: NBI-NEGATE!  ( n -- )  DUP @ NEGATE SWAP ! ;
: _NBI-SIGN!  ( negative? n -- )  SWAP IF NBI-NEGATE! ELSE DROP THEN ;
: NBI-NORMALIZE  ( n -- )
    DUP @ DUP 0< >R ABS BEGIN DUP IF 2DUP CELLS + @ 0= ELSE FALSE THEN
    WHILE 1- REPEAT R> IF NEGATE THEN SWAP ! ;

: _NBI-ROOM?  ( needed dst capacity -- flag )
    DUP NBI-BYTES DUP 0= IF 2DROP 2DROP FALSE EXIT THEN
    2 PICK OVER MSPAN-NONWRAPPING? SWAP DROP >R
    NIP U> 0= R> AND ;
: _NBI-OVERLAP?  ( src dst written-limbs -- flag )
    NBI-BYTES ROT DUP NBI-LIMBS NBI-BYTES MSPAN-OVERLAP? ;
: _NBI-COMPATIBLE?  ( src dst written-limbs -- flag )
    >R 2DUP = IF 2DROP R> DROP TRUE ELSE R> _NBI-OVERLAP? 0= THEN ;

: NBI-U!  ( unsigned dst capacity -- ok? )
    2 PICK DUP 32 RSHIFT IF DROP 2 ELSE 0<> 1 AND THEN
    DUP >R 2 PICK ROT _NBI-ROOM? 0= IF 2DROP R> DROP FALSE EXIT THEN
    R@ OVER ! R@ IF OVER 0xFFFFFFFF AND OVER CELL+ ! THEN
    R> 2 = IF SWAP 32 RSHIFT SWAP 2 CELLS + ! ELSE 2DROP THEN TRUE ;
: NBI-COPY?  ( src dst capacity -- ok? )
    2 PICK NBI-LIMBS >R R@ 2 PICK ROT _NBI-ROOM? 0= IF 2DROP R> DROP FALSE EXIT THEN
    2DUP R@ _NBI-COMPATIBLE? 0= IF 2DROP R> DROP FALSE EXIT THEN
    R> NBI-BYTES CMOVE TRUE ;

: _NBI-MAG-CMP  ( a b -- -1|0|1 )
    OVER NBI-LIMBS OVER NBI-LIMBS 2DUP <> IF
        U< IF 2DROP -1 ELSE 2DROP 1 THEN EXIT THEN DROP
    BEGIN DUP WHILE 1- DUP 3 PICK _NBI-LIMB @ OVER 3 PICK _NBI-LIMB @
        2DUP <> IF U< >R DROP 2DROP R> IF -1 ELSE 1 THEN EXIT THEN 2DROP
    REPEAT DROP 2DROP 0 ;
: NBI-CMP  ( a b -- -1|0|1 )
    2DUP @ SWAP @ SWAP 2DUP <> IF < >R 2DROP R> IF -1 ELSE 1 THEN EXIT THEN
    DROP 0< >R _NBI-MAG-CMP R> IF NEGATE THEN ;

\ A tight addition buffer needs a carry check before the first write.
: _NBI-CARRY  ( a b count -- carry )
    0 SWAP 0 ?DO I 3 PICK NBI-LIMB@ + I 2 PICK NBI-LIMB@ + 32 RSHIFT LOOP NIP NIP ;
: _NBI-ADD-MAG  ( a b dst width -- )
    DUP >R 0 SWAP 0 ?DO
        I 4 PICK NBI-LIMB@ + I 3 PICK NBI-LIMB@ +
        DUP 0xFFFFFFFF AND I 3 PICK _NBI-LIMB ! 32 RSHIFT
    LOOP ?DUP IF R@ 2 PICK _NBI-LIMB ! R> 1+ ELSE R> THEN SWAP ! 2DROP ;
: _NBI-SUB-MAG  ( larger smaller dst width -- )
    DUP >R 0 SWAP 0 ?DO
        I 4 PICK NBI-LIMB@ + I 3 PICK NBI-LIMB@ -
        DUP 0xFFFFFFFF AND I 3 PICK _NBI-LIMB ! 0<
    LOOP DROP R> OVER ! NBI-NORMALIZE 2DROP ;

\ Validate only the output extent that the operation will write. Exact
\ input aliases are safe for the digit-by-digit sum and difference.
: _NBI-OUTPUT?  ( a b dst cap width -- a b dst ok? )
    >R R@ 2 PICK ROT _NBI-ROOM? 0= IF R> DROP FALSE EXIT THEN
    2DUP R@ _NBI-COMPATIBLE? 0= IF R> DROP FALSE EXIT THEN
    2 PICK OVER R> _NBI-COMPATIBLE? ;
: _NBI-ZERO-RESULT?  ( a b dst cap -- ok? )
    0 _NBI-OUTPUT? IF 0 SWAP ! 2DROP TRUE ELSE DROP 2DROP FALSE THEN ;
: _NBI-ADD-TO?  ( a b dst cap -- ok? )
    3 PICK NBI-LIMBS 3 PICK NBI-LIMBS MAX >R
    DUP R@ U> IF R@ 1+ ELSE 3 PICK 3 PICK R@ _NBI-CARRY R@ + THEN
    _NBI-OUTPUT? IF R> _NBI-ADD-MAG TRUE ELSE DROP 2DROP R> DROP FALSE THEN ;
: _NBI-RESULT-SIGN  ( ok? dst negative? -- ok? )
    2 PICK AND IF NBI-NEGATE! ELSE DROP THEN ;
: _NBI-SUM?  ( a b dst cap subtract? -- ok? )
    3 PICK @ 0< XOR 4 PICK @ 0< OVER = IF
        >R OVER >R _NBI-ADD-TO? R> R> _NBI-RESULT-SIGN EXIT THEN
    4 PICK 4 PICK _NBI-MAG-CMP DUP 0= IF 2DROP _NBI-ZERO-RESULT? EXIT THEN
    0< IF >R 2SWAP SWAP 2SWAP ELSE DROP 3 PICK @ 0< >R THEN
    OVER >R 3 PICK NBI-LIMBS DUP >R _NBI-OUTPUT? IF R> _NBI-SUB-MAG TRUE
        ELSE DROP 2DROP R> DROP FALSE THEN R> R> _NBI-RESULT-SIGN ;
: NBI-ADD?  ( a b dst capacity -- ok? )  FALSE _NBI-SUM? ;
: NBI-SUB?  ( a b dst capacity -- ok? )  TRUE _NBI-SUM? ;

: NBI-MUL?  ( a b dst capacity -- ok? )
    3 PICK NBI-LIMBS 3 PICK NBI-LIMBS 2DUP 0= SWAP 0= OR IF
        2DROP _NBI-ZERO-RESULT? EXIT THEN
    + DUP >R _NBI-OUTPUT? 0= IF DROP 2DROP R> DROP FALSE EXIT THEN
    2DUP = 3 PICK 2 PICK = OR IF DROP 2DROP R> DROP FALSE EXIT THEN
    DUP CELL+ R@ CELLS 0 FILL R> OVER !
    2 PICK NBI-LIMBS 0 ?DO
        I 3 PICK _NBI-LIMB @ 0 3 PICK NBI-LIMBS 0 ?DO
            I 4 PICK _NBI-LIMB @ 2 PICK * +
            J I + 3 PICK _NBI-LIMB DUP @ ROT +
            DUP 0xFFFFFFFF AND ROT ! 32 RSHIFT
        LOOP I 4 PICK NBI-LIMBS + 3 PICK _NBI-LIMB ! DROP
    LOOP DUP NBI-NORMALIZE -ROT @ SWAP @ XOR 0< SWAP _NBI-SIGN! TRUE ;

\ Accumulate unsigned digits as n*k+c. A full destination is examined
\ first so that a carry past capacity leaves the original value intact.
: _NBI-SMALL-CARRY  ( k c n -- carry )
    DUP NBI-LIMBS 0 ?DO DUP I SWAP _NBI-LIMB @ 3 PICK * ROT + 32 RSHIFT SWAP LOOP DROP NIP ;
: NBI-MULADD?  ( k c n capacity -- ok? )
    2OVER OR 0xFFFFFFFF U> 2 PICK @ 0< OR IF 2DROP 2DROP FALSE EXIT THEN
    OVER @ 2 PICK 2 PICK _NBI-ROOM? 0= IF 2DROP 2DROP FALSE EXIT THEN
    2DUP SWAP @ = IF 3 PICK 3 PICK 3 PICK _NBI-SMALL-CARRY IF 2DROP 2DROP FALSE EXIT THEN THEN
    DROP >R R@ CELL+ DUP R@ @ CELLS + SWAP ?DO
        OVER I @ * + DUP 0xFFFFFFFF AND I ! 32 RSHIFT
    1 CELLS +LOOP NIP ?DUP IF R@ @ R@ _NBI-LIMB ! 1 R@ +! THEN
    R> NBI-NORMALIZE TRUE ;

\ A full unsigned 32-bit divisor can make the two-limb dividend exceed
\ the signed cell range. In that case divide two half-limbs successively.
: _NBI-DIV-STEP  ( remainder limb divisor -- remainder' quotient )
    DUP 0x80000000 U> IF
        >R SWAP 16 LSHIFT OVER 16 RSHIFT OR R@ /MOD 16 LSHIFT
        -ROT 16 LSHIFT SWAP 65535 AND OR R> /MOD ROT OR
    ELSE >R SWAP 32 LSHIFT OR R> /MOD THEN ;
: NBI-DIVMOD?  ( divisor n -- remainder ok? )
    OVER 1- 0xFFFFFFFF U< 0= IF 2DROP 0 FALSE EXIT THEN
    DUP @ 0< >R DUP NBI-LIMBS 0 SWAP BEGIN DUP WHILE 1-
        DUP 3 PICK _NBI-LIMB DUP @ 3 ROLL SWAP 5 PICK _NBI-DIV-STEP
        ROT ! SWAP
    REPEAT DROP SWAP NBI-NORMALIZE NIP R> IF NEGATE THEN TRUE ;

: _NBI-SHIFT-LIMB  ( n part index -- limb )
    DUP 3 PICK NBI-LIMB@ 2 PICK LSHIFT 0xFFFFFFFF AND >R
    1- ROT NBI-LIMB@ SWAP 32 SWAP - RSHIFT R> OR ;
: _NBI-SHIFT  ( n whole part width -- )
    DUP >R BEGIN DUP WHILE 1-
        3 PICK 2 PICK 2 PICK 5 PICK - _NBI-SHIFT-LIMB
        OVER 5 PICK _NBI-LIMB !
    REPEAT DROP 2DROP DUP @ 0< R> SWAP IF NEGATE THEN SWAP ! ;
: NBI-SHL?  ( bits n capacity -- ok? )
    2 PICK 0< IF DROP 2DROP FALSE EXIT THEN
    OVER NBI-LIMBS 0= IF ROT DROP 0 -ROT _NBI-ROOM? EXIT THEN
    2 PICK 32 /MOD ( bits n cap part whole )
    3 PICK NBI-LIMBS OVER + >R
    3 PICK NBI-BITS 1- 31 AND 2 PICK + 32 >= 1 AND R> +
    DUP 5 PICK 5 PICK _NBI-ROOM? 0= IF 2DROP 2DROP 2DROP FALSE EXIT THEN
    >R 4 ROLL DROP 2 ROLL DROP SWAP R> _NBI-SHIFT TRUE ;
: NBI-HALVE!  ( n -- )
    DUP NBI-LIMBS 0 ?DO
        I OVER _NBI-LIMB @ 1 RSHIFT I 1+ 2 PICK NBI-LIMB@ 31 LSHIFT 0xFFFFFFFF AND OR
        I 2 PICK _NBI-LIMB !
    LOOP NBI-NORMALIZE ;
