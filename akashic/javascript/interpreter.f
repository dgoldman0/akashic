\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ The bytecode interpreter. See docs/javascript/engine.md.
PROVIDED akashic-js-interpreter
REQUIRE compiler.f
REQUIRE descriptors.f
REQUIRE arithmetic.f
REQUIRE ../text/utf16.f

\ The operand stack is an array of value cells.
: _JS-PUSH  ( value ctx -- )
    DUP _JS-STACK DUP @ OVER 2 CELLS + @ U< 0= IF 1 CELLS OVER 3 PICK _JS-GROW THEN
    NIP DUP @ ROT OVER ! CELL+ SWAP ! ;
: _JS-POP  ( ctx -- value )
    _JS-STACK DUP @ 1 CELLS - 2DUP SWAP CELL+ @ < IF JS-E-INTERNAL THROW THEN
    TUCK SWAP ! @ ;
: _JS-TOP  ( ctx -- value )  _JS-STACK @ 1 CELLS - @ ;
: _JS-LOOK  ( name ctx -- binding|0 )
    >R DUP R@ _JS-ENV @ _JS-LOOKUP ?DUP IF NIP ELSE R@ _JS-GLOBAL-BINDING THEN R> DROP ;

\ A reference takes two operand cells: a binding or base value, then a name
\ or key whose low bits give its kind, 1 for a name and 2 for a property.
\ Below 2^49 no value cell has either bit set.
: _JS-REF?  ( cell -- flag )  DUP 3 AND 0<> SWAP _JS-NUM-BIAS U< AND ;
: _JS-PUSH-NAME-REF  ( name ctx -- )
    >R DUP R@ _JS-LOOK R@ _JS-PUSH 1+ R> _JS-PUSH ;
: _JS-PUSH-PROP-REF  ( base key ctx -- )
    >R SWAP R@ _JS-PUSH 2 + R> _JS-PUSH ;
: _JS-POP-REF  ( ctx -- a b )
    DUP _JS-POP DUP _JS-REF? 0= IF JS-E-REFERENCE THROW THEN SWAP _JS-POP SWAP ;
: _JS-INHERITED?  ( name ctx -- flag )  _JS-GOBJECT @ _JS-E @ _JS-CHAIN? ;
\ What a read of KEY from RECEIVER finds: its value, or the receiver and the
\ accessor binding whose getter gives the value.
: _JS-FIND-FROM  ( key receiver ctx -- value FALSE | receiver binding TRUE )
    >R TUCK R> _JS-PROP-FIND IF TRUE ELSE NIP FALSE THEN ;
\ What a read of a name finds through the binding it resolves to, whose
\ getter, if it is an accessor, takes the global object as its receiver. A
\ name that no environment binds can still be a property the global object
\ inherits, which reads as a property of the global object.
: _JS-NAME-FIND  ( binding|0 name ctx -- value FALSE | receiver binding TRUE )
    >R OVER IF DROP DUP _JS-DATA @ DUP _JS-ACCESSOR AND IF DROP R> _JS-GOBJECT @ SWAP TRUE EXIT THEN
        2 AND 0= IF JS-E-REFERENCE THROW THEN _JS-C @ R> DROP FALSE EXIT THEN
    NIP DUP R@ _JS-INHERITED? 0= IF JS-E-REFERENCE THROW THEN R@ _JS-GOBJECT @ R> _JS-FIND-FROM ;
: _JS-REF-FIND  ( a b ctx -- value FALSE | receiver binding TRUE )
    >R DUP 2 AND IF 2 - SWAP R> _JS-FIND-FROM EXIT THEN 1- R> _JS-NAME-FIND ;
\ A reference's value without its getter: an accessor reads as undefined.
: _JS-REF-GET  ( a b ctx -- value )  _JS-REF-FIND IF NIP _JS-PROP-SLOT @ THEN ;
: _JS-POP-VALUE  ( ctx -- value )
    DUP _JS-POP DUP _JS-REF? IF OVER _JS-POP SWAP ROT _JS-REF-GET EXIT THEN NIP ;

: _JS-SET-BINDING  ( value binding ctx -- )
    >R DUP _JS-DATA @ DUP 2 AND 0= IF JS-E-REFERENCE THROW THEN
    DUP 4 AND IF DROP 2DROP R> _JS-STRICT @ IF JS-E-TYPE THROW THEN EXIT THEN
    1 AND IF JS-E-TYPE THROW THEN _JS-C ! R> DROP ;
: _JS-INITIALIZE  ( name ctx -- )
    >R R@ _JS-LOOK DUP 0= IF JS-E-INTERNAL THROW THEN R@ _JS-POP-VALUE SWAP
    DUP _JS-DATA @ 2 AND IF R> _JS-SET-BINDING EXIT THEN
    DUP _JS-DATA DUP @ 2 OR SWAP ! _JS-C ! R> DROP ;
: _JS-BOTH-BIG?  ( left right -- flag )
    _JS-TAG JS-BIGINT = SWAP _JS-TAG JS-BIGINT = 2DUP <> IF JS-E-TYPE THROW THEN AND ;
: _JS-ADD-VALUES  ( left right ctx -- result )
    >R 2DUP _JS-TAG JS-STRING = SWAP _JS-TAG JS-STRING = OR IF
        SWAP R@ _JS-TO-STRING SWAP R@ _JS-TO-STRING R> _JS-STRING+ ELSE
        2DUP _JS-BOTH-BIG? IF R> _JS-BIG-ADD ELSE
            SWAP R@ _JS-AS-NUM SWAP R@ _JS-AS-NUM F64+ R> _JS-NUM THEN THEN ;
: _JS-ABSTRACT=  ( left right ctx -- flag )
    >R 2DUP _JS-TAG SWAP _JS-TAG = IF R> DROP _JS-STRICT= EXIT THEN
    2DUP _JS-OBJECT? SWAP _JS-OBJECT? AND IF 2DROP R> DROP FALSE EXIT THEN
    2DUP _JS-TAG JS-NULL = SWAP 0= AND IF 2DROP R> DROP TRUE EXIT THEN
    2DUP 0= SWAP _JS-TAG JS-NULL = AND IF 2DROP R> DROP TRUE EXIT THEN
    2DUP _JS-TAG DUP JS-NULL = SWAP JS-UNDEFINED = OR SWAP _JS-TAG
    DUP JS-NULL = SWAP JS-UNDEFINED = OR OR IF 2DROP R> DROP FALSE EXIT THEN
    2DUP _JS-TAG JS-SYMBOL = SWAP _JS-TAG JS-SYMBOL = OR IF 2DROP R> DROP FALSE EXIT THEN
    SWAP R@ _JS-AS-NUM SWAP R> _JS-AS-NUM F64= ;
: _JS-STR-CMP  ( a b -- sign )
    2DUP _JS-DATA @ SWAP _JS-DATA @ MIN 2/ 0 ?DO
        OVER _JS-HEADER + I 2* + W@ OVER _JS-HEADER + I 2* + W@ -
        DUP IF NIP NIP UNLOOP EXIT THEN DROP LOOP
    _JS-DATA @ SWAP _JS-DATA @ SWAP - ;
: _JS-NUMBER-BINARY  ( lbits rbits op -- bits )
    CASE _JO-MOD OF _JS-F64-REM ENDOF _JO-POW OF _JS-F64-POW ENDOF _JO-DIV OF F64/ ENDOF
        >R R@ _JS-INT-BINARY R> ENDCASE ;
\ BigInt exponentiation multiplies by repeated squaring. Division, remainder,
\ shifts and the bitwise operators on BigInts need operations Akashic's
\ bigint library does not have yet; >>> has no BigInt form.
: _JS-BIG-POW  ( base exponent ctx -- result )
    >R DUP _JS-AUX @ 0< IF JS-E-RANGE THROW THEN
    DUP _JS-AUX NBI-LIMBS 1 > IF JS-E-RANGE THROW THEN
    _JS-AUX DUP NBI-LIMBS IF 0 SWAP NBI-LIMB@ ELSE DROP 0 THEN
    0x3FF0000000000000 R@ _JS-BIG-FROM-NUM -ROT
    BEGIN DUP WHILE
        DUP 1 AND IF ROT 2 PICK R@ _JS-BIG-MUL -ROT THEN
        1 RSHIFT DUP IF SWAP DUP R@ _JS-BIG-MUL SWAP THEN
    REPEAT 2DROP R> DROP ;
: _JS-BIG-BINARY  ( left right op ctx -- result )
    >R CASE _JO-POW OF R@ _JS-BIG-POW ENDOF _JO-SHR OF JS-E-TYPE THROW ENDOF
        JS-E-UNSUPPORTED THROW ENDCASE R> DROP ;
: _JS-BINARY-VALUES  ( left right op ctx -- )
    >R CASE
        _JO-ADD OF R@ _JS-ADD-VALUES ENDOF
        _JO-MUL OF 2DUP _JS-BOTH-BIG? IF R@ _JS-BIG-MUL ELSE
            SWAP R@ _JS-AS-NUM SWAP R@ _JS-AS-NUM F64* R@ _JS-NUM THEN ENDOF
        _JO-SUB OF 2DUP _JS-BOTH-BIG? IF R@ _JS-BIG-SUB ELSE
            SWAP R@ _JS-AS-NUM SWAP R@ _JS-AS-NUM F64- R@ _JS-NUM THEN ENDOF
        _JO-STRICTEQ OF _JS-STRICT= R@ _JS-BOOL ENDOF
        _JO-STRICTNE OF _JS-STRICT= 0= R@ _JS-BOOL ENDOF
        _JO-EQ OF R@ _JS-ABSTRACT= R@ _JS-BOOL ENDOF
        _JO-NE OF R@ _JS-ABSTRACT= 0= R@ _JS-BOOL ENDOF
        _JO-INSTANCEOF OF R@ _JS-INSTANCE? R@ _JS-BOOL ENDOF
        DUP _JO-LT _JO-GE 1+ WITHIN IF
            >R 2DUP _JS-TAG JS-STRING = SWAP _JS-TAG JS-STRING = AND R> SWAP
            IF >R _JS-STR-CMP S>F64 0 R> ELSE
                -ROT SWAP R@ _JS-AS-NUM SWAP R@ _JS-AS-NUM ROT THEN
            CASE _JO-LT OF F64< ENDOF _JO-GT OF SWAP F64< ENDOF
                _JO-LE OF F64<= ENDOF _JO-GE OF SWAP F64<= ENDOF JS-E-INTERNAL THROW ENDCASE R@ _JS-BOOL
        ELSE 2 PICK 2 PICK _JS-BOTH-BIG? IF R@ _JS-BIG-BINARY ELSE
            -ROT SWAP R@ _JS-AS-NUM SWAP R@ _JS-AS-NUM ROT _JS-NUMBER-BINARY R@ _JS-NUM THEN THEN 0
    ENDCASE R> _JS-PUSH ;

\ A named function expression sees its own name in an environment of one slot;
\ assigning to the name does nothing in sloppy code (flag 4).
: _JS-SELF-ENV  ( function name ctx -- )
    >R 1 CELLS _JS-ENVIRONMENT R@ _JS-ALLOC R@ _JS-ENV @ OVER _JS-A !
    DUP 3 PICK _JS-C ! TUCK _JS-B 262 SWAP R@ _JS-ADD-BINDING
    ROT OVER _JS-C ! SWAP _JS-HEADER + ! R> DROP ;
\ A function's length counts its parameters before the first default or a
\ rest parameter.
: _JS-EXPECTED-ARGS  ( code -- n )
    DUP _JS-DATA @ 32 RSHIFT ?DUP IF NIP 1- EXIT THEN DUP _JS-B @ _JS-PARAM-COUNT SWAP _JS-DATA @ 64 AND IF 1- THEN ;
\ A function has its length, then its name, each read-only and non-enumerable,
\ then, if it can construct, a prototype whose constructor is the function.
: _JS-CLOSURE  ( code ctx -- function )
    >R JS-FUNCTION R@ _JS-PLAIN 2DUP _JS-A !
    OVER _JS-EXPECTED-ARGS S>F64 R@ _JS-NUM OVER R@ _JS-LENGTH-KEY SWAP _JS-ATTR-FIXED R@ _JS-OWN-PROP!
    OVER _JS-D @ ?DUP 0= IF R@ _JS-EMPTY-STRING THEN OVER R@ _JS-NAME-KEY SWAP _JS-ATTR-FIXED R@ _JS-OWN-PROP!
    OVER _JS-DATA @ 18 AND 0= IF
        JS-OBJECT R@ _JS-PLAIN OVER R@ _JS-CONSTRUCTOR-KEY 2 PICK _JS-ATTR-METHOD R@ _JS-OWN-PROP!
        R@ _JS-PROTOTYPE-KEY 2 PICK 98 R@ _JS-OWN-PROP! THEN
    NIP R@ _JS-ENV @ OVER _JS-C !
    DUP _JS-A @ DUP _JS-DATA @ 4 AND IF _JS-D @ OVER SWAP R@ _JS-SELF-ENV ELSE DROP THEN R> DROP ;
\ An environment holds one slot for each binding its scope declares. The
\ slots repeat bindings its list holds, so the collector does not visit them.
: _JS-ENTER-SCOPE  ( parent scope ctx -- env )
    >R DUP _JS-DATA @ 8 RSHIFT CELLS DUP _JS-ENVIRONMENT R@ _JS-ALLOC
    TUCK _JS-HEADER + SWAP 0 FILL TUCK _JS-D ! TUCK _JS-A ! DUP R> _JS-ENV ! ;
: _JS-SLOT!  ( binding template ctx -- )
    >R _JS-AUX @ 2DUP SWAP _JS-AUX ! CELLS R> _JS-ENV @ _JS-HEADER + + ! ;
: _JS-DECL-HEAD  ( template ctx -- headaddr )
    >R _JS-DATA @ 8 AND R@ _JS-ENV @ SWAP IF
        BEGIN DUP _JS-AUX @ 0= WHILE _JS-A @ REPEAT
        DUP R@ _JS-GLOBAL @ = IF DROP R> _JS-GOBJECT @ _JS-D EXIT THEN
    THEN _JS-B R> DROP ;
: _JS-CHECK-GLOBALS  ( scope ctx -- )
    >R _JS-B @ BEGIN DUP WHILE
        DUP _JS-B @ R@ _JS-GLOBAL @ _JS-B @ _JS-FIND IF JS-E-SYNTAX THROW THEN
        DUP _JS-B @ R@ _JS-GOBJECT @ _JS-OWN ?DUP IF _JS-DATA @
            OVER _JS-DATA @ 8 AND 0= IF 12 AND IF JS-E-SYNTAX THROW THEN ELSE DROP THEN THEN
        _JS-A @ REPEAT DROP R> DROP ;
\ A binding made in an environment's own list is declarative (flag 256) and
\ fills its slot; a var of eval code or of a Script lands elsewhere.
: _JS-INSTANTIATE  ( scope ctx -- )
    >R DUP R@ _JS-ENV @ _JS-D ! _JS-B @ BEGIN DUP WHILE
        DUP R@ _JS-DECL-HEAD OVER _JS-B @ OVER @ _JS-FIND ?DUP 0= IF
            OVER _JS-B @ 2 PICK _JS-DATA @ DUP 8 AND IF 2 OR THEN
            2 PICK R@ _JS-ENV @ _JS-B = IF 256 OR THEN 2 PICK R@ _JS-ADD-ENTRY THEN
        SWAP R@ _JS-ENV @ _JS-B = IF 2DUP SWAP R@ _JS-SLOT! THEN
        OVER _JS-C @ ?DUP IF R@ _JS-CLOSURE OVER _JS-C ! THEN DROP
        _JS-A @ REPEAT DROP R> DROP ;

\ Allocate every new global binding and closure before publishing any of them.
\ A failed declaration instantiation leaves the caller's previous globals live.
: _JS-PREPARE-GLOBAL  ( template ctx -- update )
    >R DUP _JS-DATA @ 8 AND IF DUP _JS-B @ R@ _JS-GLOBAL-BINDING DROP THEN
    _JS-LINK R@ _JS-TEMP OVER R@ _JS-DECL-HEAD
    DUP @ 3 PICK _JS-B @ SWAP _JS-FIND ?DUP IF NIP ELSE
        OVER _JS-DATA ! _JS-BINDING R@ _JS-NODE
        2 PICK _JS-B @ OVER _JS-B ! 2 PICK _JS-DATA @ DUP 8 AND IF 2 OR _JS-NONCONFIG OR ELSE 256 OR THEN OVER _JS-DATA !
    THEN OVER _JS-B !
    SWAP _JS-C @ ?DUP IF R@ _JS-CLOSURE OVER _JS-C ! THEN R> DROP ;
: _JS-PREPARE-GLOBALS  ( scope ctx -- updates )
    >R _JS-B @ 0 SWAP BEGIN DUP WHILE
        DUP R@ _JS-PREPARE-GLOBAL ROT OVER _JS-A ! SWAP _JS-A @ REPEAT DROP R> DROP ;
: _JS-PUBLISH-GLOBALS  ( updates ctx -- )
    >R BEGIN DUP WHILE
        DUP _JS-B @ OVER _JS-DATA @ ?DUP IF OVER SWAP R@ _JS-LINK-ENTRY THEN
        OVER _JS-C @ ?DUP IF OVER _JS-C ! THEN DROP _JS-A @ REPEAT DROP
    R@ _JS-DECLS @ R> _JS-GLOBAL @ _JS-D ! ;

: _JS-THIS-VALUE  ( ctx -- value )
    _JS-ENV @ BEGIN DUP WHILE DUP _JS-DATA @ IF _JS-C @ EXIT THEN _JS-A @ REPEAT ;
: _JS-ENTER-ENV  ( parent ctx -- env )
    >R _JS-ENVIRONMENT R@ _JS-NODE TUCK _JS-A ! DUP R> _JS-ENV ! ;
: _JS-BIND-ARG  ( value formal ctx -- prev-formal )
    >R DUP _JS-A @ SWAP DUP _JS-DATA @ DUP 1 AND IF 2DROP NIP R> DROP EXIT THEN
    256 OR SWAP _JS-B @ SWAP R@ _JS-ENV @ _JS-B R> _JS-ADD-ENTRY _JS-C ROT SWAP ! ;
: _JS-BIND-ARGS  ( argc formals ctx -- )
    >R DUP _JS-PARAM-COUNT ROT SWAP - ( formals excess )
    BEGIN DUP 0> WHILE R@ _JS-POP DROP 1- REPEAT
    BEGIN DUP 0< WHILE 1+ SWAP 0 SWAP R@ _JS-BIND-ARG SWAP REPEAT
    DROP BEGIN DUP WHILE R@ _JS-POP SWAP R@ _JS-BIND-ARG REPEAT DROP R> DROP ;

\ A frame record saves the caller's pc, environment, handler depth, operand
\ depth and strictness. It roots its callee and holds the object a
\ constructor returns by default, or an eval's completion value.
\ Cells: 0 pc, 1 environment, 2 handlers, 3 operands, 4 target, 5 strict,
\ 6 callee.
: _JS-TOP-FRAME  ( ctx -- frame|0 )
    _JS-FRAMES DUP @ SWAP CELL+ @ OVER = IF DROP 0 ELSE _JS-FRAME-BYTES - THEN ;
: _JS-SAVE-CALL  ( ctx -- frame )
    >R _JS-FRAME-BYTES R@ _JS-FRAMES R@ _JS-ROOM
    R@ _JS-PC @ OVER !  R@ _JS-ENV @ OVER CELL+ !
    R@ _JS-HANDLERS _JS-DEPTH OVER 2 CELLS + !
    R@ _JS-STACK _JS-DEPTH OVER 3 CELLS + !  0 OVER 4 CELLS + !
    R> _JS-STRICT @ OVER 5 CELLS + !  0 OVER 6 CELLS + ! ;

\ A call entry is two operand cells, the receiver and then the function.
\ A direct-eval candidate carries an internal receiver that reads as
\ undefined.
16 CONSTANT _JS-EVAL-THIS
: _JS-PUSH-CALLEE  ( this function ctx -- )  >R SWAP R@ _JS-PUSH R> _JS-PUSH ;
: _JS-POP-CALLEE  ( ctx -- )  DUP _JS-POP DROP _JS-POP DROP ;
: _JS-CALL-ENTRY  ( argc ctx -- addr )  _JS-STACK @ SWAP 1+ CELLS - ;
: _JS-CALLEE-THIS  ( a b -- this )
    DUP 2 AND IF DROP EXIT THEN NIP 1- S" eval" _JS-SPELLS? IF _JS-EVAL-THIS ELSE 0 THEN ;
: _JS-CONSTRUCTOR?  ( function -- flag )
    DUP _JS-DATA @ ?DUP IF NIP _JS-REC-FLAGS @ _JS-NF-CTOR AND 0<> EXIT THEN
    _JS-A @ _JS-DATA @ 18 AND 0= ;
\ A constructor's new object inherits from its prototype property. A native
\ that makes its own object receives zero instead.
: _JS-CONSTRUCT  ( function ctx -- object )
    >R DUP _JS-CONSTRUCTOR? 0= IF JS-E-TYPE THROW THEN
    DUP _JS-DATA @ ?DUP IF _JS-REC-FLAGS @ _JS-NF-OWN-OBJECT AND IF DROP 0 R> DROP EXIT THEN THEN
    S" prototype" R@ _JS-NAMED@ JS-OBJECT R> _JS-PLAIN OVER _JS-OBJECT? IF
        TUCK _JS-E ! ELSE NIP THEN ;

\ Conversions which call a JavaScript method resume on the VM's program
\ counter, so nested calls and catch handlers use the ordinary guest frames.
70 CONSTANT _JO-PRIMITIVE
71 CONSTANT _JO-SECOND-METHOD
72 CONSTANT _JO-PRIMITIVE-DONE
73 CONSTANT _JO-CONVERTED-ARG
74 CONSTANT _JO-CONVERTED-BINARY
77 CONSTANT _JO-LEFT-NUMERIC
78 CONSTANT _JO-EVAL-END
79 CONSTANT _JO-ORDINARY
82 CONSTANT _JO-GOT-EXOTIC
83 CONSTANT _JO-GOT-METHOD
84 CONSTANT _JO-GOT-CALLEE
87 CONSTANT _JO-UPDATE-NUMERIC
88 CONSTANT _JO-UPDATED
0 CONSTANT _JS-HINT-DEFAULT
1 CONSTANT _JS-HINT-NUMBER
2 CONSTANT _JS-HINT-STRING
: _JS-NEXT-OP  ( op ctx -- instruction )
    DUP >R _JS-NODE DUP R> _JS-PC _JS-PREPEND ;
: _JS-QUEUE-PRIMITIVE  ( value hint ctx -- )
    _JO-PRIMITIVE SWAP _JS-NEXT-OP TUCK _JS-DATA ! _JS-B ! ;
: _JS-FIRST-ARG  ( argc ctx -- first|undefined )
    >R BEGIN DUP 1 > WHILE R@ _JS-POP DROP 1- REPEAT
    IF R@ _JS-POP ELSE 0 THEN R> _JS-POP-CALLEE ;
\ A conversion that may call guest code ends in a word
\ ( receiver primitive ctx -- value ): at once for a primitive argument, or
\ after the object's toPrimitive, valueOf or toString returns.
: _JS-CONVERT-ARG  ( receiver arg hint finish ctx -- )
    >R 2 PICK _JS-OBJECT? IF
        _JO-CONVERTED-ARG R@ _JS-NEXT-OP 4 ROLL OVER _JS-B ! _JS-DATA !
        R> _JS-QUEUE-PRIMITIVE
    ELSE NIP R@ SWAP EXECUTE R> _JS-PUSH THEN ;
: _JS-FINISH-NUMBER  ( receiver primitive ctx -- value )
    >R DUP _JS-TAG JS-BIGINT = IF 10 R@ _JS-BIG-TEXT THEN
    R@ _JS-AS-NUM R@ _JS-NUM SWAP ?DUP IF TUCK _JS-A ! THEN R> DROP ;
: _JS-FINISH-BIGINT  ( receiver primitive ctx -- value )
    >R NIP DUP _JS-TAG CASE
        JS-BIGINT OF ENDOF JS-NUMBER OF _JS-UNBOX R@ _JS-BIG-FROM-NUM ENDOF
        JS-BOOLEAN OF R@ _JS-AS-NUM R@ _JS-BIG-FROM-NUM ENDOF
        JS-STRING OF R@ _JS-BIG-FROM-STRING ENDOF JS-E-TYPE THROW ENDCASE R> DROP ;
: _JS-RADIX  ( primitive|0 ctx -- radix )
    OVER IF _JS-AS-NUM DUP 2 S>F64 F64< OVER 37 S>F64 F64< 0= OR
        IF JS-E-RANGE THROW THEN F64>S ELSE 2DROP 10 THEN ;
: _JS-FINISH-BIG-TEXT  ( bigint radix ctx -- string )
    >R R@ _JS-RADIX R> _JS-BIG-TEXT ;
: _JS-FINISH-ISNAN  ( receiver primitive ctx -- flag )
    >R NIP R@ _JS-AS-NUM _JS-NAN? R> _JS-BOOL ;
: _JS-FINISH-STRING  ( receiver primitive ctx -- value )
    _JS-TO-STRING SWAP ?DUP IF TUCK _JS-A ! THEN ;
: _JS-FINISH-SYMBOL  ( receiver primitive ctx -- symbol )
    >R NIP DUP IF R@ _JS-TO-STRING THEN R> _JS-SYMBOL ;
: _JS-FINISH-DATE  ( receiver primitive ctx -- date )
    >R DUP _JS-TAG JS-STRING = IF JS-E-UNSUPPORTED THROW THEN
    R@ _JS-AS-NUM _JS-TIME-CLIP R> _JS-NUM OVER _JS-B ! ;
: _JS-FINISH-NUM-TEXT  ( number radix ctx -- string )
    >R R@ _JS-RADIX 10 <> IF JS-E-UNSUPPORTED THROW THEN _JS-UNBOX R> _JS-NUM-TEXT ;
: _JS-NEW-OR-VALUE  ( construct? receiver primitive -- value )
    ROT IF SWAP TUCK _JS-A ! ELSE NIP THEN ;
: _JS-FUNCTION-TEXT  ( receiver ctx -- string )
    >R DUP _JS-TAG JS-FUNCTION <> IF JS-E-TYPE THROW THEN
    DUP _JS-DATA @ 0= IF _JS-A @ _JS-E @ _JS-TEXT R> _JS-UTF8-STRING EXIT THEN
    S" function " R@ _JS-COPY-NAME SWAP _JS-DATA @ _JS-REC-NAME R@ _JS-COPY-NAME R@ _JS-STRING+
    S" () { [native code] }" R@ _JS-COPY-NAME R> _JS-STRING+ ;

\ Each cell in argv is a guest value reference. Arguments appear in source
\ order. They stay on the operand stack during the call, which keeps them
\ live. A synchronous host word returns one such reference or zero.
: _JS-HOST-ARGV  ( argc ctx -- argv )
    OVER IF _JS-STACK @ SWAP CELLS - ELSE 2DROP 0 THEN ;
: _JS-HOST-EXECUTE  ( argv argc ctx callback: xt( argv argc ctx -- value ) -- value )
    EXECUTE ;
: _JS-CALL-HOST  ( argc function ctx -- )
    >R _JS-B @ _JS-UNBOX OVER R@ _JS-HOST-ARGV SWAP >R OVER R> R@ SWAP _JS-HOST-EXECUTE
    SWAP 2 + CELLS NEGATE R@ _JS-STACK +! R> _JS-PUSH ;

\ The iteration intrinsics are made the first time a context needs each and
\ kept in one node, which one realm slot holds: %IteratorPrototype% (A),
\ %ArrayIteratorPrototype% (B), %StringIteratorPrototype% (C), the function
\ that is both Array.prototype.values and its Symbol.iterator (D), a node of
\ the hidden library functions the engine's own instructions call (E:
\ IteratorClose in A, CopyDataProperties in B), and a node of the keys of an
\ iterator result (F: value in A, done in B). Every arguments object has the
\ values function as its own Symbol.iterator; the iteration module supplies
\ its word. A context's record grows by one cell for all of them.
_JS-SLOT: _JS-RS-ITERATION
: _JS-ITERATION  ( ctx -- node )
    _JS-RS-ITERATION OVER _JS-REALM-SLOT DUP @ ?DUP IF NIP NIP EXIT THEN
    >R _JS-LINK SWAP _JS-NODE DUP R> ! ;
\ The node the iteration node's field at OFFSET holds, made on first use.
: _JS-ITER-PART  ( offset ctx -- node )
    TUCK _JS-ITERATION + DUP @ ?DUP IF NIP NIP EXIT THEN >R _JS-LINK SWAP _JS-NODE DUP R> ! ;
0 0 _JS-NATIVE: _JR-AP-VALUES values
: _JS-ARRAY-VALUES  ( ctx -- fn )
    DUP _JS-ITERATION _JS-D @ ?DUP IF NIP EXIT THEN
    >R _JR-AP-VALUES R@ _JS-NATIVE-FUNCTION DUP R> _JS-ITERATION _JS-D ! ;
: _JS-ARGS-ITERATOR!  ( object ctx -- )
    >R R@ _JS-ARRAY-VALUES _JS-RS-SYM-ITERATOR S" Symbol.iterator" R@ _JS-WELL-KNOWN-SYMBOL ROT
    _JS-ATTR-METHOD R> _JS-OWN-PROP! ;
: _JS-ARGUMENTS  ( argc code ctx -- object|0 )
    >R DUP _JS-DATA @ 8 AND 0= IF 2DROP R> DROP 0 EXIT THEN
    S" arguments" R@ _JS-COPY-NAME SWAP _JS-B @ OVER SWAP _JS-FIND IF
        2DROP R> DROP 0 EXIT THEN
    266 R@ _JS-ENV @ _JS-B R@ _JS-ADD-ENTRY JS-OBJECT R@ _JS-PLAIN TUCK SWAP _JS-C !
    _JS-ARGS-OBJECT OVER _JS-AUX ! OVER S>F64 R@ _JS-NUM OVER S" length" R@ _JS-METHOD-PROP!
    DUP R@ _JS-ARGS-ITERATOR!
    R@ _JS-STACK @ ROT BEGIN DUP WHILE 1- SWAP 1 CELLS - SWAP
        OVER @ OVER S>F64 R@ _JS-NUM-TEXT 4 PICK R@ _JS-LITERAL-PROP!
    REPEAT 2DROP R> DROP ;
: _JS-MAP-ARGUMENTS  ( arguments code ctx -- )
    >R _JS-B @ DUP _JS-PARAM-COUNT SWAP BEGIN DUP WHILE SWAP 1- SWAP
        DUP _JS-DATA @ 1 AND 0= IF DUP _JS-B @ R@ _JS-ENV @ _JS-B @ _JS-FIND
            2 PICK S>F64 R@ _JS-NUM-TEXT 4 PICK _JS-OWN ?DUP IF _JS-F ! ELSE DROP THEN THEN
        _JS-A @ REPEAT 2DROP DROP R> DROP ;
\ An array's next element; the top N operand cells, in order, become an
\ array's next elements.
: _JS-APPEND-TO  ( value array ctx -- )
    >R DUP _JS-DATA @ DUP 1+ 2 PICK _JS-DATA ! S>F64 R@ _JS-NUM-TEXT SWAP R> _JS-LITERAL-PROP! ;
: _JS-TAKE-ELEMENTS  ( n array ctx -- )
    ROT DUP >R CELLS OVER _JS-STACK @ SWAP -
    R@ 0 ?DO DUP I CELLS + @ 3 PICK 3 PICK _JS-APPEND-TO LOOP
    DROP R> CELLS NEGATE SWAP _JS-STACK +! DROP ;
\ A rest parameter (code flag 64) receives the arguments past the others as
\ a new array, which takes their place on the operand stack.
: _JS-REST-ARGS  ( argc code ctx -- argc' )
    >R _JS-B @ _JS-PARAM-COUNT 1- SWAP BEGIN 2DUP > WHILE 0 R@ _JS-PUSH 1+ REPEAT
    OVER - JS-ARRAY R@ _JS-PLAIN TUCK R@ _JS-TAKE-ELEMENTS R> _JS-PUSH 1+ ;
: _JS-CALL-GUEST  ( argc function this ctx -- )
    >R OVER _JS-C @ 2 PICK _JS-A @ _JS-C @ R@ _JS-ENTER-SCOPE ( argc fn this env )
    1 OVER _JS-AUX !
    2 PICK _JS-A @ _JS-DATA @ DUP 1 AND R@ _JS-STRICT !
    2 AND 0= OVER _JS-DATA ! R@ _JS-STRICT @ 0= IF
        OVER DUP 0= SWAP _JS-V-NULL = OR IF SWAP DROP R@ _JS-GOBJECT @ SWAP
        ELSE OVER _JS-OBJECT? 0= IF SWAP R@ _JS-TO-OBJECT SWAP THEN THEN THEN _JS-C !
    _JS-A @ DUP _JS-A @ R@ _JS-PC ! 2DUP R@ _JS-ARGUMENTS -ROT
    DUP _JS-DATA @ 64 AND IF TUCK R@ _JS-REST-ARGS SWAP THEN
    SWAP OVER _JS-B @ R@ _JS-BIND-ARGS SWAP ?DUP IF
        OVER _JS-DATA @ 96 AND R@ _JS-STRICT @ OR IF DROP ELSE OVER R@ _JS-MAP-ARGUMENTS THEN THEN
    R@ _JS-POP-CALLEE R@ _JS-STACK _JS-DEPTH R@ _JS-TOP-FRAME 3 CELLS + !
    _JS-C @ R> _JS-INSTANTIATE ;

\ Nested Script compilation borrows the active realm's heap.
: _JS-EVAL-BYTES  ( string ctx -- addr bytes )
    >R _JS-TEXT DUP 2/ 3 * _JS-LINK R> _JS-ALLOC _JS-HEADER + DUP >R -ROT
    BEGIN DUP WHILE OVER W@ DUP UTF16-HIGH? 2 PICK 2 > AND IF
        2 PICK 2 + W@ DUP UTF16-LOW? IF
            UTF16-JOIN -ROT 2 - SWAP 2 + SWAP ROT
        ELSE DROP THEN THEN
        3 ROLL UTF8-ENCODE -ROT 2 - SWAP 2 + SWAP
    REPEAT 2DROP R> TUCK - ;
: _JS-COMPILE-EVAL  ( string strict? ctx -- script )
    >R R@ _JS-CURSOR 7 CELLS 0 FILL R@ _JS-SCOPE 5 CELLS 0 FILL R@ _JS-STRICT !
    R@ _JS-EVAL-BYTES OVER R@ _JS-CURSOR ! + R@ _JS-END !
    R@ _JS-LEX R@ _JS-COMPILE _JO-EVAL-END R@ _JS-OP _JS-LINK R@ _JS-NODE
    R@ _JS-PROGRAM @ OVER _JS-A ! R@ _JS-DECLS @ OVER _JS-B ! R> _JS-STRICT @ OVER _JS-DATA ! ;
\ A compilation nested in a run, by COMPILE, keeps the
\ suspended caller's compiler registers in a node and its stack roots on the
\ return stack, and puts both back whatever the outcome; a run never compiles
\ in library mode. One that runs out of memory starts once more after the
\ run collects with the stacks as roots.
: _JS-ASIDE-ONCE  ( a b compile: xt( a b ctx -- script ) ctx -- script|0 status )
    DUP >R 12 CELLS _JS-LINK R@ _JS-ALLOC _JS-HEADER +
    R@ _JS-CURSOR OVER 7 CELLS CMOVE R@ _JS-SCOPE OVER 7 CELLS + 5 CELLS CMOVE
    R@ _JS-STACK-ROOTS @ 0 R@ _JS-STACK-ROOTS ! >R >R SWAP CATCH ?DUP IF NIP NIP NIP 0 SWAP ELSE 0 THEN
    R> R> R> TUCK _JS-STACK-ROOTS ! 0 OVER _JS-LIBRARY ! DUP _JS-END-COMPILE
    2DUP _JS-CURSOR 7 CELLS CMOVE _JS-SCOPE SWAP 7 CELLS + SWAP 5 CELLS CMOVE ;
: _JS-ASIDE  ( a b compile: xt( a b ctx -- script ) ctx -- script )
    >R 2 PICK 2 PICK 2 PICK R@ _JS-ASIDE-ONCE ?DUP IF
        DUP JS-E-MEMORY <> R@ _JS-STACK-ROOTS @ 0= OR IF THROW THEN
        2DROP R@ _JS-RESCUE DROP R@ _JS-ASIDE-ONCE THROW
    ELSE NIP NIP NIP THEN R> DROP ;
: _JS-NESTED-CODE  ( string strict? ctx -- script )  ['] _JS-COMPILE-EVAL SWAP _JS-ASIDE ;
: _JS-CHECK-EVAL-VAR  ( name env -- )
    BEGIN 2DUP _JS-B @ _JS-FIND ?DUP IF _JS-DATA @ 8 AND 0= IF JS-E-SYNTAX THROW THEN THEN
        DUP _JS-AUX @ IF 2DROP EXIT THEN _JS-A @ AGAIN ;
: _JS-EVAL-CALL  ( argc ctx -- )
    >R DUP R@ _JS-CALL-ENTRY 1 CELLS - @ _JS-EVAL-THIS = SWAP R@ _JS-FIRST-ARG
    DUP _JS-TAG JS-STRING <> IF NIP R> _JS-PUSH EXIT THEN
    OVER R@ _JS-STRICT @ AND R@ _JS-NESTED-CODE ( direct? script )
    SWAP IF R@ _JS-ENV @ ELSE R@ _JS-GLOBAL @ THEN
    OVER _JS-DATA @ 0= IF OVER _JS-B @ _JS-B @ BEGIN DUP WHILE
        DUP _JS-DATA @ 8 AND IF DUP _JS-B @ 2 PICK _JS-CHECK-EVAL-VAR THEN _JS-A @ REPEAT DROP THEN
    R@ _JS-SAVE-CALL DROP
    OVER _JS-B @ R@ _JS-ENTER-SCOPE OVER _JS-DATA @ DUP R@ _JS-STRICT ! SWAP _JS-AUX !
    DUP _JS-A @ R@ _JS-PC ! _JS-B @ R> _JS-INSTANTIATE ;
\ Each native runs as ( argc construct? function receiver ctx -- ): it pops
\ its arguments and call entry from the operand stack and pushes its result,
\ or queues the instructions that will.
: _JS-THIS-ARG  ( argc construct? fn this ctx -- this arg )  >R NIP NIP SWAP R> _JS-FIRST-ARG ;
: _JS-WRAPPED-RESULT  ( argc construct? fn this tag xt ctx -- )
    DUP >R SWAP >R SWAP >R _JS-THIS-ARG DROP R> _JS-WRAPPER-VALUE R> R@ SWAP EXECUTE R> _JS-PUSH ;
: _JS-AS-IS  ( value ctx -- value )  DROP ;
: _JN-NUMBER  ( argc construct? fn this ctx -- )
    >R NIP AND SWAP DUP R@ _JS-FIRST-ARG SWAP 0= IF DROP 0 R@ _JS-NUM THEN
    _JS-HINT-NUMBER ['] _JS-FINISH-NUMBER R> _JS-CONVERT-ARG ;
: _JN-STRING  ( argc construct? fn this ctx -- )
    >R NIP AND SWAP DUP R@ _JS-FIRST-ARG SWAP 0= IF DROP S" " R@ _JS-COPY-NAME THEN
    OVER 0= IF DUP _JS-TAG JS-SYMBOL = IF R@ _JS-SYMBOL-TEXT THEN THEN
    _JS-HINT-STRING ['] _JS-FINISH-STRING R> _JS-CONVERT-ARG ;
: _JN-DATE  ( argc construct? fn this ctx -- )
    >R NIP OVER IF 2 PICK 1 > IF JS-E-UNSUPPORTED THROW THEN THEN
    ROT DUP R@ _JS-FIRST-ARG SWAP 0= IF DROP DT-NOW-MS S>F64 R@ _JS-NUM THEN
    ROT IF DUP _JS-TAG JS-OBJECT = IF DUP _JS-B @ ?DUP IF NIP THEN THEN
        _JS-HINT-DEFAULT ['] _JS-FINISH-DATE R> _JS-CONVERT-ARG
    ELSE 2DROP DT-NOW-MS S>F64 R@ _JS-NUM R@ _JS-DATE-TEXT R> _JS-PUSH THEN ;
: _JN-FPROTO  ( argc construct? fn this ctx -- )
    >R 2DROP DROP R@ _JS-FIRST-ARG DROP 0 R> _JS-PUSH ;
: _JN-FN-TOSTRING  ( argc construct? fn this ctx -- )
    DUP >R _JS-THIS-ARG DROP R@ _JS-FUNCTION-TEXT R> _JS-PUSH ;
: _JN-DATE-VALUE  ( argc construct? fn this ctx -- )
    DUP >R _JS-THIS-ARG DROP _JS-DATE-VALUE R> _JS-PUSH ;
: _JN-DATE-TEXT  ( argc construct? fn this ctx -- )
    DUP >R _JS-THIS-ARG DROP _JS-DATE-VALUE R@ _JS-DATE-TEXT R> _JS-PUSH ;
: _JN-DATE-PRIM  ( argc construct? fn this ctx -- )
    DUP >R _JS-THIS-ARG OVER _JS-OBJECT? 0= IF JS-E-TYPE THROW THEN
    DUP _JS-TAG JS-STRING <> IF JS-E-TYPE THROW THEN
    DUP S" number" _JS-SPELLS? IF DROP _JS-HINT-NUMBER ELSE
        DUP S" default" _JS-SPELLS? SWAP S" string" _JS-SPELLS? OR 0= IF JS-E-TYPE THROW THEN
        _JS-HINT-STRING THEN
    _JO-ORDINARY R> _JS-NEXT-OP TUCK _JS-DATA ! _JS-B ! ;
: _JN-SYMBOL  ( argc construct? fn this ctx -- )
    DUP >R _JS-THIS-ARG NIP 0 SWAP _JS-HINT-STRING ['] _JS-FINISH-SYMBOL R> _JS-CONVERT-ARG ;
: _JN-SYM-VALUE  ( argc construct? fn this ctx -- )
    JS-SYMBOL ['] _JS-AS-IS ROT _JS-WRAPPED-RESULT ;
: _JN-SYM-TEXT  ( argc construct? fn this ctx -- )
    JS-SYMBOL ['] _JS-SYMBOL-TEXT ROT _JS-WRAPPED-RESULT ;
: _JN-BOOLEAN  ( argc construct? fn this ctx -- )
    >R NIP ROT R@ _JS-FIRST-ARG _JS-TRUTH R@ _JS-BOOL _JS-NEW-OR-VALUE R> _JS-PUSH ;
: _JN-BOOL-VALUE  ( argc construct? fn this ctx -- )
    JS-BOOLEAN ['] _JS-AS-IS ROT _JS-WRAPPED-RESULT ;
: _JN-BOOL-TEXT  ( argc construct? fn this ctx -- )
    JS-BOOLEAN ['] _JS-TO-STRING ROT _JS-WRAPPED-RESULT ;
: _JN-BIGINT  ( argc construct? fn this ctx -- )
    DUP >R _JS-THIS-ARG NIP 0 SWAP _JS-HINT-NUMBER ['] _JS-FINISH-BIGINT R> _JS-CONVERT-ARG ;
: _JN-BIG-VALUE  ( argc construct? fn this ctx -- )
    JS-BIGINT ['] _JS-AS-IS ROT _JS-WRAPPED-RESULT ;
: _JN-BIG-TEXT  ( argc construct? fn this ctx -- )
    DUP >R _JS-THIS-ARG SWAP JS-BIGINT _JS-WRAPPER-VALUE SWAP
    _JS-HINT-NUMBER ['] _JS-FINISH-BIG-TEXT R> _JS-CONVERT-ARG ;
: _JN-OBJECT  ( argc construct? fn this ctx -- )
    >R NIP ROT R@ _JS-FIRST-ARG DUP 0= OVER _JS-V-NULL = OR IF
        DROP SWAP 0= IF DROP JS-OBJECT R@ _JS-PLAIN THEN
    ELSE NIP NIP R@ _JS-TO-OBJECT THEN R> _JS-PUSH ;
: _JN-ISNAN  ( argc construct? fn this ctx -- )
    DUP >R _JS-THIS-ARG NIP 0 SWAP _JS-HINT-NUMBER ['] _JS-FINISH-ISNAN R> _JS-CONVERT-ARG ;
: _JN-NUMBER-ISNAN  ( argc construct? fn this ctx -- )
    DUP >R _JS-THIS-ARG NIP DUP _JS-TAG JS-NUMBER = IF _JS-UNBOX _JS-NAN? ELSE DROP FALSE THEN
    R@ _JS-BOOL R> _JS-PUSH ;
: _JN-STR-VALUE  ( argc construct? fn this ctx -- )
    JS-STRING ['] _JS-AS-IS ROT _JS-WRAPPED-RESULT ;
: _JN-NUM-VALUE  ( argc construct? fn this ctx -- )
    JS-NUMBER ['] _JS-AS-IS ROT _JS-WRAPPED-RESULT ;
: _JN-NUM-TEXT  ( argc construct? fn this ctx -- )
    DUP >R _JS-THIS-ARG SWAP JS-NUMBER _JS-WRAPPER-VALUE SWAP
    _JS-HINT-NUMBER ['] _JS-FINISH-NUM-TEXT R> _JS-CONVERT-ARG ;
: _JN-OBJ-VALUE  ( argc construct? fn this ctx -- )
    DUP >R _JS-THIS-ARG DROP R@ _JS-TO-OBJECT R> _JS-PUSH ;
: _JN-EVAL  ( argc construct? fn this ctx -- )  >R 2DROP DROP R> _JS-EVAL-CALL ;
: _JN-HOST  ( argc construct? fn this ctx -- )  >R DROP NIP R> _JS-CALL-HOST ;
' _JN-NUMBER _JR-NUMBER !            ' _JN-STRING _JR-STRING !
' _JN-DATE _JR-DATE !                ' _JN-FPROTO _JR-FPROTO !
' _JN-FN-TOSTRING _JR-FN-TOSTRING !  ' _JN-DATE-VALUE _JR-DATE-VALUEOF !
' _JN-DATE-VALUE _JR-DATE-GETTIME !  ' _JN-DATE-TEXT _JR-DATE-TOSTRING !
' _JN-DATE-PRIM _JR-DATE-TOPRIM !    ' _JN-SYMBOL _JR-SYMBOL !
' _JN-SYM-VALUE _JR-SYM-VALUEOF !    ' _JN-SYM-TEXT _JR-SYM-TOSTRING !
' _JN-SYM-VALUE _JR-SYM-TOPRIM !     ' _JN-BOOLEAN _JR-BOOLEAN !
' _JN-BOOL-VALUE _JR-BOOL-VALUEOF !  ' _JN-BOOL-TEXT _JR-BOOL-TOSTRING !
' _JN-BIGINT _JR-BIGINT !            ' _JN-BIG-VALUE _JR-BIG-VALUEOF !
' _JN-BIG-TEXT _JR-BIG-TOSTRING !    ' _JN-OBJECT _JR-OBJECT !
' _JN-ISNAN _JR-ISNAN !              ' _JN-NUMBER-ISNAN _JR-NUMBER-ISNAN !
' _JN-STR-VALUE _JR-STR-VALUEOF !    ' _JN-STR-VALUE _JR-STR-TOSTRING !
' _JN-NUM-VALUE _JR-NUM-VALUEOF !    ' _JN-NUM-TEXT _JR-NUM-TOSTRING !
' _JN-OBJ-VALUE _JR-OBJ-VALUEOF !
' _JN-EVAL _JR-EVAL !
' _JN-HOST _JR-HOST !

\ Entering a guest function allocates its activation. Failure there is
\ stack exhaustion, which the interpreter raises as a RangeError.
: _JS-INVOKE-GUEST  ( argc construct? fn this ctx -- )
    >R TRUE R@ _JS-CALLING ! R@ _JS-SAVE-CALL 2 PICK OVER 6 CELLS + !
    3 PICK IF OVER OVER 4 CELLS + ! THEN
    DROP ROT DROP R@ _JS-CALL-GUEST 0 R> _JS-CALLING ! ;
\ A call entry is a receiver and a function below the arguments. A native
\ function's record supplies the word that runs it.
: _JS-INVOKE  ( argc construct? ctx -- )
    >R OVER R@ _JS-CALL-ENTRY DUP @ SWAP 1 CELLS - @ ( argc construct? fn this )
    2 PICK IF DROP DUP _JS-TAG JS-FUNCTION <> IF JS-E-TYPE THROW THEN DUP R@ _JS-CONSTRUCT THEN
    OVER _JS-TAG JS-FUNCTION <> IF JS-E-TYPE THROW THEN
    DUP _JS-EVAL-THIS = IF DROP 0 THEN
    OVER _JS-DATA @ ?DUP IF @ R> SWAP EXECUTE EXIT THEN
    R> _JS-INVOKE-GUEST ;
: _JS-RETURN-FROM  ( ctx -- )
    >R R@ _JS-POP-VALUE R@ _JS-TOP-FRAME DUP 0= IF JS-E-INTERNAL THROW THEN
    DUP 4 CELLS + @ ?DUP IF 2 PICK _JS-OBJECT? IF DROP ELSE ROT DROP SWAP THEN THEN
    DUP 3 CELLS + @ R@ _JS-STACK _JS-DEPTH!  DUP 2 CELLS + @ R@ _JS-HANDLERS _JS-DEPTH!
    DUP CELL+ @ R@ _JS-ENV !  DUP @ R@ _JS-PC !
    DUP 5 CELLS + @ R@ _JS-STRICT !  R@ _JS-FRAMES !  R> _JS-PUSH ;

\ A write through a reference searches the prototype chain once. An accessor
\ it meets takes the write through its setter, unless a virtual property, such
\ as an array's length or a string's index, lies before it along the chain;
\ an accessor without a setter refuses the write. Any other write is a data
\ write with what the search met.
: _JS-VIRTUAL-BEFORE?  ( key from upto -- flag )
    >R BEGIN DUP R@ <> WHILE 2DUP _JS-VIRTUAL IF 2DROP R> DROP TRUE EXIT THEN _JS-E @ REPEAT
    2DROP R> DROP FALSE ;
: _JS-SET-VIA  ( value receiver binding ctx -- )
    >R _JS-E @ ?DUP IF R@ _JS-PUSH-CALLEE R@ _JS-PUSH _JO-DROP R@ _JS-NEXT-OP DROP 1 FALSE R> _JS-INVOKE
    ELSE 2DROP R> _JS-REFUSE THEN ;
\ Whether the binding a search from FROM met is an accessor that takes the write.
: _JS-SETTER-BINDING?  ( key from binding owner -- flag )
    OVER IF OVER _JS-DATA @ _JS-ACCESSOR AND IF NIP _JS-VIRTUAL-BEFORE? 0= EXIT THEN THEN
    2DROP 2DROP FALSE ;
\ A primitive base writes only through a setter its prototype chain holds;
\ any other write raises TypeError for null, undefined or strict code. A
\ string's own fields come first along its chain.
: _JS-PUT-PRIMITIVE  ( value base key ctx -- )
    >R OVER _JS-TAG DUP JS-NULL = SWAP JS-UNDEFINED = OR IF JS-E-TYPE THROW THEN
    OVER _JS-TAG JS-STRING = IF 2DUP SWAP _JS-STRING-FIELD? IF 2DROP DROP R> _JS-REFUSE EXIT THEN THEN
    OVER _JS-TAG R@ _JS-CTOR _JS-F @ 2DUP _JS-WRITE-FIND
    2OVER 2OVER _JS-SETTER-BINDING? IF DROP NIP NIP R> _JS-SET-VIA EXIT THEN
    2DROP 2DROP 2DROP R> _JS-REFUSE ;
: _JS-PUT-PROPERTY  ( value base key ctx -- )
    >R OVER _JS-OBJECT? 0= IF R> _JS-PUT-PRIMITIVE EXIT THEN
    DUP 2 PICK _JS-WRITE-FIND 2 PICK 4 PICK 3 PICK 3 PICK _JS-SETTER-BINDING? IF
        DROP NIP R> _JS-SET-VIA EXIT THEN
    >R >R SWAP R> R> R> _JS-PROP-SET ;
: _JS-GETTER  ( receiver binding ctx -- )
    >R _JS-D @ ?DUP IF R@ _JS-PUSH-CALLEE 0 FALSE R> _JS-INVOKE
    ELSE DROP 0 R> _JS-PUSH THEN ;
\ A read searches once and calls the getter of an accessor it finds.
: _JS-READ-PROPERTY  ( key receiver ctx -- )
    >R TUCK R@ _JS-PROP-FIND IF R> _JS-GETTER ELSE NIP R> _JS-PUSH THEN ;
: _JS-READ-REF  ( a b ctx -- )
    >R R@ _JS-REF-FIND IF R> _JS-GETTER ELSE R> _JS-PUSH THEN ;
\ Strict code writes a name through its current binding, since a getter may
\ have deleted the configurable global property the reference found.
: _JS-FRESH-BINDING  ( a b ctx -- a' b )
    >R DUP 2 AND 0= R@ _JS-STRICT @ AND IF OVER ?DUP IF _JS-DATA @ 296 AND 0= IF
        NIP DUP 1- R@ _JS-LOOK DUP 0= IF OVER 1- R@ _JS-INHERITED? 0= IF JS-E-REFERENCE THROW THEN THEN
        SWAP THEN THEN THEN R> DROP ;
\ A name's binding takes the write; one that is an accessor, a global
\ object's, takes it through its setter, with the global object as the
\ receiver. A name without a binding writes the global object's property,
\ which strict code must find.
: _JS-PUT-REF  ( value a b ctx -- )
    DUP >R _JS-FRESH-BINDING R>
    OVER 2 AND IF >R 2 - R> _JS-PUT-PROPERTY EXIT THEN
    >R 1- OVER ?DUP IF NIP NIP DUP _JS-DATA @ _JS-ACCESSOR AND IF
            R@ _JS-GOBJECT @ SWAP R> _JS-SET-VIA EXIT THEN
        R> _JS-SET-BINDING EXIT THEN
    NIP R@ _JS-STRICT @ IF DUP R@ _JS-INHERITED? 0= IF JS-E-REFERENCE THROW THEN THEN
    R@ _JS-GOBJECT @ R> _JS-PROP! ;
: _JS-GOT-METHOD  ( object method ctx -- )
    >R DUP _JS-TAG JS-FUNCTION <> IF DROP R> _JS-PUSH EXIT THEN
    R@ _JS-PUSH-CALLEE 0 FALSE R> _JS-INVOKE ;
: _JS-TRY-METHOD  ( object addr len ctx -- )
    >R R@ _JS-COPY-NAME OVER R@ _JS-PROP-FIND IF
        _JO-GOT-METHOD R@ _JS-NEXT-OP 2 PICK SWAP _JS-B ! R> _JS-GETTER
    ELSE R> _JS-GOT-METHOD THEN ;
: _JS-ORDINARY-PRIMITIVE  ( object hint ctx -- )
    >R _JS-HINT-STRING =
    _JO-SECOND-METHOD R@ _JS-NEXT-OP 2 PICK OVER _JS-B ! OVER SWAP _JS-DATA !
    IF S" toString" ELSE S" valueOf" THEN R> _JS-TRY-METHOD ;
: _JS-HINT-TEXT  ( hint ctx -- string )
    >R CASE _JS-HINT-STRING OF S" string" ENDOF _JS-HINT-NUMBER OF S" number" ENDOF
        >R S" default" R> ENDCASE R> _JS-COPY-NAME ;
: _JS-EXOTIC  ( object hint method ctx -- )
    >R
    DUP _JS-TAG DUP JS-NULL = SWAP JS-UNDEFINED = OR IF DROP R> _JS-ORDINARY-PRIMITIVE EXIT THEN
    DUP _JS-TAG JS-FUNCTION <> IF JS-E-TYPE THROW THEN
    _JO-PRIMITIVE-DONE R@ _JS-NEXT-OP DROP
    ROT SWAP R@ _JS-PUSH-CALLEE R@ _JS-HINT-TEXT R@ _JS-PUSH
    1 FALSE R> _JS-INVOKE ;
: _JS-PRIMITIVE  ( value hint ctx -- )
    >R OVER _JS-OBJECT? 0= IF DROP R> _JS-PUSH EXIT THEN
    R@ _JS-TO-PRIM-KEY 2 PICK R@ _JS-PROP-FIND IF
        -ROT _JO-GOT-EXOTIC R@ _JS-NEXT-OP TUCK _JS-DATA !
        OVER SWAP _JS-B ! SWAP R> _JS-GETTER
    ELSE R> _JS-EXOTIC THEN ;
: _JS-SECOND-METHOD  ( instruction ctx -- )
    >R R@ _JS-TOP _JS-OBJECT? IF R@ _JS-POP DROP
        _JO-PRIMITIVE-DONE R@ _JS-NEXT-OP DROP
        DUP _JS-B @ SWAP _JS-DATA @ IF S" valueOf" ELSE S" toString" THEN
        R@ _JS-TRY-METHOD
    ELSE DROP THEN R> DROP ;
: _JS-NUMERIC-OP?  ( op -- flag )
    DUP _JO-SUB _JO-DIV 1+ WITHIN SWAP _JO-MOD _JO-BITXOR 1+ WITHIN OR ;
: _JS-BINARY-CONVERTS?  ( left right op -- flag )
    DUP _JO-ADD _JO-DIV 1+ WITHIN OVER _JO-LT _JO-GE 1+ WITHIN OR OVER _JS-NUMERIC-OP? OR IF
        DROP _JS-OBJECT? SWAP _JS-OBJECT? OR EXIT THEN
    DUP _JO-EQ = SWAP _JO-NE = OR IF
        2DUP _JS-OBJECT? SWAP _JS-OBJECT? <> IF
            OVER _JS-OBJECT? IF SWAP THEN DROP _JS-TAG
            DUP JS-NULL <> SWAP JS-UNDEFINED <> AND EXIT THEN THEN
    2DROP FALSE ;
\ Two numbers need no conversion or type dispatch: their result follows from
\ the binary64 operation alone.
: _JS-NUMBERS?  ( left right -- flag )
    _JS-NUM-BIAS U< 0= SWAP _JS-NUM-BIAS U< 0= AND ;
: _JS-NUMBER-OP  ( left right op ctx -- )
    >R >R _JS-UNBOX SWAP _JS-UNBOX SWAP R> CASE
        _JO-ADD OF F64+ _JS-BOX ENDOF
        _JO-LT OF F64< R@ _JS-BOOL ENDOF
        _JO-SUB OF F64- _JS-BOX ENDOF
        _JO-MUL OF F64* _JS-BOX ENDOF
        _JO-DIV OF F64/ _JS-BOX ENDOF
        _JO-GT OF SWAP F64< R@ _JS-BOOL ENDOF
        _JO-LE OF F64<= R@ _JS-BOOL ENDOF
        _JO-GE OF SWAP F64<= R@ _JS-BOOL ENDOF
        _JO-STRICTEQ OF F64= R@ _JS-BOOL ENDOF
        _JO-EQ OF F64= R@ _JS-BOOL ENDOF
        _JO-STRICTNE OF F64= 0= R@ _JS-BOOL ENDOF
        _JO-NE OF F64= 0= R@ _JS-BOOL ENDOF
        >R R@ _JS-NUMBER-BINARY _JS-BOX R>
    ENDCASE R> _JS-PUSH ;
: _JS-BINARY  ( op ctx -- )
    >R R@ _JS-POP-VALUE R@ _JS-POP-VALUE SWAP ROT ( left right op )
    DUP _JO-INSTANCEOF <> IF 2 PICK 2 PICK _JS-NUMBERS? IF R> _JS-NUMBER-OP EXIT THEN THEN
    2 PICK 2 PICK 2 PICK _JS-BINARY-CONVERTS? IF
        DUP _JO-CONVERTED-BINARY R@ _JS-NEXT-OP _JS-DATA !
        DUP _JO-ADD = OVER _JO-EQ = OR OVER _JO-NE = OR IF DROP
            _JS-HINT-DEFAULT R@ _JS-QUEUE-PRIMITIVE _JS-HINT-DEFAULT
        ELSE SWAP _JS-HINT-NUMBER R@ _JS-QUEUE-PRIMITIVE
            _JS-NUMERIC-OP? IF _JO-LEFT-NUMERIC R@ _JS-NEXT-OP DROP THEN _JS-HINT-NUMBER THEN
        R> _JS-PRIMITIVE EXIT THEN
    R> _JS-BINARY-VALUES ;
: _JS-UNARY-NUM  ( op ctx -- )
    >R R@ _JS-POP-VALUE DUP _JS-OBJECT? IF
        SWAP R@ _JS-NEXT-OP DROP _JS-HINT-NUMBER R> _JS-PRIMITIVE EXIT THEN
    DUP _JS-TAG JS-BIGINT = IF SWAP CASE _JO-NEG OF R@ _JS-BIG-NEGATE ENDOF
        _JO-BITNOT OF R@ _JS-BIG-NEGATE 0xBFF0000000000000 R@ _JS-BIG-FROM-NUM R@ _JS-BIG-ADD ENDOF
        JS-E-TYPE THROW ENDCASE
    ELSE R@ _JS-AS-NUM SWAP CASE _JO-NEG OF 0x8000000000000000 XOR ENDOF
        _JO-BITNOT OF _JS-TO-INT32 INVERT S>F64 ENDOF ENDCASE R@ _JS-NUM THEN R> _JS-PUSH ;

\ A property access on null or undefined throws before its key converts.
: _JS-PROPERTY-KEY  ( ctx -- )
    >R R@ _JS-POP-VALUE R@ _JS-TOP DUP 0= SWAP _JS-V-NULL = OR IF JS-E-TYPE THROW THEN
    DUP _JS-OBJECT? IF
        _JO-KEY R@ _JS-NEXT-OP DROP _JS-HINT-STRING R> _JS-PRIMITIVE EXIT THEN
    DUP _JS-TAG JS-SYMBOL <> IF R@ _JS-TO-STRING THEN R> _JS-PUSH ;
\ An update pending a conversion keeps its reference in B and C.
\ An update's flags: 1 postfix, 2 decrement.
: _JS-STEP-BITS  ( flags -- bits )  2 AND IF 0xBFF0000000000000 ELSE 0x3FF0000000000000 THEN ;
: _JS-WRITE-INCREMENT  ( flags a b primitive ctx -- )
    >R DUP _JS-TAG JS-BIGINT = IF DUP 4 PICK _JS-STEP-BITS R@ _JS-BIG-FROM-NUM R@ _JS-BIG-ADD
    ELSE R@ _JS-AS-NUM DUP R@ _JS-NUM SWAP 4 PICK _JS-STEP-BITS F64+ R@ _JS-NUM THEN
    4 PICK 1 AND IF OVER ELSE DUP THEN R@ _JS-PUSH NIP >R ROT DROP R> -ROT R> _JS-PUT-REF ;
\ An update whose value comes from a getter or needs a conversion continues
\ in an UPDATE-NUMERIC instruction that keeps its flags and reference.
: _JS-UPDATE-LATER  ( flags a b ctx -- )
    >R _JO-UPDATE-NUMERIC R@ _JS-NEXT-OP >R ROT R@ _JS-DATA ! R@ _JS-C ! R> _JS-B ! R> DROP ;
: _JS-UPDATE  ( flags ctx -- )
    >R R@ _JS-POP-REF 2DUP R@ _JS-REF-FIND IF
        R@ SWAP >R SWAP >R _JS-UPDATE-LATER R> R> R> _JS-GETTER EXIT THEN
    DUP _JS-OBJECT? 0= IF R> _JS-WRITE-INCREMENT EXIT THEN
    R@ SWAP >R _JS-UPDATE-LATER R> R> _JS-PUSH ;
: _JS-UPDATE-NUMERIC  ( instruction ctx -- )
    >R _JO-UPDATED R@ _JS-NEXT-OP _JS-B ! R@ _JS-POP _JS-HINT-NUMBER R> _JS-PRIMITIVE ;
: _JS-UPDATED  ( instruction ctx -- )
    >R DUP _JS-DATA @ OVER _JS-B @ ROT _JS-C @ R@ _JS-POP R> _JS-WRITE-INCREMENT ;

\ typeof reads an unresolvable name as undefined.
: _JS-TYPEOF  ( ctx -- )
    >R R@ _JS-POP DUP _JS-REF? IF R@ _JS-POP SWAP
        DUP 2 AND 0= 2 PICK 0= AND IF DUP 1- R@ _JS-INHERITED? 0= ELSE FALSE THEN IF 2DROP 0 ELSE
            R@ _JS-REF-FIND IF _JO-TYPEOF R@ _JS-NEXT-OP DROP R> _JS-GETTER EXIT THEN THEN THEN
    R@ _JS-TYPE-NAME R> _JS-PUSH ;
\ A call's receiver is a property reference's base, or undefined.
: _JS-PRECALL  ( ctx -- )
    >R R@ _JS-POP DUP _JS-REF? 0= IF 0 R@ _JS-PUSH R> _JS-PUSH EXIT THEN
    R@ _JS-POP SWAP 2DUP _JS-CALLEE-THIS -ROT R@ _JS-REF-FIND IF
        ROT _JO-GOT-CALLEE R@ _JS-NEXT-OP _JS-B ! R> _JS-GETTER EXIT THEN
    SWAP R@ _JS-PUSH R> _JS-PUSH ;

\ An array's length set to an object: ArraySetLength converts the object
\ twice, for ToUint32 and then for ToNumber, each through its primitive in
\ the guest, and sets the length when both agree and it is still writable.
: _JS-LENGTH-FROM-OBJECT  ( object array ctx -- )
    >R _JO-LENGTH-UINT32 R@ _JS-NEXT-OP TUCK _JS-B ! OVER SWAP _JS-C !
    _JS-HINT-NUMBER R> _JS-QUEUE-PRIMITIVE ;
' _JS-LENGTH-FROM-OBJECT _JS-LENGTH-OBJECT !
: _JX-LENGTH-UINT32  ( instruction ctx -- )
    >R R@ _JS-POP R@ _JS-AS-NUM _JS-TO-UINT32 _JO-LENGTH-NUMBER R@ _JS-NEXT-OP TUCK _JS-DATA !
    OVER _JS-B @ SWAP _JS-B ! _JS-C @ _JS-HINT-NUMBER R> _JS-QUEUE-PRIMITIVE ;
: _JX-LENGTH-NUMBER  ( instruction ctx -- )
    >R R@ _JS-POP R@ _JS-AS-NUM OVER _JS-DATA @ U>F64 OVER F64= 0= IF JS-E-RANGE THROW THEN
    SWAP _JS-B @ DUP _JS-AUX @ _JS-LEN-FIXED AND IF 2DROP R> _JS-REFUSE EXIT THEN
    R> _JS-LENGTH-BITS! ;
\ An array literal defines its elements, so a setter or read-only element a
\ prototype holds does not stand in their way.
: _JS-ADD-ELEMENT  ( value ctx -- )  DUP _JS-TOP SWAP _JS-APPEND-TO ;
\ A try handler records its catch target, environment, operand and frame
\ depths and strictness, one cell each.
: _JS-TRY-HANDLER  ( target ctx -- )
    >R _JS-HANDLER-BYTES R@ _JS-HANDLERS R@ _JS-ROOM TUCK !
    R@ _JS-ENV @ OVER CELL+ !  R@ _JS-STACK _JS-DEPTH OVER 2 CELLS + !
    R@ _JS-FRAMES _JS-DEPTH OVER 3 CELLS + !  R> _JS-STRICT @ SWAP 4 CELLS + ! ;
: _JS-TOP-HANDLER  ( ctx -- handler|0 )
    _JS-HANDLERS DUP @ SWAP CELL+ @ OVER = IF DROP 0 ELSE _JS-HANDLER-BYTES - THEN ;
: _JS-POP-HANDLER  ( ctx -- )  _JS-HANDLERS _JS-HANDLER-BYTES NEGATE SWAP +! ;
\ Restore the handler's state before building the error, so a collection
\ after stack exhaustion can reclaim the abandoned activations.
: _JS-CATCH-ERROR  ( status ctx -- )
    >R R@ _JS-TOP-HANDLER R@ _JS-POP-HANDLER
    DUP @ R@ _JS-PC !  DUP CELL+ @ R@ _JS-ENV !
    DUP 2 CELLS + @ R@ _JS-STACK _JS-DEPTH!  DUP 3 CELLS + @ R@ _JS-FRAMES _JS-DEPTH!
    4 CELLS + @ R@ _JS-STRICT !
    R@ _JS-EXHAUSTED @ IF 0 R@ _JS-EXHAUSTED ! R@ _JS-COLLECT THEN
    DUP JS-E-THROWN = IF DROP R@ _JS-EXCEPTION @ ELSE R@ _JS-STANDARD-ERROR THEN
    0 R@ _JS-EXCEPTION ! R> _JS-PUSH ;
\ break and continue drop the try handlers and operand cells they leave,
\ counted at compile time (DATA, operand cells from bit 32), and return to the environment of their target's scope, or of
\ its nearest enclosing scope that has one.
: _JS-DO-BREAK  ( instruction ctx -- )
    >R DUP _JS-DATA @ DUP 32 RSHIFT CELLS NEGATE R@ _JS-STACK +!
    0xFFFFFFFF AND BEGIN DUP WHILE R@ _JS-POP-HANDLER 1- REPEAT DROP
    DUP _JS-B @ R@ _JS-PC ! _JS-C @ BEGIN DUP _JS-DATA @ 8 AND WHILE _JS-A @ REPEAT
    R@ _JS-ENV @ BEGIN 2DUP _JS-D @ <> WHILE DUP 0= IF JS-E-INTERNAL THROW THEN _JS-A @ REPEAT
    NIP R> _JS-ENV ! ;

\ Each opcode indexes the word that runs its instruction.
176 CONSTANT _JS-OPCODES
CREATE _JS-OPS ( holds: xt( instruction ctx -- ) )  _JS-OPCODES CELLS ALLOT
_JS-OPS _JS-OPCODES CELLS 0 FILL
: _JS-OP!  ( xt opcode -- )  CELLS _JS-OPS + ! ;
: _JS-DISPATCH  ( instruction ctx -- )
    OVER _JS-KIND @ DUP _JS-OPCODES U< 0= IF JS-E-INTERNAL THROW THEN
    CELLS _JS-OPS + @ ?DUP 0= IF JS-E-INTERNAL THROW THEN EXECUTE ;

: _JX-BINARY  ( instruction ctx -- )  SWAP _JS-KIND @ SWAP _JS-BINARY ;
: _JX-NOP  ( instruction ctx -- )  2DROP ;
: _JX-LITERAL  ( instruction ctx -- )  SWAP _JS-B @ SWAP _JS-PUSH ;
: _JX-READ  ( instruction ctx -- )  SWAP _JS-B @ SWAP _JS-PUSH-NAME-REF ;
: _JX-READ-VALUE  ( instruction ctx -- )
    >R _JS-B @ DUP R@ _JS-LOOK SWAP R@ _JS-NAME-FIND IF R> _JS-GETTER ELSE R> _JS-PUSH THEN ;
: _JX-GETPROP-VALUE  ( instruction ctx -- )
    >R _JS-B @ R@ _JS-POP-VALUE R> _JS-READ-PROPERTY ;
: _JX-VALUE  ( instruction ctx -- )
    NIP >R R@ _JS-POP DUP _JS-REF? IF R@ _JS-POP SWAP R> _JS-READ-REF EXIT THEN R> _JS-PUSH ;
: _JX-INIT  ( instruction ctx -- )  SWAP _JS-B @ SWAP _JS-INITIALIZE ;
\ A resolved name finds its binding HOPS environments out, in SLOT.
: _JS-SLOT-BINDING  ( slotref ctx -- binding )
    _JS-ENV @ OVER 32 RSHIFT 0 ?DO _JS-A @ LOOP SWAP 0xFFFFFFFF AND CELLS + _JS-HEADER + @ ;
: _JX-READ-SLOT  ( instruction ctx -- )
    >R DUP _JS-AUX @ R@ _JS-SLOT-BINDING R@ _JS-PUSH _JS-B @ 1+ R> _JS-PUSH ;
: _JX-READ-SLOT-VALUE  ( instruction ctx -- )
    >R _JS-AUX @ R@ _JS-SLOT-BINDING DUP _JS-DATA @ 2 AND 0= IF JS-E-REFERENCE THROW THEN
    _JS-C @ R> _JS-PUSH ;
: _JX-INIT-SLOT  ( instruction ctx -- )
    >R _JS-AUX @ R@ _JS-SLOT-BINDING R@ _JS-POP-VALUE SWAP
    DUP _JS-DATA @ 2 AND IF R> _JS-SET-BINDING EXIT THEN
    DUP _JS-DATA DUP @ 2 OR SWAP ! _JS-C ! R> DROP ;
\ A global name starts at the global environment. A binding that can never
\ move, a global let or const or a var or function declaration, is cached in
\ the instruction (C) after the first lookup.
: _JS-GLOBAL-LOOK  ( name ctx -- binding|0 )
    >R DUP R@ _JS-GLOBAL @ _JS-B @ _JS-FIND ?DUP IF NIP ELSE R@ _JS-GLOBAL-BINDING THEN R> DROP ;
: _JS-CACHE?  ( binding -- flag )  _JS-DATA @ DUP 288 AND 0<> SWAP _JS-ACCESSOR AND 0= AND ;
: _JS-CACHE-GLOBAL  ( instruction binding kind -- instruction binding )
    >R DUP IF DUP _JS-CACHE? IF 2DUP SWAP _JS-C ! OVER R@ SWAP _JS-KIND ! THEN THEN R> DROP ;
: _JX-READ-GLOBAL  ( instruction ctx -- )
    >R DUP _JS-B @ R@ _JS-GLOBAL-LOOK _JO-READ-CACHED _JS-CACHE-GLOBAL
    R@ _JS-PUSH _JS-B @ 1+ R> _JS-PUSH ;
: _JX-READ-GLOBAL-VALUE  ( instruction ctx -- )
    >R DUP _JS-B @ R@ _JS-GLOBAL-LOOK _JO-READ-CACHED-VALUE _JS-CACHE-GLOBAL
    SWAP _JS-B @ 1+ R> _JS-READ-REF ;
: _JX-READ-CACHED  ( instruction ctx -- )  >R DUP _JS-C @ R@ _JS-PUSH _JS-B @ 1+ R> _JS-PUSH ;
: _JX-READ-CACHED-VALUE  ( instruction ctx -- )
    >R _JS-C @ DUP _JS-DATA @ 2 AND 0= IF JS-E-REFERENCE THROW THEN _JS-C @ R> _JS-PUSH ;
: _JX-SET  ( instruction ctx -- )
    NIP >R R@ _JS-POP-VALUE R@ _JS-POP-REF ROT DUP R@ _JS-PUSH -ROT R> _JS-PUT-REF ;
\ A value below a reference: for-of's target takes its value this way.
: _JX-SET-UNDER  ( instruction ctx -- )  NIP >R R@ _JS-POP-REF R@ _JS-POP-VALUE -ROT R> _JS-PUT-REF ;
: _JX-INC  ( instruction ctx -- )  NIP 0 SWAP _JS-UPDATE ;
: _JX-POSTINC  ( instruction ctx -- )  NIP 1 SWAP _JS-UPDATE ;
: _JX-DEC  ( instruction ctx -- )  NIP 2 SWAP _JS-UPDATE ;
: _JX-POSTDEC  ( instruction ctx -- )  NIP 3 SWAP _JS-UPDATE ;
: _JX-BITNOT  ( instruction ctx -- )  NIP _JO-BITNOT SWAP _JS-UNARY-NUM ;
: _JX-VOID  ( instruction ctx -- )  NIP >R R@ _JS-POP-VALUE DROP 0 R> _JS-PUSH ;
: _JX-NIPREF  ( instruction ctx -- )
    NIP >R R@ _JS-POP R@ _JS-POP DROP R@ _JS-POP DROP R> _JS-PUSH ;
: _JS-NULLISH?  ( value -- flag )  DUP 0= SWAP _JS-V-NULL = OR ;
: _JX-NOTNULLKEEP  ( instruction ctx -- )
    >R R@ _JS-TOP _JS-NULLISH? IF DROP R@ _JS-POP DROP ELSE _JS-B @ R@ _JS-PC ! THEN R> DROP ;
\ An optional chain's test pops the value, or the call entry, it tests and
\ leaves the chain when that value is null or undefined.
: _JX-OPTIONAL  ( instruction ctx -- )
    >R R@ _JS-TOP _JS-NULLISH? IF DUP _JS-DATA @ BEGIN DUP WHILE R@ _JS-POP DROP 1- REPEAT DROP
        _JS-B @ R@ _JS-PC ! ELSE DROP THEN R> DROP ;
\ A for loop with lexical declarations gives each iteration a copy of its
\ bindings, so a closure keeps the values of the iteration that made it.
: _JX-COPY-ENV  ( instruction ctx -- )
    NIP >R R@ _JS-ENV @ DUP _JS-A @ OVER _JS-D @ R@ _JS-ENTER-SCOPE
    SWAP _JS-B @ _JS-FIRST BEGIN DUP WHILE
        DUP _JS-B @ OVER _JS-DATA @ 3 PICK _JS-B R@ _JS-ADD-ENTRY
        OVER _JS-C @ OVER _JS-C ! OVER _JS-AUX @ 2DUP SWAP _JS-AUX ! CELLS 3 PICK _JS-HEADER + + !
        _JS-A @ REPEAT 2DROP R> DROP ;

\ HasProperty through the prototype chain, counting the length of arrays and
\ strings, string indices and the realm's lazily made globals and methods.
: _JS-HAS-PROPERTY  ( key obj ctx -- flag )
    >R DUP R@ _JS-GOBJECT @ = IF OVER R@ _JS-GLOBAL-BINDING IF 2DROP R> DROP TRUE EXIT THEN THEN
    R> DROP _JS-CHAIN? ;
107 CONSTANT _JO-IN-KEYED
\ key in object: the right operand must be an object; then the key becomes
\ a property key, which may run its toString.
: _JX-IN  ( instruction ctx -- )
    NIP >R R@ _JS-POP-VALUE R@ _JS-POP-VALUE SWAP DUP _JS-OBJECT? 0= IF JS-E-TYPE THROW THEN
    R@ _JS-PUSH _JO-IN-KEYED R@ _JS-NEXT-OP DROP _JS-HINT-STRING R> _JS-PRIMITIVE ;
: _JX-IN-KEYED  ( instruction ctx -- )
    NIP >R R@ _JS-POP DUP _JS-TAG JS-SYMBOL <> IF R@ _JS-TO-STRING THEN
    R@ _JS-POP R@ _JS-HAS-PROPERTY R@ _JS-BOOL R> _JS-PUSH ;

\ delete removes an own configurable property and reports success; strict
\ code throws TypeError where it fails. A name can be deleted only as a
\ configurable property of the global object.
: _JS-REINDEX  ( index -- )
    DUP _JS-AUX @ 1+ CELLS OVER _JS-HEADER + SWAP 0 FILL 0 OVER _JS-DATA ! _JS-INDEX-FILL ;
: _JS-UNLINK  ( binding head-addr -- )
    DUP @ _JS-INDEXED? IF @ DUP >R _JS-A ELSE 0 >R THEN
    BEGIN DUP @ WHILE
        2DUP @ = IF SWAP _JS-A @ SWAP ! R> ?DUP IF _JS-REINDEX THEN EXIT THEN
        @ _JS-A REPEAT 2DROP R> DROP ;
: _JS-DELETE-OWN  ( key object ctx -- flag )
    >R DUP R@ _JS-MAKE-MEMBERS 2DUP _JS-VIRTUAL ?DUP IF 3 > IF DUP R@ _JS-OWN-META ELSE 2DROP R> DROP FALSE EXIT THEN THEN
    TUCK _JS-OWN ?DUP 0= IF DROP R> DROP TRUE EXIT THEN
    DUP _JS-DATA @ _JS-NONCONFIG AND IF 2DROP R> DROP FALSE EXIT THEN
    SWAP _JS-D _JS-UNLINK R> DROP TRUE ;
: _JX-DELETE  ( instruction ctx -- )
    NIP >R R@ _JS-POP DUP _JS-REF? 0= IF DROP _JS-V-TRUE R> _JS-PUSH EXIT THEN
    R@ _JS-POP SWAP DUP 2 AND IF
        2 - SWAP R@ _JS-TO-OBJECT R@ _JS-DELETE-OWN
        DUP 0= R@ _JS-STRICT @ AND IF JS-E-TYPE THROW THEN
    ELSE 1- OVER 0= IF 2DROP TRUE ELSE
        R@ _JS-GOBJECT @ _JS-OWN OVER = IF DUP _JS-B @ R@ _JS-GOBJECT @ R@ _JS-DELETE-OWN NIP
        ELSE DROP FALSE THEN THEN THEN
    R@ _JS-BOOL R> _JS-PUSH ;
: _JX-DUP  ( instruction ctx -- )
    NIP >R R@ _JS-TOP DUP _JS-REF? IF R@ _JS-STACK @ 2 CELLS - @ R@ _JS-PUSH THEN R> _JS-PUSH ;
: _JX-DROP  ( instruction ctx -- )  NIP _JS-POP-VALUE DROP ;
: _JX-NOT  ( instruction ctx -- )
    NIP >R R@ _JS-POP-VALUE _JS-TRUTH 0= R@ _JS-BOOL R> _JS-PUSH ;
: _JX-POS  ( instruction ctx -- )  NIP _JO-POS SWAP _JS-UNARY-NUM ;
: _JX-NEG  ( instruction ctx -- )  NIP _JO-NEG SWAP _JS-UNARY-NUM ;
: _JX-TYPEOF  ( instruction ctx -- )  NIP _JS-TYPEOF ;
: _JX-FUNCTION  ( instruction ctx -- )  >R _JS-B @ R@ _JS-CLOSURE R> _JS-PUSH ;
: _JX-PRECALL  ( instruction ctx -- )  NIP _JS-PRECALL ;
: _JX-GOT-CALLEE  ( instruction ctx -- )  >R _JS-B @ R@ _JS-POP R> _JS-PUSH-CALLEE ;
: _JX-CALL  ( instruction ctx -- )  >R _JS-DATA @ FALSE R@ _JS-INVOKE R> _JS-SAFEPOINT ;
\ A spread call's arguments: the elements of the list it built, pushed.
: _JS-PUSH-LIST  ( list ctx -- n )
    OVER _JS-DATA @ DUP >R 0 ?DO I S>F64 OVER _JS-NUM-TEXT 2 PICK 2 PICK _JS-PROP@ OVER _JS-PUSH LOOP 2DROP R> ;
: _JX-LIST-OF  ( instruction ctx -- )
    >R _JS-DATA @ JS-ARRAY R@ _JS-NODE TUCK R@ _JS-TAKE-ELEMENTS R> _JS-PUSH ;
: _JX-CALL-LIST  ( instruction ctx -- )  NIP >R R@ _JS-POP R@ _JS-PUSH-LIST FALSE R@ _JS-INVOKE R> _JS-SAFEPOINT ;
: _JX-NEW-LIST  ( instruction ctx -- )  NIP >R R@ _JS-POP R@ _JS-PUSH-LIST TRUE R@ _JS-INVOKE R> _JS-SAFEPOINT ;
: _JX-NEW  ( instruction ctx -- )  >R _JS-DATA @ TRUE R@ _JS-INVOKE R> _JS-SAFEPOINT ;
: _JX-RETURN  ( instruction ctx -- )  NIP _JS-RETURN-FROM ;
: _JS-COMPLETION  ( ctx -- addr )
    DUP _JS-TOP-FRAME ?DUP IF NIP 4 CELLS + ELSE _JS-RESULT THEN ;
: _JX-COMPLETE  ( instruction ctx -- )  NIP >R R@ _JS-POP-VALUE R> _JS-COMPLETION ! ;
: _JX-EVAL-END  ( instruction ctx -- )
    NIP >R R@ _JS-TOP-FRAME 4 CELLS + DUP @ 0 ROT ! R@ _JS-PUSH R> _JS-RETURN-FROM ;
: _JX-OBJECT  ( instruction ctx -- )  NIP >R JS-OBJECT R@ _JS-PLAIN R> _JS-PUSH ;
: _JX-ARRAY  ( instruction ctx -- )  NIP >R JS-ARRAY R@ _JS-PLAIN R> _JS-PUSH ;
: _JX-GETPROP  ( instruction ctx -- )
    >R _JS-B @ R@ _JS-POP-VALUE SWAP R> _JS-PUSH-PROP-REF ;
: _JX-KEY  ( instruction ctx -- )  NIP _JS-PROPERTY-KEY ;
: _JX-PROPERTY  ( instruction ctx -- )
    NIP >R R@ _JS-POP R@ _JS-POP-VALUE SWAP R> _JS-PUSH-PROP-REF ;
\ SetFunctionName from a property key after a prefix such as "get ": a
\ symbol gives its description in brackets, or nothing without one.
: _JS-KEY-NAMES  ( fn key addr len ctx -- )
    >R R@ _JS-COPY-NAME SWAP DUP _JS-TAG JS-SYMBOL = IF _JS-A @ ?DUP IF
            S" [" R@ _JS-COPY-NAME SWAP R@ _JS-STRING+ S" ]" R@ _JS-COPY-NAME R@ _JS-STRING+
        ELSE R@ _JS-EMPTY-STRING THEN THEN
    R@ _JS-STRING+ SWAP R@ _JS-NAME-KEY SWAP _JS-OWN ?DUP IF _JS-C ! ELSE DROP THEN R> DROP ;
: _JX-DEFINE-KEY  ( instruction ctx -- )
    >R _JS-DATA @ R@ _JS-POP-VALUE R@ _JS-POP ROT IF 2DUP 0 0 R@ _JS-KEY-NAMES THEN
    R@ _JS-TOP R> _JS-LITERAL-PROP! ;
\ __proto__: value in a literal takes an object or null as the prototype.
: _JX-SET-PROTO  ( instruction ctx -- )
    NIP >R R@ _JS-POP-VALUE DUP _JS-OBJECT? IF R@ _JS-TOP _JS-E ! ELSE
        _JS-V-NULL = IF 0 R@ _JS-TOP _JS-E ! THEN THEN R> DROP ;
\ An object literal's get or set installs one half of an accessor property and
\ keeps the other half that the same key already has.
: _JS-LITERAL-ACCESSOR!  ( function key object setter? ctx -- )
    >R -ROT 2DUP _JS-OWN ?DUP IF NIP NIP ELSE R@ _JS-NEW-PROP THEN
    DUP _JS-DATA @ _JS-ACCESSOR AND 0= IF 0 OVER _JS-D ! 0 OVER _JS-E ! 0 OVER _JS-C ! THEN
    _JS-ACCESSOR 2 OR OVER _JS-DATA ! R> DROP
    SWAP IF _JS-E ELSE _JS-D THEN ! ;
: _JX-DEFINE-ACCESSOR  ( instruction ctx -- )
    >R R@ _JS-POP OVER _JS-B @ ?DUP 0= IF R@ _JS-POP 2DUP 4 PICK _JS-DATA @ IF S" set " ELSE S" get " THEN
        R@ _JS-KEY-NAMES THEN
    ROT _JS-DATA @ R@ _JS-TOP SWAP R> _JS-LITERAL-ACCESSOR! ;
: _JX-DEFINE  ( instruction ctx -- )
    >R _JS-B @ R@ _JS-POP-VALUE SWAP R@ _JS-TOP R> _JS-LITERAL-PROP! ;
: _JX-APPEND  ( instruction ctx -- )  NIP >R R@ _JS-POP-VALUE R> _JS-ADD-ELEMENT ;
: _JX-HOLE  ( instruction ctx -- )  NIP 1 SWAP _JS-TOP _JS-DATA +! ;
: _JX-TRUE  ( instruction ctx -- )  NIP _JS-V-TRUE SWAP _JS-PUSH ;
: _JX-FALSE  ( instruction ctx -- )  NIP _JS-V-FALSE SWAP _JS-PUSH ;
: _JX-NULL  ( instruction ctx -- )  NIP _JS-V-NULL SWAP _JS-PUSH ;
: _JX-THIS  ( instruction ctx -- )  NIP >R R@ _JS-THIS-VALUE R> _JS-PUSH ;
: _JX-JUMP  ( instruction ctx -- )  >R _JS-B @ R@ _JS-PC ! R> _JS-SAFEPOINT ;
: _JX-FALSEJUMP  ( instruction ctx -- )
    >R R@ _JS-POP-VALUE _JS-TRUTH IF DROP ELSE _JS-B @ R@ _JS-PC ! THEN R> DROP ;
: _JX-TRUEKEEP  ( instruction ctx -- )
    >R R@ _JS-TOP _JS-TRUTH IF _JS-B @ R@ _JS-PC ! ELSE DROP R@ _JS-POP DROP THEN R> DROP ;
: _JX-FALSEKEEP  ( instruction ctx -- )
    >R R@ _JS-TOP _JS-TRUTH IF DROP R@ _JS-POP DROP ELSE _JS-B @ R@ _JS-PC ! THEN R> DROP ;
: _JX-ENTER  ( instruction ctx -- )
    >R _JS-B @ R@ _JS-ENV @ OVER R@ _JS-ENTER-SCOPE DROP R> _JS-INSTANTIATE ;
\ A function body after parameters with defaults has an environment of its
\ own that takes the var declarations made in it (AUX 1).
: _JX-ENTER-VAR  ( instruction ctx -- )
    >R _JS-B @ R@ _JS-ENV @ OVER R@ _JS-ENTER-SCOPE 1 SWAP _JS-AUX ! R> _JS-INSTANTIATE ;
\ A parameter's argument, read from its binding before the binding is
\ initialized; a default replaces undefined only.
: _JX-RAW  ( instruction ctx -- )
    NIP >R R@ _JS-POP-REF DROP DUP 0= IF JS-E-INTERNAL THROW THEN _JS-C @ R> _JS-PUSH ;
: _JX-DEFINED-KEEP  ( instruction ctx -- )
    >R R@ _JS-TOP IF _JS-B @ R@ _JS-PC ! ELSE DROP R@ _JS-POP DROP THEN R> DROP ;
: _JX-LEAVE  ( instruction ctx -- )  NIP _JS-ENV DUP @ _JS-A @ SWAP ! ;
: _JX-BREAK  ( instruction ctx -- )  _JS-DO-BREAK ;
: _JX-TRY  ( instruction ctx -- )  SWAP _JS-B @ SWAP _JS-TRY-HANDLER ;
: _JX-ENDTRY  ( instruction ctx -- )  NIP _JS-POP-HANDLER ;
: _JX-THROW  ( instruction ctx -- )
    NIP DUP _JS-POP-VALUE SWAP _JS-EXCEPTION ! JS-E-THROWN THROW ;
\ A hop to a finally block crosses as a break with the value on top of the
\ operand stack, then pushes the value and its continuation.
: _JX-TO-FINALLY  ( instruction ctx -- )
    >R R@ _JS-POP OVER R@ _JS-DO-BREAK R@ _JS-PUSH _JS-D @ R> _JS-PUSH ;
\ A finally block in Script or eval code (DATA 1) sets the completion value
\ aside above its continuation and restores it at the end; elsewhere that
\ cell is undefined. The end then performs the continuation, if any.
: _JX-FINALLY  ( instruction ctx -- )
    >R _JS-DATA @ IF R@ _JS-COMPLETION DUP @ 0 ROT ! ELSE 0 THEN R> _JS-PUSH ;
: _JX-ENDFINALLY  ( instruction ctx -- )
    >R R@ _JS-POP SWAP _JS-DATA @ IF R@ _JS-COMPLETION ! ELSE DROP THEN
    R@ _JS-POP ?DUP IF R> _JS-DISPATCH EXIT THEN R> _JS-POP DROP ;
: _JX-PRIMITIVE  ( instruction ctx -- )
    >R DUP _JS-B @ SWAP _JS-DATA @ R> _JS-PRIMITIVE ;
: _JX-ORDINARY  ( instruction ctx -- )
    >R DUP _JS-B @ SWAP _JS-DATA @ R> _JS-ORDINARY-PRIMITIVE ;
: _JX-GOT-EXOTIC  ( instruction ctx -- )
    >R DUP _JS-B @ SWAP _JS-DATA @ R@ _JS-POP R> _JS-EXOTIC ;
: _JX-GOT-METHOD  ( instruction ctx -- )  >R _JS-B @ R@ _JS-POP R> _JS-GOT-METHOD ;
: _JX-UPDATE-NUMERIC  ( instruction ctx -- )  _JS-UPDATE-NUMERIC ;
: _JX-UPDATED  ( instruction ctx -- )  SWAP _JS-B @ SWAP _JS-UPDATED ;
: _JX-SECOND-METHOD  ( instruction ctx -- )  _JS-SECOND-METHOD ;
: _JX-PRIMITIVE-DONE  ( instruction ctx -- )
    NIP _JS-TOP _JS-OBJECT? IF JS-E-TYPE THROW THEN ;
: _JX-LEFT-NUMERIC  ( instruction ctx -- )
    NIP >R R@ _JS-TOP _JS-TAG JS-BIGINT <> IF
        R@ _JS-POP R@ _JS-AS-NUM R@ _JS-NUM R@ _JS-PUSH THEN R> DROP ;
: _JX-CONVERTED-ARG  ( instruction ctx -- )
    >R DUP _JS-B @ R@ _JS-POP ROT _JS-DATA @ R@ SWAP EXECUTE R> _JS-PUSH ;
: _JX-CONVERTED-BINARY  ( instruction ctx -- )
    >R _JS-DATA @ R@ _JS-POP R@ _JS-POP SWAP ROT R> _JS-BINARY-VALUES ;

: _JS-BINARY-OPS  ( -- )
    _JO-GE 1+ _JO-ADD DO ['] _JX-BINARY I _JS-OP! LOOP ['] _JX-BINARY _JO-INSTANCEOF _JS-OP!
    _JO-BITXOR 1+ _JO-MOD DO ['] _JX-BINARY I _JS-OP! LOOP ;
_JS-BINARY-OPS
' _JX-NOP _JO-NOP _JS-OP!                   ' _JX-LITERAL _JO-LITERAL _JS-OP!
' _JX-READ _JO-READ _JS-OP!                 ' _JX-READ-VALUE _JO-READ-VALUE _JS-OP!
' _JX-GETPROP-VALUE _JO-GETPROP-VALUE _JS-OP!
' _JX-VALUE _JO-VALUE _JS-OP!               ' _JX-INIT _JO-INIT _JS-OP!
' _JX-SET _JO-SET _JS-OP!                   ' _JX-INC _JO-INC _JS-OP!
' _JX-SET-UNDER _JO-SET-UNDER _JS-OP!
' _JX-LIST-OF _JO-LIST-OF _JS-OP!       ' _JX-CALL-LIST _JO-CALL-LIST _JS-OP!
' _JX-NEW-LIST _JO-NEW-LIST _JS-OP!
' _JX-POSTINC _JO-POSTINC _JS-OP!           ' _JX-DUP _JO-DUP _JS-OP!
' _JX-DROP _JO-DROP _JS-OP!                 ' _JX-NOT _JO-NOT _JS-OP!
' _JX-POS _JO-POS _JS-OP!                   ' _JX-NEG _JO-NEG _JS-OP!
' _JX-TYPEOF _JO-TYPEOF _JS-OP!             ' _JX-FUNCTION _JO-FUNCTION _JS-OP!
' _JX-PRECALL _JO-PRECALL _JS-OP!           ' _JX-GOT-CALLEE _JO-GOT-CALLEE _JS-OP!
' _JX-CALL _JO-CALL _JS-OP!                 ' _JX-NEW _JO-NEW _JS-OP!
' _JX-RETURN _JO-RETURN _JS-OP!             ' _JX-COMPLETE _JO-COMPLETE _JS-OP!
' _JX-EVAL-END _JO-EVAL-END _JS-OP!         ' _JX-OBJECT _JO-OBJECT _JS-OP!
' _JX-ARRAY _JO-ARRAY _JS-OP!               ' _JX-GETPROP _JO-GETPROP _JS-OP!
' _JX-KEY _JO-KEY _JS-OP!                   ' _JX-PROPERTY _JO-PROPERTY _JS-OP!
' _JX-DEFINE-KEY _JO-DEFINE-KEY _JS-OP!     ' _JX-DEFINE _JO-DEFINE _JS-OP!
' _JX-APPEND _JO-APPEND _JS-OP!             ' _JX-HOLE _JO-HOLE _JS-OP!
' _JX-TRUE _JO-TRUE _JS-OP!                 ' _JX-FALSE _JO-FALSE _JS-OP!
' _JX-NULL _JO-NULL _JS-OP!                 ' _JX-THIS _JO-THIS _JS-OP!
' _JX-JUMP _JO-JUMP _JS-OP!                 ' _JX-FALSEJUMP _JO-FALSEJUMP _JS-OP!
' _JX-TRUEKEEP _JO-TRUEKEEP _JS-OP!         ' _JX-FALSEKEEP _JO-FALSEKEEP _JS-OP!
' _JX-ENTER _JO-ENTER _JS-OP!               ' _JX-LEAVE _JO-LEAVE _JS-OP!
' _JX-BREAK _JO-BREAK _JS-OP!               ' _JX-TRY _JO-TRY _JS-OP!
' _JX-ENDTRY _JO-ENDTRY _JS-OP!             ' _JX-THROW _JO-THROW _JS-OP!
' _JX-TO-FINALLY _JO-TO-FINALLY _JS-OP!     ' _JX-FINALLY _JO-FINALLY _JS-OP!
' _JX-ENDFINALLY _JO-ENDFINALLY _JS-OP!
' _JX-RAW _JO-RAW _JS-OP!                   ' _JX-DEFINED-KEEP _JO-DEFINED-KEEP _JS-OP!
' _JX-SET-PROTO _JO-SET-PROTO _JS-OP!
' _JX-ENTER-VAR _JO-ENTER-VAR _JS-OP!
' _JX-PRIMITIVE _JO-PRIMITIVE _JS-OP!       ' _JX-ORDINARY _JO-ORDINARY _JS-OP!
' _JX-GOT-EXOTIC _JO-GOT-EXOTIC _JS-OP!     ' _JX-GOT-METHOD _JO-GOT-METHOD _JS-OP!
' _JX-UPDATE-NUMERIC _JO-UPDATE-NUMERIC _JS-OP!
' _JX-UPDATED _JO-UPDATED _JS-OP!           ' _JX-SECOND-METHOD _JO-SECOND-METHOD _JS-OP!
' _JX-PRIMITIVE-DONE _JO-PRIMITIVE-DONE _JS-OP!
' _JX-LEFT-NUMERIC _JO-LEFT-NUMERIC _JS-OP!
' _JX-CONVERTED-ARG _JO-CONVERTED-ARG _JS-OP!
' _JX-LENGTH-UINT32 _JO-LENGTH-UINT32 _JS-OP!   ' _JX-LENGTH-NUMBER _JO-LENGTH-NUMBER _JS-OP!
' _JX-CONVERTED-BINARY _JO-CONVERTED-BINARY _JS-OP!
' _JX-IN _JO-IN _JS-OP!                     ' _JX-IN-KEYED _JO-IN-KEYED _JS-OP!
' _JX-BITNOT _JO-BITNOT _JS-OP!             ' _JX-VOID _JO-VOID _JS-OP!
' _JX-DELETE _JO-DELETE _JS-OP!             ' _JX-DEC _JO-DEC _JS-OP!
' _JX-POSTDEC _JO-POSTDEC _JS-OP!           ' _JX-OPTIONAL _JO-OPTIONAL _JS-OP!
' _JX-NIPREF _JO-NIPREF _JS-OP!             ' _JX-NOTNULLKEEP _JO-NOTNULLKEEP _JS-OP!
' _JX-COPY-ENV _JO-COPY-ENV _JS-OP!       ' _JX-DEFINE-ACCESSOR _JO-DEFINE-ACCESSOR _JS-OP!
' _JX-READ-SLOT _JO-READ-SLOT _JS-OP!       ' _JX-READ-SLOT-VALUE _JO-READ-SLOT-VALUE _JS-OP!
' _JX-INIT-SLOT _JO-INIT-SLOT _JS-OP!       ' _JX-READ-GLOBAL _JO-READ-GLOBAL _JS-OP!
' _JX-READ-GLOBAL-VALUE _JO-READ-GLOBAL-VALUE _JS-OP!
' _JX-READ-CACHED _JO-READ-CACHED _JS-OP!   ' _JX-READ-CACHED-VALUE _JO-READ-CACHED-VALUE _JS-OP!

: _JS-EXECUTE  ( ctx -- )
    >R BEGIN R@ _JS-PC @ ?DUP WHILE DUP _JS-A @ R@ _JS-PC ! R@ _JS-DISPATCH REPEAT R> DROP ;
: _JS-RUN  ( ctx -- )
    >R R@ _JS-PROGRAM @ R@ _JS-PC !
    BEGIN R@ ['] _JS-EXECUTE CATCH ?DUP WHILE NIP
        DUP _JS-E-EXHAUSTED = OVER JS-E-MEMORY = R@ _JS-CALLING @ AND OR IF
            DROP JS-E-RANGE TRUE R@ _JS-EXHAUSTED ! THEN
        0 R@ _JS-CALLING !
        DUP JS-E-THROWN = OVER JS-E-TYPE = OR OVER JS-E-REFERENCE = OR OVER JS-E-RANGE = OR OVER JS-E-SYNTAX = OR
        R@ _JS-TOP-HANDLER 0<> AND 0= IF THROW THEN R@ _JS-CATCH-ERROR
    REPEAT R> DROP ;

1 CONSTANT JS-PARSE
2 CONSTANT JS-RUNTIME
\ The compiler's registers and the operand, frame and handler entries last
\ one evaluation.
: _JS-CLEAR-WORK  ( ctx -- )
    DUP _JS-RELEASE-NAMES
    DUP _JS-CURSOR 9 CELLS 0 FILL DUP _JS-SCOPE 6 CELLS 0 FILL DUP _JS-UNARY-END 6 CELLS 0 FILL
    DUP _JS-STACK OVER _JS-RESET-ARRAY DUP _JS-FRAMES OVER _JS-RESET-ARRAY
    DUP _JS-HANDLERS SWAP _JS-RESET-ARRAY ;
\ Compiling a script prepares its global declarations without publishing
\ any, so a compilation that runs out of memory starts once more from the
\ same source after the context collects. The program then runs with the
\ stacks as roots for a collection outside the safe points.
: _JS-PREPARE  ( ctx -- updates )
    >R R@ _JS-LEX R@ _JS-COMPILE R@ _JS-DECLS @ R@ _JS-RESOLVE-GLOBAL
    R@ _JS-DECLS @ R@ _JS-CHECK-GLOBALS R@ _JS-GLOBAL @ R@ _JS-ENV !
    R@ _JS-DECLS @ R> _JS-PREPARE-GLOBALS ;
: _JS-EVALUATE  ( ctx -- )
    >R JS-PARSE R@ _JS-PHASE ! R@ _JS-END @ R@ _JS-CURSOR @
    R@ ['] _JS-PREPARE CATCH ?DUP IF NIP DUP JS-E-MEMORY <> IF THROW THEN DROP
        R@ _JS-END-COMPILE R@ _JS-CLEAR-WORK R@ _JS-COLLECT
        R@ _JS-CURSOR ! R@ _JS-END ! R@ _JS-PREPARE
    ELSE NIP NIP THEN
    R@ _JS-PUBLISH-GLOBALS R@ _JS-END-COMPILE JS-RUNTIME R@ _JS-PHASE !
    RP@ R@ _JS-STACK-ROOTS ! R@ _JS-RUN 0 R> _JS-PHASE ! ;
: JS-VALUE  ( value -- payload tag )
    DUP _JS-TAG CASE
        JS-NUMBER OF _JS-UNBOX JS-NUMBER ENDOF
        JS-BOOLEAN OF _JS-TRUTH 1 AND JS-BOOLEAN ENDOF
        JS-NULL OF DROP 0 JS-NULL ENDOF
        DUP
    ENDCASE ;
: JS-STRING-DATA  ( string -- addr units )  _JS-TEXT 2/ ;
: JS>STRING  ( value ctx -- string )  _JS-TO-STRING ;
: JS-EXCEPTION  ( ctx -- payload tag )  _JS-EXCEPTION @ JS-VALUE ;
: _JS-BIND-HOST  ( xt addr len ctx -- )
    DUP >R _JS-COPY-NAME DUP R@ _JS-GLOBAL @ _JS-B @ _JS-FIND IF JS-E-TYPE THROW THEN
    DUP R@ _JS-GOBJECT @ _JS-OWN ?DUP IF _JS-DATA @ 4 AND IF JS-E-TYPE THROW THEN THEN
    JS-FUNCTION R@ _JS-PLAIN _JR-HOST OVER _JS-DATA ! ROT _JS-NUM-BIAS + OVER _JS-B !
    SWAP R@ _JS-GOBJECT @ R> _JS-PROP! ;
: JS-BIND-HOST  ( xt addr len ctx -- status )
    ['] _JS-BIND-HOST CATCH DUP IF >R 2DROP 2DROP R> THEN ;
: _JS-REMEMBER-ERROR  ( status ctx -- )
    DUP >R _JS-STANDARD-ERROR R> _JS-EXCEPTION ! ;
: _JS-EXPOSE-ERROR  ( status ctx -- status' )
    >R DUP _JS-E-EXHAUSTED = IF DROP JS-E-RANGE THEN
    DUP JS-E-SYNTAX JS-E-TYPE 1+ WITHIN OVER JS-E-RANGE = OR IF
        DUP R@ ['] _JS-REMEMBER-ERROR CATCH ?DUP IF >R 2DROP DROP R> THEN THEN R> DROP ;
\ An evaluation ends with a collection when its allocations since the last
\ one pass the threshold the safe points use, or when it ran out of memory.
: JS-EVAL  ( addr len ctx -- payload tag status )
    DUP _JS-ACTIVE @ IF 2DROP DROP 0 0 JS-E-ACTIVE EXIT THEN
    TRUE OVER _JS-ACTIVE !
    FPCSR@ >R >R 0 FPCSR! 0 R@ _JS-RESULT ! 0 R@ _JS-EXCEPTION ! 0 R@ _JS-PHASE !
    0 R@ _JS-EXHAUSTED !
    2DUP MSPAN-NONWRAPPING? IF
        OVER R@ _JS-CURSOR ! + R@ _JS-END !
        R@ ['] _JS-EVALUATE CATCH 0 R@ _JS-STACK-ROOTS ! DUP IF NIP 0 R@ _JS-RESULT !
            R@ _JS-EXHAUSTED @ IF 0 R@ _JS-EXHAUSTED ! R@ _JS-CLEAR-WORK R@ _JS-COLLECT THEN
            R@ _JS-EXPOSE-ERROR THEN
    ELSE 2DROP JS-E-MEMORY THEN
    R@ _JS-CLEAR-WORK R@ _JS-RELEASE-SCRATCH
    DUP JS-E-MEMORY = IF R@ _JS-COLLECT ELSE R@ _JS-SAFEPOINT THEN
    0 R@ _JS-ACTIVE ! R> _JS-RESULT @ R> FPCSR! JS-VALUE ROT ;

