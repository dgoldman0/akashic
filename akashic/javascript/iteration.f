\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ The iteration protocol: %IteratorPrototype%, the Array and String
\ iterators, the arguments object's iterator and the run-time side of
\ for-of. See docs/javascript/engine.md.
PROVIDED akashic-js-iteration
REQUIRE strings.f

: _JI-SYM-ITERATOR  ( ctx -- symbol )  >R _JS-RS-SYM-ITERATOR S" Symbol.iterator" R> _JS-WELL-KNOWN-SYMBOL ;
' _JI-SYM-ITERATOR 0 _JS-IK-PURE _JS-INTRINSIC: SymbolIterator

\ The iteration intrinsics live in the node interpreter.f describes.
: _JS-RESULT-KEYS  ( ctx -- node )  [ 0 _JS-F ] LITERAL SWAP _JS-ITER-PART ;
: _JS-VALUE-KEY  ( ctx -- key )
    DUP _JS-RESULT-KEYS _JS-A DUP @ ?DUP IF NIP NIP EXIT THEN >R S" value" ROT _JS-COPY-NAME DUP R> ! ;
: _JS-DONE-KEY  ( ctx -- key )
    DUP _JS-RESULT-KEYS _JS-B DUP @ ?DUP IF NIP NIP EXIT THEN >R S" done" ROT _JS-COPY-NAME DUP R> ! ;

\ CreateIterResultObject, for natives; library code writes the literal.
: _JS-ITER-RESULT  ( value done? ctx -- object )
    >R JS-OBJECT R@ _JS-PLAIN ROT R@ _JS-VALUE-KEY 2 PICK R@ _JS-LITERAL-PROP!
    SWAP R@ _JS-BOOL R@ _JS-DONE-KEY 2 PICK R> _JS-LITERAL-PROP! ;

: _JN-RETURN-THIS  ( argc construct? fn this ctx -- )  DUP >R _JS-THIS-ARG DROP R> _JS-PUSH ;
0 0 _JS-NATIVE: _JR-IP-ITERATOR [Symbol.iterator]  ' _JN-RETURN-THIS _JR-IP-ITERATOR !
: _JS-ITERATOR-PROTO  ( ctx -- proto )
    DUP _JS-ITERATION _JS-A @ ?DUP IF NIP EXIT THEN
    >R JS-OBJECT R@ _JS-PLAIN DUP _JR-IP-ITERATOR R@ _JS-ITERATOR-METHOD
    DUP R> _JS-ITERATION _JS-A ! ;
\ An iterator prototype: its next method and its Symbol.toStringTag; OFFSET
\ names its field.
: _JS-ITER-KIND-PROTO  ( next addr len offset ctx -- proto )
    SWAP >R >R JS-OBJECT R@ _JS-NODE R@ _JS-ITERATOR-PROTO OVER _JS-E !
    3 ROLL OVER SWAP R@ _JS-NATIVE-METHOD -ROT R@ _JS-TAG! R> R> SWAP _JS-ITERATION + OVER SWAP ! ;

\ An Array iterator keeps the object it iterates in C, undefined once it
\ has finished, its kind in B (0 keys, 1 values, 2 entries) and the next
\ index in DATA. Its next method reads the length and the element in the
\ guest, so a getter or a length that converts runs there.
0 0 _JS-LIBRARY: _JR-AIP-NEXT next
S" (function () {" JS+
S"   var a = @ArrayIterTarget(this);" JS+
S"   if (a === undefined) return {value: undefined, done: true};" JS+
S"   var index = @ArrayIterIndex(this);" JS+
S"   var kind = @ArrayIterNext(this, index, @ToLength(+a.length));" JS+
S"   if (kind < 0) return {value: undefined, done: true};" JS+
S"   if (kind === 0) return {value: index, done: false};" JS+
S"   if (kind === 1) return {value: a[index], done: false};" JS+
S"   return {value: [index, a[index]], done: false};" JS+
S" })" JS+
: _JS-ARRAY-ITER-PROTO  ( ctx -- proto )
    DUP _JS-ITERATION _JS-B @ ?DUP IF NIP EXIT THEN
    >R _JR-AIP-NEXT S" Array Iterator" [ 0 _JS-B ] LITERAL R> _JS-ITER-KIND-PROTO ;
: _JS-ARRAY-ITERATOR  ( object kind ctx -- iterator )
    >R JS-OBJECT R@ _JS-NODE R> _JS-ARRAY-ITER-PROTO OVER _JS-E !
    _JS-ARRAY-ITER OVER _JS-AUX ! TUCK _JS-B ! TUCK _JS-C ! ;
: _JS-ARRAY-ITER?  ( value -- flag )
    DUP _JS-TAG JS-OBJECT = IF _JS-AUX @ _JS-ARRAY-ITER AND 0<> ELSE DROP FALSE THEN ;
: _JI-ITER-TARGET  ( iterator ctx -- target )
    DROP DUP _JS-ARRAY-ITER? 0= IF JS-E-TYPE THROW THEN _JS-C @ ;
: _JI-ITER-INDEX  ( iterator ctx -- index )  >R _JS-DATA @ S>F64 R> _JS-NUM ;
\ Past the length the iterator finishes (-1); otherwise it moves on from the
\ index it read and gives its kind.
: _JI-ITER-NEXT  ( iterator index length ctx -- kind )
    >R _JS-UNBOX F64>S SWAP _JS-UNBOX F64>S TUCK > IF 1+ OVER _JS-DATA ! _JS-B @
    ELSE DROP 0 SWAP _JS-C ! -1 THEN S>F64 R> _JS-NUM ;
' _JI-ITER-TARGET 1 _JS-IK-PURE _JS-LATE-INTRINSIC: ArrayIterTarget
' _JI-ITER-INDEX 1 _JS-IK-PURE _JS-LATE-INTRINSIC: ArrayIterIndex
' _JI-ITER-NEXT 3 _JS-IK-PURE _JS-LATE-INTRINSIC: ArrayIterNext

\ Array.prototype.keys, values and entries iterate their receiver as an
\ object. One function is both values and Array.prototype[Symbol.iterator],
\ and every arguments object has it as its own Symbol.iterator.
: _JS-ITERATE-THIS  ( argc construct? fn this kind ctx -- )
    TUCK >R >R _JS-THIS-ARG DROP R> SWAP R@ _JS-TO-OBJECT SWAP R@ _JS-ARRAY-ITERATOR R> _JS-PUSH ;
: _JN-AP-KEYS  ( argc construct? fn this ctx -- )  0 SWAP _JS-ITERATE-THIS ;
: _JN-AP-VALUES  ( argc construct? fn this ctx -- )  1 SWAP _JS-ITERATE-THIS ;
: _JN-AP-ENTRIES  ( argc construct? fn this ctx -- )  2 SWAP _JS-ITERATE-THIS ;
0 0 _JS-NATIVE: _JR-AP-KEYS keys  ' _JN-AP-KEYS _JR-AP-KEYS !
' _JN-AP-VALUES _JR-AP-VALUES !
0 0 _JS-NATIVE: _JR-AP-ENTRIES entries  ' _JN-AP-ENTRIES _JR-AP-ENTRIES !
: _JS-ARRAY-VALUES!  ( proto ctx -- )
    >R R@ _JS-ARRAY-VALUES 2DUP SWAP S" values" R@ _JS-METHOD-PROP!
    R@ _JI-SYM-ITERATOR ROT _JS-ATTR-METHOD R> _JS-OWN-PROP! ;

\ A String iterator keeps its string in C, undefined once it has finished,
\ and the next code unit's index in DATA; each step gives one code point.
: _JS-NEXT-CODE-POINT  ( iterator ctx -- string|0 )
    >R DUP _JS-C @ ?DUP 0= IF DROP R> DROP 0 EXIT THEN
    OVER _JS-DATA @ OVER _JS-DATA @ 2/ OVER > 0= IF
        2DROP 0 SWAP _JS-C ! R> DROP 0 EXIT THEN
    2DUP SWAP _JS-CODE-POINT _JS-CP-UNITS OVER + DUP 4 PICK _JS-DATA ! R> _JS-SUBSTRING NIP ;
: _JN-SIP-NEXT  ( argc construct? fn this ctx -- )
    DUP >R _JS-THIS-ARG DROP
    DUP _JS-TAG JS-OBJECT = IF DUP _JS-AUX @ _JS-STRING-ITER AND 0= ELSE TRUE THEN IF JS-E-TYPE THROW THEN
    R@ _JS-NEXT-CODE-POINT ?DUP IF FALSE ELSE 0 TRUE THEN R@ _JS-ITER-RESULT R> _JS-PUSH ;
0 0 _JS-NATIVE: _JR-SIP-NEXT next  ' _JN-SIP-NEXT _JR-SIP-NEXT !
: _JS-STRING-ITER-PROTO  ( ctx -- proto )
    DUP _JS-ITERATION _JS-C @ ?DUP IF NIP EXIT THEN
    >R _JR-SIP-NEXT S" String Iterator" [ 0 _JS-C ] LITERAL R> _JS-ITER-KIND-PROTO ;
: _JK-STRING-ITERATOR  ( S ctx -- iterator )
    >R JS-OBJECT R@ _JS-NODE R> _JS-STRING-ITER-PROTO OVER _JS-E !
    _JS-STRING-ITER OVER _JS-AUX ! TUCK _JS-C ! ;
' _JK-STRING-ITERATOR 0 _JS-CONVERTING: _JR-SP-ITERATOR [Symbol.iterator] VT
_JR-SP-ITERATOR _JS-STRING-ITERATOR !

\ IteratorClose after a break, continue or return leaves a loop (THROW?
\ false) or an exception does (true). The exception's case calls return and
\ ignores what it does; otherwise an error from return passes on, and a
\ result that is not an object is a TypeError. Its function lives in the
\ iteration node; library code calls it through the IteratorCloser intrinsic.
0 2 _JS-LIBRARY: _JR-ITER-CLOSE IteratorClose
S" (function (iterator, isThrow) {" JS+
S"   if (isThrow) {" JS+
S"     try { var m = iterator.return; if (m !== undefined && m !== null) @Call(m, iterator); } catch (e) {}" JS+
S"     return;" JS+
S"   }" JS+
S"   var method = iterator.return;" JS+
S"   if (method === undefined || method === null) return;" JS+
S"   if (!@IsObject(@Call(method, iterator))) throw @TypeError();" JS+
S" })" JS+
: _JS-ITER-CLOSER  ( ctx -- fn )
    DUP [ 0 _JS-E ] LITERAL SWAP _JS-ITER-PART DUP _JS-A @ ?DUP IF NIP NIP EXIT THEN
    >R _JR-ITER-CLOSE SWAP _JS-NATIVE-FUNCTION DUP R> _JS-A ! ;
' _JS-ITER-CLOSER 0 _JS-IK-PURE _JS-LATE-INTRINSIC: IteratorCloser

\ for-of keeps its iterator record in three operand cells: the iterator, a
\ flag that is true while the loop runs the iterator's next, done and value
\ steps, whose errors close nothing, and the next method. Each instruction
\ below continues in the next one, which a call or getter returns to.
: _JS-ITER-CELL  ( n ctx -- addr )  _JS-STACK @ SWAP CELLS - ;
: _JX-ITER-METHOD  ( instruction ctx -- )  NIP >R R@ _JI-SYM-ITERATOR R@ _JS-TOP R> _JS-READ-PROPERTY ;
: _JX-ITER-CALL  ( instruction ctx -- )
    NIP >R R@ _JS-POP R@ _JS-POP SWAP R@ _JS-PUSH-CALLEE 0 FALSE R@ _JS-INVOKE R> _JS-SAFEPOINT ;
: _JX-ITER-GOT  ( instruction ctx -- )
    >R R@ _JS-TOP _JS-OBJECT? 0= IF JS-E-TYPE THROW THEN
    _JS-V-FALSE R@ _JS-PUSH _JS-B @ 2 R@ _JS-ITER-CELL @ R> _JS-READ-PROPERTY ;
: _JX-ITER-NEXT  ( instruction ctx -- )
    NIP >R _JS-V-TRUE 2 R@ _JS-ITER-CELL !
    3 R@ _JS-ITER-CELL @ R@ _JS-TOP R@ _JS-PUSH-CALLEE 0 FALSE R@ _JS-INVOKE R> _JS-SAFEPOINT ;
: _JX-ITER-RESULT  ( instruction ctx -- )
    >R R@ _JS-TOP DUP _JS-OBJECT? 0= IF JS-E-TYPE THROW THEN SWAP _JS-B @ SWAP R> _JS-READ-PROPERTY ;
: _JX-ITER-DONE  ( instruction ctx -- )
    >R R@ _JS-POP _JS-TRUTH IF R@ _JS-POP DROP _JS-B @ R> _JS-PC ! EXIT THEN
    _JS-C @ R@ _JS-POP R> _JS-READ-PROPERTY ;
: _JX-ITER-VALUE  ( instruction ctx -- )  NIP >R _JS-V-FALSE 3 R@ _JS-ITER-CELL ! R> DROP ;
: _JX-SPREAD-APPEND  ( instruction ctx -- )  NIP >R R@ _JS-POP 4 R@ _JS-ITER-CELL @ R> _JS-APPEND-TO ;
\ Closing calls the helper with the iterator; the next instruction drops
\ what it returns, or the undefined a close that is not due leaves.
: _JS-CLOSE-ITERATOR  ( iterator throw? ctx -- )
    >R 0 R@ _JS-ITER-CLOSER R@ _JS-PUSH-CALLEE
    SWAP R@ _JS-PUSH R@ _JS-BOOL R@ _JS-PUSH 2 FALSE R@ _JS-INVOKE R> _JS-SAFEPOINT ;
\ In the loop's finally block the record lies below the completion's value,
\ its continuation and the completion value set aside; a THROW continuation
\ means an exception.
: _JX-ITER-CLOSE  ( instruction ctx -- )
    NIP >R 5 R@ _JS-ITER-CELL @ _JS-V-TRUE = IF 0 R> _JS-PUSH EXIT THEN
    6 R@ _JS-ITER-CELL @ 2 R@ _JS-ITER-CELL @ DUP IF _JS-KIND @ _JO-THROW = THEN R> _JS-CLOSE-ITERATOR ;
: _JX-ITER-RETURN  ( instruction ctx -- )  NIP >R 3 R@ _JS-ITER-CELL @ FALSE R> _JS-CLOSE-ITERATOR ;
' _JX-ITER-METHOD _JO-ITER-METHOD _JS-OP!   ' _JX-ITER-CALL _JO-ITER-CALL _JS-OP!
' _JX-ITER-GOT _JO-ITER-GOT _JS-OP!         ' _JX-ITER-NEXT _JO-ITER-NEXT _JS-OP!
' _JX-ITER-RESULT _JO-ITER-RESULT _JS-OP!   ' _JX-ITER-DONE _JO-ITER-DONE _JS-OP!
' _JX-ITER-VALUE _JO-ITER-VALUE _JS-OP!     ' _JX-ITER-CLOSE _JO-ITER-CLOSE _JS-OP!
' _JX-ITER-RETURN _JO-ITER-RETURN _JS-OP!  ' _JX-SPREAD-APPEND _JO-SPREAD-APPEND _JS-OP!

\ Destructuring. An array pattern keeps the iterator record below the cells
\ its elements push (DATA counts them); the record's flag is null once the
\ iterator is done, so later steps give undefined (C 0) or jump to B (C 1)
\ without a call. The done key is B of the result instruction, the value key
\ D of the done one.
: _JX-DSTEP-NEXT  ( instruction ctx -- )
    >R DUP _JS-DATA @ DUP 2 + R@ _JS-ITER-CELL DUP @ _JS-V-NULL = IF
        2DROP DUP _JS-C @ 0= IF 0 R@ _JS-PUSH THEN _JS-B @ R> _JS-PC ! EXIT THEN
    _JS-V-TRUE SWAP ! NIP DUP 3 + R@ _JS-ITER-CELL @ SWAP 1+ R@ _JS-ITER-CELL @
    R@ _JS-PUSH-CALLEE 0 FALSE R@ _JS-INVOKE R> _JS-SAFEPOINT ;
: _JX-DSTEP-DONE  ( instruction ctx -- )
    >R R@ _JS-POP _JS-TRUTH IF R@ _JS-POP DROP _JS-V-NULL OVER _JS-DATA @ 2 + R@ _JS-ITER-CELL !
        DUP _JS-C @ 0= IF 0 R@ _JS-PUSH THEN _JS-B @ R> _JS-PC ! EXIT THEN
    _JS-D @ R@ _JS-POP R> _JS-READ-PROPERTY ;
: _JX-DSTEP-VALUE  ( instruction ctx -- )  >R _JS-DATA @ 3 + _JS-V-FALSE SWAP R> _JS-ITER-CELL ! ;
\ The pattern's end closes an iterator that is not done; its handler closes
\ one whose own step did not raise the exception below which it lies.
: _JX-PAT-FINISH  ( instruction ctx -- )
    NIP >R 2 R@ _JS-ITER-CELL @ _JS-V-NULL = IF 0 R> _JS-PUSH EXIT THEN 3 R@ _JS-ITER-CELL @ FALSE R> _JS-CLOSE-ITERATOR ;
: _JX-PAT-THROW-CLOSE  ( instruction ctx -- )
    NIP >R 3 R@ _JS-ITER-CELL @ _JS-V-FALSE <> IF 0 R> _JS-PUSH EXIT THEN 4 R@ _JS-ITER-CELL @ TRUE R> _JS-CLOSE-ITERATOR ;
\ An object pattern's value must be coercible to an object; with a rest
\ property (DATA 1) an empty record goes below it, whose own properties are
\ the keys taken, a number key as its string. Each
\ property's value is GetV of its static key (B) or of the computed key
\ below; DATA counts the cells above the key or value.
: _JX-PAT-OBJECT  ( instruction ctx -- )
    >R R@ _JS-TOP DUP 0= SWAP _JS-V-NULL = OR IF JS-E-TYPE THROW THEN
    _JS-DATA @ IF R@ _JS-POP JS-OBJECT R@ _JS-NODE R@ _JS-PUSH R@ _JS-PUSH THEN R> DROP ;
: _JX-GETV  ( instruction ctx -- )  >R DUP _JS-B @ SWAP _JS-DATA @ 1+ R@ _JS-ITER-CELL @ R> _JS-READ-PROPERTY ;
: _JX-GETV-KEYED  ( instruction ctx -- )
    >R _JS-DATA @ DUP 1+ R@ _JS-ITER-CELL @ SWAP 2 + R@ _JS-ITER-CELL @ R> _JS-READ-PROPERTY ;
: _JX-LIST-KEY  ( instruction ctx -- )
    >R _JS-B @ ?DUP 0= IF R@ _JS-POP THEN DUP _JS-TAG JS-NUMBER = IF R@ _JS-TO-STRING THEN
    0 SWAP 2 R@ _JS-ITER-CELL @ R> _JS-CREATE-DATA ;
\ The rest property's object: CopyDataProperties from the value, without
\ the keys the record holds.
: _JX-OBJ-REST  ( instruction ctx -- )
    >R _JS-DATA @ JS-OBJECT R@ _JS-PLAIN SWAP 0 R@ _JS-COPY-DATA-FN R@ _JS-PUSH-CALLEE
    SWAP R@ _JS-PUSH DUP 4 + R@ _JS-ITER-CELL @ R@ _JS-PUSH 6 + R@ _JS-ITER-CELL @ R@ _JS-PUSH
    3 FALSE R@ _JS-INVOKE R> _JS-SAFEPOINT ;
' _JX-DSTEP-NEXT _JO-DSTEP-NEXT _JS-OP!     ' _JX-DSTEP-DONE _JO-DSTEP-DONE _JS-OP!
' _JX-DSTEP-VALUE _JO-DSTEP-VALUE _JS-OP!   ' _JX-PAT-FINISH _JO-PAT-FINISH _JS-OP!
' _JX-PAT-THROW-CLOSE _JO-PAT-THROW-CLOSE _JS-OP!   ' _JX-PAT-OBJECT _JO-PAT-OBJECT _JS-OP!
' _JX-GETV _JO-GETV _JS-OP!   ' _JX-GETV-KEYED _JO-GETV-KEYED _JS-OP!
' _JX-LIST-KEY _JO-LIST-KEY _JS-OP!   ' _JX-OBJ-REST _JO-OBJ-REST _JS-OP!
