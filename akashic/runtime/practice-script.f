\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  practice-script.f - Practice scripts register their step words
\ =====================================================================
\  A Practice may add scripts that act for its activity (release plan
\  item 5f).  A native script is a Forth module in an Akashic package
\  that, when it loads, registers its step word here under the script's
\  code id and a version, as an owner's realize module registers its
\  realize word (runtime/practice-realize.f).  A Practice's description
\  names a native script by its code id.  Enrollment
\  (runtime/practice-enroll.f) refuses a code id that no loaded module
\  registered, and writes the version registered into the policy's
\  Scripts table (runtime/practice-policy.f), so what the person
\  approves names one exact version of the code.  The image tool
\  composes the module of each script a description names from its
\  catalog of shipped scripts (toolchain/image/scripts.py), into the
\  image and into its enrollment boot.
\
\  A step word takes one interop value and answers one, with a status:
\  ( input -- output status ).  It never calls an operation itself: the
\  script runner, a component of its own, makes every call a script asks
\  for.  docs/runtime/practice-script.md is the contract.
\
\  The registry borrows each code id for good, so a script passes a
\  string its own definition holds.  A later registration of a code id
\  is found before an earlier one.
\
\  Public API:
\    PSCRIPT-REGISTER  ( id-a id-u version xt -- )
\    PSCRIPT-FIND      ( id-a id-u -- version xt )   0 0 for none
\    PSCRIPT-RUNNER$   ( -- a u )   the script runner's component id
\    PSCRIPT-VIEW$     ( -- a u )   the service of the policy's scripts
\    PSCRIPT-SCREEN$   ( -- a u )   the service of the scripts screen's view
\    PSCRIPT-RID       ( practice-id name-a name-u dst -- )
\    PSCV-INIT         ( context rows row actions act revision attention view -- )
\    PSCV-VALID?       ( view -- flag )
\    PSCV-ROWS         ( view -- n )
\    PSCV-ROW          ( i view -- a u )
\    PSCV-ACTIONS      ( i view -- mask )
\    PSCV-ACT          ( action i view -- status )
\    PSCV-REVISION     ( view -- n )
\    PSCV-ATTENTION?   ( view -- flag )
\ =====================================================================

PROVIDED akashic-runtime-pscript

REQUIRE ../utils/record-table.f
REQUIRE ../utils/string.f
REQUIRE ../math/sha3.f
REQUIRE identity.f

\ The component that runs a Practice's scripts: a resident its manifest
\ names, a source of its scheduled work, and the handler of the
\ scheduled action practice.script.run (interop/scheduled-action.f).
: PSCRIPT-RUNNER$  ( -- a u ) S" org.akashic.practice.scripts" ;

\ The service through which Desk lends the runner the Practice's script
\ tables, to the component a lending row of the policy names: the
\ policy record the head pins, which the runner reads in place to know
\ what to watch and what to show, and which grants nothing.
: PSCRIPT-VIEW$  ( -- a u ) S" org.akashic.practice.scripts-view" ;

: _PSCRIPT-TAG$  ( -- a u ) S" org.akashic.practice.script" ;

\ PSCRIPT-RID ( practice-id name-a name-u dst -- )
\   The RID of the script NAME names in the Practice whose RID is at
\   PRACTICE-ID, at DST: the SHA3-256 digest of the Practice's RID, the
\   tag org.akashic.practice.script and the name.  It lasts as long as
\   the script's name.  A script's schedule permission names the script
\   by it, and the ids of its runs' authority derive from it.
: PSCRIPT-RID  ( practice-id name-a name-u dst -- )
    >R SHA3-256-BEGIN
    ROT RID-SIZE SHA3-256-ADD
    _PSCRIPT-TAG$ SHA3-256-ADD
    SHA3-256-ADD
    R> SHA3-256-END ;

\ =====================================================================
\  The scripts screen's view
\ =====================================================================
\  Desk shows a Practice's scripts and acts on them through a view the
\  runner lends under PSCRIPT-SCREEN$, so Desk names no script and no
\  runner.  The view is a record of words over a context the runner
\  keeps: its rows of text, each row's actions, an action carried out,
\  a revision that moves when anything shown changes, and whether a
\  script needs the person.  A row's text stays put until the view's
\  next call.

: PSCRIPT-SCREEN$  ( -- a u ) S" org.akashic.practice.scripts-screen" ;

0x5643535059 CONSTANT _PSCV-MAGIC   \ "YPSCV"

  0 CONSTANT _PSCV-MAGIC-OFF
  8 CONSTANT _PSCV-CONTEXT
 16 CONSTANT _PSCV-ROWS  ( holds: xt( context -- n ) )
 24 CONSTANT _PSCV-ROW  ( holds: xt( i context -- a u ) )
 32 CONSTANT _PSCV-ACTIONS  ( holds: xt( i context -- mask ) )
 40 CONSTANT _PSCV-ACT  ( holds: xt( action i context -- status ) )
 48 CONSTANT _PSCV-REVISION  ( holds: xt( context -- n ) )
 56 CONSTANT _PSCV-ATTENTION  ( holds: xt( context -- flag ) )
 64 CONSTANT PSCV-SIZE

\ What a row offers, one bit each.
  1 CONSTANT PSCV-A-APPROVE     \ ask the person again to approve its script
  2 CONSTANT PSCV-A-DISABLE
  4 CONSTANT PSCV-A-ENABLE
  8 CONSTANT PSCV-A-RUN-NOW
 16 CONSTANT PSCV-A-STOP        \ stop the run in progress
 32 CONSTANT PSCV-A-RUN-AGAIN
 64 CONSTANT PSCV-A-SKIP        \ skip to now
128 CONSTANT PSCV-A-OPEN        \ open a run to the calls it made
256 CONSTANT PSCV-A-BACK        \ back from a run to the list

\ What an action came to.
0 CONSTANT PSCV-S-OK
1 CONSTANT PSCV-S-NOT-NOW       \ the row does not offer it, or its state refuses it
2 CONSTANT PSCV-S-STORE         \ the scripts' records could not be written

\ PSCV-INIT ( context rows-xt row-xt actions-xt act-xt revision-xt
\             attention-xt view -- )
\   Makes VIEW, PSCV-SIZE cell-aligned bytes, over CONTEXT and its words.
: PSCV-INIT  ( context rows row actions act revision attention view -- )
    >R
    R@ _PSCV-ATTENTION + ! R@ _PSCV-REVISION + ! R@ _PSCV-ACT + !
    R@ _PSCV-ACTIONS + ! R@ _PSCV-ROW + ! R@ _PSCV-ROWS + ! R@ _PSCV-CONTEXT + !
    _PSCV-MAGIC R> _PSCV-MAGIC-OFF + ! ;

: PSCV-VALID?  ( view -- flag )
    DUP 0= IF EXIT THEN
    DUP 7 AND IF DROP 0 EXIT THEN
    _PSCV-MAGIC-OFF + @ _PSCV-MAGIC = ;

\ Each word passes the view's context to the view's own word.
: _PSCV-CX  ( view -- context ) _PSCV-CONTEXT + @ ;
: PSCV-ROWS  ( view -- n ) DUP _PSCV-CX SWAP _PSCV-ROWS + @ EXECUTE ;
: PSCV-ROW  ( i view -- a u ) DUP _PSCV-CX SWAP _PSCV-ROW + @ EXECUTE ;
: PSCV-ACTIONS  ( i view -- mask ) DUP _PSCV-CX SWAP _PSCV-ACTIONS + @ EXECUTE ;
: PSCV-ACT  ( action i view -- status ) DUP _PSCV-CX SWAP _PSCV-ACT + @ EXECUTE ;
: PSCV-REVISION  ( view -- n ) DUP _PSCV-CX SWAP _PSCV-REVISION + @ EXECUTE ;
: PSCV-ATTENTION?  ( view -- flag ) DUP _PSCV-CX SWAP _PSCV-ATTENTION + @ EXECUTE ;

\ =====================================================================
\  The registry
\ =====================================================================

\ A registration: the step word, its version, and the code id it
\ borrows.
 0 CONSTANT _PSR-XT  ( holds: xt( input -- output status ) )
 8 CONSTANT _PSR-VERSION
16 CONSTANT _PSR-ID-A
24 CONSTANT _PSR-ID-U
32 CONSTANT _PSR-SIZE

CREATE _PSR-TABLE RTAB-SIZE ALLOT  _PSR-TABLE RTAB-SIZE 0 FILL

\ PSCRIPT-REGISTER ( id-a id-u version xt -- )
\   Registers XT, ( input -- output status ), as the step word of the
\   native script whose code id ID names, a string the caller's
\   definition holds, at VERSION, a positive number that a module whose
\   behaviour changes raises.  A script's module registers its step word
\   when it loads.
: PSCRIPT-REGISTER  ( id-a id-u version xt -- )
    OVER 1 < ABORT" PSCRIPT: a script's version is a positive number"
    _PSR-TABLE _PSR-SIZE RTAB-RESERVE ABORT" PSCRIPT: no memory to register"
    _PSR-TABLE RTAB-COUNT@ _PSR-TABLE _PSR-SIZE RTAB-INSERT >R
    R@ _PSR-XT + ! R@ _PSR-VERSION + ! R@ _PSR-ID-U + ! R> _PSR-ID-A + ! ;

\ PSCRIPT-FIND ( id-a id-u -- version xt )
\   The step word and version the code id ID names registered last, or
\   0 0 when no loaded module registered it.
: PSCRIPT-FIND  ( id-a id-u -- version xt )
    _PSR-TABLE RTAB-COUNT@
    BEGIN DUP 0> WHILE
        1-
        DUP _PSR-TABLE _PSR-SIZE RTAB-NTH >R
        2 PICK 2 PICK R@ _PSR-ID-A + @ R@ _PSR-ID-U + @ STR-STR= IF
            DROP 2DROP R@ _PSR-VERSION + @ R> _PSR-XT + @ EXIT
        THEN
        R> DROP
    REPEAT
    DROP 2DROP 0 0 ;
