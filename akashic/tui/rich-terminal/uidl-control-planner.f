\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  uidl-control-planner.f -- UMSN to neutral rich-control planning
\ =====================================================================
\
\  Builds one initial/all-new RTE CONTROL plan from a canonical UIDL menu
\  snapshot.  This module is a pure, synchronous, caller-bounded adapter:
\  it allocates nothing, calls no facade or transport, and knows no Desk,
\  host, UCTX, or application API.
\
\  Source keys remain in canonical UMSN order in the persistent correlation
\  output.  CONTROL records are independently emitted in the graph order the
\  neutral engine requires: MENUBAR, all MENU controls, then rows grouped by
\  parent and authored ordinal.  Caller lookup and two order banks avoid
\  repeated searches, including legal cases where a parent has a newer source
\  index than its child.  Total work is linear in records, source high-water,
\  validated UTF-8 bytes, and the supplied mutable spans cleared atomically.
\  The one shared neutral plan region retains its signed logical root and
\  independent physical clip; source control geometry is never cropped to
\  impersonate per-control clipping.
\
\  UMSN text remains caller-owned.  CONTROL text pointers borrow it only for
\  an immediate RTE-CONTROL-PREFLIGHT, RTE-HYBRID-PREFLIGHT, or definition
\  phase; the plan and CONTROL bank must not outlive or be used across mutation
\  of that text.  Correlation records are pointer-free and may persist.
\
\  Public build API:
\    RUCP-BUILD
\      ( request -- count text aligned-text max-item-text last-id status )
\
\  Prefix: RUCP- (contract), _RUCP- (implementation)

PROVIDED akashic-tui-rterm-rucp

REQUIRE ../uidl-menu-snapshot.f
REQUIRE engine.f
REQUIRE ../../utils/memory-span.f

0 CONSTANT RUCP-S-OK
1 CONSTANT RUCP-S-CAPACITY
2 CONSTANT RUCP-S-INVALID

: RUCP-STATUS-VALID?  ( status -- flag )  3 U< ;

\ The exact 35-cell request is descriptive, not storage policy.  Every
\ referenced bank is independently caller-sized.
\
\   +0   attachment token       +144 UMSN records address
\   +8   owner                  +152 UMSN records bytes
\   +16  owner generation       +160 UMSN text address
\   +24  UMSN generation        +168 UMSN text bytes
\   +32  surface columns        +176 source-index lookup address
\   +40  surface rows           +184 source-index lookup bytes
\   +48  region ID              +192 order-A address
\   +56  region x               +200 order-A bytes
\   +64  region y               +208 order-B address
\   +72  region columns         +216 order-B bytes
\   +80  region rows            +224 RTE plan address
\   +88  clip x                 +232 RTE plan bytes
\   +96  clip y                 +240 CONTROL bank address
\   +104 clip columns           +248 CONTROL bank bytes
\   +112 clip rows              +256 correlation bank address
\   +120 region z               +264 correlation bank bytes
\   +128 region flags           +272 reserved zero
\   +136 first control ID

: _RUCP-Q.ATTACHMENT  ( q -- a )        ;
: _RUCP-Q.OWNER       ( q -- a )    8 + ;
: _RUCP-Q.OWNER-GEN    ( q -- a )   16 + ;
: _RUCP-Q.SOURCE-GEN   ( q -- a )   24 + ;
: _RUCP-Q.SURFACE-W    ( q -- a )   32 + ;
: _RUCP-Q.SURFACE-H    ( q -- a )   40 + ;
: _RUCP-Q.REGION-ID    ( q -- a )   48 + ;
: _RUCP-Q.REGION-X     ( q -- a )   56 + ;
: _RUCP-Q.REGION-Y     ( q -- a )   64 + ;
: _RUCP-Q.REGION-W     ( q -- a )   72 + ;
: _RUCP-Q.REGION-H     ( q -- a )   80 + ;
: _RUCP-Q.CLIP-X       ( q -- a )   88 + ;
: _RUCP-Q.CLIP-Y       ( q -- a )   96 + ;
: _RUCP-Q.CLIP-W       ( q -- a )  104 + ;
: _RUCP-Q.CLIP-H       ( q -- a )  112 + ;
: _RUCP-Q.REGION-Z     ( q -- a )  120 + ;
: _RUCP-Q.REGION-F     ( q -- a )  128 + ;
: _RUCP-Q.FIRST-ID     ( q -- a )  136 + ;
: _RUCP-Q.RECORDS-A    ( q -- a )  144 + ;
: _RUCP-Q.RECORDS-U    ( q -- a )  152 + ;
: _RUCP-Q.TEXT-A       ( q -- a )  160 + ;
: _RUCP-Q.TEXT-U       ( q -- a )  168 + ;
: _RUCP-Q.LOOKUP-A     ( q -- a )  176 + ;
: _RUCP-Q.LOOKUP-U     ( q -- a )  184 + ;
: _RUCP-Q.ORDER-A      ( q -- a )  192 + ;
: _RUCP-Q.ORDER-U      ( q -- a )  200 + ;
: _RUCP-Q.ORDER2-A     ( q -- a )  208 + ;
: _RUCP-Q.ORDER2-U     ( q -- a )  216 + ;
: _RUCP-Q.PLAN-A       ( q -- a )  224 + ;
: _RUCP-Q.PLAN-U       ( q -- a )  232 + ;
: _RUCP-Q.CONTROLS-A   ( q -- a )  240 + ;
: _RUCP-Q.CONTROLS-U   ( q -- a )  248 + ;
: _RUCP-Q.CORR-A       ( q -- a )  256 + ;
: _RUCP-Q.CORR-U       ( q -- a )  264 + ;
: _RUCP-Q.RESERVED     ( q -- a )  272 + ;

280 CONSTANT RUCP-REQUEST-SIZE

: RUCP-REQUEST-BYTES  ( -- bytes )  RUCP-REQUEST-SIZE ;

: RUCP-REQUEST-CLEAR  ( request -- )
    RUCP-REQUEST-SIZE 0 FILL ;

: RUCP-REQUEST-IDENTITY!
    ( attachment owner owner-generation source-generation first-id q -- )
    >R
    R@ _RUCP-Q.FIRST-ID !
    R@ _RUCP-Q.SOURCE-GEN !
    R@ _RUCP-Q.OWNER-GEN !
    R@ _RUCP-Q.OWNER !
    R> _RUCP-Q.ATTACHMENT ! ;

: RUCP-REQUEST-REGION!
    ( surface-cols surface-rows id x y cols rows clip-x clip-y clip-cols clip-rows z flags q -- )
    >R
    R@ _RUCP-Q.REGION-F ! R@ _RUCP-Q.REGION-Z !
    R@ _RUCP-Q.CLIP-H ! R@ _RUCP-Q.CLIP-W !
    R@ _RUCP-Q.CLIP-Y ! R@ _RUCP-Q.CLIP-X !
    R@ _RUCP-Q.REGION-H ! R@ _RUCP-Q.REGION-W !
    R@ _RUCP-Q.REGION-Y ! R@ _RUCP-Q.REGION-X !
    R@ _RUCP-Q.REGION-ID ! R@ _RUCP-Q.SURFACE-H !
    R> _RUCP-Q.SURFACE-W ! ;

: RUCP-REQUEST-SOURCE!
    ( records-a records-u text-a text-u request -- )
    >R
    R@ _RUCP-Q.TEXT-U ! R@ _RUCP-Q.TEXT-A !
    R@ _RUCP-Q.RECORDS-U ! R> _RUCP-Q.RECORDS-A ! ;

: RUCP-REQUEST-WORK!
    ( lookup-a lookup-u order-a order-u order2-a order2-u request -- )
    >R
    R@ _RUCP-Q.ORDER2-U ! R@ _RUCP-Q.ORDER2-A !
    R@ _RUCP-Q.ORDER-U ! R@ _RUCP-Q.ORDER-A !
    R@ _RUCP-Q.LOOKUP-U ! R> _RUCP-Q.LOOKUP-A ! ;

: RUCP-REQUEST-OUTPUT!
    ( plan-a plan-u controls-a controls-u corr-a corr-u request -- )
    >R
    R@ _RUCP-Q.CORR-U ! R@ _RUCP-Q.CORR-A !
    R@ _RUCP-Q.CONTROLS-U ! R@ _RUCP-Q.CONTROLS-A !
    R@ _RUCP-Q.PLAN-U ! R> _RUCP-Q.PLAN-A ! ;

\ Source-index lookup work is indexed directly by UMSN source index.
\ RECORD is borrowed only during BUILD.  CONTROL-ID is the parent resolver.
\ COUNT and CURSOR are reusable counting-sort cells.
: _RUCP-L.RECORD      ( lookup -- a )       ;
: _RUCP-L.CONTROL-ID  ( lookup -- a )   8 + ;
: _RUCP-L.COUNT       ( lookup -- a )  16 + ;
: _RUCP-L.CURSOR      ( lookup -- a )  24 + ;

32 CONSTANT RUCP-LOOKUP-ENTRY-SIZE

: RUCP-LOOKUP-ENTRY-BYTES  ( -- bytes )
    RUCP-LOOKUP-ENTRY-SIZE ;

\ Persistent correlation remains in canonical semantic-source order.
\ Including the private attachment token makes equal UIDL pool keys from two
\ live UCTX attachments distinct.  SCOPE is zero for source records and
\ semantic roots; nested producer controls use their root's source-global key
\ so independently allocated child keys remain unambiguous.  LIFECYCLE-
\ GENERATION is zero for UMSN menu controls; producers use a nonzero frozen
\ widget generation for mounted collection controls.  No pointer, geometry,
\ or claim state persists.
: _RUCP-X.ATTACHMENT  ( correlation -- a )       ;
: _RUCP-X.SOURCE      ( correlation -- a )   8 + ;
: _RUCP-X.INDEX       ( correlation -- a )  16 + ;
: _RUCP-X.SUBKEY      ( correlation -- a )  24 + ;
: _RUCP-X.CONTROL-ID  ( correlation -- a )  32 + ;
: _RUCP-X.LIFECYCLE-GENERATION ( correlation -- a ) 40 + ;
: _RUCP-X.SCOPE       ( correlation -- a )  48 + ;

56 CONSTANT RUCP-CORRELATION-SIZE

: RUCP-CORRELATION-BYTES  ( -- bytes )
    RUCP-CORRELATION-SIZE ;

: RUCP-CORRELATION-ATTACHMENT@  ( correlation -- token )
    _RUCP-X.ATTACHMENT @ ;
: RUCP-CORRELATION-SOURCE@  ( correlation -- source )
    _RUCP-X.SOURCE @ ;
: RUCP-CORRELATION-INDEX@  ( correlation -- index )
    _RUCP-X.INDEX @ ;
: RUCP-CORRELATION-SCOPE@  ( correlation -- scope|0 )
    _RUCP-X.SCOPE @ ;
: RUCP-CORRELATION-SUBKEY@  ( correlation -- subkey )
    _RUCP-X.SUBKEY @ ;
: RUCP-CORRELATION-CONTROL-ID@  ( correlation -- id )
    _RUCP-X.CONTROL-ID @ ;
: RUCP-CORRELATION-LIFECYCLE-GENERATION@  ( correlation -- generation|0 )
    _RUCP-X.LIFECYCLE-GENERATION @ ;

\ Local read-only view of the versioned UMSN record contract.
: _RUCP-R.MAGIC       ( r -- a )       ;
: _RUCP-R.ABI         ( r -- a )   8 + ;
: _RUCP-R.BYTES       ( r -- a )  16 + ;
: _RUCP-R.GENERATION  ( r -- a )  24 + ;
: _RUCP-R.SOURCE      ( r -- a )  32 + ;
: _RUCP-R.INDEX       ( r -- a )  40 + ;
: _RUCP-R.SUBKEY      ( r -- a )  48 + ;
: _RUCP-R.PARENT      ( r -- a )  56 + ;
: _RUCP-R.KIND        ( r -- a )  64 + ;
: _RUCP-R.STATE       ( r -- a )  72 + ;
: _RUCP-R.ORDINAL     ( r -- a )  80 + ;
: _RUCP-R.LABEL-O     ( r -- a )  88 + ;
: _RUCP-R.LABEL-U     ( r -- a )  96 + ;
: _RUCP-R.SHORTCUT-O  ( r -- a ) 104 + ;
: _RUCP-R.SHORTCUT-U  ( r -- a ) 112 + ;
: _RUCP-R.RESOLVED    ( r -- a ) 120 + ;

-1 1 RSHIFT CONSTANT _RUCP-LENGTH-MAX
0xFFFFFFFF CONSTANT _RUCP-U32-MAX
2147483647 CONSTANT _RUCP-I32-MAX
-2147483648 CONSTANT _RUCP-I32-MIN

CREATE _RUCP-OWNED-START

VARIABLE _RUCP-Q
VARIABLE _RUCP-ATTACHMENT
VARIABLE _RUCP-OWNER
VARIABLE _RUCP-OWNER-GEN
VARIABLE _RUCP-SOURCE-GEN
VARIABLE _RUCP-SURFACE-W
VARIABLE _RUCP-SURFACE-H
VARIABLE _RUCP-REGION-ID
VARIABLE _RUCP-REGION-X
VARIABLE _RUCP-REGION-Y
VARIABLE _RUCP-REGION-W
VARIABLE _RUCP-REGION-H
VARIABLE _RUCP-CLIP-X
VARIABLE _RUCP-CLIP-Y
VARIABLE _RUCP-CLIP-W
VARIABLE _RUCP-CLIP-H
VARIABLE _RUCP-REGION-Z
VARIABLE _RUCP-REGION-F
VARIABLE _RUCP-FIRST-ID
VARIABLE _RUCP-RECORDS-A
VARIABLE _RUCP-RECORDS-U
VARIABLE _RUCP-TEXT-A
VARIABLE _RUCP-TEXT-U
VARIABLE _RUCP-LOOKUP-A
VARIABLE _RUCP-LOOKUP-U
VARIABLE _RUCP-ORDER-A
VARIABLE _RUCP-ORDER-U
VARIABLE _RUCP-ORDER2-A
VARIABLE _RUCP-ORDER2-U
VARIABLE _RUCP-PLAN-A
VARIABLE _RUCP-PLAN-U
VARIABLE _RUCP-CONTROLS-A
VARIABLE _RUCP-CONTROLS-U
VARIABLE _RUCP-CORR-A
VARIABLE _RUCP-CORR-U

VARIABLE _RUCP-RECORD-COUNT
VARIABLE _RUCP-LOOKUP-CAP
VARIABLE _RUCP-ORDER-CAP
VARIABLE _RUCP-ORDER2-CAP
VARIABLE _RUCP-CONTROL-CAP
VARIABLE _RUCP-CORR-CAP
VARIABLE _RUCP-HIGH-WATER
VARIABLE _RUCP-MENU-COUNT
VARIABLE _RUCP-ROW-COUNT
VARIABLE _RUCP-MENUBAR-COUNT
VARIABLE _RUCP-MENUBAR
VARIABLE _RUCP-EXPECTED-TEXT
VARIABLE _RUCP-TEXT-BYTES
VARIABLE _RUCP-ALIGNED-TEXT
VARIABLE _RUCP-MAX-ITEM-TEXT
VARIABLE _RUCP-LAST-ID
VARIABLE _RUCP-OUTPUT-COUNT
VARIABLE _RUCP-NEXT-ID
VARIABLE _RUCP-MENU-FIRST-ID
VARIABLE _RUCP-STATUS
VARIABLE _RUCP-RANGES-VALID

VARIABLE _RUCP-I
VARIABLE _RUCP-J
VARIABLE _RUCP-RECORD
VARIABLE _RUCP-PRIOR-INDEX
VARIABLE _RUCP-HAVE-PRIOR
VARIABLE _RUCP-KIND
VARIABLE _RUCP-INDEX
VARIABLE _RUCP-PARENT
VARIABLE _RUCP-ORDINAL
VARIABLE _RUCP-ITEM-TEXT
VARIABLE _RUCP-ITEM-ALIGNED
VARIABLE _RUCP-NEXT
VARIABLE _RUCP-LOOKUP
VARIABLE _RUCP-PARENT-RECORD
VARIABLE _RUCP-PARENT-ID
VARIABLE _RUCP-BUCKET
VARIABLE _RUCP-POSITION
VARIABLE _RUCP-TOTAL
VARIABLE _RUCP-OPEN-SEEN
VARIABLE _RUCP-SELECTED-SEEN
VARIABLE _RUCP-OUT-CONTROL
VARIABLE _RUCP-OUT-CORR
VARIABLE _RUCP-CHECK-A
VARIABLE _RUCP-CHECK-U
VARIABLE _RUCP-TEXT-CHECK-A
VARIABLE _RUCP-TEXT-CHECK-U
VARIABLE _RUCP-TEXT-CHECK-I
VARIABLE _RUCP-FIELD-O
VARIABLE _RUCP-FIELD-U

VARIABLE _RUCP-BAR-ROW
VARIABLE _RUCP-BAR-COL
VARIABLE _RUCP-BAR-H
VARIABLE _RUCP-BAR-W
VARIABLE _RUCP-BAR-Z
VARIABLE _RUCP-BAR-ROW-END
VARIABLE _RUCP-BAR-COL-END
VARIABLE _RUCP-REGION-ROW-END
VARIABLE _RUCP-REGION-COL-END
VARIABLE _RUCP-CLIP-ROW-END
VARIABLE _RUCP-CLIP-COL-END
VARIABLE _RUCP-BAR-LOCAL-ROW
VARIABLE _RUCP-BAR-LOCAL-COL

VARIABLE _RUCP-OWNED-LIMIT

: _RUCP-ALIGNED?  ( a -- flag )  7 AND 0= ;

: _RUCP-SPAN?  ( a u -- flag )
    OVER 0<> OVER 0> AND 0= IF 2DROP 0 EXIT THEN
    OVER _RUCP-ALIGNED? 0= IF 2DROP 0 EXIT THEN
    MSPAN-NONWRAPPING? ;

: _RUCP-OPTIONAL-SPAN?  ( a u -- flag )
    DUP 0< IF 2DROP 0 EXIT THEN
    DUP 0= IF DROP 0= EXIT THEN
    _RUCP-SPAN? ;

: _RUCP-BYTE-SPAN?  ( a u -- flag )
    DUP 0< IF 2DROP 0 EXIT THEN
    DUP 0= IF DROP 0= EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    MSPAN-NONWRAPPING? ;

: _RUCP-UADD?  ( a b -- sum flag )
    OVER + DUP ROT U< 0= ;

: _RUCP-UMUL?  ( a b -- product flag )
    UM* DUP IF 2DROP 0 0 EXIT THEN DROP -1 ;

: _RUCP-ALIGN8?  ( exact -- aligned flag )
    7 _RUCP-UADD? 0= IF DROP 0 0 EXIT THEN
    7 INVERT AND -1 ;

: _RUCP-U32?  ( u -- flag )
    DUP 0< IF DROP 0 EXIT THEN _RUCP-U32-MAX U> 0= ;

: _RUCP-I32?  ( n -- flag )
    DUP _RUCP-I32-MIN < IF DROP 0 EXIT THEN _RUCP-I32-MAX > 0= ;

: _RUCP-PAIR-DISJOINT?  ( a u b v -- flag )
    MSPAN-OVERLAP? 0= ;

: _RUCP-OWNED-DISJOINT?  ( a u -- flag )
    DUP 0= IF 2DROP -1 EXIT THEN
    _RUCP-OWNED-LIMIT @ DUP _RUCP-OWNED-START U< IF
        DROP 2DROP 0 EXIT
    THEN
    _RUCP-OWNED-START - >R
    2DUP _RUCP-OWNED-START R> MSPAN-OVERLAP? 0= NIP NIP ;

: _RUCP-RECORD-AT  ( ordinal -- record )
    UMSN-RECORD-SIZE * _RUCP-RECORDS-A @ + ;

: _RUCP-LOOKUP-AT  ( source-index -- lookup )
    RUCP-LOOKUP-ENTRY-SIZE * _RUCP-LOOKUP-A @ + ;

: _RUCP-ORDER-AT  ( ordinal -- address )
    CELLS _RUCP-ORDER-A @ + ;

: _RUCP-ORDER2-AT  ( ordinal -- address )
    CELLS _RUCP-ORDER2-A @ + ;

: _RUCP-CONTROL-AT  ( ordinal -- control )
    RTE-CONTROL-SIZE * _RUCP-CONTROLS-A @ + ;

: _RUCP-CORR-AT  ( source-ordinal -- correlation )
    RUCP-CORRELATION-SIZE * _RUCP-CORR-A @ + ;

: _RUCP-SET-CAPACITY  ( -- )
    _RUCP-STATUS @ RUCP-S-OK = IF RUCP-S-CAPACITY _RUCP-STATUS ! THEN ;

: _RUCP-SET-INVALID  ( -- )  RUCP-S-INVALID _RUCP-STATUS ! ;

: _RUCP-LOAD-REQUEST  ( -- )
    _RUCP-Q @ DUP _RUCP-Q.ATTACHMENT @ _RUCP-ATTACHMENT !
    DUP _RUCP-Q.OWNER @ _RUCP-OWNER !
    DUP _RUCP-Q.OWNER-GEN @ _RUCP-OWNER-GEN !
    DUP _RUCP-Q.SOURCE-GEN @ _RUCP-SOURCE-GEN !
    DUP _RUCP-Q.SURFACE-W @ _RUCP-SURFACE-W !
    DUP _RUCP-Q.SURFACE-H @ _RUCP-SURFACE-H !
    DUP _RUCP-Q.REGION-ID @ _RUCP-REGION-ID !
    DUP _RUCP-Q.REGION-X @ _RUCP-REGION-X !
    DUP _RUCP-Q.REGION-Y @ _RUCP-REGION-Y !
    DUP _RUCP-Q.REGION-W @ _RUCP-REGION-W !
    DUP _RUCP-Q.REGION-H @ _RUCP-REGION-H !
    DUP _RUCP-Q.CLIP-X @ _RUCP-CLIP-X !
    DUP _RUCP-Q.CLIP-Y @ _RUCP-CLIP-Y !
    DUP _RUCP-Q.CLIP-W @ _RUCP-CLIP-W !
    DUP _RUCP-Q.CLIP-H @ _RUCP-CLIP-H !
    DUP _RUCP-Q.REGION-Z @ _RUCP-REGION-Z !
    DUP _RUCP-Q.REGION-F @ _RUCP-REGION-F !
    DUP _RUCP-Q.FIRST-ID @ _RUCP-FIRST-ID !
    DUP _RUCP-Q.RECORDS-A @ _RUCP-RECORDS-A !
    DUP _RUCP-Q.RECORDS-U @ _RUCP-RECORDS-U !
    DUP _RUCP-Q.TEXT-A @ _RUCP-TEXT-A !
    DUP _RUCP-Q.TEXT-U @ _RUCP-TEXT-U !
    DUP _RUCP-Q.LOOKUP-A @ _RUCP-LOOKUP-A !
    DUP _RUCP-Q.LOOKUP-U @ _RUCP-LOOKUP-U !
    DUP _RUCP-Q.ORDER-A @ _RUCP-ORDER-A !
    DUP _RUCP-Q.ORDER-U @ _RUCP-ORDER-U !
    DUP _RUCP-Q.ORDER2-A @ _RUCP-ORDER2-A !
    DUP _RUCP-Q.ORDER2-U @ _RUCP-ORDER2-U !
    DUP _RUCP-Q.PLAN-A @ _RUCP-PLAN-A !
    DUP _RUCP-Q.PLAN-U @ _RUCP-PLAN-U !
    DUP _RUCP-Q.CONTROLS-A @ _RUCP-CONTROLS-A !
    DUP _RUCP-Q.CONTROLS-U @ _RUCP-CONTROLS-U !
    DUP _RUCP-Q.CORR-A @ _RUCP-CORR-A !
    _RUCP-Q.CORR-U @ _RUCP-CORR-U ! ;

: _RUCP-CLIP-ZERO?  ( -- flag )
    _RUCP-CLIP-X @ _RUCP-CLIP-Y @ OR
    _RUCP-CLIP-W @ OR _RUCP-CLIP-H @ OR 0= ;

: _RUCP-SCALARS?  ( -- flag )
    _RUCP-Q @ _RUCP-Q.RESERVED @ IF 0 EXIT THEN
    _RUCP-ATTACHMENT @ 0= _RUCP-OWNER @ 0= OR
    _RUCP-OWNER-GEN @ 0= OR _RUCP-SOURCE-GEN @ 0= OR IF 0 EXIT THEN
    _RUCP-SURFACE-W @ DUP 0= IF DROP 0 EXIT THEN
    _RUCP-U32? 0= IF 0 EXIT THEN
    _RUCP-SURFACE-H @ DUP 0= IF DROP 0 EXIT THEN
    _RUCP-U32? 0= IF 0 EXIT THEN
    _RUCP-REGION-ID @ 0= _RUCP-FIRST-ID @ 0= OR IF 0 EXIT THEN
    _RUCP-REGION-X @ _RUCP-I32? 0= IF 0 EXIT THEN
    _RUCP-REGION-Y @ _RUCP-I32? 0= IF 0 EXIT THEN
    _RUCP-REGION-W @ DUP 0= IF DROP 0 EXIT THEN
    _RUCP-U32? 0= IF 0 EXIT THEN
    _RUCP-REGION-H @ DUP 0= IF DROP 0 EXIT THEN
    _RUCP-U32? 0= IF 0 EXIT THEN
    _RUCP-CLIP-X @ _RUCP-U32? 0= IF 0 EXIT THEN
    _RUCP-CLIP-Y @ _RUCP-U32? 0= IF 0 EXIT THEN
    _RUCP-CLIP-W @ _RUCP-U32? 0= IF 0 EXIT THEN
    _RUCP-CLIP-H @ _RUCP-U32? 0= IF 0 EXIT THEN
    _RUCP-REGION-Z @ _RUCP-I32? 0= IF 0 EXIT THEN
    _RUCP-REGION-F @
        RTE-REGION-VISIBLE RTE-REGION-CLIPPED OR RTE-REGION-GROUND OR
        INVERT AND IF 0 EXIT THEN

    \ Signed i32 origins and positive u32 extents fit the native 64-bit cell.
    _RUCP-REGION-X @ _RUCP-REGION-W @ + _RUCP-REGION-COL-END !
    _RUCP-REGION-Y @ _RUCP-REGION-H @ + _RUCP-REGION-ROW-END !

    _RUCP-REGION-F @ RTE-REGION-CLIPPED AND 0= IF
        _RUCP-CLIP-ZERO? 0= IF 0 EXIT THEN
        \ The surface remains an implicit physical bound; no explicit clip is
        \ encoded unless CLIPPED is set.
        -1 EXIT
    THEN

    \ All-zero clip geometry is the canonical clipped-empty spelling.
    _RUCP-CLIP-ZERO? IF -1 EXIT THEN
    _RUCP-CLIP-W @ 0= _RUCP-CLIP-H @ 0= OR IF 0 EXIT THEN
    _RUCP-CLIP-X @ _RUCP-CLIP-W @ _RUCP-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RUCP-CLIP-COL-END !
    _RUCP-SURFACE-W @ U> IF 0 EXIT THEN
    _RUCP-CLIP-Y @ _RUCP-CLIP-H @ _RUCP-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RUCP-CLIP-ROW-END !
    _RUCP-SURFACE-H @ U> IF 0 EXIT THEN
    _RUCP-CLIP-X @ _RUCP-REGION-X @ < IF 0 EXIT THEN
    _RUCP-CLIP-COL-END @ _RUCP-REGION-COL-END @ > IF 0 EXIT THEN
    _RUCP-CLIP-Y @ _RUCP-REGION-Y @ < IF 0 EXIT THEN
    _RUCP-CLIP-ROW-END @ _RUCP-REGION-ROW-END @ > IF 0 EXIT THEN
    -1 ;

: _RUCP-SPANS-SHAPED?  ( -- flag )
    _RUCP-RECORDS-A @ _RUCP-RECORDS-U @ _RUCP-SPAN? 0= IF 0 EXIT THEN
    _RUCP-RECORDS-U @ UMSN-RECORD-SIZE MOD IF 0 EXIT THEN
    _RUCP-TEXT-A @ _RUCP-TEXT-U @ _RUCP-BYTE-SPAN? 0= IF 0 EXIT THEN
    _RUCP-LOOKUP-A @ _RUCP-LOOKUP-U @
        _RUCP-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _RUCP-LOOKUP-U @ RUCP-LOOKUP-ENTRY-SIZE MOD IF 0 EXIT THEN
    _RUCP-ORDER-A @ _RUCP-ORDER-U @
        _RUCP-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _RUCP-ORDER-U @ 7 AND IF 0 EXIT THEN
    _RUCP-ORDER2-A @ _RUCP-ORDER2-U @
        _RUCP-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _RUCP-ORDER2-U @ 7 AND IF 0 EXIT THEN
    _RUCP-PLAN-A @ _RUCP-PLAN-U @
        _RUCP-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _RUCP-CONTROLS-A @ _RUCP-CONTROLS-U @
        _RUCP-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _RUCP-CONTROLS-U @ RTE-CONTROL-SIZE MOD IF 0 EXIT THEN
    _RUCP-CORR-A @ _RUCP-CORR-U @
        _RUCP-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _RUCP-CORR-U @ RUCP-CORRELATION-SIZE MOD IF 0 EXIT THEN
    -1 ;

: _RUCP-SOURCE-DISJOINT-MUTABLE?  ( a u -- flag )
    _RUCP-CHECK-U ! _RUCP-CHECK-A !
    _RUCP-CHECK-A @ _RUCP-CHECK-U @
        _RUCP-LOOKUP-A @ _RUCP-LOOKUP-U @ _RUCP-PAIR-DISJOINT?
    _RUCP-CHECK-A @ _RUCP-CHECK-U @
        _RUCP-ORDER-A @ _RUCP-ORDER-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-CHECK-A @ _RUCP-CHECK-U @
        _RUCP-ORDER2-A @ _RUCP-ORDER2-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-CHECK-A @ _RUCP-CHECK-U @
        _RUCP-PLAN-A @ _RUCP-PLAN-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-CHECK-A @ _RUCP-CHECK-U @
        _RUCP-CONTROLS-A @ _RUCP-CONTROLS-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-CHECK-A @ _RUCP-CHECK-U @
        _RUCP-CORR-A @ _RUCP-CORR-U @ _RUCP-PAIR-DISJOINT? AND ;

: _RUCP-MUTABLE-SPANS-DISJOINT?  ( -- flag )
    _RUCP-LOOKUP-A @ _RUCP-LOOKUP-U @
        _RUCP-ORDER-A @ _RUCP-ORDER-U @ _RUCP-PAIR-DISJOINT?
    _RUCP-LOOKUP-A @ _RUCP-LOOKUP-U @
        _RUCP-ORDER2-A @ _RUCP-ORDER2-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-LOOKUP-A @ _RUCP-LOOKUP-U @
        _RUCP-PLAN-A @ _RUCP-PLAN-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-LOOKUP-A @ _RUCP-LOOKUP-U @
        _RUCP-CONTROLS-A @ _RUCP-CONTROLS-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-LOOKUP-A @ _RUCP-LOOKUP-U @
        _RUCP-CORR-A @ _RUCP-CORR-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-ORDER-A @ _RUCP-ORDER-U @
        _RUCP-ORDER2-A @ _RUCP-ORDER2-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-ORDER-A @ _RUCP-ORDER-U @
        _RUCP-PLAN-A @ _RUCP-PLAN-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-ORDER-A @ _RUCP-ORDER-U @
        _RUCP-CONTROLS-A @ _RUCP-CONTROLS-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-ORDER-A @ _RUCP-ORDER-U @
        _RUCP-CORR-A @ _RUCP-CORR-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-ORDER2-A @ _RUCP-ORDER2-U @
        _RUCP-PLAN-A @ _RUCP-PLAN-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-ORDER2-A @ _RUCP-ORDER2-U @
        _RUCP-CONTROLS-A @ _RUCP-CONTROLS-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-ORDER2-A @ _RUCP-ORDER2-U @
        _RUCP-CORR-A @ _RUCP-CORR-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-PLAN-A @ _RUCP-PLAN-U @
        _RUCP-CONTROLS-A @ _RUCP-CONTROLS-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-PLAN-A @ _RUCP-PLAN-U @
        _RUCP-CORR-A @ _RUCP-CORR-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-CONTROLS-A @ _RUCP-CONTROLS-U @
        _RUCP-CORR-A @ _RUCP-CORR-U @ _RUCP-PAIR-DISJOINT? AND ;

: _RUCP-OWNED-SPANS-DISJOINT?  ( -- flag )
    _RUCP-Q @ RUCP-REQUEST-SIZE _RUCP-OWNED-DISJOINT?
    _RUCP-RECORDS-A @ _RUCP-RECORDS-U @ _RUCP-OWNED-DISJOINT? AND
    _RUCP-TEXT-A @ _RUCP-TEXT-U @ _RUCP-OWNED-DISJOINT? AND
    _RUCP-LOOKUP-A @ _RUCP-LOOKUP-U @ _RUCP-OWNED-DISJOINT? AND
    _RUCP-ORDER-A @ _RUCP-ORDER-U @ _RUCP-OWNED-DISJOINT? AND
    _RUCP-ORDER2-A @ _RUCP-ORDER2-U @ _RUCP-OWNED-DISJOINT? AND
    _RUCP-PLAN-A @ _RUCP-PLAN-U @ _RUCP-OWNED-DISJOINT? AND
    _RUCP-CONTROLS-A @ _RUCP-CONTROLS-U @ _RUCP-OWNED-DISJOINT? AND
    _RUCP-CORR-A @ _RUCP-CORR-U @ _RUCP-OWNED-DISJOINT? AND ;

: _RUCP-RANGE-AUTHORITY?  ( -- flag )
    _RUCP-SPANS-SHAPED? 0= IF 0 EXIT THEN
    _RUCP-Q @ RUCP-REQUEST-SIZE
        _RUCP-RECORDS-A @ _RUCP-RECORDS-U @ _RUCP-PAIR-DISJOINT?
    _RUCP-Q @ RUCP-REQUEST-SIZE
        _RUCP-TEXT-A @ _RUCP-TEXT-U @ _RUCP-PAIR-DISJOINT? AND
    _RUCP-Q @ RUCP-REQUEST-SIZE
        _RUCP-SOURCE-DISJOINT-MUTABLE? AND 0= IF 0 EXIT THEN
    _RUCP-RECORDS-A @ _RUCP-RECORDS-U @
        _RUCP-TEXT-A @ _RUCP-TEXT-U @ _RUCP-PAIR-DISJOINT? 0= IF
        0 EXIT
    THEN
    _RUCP-RECORDS-A @ _RUCP-RECORDS-U @
        _RUCP-SOURCE-DISJOINT-MUTABLE? 0= IF 0 EXIT THEN
    _RUCP-TEXT-A @ _RUCP-TEXT-U @
        _RUCP-SOURCE-DISJOINT-MUTABLE? 0= IF 0 EXIT THEN
    _RUCP-MUTABLE-SPANS-DISJOINT? 0= IF 0 EXIT THEN
    _RUCP-OWNED-SPANS-DISJOINT? 0= IF 0 EXIT THEN

    \ From here every caller mutable span is safe to scrub, including on a
    \ later capacity or source-validation failure.
    -1 _RUCP-RANGES-VALID !
    -1 ;

: _RUCP-CAPACITIES?  ( -- flag )
    _RUCP-PLAN-U @ RTE-CONTROL-PLAN-SIZE U< IF
        _RUCP-SET-CAPACITY 0 EXIT
    THEN

    _RUCP-RECORDS-U @ UMSN-RECORD-SIZE / _RUCP-RECORD-COUNT !
    _RUCP-LOOKUP-U @ RUCP-LOOKUP-ENTRY-SIZE / _RUCP-LOOKUP-CAP !
    _RUCP-ORDER-U @ 8 / _RUCP-ORDER-CAP !
    _RUCP-ORDER2-U @ 8 / _RUCP-ORDER2-CAP !
    _RUCP-CONTROLS-U @ RTE-CONTROL-SIZE / _RUCP-CONTROL-CAP !
    _RUCP-CORR-U @ RUCP-CORRELATION-SIZE / _RUCP-CORR-CAP !
    _RUCP-RECORD-COUNT @ DUP 0= IF
        DROP _RUCP-SET-INVALID 0 EXIT
    THEN
    DUP _RUCP-CONTROL-CAP @ U> IF
        DROP _RUCP-SET-CAPACITY 0 EXIT
    THEN
    DUP _RUCP-CORR-CAP @ U> IF
        DROP _RUCP-SET-CAPACITY 0 EXIT
    THEN
    DROP -1 ;

: _RUCP-TEXT?  ( a u -- flag )
    _RUCP-TEXT-CHECK-U ! _RUCP-TEXT-CHECK-A !
    _RUCP-TEXT-CHECK-U @ 0= IF _RUCP-TEXT-CHECK-A @ 0= EXIT THEN
    _RUCP-TEXT-CHECK-A @ _RUCP-TEXT-CHECK-U @ UTF8-VALID? 0= IF
        0 EXIT
    THEN
    0 _RUCP-TEXT-CHECK-I !
    BEGIN _RUCP-TEXT-CHECK-I @ _RUCP-TEXT-CHECK-U @ < WHILE
        _RUCP-TEXT-CHECK-A @ _RUCP-TEXT-CHECK-I @ + C@
        DUP 32 < SWAP 127 = OR IF 0 EXIT THEN
        1 _RUCP-TEXT-CHECK-I +!
    REPEAT
    -1 ;

: _RUCP-IEND?  ( start length -- end flag )
    DUP 0> 0= IF 2DROP 0 0 EXIT THEN
    OVER _RUCP-I32-MIN < IF 2DROP 0 0 EXIT THEN
    OVER _RUCP-I32-MAX > IF 2DROP 0 0 EXIT THEN
    _RUCP-I32-MAX OVER - 2 PICK < IF 2DROP 0 0 EXIT THEN
    + -1 ;

: _RUCP-TEXT-FIELD?  ( offset bytes -- flag )
    _RUCP-FIELD-U ! _RUCP-FIELD-O !
    _RUCP-FIELD-U @ 0< IF 0 EXIT THEN
    _RUCP-FIELD-U @ _RUCP-U32? 0= IF 0 EXIT THEN
    _RUCP-FIELD-O @ _RUCP-EXPECTED-TEXT @ <> IF 0 EXIT THEN
    _RUCP-EXPECTED-TEXT @ _RUCP-FIELD-U @ _RUCP-UADD? 0= IF
        DROP 0 EXIT
    THEN
    DUP _RUCP-TEXT-U @ U> IF DROP 0 EXIT THEN
    _RUCP-NEXT !
    _RUCP-FIELD-U @ IF
        _RUCP-TEXT-A @ _RUCP-FIELD-O @ + _RUCP-FIELD-U @
        _RUCP-TEXT? 0= IF 0 EXIT THEN
    THEN
    _RUCP-NEXT @ _RUCP-EXPECTED-TEXT !
    -1 ;

: _RUCP-TEXT-SHAPE?  ( -- flag )
    _RUCP-KIND @ UMSN-K-MENU = IF
        _RUCP-RECORD @ _RUCP-R.LABEL-U @ 0> 0= IF 0 EXIT THEN
        _RUCP-RECORD @ _RUCP-R.SHORTCUT-U @ IF 0 EXIT THEN
    THEN
    _RUCP-KIND @ UMSN-K-ITEM = IF
        _RUCP-RECORD @ _RUCP-R.LABEL-U @ 0> 0= IF 0 EXIT THEN
    THEN
    _RUCP-KIND @ DUP UMSN-K-MENUBAR =
        SWAP UMSN-K-SEPARATOR = OR IF
        _RUCP-RECORD @ _RUCP-R.LABEL-U @
        _RUCP-RECORD @ _RUCP-R.SHORTCUT-U @ OR IF 0 EXIT THEN
    THEN
    _RUCP-RECORD @ _RUCP-R.LABEL-O @
    _RUCP-RECORD @ _RUCP-R.LABEL-U @ _RUCP-TEXT-FIELD? 0= IF
        0 EXIT
    THEN
    _RUCP-RECORD @ _RUCP-R.SHORTCUT-O @
    _RUCP-RECORD @ _RUCP-R.SHORTCUT-U @ _RUCP-TEXT-FIELD? ;

: _RUCP-COUNT-ONE?  ( -- flag )
    _RUCP-RECORD @ _RUCP-R.LABEL-U @
    _RUCP-RECORD @ _RUCP-R.SHORTCUT-U @ _RUCP-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP _RUCP-ITEM-TEXT !
    _RUCP-TEXT-BYTES @ SWAP _RUCP-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RUCP-LENGTH-MAX U> IF DROP 0 EXIT THEN
    _RUCP-TEXT-BYTES !
    _RUCP-ITEM-TEXT @ _RUCP-ALIGN8? 0= IF DROP 0 EXIT THEN
    DUP _RUCP-ITEM-ALIGNED !
    _RUCP-ALIGNED-TEXT @ SWAP _RUCP-UADD? 0= IF DROP 0 EXIT THEN
    DUP _RUCP-LENGTH-MAX U> IF DROP 0 EXIT THEN
    _RUCP-ALIGNED-TEXT !
    _RUCP-ITEM-TEXT @ _RUCP-MAX-ITEM-TEXT @ MAX
        _RUCP-MAX-ITEM-TEXT !
    _RUCP-KIND @ UMSN-K-MENU = IF 1 _RUCP-MENU-COUNT +! THEN
    _RUCP-KIND @ DUP UMSN-K-ITEM =
        SWAP UMSN-K-SEPARATOR = OR IF 1 _RUCP-ROW-COUNT +! THEN
    _RUCP-KIND @ UMSN-K-MENUBAR = IF
        1 _RUCP-MENUBAR-COUNT +!
        _RUCP-RECORD @ _RUCP-MENUBAR !
    THEN
    -1 ;

: _RUCP-RECORD-BASE?  ( -- flag )
    _RUCP-RECORD @ _RUCP-R.MAGIC @ _UMSN-RECORD-MAGIC <> IF
        0 EXIT
    THEN
    _RUCP-RECORD @ _RUCP-R.ABI @ _UMSN-RECORD-ABI <> IF 0 EXIT THEN
    _RUCP-RECORD @ _RUCP-R.BYTES @ UMSN-RECORD-SIZE <> IF 0 EXIT THEN
    _RUCP-RECORD @ _RUCP-R.GENERATION @
        _RUCP-SOURCE-GEN @ <> IF 0 EXIT THEN
    _RUCP-RECORD @ _RUCP-R.SOURCE @ UMSN-SOURCE-UIDL <> IF 0 EXIT THEN
    _RUCP-RECORD @ _RUCP-R.SUBKEY @ IF 0 EXIT THEN
    _RUCP-RECORD @ _RUCP-R.INDEX @ DUP 0< IF DROP 0 EXIT THEN
    DUP _RUCP-INDEX !
    _RUCP-LOOKUP-CAP @ U< 0= IF _RUCP-SET-CAPACITY 0 EXIT THEN
    _RUCP-HAVE-PRIOR @ IF
        _RUCP-INDEX @ _RUCP-PRIOR-INDEX @ U> 0= IF 0 EXIT THEN
    THEN
    _RUCP-INDEX @ DUP _RUCP-PRIOR-INDEX ! 1+ _RUCP-HIGH-WATER !
    -1 _RUCP-HAVE-PRIOR !
    _RUCP-RECORD @ _RUCP-R.PARENT @ DUP 0< IF DROP 0 EXIT THEN
    DUP _RUCP-PARENT ! ?DUP IF
        1- _RUCP-LOOKUP-CAP @ U< 0= IF
            _RUCP-SET-CAPACITY 0 EXIT
        THEN
    THEN
    _RUCP-RECORD @ _RUCP-R.KIND @ DUP _RUCP-KIND !
    DUP UMSN-K-MENUBAR < SWAP UMSN-K-SEPARATOR > OR IF 0 EXIT THEN
    _RUCP-KIND @ UMSN-K-MENUBAR = IF
        _RUCP-PARENT @ IF 0 EXIT THEN
    ELSE
        _RUCP-PARENT @ 0= IF 0 EXIT THEN
    THEN
    _RUCP-KIND @ _RUCP-RECORD @ _RUCP-R.STATE @
        UMSN-STATE-VALID? 0= IF 0 EXIT THEN
    _RUCP-RECORD @ _RUCP-R.ORDINAL @ DUP 0< IF DROP 0 EXIT THEN
    DUP _RUCP-ORDINAL ! _RUCP-U32? 0= IF 0 EXIT THEN
    _RUCP-RECORD @ _RUCP-R.RESOLVED UTUI-RESOLVED-BYTES
        UTUI-RESOLVED-VALID? ;

: _RUCP-VALIDATE-ONE?  ( source-ordinal -- flag )
    _RUCP-RECORD-AT _RUCP-RECORD !
    _RUCP-RECORD-BASE? 0= IF 0 EXIT THEN
    _RUCP-TEXT-SHAPE? 0= IF 0 EXIT THEN
    _RUCP-COUNT-ONE? ;

: _RUCP-BAR-GEOMETRY?  ( -- flag )
    _RUCP-MENUBAR @ _RUCP-R.RESOLVED DUP @ _RUCP-BAR-ROW !
    DUP 8 + @ _RUCP-BAR-COL !
    DUP 16 + @ _RUCP-BAR-H !
    DUP 24 + @ _RUCP-BAR-W !
    64 + @ _RUCP-BAR-Z !
    _RUCP-BAR-ROW @ _RUCP-BAR-H @ _RUCP-IEND? 0= IF
        DROP 0 EXIT
    THEN _RUCP-BAR-ROW-END !
    _RUCP-BAR-COL @ _RUCP-BAR-W @ _RUCP-IEND? 0= IF
        DROP 0 EXIT
    THEN _RUCP-BAR-COL-END !
    \ CONTROL has one shared plan region and no per-item clip.  Preserve the
    \ complete logical menubar geometry; the plan clip gates presentation.
    \ Cropping this root would change its semantic identity and root metrics.
    _RUCP-BAR-ROW @ _RUCP-REGION-Y @ < IF 0 EXIT THEN
    _RUCP-BAR-COL @ _RUCP-REGION-X @ < IF 0 EXIT THEN
    _RUCP-BAR-ROW-END @ _RUCP-REGION-ROW-END @ > IF 0 EXIT THEN
    _RUCP-BAR-COL-END @ _RUCP-REGION-COL-END @ > IF 0 EXIT THEN
    _RUCP-BAR-ROW @ _RUCP-REGION-Y @ - DUP
        _RUCP-U32? 0= IF DROP 0 EXIT THEN _RUCP-BAR-LOCAL-ROW !
    _RUCP-BAR-COL @ _RUCP-REGION-X @ - DUP
        _RUCP-U32? 0= IF DROP 0 EXIT THEN _RUCP-BAR-LOCAL-COL !
    -1 ;

: _RUCP-VALIDATE-SOURCE?  ( -- flag )
    0 _RUCP-HIGH-WATER ! 0 _RUCP-HAVE-PRIOR !
    0 _RUCP-EXPECTED-TEXT ! 0 _RUCP-TEXT-BYTES !
    0 _RUCP-ALIGNED-TEXT ! 0 _RUCP-MAX-ITEM-TEXT !
    0 _RUCP-MENU-COUNT ! 0 _RUCP-ROW-COUNT !
    0 _RUCP-MENUBAR-COUNT ! 0 _RUCP-MENUBAR !
    _RUCP-RECORD-COUNT @ 0 ?DO
        I _RUCP-VALIDATE-ONE? 0= IF 0 UNLOOP EXIT THEN
    LOOP
    _RUCP-EXPECTED-TEXT @ _RUCP-TEXT-U @ <> IF 0 EXIT THEN
    _RUCP-MENUBAR-COUNT @ 1 <> IF 0 EXIT THEN
    _RUCP-HIGH-WATER @ _RUCP-ORDER-CAP @ U> IF
        _RUCP-SET-CAPACITY 0 EXIT
    THEN
    _RUCP-HIGH-WATER @ _RUCP-ORDER2-CAP @ U> IF
        _RUCP-SET-CAPACITY 0 EXIT
    THEN
    _RUCP-FIRST-ID @ _RUCP-RECORD-COUNT @ 1- _RUCP-UADD? 0= IF
        DROP 0 EXIT
    THEN DUP 0= IF DROP 0 EXIT THEN _RUCP-LAST-ID !
    _RUCP-BAR-GEOMETRY? ;

\ =====================================================================
\  Caller work, graph resolution, and parent-first ordering
\ =====================================================================

: _RUCP-CLEAR-MUTABLE  ( -- )
    _RUCP-LOOKUP-A @ _RUCP-LOOKUP-U @ 0 FILL
    _RUCP-ORDER-A @ _RUCP-ORDER-U @ 0 FILL
    _RUCP-ORDER2-A @ _RUCP-ORDER2-U @ 0 FILL
    _RUCP-PLAN-A @ _RUCP-PLAN-U @ 0 FILL
    _RUCP-CONTROLS-A @ _RUCP-CONTROLS-U @ 0 FILL
    _RUCP-CORR-A @ _RUCP-CORR-U @ 0 FILL ;

: _RUCP-CLEAR-WORK  ( -- )
    _RUCP-LOOKUP-A @ _RUCP-LOOKUP-U @ 0 FILL
    _RUCP-ORDER-A @ _RUCP-ORDER-U @ 0 FILL
    _RUCP-ORDER2-A @ _RUCP-ORDER2-U @ 0 FILL ;

: _RUCP-CLEAR-PARTIAL  ( -- )
    _RUCP-RANGES-VALID @ 0= IF EXIT THEN
    _RUCP-CLEAR-MUTABLE ;

: _RUCP-INDEX-SOURCES  ( -- )
    _RUCP-RECORD-COUNT @ 0 ?DO
        I _RUCP-RECORD-AT DUP _RUCP-R.INDEX @ _RUCP-LOOKUP-AT
            _RUCP-L.RECORD !
    LOOP ;

: _RUCP-PARENT-RECORD?  ( -- flag )
    _RUCP-RECORD @ _RUCP-R.PARENT @ DUP 0= IF DROP 0 EXIT THEN
    1- _RUCP-LOOKUP-AT DUP _RUCP-LOOKUP !
    _RUCP-L.RECORD @ DUP _RUCP-PARENT-RECORD ! 0<> ;

: _RUCP-GRAPH-ONE?  ( source-ordinal -- flag )
    _RUCP-RECORD-AT DUP _RUCP-RECORD !
    _RUCP-R.KIND @ DUP _RUCP-KIND !
    UMSN-K-MENUBAR = IF -1 EXIT THEN
    _RUCP-PARENT-RECORD? 0= IF 0 EXIT THEN
    _RUCP-KIND @ UMSN-K-MENU = IF
        _RUCP-PARENT-RECORD @ _RUCP-R.KIND @ UMSN-K-MENUBAR =
        _RUCP-PARENT-RECORD @ _RUCP-MENUBAR @ = AND EXIT
    THEN
    _RUCP-KIND @ DUP UMSN-K-ITEM =
        SWAP UMSN-K-SEPARATOR = OR IF
        _RUCP-PARENT-RECORD @ _RUCP-R.KIND @ UMSN-K-MENU = EXIT
    THEN
    0 ;

: _RUCP-GRAPH?  ( -- flag )
    _RUCP-RECORD-COUNT @ 0 ?DO
        I _RUCP-GRAPH-ONE? 0= IF 0 UNLOOP EXIT THEN
    LOOP
    -1 ;

: _RUCP-CLEAR-LOOKUP-COUNTS  ( -- )
    _RUCP-HIGH-WATER @ 0 ?DO
        I _RUCP-LOOKUP-AT DUP _RUCP-L.COUNT OFF
        _RUCP-L.CURSOR OFF
    LOOP ;

: _RUCP-CLEAR-ORDER-A  ( -- )
    _RUCP-HIGH-WATER @ 0 ?DO 0 I _RUCP-ORDER-AT ! LOOP ;

: _RUCP-CLEAR-ORDER2  ( -- )
    _RUCP-HIGH-WATER @ 0 ?DO 0 I _RUCP-ORDER2-AT ! LOOP ;

: _RUCP-KIND>RTE  ( UMSN-kind -- RTE-kind|0 )
    DUP UMSN-K-MENUBAR = IF DROP RTE-CONTROL-MENU-BAR EXIT THEN
    DUP UMSN-K-MENU = IF DROP RTE-CONTROL-MENU EXIT THEN
    DUP UMSN-K-ITEM = IF DROP RTE-CONTROL-MENU-ITEM EXIT THEN
    UMSN-K-SEPARATOR = IF RTE-CONTROL-MENU-SEPARATOR ELSE 0 THEN ;

\ RUCP-STATE>RTE ( UMSN-state -- RTE-state )
\   A menu record's retained control state.  FOCUSED is local input
\   navigation state, not retained wire state.
\   PAINTABLE remains only in the UMSN source for the later claim ledger.
: RUCP-STATE>RTE  ( UMSN-state -- RTE-state )
    0 SWAP
    DUP UMSN-F-VISIBLE AND IF
        SWAP RTE-CONTROL-VISIBLE OR SWAP
    THEN
    DUP UMSN-F-ENABLED AND IF
        SWAP RTE-CONTROL-ENABLED OR SWAP
    THEN
    DUP UMSN-F-OPEN AND IF
        SWAP RTE-CONTROL-OPEN OR SWAP
    THEN
    DUP UMSN-F-CHECKED AND IF
        SWAP RTE-CONTROL-CHECKED OR SWAP
    THEN
    UMSN-F-SELECTED AND IF RTE-CONTROL-SELECTED OR THEN ;

: _RUCP-CONTROL-PARENT-ID  ( record -- parent-id )
    _RUCP-R.PARENT @ DUP IF
        1- _RUCP-LOOKUP-AT _RUCP-L.CONTROL-ID @
    ELSE
        DROP 0
    THEN ;

: _RUCP-CONTROL-TEXT-A  ( offset bytes -- address|0 )
    DUP 0= IF 2DROP 0 EXIT THEN DROP _RUCP-TEXT-A @ + ;

: _RUCP-WRITE-BAR-GEOMETRY  ( control -- )
    _RUCP-BAR-LOCAL-ROW @ OVER _RTE-CONTROL.ROW !
    _RUCP-BAR-LOCAL-COL @ OVER _RTE-CONTROL.COL !
    _RUCP-BAR-H @ OVER _RTE-CONTROL.HEIGHT !
    _RUCP-BAR-W @ OVER _RTE-CONTROL.WIDTH !
    _RUCP-BAR-Z @ SWAP _RTE-CONTROL.Z ! ;

: _RUCP-WRITE-CONTROL  ( record -- )
    _RUCP-RECORD !
    _RUCP-OUTPUT-COUNT @ _RUCP-CONTROL-AT DUP _RUCP-OUT-CONTROL !
    _RUCP-OWNER @ OVER _RTE-CONTROL.OWNER !
    _RUCP-OWNER-GEN @ OVER _RTE-CONTROL.GENERATION !
    _RUCP-NEXT-ID @ OVER _RTE-CONTROL.ID !
    _RUCP-RECORD @ _RUCP-R.KIND @ _RUCP-KIND>RTE
        OVER _RTE-CONTROL.KIND !
    _RUCP-RECORD @ _RUCP-R.STATE @ RUCP-STATE>RTE
        OVER _RTE-CONTROL.STATE !
    _RUCP-REGION-ID @ OVER _RTE-CONTROL.REGION !
    _RUCP-RECORD @ _RUCP-CONTROL-PARENT-ID
        OVER _RTE-CONTROL.PARENT !
    _RUCP-RECORD @ _RUCP-R.KIND @ UMSN-K-MENUBAR = IF
        0 OVER _RTE-CONTROL.ORDER !
        DUP _RUCP-WRITE-BAR-GEOMETRY
    ELSE
        _RUCP-RECORD @ _RUCP-R.ORDINAL @ OVER _RTE-CONTROL.ORDER !
    THEN
    _RUCP-REGION-H @ OVER _RTE-CONTROL.ROOT-HEIGHT !
    _RUCP-REGION-W @ OVER _RTE-CONTROL.ROOT-WIDTH !
    _RUCP-RECORD @ _RUCP-R.LABEL-O @
    _RUCP-RECORD @ _RUCP-R.LABEL-U @ _RUCP-CONTROL-TEXT-A
        OVER _RTE-CONTROL.LABEL-A !
    _RUCP-RECORD @ _RUCP-R.LABEL-U @ OVER _RTE-CONTROL.LABEL-U !
    _RUCP-RECORD @ _RUCP-R.SHORTCUT-O @
    _RUCP-RECORD @ _RUCP-R.SHORTCUT-U @ _RUCP-CONTROL-TEXT-A
        OVER _RTE-CONTROL.SHORTCUT-A !
    _RUCP-RECORD @ _RUCP-R.SHORTCUT-U @ OVER _RTE-CONTROL.SHORTCUT-U !
    DROP
    _RUCP-NEXT-ID @ _RUCP-RECORD @ _RUCP-R.INDEX @ _RUCP-LOOKUP-AT
        _RUCP-L.CONTROL-ID !
    1 _RUCP-OUTPUT-COUNT +!
    _RUCP-OUTPUT-COUNT @ _RUCP-RECORD-COUNT @ < IF
        1 _RUCP-NEXT-ID +!
    THEN ;

: _RUCP-BUCKET-MENUS?  ( -- flag )
    _RUCP-CLEAR-ORDER-A
    _RUCP-RECORD-COUNT @ 0 ?DO
        I _RUCP-RECORD-AT DUP _RUCP-RECORD !
        _RUCP-R.KIND @ UMSN-K-MENU = IF
            _RUCP-RECORD @ _RUCP-R.ORDINAL @ DUP _RUCP-ORDER-CAP @
                U< 0= IF DROP _RUCP-SET-CAPACITY 0 UNLOOP EXIT THEN
            DUP _RUCP-HIGH-WATER @ U< 0= IF DROP 0 UNLOOP EXIT THEN
            _RUCP-ORDER-AT DUP @ IF DROP 0 UNLOOP EXIT THEN
            _RUCP-RECORD @ SWAP !
        THEN
    LOOP
    -1 ;

: _RUCP-MENU-STATE-UNIQUE?  ( record -- flag )
    _RUCP-R.STATE @ DUP UMSN-F-OPEN AND IF
        _RUCP-OPEN-SEEN @ IF DROP 0 EXIT THEN
        -1 _RUCP-OPEN-SEEN !
    THEN
    UMSN-F-SELECTED AND IF
        _RUCP-SELECTED-SEEN @ IF 0 EXIT THEN
        -1 _RUCP-SELECTED-SEEN !
    THEN
    -1 ;

: _RUCP-EMIT-MENUS?  ( -- flag )
    _RUCP-FIRST-ID @ _RUCP-NEXT-ID !
    0 _RUCP-OUTPUT-COUNT !
    _RUCP-MENUBAR @ _RUCP-WRITE-CONTROL
    _RUCP-NEXT-ID @ _RUCP-MENU-FIRST-ID !
    0 _RUCP-TOTAL ! 0 _RUCP-OPEN-SEEN ! 0 _RUCP-SELECTED-SEEN !
    _RUCP-HIGH-WATER @ 0 ?DO
        I _RUCP-ORDER-AT @ ?DUP IF
            DUP _RUCP-MENU-STATE-UNIQUE? 0= IF
                DROP 0 UNLOOP EXIT
            THEN
            _RUCP-WRITE-CONTROL 1 _RUCP-TOTAL +!
        THEN
    LOOP
    _RUCP-TOTAL @ _RUCP-MENU-COUNT @ = ;

: _RUCP-COUNT-ROW-ORDINALS?  ( -- flag )
    _RUCP-CLEAR-ORDER-A
    _RUCP-RECORD-COUNT @ 0 ?DO
        I _RUCP-RECORD-AT DUP _RUCP-RECORD ! _RUCP-R.KIND @
        DUP UMSN-K-ITEM = SWAP UMSN-K-SEPARATOR = OR IF
            _RUCP-RECORD @ _RUCP-R.ORDINAL @ DUP _RUCP-ORDER-CAP @
                U< 0= IF DROP _RUCP-SET-CAPACITY 0 UNLOOP EXIT THEN
            DUP _RUCP-HIGH-WATER @ U< 0= IF DROP 0 UNLOOP EXIT THEN
            _RUCP-ORDER-AT DUP @ 1 _RUCP-UADD? 0= IF
                DROP DROP 0 UNLOOP EXIT
            THEN SWAP !
        THEN
    LOOP
    -1 ;

: _RUCP-PREFIX-ROW-ORDINALS?  ( -- flag )
    0 _RUCP-TOTAL !
    _RUCP-HIGH-WATER @ 0 ?DO
        _RUCP-TOTAL @ I _RUCP-ORDER-AT @ _RUCP-UADD? 0= IF
            DROP 0 UNLOOP EXIT
        THEN DUP _RUCP-TOTAL ! I _RUCP-ORDER-AT !
    LOOP
    _RUCP-TOTAL @ _RUCP-ROW-COUNT @ = ;

: _RUCP-SORT-ROWS-BY-ORDINAL  ( -- )
    _RUCP-CLEAR-ORDER2
    _RUCP-RECORD-COUNT @ _RUCP-I !
    BEGIN _RUCP-I @ 0> WHILE
        -1 _RUCP-I +!
        _RUCP-I @ _RUCP-RECORD-AT DUP _RUCP-RECORD ! _RUCP-R.KIND @
        DUP UMSN-K-ITEM = SWAP UMSN-K-SEPARATOR = OR IF
            _RUCP-RECORD @ _RUCP-R.ORDINAL @ _RUCP-ORDER-AT
            DUP @ 1- DUP ROT ! _RUCP-ORDER2-AT
            _RUCP-RECORD @ SWAP !
        THEN
    REPEAT ;

: _RUCP-ROW-PARENT-KEY?  ( record -- key flag )
    _RUCP-R.PARENT @ 1- _RUCP-LOOKUP-AT _RUCP-L.CONTROL-ID @
    DUP _RUCP-MENU-FIRST-ID @ U< IF DROP 0 0 EXIT THEN
    _RUCP-MENU-FIRST-ID @ - DUP _RUCP-MENU-COUNT @ U< ;

: _RUCP-COUNT-ROW-PARENTS?  ( -- flag )
    _RUCP-CLEAR-LOOKUP-COUNTS
    _RUCP-ROW-COUNT @ 0 ?DO
        I _RUCP-ORDER2-AT @ _RUCP-ROW-PARENT-KEY? 0= IF
            DROP 0 UNLOOP EXIT
        THEN
        _RUCP-LOOKUP-AT DUP _RUCP-L.COUNT @ 1 _RUCP-UADD? 0= IF
            DROP DROP 0 UNLOOP EXIT
        THEN SWAP _RUCP-L.COUNT !
    LOOP
    -1 ;

: _RUCP-PREFIX-ROW-PARENTS?  ( -- flag )
    0 _RUCP-TOTAL !
    _RUCP-MENU-COUNT @ 0 ?DO
        I _RUCP-LOOKUP-AT DUP _RUCP-LOOKUP !
        _RUCP-TOTAL @ OVER _RUCP-L.CURSOR !
        _RUCP-TOTAL @ SWAP _RUCP-L.COUNT @ _RUCP-UADD? 0= IF
            DROP 0 UNLOOP EXIT
        THEN
        _RUCP-TOTAL !
    LOOP
    _RUCP-TOTAL @ _RUCP-ROW-COUNT @ = ;

: _RUCP-SORT-ROWS-BY-PARENT  ( -- )
    _RUCP-CLEAR-ORDER-A
    _RUCP-ROW-COUNT @ 0 ?DO
        I _RUCP-ORDER2-AT @ DUP _RUCP-RECORD !
        _RUCP-ROW-PARENT-KEY? DROP _RUCP-LOOKUP-AT DUP _RUCP-LOOKUP !
        _RUCP-L.CURSOR @ DUP _RUCP-ORDER-AT
            _RUCP-RECORD @ SWAP !
        1+ _RUCP-LOOKUP @ _RUCP-L.CURSOR !
    LOOP ;

: _RUCP-ORDERED-ROWS?  ( -- flag )
    0 _RUCP-HAVE-PRIOR ! 0 _RUCP-PARENT-ID ! 0 _RUCP-ORDINAL !
    0 _RUCP-SELECTED-SEEN !
    _RUCP-ROW-COUNT @ 0 ?DO
        I _RUCP-ORDER-AT @ DUP 0= IF DROP 0 UNLOOP EXIT THEN
        DUP _RUCP-RECORD ! _RUCP-CONTROL-PARENT-ID
            DUP _RUCP-NEXT ! DROP
        _RUCP-RECORD @ _RUCP-R.ORDINAL @ _RUCP-J !
        _RUCP-HAVE-PRIOR @ IF
            _RUCP-NEXT @ _RUCP-PARENT-ID @ U< IF 0 UNLOOP EXIT THEN
            _RUCP-NEXT @ _RUCP-PARENT-ID @ = IF
                _RUCP-J @ _RUCP-ORDINAL @ U> 0= IF 0 UNLOOP EXIT THEN
            ELSE
                0 _RUCP-SELECTED-SEEN !
            THEN
        THEN
        _RUCP-RECORD @ _RUCP-R.STATE @ UMSN-F-SELECTED AND IF
            _RUCP-SELECTED-SEEN @ IF 0 UNLOOP EXIT THEN
            -1 _RUCP-SELECTED-SEEN !
        THEN
        _RUCP-NEXT @ _RUCP-PARENT-ID ! _RUCP-J @ _RUCP-ORDINAL !
        -1 _RUCP-HAVE-PRIOR !
    LOOP
    -1 ;

: _RUCP-EMIT-ROWS  ( -- )
    _RUCP-ROW-COUNT @ 0 ?DO I _RUCP-ORDER-AT @ _RUCP-WRITE-CONTROL LOOP ;

: _RUCP-BUILD-GRAPH?  ( -- flag )
    _RUCP-INDEX-SOURCES
    _RUCP-GRAPH? 0= IF 0 EXIT THEN
    _RUCP-BUCKET-MENUS? 0= IF 0 EXIT THEN
    _RUCP-EMIT-MENUS? 0= IF 0 EXIT THEN
    _RUCP-COUNT-ROW-ORDINALS? 0= IF 0 EXIT THEN
    _RUCP-PREFIX-ROW-ORDINALS? 0= IF 0 EXIT THEN
    _RUCP-SORT-ROWS-BY-ORDINAL
    _RUCP-COUNT-ROW-PARENTS? 0= IF 0 EXIT THEN
    _RUCP-PREFIX-ROW-PARENTS? 0= IF 0 EXIT THEN
    _RUCP-SORT-ROWS-BY-PARENT
    _RUCP-ORDERED-ROWS? 0= IF 0 EXIT THEN
    _RUCP-EMIT-ROWS
    _RUCP-OUTPUT-COUNT @ _RUCP-RECORD-COUNT @ = ;

\ =====================================================================
\  Canonical correlation and neutral plan publication
\ =====================================================================

: _RUCP-WRITE-CORRELATIONS?  ( -- flag )
    _RUCP-RECORD-COUNT @ 0 ?DO
        I _RUCP-RECORD-AT DUP _RUCP-RECORD !
        _RUCP-R.INDEX @ _RUCP-LOOKUP-AT _RUCP-L.CONTROL-ID @
        DUP 0= IF DROP 0 UNLOOP EXIT THEN _RUCP-PARENT-ID !
        I _RUCP-CORR-AT DUP _RUCP-OUT-CORR !
        _RUCP-ATTACHMENT @ OVER _RUCP-X.ATTACHMENT !
        _RUCP-RECORD @ _RUCP-R.SOURCE @ OVER _RUCP-X.SOURCE !
        _RUCP-RECORD @ _RUCP-R.INDEX @ OVER _RUCP-X.INDEX !
        0 OVER _RUCP-X.SCOPE !
        _RUCP-RECORD @ _RUCP-R.SUBKEY @ OVER _RUCP-X.SUBKEY !
        _RUCP-PARENT-ID @ OVER _RUCP-X.CONTROL-ID !
        0 SWAP _RUCP-X.LIFECYCLE-GENERATION !
    LOOP
    -1 ;

: _RUCP-WRITE-PLAN?  ( -- flag )
    _RUCP-RECORD-COUNT @ RTE-CONTROL-SIZE _RUCP-UMUL? 0= IF
        DROP 0 EXIT
    THEN DUP _RUCP-NEXT !
    _RUCP-CONTROLS-U @ U> IF 0 EXIT THEN
    _RUCP-OWNER @ _RUCP-PLAN-A @ _RTE-CP.OWNER !
    _RUCP-OWNER-GEN @ _RUCP-PLAN-A @ _RTE-CP.GENERATION !
    _RUCP-SURFACE-W @ _RUCP-PLAN-A @ _RTE-CP.SURFACE-COLS !
    _RUCP-SURFACE-H @ _RUCP-PLAN-A @ _RTE-CP.SURFACE-ROWS !
    _RUCP-REGION-ID @ _RUCP-PLAN-A @ _RTE-CP.REGION-ID !
    _RUCP-REGION-X @ _RUCP-PLAN-A @ _RTE-CP.REGION-X !
    _RUCP-REGION-Y @ _RUCP-PLAN-A @ _RTE-CP.REGION-Y !
    _RUCP-REGION-W @ _RUCP-PLAN-A @ _RTE-CP.REGION-COLS !
    _RUCP-REGION-H @ _RUCP-PLAN-A @ _RTE-CP.REGION-ROWS !
    _RUCP-CLIP-X @ _RUCP-PLAN-A @ _RTE-CP.CLIP-X !
    _RUCP-CLIP-Y @ _RUCP-PLAN-A @ _RTE-CP.CLIP-Y !
    _RUCP-CLIP-W @ _RUCP-PLAN-A @ _RTE-CP.CLIP-COLS !
    _RUCP-CLIP-H @ _RUCP-PLAN-A @ _RTE-CP.CLIP-ROWS !
    _RUCP-REGION-Z @ _RUCP-PLAN-A @ _RTE-CP.REGION-Z !
    _RUCP-REGION-F @ _RUCP-PLAN-A @ _RTE-CP.REGION-FLAGS !
    _RUCP-CONTROLS-A @ _RUCP-PLAN-A @ _RTE-CP.ITEMS-A !
    _RUCP-NEXT @ _RUCP-PLAN-A @ _RTE-CP.ITEMS-U !
    -1 ;

: _RUCP-BUILD-OUTPUT?  ( -- flag )
    _RUCP-CLEAR-MUTABLE
    _RUCP-BUILD-GRAPH? 0= IF 0 EXIT THEN
    _RUCP-WRITE-CORRELATIONS? 0= IF 0 EXIT THEN
    _RUCP-WRITE-PLAN? ;

: _RUCP-FAIL-RESULT  ( -- 0 0 0 0 0 status )
    _RUCP-CLEAR-PARTIAL
    0 0 0 0 0 _RUCP-STATUS @ ;

: _RUCP-SUCCESS-RESULT  ( -- count text aligned max last status )
    _RUCP-RECORD-COUNT @ _RUCP-TEXT-BYTES @ _RUCP-ALIGNED-TEXT @
    _RUCP-MAX-ITEM-TEXT @ _RUCP-LAST-ID @ RUCP-S-OK
    _RUCP-CLEAR-WORK ;

: _RUCP-BUILD-BODY
    ( -- count text aligned-text max-item-text last-id status )
    RUCP-S-OK _RUCP-STATUS !
    0 _RUCP-RANGES-VALID !
    _RUCP-LOAD-REQUEST
    _RUCP-RANGE-AUTHORITY? 0= IF
        _RUCP-SET-INVALID _RUCP-FAIL-RESULT EXIT
    THEN
    _RUCP-SCALARS? 0= IF _RUCP-SET-INVALID _RUCP-FAIL-RESULT EXIT THEN
    _RUCP-CAPACITIES? 0= IF
        _RUCP-STATUS @ RUCP-S-OK = IF _RUCP-SET-INVALID THEN
        _RUCP-FAIL-RESULT EXIT
    THEN
    _RUCP-VALIDATE-SOURCE? 0= IF
        _RUCP-STATUS @ RUCP-S-OK = IF _RUCP-SET-INVALID THEN
        _RUCP-FAIL-RESULT EXIT
    THEN
    _RUCP-BUILD-OUTPUT? 0= IF
        _RUCP-STATUS @ RUCP-S-OK = IF _RUCP-SET-INVALID THEN
        _RUCP-FAIL-RESULT EXIT
    THEN
    _RUCP-SUCCESS-RESULT ;

: _RUCP-SCRUB  ( -- )
    0 _RUCP-Q ! 0 _RUCP-ATTACHMENT ! 0 _RUCP-OWNER !
    0 _RUCP-OWNER-GEN ! 0 _RUCP-SOURCE-GEN !
    0 _RUCP-SURFACE-W ! 0 _RUCP-SURFACE-H ! 0 _RUCP-REGION-ID !
    0 _RUCP-REGION-X ! 0 _RUCP-REGION-Y !
    0 _RUCP-REGION-W ! 0 _RUCP-REGION-H !
    0 _RUCP-CLIP-X ! 0 _RUCP-CLIP-Y !
    0 _RUCP-CLIP-W ! 0 _RUCP-CLIP-H !
    0 _RUCP-REGION-Z ! 0 _RUCP-REGION-F ! 0 _RUCP-FIRST-ID !
    0 _RUCP-RECORDS-A ! 0 _RUCP-RECORDS-U !
    0 _RUCP-TEXT-A ! 0 _RUCP-TEXT-U !
    0 _RUCP-LOOKUP-A ! 0 _RUCP-LOOKUP-U !
    0 _RUCP-ORDER-A ! 0 _RUCP-ORDER-U !
    0 _RUCP-ORDER2-A ! 0 _RUCP-ORDER2-U !
    0 _RUCP-PLAN-A ! 0 _RUCP-PLAN-U !
    0 _RUCP-CONTROLS-A ! 0 _RUCP-CONTROLS-U !
    0 _RUCP-CORR-A ! 0 _RUCP-CORR-U !
    0 _RUCP-RECORD-COUNT ! 0 _RUCP-LOOKUP-CAP !
    0 _RUCP-ORDER-CAP ! 0 _RUCP-ORDER2-CAP !
    0 _RUCP-CONTROL-CAP ! 0 _RUCP-CORR-CAP !
    0 _RUCP-HIGH-WATER ! 0 _RUCP-MENU-COUNT ! 0 _RUCP-ROW-COUNT !
    0 _RUCP-MENUBAR-COUNT ! 0 _RUCP-MENUBAR !
    0 _RUCP-EXPECTED-TEXT ! 0 _RUCP-TEXT-BYTES !
    0 _RUCP-ALIGNED-TEXT ! 0 _RUCP-MAX-ITEM-TEXT !
    0 _RUCP-LAST-ID ! 0 _RUCP-OUTPUT-COUNT ! 0 _RUCP-NEXT-ID !
    0 _RUCP-MENU-FIRST-ID ! 0 _RUCP-STATUS !
    0 _RUCP-RANGES-VALID !
    0 _RUCP-I ! 0 _RUCP-J ! 0 _RUCP-RECORD !
    0 _RUCP-PRIOR-INDEX ! 0 _RUCP-HAVE-PRIOR !
    0 _RUCP-KIND ! 0 _RUCP-INDEX !
    0 _RUCP-PARENT ! 0 _RUCP-ORDINAL ! 0 _RUCP-ITEM-TEXT !
    0 _RUCP-ITEM-ALIGNED ! 0 _RUCP-NEXT ! 0 _RUCP-LOOKUP !
    0 _RUCP-PARENT-RECORD ! 0 _RUCP-PARENT-ID ! 0 _RUCP-BUCKET !
    0 _RUCP-POSITION ! 0 _RUCP-TOTAL ! 0 _RUCP-OUT-CONTROL !
    0 _RUCP-OPEN-SEEN ! 0 _RUCP-SELECTED-SEEN !
    0 _RUCP-OUT-CORR ! 0 _RUCP-CHECK-A ! 0 _RUCP-CHECK-U !
    0 _RUCP-TEXT-CHECK-A ! 0 _RUCP-TEXT-CHECK-U !
    0 _RUCP-TEXT-CHECK-I ! 0 _RUCP-FIELD-O ! 0 _RUCP-FIELD-U !
    0 _RUCP-BAR-ROW ! 0 _RUCP-BAR-COL !
    0 _RUCP-BAR-H ! 0 _RUCP-BAR-W ! 0 _RUCP-BAR-Z !
    0 _RUCP-BAR-ROW-END ! 0 _RUCP-BAR-COL-END !
    0 _RUCP-REGION-ROW-END ! 0 _RUCP-REGION-COL-END !
    0 _RUCP-CLIP-ROW-END ! 0 _RUCP-CLIP-COL-END !
    0 _RUCP-BAR-LOCAL-ROW ! 0 _RUCP-BAR-LOCAL-COL ! ;

: RUCP-BUILD
    ( request -- count text aligned-text max-item-text last-id status )
    _RUCP-Q !
    _RUCP-Q @ RUCP-REQUEST-SIZE _RUCP-SPAN? 0= IF
        _RUCP-SCRUB 0 0 0 0 0 RUCP-S-INVALID EXIT
    THEN
    ['] _RUCP-BUILD-BODY CATCH ?DUP IF
        DROP _RUCP-SET-INVALID _RUCP-FAIL-RESULT
    THEN
    _RUCP-SCRUB ;

CREATE _RUCP-OWNED-END
_RUCP-OWNED-END _RUCP-OWNED-LIMIT !
