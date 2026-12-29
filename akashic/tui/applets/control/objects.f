\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Resolve a result again at the point of use. Components and operations
\ share an instance identity. A file also remembers the grant that named it.

PROVIDED akashic-tui-control-objects

REQUIRE results.f
REQUIRE ../../../runtime/registry.f
REQUIRE ../../../interop/capability.f

: _CON-REG  ( -- reg|0 )
    S" org.akashic.runtime.registry" _CON-CURRENT-INSTANCE @ CINST-SERVICE ;
: _CON-PLACES  ( -- set|0 )
    S" org.akashic.fs.places" _CON-CURRENT-INSTANCE @ CINST-SERVICE ;
: _CON-COMP-ID  ( inst -- a u )
    CINST-DESC DUP COMP.ID-A @ SWAP COMP.ID-U @ ;
: _CON-COMP-STATE  ( inst -- a u )
    DUP CINST.LAST-ERROR @ IF DROP S" Error" EXIT THEN
    CINST-SERVICE? IF S" Work due" ELSE S" Open" THEN ;
: _CON-INSTANCE  ( row -- inst|0 )
    _CON-REG ?DUP IF >R _CON-ID R> CREG-INST-FIND ELSE DROP 0 THEN ;

: _CON-COMP-TEXT  ( inst -- a u )
    >R _CON-MSG-RST R@ _CON-COMP-ID _CON-MSG+
    S"  instance " _CON-MSG+ R@ CINST.ID @ NUM>STR _CON-MSG+
    S"  rev " _CON-MSG+ R> CINST.REVISION @ NUM>STR _CON-MSG+ _CON-MSG ;

: _CON-COMP-ROW  ( inst -- )
    >R R@ _CON-COMP-STATE R@ _CON-COMP-TEXT _CON-COMPONENT
    R@ CINST.ID @ R> CINST.GENERATION @ _CON-ADD ;

: _CON-COMPONENTS  ( -- )
    _CON-REG ?DUP 0= IF S" Registry" S" Component list unavailable" _CON-LINE EXIT THEN
    DUP CREG.INST-N @ 0= IF S" Registry" S" No live components" _CON-LINE THEN
    DUP CREG.INST-N @ 0 ?DO I OVER CREG-INST-NTH ?DUP IF _CON-COMP-ROW THEN LOOP DROP ;

: _CON-TASKS  ( -- )
    _CON-TASKS-XT @ DUP IF EXECUTE THEN
    0= IF S" Tasks" S" No tasks held for this session" _CON-LINE THEN ;

: _CON-OP-ROW  ( cap inst -- )
    OVER >R >R DUP CAP.IN-SCHEMA @ IF S" Arguments" ELSE S" Call" THEN ROT CAP-ID
    _CON-OP R@ CINST.ID @ R> CINST.GENERATION @ _CON-ADD
    R> _CON-NOMEM @ IF DROP EXIT THEN
    DUP CAP.TITLE-A @ SWAP CAP.TITLE-U @ DUP IF
        _CON-SEL @ _CON-ITEM _CON-R-VALUE + CV-STRING! IF _CON-OOM THEN
    ELSE 2DROP THEN ;

: _CON-COMP-DETAIL  ( -- )
    _CON-TARGET _CON-INSTANCE ?DUP 0= IF _CON-STALE EXIT THEN
    >R _CON-MSG-RST R@ _CON-COMP-TEXT 2DROP
    S"   " _CON-MSG+ R@ _CON-COMP-STATE _CON-MSG+
    S"   Version " _CON-MSG+ R@ CINST-DESC DUP COMP.VERSION-A @ SWAP COMP.VERSION-U @ _CON-MSG+
    S"   Generation " _CON-MSG+ R@ CINST.GENERATION @ NUM>STR _CON-MSG+
    S"   State size " _CON-MSG+ R@ CINST-DESC COMP.STATE-SIZE @ NUM>STR _CON-MSG+
    S"  bytes" _CON-MSG+
    R@ CINST.LAST-ERROR @ ?DUP IF S"   Error " _CON-MSG+ NUM>STR _CON-MSG+ THEN
    S" Component" _CON-MSG _CON-LINE
    R> DUP CINST-DESC COMP.CAPS-N @ 0 ?DO
        I OVER CINST-DESC COMP-CAP-NTH OVER _CON-OP-ROW
    LOOP DROP ;

: _CON-OP@  ( -- cap|0 )
    _CON-KIND _CON-OP <> IF 0 EXIT THEN
    _CON-TARGET _CON-INSTANCE ?DUP IF
        CINST-DESC >R _CON-TARGET _CON-TEXT R> COMP-CAP-FIND
    ELSE 0 THEN ;

: _CON-TYPE$  ( type -- a u )
    CASE
        CV-T-NULL OF S" null" ENDOF
        CV-T-BOOL OF S" boolean" ENDOF
        CV-T-INT OF S" integer" ENDOF
        CV-T-F32 OF S" number" ENDOF
        CV-T-STRING OF S" string" ENDOF
        CV-T-BYTES OF S" bytes" ENDOF
        CV-T-LIST OF S" list" ENDOF
        CV-T-MAP OF S" object" ENDOF
        CV-T-RESOURCE OF S" resource" ENDOF
        >R S" value" R>
    ENDCASE ;

: _CON-TYPES+  ( schema -- )
    ?DUP 0= IF S" value" _CON-MSG+ EXIT THEN
    CS.TYPE-MASK @ FALSE CV-T-RESOURCE 1+ 0 DO
        OVER I CS-TYPE-BIT AND IF
            IF S"  or " _CON-MSG+ THEN I _CON-TYPE$ _CON-MSG+ TRUE
        THEN
    LOOP 2DROP ;

: _CON-INPUT-DETAIL  ( schema|0 -- )
    ?DUP 0= IF S" Input" S" No argument" _CON-LINE EXIT THEN
    _CON-MSG-RST DUP _CON-TYPES+ S" Input" _CON-MSG _CON-LINE
    DUP CS.FIELD-N @ 0 ?DO
        DUP CS.FIELDS @ I CS-FIELD-SIZE * +
        _CON-MSG-RST DUP CSF.KEY-A @ OVER CSF.KEY-U @ _CON-MSG+
        S"  (" _CON-MSG+ DUP CSF.SCHEMA @ _CON-TYPES+ S" )" _CON-MSG+
        CSF.FLAGS @ CSF-F-REQUIRED AND IF S" Required" ELSE S" Optional" THEN
        _CON-MSG _CON-LINE
    LOOP DROP ;

: _CON-OP-DETAIL  ( -- )
    _CON-OP@ ?DUP 0= IF _CON-STALE EXIT THEN
    >R S" Operation" R@ CAP-ID _CON-LINE
    S" Purpose" R@ CAP.DESC-A @ R@ CAP.DESC-U @ _CON-LINE
    R@ CAP.IN-SCHEMA @ _CON-INPUT-DETAIL
    R@ CAP.EFFECTS @ CAP-E-OBSERVE = IF S" Access" S" Observe" _CON-LINE ELSE
        R@ CAP.EFFECTS @ CAP-E-NAVIGATE = IF S" Access" S" Navigate" _CON-LINE
        ELSE S" Access" S" Subject to Desk approval" _CON-LINE THEN
    THEN
    R> _CON-TARGET _CON-INSTANCE _CON-OP-ROW ;

: _CON-PLACE-ADD  ( tag-a tag-u a u kind place -- )
    >R _CON-PLACES DUP PLSET-REVISION R> SWAP ROT >R
    _CON-ADD _CON-NOMEM @ IF R> DROP EXIT THEN
    R> _CON-SEL @ _CON-ITEM _CON-R-SET + ! ;

: _CON-PLACE-ROW  ( place -- )
    >R _CON-MSG-RST R@ PLACE-NAME _CON-MSG+ S"  - " _CON-MSG+
    R@ PLACE-STATUS IF R@ PLACE-WHY _CON-MSG+ ELSE
        R@ PLACE-WRITABLE? IF S" Check path (writable)" ELSE S" Check path (read-only)" THEN
        _CON-MSG+
    THEN
    S" Places" _CON-MSG _CON-PLACE R> _CON-PLACE-ADD ;

: _CON-SERVICES  ( -- )
    _CON-COUNT
    _CON-REG IF
        S" Registry" S" List live components" _CON-REGISTRY 0 0 _CON-ADD
    THEN
    _CON-PLACES ?DUP IF
        PLSET-FIRST BEGIN DUP WHILE DUP _CON-PLACE-ROW PLACE-NEXT REPEAT DROP
    THEN
    _CON-COUNT = IF S" Services" S" No services available" _CON-LINE THEN ;

: _CON-GRANT  ( row -- place|0 )
    _CON-PLACES DUP 0= IF NIP EXIT THEN
    OVER _CON-R-SET + @ OVER <> IF 2DROP 0 EXIT THEN
    OVER _CON-R-GEN + @ OVER PLSET-REVISION <> IF 2DROP 0 EXIT THEN
    SWAP _CON-R-ID + @ DUP ROT PLSET-MEMBER? 0= IF DROP 0 THEN ;

: _CON-FILE@  ( row -- a u place|0 )
    DUP _CON-R-KIND + @ _CON-FILE <> IF DROP 0 0 0 EXIT THEN
    DUP _CON-GRANT ?DUP 0= IF DROP 0 0 0 EXIT THEN
    >R _CON-TEXT _CON-PLACES IRES-PLACE-PARSE
    SWAP DUP R> <> ROT OR IF DROP 2DROP 0 0 0 THEN ;

: _CON-STAT  ( path-a path-u place -- size|-1 status )
    PLACE-RESOLVE ?DUP IF
        NIP DUP VFS-E-NOENT = IF DROP S" Result" S" Path not found" _CON-LINE
        ELSE S" Error" ROT _CON-NUM THEN 0 CBUS-S-NOT-FOUND EXIT
    THEN
    DUP IN.TYPE @ VFS-T-DIR = IF DROP -1 ELSE IN.SIZE-LO @ THEN 0 ;

\ The locator stays intact for interoperation. Size and identity belong
\ to the same result so inspecting the file leaves a single selection.
: _CON-RESOURCE  ( uri-a uri-u -- status )
    2DUP _CON-PLACES IRES-PLACE-PARSE ?DUP IF
        >R DROP 2DROP 2DROP
        R> IRES-S-NO-PLACE = IF S" File outside the granted places" _CON-FAIL CBUS-S-DENIED
        ELSE S" Expected a vfs://place/path resource" _CON-FAIL CBUS-S-INVALID THEN EXIT
    THEN
    DUP >R _CON-STAT ?DUP IF R> DROP >R DROP 2DROP R> EXIT THEN
    R> SWAP >R R@ 0< IF S" Folder" ELSE S" File" THEN
    ROT >R 2SWAP _CON-FILE R> _CON-PLACE-ADD
    _CON-NOMEM @ IF R> DROP CBUS-S-NOMEM EXIT THEN
    _CON-SEL @ DUP _CON-LAST-FILE ! _CON-ITEM _CON-R-DETAIL + R> SWAP !
    CBUS-S-OK ;

: _CON-PATH  ( a u -- )
    _CON-TARGET _CON-GRANT ?DUP 0= IF 2DROP _CON-STALE EXIT THEN
    _CON-URI IRES-PLACE! IF S" Invalid file path" _CON-FAIL EXIT THEN
    _CON-URI _CON-STR _CON-RESOURCE _CON-ERROR ! _CON-URI CV-FREE ;

: _CON-INSPECT-FILE  ( -- )
    _CON-TARGET DUP _CON-GRANT 0= IF DROP _CON-STALE EXIT THEN
    _CON-TEXT _CON-RESOURCE _CON-ERROR ! ;

\ The watch updates the chosen row in place. No task is awaited and no
\ history entry is allocated by a poll. Service stops at a terminal state.
: _CON-WATCH!  ( flag row -- )
    _CON-R-WATCH + DUP @ 0<> IF -1 _CON-WATCHES +! THEN
    OVER IF 1 _CON-WATCHES +! THEN ! _CON-SERVICE! ;

: _CON-WATCH  ( flag -- )
    _CON-KIND DUP _CON-COMPONENT = SWAP _CON-TASK = OR 0= IF
        DROP S" Choose a component or task to watch" _CON-FAIL EXIT
    THEN
    DUP IF
        _CON-KIND _CON-TASK = IF
            _CON-TARGET _CON-ID _CON-POLL-XT @ EXECUTE
            0= IF 2DROP DROP S" Choose a pending task" _CON-FAIL EXIT THEN 2DROP
        ELSE
            _CON-TARGET _CON-INSTANCE 0= IF DROP _CON-STALE EXIT THEN
        THEN
    THEN
    _CON-TARGET _CON-WATCH! 0 _CON-NEXT-POLL !
    _CON-SUBJECT @ _CON-SEL ! ;

: _CON-POLL-COMP  ( row -- changed? )
    DUP _CON-INSTANCE ?DUP 0= IF
        FALSE OVER _CON-WATCH! S" Closed" ROT _CON-TAG! TRUE EXIT
    THEN
    2DUP _CON-COMP-STATE ROT _CON-TAG STR-STR=
    2 PICK _CON-R-REV + @ 2 PICK CINST.REVISION @ = AND IF 2DROP FALSE EXIT THEN
    DUP CINST.REVISION @ 2 PICK _CON-R-REV + !
    DUP _CON-COMP-STATE 3 PICK _CON-TAG!
    _CON-COMP-TEXT ROT _CON-R-TEXT + CV-STRING! IF _CON-OOM THEN TRUE ;

: _CON-POLL-TASK  ( row -- changed? )
    DUP _CON-ID _CON-POLL-XT @ EXECUTE
    0= IF FALSE 3 PICK _CON-WATCH! ROT _CON-TAG! TRUE EXIT THEN
    2DUP 4 PICK _CON-TAG STR-STR= IF 2DROP DROP FALSE EXIT THEN
    ROT _CON-TAG! TRUE ;

: _CON-POLL  ( -- changed? )
    _CON-WATCHES @ 0= MS@ _CON-NEXT-POLL @ < OR IF FALSE EXIT THEN
    MS@ 500 + _CON-NEXT-POLL !
    FALSE _CON-COUNT 0 ?DO
        I _CON-ITEM DUP _CON-R-WATCH + @ IF
            DUP _CON-R-KIND + @ _CON-TASK = IF _CON-POLL-TASK ELSE _CON-POLL-COMP THEN OR
        ELSE DROP THEN
    LOOP ;
