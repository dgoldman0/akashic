\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  registry.f - Runtime type and live-instance registry
\ =====================================================================
\  The registry keeps its component types and its live instances in two
\  tables that double as they fill, 8 entries at least, so only memory
\  bounds them; a type or an instance memory cannot hold room for is
\  refused with CREG-E-NOMEM, leaving the registry as it was.  The
\  instance table goes back to memory when its last instance leaves.
\  CREG-TYPE-ROOM and CREG-INST-ROOM take room ahead for a caller that
\  must add several entries or none.
\ =====================================================================

PROVIDED akashic-runtime-registry

REQUIRE instance.f
REQUIRE ../interop/capability.f
REQUIRE ../utils/string.f

1 CONSTANT CREG-E-NOMEM
2 CONSTANT CREG-E-FULL         \ a caller's own bound is reached
3 CONSTANT CREG-E-DUPLICATE
4 CONSTANT CREG-E-NOT-FOUND

\ Each table is its address, or 0, then its room in entries.
  0 CONSTANT _CR-TYPE-N
  8 CONSTANT _CR-INST-N
 16 CONSTANT _CR-TYPES
 24 CONSTANT _CR-TYPE-CAP
 32 CONSTANT _CR-INSTANCES
 40 CONSTANT _CR-INST-CAP
 48 CONSTANT CREG-SIZE

: CREG.TYPE-N     ( reg -- a ) _CR-TYPE-N + ;
: CREG.INST-N     ( reg -- a ) _CR-INST-N + ;
: CREG.TYPE-CAP   ( reg -- a ) _CR-TYPE-CAP + ;
: CREG.INST-CAP   ( reg -- a ) _CR-INST-CAP + ;
: CREG.TYPES      ( reg -- table ) _CR-TYPES + @ ;
: CREG.INSTANCES  ( reg -- table ) _CR-INSTANCES + @ ;

: CREG-NEW  ( -- reg ior )
    CREG-SIZE ALLOCATE
    DUP IF EXIT THEN
    DROP DUP CREG-SIZE 0 FILL 0 ;

: CREG-FREE  ( reg -- )
    ?DUP IF
        DUP CREG.TYPES ?DUP IF FREE THEN
        DUP CREG.INSTANCES ?DUP IF FREE THEN
        FREE
    THEN ;

\ Whether REG is a registry its words can read: its counts within its
\ tables' room, and each table present when it has room.
: CREG-VALID?  ( reg -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP CREG.TYPE-N @ DUP 0< SWAP 2 PICK CREG.TYPE-CAP @ > OR IF DROP 0 EXIT THEN
    DUP CREG.INST-N @ DUP 0< SWAP 2 PICK CREG.INST-CAP @ > OR IF DROP 0 EXIT THEN
    DUP CREG.TYPE-CAP @ IF DUP CREG.TYPES 0= IF DROP 0 EXIT THEN THEN
    DUP CREG.INST-CAP @ IF DUP CREG.INSTANCES 0= IF DROP 0 EXIT THEN THEN
    DROP -1 ;

VARIABLE _CRG-CELL
VARIABLE _CRG-NEW

\ Room for NEED more entries in the table at CELL, which holds COUNT: the
\ table doubles, 8 entries at least, keeping its entries.  0, or
\ CREG-E-NOMEM, which leaves it as it was.
: _CREG-ROOM  ( need count cell -- ior )
    _CRG-CELL ! +
    DUP _CRG-CELL @ CELL+ @ > 0= IF DROP 0 EXIT THEN
    _CRG-CELL @ CELL+ @ 2* MAX 8 MAX
    DUP 8 * ALLOCATE IF 2DROP CREG-E-NOMEM EXIT THEN _CRG-NEW !
    _CRG-NEW @ OVER 8 * 0 FILL
    _CRG-CELL @ @ ?DUP IF
        DUP _CRG-NEW @ _CRG-CELL @ CELL+ @ 8 * CMOVE FREE
    THEN
    _CRG-NEW @ _CRG-CELL @ !  _CRG-CELL @ CELL+ !  0 ;

\ Room ahead for N more types, or instances.
: CREG-TYPE-ROOM  ( n reg -- ior ) DUP CREG.TYPE-N @ SWAP _CR-TYPES + _CREG-ROOM ;
: CREG-INST-ROOM  ( n reg -- ior ) DUP CREG.INST-N @ SWAP _CR-INSTANCES + _CREG-ROOM ;

: CREG-TYPE-NTH  ( index reg -- desc | 0 )
    >R DUP 0< OVER R@ CREG.TYPE-N @ >= OR IF DROP R> DROP 0 EXIT THEN
    8 * R> CREG.TYPES + @ ;

: CREG-INST-NTH  ( index reg -- inst | 0 )
    >R DUP 0< OVER R@ CREG.INST-N @ >= OR IF DROP R> DROP 0 EXIT THEN
    8 * R> CREG.INSTANCES + @ ;

VARIABLE _CRT-A
VARIABLE _CRT-U
VARIABLE _CRT-R

: CREG-TYPE-FIND  ( id-a id-u reg -- desc | 0 )
    _CRT-R ! _CRT-U ! _CRT-A !
    _CRT-R @ CREG.TYPE-N @ 0 ?DO
        I _CRT-R @ CREG-TYPE-NTH DUP
        DUP COMP.ID-A @ SWAP COMP.ID-U @
        _CRT-A @ _CRT-U @ STR-STR= IF UNLOOP EXIT THEN
        DROP
    LOOP
    0 ;

: CREG-TYPE+  ( desc reg -- ior )
    >R
    DUP COMP-CAPS-VALID? 0= IF DROP R> DROP CREG-E-NOT-FOUND EXIT THEN
    DUP COMP.ID-A @ OVER COMP.ID-U @ R@ CREG-TYPE-FIND IF
        DROP R> DROP CREG-E-DUPLICATE EXIT
    THEN
    1 R@ CREG-TYPE-ROOM ?DUP IF NIP R> DROP EXIT THEN
    R@ CREG.TYPE-N @ 8 * R@ CREG.TYPES + !
    1 R> CREG.TYPE-N +!
    0 ;

VARIABLE _CRIA-INST
VARIABLE _CRIA-R

: CREG-INST+  ( inst reg -- ior )
    _CRIA-R ! _CRIA-INST !
    _CRIA-INST @ 0= IF CREG-E-NOT-FOUND EXIT THEN
    _CRIA-R @ CREG.INST-N @ 0 ?DO
        I _CRIA-R @ CREG-INST-NTH _CRIA-INST @ = IF
            CREG-E-DUPLICATE UNLOOP EXIT
        THEN
    LOOP
    1 _CRIA-R @ CREG-INST-ROOM ?DUP IF EXIT THEN
    _CRIA-INST @
    _CRIA-R @ CREG.INST-N @ 8 * _CRIA-R @ CREG.INSTANCES + !
    1 _CRIA-R @ CREG.INST-N +!
    0 ;

VARIABLE _CRI-ID
VARIABLE _CRI-GEN
VARIABLE _CRI-R

: CREG-INST-FIND  ( id generation reg -- inst | 0 )
    _CRI-R ! _CRI-GEN ! _CRI-ID !
    _CRI-R @ CREG.INST-N @ 0 ?DO
        I _CRI-R @ CREG-INST-NTH
        DUP CINST.ID @ _CRI-ID @ =
        OVER CINST.GENERATION @ _CRI-GEN @ = AND IF
            UNLOOP EXIT
        THEN
        DROP
    LOOP
    0 ;

VARIABLE _CRR-INST
VARIABLE _CRR-R
VARIABLE _CRR-I

\ An empty registry holds no instance table.
: _CREG-INSTANCES-FREE  ( reg -- )
    DUP CREG.INSTANCES ?DUP IF FREE THEN
    0 OVER _CR-INSTANCES + !  0 SWAP CREG.INST-CAP ! ;

: CREG-INST-  ( inst reg -- ior )
    _CRR-R ! _CRR-INST !
    _CRR-R @ CREG.INST-N @ 0 ?DO
        I _CRR-R @ CREG-INST-NTH _CRR-INST @ = IF
            I _CRR-I !
            BEGIN _CRR-I @ _CRR-R @ CREG.INST-N @ 1- < WHILE
                _CRR-I @ 1+ _CRR-R @ CREG-INST-NTH
                _CRR-I @ 8 * _CRR-R @ CREG.INSTANCES + !
                1 _CRR-I +!
            REPEAT
            -1 _CRR-R @ CREG.INST-N +!
            0 _CRR-R @ CREG.INST-N @ 8 * _CRR-R @ CREG.INSTANCES + !
            _CRR-R @ CREG.INST-N @ 0= IF _CRR-R @ _CREG-INSTANCES-FREE THEN
            0 UNLOOP EXIT
        THEN
    LOOP
    CREG-E-NOT-FOUND ;

VARIABLE _CRD-DESC
VARIABLE _CRD-R

: CREG-INST-BY-DESC  ( desc reg -- inst | 0 )
    _CRD-R ! _CRD-DESC !
    _CRD-R @ CREG.INST-N @ 0 ?DO
        I _CRD-R @ CREG-INST-NTH DUP CINST-DESC _CRD-DESC @ = IF
            UNLOOP EXIT
        THEN
        DROP
    LOOP
    0 ;

: CREG-TYPE-ENSURE  ( desc reg -- ior )
    2DUP CREG-TYPE+ DUP CREG-E-DUPLICATE = IF
        DROP 2DROP 0
    ELSE
        >R 2DROP R>
    THEN ;
