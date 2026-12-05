\ Guest values and property lookup. Strings store little-endian UTF-16 code units.
PROVIDED akashic-js-values
REQUIRE heap.f

: _JS-BOOL  ( flag ctx -- value )
    JS-BOOLEAN SWAP _JS-NODE TUCK _JS-DATA ! ;
: _JS-OBJECT?  ( value -- flag )
    _JS-TAG DUP JS-FUNCTION = OVER JS-OBJECT = OR SWAP JS-ARRAY = OR ;
: _JS-NAN?  ( bits -- flag )  0x7FFFFFFFFFFFFFFF AND 0x7FF0000000000000 U> ;
: _JS-TRUTH  ( value -- flag )
    DUP _JS-TAG CASE
        JS-UNDEFINED OF DROP FALSE ENDOF JS-NULL OF DROP FALSE ENDOF
        JS-BOOLEAN OF _JS-DATA @ 0<> ENDOF JS-STRING OF _JS-DATA @ 0<> ENDOF
        JS-NUMBER OF _JS-DATA @ DUP _JS-NAN? IF DROP FALSE ELSE 2* 0<> THEN ENDOF
        NIP TRUE SWAP
    ENDCASE ;
: _JS-STRICT=  ( left right -- flag )
    2DUP _JS-TAG SWAP _JS-TAG <> IF 2DROP FALSE EXIT THEN
    DUP _JS-TAG CASE
        JS-NUMBER OF _JS-DATA @ SWAP _JS-DATA @ F64= ENDOF
        JS-STRING OF _JS-NAME= ENDOF JS-BOOLEAN OF _JS-TRUTH SWAP _JS-TRUTH = ENDOF
        JS-NULL OF 2DROP TRUE ENDOF >R = R>
    ENDCASE ;

: _JS-STRING+  ( left right ctx -- result )
    >R 2DUP _JS-DATA @ SWAP _JS-DATA @ + R> _JS-STRING-SPACE >R
    OVER _JS-TEXT R@ _JS-HEADER + SWAP CMOVE
    _JS-TEXT ROT _JS-DATA @ R@ _JS-HEADER + + SWAP CMOVE R> ;

\ Print the significant decimal digits computed by Akashic's binary64 formatter.
\ The decimal point position selects ECMAScript's fixed or exponential spelling.
: _JS-EXPONENT  ( a end -- n )
    2DUP U< 0= IF 2DROP 0 EXIT THEN
    OVER C@ [CHAR] - = >R SWAP 1+ SWAP 0 -ROT
    BEGIN 2DUP U< WHILE OVER C@ [CHAR] 0 - >R ROT 10 * R> + -ROT SWAP 1+ SWAP
    REPEAT 2DROP R> IF NEGATE THEN ;

: _JS-DDIGITS  ( buf -- addr )  32 + ;
: _JS-DOUT     ( buf -- addr )  64 + ;
: _JS-DPOINT   ( buf -- addr )  112 + ;
: _JS-DCOUNT   ( buf -- addr )  120 + ;
: _JS-DUSED    ( buf -- addr )  128 + ;
: _JS-DPUT  ( ch buf -- )
    DUP >R _JS-DUSED @ R@ _JS-DOUT + C! 1 R> _JS-DUSED +! ;
: _JS-DZEROS  ( n buf -- )  SWAP 0 ?DO [CHAR] 0 OVER _JS-DPUT LOOP DROP ;
: _JS-SPLIT-DECIMAL  ( len buf -- )
    DUP >R + R@ ( end cursor )
    BEGIN 2DUP U> WHILE DUP C@ CASE
        [CHAR] e OF R@ _JS-DPOINT @ -1000 = IF R@ _JS-DCOUNT @ R@ _JS-DPOINT ! THEN
            1+ OVER _JS-EXPONENT R@ _JS-DPOINT +! DROP R> DROP EXIT ENDOF
        [CHAR] . OF R@ _JS-DCOUNT @ R@ _JS-DPOINT ! ENDOF
        DUP R@ _JS-DDIGITS R@ _JS-DCOUNT @ + C! 1 R@ _JS-DCOUNT +!
    ENDCASE 1+ REPEAT 2DROP R> DROP ;
: _JS-DDUMP  ( addr n buf -- )
    >R BEGIN DUP WHILE OVER C@ R@ _JS-DPUT 1- SWAP 1+ SWAP REPEAT 2DROP R> DROP ;
: _JS-PRINT-EXP  ( exp buf -- )
    >R [CHAR] e R@ _JS-DPUT DUP 0< IF [CHAR] - ELSE [CHAR] + THEN R@ _JS-DPUT ABS
    DUP 100 >= IF DUP 100 / [CHAR] 0 + R@ _JS-DPUT THEN
    DUP 10 >= IF DUP 10 / 10 MOD [CHAR] 0 + R@ _JS-DPUT THEN
    10 MOD [CHAR] 0 + R> _JS-DPUT ;
: _JS-DECIMAL-TEXT  ( buf -- )
    >R R@ _JS-DPOINT @ -1000 = IF R@ _JS-DCOUNT @ R@ _JS-DPOINT ! THEN
    R@ _JS-DDIGITS R@ _JS-DCOUNT @
    BEGIN DUP 1 > IF OVER C@ [CHAR] 0 = ELSE FALSE THEN WHILE
        1- SWAP 1+ SWAP -1 R@ _JS-DPOINT +! REPEAT
    BEGIN DUP 1 > IF 2DUP + 1- C@ [CHAR] 0 = ELSE FALSE THEN WHILE 1- REPEAT
    R@ _JS-DPOINT @ DUP -5 < OVER 21 > OR IF
        DROP OVER C@ R@ _JS-DPUT DUP 1 > IF [CHAR] . R@ _JS-DPUT THEN
        1- SWAP 1+ SWAP R@ _JS-DDUMP R@ _JS-DPOINT @ 1- R> _JS-PRINT-EXP EXIT THEN
    DUP 0> 0= IF [CHAR] 0 R@ _JS-DPUT [CHAR] . R@ _JS-DPUT NEGATE R@ _JS-DZEROS
        R> _JS-DDUMP EXIT THEN
    2DUP < IF OVER - -ROT R@ _JS-DDUMP R> _JS-DZEROS EXIT THEN
    2DUP = IF DROP R> _JS-DDUMP EXIT THEN
    2 PICK OVER R@ _JS-DDUMP [CHAR] . R@ _JS-DPUT TUCK - -ROT + SWAP R> _JS-DDUMP ;
: _JS-NUM-TEXT  ( bits ctx -- str )
    >R DUP _JS-NAN? IF DROP S" NaN" R> _JS-COPY-NAME EXIT THEN
    DUP 2* 0= IF DROP S" 0" R> _JS-COPY-NAME EXIT THEN
    DUP 0x7FFFFFFFFFFFFFFF AND 0x7FF0000000000000 = IF
        0< IF S" -Infinity" ELSE S" Infinity" THEN R> _JS-COPY-NAME EXIT THEN
    136 _JS-LINK R@ _JS-ALLOC _JS-HEADER + DUP 136 0 FILL DUP -1000 SWAP _JS-DPOINT !
    OVER 0< IF [CHAR] - OVER _JS-DPUT THEN
    SWAP 0x7FFFFFFFFFFFFFFF AND NUM-FP64 2 PICK 32 R@ _JS-WS NDEC-FORMAT
    IF JS-E-INTERNAL THROW THEN OVER _JS-SPLIT-DECIMAL
    DUP _JS-DECIMAL-TEXT DUP _JS-DOUT SWAP _JS-DUSED @ R> _JS-COPY-NAME ;

: _JS-TO-STRING  ( value ctx -- string )
    >R DUP _JS-TAG CASE
        JS-UNDEFINED OF DROP S" undefined" ENDOF JS-NULL OF DROP S" null" ENDOF
        JS-BOOLEAN OF _JS-TRUTH IF S" true" ELSE S" false" THEN ENDOF
        JS-STRING OF R> DROP EXIT ENDOF JS-NUMBER OF _JS-DATA @ R> _JS-NUM-TEXT EXIT ENDOF
        JS-E-UNSUPPORTED THROW
    ENDCASE R> _JS-COPY-NAME ;
: _JS-ASCII-NUM  ( str ctx -- bits )
    >R _JS-TEXT 2/ DUP _JS-LINK R@ _JS-ALLOC _JS-HEADER + SWAP 0 ?DO
        OVER I 2* + W@ DUP 127 > IF 2DROP DROP UNLOOP R> DROP 0x7FF8000000000000 EXIT THEN
        OVER I + C! LOOP ( utf16 ascii )
    SWAP _JS-HEADER - _JS-DATA @ 2/
    BEGIN DUP IF OVER C@ 33 U< ELSE FALSE THEN WHILE 1- SWAP 1+ SWAP REPEAT
    BEGIN DUP IF 2DUP + 1- C@ 33 U< ELSE FALSE THEN WHILE 1- REPEAT
    DUP 0= IF 2DROP R> DROP 0 EXIT THEN
    NUM-FP64 R> _JS-WS NDEC-PARSE IF DROP 0x7FF8000000000000 THEN ;
: _JS-AS-NUM  ( value ctx -- bits )
    OVER _JS-TAG CASE
        JS-NUMBER OF DROP _JS-DATA @ ENDOF JS-NULL OF 2DROP 0 ENDOF
        JS-BOOLEAN OF DROP _JS-TRUTH IF 0x3FF0000000000000 ELSE 0 THEN ENDOF
        JS-STRING OF _JS-ASCII-NUM ENDOF JS-UNDEFINED OF 2DROP 0x7FF8000000000000 ENDOF
        JS-E-UNSUPPORTED THROW
    ENDCASE ;
: _JS-TYPE-NAME  ( value ctx -- string )
    >R _JS-TAG CASE JS-UNDEFINED OF S" undefined" ENDOF JS-STRING OF S" string" ENDOF
        JS-NUMBER OF S" number" ENDOF JS-BOOLEAN OF S" boolean" ENDOF
        JS-FUNCTION OF S" function" ENDOF >R S" object" R> ENDCASE R> _JS-COPY-NAME ;

\ Object D owns the property list and E the prototype. Numeric array indices
\ are canonical decimal names in the range admitted by ECMAScript.
: _JS-INDEX  ( key -- u|-1 )
    _JS-TEXT DUP 0= OVER 20 U> OR IF 2DROP -1 EXIT THEN
    DUP 2 > IF OVER W@ [CHAR] 0 = IF 2DROP -1 EXIT THEN THEN
    0 -ROT 2/ 0 ?DO DUP I 2* + W@ [CHAR] 0 - DUP 10 U< 0= IF
        2DROP DROP -1 UNLOOP EXIT THEN ROT 10 * + SWAP LOOP DROP
    DUP 0xFFFFFFFF U< 0= IF DROP -1 THEN ;
: _JS-OWN  ( name obj -- binding|0 )  _JS-D @ _JS-FIND ;
: _JS-PROPERTY-BINDING  ( key obj -- binding|0 )
    BEGIN DUP WHILE 2DUP _JS-OWN ?DUP IF >R 2DROP R> EXIT THEN _JS-E @ REPEAT NIP ;
: _JS-NEW-PROP  ( key obj ctx -- binding )
    >R _JS-D 2 SWAP R> _JS-ADD-BINDING ;
: _JS-ARRAY-LENGTH!  ( value array ctx -- )
    SWAP >R _JS-AS-NUM DUP 0 F64< OVER 0x41EFFFFFFFE00000 SWAP F64< OR
    IF JS-E-RANGE THROW THEN
    DUP F64>S DUP S>F64 ROT F64= 0= IF JS-E-RANGE THROW THEN
    DUP R@ _JS-DATA @ U< IF
        R@ _JS-D BEGIN DUP @ ?DUP WHILE
            DUP _JS-B @ _JS-INDEX DUP -1 <> IF 3 PICK U< 0= ELSE DROP FALSE THEN
            IF _JS-A @ OVER ! ELSE NIP _JS-A THEN
        REPEAT DROP
    THEN R> _JS-DATA ! ;
: _JS-PROP!  ( value key obj ctx -- )
    >R DUP _JS-TAG JS-ARRAY = IF
        OVER S" length" _JS-SPELLS? IF NIP R> _JS-ARRAY-LENGTH! EXIT THEN
        OVER _JS-INDEX DUP -1 <> IF 1+ OVER _JS-DATA @ MAX OVER _JS-DATA !
        ELSE DROP THEN THEN
    2DUP _JS-OWN ?DUP IF >R 2DROP R>
        DUP _JS-DATA @ 4 AND IF R@ _JS-STRICT @ IF JS-E-TYPE THROW THEN
            2DROP R> DROP EXIT THEN
    ELSE R@ _JS-NEW-PROP THEN
    _JS-C ! R> DROP ;
: _JS-PLAIN  ( tag ctx -- object )
    DUP >R _JS-NODE R> _JS-GOBJECT @ ?DUP IF _JS-E @ OVER _JS-E ! THEN ;
: _JS-NAMED!  ( value obj addr len ctx -- )
    DUP >R _JS-COPY-NAME SWAP R> _JS-PROP! ;

\ Realm-owned intrinsic constructors keep their identity when a script replaces
\ a global binding. Create the error prototypes when the realm first needs them.
: _JS-ERROR-FIELD  ( name -- byte-offset|0 )
    DUP S" Error" _JS-SPELLS? IF DROP 0 _JS-A EXIT THEN
    DUP S" SyntaxError" _JS-SPELLS? IF DROP 0 _JS-B EXIT THEN
    DUP S" ReferenceError" _JS-SPELLS? IF DROP 0 _JS-C EXIT THEN
    DUP S" TypeError" _JS-SPELLS? IF DROP 0 _JS-D EXIT THEN
    S" RangeError" _JS-SPELLS? IF 0 _JS-E ELSE 0 THEN ;

: _JS-MAKE-ERROR-CTOR  ( name parent-ctor ctx -- ctor )
    >R JS-FUNCTION R@ _JS-PLAIN JS-OBJECT R@ _JS-PLAIN ( name parent fn proto )
    2 PICK ?DUP IF DUP 3 PICK _JS-E ! _JS-F @ OVER _JS-E ! THEN
    2DUP SWAP _JS-F ! 2DUP S" constructor" R@ _JS-NAMED!
    2DUP SWAP S" prototype" R@ _JS-NAMED!
    3 PICK OVER S" name" R@ _JS-NAMED! S" " R@ _JS-COPY-NAME OVER S" message" R@ _JS-NAMED!
    DROP NIP DUP 2 SWAP _JS-DATA ! TUCK S" name" R> _JS-NAMED! ;

: _JS-INTRINSIC  ( name ctx -- ctor|0 )
    >R DUP _JS-ERROR-FIELD DUP 0= IF 2DROP R> DROP 0 EXIT THEN
    R@ _JS-ERRORS @ 0= IF _JS-LINK R@ _JS-NODE
        S" Error" R@ _JS-COPY-NAME 0 R@ _JS-MAKE-ERROR-CTOR OVER _JS-A !
        R@ _JS-ERRORS ! THEN
    R@ _JS-ERRORS @ + DUP @ ?DUP IF NIP NIP R> DROP EXIT THEN
    SWAP R@ _JS-ERRORS @ _JS-A @ R@ _JS-MAKE-ERROR-CTOR TUCK SWAP ! R> DROP ;

: _JS-GLOBAL-BINDING  ( key ctx -- binding|0 )
    >R DUP R@ _JS-GOBJECT @ _JS-OWN ?DUP IF NIP R> DROP EXIT THEN
    DUP R@ _JS-INTRINSIC ?DUP IF SWAP 10 R@ _JS-GOBJECT @ _JS-D R@ _JS-ADD-BINDING
        TUCK _JS-C ! ELSE DROP 0 THEN R> DROP ;

: _JS-STANDARD-ERROR  ( status ctx -- object )
    >R CASE JS-E-SYNTAX OF S" SyntaxError" ENDOF JS-E-TYPE OF S" TypeError" ENDOF
        JS-E-REFERENCE OF S" ReferenceError" ENDOF JS-E-RANGE OF S" RangeError" ENDOF
        JS-E-INTERNAL THROW ENDCASE
    R@ _JS-COPY-NAME R@ _JS-INTRINSIC _JS-F @ JS-OBJECT R> _JS-PLAIN TUCK _JS-E ! ;

: _JS-PROP@  ( key obj ctx -- value )
    >R DUP _JS-TAG DUP JS-NULL = SWAP JS-UNDEFINED = OR IF JS-E-TYPE THROW THEN
    DUP _JS-TAG DUP JS-ARRAY = SWAP JS-STRING = OR IF OVER S" length" _JS-SPELLS? IF
        NIP DUP _JS-DATA @ SWAP _JS-TAG JS-STRING = IF 2/ THEN S>F64 R> _JS-NUM EXIT THEN THEN
    DUP _JS-TAG JS-STRING = IF SWAP _JS-INDEX 2DUP SWAP _JS-DATA @ 2/ U< IF
        2* SWAP _JS-HEADER + + 2 R@ _JS-STRING-SPACE TUCK _JS-HEADER + SWAP W@ SWAP W!
        R> DROP EXIT THEN 2DROP 0 R> DROP EXIT THEN
    DUP R@ _JS-GOBJECT @ = IF DROP R@ _JS-GLOBAL-BINDING
    ELSE _JS-PROPERTY-BINDING THEN DUP IF _JS-C @ THEN R> DROP ;
: _JS-NAMED@  ( obj addr len ctx -- value )
    DUP >R _JS-COPY-NAME SWAP R> _JS-PROP@ ;

: _JS-INSTANCE?  ( candidate constructor ctx -- flag )
    >R DUP _JS-TAG JS-FUNCTION <> IF JS-E-TYPE THROW THEN
    S" prototype" R> _JS-NAMED@ DUP _JS-OBJECT? 0= IF JS-E-TYPE THROW THEN
    SWAP DUP _JS-OBJECT? IF _JS-E @ BEGIN DUP WHILE 2DUP = IF 2DROP TRUE EXIT THEN _JS-E @ REPEAT
    THEN 2DROP FALSE ;
