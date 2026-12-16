\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ heap-cell.f - Streams execution cells made from the heap
\ =====================================================================
\ An execution pool asks its caller to make each cell.  This module makes
\ one from a caller-owned template: the connectors, transform, timeout,
\ revision, output media and flow identity that every cell made from it
\ shares, with an optional most each way that one transfer may ask for
\ (zero lets memory decide).
\
\ STREAMS-HEAP-CELL-MAKE ( ingress egress template -- flow status ) takes
\ one heap block for the flow, its two carrier descriptors and segment
\ tables, a first segment each way, and an operation span as large as the
\ larger of the two connectors' declared operation sizes.  Each carrier
\ grows from its first segment through ALLOCATE up to the bytes asked for
\ that way.  A request past the template's most is refused CAPACITY, and a
\ refused ALLOCATE is NOMEM.  STREAMS-HEAP-CELL-DISPOSE ( flow -- error )
\ wipes and frees what the carriers grew, then wipes and frees the block.
\
\ STREAMS-HEAP-CELL-POOL-DISPOSE, STREAMS-HEAP-CELL-ALLOC and
\ STREAMS-HEAP-CELL-FREE are an execution pool's DISPOSE, ALLOC and FREE
\ callbacks over this heap; a composition's own MAKE maps the request it
\ is given to a template and calls STREAMS-HEAP-CELL-MAKE.
\ =====================================================================

PROVIDED akashic-streams-heap-cell

REQUIRE flow-core.f

0x5348434C54504C54 CONSTANT _SHC-MAGIC  \ "SHCLTPLT"

\ Each carrier's segment table holds 32 entries.  Segments that double
\ from 4 KiB reach 16 TiB in 32 steps, more memory than the machine has,
\ so the count bounds nothing.
32 CONSTANT _SHC-TABLE-ENTRIES

\ ---------------------------------------------------------------------
\ Caller-owned template
\ ---------------------------------------------------------------------

  0 CONSTANT _SHCT-MAGIC
  8 CONSTANT _SHCT-INPUT-CONNECTOR
 16 CONSTANT _SHCT-OUTPUT-CONNECTOR
 24 CONSTANT _SHCT-TRANSFORM-XT
 32 CONSTANT _SHCT-TRANSFORM-CONTEXT
 40 CONSTANT _SHCT-TIMEOUT-MS
 48 CONSTANT _SHCT-REVISION
 56 CONSTANT _SHCT-OUTPUT-MEDIA
 64 CONSTANT _SHCT-MAX-INGRESS
 72 CONSTANT _SHCT-MAX-EGRESS
 80 CONSTANT _SHCT-FLOW-ID
_SHCT-FLOW-ID RID-SIZE + CONSTANT STREAMS-HEAP-CELL-TEMPLATE-SIZE

: SHCT.INPUT-CONNECTOR    ( template -- a ) _SHCT-INPUT-CONNECTOR + ;
: SHCT.OUTPUT-CONNECTOR   ( template -- a ) _SHCT-OUTPUT-CONNECTOR + ;
: SHCT.TRANSFORM-XT       ( template -- a ) _SHCT-TRANSFORM-XT + ;
: SHCT.TRANSFORM-CONTEXT  ( template -- a ) _SHCT-TRANSFORM-CONTEXT + ;
: SHCT.TIMEOUT-MS         ( template -- a ) _SHCT-TIMEOUT-MS + ;
: SHCT.REVISION           ( template -- a ) _SHCT-REVISION + ;
: SHCT.OUTPUT-MEDIA       ( template -- a ) _SHCT-OUTPUT-MEDIA + ;
: SHCT.MAX-INGRESS        ( template -- a ) _SHCT-MAX-INGRESS + ;
: SHCT.MAX-EGRESS         ( template -- a ) _SHCT-MAX-EGRESS + ;
: SHCT.FLOW-ID            ( template -- rid ) _SHCT-FLOW-ID + ;

\ Clear a template and mark it one; the caller fills its fields.
: STREAMS-HEAP-CELL-TEMPLATE-INIT  ( template -- )
    DUP STREAMS-HEAP-CELL-TEMPLATE-SIZE 0 FILL
    _SHC-MAGIC SWAP ! ;

: _SHC-TEMPLATE?  ( template -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP STREAMS-HEAP-CELL-TEMPLATE-SIZE MSPAN-NONWRAPPING? 0= IF
        DROP 0 EXIT
    THEN
    DUP @ _SHC-MAGIC <> IF DROP 0 EXIT THEN
    DUP SHCT.INPUT-CONNECTOR @ STREAMS-CONNECTOR-VALID? 0= IF
        DROP 0 EXIT
    THEN
    DUP SHCT.OUTPUT-CONNECTOR @ STREAMS-CONNECTOR-VALID? 0= IF
        DROP 0 EXIT
    THEN
    DUP SHCT.TRANSFORM-XT @ 0= IF DROP 0 EXIT THEN
    DUP SHCT.MAX-INGRESS @ 0< IF DROP 0 EXIT THEN
    SHCT.MAX-EGRESS @ 0< 0= ;

\ ---------------------------------------------------------------------
\ A cell's block: the flow first, so the flow's address is the block's
\ ---------------------------------------------------------------------

STREAMS-FLOW-SIZE CONSTANT _SHC-INGRESS-O
_SHC-INGRESS-O STREAMS-PAYLOAD-SIZE + CONSTANT _SHC-EGRESS-O
_SHC-EGRESS-O STREAMS-PAYLOAD-SIZE + CONSTANT _SHC-IN-TABLE-O
_SHC-TABLE-ENTRIES STREAMS-PAYLOAD-SEGMENT-SIZE * CONSTANT _SHC-TABLE-BYTES
_SHC-IN-TABLE-O _SHC-TABLE-BYTES + CONSTANT _SHC-OUT-TABLE-O
_SHC-OUT-TABLE-O _SHC-TABLE-BYTES + CONSTANT _SHC-IN-BYTES-O
_SHC-IN-BYTES-O STREAMS-RUNTIME-SEGMENT-BYTES + CONSTANT _SHC-OUT-BYTES-O
_SHC-OUT-BYTES-O STREAMS-RUNTIME-SEGMENT-BYTES + CONSTANT _SHC-OPERATION-O

\ The larger of the two connectors' operation sizes, at least one byte.
: _SHC-OP-BYTES  ( template -- bytes )
    DUP SHCT.INPUT-CONNECTOR @ SCON.OP-SIZE @
    SWAP SHCT.OUTPUT-CONNECTOR @ SCON.OP-SIZE @ MAX 1 MAX ;

\ ---------------------------------------------------------------------
\ The heap as an execution pool's memory
\ ---------------------------------------------------------------------

\ ALLOC and FREE for a pool's table, and GROW for a cell's carriers.
: STREAMS-HEAP-CELL-ALLOC  ( bytes context -- address status )
    DROP ALLOCATE ;

: STREAMS-HEAP-CELL-FREE  ( address context -- )
    DROP FREE ;

\ Wipe and free the segments a carrier grew past its first.
: STREAMS-HEAP-CELL-FREE-GROWN  ( carrier -- )
    DUP SPAY.SEGMENTS @ 0= IF DROP EXIT THEN
    DUP SPAY.SEGMENT-N @ 1 ?DO
        I OVER SPAY.SEGMENTS @ SWAP STREAMS-PAYLOAD-SEGMENT-SIZE * +
        DUP SPSEG.DATA @ SWAP SPSEG.CAPACITY @ 2DUP 0 FILL DROP FREE
    LOOP
    DROP ;

\ ---------------------------------------------------------------------
\ Making and disposing of a cell
\ ---------------------------------------------------------------------

\ Bind CARRIER to its first segment at BYTES, recorded in TABLE, growing
\ through the heap to BUDGET bytes.
: _SHC-CARRIER  ( bytes table budget carrier -- flag )
    3 PICK STREAMS-RUNTIME-SEGMENT-BYTES 4 PICK
    STREAMS-PAYLOAD-SEGMENT-INIT STREAMS-PAYLOAD-S-OK <> IF
        2DROP 2DROP 0 EXIT
    THEN
    2 PICK 1 1 STREAMS-PAYLOAD-F-WIPE 0 0 6 PICK
    STREAMS-PAYLOAD-INIT STREAMS-PAYLOAD-S-OK <> IF
        2DROP 2DROP 0 EXIT
    THEN
    ['] STREAMS-HEAP-CELL-ALLOC 0 3 PICK _SHC-TABLE-ENTRIES 4 PICK
    STREAMS-PAYLOAD-GROWTH! STREAMS-PAYLOAD-S-OK =
    NIP NIP NIP NIP ;

\ Configure the flow at the start of BLOCK from TEMPLATE and seal it.
: _SHC-FLOW  ( template block -- flag )
    DUP STREAMS-FLOW-INIT STREAMS-FLOW-S-OK <> IF 2DROP 0 EXIT THEN
    DUP _SHC-INGRESS-O + OVER _SHC-EGRESS-O +
    2 PICK _SHC-OPERATION-O + 4 PICK _SHC-OP-BYTES
    4 PICK STREAMS-FLOW-WORKSPACE! STREAMS-FLOW-S-OK <> IF
        2DROP 0 EXIT
    THEN
    OVER SHCT.FLOW-ID OVER SFLOW.ID RID-COPY
    OVER SHCT.REVISION @ OVER SFLOW.REVISION !
    OVER SHCT.TIMEOUT-MS @ OVER SFLOW.TIMEOUT-MS !
    OVER SHCT.INPUT-CONNECTOR @ OVER SFLOW.INPUT-CONNECTOR !
    OVER SHCT.OUTPUT-CONNECTOR @ OVER SFLOW.OUTPUT-CONNECTOR !
    OVER SHCT.TRANSFORM-XT @ OVER SFLOW.TRANSFORM-XT !
    OVER SHCT.TRANSFORM-CONTEXT @ OVER SFLOW.TRANSFORM-CONTEXT !
    OVER SHCT.OUTPUT-MEDIA @ OVER SFLOW.OUTPUT-MEDIA !
    NIP STREAMS-FLOW-SEAL STREAMS-FLOW-S-OK = ;

\ Make a sealed, idle cell from TEMPLATE whose carriers can hold INGRESS
\ and EGRESS bytes.
: STREAMS-HEAP-CELL-MAKE  ( ingress egress template -- flow status )
    DUP _SHC-TEMPLATE? 0= IF
        DROP 2DROP 0 STREAMS-FLOW-S-INVALID EXIT
    THEN
    2 PICK 0< 2 PICK 0< OR IF
        DROP 2DROP 0 STREAMS-FLOW-S-INVALID EXIT
    THEN
    DUP SHCT.MAX-INGRESS @ ?DUP IF
        3 PICK < IF DROP 2DROP 0 STREAMS-FLOW-S-CAPACITY EXIT THEN
    THEN
    DUP SHCT.MAX-EGRESS @ ?DUP IF
        2 PICK < IF DROP 2DROP 0 STREAMS-FLOW-S-CAPACITY EXIT THEN
    THEN
    >R
    R@ _SHC-OP-BYTES _SHC-OPERATION-O + ALLOCATE IF
        DROP 2DROP R> DROP 0 STREAMS-FLOW-S-NOMEM EXIT
    THEN
    DUP R@ _SHC-OP-BYTES _SHC-OPERATION-O + 0 FILL
    DUP _SHC-IN-BYTES-O + OVER _SHC-IN-TABLE-O +
    4 PICK STREAMS-RUNTIME-SEGMENT-BYTES MAX
    3 PICK _SHC-INGRESS-O + _SHC-CARRIER 0= IF
        FREE 2DROP R> DROP 0 STREAMS-FLOW-S-INVALID EXIT
    THEN
    DUP _SHC-OUT-BYTES-O + OVER _SHC-OUT-TABLE-O +
    3 PICK STREAMS-RUNTIME-SEGMENT-BYTES MAX
    3 PICK _SHC-EGRESS-O + _SHC-CARRIER 0= IF
        FREE 2DROP R> DROP 0 STREAMS-FLOW-S-INVALID EXIT
    THEN
    R@ OVER _SHC-FLOW 0= IF
        FREE 2DROP R> DROP 0 STREAMS-FLOW-S-INVALID EXIT
    THEN
    NIP NIP R> DROP STREAMS-FLOW-S-OK ;

\ Wipe and free a cell STREAMS-HEAP-CELL-MAKE made, with whatever its
\ carriers grew.
: STREAMS-HEAP-CELL-DISPOSE  ( flow -- error )
    DUP 0= IF DROP -1 EXIT THEN
    DUP _SHC-INGRESS-O + STREAMS-HEAP-CELL-FREE-GROWN
    DUP _SHC-EGRESS-O + STREAMS-HEAP-CELL-FREE-GROWN
    DUP DUP SFLOW.OPERATION-CAPACITY 0 MAX _SHC-OPERATION-O + 0 FILL
    FREE 0 ;

: STREAMS-HEAP-CELL-POOL-DISPOSE  ( flow context -- error )
    DROP STREAMS-HEAP-CELL-DISPOSE ;
