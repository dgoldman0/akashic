\ Arrays: the constructor, Array.prototype and their methods.
PROVIDED akashic-js-arrays
REQUIRE strings.f

\ The top ARGC operand cells become an array's elements.
: _JS-ELEMENTS!  ( argc array ctx -- )
    >R SWAP DUP CELLS NEGATE R@ _JS-STACK @ + SWAP 0
    BEGIN 2DUP > WHILE 2 PICK OVER CELLS + @ OVER R@ _JS-INDEX-KEY 5 PICK R@ _JS-CREATE-DATA 1+ REPEAT
    DROP CELLS NEGATE R@ _JS-STACK +! 2DROP R> DROP ;
\ Array(len) makes an array of that length, refusing one that is not a
\ uint32; Array(item) and Array(items...) make an array of the items.
: _JN-ARRAY  ( argc construct? fn this ctx -- )
    >R 2DROP DROP JS-ARRAY R@ _JS-PLAIN OVER 1 = IF NIP R@ _JS-POP DUP _JS-TAG JS-NUMBER = IF
            _JS-UNBOX DUP _JS-TO-UINT32 DUP U>F64 ROT F64= 0= IF JS-E-RANGE THROW THEN OVER _JS-DATA !
        ELSE 0 R@ _JS-INDEX-KEY 2 PICK R@ _JS-CREATE-DATA THEN
    ELSE TUCK R@ _JS-ELEMENTS! THEN R@ _JS-POP-CALLEE R> _JS-PUSH ;
: _JN-IS-ARRAY  ( argc construct? fn this ctx -- )
    >R 1 R@ _JS-ARGS NIP _JS-TAG JS-ARRAY = R> _JS-PUSH-FLAG ;
_JS-NF-CTOR _JS-NF-OWN-OBJECT OR 1 _JS-NATIVE: _JR-ARRAY Array  ' _JN-ARRAY _JR-ARRAY !
0 1 _JS-NATIVE: _JR-A-ISARRAY isArray  ' _JN-IS-ARRAY _JR-A-ISARRAY !

0 1 _JS-LIBRARY: _JR-AP-PUSH push
S" (function (item) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length); var argCount = arguments.length;" JS+
S"   if (len + argCount > 9007199254740991) throw @TypeError();" JS+
S"   for (var i = 0; i < argCount; i++) { O[len] = arguments[i]; len++; }" JS+
S"   O.length = len;" JS+
S"   return len;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-JOIN join
S" (function (separator) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   var sep = ',';" JS+
S"   if (separator !== undefined) sep = @ToString(separator);" JS+
S"   var R = '';" JS+
S"   for (var k = 0; k < len; k++) {" JS+
S"     if (k > 0) R = R + sep;" JS+
S"     var element = O[k];" JS+
S"     if (element !== undefined && element !== null) R = R + @ToString(element);" JS+
S"   }" JS+
S"   return R;" JS+
S" })" JS+
0 0 _JS-LIBRARY: _JR-AP-TOSTRING toString
S" (function () {" JS+
S"   var array = @ToObject(this); var func = array.join;" JS+
S"   if (!@IsCallable(func)) return @Call(@ObjectProtoToString(), array);" JS+
S"   return @Call(func, array);" JS+
S" })" JS+

CREATE _JS-ARRAY-STATICS  _JR-A-ISARRAY , 0 ,
CREATE _JS-ARRAY-PROTO-METHODS  _JR-AP-JOIN , _JR-AP-PUSH , _JR-AP-TOSTRING , 0 ,
\ Array.prototype is itself an array. It and the constructor are made the first
\ time a context needs either.
: _JS-MAKE-ARRAY  ( ctx -- proto )
    >R JS-ARRAY R@ _JS-NODE R@ _JS-OBJECT-PROTO OVER _JS-E ! DUP _JS-RS-ARRAY-PROTO R@ _JS-REALM-SLOT !
    _JR-ARRAY R@ _JS-NATIVE-FUNCTION SWAP R@ _JS-LINK-PROTO
    _JS-ARRAY-PROTO-METHODS R@ _JS-METHODS
    DUP _JS-ARRAY-STATICS R@ _JS-METHODS JS-ARRAY R@ _JS-CTOR-SLOT !
    _JS-RS-ARRAY-PROTO R> _JS-REALM-SLOT @ ;
' _JS-MAKE-ARRAY _JS-MAKE-ARRAY-PROTO !
: _JS-G-ARRAY  ( ctx -- ctor )  DUP _JS-ARRAY-PROTO DROP JS-ARRAY SWAP _JS-CTOR-SLOT @ ;
' _JS-G-ARRAY _JS-GLOBAL: Array
