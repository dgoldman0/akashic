\ Realm-owned numeric intrinsics. A boxed number keeps its primitive in A.
PROVIDED akashic-js-numbers
REQUIRE values.f

: _JS-FIXED-PROP  ( value key object ctx -- )
    >R _JS-D 7 SWAP R> _JS-ADD-BINDING _JS-C ! ;
: _JS-FIXED-NAME  ( value object addr len ctx -- )
    DUP >R _JS-COPY-NAME SWAP R> _JS-FIXED-PROP ;
: _JS-NATIVE-FUNCTION  ( kind arity addr len ctx -- fn )
    >R R@ _JS-COPY-NAME JS-FUNCTION R@ _JS-PLAIN
    2DUP S" name" R@ _JS-FIXED-NAME NIP
    SWAP S>F64 R@ _JS-NUM OVER S" length" R@ _JS-FIXED-NAME
    TUCK _JS-DATA ! R> DROP ;
: _JS-NATIVE-METHOD  ( object kind arity addr len ctx -- )
    DUP >R _JS-NATIVE-FUNCTION S" name" R@ _JS-COPY-NAME OVER _JS-OWN _JS-C @ ROT R> _JS-PROP! ;
: _JS-NUMBER-CONSTANT  ( ctor bits addr len ctx -- ctor )
    DUP >R _JS-COPY-NAME SWAP R@ _JS-NUM SWAP 2 PICK R> _JS-FIXED-PROP ;

: _JS-MAKE-NUMBER  ( ctx -- ctor )
    >R _JS-FN-NUMBER 1 S" Number" R@ _JS-NATIVE-FUNCTION
    JS-OBJECT R@ _JS-PLAIN 2DUP SWAP _JS-F !
    0 R@ _JS-NUM OVER _JS-A !
    2DUP S" constructor" R@ _JS-NAMED! 2DUP SWAP S" prototype" R@ _JS-FIXED-NAME
    DUP _JS-FN-NUMBER-VALUE 0 S" valueOf" R@ _JS-NATIVE-METHOD
    _JS-FN-NUMBER-TEXT 1 S" toString" R@ _JS-NATIVE-METHOD
    DUP _JS-FN-NUMBER-ISNAN 1 S" isNaN" R@ _JS-NATIVE-METHOD
    _JS-QNAN           S" NaN"               R@ _JS-NUMBER-CONSTANT
    _JS-INFINITY       S" POSITIVE_INFINITY" R@ _JS-NUMBER-CONSTANT
    0xFFF0000000000000 S" NEGATIVE_INFINITY" R@ _JS-NUMBER-CONSTANT
    0x7FEFFFFFFFFFFFFF S" MAX_VALUE"         R@ _JS-NUMBER-CONSTANT
    1                  S" MIN_VALUE"         R@ _JS-NUMBER-CONSTANT
    0x3CB0000000000000 S" EPSILON"           R@ _JS-NUMBER-CONSTANT
    0x433FFFFFFFFFFFFF S" MAX_SAFE_INTEGER"  R@ _JS-NUMBER-CONSTANT
    0xC33FFFFFFFFFFFFF S" MIN_SAFE_INTEGER"  R> _JS-NUMBER-CONSTANT ;

: _JS-NUMBER-INTRINSIC  ( ctx -- ctor )
    DUP _JS-NUMBER-CTOR @ ?DUP IF NIP EXIT THEN
    DUP _JS-MAKE-NUMBER TUCK SWAP _JS-NUMBER-CTOR ! ;

: _JS-THIS-NUMBER  ( receiver -- number )
    DUP _JS-TAG JS-OBJECT = IF _JS-A @ THEN
    DUP _JS-TAG JS-NUMBER <> IF JS-E-TYPE THROW THEN ;
