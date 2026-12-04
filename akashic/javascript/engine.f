\ Embeddable JavaScript for Akashic. See docs/javascript/engine.md.
PROVIDED akashic-js-engine
REQUIRE compiler.f

: _JS-BUILTIN  ( value addr len ctx -- )
    DUP >R _JS-COPY-NAME 7 R@ _JS-GLOBAL @ _JS-B R> _JS-ADD-BINDING _JS-C ! ;

: _JS-OPEN-GLOBAL  ( ctx -- )
    >R _JS-ENVIRONMENT R@ _JS-NODE R@ _JS-GLOBAL !
    0 S" undefined" R@ _JS-BUILTIN
    0x7FF8000000000000 R@ _JS-NUM S" NaN" R@ _JS-BUILTIN
    0x7FF0000000000000 R@ _JS-NUM S" Infinity" R> _JS-BUILTIN ;

: JS-OPEN  ( -- ctx status )
    _JS-CTX-SIZE ALLOCATE IF DROP 0 JS-E-MEMORY EXIT THEN
    DUP _JS-CTX-SIZE 0 FILL DUP >R _JS-WS
    DUP NWS-SIZE + 63 + -64 AND NDEC-WS-BYTES ROT NWS-INIT IF
        R> FREE 0 JS-E-MEMORY EXIT THEN
    R@ ['] _JS-OPEN-GLOBAL CATCH ?DUP IF NIP R> JS-CLOSE 0 SWAP EXIT THEN
    R> JS-OK ;

: _JS-PUSH  ( value ctx -- )
    DUP >R _JS-LINK SWAP _JS-NODE TUCK _JS-B ! R> _JS-STACK _JS-PREPEND ;
: _JS-POP  ( ctx -- value )
    _JS-STACK DUP @ DUP _JS-A @ ROT ! _JS-B @ ;

: _JS-GET-BINDING  ( name ctx -- binding )
    _JS-ENV @ _JS-LOOKUP DUP 0= IF JS-E-REFERENCE THROW THEN
    DUP _JS-DATA @ 2 AND 0= IF JS-E-REFERENCE THROW THEN ;

: _JS-TO-NUMBER  ( value -- bits )
    DUP _JS-TAG JS-NUMBER = IF _JS-DATA @ ELSE DROP 0x7FF8000000000000 THEN ;

: _JS-INC-BINDING  ( name ctx -- )
    DUP >R _JS-GET-BINDING DUP _JS-DATA @ 3 = IF JS-E-TYPE THROW THEN
    DUP _JS-C @ _JS-TO-NUMBER 0x3FF0000000000000 F64+ R@ _JS-NUM
    OVER _JS-DATA @ 4 AND IF NIP ELSE TUCK SWAP _JS-C ! THEN R> _JS-PUSH ;

: _JS-BINARY  ( op ctx -- )
    >R R@ _JS-POP R@ _JS-POP ROT _JO-ADD = IF
        DUP _JS-TAG JS-FUNCTION = 2 PICK _JS-TAG JS-FUNCTION = OR
        IF JS-E-UNSUPPORTED THROW THEN
        _JS-TO-NUMBER SWAP _JS-TO-NUMBER F64+
    ELSE _JS-TO-NUMBER SWAP _JS-TO-NUMBER F64- THEN
    R@ _JS-NUM R> _JS-PUSH ;

: _JS-CLOSURE  ( instruction ctx -- )
    DUP >R JS-FUNCTION SWAP _JS-NODE >R
    DUP _JS-B @ R@ _JS-A ! DUP _JS-C @ R@ _JS-B ! _JS-DATA @ R@ _JS-DATA !
    R> R@ _JS-ENV @ OVER _JS-C ! R> _JS-PUSH ;

: _JS-SAVE-CALL  ( ctx -- )
    DUP >R _JS-LINK SWAP _JS-NODE
    R@ _JS-ENV @ OVER _JS-C ! R@ _JS-PC @ OVER _JS-B !
    R> _JS-FRAME _JS-PREPEND ;

: _JS-RETURN  ( ctx -- )
    DUP >R _JS-FRAME @ DUP _JS-C @ R@ _JS-ENV !
    DUP _JS-B @ R@ _JS-PC ! _JS-A @ R> _JS-FRAME ! ;

: _JS-ARG-BIND  ( value parameter ctx -- next )
    >R DUP _JS-A @ SWAP _JS-B @
    2 R@ _JS-ENV @ _JS-B R> _JS-ADD-BINDING _JS-C ROT SWAP ! ;

\ Formals and actuals both arrive last first. Extra actuals were
\ evaluated by the caller; missing formals receive undefined.
: _JS-ARGUMENTS  ( actuals formals last-param ctx -- )
    >R >R - R> SWAP
    BEGIN DUP 0> WHILE R@ _JS-POP DROP 1- REPEAT
    BEGIN DUP 0< WHILE 1+ SWAP 0 SWAP R@ _JS-ARG-BIND SWAP REPEAT
    DROP BEGIN DUP WHILE R@ _JS-POP SWAP R@ _JS-ARG-BIND REPEAT DROP
    R> _JS-POP DROP ;

: _JS-CALL  ( argc ctx -- )
    >R DUP R@ _JS-STACK @ SWAP 0 ?DO _JS-A @ LOOP _JS-B @
    DUP _JS-TAG JS-FUNCTION <> IF JS-E-TYPE THROW THEN
    R@ _JS-SAVE-CALL DUP _JS-A @ R@ _JS-PC !
    _JS-ENVIRONMENT R@ _JS-NODE OVER _JS-C @ OVER _JS-A ! R@ _JS-ENV !
    DUP _JS-DATA @ SWAP _JS-B @ R> _JS-ARGUMENTS ;

: _JS-INSTANTIATE  ( ctx -- )
    DUP >R _JS-DECLS @ ?DUP IF
        DUP BEGIN DUP _JS-A @ WHILE _JS-A @ REPEAT
        R@ _JS-GLOBAL @ _JS-B @ SWAP _JS-A ! R@ _JS-GLOBAL @ _JS-B !
    THEN R> DROP ;

: _JS-RUN  ( ctx -- )
    >R R@ _JS-GLOBAL @ R@ _JS-ENV ! R@ _JS-PROGRAM @ R@ _JS-PC !
    BEGIN R@ _JS-PC @ ?DUP WHILE
        DUP _JS-A @ R@ _JS-PC ! DUP _JS-KIND @ CASE
            _JO-LITERAL OF _JS-B @ R@ _JS-PUSH ENDOF
            _JO-READ OF _JS-B @ R@ _JS-GET-BINDING _JS-C @ R@ _JS-PUSH ENDOF
            _JO-INC OF _JS-B @ R@ _JS-INC-BINDING ENDOF
            _JO-INIT OF _JS-B @ R@ _JS-POP OVER _JS-C ! 2 SWAP _JS-DATA +! ENDOF
            _JO-ADD OF DROP _JO-ADD R@ _JS-BINARY ENDOF
            _JO-SUB OF DROP _JO-SUB R@ _JS-BINARY ENDOF
            _JO-POS OF DROP R@ _JS-POP _JS-TO-NUMBER R@ _JS-NUM R@ _JS-PUSH ENDOF
            _JO-NEG OF DROP R@ _JS-POP _JS-TO-NUMBER 0x8000000000000000 XOR
                       R@ _JS-NUM R@ _JS-PUSH ENDOF
            _JO-FUNCTION OF R@ _JS-CLOSURE ENDOF
            _JO-CALL OF _JS-DATA @ R@ _JS-CALL ENDOF
            _JO-RETURN OF DROP R@ _JS-RETURN ENDOF
            _JO-COMPLETE OF DROP R@ _JS-POP R@ _JS-RESULT ! ENDOF
            JS-E-INTERNAL THROW
        ENDCASE
    REPEAT R> DROP ;

: _JS-EVALUATE  ( ctx -- )
    DUP _JS-LEX DUP _JS-COMPILE DUP _JS-INSTANTIATE _JS-RUN ;

: _JS-CLEAR-WORK  ( ctx -- )  _JS-CURSOR 11 CELLS 0 FILL ;

\ Numbers return their IEEE bits. A function result is borrowed until
\ the next evaluation in this context or its close.
: JS-EVAL  ( addr len ctx -- payload tag status )
    FPCSR@ >R >R 0 FPCSR! 0 R@ _JS-RESULT !
    2DUP MSPAN-NONWRAPPING? IF
        OVER R@ _JS-CURSOR ! + R@ _JS-END !
        R@ ['] _JS-EVALUATE CATCH DUP IF NIP 0 R@ _JS-RESULT ! THEN
    ELSE 2DROP JS-E-MEMORY THEN
    R@ _JS-CLEAR-WORK R@ _JS-COLLECT R> _JS-RESULT @ R> FPCSR!
    DUP _JS-TAG DUP JS-NUMBER = IF SWAP _JS-DATA @ SWAP THEN ROT ;
