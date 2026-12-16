\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ ECMAScript StringNumericLiteral conversion on the guest's UTF-16 strings.
PROVIDED akashic-js-number-text
REQUIRE heap.f

: _JS-WHITE-SPACE?  ( unit -- flag )
    DUP 9 14 WITHIN OVER BL = OR OVER 0xA0 = OR OVER 0x1680 = OR
    OVER 0x2000 0x200B WITHIN OR OVER 0x2028 = OR OVER 0x2029 = OR
    OVER 0x202F = OR OVER 0x205F = OR OVER 0x3000 = OR SWAP 0xFEFF = OR ;
\ White space and line terminators trimmed from either end of UTF-16 text.
: _JS-TRIM-LEAD  ( addr bytes -- addr' bytes' )
    BEGIN DUP IF OVER W@ _JS-WHITE-SPACE? ELSE FALSE THEN WHILE 2 - SWAP 2 + SWAP REPEAT ;
: _JS-TRIM-TAIL  ( addr bytes -- addr bytes' )
    BEGIN DUP IF 2DUP + 2 - W@ _JS-WHITE-SPACE? ELSE FALSE THEN WHILE 2 - REPEAT ;
: _JS-TRIM-SPACE  ( addr bytes -- addr' bytes' )  _JS-TRIM-LEAD _JS-TRIM-TAIL ;

: _JS-RADIX-WIDTH  ( addr units -- bits-per-digit|0 )
    2 < IF DROP 0 EXIT THEN DUP W@ [CHAR] 0 <> IF DROP 0 EXIT THEN
    2 + W@ 32 OR CASE [CHAR] b OF 1 ENDOF [CHAR] o OF 3 ENDOF
        [CHAR] x OF 4 ENDOF 0 SWAP ENDCASE ;
: _JS-RADIX-DIGIT  ( unit -- digit|invalid )
    DUP [CHAR] 0 [CHAR] 9 1+ WITHIN IF [CHAR] 0 - EXIT THEN
    32 OR [CHAR] a - DUP 6 U< IF 10 + ELSE DROP 16 THEN ;

\ Keep the leading 54 significant bits and a sticky bit for the rest.
\ DATA holds the prefix, AUX its bit length and B the sticky bit.
: _JS-RADIX-BIT  ( bit state -- )
    DUP _JS-AUX @ 54 < IF
        OVER 0= OVER _JS-DATA @ 0= AND IF 2DROP EXIT THEN
        DUP _JS-DATA DUP @ 2* 3 PICK OR SWAP !
    ELSE OVER IF TRUE OVER _JS-B ! THEN THEN
    _JS-AUX 1 SWAP +! DROP ;
: _JS-RADIX-ROUND  ( state -- bits )
    DUP _JS-AUX @ DUP 53 <= IF DROP _JS-DATA @ S>F64 EXIT THEN
    DUP 1024 > IF 2DROP _JS-INFINITY EXIT THEN
    1022 + 1- 52 LSHIFT SWAP DUP _JS-B @ SWAP _JS-DATA @
    DUP 1 AND >R 1 RSHIFT DUP 1 AND ROT OR R> AND IF 1+ THEN + ;
: _JS-RADIX-TAKE  ( digit width state -- )
    >R BEGIN DUP WHILE 1- 2DUP RSHIFT 1 AND R@ _JS-RADIX-BIT REPEAT 2DROP R> DROP ;
: _JS-RADIX-NUM  ( addr units width ctx -- bits )
    _JS-LINK SWAP _JS-NODE >R ( addr units width )
    OVER 2 = IF 2DROP DROP R> DROP _JS-QNAN EXIT THEN
    -ROT 2* OVER + SWAP 4 + SWAP ( width cursor end )
    BEGIN 2DUP U< WHILE
        OVER W@ _JS-RADIX-DIGIT 3 PICK 2DUP 1 SWAP LSHIFT U< 0= IF
            2DROP 2DROP DROP R> DROP _JS-QNAN EXIT THEN
        R@ _JS-RADIX-TAKE SWAP 2 + SWAP
    REPEAT 2DROP DROP R> _JS-RADIX-ROUND ;

: _JS-STRING-NUM  ( str ctx -- bits )
    >R _JS-TEXT _JS-TRIM-SPACE 2/ DUP 0= IF 2DROP R> DROP 0 EXIT THEN
    2DUP _JS-RADIX-WIDTH ?DUP IF R> _JS-RADIX-NUM EXIT THEN
    DUP _JS-LINK R@ _JS-ALLOC _JS-HEADER +
    OVER 0 ?DO 2 PICK I 2* + W@ DUP 127 U> IF
        DROP 2DROP DROP UNLOOP R> DROP _JS-QNAN EXIT THEN OVER I + C! LOOP
    ROT DROP SWAP
    \ The decimal reader also accepts "inf" and case variants. JavaScript
    \ accepts precisely "Infinity", with an optional leading sign.
    2DUP OVER C@ DUP [CHAR] + = SWAP [CHAR] - = OR IF 1- SWAP 1+ SWAP THEN
    DUP IF OVER C@ 32 OR [CHAR] i = IF
        S" Infinity" COMPARE IF 2DROP R> DROP _JS-QNAN EXIT THEN
    ELSE 2DROP THEN ELSE 2DROP THEN
    NUM-FP64 R> _JS-WS NDEC-PARSE IF DROP _JS-QNAN THEN ;
