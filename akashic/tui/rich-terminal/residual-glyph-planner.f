\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  residual-glyph-planner.f -- claimed-cell residual GLYPH_RUN plans
\ =====================================================================
\
\  Builds one caller-bounded, row-major GLYPH_RUN plan from the ordinary
\  final screen.  Accepted semantic rectangles arrive as pointer-free RUCL
\  claims.  A single claim pass validates them and schedules row events;
\  row-local difference counts then exclude the union of overlapping opaque
\  claims.  Paired projection keeps a second count for the menu-claim prefix:
\  a menu-covered, nonopaque cell reads preserved residue; unclaimed cells
\  read BACK.  Each emitted cell is read once inside one scoped, read-only
\  screen borrow.  A signed logical root remains intact in the neutral
\  plan while scanning, claim events, and plane reads use only its canonical
\  physical clip (or its implicit intersection with the surface).
\
\  Equal raw CELL style is coalesced until a claim, row, style, or negotiated
\  UTF-8 byte boundary, or where the next cell's character would join the
\  run's last one (APT-1-TEXT Section 3).  A run's text is its cells'
\  characters in order, whole clusters included; a wide character's
\  continuation cell adds a column but no text, and a wide character cut
\  from its other half shows a space.  Text is copied into a caller arena and
\  paired with a pointer-free offset/length reference.  The RTE plan header is published
\  only after the entire scan succeeds, and remains zero when no run exists.
\  No facade, transport, lifecycle, allocation, or application API is called.
\
\  Public build API:
\    RGRP-BUILD
\      ( request -- run-count text-used aligned-text max-run-text
\                    last-object status )
\    RGRP-BUILD-FROM-PLANE
\      ( cells-a cols rows request -- run-count text-used aligned-text
\                    max-run-text last-object status )
\      Uses a plane already held by a caller's read-only screen borrow.
\
\    RGRP-BUILD-PAIRED
\      ( menu-claims request -- same six results )
\    RGRP-BUILD-PAIRED-FROM-PLANES
\      ( back-a residue-a cols rows menu-claims request -- same six results )
\      Prefix menu claims select preserved residue; subsequent opaque claims
\      exclude cells.  Unclaimed cells use BACK.  Paired difference scratch
\      requires sixteen bytes per clipped column, including the end marker.
\
\    _RGRP-BUILD-PAIRED-WITH-REFERENCE
\      ( back-a residue-a cols rows menu-claims reference request -- same )
\      The authorized paired peer that may take runs from a reference plan
\      of the same planes instead of reading their cells again (see
\      "Reference plan" below).
\
\  Prefix: RGRP- (contract), _RGRP- (implementation)

PROVIDED akashic-tui-rterm-residual-glyph-planner

REQUIRE uidl-claim-ledger.f
REQUIRE engine.f
REQUIRE ../screen.f
REQUIRE ../color.f
REQUIRE ../../utils/memory-span.f
REQUIRE ../check-mode.f

0 CONSTANT RGRP-S-OK
1 CONSTANT RGRP-S-CAPACITY
2 CONSTANT RGRP-S-UNREPRESENTABLE
3 CONSTANT RGRP-S-INVALID

: RGRP-STATUS-VALID?  ( status -- flag )  4 U< ;

\ Exact 35-cell request.  Every bank is independently caller-sized.
\
\   +0   owner                 +144 RUCL claim address
\   +8   owner generation      +152 RUCL claim bytes
\   +16  surface columns       +160 row-head address
\   +24  surface rows          +168 row-head bytes
\   +32  region ID             +176 event address
\   +40  region x              +184 event bytes
\   +48  region y              +192 difference address
\   +56  region columns        +200 difference bytes
\   +64  region rows           +208 RTE plan address
\   +72  clip x                +216 RTE plan bytes
\   +80  clip y                +224 plan-item address
\   +88  clip columns          +232 plan-item bytes
\   +96  clip rows             +240 text-ref address
\   +104 region z              +248 text-ref bytes
\   +112 region flags          +256 copied-text address
\   +120 residual object z     +264 copied-text bytes
\   +128 first object ID       +272 reserved zero
\   +136 max run text bytes

: _RGRP-Q.OWNER       ( q -- a )        ;
: _RGRP-Q.OWNER-GEN   ( q -- a )    8 + ;
: _RGRP-Q.SURFACE-W   ( q -- a )   16 + ;
: _RGRP-Q.SURFACE-H   ( q -- a )   24 + ;
: _RGRP-Q.REGION-ID   ( q -- a )   32 + ;
: _RGRP-Q.REGION-X    ( q -- a )   40 + ;
: _RGRP-Q.REGION-Y    ( q -- a )   48 + ;
: _RGRP-Q.REGION-W    ( q -- a )   56 + ;
: _RGRP-Q.REGION-H    ( q -- a )   64 + ;
: _RGRP-Q.CLIP-X      ( q -- a )   72 + ;
: _RGRP-Q.CLIP-Y      ( q -- a )   80 + ;
: _RGRP-Q.CLIP-W      ( q -- a )   88 + ;
: _RGRP-Q.CLIP-H      ( q -- a )   96 + ;
: _RGRP-Q.REGION-Z    ( q -- a )  104 + ;
: _RGRP-Q.REGION-F    ( q -- a )  112 + ;
: _RGRP-Q.OBJECT-Z    ( q -- a )  120 + ;
: _RGRP-Q.FIRST-ID    ( q -- a )  128 + ;
: _RGRP-Q.MAX-RUN-U   ( q -- a )  136 + ;
: _RGRP-Q.CLAIMS-A    ( q -- a )  144 + ;
: _RGRP-Q.CLAIMS-U    ( q -- a )  152 + ;
: _RGRP-Q.HEADS-A     ( q -- a )  160 + ;
: _RGRP-Q.HEADS-U     ( q -- a )  168 + ;
: _RGRP-Q.EVENTS-A    ( q -- a )  176 + ;
: _RGRP-Q.EVENTS-U    ( q -- a )  184 + ;
: _RGRP-Q.DIFF-A      ( q -- a )  192 + ;
: _RGRP-Q.DIFF-U      ( q -- a )  200 + ;
: _RGRP-Q.PLAN-A      ( q -- a )  208 + ;
: _RGRP-Q.PLAN-U      ( q -- a )  216 + ;
: _RGRP-Q.ITEMS-A     ( q -- a )  224 + ;
: _RGRP-Q.ITEMS-U     ( q -- a )  232 + ;
: _RGRP-Q.REFS-A      ( q -- a )  240 + ;
: _RGRP-Q.REFS-U      ( q -- a )  248 + ;
: _RGRP-Q.TEXT-A      ( q -- a )  256 + ;
: _RGRP-Q.TEXT-U      ( q -- a )  264 + ;
: _RGRP-Q.RESERVED    ( q -- a )  272 + ;

280 CONSTANT RGRP-REQUEST-SIZE

: RGRP-REQUEST-BYTES  ( -- bytes )  RGRP-REQUEST-SIZE ;
: RGRP-REQUEST-CLEAR  ( request -- )  RGRP-REQUEST-SIZE 0 FILL ;

: RGRP-REQUEST-IDENTITY!
    ( owner owner-generation region-id first-object-id request -- )
    >R
    R@ _RGRP-Q.FIRST-ID ! R@ _RGRP-Q.REGION-ID !
    R@ _RGRP-Q.OWNER-GEN ! R> _RGRP-Q.OWNER ! ;

: RGRP-REQUEST-REGION!
    ( surface-cols surface-rows x y cols rows clip-x clip-y clip-cols clip-rows z flags object-z request -- )
    >R
    R@ _RGRP-Q.OBJECT-Z ! R@ _RGRP-Q.REGION-F !
    R@ _RGRP-Q.REGION-Z ! R@ _RGRP-Q.CLIP-H !
    R@ _RGRP-Q.CLIP-W ! R@ _RGRP-Q.CLIP-Y !
    R@ _RGRP-Q.CLIP-X ! R@ _RGRP-Q.REGION-H !
    R@ _RGRP-Q.REGION-W ! R@ _RGRP-Q.REGION-Y !
    R@ _RGRP-Q.REGION-X ! R@ _RGRP-Q.SURFACE-H !
    R> _RGRP-Q.SURFACE-W ! ;

: RGRP-REQUEST-LIMIT!  ( max-run-text-bytes request -- )
    _RGRP-Q.MAX-RUN-U ! ;

: RGRP-REQUEST-CLAIMS!  ( claims-a claims-u request -- )
    >R R@ _RGRP-Q.CLAIMS-U ! R> _RGRP-Q.CLAIMS-A ! ;

: RGRP-REQUEST-WORK!
    ( heads-a heads-u events-a events-u difference-a difference-u request -- )
    >R
    R@ _RGRP-Q.DIFF-U ! R@ _RGRP-Q.DIFF-A !
    R@ _RGRP-Q.EVENTS-U ! R@ _RGRP-Q.EVENTS-A !
    R@ _RGRP-Q.HEADS-U ! R> _RGRP-Q.HEADS-A ! ;

: RGRP-REQUEST-OUTPUT!
    ( plan-a plan-u items-a items-u refs-a refs-u text-a text-u request -- )
    >R
    R@ _RGRP-Q.TEXT-U ! R@ _RGRP-Q.TEXT-A !
    R@ _RGRP-Q.REFS-U ! R@ _RGRP-Q.REFS-A !
    R@ _RGRP-Q.ITEMS-U ! R@ _RGRP-Q.ITEMS-A !
    R@ _RGRP-Q.PLAN-U ! R> _RGRP-Q.PLAN-A ! ;

\ A reference plan: the residual runs of whole surface rows, in surface
\ coordinates, as another build of this planner made them.
\
\   +0   items address         +24  text address
\   +8   item count            +32  text bytes
\   +16  text-ref address      +40  max run text bytes
: _RGRP-RF.ITEMS-A    ( reference -- a )      ;
: _RGRP-RF.COUNT      ( reference -- a )  8 + ;
: _RGRP-RF.REFS-A     ( reference -- a ) 16 + ;
: _RGRP-RF.TEXT-A     ( reference -- a ) 24 + ;
: _RGRP-RF.TEXT-U     ( reference -- a ) 32 + ;
: _RGRP-RF.MAX-RUN-U  ( reference -- a ) 40 + ;

48 CONSTANT RGRP-REFERENCE-SIZE

: RGRP-REFERENCE!
    ( items-a count refs-a text-a text-u max-run-text-bytes reference -- )
    >R
    R@ _RGRP-RF.MAX-RUN-U ! R@ _RGRP-RF.TEXT-U !
    R@ _RGRP-RF.TEXT-A ! R@ _RGRP-RF.REFS-A !
    R@ _RGRP-RF.COUNT ! R> _RGRP-RF.ITEMS-A ! ;

\ Pointer-free copied-text references parallel the plan-item bank.
: _RGRP-T.OFFSET  ( ref -- a )      ;
: _RGRP-T.BYTES   ( ref -- a )  8 + ;

16 CONSTANT RGRP-TEXT-REF-SIZE

: RGRP-TEXT-REF-BYTES  ( -- bytes )  RGRP-TEXT-REF-SIZE ;
: RGRP-TEXT-REF-OFFSET@  ( ref -- offset )  _RGRP-T.OFFSET @ ;
: RGRP-TEXT-REF-LENGTH@  ( ref -- bytes )   _RGRP-T.BYTES @ ;

\ Row heads and events are pointer-free scratch.  Zero means no event; stored
\ indices are biased by one.  An event names its source claim and applies a
\ signed +1/-1 interval delta at the row containing that event.
8 CONSTANT RGRP-ROW-HEAD-SIZE

: _RGRP-E.NEXT       ( event -- a )       ;
: _RGRP-E.CLAIM      ( event -- a )   8 + ;
: _RGRP-E.DELTA      ( event -- a )  16 + ;

24 CONSTANT RGRP-EVENT-SIZE
8 CONSTANT RGRP-DIFFERENCE-SIZE
16 CONSTANT RGRP-PAIRED-DIFFERENCE-SIZE

: RGRP-ROW-HEAD-BYTES  ( -- bytes )  RGRP-ROW-HEAD-SIZE ;
: RGRP-EVENT-BYTES     ( -- bytes )  RGRP-EVENT-SIZE ;
: RGRP-DIFFERENCE-BYTES  ( -- bytes )  RGRP-DIFFERENCE-SIZE ;
: RGRP-PAIRED-DIFFERENCE-BYTES  ( -- bytes )
    RGRP-PAIRED-DIFFERENCE-SIZE ;

\ Local read-only view of the RUCL record contract.
: _RGRP-C.ATTACHMENT  ( claim -- a )       ;
: _RGRP-C.GENERATION  ( claim -- a )   8 + ;
: _RGRP-C.SOURCE      ( claim -- a )  16 + ;
: _RGRP-C.INDEX       ( claim -- a )  24 + ;
: _RGRP-C.SUBKEY      ( claim -- a )  32 + ;
: _RGRP-C.Z           ( claim -- a )  40 + ;
: _RGRP-C.ROW0        ( claim -- a )  48 + ;
: _RGRP-C.COL0        ( claim -- a )  56 + ;
: _RGRP-C.ROW1        ( claim -- a )  64 + ;
: _RGRP-C.COL1        ( claim -- a )  72 + ;

0x01FF CONSTANT _RGRP-CELL-ATTR-MASK
0x006F CONSTANT _RGRP-RICH-ATTR-MASK
0xFFFFFFFF CONSTANT _RGRP-U32-MAX
2147483647 CONSTANT _RGRP-I32-MAX
-2147483648 CONSTANT _RGRP-I32-MIN

CREATE _RGRP-OWNED-START

VARIABLE _RGRP-Q
VARIABLE _RGRP-OWNER
VARIABLE _RGRP-OWNER-GEN
VARIABLE _RGRP-SURFACE-W
VARIABLE _RGRP-SURFACE-H
VARIABLE _RGRP-REGION-ID
VARIABLE _RGRP-REGION-X
VARIABLE _RGRP-REGION-Y
VARIABLE _RGRP-REGION-W
VARIABLE _RGRP-REGION-H
VARIABLE _RGRP-CLIP-X
VARIABLE _RGRP-CLIP-Y
VARIABLE _RGRP-CLIP-W
VARIABLE _RGRP-CLIP-H
VARIABLE _RGRP-REGION-Z
VARIABLE _RGRP-REGION-F
VARIABLE _RGRP-OBJECT-Z
VARIABLE _RGRP-FIRST-ID
VARIABLE _RGRP-MAX-RUN-U
VARIABLE _RGRP-CLAIMS-A
VARIABLE _RGRP-CLAIMS-U
VARIABLE _RGRP-HEADS-A
VARIABLE _RGRP-HEADS-U
VARIABLE _RGRP-EVENTS-A
VARIABLE _RGRP-EVENTS-U
VARIABLE _RGRP-DIFF-A
VARIABLE _RGRP-DIFF-U
VARIABLE _RGRP-PLAN-A
VARIABLE _RGRP-PLAN-U
VARIABLE _RGRP-ITEMS-A
VARIABLE _RGRP-ITEMS-U
VARIABLE _RGRP-REFS-A
VARIABLE _RGRP-REFS-U
VARIABLE _RGRP-TEXT-A
VARIABLE _RGRP-TEXT-U
VARIABLE _RGRP-PLANE-A
VARIABLE _RGRP-PLANE-W
VARIABLE _RGRP-PLANE-H
VARIABLE _RGRP-PLANE-U
VARIABLE _RGRP-PLANE-CHECK-A
VARIABLE _RGRP-PAIRED
VARIABLE _RGRP-MENU-CLAIMS
VARIABLE _RGRP-RESIDUE-A
VARIABLE _RGRP-REFERENCE     \ the reference descriptor, or 0
VARIABLE _RGRP-RP-ITEMS-A
VARIABLE _RGRP-RP-COUNT
VARIABLE _RGRP-RP-REFS-A
VARIABLE _RGRP-RP-TEXT-A
VARIABLE _RGRP-RP-TEXT-U

VARIABLE _RGRP-REGION-COL-END
VARIABLE _RGRP-REGION-ROW-END
VARIABLE _RGRP-CLIP-COL-END
VARIABLE _RGRP-CLIP-ROW-END
VARIABLE _RGRP-SCAN-X
VARIABLE _RGRP-SCAN-Y
VARIABLE _RGRP-SCAN-W
VARIABLE _RGRP-SCAN-H
VARIABLE _RGRP-SCAN-COL-END
VARIABLE _RGRP-SCAN-ROW-END
VARIABLE _RGRP-CLAIM-COUNT
VARIABLE _RGRP-HEAD-CAP
VARIABLE _RGRP-EVENT-CAP
VARIABLE _RGRP-DIFF-CAP
VARIABLE _RGRP-DIFF-STRIDE
VARIABLE _RGRP-ITEM-CAP
VARIABLE _RGRP-REF-CAP
VARIABLE _RGRP-RANGES-VALID
VARIABLE _RGRP-SCREEN-AUTHORIZED
VARIABLE _RGRP-STATUS
VARIABLE _RGRP-OWNED-LIMIT

: _RGRP-ALIGNED?  ( a -- flag )  7 AND 0= ;

: _RGRP-SPAN?  ( a u -- flag )
    OVER 0<> OVER 0> AND 0= IF 2DROP 0 EXIT THEN
    OVER _RGRP-ALIGNED? 0= IF 2DROP 0 EXIT THEN
    MSPAN-NONWRAPPING? ;

: _RGRP-OPTIONAL-SPAN?  ( a u -- flag )
    DUP 0< IF 2DROP 0 EXIT THEN
    DUP 0= IF DROP 0= EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    OVER _RGRP-ALIGNED? 0= IF 2DROP 0 EXIT THEN
    MSPAN-NONWRAPPING? ;

: _RGRP-OPTIONAL-BYTES?  ( a u -- flag )
    DUP 0< IF 2DROP 0 EXIT THEN
    DUP 0= IF DROP 0= EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    MSPAN-NONWRAPPING? ;

: _RGRP-PAIR-DISJOINT?  ( a u b v -- flag )
    MSPAN-OVERLAP? 0= ;

: _RGRP-OWNED-DISJOINT?  ( a u -- flag )
    DUP 0= IF 2DROP -1 EXIT THEN
    _RGRP-OWNED-LIMIT @ DUP _RGRP-OWNED-START U< IF
        DROP 2DROP 0 EXIT
    THEN
    _RGRP-OWNED-START - >R
    2DUP _RGRP-OWNED-START R> MSPAN-OVERLAP? 0= NIP NIP ;

: _RGRP-U32?  ( u -- flag )
    DUP 0< IF DROP 0 EXIT THEN _RGRP-U32-MAX U> 0= ;

: _RGRP-I32?  ( n -- flag )
    DUP _RGRP-I32-MIN < IF DROP 0 EXIT THEN
    _RGRP-I32-MAX > 0= ;

: _RGRP-UADD?  ( a b -- sum flag )
    OVER + DUP ROT U< 0= ;

: _RGRP-UMUL?  ( a b -- product flag )
    UM* DUP IF 2DROP 0 0 EXIT THEN DROP -1 ;

: _RGRP-PLANE-SPAN?  ( -- flag )
    _RGRP-PLANE-A @ DUP 0= SWAP 7 AND OR IF 0 EXIT THEN
    _RGRP-PLANE-W @ DUP 0> SWAP _RGRP-U32? AND 0= IF 0 EXIT THEN
    _RGRP-PLANE-H @ DUP 0> SWAP _RGRP-U32? AND 0= IF 0 EXIT THEN
    _RGRP-PLANE-W @ _RGRP-PLANE-H @ _RGRP-UMUL?
        0= IF DROP 0 EXIT THEN
    8 _RGRP-UMUL? 0= IF DROP 0 EXIT THEN
    DUP _RGRP-PLANE-U !
    _RGRP-PLANE-A @ SWAP MSPAN-NONWRAPPING? ;

: _RGRP-SET-CAPACITY  ( -- )
    _RGRP-STATUS @ RGRP-S-OK = IF RGRP-S-CAPACITY _RGRP-STATUS ! THEN ;

: _RGRP-SET-UNREPRESENTABLE  ( -- )
    _RGRP-STATUS @ RGRP-S-OK = IF
        RGRP-S-UNREPRESENTABLE _RGRP-STATUS !
    THEN ;

: _RGRP-SET-INVALID  ( -- )  RGRP-S-INVALID _RGRP-STATUS ! ;

: _RGRP-LOAD-REQUEST  ( -- )
    _RGRP-Q @ DUP _RGRP-Q.OWNER @ _RGRP-OWNER !
    DUP _RGRP-Q.OWNER-GEN @ _RGRP-OWNER-GEN !
    DUP _RGRP-Q.SURFACE-W @ _RGRP-SURFACE-W !
    DUP _RGRP-Q.SURFACE-H @ _RGRP-SURFACE-H !
    DUP _RGRP-Q.REGION-ID @ _RGRP-REGION-ID !
    DUP _RGRP-Q.REGION-X @ _RGRP-REGION-X !
    DUP _RGRP-Q.REGION-Y @ _RGRP-REGION-Y !
    DUP _RGRP-Q.REGION-W @ _RGRP-REGION-W !
    DUP _RGRP-Q.REGION-H @ _RGRP-REGION-H !
    DUP _RGRP-Q.CLIP-X @ _RGRP-CLIP-X !
    DUP _RGRP-Q.CLIP-Y @ _RGRP-CLIP-Y !
    DUP _RGRP-Q.CLIP-W @ _RGRP-CLIP-W !
    DUP _RGRP-Q.CLIP-H @ _RGRP-CLIP-H !
    DUP _RGRP-Q.REGION-Z @ _RGRP-REGION-Z !
    DUP _RGRP-Q.REGION-F @ _RGRP-REGION-F !
    DUP _RGRP-Q.OBJECT-Z @ _RGRP-OBJECT-Z !
    DUP _RGRP-Q.FIRST-ID @ _RGRP-FIRST-ID !
    DUP _RGRP-Q.MAX-RUN-U @ _RGRP-MAX-RUN-U !
    DUP _RGRP-Q.CLAIMS-A @ _RGRP-CLAIMS-A !
    DUP _RGRP-Q.CLAIMS-U @ _RGRP-CLAIMS-U !
    DUP _RGRP-Q.HEADS-A @ _RGRP-HEADS-A !
    DUP _RGRP-Q.HEADS-U @ _RGRP-HEADS-U !
    DUP _RGRP-Q.EVENTS-A @ _RGRP-EVENTS-A !
    DUP _RGRP-Q.EVENTS-U @ _RGRP-EVENTS-U !
    DUP _RGRP-Q.DIFF-A @ _RGRP-DIFF-A !
    DUP _RGRP-Q.DIFF-U @ _RGRP-DIFF-U !
    DUP _RGRP-Q.PLAN-A @ _RGRP-PLAN-A !
    DUP _RGRP-Q.PLAN-U @ _RGRP-PLAN-U !
    DUP _RGRP-Q.ITEMS-A @ _RGRP-ITEMS-A !
    DUP _RGRP-Q.ITEMS-U @ _RGRP-ITEMS-U !
    DUP _RGRP-Q.REFS-A @ _RGRP-REFS-A !
    DUP _RGRP-Q.REFS-U @ _RGRP-REFS-U !
    DUP _RGRP-Q.TEXT-A @ _RGRP-TEXT-A !
    _RGRP-Q.TEXT-U @ _RGRP-TEXT-U ! ;

: _RGRP-SPANS-SHAPED?  ( -- flag )
    _RGRP-CLAIMS-A @ _RGRP-CLAIMS-U @
        _RGRP-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _RGRP-CLAIMS-U @ RUCL-CLAIM-SIZE MOD IF 0 EXIT THEN
    _RGRP-HEADS-A @ _RGRP-HEADS-U @
        _RGRP-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _RGRP-HEADS-U @ RGRP-ROW-HEAD-SIZE MOD IF 0 EXIT THEN
    _RGRP-EVENTS-A @ _RGRP-EVENTS-U @
        _RGRP-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _RGRP-EVENTS-U @ RGRP-EVENT-SIZE MOD IF 0 EXIT THEN
    _RGRP-DIFF-A @ _RGRP-DIFF-U @
        _RGRP-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _RGRP-DIFF-U @ RGRP-DIFFERENCE-SIZE MOD IF 0 EXIT THEN
    _RGRP-PLAN-A @ _RGRP-PLAN-U @
        _RGRP-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _RGRP-ITEMS-A @ _RGRP-ITEMS-U @
        _RGRP-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _RGRP-ITEMS-U @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE MOD IF 0 EXIT THEN
    _RGRP-REFS-A @ _RGRP-REFS-U @
        _RGRP-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _RGRP-REFS-U @ RGRP-TEXT-REF-SIZE MOD IF 0 EXIT THEN
    _RGRP-TEXT-A @ _RGRP-TEXT-U @ _RGRP-OPTIONAL-BYTES? ;

VARIABLE _RGRP-CHECK-A
VARIABLE _RGRP-CHECK-U

: _RGRP-DISJOINT-MUTABLE?  ( a u -- flag )
    _RGRP-CHECK-U ! _RGRP-CHECK-A !
    _RGRP-CHECK-A @ _RGRP-CHECK-U @
        _RGRP-HEADS-A @ _RGRP-HEADS-U @ _RGRP-PAIR-DISJOINT?
    _RGRP-CHECK-A @ _RGRP-CHECK-U @
        _RGRP-EVENTS-A @ _RGRP-EVENTS-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-CHECK-A @ _RGRP-CHECK-U @
        _RGRP-DIFF-A @ _RGRP-DIFF-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-CHECK-A @ _RGRP-CHECK-U @
        _RGRP-PLAN-A @ _RGRP-PLAN-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-CHECK-A @ _RGRP-CHECK-U @
        _RGRP-ITEMS-A @ _RGRP-ITEMS-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-CHECK-A @ _RGRP-CHECK-U @
        _RGRP-REFS-A @ _RGRP-REFS-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-CHECK-A @ _RGRP-CHECK-U @
        _RGRP-TEXT-A @ _RGRP-TEXT-U @ _RGRP-PAIR-DISJOINT? AND ;

: _RGRP-MUTABLE-DISJOINT?  ( -- flag )
    _RGRP-HEADS-A @ _RGRP-HEADS-U @
        _RGRP-EVENTS-A @ _RGRP-EVENTS-U @ _RGRP-PAIR-DISJOINT?
    _RGRP-HEADS-A @ _RGRP-HEADS-U @
        _RGRP-DIFF-A @ _RGRP-DIFF-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-HEADS-A @ _RGRP-HEADS-U @
        _RGRP-PLAN-A @ _RGRP-PLAN-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-HEADS-A @ _RGRP-HEADS-U @
        _RGRP-ITEMS-A @ _RGRP-ITEMS-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-HEADS-A @ _RGRP-HEADS-U @
        _RGRP-REFS-A @ _RGRP-REFS-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-HEADS-A @ _RGRP-HEADS-U @
        _RGRP-TEXT-A @ _RGRP-TEXT-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-EVENTS-A @ _RGRP-EVENTS-U @
        _RGRP-DIFF-A @ _RGRP-DIFF-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-EVENTS-A @ _RGRP-EVENTS-U @
        _RGRP-PLAN-A @ _RGRP-PLAN-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-EVENTS-A @ _RGRP-EVENTS-U @
        _RGRP-ITEMS-A @ _RGRP-ITEMS-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-EVENTS-A @ _RGRP-EVENTS-U @
        _RGRP-REFS-A @ _RGRP-REFS-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-EVENTS-A @ _RGRP-EVENTS-U @
        _RGRP-TEXT-A @ _RGRP-TEXT-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-DIFF-A @ _RGRP-DIFF-U @
        _RGRP-PLAN-A @ _RGRP-PLAN-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-DIFF-A @ _RGRP-DIFF-U @
        _RGRP-ITEMS-A @ _RGRP-ITEMS-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-DIFF-A @ _RGRP-DIFF-U @
        _RGRP-REFS-A @ _RGRP-REFS-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-DIFF-A @ _RGRP-DIFF-U @
        _RGRP-TEXT-A @ _RGRP-TEXT-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-PLAN-A @ _RGRP-PLAN-U @
        _RGRP-ITEMS-A @ _RGRP-ITEMS-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-PLAN-A @ _RGRP-PLAN-U @
        _RGRP-REFS-A @ _RGRP-REFS-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-PLAN-A @ _RGRP-PLAN-U @
        _RGRP-TEXT-A @ _RGRP-TEXT-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-ITEMS-A @ _RGRP-ITEMS-U @
        _RGRP-REFS-A @ _RGRP-REFS-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-ITEMS-A @ _RGRP-ITEMS-U @
        _RGRP-TEXT-A @ _RGRP-TEXT-U @ _RGRP-PAIR-DISJOINT? AND
    _RGRP-REFS-A @ _RGRP-REFS-U @
        _RGRP-TEXT-A @ _RGRP-TEXT-U @ _RGRP-PAIR-DISJOINT? AND ;

: _RGRP-OWNED-SPANS-DISJOINT?  ( -- flag )
    _RGRP-Q @ RGRP-REQUEST-SIZE _RGRP-OWNED-DISJOINT?
    _RGRP-CLAIMS-A @ _RGRP-CLAIMS-U @ _RGRP-OWNED-DISJOINT? AND
    _RGRP-HEADS-A @ _RGRP-HEADS-U @ _RGRP-OWNED-DISJOINT? AND
    _RGRP-EVENTS-A @ _RGRP-EVENTS-U @ _RGRP-OWNED-DISJOINT? AND
    _RGRP-DIFF-A @ _RGRP-DIFF-U @ _RGRP-OWNED-DISJOINT? AND
    _RGRP-PLAN-A @ _RGRP-PLAN-U @ _RGRP-OWNED-DISJOINT? AND
    _RGRP-ITEMS-A @ _RGRP-ITEMS-U @ _RGRP-OWNED-DISJOINT? AND
    _RGRP-REFS-A @ _RGRP-REFS-U @ _RGRP-OWNED-DISJOINT? AND
    _RGRP-TEXT-A @ _RGRP-TEXT-U @ _RGRP-OWNED-DISJOINT? AND ;

: _RGRP-SCREEN-DISJOINT?  ( -- flag )
    _RGRP-Q @ RGRP-REQUEST-SIZE SCR-STORAGE-DISJOINT?
    _RGRP-CLAIMS-A @ _RGRP-CLAIMS-U @ SCR-STORAGE-DISJOINT? AND
    _RGRP-HEADS-A @ _RGRP-HEADS-U @ SCR-STORAGE-DISJOINT? AND
    _RGRP-EVENTS-A @ _RGRP-EVENTS-U @ SCR-STORAGE-DISJOINT? AND
    _RGRP-DIFF-A @ _RGRP-DIFF-U @ SCR-STORAGE-DISJOINT? AND
    _RGRP-PLAN-A @ _RGRP-PLAN-U @ SCR-STORAGE-DISJOINT? AND
    _RGRP-ITEMS-A @ _RGRP-ITEMS-U @ SCR-STORAGE-DISJOINT? AND
    _RGRP-REFS-A @ _RGRP-REFS-U @ SCR-STORAGE-DISJOINT? AND
    _RGRP-TEXT-A @ _RGRP-TEXT-U @ SCR-STORAGE-DISJOINT? AND ;

\ A reference is only read, so each of its banks need only be well formed
\ and apart from the planner's own storage and from everything the build
\ writes.  Its run text limit must be the build's.
: _RGRP-REFERENCE-BANK?  ( a u aligned? -- flag )
    IF 2DUP _RGRP-OPTIONAL-SPAN? ELSE 2DUP _RGRP-OPTIONAL-BYTES? THEN
        0= IF 2DROP 0 EXIT THEN
    2DUP _RGRP-OWNED-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    _RGRP-DISJOINT-MUTABLE? ;

\ What a check that runs only with every-frame checks on names when it
\ fails (check-mode.f): the storage of the build's spans, when they are not
\ apart, and the producer's held plan, when the reference is damaged.
: _RGRP-STORAGE-DAMAGED  ( -- c-addr u )  S" the glyph planner's storage" ;
: _RGRP-REFERENCE-DAMAGED  ( -- c-addr u )
    S" the screen producer's held glyph plan" ;

\ The reference record is well formed and apart from the planner's own
\ storage.
: _RGRP-REFERENCE-APART?  ( reference -- flag )
    DUP RGRP-REFERENCE-SIZE _RGRP-SPAN? 0= IF DROP 0 EXIT THEN
    RGRP-REFERENCE-SIZE _RGRP-OWNED-DISJOINT? ;

\ The reference's banks are well formed and apart from the planner's own
\ storage and from everything the build writes.
: _RGRP-REFERENCE-BANKS?  ( -- flag )
    _RGRP-RP-COUNT @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE _RGRP-UMUL?
        0= IF DROP 0 EXIT THEN
    _RGRP-RP-ITEMS-A @ SWAP -1 _RGRP-REFERENCE-BANK? 0= IF 0 EXIT THEN
    _RGRP-RP-COUNT @ RGRP-TEXT-REF-SIZE _RGRP-UMUL?
        0= IF DROP 0 EXIT THEN
    _RGRP-RP-REFS-A @ SWAP -1 _RGRP-REFERENCE-BANK? 0= IF 0 EXIT THEN
    _RGRP-RP-TEXT-A @ _RGRP-RP-TEXT-U @ 0 _RGRP-REFERENCE-BANK? ;

\ The reference's banks are loaded on every build, and its run text limit
\ must be the build's.  With every-frame checks on (check-mode.f) the
\ reference and its banks are also proved well formed and apart from the
\ planner's own storage and from everything the build writes; they are the
\ producer's held plan, in its arena.
: _RGRP-REFERENCE-AUTHORITY?  ( -- flag )
    _RGRP-REFERENCE @ ?DUP 0= IF -1 EXIT THEN
    CHK-EVERY-FRAME? IF
        DUP _RGRP-REFERENCE-APART? _RGRP-REFERENCE-DAMAGED CHK-NAME
            0= IF DROP 0 EXIT THEN
    THEN
    DUP _RGRP-RF.ITEMS-A @ _RGRP-RP-ITEMS-A !
    DUP _RGRP-RF.COUNT @ _RGRP-RP-COUNT !
    DUP _RGRP-RF.REFS-A @ _RGRP-RP-REFS-A !
    DUP _RGRP-RF.TEXT-A @ _RGRP-RP-TEXT-A !
    DUP _RGRP-RF.TEXT-U @ _RGRP-RP-TEXT-U !
    _RGRP-RF.MAX-RUN-U @ _RGRP-MAX-RUN-U @ <> IF 0 EXIT THEN
    CHK-EVERY-FRAME? 0= IF -1 EXIT THEN
    _RGRP-REFERENCE-BANKS? _RGRP-REFERENCE-DAMAGED CHK-NAME ;

\ Both borrowed planes must remain read-only even for an authorized caller.
\ This proves their disjointness from every request/output span before any
\ mutable span can be cleared on a failed build.
: _RGRP-PLANE-DISJOINT?  ( plane-a -- flag )
    _RGRP-PLANE-CHECK-A !
    _RGRP-PLANE-CHECK-A @ _RGRP-PLANE-U @
        _RGRP-OWNED-DISJOINT? 0= IF 0 EXIT THEN
    _RGRP-PLANE-CHECK-A @ _RGRP-PLANE-U @
        _RGRP-Q @ RGRP-REQUEST-SIZE _RGRP-PAIR-DISJOINT? 0= IF
        0 EXIT
    THEN
    _RGRP-PLANE-CHECK-A @ _RGRP-PLANE-U @
        _RGRP-CLAIMS-A @ _RGRP-CLAIMS-U @ _RGRP-PAIR-DISJOINT? 0= IF
        0 EXIT
    THEN
    _RGRP-PLANE-CHECK-A @ _RGRP-PLANE-U @ _RGRP-DISJOINT-MUTABLE? ;

\ Both planes are well formed, the residue plane of the back plane's size.
: _RGRP-PAIRED-SHAPED?  ( -- flag )
    _RGRP-PLANE-SPAN? 0= IF 0 EXIT THEN
    _RGRP-RESIDUE-A @ _RGRP-PLANE-U @ _RGRP-SPAN? ;

: _RGRP-PAIRED-PLANES?  ( -- flag )
    _RGRP-PAIRED-SHAPED? 0= IF 0 EXIT THEN
    _RGRP-PLANE-A @ _RGRP-PLANE-U @
        _RGRP-RESIDUE-A @ _RGRP-PLANE-U @ _RGRP-PAIR-DISJOINT? 0= IF
        0 EXIT
    THEN
    _RGRP-PLANE-A @ _RGRP-PLANE-DISJOINT? 0= IF 0 EXIT THEN
    _RGRP-RESIDUE-A @ _RGRP-PLANE-DISJOINT? ;

\ The build's spans lie apart from one another, from the planner's storage,
\ from the planes and from the screen.
: _RGRP-RANGES-APART?  ( -- flag )
    _RGRP-Q @ RGRP-REQUEST-SIZE
        _RGRP-CLAIMS-A @ _RGRP-CLAIMS-U @ _RGRP-PAIR-DISJOINT? 0= IF
        0 EXIT
    THEN
    _RGRP-Q @ RGRP-REQUEST-SIZE _RGRP-DISJOINT-MUTABLE? 0= IF
        0 EXIT
    THEN
    _RGRP-CLAIMS-A @ _RGRP-CLAIMS-U @
        _RGRP-DISJOINT-MUTABLE? 0= IF 0 EXIT THEN
    _RGRP-MUTABLE-DISJOINT? 0= IF 0 EXIT THEN
    _RGRP-OWNED-SPANS-DISJOINT? 0= IF 0 EXIT THEN
    _RGRP-PAIRED @ IF
        _RGRP-PAIRED-PLANES? 0= IF 0 EXIT THEN
    THEN
    _RGRP-SCREEN-AUTHORIZED @ 0= IF
        _RGRP-SCREEN-DISJOINT? 0= IF 0 EXIT THEN
    THEN
    -1 ;

\ Every build checks the shapes of its spans and planes, which its
\ arithmetic relies on.  The proofs that they lie apart from one another,
\ from the planner's storage, from the planes and from the screen run only
\ with every-frame checks on (check-mode.f): the producers that call the
\ planner lay its spans out in their arenas once, the same way for each of
\ a frame's calls.
: _RGRP-RANGE-AUTHORITY?  ( -- flag )
    _RGRP-SPANS-SHAPED? 0= IF 0 EXIT THEN
    _RGRP-PAIRED @ IF
        _RGRP-PAIRED-SHAPED? 0= IF 0 EXIT THEN
    THEN
    CHK-EVERY-FRAME? IF
        _RGRP-RANGES-APART? _RGRP-STORAGE-DAMAGED CHK-NAME 0= IF 0 EXIT THEN
    THEN
    _RGRP-REFERENCE-AUTHORITY? 0= IF 0 EXIT THEN
    -1 _RGRP-RANGES-VALID !
    -1 ;

: _RGRP-CLIP-ZERO?  ( -- flag )
    _RGRP-CLIP-X @ _RGRP-CLIP-Y @ OR
    _RGRP-CLIP-W @ OR _RGRP-CLIP-H @ OR 0= ;

: _RGRP-SET-SCAN-EMPTY  ( -- )
    0 _RGRP-SCAN-X ! 0 _RGRP-SCAN-Y !
    0 _RGRP-SCAN-W ! 0 _RGRP-SCAN-H !
    0 _RGRP-SCAN-COL-END ! 0 _RGRP-SCAN-ROW-END ! ;

: _RGRP-SET-SCAN-SURFACE-INTERSECTION  ( -- )
    _RGRP-REGION-X @ 0 MAX _RGRP-SCAN-X !
    _RGRP-REGION-Y @ 0 MAX _RGRP-SCAN-Y !
    _RGRP-REGION-COL-END @ _RGRP-SURFACE-W @ MIN
        _RGRP-SCAN-COL-END !
    _RGRP-REGION-ROW-END @ _RGRP-SURFACE-H @ MIN
        _RGRP-SCAN-ROW-END !
    _RGRP-SCAN-COL-END @ _RGRP-SCAN-X @ <=
    _RGRP-SCAN-ROW-END @ _RGRP-SCAN-Y @ <= OR IF
        _RGRP-SET-SCAN-EMPTY EXIT
    THEN
    _RGRP-SCAN-COL-END @ _RGRP-SCAN-X @ - _RGRP-SCAN-W !
    _RGRP-SCAN-ROW-END @ _RGRP-SCAN-Y @ - _RGRP-SCAN-H ! ;

: _RGRP-SET-SCAN-CLIP  ( -- )
    _RGRP-CLIP-X @ _RGRP-SCAN-X !
    _RGRP-CLIP-Y @ _RGRP-SCAN-Y !
    _RGRP-CLIP-W @ _RGRP-SCAN-W !
    _RGRP-CLIP-H @ _RGRP-SCAN-H !
    _RGRP-CLIP-COL-END @ _RGRP-SCAN-COL-END !
    _RGRP-CLIP-ROW-END @ _RGRP-SCAN-ROW-END ! ;

: _RGRP-SCAN-ITEM-COORDINATES?  ( -- flag )
    _RGRP-SCAN-W @ 0= _RGRP-SCAN-H @ 0= OR IF -1 EXIT THEN
    _RGRP-SCAN-X @ _RGRP-REGION-X @ - _RGRP-I32? 0= IF 0 EXIT THEN
    _RGRP-SCAN-Y @ _RGRP-REGION-Y @ - _RGRP-I32? 0= IF 0 EXIT THEN
    _RGRP-SCAN-COL-END @ 1- _RGRP-REGION-X @ -
        _RGRP-I32? 0= IF 0 EXIT THEN
    _RGRP-SCAN-ROW-END @ 1- _RGRP-REGION-Y @ - _RGRP-I32? ;

: _RGRP-SCALARS?  ( -- flag )
    _RGRP-Q @ _RGRP-Q.RESERVED @ IF 0 EXIT THEN
    _RGRP-OWNER @ 0= _RGRP-OWNER-GEN @ 0= OR
    _RGRP-REGION-ID @ 0= OR _RGRP-FIRST-ID @ 0= OR IF 0 EXIT THEN
    _RGRP-SURFACE-W @ DUP 0= IF DROP 0 EXIT THEN
    _RGRP-U32? 0= IF 0 EXIT THEN
    _RGRP-SURFACE-H @ DUP 0= IF DROP 0 EXIT THEN
    _RGRP-U32? 0= IF 0 EXIT THEN
    _RGRP-PLANE-A @ 0= IF 0 EXIT THEN
    _RGRP-PLANE-W @ _RGRP-SURFACE-W @ <>
    _RGRP-PLANE-H @ _RGRP-SURFACE-H @ <> OR IF 0 EXIT THEN
    _RGRP-REGION-X @ _RGRP-I32? 0= IF 0 EXIT THEN
    _RGRP-REGION-Y @ _RGRP-I32? 0= IF 0 EXIT THEN
    _RGRP-REGION-W @ DUP 0= IF DROP 0 EXIT THEN
    _RGRP-U32? 0= IF 0 EXIT THEN
    _RGRP-REGION-H @ DUP 0= IF DROP 0 EXIT THEN
    _RGRP-U32? 0= IF 0 EXIT THEN
    _RGRP-CLIP-X @ _RGRP-U32? 0= IF 0 EXIT THEN
    _RGRP-CLIP-Y @ _RGRP-U32? 0= IF 0 EXIT THEN
    _RGRP-CLIP-W @ _RGRP-U32? 0= IF 0 EXIT THEN
    _RGRP-CLIP-H @ _RGRP-U32? 0= IF 0 EXIT THEN
    _RGRP-REGION-Z @ _RGRP-I32? 0= IF 0 EXIT THEN
    _RGRP-OBJECT-Z @ _RGRP-I32? 0= IF 0 EXIT THEN
    _RGRP-REGION-F @
        RTE-REGION-VISIBLE RTE-REGION-CLIPPED OR RTE-REGION-GROUND OR
        INVERT AND IF 0 EXIT THEN
    _RGRP-MAX-RUN-U @ _RGRP-U32? 0= IF 0 EXIT THEN

    \ A signed i32 origin plus a positive u32 extent is bounded by the native
    \ 64-bit cell even when the logical endpoint is outside the surface.
    _RGRP-REGION-X @ _RGRP-REGION-W @ + _RGRP-REGION-COL-END !
    _RGRP-REGION-Y @ _RGRP-REGION-H @ + _RGRP-REGION-ROW-END !

    _RGRP-REGION-F @ RTE-REGION-CLIPPED AND 0= IF
        _RGRP-CLIP-ZERO? 0= IF 0 EXIT THEN
        \ The surface is always an implicit physical bound.  An explicit
        \ region clip is independent and is present only when CLIPPED is set.
        _RGRP-SET-SCAN-SURFACE-INTERSECTION
        _RGRP-SCAN-ITEM-COORDINATES? EXIT
    THEN

    \ All-zero clip geometry is the one canonical clipped-empty spelling.
    _RGRP-CLIP-ZERO? IF _RGRP-SET-SCAN-EMPTY -1 EXIT THEN
    _RGRP-CLIP-W @ 0= _RGRP-CLIP-H @ 0= OR IF 0 EXIT THEN
    _RGRP-CLIP-X @ _RGRP-CLIP-W @ _RGRP-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RGRP-CLIP-COL-END !
    _RGRP-SURFACE-W @ U> IF 0 EXIT THEN
    _RGRP-CLIP-Y @ _RGRP-CLIP-H @ _RGRP-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RGRP-CLIP-ROW-END !
    _RGRP-SURFACE-H @ U> IF 0 EXIT THEN
    _RGRP-CLIP-X @ _RGRP-REGION-X @ < IF 0 EXIT THEN
    _RGRP-CLIP-COL-END @ _RGRP-REGION-COL-END @ > IF 0 EXIT THEN
    _RGRP-CLIP-Y @ _RGRP-REGION-Y @ < IF 0 EXIT THEN
    _RGRP-CLIP-ROW-END @ _RGRP-REGION-ROW-END @ > IF 0 EXIT THEN
    _RGRP-SET-SCAN-CLIP
    _RGRP-SCAN-ITEM-COORDINATES? ;

: _RGRP-DIFFERENCE-STRIDE  ( -- bytes )
    _RGRP-PAIRED @ IF RGRP-PAIRED-DIFFERENCE-SIZE
    ELSE RGRP-DIFFERENCE-SIZE THEN ;

: _RGRP-CAPACITIES  ( -- )
    _RGRP-CLAIMS-U @ RUCL-CLAIM-SIZE / _RGRP-CLAIM-COUNT !
    _RGRP-HEADS-U @ RGRP-ROW-HEAD-SIZE / _RGRP-HEAD-CAP !
    _RGRP-EVENTS-U @ RGRP-EVENT-SIZE / _RGRP-EVENT-CAP !
    _RGRP-DIFFERENCE-STRIDE DUP _RGRP-DIFF-STRIDE !
        _RGRP-DIFF-U @ SWAP / _RGRP-DIFF-CAP !
    _RGRP-ITEMS-U @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE / _RGRP-ITEM-CAP !
    _RGRP-REFS-U @ RGRP-TEXT-REF-SIZE / _RGRP-REF-CAP ! ;

\ =====================================================================
\ Claim validation and row-event construction
\ =====================================================================

VARIABLE _RGRP-WORK-ACTIVE
VARIABLE _RGRP-EVENT-COUNT
VARIABLE _RGRP-CLAIM
VARIABLE _RGRP-CLAIM-I
VARIABLE _RGRP-CLAIM-ROW0
VARIABLE _RGRP-CLAIM-COL0
VARIABLE _RGRP-CLAIM-ROW1
VARIABLE _RGRP-CLAIM-COL1
VARIABLE _RGRP-IROW0
VARIABLE _RGRP-ICOL0
VARIABLE _RGRP-IROW1
VARIABLE _RGRP-ICOL1
VARIABLE _RGRP-EVENT-ROW
VARIABLE _RGRP-EVENT-CLAIM
VARIABLE _RGRP-EVENT-DELTA
VARIABLE _RGRP-EVENT
VARIABLE _RGRP-HEAD

: _RGRP-CLAIM-AT  ( index -- claim )
    RUCL-CLAIM-SIZE * _RGRP-CLAIMS-A @ + ;

: _RGRP-HEAD-AT  ( relative-row -- head )
    RGRP-ROW-HEAD-SIZE * _RGRP-HEADS-A @ + ;

: _RGRP-EVENT-AT  ( index -- event )
    RGRP-EVENT-SIZE * _RGRP-EVENTS-A @ + ;

\ In paired mode each column stores opaque coverage, then menu coverage.
: _RGRP-DIFF-AT  ( relative-column -- address )
    _RGRP-DIFF-STRIDE @ * _RGRP-DIFF-A @ + ;

: _RGRP-ITEM-AT  ( index -- item )
    RTE-GLYPH-RUN-PLAN-ITEM-SIZE * _RGRP-ITEMS-A @ + ;

: _RGRP-REF-AT  ( index -- ref )
    RGRP-TEXT-REF-SIZE * _RGRP-REFS-A @ + ;

: _RGRP-ACTIVATE-WORK?  ( -- flag )
    _RGRP-WORK-ACTIVE @ IF -1 EXIT THEN
    _RGRP-SCAN-H @ 1 _RGRP-UADD? 0= IF
        DROP _RGRP-SET-INVALID 0 EXIT
    THEN
    DUP _RGRP-HEAD-CAP @ U> IF
        DROP _RGRP-SET-CAPACITY 0 EXIT
    THEN
    RGRP-ROW-HEAD-SIZE *
    _RGRP-HEADS-A @ SWAP 0 FILL
    _RGRP-SCAN-W @ 1 _RGRP-UADD? 0= IF
        DROP _RGRP-SET-INVALID 0 EXIT
    THEN
    DUP _RGRP-DIFF-CAP @ U> IF
        DROP _RGRP-SET-CAPACITY 0 EXIT
    THEN
    _RGRP-DIFFERENCE-STRIDE *
    _RGRP-DIFF-A @ SWAP 0 FILL
    -1 _RGRP-WORK-ACTIVE !
    -1 ;

: _RGRP-CLAIM-VALID?  ( -- flag )
    _RGRP-CLAIM @ _RGRP-C.ATTACHMENT @ 0= IF 0 EXIT THEN
    _RGRP-CLAIM @ _RGRP-C.GENERATION @ 0= IF 0 EXIT THEN
    _RGRP-CLAIM @ _RGRP-C.SOURCE @ DUP 0= SWAP 0< OR IF 0 EXIT THEN
    _RGRP-CLAIM @ _RGRP-C.INDEX @ 0< IF 0 EXIT THEN
    _RGRP-CLAIM @ _RGRP-C.Z @ 255 U> IF 0 EXIT THEN
    _RGRP-CLAIM @ _RGRP-C.ROW0 @ DUP 0< IF DROP 0 EXIT THEN
        _RGRP-CLAIM-ROW0 !
    _RGRP-CLAIM @ _RGRP-C.COL0 @ DUP 0< IF DROP 0 EXIT THEN
        _RGRP-CLAIM-COL0 !
    _RGRP-CLAIM @ _RGRP-C.ROW1 @ DUP 0< IF DROP 0 EXIT THEN
        _RGRP-CLAIM-ROW1 !
    _RGRP-CLAIM @ _RGRP-C.COL1 @ DUP 0< IF DROP 0 EXIT THEN
        _RGRP-CLAIM-COL1 !
    _RGRP-CLAIM-ROW0 @ _RGRP-CLAIM-ROW1 @ U< 0= IF 0 EXIT THEN
    _RGRP-CLAIM-COL0 @ _RGRP-CLAIM-COL1 @ U< 0= IF 0 EXIT THEN
    _RGRP-CLAIM-ROW1 @ _RGRP-SURFACE-H @ U> IF 0 EXIT THEN
    _RGRP-CLAIM-COL1 @ _RGRP-SURFACE-W @ U> IF 0 EXIT THEN
    -1 ;

: _RGRP-INTERSECT-CLAIM?  ( -- flag )
    _RGRP-CLAIM-ROW0 @ _RGRP-SCAN-Y @ MAX _RGRP-IROW0 !
    _RGRP-CLAIM-COL0 @ _RGRP-SCAN-X @ MAX _RGRP-ICOL0 !
    _RGRP-CLAIM-ROW1 @ _RGRP-SCAN-ROW-END @ MIN _RGRP-IROW1 !
    _RGRP-CLAIM-COL1 @ _RGRP-SCAN-COL-END @ MIN _RGRP-ICOL1 !
    _RGRP-IROW0 @ _RGRP-IROW1 @ U<
    _RGRP-ICOL0 @ _RGRP-ICOL1 @ U< AND ;

: _RGRP-ADD-EVENT  ( relative-row claim-index delta -- )
    _RGRP-EVENT-DELTA ! _RGRP-EVENT-CLAIM ! _RGRP-EVENT-ROW !
    _RGRP-EVENT-COUNT @ _RGRP-EVENT-AT _RGRP-EVENT !
    _RGRP-EVENT-ROW @ _RGRP-HEAD-AT _RGRP-HEAD !
    _RGRP-HEAD @ @ _RGRP-EVENT @ _RGRP-E.NEXT !
    _RGRP-EVENT-CLAIM @ 1+ _RGRP-EVENT @ _RGRP-E.CLAIM !
    _RGRP-EVENT-DELTA @ _RGRP-EVENT @ _RGRP-E.DELTA !
    1 _RGRP-EVENT-COUNT +!
    _RGRP-EVENT-COUNT @ _RGRP-HEAD @ ! ;

: _RGRP-EVENT-CLAIM?  ( -- flag )
    _RGRP-ACTIVATE-WORK? 0= IF 0 EXIT THEN
    _RGRP-EVENT-COUNT @ 2 _RGRP-UADD? 0= IF
        DROP _RGRP-SET-INVALID 0 EXIT
    THEN
    _RGRP-EVENT-CAP @ U> IF _RGRP-SET-CAPACITY 0 EXIT THEN
    _RGRP-IROW0 @ _RGRP-SCAN-Y @ -
        _RGRP-CLAIM-I @ 1 _RGRP-ADD-EVENT
    _RGRP-IROW1 @ _RGRP-SCAN-Y @ -
        _RGRP-CLAIM-I @ -1 _RGRP-ADD-EVENT
    -1 ;

\ This is the only traversal of the claim bank.  Each record is validated and
\ contributes at most its two actual events in the same pass.
: _RGRP-BUILD-EVENTS?  ( -- flag )
    0 _RGRP-WORK-ACTIVE ! 0 _RGRP-EVENT-COUNT !
    _RGRP-PAIRED @ IF
        _RGRP-MENU-CLAIMS @ DUP 0< SWAP _RGRP-CLAIM-COUNT @ U> OR IF
            _RGRP-SET-INVALID 0 EXIT
        THEN
        \ Even an empty menu prefix retains the paired scratch contract.
        _RGRP-SCAN-W @ 1 _RGRP-UADD? 0= IF
            DROP _RGRP-SET-INVALID 0 EXIT
        THEN
        _RGRP-DIFF-CAP @ U> IF _RGRP-SET-CAPACITY 0 EXIT THEN
    THEN
    _RGRP-CLAIM-COUNT @ 0 ?DO
        I _RGRP-CLAIM-I !
        I _RGRP-CLAIM-AT _RGRP-CLAIM !
        _RGRP-CLAIM-VALID? 0= IF 0 UNLOOP EXIT THEN
        _RGRP-INTERSECT-CLAIM? IF
            _RGRP-EVENT-CLAIM? 0= IF 0 UNLOOP EXIT THEN
        THEN
    LOOP
    -1 ;

\ =====================================================================
\ Difference union and row-major residual scan
\ =====================================================================

VARIABLE _RGRP-SADD-A
VARIABLE _RGRP-SADD-B
VARIABLE _RGRP-SADD-SUM
VARIABLE _RGRP-DIFF-I
VARIABLE _RGRP-DIFF-DELTA
VARIABLE _RGRP-EVENT-LINK
VARIABLE _RGRP-EVENT-CLAIM-I
VARIABLE _RGRP-REL-COL0
VARIABLE _RGRP-REL-COL1
VARIABLE _RGRP-ACTIVE
VARIABLE _RGRP-MENU-ACTIVE
VARIABLE _RGRP-ROW
VARIABLE _RGRP-COL

: _RGRP-SADD?  ( a b -- sum flag )
    _RGRP-SADD-B ! _RGRP-SADD-A !
    _RGRP-SADD-A @ _RGRP-SADD-B @ + _RGRP-SADD-SUM !
    _RGRP-SADD-A @ _RGRP-SADD-SUM @ XOR
    _RGRP-SADD-B @ _RGRP-SADD-SUM @ XOR AND 0< IF
        0 0 EXIT
    THEN
    _RGRP-SADD-SUM @ -1 ;

: _RGRP-DIFF-ADD?  ( relative-column delta -- flag )
    _RGRP-DIFF-DELTA ! _RGRP-DIFF-I !
    _RGRP-DIFF-I @ _RGRP-SCAN-W @ U> IF 0 EXIT THEN
    _RGRP-DIFF-I @ _RGRP-DIFF-AT
    _RGRP-PAIRED @ IF
        _RGRP-EVENT-CLAIM-I @ _RGRP-MENU-CLAIMS @ U< IF 8 + THEN
    THEN
    DUP @
        _RGRP-DIFF-DELTA @ _RGRP-SADD? 0= IF
            DROP DROP 0 EXIT
        THEN
    SWAP !
    -1 ;

: _RGRP-APPLY-EVENT?  ( -- flag )
    _RGRP-EVENT @ _RGRP-E.CLAIM @ DUP 0= IF DROP 0 EXIT THEN
    1- DUP _RGRP-CLAIM-COUNT @ U< 0= IF DROP 0 EXIT THEN
    DUP _RGRP-EVENT-CLAIM-I ! _RGRP-CLAIM-AT _RGRP-CLAIM !
    _RGRP-EVENT @ _RGRP-E.DELTA @ DUP
    DUP 1 = SWAP -1 = OR 0= IF DROP 0 EXIT THEN
    _RGRP-EVENT-DELTA !
    _RGRP-CLAIM @ _RGRP-C.COL0 @ _RGRP-SCAN-X @ MAX
        _RGRP-SCAN-X @ - _RGRP-REL-COL0 !
    _RGRP-CLAIM @ _RGRP-C.COL1 @ _RGRP-SCAN-COL-END @ MIN
        _RGRP-SCAN-X @ - _RGRP-REL-COL1 !
    _RGRP-REL-COL0 @ _RGRP-REL-COL1 @ U< 0= IF 0 EXIT THEN
    _RGRP-REL-COL0 @ _RGRP-EVENT-DELTA @ _RGRP-DIFF-ADD? 0= IF
        0 EXIT
    THEN
    _RGRP-REL-COL1 @ 0 _RGRP-EVENT-DELTA @ -
        _RGRP-DIFF-ADD? ;

: _RGRP-APPLY-ROW-EVENTS?  ( relative-row -- flag )
    _RGRP-HEAD-AT @ _RGRP-EVENT-LINK !
    BEGIN _RGRP-EVENT-LINK @ WHILE
        _RGRP-EVENT-LINK @ 1- DUP _RGRP-EVENT-COUNT @ U< 0= IF
            DROP 0 EXIT
        THEN
        _RGRP-EVENT-AT DUP _RGRP-EVENT !
        _RGRP-E.NEXT @ _RGRP-EVENT-LINK !
        _RGRP-APPLY-EVENT? 0= IF 0 EXIT THEN
    REPEAT
    -1 ;

\ =====================================================================
\ Dense text and plan-item emission
\ =====================================================================

CREATE _RGRP-UTF8 8 ALLOT

VARIABLE _RGRP-RUN-COUNT
VARIABLE _RGRP-TEXT-USED
VARIABLE _RGRP-ALIGNED-TEXT
VARIABLE _RGRP-MAX-RUN-TEXT
VARIABLE _RGRP-LAST-OBJECT
VARIABLE _RGRP-RUN-OPEN
VARIABLE _RGRP-RUN-ROW
VARIABLE _RGRP-RUN-COL
VARIABLE _RGRP-RUN-WIDTH
VARIABLE _RGRP-RUN-TEXT-O
VARIABLE _RGRP-RUN-TEXT-U
VARIABLE _RGRP-RUN-FG
VARIABLE _RGRP-RUN-BG
VARIABLE _RGRP-RUN-ATTRS
VARIABLE _RGRP-CELL
VARIABLE _RGRP-CELL-CP
VARIABLE _RGRP-CELL-U
VARIABLE _RGRP-CELL-FG
VARIABLE _RGRP-CELL-BG
VARIABLE _RGRP-CELL-ATTRS
VARIABLE _RGRP-NEXT-U
VARIABLE _RGRP-NEXT-TEXT
VARIABLE _RGRP-ALIGNED-ONE
VARIABLE _RGRP-OBJECT
VARIABLE _RGRP-ITEM
VARIABLE _RGRP-REF
VARIABLE _RGRP-CELL-XA     \ a cluster cell's scalars, or 0
VARIABLE _RGRP-CELL-XN
VARIABLE _RGRP-PENDING     \ text offset of a wide lead awaiting its half
CREATE _RGRP-SEG GR-STATE-SIZE ALLOT

: _RGRP-ZERO-SPAN  ( a u -- )
    DUP IF 0 FILL ELSE 2DROP THEN ;

: _RGRP-CLEAR-PLAN  ( -- )
    _RGRP-PLAN-A @ _RGRP-PLAN-U @
    RTE-GLYPH-RUN-PLAN-SIZE MIN _RGRP-ZERO-SPAN ;

: _RGRP-CLEAR-MUTABLE  ( -- )
    _RGRP-RANGES-VALID @ 0= IF EXIT THEN
    _RGRP-HEADS-A @ _RGRP-HEADS-U @ _RGRP-ZERO-SPAN
    _RGRP-EVENTS-A @ _RGRP-EVENTS-U @ _RGRP-ZERO-SPAN
    _RGRP-DIFF-A @ _RGRP-DIFF-U @ _RGRP-ZERO-SPAN
    _RGRP-PLAN-A @ _RGRP-PLAN-U @ _RGRP-ZERO-SPAN
    _RGRP-ITEMS-A @ _RGRP-ITEMS-U @ _RGRP-ZERO-SPAN
    _RGRP-REFS-A @ _RGRP-REFS-U @ _RGRP-ZERO-SPAN
    _RGRP-TEXT-A @ _RGRP-TEXT-U @ _RGRP-ZERO-SPAN ;

: _RGRP-PLAN-CAPACITY?  ( -- flag )
    _RGRP-PLAN-U @ RTE-GLYPH-RUN-PLAN-SIZE U< IF
        _RGRP-SET-CAPACITY 0 EXIT
    THEN
    -1 ;

: _RGRP-OPEN-RUN  ( -- )
    _RGRP-SCAN-Y @ _RGRP-ROW @ + _RGRP-REGION-Y @ -
        _RGRP-RUN-ROW !
    _RGRP-SCAN-X @ _RGRP-COL @ + _RGRP-REGION-X @ -
        _RGRP-RUN-COL !
    0 _RGRP-RUN-WIDTH !
    _RGRP-TEXT-USED @ _RGRP-RUN-TEXT-O !
    0 _RGRP-RUN-TEXT-U !
    _RGRP-CELL-FG @ _RGRP-RUN-FG !
    _RGRP-CELL-BG @ _RGRP-RUN-BG !
    _RGRP-CELL-ATTRS @ _RGRP-RUN-ATTRS !
    -1 _RGRP-PENDING !
    -1 _RGRP-RUN-OPEN ! ;

: _RGRP-WRITE-ITEM  ( -- )
    _RGRP-RUN-COUNT @ _RGRP-ITEM-AT DUP _RGRP-ITEM !
    RTE-GLYPH-RUN-PLAN-ITEM-SIZE 0 FILL
    _RGRP-OBJECT @ _RGRP-ITEM @ _RTE-LPI.OBJECT !
    0 _RGRP-ITEM @ _RTE-LPI.PARENT !
    _RGRP-RUN-ROW @ _RGRP-ITEM @ _RTE-LPI.ROW !
    _RGRP-RUN-COL @ _RGRP-ITEM @ _RTE-LPI.COL !
    1 _RGRP-ITEM @ _RTE-LPI.HEIGHT !
    _RGRP-RUN-WIDTH @ _RGRP-ITEM @ _RTE-LPI.WIDTH !
    _RGRP-REGION-H @ _RGRP-ITEM @ _RTE-LPI.ROOT-HEIGHT !
    _RGRP-REGION-W @ _RGRP-ITEM @ _RTE-LPI.ROOT-WIDTH !
    _RGRP-OBJECT-Z @ _RGRP-ITEM @ _RTE-LPI.Z !
    -1 _RGRP-ITEM @ _RTE-LPI.VISIBLE !
    _RGRP-RUN-FG @ TUI-PALETTE>RGBA
        _RGRP-ITEM @ _RTE-LPI.FG-RGBA !
    _RGRP-RUN-BG @ TUI-PALETTE>RGBA
        _RGRP-ITEM @ _RTE-LPI.BG-RGBA !
    _RGRP-RUN-ATTRS @ _RGRP-ITEM @ _RTE-LPI.ATTRS !
    _RGRP-RUN-TEXT-U @ _RGRP-ITEM @ _RTE-LPI.TEXT-CAPACITY ! ;

: _RGRP-WRITE-REF  ( -- )
    _RGRP-RUN-COUNT @ _RGRP-REF-AT DUP _RGRP-REF !
    _RGRP-RUN-TEXT-O @ OVER _RGRP-T.OFFSET !
    _RGRP-RUN-TEXT-U @ SWAP _RGRP-T.BYTES ! ;

: _RGRP-CUT-PENDING  ( -- )
    _RGRP-PENDING @ 0< IF EXIT THEN
    _RGRP-RUN-TEXT-U @ _RGRP-TEXT-USED @ _RGRP-PENDING @ - - 1+
        _RGRP-RUN-TEXT-U !
    32 _RGRP-TEXT-A @ _RGRP-PENDING @ + C!
    _RGRP-PENDING @ 1+ _RGRP-TEXT-USED !
    -1 _RGRP-PENDING ! ;

: _RGRP-CLOSE-RUN?  ( -- flag )
    _RGRP-RUN-OPEN @ 0= IF -1 EXIT THEN
    _RGRP-CUT-PENDING
    _RGRP-PLAN-CAPACITY? 0= IF 0 EXIT THEN
    _RGRP-RUN-COUNT @ _RGRP-ITEM-CAP @ U< 0= IF
        _RGRP-SET-CAPACITY 0 EXIT
    THEN
    _RGRP-RUN-COUNT @ _RGRP-REF-CAP @ U< 0= IF
        _RGRP-SET-CAPACITY 0 EXIT
    THEN
    _RGRP-FIRST-ID @ _RGRP-RUN-COUNT @ _RGRP-UADD? 0= IF
        DROP _RGRP-SET-INVALID 0 EXIT
    THEN DUP 0= IF DROP _RGRP-SET-INVALID 0 EXIT THEN
    _RGRP-OBJECT !
    _RGRP-RUN-TEXT-U @ 7 _RGRP-UADD? 0= IF
        DROP _RGRP-SET-INVALID 0 EXIT
    THEN
    7 INVERT AND DUP _RGRP-ALIGNED-ONE !
    _RGRP-ALIGNED-TEXT @ _RGRP-UADD? 0= IF
        DROP _RGRP-SET-INVALID 0 EXIT
    THEN _RGRP-NEXT-U !
    _RGRP-WRITE-ITEM
    _RGRP-WRITE-REF
    _RGRP-NEXT-U @ _RGRP-ALIGNED-TEXT !
    _RGRP-RUN-TEXT-U @ _RGRP-MAX-RUN-TEXT @ MAX
        _RGRP-MAX-RUN-TEXT !
    _RGRP-OBJECT @ _RGRP-LAST-OBJECT !
    1 _RGRP-RUN-COUNT +!
    0 _RGRP-RUN-OPEN !
    -1 ;

: _RGRP-UTF8-BYTES  ( cp -- n )
    DUP 0x80 U< IF DROP 1 EXIT THEN
    DUP 0x800 U< IF DROP 2 EXIT THEN
    0x10000 U< IF 3 ELSE 4 THEN ;

\ Prepare the cell's text: one scalar in _RGRP-UTF8, or a cluster's
\ scalars, whose UTF-8 is written straight into the arena.  A continuation
\ reserves one byte for the space it shows if its lead is not in the run.
: _RGRP-ENCODE-CELL?  ( cp -- flag )
    0 _RGRP-CELL-XA ! 0 _RGRP-CELL-XN !
    _RGRP-CELL @ CELL-ATTRS@ CELL-A-CONT AND IF DROP 32 THEN
    DUP CELL-CP-CLUSTER AND IF
        DROP _RGRP-CELL @ SCR-CLUSTER@ DUP 2 < IF
            2DROP 0xFFFD
        ELSE
            _RGRP-CELL-XN ! DUP _RGRP-CELL-XA ! L@ _RGRP-CELL-CP !
            0 _RGRP-CELL-XN @ 0 ?DO
                _RGRP-CELL-XA @ I 4 * + L@ _RGRP-UTF8-BYTES +
            LOOP
            DUP _RGRP-CELL-U ! _RGRP-MAX-RUN-U @ U> IF
                _RGRP-SET-UNREPRESENTABLE 0 EXIT
            THEN
            -1 EXIT
        THEN
    THEN
    DUP 0= IF DROP 32 THEN
    DUP 0x20 >= OVER 0x7E <= AND IF
        \ Keep the overwhelmingly common Desktop path pure.
        DUP _RGRP-CELL-CP !
        _RGRP-UTF8 C!
        1
    ELSE
        DUP _RGRP-CELL-CP !
        _RGRP-UTF8 UTF8-ENCODE _RGRP-UTF8 -
    THEN
    DUP 0> 0= IF
        DROP _RGRP-SET-INVALID 0 EXIT
    THEN
    DUP _RGRP-CELL-U ! _RGRP-MAX-RUN-U @ U> IF
        _RGRP-SET-UNREPRESENTABLE 0 EXIT
    THEN
    -1 ;

\ The address of the cell at COLUMN of the scan's row, in the plane the
\ scan reads there: the preserved residue under a menu claim, else BACK.
: _RGRP-CELL-AT  ( column -- a )
    _RGRP-SCAN-X @ +
    _RGRP-ROW @ _RGRP-SCAN-Y @ + _RGRP-PLANE-W @ * + 8 *
    _RGRP-PAIRED @ _RGRP-MENU-ACTIVE @ 0<> AND IF
        _RGRP-RESIDUE-A @
    ELSE
        _RGRP-PLANE-A @
    THEN + ;

: _RGRP-LOAD-CELL?  ( -- flag )
    _RGRP-COL @ _RGRP-CELL-AT @ _RGRP-CELL !
    _RGRP-CELL @ CELL-ATTRS@ DUP
    _RGRP-CELL-ATTR-MASK INVERT AND IF DROP _RGRP-SET-INVALID 0 EXIT THEN
    DUP CELL-A-BLINK AND IF DROP _RGRP-SET-UNREPRESENTABLE 0 EXIT THEN
    _RGRP-RICH-ATTR-MASK AND _RGRP-CELL-ATTRS !
    _RGRP-CELL @ CELL-CP@ _RGRP-ENCODE-CELL? 0= IF 0 EXIT THEN
    _RGRP-CELL @ CELL-FG@ _RGRP-CELL-FG !
    _RGRP-CELL @ CELL-BG@ _RGRP-CELL-BG !
    -1 ;

: _RGRP-STYLE-SAME?  ( -- flag )
    _RGRP-CELL-FG @ _RGRP-RUN-FG @ =
    _RGRP-CELL-BG @ _RGRP-RUN-BG @ = AND
    _RGRP-CELL-ATTRS @ _RGRP-RUN-ATTRS @ = AND ;

: _RGRP-CONTINUES?  ( -- flag )
    _RGRP-STYLE-SAME? 0= IF 0 EXIT THEN
    _RGRP-RUN-TEXT-U @ _RGRP-CELL-U @ _RGRP-UADD? 0= IF
        DROP _RGRP-SET-INVALID 0 EXIT
    THEN
    DUP _RGRP-NEXT-U ! _RGRP-MAX-RUN-U @ U> 0= ;

: _RGRP-APPEND-CELL?  ( -- flag )
    _RGRP-TEXT-USED @ _RGRP-CELL-U @ _RGRP-UADD? 0= IF
        DROP _RGRP-SET-INVALID 0 EXIT
    THEN
    DUP _RGRP-NEXT-TEXT ! _RGRP-TEXT-U @ U> IF
        _RGRP-SET-CAPACITY 0 EXIT
    THEN
    _RGRP-CELL @ CELL-ATTRS@ CELL-A-CONT AND IF
        \ The right half of the lead just written adds only a column.
        _RGRP-PENDING @ 0< 0= IF
            -1 _RGRP-PENDING !
            1 _RGRP-RUN-WIDTH +! -1 EXIT
        THEN
    THEN
    _RGRP-CUT-PENDING
    _RGRP-TEXT-USED @ _RGRP-CELL-U @ + _RGRP-NEXT-TEXT !
    _RGRP-CELL @ CELL-ATTRS@ CELL-A-WIDE AND IF
        _RGRP-TEXT-USED @ _RGRP-PENDING !
    THEN
    _RGRP-CELL-XN @ IF
        _RGRP-TEXT-A @ _RGRP-TEXT-USED @ +
        _RGRP-CELL-XN @ 0 ?DO
            _RGRP-CELL-XA @ I 4 * + L@ SWAP UTF8-ENCODE
        LOOP DROP
    ELSE
        _RGRP-CELL-U @ 1 = IF
            \ Both spans are admitted before scanning.  A single encoded
            \ byte needs only one byte read and write.
            _RGRP-UTF8 C@
            _RGRP-TEXT-A @ _RGRP-TEXT-USED @ + C!
        ELSE
            _RGRP-UTF8 _RGRP-TEXT-A @ _RGRP-TEXT-USED @ +
                _RGRP-CELL-U @ CMOVE
        THEN
    THEN
    _RGRP-NEXT-TEXT @ _RGRP-TEXT-USED !
    _RGRP-RUN-TEXT-U @ _RGRP-CELL-U @ + _RGRP-RUN-TEXT-U !
    1 _RGRP-RUN-WIDTH +!
    -1 ;

\ Feed the cell's first scalar to the run's segmenter: false when it
\ would join the run's last character, so a new run must start here.
: _RGRP-SEG-FIRST?  ( -- break? )
    _RGRP-CELL @ CELL-ATTRS@ CELL-A-CONT AND IF
        _RGRP-PENDING @ 0< 0= _RGRP-RUN-OPEN @ AND IF -1 EXIT THEN
    THEN
    _RGRP-CELL-CP @ DUP 0x20 0x7F WITHIN IF DROP 0 ELSE UP-PROPS THEN
    _RGRP-SEG GR-BREAK? ;

\ The cluster's other scalars stay in the character just begun.
: _RGRP-SEG-REST  ( -- )
    _RGRP-CELL-XN @ 2 < IF EXIT THEN
    _RGRP-CELL-XN @ 1 DO
        _RGRP-CELL-XA @ I 4 * + L@ UP-PROPS _RGRP-SEG GR-BREAK? DROP
    LOOP ;

\ =====================================================================
\ Reference plan
\ =====================================================================
\
\ A build may be given a reference plan: the runs another build of this
\ planner made for whole surface rows, from the same planes, with the same
\ menu claims, only claims this build also has, and the same run text limit.
\ The caller vouches for that origin; the planner checks the reference's
\ shape.
\
\ A run this build opens at a column where the reference has a run is that
\ run whenever it ends inside the scan and no claim count changes inside it.
\ Both builds open it from the same state on the same cell and read the same
\ cells after it.  Whatever ended the reference's run ends this build's run
\ at the same cell: a claim the reference had is one this build has, a
\ style, the text limit or a joining character is decided by the same run
\ and cell, and the surface edge is the scan's edge.  So the run takes the
\ reference's width and text instead of reading its cells again, and the
\ scan resumes after it.

VARIABLE _RGRP-RP-I         \ the next reference run to consider
VARIABLE _RGRP-RP-ROW
VARIABLE _RGRP-RP-COL
VARIABLE _RGRP-RP-ITEM
VARIABLE _RGRP-RP-W
VARIABLE _RGRP-RP-O
VARIABLE _RGRP-RP-U

\ Negative before the scan's cell, zero at it, positive after it.
: _RGRP-RP-ORDER  ( item -- n )
    DUP _RTE-LPI.ROW @ _RGRP-RP-ROW @ - ?DUP IF NIP EXIT THEN
    _RTE-LPI.COL @ _RGRP-RP-COL @ - ;

\ The reference's run at the scan's cell, or 0.  Runs come row by row, left
\ to right, and the visible ones first, so each search resumes where the
\ last one stopped and ends at the first hidden run.
: _RGRP-RP-RUN  ( -- item|0 )
    _RGRP-SCAN-Y @ _RGRP-ROW @ + _RGRP-RP-ROW !
    _RGRP-SCAN-X @ _RGRP-COL @ + _RGRP-RP-COL !
    BEGIN
        _RGRP-RP-I @ _RGRP-RP-COUNT @ U< 0= IF 0 EXIT THEN
        _RGRP-RP-I @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE *
            _RGRP-RP-ITEMS-A @ +
        DUP _RTE-LPI.VISIBLE @ 0= IF
            DROP _RGRP-RP-COUNT @ _RGRP-RP-I ! 0 EXIT
        THEN
        DUP _RGRP-RP-ORDER DUP 0<
    WHILE
        2DROP 1 _RGRP-RP-I +!
    REPEAT
    IF DROP 0 THEN ;

\ Whether the reference's run INDEX is visible and on a row above the scan.
: _RGRP-RP-ABOVE?  ( index -- flag )
    RTE-GLYPH-RUN-PLAN-ITEM-SIZE * _RGRP-RP-ITEMS-A @ +
    DUP _RTE-LPI.VISIBLE @ 0= IF DROP 0 EXIT THEN
    _RTE-LPI.ROW @ _RGRP-SCAN-Y @ < ;

\ Start the search at the reference's first run on the scan's first row,
\ found by halving: the runs above the scan all come first.
: _RGRP-RP-START  ( -- )
    0 _RGRP-RP-COUNT @
    BEGIN 2DUP U< WHILE
        2DUP + 1 RSHIFT
        DUP _RGRP-RP-ABOVE? IF 1+ ROT DROP SWAP ELSE NIP THEN
    REPEAT
    DROP _RGRP-RP-I ! ;

\ True when no column after the scan's, up to WIDTH columns from it, has a
\ difference entry that is not zero.
: _RGRP-QUIET?  ( width -- flag )
    _RGRP-WORK-ACTIVE @ 0= IF DROP -1 EXIT THEN
    1- DUP 0= IF DROP -1 EXIT THEN
    _RGRP-COL @ 1+ _RGRP-DIFF-AT SWAP 0 ?DO
        DUP @ IF DROP 0 UNLOOP EXIT THEN
        _RGRP-PAIRED @ IF DUP 8 + @ IF DROP 0 UNLOOP EXIT THEN THEN
        _RGRP-DIFF-STRIDE @ +
    LOOP DROP -1 ;

\ The reference run's shape, as any run this planner makes has it, for a
\ run whose width is already known to fit.
: _RGRP-RP-SHAPE?  ( -- flag )
    _RGRP-RP-ITEM @ _RTE-LPI.HEIGHT @ 1 <> IF 0 EXIT THEN
    _RGRP-RP-I @ RGRP-TEXT-REF-SIZE * _RGRP-RP-REFS-A @ +
        DUP RGRP-TEXT-REF-OFFSET@ _RGRP-RP-O !
        RGRP-TEXT-REF-LENGTH@ _RGRP-RP-U !
    _RGRP-RP-U @ _RGRP-RP-ITEM @ _RTE-LPI.TEXT-CAPACITY @ <> IF 0 EXIT THEN
    _RGRP-RP-U @ 0= IF 0 EXIT THEN
    _RGRP-RP-U @ _RGRP-MAX-RUN-U @ U> IF 0 EXIT THEN
    _RGRP-RP-O @ _RGRP-RP-U @ _RGRP-UADD? 0= IF DROP 0 EXIT THEN
        _RGRP-RP-TEXT-U @ U> 0= ;

\ Text capacity is the one bound a scan of the run checks cell by cell: a
\ wide character later cut to a space, or a continuation's reserved byte,
\ can make it check more than the run's final text.  No such check can fail
\ while two more cells of the largest size still fit after the run's text,
\ so with less room than that the run is read as usual and fails, or not,
\ exactly as a scan does.  The run count's bounds are CLOSE-RUN's own.
: _RGRP-RP-ROOM?  ( -- flag )
    _RGRP-RUN-TEXT-O @ _RGRP-RP-U @ _RGRP-UADD? 0= IF DROP 0 EXIT THEN
    _RGRP-MAX-RUN-U @ 2* _RGRP-UADD? 0= IF DROP 0 EXIT THEN
    _RGRP-TEXT-U @ U> 0= ;

\ After the scan opened a run with this cell, take the reference's run
\ here when it is that run.  True unless the reference is malformed or the
\ run cannot be closed.
: _RGRP-ADOPT?  ( -- flag )
    _RGRP-RP-RUN DUP 0= IF DROP -1 EXIT THEN _RGRP-RP-ITEM !
    \ A run of one cell is whole already, and one that ends past the scan
    \ is not this build's.
    _RGRP-RP-ITEM @ _RTE-LPI.WIDTH @ DUP _RGRP-RP-W !
        2 _RGRP-SCAN-W @ _RGRP-COL @ - 1+ WITHIN 0= IF -1 EXIT THEN
    _RGRP-RP-SHAPE? 0= IF _RGRP-SET-INVALID 0 EXIT THEN
    _RGRP-RP-W @ _RGRP-QUIET? 0= IF -1 EXIT THEN
    _RGRP-RP-ROOM? 0= IF -1 EXIT THEN
    _RGRP-RP-TEXT-A @ _RGRP-RP-O @ +
        _RGRP-TEXT-A @ _RGRP-RUN-TEXT-O @ + _RGRP-RP-U @ MOVE
    _RGRP-RUN-TEXT-O @ _RGRP-RP-U @ + _RGRP-TEXT-USED !
    _RGRP-RP-U @ _RGRP-RUN-TEXT-U !
    _RGRP-RP-W @ _RGRP-RUN-WIDTH !
    -1 _RGRP-PENDING !
    _RGRP-RP-W @ 1- _RGRP-COL +!
    _RGRP-CLOSE-RUN? ;

\ =====================================================================
\ Plain cells
\ =====================================================================
\
\ Most cells are printable ASCII in the style of the run before them.
\ After the general path below adds such a cell to an open run, each next
\ cell of that kind, at a column where no claim begins or ends, would take
\ the general path to an end known in advance.  The claim counts, and with
\ them the plane read, stay as they are.  The cell's attributes pass every
\ check, and its colours and attributes are the run's, so the run goes on.
\ Its text is its one byte, a space for an empty cell.  The segmenter,
\ given an ordinary character after an ordinary character, breaks before
\ it and keeps its state (GR-BREAK?), so no character joins.  Only the run
\ text limit and the text room can stop the run.  Such cells are appended
\ here directly.  A cell of any other kind, or at a claim's edge, the
\ limit, the room or the scan's end, is left to the general path.

VARIABLE _RGRP-PLAIN-STYLE  \ the style of the open run's plain cells
VARIABLE _RGRP-PLAIN-N      \ the plain cells appended to it so far

\ CELL's text byte when it is a plain cell of the open run, else -1.
: _RGRP-PLAIN-BYTE  ( cell -- byte|-1 )
    DUP CELL-STYLE@ _RGRP-PLAIN-STYLE @ <> IF DROP -1 EXIT THEN
    CELL-CP@ DUP 0= IF DROP 32 THEN
    _RGRP-REGION-F @ RTE-REGION-GROUND AND IF
        _RGRP-RUN-ATTRS @ 0= OVER 32 = AND IF DROP -1 EXIT THEN
    THEN
    DUP 0x20 0x7F WITHIN IF EXIT THEN
    DROP -1 ;

\ Whether no claim begins or ends at COLUMN.
: _RGRP-COLUMN-QUIET?  ( column -- flag )
    _RGRP-WORK-ACTIVE @ 0= IF DROP -1 EXIT THEN
    _RGRP-DIFF-AT DUP @
    _RGRP-PAIRED @ IF SWAP 8 + @ OR ELSE NIP THEN 0= ;

\ The plain cells the open run can still take, a byte each: up to the
\ scan's end, the run text limit and the text room.
: _RGRP-PLAIN-ROOM  ( -- n )
    _RGRP-SCAN-W @ _RGRP-COL @ - 1-
    _RGRP-MAX-RUN-U @ _RGRP-RUN-TEXT-U @ - MIN
    _RGRP-TEXT-U @ _RGRP-TEXT-USED @ - MIN ;

\ The cell the general path just added: when the run is open and the cell
\ is plain in it, append the plain cells after it.
: _RGRP-PLAIN-CELLS  ( -- )
    _RGRP-RUN-OPEN @ 0= IF EXIT THEN
    0 _RGRP-RUN-FG @ _RGRP-RUN-BG @ _RGRP-RUN-ATTRS @ CELL-MAKE
        CELL-STYLE@ _RGRP-PLAIN-STYLE !
    _RGRP-CELL @ _RGRP-PLAIN-BYTE 0< IF EXIT THEN
    0 _RGRP-PLAIN-N !
    _RGRP-COL @ _RGRP-CELL-AT 8 +             ( next-cell )
    _RGRP-TEXT-A @ _RGRP-TEXT-USED @ +        ( next-cell next-byte )
    _RGRP-PLAIN-ROOM 0 ?DO
        _RGRP-COL @ 1+ I + _RGRP-COLUMN-QUIET? 0= IF LEAVE THEN
        OVER I 8 * + @ _RGRP-PLAIN-BYTE DUP 0< IF DROP LEAVE THEN
        OVER I + C!
        1 _RGRP-PLAIN-N +!
    LOOP 2DROP
    _RGRP-PLAIN-N @ DUP _RGRP-COL +! DUP _RGRP-TEXT-USED +!
    DUP _RGRP-RUN-TEXT-U +! _RGRP-RUN-WIDTH +! ;

\ True when the current cell is a plain blank space in a GROUND region
\ (painted by the terminal's opaque look surface rather than a GLYPH_RUN).
: _RGRP-GROUND-BLANK?  ( -- flag )
    _RGRP-REGION-F @ RTE-REGION-GROUND AND 0= IF 0 EXIT THEN
    _RGRP-CELL-XN @ 0<> IF 0 EXIT THEN
    _RGRP-CELL-ATTRS @ 0<> IF 0 EXIT THEN
    _RGRP-CELL @ CELL-ATTRS@ CELL-A-CONT CELL-A-WIDE OR AND 0<> IF 0 EXIT THEN
    _RGRP-CELL-CP @ DUP 0= SWAP 32 = OR ;

: _RGRP-RESIDUAL-CELL?  ( -- flag )
    _RGRP-LOAD-CELL? 0= IF 0 EXIT THEN
    _RGRP-GROUND-BLANK? IF
        _RGRP-CLOSE-RUN? EXIT
    THEN
    _RGRP-RUN-OPEN @ IF
        _RGRP-CONTINUES? 0= IF
            _RGRP-STATUS @ RGRP-S-OK <> IF 0 EXIT THEN
            _RGRP-CLOSE-RUN? 0= IF 0 EXIT THEN
        THEN
    THEN
    _RGRP-RUN-OPEN @ 0= IF _RGRP-SEG GR-RESET THEN
    _RGRP-SEG-FIRST? 0= IF
        _RGRP-CLOSE-RUN? 0= IF 0 EXIT THEN
        _RGRP-SEG GR-RESET _RGRP-SEG-FIRST? DROP
    THEN
    _RGRP-SEG-REST
    _RGRP-RUN-OPEN @ IF
        _RGRP-APPEND-CELL? 0= IF 0 EXIT THEN
    ELSE
        _RGRP-OPEN-RUN
        _RGRP-APPEND-CELL? 0= IF 0 EXIT THEN
        _RGRP-RP-COUNT @ _RGRP-REGION-F @ RTE-REGION-GROUND AND 0= AND IF
            _RGRP-ADOPT? 0= IF 0 EXIT THEN
        THEN
    THEN
    _RGRP-PLAIN-CELLS -1 ;

: _RGRP-ADVANCE-ACTIVE?  ( difference -- flag )
    _RGRP-ACTIVE @ SWAP _RGRP-SADD? 0= IF
        DROP _RGRP-SET-INVALID 0 EXIT
    THEN
    DUP 0< IF DROP _RGRP-SET-INVALID 0 EXIT THEN
    _RGRP-ACTIVE !
    -1 ;

: _RGRP-ADVANCE-MENU?  ( difference -- flag )
    _RGRP-MENU-ACTIVE @ SWAP _RGRP-SADD? 0= IF
        DROP _RGRP-SET-INVALID 0 EXIT
    THEN
    DUP 0< IF DROP _RGRP-SET-INVALID 0 EXIT THEN
    _RGRP-MENU-ACTIVE !
    -1 ;

\ Most columns start and end no claim.  Adding zero can neither overflow
\ nor make a count negative, and each count was checked when it last
\ changed, so a column whose entries are all zero needs no checked add.
: _RGRP-ADVANCE-COLUMN?  ( column -- flag )
    _RGRP-DIFF-AT
    DUP @ _RGRP-PAIRED @ IF OVER 8 + @ OR THEN 0= IF DROP -1 EXIT THEN
    DUP @ _RGRP-ADVANCE-ACTIVE? 0= IF
        DROP 0 EXIT
    THEN
    _RGRP-PAIRED @ IF 8 + @ _RGRP-ADVANCE-MENU? ELSE DROP -1 THEN ;

\ Inside a claim a column whose entries are zero changes nothing: the run
\ is already closed and both counts stay as they are.  Move to the column
\ before the next one whose entries are not zero, or to the last column.
: _RGRP-SKIP-CLAIMED  ( -- )
    _RGRP-COL @ 1+ DUP _RGRP-DIFF-AT
    BEGIN
        OVER _RGRP-SCAN-W @ U< IF
            DUP @ _RGRP-PAIRED @ IF OVER 8 + @ OR THEN 0=
        ELSE 0 THEN
    WHILE
        _RGRP-DIFF-STRIDE @ + SWAP 1+ SWAP
    REPEAT
    DROP 1- _RGRP-COL ! ;

: _RGRP-SCAN-ROW?  ( -- flag )
    0 _RGRP-ACTIVE ! 0 _RGRP-MENU-ACTIVE !
    _RGRP-WORK-ACTIVE @ IF
        _RGRP-ROW @ _RGRP-APPLY-ROW-EVENTS? 0= IF
            _RGRP-SET-INVALID 0 EXIT
        THEN
    THEN
    _RGRP-SCAN-W @ 0 ?DO
        I _RGRP-COL !
        _RGRP-WORK-ACTIVE @ IF
            I _RGRP-ADVANCE-COLUMN? 0= IF
                0 UNLOOP EXIT
            THEN
        THEN
        _RGRP-ACTIVE @ IF
            _RGRP-CLOSE-RUN? 0= IF 0 UNLOOP EXIT THEN
            _RGRP-SKIP-CLAIMED
        ELSE
            _RGRP-RESIDUAL-CELL? 0= IF 0 UNLOOP EXIT THEN
        THEN
        \ A claim skipped or a run taken whole moves the scan on.
        _RGRP-COL @ I - 1+
    +LOOP
    _RGRP-CLOSE-RUN? 0= IF 0 EXIT THEN
    _RGRP-WORK-ACTIVE @ IF
        _RGRP-SCAN-W @ _RGRP-ADVANCE-COLUMN? 0= IF 0 EXIT THEN
        _RGRP-ACTIVE @ _RGRP-MENU-ACTIVE @ OR IF
            _RGRP-SET-INVALID 0 EXIT
        THEN
    THEN
    -1 ;

: _RGRP-SCAN?  ( -- flag )
    _RGRP-SCAN-H @ 0 ?DO
        I _RGRP-ROW !
        _RGRP-SCAN-ROW? 0= IF 0 UNLOOP EXIT THEN
    LOOP
    -1 ;

: _RGRP-PUBLISH-PLAN?  ( -- flag )
    _RGRP-RUN-COUNT @ 0= IF -1 EXIT THEN
    _RGRP-PLAN-CAPACITY? 0= IF 0 EXIT THEN
    _RGRP-RUN-COUNT @ RTE-GLYPH-RUN-PLAN-ITEM-SIZE
        _RGRP-UMUL? 0= IF DROP _RGRP-SET-INVALID 0 EXIT THEN
    _RGRP-NEXT-U !
    _RGRP-PLAN-A @ RTE-GLYPH-RUN-PLAN-SIZE 0 FILL
    _RGRP-OWNER @ _RGRP-PLAN-A @ _RTE-LP.OWNER !
    _RGRP-OWNER-GEN @ _RGRP-PLAN-A @ _RTE-LP.GENERATION !
    _RGRP-SURFACE-W @ _RGRP-PLAN-A @ _RTE-LP.SURFACE-COLS !
    _RGRP-SURFACE-H @ _RGRP-PLAN-A @ _RTE-LP.SURFACE-ROWS !
    _RGRP-REGION-ID @ _RGRP-PLAN-A @ _RTE-LP.REGION-ID !
    _RGRP-REGION-X @ _RGRP-PLAN-A @ _RTE-LP.REGION-X !
    _RGRP-REGION-Y @ _RGRP-PLAN-A @ _RTE-LP.REGION-Y !
    _RGRP-REGION-W @ _RGRP-PLAN-A @ _RTE-LP.REGION-COLS !
    _RGRP-REGION-H @ _RGRP-PLAN-A @ _RTE-LP.REGION-ROWS !
    _RGRP-CLIP-X @ _RGRP-PLAN-A @ _RTE-LP.CLIP-X !
    _RGRP-CLIP-Y @ _RGRP-PLAN-A @ _RTE-LP.CLIP-Y !
    _RGRP-CLIP-W @ _RGRP-PLAN-A @ _RTE-LP.CLIP-COLS !
    _RGRP-CLIP-H @ _RGRP-PLAN-A @ _RTE-LP.CLIP-ROWS !
    _RGRP-REGION-Z @ _RGRP-PLAN-A @ _RTE-LP.REGION-Z !
    _RGRP-REGION-F @ _RGRP-PLAN-A @ _RTE-LP.REGION-FLAGS !
    _RGRP-ITEMS-A @ _RGRP-PLAN-A @ _RTE-LP.ITEMS-A !
    _RGRP-NEXT-U @ _RGRP-PLAN-A @ _RTE-LP.ITEMS-U !
    -1 ;

\ =====================================================================
\ Build boundary
\ =====================================================================

: _RGRP-RESET-BUILD  ( -- )
    0 _RGRP-WORK-ACTIVE ! 0 _RGRP-EVENT-COUNT !
    0 _RGRP-RUN-COUNT ! 0 _RGRP-TEXT-USED !
    0 _RGRP-ALIGNED-TEXT ! 0 _RGRP-MAX-RUN-TEXT !
    0 _RGRP-LAST-OBJECT ! 0 _RGRP-RUN-OPEN ! -1 _RGRP-PENDING !
    0 _RGRP-RP-I ! _RGRP-RP-COUNT @ IF _RGRP-RP-START THEN ;

: _RGRP-FAIL-RESULT  ( -- 0 0 0 0 0 status )
    _RGRP-CLEAR-MUTABLE
    0 0 0 0 0 _RGRP-STATUS @ ;

: _RGRP-SUCCESS-RESULT  ( -- count text aligned max last status )
    _RGRP-RUN-COUNT @
    _RGRP-TEXT-USED @
    _RGRP-ALIGNED-TEXT @
    _RGRP-MAX-RUN-TEXT @
    _RGRP-LAST-OBJECT @
    RGRP-S-OK ;

: _RGRP-BUILD-BODY  ( -- count text aligned max last status )
    RGRP-S-OK _RGRP-STATUS !
    0 _RGRP-RANGES-VALID !
    _RGRP-LOAD-REQUEST
    _RGRP-RANGE-AUTHORITY? 0= IF
        _RGRP-SET-INVALID _RGRP-FAIL-RESULT EXIT
    THEN
    _RGRP-SCALARS? 0= IF _RGRP-SET-INVALID _RGRP-FAIL-RESULT EXIT THEN
    _RGRP-CAPACITIES
    _RGRP-CLEAR-PLAN
    _RGRP-RESET-BUILD
    _RGRP-BUILD-EVENTS? 0= IF
        _RGRP-STATUS @ RGRP-S-OK = IF _RGRP-SET-INVALID THEN
        _RGRP-FAIL-RESULT EXIT
    THEN
    _RGRP-SCAN? 0= IF
        _RGRP-STATUS @ RGRP-S-OK = IF _RGRP-SET-INVALID THEN
        _RGRP-FAIL-RESULT EXIT
    THEN
    _RGRP-PUBLISH-PLAN? 0= IF
        _RGRP-STATUS @ RGRP-S-OK = IF _RGRP-SET-INVALID THEN
        _RGRP-FAIL-RESULT EXIT
    THEN
    _RGRP-SUCCESS-RESULT ;

: _RGRP-SCRUB  ( -- )
    0 _RGRP-Q ! 0 _RGRP-OWNER ! 0 _RGRP-OWNER-GEN !
    0 _RGRP-SURFACE-W ! 0 _RGRP-SURFACE-H !
    0 _RGRP-REGION-ID ! 0 _RGRP-REGION-X ! 0 _RGRP-REGION-Y !
    0 _RGRP-REGION-W ! 0 _RGRP-REGION-H !
    0 _RGRP-CLIP-X ! 0 _RGRP-CLIP-Y !
    0 _RGRP-CLIP-W ! 0 _RGRP-CLIP-H ! 0 _RGRP-REGION-Z !
    0 _RGRP-REGION-F ! 0 _RGRP-OBJECT-Z ! 0 _RGRP-FIRST-ID !
    0 _RGRP-MAX-RUN-U ! 0 _RGRP-CLAIMS-A ! 0 _RGRP-CLAIMS-U !
    0 _RGRP-HEADS-A ! 0 _RGRP-HEADS-U !
    0 _RGRP-EVENTS-A ! 0 _RGRP-EVENTS-U !
    0 _RGRP-DIFF-A ! 0 _RGRP-DIFF-U !
    0 _RGRP-PLAN-A ! 0 _RGRP-PLAN-U !
    0 _RGRP-ITEMS-A ! 0 _RGRP-ITEMS-U !
    0 _RGRP-REFS-A ! 0 _RGRP-REFS-U !
    0 _RGRP-TEXT-A ! 0 _RGRP-TEXT-U !
    0 _RGRP-PLANE-A ! 0 _RGRP-PLANE-W ! 0 _RGRP-PLANE-H !
    0 _RGRP-PLANE-U ! 0 _RGRP-PLANE-CHECK-A !
    0 _RGRP-PAIRED ! 0 _RGRP-MENU-CLAIMS ! 0 _RGRP-RESIDUE-A !
    0 _RGRP-REFERENCE ! 0 _RGRP-RP-ITEMS-A ! 0 _RGRP-RP-COUNT !
    0 _RGRP-RP-REFS-A ! 0 _RGRP-RP-TEXT-A ! 0 _RGRP-RP-TEXT-U !
    0 _RGRP-RP-I ! 0 _RGRP-RP-ROW ! 0 _RGRP-RP-COL !
    0 _RGRP-RP-ITEM ! 0 _RGRP-RP-W ! 0 _RGRP-RP-O ! 0 _RGRP-RP-U !
    0 _RGRP-REGION-COL-END ! 0 _RGRP-REGION-ROW-END !
    0 _RGRP-CLIP-COL-END ! 0 _RGRP-CLIP-ROW-END !
    0 _RGRP-SCAN-X ! 0 _RGRP-SCAN-Y !
    0 _RGRP-SCAN-W ! 0 _RGRP-SCAN-H !
    0 _RGRP-SCAN-COL-END ! 0 _RGRP-SCAN-ROW-END !
    0 _RGRP-CLAIM-COUNT ! 0 _RGRP-HEAD-CAP !
    0 _RGRP-EVENT-CAP ! 0 _RGRP-DIFF-CAP !
    0 _RGRP-ITEM-CAP ! 0 _RGRP-REF-CAP ! 0 _RGRP-DIFF-STRIDE !
    0 _RGRP-RANGES-VALID ! 0 _RGRP-SCREEN-AUTHORIZED !
    0 _RGRP-STATUS !
    0 _RGRP-CHECK-A ! 0 _RGRP-CHECK-U !
    0 _RGRP-WORK-ACTIVE ! 0 _RGRP-EVENT-COUNT !
    0 _RGRP-CLAIM ! 0 _RGRP-CLAIM-I !
    0 _RGRP-CLAIM-ROW0 ! 0 _RGRP-CLAIM-COL0 !
    0 _RGRP-CLAIM-ROW1 ! 0 _RGRP-CLAIM-COL1 !
    0 _RGRP-IROW0 ! 0 _RGRP-ICOL0 ! 0 _RGRP-IROW1 ! 0 _RGRP-ICOL1 !
    0 _RGRP-EVENT-ROW ! 0 _RGRP-EVENT-CLAIM !
    0 _RGRP-EVENT-DELTA ! 0 _RGRP-EVENT ! 0 _RGRP-HEAD !
    0 _RGRP-SADD-A ! 0 _RGRP-SADD-B ! 0 _RGRP-SADD-SUM !
    0 _RGRP-DIFF-I ! 0 _RGRP-DIFF-DELTA ! 0 _RGRP-EVENT-LINK !
    0 _RGRP-EVENT-CLAIM-I ! 0 _RGRP-REL-COL0 ! 0 _RGRP-REL-COL1 !
    0 _RGRP-ACTIVE ! 0 _RGRP-MENU-ACTIVE !
    0 _RGRP-ROW ! 0 _RGRP-COL !
    0 _RGRP-RUN-COUNT ! 0 _RGRP-TEXT-USED !
    0 _RGRP-ALIGNED-TEXT ! 0 _RGRP-MAX-RUN-TEXT !
    0 _RGRP-LAST-OBJECT ! 0 _RGRP-RUN-OPEN ! -1 _RGRP-PENDING !
    0 _RGRP-RUN-ROW ! 0 _RGRP-RUN-COL ! 0 _RGRP-RUN-WIDTH !
    0 _RGRP-RUN-TEXT-O ! 0 _RGRP-RUN-TEXT-U !
    0 _RGRP-RUN-FG ! 0 _RGRP-RUN-BG ! 0 _RGRP-RUN-ATTRS !
    0 _RGRP-CELL ! 0 _RGRP-CELL-CP ! 0 _RGRP-CELL-U !
    0 _RGRP-CELL-FG ! 0 _RGRP-CELL-BG ! 0 _RGRP-CELL-ATTRS !
    0 _RGRP-CELL-XA ! 0 _RGRP-CELL-XN ! 0 _RGRP-PENDING !
    0 _RGRP-PLAIN-STYLE ! 0 _RGRP-PLAIN-N !
    0 _RGRP-NEXT-U ! 0 _RGRP-NEXT-TEXT ! 0 _RGRP-ALIGNED-ONE !
    0 _RGRP-OBJECT ! 0 _RGRP-ITEM ! 0 _RGRP-REF !
    _RGRP-UTF8 8 0 FILL ;

: _RGRP-BUILD-IN-PLANE
  ( cells-a cols rows -- count text aligned max last status )
    _RGRP-PLANE-H ! _RGRP-PLANE-W ! _RGRP-PLANE-A !
    _RGRP-BUILD-BODY ;

: _RGRP-BUILD-SCOPED
  ( -- count text aligned max last status )
    ['] _RGRP-BUILD-IN-PLANE SCR-WITH-BACK-PLANE ;

: RGRP-BUILD
    ( request -- run-count text-used aligned-text max-run-text last-object status )
    0 _RGRP-PAIRED ! 0 _RGRP-MENU-CLAIMS ! 0 _RGRP-RESIDUE-A !
    0 _RGRP-SCREEN-AUTHORIZED !
    _RGRP-Q !
    _RGRP-Q @ RGRP-REQUEST-SIZE _RGRP-SPAN? 0= IF
        _RGRP-SCRUB 0 0 0 0 0 RGRP-S-INVALID EXIT
    THEN
    ['] _RGRP-BUILD-SCOPED CATCH ?DUP IF
        DROP _RGRP-SET-INVALID _RGRP-FAIL-RESULT
    THEN
    _RGRP-SCRUB ;

: _RGRP-BUILD-FROM-SET-PLANE
  ( -- count text aligned max last status )
    _RGRP-Q @ RGRP-REQUEST-SIZE _RGRP-SPAN?
    _RGRP-PLANE-SPAN? AND 0= IF
        _RGRP-SCRUB 0 0 0 0 0 RGRP-S-INVALID EXIT
    THEN
    ['] _RGRP-BUILD-BODY CATCH ?DUP IF
        DROP _RGRP-SET-INVALID _RGRP-FAIL-RESULT
    THEN
    _RGRP-SCRUB ;

\ RGRP-BUILD-FROM-PLANE is the non-borrowing peer of RGRP-BUILD.  It is for
\ composition code already executing inside SCR-WITH-BACK-PLANE or
\ SCR-WITH-FRAME-PLANES.  The ordinary request authority checks, including
\ disjointness from all screen storage, remain mandatory; only the redundant
\ second plane borrow is omitted.  The supplied address must not outlive the
\ caller's enclosing screen callback.
: RGRP-BUILD-FROM-PLANE
  ( cells-a cols rows request -- count text aligned max last status )
    0 _RGRP-PAIRED ! 0 _RGRP-MENU-CLAIMS ! 0 _RGRP-RESIDUE-A !
    _RGRP-Q !
    _RGRP-PLANE-H ! _RGRP-PLANE-W ! _RGRP-PLANE-A !
    0 _RGRP-SCREEN-AUTHORIZED !
    _RGRP-BUILD-FROM-SET-PLANE ;

\ Internal peer for a caller that has already proved every request span
\ lies in screen-disjoint authority held for the complete plane callback.
\ It retains every other request, overlap, module-ownership, scalar, and
\ capacity check.  Do not expose it as a general plane-reading API.
: _RGRP-BUILD-FROM-AUTHORIZED-PLANE
  ( cells-a cols rows request -- count text aligned max last status )
    0 _RGRP-PAIRED ! 0 _RGRP-MENU-CLAIMS ! 0 _RGRP-RESIDUE-A !
    _RGRP-Q !
    _RGRP-PLANE-H ! _RGRP-PLANE-W ! _RGRP-PLANE-A !
    -1 _RGRP-SCREEN-AUTHORIZED !
    _RGRP-BUILD-FROM-SET-PLANE ;

: _RGRP-BUILD-IN-PAIRED-PLANES
  ( back-a residue-a cols rows draw-generation residue-dirty? -- count text aligned max last status )
    2DROP
    _RGRP-PLANE-H ! _RGRP-PLANE-W !
    _RGRP-RESIDUE-A ! _RGRP-PLANE-A !
    _RGRP-BUILD-BODY ;

: _RGRP-BUILD-PAIRED-SCOPED
  ( -- count text aligned max last status )
    ['] _RGRP-BUILD-IN-PAIRED-PLANES SCR-WITH-PROJECTION-PLANES ;

: RGRP-BUILD-PAIRED
  ( menu-claims request -- count text aligned max last status )
    _RGRP-Q ! _RGRP-MENU-CLAIMS !
    -1 _RGRP-PAIRED ! 0 _RGRP-SCREEN-AUTHORIZED !
    _RGRP-Q @ RGRP-REQUEST-SIZE _RGRP-SPAN? 0= IF
        _RGRP-SCRUB 0 0 0 0 0 RGRP-S-INVALID EXIT
    THEN
    ['] _RGRP-BUILD-PAIRED-SCOPED CATCH ?DUP IF
        DROP _RGRP-SET-INVALID _RGRP-FAIL-RESULT
    THEN
    _RGRP-SCRUB ;

\ These peers require both addresses to remain inside the same enclosing
\ projection borrow.  The internal peer omits only the already-proved screen
\ storage checks; it still validates both planes and every writable span.
: RGRP-BUILD-PAIRED-FROM-PLANES
  ( back-a residue-a cols rows menu-claims request -- count text aligned max last status )
    _RGRP-Q ! _RGRP-MENU-CLAIMS !
    _RGRP-PLANE-H ! _RGRP-PLANE-W !
    _RGRP-RESIDUE-A ! _RGRP-PLANE-A !
    -1 _RGRP-PAIRED ! 0 _RGRP-SCREEN-AUTHORIZED !
    _RGRP-BUILD-FROM-SET-PLANE ;

: _RGRP-BUILD-PAIRED-FROM-AUTHORIZED-PLANES
  ( back-a residue-a cols rows menu-claims request -- count text aligned max last status )
    _RGRP-Q ! _RGRP-MENU-CLAIMS !
    _RGRP-PLANE-H ! _RGRP-PLANE-W !
    _RGRP-RESIDUE-A ! _RGRP-PLANE-A !
    -1 _RGRP-PAIRED ! -1 _RGRP-SCREEN-AUTHORIZED !
    _RGRP-BUILD-FROM-SET-PLANE ;

\ The authorized paired peer that may take runs from REFERENCE, a reference
\ plan as described above, or 0 for none.
: _RGRP-BUILD-PAIRED-WITH-REFERENCE
  ( back-a residue-a cols rows menu-claims reference request -- count text aligned max last status )
    _RGRP-Q ! _RGRP-REFERENCE ! _RGRP-MENU-CLAIMS !
    _RGRP-PLANE-H ! _RGRP-PLANE-W !
    _RGRP-RESIDUE-A ! _RGRP-PLANE-A !
    -1 _RGRP-PAIRED ! -1 _RGRP-SCREEN-AUTHORIZED !
    _RGRP-BUILD-FROM-SET-PLANE ;

CREATE _RGRP-OWNED-END
_RGRP-OWNED-END _RGRP-OWNED-LIMIT !
