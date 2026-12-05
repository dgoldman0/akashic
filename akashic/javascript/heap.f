\ Context-owned JavaScript values, environments and bytecode.
PROVIDED akashic-js-heap
REQUIRE ../numeric/decimal.f

0 CONSTANT JS-OK
1 CONSTANT JS-E-SYNTAX
2 CONSTANT JS-E-REFERENCE
3 CONSTANT JS-E-TYPE
4 CONSTANT JS-E-MEMORY
5 CONSTANT JS-E-UNSUPPORTED
6 CONSTANT JS-E-INTERNAL
7 CONSTANT JS-E-THROWN
8 CONSTANT JS-E-RANGE
9 CONSTANT JS-E-ACTIVE

0 CONSTANT JS-UNDEFINED
1 CONSTANT JS-NUMBER
2 CONSTANT JS-FUNCTION
3 CONSTANT JS-STRING
4 CONSTANT JS-BOOLEAN
5 CONSTANT JS-NULL
6 CONSTANT JS-OBJECT
7 CONSTANT JS-ARRAY
8 CONSTANT JS-BIGINT
9 CONSTANT JS-SYMBOL

\ Property binding flags supplement the initialized and read-only bits.
16 CONSTANT _JS-ACCESSOR
32 CONSTANT _JS-NONCONFIG
64 CONSTANT _JS-NONENUM

\ A reclaimed slot and a node on the marking worklist have separate links.
\ A through F are traced. DATA holds bits, flags or a count.
: _JS-GRAY-LINK  ( node -- addr )  CELL+ ;
: _JS-MARKED     ( node -- addr )  2 CELLS + ;
: _JS-KIND       ( node -- addr )  3 CELLS + ;
: _JS-A          ( node -- addr )  4 CELLS + ;
: _JS-B          ( node -- addr )  5 CELLS + ;
: _JS-C          ( node -- addr )  6 CELLS + ;
: _JS-DATA       ( node -- addr )  7 CELLS + ;
: _JS-D          ( node -- addr )  8 CELLS + ;
: _JS-E          ( node -- addr )  9 CELLS + ;
: _JS-F          ( node -- addr )  10 CELLS + ;
: _JS-AUX        ( node -- addr )  11 CELLS + ;
12 CELLS CONSTANT _JS-HEADER

\ A context owns its heap, global environment, last result and scratch.
\ Compilation and execution each use an explicit work stack.
: _JS-GLOBAL     ( ctx -- addr )  CELL+ ;
: _JS-RESULT     ( ctx -- addr )  2 CELLS + ;
: _JS-GRAY       ( ctx -- addr )  3 CELLS + ;
: _JS-CURSOR     ( ctx -- addr )  4 CELLS + ;
: _JS-END        ( ctx -- addr )  5 CELLS + ;
: _JS-TOKEN      ( ctx -- addr )  6 CELLS + ;
: _JS-PROGRAM    ( ctx -- addr )  7 CELLS + ;
: _JS-TAIL       ( ctx -- addr )  8 CELLS + ;
: _JS-DECLS      ( ctx -- addr )  9 CELLS + ;
: _JS-TASKS      ( ctx -- addr )  10 CELLS + ;
: _JS-STACK      ( ctx -- addr )  11 CELLS + ;
: _JS-ENV        ( ctx -- addr )  12 CELLS + ;
: _JS-PC         ( ctx -- addr )  13 CELLS + ;
: _JS-FRAME      ( ctx -- addr )  14 CELLS + ;
: _JS-GOBJECT    ( ctx -- addr )  15 CELLS + ;
: _JS-EXCEPTION  ( ctx -- addr )  16 CELLS + ;
: JS-ERROR-PHASE ( ctx -- phase )  17 CELLS + @ ;
: _JS-PHASE      ( ctx -- addr )  17 CELLS + ;
: _JS-SCOPE      ( ctx -- addr )  18 CELLS + ;
: _JS-OWNER      ( ctx -- addr )  19 CELLS + ;
: _JS-BREAK-TARGET ( ctx -- addr )  20 CELLS + ;
: _JS-STRICT     ( ctx -- addr )  21 CELLS + ;
: _JS-LVALUE     ( ctx -- addr )  22 CELLS + ;
: _JS-HANDLERS   ( ctx -- addr )  23 CELLS + ;
: _JS-FREE-LINKS ( ctx -- addr )  24 CELLS + ;
: _JS-SCRATCH    ( ctx -- addr )  25 CELLS + ;
: _JS-ERRORS     ( ctx -- addr )  26 CELLS + ;
: _JS-ACTIVE     ( ctx -- addr )  27 CELLS + ;
: _JS-CTORS      ( ctx -- addr )  28 CELLS + ;
: _JS-CTOR-SLOT  ( tag ctx -- addr )  _JS-CTORS SWAP CELLS + ;
: _JS-WELL-KNOWN ( ctx -- addr )  _JS-CTORS JS-SYMBOL 1+ CELLS + ;
: _JS-FPROTO     ( ctx -- addr )  _JS-WELL-KNOWN CELL+ ;
: _JS-DCTOR      ( ctx -- addr )  _JS-FPROTO CELL+ ;
: _JS-BUCKETS    ( ctx -- addr )  _JS-DCTOR CELL+ ;
32 CONSTANT _JS-BUCKET-COUNT
: _JS-HAS-ACCESSORS ( ctx -- addr )  _JS-BUCKETS _JS-BUCKET-COUNT CELLS + ;
: _JS-NAMES      ( ctx -- addr )  _JS-HAS-ACCESSORS CELL+ ;
: _JS-WS         ( ctx -- ws )  _JS-NAMES _JS-BUCKET-COUNT CELLS + ;
0 _JS-WS NWS-SIZE + 63 + NDEC-WS-BYTES + CONSTANT _JS-CTX-SIZE

220 CONSTANT _JS-ENVIRONMENT
221 CONSTANT _JS-BINDING
222 CONSTANT _JS-LINK
223 CONSTANT _JS-REFERENCE
224 CONSTANT _JS-CODE

\ The context obtains storage from KDOS in pages. Slots of the same size
\ share a page, so a collection can return an empty page in one operation.
: _JS-PAGE-SPACE  ( minimum preferred -- base bytes )
    OVER MAX DUP ALLOCATE IF 2DROP DUP ALLOCATE IF JS-E-MEMORY THROW THEN
    ELSE ROT DROP THEN SWAP ;
: _JS-P-END   ( page -- addr )  2 CELLS + ;
: _JS-P-SIZE  ( page -- addr )  3 CELLS + ;
: _JS-P-FREE  ( page -- addr )  4 CELLS + ;
: _JS-P-LIVE  ( page -- addr )  5 CELLS + ;
: _JS-P-NEXT  ( page -- addr )  6 CELLS + ;
7 CELLS CONSTANT _JS-P-HEADER

\ Bucket chains contain pages with free slots. Slot sizes that hash to the
\ same bucket share its list. The collector still visits every allocated page.
: _JS-SIZE-BUCKET  ( size ctx -- addr )
    _JS-BUCKETS SWAP 5 RSHIFT _JS-BUCKET-COUNT 1- AND CELLS + ;
: _JS-INDEX-PAGE  ( page ctx -- )
    OVER _JS-P-SIZE @ SWAP _JS-SIZE-BUCKET
    2DUP @ SWAP _JS-P-NEXT ! ! ;
: _JS-P-ROOM?  ( page -- flag )
    DUP _JS-P-FREE @ IF DROP TRUE EXIT THEN
    DUP CELL+ @ OVER _JS-P-SIZE @ + SWAP _JS-P-END @ U> 0= ;

: _JS-GROW-PAGE  ( size preferred ctx -- page )
    >R OVER _JS-P-HEADER + SWAP _JS-PAGE-SPACE OVER + OVER _JS-P-END !
    TUCK _JS-P-SIZE ! DUP _JS-P-HEADER + OVER CELL+ !
    0 OVER _JS-P-FREE ! R@ @ OVER ! DUP R@ ! DUP R> _JS-INDEX-PAGE ;
: _JS-PAGE-FOR  ( size ctx -- page )
    >R 4096 OVER R@ _JS-SIZE-BUCKET BEGIN DUP @ ?DUP WHILE
        DUP _JS-P-ROOM? IF
            DUP _JS-P-SIZE @ 4 PICK = IF NIP NIP NIP R> DROP EXIT THEN NIP _JS-P-NEXT
        ELSE DUP _JS-P-SIZE @ 4 PICK = IF DUP _JS-P-END @ OVER - 2* 65536 MIN
            3 ROLL MAX -ROT THEN _JS-P-NEXT @ OVER ! THEN
    REPEAT DROP R> _JS-GROW-PAGE ;
: _JS-ALLOC  ( extra kind ctx -- node )
    >R SWAP DUP 0x7FFFFFFFFFFFF000 _JS-HEADER - U> IF JS-E-MEMORY THROW THEN
    _JS-HEADER + 31 + -32 AND R> _JS-PAGE-FOR DUP _JS-P-FREE @ ?DUP IF
        TUCK @ SWAP _JS-P-FREE ! ELSE DUP CELL+ @ SWAP DUP _JS-P-SIZE @ SWAP CELL+ +! THEN
    DUP _JS-HEADER 0 FILL TUCK _JS-KIND ! ;

: _JS-NODE  ( kind ctx -- node )  0 -ROT _JS-ALLOC ;

\ Tokens, continuations and VM stack entries expire together at the end of
\ JS-EVAL. A page holds a link, a next-slot pointer and its end address.
\ When a whole page will not fit, request room for one slot.
: _JS-SCRATCH-PAGE  ( ctx -- page )
    >R _JS-HEADER 3 CELLS + R@ _JS-SCRATCH @ ?DUP IF DUP _JS-P-END @ SWAP - 2* 65536 MIN
        ELSE 4096 THEN _JS-PAGE-SPACE OVER + OVER _JS-P-END !
    DUP 3 CELLS + OVER CELL+ !
    R@ _JS-SCRATCH @ OVER ! DUP R> _JS-SCRATCH ! ;
: _JS-TEMP  ( kind ctx -- node )
    DUP _JS-SCRATCH @ ?DUP IF
        DUP CELL+ @ _JS-HEADER + OVER 2 CELLS + @ U> IF DROP _JS-SCRATCH-PAGE ELSE NIP THEN
    ELSE _JS-SCRATCH-PAGE THEN
    DUP CELL+ @ SWAP CELL+ _JS-HEADER SWAP +!
    DUP _JS-HEADER 0 FILL TUCK _JS-KIND ! ;
: _JS-RELEASE-SCRATCH  ( ctx -- )
    _JS-SCRATCH DUP @ 0 ROT ! BEGIN DUP WHILE DUP @ SWAP FREE REPEAT DROP ;

\ A value is one cell. A heap value is its node's address, which lies below
\ 2^49. A Number holds its binary64 bits plus 2^49, with every NaN in the
\ canonical quiet form, so each number cell is at least 2^49 and no number
\ wraps below it. undefined is zero. null and the Booleans are immediates
\ below 256 whose bits 5 to 7 give the tag and whose bit 3 is the truth.
\ An immediate's two low bits are clear, as a node address's are.
0x0002000000000000 CONSTANT _JS-NUM-BIAS
0x7FF8000000000000 CONSTANT _JS-QNAN
0x7FF0000000000000 CONSTANT _JS-INFINITY
128 CONSTANT _JS-V-FALSE
136 CONSTANT _JS-V-TRUE
160 CONSTANT _JS-V-NULL
: _JS-BOX  ( bits -- number )
    DUP 0x7FFFFFFFFFFFFFFF AND 0x7FF0000000000000 U> IF DROP _JS-QNAN THEN
    _JS-NUM-BIAS + ;
: _JS-UNBOX  ( number -- bits )  _JS-NUM-BIAS - ;
: _JS-NUM  ( bits ctx -- number )  DROP _JS-BOX ;
: _JS-TAG  ( value -- tag )
    DUP 256 U< IF 5 RSHIFT EXIT THEN
    DUP _JS-NUM-BIAS U< IF _JS-KIND @ EXIT THEN DROP JS-NUMBER ;

: _JS-TEXT  ( name -- addr len )  DUP _JS-HEADER + SWAP _JS-DATA @ ;
: _JS-NAME=  ( name1 name2 -- flag )
    2DUP = IF 2DROP TRUE EXIT THEN
    2DUP _JS-KIND @ JS-SYMBOL = SWAP _JS-KIND @ JS-SYMBOL = OR IF 2DROP FALSE EXIT THEN
    2DUP _JS-DATA @ SWAP _JS-DATA @ <> IF 2DROP FALSE EXIT THEN
    >R _JS-TEXT R> _JS-TEXT COMPARE 0= ;

: _JS-STRING-SPACE  ( bytes ctx -- str )
    OVER JS-STRING ROT _JS-ALLOC TUCK _JS-DATA ! ;

\ Identifiers and property keys use the same UTF-16 units as string values.
: _JS-COPY-NAME  ( ascii len ctx -- str )
    OVER 2* SWAP _JS-STRING-SPACE >R R@ _JS-HEADER + SWAP
    0 ?DO OVER I + C@ OVER I 2* + W! LOOP 2DROP R> ;

: _JS-SPELLS?  ( str ascii len -- flag )
    2 PICK _JS-TAG JS-STRING <> IF 2DROP DROP FALSE EXIT THEN
    2 PICK _JS-DATA @ OVER 2* <> IF 2DROP DROP FALSE EXIT THEN
    ROT _JS-HEADER + -ROT 0 ?DO
        OVER I 2* + W@ OVER I + C@ <> IF 2DROP FALSE UNLOOP EXIT THEN
    LOOP 2DROP TRUE ;

\ Bindings link to the next binding in A, their name in B and value in C.
\ DATA bit 0 means immutable, bit 1 initialized and bit 2 a read-only
\ data property, whose writes a non-strict Script ignores.
: _JS-FIND  ( name first -- binding|0 )
    BEGIN DUP WHILE
        2DUP _JS-B @ _JS-NAME= IF NIP EXIT THEN _JS-A @
    REPEAT NIP ;

: _JS-LOOKUP  ( name env -- binding|0 )
    BEGIN DUP WHILE
        2DUP _JS-B @ _JS-FIND ?DUP IF >R 2DROP R> EXIT THEN _JS-A @
    REPEAT NIP ;

: _JS-PREPEND  ( node head-addr -- )
    2DUP @ SWAP _JS-A ! ! ;

\ Parser continuations and operand stack entries have disjoint lifetimes.
\ Reuse their links until this evaluation finishes.
: _JS-WORK-LINK  ( ctx -- link )
    DUP _JS-FREE-LINKS @ ?DUP IF DUP _JS-A @ ROT _JS-FREE-LINKS !
    ELSE _JS-LINK SWAP _JS-TEMP THEN ;
: _JS-RECYCLE  ( link ctx -- )  _JS-FREE-LINKS _JS-PREPEND ;

: _JS-ADD-BINDING  ( name flags head-addr ctx -- binding )
    _JS-BINDING SWAP _JS-NODE >R
    R@ SWAP _JS-PREPEND  R@ _JS-DATA !  R@ _JS-B !  R> ;

\ Immediates and numbers own no storage. Strings and BigInts hold no values.
: _JS-MARK  ( value ctx -- )
    OVER 256 U< IF 2DROP EXIT THEN
    OVER _JS-NUM-BIAS U< 0= IF 2DROP EXIT THEN
    OVER _JS-MARKED @ IF 2DROP EXIT THEN
    OVER _JS-MARKED TRUE SWAP !
    OVER _JS-KIND @ DUP JS-STRING = SWAP JS-BIGINT = OR IF 2DROP EXIT THEN
    _JS-GRAY
    2DUP @ SWAP _JS-GRAY-LINK ! ! ;

: _JS-SWEEP-PAGE  ( page -- live )
    >R 0 R@ _JS-P-LIVE ! 0 R@ _JS-P-FREE ! R@ _JS-P-HEADER +
    BEGIN DUP R@ CELL+ @ U< WHILE
        DUP _JS-MARKED @ IF 0 OVER _JS-MARKED ! 1 R@ _JS-P-LIVE +! ELSE
            0 OVER _JS-KIND ! R@ _JS-P-FREE @ OVER ! DUP R@ _JS-P-FREE ! THEN
        R@ _JS-P-SIZE @ +
    REPEAT DROP R> _JS-P-LIVE @ ;

: _JS-COLLECT  ( ctx -- )
    >R R@ _JS-GLOBAL @ R@ _JS-MARK  R@ _JS-RESULT @ R@ _JS-MARK
    R@ _JS-GOBJECT @ R@ _JS-MARK  R@ _JS-EXCEPTION @ R@ _JS-MARK
    R@ _JS-ERRORS @ R@ _JS-MARK
    R@ DUP _JS-BUCKETS OVER _JS-CTORS ?DO I @ OVER _JS-MARK 1 CELLS +LOOP DROP
    BEGIN R@ _JS-GRAY @ ?DUP WHILE
        DUP _JS-GRAY-LINK @ R@ _JS-GRAY !
        DUP _JS-A @ R@ _JS-MARK  DUP _JS-B @ R@ _JS-MARK  DUP _JS-C @ R@ _JS-MARK
        DUP _JS-D @ R@ _JS-MARK  DUP _JS-E @ R@ _JS-MARK  _JS-F @ R@ _JS-MARK
    REPEAT
    R@ _JS-BUCKETS _JS-BUCKET-COUNT CELLS 0 FILL
    R@ BEGIN DUP @ ?DUP WHILE
        DUP _JS-SWEEP-PAGE IF NIP DUP _JS-P-ROOM? IF DUP R@ _JS-INDEX-PAGE THEN
        ELSE DUP @ 2 PICK ! FREE THEN
    REPEAT DROP R> DROP ;

: JS-CLOSE  ( ctx -- )
    DUP _JS-RELEASE-SCRATCH DUP @ BEGIN DUP WHILE DUP @ SWAP FREE REPEAT DROP FREE ;
