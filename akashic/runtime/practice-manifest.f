\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  practice-manifest.f - What a Practice runs and opens
\ =====================================================================
\  A Practice's manifest names the components it runs: the residents
\  Desk opens before any lens, in the order the manifest lists them, each
\  with the shell roles it may take (runtime/resident.f), and the lenses
\  it opens or offers.  A component runs a resident only when the
\  manifest names it; a component whose package holds none is passed
\  over.  The head pins the record's exact bytes by their SHA3-256
\  digest (PHEAD.MANIFEST-ROOT), so one head names one manifest;
\  runtime/vfs-practice-manifest.f keeps it.
\
\  The record is pointer-free: a header of cells, two tables of
\  fixed-size entries, residents then lenses, and a string area that
\  entries name by offset and length.  A resident entry holds its
\  component and its roles, of which only one resident may hold the
\  quick prompt.  A lens entry holds its component, how the Practice uses
\  it, opened when Desk starts (PMAN-LENS-F-ENTRY), offered in the
\  launcher (PMAN-LENS-F-OFFER) or both, and optionally the name of a
\  binding of the Practice (runtime/practice-binding.f) the lens opens on,
\  which Desk sends it however it opens.  No component appears twice in a
\  table.
\
\  A builder (PMB) collects a description, borrowing its strings, and
\  PMB-BUILD encodes it into one allocated record and checks it.
\  PMAN-VALID? checks a record's bytes whole.  Accessors read a valid
\  record in place.  Both tables grow with what they hold.
\ =====================================================================

PROVIDED akashic-runtime-pman

REQUIRE resident.f
REQUIRE ../utils/fs/place-name.f
REQUIRE ../utils/record-table.f
REQUIRE ../utils/memory-span.f
REQUIRE ../utils/string.f
REQUIRE ../text/utf8.f
REQUIRE ../math/sha3.f

0 CONSTANT PMAN-S-OK
1 CONSTANT PMAN-S-INVALID
2 CONSTANT PMAN-S-NOMEM

0x31304E414D504B41 CONSTANT PMAN-MAGIC      \ "AKPMAN01"
2 CONSTANT PMAN-FORMAT

\ How a Practice uses a lens.
1 CONSTANT PMAN-LENS-F-ENTRY
2 CONSTANT PMAN-LENS-F-OFFER
3 CONSTANT _PMAN-LENS-F-KNOWN

\ The tables, in the order the record holds them.
0 CONSTANT PMAN-RESIDENTS
1 CONSTANT PMAN-LENSES
2 CONSTANT _PMAN-TABLES

\ Header: magic, format, the record's size in bytes, each table's count
\ and the string area's size.
 0 CONSTANT _PMH-MAGIC
 8 CONSTANT _PMH-FORMAT
16 CONSTANT _PMH-SIZE
24 CONSTANT _PMH-COUNTS
_PMH-COUNTS _PMAN-TABLES 8 * + CONSTANT _PMH-STRINGS
_PMH-STRINGS 8 + CONSTANT PMAN-HEADER-SIZE

\ A string is two cells: its offset into the string area and its length;
\ no string is offset 0 and length 0.  In a builder's entries the same
\ two cells hold its address and length.  Both entries are a component, a
\ cell, a resident's roles or a lens's flags, and a binding's name, which
\ an entry lens may give and no other entry does.
 0 CONSTANT _PME-COMPONENT
16 CONSTANT _PME-CELL
24 CONSTANT _PME-BINDING
40 CONSTANT _PME-SIZE

: PMAN-SIZE@  ( record -- u ) _PMH-SIZE + @ ;
: PMAN-COUNT  ( table record -- n ) _PMH-COUNTS + SWAP 8 * + @ ;

\ Where TABLE's entries start.
: PMAN-TABLE  ( table record -- address )
    PMAN-HEADER-SIZE + SWAP PMAN-LENSES = IF
        PMAN-RESIDENTS OVER PMAN-HEADER-SIZE - PMAN-COUNT _PME-SIZE * +
    THEN ;

\ Entry INDEX of TABLE.
: PMAN-ENTRY  ( index table record -- entry )
    PMAN-TABLE SWAP _PME-SIZE * + ;

: PMAN-STRINGS  ( record -- address )
    DUP PMAN-SIZE@ OVER + SWAP _PMH-STRINGS + @ - ;

\ The string FIELD names, in RECORD's string area.
: PMAN-STR  ( field record -- a u )
    PMAN-STRINGS OVER @ + SWAP 8 + @ ;

\ A resident's component and roles; a lens's component and flags.
: PMAN-E.COMPONENT  ( entry -- field ) _PME-COMPONENT + ;
: PMAN-E.ROLES      ( resident -- a ) _PME-CELL + ;
: PMAN-E.FLAGS      ( lens -- a ) _PME-CELL + ;
: PMAN-E.BINDING    ( lens -- field ) _PME-BINDING + ;

\ The component of entry INDEX of TABLE.
: PMAN-COMPONENT$  ( index table record -- a u )
    DUP >R PMAN-ENTRY PMAN-E.COMPONENT R> PMAN-STR ;

\ The name of the binding lens INDEX opens on, or 0 0 for none.
: PMAN-LENS-BINDING$  ( index record -- a u )
    DUP >R PMAN-LENSES SWAP PMAN-ENTRY PMAN-E.BINDING
    DUP 8 + @ 0= IF R> 2DROP 0 0 EXIT THEN
    R> PMAN-STR ;

\ The SHA3-256 digest of RECORD's bytes, which a head pins, at DST.
: PMAN-DIGEST  ( record dst -- )
    >R SHA3-256-BEGIN DUP PMAN-SIZE@ SHA3-256-ADD R> SHA3-256-END ;

: PMAN-FREE  ( record -- ) ?DUP IF FREE THEN ;

\ =====================================================================
\  Checking a record
\ =====================================================================

VARIABLE _PMV-RECORD
VARIABLE _PMV-STRINGS-U
VARIABLE _PMV-TOTAL
VARIABLE _PMV-ENTRY
VARIABLE _PMV-PROMPTS
VARIABLE _PMV-AT-TABLE
VARIABLE _PMV-AT-INDEX

\ Where the last PMAN-VALID? that answered false found the record wrong:
\ the table and the index of the entry it refused, or -1 -1 for the
\ header and the sizes.  A builder's caller names the part of its
\ description that entry came from.
: PMAN-REFUSED  ( -- table index ) _PMV-AT-TABLE @ _PMV-AT-INDEX @ ;
: _PMV-AT!  ( table index -- ) _PMV-AT-INDEX ! _PMV-AT-TABLE ! ;

: _PMV-COUNT  ( table -- n ) _PMV-RECORD @ PMAN-COUNT ;
: _PMV-NTH  ( index table -- entry ) _PMV-RECORD @ PMAN-ENTRY ;
: _PMV-STR  ( field -- a u ) _PMV-RECORD @ PMAN-STR ;

\ Whether FIELD names a string that lies in the string area, holds at
\ least one byte and is UTF-8 text.
: _PMV-STR-VALID?  ( field -- flag )
    DUP @ OVER 8 + @                         ( field offset length )
    OVER 0< OVER 1 < OR IF DROP 2DROP 0 EXIT THEN
    _PMV-STRINGS-U @ SWAP - > IF DROP 0 EXIT THEN
    _PMV-STR UTF8-VALID? ;

\ The sizes add up: the header, each table at its count, and the string
\ area fill the record exactly, with no count that could wrap.
: _PMV-SIZES?  ( size -- flag )
    PMAN-HEADER-SIZE _PMV-TOTAL !
    _PMAN-TABLES 0 DO
        I _PMV-COUNT DUP 0< IF DROP DROP 0 UNLOOP EXIT THEN
        OVER _PME-SIZE / OVER < IF DROP DROP 0 UNLOOP EXIT THEN
        _PME-SIZE * _PMV-TOTAL +!
        DUP _PMV-TOTAL @ < IF DROP 0 UNLOOP EXIT THEN
    LOOP
    _PMV-RECORD @ _PMH-STRINGS + @ DUP 0< IF 2DROP 0 EXIT THEN
    2DUP < IF 2DROP 0 EXIT THEN
    DUP _PMV-STRINGS-U !
    _PMV-TOTAL +!
    _PMV-TOTAL @ = ;

\ Whether the binding field of _PMV-ENTRY, of TABLE, is right: none, or
\ for a lens a name by the place-name rule.
: _PMV-BINDING?  ( table -- flag )
    _PMV-ENTRY @ PMAN-E.BINDING DUP @ 0= OVER 8 + @ 0= AND IF 2DROP -1 EXIT THEN
    SWAP PMAN-LENSES <> IF DROP 0 EXIT THEN
    DUP _PMV-STR-VALID? 0= IF DROP 0 EXIT THEN
    _PMV-STR PLACE-NAME-VALID? ;

\ Each entry of TABLE names a valid component no earlier entry names,
\ and holds a cell within KNOWN; a lens's cell is not zero, and only a
\ lens names a binding.
: _PMV-TABLE?  ( known table -- flag )
    DUP _PMV-COUNT 0 ?DO
        DUP I _PMV-AT!
        I OVER _PMV-NTH _PMV-ENTRY !
        _PMV-ENTRY @ PMAN-E.COMPONENT _PMV-STR-VALID? 0= IF
            2DROP 0 UNLOOP EXIT
        THEN
        DUP _PMV-BINDING? 0= IF
            2DROP 0 UNLOOP EXIT
        THEN
        _PMV-ENTRY @ _PME-CELL + @ 2 PICK INVERT AND IF
            2DROP 0 UNLOOP EXIT
        THEN
        DUP PMAN-LENSES = _PMV-ENTRY @ _PME-CELL + @ 0= AND IF
            2DROP 0 UNLOOP EXIT
        THEN
        I 0 ?DO
            I OVER _PMV-NTH PMAN-E.COMPONENT _PMV-STR
            _PMV-ENTRY @ PMAN-E.COMPONENT _PMV-STR STR-STR= IF
                2DROP 0 UNLOOP UNLOOP EXIT
            THEN
        LOOP
    LOOP
    2DROP -1 ;

\ At most one resident takes the quick prompt.
: _PMV-PROMPT?  ( -- flag )
    0 _PMV-PROMPTS !
    PMAN-RESIDENTS _PMV-COUNT 0 ?DO
        I PMAN-RESIDENTS _PMV-NTH PMAN-E.ROLES @ RES-ROLE-PROMPT AND IF
            1 _PMV-PROMPTS +!
            _PMV-PROMPTS @ 1 > IF
                PMAN-RESIDENTS I _PMV-AT! 0 UNLOOP EXIT
            THEN
        THEN
    LOOP
    -1 ;

\ Whether RECORD's SIZE bytes are a manifest record.
: PMAN-VALID?  ( record size -- flag )
    -1 -1 _PMV-AT!
    OVER 0= IF 2DROP 0 EXIT THEN
    DUP PMAN-HEADER-SIZE < IF 2DROP 0 EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP 0 EXIT THEN
    OVER _PMV-RECORD !
    OVER _PMH-MAGIC + @ PMAN-MAGIC <> IF 2DROP 0 EXIT THEN
    OVER _PMH-FORMAT + @ PMAN-FORMAT <> IF 2DROP 0 EXIT THEN
    OVER PMAN-SIZE@ OVER <> IF 2DROP 0 EXIT THEN
    NIP _PMV-SIZES? 0= IF 0 EXIT THEN
    RES-ROLES-KNOWN PMAN-RESIDENTS _PMV-TABLE? 0= IF 0 EXIT THEN
    _PMAN-LENS-F-KNOWN PMAN-LENSES _PMV-TABLE? 0= IF 0 EXIT THEN
    _PMV-PROMPT? DUP IF -1 -1 _PMV-AT! THEN ;

VARIABLE _PMF-TABLE

\ The cell of the entry of TABLE that names the component COMPONENT
\ names, and whether TABLE names it at all.
: _PMAN-FIND  ( component-a component-u table record -- cell flag )
    SWAP _PMF-TABLE !
    _PMF-TABLE @ OVER PMAN-COUNT 0 ?DO
        I _PMF-TABLE @ 2 PICK PMAN-COMPONENT$ 4 PICK 4 PICK STR-STR= IF
            I _PMF-TABLE @ ROT PMAN-ENTRY _PME-CELL + @
            NIP NIP -1 UNLOOP EXIT
        THEN
    LOOP
    DROP 2DROP 0 0 ;

\ The roles the manifest gives the component COMPONENT names as a
\ resident, and whether it names it at all.
: PMAN-RESIDENT?  ( component-a component-u record -- roles flag )
    PMAN-RESIDENTS SWAP _PMAN-FIND ;

\ How the manifest uses the component COMPONENT names as a lens
\ (PMAN-LENS-F-*), and whether it names it at all.
: PMAN-LENS?  ( component-a component-u record -- flags flag )
    PMAN-LENSES SWAP _PMAN-FIND ;

\ The index of the lens entry of the component COMPONENT names, or -1.
: PMAN-LENS-INDEX  ( component-a component-u record -- index | -1 )
    PMAN-LENSES OVER PMAN-COUNT 0 ?DO
        I PMAN-LENSES 2 PICK PMAN-COMPONENT$ 4 PICK 4 PICK STR-STR= IF
            DROP 2DROP I UNLOOP EXIT
        THEN
    LOOP
    DROP 2DROP -1 ;

\ =====================================================================
\  Building a record
\ =====================================================================

\ The builder: one growing table per record table, whose entries borrow
\ their strings, and the first refusal, which PMB-BUILD answers with.
_PMAN-TABLES RTAB-SIZE * CONSTANT _PMB-STATUS
_PMB-STATUS 8 + CONSTANT PMB-SIZE

: _PMB-TABLE  ( table builder -- rtab ) SWAP RTAB-SIZE * + ;

: PMB-INIT  ( builder -- ) PMB-SIZE 0 FILL ;

: PMB-FREE  ( builder -- )
    _PMAN-TABLES 0 DO I OVER _PMB-TABLE _PME-SIZE RTAB-FREE LOOP
    PMB-SIZE 0 FILL ;

: _PMB-REFUSE  ( status builder -- status )
    _PMB-STATUS + DUP @ IF DROP ELSE OVER SWAP ! THEN ;

VARIABLE _PMB-BA
VARIABLE _PMB-BU

\ Appends an entry of COMPONENT, CELL and the binding _PMB-BA _PMB-BU
\ names to TABLE.
: _PMB-ADD  ( component-a component-u cell table builder -- status )
    2DUP _PMB-TABLE _PME-SIZE RTAB-RESERVE IF
        NIP PMAN-S-NOMEM SWAP _PMB-REFUSE >R 2DROP DROP R> EXIT
    THEN
    _PMB-TABLE DUP RTAB-COUNT@ SWAP _PME-SIZE RTAB-INSERT >R
    R@ _PME-CELL + !
    R@ PMAN-E.COMPONENT 8 + !
    R@ PMAN-E.COMPONENT !
    _PMB-BA @ R@ PMAN-E.BINDING ! _PMB-BU @ R> PMAN-E.BINDING 8 + !
    PMAN-S-OK ;

\ Names the component COMPONENT names as a resident, after those already
\ named, with ROLES (RES-ROLE-*); the builder borrows the string.
: PMB-RESIDENT+  ( component-a component-u roles builder -- status )
    0 _PMB-BA ! 0 _PMB-BU ! PMAN-RESIDENTS SWAP _PMB-ADD ;

\ Names the component COMPONENT names as a lens used as FLAGS says
\ (PMAN-LENS-F-*), which opens on the binding BINDING names, or on none
\ for 0 0; the builder borrows the strings.
: PMB-LENS+  ( component-a component-u flags binding-a binding-u builder -- status )
    >R _PMB-BU ! _PMB-BA ! PMAN-LENSES R> _PMB-ADD ;

VARIABLE _PME-B
VARIABLE _PME-RECORD
VARIABLE _PME-SIZE-U
VARIABLE _PME-STRINGS
VARIABLE _PME-AT             \ where the next table entry goes
VARIABLE _PME-TEXT           \ where the next string goes, as an offset

\ The bytes the builder's strings take.
: _PME-STRING-BYTES  ( -- u )
    0
    _PMAN-TABLES 0 DO
        I _PME-B @ _PMB-TABLE RTAB-COUNT@ 0 ?DO
            I J _PME-B @ _PMB-TABLE _PME-SIZE RTAB-NTH
            DUP PMAN-E.COMPONENT 8 + @ SWAP PMAN-E.BINDING 8 + @ + +
        LOOP
    LOOP ;

\ Copies the string FIELD borrows into the string area and makes FIELD
\ name it there; no string stays offset 0 and length 0.
: _PME-STRING  ( field -- )
    DUP 8 + @ 0= IF 0 SWAP ! EXIT THEN
    DUP @ OVER 8 + @                         ( field a u )
    _PME-STRINGS @ _PME-TEXT @ + SWAP DUP >R MOVE
    _PME-TEXT @ SWAP !
    R> _PME-TEXT +! ;

\ Encodes the builder into an allocated record and checks it.  The
\ builder keeps its entries; free it with PMB-FREE.
: PMB-BUILD  ( builder -- record size status )
    DUP _PME-B !
    _PMB-STATUS + @ ?DUP IF 0 0 ROT EXIT THEN
    PMAN-HEADER-SIZE
    _PMAN-TABLES 0 DO
        I _PME-B @ _PMB-TABLE RTAB-COUNT@ _PME-SIZE * +
    LOOP
    _PME-STRING-BYTES + DUP _PME-SIZE-U !
    ALLOCATE IF DROP 0 0 PMAN-S-NOMEM EXIT THEN
    DUP _PME-RECORD !
    _PME-SIZE-U @ 0 FILL
    PMAN-MAGIC _PME-RECORD @ _PMH-MAGIC + !
    PMAN-FORMAT _PME-RECORD @ _PMH-FORMAT + !
    _PME-SIZE-U @ _PME-RECORD @ _PMH-SIZE + !
    _PME-STRING-BYTES _PME-RECORD @ _PMH-STRINGS + !
    _PME-RECORD @ _PME-SIZE-U @ + _PME-RECORD @ _PMH-STRINGS + @ -
        _PME-STRINGS !
    0 _PME-TEXT !
    _PME-RECORD @ PMAN-HEADER-SIZE + _PME-AT !
    _PMAN-TABLES 0 DO
        I _PME-B @ _PMB-TABLE RTAB-COUNT@
            DUP _PME-RECORD @ _PMH-COUNTS + I 8 * + !
        0 ?DO
            I J _PME-B @ _PMB-TABLE _PME-SIZE RTAB-NTH
                _PME-AT @ _PME-SIZE MOVE
            _PME-AT @ PMAN-E.COMPONENT _PME-STRING
            _PME-AT @ PMAN-E.BINDING _PME-STRING
            _PME-SIZE _PME-AT +!
        LOOP
    LOOP
    _PME-RECORD @ _PME-SIZE-U @ PMAN-VALID? 0= IF
        _PME-RECORD @ FREE 0 0 PMAN-S-INVALID EXIT
    THEN
    _PME-RECORD @ _PME-SIZE-U @ PMAN-S-OK ;
