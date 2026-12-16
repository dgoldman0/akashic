\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  delivery-draft.f - Bluesky drafts for published website posts
\ =====================================================================
\  A native Practice script (runtime/practice-script.f, release plan
\  item 5f S6): when Streams delivers a draft to the website
\  (streams.delivery.query, kind "delivered"), this script reads that
\  exact published Library document revision, asks Library for its
\  logical generation, and creates a Bluesky-sized plain-text draft in
\  the bound drafts collection whose destination is
\  org.akashic.streams/bluesky.post and whose lineage names the exact
\  published draft revision.  The script never posts, publishes, or
\  touches the website.
\
\  It holds four rows, in the policy's order:
\    0: streams.delivery.query (its trigger feed)
\    1: library.document.read  (scoped to drafts)
\    2: library.status
\    3: library.document.create (scoped to drafts)
\ =====================================================================

PROVIDED akashic-script-delivery-draft

REQUIRE ../runtime/practice-script.f
REQUIRE ../interop/value.f
REQUIRE ../interop/exact-version.f
REQUIRE ../text/grapheme.f

CREATE _SDD-OUT CV-SIZE ALLOT  _SDD-OUT CV-INIT

\ Operation indices among the rows the script holds.
1 CONSTANT _SDD-OP-READ
2 CONSTANT _SDD-OP-STATUS
3 CONSTANT _SDD-OP-CREATE

\ Bluesky text profile bounds and Library document title cap.
300 CONSTANT _SDD-MAX-GR
3000 CONSTANT _SDD-MAX-BYTES
128 CONSTANT _SDD-TITLE-MAX

: _SDD-DEST$  ( -- a u ) S" org.akashic.streams/bluesky.post" ;

\ Map/value inspection helpers (matching capture-note.f).
: _SDD-AT  ( a u m -- v )
    DUP 0= IF NIP NIP EXIT THEN
    DUP CV-TYPE@ CV-T-MAP <> IF DROP 2DROP 0 EXIT THEN
    CV-MAP-FIND ;

: _SDD-TEXT  ( v -- a u )
    DUP 0= IF 0 EXIT THEN
    DUP CV-TYPE@ CV-T-STRING <> IF DROP 0 0 EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@ ;

: _SDD-INT  ( v -- n )
    DUP 0= IF EXIT THEN
    DUP CV-TYPE@ CV-T-INT <> IF DROP 0 EXIT THEN
    CV-DATA@ ;

: _SDD-TRUE?  ( v -- flag )
    DUP 0= IF EXIT THEN
    DUP CV-TYPE@ CV-T-BOOL <> IF DROP 0 EXIT THEN
    CV-DATA@ 0<> ;

\ Lend SOURCE into DESTINATION without taking ownership of its buffers.
: _SDD-LEND  ( source destination -- )
    TUCK CV-SIZE MOVE 0 SWAP CV.FLAGS ! ;

: _SDD-STATE  ( input -- state ) S" state" ROT _SDD-AT ;
: _SDD-PLACE  ( input -- i ) _SDD-STATE S" place" ROT _SDD-AT _SDD-INT ;
: _SDD-VALUE  ( input -- v )
    S" result" ROT _SDD-AT DUP S" ok" ROT _SDD-AT _SDD-TRUE? IF
        S" value" ROT _SDD-AT
    ELSE
        DROP 0
    THEN ;

: _SDD-CHANGE  ( input -- change )
    S" trigger" ROT _SDD-AT S" change" ROT _SDD-AT ;

: _SDD-DELIVERED?  ( input -- flag )
    S" trigger" ROT _SDD-AT S" kind" ROT _SDD-AT _SDD-TEXT
    S" delivered" STR-STR= ;

\ ---------------------------------------------------------------------
\ Text helpers: prefix join, Markdown H1 strip, grapheme clipping
\ ---------------------------------------------------------------------

VARIABLE _SDD-B
VARIABLE _SDD-BU

: _SDD-WS?  ( c -- flag )
    DUP 32 = OVER 9 = OR OVER 10 = OR SWAP 13 = OR ;

\ Skip leading ASCII whitespace.
: _SDD-SKIP-WS  ( a u -- a' u' )
    BEGIN
        DUP 0> IF OVER C@ _SDD-WS? ELSE 0 THEN
    WHILE
        1 /STRING
    REPEAT ;

\ Trim trailing ASCII whitespace.
: _SDD-TRIM-R  ( a u -- a u' )
    BEGIN
        DUP 0> IF 2DUP 1- + C@ _SDD-WS? ELSE 0 THEN
    WHILE
        1-
    REPEAT ;

\ Skip through the end of the current line (up to and including LF).
: _SDD-SKIP-LINE  ( a u -- a' u' )
    BEGIN
        DUP 0> IF OVER C@ 10 <> ELSE 0 THEN
    WHILE
        1 /STRING
    REPEAT
    DUP 0> IF 1 /STRING THEN ;

\ Strip a leading Markdown H1 ("# ...") line so the announcement does
\ not repeat the title already placed at its head.
: _SDD-BODY  ( a u -- a' u' )
    _SDD-SKIP-WS
    DUP 2 >= IF
        OVER C@ [CHAR] # = 2 PICK 1+ C@ DUP 32 = SWAP 9 = OR AND IF
            _SDD-SKIP-LINE _SDD-SKIP-WS
        THEN
    THEN
    _SDD-TRIM-R ;

CREATE _SDD-CUR GR-CURSOR-SIZE ALLOT
VARIABLE _SDD-CL-BASE
VARIABLE _SDD-CL-MAXG
VARIABLE _SDD-CL-MAXB
VARIABLE _SDD-CL-GR
VARIABLE _SDD-CL-FIT

\ Return the longest prefix of A U fitting within MAX-GR graphemes and
\ MAX-BYTES bytes (without ellipsis).
: _SDD-CLIP-PREFIX  ( a u max-gr max-bytes -- a u' )
    _SDD-CL-MAXB ! _SDD-CL-MAXG !
    OVER _SDD-CL-BASE !
    2DUP GR-F-TEXT _SDD-CUR GR-CURSOR-INIT
    0 _SDD-CL-GR ! 0 _SDD-CL-FIT !
    BEGIN _SDD-CUR GR-NEXT WHILE
        _SDD-CL-GR @ 1+ _SDD-CL-GR !
        _SDD-CUR GR-C-ADDR _SDD-CUR GR-C-BYTES + _SDD-CL-BASE @ -
        _SDD-CL-GR @ _SDD-CL-MAXG @ <= OVER _SDD-CL-MAXB @ <= AND IF
            _SDD-CL-FIT !
        ELSE
            DROP DROP _SDD-CL-FIT @ EXIT
        THEN
    REPEAT
    DROP _SDD-CL-FIT @ ;

\ Join A1 U1 and A2 U2 into an allocated buffer (caller frees).
: _SDD-JOIN  ( a1 u1 a2 u2 -- a u )
    2 PICK OVER + DUP _SDD-BU ! ALLOCATE IF
        DROP 2DROP 2DROP 0 0 EXIT
    THEN
    _SDD-B ! 2SWAP DUP >R _SDD-B @ SWAP MOVE
    _SDD-B @ R> + SWAP MOVE
    _SDD-B @ _SDD-BU @ ;

\ Set string value V to PREFIX + TEXT-V, clipped to MAX-BYTES on a
\ grapheme boundary.
VARIABLE _SDDC-MAX
VARIABLE _SDDC-BUF
: _SDD-COMPOSE-CLIP!  ( prefix-a prefix-u text-v max-bytes v -- ok? )
    >R _SDDC-MAX ! _SDD-TEXT _SDD-JOIN DUP 0= IF 2DROP R> DROP 0 EXIT THEN
    OVER _SDDC-BUF !
    _SDDC-MAX @ _SDDC-MAX @ _SDD-CLIP-PREFIX
    R> CV-STRING! _SDDC-BUF @ FREE 0= ;

\ Set string value V to PREFIX + TEXT-V (unclipped, for short notes).
: _SDD-COMPOSE!  ( prefix-a prefix-u text-v v -- ok? )
    >R _SDD-TEXT _SDD-JOIN DUP 0= IF 2DROP R> DROP 0 EXIT THEN
    OVER SWAP R> CV-STRING! SWAP FREE 0= ;

\ Build Bluesky announcement text from TITLE (ta tu) and CONTENT (ca cu)
\ into string value V, fitting within 300 graphemes and 3000 bytes.
VARIABLE _SDDP-TA
VARIABLE _SDDP-TU
VARIABLE _SDDP-BA
VARIABLE _SDDP-BU
VARIABLE _SDDP-RAW
VARIABLE _SDDP-RAWU
VARIABLE _SDDP-END
VARIABLE _SDDP-ELL
VARIABLE _SDDP-OVF

: _SDD-BUILD-RAW  ( -- a u | 0 0 )
    _SDDP-TU @ 0> _SDDP-BU @ 0> AND IF
        _SDDP-TU @ 2 + _SDDP-BU @ + DUP _SDDP-RAWU !
        ALLOCATE IF DROP 0 0 EXIT THEN
        _SDDP-RAW !
        _SDDP-TA @ _SDDP-RAW @ _SDDP-TU @ MOVE
        10 _SDDP-RAW @ _SDDP-TU @ + C!
        10 _SDDP-RAW @ _SDDP-TU @ 1+ + C!
        _SDDP-BA @ _SDDP-RAW @ _SDDP-TU @ 2 + + _SDDP-BU @ MOVE
        _SDDP-RAW @ _SDDP-RAWU @ EXIT
    THEN
    _SDDP-TU @ 0> IF
        _SDDP-TU @ DUP _SDDP-RAWU ! ALLOCATE IF DROP 0 0 EXIT THEN
        _SDDP-RAW !
        _SDDP-TA @ _SDDP-RAW @ _SDDP-TU @ MOVE
        _SDDP-RAW @ _SDDP-RAWU @ EXIT
    THEN
    _SDDP-BU @ 0> IF
        _SDDP-BU @ DUP _SDDP-RAWU ! ALLOCATE IF DROP 0 0 EXIT THEN
        _SDDP-RAW !
        _SDDP-BA @ _SDDP-RAW @ _SDDP-BU @ MOVE
        _SDDP-RAW @ _SDDP-RAWU @ EXIT
    THEN
    0 0 ;

: _SDD-POST-CONTENT!  ( title-v content-v v -- ok? )
    >R
    _SDD-TEXT _SDD-BODY _SDDP-BU ! _SDDP-BA !
    _SDD-TEXT _SDD-SKIP-WS _SDD-TRIM-R _SDDP-TU ! _SDDP-TA !
    _SDD-BUILD-RAW DUP 0= IF
        2DROP S" " R> CV-STRING! 0= EXIT
    THEN
    _SDDP-RAWU ! _SDDP-RAW !
    _SDDP-RAW @ _SDDP-RAWU @ GR-F-TEXT _SDD-CUR GR-CURSOR-INIT
    0 _SDD-CL-GR ! 0 _SDDP-END ! 0 _SDDP-ELL ! 0 _SDDP-OVF !
    BEGIN _SDD-CUR GR-NEXT WHILE
        _SDD-CL-GR @ 1+ _SDD-CL-GR !
        _SDD-CUR GR-C-ADDR _SDD-CUR GR-C-BYTES + _SDDP-RAW @ -
        _SDD-CL-GR @ _SDD-MAX-GR 3 - <= OVER _SDD-MAX-BYTES 3 - <= AND IF
            DUP _SDDP-ELL !
        THEN
        _SDD-CL-GR @ _SDD-MAX-GR <= OVER _SDD-MAX-BYTES <= AND IF
            _SDDP-END !
        ELSE
            DROP -1 _SDDP-OVF !
        THEN
    REPEAT
    _SDDP-OVF @ 0= IF
        _SDDP-RAW @ _SDDP-END @ R> CV-STRING!
        _SDDP-RAW @ FREE 0= EXIT
    THEN
    \ Truncated: trim trailing whitespace at _SDDP-ELL and append "...".
    _SDDP-RAW @ _SDDP-ELL @ _SDD-TRIM-R NIP _SDDP-ELL !
    _SDDP-ELL @ 3 + ALLOCATE IF
        DROP _SDDP-RAW @ FREE R> DROP 0 EXIT
    THEN
    DUP _SDDP-RAW @ SWAP _SDDP-ELL @ MOVE
    S" ..." 2 PICK _SDDP-ELL @ + SWAP MOVE
    DUP _SDDP-ELL @ 3 + R> CV-STRING!
    SWAP FREE _SDDP-RAW @ FREE 0= ;

\ ---------------------------------------------------------------------
\ Answer builders (matching capture-note.f)
\ ---------------------------------------------------------------------

: _SDD-DONE  ( prefix-a prefix-u input -- )
    >R 2 _SDD-OUT CV-MAP! IF 2DROP R> DROP EXIT THEN
    S" done" 0 _SDD-OUT CV-MAP-SLOT! IF DROP 2DROP R> DROP EXIT THEN
    -1 SWAP CV-BOOL!
    S" note" 1 _SDD-OUT CV-MAP-SLOT! IF DROP 2DROP R> DROP EXIT THEN
    R> _SDD-STATE XVER-TITLE$ ROT _SDD-AT SWAP _SDD-COMPOSE! DROP ;

: _SDD-DONE$  ( a u -- )
    2 _SDD-OUT CV-MAP! IF 2DROP EXIT THEN
    S" done" 0 _SDD-OUT CV-MAP-SLOT! IF DROP 2DROP EXIT THEN -1 SWAP CV-BOOL!
    S" note" 1 _SDD-OUT CV-MAP-SLOT! IF DROP 2DROP EXIT THEN CV-STRING! DROP ;

VARIABLE _SDD-S
: _SDD-ASK  ( op place n -- state input | 0 0 )
    2 _SDD-OUT CV-MAP! IF 2DROP DROP 0 0 EXIT THEN
    S" state" 0 _SDD-OUT CV-MAP-SLOT! IF DROP 2DROP DROP 0 0 EXIT THEN
    DUP _SDD-S ! CV-MAP! IF 2DROP 0 0 EXIT THEN
    S" place" 0 _SDD-S @ CV-MAP-SLOT! IF 2DROP DROP 0 0 EXIT THEN CV-INT!
    S" call" 1 _SDD-OUT CV-MAP-SLOT! IF 2DROP 0 0 EXIT THEN
    2 OVER CV-MAP! IF 2DROP 0 0 EXIT THEN
    S" operation" 0 3 PICK CV-MAP-SLOT! IF 2DROP DROP 0 0 EXIT THEN
    ROT SWAP CV-INT!
    S" input" 1 3 ROLL CV-MAP-SLOT! IF DROP 0 0 EXIT THEN
    _SDD-S @ SWAP ;

: _SDD-KEEP  ( v a u i m -- )
    4 PICK 0= IF 2DROP 2DROP DROP EXIT THEN
    CV-MAP-SLOT! IF 2DROP EXIT THEN _SDD-LEND ;

\ ---------------------------------------------------------------------
\ Step phases
\ ---------------------------------------------------------------------

\ Place 0: a delivered website post asks for its exact read in drafts.
: _SDD-ASK-READ  ( input -- )
    DUP _SDD-DELIVERED? 0= IF DROP S" Nothing to draft" _SDD-DONE$ EXIT THEN
    _SDD-CHANGE _SDD-OP-READ 1 1 _SDD-ASK
    NIP DUP 0= IF 2DROP EXIT THEN
    2 OVER CV-MAP! IF 2DROP EXIT THEN
    XVER-RESOURCE$ 3 PICK _SDD-AT XVER-RESOURCE$ 0 4 PICK _SDD-KEEP
    XVER-REVISION$ 3 PICK _SDD-AT XVER-REVISION$ 1 4 PICK _SDD-KEEP
    2DROP ;

\ Place 1: keep title, content, and exact version; ask for Library status.
: _SDD-ASK-STATUS  ( input -- )
    DUP _SDD-VALUE ?DUP 0= IF
        DROP S" Could not read the published draft" _SDD-DONE$ EXIT
    THEN
    NIP _SDD-OP-STATUS 2 6 _SDD-ASK
    DUP 0= IF 2DROP DROP EXIT THEN
    CV-NULL! >R
    XVER-TITLE$ 2 PICK _SDD-AT XVER-TITLE$ 1 R@ _SDD-KEEP
    XVER-CONTENT$ 2 PICK _SDD-AT XVER-CONTENT$ 2 R@ _SDD-KEEP
    XVER-RESOURCE$ 2 PICK _SDD-AT XVER-RESOURCE$ 3 R@ _SDD-KEEP
    XVER-REVISION$ 2 PICK _SDD-AT XVER-REVISION$ 4 R@ _SDD-KEEP
    XVER-DIGEST$ 2 PICK _SDD-AT XVER-DIGEST$ 5 R> _SDD-KEEP
    DROP ;

VARIABLE _SDD-ST
VARIABLE _SDD-IN

: _SDD-LINEAGE  ( -- )
    XVER-LINEAGE$ 4 _SDD-IN @ CV-MAP-SLOT! IF DROP EXIT THEN
    1 OVER CV-LIST! IF DROP EXIT THEN
    0 SWAP CV-LIST-NTH 3 OVER CV-MAP! IF DROP EXIT THEN >R
    XVER-RESOURCE$ _SDD-ST @ _SDD-AT XVER-RESOURCE$ 0 R@ _SDD-KEEP
    XVER-REVISION$ _SDD-ST @ _SDD-AT XVER-REVISION$ 1 R@ _SDD-KEEP
    XVER-DIGEST$ _SDD-ST @ _SDD-AT XVER-DIGEST$ 2 R> _SDD-KEEP ;

\ Place 2: with logical_generation, create the Bluesky draft in drafts.
: _SDD-ASK-CREATE  ( input -- )
    DUP _SDD-VALUE ?DUP 0= IF S" Could not draft " ROT _SDD-DONE EXIT THEN
    S" logical_generation" ROT _SDD-AT _SDD-INT SWAP
    _SDD-STATE _SDD-ST !
    _SDD-OP-CREATE 3 2 _SDD-ASK
    DUP 0= IF 2DROP DROP EXIT THEN
    _SDD-IN !
    XVER-TITLE$ _SDD-ST @ _SDD-AT XVER-TITLE$ 1 4 ROLL _SDD-KEEP
    6 _SDD-IN @ CV-MAP! IF DROP EXIT THEN
    S" expected_logical_generation" 0 _SDD-IN @ CV-MAP-SLOT! IF 2DROP EXIT THEN CV-INT!
    XVER-TITLE$ 1 _SDD-IN @ CV-MAP-SLOT! IF DROP EXIT THEN
    >R S" Bluesky: " XVER-TITLE$ _SDD-ST @ _SDD-AT _SDD-TITLE-MAX R> _SDD-COMPOSE-CLIP! DROP
    S" media_type" 2 _SDD-IN @ CV-MAP-SLOT! IF DROP EXIT THEN
    >R S" text/plain" R> CV-STRING! DROP
    XVER-CONTENT$ 3 _SDD-IN @ CV-MAP-SLOT! IF DROP EXIT THEN
    >R XVER-TITLE$ _SDD-ST @ _SDD-AT XVER-CONTENT$ _SDD-ST @ _SDD-AT R> _SDD-POST-CONTENT! DROP
    _SDD-LINEAGE
    S" destination" 5 _SDD-IN @ CV-MAP-SLOT! IF DROP EXIT THEN
    >R _SDD-DEST$ R> CV-STRING! DROP ;

\ Place 3: record completion note.
: _SDD-ENDED  ( input -- )
    DUP _SDD-VALUE IF S" Draft made for " ELSE S" Could not draft " THEN
    ROT _SDD-DONE ;

\ SCRIPT-DELIVERY-DRAFT-STEP ( input -- output status ):
\   Steps the Bluesky announcement draft script for a website delivery.
: SCRIPT-DELIVERY-DRAFT-STEP  ( input -- output status )
    _SDD-OUT CV-FREE
    DUP _SDD-PLACE CASE
        0 OF _SDD-ASK-READ ENDOF
        1 OF _SDD-ASK-STATUS ENDOF
        2 OF _SDD-ASK-CREATE ENDOF
        3 OF _SDD-ENDED ENDOF
        >R DROP S" Done" _SDD-DONE$ R>
    ENDCASE
    _SDD-OUT 0 ;

: _SDD-CODE$  ( -- a u ) S" org.akashic.script.delivery-draft" ;
_SDD-CODE$ 1 ' SCRIPT-DELIVERY-DRAFT-STEP PSCRIPT-REGISTER
