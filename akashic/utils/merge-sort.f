\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ merge-sort.f - a stable merge sort of cells in an order the caller gives
\ =====================================================================
\ MSORT sorts N cells at BASE with N more cells of SCRATCH the caller
\ owns.  The order is a token of effect ( a b -- before? ), true when A
\ may come before B.  Equal cells keep their places: a later cell goes
\ first only when the order says the earlier may not come before it.  The
\ sort runs bottom up, merging runs of one cell, then two, then four, so
\ it takes N log N comparisons, no recursion, and no memory of its own
\ beyond module scratch.  Calls are serialized, and an order must not
\ sort.
\ =====================================================================

PROVIDED akashic-merge-sort

( kind: msort-order xt( a: cell b: cell -- before: flag ) )

VARIABLE _MSORT-ORDER ( holds: msort-order )
VARIABLE _MSORT-N
VARIABLE _MSORT-HOME
VARIABLE _MSORT-W
VARIABLE _MSORT-L
VARIABLE _MSORT-M
VARIABLE _MSORT-H
VARIABLE _MSORT-I
VARIABLE _MSORT-K
VARIABLE _MSORT-SRC
VARIABLE _MSORT-DST

: _MSORT-AT  ( index array -- cell ) SWAP CELLS + @ ;

\ Merge SRC[L,M) and SRC[M,H) into DST[L,H).
: _MSORT-MERGE  ( src dst -- )
    _MSORT-DST ! _MSORT-SRC !
    _MSORT-L @ _MSORT-I ! _MSORT-M @ _MSORT-K ! _MSORT-L @
    BEGIN DUP _MSORT-H @ < WHILE
        _MSORT-I @ _MSORT-M @ < IF
            _MSORT-K @ _MSORT-H @ < IF
                _MSORT-I @ _MSORT-SRC @ _MSORT-AT
                _MSORT-K @ _MSORT-SRC @ _MSORT-AT
                _MSORT-ORDER @ EXECUTE 0=
            ELSE 0 THEN
        ELSE -1 THEN
        IF
            _MSORT-K @ _MSORT-SRC @ _MSORT-AT 1 _MSORT-K +!
        ELSE
            _MSORT-I @ _MSORT-SRC @ _MSORT-AT 1 _MSORT-I +!
        THEN
        OVER CELLS _MSORT-DST @ + !
        1+
    REPEAT DROP ;

\ Sort N cells at BASE, using N cells at SCRATCH, so that each may come
\ before the next in ORDER.
: MSORT  ( base: addr scratch: addr n: u order: msort-order -- )
    _MSORT-ORDER ! _MSORT-N ! OVER _MSORT-HOME !
    1 _MSORT-W !
    BEGIN _MSORT-W @ _MSORT-N @ < WHILE
        0 _MSORT-L !
        BEGIN _MSORT-L @ _MSORT-N @ < WHILE
            _MSORT-L @ _MSORT-W @ + _MSORT-N @ MIN _MSORT-M !
            _MSORT-M @ _MSORT-W @ + _MSORT-N @ MIN _MSORT-H !
            2DUP _MSORT-MERGE
            _MSORT-W @ 2* _MSORT-L +!
        REPEAT
        SWAP
        _MSORT-W @ 2* _MSORT-W !
    REPEAT
    \ The last pass's output is first now: it goes home if it is not.
    DROP DUP _MSORT-HOME @ = IF DROP EXIT THEN
    _MSORT-HOME @ _MSORT-N @ CELLS MOVE ;
