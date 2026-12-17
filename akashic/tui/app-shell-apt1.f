\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  app-shell-apt1.f — Optional APT-1 owner for Akashic app-shell
\ =====================================================================
\
\  This integration is loaded explicitly.  app-shell, screen, KDOS, and the
\  BIOS retain their ANSI-only dependency graph when it is absent.  A caller
\  supplies an initialized PT session, an APTSCB adapter, and this owner
\  storage; no hidden session or fixed terminal geometry is allocated here.
\
\  Prefix: APTAS- (public), _APTAS- (internal)

PROVIDED akashic-tui-app-shell-apt1

REQUIRE app-shell.f
REQUIRE screen-backend-apt1.f
REQUIRE check-mode.f
REQUIRE rich-terminal/frame-refresh.f
REQUIRE ../text/utf8.f
REQUIRE ../utils/memory-span.f

PT-EVENT-SIZE 64 <> ABORT" APTAS: event ABI mismatch"

\ The generic shell descriptor is the prefix of caller-owned APTAS storage.
ASHELL-TERMINAL-DESC-SIZE CONSTANT _APTAS-O-ADAPTER
ASHELL-TERMINAL-DESC-SIZE 8 + CONSTANT _APTAS-O-SESSION
ASHELL-TERMINAL-DESC-SIZE 16 + CONSTANT _APTAS-O-MAGIC
ASHELL-TERMINAL-DESC-SIZE 24 + CONSTANT _APTAS-O-EVENT
ASHELL-TERMINAL-DESC-SIZE 88 + CONSTANT _APTAS-O-TEXT-A
ASHELL-TERMINAL-DESC-SIZE 96 + CONSTANT _APTAS-O-TEXT-U
ASHELL-TERMINAL-DESC-SIZE 104 + CONSTANT _APTAS-O-TEXT-PHASE
ASHELL-TERMINAL-DESC-SIZE 112 + CONSTANT _APTAS-O-TEXT-PASTE
ASHELL-TERMINAL-DESC-SIZE 120 + CONSTANT _APTAS-O-PTR-X
ASHELL-TERMINAL-DESC-SIZE 128 + CONSTANT _APTAS-O-PTR-Y
ASHELL-TERMINAL-DESC-SIZE 136 + CONSTANT _APTAS-O-PTR-CHANGED
ASHELL-TERMINAL-DESC-SIZE 144 + CONSTANT _APTAS-O-PTR-KIND
ASHELL-TERMINAL-DESC-SIZE 152 + CONSTANT _APTAS-O-PTR-WHEEL-Y
ASHELL-TERMINAL-DESC-SIZE 160 + CONSTANT _APTAS-O-SOURCE-LEASE
ASHELL-TERMINAL-DESC-SIZE 168 + CONSTANT _APTAS-O-CONTROL-CONTEXT
ASHELL-TERMINAL-DESC-SIZE 176 + CONSTANT _APTAS-O-CONTROL-XT
ASHELL-TERMINAL-DESC-SIZE 184 + CONSTANT _APTAS-O-PTR-BUTTONS
ASHELL-TERMINAL-DESC-SIZE 192 + CONSTANT _APTAS-O-PTR-MODS
ASHELL-TERMINAL-DESC-SIZE 200 + CONSTANT _APTAS-O-PTR-DRAG
\ What the owner has said of safe mode (check-mode.f): the reason it said,
\ 0 before it has said one, and whether it has said that a check found
\ something damaged.
ASHELL-TERMINAL-DESC-SIZE 208 + CONSTANT _APTAS-O-SAFE-SAID
ASHELL-TERMINAL-DESC-SIZE 216 + CONSTANT _APTAS-O-DAMAGE-SAID
ASHELL-TERMINAL-DESC-SIZE 224 + CONSTANT _APTAS-O-LAYOUT-QID
ASHELL-TERMINAL-DESC-SIZE 232 + CONSTANT _APTAS-O-LAYOUT-APPLIED
ASHELL-TERMINAL-DESC-SIZE 240 + CONSTANT APTAS-SIZE

HEX 4150544153000001 CONSTANT _APTAS-MAGIC DECIMAL

: _APTAS.ADAPTER      ( owner -- field ) _APTAS-O-ADAPTER + ;
: _APTAS.SESSION      ( owner -- field ) _APTAS-O-SESSION + ;
: _APTAS.MAGIC        ( owner -- field ) _APTAS-O-MAGIC + ;
: _APTAS.EVENT        ( owner -- event ) _APTAS-O-EVENT + ;
: _APTAS.TEXT-A       ( owner -- field ) _APTAS-O-TEXT-A + ;
: _APTAS.TEXT-U       ( owner -- field ) _APTAS-O-TEXT-U + ;
: _APTAS.TEXT-PHASE   ( owner -- field ) _APTAS-O-TEXT-PHASE + ;
: _APTAS.TEXT-PASTE   ( owner -- field ) _APTAS-O-TEXT-PASTE + ;
: _APTAS.PTR-X        ( owner -- field ) _APTAS-O-PTR-X + ;
: _APTAS.PTR-Y        ( owner -- field ) _APTAS-O-PTR-Y + ;
: _APTAS.PTR-CHANGED  ( owner -- field ) _APTAS-O-PTR-CHANGED + ;
: _APTAS.PTR-KIND     ( owner -- field ) _APTAS-O-PTR-KIND + ;
: _APTAS.PTR-WHEEL-Y  ( owner -- field ) _APTAS-O-PTR-WHEEL-Y + ;
: _APTAS.SOURCE-LEASE ( owner -- field ) _APTAS-O-SOURCE-LEASE + ;
: _APTAS.CONTROL-CONTEXT ( owner -- field ) _APTAS-O-CONTROL-CONTEXT + ;
: _APTAS.CONTROL-XT   ( owner -- field ) _APTAS-O-CONTROL-XT + ;
: _APTAS.PTR-BUTTONS  ( owner -- field ) _APTAS-O-PTR-BUTTONS + ;
: _APTAS.PTR-MODS     ( owner -- field ) _APTAS-O-PTR-MODS + ;
: _APTAS.PTR-DRAG     ( owner -- field ) _APTAS-O-PTR-DRAG + ;
: _APTAS.SAFE-SAID    ( owner -- field ) _APTAS-O-SAFE-SAID + ;
: _APTAS.DAMAGE-SAID  ( owner -- field ) _APTAS-O-DAMAGE-SAID + ;
: _APTAS.LAYOUT-QID   ( owner -- field ) _APTAS-O-LAYOUT-QID + ;
: _APTAS.LAYOUT-APPLIED ( owner -- field ) _APTAS-O-LAYOUT-APPLIED + ;

: APTAS-VALID?  ( owner -- flag )
    DUP 0= IF DROP FALSE EXIT THEN
    DUP ASHELL-TERMINAL-VALID? 0= IF DROP FALSE EXIT THEN
    DUP _APTAS.MAGIC @ _APTAS-MAGIC <> IF DROP FALSE EXIT THEN
    DUP _APTAS.ADAPTER @ DUP APTSCB-VALID? 0= IF
        2DROP FALSE EXIT
    THEN
    APTSCB-SESSION@ OVER _APTAS.SESSION @ <> IF DROP FALSE EXIT THEN
    DUP _APTAS.CONTROL-CONTEXT @ 0<>
    OVER _APTAS.CONTROL-XT @ 0<> = NIP ;

VARIABLE _APTAS-C
VARIABLE _APTAS-EV
VARIABLE _APTAS-STATUS
VARIABLE _APTAS-HAS
VARIABLE _APTAS-STATE
VARIABLE _APTAS-TYPE
VARIABLE _APTAS-CODE
VARIABLE _APTAS-MODS
VARIABLE _APTAS-CP
VARIABLE _APTAS-A
VARIABLE _APTAS-U
VARIABLE _APTAS-CLOSE-REASON
VARIABLE _APTAS-CONTROL-ROW
VARIABLE _APTAS-CONTROL-COL
VARIABLE _APTAS-CONTROL-HAS
VARIABLE _APTAS-CONTROL-REVISION

: _APTAS-MAP-STATUS  ( pt-status -- status )
    DUP PT-S-OK = IF DROP SCB-S-OK EXIT THEN
    DUP PT-S-WOULD-BLOCK = IF DROP SCB-S-WOULD-BLOCK EXIT THEN
    DUP PT-S-INVALID = IF DROP SCB-S-INVALID EXIT THEN
    DROP SCB-S-SESSION-LOST ;

: _APTAS-STATE-OWNS?  ( owner -- flag )
    _APTAS.SESSION @ PT-OWNS? ;

: _APTAS-RETURN-PT  ( pt-status -- status owns-stream )
    _APTAS-MAP-STATUS
    _APTAS-C @ _APTAS-STATE-OWNS? ;

: _APTAS-EVENT!  ( type code mods -- )
    _APTAS-MODS ! _APTAS-CODE ! _APTAS-TYPE !
    _APTAS-TYPE @ _APTAS-EV @ !
    _APTAS-CODE @ _APTAS-EV @ 8 + !
    _APTAS-MODS @ _APTAS-EV @ 16 + ! ;

: _APTAS-LOCAL-MODS  ( wire-mods -- local-mods )
    _APTAS-MODS ! 0
    _APTAS-MODS @ 1 AND IF KEY-MOD-SHIFT OR THEN
    _APTAS-MODS @ 2 AND IF KEY-MOD-CTRL OR THEN
    _APTAS-MODS @ 4 AND IF KEY-MOD-ALT OR THEN ;

VARIABLE _APTAS-SYMBOL
: _APTAS-NAMED-KEY?  ( symbol -- keycode flag )
    _APTAS-SYMBOL !
    _APTAS-SYMBOL @ 0x110001 = IF KEY-BACKSPACE TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110002 = IF KEY-TAB       TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110003 = IF KEY-ENTER     TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110004 = IF KEY-ESC       TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110005 = IF KEY-INS       TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110006 = IF KEY-DEL       TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110007 = IF KEY-HOME      TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110008 = IF KEY-END       TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110009 = IF KEY-PGUP      TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x11000A = IF KEY-PGDN      TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x11000B = IF KEY-LEFT      TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x11000C = IF KEY-RIGHT     TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x11000D = IF KEY-UP        TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x11000E = IF KEY-DOWN      TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110020 = IF KEY-F1        TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110021 = IF KEY-F2        TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110022 = IF KEY-F3        TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110023 = IF KEY-F4        TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110024 = IF KEY-F5        TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110025 = IF KEY-F6        TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110026 = IF KEY-F7        TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110027 = IF KEY-F8        TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110028 = IF KEY-F9        TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x110029 = IF KEY-F10       TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x11002A = IF KEY-F11       TRUE EXIT THEN
    _APTAS-SYMBOL @ 0x11002B = IF KEY-F12       TRUE EXIT THEN
    0 FALSE ;

: _APTAS-MAP-KEY  ( -- has-event )
    _APTAS-C @ _APTAS.EVENT PT-EVENT-VALUE1@ 3 = IF FALSE EXIT THEN
    _APTAS-C @ _APTAS.EVENT PT-EVENT-VALUE0@ DUP _APTAS-SYMBOL !
    _APTAS-NAMED-KEY? IF
        _APTAS-CODE ! KEY-T-SPECIAL _APTAS-TYPE !
    ELSE
        DROP _APTAS-SYMBOL @ _APTAS-CODE ! KEY-T-CHAR _APTAS-TYPE !
    THEN
    _APTAS-C @ _APTAS.EVENT PT-EVENT-VALUE3@
    _APTAS-LOCAL-MODS _APTAS-MODS !
    _APTAS-TYPE @ _APTAS-CODE @ _APTAS-MODS @ _APTAS-EVENT!
    TRUE ;

: _APTAS-TEXT-PENDING?  ( owner -- flag )
    _APTAS.TEXT-PHASE @ 0<> ;

: _APTAS-LOAD-TEXT  ( -- )
    _APTAS-C @ _APTAS.EVENT PT-EVENT-DATA@
    _APTAS-C @ _APTAS.TEXT-U !
    _APTAS-C @ _APTAS.TEXT-A !
    _APTAS-C @ _APTAS.EVENT PT-EVENT-VALUE0@ 1 AND 0<>
    DUP _APTAS-C @ _APTAS.TEXT-PASTE !
    IF 1 ELSE 2 THEN _APTAS-C @ _APTAS.TEXT-PHASE ! ;

: _APTAS-POLL-TEXT  ( -- has-event )
    _APTAS-C @ _APTAS.TEXT-PHASE @ 1 = IF
        2 _APTAS-C @ _APTAS.TEXT-PHASE !
        KEY-T-PASTE KEY-PASTE-START 0 _APTAS-EVENT!
        TRUE EXIT
    THEN
    _APTAS-C @ _APTAS.TEXT-PHASE @ 2 = IF
        _APTAS-C @ _APTAS.TEXT-A @ _APTAS-C @ _APTAS.TEXT-U @
        UTF8-DECODE
        _APTAS-U ! _APTAS-A ! _APTAS-CP !
        _APTAS-A @ _APTAS-C @ _APTAS.TEXT-A !
        _APTAS-U @ _APTAS-C @ _APTAS.TEXT-U !
        _APTAS-U @ 0= IF
            _APTAS-C @ _APTAS.TEXT-PASTE @ IF 3 ELSE 0 THEN
            _APTAS-C @ _APTAS.TEXT-PHASE !
        THEN
        KEY-T-CHAR _APTAS-CP @ 0 _APTAS-EVENT!
        TRUE EXIT
    THEN
    _APTAS-C @ _APTAS.TEXT-PHASE @ 3 = IF
        0 _APTAS-C @ _APTAS.TEXT-PHASE !
        FALSE _APTAS-C @ _APTAS.TEXT-PASTE !
        KEY-T-PASTE KEY-PASTE-END 0 _APTAS-EVENT!
        TRUE EXIT
    THEN
    FALSE ;

: _APTAS-I16  ( u -- n )
    0xFFFF AND DUP 0x8000 AND IF 0xFFFF INVERT OR THEN ;

: _APTAS-POINTER-COORDS?  ( -- flag )
    _APTAS-C @ _APTAS.PTR-X @ 0<
    _APTAS-C @ _APTAS.PTR-Y @ 0< OR IF FALSE EXIT THEN
    _APTAS-C @ _APTAS.PTR-X @ 0xFFFF U>
    _APTAS-C @ _APTAS.PTR-Y @ 0xFFFF U> OR IF FALSE EXIT THEN
    _APTAS-C @ _APTAS.PTR-X @ SCR-W U<
    _APTAS-C @ _APTAS.PTR-Y @ SCR-H U< AND ;

: _APTAS-POINTER-EVENT!  ( code -- )
    _APTAS-CODE !
    _APTAS-C @ _APTAS.PTR-X @ 1+ KEY-MOUSE-X !
    _APTAS-C @ _APTAS.PTR-Y @ 1+ KEY-MOUSE-Y !
    _APTAS-C @ _APTAS.PTR-Y @ 16 LSHIFT
    _APTAS-C @ _APTAS.PTR-X @ OR _APTAS-MODS !
    KEY-T-MOUSE _APTAS-CODE @ _APTAS-MODS @ _APTAS-EVENT! ;

\ Presses and drags carry Shift, Alt, and Ctrl the way an SGR terminal
\ reports them, so one widget handler serves both input paths.
: _APTAS-MODIFIED  ( code -- code' )
    _APTAS-C @ _APTAS.PTR-MODS @
    DUP 1 AND IF SWAP KEY-MOUSE-MOD-SHIFT OR SWAP THEN
    DUP 4 AND IF SWAP KEY-MOUSE-MOD-ALT OR SWAP THEN
    2 AND IF KEY-MOUSE-MOD-CTRL OR THEN ;

: _APTAS-NEXT-BUTTON  ( -- button has-button )
    _APTAS-C @ _APTAS.PTR-CHANGED @ 1 AND IF
        _APTAS-C @ _APTAS.PTR-CHANGED DUP @ 1 INVERT AND SWAP !
        KEY-MOUSE-LEFT TRUE EXIT
    THEN
    _APTAS-C @ _APTAS.PTR-CHANGED @ 2 AND IF
        _APTAS-C @ _APTAS.PTR-CHANGED DUP @ 2 INVERT AND SWAP !
        KEY-MOUSE-MIDDLE TRUE EXIT
    THEN
    _APTAS-C @ _APTAS.PTR-CHANGED @ 4 AND IF
        _APTAS-C @ _APTAS.PTR-CHANGED DUP @ 4 INVERT AND SWAP !
        KEY-MOUSE-RIGHT TRUE EXIT
    THEN
    0 FALSE ;

: _APTAS-POLL-POINTER  ( -- has-event )
    _APTAS-POINTER-COORDS? 0= IF
        0 _APTAS-C @ _APTAS.PTR-CHANGED !
        0 _APTAS-C @ _APTAS.PTR-WHEEL-Y !
        0 _APTAS-C @ _APTAS.PTR-DRAG !
        FALSE EXIT
    THEN
    _APTAS-NEXT-BUTTON IF
        _APTAS-C @ _APTAS.PTR-KIND @ 3 = IF
            DROP KEY-MOUSE-RELEASE
        ELSE
            _APTAS-MODIFIED
        THEN
        _APTAS-POINTER-EVENT! TRUE EXIT
    THEN DROP
    _APTAS-C @ _APTAS.PTR-WHEEL-Y @ DUP IF
        DUP 0< IF
            1+ _APTAS-C @ _APTAS.PTR-WHEEL-Y !
            KEY-MOUSE-SCROLL-UP
        ELSE
            1- _APTAS-C @ _APTAS.PTR-WHEEL-Y !
            KEY-MOUSE-SCROLL-DN
        THEN
        _APTAS-POINTER-EVENT! TRUE EXIT
    THEN DROP
    _APTAS-C @ _APTAS.PTR-DRAG @ IF
        0 _APTAS-C @ _APTAS.PTR-DRAG !
        KEY-MOUSE-DRAG _APTAS-MODIFIED _APTAS-POINTER-EVENT! TRUE EXIT
    THEN
    FALSE ;

: _APTAS-LOAD-POINTER  ( -- )
    _APTAS-C @ _APTAS.EVENT PT-EVENT-VALUE0@
    _APTAS-C @ _APTAS.PTR-X !
    _APTAS-C @ _APTAS.EVENT PT-EVENT-VALUE1@
    _APTAS-C @ _APTAS.PTR-Y !
    _APTAS-C @ _APTAS.EVENT PT-EVENT-VALUE2@ 16 RSHIFT 7 AND
    _APTAS-C @ _APTAS.PTR-CHANGED !
    _APTAS-C @ _APTAS.EVENT PT-EVENT-VALUE2@ 7 AND
    _APTAS-C @ _APTAS.PTR-BUTTONS !
    _APTAS-C @ _APTAS.EVENT PT-EVENT-VALUE3@ 0x3F AND
    _APTAS-C @ _APTAS.PTR-MODS !
    _APTAS-C @ _APTAS.EVENT PT-EVENT-VALUE3@ 16 RSHIFT 0xFFFF AND
    _APTAS-C @ _APTAS.PTR-KIND !
    _APTAS-C @ _APTAS.EVENT PT-EVENT-VALUE3@ 48 RSHIFT _APTAS-I16
    _APTAS-C @ _APTAS.PTR-WHEEL-Y !
    \ Motion is an application event only while the primary button is held.
    _APTAS-C @ _APTAS.PTR-KIND @ 1 =
    _APTAS-C @ _APTAS.PTR-CHANGED @ 0= AND
    _APTAS-C @ _APTAS.PTR-BUTTONS @ 1 AND 0<> AND
    _APTAS-C @ _APTAS.PTR-DRAG ! ;

\ A native control resolver is composition-supplied and renderer-neutral.
\ It receives only the typed retained identity, the event kind, and its
\ caller context.  It returns one absolute cell inside the exact
\ acknowledged control target and that target's semantic content revision,
\ or not-found when the kind does not suit the control.  Mapping the cell to
\ the established mouse descriptor keeps application, host, UCTX, UIDL,
\ focus, and dirtying behavior on their ordinary path; a text event adds
\ only its item key and scalar offset, and an item event its item key and
\ action.  A field adjustment carries its complete signed count in one
\ ordinary event at the acknowledged value slot.
: _APTAS-CONTROL-CELL?  ( -- flag )
    _APTAS-C @ _APTAS.EVENT PT-CONTROL-EVENT-OWNER@
    _APTAS-C @ _APTAS.EVENT PT-CONTROL-EVENT-GENERATION@
    _APTAS-C @ _APTAS.EVENT PT-CONTROL-EVENT-ID@
    _APTAS-C @ _APTAS.EVENT PT-CONTROL-EVENT-KIND@
    _APTAS-C @ _APTAS.CONTROL-CONTEXT @
    _APTAS-C @ _APTAS.CONTROL-XT @ EXECUTE
    _APTAS-CONTROL-HAS ! _APTAS-CONTROL-REVISION !
    _APTAS-CONTROL-COL ! _APTAS-CONTROL-ROW !
    _APTAS-CONTROL-HAS @ 0= IF FALSE EXIT THEN
    _APTAS-CONTROL-ROW @ 0< _APTAS-CONTROL-COL @ 0< OR IF FALSE EXIT THEN
    _APTAS-CONTROL-ROW @ 0xFFFF U>
    _APTAS-CONTROL-COL @ 0xFFFF U> OR IF FALSE EXIT THEN
    _APTAS-CONTROL-ROW @ SCR-H U<
    _APTAS-CONTROL-COL @ SCR-W U< AND 0= IF FALSE EXIT THEN
    _APTAS-CONTROL-COL @ _APTAS-C @ _APTAS.PTR-X !
    _APTAS-CONTROL-ROW @ _APTAS-C @ _APTAS.PTR-Y !
    TRUE ;

\ A position names text the terminal saw; it is stale unless the
\ acknowledged target still carries that content revision.
: _APTAS-TEXT-EVENT  ( code -- has-event )
    _APTAS-C @ _APTAS.EVENT PT-CONTROL-EVENT-CONTENT-REVISION@
        _APTAS-CONTROL-REVISION @ <> IF DROP FALSE EXIT THEN
    _APTAS-C @ _APTAS.EVENT PT-CONTROL-EVENT-ITEM-KEY@ KEY-MOUSE-TEXT-KEY !
    _APTAS-C @ _APTAS.EVENT PT-CONTROL-EVENT-OFFSET@ KEY-MOUSE-TEXT-OFFSET !
    _APTAS-POINTER-EVENT! TRUE ;

\ An item event names a stable key the terminal saw.  Like a position, it is
\ stale unless the acknowledged target still carries that content revision.
: _APTAS-ITEM-EVENT  ( action -- has-event )
    _APTAS-C @ _APTAS.EVENT PT-CONTROL-EVENT-CONTENT-REVISION@
        _APTAS-CONTROL-REVISION @ <> IF DROP FALSE EXIT THEN
    KEY-MOUSE-ITEM-ACTION !
    _APTAS-C @ _APTAS.EVENT PT-CONTROL-EVENT-ITEM-KEY@ KEY-MOUSE-ITEM-KEY !
    KEY-MOUSE-ITEM _APTAS-POINTER-EVENT! TRUE ;

\ One adjustment is one model operation, including counts larger than a
\ wheel detent.  Its nonzero revision must name the acknowledged content;
\ neither a malformed tail nor a zero count may publish a sideband value.
\ Preserve that revision for the ordinary widget's current-model check:
\ another queued event may still name this ACK after the first changes it.
: _APTAS-FIELD-EVENT  ( -- has-event )
    _APTAS-C @ _APTAS.EVENT PT-CONTROL-EVENT-CONTENT-REVISION@
    DUP 0= IF DROP FALSE EXIT THEN
    _APTAS-CONTROL-REVISION @ <> IF FALSE EXIT THEN
    _APTAS-C @ _APTAS.EVENT PT-CONTROL-EVENT-ADJUSTMENT@
    DUP 0= IF DROP FALSE EXIT THEN
    KEY-MOUSE-FIELD-ADJUSTMENT !
    _APTAS-CONTROL-REVISION @ KEY-MOUSE-FIELD-REVISION !
    KEY-MOUSE-FIELD-ADJUST _APTAS-POINTER-EVENT! TRUE ;

: _APTAS-MAP-CONTROL  ( -- has-event )
    _APTAS-C @ _APTAS.CONTROL-XT @ 0= IF FALSE EXIT THEN
    _APTAS-CONTROL-CELL? 0= IF FALSE EXIT THEN
    _APTAS-C @ _APTAS.EVENT PT-CONTROL-EVENT-KIND@ CASE
        PT-CONTROL-ACTIVATE OF KEY-MOUSE-LEFT _APTAS-POINTER-EVENT! TRUE ENDOF
        PT-CONTROL-PLACE OF KEY-MOUSE-TEXT-PLACE _APTAS-TEXT-EVENT ENDOF
        PT-CONTROL-EXTEND OF KEY-MOUSE-TEXT-EXTEND _APTAS-TEXT-EVENT ENDOF
        PT-CONTROL-FOLLOW OF KEY-MOUSE-TEXT-FOLLOW _APTAS-TEXT-EVENT ENDOF
        PT-CONTROL-SELECT OF KEY-ITEM-SELECT _APTAS-ITEM-EVENT ENDOF
        PT-CONTROL-OPEN OF KEY-ITEM-OPEN _APTAS-ITEM-EVENT ENDOF
        PT-CONTROL-EXPAND OF KEY-ITEM-EXPAND _APTAS-ITEM-EVENT ENDOF
        PT-CONTROL-COLLAPSE OF KEY-ITEM-COLLAPSE _APTAS-ITEM-EVENT ENDOF
        PT-CONTROL-CHECK OF KEY-ITEM-CHECK _APTAS-ITEM-EVENT ENDOF
        PT-CONTROL-ADJUST OF _APTAS-FIELD-EVENT ENDOF
        PT-CONTROL-SCROLL OF
            \ Each detent becomes one ordinary wheel step at the root cell.
            0 _APTAS-C @ _APTAS.PTR-CHANGED !
            0 _APTAS-C @ _APTAS.PTR-DRAG !
            _APTAS-C @ _APTAS.EVENT PT-CONTROL-EVENT-WHEEL-Y@
                _APTAS-C @ _APTAS.PTR-WHEEL-Y !
            _APTAS-POLL-POINTER
        ENDOF
        FALSE SWAP
    ENDCASE ;

\ Raw input callback installed in keys.f.  It exposes only PT's retained
\ pre-switch bytes while enhanced ownership is live.  Once PT is ANSI again,
\ it falls through to the BIOS UART after draining that bounded retention.
: _APTAS-RAW-POLL  ( owner -- byte has-byte )
    DUP APTAS-VALID? 0= IF DROP 0 FALSE EXIT THEN
    DUP _APTAS.SESSION @ PT-LEGACY-POLL IF NIP TRUE EXIT THEN
    2DROP
    PT-STREAM-OWNED? 0= IF
        KEY? IF KEY TRUE ELSE 0 FALSE THEN
    ELSE
        0 FALSE
    THEN ;

: _APTAS-PREFLIGHT  ( owner -- status ansi-safe )
    DUP APTAS-VALID? 0= IF DROP SCB-S-INVALID FALSE EXIT THEN
    DUP _APTAS.SESSION @ PT-STATE@ PT-ST-ANSI <> IF
        DROP SCB-S-SESSION-LOST FALSE EXIT
    THEN DROP
    PT-STREAM-OWNED? IF SCB-S-WOULD-BLOCK TRUE EXIT THEN
    SCB-S-OK TRUE ;

\ _APTAS-HOLDS? ( owner -- flag )
\   True while the owner holds the rest of a text or pointer event it has
\   received, which its next polls give: a text's further characters, a
\   press's further buttons, a scroll's further detents or a drag's motion.
: _APTAS-HOLDS?  ( owner -- flag )
    DUP _APTAS-TEXT-PENDING? IF DROP TRUE EXIT THEN
    DUP _APTAS.PTR-CHANGED @ OVER _APTAS.PTR-WHEEL-Y @ OR
    SWAP _APTAS.PTR-DRAG @ OR 0<> ;

\ _APTAS-PENDING ( owner -- flag )
\   True while this owner holds work for its next service or poll that no
\   input interrupt announces: the rest of a text or pointer event, bytes
\   retained before the enhanced switch, or session and publisher work.  A
\   malformed owner reports work so the next service surfaces its error.
\   The shell asks it before idling, and a modal key read between polls.
: _APTAS-PENDING  ( owner -- flag )
    DUP APTAS-VALID? 0= IF DROP TRUE EXIT THEN
    DUP _APTAS-HOLDS? IF DROP TRUE EXIT THEN
    DUP _APTAS.SESSION @ PT-LEGACY-PENDING? IF DROP TRUE EXIT THEN
    _APTAS.ADAPTER @ APTSCB-PENDING? ;

\ _APTAS-HELD ( owner -- flag )
\   The shell's held callback.  A malformed owner holds nothing, so the
\   shell's paint never waits on it.
: _APTAS-HELD  ( owner -- flag )
    DUP APTAS-VALID? IF _APTAS-HOLDS? ELSE DROP FALSE THEN ;

DEFER _APTAS-KEY-POLL

: _APTAS-ACQUIRE  ( owner -- status owns-stream )
    DUP APTAS-VALID? 0= IF DROP SCB-S-INVALID FALSE EXIT THEN
    DUP _APTAS-C !
    DUP _APTAS.SOURCE-LEASE @ ?DUP IF
        OVER SWAP KEY-SOURCE-HELD? 0= IF
            DROP SCB-S-INVALID
            _APTAS-C @ _APTAS-STATE-OWNS? EXIT
        THEN
    ELSE
        DUP ['] _APTAS-RAW-POLL ['] _APTAS-KEY-POLL ['] _APTAS-PENDING
        KEY-SOURCE-ACQUIRE
        _APTAS-STATUS !
        _APTAS-STATUS @ KEY-SOURCE-S-OK <> IF
            2DROP SCB-S-INVALID
            _APTAS-C @ _APTAS-STATE-OWNS? EXIT
        THEN
        OVER _APTAS.SOURCE-LEASE !
    THEN
    _APTAS.SESSION @ PT-START DUP PT-S-OK <> IF
        _APTAS-RETURN-PT EXIT
    THEN DROP
    BEGIN
        _APTAS-C @ _APTAS.SESSION @ PT-SERVICE _APTAS-STATUS !
        _APTAS-C @ _APTAS.SESSION @ PT-STATE@ _APTAS-STATE !
        _APTAS-STATE @ PT-ST-ANSI = IF
            SCR-FORCE SCB-S-OK FALSE EXIT
        THEN
        _APTAS-STATE @ PT-ST-LOST = IF
            SCB-S-SESSION-LOST TRUE EXIT
        THEN
        _APTAS-C @ _APTAS.SESSION @ PT-ACTIVE? IF
            _APTAS-C @ _APTAS.ADAPTER @ APTSCB-BIND TRUE EXIT
        THEN
        _APTAS-STATUS @ DUP PT-S-OK <>
        OVER PT-S-WOULD-BLOCK <> AND IF
            _APTAS-RETURN-PT EXIT
        THEN DROP
        YIELD?
    AGAIN ;

\ Safe mode is a mode of the rich terminal's screen, so its owner says it:
\ once, on the first service that finds safe mode on, that it is on and
\ why, and once that a check found something damaged, naming it.  The
\ record is check-mode.f's: CHK-SAFE-MODE holds the reason and CHK-DAMAGE
\ the first structure a check found damaged.  A notice that names things
\ is built in a heap block grown to its parts; the app shell keeps its
\ own copy of a notice's text, so the block goes back once the notice is
\ said.  When memory cannot hold the block, the notice says a short,
\ fixed text instead, true without the parts it could not hold.
10000 CONSTANT _APTAS-SAFE-NOTICE-MS
VARIABLE _APTAS-SAFE-TEXT       \ the block, or 0
VARIABLE _APTAS-SAFE-ROOM       \ the bytes it holds
VARIABLE _APTAS-SAFE-TEXT-U     \ the bytes of text in it
VARIABLE _APTAS-SAFE-SHORT      \ set once memory could not hold a part
0 _APTAS-SAFE-TEXT ! 0 _APTAS-SAFE-ROOM !
0 _APTAS-SAFE-TEXT-U ! 0 _APTAS-SAFE-SHORT !

: _APTAS-ST-FREE  ( -- )
    _APTAS-SAFE-TEXT @ ?DUP IF FREE THEN
    0 _APTAS-SAFE-TEXT ! 0 _APTAS-SAFE-ROOM ! 0 _APTAS-SAFE-TEXT-U ! ;
: _APTAS-ST-BEGIN  ( -- )  _APTAS-ST-FREE 0 _APTAS-SAFE-SHORT ! ;

\ Room for U more bytes: the block doubles, or takes what is needed when
\ that is more, its text copied.  False when memory cannot hold it.
: _APTAS-ST-ROOM  ( u -- ok? )
    _APTAS-SAFE-TEXT-U @ +
    DUP _APTAS-SAFE-ROOM @ > 0= IF DROP -1 EXIT THEN
    _APTAS-SAFE-ROOM @ 2* MAX 64 MAX
    DUP ALLOCATE IF 2DROP 0 EXIT THEN
    _APTAS-SAFE-TEXT @ ?DUP IF
        DUP 2 PICK _APTAS-SAFE-TEXT-U @ MOVE FREE
    THEN
    _APTAS-SAFE-TEXT ! _APTAS-SAFE-ROOM ! -1 ;

: _APTAS-ST+  ( a u -- )
    _APTAS-SAFE-SHORT @ IF 2DROP EXIT THEN
    DUP _APTAS-ST-ROOM 0= IF 2DROP -1 _APTAS-SAFE-SHORT ! EXIT THEN
    _APTAS-SAFE-TEXT @ _APTAS-SAFE-TEXT-U @ + SWAP DUP >R MOVE
    R> _APTAS-SAFE-TEXT-U +! ;

\ Say the notice built, or SHORT when memory could not hold all of it.
: _APTAS-ST-SAY  ( short-a short-u -- )
    _APTAS-SAFE-SHORT @ IF
        _APTAS-SAFE-NOTICE-MS ASHELL-TOAST-WARNING
    ELSE
        2DROP _APTAS-SAFE-TEXT @ _APTAS-SAFE-TEXT-U @
        _APTAS-SAFE-NOTICE-MS ASHELL-TOAST-WARNING
    THEN
    _APTAS-ST-FREE ;

: _APTAS-SAY-FIXED  ( a u -- )  _APTAS-SAFE-NOTICE-MS ASHELL-TOAST-WARNING ;
: _APTAS-SAFE-SHORT$  ( -- a u )
    S" Safe mode is on: every frame is built in full and checked. Memory was too short for the rest of this notice." ;

\ What a full refresh found (rich-terminal/frame-refresh.f): the
\ application, the family and the element where a change nothing reported
\ was on screen, and whether memory could not keep the names.
: _APTAS-SAY-MISSED  ( -- )
    S" Safe mode is on: a full refresh found a change nothing reported, in "
    _APTAS-ST+
    RFSH-TITLE-U @ IF
        RFSH-TITLE RFSH-TITLE-U @ _APTAS-ST+ S"  (" _APTAS-ST+
        RFSH-WHAT-A @ RFSH-WHAT-U @ _APTAS-ST+
        RFSH-ID-U @ IF S" , " _APTAS-ST+ RFSH-ID RFSH-ID-U @ _APTAS-ST+ THEN
        S" )" _APTAS-ST+
    ELSE
        RFSH-WHAT-A @ RFSH-WHAT-U @ _APTAS-ST+
        RFSH-ID-U @ IF
            S"  (" _APTAS-ST+ RFSH-ID RFSH-ID-U @ _APTAS-ST+ S" )" _APTAS-ST+
        THEN
    THEN
    RFSH-NAMES-SHORT @ IF S" ; memory could not keep its names" _APTAS-ST+ THEN
    S" . Every frame is now built in full and checked." _APTAS-ST+ ;
: _APTAS-SAY-SAFE  ( reason -- )
    DUP CHK-WHY-CONFIG = IF DROP
        S" Safe mode is on, as the system settings ask: every frame is built in full and checked."
        _APTAS-SAY-FIXED EXIT
    THEN
    DUP CHK-WHY-BOOT = IF DROP
        S" Safe mode is on, as asked at boot: every frame is built in full and checked."
        _APTAS-SAY-FIXED EXIT
    THEN
    _APTAS-ST-BEGIN
    CHK-WHY-MISSED = IF
        _APTAS-SAY-MISSED _APTAS-SAFE-SHORT$ _APTAS-ST-SAY EXIT
    THEN
    S" Safe mode is on: a check found " _APTAS-ST+ CHK-DAMAGE _APTAS-ST+
    S"  damaged. Every frame is now built in full and checked." _APTAS-ST+
    _APTAS-SAFE-SHORT$ _APTAS-ST-SAY ;
: _APTAS-SAY-DAMAGE  ( -- )
    _APTAS-ST-BEGIN
    S" A check found " _APTAS-ST+ CHK-DAMAGE _APTAS-ST+
    S"  damaged, and the screen did not use it." _APTAS-ST+
    S" A check found something damaged, and the screen did not use it. Memory was too short to name it."
    _APTAS-ST-SAY ;
: _APTAS-SAFE-TICK  ( owner -- )
    CHK-SAFE-MODE @ ?DUP IF
        OVER _APTAS.SAFE-SAID @ 0= IF
            2DUP SWAP _APTAS.SAFE-SAID !
            \ An anomaly's notice names what was damaged already.
            DUP CHK-WHY-ANOMALY = IF -1 2 PICK _APTAS.DAMAGE-SAID ! THEN
            _APTAS-SAY-SAFE DROP EXIT
        THEN DROP
    THEN
    CHK-DAMAGE-COUNT @ 0= OVER _APTAS.DAMAGE-SAID @ OR IF DROP EXIT THEN
    -1 SWAP _APTAS.DAMAGE-SAID ! _APTAS-SAY-DAMAGE ;

: _APTAS-LAYOUT-SEND  ( owner -- )
    DUP _APTAS.LAYOUT-QID @ 1+ DUP 0= IF DROP 1 THEN
    2DUP SWAP _APTAS.LAYOUT-QID !
    SWAP _APTAS.SESSION @ PT-LAYOUT-QUERY DROP ;

: _APTAS-LAYOUT-APPLY  ( answer-a owner -- )
    OVER @ OVER _APTAS.LAYOUT-APPLIED @ = IF 2DROP EXIT THEN
    OVER @ SWAP _APTAS.LAYOUT-APPLIED !
    >R
    R@ 12 + W@  R@ 14 + W@  R@ 16 + W@  R@ 18 + W@
    R@ 20 + W@  R@ 22 + W@  R@ 24 + W@  R> 26 + W@
    SCR-LAYOUT-METRICS! IF
        _ASHELL-HAS-UIDL @ IF UTUI-RELAYOUT THEN
        ASHELL-DIRTY!
    THEN ;

: _APTAS-LAYOUT-TICK  ( owner -- )
    DUP _APTAS.SESSION @ PT-RET-LAYOUT-METRICS? 0= IF DROP EXIT THEN
    DUP _APTAS.SESSION @ PT-LAYOUT-STATE@
    DUP PT-LAYOUT-NONE = IF DROP _APTAS-LAYOUT-SEND EXIT THEN
    PT-LAYOUT-ANSWERED = IF
        DUP _APTAS.SESSION @ PT-LAYOUT-ANSWER@
        32 = IF SWAP _APTAS-LAYOUT-APPLY ELSE 2DROP THEN
    ELSE DROP THEN ;

: _APTAS-SERVICE  ( owner -- status owns-stream )
    DUP APTAS-VALID? 0= IF DROP SCB-S-INVALID FALSE EXIT THEN
    DUP _APTAS-C !
    DUP _APTAS.SESSION @ PT-STATE@ PT-ST-LOST = IF
        DROP SCB-S-SESSION-LOST TRUE EXIT
    THEN
    DUP _APTAS-TEXT-PENDING? IF
        DUP _APTAS.SESSION @ PT-OWNS? IF
            DROP SCB-S-OK TRUE
        ELSE
            DROP SCB-S-SESSION-LOST TRUE
        THEN EXIT
    THEN
    _APTAS.ADAPTER @ APTSCB-SERVICE _APTAS-STATUS !
    _APTAS-C @ _APTAS.SESSION @ PT-STATE@ _APTAS-STATE !
    _APTAS-STATE @ PT-ST-ANSI = IF
        SCR-LAYOUT-RESET
        PT-STREAM-OWNED? IF SCB-S-SESSION-LOST TRUE EXIT THEN
        SCB-S-OK FALSE EXIT
    THEN
    _APTAS-STATE @ PT-ST-ACTIVE = IF _APTAS-C @ _APTAS-LAYOUT-TICK THEN
    _APTAS-STATE @ PT-ST-LOST = IF SCB-S-SESSION-LOST TRUE EXIT THEN
    _APTAS-C @ _APTAS-SAFE-TICK
    _APTAS-STATUS @ TRUE ;

: _APTAS-POLL-EVENT  ( event owner -- status has-event )
    DUP APTAS-VALID? 0= IF 2DROP SCB-S-INVALID FALSE EXIT THEN
    _APTAS-C ! _APTAS-EV !
    \ Bytes captured before the enhanced switch precede every framed event.
    \ The installed key source exposes only that retained prefix while PT owns
    \ the raw UART, so this preserves order without admitting binary frames.
    _APTAS-EV @ _APTAS-C @ DUP _APTAS.SOURCE-LEASE @
    KEY-SOURCE-RAW-POLL IF SCB-S-OK TRUE EXIT THEN
    _APTAS-C @ _APTAS-TEXT-PENDING? IF
        _APTAS-POLL-TEXT SCB-S-OK SWAP EXIT
    THEN
    _APTAS-C @ _APTAS.PTR-CHANGED @
    _APTAS-C @ _APTAS.PTR-WHEEL-Y @ OR
    _APTAS-C @ _APTAS.PTR-DRAG @ OR IF
        _APTAS-POLL-POINTER SCB-S-OK SWAP EXIT
    THEN
    _APTAS-C @ _APTAS.EVENT
    _APTAS-C @ _APTAS.SESSION @ PT-EVENT-POLL
    _APTAS-HAS ! _APTAS-STATUS !
    _APTAS-STATUS @ PT-S-OK <> IF
        _APTAS-STATUS @ _APTAS-MAP-STATUS FALSE EXIT
    THEN
    _APTAS-HAS @ 0= IF SCB-S-OK FALSE EXIT THEN
    _APTAS-C @ _APTAS.EVENT PT-EVENT-TYPE@ DUP PT-EVENT-KEY = IF
        DROP _APTAS-MAP-KEY SCB-S-OK SWAP EXIT
    THEN
    DUP PT-EVENT-TEXT = IF
        DROP _APTAS-LOAD-TEXT _APTAS-POLL-TEXT SCB-S-OK SWAP EXIT
    THEN
    DUP PT-EVENT-POINTER = IF
        DROP _APTAS-LOAD-POINTER _APTAS-POLL-POINTER SCB-S-OK SWAP EXIT
    THEN
    DUP PT-EVENT-RESIZE = IF
        DROP
        _APTAS-C @ _APTAS.SESSION @ DUP PT-RET-LAYOUT-METRICS? IF
            PT-LAYOUT-STATE@ PT-LAYOUT-PENDING <> IF
                _APTAS-C @ _APTAS-LAYOUT-SEND
            THEN
        ELSE DROP THEN
        KEY-T-RESIZE
        _APTAS-C @ _APTAS.EVENT PT-EVENT-VALUE0@
        _APTAS-C @ _APTAS.EVENT PT-EVENT-VALUE1@
        _APTAS-EVENT!
        SCB-S-OK TRUE EXIT
    THEN
    DUP PT-EVENT-CONTROL = IF
        DROP _APTAS-MAP-CONTROL SCB-S-OK SWAP EXIT
    THEN
    PT-EVENT-FOCUS = IF SCB-S-OK FALSE EXIT THEN
    SCB-S-INVALID FALSE ;

\ Every event the owner gives is input, after which a full refresh is
\ owed once input is quiet (rich-terminal/frame-refresh.f).
: _APTAS-POLL  ( event owner -- status has-event )
    _APTAS-POLL-EVENT DUP IF RFSH-INPUT THEN ;

\ The shell's service: the owner's, then a full refresh's check when one
\ falls due on a live rich screen with no paint pending and no event part
\ given (rich-terminal/frame-refresh.f).  A check takes a while, and input
\ that came during it is bound to the frame on screen; the owner's service
\ runs again after it, so this pass's poll gives that input before a tick
\ or paint later in the pass can draw past that frame.  A modal key read
\ between polls runs the owner's service alone: the application waiting
\ for the key is in the middle of its own work, and its documents may be
\ half changed.
VARIABLE _APTAS-PS-OWNER
: _APTAS-PASS-SERVICE  ( owner -- status owns-stream )
    DUP _APTAS-PS-OWNER ! _APTAS-SERVICE
    OVER SCB-S-OK = OVER AND IF
        _APTAS-PS-OWNER @ _APTAS.SESSION @ PT-STATE@ PT-ST-ACTIVE = IF
            _APTAS-PS-OWNER @ _APTAS-HOLDS? 0= IF
                ASHELL-PAINT-PENDING? 0= RFSH-SERVICE IF
                    2DROP _APTAS-PS-OWNER @ _APTAS-SERVICE
                THEN
            THEN
        THEN
    THEN ;

\ _APTAS-DEADLINE ( owner -- ms|-1 )
\   The shell's deadline callback: when the next full refresh falls due on
\   a live rich screen, or -1.
: _APTAS-DEADLINE  ( owner -- ms|-1 )
    DUP APTAS-VALID? 0= IF DROP -1 EXIT THEN
    _APTAS.SESSION @ PT-STATE@ PT-ST-ACTIVE <> IF -1 EXIT THEN
    RFSH-DEADLINE ;

: _APTAS-STATUS-THROW  ( status -- )
    -3300 SWAP - THROW ;

: _APTAS-KEY-POLL-IMPL  ( event owner -- has-event )
    DUP _APTAS-C !
    DUP _APTAS-SERVICE
    _APTAS-HAS ! _APTAS-STATUS !
    _APTAS-STATUS @ DUP SCB-S-OK <>
    OVER SCB-S-WOULD-BLOCK <> AND IF
        >R 2DROP R> _APTAS-STATUS-THROW
    THEN DROP
    _APTAS-HAS @ IF
        _APTAS-POLL
        _APTAS-HAS ! _APTAS-STATUS !
        _APTAS-STATUS @ SCB-S-OK = IF _APTAS-HAS @ EXIT THEN
        _APTAS-STATUS @ SCB-S-WOULD-BLOCK = IF FALSE EXIT THEN
        _APTAS-STATUS @ _APTAS-STATUS-THROW
    THEN
    DUP _APTAS.SOURCE-LEASE @ KEY-SOURCE-RAW-POLL ;

' _APTAS-KEY-POLL-IMPL IS _APTAS-KEY-POLL

: _APTAS-CLOSE  ( reason owner -- status owns-stream )
    DUP APTAS-VALID? 0= IF 2DROP SCB-S-INVALID FALSE EXIT THEN
    _APTAS-C ! _APTAS-CLOSE-REASON !
    0 _APTAS-C @ _APTAS.TEXT-PHASE !
    0 _APTAS-C @ _APTAS.PTR-CHANGED !
    0 _APTAS-C @ _APTAS.PTR-WHEEL-Y !
    0 _APTAS-C @ _APTAS.PTR-DRAG !
    SCR-LAYOUT-RESET
    BEGIN
        _APTAS-C @ _APTAS.SESSION @ PT-STATE@ _APTAS-STATE !
        _APTAS-STATE @ PT-ST-ANSI = IF
            PT-STREAM-OWNED? IF SCB-S-SESSION-LOST TRUE EXIT THEN
            SCR-ANSI SCB-S-OK FALSE EXIT
        THEN
        _APTAS-STATE @ PT-ST-LOST = IF
            SCB-S-SESSION-LOST TRUE EXIT
        THEN
        _APTAS-C @ _APTAS.SESSION @ PT-OWNS? 0= IF
            SCB-S-SESSION-LOST TRUE EXIT
        THEN
        _APTAS-CLOSE-REASON @ _APTAS-C @ _APTAS.ADAPTER @
            APTSCB-CLOSE-STEP _APTAS-STATUS !
        _APTAS-C @ _APTAS.SESSION @ PT-STATE@ _APTAS-STATE !
        _APTAS-STATE @ PT-ST-ANSI = IF
            PT-STREAM-OWNED? IF SCB-S-SESSION-LOST TRUE EXIT THEN
            SCR-ANSI SCB-S-OK FALSE EXIT
        THEN
        _APTAS-STATE @ PT-ST-LOST = IF
            SCB-S-SESSION-LOST TRUE EXIT
        THEN
        _APTAS-STATUS @ DUP SCB-S-OK <>
        OVER SCB-S-WOULD-BLOCK <> AND IF
            _APTAS-C @ _APTAS-STATE-OWNS? EXIT
        THEN DROP
        YIELD?
    AGAIN ;

VARIABLE _APTASI-ADAPTER
VARIABLE _APTASI-OWNER
VARIABLE _APTASI-SESSION

: _APTASI-STORAGE-VALID?  ( -- flag )
    _APTASI-OWNER @ 7 AND IF FALSE EXIT THEN
    _APTASI-OWNER @ APTAS-SIZE MSPAN-NONWRAPPING? 0= IF FALSE EXIT THEN
    _APTASI-OWNER @ APTAS-SIZE
    _APTASI-ADAPTER @ APTSCB-SIZE MSPAN-OVERLAP? IF FALSE EXIT THEN
    _APTASI-OWNER @ APTAS-SIZE _APTASI-SESSION @
        PT-STORAGE-DISJOINT? ;

\ APTAS-INIT ( adapter owner -- status )
\   Construct an inert optional owner.  PT-INIT and APTSCB-INIT must already
\   have succeeded.  Negotiation begins only when ASHELL-RUN reaches acquire.
: APTAS-INIT  ( adapter owner -- status )
    _APTASI-OWNER ! _APTASI-ADAPTER !
    _APTASI-ADAPTER @ APTSCB-VALID? 0= IF SCB-S-INVALID EXIT THEN
    _APTASI-ADAPTER @ APTSCB-SESSION@ DUP 0= IF
        DROP SCB-S-INVALID EXIT
    THEN _APTASI-SESSION !
    _APTASI-SESSION @ PT-STATE@ PT-ST-ANSI <> IF
        SCB-S-INVALID EXIT
    THEN
    _APTASI-OWNER @ 0= IF SCB-S-INVALID EXIT THEN
    _APTASI-STORAGE-VALID? 0= IF SCB-S-INVALID EXIT THEN
    _APTASI-OWNER @ APTAS-SIZE 0 FILL
    _APTASI-ADAPTER @ _APTASI-OWNER @ _APTAS.ADAPTER !
    _APTASI-SESSION @ _APTASI-OWNER @ _APTAS.SESSION !
    _APTASI-OWNER @
    ['] _APTAS-PREFLIGHT ['] _APTAS-ACQUIRE ['] _APTAS-PASS-SERVICE
    ['] _APTAS-POLL ['] _APTAS-CLOSE ['] _APTAS-PENDING ['] _APTAS-HELD
    ['] _APTAS-DEADLINE
    _APTASI-OWNER @ ASHELL-TERMINAL-INIT
    DUP SCB-S-OK <> IF EXIT THEN DROP
    _APTAS-MAGIC _APTASI-OWNER @ _APTAS.MAGIC !
    SCB-S-OK ;

VARIABLE _APTASCR-CONTEXT
VARIABLE _APTASCR-XT
VARIABLE _APTASCR-OWNER

\ APTAS-CONTROL-ROUTE! ( context resolver-xt owner -- status )
\   Bind an inert owner to a generic retained-control resolver.  The resolver
\   contract is
\   ( owner generation control-id event-kind context -- row col revision found? )
\   where revision is the target's semantic content revision.  Binding is
\   refused after this exact owner has entered the shell lifecycle.
: APTAS-CONTROL-ROUTE!  ( context resolver-xt owner -- status )
    _APTASCR-OWNER ! _APTASCR-XT ! _APTASCR-CONTEXT !
    _APTASCR-OWNER @ APTAS-VALID? 0= IF SCB-S-INVALID EXIT THEN
    _APTASCR-CONTEXT @ 0= _APTASCR-XT @ 0= OR IF SCB-S-INVALID EXIT THEN
    _APTASCR-OWNER @ ASHELL-TERMINAL@ = IF SCB-S-INVALID EXIT THEN
    _APTASCR-CONTEXT @ _APTASCR-OWNER @ _APTAS.CONTROL-CONTEXT !
    _APTASCR-XT @ _APTASCR-OWNER @ _APTAS.CONTROL-XT !
    _APTASCR-OWNER @ APTAS-VALID? IF SCB-S-OK ELSE SCB-S-INVALID THEN ;

: APTAS-INSTALL  ( owner -- status )
    DUP APTAS-VALID? 0= IF DROP SCB-S-INVALID EXIT THEN
    ASHELL-TERMINAL! ;

: _APTAS-RELEASE-SOURCE  ( -- status )
    _APTAS-C @ _APTAS.SOURCE-LEASE @ DUP 0= IF
        DROP SCB-S-OK
    ELSE
        _APTAS-C @ SWAP KEY-SOURCE-RELEASE _APTAS-STATUS !
        _APTAS-STATUS @ KEY-SOURCE-S-OK = IF
            0 _APTAS-C @ _APTAS.SOURCE-LEASE !
            SCB-S-OK
        ELSE
            _APTAS-STATUS @ KEY-SOURCE-S-BUSY = IF
                SCB-S-WOULD-BLOCK
            ELSE
                SCB-S-INVALID
            THEN
        THEN
    THEN ;

: APTAS-UNINSTALL  ( owner -- status )
    DUP APTAS-VALID? 0= IF DROP SCB-S-INVALID EXIT THEN
    _APTAS-C !
    _APTAS-C @ ASHELL-TERMINAL@ <> IF SCB-S-INVALID EXIT THEN
    ASHELL-TERMINAL-OWNS? IF SCB-S-INVALID EXIT THEN
    _APTAS-C @ ASHELL-TERMINAL-RELEASE-CHECK
    DUP SCB-S-OK <> IF EXIT THEN DROP
    _APTAS-C @ _APTAS.SESSION @ PT-LEGACY-PENDING? IF
        SCB-S-WOULD-BLOCK EXIT
    THEN
    _APTAS-RELEASE-SOURCE _APTAS-STATUS !
    _APTAS-STATUS @ SCB-S-OK <> IF _APTAS-STATUS @ EXIT THEN
    _APTAS-C @ ASHELL-TERMINAL-RELEASE ;
