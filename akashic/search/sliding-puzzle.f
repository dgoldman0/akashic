\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  sliding-puzzle.f - 8-puzzle (3x3) score-guided search example
\ =====================================================================
\
\  Packs a 3x3 sliding-tile board canonically into 36 bits of one 64-bit
\  state word (nibble p = tile at position p, 0..8, where 0 is blank and
\  tiles 1..8 belong at positions 0..7 in row-major order).
\
\  Goal configuration:
\    1 2 3
\    4 5 6
\    7 8 0   ->  0x087654321
\
\  Extracts a 64-byte signed 8-bit feature tile (per-tile vertical and
\  horizontal Manhattan distances, misplaced flags, and summary totals)
\  and scores candidates through SSEARCH-KERNEL-LINEAR registered via
\  CHIPLET-SCORER-REGISTER.
\
\  Prefix: PUZZLE- (public), _PZ- (internal)

PROVIDED akashic-sliding-puzzle

REQUIRE scored-search.f

HEX
087654321 CONSTANT PUZZLE-GOAL
DECIMAL

\ =====================================================================
\  State packing and board queries
\ =====================================================================

: PUZZLE-CELL@  ( state pos -- tile )
    4 * RSHIFT 0xF AND ;

: PUZZLE-CELL!  ( tile state pos -- state' )
    4 *
    0xF OVER LSHIFT INVERT
    ROT AND
    ROT 0xF AND ROT LSHIFT OR ;

: PUZZLE-SWAP  ( state p1 p2 -- state' )
    2 PICK 2 PICK PUZZLE-CELL@ >R
    2 PICK OVER PUZZLE-CELL@
    \ Stack: ( state p1 p2 t2 )  R: t1
    ROT 3 PICK SWAP PUZZLE-CELL!
    \ Stack: ( state p2 state1 )  R: t1
    ROT DROP R> SWAP ROT PUZZLE-CELL! ;

: PUZZLE-BLANK@  ( state -- pos )
    9 0 ?DO
        DUP I PUZZLE-CELL@ 0= IF DROP I UNLOOP EXIT THEN
    LOOP
    DROP -1 ;

: PUZZLE-FROM-BYTES  ( addr -- state )
    0 9 0 ?DO
        OVER I + C@ 0xF AND I 4 * LSHIFT OR
    LOOP
    NIP ;

: _PZ-TILE-DIST  ( tile pos -- dr dc )
    SWAP 1-
    \ Stack: ( pos goal-pos )
    OVER 3 / OVER 3 / - ABS >R
    SWAP 3 MOD SWAP 3 MOD - ABS
    R> SWAP ;

: PUZZLE-MANHATTAN  ( state -- dist )
    0 9 0 ?DO
        OVER I PUZZLE-CELL@ ?DUP IF
            I _PZ-TILE-DIST + +
        THEN
    LOOP
    NIP ;

: PUZZLE-VALID-MOVE?  ( s1 s2 -- flag )
    OVER PUZZLE-BLANK@ DUP 0< IF DROP 2DROP FALSE EXIT THEN
    OVER PUZZLE-BLANK@ DUP 0< IF 2DROP 2DROP FALSE EXIT THEN
    \ Stack: ( s1 s2 b1 b2 )
    2DUP = IF 2DROP 2DROP FALSE EXIT THEN
    \ Must be orthogonally adjacent: |r1-r2| + |c1-c2| = 1
    OVER 3 / OVER 3 / - ABS
    2 PICK 3 MOD 2 PICK 3 MOD - ABS +
    1 <> IF 2DROP 2DROP FALSE EXIT THEN
    \ Swapping b1 and b2 in s1 must equal s2.
    >R >R OVER R> R> PUZZLE-SWAP = NIP ;

\ =====================================================================
\  Search callbacks (expand, features, goal?, cost, key)
\ =====================================================================

VARIABLE _PZE-ST
VARIABLE _PZE-BUF
VARIABLE _PZE-MAX
VARIABLE _PZE-CNT
VARIABLE _PZE-B

: _PZ-TRY-MOVE  ( nb -- )
    _PZE-CNT @ _PZE-MAX @ >= IF DROP EXIT THEN
    _PZE-ST @ _PZE-B @ ROT PUZZLE-SWAP
    _PZE-BUF @ _PZE-CNT @ 8 * + !
    1 _PZE-CNT +! ;

: PUZZLE-EXPAND  ( state child-buf max-children ctx -- n-children )
    DROP _PZE-MAX ! _PZE-BUF ! _PZE-ST !
    0 _PZE-CNT !
    _PZE-ST @ PUZZLE-BLANK@ DUP 0< IF DROP -1 EXIT THEN
    _PZE-B !
    \ Fixed deterministic move order: UP, DOWN, LEFT, RIGHT
    _PZE-B @ 3 / 0> IF _PZE-B @ 3 - _PZ-TRY-MOVE THEN
    _PZE-B @ 3 / 2 < IF _PZE-B @ 3 + _PZ-TRY-MOVE THEN
    _PZE-B @ 3 MOD 0> IF _PZE-B @ 1- _PZ-TRY-MOVE THEN
    _PZE-B @ 3 MOD 2 < IF _PZE-B @ 1+ _PZ-TRY-MOVE THEN
    _PZE-CNT @ ;

VARIABLE _PZF-ST
VARIABLE _PZF-ROW
VARIABLE _PZF-MANH
VARIABLE _PZF-MISP
VARIABLE _PZF-TI

: PUZZLE-FEATURES  ( state row-addr ctx -- )
    DROP _PZF-ROW ! _PZF-ST !
    _PZF-ROW @ 64 0 FILL
    0 _PZF-MANH !
    0 _PZF-MISP !
    9 0 ?DO
        _PZF-ST @ I PUZZLE-CELL@ ?DUP IF
            DUP 1- _PZF-TI !
            I _PZ-TILE-DIST
            \ Stack: ( dr dc )
            2DUP + _PZF-MANH +!
            DUP _PZF-ROW @ 8 + _PZF-TI @ + C!
            OVER _PZF-ROW @ _PZF-TI @ + C!
            + 0> IF
                1 _PZF-ROW @ 16 + _PZF-TI @ + C!
                1 _PZF-MISP +!
            THEN
        THEN
    LOOP
    _PZF-MANH @ _PZF-ROW @ 24 + C!
    _PZF-MISP @ _PZF-ROW @ 25 + C! ;

: PUZZLE-GOAL?  ( state ctx -- flag )
    DROP PUZZLE-GOAL = ;

: PUZZLE-COST  ( parent child ctx -- cost )
    DROP 2DROP 1 ;

: PUZZLE-KEY  ( state ctx -- key )
    DROP 0 OR ;

\ =====================================================================
\  Hand-set negative Manhattan weights & convenience solvers
\ =====================================================================

: PUZZLE-INIT-WEIGHTS  ( weights-addr -- )
    DUP 64 0 FILL
    16 0 ?DO
        0xFF OVER I + C!
    LOOP
    DROP ;

: PUZZLE-PROBLEM-INIT  ( prob -- )
    DUP SSEARCH-PROBLEM-INIT
    ['] PUZZLE-EXPAND   OVER SSEARCH-PROBLEM.EXPAND!
    ['] PUZZLE-FEATURES OVER SSEARCH-PROBLEM.FEATURES!
    ['] PUZZLE-GOAL?    OVER SSEARCH-PROBLEM.GOAL!
    ['] PUZZLE-COST     OVER SSEARCH-PROBLEM.COST!
    ['] PUZZLE-KEY      SWAP SSEARCH-PROBLEM.KEY! ;

CREATE _PZ-W-RAW    128 ALLOT
CREATE _PZ-LIN-RAW  SSEARCH-LINEAR-SIZE  8 + ALLOT
CREATE _PZ-SCR-RAW  SSEARCH-SCORER-SIZE  8 + ALLOT
CREATE _PZ-PROB-RAW SSEARCH-PROBLEM-SIZE 8 + ALLOT
CREATE _PZ-BUD-RAW  SSEARCH-BUDGET-SIZE  8 + ALLOT

: _PZ-ALIGN8  ( addr -- addr' )   7 + 7 INVERT AND ;
: _PZ-LIN     ( -- addr )         _PZ-LIN-RAW  _PZ-ALIGN8 ;
: _PZ-SCR     ( -- addr )         _PZ-SCR-RAW  _PZ-ALIGN8 ;
: _PZ-PROB    ( -- addr )         _PZ-PROB-RAW _PZ-ALIGN8 ;
: _PZ-BUD     ( -- addr )         _PZ-BUD-RAW  _PZ-ALIGN8 ;

901 CONSTANT _PZ-OWNER-ID
  1 CONSTANT _PZ-OWNER-GEN

: _PZ-SETUP-SCORER  ( -- kid status )
    _PZ-W-RAW _SS-ALIGN64 DUP PUZZLE-INIT-WEIGHTS
    1 0 SSEARCH-MODE-S8 _PZ-LIN SSEARCH-LINEAR-INIT
    ?DUP IF 0 SWAP EXIT THEN
    ['] SSEARCH-KERNEL-LINEAR _PZ-LIN
    _PZ-LIN SSEARCH-LINEAR-FLAGS
    _PZ-OWNER-ID _PZ-OWNER-GEN
    CHIPLET-SCORER-REGISTER
    ?DUP IF 2DROP 0 SSEARCH-S-FAILED EXIT THEN
    DUP _PZ-LIN SSEARCH-LINEAR-FLAGS _PZ-SCR SSEARCH-SCORER-FROM-KID
    ?DUP IF
        SWAP _PZ-OWNER-ID _PZ-OWNER-GEN CHIPLET-SCORER-UNREGISTER DROP
        0 SWAP EXIT
    THEN
    SSEARCH-S-OK ;

: PUZZLE-SOLVE-BEST-FIRST  ( start-state max-exp batch-size ws result -- status )
    >R >R
    \ Stack: ( start max-exp batch )  R: result ws
    0 1 ROT _PZ-BUD SSEARCH-BUDGET-INIT
    _PZ-PROB PUZZLE-PROBLEM-INIT
    _PZ-SETUP-SCORER ?DUP IF
        NIP NIP R> DROP R> DROP EXIT
    THEN
    \ Stack: ( start kid )  R: result ws
    SWAP _PZ-PROB _PZ-SCR _PZ-BUD R> R> SSEARCH-BEST-FIRST
    SWAP _PZ-OWNER-ID _PZ-OWNER-GEN CHIPLET-SCORER-UNREGISTER DROP ;

: PUZZLE-SOLVE-BEAM  ( start-state width max-depth max-exp ws result -- status )
    >R >R
    \ Stack: ( start width max-depth max-exp )  R: result ws
    SWAP ROT 1 _PZ-BUD SSEARCH-BUDGET-INIT
    _PZ-PROB PUZZLE-PROBLEM-INIT
    _PZ-SETUP-SCORER ?DUP IF
        NIP NIP R> DROP R> DROP EXIT
    THEN
    SWAP _PZ-PROB _PZ-SCR _PZ-BUD R> R> SSEARCH-BEAM
    SWAP _PZ-OWNER-ID _PZ-OWNER-GEN CHIPLET-SCORER-UNREGISTER DROP ;
