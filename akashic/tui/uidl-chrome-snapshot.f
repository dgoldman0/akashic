\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  uidl-chrome-snapshot.f -- UIDL structural chrome snapshot
\ =====================================================================
\
\  One coherent UIDL-TUI observation describes the visible, unclipped
\  structural chrome elements of the current UIDL document -- <scroll>
\  tracks, <split> dividers, and standalone <separator> rules (excluding
\  menu separators) -- as pointer-free 112-byte descriptors in strictly
\  increasing UIDL source-index order.
\
\  Capture holds no state between calls, so its caller describes afresh
\  whenever a draw completes.  Partially clipped or zero-extent chrome
\  elements are omitted cleanly so residual CELL projection keeps them.
\
\  UCHSN-CAPTURE ( descriptors-a descriptors-u -- count status )
\
\  Prefix: UCHSN- (public), _UCHSN- (private).

PROVIDED akashic-tui-uidl-chrome-snapshot

REQUIRE uidl-tui.f
REQUIRE ../utils/memory-span.f

0 CONSTANT UCHSN-S-OK
1 CONSTANT UCHSN-S-CAPACITY
2 CONSTANT UCHSN-S-UNAVAILABLE
3 CONSTANT UCHSN-S-INVALID

: UCHSN-STATUS-VALID?  ( status -- flag )  4 U< ;

1 CONSTANT UCHSN-SOURCE-UIDL

1 CONSTANT UCHSN-K-SCROLLBAR
2 CONSTANT UCHSN-K-DIVIDER

1 CONSTANT UCHSN-F-HORIZONTAL
2 CONSTANT UCHSN-F-EMPHASIZED

\ Descriptor fields are native cells and contain no pointer.
\
\   +0   source kind (UCHSN-SOURCE-UIDL)
\   +8   UIDL pool source index
\   +16  chrome kind (UCHSN-K-SCROLLBAR | UCHSN-K-DIVIDER)
\   +24  caller's document token (0 from capture; set via UCHSN-DOCUMENT!)
\   +32  screen row of the chrome rectangle
\   +40  screen column
\   +48  height in cells
\   +56  width in cells
\   +64  resolved UIDL paint z
\   +72  flags (bit 0 = horizontal, bit 1 = focused/emphasized)
\   +80  scrollbar total extent (0 for divider)
\   +88  scrollbar scroll offset (0 for divider)
\   +96  scrollbar visible extent (0 for divider)
\   +104 reserved (0)

: _UCHSN-D.SOURCE    ( d -- a )       ;
: _UCHSN-D.INDEX     ( d -- a )   8 + ;
: _UCHSN-D.KIND      ( d -- a )  16 + ;
: _UCHSN-D.DOCUMENT  ( d -- a )  24 + ;
: _UCHSN-D.ROW       ( d -- a )  32 + ;
: _UCHSN-D.COLUMN    ( d -- a )  40 + ;
: _UCHSN-D.HEIGHT    ( d -- a )  48 + ;
: _UCHSN-D.WIDTH     ( d -- a )  56 + ;
: _UCHSN-D.Z         ( d -- a )  64 + ;
: _UCHSN-D.FLAGS     ( d -- a )  72 + ;
: _UCHSN-D.TOTAL     ( d -- a )  80 + ;
: _UCHSN-D.OFFSET    ( d -- a )  88 + ;
: _UCHSN-D.VISIBLE   ( d -- a )  96 + ;
: _UCHSN-D.RESERVED  ( d -- a ) 104 + ;

112 CONSTANT UCHSN-DESCRIPTOR-SIZE

: UCHSN-DESCRIPTOR-BYTES  ( -- bytes )  UCHSN-DESCRIPTOR-SIZE ;
: UCHSN-SOURCE@       ( d -- source )  _UCHSN-D.SOURCE @ ;
: UCHSN-SOURCE-INDEX@ ( d -- index )   _UCHSN-D.INDEX @ ;
: UCHSN-KIND@         ( d -- kind )    _UCHSN-D.KIND @ ;
: UCHSN-DOCUMENT@     ( d -- token )   _UCHSN-D.DOCUMENT @ ;
: UCHSN-DOCUMENT!     ( token d -- )   _UCHSN-D.DOCUMENT ! ;
: UCHSN-ROW@          ( d -- row )     _UCHSN-D.ROW @ ;
: UCHSN-COLUMN@       ( d -- col )     _UCHSN-D.COLUMN @ ;
: UCHSN-HEIGHT@       ( d -- rows )    _UCHSN-D.HEIGHT @ ;
: UCHSN-WIDTH@        ( d -- cols )    _UCHSN-D.WIDTH @ ;
: UCHSN-Z@            ( d -- z )       _UCHSN-D.Z @ ;
: UCHSN-FLAGS@        ( d -- flags )   _UCHSN-D.FLAGS @ ;
: UCHSN-TOTAL@        ( d -- total )   _UCHSN-D.TOTAL @ ;
: UCHSN-OFFSET@       ( d -- offset )  _UCHSN-D.OFFSET @ ;
: UCHSN-VISIBLE@      ( d -- vis )     _UCHSN-D.VISIBLE @ ;

CREATE _UCHSN-OWNED-START

VARIABLE _UCHSN-A
VARIABLE _UCHSN-U
VARIABLE _UCHSN-CAP
VARIABLE _UCHSN-COUNT
VARIABLE _UCHSN-STATUS
VARIABLE _UCHSN-PRIOR
VARIABLE _UCHSN-HAVE-PRIOR
VARIABLE _UCHSN-OWNED-LIMIT

VARIABLE _UCHSN-V-INDEX
VARIABLE _UCHSN-V-KIND
VARIABLE _UCHSN-V-RESOLVED
VARIABLE _UCHSN-V-D
VARIABLE _UCHSN-V-ROW
VARIABLE _UCHSN-V-COL
VARIABLE _UCHSN-V-H
VARIABLE _UCHSN-V-W

: _UCHSN-OPTIONAL-SPAN?  ( a u -- flag )
    DUP 0< IF 2DROP 0 EXIT THEN
    DUP 0= IF DROP 0= EXIT THEN
    OVER 0< IF 2DROP 0 EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    OVER 7 AND IF 2DROP 0 EXIT THEN
    MSPAN-NONWRAPPING? ;

: UCHSN-STORAGE-DISJOINT?  ( a u -- flag )
    2DUP _UCHSN-OPTIONAL-SPAN? 0= IF 2DROP 0 EXIT THEN
    DUP 0= IF 2DROP -1 EXIT THEN
    _UCHSN-OWNED-LIMIT @ DUP _UCHSN-OWNED-START U< IF
        DROP 2DROP 0 EXIT
    THEN
    _UCHSN-OWNED-START - >R
    2DUP _UCHSN-OWNED-START R> MSPAN-OVERLAP? 0= NIP NIP ;

: _UCHSN-SET  ( status -- )
    _UCHSN-STATUS @ UCHSN-S-OK = IF _UCHSN-STATUS ! ELSE DROP THEN ;

: _UCHSN-VISITOR  ( source-index kind resolved-a resolved-u -- )
    DROP _UCHSN-V-RESOLVED ! _UCHSN-V-KIND ! _UCHSN-V-INDEX !
    _UCHSN-STATUS @ DUP UCHSN-S-OK <> SWAP UCHSN-S-CAPACITY <> AND IF
        EXIT
    THEN
    _UCHSN-HAVE-PRIOR @ IF
        _UCHSN-PRIOR @ _UCHSN-V-INDEX @ U< 0= IF
            UCHSN-S-INVALID _UCHSN-STATUS ! EXIT
        THEN
    THEN
    _UCHSN-V-INDEX @ _UCHSN-PRIOR !
    -1 _UCHSN-HAVE-PRIOR !
    _UTUI-CHROME-GEOMETRY 0= IF 2DROP 2DROP EXIT THEN
    _UCHSN-V-W ! _UCHSN-V-H ! _UCHSN-V-COL ! _UCHSN-V-ROW !
    _UCHSN-STATUS @ UCHSN-S-CAPACITY = IF
        1 _UCHSN-COUNT +! EXIT
    THEN
    _UCHSN-COUNT @ _UCHSN-CAP @ U< 0= IF
        UCHSN-S-CAPACITY _UCHSN-SET
        1 _UCHSN-COUNT +! EXIT
    THEN
    _UCHSN-COUNT @ UCHSN-DESCRIPTOR-SIZE * _UCHSN-A @ +
        DUP _UCHSN-V-D ! UCHSN-DESCRIPTOR-SIZE 0 FILL
    UCHSN-SOURCE-UIDL _UCHSN-V-D @ _UCHSN-D.SOURCE !
    _UCHSN-V-INDEX @ _UCHSN-V-D @ _UCHSN-D.INDEX !
    _UCHSN-V-KIND @ _UCHSN-V-D @ _UCHSN-D.KIND !
    _UCHSN-V-ROW @ _UCHSN-V-D @ _UCHSN-D.ROW !
    _UCHSN-V-COL @ _UCHSN-V-D @ _UCHSN-D.COLUMN !
    _UCHSN-V-H @ _UCHSN-V-D @ _UCHSN-D.HEIGHT !
    _UCHSN-V-W @ _UCHSN-V-D @ _UCHSN-D.WIDTH !
    _UCHSN-V-RESOLVED @ 64 + @ _UCHSN-V-D @ _UCHSN-D.Z !
    _UTUI-CHROME-INFO
    _UCHSN-V-D @ _UCHSN-D.VISIBLE !
    _UCHSN-V-D @ _UCHSN-D.OFFSET !
    _UCHSN-V-D @ _UCHSN-D.TOTAL !
    _UCHSN-V-D @ _UCHSN-D.FLAGS !
    1 _UCHSN-COUNT +! ;

: _UCHSN-MAP  ( mc-status -- )
    DUP _UTUI-MC-S-OK = IF DROP EXIT THEN
    _UTUI-MC-S-UNAVAILABLE = IF UCHSN-S-UNAVAILABLE ELSE UCHSN-S-INVALID THEN
    _UCHSN-SET ;

: _UCHSN-CAPTURE-BODY  ( -- count status )
    _UCHSN-U @ IF
        _UCHSN-A @ _UCHSN-U @ _UTUI-STORAGE-DISJOINT-BODY? 0= IF
            0 UCHSN-S-INVALID EXIT
        THEN
    THEN
    ['] _UCHSN-VISITOR _UTUI-CHROME-EACH-PREFLIGHTED _UCHSN-MAP
    _UCHSN-STATUS @ UCHSN-S-OK <> IF
        _UCHSN-U @ IF _UCHSN-A @ _UCHSN-U @ 0 FILL THEN
    THEN
    _UCHSN-STATUS @ UCHSN-S-INVALID = IF 0 ELSE _UCHSN-COUNT @ THEN
    _UCHSN-STATUS @ ;

: _UCHSN-CAPTURE-CALL  ( -- count status )
    ['] _UCHSN-CAPTURE-BODY UTUI-RESOLVED-OBSERVE ;

: _UCHSN-SCRUB  ( -- )
    0 _UCHSN-A ! 0 _UCHSN-U ! 0 _UCHSN-CAP !
    0 _UCHSN-COUNT ! 0 _UCHSN-STATUS !
    0 _UCHSN-PRIOR ! 0 _UCHSN-HAVE-PRIOR !
    0 _UCHSN-V-INDEX ! 0 _UCHSN-V-KIND ! 0 _UCHSN-V-RESOLVED !
    0 _UCHSN-V-D ! 0 _UCHSN-V-ROW ! 0 _UCHSN-V-COL !
    0 _UCHSN-V-H ! 0 _UCHSN-V-W ! ;

\ UCHSN-CAPTURE ( descriptors-a descriptors-u -- count status )
\   Describe every visible, unclipped structural chrome element of the
\   current UIDL document.  CAPACITY returns the count needed and clears
\   any written output; INVALID leaves output untouched.
: UCHSN-CAPTURE  ( descriptors-a descriptors-u -- count status )
    2DUP UCHSN-STORAGE-DISJOINT? 0= IF 2DROP 0 UCHSN-S-INVALID EXIT THEN
    DUP UCHSN-DESCRIPTOR-SIZE MOD IF 2DROP 0 UCHSN-S-INVALID EXIT THEN
    _UCHSN-SCRUB
    DUP _UCHSN-U ! UCHSN-DESCRIPTOR-SIZE / _UCHSN-CAP !
    _UCHSN-A !
    UCHSN-S-OK _UCHSN-STATUS !
    ['] _UCHSN-CAPTURE-CALL CATCH ?DUP IF
        DROP 0 UCHSN-S-INVALID
    THEN
    _UCHSN-SCRUB ;

CREATE _UCHSN-OWNED-END
_UCHSN-OWNED-END _UCHSN-OWNED-LIMIT !
