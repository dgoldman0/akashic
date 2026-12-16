\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Error, the six native error constructors and Error.prototype.
\ See docs/javascript/engine.md.
PROVIDED akashic-js-errors
REQUIRE objects.f

_JS-NF-CTOR 1 _JS-NATIVE: _JR-ERROR Error
_JS-NF-CTOR 1 _JS-NATIVE: _JR-EVAL-ERROR EvalError
_JS-NF-CTOR 1 _JS-NATIVE: _JR-RANGE-ERROR RangeError
_JS-NF-CTOR 1 _JS-NATIVE: _JR-REFERENCE-ERROR ReferenceError
_JS-NF-CTOR 1 _JS-NATIVE: _JR-SYNTAX-ERROR SyntaxError
_JS-NF-CTOR 1 _JS-NATIVE: _JR-TYPE-ERROR TypeError
_JS-NF-CTOR 1 _JS-NATIVE: _JR-URI-ERROR URIError
0 1 _JS-NATIVE: _JR-ISERROR isError
\ The constructors in the order of their realm slots (realm.f).
CREATE _JS-ERROR-RECORDS  _JR-ERROR , _JR-EVAL-ERROR , _JR-RANGE-ERROR ,
    _JR-REFERENCE-ERROR , _JR-SYNTAX-ERROR , _JR-TYPE-ERROR , _JR-URI-ERROR ,

\ An error's message, converted by ToString in the guest, and the cause an
\ options object holds become properties that are not enumerable.
3 _JS-HELPER: _JR-H-ERROR-DATA InstallErrorData
S" (function (O, message, options) {" JS+
S"   if (message !== undefined) @CreateMethodProperty(O, 'message', @ToString(message));" JS+
S"   if (@IsObject(options) && 'cause' in options) @CreateMethodProperty(O, 'cause', options.cause);" JS+
S"   return O;" JS+
S" })" JS+
_JS-INTRINSICS @ CONSTANT _JS-IE-ERROR-DATA

0 0 _JS-LIBRARY: _JR-EP-TOSTRING toString
S" (function () {" JS+
S"   var O = this;" JS+
S"   if (!@IsObject(O)) throw @TypeError();" JS+
S"   var name = O.name;" JS+
S"   if (name === undefined) name = 'Error'; else name = @ToString(name);" JS+
S"   var msg = O.message;" JS+
S"   if (msg === undefined) msg = ''; else msg = @ToString(msg);" JS+
S"   if (name === '') return msg;" JS+
S"   if (msg === '') return name;" JS+
S"   return name + ': ' + msg;" JS+
S" })" JS+

\ A call passes its first two arguments, undefined where absent.
: _JS-TWO-ARGS  ( argc ctx -- first second )
    >R BEGIN DUP 2 > WHILE R@ _JS-POP DROP 1- REPEAT
    CASE 0 OF 0 0 ENDOF 1 OF R@ _JS-POP 0 ENDOF R@ _JS-POP R@ _JS-POP SWAP ROT ENDCASE
    R> _JS-POP-CALLEE ;
\ An error constructor makes its object, from the prototype of the function
\ called when no new expression constructs it, then the library installs
\ the message and cause and returns the object.
: _JN-ERROR  ( argc construct? fn this ctx -- )
    >R ROT 0= IF DROP R@ _JS-CONSTRUCT ELSE NIP THEN DUP _JS-AUX DUP @ _JS-ERROR-OBJECT OR SWAP !
    SWAP R@ _JS-TWO-ARGS ROT 0 _JS-IE-ERROR-DATA R@ _JS-LIBRARY-FN R@ _JS-PUSH-CALLEE
    R@ _JS-PUSH SWAP R@ _JS-PUSH R@ _JS-PUSH 3 FALSE R> _JS-INVOKE ;
\ Error.isError(value) is true for the objects error constructors make.
: _JN-ISERROR  ( argc construct? fn this ctx -- )
    >R 2DROP DROP R@ _JS-FIRST-ARG DUP _JS-TAG JS-OBJECT = IF
        _JS-AUX @ _JS-ERROR-OBJECT AND 0<> ELSE DROP FALSE THEN R@ _JS-BOOL R> _JS-PUSH ;
' _JN-ERROR _JR-ERROR !              ' _JN-ERROR _JR-EVAL-ERROR !
' _JN-ERROR _JR-RANGE-ERROR !        ' _JN-ERROR _JR-REFERENCE-ERROR !
' _JN-ERROR _JR-SYNTAX-ERROR !       ' _JN-ERROR _JR-TYPE-ERROR !
' _JN-ERROR _JR-URI-ERROR !          ' _JN-ISERROR _JR-ISERROR !

\ An error constructor's prototype carries its name and an empty message.
\ Each native error constructor inherits from Error, and its prototype from
\ Error.prototype, which has toString; Error has isError.
CREATE _JS-ERROR-PROTO-METHODS  _JR-EP-TOSTRING , 0 ,
CREATE _JS-ERROR-STATICS  _JR-ISERROR , 0 ,
: _JS-MAKE-ERROR-CTOR  ( record parent-ctor ctx -- ctor )
    >R SWAP R@ _JS-NATIVE-FUNCTION JS-OBJECT R@ _JS-PLAIN ROT
    ?DUP IF DUP 3 PICK _JS-E ! _JS-F @ OVER _JS-E ! THEN
    R@ _JS-LINK-PROTO
    OVER _JS-DATA @ _JS-REC-NAME R@ _JS-COPY-NAME OVER S" name" R@ _JS-METHOD-PROP!
    S" " R@ _JS-COPY-NAME SWAP S" message" R> _JS-METHOD-PROP! ;
: _JS-MAKE-ERROR  ( index ctx -- ctor )
    >R DUP CELLS _JS-ERROR-RECORDS + @ SWAP IF 0 R@ _JS-ERROR-CTOR ELSE 0 THEN
    R@ _JS-MAKE-ERROR-CTOR DUP _JS-DATA @ _JR-ERROR = IF
        DUP _JS-F @ _JS-ERROR-PROTO-METHODS R@ _JS-METHODS DUP _JS-ERROR-STATICS R@ _JS-METHODS
    THEN R> DROP ;
' _JS-MAKE-ERROR _JS-ERROR-MAKER !

: _JS-G-ERROR       ( ctx -- ctor )  0 SWAP _JS-ERROR-CTOR ;
: _JS-G-EVAL-ERROR  ( ctx -- ctor )  1 SWAP _JS-ERROR-CTOR ;
: _JS-G-RANGE-ERROR ( ctx -- ctor )  2 SWAP _JS-ERROR-CTOR ;
: _JS-G-REF-ERROR   ( ctx -- ctor )  3 SWAP _JS-ERROR-CTOR ;
: _JS-G-SYNTAX-ERROR ( ctx -- ctor )  4 SWAP _JS-ERROR-CTOR ;
: _JS-G-TYPE-ERROR  ( ctx -- ctor )  5 SWAP _JS-ERROR-CTOR ;
: _JS-G-URI-ERROR   ( ctx -- ctor )  6 SWAP _JS-ERROR-CTOR ;
' _JS-G-ERROR _JS-GLOBAL: Error              ' _JS-G-EVAL-ERROR _JS-GLOBAL: EvalError
' _JS-G-RANGE-ERROR _JS-GLOBAL: RangeError    ' _JS-G-REF-ERROR _JS-GLOBAL: ReferenceError
' _JS-G-SYNTAX-ERROR _JS-GLOBAL: SyntaxError  ' _JS-G-TYPE-ERROR _JS-GLOBAL: TypeError
' _JS-G-URI-ERROR _JS-GLOBAL: URIError
