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
\    PSCRIPT-RID       ( practice-id name-a name-u dst -- )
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
