\ Tokenize the supported ECMAScript source grammar before execution.
PROVIDED akashic-js-lexer
REQUIRE heap.f

128 CONSTANT _JS-ID
129 CONSTANT _JS-LITERAL
130 CONSTANT _JS-LET
131 CONSTANT _JS-CONST
132 CONSTANT _JS-ARROW
133 CONSTANT _JS-INC
134 CONSTANT _JS-RESERVED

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
: _JS-DIGITS  ( ctx -- )
    BEGIN DUP _JS-PEEK _JS-DIGIT? WHILE DUP _JS-STEP REPEAT DROP ;

: _JS-BLOCK-COMMENT  ( ctx -- line? )
    >R 2 R@ _JS-CURSOR +! FALSE
    BEGIN R@ _JS-PEEK DUP -1 = IF JS-E-SYNTAX THROW THEN
        DUP [CHAR] * = R@ _JS-SECOND [CHAR] / = AND IF
            DROP 2 R> _JS-CURSOR +! EXIT THEN
        _JS-LINE? OR R@ _JS-STEP
    AGAIN ;

: _JS-LINE-COMMENT  ( ctx -- )
    BEGIN DUP _JS-PEEK DUP -1 <> SWAP _JS-LINE? 0= AND
    WHILE DUP _JS-STEP REPEAT DROP ;

: _JS-TRIVIA  ( ctx -- line? )
    >R FALSE BEGIN R@ _JS-PEEK
        DUP _JS-SPACE? IF _JS-LINE? OR R@ _JS-STEP ELSE
            [CHAR] / <> IF R> DROP EXIT THEN
            R@ _JS-SECOND CASE
                [CHAR] / OF R@ _JS-LINE-COMMENT ENDOF
                [CHAR] * OF R@ _JS-BLOCK-COMMENT OR ENDOF
                R> DROP DROP EXIT
            ENDCASE
        THEN
    AGAIN ;

: _JS-LISTED?  ( name addr len -- flag )
    ROT >R BEGIN DUP WHILE
        2DUP BL SCAN 2OVER 2 PICK - R@ _JS-TEXT COMPARE 0= IF
            2DROP 2DROP R> DROP TRUE EXIT THEN
        2SWAP 2DROP DUP IF 1- SWAP 1+ SWAP THEN
    REPEAT 2DROP R> DROP FALSE ;

: _JS-WORD-KIND  ( name -- kind )
    DUP S" let" _JS-LISTED? IF DROP _JS-LET EXIT THEN
    DUP S" const" _JS-LISTED? IF DROP _JS-CONST EXIT THEN
    DUP S" break case catch class continue debugger default delete do else enum export extends" _JS-LISTED?
    OVER S" false finally for function if import in instanceof new null return super switch" _JS-LISTED? OR
    SWAP S" this throw true try typeof var void while with yield await" _JS-LISTED? OR
    IF _JS-RESERVED ELSE _JS-ID THEN ;

: _JS-IDENTIFIER  ( ctx -- operand kind )
    DUP >R _JS-CURSOR @
    BEGIN R@ _JS-PEEK _JS-ID-PART? WHILE R@ _JS-STEP REPEAT
    R@ _JS-CURSOR @ OVER - R> _JS-COPY-NAME DUP _JS-WORD-KIND ;

: _JS-DECIMAL  ( ctx -- operand kind )
    DUP >R _JS-CURSOR @
    R@ _JS-PEEK [CHAR] 0 = R@ _JS-SECOND _JS-DIGIT? AND IF JS-E-SYNTAX THROW THEN
    R@ _JS-DIGITS
    R@ _JS-PEEK [CHAR] . = IF R@ _JS-STEP R@ _JS-DIGITS THEN
    R@ _JS-PEEK 32 OR [CHAR] e = IF
        R@ _JS-STEP R@ _JS-PEEK DUP [CHAR] + = SWAP [CHAR] - = OR IF R@ _JS-STEP THEN
        R@ _JS-PEEK _JS-DIGIT? 0= IF JS-E-SYNTAX THROW THEN R@ _JS-DIGITS
    THEN
    R@ _JS-PEEK _JS-ID-START? IF JS-E-SYNTAX THROW THEN
    R@ _JS-CURSOR @ OVER - NUM-FP64 R@ _JS-WS NDEC-PARSE IF JS-E-SYNTAX THROW THEN
    R> _JS-NUM _JS-LITERAL ;

: _JS-PUNCT  ( ctx -- operand kind )
    DUP >R _JS-PEEK R@ _JS-STEP
    DUP [CHAR] = = R@ _JS-PEEK [CHAR] > = AND IF DROP R> _JS-STEP 0 _JS-ARROW EXIT THEN
    DUP [CHAR] + = R@ _JS-PEEK [CHAR] + = AND IF DROP R> _JS-STEP 0 _JS-INC EXIT THEN
    DUP [CHAR] - = R> _JS-PEEK [CHAR] - = AND IF JS-E-SYNTAX THROW THEN
    DUP 0< OVER 127 > OR OVER 0= OR IF JS-E-SYNTAX THROW THEN 0 SWAP ;

\ Each token holds its operand and whether a line terminator preceded it.
: _JS-LEX  ( ctx -- )
    DUP >R _JS-TOKEN
    R@ _JS-PEEK [CHAR] # = R@ _JS-SECOND [CHAR] ! = AND IF R@ _JS-LINE-COMMENT THEN
    BEGIN R@ _JS-TRIVIA R@ _JS-PEEK -1 <> WHILE
        R@ _JS-PEEK DUP _JS-ID-START? IF DROP R@ _JS-IDENTIFIER ELSE
            DUP _JS-DIGIT? SWAP [CHAR] . = R@ _JS-SECOND _JS-DIGIT? AND OR
            IF R@ _JS-DECIMAL ELSE R@ _JS-PUNCT THEN
        THEN
        R@ _JS-NODE DUP >R _JS-B !  R@ _JS-DATA !  R> TUCK SWAP ! _JS-A
    REPEAT DROP 0 SWAP ! R> DROP ;
