\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Realm-owned numeric intrinsics. A boxed number keeps its primitive in A.
PROVIDED akashic-js-numbers
REQUIRE values.f

: _JS-READONLY-PROP  ( value key object configurable? ctx -- )
    >R IF 7 _JS-NONENUM OR ELSE 7 _JS-NONENUM OR _JS-NONCONFIG OR THEN
    SWAP _JS-D R> _JS-ADD-ENTRY _JS-C ! ;
: _JS-FIXED-PROP  ( value key object ctx -- )
    FALSE SWAP _JS-READONLY-PROP ;
: _JS-FIXED-NAME  ( value object addr len ctx -- )
    DUP >R _JS-COPY-NAME SWAP R> _JS-FIXED-PROP ;
: _JS-METADATA!  ( value object addr len ctx -- )
    DUP >R _JS-COPY-NAME SWAP TRUE R> _JS-READONLY-PROP ;
: _JS-METHOD-PROP!  ( value object addr len ctx -- )
    DUP >R _JS-COPY-NAME SWAP _JS-ATTR-METHOD R> _JS-OWN-PROP! ;
\ A built-in function's length and name come from its record; a method is
\ writable and non-enumerable.
: _JS-NATIVE-FUNCTION  ( record ctx -- fn )  JS-FUNCTION SWAP _JS-PLAIN TUCK _JS-DATA ! ;
: _JS-NATIVE-METHOD  ( object record ctx -- )
    >R DUP _JS-REC-NAME R@ _JS-COPY-NAME SWAP R@ _JS-NATIVE-FUNCTION -ROT SWAP
    _JS-ATTR-METHOD R> _JS-OWN-PROP! ;
\ A table of records, ending in zero, becomes methods of OBJECT.
: _JS-METHODS  ( object table ctx -- )
    >R BEGIN DUP @ ?DUP WHILE 2 PICK SWAP R@ _JS-NATIVE-METHOD CELL+ REPEAT 2DROP R> DROP ;
\ A built-in object whose methods wait for its first touch, and the making
\ of them, after the properties the object already has.
: _JS-UNMADE!  ( object table -- )
    _JS-NUM-BIAS + OVER _JS-B ! _JS-AUX DUP @ _JS-UNMADE OR SWAP ! ;
: _JS-MEMBERS!  ( object ctx -- )
    >R DUP _JS-AUX DUP @ _JS-UNMADE INVERT AND SWAP !
    DUP _JS-B @ _JS-UNBOX 0 2 PICK _JS-B ! R> _JS-METHODS ;
' _JS-MEMBERS! _JS-MEMBER-MAKER !
: _JS-NUMBER-CONSTANT  ( ctor bits addr len ctx -- ctor )
    DUP >R _JS-COPY-NAME SWAP R@ _JS-NUM SWAP 2 PICK R> _JS-FIXED-PROP ;
: _JS-LINK-PROTO  ( ctor proto ctx -- ctor proto )
    >R 2DUP SWAP _JS-F ! 2DUP S" constructor" R@ _JS-METHOD-PROP!
    2DUP SWAP S" prototype" R> _JS-FIXED-NAME ;

: _JS-MAKE-NUMBER  ( ctx -- ctor )
    >R _JR-NUMBER R@ _JS-NATIVE-FUNCTION
    JS-OBJECT R@ _JS-PLAIN R@ _JS-LINK-PROTO
    0 R@ _JS-NUM OVER _JS-A !
    DUP _JR-NUM-VALUEOF R@ _JS-NATIVE-METHOD
    _JR-NUM-TOSTRING R@ _JS-NATIVE-METHOD
    DUP _JR-NUMBER-ISNAN R@ _JS-NATIVE-METHOD
    _JS-QNAN           S" NaN"               R@ _JS-NUMBER-CONSTANT
    _JS-INFINITY       S" POSITIVE_INFINITY" R@ _JS-NUMBER-CONSTANT
    0xFFF0000000000000 S" NEGATIVE_INFINITY" R@ _JS-NUMBER-CONSTANT
    0x7FEFFFFFFFFFFFFF S" MAX_VALUE"         R@ _JS-NUMBER-CONSTANT
    1                  S" MIN_VALUE"         R@ _JS-NUMBER-CONSTANT
    0x3CB0000000000000 S" EPSILON"           R@ _JS-NUMBER-CONSTANT
    0x433FFFFFFFFFFFFF S" MAX_SAFE_INTEGER"  R@ _JS-NUMBER-CONSTANT
    0xC33FFFFFFFFFFFFF S" MIN_SAFE_INTEGER"  R> _JS-NUMBER-CONSTANT ;

: _JS-WRAPPER-VALUE  ( receiver expected-tag -- primitive )
    >R DUP _JS-TAG JS-OBJECT = IF _JS-A @ THEN
    DUP _JS-TAG R> <> IF JS-E-TYPE THROW THEN ;

