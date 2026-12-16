\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  capture-note.f - A Practice script that notes each capture filed
\ =====================================================================
\  A native Practice script (runtime/practice-script.f) for checks of
\  the mechanism on Library: when a member is added to the collection
\  its trigger follows, it reads the member, asks Library for its
\  logical generation, and creates a short managed document titled as
\  the member is, "A note on" its title, whose lineage names the exact
\  version it read, in the collection its create row is scoped to.  A
\  member whose title begins "Here: " asks for its note beside it, in
\  the collection it was read from, which a create row scoped to another
\  collection refuses.  A call refused, by the run's scope or by Library,
\  ends the run with no change, and its note says so.
\
\  It holds four rows, in the policy's order: the change feed its
\  trigger follows, library.document.read over that collection,
\  library.status, and library.document.create.  Its state is a map of
\  its place and what the read gave: the member's title, its exact
\  version and its collection.  Its answer is a value the module keeps,
\  built afresh at each step, which the runner copies; the values it
\  names are lent from the step's input, which the runner keeps until it
\  has read the answer, and the texts it composes are copied into it.
\ =====================================================================

PROVIDED akashic-script-capture-note

REQUIRE ../../runtime/practice-script.f
REQUIRE ../../interop/value.f
REQUIRE ../../interop/exact-version.f

CREATE _SCN-OUT CV-SIZE ALLOT  _SCN-OUT CV-INIT

\ Its rows, by their place among those the script holds.
1 CONSTANT _SCN-OP-READ
2 CONSTANT _SCN-OP-STATUS
3 CONSTANT _SCN-OP-CREATE

\ The value at key A U of map M, or 0 when M is no map or has none.
: _SCN-AT  ( a u m -- v )
    DUP 0= IF NIP NIP EXIT THEN
    DUP CV-TYPE@ CV-T-MAP <> IF DROP 2DROP 0 EXIT THEN
    CV-MAP-FIND ;

\ The text of string value V, or 0 0 for anything else.
: _SCN-TEXT  ( v -- a u )
    DUP 0= IF 0 EXIT THEN
    DUP CV-TYPE@ CV-T-STRING <> IF DROP 0 0 EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@ ;

\ The integer V holds, or 0 when V is not an integer.
: _SCN-INT  ( v -- n )
    DUP 0= IF EXIT THEN
    DUP CV-TYPE@ CV-T-INT <> IF DROP 0 EXIT THEN
    CV-DATA@ ;

\ Whether V is the flag true.
: _SCN-TRUE?  ( v -- flag )
    DUP 0= IF EXIT THEN
    DUP CV-TYPE@ CV-T-BOOL <> IF DROP 0 EXIT THEN
    CV-DATA@ 0<> ;

\ Lends value SOURCE as DESTINATION: DESTINATION names SOURCE's data and
\ owns none of it, so freeing the answer leaves the input whole.
: _SCN-LEND  ( source destination -- )
    TUCK CV-SIZE MOVE 0 SWAP CV.FLAGS ! ;

\ A step's state, its place in it, and the value of the last call's
\ result when the call succeeded, else 0.
: _SCN-STATE  ( input -- state ) S" state" ROT _SCN-AT ;
: _SCN-PLACE  ( input -- i ) _SCN-STATE S" place" ROT _SCN-AT _SCN-INT ;
: _SCN-VALUE  ( input -- v )
    S" result" ROT _SCN-AT DUP S" ok" ROT _SCN-AT _SCN-TRUE? IF
        S" value" ROT _SCN-AT
    ELSE
        DROP 0
    THEN ;

\ The change that started the run, or 0; and whether it added a member.
: _SCN-CHANGE  ( input -- change ) S" trigger" ROT _SCN-AT S" change" ROT _SCN-AT ;
: _SCN-ADDED?  ( input -- flag )
    S" trigger" ROT _SCN-AT S" kind" ROT _SCN-AT _SCN-TEXT S" added" STR-STR= ;

VARIABLE _SCN-B
VARIABLE _SCN-BU

\ A buffer holding A1 U1 then A2 U2, allocated, or 0 0 when memory
\ refused it.  The caller frees it.
: _SCN-JOIN  ( a1 u1 a2 u2 -- a u )
    2 PICK OVER + DUP _SCN-BU ! ALLOCATE IF
        DROP 2DROP 2DROP 0 0 EXIT
    THEN
    _SCN-B ! 2SWAP DUP >R _SCN-B @ SWAP MOVE
    _SCN-B @ R> + SWAP MOVE
    _SCN-B @ _SCN-BU @ ;

\ String value V takes PREFIX then the text of TEXT-V, copied: false when
\ memory refused it.
: _SCN-COMPOSE!  ( prefix-a prefix-u text-v v -- ok? )
    >R _SCN-TEXT _SCN-JOIN DUP 0= IF 2DROP R> DROP 0 EXIT THEN
    OVER SWAP R> CV-STRING! SWAP FREE 0= ;

\ The answer that the run is done, its note PREFIX then the title the
\ state of INPUT keeps.
: _SCN-DONE  ( prefix-a prefix-u input -- )
    >R 2 _SCN-OUT CV-MAP! IF 2DROP R> DROP EXIT THEN
    S" done" 0 _SCN-OUT CV-MAP-SLOT! IF DROP 2DROP R> DROP EXIT THEN
    -1 SWAP CV-BOOL!
    S" note" 1 _SCN-OUT CV-MAP-SLOT! IF DROP 2DROP R> DROP EXIT THEN
    R> _SCN-STATE XVER-TITLE$ ROT _SCN-AT SWAP _SCN-COMPOSE! DROP ;

\ The answer that the run is done with the note A U, as given.
: _SCN-DONE$  ( a u -- )
    2 _SCN-OUT CV-MAP! IF 2DROP EXIT THEN
    S" done" 0 _SCN-OUT CV-MAP-SLOT! IF DROP 2DROP EXIT THEN -1 SWAP CV-BOOL!
    S" note" 1 _SCN-OUT CV-MAP-SLOT! IF DROP 2DROP EXIT THEN CV-STRING! DROP ;

\ Begins the answer that asks for operation OP, keeping place PLACE in a
\ state of N entries: its state map, and the slot of its call's input.
VARIABLE _SCN-S
: _SCN-ASK  ( op place n -- state input | 0 0 )
    2 _SCN-OUT CV-MAP! IF 2DROP DROP 0 0 EXIT THEN
    S" state" 0 _SCN-OUT CV-MAP-SLOT! IF DROP 2DROP DROP 0 0 EXIT THEN
    DUP _SCN-S ! CV-MAP! IF 2DROP 0 0 EXIT THEN
    S" place" 0 _SCN-S @ CV-MAP-SLOT! IF 2DROP DROP 0 0 EXIT THEN CV-INT!
    S" call" 1 _SCN-OUT CV-MAP-SLOT! IF 2DROP 0 0 EXIT THEN
    2 OVER CV-MAP! IF 2DROP 0 0 EXIT THEN
    S" operation" 0 3 PICK CV-MAP-SLOT! IF 2DROP DROP 0 0 EXIT THEN
    ROT SWAP CV-INT!
    S" input" 1 3 ROLL CV-MAP-SLOT! IF DROP 0 0 EXIT THEN
    _SCN-S @ SWAP ;

\ Slot I of map M lends value V under key A U, when V is there.
: _SCN-KEEP  ( v a u i m -- )
    4 PICK 0= IF 2DROP 2DROP DROP EXIT THEN
    CV-MAP-SLOT! IF 2DROP EXIT THEN _SCN-LEND ;

\ Place 0: a member added asks for its read, by the exact resource and
\ revision the change names; anything else is done at once.
: _SCN-ASK-READ  ( input -- )
    DUP _SCN-ADDED? 0= IF DROP S" Nothing to note" _SCN-DONE$ EXIT THEN
    _SCN-CHANGE _SCN-OP-READ 1 1 _SCN-ASK            ( change state input )
    NIP DUP 0= IF 2DROP EXIT THEN
    2 OVER CV-MAP! IF 2DROP EXIT THEN
    XVER-RESOURCE$ 3 PICK _SCN-AT XVER-RESOURCE$ 0 4 PICK _SCN-KEEP
    XVER-REVISION$ 3 PICK _SCN-AT XVER-REVISION$ 1 4 PICK _SCN-KEEP
    2DROP ;

\ Place 1: the read keeps the member's title, its exact version and its
\ collection in the state, and asks for Library's logical generation.
: _SCN-ASK-STATUS  ( input -- )
    DUP _SCN-VALUE ?DUP 0= IF DROP S" Could not read the capture" _SCN-DONE$ EXIT THEN
    NIP _SCN-OP-STATUS 2 6 _SCN-ASK                  ( read state input )
    DUP 0= IF 2DROP DROP EXIT THEN
    CV-NULL! >R
    XVER-TITLE$ 2 PICK _SCN-AT XVER-TITLE$ 1 R@ _SCN-KEEP
    XVER-RESOURCE$ 2 PICK _SCN-AT XVER-RESOURCE$ 2 R@ _SCN-KEEP
    XVER-REVISION$ 2 PICK _SCN-AT XVER-REVISION$ 3 R@ _SCN-KEEP
    XVER-DIGEST$ 2 PICK _SCN-AT XVER-DIGEST$ 4 R@ _SCN-KEEP
    S" collection" 2 PICK _SCN-AT S" collection" 5 R> _SCN-KEEP
    DROP ;

\ Whether the member the state names asks for its note beside it: its
\ title begins "Here: ".
: _SCN-HERE?  ( state -- flag )
    XVER-TITLE$ ROT _SCN-AT _SCN-TEXT
    DUP 6 < IF 2DROP 0 EXIT THEN
    DROP 6 S" Here: " STR-STR= ;

VARIABLE _SCN-ST
VARIABLE _SCN-IN

\ The create's lineage, in slot 4 of its input _SCN-IN: the one exact
\ version the state _SCN-ST names.
: _SCN-LINEAGE  ( -- )
    XVER-LINEAGE$ 4 _SCN-IN @ CV-MAP-SLOT! IF DROP EXIT THEN
    1 OVER CV-LIST! IF DROP EXIT THEN
    0 SWAP CV-LIST-NTH 3 OVER CV-MAP! IF DROP EXIT THEN >R
    XVER-RESOURCE$ _SCN-ST @ _SCN-AT XVER-RESOURCE$ 0 R@ _SCN-KEEP
    XVER-REVISION$ _SCN-ST @ _SCN-AT XVER-REVISION$ 1 R@ _SCN-KEEP
    XVER-DIGEST$ _SCN-ST @ _SCN-AT XVER-DIGEST$ 2 R> _SCN-KEEP ;

\ Place 2: with the generation, asks for the note's create, whose
\ collection is the scope's to fill, or the member's own for a member
\ that asks for its note beside it.
: _SCN-ASK-CREATE  ( input -- )
    DUP _SCN-VALUE ?DUP 0= IF S" Could not note " ROT _SCN-DONE EXIT THEN
    S" logical_generation" ROT _SCN-AT _SCN-INT SWAP     ( generation input )
    _SCN-STATE _SCN-ST !
    _SCN-OP-CREATE 3 2 _SCN-ASK                      ( generation state input )
    DUP 0= IF 2DROP DROP EXIT THEN
    _SCN-IN !
    XVER-TITLE$ _SCN-ST @ _SCN-AT XVER-TITLE$ 1 4 ROLL _SCN-KEEP
    _SCN-ST @ _SCN-HERE? IF 6 ELSE 5 THEN _SCN-IN @ CV-MAP! IF DROP EXIT THEN
    S" expected_logical_generation" 0 _SCN-IN @ CV-MAP-SLOT! IF 2DROP EXIT THEN CV-INT!
    XVER-TITLE$ _SCN-ST @ _SCN-AT XVER-TITLE$ 1 _SCN-IN @ _SCN-KEEP
    S" media_type" 2 _SCN-IN @ CV-MAP-SLOT! IF DROP EXIT THEN
    >R S" text/plain" R> CV-STRING! DROP
    XVER-CONTENT$ 3 _SCN-IN @ CV-MAP-SLOT! IF DROP EXIT THEN
    >R S" A note on " XVER-TITLE$ _SCN-ST @ _SCN-AT R> _SCN-COMPOSE! DROP
    _SCN-LINEAGE
    _SCN-ST @ _SCN-HERE? IF
        S" collection" _SCN-ST @ _SCN-AT S" collection" 5 _SCN-IN @ _SCN-KEEP
    THEN ;

\ Place 3: the create's end.
: _SCN-ENDED  ( input -- )
    DUP _SCN-VALUE IF S" Noted " ELSE S" Not noted: " THEN ROT _SCN-DONE ;

\ SCRIPT-CAPTURE-NOTE-STEP ( input -- output status ): asks for the next
\ call the note of a capture needs, or is done.
: SCRIPT-CAPTURE-NOTE-STEP  ( input -- output status )
    _SCN-OUT CV-FREE
    DUP _SCN-PLACE CASE
        0 OF _SCN-ASK-READ ENDOF
        1 OF _SCN-ASK-STATUS ENDOF
        2 OF _SCN-ASK-CREATE ENDOF
        3 OF _SCN-ENDED ENDOF
        >R DROP S" Done" _SCN-DONE$ R>
    ENDCASE
    _SCN-OUT 0 ;

: _SCN-CODE$  ( -- a u ) S" org.akashic.script.devtools.capture-note" ;
_SCN-CODE$ 1 ' SCRIPT-CAPTURE-NOTE-STEP PSCRIPT-REGISTER
