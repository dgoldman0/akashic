\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ execution-pool.f - Streams execution cells, made on demand
\ =====================================================================
\ The pool owns no storage.  Its caller supplies one pool descriptor and
\ four callbacks that share one context:
\
\   MAKE     ( request ingress egress context -- flow status )
\   DISPOSE  ( flow context -- error )
\   ALLOC    ( bytes context -- address status )
\   FREE     ( address context -- )
\
\ ACQUIRE names who asks, an opaque nonzero REQUEST such as a route or a
\ flow record, with the in-flight limit that asker declares (zero for
\ none) and the bytes its transfer needs each way.  An asker that already
\ holds LIMIT live cells is refused FULL; no other count refuses.  MAKE
\ builds a sealed, idle cell for the request whose carriers can hold
\ INGRESS and EGRESS bytes.  It answers STREAMS-FLOW-S-NOMEM when memory
\ refuses and STREAMS-FLOW-S-CAPACITY when the request asks more than its
\ caller allows; a MAKE that throws answers NOMEM.  The pool takes a made
\ cell only when it is idle, holds the bytes asked for, and shares no
\ mutable byte with the pool or with another live cell; otherwise it hands
\ the cell to DISPOSE and answers INVALID.  A taken cell gets a pool-wide,
\ strictly increasing lease.  RELEASE takes back that exact flow/lease
\ pair once the flow is idle again and hands the cell to DISPOSE, which
\ wipes and frees it with whatever its carriers grew.  A DISPOSE that
\ fails or throws makes RELEASE answer CLEANUP; the cell has left the pool
\ either way.
\
\ The table of live cells is made through ALLOC when the first cell goes
\ live and doubles through ALLOC when it is full.  FINISH gives it back
\ through FREE once no cell is live.  Runtime bytes count the descriptor,
\ the table and every live cell as it stands now: live-memory
\ measurements, never persistent formats.
\ =====================================================================

PROVIDED akashic-streams-execution-pool

REQUIRE flow-core.f

0x53524558504F4F4C CONSTANT _SPOOL-MAGIC  \ "SREXPOOL"
0x7FFFFFFFFFFFFFFF CONSTANT _SPOOL-CELL-MAX
1 CONSTANT _SPOOL-STATE-READY

\ Tuning: the entries a table holds when the first cell goes live.  It
\ doubles from there and bounds nothing.
4 CONSTANT _SPOOL-TABLE-FIRST

\ ---------------------------------------------------------------------
\ Table entry: one live cell and what it was made as
\ ---------------------------------------------------------------------

  0 CONSTANT _SPE-FLOW
  8 CONSTANT _SPE-LEASE
 16 CONSTANT _SPE-REQUEST
 24 CONSTANT _SPE-BINDING-EPOCH
 32 CONSTANT _SPE-INGRESS-CARRIER
 40 CONSTANT _SPE-EGRESS-CARRIER
 48 CONSTANT _SPE-OPERATION
 56 CONSTANT _SPE-OPERATION-CAPACITY
 64 CONSTANT _SPE-INPUT-CONNECTOR
 72 CONSTANT _SPE-OUTPUT-CONNECTOR
 80 CONSTANT STREAMS-EXECUTION-ENTRY-SIZE

_SPOOL-CELL-MAX STREAMS-EXECUTION-ENTRY-SIZE / CONSTANT _SPOOL-TABLE-MAX

: _SPE.FLOW          ( entry -- a ) _SPE-FLOW + ;
: _SPE.LEASE         ( entry -- a ) _SPE-LEASE + ;
: _SPE.REQUEST       ( entry -- a ) _SPE-REQUEST + ;
: _SPE.BINDING-EPOCH ( entry -- a ) _SPE-BINDING-EPOCH + ;
: _SPE.INGRESS-CARRIER ( entry -- a ) _SPE-INGRESS-CARRIER + ;
: _SPE.EGRESS-CARRIER  ( entry -- a ) _SPE-EGRESS-CARRIER + ;
: _SPE.OPERATION       ( entry -- a ) _SPE-OPERATION + ;
: _SPE.OPERATION-CAPACITY ( entry -- a ) _SPE-OPERATION-CAPACITY + ;
: _SPE.INPUT-CONNECTOR  ( entry -- a ) _SPE-INPUT-CONNECTOR + ;
: _SPE.OUTPUT-CONNECTOR ( entry -- a ) _SPE-OUTPUT-CONNECTOR + ;

\ ---------------------------------------------------------------------
\ Caller-owned pool descriptor
\ ---------------------------------------------------------------------

  0 CONSTANT _SP-MAGIC
  8 CONSTANT _SP-SIZE
 16 CONSTANT _SP-STATE
 24 CONSTANT _SP-BUSY
 32 CONSTANT _SP-ENTRIES
 40 CONSTANT _SP-CAPACITY
 48 CONSTANT _SP-ACTIVE
 56 CONSTANT _SP-GENERATION
 64 CONSTANT _SP-MAKE-XT ( holds: xt( request ingress egress context -- flow status ) )
 72 CONSTANT _SP-DISPOSE-XT ( holds: xt( flow context -- error ) )
 80 CONSTANT _SP-ALLOC-XT ( holds: xt( bytes context -- address status ) )
 88 CONSTANT _SP-FREE-XT ( holds: xt( address context -- ) )
 96 CONSTANT _SP-CONTEXT
104 CONSTANT _SP-ARG-REQUEST
112 CONSTANT _SP-ARG-LIMIT
120 CONSTANT _SP-ARG-INGRESS
128 CONSTANT _SP-ARG-EGRESS
136 CONSTANT _SP-ARG-ENTRY
144 CONSTANT _SP-ARG-TABLE
152 CONSTANT _SP-ARG-TABLE-CAP
160 CONSTANT STREAMS-EXECUTION-POOL-SIZE

: _SPOOL.MAGIC         ( pool -- a ) _SP-MAGIC + ;
: _SPOOL.SIZE          ( pool -- a ) _SP-SIZE + ;
: _SPOOL.STATE         ( pool -- a ) _SP-STATE + ;
: _SPOOL.BUSY          ( pool -- a ) _SP-BUSY + ;
: _SPOOL.ENTRIES       ( pool -- a ) _SP-ENTRIES + ;
: _SPOOL.CAPACITY      ( pool -- a ) _SP-CAPACITY + ;
: _SPOOL.ACTIVE        ( pool -- a ) _SP-ACTIVE + ;
: _SPOOL.GENERATION    ( pool -- a ) _SP-GENERATION + ;
: _SPOOL.MAKE-XT       ( pool -- a ) _SP-MAKE-XT + ;
: _SPOOL.DISPOSE-XT    ( pool -- a ) _SP-DISPOSE-XT + ;
: _SPOOL.ALLOC-XT      ( pool -- a ) _SP-ALLOC-XT + ;
: _SPOOL.FREE-XT       ( pool -- a ) _SP-FREE-XT + ;
: _SPOOL.CONTEXT       ( pool -- a ) _SP-CONTEXT + ;
: _SPOOL.ARG-REQUEST   ( pool -- a ) _SP-ARG-REQUEST + ;
: _SPOOL.ARG-LIMIT     ( pool -- a ) _SP-ARG-LIMIT + ;
: _SPOOL.ARG-INGRESS   ( pool -- a ) _SP-ARG-INGRESS + ;
: _SPOOL.ARG-EGRESS    ( pool -- a ) _SP-ARG-EGRESS + ;
: _SPOOL.ARG-ENTRY     ( pool -- a ) _SP-ARG-ENTRY + ;
: _SPOOL.ARG-TABLE     ( pool -- a ) _SP-ARG-TABLE + ;
: _SPOOL.ARG-TABLE-CAP ( pool -- a ) _SP-ARG-TABLE-CAP + ;

: _SPOOL-ENTRY  ( index pool -- entry )
    _SPOOL.ENTRIES @ SWAP STREAMS-EXECUTION-ENTRY-SIZE * + ;

: _SPOOL-DROP5  ( x1 x2 x3 x4 x5 -- ) 2DROP 2DROP DROP ;
: _SPOOL-DROP6  ( x1 x2 x3 x4 x5 x6 -- ) 2DROP 2DROP 2DROP ;

: _SPOOL-CLEAR-ARGS  ( pool -- )
    _SP-ARG-REQUEST +
    STREAMS-EXECUTION-POOL-SIZE _SP-ARG-REQUEST - 0 FILL ;

: _SPOOL-LEAVE  ( status pool -- status )
    DUP _SPOOL-CLEAR-ARGS
    0 SWAP _SPOOL.BUSY ! ;

: _SPOOL-ACQUIRE-FAIL  ( status pool -- flow lease status )
    _SPOOL-LEAVE >R 0 0 R> ;

\ Each test stops at the first that fails, so nothing is read through a
\ field of memory that is not a pool.
: _SPOOL-HEADER?  ( pool -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP STREAMS-EXECUTION-POOL-SIZE MSPAN-NONWRAPPING? 0= IF
        DROP 0 EXIT
    THEN
    DUP _SPOOL.MAGIC @ _SPOOL-MAGIC <> IF DROP 0 EXIT THEN
    DUP _SPOOL.SIZE @ STREAMS-EXECUTION-POOL-SIZE <> IF DROP 0 EXIT THEN
    DUP _SPOOL.STATE @ _SPOOL-STATE-READY <> IF DROP 0 EXIT THEN
    _SPOOL.BUSY @ DUP 0= SWAP -1 = OR ;

\ The table is absent until a cell goes live; then it is a span of
\ CAPACITY entries beside the descriptor, holding ACTIVE live cells.
: _SPOOL-TABLE?  ( pool -- flag )
    DUP _SPOOL.CAPACITY @ DUP 0< SWAP _SPOOL-TABLE-MAX > OR IF
        DROP 0 EXIT
    THEN
    DUP _SPOOL.ACTIVE @ DUP 0< SWAP 2 PICK _SPOOL.CAPACITY @ > OR IF
        DROP 0 EXIT
    THEN
    DUP _SPOOL.GENERATION @ 0< IF DROP 0 EXIT THEN
    DUP _SPOOL.CAPACITY @ 0= IF _SPOOL.ENTRIES @ 0= EXIT THEN
    DUP _SPOOL.ENTRIES @ 0= IF DROP 0 EXIT THEN
    DUP _SPOOL.ENTRIES @
    OVER _SPOOL.CAPACITY @ STREAMS-EXECUTION-ENTRY-SIZE *
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP DROP 0 EXIT THEN
    ROT STREAMS-EXECUTION-POOL-SIZE MSPAN-OVERLAP? 0= ;

\ ---------------------------------------------------------------------
\ Live memory measurement
\ ---------------------------------------------------------------------

\ The memory a carrier holds now: its descriptor, the table its caller
\ reserved and the segments it carries.
: _SPOOL-CARRIER-BYTES  ( payload -- bytes )
    DUP SPAY.TABLE-CAP @ ?DUP 0= IF DUP SPAY.SEGMENT-N @ THEN
    STREAMS-PAYLOAD-SEGMENT-SIZE *
    SWAP SPAY.BYTE-CAP @ + STREAMS-PAYLOAD-SIZE + ;

\ The memory a flow's cell holds now: the flow, both carriers and its
\ operation workspace.  A carrier that grows makes it grow.
: STREAMS-EXECUTION-FLOW-RUNTIME-BYTES  ( flow -- bytes )
    DUP STREAMS-FLOW-VALID? 0= IF DROP 0 EXIT THEN
    DUP SFLOW.INGRESS-CARRIER _SPOOL-CARRIER-BYTES
    OVER SFLOW.EGRESS-CARRIER _SPOOL-CARRIER-BYTES +
    SWAP SFLOW.OPERATION-CAPACITY + STREAMS-FLOW-SIZE + ;

\ ---------------------------------------------------------------------
\ What a live cell was made as
\ ---------------------------------------------------------------------

: _SPOOL-ENTRY-RECORD  ( lease request flow entry -- )
    >R
    DUP R@ _SPE.FLOW !
    DUP SFLOW.BINDING-EPOCH @ R@ _SPE.BINDING-EPOCH !
    DUP SFLOW.INGRESS-CARRIER R@ _SPE.INGRESS-CARRIER !
    DUP SFLOW.EGRESS-CARRIER R@ _SPE.EGRESS-CARRIER !
    DUP SFLOW.OPERATION R@ _SPE.OPERATION !
    DUP SFLOW.OPERATION-CAPACITY R@ _SPE.OPERATION-CAPACITY !
    DUP SFLOW.INPUT-CONNECTOR @ R@ _SPE.INPUT-CONNECTOR !
    SFLOW.OUTPUT-CONNECTOR @ R@ _SPE.OUTPUT-CONNECTOR !
    R@ _SPE.REQUEST !
    R> _SPE.LEASE ! ;

\ Is a live entry's cell still the one it was made as?  A flow reset or a
\ carrier retargeted since shows here.
: _SPOOL-ENTRY-CURRENT?  ( entry -- flag )
    >R
    R@ _SPE.FLOW @ DUP _SFLOW-HEADER? 0= IF DROP R> DROP 0 EXIT THEN
    DUP SFLOW.BINDING-EPOCH @ R@ _SPE.BINDING-EPOCH @ <> IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SFLOW.INGRESS-CARRIER R@ _SPE.INGRESS-CARRIER @ <> IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SFLOW.EGRESS-CARRIER R@ _SPE.EGRESS-CARRIER @ <> IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SFLOW.OPERATION R@ _SPE.OPERATION @ <> IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SFLOW.OPERATION-CAPACITY R@ _SPE.OPERATION-CAPACITY @ <> IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SFLOW.INPUT-CONNECTOR @ R@ _SPE.INPUT-CONNECTOR @ <> IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SFLOW.OUTPUT-CONNECTOR @ R@ _SPE.OUTPUT-CONNECTOR @ <> IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SFLOW.STATE @ DUP STREAMS-FLOW-STATE-IDLE <
        SWAP STREAMS-FLOW-STATE-TERMINAL > OR IF
        DROP R> DROP 0 EXIT
    THEN
    SFLOW.BUSY @ DUP 0= SWAP -1 = OR
    R@ _SPE.LEASE @ 0> AND
    R@ _SPE.REQUEST @ 0<> AND
    R> DROP ;

\ ---------------------------------------------------------------------
\ Isolation proofs
\ ---------------------------------------------------------------------

: _SPOOL-FLOW-AVAILABLE?  ( flow -- flag )
    DUP STREAMS-FLOW-VALID? 0= IF DROP 0 EXIT THEN
    DUP SFLOW.BUSY @ IF DROP 0 EXIT THEN
    SFLOW.STATE @ STREAMS-FLOW-STATE-IDLE = ;

\ Does an arbitrary span avoid every mutable byte owned by one valid flow cell?
: _SPOOL-SPAN-FLOW-DISJOINT-VALID?  ( address length flow -- flag )
    >R
    2DUP R@ STREAMS-FLOW-SIZE MSPAN-OVERLAP? IF
        2DROP R> DROP 0 EXIT
    THEN
    2DUP R@ SFLOW.INGRESS-CARRIER
        _SPAY-SPAN-DISJOINT-VALID? 0= IF
        2DROP R> DROP 0 EXIT
    THEN
    2DUP R@ SFLOW.EGRESS-CARRIER
        _SPAY-SPAN-DISJOINT-VALID? 0= IF
        2DROP R> DROP 0 EXIT
    THEN
    R@ SFLOW.OPERATION R@ SFLOW.OPERATION-CAPACITY
        MSPAN-OVERLAP? 0=
    R> DROP ;

: _SPOOL-SPAN-FLOW-DISJOINT?  ( address length flow -- flag )
    >R
    R@ STREAMS-FLOW-VALID? 0= IF 2DROP R> DROP 0 EXIT THEN
    R> _SPOOL-SPAN-FLOW-DISJOINT-VALID? ;

: _SPOOL-SPAN-METADATA-DISJOINT?  ( address length pool -- flag )
    >R
    2DUP R@ STREAMS-EXECUTION-POOL-SIZE MSPAN-OVERLAP? IF
        2DROP R> DROP 0 EXIT
    THEN
    R@ _SPOOL.ENTRIES @
    R@ _SPOOL.CAPACITY @ STREAMS-EXECUTION-ENTRY-SIZE *
    MSPAN-OVERLAP? 0=
    R> DROP ;

: _SPOOL-FLOW-CONNECTORS-METADATA-DISJOINT?  ( flow pool -- flag )
    >R
    DUP SFLOW.INPUT-CONNECTOR @ STREAMS-CONNECTOR-SIZE
        R@ _SPOOL-SPAN-METADATA-DISJOINT? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    SFLOW.OUTPUT-CONNECTOR @ STREAMS-CONNECTOR-SIZE
    R> _SPOOL-SPAN-METADATA-DISJOINT? ;

: _SPOOL-FLOW-METADATA-DISJOINT-VALID?  ( flow pool -- flag )
    >R
    R@ STREAMS-EXECUTION-POOL-SIZE 2 PICK
        _SPOOL-SPAN-FLOW-DISJOINT-VALID? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    R@ _SPOOL.ENTRIES @
    R@ _SPOOL.CAPACITY @ STREAMS-EXECUTION-ENTRY-SIZE *
    2 PICK _SPOOL-SPAN-FLOW-DISJOINT-VALID? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    R> _SPOOL-FLOW-CONNECTORS-METADATA-DISJOINT? ;

: _SPOOL-FLOW-CONNECTORS-DISJOINT-VALID?
  ( connector-owner-flow other-flow -- flag )
    >R
    DUP SFLOW.INPUT-CONNECTOR @ STREAMS-CONNECTOR-SIZE
        R@ _SPOOL-SPAN-FLOW-DISJOINT-VALID? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    SFLOW.OUTPUT-CONNECTOR @ STREAMS-CONNECTOR-SIZE
    R> _SPOOL-SPAN-FLOW-DISJOINT-VALID? ;

: _SPOOL-CONNECTORS-SAME-OR-DISJOINT?  ( connector-a connector-b -- flag )
    2DUP = IF 2DROP -1 EXIT THEN
    SWAP STREAMS-CONNECTOR-SIZE
    ROT STREAMS-CONNECTOR-SIZE MSPAN-OVERLAP? 0= ;

: _SPOOL-FLOW-OWN-CONNECTORS-SAME-OR-DISJOINT?  ( flow -- flag )
    DUP SFLOW.INPUT-CONNECTOR @
    SWAP SFLOW.OUTPUT-CONNECTOR @
    _SPOOL-CONNECTORS-SAME-OR-DISJOINT? ;

\ A sealed flow can outlive the configuration call which originally proved
\ these relationships.  Recheck its complete intra-cell isolation instead of
\ treating individually valid carrier and connector descriptors as sufficient.
: _SPOOL-FLOW-SELF-DISJOINT-VALID?  ( flow -- flag )
    DUP _SFLOW-WORKSPACE-DISJOINT? 0= IF DROP 0 EXIT THEN
    DUP SFLOW.INPUT-CONNECTOR @ STREAMS-CONNECTOR-SIZE
        2 PICK STREAMS-FLOW-SIZE MSPAN-OVERLAP? IF DROP 0 EXIT THEN
    DUP SFLOW.OUTPUT-CONNECTOR @ STREAMS-CONNECTOR-SIZE
        2 PICK STREAMS-FLOW-SIZE MSPAN-OVERLAP? IF DROP 0 EXIT THEN
    DUP SFLOW.INPUT-CONNECTOR @ OVER
        _SFLOW-CONNECTOR-WORKSPACE-DISJOINT? 0= IF DROP 0 EXIT THEN
    DUP SFLOW.OUTPUT-CONNECTOR @ OVER
        _SFLOW-CONNECTOR-WORKSPACE-DISJOINT? 0= IF DROP 0 EXIT THEN
    _SPOOL-FLOW-OWN-CONNECTORS-SAME-OR-DISJOINT? ;

: _SPOOL-FLOW-CONNECTORS-SAME-OR-DISJOINT?  ( flow-a flow-b -- flag )
    >R
    DUP _SPOOL-FLOW-OWN-CONNECTORS-SAME-OR-DISJOINT? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    R@ _SPOOL-FLOW-OWN-CONNECTORS-SAME-OR-DISJOINT? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SFLOW.INPUT-CONNECTOR @
        R@ SFLOW.INPUT-CONNECTOR @
        _SPOOL-CONNECTORS-SAME-OR-DISJOINT? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SFLOW.INPUT-CONNECTOR @
        R@ SFLOW.OUTPUT-CONNECTOR @
        _SPOOL-CONNECTORS-SAME-OR-DISJOINT? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SFLOW.OUTPUT-CONNECTOR @
        R@ SFLOW.INPUT-CONNECTOR @
        _SPOOL-CONNECTORS-SAME-OR-DISJOINT? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    SFLOW.OUTPUT-CONNECTOR @
    R> SFLOW.OUTPUT-CONNECTOR @
    _SPOOL-CONNECTORS-SAME-OR-DISJOINT? ;

\ Two valid cells are distinct only when their complete mutable footprints are.
: _SPOOL-FLOWS-DISJOINT-VALID?  ( flow-a flow-b -- flag )
    >R
    DUP R@ _SPOOL-FLOW-CONNECTORS-DISJOINT-VALID? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    R@ OVER _SPOOL-FLOW-CONNECTORS-DISJOINT-VALID? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    DUP R@ _SPOOL-FLOW-CONNECTORS-SAME-OR-DISJOINT? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    DUP STREAMS-FLOW-SIZE R@
        _SPOOL-SPAN-FLOW-DISJOINT-VALID? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    R@ STREAMS-FLOW-SIZE 2 PICK
        _SPOOL-SPAN-FLOW-DISJOINT-VALID? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SFLOW.INGRESS-CARRIER R@ SFLOW.INGRESS-CARRIER
        _SPAY-DISJOINT-VALID? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SFLOW.INGRESS-CARRIER R@ SFLOW.EGRESS-CARRIER
        _SPAY-DISJOINT-VALID? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SFLOW.EGRESS-CARRIER R@ SFLOW.INGRESS-CARRIER
        _SPAY-DISJOINT-VALID? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SFLOW.EGRESS-CARRIER R@ SFLOW.EGRESS-CARRIER
        _SPAY-DISJOINT-VALID? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SFLOW.OPERATION OVER SFLOW.OPERATION-CAPACITY R@
        _SPOOL-SPAN-FLOW-DISJOINT-VALID? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    R@ SFLOW.OPERATION R@ SFLOW.OPERATION-CAPACITY 2 PICK
        _SPOOL-SPAN-FLOW-DISJOINT-VALID?
    NIP R> DROP ;

: _SPOOL-FLOWS-DISJOINT?  ( flow-a flow-b -- flag )
    2DUP STREAMS-FLOW-VALID? SWAP STREAMS-FLOW-VALID? AND 0= IF
        2DROP 0 EXIT
    THEN
    _SPOOL-FLOWS-DISJOINT-VALID? ;


\ Does a span avoid a cell's two connector descriptors?
: _SPOOL-SPAN-CONNECTORS-DISJOINT?  ( address length flow -- flag )
    >R
    2DUP R@ SFLOW.INPUT-CONNECTOR @ STREAMS-CONNECTOR-SIZE
        MSPAN-OVERLAP? IF 2DROP R> DROP 0 EXIT THEN
    R> SFLOW.OUTPUT-CONNECTOR @ STREAMS-CONNECTOR-SIZE
        MSPAN-OVERLAP? 0= ;

\ Does a span avoid every live cell, its connectors included?
: _SPOOL-SPAN-LIVE-DISJOINT?  ( address length pool -- flag )
    DUP _SPOOL.CAPACITY @ 0 ?DO
        I OVER _SPOOL-ENTRY _SPE.FLOW @ ?DUP IF
            3 PICK 3 PICK 2 PICK _SPOOL-SPAN-FLOW-DISJOINT? 0= IF
                DROP 2DROP DROP 0 UNLOOP EXIT
            THEN
            3 PICK 3 PICK ROT _SPOOL-SPAN-CONNECTORS-DISJOINT? 0= IF
                2DROP DROP 0 UNLOOP EXIT
            THEN
        THEN
    LOOP
    2DROP DROP -1 ;

\ Is FLOW a live cell of the pool already?
: _SPOOL-FLOW-LIVE?  ( flow pool -- flag )
    DUP _SPOOL.CAPACITY @ 0 ?DO
        I OVER _SPOOL-ENTRY _SPE.FLOW @ 2 PICK = IF
            2DROP -1 UNLOOP EXIT
        THEN
    LOOP
    2DROP 0 ;

\ The live entry of FLOW, or 0.
: _SPOOL-FLOW-ENTRY  ( flow pool -- entry )
    DUP _SPOOL.CAPACITY @ 0 ?DO
        I OVER _SPOOL-ENTRY DUP _SPE.FLOW @ 3 PICK = IF
            NIP NIP UNLOOP EXIT
        THEN
        DROP
    LOOP
    2DROP 0 ;

\ Is FLOW valid and isolated from itself, from the pool, and from every
\ other live cell?  It may be live already or newly made.
: _SPOOL-FLOW-ISOLATED-CURRENT?  ( flow pool -- flag )
    OVER STREAMS-FLOW-VALID? 0= IF 2DROP 0 EXIT THEN
    OVER _SPOOL-FLOW-SELF-DISJOINT-VALID? 0= IF 2DROP 0 EXIT THEN
    2DUP _SPOOL-FLOW-METADATA-DISJOINT-VALID? 0= IF 2DROP 0 EXIT THEN
    DUP _SPOOL.CAPACITY @ 0 ?DO
        I OVER _SPOOL-ENTRY _SPE.FLOW @ ?DUP IF
            2 PICK OVER = IF
                DROP
            ELSE
                2 PICK _SPOOL-FLOWS-DISJOINT? 0= IF
                    2DROP 0 UNLOOP EXIT
                THEN
            THEN
        THEN
    LOOP
    2DROP -1 ;

\ ---------------------------------------------------------------------
\ Whole-pool checks
\ ---------------------------------------------------------------------

: _SPOOL-LIVE-COUNT  ( pool -- count )
    0 SWAP DUP _SPOOL.CAPACITY @ 0 ?DO
        I OVER _SPOOL-ENTRY _SPE.FLOW @ IF SWAP 1+ SWAP THEN
    LOOP
    DROP ;

\ How many live cells REQUEST holds.
: _SPOOL-REQUEST-COUNT  ( request pool -- count )
    0 SWAP DUP _SPOOL.CAPACITY @ 0 ?DO
        I OVER _SPOOL-ENTRY
        DUP _SPE.FLOW @ IF
            _SPE.REQUEST @ 3 PICK = IF SWAP 1+ SWAP THEN
        ELSE
            DROP
        THEN
    LOOP
    DROP NIP ;

\ Every live entry still names the cell it was made as, under a lease the
\ pool gave.
: _SPOOL-ENTRIES-CURRENT?  ( pool -- flag )
    DUP _SPOOL.CAPACITY @ 0 ?DO
        I OVER _SPOOL-ENTRY DUP _SPE.FLOW @ IF
            DUP _SPOOL-ENTRY-CURRENT? 0= IF 2DROP 0 UNLOOP EXIT THEN
            _SPE.LEASE @ OVER _SPOOL.GENERATION @ > IF
                DROP 0 UNLOOP EXIT
            THEN
        ELSE
            DROP
        THEN
    LOOP
    DROP -1 ;

\ No cell is live in two entries.
: _SPOOL-FLOWS-UNIQUE?  ( pool -- flag )
    DUP _SPOOL.CAPACITY @ 0 ?DO
        I OVER _SPOOL-ENTRY _SPE.FLOW @ ?DUP IF
            OVER _SPOOL.CAPACITY @ I 1+ ?DO
                I 2 PICK _SPOOL-ENTRY _SPE.FLOW @
                OVER = IF 2DROP 0 UNLOOP UNLOOP EXIT THEN
            LOOP
            DROP
        THEN
    LOOP
    DROP -1 ;

: _SPOOL-OPERATIONAL?  ( pool -- flag )
    DUP _SPOOL-HEADER? 0= IF DROP 0 EXIT THEN
    DUP _SPOOL-TABLE? 0= IF DROP 0 EXIT THEN
    DUP _SPOOL-LIVE-COUNT OVER _SPOOL.ACTIVE @ <> IF DROP 0 EXIT THEN
    DUP _SPOOL-ENTRIES-CURRENT? 0= IF DROP 0 EXIT THEN
    _SPOOL-FLOWS-UNIQUE? ;

\ The full proof: every live cell valid and isolated from the pool and
\ from every other live cell.
: _SPOOL-DEEP?  ( pool -- flag )
    DUP _SPOOL-OPERATIONAL? 0= IF DROP 0 EXIT THEN
    DUP _SPOOL.CAPACITY @ 0 ?DO
        I OVER _SPOOL-ENTRY _SPE.FLOW @ ?DUP IF
            OVER _SPOOL-FLOW-ISOLATED-CURRENT? 0= IF
                DROP 0 UNLOOP EXIT
            THEN
        THEN
    LOOP
    DROP -1 ;

\ ---------------------------------------------------------------------
\ The caller's callbacks
\ ---------------------------------------------------------------------

: _SPOOL-MAKE-BODY  ( pool -- flow status )
    DUP _SPOOL.ARG-REQUEST @
    OVER _SPOOL.ARG-INGRESS @
    2 PICK _SPOOL.ARG-EGRESS @
    3 PICK _SPOOL.CONTEXT @
    4 PICK _SPOOL.MAKE-XT @ EXECUTE
    ROT DROP ;

\ Ask MAKE for a cell.  A MAKE that throws has been refused memory; one
\ that answers anything but a cell, memory or capacity is invalid.
: _SPOOL-MAKE  ( pool -- flow status )
    ['] _SPOOL-MAKE-BODY CATCH IF DROP 0 STREAMS-FLOW-S-NOMEM EXIT THEN
    DUP STREAMS-FLOW-S-OK = IF
        OVER 0= IF DROP STREAMS-FLOW-S-INVALID THEN EXIT
    THEN
    NIP 0 SWAP
    DUP STREAMS-FLOW-S-NOMEM = OVER STREAMS-FLOW-S-CAPACITY = OR
    IF EXIT THEN
    DROP STREAMS-FLOW-S-INVALID ;

: _SPOOL-DISPOSE-BODY  ( flow pool -- error )
    DUP _SPOOL.CONTEXT @ SWAP _SPOOL.DISPOSE-XT @ EXECUTE ;

\ Hand a cell to DISPOSE; a throw counts as an error.
: _SPOOL-DISPOSE  ( flow pool -- error )
    ['] _SPOOL-DISPOSE-BODY CATCH ?DUP IF NIP NIP THEN ;

: _SPOOL-ALLOC-BODY  ( bytes pool -- address status )
    DUP _SPOOL.CONTEXT @ SWAP _SPOOL.ALLOC-XT @ EXECUTE ;

: _SPOOL-FREE-BODY  ( address pool -- )
    DUP _SPOOL.CONTEXT @ SWAP _SPOOL.FREE-XT @ EXECUTE ;

\ Give a table back through FREE; a throw leaves nothing to undo.
: _SPOOL-FREE-TABLE  ( address pool -- )
    ['] _SPOOL-FREE-BODY CATCH IF 2DROP THEN ;

\ ---------------------------------------------------------------------
\ The table of live cells
\ ---------------------------------------------------------------------

\ The first empty entry, or -1 when the table is full or absent.
: _SPOOL-FREE-SLOT  ( pool -- index )
    DUP _SPOOL.CAPACITY @ 0 ?DO
        I OVER _SPOOL-ENTRY _SPE.FLOW @ 0= IF DROP I UNLOOP EXIT THEN
    LOOP
    DROP -1 ;

\ May the pool keep the table ALLOC gave: a whole span apart from the
\ descriptor, the old table, and every live cell?
: _SPOOL-NEW-TABLE?  ( pool -- flag )
    >R
    R@ _SPOOL.ARG-TABLE @
    R@ _SPOOL.ARG-TABLE-CAP @ STREAMS-EXECUTION-ENTRY-SIZE *
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP R> DROP 0 EXIT THEN
    2DUP R@ _SPOOL-SPAN-METADATA-DISJOINT? 0= IF
        2DROP R> DROP 0 EXIT
    THEN
    R> _SPOOL-SPAN-LIVE-DISJOINT? ;

\ Make the table, or double it; the live entries move with it.
: _SPOOL-GROW-TABLE  ( pool -- status )
    >R
    R@ _SPOOL.CAPACITY @ ?DUP IF 2* ELSE _SPOOL-TABLE-FIRST THEN
    DUP _SPOOL-TABLE-MAX > IF
        DROP R> DROP STREAMS-FLOW-S-CAPACITY EXIT
    THEN
    R@ _SPOOL.ARG-TABLE-CAP !
    R@ _SPOOL.ARG-TABLE-CAP @ STREAMS-EXECUTION-ENTRY-SIZE *
    R@ ['] _SPOOL-ALLOC-BODY CATCH IF
        2DROP R> DROP STREAMS-FLOW-S-NOMEM EXIT
    THEN
    IF DROP R> DROP STREAMS-FLOW-S-NOMEM EXIT THEN
    DUP 0= IF DROP R> DROP STREAMS-FLOW-S-NOMEM EXIT THEN
    R@ _SPOOL.ARG-TABLE !
    R@ _SPOOL-NEW-TABLE? 0= IF
        R@ _SPOOL.ARG-TABLE @ R@ _SPOOL-FREE-TABLE
        R> DROP STREAMS-FLOW-S-INVALID EXIT
    THEN
    R@ _SPOOL.ARG-TABLE @
        R@ _SPOOL.ARG-TABLE-CAP @ STREAMS-EXECUTION-ENTRY-SIZE * 0 FILL
    R@ _SPOOL.ENTRIES @ ?DUP IF
        R@ _SPOOL.ARG-TABLE @
        R@ _SPOOL.CAPACITY @ STREAMS-EXECUTION-ENTRY-SIZE * MOVE
        R@ _SPOOL.ENTRIES @ R@ _SPOOL-FREE-TABLE
    THEN
    R@ _SPOOL.ARG-TABLE @ R@ _SPOOL.ENTRIES !
    R@ _SPOOL.ARG-TABLE-CAP @ R@ _SPOOL.CAPACITY !
    R> DROP STREAMS-FLOW-S-OK ;

\ ---------------------------------------------------------------------
\ Construction, measurement and the end of a pool
\ ---------------------------------------------------------------------

\ A descriptor that is a pool already must be finished first.
: STREAMS-EXECUTION-POOL-INIT
  ( make-xt dispose-xt alloc-xt free-xt context pool -- status )
    DUP 0= IF _SPOOL-DROP6 STREAMS-FLOW-S-INVALID EXIT THEN
    DUP STREAMS-EXECUTION-POOL-SIZE MSPAN-NONWRAPPING? 0= IF
        _SPOOL-DROP6 STREAMS-FLOW-S-INVALID EXIT
    THEN
    DUP _SPOOL-HEADER? IF _SPOOL-DROP6 STREAMS-FLOW-S-BUSY EXIT THEN
    5 PICK 0= 5 PICK 0= OR 4 PICK 0= OR 3 PICK 0= OR IF
        _SPOOL-DROP6 STREAMS-FLOW-S-INVALID EXIT
    THEN
    >R
    R@ STREAMS-EXECUTION-POOL-SIZE 0 FILL
    R@ _SPOOL.CONTEXT !
    R@ _SPOOL.FREE-XT !
    R@ _SPOOL.ALLOC-XT !
    R@ _SPOOL.DISPOSE-XT !
    R@ _SPOOL.MAKE-XT !
    _SPOOL-MAGIC R@ _SPOOL.MAGIC !
    STREAMS-EXECUTION-POOL-SIZE R@ _SPOOL.SIZE !
    _SPOOL-STATE-READY R@ _SPOOL.STATE !
    R> DROP STREAMS-FLOW-S-OK ;

: STREAMS-EXECUTION-POOL-VALID?  ( pool -- flag )
    _SPOOL-DEEP? ;

: STREAMS-EXECUTION-POOL-ACTIVE@  ( pool -- count )
    DUP _SPOOL-OPERATIONAL? 0= IF DROP 0 EXIT THEN
    _SPOOL.ACTIVE @ ;

: STREAMS-EXECUTION-POOL-LEASE-AVAILABLE?  ( pool -- flag )
    DUP _SPOOL-OPERATIONAL? 0= IF DROP 0 EXIT THEN
    _SPOOL.GENERATION @ _SPOOL-CELL-MAX < ;

\ The descriptor, the table, and every live cell as it stands now.
: STREAMS-EXECUTION-POOL-RUNTIME-BYTES@  ( pool -- bytes )
    DUP _SPOOL-OPERATIONAL? 0= IF DROP 0 EXIT THEN
    DUP _SPOOL.CAPACITY @ STREAMS-EXECUTION-ENTRY-SIZE *
        STREAMS-EXECUTION-POOL-SIZE + SWAP
    DUP _SPOOL.CAPACITY @ 0 ?DO
        I OVER _SPOOL-ENTRY _SPE.FLOW @ ?DUP IF
            STREAMS-EXECUTION-FLOW-RUNTIME-BYTES ROT + SWAP
        THEN
    LOOP
    DROP ;

\ Does a span avoid the pool's descriptor and table and every live cell,
\ connectors included?  Callers that place their own memory beside a
\ pool's cells prove it with this.
: STREAMS-EXECUTION-POOL-SPAN-DISJOINT?  ( address length pool -- flag )
    DUP _SPOOL-OPERATIONAL? 0= IF 2DROP DROP 0 EXIT THEN
    2 PICK 2 PICK 2 PICK _SPOOL-SPAN-METADATA-DISJOINT? 0= IF
        2DROP DROP 0 EXIT
    THEN
    _SPOOL-SPAN-LIVE-DISJOINT? ;

\ Give the table back once no cell is live.  The descriptor is cleared
\ and may be initialized again.
: STREAMS-EXECUTION-POOL-FINISH  ( pool -- status )
    DUP _SPOOL-OPERATIONAL? 0= IF DROP STREAMS-FLOW-S-INVALID EXIT THEN
    DUP _SPOOL.BUSY @ IF DROP STREAMS-FLOW-S-BUSY EXIT THEN
    DUP _SPOOL.ACTIVE @ IF DROP STREAMS-FLOW-S-BUSY EXIT THEN
    -1 OVER _SPOOL.BUSY !
    DUP _SPOOL.ENTRIES @ ?DUP IF OVER _SPOOL-FREE-TABLE THEN
    STREAMS-EXECUTION-POOL-SIZE 0 FILL
    STREAMS-FLOW-S-OK ;

\ ---------------------------------------------------------------------
\ Acquisition and exact release
\ ---------------------------------------------------------------------

\ May the pool take a new cell MAKE gave for the asked bytes?
: _SPOOL-MADE-CELL?  ( flow pool -- flag )
    OVER _SPOOL-FLOW-AVAILABLE? 0= IF 2DROP 0 EXIT THEN
    OVER SFLOW.INGRESS-CARRIER STREAMS-PAYLOAD-BUDGET@
        OVER _SPOOL.ARG-INGRESS @ < IF 2DROP 0 EXIT THEN
    OVER SFLOW.EGRESS-CARRIER STREAMS-PAYLOAD-BUDGET@
        OVER _SPOOL.ARG-EGRESS @ < IF 2DROP 0 EXIT THEN
    _SPOOL-FLOW-ISOLATED-CURRENT? ;

: _SPOOL-ACQUIRE-BODY  ( pool -- flow lease status )
    DUP _SPOOL.ARG-LIMIT @ IF
        DUP _SPOOL.ARG-REQUEST @ OVER _SPOOL-REQUEST-COUNT
        OVER _SPOOL.ARG-LIMIT @ >= IF
            STREAMS-FLOW-S-FULL SWAP _SPOOL-ACQUIRE-FAIL EXIT
        THEN
    THEN
    DUP _SPOOL-FREE-SLOT DUP 0< IF
        DROP DUP _SPOOL-GROW-TABLE ?DUP IF
            SWAP _SPOOL-ACQUIRE-FAIL EXIT
        THEN
        DUP _SPOOL-FREE-SLOT
    THEN
    OVER _SPOOL.ARG-ENTRY !
    DUP _SPOOL-MAKE ?DUP IF NIP SWAP _SPOOL-ACQUIRE-FAIL EXIT THEN
    \ A cell that is live already is not new, and is not disposed.
    2DUP SWAP _SPOOL-FLOW-LIVE? IF
        DROP STREAMS-FLOW-S-INVALID SWAP _SPOOL-ACQUIRE-FAIL EXIT
    THEN
    2DUP SWAP _SPOOL-MADE-CELL? 0= IF
        OVER _SPOOL-DISPOSE DROP
        STREAMS-FLOW-S-INVALID SWAP _SPOOL-ACQUIRE-FAIL EXIT
    THEN
    OVER _SPOOL.GENERATION @ 1+ DUP 3 PICK _SPOOL.GENERATION !
    DUP 3 PICK _SPOOL.ARG-REQUEST @ 3 PICK
    5 PICK _SPOOL.ARG-ENTRY @ 6 PICK _SPOOL-ENTRY
    _SPOOL-ENTRY-RECORD
    1 3 PICK _SPOOL.ACTIVE +!
    ROT STREAMS-FLOW-S-OK SWAP _SPOOL-LEAVE ;

\ Make a cell for REQUEST, which declares LIMIT cells in flight (zero
\ for no limit), with carriers for INGRESS and EGRESS bytes.
: STREAMS-EXECUTION-POOL-ACQUIRE
  ( request limit ingress egress pool -- flow lease status )
    DUP _SPOOL-OPERATIONAL? 0= IF
        _SPOOL-DROP5 0 0 STREAMS-FLOW-S-INVALID EXIT
    THEN
    DUP _SPOOL.BUSY @ IF _SPOOL-DROP5 0 0 STREAMS-FLOW-S-BUSY EXIT THEN
    4 PICK 0= 4 PICK 0< OR 3 PICK 0< OR 2 PICK 0< OR IF
        _SPOOL-DROP5 0 0 STREAMS-FLOW-S-INVALID EXIT
    THEN
    DUP _SPOOL.GENERATION @ _SPOOL-CELL-MAX >= IF
        _SPOOL-DROP5 0 0 STREAMS-FLOW-S-CAPACITY EXIT
    THEN
    >R
    -1 R@ _SPOOL.BUSY !
    R@ _SPOOL.ARG-EGRESS !
    R@ _SPOOL.ARG-INGRESS !
    R@ _SPOOL.ARG-LIMIT !
    R@ _SPOOL.ARG-REQUEST !
    R> _SPOOL-ACQUIRE-BODY ;

\ Take back FLOW under LEASE once it is idle, and hand it to DISPOSE.
: STREAMS-EXECUTION-POOL-RELEASE  ( flow lease pool -- status )
    DUP _SPOOL-OPERATIONAL? 0= IF
        DROP 2DROP STREAMS-FLOW-S-INVALID EXIT
    THEN
    DUP _SPOOL.BUSY @ IF DROP 2DROP STREAMS-FLOW-S-BUSY EXIT THEN
    OVER 0> 0= IF DROP 2DROP STREAMS-FLOW-S-STALE EXIT THEN
    2 PICK 0= IF DROP 2DROP STREAMS-FLOW-S-STALE EXIT THEN
    >R
    OVER R@ _SPOOL-FLOW-ENTRY DUP 0= IF
        DROP 2DROP R> DROP STREAMS-FLOW-S-STALE EXIT
    THEN
    DUP _SPE.LEASE @ ROT <> IF
        2DROP R> DROP STREAMS-FLOW-S-STALE EXIT
    THEN
    OVER R@ _SPOOL-FLOW-ISOLATED-CURRENT? 0= IF
        2DROP R> DROP STREAMS-FLOW-S-INVALID EXIT
    THEN
    OVER SFLOW.BUSY @ IF 2DROP R> DROP STREAMS-FLOW-S-BUSY EXIT THEN
    OVER SFLOW.STATE @ STREAMS-FLOW-STATE-IDLE <> IF
        2DROP R> DROP STREAMS-FLOW-S-BUSY EXIT
    THEN
    -1 R@ _SPOOL.BUSY !
    STREAMS-EXECUTION-ENTRY-SIZE 0 FILL
    -1 R@ _SPOOL.ACTIVE +!
    R@ _SPOOL-DISPOSE IF STREAMS-FLOW-S-CLEANUP ELSE STREAMS-FLOW-S-OK THEN
    R> _SPOOL-LEAVE ;
