\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Ordinary primitive wrappers and their realm-owned prototypes.
PROVIDED akashic-js-wrappers
REQUIRE numbers.f

\ The String module supplies the tables of String's methods and statics.
CREATE _JS-NO-METHODS  0 ,
VARIABLE _JS-STRING-METHODS  _JS-NO-METHODS _JS-STRING-METHODS !
VARIABLE _JS-STRING-STATICS  _JS-NO-METHODS _JS-STRING-STATICS !
\ A built-in method keyed by Symbol.iterator: writable and configurable,
\ not enumerable. The iteration module supplies String.prototype's.
: _JS-ITERATOR-METHOD  ( object record ctx -- )
    >R R@ _JS-NATIVE-FUNCTION _JS-RS-SYM-ITERATOR S" Symbol.iterator" R@ _JS-WELL-KNOWN-SYMBOL ROT
    _JS-ATTR-METHOD R> _JS-OWN-PROP! ;
VARIABLE _JS-STRING-ITERATOR  0 _JS-STRING-ITERATOR !
: _JS-MAKE-STRING  ( ctx -- ctor )
    >R _JR-STRING R@ _JS-NATIVE-FUNCTION
    JS-OBJECT R@ _JS-PLAIN R@ _JS-LINK-PROTO
    S" " R@ _JS-COPY-NAME OVER _JS-A ! DUP _JS-STRING-ITERATOR @ R@ _JS-ITERATOR-METHOD
    _JS-STRING-METHODS @ R@ _JS-METHODS DUP _JS-STRING-STATICS @ R> _JS-METHODS ;
: _JS-MAKE-BOOLEAN  ( ctx -- ctor )
    >R _JR-BOOLEAN R@ _JS-NATIVE-FUNCTION
    JS-OBJECT R@ _JS-PLAIN R@ _JS-LINK-PROTO
    FALSE R@ _JS-BOOL OVER _JS-A !
    DUP _JR-BOOL-VALUEOF R@ _JS-NATIVE-METHOD
    _JR-BOOL-TOSTRING R> _JS-NATIVE-METHOD ;
\ A prototype's Symbol.toStringTag names its kind for Object.prototype.toString.
: _JS-TAG!  ( proto addr len ctx -- proto )
    DUP >R _JS-COPY-NAME _JS-RS-SYM-TO-STRING-TAG S" Symbol.toStringTag" R@ _JS-WELL-KNOWN-SYMBOL
    2 PICK TRUE R> _JS-READONLY-PROP ;
: _JS-MAKE-BIGINT  ( ctx -- ctor )
    >R _JR-BIGINT R@ _JS-NATIVE-FUNCTION
    JS-OBJECT R@ _JS-PLAIN R@ _JS-LINK-PROTO S" BigInt" R@ _JS-TAG!
    DUP _JR-BIG-VALUEOF R@ _JS-NATIVE-METHOD
    _JR-BIG-TOSTRING R> _JS-NATIVE-METHOD ;
: _JS-MAKE-SYMBOL  ( ctx -- ctor )
    >R _JR-SYMBOL R@ _JS-NATIVE-FUNCTION
    JS-OBJECT R@ _JS-PLAIN R@ _JS-LINK-PROTO
    S" Symbol" R@ _JS-TAG! DUP _JR-SYM-VALUEOF R@ _JS-NATIVE-METHOD
    DUP _JR-SYM-TOSTRING R@ _JS-NATIVE-METHOD
    _JR-SYM-TOPRIM R@ _JS-NATIVE-FUNCTION
    R@ _JS-TO-PRIM-KEY ROT TRUE R@ _JS-READONLY-PROP
    R@ _JS-TO-PRIM-KEY OVER S" toPrimitive" R@ _JS-FIXED-NAME
    _JS-RS-SYM-ASYNC-ITERATOR S" Symbol.asyncIterator" R@ _JS-WELL-KNOWN-SYMBOL OVER S" asyncIterator" R@ _JS-FIXED-NAME
    _JS-RS-SYM-HAS-INSTANCE S" Symbol.hasInstance" R@ _JS-WELL-KNOWN-SYMBOL OVER S" hasInstance" R@ _JS-FIXED-NAME
    _JS-RS-SYM-SPREADABLE S" Symbol.isConcatSpreadable" R@ _JS-WELL-KNOWN-SYMBOL
    OVER S" isConcatSpreadable" R@ _JS-FIXED-NAME
    _JS-RS-SYM-ITERATOR S" Symbol.iterator" R@ _JS-WELL-KNOWN-SYMBOL OVER S" iterator" R@ _JS-FIXED-NAME
    _JS-RS-SYM-MATCH S" Symbol.match" R@ _JS-WELL-KNOWN-SYMBOL OVER S" match" R@ _JS-FIXED-NAME
    _JS-RS-SYM-MATCH-ALL S" Symbol.matchAll" R@ _JS-WELL-KNOWN-SYMBOL OVER S" matchAll" R@ _JS-FIXED-NAME
    _JS-RS-SYM-REPLACE S" Symbol.replace" R@ _JS-WELL-KNOWN-SYMBOL OVER S" replace" R@ _JS-FIXED-NAME
    _JS-RS-SYM-SEARCH S" Symbol.search" R@ _JS-WELL-KNOWN-SYMBOL OVER S" search" R@ _JS-FIXED-NAME
    _JS-RS-SYM-SPECIES S" Symbol.species" R@ _JS-WELL-KNOWN-SYMBOL OVER S" species" R@ _JS-FIXED-NAME
    _JS-RS-SYM-SPLIT S" Symbol.split" R@ _JS-WELL-KNOWN-SYMBOL OVER S" split" R@ _JS-FIXED-NAME
    _JS-RS-SYM-TO-STRING-TAG S" Symbol.toStringTag" R@ _JS-WELL-KNOWN-SYMBOL OVER S" toStringTag" R@ _JS-FIXED-NAME
    _JS-RS-SYM-UNSCOPABLES S" Symbol.unscopables" R@ _JS-WELL-KNOWN-SYMBOL OVER S" unscopables" R> _JS-FIXED-NAME ;
: _JS-CTOR  ( tag ctx -- constructor )
    >R DUP R@ _JS-CTOR-SLOT DUP @ ?DUP IF NIP NIP R> DROP EXIT THEN SWAP CASE
        JS-NUMBER OF R@ _JS-MAKE-NUMBER ENDOF
        JS-BOOLEAN OF R@ _JS-MAKE-BOOLEAN ENDOF
        JS-STRING OF R@ _JS-MAKE-STRING ENDOF
        JS-BIGINT OF R@ _JS-MAKE-BIGINT ENDOF
        JS-SYMBOL OF R@ _JS-MAKE-SYMBOL ENDOF
        JS-E-UNSUPPORTED THROW
    ENDCASE TUCK SWAP ! R> DROP ;
: _JS-TO-OBJECT  ( value ctx -- object )
    OVER _JS-OBJECT? IF DROP EXIT THEN
    OVER _JS-TAG DUP JS-UNDEFINED = OVER JS-NULL = OR IF JS-E-TYPE THROW THEN
    OVER _JS-CTOR _JS-F @ SWAP JS-OBJECT SWAP _JS-PLAIN TUCK _JS-E ! TUCK _JS-A ! ;
