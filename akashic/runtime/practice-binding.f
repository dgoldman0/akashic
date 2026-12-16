\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  practice-binding.f - What a Practice holds by name
\ =====================================================================
\  A Practice's binding record names what the Practice holds, each
\  thing under a name unique in the Practice: a place, a folder of one
\  of the machine's volumes, or one resource of one owner, such as a
\  Library collection or a Streams source, by the qualified locator its
\  owner answered when it realized the resource.  The head pins the
\  record's exact bytes by their SHA3-256 digest (PHEAD.BINDING-ROOT), so
\  one head names one binding record; runtime/vfs-practice-binding.f
\  keeps it.  A head whose binding root is zero binds nothing.
\
\  A binding grants nothing by being there.  The record says who reads
\  and who writes each bound place: the Practice's default grants, which
\  every bound place takes unless it names readers and writers of its
\  own (PBND-PLACE-F-OWN), and a place's own grants, which replace them.
\  A component's declared needs grant nothing on a bound place.  Roles
\  are names components look bindings up by; the runtime reads one,
\  documents, the place where a person's documents go, which at most one
\  place takes.  docs/runtime/practice-binding.md is the design.
\
\  The record is pointer-free: a header of cells, four tables of
\  fixed-size entries in a fixed order (places, grants, resources,
\  roles), and a string area that entries name by offset and length.  It
\  holds no pointer, instance, lens binding, acquisition token, live
\  grant, user choice or sample content.
\
\  A builder (PBB) collects a description, borrowing its strings, and
\  PBB-BUILD encodes it into one allocated record and checks it.
\  PBND-VALID? checks a record's bytes whole.  Accessors read a valid
\  record in place.  Every table grows with what it holds, so memory
\  bounds a record.  The limits that stay are the interfaces': a binding
\  or role name and a volume's name follow the place-name rule
\  (utils/fs/place-name.f), a folder the rule PLACES-DECLARE applies, an
\  owner's id and a projection the qualified locator's.
\ =====================================================================

PROVIDED akashic-runtime-pbnd

REQUIRE identity.f
REQUIRE resource-ref.f
REQUIRE ../interop/qualified-locator.f
REQUIRE ../utils/fs/places.f
REQUIRE ../utils/record-table.f
REQUIRE ../utils/memory-span.f
REQUIRE ../utils/string.f
REQUIRE ../text/utf8.f
REQUIRE ../math/sha3.f

0 CONSTANT PBND-S-OK
1 CONSTANT PBND-S-INVALID
2 CONSTANT PBND-S-NOMEM

0x3130444E42504B41 CONSTANT PBND-MAGIC      \ "AKPBND01"
1 CONSTANT PBND-FORMAT

\ A bound place with this flag names its own readers and writers, in
\ grants of its own; one without it takes the Practice's default grants.
1 CONSTANT PBND-PLACE-F-OWN
1 CONSTANT _PBND-PLACE-F-KNOWN

\ The place a default grant names: every bound place that names no
\ readers and writers of its own.
-1 CONSTANT PBND-DEFAULT

\ The tables, in the order the record holds them.  A binding is a place
\ or a resource; a grant names a place, a role a binding.
0 CONSTANT PBND-PLACES
1 CONSTANT PBND-GRANTS
2 CONSTANT PBND-RESOURCES
3 CONSTANT PBND-ROLES
4 CONSTANT _PBND-TABLES

\ The role the runtime reads: the place where a person's documents go.
: PBND-ROLE-DOCUMENTS$  ( -- a u ) S" documents" ;

\ =====================================================================
\  Layout
\ =====================================================================

\ Header: magic, format, the record's size in bytes, each table's count
\ and the string area's size.
 0 CONSTANT _PBH-MAGIC
 8 CONSTANT _PBH-FORMAT
16 CONSTANT _PBH-SIZE
24 CONSTANT _PBH-COUNTS
_PBH-COUNTS _PBND-TABLES 8 * + CONSTANT _PBH-STRINGS
_PBH-STRINGS 8 + CONSTANT PBND-HEADER-SIZE

\ A string is two cells: its offset into the string area and its length;
\ no string at all is offset 0 and length 0.  In a builder's entries the
\ same two cells hold its address and length.  A place and a resource
\ both begin with the binding's name and the label a person reads.
 0 CONSTANT _PBI-NAME
16 CONSTANT _PBI-LABEL

\ Place: name, label, the volume's name, the folder, the access ceiling,
\ flags.
32 CONSTANT _PBP-VOLUME
48 CONSTANT _PBP-FOLDER
64 CONSTANT _PBP-ACCESS
72 CONSTANT _PBP-FLAGS
80 CONSTANT _PBP-SIZE

\ Grant: the place's index, or PBND-DEFAULT, a component, its access.
 0 CONSTANT _PBG-PLACE
 8 CONSTANT _PBG-COMPONENT
24 CONSTANT _PBG-ACCESS
32 CONSTANT _PBG-SIZE

\ Resource: name, label, the owner's id, the component that runs the
\ owner, and the locator the owner realized, in fields: its resource's
\ identity, the mode, the domain revision, the digest's kind, the
\ digest and the projection, which an identity locator has none of.
 32 CONSTANT _PBR-OWNER
 48 CONSTANT _PBR-COMPONENT
 64 CONSTANT _PBR-ID
 96 CONSTANT _PBR-MODE
104 CONSTANT _PBR-REVISION
112 CONSTANT _PBR-DIGEST-KIND
120 CONSTANT _PBR-DIGEST
152 CONSTANT _PBR-PROJECTION
168 CONSTANT _PBR-SIZE

\ Role: the binding's table and index, and the role's name.
 0 CONSTANT _PBO-TABLE
 8 CONSTANT _PBO-INDEX
16 CONSTANT _PBO-NAME
32 CONSTANT _PBO-SIZE

CREATE _PBND-ENTRY-SIZES  _PBP-SIZE , _PBG-SIZE , _PBR-SIZE , _PBO-SIZE ,
: _PBND-ENTRY-SIZE  ( table -- u ) 8 * _PBND-ENTRY-SIZES + @ ;

\ Each table's string fields, by offset, ended by -1.
CREATE _PBND-STRS-P  _PBI-NAME , _PBI-LABEL , _PBP-VOLUME , _PBP-FOLDER , -1 ,
CREATE _PBND-STRS-G  _PBG-COMPONENT , -1 ,
CREATE _PBND-STRS-R
    _PBI-NAME , _PBI-LABEL , _PBR-OWNER , _PBR-COMPONENT , _PBR-PROJECTION , -1 ,
CREATE _PBND-STRS-O  _PBO-NAME , -1 ,
CREATE _PBND-STRS  _PBND-STRS-P , _PBND-STRS-G , _PBND-STRS-R , _PBND-STRS-O ,
: _PBND-STR-FIELDS  ( table -- a ) 8 * _PBND-STRS + @ ;

\ =====================================================================
\  Reading a record
\ =====================================================================

: PBND-SIZE@  ( record -- u ) _PBH-SIZE + @ ;
: PBND-COUNT  ( table record -- n ) _PBH-COUNTS + SWAP 8 * + @ ;

\ Where TABLE's entries start.
: PBND-TABLE  ( table record -- address )
    DUP PBND-HEADER-SIZE + SWAP ROT 0 ?DO
        I OVER PBND-COUNT I _PBND-ENTRY-SIZE * ROT + SWAP
    LOOP
    DROP ;

\ Entry INDEX of TABLE.
: PBND-ENTRY  ( index table record -- entry )
    OVER >R PBND-TABLE SWAP R> _PBND-ENTRY-SIZE * + ;

: PBND-STRINGS  ( record -- address )
    DUP PBND-SIZE@ OVER + SWAP _PBH-STRINGS + @ - ;

\ The string FIELD names, in RECORD's string area.
: PBND-STR  ( field record -- a u )
    PBND-STRINGS OVER @ + SWAP 8 + @ ;

\ A binding's name and label, a place's or a resource's.
: PBND-E.NAME   ( binding -- field ) _PBI-NAME + ;
: PBND-E.LABEL  ( binding -- field ) _PBI-LABEL + ;
\ A place.
: PBND-P.VOLUME  ( place -- field ) _PBP-VOLUME + ;
: PBND-P.FOLDER  ( place -- field ) _PBP-FOLDER + ;
: PBND-P.ACCESS  ( place -- a ) _PBP-ACCESS + ;
: PBND-P.FLAGS   ( place -- a ) _PBP-FLAGS + ;
\ A grant.
: PBND-G.PLACE      ( grant -- a ) _PBG-PLACE + ;
: PBND-G.COMPONENT  ( grant -- field ) _PBG-COMPONENT + ;
: PBND-G.ACCESS     ( grant -- a ) _PBG-ACCESS + ;
\ A resource.
: PBND-R.OWNER      ( resource -- field ) _PBR-OWNER + ;
: PBND-R.COMPONENT  ( resource -- field ) _PBR-COMPONENT + ;
\ A role.
: PBND-O.TABLE  ( role -- a ) _PBO-TABLE + ;
: PBND-O.INDEX  ( role -- a ) _PBO-INDEX + ;
: PBND-O.NAME   ( role -- field ) _PBO-NAME + ;

\ The name and the label of binding INDEX of TABLE, PBND-PLACES or
\ PBND-RESOURCES.
: PBND-NAME$  ( index table record -- a u )
    DUP >R PBND-ENTRY PBND-E.NAME R> PBND-STR ;
: PBND-LABEL$  ( index table record -- a u )
    DUP >R PBND-ENTRY PBND-E.LABEL R> PBND-STR ;

\ The SHA3-256 digest of RECORD's bytes, which a head pins, at DST.
: PBND-DIGEST  ( record dst -- )
    >R SHA3-256-BEGIN DUP PBND-SIZE@ SHA3-256-ADD R> SHA3-256-END ;

: PBND-FREE  ( record -- ) ?DUP IF FREE THEN ;

VARIABLE _PBF-RECORD
VARIABLE _PBF-NAME-A
VARIABLE _PBF-NAME-U

\ The index of the first binding of TABLE named _PBF-NAME, or -1.
: _PBF-IN  ( table -- index | -1 )
    DUP _PBF-RECORD @ PBND-COUNT 0 ?DO
        I OVER _PBF-RECORD @ PBND-NAME$ _PBF-NAME-A @ _PBF-NAME-U @ STR-STR= IF
            DROP I UNLOOP EXIT
        THEN
    LOOP
    DROP -1 ;

\ The binding NAME names, a place or a resource: its table and index,
\ or -1 -1 when RECORD binds nothing of that name.
: PBND-FIND  ( name-a name-u record -- table index )
    _PBF-RECORD ! _PBF-NAME-U ! _PBF-NAME-A !
    PBND-PLACES _PBF-IN DUP 0< 0= IF PBND-PLACES SWAP EXIT THEN DROP
    PBND-RESOURCES _PBF-IN DUP 0< 0= IF PBND-RESOURCES SWAP EXIT THEN
    DROP -1 -1 ;

VARIABLE _PBN-RECORD

\ The first role at or after role AT that is ROLE: its binding's table
\ and index, and AT', the role after it, from which a caller asks again;
\ -1 -1 -1 when no role at or after AT is ROLE.  A caller starts at 0.
: PBND-ROLE-NEXT  ( role-a role-u at record -- table index at' )
    _PBN-RECORD !
    BEGIN DUP PBND-ROLES _PBN-RECORD @ PBND-COUNT < WHILE   ( ra ru at )
        DUP PBND-ROLES _PBN-RECORD @ PBND-ENTRY             ( ra ru at role )
        DUP PBND-O.NAME _PBN-RECORD @ PBND-STR 5 PICK 5 PICK STR-STR= IF
            >R NIP NIP R@ PBND-O.TABLE @ R> PBND-O.INDEX @ ROT 1+ EXIT
        THEN
        DROP 1+
    REPEAT
    DROP 2DROP -1 -1 -1 ;

\ The first resource at or after resource AT whose owner is OWNER: its
\ index, and AT', the resource after it, from which a caller asks again;
\ -1 -1 when no resource at or after AT is OWNER's.  A caller starts at 0.
: PBND-OWNER-NEXT  ( owner-a owner-u at record -- index at' )
    _PBN-RECORD !
    BEGIN DUP PBND-RESOURCES _PBN-RECORD @ PBND-COUNT < WHILE   ( oa ou at )
        DUP PBND-RESOURCES _PBN-RECORD @ PBND-ENTRY
        PBND-R.OWNER _PBN-RECORD @ PBND-STR 4 PICK 4 PICK STR-STR= IF
            NIP NIP DUP 1+ EXIT
        THEN
        1+
    REPEAT
    DROP 2DROP -1 -1 ;

VARIABLE _PBA-RECORD
VARIABLE _PBA-PLACE
VARIABLE _PBA-WHICH

\ The access RECORD gives the component COMPONENT names on bound place
\ PLACE: the access of its grant among the place's own when the place
\ names its readers and writers, else among the Practice's default
\ grants, never wider than the place's ceiling; -1 when no grant names
\ the component.
: PBND-ACCESS  ( component-a component-u place record -- access )
    _PBA-RECORD ! _PBA-PLACE !
    _PBA-PLACE @ PBND-PLACES _PBA-RECORD @ PBND-ENTRY
    PBND-P.FLAGS @ PBND-PLACE-F-OWN AND IF _PBA-PLACE @ ELSE PBND-DEFAULT THEN
    _PBA-WHICH !
    PBND-GRANTS _PBA-RECORD @ PBND-COUNT 0 ?DO
        I PBND-GRANTS _PBA-RECORD @ PBND-ENTRY              ( ca cu grant )
        DUP PBND-G.PLACE @ _PBA-WHICH @ = IF
            DUP PBND-G.COMPONENT _PBA-RECORD @ PBND-STR 4 PICK 4 PICK STR-STR= IF
                PBND-G.ACCESS @ NIP NIP
                _PBA-PLACE @ PBND-PLACES _PBA-RECORD @ PBND-ENTRY
                PBND-P.ACCESS @ MIN UNLOOP EXIT
            THEN
        THEN
        DROP
    LOOP
    2DROP -1 ;

CREATE _PBQ-REF-RAW RREF-SIZE 7 + ALLOT
: _PBQ-REF  ( -- ref ) _PBQ-REF-RAW 7 + -8 AND ;
VARIABLE _PBQ-E
VARIABLE _PBQ-RECORD

\ Builds at LOCATOR the qualified locator of resource INDEX, as its owner
\ realized it; QLOC-S-OK, or what QLOC refused.
: PBND-QLOC!  ( index record locator -- status )
    >R DUP _PBQ-RECORD ! PBND-RESOURCES SWAP PBND-ENTRY _PBQ-E !
    _PBQ-REF RREF-INIT
    _PBQ-E @ _PBR-ID + _PBQ-REF RREF.ID RID-COPY
    _PBQ-E @ PBND-R.OWNER _PBQ-RECORD @ PBND-STR
    _PBQ-E @ _PBR-MODE + @ QLOC-M-IDENTITY = IF
        _PBQ-REF R> QLOC-IDENTITY! EXIT
    THEN
    _PBQ-REF
    _PBQ-E @ _PBR-REVISION + @
    _PBQ-E @ _PBR-DIGEST +
    _PBQ-E @ _PBR-DIGEST-KIND + @
    _PBQ-E @ _PBR-PROJECTION + _PBQ-RECORD @ PBND-STR
    R> QLOC-EXACT! ;

\ =====================================================================
\  A binding's state in an activation
\ =====================================================================
\  What an activation keeps for each place binding when it takes the
\  record's places in (runtime/practice-activation.f, PACT-BIND): the
\  place it holds, or 0 when the binding is unavailable; the reason the
\  place cannot be used, or 0; and flags.

 0 CONSTANT _PBZ-PLACE
 8 CONSTANT _PBZ-STATUS
16 CONSTANT _PBZ-FLAGS
24 CONSTANT PBND-STATE-SIZE

1 CONSTANT PBND-STATE-F-MADE     \ its missing folder was made again, empty
2 CONSTANT PBND-STATE-F-BOOT     \ it names a place the boot declared

: PBND-STATE.PLACE   ( state -- a ) _PBZ-PLACE + ;
: PBND-STATE.STATUS  ( state -- a ) _PBZ-STATUS + ;
: PBND-STATE.FLAGS   ( state -- a ) _PBZ-FLAGS + ;

\ =====================================================================
\  The bindings view
\ =====================================================================
\  What Desk lends every component as org.akashic.practice.bindings: the
\  binding record the activation took and each binding's state there, to
\  read in place while the activation lasts.  A component looks bindings
\  up by name (PBND-FIND), by role (PBND-ROLE-NEXT) or by owner
\  (PBND-OWNER-NEXT) in PBVIEW-RECORD's record, and reads a binding's
\  state with PBVIEW-STATE.  A lookup grants nothing: a bound place
\  reaches a component only through the places Desk gives it, and every
\  call still needs a policy row and goes through the bus.

0x57454956444E4250 CONSTANT _PBVW-MAGIC     \ "PBNDVIEW"
 0 CONSTANT _PBVW-ID
 8 CONSTANT _PBVW-RECORD
16 CONSTANT _PBVW-STATES
24 CONSTANT PBVIEW-SIZE

\ An empty view, which binds nothing, as in recovery.
: PBVIEW-INIT  ( view -- )
    DUP PBVIEW-SIZE 0 FILL _PBVW-MAGIC SWAP _PBVW-ID + ! ;

\ The view reads RECORD, a valid binding record, and STATES, the
\ activation's state of each of its place bindings; both stay the
\ activation's.
: PBVIEW-SET  ( record states view -- )
    TUCK _PBVW-STATES + ! _PBVW-RECORD + ! ;

: PBVIEW-VALID?  ( view -- flag )
    DUP 0= IF EXIT THEN _PBVW-ID + @ _PBVW-MAGIC = ;

\ The binding record the view reads, or 0 when it binds nothing.
: PBVIEW-RECORD  ( view -- record | 0 )
    DUP PBVIEW-VALID? IF _PBVW-RECORD + @ ELSE DROP 0 THEN ;

VARIABLE _PBVS-VIEW

\ Whether the view's record holds binding INDEX of TABLE, a table of
\ bindings, PBND-PLACES or PBND-RESOURCES.
: _PBVIEW-HOLDS?  ( table index -- flag )
    _PBVS-VIEW @ PBVIEW-RECORD ?DUP 0= IF 2DROP 0 EXIT THEN
    >R OVER DUP PBND-PLACES <> SWAP PBND-RESOURCES <> AND IF R> DROP 2DROP 0 EXIT THEN
    DUP 0< IF R> DROP 2DROP 0 EXIT THEN
    SWAP R> PBND-COUNT < ;

\ The state of binding INDEX of TABLE: for a place, 0 or why it cannot be
\ used now, and its flags (PBND-STATE-F-*); 0 0 for a resource.  A
\ binding the view does not hold, in an empty view or past its table's
\ count, answers VFS-E-INVALID 0.
: PBVIEW-STATE  ( table index view -- status flags )
    _PBVS-VIEW !
    2DUP _PBVIEW-HOLDS? 0= IF 2DROP VFS-E-INVALID 0 EXIT THEN
    SWAP PBND-PLACES <> IF DROP 0 0 EXIT THEN
    _PBVS-VIEW @ _PBVW-STATES + @ ?DUP 0= IF DROP 0 0 EXIT THEN
    SWAP PBND-STATE-SIZE * + DUP PBND-STATE.STATUS @ SWAP PBND-STATE.FLAGS @ ;

\ =====================================================================
\  Checking a record
\ =====================================================================

VARIABLE _PBV-RECORD
VARIABLE _PBV-STRINGS-U      \ the string area's size
VARIABLE _PBV-TOTAL
VARIABLE _PBV-ENTRY
VARIABLE _PBV-OTHER
VARIABLE _PBV-DOCUMENTS
VARIABLE _PBV-AT-TABLE
VARIABLE _PBV-AT-INDEX
CREATE _PBV-LOCATOR-RAW QLOC-SIZE 7 + ALLOT
: _PBV-LOCATOR  ( -- locator ) _PBV-LOCATOR-RAW 7 + -8 AND ;

\ Where the last PBND-VALID? that answered false found the record wrong:
\ the table and the index of the entry it refused, or -1 -1 for the
\ header and the sizes.  A builder's caller names the part of its
\ description that entry came from.
: PBND-REFUSED  ( -- table index ) _PBV-AT-TABLE @ _PBV-AT-INDEX @ ;
: _PBV-AT!  ( table index -- ) _PBV-AT-INDEX ! _PBV-AT-TABLE ! ;

: _PBV-COUNT  ( table -- n ) _PBV-RECORD @ PBND-COUNT ;
: _PBV-NTH  ( index table -- entry ) _PBV-RECORD @ PBND-ENTRY ;
: _PBV-STR  ( field -- a u ) _PBV-RECORD @ PBND-STR ;

\ Whether FIELD names a string that lies in the string area, holds at
\ least one byte and is UTF-8 text.
: _PBV-STR-VALID?  ( field -- flag )
    DUP @ OVER 8 + @                         ( field offset length )
    OVER 0< OVER 1 < OR IF DROP 2DROP 0 EXIT THEN
    _PBV-STRINGS-U @ SWAP - > IF DROP 0 EXIT THEN
    _PBV-STR UTF8-VALID? ;

\ Whether FIELD names no string: offset and length 0.
: _PBV-NONE?  ( field -- flag ) DUP @ 0= SWAP 8 + @ 0= AND ;

\ The sizes add up: the header, each table at its count, and the string
\ area fill the record exactly, with no count that could wrap.
: _PBV-SIZES?  ( size -- flag )
    PBND-HEADER-SIZE _PBV-TOTAL !
    _PBND-TABLES 0 DO
        I _PBV-COUNT DUP 0< IF DROP DROP 0 UNLOOP EXIT THEN
        OVER I _PBND-ENTRY-SIZE / OVER < IF DROP DROP 0 UNLOOP EXIT THEN
        I _PBND-ENTRY-SIZE * _PBV-TOTAL +!
        DUP _PBV-TOTAL @ < IF DROP 0 UNLOOP EXIT THEN
    LOOP
    _PBV-RECORD @ _PBH-STRINGS + @ DUP 0< IF 2DROP 0 EXIT THEN
    2DUP < IF 2DROP 0 EXIT THEN
    DUP _PBV-STRINGS-U !
    _PBV-TOTAL +!
    _PBV-TOTAL @ = ;

\ Whether string field OFFSET of _PBV-ENTRY, an entry of TABLE, is a
\ valid string; a resource's projection may be none.
: _PBV-FIELD?  ( table offset -- flag )
    DUP _PBV-ENTRY @ + >R
    _PBR-PROJECTION = SWAP PBND-RESOURCES = AND R@ _PBV-NONE? AND IF
        R> DROP -1 EXIT
    THEN
    R> _PBV-STR-VALID? ;

\ Every string field of every entry is a valid string.
: _PBV-STRINGS-VALID?  ( -- flag )
    _PBND-TABLES 0 DO
        I _PBV-COUNT 0 ?DO
            J I _PBV-AT!
            I J _PBV-NTH _PBV-ENTRY !
            J _PBND-STR-FIELDS
            BEGIN DUP @ DUP 0< 0= WHILE              ( fields offset )
                J SWAP _PBV-FIELD? 0= IF DROP 0 UNLOOP UNLOOP EXIT THEN
                8 +
            REPEAT
            2DROP
        LOOP
    LOOP
    -1 ;

: _PBV-ACCESS?  ( access -- flag )
    DUP PLACE-READ-ONLY = SWAP PLACE-WRITABLE = OR ;

\ Each place: a name and a volume's name by the place-name rule, a folder
\ by the rule PLACES-DECLARE applies, a known access and known flags.
: _PBV-PLACES?  ( -- flag )
    PBND-PLACES _PBV-COUNT 0 ?DO
        PBND-PLACES I _PBV-AT!
        I PBND-PLACES _PBV-NTH _PBV-ENTRY !
        _PBV-ENTRY @ PBND-E.NAME _PBV-STR PLACE-NAME-VALID? 0= IF 0 UNLOOP EXIT THEN
        _PBV-ENTRY @ PBND-P.VOLUME _PBV-STR PLACE-NAME-VALID? 0= IF 0 UNLOOP EXIT THEN
        _PBV-ENTRY @ PBND-P.FOLDER _PBV-STR PLACE-FOLDER-VALID? 0= IF 0 UNLOOP EXIT THEN
        _PBV-ENTRY @ PBND-P.ACCESS @ _PBV-ACCESS? 0= IF 0 UNLOOP EXIT THEN
        _PBV-ENTRY @ PBND-P.FLAGS @ _PBND-PLACE-F-KNOWN INVERT AND IF
            0 UNLOOP EXIT
        THEN
    LOOP
    -1 ;

\ A resource: a name by the place-name rule and the locator its owner
\ realized, in canonical fields: an identity locator holds no revision,
\ digest kind, digest or projection, an exact one a projection; and the
\ locator they make is one QLOC takes.
: _PBV-RESOURCE?  ( index -- flag )
    _PBV-ENTRY @ PBND-E.NAME _PBV-STR PLACE-NAME-VALID? 0= IF DROP 0 EXIT THEN
    _PBV-ENTRY @ _PBR-MODE + @ DUP QLOC-M-IDENTITY = IF
        DROP
        _PBV-ENTRY @ _PBR-REVISION + @ IF DROP 0 EXIT THEN
        _PBV-ENTRY @ _PBR-DIGEST-KIND + @ QLOC-DK-NONE <> IF DROP 0 EXIT THEN
        _PBV-ENTRY @ _PBR-DIGEST + RID-ZERO? 0= IF DROP 0 EXIT THEN
        _PBV-ENTRY @ _PBR-PROJECTION + _PBV-NONE? 0= IF DROP 0 EXIT THEN
    ELSE
        QLOC-M-EXACT-DOMAIN <> IF DROP 0 EXIT THEN
        _PBV-ENTRY @ _PBR-PROJECTION + _PBV-NONE? IF DROP 0 EXIT THEN
    THEN
    _PBV-RECORD @ _PBV-LOCATOR PBND-QLOC! QLOC-S-OK = ;

: _PBV-RESOURCES?  ( -- flag )
    PBND-RESOURCES _PBV-COUNT 0 ?DO
        PBND-RESOURCES I _PBV-AT!
        I PBND-RESOURCES _PBV-NTH _PBV-ENTRY !
        I _PBV-RESOURCE? 0= IF 0 UNLOOP EXIT THEN
    LOOP
    -1 ;

\ No binding of TABLE takes the name of one before it: the binding
\ PBND-FIND finds under its name is itself.
: _PBV-NAMES-IN?  ( table -- flag )
    DUP _PBV-COUNT 0 ?DO
        DUP I _PBV-AT!
        I OVER _PBV-RECORD @ PBND-NAME$ _PBV-RECORD @ PBND-FIND
        I <> SWAP 2 PICK <> OR IF DROP 0 UNLOOP EXIT THEN
    LOOP
    DROP -1 ;

\ Each binding's name is its own, among places and resources alike.
: _PBV-NAMES?  ( -- flag )
    PBND-PLACES _PBV-NAMES-IN? 0= IF 0 EXIT THEN
    PBND-RESOURCES _PBV-NAMES-IN? ;

\ A grant: a known access, for the Practice's default or for a place that
\ names its own readers and writers, and then no wider than that place's
\ ceiling.
: _PBV-GRANT?  ( -- flag )
    _PBV-ENTRY @ PBND-G.ACCESS @ _PBV-ACCESS? 0= IF 0 EXIT THEN
    _PBV-ENTRY @ PBND-G.PLACE @ DUP PBND-DEFAULT = IF DROP -1 EXIT THEN
    DUP 0< OVER PBND-PLACES _PBV-COUNT < 0= OR IF DROP 0 EXIT THEN
    PBND-PLACES _PBV-NTH
    DUP PBND-P.FLAGS @ PBND-PLACE-F-OWN AND 0= IF DROP 0 EXIT THEN
    PBND-P.ACCESS @ _PBV-ENTRY @ PBND-G.ACCESS @ < 0= ;

\ Grants: each one a grant, and one for a component on each place, the
\ default's included.
: _PBV-GRANTS?  ( -- flag )
    PBND-GRANTS _PBV-COUNT 0 ?DO
        PBND-GRANTS I _PBV-AT!
        I PBND-GRANTS _PBV-NTH _PBV-ENTRY !
        _PBV-GRANT? 0= IF 0 UNLOOP EXIT THEN
        I 0 ?DO
            I PBND-GRANTS _PBV-NTH _PBV-OTHER !
            _PBV-ENTRY @ PBND-G.PLACE @ _PBV-OTHER @ PBND-G.PLACE @ =
            _PBV-ENTRY @ PBND-G.COMPONENT _PBV-STR
                _PBV-OTHER @ PBND-G.COMPONENT _PBV-STR STR-STR= AND IF
                0 UNLOOP UNLOOP EXIT
            THEN
        LOOP
    LOOP
    -1 ;

\ A role: a name by the place-name rule, for a binding that is there; the
\ documents role for a place, and for one place at most.
: _PBV-ROLE?  ( -- flag )
    _PBV-ENTRY @ PBND-O.NAME _PBV-STR PLACE-NAME-VALID? 0= IF 0 EXIT THEN
    _PBV-ENTRY @ PBND-O.TABLE @
    DUP PBND-PLACES <> OVER PBND-RESOURCES <> AND IF DROP 0 EXIT THEN
    _PBV-ENTRY @ PBND-O.INDEX @ DUP 0< SWAP ROT _PBV-COUNT < 0= OR IF 0 EXIT THEN
    _PBV-ENTRY @ PBND-O.NAME _PBV-STR PBND-ROLE-DOCUMENTS$ STR-STR= IF
        _PBV-ENTRY @ PBND-O.TABLE @ PBND-PLACES <> IF 0 EXIT THEN
        1 _PBV-DOCUMENTS +! _PBV-DOCUMENTS @ 1 > IF 0 EXIT THEN
    THEN
    -1 ;

\ Roles: each one a role, and no binding given the same role twice.
: _PBV-ROLES?  ( -- flag )
    0 _PBV-DOCUMENTS !
    PBND-ROLES _PBV-COUNT 0 ?DO
        PBND-ROLES I _PBV-AT!
        I PBND-ROLES _PBV-NTH _PBV-ENTRY !
        _PBV-ROLE? 0= IF 0 UNLOOP EXIT THEN
        I 0 ?DO
            I PBND-ROLES _PBV-NTH _PBV-OTHER !
            _PBV-ENTRY @ PBND-O.TABLE @ _PBV-OTHER @ PBND-O.TABLE @ =
            _PBV-ENTRY @ PBND-O.INDEX @ _PBV-OTHER @ PBND-O.INDEX @ = AND
            _PBV-ENTRY @ PBND-O.NAME _PBV-STR
                _PBV-OTHER @ PBND-O.NAME _PBV-STR STR-STR= AND IF
                0 UNLOOP UNLOOP EXIT
            THEN
        LOOP
    LOOP
    -1 ;

\ Whether RECORD's SIZE bytes are a binding record: its header and sizes,
\ every string, every place, resource, grant and role, and no name taken
\ twice.
: PBND-VALID?  ( record size -- flag )
    -1 -1 _PBV-AT!
    OVER 0= IF 2DROP 0 EXIT THEN
    DUP PBND-HEADER-SIZE < IF 2DROP 0 EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP 0 EXIT THEN
    OVER _PBV-RECORD !
    OVER _PBH-MAGIC + @ PBND-MAGIC <> IF 2DROP 0 EXIT THEN
    OVER _PBH-FORMAT + @ PBND-FORMAT <> IF 2DROP 0 EXIT THEN
    OVER PBND-SIZE@ OVER <> IF 2DROP 0 EXIT THEN
    NIP _PBV-SIZES? 0= IF 0 EXIT THEN
    _PBV-STRINGS-VALID? 0= IF 0 EXIT THEN
    _PBV-PLACES? 0= IF 0 EXIT THEN
    _PBV-RESOURCES? 0= IF 0 EXIT THEN
    _PBV-NAMES? 0= IF 0 EXIT THEN
    _PBV-GRANTS? 0= IF 0 EXIT THEN
    _PBV-ROLES? DUP IF -1 -1 _PBV-AT! THEN ;

\ =====================================================================
\  Building a record
\ =====================================================================

\ The builder: one growing table per record table, whose entries borrow
\ their strings, and the first refusal, which PBB-BUILD answers with.
_PBND-TABLES RTAB-SIZE * CONSTANT _PBB-STATUS
_PBB-STATUS 8 + CONSTANT PBB-SIZE

: _PBB-TABLE  ( table builder -- rtab ) SWAP RTAB-SIZE * + ;

: PBB-INIT  ( builder -- ) PBB-SIZE 0 FILL ;

: PBB-FREE  ( builder -- )
    _PBND-TABLES 0 DO I OVER _PBB-TABLE I _PBND-ENTRY-SIZE RTAB-FREE LOOP
    PBB-SIZE 0 FILL ;

\ How many entries the builder holds in TABLE.
: PBB-COUNT  ( table builder -- n ) _PBB-TABLE RTAB-COUNT@ ;

: _PBB-REFUSE  ( status builder -- status )
    _PBB-STATUS + DUP @ IF DROP ELSE OVER SWAP ! THEN ;

VARIABLE _PBBA-B
VARIABLE _PBBA-T

\ A new zeroed entry at the end of table _PBBA-T of builder _PBBA-B, or 0
\ when memory refused it.
: _PBB-APPEND  ( -- entry | 0 )
    _PBBA-T @ _PBBA-B @ _PBB-TABLE _PBBA-T @ _PBND-ENTRY-SIZE
        RTAB-RESERVE IF
        PBND-S-NOMEM _PBBA-B @ _PBB-REFUSE DROP 0 EXIT
    THEN
    _PBBA-T @ _PBBA-B @ _PBB-TABLE RTAB-COUNT@
    _PBBA-T @ _PBBA-B @ _PBB-TABLE _PBBA-T @ _PBND-ENTRY-SIZE RTAB-INSERT ;

: _PBB-STR!  ( a u field -- ) TUCK 8 + ! ! ;

\ Entry INDEX of table TABLE of builder BUILDER.
: _PBB-NTH  ( index table builder -- entry )
    OVER >R _PBB-TABLE R> _PBND-ENTRY-SIZE RTAB-NTH ;

\ Adds a binding named NAME, which a person reads as LABEL, to TABLE,
\ PBND-PLACES or PBND-RESOURCES; INDEX names it to PBB-PLACE!,
\ PBB-RESOURCE!, PBB-GRANT+ and PBB-ROLE+.  The builder borrows the
\ strings.
: PBB-BINDING+  ( name-a name-u label-a label-u table builder -- index status )
    _PBBA-B ! _PBBA-T !
    _PBBA-T @ DUP PBND-PLACES <> SWAP PBND-RESOURCES <> AND IF
        2DROP 2DROP -1 PBND-S-INVALID _PBBA-B @ _PBB-REFUSE EXIT
    THEN
    _PBB-APPEND ?DUP 0= IF 2DROP 2DROP -1 PBND-S-NOMEM EXIT THEN
    >R R@ PBND-E.LABEL _PBB-STR! R> PBND-E.NAME _PBB-STR!
    _PBBA-T @ _PBBA-B @ PBB-COUNT 1- PBND-S-OK ;

\ Says where bound place INDEX is: FOLDER, on the volume VOLUME names,
\ with ACCESS as its ceiling (PLACE-READ-ONLY or PLACE-WRITABLE) and
\ FLAGS (PBND-PLACE-F-*).  The builder borrows the strings.
: PBB-PLACE!  ( volume-a volume-u folder-a folder-u access flags index builder -- )
    PBND-PLACES SWAP _PBB-NTH >R
    R@ PBND-P.FLAGS ! R@ PBND-P.ACCESS !
    R@ PBND-P.FOLDER _PBB-STR! R> PBND-P.VOLUME _PBB-STR! ;

\ Says what resource INDEX is: the resource LOCATOR names, a valid
\ qualified locator as its owner realized it, of the owner the locator
\ names, which the component COMPONENT names runs.  The builder borrows
\ the component's string and the locator's owner and projection, so the
\ locator outlives the build.
: PBB-RESOURCE!  ( component-a component-u locator index builder -- )
    PBND-RESOURCES SWAP _PBB-NTH >R                    ( ca cu locator )
    DUP QLOC-OWNER$ R@ PBND-R.OWNER _PBB-STR!
    DUP QLOC.REF RREF.ID R@ _PBR-ID + RID-COPY
    DUP QLOC.MODE @ R@ _PBR-MODE + !
    DUP QLOC.DOMAIN-REVISION @ R@ _PBR-REVISION + !
    DUP QLOC.DIGEST-KIND @ R@ _PBR-DIGEST-KIND + !
    DUP QLOC.STATE-DIGEST R@ _PBR-DIGEST + SHA3-256-LEN MOVE
    QLOC-PROJECTION$ DUP IF R@ _PBR-PROJECTION + _PBB-STR! ELSE 2DROP THEN
    R> PBND-R.COMPONENT _PBB-STR! ;

\ Gives the component COMPONENT names ACCESS on bound place PLACE, one
\ that names its own readers and writers, or with PBND-DEFAULT on every
\ bound place that names none.  The builder borrows the string.
: PBB-GRANT+  ( place component-a component-u access builder -- status )
    _PBBA-B ! PBND-GRANTS _PBBA-T !
    _PBB-APPEND ?DUP 0= IF DROP 2DROP DROP PBND-S-NOMEM EXIT THEN
    >R R@ PBND-G.ACCESS ! R@ PBND-G.COMPONENT _PBB-STR! R> PBND-G.PLACE !
    PBND-S-OK ;

\ Gives binding INDEX of TABLE the role ROLE names; the builder borrows
\ the string.
: PBB-ROLE+  ( table index role-a role-u builder -- status )
    _PBBA-B ! PBND-ROLES _PBBA-T !
    _PBB-APPEND ?DUP 0= IF 2DROP 2DROP PBND-S-NOMEM EXIT THEN
    >R R@ PBND-O.NAME _PBB-STR! R@ PBND-O.INDEX ! R> PBND-O.TABLE !
    PBND-S-OK ;

VARIABLE _PBY-B
VARIABLE _PBY-RECORD
VARIABLE _PBY-SIZE
VARIABLE _PBY-STRINGS
VARIABLE _PBY-AT             \ where the next table entry goes
VARIABLE _PBY-TEXT           \ where the next string goes, as an offset
VARIABLE _PBY-TABLE

\ Builder _PBY-B's entry INDEX of table _PBY-TABLE.
: _PBY-NTH  ( index -- entry ) _PBY-TABLE @ _PBY-B @ _PBB-NTH ;

\ The bytes the strings of ENTRY, an entry of table _PBY-TABLE, take.
: _PBY-ENTRY-BYTES  ( entry -- u )
    0 _PBY-TABLE @ _PBND-STR-FIELDS
    BEGIN DUP @ DUP 0< 0= WHILE                ( entry u fields offset )
        3 PICK + 8 + @ ROT + SWAP 8 +
    REPEAT
    2DROP NIP ;

\ The bytes the builder's strings take.
: _PBY-STRING-BYTES  ( -- u )
    0
    _PBND-TABLES 0 DO
        I _PBY-TABLE !
        I _PBY-B @ PBB-COUNT 0 ?DO
            I _PBY-NTH _PBY-ENTRY-BYTES +
        LOOP
    LOOP ;

\ Copies the string FIELD borrows into the string area and makes FIELD
\ name it there; an empty one names offset 0.
: _PBY-STRING  ( field -- )
    DUP 8 + @ 0= IF 0 SWAP ! EXIT THEN
    DUP @ OVER 8 + @                         ( field a u )
    _PBY-STRINGS @ _PBY-TEXT @ + SWAP DUP >R MOVE
    _PBY-TEXT @ SWAP !
    R> _PBY-TEXT +! ;

\ Encodes the builder into an allocated record and checks it.  The
\ builder keeps its entries; free it with PBB-FREE.
: PBB-BUILD  ( builder -- record size status )
    DUP _PBY-B !
    _PBB-STATUS + @ ?DUP IF 0 0 ROT EXIT THEN
    PBND-HEADER-SIZE
    _PBND-TABLES 0 DO
        I _PBY-B @ PBB-COUNT I _PBND-ENTRY-SIZE * +
    LOOP
    _PBY-STRING-BYTES + DUP _PBY-SIZE !
    ALLOCATE IF DROP 0 0 PBND-S-NOMEM EXIT THEN
    DUP _PBY-RECORD !
    _PBY-SIZE @ 0 FILL
    PBND-MAGIC _PBY-RECORD @ _PBH-MAGIC + !
    PBND-FORMAT _PBY-RECORD @ _PBH-FORMAT + !
    _PBY-SIZE @ _PBY-RECORD @ _PBH-SIZE + !
    _PBY-STRING-BYTES _PBY-RECORD @ _PBH-STRINGS + !
    _PBY-RECORD @ _PBY-SIZE @ + _PBY-RECORD @ _PBH-STRINGS + @ -
        _PBY-STRINGS !
    0 _PBY-TEXT !
    _PBY-RECORD @ PBND-HEADER-SIZE + _PBY-AT !
    _PBND-TABLES 0 DO
        I _PBY-TABLE !
        I _PBY-B @ PBB-COUNT
            DUP _PBY-RECORD @ _PBH-COUNTS + I 8 * + !
        0 ?DO
            I _PBY-NTH _PBY-AT @ _PBY-TABLE @ _PBND-ENTRY-SIZE MOVE
            _PBY-TABLE @ _PBND-STR-FIELDS
            BEGIN DUP @ DUP 0< 0= WHILE
                _PBY-AT @ + _PBY-STRING 8 +
            REPEAT
            2DROP
            _PBY-TABLE @ _PBND-ENTRY-SIZE _PBY-AT +!
        LOOP
    LOOP
    _PBY-RECORD @ _PBY-SIZE @ PBND-VALID? 0= IF
        _PBY-RECORD @ FREE 0 0 PBND-S-INVALID EXIT
    THEN
    _PBY-RECORD @ _PBY-SIZE @ PBND-S-OK ;
