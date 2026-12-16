\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Tokenize the supported ECMAScript source grammar before execution.
PROVIDED akashic-js-lexer
REQUIRE bigint.f
REQUIRE ../text/utf8.f
REQUIRE ../text/utf16.f

128 CONSTANT _JS-ID
129 CONSTANT _JS-LITERAL
130 CONSTANT _JS-LET
131 CONSTANT _JS-CONST
132 CONSTANT _JS-ARROW
133 CONSTANT _JS-INC
134 CONSTANT _JS-RESERVED
135 CONSTANT _JS-VAR
136 CONSTANT _JS-FUNCTION
137 CONSTANT _JS-RETURN
138 CONSTANT _JS-IF
139 CONSTANT _JS-ELSE
140 CONSTANT _JS-FOR
141 CONSTANT _JS-WHILE
142 CONSTANT _JS-BREAK
143 CONSTANT _JS-THROW
144 CONSTANT _JS-TRY
145 CONSTANT _JS-CATCH
146 CONSTANT _JS-SWITCH
147 CONSTANT _JS-CASE
148 CONSTANT _JS-DEFAULT
149 CONSTANT _JS-NEW
150 CONSTANT _JS-THIS
151 CONSTANT _JS-INSTANCEOF
152 CONSTANT _JS-TYPEOF
153 CONSTANT _JS-TRUE
154 CONSTANT _JS-FALSE
155 CONSTANT _JS-NULL
156 CONSTANT _JS-WORD-AND
157 CONSTANT _JS-WORD-OR
158 CONSTANT _JS-EQ
159 CONSTANT _JS-NE
160 CONSTANT _JS-STRICT-EQ
161 CONSTANT _JS-STRICT-NE
162 CONSTANT _JS-OP-SET
163 CONSTANT _JS-LE
164 CONSTANT _JS-GE
165 CONSTANT _JS-QUOTED
166 CONSTANT _JS-ESCAPED
167 CONSTANT _JS-DEC
168 CONSTANT _JS-SHL
169 CONSTANT _JS-SAR
170 CONSTANT _JS-SHR
171 CONSTANT _JS-POW
172 CONSTANT _JS-COALESCE
173 CONSTANT _JS-OPTIONAL
174 CONSTANT _JS-DO
175 CONSTANT _JS-CONTINUE
176 CONSTANT _JS-DELETE
177 CONSTANT _JS-IN
178 CONSTANT _JS-VOID
179 CONSTANT _JS-WITH
180 CONSTANT _JS-FINALLY
\ Template parts: a whole template without substitutions, its head up to
\ the first ${, the tail after the last substitution, and a middle between
\ two. The kinds differ by 1 for an open end and 2 for a middle or tail.
181 CONSTANT _JS-TEMPLATE
182 CONSTANT _JS-TEMPLATE-HEAD
183 CONSTANT _JS-TEMPLATE-TAIL
184 CONSTANT _JS-TEMPLATE-MIDDLE
\ A keyword spelled with an escape is no keyword: it serves only as a
\ property name.
185 CONSTANT _JS-ESCAPED-WORD
186 CONSTANT _JS-ELLIPSIS

: _JS-DIGIT?  ( ch -- flag )  [CHAR] 0 [CHAR] 9 1+ WITHIN ;
: _JS-ID-START?  ( ch -- flag )
    DUP 32 OR [CHAR] a [CHAR] z 1+ WITHIN
    OVER [CHAR] _ = OR SWAP [CHAR] $ = OR ;
: _JS-ID-PART?  ( ch -- flag )  DUP _JS-ID-START? SWAP _JS-DIGIT? OR ;
: _JS-LINE?  ( ch -- flag )  DUP 10 = SWAP 13 = OR ;
: _JS-SPACE?  ( ch -- flag )  DUP BL = SWAP 9 14 WITHIN OR ;
: _JS-PEEK  ( ctx -- ch )
    DUP _JS-CURSOR @ SWAP _JS-END @ OVER U> IF C@ ELSE DROP -1 THEN ;
: _JS-SECOND  ( ctx -- ch )
    DUP _JS-CURSOR @ SWAP _JS-END @ OVER - 2 U< IF DROP -1 ELSE 1+ C@ THEN ;
: _JS-STEP  ( ctx -- )  _JS-CURSOR 1 SWAP +! ;
: _JS-SCALAR  ( ctx -- cp width )
    DUP _JS-CURSOR @ SWAP _JS-END @ OVER - OVER >R UTF8-DECODE DROP R> - ;
: _JS-UNICODE-LINE?  ( cp -- flag )  DUP 0x2028 = SWAP 0x2029 = OR ;
: _JS-DIGITS  ( ctx -- )
    DUP >R _JS-END @ R@ _JS-CURSOR @
    BEGIN 2DUP U> IF DUP C@ _JS-DIGIT? ELSE FALSE THEN WHILE 1+ REPEAT NIP R> _JS-CURSOR ! ;

: _JS-BLOCK-COMMENT  ( ctx -- line? )
    >R 2 R@ _JS-CURSOR +! FALSE
    BEGIN R@ _JS-PEEK DUP -1 = IF JS-E-SYNTAX THROW THEN
        DUP [CHAR] * = R@ _JS-SECOND [CHAR] / = AND IF
            DROP 2 R> _JS-CURSOR +! EXIT THEN
        DUP 127 > IF DROP R@ _JS-SCALAR R@ _JS-CURSOR +! _JS-UNICODE-LINE?
        ELSE _JS-LINE? R@ _JS-STEP THEN OR
    AGAIN ;

: _JS-LINE-COMMENT  ( ctx -- )
    BEGIN DUP _JS-PEEK DUP -1 = OVER _JS-LINE? OR IF 2DROP EXIT THEN
        127 > IF DUP _JS-SCALAR SWAP _JS-UNICODE-LINE? IF 2DROP EXIT THEN
            OVER _JS-CURSOR +! ELSE DUP _JS-STEP THEN AGAIN ;

: _JS-TRIVIA  ( ctx -- line? )
    >R FALSE BEGIN R@ _JS-PEEK
        DUP 127 > IF DROP R@ _JS-SCALAR OVER _JS-WHITE-SPACE? 0= IF 2DROP R> DROP EXIT THEN
            R@ _JS-CURSOR +! _JS-UNICODE-LINE? OR ELSE
        DUP _JS-SPACE? IF _JS-LINE? OR R@ _JS-STEP ELSE
            [CHAR] / <> IF R> DROP EXIT THEN
            R@ _JS-SECOND CASE
                [CHAR] / OF R@ _JS-LINE-COMMENT ENDOF
                [CHAR] * OF R@ _JS-BLOCK-COMMENT OR ENDOF
                R> DROP DROP EXIT
            ENDCASE
        THEN THEN
    AGAIN ;

: _JS-LISTED?  ( name addr len -- flag )
    ROT >R BEGIN DUP WHILE
        2DUP BL SCAN 2OVER 2 PICK - R@ -ROT _JS-SPELLS? IF
            2DROP 2DROP R> DROP TRUE EXIT THEN
        2SWAP 2DROP DUP IF 1- SWAP 1+ SWAP THEN
    REPEAT 2DROP R> DROP FALSE ;

: _JS-WORD-KIND  ( name -- kind )
    DUP _JS-DATA @ 4 U< IF DROP _JS-ID EXIT THEN
    DUP _JS-HEADER + W@ CASE
        [CHAR] b OF
            DUP S" break" _JS-SPELLS? IF DROP _JS-BREAK EXIT THEN
        ENDOF
        [CHAR] c OF
            DUP S" const" _JS-SPELLS? IF DROP _JS-CONST EXIT THEN
            DUP S" catch" _JS-SPELLS? IF DROP _JS-CATCH EXIT THEN
            DUP S" case" _JS-SPELLS? IF DROP _JS-CASE EXIT THEN
            DUP S" continue" _JS-SPELLS? IF DROP _JS-CONTINUE EXIT THEN
        ENDOF
        [CHAR] d OF
            DUP S" default" _JS-SPELLS? IF DROP _JS-DEFAULT EXIT THEN
            DUP S" do" _JS-SPELLS? IF DROP _JS-DO EXIT THEN
            DUP S" delete" _JS-SPELLS? IF DROP _JS-DELETE EXIT THEN
        ENDOF
        [CHAR] e OF
            DUP S" else" _JS-SPELLS? IF DROP _JS-ELSE EXIT THEN
        ENDOF
        [CHAR] f OF
            DUP S" function" _JS-SPELLS? IF DROP _JS-FUNCTION EXIT THEN
            DUP S" for" _JS-SPELLS? IF DROP _JS-FOR EXIT THEN
            DUP S" false" _JS-SPELLS? IF DROP _JS-FALSE EXIT THEN
            DUP S" finally" _JS-SPELLS? IF DROP _JS-FINALLY EXIT THEN
        ENDOF
        [CHAR] i OF
            DUP S" if" _JS-SPELLS? IF DROP _JS-IF EXIT THEN
            DUP S" instanceof" _JS-SPELLS? IF DROP _JS-INSTANCEOF EXIT THEN
            DUP S" in" _JS-SPELLS? IF DROP _JS-IN EXIT THEN
        ENDOF
        [CHAR] l OF
            DUP S" let" _JS-SPELLS? IF DROP _JS-LET EXIT THEN
        ENDOF
        [CHAR] n OF
            DUP S" new" _JS-SPELLS? IF DROP _JS-NEW EXIT THEN
            DUP S" null" _JS-SPELLS? IF DROP _JS-NULL EXIT THEN
        ENDOF
        [CHAR] r OF
            DUP S" return" _JS-SPELLS? IF DROP _JS-RETURN EXIT THEN
        ENDOF
        [CHAR] s OF
            DUP S" switch" _JS-SPELLS? IF DROP _JS-SWITCH EXIT THEN
        ENDOF
        [CHAR] t OF
            DUP S" throw" _JS-SPELLS? IF DROP _JS-THROW EXIT THEN
            DUP S" try" _JS-SPELLS? IF DROP _JS-TRY EXIT THEN
            DUP S" this" _JS-SPELLS? IF DROP _JS-THIS EXIT THEN
            DUP S" typeof" _JS-SPELLS? IF DROP _JS-TYPEOF EXIT THEN
            DUP S" true" _JS-SPELLS? IF DROP _JS-TRUE EXIT THEN
        ENDOF
        [CHAR] v OF
            DUP S" var" _JS-SPELLS? IF DROP _JS-VAR EXIT THEN
            DUP S" void" _JS-SPELLS? IF DROP _JS-VOID EXIT THEN
        ENDOF
        [CHAR] w OF
            DUP S" while" _JS-SPELLS? IF DROP _JS-WHILE EXIT THEN
            DUP S" with" _JS-SPELLS? IF DROP _JS-WITH EXIT THEN
        ENDOF
    ENDCASE
    S" class debugger enum export extends import super yield await"
    _JS-LISTED? IF _JS-RESERVED ELSE _JS-ID THEN ;

\ The name table gives each spelling in a compilation one string and its
\ word kind. Its slots hold the two cells; it doubles at three-quarters full.
: _JS-NAME-SLOT  ( addr len hash names -- slot )
    >R BEGIN R@ CELL+ @ AND DUP 2* CELLS R@ @ + DUP @ ?DUP WHILE
        4 PICK 4 PICK _JS-SPELLS? IF NIP NIP NIP R> DROP EXIT THEN
        DROP 1+ REPEAT NIP NIP NIP R> DROP ;
: _JS-NAMES-EMPTY  ( hash table mask -- slot )
    ROT BEGIN OVER AND DUP 2* CELLS 3 PICK + DUP @ WHILE DROP 1+ REPEAT
    NIP NIP NIP ;
: _JS-NAMES-MOVE  ( old capacity table mask -- )
    2SWAP 2* CELLS OVER + SWAP ?DO
        I @ ?DUP IF _JS-HASH 2 PICK 2 PICK _JS-NAMES-EMPTY
            I @ OVER ! I CELL+ @ SWAP CELL+ ! THEN
    2 CELLS +LOOP 2DROP ;
: _JS-NAMES-GROW  ( ctx -- )
    >R R@ _JS-NAMES @ DUP IF R@ _JS-NAMES CELL+ @ 1+ ELSE 0 THEN
    DUP 2* 128 MAX DUP _JS-NAMES-BLOCK R@ _JS-TAKE
    2DUP SWAP 2* CELLS 0 FILL SWAP 1-
    2DUP R@ _JS-NAMES CELL+ ! R@ _JS-NAMES !
    2OVER 2SWAP _JS-NAMES-MOVE R@ _JS-RELEASE-TABLE R> DROP ;
: _JS-NAMES-ROOM  ( ctx -- )
    DUP _JS-NAMES @ IF
        DUP _JS-NAMES 2 CELLS + @ 4 * OVER _JS-NAMES CELL+ @ 1+ 3 * U< IF DROP EXIT THEN THEN
    _JS-NAMES-GROW ;
: _JS-NEW-NAME  ( addr len hash ctx -- name kind )
    >R -ROT R> _JS-COPY-NAME TUCK _JS-AUX ! DUP _JS-WORD-KIND ;
: _JS-INTERN-NAME  ( addr len ctx -- operand kind )
    >R R@ _JS-NAMES-ROOM
    2DUP _JS-FNV-ASCII 2 PICK 2 PICK 2 PICK R@ _JS-NAMES _JS-NAME-SLOT
    DUP @ IF NIP NIP NIP DUP @ SWAP CELL+ @ R> DROP EXIT THEN
    SWAP 2SWAP ROT R@ _JS-NEW-NAME ROT >R OVER R@ ! DUP R> CELL+ !
    1 R@ _JS-NAMES 2 CELLS + +! R> DROP ;

: _JS-LITERAL-END  ( ctx -- )
    _JS-PEEK _JS-ID-PART? IF JS-E-SYNTAX THROW THEN ;
: _JS-PREFIX-RADIX  ( ch -- radix|0 )
    32 OR CASE [CHAR] b OF 2 ENDOF [CHAR] o OF 8 ENDOF [CHAR] x OF 16 ENDOF 0 SWAP ENDCASE ;
: _JS-BASED-TOKEN  ( radix ctx -- value kind )
    >R 2 R@ _JS-CURSOR +! R@ _JS-CURSOR @
    R@ _JS-END @ OVER BEGIN 2DUP U> IF DUP C@ _JS-RADIX-DIGIT 4 PICK U< ELSE FALSE THEN
    WHILE 1+ REPEAT NIP DUP R@ _JS-CURSOR ! OVER - DUP 0= IF JS-E-SYNTAX THROW THEN
    R@ _JS-PEEK [CHAR] n = IF R@ _JS-STEP ROT R@ _JS-BIG-PARSE
    ELSE ROT DROP 2 + SWAP 2 - SWAP R@ _JS-COPY-NAME R@ _JS-STRING-NUM R@ _JS-NUM THEN
    R> _JS-LITERAL-END _JS-LITERAL ;
: _JS-DECIMAL  ( ctx -- operand kind )
    DUP _JS-PEEK [CHAR] 0 = IF DUP _JS-SECOND _JS-PREFIX-RADIX ?DUP IF SWAP _JS-BASED-TOKEN EXIT THEN THEN
    DUP >R _JS-CURSOR @
    R@ _JS-PEEK [CHAR] 0 = R@ _JS-SECOND _JS-DIGIT? AND IF JS-E-SYNTAX THROW THEN
    R@ _JS-DIGITS
    R@ _JS-PEEK [CHAR] n = IF R@ _JS-CURSOR @ OVER - 10 R@ _JS-BIG-PARSE
        R@ _JS-STEP R> _JS-LITERAL-END _JS-LITERAL EXIT THEN
    R@ _JS-PEEK [CHAR] . = IF R@ _JS-STEP R@ _JS-DIGITS THEN
    R@ _JS-PEEK 32 OR [CHAR] e = IF
        R@ _JS-STEP R@ _JS-PEEK DUP [CHAR] + = SWAP [CHAR] - = OR IF R@ _JS-STEP THEN
        R@ _JS-PEEK _JS-DIGIT? 0= IF JS-E-SYNTAX THROW THEN R@ _JS-DIGITS
    THEN
    R@ _JS-PEEK _JS-ID-START? IF JS-E-SYNTAX THROW THEN
    R@ _JS-CURSOR @ OVER - NUM-FP64 R@ _JS-WS NDEC-PARSE IF JS-E-SYNTAX THROW THEN
    R> _JS-NUM _JS-LITERAL ;

: _JS-QUOTE-END  ( ctx -- closing-quote-address ascii? )
    DUP _JS-END @ SWAP _JS-CURSOR @ DUP C@ >R 1+
    TRUE -ROT BEGIN 2DUP U> WHILE
        DUP C@ DUP R@ = IF DROP NIP SWAP R> DROP EXIT THEN
        DUP BL 127 WITHIN 0= SWAP [CHAR] \ = IF
            DROP 1+ TRUE THEN
        IF ROT DROP FALSE -ROT THEN 1+
    REPEAT JS-E-SYNTAX THROW ;

: _JS-HEX-DIGIT  ( ch -- n|-1 )
    DUP _JS-DIGIT? IF [CHAR] 0 - EXIT THEN 32 OR [CHAR] a - DUP 6 U< IF 10 + ELSE DROP -1 THEN ;
: _JS-HEX-UNIT  ( digits ctx -- n )
    SWAP 0 SWAP 0 ?DO OVER _JS-PEEK _JS-HEX-DIGIT DUP 0< IF JS-E-SYNTAX THROW THEN
        SWAP 4 LSHIFT OR OVER _JS-STEP LOOP NIP ;
\ \u{...} names a code point up to 10FFFF with one or more hex digits.
: _JS-BRACED-CODE  ( ctx -- cp )
    DUP _JS-STEP 0 0 BEGIN 2 PICK _JS-PEEK DUP [CHAR] } <> WHILE
        _JS-HEX-DIGIT DUP 0< IF JS-E-SYNTAX THROW THEN ROT 4 LSHIFT OR
        DUP 0x10FFFF > IF JS-E-SYNTAX THROW THEN SWAP 1+ 2 PICK _JS-STEP REPEAT
    DROP 0= IF JS-E-SYNTAX THROW THEN SWAP _JS-STEP ;

\ An identifier may spell characters with \u escapes and names what it
\ spells; the escapes are read into a byte buffer before interning.
: _JS-ID-CHAR  ( ctx -- ch|-1 )
    DUP _JS-PEEK DUP [CHAR] \ = IF DROP DUP _JS-STEP DUP _JS-PEEK [CHAR] u <> IF JS-E-SYNTAX THROW THEN
        DUP _JS-STEP DUP _JS-PEEK [CHAR] { = IF _JS-BRACED-CODE ELSE 4 SWAP _JS-HEX-UNIT THEN
        DUP _JS-ID-PART? 0= IF JS-E-SYNTAX THROW THEN EXIT THEN
    DUP _JS-ID-PART? IF SWAP _JS-STEP ELSE 2DROP -1 THEN ;
: _JS-ESCAPED-NAME  ( start ctx -- operand kind )
    >R R@ _JS-CURSOR ! R@ _JS-END @ R@ _JS-CURSOR @ - R@ _JS-STRING-SPACE _JS-HEADER + DUP
    BEGIN R@ _JS-ID-CHAR DUP 0< 0= WHILE
        2 PICK 2 PICK = IF DUP _JS-ID-START? 0= IF JS-E-SYNTAX THROW THEN THEN OVER C! 1+
    REPEAT DROP OVER - R@ _JS-INTERN-NAME DUP _JS-ID <> IF DROP _JS-ESCAPED-WORD THEN R> DROP ;
: _JS-IDENTIFIER  ( ctx -- operand kind )
    DUP >R _JS-END @ R@ _JS-CURSOR @
    BEGIN 2DUP U> IF DUP C@ _JS-ID-PART? ELSE FALSE THEN WHILE 1+ REPEAT NIP
    DUP R@ _JS-END @ U< IF DUP C@ [CHAR] \ = IF DROP R@ _JS-CURSOR @ R> _JS-ESCAPED-NAME EXIT THEN THEN
    R@ _JS-CURSOR @ SWAP DUP R@ _JS-CURSOR ! OVER - R> _JS-INTERN-NAME ;

: _JS-SOURCE-CP  ( ctx -- cp )
    DUP >R _JS-CURSOR @ R@ _JS-END @ OVER - UTF8-DECODE DROP R> _JS-CURSOR ! ;

: _JS-ESC-CODE  ( ctx -- cp|-1 )
    DUP _JS-STEP DUP _JS-PEEK OVER _JS-STEP CASE
        [CHAR] u OF DUP _JS-PEEK [CHAR] { = IF _JS-BRACED-CODE ELSE 4 SWAP _JS-HEX-UNIT THEN ENDOF
        [CHAR] x OF 2 SWAP _JS-HEX-UNIT ENDOF
        [CHAR] 0 OF _JS-PEEK _JS-DIGIT? IF JS-E-SYNTAX THROW THEN 0 ENDOF
        [CHAR] n OF DROP 10 ENDOF     [CHAR] r OF DROP 13 ENDOF
        [CHAR] t OF DROP 9 ENDOF      [CHAR] b OF DROP 8 ENDOF
        [CHAR] f OF DROP 12 ENDOF     [CHAR] v OF DROP 11 ENDOF
        10 OF DROP -1 ENDOF
        13 OF DUP _JS-PEEK 10 = IF DUP _JS-STEP THEN DROP -1 ENDOF
        DUP _JS-DIGIT? IF JS-E-SYNTAX THROW THEN
        DUP 128 U< IF NIP DUP ELSE DROP -1 OVER _JS-CURSOR +! _JS-SOURCE-CP
            DUP _JS-UNICODE-LINE? IF DROP -1 THEN DUP THEN
    ENDCASE ;

: _JS-PUT-CP  ( dst cp -- dst' )
    DUP 0xFFFF U> IF UTF16-SPLIT >R OVER W! 2 + R> THEN
    OVER W! 2 + ;

: _JS-UTF8-STRING  ( addr bytes ctx -- string )
    OVER 2* SWAP _JS-STRING-SPACE >R OVER + SWAP R@ _JS-HEADER +
    BEGIN 2 PICK 2 PICK U> WHILE OVER C@ DUP 128 U< IF
        _JS-PUT-CP SWAP 1+ SWAP ELSE DROP >R 2DUP SWAP OVER - UTF8-DECODE DROP
        ROT DROP SWAP R> SWAP _JS-PUT-CP THEN
    REPEAT NIP NIP R@ _JS-HEADER + - R@ _JS-DATA ! R> ;

: _JS-QUOTED-TOKEN  ( ctx -- str kind )
    DUP >R _JS-QUOTE-END IF R@ _JS-CURSOR @ 1+ OVER 1+ R@ _JS-CURSOR !
        TUCK - R> _JS-COPY-NAME _JS-QUOTED EXIT THEN
    DUP R@ _JS-CURSOR @ - 2* R@ _JS-STRING-SPACE
    _JS-QUOTED OVER _JS-HEADER + R@ _JS-STEP
    BEGIN R@ _JS-CURSOR @ 4 PICK U< WHILE
        R@ _JS-PEEK DUP _JS-LINE? IF JS-E-SYNTAX THROW THEN
        [CHAR] \ = IF NIP _JS-ESCAPED SWAP R@ _JS-ESC-CODE
        ELSE R@ _JS-SOURCE-CP THEN
        DUP -1 = IF DROP ELSE _JS-PUT-CP THEN
    REPEAT
    2 PICK _JS-HEADER + - 2 PICK _JS-DATA ! ROT DROP R> _JS-STEP ;

\ A template part runs from the cursor, after its opening backtick or the
\ brace that closes a substitution, to a backtick or ${. Its raw text keeps
\ escapes and reads CR LF and CR as LF.
: _JS-TEMPLATE-END  ( ctx -- addr )
    DUP _JS-END @ SWAP _JS-CURSOR @ BEGIN 2DUP U> WHILE
        DUP C@ CASE
            [CHAR] ` OF NIP EXIT ENDOF
            [CHAR] $ OF DUP 1+ 2 PICK U< IF DUP 1+ C@ [CHAR] { = IF NIP EXIT THEN THEN 1+ ENDOF
            [CHAR] \ OF 2 + ENDOF
            SWAP 1+ SWAP
        ENDCASE
    REPEAT JS-E-SYNTAX THROW ;
: _JS-LF-ONLY  ( string -- string )
    DUP _JS-HEADER + DUP 2 PICK _JS-DATA @ + >R DUP
    BEGIN OVER R@ U< WHILE
        SWAP DUP W@ SWAP 2 + SWAP
        DUP 13 = IF DROP DUP R@ U< IF DUP W@ 10 = IF 2 + THEN THEN 10 THEN
        ROT TUCK W! 2 +
    REPEAT R> DROP NIP OVER _JS-HEADER + - OVER _JS-DATA ! ;
\ Its cooked text reads escapes as a string does and CR LF and CR as LF. An
\ escape a template cannot cook, such as \1 or a short \x, makes it 0,
\ which only a tagged template accepts.
: _JS-COOKED  ( end ctx -- string|0 )
    >R DUP R@ _JS-CURSOR @ - 2* R@ _JS-STRING-SPACE DUP _JS-HEADER +
    BEGIN R@ _JS-CURSOR @ 3 PICK U< WHILE
        R@ _JS-PEEK CASE
            [CHAR] \ OF R@ ['] _JS-ESC-CODE CATCH IF 2DROP 2DROP R> DROP 0 EXIT THEN ENDOF
            13 OF R@ _JS-STEP R@ _JS-PEEK 10 = IF R@ _JS-STEP THEN 10 ENDOF
            R@ _JS-SOURCE-CP SWAP
        ENDCASE DUP -1 = IF DROP ELSE _JS-PUT-CP THEN
    REPEAT OVER _JS-HEADER + - OVER _JS-DATA ! NIP R> DROP ;
\ The token's operand holds the cooked text (B) and the raw (C).
: _JS-TEMPLATE-PART  ( middle? ctx -- operand kind )
    >R R@ _JS-TEMPLATE-END
    R@ _JS-CURSOR @ OVER OVER - R@ _JS-UTF8-STRING _JS-LF-ONLY
    OVER R@ _JS-COOKED _JS-LINK R@ _JS-TEMP TUCK _JS-B ! TUCK _JS-C !
    SWAP DUP C@ [CHAR] ` <> TUCK - 1+ R@ _JS-CURSOR !
    NEGATE ROT IF 2 + THEN _JS-TEMPLATE + R> DROP ;
\ Inside a substitution the lexer counts the braces it opens (the DATA of
\ the innermost substitution's link), so the brace that closes the
\ substitution resumes the template. _JS-PUNCT asks only for a template
\ part or, inside a substitution, a brace.
: _JS-SUBSTITUTION  ( operand kind ctx -- operand' kind' )
    >R CASE
        [CHAR] { OF R@ _JS-LEX-SUBST @ ?DUP IF 1 SWAP _JS-DATA +! THEN [CHAR] { ENDOF
        [CHAR] } OF R@ _JS-LEX-SUBST @ DUP IF DUP _JS-DATA @ IF -1 SWAP _JS-DATA +! [CHAR] }
            ELSE 2DROP TRUE R@ _JS-TEMPLATE-PART THEN ELSE DROP [CHAR] } THEN ENDOF
        DUP
    ENDCASE
    DUP _JS-TEMPLATE-HEAD = IF _JS-LINK R@ _JS-TEMP R@ _JS-LEX-SUBST @ OVER _JS-A ! R@ _JS-LEX-SUBST ! THEN
    DUP _JS-TEMPLATE-TAIL = IF R@ _JS-LEX-SUBST @ _JS-A @ R@ _JS-LEX-SUBST ! THEN R> DROP ;

: _JS-TAKE?  ( ch ctx -- flag )
    TUCK _JS-PEEK = IF _JS-STEP TRUE ELSE DROP FALSE THEN ;
\ A compound assignment is one _JS-OP-SET token whose operand is the kind of
\ its operator.
: _JS-SET-OR  ( kind ctx -- operand kind )
    [CHAR] = SWAP _JS-TAKE? IF _JS-OP-SET ELSE 0 SWAP THEN ;
: _JS-PUNCT  ( ctx -- operand kind )
    DUP >R _JS-PEEK R@ _JS-STEP
    DUP 127 U> OVER 0= OR IF JS-E-SYNTAX THROW THEN
    CASE
        [CHAR] = OF [CHAR] > R@ _JS-TAKE? IF 0 _JS-ARROW ELSE [CHAR] = R@ _JS-TAKE? IF
            [CHAR] = R@ _JS-TAKE? IF _JS-STRICT-EQ ELSE _JS-EQ THEN 0 SWAP
            ELSE 0 [CHAR] = THEN THEN ENDOF
        [CHAR] ! OF [CHAR] = R@ _JS-TAKE? IF
            [CHAR] = R@ _JS-TAKE? IF _JS-STRICT-NE ELSE _JS-NE THEN ELSE [CHAR] ! THEN 0 SWAP ENDOF
        [CHAR] + OF [CHAR] + R@ _JS-TAKE? IF 0 _JS-INC ELSE [CHAR] + R@ _JS-SET-OR THEN ENDOF
        [CHAR] - OF [CHAR] - R@ _JS-TAKE? IF 0 _JS-DEC ELSE [CHAR] - R@ _JS-SET-OR THEN ENDOF
        [CHAR] * OF [CHAR] * R@ _JS-TAKE? IF _JS-POW ELSE [CHAR] * THEN R@ _JS-SET-OR ENDOF
        [CHAR] < OF [CHAR] < R@ _JS-TAKE? IF _JS-SHL R@ _JS-SET-OR ELSE
            [CHAR] = R@ _JS-TAKE? IF 0 _JS-LE ELSE 0 [CHAR] < THEN THEN ENDOF
        [CHAR] > OF [CHAR] > R@ _JS-TAKE? IF [CHAR] > R@ _JS-TAKE? IF _JS-SHR ELSE _JS-SAR THEN
            R@ _JS-SET-OR ELSE [CHAR] = R@ _JS-TAKE? IF 0 _JS-GE ELSE 0 [CHAR] > THEN THEN ENDOF
        [CHAR] & OF [CHAR] & R@ _JS-TAKE? IF _JS-WORD-AND ELSE [CHAR] & THEN R@ _JS-SET-OR ENDOF
        [CHAR] | OF [CHAR] | R@ _JS-TAKE? IF _JS-WORD-OR ELSE [CHAR] | THEN R@ _JS-SET-OR ENDOF
        [CHAR] ? OF [CHAR] ? R@ _JS-TAKE? IF _JS-COALESCE R@ _JS-SET-OR ELSE
            R@ _JS-PEEK [CHAR] . = R@ _JS-SECOND _JS-DIGIT? 0= AND IF
                R@ _JS-STEP 0 _JS-OPTIONAL ELSE 0 [CHAR] ? THEN THEN ENDOF
        [CHAR] \ OF -1 R@ _JS-CURSOR +! R@ _JS-IDENTIFIER ENDOF
        [CHAR] ` OF FALSE R@ _JS-TEMPLATE-PART R@ _JS-SUBSTITUTION ENDOF
        DUP [CHAR] / = OVER [CHAR] % = OR OVER [CHAR] ^ = OR
        IF DUP R@ _JS-SET-OR ROT ELSE 0 OVER ROT THEN
        R@ _JS-LEX-SUBST @ IF -ROT R@ _JS-SUBSTITUTION ROT THEN
    ENDCASE R> DROP ;

\ A dot starts a number before a digit and an ellipsis before two more dots.
: _JS-DOT  ( ctx -- operand kind )
    DUP _JS-SECOND _JS-DIGIT? IF _JS-DECIMAL EXIT THEN
    DUP _JS-SECOND [CHAR] . = IF DUP _JS-CURSOR @ 2 + OVER _JS-END @ U< IF
        DUP _JS-CURSOR @ 2 + C@ [CHAR] . = IF 3 SWAP _JS-CURSOR +! 0 _JS-ELLIPSIS EXIT THEN THEN THEN
    _JS-PUNCT ;
\ Each token holds its operand and whether a line terminator preceded it.
: _JS-LEX  ( ctx -- )
    DUP >R _JS-TOKEN 0 R@ _JS-LEX-SUBST !
    R@ _JS-PEEK [CHAR] # = R@ _JS-SECOND [CHAR] ! = AND IF R@ _JS-LINE-COMMENT THEN
    BEGIN R@ _JS-TRIVIA R@ _JS-PEEK -1 <> WHILE R@ _JS-CURSOR @
        R@ _JS-PEEK DUP _JS-ID-START? IF DROP R@ _JS-IDENTIFIER ELSE
            DUP _JS-DIGIT? IF DROP R@ _JS-DECIMAL ELSE
                DUP [CHAR] . = IF DROP R@ _JS-DOT ELSE
                    DUP [CHAR] ' = SWAP [CHAR] " = OR
                    IF R@ _JS-QUOTED-TOKEN ELSE R@ _JS-PUNCT THEN THEN
            THEN
        THEN
        R@ _JS-TEMP R@ _JS-CURSOR @ OVER _JS-C ! DUP >R _JS-B !
        R@ _JS-AUX ! R@ _JS-DATA ! R> TUCK SWAP ! _JS-A
    REPEAT DROP 0 SWAP ! R> DROP ;
