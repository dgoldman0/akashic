\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  text-grid.f -- Canonical renderer-neutral logical text grid widget
\ =====================================================================
\
\  A TEXT_GRID uses one already-packed, deeply validated USCOL entry as its
\  ordinary model.  CELL drawing, keyboard selection, and rich observation
\  all read that same borrowed entry.  The caller owns the entry bytes and
\  must keep them stable while bound; TGRID never owns or frees them.
\
\  Descriptor (96 bytes):
\    +0..+32  common widget header
\    +40      bound USCOL TEXT_GRID entry, or 0
\    +48      exact entry bytes
\    +56      selection callback ( item-key widget -- ), or 0
\    +64      nonzero allocation-lifetime instance token
\    +72      scroll callback ( steps widget -- ), or 0
\    +80      right text inset for data items, initially 0
\    +88      fill the entire selected data rectangle, initially false
\
\  Prefix: TGRID- (public), _TGRID- (private)
\ =====================================================================

PROVIDED akashic-tui-text-grid

REQUIRE ../widget.f
REQUIRE ../draw.f
REQUIRE ../keys.f
REQUIRE ../semantic-collections.f
REQUIRE ../../text/text-row.f
REQUIRE ../../utils/memory-span.f

CREATE _TGRID-OWNED-START
VARIABLE _TGRID-OWNED-LIMIT
0 _TGRID-OWNED-LIMIT !

40 CONSTANT _TGRID-O-MODEL-A
48 CONSTANT _TGRID-O-MODEL-U
56 CONSTANT _TGRID-O-ON-SELECT
64 CONSTANT _TGRID-O-INSTANCE
72 CONSTANT _TGRID-O-ON-SCROLL
80 CONSTANT _TGRID-O-CELL-INSET
88 CONSTANT _TGRID-O-FILL-SELECTION
96 CONSTANT _TGRID-DESC-SIZE

\ Stable execution tokens let exact canonical-widget checks exist before the
\ mutually recursive draw/state helpers are installed below.
DEFER _TGRID-DRAW
DEFER _TGRID-HANDLE

VARIABLE _TGRID-NEXT-INSTANCE
VARIABLE _TGRID-NEW-INSTANCE
0 _TGRID-NEXT-INSTANCE !
0 _TGRID-NEW-INSTANCE !

: _TGRID-CLAIM-INSTANCE  ( -- token )
    _TGRID-NEXT-INSTANCE @ DUP -1 =
        IF DROP 1 ELSE 1+ DUP 0= IF DROP 1 THEN THEN
    DUP _TGRID-NEXT-INSTANCE ! ;

: _TGRID-SPAN?  ( address bytes -- flag )
    DUP 0< IF 2DROP 0 EXIT THEN
    DUP 0= IF DROP 0= EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    MSPAN-NONWRAPPING? ;

\ TGRID-GENUINE? ( widget -- flag )
\   A live text grid this module made: its type, draw and handle words,
\   identity and region.  Pure and deliberately unguarded, so that UIDL and
\   the snapshots can check a mounted widget before they read it.
: TGRID-GENUINE?  ( widget -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP 7 AND IF DROP 0 EXIT THEN
    DUP _TGRID-DESC-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP _WDG-O-TYPE + @ WDG-T-TEXTGRID <> IF DROP 0 EXIT THEN
    DUP _WDG-O-DRAW-XT + @ ['] _TGRID-DRAW <> IF DROP 0 EXIT THEN
    DUP _WDG-O-HANDLE-XT + @ ['] _TGRID-HANDLE <> IF DROP 0 EXIT THEN
    DUP _TGRID-O-INSTANCE + @ 0= IF DROP 0 EXIT THEN
    WDG-REGION DUP 0= IF DROP 0 EXIT THEN
    DUP 7 AND IF DROP 0 EXIT THEN
    RGN-SIZE MSPAN-NONWRAPPING? ;

\ =====================================================================
\  Module and live-widget storage authority
\ =====================================================================

\ Pure and deliberately unguarded.  Higher layers call this before allowing
\ a caller bank to alias any mutable TGRID scratch or the optional guard.
: TGRID-STORAGE-DISJOINT?  ( address bytes -- flag )
    DUP 0< IF 2DROP 0 EXIT THEN
    DUP 0= IF DROP 0= EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP 0 EXIT THEN
    _TGRID-OWNED-LIMIT @ DUP _TGRID-OWNED-START U< IF
        DROP 2DROP 0 EXIT
    THEN
    _TGRID-OWNED-START - >R
    _TGRID-OWNED-START R> MSPAN-OVERLAP? 0= ;

VARIABLE _TGRID-SD-A
VARIABLE _TGRID-SD-U
VARIABLE _TGRID-SD-W

: TGRID-TEXT-GRID-STORAGE-DISJOINT?  ( address bytes widget -- flag )
    >R
    2DUP TGRID-STORAGE-DISJOINT? 0= IF 2DROP R> DROP 0 EXIT THEN
    _TGRID-SD-U ! _TGRID-SD-A ! R> _TGRID-SD-W !
    _TGRID-SD-W @ TGRID-GENUINE? 0= IF 0 EXIT THEN
    _TGRID-SD-A @ _TGRID-SD-U @
        _TGRID-SD-W @ _TGRID-DESC-SIZE MSPAN-OVERLAP? IF 0 EXIT THEN
    _TGRID-SD-W @ WDG-REGION ?DUP IF
        _TGRID-SD-A @ _TGRID-SD-U @ ROT RGN-SIZE
            MSPAN-OVERLAP? IF 0 EXIT THEN
    THEN
    _TGRID-SD-W @ _TGRID-O-MODEL-A + @ ?DUP IF
        _TGRID-SD-A @ _TGRID-SD-U @ ROT
        _TGRID-SD-W @ _TGRID-O-MODEL-U + @
            MSPAN-OVERLAP? IF 0 EXIT THEN
    THEN
    -1 ;

\ =====================================================================
\  Bound model helpers
\ =====================================================================

VARIABLE _TGRID-W
VARIABLE _TGRID-MODEL
VARIABLE _TGRID-CURSOR
VARIABLE _TGRID-ITEM
VARIABLE _TGRID-I

: _TGRID-BOUND?  ( widget -- flag )
    DUP TGRID-GENUINE? 0= IF DROP 0 EXIT THEN
    DUP _TGRID-O-MODEL-A + @ DUP 0= IF 2DROP 0 EXIT THEN
    SWAP _TGRID-O-MODEL-U + @ _TGRID-SPAN? ;

: _TGRID-AVAILABLE-DATA?  ( item -- flag )
    DUP USCOL-ITEM-ROLE@ USCOL-GRID-DATA-ROLE?
    SWAP USCOL-ITEM-STATE@ USCOL-ITEM-UNAVAILABLE AND 0= AND ;

VARIABLE _TGRID-FIND-KEY

: _TGRID-FIND-IN-MODEL  ( key model -- item|0 )
    _TGRID-MODEL ! _TGRID-FIND-KEY !
    _TGRID-MODEL @ USCOL-TEXT-FIRST _TGRID-CURSOR !
    0 _TGRID-I !
    BEGIN _TGRID-I @ _TGRID-MODEL @ USCOL-TEXT-ITEM-COUNT@ U< WHILE
        _TGRID-CURSOR @ DUP USCOL-ITEM-KEY@ _TGRID-FIND-KEY @ = IF EXIT THEN
        USCOL-ITEM-NEXT _TGRID-CURSOR !
        1 _TGRID-I +!
    REPEAT
    0 ;

: _TGRID-FIND-ITEM  ( key widget -- item|0 )
    _TGRID-W !
    _TGRID-W @ _TGRID-BOUND? 0= IF DROP 0 EXIT THEN
    _TGRID-W @ _TGRID-O-MODEL-A + @ _TGRID-FIND-IN-MODEL ;

: _TGRID-MODEL-PRIMARY-AVAILABLE?  ( model -- flag )
    DUP USCOL-TEXT-PRIMARY-KEY@ DUP 0= IF
        2DROP -1 EXIT
    THEN
    SWAP _TGRID-FIND-IN-MODEL DUP 0= IF EXIT THEN
    _TGRID-AVAILABLE-DATA? ;

\ =====================================================================
\  Constructor, binding, and ordinary public state
\ =====================================================================

VARIABLE _TGRID-B-ENTRY
VARIABLE _TGRID-B-U
VARIABLE _TGRID-B-WORK
VARIABLE _TGRID-B-WORK-U
VARIABLE _TGRID-B-SUMMARY
VARIABLE _TGRID-B-WIDGET

: _TGRID-BIND-PREFLIGHT?  ( entry bytes work-a work-u summary widget -- flag )
    5 PICK 5 PICK TGRID-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    3 PICK 3 PICK TGRID-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    1 PICK USCOL-SUMMARY-SIZE TGRID-STORAGE-DISJOINT? 0=
        IF 0 EXIT THEN
    5 PICK 5 PICK USCOL-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    3 PICK 3 PICK USCOL-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    1 PICK USCOL-SUMMARY-SIZE USCOL-STORAGE-DISJOINT? 0=
        IF 0 EXIT THEN
    5 PICK 5 PICK 2 PICK TGRID-TEXT-GRID-STORAGE-DISJOINT? 0=
        IF 0 EXIT THEN
    3 PICK 3 PICK 2 PICK TGRID-TEXT-GRID-STORAGE-DISJOINT? 0=
        IF 0 EXIT THEN
    1 PICK USCOL-SUMMARY-SIZE 2 PICK
        TGRID-TEXT-GRID-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    -1 ;

: TGRID-NEW  ( rgn -- widget )
    DUP 0= ABORT" TGRID-NEW: region"
    DUP 7 AND ABORT" TGRID-NEW: region alignment"
    DUP RGN-SIZE MSPAN-NONWRAPPING? 0= ABORT" TGRID-NEW: region span"
    _TGRID-CLAIM-INSTANCE _TGRID-NEW-INSTANCE !
    _TGRID-DESC-SIZE ALLOCATE 0<> ABORT" TGRID-NEW: alloc"
    WDG-T-TEXTGRID OVER _WDG-O-TYPE + !
    SWAP OVER _WDG-O-REGION + !
    ['] _TGRID-DRAW OVER _WDG-O-DRAW-XT + !
    ['] _TGRID-HANDLE OVER _WDG-O-HANDLE-XT + !
    WDG-F-VISIBLE WDG-F-DIRTY OR OVER _WDG-O-FLAGS + !
    0 OVER _TGRID-O-MODEL-A + !
    0 OVER _TGRID-O-MODEL-U + !
    0 OVER _TGRID-O-ON-SELECT + !
    _TGRID-NEW-INSTANCE @ OVER _TGRID-O-INSTANCE + !
    0 OVER _TGRID-O-ON-SCROLL + !
    0 OVER _TGRID-O-CELL-INSET + !
    0 OVER _TGRID-O-FILL-SELECTION + !
    0 _TGRID-NEW-INSTANCE ! ;

: TGRID-BIND  ( entry bytes work-a work-u summary widget -- status )
    _TGRID-BIND-PREFLIGHT? 0= IF
        2DROP 2DROP 2DROP USCOL-S-INVALID EXIT
    THEN
    _TGRID-B-WIDGET ! _TGRID-B-SUMMARY !
    _TGRID-B-WORK-U ! _TGRID-B-WORK ! _TGRID-B-U ! _TGRID-B-ENTRY !
    _TGRID-B-WIDGET @ TGRID-GENUINE? 0= IF USCOL-S-INVALID EXIT THEN
    _TGRID-B-ENTRY @ _TGRID-B-U @ _TGRID-SPAN? 0= IF
        USCOL-S-INVALID EXIT
    THEN
    _TGRID-B-ENTRY @ 7 AND IF USCOL-S-INVALID EXIT THEN
    _TGRID-B-WORK @ _TGRID-B-WORK-U @ _TGRID-SPAN? 0= IF
        USCOL-S-INVALID EXIT
    THEN
    _TGRID-B-WORK-U @ IF
        _TGRID-B-WORK @ 7 AND IF USCOL-S-INVALID EXIT THEN
    THEN
    _TGRID-B-SUMMARY @ DUP 0= IF DROP USCOL-S-INVALID EXIT THEN
    DUP 7 AND IF DROP USCOL-S-INVALID EXIT THEN
    USCOL-SUMMARY-SIZE MSPAN-NONWRAPPING? 0= IF USCOL-S-INVALID EXIT THEN
    _TGRID-B-ENTRY @ _TGRID-B-U @
        _TGRID-B-WIDGET @ _TGRID-DESC-SIZE MSPAN-OVERLAP? IF
        USCOL-S-INVALID EXIT
    THEN
    _TGRID-B-ENTRY @ _TGRID-B-U @
        _TGRID-B-WIDGET @ WDG-REGION RGN-SIZE MSPAN-OVERLAP? IF
        USCOL-S-INVALID EXIT
    THEN
    _TGRID-B-ENTRY @ _TGRID-B-U @
        _TGRID-B-WORK @ _TGRID-B-WORK-U @ MSPAN-OVERLAP? IF
        USCOL-S-INVALID EXIT
    THEN
    _TGRID-B-ENTRY @ _TGRID-B-U @
        _TGRID-B-SUMMARY @ USCOL-SUMMARY-SIZE MSPAN-OVERLAP? IF
        USCOL-S-INVALID EXIT
    THEN
    _TGRID-B-WORK @ _TGRID-B-WORK-U @
        _TGRID-B-SUMMARY @ USCOL-SUMMARY-SIZE MSPAN-OVERLAP? IF
        USCOL-S-INVALID EXIT
    THEN
    _TGRID-B-ENTRY @ _TGRID-B-U @
        _TGRID-B-WORK @ _TGRID-B-WORK-U @ _TGRID-B-SUMMARY @
        USCOL-ENTRY-VALIDATE
    DUP USCOL-S-OK <> IF EXIT THEN DROP
    _TGRID-B-SUMMARY @ USCOL-SUMMARY-FAMILY@
        USCOL-F-TEXT-GRID <> IF USCOL-S-INVALID EXIT THEN
    _TGRID-B-ENTRY @ USCOL-TEXT-FLAGS@
        USCOL-CONTENT-READ-ONLY AND 0= IF USCOL-S-INVALID EXIT THEN
    _TGRID-B-ENTRY @ USCOL-ROOT-ROW@ IF USCOL-S-INVALID EXIT THEN
    _TGRID-B-ENTRY @ USCOL-ROOT-COLUMN@ IF USCOL-S-INVALID EXIT THEN
    _TGRID-B-ENTRY @ USCOL-ROOT-HEIGHT@
        _TGRID-B-WIDGET @ WDG-REGION RGN-H <> IF USCOL-S-INVALID EXIT THEN
    _TGRID-B-ENTRY @ USCOL-ROOT-WIDTH@
        _TGRID-B-WIDGET @ WDG-REGION RGN-W <> IF USCOL-S-INVALID EXIT THEN
    _TGRID-B-ENTRY @ _TGRID-MODEL-PRIMARY-AVAILABLE? 0= IF
        USCOL-S-INVALID EXIT
    THEN
    _TGRID-B-ENTRY @ _TGRID-B-WIDGET @ _TGRID-O-MODEL-A + !
    _TGRID-B-U @ _TGRID-B-WIDGET @ _TGRID-O-MODEL-U + !
    _TGRID-B-WIDGET @ WDG-DIRTY
    USCOL-S-OK ;

: TGRID-SELECTED@  ( widget -- item-key )
    DUP _TGRID-BOUND? 0= IF DROP 0 EXIT THEN
    _TGRID-O-MODEL-A + @ USCOL-TEXT-PRIMARY-KEY@ ;

VARIABLE _TGRID-S-KEY
VARIABLE _TGRID-S-WIDGET

: _TGRID-SELECT!  ( item-key widget -- status )
    _TGRID-S-WIDGET ! _TGRID-S-KEY !
    _TGRID-S-KEY @ 0= IF USCOL-S-INVALID EXIT THEN
    _TGRID-S-KEY @ _TGRID-S-WIDGET @ _TGRID-FIND-ITEM
    DUP 0= IF DROP USCOL-S-INVALID EXIT THEN
    _TGRID-AVAILABLE-DATA? 0= IF USCOL-S-INVALID EXIT THEN
    _TGRID-S-WIDGET @ TGRID-SELECTED@ _TGRID-S-KEY @ = IF
        USCOL-S-OK EXIT
    THEN
    _TGRID-S-KEY @ _TGRID-S-WIDGET @ _TGRID-O-MODEL-A + @
        USCOL-TEXT-PRIMARY-KEY-OFFSET + !
    _TGRID-S-WIDGET @ WDG-DIRTY
    _TGRID-S-WIDGET @ _TGRID-O-ON-SELECT + @ ?DUP IF
        _TGRID-S-KEY @ _TGRID-S-WIDGET @ ROT EXECUTE
    THEN
    USCOL-S-OK ;

: TGRID-SELECT!  ( item-key widget -- status )
    _TGRID-SELECT! ;

: TGRID-ON-SELECT  ( xt widget -- )
    _TGRID-O-ON-SELECT + ! ;

\ The caller decides what the grid shows, so it also decides what a wheel
\ step does.  Its callback gets signed steps, positive toward later rows.
: TGRID-ON-SCROLL  ( xt widget -- )
    _TGRID-O-ON-SCROLL + ! ;

\ Optional ordinary CELL policy, stored only in the widget descriptor.
: TGRID-CELL-INSET!  ( right-inset widget -- )
    DUP >R SWAP 0 MAX SWAP _TGRID-O-CELL-INSET + ! R> WDG-DIRTY ;

: TGRID-FILL-SELECTION!  ( flag widget -- )
    DUP >R SWAP 0<> SWAP _TGRID-O-FILL-SELECTION + ! R> WDG-DIRTY ;

: TGRID-INSTANCE@  ( widget -- token )
    DUP TGRID-GENUINE? 0= IF DROP 0 EXIT THEN
    _TGRID-O-INSTANCE + @ ;

: TGRID-FREE  ( widget -- )
    FREE ;

\ =====================================================================
\  Ordinary CELL drawing from the bound model
\ =====================================================================

VARIABLE _TGRID-D-W
VARIABLE _TGRID-D-M
VARIABLE _TGRID-D-H
VARIABLE _TGRID-D-WIDTH
VARIABLE _TGRID-D-VROW
VARIABLE _TGRID-D-VCOL
VARIABLE _TGRID-D-VROWS
VARIABLE _TGRID-D-VCOLS
VARIABLE _TGRID-D-ROW
VARIABLE _TGRID-D-COL
VARIABLE _TGRID-D-BOTTOM
VARIABLE _TGRID-D-RIGHT
VARIABLE _TGRID-D-CELL-H
VARIABLE _TGRID-D-CELL-W
VARIABLE _TGRID-D-TEXT-A
VARIABLE _TGRID-D-TEXT-U
VARIABLE _TGRID-D-TEXT-COL
VARIABLE _TGRID-D-TEXT-X
VARIABLE _TGRID-D-ATTR
VARIABLE _TGRID-D-FILL
VARIABLE _TGRID-D-RIGHT-ALIGN
VARIABLE _TGRID-D-LEFT-ALIGN
CREATE _TGRID-D-TROW TROW-SIZE ALLOT
_TGRID-D-TROW TROW-INIT

: _TGRID-DRAW-PLAIN  ( -- )
    _TGRID-D-TEXT-A @ _TGRID-D-TEXT-U @
    _TGRID-D-ROW @ _TGRID-D-TEXT-COL @ DRW-TEXT ;

: _TGRID-DRAW-ROW  ( -- )
    _TGRID-D-TROW _TGRID-D-ROW @ _TGRID-D-TEXT-X @ DRW-TROW ;

\ Printable ASCII: left to right, one cell a byte.
: _TGRID-PLAIN?  ( -- flag )
    _TGRID-D-TEXT-A @ _TGRID-D-TEXT-U @ OVER + SWAP ?DO
        I C@ 32 127 WITHIN 0= IF UNLOOP 0 EXIT THEN
    LOOP -1 ;

\ _TGRID-DRAW-TEXT ( address bytes row column width -- )
\   An item's text as one AUTO paragraph (APT-1-TEXT Section 7), clipped
\   to its WIDTH cells; a wide character the edge cuts shows blanks.  A
\   right-to-left content/header item is set against the rectangle's right
\   edge (SEMANTIC-CONTENT-1). NUMBER/FORMULA align right; ERROR aligns left.
\   Plain ASCII needs no layout.
: _TGRID-DRAW-TEXT  ( address bytes row column width -- )
    _TGRID-D-CELL-W ! _TGRID-D-TEXT-COL ! _TGRID-D-ROW !
    _TGRID-D-TEXT-U ! _TGRID-D-TEXT-A !
    _TGRID-D-CELL-W @ 0= IF EXIT THEN
    _TGRID-PLAIN? IF
        _TGRID-D-TEXT-U @ _TGRID-D-CELL-W @ > 0= IF
            _TGRID-D-RIGHT-ALIGN @ IF
                _TGRID-D-CELL-W @ _TGRID-D-TEXT-U @ -
                    _TGRID-D-TEXT-COL +!
            THEN
            _TGRID-DRAW-PLAIN EXIT
        THEN
        ['] _TGRID-DRAW-PLAIN
    ELSE
        _TGRID-D-TEXT-A @ _TGRID-D-TEXT-U @ 0 BIDI-AUTO _TGRID-D-TROW
        TROW-LAYOUT IF
            _TGRID-D-TEXT-COL @
            _TGRID-D-RIGHT-ALIGN @ IF
                _TGRID-D-CELL-W @ _TGRID-D-TROW TROW-WIDTH - 0 MAX +
            ELSE _TGRID-D-TROW TROW-PARA 1 AND
                _TGRID-D-LEFT-ALIGN @ 0= AND IF
                _TGRID-D-CELL-W @ + _TGRID-D-TROW TROW-WIDTH -
            THEN THEN
            _TGRID-D-TEXT-X !
            ['] _TGRID-DRAW-ROW
        ELSE
            \ With no room to lay the row out, DRW-TEXT shows one scalar
            \ a cell.
            ['] _TGRID-DRAW-PLAIN
        THEN
    THEN
    _TGRID-D-ROW @ _TGRID-D-TEXT-COL @ 1 _TGRID-D-CELL-W @ DRW-WITH-CLIP ;

\ Typed values keep their CELL colours: numbers 81, formulas 42 and
\ errors 203.  The selected item stays uncoloured in reverse video.
: _TGRID-ROLE-FG  ( role -- fg|0 )
    DUP USCOL-ROLE-NUMBER = IF DROP 81 EXIT THEN
    DUP USCOL-ROLE-FORMULA = IF DROP 42 EXIT THEN
    USCOL-ROLE-ERROR = IF 203 ELSE 0 THEN ;

: _TGRID-DRAW-STYLE  ( item -- )
    DRW-STYLE-RESTORE
    0 _TGRID-D-ATTR !
    0 _TGRID-D-FILL !
    DUP USCOL-ITEM-KEY@ _TGRID-D-M @ USCOL-TEXT-PRIMARY-KEY@ = IF
        CELL-A-REVERSE _TGRID-D-ATTR !
        _TGRID-D-W @ _TGRID-O-FILL-SELECTION + @ _TGRID-D-FILL !
    ELSE
        DUP USCOL-ITEM-ROLE@ _TGRID-ROLE-FG ?DUP IF DRW-FG! THEN
    THEN
    DUP USCOL-ITEM-ROLE@ DUP USCOL-ROLE-ROW-HEADER =
        SWAP USCOL-ROLE-COLUMN-HEADER = OR IF
        _TGRID-D-ATTR @ CELL-A-BOLD OR _TGRID-D-ATTR !
    THEN
    DUP USCOL-ITEM-STATE@ USCOL-ITEM-CURRENT AND IF
        _TGRID-D-ATTR @ CELL-A-UNDERLINE OR _TGRID-D-ATTR !
    THEN
    DUP USCOL-ITEM-STATE@ USCOL-ITEM-UNAVAILABLE AND IF
        _TGRID-D-ATTR @ CELL-A-DIM OR _TGRID-D-ATTR !
    THEN
    DROP _TGRID-D-ATTR @ DRW-ATTR! ;

: _TGRID-DRAW-ITEM  ( item -- )
    _TGRID-ITEM !
    _TGRID-ITEM @ USCOL-ITEM-ROW@ _TGRID-D-VROW @ -
        DUP 0< IF DROP EXIT THEN
        DUP _TGRID-D-VROWS @ U< 0= IF DROP EXIT THEN
        _TGRID-D-ROW !
    _TGRID-ITEM @ USCOL-ITEM-COLUMN@ _TGRID-D-VCOL @ -
        DUP 0< IF DROP EXIT THEN
        DUP _TGRID-D-VCOLS @ U< 0= IF DROP EXIT THEN
        _TGRID-D-COL !
    _TGRID-D-ROW @ _TGRID-D-H @ * _TGRID-D-VROWS @ / _TGRID-D-ROW !
    _TGRID-ITEM @ USCOL-ITEM-ROW@ _TGRID-D-VROW @ -
        _TGRID-ITEM @ USCOL-ITEM-ROW-SPAN@ +
        _TGRID-D-H @ * _TGRID-D-VROWS @ / _TGRID-D-BOTTOM !
    _TGRID-D-COL @ _TGRID-D-WIDTH @ * _TGRID-D-VCOLS @ / _TGRID-D-COL !
    _TGRID-ITEM @ USCOL-ITEM-COLUMN@ _TGRID-D-VCOL @ -
        _TGRID-ITEM @ USCOL-ITEM-COLUMN-SPAN@ +
        _TGRID-D-WIDTH @ * _TGRID-D-VCOLS @ / _TGRID-D-RIGHT !
    _TGRID-D-BOTTOM @ _TGRID-D-ROW @ - 1 MAX _TGRID-D-CELL-H !
    _TGRID-D-RIGHT @ _TGRID-D-COL @ - 1 MAX _TGRID-D-CELL-W !
    _TGRID-ITEM @ _TGRID-DRAW-STYLE
    _TGRID-D-FILL @ IF
        32 _TGRID-D-ROW @ _TGRID-D-COL @
            _TGRID-D-CELL-H @ _TGRID-D-CELL-W @ DRW-FILL-RECT
    THEN
    _TGRID-ITEM @ USCOL-ITEM-ROLE@ DUP USCOL-ROLE-NUMBER =
        SWAP USCOL-ROLE-FORMULA = OR _TGRID-D-RIGHT-ALIGN !
    _TGRID-ITEM @ USCOL-ITEM-ROLE@ USCOL-ROLE-ERROR = _TGRID-D-LEFT-ALIGN !
    _TGRID-ITEM @ USCOL-ITEM-ROLE@ USCOL-GRID-DATA-ROLE? IF
        _TGRID-D-W @ _TGRID-O-CELL-INSET + @
        _TGRID-D-RIGHT-ALIGN @ IF 1 MAX THEN
        _TGRID-D-CELL-W @ SWAP - 0 MAX _TGRID-D-CELL-W !
    THEN
    _TGRID-ITEM @ USCOL-ITEM-TEXT@
    _TGRID-D-ROW @
    _TGRID-D-COL @
    _TGRID-D-CELL-W @ _TGRID-DRAW-TEXT ;

: _TGRID-DRAW-IMPL  ( widget -- )
    DUP _TGRID-D-W !
    DUP WDG-REGION RGN-H _TGRID-D-H !
    WDG-REGION RGN-W _TGRID-D-WIDTH !
    DRW-STYLE-RESTORE
    32 0 0 _TGRID-D-H @ _TGRID-D-WIDTH @ DRW-FILL-RECT
    _TGRID-D-W @ _TGRID-BOUND? 0= IF EXIT THEN
    _TGRID-D-W @ _TGRID-O-MODEL-A + @ DUP _TGRID-D-M !
    DUP USCOL-TEXT-VIEWPORT-ROW@ _TGRID-D-VROW !
    DUP USCOL-TEXT-VIEWPORT-COLUMN@ _TGRID-D-VCOL !
    DUP USCOL-TEXT-VIEWPORT-ROWS@ _TGRID-D-VROWS !
    DUP USCOL-TEXT-VIEWPORT-COLUMNS@ _TGRID-D-VCOLS !
    USCOL-TEXT-FIRST _TGRID-CURSOR !
    0 _TGRID-I !
    BEGIN _TGRID-I @ _TGRID-D-M @ USCOL-TEXT-ITEM-COUNT@ U< WHILE
        _TGRID-CURSOR @ DUP _TGRID-DRAW-ITEM
        USCOL-ITEM-NEXT _TGRID-CURSOR !
        1 _TGRID-I +!
    REPEAT
    DRW-STYLE-RESTORE ;

' _TGRID-DRAW-IMPL IS _TGRID-DRAW

\ =====================================================================
\  Generic coordinate navigation
\ =====================================================================

VARIABLE _TGRID-NAV-DIRECTION
VARIABLE _TGRID-NAV-CURRENT
VARIABLE _TGRID-NAV-CURRENT-ROW
VARIABLE _TGRID-NAV-CURRENT-COL
VARIABLE _TGRID-NAV-BEST
VARIABLE _TGRID-NAV-BEST-ROW
VARIABLE _TGRID-NAV-BEST-COL
VARIABLE _TGRID-NAV-BEST-DIST
VARIABLE _TGRID-NAV-HAVE

0 CONSTANT _TGRID-NAV-LEFT
1 CONSTANT _TGRID-NAV-RIGHT
2 CONSTANT _TGRID-NAV-UP
3 CONSTANT _TGRID-NAV-DOWN

: _TGRID-ABS  ( n -- u ) DUP 0< IF NEGATE THEN ;

: _TGRID-NAV-TAKE  ( item -- )
    DUP _TGRID-NAV-BEST !
    DUP USCOL-ITEM-ROW@ _TGRID-NAV-BEST-ROW !
    USCOL-ITEM-COLUMN@ _TGRID-NAV-BEST-COL !
    -1 _TGRID-NAV-HAVE ! ;

: _TGRID-NAV-LEFT-BETTER?  ( item -- flag )
    DUP USCOL-ITEM-ROW@ _TGRID-NAV-CURRENT-ROW @ U> IF DROP 0 EXIT THEN
    DUP USCOL-ITEM-ROW@ _TGRID-NAV-CURRENT-ROW @ = IF
        DUP USCOL-ITEM-COLUMN@ _TGRID-NAV-CURRENT-COL @ U< 0=
            IF DROP 0 EXIT THEN
    THEN
    _TGRID-NAV-HAVE @ 0= IF DROP -1 EXIT THEN
    DUP USCOL-ITEM-ROW@ _TGRID-NAV-BEST-ROW @ U> IF DROP -1 EXIT THEN
    DUP USCOL-ITEM-ROW@ _TGRID-NAV-BEST-ROW @ =
    SWAP USCOL-ITEM-COLUMN@ _TGRID-NAV-BEST-COL @ U> AND ;

: _TGRID-NAV-RIGHT-BETTER?  ( item -- flag )
    DUP USCOL-ITEM-ROW@ _TGRID-NAV-CURRENT-ROW @ U< IF DROP 0 EXIT THEN
    DUP USCOL-ITEM-ROW@ _TGRID-NAV-CURRENT-ROW @ = IF
        DUP USCOL-ITEM-COLUMN@ _TGRID-NAV-CURRENT-COL @ U> 0=
            IF DROP 0 EXIT THEN
    THEN
    _TGRID-NAV-HAVE @ 0= IF DROP -1 EXIT THEN
    DUP USCOL-ITEM-ROW@ _TGRID-NAV-BEST-ROW @ U< IF DROP -1 EXIT THEN
    DUP USCOL-ITEM-ROW@ _TGRID-NAV-BEST-ROW @ =
    SWAP USCOL-ITEM-COLUMN@ _TGRID-NAV-BEST-COL @ U< AND ;

: _TGRID-NAV-VERTICAL-BETTER?  ( item -- flag )
    DUP USCOL-ITEM-ROW@
    _TGRID-NAV-DIRECTION @ _TGRID-NAV-UP = IF
        DUP _TGRID-NAV-CURRENT-ROW @ U< 0= IF 2DROP 0 EXIT THEN
        _TGRID-NAV-HAVE @ IF
            DUP _TGRID-NAV-BEST-ROW @ U< IF 2DROP 0 EXIT THEN
        THEN
    ELSE
        DUP _TGRID-NAV-CURRENT-ROW @ U> 0= IF 2DROP 0 EXIT THEN
        _TGRID-NAV-HAVE @ IF
            DUP _TGRID-NAV-BEST-ROW @ U> IF 2DROP 0 EXIT THEN
        THEN
    THEN
    _TGRID-NAV-HAVE @ IF
        DUP _TGRID-NAV-BEST-ROW @ = IF
            DROP DUP USCOL-ITEM-COLUMN@ _TGRID-NAV-CURRENT-COL @ - _TGRID-ABS
            _TGRID-NAV-BEST-COL @ _TGRID-NAV-CURRENT-COL @ - _TGRID-ABS U<
            NIP EXIT
        THEN
    THEN
    2DROP -1 ;

: _TGRID-NAV-CANDIDATE?  ( item -- flag )
    DUP _TGRID-AVAILABLE-DATA? 0= IF DROP 0 EXIT THEN
    DUP USCOL-ITEM-KEY@ _TGRID-NAV-CURRENT @ = IF DROP 0 EXIT THEN
    _TGRID-NAV-DIRECTION @ CASE
        _TGRID-NAV-LEFT OF _TGRID-NAV-LEFT-BETTER? ENDOF
        _TGRID-NAV-RIGHT OF _TGRID-NAV-RIGHT-BETTER? ENDOF
        _TGRID-NAV-UP OF _TGRID-NAV-VERTICAL-BETTER? ENDOF
        _TGRID-NAV-DOWN OF _TGRID-NAV-VERTICAL-BETTER? ENDOF
        DROP 0 SWAP
    ENDCASE ;

: _TGRID-NAV-TARGET  ( direction widget -- key|0 )
    _TGRID-W ! _TGRID-NAV-DIRECTION !
    _TGRID-W @ _TGRID-BOUND? 0= IF 0 EXIT THEN
    _TGRID-W @ TGRID-SELECTED@ DUP _TGRID-NAV-CURRENT !
    _TGRID-W @ _TGRID-FIND-ITEM DUP 0= IF DROP 0 EXIT THEN
    DUP USCOL-ITEM-ROW@ _TGRID-NAV-CURRENT-ROW !
    USCOL-ITEM-COLUMN@ _TGRID-NAV-CURRENT-COL !
    0 _TGRID-NAV-HAVE ! 0 _TGRID-NAV-BEST !
    _TGRID-W @ _TGRID-O-MODEL-A + @ DUP _TGRID-MODEL !
    USCOL-TEXT-FIRST _TGRID-CURSOR !
    0 _TGRID-I !
    BEGIN _TGRID-I @ _TGRID-MODEL @ USCOL-TEXT-ITEM-COUNT@ U< WHILE
        _TGRID-CURSOR @ DUP _TGRID-NAV-CANDIDATE? IF _TGRID-NAV-TAKE ELSE DROP THEN
        _TGRID-CURSOR @ USCOL-ITEM-NEXT _TGRID-CURSOR !
        1 _TGRID-I +!
    REPEAT
    _TGRID-NAV-BEST @ DUP IF USCOL-ITEM-KEY@ THEN ;

\ =====================================================================
\  Pointer selection
\ =====================================================================
\
\ A pointer cell maps back through the same viewport partition the CELL
\ drawing uses.  A renderer-named position already names the item key.
\ A wheel step goes to the scroll callback, and without one is not consumed.

VARIABLE _TGRID-P-ROW
VARIABLE _TGRID-P-COL
VARIABLE _TGRID-P-FOUND

: _TGRID-P-EDGE  ( logical-offset extent count -- cell )
    >R * R> / ;

\ Is the pointer cell inside the item's drawn rectangle?  Only items that
\ start inside the viewport are drawn, exactly as in _TGRID-DRAW-ITEM.
: _TGRID-P-CONTAINS?  ( item -- flag )
    >R
    R@ USCOL-ITEM-ROW@ _TGRID-D-VROW @ -
    DUP 0< OVER _TGRID-D-VROWS @ U< 0= OR IF DROP R> DROP 0 EXIT THEN
    DUP _TGRID-D-H @ _TGRID-D-VROWS @ _TGRID-P-EDGE
        _TGRID-P-ROW @ > IF DROP R> DROP 0 EXIT THEN
    R@ USCOL-ITEM-ROW-SPAN@ + _TGRID-D-H @ _TGRID-D-VROWS @ _TGRID-P-EDGE
        _TGRID-P-ROW @ SWAP < 0= IF R> DROP 0 EXIT THEN
    R@ USCOL-ITEM-COLUMN@ _TGRID-D-VCOL @ -
    DUP 0< OVER _TGRID-D-VCOLS @ U< 0= OR IF DROP R> DROP 0 EXIT THEN
    DUP _TGRID-D-WIDTH @ _TGRID-D-VCOLS @ _TGRID-P-EDGE
        _TGRID-P-COL @ > IF DROP R> DROP 0 EXIT THEN
    R> USCOL-ITEM-COLUMN-SPAN@ + _TGRID-D-WIDTH @ _TGRID-D-VCOLS @ _TGRID-P-EDGE
        _TGRID-P-COL @ SWAP < ;

\ _TGRID-CELL-ITEM ( row col widget -- key | 0 )
\   The available content item drawn at an absolute screen cell.
: _TGRID-CELL-ITEM  ( row col widget -- key )
    DUP _TGRID-D-W !
    DUP _TGRID-BOUND? 0= IF DROP 2DROP 0 EXIT THEN
    DUP WDG-REGION RGN-COL ROT SWAP - _TGRID-P-COL !
    WDG-REGION RGN-ROW - _TGRID-P-ROW !
    _TGRID-D-W @ WDG-REGION RGN-H _TGRID-D-H !
    _TGRID-D-W @ WDG-REGION RGN-W _TGRID-D-WIDTH !
    _TGRID-D-W @ _TGRID-O-MODEL-A + @ DUP _TGRID-D-M !
    DUP USCOL-TEXT-VIEWPORT-ROW@ _TGRID-D-VROW !
    DUP USCOL-TEXT-VIEWPORT-COLUMN@ _TGRID-D-VCOL !
    DUP USCOL-TEXT-VIEWPORT-ROWS@ _TGRID-D-VROWS !
    USCOL-TEXT-VIEWPORT-COLUMNS@ _TGRID-D-VCOLS !
    0 _TGRID-P-FOUND !
    _TGRID-D-M @ USCOL-TEXT-FIRST _TGRID-CURSOR !
    0 _TGRID-I !
    BEGIN _TGRID-I @ _TGRID-D-M @ USCOL-TEXT-ITEM-COUNT@ U< WHILE
        _TGRID-CURSOR @ DUP _TGRID-P-CONTAINS? IF
            DUP _TGRID-AVAILABLE-DATA? IF
                USCOL-ITEM-KEY@ _TGRID-P-FOUND !
            ELSE DROP THEN
        ELSE DROP THEN
        _TGRID-CURSOR @ USCOL-ITEM-NEXT _TGRID-CURSOR !
        1 _TGRID-I +!
    REPEAT
    _TGRID-P-FOUND @ ;

: _TGRID-WHEEL  ( steps widget -- consumed? )
    DUP _TGRID-BOUND? 0= IF 2DROP 0 EXIT THEN
    DUP _TGRID-O-ON-SCROLL + @ ?DUP 0= IF 2DROP 0 EXIT THEN
    EXECUTE -1 ;

: _TGRID-POINTER  ( event widget -- consumed? )
    >R
    DUP 8 + @ KEY-MOUSE-BUTTON CASE
        KEY-MOUSE-LEFT OF
            16 + @ DUP 16 RSHIFT SWAP 0xFFFF AND
            R@ _TGRID-CELL-ITEM
            DUP 0= IF DROP R> DROP 0 EXIT THEN
            R> _TGRID-SELECT! USCOL-S-OK = EXIT
        ENDOF
        KEY-MOUSE-TEXT-PLACE OF
            DROP KEY-MOUSE-TEXT-KEY @ R> _TGRID-SELECT! USCOL-S-OK = EXIT
        ENDOF
        KEY-MOUSE-SCROLL-UP OF DROP -1 R> _TGRID-WHEEL EXIT ENDOF
        KEY-MOUSE-SCROLL-DN OF DROP 1 R> _TGRID-WHEEL EXIT ENDOF
    ENDCASE
    DROP R> DROP 0 ;

VARIABLE _TGRID-H-EVENT
VARIABLE _TGRID-H-WIDGET

: _TGRID-HANDLE-IMPL  ( event widget -- consumed? )
    OVER @ KEY-T-MOUSE = IF _TGRID-POINTER EXIT THEN
    _TGRID-H-WIDGET ! _TGRID-H-EVENT !
    _TGRID-H-EVENT @ @ KEY-T-SPECIAL <> IF 0 EXIT THEN
    _TGRID-H-EVENT @ 8 + @ CASE
        KEY-LEFT OF _TGRID-NAV-LEFT ENDOF
        KEY-RIGHT OF _TGRID-NAV-RIGHT ENDOF
        KEY-UP OF _TGRID-NAV-UP ENDOF
        KEY-DOWN OF _TGRID-NAV-DOWN ENDOF
        DROP 0 EXIT
    ENDCASE
    _TGRID-H-WIDGET @ _TGRID-NAV-TARGET DUP 0= IF DROP 0 EXIT THEN
    _TGRID-H-WIDGET @ _TGRID-SELECT! USCOL-S-OK = ;

' _TGRID-HANDLE-IMPL IS _TGRID-HANDLE

\ =====================================================================
\  Renderer-neutral TEXT_GRID capture
\ =====================================================================

VARIABLE _TGRID-C-ROOT
VARIABLE _TGRID-C-DST
VARIABLE _TGRID-C-CAP
VARIABLE _TGRID-C-BUILDER
VARIABLE _TGRID-C-WIDGET
VARIABLE _TGRID-C-U
VARIABLE _TGRID-C-STATE

: _TGRID-CAPTURE-PREFLIGHT?  ( root dst cap builder widget -- flag )
    DUP _TGRID-BOUND? 0= IF 0 EXIT THEN
    4 PICK 0= IF 0 EXIT THEN
    3 PICK 3 PICK 2 PICK TGRID-TEXT-GRID-STORAGE-DISJOINT? 0=
        IF 0 EXIT THEN
    1 PICK USCOL-BUILDER-SIZE 2 PICK
        TGRID-TEXT-GRID-STORAGE-DISJOINT? 0=
        IF 0 EXIT THEN
    1 PICK USCOL-BUILDER-SIZE USCOL-STORAGE-DISJOINT? 0=
        IF 0 EXIT THEN
    -1 ;

: TGRID-TEXT-GRID-CAPTURE
    ( root-key destination capacity builder widget -- bytes status )
    _TGRID-CAPTURE-PREFLIGHT? 0= IF
        2DROP 2DROP DROP 0 USCOL-S-INVALID EXIT
    THEN
    _TGRID-C-WIDGET ! _TGRID-C-BUILDER ! _TGRID-C-CAP !
    _TGRID-C-DST ! _TGRID-C-ROOT !
    _TGRID-C-WIDGET @ _TGRID-O-MODEL-U + @ _TGRID-C-U !
    _TGRID-C-DST @ 0= IF
        _TGRID-C-CAP @ IF 0 USCOL-S-INVALID EXIT THEN
        _TGRID-C-U @ USCOL-S-OK EXIT
    THEN
    _TGRID-C-DST @ 7 AND IF 0 USCOL-S-INVALID EXIT THEN
    _TGRID-C-DST @ _TGRID-C-CAP @ _TGRID-SPAN? 0= IF
        0 USCOL-S-INVALID EXIT
    THEN
    _TGRID-C-DST @ _TGRID-C-CAP @
        _TGRID-C-BUILDER @ USCOL-BUILDER-SIZE MSPAN-OVERLAP? IF
        0 USCOL-S-INVALID EXIT
    THEN
    _TGRID-C-CAP @ _TGRID-C-U @ U< IF 0 USCOL-S-CAPACITY EXIT THEN
    _TGRID-C-WIDGET @ _TGRID-O-MODEL-A + @ _TGRID-C-DST @ _TGRID-C-U @ MOVE
    _TGRID-C-ROOT @ _TGRID-C-DST @ 24 + !
    0 _TGRID-C-DST @ USCOL-ROOT-ROW-OFFSET + !
    0 _TGRID-C-DST @ USCOL-ROOT-COLUMN-OFFSET + !
    _TGRID-C-WIDGET @ WDG-REGION RGN-H
        _TGRID-C-DST @ USCOL-ROOT-HEIGHT-OFFSET + !
    _TGRID-C-WIDGET @ WDG-REGION RGN-W
        _TGRID-C-DST @ USCOL-ROOT-WIDTH-OFFSET + !
    0 _TGRID-C-STATE !
    _TGRID-C-WIDGET @ WDG-VISIBLE? IF USCOL-STATE-VISIBLE _TGRID-C-STATE +! THEN
    _TGRID-C-WIDGET @ WDG-DISABLED? 0= IF USCOL-STATE-ENABLED _TGRID-C-STATE +! THEN
    _TGRID-C-WIDGET @ WDG-FOCUSED?
    _TGRID-C-WIDGET @ WDG-VISIBLE? AND
    _TGRID-C-WIDGET @ WDG-DISABLED? 0= AND IF
        USCOL-STATE-SELECTED _TGRID-C-STATE +!
    THEN
    _TGRID-C-STATE @ _TGRID-C-DST @ USCOL-ROOT-STATE-OFFSET + !
    _TGRID-C-U @ USCOL-S-OK ;

: TGRID-TEXT-GRID-MEASURE  ( root-key builder widget -- bytes status )
    >R >R 0 0 R> R> TGRID-TEXT-GRID-CAPTURE ;

\ =====================================================================
\  Optional guard surface
\ =====================================================================

[DEFINED] GUARDED [IF] GUARDED [IF]
REQUIRE ../../concurrency/guard.f
GUARD _tgrid-guard

' TGRID-NEW CONSTANT _tgrid-new-xt
' TGRID-BIND CONSTANT _tgrid-bind-xt
' TGRID-SELECTED@ CONSTANT _tgrid-selected-at-xt
' TGRID-SELECT! CONSTANT _tgrid-select-s-xt
' TGRID-ON-SELECT CONSTANT _tgrid-on-select-xt
' TGRID-ON-SCROLL CONSTANT _tgrid-on-scroll-xt
' TGRID-CELL-INSET! CONSTANT _tgrid-cell-inset-xt
' TGRID-FILL-SELECTION! CONSTANT _tgrid-fill-selection-xt
' TGRID-INSTANCE@ CONSTANT _tgrid-instance-at-xt
' TGRID-FREE CONSTANT _tgrid-free-xt
' TGRID-TEXT-GRID-CAPTURE CONSTANT _tgrid-capture-xt
' TGRID-TEXT-GRID-MEASURE CONSTANT _tgrid-measure-xt
' TGRID-TEXT-GRID-STORAGE-DISJOINT? CONSTANT _tgrid-disjoint-q-xt

: TGRID-NEW _tgrid-new-xt _tgrid-guard WITH-GUARD ;
: TGRID-BIND _tgrid-bind-xt _tgrid-guard WITH-GUARD ;
: TGRID-SELECTED@ _tgrid-selected-at-xt _tgrid-guard WITH-GUARD ;
: TGRID-SELECT! _tgrid-select-s-xt _tgrid-guard WITH-GUARD ;
: TGRID-ON-SELECT _tgrid-on-select-xt _tgrid-guard WITH-GUARD ;
: TGRID-ON-SCROLL _tgrid-on-scroll-xt _tgrid-guard WITH-GUARD ;
: TGRID-CELL-INSET! _tgrid-cell-inset-xt _tgrid-guard WITH-GUARD ;
: TGRID-FILL-SELECTION! _tgrid-fill-selection-xt _tgrid-guard WITH-GUARD ;
: TGRID-INSTANCE@ _tgrid-instance-at-xt _tgrid-guard WITH-GUARD ;
: TGRID-FREE _tgrid-free-xt _tgrid-guard WITH-GUARD ;
: TGRID-TEXT-GRID-CAPTURE _tgrid-capture-xt _tgrid-guard WITH-GUARD ;
: TGRID-TEXT-GRID-MEASURE _tgrid-measure-xt _tgrid-guard WITH-GUARD ;
: TGRID-TEXT-GRID-STORAGE-DISJOINT?
    _tgrid-disjoint-q-xt _tgrid-guard WITH-GUARD ;
[THEN] [THEN]

CREATE _TGRID-OWNED-END
_TGRID-OWNED-END _TGRID-OWNED-LIMIT !
