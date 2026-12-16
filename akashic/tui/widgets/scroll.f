\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =================================================================
\  scroll.f  —  Scrollable Viewport Widget
\ =================================================================
\  Megapad-64 / KDOS Forth      Prefix: SCRL- / _SCRL-
\  Depends on: akashic-tui-widget, akashic-tui-region, akashic-tui-draw,
\              akashic-tui-keys
\
\  Provides a scrollable viewport over a virtual content area that
\  can be larger than the visible region.  Content is rendered by a
\  user-supplied draw-xt callback.
\
\  The draw callback signature is:
\     ( offset-y offset-x viewport-rgn -- )
\  It receives the current scroll offset and the viewport region
\  (already activated for clipping).  The callback must draw its
\  content relative to the viewport — i.e., row 0 col 0 of its
\  output corresponds to (offset-y, offset-x) of the virtual area.
\
\  A scroll-position indicator is drawn on the right edge
\  (vertical) when content-h > viewport height, and on the bottom
\  edge (horizontal) when content-w > viewport width.  The
\  indicator appearance can be toggled with SCRL-INDICATORS.
\
\  Key handling: arrow keys scroll by 1 in each direction,
\  Page-Up / Page-Down scroll by half the viewport height.
\
\  Descriptor layout (header + 6 cells = 88 bytes):
\   +0..+32  widget header (type=WDG-T-SCROLL)
\   +40      content-h      total virtual content height (rows)
\   +48      content-w      total virtual content width  (cols)
\   +56      offset-y       current vertical scroll offset
\   +64      offset-x       current horizontal scroll offset
\   +72      draw-xt        user draw callback xt
\   +80      indicators     TRUE to show scroll indicators
\
\  Public API:
\   SCRL-NEW             ( rgn content-h content-w draw-xt -- widget )
\   SCRL-SET-SIZE        ( widget h w -- )
\   SCRL-SCROLL-TO       ( widget y x -- )
\   SCRL-SCROLL-BY       ( widget dy dx -- )
\   SCRL-ENSURE-VISIBLE  ( widget row col -- )
\   SCRL-OFFSET          ( widget -- y x )
\   SCRL-INDICATORS      ( widget flag -- )
\   SCRL-FREE            ( widget -- )
\ =================================================================

PROVIDED akashic-tui-scroll

REQUIRE ../widget.f
REQUIRE ../region.f
REQUIRE ../draw.f
REQUIRE ../keys.f

\ =====================================================================
\  §1 — Descriptor layout
\ =====================================================================

40 CONSTANT _SCRL-O-CONTENT-H
48 CONSTANT _SCRL-O-CONTENT-W
56 CONSTANT _SCRL-O-OFFSET-Y
64 CONSTANT _SCRL-O-OFFSET-X
72 CONSTANT _SCRL-O-DRAW-XT
80 CONSTANT _SCRL-O-INDICATORS
88 CONSTANT _SCRL-DESC-SIZE

\ Indicator glyphs
9650 CONSTANT _SCRL-ARROW-UP      \ U+25B2 ▲
9660 CONSTANT _SCRL-ARROW-DOWN    \ U+25BC ▼
9664 CONSTANT _SCRL-ARROW-LEFT    \ U+25C0 ◀
9654 CONSTANT _SCRL-ARROW-RIGHT   \ U+25B6 ▶
9608 CONSTANT _SCRL-BLOCK         \ U+2588 █  thumb
9617 CONSTANT _SCRL-SHADE         \ U+2591 ░  track

\ =====================================================================
\  §2 — Internal helpers
\ =====================================================================

\ Clamp offset-y so 0 <= y <= max(0, content-h - viewport-h)
: _SCRL-CLAMP-Y  ( widget y -- clamped )
    OVER _SCRL-O-CONTENT-H + @           ( w y ch )
    2 PICK WDG-REGION RGN-H -            ( w y max-y )
    DUP 0< IF DROP 0 THEN                ( w y max-y )
    MIN                                   ( w clamped )
    DUP 0< IF DROP 0 THEN                ( w clamped )
    NIP ;

: _SCRL-CLAMP-X  ( widget x -- clamped )
    OVER _SCRL-O-CONTENT-W + @           ( w x cw )
    2 PICK WDG-REGION RGN-W -            ( w x max-x )
    DUP 0< IF DROP 0 THEN
    MIN
    DUP 0< IF DROP 0 THEN
    NIP ;

\ =====================================================================
\  §3 — Draw handler
\ =====================================================================

: _SCRL-DRAW-INDICATORS  ( widget -- )
    DUP _SCRL-O-INDICATORS + @ 0= IF DROP EXIT THEN

    DRW-STYLE-RESTORE

    \ Vertical indicator (right edge)
    DUP _SCRL-O-CONTENT-H + @            ( w ch )
    OVER WDG-REGION RGN-H                ( w ch vh )
    2DUP > IF                             ( w ch vh )  \ content taller than viewport
        \ Thumb row: (offset-y * vh) / ch, clamped to 0..vh-1
        2 PICK _SCRL-O-OFFSET-Y + @      ( w ch vh oy )
        OVER * 2 PICK /                  ( w ch vh thumb-row )
        OVER 1- MIN 0 MAX
        \ Track and thumb in the right-most column
        3 PICK WDG-REGION RGN-W 1-       ( w ch vh thumb col )
        SWAP >R >R                       ( w ch vh   R: thumb col )
        _SCRL-SHADE 0 R@ 3 PICK          ( w ch vh shade 0 col vh )
        DRW-VLINE                        ( w ch vh )
        _SCRL-BLOCK R> R> SWAP           ( w ch vh block thumb col )
        DRW-CHAR                         ( w ch vh )
    THEN
    2DROP                                ( w )

    \ Horizontal indicator (bottom edge)
    DUP _SCRL-O-CONTENT-W + @            ( w cw )
    OVER WDG-REGION RGN-W                ( w cw vw )
    2DUP > IF                             ( w cw vw )  \ content wider than viewport
        \ Thumb column: (offset-x * vw) / cw, clamped to 0..vw-1
        2 PICK _SCRL-O-OFFSET-X + @      ( w cw vw ox )
        OVER * 2 PICK /                  ( w cw vw thumb-col )
        OVER 1- MIN 0 MAX
        \ Track and thumb in the bottom row
        3 PICK WDG-REGION RGN-H 1-       ( w cw vw thumb row )
        SWAP >R >R                       ( w cw vw   R: thumb row )
        _SCRL-SHADE R@ 0 3 PICK          ( w cw vw shade row 0 vw )
        DRW-HLINE                        ( w cw vw )
        _SCRL-BLOCK R> R>                ( w cw vw block row thumb )
        DRW-CHAR                         ( w cw vw )
    THEN
    2DROP DROP ;

: _SCRL-DRAW  ( widget -- )
    \ Call user draw callback with (offset-y offset-x viewport-rgn)
    DUP WDG-REGION RGN-USE               ( widget )

    DUP _SCRL-O-OFFSET-Y + @             ( w oy )
    OVER _SCRL-O-OFFSET-X + @            ( w oy ox )
    2 PICK WDG-REGION                     ( w oy ox rgn )
    3 PICK _SCRL-O-DRAW-XT + @ EXECUTE   ( w )

    \ Overlay scroll indicators
    DUP _SCRL-DRAW-INDICATORS
    DROP ;

\ =====================================================================
\  §4 — Event handler
\ =====================================================================

: _SCRL-HANDLE  ( event widget -- consumed? )
    OVER KEY-IS-SPECIAL? 0= IF 2DROP 0 EXIT THEN

    \ SCRL-SCROLL-BY is defined after the handler, so each key applies
    \ its delta here.
    OVER KEY-CODE@                        ( ev w code )

    DUP KEY-UP = IF
        DROP
        SWAP DROP                          ( widget )
        DUP _SCRL-O-OFFSET-Y + @
        1- OVER SWAP _SCRL-CLAMP-Y
        OVER _SCRL-O-OFFSET-Y + !
        WDG-DIRTY -1 EXIT
    THEN

    DUP KEY-DOWN = IF
        DROP
        SWAP DROP
        DUP _SCRL-O-OFFSET-Y + @
        1+ OVER SWAP _SCRL-CLAMP-Y
        OVER _SCRL-O-OFFSET-Y + !
        WDG-DIRTY -1 EXIT
    THEN

    DUP KEY-LEFT = IF
        DROP
        SWAP DROP
        DUP _SCRL-O-OFFSET-X + @
        1- OVER SWAP _SCRL-CLAMP-X
        OVER _SCRL-O-OFFSET-X + !
        WDG-DIRTY -1 EXIT
    THEN

    DUP KEY-RIGHT = IF
        DROP
        SWAP DROP
        DUP _SCRL-O-OFFSET-X + @
        1+ OVER SWAP _SCRL-CLAMP-X
        OVER _SCRL-O-OFFSET-X + !
        WDG-DIRTY -1 EXIT
    THEN

    DUP KEY-PGUP = IF
        DROP
        SWAP DROP
        DUP WDG-REGION RGN-H 2/          ( w half-h )
        NEGATE
        OVER _SCRL-O-OFFSET-Y + @ +
        OVER SWAP _SCRL-CLAMP-Y
        OVER _SCRL-O-OFFSET-Y + !
        WDG-DIRTY -1 EXIT
    THEN

    DUP KEY-PGDN = IF
        DROP
        SWAP DROP
        DUP WDG-REGION RGN-H 2/          ( w half-h )
        OVER _SCRL-O-OFFSET-Y + @ +
        OVER SWAP _SCRL-CLAMP-Y
        OVER _SCRL-O-OFFSET-Y + !
        WDG-DIRTY -1 EXIT
    THEN

    \ Not consumed
    DROP 2DROP 0 ;

\ =====================================================================
\  §5 — Constructor
\ =====================================================================

: SCRL-NEW  ( rgn content-h content-w draw-xt -- widget )
    >R >R >R                              ( rgn   R: draw-xt content-w content-h )
    _SCRL-DESC-SIZE ALLOCATE
    0<> ABORT" SCRL-NEW: alloc failed"    ( rgn desc )
    \ Header
    WDG-T-SCROLL     OVER _WDG-O-TYPE       + !
    SWAP              OVER _WDG-O-REGION     + !
    ['] _SCRL-DRAW    OVER _WDG-O-DRAW-XT    + !
    ['] _SCRL-HANDLE  OVER _WDG-O-HANDLE-XT  + !
    WDG-F-VISIBLE WDG-F-DIRTY OR
                      OVER _WDG-O-FLAGS      + !
    \ Custom fields
    R>                OVER _SCRL-O-CONTENT-H  + !
    R>                OVER _SCRL-O-CONTENT-W  + !
    0                 OVER _SCRL-O-OFFSET-Y   + !
    0                 OVER _SCRL-O-OFFSET-X   + !
    R>                OVER _SCRL-O-DRAW-XT    + !
    -1                OVER _SCRL-O-INDICATORS + ! ;  \ indicators on by default

\ =====================================================================
\  §6 — Public API
\ =====================================================================

: SCRL-SET-SIZE  ( widget h w -- )
    ROT DUP >R
    _SCRL-O-CONTENT-W + !
    R@ _SCRL-O-CONTENT-H + !
    \ Re-clamp offsets
    R@ _SCRL-O-OFFSET-Y + @
    R@ SWAP _SCRL-CLAMP-Y
    R@ _SCRL-O-OFFSET-Y + !
    R@ _SCRL-O-OFFSET-X + @
    R@ SWAP _SCRL-CLAMP-X
    R@ _SCRL-O-OFFSET-X + !
    R> WDG-DIRTY ;

: SCRL-SCROLL-TO  ( widget y x -- )
    ROT >R                                ( y x   R: widget )
    R@ SWAP _SCRL-CLAMP-X                 ( y clamped-x )
    R@ _SCRL-O-OFFSET-X + !               ( y )
    R@ SWAP _SCRL-CLAMP-Y                 ( clamped-y )
    R@ _SCRL-O-OFFSET-Y + !
    R> WDG-DIRTY ;

: SCRL-SCROLL-BY  ( widget dy dx -- )
    ROT DUP >R                           ( dy dx w )
    DROP                                  ( dy dx )
    R@ _SCRL-O-OFFSET-X + @ +            ( dy new-x )
    R@ SWAP _SCRL-CLAMP-X                ( dy cx )
    R@ _SCRL-O-OFFSET-X + !              ( dy )
    R@ _SCRL-O-OFFSET-Y + @ +            ( new-y )
    R@ SWAP _SCRL-CLAMP-Y                ( cy )
    R@ _SCRL-O-OFFSET-Y + !
    R> WDG-DIRTY ;

: SCRL-ENSURE-VISIBLE  ( widget row col -- )
    \ Adjust offsets so that (row, col) is within the viewport.
    ROT DUP >R                           ( row col w )
    DROP                                  ( row col )

    \ Horizontal: ensure col is in [offset-x .. offset-x + vw - 1]
    R@ _SCRL-O-OFFSET-X + @              ( row col ox )
    DUP 2 PICK > IF                       \ col < ox → scroll left
        DROP DUP                          ( row col col )  \ new ox = col
    ELSE
        R@ WDG-REGION RGN-W + 1-         ( row col ox+vw-1 )
        DUP 2 PICK < IF                  \ col > ox+vw-1 → scroll right
            DROP DUP                      ( row col col )
            R@ WDG-REGION RGN-W - 1+     ( row col new-ox )
        ELSE
            DROP R@ _SCRL-O-OFFSET-X + @ ( row col ox )  \ no change
        THEN
    THEN
    R@ SWAP _SCRL-CLAMP-X                ( row col cx )
    R@ _SCRL-O-OFFSET-X + !              ( row col )
    DROP                                  ( row )

    \ Vertical: ensure row is in [offset-y .. offset-y + vh - 1]
    R@ _SCRL-O-OFFSET-Y + @              ( row oy )
    DUP 2 PICK > IF
        DROP DUP
    ELSE
        R@ WDG-REGION RGN-H + 1-         ( row oy+vh-1 )
        DUP 2 PICK < IF
            DROP DUP
            R@ WDG-REGION RGN-H - 1+
        ELSE
            DROP R@ _SCRL-O-OFFSET-Y + @
        THEN
    THEN
    R@ SWAP _SCRL-CLAMP-Y
    R@ _SCRL-O-OFFSET-Y + !
    DROP
    R> WDG-DIRTY ;

: SCRL-OFFSET  ( widget -- y x )
    DUP _SCRL-O-OFFSET-Y + @
    SWAP _SCRL-O-OFFSET-X + @ ;

: SCRL-INDICATORS  ( widget flag -- )
    SWAP _SCRL-O-INDICATORS + !  ;

: SCRL-SCROLL-INFO  ( widget -- content-h offset visible-h )
    DUP _WDG-O-DRAW-XT + @ ['] _SCRL-DRAW <> IF DROP 0 0 0 EXIT THEN
    DUP _SCRL-O-CONTENT-H + @
    OVER _SCRL-O-OFFSET-Y + @
    ROT WDG-REGION RGN-H ;

: SCRL-SCROLL-SET  ( offset widget -- )
    DUP _WDG-O-DRAW-XT + @ ['] _SCRL-DRAW <> IF 2DROP EXIT THEN
    >R R@ SWAP _SCRL-CLAMP-Y
    R@ _SCRL-O-OFFSET-Y + !
    R> WDG-DIRTY ;

\ =====================================================================
\  §7 — Destructor
\ =====================================================================

: SCRL-FREE  ( widget -- )
    FREE ;

\ =====================================================================
\  §8 — Guard
\ =====================================================================

[DEFINED] GUARDED [IF] GUARDED [IF]
REQUIRE ../../concurrency/guard.f
GUARD _scrl-guard

' SCRL-NEW              CONSTANT _scrl-new-xt
' SCRL-SET-SIZE         CONSTANT _scrl-set-size-xt
' SCRL-SCROLL-TO        CONSTANT _scrl-scroll-to-xt
' SCRL-SCROLL-BY        CONSTANT _scrl-scroll-by-xt
' SCRL-ENSURE-VISIBLE   CONSTANT _scrl-ensure-visible-xt
' SCRL-OFFSET           CONSTANT _scrl-offset-xt
' SCRL-INDICATORS       CONSTANT _scrl-indicators-xt
' SCRL-SCROLL-INFO      CONSTANT _scrl-scroll-info-xt
' SCRL-SCROLL-SET       CONSTANT _scrl-scroll-set-xt
' SCRL-FREE             CONSTANT _scrl-free-xt

: SCRL-NEW              _scrl-new-xt             _scrl-guard WITH-GUARD ;
: SCRL-SET-SIZE         _scrl-set-size-xt        _scrl-guard WITH-GUARD ;
: SCRL-SCROLL-TO        _scrl-scroll-to-xt       _scrl-guard WITH-GUARD ;
: SCRL-SCROLL-BY        _scrl-scroll-by-xt       _scrl-guard WITH-GUARD ;
: SCRL-ENSURE-VISIBLE   _scrl-ensure-visible-xt  _scrl-guard WITH-GUARD ;
: SCRL-OFFSET           _scrl-offset-xt          _scrl-guard WITH-GUARD ;
: SCRL-INDICATORS       _scrl-indicators-xt      _scrl-guard WITH-GUARD ;
: SCRL-SCROLL-INFO      _scrl-scroll-info-xt     _scrl-guard WITH-GUARD ;
: SCRL-SCROLL-SET       _scrl-scroll-set-xt      _scrl-guard WITH-GUARD ;
: SCRL-FREE             _scrl-free-xt            _scrl-guard WITH-GUARD ;
[THEN] [THEN]

' SCRL-SCROLL-INFO ' SCRL-SCROLL-SET WDG-T-SCROLL WDG-SCROLL!
