\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Compile expressions and statements to linked guest bytecode. Parser continuations
\ live on the context heap, including nested calls, function bodies and blocks.
PROVIDED akashic-js-compiler
REQUIRE lexer.f

16 CONSTANT _JO-NOP
17 CONSTANT _JO-LITERAL
18 CONSTANT _JO-READ
19 CONSTANT _JO-VALUE
20 CONSTANT _JO-INIT
21 CONSTANT _JO-INC
22 CONSTANT _JO-POSTINC
23 CONSTANT _JO-ADD
24 CONSTANT _JO-SUB
25 CONSTANT _JO-MUL
26 CONSTANT _JO-DIV
27 CONSTANT _JO-EQ
28 CONSTANT _JO-NE
29 CONSTANT _JO-STRICTEQ
30 CONSTANT _JO-STRICTNE
31 CONSTANT _JO-LT
32 CONSTANT _JO-LE
33 CONSTANT _JO-GT
34 CONSTANT _JO-GE
35 CONSTANT _JO-NOT
36 CONSTANT _JO-POS
37 CONSTANT _JO-NEG
38 CONSTANT _JO-TYPEOF
39 CONSTANT _JO-FUNCTION
40 CONSTANT _JO-PRECALL
41 CONSTANT _JO-CALL
42 CONSTANT _JO-NEW
43 CONSTANT _JO-RETURN
44 CONSTANT _JO-COMPLETE
45 CONSTANT _JO-DROP
46 CONSTANT _JO-DUP
47 CONSTANT _JO-SET
48 CONSTANT _JO-GETPROP
49 CONSTANT _JO-PROPERTY
50 CONSTANT _JO-OBJECT
51 CONSTANT _JO-ARRAY
52 CONSTANT _JO-DEFINE
53 CONSTANT _JO-APPEND
54 CONSTANT _JO-HOLE
55 CONSTANT _JO-TRUE
56 CONSTANT _JO-FALSE
57 CONSTANT _JO-NULL
58 CONSTANT _JO-THIS
59 CONSTANT _JO-JUMP
60 CONSTANT _JO-FALSEJUMP
61 CONSTANT _JO-TRUEKEEP
62 CONSTANT _JO-FALSEKEEP
63 CONSTANT _JO-ENTER
64 CONSTANT _JO-LEAVE
65 CONSTANT _JO-BREAK
66 CONSTANT _JO-TRY
67 CONSTANT _JO-ENDTRY
68 CONSTANT _JO-THROW
69 CONSTANT _JO-INSTANCEOF
75 CONSTANT _JO-KEY
76 CONSTANT _JO-DEFINE-KEY
80 CONSTANT _JO-READ-VALUE
81 CONSTANT _JO-GETPROP-VALUE
89 CONSTANT _JO-MOD
90 CONSTANT _JO-POW
91 CONSTANT _JO-SHL
92 CONSTANT _JO-SAR
93 CONSTANT _JO-SHR
94 CONSTANT _JO-BITAND
95 CONSTANT _JO-BITOR
96 CONSTANT _JO-BITXOR
97 CONSTANT _JO-IN
98 CONSTANT _JO-BITNOT
99 CONSTANT _JO-VOID
100 CONSTANT _JO-DELETE
101 CONSTANT _JO-DEC
102 CONSTANT _JO-POSTDEC
103 CONSTANT _JO-OPTIONAL
104 CONSTANT _JO-NIPREF
105 CONSTANT _JO-NOTNULLKEEP
106 CONSTANT _JO-COPY-ENV
108 CONSTANT _JO-DEFINE-ACCESSOR
109 CONSTANT _JO-READ-SLOT
110 CONSTANT _JO-READ-SLOT-VALUE
111 CONSTANT _JO-INIT-SLOT
112 CONSTANT _JO-READ-GLOBAL
113 CONSTANT _JO-READ-GLOBAL-VALUE
114 CONSTANT _JO-READ-CACHED
115 CONSTANT _JO-READ-CACHED-VALUE
116 CONSTANT _JO-INTRINSIC
117 CONSTANT _JO-CALL-WITH
118 CONSTANT _JO-CONSTRUCT-WITH
119 CONSTANT _JO-LIBFN
120 CONSTANT _JO-CALL-SPREAD
121 CONSTANT _JO-FORIN-START
122 CONSTANT _JO-FORIN-NEXT
123 CONSTANT _JO-NATIVE-ARG
124 CONSTANT _JO-LENGTH-UINT32
125 CONSTANT _JO-LENGTH-NUMBER
126 CONSTANT _JO-TO-FINALLY
127 CONSTANT _JO-FINALLY
128 CONSTANT _JO-ENDFINALLY
129 CONSTANT _JO-RAW
130 CONSTANT _JO-DEFINED-KEEP
131 CONSTANT _JO-TO-STRING
132 CONSTANT _JO-TEMPLATE-OBJECT
133 CONSTANT _JO-ENTER-VAR
134 CONSTANT _JO-SET-PROTO
135 CONSTANT _JO-ITER-METHOD
136 CONSTANT _JO-ITER-CALL
137 CONSTANT _JO-ITER-GOT
138 CONSTANT _JO-ITER-NEXT
139 CONSTANT _JO-ITER-RESULT
140 CONSTANT _JO-ITER-DONE
141 CONSTANT _JO-ITER-VALUE
142 CONSTANT _JO-ITER-CLOSE
143 CONSTANT _JO-ITER-RETURN
144 CONSTANT _JO-SET-UNDER
145 CONSTANT _JO-SPREAD-APPEND
146 CONSTANT _JO-LIST-OF
147 CONSTANT _JO-CALL-LIST
148 CONSTANT _JO-NEW-LIST
149 CONSTANT _JO-COPY-DATA
150 CONSTANT _JO-DSTEP-NEXT
151 CONSTANT _JO-DSTEP-DONE
152 CONSTANT _JO-DSTEP-VALUE
153 CONSTANT _JO-PAT-FINISH
154 CONSTANT _JO-PAT-THROW-CLOSE
155 CONSTANT _JO-PAT-OBJECT
156 CONSTANT _JO-GETV
157 CONSTANT _JO-GETV-KEYED
158 CONSTANT _JO-LIST-KEY
159 CONSTANT _JO-OBJ-REST

1 CONSTANT _JP-EXPR
3 CONSTANT _JP-REST
4 CONSTANT _JP-RESOLVE
5 CONSTANT _JP-EMIT
6 CONSTANT _JP-EXPECT
7 CONSTANT _JP-BIN-END
8 CONSTANT _JP-ARG
9 CONSTANT _JP-ARG-END
10 CONSTANT _JP-MEMBER-END
11 CONSTANT _JP-NEW-END
12 CONSTANT _JP-PROP
13 CONSTANT _JP-ARRAY
14 CONSTANT _JP-ARRAY-END
15 CONSTANT _JP-OBJ
16 CONSTANT _JP-OBJ-END
17 CONSTANT _JP-FN-END
18 CONSTANT _JP-STMTS
19 CONSTANT _JP-STMT
22 CONSTANT _JP-DECL-END
23 CONSTANT _JP-IF-COND
24 CONSTANT _JP-IF-ELSE
25 CONSTANT _JP-LABEL
26 CONSTANT _JP-BLOCK-END
27 CONSTANT _JP-EXPR-END
28 CONSTANT _JP-RETURN
29 CONSTANT _JP-THROW
30 CONSTANT _JP-FOR-TEST
31 CONSTANT _JP-FOR-COND
32 CONSTANT _JP-FOR-UPDATE
34 CONSTANT _JP-LOOP-END
35 CONSTANT _JP-WHILE-COND
36 CONSTANT _JP-TRY-END
38 CONSTANT _JP-SWITCH-BEGIN
39 CONSTANT _JP-CLAUSE
40 CONSTANT _JP-CASE-BODY
41 CONSTANT _JP-SWITCH-END
42 CONSTANT _JP-TERNARY-ELSE
43 CONSTANT _JP-STORE-END
44 CONSTANT _JP-OBJ-KEY
45 CONSTANT _JP-PAREN-END
46 CONSTANT _JP-LOGIC-END
47 CONSTANT _JP-COALESCE-END
48 CONSTANT _JP-LOGIC-SET-END
49 CONSTANT _JP-DO-WHILE
50 CONSTANT _JP-DO-COND
51 CONSTANT _JP-LABELLED-END
52 CONSTANT _JP-OBJ-METHOD-END
53 CONSTANT _JP-SUBSTMT
54 CONSTANT _JP-FORIN-END
55 CONSTANT _JP-FORIN-LOOP-END
56 CONSTANT _JP-FINALLY
57 CONSTANT _JP-FINALLY-END
60 CONSTANT _JP-PARAM-END
61 CONSTANT _JP-BODY-END
62 CONSTANT _JP-TEMPLATE-SPAN
63 CONSTANT _JP-TAG-SPAN
64 CONSTANT _JP-FOROF-END
65 CONSTANT _JP-FOROF-LOOP-END
66 CONSTANT _JP-FOROF-LHS
67 CONSTANT _JP-ARRAY-SPREAD
68 CONSTANT _JP-SPREAD-ARG
69 CONSTANT _JP-OBJ-SPREAD
70 CONSTANT _JP-APAT-ELEM
71 CONSTANT _JP-APAT-NEXT
72 CONSTANT _JP-APAT-REST-END
73 CONSTANT _JP-ARRAY-REST-TARGET
74 CONSTANT _JP-OPAT-PROP
75 CONSTANT _JP-OPAT-KEY
76 CONSTANT _JP-OPAT-NEXT
77 CONSTANT _JP-OPAT-REST-END
78 CONSTANT _JP-OBJ-REST-TARGET
79 CONSTANT _JP-PAT-TARGET-END
80 CONSTANT _JP-PAT-DEFAULT-END
81 CONSTANT _JP-PAT-NESTED-END
82 CONSTANT _JP-PAT-RESTORE
83 CONSTANT _JP-DECL-PATTERN
84 CONSTANT _JP-ASSIGN-PATTERN
85 CONSTANT _JP-FOROF-PATTERN
86 CONSTANT _JP-CATCH-BODY
87 CONSTANT _JP-PATTERN-PARAM
88 CONSTANT _JP-PARAM-PAT-DEFAULT
89 CONSTANT _JP-PARAM-PATTERN-END
90 CONSTANT _JP-ASSIGN-START

\ Flow frames: a loop takes continue as well as break; a labelled statement
\ other than a loop takes only break to its label; a switch takes break. A
\ try statement with a finally clause has a frame that break, continue and
\ return pass through, until its finally block begins.
226 CONSTANT _JS-LOOP-KIND
227 CONSTANT _JS-LABEL-KIND
228 CONSTANT _JS-FINALLY-KIND

: _JS-TOKEN-KIND  ( token -- kind )  ?DUP IF _JS-KIND @ ELSE 0 THEN ;
: _JS-NEXT-KIND  ( ctx -- kind )  _JS-TOKEN @ _JS-TOKEN-KIND ;
: _JS-TAKE  ( ctx -- token )
    DUP _JS-TOKEN @ DUP 0= IF JS-E-SYNTAX THROW THEN
    DUP _JS-C @ 2 PICK _JS-CURSOR !
    TUCK _JS-A @ SWAP _JS-TOKEN ! ;
: _JS-EXPECT  ( kind ctx -- )
    _JS-TAKE _JS-KIND @ <> IF JS-E-SYNTAX THROW THEN ;
: _JS-ACCEPT  ( kind ctx -- flag )
    2DUP _JS-NEXT-KIND = IF _JS-TAKE 2DROP TRUE ELSE 2DROP FALSE THEN ;
\ Strict code reserves seven names beyond the keywords.
: _JS-STRICT-RESERVED?  ( name -- flag )
    DUP _JS-DATA @ 12 21 WITHIN 0= IF DROP FALSE EXIT THEN
    DUP _JS-HEADER + W@ CASE
        [CHAR] i OF DUP S" implements" _JS-SPELLS? SWAP S" interface" _JS-SPELLS? OR ENDOF
        [CHAR] p OF DUP S" public" _JS-SPELLS? OVER S" package" _JS-SPELLS? OR
            OVER S" private" _JS-SPELLS? OR SWAP S" protected" _JS-SPELLS? OR ENDOF
        [CHAR] s OF S" static" _JS-SPELLS? ENDOF
        NIP FALSE SWAP
    ENDCASE ;
: _JS-CHECK-NAME  ( name ctx -- name )
    _JS-STRICT @ IF DUP _JS-STRICT-RESERVED? IF JS-E-SYNTAX THROW THEN THEN ;
: _JS-TAKE-NAME  ( ctx -- name )
    DUP >R _JS-TAKE DUP _JS-KIND @ _JS-ID <> IF JS-E-SYNTAX THROW THEN _JS-B @ R> _JS-CHECK-NAME ;

: _JS-IN-LIST  ( instruction ctx -- )
    _JS-TAIL >R DUP R@ @ ! _JS-A R> ! ;
: _JS-EMIT  ( op ctx -- instruction )
    DUP >R _JS-NODE DUP R> _JS-IN-LIST ;
: _JS-OP  ( op ctx -- )  _JS-EMIT DROP ;
: _JS-OPERAND  ( operand op ctx -- )  _JS-EMIT _JS-B ! ;
: _JS-PLAN  ( operand action ctx -- )
    DUP >R _JS-WORK-LINK DUP >R _JS-DATA !
    R@ _JS-B ! R> R> _JS-TASKS _JS-PREPEND ;
: _JS-JOB  ( action ctx -- )  0 -ROT _JS-PLAN ;
: _JS-EXPR  ( min ctx -- )  _JP-EXPR SWAP _JS-PLAN ;
: _JS-LABEL  ( ctx -- label )  _JO-NOP SWAP _JS-NODE ;
: _JS-MARK-LABEL  ( label ctx -- )  _JS-IN-LIST ;
: _JS-JUMP  ( label ctx -- )  _JO-JUMP SWAP _JS-OPERAND ;
: _JS-EMIT-LATER  ( op ctx -- )  _JP-EMIT SWAP _JS-PLAN ;
: _JS-RVALUE  ( ctx -- )
    DUP _JS-LVALUE @ 0= IF DROP EXIT THEN
    DUP _JS-TAIL @ 0 _JS-A - _JS-KIND DUP @ CASE
        _JO-READ OF _JO-READ-VALUE SWAP ! ENDOF
        _JO-GETPROP OF _JO-GETPROP-VALUE SWAP ! ENDOF
        SWAP DROP OVER _JO-VALUE SWAP _JS-OP
    ENDCASE _JS-LVALUE 0 SWAP ! ;
: _JS-NONREF  ( ctx -- )  _JS-LVALUE 0 SWAP ! ;
: _JS-LAST  ( ctx -- instruction )  _JS-TAIL @ 0 _JS-A - ;
: _JS-REF-RESULT  ( ctx -- )  _JS-LVALUE TRUE SWAP ! ;
: _JS-RESTRICTED-NAME?  ( name -- flag )
    DUP S" eval" _JS-SPELLS? SWAP S" arguments" _JS-SPELLS? OR ;
\ Strict code cannot assign to eval or arguments.
: _JS-NEED-REF  ( ctx -- )
    DUP _JS-LVALUE @ 0= IF JS-E-SYNTAX THROW THEN
    DUP _JS-STRICT @ IF _JS-LAST DUP _JS-KIND @ _JO-READ = IF
        _JS-B @ _JS-RESTRICTED-NAME? IF JS-E-SYNTAX THROW THEN ELSE DROP THEN ELSE DROP THEN ;

\ Each token kind's bracket: 1 opens and 255 closes, whatever the shape.
CREATE _JS-BRACKETS  256 ALLOT  _JS-BRACKETS 256 0 FILL
: _JS-BRACKET!  ( bracket kind -- )  _JS-BRACKETS + C! ;
1 CHAR ( _JS-BRACKET!  1 CHAR [ _JS-BRACKET!  1 CHAR { _JS-BRACKET!
255 CHAR ) _JS-BRACKET!  255 CHAR ] _JS-BRACKET!  255 CHAR } _JS-BRACKET!
: _JS-NESTING  ( kind -- n )  _JS-BRACKETS + C@ DUP 255 = IF DROP -1 THEN ;
\ The token after the group an opening bracket starts, which the closing
\ bracket that brings the count of open brackets back to zero ends. A scan
\ records in D of each opener it passes the token after that opener's
\ group, so no group is scanned twice; E links the openers still open.
: _JS-SKIP-GROUP  ( opener -- token' )
    DUP _JS-D @ ?DUP IF NIP EXIT THEN
    DUP DUP _JS-A @ BEGIN DUP 0= IF JS-E-SYNTAX THROW THEN
        DUP _JS-KIND @ _JS-BRACKETS + C@ ?DUP IF
            1 = IF DUP _JS-D @ ?DUP IF NIP ELSE 2DUP _JS-E ! NIP DUP _JS-A @ THEN
            ELSE _JS-A @ 2DUP SWAP _JS-D ! OVER 3 PICK = IF NIP NIP EXIT THEN SWAP _JS-E @ SWAP THEN
        ELSE _JS-A @ THEN
    AGAIN ;
\ Arrow parameters: a name, or a parenthesized list before =>; a list whose
\ names run into a default is read to its closing parenthesis.
\ Past one item of what may be an arrow's parameter list: a name, a comma,
\ an ellipsis or a bracketed pattern (FALSE at anything else).
: _JS-ARROW-ITEM  ( token -- token' flag )
    DUP _JS-TOKEN-KIND DUP [CHAR] [ = OVER [CHAR] { = OR IF DROP _JS-SKIP-GROUP TRUE EXIT THEN
    DUP _JS-ID = OVER [CHAR] , = OR SWAP _JS-ELLIPSIS = OR IF _JS-A @ TRUE ELSE FALSE THEN ;
: _JS-ARROW-AHEAD?  ( token -- flag )
    DUP _JS-TOKEN-KIND _JS-ID = IF _JS-A @ _JS-TOKEN-KIND _JS-ARROW = EXIT THEN
    DUP _JS-TOKEN-KIND [CHAR] ( <> IF DROP FALSE EXIT THEN
    DUP _JS-A @ BEGIN _JS-ARROW-ITEM 0= UNTIL
    DUP _JS-TOKEN-KIND [CHAR] = = IF DROP _JS-SKIP-GROUP ELSE NIP
        DUP _JS-TOKEN-KIND [CHAR] ) <> IF DROP FALSE EXIT THEN _JS-A @ THEN
    _JS-TOKEN-KIND _JS-ARROW = ;

\ A scope's DATA holds its flags (1 a function's or script's var scope, 2 one
\ that sloppy direct eval can extend, 4 a function expression's own name)
\ and, from bit 8, how many bindings it has, one slot each in its run-time
\ environment. Its AUX lists the names compiled in it that await resolution.
: _JS-NEW-SCOPE  ( flags parent ctx -- scope )
    _JS-ENVIRONMENT SWAP _JS-NODE >R R@ _JS-A ! R@ _JS-DATA ! R> ;
: _JS-VAR-SCOPE  ( scope -- scope )
    BEGIN DUP _JS-DATA @ 1 AND 0= WHILE _JS-A @ REPEAT ;
\ A new binding takes the next slot of its scope's environment.
: _JS-SCOPE-ADD  ( name flags scope ctx -- binding )
    OVER _JS-DATA @ 8 RSHIFT >R 256 2 PICK _JS-DATA +!
    SWAP _JS-B SWAP _JS-ADD-BINDING R> OVER _JS-AUX ! ;
\ A name awaits the end of the scope it was compiled in.
: _JS-PENDING  ( instruction ctx -- )
    >R _JS-LINK R@ _JS-TEMP TUCK _JS-B ! R> _JS-SCOPE @ _JS-AUX _JS-PREPEND ;
: _JS-NAME-OP  ( name op ctx -- )
    >R R@ _JS-EMIT TUCK _JS-B ! R@ _JS-STRICT @ OVER _JS-DATA ! R> _JS-PENDING ;
\ When a scope ends, each name it declares becomes a slot access, hops
\ environments out (AUX holds hops << 32 | slot); any other name moves to
\ the enclosing scope one environment further out. A name passing through a
\ scope that sloppy direct eval can extend stays a lookup.
: _JS-SLOT-KIND  ( kind -- kind' )
    CASE _JO-READ OF _JO-READ-SLOT ENDOF _JO-READ-VALUE OF _JO-READ-SLOT-VALUE ENDOF
        _JO-INIT OF _JO-INIT-SLOT ENDOF JS-E-INTERNAL THROW ENDCASE ;
: _JS-RESOLVE-ONE  ( entry scope ctx -- )
    >R OVER _JS-B @ _JS-B @ OVER _JS-B @ _JS-FIND ?DUP IF
        NIP _JS-AUX @ OVER _JS-DATA @ 32 LSHIFT OR OVER _JS-B @ _JS-AUX !
        _JS-B @ DUP _JS-KIND @ _JS-SLOT-KIND SWAP _JS-KIND ! R> DROP EXIT THEN
    DUP _JS-DATA @ 2 AND IF 2DROP R> DROP EXIT THEN
    DUP _JS-DATA @ 8 AND 0= IF 1 2 PICK _JS-DATA +! THEN
    _JS-A @ ?DUP 0= IF DROP R> DROP EXIT THEN _JS-AUX _JS-PREPEND R> DROP ;
: _JS-RESOLVE-SCOPE  ( scope ctx -- )
    >R DUP _JS-AUX @ 0 2 PICK _JS-AUX ! BEGIN ?DUP WHILE
        DUP _JS-A @ SWAP 2 PICK R@ _JS-RESOLVE-ONE REPEAT DROP R> DROP ;
\ A name that reaches a Script's top scope is global: it skips the
\ environments compilation proved cannot hold it. Eval code's names stay
\ lookups through the caller's environments.
: _JS-GLOBAL-KIND  ( kind -- kind' )
    CASE _JO-READ OF _JO-READ-GLOBAL ENDOF _JO-READ-VALUE OF _JO-READ-GLOBAL-VALUE ENDOF
        DUP ENDCASE ;
: _JS-RESOLVE-GLOBAL  ( scope ctx -- )
    DROP _JS-AUX DUP @ 0 ROT ! BEGIN ?DUP WHILE
        DUP _JS-B @ DUP _JS-KIND @ _JS-GLOBAL-KIND SWAP _JS-KIND ! _JS-A @ REPEAT ;
\ A var declaration passes through the blocks between it and its function. It
\ conflicts with a lexical declaration of its name in any of them, before or
\ after it, so each block keeps the names passing through in E. A catch
\ parameter (flag 128) allows a var of its name.
: _JS-PASSING?  ( name scope -- flag )
    _JS-E @ BEGIN DUP WHILE 2DUP _JS-B @ _JS-NAME= IF 2DROP TRUE EXIT THEN _JS-A @ REPEAT 2DROP FALSE ;
: _JS-VAR-THROUGH  ( name scope ctx -- )
    >R BEGIN DUP _JS-DATA @ 1 AND 0= WHILE
        2DUP _JS-B @ _JS-FIND ?DUP IF _JS-DATA @ 128 AND 0= IF JS-E-SYNTAX THROW THEN THEN
        _JS-LINK R@ _JS-NODE 2 PICK OVER _JS-B ! OVER _JS-E @ OVER _JS-A ! OVER _JS-E !
        _JS-A @ REPEAT 2DROP R> DROP ;
: _JS-DECLARE  ( name flags ctx -- binding )
    >R R@ _JS-STRICT @ IF OVER _JS-RESTRICTED-NAME? IF JS-E-SYNTAX THROW THEN THEN
    DUP 8 AND IF OVER R@ _JS-SCOPE @ R@ _JS-VAR-THROUGH
    ELSE OVER R@ _JS-SCOPE @ _JS-PASSING? IF JS-E-SYNTAX THROW THEN THEN
    R@ _JS-SCOPE @ OVER 8 AND IF _JS-VAR-SCOPE THEN
    DUP _JS-B @ 3 PICK SWAP _JS-FIND ?DUP IF
        DUP _JS-DATA @ 8 AND 3 PICK 8 AND AND 0= IF JS-E-SYNTAX THROW THEN
        >R DROP 2DROP R> R> DROP EXIT
    THEN R> _JS-SCOPE-ADD ;

: _JS-PARAM-COUNT  ( formal -- n )
    0 SWAP BEGIN DUP WHILE _JS-A @ SWAP 1+ SWAP REPEAT DROP ;
\ A parameter's formal binding carries the flags its argument binds with:
\ initialized (2) unless a default precedes or is its own, which leaves it
\ to the code at the top of the function. A sloppy function that is neither
\ an arrow nor a method may repeat a parameter name; the last one binds, so
\ an earlier one is marked (flag 1) and takes no binding when called. Past
\ a default or pattern a list refuses a name it already binds.
: _JS-PARAM  ( code ctx -- formal )
    DUP >R _JS-TAKE-NAME R@ _JS-STRICT @ IF DUP _JS-RESTRICTED-NAME? IF JS-E-SYNTAX THROW THEN THEN
    OVER _JS-DATA @ 96 AND IF DUP R@ _JS-SCOPE @ _JS-B @ _JS-FIND IF JS-E-SYNTAX THROW THEN THEN
    OVER _JS-B @ OVER SWAP _JS-FIND ?DUP IF
        R@ _JS-STRICT @ 3 PICK _JS-DATA @ 18 AND OR IF JS-E-SYNTAX THROW THEN
        DUP _JS-DATA @ 1 OR SWAP _JS-DATA ! THEN
    DUP 10 R@ _JS-DECLARE DROP OVER _JS-DATA @ 32 AND IF 8 ELSE 10 THEN
    2 PICK _JS-B R> _JS-ADD-BINDING NIP ;

: _JS-AS-END?  ( token -- flag )
    DUP 0= IF DROP TRUE EXIT THEN
    DUP _JS-KIND @ [CHAR] } = SWAP _JS-DATA @ OR ;
: _JS-STMT-END  ( ctx -- )
    [CHAR] ; OVER _JS-ACCEPT IF DROP EXIT THEN
    _JS-TOKEN @ _JS-AS-END? 0= IF JS-E-SYNTAX THROW THEN ;

\ The precedence of each binary or postfix operator, and zero for any other
\ token. Comma, at zero, separates expressions only where the grammar allows.
CREATE _JS-PRECS  192 ALLOT  _JS-PRECS 192 0 FILL
: _JS-PREC!  ( precedence kind -- )  _JS-PRECS + C! ;
: _JS-PREC  ( kind -- precedence )  DUP 192 U< IF _JS-PRECS + C@ ELSE DROP 0 THEN ;
1 CHAR = _JS-PREC!  1 _JS-OP-SET _JS-PREC!  2 CHAR ? _JS-PREC!
3 _JS-WORD-OR _JS-PREC!  3 _JS-COALESCE _JS-PREC!  4 _JS-WORD-AND _JS-PREC!
5 CHAR | _JS-PREC!  6 CHAR ^ _JS-PREC!  7 CHAR & _JS-PREC!
8 _JS-EQ _JS-PREC!  8 _JS-NE _JS-PREC!  8 _JS-STRICT-EQ _JS-PREC!  8 _JS-STRICT-NE _JS-PREC!
9 CHAR < _JS-PREC!  9 CHAR > _JS-PREC!  9 _JS-LE _JS-PREC!  9 _JS-GE _JS-PREC!
9 _JS-INSTANCEOF _JS-PREC!  9 _JS-IN _JS-PREC!
10 _JS-SHL _JS-PREC!  10 _JS-SAR _JS-PREC!  10 _JS-SHR _JS-PREC!
11 CHAR + _JS-PREC!  11 CHAR - _JS-PREC!
12 CHAR * _JS-PREC!  12 CHAR / _JS-PREC!  12 CHAR % _JS-PREC!  13 _JS-POW _JS-PREC!
15 _JS-INC _JS-PREC!  15 _JS-DEC _JS-PREC!  16 CHAR ( _JS-PREC!
17 CHAR . _JS-PREC!  17 CHAR [ _JS-PREC!  17 _JS-OPTIONAL _JS-PREC!
17 _JS-TEMPLATE _JS-PREC!  17 _JS-TEMPLATE-HEAD _JS-PREC!
: _JS-DIRECTIVE-END?  ( next -- flag )
    DUP _JS-TOKEN-KIND DUP [CHAR] ; = OVER [CHAR] } = OR OVER 0= OR
    IF 2DROP TRUE EXIT THEN
    SWAP _JS-DATA @ 0= IF DROP FALSE EXIT THEN
    DUP _JS-INC = OVER _JS-DEC = OR IF DROP TRUE ELSE _JS-PREC 0= THEN ;

: _JS-DIRECTIVES  ( ctx -- )
    DUP >R _JS-TOKEN @ BEGIN DUP _JS-TOKEN-KIND DUP _JS-QUOTED = SWAP _JS-ESCAPED = OR WHILE
        DUP _JS-A @ DUP _JS-DIRECTIVE-END? 0= IF
            2DROP R> DROP EXIT THEN
        OVER _JS-KIND @ _JS-QUOTED = IF OVER _JS-B @ S" use strict" _JS-SPELLS? IF
            1 R@ _JS-STRICT ! THEN THEN
        NIP DUP _JS-TOKEN-KIND [CHAR] ; = IF _JS-A @ THEN
    REPEAT DROP R> DROP ;

\ Strict code holds a function's own name and parameters to strict rules:
\ neither may be eval or arguments, and no parameter name repeats. A method's
\ name is a property key, not a binding.
: _JS-STRICT-PARAMS  ( code -- )
    DUP _JS-DATA @ 16 AND 0= IF DUP _JS-D @ ?DUP IF
        DUP _JS-RESTRICTED-NAME? SWAP _JS-STRICT-RESERVED? OR IF JS-E-SYNTAX THROW THEN THEN THEN
    _JS-B @ BEGIN ?DUP WHILE DUP _JS-DATA @ 1 AND IF JS-E-SYNTAX THROW THEN
        DUP _JS-B @ DUP _JS-RESTRICTED-NAME? SWAP _JS-STRICT-RESERVED? OR IF JS-E-SYNTAX THROW THEN
        _JS-A @ REPEAT ;

\ A scope that makes an environment when entered; a function body after
\ parameters with defaults is one (flag 1, a var scope).
: _JS-SCOPE-BLOCK  ( flags ctx -- scope )
    >R DUP 1 AND IF _JO-ENTER-VAR ELSE _JO-ENTER THEN SWAP R@ _JS-SCOPE @ R@ _JS-NEW-SCOPE
    DUP R@ _JS-SCOPE ! SWAP R@ _JS-EMIT 2DUP _JS-B ! OVER _JS-F ! R> DROP ;
\ After the parameters: a list with a default (flag 32) or a rest parameter
\ (64) may not repeat a name, and its function's body may not hold a use
\ strict directive; after a default the body declares its vars and functions
\ in a scope of its own.
: _JS-FN-BODY  ( code ctx -- )
    >R DUP _JS-DATA @ 96 AND IF DUP _JS-B @ BEGIN ?DUP WHILE
        DUP _JS-DATA @ 1 AND IF JS-E-SYNTAX THROW THEN _JS-A @ REPEAT THEN
    DUP _JS-DATA @ 2 AND IF R@ _JS-TAKE DUP _JS-KIND @ _JS-ARROW <>
        SWAP _JS-DATA @ OR IF JS-E-SYNTAX THROW THEN THEN
    [CHAR] { R@ _JS-ACCEPT IF
        R@ _JS-STRICT @ 0 R@ _JS-STRICT ! R@ _JS-DIRECTIVES R@ _JS-STRICT @
        DUP 3 PICK _JS-DATA @ 96 AND 0<> AND IF JS-E-SYNTAX THROW THEN OR R@ _JS-STRICT !
        R@ _JS-STRICT @ OVER _JS-DATA @ OR OVER _JS-DATA !
        R@ _JS-STRICT @ IF DUP _JS-STRICT-PARAMS THEN _JO-LITERAL R@ _JS-EMIT-LATER
        DUP _JS-DATA @ 32 AND IF 1 R@ _JS-SCOPE-BLOCK _JP-BODY-END R@ _JS-PLAN THEN
        [CHAR] } _JP-STMTS R@ _JS-PLAN
    ELSE DUP _JS-DATA @ 2 AND 0= IF JS-E-SYNTAX THROW THEN
        1 R@ _JS-EXPR THEN DROP R> DROP ;
\ Parameters: from the first one with a default on, code at the top of the
\ function initializes each in order from its argument (READ, RAW, INIT),
\ or from its default when the argument is undefined. The body follows the
\ list's closing parenthesis. The code records the
\ count of parameters before the first default, plus one, from bit 32.
: _JS-FIRST-DEFAULT  ( code -- )
    DUP _JS-DATA @ 32 RSHIFT IF DROP EXIT THEN
    DUP _JS-B @ _JS-PARAM-COUNT 32 LSHIFT 32 OR OVER _JS-DATA @ OR SWAP _JS-DATA ! ;
\ A rest parameter ends the list and takes no default; after a default the
\ code at the top initializes it as it does the others, and a pattern takes
\ its array as a pattern parameter takes its argument.
: _JS-REST-PARAM  ( code ctx -- )
    >R DUP _JS-DATA DUP @ 64 OR SWAP ! R@ _JS-NEXT-KIND DUP [CHAR] [ = SWAP [CHAR] { = OR IF
        R@ _JS-TOKEN @ _JS-SKIP-GROUP _JS-TOKEN-KIND [CHAR] ) <> IF JS-E-SYNTAX THROW THEN
        _JP-PATTERN-PARAM R> _JS-PLAN EXIT THEN
    DUP R@ _JS-PARAM OVER _JS-DATA @ 32 AND IF
        _JS-B @ DUP _JO-READ R@ _JS-NAME-OP _JO-RAW R@ _JS-OP _JO-INIT R@ _JS-NAME-OP ELSE DROP THEN
    [CHAR] ) R@ _JS-EXPECT R> _JS-FN-BODY ;
: _JS-PARAM-NEXT  ( code ctx -- )
    >R BEGIN [CHAR] ) R@ _JS-ACCEPT IF R> _JS-FN-BODY EXIT THEN
        _JS-ELLIPSIS R@ _JS-ACCEPT IF R> _JS-REST-PARAM EXIT THEN
        R@ _JS-NEXT-KIND DUP [CHAR] [ = SWAP [CHAR] { = OR IF _JP-PATTERN-PARAM R> _JS-PLAN EXIT THEN
        DUP R@ _JS-PARAM [CHAR] = R@ _JS-ACCEPT IF
            OVER _JS-FIRST-DEFAULT DUP _JS-DATA DUP @ -3 AND SWAP ! _JS-B @
            DUP _JO-READ R@ _JS-NAME-OP _JO-RAW R@ _JS-OP
            _JS-LINK R@ _JS-TEMP TUCK _JS-B ! TUCK _JS-A ! R@ _JS-LABEL OVER _JS-C !
            DUP _JS-C @ _JO-DEFINED-KEEP R@ _JS-OPERAND R@ _JS-TAIL @ OVER _JS-D !
            _JP-PARAM-END R@ _JS-PLAN 1 R> _JS-EXPR EXIT THEN
        OVER _JS-DATA @ 32 AND IF _JS-B @ DUP _JO-READ R@ _JS-NAME-OP _JO-RAW R@ _JS-OP
            _JO-INIT R@ _JS-NAME-OP ELSE DROP THEN
        [CHAR] , R@ _JS-ACCEPT 0=
    UNTIL [CHAR] ) R@ _JS-EXPECT R> _JS-FN-BODY ;

\ A function descriptor owns its code in A, reverse parameters in B, scope in C
\ and optional name in D. The flags select strict calls, arrows and the
\ self binding of a named function expression.
: _JS-NAME-SCOPE  ( name ctx -- )
    >R 4 R@ _JS-SCOPE @ R@ _JS-NEW-SCOPE DUP R@ _JS-SCOPE ! 3 SWAP R> _JS-SCOPE-ADD DROP ;
: _JS-FN-START  ( code ctx -- )
    >R _JS-LINK R@ _JS-TEMP
    R@ _JS-TAIL @ OVER _JS-A !  R@ _JS-SCOPE @ OVER _JS-B !
    R@ _JS-OWNER @ OVER _JS-C ! R@ _JS-BREAK-TARGET @ OVER _JS-D !
    R@ _JS-STRICT @ OVER _JS-DATA !
    _JP-FN-END R@ _JS-PLAN
    R@ _JS-OWNER @ OVER _JS-F !
    DUP R@ _JS-OWNER ! DUP _JS-A R@ _JS-TAIL !
    DUP _JS-DATA @ 4 AND IF DUP _JS-D @ R@ _JS-NAME-SCOPE THEN
    1 R@ _JS-SCOPE @ R@ _JS-NEW-SCOPE DUP R@ _JS-SCOPE ! OVER _JS-C !
    0 R@ _JS-BREAK-TARGET ! DUP _JS-DATA @ 2 AND R@ _JS-NEXT-KIND _JS-ID = AND IF
        DUP R@ _JS-PARAM DROP R> _JS-FN-BODY EXIT THEN [CHAR] ( R@ _JS-EXPECT R> _JS-PARAM-NEXT ;
\ Once a function's names are resolved its scope drops the link to its
\ defining scope, which only compilation needs, so a closure does not keep
\ that Script's scope templates alive.
: _JS-FN-END  ( frame ctx -- )
    >R R@ _JS-RVALUE _JO-RETURN R@ _JS-OP
    R@ _JS-SCOPE @ DUP R@ _JS-RESOLVE-SCOPE DUP _JS-A @ 0 ROT _JS-A !
    DUP _JS-DATA @ 4 AND IF DUP R@ _JS-RESOLVE-SCOPE 0 SWAP _JS-A ! ELSE DROP THEN
    R@ _JS-OWNER @ DUP _JS-F 0 SWAP ! DUP _JS-AUX DUP @ 0 ROT !
    R@ _JS-CURSOR @ OVER - DUP _JS-LINK R@ _JS-ALLOC
    2DUP _JS-DATA ! DUP 4 ROLL _JS-E ! _JS-HEADER + SWAP CMOVE
    DUP _JS-A @ R@ _JS-TAIL ! DUP _JS-B @ R@ _JS-SCOPE !
    DUP _JS-C @ R@ _JS-OWNER ! DUP _JS-D @ R@ _JS-BREAK-TARGET !
    _JS-DATA @ R@ _JS-STRICT ! R> _JS-NONREF ;
: _JS-FUNCTION-CODE  ( name flags ctx -- code )
    >R _JS-CODE R@ _JS-NODE >R SWAP R@ _JS-D !
    R> TUCK _JS-DATA ! R@ _JS-STRICT @ OVER _JS-DATA +! R> DROP ;

: _JS-PROP-KEY  ( ctx -- name )
    _JS-TAKE DUP _JS-B @ DUP _JS-TAG JS-STRING <> IF JS-E-SYNTAX THROW THEN NIP ;

\ An untagged template concatenates its cooked strings with the string
\ values of its substitutions, each converted as it is evaluated.
: _JS-COOKED-TEXT  ( token -- string )  _JS-B @ _JS-B @ DUP 0= IF JS-E-SYNTAX THROW THEN ;
: _JS-TEMPLATE-SPAN  ( arg ctx -- )
    NIP >R R@ _JS-RVALUE _JO-TO-STRING R@ _JS-OP _JO-ADD R@ _JS-OP
    R@ _JS-TAKE DUP _JS-KIND @ DUP _JS-TEMPLATE-MIDDLE <> SWAP _JS-TEMPLATE-TAIL <> AND IF
        JS-E-SYNTAX THROW THEN
    DUP _JS-COOKED-TEXT DUP _JS-DATA @ IF _JO-LITERAL R@ _JS-OPERAND _JO-ADD R@ _JS-OP ELSE DROP THEN
    _JS-KIND @ _JS-TEMPLATE-MIDDLE = IF 0 _JP-TEMPLATE-SPAN R@ _JS-PLAN 0 R> _JS-EXPR EXIT THEN
    R> _JS-NONREF ;
\ A tagged template calls its tag with the site's template object and the
\ values of its substitutions. The frame holds the TEMPLATE-OBJECT
\ instruction (A), its last part (B) and the argument count (DATA); the
\ instruction lists the parts in order, each a link holding the cooked
\ string (B, undefined when not cookable) and the raw one (C).
: _JS-ADD-PART  ( part frame ctx -- )
    >R _JS-LINK R@ _JS-NODE ROT DUP _JS-B @ 2 PICK _JS-B ! _JS-C @ OVER _JS-C !
    OVER _JS-B @ ?DUP IF _JS-A ELSE OVER _JS-A @ _JS-B THEN OVER SWAP ! SWAP _JS-B ! R> DROP ;
: _JS-TAG-CALL  ( frame ctx -- )  >R _JS-DATA @ _JO-CALL R@ _JS-EMIT _JS-DATA ! R> _JS-NONREF ;
: _JS-TAGGED  ( part kind ctx -- )
    >R _JO-PRECALL R@ _JS-OP _JS-LINK R@ _JS-TEMP _JO-TEMPLATE-OBJECT R@ _JS-EMIT OVER _JS-A !
    ROT OVER R@ _JS-ADD-PART 1 OVER _JS-DATA !
    SWAP _JS-TEMPLATE = IF R> _JS-TAG-CALL EXIT THEN _JP-TAG-SPAN R@ _JS-PLAN 0 R> _JS-EXPR ;
: _JS-TAG-SPAN  ( frame ctx -- )
    >R R@ _JS-RVALUE 1 OVER _JS-DATA +! R@ _JS-TAKE DUP _JS-KIND @ DUP _JS-TEMPLATE-MIDDLE <>
    OVER _JS-TEMPLATE-TAIL <> AND IF JS-E-SYNTAX THROW THEN
    SWAP _JS-B @ 2 PICK R@ _JS-ADD-PART
    _JS-TEMPLATE-MIDDLE = IF _JP-TAG-SPAN R@ _JS-PLAN 0 R> _JS-EXPR ELSE R> _JS-TAG-CALL THEN ;

: _JS-LITERAL-PREFIX  ( token ctx -- )
    >R _JS-B @ _JO-LITERAL R@ _JS-OPERAND R> _JS-NONREF ;

: _JS-USES-ARGUMENTS  ( name ctx -- )
    >R DUP S" eval" _JS-SPELLS? R@ _JS-STRICT @ 0= AND IF
        R@ _JS-SCOPE @ _JS-VAR-SCOPE _JS-DATA DUP @ 2 OR SWAP ! THEN
    DUP S" arguments" _JS-SPELLS? OVER S" eval" _JS-SPELLS? OR 0= IF DROP R> DROP EXIT THEN
    R@ _JS-OWNER @ BEGIN DUP WHILE DUP _JS-DATA @ 2 AND 0= IF
        DUP _JS-DATA DUP @ 8 OR SWAP !
        OVER S" arguments" _JS-SPELLS? IF _JS-C @ 2DUP _JS-B @ _JS-FIND IF 2DROP
            ELSE 10 SWAP R@ _JS-SCOPE-ADD DROP THEN ELSE 2DROP THEN
        R> DROP EXIT THEN _JS-F @ REPEAT 2DROP R> DROP ;


\ An argument list's frame holds the instruction to emit in DATA, an operand
\ that is not a value in B, for the instruction's AUX, which the collector
\ does not trace, and the argument count in AUX.
: _JS-OPERAND-ARGS  ( operand op ctx -- )
    >R [CHAR] ) R@ _JS-ACCEPT IF R@ _JS-EMIT _JS-AUX ! R> _JS-NONREF EXIT THEN
    _JS-LINK R@ _JS-TEMP TUCK _JS-DATA ! TUCK _JS-B ! _JP-ARG R> _JS-PLAN ;
: _JS-CALL-ARGS  ( op ctx -- )  0 -ROT _JS-OPERAND-ARGS ;
\ Library code calls engine intrinsics as @Name(args). An entry links to the
\ next and holds its kind, its word or record, its argument count (or a
\ realm slot for a library helper) and its name.
0 CONSTANT _JS-IK-PURE
1 CONSTANT _JS-IK-ACTIVE
2 CONSTANT _JS-IK-CALL
3 CONSTANT _JS-IK-CONSTRUCT
4 CONSTANT _JS-IK-LIBFN
5 CONSTANT _JS-IK-SPREAD
VARIABLE _JS-INTRINSICS  0 _JS-INTRINSICS !
: _JS-IE-KIND  ( entry -- addr )  CELL+ ;
: _JS-IE-XT  ( entry -- addr )  2 CELLS + ;
: _JS-IE-ARITY  ( entry -- addr )  3 CELLS + ;
: _JS-INTRINSIC-BODY  ( xt arity kind "name" -- )  , SWAP , , BL WORD C@ 1+ ALLOT ;
: _JS-INTRINSIC:  ( xt arity kind "name" -- )
    HERE _JS-INTRINSICS @ , _JS-INTRINSICS ! _JS-INTRINSIC-BODY ;
\ Finding an intrinsic walks the list from its newest entry. One that only
\ library code written later calls joins the end instead, so compiling any
\ other library function passes it by.
: _JS-LAST-INTRINSIC  ( -- entry )  _JS-INTRINSICS BEGIN DUP @ WHILE @ REPEAT ;
: _JS-LATE-INTRINSIC:  ( xt arity kind "name" -- )  HERE 0 , >R _JS-INTRINSIC-BODY R> _JS-LAST-INTRINSIC ! ;
: _JS-INTRINSIC-ENTRY  ( name -- entry )
    _JS-INTRINSICS @ BEGIN DUP WHILE 2DUP 4 CELLS + COUNT _JS-SPELLS? IF NIP EXIT THEN @ REPEAT
    JS-E-INTERNAL THROW ;
: _JS-INTRINSIC-OP  ( kind -- op )
    CASE _JS-IK-CALL OF _JO-CALL-WITH ENDOF _JS-IK-CONSTRUCT OF _JO-CONSTRUCT-WITH ENDOF
        _JS-IK-SPREAD OF _JO-CALL-SPREAD ENDOF _JO-INTRINSIC SWAP ENDCASE ;
: _JS-INTRINSIC-CALL  ( ctx -- )
    >R R@ _JS-LIBRARY @ 0= IF JS-E-SYNTAX THROW THEN
    R@ _JS-TAKE-NAME _JS-INTRINSIC-ENTRY [CHAR] ( R@ _JS-EXPECT
    DUP _JS-IE-KIND @ _JS-IK-LIBFN = IF
        0 _JO-LITERAL R@ _JS-OPERAND _JO-LIBFN R@ _JS-EMIT _JS-AUX ! _JO-CALL R> _JS-CALL-ARGS EXIT THEN
    DUP _JS-IE-KIND @ _JS-INTRINSIC-OP R> _JS-OPERAND-ARGS ;
: _JS-UNARY-OP  ( kind -- op )
    CASE [CHAR] + OF _JO-POS ENDOF [CHAR] - OF _JO-NEG ENDOF [CHAR] ! OF _JO-NOT ENDOF
        [CHAR] ~ OF _JO-BITNOT ENDOF _JS-TYPEOF OF _JO-TYPEOF ENDOF _JS-VOID OF _JO-VOID ENDOF
        _JS-DELETE OF _JO-DELETE ENDOF _JS-INC OF _JO-INC ENDOF _JS-DEC OF _JO-DEC ENDOF
        JS-E-SYNTAX THROW
    ENDCASE ;
\ A bracketed group that = follows, where an assignment may start (the
\ expression's minimum precedence, in the task on top, below 2), is an
\ assignment pattern.
: _JS-PATTERN-HERE?  ( token ctx -- flag )
    _JS-TASKS @ _JS-B @ 31 AND 2 < IF _JS-SKIP-GROUP _JS-TOKEN-KIND [CHAR] = = ELSE DROP FALSE THEN ;
: _JS-PREFIX  ( ctx -- )
    DUP >R _JS-TOKEN @ _JS-ARROW-AHEAD? IF
        0 2 R@ _JS-FUNCTION-CODE R@ _JS-TOKEN @ _JS-AUX @ OVER _JS-AUX !
        DUP _JO-FUNCTION R@ _JS-OPERAND R> _JS-FN-START EXIT THEN
    R@ _JS-TAKE DUP _JS-KIND @ CASE
        _JS-ID OF _JS-B @ R@ _JS-CHECK-NAME DUP R@ _JS-USES-ARGUMENTS _JO-READ R@ _JS-NAME-OP R@ _JS-REF-RESULT ENDOF
        _JS-LITERAL OF R@ _JS-LITERAL-PREFIX ENDOF
        _JS-QUOTED OF R@ _JS-LITERAL-PREFIX ENDOF
        _JS-ESCAPED OF R@ _JS-LITERAL-PREFIX ENDOF
        _JS-FUNCTION OF _JS-AUX @ R@ _JS-NEXT-KIND _JS-ID = IF R@ _JS-TAKE-NAME ELSE 0 THEN
            DUP IF 4 ELSE 0 THEN R@ _JS-FUNCTION-CODE TUCK _JS-AUX !
            DUP _JO-FUNCTION R@ _JS-OPERAND R@ _JS-FN-START ENDOF
        [CHAR] ( OF DROP R@ _JS-NO-IN @ _JP-PAREN-END R@ _JS-PLAN 0 R@ _JS-NO-IN ! 0 R@ _JS-EXPR ENDOF
        [CHAR] [ OF DUP R@ _JS-PATTERN-HERE? IF R@ _JS-TOKEN ! 0 _JP-ASSIGN-START R@ _JS-PLAN ELSE
            DROP _JO-ARRAY R@ _JS-OP _JP-ARRAY R@ _JS-JOB THEN ENDOF
        [CHAR] { OF DUP R@ _JS-PATTERN-HERE? IF R@ _JS-TOKEN ! 0 _JP-ASSIGN-START R@ _JS-PLAN ELSE
            DROP _JO-OBJECT R@ _JS-OP _JS-LINK R@ _JS-TEMP R@ _JS-NO-IN @ OVER _JS-B ! 0 R@ _JS-NO-IN !
            _JP-OBJ R@ _JS-PLAN THEN ENDOF
        _JS-TRUE OF DROP _JO-TRUE R@ _JS-OP R@ _JS-NONREF ENDOF
        _JS-FALSE OF DROP _JO-FALSE R@ _JS-OP R@ _JS-NONREF ENDOF
        _JS-NULL OF DROP _JO-NULL R@ _JS-OP R@ _JS-NONREF ENDOF
        _JS-THIS OF DROP _JO-THIS R@ _JS-OP R@ _JS-NONREF ENDOF
        _JS-NEW OF DROP _JP-NEW-END R@ _JS-JOB 17 R@ _JS-EXPR ENDOF
        [CHAR] @ OF DROP R@ _JS-INTRINSIC-CALL ENDOF
        _JS-TEMPLATE OF _JS-COOKED-TEXT _JO-LITERAL R@ _JS-OPERAND R@ _JS-NONREF ENDOF
        _JS-TEMPLATE-HEAD OF _JS-COOKED-TEXT _JO-LITERAL R@ _JS-OPERAND
            0 _JP-TEMPLATE-SPAN R@ _JS-PLAN 0 R@ _JS-EXPR ENDOF
        _JS-UNARY-OP NIP _JP-BIN-END R@ _JS-PLAN 14 R@ _JS-EXPR 0
    ENDCASE R> DROP ;

: _JS-BIN-OP  ( kind -- op )
    CASE [CHAR] + OF _JO-ADD ENDOF [CHAR] - OF _JO-SUB ENDOF
        [CHAR] * OF _JO-MUL ENDOF [CHAR] / OF _JO-DIV ENDOF [CHAR] % OF _JO-MOD ENDOF
        _JS-POW OF _JO-POW ENDOF _JS-SHL OF _JO-SHL ENDOF _JS-SAR OF _JO-SAR ENDOF
        _JS-SHR OF _JO-SHR ENDOF [CHAR] & OF _JO-BITAND ENDOF [CHAR] | OF _JO-BITOR ENDOF
        [CHAR] ^ OF _JO-BITXOR ENDOF _JS-IN OF _JO-IN ENDOF
        _JS-EQ OF _JO-EQ ENDOF _JS-NE OF _JO-NE ENDOF
        _JS-STRICT-EQ OF _JO-STRICTEQ ENDOF _JS-STRICT-NE OF _JO-STRICTNE ENDOF
        [CHAR] < OF _JO-LT ENDOF [CHAR] > OF _JO-GT ENDOF _JS-LE OF _JO-LE ENDOF
        _JS-GE OF _JO-GE ENDOF _JS-INSTANCEOF OF _JO-INSTANCEOF ENDOF JS-E-INTERNAL THROW
    ENDCASE ;
: _JS-LOGICAL-KIND?  ( kind -- flag )
    DUP _JS-WORD-AND = OVER _JS-WORD-OR = OR SWAP _JS-COALESCE = OR ;
: _JS-KEEP-OP  ( kind -- op )
    CASE _JS-WORD-AND OF _JO-FALSEKEEP ENDOF _JS-WORD-OR OF _JO-TRUEKEEP ENDOF
        _JO-NOTNULLKEEP SWAP ENDCASE ;

\ GetIterator, and one step that leaves the next value or jumps to DONE once
\ the iterator is exhausted.
: _JS-GET-ITERATOR  ( ctx -- )
    >R _JO-ITER-METHOD R@ _JS-OP _JO-ITER-CALL R@ _JS-OP S" next" R@ _JS-COPY-NAME _JO-ITER-GOT R> _JS-OPERAND ;
: _JS-ITER-STEP  ( done ctx -- )
    >R _JO-ITER-NEXT R@ _JS-OP S" done" R@ _JS-COPY-NAME _JO-ITER-RESULT R@ _JS-OPERAND
    _JO-ITER-DONE R@ _JS-OPERAND S" value" R@ _JS-COPY-NAME R@ _JS-LAST _JS-C ! _JO-ITER-VALUE R> _JS-OP ;
\ A spread element appends each value of its iterable to the array or list
\ below the iterator record.
: _JS-SPREAD-LOOP  ( ctx -- )
    >R R@ _JS-GET-ITERATOR R@ _JS-LABEL DUP R@ _JS-MARK-LABEL R@ _JS-LABEL DUP R@ _JS-ITER-STEP
    _JO-SPREAD-APPEND R@ _JS-OP SWAP R@ _JS-JUMP R@ _JS-MARK-LABEL
    _JO-DROP R@ _JS-OP _JO-DROP R@ _JS-OP _JO-DROP R> _JS-OP ;
\ A spread argument gathers the arguments before it into a list, which the
\ frame then marks (C); later arguments append to it, and the call or new
\ takes the list's elements as its arguments.
: _JS-END-ARGS  ( frame ctx -- )
    >R DUP _JS-C @ IF _JS-DATA @ CASE _JO-CALL OF _JO-CALL-LIST ENDOF _JO-NEW OF _JO-NEW-LIST ENDOF
            JS-E-SYNTAX THROW ENDCASE R@ _JS-OP R> _JS-NONREF EXIT THEN
    DUP _JS-DATA @ R@ _JS-EMIT OVER _JS-B @ OVER _JS-AUX !
    _JS-DATA SWAP _JS-AUX @ SWAP ! R> _JS-NONREF ;
: _JS-ARG  ( frame ctx -- )
    >R [CHAR] ) R@ _JS-ACCEPT IF R> _JS-END-ARGS EXIT THEN
    _JS-ELLIPSIS R@ _JS-ACCEPT IF DUP _JS-C @ 0= IF
            DUP _JS-AUX @ _JO-LIST-OF R@ _JS-EMIT _JS-DATA ! 1 OVER _JS-C ! THEN
        _JP-SPREAD-ARG R@ _JS-PLAN 1 R> _JS-EXPR EXIT THEN
    1 OVER _JS-AUX +! _JP-ARG-END R@ _JS-PLAN 1 R> _JS-EXPR ;
: _JS-ARG-NEXT  ( frame ctx -- )
    >R [CHAR] , R@ _JS-ACCEPT IF _JP-ARG R> _JS-PLAN EXIT THEN
    [CHAR] ) R@ _JS-EXPECT R> _JS-END-ARGS ;
: _JS-ARG-END  ( frame ctx -- )
    >R R@ _JS-RVALUE DUP _JS-C @ IF _JO-APPEND R@ _JS-OP THEN R> _JS-ARG-NEXT ;
: _JS-SPREAD-ARG  ( frame ctx -- )  >R R@ _JS-RVALUE R@ _JS-SPREAD-LOOP R> _JS-ARG-NEXT ;

\ x = function () {} names the function x when the right operand compiled to
\ one instruction, an unnamed function, and the target is a name.
: _JS-LONE-FUNCTION  ( before ctx -- code|0 )
    >R @ DUP IF DUP _JS-A R@ _JS-TAIL @ <> OVER _JS-KIND @ _JO-FUNCTION <> OR IF DROP 0
        ELSE _JS-B @ DUP _JS-D @ IF DROP 0 THEN THEN THEN R> DROP ;
: _JS-NAME-AS  ( name before ctx -- )  _JS-LONE-FUNCTION ?DUP IF _JS-D ! ELSE DROP THEN ;
: _JS-NAME-FUNCTION  ( frame ctx -- )
    >R DUP _JS-D @ DUP _JS-KIND @ _JO-READ <> IF 2DROP R> DROP EXIT THEN
    _JS-B @ SWAP _JS-B @ R> _JS-NAME-AS ;

\ An assignment's frame holds its operator kind in DATA, the target's
\ instruction in D, the link before the right operand in B and, for &&= ||=
\ and ??=, the label that skips the store in C.
: _JS-ASSIGN  ( kind ctx -- )
    >R R@ _JS-NEED-REF _JS-LINK R@ _JS-TEMP TUCK _JS-DATA ! R@ _JS-LAST OVER _JS-D !
    DUP _JS-DATA @ _JS-LOGICAL-KIND? IF
        _JO-DUP R@ _JS-OP R@ _JS-RVALUE R@ _JS-LABEL DUP 2 PICK _JS-C !
        OVER _JS-DATA @ _JS-KEEP-OP R@ _JS-OPERAND
        R@ _JS-TAIL @ OVER _JS-B ! _JP-LOGIC-SET-END R@ _JS-PLAN 1 R> _JS-EXPR EXIT THEN
    DUP _JS-DATA @ [CHAR] = <> IF _JO-DUP R@ _JS-OP R@ _JS-RVALUE THEN
    R@ _JS-TAIL @ OVER _JS-B ! _JP-STORE-END R@ _JS-PLAN 1 R> _JS-EXPR ;
: _JS-STORE-END  ( frame ctx -- )
    >R R@ _JS-RVALUE DUP _JS-DATA @ DUP [CHAR] = = IF DROP DUP R@ _JS-NAME-FUNCTION
    ELSE _JS-BIN-OP R@ _JS-OP THEN DROP _JO-SET R@ _JS-OP R> _JS-NONREF ;
\ A logical assignment that keeps its target's value drops the reference.
: _JS-LOGIC-SET-END  ( frame ctx -- )
    >R R@ _JS-RVALUE DUP R@ _JS-NAME-FUNCTION _JO-SET R@ _JS-OP
    R@ _JS-LABEL DUP R@ _JS-JUMP SWAP _JS-C @ R@ _JS-MARK-LABEL _JO-NIPREF R@ _JS-OP
    R@ _JS-MARK-LABEL R> _JS-NONREF ;

\ && || and ?? keep their left value when it decides the result. ?? shares no
\ unparenthesized operand with && or ||.
: _JS-LOGICAL  ( kind ctx -- )
    >R DUP _JS-COALESCE = IF R@ _JS-LOGIC-END ELSE R@ _JS-COALESCE-END THEN @
    R@ _JS-LAST = IF JS-E-SYNTAX THROW THEN
    R@ _JS-RVALUE R@ _JS-LABEL OVER _JS-KEEP-OP OVER SWAP R@ _JS-OPERAND
    OVER _JS-COALESCE = IF _JP-COALESCE-END ELSE _JP-LOGIC-END THEN R@ _JS-PLAN
    _JP-RESOLVE R@ _JS-JOB _JS-WORD-OR = IF 4 ELSE 5 THEN R> _JS-EXPR ;

\ REST's argument holds the minimum precedence in its low five bits and, above
\ them, the end label of an optional chain still open at this level.
: _JS-REST-ARG  ( chain min -- arg )  SWAP 5 LSHIFT OR ;
: _JS-CHAIN-KIND?  ( kind -- flag )
    DUP [CHAR] . = OVER [CHAR] [ = OR OVER [CHAR] ( = OR SWAP _JS-OPTIONAL = OR ;
\ A short-circuited optional chain gives undefined. Otherwise its result stays
\ a reference only as the operand of delete.
: _JS-CLOSE-CHAIN  ( chain ctx -- )
    >R R@ _JS-TASKS @ DUP IF DUP _JS-B @ _JP-BIN-END = SWAP _JS-DATA @ _JO-DELETE = AND THEN
    0= IF R@ _JS-RVALUE THEN
    R@ _JS-LABEL DUP R@ _JS-JUMP SWAP R@ _JS-MARK-LABEL 0 _JO-LITERAL R@ _JS-OPERAND
    R> _JS-MARK-LABEL ;
: _JS-OPTIONAL-TEST  ( cells label ctx -- )
    _JO-OPTIONAL SWAP _JS-EMIT TUCK _JS-B ! _JS-DATA ! ;
\ a?.b, a?.[k] and a?.(args) test the value before them; a null or undefined
\ value ends the whole chain with undefined. new cannot take an optional chain.
: _JS-OPTIONAL-LINK  ( chain min ctx -- )
    >R DUP 17 = IF JS-E-SYNTAX THROW THEN
    OVER 0= IF NIP R@ _JS-LABEL SWAP THEN
    OVER -ROT _JS-REST-ARG _JP-REST R@ _JS-PLAN R@ _JS-TAKE DROP
    R@ _JS-NEXT-KIND [CHAR] ( = IF R@ _JS-LVALUE @ IF R@ _JS-LAST _JS-KIND @ _JO-READ = IF
            R@ _JS-RVALUE THEN THEN _JO-PRECALL R@ _JS-OP 2 SWAP R@ _JS-OPTIONAL-TEST
        R@ _JS-TAKE DROP _JO-CALL R> _JS-CALL-ARGS EXIT THEN
    R@ _JS-RVALUE 1 SWAP R@ _JS-OPTIONAL-TEST
    [CHAR] [ R@ _JS-ACCEPT IF _JP-MEMBER-END R@ _JS-JOB 0 R> _JS-EXPR EXIT THEN
    R@ _JS-PROP-KEY _JO-GETPROP R@ _JS-OPERAND R> _JS-REF-RESULT ;
: _JS-COMMA  ( ctx -- )
    >R R@ _JS-TAKE DROP 0 _JP-REST R@ _JS-PLAN R@ _JS-RVALUE _JO-DROP R@ _JS-OP
    _JP-RESOLVE R@ _JS-JOB 1 R> _JS-EXPR ;

\ A pending member or name remains a reference for calls and assignment.
\ Read its value before compiling the next operand or argument.
: _JS-OPERATOR  ( kind operand ctx -- )
    >R SWAP CASE
        [CHAR] ( OF DROP _JO-PRECALL R@ _JS-OP _JO-CALL R@ _JS-CALL-ARGS ENDOF
        [CHAR] . OF DROP R@ _JS-RVALUE R@ _JS-PROP-KEY _JO-GETPROP R@ _JS-OPERAND R@ _JS-REF-RESULT ENDOF
        [CHAR] [ OF DROP R@ _JS-RVALUE _JP-MEMBER-END R@ _JS-JOB 0 R@ _JS-EXPR ENDOF
        _JS-INC OF DROP R@ _JS-NEED-REF _JO-POSTINC R@ _JS-OP R@ _JS-NONREF ENDOF
        _JS-DEC OF DROP R@ _JS-NEED-REF _JO-POSTDEC R@ _JS-OP R@ _JS-NONREF ENDOF
        [CHAR] = OF DROP [CHAR] = R@ _JS-ASSIGN ENDOF
        _JS-OP-SET OF R@ _JS-ASSIGN ENDOF
        [CHAR] ? OF DROP R@ _JS-RVALUE R@ _JS-LABEL DUP _JO-FALSEJUMP R@ _JS-OPERAND
            R@ _JS-NO-IN @ OVER _JS-DATA ! 0 R@ _JS-NO-IN !
            _JP-TERNARY-ELSE R@ _JS-PLAN 1 R@ _JS-EXPR ENDOF
        _JS-TEMPLATE OF _JS-TEMPLATE R@ _JS-TAGGED ENDOF
        _JS-TEMPLATE-HEAD OF _JS-TEMPLATE-HEAD R@ _JS-TAGGED ENDOF
        DUP _JS-LOGICAL-KIND? IF NIP R@ _JS-LOGICAL ELSE
            NIP DUP _JS-POW = IF R@ _JS-LAST R@ _JS-UNARY-END @ = IF JS-E-SYNTAX THROW THEN 13
            ELSE DUP _JS-PREC 1+ THEN SWAP _JS-BIN-OP _JP-BIN-END R@ _JS-PLAN
            R@ _JS-RVALUE R@ _JS-EXPR THEN 0
    ENDCASE R> DROP ;
: _JS-REST  ( arg ctx -- )
    >R DUP 5 RSHIFT SWAP 31 AND
    OVER IF R@ _JS-NEXT-KIND DUP _JS-TEMPLATE = SWAP _JS-TEMPLATE-HEAD = OR IF JS-E-SYNTAX THROW THEN
        R@ _JS-NEXT-KIND _JS-CHAIN-KIND? 0= IF SWAP R@ _JS-CLOSE-CHAIN 0 SWAP THEN THEN
    R@ _JS-NEXT-KIND
    DUP [CHAR] , = 2 PICK 0= AND IF 2DROP DROP R> _JS-COMMA EXIT THEN
    DUP _JS-PREC DUP 0= SWAP 3 PICK < OR IF 2DROP DROP R> DROP EXIT THEN
    DUP _JS-IN = R@ _JS-NO-IN @ AND IF 2DROP DROP R> DROP EXIT THEN
    DUP _JS-INC = OVER _JS-DEC = OR IF R@ _JS-TOKEN @ _JS-DATA @ IF 2DROP DROP R> DROP EXIT THEN THEN
    DUP _JS-OPTIONAL = IF DROP R> _JS-OPTIONAL-LINK EXIT THEN
    -ROT _JS-REST-ARG _JP-REST R@ _JS-PLAN R@ _JS-TAKE _JS-B @ R> _JS-OPERATOR ;

: _JS-ARRAY-ITEM  ( ctx -- )
    >R [CHAR] ] R@ _JS-ACCEPT IF R> _JS-NONREF EXIT THEN
    [CHAR] , R@ _JS-ACCEPT IF _JO-HOLE R@ _JS-OP _JP-ARRAY R> _JS-JOB EXIT THEN
    _JS-ELLIPSIS R@ _JS-ACCEPT IF _JP-ARRAY-SPREAD R@ _JS-JOB 1 R> _JS-EXPR EXIT THEN
    _JP-ARRAY-END R@ _JS-JOB 1 R> _JS-EXPR ;
\ An object literal item is key: value, a shorthand name, a method, or a get
\ or set accessor. A key is a name, a string, a number or [computed]; a number
\ or computed key converts at run time and stays on the operand stack.
: _JS-LITERAL-NAME  ( token ctx -- key|0 )
    >R DUP _JS-KIND @ _JS-LITERAL = IF _JS-B @ _JO-LITERAL R@ _JS-OPERAND _JO-KEY R> _JS-OP 0 EXIT THEN
    _JS-B @ DUP _JS-TAG JS-STRING <> IF JS-E-SYNTAX THROW THEN R> DROP ;
\ get or set before a key makes an accessor; spelled with an escape, its
\ source runs longer than three bytes and it is a plain name.
: _JS-ACCESSOR-KIND  ( ctx -- 0|1|2 )
    _JS-TOKEN @ DUP _JS-TOKEN-KIND _JS-ID <> IF DROP 0 EXIT THEN
    DUP _JS-A @ _JS-TOKEN-KIND DUP [CHAR] : = OVER [CHAR] ( = OR OVER [CHAR] , = OR SWAP [CHAR] } = OR
    IF DROP 0 EXIT THEN DUP _JS-C @ OVER _JS-AUX @ - 3 <> IF DROP 0 EXIT THEN
    _JS-B @ DUP S" get" _JS-SPELLS? IF DROP 1 EXIT THEN S" set" _JS-SPELLS? IF 2 ELSE 0 THEN ;
\ A literal's frame records in DATA whether a __proto__: value item has come,
\ a second one being an error, and in B the enclosing for head's ban on in,
\ which the literal lifts until its end. For the item being compiled it
\ holds the static key or 0 (C), the link before the value (D) and, in E, 1
\ for __proto__: value, which sets the object's prototype instead.
: _JS-ITEM-FRAME  ( literal key ctx -- literal )
    >R OVER _JS-C ! R> _JS-TAIL @ OVER _JS-D ! 0 OVER _JS-E ! ;
: _JS-PROPERTY-VALUE  ( literal key ctx -- )
    >R TUCK R@ _JS-ITEM-FRAME SWAP ?DUP IF S" __proto__" _JS-SPELLS? IF
            DUP _JS-DATA @ IF JS-E-SYNTAX THROW THEN 1 OVER _JS-DATA ! 1 OVER _JS-E ! THEN THEN
    _JP-OBJ-END R@ _JS-PLAN 1 R> _JS-EXPR ;
\ An accessor's name: its key after "get " or "set ".
: _JS-PREFIXED  ( addr len key ctx -- string )
    >R DUP _JS-DATA @ 2 PICK 2* + R> _JS-STRING-SPACE >R
    R@ _JS-HEADER + 2 PICK 0 ?DO 3 PICK I + C@ OVER W! 2 + LOOP
    OVER _JS-HEADER + SWAP ROT _JS-DATA @ CMOVE 2DROP R> ;
\ A method (kind 0) or accessor (1 get, 2 set) compiles as a function that has
\ no prototype and cannot construct. A method takes its key as its name, an
\ accessor get or set and its key; a computed key names it when defined.
: _JS-LITERAL-METHOD  ( literal start key kind ctx -- )
    >R 2DUP _JS-LINK R@ _JS-TEMP TUCK _JS-DATA ! TUCK _JS-B ! 4 ROLL OVER _JS-A !
    DUP _JP-OBJ-METHOD-END R@ _JS-PLAN -ROT
    ?DUP IF OVER IF 1 = IF S" get " ELSE S" set " THEN ROT R@ _JS-PREFIXED ELSE DROP THEN THEN
    16 R@ _JS-FUNCTION-CODE TUCK SWAP _JS-C ! TUCK _JS-AUX ! DUP _JO-FUNCTION R@ _JS-OPERAND R> _JS-FN-START ;
: _JS-OBJ-NEXT  ( literal ctx -- )
    >R [CHAR] , R@ _JS-ACCEPT IF _JP-OBJ R> _JS-PLAN EXIT THEN _JS-B @ R@ _JS-NO-IN !
    [CHAR] } R@ _JS-EXPECT R> _JS-NONREF ;
\ A getter takes no parameter and a setter one (the method frame keeps the
\ code in C). A DEFINE-KEY with DATA 1 names its function value from the key.
: _JS-OBJ-METHOD-END  ( frame ctx -- )
    >R DUP _JS-DATA @ IF DUP _JS-C @ _JS-B @ _JS-PARAM-COUNT OVER _JS-DATA @ 1- <> IF JS-E-SYNTAX THROW THEN
        _JO-DEFINE-ACCESSOR R@ _JS-EMIT OVER _JS-B @ OVER _JS-B !
        OVER _JS-DATA @ 1- SWAP _JS-DATA !
    ELSE DUP _JS-B @ ?DUP IF _JO-DEFINE R@ _JS-OPERAND ELSE 1 _JO-DEFINE-KEY R@ _JS-EMIT _JS-DATA ! THEN THEN
    _JS-A @ R> _JS-OBJ-NEXT ;
: _JS-OBJ-KEY  ( frame ctx -- )
    >R [CHAR] ] R@ _JS-EXPECT R@ _JS-RVALUE _JO-KEY R@ _JS-OP
    DUP _JS-DATA @ R@ _JS-NEXT-KIND [CHAR] ( = OR IF
        DUP _JS-A @ OVER _JS-AUX @ 0 3 ROLL _JS-DATA @ R> _JS-LITERAL-METHOD EXIT THEN
    _JS-A @ 0 R@ _JS-ITEM-FRAME [CHAR] : R@ _JS-EXPECT _JP-OBJ-END R@ _JS-PLAN 1 R> _JS-EXPR ;
\ ...source copies the source's own enumerable properties into the literal.
: _JS-OBJ-SPREAD  ( literal ctx -- )
    >R R@ _JS-RVALUE _JO-COPY-DATA R@ _JS-OP _JO-DROP R@ _JS-OP R> _JS-OBJ-NEXT ;
: _JS-OBJ-ITEM  ( literal ctx -- )
    >R [CHAR] } R@ _JS-ACCEPT IF _JS-B @ R@ _JS-NO-IN ! R> _JS-NONREF EXIT THEN
    _JS-ELLIPSIS R@ _JS-ACCEPT IF _JP-OBJ-SPREAD R@ _JS-PLAN 1 R> _JS-EXPR EXIT THEN
    R@ _JS-TOKEN @ _JS-AUX @ R@ _JS-ACCESSOR-KIND DUP IF R@ _JS-TAKE DROP THEN
    [CHAR] [ R@ _JS-ACCEPT IF _JS-LINK R@ _JS-TEMP TUCK _JS-DATA ! TUCK _JS-AUX ! TUCK _JS-A !
        _JP-OBJ-KEY R@ _JS-PLAN 1 R> _JS-EXPR EXIT THEN
    R@ _JS-TAKE DUP R@ _JS-LITERAL-NAME
    2 PICK R@ _JS-NEXT-KIND [CHAR] ( = OR IF NIP SWAP R> _JS-LITERAL-METHOD EXIT THEN
    2SWAP 2DROP [CHAR] : R@ _JS-ACCEPT IF NIP R> _JS-PROPERTY-VALUE EXIT THEN
    SWAP DUP _JS-KIND @ _JS-ID <> IF JS-E-SYNTAX THROW THEN _JS-B @ R@ _JS-CHECK-NAME
    DUP R@ _JS-USES-ARGUMENTS _JO-READ R@ _JS-NAME-OP R@ _JS-REF-RESULT
    R@ _JS-ITEM-FRAME _JP-OBJ-END R> _JS-PLAN ;

\ A block scope keeps its ENTER in F. A block that declares nothing makes no
\ environment: its ENTER becomes a NOP, it emits no LEAVE, and its scope
\ carries flag 8, so names and jumps count environments past it.
: _JS-BLOCK  ( ctx -- scope )  0 SWAP _JS-SCOPE-BLOCK ;
: _JS-BLOCK-END  ( ctx -- )
    >R R@ _JS-SCOPE @ DUP _JS-DATA @ 8 RSHIFT 0= IF DUP _JS-DATA DUP @ 8 OR SWAP !
        _JO-NOP OVER _JS-F @ _JS-KIND ! TRUE ELSE FALSE THEN
    OVER R@ _JS-RESOLVE-SCOPE SWAP _JS-A @ R@ _JS-SCOPE ! IF R> DROP ELSE _JO-LEAVE R> _JS-OP THEN ;
: _JS-PARAM-SEP  ( code ctx -- )
    >R [CHAR] , R@ _JS-ACCEPT IF R> _JS-PARAM-NEXT EXIT THEN [CHAR] ) R@ _JS-EXPECT R> _JS-FN-BODY ;
\ A default's frame holds the code (A), the name (B), the label past the
\ default (C) and the link before it (D), which names an anonymous function.
: _JS-PARAM-END  ( frame ctx -- )
    >R R@ _JS-RVALUE DUP _JS-B @ OVER _JS-D @ R@ _JS-NAME-AS
    DUP _JS-C @ R@ _JS-MARK-LABEL DUP _JS-B @ _JO-INIT R@ _JS-NAME-OP _JS-A @ R> _JS-PARAM-SEP ;
\ A body var that shares a parameter's name starts with the parameter's
\ value: after the body's ENTER, a read one environment out and an INIT.
: _JS-COPY-PARAM  ( binding param enter ctx -- )
    >R _JO-READ-SLOT-VALUE R@ _JS-NODE ROT _JS-AUX @ 4294967296 OR OVER _JS-AUX !
    _JO-INIT-SLOT R@ _JS-NODE 3 ROLL _JS-AUX @ OVER _JS-AUX !
    2 PICK _JS-A R@ _JS-TAIL @ = IF DUP _JS-A R@ _JS-TAIL ! THEN R> DROP
    2 PICK _JS-A @ OVER _JS-A ! OVER _JS-A ! SWAP _JS-A ! ;
: _JS-BODY-END  ( scope ctx -- )
    >R DUP _JS-B @ BEGIN ?DUP WHILE
        DUP _JS-DATA @ 8 AND OVER _JS-C @ 0= AND IF
            DUP _JS-B @ 2 PICK _JS-A @ _JS-B @ _JS-FIND ?DUP IF
                OVER SWAP 3 PICK _JS-F @ R@ _JS-COPY-PARAM THEN THEN
        _JS-A @ REPEAT DROP R> _JS-BLOCK-END ;
: _JS-BLOCK-STMTS  ( ctx -- )
    >R R@ _JS-BLOCK DROP _JP-BLOCK-END R@ _JS-JOB [CHAR] } _JP-STMTS R> _JS-PLAN ;
: _JS-EXPR-END  ( ctx -- )
    DUP >R _JS-STMT-END R@ _JS-RVALUE R@ _JS-OWNER @ IF _JO-DROP ELSE _JO-COMPLETE THEN R> _JS-OP ;

\ Destructuring. A pattern's code takes the value on top of the operand
\ stack. KIND is the flags a declaration gives each name it binds (8 var, 0
\ let, 1 const), or -1 for an assignment pattern, whose targets may be any
\ reference and are evaluated before the value each takes. A pattern's frame
\ (a link) keeps KIND in DATA; an array pattern the label of its handler in
\ B; an object pattern 1 in D, 1 in B when it has a rest property, and in C
\ the static key of the property being compiled, or 0 for a computed key,
\ which waits on the operand stack.
\ One step of an array pattern gives the next value, or undefined once the
\ iterator is done (MODE 0); in MODE 1 a done iterator jumps to LABEL with
\ nothing. D cells lie above the iterator record.
\ A pattern parameter's names (kind 8 with bit 32) may not repeat any
\ parameter's name.
8 4294967296 OR CONSTANT _JS-PARAM-KIND
: _JS-PAT-DECLARE  ( name kind ctx -- )
    >R DUP 32 RSHIFT IF OVER R@ _JS-SCOPE @ _JS-B @ _JS-FIND IF JS-E-SYNTAX THROW THEN 0xFFFFFFFF AND THEN
    R> _JS-DECLARE DROP ;
: _JS-DSTEP  ( label d mode ctx -- )
    >R _JO-DSTEP-NEXT R@ _JS-EMIT TUCK _JS-C ! 2DUP _JS-DATA ! 2 PICK OVER _JS-B !
    S" done" R@ _JS-COPY-NAME _JO-ITER-RESULT R@ _JS-OPERAND
    _JO-DSTEP-DONE R@ _JS-EMIT OVER _JS-C @ OVER _JS-C ! 2 PICK OVER _JS-DATA ! 3 PICK OVER _JS-B !
    S" value" R@ _JS-COPY-NAME SWAP _JS-D ! DROP _JO-DSTEP-VALUE R@ _JS-EMIT _JS-DATA ! R> 2DROP ;
\ The value an element or property takes, D cells above what its pattern keeps.
: _JS-PAT-GET  ( d frame ctx -- )
    >R DUP _JS-D @ 0= IF DROP R@ _JS-LABEL TUCK SWAP 0 R@ _JS-DSTEP R> _JS-MARK-LABEL EXIT THEN
    _JS-C @ ?DUP IF _JO-GETV R@ _JS-OPERAND ELSE _JO-GETV-KEYED R@ _JS-OP THEN R> _JS-LAST _JS-DATA ! ;
\ Reading tokens again: the compiler reads a pattern's tokens from START
\ once more and then resumes at the token and source position it had reached.
: _JS-REPLAY  ( start ctx -- )
    >R _JS-LINK R@ _JS-TEMP R@ _JS-TOKEN @ OVER _JS-B ! R@ _JS-CURSOR @ OVER _JS-C !
    _JP-PAT-RESTORE R@ _JS-PLAN R> _JS-TOKEN ! ;
: _JS-PAT-RESTORE  ( record ctx -- )  >R DUP _JS-B @ R@ _JS-TOKEN ! _JS-C @ R> _JS-CURSOR ! ;
\ A value's store: a binding initializes its name; an assignment sets the
\ reference below the value and drops the result. A default replaces an
\ undefined value, an anonymous function taking the target's name.
: _JS-PAT-STORE  ( name kind ctx -- )
    >R 0< IF DROP _JO-SET R@ _JS-OP _JO-DROP R> _JS-OP EXIT THEN _JO-INIT R> _JS-NAME-OP ;
: _JS-PAT-DEFAULT  ( name kind ctx -- )
    >R _JS-LINK R@ _JS-TEMP TUCK _JS-DATA ! TUCK _JS-B ! R@ _JS-LABEL OVER _JS-C !
    DUP _JS-C @ _JO-DEFINED-KEEP R@ _JS-OPERAND R@ _JS-TAIL @ OVER _JS-D !
    _JP-PAT-DEFAULT-END R@ _JS-PLAN 1 R> _JS-EXPR ;
: _JS-PAT-DEFAULT-END  ( record ctx -- )
    >R R@ _JS-RVALUE DUP _JS-B @ ?DUP IF OVER _JS-D @ R@ _JS-NAME-AS THEN
    DUP _JS-C @ R@ _JS-MARK-LABEL DUP _JS-B @ SWAP _JS-DATA @ R> _JS-PAT-STORE ;
: _JS-PAT-FINISH  ( name kind ctx -- )
    >R [CHAR] = R@ _JS-ACCEPT IF R> _JS-PAT-DEFAULT ELSE R> _JS-PAT-STORE THEN ;
\ ...target of an array pattern collects the values left in a new array.
: _JS-REST-ARRAY  ( d ctx -- )
    >R _JO-ARRAY R@ _JS-OP R@ _JS-LABEL DUP R@ _JS-MARK-LABEL R@ _JS-LABEL
    DUP 3 PICK 1+ 1 R@ _JS-DSTEP _JO-APPEND R@ _JS-OP SWAP R@ _JS-JUMP R> _JS-MARK-LABEL DROP ;
\ An array pattern iterates its value and closes the iterator at its end,
\ unless it is done; its handler closes the iterator when an exception
\ leaves an element, unless the iterator's own step raised it, and throws
\ the exception again.
: _JS-APAT  ( kind ctx -- )
    >R R@ _JS-TAKE DROP R@ _JS-GET-ITERATOR _JS-LINK R@ _JS-TEMP TUCK _JS-DATA !
    R@ _JS-LABEL DUP _JO-TRY R@ _JS-OPERAND OVER _JS-B ! 1 R@ _JS-TRY-DEPTH +! _JP-APAT-ELEM R> _JS-PLAN ;
: _JS-APAT-END  ( frame ctx -- )
    >R _JO-ENDTRY R@ _JS-OP -1 R@ _JS-TRY-DEPTH +! _JO-PAT-FINISH R@ _JS-OP _JO-DROP R@ _JS-OP
    R@ _JS-LABEL DUP R@ _JS-JUMP SWAP _JS-B @ R@ _JS-MARK-LABEL
    _JO-PAT-THROW-CLOSE R@ _JS-OP _JO-DROP R@ _JS-OP _JO-THROW R@ _JS-OP
    R@ _JS-MARK-LABEL _JO-DROP R@ _JS-OP _JO-DROP R@ _JS-OP _JO-DROP R> _JS-OP ;
\ An object pattern requires an object-coercible value, which stays below
\ its properties' values; with a rest property a record below it collects
\ the keys the other properties took.
: _JS-REST-AHEAD?  ( token -- flag )
    0 SWAP BEGIN DUP WHILE
        DUP _JS-KIND @ DUP _JS-ELLIPSIS = 3 PICK 0= AND IF 2DROP DROP TRUE EXIT THEN
        _JS-NESTING ROT + DUP 0< IF 2DROP FALSE EXIT THEN SWAP _JS-A @ REPEAT 2DROP FALSE ;
: _JS-OPAT  ( kind ctx -- )
    >R R@ _JS-TAKE DROP _JS-LINK R@ _JS-TEMP TUCK _JS-DATA ! 1 OVER _JS-D !
    R@ _JS-TOKEN @ _JS-REST-AHEAD? 1 AND OVER _JS-B ! _JO-PAT-OBJECT R@ _JS-EMIT OVER _JS-B @ SWAP _JS-DATA !
    _JP-OPAT-PROP R> _JS-PLAN ;
: _JS-OPAT-END  ( frame ctx -- )  >R _JO-DROP R@ _JS-OP _JS-B @ IF _JO-DROP R@ _JS-OP THEN R> DROP ;
: _JS-PATTERN  ( kind ctx -- )  DUP _JS-NEXT-KIND [CHAR] [ = IF _JS-APAT ELSE _JS-OPAT THEN ;
\ A nested pattern where an element or property value stands: in an
\ assignment, a bracketed group followed by a comma, closing bracket or =,
\ since anything else makes it part of a reference.
: _JS-NESTED?  ( frame ctx -- flag )
    _JS-TOKEN @ DUP _JS-TOKEN-KIND DUP [CHAR] [ = SWAP [CHAR] { = OR 0= IF 2DROP FALSE EXIT THEN
    SWAP _JS-DATA @ 0< 0= IF DROP TRUE EXIT THEN
    _JS-SKIP-GROUP _JS-TOKEN-KIND DUP [CHAR] , = OVER [CHAR] ] = OR OVER [CHAR] } = OR SWAP [CHAR] = = OR ;
\ A nested pattern takes the element's value; with a default, the default's
\ code comes first and the pattern's tokens are read again after it.
: _JS-PAT-NESTED  ( frame ctx -- )
    >R 0 OVER R@ _JS-PAT-GET _JS-DATA @ R@ _JS-TOKEN @ DUP _JS-SKIP-GROUP
    DUP _JS-TOKEN-KIND [CHAR] = <> IF 2DROP R> _JS-PATTERN EXIT THEN
    R@ _JS-TOKEN ! R@ _JS-TAKE DROP _JS-LINK R@ _JS-TEMP TUCK _JS-B ! TUCK _JS-DATA ! R@ _JS-LABEL OVER _JS-C !
    DUP _JS-C @ _JO-DEFINED-KEEP R@ _JS-OPERAND _JP-PAT-NESTED-END R@ _JS-PLAN 1 R> _JS-EXPR ;
: _JS-PAT-NESTED-END  ( record ctx -- )
    >R R@ _JS-RVALUE DUP _JS-C @ R@ _JS-MARK-LABEL DUP _JS-DATA @ SWAP _JS-B @ R@ _JS-REPLAY R> _JS-PATTERN ;
\ An element or property value: a nested pattern, a name a declaration
\ binds, or an assignment's target, which is evaluated first.
: _JS-PAT-ELEMENT  ( frame ctx -- )
    >R DUP R@ _JS-NESTED? IF R> _JS-PAT-NESTED EXIT THEN
    DUP _JS-DATA @ 0< IF _JP-PAT-TARGET-END R@ _JS-PLAN 16 R> _JS-EXPR EXIT THEN
    R@ _JS-TAKE-NAME DUP 2 PICK _JS-DATA @ R@ _JS-PAT-DECLARE
    0 2 PICK R@ _JS-PAT-GET SWAP _JS-DATA @ R> _JS-PAT-FINISH ;
: _JS-PAT-TARGET-END  ( frame ctx -- )
    >R R@ _JS-NEED-REF R@ _JS-LAST DUP _JS-KIND @ _JO-READ = IF _JS-B @ ELSE DROP 0 THEN
    2 ROT R@ _JS-PAT-GET R@ _JS-NONREF -1 R> _JS-PAT-FINISH ;
: _JS-APAT-REST  ( frame ctx -- )
    >R DUP _JP-APAT-REST-END R@ _JS-PLAN
    DUP R@ _JS-NESTED? IF 0 R@ _JS-REST-ARRAY _JS-DATA @ R> _JS-PATTERN EXIT THEN
    DUP _JS-DATA @ 0< IF _JP-ARRAY-REST-TARGET R@ _JS-PLAN 16 R> _JS-EXPR EXIT THEN
    R@ _JS-TAKE-NAME TUCK SWAP _JS-DATA @ R@ _JS-PAT-DECLARE 0 R@ _JS-REST-ARRAY _JO-INIT R> _JS-NAME-OP ;
: _JS-APAT-ELEM  ( frame ctx -- )
    >R [CHAR] ] R@ _JS-ACCEPT IF R> _JS-APAT-END EXIT THEN
    [CHAR] , R@ _JS-ACCEPT IF 0 OVER R@ _JS-PAT-GET _JO-DROP R@ _JS-OP _JP-APAT-ELEM R> _JS-PLAN EXIT THEN
    _JS-ELLIPSIS R@ _JS-ACCEPT IF R> _JS-APAT-REST EXIT THEN
    DUP _JP-APAT-NEXT R@ _JS-PLAN R> _JS-PAT-ELEMENT ;
: _JS-APAT-NEXT  ( frame ctx -- )
    >R [CHAR] , R@ _JS-ACCEPT IF _JP-APAT-ELEM R> _JS-PLAN EXIT THEN [CHAR] ] R@ _JS-EXPECT R> _JS-APAT-END ;
: _JS-ARRAY-REST-TARGET  ( frame ctx -- )
    NIP >R R@ _JS-NEED-REF 2 R@ _JS-REST-ARRAY R@ _JS-NONREF _JO-SET R@ _JS-OP _JO-DROP R> _JS-OP ;
: _JS-APAT-REST-END  ( frame ctx -- )  >R [CHAR] ] R@ _JS-EXPECT R> _JS-APAT-END ;
\ After each property a rest property's list takes its key, and a computed
\ key leaves the operand stack.
: _JS-OPAT-NEXT  ( frame ctx -- )
    >R DUP _JS-B @ IF DUP _JS-C @ _JO-LIST-KEY R@ _JS-OPERAND ELSE DUP _JS-C @ 0= IF _JO-DROP R@ _JS-OP THEN THEN
    [CHAR] , R@ _JS-ACCEPT IF _JP-OPAT-PROP R> _JS-PLAN EXIT THEN [CHAR] } R@ _JS-EXPECT R> _JS-OPAT-END ;
: _JS-OPAT-KEY  ( frame ctx -- )
    >R [CHAR] ] R@ _JS-EXPECT R@ _JS-RVALUE _JO-KEY R@ _JS-OP [CHAR] : R@ _JS-EXPECT
    DUP _JP-OPAT-NEXT R@ _JS-PLAN R> _JS-PAT-ELEMENT ;
\ A shorthand property is a name followed by a comma, closing brace or =.
: _JS-SHORTHAND?  ( token -- flag )
    DUP _JS-TOKEN-KIND _JS-ID <> IF DROP FALSE EXIT THEN
    _JS-A @ _JS-TOKEN-KIND DUP [CHAR] , = OVER [CHAR] } = OR SWAP [CHAR] = = OR ;
\ ...target of an object pattern takes a new object with the own enumerable
\ properties the others did not name.
: _JS-OPAT-REST  ( frame ctx -- )
    >R DUP _JP-OPAT-REST-END R@ _JS-PLAN
    DUP _JS-DATA @ 0< IF _JP-OBJ-REST-TARGET R@ _JS-PLAN 16 R> _JS-EXPR EXIT THEN
    R@ _JS-TAKE-NAME TUCK SWAP _JS-DATA @ R@ _JS-PAT-DECLARE _JO-OBJ-REST R@ _JS-OP _JO-INIT R> _JS-NAME-OP ;
: _JS-OPAT-PROP  ( frame ctx -- )
    >R [CHAR] } R@ _JS-ACCEPT IF R> _JS-OPAT-END EXIT THEN
    _JS-ELLIPSIS R@ _JS-ACCEPT IF R> _JS-OPAT-REST EXIT THEN
    [CHAR] [ R@ _JS-ACCEPT IF 0 OVER _JS-C ! _JP-OPAT-KEY R@ _JS-PLAN 1 R> _JS-EXPR EXIT THEN
    R@ _JS-TOKEN @ _JS-SHORTHAND? IF R@ _JS-TOKEN @ _JS-B @ OVER _JS-C !
    ELSE R@ _JS-TAKE R@ _JS-LITERAL-NAME OVER _JS-C ! [CHAR] : R@ _JS-EXPECT THEN
    DUP _JP-OPAT-NEXT R@ _JS-PLAN R> _JS-PAT-ELEMENT ;
: _JS-OBJ-REST-TARGET  ( frame ctx -- )
    NIP >R R@ _JS-NEED-REF R@ _JS-NONREF _JO-OBJ-REST R@ _JS-EMIT 2 SWAP _JS-DATA !
    _JO-SET R@ _JS-OP _JO-DROP R> _JS-OP ;
: _JS-OPAT-REST-END  ( frame ctx -- )  >R [CHAR] } R@ _JS-EXPECT R> _JS-OPAT-END ;
\ var, let or const with a pattern: the initializer's code comes first and
\ the pattern's tokens are read again after it.
\ A pattern parameter binds a hidden formal, %n for its position, and the
\ code at the top of the function destructures its argument, or its default
\ when that is undefined, into the function's variables. A list with one
\ is not simple (flag 32).
: _JS-HIDDEN-PARAM  ( code ctx -- formal )
    >R DUP _JS-B @ _JS-PARAM-COUNT [CHAR] 0 + 4 R@ _JS-STRING-SPACE TUCK _JS-HEADER + 2 + W!
    [CHAR] % OVER _JS-HEADER + W!
    DUP 10 R@ _JS-DECLARE DROP OVER _JS-DATA @ 32 AND IF 8 ELSE 10 THEN 2 PICK _JS-B R> _JS-ADD-BINDING NIP ;
: _JS-PATTERN-PARAM  ( code ctx -- )
    >R DUP _JS-DATA DUP @ 32 OR SWAP ! DUP R@ _JS-HIDDEN-PARAM _JS-B @ _JO-READ R@ _JS-NAME-OP _JO-RAW R@ _JS-OP
    R@ _JS-TOKEN @ DUP _JS-SKIP-GROUP DUP _JS-TOKEN-KIND [CHAR] = <> IF
        2DROP _JP-PARAM-PATTERN-END R@ _JS-PLAN _JS-PARAM-KIND R> _JS-PATTERN EXIT THEN
    R@ _JS-TOKEN ! R@ _JS-TAKE DROP OVER _JS-FIRST-DEFAULT
    _JS-LINK R@ _JS-TEMP TUCK _JS-B ! TUCK _JS-DATA ! R@ _JS-LABEL OVER _JS-C !
    DUP _JS-C @ _JO-DEFINED-KEEP R@ _JS-OPERAND _JP-PARAM-PAT-DEFAULT R@ _JS-PLAN 1 R> _JS-EXPR ;
: _JS-PARAM-PAT-DEFAULT  ( record ctx -- )
    >R R@ _JS-RVALUE DUP _JS-C @ R@ _JS-MARK-LABEL DUP _JS-DATA @ _JP-PARAM-PATTERN-END R@ _JS-PLAN
    _JS-B @ R@ _JS-REPLAY _JS-PARAM-KIND R> _JS-PATTERN ;
: _JS-DECL-PATTERN  ( flags ctx -- )
    >R DUP _JP-DECL-END R@ _JS-PLAN R@ _JS-TOKEN @ DUP _JS-SKIP-GROUP R@ _JS-TOKEN !
    [CHAR] = R@ _JS-EXPECT _JS-LINK R@ _JS-TEMP TUCK _JS-B ! TUCK _JS-DATA !
    _JP-DECL-PATTERN R@ _JS-PLAN 1 R> _JS-EXPR ;
: _JS-DECL-PATTERN-END  ( record ctx -- )
    >R R@ _JS-RVALUE DUP _JS-DATA @ SWAP _JS-B @ R@ _JS-REPLAY R> _JS-PATTERN ;
\ [targets] = value and {targets} = value: the value's code comes first, then
\ the pattern's, which leaves the value as the expression's.
: _JS-ASSIGN-PATTERN  ( ctx -- )
    >R R@ _JS-TOKEN @ DUP _JS-SKIP-GROUP R@ _JS-TOKEN ! R@ _JS-TAKE DROP
    _JP-ASSIGN-PATTERN R@ _JS-PLAN 1 R> _JS-EXPR ;
: _JS-ASSIGN-PATTERN-END  ( start ctx -- )
    >R R@ _JS-RVALUE R@ _JS-NONREF _JO-DUP R@ _JS-OP R@ _JS-REPLAY -1 R> _JS-PATTERN ;

: _JS-DECL-ITEM  ( flags ctx -- )
    DUP _JS-NEXT-KIND DUP [CHAR] [ = SWAP [CHAR] { = OR IF _JS-DECL-PATTERN EXIT THEN
    >R DUP R@ _JS-TAKE-NAME OVER R@ _JS-DECLARE ( flags flags binding )
    ROT _JP-DECL-END R@ _JS-PLAN SWAP
    [CHAR] = R@ _JS-ACCEPT IF
        DROP _JS-B @ _JS-LINK R@ _JS-TEMP TUCK _JS-B ! R@ _JS-TAIL @ OVER _JS-C !
        _JO-INIT OVER _JS-DATA ! _JP-PROP R@ _JS-PLAN 1 R> _JS-EXPR EXIT
    THEN
    DUP 1 AND IF JS-E-SYNTAX THROW THEN
    8 AND 0= IF _JO-LITERAL R@ _JS-OP _JS-B @ _JO-INIT R@ _JS-NAME-OP
    ELSE DROP THEN R> DROP ;

\ A function declared directly in a catch block may not take the name of the
\ catch parameter (flag 128).
: _JS-FN-DECL  ( function-token ctx -- )
    >R R@ _JS-TAKE-NAME DUP R@ _JS-SCOPE @ _JS-B @ _JS-FIND ?DUP IF
        _JS-DATA @ 128 AND IF JS-E-SYNTAX THROW THEN THEN
    DUP 8 R@ _JS-DECLARE SWAP
    0 R@ _JS-FUNCTION-CODE TUCK SWAP _JS-C ! SWAP _JS-AUX @ OVER _JS-AUX !
    DUP R@ _JS-FN-START _JS-C @ DUP _JS-A @ _JS-VAR-SCOPE SWAP _JS-A ! R> DROP ;

\ A flow frame holds the enclosing frame in A, its break label in B, the scope
\ to leave in C and its labels in DATA. A loop's continue label is E; a for
\ loop with lexical declarations copies its environment for each iteration
\ (AUX). A switch keeps its clause labels in D, E, F and AUX.
\ A flow frame also records the try depth where it starts, in the gray-link
\ cell, which compiler scratch never uses.
: _JS-NEW-FLOW  ( kind ctx -- frame )
    >R R@ _JS-TEMP R@ _JS-TRY-DEPTH @ OVER _JS-GRAY-LINK ! R@ _JS-BREAK-TARGET @ OVER _JS-A !
    R@ _JS-LABEL OVER _JS-B ! R@ _JS-SCOPE @ OVER _JS-C !
    R@ _JS-PENDING-LABELS @ OVER _JS-DATA ! 0 R@ _JS-PENDING-LABELS !
    DUP R> _JS-BREAK-TARGET ! ;
: _JS-FLOW-FRAME  ( ctx -- frame )  _JS-LINK SWAP _JS-NEW-FLOW ;
: _JS-LOOP-FLOW  ( ctx -- frame )  _JS-LOOP-KIND SWAP _JS-NEW-FLOW ;
\ A for-in loop keeps its iterator on the operand stack, and a switch its
\ discriminant. The try-depth register counts such cells from bit 32, so a
\ break or continue drops the ones it leaves.
4294967296 CONSTANT _JS-RESIDUE-UNIT
: _JS-FOR-IN?  ( ctx -- flag )
    _JS-TOKEN @ DUP _JS-TOKEN-KIND DUP _JS-VAR = OVER _JS-LET = OR SWAP _JS-CONST = OR IF _JS-A @ THEN
    DUP _JS-TOKEN-KIND DUP [CHAR] [ = SWAP [CHAR] { = OR IF _JS-SKIP-GROUP _JS-TOKEN-KIND _JS-IN = EXIT THEN
    DUP _JS-TOKEN-KIND _JS-ID = IF _JS-A @ _JS-TOKEN-KIND _JS-IN = ELSE DROP FALSE THEN ;
\ for (var x in o), (let x in o), (const x in o) and (x in o), or a pattern
\ in place of x. A record keeps the name in B, or the pattern's first token
\ in F, and the declaration in DATA: -1 none, 8 var, 0 let, 1 const.
: _JS-COMPILE-FOR-IN  ( ctx -- )
    >R R@ _JS-NEXT-KIND CASE
        _JS-VAR OF R@ _JS-TAKE DROP 8 ENDOF  _JS-LET OF R@ _JS-TAKE DROP 0 ENDOF
        _JS-CONST OF R@ _JS-TAKE DROP 1 ENDOF  -1 SWAP ENDCASE
    R@ _JS-NEXT-KIND DUP [CHAR] [ = SWAP [CHAR] { = OR IF
        R@ _JS-TOKEN @ DUP _JS-SKIP-GROUP R@ _JS-TOKEN ! _JS-IN R@ _JS-EXPECT
        _JS-LINK R@ _JS-TEMP TUCK _JS-F ! TUCK _JS-DATA ! _JP-FORIN-END R@ _JS-PLAN 0 R> _JS-EXPR EXIT THEN
    R@ _JS-TAKE-NAME _JS-IN R@ _JS-EXPECT OVER 8 = IF DUP 8 R@ _JS-DECLARE DROP THEN
    _JS-LINK R@ _JS-TEMP TUCK _JS-B ! TUCK _JS-DATA ! _JP-FORIN-END R@ _JS-PLAN 0 R> _JS-EXPR ;
\ Each iteration takes the next key, then assigns it through a reference or,
\ for let and const, binds it in a new environment of the loop's block; a
\ pattern's tokens are read again there to take the key.
: _JS-FORIN-NEXT  ( frame depth ctx -- )
    >R _JO-FORIN-NEXT R@ _JS-EMIT TUCK _JS-DATA ! SWAP _JS-B @ SWAP _JS-B ! R> DROP ;
: _JS-FORIN-END  ( record ctx -- )
    >R [CHAR] ) R@ _JS-EXPECT R@ _JS-RVALUE _JO-FORIN-START R@ _JS-OP
    _JS-RESIDUE-UNIT R@ _JS-TRY-DEPTH +! R@ _JS-LOOP-FLOW
    R@ _JS-LABEL DUP 2 PICK _JS-E ! R@ _JS-MARK-LABEL
    OVER _JS-F @ IF DUP 1 R@ _JS-FORIN-NEXT OVER _JS-DATA @ 0 2 WITHIN IF R@ _JS-BLOCK DROP 1 OVER _JS-D ! THEN
        _JP-FORIN-LOOP-END R@ _JS-PLAN 0 _JP-SUBSTMT R@ _JS-PLAN
        DUP _JS-DATA @ SWAP _JS-F @ R@ _JS-REPLAY R> _JS-PATTERN EXIT THEN
    OVER _JS-DATA @ DUP 0< SWAP 8 = OR IF
        OVER _JS-B @ _JO-READ R@ _JS-NAME-OP DUP 3 R@ _JS-FORIN-NEXT
        _JO-SET R@ _JS-OP _JO-DROP R@ _JS-OP
    ELSE DUP 1 R@ _JS-FORIN-NEXT R@ _JS-BLOCK DROP
        OVER _JS-B @ 2 PICK _JS-DATA @ R@ _JS-DECLARE DROP OVER _JS-B @ _JO-INIT R@ _JS-NAME-OP
        1 OVER _JS-D ! THEN
    NIP _JP-FORIN-LOOP-END R@ _JS-PLAN 0 _JP-SUBSTMT R> _JS-PLAN ;
: _JS-FORIN-LOOP-END  ( frame ctx -- )
    >R DUP _JS-D @ IF R@ _JS-BLOCK-END THEN
    DUP _JS-E @ R@ _JS-JUMP DUP _JS-B @ R@ _JS-MARK-LABEL _JO-DROP R@ _JS-OP
    _JS-RESIDUE-UNIT NEGATE R@ _JS-TRY-DEPTH +! _JS-A @ R> _JS-BREAK-TARGET ! ;
\ for (target of e) S: the head is a for-of when a declaration's name, or a
\ name, this or a group followed by member accesses and calls, comes before
\ an unescaped of.
: _JS-OF?  ( token -- flag )
    DUP _JS-TOKEN-KIND _JS-ID <> IF DROP FALSE EXIT THEN
    DUP _JS-C @ OVER _JS-AUX @ - 2 <> IF DROP FALSE EXIT THEN _JS-B @ S" of" _JS-SPELLS? ;
: _JS-SKIP-TARGET  ( token -- token'|0 )
    DUP _JS-TOKEN-KIND DUP _JS-ID = SWAP _JS-THIS = OR IF _JS-A @ ELSE
        DUP _JS-TOKEN-KIND _JS-NESTING 1 <> IF DROP 0 EXIT THEN _JS-SKIP-GROUP THEN
    BEGIN DUP _JS-TOKEN-KIND CASE
        [CHAR] . OF _JS-A @ ?DUP 0= IF 0 EXIT THEN _JS-A @ ENDOF
        [CHAR] [ OF _JS-SKIP-GROUP ENDOF
        [CHAR] ( OF _JS-SKIP-GROUP ENDOF
        DROP EXIT
    ENDCASE AGAIN ;
: _JS-FOR-OF?  ( ctx -- flag )
    _JS-TOKEN @ DUP _JS-TOKEN-KIND DUP _JS-VAR = OVER _JS-LET = OR SWAP _JS-CONST = OR IF
        _JS-A @ DUP _JS-TOKEN-KIND DUP _JS-ID = IF DROP _JS-A @ ELSE
            _JS-NESTING 1 = IF _JS-SKIP-GROUP ELSE DROP FALSE EXIT THEN THEN
    ELSE _JS-SKIP-TARGET THEN _JS-OF? ;
\ The head's record keeps the name (B), or a declaration's pattern (F), and
\ kind (DATA: 8 var, 0 let, 1 const, -1 a name, -2 another target). let and
\ const with a name evaluate the expression in a block that holds the name
\ uninitialized; a declaration's pattern is read again after each step.
\ Another
\ target's code comes first and runs after each step: the head jumps past it
\ to the expression (E), it starts at C, and it ends by jumping to the body
\ (D). An unescaped async cannot be the target's name.
: _JS-COMPILE-FOR-OF  ( ctx -- )
    >R _JS-LINK R@ _JS-TEMP R@ _JS-NEXT-KIND CASE
        _JS-VAR OF R@ _JS-TAKE DROP 8 ENDOF  _JS-LET OF R@ _JS-TAKE DROP 0 ENDOF
        _JS-CONST OF R@ _JS-TAKE DROP 1 ENDOF
        R@ _JS-TOKEN @ DUP _JS-TOKEN-KIND _JS-ID = IF _JS-A @ _JS-OF? ELSE DROP FALSE THEN
        IF -1 ELSE -2 THEN SWAP
    ENDCASE OVER _JS-DATA !
    DUP _JS-DATA @ -2 = IF
        R@ _JS-LABEL DUP R@ _JS-JUMP OVER _JS-E ! R@ _JS-LABEL DUP R@ _JS-MARK-LABEL OVER _JS-C !
        R@ _JS-TOKEN @ DUP _JS-TOKEN-KIND DUP [CHAR] [ = SWAP [CHAR] { = OR IF _JS-SKIP-GROUP _JS-OF? ELSE DROP FALSE THEN IF
            _JP-FOROF-PATTERN R@ _JS-PLAN -1 R> _JS-PATTERN EXIT THEN
        _JP-FOROF-LHS R@ _JS-PLAN 16 R> _JS-EXPR EXIT THEN
    R@ _JS-NEXT-KIND DUP [CHAR] [ = SWAP [CHAR] { = OR IF
        R@ _JS-TOKEN @ DUP _JS-SKIP-GROUP R@ _JS-TOKEN ! OVER _JS-F !
        R@ _JS-TAKE DROP _JP-FOROF-END R@ _JS-PLAN 1 R> _JS-EXPR EXIT THEN
    DUP _JS-DATA @ -1 = IF R@ _JS-TOKEN @ DUP _JS-C @ OVER _JS-AUX @ - 5 = SWAP _JS-B @ S" async" _JS-SPELLS? AND
        IF JS-E-SYNTAX THROW THEN THEN
    R@ _JS-TAKE-NAME OVER _JS-B ! DUP _JS-DATA @ DUP 0< IF
        DROP DUP _JS-B @ R@ _JS-STRICT @ IF DUP _JS-RESTRICTED-NAME? IF JS-E-SYNTAX THROW THEN THEN
        R@ _JS-USES-ARGUMENTS
    ELSE OVER _JS-B @ SWAP DUP 8 = IF R@ _JS-DECLARE DROP ELSE
        R@ _JS-BLOCK DROP R@ _JS-DECLARE DROP THEN THEN
    R@ _JS-TAKE DROP _JP-FOROF-END R@ _JS-PLAN 1 R> _JS-EXPR ;
: _JS-FOROF-PATTERN  ( record ctx -- )
    >R R@ _JS-LABEL DUP R@ _JS-JUMP OVER _JS-D ! DUP _JS-E @ R@ _JS-MARK-LABEL
    R@ _JS-TAKE DROP _JP-FOROF-END R@ _JS-PLAN 1 R> _JS-EXPR ;
: _JS-FOROF-LHS  ( record ctx -- )
    >R R@ _JS-NEED-REF _JO-SET-UNDER R@ _JS-OP R@ _JS-NONREF R> _JS-FOROF-PATTERN ;
\ After each step the value goes to the target: a name, a new binding in a
\ block entered for each iteration (the loop frame's D), a declaration's
\ pattern, read again in such a block for let and const, or another
\ target's code.
: _JS-FOROF-TARGET  ( frame record ctx -- )
    >R DUP _JS-F @ IF DUP _JS-DATA @ 8 <> IF R@ _JS-BLOCK DROP 1 2 PICK _JS-D ! THEN
        NIP DUP _JS-DATA @ SWAP _JS-F @ R@ _JS-REPLAY R> _JS-PATTERN EXIT THEN
    DUP _JS-DATA @ CASE
        -2 OF DUP _JS-C @ R@ _JS-JUMP _JS-D @ R@ _JS-MARK-LABEL ENDOF
        -1 OF _JS-B @ _JO-READ R@ _JS-NAME-OP _JO-SET-UNDER R@ _JS-OP ENDOF
        8 OF _JS-B @ _JO-READ R@ _JS-NAME-OP _JO-SET-UNDER R@ _JS-OP ENDOF
        DROP R@ _JS-BLOCK DROP DUP _JS-B @ TUCK SWAP _JS-DATA @ R@ _JS-DECLARE DROP
        _JO-INIT R@ _JS-NAME-OP 1 OVER _JS-D ! 0
    ENDCASE R> 2DROP ;
\ The iterator record's three operand cells sit below a finally frame (F),
\ whose handler closes the iterator when an exception leaves the body and
\ whose block break, continue and return pass through when they leave the
\ loop. Inside it the loop frame (L) keeps its continue label (E), the label
\ an exhausted iterator jumps to (F) and the finally frame (AUX); a break of
\ the loop itself closes the iterator at L's break label.
: _JS-FOROF-END  ( record ctx -- )
    >R [CHAR] ) R@ _JS-EXPECT R@ _JS-RVALUE DUP _JS-DATA @ 0 2 WITHIN OVER _JS-F @ 0= AND IF R@ _JS-BLOCK-END THEN
    R@ _JS-GET-ITERATOR 3 _JS-RESIDUE-UNIT * R@ _JS-TRY-DEPTH +!
    R@ _JS-PENDING-LABELS @ 0 R@ _JS-PENDING-LABELS ! _JS-FINALLY-KIND R@ _JS-NEW-FLOW
    SWAP R@ _JS-PENDING-LABELS ! R@ _JS-LABEL OVER _JS-E !
    DUP _JS-E @ _JO-TRY R@ _JS-OPERAND 1 R@ _JS-TRY-DEPTH +! R@ _JS-LOOP-FLOW TUCK _JS-AUX !
    R@ _JS-LABEL DUP 2 PICK _JS-E ! R@ _JS-MARK-LABEL R@ _JS-LABEL 2DUP SWAP _JS-F ! R@ _JS-ITER-STEP
    DUP _JP-FOROF-LOOP-END R@ _JS-PLAN 0 _JP-SUBSTMT R@ _JS-PLAN SWAP R> _JS-FOROF-TARGET ;
\ After the body: the finally block, which closes the iterator unless the
\ exception came from its own steps; a break's close; the exhausted exit;
\ and the record's cells dropped.
: _JS-FOROF-FINALLY  ( frame ctx -- )
    >R DUP _JS-E @ R@ _JS-MARK-LABEL _JO-THROW R@ _JS-NODE _JO-LITERAL R@ _JS-OPERAND
    _JS-B @ R@ _JS-MARK-LABEL _JO-FINALLY R@ _JS-EMIT R@ _JS-OWNER @ 0= 1 AND SWAP _JS-DATA !
    _JO-ITER-CLOSE R@ _JS-OP _JO-DROP R@ _JS-OP
    _JO-ENDFINALLY R@ _JS-EMIT R@ _JS-OWNER @ 0= 1 AND SWAP _JS-DATA ! R> DROP ;
: _JS-FOROF-LOOP-END  ( frame ctx -- )
    >R DUP _JS-D @ IF R@ _JS-BLOCK-END THEN DUP _JS-E @ R@ _JS-JUMP
    -1 R@ _JS-TRY-DEPTH +! DUP _JS-AUX @ R@ _JS-FOROF-FINALLY R@ _JS-LABEL SWAP
    DUP _JS-B @ R@ _JS-MARK-LABEL _JO-ENDTRY R@ _JS-OP _JO-ITER-RETURN R@ _JS-OP _JO-DROP R@ _JS-OP
    OVER R@ _JS-JUMP DUP _JS-F @ R@ _JS-MARK-LABEL _JO-ENDTRY R@ _JS-OP
    SWAP R@ _JS-MARK-LABEL _JO-DROP R@ _JS-OP _JO-DROP R@ _JS-OP _JO-DROP R@ _JS-OP
    3 _JS-RESIDUE-UNIT * NEGATE R@ _JS-TRY-DEPTH +! _JS-AUX @ _JS-A @ R> _JS-BREAK-TARGET ! ;
: _JS-COMPILE-FOR  ( ctx -- )
    >R [CHAR] ( R@ _JS-EXPECT R@ _JS-FOR-IN? IF R> _JS-COMPILE-FOR-IN EXIT THEN
    R@ _JS-FOR-OF? IF R> _JS-COMPILE-FOR-OF EXIT THEN R@ _JS-NEXT-KIND DUP _JS-LET = SWAP _JS-CONST = OR IF
        R@ _JS-BLOCK DROP _JP-BLOCK-END R@ _JS-JOB R@ _JS-LOOP-FLOW 1 OVER _JS-AUX !
    ELSE R@ _JS-LOOP-FLOW THEN
    R@ _JS-LABEL OVER _JS-D ! R@ _JS-LABEL OVER _JS-E !
    R@ _JS-LABEL OVER _JS-F ! _JP-FOR-TEST R@ _JS-PLAN TRUE R@ _JS-NO-IN !
    R@ _JS-NEXT-KIND CASE
        [CHAR] ; OF R@ _JS-TAKE DROP ENDOF
        _JS-VAR OF R@ _JS-TAKE DROP 8 R@ _JS-DECL-ITEM ENDOF
        _JS-LET OF R@ _JS-TAKE DROP 0 R@ _JS-DECL-ITEM ENDOF
        _JS-CONST OF R@ _JS-TAKE DROP 1 R@ _JS-DECL-ITEM ENDOF
        [CHAR] ; _JP-EXPECT R@ _JS-PLAN _JO-DROP R@ _JS-EMIT-LATER 0 R@ _JS-EXPR
    ENDCASE R> DROP ;
: _JS-FOR-TEST  ( frame ctx -- )
    >R 0 R@ _JS-NO-IN ! DUP _JS-AUX @ IF _JO-COPY-ENV R@ _JS-OP THEN DUP _JS-D @ R@ _JS-MARK-LABEL
    DUP _JP-FOR-COND R@ _JS-PLAN DROP R@ _JS-NEXT-KIND [CHAR] ; <> IF 0 R@ _JS-EXPR
    ELSE _JO-TRUE R@ _JS-OP THEN R> DROP ;
: _JS-FOR-COND  ( frame ctx -- )
    >R [CHAR] ; R@ _JS-EXPECT R@ _JS-RVALUE DUP _JS-B @ _JO-FALSEJUMP R@ _JS-OPERAND
    DUP _JS-F @ R@ _JS-JUMP DUP _JS-E @ R@ _JS-MARK-LABEL
    DUP _JS-AUX @ IF _JO-COPY-ENV R@ _JS-OP THEN
    _JP-FOR-UPDATE R@ _JS-PLAN R@ _JS-NEXT-KIND [CHAR] ) <> IF
        _JO-DROP R@ _JS-EMIT-LATER 0 R@ _JS-EXPR THEN R> DROP ;
: _JS-FOR-BODY  ( frame ctx -- )
    >R [CHAR] ) R@ _JS-EXPECT DUP _JS-D @ R@ _JS-JUMP DUP _JS-F @ R@ _JS-MARK-LABEL
    _JP-LOOP-END R@ _JS-PLAN 0 _JP-SUBSTMT R> _JS-PLAN ;
: _JS-COMPILE-WHILE  ( ctx -- )
    >R [CHAR] ( R@ _JS-EXPECT R@ _JS-LOOP-FLOW R@ _JS-LABEL
    DUP 2 PICK _JS-E ! R@ _JS-MARK-LABEL _JP-WHILE-COND R@ _JS-PLAN 0 R> _JS-EXPR ;
\ do S while (E) jumps back to S while E holds. Its continue label tests E.
: _JS-COMPILE-DO  ( ctx -- )
    >R R@ _JS-LOOP-FLOW R@ _JS-LABEL DUP R@ _JS-MARK-LABEL OVER _JS-D !
    R@ _JS-LABEL OVER _JS-E ! _JP-DO-WHILE R@ _JS-PLAN 0 _JP-SUBSTMT R> _JS-PLAN ;
: _JS-DO-WHILE  ( frame ctx -- )
    >R _JS-WHILE R@ _JS-EXPECT [CHAR] ( R@ _JS-EXPECT DUP _JS-E @ R@ _JS-MARK-LABEL
    _JP-DO-COND R@ _JS-PLAN 0 R> _JS-EXPR ;
: _JS-DO-COND  ( frame ctx -- )
    >R [CHAR] ) R@ _JS-EXPECT R@ _JS-RVALUE DUP _JS-B @ _JO-FALSEJUMP R@ _JS-OPERAND
    DUP _JS-D @ R@ _JS-JUMP DUP _JS-B @ R@ _JS-MARK-LABEL _JS-A @ R@ _JS-BREAK-TARGET !
    [CHAR] ; R> _JS-ACCEPT DROP ;

\ break and continue leave for the innermost loop or switch (break), loop
\ (continue) or the statement bearing their label, on the same line.
: _JS-IN-LABELS?  ( name labels -- flag )
    BEGIN DUP WHILE 2DUP _JS-B @ _JS-NAME= IF 2DROP TRUE EXIT THEN _JS-A @ REPEAT 2DROP FALSE ;
: _JS-LABELLED-BY?  ( name frame -- flag )  _JS-DATA @ _JS-IN-LABELS? ;
: _JS-SAME-LINE-ID?  ( ctx -- flag )
    _JS-TOKEN @ DUP _JS-TOKEN-KIND _JS-ID = IF _JS-DATA @ 0= ELSE DROP FALSE THEN ;
: _JS-NAMED-TARGET  ( continue? name ctx -- frame )
    _JS-BREAK-TARGET @ BEGIN DUP WHILE
        2DUP _JS-LABELLED-BY? IF NIP SWAP IF
            DUP _JS-KIND @ _JS-LOOP-KIND <> IF JS-E-SYNTAX THROW THEN THEN EXIT THEN
        _JS-A @ REPEAT JS-E-SYNTAX THROW ;
: _JS-NEAREST-TARGET  ( continue? ctx -- frame )
    _JS-BREAK-TARGET @ BEGIN DUP WHILE
        DUP _JS-KIND @ DUP _JS-LOOP-KIND = SWAP _JS-LINK = 3 PICK 0= AND OR IF NIP EXIT THEN
        _JS-A @ REPEAT JS-E-SYNTAX THROW ;
\ A break from try depth FROM to LABEL in FRAME drops the handlers and
\ operand cells between them and returns to the frame's scope.
: _JS-BREAK-NODE  ( label frame from ctx -- instruction )
    >R OVER _JS-GRAY-LINK @ - SWAP _JS-C @ ROT
    _JO-BREAK R> _JS-NODE TUCK _JS-B ! TUCK _JS-C ! TUCK _JS-DATA ! ;
\ A hop to a finally block carries the value on top of the operand stack
\ there as a break would, then pushes it with its continuation (D).
: _JS-HOP-NODE  ( frame from ctx -- instruction )
    >R OVER _JS-B @ -ROT R> _JS-BREAK-NODE _JO-TO-FINALLY OVER _JS-KIND ! ;
\ The innermost finally frame from FRAME out to TARGET, or 0.
: _JS-NEXT-FINALLY  ( target frame -- target frame|0 )
    BEGIN DUP WHILE 2DUP = IF DROP 0 EXIT THEN
        DUP _JS-KIND @ _JS-FINALLY-KIND = IF EXIT THEN _JS-A @ REPEAT ;
\ A break or continue to LABEL in TARGET, or a return (LABEL and TARGET 0),
\ that leaves finally blocks hops to each in turn, innermost first; the last
\ one's continuation completes the exit. A break carries undefined.
: _JS-EXIT  ( label target ctx -- )
    >R DUP R@ _JS-BREAK-TARGET @ _JS-NEXT-FINALLY NIP
    ?DUP 0= IF OVER IF R@ _JS-TRY-DEPTH @ R@ _JS-BREAK-NODE R> _JS-IN-LIST
        ELSE 2DROP _JO-RETURN R> _JS-OP THEN EXIT THEN
    2 PICK IF 0 _JO-LITERAL R@ _JS-OPERAND THEN
    DUP R@ _JS-TRY-DEPTH @ R@ _JS-HOP-NODE DUP R@ _JS-IN-LIST
    BEGIN 2 PICK 2 PICK _JS-A @ _JS-NEXT-FINALLY NIP ?DUP WHILE
        ROT _JS-GRAY-LINK @ OVER SWAP R@ _JS-HOP-NODE ROT OVER SWAP _JS-D !
    REPEAT
    SWAP _JS-GRAY-LINK @ 3 PICK IF _JS-RESIDUE-UNIT + 2SWAP ROT R@ _JS-BREAK-NODE
    ELSE DROP NIP NIP _JO-RETURN R@ _JS-NODE THEN SWAP _JS-D ! R> DROP ;
: _JS-COMPILE-JUMP  ( continue? ctx -- )
    >R DUP R@ _JS-SAME-LINE-ID? IF R@ _JS-TAKE-NAME R@ _JS-NAMED-TARGET
    ELSE R@ _JS-NEAREST-TARGET THEN
    SWAP IF DUP _JS-E @ ELSE DUP _JS-B @ THEN SWAP R@ _JS-EXIT R> _JS-STMT-END ;

\ L: S. A loop takes its pending labels; any other statement gets a frame that
\ break L leaves. A label may not repeat within the statement it labels.
: _JS-LABELLED?  ( ctx -- flag )
    _JS-TOKEN @ DUP _JS-TOKEN-KIND _JS-ID = IF _JS-A @ _JS-TOKEN-KIND [CHAR] : = ELSE DROP FALSE THEN ;
: _JS-LABEL-IN-USE?  ( name ctx -- flag )
    2DUP _JS-PENDING-LABELS @ _JS-IN-LABELS? IF 2DROP TRUE EXIT THEN
    _JS-BREAK-TARGET @ BEGIN DUP WHILE 2DUP _JS-LABELLED-BY? IF 2DROP TRUE EXIT THEN
        _JS-A @ REPEAT 2DROP FALSE ;
: _JS-COMPILE-LABELLED  ( ctx -- )
    >R R@ _JS-TAKE-NAME [CHAR] : R@ _JS-EXPECT DUP R@ _JS-LABEL-IN-USE? IF JS-E-SYNTAX THROW THEN
    _JS-LINK R@ _JS-TEMP TUCK _JS-B ! R@ _JS-PENDING-LABELS @ OVER _JS-A ! R@ _JS-PENDING-LABELS !
    R@ _JS-NEXT-KIND DUP _JS-FOR = OVER _JS-WHILE = OR SWAP _JS-DO = OR R@ _JS-LABELLED? OR IF
        1 _JP-SUBSTMT R> _JS-PLAN EXIT THEN
    _JS-LABEL-KIND R@ _JS-NEW-FLOW _JP-LABELLED-END R@ _JS-PLAN 1 _JP-SUBSTMT R> _JS-PLAN ;
: _JS-LOOP-END  ( frame ctx -- )
    >R DUP _JS-E @ R@ _JS-JUMP DUP _JS-B @ R@ _JS-MARK-LABEL
    _JS-A @ R> _JS-BREAK-TARGET ! ;

\ At the top level a loop, if, switch or try statement completes with
\ undefined unless a statement inside it leaves a value; so does a catch block.
: _JS-RESET-COMPLETION  ( ctx -- )
    DUP _JS-OWNER @ IF DROP EXIT THEN 0 _JO-LITERAL 2 PICK _JS-OPERAND _JO-COMPLETE SWAP _JS-OP ;
\ Which clauses a try statement has, read ahead from its block's first token.
: _JS-TRY-CLAUSES  ( token -- catch? finally? )
    DUP _JS-TOKEN-KIND [CHAR] { <> IF JS-E-SYNTAX THROW THEN
    _JS-SKIP-GROUP DUP _JS-TOKEN-KIND _JS-CATCH = DUP IF SWAP _JS-A @
        DUP _JS-TOKEN-KIND [CHAR] ( = IF _JS-SKIP-GROUP THEN
        DUP _JS-TOKEN-KIND [CHAR] { <> IF JS-E-SYNTAX THROW THEN _JS-SKIP-GROUP SWAP THEN
    SWAP _JS-TOKEN-KIND _JS-FINALLY = 2DUP OR 0= IF JS-E-SYNTAX THROW THEN ;
\ A finally clause pushes its handler, whose target is the frame's E, first.
: _JS-COMPILE-TRY  ( ctx -- )
    >R R@ _JS-TOKEN @ _JS-TRY-CLAUSES IF
        _JS-FINALLY-KIND R@ _JS-NEW-FLOW R@ _JS-LABEL OVER _JS-E !
        DUP _JS-E @ _JO-TRY R@ _JS-OPERAND 1 R@ _JS-TRY-DEPTH +! _JP-FINALLY R@ _JS-PLAN THEN
    IF 1 R@ _JS-TRY-DEPTH +! R@ _JS-LABEL DUP _JO-TRY R@ _JS-OPERAND _JP-TRY-END R@ _JS-PLAN THEN
    [CHAR] { R@ _JS-EXPECT R> _JS-BLOCK-STMTS ;
\ catch (e) binds the exception in the block's scope, catch (pattern)
\ destructures it there, and catch without a binding drops it.
: _JS-CATCH-BODY  ( ctx -- )
    >R R@ _JS-RESET-COMPLETION [CHAR] { R@ _JS-EXPECT _JP-BLOCK-END R@ _JS-JOB [CHAR] } _JP-STMTS R> _JS-PLAN ;
: _JQ-CATCH-BODY  ( arg ctx -- )  NIP >R [CHAR] ) R@ _JS-EXPECT R> _JS-CATCH-BODY ;
: _JS-COMPILE-CATCH  ( catch-label ctx -- )
    >R -1 R@ _JS-TRY-DEPTH +! _JO-ENDTRY R@ _JS-OP R@ _JS-LABEL DUP R@ _JS-JUMP _JP-LABEL R@ _JS-PLAN
    R@ _JS-MARK-LABEL _JS-CATCH R@ _JS-EXPECT R@ _JS-BLOCK DROP
    [CHAR] ( R@ _JS-ACCEPT IF R@ _JS-NEXT-KIND DUP [CHAR] [ = SWAP [CHAR] { = OR IF
            _JP-CATCH-BODY R@ _JS-JOB 0 R> _JS-PATTERN EXIT THEN
        R@ _JS-TAKE-NAME DUP 128 R@ _JS-DECLARE DROP
        _JO-INIT R@ _JS-NAME-OP [CHAR] ) R@ _JS-EXPECT ELSE _JO-DROP R@ _JS-OP THEN
    R> _JS-CATCH-BODY ;
\ Every way out of the try block and catch clause reaches the finally block
\ with a value and a continuation above the try statement's operand cells:
\ undefined twice on completion, the exception and a THROW instruction when
\ one escapes, and a break, continue or return's from _JS-EXIT. The block
\ runs with the completion value set aside; its end restores that value and
\ takes the continuation, unless the block itself left.
: _JS-FINALLY-START  ( frame ctx -- )
    >R _JO-ENDTRY R@ _JS-OP -1 R@ _JS-TRY-DEPTH +!
    0 _JO-LITERAL R@ _JS-OPERAND 0 _JO-LITERAL R@ _JS-OPERAND DUP _JS-B @ R@ _JS-JUMP
    DUP _JS-E @ R@ _JS-MARK-LABEL _JO-THROW R@ _JS-NODE _JO-LITERAL R@ _JS-OPERAND
    DUP _JS-B @ R@ _JS-MARK-LABEL _JO-FINALLY R@ _JS-EMIT R@ _JS-OWNER @ 0= 1 AND SWAP _JS-DATA !
    _JS-A @ R@ _JS-BREAK-TARGET ! 3 _JS-RESIDUE-UNIT * R@ _JS-TRY-DEPTH +!
    _JS-FINALLY R@ _JS-EXPECT 0 _JP-FINALLY-END R@ _JS-PLAN [CHAR] { R@ _JS-EXPECT R> _JS-BLOCK-STMTS ;
: _JS-FINALLY-END  ( arg ctx -- )
    NIP >R _JO-ENDFINALLY R@ _JS-EMIT R@ _JS-OWNER @ 0= 1 AND SWAP _JS-DATA !
    3 _JS-RESIDUE-UNIT * NEGATE R> _JS-TRY-DEPTH +! ;

\ Each switch clause has a test entry and a body entry. A completed body
\ jumps to the next body, bypassing its test, as required for fall-through.
: _JS-SWITCH-CLAUSE  ( frame ctx -- )
    >R DUP _JS-E @ ?DUP IF R@ _JS-JUMP THEN
    DUP _JS-D @ ?DUP IF R@ _JS-MARK-LABEL THEN
    R@ _JS-NEXT-KIND [CHAR] } = IF
        R@ _JS-TAKE DROP DUP _JS-F @ ?DUP IF R@ _JS-JUMP THEN
        DUP _JS-E @ ?DUP IF R@ _JS-MARK-LABEL THEN
        DUP _JS-B @ R@ _JS-MARK-LABEL _JO-DROP R@ _JS-OP _JS-RESIDUE-UNIT NEGATE R@ _JS-TRY-DEPTH +!
        _JS-A @ R@ _JS-BREAK-TARGET ! R> _JS-BLOCK-END EXIT THEN
    R@ _JS-LABEL OVER _JS-D ! R@ _JS-LABEL OVER _JS-AUX !
    R@ _JS-TAKE _JS-KIND @ CASE
        _JS-CASE OF _JO-DUP R@ _JS-OP DUP _JP-CASE-BODY R@ _JS-PLAN
            0 R@ _JS-EXPR ENDOF
        _JS-DEFAULT OF DUP _JS-F @ IF JS-E-SYNTAX THROW THEN
            DUP _JS-AUX @ OVER _JS-F ! DUP _JS-D @ R@ _JS-JUMP
            DUP _JP-CASE-BODY R@ _JS-PLAN ENDOF
        JS-E-SYNTAX THROW
    ENDCASE DROP R> DROP ;
: _JS-CASE-BODY  ( frame ctx -- )
    >R [CHAR] : R@ _JS-EXPECT
    DUP _JS-AUX @ OVER _JS-F @ <> IF _JO-STRICTEQ R@ _JS-OP
        DUP _JS-D @ _JO-FALSEJUMP R@ _JS-OPERAND THEN
    DUP _JS-AUX @ R@ _JS-MARK-LABEL DUP _JS-E @ ?DUP IF R@ _JS-MARK-LABEL THEN
    R@ _JS-LABEL OVER _JS-E ! _JP-SWITCH-END R> _JS-PLAN ;
: _JS-CLAUSE-STMTS  ( frame ctx -- )
    >R R@ _JS-NEXT-KIND DUP _JS-CASE = OVER _JS-DEFAULT = OR SWAP [CHAR] } = OR IF
        _JP-CLAUSE R> _JS-PLAN ELSE _JP-SWITCH-END R@ _JS-PLAN _JP-STMT R> _JS-JOB THEN ;

: _JS-STMT  ( ctx -- )
    DUP >R _JS-NEXT-KIND CASE
        [CHAR] ; OF R@ _JS-TAKE DROP ENDOF
        [CHAR] { OF R@ _JS-TAKE DROP R@ _JS-BLOCK-STMTS ENDOF
        _JS-VAR OF R@ _JS-TAKE DROP 8 R@ _JS-DECL-ITEM ENDOF
        _JS-LET OF R@ _JS-TAKE DROP 0 R@ _JS-DECL-ITEM ENDOF
        _JS-CONST OF R@ _JS-TAKE DROP 1 R@ _JS-DECL-ITEM ENDOF
        _JS-FUNCTION OF R@ _JS-TAKE R@ _JS-FN-DECL ENDOF
        _JS-RETURN OF R@ _JS-OWNER @ 0= IF JS-E-SYNTAX THROW THEN R@ _JS-TAKE DROP
            _JP-RETURN R@ _JS-JOB R@ _JS-TOKEN @ _JS-AS-END?
            R@ _JS-NEXT-KIND [CHAR] ; = OR IF _JO-LITERAL R@ _JS-OP ELSE 0 R@ _JS-EXPR THEN ENDOF
        _JS-THROW OF R@ _JS-TAKE DROP R@ _JS-TOKEN @ DUP 0= IF JS-E-SYNTAX THROW THEN
            _JS-DATA @ IF JS-E-SYNTAX THROW THEN _JP-THROW R@ _JS-JOB 0 R@ _JS-EXPR ENDOF
        _JS-IF OF R@ _JS-TAKE DROP R@ _JS-RESET-COMPLETION [CHAR] ( R@ _JS-EXPECT
            _JP-IF-COND R@ _JS-JOB 0 R@ _JS-EXPR ENDOF
        _JS-WHILE OF R@ _JS-TAKE DROP R@ _JS-RESET-COMPLETION R@ _JS-COMPILE-WHILE ENDOF
        _JS-FOR OF R@ _JS-TAKE DROP R@ _JS-RESET-COMPLETION R@ _JS-COMPILE-FOR ENDOF
        _JS-BREAK OF R@ _JS-TAKE DROP FALSE R@ _JS-COMPILE-JUMP ENDOF
        _JS-CONTINUE OF R@ _JS-TAKE DROP TRUE R@ _JS-COMPILE-JUMP ENDOF
        _JS-DO OF R@ _JS-TAKE DROP R@ _JS-RESET-COMPLETION R@ _JS-COMPILE-DO ENDOF
        _JS-TRY OF R@ _JS-TAKE DROP R@ _JS-RESET-COMPLETION R@ _JS-COMPILE-TRY ENDOF
        _JS-SWITCH OF R@ _JS-TAKE DROP R@ _JS-RESET-COMPLETION [CHAR] ( R@ _JS-EXPECT _JP-SWITCH-BEGIN R@ _JS-JOB
            0 R@ _JS-EXPR ENDOF
        R@ _JS-LABELLED? IF R@ _JS-COMPILE-LABELLED ELSE _JP-EXPR-END R@ _JS-JOB 0 R@ _JS-EXPR THEN
    ENDCASE R> DROP ;

\ Unary operators other than ++ and -- form a UnaryExpression, which cannot be
\ the left operand of ** unless parenthesized. Strict code cannot delete a name.
: _JS-UNARY?  ( op -- flag )
    DUP _JO-POS = OVER _JO-NEG = OR OVER _JO-NOT = OR OVER _JO-BITNOT = OR
    OVER _JO-TYPEOF = OR OVER _JO-VOID = OR SWAP _JO-DELETE = OR ;
: _JS-OPERATOR-END  ( op ctx -- )
    >R DUP _JO-INC = OVER _JO-DEC = OR IF R@ _JS-NEED-REF ELSE
        DUP _JO-DELETE = IF R@ _JS-STRICT @ R@ _JS-LVALUE @ AND IF
            R@ _JS-LAST _JS-KIND @ _JO-READ = IF JS-E-SYNTAX THROW THEN THEN
        ELSE DUP _JO-TYPEOF <> IF R@ _JS-RVALUE THEN THEN THEN
    DUP R@ _JS-OP R@ _JS-NONREF _JS-UNARY? IF R@ _JS-LAST R@ _JS-UNARY-END ! THEN R> DROP ;

\ A loop body, if branch or labelled item is a single statement, never a
\ lexical declaration; only sloppy if and labels allow a function there.
: _JS-LABELLED-FUNCTION?  ( ctx -- flag )
    _JS-TOKEN @ BEGIN DUP _JS-TOKEN-KIND _JS-ID = IF DUP _JS-A @ _JS-TOKEN-KIND [CHAR] : = ELSE FALSE THEN
    WHILE _JS-A @ _JS-A @ REPEAT _JS-TOKEN-KIND _JS-FUNCTION = ;
: _JS-SUBSTMT  ( function-ok? ctx -- )
    OVER 0= OVER _JS-LABELLED-FUNCTION? AND IF JS-E-SYNTAX THROW THEN
    >R R@ _JS-NEXT-KIND DUP _JS-LET = SWAP _JS-CONST = OR IF JS-E-SYNTAX THROW THEN
    R@ _JS-NEXT-KIND _JS-FUNCTION = IF R@ _JS-STRICT @ 0= AND 0= IF JS-E-SYNTAX THROW THEN
    ELSE DROP THEN R> _JS-STMT ;

: _JS-STMT-LIST  ( end-kind ctx -- )
    >R DUP R@ _JS-NEXT-KIND = IF IF R@ _JS-TAKE DROP THEN R> DROP EXIT THEN
    R@ _JS-NEXT-KIND 0= IF JS-E-SYNTAX THROW THEN
    _JP-STMTS R@ _JS-PLAN _JP-STMT R> _JS-JOB ;

\ Parser actions not handled by a word of their own. Each takes its planned
\ argument and the context.
: _JQ-STMT  ( arg ctx -- )  NIP _JS-STMT ;
: _JQ-EXPR  ( min ctx -- )  >R _JP-REST R@ _JS-PLAN R> _JS-PREFIX ;
: _JQ-RESOLVE  ( arg ctx -- )  NIP DUP _JS-RVALUE _JS-NONREF ;
: _JQ-MEMBER-END  ( arg ctx -- )
    NIP >R [CHAR] ] R@ _JS-EXPECT R@ _JS-RVALUE _JO-KEY R@ _JS-OP
    _JO-PROPERTY R@ _JS-OP R> _JS-REF-RESULT ;
: _JQ-NEW-END  ( arg ctx -- )
    NIP >R R@ _JS-RVALUE _JO-PRECALL R@ _JS-OP [CHAR] ( R@ _JS-ACCEPT IF _JO-NEW R> _JS-CALL-ARGS
    ELSE _JO-NEW R@ _JS-OP R> _JS-NONREF THEN ;
: _JQ-ARRAY  ( arg ctx -- )  NIP _JS-ARRAY-ITEM ;
: _JS-ARRAY-NEXT  ( ctx -- )
    >R [CHAR] , R@ _JS-ACCEPT IF _JP-ARRAY R> _JS-JOB ELSE [CHAR] ] R@ _JS-EXPECT R> _JS-NONREF THEN ;
: _JQ-ARRAY-END  ( arg ctx -- )  NIP >R R@ _JS-RVALUE _JO-APPEND R@ _JS-OP R> _JS-ARRAY-NEXT ;
: _JQ-ARRAY-SPREAD  ( arg ctx -- )  NIP >R R@ _JS-RVALUE R@ _JS-SPREAD-LOOP R> _JS-ARRAY-NEXT ;
: _JQ-OBJ  ( literal ctx -- )  _JS-OBJ-ITEM ;
\ key: function () {} names the function from the key.
: _JQ-OBJ-END  ( literal ctx -- )
    >R R@ _JS-RVALUE DUP _JS-E @ IF _JO-SET-PROTO R@ _JS-OP ELSE
        DUP _JS-C @ ?DUP IF OVER _JS-D @ 2DUP R@ _JS-NAME-AS DROP _JO-DEFINE R@ _JS-OPERAND
        ELSE DUP _JS-D @ R@ _JS-LONE-FUNCTION 0<> 1 AND _JO-DEFINE-KEY R@ _JS-EMIT _JS-DATA ! THEN THEN
    R> _JS-OBJ-NEXT ;
: _JQ-EXPR-END  ( arg ctx -- )  NIP _JS-EXPR-END ;
: _JQ-PROP  ( frame ctx -- )
    >R R@ _JS-RVALUE DUP _JS-B @ OVER _JS-C @ R@ _JS-NAME-AS DUP _JS-B @ SWAP _JS-DATA @ R> _JS-NAME-OP ;
: _JQ-DECL-END  ( flags ctx -- )
    >R [CHAR] , R@ _JS-ACCEPT IF R> _JS-DECL-ITEM ELSE DROP R> _JS-STMT-END THEN ;
: _JQ-RETURN  ( arg ctx -- )  NIP >R R@ _JS-STMT-END R@ _JS-RVALUE 0 0 R> _JS-EXIT ;
: _JQ-THROW  ( arg ctx -- )  NIP >R R@ _JS-STMT-END R@ _JS-RVALUE _JO-THROW R> _JS-OP ;
: _JQ-BLOCK-END  ( arg ctx -- )  NIP _JS-BLOCK-END ;
: _JQ-LABEL  ( label ctx -- )  TUCK _JS-MARK-LABEL _JS-NONREF ;
: _JQ-IF-COND  ( arg ctx -- )
    NIP >R [CHAR] ) R@ _JS-EXPECT R@ _JS-RVALUE R@ _JS-LABEL DUP _JO-FALSEJUMP R@ _JS-OPERAND
    _JP-IF-ELSE R@ _JS-PLAN 1 _JP-SUBSTMT R> _JS-PLAN ;
: _JQ-IF-ELSE  ( label ctx -- )
    >R _JS-ELSE R@ _JS-ACCEPT IF R@ _JS-LABEL DUP R@ _JS-JUMP
        _JP-LABEL R@ _JS-PLAN 1 _JP-SUBSTMT R@ _JS-PLAN THEN R> _JS-MARK-LABEL ;
: _JQ-PAREN-END  ( no-in ctx -- )
    >R R@ _JS-NO-IN ! [CHAR] ) R@ _JS-EXPECT 0 R@ _JS-UNARY-END !
    0 R@ _JS-LOGIC-END ! 0 R> _JS-COALESCE-END ! ;
: _JQ-LOGIC-END  ( label ctx -- )  >R DUP R@ _JS-MARK-LABEL R@ _JS-LOGIC-END ! R> _JS-NONREF ;
: _JQ-COALESCE-END  ( label ctx -- )  >R DUP R@ _JS-MARK-LABEL R@ _JS-COALESCE-END ! R> _JS-NONREF ;
: _JQ-LABELLED-END  ( frame ctx -- )
    >R DUP _JS-B @ R@ _JS-MARK-LABEL _JS-A @ R> _JS-BREAK-TARGET ! ;
: _JQ-TERNARY-ELSE  ( label ctx -- )
    >R DUP _JS-DATA @ R@ _JS-NO-IN ! [CHAR] : R@ _JS-EXPECT R@ _JS-RVALUE R@ _JS-LABEL
    DUP R@ _JS-JUMP _JP-LABEL R@ _JS-PLAN R@ _JS-MARK-LABEL _JP-RESOLVE R@ _JS-JOB 1 R> _JS-EXPR ;
: _JQ-WHILE-COND  ( frame ctx -- )
    >R [CHAR] ) R@ _JS-EXPECT R@ _JS-RVALUE DUP _JS-B @ _JO-FALSEJUMP R@ _JS-OPERAND
    _JP-LOOP-END R@ _JS-PLAN 0 _JP-SUBSTMT R> _JS-PLAN ;
: _JQ-SWITCH-BEGIN  ( arg ctx -- )
    NIP >R [CHAR] ) R@ _JS-EXPECT [CHAR] { R@ _JS-EXPECT
    R@ _JS-RVALUE R@ _JS-BLOCK DROP _JS-RESIDUE-UNIT R@ _JS-TRY-DEPTH +!
    R@ _JS-FLOW-FRAME _JP-CLAUSE R> _JS-PLAN ;

\ Each parser action indexes the word that performs it.
96 CONSTANT _JS-ACTION-COUNT
CREATE _JS-ACTIONS ( holds: xt( arg ctx -- ) )  _JS-ACTION-COUNT CELLS ALLOT
_JS-ACTIONS _JS-ACTION-COUNT CELLS 0 FILL
: _JS-ACTION!  ( xt action -- )  CELLS _JS-ACTIONS + ! ;
: _JS-PARSER-STEP  ( arg action ctx -- )
    SWAP DUP _JS-ACTION-COUNT U< 0= IF JS-E-INTERNAL THROW THEN
    CELLS _JS-ACTIONS + @ ?DUP 0= IF JS-E-INTERNAL THROW THEN EXECUTE ;
' _JS-STMT-LIST _JP-STMTS _JS-ACTION!       ' _JQ-STMT _JP-STMT _JS-ACTION!
' _JS-FORIN-END _JP-FORIN-END _JS-ACTION!  ' _JS-FORIN-LOOP-END _JP-FORIN-LOOP-END _JS-ACTION!
' _JS-SUBSTMT _JP-SUBSTMT _JS-ACTION!       ' _JQ-EXPR _JP-EXPR _JS-ACTION!
' _JS-REST _JP-REST _JS-ACTION!             ' _JS-EXPECT _JP-EXPECT _JS-ACTION!
' _JS-OP _JP-EMIT _JS-ACTION!               ' _JS-OPERATOR-END _JP-BIN-END _JS-ACTION!
' _JQ-RESOLVE _JP-RESOLVE _JS-ACTION!       ' _JS-ARG _JP-ARG _JS-ACTION!
' _JS-ARG-END _JP-ARG-END _JS-ACTION!       ' _JQ-MEMBER-END _JP-MEMBER-END _JS-ACTION!
' _JQ-NEW-END _JP-NEW-END _JS-ACTION!       ' _JQ-ARRAY _JP-ARRAY _JS-ACTION!
' _JQ-ARRAY-END _JP-ARRAY-END _JS-ACTION!   ' _JQ-OBJ _JP-OBJ _JS-ACTION!
' _JS-OBJ-KEY _JP-OBJ-KEY _JS-ACTION!       ' _JS-OBJ-METHOD-END _JP-OBJ-METHOD-END _JS-ACTION!
' _JQ-OBJ-END _JP-OBJ-END _JS-ACTION!       ' _JS-FN-END _JP-FN-END _JS-ACTION!
' _JQ-EXPR-END _JP-EXPR-END _JS-ACTION!     ' _JQ-PROP _JP-PROP _JS-ACTION!
' _JQ-DECL-END _JP-DECL-END _JS-ACTION!     ' _JQ-RETURN _JP-RETURN _JS-ACTION!
' _JQ-THROW _JP-THROW _JS-ACTION!           ' _JQ-BLOCK-END _JP-BLOCK-END _JS-ACTION!
' _JQ-LABEL _JP-LABEL _JS-ACTION!           ' _JQ-IF-COND _JP-IF-COND _JS-ACTION!
' _JQ-IF-ELSE _JP-IF-ELSE _JS-ACTION!       ' _JS-STORE-END _JP-STORE-END _JS-ACTION!
' _JS-LOGIC-SET-END _JP-LOGIC-SET-END _JS-ACTION!
' _JQ-PAREN-END _JP-PAREN-END _JS-ACTION!   ' _JQ-LOGIC-END _JP-LOGIC-END _JS-ACTION!
' _JQ-COALESCE-END _JP-COALESCE-END _JS-ACTION!
' _JS-DO-WHILE _JP-DO-WHILE _JS-ACTION!     ' _JS-DO-COND _JP-DO-COND _JS-ACTION!
' _JQ-LABELLED-END _JP-LABELLED-END _JS-ACTION!
' _JQ-TERNARY-ELSE _JP-TERNARY-ELSE _JS-ACTION!
' _JS-FOR-TEST _JP-FOR-TEST _JS-ACTION!     ' _JS-FOR-COND _JP-FOR-COND _JS-ACTION!
' _JS-FOR-BODY _JP-FOR-UPDATE _JS-ACTION!   ' _JQ-WHILE-COND _JP-WHILE-COND _JS-ACTION!
' _JS-LOOP-END _JP-LOOP-END _JS-ACTION!     ' _JS-COMPILE-CATCH _JP-TRY-END _JS-ACTION!
' _JQ-SWITCH-BEGIN _JP-SWITCH-BEGIN _JS-ACTION!
' _JS-FINALLY-START _JP-FINALLY _JS-ACTION! ' _JS-FINALLY-END _JP-FINALLY-END _JS-ACTION!
' _JS-PARAM-END _JP-PARAM-END _JS-ACTION!   ' _JS-BODY-END _JP-BODY-END _JS-ACTION!
' _JS-TEMPLATE-SPAN _JP-TEMPLATE-SPAN _JS-ACTION!  ' _JS-TAG-SPAN _JP-TAG-SPAN _JS-ACTION!
' _JS-SWITCH-CLAUSE _JP-CLAUSE _JS-ACTION!  ' _JS-CASE-BODY _JP-CASE-BODY _JS-ACTION!
' _JS-CLAUSE-STMTS _JP-SWITCH-END _JS-ACTION!
' _JS-FOROF-END _JP-FOROF-END _JS-ACTION!   ' _JS-FOROF-LOOP-END _JP-FOROF-LOOP-END _JS-ACTION!
' _JS-FOROF-LHS _JP-FOROF-LHS _JS-ACTION!
' _JQ-ARRAY-SPREAD _JP-ARRAY-SPREAD _JS-ACTION!  ' _JS-SPREAD-ARG _JP-SPREAD-ARG _JS-ACTION!
' _JS-OBJ-SPREAD _JP-OBJ-SPREAD _JS-ACTION!
' _JS-APAT-ELEM _JP-APAT-ELEM _JS-ACTION!   ' _JS-APAT-NEXT _JP-APAT-NEXT _JS-ACTION!
' _JS-APAT-REST-END _JP-APAT-REST-END _JS-ACTION!   ' _JS-ARRAY-REST-TARGET _JP-ARRAY-REST-TARGET _JS-ACTION!
' _JS-OPAT-PROP _JP-OPAT-PROP _JS-ACTION!   ' _JS-OPAT-KEY _JP-OPAT-KEY _JS-ACTION!
' _JS-OPAT-NEXT _JP-OPAT-NEXT _JS-ACTION!   ' _JS-OPAT-REST-END _JP-OPAT-REST-END _JS-ACTION!
' _JS-OBJ-REST-TARGET _JP-OBJ-REST-TARGET _JS-ACTION!   ' _JS-PAT-TARGET-END _JP-PAT-TARGET-END _JS-ACTION!
' _JS-PAT-DEFAULT-END _JP-PAT-DEFAULT-END _JS-ACTION!   ' _JS-PAT-NESTED-END _JP-PAT-NESTED-END _JS-ACTION!
' _JS-PAT-RESTORE _JP-PAT-RESTORE _JS-ACTION!   ' _JS-DECL-PATTERN-END _JP-DECL-PATTERN _JS-ACTION!
' _JS-ASSIGN-PATTERN-END _JP-ASSIGN-PATTERN _JS-ACTION!   ' _JS-FOROF-PATTERN _JP-FOROF-PATTERN _JS-ACTION!
' _JQ-CATCH-BODY _JP-CATCH-BODY _JS-ACTION!   ' _JS-PATTERN-PARAM _JP-PATTERN-PARAM _JS-ACTION!
' _JS-PARAM-PAT-DEFAULT _JP-PARAM-PAT-DEFAULT _JS-ACTION!   ' _JS-PARAM-SEP _JP-PARAM-PATTERN-END _JS-ACTION!
: _JQ-ASSIGN-START  ( arg ctx -- )  NIP _JS-ASSIGN-PATTERN ;
' _JQ-ASSIGN-START _JP-ASSIGN-START _JS-ACTION!

\ Tokens, parser tasks and the name table expire with their compilation.
: _JS-END-COMPILE  ( ctx -- )
    DUP _JS-UNARY-END 6 CELLS 0 FILL DUP _JS-RELEASE-SCRATCH DUP _JS-RELEASE-NAMES
    0 OVER _JS-FREE-LINKS ! 0 OVER _JS-TOKEN ! 0 OVER _JS-TASKS ! 0 SWAP _JS-TAIL ! ;

: _JS-COMPILE  ( ctx -- )
    DUP _JS-UNARY-END 6 CELLS 0 FILL DUP >R _JS-PROGRAM R@ _JS-TAIL !
    1 0 R@ _JS-NEW-SCOPE DUP R@ _JS-SCOPE ! R@ _JS-DECLS !
    R@ _JS-DIRECTIVES 0 _JP-STMTS R@ _JS-PLAN
    BEGIN R@ _JS-TASKS @ ?DUP WHILE
        DUP _JS-A @ R@ _JS-TASKS ! DUP _JS-B @ OVER _JS-DATA @
        ROT R@ _JS-RECYCLE R@ _JS-PARSER-STEP
    REPEAT R> DROP ;
