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

0 CONSTANT JS-UNDEFINED
1 CONSTANT JS-NUMBER
2 CONSTANT JS-FUNCTION

\ The allocation list and the marking worklist have separate links.
\ A through C are the only traced fields. DATA holds bits or a count.
: _JS-GRAY-LINK  ( node -- addr )  CELL+ ;
: _JS-MARKED     ( node -- addr )  2 CELLS + ;
: _JS-KIND       ( node -- addr )  3 CELLS + ;
: _JS-A          ( node -- addr )  4 CELLS + ;
: _JS-B          ( node -- addr )  5 CELLS + ;
: _JS-C          ( node -- addr )  6 CELLS + ;
: _JS-DATA       ( node -- addr )  7 CELLS + ;
8 CELLS CONSTANT _JS-HEADER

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
: _JS-WS         ( ctx -- ws )  15 CELLS + ;
15 CELLS NWS-SIZE + 63 + NDEC-WS-BYTES + CONSTANT _JS-CTX-SIZE

3 CONSTANT _JS-NAME
4 CONSTANT _JS-ENVIRONMENT
5 CONSTANT _JS-BINDING
6 CONSTANT _JS-LINK

: _JS-ALLOC  ( extra kind ctx -- node )
    >R >R DUP 0x7FFFFFFFFFFFFFF0 _JS-HEADER - U> IF
        JS-E-MEMORY THROW THEN
    _JS-HEADER + ALLOCATE IF JS-E-MEMORY THROW THEN
    DUP _JS-HEADER 0 FILL  R> OVER _JS-KIND !
    R@ @ OVER !  DUP R> ! ;

: _JS-NODE  ( kind ctx -- node )  0 -ROT _JS-ALLOC ;
: _JS-NUM  ( bits ctx -- number )  JS-NUMBER SWAP _JS-NODE TUCK _JS-DATA ! ;
: _JS-TAG  ( value -- tag )  DUP IF _JS-KIND @ ELSE DROP JS-UNDEFINED THEN ;

: _JS-TEXT  ( name -- addr len )  DUP _JS-HEADER + SWAP _JS-DATA @ ;
: _JS-NAME=  ( name1 name2 -- flag )  >R _JS-TEXT R> _JS-TEXT COMPARE 0= ;

: _JS-COPY-NAME  ( addr len ctx -- name )
    OVER _JS-NAME ROT _JS-ALLOC >R
    DUP R@ _JS-DATA !  R@ _JS-HEADER + SWAP CMOVE  R> ;

\ Bindings link to the next binding in A, their name in B and value in C.
\ DATA bit 0 means immutable, bit 1 initialized and bit 2 a read-only
\ property of the global object, whose writes a non-strict Script ignores.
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

: _JS-ADD-BINDING  ( name flags head-addr ctx -- binding )
    _JS-BINDING SWAP _JS-NODE >R
    R@ SWAP _JS-PREPEND  R@ _JS-DATA !  R@ _JS-B !  R> ;

: _JS-MARK  ( node ctx -- )
    OVER 0= IF 2DROP EXIT THEN
    OVER _JS-MARKED @ IF 2DROP EXIT THEN
    OVER _JS-MARKED TRUE SWAP !  _JS-GRAY
    2DUP @ SWAP _JS-GRAY-LINK ! ! ;

: _JS-COLLECT  ( ctx -- )
    >R R@ _JS-GLOBAL @ R@ _JS-MARK  R@ _JS-RESULT @ R@ _JS-MARK
    BEGIN R@ _JS-GRAY @ ?DUP WHILE
        DUP _JS-GRAY-LINK @ R@ _JS-GRAY !
        DUP _JS-A @ R@ _JS-MARK  DUP _JS-B @ R@ _JS-MARK
        _JS-C @ R@ _JS-MARK
    REPEAT
    R> BEGIN DUP @ ?DUP WHILE
        DUP _JS-MARKED @ IF
            FALSE OVER _JS-MARKED ! NIP
        ELSE
            DUP @ 2 PICK ! FREE
        THEN
    REPEAT DROP ;

: JS-CLOSE  ( ctx -- )
    DUP @ BEGIN DUP WHILE DUP @ SWAP FREE REPEAT DROP FREE ;
