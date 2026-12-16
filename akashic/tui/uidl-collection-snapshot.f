\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  uidl-collection-snapshot.f -- canonical UIDL widget collections
\ =====================================================================
\
\  Captures effectively visible renderer-neutral collections exposed by
\  canonical UIDL widgets into one caller-owned native USCOL bank and one
\  pointer-free descriptor bank.  Construction performs exactly one resolved
\  tree visit.  Caller work combines a UIDL-source directory with dense
\  descriptor nodes, so one source may own multiple semantic roots without a
\  sparse Cartesian allocation.  Each native entry is copied and deep-validated
\  once before a transient descriptor is admitted.  One ascending source scan
\  then emits already root-ordered runs into the frozen output bank only after
\  the whole visit succeeds.
\
\  Native entry offsets are relative to the passed per-document NATIVE-A.
\  The native bank may remain in visit order; the descriptor stream is the
\  canonical identity order.  Source generation is copied from UIDL-TUI's
\  private mounted-source lifecycle (zero denotes a direct UIDL-owned
\  canonical widget).  This module owns no renderer, terminal capability,
\  retained identity, applet callback, or publication lifecycle.
\
\  Capture is a synchronous UI-owner operation.  One outer UIDL-TUI/UIDL
\  observation covers all source-alias preflight, caller-bank clearing, and
\  the resolved-tree capture; it neither yields nor invokes applet callbacks.
\
\  Public capture API:
\    UCSN-CAPTURE
\      ( builder validation-a validation-u work-a work-u
\        descriptors-a descriptors-u native-a native-u
\        -- descriptor-count native-used status )
\
\  Public frozen-slice validation API:
\    UCSN-FROZEN-VALIDATE
\      ( validation-a validation-u work-a work-u
\        descriptors-a descriptors-u native-a native-u -- status )
\
\  The frozen validator owns no live UIDL observation.  It deep-validates
\  every pointer-free native entry, correlates the exact regenerated summary
\  with its descriptor, and proves that the descriptor-local native offsets
\  cover the passed native slice exactly.  Descriptor identity order and
\  native visit order are independent, so caller WORK holds one native offset
\  per descriptor for an unsigned O(n log n) coverage proof.
\
\  Prefix: UCSN- (public), _UCSN- (private)

PROVIDED akashic-tui-uidl-collection-snapshot

REQUIRE uidl-tui.f
REQUIRE semantic-collections.f
REQUIRE widgets/text-grid.f
REQUIRE widgets/tabs.f
REQUIRE widgets/list.f
REQUIRE widgets/tree.f
REQUIRE ../utils/memory-span.f

0 CONSTANT UCSN-S-OK
1 CONSTANT UCSN-S-CAPACITY
2 CONSTANT UCSN-S-UNAVAILABLE
3 CONSTANT UCSN-S-INVALID

: UCSN-STATUS-VALID?  ( status -- flag )  4 U< ;

\ Collection descriptors share UMSN's UIDL source-kind namespace.  Producer
\ provenance belongs to the USCOL family/summary, not the stable source key.
1 CONSTANT UCSN-SOURCE-UIDL

\ Descriptor fields are native cells and contain no pointer.  ROW/COLUMN are
\ screen-absolute coordinates after adding the canonical widget origin to the
\ widget-local semantic root.  HEIGHT/WIDTH retain that complete root.  The
\ separate CLIP rectangle is the root's intersection with the widget's exact
\ region ancestry and resolved UIDL source; it never reflows or crops USCOL.
\ SUMMARY is the exact certificate emitted by the one USCOL proof.
\
\   +0   source kind
\   +8   UIDL pool source index
\   +16  source generation (zero direct; nonzero mounted)
\   +24  native entry offset relative to this document's native bank
\   +32  translated root row
\   +40  translated root column
\   +48  root height
\   +56  root width
\   +64  clip row
\   +72  clip column
\   +80  clip height
\   +88  clip width
\   +96  resolved paint z
\   +104 USCOL summary (USCOL-SUMMARY-SIZE bytes)

: _UCSN-D.SOURCE   ( descriptor -- address )       ;
: _UCSN-D.INDEX    ( descriptor -- address )   8 + ;
: _UCSN-D.GENERATION ( descriptor -- address ) 16 + ;
: _UCSN-D.NATIVE-O ( descriptor -- address )  24 + ;
: _UCSN-D.ROW      ( descriptor -- address )  32 + ;
: _UCSN-D.COLUMN   ( descriptor -- address )  40 + ;
: _UCSN-D.HEIGHT   ( descriptor -- address )  48 + ;
: _UCSN-D.WIDTH    ( descriptor -- address )  56 + ;
: _UCSN-D.CLIP-ROW ( descriptor -- address )  64 + ;
: _UCSN-D.CLIP-COLUMN ( descriptor -- address ) 72 + ;
: _UCSN-D.CLIP-HEIGHT ( descriptor -- address ) 80 + ;
: _UCSN-D.CLIP-WIDTH ( descriptor -- address ) 88 + ;
: _UCSN-D.Z        ( descriptor -- address )  96 + ;
: _UCSN-D.SUMMARY  ( descriptor -- address ) 104 + ;

104 USCOL-SUMMARY-SIZE + CONSTANT UCSN-DESCRIPTOR-SIZE
16 CONSTANT UCSN-WORK-SOURCE-ENTRY-SIZE
UCSN-DESCRIPTOR-SIZE CONSTANT UCSN-WORK-NODE-SIZE

: _UCSN-WS.FIRST  ( source-work -- address )      ;
: _UCSN-WS.COUNT  ( source-work -- address )  8 + ;

: UCSN-DESCRIPTOR-BYTES  ( -- bytes )  UCSN-DESCRIPTOR-SIZE ;
: UCSN-WORK-SOURCE-ENTRY-BYTES  ( -- bytes )
    UCSN-WORK-SOURCE-ENTRY-SIZE ;
: UCSN-WORK-NODE-BYTES  ( -- bytes )  UCSN-WORK-NODE-SIZE ;

: UCSN-DESCRIPTOR-SOURCE@  ( descriptor -- value )
    _UCSN-D.SOURCE @ ;
: UCSN-DESCRIPTOR-SOURCE-INDEX@  ( descriptor -- value )
    _UCSN-D.INDEX @ ;
: UCSN-DESCRIPTOR-SOURCE-GENERATION@  ( descriptor -- value )
    _UCSN-D.GENERATION @ ;
: UCSN-DESCRIPTOR-NATIVE-OFFSET@  ( descriptor -- value )
    _UCSN-D.NATIVE-O @ ;
: UCSN-DESCRIPTOR-ROW@  ( descriptor -- value )  _UCSN-D.ROW @ ;
: UCSN-DESCRIPTOR-COLUMN@  ( descriptor -- value )
    _UCSN-D.COLUMN @ ;
: UCSN-DESCRIPTOR-HEIGHT@  ( descriptor -- value )
    _UCSN-D.HEIGHT @ ;
: UCSN-DESCRIPTOR-WIDTH@  ( descriptor -- value )
    _UCSN-D.WIDTH @ ;
: UCSN-DESCRIPTOR-CLIP-ROW@  ( descriptor -- value )
    _UCSN-D.CLIP-ROW @ ;
: UCSN-DESCRIPTOR-CLIP-COLUMN@  ( descriptor -- value )
    _UCSN-D.CLIP-COLUMN @ ;
: UCSN-DESCRIPTOR-CLIP-HEIGHT@  ( descriptor -- value )
    _UCSN-D.CLIP-HEIGHT @ ;
: UCSN-DESCRIPTOR-CLIP-WIDTH@  ( descriptor -- value )
    _UCSN-D.CLIP-WIDTH @ ;
: UCSN-DESCRIPTOR-Z@  ( descriptor -- value )  _UCSN-D.Z @ ;
: UCSN-DESCRIPTOR-SUMMARY  ( descriptor -- summary )
    _UCSN-D.SUMMARY ;
: UCSN-DESCRIPTOR-FAMILY@  ( descriptor -- value )
    _UCSN-D.SUMMARY USCOL-SUMMARY-FAMILY@ ;
: _UCSN-COLLECTION-FAMILY?  ( family -- flag )
    DUP USCOL-F-TEXT-AREA =
    OVER USCOL-F-TEXT-GRID = OR
    OVER USCOL-F-TABSET = OR
    OVER USCOL-F-ITEM-VIEW = OR
    SWAP USCOL-F-DOCUMENT = OR ;
: UCSN-DESCRIPTOR-ROOT-KEY@  ( descriptor -- value )
    _UCSN-D.SUMMARY USCOL-SUMMARY-ROOT-KEY@ ;
: UCSN-DESCRIPTOR-ENTRY-BYTES@  ( descriptor -- value )
    _UCSN-D.SUMMARY USCOL-SUMMARY-ENTRY-BYTES@ ;
: UCSN-DESCRIPTOR-NATIVE  ( descriptor native-base -- entry bytes )
    OVER UCSN-DESCRIPTOR-NATIVE-OFFSET@ +
    SWAP UCSN-DESCRIPTOR-ENTRY-BYTES@ ;

-1 1 RSHIFT CONSTANT _UCSN-SIGNED-MAX

: _UCSN-SIZED-BYTES  ( count stride -- bytes|0 )
    OVER 0< IF 2DROP 0 EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    _UCSN-SIGNED-MAX OVER / 2 PICK U< IF 2DROP 0 EXIT THEN
    * ;

: UCSN-DESCRIPTOR-BANK-BYTES  ( descriptor-capacity -- bytes|0 )
    UCSN-DESCRIPTOR-SIZE _UCSN-SIZED-BYTES ;

: UCSN-FROZEN-WORK-BYTES  ( descriptor-count -- bytes|0 )
    8 _UCSN-SIZED-BYTES ;

\ The source directory scales with the UIDL pool high-water; dense nodes scale
\ with admitted roots.  Zero is also the overflow/invalid sentinel.
: UCSN-WORK-BYTES  ( element-high-water descriptor-capacity -- bytes|0 )
    OVER 0< OVER 0< OR IF 2DROP 0 EXIT THEN
    DUP IF
        _UCSN-SIGNED-MAX UCSN-WORK-NODE-SIZE / OVER U< IF
            2DROP 0 EXIT
        THEN
    THEN
    UCSN-WORK-NODE-SIZE * >R
    DUP IF
        _UCSN-SIGNED-MAX UCSN-WORK-SOURCE-ENTRY-SIZE / OVER U< IF
            DROP R> DROP 0 EXIT
        THEN
    THEN
    UCSN-WORK-SOURCE-ENTRY-SIZE *
    DUP _UCSN-SIGNED-MAX R@ - U> IF DROP R> DROP 0 EXIT THEN
    R> + ;

CREATE _UCSN-OWNED-START

VARIABLE _UCSN-BUILDER
VARIABLE _UCSN-VALIDATION-A
VARIABLE _UCSN-VALIDATION-U
VARIABLE _UCSN-WORK-A
VARIABLE _UCSN-WORK-U
VARIABLE _UCSN-WORK-SOURCE-CAP
VARIABLE _UCSN-WORK-SOURCE-U
VARIABLE _UCSN-WORK-NODES-A
VARIABLE _UCSN-WORK-NODE-CAP
VARIABLE _UCSN-DESCRIPTORS-A
VARIABLE _UCSN-DESCRIPTORS-U
VARIABLE _UCSN-DESCRIPTOR-CAP
VARIABLE _UCSN-NATIVE-A
VARIABLE _UCSN-NATIVE-U
VARIABLE _UCSN-RANGES-VALID

VARIABLE _UCSN-STATUS
VARIABLE _UCSN-COUNT
VARIABLE _UCSN-EMITTED
VARIABLE _UCSN-NATIVE-USED
VARIABLE _UCSN-DIRTY-DESCRIPTOR-U
VARIABLE _UCSN-DIRTY-NATIVE-U
VARIABLE _UCSN-DIRTY-VALIDATION-U
VARIABLE _UCSN-DIRTY-WORK-U

VARIABLE _UCSN-V-ELEM
VARIABLE _UCSN-V-INDEX
VARIABLE _UCSN-V-ORDINAL
VARIABLE _UCSN-V-LOCAL
VARIABLE _UCSN-V-EFFECTIVE
VARIABLE _UCSN-V-RESOLVED-A
VARIABLE _UCSN-V-RESOLVED-U
VARIABLE _UCSN-V-WORK
VARIABLE _UCSN-V-SOURCE-WORK
VARIABLE _UCSN-V-RUN-FIRST
VARIABLE _UCSN-V-RUN-COUNT
VARIABLE _UCSN-V-ROOT-KEY
VARIABLE _UCSN-V-GENERATION
VARIABLE _UCSN-V-MOUNTED
VARIABLE _UCSN-V-ENTRY
VARIABLE _UCSN-V-ENTRY-U
VARIABLE _UCSN-V-VALIDATION-U
VARIABLE _UCSN-V-NEXT-NATIVE
VARIABLE _UCSN-V-REMAINING
VARIABLE _UCSN-V-SPAN-A
VARIABLE _UCSN-V-SPAN-U
VARIABLE _UCSN-V-ROW
VARIABLE _UCSN-V-COLUMN
VARIABLE _UCSN-V-HEIGHT
VARIABLE _UCSN-V-WIDTH
VARIABLE _UCSN-V-ORIGIN-ROW
VARIABLE _UCSN-V-ORIGIN-COLUMN
VARIABLE _UCSN-V-EXTENT-HEIGHT
VARIABLE _UCSN-V-EXTENT-WIDTH
VARIABLE _UCSN-V-CLIP-ROW
VARIABLE _UCSN-V-CLIP-COLUMN
VARIABLE _UCSN-V-CLIP-HEIGHT
VARIABLE _UCSN-V-CLIP-WIDTH
VARIABLE _UCSN-V-ROOT-BOTTOM
VARIABLE _UCSN-V-ROOT-RIGHT
VARIABLE _UCSN-V-CLIP-BOTTOM
VARIABLE _UCSN-V-CLIP-RIGHT
VARIABLE _UCSN-V-Z
VARIABLE _UCSN-V-PRODUCER-DST
VARIABLE _UCSN-V-PRODUCER-CAP

VARIABLE _UCSN-SCAN-I
VARIABLE _UCSN-E-INDEX
VARIABLE _UCSN-E-WORK
VARIABLE _UCSN-E-NATIVE-O
VARIABLE _UCSN-E-NATIVE-U
VARIABLE _UCSN-E-RUN-FIRST
VARIABLE _UCSN-E-RUN-COUNT
VARIABLE _UCSN-E-RUN-I
VARIABLE _UCSN-E-PRIOR-ROOT
VARIABLE _UCSN-E-PRIOR-GENERATION
VARIABLE _UCSN-E-HAVE-PRIOR
VARIABLE _UCSN-E-ROOT-BOTTOM
VARIABLE _UCSN-E-ROOT-RIGHT
VARIABLE _UCSN-E-CLIP-BOTTOM
VARIABLE _UCSN-E-CLIP-RIGHT
VARIABLE _UCSN-OWNED-LIMIT

: _UCSN-ALIGNED?  ( address -- flag )  7 AND 0= ;

: _UCSN-OPTIONAL-SPAN?  ( address bytes -- flag )
    DUP 0< IF 2DROP 0 EXIT THEN
    OVER 0< IF 2DROP 0 EXIT THEN
    DUP 0= IF DROP 0= EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    MSPAN-NONWRAPPING? ;

: _UCSN-DISJOINT?  ( a1 u1 a2 u2 -- flag )
    2 PICK 0= OVER 0= OR IF 2DROP 2DROP -1 EXIT THEN
    MSPAN-OVERLAP? 0= ;

: _UCSN-OWNED-DISJOINT?  ( address bytes -- flag )
    DUP 0= IF 2DROP -1 EXIT THEN
    _UCSN-OWNED-LIMIT @ DUP _UCSN-OWNED-START U< IF
        DROP 2DROP 0 EXIT
    THEN
    _UCSN-OWNED-START - >R
    2DUP _UCSN-OWNED-START R> MSPAN-OVERLAP? 0= NIP NIP ;

: _UCSN-AUTHORITY-DISJOINT?  ( address bytes -- flag )
    DUP 0= IF 2DROP -1 EXIT THEN
    2DUP _UCSN-OWNED-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    2DUP USCOL-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    2DUP TXTA-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    2DUP TGRID-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    2DUP TAB-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    2DUP LST-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    2DUP TREE-STORAGE-DISJOINT? 0= IF 2DROP 0 EXIT THEN
    \ Capture already holds one coherent UTUI/UIDL observation.  Use the
    \ in-observation storage bodies so range preflight cannot recursively
    \ enter a second UIDL semantic observation.
    2DUP _UTUI-STORAGE-DISJOINT-BODY? 0= IF 2DROP 0 EXIT THEN
    _UTUI-CS-OBSERVED?
    DUP USCOL-S-OK <> IF 2DROP 0 EXIT THEN
    DROP ;

CREATE _UCSN-PROOF-SPANS 5 MSPAN-SET-BYTES ALLOT

\ Collect the five caller spans for one enclosed authority proof.  Their
\ shapes are admitted first, and the prover skips empty optional spans.
: _UCSN-PROOF-SPANS?  ( -- flag )
    5 _UCSN-PROOF-SPANS MSPAN-SET-INIT MSPAN-SET-S-OK <> IF 0 EXIT THEN
    _UCSN-BUILDER @ USCOL-BUILDER-SIZE _UCSN-PROOF-SPANS MSPAN-SET-PUSH
        MSPAN-SET-S-OK <> IF 0 EXIT THEN
    _UCSN-VALIDATION-A @ _UCSN-VALIDATION-U @
        _UCSN-PROOF-SPANS MSPAN-SET-PUSH MSPAN-SET-S-OK <> IF 0 EXIT THEN
    _UCSN-WORK-A @ _UCSN-WORK-U @ _UCSN-PROOF-SPANS MSPAN-SET-PUSH
        MSPAN-SET-S-OK <> IF 0 EXIT THEN
    _UCSN-DESCRIPTORS-A @ _UCSN-DESCRIPTORS-U @
        _UCSN-PROOF-SPANS MSPAN-SET-PUSH MSPAN-SET-S-OK <> IF 0 EXIT THEN
    _UCSN-NATIVE-A @ _UCSN-NATIVE-U @ _UCSN-PROOF-SPANS MSPAN-SET-PUSH
        MSPAN-SET-S-OK = ;

: _UCSN-RANGES?  ( -- flag )
    _UCSN-BUILDER @ DUP 0= IF DROP 0 EXIT THEN
    DUP _UCSN-ALIGNED? 0= IF DROP 0 EXIT THEN
    USCOL-BUILDER-SIZE MSPAN-NONWRAPPING? 0= IF 0 EXIT THEN

    _UCSN-VALIDATION-A @ _UCSN-VALIDATION-U @
        _UCSN-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _UCSN-VALIDATION-U @ IF
        _UCSN-VALIDATION-A @ _UCSN-ALIGNED? 0= IF 0 EXIT THEN
    THEN

    _UCSN-WORK-A @ _UCSN-WORK-U @ _UCSN-OPTIONAL-SPAN? 0= IF
        0 EXIT
    THEN
    _UCSN-WORK-U @ IF
        _UCSN-WORK-A @ _UCSN-ALIGNED? 0= IF 0 EXIT THEN
    THEN

    _UCSN-DESCRIPTORS-A @ _UCSN-DESCRIPTORS-U @
        _UCSN-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _UCSN-DESCRIPTORS-U @ UCSN-DESCRIPTOR-SIZE MOD IF 0 EXIT THEN
    _UCSN-DESCRIPTORS-U @ IF
        _UCSN-DESCRIPTORS-A @ _UCSN-ALIGNED? 0= IF 0 EXIT THEN
    THEN

    _UCSN-NATIVE-A @ _UCSN-NATIVE-U @ _UCSN-OPTIONAL-SPAN? 0= IF
        0 EXIT
    THEN
    _UCSN-NATIVE-U @ IF
        _UCSN-NATIVE-A @ _UCSN-ALIGNED? 0= IF 0 EXIT THEN
    THEN

    \ Each authority query walks the document's storage.  Clustered caller
    \ spans need one enclosed query instead of one per span.
    _UCSN-PROOF-SPANS? 0= IF 0 EXIT THEN
    _UCSN-PROOF-SPANS ['] _UCSN-AUTHORITY-DISJOINT?
        MSPAN-SET-PROVE-DISJOINT? 0= IF 0 EXIT THEN

    _UCSN-BUILDER @ USCOL-BUILDER-SIZE
        _UCSN-VALIDATION-A @ _UCSN-VALIDATION-U @
        _UCSN-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-BUILDER @ USCOL-BUILDER-SIZE
        _UCSN-WORK-A @ _UCSN-WORK-U @ _UCSN-DISJOINT? 0= IF
        0 EXIT
    THEN
    _UCSN-BUILDER @ USCOL-BUILDER-SIZE
        _UCSN-DESCRIPTORS-A @ _UCSN-DESCRIPTORS-U @
        _UCSN-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-BUILDER @ USCOL-BUILDER-SIZE
        _UCSN-NATIVE-A @ _UCSN-NATIVE-U @ _UCSN-DISJOINT? 0= IF
        0 EXIT
    THEN
    _UCSN-VALIDATION-A @ _UCSN-VALIDATION-U @
        _UCSN-WORK-A @ _UCSN-WORK-U @ _UCSN-DISJOINT? 0= IF
        0 EXIT
    THEN
    _UCSN-VALIDATION-A @ _UCSN-VALIDATION-U @
        _UCSN-DESCRIPTORS-A @ _UCSN-DESCRIPTORS-U @
        _UCSN-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-VALIDATION-A @ _UCSN-VALIDATION-U @
        _UCSN-NATIVE-A @ _UCSN-NATIVE-U @ _UCSN-DISJOINT? 0= IF
        0 EXIT
    THEN
    _UCSN-WORK-A @ _UCSN-WORK-U @
        _UCSN-DESCRIPTORS-A @ _UCSN-DESCRIPTORS-U @
        _UCSN-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-WORK-A @ _UCSN-WORK-U @
        _UCSN-NATIVE-A @ _UCSN-NATIVE-U @ _UCSN-DISJOINT? 0= IF
        0 EXIT
    THEN
    _UCSN-DESCRIPTORS-A @ _UCSN-DESCRIPTORS-U @
        _UCSN-NATIVE-A @ _UCSN-NATIVE-U @ _UCSN-DISJOINT? ;

: _UCSN-WORK-SOURCE-AT  ( source-index -- source-work )
    UCSN-WORK-SOURCE-ENTRY-SIZE * _UCSN-WORK-A @ + ;

: _UCSN-WORK-NODE-AT  ( ordinal -- descriptor )
    UCSN-WORK-NODE-SIZE * _UCSN-WORK-NODES-A @ + ;

: _UCSN-DESCRIPTOR-AT  ( ordinal -- descriptor )
    UCSN-DESCRIPTOR-SIZE * _UCSN-DESCRIPTORS-A @ + ;

: _UCSN-SET-CAPACITY  ( -- )
    _UCSN-STATUS @ UCSN-S-OK = IF UCSN-S-CAPACITY _UCSN-STATUS ! THEN ;

: _UCSN-SET-UNAVAILABLE  ( -- )
    _UCSN-STATUS @ UCSN-S-OK = IF
        UCSN-S-UNAVAILABLE _UCSN-STATUS !
    THEN ;

: _UCSN-SET-INVALID  ( -- )  UCSN-S-INVALID _UCSN-STATUS ! ;

: _UCSN-MAP-USCOL  ( status -- )
    DUP USCOL-S-OK = IF DROP EXIT THEN
    DUP USCOL-S-CAPACITY = IF DROP _UCSN-SET-CAPACITY EXIT THEN
    DUP USCOL-S-UNAVAILABLE = IF DROP _UCSN-SET-UNAVAILABLE EXIT THEN
    DROP _UCSN-SET-INVALID ;

: _UCSN-MAP-TREE  ( status -- )
    DUP UTUI-RESOLVED-S-OK = IF DROP EXIT THEN
    UTUI-RESOLVED-S-UNAVAILABLE = IF
        _UCSN-SET-UNAVAILABLE
    ELSE
        _UCSN-SET-INVALID
    THEN ;

: _UCSN-MAP-MOUNTED  ( status -- )
    DUP _UTUI-MC-S-OK = IF DROP EXIT THEN
    DUP _UTUI-MC-S-UNAVAILABLE = IF
        DROP _UCSN-SET-UNAVAILABLE
    ELSE
        DROP _UCSN-SET-INVALID
    THEN ;

: _UCSN-CLEAR-OUTPUT  ( -- )
    _UCSN-DIRTY-DESCRIPTOR-U @ ?DUP IF
        _UCSN-DESCRIPTORS-A @ SWAP 0 FILL
    THEN
    _UCSN-DIRTY-NATIVE-U @ ?DUP IF
        _UCSN-NATIVE-A @ SWAP 0 FILL
    THEN ;

: _UCSN-CLEAR-SCRATCH  ( -- )
    _UCSN-RANGES-VALID @ 0= IF EXIT THEN
    _UCSN-BUILDER @ USCOL-BUILDER-SIZE 0 FILL
    _UCSN-DIRTY-VALIDATION-U @ ?DUP IF
        _UCSN-VALIDATION-A @ SWAP 0 FILL
    THEN
    _UCSN-DIRTY-WORK-U @ ?DUP IF
        _UCSN-WORK-A @ SWAP 0 FILL
    THEN ;

: _UCSN-BOOL?  ( flag -- valid )  DUP 0= SWAP -1 = OR ;

\ =====================================================================
\  One coherent resolved-tree capture
\ =====================================================================

: _UCSN-V-ARGS?  ( -- flag )
    _UCSN-V-INDEX @ 0< _UCSN-V-ORDINAL @ 0< OR IF 0 EXIT THEN
    _UCSN-V-LOCAL @ _UCSN-BOOL? 0= IF 0 EXIT THEN
    _UCSN-V-EFFECTIVE @ _UCSN-BOOL? 0= IF 0 EXIT THEN
    _UCSN-V-EFFECTIVE @ _UCSN-V-LOCAL @ 0= AND IF 0 EXIT THEN
    _UCSN-V-RESOLVED-U @ DUP 0= SWAP UTUI-RESOLVED-SIZE = OR
        0= IF 0 EXIT THEN
    _UCSN-V-EFFECTIVE @ IF
        _UCSN-V-RESOLVED-U @ UTUI-RESOLVED-SIZE <> IF 0 EXIT THEN
        _UCSN-V-RESOLVED-A @ UTUI-RESOLVED-SIZE
            UTUI-RESOLVED-VALID? 0= IF 0 EXIT THEN
    THEN
    _UCSN-V-ELEM @ UIDL-ELEM-INDEX? 0= IF DROP 0 EXIT THEN
    _UCSN-V-INDEX @ = ;

: _UCSN-V-CAPACITY?  ( -- flag )
    _UCSN-V-INDEX @ _UCSN-WORK-SOURCE-CAP @ U< 0= IF
        _UCSN-SET-INVALID 0 EXIT
    THEN
    _UCSN-COUNT @ _UCSN-WORK-NODE-CAP @ U< 0= IF
        _UCSN-SET-CAPACITY 0 EXIT
    THEN
    _UCSN-COUNT @ _UCSN-DESCRIPTOR-CAP @ U< 0= IF
        _UCSN-SET-CAPACITY 0 EXIT
    THEN
    _UCSN-V-INDEX @ _UCSN-WORK-SOURCE-AT _UCSN-V-SOURCE-WORK !
    _UCSN-COUNT @ _UCSN-WORK-NODE-AT _UCSN-V-WORK !
    \ Dense nodes are claimed only at COUNT.  Initialize the selected node
    \ locally instead of clearing the entire capacity-sized node arena, and
    \ advance the dirty prefix before FILL for caught-write cleanup.
    _UCSN-WORK-SOURCE-U @
    _UCSN-COUNT @ 1+ UCSN-WORK-NODE-SIZE * +
    DUP _UCSN-WORK-U @ U> IF DROP _UCSN-SET-INVALID 0 EXIT THEN
    _UCSN-DIRTY-WORK-U !
    _UCSN-V-WORK @ UCSN-WORK-NODE-SIZE 0 FILL
    -1 ;

\ Probe the visitor-scoped UIDL seam using the builder span.  UNSUPPORTED is
\ the ordinary result for every non-collection node and contributes nothing.
: _UCSN-V-PROBE?  ( -- supported? )
    _UCSN-BUILDER @ USCOL-BUILDER-SIZE _UCSN-V-ELEM @
        UTUI-VISITED-COLLECTION-STORAGE-DISJOINT?
    DUP USCOL-S-UNSUPPORTED = IF 2DROP 0 EXIT THEN
    DUP USCOL-S-OK <> IF
        >R DROP R> _UCSN-MAP-USCOL 0 EXIT
    THEN
    DROP 0= IF _UCSN-SET-INVALID 0 EXIT THEN
    -1 ;

: _UCSN-V-SPAN-DISJOINT?  ( address bytes -- flag )
    _UCSN-V-MOUNTED @ IF 2DROP -1 EXIT THEN
    _UCSN-V-SPAN-U ! _UCSN-V-SPAN-A !
    _UCSN-V-SPAN-A @ _UCSN-V-SPAN-U @ _UCSN-V-ELEM @
        UTUI-VISITED-COLLECTION-STORAGE-DISJOINT?
    DUP USCOL-S-OK <> IF
        >R DROP R> _UCSN-MAP-USCOL 0 EXIT
    THEN
    DROP DUP 0= IF _UCSN-SET-INVALID THEN ;

: _UCSN-V-STORAGE?  ( -- flag )
    _UCSN-VALIDATION-A @ _UCSN-VALIDATION-U @
        _UCSN-V-SPAN-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-WORK-A @ _UCSN-WORK-U @
        _UCSN-V-SPAN-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-DESCRIPTORS-A @ _UCSN-DESCRIPTORS-U @
        _UCSN-V-SPAN-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-NATIVE-A @ _UCSN-NATIVE-U @
        _UCSN-V-SPAN-DISJOINT? ;

: _UCSN-IADD-NONNEG?  ( signed nonnegative -- sum flag )
    DUP 0< IF 2DROP 0 0 EXIT THEN
    >R
    DUP _UCSN-SIGNED-MAX R@ - > IF
        DROP R> DROP 0 0 EXIT
    THEN
    R> + -1 ;

: _UCSN-V-TAKE-GEOMETRY?  ( geometry-fields status -- flag )
    DUP USCOL-S-OK <> IF
        >R 2DROP 2DROP 2DROP 2DROP R> _UCSN-MAP-USCOL 0 EXIT
    THEN
    DROP
    _UCSN-V-CLIP-WIDTH ! _UCSN-V-CLIP-HEIGHT !
    _UCSN-V-CLIP-COLUMN ! _UCSN-V-CLIP-ROW !
    _UCSN-V-EXTENT-WIDTH ! _UCSN-V-EXTENT-HEIGHT !
    _UCSN-V-ORIGIN-COLUMN ! _UCSN-V-ORIGIN-ROW !
    -1 ;

: _UCSN-V-DIRECT-GEOMETRY?  ( -- flag )
    _UCSN-V-RESOLVED-A @ _UCSN-V-RESOLVED-U @ _UCSN-V-ELEM @
        _UTUI-VISITED-COLLECTION-GEOMETRY
    _UCSN-V-TAKE-GEOMETRY? ;

: _UCSN-V-MOUNTED-GEOMETRY?  ( -- flag )
    _UTUI-MOUNTED-COLLECTION-GEOMETRY
    _UCSN-V-TAKE-GEOMETRY? ;

: _UCSN-V-PRODUCE  ( destination capacity -- bytes status )
    _UCSN-V-PRODUCER-CAP ! _UCSN-V-PRODUCER-DST !
    _UCSN-V-MOUNTED @ IF
        _UCSN-V-PRODUCER-DST @ _UCSN-V-PRODUCER-CAP @
        _UCSN-BUILDER @ _UTUI-MOUNTED-COLLECTION-CAPTURE-PREFLIGHTED
        EXIT
    THEN
    _UCSN-V-ROOT-KEY @ _UCSN-V-PRODUCER-DST @
    _UCSN-V-PRODUCER-CAP @ _UCSN-BUILDER @ _UCSN-V-ELEM @
        _UTUI-VISITED-COLLECTION-CAPTURE-PREFLIGHTED ;

: _UCSN-V-CLIP-ROOT?  ( -- flag )
    _UCSN-V-ROW @ _UCSN-V-HEIGHT @ _UCSN-IADD-NONNEG?
        0= IF DROP 0 EXIT THEN _UCSN-V-ROOT-BOTTOM !
    _UCSN-V-COLUMN @ _UCSN-V-WIDTH @ _UCSN-IADD-NONNEG?
        0= IF DROP 0 EXIT THEN _UCSN-V-ROOT-RIGHT !
    _UCSN-V-CLIP-ROW @ _UCSN-V-CLIP-HEIGHT @ _UCSN-IADD-NONNEG?
        0= IF DROP 0 EXIT THEN _UCSN-V-CLIP-BOTTOM !
    _UCSN-V-CLIP-COLUMN @ _UCSN-V-CLIP-WIDTH @
        _UCSN-IADD-NONNEG? 0= IF DROP 0 EXIT THEN _UCSN-V-CLIP-RIGHT !

    _UCSN-V-ROW @ _UCSN-V-CLIP-ROW @ MAX _UCSN-V-CLIP-ROW !
    _UCSN-V-ROOT-BOTTOM @ _UCSN-V-CLIP-BOTTOM @ MIN
        _UCSN-V-CLIP-BOTTOM !
    _UCSN-V-CLIP-BOTTOM @ _UCSN-V-CLIP-ROW @ 2DUP > IF
        -
    ELSE
        2DROP 0
    THEN
    _UCSN-V-CLIP-HEIGHT !

    _UCSN-V-COLUMN @ _UCSN-V-CLIP-COLUMN @ MAX
        _UCSN-V-CLIP-COLUMN !
    _UCSN-V-ROOT-RIGHT @ _UCSN-V-CLIP-RIGHT @ MIN
        _UCSN-V-CLIP-RIGHT !
    _UCSN-V-CLIP-RIGHT @ _UCSN-V-CLIP-COLUMN @ 2DUP > IF
        -
    ELSE
        2DROP 0
    THEN
    _UCSN-V-CLIP-WIDTH !
    -1 ;

: _UCSN-V-ROOT-FIT?  ( -- flag )
    _UCSN-V-ENTRY @ USCOL-ROOT-ROW@
    _UCSN-V-EXTENT-HEIGHT @ DUP 0< IF 2DROP 0 EXIT THEN
    2DUP U> IF 2DROP 0 EXIT THEN
    SWAP _UCSN-V-ENTRY @ USCOL-ROOT-HEIGHT@ DUP _UCSN-V-HEIGHT !
    >R - R> U< IF 0 EXIT THEN

    _UCSN-V-ENTRY @ USCOL-ROOT-COLUMN@
    _UCSN-V-EXTENT-WIDTH @ DUP 0< IF 2DROP 0 EXIT THEN
    2DUP U> IF 2DROP 0 EXIT THEN
    SWAP _UCSN-V-ENTRY @ USCOL-ROOT-WIDTH@ DUP _UCSN-V-WIDTH !
    >R - R> U< IF 0 EXIT THEN

    _UCSN-V-ORIGIN-ROW @
    _UCSN-V-ENTRY @ USCOL-ROOT-ROW@ _UCSN-IADD-NONNEG?
        0= IF DROP 0 EXIT THEN _UCSN-V-ROW !
    _UCSN-V-ORIGIN-COLUMN @
    _UCSN-V-ENTRY @ USCOL-ROOT-COLUMN@ _UCSN-IADD-NONNEG?
        0= IF DROP 0 EXIT THEN _UCSN-V-COLUMN !
    _UCSN-V-RESOLVED-A @ 64 + @ _UCSN-V-Z !
    _UCSN-V-CLIP-ROOT? ;

: _UCSN-V-VALIDATE?  ( -- flag )
    _UCSN-V-ENTRY @ _UCSN-V-ENTRY-U @
        USCOL-VALIDATION-WORK-BYTES
    DUP USCOL-S-OK <> IF
        >R DROP R> _UCSN-MAP-USCOL 0 EXIT
    THEN
    DROP DUP _UCSN-VALIDATION-U @ U> IF
        DROP _UCSN-SET-CAPACITY 0 EXIT
    THEN
    DUP _UCSN-V-VALIDATION-U !
    DUP _UCSN-DIRTY-VALIDATION-U @ U> IF
        DUP _UCSN-DIRTY-VALIDATION-U !
    THEN
    DROP
    _UCSN-V-ENTRY @ _UCSN-V-ENTRY-U @
    _UCSN-V-VALIDATION-U @ ?DUP IF
        _UCSN-VALIDATION-A @ SWAP
    ELSE
        0 0
    THEN
    _UCSN-V-WORK @ _UCSN-D.SUMMARY USCOL-ENTRY-VALIDATE
    DUP USCOL-S-OK <> IF _UCSN-MAP-USCOL 0 EXIT THEN DROP
    _UCSN-V-WORK @ UCSN-DESCRIPTOR-FAMILY@
        _UCSN-COLLECTION-FAMILY? 0= IF _UCSN-SET-INVALID 0 EXIT THEN
    _UCSN-V-WORK @ UCSN-DESCRIPTOR-ROOT-KEY@
        _UCSN-V-ROOT-KEY @ <> IF _UCSN-SET-INVALID 0 EXIT THEN
    _UCSN-V-WORK @ UCSN-DESCRIPTOR-ENTRY-BYTES@
        _UCSN-V-ENTRY-U @ <> IF _UCSN-SET-INVALID 0 EXIT THEN
    _UCSN-V-ROOT-FIT? 0= IF _UCSN-SET-INVALID 0 EXIT THEN
    -1 ;

: _UCSN-V-WRITE-METADATA  ( -- )
    _UCSN-V-INDEX @ _UCSN-V-WORK @ _UCSN-D.INDEX !
    _UCSN-V-GENERATION @ _UCSN-V-WORK @ _UCSN-D.GENERATION !
    _UCSN-NATIVE-USED @ _UCSN-V-WORK @ _UCSN-D.NATIVE-O !
    _UCSN-V-ROW @ _UCSN-V-WORK @ _UCSN-D.ROW !
    _UCSN-V-COLUMN @ _UCSN-V-WORK @ _UCSN-D.COLUMN !
    _UCSN-V-HEIGHT @ _UCSN-V-WORK @ _UCSN-D.HEIGHT !
    _UCSN-V-WIDTH @ _UCSN-V-WORK @ _UCSN-D.WIDTH !
    _UCSN-V-CLIP-ROW @ _UCSN-V-WORK @ _UCSN-D.CLIP-ROW !
    _UCSN-V-CLIP-COLUMN @ _UCSN-V-WORK @ _UCSN-D.CLIP-COLUMN !
    _UCSN-V-CLIP-HEIGHT @ _UCSN-V-WORK @ _UCSN-D.CLIP-HEIGHT !
    _UCSN-V-CLIP-WIDTH @ _UCSN-V-WORK @ _UCSN-D.CLIP-WIDTH !
    _UCSN-V-Z @ _UCSN-V-WORK @ _UCSN-D.Z !
    UCSN-SOURCE-UIDL _UCSN-V-WORK @ _UCSN-D.SOURCE ! ;

\ Link one dense node into its source's contiguous, ascending-root run.  The
\ current direct widget emits one root, while this shape already admits a
\ future generic composite producer that emits several roots for one source.
: _UCSN-V-LINK?  ( -- flag )
    _UCSN-V-SOURCE-WORK @ _UCSN-WS.FIRST @ _UCSN-V-RUN-FIRST !
    _UCSN-V-SOURCE-WORK @ _UCSN-WS.COUNT @ DUP
        _UCSN-V-RUN-COUNT !
    DUP 0= IF
        DROP
        _UCSN-V-RUN-FIRST @ IF _UCSN-SET-INVALID 0 EXIT THEN
        _UCSN-COUNT @ 1+ _UCSN-V-SOURCE-WORK @ _UCSN-WS.FIRST !
        1 _UCSN-V-SOURCE-WORK @ _UCSN-WS.COUNT !
        -1 EXIT
    THEN
    DROP
    _UCSN-V-RUN-FIRST @ DUP 0= IF DROP _UCSN-SET-INVALID 0 EXIT THEN
    1- DUP _UCSN-COUNT @ U> IF DROP _UCSN-SET-INVALID 0 EXIT THEN
    _UCSN-COUNT @ SWAP - _UCSN-V-RUN-COUNT @ <> IF
        _UCSN-SET-INVALID 0 EXIT
    THEN
    _UCSN-COUNT @ 1- _UCSN-WORK-NODE-AT
        DUP UCSN-DESCRIPTOR-SOURCE-GENERATION@
        _UCSN-V-WORK @ UCSN-DESCRIPTOR-SOURCE-GENERATION@ <> IF
        DROP _UCSN-SET-INVALID 0 EXIT
    THEN
    UCSN-DESCRIPTOR-ROOT-KEY@
    _UCSN-V-WORK @ UCSN-DESCRIPTOR-ROOT-KEY@ U< 0= IF
        _UCSN-SET-INVALID 0 EXIT
    THEN
    _UCSN-V-RUN-COUNT @ 1+ DUP 0= IF
        DROP _UCSN-SET-INVALID 0 EXIT
    THEN
    _UCSN-V-SOURCE-WORK @ _UCSN-WS.COUNT !
    -1 ;

\ _UCSN-V-REFUSED ( -- )
\   A root's own widget could not publish it: it had nothing to show, or it
\   or its entry was refused.  Leave that root out, so CELL draws its area
\   and the snapshot keeps its other roots, and keep nothing of it: its
\   entry bytes and node are cleared as a fully clipped root's are.  A
\   capacity refusal stays the snapshot's.
: _UCSN-V-REFUSED  ( -- )
    _UCSN-STATUS @ DUP UCSN-S-UNAVAILABLE = SWAP UCSN-S-INVALID = OR
        0= IF EXIT THEN
    _UCSN-V-ENTRY-U @ ?DUP IF _UCSN-V-ENTRY @ SWAP 0 FILL THEN
    _UCSN-V-WORK @ ?DUP IF UCSN-WORK-NODE-SIZE 0 FILL THEN
    _UCSN-NATIVE-USED @ _UCSN-DIRTY-NATIVE-U !
    UCSN-S-OK _UCSN-STATUS ! ;

: _UCSN-V-CAPTURE  ( -- )
    _UCSN-V-CLIP-HEIGHT @ 0= _UCSN-V-CLIP-WIDTH @ 0= OR IF EXIT THEN
    _UCSN-V-CAPACITY? 0= IF EXIT THEN
    _UCSN-V-STORAGE? 0= IF EXIT THEN
    _UCSN-NATIVE-U @ _UCSN-NATIVE-USED @ - DUP 0= IF
        DROP _UCSN-SET-CAPACITY EXIT
    THEN
    _UCSN-V-REMAINING !
    0 _UCSN-V-ENTRY-U !

    \ Measure through the same visitor-scoped canonical producer while the
    \ outer UIDL-TUI/UIDL observation is still held.  Capacity refusal then
    \ occurs before the inactive native bank is touched.
    0 0 _UCSN-V-PRODUCE
    DUP USCOL-S-OK <> IF
        >R DROP R> _UCSN-MAP-USCOL _UCSN-V-REFUSED EXIT
    THEN
    DROP
    DUP 0> 0= OVER 7 AND OR IF
        DROP _UCSN-SET-INVALID _UCSN-V-REFUSED EXIT
    THEN
    DUP _UCSN-V-REMAINING @ U> IF
        DROP _UCSN-SET-CAPACITY EXIT
    THEN
    _UCSN-V-ENTRY-U !

    _UCSN-NATIVE-A @ _UCSN-NATIVE-USED @ + _UCSN-V-ENTRY !
    _UCSN-NATIVE-USED @ _UCSN-V-ENTRY-U @ + DUP
        _UCSN-V-NEXT-NATIVE !
        _UCSN-DIRTY-NATIVE-U !
    _UCSN-V-ENTRY @ _UCSN-V-ENTRY-U @ _UCSN-V-PRODUCE
    DUP USCOL-S-OK <> IF
        >R DROP R> _UCSN-MAP-USCOL _UCSN-V-REFUSED EXIT
    THEN
    DROP _UCSN-V-ENTRY-U @ <> IF
        _UCSN-SET-INVALID _UCSN-V-REFUSED EXIT
    THEN

    _UCSN-V-VALIDATE? 0= IF _UCSN-V-REFUSED EXIT THEN
    _UCSN-V-CLIP-HEIGHT @ 0= _UCSN-V-CLIP-WIDTH @ 0= OR IF
        _UCSN-V-ENTRY @ _UCSN-V-ENTRY-U @ 0 FILL
        _UCSN-V-WORK @ UCSN-WORK-NODE-SIZE 0 FILL
        _UCSN-NATIVE-USED @ _UCSN-DIRTY-NATIVE-U !
        EXIT
    THEN
    _UCSN-V-WRITE-METADATA
    _UCSN-V-LINK? 0= IF EXIT THEN
    _UCSN-V-NEXT-NATIVE @ _UCSN-NATIVE-USED !
    1 _UCSN-COUNT +! ;

: _UCSN-TREE-VISITOR
    ( elem source-index sibling-ordinal local-visible effective-visible resolved available -- )
    _UCSN-V-RESOLVED-U ! _UCSN-V-RESOLVED-A !
    _UCSN-V-EFFECTIVE ! _UCSN-V-LOCAL ! _UCSN-V-ORDINAL !
    _UCSN-V-INDEX ! _UCSN-V-ELEM !
    _UCSN-STATUS @ UCSN-S-OK <> IF EXIT THEN
    _UCSN-V-ARGS? 0= IF _UCSN-SET-INVALID EXIT THEN
    _UCSN-V-EFFECTIVE @ 0= IF EXIT THEN
    _UCSN-V-PROBE? 0= IF EXIT THEN
    0 _UCSN-V-MOUNTED ! 0 _UCSN-V-GENERATION !
    0 _UCSN-V-WORK ! 0 _UCSN-V-ENTRY-U !
    \ The UIDL pool index is the outer stable key, so every direct canonical
    \ collection owns semantic subkey one in generation zero.
    1 _UCSN-V-ROOT-KEY !
    _UCSN-V-DIRECT-GEOMETRY? 0= IF _UCSN-V-REFUSED EXIT THEN
    _UCSN-V-CAPTURE ;

: _UCSN-MOUNTED-VISITOR
    ( source-index source-generation root-key resolved available -- )
    _UCSN-V-RESOLVED-U ! _UCSN-V-RESOLVED-A !
    _UCSN-V-ROOT-KEY ! _UCSN-V-GENERATION ! _UCSN-V-INDEX !
    _UCSN-STATUS @ UCSN-S-OK <> IF EXIT THEN
    _UCSN-V-INDEX @ DUP 0< IF DROP _UCSN-SET-INVALID EXIT THEN
    DUP _UCSN-WORK-SOURCE-CAP @ U< 0= IF
        DROP _UCSN-SET-INVALID EXIT
    THEN
    _UDL-ELEMSZ * _UDL-ELEMS + _UCSN-V-ELEM !
    _UCSN-V-GENERATION @ _UTUI-MC-GENERATION-VALID? 0= IF
        _UCSN-SET-INVALID EXIT
    THEN
    _UCSN-V-ROOT-KEY @ 0= IF _UCSN-SET-INVALID EXIT THEN
    _UCSN-V-RESOLVED-U @ UTUI-RESOLVED-SIZE <> IF
        _UCSN-SET-INVALID EXIT
    THEN
    _UCSN-V-RESOLVED-A @ _UCSN-V-RESOLVED-U @
        UTUI-RESOLVED-VALID? 0= IF _UCSN-SET-INVALID EXIT THEN
    -1 _UCSN-V-MOUNTED !
    0 _UCSN-V-WORK ! 0 _UCSN-V-ENTRY-U !
    _UCSN-V-MOUNTED-GEOMETRY? 0= IF _UCSN-V-REFUSED EXIT THEN
    _UCSN-V-CAPTURE ;

\ =====================================================================
\  Pass 2 -- canonical ascending source-key emission
\ =====================================================================

: _UCSN-E-GEOMETRY?  ( -- flag )
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-HEIGHT@ DUP 0< IF DROP 0 EXIT THEN
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-ROW@ SWAP _UCSN-IADD-NONNEG?
        0= IF DROP 0 EXIT THEN _UCSN-E-ROOT-BOTTOM !
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-WIDTH@ DUP 0< IF DROP 0 EXIT THEN
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-COLUMN@ SWAP _UCSN-IADD-NONNEG?
        0= IF DROP 0 EXIT THEN _UCSN-E-ROOT-RIGHT !
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-CLIP-HEIGHT@
        DUP 0> 0= IF DROP 0 EXIT THEN
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-CLIP-ROW@ SWAP
        _UCSN-IADD-NONNEG? 0= IF DROP 0 EXIT THEN
        _UCSN-E-CLIP-BOTTOM !
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-CLIP-WIDTH@
        DUP 0> 0= IF DROP 0 EXIT THEN
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-CLIP-COLUMN@ SWAP
        _UCSN-IADD-NONNEG? 0= IF DROP 0 EXIT THEN
        _UCSN-E-CLIP-RIGHT !
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-CLIP-ROW@
        _UCSN-E-WORK @ UCSN-DESCRIPTOR-ROW@ < IF 0 EXIT THEN
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-CLIP-COLUMN@
        _UCSN-E-WORK @ UCSN-DESCRIPTOR-COLUMN@ < IF 0 EXIT THEN
    _UCSN-E-CLIP-BOTTOM @ _UCSN-E-ROOT-BOTTOM @ > IF 0 EXIT THEN
    _UCSN-E-CLIP-RIGHT @ _UCSN-E-ROOT-RIGHT @ > IF 0 EXIT THEN
    -1 ;

: _UCSN-E-WORK?  ( -- flag )
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-SOURCE@
        UCSN-SOURCE-UIDL <> IF 0 EXIT THEN
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-SOURCE-INDEX@
        _UCSN-E-INDEX @ <> IF 0 EXIT THEN
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-SOURCE-GENERATION@
        -1 = IF 0 EXIT THEN
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-ROOT-KEY@ 0= IF 0 EXIT THEN
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-FAMILY@
        _UCSN-COLLECTION-FAMILY? 0= IF 0 EXIT THEN
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-NATIVE-OFFSET@
        DUP _UCSN-E-NATIVE-O ! 0< IF 0 EXIT THEN
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-ENTRY-BYTES@
        DUP _UCSN-E-NATIVE-U ! 0> 0= IF 0 EXIT THEN
    _UCSN-E-NATIVE-O @ _UCSN-NATIVE-USED @ U> IF 0 EXIT THEN
    _UCSN-NATIVE-USED @ _UCSN-E-NATIVE-O @ -
        _UCSN-E-NATIVE-U @ U< 0=
    _UCSN-E-GEOMETRY? AND ;

: _UCSN-EMIT-ONE  ( index work -- )
    _UCSN-E-WORK ! _UCSN-E-INDEX !
    _UCSN-EMITTED @ _UCSN-DESCRIPTOR-CAP @ U< 0= IF
        _UCSN-SET-CAPACITY EXIT
    THEN
    _UCSN-E-WORK? 0= IF _UCSN-SET-INVALID EXIT THEN
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-ROOT-KEY@
    _UCSN-E-HAVE-PRIOR @ IF
        _UCSN-E-PRIOR-ROOT @ OVER U< 0= IF
            DROP _UCSN-SET-INVALID EXIT
        THEN
    THEN
    _UCSN-E-PRIOR-ROOT !
    _UCSN-E-WORK @ UCSN-DESCRIPTOR-SOURCE-GENERATION@
    _UCSN-E-HAVE-PRIOR @ IF
        _UCSN-E-PRIOR-GENERATION @ OVER <> IF
            DROP _UCSN-SET-INVALID EXIT
        THEN
    THEN
    _UCSN-E-PRIOR-GENERATION !
    -1 _UCSN-E-HAVE-PRIOR !
    _UCSN-EMITTED @ 1+ UCSN-DESCRIPTOR-SIZE *
        _UCSN-DIRTY-DESCRIPTOR-U !
    _UCSN-E-WORK @ _UCSN-EMITTED @ _UCSN-DESCRIPTOR-AT
        UCSN-DESCRIPTOR-SIZE CMOVE
    1 _UCSN-EMITTED +! ;

: _UCSN-E-RUN?  ( source-work -- flag )
    DUP _UCSN-WS.FIRST @ _UCSN-E-RUN-FIRST !
    _UCSN-WS.COUNT @ _UCSN-E-RUN-COUNT !
    _UCSN-E-RUN-COUNT @ 0= IF
        _UCSN-E-RUN-FIRST @ 0= EXIT
    THEN
    _UCSN-E-RUN-FIRST @ DUP 0= IF DROP 0 EXIT THEN
    1- DUP _UCSN-E-RUN-FIRST !
    _UCSN-COUNT @ U> IF 0 EXIT THEN
    _UCSN-E-RUN-COUNT @
        _UCSN-COUNT @ _UCSN-E-RUN-FIRST @ - U> 0= ;

: _UCSN-EMIT-SOURCE  ( source-index -- )
    DUP _UCSN-E-INDEX ! _UCSN-WORK-SOURCE-AT _UCSN-E-RUN?
    0= IF _UCSN-SET-INVALID EXIT THEN
    _UCSN-E-RUN-COUNT @ 0= IF EXIT THEN
    0 _UCSN-E-RUN-I ! 0 _UCSN-E-HAVE-PRIOR !
    BEGIN _UCSN-E-RUN-I @ _UCSN-E-RUN-COUNT @ U< WHILE
        _UCSN-E-RUN-FIRST @ _UCSN-E-RUN-I @ +
            _UCSN-WORK-NODE-AT
        _UCSN-E-INDEX @ SWAP _UCSN-EMIT-ONE
        _UCSN-STATUS @ UCSN-S-OK <> IF EXIT THEN
        1 _UCSN-E-RUN-I +!
    REPEAT ;

: _UCSN-EMIT-CANONICAL  ( -- )
    0 _UCSN-EMITTED ! 0 _UCSN-SCAN-I !
    BEGIN _UCSN-SCAN-I @ _UCSN-WORK-SOURCE-CAP @ U< WHILE
        _UCSN-SCAN-I @ _UCSN-EMIT-SOURCE
        _UCSN-STATUS @ UCSN-S-OK <> IF EXIT THEN
        1 _UCSN-SCAN-I +!
    REPEAT
    _UCSN-EMITTED @ _UCSN-COUNT @ <> IF _UCSN-SET-INVALID THEN ;

\ =====================================================================
\  Capture orchestration
\ =====================================================================

: _UCSN-FAIL-RESULT  ( -- 0 0 status )
    _UCSN-CLEAR-OUTPUT
    _UCSN-CLEAR-SCRATCH
    0 0 _UCSN-STATUS @ ;

: _UCSN-CAPTURE-BODY  ( -- descriptor-count native-used status )
    UCSN-S-OK _UCSN-STATUS !
    0 _UCSN-COUNT ! 0 _UCSN-EMITTED !
    0 _UCSN-NATIVE-USED !
    0 _UCSN-DIRTY-DESCRIPTOR-U !
    0 _UCSN-DIRTY-NATIVE-U !
    0 _UCSN-DIRTY-VALIDATION-U !
    _UCSN-WORK-SOURCE-U @ _UCSN-DIRTY-WORK-U !
    _UCSN-CLEAR-SCRATCH

    ['] _UCSN-TREE-VISITOR UTUI-RESOLVED-TREE-EACH _UCSN-MAP-TREE
    _UCSN-STATUS @ UCSN-S-OK <> IF _UCSN-FAIL-RESULT EXIT THEN
    ['] _UCSN-MOUNTED-VISITOR
        _UTUI-MOUNTED-COLLECTION-EACH-PREFLIGHTED _UCSN-MAP-MOUNTED
    _UCSN-STATUS @ UCSN-S-OK <> IF _UCSN-FAIL-RESULT EXIT THEN
    _UCSN-EMIT-CANONICAL
    _UCSN-STATUS @ UCSN-S-OK <> IF _UCSN-FAIL-RESULT EXIT THEN
    _UCSN-CLEAR-SCRATCH
    _UCSN-COUNT @ _UCSN-NATIVE-USED @ UCSN-S-OK ;

: _UCSN-WORK-LAYOUT?  ( -- flag )
    UIDL-ELEM-COUNT DUP 0> 0= IF DROP _UCSN-SET-INVALID 0 EXIT THEN
    DUP _UTUI-MAX-ELEMS U> IF DROP _UCSN-SET-INVALID 0 EXIT THEN
    DUP _UCSN-WORK-SOURCE-CAP !
    UCSN-WORK-SOURCE-ENTRY-SIZE _UCSN-SIZED-BYTES
    DUP 0= IF DROP _UCSN-SET-INVALID 0 EXIT THEN
    DUP _UCSN-WORK-SOURCE-U !
    _UCSN-WORK-U @ U> IF _UCSN-SET-CAPACITY 0 EXIT THEN
    _UCSN-WORK-A @ _UCSN-WORK-SOURCE-U @ + _UCSN-WORK-NODES-A !
    _UCSN-WORK-U @ _UCSN-WORK-SOURCE-U @ -
        UCSN-WORK-NODE-SIZE / _UCSN-WORK-NODE-CAP !
    -1 ;

: _UCSN-CAPTURE-OBSERVED  ( -- descriptor-count native-used status )
    UCSN-S-OK _UCSN-STATUS !
    0 _UCSN-RANGES-VALID !
    0 _UCSN-DIRTY-DESCRIPTOR-U ! 0 _UCSN-DIRTY-NATIVE-U !
    0 _UCSN-DIRTY-VALIDATION-U ! 0 _UCSN-DIRTY-WORK-U !
    _UCSN-RANGES? 0= IF 0 0 UCSN-S-INVALID EXIT THEN
    _UCSN-DESCRIPTORS-U @ UCSN-DESCRIPTOR-SIZE /
        _UCSN-DESCRIPTOR-CAP !
    -1 _UCSN-RANGES-VALID !
    _UCSN-WORK-LAYOUT? 0= IF _UCSN-FAIL-RESULT EXIT THEN
    _UCSN-CAPTURE-BODY ;

: _UCSN-CAPTURE-OBSERVED-CATCH
    ( -- descriptor-count native-used status )
    ['] _UCSN-CAPTURE-OBSERVED CATCH ?DUP IF
        DROP _UCSN-SET-INVALID _UCSN-FAIL-RESULT
    THEN ;

: _UCSN-CAPTURE-CALL  ( -- descriptor-count native-used status )
    ['] _UCSN-CAPTURE-OBSERVED-CATCH UTUI-RESOLVED-OBSERVE ;

: _UCSN-SCRUB  ( -- )
    0 _UCSN-BUILDER !
    0 _UCSN-VALIDATION-A ! 0 _UCSN-VALIDATION-U !
    0 _UCSN-WORK-A ! 0 _UCSN-WORK-U !
    0 _UCSN-WORK-SOURCE-CAP ! 0 _UCSN-WORK-SOURCE-U !
    0 _UCSN-WORK-NODES-A ! 0 _UCSN-WORK-NODE-CAP !
    0 _UCSN-DESCRIPTORS-A ! 0 _UCSN-DESCRIPTORS-U !
    0 _UCSN-DESCRIPTOR-CAP !
    0 _UCSN-NATIVE-A ! 0 _UCSN-NATIVE-U ! 0 _UCSN-RANGES-VALID !
    0 _UCSN-STATUS ! 0 _UCSN-COUNT !
    0 _UCSN-EMITTED ! 0 _UCSN-NATIVE-USED !
    0 _UCSN-DIRTY-DESCRIPTOR-U !
    0 _UCSN-DIRTY-NATIVE-U !
    0 _UCSN-DIRTY-VALIDATION-U ! 0 _UCSN-DIRTY-WORK-U !
    0 _UCSN-V-ELEM ! 0 _UCSN-V-INDEX ! 0 _UCSN-V-ORDINAL !
    0 _UCSN-V-LOCAL ! 0 _UCSN-V-EFFECTIVE !
    0 _UCSN-V-RESOLVED-A ! 0 _UCSN-V-RESOLVED-U !
    0 _UCSN-V-WORK ! 0 _UCSN-V-SOURCE-WORK !
    0 _UCSN-V-RUN-FIRST ! 0 _UCSN-V-RUN-COUNT !
    0 _UCSN-V-ROOT-KEY ! 0 _UCSN-V-GENERATION !
    0 _UCSN-V-MOUNTED ! 0 _UCSN-V-ENTRY !
    0 _UCSN-V-ENTRY-U ! 0 _UCSN-V-VALIDATION-U !
    0 _UCSN-V-NEXT-NATIVE !
    0 _UCSN-V-REMAINING !
    0 _UCSN-V-SPAN-A ! 0 _UCSN-V-SPAN-U !
    0 _UCSN-V-ROW ! 0 _UCSN-V-COLUMN ! 0 _UCSN-V-HEIGHT !
    0 _UCSN-V-WIDTH !
    0 _UCSN-V-ORIGIN-ROW ! 0 _UCSN-V-ORIGIN-COLUMN !
    0 _UCSN-V-EXTENT-HEIGHT ! 0 _UCSN-V-EXTENT-WIDTH !
    0 _UCSN-V-CLIP-ROW ! 0 _UCSN-V-CLIP-COLUMN !
    0 _UCSN-V-CLIP-HEIGHT ! 0 _UCSN-V-CLIP-WIDTH !
    0 _UCSN-V-ROOT-BOTTOM ! 0 _UCSN-V-ROOT-RIGHT !
    0 _UCSN-V-CLIP-BOTTOM ! 0 _UCSN-V-CLIP-RIGHT !
    0 _UCSN-V-Z !
    0 _UCSN-V-PRODUCER-DST ! 0 _UCSN-V-PRODUCER-CAP !
    0 _UCSN-SCAN-I ! 0 _UCSN-E-INDEX ! 0 _UCSN-E-WORK !
    0 _UCSN-E-NATIVE-O ! 0 _UCSN-E-NATIVE-U !
    0 _UCSN-E-RUN-FIRST ! 0 _UCSN-E-RUN-COUNT !
    0 _UCSN-E-RUN-I ! 0 _UCSN-E-PRIOR-ROOT !
    0 _UCSN-E-PRIOR-GENERATION ! 0 _UCSN-E-HAVE-PRIOR !
    0 _UCSN-E-ROOT-BOTTOM ! 0 _UCSN-E-ROOT-RIGHT !
    0 _UCSN-E-CLIP-BOTTOM ! 0 _UCSN-E-CLIP-RIGHT ! ;

: UCSN-CAPTURE
    ( builder validation-a validation-u work-a work-u descriptors-a descriptors-u native-a native-u -- descriptor-count native-used status )
    _UCSN-NATIVE-U ! _UCSN-NATIVE-A !
    _UCSN-DESCRIPTORS-U ! _UCSN-DESCRIPTORS-A !
    _UCSN-WORK-U ! _UCSN-WORK-A !
    _UCSN-VALIDATION-U ! _UCSN-VALIDATION-A ! _UCSN-BUILDER !
    0 _UCSN-RANGES-VALID !
    ['] _UCSN-CAPTURE-CALL CATCH ?DUP IF
        DROP 0 0 UCSN-S-INVALID
    THEN
    _UCSN-SCRUB ;

\ =====================================================================
\  Complete validation of one frozen descriptor/native slice
\ =====================================================================

VARIABLE _UCSN-F-VALIDATION-A
VARIABLE _UCSN-F-VALIDATION-U
VARIABLE _UCSN-F-WORK-A
VARIABLE _UCSN-F-WORK-U
VARIABLE _UCSN-F-DESCRIPTORS-A
VARIABLE _UCSN-F-DESCRIPTORS-U
VARIABLE _UCSN-F-NATIVE-A
VARIABLE _UCSN-F-NATIVE-U
VARIABLE _UCSN-F-RANGES-VALID
VARIABLE _UCSN-F-STATUS
VARIABLE _UCSN-F-COUNT
VARIABLE _UCSN-F-WORK-NEED
VARIABLE _UCSN-F-DIRTY-VALIDATION-U
VARIABLE _UCSN-F-DIRTY-WORK-U

VARIABLE _UCSN-F-I
VARIABLE _UCSN-F-DESCRIPTOR
VARIABLE _UCSN-F-ENTRY
VARIABLE _UCSN-F-ENTRY-U
VARIABLE _UCSN-F-NATIVE-O
VARIABLE _UCSN-F-VALIDATION-NEED
VARIABLE _UCSN-F-INDEX
VARIABLE _UCSN-F-GENERATION
VARIABLE _UCSN-F-ROOT-KEY
VARIABLE _UCSN-F-PRIOR-INDEX
VARIABLE _UCSN-F-PRIOR-GENERATION
VARIABLE _UCSN-F-PRIOR-ROOT
VARIABLE _UCSN-F-HAVE-PRIOR
VARIABLE _UCSN-F-ROOT-BOTTOM
VARIABLE _UCSN-F-ROOT-RIGHT
VARIABLE _UCSN-F-CLIP-BOTTOM
VARIABLE _UCSN-F-CLIP-RIGHT
VARIABLE _UCSN-F-CURSOR

\ The comparison summary is independent of both the frozen descriptor and
\ caller validation work.  It remains module-owned and is scrubbed at every
\ public return.  USCOL-ENTRY-VALIDATE requires an eight-byte-aligned
\ summary, and CREATE promises only byte alignment, so the summary is the
\ aligned span inside a slightly larger reservation.
CREATE _UCSN-F-SUMMARY-MEM USCOL-SUMMARY-SIZE 7 + ALLOT
: _UCSN-F-SUMMARY  ( -- summary )  _UCSN-F-SUMMARY-MEM 7 + -8 AND ;

\ Private unsigned-cell heapsort for the offset ledger.  Descriptor order is
\ canonical source/root order, whereas the native bank retains visit order;
\ sorting offsets is therefore required before exact coverage can be proved.
VARIABLE _UCSN-FS-BASE
VARIABLE _UCSN-FS-COUNT
VARIABLE _UCSN-FS-ROOT
VARIABLE _UCSN-FS-CHILD
VARIABLE _UCSN-FS-LARGEST
VARIABLE _UCSN-FS-START
VARIABLE _UCSN-FS-END
VARIABLE _UCSN-FS-TEMP

: _UCSN-FS-AT  ( index -- address )
    8 * _UCSN-FS-BASE @ + ;

: _UCSN-FS-SWAP  ( index-a index-b -- )
    _UCSN-FS-AT SWAP _UCSN-FS-AT
    OVER @ _UCSN-FS-TEMP !
    DUP @ ROT !
    _UCSN-FS-TEMP @ SWAP ! ;

: _UCSN-FS-SIFT  ( root count -- )
    _UCSN-FS-COUNT ! _UCSN-FS-ROOT !
    BEGIN
        _UCSN-FS-ROOT @ 2* 1+ DUP _UCSN-FS-CHILD !
        _UCSN-FS-COUNT @ U<
    WHILE
        _UCSN-FS-CHILD @ _UCSN-FS-LARGEST !
        _UCSN-FS-CHILD @ 1+ _UCSN-FS-COUNT @ U< IF
            _UCSN-FS-CHILD @ _UCSN-FS-AT @
            _UCSN-FS-CHILD @ 1+ _UCSN-FS-AT @ U< IF
                _UCSN-FS-CHILD @ 1+ _UCSN-FS-LARGEST !
            THEN
        THEN
        _UCSN-FS-ROOT @ _UCSN-FS-AT @
        _UCSN-FS-LARGEST @ _UCSN-FS-AT @ U< IF
            _UCSN-FS-ROOT @ _UCSN-FS-LARGEST @ _UCSN-FS-SWAP
            _UCSN-FS-LARGEST @ _UCSN-FS-ROOT !
        ELSE
            EXIT
        THEN
    REPEAT ;

: _UCSN-FS-SORT  ( address count -- )
    _UCSN-FS-COUNT ! _UCSN-FS-BASE !
    _UCSN-FS-COUNT @ 2 U< IF EXIT THEN
    _UCSN-FS-COUNT @ 2 / 1- _UCSN-FS-START !
    BEGIN _UCSN-FS-START @ 0>= WHILE
        _UCSN-FS-START @ _UCSN-FS-COUNT @ _UCSN-FS-SIFT
        -1 _UCSN-FS-START +!
    REPEAT
    _UCSN-FS-COUNT @ 1- _UCSN-FS-END !
    BEGIN _UCSN-FS-END @ 0> WHILE
        0 _UCSN-FS-END @ _UCSN-FS-SWAP
        0 _UCSN-FS-END @ _UCSN-FS-SIFT
        -1 _UCSN-FS-END +!
    REPEAT ;

: _UCSN-F-DESCRIPTOR-AT  ( ordinal -- descriptor )
    UCSN-DESCRIPTOR-SIZE * _UCSN-F-DESCRIPTORS-A @ + ;

: _UCSN-F-OFFSET-AT  ( ordinal -- address )
    8 * _UCSN-F-WORK-A @ + ;

: _UCSN-F-SET-CAPACITY  ( -- )
    _UCSN-F-STATUS @ UCSN-S-OK = IF
        UCSN-S-CAPACITY _UCSN-F-STATUS !
    THEN ;

: _UCSN-F-SET-INVALID  ( -- )
    UCSN-S-INVALID _UCSN-F-STATUS ! ;

: _UCSN-F-MAP-USCOL  ( status -- )
    DUP USCOL-S-OK = IF DROP EXIT THEN
    USCOL-S-CAPACITY = IF
        _UCSN-F-SET-CAPACITY
    ELSE
        _UCSN-F-SET-INVALID
    THEN ;

: _UCSN-F-RANGES?  ( -- flag )
    _UCSN-F-VALIDATION-A @ _UCSN-F-VALIDATION-U @
        _UCSN-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _UCSN-F-VALIDATION-U @ IF
        _UCSN-F-VALIDATION-A @ _UCSN-ALIGNED? 0= IF 0 EXIT THEN
    THEN
    _UCSN-F-WORK-A @ _UCSN-F-WORK-U @
        _UCSN-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _UCSN-F-WORK-U @ IF
        _UCSN-F-WORK-A @ _UCSN-ALIGNED? 0= IF 0 EXIT THEN
    THEN
    _UCSN-F-DESCRIPTORS-A @ _UCSN-F-DESCRIPTORS-U @
        _UCSN-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _UCSN-F-DESCRIPTORS-U @ UCSN-DESCRIPTOR-SIZE MOD IF 0 EXIT THEN
    _UCSN-F-DESCRIPTORS-U @ IF
        _UCSN-F-DESCRIPTORS-A @ _UCSN-ALIGNED? 0= IF 0 EXIT THEN
    THEN
    _UCSN-F-NATIVE-A @ _UCSN-F-NATIVE-U @
        _UCSN-OPTIONAL-SPAN? 0= IF 0 EXIT THEN
    _UCSN-F-NATIVE-U @ 7 AND IF 0 EXIT THEN
    _UCSN-F-NATIVE-U @ IF
        _UCSN-F-NATIVE-A @ _UCSN-ALIGNED? 0= IF 0 EXIT THEN
    THEN
    _UCSN-F-DESCRIPTORS-U @ 0=
        _UCSN-F-NATIVE-U @ 0= <> IF 0 EXIT THEN

    _UCSN-F-VALIDATION-A @ _UCSN-F-VALIDATION-U @
        _UCSN-OWNED-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-F-WORK-A @ _UCSN-F-WORK-U @
        _UCSN-OWNED-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-F-DESCRIPTORS-A @ _UCSN-F-DESCRIPTORS-U @
        _UCSN-OWNED-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-F-NATIVE-A @ _UCSN-F-NATIVE-U @
        _UCSN-OWNED-DISJOINT? 0= IF 0 EXIT THEN

    _UCSN-F-VALIDATION-A @ _UCSN-F-VALIDATION-U @
        USCOL-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-F-WORK-A @ _UCSN-F-WORK-U @
        USCOL-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-F-DESCRIPTORS-A @ _UCSN-F-DESCRIPTORS-U @
        USCOL-STORAGE-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-F-NATIVE-A @ _UCSN-F-NATIVE-U @
        USCOL-STORAGE-DISJOINT? 0= IF 0 EXIT THEN

    _UCSN-F-VALIDATION-A @ _UCSN-F-VALIDATION-U @
        _UCSN-F-WORK-A @ _UCSN-F-WORK-U @
        _UCSN-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-F-VALIDATION-A @ _UCSN-F-VALIDATION-U @
        _UCSN-F-DESCRIPTORS-A @ _UCSN-F-DESCRIPTORS-U @
        _UCSN-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-F-VALIDATION-A @ _UCSN-F-VALIDATION-U @
        _UCSN-F-NATIVE-A @ _UCSN-F-NATIVE-U @
        _UCSN-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-F-WORK-A @ _UCSN-F-WORK-U @
        _UCSN-F-DESCRIPTORS-A @ _UCSN-F-DESCRIPTORS-U @
        _UCSN-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-F-WORK-A @ _UCSN-F-WORK-U @
        _UCSN-F-NATIVE-A @ _UCSN-F-NATIVE-U @
        _UCSN-DISJOINT? 0= IF 0 EXIT THEN
    _UCSN-F-DESCRIPTORS-A @ _UCSN-F-DESCRIPTORS-U @
        _UCSN-F-NATIVE-A @ _UCSN-F-NATIVE-U @ _UCSN-DISJOINT? ;

: _UCSN-F-CLEAR-SCRATCH  ( -- )
    _UCSN-F-RANGES-VALID @ IF
        _UCSN-F-DIRTY-VALIDATION-U @ ?DUP IF
            _UCSN-F-VALIDATION-A @ SWAP 0 FILL
        THEN
        _UCSN-F-DIRTY-WORK-U @ ?DUP IF
            _UCSN-F-WORK-A @ SWAP 0 FILL
        THEN
    THEN
    _UCSN-F-SUMMARY USCOL-SUMMARY-SIZE 0 FILL ;

: _UCSN-F-GEOMETRY?  ( -- flag )
    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-ROW@ DUP 0< IF
        DROP 0 EXIT
    THEN
    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-HEIGHT@ DUP 0> 0= IF
        2DROP 0 EXIT
    THEN
    _UCSN-IADD-NONNEG? 0= IF DROP 0 EXIT THEN
        _UCSN-F-ROOT-BOTTOM !

    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-COLUMN@ DUP 0< IF
        DROP 0 EXIT
    THEN
    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-WIDTH@ DUP 0> 0= IF
        2DROP 0 EXIT
    THEN
    _UCSN-IADD-NONNEG? 0= IF DROP 0 EXIT THEN
        _UCSN-F-ROOT-RIGHT !

    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-CLIP-ROW@ DUP 0< IF
        DROP 0 EXIT
    THEN
    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-CLIP-HEIGHT@ DUP 0> 0= IF
        2DROP 0 EXIT
    THEN
    _UCSN-IADD-NONNEG? 0= IF DROP 0 EXIT THEN
        _UCSN-F-CLIP-BOTTOM !

    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-CLIP-COLUMN@ DUP 0< IF
        DROP 0 EXIT
    THEN
    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-CLIP-WIDTH@ DUP 0> 0= IF
        2DROP 0 EXIT
    THEN
    _UCSN-IADD-NONNEG? 0= IF DROP 0 EXIT THEN
        _UCSN-F-CLIP-RIGHT !

    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-CLIP-ROW@
        _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-ROW@ < IF 0 EXIT THEN
    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-CLIP-COLUMN@
        _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-COLUMN@ < IF 0 EXIT THEN
    _UCSN-F-CLIP-BOTTOM @ _UCSN-F-ROOT-BOTTOM @ > IF 0 EXIT THEN
    _UCSN-F-CLIP-RIGHT @ _UCSN-F-ROOT-RIGHT @ > IF 0 EXIT THEN
    _UCSN-F-ENTRY @ USCOL-ROOT-HEIGHT@
        _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-HEIGHT@ =
    _UCSN-F-ENTRY @ USCOL-ROOT-WIDTH@
        _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-WIDTH@ = AND ;

: _UCSN-F-ORDER?  ( -- flag )
    _UCSN-F-HAVE-PRIOR @ IF
        _UCSN-F-INDEX @ _UCSN-F-PRIOR-INDEX @ U< IF 0 EXIT THEN
        _UCSN-F-INDEX @ _UCSN-F-PRIOR-INDEX @ = IF
            _UCSN-F-GENERATION @ _UCSN-F-PRIOR-GENERATION @ <> IF
                0 EXIT
            THEN
            _UCSN-F-PRIOR-ROOT @ _UCSN-F-ROOT-KEY @ U< 0= IF
                0 EXIT
            THEN
        THEN
    THEN
    _UCSN-F-INDEX @ _UCSN-F-PRIOR-INDEX !
    _UCSN-F-GENERATION @ _UCSN-F-PRIOR-GENERATION !
    _UCSN-F-ROOT-KEY @ _UCSN-F-PRIOR-ROOT !
    -1 _UCSN-F-HAVE-PRIOR !
    -1 ;

: _UCSN-F-VALIDATION-SPAN  ( -- work-a work-u )
    _UCSN-F-VALIDATION-NEED @ ?DUP IF
        _UCSN-F-VALIDATION-A @ SWAP
    ELSE
        0 0
    THEN ;

: _UCSN-F-ONE?  ( -- flag )
    _UCSN-F-I @ _UCSN-F-DESCRIPTOR-AT DUP _UCSN-F-DESCRIPTOR !
    UCSN-DESCRIPTOR-SOURCE@ UCSN-SOURCE-UIDL <> IF
        _UCSN-F-SET-INVALID 0 EXIT
    THEN
    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-SOURCE-INDEX@
        DUP _UCSN-F-INDEX ! 0< IF _UCSN-F-SET-INVALID 0 EXIT THEN
    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-SOURCE-GENERATION@
        DUP _UCSN-F-GENERATION ! -1 = IF
        _UCSN-F-SET-INVALID 0 EXIT
    THEN
    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-ROOT-KEY@
        DUP _UCSN-F-ROOT-KEY ! 0= IF _UCSN-F-SET-INVALID 0 EXIT THEN
    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-FAMILY@
        _UCSN-COLLECTION-FAMILY? 0= IF _UCSN-F-SET-INVALID 0 EXIT THEN
    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-Z@ 255 U> IF
        _UCSN-F-SET-INVALID 0 EXIT
    THEN
    _UCSN-F-ORDER? 0= IF _UCSN-F-SET-INVALID 0 EXIT THEN

    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-NATIVE-OFFSET@
        DUP _UCSN-F-NATIVE-O !
    DUP 0< SWAP 7 AND 0<> OR IF _UCSN-F-SET-INVALID 0 EXIT THEN
    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-ENTRY-BYTES@
        DUP _UCSN-F-ENTRY-U !
    DUP 0> 0= SWAP 7 AND 0<> OR IF _UCSN-F-SET-INVALID 0 EXIT THEN
    _UCSN-F-NATIVE-O @ _UCSN-F-NATIVE-U @ U> IF
        _UCSN-F-SET-INVALID 0 EXIT
    THEN
    _UCSN-F-ENTRY-U @
        _UCSN-F-NATIVE-U @ _UCSN-F-NATIVE-O @ - U> IF
        _UCSN-F-SET-INVALID 0 EXIT
    THEN
    _UCSN-F-NATIVE-A @ _UCSN-F-NATIVE-O @ + _UCSN-F-ENTRY !

    _UCSN-F-ENTRY @ _UCSN-F-ENTRY-U @ USCOL-VALIDATION-WORK-BYTES
    DUP USCOL-S-OK <> IF
        >R DROP R> _UCSN-F-MAP-USCOL 0 EXIT
    THEN
    DROP DUP _UCSN-F-VALIDATION-NEED !
    _UCSN-F-VALIDATION-U @ U> IF _UCSN-F-SET-CAPACITY 0 EXIT THEN
    _UCSN-F-VALIDATION-NEED @ _UCSN-F-DIRTY-VALIDATION-U @ U> IF
        _UCSN-F-VALIDATION-NEED @ _UCSN-F-DIRTY-VALIDATION-U !
    THEN
    _UCSN-F-ENTRY @ _UCSN-F-ENTRY-U @
        _UCSN-F-VALIDATION-SPAN _UCSN-F-SUMMARY
        USCOL-ENTRY-VALIDATE
    DUP USCOL-S-OK <> IF _UCSN-F-MAP-USCOL 0 EXIT THEN DROP
    _UCSN-F-SUMMARY USCOL-SUMMARY-SIZE
    _UCSN-F-DESCRIPTOR @ UCSN-DESCRIPTOR-SUMMARY USCOL-SUMMARY-SIZE
        COMPARE IF _UCSN-F-SET-INVALID 0 EXIT THEN
    _UCSN-F-GEOMETRY? 0= IF _UCSN-F-SET-INVALID 0 EXIT THEN
    _UCSN-F-NATIVE-O @ _UCSN-F-I @ _UCSN-F-OFFSET-AT !
    -1 ;

: _UCSN-F-COVERAGE?  ( -- flag )
    _UCSN-F-WORK-A @ _UCSN-F-COUNT @ _UCSN-FS-SORT
    0 _UCSN-F-CURSOR ! 0 _UCSN-F-I !
    BEGIN _UCSN-F-I @ _UCSN-F-COUNT @ U< WHILE
        _UCSN-F-I @ _UCSN-F-OFFSET-AT @
            _UCSN-F-CURSOR @ <> IF 0 EXIT THEN
        _UCSN-F-NATIVE-A @ _UCSN-F-CURSOR @ + USCOL-ENTRY-BYTES@
            DUP 0> 0= IF DROP 0 EXIT THEN
        DUP 7 AND IF DROP 0 EXIT THEN
        _UCSN-F-CURSOR @ _UCSN-F-NATIVE-U @ U> IF DROP 0 EXIT THEN
        DUP _UCSN-F-NATIVE-U @ _UCSN-F-CURSOR @ - U> IF
            DROP 0 EXIT
        THEN
        _UCSN-F-CURSOR +!
        1 _UCSN-F-I +!
    REPEAT
    _UCSN-F-CURSOR @ _UCSN-F-NATIVE-U @ = ;

: _UCSN-F-BODY  ( -- status )
    UCSN-S-OK _UCSN-F-STATUS !
    0 _UCSN-F-RANGES-VALID !
    0 _UCSN-F-DIRTY-VALIDATION-U ! 0 _UCSN-F-DIRTY-WORK-U !
    _UCSN-F-SUMMARY USCOL-SUMMARY-SIZE 0 FILL
    _UCSN-F-RANGES? 0= IF UCSN-S-INVALID EXIT THEN
    -1 _UCSN-F-RANGES-VALID !
    _UCSN-F-DESCRIPTORS-U @ UCSN-DESCRIPTOR-SIZE /
        DUP _UCSN-F-COUNT !
    DUP 0= IF DROP UCSN-S-OK EXIT THEN
    UCSN-FROZEN-WORK-BYTES DUP 0= IF
        DROP UCSN-S-INVALID EXIT
    THEN
    DUP _UCSN-F-WORK-NEED !
    _UCSN-F-WORK-U @ U> IF UCSN-S-CAPACITY EXIT THEN
    _UCSN-F-WORK-NEED @ _UCSN-F-DIRTY-WORK-U !
    0 _UCSN-F-HAVE-PRIOR ! 0 _UCSN-F-I !
    BEGIN _UCSN-F-I @ _UCSN-F-COUNT @ U< WHILE
        _UCSN-F-ONE? 0= IF _UCSN-F-STATUS @ EXIT THEN
        1 _UCSN-F-I +!
    REPEAT
    _UCSN-F-COVERAGE? 0= IF UCSN-S-INVALID EXIT THEN
    UCSN-S-OK ;

: _UCSN-F-SCRUB  ( -- )
    0 _UCSN-F-VALIDATION-A ! 0 _UCSN-F-VALIDATION-U !
    0 _UCSN-F-WORK-A ! 0 _UCSN-F-WORK-U !
    0 _UCSN-F-DESCRIPTORS-A ! 0 _UCSN-F-DESCRIPTORS-U !
    0 _UCSN-F-NATIVE-A ! 0 _UCSN-F-NATIVE-U !
    0 _UCSN-F-RANGES-VALID ! 0 _UCSN-F-STATUS !
    0 _UCSN-F-COUNT ! 0 _UCSN-F-WORK-NEED !
    0 _UCSN-F-DIRTY-VALIDATION-U ! 0 _UCSN-F-DIRTY-WORK-U !
    0 _UCSN-F-I ! 0 _UCSN-F-DESCRIPTOR ! 0 _UCSN-F-ENTRY !
    0 _UCSN-F-ENTRY-U ! 0 _UCSN-F-NATIVE-O !
    0 _UCSN-F-VALIDATION-NEED ! 0 _UCSN-F-INDEX !
    0 _UCSN-F-GENERATION ! 0 _UCSN-F-ROOT-KEY !
    0 _UCSN-F-PRIOR-INDEX ! 0 _UCSN-F-PRIOR-GENERATION !
    0 _UCSN-F-PRIOR-ROOT ! 0 _UCSN-F-HAVE-PRIOR !
    0 _UCSN-F-ROOT-BOTTOM ! 0 _UCSN-F-ROOT-RIGHT !
    0 _UCSN-F-CLIP-BOTTOM ! 0 _UCSN-F-CLIP-RIGHT !
    0 _UCSN-F-CURSOR !
    0 _UCSN-FS-BASE ! 0 _UCSN-FS-COUNT ! 0 _UCSN-FS-ROOT !
    0 _UCSN-FS-CHILD ! 0 _UCSN-FS-LARGEST !
    0 _UCSN-FS-START ! 0 _UCSN-FS-END ! 0 _UCSN-FS-TEMP !
    _UCSN-F-SUMMARY USCOL-SUMMARY-SIZE 0 FILL ;

: UCSN-FROZEN-VALIDATE
    ( validation-a validation-u work-a work-u descriptors-a descriptors-u native-a native-u -- status )
    _UCSN-F-NATIVE-U ! _UCSN-F-NATIVE-A !
    _UCSN-F-DESCRIPTORS-U ! _UCSN-F-DESCRIPTORS-A !
    _UCSN-F-WORK-U ! _UCSN-F-WORK-A !
    _UCSN-F-VALIDATION-U ! _UCSN-F-VALIDATION-A !
    0 _UCSN-F-RANGES-VALID !
    ['] _UCSN-F-BODY CATCH ?DUP IF
        DROP UCSN-S-INVALID
    THEN
    >R _UCSN-F-CLEAR-SCRATCH _UCSN-F-SCRUB R> ;

CREATE _UCSN-OWNED-END
_UCSN-OWNED-END _UCSN-OWNED-LIMIT !
