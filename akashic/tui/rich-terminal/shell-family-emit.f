\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ shell-family-emit.f -- emit one admitted immutable family batch
\ =====================================================================
\ Caller preflights this same frozen batch and begins a complete START.
\ This helper does not begin, seal, cancel, publish or reorder the candidate.
\ Any non-OK result requires cancelling the entire caller-owned capture.
PROVIDED akashic-tui-rte-shell-family-emit
REQUIRE family-batch.f
REQUIRE frame-shadow.f
REQUIRE ../check-mode.f

CREATE _RTE-FEM-OWNED-START
VARIABLE _RTE-FEM-OWNED-LIMIT 0 _RTE-FEM-OWNED-LIMIT !
VARIABLE _RTE-FEM-BATCH VARIABLE _RTE-FEM-SHELL VARIABLE _RTE-FEM-BASE
VARIABLE _RTE-FEM-CATALOG VARIABLE _RTE-FEM-REGION VARIABLE _RTE-FEM-ENTRY
VARIABLE _RTE-FEM-KIND VARIABLE _RTE-FEM-PLAN VARIABLE _RTE-FEM-ITEM
VARIABLE _RTE-FEM-STRIDE VARIABLE _RTE-FEM-REF VARIABLE _RTE-FEM-BYTES
VARIABLE _RTE-FEM-COUNT VARIABLE _RTE-FEM-TEXT-U
CREATE _RTE-FEM-RUN-MEM RTE-GLYPH-RUN-SIZE 7 + ALLOT
: _RTE-FEM-RUN ( -- run ) _RTE-FEM-RUN-MEM 7 + -8 AND ;

: RTE-FAMILY-EMIT-STORAGE-DISJOINT? ( a u -- flag )
    2DUP RTE-FAMILY-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    _RTE-FEM-OWNED-START _RTE-FEM-OWNED-LIMIT @ _RTE-FEM-OWNED-START -
        MSPAN-OVERLAP? 0= ;
: _RTE-FEM-EXTERNAL? ( a u shell -- flag )
    >R
    2DUP RTE-FAMILY-EMIT-STORAGE-DISJOINT? 0= IF 2DROP R> DROP 0 EXIT THEN
    DUP 0= IF 2DROP R> DROP -1 EXIT THEN
    2DUP R@ RTE-SHELL-FACADE-SIZE MSPAN-OVERLAP? IF 2DROP R> DROP 0 EXIT THEN
    R> _RTE-SH.BASE @ RTE-STORAGE-DISJOINT? ;
\ The storage-disjoint queries for one range of a batch emitted to SHELL.
: _RTE-FEM-STORAGE? ( a u shell -- flag )
    >R 2DUP RTE-FAMILY-EMIT-STORAGE-DISJOINT? 0= IF 2DROP R> DROP 0 EXIT THEN
    R> _RTE-SH.BASE @ RTE-STORAGE-DISJOINT? ;
: _RTE-FEM-AUTHORITY? ( batch shell -- flag )
    DUP RTE-SHELL-FACADE-SIZE RTE-FAMILY-EMIT-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    DUP RTE-SHELL-VALID? 0= IF 2DROP 0 EXIT THEN
    DUP _RTE-SH.BASE @ RTE-FACADE-SIZE RTE-FAMILY-EMIT-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    OVER RTE-FAMILY-BATCH-SIZE 2 PICK _RTE-FEM-EXTERNAL? 0= IF 2DROP 0 EXIT THEN
    OVER RTE-FAMILY-BATCH-FIXED? 0= IF 2DROP 0 EXIT THEN
    _RTE-FEM-OWNED-START _RTE-FEM-OWNED-LIMIT @ _RTE-FEM-OWNED-START -
        2 PICK _RTE-SH.BASE @ RTE-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    \ As in family admission: the storage-disjoint queries run once over the
    \ enclosure of the spans, and per span only when it is refused.
    OVER _RTE-FAMILY-ENCLOSURE OVER -1 = IF 2DROP -1 ELSE
        OVER - 2 PICK _RTE-FEM-STORAGE?
    THEN
    2 PICK RTE-FAMILY-BATCH-SPAN-COUNT 0 ?DO
        I 3 PICK RTE-FAMILY-BATCH-SPAN@
        2DUP _RTE-CONTROL-TEXT-SPAN? 0= IF 2DROP 2DROP DROP 0 UNLOOP EXIT THEN
        DUP IF
            2DUP 5 PICK RTE-SHELL-FACADE-SIZE MSPAN-OVERLAP? IF
                2DROP 2DROP DROP 0 UNLOOP EXIT
            THEN
            2 PICK IF 2DROP ELSE
                3 PICK _RTE-FEM-STORAGE? 0= IF 2DROP DROP 0 UNLOOP EXIT THEN
            THEN
        ELSE 2DROP THEN
    LOOP 2DROP DROP -1 ;

\ Define the catalog row at _RTE-FEM-REGION.
: _RTE-FEM-REGION-DEFINE ( -- status )
    _RTE-FEM-CATALOG @ _RTE-RC.OWNER @
    _RTE-FEM-CATALOG @ _RTE-RC.GENERATION @
    _RTE-FEM-REGION @ _RTE-IR.ID @
    _RTE-FEM-REGION @ _RTE-IR.X @ _RTE-FEM-REGION @ _RTE-IR.Y @
    _RTE-FEM-REGION @ _RTE-IR.COLS @ _RTE-FEM-REGION @ _RTE-IR.ROWS @
    _RTE-FEM-REGION @ _RTE-IR.CLIP-X @ _RTE-FEM-REGION @ _RTE-IR.CLIP-Y @
    _RTE-FEM-REGION @ _RTE-IR.CLIP-COLS @ _RTE-FEM-REGION @ _RTE-IR.CLIP-ROWS @
    _RTE-FEM-REGION @ _RTE-IR.Z @ _RTE-FEM-REGION @ _RTE-IR.FLAGS @
    _RTE-FEM-BASE @ RTE-REGION-DEFINE ;
: _RTE-FEM-REGIONS ( -- status )
    _RTE-FEM-CATALOG @ _RTE-RC.REGIONS-A @ _RTE-FEM-REGION !
    _RTE-FEM-CATALOG @ _RTE-RC.REGIONS-U @ RTE-INSTRUMENT-REGION-SIZE / 0 ?DO
        _RTE-FEM-REGION-DEFINE DUP RTE-S-OK <> IF UNLOOP EXIT THEN DROP
        RTE-INSTRUMENT-REGION-SIZE _RTE-FEM-REGION +!
    LOOP RTE-S-OK ;
: _RTE-FEM-RUN! ( -- )
    _RTE-FEM-RUN RTE-GLYPH-RUN-SIZE 0 FILL
    _RTE-FEM-CATALOG @ _RTE-RC.OWNER @ _RTE-FEM-RUN _RTE-GLYPH-RUN.OWNER !
    _RTE-FEM-CATALOG @ _RTE-RC.GENERATION @ _RTE-FEM-RUN _RTE-GLYPH-RUN.GENERATION !
    _RTE-FEM-ITEM @ _RTE-LPI.OBJECT @ _RTE-FEM-RUN _RTE-GLYPH-RUN.OBJECT !
    _RTE-FEM-PLAN @ _RTE-LP.REGION-ID @ _RTE-FEM-RUN _RTE-GLYPH-RUN.REGION !
    _RTE-FEM-ITEM @ 8 + _RTE-FEM-RUN 32 + 96 MOVE
    _RTE-FEM-REF @ 8 + @ DUP _RTE-FEM-TEXT-U !
        _RTE-FEM-RUN _RTE-GLYPH-RUN.TEXT-U !
    _RTE-FEM-TEXT-U @ IF
        _RTE-FEM-BYTES @ _RTE-FEM-REF @ @ +
    ELSE 0 THEN _RTE-FEM-RUN _RTE-GLYPH-RUN.TEXT-A ! ;
: _RTE-FEM-GLYPH ( -- status )
    _RTE-FEM-RUN! _RTE-FEM-RUN _RTE-FEM-BASE @ RTE-GLYPH-RUN-DEFINE ;
: _RTE-FEM-ITEM-EMIT ( -- status )
    _RTE-FEM-KIND @ RTE-FAMILY-GLYPH = IF _RTE-FEM-GLYPH EXIT THEN
    _RTE-FEM-KIND @ RTE-FAMILY-PANE = IF
        _RTE-FEM-ITEM @ _RTE-FEM-SHELL @ RTE-PANE-DEFINE EXIT
    THEN
    _RTE-FEM-ITEM @ _RTE-FEM-BASE @
    _RTE-FEM-KIND @ RTE-FAMILY-CONTROL = IF RTE-CONTROL-DEFINE EXIT THEN
    _RTE-FEM-KIND @ RTE-FAMILY-INSTRUMENT = IF RTE-INSTRUMENT-DEFINE EXIT THEN
    _RTE-FEM-KIND @ RTE-FAMILY-STATIC = IF RTE-STATIC-DEFINE EXIT THEN
    RTE-SERIES-DEFINE ;
: _RTE-FEM-FAMILY ( -- status )
    _RTE-FEM-ENTRY @ _RTE-FE.KIND @ DUP _RTE-FEM-KIND !
        RTE-FAMILY-ITEM-SIZE _RTE-FEM-STRIDE !
    _RTE-FEM-ENTRY @ _RTE-FE.PLAN-A @ _RTE-FEM-PLAN !
    _RTE-FEM-ENTRY @ _RTE-FE.BYTES-A @ _RTE-FEM-BYTES !
    _RTE-FEM-ENTRY @ _RTE-FE.REFS-A @ _RTE-FEM-REF !
    _RTE-FEM-ENTRY @ RTE-FAMILY-ITEMS@
        _RTE-FEM-STRIDE @ / _RTE-FEM-COUNT ! _RTE-FEM-ITEM !
    _RTE-FEM-COUNT @ 0 ?DO
        _RTE-FEM-ITEM-EMIT DUP RTE-S-OK <> IF UNLOOP EXIT THEN DROP
        _RTE-FEM-STRIDE @ _RTE-FEM-ITEM +!
        _RTE-FEM-KIND @ RTE-FAMILY-GLYPH = IF 16 _RTE-FEM-REF +! THEN
    LOOP RTE-S-OK ;
: _RTE-FEM-BODY ( -- status )
    _RTE-FEM-BATCH @ RTE-FAMILY-BATCH-VALID? 0= IF RTE-S-INVALID EXIT THEN
    _RTE-FEM-BATCH @ _RTE-FB.CATALOG-A @ _RTE-FEM-CATALOG !
    _RTE-FEM-REGIONS DUP RTE-S-OK <> IF EXIT THEN DROP
    _RTE-FEM-BATCH @ _RTE-FB.FAMILIES-A @ _RTE-FEM-ENTRY !
    _RTE-FEM-BATCH @ _RTE-FB.FAMILIES-U @ RTE-FAMILY-ENTRY-SIZE / 0 ?DO
        _RTE-FEM-FAMILY DUP RTE-S-OK <> IF UNLOOP EXIT THEN DROP
        RTE-FAMILY-ENTRY-SIZE _RTE-FEM-ENTRY +!
    LOOP RTE-S-OK ;
: _RTE-FEM-FINISH ( status -- status )
    _RTE-FEM-RUN RTE-GLYPH-RUN-SIZE 0 FILL
    0 _RTE-FEM-BATCH ! 0 _RTE-FEM-SHELL ! 0 _RTE-FEM-BASE !
    0 _RTE-FEM-CATALOG ! 0 _RTE-FEM-REGION ! 0 _RTE-FEM-ENTRY !
    0 _RTE-FEM-KIND ! 0 _RTE-FEM-PLAN ! 0 _RTE-FEM-ITEM !
    0 _RTE-FEM-STRIDE ! 0 _RTE-FEM-REF ! 0 _RTE-FEM-BYTES !
    0 _RTE-FEM-COUNT ! 0 _RTE-FEM-TEXT-U ! ;
: RTE-FAMILY-BATCH-EMIT ( admitted-immutable-batch shell -- status )
    2DUP _RTE-FEM-AUTHORITY? 0= IF 2DROP RTE-S-INVALID EXIT THEN
    DUP _RTE-SH.BASE @ _RTE-FEM-BASE ! _RTE-FEM-SHELL ! _RTE-FEM-BATCH !
    ['] _RTE-FEM-BODY CATCH ?DUP IF DROP RTE-S-INVALID THEN
    _RTE-FEM-FINISH ;

\ ---------------------------------------------------------------------
\  Retained DELTA between two batches of the same shape
\ ---------------------------------------------------------------------
\ PENDING is the next frame and ACTIVE the acknowledged one.  The caller has
\ given every pending item the identity of the active item in the same place
\ and has begun a retained DELTA.  Both batches carry the same families in
\ the same order, kind and region, but for leading keyed families of
\ controls, which the caller paired by identity and whose controls may come
\ and go (below).  Their catalogs name the same surface, and a region in
\ both is the same row; a region only on screen is dropped once the
\ controls that went have been, and one only in the pending catalog is
\ defined before any control, as an application's prompt or dialog brings
\ or takes the modal region it lies in.  A changed control,
\ static, pane or glyph run is replaced, and a glyph family may end with new
\ runs, which are defined.  Instruments, series and taskbar controls have no
\ DELTA replacement, so they must be unchanged.  When nothing changed, the
\ first glyph run or pane is replaced with itself so the commit still
\ carries one operation.  Like RTE-FAMILY-BATCH-EMIT, any non-OK result
\ requires cancelling the whole capture.
\
\ A caller whose own comparison already found which items of a family
\ changed can say so, and those items are replaced without comparing any
\ (_RTE-FAMILY-BATCH-DELTA-EMIT-PROVED).  With the shadow check on, such a
\ family is compared as well, and an item whose comparison disagrees with
\ the caller's counts as a difference of the shell-delta stage
\ (frame-shadow.f).

VARIABLE _RTE-FDE-ACTIVE VARIABLE _RTE-FDE-AE VARIABLE _RTE-FDE-AITEM
VARIABLE _RTE-FDE-AREF VARIABLE _RTE-FDE-ABYTES VARIABLE _RTE-FDE-ACOUNT
VARIABLE _RTE-FDE-OPS VARIABLE _RTE-FDE-FENCE-E VARIABLE _RTE-FDE-FENCE-I
VARIABLE _RTE-FDE-FROM VARIABLE _RTE-FDE-SIZE VARIABLE _RTE-FDE-NPTR
CREATE _RTE-FDE-PTRS 24 ALLOT

\ Bytes FROM..TO of two records are equal.
: _RTE-FDE-BYTES= ( a1 a2 from to -- flag )
    OVER - >R TUCK + -ROT + SWAP R> TUCK COMPARE 0= ;
: _RTE-FDE-SPAN= ( a1 u1 a2 u2 -- flag )
    2 PICK OVER <> IF 2DROP 2DROP 0 EXIT THEN
    DUP 0= IF 2DROP 2DROP -1 EXIT THEN COMPARE 0= ;
\ The address/length pairs at OFFSET in two records name equal bytes.
: _RTE-FDE-FIELD-SPAN= ( a1 a2 offset -- flag )
    TUCK + DUP @ SWAP 8 + @ 2>R + DUP @ SWAP 8 + @ 2R> _RTE-FDE-SPAN= ;
: _RTE-FDE-PTR! ( offset index -- ) 8 * _RTE-FDE-PTRS + ! ;
: _RTE-FDE-PTR@ ( index -- offset ) 8 * _RTE-FDE-PTRS + @ ;

\ Record size and the address/length pairs a comparison reads by content.
\ A glyph item's text is compared through its reference instead; its text
\ capacity and reserved cell are not part of the published run.
: _RTE-FDE-LAYOUT ( kind -- )
    0 _RTE-FDE-NPTR !
    DUP RTE-FAMILY-CONTROL = IF DROP
        0 _RTE-CONTROL.LABEL-A 0 _RTE-FDE-PTR!
        0 _RTE-CONTROL.SHORTCUT-A 1 _RTE-FDE-PTR!
        0 _RTE-CONTROL.CONTENT-A 2 _RTE-FDE-PTR!
        3 _RTE-FDE-NPTR ! RTE-CONTROL-SIZE _RTE-FDE-SIZE ! EXIT
    THEN
    DUP RTE-FAMILY-STATIC = IF DROP
        0 _RTE-STATIC.LABEL-A 0 _RTE-FDE-PTR!
        0 _RTE-STATIC.VALUE-A 1 _RTE-FDE-PTR!
        2 _RTE-FDE-NPTR ! RTE-STATIC-SIZE _RTE-FDE-SIZE ! EXIT
    THEN
    DUP RTE-FAMILY-PANE = IF DROP
        0 _RTE-PANE.TITLE-A 0 _RTE-FDE-PTR!
        1 _RTE-FDE-NPTR ! RTE-PANE-SIZE _RTE-FDE-SIZE ! EXIT
    THEN
    DUP RTE-FAMILY-INSTRUMENT = IF DROP
        0 _RTE-INSTRUMENT.UNIT-A 0 _RTE-FDE-PTR!
        1 _RTE-FDE-NPTR ! RTE-INSTRUMENT-SIZE _RTE-FDE-SIZE ! EXIT
    THEN
    DUP RTE-FAMILY-SERIES = IF DROP
        0 _RTE-SERIES.SAMPLES-A 0 _RTE-FDE-PTR!
        1 _RTE-FDE-NPTR ! RTE-SERIES-SIZE _RTE-FDE-SIZE ! EXIT
    THEN
    DROP 0 _RTE-LPI.TEXT-CAPACITY _RTE-FDE-SIZE ! ;

: _RTE-FDE-RECORD= ( pending active -- flag )
    0 _RTE-FDE-FROM !
    _RTE-FDE-NPTR @ 0 ?DO
        2DUP _RTE-FDE-FROM @ I _RTE-FDE-PTR@ _RTE-FDE-BYTES= 0= IF
            2DROP 0 UNLOOP EXIT
        THEN
        2DUP I _RTE-FDE-PTR@ _RTE-FDE-FIELD-SPAN= 0= IF 2DROP 0 UNLOOP EXIT THEN
        I _RTE-FDE-PTR@ 16 + _RTE-FDE-FROM !
    LOOP
    _RTE-FDE-FROM @ _RTE-FDE-SIZE @ _RTE-FDE-BYTES= ;

\ The current pending item equals the active item in the same place.
: _RTE-FDE-SAME? ( -- flag )
    _RTE-FEM-ITEM @ _RTE-FDE-AITEM @ _RTE-FDE-RECORD= 0= IF 0 EXIT THEN
    _RTE-FEM-KIND @ RTE-FAMILY-GLYPH <> IF -1 EXIT THEN
    _RTE-FEM-BYTES @ _RTE-FEM-REF @ @ + _RTE-FEM-REF @ 8 + @
    _RTE-FDE-ABYTES @ _RTE-FDE-AREF @ @ + _RTE-FDE-AREF @ 8 + @
    _RTE-FDE-SPAN= ;

: _RTE-FDE-REPLACE ( -- status )
    _RTE-FEM-KIND @ RTE-FAMILY-GLYPH = IF
        _RTE-FEM-RUN! _RTE-FEM-RUN _RTE-FEM-BASE @ RTE-GLYPH-RUN-REPLACE EXIT
    THEN
    _RTE-FEM-KIND @ RTE-FAMILY-PANE = IF
        _RTE-FEM-ITEM @ _RTE-FEM-SHELL @ RTE-PANE-REPLACE EXIT
    THEN
    _RTE-FEM-KIND @ RTE-FAMILY-STATIC = IF
        _RTE-FEM-ITEM @ _RTE-FEM-BASE @ RTE-STATIC-REPLACE EXIT
    THEN
    _RTE-FEM-KIND @ RTE-FAMILY-CONTROL = IF
        _RTE-FEM-ITEM @ _RTE-CONTROL.KIND @ _RTE-CONTROL-TASKBAR-KIND? IF
            RTE-S-INVALID EXIT
        THEN
        _RTE-FEM-ITEM @ _RTE-FEM-BASE @ RTE-CONTROL-REPLACE EXIT
    THEN
    RTE-S-INVALID ;

\ A family whose changed items the caller found: N cells at LIST-A, each an
\ item's index doubled, with the low bit set for an item to define, in
\ ascending order.  Only a keyed family defines items.  A glyph family,
\ which a DELTA may extend, is never known.  Every kind but a glyph run
\ keeps its identity where a control does, and the shadow check names an
\ item by it.
VARIABLE _RTE-FDE-KNOWN-XT VARIABLE _RTE-FDE-LIST VARIABLE _RTE-FDE-LEFT
VARIABLE _RTE-FDE-NEXT VARIABLE _RTE-FDE-ITEMS VARIABLE _RTE-FDE-KEYED
: _RTE-FDE-JUDGE ( list-a n -- )
    _RTE-FDE-LEFT ! _RTE-FDE-LIST !
    _RTE-FEM-ITEM @ _RTE-FDE-AITEM @
    _RTE-FEM-COUNT @ 0 ?DO
        _RTE-FDE-SAME? 0=
        _RTE-FDE-LEFT @ IF _RTE-FDE-LIST @ @ 2/ I = ELSE 0 THEN
        DUP IF 8 _RTE-FDE-LIST +! -1 _RTE-FDE-LEFT +! THEN
        = _RTE-FEM-ITEM @ _RTE-CONTROL.ID @ FSHD-STAGE-SHELL-DELTA FSHD-HELD
        _RTE-FEM-STRIDE @ DUP _RTE-FEM-ITEM +! _RTE-FDE-AITEM +!
    LOOP
    _RTE-FDE-AITEM ! _RTE-FEM-ITEM ! ;
: _RTE-FDE-KNOWN ( list-a n -- status )
    _RTE-FEM-KIND @ RTE-FAMILY-GLYPH = IF 2DROP RTE-S-INVALID EXIT THEN
    FSHD? _RTE-FDE-KEYED @ 0= AND IF 2DUP _RTE-FDE-JUDGE THEN
    _RTE-FEM-ITEM @ _RTE-FDE-ITEMS ! 0 _RTE-FDE-NEXT !
    0 ?DO
        DUP I 8 * + @ DUP 1 AND SWAP 2/                    ( list define index )
        DUP _RTE-FDE-NEXT @ U< OVER _RTE-FEM-COUNT @ U< 0= OR IF
            2DROP DROP RTE-S-INVALID UNLOOP EXIT
        THEN
        DUP 1+ _RTE-FDE-NEXT !
        _RTE-FEM-STRIDE @ * _RTE-FDE-ITEMS @ + _RTE-FEM-ITEM !
        IF
            _RTE-FDE-KEYED @ 0= IF DROP RTE-S-INVALID UNLOOP EXIT THEN
            _RTE-FEM-ITEM @ _RTE-FEM-BASE @ RTE-CONTROL-DEFINE
        ELSE _RTE-FDE-REPLACE THEN
        DUP RTE-S-OK <> IF NIP UNLOOP EXIT THEN DROP
        1 _RTE-FDE-OPS +!
    LOOP DROP RTE-S-OK ;

\ Keyed families: the leading families of controls whose items a caller's
\ own comparison paired by identity, so that controls may come and go and
\ an item need not lie in the same place in both batches.  KEYED-P families
\ of the pending batch and KEYED-A of the active one are keyed; the caller
\ knows each pending one, and lists the keyed controls on screen that went,
\ by identity, as DROPS-N cells at DROPS-A.  The other families pair in
\ place after them.  The drops go first, so the room they held is free for
\ the controls defined after them.
VARIABLE _RTE-FDE-KEYED-P VARIABLE _RTE-FDE-KEYED-A
VARIABLE _RTE-FDE-DROPS-A VARIABLE _RTE-FDE-DROPS-N VARIABLE _RTE-FDE-REST
VARIABLE _RTE-FDE-SEEK VARIABLE _RTE-FDE-J-ENTRY VARIABLE _RTE-FDE-J-LISTED
: _RTE-FAMILY-DELTA-KEYED! ( keyed-p keyed-a drops-a drops-n -- )
    _RTE-FDE-DROPS-N ! _RTE-FDE-DROPS-A ! _RTE-FDE-KEYED-A ! _RTE-FDE-KEYED-P ! ;
: _RTE-FDE-KEYED-CLEAR ( -- ) 0 0 0 0 _RTE-FAMILY-DELTA-KEYED! 0 _RTE-FDE-KEYED ! ;
: _RTE-FDE-DROPS ( -- status )
    _RTE-FDE-DROPS-N @ 0 ?DO
        _RTE-FEM-CATALOG @ _RTE-RC.OWNER @ _RTE-FEM-CATALOG @ _RTE-RC.GENERATION @
        _RTE-FDE-DROPS-A @ I 8 * + @ _RTE-FEM-BASE @ RTE-CONTROL-DROP
        DUP RTE-S-OK <> IF UNLOOP EXIT THEN DROP
        1 _RTE-FDE-OPS +!
    LOOP RTE-S-OK ;
\ The control with identity ID in the first KEYED families of BATCH, or 0.
: _RTE-FDE-KEYED-FIND ( id batch keyed -- control|0 )
    ROT _RTE-FDE-SEEK ! SWAP _RTE-FB.FAMILIES-A @ SWAP 0 ?DO
        DUP I RTE-FAMILY-ENTRY-SIZE * + RTE-FAMILY-ITEMS@ RTE-CONTROL-SIZE / 0 ?DO
            DUP I RTE-CONTROL-SIZE * + DUP _RTE-CONTROL.ID @ _RTE-FDE-SEEK @ = IF
                NIP NIP UNLOOP UNLOOP EXIT
            THEN DROP
        LOOP DROP
    LOOP DROP 0 ;
\ With the shadow check on, each control of a keyed family is found by its
\ identity among the keyed families on screen: one found must be replaced
\ exactly when it differs, and one not found must be defined.
: _RTE-FDE-KEYED-JUDGE ( list-a n -- )
    _RTE-FDE-LEFT ! _RTE-FDE-LIST !
    _RTE-FEM-ITEM @
    _RTE-FEM-COUNT @ 0 ?DO
        0 _RTE-FDE-J-LISTED ! 0 _RTE-FDE-J-ENTRY !
        _RTE-FDE-LEFT @ IF
            _RTE-FDE-LIST @ @ DUP 2/ I = IF
                _RTE-FDE-J-ENTRY ! -1 _RTE-FDE-J-LISTED !
                8 _RTE-FDE-LIST +! -1 _RTE-FDE-LEFT +!
            ELSE DROP THEN
        THEN
        _RTE-FEM-ITEM @ _RTE-CONTROL.ID @
            _RTE-FDE-ACTIVE @ _RTE-FDE-KEYED-A @ _RTE-FDE-KEYED-FIND
        ?DUP IF
            _RTE-FEM-ITEM @ SWAP _RTE-FDE-RECORD= 0=
            _RTE-FDE-J-LISTED @ =
            _RTE-FDE-J-ENTRY @ 1 AND 0= AND
        ELSE
            _RTE-FDE-J-ENTRY @ 1 AND 0<>
        THEN
        _RTE-FEM-ITEM @ _RTE-CONTROL.ID @ FSHD-STAGE-SHELL-DELTA FSHD-HELD
        _RTE-FEM-STRIDE @ _RTE-FEM-ITEM +!
    LOOP
    _RTE-FEM-ITEM ! ;
: _RTE-FDE-IN-DROPS? ( id -- flag )
    _RTE-FDE-DROPS-N @ 0 ?DO
        DUP _RTE-FDE-DROPS-A @ I 8 * + @ = IF DROP -1 UNLOOP EXIT THEN
    LOOP DROP 0 ;
\ With the shadow check on, each keyed control on screen is among the
\ pending keyed controls or among the drops, not both, and each drop is a
\ keyed control on screen.
: _RTE-FDE-DROPS-JUDGE ( -- )
    _RTE-FDE-ACTIVE @ _RTE-FB.FAMILIES-A @
    _RTE-FDE-KEYED-A @ 0 ?DO
        DUP I RTE-FAMILY-ENTRY-SIZE * + RTE-FAMILY-ITEMS@ RTE-CONTROL-SIZE / 0 ?DO
            DUP I RTE-CONTROL-SIZE * + _RTE-CONTROL.ID @
            DUP _RTE-FEM-BATCH @ _RTE-FDE-KEYED-P @ _RTE-FDE-KEYED-FIND 0<>
            OVER _RTE-FDE-IN-DROPS? XOR
            SWAP FSHD-STAGE-SHELL-DELTA FSHD-HELD
        LOOP DROP
    LOOP DROP
    _RTE-FDE-DROPS-N @ 0 ?DO
        _RTE-FDE-DROPS-A @ I 8 * + @
        DUP _RTE-FDE-ACTIVE @ _RTE-FDE-KEYED-A @ _RTE-FDE-KEYED-FIND 0<>
        SWAP FSHD-STAGE-SHELL-DELTA FSHD-HELD
    LOOP ;
\ One keyed family of the pending batch, at _RTE-FEM-ENTRY: its known
\ controls are defined or replaced.
: _RTE-FDE-KEYED-FAMILY ( -- status )
    _RTE-FEM-ENTRY @ _RTE-FE.KIND @ DUP _RTE-FEM-KIND !
        RTE-FAMILY-CONTROL <> IF RTE-S-INVALID EXIT THEN
    RTE-FAMILY-CONTROL RTE-FAMILY-ITEM-SIZE _RTE-FEM-STRIDE !
    RTE-FAMILY-CONTROL _RTE-FDE-LAYOUT
    _RTE-FEM-ENTRY @ _RTE-FE.PLAN-A @ _RTE-FEM-PLAN !
    _RTE-FEM-ENTRY @ _RTE-FE.BYTES-A @ _RTE-FEM-BYTES !
    _RTE-FEM-ENTRY @ RTE-FAMILY-ITEMS@ _RTE-FEM-STRIDE @ / _RTE-FEM-COUNT !
        _RTE-FEM-ITEM !
    _RTE-FDE-KNOWN-XT @ ?DUP 0= IF RTE-S-INVALID EXIT THEN
    _RTE-FEM-ENTRY @ SWAP EXECUTE 0= IF 2DROP RTE-S-INVALID EXIT THEN
    FSHD? IF 2DUP _RTE-FDE-KEYED-JUDGE THEN
    _RTE-FDE-KNOWN ;
\ The regions on screen the pending catalog lacks go, and those it alone
\ holds come.
VARIABLE _RTE-FDE-ROWS
: _RTE-FDE-REGION-DROPS ( -- status )
    _RTE-FDE-ACTIVE @ _RTE-FB.CATALOG-A @ DUP _RTE-RC.REGIONS-A @ _RTE-FDE-ROWS !
    _RTE-RC.REGIONS-U @ RTE-INSTRUMENT-REGION-SIZE / 0 ?DO
        _RTE-FDE-ROWS @ _RTE-IR.ID @ _RTE-FEM-CATALOG @ RTE-REGION-CATALOG-FIND 0= IF
            _RTE-FEM-CATALOG @ _RTE-RC.OWNER @ _RTE-FEM-CATALOG @ _RTE-RC.GENERATION @
            _RTE-FDE-ROWS @ _RTE-IR.ID @ _RTE-FEM-BASE @ RTE-REGION-DROP
            DUP RTE-S-OK <> IF UNLOOP EXIT THEN DROP
            1 _RTE-FDE-OPS +!
        THEN
        RTE-INSTRUMENT-REGION-SIZE _RTE-FDE-ROWS +!
    LOOP RTE-S-OK ;
: _RTE-FDE-REGION-DEFINES ( -- status )
    _RTE-FEM-CATALOG @ DUP _RTE-RC.REGIONS-A @ _RTE-FEM-REGION !
    _RTE-RC.REGIONS-U @ RTE-INSTRUMENT-REGION-SIZE / 0 ?DO
        _RTE-FEM-REGION @ _RTE-IR.ID @
            _RTE-FDE-ACTIVE @ _RTE-FB.CATALOG-A @ RTE-REGION-CATALOG-FIND 0= IF
            _RTE-FEM-REGION-DEFINE DUP RTE-S-OK <> IF UNLOOP EXIT THEN DROP
            1 _RTE-FDE-OPS +!
        THEN
        RTE-INSTRUMENT-REGION-SIZE _RTE-FEM-REGION +!
    LOOP RTE-S-OK ;
: _RTE-FDE-KEYED-BODY ( -- status )
    -1 _RTE-FDE-KEYED !
    _RTE-FDE-DROPS DUP RTE-S-OK <> IF EXIT THEN DROP
    _RTE-FDE-REGION-DROPS DUP RTE-S-OK <> IF EXIT THEN DROP
    _RTE-FDE-REGION-DEFINES DUP RTE-S-OK <> IF EXIT THEN DROP
    _RTE-FEM-BATCH @ _RTE-FB.FAMILIES-A @ _RTE-FEM-ENTRY !
    _RTE-FDE-KEYED-P @ 0 ?DO
        _RTE-FDE-KEYED-FAMILY DUP RTE-S-OK <> IF UNLOOP EXIT THEN DROP
        RTE-FAMILY-ENTRY-SIZE _RTE-FEM-ENTRY +!
    LOOP
    FSHD? IF _RTE-FDE-DROPS-JUDGE THEN
    0 _RTE-FDE-KEYED ! RTE-S-OK ;

\ Both catalogs name the same surface, and each region in both is the same
\ row in each.
: _RTE-FDE-CATALOGS? ( -- flag )
    _RTE-FEM-CATALOG @ _RTE-FDE-ACTIVE @ _RTE-FB.CATALOG-A @ 0 32 _RTE-FDE-BYTES= 0= IF
        0 EXIT
    THEN
    _RTE-FEM-CATALOG @ DUP _RTE-RC.REGIONS-A @ _RTE-FDE-ROWS !
    _RTE-RC.REGIONS-U @ RTE-INSTRUMENT-REGION-SIZE / 0 ?DO
        _RTE-FDE-ROWS @ _RTE-IR.ID @
            _RTE-FDE-ACTIVE @ _RTE-FB.CATALOG-A @ RTE-REGION-CATALOG-FIND ?DUP IF
            RTE-INSTRUMENT-REGION-SIZE _RTE-FDE-ROWS @ RTE-INSTRUMENT-REGION-SIZE
            _RTE-FDE-SPAN= 0= IF 0 UNLOOP EXIT THEN
        THEN
        RTE-INSTRUMENT-REGION-SIZE _RTE-FDE-ROWS +!
    LOOP -1 ;

\ The two family entries have the same kind and region.
: _RTE-FDE-PLANS? ( -- flag )
    _RTE-FEM-ENTRY @ _RTE-FE.KIND @ _RTE-FDE-AE @ _RTE-FE.KIND @ <> IF 0 EXIT THEN
    _RTE-FEM-ENTRY @ _RTE-FE.PLAN-A @ _RTE-FDE-AE @ _RTE-FE.PLAN-A @
    _RTE-FEM-KIND @ RTE-FAMILY-INSTRUMENT = IF
        2DUP 0 32 _RTE-FDE-BYTES= 0= IF 2DROP 0 EXIT THEN
        2DROP _RTE-FEM-ENTRY @ RTE-FAMILY-REGIONS@ _RTE-FDE-AE @ RTE-FAMILY-REGIONS@
        _RTE-FDE-SPAN= EXIT
    THEN
    _RTE-FEM-KIND @ RTE-FAMILY-SERIES = IF 0 32 _RTE-FDE-BYTES= EXIT THEN
    0 0 _RTE-CP.ITEMS-A _RTE-FDE-BYTES= ;

\ A glyph family whose runs, references and text are byte for byte the
\ active family's: each run's record and referenced text are then the
\ active run's, which is all _RTE-FDE-SAME? compares.
: _RTE-FDE-GLYPHS-SAME? ( -- flag )
    _RTE-FEM-KIND @ RTE-FAMILY-GLYPH <> IF 0 EXIT THEN
    _RTE-FEM-COUNT @ _RTE-FDE-ACOUNT @ <> IF 0 EXIT THEN
    _RTE-FEM-ITEM @ _RTE-FEM-COUNT @ _RTE-FEM-STRIDE @ *
    _RTE-FDE-AITEM @ OVER _RTE-FDE-SPAN= 0= IF 0 EXIT THEN
    _RTE-FEM-REF @ _RTE-FEM-COUNT @ 16 *
    _RTE-FDE-AREF @ OVER _RTE-FDE-SPAN= 0= IF 0 EXIT THEN
    _RTE-FEM-ENTRY @ DUP _RTE-FE.BYTES-A @ SWAP _RTE-FE.BYTES-U @
    _RTE-FDE-AE @ DUP _RTE-FE.BYTES-A @ SWAP _RTE-FE.BYTES-U @
    _RTE-FDE-SPAN= ;

: _RTE-FDE-FAMILY ( -- status )
    _RTE-FEM-ENTRY @ _RTE-FE.KIND @ DUP _RTE-FEM-KIND !
        RTE-FAMILY-ITEM-SIZE _RTE-FEM-STRIDE !
    _RTE-FEM-KIND @ _RTE-FDE-LAYOUT
    _RTE-FEM-ENTRY @ _RTE-FE.PLAN-A @ _RTE-FEM-PLAN !
    _RTE-FEM-ENTRY @ _RTE-FE.BYTES-A @ _RTE-FEM-BYTES !
    _RTE-FDE-AE @ _RTE-FE.BYTES-A @ _RTE-FDE-ABYTES !
    _RTE-FEM-ENTRY @ RTE-FAMILY-ITEMS@ _RTE-FEM-STRIDE @ / _RTE-FEM-COUNT !
        _RTE-FEM-ITEM !
    _RTE-FDE-AE @ RTE-FAMILY-ITEMS@ _RTE-FEM-STRIDE @ / _RTE-FDE-ACOUNT !
        _RTE-FDE-AITEM !
    _RTE-FEM-ENTRY @ _RTE-FE.REFS-A @ _RTE-FEM-REF !
    _RTE-FDE-AE @ _RTE-FE.REFS-A @ _RTE-FDE-AREF !
    _RTE-FEM-COUNT @ _RTE-FDE-ACOUNT @ U< IF RTE-S-INVALID EXIT THEN
    _RTE-FEM-COUNT @ _RTE-FDE-ACOUNT @ <>
    _RTE-FEM-KIND @ RTE-FAMILY-GLYPH <> AND IF RTE-S-INVALID EXIT THEN
    \ The first glyph run or pane both banks hold is the fence.
    _RTE-FEM-KIND @ RTE-FAMILY-GLYPH = _RTE-FEM-KIND @ RTE-FAMILY-PANE = OR
    _RTE-FEM-COUNT @ 0<> AND _RTE-FDE-ACOUNT @ 0<> AND
    _RTE-FDE-FENCE-E @ 0= AND IF
        _RTE-FEM-ENTRY @ _RTE-FDE-FENCE-E ! 0 _RTE-FDE-FENCE-I !
    THEN
    _RTE-FDE-KNOWN-XT @ ?DUP IF
        _RTE-FEM-ENTRY @ SWAP EXECUTE IF _RTE-FDE-KNOWN EXIT THEN 2DROP
    THEN
    _RTE-FDE-GLYPHS-SAME? IF RTE-S-OK EXIT THEN
    _RTE-FEM-COUNT @ 0 ?DO
        I _RTE-FDE-ACOUNT @ U< IF
            _RTE-FDE-SAME? 0= IF
                _RTE-FDE-REPLACE DUP RTE-S-OK <> IF UNLOOP EXIT THEN DROP
                1 _RTE-FDE-OPS +!
            THEN
        ELSE
            _RTE-FEM-GLYPH DUP RTE-S-OK <> IF UNLOOP EXIT THEN DROP
            1 _RTE-FDE-OPS +!
        THEN
        _RTE-FEM-STRIDE @ DUP _RTE-FEM-ITEM +! _RTE-FDE-AITEM +!
        _RTE-FEM-KIND @ RTE-FAMILY-GLYPH = IF
            16 _RTE-FEM-REF +! 16 _RTE-FDE-AREF +!
        THEN
    LOOP RTE-S-OK ;

\ Replace the first glyph run or pane with itself.
: _RTE-FDE-FENCE ( -- status )
    _RTE-FDE-FENCE-E @ DUP 0= IF DROP RTE-S-INVALID EXIT THEN _RTE-FEM-ENTRY !
    _RTE-FEM-ENTRY @ _RTE-FE.KIND @ DUP _RTE-FEM-KIND !
        RTE-FAMILY-ITEM-SIZE _RTE-FEM-STRIDE !
    _RTE-FEM-ENTRY @ _RTE-FE.PLAN-A @ _RTE-FEM-PLAN !
    _RTE-FEM-ENTRY @ _RTE-FE.BYTES-A @ _RTE-FEM-BYTES !
    _RTE-FEM-ENTRY @ RTE-FAMILY-ITEMS@ DROP
        _RTE-FDE-FENCE-I @ _RTE-FEM-STRIDE @ * + _RTE-FEM-ITEM !
    _RTE-FEM-ENTRY @ _RTE-FE.REFS-A @ _RTE-FDE-FENCE-I @ 16 * + _RTE-FEM-REF !
    _RTE-FDE-REPLACE ;

\ Every family after the keyed ones has the kind and region of the family
\ on screen in the same place.  A region either batch alone holds is
\ therefore a keyed family's, and none is defined or dropped before the
\ pairs are proved.
: _RTE-FDE-PAIRS? ( -- flag )
    _RTE-FEM-BATCH @ _RTE-FB.FAMILIES-A @
        _RTE-FDE-KEYED-P @ RTE-FAMILY-ENTRY-SIZE * + _RTE-FEM-ENTRY !
    _RTE-FDE-ACTIVE @ _RTE-FB.FAMILIES-A @
        _RTE-FDE-KEYED-A @ RTE-FAMILY-ENTRY-SIZE * + _RTE-FDE-AE !
    _RTE-FDE-REST @ 0 ?DO
        _RTE-FEM-ENTRY @ _RTE-FE.KIND @ _RTE-FEM-KIND !
        _RTE-FDE-PLANS? 0= IF 0 UNLOOP EXIT THEN
        RTE-FAMILY-ENTRY-SIZE DUP _RTE-FEM-ENTRY +! _RTE-FDE-AE +!
    LOOP -1 ;

VARIABLE _RTE-FDE-PROVED
: _RTE-FDE-BODY ( -- status )
    _RTE-FDE-PROVED @ 0= IF
        _RTE-FEM-BATCH @ RTE-FAMILY-BATCH-VALID? 0= IF RTE-S-INVALID EXIT THEN
        _RTE-FDE-ACTIVE @ RTE-FAMILY-BATCH-VALID? 0= IF RTE-S-INVALID EXIT THEN
    THEN
    _RTE-FEM-BATCH @ _RTE-FB.CATALOG-A @ _RTE-FEM-CATALOG !
    _RTE-FDE-CATALOGS? 0= IF RTE-S-INVALID EXIT THEN
    \ The keyed families lead both batches, and as many others follow in
    \ each, which pair in place.
    _RTE-FEM-BATCH @ _RTE-FB.FAMILIES-U @ RTE-FAMILY-ENTRY-SIZE /
        DUP _RTE-FDE-KEYED-P @ U< IF DROP RTE-S-INVALID EXIT THEN
        _RTE-FDE-KEYED-P @ - _RTE-FDE-REST !
    _RTE-FDE-ACTIVE @ _RTE-FB.FAMILIES-U @ RTE-FAMILY-ENTRY-SIZE /
        DUP _RTE-FDE-KEYED-A @ U< IF DROP RTE-S-INVALID EXIT THEN
        _RTE-FDE-KEYED-A @ - _RTE-FDE-REST @ <> IF RTE-S-INVALID EXIT THEN
    _RTE-FDE-PAIRS? 0= IF RTE-S-INVALID EXIT THEN
    _RTE-FDE-KEYED-BODY DUP RTE-S-OK <> IF EXIT THEN DROP
    _RTE-FEM-BATCH @ _RTE-FB.FAMILIES-A @
        _RTE-FDE-KEYED-P @ RTE-FAMILY-ENTRY-SIZE * + _RTE-FEM-ENTRY !
    _RTE-FDE-ACTIVE @ _RTE-FB.FAMILIES-A @
        _RTE-FDE-KEYED-A @ RTE-FAMILY-ENTRY-SIZE * + _RTE-FDE-AE !
    _RTE-FDE-REST @ 0 ?DO
        _RTE-FDE-FAMILY DUP RTE-S-OK <> IF UNLOOP EXIT THEN DROP
        RTE-FAMILY-ENTRY-SIZE DUP _RTE-FEM-ENTRY +! _RTE-FDE-AE +!
    LOOP
    _RTE-FDE-OPS @ IF RTE-S-OK EXIT THEN
    _RTE-FDE-FENCE ;
: _RTE-FDE-FINISH ( status -- status )
    _RTE-FEM-FINISH _RTE-FDE-KEYED-CLEAR 0 _RTE-FDE-REST ! 0 _RTE-FDE-SEEK !
    0 _RTE-FDE-J-ENTRY ! 0 _RTE-FDE-J-LISTED !
    0 _RTE-FDE-ACTIVE ! 0 _RTE-FDE-AE ! 0 _RTE-FDE-AITEM !
    0 _RTE-FDE-AREF ! 0 _RTE-FDE-ABYTES ! 0 _RTE-FDE-ACOUNT !
    0 _RTE-FDE-OPS ! 0 _RTE-FDE-FENCE-E ! 0 _RTE-FDE-FENCE-I !
    0 _RTE-FDE-FROM ! 0 _RTE-FDE-SIZE ! 0 _RTE-FDE-NPTR ! 0 _RTE-FDE-PROVED !
    0 _RTE-FDE-LIST ! 0 _RTE-FDE-LEFT ! 0 _RTE-FDE-NEXT ! 0 _RTE-FDE-ITEMS !
    0 _RTE-FDE-ROWS ! _RTE-FDE-PTRS 24 0 FILL ;
\ A proof the proved peer makes only with every-frame checks on names the
\ shell's banks, which hold its batches, when it fails (check-mode.f).  The
\ public entry's proofs check what a caller hands it and name nothing.
: _RTE-FDE-NAMED ( flag -- flag )
    _RTE-FDE-PROVED @ IF S" the shell's banks" CHK-NAME THEN ;
: _RTE-FDE-REFUSE ( pending-batch active-batch shell -- status )
    DROP 2DROP 0 _RTE-FDE-PROVED ! _RTE-FDE-KEYED-CLEAR RTE-S-INVALID ;
: _RTE-FDE-EMIT ( pending-batch active-batch shell -- status )
    2 PICK 2 PICK = IF _RTE-FDE-REFUSE EXIT THEN
    _RTE-FDE-PROVED @ 0= CHK-EVERY-FRAME? OR IF
        2 PICK OVER _RTE-FEM-AUTHORITY? _RTE-FDE-NAMED
            0= IF _RTE-FDE-REFUSE EXIT THEN
        2DUP _RTE-FEM-AUTHORITY? _RTE-FDE-NAMED
            0= IF _RTE-FDE-REFUSE EXIT THEN
    THEN
    DUP _RTE-SH.BASE @ _RTE-FEM-BASE ! _RTE-FEM-SHELL !
    _RTE-FDE-ACTIVE ! _RTE-FEM-BATCH !
    0 _RTE-FDE-OPS ! 0 _RTE-FDE-FENCE-E !
    ['] _RTE-FDE-BODY CATCH ?DUP IF DROP RTE-S-INVALID THEN
    _RTE-FDE-FINISH ;
: RTE-FAMILY-BATCH-DELTA-EMIT ( pending-batch active-batch shell -- status )
    0 _RTE-FDE-KNOWN-XT ! 0 _RTE-FDE-PROVED ! _RTE-FDE-KEYED-CLEAR _RTE-FDE-EMIT ;
\ Internal peer for a caller that proved both batches with
\ RTE-FAMILY-BATCH-VALID? and has not written them since, such as the shell
\ sidecar's parts, which hold batches the family preflight admitted. It
\ omits those two graph checks, and in normal mode the proofs that the
\ batches and the shell facade lie apart from the engine's and the
\ module's storage: the parts and banks come from a memory source, whose
\ live blocks never overlap, and the facade was proved when it was lent
\ (check-mode.f).
\ KNOWN-XT ( entry -- list-a n known? ), or 0, says what the caller's own
\ comparison found.  It is called once for each family of PENDING, in
\ order.  For a family it knows, it gives the items that changed, each an
\ index doubled with the low bit set for an item to define, in ascending
\ order, and those are replaced or defined; for an instrument or series
\ family, which a DELTA cannot replace, it gives none.  KNOWN? false leaves
\ the family to be compared.  KNOWN-XT may throw, which refuses the DELTA.
\ A caller whose comparison paired controls by identity first names its
\ keyed families and the controls that went (_RTE-FAMILY-DELTA-KEYED!);
\ the emission clears them.
: _RTE-FAMILY-BATCH-DELTA-EMIT-PROVED ( pending-batch active-batch shell known-xt -- status )
    _RTE-FDE-KNOWN-XT ! -1 _RTE-FDE-PROVED ! _RTE-FDE-EMIT 0 _RTE-FDE-KNOWN-XT ! ;

\ Two records of family KIND are equal apart from where their text lives.
: RTE-FAMILY-ITEM-SAME? ( pending active kind -- flag )
    _RTE-FDE-LAYOUT _RTE-FDE-RECORD= ;

HERE _RTE-FEM-OWNED-LIMIT !
