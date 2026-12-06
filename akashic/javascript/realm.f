\ Realm initialization and lookup of JavaScript globals and properties.
PROVIDED akashic-js-realm
REQUIRE date.f

: _JS-GLOBAL-PROP  ( value flags ascii len ctx -- )
    DUP >R _JS-COPY-NAME SWAP R@ _JS-GOBJECT @ _JS-D R> _JS-ADD-ENTRY _JS-C ! ;
: _JS-OPEN-GLOBAL  ( ctx -- )
    >R JS-OBJECT R@ _JS-NODE JS-OBJECT R@ _JS-NODE TUCK _JS-E !
    DUP R@ _JS-GOBJECT ! _JS-ENVIRONMENT R@ _JS-NODE TUCK _JS-C !
    1 OVER _JS-DATA ! 1 OVER _JS-AUX ! R@ _JS-GLOBAL !
    JS-FUNCTION R@ _JS-PLAIN _JR-FPROTO OVER _JS-DATA ! R@ _JS-FPROTO !
    0 7 _JS-NONCONFIG OR _JS-NONENUM OR S" undefined" R@ _JS-GLOBAL-PROP
    _JS-QNAN R@ _JS-NUM 7 _JS-NONCONFIG OR _JS-NONENUM OR S" NaN" R@ _JS-GLOBAL-PROP
    _JS-INFINITY R@ _JS-NUM 7 _JS-NONCONFIG OR _JS-NONENUM OR S" Infinity" R@ _JS-GLOBAL-PROP
    R@ _JS-GOBJECT @ 10 S" globalThis" R> _JS-GLOBAL-PROP ;

\ The context record's share of KDOS memory: ALLOCATE adds an 8-byte prefix
\ and rounds to 16 bytes. The budget counts it with every later block.
: _JS-CTX-BYTES  ( -- bytes )  _JS-CTX-ALL 7 + -8 AND 8 + 15 + -16 AND ;
\ Opening a context finishes by making the methods of Object.prototype and
\ Function.prototype, which every property lookup can reach.
VARIABLE _JS-REALM-INIT  ' DROP _JS-REALM-INIT !
: _JS-OPEN-REALM  ( ctx -- )  DUP _JS-OPEN-GLOBAL _JS-REALM-INIT @ EXECUTE ;
: JS-OPEN  ( budget -- ctx status )
    DUP _JS-CTX-BYTES U< IF DROP 0 JS-E-MEMORY EXIT THEN
    _JS-CTX-ALL ALLOCATE IF 2DROP 0 JS-E-MEMORY EXIT THEN
    DUP _JS-CTX-ALL 0 FILL TUCK _JS-LIMIT ! _JS-CTX-BYTES OVER _JS-HELD !
    DUP >R _JS-WS
    DUP NWS-SIZE + 63 + -64 AND NDEC-WS-BYTES ROT NWS-INIT IF
        R> FREE 0 JS-E-MEMORY EXIT THEN
    R@ ['] _JS-OPEN-REALM CATCH ?DUP IF NIP R> JS-CLOSE 0 SWAP EXIT THEN
    0 R@ _JS-THRESHOLD! R> JS-OK ;

\ A global the realm makes on first use: a link, its maker ( ctx -- value ),
\ its realm slot and its name. The slot keeps what was made, so a deleted
\ global stays deleted and the engine still reaches the intrinsic.
VARIABLE _JS-GLOBALS  0 _JS-GLOBALS !
: _JS-GLOBAL:  ( maker "name" -- )
    HERE _JS-GLOBALS @ , _JS-GLOBALS ! , _JS-SLOT-COUNT @ , 1 _JS-SLOT-COUNT +!
    BL WORD C@ 1+ ALLOT ;
: _JS-GLOBAL-ENTRY  ( name -- entry|0 )
    _JS-GLOBALS @ BEGIN DUP WHILE 2DUP 3 CELLS + COUNT _JS-SPELLS? IF NIP EXIT THEN @ REPEAT NIP ;
: _JS-GLOBAL-VALUE  ( entry ctx -- value )
    >R DUP 2 CELLS + @ R@ _JS-REALM-SLOT DUP @ ?DUP IF NIP NIP R> DROP EXIT THEN
    SWAP CELL+ @ R@ SWAP EXECUTE TUCK SWAP ! R> DROP ;
: _JS-MAKE-GLOBAL  ( entry ctx -- value|0 )
    OVER 2 CELLS + @ OVER _JS-REALM-SLOT @ IF 2DROP 0 EXIT THEN _JS-GLOBAL-VALUE ;
: _JS-GLOBAL-BINDING  ( key ctx -- binding|0 )
    >R DUP R@ _JS-GOBJECT @ _JS-OWN ?DUP IF NIP R> DROP EXIT THEN
    DUP _JS-GLOBAL-ENTRY ?DUP IF R@ _JS-MAKE-GLOBAL ?DUP IF
        SWAP _JS-ATTR-METHOD R@ _JS-GOBJECT @ _JS-D R@ _JS-ADD-ENTRY TUCK _JS-C !
        R> DROP EXIT THEN THEN
    DROP 0 R> DROP ;
\ Enumerating the global object's keys first makes every global.
: _JS-MAKE-GLOBALS  ( ctx -- )
    >R _JS-GLOBALS @ BEGIN DUP WHILE
        DUP 3 CELLS + COUNT R@ _JS-COPY-NAME R@ _JS-GLOBAL-BINDING DROP @ REPEAT DROP R> DROP ;
: _JS-G-NUMBER   ( ctx -- ctor )  JS-NUMBER SWAP _JS-CTOR ;
: _JS-G-STRING   ( ctx -- ctor )  JS-STRING SWAP _JS-CTOR ;
: _JS-G-BOOLEAN  ( ctx -- ctor )  JS-BOOLEAN SWAP _JS-CTOR ;
: _JS-G-BIGINT   ( ctx -- ctor )  JS-BIGINT SWAP _JS-CTOR ;
: _JS-G-SYMBOL   ( ctx -- ctor )  JS-SYMBOL SWAP _JS-CTOR ;
: _JS-G-OBJECT   ( ctx -- ctor )  JS-OBJECT SWAP _JS-CTOR ;
: _JS-G-ISNAN    ( ctx -- fn )  _JR-ISNAN SWAP _JS-NATIVE-FUNCTION ;
: _JS-G-EVAL     ( ctx -- fn )  _JR-EVAL SWAP _JS-NATIVE-FUNCTION ;
' _JS-G-NUMBER _JS-GLOBAL: Number      ' _JS-G-STRING _JS-GLOBAL: String
' _JS-G-BOOLEAN _JS-GLOBAL: Boolean    ' _JS-G-BIGINT _JS-GLOBAL: BigInt
' _JS-G-SYMBOL _JS-GLOBAL: Symbol      ' _JS-G-OBJECT _JS-GLOBAL: Object
' _JS-G-ISNAN _JS-GLOBAL: isNaN        ' _JS-G-EVAL _JS-GLOBAL: eval
' _JS-DATE-CTOR _JS-GLOBAL: Date

\ The realm's error constructors, in slots of their own so the engine reaches
\ them whatever a script does to the globals: Error, EvalError, RangeError,
\ ReferenceError, SyntaxError, TypeError and URIError, by index. errors.f
\ supplies the maker ( index ctx -- ctor ) and the globals.
VARIABLE _JS-ERROR-MAKER
_JS-SLOT: _JS-RS-ERRORS  6 _JS-SLOT-COUNT +!
: _JS-ERROR-CTOR  ( index ctx -- ctor )
    2DUP SWAP _JS-RS-ERRORS + SWAP _JS-REALM-SLOT DUP @ ?DUP IF NIP NIP NIP EXIT THEN
    >R _JS-ERROR-MAKER @ EXECUTE DUP R> ! ;
\ The error the engine raises for a status.
: _JS-STANDARD-ERROR  ( status ctx -- object )
    >R CASE JS-E-SYNTAX OF 4 ENDOF JS-E-TYPE OF 5 ENDOF JS-E-REFERENCE OF 3 ENDOF
        JS-E-RANGE OF 2 ENDOF JS-E-INTERNAL THROW ENDCASE
    R@ _JS-ERROR-CTOR _JS-F @ JS-OBJECT R> _JS-PLAIN TUCK _JS-E ! _JS-ERROR-OBJECT OVER _JS-AUX ! ;

\ A read or HasProperty walks the prototype chain, where an own binding or a
\ virtual property, such as the length of an array used as a prototype,
\ shadows what lies further up.
\ A read answered by a binding finds its value, or the binding itself when it
\ is an accessor, whose getter gives the value.
: _JS-ANSWER  ( binding -- value FALSE | binding TRUE )
    DUP _JS-DATA @ _JS-ACCESSOR AND IF TRUE EXIT THEN _JS-PROP-SLOT @ FALSE ;
: _JS-CHAIN-FIND  ( key obj ctx -- value FALSE | binding TRUE )
    >R BEGIN DUP WHILE
        2DUP _JS-OWN ?DUP IF NIP NIP R> DROP _JS-ANSWER EXIT THEN
        2DUP _JS-VIRTUAL ?DUP IF R@ _JS-VIRTUAL-DESC DROP R> DROP FALSE EXIT THEN
        _JS-E @ REPEAT 2DROP R> DROP 0 FALSE ;
: _JS-CHAIN-BINDING  ( key obj -- binding|0 )
    BEGIN DUP WHILE
        2DUP _JS-OWN ?DUP IF NIP NIP EXIT THEN 2DUP _JS-VIRTUAL IF 2DROP 0 EXIT THEN
        _JS-E @ REPEAT NIP ;
: _JS-CHAIN?  ( key obj -- flag )
    BEGIN DUP WHILE
        2DUP _JS-OWN IF 2DROP TRUE EXIT THEN 2DUP _JS-VIRTUAL IF 2DROP TRUE EXIT THEN
        _JS-E @ REPEAT 2DROP FALSE ;
\ What a read of KEY from OBJ finds, in one walk: its value, or the accessor
\ binding whose getter gives the value.
: _JS-PROP-FIND  ( key obj ctx -- value FALSE | binding TRUE )
    >R DUP _JS-TAG DUP JS-NULL = SWAP JS-UNDEFINED = OR IF JS-E-TYPE THROW THEN
    DUP _JS-TAG JS-ARRAY = IF OVER S" length" _JS-SPELLS? IF
        NIP _JS-DATA @ S>F64 R> _JS-NUM FALSE EXIT THEN THEN
    DUP _JS-STRING-VALUE ?DUP IF 2 PICK S" length" _JS-SPELLS? IF
        NIP NIP _JS-DATA @ 2/ S>F64 R> _JS-NUM FALSE EXIT THEN
        2 PICK _JS-INDEX 2DUP SWAP _JS-DATA @ 2/ U< IF
            2* SWAP _JS-HEADER + + NIP NIP 2 R@ _JS-STRING-SPACE TUCK _JS-HEADER + SWAP W@ SWAP W!
            R> DROP FALSE EXIT THEN 2DROP THEN
    DUP _JS-TAG JS-FUNCTION = IF 2DUP _JS-VIRTUAL ?DUP IF R@ _JS-VIRTUAL-DESC DROP R> DROP FALSE EXIT THEN THEN
    DUP _JS-OBJECT? 0= IF _JS-TAG R@ _JS-CTOR _JS-F @ THEN
    DUP R@ _JS-GOBJECT @ = IF OVER R@ _JS-GLOBAL-BINDING ?DUP IF
        NIP NIP R> DROP _JS-ANSWER EXIT THEN THEN
    R> _JS-CHAIN-FIND ;
\ A property's value without its getter: an accessor reads as undefined.
: _JS-PROP@  ( key obj ctx -- value )  _JS-PROP-FIND IF _JS-PROP-SLOT @ THEN ;
: _JS-NAMED@  ( obj addr len ctx -- value )
    DUP >R _JS-COPY-NAME SWAP R> _JS-PROP@ ;

: _JS-INSTANCE?  ( candidate constructor ctx -- flag )
    >R DUP _JS-TAG JS-FUNCTION <> IF JS-E-TYPE THROW THEN
    S" prototype" R> _JS-NAMED@ DUP _JS-OBJECT? 0= IF JS-E-TYPE THROW THEN
    SWAP DUP _JS-OBJECT? IF _JS-E @ BEGIN DUP WHILE 2DUP = IF 2DROP TRUE EXIT THEN _JS-E @ REPEAT
    THEN 2DROP FALSE ;
