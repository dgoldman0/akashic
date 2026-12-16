\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  capability.f - Commands, resources, events, intents, and effects
\ =====================================================================

PROVIDED akashic-interop-capability

REQUIRE schema.f
REQUIRE ../runtime/instance.f
REQUIRE ../runtime/concurrency-class.f
REQUIRE ../text/utf8.f
REQUIRE ../utils/memory-span.f
REQUIRE ../concurrency/guard.f

1 CONSTANT CAP-K-COMMAND
2 CONSTANT CAP-K-RESOURCE
3 CONSTANT CAP-K-EVENT
4 CONSTANT CAP-K-INTENT

1   CONSTANT CAP-E-OBSERVE
2   CONSTANT CAP-E-NAVIGATE
4   CONSTANT CAP-E-MUTATE
8   CONSTANT CAP-E-PERSIST
16  CONSTANT CAP-E-DESTRUCTIVE
32  CONSTANT CAP-E-EXTERNAL

1 CONSTANT CAP-F-IDEMPOTENT
2 CONSTANT CAP-F-REVERSIBLE
4 CONSTANT CAP-F-NEEDS-TARGET
8 CONSTANT CAP-F-CONTEXT-DEFAULT
\ Its result names the exact version of a resource it read and gives
\ that version's text, in the form exact-version.f defines: a read an
\ Agent's run can cite.
16 CONSTANT CAP-F-EXACT-READ
\ Its map input takes, under lineage, the exact versions its content
\ derives from (exact-version.f): an Agent's run fills them from the
\ reads its content cites.
32 CONSTANT CAP-F-LINEAGE

CAP-E-OBSERVE CAP-E-NAVIGATE OR CAP-E-MUTATE OR CAP-E-PERSIST OR
CAP-E-DESTRUCTIVE OR CAP-E-EXTERNAL OR CONSTANT CAP-EFFECTS-MASK
CAP-F-IDEMPOTENT CAP-F-REVERSIBLE OR CAP-F-NEEDS-TARGET OR
CAP-F-CONTEXT-DEFAULT OR CAP-F-EXACT-READ OR CAP-F-LINEAGE OR
CONSTANT CAP-FLAGS-MASK
64 CONSTANT CAP-ID-MAX
\ A result its owner gives no bound of its own, such as a document's text:
\ the run that calls it bounds it by what it may still disclose.
0x7FFFFFFFFFFFFFFF CONSTANT CAP-RESULT-ANY

\ Capability descriptor, 17 cells / 136 bytes.  CONCURRENCY classifies
\ execution placement only; it grants no authority and does not imply that
\ the handler, its dependencies, or its target state are worker-safe.
\ MAX-RESULT is the owner's statement of the largest result the operation
\ answers, in bytes of its compact JSON, as a delegated run measures it:
\ a number, CAP-RESULT-ANY, or 0 where the owner states none.  A
\ Practice's policy grants an operation to a run only when its owner
\ states one, and a row of the policy only narrows it.
  0 CONSTANT _CAP-KIND
  8 CONSTANT _CAP-ID-A
 16 CONSTANT _CAP-ID-U
 24 CONSTANT _CAP-TITLE-A
 32 CONSTANT _CAP-TITLE-U
 40 CONSTANT _CAP-DESC-A
 48 CONSTANT _CAP-DESC-U
 56 CONSTANT _CAP-IN-SCHEMA
 64 CONSTANT _CAP-OUT-SCHEMA
 72 CONSTANT _CAP-EFFECTS
 80 CONSTANT _CAP-FLAGS
 88 CONSTANT _CAP-HANDLER-XT      \ ( request instance -- status )
 96 CONSTANT _CAP-PREVIEW-XT      \ ( request instance -- status )
104 CONSTANT _CAP-UNDO-XT
112 CONSTANT _CAP-MAX-MS
120 CONSTANT _CAP-CONCURRENCY     \ CCLASS-*, default OWNER-COMMIT
128 CONSTANT _CAP-MAX-RESULT
136 CONSTANT CAP-DESC

: CAP.KIND        ( cap -- a ) _CAP-KIND + ;
: CAP.ID-A        ( cap -- a ) _CAP-ID-A + ;
: CAP.ID-U        ( cap -- a ) _CAP-ID-U + ;
: CAP.TITLE-A     ( cap -- a ) _CAP-TITLE-A + ;
: CAP.TITLE-U     ( cap -- a ) _CAP-TITLE-U + ;
: CAP.DESC-A      ( cap -- a ) _CAP-DESC-A + ;
: CAP.DESC-U      ( cap -- a ) _CAP-DESC-U + ;
: CAP.IN-SCHEMA   ( cap -- a ) _CAP-IN-SCHEMA + ;
: CAP.OUT-SCHEMA  ( cap -- a ) _CAP-OUT-SCHEMA + ;
: CAP.EFFECTS     ( cap -- a ) _CAP-EFFECTS + ;
: CAP.FLAGS       ( cap -- a ) _CAP-FLAGS + ;
: CAP.HANDLER-XT  ( cap -- a ) _CAP-HANDLER-XT + ;
: CAP.PREVIEW-XT  ( cap -- a ) _CAP-PREVIEW-XT + ;
: CAP.UNDO-XT     ( cap -- a ) _CAP-UNDO-XT + ;
: CAP.MAX-MS      ( cap -- a ) _CAP-MAX-MS + ;
: CAP.CONCURRENCY ( cap -- a ) _CAP-CONCURRENCY + ;
: CAP.MAX-RESULT  ( cap -- a ) _CAP-MAX-RESULT + ;

: CAP-DESC-INIT  ( cap -- )
    DUP CAP-DESC 0 FILL
    CCLASS-OWNER-COMMIT SWAP CAP.CONCURRENCY ! ;

: CAP-DESC-VALID?  ( cap -- flag )
    DUP 0= IF DROP 0 EXIT THEN >R
    R@ CAP.KIND @ DUP CAP-K-COMMAND <
        SWAP CAP-K-INTENT > OR IF R> DROP 0 EXIT THEN
    R@ CAP.ID-A @ 0= IF R> DROP 0 EXIT THEN
    R@ CAP.ID-U @ DUP 0> SWAP CAP-ID-MAX <= AND 0= IF
        R> DROP 0 EXIT
    THEN
    R@ CAP.ID-A @ R@ CAP.ID-U @ UTF8-VALID? 0= IF
        R> DROP 0 EXIT
    THEN
    R@ CAP.EFFECTS @ DUP 0< IF DROP R> DROP 0 EXIT THEN
    CAP-EFFECTS-MASK INVERT AND IF R> DROP 0 EXIT THEN
    R@ CAP.FLAGS @ DUP 0< IF DROP R> DROP 0 EXIT THEN
    CAP-FLAGS-MASK INVERT AND IF R> DROP 0 EXIT THEN
    R@ CAP.MAX-MS @ 0< IF R> DROP 0 EXIT THEN
    R@ CAP.MAX-RESULT @ 0< IF R> DROP 0 EXIT THEN
    \ Descriptor registration is a trusted dereference boundary.  Validate
    \ every reachable schema node now so empty inputs/results cannot conceal
    \ malformed list-item or optional-field schemas until dispatch or export.
    R@ CAP.IN-SCHEMA @ ?DUP IF
        CS-SCHEMA-VALIDATE IF R> DROP 0 EXIT THEN
    THEN
    R@ CAP.OUT-SCHEMA @ ?DUP IF
        CS-SCHEMA-VALIDATE IF R> DROP 0 EXIT THEN
    THEN
    R> CAP.CONCURRENCY @ DUP CCLASS-UNSPECIFIED =
    SWAP CCLASS-VALID? OR ;

\ A zero field from a legacy/precompiled descriptor also fails safe to
\ owner-side execution.  Export status, authority, effects, and concurrency
\ remain independent contracts.
: CAP-CONCURRENCY-EFFECTIVE  ( cap -- class )
    CAP.CONCURRENCY @ ?DUP 0= IF CCLASS-OWNER-COMMIT THEN ;

: _COMP-CAPS-RANGE-VALID?  ( caps count -- flag )
    DUP 0< IF 2DROP 0 EXIT THEN
    BEGIN DUP WHILE
        OVER CAP-DESC-VALID? 0= IF 2DROP 0 EXIT THEN
        1- SWAP CAP-DESC + SWAP
    REPEAT
    2DROP -1 ;

\ A component's capabilities are its own array, as many as it declares:
\ the array must lie whole in memory, and each entry must be valid.
: COMP-CAPS-VALID?  ( comp-desc -- flag )
    DUP COMP-DESC-VALID? 0= IF DROP 0 EXIT THEN
    DUP COMP.CAPS-N @ DUP 0< IF 2DROP 0 EXIT THEN
    DUP 0= IF 2DROP -1 EXIT THEN
    SWAP COMP.CAPS-A @ SWAP
    OVER 0> 0= IF 2DROP 0 EXIT THEN
    \ Reject pointer arithmetic that wraps before walking the array.
    2DUP CAP-DESC * + 2 PICK > 0= IF 2DROP 0 EXIT THEN
    _COMP-CAPS-RANGE-VALID? ;

: CAP-ID  ( cap -- addr len )
    DUP CAP.ID-A @ SWAP CAP.ID-U @ ;

: COMP-CAP-NTH  ( index comp-desc -- cap | 0 )
    >R DUP 0< OVER R@ COMP.CAPS-N @ >= OR IF DROP R> DROP 0 EXIT THEN
    CAP-DESC * R> COMP.CAPS-A @ + ;

VARIABLE _CCF-A
VARIABLE _CCF-U
VARIABLE _CCF-D

: COMP-CAP-FIND  ( id-a id-u comp-desc -- cap | 0 )
    _CCF-D ! _CCF-U ! _CCF-A !
    _CCF-D @ COMP.CAPS-N @ 0 ?DO
        I _CCF-D @ COMP-CAP-NTH DUP CAP-ID
        _CCF-A @ _CCF-U @ STR-STR= IF UNLOOP EXIT THEN
        DROP
    LOOP
    0 ;

\ Capability descriptors borrow identifier, presentation-text, and schema
\ storage.  These predicates let an owner prove that the complete borrowed
\ read graph is disjoint from storage another subsystem may mutate or wipe.
\ Invalid query geometry or invalid metadata reports overlap conservatively.
VARIABLE _CAPGO-A
VARIABLE _CAPGO-U
VARIABLE _CAPGO-CAP
VARIABLE _CAPGO-DESC

: _CAPGO-SPAN?  ( address bytes -- flag )
    _CAPGO-A @ _CAPGO-U @ 2SWAP MSPAN-OVERLAP? ;

: _CAPGO-TEXT-SPAN?  ( address bytes -- flag )
    DUP 0< IF 2DROP -1 EXIT THEN
    DUP 0= IF 2DROP 0 EXIT THEN
    OVER 0= IF 2DROP -1 EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP -1 EXIT THEN
    _CAPGO-SPAN? ;

: _CAPGO-QUERY?  ( -- flag )
    _CAPGO-U @ 0< IF 0 EXIT THEN
    _CAPGO-U @ IF _CAPGO-A @ 0= IF 0 EXIT THEN THEN
    _CAPGO-A @ _CAPGO-U @ MSPAN-NONWRAPPING? ;

: _CAPGO-CAP?  ( cap -- flag )
    DUP CAP-DESC-VALID? 0= IF DROP -1 EXIT THEN
    DUP _CAPGO-CAP ! CAP-DESC _CAPGO-SPAN? IF -1 EXIT THEN
    _CAPGO-CAP @ DUP CAP.ID-A @ SWAP CAP.ID-U @
        _CAPGO-TEXT-SPAN? IF -1 EXIT THEN
    _CAPGO-CAP @ DUP CAP.TITLE-A @ SWAP CAP.TITLE-U @
        _CAPGO-TEXT-SPAN? IF -1 EXIT THEN
    _CAPGO-CAP @ DUP CAP.DESC-A @ SWAP CAP.DESC-U @
        _CAPGO-TEXT-SPAN? IF -1 EXIT THEN
    _CAPGO-CAP @ CAP.IN-SCHEMA @ ?DUP IF
        _CAPGO-A @ _CAPGO-U @ ROT
            CS-SCHEMA-GRAPH-SPAN-OVERLAP? IF -1 EXIT THEN
    THEN
    _CAPGO-CAP @ CAP.OUT-SCHEMA @ ?DUP IF
        _CAPGO-A @ _CAPGO-U @ ROT
            CS-SCHEMA-GRAPH-SPAN-OVERLAP? IF -1 EXIT THEN
    THEN
    0 ;

: _CAP-GRAPH-SPAN-OVERLAP?  ( address bytes cap -- flag )
    _CAPGO-CAP ! _CAPGO-U ! _CAPGO-A !
    _CAPGO-QUERY? 0= IF -1 EXIT THEN
    _CAPGO-CAP @ _CAPGO-CAP? ;

: _COMP-CAPS-GRAPH-SPAN-OVERLAP?
  ( address bytes comp-desc -- flag )
    _CAPGO-DESC ! _CAPGO-U ! _CAPGO-A !
    _CAPGO-QUERY? 0= IF -1 EXIT THEN
    _CAPGO-DESC @ COMP-CAPS-VALID? 0= IF -1 EXIT THEN
    _CAPGO-DESC @ COMP-DESC _CAPGO-SPAN? IF -1 EXIT THEN
    _CAPGO-DESC @ DUP COMP.ID-A @ SWAP COMP.ID-U @
        _CAPGO-TEXT-SPAN? IF -1 EXIT THEN
    _CAPGO-DESC @ DUP COMP.VERSION-A @ SWAP COMP.VERSION-U @
        _CAPGO-TEXT-SPAN? IF -1 EXIT THEN
    _CAPGO-DESC @ COMP.CAPS-N @ DUP IF
        CAP-DESC * _CAPGO-DESC @ COMP.CAPS-A @ SWAP
        _CAPGO-SPAN? IF -1 EXIT THEN
    ELSE
        DROP
    THEN
    _CAPGO-DESC @ COMP.CAPS-N @ 0 ?DO
        I _CAPGO-DESC @ COMP-CAP-NTH _CAPGO-CAP? IF
            -1 UNLOOP EXIT
        THEN
    LOOP
    0 ;

GUARD _capgo-guard

' _CAP-GRAPH-SPAN-OVERLAP? CONSTANT _cap-graph-overlap-xt
' _COMP-CAPS-GRAPH-SPAN-OVERLAP? CONSTANT _comp-caps-graph-overlap-xt

: CAP-GRAPH-SPAN-OVERLAP?  ( address bytes cap -- flag )
    _cap-graph-overlap-xt _capgo-guard WITH-GUARD ;

: COMP-CAPS-GRAPH-SPAN-OVERLAP?
  ( address bytes comp-desc -- flag )
    _comp-caps-graph-overlap-xt _capgo-guard WITH-GUARD ;
