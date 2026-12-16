\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Guest values and property lookup. Strings store little-endian UTF-16 code units.
PROVIDED akashic-js-values
REQUIRE bigint.f

\ A native record describes a built-in function: the word that runs it,
\ ( argc construct? function receiver ctx -- ), its flags, its length, the
\ address and length of a library function's source, and its name. A
\ function object's DATA holds its record, or zero for guest code. Each
\ record's word is stored once the word exists.
1 CONSTANT _JS-NF-CTOR
2 CONSTANT _JS-NF-LIBRARY
4 CONSTANT _JS-NF-OWN-OBJECT
: _JS-REC-FLAGS   ( record -- addr )  CELL+ ;
: _JS-REC-LENGTH  ( record -- addr )  2 CELLS + ;
: _JS-REC-SOURCE  ( record -- addr )  3 CELLS + ;
: _JS-REC-NAME    ( record -- addr len )  5 CELLS + COUNT ;
VARIABLE _JS-LAST-RECORD
: _JS-NATIVE:  ( flags length "record" "name" -- )
    CREATE HERE _JS-LAST-RECORD ! 0 , SWAP , , 0 , 0 , BL WORD C@ 1+ ALLOT ;
_JS-NF-CTOR 1 _JS-NATIVE: _JR-STRING String
0 0 _JS-NATIVE: _JR-HOST
_JS-NF-CTOR 1 _JS-NATIVE: _JR-NUMBER Number
0 1 _JS-NATIVE: _JR-ISNAN isNaN
0 1 _JS-NATIVE: _JR-NUMBER-ISNAN isNaN
0 0 _JS-NATIVE: _JR-NUM-VALUEOF valueOf
0 1 _JS-NATIVE: _JR-NUM-TOSTRING toString
0 0 _JS-NATIVE: _JR-OBJ-VALUEOF valueOf
_JS-NF-CTOR 1 _JS-NATIVE: _JR-BOOLEAN Boolean
0 0 _JS-NATIVE: _JR-BOOL-VALUEOF valueOf
0 0 _JS-NATIVE: _JR-BOOL-TOSTRING toString
0 0 _JS-NATIVE: _JR-STR-VALUEOF valueOf
0 0 _JS-NATIVE: _JR-STR-TOSTRING toString
_JS-NF-CTOR 1 _JS-NATIVE: _JR-OBJECT Object
0 1 _JS-NATIVE: _JR-BIGINT BigInt
0 0 _JS-NATIVE: _JR-BIG-VALUEOF valueOf
0 0 _JS-NATIVE: _JR-BIG-TOSTRING toString
0 0 _JS-NATIVE: _JR-SYMBOL Symbol
0 0 _JS-NATIVE: _JR-SYM-VALUEOF valueOf
0 0 _JS-NATIVE: _JR-SYM-TOSTRING toString
0 1 _JS-NATIVE: _JR-SYM-TOPRIM [Symbol.toPrimitive]
0 0 _JS-NATIVE: _JR-FPROTO
0 0 _JS-NATIVE: _JR-FN-TOSTRING toString
0 1 _JS-NATIVE: _JR-EVAL eval
_JS-NF-CTOR 7 _JS-NATIVE: _JR-DATE Date
0 0 _JS-NATIVE: _JR-DATE-VALUEOF valueOf
0 0 _JS-NATIVE: _JR-DATE-GETTIME getTime
0 0 _JS-NATIVE: _JR-DATE-TOSTRING toString
0 1 _JS-NATIVE: _JR-DATE-TOPRIM [Symbol.toPrimitive]

\ Property keys every function carries are made once per context.
_JS-SLOT: _JS-RS-LENGTH
_JS-SLOT: _JS-RS-NAME
_JS-SLOT: _JS-RS-PROTOTYPE
_JS-SLOT: _JS-RS-CONSTRUCTOR
_JS-SLOT: _JS-RS-EMPTY
: _JS-SLOT-KEY  ( addr len slot ctx -- key )
    TUCK _JS-REALM-SLOT DUP @ ?DUP IF NIP NIP NIP NIP EXIT THEN >R _JS-COPY-NAME DUP R> ! ;
: _JS-LENGTH-KEY  ( ctx -- key )  >R S" length" _JS-RS-LENGTH R> _JS-SLOT-KEY ;
: _JS-NAME-KEY  ( ctx -- key )  >R S" name" _JS-RS-NAME R> _JS-SLOT-KEY ;
: _JS-PROTOTYPE-KEY  ( ctx -- key )  >R S" prototype" _JS-RS-PROTOTYPE R> _JS-SLOT-KEY ;
: _JS-CONSTRUCTOR-KEY  ( ctx -- key )  >R S" constructor" _JS-RS-CONSTRUCTOR R> _JS-SLOT-KEY ;
: _JS-EMPTY-STRING  ( ctx -- string )  >R S" " _JS-RS-EMPTY R> _JS-SLOT-KEY ;

: _JS-BOOL  ( flag ctx -- value )
    DROP IF _JS-V-TRUE ELSE _JS-V-FALSE THEN ;
: _JS-OBJECT?  ( value -- flag )
    _JS-TAG DUP JS-FUNCTION = OVER JS-OBJECT = OR SWAP JS-ARRAY = OR ;
: _JS-NAN?  ( bits -- flag )  0x7FFFFFFFFFFFFFFF AND 0x7FF0000000000000 U> ;
: _JS-TRUTH  ( value -- flag )
    DUP 256 U< IF 8 AND 0<> EXIT THEN
    DUP _JS-NUM-BIAS U< 0= IF
        _JS-UNBOX DUP _JS-NAN? IF DROP FALSE ELSE 2* 0<> THEN EXIT THEN
    DUP _JS-KIND @ CASE
        JS-STRING OF _JS-DATA @ 0<> ENDOF
        JS-BIGINT OF _JS-AUX @ 0<> ENDOF
        NIP TRUE SWAP
    ENDCASE ;
: _JS-STRICT=  ( left right -- flag )
    2DUP _JS-TAG SWAP _JS-TAG <> IF 2DROP FALSE EXIT THEN
    DUP _JS-TAG CASE
        JS-NUMBER OF _JS-UNBOX SWAP _JS-UNBOX F64= ENDOF
        JS-BIGINT OF _JS-BIG-CMP 0= ENDOF
        JS-STRING OF _JS-NAME= ENDOF >R = R>
    ENDCASE ;

: _JS-STRING+  ( left right ctx -- result )
    >R 2DUP _JS-DATA @ SWAP _JS-DATA @ + R> _JS-STRING-SPACE >R
    OVER _JS-TEXT R@ _JS-HEADER + SWAP CMOVE
    _JS-TEXT ROT _JS-DATA @ R@ _JS-HEADER + + SWAP CMOVE R> ;

: _JS-SYMBOL  ( description|0 ctx -- symbol )
    JS-SYMBOL SWAP _JS-NODE TUCK _JS-A ! ;
\ The well-known symbols, made once per context; each slot holds the symbol
\ whose description names it.
_JS-SLOT: _JS-RS-SYM-ASYNC-ITERATOR
_JS-SLOT: _JS-RS-SYM-HAS-INSTANCE
_JS-SLOT: _JS-RS-SYM-SPREADABLE
_JS-SLOT: _JS-RS-SYM-ITERATOR
_JS-SLOT: _JS-RS-SYM-MATCH
_JS-SLOT: _JS-RS-SYM-MATCH-ALL
_JS-SLOT: _JS-RS-SYM-REPLACE
_JS-SLOT: _JS-RS-SYM-SEARCH
_JS-SLOT: _JS-RS-SYM-SPECIES
_JS-SLOT: _JS-RS-SYM-SPLIT
_JS-SLOT: _JS-RS-SYM-TO-PRIMITIVE
_JS-SLOT: _JS-RS-SYM-TO-STRING-TAG
_JS-SLOT: _JS-RS-SYM-UNSCOPABLES
: _JS-WELL-KNOWN-SYMBOL  ( slot addr len ctx -- symbol )
    >R ROT R@ _JS-REALM-SLOT DUP @ ?DUP IF NIP NIP NIP R> DROP EXIT THEN
    -ROT R@ _JS-COPY-NAME R@ _JS-SYMBOL DUP ROT ! R> DROP ;
: _JS-TO-PRIM-KEY  ( ctx -- symbol )
    >R _JS-RS-SYM-TO-PRIMITIVE S" Symbol.toPrimitive" R> _JS-WELL-KNOWN-SYMBOL ;
: _JS-SYMBOL-TEXT  ( symbol ctx -- string )
    >R _JS-A @ S" Symbol(" R@ _JS-COPY-NAME SWAP ?DUP IF R@ _JS-STRING+ THEN
    S" )" R@ _JS-COPY-NAME R> _JS-STRING+ ;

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
\ An integer below 2^53 in magnitude prints as its decimal digits, the
\ spelling the general formatter also gives it.
: _JS-DIGITS  ( u -- count )  1 SWAP BEGIN 10 / DUP WHILE SWAP 1+ SWAP REPEAT DROP ;
: _JS-INT-TEXT  ( n ctx -- str )
    >R DUP ABS DUP _JS-DIGITS 2 PICK 0< IF 1+ THEN
    DUP 2* R> _JS-STRING-SPACE DUP _JS-HEADER + ROT 2* + ROT
    BEGIN 10 /MOD SWAP [CHAR] 0 + ROT 2 - TUCK W! SWAP DUP 0= UNTIL DROP
    ROT 0< IF 2 - [CHAR] - SWAP W! ELSE DROP THEN ;
: _JS-NUM-TEXT  ( bits ctx -- str )
    >R DUP _JS-NAN? IF DROP S" NaN" R> _JS-COPY-NAME EXIT THEN
    DUP 2* 0= IF DROP S" 0" R> _JS-COPY-NAME EXIT THEN
    DUP 0x7FFFFFFFFFFFFFFF AND 0x7FF0000000000000 = IF
        0< IF S" -Infinity" ELSE S" Infinity" THEN R> _JS-COPY-NAME EXIT THEN
    DUP 0x7FFFFFFFFFFFFFFF AND 0x4340000000000000 U< IF
        DUP DUP F64>S DUP S>F64 ROT F64= IF NIP R> _JS-INT-TEXT EXIT THEN DROP THEN
    136 _JS-LINK R@ _JS-ALLOC _JS-HEADER + DUP 136 0 FILL DUP -1000 SWAP _JS-DPOINT !
    OVER 0< IF [CHAR] - OVER _JS-DPUT THEN
    SWAP 0x7FFFFFFFFFFFFFFF AND NUM-FP64 2 PICK 32 R@ _JS-WS NDEC-FORMAT
    IF JS-E-INTERNAL THROW THEN OVER _JS-SPLIT-DECIMAL
    DUP _JS-DECIMAL-TEXT DUP _JS-DOUT SWAP _JS-DUSED @ R> _JS-COPY-NAME ;

: _JS-TO-STRING  ( value ctx -- string )
    >R DUP _JS-TAG CASE
        JS-UNDEFINED OF DROP S" undefined" ENDOF JS-NULL OF DROP S" null" ENDOF
        JS-BOOLEAN OF _JS-TRUTH IF S" true" ELSE S" false" THEN ENDOF
        JS-STRING OF R> DROP EXIT ENDOF JS-NUMBER OF _JS-UNBOX R> _JS-NUM-TEXT EXIT ENDOF
        JS-BIGINT OF 10 R> _JS-BIG-TEXT EXIT ENDOF
        JS-SYMBOL OF JS-E-TYPE THROW ENDOF
        JS-E-UNSUPPORTED THROW
    ENDCASE R> _JS-COPY-NAME ;
: _JS-AS-NUM  ( value ctx -- bits )
    OVER _JS-TAG CASE
        JS-NUMBER OF DROP _JS-UNBOX ENDOF JS-NULL OF 2DROP 0 ENDOF
        JS-BOOLEAN OF DROP _JS-TRUTH IF 0x3FF0000000000000 ELSE 0 THEN ENDOF
        JS-STRING OF _JS-STRING-NUM ENDOF JS-UNDEFINED OF 2DROP _JS-QNAN ENDOF
        JS-BIGINT OF JS-E-TYPE THROW ENDOF
        JS-SYMBOL OF JS-E-TYPE THROW ENDOF
        JS-E-UNSUPPORTED THROW
    ENDCASE ;
: _JS-TYPE-NAME  ( value ctx -- string )
    >R _JS-TAG CASE JS-UNDEFINED OF S" undefined" ENDOF JS-STRING OF S" string" ENDOF
        JS-NUMBER OF S" number" ENDOF JS-BOOLEAN OF S" boolean" ENDOF
        JS-BIGINT OF S" bigint" ENDOF JS-SYMBOL OF S" symbol" ENDOF
        JS-FUNCTION OF S" function" ENDOF >R S" object" R> ENDCASE R> _JS-COPY-NAME ;

\ Object D owns the property list and E the prototype. Numeric array indices
\ are canonical decimal names in the range admitted by ECMAScript.
: _JS-INDEX  ( key -- u|-1 )
    DUP _JS-TAG JS-STRING <> IF DROP -1 EXIT THEN
    _JS-TEXT DUP 0= OVER 20 U> OR IF 2DROP -1 EXIT THEN
    DUP 2 > IF OVER W@ [CHAR] 0 = IF 2DROP -1 EXIT THEN THEN
    0 -ROT 2/ 0 ?DO DUP I 2* + W@ [CHAR] 0 - DUP 10 U< 0= IF
        2DROP DROP -1 UNLOOP EXIT THEN ROT 10 * + SWAP LOOP DROP
    DUP 0xFFFFFFFF U< 0= IF DROP -1 THEN ;
: _JS-STRING-VALUE  ( value -- string|0 )
    DUP _JS-TAG JS-OBJECT = IF _JS-A @ THEN
    DUP _JS-TAG JS-STRING <> IF DROP 0 THEN ;
: _JS-STRING-FIELD?  ( key string -- flag )
    OVER S" length" _JS-SPELLS? IF 2DROP TRUE EXIT THEN
    _JS-DATA @ 2/ SWAP _JS-INDEX SWAP U< ;
: _JS-OWN  ( name obj -- binding|0 )  _JS-D @ _JS-FIND ;
: _JS-PROP-SLOT  ( binding -- addr )
    DUP _JS-F @ ?DUP IF NIP THEN _JS-C ;
\ Virtual own properties: an array's length (1); a String object's length (2)
\ and indices (3); a built-in function's length (4) and name (5); a method of
\ a built-in object whose methods are not made yet (6).
: _JS-MEMBER-KIND  ( key obj -- kind )
    _JS-B @ _JS-UNBOX BEGIN DUP @ ?DUP WHILE
        _JS-REC-NAME 3 PICK -ROT _JS-SPELLS? IF 2DROP 6 EXIT THEN CELL+ REPEAT 2DROP 0 ;
: _JS-STRING-KIND  ( key value -- kind )
    DUP _JS-TAG JS-STRING <> IF 2DROP 0 EXIT THEN
    OVER S" length" _JS-SPELLS? IF 2DROP 2 EXIT THEN
    _JS-DATA @ 2/ SWAP _JS-INDEX SWAP U< IF 3 ELSE 0 THEN ;
: _JS-VIRTUAL  ( key obj -- kind )
    DUP _JS-TAG CASE
        JS-ARRAY OF DROP S" length" _JS-SPELLS? IF 1 ELSE 0 THEN ENDOF
        JS-FUNCTION OF
            DUP _JS-AUX @ _JS-UNMADE AND IF 2DUP _JS-MEMBER-KIND ?DUP IF NIP NIP EXIT THEN THEN
            DUP _JS-DATA @ 0= SWAP _JS-AUX @ _JS-META-OWN AND OR IF DROP 0 ELSE
                DUP S" length" _JS-SPELLS? IF DROP 4 ELSE S" name" _JS-SPELLS? IF 5 ELSE 0 THEN THEN
            THEN ENDOF
        JS-OBJECT OF DUP _JS-AUX @ _JS-UNMADE AND IF _JS-MEMBER-KIND ELSE _JS-A @ _JS-STRING-KIND THEN ENDOF
        JS-STRING OF _JS-STRING-KIND ENDOF
        >R 2DROP 0 R>
    ENDCASE ;
: _JS-STRING-UNIT  ( index string ctx -- str )
    >R _JS-HEADER + SWAP 2* + W@ 2 R@ _JS-STRING-SPACE TUCK _JS-HEADER + W! R> DROP ;
\ The numbers module supplies the word ( obj ctx -- ) that makes the
\ methods of a built-in object whose methods are not made yet.
VARIABLE _JS-MEMBER-MAKER ( holds: xt( obj ctx -- ) )
: _JS-MAKE-MEMBERS  ( obj ctx -- )
    OVER _JS-AUX @ _JS-UNMADE AND IF _JS-MEMBER-MAKER @ EXECUTE ELSE 2DROP THEN ;
\ A virtual property's value and binding flags; a method not made yet is
\ made, with its object's other methods.
: _JS-VIRTUAL-DESC  ( key obj kind ctx -- value flags )
    >R DUP 6 = IF DROP DUP R@ _JS-MAKE-MEMBERS _JS-OWN DUP _JS-PROP-SLOT @ SWAP _JS-DATA @ R> DROP EXIT THEN
    DUP 1 = IF DROP NIP DUP _JS-DATA @ S>F64 R@ _JS-NUM SWAP _JS-AUX @ _JS-LEN-FIXED AND
        IF 102 ELSE 98 THEN R> DROP EXIT THEN
    DUP 4 = IF DROP NIP _JS-DATA @ _JS-REC-LENGTH @ S>F64 R> _JS-NUM 71 EXIT THEN
    DUP 5 = IF DROP NIP _JS-DATA @ _JS-REC-NAME R> _JS-COPY-NAME 71 EXIT THEN
    2 = IF NIP _JS-STRING-VALUE _JS-DATA @ 2/ S>F64 R> _JS-NUM 102 EXIT THEN
    _JS-STRING-VALUE SWAP _JS-INDEX SWAP R> _JS-STRING-UNIT 38 ;
\ What a write of KEY meets along OBJ's prototype chain, in one walk: the
\ first own binding of KEY and the object that holds it. Virtual properties
\ do not stop the walk.
: _JS-WRITE-FIND  ( key obj -- binding|0 owner|0 )
    BEGIN DUP WHILE 2DUP _JS-OWN ?DUP IF ROT DROP SWAP EXIT THEN _JS-E @ REPEAT NIP 0 ;
: _JS-NEW-PROP  ( key obj ctx -- binding )
    >R _JS-D 2 SWAP R> _JS-ADD-ENTRY ;
\ Attribute sets: a method is writable and configurable but not enumerable;
\ fixed metadata is also read-only; a constant is neither writable nor
\ configurable.
66 CONSTANT _JS-ATTR-METHOD
71 CONSTANT _JS-ATTR-FIXED
103 CONSTANT _JS-ATTR-CONST
: _JS-OWN-PROP!  ( value key object flags ctx -- )
    >R SWAP _JS-D R> _JS-ADD-ENTRY _JS-C ! ;
\ A binding that becomes the oldest of its list.
: _JS-APPEND-ENTRY  ( name flags head-addr ctx -- binding )
    DUP >R _JS-BINDING SWAP _JS-NODE ROT OVER _JS-DATA ! ROT OVER _JS-B !
    OVER DUP @ _JS-INDEXED? IF @ _JS-A THEN BEGIN DUP @ WHILE @ _JS-A REPEAT OVER SWAP !
    OVER @ _JS-INDEXED? IF DUP 2 PICK @ R@ _JS-INDEX-ADD ROT !
    ELSE OVER @ _JS-LONG? IF OVER @ 32 R@ _JS-NEW-INDEX ROT ! ELSE NIP THEN THEN R> DROP ;
\ A built-in function's length and name become real, oldest properties, in
\ the order a built-in function is given them.
: _JS-OWN-META  ( fn ctx -- )
    >R DUP _JS-AUX @ _JS-META-OWN AND IF DROP R> DROP EXIT THEN
    DUP _JS-AUX DUP @ _JS-META-OWN OR SWAP !
    DUP _JS-DATA @ _JS-REC-NAME R@ _JS-COPY-NAME
    R@ _JS-NAME-KEY _JS-ATTR-FIXED 3 PICK _JS-D R@ _JS-APPEND-ENTRY _JS-C !
    DUP _JS-DATA @ _JS-REC-LENGTH @ S>F64 R@ _JS-NUM
    R@ _JS-LENGTH-KEY _JS-ATTR-FIXED 3 PICK _JS-D R@ _JS-APPEND-ENTRY _JS-C ! DROP R> DROP ;
\ ArraySetLength once the new length is known: a longer length is only
\ recorded; for a shorter one, elements at or above it go, from the top
\ down, until a non-configurable one stops the deletion above itself.
\ FALSE when one did.
: _JS-TRUNCATE  ( newlen array -- flag )
    2DUP _JS-DATA @ U< 0= IF _JS-DATA ! TRUE EXIT THEN
    OVER >R DUP >R _JS-D @ _JS-FIRST BEGIN ?DUP WHILE
        DUP _JS-DATA @ _JS-NONCONFIG AND IF
            DUP _JS-B @ _JS-INDEX DUP -1 <> IF 1+ ROT MAX SWAP ELSE DROP THEN THEN
        _JS-A @ REPEAT
    R@ _JS-D DUP @ _JS-FIRST OVER ! BEGIN DUP @ ?DUP WHILE
        DUP _JS-B @ _JS-INDEX DUP -1 <> IF 3 PICK U< 0= ELSE DROP FALSE THEN
        IF _JS-A @ OVER ! ELSE NIP _JS-A THEN REPEAT DROP
    DUP R> _JS-DATA ! R> = ;
: _JS-REFUSE  ( ctx -- )  _JS-STRICT @ IF JS-E-TYPE THROW THEN ;
\ Setting an array's length: a read-only length refuses before converting.
\ The interpreter converts an object value in the guest through the hook.
: _JS-LENGTH-BITS!  ( bits array ctx -- )
    >R SWAP DUP 0 F64< OVER 0x41EFFFFFFFE00000 SWAP F64< OR IF JS-E-RANGE THROW THEN
    DUP F64>S DUP S>F64 ROT F64= 0= IF JS-E-RANGE THROW THEN
    SWAP _JS-TRUNCATE 0= IF R> _JS-REFUSE ELSE R> DROP THEN ;
VARIABLE _JS-LENGTH-OBJECT
: _JS-ARRAY-LENGTH!  ( value array ctx -- )
    >R DUP _JS-AUX @ _JS-LEN-FIXED AND IF 2DROP R> _JS-REFUSE EXIT THEN
    OVER _JS-OBJECT? IF R> _JS-LENGTH-OBJECT @ EXECUTE EXIT THEN
    SWAP R@ _JS-AS-NUM SWAP R> _JS-LENGTH-BITS! ;
\ A new own property: refused on a non-extensible object, and on an array
\ at or past a read-only length; an index past the length extends it.
: _JS-ADD-OWN  ( key obj ctx -- binding|0 )
    >R DUP _JS-AUX @ _JS-NOEXT AND IF 2DROP R> _JS-REFUSE 0 EXIT THEN
    DUP _JS-TAG JS-ARRAY = IF OVER _JS-INDEX DUP -1 <> IF
        OVER _JS-DATA @ OVER U> 0= IF
            OVER _JS-AUX @ _JS-LEN-FIXED AND IF DROP 2DROP R> _JS-REFUSE 0 EXIT THEN
            1+ OVER _JS-DATA ! ELSE DROP THEN
        ELSE DROP THEN THEN
    R> _JS-NEW-PROP ;
\ A data write given what the search met. A string's field, a built-in
\ function's virtual length or name and a read-only binding refuse it, an
\ array's length sets the length, an own binding takes the value, and
\ otherwise a new own property does, if the object admits one, once the
\ object's methods are made.
: _JS-PROP-SET  ( value key obj binding owner ctx -- )
    >R 2 PICK _JS-STRING-VALUE ?DUP IF 4 PICK SWAP _JS-STRING-FIELD? IF
        2DROP 2DROP DROP R> _JS-REFUSE EXIT THEN THEN
    2 PICK _JS-TAG JS-ARRAY = IF
        3 PICK S" length" _JS-SPELLS? IF 2DROP NIP R> _JS-ARRAY-LENGTH! EXIT THEN THEN
    2 PICK _JS-TAG JS-FUNCTION = IF 3 PICK 3 PICK _JS-VIRTUAL DUP 6 <> AND IF
        2DROP 2DROP DROP R> _JS-REFUSE EXIT THEN THEN
    OVER IF OVER _JS-DATA @ 4 AND IF 2DROP 2DROP DROP R> _JS-REFUSE EXIT THEN THEN
    2 PICK = IF NIP NIP _JS-PROP-SLOT ! R> DROP EXIT THEN
    DROP DUP _JS-AUX @ _JS-UNMADE AND IF
        DUP R@ _JS-MAKE-MEMBERS 2DUP _JS-OWN ?DUP IF NIP NIP _JS-PROP-SLOT ! R> DROP EXIT THEN THEN
    R@ _JS-ADD-OWN ?DUP IF _JS-PROP-SLOT ! ELSE DROP THEN R> DROP ;
: _JS-PROP!  ( value key obj ctx -- )  >R 2DUP _JS-WRITE-FIND R> _JS-PROP-SET ;
\ The Array module makes Array.prototype, with its constructor, the first
\ time a context needs it.
_JS-SLOT: _JS-RS-ARRAY-PROTO
: _JS-OBJECT-PROTO  ( ctx -- proto )  _JS-GOBJECT @ _JS-E @ ;
VARIABLE _JS-MAKE-ARRAY-PROTO  ' _JS-OBJECT-PROTO _JS-MAKE-ARRAY-PROTO !
: _JS-ARRAY-PROTO  ( ctx -- proto )
    _JS-RS-ARRAY-PROTO OVER _JS-REALM-SLOT @ ?DUP IF NIP EXIT THEN _JS-MAKE-ARRAY-PROTO @ EXECUTE ;
: _JS-PLAIN  ( tag ctx -- object )
    DUP >R _JS-NODE DUP _JS-TAG JS-FUNCTION = IF R@ _JS-FPROTO @ ?DUP IF
        OVER _JS-E ! R> DROP EXIT THEN THEN
    DUP _JS-TAG JS-ARRAY = IF R> _JS-ARRAY-PROTO OVER _JS-E ! EXIT THEN
    R> _JS-GOBJECT @ ?DUP IF _JS-E @ OVER _JS-E ! THEN ;
: _JS-NAMED!  ( value obj addr len ctx -- )
    DUP >R _JS-COPY-NAME SWAP R> _JS-PROP! ;
: _JS-OWN-NAME!  ( value obj addr len ctx -- )
    DUP >R _JS-COPY-NAME SWAP R> _JS-NEW-PROP _JS-C ! ;
: _JS-LITERAL-PROP!  ( value key obj ctx -- )
    >R 2DUP _JS-OWN ?DUP IF NIP NIP ELSE R@ _JS-NEW-PROP THEN
    2 OVER _JS-DATA ! _JS-C ! R> DROP ;
