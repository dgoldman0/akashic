\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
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
\ The compiler's registers run from CURSOR to TASKS and from SCOPE to
\ LVALUE; nested eval saves and restores both blocks.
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
: _JS-ENV        ( ctx -- addr )  11 CELLS + ;
: _JS-PC         ( ctx -- addr )  12 CELLS + ;
: _JS-GOBJECT    ( ctx -- addr )  13 CELLS + ;
: _JS-EXCEPTION  ( ctx -- addr )  14 CELLS + ;
: JS-ERROR-PHASE ( ctx -- phase )  15 CELLS + @ ;
: _JS-PHASE      ( ctx -- addr )  15 CELLS + ;
: _JS-SCOPE      ( ctx -- addr )  16 CELLS + ;
: _JS-OWNER      ( ctx -- addr )  17 CELLS + ;
: _JS-BREAK-TARGET ( ctx -- addr )  18 CELLS + ;
: _JS-STRICT     ( ctx -- addr )  19 CELLS + ;
: _JS-LVALUE     ( ctx -- addr )  20 CELLS + ;
: _JS-FREE-LINKS ( ctx -- addr )  21 CELLS + ;
: _JS-SCRATCH    ( ctx -- addr )  22 CELLS + ;
: _JS-ACTIVE     ( ctx -- addr )  23 CELLS + ;
\ The operand stack, call frames and try handlers are arrays, each recorded
\ as its cursor, base and end.
: _JS-STACK      ( ctx -- array )  24 CELLS + ;
: _JS-FRAMES     ( ctx -- array )  27 CELLS + ;
: _JS-HANDLERS   ( ctx -- array )  30 CELLS + ;
: _JS-ALLOCATED  ( ctx -- addr )  33 CELLS + ;
: _JS-BUDGET     ( ctx -- addr )  34 CELLS + ;
: _JS-CALLING    ( ctx -- addr )  35 CELLS + ;
: _JS-EXHAUSTED  ( ctx -- addr )  36 CELLS + ;
\ Each field below adds one constant offset, computed from the field before
\ it when the module loads.
: _JS-CTORS      ( ctx -- addr )  37 CELLS + ;
: _JS-CTOR-SLOT  ( tag ctx -- addr )  _JS-CTORS SWAP CELLS + ;
: _JS-FPROTO     ( ctx -- addr )  [ 0 _JS-CTORS JS-SYMBOL 1+ CELLS + ] LITERAL + ;
: _JS-DCTOR      ( ctx -- addr )  [ 0 _JS-FPROTO CELL+ ] LITERAL + ;
: _JS-BUCKETS    ( ctx -- addr )  [ 0 _JS-DCTOR CELL+ ] LITERAL + ;
17 CONSTANT _JS-BUCKET-COUNT
\ The compiler's name table: its slots, probe mask and entry count.
: _JS-NAMES      ( ctx -- addr )  [ 0 _JS-BUCKETS _JS-BUCKET-COUNT CELLS + ] LITERAL + ;
\ Compiler registers for one expression or statement: the last unary
\ operator, && or || and ?? compiled, and labels awaiting their statement.
: _JS-UNARY-END  ( ctx -- addr )  [ 0 _JS-NAMES 3 CELLS + ] LITERAL + ;
: _JS-LOGIC-END  ( ctx -- addr )  [ 0 _JS-UNARY-END CELL+ ] LITERAL + ;
: _JS-COALESCE-END ( ctx -- addr )  [ 0 _JS-LOGIC-END CELL+ ] LITERAL + ;
: _JS-PENDING-LABELS ( ctx -- addr )  [ 0 _JS-COALESCE-END CELL+ ] LITERAL + ;
: _JS-NO-IN      ( ctx -- addr )  [ 0 _JS-PENDING-LABELS CELL+ ] LITERAL + ;
: _JS-TRY-DEPTH  ( ctx -- addr )  [ 0 _JS-NO-IN CELL+ ] LITERAL + ;
\ The bytes the context holds from KDOS and the budget its embedder set.
: _JS-HELD       ( ctx -- addr )  [ 0 _JS-TRY-DEPTH CELL+ ] LITERAL + ;
: _JS-LIMIT      ( ctx -- addr )  [ 0 _JS-HELD CELL+ ] LITERAL + ;
\ While the context runs a program, the return-stack pointer of the
\ evaluation that runs it; zero otherwise, and while a compilation runs.
: _JS-STACK-ROOTS ( ctx -- addr )  [ 0 _JS-LIMIT CELL+ ] LITERAL + ;
\ Set while the compiler reads library source, the only code that may call
\ an engine intrinsic with @Name(...).
: _JS-LIBRARY    ( ctx -- addr )  [ 0 _JS-STACK-ROOTS CELL+ ] LITERAL + ;
: _JS-LEX-SUBST  ( ctx -- addr )  [ 0 _JS-LIBRARY CELL+ ] LITERAL + ;
: _JS-WS         ( ctx -- ws )  [ 0 _JS-LEX-SUBST CELL+ ] LITERAL + ;
0 _JS-WS NWS-SIZE + 63 + NDEC-WS-BYTES + CONSTANT _JS-CTX-SIZE
\ Realm slots follow the context record: one cell each for an intrinsic
\ object, well-known symbol or library function that a context makes once
\ and keeps. Modules declare their slots as they load; the collector marks
\ every slot.
VARIABLE _JS-SLOT-COUNT  0 _JS-SLOT-COUNT !
: _JS-SLOT:  ( "name" -- )  _JS-SLOT-COUNT @ CONSTANT 1 _JS-SLOT-COUNT +! ;
: _JS-REALM-SLOT  ( index ctx -- addr )  _JS-CTX-SIZE + SWAP CELLS + ;
: _JS-CTX-ALL  ( -- bytes )  _JS-CTX-SIZE _JS-SLOT-COUNT @ CELLS + ;
\ An object's flags live in AUX: it refuses new properties, and an array's
\ length is read-only.
1 CONSTANT _JS-NOEXT
2 CONSTANT _JS-LEN-FIXED
\ Objects made as an arguments object or an error carry a mark for their tag.
4 CONSTANT _JS-ARGS-OBJECT
8 CONSTANT _JS-ERROR-OBJECT
\ A built-in function's length and name stay virtual, read from its record,
\ until a change makes them real properties.
16 CONSTANT _JS-META-OWN
\ An Array or String iterator carries a mark for its internal slots.
32 CONSTANT _JS-ARRAY-ITER
64 CONSTANT _JS-STRING-ITER
\ A built-in object whose methods a context makes on first touch keeps the
\ table of their records, as a number, in B until it makes them.
128 CONSTANT _JS-UNMADE

\ Storage comes from KDOS in blocks whose sizes are powers of two from
\ 4 KiB, so a freed page serves the next page and a larger block splits
\ into whole pages.
\ Requesting a block's size less 16 bytes fills it, since ALLOCATE adds a
\ size prefix and rounds to 16 bytes.
4096 CONSTANT _JS-PAGE-BYTES
: _JS-POW2-BLOCK  ( bytes -- block )
    _JS-PAGE-BYTES BEGIN 2DUP U> WHILE 2* REPEAT NIP ;
\ Every block counts against the context's budget while the context holds
\ it. A block the budget or KDOS cannot give is zero.
: _JS-ROOM-FOR?  ( bytes ctx -- flag )  DUP _JS-HELD @ ROT + SWAP _JS-LIMIT @ U> 0= ;
: _JS-TRY-TAKE  ( block ctx -- addr|0 )
    2DUP _JS-ROOM-FOR? 0= IF 2DROP 0 EXIT THEN
    OVER 16 - ALLOCATE IF DROP 2DROP 0 EXIT THEN -ROT _JS-HELD +! ;
: _JS-GIVE  ( addr block ctx -- )  SWAP NEGATE SWAP _JS-HELD +! FREE ;

\ Saved depths are offsets from an array's base, because growth moves it.
\ Growth doubles the block or takes what is needed, whichever is larger.
\ An array that cannot grow reports exhausted stack space, which the
\ interpreter raises as a RangeError.
10 CONSTANT _JS-E-EXHAUSTED
: _JS-ARRAY-BLOCK  ( array -- block )  DUP 2 CELLS + @ SWAP CELL+ @ - 16 + ;
: _JS-GROWN-BLOCK  ( need array -- block )
    DUP @ OVER CELL+ @ - ROT + 16 + SWAP _JS-ARRAY-BLOCK 2* MAX _JS-POW2-BLOCK ;
: _JS-DEPTH  ( array -- offset )  DUP @ SWAP CELL+ @ - ;
: _JS-DEPTH!  ( offset array -- )  DUP CELL+ @ ROT + SWAP ! ;
: _JS-RELEASE-ARRAY  ( array ctx -- )
    OVER CELL+ @ IF OVER CELL+ @ 2 PICK _JS-ARRAY-BLOCK ROT _JS-GIVE ELSE DROP THEN 3 CELLS 0 FILL ;
\ Between evaluations an array keeps a block of one page and returns a
\ larger one it grew, so a context holds no stack it no longer uses, and
\ the next evaluation grows it from a page again.  KDOS joins the returned
\ block with the free blocks beside it, or gives it back to its tail, so
\ growing again takes the same memory.
\ A frame record holds seven cells and a try handler five; engine.f gives
\ their fields.
7 CELLS CONSTANT _JS-FRAME-BYTES
5 CELLS CONSTANT _JS-HANDLER-BYTES
: _JS-RESET-ARRAY  ( array ctx -- )
    OVER 2 CELLS + @ 2 PICK CELL+ @ - _JS-PAGE-BYTES 16 - U> IF _JS-RELEASE-ARRAY EXIT THEN
    DROP DUP CELL+ @ SWAP ! ;

220 CONSTANT _JS-ENVIRONMENT
221 CONSTANT _JS-BINDING
222 CONSTANT _JS-LINK
224 CONSTANT _JS-CODE

\ A page holds slots of one class. Its header links it among the context's
\ pages, then holds its next unused slot, end, slot size, free slots, live
\ count, the next page of its class with room, and its class.
: _JS-P-END   ( page -- addr )  2 CELLS + ;
: _JS-P-SIZE  ( page -- addr )  3 CELLS + ;
: _JS-P-FREE  ( page -- addr )  4 CELLS + ;
: _JS-P-LIVE  ( page -- addr )  5 CELLS + ;
: _JS-P-NEXT  ( page -- addr )  6 CELLS + ;
: _JS-P-CLASS ( page -- addr )  7 CELLS + ;
8 CELLS CONSTANT _JS-P-HEADER

\ A node's size rounds up to a slot class: 32-byte steps to 256 bytes, then
\ four classes per doubling. Classes below _JS-BUCKET-COUNT share 4 KiB
\ pages; a larger node gets a block of its own.
: _JS-SLOT  ( bytes -- slot class )
    DUP 257 U< IF 31 + -32 AND DUP 5 RSHIFT EXIT THEN
    9 SWAP 512 BEGIN 2DUP U> WHILE 2* ROT 4 + -ROT REPEAT
    3 RSHIFT TUCK 1- + OVER NEGATE AND TUCK SWAP / 5 - ROT + ;

\ A class's bucket lists its pages with free slots. The collector still
\ visits every page.
: _JS-INDEX-PAGE  ( page ctx -- )
    OVER _JS-P-CLASS @ CELLS SWAP _JS-BUCKETS + 2DUP @ SWAP _JS-P-NEXT ! ! ;
: _JS-P-ROOM?  ( page -- flag )
    DUP _JS-P-FREE @ IF DROP TRUE EXIT THEN
    DUP CELL+ @ OVER _JS-P-SIZE @ + SWAP _JS-P-END @ U> 0= ;
: _JS-PAGE-BLOCK  ( page -- block )  DUP _JS-P-END @ SWAP - 16 + ;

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

\ Immediates and numbers own no storage, and a reference's kind bits are not
\ part of its node address. Strings and BigInts hold no values.
: _JS-MARK  ( value ctx -- )
    OVER 256 U< IF 2DROP EXIT THEN
    OVER _JS-NUM-BIAS U< 0= IF 2DROP EXIT THEN
    SWAP -4 AND SWAP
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

: _JS-MARK-SPAN  ( from to ctx -- )
    >R BEGIN 2DUP U< WHILE OVER @ R@ _JS-MARK SWAP CELL+ SWAP REPEAT 2DROP R> DROP ;
\ A frame's pc, environment, target and callee are values or nodes. A
\ handler's catch target and environment are nodes.
: _JS-MARK-ACTIVATIONS  ( ctx -- )
    >R R@ _JS-FRAMES CELL+ @ BEGIN DUP R@ _JS-FRAMES @ U< WHILE
        DUP @ R@ _JS-MARK  DUP CELL+ @ R@ _JS-MARK
        DUP 4 CELLS + @ R@ _JS-MARK  DUP 6 CELLS + @ R@ _JS-MARK
        _JS-FRAME-BYTES + REPEAT DROP
    R@ _JS-HANDLERS CELL+ @ BEGIN DUP R@ _JS-HANDLERS @ U< WHILE
        DUP @ R@ _JS-MARK  DUP CELL+ @ R@ _JS-MARK
        _JS-HANDLER-BYTES + REPEAT DROP R> DROP ;

\ A collection outside the safe points takes as roots, besides, every node
\ that a cell on the data or return stack points into. The node a cell
\ points into is a slot below its page's next unused one, which holds a
\ node while its kind is set: the sweep clears the kind of every slot it
\ frees.
: _JS-SLOT-AT  ( addr page -- node|0 )
    DUP _JS-P-HEADER + ROT OVER - ROT _JS-P-SIZE @ OVER SWAP MOD - +
    DUP _JS-KIND @ 0= IF DROP 0 THEN ;
: _JS-HEAP-NODE  ( addr ctx -- node|0 )
    @ BEGIN DUP WHILE
        2DUP DUP _JS-P-HEADER + SWAP CELL+ @ WITHIN IF _JS-SLOT-AT EXIT THEN
        @ REPEAT NIP ;
\ The lowest page and the end of the highest bound the cells worth a search.
: _JS-HEAP-SPAN  ( ctx -- low high )
    >R 0x7FFFFFFFFFFFFFFF 0 R> @ BEGIN ?DUP WHILE
        ROT OVER MIN -ROT DUP _JS-P-END @ ROT MAX SWAP @ REPEAT ;
: _JS-MARK-CELLS  ( low high from to ctx -- low high )
    >R BEGIN 2DUP U< WHILE
        OVER @ 4 PICK 4 PICK WITHIN IF OVER @ R@ _JS-HEAP-NODE ?DUP IF R@ _JS-MARK THEN THEN
        SWAP CELL+ SWAP REPEAT 2DROP R> DROP ;
\ The data stack is searched whole, with a cell or two past its base, so
\ the span holds every item whichever cell SP@ names; the return stack as
\ far as the evaluation running the program.
: _JS-MARK-STACKS  ( ctx -- )
    >R R@ _JS-HEAP-SPAN SP@ DEPTH 2 + CELLS OVER + R@ _JS-MARK-CELLS
    RP@ R@ _JS-STACK-ROOTS @ CELL+ R@ _JS-MARK-CELLS 2DROP R> DROP ;

\ The roots are the realm, the result and pending exception, the running
\ program and its pc, environment, operand cells, frames and handlers.
\ Between collections a context may allocate as many bytes as were live
\ after the last one, and at least _JS-MIN-BUDGET.
262144 CONSTANT _JS-MIN-BUDGET
: _JS-THRESHOLD!  ( live ctx -- )  SWAP _JS-MIN-BUDGET MAX SWAP _JS-BUDGET ! ;
: _JS-COLLECT  ( ctx -- )
    >R R@ _JS-GLOBAL @ R@ _JS-MARK  R@ _JS-RESULT @ R@ _JS-MARK
    R@ _JS-GOBJECT @ R@ _JS-MARK  R@ _JS-EXCEPTION @ R@ _JS-MARK
    R@ _JS-PROGRAM @ R@ _JS-MARK
    R@ _JS-DECLS @ R@ _JS-MARK  R@ _JS-PC @ R@ _JS-MARK  R@ _JS-ENV @ R@ _JS-MARK
    R@ DUP _JS-BUCKETS OVER _JS-CTORS ?DO I @ OVER _JS-MARK 1 CELLS +LOOP DROP
    R@ DUP _JS-CTX-SIZE + _JS-SLOT-COUNT @ CELLS OVER + SWAP ?DO I @ OVER _JS-MARK 1 CELLS +LOOP DROP
    R@ _JS-STACK CELL+ @ R@ _JS-STACK @ R@ _JS-MARK-SPAN  R@ _JS-MARK-ACTIVATIONS
    BEGIN R@ _JS-GRAY @ ?DUP WHILE
        DUP _JS-GRAY-LINK @ R@ _JS-GRAY !
        DUP _JS-A @ ?DUP IF R@ _JS-MARK THEN  DUP _JS-B @ ?DUP IF R@ _JS-MARK THEN
        DUP _JS-C @ ?DUP IF R@ _JS-MARK THEN  DUP _JS-D @ ?DUP IF R@ _JS-MARK THEN
        DUP _JS-E @ ?DUP IF R@ _JS-MARK THEN  _JS-F @ ?DUP IF R@ _JS-MARK THEN
    REPEAT
    R@ _JS-BUCKETS _JS-BUCKET-COUNT CELLS 0 FILL
    0 R@ BEGIN DUP @ ?DUP WHILE
        DUP _JS-SWEEP-PAGE ?DUP IF OVER _JS-P-SIZE @ * 3 ROLL + -ROT
            NIP DUP _JS-P-ROOM? OVER _JS-P-CLASS @ _JS-BUCKET-COUNT < AND
            IF DUP R@ _JS-INDEX-PAGE THEN
        ELSE DUP @ 2 PICK ! DUP _JS-PAGE-BLOCK R@ _JS-GIVE THEN
    REPEAT DROP
    0 R@ _JS-ALLOCATED ! R> _JS-THRESHOLD! ;
\ Past the threshold the interpreter collects between instructions, after a
\ jump or a call, when every value it holds lies in a root.
: _JS-SAFEPOINT  ( ctx -- )
    DUP _JS-ALLOCATED @ OVER _JS-BUDGET @ U< IF DROP EXIT THEN _JS-COLLECT ;

\ When the budget or KDOS cannot give a block, a running program collects
\ once, with the stacks as roots besides, and asks again; a block still not
\ to be had is refused. A compilation does not collect so, since its
\ temporaries are no roots: one that runs out starts again instead.
: _JS-RESCUE  ( ctx -- flag )
    DUP _JS-STACK-ROOTS @ 0= IF DROP FALSE EXIT THEN
    DUP _JS-MARK-STACKS _JS-COLLECT TRUE ;
: _JS-GET-BLOCK  ( block ctx -- addr|0 )
    2DUP _JS-TRY-TAKE ?DUP IF NIP NIP EXIT THEN
    DUP _JS-RESCUE IF _JS-TRY-TAKE ELSE 2DROP 0 THEN ;
: _JS-TAKE  ( block ctx -- addr )  _JS-GET-BLOCK DUP 0= IF JS-E-MEMORY THROW THEN ;

: _JS-GROW  ( need array ctx -- )
    >R TUCK _JS-GROWN-BLOCK DUP R@ _JS-GET-BLOCK ?DUP 0= IF 2DROP R> DROP _JS-E-EXHAUSTED THROW THEN
    2 PICK DUP @ OVER CELL+ @ - SWAP
    DUP CELL+ @ 3 PICK 3 PICK CMOVE
    DUP CELL+ @ IF DUP CELL+ @ OVER _JS-ARRAY-BLOCK R@ _JS-GIVE THEN DROP
    ROT 2 PICK + 16 - 3 PICK 2 CELLS + ! OVER + 2 PICK ! SWAP CELL+ ! R> DROP ;
: _JS-ROOM  ( bytes array ctx -- addr )
    >R 2DUP @ + OVER 2 CELLS + @ U> IF 2DUP R@ _JS-GROW THEN
    DUP @ -ROT +! R> DROP ;

: _JS-GROW-PAGE  ( slot class block ctx -- page|0 )
    >R DUP R@ _JS-TRY-TAKE ?DUP 0= IF 2DROP DROP R> DROP 0 EXIT THEN
    TUCK + 16 - OVER _JS-P-END !
    TUCK _JS-P-CLASS ! TUCK _JS-P-SIZE ! DUP _JS-P-HEADER + OVER CELL+ !
    0 OVER _JS-P-FREE ! R@ @ OVER ! DUP R> ! ;
\ A new page for a slot of the class: a page of a bucket's class holds its
\ slots and joins the bucket; a larger slot has a block to itself.
: _JS-NEW-PAGE  ( slot class ctx -- page|0 )
    >R DUP _JS-BUCKET-COUNT < IF
        _JS-PAGE-BYTES R@ _JS-GROW-PAGE DUP IF DUP R@ _JS-INDEX-PAGE THEN R> DROP EXIT THEN
    OVER _JS-P-HEADER + 16 + _JS-POW2-BLOCK ROT DROP
    DUP _JS-P-HEADER - 16 - -ROT R> _JS-GROW-PAGE ;
\ With no new page to be had, a running program rescues once. The collection
\ lists in a bucket only pages with room, so the first page of the class's
\ bucket serves; failing that, a new page after all.
: _JS-RESCUE-PAGE  ( slot class ctx -- page )
    >R 2DUP R@ _JS-NEW-PAGE ?DUP IF NIP NIP R> DROP EXIT THEN
    R@ _JS-RESCUE 0= IF 2DROP R> DROP JS-E-MEMORY THROW THEN
    DUP _JS-BUCKET-COUNT < IF DUP CELLS R@ _JS-BUCKETS + @ ?DUP IF NIP NIP R> DROP EXIT THEN THEN
    R> _JS-NEW-PAGE DUP 0= IF JS-E-MEMORY THROW THEN ;
\ A page with room for a slot of the class: the first its bucket lists,
\ which drops each full page it passes, or else a new one.
: _JS-PAGE-FOR  ( slot class ctx -- page )
    >R DUP _JS-BUCKET-COUNT < IF
        DUP CELLS R@ _JS-BUCKETS + BEGIN DUP @ ?DUP WHILE
            DUP _JS-P-ROOM? IF NIP NIP NIP R> DROP EXIT THEN
            _JS-P-NEXT @ OVER ! REPEAT DROP
    THEN R> _JS-RESCUE-PAGE ;
: _JS-ALLOC  ( extra kind ctx -- node )
    >R SWAP DUP 0x7FFFFFFFFFFFF000 _JS-HEADER - U> IF JS-E-MEMORY THROW THEN
    _JS-HEADER + _JS-SLOT OVER R@ _JS-ALLOCATED +! R> _JS-PAGE-FOR
    DUP _JS-P-FREE @ ?DUP IF
        TUCK @ SWAP _JS-P-FREE ! ELSE DUP CELL+ @ SWAP DUP _JS-P-SIZE @ SWAP CELL+ +! THEN
    DUP _JS-HEADER 0 FILL TUCK _JS-KIND ! ;

: _JS-NODE  ( kind ctx -- node )  0 -ROT _JS-ALLOC ;

\ Compiler temporaries live in scratch pages, which return to KDOS when
\ their compilation ends. A page holds a link, a next-slot pointer and its
\ end address.
: _JS-SCRATCH-PAGE  ( ctx -- page )
    >R _JS-PAGE-BYTES DUP R@ _JS-TAKE TUCK + 16 - OVER _JS-P-END !
    DUP 3 CELLS + OVER CELL+ !  R@ _JS-SCRATCH @ OVER ! DUP R> _JS-SCRATCH ! ;
: _JS-TEMP  ( kind ctx -- node )
    DUP _JS-SCRATCH @ ?DUP IF
        DUP CELL+ @ _JS-HEADER + OVER 2 CELLS + @ U> IF DROP _JS-SCRATCH-PAGE ELSE NIP THEN
    ELSE _JS-SCRATCH-PAGE THEN
    DUP CELL+ @ SWAP CELL+ _JS-HEADER SWAP +!
    DUP _JS-HEADER 0 FILL TUCK _JS-KIND ! ;
: _JS-RELEASE-SCRATCH  ( ctx -- )
    >R R@ _JS-SCRATCH DUP @ 0 ROT ! BEGIN DUP WHILE
        DUP @ SWAP DUP _JS-PAGE-BLOCK R@ _JS-GIVE REPEAT DROP R> DROP ;
\ The compiler's name table is a block of two-cell slots.
: _JS-NAMES-BLOCK  ( capacity -- block )  2* CELLS 16 + _JS-POW2-BLOCK ;
: _JS-RELEASE-TABLE  ( table capacity ctx -- )
    2 PICK IF >R _JS-NAMES-BLOCK R> _JS-GIVE ELSE 2DROP DROP THEN ;
: _JS-RELEASE-NAMES  ( ctx -- )
    >R R@ _JS-NAMES @ R@ _JS-NAMES CELL+ @ 1+ R@ _JS-RELEASE-TABLE R> _JS-NAMES 3 CELLS 0 FILL ;

: _JS-TEXT  ( name -- addr len )  DUP _JS-HEADER + SWAP _JS-DATA @ ;

\ Names hash with 64-bit FNV-1a over their UTF-16 code units; an ASCII
\ spelling hashes alike over its bytes. A string caches its hash in AUX
\ with the top bit set, and a Symbol hashes its identity. Tables probe from
\ the hash's low bits: for short names its bits above 32 take few values.
0xCBF29CE484222325 CONSTANT _JS-FNV-BASIS
0x100000001B3 CONSTANT _JS-FNV-PRIME
: _JS-FNV-ASCII  ( addr len -- hash )
    _JS-FNV-BASIS -ROT OVER + SWAP ?DO I C@ XOR _JS-FNV-PRIME * LOOP
    0x8000000000000000 OR ;
: _JS-FNV-UNITS  ( addr bytes -- hash )
    _JS-FNV-BASIS -ROT OVER + SWAP ?DO I W@ XOR _JS-FNV-PRIME * 2 +LOOP
    0x8000000000000000 OR ;
: _JS-HASH  ( key -- hash )
    DUP _JS-KIND @ JS-STRING <> IF 0x9E3779B97F4A7C15 * EXIT THEN
    DUP _JS-AUX @ ?DUP IF NIP EXIT THEN
    DUP _JS-TEXT _JS-FNV-UNITS TUCK SWAP _JS-AUX ! ;
: _JS-NAME=  ( name1 name2 -- flag )
    2DUP = IF 2DROP TRUE EXIT THEN
    2DUP _JS-KIND @ JS-SYMBOL = SWAP _JS-KIND @ JS-SYMBOL = OR IF 2DROP FALSE EXIT THEN
    2DUP _JS-DATA @ SWAP _JS-DATA @ <> IF 2DROP FALSE EXIT THEN
    2DUP _JS-AUX @ SWAP _JS-AUX @ 2DUP AND IF <> IF 2DROP FALSE EXIT THEN ELSE 2DROP THEN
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
\ A binding list's head is its first binding or, once the list grows past
\ eight entries, an index node. The index keeps the list in A, the number
\ of names entered in DATA and its probe mask in AUX; the probe table of
\ binding addresses follows its header.
225 CONSTANT _JS-TABLE
: _JS-INDEXED?  ( head -- flag )  DUP IF _JS-KIND @ _JS-TABLE = THEN ;
: _JS-FIRST  ( head -- binding|0 )  DUP _JS-INDEXED? IF _JS-A @ THEN ;
: _JS-PROBE  ( name index -- slot )
    >R DUP _JS-HASH
    BEGIN R@ _JS-AUX @ AND DUP CELLS R@ _JS-HEADER + + DUP @ ?DUP WHILE
        _JS-B @ 3 PICK _JS-NAME= IF NIP NIP R> DROP EXIT THEN
        DROP 1+ REPEAT NIP NIP R> DROP ;
: _JS-FIND  ( name head -- binding|0 )
    DUP _JS-INDEXED? IF _JS-PROBE @ EXIT THEN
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

\ Object properties and environment bindings keep an index once their
\ list passes eight entries. A newer binding of a name shadows an older one
\ in the list, and so in the index; the table doubles at three-quarters
\ full.
: _JS-LONG?  ( first -- flag )
    9 0 DO DUP 0= IF DROP FALSE UNLOOP EXIT THEN _JS-A @ LOOP DROP TRUE ;
: _JS-INDEX-FILL  ( index -- )
    DUP _JS-A @ BEGIN DUP WHILE
        2DUP _JS-B @ SWAP _JS-PROBE DUP @ IF DROP ELSE OVER SWAP ! 1 2 PICK _JS-DATA +! THEN
        _JS-A @ REPEAT 2DROP ;
: _JS-NEW-INDEX  ( first capacity ctx -- index )
    >R DUP CELLS _JS-TABLE R> _JS-ALLOC 2DUP _JS-HEADER + SWAP CELLS 0 FILL
    TUCK SWAP 1- SWAP _JS-AUX ! TUCK _JS-A ! DUP _JS-INDEX-FILL ;
: _JS-INDEX-ADD  ( binding index ctx -- index' )
    >R OVER _JS-B @ OVER _JS-PROBE DUP @ 0= IF 1 2 PICK _JS-DATA +! THEN ROT SWAP !
    DUP _JS-DATA @ 4 * OVER _JS-AUX @ 1+ 3 * U< IF R> DROP EXIT THEN
    DUP _JS-A @ SWAP _JS-AUX @ 1+ 2* R> _JS-NEW-INDEX ;
\ A list that has lost its index, as when an array's length cuts it, can be
\ long when it gains one again; its table starts under three-quarters full.
: _JS-INDEX-CAPACITY  ( first -- capacity )
    0 SWAP BEGIN ?DUP WHILE SWAP 1+ SWAP _JS-A @ REPEAT
    32 BEGIN 2DUP 3 * SWAP 4 * U< WHILE 2* REPEAT NIP ;
: _JS-LINK-ENTRY  ( binding head-addr ctx -- )
    >R DUP @ _JS-INDEXED? IF
        2DUP @ _JS-A _JS-PREPEND TUCK @ R> _JS-INDEX-ADD SWAP ! EXIT THEN
    TUCK _JS-PREPEND DUP @ _JS-LONG? IF DUP @ DUP _JS-INDEX-CAPACITY R> _JS-NEW-INDEX SWAP ! EXIT THEN
    R> 2DROP ;
: _JS-ADD-ENTRY  ( name flags head-addr ctx -- binding )
    DUP >R _JS-BINDING SWAP _JS-NODE >R
    SWAP R@ _JS-DATA ! SWAP R@ _JS-B ! R> SWAP OVER SWAP R> _JS-LINK-ENTRY ;

: JS-CLOSE  ( ctx -- )
    DUP _JS-RELEASE-SCRATCH DUP _JS-RELEASE-NAMES DUP _JS-STACK OVER _JS-RELEASE-ARRAY
    DUP _JS-FRAMES OVER _JS-RELEASE-ARRAY DUP _JS-HANDLERS OVER _JS-RELEASE-ARRAY
    DUP @ BEGIN DUP WHILE DUP @ SWAP FREE REPEAT DROP FREE ;
