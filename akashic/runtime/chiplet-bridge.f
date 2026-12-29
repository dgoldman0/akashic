\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  chiplet-bridge.f - Leviathan runtime bridge to MegaPad chiplet.f
\ =====================================================================
\
\  Neutral Akashic runtime interface over MegaPad's optional root
\  chiplet.f system module.  This module never REQUIREs or copies
\  MegaPad source; instead, CHIPLET-BIND! dynamically probes the live
\  Forth dictionary via FIND for chiplet.f's public ABI words.
\
\  When chiplet.f is absent (or a subset of services is unavailable),
\  every capability query returns FALSE, task and managed-data wrappers
\  degrade cleanly to CHIPLET-E-ABSENT, and tile scorers continue to
\  register and execute locally with identical group framing and
\  owner-scoped lifecycle tracking.
\
\  Prefix: CHIPLET- (public), _CB- / _CBSE- (internal)

PROVIDED akashic-chiplet-bridge

REQUIRE ../utils/memory-span.f

\ =====================================================================
\  Status codes and scorer format constants
\ =====================================================================

0     CONSTANT CHIPLET-OK
-1201 CONSTANT CHIPLET-E-ABSENT
-1202 CONSTANT CHIPLET-E-FULL
-1203 CONSTANT CHIPLET-E-INVALID
-1204 CONSTANT CHIPLET-E-OWNER
-1205 CONSTANT CHIPLET-E-NOT-FOUND
-1206 CONSTANT CHIPLET-E-FAILED

\ Scorer format encoding (low 2 bits of flags, matching chiplet.f):
\   0 -> 8-bit features, 64 INT32 scores per 256-byte image
\   1 -> 16-bit integer features, 32 INT64 scores per 256-byte image
\   2 -> FP16/BF16 features, 32 binary32 scores per 256-byte image
\   3 -> FP32 features, 16 binary64 scores per 256-byte image
0 CONSTANT CHIPLET-FMT-I8
1 CONSTANT CHIPLET-FMT-I16
2 CONSTANT CHIPLET-FMT-F16
3 CONSTANT CHIPLET-FMT-F32

\ Bit 2: candidates are 8-byte table indices instead of feature rows.
4 CONSTANT CHIPLET-SCORER-F-INDEXED

\ =====================================================================
\  Named callback effects for Uroko / language-checker verification
\ =====================================================================

( kind: chiplet-scorer-xt xt( in-addr count param out-addr -- status ) )

\ =====================================================================
\  Dynamic ABI probe slots (resolved by CHIPLET-BIND!)
\ =====================================================================

VARIABLE _CB-XT-CHIP-PORTS      ( holds: xt( -- n ) )
VARIABLE _CB-XT-CHIP-PRESENT    ( holds: xt( port -- flag ) )
VARIABLE _CB-XT-OBJ-READY       ( holds: xt( -- flag ) )
VARIABLE _CB-XT-OBJ-ENGINE      ( holds: xt( -- engine cause ) )
VARIABLE _CB-XT-OBJ-HANDLE      ( holds: xt( t id gen -- h ior ) )
VARIABLE _CB-XT-OBJ-GET         ( holds: xt( h -- r ior ) )
VARIABLE _CB-XT-OBJ-SET         ( holds: xt( r h -- ior ) )
VARIABLE _CB-XT-OBJ-DROP        ( holds: xt( h -- ior ) )
VARIABLE _CB-XT-OBJ-OWNER-REL   ( holds: xt( id gen -- ior ) )
VARIABLE _CB-XT-OBJ-OWNER-MARK  ( holds: xt( id gen -- mark ) )
VARIABLE _CB-XT-OBJ-OWNER-RELTO ( holds: xt( mark id gen -- ior ) )
VARIABLE _CB-XT-OBJ-OPEN        ( holds: xt( -- ior ) )
VARIABLE _CB-XT-OBJ-CLOSE       ( holds: xt( -- ) )
VARIABLE _CB-XT-OBJ-POLL        ( holds: xt( -- flag ) )
VARIABLE _CB-XT-OBJ-COLLECT     ( holds: xt( how -- ior ) )
VARIABLE _CB-XT-LTASK-READY     ( holds: xt( -- flag ) )
VARIABLE _CB-XT-LTASK-EVAL      ( holds: xt( src len arg n-args -- res ior ) )
VARIABLE _CB-XT-LTASK-SUBMIT    ( holds: xt( src len arg n-args -- tag ior ) )
VARIABLE _CB-XT-LTASK-POLL      ( holds: xt( tag -- res status done? ) )
VARIABLE _CB-XT-LTASK-AWAIT     ( holds: xt( tag -- res status ) )
VARIABLE _CB-XT-LTASK-CANCEL    ( holds: xt( tag -- ior ) )
VARIABLE _CB-XT-TILE-REG        ( holds: xt( xt: chiplet-scorer-xt param flags -- kid ior ) )
VARIABLE _CB-XT-TILE-UNREG      ( holds: xt( kid -- ) )
VARIABLE _CB-XT-TILE-RUN        ( holds: xt( in-addr count out-addr kid -- images status ) )
VARIABLE _CB-XT-TILE-READY      ( holds: xt( -- flag ) )
VARIABLE _CB-XT-TILE-POLL       ( holds: xt( -- ) )
VARIABLE _CB-XT-LSBOX-READY     ( holds: xt( -- flag ) )
VARIABLE _CB-XT-LSBOX-SUBMIT    ( holds: xt( req-addr req-len out-cap -- tag ior ) )
VARIABLE _CB-XT-LSBOX-POLL      ( holds: xt( tag dst-addr dst-cap -- out-len class detail status done? ) )
VARIABLE _CB-XT-LSBOX-AWAIT     ( holds: xt( tag dst-addr dst-cap -- out-len class detail status ) )
VARIABLE _CB-XT-LSBOX-CANCEL    ( holds: xt( tag -- ior ) )
VARIABLE _CB-XT-LSBOX-RUN       ( holds: xt( req-addr req-len dst-addr dst-cap -- out-len class detail ior ) )

\ Counted-string scratch buffer used exclusively by _CB-FIND-XT.
CREATE _CB-NAMEBUF 64 ALLOT

: _CB-FIND-XT  ( addr len -- xt|0 )
    DUP 0= OVER 63 U> OR IF 2DROP 0 EXIT THEN
    DUP _CB-NAMEBUF C!
    _CB-NAMEBUF 1+ SWAP MOVE
    _CB-NAMEBUF FIND
    IF EXIT THEN
    DROP 0 ;

: CHIPLET-BIND!  ( -- )
    S" CHIP-PORTS"           _CB-FIND-XT _CB-XT-CHIP-PORTS      !
    S" CHIP-PRESENT?"        _CB-FIND-XT _CB-XT-CHIP-PRESENT    !
    S" OBJ-READY?"           _CB-FIND-XT _CB-XT-OBJ-READY       !
    S" OBJ-ENGINE"           _CB-FIND-XT _CB-XT-OBJ-ENGINE      !
    S" OBJ-HANDLE"           _CB-FIND-XT _CB-XT-OBJ-HANDLE      !
    S" OBJ-GET"              _CB-FIND-XT _CB-XT-OBJ-GET         !
    S" OBJ-SET"              _CB-FIND-XT _CB-XT-OBJ-SET         !
    S" OBJ-DROP"             _CB-FIND-XT _CB-XT-OBJ-DROP        !
    S" OBJ-OWNER-RELEASE"    _CB-FIND-XT _CB-XT-OBJ-OWNER-REL   !
    S" OBJ-OWNER-MARK"       _CB-FIND-XT _CB-XT-OBJ-OWNER-MARK  !
    S" OBJ-OWNER-RELEASE-TO" _CB-FIND-XT _CB-XT-OBJ-OWNER-RELTO !
    S" OBJ-OPEN"             _CB-FIND-XT _CB-XT-OBJ-OPEN        !
    S" OBJ-CLOSE"            _CB-FIND-XT _CB-XT-OBJ-CLOSE       !
    S" OBJ-POLL"             _CB-FIND-XT _CB-XT-OBJ-POLL        !
    S" OBJ-COLLECT"          _CB-FIND-XT _CB-XT-OBJ-COLLECT     !
    S" LTASK-READY?"         _CB-FIND-XT _CB-XT-LTASK-READY     !
    S" LTASK-EVAL-LISP"      _CB-FIND-XT _CB-XT-LTASK-EVAL      !
    S" LTASK-SUBMIT-LISP"    _CB-FIND-XT _CB-XT-LTASK-SUBMIT    !
    S" LTASK-POLL"           _CB-FIND-XT _CB-XT-LTASK-POLL      !
    S" LTASK-AWAIT"          _CB-FIND-XT _CB-XT-LTASK-AWAIT     !
    S" LTASK-CANCEL"         _CB-FIND-XT _CB-XT-LTASK-CANCEL    !
    S" TILE-SVC-REGISTER"    _CB-FIND-XT _CB-XT-TILE-REG        !
    S" TILE-SVC-UNREGISTER"  _CB-FIND-XT _CB-XT-TILE-UNREG      !
    S" TILE-SVC-RUN-LOCAL"   _CB-FIND-XT _CB-XT-TILE-RUN        !
    S" TILE-SVC-READY?"      _CB-FIND-XT _CB-XT-TILE-READY      !
    S" TILE-SVC-POLL"        _CB-FIND-XT _CB-XT-TILE-POLL       !
    S" LSBOX-READY?"         _CB-FIND-XT _CB-XT-LSBOX-READY     !
    S" LSBOX-SUBMIT"         _CB-FIND-XT _CB-XT-LSBOX-SUBMIT    !
    S" LSBOX-POLL"           _CB-FIND-XT _CB-XT-LSBOX-POLL      !
    S" LSBOX-AWAIT"          _CB-FIND-XT _CB-XT-LSBOX-AWAIT     !
    S" LSBOX-CANCEL"         _CB-FIND-XT _CB-XT-LSBOX-CANCEL    !
    S" LSBOX-RUN"            _CB-FIND-XT _CB-XT-LSBOX-RUN       ! ;

\ =====================================================================
\  Capability & engine discovery
\ =====================================================================

: CHIPLET-LOADED?  ( -- flag )
    _CB-XT-CHIP-PORTS @ 0<> ;

: CHIPLET-PORTS  ( -- n )
    _CB-XT-CHIP-PORTS @ DUP 0= IF EXIT THEN
    EXECUTE ;

: CHIPLET-PRESENT?  ( port -- flag )
    _CB-XT-CHIP-PRESENT @ DUP 0= IF NIP EXIT THEN
    EXECUTE 0<> ;

: CHIPLET-AVAILABLE?  ( -- flag )
    _CB-XT-CHIP-PORTS @ 0= _CB-XT-CHIP-PRESENT @ 0= OR IF FALSE EXIT THEN
    CHIPLET-PORTS DUP 1 < IF DROP FALSE EXIT THEN
    0 ?DO
        I CHIPLET-PRESENT? IF TRUE UNLOOP EXIT THEN
    LOOP
    FALSE ;

: CHIPLET-MANAGED?  ( -- flag )
    _CB-XT-OBJ-READY @ DUP 0= IF EXIT THEN
    EXECUTE 0<> ;

: CHIPLET-MANAGED-ENGINE  ( -- engine cause )
    _CB-XT-OBJ-ENGINE @ DUP 0= IF DROP 0 0 EXIT THEN
    EXECUTE ;

: CHIPLET-TASKS?  ( -- flag )
    _CB-XT-LTASK-READY @ DUP 0= IF EXIT THEN
    EXECUTE 0<> ;

: CHIPLET-TILES?  ( -- flag )
    _CB-XT-TILE-READY @ DUP 0= IF EXIT THEN
    EXECUTE 0<> ;

: CHIPLET-TILE-POLL  ( -- )
    _CB-XT-TILE-POLL @ ?DUP IF EXECUTE THEN ;

: CHIPLET-SANDBOX?  ( -- flag )
    _CB-XT-LSBOX-READY @ DUP 0= IF EXIT THEN
    EXECUTE 0<> ;

\ =====================================================================
\  Managed-data bridge wrappers
\ =====================================================================

: CHIPLET-OBJ-OPEN  ( -- ior )
    _CB-XT-OBJ-OPEN @ DUP 0= IF DROP CHIPLET-E-ABSENT EXIT THEN
    EXECUTE ;

: CHIPLET-OBJ-CLOSE  ( -- )
    _CB-XT-OBJ-CLOSE @ DUP 0= IF DROP EXIT THEN
    EXECUTE ;

: CHIPLET-OBJ-POLL  ( -- flag )
    _CB-XT-OBJ-POLL @ DUP 0= IF EXIT THEN
    EXECUTE 0<> ;

: CHIPLET-OBJ-HANDLE  ( t id gen -- h ior )
    _CB-XT-OBJ-HANDLE @ DUP 0= IF DROP 2DROP DROP 0 CHIPLET-E-ABSENT EXIT THEN
    EXECUTE ;

: CHIPLET-OBJ-GET  ( h -- r ior )
    _CB-XT-OBJ-GET @ DUP 0= IF DROP DROP 0 CHIPLET-E-ABSENT EXIT THEN
    EXECUTE ;

: CHIPLET-OBJ-SET  ( r h -- ior )
    _CB-XT-OBJ-SET @ DUP 0= IF DROP 2DROP CHIPLET-E-ABSENT EXIT THEN
    EXECUTE ;

: CHIPLET-OBJ-DROP  ( h -- ior )
    _CB-XT-OBJ-DROP @ DUP 0= IF DROP DROP CHIPLET-E-ABSENT EXIT THEN
    EXECUTE ;

: CHIPLET-OBJ-OWNER-MARK  ( id gen -- mark )
    _CB-XT-OBJ-OWNER-MARK @ DUP 0= IF DROP 2DROP 0 EXIT THEN
    EXECUTE ;

: CHIPLET-OBJ-OWNER-RELEASE-TO  ( mark id gen -- ior )
    _CB-XT-OBJ-OWNER-RELTO @ DUP 0= IF DROP 2DROP DROP CHIPLET-E-ABSENT EXIT THEN
    EXECUTE ;

: CHIPLET-OBJ-COLLECT  ( how -- ior )
    _CB-XT-OBJ-COLLECT @ DUP 0= IF DROP DROP CHIPLET-E-ABSENT EXIT THEN
    EXECUTE ;

\ =====================================================================
\  Owner-tracked tile scorer registry (caller-bounded with default table)
\ =====================================================================
\
\  Each entry occupies 64 bytes (8 cells):
\    +0  used       (0 = free, -1 = live)
\    +8  kid        (kernel id)
\    +16 xt         (holds: chiplet-scorer-xt)
\    +24 param      (kernel parameter struct address)
\    +32 flags      (format, indexed bit, row_tiles in bits [15:8])
\    +40 owner-id   (positive owner id)
\    +48 owner-gen  (positive owner generation)
\    +56 remote     (-1 if also registered with TILE-SVC-REGISTER, else 0)

 0 CONSTANT _CBSE-USED
 8 CONSTANT _CBSE-KID
16 CONSTANT _CBSE-XT      ( holds: chiplet-scorer-xt )
24 CONSTANT _CBSE-PARAM
32 CONSTANT _CBSE-FLAGS
40 CONSTANT _CBSE-OID
48 CONSTANT _CBSE-OGEN
56 CONSTANT _CBSE-REMOTE
64 CONSTANT CHIPLET-SCORER-ENTRY-SIZE

32 CONSTANT CHIPLET-DEFAULT-SCORER-CAP
CREATE _CB-DEFAULT-SCORERS
    CHIPLET-DEFAULT-SCORER-CAP CHIPLET-SCORER-ENTRY-SIZE * ALLOT

VARIABLE _CB-SCORERS-BASE
VARIABLE _CB-SCORERS-CAP
VARIABLE _CB-NEXT-KID

: _CB-SCORERS-INIT-DEFAULT  ( -- )
    _CB-DEFAULT-SCORERS _CB-SCORERS-BASE !
    CHIPLET-DEFAULT-SCORER-CAP _CB-SCORERS-CAP !
    _CB-DEFAULT-SCORERS
    CHIPLET-DEFAULT-SCORER-CAP CHIPLET-SCORER-ENTRY-SIZE * 0 FILL
    1 _CB-NEXT-KID ! ;

: CHIPLET-SCORER-STORAGE!  ( addr cap -- ior )
    DUP 1 < IF 2DROP CHIPLET-E-INVALID EXIT THEN
    OVER 0= IF 2DROP CHIPLET-E-INVALID EXIT THEN
    OVER 7 AND IF 2DROP CHIPLET-E-INVALID EXIT THEN
    DUP CHIPLET-SCORER-ENTRY-SIZE *
    2 PICK OVER MSPAN-NONWRAPPING? 0= IF DROP 2DROP CHIPLET-E-INVALID EXIT THEN
    2 PICK SWAP 0 FILL
    _CB-SCORERS-CAP !
    _CB-SCORERS-BASE !
    1 _CB-NEXT-KID !
    CHIPLET-OK ;

: CHIPLET-SCORER-RESET  ( -- )
    _CB-SCORERS-BASE @
    _CB-SCORERS-CAP @ CHIPLET-SCORER-ENTRY-SIZE * 0 FILL
    1 _CB-NEXT-KID ! ;

: CHIPLET-SCORER-CAP@  ( -- cap )
    _CB-SCORERS-CAP @ ;

: _CB-SLOT  ( idx -- entry )
    CHIPLET-SCORER-ENTRY-SIZE * _CB-SCORERS-BASE @ + ;

: CHIPLET-SCORER-COUNT@  ( -- n )
    0 _CB-SCORERS-CAP @ 0 ?DO
        I _CB-SLOT _CBSE-USED + @ IF 1+ THEN
    LOOP ;

: CHIPLET-SCORER-FLAGS  ( row-tiles indexed? fmt -- flags )
    3 AND
    SWAP IF CHIPLET-SCORER-F-INDEXED OR THEN
    SWAP 0xFF AND 8 LSHIFT OR ;

: CHIPLET-SCORER-GROUP-SIZE  ( flags -- n )
    3 AND
    DUP CHIPLET-FMT-I8  = IF DROP 64 EXIT THEN
    CHIPLET-FMT-F32 = IF 16 ELSE 32 THEN ;

: CHIPLET-SCORER-ENTRY-BYTES  ( flags -- bytes )
    DUP CHIPLET-SCORER-F-INDEXED AND IF DROP 8 EXIT THEN
    8 RSHIFT 0xFF AND 1 MAX 64 * ;

: _CB-OWNER-OK?  ( id gen -- flag )
    0> SWAP 0> AND ;

: _CB-FIND-FREE-SLOT  ( -- entry|0 )
    _CB-SCORERS-CAP @ 0 ?DO
        I _CB-SLOT DUP _CBSE-USED + @ 0= IF UNLOOP EXIT THEN
        DROP
    LOOP
    0 ;

: _CB-FIND-KID-SLOT  ( kid -- entry|0 )
    _CB-SCORERS-CAP @ 0 ?DO
        I _CB-SLOT DUP _CBSE-USED + @ IF
            DUP _CBSE-KID + @ 2 PICK = IF NIP UNLOOP EXIT THEN
        THEN
        DROP
    LOOP
    DROP 0 ;

: _CB-ALLOC-LOCAL-KID  ( -- kid )
    BEGIN
        _CB-NEXT-KID @ DUP 1+ DUP 1 < IF DROP 1 THEN _CB-NEXT-KID !
        DUP _CB-FIND-KID-SLOT 0<>
    WHILE
        DROP
    REPEAT ;

VARIABLE _CBR-XT       ( holds: chiplet-scorer-xt )
VARIABLE _CBR-PARAM
VARIABLE _CBR-FLAGS
VARIABLE _CBR-OID
VARIABLE _CBR-OGEN
VARIABLE _CBR-SLOT
VARIABLE _CBR-KID
VARIABLE _CBR-REMOTE

: CHIPLET-SCORER-REGISTER  ( xt: chiplet-scorer-xt param flags id gen -- kid ior )
    _CBR-OGEN ! _CBR-OID ! _CBR-FLAGS ! _CBR-PARAM ! _CBR-XT !
    _CBR-OID @ _CBR-OGEN @ _CB-OWNER-OK? 0= IF 0 CHIPLET-E-OWNER EXIT THEN
    _CBR-XT @ 0= IF 0 CHIPLET-E-INVALID EXIT THEN
    _CBR-FLAGS @ CHIPLET-SCORER-GROUP-SIZE 0= IF 0 CHIPLET-E-INVALID EXIT THEN
    _CB-FIND-FREE-SLOT DUP 0= IF DROP 0 CHIPLET-E-FULL EXIT THEN
    _CBR-SLOT !
    0 _CBR-REMOTE !
    _CB-XT-TILE-REG @ IF
        _CBR-XT @ _CBR-PARAM @ _CBR-FLAGS @ _CB-XT-TILE-REG @ EXECUTE
        ?DUP IF NIP 0 SWAP EXIT THEN
        _CBR-KID !
        TRUE _CBR-REMOTE !
    ELSE
        _CB-ALLOC-LOCAL-KID _CBR-KID !
    THEN
    _CBR-SLOT @ CHIPLET-SCORER-ENTRY-SIZE 0 FILL
    TRUE           _CBR-SLOT @ _CBSE-USED   + !
    _CBR-KID @     _CBR-SLOT @ _CBSE-KID    + !
    _CBR-XT @      _CBR-SLOT @ _CBSE-XT     + !
    _CBR-PARAM @   _CBR-SLOT @ _CBSE-PARAM  + !
    _CBR-FLAGS @   _CBR-SLOT @ _CBSE-FLAGS  + !
    _CBR-OID @     _CBR-SLOT @ _CBSE-OID    + !
    _CBR-OGEN @    _CBR-SLOT @ _CBSE-OGEN   + !
    _CBR-REMOTE @  _CBR-SLOT @ _CBSE-REMOTE + !
    _CBR-KID @ CHIPLET-OK ;

: _CB-UNREG-ENTRY  ( entry -- ior )
    DUP _CBSE-REMOTE + @ IF
        _CB-XT-TILE-UNREG @ ?DUP IF
            OVER _CBSE-KID + @ SWAP EXECUTE
        THEN
    THEN
    CHIPLET-SCORER-ENTRY-SIZE 0 FILL
    CHIPLET-OK ;

: CHIPLET-SCORER-UNREGISTER  ( kid id gen -- ior )
    2DUP _CB-OWNER-OK? 0= IF 2DROP DROP CHIPLET-E-OWNER EXIT THEN
    ROT _CB-FIND-KID-SLOT DUP 0= IF DROP 2DROP CHIPLET-E-NOT-FOUND EXIT THEN
    DUP _CBSE-OID + @ 3 PICK = OVER _CBSE-OGEN + @ 3 PICK = AND 0= IF
        DROP 2DROP CHIPLET-E-OWNER EXIT
    THEN
    NIP NIP _CB-UNREG-ENTRY ;

VARIABLE _CBO-OID
VARIABLE _CBO-OGEN
VARIABLE _CBO-IOR

: CHIPLET-OWNER-RELEASE  ( id gen -- ior )
    2DUP _CB-OWNER-OK? 0= IF 2DROP CHIPLET-E-OWNER EXIT THEN
    _CBO-OGEN ! _CBO-OID !
    CHIPLET-OK _CBO-IOR !
    _CB-SCORERS-CAP @ 0 ?DO
        I _CB-SLOT DUP _CBSE-USED + @ IF
            DUP _CBSE-OID + @ _CBO-OID @ =
            OVER _CBSE-OGEN + @ _CBO-OGEN @ = AND IF
                _CB-UNREG-ENTRY
                DUP 0<> _CBO-IOR @ 0= AND IF _CBO-IOR ! ELSE DROP THEN
            ELSE
                DROP
            THEN
        ELSE
            DROP
        THEN
    LOOP
    CHIPLET-MANAGED? IF
        _CB-XT-OBJ-OWNER-REL @ ?DUP IF
            _CBO-OID @ _CBO-OGEN @ ROT EXECUTE
            DUP 0<> IF EXIT THEN
            DROP
        THEN
    THEN
    _CBO-IOR @ ;

\ Local group-framing fallback for CHIPLET-SCORER-RUN.
VARIABLE _CBRL-IN
VARIABLE _CBRL-COUNT
VARIABLE _CBRL-OUT
VARIABLE _CBRL-ENTRY
VARIABLE _CBRL-GSIZE
VARIABLE _CBRL-EBYTES
VARIABLE _CBRL-DONE
VARIABLE _CBRL-IMGS

: _CB-RUN-LOCAL-SLOT  ( in-addr count out-addr entry -- images status )
    _CBRL-ENTRY ! _CBRL-OUT ! _CBRL-COUNT ! _CBRL-IN !
    _CBRL-COUNT @ 0< IF 0 CHIPLET-E-INVALID EXIT THEN
    _CBRL-COUNT @ 0= IF 0 CHIPLET-OK EXIT THEN
    _CBRL-IN @ 0= _CBRL-OUT @ 0= OR IF 0 CHIPLET-E-INVALID EXIT THEN
    _CBRL-ENTRY @ _CBSE-FLAGS + @ CHIPLET-SCORER-GROUP-SIZE
    DUP 0= IF DROP 0 CHIPLET-E-INVALID EXIT THEN
    _CBRL-GSIZE !
    _CBRL-ENTRY @ _CBSE-FLAGS + @ CHIPLET-SCORER-ENTRY-BYTES _CBRL-EBYTES !
    0 _CBRL-DONE !
    0 _CBRL-IMGS !
    BEGIN
        _CBRL-DONE @ _CBRL-COUNT @ <
    WHILE
        _CBRL-COUNT @ _CBRL-DONE @ - _CBRL-GSIZE @ MIN
        _CBRL-IN @ OVER
        _CBRL-ENTRY @ _CBSE-PARAM + @
        _CBRL-OUT @
        _CBRL-ENTRY @ _CBSE-XT + @ EXECUTE
        ?DUP IF
            NIP _CBRL-IMGS @ SWAP EXIT
        THEN
        DUP _CBRL-DONE +!
        _CBRL-EBYTES @ * _CBRL-IN +!
        256 _CBRL-OUT +!
        1 _CBRL-IMGS +!
    REPEAT
    _CBRL-IMGS @ CHIPLET-OK ;

: CHIPLET-SCORER-RUN  ( in-addr count out-addr kid -- images status )
    DUP _CB-FIND-KID-SLOT ?DUP IF
        DUP _CBSE-REMOTE + @ IF
            _CB-XT-TILE-RUN @ ?DUP IF
                NIP EXECUTE EXIT
            THEN
        THEN
        NIP _CB-RUN-LOCAL-SLOT EXIT
    THEN
    _CB-XT-TILE-RUN @ ?DUP IF
        EXECUTE EXIT
    THEN
    2DROP 2DROP 0 CHIPLET-E-NOT-FOUND ;

\ =====================================================================
\  Task offload wrappers (degrade cleanly when LTASK-READY? is false)
\ =====================================================================

: CHIPLET-TASK-EVAL-LISP  ( src len arg n-args -- res ior )
    CHIPLET-TASKS? 0= IF 2DROP 2DROP 0 CHIPLET-E-ABSENT EXIT THEN
    _CB-XT-LTASK-EVAL @ DUP 0= IF DROP 2DROP 2DROP 0 CHIPLET-E-ABSENT EXIT THEN
    EXECUTE ;

: CHIPLET-TASK-SUBMIT-LISP  ( src len arg n-args -- tag ior )
    CHIPLET-TASKS? 0= IF 2DROP 2DROP 0 CHIPLET-E-ABSENT EXIT THEN
    _CB-XT-LTASK-SUBMIT @ DUP 0= IF DROP 2DROP 2DROP 0 CHIPLET-E-ABSENT EXIT THEN
    EXECUTE ;

: CHIPLET-TASK-POLL  ( tag -- res status done? )
    CHIPLET-TASKS? 0= IF DROP 0 CHIPLET-E-ABSENT FALSE EXIT THEN
    _CB-XT-LTASK-POLL @ DUP 0= IF DROP DROP 0 CHIPLET-E-ABSENT FALSE EXIT THEN
    EXECUTE ;

: CHIPLET-TASK-AWAIT  ( tag -- res status )
    CHIPLET-TASKS? 0= IF DROP 0 CHIPLET-E-ABSENT EXIT THEN
    _CB-XT-LTASK-AWAIT @ DUP 0= IF DROP DROP 0 CHIPLET-E-ABSENT EXIT THEN
    EXECUTE ;

: CHIPLET-TASK-CANCEL  ( tag -- ior )
    CHIPLET-TASKS? 0= IF DROP CHIPLET-E-ABSENT EXIT THEN
    _CB-XT-LTASK-CANCEL @ DUP 0= IF DROP DROP CHIPLET-E-ABSENT EXIT THEN
    EXECUTE ;

\ =====================================================================
\  Class 2 sandbox offload wrappers (degrade cleanly when unavailable)
\ =====================================================================

: CHIPLET-SBOX-SUBMIT  ( req-addr req-len out-cap -- tag ior )
    CHIPLET-SANDBOX? 0= IF 2DROP DROP 0 CHIPLET-E-ABSENT EXIT THEN
    _CB-XT-LSBOX-SUBMIT @ DUP 0= IF DROP 2DROP DROP 0 CHIPLET-E-ABSENT EXIT THEN
    EXECUTE ;

: CHIPLET-SBOX-POLL  ( tag dst-addr dst-cap -- out-len class detail status done? )
    CHIPLET-SANDBOX? 0= IF 2DROP DROP 0 0 0 CHIPLET-E-ABSENT FALSE EXIT THEN
    _CB-XT-LSBOX-POLL @ DUP 0= IF DROP 2DROP DROP 0 0 0 CHIPLET-E-ABSENT FALSE EXIT THEN
    EXECUTE ;

: CHIPLET-SBOX-AWAIT  ( tag dst-addr dst-cap -- out-len class detail status )
    CHIPLET-SANDBOX? 0= IF 2DROP DROP 0 0 0 CHIPLET-E-ABSENT EXIT THEN
    _CB-XT-LSBOX-AWAIT @ DUP 0= IF DROP 2DROP DROP 0 0 0 CHIPLET-E-ABSENT EXIT THEN
    EXECUTE ;

: CHIPLET-SBOX-CANCEL  ( tag -- ior )
    CHIPLET-SANDBOX? 0= IF DROP CHIPLET-E-ABSENT EXIT THEN
    _CB-XT-LSBOX-CANCEL @ DUP 0= IF DROP DROP CHIPLET-E-ABSENT EXIT THEN
    EXECUTE ;

: CHIPLET-SBOX-RUN  ( req-addr req-len dst-addr dst-cap -- out-len class detail ior )
    CHIPLET-SANDBOX? 0= IF 2DROP 2DROP 0 0 0 CHIPLET-E-ABSENT EXIT THEN
    _CB-XT-LSBOX-RUN @ DUP 0= IF DROP 2DROP 2DROP 0 0 0 CHIPLET-E-ABSENT EXIT THEN
    EXECUTE ;

\ =====================================================================
\  Module load initialization
\ =====================================================================

_CB-SCORERS-INIT-DEFAULT
CHIPLET-BIND!
