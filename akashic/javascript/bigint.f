\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ JavaScript owns each immutable BigInt. Its final header cell and the
\ following payload hold one signed integer from numeric/bigint.f.
PROVIDED akashic-js-bigint
REQUIRE number-text.f
REQUIRE ../numeric/bigint.f

: _JS-BIG-SPACE  ( capacity ctx -- big )
    >R DUP NBI-BYTES DUP 0= IF JS-E-MEMORY THROW THEN
    1 CELLS - JS-BIGINT R> _JS-ALLOC TUCK _JS-DATA ! ;
: _JS-BIG-DEST  ( big -- integer capacity )  DUP _JS-AUX SWAP _JS-DATA @ ;
: _JS-BIG-FIT  ( ok? -- )  0= IF JS-E-MEMORY THROW THEN ;
: _JS-BIG-COPY  ( big ctx -- copy )
    SWAP _JS-AUX DUP NBI-LIMBS ROT _JS-BIG-SPACE DUP >R
    _JS-BIG-DEST NBI-COPY? _JS-BIG-FIT R> ;
: _JS-BIG-NEGATE  ( big ctx -- copy )
    _JS-BIG-COPY DUP _JS-AUX NBI-NEGATE! ;
: _JS-BIG-DIGIT!  ( big radix digit -- )
    ROT _JS-BIG-DEST NBI-MULADD? _JS-BIG-FIT ;

: _JS-HEX-LIMB  ( addr digits -- u )
    OVER + SWAP 0 -ROT BEGIN 2DUP U> WHILE
        DUP C@ _JS-RADIX-DIGIT DUP 16 U< 0= IF JS-E-SYNTAX THROW THEN
        3 ROLL 4 LSHIFT OR -ROT 1+
    REPEAT 2DROP ;
: _JS-BIG-HEX  ( addr digits ctx -- big )
    >R DUP 7 + 8 / R> _JS-BIG-SPACE DUP _JS-DATA @ 0 ?DO
        OVER I 8 * - 8 MIN 3 PICK 3 PICK + I 8 * - OVER - SWAP _JS-HEX-LIMB
        OVER _JS-HEADER + I CELLS + !
    LOOP NIP NIP DUP _JS-DATA @ OVER _JS-AUX ! DUP _JS-AUX NBI-NORMALIZE ;
: _JS-BIG-PARSE  ( addr digits radix ctx -- big )
    OVER 16 = IF NIP _JS-BIG-HEX EXIT THEN
    >R OVER 7 + 8 / R> _JS-BIG-SPACE >R
    -ROT OVER + SWAP BEGIN 2DUP U> WHILE
        DUP C@ _JS-RADIX-DIGIT DUP 4 PICK U< 0= IF JS-E-SYNTAX THROW THEN
        R@ 4 PICK ROT _JS-BIG-DIGIT! 1+
    REPEAT 2DROP DROP R> ;
: _JS-BIG-INPUTS  ( left right -- a b )  SWAP _JS-AUX SWAP _JS-AUX ;
: _JS-BIG-CMP  ( left right -- sign )  _JS-BIG-INPUTS NBI-CMP ;
: _JS-BIG-SUM-SPACE  ( left right ctx -- a b result )
    >R _JS-BIG-INPUTS OVER NBI-LIMBS OVER NBI-LIMBS MAX 1+ R> _JS-BIG-SPACE ;
: _JS-BIG-ADD  ( left right ctx -- result )
    _JS-BIG-SUM-SPACE DUP >R _JS-BIG-DEST NBI-ADD? _JS-BIG-FIT R> ;
: _JS-BIG-SUB  ( left right ctx -- result )
    _JS-BIG-SUM-SPACE DUP >R _JS-BIG-DEST NBI-SUB? _JS-BIG-FIT R> ;
: _JS-BIG-MUL  ( left right ctx -- result )
    >R _JS-BIG-INPUTS OVER NBI-LIMBS OVER NBI-LIMBS
    2DUP MIN IF + ELSE 2DROP 0 THEN R> _JS-BIG-SPACE DUP >R
    _JS-BIG-DEST NBI-MUL? _JS-BIG-FIT R> ;

: _JS-BIG-TEXT  ( big radix ctx -- string )
    >R OVER _JS-AUX @ 0= IF 2DROP S" 0" R> _JS-COPY-NAME EXIT THEN
    SWAP R@ _JS-BIG-COPY DUP _JS-AUX NBI-LIMBS 32 * 1+ 2* R> _JS-STRING-SPACE
    DUP _JS-TEXT + 2 PICK _JS-AUX @ 0< >R ( radix work string cursor )
    BEGIN 2 PICK _JS-AUX @ WHILE
        3 PICK 3 PICK _JS-AUX NBI-DIVMOD? _JS-BIG-FIT ABS
        DUP 10 < IF [CHAR] 0 ELSE [CHAR] a 10 - THEN +
        SWAP 2 - TUCK W!
    REPEAT R> IF 2 - [CHAR] - OVER W! THEN
    2SWAP 2DROP ( string cursor )
    OVER _JS-TEXT + OVER - DUP 3 PICK _JS-DATA ! 2 PICK _JS-HEADER + SWAP CMOVE ;

: _JS-BIG-FROM-NUM  ( bits ctx -- big )
    >R DUP 2* 0= IF DROP 0 R> _JS-BIG-SPACE EXIT THEN
    DUP 52 RSHIFT 2047 AND DUP 2047 = IF JS-E-RANGE THROW THEN
    1023 - DUP 0< IF JS-E-RANGE THROW THEN
    DUP 5 RSHIFT 1+ R> _JS-BIG-SPACE >R
    OVER 0< -ROT SWAP 0xFFFFFFFFFFFFF AND 0x10000000000000 OR SWAP 52 -
    DUP 0< IF
        NEGATE 2DUP 1 SWAP LSHIFT 1- AND IF JS-E-RANGE THROW THEN RSHIFT 0
    THEN
    SWAP R@ _JS-BIG-DEST NBI-U! _JS-BIG-FIT
    ?DUP IF R@ _JS-BIG-DEST NBI-SHL? _JS-BIG-FIT THEN
    IF R@ _JS-AUX NBI-NEGATE! THEN R> ;
: _JS-BIG-FROM-STRING  ( string ctx -- big )
    >R _JS-TEXT _JS-TRIM-SPACE 2/ DUP 0= IF 2DROP 0 R> _JS-BIG-SPACE EXIT THEN
    2DUP _JS-RADIX-WIDTH ?DUP IF 1 SWAP LSHIFT -ROT 2 - SWAP 4 + SWAP FALSE
    ELSE 10 -ROT OVER W@ DUP [CHAR] + = OVER [CHAR] - = OR IF
        [CHAR] - = -ROT 1- SWAP 2 + SWAP ROT ELSE DROP FALSE THEN THEN
    OVER 0= IF JS-E-SYNTAX THROW THEN
    OVER _JS-LINK R@ _JS-ALLOC _JS-HEADER + ( radix units count neg buffer )
    2 PICK 0 ?DO 3 PICK I 2* + W@ DUP 127 > IF JS-E-SYNTAX THROW THEN OVER I + C! LOOP
    3 ROLL DROP ROT 3 ROLL R> _JS-BIG-PARSE
    SWAP IF DUP _JS-AUX NBI-NEGATE! THEN ;
