\ Built-ins written in JavaScript. See docs/javascript/engine.md.
PROVIDED akashic-js-library
REQUIRE interpreter.f

\ Each intrinsic instruction pops its arguments in order onto the data stack.
: _JS-POP-ARGS  ( n ctx -- a1 .. an )
    _JS-STACK OVER CELLS NEGATE OVER +! @ SWAP 0 ?DO DUP I CELLS + @ SWAP LOOP DROP ;
\ A pure intrinsic ( a1 .. an ctx -- value ) leaves its result for the
\ instruction to push; an active one ( a1 .. an ctx -- ) pushes its own result
\ or queues the instructions that will.
: _JX-INTRINSIC  ( instruction ctx -- )
    OVER _JS-AUX @ >R >R _JS-DATA @ R> R>
    DUP _JS-IE-ARITY @ DUP 0< 0= SWAP 4 PICK <> AND IF JS-E-INTERNAL THROW THEN
    >R >R R@ _JS-POP-ARGS R> R@ _JS-IE-XT @ OVER >R EXECUTE
    R> R> _JS-IE-KIND @ _JS-IK-PURE = IF _JS-PUSH ELSE DROP THEN ;
\ @Call(f, this, args...) puts the receiver below the function, as a call
\ entry has them, and calls.
: _JS-SWAP-CALLEE  ( argc ctx -- )
    _JS-CALL-ENTRY DUP @ OVER 1 CELLS - DUP @ >R ! R> SWAP ! ;
: _JX-CALL-WITH  ( instruction ctx -- )
    >R _JS-DATA @ 2 - DUP R@ _JS-SWAP-CALLEE FALSE R@ _JS-INVOKE R> _JS-SAFEPOINT ;
\ @Construct(F, args...) gives the call entry a receiver cell and constructs.
: _JX-CONSTRUCT-WITH  ( instruction ctx -- )
    >R _JS-DATA @ 1- 0 R@ _JS-PUSH DUP R@ _JS-CALL-ENTRY
    DUP 1 CELLS - TUCK SWAP 3 PICK 1+ CELLS MOVE 0 SWAP !
    TRUE R@ _JS-INVOKE R> _JS-SAFEPOINT ;
\ @CallSpread(f, this, list) calls f with the elements of a library array.
: _JX-CALL-SPREAD  ( instruction ctx -- )
    NIP >R R@ _JS-POP R@ _JS-PUSH-LIST DUP R@ _JS-SWAP-CALLEE FALSE R@ _JS-INVOKE R> _JS-SAFEPOINT ;
\ A library helper is a hidden function each context makes once.
: _JS-LIBRARY-FN  ( entry ctx -- fn )
    >R DUP _JS-IE-ARITY @ R@ _JS-REALM-SLOT DUP @ ?DUP IF NIP NIP R> DROP EXIT THEN
    SWAP _JS-IE-XT @ JS-FUNCTION R@ _JS-PLAIN TUCK _JS-DATA ! TUCK SWAP ! R> DROP ;
: _JX-LIBFN  ( instruction ctx -- )  >R _JS-AUX @ R@ _JS-LIBRARY-FN R> _JS-PUSH ;
' _JX-INTRINSIC _JO-INTRINSIC _JS-OP!         ' _JX-CALL-WITH _JO-CALL-WITH _JS-OP!
' _JX-CONSTRUCT-WITH _JO-CONSTRUCT-WITH _JS-OP!
' _JX-CALL-SPREAD _JO-CALL-SPREAD _JS-OP!     ' _JX-LIBFN _JO-LIBFN _JS-OP!

\ Library source names no global except undefined, NaN and Infinity, which no
\ script can change.
: _JS-LIBRARY-GLOBALS  ( -- addr len )  S" undefined NaN Infinity" ;
: _JS-RESOLVE-LIBRARY  ( scope ctx -- )
    OVER _JS-AUX @ BEGIN ?DUP WHILE
        DUP _JS-B @ _JS-B @ _JS-LIBRARY-GLOBALS _JS-LISTED? 0= IF JS-E-INTERNAL THROW THEN
        _JS-A @ REPEAT
    _JS-RESOLVE-GLOBAL ;
\ A library function's source is a parenthesized function expression in ASCII,
\ compiled as strict code with the caller's compiler registers kept aside.
: _JS-COMPILE-LIBRARY  ( addr len ctx -- script )
    >R R@ _JS-CURSOR 7 CELLS 0 FILL R@ _JS-SCOPE 5 CELLS 0 FILL 1 R@ _JS-STRICT !
    OVER + R@ _JS-END ! R@ _JS-CURSOR !
    TRUE R@ _JS-LIBRARY ! R@ _JS-LEX R@ _JS-COMPILE R@ _JS-DECLS @ R@ _JS-RESOLVE-LIBRARY
    R> _JS-PROGRAM @ ;
: _JS-LIB-CODE  ( addr len ctx -- code )
    DUP >R 12 CELLS _JS-LINK R@ _JS-ALLOC _JS-HEADER +
    R@ _JS-CURSOR OVER 7 CELLS CMOVE R@ _JS-SCOPE OVER 7 CELLS + 5 CELLS CMOVE
    >R ['] _JS-COMPILE-LIBRARY CATCH R> R>
    0 OVER _JS-LIBRARY ! DUP _JS-END-COMPILE
    2DUP _JS-CURSOR 7 CELLS CMOVE _JS-SCOPE SWAP 7 CELLS + SWAP 5 CELLS CMOVE THROW
    BEGIN DUP _JS-KIND @ _JO-FUNCTION <> WHILE _JS-A @ DUP 0= IF JS-E-INTERNAL THROW THEN REPEAT
    _JS-B @ ;
\ The first call compiles the function's source, so a context compiles only
\ the library functions it calls. The closure sees only the global scope.
: _JS-LIB-COMPILE  ( fn ctx -- )
    >R DUP _JS-DATA @ _JS-REC-SOURCE DUP @ SWAP CELL+ @ R@ _JS-LIB-CODE
    OVER _JS-A ! R> _JS-GLOBAL @ SWAP _JS-C ! ;
: _JS-LIB-INVOKE  ( argc construct? fn this ctx -- )
    >R OVER _JS-A @ 0= IF OVER R@ _JS-LIB-COMPILE THEN R> _JS-INVOKE-GUEST ;
\ A library record keeps its source after its name, appended line by line.
: _JS-LIBRARY:  ( flags length "record" "name" -- )
    SWAP _JS-NF-LIBRARY OR SWAP _JS-NATIVE: ['] _JS-LIB-INVOKE _JS-LAST-RECORD @ ! ;
\ A library record whose name, such as get [Symbol.species], is a string.
: _JS-NAMED-LIBRARY:  ( addr len flags length "record" -- )
    CREATE HERE _JS-LAST-RECORD ! ['] _JS-LIB-INVOKE , SWAP _JS-NF-LIBRARY OR , , 0 , 0 ,
    DUP C, HERE SWAP DUP ALLOT CMOVE ;
: JS+  ( addr len -- )
    _JS-LAST-RECORD @ _JS-REC-SOURCE DUP @ 0= IF HERE OVER ! THEN CELL+ >R
    TUCK HERE SWAP CMOVE DUP ALLOT 10 C, 1+ R> +! ;
\ A library helper: a record and a realm slot for its function.
: _JS-HELPER:  ( length "record" "name" -- )
    0 SWAP _JS-LIBRARY: _JS-LAST-RECORD @
    HERE _JS-INTRINSICS @ , _JS-INTRINSICS ! _JS-IK-LIBFN , DUP , _JS-SLOT-COUNT @ ,
    1 _JS-SLOT-COUNT +! _JS-REC-NAME DUP C, HERE SWAP DUP ALLOT CMOVE ;

\ Conversions that may run guest code finish through _JS-CONVERT-ARG.
: _JS-KEEP-STRING  ( receiver primitive ctx -- string )  ROT DROP _JS-TO-STRING ;
: _JS-KEEP-KEY  ( receiver primitive ctx -- key )
    ROT DROP OVER _JS-TAG JS-SYMBOL = IF DROP ELSE _JS-TO-STRING THEN ;
: _JI-TO-STRING  ( value ctx -- )
    >R 0 SWAP _JS-HINT-STRING ['] _JS-KEEP-STRING R> _JS-CONVERT-ARG ;
: _JI-TO-KEY  ( value ctx -- )
    >R 0 SWAP _JS-HINT-STRING ['] _JS-KEEP-KEY R> _JS-CONVERT-ARG ;
: _JI-TO-OBJECT  ( value ctx -- object )  _JS-TO-OBJECT ;
: _JI-CALLABLE  ( value ctx -- flag )  >R _JS-TAG JS-FUNCTION = R> _JS-BOOL ;
: _JI-CONSTRUCTOR  ( value ctx -- flag )
    >R DUP _JS-TAG JS-FUNCTION = IF _JS-CONSTRUCTOR? ELSE DROP FALSE THEN R> _JS-BOOL ;
: _JI-TYPE-ERROR  ( ctx -- error )  JS-E-TYPE SWAP _JS-STANDARD-ERROR ;
: _JI-RANGE-ERROR  ( ctx -- error )  JS-E-RANGE SWAP _JS-STANDARD-ERROR ;
\ ToIntegerOrInfinity and ToLength of a number: NaN is zero, the integer part
\ is kept, and a length is clamped to [0, 2^53 - 1].
: _JS-INTEGER  ( bits -- bits' )
    DUP _JS-NAN? IF DROP 0 EXIT THEN DUP 0x7FFFFFFFFFFFFFFF AND 0x7FF0000000000000 = IF EXIT THEN
    F64TRUNC DUP 2* 0= IF DROP 0 THEN ;
: _JI-INTEGER  ( number ctx -- number )  >R R@ _JS-AS-NUM _JS-INTEGER R> _JS-NUM ;
: _JI-LENGTH  ( number ctx -- number )
    >R R@ _JS-AS-NUM _JS-INTEGER DUP 0 F64< IF DROP 0 THEN
    DUP 0x433FFFFFFFFFFFFF F64< 0= IF DROP 0x433FFFFFFFFFFFFF THEN R> _JS-NUM ;
' _JI-TO-STRING 1 _JS-IK-ACTIVE _JS-INTRINSIC: ToString
\ A template substitution's value becomes a string as ToString makes it.
: _JX-TO-STRING  ( instruction ctx -- )  NIP >R R@ _JS-POP-VALUE R> _JI-TO-STRING ;
' _JX-TO-STRING _JO-TO-STRING _JS-OP!
' _JI-TO-KEY 1 _JS-IK-ACTIVE _JS-INTRINSIC: ToPropertyKey
' _JI-TO-OBJECT 1 _JS-IK-PURE _JS-INTRINSIC: ToObject
' _JI-CALLABLE 1 _JS-IK-PURE _JS-INTRINSIC: IsCallable
' _JI-CONSTRUCTOR 1 _JS-IK-PURE _JS-INTRINSIC: IsConstructor
' _JI-TYPE-ERROR 0 _JS-IK-PURE _JS-INTRINSIC: TypeError
' _JI-RANGE-ERROR 0 _JS-IK-PURE _JS-INTRINSIC: RangeError
' _JI-INTEGER 1 _JS-IK-PURE _JS-INTRINSIC: ToInteger
' _JI-LENGTH 1 _JS-IK-PURE _JS-INTRINSIC: ToLength
0 -1 _JS-IK-CALL _JS-INTRINSIC: Call
0 -1 _JS-IK-CONSTRUCT _JS-INTRINSIC: Construct
0 3 _JS-IK-SPREAD _JS-INTRINSIC: CallSpread
