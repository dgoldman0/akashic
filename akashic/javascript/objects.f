\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Object and Function built-ins: own keys, descriptors and integrity levels.
PROVIDED akashic-js-objects
REQUIRE library.f

\ A list is an array without a prototype. Library code fills it without
\ reaching a setter that a script defined on Array.prototype.
: _JS-NEW-LIST  ( ctx -- list )  JS-ARRAY SWAP _JS-NODE ;
: _JS-INDEX-KEY  ( u ctx -- key )  >R S>F64 R> _JS-NUM-TEXT ;
: _JS-LIST-PUSH  ( value list ctx -- )
    >R DUP _JS-DATA @ R@ _JS-INDEX-KEY SWAP R> _JS-PROP! ;
: _JS-LIST@  ( index list ctx -- value )  >R SWAP R@ _JS-INDEX-KEY SWAP R> _JS-PROP@ ;

\ Own properties, including virtual ones. The global object makes a global
\ on its first lookup.
: _JS-OWN-PROPERTY  ( key obj ctx -- binding|0 )
    2DUP _JS-GOBJECT @ = IF NIP _JS-GLOBAL-BINDING ELSE DROP _JS-OWN THEN ;
: _JS-HAS-OWN  ( key obj ctx -- flag )
    >R 2DUP _JS-VIRTUAL IF 2DROP R> DROP TRUE EXIT THEN R> _JS-OWN-PROPERTY 0<> ;
: _JS-ENUMERABLE-OWN?  ( key obj ctx -- flag )
    >R 2DUP _JS-VIRTUAL ?DUP IF NIP NIP 3 = R> DROP EXIT THEN
    R> _JS-OWN-PROPERTY ?DUP IF _JS-DATA @ _JS-NONENUM AND 0= ELSE FALSE THEN ;

\ FromPropertyDescriptor: a new object with the fields in specification order.
: _JS-FIELD!  ( value object addr len ctx -- )  DUP >R _JS-COPY-NAME SWAP 2 R> _JS-OWN-PROP! ;
: _JS-FROM-DATA  ( value flags ctx -- desc )
    >R JS-OBJECT R@ _JS-PLAIN ROT OVER S" value" R@ _JS-FIELD!
    OVER 4 AND 0= R@ _JS-BOOL OVER S" writable" R@ _JS-FIELD!
    OVER _JS-NONENUM AND 0= R@ _JS-BOOL OVER S" enumerable" R@ _JS-FIELD!
    SWAP _JS-NONCONFIG AND 0= R@ _JS-BOOL OVER S" configurable" R> _JS-FIELD! ;
: _JS-FROM-ACCESSOR  ( getter setter flags ctx -- desc )
    >R JS-OBJECT R@ _JS-PLAIN 3 ROLL OVER S" get" R@ _JS-FIELD!
    ROT OVER S" set" R@ _JS-FIELD!
    OVER _JS-NONENUM AND 0= R@ _JS-BOOL OVER S" enumerable" R@ _JS-FIELD!
    SWAP _JS-NONCONFIG AND 0= R@ _JS-BOOL OVER S" configurable" R> _JS-FIELD! ;
: _JS-GET-OWN  ( key obj ctx -- desc|undefined )
    >R 2DUP _JS-VIRTUAL ?DUP IF R@ _JS-VIRTUAL-DESC R> _JS-FROM-DATA EXIT THEN
    R@ _JS-OWN-PROPERTY ?DUP 0= IF R> DROP 0 EXIT THEN
    DUP _JS-DATA @ _JS-ACCESSOR AND IF
        DUP _JS-D @ OVER _JS-E @ ROT _JS-DATA @ R> _JS-FROM-ACCESSOR EXIT THEN
    DUP _JS-PROP-SLOT @ SWAP _JS-DATA @ R> _JS-FROM-DATA ;

\ OrdinaryOwnPropertyKeys: integer indices in ascending order, then the other
\ string keys, then symbols, each in creation order. A record holds the object
\ (A), the result (B), a node whose space lists the bindings in creation order
\ (C) with their count (DATA), a node whose space holds the index pairs (D)
\ and WHICH (AUX): 1 strings, 2 symbols, 4 enumerable keys only. Its fields
\ are values, so a collection while it is in use keeps all three nodes. A
\ built-in object's methods, never enumerable, are made only for a list that
\ takes keys that are not enumerable.
: _JS-OK-PAIR  ( pairs i -- addr )  4 LSHIFT + ;
: _JS-SORT-PAIRS  ( pairs n -- )
    DUP 2 < IF 2DROP EXIT THEN
    1 ?DO
        DUP I _JS-OK-PAIR DUP @ SWAP CELL+ @ I
        BEGIN DUP 0> IF 3 PICK OVER 1- _JS-OK-PAIR @ 3 PICK > ELSE FALSE THEN WHILE
            3 PICK OVER 1- _JS-OK-PAIR 4 PICK 2 PICK _JS-OK-PAIR 16 MOVE 1- REPEAT
        3 PICK SWAP _JS-OK-PAIR TUCK CELL+ ! !
    LOOP DROP ;
: _JS-PAIR-ADD  ( index binding pairs -- )
    DUP @ 1+ 2DUP SWAP ! 1- 4 LSHIFT + CELL+ TUCK CELL+ ! ! ;
: _JS-OK-ORDER  ( record ctx -- )
    >R DUP _JS-A @ _JS-D @ _JS-FIRST 0 OVER BEGIN ?DUP WHILE SWAP 1+ SWAP _JS-A @ REPEAT
    DUP 3 PICK _JS-DATA ! DUP 1+ CELLS _JS-LINK R> _JS-ALLOC DUP 4 PICK _JS-C ! _JS-HEADER +
    SWAP BEGIN DUP WHILE 1- 2 PICK OVER CELLS 3 PICK + ! ROT _JS-A @ -ROT REPEAT 2DROP 2DROP ;
: _JS-OK-PAIRS  ( record ctx -- )
    >R DUP _JS-DATA @ 2* 1+ CELLS _JS-LINK R> _JS-ALLOC 2DUP SWAP _JS-D ! _JS-HEADER + 0 OVER !
    SWAP DUP _JS-C @ _JS-HEADER + SWAP _JS-DATA @
    0 ?DO DUP I CELLS + @ DUP _JS-B @ _JS-INDEX DUP -1 = IF 2DROP ELSE SWAP 3 PICK _JS-PAIR-ADD THEN LOOP
    DROP DUP CELL+ SWAP @ _JS-SORT-PAIRS ;
: _JS-OK-WANT?  ( binding record -- flag )
    _JS-AUX @ 4 AND IF _JS-DATA @ _JS-NONENUM AND 0= ELSE DROP TRUE THEN ;
: _JS-OK-EMIT  ( key record ctx -- )  >R _JS-B @ R> _JS-LIST-PUSH ;
: _JS-OK-STRING-INDICES  ( record ctx -- )
    OVER _JS-A @ _JS-STRING-VALUE ?DUP 0= IF 2DROP EXIT THEN _JS-DATA @ 2/
    0 ?DO I OVER _JS-INDEX-KEY 2 PICK 2 PICK _JS-OK-EMIT LOOP 2DROP ;
: _JS-OK-INDEX-KEYS  ( record ctx -- )
    OVER _JS-D @ _JS-HEADER + DUP CELL+ SWAP @
    0 ?DO DUP I _JS-OK-PAIR CELL+ @
        DUP 4 PICK _JS-OK-WANT? IF _JS-B @ 3 PICK 3 PICK _JS-OK-EMIT ELSE DROP THEN LOOP DROP 2DROP ;
: _JS-OK-LENGTH  ( record ctx -- )
    OVER _JS-AUX @ 4 AND IF 2DROP EXIT THEN
    DUP _JS-LENGTH-KEY 2 PICK _JS-A @ _JS-VIRTUAL ?DUP 0= IF 2DROP EXIT THEN
    OVER _JS-LENGTH-KEY 3 PICK 3 PICK _JS-OK-EMIT
    4 = IF DUP _JS-NAME-KEY -ROT _JS-OK-EMIT ELSE 2DROP THEN ;
: _JS-OK-NAMED  ( record ctx symbols? -- )
    2 PICK _JS-C @ _JS-HEADER + 3 PICK _JS-DATA @ 0 ?DO
        DUP I CELLS + @ DUP _JS-B @ DUP _JS-TAG JS-SYMBOL = 4 PICK = IF
            DUP _JS-INDEX -1 = IF SWAP 5 PICK _JS-OK-WANT? IF 4 PICK 4 PICK _JS-OK-EMIT ELSE DROP THEN
            ELSE 2DROP THEN
        ELSE 2DROP THEN
    LOOP 2DROP 2DROP ;
: _JS-OWN-KEYS  ( obj which ctx -- list )
    >R OVER R@ _JS-GOBJECT @ = IF R@ _JS-MAKE-GLOBALS THEN DUP 4 AND 0= IF OVER R@ _JS-MAKE-MEMBERS THEN
    _JS-LINK R@ _JS-NODE TUCK _JS-AUX ! TUCK _JS-A ! R@ _JS-NEW-LIST OVER _JS-B !
    DUP R@ _JS-OK-ORDER DUP R@ _JS-OK-PAIRS
    DUP _JS-AUX @ 1 AND IF
        DUP R@ _JS-OK-STRING-INDICES DUP R@ _JS-OK-INDEX-KEYS DUP R@ _JS-OK-LENGTH
        DUP R@ FALSE _JS-OK-NAMED THEN
    DUP _JS-AUX @ 2 AND IF DUP R@ TRUE _JS-OK-NAMED THEN
    _JS-B @ R> DROP ;

\ Integrity levels. Sealing makes every own property non-configurable, and
\ freezing also makes data properties and an array's length read-only.
: _JS-EXTENSIBLE?  ( obj -- flag )  _JS-AUX @ _JS-NOEXT AND 0= ;
: _JS-PREVENT  ( obj -- )  _JS-AUX DUP @ _JS-NOEXT OR SWAP ! ;
: _JS-SET-INTEGRITY  ( obj frozen? ctx -- )
    >R OVER R@ _JS-GOBJECT @ = IF R@ _JS-MAKE-GLOBALS THEN OVER R@ _JS-MAKE-MEMBERS
    OVER _JS-TAG JS-FUNCTION = IF OVER _JS-DATA @ IF OVER R@ _JS-OWN-META THEN THEN R> DROP
    OVER _JS-PREVENT OVER _JS-D @ _JS-FIRST BEGIN ?DUP WHILE
        DUP _JS-DATA DUP @ _JS-NONCONFIG OR SWAP !
        OVER IF DUP _JS-DATA @ _JS-ACCESSOR AND 0= IF DUP _JS-DATA DUP @ 4 OR SWAP ! THEN THEN
        _JS-A @ REPEAT
    IF DUP _JS-TAG JS-ARRAY = IF DUP _JS-AUX DUP @ _JS-LEN-FIXED OR SWAP ! THEN THEN DROP ;
\ A tagged template's first argument: a frozen array of the cooked strings
\ whose raw property holds a frozen array of the raw ones. The site's
\ TEMPLATE-OBJECT instruction makes it once and keeps it (C); its B lists
\ the parts in order, each a link holding the cooked string (B) and raw (C).
: _JS-TEMPLATE-ARRAY  ( parts raw? ctx -- array )
    >R JS-ARRAY R@ _JS-PLAIN ROT BEGIN ?DUP WHILE
        DUP 3 PICK IF _JS-C ELSE _JS-B THEN @
        2 PICK DUP _JS-DATA @ DUP 1+ 2 PICK _JS-DATA ! S>F64 R@ _JS-NUM-TEXT SWAP R@ _JS-LITERAL-PROP!
        _JS-A @ REPEAT NIP R> DROP ;
: _JX-TEMPLATE-OBJECT  ( instruction ctx -- )
    >R DUP _JS-C @ ?DUP IF NIP R> _JS-PUSH EXIT THEN
    DUP _JS-B @ FALSE R@ _JS-TEMPLATE-ARRAY OVER _JS-B @ TRUE R@ _JS-TEMPLATE-ARRAY
    DUP TRUE R@ _JS-SET-INTEGRITY S" raw" R@ _JS-COPY-NAME 2 PICK _JS-ATTR-CONST R@ _JS-OWN-PROP!
    DUP TRUE R@ _JS-SET-INTEGRITY TUCK SWAP _JS-C ! R> _JS-PUSH ;
' _JX-TEMPLATE-OBJECT _JO-TEMPLATE-OBJECT _JS-OP!

: _JS-TEST-INTEGRITY  ( obj frozen? ctx -- flag )
    >R OVER _JS-EXTENSIBLE? IF 2DROP R> DROP FALSE EXIT THEN
    OVER R@ _JS-GOBJECT @ = IF R@ _JS-MAKE-GLOBALS THEN OVER R> _JS-MAKE-MEMBERS
    OVER _JS-TAG JS-FUNCTION = IF OVER _JS-DATA @ IF OVER _JS-AUX @ _JS-META-OWN AND 0= IF
        2DROP FALSE EXIT THEN THEN THEN
    OVER _JS-TAG JS-ARRAY = OVER AND IF OVER _JS-AUX @ _JS-LEN-FIXED AND 0= IF 2DROP FALSE EXIT THEN THEN
    SWAP _JS-D @ _JS-FIRST BEGIN ?DUP WHILE
        DUP _JS-DATA @ _JS-NONCONFIG AND 0= IF 2DROP FALSE EXIT THEN
        OVER IF DUP _JS-DATA @ DUP _JS-ACCESSOR AND 0= SWAP 4 AND 0= AND IF 2DROP FALSE EXIT THEN THEN
        _JS-A @ REPEAT DROP TRUE ;
\ OrdinarySetPrototypeOf. Object.prototype keeps its null prototype.
: _JS-SET-PROTO  ( obj proto ctx -- flag )
    >R OVER _JS-E @ OVER = IF 2DROP R> DROP TRUE EXIT THEN
    OVER R> _JS-GOBJECT @ _JS-E @ = IF 2DROP FALSE EXIT THEN
    OVER _JS-EXTENSIBLE? 0= IF 2DROP FALSE EXIT THEN
    DUP BEGIN DUP WHILE DUP 3 PICK = IF DROP 2DROP FALSE EXIT THEN _JS-E @ REPEAT DROP
    SWAP _JS-E ! TRUE ;

\ Applying a descriptor. The state record holds the target (A) and key (C),
\ the present fields and Boolean values in DATA, and value, getter and setter
\ in D, E and F, as descriptors.f reads them.
: _JS-DESC-STATE  ( desc key target ctx -- state )
    >R _JS-LINK R@ _JS-NODE TUCK _JS-A ! TUCK _JS-C ! R> SWAP
    6 0 DO I OVER _JS-AUX ! I _JS-DESC-NAME 3 PICK _JS-COPY-NAME 3 PICK _JS-OWN
        ?DUP IF _JS-PROP-SLOT @ OVER _JS-DESC-FIELD! THEN LOOP NIP NIP ;
: _JS-ASKS?  ( state mask -- flag )  SWAP _JS-DATA @ AND 0<> ;
\ A non-configurable, read-only virtual property accepts only a descriptor
\ that changes nothing.
: _JS-CHECK-FIXED  ( value enumerable? state -- )
    >R R@ 512 _JS-ASKS? R@ 48 _JS-ASKS? OR IF JS-E-TYPE THROW THEN
    R@ 8 _JS-ASKS? R@ 2048 _JS-ASKS? AND IF JS-E-TYPE THROW THEN
    R@ 1 _JS-ASKS? IF R@ 256 _JS-ASKS? <> IF JS-E-TYPE THROW THEN ELSE DROP THEN
    R@ 4 _JS-ASKS? IF R@ _JS-D @ _JS-SAME-VALUE? 0= IF JS-E-TYPE THROW THEN ELSE DROP THEN R> DROP ;
\ ArraySetLength through defineProperty; library code has made the value a
\ valid length.
: _JS-DEFINE-LENGTH  ( state ctx -- )
    >R DUP 512 _JS-ASKS? OVER 48 _JS-ASKS? OR IF JS-E-TYPE THROW THEN
    DUP 1 _JS-ASKS? OVER 256 _JS-ASKS? AND IF JS-E-TYPE THROW THEN
    DUP _JS-A @ _JS-AUX @ _JS-LEN-FIXED AND IF
        DUP 8 _JS-ASKS? OVER 2048 _JS-ASKS? AND IF JS-E-TYPE THROW THEN
        DUP 4 _JS-ASKS? IF DUP _JS-D @ R@ _JS-AS-NUM F64>S OVER _JS-A @ _JS-DATA @ <>
            IF JS-E-TYPE THROW THEN THEN DROP R> DROP EXIT THEN
    DUP 4 _JS-ASKS? IF DUP _JS-D @ R@ _JS-AS-NUM F64>S OVER _JS-A @ _JS-TRUNCATE ELSE TRUE THEN
    OVER 8 _JS-ASKS? 2 PICK 2048 _JS-ASKS? 0= AND IF
        OVER _JS-A @ _JS-AUX DUP @ _JS-LEN-FIXED OR SWAP ! THEN
    NIP 0= IF JS-E-TYPE THROW THEN R> DROP ;
\ DefineOwnProperty: the target's methods are made, then virtual properties,
\ then refusal on a non-extensible object or past a read-only array length,
\ then ValidateAndApply.
: _JS-DEFINE-OWN  ( state ctx -- )
    >R DUP _JS-A @ R@ _JS-MAKE-MEMBERS DUP _JS-C @ OVER _JS-A @ _JS-VIRTUAL
    DUP 3 > IF DROP DUP _JS-A @ R@ _JS-OWN-META 0 THEN ?DUP IF
        DUP 1 = IF DROP R> _JS-DEFINE-LENGTH EXIT THEN
        >R DUP _JS-C @ OVER _JS-A @ R> R@ _JS-VIRTUAL-DESC
        _JS-NONENUM AND 0= ROT _JS-CHECK-FIXED R> DROP EXIT THEN
    DUP _JS-C @ OVER _JS-A @ R@ _JS-OWN-PROPERTY 0= IF
        DUP _JS-A @ _JS-EXTENSIBLE? 0= IF JS-E-TYPE THROW THEN
        DUP _JS-A @ _JS-TAG JS-ARRAY = IF DUP _JS-C @ _JS-INDEX DUP -1 <> IF
            OVER _JS-A @ DUP _JS-DATA @ 2 PICK U> 0= IF
                DUP _JS-AUX @ _JS-LEN-FIXED AND IF JS-E-TYPE THROW THEN
                SWAP 1+ SWAP _JS-DATA ! ELSE 2DROP THEN
            ELSE DROP THEN THEN
    THEN R> _JS-INSTALL-DESC DROP ;
\ CreateDataProperty defines an enumerable, writable and configurable value
\ (descriptor bits 2831); a method's property is not enumerable (2575).
: _JS-CREATE-PROP  ( value key obj bits ctx -- )
    >R _JS-LINK R@ _JS-NODE TUCK _JS-DATA ! TUCK _JS-A ! TUCK _JS-C ! TUCK _JS-D ! R> _JS-DEFINE-OWN ;
: _JS-CREATE-DATA  ( value key obj ctx -- )  2831 SWAP _JS-CREATE-PROP ;

\ Object.prototype.toString's built-in tag.
: _JS-BUILTIN-TAG  ( object ctx -- string )
    >R DUP _JS-TAG CASE
        JS-ARRAY OF DROP S" Array" ENDOF JS-FUNCTION OF DROP S" Function" ENDOF
        >R DUP _JS-AUX @ _JS-ARGS-OBJECT AND IF DROP S" Arguments" ELSE
            DUP _JS-AUX @ _JS-ERROR-OBJECT AND IF DROP S" Error" ELSE
            DUP _JS-B @ IF DROP S" Date" ELSE
            _JS-A @ _JS-TAG CASE JS-BOOLEAN OF S" Boolean" ENDOF JS-NUMBER OF S" Number" ENDOF
                JS-STRING OF S" String" ENDOF >R S" Object" R> ENDCASE THEN THEN THEN R>
    ENDCASE R> _JS-COPY-NAME ;

\ Intrinsics for the Object and Function library.
: _JI-IS-OBJECT  ( value ctx -- flag )  >R _JS-OBJECT? R> _JS-BOOL ;
: _JI-IS-ARRAY  ( value ctx -- flag )  >R _JS-TAG JS-ARRAY = R> _JS-BOOL ;
: _JI-OWN-KEYS  ( object which ctx -- list )  >R R@ _JS-AS-NUM F64>S R> _JS-OWN-KEYS ;
: _JI-HAS-OWN  ( object key ctx -- flag )  >R SWAP R@ _JS-HAS-OWN R> _JS-BOOL ;
: _JI-ENUMERABLE-OWN  ( object key ctx -- flag )  >R SWAP R@ _JS-ENUMERABLE-OWN? R> _JS-BOOL ;
: _JI-GET-OWN  ( object key ctx -- desc )  >R SWAP R> _JS-GET-OWN ;
: _JI-DEFINE-OWN  ( object key desc ctx -- object )
    >R 2 PICK -ROT SWAP ROT R@ _JS-DESC-STATE R> _JS-DEFINE-OWN ;
: _JI-CREATE-DATA  ( object key value ctx -- object )
    >R SWAP DUP _JS-TAG JS-NUMBER = IF R@ _JS-TO-STRING THEN SWAP 2 PICK -ROT SWAP ROT R> _JS-CREATE-DATA ;
: _JI-CREATE-METHOD  ( object key value ctx -- object )  >R SWAP 2 PICK 2575 R> _JS-CREATE-PROP ;
: _JI-NEW-LIST  ( ctx -- list )  _JS-NEW-LIST ;
: _JI-NEW-RECORD  ( ctx -- record )  JS-OBJECT SWAP _JS-NODE ;
: _JI-NEW-OBJECT  ( ctx -- object )  JS-OBJECT SWAP _JS-PLAIN ;
: _JI-OBJECT-CREATE  ( proto|null ctx -- object )
    >R DUP _JS-V-NULL = IF DROP 0 THEN JS-OBJECT R> _JS-NODE TUCK _JS-E ! ;
: _JI-LIST-TO-ARRAY  ( list ctx -- array )  OVER SWAP _JS-ARRAY-PROTO SWAP _JS-E ! ;
: _JI-SAME-VALUE  ( a b ctx -- flag )  >R _JS-SAME-VALUE? R> _JS-BOOL ;
: _JI-BUILTIN-TAG  ( object ctx -- string )  _JS-BUILTIN-TAG ;
: _JI-SET-LENGTH  ( fn length ctx -- fn )
    >R OVER R@ _JS-LENGTH-KEY SWAP _JS-ATTR-FIXED R> _JS-OWN-PROP! ;
: _JI-SET-NAME  ( fn name ctx -- fn )
    >R OVER R@ _JS-NAME-KEY SWAP _JS-ATTR-FIXED R> _JS-OWN-PROP! ;
0 0 _JS-NATIVE: _JR-BOUND
_JS-NF-CTOR _JS-NF-OWN-OBJECT OR 0 _JS-NATIVE: _JR-BOUND-NEW
: _JI-BOUND  ( target this list ctx -- fn )
    >R JS-FUNCTION R@ _JS-PLAIN 3 PICK _JS-CONSTRUCTOR? IF _JR-BOUND-NEW ELSE _JR-BOUND THEN
    OVER _JS-DATA ! _JS-META-OWN OVER _JS-AUX ! 3 PICK _JS-E @ OVER _JS-E !
    TUCK _JS-C ! TUCK _JS-B ! TUCK _JS-A ! R> DROP ;
' _JI-IS-OBJECT 1 _JS-IK-PURE _JS-INTRINSIC: IsObject
' _JI-IS-ARRAY 1 _JS-IK-PURE _JS-INTRINSIC: IsArray
' _JI-OWN-KEYS 2 _JS-IK-PURE _JS-INTRINSIC: OwnKeys
' _JI-HAS-OWN 2 _JS-IK-PURE _JS-INTRINSIC: HasOwnProperty
' _JI-ENUMERABLE-OWN 2 _JS-IK-PURE _JS-INTRINSIC: IsEnumerableOwn
' _JI-GET-OWN 2 _JS-IK-PURE _JS-INTRINSIC: GetOwnPropertyDescriptor
' _JI-DEFINE-OWN 3 _JS-IK-PURE _JS-INTRINSIC: DefineOwnProperty
' _JI-CREATE-DATA 3 _JS-IK-PURE _JS-INTRINSIC: CreateDataProperty
' _JI-CREATE-METHOD 3 _JS-IK-PURE _JS-INTRINSIC: CreateMethodProperty
' _JI-NEW-LIST 0 _JS-IK-PURE _JS-INTRINSIC: NewList
' _JI-NEW-RECORD 0 _JS-IK-PURE _JS-INTRINSIC: NewRecord
' _JI-NEW-OBJECT 0 _JS-IK-PURE _JS-INTRINSIC: NewObject
' _JI-OBJECT-CREATE 1 _JS-IK-PURE _JS-INTRINSIC: ObjectCreate
' _JI-LIST-TO-ARRAY 1 _JS-IK-PURE _JS-INTRINSIC: ListToArray
' _JI-SAME-VALUE 2 _JS-IK-PURE _JS-INTRINSIC: SameValue
' _JI-BUILTIN-TAG 1 _JS-IK-PURE _JS-INTRINSIC: BuiltinTag
' _JI-SET-LENGTH 2 _JS-IK-PURE _JS-INTRINSIC: SetFunctionLength
' _JI-SET-NAME 2 _JS-IK-PURE _JS-INTRINSIC: SetFunctionName
' _JI-BOUND 3 _JS-IK-PURE _JS-INTRINSIC: BoundFunctionCreate

\ Native functions take exactly the arguments they declare.
: _JS-NATIVE-ARGS  ( argc n ctx -- a1 .. an )
    >R BEGIN 2DUP < WHILE 0 R@ _JS-PUSH SWAP 1+ SWAP REPEAT
    BEGIN 2DUP > WHILE R@ _JS-POP DROP SWAP 1- SWAP REPEAT
    NIP R@ _JS-POP-ARGS R> _JS-POP-CALLEE ;
: _JS-ARGS  ( argc construct? fn this n ctx -- this a1 .. an )
    >R >R NIP NIP SWAP R> R> _JS-NATIVE-ARGS ;
: _JS-PUSH-FLAG  ( flag ctx -- )  TUCK _JS-BOOL SWAP _JS-PUSH ;
: _JN-GET-PROTO  ( argc construct? fn this ctx -- )
    >R 1 R@ _JS-ARGS NIP R@ _JS-TO-OBJECT _JS-E @ ?DUP 0= IF _JS-V-NULL THEN R> _JS-PUSH ;
: _JN-SET-PROTO  ( argc construct? fn this ctx -- )
    >R 2 R@ _JS-ARGS ROT DROP OVER DUP 0= SWAP _JS-V-NULL = OR IF JS-E-TYPE THROW THEN
    DUP _JS-V-NULL = IF DROP 0 ELSE DUP _JS-OBJECT? 0= IF JS-E-TYPE THROW THEN THEN
    OVER _JS-OBJECT? 0= IF DROP R> _JS-PUSH EXIT THEN
    OVER SWAP R@ _JS-SET-PROTO 0= IF JS-E-TYPE THROW THEN R> _JS-PUSH ;
: _JN-PREVENT  ( argc construct? fn this ctx -- )
    >R 1 R@ _JS-ARGS NIP DUP _JS-OBJECT? IF DUP _JS-PREVENT THEN R> _JS-PUSH ;
: _JN-IS-EXTENSIBLE  ( argc construct? fn this ctx -- )
    >R 1 R@ _JS-ARGS NIP DUP _JS-OBJECT? IF _JS-EXTENSIBLE? ELSE DROP FALSE THEN R> _JS-PUSH-FLAG ;
: _JS-INTEGRITY-ARGS  ( argc construct? fn this ctx -- object|0 )
    >R 1 R@ _JS-ARGS NIP DUP _JS-OBJECT? 0= IF R@ _JS-PUSH 0 THEN R> DROP ;
: _JN-FREEZE  ( argc construct? fn this ctx -- )
    DUP >R _JS-INTEGRITY-ARGS ?DUP IF DUP TRUE R@ _JS-SET-INTEGRITY R@ _JS-PUSH THEN R> DROP ;
: _JN-SEAL  ( argc construct? fn this ctx -- )
    DUP >R _JS-INTEGRITY-ARGS ?DUP IF DUP FALSE R@ _JS-SET-INTEGRITY R@ _JS-PUSH THEN R> DROP ;
: _JN-IS-FROZEN  ( argc construct? fn this ctx -- )
    >R 1 R@ _JS-ARGS NIP DUP _JS-OBJECT? IF TRUE R@ _JS-TEST-INTEGRITY ELSE DROP TRUE THEN R> _JS-PUSH-FLAG ;
: _JN-IS-SEALED  ( argc construct? fn this ctx -- )
    >R 1 R@ _JS-ARGS NIP DUP _JS-OBJECT? IF FALSE R@ _JS-TEST-INTEGRITY ELSE DROP TRUE THEN R> _JS-PUSH-FLAG ;
: _JS-KEYS-OF  ( argc construct? fn this which ctx -- )
    DUP >R SWAP >R 1 SWAP _JS-ARGS NIP R> SWAP R@ _JS-TO-OBJECT SWAP R@ _JS-OWN-KEYS
    R@ _JI-LIST-TO-ARRAY R> _JS-PUSH ;
: _JN-NAMES  ( argc construct? fn this ctx -- )  1 SWAP _JS-KEYS-OF ;
: _JN-SYMBOLS  ( argc construct? fn this ctx -- )  2 SWAP _JS-KEYS-OF ;
: _JN-KEYS  ( argc construct? fn this ctx -- )  5 SWAP _JS-KEYS-OF ;
: _JN-IS  ( argc construct? fn this ctx -- )
    >R 2 R@ _JS-ARGS _JS-SAME-VALUE? NIP R> _JS-PUSH-FLAG ;
: _JN-IS-PROTO-OF  ( argc construct? fn this ctx -- )
    >R 1 R@ _JS-ARGS DUP _JS-OBJECT? 0= IF 2DROP FALSE R> _JS-PUSH-FLAG EXIT THEN
    SWAP R@ _JS-TO-OBJECT SWAP BEGIN _JS-E @ DUP WHILE 2DUP = IF 2DROP TRUE R> _JS-PUSH-FLAG EXIT THEN
    REPEAT 2DROP FALSE R> _JS-PUSH-FLAG ;
\ f.call(t, args...) calls f with receiver t: the call entry takes f and t,
\ and the first argument's cell goes.
: _JN-CALL  ( argc construct? fn this ctx -- )
    >R NIP NIP OVER R@ _JS-CALL-ENTRY TUCK ! OVER IF
        DUP CELL+ @ OVER 1 CELLS - ! DUP 2 CELLS + SWAP CELL+ 2 PICK 1- CELLS MOVE
        1- -1 CELLS R@ _JS-STACK +!
    ELSE 0 SWAP 1 CELLS - ! THEN FALSE R> _JS-INVOKE ;
\ A bound function calls its target with its receiver and its arguments
\ first; constructing it constructs the target.
: _JS-OPEN-ARGS  ( argc k ctx -- room )
    >R DUP BEGIN DUP WHILE 0 R@ _JS-PUSH 1- REPEAT DROP
    R> _JS-STACK @ 2 PICK 2 PICK + CELLS - DUP 2 PICK CELLS + 3 PICK CELLS >R OVER SWAP R> MOVE NIP NIP ;
: _JS-LIST-COPY  ( list addr ctx -- )
    >R 0 BEGIN 2 PICK _JS-DATA @ OVER > WHILE
        DUP 3 PICK R@ _JS-LIST@ 2 PICK 2 PICK CELLS + ! 1+ REPEAT DROP 2DROP R> DROP ;
: _JN-BOUND  ( argc construct? fn this ctx -- )
    >R DROP DUP _JS-C @ 3 PICK OVER _JS-DATA @ R@ _JS-OPEN-ARGS R@ _JS-LIST-COPY
    DUP _JS-C @ _JS-DATA @ 3 ROLL + DUP R@ _JS-CALL-ENTRY 2 PICK _JS-A @ OVER !
    3 PICK 0= IF 2 PICK _JS-B @ SWAP 1 CELLS - ! ELSE DROP THEN NIP SWAP R> _JS-INVOKE ;
' _JN-BOUND _JR-BOUND !  ' _JN-BOUND _JR-BOUND-NEW !
0 1 _JS-NATIVE: _JR-O-GETPROTO getPrototypeOf    ' _JN-GET-PROTO _JR-O-GETPROTO !
0 2 _JS-NATIVE: _JR-O-SETPROTO setPrototypeOf    ' _JN-SET-PROTO _JR-O-SETPROTO !
0 1 _JS-NATIVE: _JR-O-PREVENT preventExtensions  ' _JN-PREVENT _JR-O-PREVENT !
0 1 _JS-NATIVE: _JR-O-ISEXT isExtensible         ' _JN-IS-EXTENSIBLE _JR-O-ISEXT !
0 1 _JS-NATIVE: _JR-O-FREEZE freeze              ' _JN-FREEZE _JR-O-FREEZE !
0 1 _JS-NATIVE: _JR-O-ISFROZEN isFrozen          ' _JN-IS-FROZEN _JR-O-ISFROZEN !
0 1 _JS-NATIVE: _JR-O-SEAL seal                  ' _JN-SEAL _JR-O-SEAL !
0 1 _JS-NATIVE: _JR-O-ISSEALED isSealed          ' _JN-IS-SEALED _JR-O-ISSEALED !
0 1 _JS-NATIVE: _JR-O-NAMES getOwnPropertyNames  ' _JN-NAMES _JR-O-NAMES !
0 1 _JS-NATIVE: _JR-O-SYMBOLS getOwnPropertySymbols  ' _JN-SYMBOLS _JR-O-SYMBOLS !
0 1 _JS-NATIVE: _JR-O-KEYS keys                  ' _JN-KEYS _JR-O-KEYS !
0 2 _JS-NATIVE: _JR-O-IS is                      ' _JN-IS _JR-O-IS !
0 1 _JS-NATIVE: _JR-OP-ISPROTO isPrototypeOf     ' _JN-IS-PROTO-OF _JR-OP-ISPROTO !
0 1 _JS-NATIVE: _JR-FP-CALL call                 ' _JN-CALL _JR-FP-CALL !

\ Library helpers: specification operations that call guest code.
4 _JS-HELPER: _JR-H-TOPD ToPropertyDescriptor
S" (function (Obj) {" JS+
S"   if (!@IsObject(Obj)) throw @TypeError();" JS+
S"   var desc = @NewRecord();" JS+
S"   if ('enumerable' in Obj) desc.enumerable = !!Obj.enumerable;" JS+
S"   if ('configurable' in Obj) desc.configurable = !!Obj.configurable;" JS+
S"   if ('value' in Obj) desc.value = Obj.value;" JS+
S"   if ('writable' in Obj) desc.writable = !!Obj.writable;" JS+
S"   if ('get' in Obj) { var getter = Obj.get;" JS+
S"     if (getter !== undefined && !@IsCallable(getter)) throw @TypeError(); desc.get = getter; }" JS+
S"   if ('set' in Obj) { var setter = Obj.set;" JS+
S"     if (setter !== undefined && !@IsCallable(setter)) throw @TypeError(); desc.set = setter; }" JS+
S"   if (('get' in desc || 'set' in desc) && ('value' in desc || 'writable' in desc)) throw @TypeError();" JS+
S"   return desc;" JS+
S" })" JS+
3 _JS-HELPER: _JR-H-DEFINE DefinePropertyOrThrow
S" (function (O, key, desc) {" JS+
S"   if (@IsArray(O) && key === 'length' && 'value' in desc) {" JS+
S"     var v = desc.value; var newLen = v >>> 0; var numberLen = +v;" JS+
S"     if (newLen !== numberLen) throw @RangeError();" JS+
S"     desc.value = newLen;" JS+
S"   }" JS+
S"   @DefineOwnProperty(O, key, desc);" JS+
S" })" JS+
2 _JS-HELPER: _JR-H-DEFPROPS ObjectDefineProperties
S" (function (O, Properties) {" JS+
S"   var props = @ToObject(Properties);" JS+
S"   var keys = @OwnKeys(props, 3);" JS+
S"   var descriptors = @NewList(); var n = 0;" JS+
S"   for (var i = 0; i < keys.length; i++) {" JS+
S"     var nextKey = keys[i];" JS+
S"     if (@IsEnumerableOwn(props, nextKey)) {" JS+
S"       var descObj = props[nextKey];" JS+
S"       descriptors[n++] = nextKey; descriptors[n++] = @ToPropertyDescriptor(descObj);" JS+
S"     }" JS+
S"   }" JS+
S"   for (var j = 0; j < n; j += 2) @DefinePropertyOrThrow(O, descriptors[j], descriptors[j + 1]);" JS+
S"   return O;" JS+
S" })" JS+
1 _JS-HELPER: _JR-H-LISTLIKE CreateListFromArrayLike
S" (function (obj) {" JS+
S"   if (!@IsObject(obj)) throw @TypeError();" JS+
S"   var len = @ToLength(+obj.length);" JS+
S"   var list = @NewList();" JS+
S"   for (var index = 0; index < len; index++) list[index] = obj[index];" JS+
S"   return list;" JS+
S" })" JS+

\ Object's library functions.
\ CopyDataProperties: a spread in an object literal copies the source's own
\ enumerable properties, defining each on the target; a rest property in a
\ pattern copies those whose keys the pattern's other properties did not
\ take, which are the own keys of the record EXCLUDED.
0 3 _JS-LIBRARY: _JR-COPY-DATA CopyDataProperties
S" (function (target, source, excluded) {" JS+
S"   if (source === undefined || source === null) return target;" JS+
S"   var from = @ToObject(source); var keys = @OwnKeys(from, 3);" JS+
S"   for (var i = 0; i < keys.length; i++) {" JS+
S"     var key = keys[i];" JS+
S"     if (excluded && @HasOwnProperty(excluded, key)) continue;" JS+
S"     if (@IsEnumerableOwn(from, key)) @CreateDataProperty(target, key, from[key]);" JS+
S"   }" JS+
S"   return target;" JS+
S" })" JS+
\ Its function lives in the iteration node's node of hidden functions (B).
: _JS-COPY-DATA-FN  ( ctx -- fn )
    DUP [ 0 _JS-E ] LITERAL SWAP _JS-ITER-PART DUP _JS-B @ ?DUP IF NIP NIP EXIT THEN
    >R _JR-COPY-DATA SWAP _JS-NATIVE-FUNCTION DUP R> _JS-B ! ;
: _JX-COPY-DATA  ( instruction ctx -- )
    NIP >R R@ _JS-POP 0 R@ _JS-COPY-DATA-FN R@ _JS-PUSH-CALLEE
    R@ _JS-STACK @ 3 CELLS - @ R@ _JS-PUSH R@ _JS-PUSH 2 FALSE R@ _JS-INVOKE R> _JS-SAFEPOINT ;
' _JX-COPY-DATA _JO-COPY-DATA _JS-OP!
0 2 _JS-LIBRARY: _JR-O-ASSIGN assign
S" (function (target, firstSource) {" JS+
S"   var to = @ToObject(target);" JS+
S"   for (var i = 1; i < arguments.length; i++) {" JS+
S"     var nextSource = arguments[i];" JS+
S"     if (nextSource !== undefined && nextSource !== null) {" JS+
S"       var from = @ToObject(nextSource);" JS+
S"       var keys = @OwnKeys(from, 3);" JS+
S"       for (var j = 0; j < keys.length; j++) {" JS+
S"         var key = keys[j];" JS+
S"         if (@IsEnumerableOwn(from, key)) to[key] = from[key];" JS+
S"       }" JS+
S"     }" JS+
S"   }" JS+
S"   return to;" JS+
S" })" JS+
0 2 _JS-LIBRARY: _JR-O-CREATE create
S" (function (O, Properties) {" JS+
S"   if (O !== null && !@IsObject(O)) throw @TypeError();" JS+
S"   var obj = @ObjectCreate(O);" JS+
S"   if (Properties !== undefined) @ObjectDefineProperties(obj, Properties);" JS+
S"   return obj;" JS+
S" })" JS+
0 3 _JS-LIBRARY: _JR-O-DEFPROP defineProperty
S" (function (O, P, Attributes) {" JS+
S"   if (!@IsObject(O)) throw @TypeError();" JS+
S"   var key = @ToPropertyKey(P);" JS+
S"   var desc = @ToPropertyDescriptor(Attributes);" JS+
S"   @DefinePropertyOrThrow(O, key, desc);" JS+
S"   return O;" JS+
S" })" JS+
0 2 _JS-LIBRARY: _JR-O-DEFPROPS defineProperties
S" (function (O, Properties) {" JS+
S"   if (!@IsObject(O)) throw @TypeError();" JS+
S"   return @ObjectDefineProperties(O, Properties);" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-O-VALUES values
S" (function (O) {" JS+
S"   var obj = @ToObject(O); var keys = @OwnKeys(obj, 1); var result = @NewList(); var n = 0;" JS+
S"   for (var i = 0; i < keys.length; i++) {" JS+
S"     var key = keys[i];" JS+
S"     if (@IsEnumerableOwn(obj, key)) result[n++] = obj[key];" JS+
S"   }" JS+
S"   return @ListToArray(result);" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-O-ENTRIES entries
S" (function (O) {" JS+
S"   var obj = @ToObject(O); var keys = @OwnKeys(obj, 1); var result = @NewList(); var n = 0;" JS+
S"   for (var i = 0; i < keys.length; i++) {" JS+
S"     var key = keys[i];" JS+
S"     if (@IsEnumerableOwn(obj, key)) {" JS+
S"       var value = obj[key]; var entry = @NewList(); entry[0] = key; entry[1] = value;" JS+
S"       result[n++] = @ListToArray(entry);" JS+
S"     }" JS+
S"   }" JS+
S"   return @ListToArray(result);" JS+
S" })" JS+
0 2 _JS-LIBRARY: _JR-O-GOPD getOwnPropertyDescriptor
S" (function (O, P) {" JS+
S"   var obj = @ToObject(O); var key = @ToPropertyKey(P);" JS+
S"   return @GetOwnPropertyDescriptor(obj, key);" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-O-GOPDS getOwnPropertyDescriptors
S" (function (O) {" JS+
S"   var obj = @ToObject(O); var keys = @OwnKeys(obj, 3); var descriptors = @NewObject();" JS+
S"   for (var i = 0; i < keys.length; i++) {" JS+
S"     var desc = @GetOwnPropertyDescriptor(obj, keys[i]);" JS+
S"     if (desc !== undefined) @CreateDataProperty(descriptors, keys[i], desc);" JS+
S"   }" JS+
S"   return descriptors;" JS+
S" })" JS+
0 2 _JS-LIBRARY: _JR-O-HASOWN hasOwn
S" (function (O, P) {" JS+
S"   var obj = @ToObject(O); var key = @ToPropertyKey(P);" JS+
S"   return @HasOwnProperty(obj, key);" JS+
S" })" JS+

\ Object.prototype's library functions.
0 1 _JS-LIBRARY: _JR-OP-HASOWN hasOwnProperty
S" (function (V) {" JS+
S"   var P = @ToPropertyKey(V); var O = @ToObject(this);" JS+
S"   return @HasOwnProperty(O, P);" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-OP-ENUMERABLE propertyIsEnumerable
S" (function (V) {" JS+
S"   var P = @ToPropertyKey(V); var O = @ToObject(this);" JS+
S"   return @IsEnumerableOwn(O, P);" JS+
S" })" JS+
0 0 _JS-LIBRARY: _JR-OP-LOCALE toLocaleString
S" (function () {" JS+
S"   return @Call(this.toString, this);" JS+
S" })" JS+
0 0 _JS-LIBRARY: _JR-OP-TOSTRING toString
S" (function () {" JS+
S"   if (this === undefined) return '[object Undefined]';" JS+
S"   if (this === null) return '[object Null]';" JS+
S"   var O = @ToObject(this);" JS+
S"   var tag = O[@SymbolToStringTag()];" JS+
S"   if (typeof tag !== 'string') tag = @BuiltinTag(O);" JS+
S"   return '[object ' + tag + ']';" JS+
S" })" JS+

\ Function.prototype's library functions.
0 2 _JS-LIBRARY: _JR-FP-APPLY apply
S" (function (thisArg, argArray) {" JS+
S"   var func = this;" JS+
S"   if (!@IsCallable(func)) throw @TypeError();" JS+
S"   if (argArray === undefined || argArray === null) return @Call(func, thisArg);" JS+
S"   return @CallSpread(func, thisArg, @CreateListFromArrayLike(argArray));" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-FP-BIND bind
S" (function (thisArg) {" JS+
S"   var Target = this;" JS+
S"   if (!@IsCallable(Target)) throw @TypeError();" JS+
S"   var argCount = arguments.length > 0 ? arguments.length - 1 : 0;" JS+
S"   var args = @NewList();" JS+
S"   for (var i = 0; i < argCount; i++) args[i] = arguments[i + 1];" JS+
S"   var F = @BoundFunctionCreate(Target, thisArg, args);" JS+
S"   var L = 0;" JS+
S"   if (@HasOwnProperty(Target, 'length')) {" JS+
S"     var targetLen = Target.length;" JS+
S"     if (typeof targetLen === 'number') {" JS+
S"       if (targetLen === Infinity) L = Infinity;" JS+
S"       else if (targetLen !== -Infinity) {" JS+
S"         L = @ToInteger(targetLen) - argCount;" JS+
S"         if (L < 0) L = 0;" JS+
S"       }" JS+
S"     }" JS+
S"   }" JS+
S"   @SetFunctionLength(F, L);" JS+
S"   var targetName = Target.name;" JS+
S"   if (typeof targetName !== 'string') targetName = '';" JS+
S"   @SetFunctionName(F, 'bound ' + targetName);" JS+
S"   return F;" JS+
S" })" JS+

\ The Function constructor compiles its text as a function in the global scope.
: _JS-NEWLINE  ( ctx -- string )  2 SWAP _JS-STRING-SPACE 10 OVER _JS-HEADER + W! ;
: _JI-DYNAMIC-FUNCTION  ( params body ctx -- fn )
    >R S" (function anonymous(" R@ _JS-COPY-NAME ROT R@ _JS-STRING+
    R@ _JS-NEWLINE R@ _JS-STRING+ S" ) {" R@ _JS-COPY-NAME R@ _JS-STRING+ R@ _JS-NEWLINE R@ _JS-STRING+
    SWAP R@ _JS-STRING+ R@ _JS-NEWLINE R@ _JS-STRING+ S" })" R@ _JS-COPY-NAME R@ _JS-STRING+
    FALSE R@ _JS-NESTED-CODE _JS-A @
    BEGIN DUP _JS-KIND @ _JO-FUNCTION <> WHILE _JS-A @ DUP 0= IF JS-E-SYNTAX THROW THEN REPEAT _JS-B @
    R@ _JS-ENV @ SWAP R@ _JS-GLOBAL @ R@ _JS-ENV ! R@ _JS-CLOSURE SWAP R> _JS-ENV ! ;
' _JI-DYNAMIC-FUNCTION 2 _JS-IK-PURE _JS-INTRINSIC: CreateDynamicFunction
: _JI-SYM-TO-STRING-TAG  ( ctx -- symbol )
    >R _JS-RS-SYM-TO-STRING-TAG S" Symbol.toStringTag" R> _JS-WELL-KNOWN-SYMBOL ;
' _JI-SYM-TO-STRING-TAG 0 _JS-IK-PURE _JS-INTRINSIC: SymbolToStringTag
_JS-NF-CTOR _JS-NF-OWN-OBJECT OR 1 _JS-LIBRARY: _JR-FUNCTION Function
S" (function (args) {" JS+
S"   var argCount = arguments.length; var P = ''; var bodyText = '';" JS+
S"   if (argCount === 1) bodyText = arguments[0];" JS+
S"   else if (argCount > 1) {" JS+
S"     P = @ToString(arguments[0]);" JS+
S"     for (var k = 1; k < argCount - 1; k++) P = P + ',' + @ToString(arguments[k]);" JS+
S"     bodyText = arguments[argCount - 1];" JS+
S"   }" JS+
S"   return @CreateDynamicFunction(P, @ToString(bodyText));" JS+
S" })" JS+

\ Opening a context makes both constructors, which their prototypes name.
\ Function.prototype's length and name are real properties, since every
\ function inherits them. The methods of Object, Object.prototype and
\ Function.prototype wait for their objects' first touch. %Object.prototype.
\ toString%, which only library code calls, is a function of its own,
\ made on its first call.
_JS-SLOT: _JS-RS-OBJ-TOSTRING
: _JI-OBJ-TOSTRING  ( ctx -- fn )
    _JS-RS-OBJ-TOSTRING OVER _JS-REALM-SLOT DUP @ ?DUP IF NIP NIP EXIT THEN
    >R _JR-OP-TOSTRING SWAP _JS-NATIVE-FUNCTION DUP R> ! ;
' _JI-OBJ-TOSTRING 0 _JS-IK-PURE _JS-INTRINSIC: ObjectProtoToString
CREATE _JS-OBJECT-PROTO-METHODS  _JR-OP-HASOWN , _JR-OP-ISPROTO , _JR-OP-ENUMERABLE ,
    _JR-OP-LOCALE , _JR-OP-TOSTRING , _JR-OBJ-VALUEOF , 0 ,
CREATE _JS-OBJECT-STATICS  _JR-O-ASSIGN , _JR-O-CREATE , _JR-O-DEFPROPS , _JR-O-DEFPROP ,
    _JR-O-ENTRIES , _JR-O-FREEZE , _JR-O-GOPD , _JR-O-GOPDS , _JR-O-NAMES , _JR-O-SYMBOLS ,
    _JR-O-GETPROTO , _JR-O-HASOWN , _JR-O-IS , _JR-O-ISEXT , _JR-O-ISFROZEN , _JR-O-ISSEALED ,
    _JR-O-KEYS , _JR-O-PREVENT , _JR-O-SEAL , _JR-O-SETPROTO , _JR-O-VALUES , 0 ,
CREATE _JS-FUNCTION-PROTO-METHODS  _JR-FP-APPLY , _JR-FP-BIND , _JR-FP-CALL , _JR-FN-TOSTRING , 0 ,
: _JS-OPEN-OBJECTS  ( ctx -- )
    >R _JR-OBJECT R@ _JS-NATIVE-FUNCTION R@ _JS-OBJECT-PROTO R@ _JS-LINK-PROTO
    _JS-OBJECT-PROTO-METHODS _JS-UNMADE! DUP _JS-OBJECT-STATICS _JS-UNMADE! JS-OBJECT R@ _JS-CTOR-SLOT !
    R@ _JS-FPROTO @ R@ _JS-OWN-META _JR-FUNCTION R@ _JS-NATIVE-FUNCTION R@ _JS-FPROTO @ R@ _JS-LINK-PROTO
    _JS-FUNCTION-PROTO-METHODS _JS-UNMADE! JS-FUNCTION R@ _JS-CTOR-SLOT ! R> DROP ;
' _JS-OPEN-OBJECTS _JS-REALM-INIT !
: _JS-G-FUNCTION  ( ctx -- ctor )  JS-FUNCTION SWAP _JS-CTOR-SLOT @ ;
' _JS-G-FUNCTION _JS-GLOBAL: Function

\ for-in. An iterator records the object (A), its keys (B) and the next
\ position (DATA). The keys are the enumerable string keys along the
\ prototype chain, each once, the nearest object's first; a key deleted
\ before its turn is skipped.
: _JS-SHADOWED?  ( key obj level ctx -- flag )
    >R BEGIN 2DUP <> WHILE 2 PICK 2 PICK R@ _JS-HAS-OWN IF 2DROP DROP R> DROP TRUE EXIT THEN
        SWAP _JS-E @ SWAP REPEAT 2DROP DROP R> DROP FALSE ;
: _JS-FORIN-WANT?  ( key obj p ctx -- flag )
    >R 2 PICK OVER R@ _JS-ENUMERABLE-OWN? 0= IF 2DROP DROP R> DROP FALSE EXIT THEN
    R> _JS-SHADOWED? 0= ;
: _JS-FORIN-LEVEL  ( list obj p ctx -- )
    >R DUP 5 R@ _JS-OWN-KEYS 0 BEGIN 2DUP SWAP _JS-DATA @ < WHILE
        2DUP SWAP R@ _JS-LIST@ DUP 5 PICK 5 PICK R@ _JS-FORIN-WANT?
        IF 5 PICK R@ _JS-LIST-PUSH ELSE DROP THEN 1+ REPEAT
    2DROP 2DROP DROP R> DROP ;
: _JS-FORIN-KEYS  ( obj ctx -- list )
    >R R@ _JS-NEW-LIST SWAP DUP BEGIN DUP WHILE
        2 PICK 2 PICK 2 PICK R@ _JS-FORIN-LEVEL _JS-E @ REPEAT 2DROP R> DROP ;
: _JX-FORIN-START  ( instruction ctx -- )
    NIP >R R@ _JS-POP-VALUE DUP _JS-NULLISH? IF DROP 0 R@ _JS-NEW-LIST
    ELSE R@ _JS-TO-OBJECT DUP R@ _JS-FORIN-KEYS THEN
    _JS-LINK R@ _JS-NODE TUCK _JS-B ! TUCK _JS-A ! R> _JS-PUSH ;
: _JX-FORIN-NEXT  ( instruction ctx -- )
    >R DUP _JS-DATA @ R@ _JS-STACK @ OVER CELLS - @
    BEGIN DUP _JS-DATA @ OVER _JS-B @ _JS-DATA @ < WHILE
        DUP _JS-DATA @ OVER _JS-B @ R@ _JS-LIST@ 1 2 PICK _JS-DATA +!
        DUP 2 PICK _JS-A @ R@ _JS-HAS-PROPERTY IF NIP NIP NIP R> _JS-PUSH EXIT THEN DROP
    REPEAT
    DROP 1- CELLS NEGATE R@ _JS-STACK +! _JS-B @ R> _JS-PC ! ;
' _JX-FORIN-START _JO-FORIN-START _JS-OP!   ' _JX-FORIN-NEXT _JO-FORIN-NEXT _JS-OP!
