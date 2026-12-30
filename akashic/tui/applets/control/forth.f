\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Optional Forth and Uroko session for Control. Capture output around
\ evaluation, replay and recording so it never reaches the terminal wire.
\ The Practice grants module access by role. Source beside a token file
\ determines whether replay is still valid.

PROVIDED akashic-tui-control-forth

REQUIRE control.f
REQUIRE ../../../runtime/chiplet-bridge.f
REQUIRE ../../../runtime/practice-binding.f
REQUIRE ../../../utils/fs/place-replace.f
REQUIRE ../../../utils/fs/vfs-access.f

 8192 CONSTANT _CON-CAP-SIZE
32768 CONSTANT _CON-SRC-SIZE
65536 CONSTANT _CON-TOK-SIZE

\ Append the session fields to the common instance layout.
CMP-LAYOUT-BEGIN
_CON-CURRENT-STATE _CON-STATE-SIZE CMP-FIELD: _CF-CONTROL
_CON-CURRENT-STATE CMP-CELL: _CON-CAP-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-SRC-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-TOK-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-LAST-ENG
_CON-CURRENT-STATE CMP-CELL: _CON-LM1-COUNT
_CON-CURRENT-STATE VREPL-SIZE CMP-FIELD: _CON-REPLACE
_CON-CURRENT-STATE IRES-VFS-PATH-MAX CMP-FIELD: _CON-PATH-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-PATH-U
_CON-CURRENT-STATE CMP-CELL: _CF-BOUND
_CON-CURRENT-STATE IRES-VFS-PATH-MAX 8 + CMP-FIELD: _CON-FTPATH-BUF
_CON-CURRENT-STATE CMP-CELL: _CON-FTPATH-U
_CON-CURRENT-STATE UROKO-TASK-CAPACITY CELLS CMP-FIELD: _CF-ISSUED
_CON-CURRENT-STATE UROKO-TASK-CAPACITY CELLS CMP-FIELD: _CF-REFS
_CON-CURRENT-STATE CMP-CELL: _CF-NAME-A
_CON-CURRENT-STATE CMP-CELL: _CF-NAME-U
_CON-CURRENT-STATE CMP-CELL: _CF-ENGINE
_CON-CURRENT-STATE CMP-CELL: _CF-STATE
_CON-CURRENT-STATE CMP-CELL: _CF-STATUS-CODE
_CON-CURRENT-STATE CMP-CELL: _CF-SERIAL
CMP-LAYOUT-SIZE CONSTANT _CF-STATE-SIZE

\ Desk dispatches the session synchronously. Record the serials issued
\ during this submission only. A task number alone can name a later task.
: _CF-ISSUE  ( tid -- a ) 1- CELLS _CF-ISSUED + ;
: _CF-REF  ( tid -- a ) 1- CELLS _CF-REFS + ;
: _CF-READ  ( tid -- )
    UROKO-TASK-INFO _CF-SERIAL ! _CF-STATUS-CODE ! _CF-STATE !
    _CF-ENGINE ! _CF-NAME-U ! _CF-NAME-A ! ;

: _CF-ENGINE$  ( -- a u )
    _CF-ENGINE @ UENG-LM1 = IF S" LM-1" ELSE S" MegaPad" THEN ;

: _CF-STATE$  ( -- a u )
    _CF-STATE @ 1 = IF S" Pending" EXIT THEN
    _CF-STATE @ 3 = IF S" Cancelled" EXIT THEN
    _CF-STATUS-CODE @ IF S" Failed" ELSE S" Complete" THEN ;

\ The task's issue, not its reusable slot, names the card. Expanding
\ the card keeps its reference and watch, including across completion.
: _CF-TASK-TEXT  ( tid details? -- a u )
    >R _CON-MSG-RST _CF-NAME-A @ _CF-NAME-U @ _CON-MSG+
    S"  on " _CON-MSG+ _CF-ENGINE$ _CON-MSG+
    R> IF
        S"    Task " _CON-MSG+ NUM>STR _CON-MSG+
        S"    Issue " _CON-MSG+ _CF-SERIAL @ NUM>STR _CON-MSG+
        _CF-STATE @ 1 <> IF
            S"    Status " _CON-MSG+ _CF-STATUS-CODE @ NUM>STR _CON-MSG+
        THEN
    ELSE DROP THEN _CON-MSG ;

: _CF-TASK-ROW  ( tid -- )
    DUP _CF-ISSUE @ 0= IF DROP EXIT THEN
    DUP _CF-READ
    DUP _CF-ISSUE @ _CF-SERIAL @ <> IF DROP EXIT THEN
    >R _CF-STATE$ R@ FALSE _CF-TASK-TEXT _CON-TASK R@ _CF-SERIAL @ _CON-ADD
    _CON-SEL @ _CON-BASE @ + 1+ R> _CF-REF ! ;

: _CF-REFRESH  ( row -- )
    >R _CF-STATE$ R@ _CON-TAG!
    R@ _CON-R-ID + @ R@ _CON-R-DETAIL + @ _CF-TASK-TEXT
    R> _CON-R-TEXT + CV-STRING! IF _CON-OOM THEN ;

: _CF-REMEMBER  ( start -- )
    UROKO-TASK-STATS DROP NIP _CON-LM1-COUNT !
    DUP UROKO-TASK-CLOCK = IF DROP EXIT THEN
    UROKO-TASK-CAPACITY 0 ?DO
        I 1+ _CF-READ
        _CF-SERIAL @ OVER U> IF
            _CF-SERIAL @ I 1+ _CF-ISSUE !
            _CF-SERIAL @ UROKO-TASK-CLOCK = IF _CF-ENGINE @ _CON-LAST-ENG ! THEN
            I 1+ _CF-TASK-ROW
        THEN
    LOOP DROP ;

\ A clear retires all earlier reference numbers. Check the number and
\ the issue before touching the row or publishing a link to it.
: _CF-TASK-INDEX  ( tid -- i|-1 )
    DUP _CF-REF @ _CON-BASE @ - 1- DUP _CON-AT ?DUP 0= IF 2DROP -1 EXIT THEN
    >R SWAP DUP _CF-READ _CF-ISSUE @ _CF-SERIAL @ =
    R@ _CON-R-GEN + @ _CF-SERIAL @ = AND
    R> _CON-R-KIND + @ _CON-TASK = AND 0= IF DROP -1 THEN ;

: _CF-TASKS  ( -- found? )
    -1 UROKO-TASK-CAPACITY 0 ?DO
        I 1+ _CF-TASK-INDEX DUP 0< IF DROP ELSE
            DUP _CON-ITEM _CF-REFRESH MAX
        THEN
    LOOP DUP 0< IF DROP FALSE ELSE _CON-SEL ! TRUE THEN ;

: _CF-BROWSE-TASKS  ( -- )
    FALSE UROKO-TASK-CAPACITY 0 ?DO
        I 1+ _CF-TASK-INDEX DUP 0< IF DROP ELSE
            SWAP 0= IF S" Tasks" _CON-SECTION+ THEN
            I 1+ FALSE _CF-TASK-TEXT _CON-LINK-RESULT 3 ROLL _CON-BASE @ _CON-LINK TRUE
        THEN
    LOOP DROP ;

\ An observation never collects a result. A reused slot ends the watch.
: _CF-POLL  ( tid serial -- a u live? )
    OVER _CF-READ
    DUP _CF-SERIAL @ <> -ROT SWAP _CF-ISSUE @ <> OR IF
        S" Replaced" FALSE EXIT
    THEN _CF-STATE$ _CF-STATE @ 1 = ;

: _CF-TASK-DETAIL  ( tid serial cancel? -- )
    >R OVER _CF-READ
    DUP _CF-SERIAL @ <> OVER 0= OR
    2 PICK _CF-ISSUE @ 2 PICK <> OR IF
        2DROP R> DROP _CON-STALE EXIT
    THEN DROP
    R> IF
        _CF-STATE @ 1 = IF DUP TASK-CANCEL DUP _CF-READ
        ELSE DROP S" Task is no longer pending" _CON-FAIL EXIT THEN
        TRUE
    ELSE _CON-TARGET _CON-R-DETAIL + @ 0= THEN
    _CON-TARGET _CON-R-DETAIL + ! DROP
    _CON-TARGET _CF-REFRESH _CON-SUBJECT @ _CON-SEL ! ;

: _CON-LOG-CAPTURED  ( addr len -- )
    DUP IF S" Output" 2SWAP _CON-LINES ELSE 2DROP THEN ;

\ =====================================================================
\  Practice `modules` binding resolution & place-scoped file reads
\ =====================================================================

: _CON-MODULES-ROLE$  ( -- a u )  S" modules" ;

\ The binding record the Practice lends Control, or 0 outside a Practice.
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
    _CF-BOUND @ 0= IF STR-TRIM THEN
    DUP 0= IF 2DROP EXIT THEN
    OVER C@ [CHAR] / <> IF
        [CHAR] / _CON-PATH-BUF C!
        1 _CON-PATH-U !
    THEN
    DUP _CON-PATH-U @ + IRES-VFS-PATH-MAX > IF 2DROP 0 _CON-PATH-U ! EXIT THEN
    DUP >R _CON-PATH-BUF _CON-PATH-U @ + SWAP MOVE
    R> _CON-PATH-U +! ;

: _CON-MAKE-FTPATH  ( -- )
    _CON-PATH-U @ DUP _CON-FTPATH-U !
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
VARIABLE _CON-EV-CAPLEN
VARIABLE _CON-EV-ST
VARIABLE _CON-EV-EXC

: _CON-EVAL-SRC-BODY  ( -- )
    _CON-EV-A @ _CON-EV-U @ SOURCE-EVALUATE-CHECKED _CON-EV-ST ! ;

: _CON-EVAL-TOK-BODY  ( -- )
    _CON-EV-A @ _CON-EV-U @ TOKEN-EVALUATE-CHECKED _CON-EV-ST ! ;

: _CON-RUN-CAPTURED-SRC  ( addr len -- status )
    _CON-EV-U ! _CON-EV-A !
    0 _CON-EV-ST !
    _CON-CAP-BUF @ _CON-CAP-SIZE OUT-CAPTURE-START
    ['] _CON-EVAL-SRC-BODY CATCH _CON-EV-EXC !
    OUT-CAPTURE-END _CON-EV-CAPLEN !
    _CON-CAP-BUF @ _CON-EV-CAPLEN @ _CON-LOG-CAPTURED
    _CON-EV-EXC @ IF
        S" Error" S" Exception during evaluation" _CON-LINE
        EVAL-S-THROW EXIT
    THEN
    _CON-EV-ST @ ;

: _CON-RUN-CAPTURED-TOK  ( addr len -- status )
    _CON-EV-U ! _CON-EV-A !
    0 _CON-EV-ST !
    _CON-CAP-BUF @ _CON-CAP-SIZE OUT-CAPTURE-START
    ['] _CON-EVAL-TOK-BODY CATCH _CON-EV-EXC !
    OUT-CAPTURE-END _CON-EV-CAPLEN !
    _CON-CAP-BUF @ _CON-EV-CAPLEN @ _CON-LOG-CAPTURED
    _CON-EV-EXC @ IF
        S" Error" S" Exception during token replay" _CON-LINE
        EVAL-S-THROW EXIT
    THEN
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
    _CF-BOUND @ ?DUP IF
        -1 _CON-BT-ANY !
        DUP PLACE-WRITABLE? 0= IF DROP 0 0 EVAL-S-MISMATCH EXIT THEN
        >R _CON-PATH-BUF _CON-PATH-U @ _CON-SRC-BUF @ _CON-SRC-SIZE R@
        _CON-READ-PLACE-FILE IF R> SWAP 0 EXIT THEN
        DROP R> DROP 0 0 EVAL-S-TOKENS EXIT
    THEN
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
        S" Error" S" Empty or overlong module path" _CON-LINE
        EVAL-S-TOKENS EXIT
    THEN
    _CON-FIND-BUILD-TARGET ?DUP IF
        >R 2DROP R@ EVAL-S-MISMATCH = IF
            S" Error" S" Workspace is read-only" _CON-LINE
        ELSE
            _CON-BT-ANY @ 0= IF
                S" Error" S" No modules place bound" _CON-LINE
            ELSE
                _CON-MSG-RST S" Cannot read " _CON-MSG+
                _CON-PATH-BUF _CON-PATH-U @ _CON-MSG+
                S" Error" _CON-MSG-BUF _CON-MSG-U @ _CON-LINE
            THEN
        THEN
        R> EXIT
    THEN
    _CON-BT-SLEN ! _CON-BT-PL !
    0 _CON-BT-TLEN ! 0 _CON-BT-ST !
    _CON-CAP-BUF @ _CON-CAP-SIZE OUT-CAPTURE-START
    ['] _CON-BUILD-BODY CATCH _CON-BT-EXC !
    OUT-CAPTURE-END _CON-EV-CAPLEN !
    _CON-CAP-BUF @ _CON-EV-CAPLEN @ _CON-LOG-CAPTURED
    _CON-BT-EXC @ IF
        S" Error" S" Exception while building token file" _CON-LINE
        EVAL-S-THROW EXIT
    THEN
    _CON-BT-ST @ IF
        _CON-MSG-RST S" Token build failed (status " _CON-MSG+
        _CON-BT-ST @ NUM>STR _CON-MSG+ S" )" _CON-MSG+
        S" Error" _CON-MSG-BUF _CON-MSG-U @ _CON-LINE
        _CON-BT-ST @ EXIT
    THEN
    _CON-MAKE-FTPATH
    _CON-FTPATH-BUF _CON-FTPATH-U @ _CON-BT-PL @ TRUE _CON-REPLACE PLACE-VREPL!
    IF
        S" Error" S" Could not stage token file replacement" _CON-LINE
        EVAL-S-TOKENS EXIT
    THEN
    _CON-TOK-BUF @ _CON-BT-TLEN @ _CON-REPLACE VREPL-REPLACE
    _CON-REPLACE VREPL-FINI DROP
    DUP VREPL-S-OK <> OVER VREPL-S-COMMITTED-CLEANUP <> AND IF
        DROP
        S" Error" S" Could not write token file" _CON-LINE
        EVAL-S-TOKENS EXIT
    THEN
    DROP
    _CON-FTPATH-BUF _CON-FTPATH-U @ _CON-BT-PL @ _CON-URI IRES-PLACE! 0= IF
        _CON-URI _CON-STR _CON-RESOURCE _CON-URI CV-FREE 0= IF
            S" Built" _CON-SEL @ _CON-ITEM _CON-TAG! 0 EXIT
        THEN
    THEN
    S" Built" _CON-FTPATH-BUF _CON-FTPATH-U @ _CON-LINE 0 ;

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
    \ REQUIRE consumes a single word. A locator must never add source
    \ tokens to its command line.
    DUP 0 ?DO OVER I + C@ BL <= IF
        2DROP S" Library path must be one word" _CON-FAIL EVAL-S-TOKENS UNLOOP EXIT
    THEN LOOP
    _CON-MSG-RST S" REQUIRE " _CON-MSG+ _CON-MSG+
    _CON-MSG-BUF _CON-MSG-U @ _CON-RUN-CAPTURED-SRC
    DUP 0= IF
        S" Library" _CON-MSG-BUF _CON-MSG-U @ _CON-LINE
    ELSE
        _CON-MSG-RST S" REQUIRE failed (status " _CON-MSG+
        DUP NUM>STR _CON-MSG+ S" )" _CON-MSG+
        S" Error" _CON-MSG-BUF _CON-MSG-U @ _CON-LINE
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
                _CON-MSG-RST
                _CON-FTPATH-BUF _CON-FTPATH-U @ _CON-MSG+
                S"  (token form)" _CON-MSG+
                S" Loaded" _CON-MSG-BUF _CON-MSG-U @ _CON-LINE
            ELSE
                _CON-MSG-RST S" Token load failed (status " _CON-MSG+
                DUP NUM>STR _CON-MSG+ S" )" _CON-MSG+
                S" Error" _CON-MSG-BUF _CON-MSG-U @ _CON-LINE
            THEN
            EXIT
        THEN
        _CON-MSG-RST _CON-FTPATH-BUF _CON-FTPATH-U @ _CON-MSG+
        S"  is out of date; loading source" _CON-MSG+
        S" Source" _CON-MSG-BUF _CON-MSG-U @ _CON-LINE
    ELSE
        DROP
    THEN
    _CON-SRC-BUF @ _CON-LM-SLEN @ _CON-RUN-CAPTURED-SRC
    DUP 0= IF
        _CON-MSG-RST
        _CON-PATH-BUF _CON-PATH-U @ _CON-MSG+
        S"  (source)" _CON-MSG+
        S" Loaded" _CON-MSG-BUF _CON-MSG-U @ _CON-LINE
    ELSE
        _CON-MSG-RST S" Load failed (status " _CON-MSG+
        DUP NUM>STR _CON-MSG+ S" )" _CON-MSG+
        S" Error" _CON-MSG-BUF _CON-MSG-U @ _CON-LINE
    THEN ;

: _CON-TRY-PLACE-LOAD  ( place -- status loaded? )
    DUP _CON-IS-SYSVOL-PLACE? IF
        DUP >R
        _CON-PATH-BUF _CON-PATH-U @ ROT PLACE-RESOLVE NIP 0= IF
            _CON-PATH-BUF _CON-PATH-U @ R> _CON-FTPATH-BUF IRES-VFS-PATH-MAX
            PLACE-BIND IF 2DROP EVAL-S-TOKENS TRUE EXIT THEN
            NIP 1- _CON-FTPATH-BUF 1+ SWAP _CON-REQUIRE-SYSVOL TRUE EXIT
        THEN
        R> DROP 0 FALSE EXIT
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
        S" Error" S" Empty or overlong module path" _CON-LINE
        EVAL-S-TOKENS EXIT
    THEN
    0 _CON-LM-ANY !
    _CF-BOUND @ ?DUP IF
        _CON-TRY-PLACE-LOAD IF EXIT THEN DROP
        S" Cannot read selected module" _CON-FAIL EVAL-S-TOKENS EXIT
    THEN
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
            S" Error" S" No modules place bound" _CON-LINE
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
    S" Error" _CON-MSG-BUF _CON-MSG-U @ _CON-LINE
    EVAL-S-TOKENS ;

: _CF-STATUS  ( -- )
    _CON-LAST-ENG @ UENG-LM1 = IF S" Last task on LM-1" _CON-ST+ EXIT THEN
    _CON-LAST-ENG @ UENG-MEGAPAD = IF S" Last task on MegaPad" _CON-ST+ EXIT THEN
    CHIPLET-TASKS? IF S" LM-1 ready" ELSE S" MegaPad" THEN _CON-ST+ ;

: CONTROL-FORTH-LAST-ENGINE@  ( instance -- engine )
    _CON-ACTIVATE _CON-LAST-ENG @ ;

: CONTROL-FORTH-LM1-TASKS@  ( instance -- n )
    _CON-ACTIVATE _CON-LM1-COUNT @ ;

\ A selected resource has exactly one possible source. Repeat the role
\ lookup at execution and never fall through to a namesake elsewhere.
: _CF-MODULE?  ( place -- flag )
    _CON-BINDINGS 0= IF _CON-CURRENT-INSTANCE @ CINST-HOME = EXIT THEN
    0 BEGIN _CON-MOD-NEXT OVER WHILE
        SWAP 2 PICK = IF 2DROP TRUE EXIT THEN
    REPEAT 2DROP DROP FALSE ;

\ Both languages use the live Workshop dictionary. Prefixes are optional
\ and do not change how the next line is read.
: _CF-LANGUAGE?  ( a u -- flag )
    2DUP S" :forth" STR-STR= IF 2DROP TRUE EXIT THEN S" :uroko" STR-STR= ;

: _CF-GUIDE  ( help? -- )
    IF
        S" Modules" S" :build #4   :load #4   :load /hello-uroko.f" _CON-LINE
        S" Evaluate" S" Type a line of code, or use :forth or :uroko." _CON-LINE
    ELSE S" Try a command" S" Type 6 7 * . in the command field. Click Run or press Enter to see 42. Up recalls your command." _CON-GUIDE 0 0 _CON-ADD THEN ;

: _CF-RUN  ( a u op place|0 -- status )
    _CF-BOUND ! DUP _CON-EVAL = IF DROP _CON-RUN-CAPTURED-SRC EXIT THEN
    _CF-BOUND @ ?DUP IF
        _CF-MODULE? 0= IF
            DROP 2DROP S" File has no modules grant" _CON-FAIL EVAL-S-TOKENS EXIT
        THEN
    THEN
    >R _CF-BOUND @ 0= IF STR-TRIM THEN
    2DUP S" .ft" STR-ENDS? IF
        2DROP R> DROP S" Select the .f source to check its token file" _CON-FAIL
        EVAL-S-TOKENS EXIT
    THEN
    R> _CON-LOAD = IF _CON-LOAD-MODULE-CORE ELSE _CON-BUILD-TOKEN-CORE THEN ;

: _CF-FILE-OPS  ( row -- build? load? )
    _CON-FILE@ ?DUP 0= IF 2DROP FALSE FALSE EXIT THEN
    >R S" .f" STR-ENDS? R@ _CF-MODULE? AND
    R> PLACE-WRITABLE? OVER AND SWAP ;

: _CF-SUBMIT  ( a u op place|0 -- status )
    UROKO-TASK-CLOCK >R _CF-RUN R> _CF-REMEMBER 0 _CF-BOUND ! ;

: _CF-CLOSE  ( -- )
    _CON-CAP-BUF  @ ?DUP IF FREE 0 _CON-CAP-BUF  ! THEN
    _CON-SRC-BUF  @ ?DUP IF FREE 0 _CON-SRC-BUF  ! THEN
    _CON-TOK-BUF  @ ?DUP IF FREE 0 _CON-TOK-BUF  ! THEN ;

: _CF-INIT  ( instance -- )
    _CON-ACTIVATE
    ['] _CF-SUBMIT _CON-SUBMIT-XT !
    ['] _CF-FILE-OPS _CON-FILE-OPS-XT !
    ['] _CF-LANGUAGE? _CON-LANGUAGE-XT !
    ['] _CF-GUIDE _CON-GUIDE-XT !
    ['] _CF-POLL _CON-POLL-XT !
    ['] _CF-STATUS _CON-STATUS-XT !
    ['] _CF-CLOSE  _CON-CLOSE-XT !
    0 _CON-CAP-BUF ! 0 _CON-SRC-BUF ! 0 _CON-TOK-BUF !
    -1 _CON-LAST-ENG ! 0 _CON-LM1-COUNT !
    ['] _CF-TASKS _CON-TASKS-XT !
    ['] _CF-BROWSE-TASKS _CON-BROWSE-TASKS-XT !
    ['] _CF-TASK-DETAIL _CON-TASK-XT !
    _CON-CAP-SIZE ALLOCATE 0<> ABORT" Control: capture alloc" _CON-CAP-BUF !
    _CON-SRC-SIZE ALLOCATE 0<> ABORT" Control: source alloc" _CON-SRC-BUF !
    _CON-TOK-SIZE ALLOCATE 0<> ABORT" Control: token alloc" _CON-TOK-BUF !
    _CON-CURRENT-INSTANCE @ _CON-INIT
    S" terminal-title" UTUI-BY-ID ?DUP IF
        S" text" S" Terminal    Forth + Uroko" UTUI-SET-ATTR
    THEN ;

CREATE _CF-COMP-DESC COMP-DESC ALLOT

: CONTROL-FORTH-ENTRY  ( desc -- )
    _CF-COMP-DESC _CF-STATE-SIZE ['] _CF-INIT _CON-ENTRY
    PLACES-NEED-HOME _CF-COMP-DESC COMP.PLACE-NEEDS ! ;
