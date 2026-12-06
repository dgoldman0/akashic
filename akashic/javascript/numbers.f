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

\ Realm-owned intrinsic constructors keep their identity when a script replaces
\ a global binding. Create the error prototypes when the realm first needs them.
: _JS-ERROR-FIELD  ( name -- record byte-offset | 0 0 )
    DUP S" Error" _JS-SPELLS? IF DROP _JR-ERROR 0 _JS-A EXIT THEN
    DUP S" SyntaxError" _JS-SPELLS? IF DROP _JR-SYNTAX-ERROR 0 _JS-B EXIT THEN
    DUP S" ReferenceError" _JS-SPELLS? IF DROP _JR-REFERENCE-ERROR 0 _JS-C EXIT THEN
    DUP S" TypeError" _JS-SPELLS? IF DROP _JR-TYPE-ERROR 0 _JS-D EXIT THEN
    S" RangeError" _JS-SPELLS? IF _JR-RANGE-ERROR 0 _JS-E ELSE 0 0 THEN ;

\ An error constructor's prototype carries its name and an empty message.
: _JS-MAKE-ERROR-CTOR  ( record parent-ctor ctx -- ctor )
    >R SWAP R@ _JS-NATIVE-FUNCTION JS-OBJECT R@ _JS-PLAIN ROT
    ?DUP IF DUP 3 PICK _JS-E ! _JS-F @ OVER _JS-E ! THEN
    R@ _JS-LINK-PROTO
    OVER _JS-DATA @ _JS-REC-NAME R@ _JS-COPY-NAME OVER S" name" R@ _JS-METHOD-PROP!
    S" " R@ _JS-COPY-NAME SWAP S" message" R> _JS-METHOD-PROP! ;

: _JS-INTRINSIC  ( name ctx -- ctor|0 )
    >R _JS-ERROR-FIELD DUP 0= IF 2DROP R> DROP 0 EXIT THEN
    R@ _JS-ERRORS @ 0= IF _JS-LINK R@ _JS-NODE
        _JR-ERROR 0 R@ _JS-MAKE-ERROR-CTOR OVER _JS-A ! R@ _JS-ERRORS ! THEN
    R@ _JS-ERRORS @ + DUP @ ?DUP IF NIP NIP R> DROP EXIT THEN
    SWAP R@ _JS-ERRORS @ _JS-A @ R@ _JS-MAKE-ERROR-CTOR TUCK SWAP ! R> DROP ;

: _JS-STANDARD-ERROR  ( status ctx -- object )
    >R CASE JS-E-SYNTAX OF S" SyntaxError" ENDOF JS-E-TYPE OF S" TypeError" ENDOF
        JS-E-REFERENCE OF S" ReferenceError" ENDOF JS-E-RANGE OF S" RangeError" ENDOF
        JS-E-INTERNAL THROW ENDCASE
    R@ _JS-COPY-NAME R@ _JS-INTRINSIC _JS-F @ JS-OBJECT R> _JS-PLAIN TUCK _JS-E !
    _JS-ERROR-OBJECT OVER _JS-AUX ! ;
