\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  scripted.f - A Practice script that asks for what its change lists
\ =====================================================================
\  A native Practice script (runtime/practice-script.f) for checks of
\  the script runner: the change that starts its run lists, under plan,
\  the calls the script is to ask for, in order, each a map of its
\  operation, the place of the operation among the rows the script
\  holds, and its input; the script asks for each in turn, keeping its
\  place as its state, and is done after the last, with the change's
\  note.  An entry with stop true ends the run once its call was
\  refused; one with trap true makes the step trap; one with invalid
\  true makes it answer a value outside the step's contract.  A run with
\  no plan, such as one started by hand, is done at once.  Its answer is
\  a value the module keeps, built afresh at each step, which the runner
\  copies; the input and note it names are lent from the step's input,
\  which the runner keeps until it has read the answer.
\ =====================================================================

PROVIDED akashic-script-scripted

REQUIRE ../../runtime/practice-script.f
REQUIRE ../../interop/value.f

CREATE _SSCR-OUT CV-SIZE ALLOT  _SSCR-OUT CV-INIT

\ The value at key A U of map M, or 0 when M is no map or has none.
: _SSCR-AT  ( a u m -- v )
    DUP 0= IF NIP NIP EXIT THEN
    DUP CV-TYPE@ CV-T-MAP <> IF DROP 2DROP 0 EXIT THEN
    CV-MAP-FIND ;

\ The integer V holds, or N when V is not an integer.
: _SSCR-INT  ( v n -- i )
    OVER 0= IF NIP EXIT THEN
    OVER CV-TYPE@ CV-T-INT <> IF NIP EXIT THEN
    DROP CV-DATA@ ;

\ Whether V is the flag true.
: _SSCR-TRUE?  ( v -- flag )
    DUP 0= IF EXIT THEN
    DUP CV-TYPE@ CV-T-BOOL <> IF DROP 0 EXIT THEN
    CV-DATA@ 0<> ;

\ Lends value SOURCE as DESTINATION: DESTINATION names SOURCE's data and
\ owns none of it, so freeing the answer leaves the input whole.
: _SSCR-LEND  ( source destination -- )
    TUCK CV-SIZE MOVE 0 SWAP CV.FLAGS ! ;

\ The change that started the run, or 0.
: _SSCR-CHANGE  ( input -- change )
    S" trigger" ROT _SSCR-AT S" change" ROT _SSCR-AT ;

\ The plan the change lists, or 0.
: _SSCR-PLAN  ( input -- plan )
    _SSCR-CHANGE S" plan" ROT _SSCR-AT
    DUP 0= IF EXIT THEN
    DUP CV-TYPE@ CV-T-LIST <> IF DROP 0 THEN ;

\ The place the script reached, its state, 0 at the first step.
: _SSCR-PLACE  ( input -- i ) S" state" ROT _SSCR-AT 0 _SSCR-INT ;

\ Whether the last call was refused.
: _SSCR-REFUSED?  ( input -- flag )
    S" result" ROT _SSCR-AT S" ok" ROT _SSCR-AT
    DUP 0= IF EXIT THEN
    _SSCR-TRUE? 0= ;

\ Entry I of the plan, or 0.
: _SSCR-ENTRY  ( i plan -- entry )
    DUP 0= IF NIP EXIT THEN
    CV-LIST-NTH ;

\ Whether the run stops: the entry before place I said stop, and its
\ call was refused.
: _SSCR-STOP?  ( input -- flag )
    DUP _SSCR-REFUSED? 0= IF DROP 0 EXIT THEN
    DUP _SSCR-PLACE 1- SWAP _SSCR-PLAN _SSCR-ENTRY
    S" stop" ROT _SSCR-AT _SSCR-TRUE? ;

\ The answer that the run is done, with the change's note, or "Done".
: _SSCR-DONE  ( input -- )
    _SSCR-CHANGE S" note" ROT _SSCR-AT
    2 _SSCR-OUT CV-MAP! IF DROP EXIT THEN
    S" done" 0 _SSCR-OUT CV-MAP-SLOT! IF 2DROP EXIT THEN -1 SWAP CV-BOOL!
    S" note" 1 _SSCR-OUT CV-MAP-SLOT! IF 2DROP EXIT THEN
    OVER 0= IF NIP >R S" Done" R> CV-STRING! DROP EXIT THEN
    _SSCR-LEND ;

\ The answer that asks for ENTRY's call, keeping place I + 1.
: _SSCR-ASK  ( entry i -- )
    2 _SSCR-OUT CV-MAP! IF 2DROP EXIT THEN
    S" state" 0 _SSCR-OUT CV-MAP-SLOT! IF DROP 2DROP EXIT THEN
    SWAP 1+ SWAP CV-INT!
    S" call" 1 _SSCR-OUT CV-MAP-SLOT! IF 2DROP EXIT THEN
    2 OVER CV-MAP! IF 2DROP EXIT THEN
    S" operation" 0 3 PICK CV-MAP-SLOT! IF DROP 2DROP EXIT THEN
    S" operation" 4 PICK _SSCR-AT 0 _SSCR-INT SWAP CV-INT!
    S" input" 1 3 ROLL CV-MAP-SLOT! IF 2DROP EXIT THEN
    S" input" 3 ROLL _SSCR-AT DUP 0= IF DROP 0 SWAP CV-MAP! DROP EXIT THEN
    SWAP _SSCR-LEND ;

\ SCRIPT-SCRIPTED-STEP ( input -- output status ): asks for the next call
\ the change's plan lists, or is done.  An entry that says trap traps,
\ with status 1; one that says invalid answers an integer.
: SCRIPT-SCRIPTED-STEP  ( input -- output status )
    _SSCR-OUT CV-FREE
    DUP _SSCR-STOP? IF _SSCR-DONE _SSCR-OUT 0 EXIT THEN
    DUP _SSCR-PLACE OVER _SSCR-PLAN _SSCR-ENTRY      ( input entry )
    DUP 0= IF DROP _SSCR-DONE _SSCR-OUT 0 EXIT THEN
    S" trap" 2 PICK _SSCR-AT _SSCR-TRUE? IF 2DROP _SSCR-OUT 1 EXIT THEN
    S" invalid" 2 PICK _SSCR-AT _SSCR-TRUE? IF
        2DROP 7 _SSCR-OUT CV-INT! _SSCR-OUT 0 EXIT
    THEN
    SWAP _SSCR-PLACE _SSCR-ASK _SSCR-OUT 0 ;

: _SSCR-CODE$  ( -- a u ) S" org.akashic.script.devtools.scripted" ;
_SSCR-CODE$ 1 ' SCRIPT-SCRIPTED-STEP PSCRIPT-REGISTER
