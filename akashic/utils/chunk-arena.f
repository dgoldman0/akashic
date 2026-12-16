\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  chunk-arena.f - A bump allocator over chunks taken from the heap
\ =====================================================================
\  An arena is a caller-owned descriptor of CARENA-SIZE bytes.  ALLOT
\  hands out 8-byte-aligned spans that never move, carved from chunks
\  the arena takes from ALLOCATE as it needs them: chunks of the size the
\  caller chose, or one sized to a span larger than that.  Every chunk
\  counts toward the bytes the arena holds, which stay within the budget
\  the caller set; past it ALLOT answers CARENA-S-CAPACITY, and when the
\  heap refuses a chunk, CARENA-S-NOMEM.  Chunks of one size are freed
\  and taken again whole, which suits an extended memory whose freed
\  blocks do not merge.  FREE wipes and gives back every chunk; the
\  arena is then empty and can be used again.
\
\  Each chunk starts with two cells: the next chunk and its own size.
\  Arenas are caller-serialized; the module has no global state.
\ =====================================================================

PROVIDED akashic-chunk-arena

0 CONSTANT CARENA-S-OK
1 CONSTANT CARENA-S-CAPACITY
2 CONSTANT CARENA-S-NOMEM

 0 CONSTANT _CAR-HEAD      \ newest chunk, or 0
 8 CONSTANT _CAR-NEXT-A    \ next free byte in the newest chunk
16 CONSTANT _CAR-END       \ end of the newest chunk
24 CONSTANT _CAR-HELD      \ bytes the arena's chunks hold
32 CONSTANT _CAR-BUDGET    \ bytes the arena may hold
40 CONSTANT _CAR-CHUNK     \ the size of an ordinary chunk
48 CONSTANT CARENA-SIZE

16 CONSTANT _CAR-CHUNK-HEADER

: CARENA.HEAD    ( arena -- a ) _CAR-HEAD + ;
: CARENA.NEXT-A  ( arena -- a ) _CAR-NEXT-A + ;
: CARENA.END     ( arena -- a ) _CAR-END + ;
: CARENA.HELD    ( arena -- a ) _CAR-HELD + ;
: CARENA.BUDGET  ( arena -- a ) _CAR-BUDGET + ;
: CARENA.CHUNK   ( arena -- a ) _CAR-CHUNK + ;

: CARENA-HELD@    ( arena -- bytes ) CARENA.HELD @ ;
: CARENA-BUDGET@  ( arena -- bytes ) CARENA.BUDGET @ ;

\ A span field: two cells naming bytes an arena holds, their address and
\ then their length.
16 CONSTANT CARENA-SPAN-SIZE

: CARENA-SPAN@  ( field -- a u ) DUP @ SWAP 8 + @ ;
: CARENA-SPAN!  ( a u field -- ) TUCK 8 + ! ! ;

\ The heap's free bytes, from which callers set budgets: extended
\ memory's when the machine has it, else the bank-0 heap's.
: CARENA-HEAP-FREE  ( -- bytes )
    XMEM? IF XMEM-FREE ELSE HEAP-FREE-BYTES THEN ;

\ A chunk size for arenas that are freed and taken again: chunks of one
\ size refill the holes freed chunks leave whole, in an extended memory
\ whose freed blocks do not merge.
16384 CONSTANT CARENA-CHUNK

\ An empty arena that may hold BUDGET bytes in chunks of CHUNK-U bytes.
: CARENA-INIT  ( budget chunk-u arena -- )
    DUP CARENA-SIZE 0 FILL
    SWAP 7 + -8 AND _CAR-CHUNK-HEADER 2* MAX OVER CARENA.CHUNK !
    CARENA.BUDGET ! ;

: _CARENA-ALIGN  ( u -- u' ) 7 + -8 AND ;

\ Take a new chunk with room for U bytes.
: _CARENA-GROW  ( u arena -- status )
    >R
    _CAR-CHUNK-HEADER + R@ CARENA.CHUNK @ MAX
    DUP R@ CARENA.HELD @ + R@ CARENA.BUDGET @ > IF
        DROP R> DROP CARENA-S-CAPACITY EXIT
    THEN
    DUP ALLOCATE IF 2DROP R> DROP CARENA-S-NOMEM EXIT THEN
    ( size chunk )
    R@ CARENA.HEAD @ OVER !  2DUP 8 + !
    DUP R@ CARENA.HEAD !
    DUP _CAR-CHUNK-HEADER + R@ CARENA.NEXT-A !
    OVER + R@ CARENA.END !
    R> CARENA.HELD +!
    CARENA-S-OK ;

\ U bytes, 8-byte aligned and zeroed, that stay where they are until FREE.
: CARENA-ALLOT  ( u arena -- a status )
    OVER 0< IF 2DROP 0 CARENA-S-CAPACITY EXIT THEN
    SWAP _CARENA-ALIGN SWAP
    2DUP CARENA.NEXT-A @ + OVER CARENA.END @ >
    OVER CARENA.HEAD @ 0= OR IF
        2DUP _CARENA-GROW ?DUP IF >R 2DROP 0 R> EXIT THEN
    THEN
    DUP CARENA.NEXT-A @ >R
    OVER SWAP CARENA.NEXT-A +!
    R@ SWAP 0 FILL R> CARENA-S-OK ;

\ Give back the bytes past A+USED of a span of ALLOT-U bytes at A, when
\ it is the last span ALLOT handed out; any other span stays as it is.
: CARENA-TRIM  ( a allot-u used arena -- )
    >R ROT ROT                            ( used a allot-u )
    _CARENA-ALIGN OVER + R@ CARENA.NEXT-A @ <> IF
        2DROP R> DROP EXIT
    THEN
    SWAP _CARENA-ALIGN +                  ( new-next )
    DUP R@ CARENA.NEXT-A @ OVER - 0 FILL
    R> CARENA.NEXT-A ! ;

\ Wipe and give back every chunk; the arena keeps its budget and chunk
\ size, and holds nothing.
: CARENA-FREE  ( arena -- )
    DUP CARENA.HEAD @
    BEGIN ?DUP WHILE
        DUP @ >R  DUP DUP 8 + @ 0 FILL  FREE  R>
    REPEAT
    0 OVER CARENA.HEAD ! 0 OVER CARENA.NEXT-A !
    0 OVER CARENA.END ! 0 SWAP CARENA.HELD ! ;
