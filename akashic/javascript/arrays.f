\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Arrays: the constructor, Array.prototype and their methods.
PROVIDED akashic-js-arrays
REQUIRE iteration.f

\ Array(len) makes an array of that length, refusing one that is not a
\ uint32; Array(item) and Array(items...) make an array of the items.
: _JN-ARRAY  ( argc construct? fn this ctx -- )
    >R 2DROP DROP JS-ARRAY R@ _JS-PLAIN OVER 1 = IF NIP R@ _JS-POP DUP _JS-TAG JS-NUMBER = IF
            _JS-UNBOX DUP _JS-TO-UINT32 DUP U>F64 ROT F64= 0= IF JS-E-RANGE THROW THEN OVER _JS-DATA !
        ELSE 0 R@ _JS-INDEX-KEY 2 PICK R@ _JS-CREATE-DATA THEN
    ELSE TUCK R@ _JS-TAKE-ELEMENTS THEN R@ _JS-POP-CALLEE R> _JS-PUSH ;
: _JN-IS-ARRAY  ( argc construct? fn this ctx -- )
    >R 1 R@ _JS-ARGS NIP _JS-TAG JS-ARRAY = R> _JS-PUSH-FLAG ;
_JS-NF-CTOR _JS-NF-OWN-OBJECT OR 1 _JS-NATIVE: _JR-ARRAY Array  ' _JN-ARRAY _JR-ARRAY !
0 1 _JS-NATIVE: _JR-A-ISARRAY isArray  ' _JN-IS-ARRAY _JR-A-ISARRAY !

\ Intrinsics for the Array library. Lengths and indices are integers.
: _JI-SYM-SPECIES  ( ctx -- symbol )  >R _JS-RS-SYM-SPECIES S" Symbol.species" R> _JS-WELL-KNOWN-SYMBOL ;
: _JI-SYM-UNSCOPABLES  ( ctx -- symbol )
    >R _JS-RS-SYM-UNSCOPABLES S" Symbol.unscopables" R> _JS-WELL-KNOWN-SYMBOL ;
: _JI-SYM-SPREADABLE  ( ctx -- symbol )
    >R _JS-RS-SYM-SPREADABLE S" Symbol.isConcatSpreadable" R> _JS-WELL-KNOWN-SYMBOL ;
\ ArrayCreate: an array of LENGTH, which may not pass 2^32 - 1.
: _JI-ARRAY-CREATE  ( length ctx -- array )
    >R _JS-UNBOX DUP 0x41F0000000000000 F64< 0= IF JS-E-RANGE THROW THEN
    F64>S JS-ARRAY R> _JS-PLAIN TUCK _JS-DATA ! ;
\ A relative index: a negative one counts back from LEN; the result lies in
\ [0, LEN].
: _JI-RELATIVE  ( n len ctx -- index )  >R _JS-UNBOX F64>S _JS-RELATIVE S>F64 R> _JS-NUM ;
' _JI-SYM-SPECIES 0 _JS-IK-PURE _JS-INTRINSIC: SymbolSpecies
' _JI-SYM-SPREADABLE 0 _JS-IK-PURE _JS-INTRINSIC: SymbolIsConcatSpreadable
' _JI-ARRAY-CREATE 1 _JS-IK-PURE _JS-INTRINSIC: ArrayCreate
' _JI-RELATIVE 2 _JS-IK-PURE _JS-INTRINSIC: RelativeIndex

\ ArraySpeciesCreate: an array, or what the constructor of an original array
\ names through Symbol.species.
2 _JS-HELPER: _JR-H-SPECIES ArraySpeciesCreate
S" (function (originalArray, length) {" JS+
S"   if (!@IsArray(originalArray)) return @ArrayCreate(length);" JS+
S"   var C = originalArray.constructor;" JS+
S"   if (@IsObject(C)) { C = C[@SymbolSpecies()]; if (C === null) C = undefined; }" JS+
S"   if (C === undefined) return @ArrayCreate(length);" JS+
S"   if (!@IsConstructor(C)) throw @TypeError();" JS+
S"   return @Construct(C, length);" JS+
S" })" JS+
\ FlattenIntoArray, with the mapper of flatMap when one is given.
7 _JS-HELPER: _JR-H-FLATTEN FlattenIntoArray
S" (function (target, source, sourceLen, start, depth, mapper, thisArg) {" JS+
S"   var targetIndex = start;" JS+
S"   for (var sourceIndex = 0; sourceIndex < sourceLen; sourceIndex++) {" JS+
S"     if (!(sourceIndex in source)) continue;" JS+
S"     var element = source[sourceIndex];" JS+
S"     if (mapper !== undefined) element = @Call(mapper, thisArg, element, sourceIndex, source);" JS+
S"     if (depth > 0 && @IsArray(element)) {" JS+
S"       var elementLen = @ToLength(+element.length);" JS+
S"       targetIndex = @FlattenIntoArray(target, element, elementLen, targetIndex, depth - 1, undefined, undefined);" JS+
S"     } else {" JS+
S"       if (targetIndex >= 9007199254740991) throw @TypeError();" JS+
S"       @CreateDataProperty(target, targetIndex, element); targetIndex++;" JS+
S"     }" JS+
S"   }" JS+
S"   return targetIndex;" JS+
S" })" JS+
\ SortIndexedProperties: the elements of an array-like, skipping holes unless
\ READ-HOLES is true, in a stable merge sort by SortCompare: undefined last,
\ then the comparator's order, or the order of the elements' strings.
4 _JS-HELPER: _JR-H-SORT SortIndexedProperties
S" (function (obj, len, comparefn, readHoles) {" JS+
S"   var items = @NewList(); var n = 0;" JS+
S"   for (var k = 0; k < len; k++) if (readHoles || k in obj) { items[n] = obj[k]; n++; }" JS+
S"   var buffer = @NewList();" JS+
S"   for (var width = 1; width < n; width = width * 2) {" JS+
S"     for (var lo = 0; lo < n; lo = lo + 2 * width) {" JS+
S"       var mid = lo + width; if (mid > n) mid = n;" JS+
S"       var hi = mid + width; if (hi > n) hi = n;" JS+
S"       var i = lo; var j = mid;" JS+
S"       for (var t = lo; t < hi; t++) {" JS+
S"         var c = -1;" JS+
S"         if (i < mid && j < hi) {" JS+
S"           var x = items[i]; var y = items[j];" JS+
S"           if (x === undefined) { c = 1; if (y === undefined) c = 0; }" JS+
S"           else if (y === undefined) c = -1;" JS+
S"           else if (comparefn !== undefined) { c = +@Call(comparefn, undefined, x, y); if (c !== c) c = 0; }" JS+
S"           else { var xs = @ToString(x); var ys = @ToString(y); c = xs < ys ? -1 : (ys < xs ? 1 : 0); }" JS+
S"         } else if (i >= mid) c = 1;" JS+
S"         if (c <= 0) { buffer[t] = items[i]; i++; } else { buffer[t] = items[j]; j++; }" JS+
S"       }" JS+
S"     }" JS+
S"     var swap = items; items = buffer; buffer = swap;" JS+
S"   }" JS+
S"   return items;" JS+
S" })" JS+

\ Array's own functions.
0 1 _JS-LIBRARY: _JR-A-FROM from
S" (function (items, mapfn, thisArg) {" JS+
S"   var C = this; var mapping = mapfn !== undefined;" JS+
S"   if (mapping && !@IsCallable(mapfn)) throw @TypeError();" JS+
S"   if (items !== undefined && items !== null) {" JS+
S"     var usingIterator = items[@SymbolIterator()];" JS+
S"     if (usingIterator !== undefined && usingIterator !== null) {" JS+
S"       if (!@IsCallable(usingIterator)) throw @TypeError();" JS+
S"       var A = @IsConstructor(C) ? @Construct(C) : @ArrayCreate(0);" JS+
S"       var iterator = @Call(usingIterator, items);" JS+
S"       if (!@IsObject(iterator)) throw @TypeError();" JS+
S"       var nextMethod = iterator.next;" JS+
S"       for (var k = 0; ; k++) {" JS+
S"         var next = @Call(nextMethod, iterator);" JS+
S"         if (!@IsObject(next)) throw @TypeError();" JS+
S"         if (next.done) { A.length = k; return A; }" JS+
S"         var value = next.value;" JS+
S"         try { @CreateDataProperty(A, k, mapping ? @Call(mapfn, thisArg, value, k) : value); }" JS+
S"         catch (e) { @Call(@IteratorCloser(), undefined, iterator, true); throw e; }" JS+
S"       }" JS+
S"     }" JS+
S"   }" JS+
S"   var arrayLike = @ToObject(items);" JS+
S"   var len = @ToLength(+arrayLike.length);" JS+
S"   var A = @IsConstructor(C) ? @Construct(C, len) : @ArrayCreate(len);" JS+
S"   for (var k = 0; k < len; k++) {" JS+
S"     var kValue = arrayLike[k];" JS+
S"     @CreateDataProperty(A, k, mapping ? @Call(mapfn, thisArg, kValue, k) : kValue);" JS+
S"   }" JS+
S"   A.length = len;" JS+
S"   return A;" JS+
S" })" JS+
0 0 _JS-LIBRARY: _JR-A-OF of
S" (function () {" JS+
S"   var len = arguments.length; var C = this;" JS+
S"   var A = @IsConstructor(C) ? @Construct(C, len) : @ArrayCreate(len);" JS+
S"   for (var k = 0; k < len; k++) @CreateDataProperty(A, k, arguments[k]);" JS+
S"   A.length = len;" JS+
S"   return A;" JS+
S" })" JS+
S" get [Symbol.species]" 0 0 _JS-NAMED-LIBRARY: _JR-A-SPECIES
S" (function () { return this; })" JS+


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
\ Array.prototype's methods.
0 1 _JS-LIBRARY: _JR-AP-AT at
S" (function (index) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   var k = @ToInteger(+index); if (k < 0) k = len + k;" JS+
S"   if (k < 0 || k >= len) return undefined;" JS+
S"   return O[k];" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-CONCAT concat
S" (function (item) {" JS+
S"   var O = @ToObject(this); var A = @ArraySpeciesCreate(O, 0); var n = 0;" JS+
S"   var count = arguments.length;" JS+
S"   for (var i = -1; i < count; i++) {" JS+
S"     var E = i < 0 ? O : arguments[i]; var spreadable = false;" JS+
S"     if (@IsObject(E)) {" JS+
S"       var s = E[@SymbolIsConcatSpreadable()];" JS+
S"       if (s !== undefined) spreadable = !!s; else spreadable = @IsArray(E);" JS+
S"     }" JS+
S"     if (spreadable) {" JS+
S"       var len = @ToLength(+E.length);" JS+
S"       if (n + len > 9007199254740991) throw @TypeError();" JS+
S"       for (var k = 0; k < len; k++, n++) if (k in E) @CreateDataProperty(A, n, E[k]);" JS+
S"     } else {" JS+
S"       if (n >= 9007199254740991) throw @TypeError();" JS+
S"       @CreateDataProperty(A, n, E); n++;" JS+
S"     }" JS+
S"   }" JS+
S"   A.length = n;" JS+
S"   return A;" JS+
S" })" JS+
0 2 _JS-LIBRARY: _JR-AP-COPYWITHIN copyWithin
S" (function (target, start, end) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   var to = @RelativeIndex(@ToInteger(+target), len);" JS+
S"   var from = @RelativeIndex(@ToInteger(+start), len);" JS+
S"   var final = len; if (end !== undefined) final = @RelativeIndex(@ToInteger(+end), len);" JS+
S"   var count = final - from; if (len - to < count) count = len - to;" JS+
S"   var direction = 1;" JS+
S"   if (from < to && to < from + count) { direction = -1; from = from + count - 1; to = to + count - 1; }" JS+
S"   for (; count > 0; count--) {" JS+
S"     if (from in O) O[to] = O[from]; else delete O[to];" JS+
S"     from = from + direction; to = to + direction;" JS+
S"   }" JS+
S"   return O;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-EVERY every
S" (function (callbackfn, thisArg) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (!@IsCallable(callbackfn)) throw @TypeError();" JS+
S"   for (var k = 0; k < len; k++)" JS+
S"     if (k in O && !@Call(callbackfn, thisArg, O[k], k, O)) return false;" JS+
S"   return true;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-FILL fill
S" (function (value, start, end) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   var k = @RelativeIndex(@ToInteger(+start), len);" JS+
S"   var final = len; if (end !== undefined) final = @RelativeIndex(@ToInteger(+end), len);" JS+
S"   for (; k < final; k++) O[k] = value;" JS+
S"   return O;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-FILTER filter
S" (function (callbackfn, thisArg) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (!@IsCallable(callbackfn)) throw @TypeError();" JS+
S"   var A = @ArraySpeciesCreate(O, 0); var to = 0;" JS+
S"   for (var k = 0; k < len; k++) {" JS+
S"     if (!(k in O)) continue;" JS+
S"     var kValue = O[k];" JS+
S"     if (@Call(callbackfn, thisArg, kValue, k, O)) { @CreateDataProperty(A, to, kValue); to++; }" JS+
S"   }" JS+
S"   return A;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-FIND find
S" (function (predicate, thisArg) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (!@IsCallable(predicate)) throw @TypeError();" JS+
S"   for (var k = 0; k < len; k++) { var kValue = O[k]; if (@Call(predicate, thisArg, kValue, k, O)) return kValue; }" JS+
S"   return undefined;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-FINDINDEX findIndex
S" (function (predicate, thisArg) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (!@IsCallable(predicate)) throw @TypeError();" JS+
S"   for (var k = 0; k < len; k++) if (@Call(predicate, thisArg, O[k], k, O)) return k;" JS+
S"   return -1;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-FINDLAST findLast
S" (function (predicate, thisArg) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (!@IsCallable(predicate)) throw @TypeError();" JS+
S"   for (var k = len - 1; k >= 0; k--) { var kValue = O[k]; if (@Call(predicate, thisArg, kValue, k, O)) return kValue; }" JS+
S"   return undefined;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-FINDLASTINDEX findLastIndex
S" (function (predicate, thisArg) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (!@IsCallable(predicate)) throw @TypeError();" JS+
S"   for (var k = len - 1; k >= 0; k--) if (@Call(predicate, thisArg, O[k], k, O)) return k;" JS+
S"   return -1;" JS+
S" })" JS+
0 0 _JS-LIBRARY: _JR-AP-FLAT flat
S" (function (depth) {" JS+
S"   var O = @ToObject(this); var sourceLen = @ToLength(+O.length);" JS+
S"   var depthNum = 1;" JS+
S"   if (depth !== undefined) { depthNum = @ToInteger(+depth); if (depthNum < 0) depthNum = 0; }" JS+
S"   var A = @ArraySpeciesCreate(O, 0);" JS+
S"   @FlattenIntoArray(A, O, sourceLen, 0, depthNum, undefined, undefined);" JS+
S"   return A;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-FLATMAP flatMap
S" (function (mapperFunction, thisArg) {" JS+
S"   var O = @ToObject(this); var sourceLen = @ToLength(+O.length);" JS+
S"   if (!@IsCallable(mapperFunction)) throw @TypeError();" JS+
S"   var A = @ArraySpeciesCreate(O, 0);" JS+
S"   @FlattenIntoArray(A, O, sourceLen, 0, 1, mapperFunction, thisArg);" JS+
S"   return A;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-FOREACH forEach
S" (function (callbackfn, thisArg) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (!@IsCallable(callbackfn)) throw @TypeError();" JS+
S"   for (var k = 0; k < len; k++) if (k in O) @Call(callbackfn, thisArg, O[k], k, O);" JS+
S"   return undefined;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-INCLUDES includes
S" (function (searchElement, fromIndex) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (len === 0) return false;" JS+
S"   var n = @ToInteger(+fromIndex);" JS+
S"   if (n === Infinity) return false;" JS+
S"   var k = @RelativeIndex(n, len);" JS+
S"   for (; k < len; k++) {" JS+
S"     var elementK = O[k];" JS+
S"     if (elementK === searchElement || (elementK !== elementK && searchElement !== searchElement)) return true;" JS+
S"   }" JS+
S"   return false;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-INDEXOF indexOf
S" (function (searchElement, fromIndex) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (len === 0) return -1;" JS+
S"   var n = @ToInteger(+fromIndex);" JS+
S"   if (n === Infinity) return -1;" JS+
S"   for (var k = @RelativeIndex(n, len); k < len; k++) if (k in O && O[k] === searchElement) return k;" JS+
S"   return -1;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-LASTINDEXOF lastIndexOf
S" (function (searchElement, fromIndex) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (len === 0) return -1;" JS+
S"   var n = arguments.length > 1 ? @ToInteger(+fromIndex) : len - 1;" JS+
S"   if (n === -Infinity) return -1;" JS+
S"   var k = n >= 0 ? (n < len - 1 ? n : len - 1) : len + n;" JS+
S"   for (; k >= 0; k--) if (k in O && O[k] === searchElement) return k;" JS+
S"   return -1;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-MAP map
S" (function (callbackfn, thisArg) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (!@IsCallable(callbackfn)) throw @TypeError();" JS+
S"   var A = @ArraySpeciesCreate(O, len);" JS+
S"   for (var k = 0; k < len; k++)" JS+
S"     if (k in O) @CreateDataProperty(A, k, @Call(callbackfn, thisArg, O[k], k, O));" JS+
S"   return A;" JS+
S" })" JS+
0 0 _JS-LIBRARY: _JR-AP-POP pop
S" (function () {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (len === 0) { O.length = 0; return undefined; }" JS+
S"   var newLen = len - 1; var element = O[newLen];" JS+
S"   delete O[newLen]; O.length = newLen;" JS+
S"   return element;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-REDUCE reduce
S" (function (callbackfn, initialValue) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (!@IsCallable(callbackfn)) throw @TypeError();" JS+
S"   var k = 0; var accumulator;" JS+
S"   if (arguments.length > 1) accumulator = initialValue;" JS+
S"   else {" JS+
S"     var kPresent = false;" JS+
S"     for (; !kPresent && k < len; k++) { kPresent = k in O; if (kPresent) accumulator = O[k]; }" JS+
S"     if (!kPresent) throw @TypeError();" JS+
S"   }" JS+
S"   for (; k < len; k++) if (k in O) accumulator = @Call(callbackfn, undefined, accumulator, O[k], k, O);" JS+
S"   return accumulator;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-REDUCERIGHT reduceRight
S" (function (callbackfn, initialValue) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (!@IsCallable(callbackfn)) throw @TypeError();" JS+
S"   var k = len - 1; var accumulator;" JS+
S"   if (arguments.length > 1) accumulator = initialValue;" JS+
S"   else {" JS+
S"     var kPresent = false;" JS+
S"     for (; !kPresent && k >= 0; k--) { kPresent = k in O; if (kPresent) accumulator = O[k]; }" JS+
S"     if (!kPresent) throw @TypeError();" JS+
S"   }" JS+
S"   for (; k >= 0; k--) if (k in O) accumulator = @Call(callbackfn, undefined, accumulator, O[k], k, O);" JS+
S"   return accumulator;" JS+
S" })" JS+
0 0 _JS-LIBRARY: _JR-AP-REVERSE reverse
S" (function () {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   var middle = (len - len % 2) / 2;" JS+
S"   for (var lower = 0; lower !== middle; lower++) {" JS+
S"     var upper = len - lower - 1; var lowerValue; var upperValue;" JS+
S"     var lowerExists = lower in O; if (lowerExists) lowerValue = O[lower];" JS+
S"     var upperExists = upper in O; if (upperExists) upperValue = O[upper];" JS+
S"     if (lowerExists && upperExists) { O[lower] = upperValue; O[upper] = lowerValue; }" JS+
S"     else if (upperExists) { O[lower] = upperValue; delete O[upper]; }" JS+
S"     else if (lowerExists) { delete O[lower]; O[upper] = lowerValue; }" JS+
S"   }" JS+
S"   return O;" JS+
S" })" JS+
0 0 _JS-LIBRARY: _JR-AP-SHIFT shift
S" (function () {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (len === 0) { O.length = 0; return undefined; }" JS+
S"   var first = O[0];" JS+
S"   for (var k = 1; k < len; k++) { if (k in O) O[k - 1] = O[k]; else delete O[k - 1]; }" JS+
S"   delete O[len - 1]; O.length = len - 1;" JS+
S"   return first;" JS+
S" })" JS+
0 2 _JS-LIBRARY: _JR-AP-SLICE slice
S" (function (start, end) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   var k = @RelativeIndex(@ToInteger(+start), len);" JS+
S"   var final = len; if (end !== undefined) final = @RelativeIndex(@ToInteger(+end), len);" JS+
S"   var count = final - k; if (count < 0) count = 0;" JS+
S"   var A = @ArraySpeciesCreate(O, count); var n = 0;" JS+
S"   for (; k < final; k++, n++) if (k in O) @CreateDataProperty(A, n, O[k]);" JS+
S"   A.length = n;" JS+
S"   return A;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-SOME some
S" (function (callbackfn, thisArg) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   if (!@IsCallable(callbackfn)) throw @TypeError();" JS+
S"   for (var k = 0; k < len; k++)" JS+
S"     if (k in O && @Call(callbackfn, thisArg, O[k], k, O)) return true;" JS+
S"   return false;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-SORT sort
S" (function (comparefn) {" JS+
S"   if (comparefn !== undefined && !@IsCallable(comparefn)) throw @TypeError();" JS+
S"   var obj = @ToObject(this); var len = @ToLength(+obj.length);" JS+
S"   var sortedList = @SortIndexedProperties(obj, len, comparefn, false);" JS+
S"   var itemCount = sortedList.length; var j = 0;" JS+
S"   for (; j < itemCount; j++) obj[j] = sortedList[j];" JS+
S"   for (; j < len; j++) delete obj[j];" JS+
S"   return obj;" JS+
S" })" JS+
0 2 _JS-LIBRARY: _JR-AP-SPLICE splice
S" (function (start, deleteCount) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   var actualStart = @RelativeIndex(@ToInteger(+start), len);" JS+
S"   var argCount = arguments.length; var itemCount = argCount > 2 ? argCount - 2 : 0;" JS+
S"   var actualSkipCount = 0;" JS+
S"   if (argCount === 1) actualSkipCount = len - actualStart;" JS+
S"   else if (argCount > 1) {" JS+
S"     actualSkipCount = @ToInteger(+deleteCount);" JS+
S"     if (actualSkipCount < 0) actualSkipCount = 0;" JS+
S"     if (actualSkipCount > len - actualStart) actualSkipCount = len - actualStart;" JS+
S"   }" JS+
S"   if (len + itemCount - actualSkipCount > 9007199254740991) throw @TypeError();" JS+
S"   var A = @ArraySpeciesCreate(O, actualSkipCount); var k;" JS+
S"   for (k = 0; k < actualSkipCount; k++)" JS+
S"     if (actualStart + k in O) @CreateDataProperty(A, k, O[actualStart + k]);" JS+
S"   A.length = actualSkipCount;" JS+
S"   if (itemCount < actualSkipCount) {" JS+
S"     for (k = actualStart; k < len - actualSkipCount; k++) {" JS+
S"       if (k + actualSkipCount in O) O[k + itemCount] = O[k + actualSkipCount];" JS+
S"       else delete O[k + itemCount];" JS+
S"     }" JS+
S"     for (k = len; k > len - actualSkipCount + itemCount; k--) delete O[k - 1];" JS+
S"   } else if (itemCount > actualSkipCount) {" JS+
S"     for (k = len - actualSkipCount; k > actualStart; k--) {" JS+
S"       if (k + actualSkipCount - 1 in O) O[k + itemCount - 1] = O[k + actualSkipCount - 1];" JS+
S"       else delete O[k + itemCount - 1];" JS+
S"     }" JS+
S"   }" JS+
S"   for (k = 0; k < itemCount; k++) O[actualStart + k] = arguments[k + 2];" JS+
S"   O.length = len - actualSkipCount + itemCount;" JS+
S"   return A;" JS+
S" })" JS+
0 0 _JS-LIBRARY: _JR-AP-TOLOCALESTRING toLocaleString
S" (function () {" JS+
S"   var array = @ToObject(this); var len = @ToLength(+array.length); var R = '';" JS+
S"   for (var k = 0; k < len; k++) {" JS+
S"     if (k > 0) R = R + ',';" JS+
S"     var nextElement = array[k];" JS+
S"     if (nextElement !== undefined && nextElement !== null)" JS+
S"       R = R + @ToString(@Call(nextElement.toLocaleString, nextElement));" JS+
S"   }" JS+
S"   return R;" JS+
S" })" JS+
0 0 _JS-LIBRARY: _JR-AP-TOREVERSED toReversed
S" (function () {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   var A = @ArrayCreate(len);" JS+
S"   for (var k = 0; k < len; k++) @CreateDataProperty(A, k, O[len - k - 1]);" JS+
S"   return A;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-TOSORTED toSorted
S" (function (comparefn) {" JS+
S"   if (comparefn !== undefined && !@IsCallable(comparefn)) throw @TypeError();" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   var A = @ArrayCreate(len);" JS+
S"   var sortedList = @SortIndexedProperties(O, len, comparefn, true);" JS+
S"   for (var j = 0; j < len; j++) @CreateDataProperty(A, j, sortedList[j]);" JS+
S"   return A;" JS+
S" })" JS+
0 2 _JS-LIBRARY: _JR-AP-TOSPLICED toSpliced
S" (function (start, skipCount) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   var actualStart = @RelativeIndex(@ToInteger(+start), len);" JS+
S"   var argCount = arguments.length; var insertCount = argCount > 2 ? argCount - 2 : 0;" JS+
S"   var actualSkipCount = 0;" JS+
S"   if (argCount === 1) actualSkipCount = len - actualStart;" JS+
S"   else if (argCount > 1) {" JS+
S"     actualSkipCount = @ToInteger(+skipCount);" JS+
S"     if (actualSkipCount < 0) actualSkipCount = 0;" JS+
S"     if (actualSkipCount > len - actualStart) actualSkipCount = len - actualStart;" JS+
S"   }" JS+
S"   var newLen = len + insertCount - actualSkipCount;" JS+
S"   if (newLen > 9007199254740991) throw @TypeError();" JS+
S"   var A = @ArrayCreate(newLen); var i = 0; var r = actualStart + actualSkipCount;" JS+
S"   for (; i < actualStart; i++) @CreateDataProperty(A, i, O[i]);" JS+
S"   for (var j = 0; j < insertCount; j++, i++) @CreateDataProperty(A, i, arguments[j + 2]);" JS+
S"   for (; i < newLen; i++, r++) @CreateDataProperty(A, i, O[r]);" JS+
S"   return A;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-AP-UNSHIFT unshift
S" (function (item) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length); var argCount = arguments.length;" JS+
S"   if (argCount > 0) {" JS+
S"     if (len + argCount > 9007199254740991) throw @TypeError();" JS+
S"     for (var k = len; k > 0; k--) {" JS+
S"       if (k - 1 in O) O[k + argCount - 1] = O[k - 1]; else delete O[k + argCount - 1];" JS+
S"     }" JS+
S"     for (var j = 0; j < argCount; j++) O[j] = arguments[j];" JS+
S"   }" JS+
S"   O.length = len + argCount;" JS+
S"   return len + argCount;" JS+
S" })" JS+
0 2 _JS-LIBRARY: _JR-AP-WITH with
S" (function (index, value) {" JS+
S"   var O = @ToObject(this); var len = @ToLength(+O.length);" JS+
S"   var actualIndex = @ToInteger(+index); if (actualIndex < 0) actualIndex = len + actualIndex;" JS+
S"   if (actualIndex >= len || actualIndex < 0) throw @RangeError();" JS+
S"   var A = @ArrayCreate(len);" JS+
S"   for (var k = 0; k < len; k++) @CreateDataProperty(A, k, k === actualIndex ? value : O[k]);" JS+
S"   return A;" JS+
S" })" JS+

\ Array.prototype's Symbol.unscopables names the methods a with statement
\ must not find, in an object without a prototype.
: _JS-WORD-LENGTH  ( addr len -- n )
    DUP 0 ?DO OVER I + C@ BL = IF 2DROP I UNLOOP EXIT THEN LOOP NIP ;
: _JS-UNSCOPABLES  ( ctx -- object )
    >R JS-OBJECT R@ _JS-NODE
    S" at copyWithin entries fill find findIndex findLast findLastIndex flat flatMap includes keys toReversed toSorted toSpliced values"
    BEGIN DUP 0> WHILE
        2DUP _JS-WORD-LENGTH 2 PICK OVER R@ _JS-COPY-NAME _JS-V-TRUE SWAP 5 PICK R@ _JS-LITERAL-PROP!
        1+ TUCK - >R + R>
    REPEAT 2DROP R> DROP ;
\ A getter-only accessor property, configurable and not enumerable.
: _JS-GETTER-PROP  ( getter key object ctx -- )
    >R _JS-D _JS-ACCESSOR 2 OR _JS-NONENUM OR SWAP R> _JS-ADD-ENTRY _JS-D ! ;

CREATE _JS-ARRAY-STATICS  _JR-A-FROM , _JR-A-ISARRAY , _JR-A-OF , 0 ,
CREATE _JS-ARRAY-PROTO-METHODS
    _JR-AP-AT , _JR-AP-CONCAT , _JR-AP-COPYWITHIN , _JR-AP-ENTRIES , _JR-AP-EVERY , _JR-AP-FILL , _JR-AP-FILTER ,
    _JR-AP-FIND , _JR-AP-FINDINDEX , _JR-AP-FINDLAST , _JR-AP-FINDLASTINDEX , _JR-AP-FLAT ,
    _JR-AP-FLATMAP , _JR-AP-FOREACH , _JR-AP-INCLUDES , _JR-AP-INDEXOF , _JR-AP-JOIN , _JR-AP-KEYS ,
    _JR-AP-LASTINDEXOF , _JR-AP-MAP , _JR-AP-POP , _JR-AP-PUSH , _JR-AP-REDUCE , _JR-AP-REDUCERIGHT ,
    _JR-AP-REVERSE , _JR-AP-SHIFT , _JR-AP-SLICE , _JR-AP-SOME , _JR-AP-SORT , _JR-AP-SPLICE ,
    _JR-AP-TOLOCALESTRING , _JR-AP-TOREVERSED , _JR-AP-TOSORTED , _JR-AP-TOSPLICED , _JR-AP-TOSTRING ,
    _JR-AP-UNSHIFT , _JR-AP-WITH , 0 ,
\ Array.prototype is itself an array. It and the constructor are made the first
\ time a context needs either. Array's Symbol.species getter is an accessor, so
\ from then on the context looks for a setter before each property write.
: _JS-MAKE-ARRAY  ( ctx -- proto )
    >R JS-ARRAY R@ _JS-NODE R@ _JS-OBJECT-PROTO OVER _JS-E ! DUP _JS-RS-ARRAY-PROTO R@ _JS-REALM-SLOT !
    _JR-ARRAY R@ _JS-NATIVE-FUNCTION SWAP R@ _JS-LINK-PROTO
    DUP _JS-ARRAY-PROTO-METHODS R@ _JS-METHODS DUP R@ _JS-ARRAY-VALUES!
    R@ _JS-UNSCOPABLES R@ _JI-SYM-UNSCOPABLES ROT TRUE R@ _JS-READONLY-PROP
    DUP _JS-ARRAY-STATICS R@ _JS-METHODS
    _JR-A-SPECIES R@ _JS-NATIVE-FUNCTION R@ _JI-SYM-SPECIES 2 PICK R@ _JS-GETTER-PROP
    JS-ARRAY R@ _JS-CTOR-SLOT !
    _JS-RS-ARRAY-PROTO R> _JS-REALM-SLOT @ ;
' _JS-MAKE-ARRAY _JS-MAKE-ARRAY-PROTO !
: _JS-G-ARRAY  ( ctx -- ctor )  DUP _JS-ARRAY-PROTO DROP JS-ARRAY SWAP _JS-CTOR-SLOT @ ;
' _JS-G-ARRAY _JS-GLOBAL: Array
