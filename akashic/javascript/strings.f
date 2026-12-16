\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Strings: String.prototype's methods and String's own functions.
PROVIDED akashic-js-strings
REQUIRE math.f

\ Code units. A string's units start after its header, two bytes each.
: _JS-UNIT@  ( index str -- unit )  _JS-HEADER + SWAP 2* + W@ ;
: _JS-NEW-UNITS  ( n ctx -- str )  SWAP 2* SWAP _JS-STRING-SPACE ;
\ ToIntegerOrInfinity results, as binary64 bits, clamped to [0, LEN]; a
\ relative index counts back from LEN when it is negative.
: _JS-CLAMP-BITS  ( bits len -- u )
    SWAP DUP 0< IF 2DROP 0 EXIT THEN OVER S>F64 OVER F64< IF DROP EXIT THEN F64>S NIP ;
: _JS-CLAMP  ( number len -- u )  SWAP _JS-UNBOX SWAP _JS-CLAMP-BITS ;
: _JS-RELATIVE  ( number len -- u )
    SWAP _JS-UNBOX DUP 0< IF 0x7FFFFFFFFFFFFFFF AND OVER _JS-CLAMP-BITS - ELSE SWAP _JS-CLAMP-BITS THEN ;
\ The unit a position names, or -1 when the position lies outside the string.
: _JS-POSITION-BITS  ( str bits -- index|-1 )
    DUP 0< IF 2DROP -1 EXIT THEN SWAP _JS-DATA @ 2/ S>F64 OVER SWAP F64< IF F64>S ELSE DROP -1 THEN ;
: _JS-POSITION  ( str number -- index|-1 )  _JS-UNBOX _JS-POSITION-BITS ;
\ The units of S from FROM up to TO; S itself when that is all of it.
: _JS-SUBSTRING  ( S from to ctx -- str )
    >R OVER - DUP 0> 0= IF 2DROP DROP R> _JS-EMPTY-STRING EXIT THEN
    2 PICK _JS-DATA @ 2/ OVER = IF 2DROP R> DROP EXIT THEN
    DUP R> _JS-NEW-UNITS >R ROT _JS-HEADER + ROT 2* + R@ _JS-HEADER + ROT 2* CMOVE R> ;
\ StringIndexOf: the first index from FROM at which P occurs in S, or -1.
: _JS-STRING-FIND  ( S P from -- index|-1 )
    >R OVER _JS-DATA @ OVER _JS-DATA @ - 2/ DUP R@ < IF 2DROP DROP R> DROP -1 EXIT THEN
    OVER _JS-DATA @ 0= IF 2DROP DROP R> EXIT THEN
    1+ R> ?DO
        OVER _JS-HEADER + I 2* + DUP W@ 2 PICK _JS-HEADER + W@ = IF
            OVER _JS-TEXT TUCK COMPARE 0= IF 2DROP I UNLOOP EXIT THEN ELSE DROP THEN
    LOOP 2DROP -1 ;
\ The last index at or before FROM at which P occurs in S, or -1.
: _JS-STRING-FIND-BACK  ( S P from -- index|-1 )
    >R OVER _JS-DATA @ OVER _JS-DATA @ - 2/ R> MIN
    BEGIN DUP 0< 0= WHILE
        2 PICK _JS-HEADER + OVER 2* + 2 PICK _JS-TEXT TUCK COMPARE 0= IF NIP NIP EXIT THEN 1-
    REPEAT DROP 2DROP -1 ;
\ Whether P occurs in S at index AT.
: _JS-MATCHES-AT?  ( S P at -- flag )
    >R OVER _JS-DATA @ 2/ OVER _JS-DATA @ 2/ R@ + < IF 2DROP R> DROP FALSE EXIT THEN
    SWAP _JS-HEADER + R> 2* + SWAP _JS-TEXT TUCK COMPARE 0= ;
\ The code point at INDEX, joining a lead surrogate with the trail after it.
: _JS-CODE-POINT  ( index S -- cp )
    2DUP _JS-UNIT@ DUP UTF16-HIGH? 0= IF NIP NIP EXIT THEN
    -ROT SWAP 1+ TUCK OVER _JS-DATA @ 2/ < 0= IF 2DROP EXIT THEN
    _JS-UNIT@ 2DUP UTF16-PAIR? IF UTF16-JOIN ELSE DROP THEN ;
\ The index of the first surrogate at or after FROM that is not one of a
\ pair, or -1.
: _JS-LONE-SURROGATE  ( S from -- index|-1 )
    BEGIN 2DUP SWAP _JS-DATA @ 2/ < WHILE
        2DUP SWAP _JS-UNIT@ DUP UTF16-LOW? IF DROP NIP EXIT THEN
        UTF16-HIGH? IF
            1+ 2DUP SWAP _JS-DATA @ 2/ < IF 2DUP SWAP _JS-UNIT@ UTF16-LOW? ELSE FALSE THEN
            0= IF NIP 1- EXIT THEN THEN
        1+
    REPEAT 2DROP -1 ;
\ Fill BYTES at ADDR by doubling the FILLED bytes already at its start.
: _JS-DOUBLE-FILL  ( addr bytes filled -- )
    BEGIN 2DUP > WHILE 2DUP - OVER MIN >R 2 PICK DUP 2 PICK + R@ CMOVE R> + REPEAT 2DROP DROP ;
\ FILL repeated and cut to N units.
: _JS-FILLER  ( fill n ctx -- str )
    OVER SWAP _JS-NEW-UNITS >R 2* SWAP _JS-TEXT 2 PICK MIN R@ _JS-HEADER + SWAP DUP >R CMOVE
    R> R@ _JS-HEADER + -ROT _JS-DOUBLE-FILL R> ;
\ A string longer than 2^40 units can never fit a context's budget.
0x10000000000 CONSTANT _JS-MAX-UNITS

\ Case mapping covers ASCII and Latin-1 and keeps every other unit, since
\ the engine has no Unicode case tables. Upper case maps sharp s to SS.
: _JS-LOWER  ( unit -- unit' )
    DUP [CHAR] A [CHAR] Z 1+ WITHIN IF 32 + EXIT THEN
    DUP 0xC0 0xDF WITHIN OVER 0xD7 <> AND IF 32 + THEN ;
: _JS-UPPER  ( unit -- unit' )
    DUP [CHAR] a [CHAR] z 1+ WITHIN IF 32 - EXIT THEN
    DUP 0xE0 0xFF WITHIN OVER 0xF7 <> AND IF 32 - EXIT THEN
    DUP 0xFF = IF DROP 0x178 EXIT THEN DUP 0xB5 = IF DROP 0x39C THEN ;
: _JS-CASE  ( unit upper? -- unit' )  IF _JS-UPPER ELSE _JS-LOWER THEN ;
\ The index of the first unit that the mapping changes, or -1.
: _JS-FIRST-CHANGE  ( S upper? -- index|-1 )
    SWAP _JS-TEXT 2/ 0 ?DO DUP I 2* + W@ DUP 3 PICK _JS-CASE <> IF 2DROP I UNLOOP EXIT THEN LOOP
    2DROP -1 ;
: _JS-SHARP-S  ( S -- n )  0 SWAP _JS-TEXT 2/ 0 ?DO DUP I 2* + W@ 0xDF = IF SWAP 1+ SWAP THEN LOOP DROP ;

\ Kernels of the converting natives below.
: _JK-AT  ( S index ctx -- value )
    >R _JS-UNBOX DUP 0< IF OVER _JS-DATA @ 2/ S>F64 F64+ THEN OVER SWAP _JS-POSITION-BITS
    DUP 0< IF 2DROP R> DROP 0 EXIT THEN SWAP R> _JS-STRING-UNIT ;
: _JK-CHAR-AT  ( S pos ctx -- str )
    >R OVER SWAP _JS-POSITION DUP 0< IF 2DROP R> _JS-EMPTY-STRING EXIT THEN SWAP R> _JS-STRING-UNIT ;
: _JK-CHAR-CODE-AT  ( S pos ctx -- number )
    >R OVER SWAP _JS-POSITION DUP 0< IF 2DROP _JS-QNAN ELSE SWAP _JS-UNIT@ S>F64 THEN R> _JS-NUM ;
: _JK-CODE-POINT-AT  ( S pos ctx -- value )
    >R OVER SWAP _JS-POSITION DUP 0< IF 2DROP R> DROP 0 EXIT THEN SWAP _JS-CODE-POINT S>F64 R> _JS-NUM ;
: _JK-CONCAT  ( argc ctx -- str )
    2DUP _JS-ARGS-BASE DUP 2 CELLS - @ 3 ROLL 0 ?DO OVER I CELLS + @ 3 PICK _JS-STRING+ LOOP NIP NIP ;
: _JK-INDEX-OF  ( S search pos ctx -- number )
    >R 2 PICK _JS-DATA @ 2/ _JS-CLAMP _JS-STRING-FIND S>F64 R> _JS-NUM ;
: _JK-LAST-INDEX-OF  ( S search pos ctx -- number )
    >R _JS-UNBOX DUP _JS-NAN? IF DROP _JS-F64-INF ELSE _JS-INTEGER THEN
    2 PICK _JS-DATA @ 2/ _JS-CLAMP-BITS _JS-STRING-FIND-BACK S>F64 R> _JS-NUM ;
: _JK-IS-WELL-FORMED  ( S ctx -- flag )  >R 0 _JS-LONE-SURROGATE 0< R> _JS-BOOL ;
\ localeCompare orders strings by their code units.
: _JK-LOCALE-COMPARE  ( S that ctx -- number )
    >R _JS-STR-CMP DUP 0< IF DROP -1 ELSE 0<> 1 AND THEN S>F64 R> _JS-NUM ;
\ normalize(form) accepts the four forms. ASCII text is the same in every
\ form and Latin-1 text in NFC; other text needs the Unicode normalization
\ tables the engine does not have, so the evaluation ends unsupported.
: _JS-FORM?  ( form -- flag )
    DUP S" NFC" _JS-SPELLS? OVER S" NFD" _JS-SPELLS? OR OVER S" NFKC" _JS-SPELLS? OR
    SWAP S" NFKD" _JS-SPELLS? OR ;
: _JS-MAX-UNIT  ( S -- max )  0 SWAP _JS-TEXT 2/ 0 ?DO DUP I 2* + W@ ROT MAX SWAP LOOP DROP ;
: _JK-NORMALIZE  ( S form ctx -- str )
    DROP DUP IF DUP _JS-FORM? 0= IF JS-E-RANGE THROW THEN THEN
    OVER _JS-MAX-UNIT DUP 0x80 < IF 2DROP EXIT THEN 0x100 < IF
        DUP 0= IF DROP EXIT THEN S" NFC" _JS-SPELLS? IF EXIT THEN
    ELSE DROP THEN JS-E-UNSUPPORTED THROW ;
: _JK-REPEAT  ( S count ctx -- str )
    >R _JS-UNBOX DUP 0< OVER _JS-F64-INF = OR IF JS-E-RANGE THROW THEN F64>S
    OVER _JS-DATA @ 2/ OVER 0= OVER 0= OR IF 2DROP DROP R> _JS-EMPTY-STRING EXIT THEN
    2DUP _JS-MAX-UNITS SWAP / > IF JS-E-MEMORY THROW THEN
    * R> _JS-NEW-UNITS SWAP _JS-TEXT 2 PICK _JS-HEADER + SWAP DUP >R CMOVE
    DUP _JS-HEADER + OVER _JS-DATA @ R> _JS-DOUBLE-FILL ;
: _JK-SLICE  ( S start end ctx -- str )
    >R 2 PICK _JS-DATA @ 2/ >R ?DUP IF R@ _JS-RELATIVE ELSE R@ THEN
    SWAP R> _JS-RELATIVE SWAP R> _JS-SUBSTRING ;
: _JK-SUBSTRING  ( S start end ctx -- str )
    >R 2 PICK _JS-DATA @ 2/ >R ?DUP IF R@ _JS-CLAMP ELSE R@ THEN
    SWAP R> _JS-CLAMP 2DUP MIN -ROT MAX R> _JS-SUBSTRING ;
\ substr(start, length) belongs to the web compatibility annex.
: _JK-SUBSTR  ( S start length ctx -- str )
    >R 2 PICK _JS-DATA @ 2/ >R SWAP R@ _JS-RELATIVE SWAP
    ?DUP IF R@ _JS-CLAMP ELSE R@ THEN OVER + R> MIN R> _JS-SUBSTRING ;
: _JK-TO-LOWER  ( S ctx -- str )
    >R DUP FALSE _JS-FIRST-CHANGE 0< IF R> DROP EXIT THEN
    DUP _JS-DATA @ 2/ R> _JS-NEW-UNITS SWAP _JS-TEXT 2/ 0 ?DO
        DUP I 2* + W@ _JS-LOWER 2 PICK _JS-HEADER + I 2* + W! LOOP DROP ;
: _JK-TO-UPPER  ( S ctx -- str )
    >R DUP _JS-SHARP-S OVER TRUE _JS-FIRST-CHANGE 0< OVER 0= AND IF DROP R> DROP EXIT THEN
    OVER _JS-DATA @ 2/ + R> _JS-NEW-UNITS TUCK _JS-HEADER + SWAP _JS-TEXT 2/ 0 ?DO
        DUP I 2* + W@ DUP 0xDF = IF DROP [CHAR] S 2 PICK W! SWAP 2 + SWAP [CHAR] S ELSE _JS-UPPER THEN
        2 PICK W! SWAP 2 + SWAP
    LOOP 2DROP ;
: _JK-TO-WELL-FORMED  ( S ctx -- str )
    >R DUP 0 _JS-LONE-SURROGATE DUP 0< IF DROP R> DROP EXIT THEN
    OVER _JS-DATA @ 2/ R> _JS-NEW-UNITS 2 PICK _JS-TEXT 2 PICK _JS-HEADER + SWAP CMOVE
    SWAP BEGIN DUP 0< 0= WHILE
        0xFFFD OVER 2* 3 PICK _JS-HEADER + + W! 1+ 2 PICK SWAP _JS-LONE-SURROGATE
    REPEAT DROP NIP ;
: _JS-TRIMMED  ( S addr bytes ctx -- str )
    >R SWAP 2 PICK _JS-HEADER + - 2/ TUCK SWAP 2/ + R> _JS-SUBSTRING ;
: _JK-TRIM  ( S ctx -- str )  >R DUP _JS-TEXT _JS-TRIM-SPACE R> _JS-TRIMMED ;
: _JK-TRIM-START  ( S ctx -- str )  >R DUP _JS-TEXT _JS-TRIM-LEAD R> _JS-TRIMMED ;
: _JK-TRIM-END  ( S ctx -- str )  >R DUP _JS-TEXT _JS-TRIM-TAIL R> _JS-TRIMMED ;
: _JK-FROM-CHAR-CODE  ( argc ctx -- str )
    2DUP _JS-ARGS-BASE >R OVER SWAP _JS-NEW-UNITS SWAP R> SWAP 0 ?DO
        DUP I CELLS + @ _JS-UNBOX _JS-TO-UINT32 0xFFFF AND 2 PICK _JS-HEADER + I 2* + W! LOOP DROP ;
: _JS-CP-UNITS  ( cp -- n )  0xFFFF > IF 2 ELSE 1 THEN ;
: _JS-PUT-CP  ( dst cp -- dst' )
    DUP 0xFFFF > IF UTF16-SPLIT ROT TUCK 2 + W! TUCK W! 4 + EXIT THEN OVER W! 2 + ;
: _JK-FROM-CODE-POINT  ( argc ctx -- str )
    >R DUP R@ _JS-ARGS-BASE SWAP 0 OVER 0 ?DO 2 PICK I CELLS + @ _JS-UNBOX F64>S _JS-CP-UNITS + LOOP
    R> _JS-NEW-UNITS DUP _JS-HEADER + 2SWAP 0 ?DO
        DUP I CELLS + @ _JS-UNBOX F64>S ROT SWAP _JS-PUT-CP SWAP LOOP 2DROP ;

\ String.prototype's methods whose arguments need only conversions.
' _JK-AT 1 _JS-CONVERTING: _JR-SP-AT at VTI
' _JK-CHAR-AT 1 _JS-CONVERTING: _JR-SP-CHARAT charAt VTI
' _JK-CHAR-CODE-AT 1 _JS-CONVERTING: _JR-SP-CHARCODEAT charCodeAt VTI
' _JK-CODE-POINT-AT 1 _JS-CONVERTING: _JR-SP-CODEPOINTAT codePointAt VTI
' _JK-CONCAT 1 _JS-CONVERTING: _JR-SP-CONCAT concat VTS*
' _JK-INDEX-OF 1 _JS-CONVERTING: _JR-SP-INDEXOF indexOf VTSI
' _JK-IS-WELL-FORMED 0 _JS-CONVERTING: _JR-SP-ISWELLFORMED isWellFormed VT
' _JK-LAST-INDEX-OF 1 _JS-CONVERTING: _JR-SP-LASTINDEXOF lastIndexOf VTSN
' _JK-LOCALE-COMPARE 1 _JS-CONVERTING: _JR-SP-LOCALECOMPARE localeCompare VTS
' _JK-NORMALIZE 0 _JS-CONVERTING: _JR-SP-NORMALIZE normalize VTs
' _JK-REPEAT 1 _JS-CONVERTING: _JR-SP-REPEAT repeat VTI
' _JK-SLICE 2 _JS-CONVERTING: _JR-SP-SLICE slice VTIi
' _JK-SUBSTR 2 _JS-CONVERTING: _JR-SP-SUBSTR substr VTIi
' _JK-SUBSTRING 2 _JS-CONVERTING: _JR-SP-SUBSTRING substring VTIi
' _JK-TO-LOWER 0 _JS-CONVERTING: _JR-SP-TOLOCALELOWER toLocaleLowerCase VT
' _JK-TO-UPPER 0 _JS-CONVERTING: _JR-SP-TOLOCALEUPPER toLocaleUpperCase VT
' _JK-TO-LOWER 0 _JS-CONVERTING: _JR-SP-TOLOWER toLowerCase VT
' _JK-TO-UPPER 0 _JS-CONVERTING: _JR-SP-TOUPPER toUpperCase VT
' _JK-TO-WELL-FORMED 0 _JS-CONVERTING: _JR-SP-TOWELLFORMED toWellFormed VT
' _JK-TRIM 0 _JS-CONVERTING: _JR-SP-TRIM trim VT
' _JK-TRIM-END 0 _JS-CONVERTING: _JR-SP-TRIMEND trimEnd VT
' _JK-TRIM-START 0 _JS-CONVERTING: _JR-SP-TRIMSTART trimStart VT
' _JK-FROM-CHAR-CODE 1 _JS-CONVERTING: _JR-S-FROMCHARCODE fromCharCode V-N*
' _JK-FROM-CODE-POINT 1 _JS-CONVERTING: _JR-S-FROMCODEPOINT fromCodePoint V-P*

\ Intrinsics for the String library. Positions are integers in range.
: _JI-SYM-MATCH  ( ctx -- symbol )  >R _JS-RS-SYM-MATCH S" Symbol.match" R> _JS-WELL-KNOWN-SYMBOL ;
: _JI-SYM-REPLACE  ( ctx -- symbol )  >R _JS-RS-SYM-REPLACE S" Symbol.replace" R> _JS-WELL-KNOWN-SYMBOL ;
: _JI-SYM-SPLIT  ( ctx -- symbol )  >R _JS-RS-SYM-SPLIT S" Symbol.split" R> _JS-WELL-KNOWN-SYMBOL ;
: _JI-STRING-FIND  ( S P from ctx -- number )  >R _JS-UNBOX F64>S _JS-STRING-FIND S>F64 R> _JS-NUM ;
: _JI-MATCHES-AT  ( S P at ctx -- flag )  >R _JS-UNBOX F64>S _JS-MATCHES-AT? R> _JS-BOOL ;
: _JI-SUBSTRING  ( S from to ctx -- str )  >R _JS-UNBOX F64>S SWAP _JS-UNBOX F64>S SWAP R> _JS-SUBSTRING ;
\ StringPad: FILL repeated before or after S up to MAXLEN units.
: _JI-STRING-PAD  ( S maxlen fill start? ctx -- str )
    >R _JS-TRUTH -ROT DUP _JS-DATA @ 0= IF 2DROP DROP R> DROP EXIT THEN
    SWAP _JS-UNBOX F64>S 3 PICK _JS-DATA @ 2/ -
    DUP _JS-MAX-UNITS U> IF JS-E-MEMORY THROW THEN R@ _JS-FILLER
    SWAP IF SWAP THEN R> _JS-STRING+ ;
\ split with a string separator: the pieces between its occurrences, at most
\ LIM of them, or the first LIM units for an empty separator.
: _JS-ARRAY-PUSH  ( array value ctx -- array )
    >R OVER _JS-DATA @ R@ _JS-INDEX-KEY 2 PICK R> _JS-CREATE-DATA ;
: _JS-SPLIT-UNITS  ( S array n ctx -- array )
    SWAP 0 ?DO I 3 PICK 2 PICK _JS-STRING-UNIT ROT SWAP 2 PICK _JS-ARRAY-PUSH SWAP LOOP DROP NIP ;
: _JS-SPLIT-PIECES  ( S R array lim ctx -- array )
    >R 0 BEGIN 4 PICK 4 PICK 2 PICK _JS-STRING-FIND DUP 0< 0= WHILE
        5 PICK ROT 2 PICK R@ _JS-SUBSTRING 3 PICK SWAP R@ _JS-ARRAY-PUSH DROP
        2 PICK _JS-DATA @ 2 PICK = IF 2DROP NIP NIP R> DROP EXIT THEN
        3 PICK _JS-DATA @ 2/ +
    REPEAT DROP
    4 PICK SWAP OVER _JS-DATA @ 2/ R@ _JS-SUBSTRING 2 PICK SWAP R> _JS-ARRAY-PUSH
    >R 2DROP 2DROP R> ;
: _JI-STRING-SPLIT  ( S R lim ctx -- array )
    >R _JS-UNBOX F64>S JS-ARRAY R@ _JS-PLAIN SWAP
    2 PICK _JS-DATA @ 0= IF ROT DROP 2 PICK _JS-DATA @ 2/ MIN R> _JS-SPLIT-UNITS EXIT THEN
    3 PICK _JS-DATA @ 0= IF DROP NIP SWAP R> _JS-ARRAY-PUSH EXIT THEN
    R> _JS-SPLIT-PIECES ;
' _JI-SYM-MATCH 0 _JS-IK-PURE _JS-INTRINSIC: SymbolMatch
' _JI-SYM-REPLACE 0 _JS-IK-PURE _JS-INTRINSIC: SymbolReplace
' _JI-SYM-SPLIT 0 _JS-IK-PURE _JS-INTRINSIC: SymbolSplit
' _JI-STRING-FIND 3 _JS-IK-PURE _JS-INTRINSIC: StringIndexOf
' _JI-MATCHES-AT 3 _JS-IK-PURE _JS-INTRINSIC: StringMatchesAt
' _JI-SUBSTRING 3 _JS-IK-PURE _JS-INTRINSIC: Substring
' _JI-STRING-PAD 4 _JS-IK-PURE _JS-INTRINSIC: StringPad
' _JI-STRING-SPLIT 3 _JS-IK-PURE _JS-INTRINSIC: StringSplit

\ IsRegExp: an object whose Symbol.match is not undefined says by its truth
\ whether it is one. The engine has no RegExp objects yet.
1 _JS-HELPER: _JR-H-ISREGEXP IsRegExp
S" (function (argument) {" JS+
S"   if (!@IsObject(argument)) return false;" JS+
S"   var matcher = argument[@SymbolMatch()];" JS+
S"   if (matcher !== undefined) return !!matcher;" JS+
S"   return false;" JS+
S" })" JS+
\ GetSubstitution without captures: $$, $&, $` and $' expand, and any other
\ $ stays as written.
4 _JS-HELPER: _JR-H-SUBSTITUTION GetSubstitution
S" (function (matched, str, position, template) {" JS+
S"   var d = @StringIndexOf(template, '$', 0);" JS+
S"   if (d === -1) return template;" JS+
S"   var result = ''; var k = 0; var n = template.length;" JS+
S"   while (d !== -1 && d + 1 < n) {" JS+
S"     result = result + @Substring(template, k, d);" JS+
S"     var c = template[d + 1]; k = d + 2;" JS+
S"     if (c === '$') result = result + '$';" JS+
S"     else if (c === '&') result = result + matched;" JS+
S"     else if (c === '`') result = result + @Substring(str, 0, position);" JS+
S"     else if (c === '\'') {" JS+
S"       var tail = position + matched.length; if (tail > str.length) tail = str.length;" JS+
S"       result = result + @Substring(str, tail, str.length);" JS+
S"     } else { result = result + '$'; k = d + 1; }" JS+
S"     d = @StringIndexOf(template, '$', k);" JS+
S"   }" JS+
S"   return result + @Substring(template, k, n);" JS+
S" })" JS+

\ String.prototype's methods that read properties or call guest functions.
0 1 _JS-LIBRARY: _JR-SP-ENDSWITH endsWith
S" (function (searchString, endPosition) {" JS+
S"   if (this === undefined || this === null) throw @TypeError();" JS+
S"   var S = @ToString(this);" JS+
S"   if (@IsRegExp(searchString)) throw @TypeError();" JS+
S"   var searchStr = @ToString(searchString); var len = S.length;" JS+
S"   var end = len; if (endPosition !== undefined) end = @ToInteger(+endPosition);" JS+
S"   if (end < 0) end = 0; else if (end > len) end = len;" JS+
S"   var start = end - searchStr.length;" JS+
S"   if (start < 0) return false;" JS+
S"   return @StringMatchesAt(S, searchStr, start);" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-SP-INCLUDES includes
S" (function (searchString, position) {" JS+
S"   if (this === undefined || this === null) throw @TypeError();" JS+
S"   var S = @ToString(this);" JS+
S"   if (@IsRegExp(searchString)) throw @TypeError();" JS+
S"   var searchStr = @ToString(searchString);" JS+
S"   var start = @ToInteger(+position);" JS+
S"   if (start < 0) start = 0; else if (start > S.length) start = S.length;" JS+
S"   return @StringIndexOf(S, searchStr, start) !== -1;" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-SP-PADEND padEnd
S" (function (maxLength, fillString) {" JS+
S"   if (this === undefined || this === null) throw @TypeError();" JS+
S"   var S = @ToString(this); var intMaxLength = @ToLength(+maxLength);" JS+
S"   if (intMaxLength <= S.length) return S;" JS+
S"   var fill = ' '; if (fillString !== undefined) fill = @ToString(fillString);" JS+
S"   return @StringPad(S, intMaxLength, fill, false);" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-SP-PADSTART padStart
S" (function (maxLength, fillString) {" JS+
S"   if (this === undefined || this === null) throw @TypeError();" JS+
S"   var S = @ToString(this); var intMaxLength = @ToLength(+maxLength);" JS+
S"   if (intMaxLength <= S.length) return S;" JS+
S"   var fill = ' '; if (fillString !== undefined) fill = @ToString(fillString);" JS+
S"   return @StringPad(S, intMaxLength, fill, true);" JS+
S" })" JS+
0 2 _JS-LIBRARY: _JR-SP-REPLACE replace
S" (function (searchValue, replaceValue) {" JS+
S"   if (this === undefined || this === null) throw @TypeError();" JS+
S"   if (@IsObject(searchValue)) {" JS+
S"     var replacer = searchValue[@SymbolReplace()];" JS+
S"     if (replacer !== undefined && replacer !== null) {" JS+
S"       if (!@IsCallable(replacer)) throw @TypeError();" JS+
S"       return @Call(replacer, searchValue, this, replaceValue);" JS+
S"     }" JS+
S"   }" JS+
S"   var string = @ToString(this); var searchString = @ToString(searchValue);" JS+
S"   var functionalReplace = @IsCallable(replaceValue);" JS+
S"   if (!functionalReplace) replaceValue = @ToString(replaceValue);" JS+
S"   var position = @StringIndexOf(string, searchString, 0);" JS+
S"   if (position === -1) return string;" JS+
S"   var replacement;" JS+
S"   if (functionalReplace)" JS+
S"     replacement = @ToString(@Call(replaceValue, undefined, searchString, position, string));" JS+
S"   else replacement = @GetSubstitution(searchString, string, position, replaceValue);" JS+
S"   return @Substring(string, 0, position) + replacement +" JS+
S"     @Substring(string, position + searchString.length, string.length);" JS+
S" })" JS+
0 2 _JS-LIBRARY: _JR-SP-REPLACEALL replaceAll
S" (function (searchValue, replaceValue) {" JS+
S"   if (this === undefined || this === null) throw @TypeError();" JS+
S"   if (@IsObject(searchValue)) {" JS+
S"     if (@IsRegExp(searchValue)) {" JS+
S"       var flags = searchValue.flags;" JS+
S"       if (flags === undefined || flags === null) throw @TypeError();" JS+
S"       if (@StringIndexOf(@ToString(flags), 'g', 0) === -1) throw @TypeError();" JS+
S"     }" JS+
S"     var replacer = searchValue[@SymbolReplace()];" JS+
S"     if (replacer !== undefined && replacer !== null) {" JS+
S"       if (!@IsCallable(replacer)) throw @TypeError();" JS+
S"       return @Call(replacer, searchValue, this, replaceValue);" JS+
S"     }" JS+
S"   }" JS+
S"   var string = @ToString(this); var searchString = @ToString(searchValue);" JS+
S"   var functionalReplace = @IsCallable(replaceValue);" JS+
S"   if (!functionalReplace) replaceValue = @ToString(replaceValue);" JS+
S"   var searchLength = searchString.length; var advanceBy = searchLength > 1 ? searchLength : 1;" JS+
S"   var position = @StringIndexOf(string, searchString, 0);" JS+
S"   var endOfLastMatch = 0; var result = '';" JS+
S"   while (position !== -1) {" JS+
S"     var replacement;" JS+
S"     if (functionalReplace)" JS+
S"       replacement = @ToString(@Call(replaceValue, undefined, searchString, position, string));" JS+
S"     else replacement = @GetSubstitution(searchString, string, position, replaceValue);" JS+
S"     result = result + @Substring(string, endOfLastMatch, position) + replacement;" JS+
S"     endOfLastMatch = position + searchLength;" JS+
S"     position = @StringIndexOf(string, searchString, position + advanceBy);" JS+
S"   }" JS+
S"   if (endOfLastMatch < string.length)" JS+
S"     result = result + @Substring(string, endOfLastMatch, string.length);" JS+
S"   return result;" JS+
S" })" JS+
0 2 _JS-LIBRARY: _JR-SP-SPLIT split
S" (function (separator, limit) {" JS+
S"   if (this === undefined || this === null) throw @TypeError();" JS+
S"   if (@IsObject(separator)) {" JS+
S"     var splitter = separator[@SymbolSplit()];" JS+
S"     if (splitter !== undefined && splitter !== null) {" JS+
S"       if (!@IsCallable(splitter)) throw @TypeError();" JS+
S"       return @Call(splitter, separator, this, limit);" JS+
S"     }" JS+
S"   }" JS+
S"   var S = @ToString(this);" JS+
S"   var lim = 4294967295; if (limit !== undefined) lim = limit >>> 0;" JS+
S"   var R = @ToString(separator);" JS+
S"   if (lim === 0) return [];" JS+
S"   if (separator === undefined) return [S];" JS+
S"   return @StringSplit(S, R, lim);" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-SP-STARTSWITH startsWith
S" (function (searchString, position) {" JS+
S"   if (this === undefined || this === null) throw @TypeError();" JS+
S"   var S = @ToString(this);" JS+
S"   if (@IsRegExp(searchString)) throw @TypeError();" JS+
S"   var searchStr = @ToString(searchString);" JS+
S"   var start = @ToInteger(+position);" JS+
S"   if (start < 0) start = 0; else if (start > S.length) start = S.length;" JS+
S"   return @StringMatchesAt(S, searchStr, start);" JS+
S" })" JS+
0 1 _JS-LIBRARY: _JR-S-RAW raw
S" (function (template) {" JS+
S"   var substitutionCount = arguments.length - 1;" JS+
S"   var cooked = @ToObject(template);" JS+
S"   var literals = @ToObject(cooked.raw);" JS+
S"   var literalCount = @ToLength(+literals.length);" JS+
S"   if (literalCount <= 0) return '';" JS+
S"   var R = ''; var nextIndex = 0;" JS+
S"   while (true) {" JS+
S"     R = R + @ToString(literals[nextIndex]);" JS+
S"     if (nextIndex + 1 === literalCount) return R;" JS+
S"     if (nextIndex < substitutionCount) R = R + @ToString(arguments[nextIndex + 1]);" JS+
S"     nextIndex++;" JS+
S"   }" JS+
S" })" JS+

CREATE _JS-STRING-PROTO-TABLE
    _JR-SP-AT , _JR-SP-CHARAT , _JR-SP-CHARCODEAT , _JR-SP-CODEPOINTAT , _JR-SP-CONCAT ,
    _JR-SP-ENDSWITH , _JR-SP-INCLUDES , _JR-SP-INDEXOF , _JR-SP-ISWELLFORMED , _JR-SP-LASTINDEXOF ,
    _JR-SP-LOCALECOMPARE , _JR-SP-NORMALIZE , _JR-SP-PADEND , _JR-SP-PADSTART , _JR-SP-REPEAT ,
    _JR-SP-REPLACE , _JR-SP-REPLACEALL , _JR-SP-SLICE , _JR-SP-SPLIT , _JR-SP-STARTSWITH ,
    _JR-SP-SUBSTR , _JR-SP-SUBSTRING , _JR-SP-TOLOCALELOWER , _JR-SP-TOLOCALEUPPER , _JR-SP-TOLOWER ,
    _JR-STR-TOSTRING , _JR-SP-TOUPPER , _JR-SP-TOWELLFORMED , _JR-SP-TRIM , _JR-SP-TRIMEND ,
    _JR-SP-TRIMSTART , _JR-STR-VALUEOF , 0 ,
CREATE _JS-STRING-STATIC-TABLE  _JR-S-FROMCHARCODE , _JR-S-FROMCODEPOINT , _JR-S-RAW , 0 ,
_JS-STRING-PROTO-TABLE _JS-STRING-METHODS !   _JS-STRING-STATIC-TABLE _JS-STRING-STATICS !
