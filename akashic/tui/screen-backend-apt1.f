\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  screen-backend-apt1.f — Optional APT-1 CELL-1 screen adapter
\ =====================================================================
\
\  This module is deliberately not a dependency of screen.f, term-init.f,
\  app-shell.f, or KDOS.  Loading it requires MegaPad's separately supplied
\  rich-terminal.f client.  A caller creates and starts PT-SESSION
\  storage, then constructs this caller-owned adapter from that live session.
\
\  Prefix: APTSCB- (public), _APTSCB- (internal)

PROVIDED akashic-tui-screen-backend-apt1

\ The selected system composition loads MegaPad's optional root
\ rich-terminal.f module before this Akashic consumer.  This source
\ consumes that public PT-* ABI but never imports or copies the MegaPad source.
REQUIRE screen.f
REQUIRE ../utils/memory-span.f

PT-S-OK           SCB-S-OK           <> ABORT" APTSCB: status ABI mismatch"
PT-S-WOULD-BLOCK  SCB-S-WOULD-BLOCK  <> ABORT" APTSCB: status ABI mismatch"
PT-S-SESSION-LOST SCB-S-SESSION-LOST <> ABORT" APTSCB: status ABI mismatch"
PT-S-INVALID      SCB-S-INVALID      <> ABORT" APTSCB: status ABI mismatch"

\ Optional normalized output-publisher descriptor.  The baseline owns CELL
\ conversion and PT service ordering, but knows nothing about any concrete
\ retained engine.  BEGIN/SPAN/CELL/CURSOR/COMMIT/ABORT form one transaction;
\ STEP is the ordinary scheduler and SETTLE may only reconcile already-admitted
\ wire work before synchronized close.  Its pending result is advisory: PT owns
\ the finite close-settlement deadline and remains the retirement authority.
\   BEGIN   ( cols rows spans cells cluster-words cell-mode context
\             -- status )
\   SPAN    ( row col count cluster-words context -- status )
\   CELL    ( codepoint fg bg attrs extras-a extras-n context -- status )
\ CELL takes wire attributes (APT-1-WIRE Section 11) and, for a cluster
\ cell, its EXTRAS-N further scalars as u32 values at EXTRAS-A; a cell of
\ one scalar passes 0 0.  A PT-S-TOO-LARGE BEGIN maps to SCB-S-TOO-LARGE.
\   CURSOR  ( row col visible context -- status )
\   COMMIT  ( context -- status )
\   ABORT   ( reason context -- status )
\   STEP    ( context -- status )
\   SETTLE  ( context -- status pending? )
\   PENDING ( context -- flag )
\ PENDING is read-only and true while the next STEP has work that no input
\ interrupt announces; an outer scheduler sleeps only while it is false.
 0 CONSTANT _APTSCBP-O-SESSION
 8 CONSTANT _APTSCBP-O-CONTEXT
16 CONSTANT _APTSCBP-O-BEGIN-XT
24 CONSTANT _APTSCBP-O-SPAN-XT
32 CONSTANT _APTSCBP-O-CELL-XT
40 CONSTANT _APTSCBP-O-CURSOR-XT
48 CONSTANT _APTSCBP-O-COMMIT-XT
56 CONSTANT _APTSCBP-O-ABORT-XT
64 CONSTANT _APTSCBP-O-STEP-XT
72 CONSTANT _APTSCBP-O-SETTLE-XT
80 CONSTANT _APTSCBP-O-PENDING-XT
88 CONSTANT _APTSCBP-O-MAGIC
96 CONSTANT APTSCB-PUBLISHER-SIZE

HEX 4150534342500001 CONSTANT _APTSCBP-MAGIC DECIMAL

: APTSCBP.SESSION    ( publisher -- field ) _APTSCBP-O-SESSION + ;
: APTSCBP.CONTEXT    ( publisher -- field ) _APTSCBP-O-CONTEXT + ;
: APTSCBP.BEGIN-XT   ( publisher -- field ) _APTSCBP-O-BEGIN-XT + ;
: APTSCBP.SPAN-XT    ( publisher -- field ) _APTSCBP-O-SPAN-XT + ;
: APTSCBP.CELL-XT    ( publisher -- field ) _APTSCBP-O-CELL-XT + ;
: APTSCBP.CURSOR-XT  ( publisher -- field ) _APTSCBP-O-CURSOR-XT + ;
: APTSCBP.COMMIT-XT  ( publisher -- field ) _APTSCBP-O-COMMIT-XT + ;
: APTSCBP.ABORT-XT   ( publisher -- field ) _APTSCBP-O-ABORT-XT + ;
: APTSCBP.STEP-XT    ( publisher -- field ) _APTSCBP-O-STEP-XT + ;
: APTSCBP.SETTLE-XT  ( publisher -- field ) _APTSCBP-O-SETTLE-XT + ;
: APTSCBP.PENDING-XT ( publisher -- field ) _APTSCBP-O-PENDING-XT + ;
: APTSCBP.MAGIC      ( publisher -- field ) _APTSCBP-O-MAGIC + ;

: APTSCB-PUBLISHER-VALID?  ( publisher -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP 7 AND IF DROP 0 EXIT THEN
    DUP APTSCB-PUBLISHER-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP APTSCBP.SESSION @ 0<>
    OVER APTSCBP.CONTEXT @ 0<> AND
    OVER APTSCBP.BEGIN-XT @ 0<> AND
    OVER APTSCBP.SPAN-XT @ 0<> AND
    OVER APTSCBP.CELL-XT @ 0<> AND
    OVER APTSCBP.CURSOR-XT @ 0<> AND
    OVER APTSCBP.COMMIT-XT @ 0<> AND
    OVER APTSCBP.ABORT-XT @ 0<> AND
    OVER APTSCBP.STEP-XT @ 0<> AND
    OVER APTSCBP.SETTLE-XT @ 0<> AND
    OVER APTSCBP.PENDING-XT @ 0<> AND
    SWAP APTSCBP.MAGIC @ _APTSCBP-MAGIC = AND ;

SCB-DESC-SIZE CONSTANT _APTSCB-O-SESSION
SCB-DESC-SIZE 8 + CONSTANT _APTSCB-O-MAGIC
SCB-DESC-SIZE 16 + CONSTANT _APTSCB-O-PUBLISHER
SCB-DESC-SIZE 24 + CONSTANT _APTSCB-O-ROUTE
SCB-DESC-SIZE 32 + CONSTANT _APTSCB-O-RETAINED-HANDOFF
SCB-DESC-SIZE 40 + CONSTANT APTSCB-SIZE

HEX 4150545343420002 CONSTANT _APTSCB-MAGIC DECIMAL

0 CONSTANT _APTSCB-ROUTE-IDLE
1 CONSTANT _APTSCB-ROUTE-DIRECT
2 CONSTANT _APTSCB-ROUTE-OUTPUT

: APTSCB.SESSION  ( adapter -- field ) _APTSCB-O-SESSION + ;
: APTSCB.MAGIC    ( adapter -- field ) _APTSCB-O-MAGIC + ;
: APTSCB.PUBLISHER  ( adapter -- field ) _APTSCB-O-PUBLISHER + ;
: _APTSCB.ROUTE   ( adapter -- field ) _APTSCB-O-ROUTE + ;
: _APTSCB.RETAINED-HANDOFF  ( adapter -- field )
    _APTSCB-O-RETAINED-HANDOFF + ;

VARIABLE _APTSCB-CV-A
VARIABLE _APTSCB-CV-P

: _APTSCB-CONTEXT-VALID?  ( adapter -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP 7 AND IF DROP 0 EXIT THEN
    DUP APTSCB-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    _APTSCB-CV-A !
    _APTSCB-CV-A @ APTSCB.SESSION @ 0= IF 0 EXIT THEN
    _APTSCB-CV-A @ APTSCB.MAGIC @ _APTSCB-MAGIC <> IF 0 EXIT THEN
    _APTSCB-CV-A @ _APTSCB.ROUTE @ _APTSCB-ROUTE-OUTPUT U> IF 0 EXIT THEN
    _APTSCB-CV-A @ _APTSCB.RETAINED-HANDOFF @
    DUP 0= SWAP -1 = OR 0= IF 0 EXIT THEN
    _APTSCB-CV-A @ APTSCB.PUBLISHER @ DUP _APTSCB-CV-P ! 0= IF -1 EXIT THEN
    _APTSCB-CV-P @ APTSCB-PUBLISHER-VALID? 0= IF 0 EXIT THEN
    _APTSCB-CV-P @ APTSCBP.SESSION @
    _APTSCB-CV-A @ APTSCB.SESSION @ = ;

: APTSCB-SESSION@  ( adapter -- session|0 )
    DUP _APTSCB-CONTEXT-VALID? IF APTSCB.SESSION @ ELSE DROP 0 THEN ;

: APTSCB-VALID?  ( adapter -- flag )
    DUP _APTSCB-CONTEXT-VALID? 0= IF DROP 0 EXIT THEN
    DUP SCB.CONTEXT @ OVER =
    SWAP SCB-VALID? AND ;

VARIABLE _APTSCBPI-SESSION
VARIABLE _APTSCBPI-CONTEXT
VARIABLE _APTSCBPI-BEGIN
VARIABLE _APTSCBPI-SPAN
VARIABLE _APTSCBPI-CELL
VARIABLE _APTSCBPI-CURSOR
VARIABLE _APTSCBPI-COMMIT
VARIABLE _APTSCBPI-ABORT
VARIABLE _APTSCBPI-STEP
VARIABLE _APTSCBPI-SETTLE
VARIABLE _APTSCBPI-PENDING
VARIABLE _APTSCBPI-PUBLISHER

\ APTSCB-PUBLISHER-INIT
\   ( session context begin span cell cursor commit abort step settle
\     pending publisher -- status )
\ Construct a borrowed, engine-neutral publisher only after all fields and
\ its storage relationship to the exact PT session have been preflighted.
: APTSCB-PUBLISHER-INIT
    _APTSCBPI-PUBLISHER ! _APTSCBPI-PENDING !
    _APTSCBPI-SETTLE ! _APTSCBPI-STEP !
    _APTSCBPI-ABORT ! _APTSCBPI-COMMIT ! _APTSCBPI-CURSOR !
    _APTSCBPI-CELL ! _APTSCBPI-SPAN ! _APTSCBPI-BEGIN !
    _APTSCBPI-CONTEXT ! _APTSCBPI-SESSION !
    _APTSCBPI-SESSION @ 0= _APTSCBPI-CONTEXT @ 0= OR
    _APTSCBPI-BEGIN @ 0= OR _APTSCBPI-SPAN @ 0= OR
    _APTSCBPI-CELL @ 0= OR _APTSCBPI-CURSOR @ 0= OR
    _APTSCBPI-COMMIT @ 0= OR _APTSCBPI-ABORT @ 0= OR
    _APTSCBPI-STEP @ 0= OR _APTSCBPI-SETTLE @ 0= OR
    _APTSCBPI-PENDING @ 0= OR IF
        SCB-S-INVALID EXIT
    THEN
    _APTSCBPI-PUBLISHER @ 0= IF SCB-S-INVALID EXIT THEN
    _APTSCBPI-PUBLISHER @ 7 AND IF SCB-S-INVALID EXIT THEN
    _APTSCBPI-PUBLISHER @ APTSCB-PUBLISHER-SIZE
        MSPAN-NONWRAPPING? 0= IF SCB-S-INVALID EXIT THEN
    _APTSCBPI-PUBLISHER @ APTSCB-PUBLISHER-SIZE
        _APTSCBPI-SESSION @ PT-STORAGE-DISJOINT? 0= IF
        SCB-S-INVALID EXIT
    THEN
    _APTSCBPI-PUBLISHER @ APTSCB-PUBLISHER-SIZE 0 FILL
    _APTSCBPI-SESSION @ _APTSCBPI-PUBLISHER @ APTSCBP.SESSION !
    _APTSCBPI-CONTEXT @ _APTSCBPI-PUBLISHER @ APTSCBP.CONTEXT !
    _APTSCBPI-BEGIN @ _APTSCBPI-PUBLISHER @ APTSCBP.BEGIN-XT !
    _APTSCBPI-SPAN @ _APTSCBPI-PUBLISHER @ APTSCBP.SPAN-XT !
    _APTSCBPI-CELL @ _APTSCBPI-PUBLISHER @ APTSCBP.CELL-XT !
    _APTSCBPI-CURSOR @ _APTSCBPI-PUBLISHER @ APTSCBP.CURSOR-XT !
    _APTSCBPI-COMMIT @ _APTSCBPI-PUBLISHER @ APTSCBP.COMMIT-XT !
    _APTSCBPI-ABORT @ _APTSCBPI-PUBLISHER @ APTSCBP.ABORT-XT !
    _APTSCBPI-STEP @ _APTSCBPI-PUBLISHER @ APTSCBP.STEP-XT !
    _APTSCBPI-SETTLE @ _APTSCBPI-PUBLISHER @ APTSCBP.SETTLE-XT !
    _APTSCBPI-PENDING @ _APTSCBPI-PUBLISHER @ APTSCBP.PENDING-XT !
    _APTSCBP-MAGIC _APTSCBPI-PUBLISHER @ APTSCBP.MAGIC !
    SCB-S-OK ;

VARIABLE _APTSCB-SD-A
VARIABLE _APTSCB-SD-U
VARIABLE _APTSCB-SD-ADAPTER

\ Prove external storage disjoint from both this adapter and all storage
\ borrowed by its exact PT session.
: APTSCB-STORAGE-DISJOINT?  ( a u adapter -- flag )
    _APTSCB-SD-ADAPTER ! _APTSCB-SD-U ! _APTSCB-SD-A !
    _APTSCB-SD-ADAPTER @ APTSCB-VALID? 0= IF 0 EXIT THEN
    _APTSCB-SD-A @ _APTSCB-SD-U @
        _APTSCB-SD-ADAPTER @ APTSCB.SESSION @
        PT-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    _APTSCB-SD-A @ _APTSCB-SD-U @
        _APTSCB-SD-ADAPTER @ APTSCB-SIZE MSPAN-OVERLAP? 0= ;

VARIABLE _APTSCBPA-PUBLISHER
VARIABLE _APTSCBPA-ADAPTER

\ Install once after complete validation.  Repeating the exact same binding
\ is idempotent; replacement and cross-session attachment are forbidden.
: APTSCB-PUBLISHER!  ( publisher adapter -- status )
    _APTSCBPA-ADAPTER ! _APTSCBPA-PUBLISHER !
    _APTSCBPA-ADAPTER @ APTSCB-VALID? 0= IF SCB-S-INVALID EXIT THEN
    _APTSCBPA-PUBLISHER @ APTSCB-PUBLISHER-VALID? 0= IF
        SCB-S-INVALID EXIT
    THEN
    _APTSCBPA-ADAPTER @ _APTSCB.ROUTE @ _APTSCB-ROUTE-IDLE <> IF
        SCB-S-WOULD-BLOCK EXIT
    THEN
    _APTSCBPA-PUBLISHER @ APTSCBP.SESSION @
    _APTSCBPA-ADAPTER @ APTSCB.SESSION @ <> IF SCB-S-INVALID EXIT THEN
    _APTSCBPA-PUBLISHER @ APTSCB-PUBLISHER-SIZE _APTSCBPA-ADAPTER @
        APTSCB-STORAGE-DISJOINT? 0= IF SCB-S-INVALID EXIT THEN
    _APTSCBPA-ADAPTER @ APTSCB.PUBLISHER @ ?DUP IF
        _APTSCBPA-PUBLISHER @ = IF SCB-S-OK ELSE SCB-S-INVALID THEN EXIT
    THEN
    _APTSCBPA-PUBLISHER @ _APTSCBPA-ADAPTER @ APTSCB.PUBLISHER !
    SCB-S-OK ;

VARIABLE _APTSCB-ADAPTER
VARIABLE _APTSCB-SESSION
VARIABLE _APTSCB-PUBLISHER
VARIABLE _APTSCB-MODE
VARIABLE _APTSCB-COLS
VARIABLE _APTSCB-ROWS
VARIABLE _APTSCB-SPANS
VARIABLE _APTSCB-CELLS
VARIABLE _APTSCB-WORDS        \ cluster words of the transaction, then span
VARIABLE _APTSCB-PEAK
VARIABLE _APTSCB-CP
VARIABLE _APTSCB-EXTRAS-A
VARIABLE _APTSCB-EXTRAS-N
VARIABLE _APTSCB-A
VARIABLE _APTSCB-N
VARIABLE _APTSCB-ROW
VARIABLE _APTSCB-COL
VARIABLE _APTSCB-CELL
VARIABLE _APTSCB-ATTRS
VARIABLE _APTSCB-STATUS
VARIABLE _APTSCB-VISIBLE

\ Collapse the rich-terminal client's negotiation-only UNSUPPORTED status,
\ and any future status unknown to this frozen adapter ABI, into a lost
\ backend.  No PT status outside 0..3 and TOO-LARGE may escape through the
\ SCB interface.
: _APTSCB-MAP-STATUS  ( pt-status -- scb-status )
    DUP PT-S-OK = IF DROP SCB-S-OK EXIT THEN
    DUP PT-S-WOULD-BLOCK = IF DROP SCB-S-WOULD-BLOCK EXIT THEN
    DUP PT-S-INVALID = IF DROP SCB-S-INVALID EXIT THEN
    DUP PT-S-TOO-LARGE = IF DROP SCB-S-TOO-LARGE EXIT THEN
    DROP SCB-S-SESSION-LOST ;

: _APTSCB-NORMALIZE-STATUS  ( status -- scb-status )
    DUP SCB-S-TOO-LARGE U> IF DROP SCB-S-INVALID THEN ;

\ The native style, WIDE, and CONT bits 0 to 8 are the CELL-1 wire bits.
: _APTSCB-WIRE-ATTRS  ( cell -- attrs )
    CELL-ATTRS@ 511 AND ;

\ The wire form of one cell: its first scalar and, for a cluster cell of a
\ span with cluster words, its extras.  A degraded cluster shows U+FFFD
\ and keeps WIDE (APT-1-WIRE Section 11.1).
: _APTSCB-CELL-TEXT  ( cell -- )
    0 _APTSCB-EXTRAS-A ! 0 _APTSCB-EXTRAS-N !
    DUP CELL-CP-CLUSTER AND 0= IF CELL-CP@ _APTSCB-CP ! EXIT THEN
    0xFFFD _APTSCB-CP !
    _APTSCB-WORDS @ 0= IF DROP EXIT THEN
    SCR-CLUSTER@ DUP 2 < IF 2DROP EXIT THEN
    1- _APTSCB-EXTRAS-N !
    DUP L@ _APTSCB-CP ! 4 + _APTSCB-EXTRAS-A ! ;

: _APTSCB-MODE?  ( mode -- flag )
    DUP SCB-M-DELTA =
    OVER SCB-M-SNAPSHOT = OR
    SWAP SCB-M-NONE = OR ;

: _APTSCB-PUBLISHER-CELL-MODE  ( -- pt-cell-mode )
    _APTSCB-MODE @ DUP SCB-M-NONE = IF
        DROP PT-CELL-NONE EXIT
    THEN
    SCB-M-SNAPSHOT = IF PT-CELL-REPLACE ELSE PT-CELL-DELTA THEN ;

: _APTSCB-BEGIN
  ( mode cols rows span-count cell-count words peak context -- status )
    _APTSCB-ADAPTER ! _APTSCB-PEAK ! _APTSCB-WORDS !
    _APTSCB-CELLS ! _APTSCB-SPANS !
    _APTSCB-ROWS ! _APTSCB-COLS ! _APTSCB-MODE !
    _APTSCB-ADAPTER @ _APTSCB-CONTEXT-VALID? 0= IF
        SCB-S-INVALID EXIT
    THEN
    _APTSCB-MODE @ _APTSCB-MODE? 0= IF SCB-S-INVALID EXIT THEN
    _APTSCB-ADAPTER @ _APTSCB.ROUTE @ _APTSCB-ROUTE-IDLE <> IF
        SCB-S-WOULD-BLOCK EXIT
    THEN
    _APTSCB-ADAPTER @ APTSCB.SESSION @ _APTSCB-SESSION !
    _APTSCB-ADAPTER @ APTSCB.PUBLISHER @ _APTSCB-PUBLISHER !
    \ Every span must fit one payload with its tail.  Only tails can make
    \ one too large; PT checks the whole transaction.
    _APTSCB-WORDS @ IF
        _APTSCB-PEAK @ 4 * 12 +
        _APTSCB-SESSION @ PT-OUTBOUND-MAX-PAYLOAD@ U> IF
            SCB-S-TOO-LARGE EXIT
        THEN
    THEN
    _APTSCB-PUBLISHER @ 0<>
    _APTSCB-SESSION @ PT-RETAINED-AVAILABLE? AND IF
        _APTSCB-ROUTE-OUTPUT _APTSCB-ADAPTER @ _APTSCB.ROUTE !
        _APTSCB-COLS @ _APTSCB-ROWS @
        _APTSCB-SPANS @ _APTSCB-CELLS @ _APTSCB-WORDS @
        _APTSCB-PUBLISHER-CELL-MODE
        _APTSCB-PUBLISHER @ APTSCBP.CONTEXT @
        _APTSCB-PUBLISHER @ APTSCBP.BEGIN-XT @ EXECUTE
        _APTSCB-NORMALIZE-STATUS
    ELSE
        \ A retained-only request has no direct PT transaction equivalent.
        \ Refuse before pinning a route so the screen can retry the same
        \ persistent request when retained publication becomes available.
        _APTSCB-MODE @ SCB-M-NONE = IF
            SCB-S-WOULD-BLOCK EXIT
        THEN
        _APTSCB-MODE @ SCB-M-DELTA = IF
            _APTSCB-SESSION @ PT-SNAPSHOT-NEEDED? IF
                SCB-S-WOULD-BLOCK EXIT
            THEN
        THEN
        _APTSCB-ROUTE-DIRECT _APTSCB-ADAPTER @ _APTSCB.ROUTE !
        _APTSCB-MODE @ SCB-M-SNAPSHOT = IF
            _APTSCB-COLS @ _APTSCB-ROWS @
            _APTSCB-SPANS @ _APTSCB-CELLS @ _APTSCB-WORDS @
            _APTSCB-SESSION @ PT-SNAPSHOT-BEGIN
        ELSE
            _APTSCB-COLS @ _APTSCB-ROWS @
            _APTSCB-SPANS @ _APTSCB-CELLS @ _APTSCB-WORDS @
            _APTSCB-SESSION @ PT-TX-BEGIN
        THEN _APTSCB-MAP-STATUS
    THEN
    DUP SCB-S-OK <> IF
        _APTSCB-ROUTE-IDLE _APTSCB-ADAPTER @ _APTSCB.ROUTE !
    THEN ;

: _APTSCB-SPAN-BEGIN  ( -- status )
    _APTSCB-ADAPTER @ _APTSCB.ROUTE @ _APTSCB-ROUTE-DIRECT = IF
        _APTSCB-ROW @ _APTSCB-COL @ _APTSCB-N @ _APTSCB-WORDS @
        _APTSCB-SESSION @ PT-SPAN-BEGIN _APTSCB-MAP-STATUS EXIT
    THEN
    _APTSCB-ADAPTER @ _APTSCB.ROUTE @ _APTSCB-ROUTE-OUTPUT = IF
        _APTSCB-ROW @ _APTSCB-COL @ _APTSCB-N @ _APTSCB-WORDS @
        _APTSCB-PUBLISHER @ APTSCBP.CONTEXT @
        _APTSCB-PUBLISHER @ APTSCBP.SPAN-XT @ EXECUTE
        _APTSCB-NORMALIZE-STATUS EXIT
    THEN
    SCB-S-INVALID ;

: _APTSCB-WRITE-CELL  ( cell -- status )
    DUP _APTSCB-CELL ! _APTSCB-CELL-TEXT
    _APTSCB-CP @
    _APTSCB-CELL @ CELL-FG@
    _APTSCB-CELL @ CELL-BG@
    _APTSCB-CELL @ _APTSCB-WIRE-ATTRS
    _APTSCB-ADAPTER @ _APTSCB.ROUTE @ _APTSCB-ROUTE-DIRECT = IF
        _APTSCB-EXTRAS-N @ IF
            _APTSCB-EXTRAS-A @ _APTSCB-EXTRAS-N @ _APTSCB-SESSION @
            PT-CLUSTER-CELL _APTSCB-MAP-STATUS EXIT
        THEN
        _APTSCB-SESSION @ PT-CELL _APTSCB-MAP-STATUS EXIT
    THEN
    _APTSCB-EXTRAS-A @ _APTSCB-EXTRAS-N @
    _APTSCB-PUBLISHER @ APTSCBP.CONTEXT @
    _APTSCB-PUBLISHER @ APTSCBP.CELL-XT @ EXECUTE
    _APTSCB-NORMALIZE-STATUS ;

: _APTSCB-SPAN  ( cells count row col words context -- status )
    _APTSCB-ADAPTER ! _APTSCB-WORDS !
    _APTSCB-COL ! _APTSCB-ROW ! _APTSCB-N ! _APTSCB-A !
    _APTSCB-ADAPTER @ _APTSCB-CONTEXT-VALID? 0= IF
        SCB-S-INVALID EXIT
    THEN
    _APTSCB-ADAPTER @ APTSCB.SESSION @ _APTSCB-SESSION !
    _APTSCB-ADAPTER @ APTSCB.PUBLISHER @ _APTSCB-PUBLISHER !
    _APTSCB-SPAN-BEGIN DUP SCB-S-OK <> IF EXIT THEN DROP
    SCB-S-OK _APTSCB-STATUS !
    _APTSCB-N @ 0 ?DO
        _APTSCB-STATUS @ SCB-S-OK = IF
            _APTSCB-A @ I 8 * + @ _APTSCB-WRITE-CELL
            _APTSCB-STATUS !
        THEN
    LOOP
    _APTSCB-STATUS @ ;

: _APTSCB-CURSOR  ( row col visible context -- status )
    _APTSCB-ADAPTER ! _APTSCB-VISIBLE ! _APTSCB-COL ! _APTSCB-ROW !
    _APTSCB-ADAPTER @ _APTSCB-CONTEXT-VALID? 0= IF
        SCB-S-INVALID EXIT
    THEN
    _APTSCB-ADAPTER @ APTSCB.SESSION @ _APTSCB-SESSION !
    _APTSCB-ADAPTER @ APTSCB.PUBLISHER @ _APTSCB-PUBLISHER !
    _APTSCB-ADAPTER @ _APTSCB.ROUTE @ _APTSCB-ROUTE-DIRECT = IF
        _APTSCB-ROW @ _APTSCB-COL @ _APTSCB-VISIBLE @ _APTSCB-SESSION @
        PT-CURSOR _APTSCB-MAP-STATUS EXIT
    THEN
    _APTSCB-ADAPTER @ _APTSCB.ROUTE @ _APTSCB-ROUTE-OUTPUT = IF
        _APTSCB-ROW @ _APTSCB-COL @ _APTSCB-VISIBLE @
        _APTSCB-PUBLISHER @ APTSCBP.CONTEXT @
        _APTSCB-PUBLISHER @ APTSCBP.CURSOR-XT @ EXECUTE
        _APTSCB-NORMALIZE-STATUS EXIT
    THEN
    SCB-S-INVALID ;

: _APTSCB-COMMIT  ( context -- status )
    DUP _APTSCB-ADAPTER ! _APTSCB-CONTEXT-VALID? 0= IF
        SCB-S-INVALID EXIT
    THEN
    _APTSCB-ADAPTER @ APTSCB.SESSION @ _APTSCB-SESSION !
    _APTSCB-ADAPTER @ APTSCB.PUBLISHER @ _APTSCB-PUBLISHER !
    _APTSCB-ADAPTER @ _APTSCB.ROUTE @ _APTSCB-ROUTE-DIRECT = IF
        _APTSCB-SESSION @ PT-TX-COMMIT _APTSCB-MAP-STATUS _APTSCB-STATUS !
        _APTSCB-STATUS @ SCB-S-OK <> IF
            0 _APTSCB-SESSION @ PT-TX-ABORT DROP
        THEN
    ELSE
        _APTSCB-ADAPTER @ _APTSCB.ROUTE @ _APTSCB-ROUTE-OUTPUT <> IF
            SCB-S-INVALID EXIT
        THEN
        _APTSCB-PUBLISHER @ APTSCBP.CONTEXT @
        _APTSCB-PUBLISHER @ APTSCBP.COMMIT-XT @ EXECUTE
        _APTSCB-NORMALIZE-STATUS _APTSCB-STATUS !
    THEN
    _APTSCB-ROUTE-IDLE _APTSCB-ADAPTER @ _APTSCB.ROUTE !
    _APTSCB-STATUS @ ;

: _APTSCB-ABORT  ( context -- )
    DUP _APTSCB-ADAPTER ! _APTSCB-CONTEXT-VALID? 0= IF EXIT THEN
    _APTSCB-ADAPTER @ APTSCB.SESSION @ _APTSCB-SESSION !
    _APTSCB-ADAPTER @ APTSCB.PUBLISHER @ _APTSCB-PUBLISHER !
    _APTSCB-ADAPTER @ _APTSCB.ROUTE @ _APTSCB-ROUTE-DIRECT = IF
        0 _APTSCB-SESSION @ PT-TX-ABORT DROP
    ELSE
        _APTSCB-ADAPTER @ _APTSCB.ROUTE @ _APTSCB-ROUTE-OUTPUT = IF
            0 _APTSCB-PUBLISHER @ APTSCBP.CONTEXT @
            _APTSCB-PUBLISHER @ APTSCBP.ABORT-XT @ EXECUTE DROP
        THEN
    THEN
    _APTSCB-ROUTE-IDLE _APTSCB-ADAPTER @ _APTSCB.ROUTE ! ;

VARIABLE _APTSCBI-SESSION
VARIABLE _APTSCBI-ADAPTER

: _APTSCBI-STORAGE-VALID?  ( -- flag )
    _APTSCBI-SESSION @ 7 AND _APTSCBI-ADAPTER @ 7 AND OR IF 0 EXIT THEN
    _APTSCBI-SESSION @ PT-SESSION-SIZE MSPAN-NONWRAPPING? 0= IF
        0 EXIT
    THEN
    _APTSCBI-ADAPTER @ APTSCB-SIZE MSPAN-NONWRAPPING? 0= IF
        0 EXIT
    THEN
    _APTSCBI-ADAPTER @ APTSCB-SIZE _APTSCBI-SESSION @
        PT-STORAGE-DISJOINT? ;

\ APTSCB-INIT ( session adapter -- status )
\   Construct from a caller-owned initialized PT session.  No session is
\   created or started implicitly, and loading this module alone emits no
\   bytes.  Binding remains illegal until the session is ACTIVE.
: APTSCB-INIT  ( session adapter -- status )
    _APTSCBI-ADAPTER ! _APTSCBI-SESSION !
    _APTSCBI-SESSION @ 0= _APTSCBI-ADAPTER @ 0= OR IF
        SCB-S-INVALID EXIT
    THEN
    _APTSCBI-STORAGE-VALID? 0= IF SCB-S-INVALID EXIT THEN
    _APTSCBI-ADAPTER @ APTSCB-SIZE 0 FILL
    _APTSCBI-SESSION @ PT-STATE@ PT-ST-LOST = IF
        SCB-S-SESSION-LOST EXIT
    THEN
    _APTSCBI-ADAPTER @
    ['] _APTSCB-BEGIN ['] _APTSCB-SPAN ['] _APTSCB-CURSOR
    ['] _APTSCB-COMMIT ['] _APTSCB-ABORT
    _APTSCBI-ADAPTER @ SCB-INIT DUP SCB-S-OK <> IF EXIT THEN DROP
    _APTSCBI-SESSION @ _APTSCBI-ADAPTER @ APTSCB.SESSION !
    _APTSCB-MAGIC _APTSCBI-ADAPTER @ APTSCB.MAGIC !
    SCB-S-OK ;

\ APTSCB-BIND ( adapter -- status )
\   Bind only an already-live adapter.  SCR-BACKEND! forces the mandatory
\   initial replacement snapshot.
: APTSCB-BIND  ( adapter -- status )
    DUP APTSCB-VALID? 0= IF DROP SCB-S-INVALID EXIT THEN
    DUP APTSCB.SESSION @ PT-ACTIVE? 0= IF
        DROP SCB-S-SESSION-LOST EXIT
    THEN
    DUP APTSCB.SESSION @ PT-OWNS? 0= IF
        DROP SCB-S-SESSION-LOST EXIT
    THEN
    SCR-BACKEND! ;

: _APTSCB-FALLBACK  ( adapter -- )
    DUP SCR-BACKEND@ = IF DROP SCR-ANSI ELSE DROP THEN ;

: _APTSCB-PUBLISHER-STEP  ( adapter -- status )
    APTSCB.PUBLISHER @ DUP 0= IF DROP SCB-S-OK EXIT THEN
    DUP APTSCBP.CONTEXT @
    SWAP APTSCBP.STEP-XT @ EXECUTE _APTSCB-NORMALIZE-STATUS ;

VARIABLE _APTSCB-PENDING

: _APTSCB-PUBLISHER-SETTLE  ( adapter -- status pending? )
    APTSCB.PUBLISHER @ DUP 0= IF DROP SCB-S-OK 0 EXIT THEN
    DUP APTSCBP.CONTEXT @ SWAP APTSCBP.SETTLE-XT @ EXECUTE
    0<> _APTSCB-PENDING ! _APTSCB-NORMALIZE-STATUS
    _APTSCB-PENDING @ ;

\ Retained discovery deliberately follows the accepted initial CELL snapshot.
\ The publisher learns the screen's size only from an offer that reaches it,
\ and a clean screen makes none, so the handoff requests one neutral flush.
\ That offer carries the exact size and no CELL cells: the snapshot already
\ sent the CELL plane, and a cell changed since goes in the same offer as a
\ delta.  Remember only a handoff actually scheduled for this exact
\ screen/backend, not raw protocol availability.  Ineligibility therefore
\ leaves the edge pending, while reset or a CELL-only answer clears it for a
\ later epoch.
: _APTSCB-RETAINED-HANDOFF  ( adapter -- )
    DUP APTSCB.SESSION @ PT-RETAINED-AVAILABLE? 0= IF
        0 SWAP _APTSCB.RETAINED-HANDOFF ! EXIT
    THEN
    DUP _APTSCB.RETAINED-HANDOFF @ IF DROP EXIT THEN
    DUP APTSCB.PUBLISHER @ 0= IF DROP EXIT THEN
    DUP SCR-BACKEND@ <> IF DROP EXIT THEN
    DUP _APTSCB.ROUTE @ _APTSCB-ROUTE-IDLE <> IF DROP EXIT THEN
    SCR-REQUEST-FLUSH
    -1 SWAP _APTSCB.RETAINED-HANDOFF ! ;

\ Every observed ANSI transition is also the neutral publisher-retirement
\ boundary.  SETTLE is best-effort here: PT has already released its wire
\ authority, so the callback may only quarantine publisher-local state.
: _APTSCB-ANSI-RETIRE  ( adapter -- status )
    PT-STREAM-OWNED? IF DROP SCB-S-WOULD-BLOCK EXIT THEN
    DUP _APTSCB-PUBLISHER-SETTLE 2DROP
    0 OVER _APTSCB.RETAINED-HANDOFF !
    _APTSCB-ROUTE-IDLE OVER _APTSCB.ROUTE !
    _APTSCB-FALLBACK
    SCB-S-OK ;

\ APTSCB-SERVICE ( adapter -- status )
\   Advance the separate PT service outside paint.  Call this before input
\   dispatch and before SCR-FLUSH?.  A soft reset forces a snapshot.  ANSI is
\   rebound only after PT reports its synchronized ANSI state; structural
\   SESSION-LOST retains the binary backend and must await an external reset.
: APTSCB-SERVICE  ( adapter -- status )
    DUP APTSCB-VALID? 0= IF DROP SCB-S-INVALID EXIT THEN
    DUP _APTSCB-ADAPTER !
    APTSCB.SESSION @ DUP _APTSCB-SESSION !
    DUP PT-STATE@ PT-ST-ANSI = IF
        DROP
        _APTSCB-ADAPTER @ _APTSCB-ANSI-RETIRE EXIT
    THEN
    DUP PT-STATE@ PT-ST-LOST = IF DROP SCB-S-SESSION-LOST EXIT THEN
    DUP PT-OWNS? 0= IF DROP SCB-S-SESSION-LOST EXIT THEN
    PT-SERVICE _APTSCB-MAP-STATUS _APTSCB-STATUS !
    _APTSCB-SESSION @ PT-STATE@ PT-ST-ANSI = IF
        _APTSCB-ADAPTER @ _APTSCB-ANSI-RETIRE EXIT
    THEN
    _APTSCB-SESSION @ PT-STATE@ PT-ST-LOST = IF
        SCB-S-SESSION-LOST EXIT
    THEN
    _APTSCB-SESSION @ PT-STATE@ PT-ST-CLOSING = IF
        SCB-S-WOULD-BLOCK EXIT
    THEN
    _APTSCB-STATUS @ DUP SCB-S-SESSION-LOST =
    SWAP SCB-S-INVALID = OR IF _APTSCB-STATUS @ EXIT THEN
    \ PT-ACTIVE? includes the pre-CLOSING writer barrier.  Automatic sequence
    \ exhaustion may latch that barrier while the underlying state is still
    \ ACTIVE, and no ordinary publisher STEP is admitted past it.
    _APTSCB-SESSION @ PT-ACTIVE? 0= IF SCB-S-WOULD-BLOCK EXIT THEN
    _APTSCB-ADAPTER @ _APTSCB-RETAINED-HANDOFF
    _APTSCB-ADAPTER @ _APTSCB-PUBLISHER-STEP
    DUP SCB-S-OK <> IF EXIT THEN DROP
    \ PT needs a complete snapshot after opening, a soft reset or a resize.
    \ A committed snapshot answers that need until its result arrives, so
    \ force one only while PT admits work: forcing in that gap would send
    \ the whole screen a second time once the first succeeded.
    _APTSCB-SESSION @ PT-SNAPSHOT-NEEDED? IF
        _APTSCB-SESSION @ PT-RESULT-BUSY? 0= IF
            _APTSCB-ADAPTER @ SCR-BACKEND@ = IF SCR-FORCE THEN
        THEN
    THEN
    _APTSCB-STATUS @ SCB-S-WOULD-BLOCK = IF SCB-S-WOULD-BLOCK EXIT THEN
    _APTSCB-STATUS @ SCB-S-OK = IF SCB-S-OK EXIT THEN
    _APTSCB-STATUS @ SCB-S-INVALID = IF SCB-S-INVALID EXIT THEN
    SCB-S-SESSION-LOST ;

\ APTSCB-PENDING? ( adapter -- flag )
\   Read-only: true while the next APTSCB-SERVICE has PT or publisher work
\   that no input interrupt announces.  Screen output it would schedule is
\   already visible through SCR-DIRTY?.  A malformed adapter reports work so
\   the next service surfaces its error.
: APTSCB-PENDING?  ( adapter -- flag )
    DUP APTSCB-VALID? 0= IF DROP TRUE EXIT THEN
    DUP APTSCB.SESSION @ PT-SERVICE-PENDING? IF DROP TRUE EXIT THEN
    APTSCB.PUBLISHER @ ?DUP 0= IF FALSE EXIT THEN
    DUP APTSCBP.CONTEXT @ SWAP APTSCBP.PENDING-XT @ EXECUTE 0<> ;

VARIABLE _APTSCBC-REASON

\ APTSCB-CLOSE-STEP ( reason adapter -- status )
\   The single synchronized-close primitive: latch PT's finite close bound,
\ service its pending path, then settle only an already-admitted publisher
\ result.  A later service publishes CLOSE once that authority clears.  While
\ PT remains CLOSING this word pumps transport only; after service proves ANSI,
\ one final settlement retires engine-local state before fallback.
: APTSCB-CLOSE-STEP  ( reason adapter -- status )
    _APTSCB-ADAPTER ! _APTSCBC-REASON !
    _APTSCB-ADAPTER @ APTSCB-VALID? 0= IF SCB-S-INVALID EXIT THEN
    _APTSCB-ADAPTER @ APTSCB.SESSION @ _APTSCB-SESSION !
    _APTSCB-SESSION @ PT-STATE@ PT-ST-ANSI = IF
        _APTSCB-ADAPTER @ _APTSCB-ANSI-RETIRE EXIT
    THEN
    _APTSCB-SESSION @ PT-STATE@ PT-ST-LOST = IF
        SCB-S-SESSION-LOST EXIT
    THEN
    _APTSCB-SESSION @ PT-OWNS? 0= IF SCB-S-SESSION-LOST EXIT THEN
    _APTSCB-SESSION @ PT-STATE@ PT-ST-CLOSING = IF
        _APTSCB-SESSION @ PT-SERVICE _APTSCB-MAP-STATUS _APTSCB-STATUS !
        _APTSCB-SESSION @ PT-STATE@ PT-ST-ANSI = IF
            _APTSCB-ADAPTER @ _APTSCB-ANSI-RETIRE EXIT
        THEN
        _APTSCB-SESSION @ PT-STATE@ PT-ST-LOST = IF
            SCB-S-SESSION-LOST EXIT
        THEN
        _APTSCB-STATUS @ DUP SCB-S-SESSION-LOST =
        SWAP SCB-S-INVALID = OR IF _APTSCB-STATUS @ EXIT THEN
        SCB-S-WOULD-BLOCK EXIT
    THEN
    \ Latch PT's immutable close reason and deadline before service can emit
    \ ordinary CREDIT/discovery work.  A published CLOSE moves directly to
    \ the transport-only branch; an outstanding result leaves PT ACTIVE with
    \ its internal close-pending admission barrier set.
    _APTSCBC-REASON @ _APTSCB-SESSION @ PT-CLOSE
        _APTSCB-MAP-STATUS _APTSCB-STATUS !
    _APTSCB-SESSION @ PT-STATE@ PT-ST-ANSI = IF
        _APTSCB-ADAPTER @ _APTSCB-ANSI-RETIRE EXIT
    THEN
    _APTSCB-SESSION @ PT-STATE@ PT-ST-LOST = IF
        SCB-S-SESSION-LOST EXIT
    THEN
    _APTSCB-SESSION @ PT-STATE@ PT-ST-CLOSING = IF
        _APTSCB-ROUTE-IDLE _APTSCB-ADAPTER @ _APTSCB.ROUTE !
        SCB-S-OK EXIT
    THEN
    _APTSCB-STATUS @ DUP SCB-S-SESSION-LOST =
    SWAP SCB-S-INVALID = OR IF _APTSCB-STATUS @ EXIT THEN

    _APTSCB-SESSION @ PT-SERVICE _APTSCB-MAP-STATUS _APTSCB-STATUS !
    _APTSCB-SESSION @ PT-STATE@ PT-ST-ANSI = IF
        _APTSCB-ADAPTER @ _APTSCB-ANSI-RETIRE EXIT
    THEN
    _APTSCB-SESSION @ PT-STATE@ PT-ST-LOST = IF
        SCB-S-SESSION-LOST EXIT
    THEN
    _APTSCB-SESSION @ PT-STATE@ PT-ST-CLOSING = IF
        _APTSCB-ROUTE-IDLE _APTSCB-ADAPTER @ _APTSCB.ROUTE !
        SCB-S-WOULD-BLOCK EXIT
    THEN
    _APTSCB-STATUS @ DUP SCB-S-SESSION-LOST =
    SWAP SCB-S-INVALID = OR IF _APTSCB-STATUS @ EXIT THEN
    _APTSCB-ADAPTER @ _APTSCB-PUBLISHER-SETTLE 2DROP
    SCB-S-WOULD-BLOCK ;
