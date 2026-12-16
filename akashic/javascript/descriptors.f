\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Ordinary own property descriptors. While reading a descriptor, DATA records
\ the six present fields in specification order and their Boolean values
\ eight bits higher. D, E and F hold value, get and set respectively.
PROVIDED akashic-js-descriptors
REQUIRE realm.f

: _JS-ATTR!  ( enabled mask binding -- )
    _JS-DATA >R SWAP IF R@ @ OR ELSE INVERT R@ @ AND THEN R> ! ;
: _JS-SAME-VALUE?  ( a b -- flag )
    2DUP _JS-TAG JS-NUMBER = SWAP _JS-TAG JS-NUMBER = AND IF
        _JS-UNBOX SWAP _JS-UNBOX 2DUP = IF 2DROP TRUE ELSE _JS-NAN? SWAP _JS-NAN? AND THEN
    ELSE _JS-STRICT= THEN ;
: _JS-DESC-NAME  ( index -- addr bytes )
    CASE 0 OF S" enumerable" ENDOF 1 OF S" configurable" ENDOF 2 OF S" value" ENDOF
        3 OF S" writable" ENDOF 4 OF S" get" ENDOF 5 OF S" set" ENDOF JS-E-INTERNAL THROW ENDCASE ;
: _JS-DESC-FIELD!  ( value state -- )
    >R R@ _JS-AUX @ 1 SWAP LSHIFT DUP R@ _JS-DATA +!
    CASE 4 OF R@ _JS-D ! ENDOF
        16 OF DUP IF DUP _JS-TAG JS-FUNCTION <> IF JS-E-TYPE THROW THEN THEN R@ _JS-E ! ENDOF
        32 OF DUP IF DUP _JS-TAG JS-FUNCTION <> IF JS-E-TYPE THROW THEN THEN R@ _JS-F ! ENDOF
        SWAP _JS-TRUTH IF DUP 8 LSHIFT R@ _JS-DATA +! THEN
    ENDCASE R> DROP ;
: _JS-CHECK-DESC  ( binding state -- )
    OVER _JS-DATA @ _JS-NONCONFIG AND 0= IF 2DROP EXIT THEN
    >R R@ _JS-DATA @ 512 AND IF JS-E-TYPE THROW THEN
    R@ _JS-DATA @ 1 AND IF DUP _JS-DATA @ _JS-NONENUM AND 0= R@ _JS-DATA @ 256 AND 0<> <>
        IF JS-E-TYPE THROW THEN THEN
    DUP _JS-DATA @ _JS-ACCESSOR AND IF
        R@ _JS-DATA @ 12 AND IF JS-E-TYPE THROW THEN
        R@ _JS-DATA @ 16 AND IF DUP _JS-D @ R@ _JS-E @ <> IF JS-E-TYPE THROW THEN THEN
        R@ _JS-DATA @ 32 AND IF DUP _JS-E @ R@ _JS-F @ <> IF JS-E-TYPE THROW THEN THEN
    ELSE R@ _JS-DATA @ 48 AND IF JS-E-TYPE THROW THEN
        DUP _JS-DATA @ 4 AND IF R@ _JS-DATA @ 2048 AND IF JS-E-TYPE THROW THEN
            R@ _JS-DATA @ 4 AND IF DUP _JS-PROP-SLOT @ R@ _JS-D @ _JS-SAME-VALUE? 0=
                IF JS-E-TYPE THROW THEN THEN THEN THEN DROP R> DROP ;
: _JS-INSTALL-DESC  ( state ctx -- target )
    SWAP >R R@ _JS-DATA @ DUP 48 AND 0<> SWAP 12 AND 0<> AND IF JS-E-TYPE THROW THEN
    R@ _JS-C @ R@ _JS-A @ 2DUP _JS-OWN ?DUP IF
        NIP NIP NIP DUP R@ _JS-CHECK-DESC
    ELSE ROT _JS-NEW-PROP DUP _JS-DATA 102 SWAP ! THEN
    R@ _JS-DATA @ 48 AND IF
        TRUE _JS-ACCESSOR 2 PICK _JS-ATTR! 0 OVER _JS-C ! 0 OVER _JS-F !
        R@ _JS-DATA @ 16 AND IF R@ _JS-E @ OVER _JS-D ! THEN
        R@ _JS-DATA @ 32 AND IF R@ _JS-F @ OVER _JS-E ! THEN
    ELSE R@ _JS-DATA @ 12 AND IF DUP _JS-DATA @ _JS-ACCESSOR AND IF
        FALSE _JS-ACCESSOR 2 PICK _JS-ATTR! TRUE 4 2 PICK _JS-ATTR!
        0 OVER _JS-D ! 0 OVER _JS-E ! THEN THEN
        R@ _JS-DATA @ 4 AND IF R@ _JS-D @ OVER _JS-PROP-SLOT ! THEN
        R@ _JS-DATA @ 8 AND IF R@ _JS-DATA @ 2048 AND 0= 4 2 PICK _JS-ATTR!
            DUP _JS-DATA @ 4 AND IF DUP _JS-PROP-SLOT @ OVER _JS-C ! 0 OVER _JS-F ! THEN THEN THEN
    R@ _JS-DATA @ 1 AND IF R@ _JS-DATA @ 256 AND 0= _JS-NONENUM 2 PICK _JS-ATTR! THEN
    R@ _JS-DATA @ 2 AND IF R@ _JS-DATA @ 512 AND 0= _JS-NONCONFIG 2 PICK _JS-ATTR! THEN
    DROP R> _JS-A @ ;
