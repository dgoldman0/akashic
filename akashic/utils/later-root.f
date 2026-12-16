\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  later-root.f - Modules a component loads after the boot
\ =====================================================================
\  Megapad-64 / KDOS Forth      Prefix: LATER- / _LATER-
\
\  A component may keep part of its code out of the boot and load it
\  the first time it is used: a later root, such as Desk's Bluesky
\  account part or Streams' Bluesky destination.  The component declares
\  the module with LATER-ROOT, by its path from the module source's
\  root, which begins with /:
\
\      LATER-ROOT _DESK-ACCOUNT-ROOT /tui/applets/desk/desk-account.f
\
\  The image tool reads the same line (toolchain/image/closure.py): an
\  image whose boot loads the declaring module carries the later root
\  and the modules it needs beyond the boot's on its system volume,
\  beside the boot's modules and in their form, and the boot loads none
\  of them.  A boot volume holds only what its boot loads, so an image
\  without the system volume does not carry a later root, and the module
\  source then does not find it.
\
\  Public API:
\    LATER-ROOT      ( "name" "path" -- )  NAME ( -- later ) names PATH
\    LATER-PATH$     ( later -- a u )      the path, from the root
\    LATER-CARRIED?  ( later -- flag )     whether the module source finds it
\    LATER-LOAD      ( later -- ior )      load it as a boot's REQUIRE does
\
\  LATER-CARRIED? asks the selected module source for the module as
\  KDOS's loader would (MegaPad docs/module-source-contract.md): while
\  MODULE-TOKENS is set, its token form first, the path with a t added,
\  then the path itself.  The source's current directory is left as it
\  was.  A component asks before it loads, so that it can say the part is
\  not in this system instead of trying.
\
\  LATER-LOAD loads the module through KDOS's module loader, which reads
\  its token form when the system has one.  It answers 0 once the loader
\  returned, nonzero for what the load threw, which the loader has rolled
\  back, and -1 when no memory is left to ask.  A module the source does
\  not find is reported by the loader and loads nothing, and a module
\  already loaded loads nothing again.  A component therefore tells
\  whether its part is there by what the part does as it loads, such as
\  registering its entries, rather than by the answer.  Module loading is
\  core-0 work, as REQUIRE is.
\ =====================================================================

PROVIDED akashic-later-root

\ ---------------------------------------------------------------------
\ Declaring a later root
\ ---------------------------------------------------------------------

\ LATER-ROOT ( "name" "path" -- )
\   Defines NAME ( -- later ), the module at PATH from the module
\   source's root.  WORD leaves the path counted at HERE, which CREATE
\   left at NAME's body, so the body keeps it; HERE then moves to the
\   next cell.
: LATER-ROOT  ( "name" "path" -- )
    CREATE BL WORD C@ 1+ ALLOT
    HERE 7 + -8 AND HERE - ALLOT ;

: LATER-PATH$  ( later -- a u )  COUNT ;

\ ---------------------------------------------------------------------
\ Whether the module source finds it
\ ---------------------------------------------------------------------

\ The module source's operations, as MegaPad's module-source contract
\ states them.
( kind: later-resolve xt( path: span file: addr source: addr -- ior: n ) )
( kind: later-dir-get xt( source: addr -- token ) )
( kind: later-dir-set xt( token source: addr -- ) )
: _LATER.RESOLVE  ( source: addr -- holds: later-resolve )  MS.RESOLVE ;
: _LATER.DIR@     ( source: addr -- holds: later-dir-get )  MS.DIR@ ;
: _LATER.DIR!     ( source: addr -- holds: later-dir-set )  MS.DIR! ;

CREATE _LATER-FILE /MODULE-FILE ALLOT
\ A path with a t added: KDOS keeps paths to 255 bytes and their t.
CREATE _LATER-TPATH 264 ALLOT
VARIABLE _LATER-SOURCE
VARIABLE _LATER-DIR
VARIABLE _LATER-FOUND

: _LATER-RESOLVE?  ( path-a path-u -- flag )
    _LATER-FILE /MODULE-FILE 0 FILL
    _LATER-FILE _LATER-SOURCE @ DUP _LATER.RESOLVE @ EXECUTE 0= ;

: LATER-CARRIED?  ( later -- flag )
    LATER-PATH$
    MODULE-SOURCE @ DUP _LATER-SOURCE !
    DUP _LATER.DIR@ @ EXECUTE _LATER-DIR !
    0 _LATER-FOUND !
    MODULE-TOKENS @ 0<> OVER 256 < AND IF
        2DUP _LATER-TPATH SWAP MOVE
        116 _LATER-TPATH 2 PICK + C!
        _LATER-TPATH OVER 1+ _LATER-RESOLVE? _LATER-FOUND !
    THEN
    _LATER-FOUND @ IF 2DROP ELSE _LATER-RESOLVE? _LATER-FOUND ! THEN
    _LATER-DIR @ _LATER-SOURCE @ DUP _LATER.DIR! @ EXECUTE
    _LATER-FOUND @ ;

\ ---------------------------------------------------------------------
\ Loading it
\ ---------------------------------------------------------------------

VARIABLE _LATER-U

\ The text "REQUIRE " and the path, on the heap, for KDOS's loader.  The
\ text's block stays on the return stack while the loader runs, so a
\ module that loads a later root of its own as it loads frees its own.
: LATER-LOAD  ( later -- ior )
    LATER-PATH$
    DUP 8 + DUP _LATER-U ! ALLOCATE IF DROP 2DROP -1 EXIT THEN
    >R
    S" REQUIRE " R@ SWAP MOVE
    R@ 8 + SWAP MOVE
    R@ _LATER-U @ ['] EVALUATE CATCH DUP IF NIP NIP THEN
    R> FREE ;
