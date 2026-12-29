\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  console.f - Workshop Forth/Uroko Console Desk Applet (Part 7)
\ =====================================================================
\  Interactive Forth & Uroko console for Workshop:
\    - Evaluates Forth and Uroko lines safely via SOURCE-EVALUATE-CHECKED
\      wrapped in BIOS OUT-CAPTURE-START / OUT-CAPTURE-END so stdout
\      never leaks onto the APT-1 UART stream.
\    - Loads modules from the Practice's bound `modules`-role places
\      (preferring up-to-date MFTOKEN1 .ft token forms with source-beside
\      CRC-32 and BOOT-ID validation, falling back to source when edited,
\      and using KDOS REQUIRE on read-only system library places).
\    - Compiles user .f modules on-machine into .ft token files in the
\      writable `modules` place via KDOS TOKEN-RECORD-SOURCE and atomic
\      VREPL replacement.
\    - Reports live Uroko TASK execution engine ([Engine: LM-1] vs
\      [Engine: MegaPad]) via late-bound UROKO-TASK-STATS without ever
\      REQUIRING MegaPad's uroko.f directly.
\    - Renders exclusively through ordinary UIDL and canonical widgets
\      (LST-LOG scrollback transcript, PRM prompt, status bar).
\
\  Entry: CONSOLE-ENTRY ( desc -- )  for Desk
\         CONSOLE-RUN   ( -- )       standalone
\ =====================================================================

PROVIDED akashic-tui-console

REQUIRE ../../app-desc.f
REQUIRE ../../app-shell.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../keys.f
REQUIRE ../../region.f
REQUIRE ../../widget.f
REQUIRE ../../widgets/list.f
REQUIRE ../../widgets/prompt.f
REQUIRE ../../../runtime/chiplet-bridge.f
REQUIRE ../../../runtime/practice-binding.f
REQUIRE ../../../runtime/state-layout.f
REQUIRE ../../../utils/string.f
REQUIRE ../../../utils/fs/place-replace.f
REQUIRE ../../../utils/fs/vfs-access.f

\ =====================================================================
\  Constants and per-instance Desk state layout
\ =====================================================================

256 CONSTANT _CON-MAX-ROWS
 16 CONSTANT _CON-TAG-CAP
160 CONSTANT _CON-TEXT-CAP
192 CONSTANT _CON-ROW-SZ     \ +0 tag-u, +8 text-u, +16 tag[16], +32 text[160]

  0 CONSTANT _CON-R-TAG-U
  8 CONSTANT _CON-R-TEXT-U
 16 CONSTANT _CON-R-TAG
 32 CONSTANT _CON-R-TEXT

 8192 CONSTANT _CON-CAP-SIZE
32768 CONSTANT _CON-SRC-SIZE
65536 CONSTANT _CON-TOK-SIZE
  256 CONSTANT _CON-PROMPT-CAP

0 CONSTANT _CON-PRM-NONE
1 CONSTANT _CON-PRM-EVAL
2 CONSTANT _CON-PRM-LOAD
3 CONSTANT _CON-PRM-BUILD

\ Late-bound MegaPad uroko.f telemetry word (0 when uroko.f is absent).
VARIABLE _CON-XT-USTATS  ( holds: xt( -- total lm1 last-eng ) )
0 _CON-XT-USTATS !

CREATE _CON-NAMEBUF 64 ALLOT

: _CON-FIND-XT  ( addr len -- xt|0 )
    DUP 0= OVER 63 U> OR IF 2DROP 0 EXIT THEN
    DUP _CON-NAMEBUF C!
    _CON-NAMEBUF 1+ SWAP MOVE
    _CON-NAMEBUF FIND
    IF EXIT THEN
    DROP 0 ;

: _CON-BIND-LATE  ( -- )
    S" UROKO-TASK-STATS" _CON-FIND-XT _CON-XT-USTATS ! ;

: _CON-USTATS  ( -- total lm1 last-eng )
    _CON-XT-USTATS @ ?DUP IF EXECUTE EXIT THEN
    0 0 -1 ;

VARIABLE _CON-CURRENT-STATE
0 _CON-CURRENT-STATE !
VARIABLE _CON-CURRENT-INSTANCE
0 _CON-CURRENT-INSTANCE !

CMP-LAYOUT-BEGIN
_CON-CURRENT-STATE CMP-CELL: _CON-E-BODY
_CON-CURRENT-STATE CMP-CELL: _CON-E-SBAR
_CON-CURRENT-STATE CMP-CELL: _CON-E-TITLE
_CON-CURRENT-STATE CMP-CELL: _CON-E-STATE
_CON-CURRENT-STATE CMP-CELL: _CON-LIST
_CON-CURRENT-STATE CMP-CELL: _CON-LIST-RGN
_CON-CURRENT-STATE LST-COLUMN-SIZE 2 * CMP-FIELD: _CON-COLUMNS
_CON-CURRENT-STATE CMP-CELL: _CON-PROMPT
_CON-CURRENT-STATE CMP-CELL: _CON-PROMPT-RGN
_CON-CURRENT-STATE CMP-CELL: _CON-PROMPT-MODE
_CON-CURRENT-STATE _CON-PROMPT-CAP CMP-FIELD: _CON-PROMPT-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-ROWS-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-ROW-N
_CON-CURRENT-STATE CMP-CELL: _CON-ROW-SEQ
_CON-CURRENT-STATE CMP-CELL: _CON-CAP-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-SRC-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-TOK-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-LAST-ENG
_CON-CURRENT-STATE CMP-CELL: _CON-LM1-COUNT
_CON-CURRENT-STATE VREPL-SIZE CMP-FIELD: _CON-REPLACE
_CON-CURRENT-STATE 128 CMP-FIELD: _CON-ST-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-ST-U
_CON-CURRENT-STATE 256 CMP-FIELD: _CON-MSG-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-MSG-U
_CON-CURRENT-STATE 256 CMP-FIELD: _CON-PATH-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-PATH-U
_CON-CURRENT-STATE 260 CMP-FIELD: _CON-FTPATH-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-FTPATH-U
CMP-LAYOUT-SIZE CONSTANT _CON-STATE-SIZE

: _CON-ACTIVATE  ( instance -- )
    DUP _CON-CURRENT-INSTANCE !
    CINST-STATE _CON-CURRENT-STATE ! ;

\ =====================================================================
\  Small per-instance string builders
\ =====================================================================

: _CON-ST-RST  ( -- )  0 _CON-ST-U ! ;
: _CON-ST+  ( a u -- )
    128 _CON-ST-U @ - MIN 0 MAX
    DUP 0= IF 2DROP EXIT THEN
    DUP >R _CON-ST-BUF _CON-ST-U @ + SWAP MOVE R> _CON-ST-U +! ;

: _CON-MSG-RST  ( -- )  0 _CON-MSG-U ! ;
: _CON-MSG+  ( a u -- )
    256 _CON-MSG-U @ - MIN 0 MAX
    DUP 0= IF 2DROP EXIT THEN
    DUP >R _CON-MSG-BUF _CON-MSG-U @ + SWAP MOVE R> _CON-MSG-U +! ;

\ =====================================================================
\  Transcript ring storage (bounded 256 lines)
\ =====================================================================

: _CON-ROW-ADDR  ( idx -- addr )
    _CON-ROW-SZ * _CON-ROWS-BUF @ + ;

VARIABLE _CON-LOG-TA
VARIABLE _CON-LOG-TU
VARIABLE _CON-LOG-XA
VARIABLE _CON-LOG-XU

: _CON-LOG-ROW  ( tag-a tag-u text-a text-u -- )
    _CON-TEXT-CAP MIN 0 MAX _CON-LOG-XU ! _CON-LOG-XA !
    _CON-TAG-CAP  MIN 0 MAX _CON-LOG-TU ! _CON-LOG-TA !
    _CON-ROWS-BUF @ 0= IF EXIT THEN
    _CON-ROW-N @ _CON-MAX-ROWS >= IF
        1 _CON-ROW-ADDR 0 _CON-ROW-ADDR _CON-MAX-ROWS 1- _CON-ROW-SZ * MOVE
        _CON-MAX-ROWS 1- _CON-ROW-N !
    THEN
    _CON-ROW-N @ _CON-ROW-ADDR >R
    _CON-LOG-TU @ R@ _CON-R-TAG-U + !
    _CON-LOG-XU @ R@ _CON-R-TEXT-U + !
    _CON-LOG-TU @ 0> IF
        _CON-LOG-TA @ R@ _CON-R-TAG + _CON-LOG-TU @ MOVE
    THEN
    _CON-LOG-XU @ 0> IF
        _CON-LOG-XA @ R@ _CON-R-TEXT + _CON-LOG-XU @ MOVE
    THEN
    R> DROP
    1 _CON-ROW-N +!
    1 _CON-ROW-SEQ +! ;

VARIABLE _CON-SPL-A
VARIABLE _CON-SPL-U
VARIABLE _CON-SPL-P
VARIABLE _CON-SPL-S
VARIABLE _CON-SPL-L

: _CON-LOG-CAPTURED  ( addr len -- )
    _CON-SPL-U ! _CON-SPL-A !
    _CON-SPL-U @ 1 < IF EXIT THEN
    0 _CON-SPL-P ! 0 _CON-SPL-S !
    BEGIN _CON-SPL-P @ _CON-SPL-U @ < WHILE
        _CON-SPL-A @ _CON-SPL-P @ + C@ 10 = IF
            _CON-SPL-P @ _CON-SPL-S @ - _CON-SPL-L !
            _CON-SPL-L @ 0> IF
                _CON-SPL-A @ _CON-SPL-S @ + _CON-SPL-L @ + 1- C@ 13 = IF
                    -1 _CON-SPL-L +!
                THEN
            THEN
            _CON-SPL-L @ 0> IF
                S" out" _CON-SPL-A @ _CON-SPL-S @ + _CON-SPL-L @ _CON-LOG-ROW
            THEN
            _CON-SPL-P @ 1+ _CON-SPL-S !
        THEN
        1 _CON-SPL-P +!
    REPEAT
    _CON-SPL-S @ _CON-SPL-U @ < IF
        _CON-SPL-U @ _CON-SPL-S @ - _CON-SPL-L !
        _CON-SPL-L @ 0> IF
            _CON-SPL-A @ _CON-SPL-S @ + _CON-SPL-L @ + 1- C@ 13 = IF
                -1 _CON-SPL-L +!
            THEN
        THEN
        _CON-SPL-L @ 0> IF
            S" out" _CON-SPL-A @ _CON-SPL-S @ + _CON-SPL-L @ _CON-LOG-ROW
        THEN
    THEN ;

: _CON-UPDATE-STATUS  ( -- )
    _CON-E-TITLE @ ?DUP IF S" text" S" Console" UTUI-SET-ATTR THEN
    _CON-ST-RST
    CHIPLET-TASKS? IF S" LM-1 ready" ELSE S" MegaPad" THEN _CON-ST+
    _CON-XT-USTATS @ IF S"  | Uroko" _CON-ST+ THEN
    _CON-LAST-ENG @ 1 = IF
        S"  | [Engine: LM-1]" _CON-ST+
    ELSE
        _CON-LAST-ENG @ 0= IF
            S"  | [Engine: MegaPad]" _CON-ST+
        THEN
    THEN
    _CON-E-STATE @ ?DUP IF
        S" text" _CON-ST-BUF _CON-ST-U @ UTUI-SET-ATTR
    THEN ;

: _CON-SYNC-VIEW  ( -- )
    _CON-LIST @ ?DUP IF
        _CON-ROW-N @ OVER LST-ROWS!
        _CON-ROW-N @ 0> IF
            _CON-ROW-N @ 1- OVER LST-SELECT
        THEN
        WDG-DIRTY
    THEN
    _CON-UPDATE-STATUS ;

\ =====================================================================
\  Practice `modules` binding resolution & place-scoped file reads
\ =====================================================================

: _CON-MODULES-ROLE$  ( -- a u )  S" modules" ;

\ The binding record the Practice lends Console, or 0 outside a Practice.
: _CON-BINDINGS  ( -- record | 0 )
    S" org.akashic.practice.bindings" _CON-CURRENT-INSTANCE @ CINST-SERVICE
    DUP IF PBVIEW-RECORD THEN ;

VARIABLE _CON-MN-REC
VARIABLE _CON-MN-SET

\ Next granted place holding the Practice's "modules" role at or after
\ role entry AT: ( place at' ), or ( 0 -1 ) when none remain.
: _CON-MOD-NEXT  ( at -- place at' )
    _CON-CURRENT-INSTANCE @ CINST-PLACES DUP 0= IF 2DROP 0 -1 EXIT THEN _CON-MN-SET !
    _CON-BINDINGS DUP 0= IF 2DROP 0 -1 EXIT THEN _CON-MN-REC !
    BEGIN
        _CON-MODULES-ROLE$ ROT _CON-MN-REC @ PBND-ROLE-NEXT   ( table index at' )
        DUP 0< IF DROP 2DROP 0 -1 EXIT THEN
        ROT PBND-PLACES = IF                                  ( index at' )
            SWAP PBND-PLACES _CON-MN-REC @ PBND-NAME$         ( at' name-a name-u )
            _CON-MN-SET @ PLSET-FIND ?DUP IF                  ( at' place )
                SWAP EXIT
            THEN                                              ( at' )
        ELSE
            NIP                                               ( at' )
        THEN
    AGAIN ;

\ True when PLACE is a read-only binding over the active KDOS VFS module
\ source (e.g. the system volume's shipped libraries), so REQUIRE loads
\ from it with full relative-path tracking and .ft token preference.
: _CON-IS-SYSVOL-PLACE?  ( place -- flag )
    DUP PLACE-WRITABLE? IF DROP FALSE EXIT THEN
    PLACE-VFS DUP 0= IF EXIT THEN
    MODULE-SOURCE @ MS.CONTEXT @ = ;

: _CON-NORM-PATH  ( addr len -- )
    0 _CON-PATH-U !
    BEGIN
        DUP 0> IF OVER C@ BL <= ELSE FALSE THEN
    WHILE SWAP 1+ SWAP 1- REPEAT
    BEGIN
        DUP 0> IF 2DUP + 1- C@ BL <= ELSE FALSE THEN
    WHILE 1- REPEAT
    DUP 0= IF 2DROP EXIT THEN
    OVER C@ [CHAR] / <> IF
        [CHAR] / _CON-PATH-BUF C!
        1 _CON-PATH-U !
    THEN
    255 _CON-PATH-U @ - MIN 0 MAX
    DUP >R _CON-PATH-BUF _CON-PATH-U @ + SWAP MOVE
    R> _CON-PATH-U +! ;

: _CON-MAKE-FTPATH  ( -- )
    _CON-PATH-U @ 255 MIN DUP _CON-FTPATH-U !
    _CON-PATH-BUF _CON-FTPATH-BUF ROT MOVE
    [CHAR] t _CON-FTPATH-BUF _CON-FTPATH-U @ + C!
    1 _CON-FTPATH-U +! ;

VARIABLE _CON-RF-FD

\ Read a file relative to PLACE's folder into DST/CAP using PLACE-OPEN
\ so paths stay strictly confined to the bound place.
: _CON-READ-PLACE-FILE  ( path-a path-u dst cap place -- len ok? )
    DUP 0= IF DROP 2DROP 2DROP 0 FALSE EXIT THEN
    >R 2SWAP VFS-FF-READ R> PLACE-OPEN
    IF DROP 2DROP 0 FALSE EXIT THEN
    _CON-RF-FD !
    _CON-RF-FD @ VFA-READ-FILE?
    _CON-RF-FD @ VFS-CLOSE? DROP
    IF DROP 0 FALSE EXIT THEN
    TRUE ;

\ =====================================================================
\  Captured evaluation with Uroko engine detection
\ =====================================================================

VARIABLE _CON-EV-A
VARIABLE _CON-EV-U
VARIABLE _CON-EV-TOT0
VARIABLE _CON-EV-LM10
VARIABLE _CON-EV-CAPLEN
VARIABLE _CON-EV-ST
VARIABLE _CON-EV-EXC

: _CON-EVAL-SRC-BODY  ( -- )
    _CON-EV-A @ _CON-EV-U @ SOURCE-EVALUATE-CHECKED _CON-EV-ST ! ;

: _CON-EVAL-TOK-BODY  ( -- )
    _CON-EV-A @ _CON-EV-U @ TOKEN-EVALUATE-CHECKED _CON-EV-ST ! ;

: _CON-CHECK-ENGINE-DELTA  ( -- )
    _CON-USTATS >R
    DUP _CON-LM1-COUNT !
    DROP
    _CON-EV-TOT0 @ > IF
        R@ _CON-LAST-ENG !
        R> 1 = IF
            S" [Engine]" S" [Engine: LM-1] Uroko task ran on LM-1 chiplet"
        ELSE
            S" [Engine]" S" [Engine: MegaPad] Uroko task ran on MegaPad"
        THEN
        _CON-LOG-ROW
    ELSE
        R> DROP
    THEN ;

: _CON-RUN-CAPTURED-SRC  ( addr len -- status )
    _CON-EV-U ! _CON-EV-A !
    _CON-BIND-LATE
    _CON-USTATS DROP _CON-EV-LM10 ! _CON-EV-TOT0 !
    0 _CON-EV-ST !
    _CON-CAP-BUF @ _CON-CAP-SIZE OUT-CAPTURE-START
    ['] _CON-EVAL-SRC-BODY CATCH _CON-EV-EXC !
    OUT-CAPTURE-END _CON-EV-CAPLEN !
    _CON-CAP-BUF @ _CON-EV-CAPLEN @ _CON-LOG-CAPTURED
    _CON-EV-EXC @ IF
        S" [err]" S" Exception during evaluation" _CON-LOG-ROW
        EVAL-S-THROW EXIT
    THEN
    _CON-CHECK-ENGINE-DELTA
    _CON-EV-ST @ ;

: _CON-RUN-CAPTURED-TOK  ( addr len -- status )
    _CON-EV-U ! _CON-EV-A !
    _CON-BIND-LATE
    _CON-USTATS DROP _CON-EV-LM10 ! _CON-EV-TOT0 !
    0 _CON-EV-ST !
    _CON-CAP-BUF @ _CON-CAP-SIZE OUT-CAPTURE-START
    ['] _CON-EVAL-TOK-BODY CATCH _CON-EV-EXC !
    OUT-CAPTURE-END _CON-EV-CAPLEN !
    _CON-CAP-BUF @ _CON-EV-CAPLEN @ _CON-LOG-CAPTURED
    _CON-EV-EXC @ IF
        S" [err]" S" Exception during token replay" _CON-LOG-ROW
        EVAL-S-THROW EXIT
    THEN
    _CON-CHECK-ENGINE-DELTA
    _CON-EV-ST @ ;

\ =====================================================================
\  On-machine token build & module loading
\ =====================================================================

VARIABLE _CON-BT-SLEN
VARIABLE _CON-BT-TLEN
VARIABLE _CON-BT-ST
VARIABLE _CON-BT-EXC
VARIABLE _CON-BT-PL
VARIABLE _CON-BT-AT
VARIABLE _CON-BT-ANY
VARIABLE _CON-BT-RO-HIT

: _CON-BUILD-BODY  ( -- )
    _CON-SRC-BUF @ _CON-BT-SLEN @
    _CON-TOK-BUF @ _CON-TOK-SIZE
    TRUE TOKEN-RECORD-SOURCE
    _CON-BT-ST ! _CON-BT-TLEN ! ;

\ Resolve the target `modules` place holding _CON-PATH-BUF and read its
\ source into _CON-SRC-BUF.  Returns ( place slen status ):
\   0                found in a writable modules place; source loaded
\   EVAL-S-MISMATCH  only read-only modules place(s) match/exist
\   EVAL-S-TOKENS    no modules place bound (_CON-BT-ANY=0) or unreadable
: _CON-FIND-BUILD-TARGET  ( -- place slen status )
    0 _CON-BT-ANY ! 0 _CON-BT-RO-HIT !
    _CON-BINDINGS 0= IF
        _CON-CURRENT-INSTANCE @ CINST-HOME
        DUP 0= IF DROP 0 0 EVAL-S-TOKENS EXIT THEN
        -1 _CON-BT-ANY !
        DUP PLACE-WRITABLE? 0= IF DROP 0 0 EVAL-S-MISMATCH EXIT THEN
        >R _CON-PATH-BUF _CON-PATH-U @ _CON-SRC-BUF @ _CON-SRC-SIZE R@
        _CON-READ-PLACE-FILE IF
            R> SWAP 0 EXIT
        THEN
        DROP R> DROP 0 0 EVAL-S-TOKENS EXIT
    THEN
    0 _CON-BT-AT !
    BEGIN
        _CON-BT-AT @ _CON-MOD-NEXT _CON-BT-AT !
        ?DUP
    WHILE
        -1 _CON-BT-ANY !
        DUP PLACE-WRITABLE? IF
            >R _CON-PATH-BUF _CON-PATH-U @ _CON-SRC-BUF @ _CON-SRC-SIZE R@
            _CON-READ-PLACE-FILE IF
                R> SWAP 0 EXIT
            THEN
            DROP R> DROP
        ELSE
            >R _CON-PATH-BUF _CON-PATH-U @ R> PLACE-RESOLVE NIP 0= IF
                -1 _CON-BT-RO-HIT !
            THEN
        THEN
    REPEAT
    _CON-BT-ANY @ 0= IF 0 0 EVAL-S-TOKENS EXIT THEN
    _CON-BT-RO-HIT @ IF 0 0 EVAL-S-MISMATCH EXIT THEN
    0 _CON-BT-AT !
    BEGIN
        _CON-BT-AT @ _CON-MOD-NEXT _CON-BT-AT !
        ?DUP
    WHILE
        PLACE-WRITABLE? IF 0 0 EVAL-S-TOKENS EXIT THEN
    REPEAT
    0 0 EVAL-S-MISMATCH ;

: _CON-BUILD-TOKEN-CORE  ( path-a path-u -- status )
    _CON-NORM-PATH
    _CON-PATH-U @ 1 < IF
        S" [err]" S" Empty path for token build" _CON-LOG-ROW
        EVAL-S-TOKENS EXIT
    THEN
    _CON-FIND-BUILD-TARGET ?DUP IF
        >R 2DROP R@ EVAL-S-MISMATCH = IF
            S" [err]" S" Workspace is read-only" _CON-LOG-ROW
        ELSE
            _CON-BT-ANY @ 0= IF
                S" [err]" S" No modules place bound" _CON-LOG-ROW
            ELSE
                _CON-MSG-RST S" Cannot read " _CON-MSG+
                _CON-PATH-BUF _CON-PATH-U @ _CON-MSG+
                S" [err]" _CON-MSG-BUF _CON-MSG-U @ _CON-LOG-ROW
            THEN
        THEN
        R> EXIT
    THEN
    _CON-BT-SLEN ! _CON-BT-PL !
    _CON-BIND-LATE
    _CON-USTATS DROP _CON-EV-LM10 ! _CON-EV-TOT0 !
    0 _CON-BT-TLEN ! 0 _CON-BT-ST !
    _CON-CAP-BUF @ _CON-CAP-SIZE OUT-CAPTURE-START
    ['] _CON-BUILD-BODY CATCH _CON-BT-EXC !
    OUT-CAPTURE-END _CON-EV-CAPLEN !
    _CON-CAP-BUF @ _CON-EV-CAPLEN @ _CON-LOG-CAPTURED
    _CON-BT-EXC @ IF
        S" [err]" S" Exception while building token file" _CON-LOG-ROW
        EVAL-S-THROW EXIT
    THEN
    _CON-CHECK-ENGINE-DELTA
    _CON-BT-ST @ IF
        _CON-MSG-RST S" Token build failed (status " _CON-MSG+
        _CON-BT-ST @ NUM>STR _CON-MSG+ S" )" _CON-MSG+
        S" [err]" _CON-MSG-BUF _CON-MSG-U @ _CON-LOG-ROW
        _CON-BT-ST @ EXIT
    THEN
    _CON-MAKE-FTPATH
    _CON-FTPATH-BUF _CON-FTPATH-U @ _CON-BT-PL @ TRUE _CON-REPLACE PLACE-VREPL!
    IF
        S" [err]" S" Could not stage token file replacement" _CON-LOG-ROW
        EVAL-S-TOKENS EXIT
    THEN
    _CON-TOK-BUF @ _CON-BT-TLEN @ _CON-REPLACE VREPL-REPLACE
    _CON-REPLACE VREPL-FINI DROP
    DUP VREPL-S-OK <> OVER VREPL-S-COMMITTED-CLEANUP <> AND IF
        DROP
        S" [err]" S" Could not write token file" _CON-LOG-ROW
        EVAL-S-TOKENS EXIT
    THEN
    DROP
    _CON-MSG-RST S" Built " _CON-MSG+
    _CON-FTPATH-BUF _CON-FTPATH-U @ _CON-MSG+
    S"  (" _CON-MSG+ _CON-BT-TLEN @ NUM>STR _CON-MSG+
    S"  bytes, source-beside)" _CON-MSG+
    S" [build]" _CON-MSG-BUF _CON-MSG-U @ _CON-LOG-ROW
    0 ;

VARIABLE _CON-LM-PA
VARIABLE _CON-LM-PU
VARIABLE _CON-LM-PL
VARIABLE _CON-LM-AT
VARIABLE _CON-LM-SLEN
VARIABLE _CON-LM-TLEN
VARIABLE _CON-LM-TID

: _CON-SRC-TEXT-ID  ( addr len -- id )
    DUP >R CRC32-IEEE-BUF 32 LSHIFT R> XOR ;

: _CON-FT-CURRENT?  ( tok-a tok-u src-id -- flag )
    _CON-LM-TID !
    2DUP TOKEN-FILE? 0= IF 2DROP FALSE EXIT THEN
    DROP
    DUP TOKENS-CURRENT? 0= IF DROP FALSE EXIT THEN
    DUP TKF.FLAGS TKF-F-SOURCE-BESIDE AND 0= IF DROP TRUE EXIT THEN
    TKF.TEXT-ID _CON-LM-TID @ = ;

: _CON-REQUIRE-SYSVOL  ( path-a path-u -- status )
    _CON-MSG-RST S" REQUIRE " _CON-MSG+ _CON-MSG+
    _CON-MSG-BUF _CON-MSG-U @ _CON-RUN-CAPTURED-SRC
    DUP 0= IF
        S" [lib]" _CON-MSG-BUF _CON-MSG-U @ _CON-LOG-ROW
    ELSE
        _CON-MSG-RST S" REQUIRE failed (status " _CON-MSG+
        DUP NUM>STR _CON-MSG+ S" )" _CON-MSG+
        S" [err]" _CON-MSG-BUF _CON-MSG-U @ _CON-LOG-ROW
    THEN ;

: _CON-LOAD-FROM-PLACE  ( place -- status )
    _CON-LM-PL !
    _CON-MAKE-FTPATH
    _CON-FTPATH-BUF _CON-FTPATH-U @ _CON-TOK-BUF @ _CON-TOK-SIZE _CON-LM-PL @
    _CON-READ-PLACE-FILE IF
        _CON-LM-TLEN !
        _CON-TOK-BUF @ _CON-LM-TLEN @
        _CON-SRC-BUF @ _CON-LM-SLEN @ _CON-SRC-TEXT-ID
        _CON-FT-CURRENT? IF
            _CON-TOK-BUF @ _CON-LM-TLEN @ _CON-RUN-CAPTURED-TOK
            DUP 0= IF
                _CON-MSG-RST S" Loaded " _CON-MSG+
                _CON-FTPATH-BUF _CON-FTPATH-U @ _CON-MSG+
                S"  (token form)" _CON-MSG+
                S" [token]" _CON-MSG-BUF _CON-MSG-U @ _CON-LOG-ROW
            ELSE
                _CON-MSG-RST S" Token load failed (status " _CON-MSG+
                DUP NUM>STR _CON-MSG+ S" )" _CON-MSG+
                S" [err]" _CON-MSG-BUF _CON-MSG-U @ _CON-LOG-ROW
            THEN
            EXIT
        THEN
        _CON-MSG-RST _CON-FTPATH-BUF _CON-FTPATH-U @ _CON-MSG+
        S"  is out of date; loading source" _CON-MSG+
        S" [source]" _CON-MSG-BUF _CON-MSG-U @ _CON-LOG-ROW
    ELSE
        DROP
    THEN
    _CON-SRC-BUF @ _CON-LM-SLEN @ _CON-RUN-CAPTURED-SRC
    DUP 0= IF
        _CON-MSG-RST S" Loaded " _CON-MSG+
        _CON-PATH-BUF _CON-PATH-U @ _CON-MSG+
        S"  (source)" _CON-MSG+
        S" [source]" _CON-MSG-BUF _CON-MSG-U @ _CON-LOG-ROW
    ELSE
        _CON-MSG-RST S" Load failed (status " _CON-MSG+
        DUP NUM>STR _CON-MSG+ S" )" _CON-MSG+
        S" [err]" _CON-MSG-BUF _CON-MSG-U @ _CON-LOG-ROW
    THEN ;

: _CON-TRY-PLACE-LOAD  ( place -- status loaded? )
    DUP _CON-IS-SYSVOL-PLACE? IF
        _CON-PATH-BUF _CON-PATH-U @ ROT PLACE-RESOLVE NIP 0= IF
            _CON-PATH-BUF 1+ _CON-PATH-U @ 1- _CON-REQUIRE-SYSVOL TRUE EXIT
        THEN
        0 FALSE EXIT
    THEN
    >R _CON-PATH-BUF _CON-PATH-U @ _CON-SRC-BUF @ _CON-SRC-SIZE R@
    _CON-READ-PLACE-FILE IF
        _CON-LM-SLEN ! R> _CON-LOAD-FROM-PLACE TRUE EXIT
    THEN
    DROP R> DROP 0 FALSE ;

VARIABLE _CON-LM-ANY

: _CON-LOAD-MODULE-CORE  ( path-a path-u -- status )
    _CON-LM-PU ! _CON-LM-PA !
    _CON-LM-PA @ _CON-LM-PU @ _CON-NORM-PATH
    _CON-PATH-U @ 1 < IF
        S" [err]" S" Empty module path" _CON-LOG-ROW
        EVAL-S-TOKENS EXIT
    THEN
    0 _CON-LM-ANY !
    _CON-BINDINGS IF
        0 _CON-LM-AT !
        BEGIN
            _CON-LM-AT @ _CON-MOD-NEXT _CON-LM-AT !
            ?DUP
        WHILE
            -1 _CON-LM-ANY !
            _CON-TRY-PLACE-LOAD IF EXIT THEN DROP
        REPEAT
        _CON-LM-ANY @ 0= IF
            S" [err]" S" No modules place bound" _CON-LOG-ROW
            EVAL-S-TOKENS EXIT
        THEN
    ELSE
        _CON-CURRENT-INSTANCE @ CINST-HOME ?DUP IF
            -1 _CON-LM-ANY !
            _CON-TRY-PLACE-LOAD IF EXIT THEN DROP
        THEN
    THEN
    _CON-MSG-RST S" Cannot find " _CON-MSG+
    _CON-PATH-BUF _CON-PATH-U @ _CON-MSG+
    S" [err]" _CON-MSG-BUF _CON-MSG-U @ _CON-LOG-ROW
    EVAL-S-TOKENS ;

: _CON-PREFIX?  ( addr len pre-a pre-u -- flag )
    2 PICK OVER < IF 2DROP 2DROP FALSE EXIT THEN
    DUP >R 2SWAP DROP R> STR-STR= ;

: _CON-CLEAR  ( -- )
    0 _CON-ROW-N !
    S" [info]" S" Transcript cleared" _CON-LOG-ROW
    _CON-SYNC-VIEW ;

: _CON-EVAL-CORE  ( addr len -- status )
    DUP 1 < IF 2DROP 0 EXIT THEN
    S" >" 2OVER _CON-LOG-ROW
    2DUP S" :clear" STR-STR= IF
        2DROP _CON-CLEAR 0 EXIT
    THEN
    2DUP S" :load " _CON-PREFIX? IF
        SWAP 6 + SWAP 6 - _CON-LOAD-MODULE-CORE
        _CON-SYNC-VIEW EXIT
    THEN
    2DUP S" :build " _CON-PREFIX? IF
        SWAP 7 + SWAP 7 - _CON-BUILD-TOKEN-CORE
        _CON-SYNC-VIEW EXIT
    THEN
    _CON-RUN-CAPTURED-SRC
    DUP 0= IF
        S" ok" S" ok" _CON-LOG-ROW
    ELSE
        _CON-MSG-RST S" Error status " _CON-MSG+
        DUP NUM>STR _CON-MSG+
        S" [err]" _CON-MSG-BUF _CON-MSG-U @ _CON-LOG-ROW
    THEN
    _CON-SYNC-VIEW ;

\ =====================================================================
\  Public programmatic API (for tests and Workshop journeys)
\ =====================================================================

: CONSOLE-EVAL-TEXT  ( addr len instance -- status )
    _CON-ACTIVATE _CON-EVAL-CORE ;

: CONSOLE-LOAD-FILE  ( path-a path-u instance -- status )
    _CON-ACTIVATE _CON-LOAD-MODULE-CORE _CON-SYNC-VIEW ;

: CONSOLE-BUILD-TOKEN  ( path-a path-u instance -- status )
    _CON-ACTIVATE _CON-BUILD-TOKEN-CORE _CON-SYNC-VIEW ;

: CONSOLE-ROW-COUNT@  ( instance -- n )
    _CON-ACTIVATE _CON-ROW-N @ ;

: CONSOLE-ROW-TAG@  ( idx instance -- addr len )
    _CON-ACTIVATE
    DUP _CON-ROW-N @ U< 0= IF DROP 0 0 EXIT THEN
    _CON-ROW-ADDR DUP _CON-R-TAG + SWAP _CON-R-TAG-U + @ ;

: CONSOLE-ROW-TEXT@  ( idx instance -- addr len )
    _CON-ACTIVATE
    DUP _CON-ROW-N @ U< 0= IF DROP 0 0 EXIT THEN
    _CON-ROW-ADDR DUP _CON-R-TEXT + SWAP _CON-R-TEXT-U + @ ;

: CONSOLE-LAST-ENGINE@  ( instance -- engine )
    _CON-ACTIVATE _CON-LAST-ENG @ ;

: CONSOLE-LM1-TASKS@  ( instance -- n )
    _CON-ACTIVATE _CON-LM1-COUNT @ ;

\ =====================================================================
\  Canonical LST widget callbacks & prompt handlers
\ =====================================================================

: _CON-LST-KEY  ( index widget -- key )
    LST-CONTEXT@ _CON-ACTIVATE 1+ ;

: _CON-LST-FIELD  ( index column widget -- addr len )
    LST-CONTEXT@ _CON-ACTIVATE
    SWAP DUP _CON-ROW-N @ U< 0= IF 2DROP 0 0 EXIT THEN
    _CON-ROW-ADDR SWAP IF
        DUP _CON-R-TEXT + SWAP _CON-R-TEXT-U + @
    ELSE
        DUP _CON-R-TAG + SWAP _CON-R-TAG-U + @
    THEN ;

: _CON-COLUMNS-INIT  ( -- )
    _CON-COLUMNS LST-COLUMN-SIZE 2 * 0 FILL
    LST-TEXT-COLUMN _CON-COLUMNS LST-COLUMN-KIND + !
    S" Kind" _CON-COLUMNS LST-COLUMN-LABEL-U + ! _CON-COLUMNS LST-COLUMN-LABEL-A + !
    10 _CON-COLUMNS LST-COLUMN-WIDTH + !
    _CON-COLUMNS LST-COLUMN-SIZE +
    LST-TEXT-COLUMN OVER LST-COLUMN-KIND + !
    S" Output" 2 PICK LST-COLUMN-LABEL-U + ! OVER LST-COLUMN-LABEL-A + !
    DROP ;

: _CON-SHOW-PROMPT  ( mode label-a label-u -- )
    _CON-PROMPT @ 0= IF 2DROP DROP EXIT THEN
    ROT _CON-PROMPT-MODE !
    0 0 _CON-PROMPT @ PRM-SHOW ;

: _CON-DO-EVAL   ( elem -- ) DROP _CON-PRM-EVAL  S" Forth/Uroko>" _CON-SHOW-PROMPT ;
: _CON-DO-LOAD   ( elem -- ) DROP _CON-PRM-LOAD  S" Load module:" _CON-SHOW-PROMPT ;
: _CON-DO-BUILD  ( elem -- ) DROP _CON-PRM-BUILD S" Build .ft for:" _CON-SHOW-PROMPT ;
: _CON-DO-CLEAR  ( elem -- ) DROP _CON-CLEAR ;
: _CON-DO-QUIT   ( elem -- ) DROP ASHELL-QUIT ;
: _CON-DO-ABOUT  ( elem -- )
    DROP S" Workshop Console - Forth & Uroko on MegaPad + LM-1" 2600 ASHELL-TOAST ;

VARIABLE _CON-PS-A
VARIABLE _CON-PS-U
VARIABLE _CON-PS-MODE

: _CON-PROMPT-SUBMIT  ( prompt -- )
    PRM-GET-TEXT _CON-PS-U ! _CON-PS-A !
    _CON-E-SBAR @ ?DUP IF UIDL-MARK! THEN
    _CON-PROMPT-MODE @ _CON-PS-MODE !
    _CON-PRM-NONE _CON-PROMPT-MODE !
    _CON-PS-U @ 0> IF
        _CON-PS-MODE @ CASE
            _CON-PRM-EVAL  OF _CON-PS-A @ _CON-PS-U @ _CON-EVAL-CORE DROP ENDOF
            _CON-PRM-LOAD  OF _CON-PS-A @ _CON-PS-U @ _CON-LOAD-MODULE-CORE DROP _CON-SYNC-VIEW ENDOF
            _CON-PRM-BUILD OF _CON-PS-A @ _CON-PS-U @ _CON-BUILD-TOKEN-CORE DROP _CON-SYNC-VIEW ENDOF
        ENDCASE
    THEN
    _CON-E-BODY @ ?DUP IF UTUI-FOCUS! THEN ;

: _CON-PROMPT-CANCEL  ( prompt -- )
    DROP _CON-PRM-NONE _CON-PROMPT-MODE !
    _CON-E-SBAR @ ?DUP IF UIDL-MARK! THEN
    _CON-E-BODY @ ?DUP IF UTUI-FOCUS! THEN ;

\ =====================================================================
\  AppShell / Desk Lifecycle Callbacks
\ =====================================================================

: CONSOLE-INIT-CB  ( instance -- )
    _CON-ACTIVATE
    0 _CON-E-BODY ! 0 _CON-E-SBAR ! 0 _CON-E-TITLE ! 0 _CON-E-STATE !
    0 _CON-LIST ! 0 _CON-LIST-RGN !
    0 _CON-PROMPT ! 0 _CON-PROMPT-RGN ! _CON-PRM-NONE _CON-PROMPT-MODE !
    0 _CON-ROWS-BUF ! 0 _CON-ROW-N ! 0 _CON-ROW-SEQ !
    0 _CON-CAP-BUF ! 0 _CON-SRC-BUF ! 0 _CON-TOK-BUF !
    -1 _CON-LAST-ENG ! 0 _CON-LM1-COUNT !
    _CON-BIND-LATE

    _CON-MAX-ROWS _CON-ROW-SZ * ALLOCATE 0<> ABORT" console: rows alloc"
    DUP _CON-ROWS-BUF ! _CON-MAX-ROWS _CON-ROW-SZ * 0 FILL
    _CON-CAP-SIZE ALLOCATE 0<> ABORT" console: capture alloc" _CON-CAP-BUF !
    _CON-SRC-SIZE ALLOCATE 0<> ABORT" console: source alloc" _CON-SRC-BUF !
    _CON-TOK-SIZE ALLOCATE 0<> ABORT" console: token alloc" _CON-TOK-BUF !

    S" eval"        ['] _CON-DO-EVAL  UTUI-DO!
    S" load-module" ['] _CON-DO-LOAD  UTUI-DO!
    S" build-token" ['] _CON-DO-BUILD UTUI-DO!
    S" clear"       ['] _CON-DO-CLEAR UTUI-DO!
    S" quit"        ['] _CON-DO-QUIT  UTUI-DO!
    S" about"       ['] _CON-DO-ABOUT UTUI-DO!

    S" console-body" UTUI-BY-ID _CON-E-BODY !
    S" sbar"         UTUI-BY-ID _CON-E-SBAR !
    S" sbar-title"   UTUI-BY-ID _CON-E-TITLE !
    S" sbar-state"   UTUI-BY-ID _CON-E-STATE !

    _CON-E-SBAR @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW DUP _CON-PROMPT-RGN !
        _CON-PROMPT-BUF _CON-PROMPT-CAP PRM-NEW DUP _CON-PROMPT !
        ['] _CON-PROMPT-SUBMIT OVER PRM-ON-SUBMIT
        ['] _CON-PROMPT-CANCEL OVER PRM-ON-CANCEL
        15 23 ROT PRM-COLORS!
    THEN
    _CON-E-BODY @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW DUP _CON-LIST-RGN !
        ['] _CON-LST-KEY ['] _CON-LST-FIELD LST-NEW DUP _CON-LIST !
        _CON-CURRENT-INSTANCE @ OVER LST-CONTEXT!
        LST-LOG OVER LST-MODE!
        _CON-COLUMNS-INIT
        _CON-COLUMNS 2 2 PICK LST-COLUMNS!
        DUP _CON-E-BODY @ UTUI-WIDGET-SET
        _CON-E-BODY @ UTUI-FOCUS!
        DROP
    THEN
    S" [info]" S" Workshop Console ready. Enter/Ctrl+E evaluate, Ctrl+O load, Ctrl+B build .ft"
    _CON-LOG-ROW
    _CON-SYNC-VIEW ;

: CONSOLE-EVENT-CB  ( event instance -- consumed? )
    _CON-ACTIVATE
    _CON-PROMPT @ ?DUP IF
        DUP PRM-ACTIVE? IF
            WDG-HANDLE EXIT
        THEN
        DROP
    THEN
    DUP @ KEY-T-SPECIAL = IF
        DUP 8 + @ KEY-ENTER = IF
            DROP 0 _CON-DO-EVAL -1 EXIT
        THEN
    THEN
    DROP 0 ;

: CONSOLE-TICK-CB  ( instance -- )  DROP ;

: CONSOLE-PAINT-CB  ( instance -- )
    _CON-ACTIVATE
    _CON-PROMPT @ ?DUP 0= IF EXIT THEN
    DUP PRM-ACTIVE? 0= IF DROP EXIT THEN DROP
    _CON-E-SBAR @ ?DUP IF UTUI-ELEM-RGN _CON-PROMPT @ PRM-SET-BOUNDS THEN
    _CON-PROMPT @ WDG-DRAW ;

: CONSOLE-REQUEST-CLOSE-CB  ( reason instance -- decision )
    2DROP APP-CLOSE-D-ALLOW ;

: CONSOLE-SHUTDOWN-CB  ( instance -- )
    _CON-ACTIVATE
    _CON-E-BODY @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    _CON-LIST @ ?DUP IF LST-FREE 0 _CON-LIST ! THEN
    _CON-LIST-RGN @ ?DUP IF RGN-FREE 0 _CON-LIST-RGN ! THEN
    _CON-PROMPT @ ?DUP IF PRM-FREE 0 _CON-PROMPT ! THEN
    _CON-PROMPT-RGN @ ?DUP IF RGN-FREE 0 _CON-PROMPT-RGN ! THEN
    _CON-ROWS-BUF @ ?DUP IF FREE 0 _CON-ROWS-BUF ! THEN
    _CON-CAP-BUF  @ ?DUP IF FREE 0 _CON-CAP-BUF  ! THEN
    _CON-SRC-BUF  @ ?DUP IF FREE 0 _CON-SRC-BUF  ! THEN
    _CON-TOK-BUF  @ ?DUP IF FREE 0 _CON-TOK-BUF  ! THEN ;

CREATE CONSOLE-COMP-DESC COMP-DESC ALLOT

: _CON-COMP-SETUP  ( -- )
    CONSOLE-COMP-DESC COMP-DESC-INIT
    \ Console works in the Practice's bound `modules` places (granted by
    \ the binding record) and keeps its home only for standalone runs.
    PLACES-NEED-HOME CONSOLE-COMP-DESC COMP.PLACE-NEEDS !
    S" org.akashic.console"
    CONSOLE-COMP-DESC COMP.ID-U ! CONSOLE-COMP-DESC COMP.ID-A !
    S" 0.1.0"
    CONSOLE-COMP-DESC COMP.VERSION-U ! CONSOLE-COMP-DESC COMP.VERSION-A !
    _CON-STATE-SIZE CONSOLE-COMP-DESC COMP.STATE-SIZE ! ;

: CONSOLE-ENTRY  ( desc -- )
    _CON-COMP-SETUP
    DUP APP-DESC-INIT
    CONSOLE-COMP-DESC OVER APP.COMP-DESC !
    ['] CONSOLE-INIT-CB OVER APP.INIT-XT !
    ['] CONSOLE-EVENT-CB OVER APP.EVENT-XT !
    ['] CONSOLE-TICK-CB OVER APP.TICK-XT !
    ['] CONSOLE-PAINT-CB OVER APP.PAINT-XT !
    ['] CONSOLE-SHUTDOWN-CB OVER APP.SHUTDOWN-XT !
    ['] _CON-ACTIVATE OVER APP.ACTIVATE-XT !
    ['] CONSOLE-REQUEST-CLOSE-CB OVER APP.REQUEST-CLOSE-XT !
    S" tui/applets/console/console.uidl"
    ROT DUP >R APP.UIDL-FILE-U ! R@ APP.UIDL-FILE-A !
    0 R@ APP.WIDTH ! 0 R@ APP.HEIGHT !
    S" Console" R@ APP.TITLE-U ! R> APP.TITLE-A ! ;

CREATE CONSOLE-DESC APP-DESC ALLOT

: CONSOLE-RUN  ( -- )
    CONSOLE-DESC CONSOLE-ENTRY
    CONSOLE-DESC ASHELL-RUN ;
