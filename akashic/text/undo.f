\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =================================================================
\  undo.f — Undo / Redo System for Gap Buffer
\ =================================================================
\  Megapad-64 / KDOS Forth      Prefix: UNDO- / _UD- / _UE-
\  Depends on: text/gap-buf.f, utils/record-table.f
\
\  One history of edit records: the steps before its position can be
\  undone, the newest last, and the steps from it on can be redone.
\  Each record stores the edit type (insert/delete), byte position,
\  and a copy of the affected text.
\
\  Consecutive same-type, adjacent edits are coalesced into a
\  single record (sequential typing / backspacing).  Coalescing
\  breaks on: newline, cursor jump, explicit UNDO-BREAK, or
\  after undo/redo.  Any new edit drops the steps that could be redone.
\
\  Undo and redo move the position and allocate nothing.  The history
\  and its records lie on the heap and keep every step while memory
\  allows.  When a new record finds no memory, the steps that could be
\  redone go first, then the oldest steps one at a time, until it fits;
\  a record memory cannot hold even with the history empty is refused,
\  and UNDO-PUSH answers false.  Every copy of text is wiped before it
\  is freed.
\
\  Public API:
\    UNDO-NEW       ( -- ud ior )
\    UNDO-FREE      ( ud -- )
\    UNDO-PUSH      ( type pos addr u ud -- flag )
\    UNDO-PUSH-AFTER ( type pos addr u ud -- flag )  never sheds the newest step
\    UNDO-UNDO      ( gb ud -- flag )
\    UNDO-REDO      ( gb ud -- flag )
\    UNDO-RETRACT   ( gb ud -- flag )  undo the newest step and forget it
\    UNDO-CLEAR     ( ud -- )
\    UNDO-BREAK     ( ud -- )       break coalescing
\    UNDO-CAN-UNDO? ( ud -- flag )
\    UNDO-CAN-REDO? ( ud -- flag )
\    UNDO-T-INS     ( -- 0 )        edit type: insert
\    UNDO-T-DEL     ( -- 1 )        edit type: delete
\ =================================================================

PROVIDED akashic-undo

REQUIRE gap-buf.f
REQUIRE ../utils/record-table.f

\ =====================================================================
\  S1 -- Constants & Struct Offsets
\ =====================================================================

\ Edit types
0 CONSTANT UNDO-T-INS
1 CONSTANT UNDO-T-DEL

\ --- Undo entry (5 cells = 40 bytes) ---
 0 CONSTANT _UE-O-TYPE     \ 0=insert, 1=delete
 8 CONSTANT _UE-O-POS      \ byte offset in buffer
16 CONSTANT _UE-O-LEN      \ byte count
24 CONSTANT _UE-O-DATA     \ ALLOCATE'd copy of affected bytes
32 CONSTANT _UE-O-DCAP     \ allocated capacity of data buffer
40 CONSTANT _UE-SZ

\ --- Undo state descriptor (5 cells = 40 bytes) ---
 0 CONSTANT _UD-O-HIST     \ record table of entry addresses (3 cells)
24 CONSTANT _UD-O-POS      \ the steps before it can be undone
32 CONSTANT _UD-O-COAL     \ coalescing flag (-1 = on, 0 = off)
40 CONSTANT _UD-DESC-SZ

\ =====================================================================
\  S2 -- Module Temporaries
\ =====================================================================

VARIABLE _UD-T             \ current undo-state handle
VARIABLE _UD-KEEP          \ newest steps the push under way may not shed
0 _UD-KEEP !

: _UD-HIST   ( -- table ) _UD-T @ _UD-O-HIST + ;
: _UD-COUNT  ( -- n ) _UD-HIST RTAB.COUNT @ ;
: _UD-POS@   ( -- n ) _UD-T @ _UD-O-POS + @ ;
: _UD-NTH    ( index -- entry ) _UD-HIST 8 RTAB-NTH @ ;

\ =====================================================================
\  S3 -- Entry Management
\ =====================================================================

VARIABLE _UE-A   VARIABLE _UE-B   VARIABLE _UE-C   VARIABLE _UE-D

\ _UE-NEW ( type pos addr u -- entry | 0 )
\   Allocate a new undo entry with a copy of the data bytes; 0, with
\   nothing kept, when memory cannot hold it.
: _UE-NEW  ( type pos addr u -- entry | 0 )
    _UE-D !  _UE-C !  _UE-B !  _UE-A !
    _UE-SZ ALLOCATE IF DROP 0 EXIT THEN
    >R
    _UE-D @ 64 MAX ALLOCATE IF DROP R> FREE 0 EXIT THEN
    R@ _UE-O-DATA + !
    _UE-A @ R@ _UE-O-TYPE + !
    _UE-B @ R@ _UE-O-POS  + !
    _UE-D @ R@ _UE-O-LEN  + !
    _UE-D @ 64 MAX R@ _UE-O-DCAP + !
    _UE-C @  R@ _UE-O-DATA + @  _UE-D @  CMOVE
    R> ;

\ _UE-FREE ( entry -- )   Wipe and free the copy, then the entry.
: _UE-FREE  ( entry -- )
    DUP _UE-O-DATA + @ ?DUP IF
        DUP 2 PICK _UE-O-DCAP + @ 0 FILL FREE
    THEN
    FREE ;

\ _UE-ENSURE ( additional entry -- flag )
\   Grow the entry's data buffer so it can hold `additional` more bytes,
\   to twice what it needs, with the old copy wiped; false, with the entry
\   as it was, when memory cannot.
: _UE-ENSURE  ( additional entry -- flag )
    >R
    R@ _UE-O-LEN + @ +                  ( total-needed )
    DUP R@ _UE-O-DCAP + @ <= IF
        R> 2DROP -1 EXIT
    THEN
    2 *                                  ( new-dcap )
    DUP ALLOCATE IF 2DROP R> DROP 0 EXIT THEN    ( new-dcap new )
    R@ _UE-O-DATA + @ OVER R@ _UE-O-LEN + @ CMOVE
    R@ _UE-O-DATA + @ R@ _UE-O-DCAP + @ 0 FILL
    R@ _UE-O-DATA + @ FREE
    R@ _UE-O-DATA + !
    R> _UE-O-DCAP + ! -1 ;

\ =====================================================================
\  S4 -- The History
\ =====================================================================

\ _UD-CUT ( index -- )
\   Frees the steps from INDEX on, wiping their slots: the steps that
\   could be redone when INDEX is the position.
: _UD-CUT  ( index -- )
    _UD-COUNT OVER ?DO I _UD-NTH _UE-FREE LOOP
    _UD-HIST @ ?DUP IF
        OVER CELLS + _UD-COUNT 2 PICK - CELLS 0 FILL
    THEN
    _UD-HIST RTAB.COUNT ! ;

: _UD-DROP-REDO  ( -- ) _UD-POS@ _UD-CUT ;

\ _UD-SHED ( -- flag )
\   Gives memory back for a new record: the steps that could be redone
\   when there are any, else the oldest step, though never one of the
\   _UD-KEEP newest.  False when nothing more can go.
: _UD-SHED  ( -- flag )
    _UD-COUNT _UD-POS@ > IF _UD-DROP-REDO -1 EXIT THEN
    _UD-POS@ _UD-KEEP @ > 0= IF 0 EXIT THEN
    0 _UD-NTH _UE-FREE
    0 _UD-HIST 8 RTAB-DELETE
    -1 _UD-T @ _UD-O-POS + +!  -1 ;

\ _UD-TOP ( -- entry | 0 )   The newest step that can be undone.
: _UD-TOP  ( -- entry | 0 )
    _UD-POS@ ?DUP IF 1- _UD-NTH ELSE 0 THEN ;

\ =====================================================================
\  S5 -- Coalescing
\ =====================================================================

\ _UD-HAS-NL? ( addr u -- flag )
\   True if the byte range contains a newline.
: _UD-HAS-NL?  ( addr u -- flag )
    0 ?DO
        DUP I + C@ 10 = IF DROP -1 UNLOOP EXIT THEN
    LOOP
    DROP 0 ;

VARIABLE _UC-TYPE   VARIABLE _UC-POS
VARIABLE _UC-ADDR   VARIABLE _UC-LEN
VARIABLE _UC-E      \ top undo entry being checked

\ _UD-TRY-COALESCE ( type pos addr u -- coalesced? )
\   Attempts to merge the new edit into the top undo entry.
\   Consumes the four arguments regardless of result.  An entry memory
\   cannot grow is left as it was and the edit is not merged.
: _UD-TRY-COALESCE  ( type pos addr u -- flag )
    _UC-LEN !  _UC-ADDR !  _UC-POS !  _UC-TYPE !

    _UD-T @ _UD-O-COAL + @ 0= IF 0 EXIT THEN
    _UD-TOP DUP 0= IF DROP 0 EXIT THEN   _UC-E !
    _UC-TYPE @  _UC-E @ _UE-O-TYPE + @  <> IF 0 EXIT THEN
    _UC-ADDR @  _UC-LEN @  _UD-HAS-NL?  IF 0 EXIT THEN

    _UC-TYPE @ UNDO-T-INS = IF
        \ INSERT: new pos must equal old pos + old len (sequential typing)
        _UC-POS @
        _UC-E @ _UE-O-POS + @  _UC-E @ _UE-O-LEN + @  +
        <> IF 0 EXIT THEN
        \ Append new bytes to entry data
        _UC-LEN @  _UC-E @  _UE-ENSURE 0= IF 0 EXIT THEN
        _UC-ADDR @
        _UC-E @ _UE-O-DATA + @  _UC-E @ _UE-O-LEN + @  +
        _UC-LEN @  CMOVE
        _UC-LEN @  _UC-E @ _UE-O-LEN + +!
        -1 EXIT
    THEN

    \ DELETE — check backspace pattern: new pos + new len == old pos
    _UC-POS @  _UC-LEN @ +
    _UC-E @ _UE-O-POS + @  = IF
        \ Prepend: shift old data right, copy new at start
        _UC-LEN @  _UC-E @  _UE-ENSURE 0= IF 0 EXIT THEN
        _UC-E @ _UE-O-DATA + @
        DUP  _UC-LEN @ +
        _UC-E @ _UE-O-LEN + @   CMOVE>
        _UC-ADDR @  _UC-E @ _UE-O-DATA + @  _UC-LEN @  CMOVE
        _UC-POS @  _UC-E @ _UE-O-POS + !
        _UC-LEN @  _UC-E @ _UE-O-LEN + +!
        -1 EXIT
    THEN

    \ DELETE — check forward-delete pattern: new pos == old pos
    _UC-POS @  _UC-E @ _UE-O-POS + @  = IF
        \ Append new bytes
        _UC-LEN @  _UC-E @  _UE-ENSURE 0= IF 0 EXIT THEN
        _UC-ADDR @
        _UC-E @ _UE-O-DATA + @  _UC-E @ _UE-O-LEN + @  +
        _UC-LEN @  CMOVE
        _UC-LEN @  _UC-E @ _UE-O-LEN + +!
        -1 EXIT
    THEN

    0 ;

\ _UD-NEW-ENTRY ( -- entry | 0 )
\   A record of the edit coalescing saw, shedding steps while memory
\   refuses it; 0 when even an empty history leaves no room.
: _UD-NEW-ENTRY  ( -- entry | 0 )
    BEGIN
        _UC-TYPE @ _UC-POS @ _UC-ADDR @ _UC-LEN @ _UE-NEW
        ?DUP IF EXIT THEN
        _UD-SHED 0=
    UNTIL 0 ;

\ _UD-ROOM ( -- flag )
\   Room in the history for one more step, shedding steps while memory
\   refuses it.
: _UD-ROOM  ( -- flag )
    BEGIN
        _UD-HIST 8 RTAB-RESERVE 0= IF -1 EXIT THEN
        _UD-SHED 0=
    UNTIL 0 ;

\ =====================================================================
\  S6 -- Constructor / Destructor
\ =====================================================================

\ UNDO-NEW ( -- ud ior )
\   An empty history; 0 -1 when memory cannot hold it.  The history
\   takes its first room with its first step.
: UNDO-NEW  ( -- ud ior )
    _UD-DESC-SZ ALLOCATE IF DROP 0 -1 EXIT THEN
    DUP _UD-DESC-SZ 0 FILL
    -1 OVER _UD-O-COAL + !
    0 ;

: UNDO-FREE  ( ud -- )
    DUP _UD-T !
    0 _UD-CUT
    _UD-HIST 8 RTAB-FREE
    DUP _UD-DESC-SZ 0 FILL FREE ;

\ =====================================================================
\  S7 -- Public API
\ =====================================================================

: UNDO-CAN-UNDO?  ( ud -- flag )   _UD-O-POS + @ 0<> ;
: UNDO-CAN-REDO?  ( ud -- flag )
    DUP _UD-O-POS + @ SWAP _UD-O-HIST + RTAB.COUNT @ < ;

: UNDO-BREAK  ( ud -- )
    0 SWAP _UD-O-COAL + ! ;

: UNDO-CLEAR  ( ud -- )
    DUP _UD-T ! 0 _UD-CUT  0 SWAP _UD-O-POS + ! ;

\ _UD-PUSH ( type pos addr u ud keep -- flag )
\   Record an edit, merging it into the newest step when it continues
\   it, and drop the steps that could be redone.  A record that finds no
\   memory takes it from those steps and then the oldest, sparing the
\   KEEP newest; false when nothing more can go and it still does not
\   fit.
: _UD-PUSH  ( type pos addr u ud keep -- flag )
    _UD-KEEP ! _UD-T !
    _UD-TRY-COALESCE IF _UD-DROP-REDO -1 EXIT THEN
    _UD-NEW-ENTRY ?DUP 0= IF 0 EXIT THEN
    _UD-DROP-REDO
    _UD-ROOM 0= IF _UE-FREE 0 EXIT THEN
    _UD-POS@ _UD-HIST 8 RTAB-INSERT !
    1 _UD-T @ _UD-O-POS + +!
    -1 _UD-T @ _UD-O-COAL + ! -1 ;

\ UNDO-PUSH ( type pos addr u ud -- flag )
\   Record an edit (_UD-PUSH); every older step may go to make room.
: UNDO-PUSH  ( type pos addr u ud -- flag )  0 _UD-PUSH ;

\ UNDO-PUSH-AFTER ( type pos addr u ud -- flag )
\   Record an edit that completes the newest step, as an insert completes
\   the deletion of the selection it replaces: room may come from older
\   steps but never from that one, so a refusal leaves it for
\   UNDO-RETRACT to take back.
: UNDO-PUSH-AFTER  ( type pos addr u ud -- flag )  1 _UD-PUSH ;

\ --- Undo / Redo Execution ---

VARIABLE _UDO-E     \ entry being applied
VARIABLE _UDO-GB    \ gap buffer being modified
VARIABLE _UDO-AT    \ the buffer's cursor before the entry was applied

\ _UD-PLAY ( entry insert? -- flag )
\   Puts the cursor at ENTRY's position and inserts its bytes there, or
\   deletes as many when INSERT? is false.  An insert the buffer refuses
\   for want of memory leaves the buffer and its cursor as they were:
\   false.
: _UD-PLAY  ( entry insert? -- flag )
    SWAP _UDO-E !
    _UDO-GB @ GB-CURSOR _UDO-AT !
    _UDO-E @ _UE-O-POS + @  _UDO-GB @ GB-MOVE!
    IF
        _UDO-E @ _UE-O-DATA + @
        _UDO-E @ _UE-O-LEN + @
        _UDO-GB @ GB-INS
        GB-REFUSED? IF _UDO-AT @ _UDO-GB @ GB-MOVE! 0 EXIT THEN
    ELSE
        _UDO-E @ _UE-O-LEN + @  _UDO-GB @ GB-DEL  2DROP
    THEN
    -1 ;

\ UNDO-UNDO ( gb ud -- flag )
\   Undo the most recent edit: an insert is deleted and a delete
\   re-inserted, and the step can then be redone.  Returns TRUE if an
\   edit was undone, FALSE if nothing to undo or if the buffer refused
\   the re-insert for want of memory, which keeps the step where it was
\   and the buffer and its cursor as they were.
: UNDO-UNDO  ( gb ud -- flag )
    _UD-T !  _UDO-GB !
    _UD-TOP ?DUP 0= IF 0 EXIT THEN
    DUP _UE-O-TYPE + @ UNDO-T-DEL = _UD-PLAY 0= IF 0 EXIT THEN
    -1 _UD-T @ _UD-O-POS + +!
    0 _UD-T @ _UD-O-COAL + !          \ break coalescing
    -1 ;

\ UNDO-REDO ( gb ud -- flag )
\   Re-apply the most recently undone edit.  Returns TRUE if applied,
\   FALSE if nothing or if the buffer refused the re-insert, which keeps
\   the step where it was and the buffer and its cursor as they were.
: UNDO-REDO  ( gb ud -- flag )
    _UD-T !  _UDO-GB !
    _UD-POS@ _UD-COUNT = IF 0 EXIT THEN
    _UD-POS@ _UD-NTH
    DUP _UE-O-TYPE + @ UNDO-T-INS = _UD-PLAY 0= IF 0 EXIT THEN
    1 _UD-T @ _UD-O-POS + +!
    0 _UD-T @ _UD-O-COAL + !          \ break coalescing
    -1 ;

\ UNDO-RETRACT ( gb ud -- flag )
\   Undo the newest step and forget it, so it cannot be redone: what an
\   editor does to take back an edit it could not finish.  FALSE when
\   nothing can be undone or the buffer refuses the re-insert.
: UNDO-RETRACT  ( gb ud -- flag )
    DUP >R UNDO-UNDO 0= IF R> DROP 0 EXIT THEN
    R> _UD-T ! _UD-DROP-REDO -1 ;

\ =====================================================================
\  S9 -- Guard (Concurrency Safety)
\ =====================================================================

[DEFINED] GUARDED [IF] GUARDED [IF]
REQUIRE ../concurrency/guard.f
GUARD _ud-guard

' UNDO-NEW    CONSTANT _ud-new-xt
' UNDO-FREE   CONSTANT _ud-free-xt
' UNDO-PUSH   CONSTANT _ud-push-xt
' UNDO-PUSH-AFTER CONSTANT _ud-pushafter-xt
' UNDO-UNDO   CONSTANT _ud-undo-xt
' UNDO-REDO   CONSTANT _ud-redo-xt
' UNDO-RETRACT CONSTANT _ud-retract-xt
' UNDO-CLEAR  CONSTANT _ud-clear-xt
' UNDO-BREAK  CONSTANT _ud-break-xt

: UNDO-NEW    _ud-new-xt   _ud-guard WITH-GUARD ;
: UNDO-FREE   _ud-free-xt  _ud-guard WITH-GUARD ;
: UNDO-PUSH   _ud-push-xt  _ud-guard WITH-GUARD ;
: UNDO-PUSH-AFTER _ud-pushafter-xt _ud-guard WITH-GUARD ;
: UNDO-UNDO   _ud-undo-xt  _ud-guard WITH-GUARD ;
: UNDO-REDO   _ud-redo-xt  _ud-guard WITH-GUARD ;
: UNDO-RETRACT _ud-retract-xt _ud-guard WITH-GUARD ;
: UNDO-CLEAR  _ud-clear-xt _ud-guard WITH-GUARD ;
: UNDO-BREAK  _ud-break-xt _ud-guard WITH-GUARD ;
[THEN] [THEN]
