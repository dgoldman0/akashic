\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  practice-realize.f - Owners realize the resources a Practice binds
\ =====================================================================
\  A Practice's binding of a resource names an owner and the component
\  whose code runs it (runtime/practice-binding.f).  When the Practice
\  is enrolled, and when an update adds the binding, enrollment
\  (runtime/practice-enroll.f) asks that component's realize word to
\  make or find the resource in the owner's own store and to answer the
\  resource's qualified locator, which the binding record keeps.  A
\  realize word is owner code in the owner's package
\  (<package>/realize.f), which registers itself here when it loads, so
\  enrollment names no owner.  The image tool puts the realize modules
\  of an image's packages into the image's enrollment boot
\  (toolchain/image/enroll.py).
\
\  A realize word takes a request, ( request -- status ): the Practice's
\  identity; the place set of the component's stores, whose home keeps
\  the owner's store, as an activation's PACT-STORE-PLACES gives it; the
\  binding's name, label and owner, and the roles the Practice gives it;
\  and its seed: the place and the path it imports from, or none, and the
\  URL it names, or none.  The word
\  makes or finds the resource under the owner's own identity rule, adds
\  what the seed gives when it makes the resource, and fills the
\  request's locator; or it answers
\  PREALIZE-S-REFUSED with what it says in the request's refusal.  It
\  writes only the owner's own store, so each owner's format keeps its
\  one writer.  docs/runtime/practice-realize.md is the contract.
\
\  The registry borrows each component's id for good, so an owner passes
\  a string its own definition holds.  A later registration of a
\  component is found before an earlier one.
\
\  Public API:
\    PREALIZE-REGISTER  ( component-a component-u xt -- )
\    PREALIZE-FIND      ( component-a component-u -- xt | 0 )
\    PRQ-INIT           ( request -- )
\    PRQ-ROLE?          ( role-a role-u request -- flag )
\    PRQ.* PRQ-*$ PRQ-WHY!   the request's fields
\ =====================================================================

PROVIDED akashic-runtime-prealize

REQUIRE identity.f
REQUIRE practice-binding.f
REQUIRE ../interop/qualified-locator.f
REQUIRE ../utils/fs/places.f
REQUIRE ../utils/record-table.f
REQUIRE ../utils/string.f

0 CONSTANT PREALIZE-S-OK
1 CONSTANT PREALIZE-S-REFUSED    \ the request's refusal says why
2 CONSTANT PREALIZE-S-IO         \ the owner's store could not be written
3 CONSTANT PREALIZE-S-NOMEM

\ =====================================================================
\  The registry
\ =====================================================================

\ A registration: the realize word, and the component's id it borrows.
 0 CONSTANT _PRZ-XT  ( holds: xt( request -- status ) )
 8 CONSTANT _PRZ-ID-A
16 CONSTANT _PRZ-ID-U
24 CONSTANT _PRZ-SIZE

CREATE _PRZ-TABLE RTAB-SIZE ALLOT  _PRZ-TABLE RTAB-SIZE 0 FILL

\ PREALIZE-REGISTER ( component-a component-u xt -- )
\   Registers XT, ( request -- status ), as the realize word of the
\   component COMPONENT names, a string the caller's definition holds.
\   An owner's realize module registers its word when it loads.
: PREALIZE-REGISTER  ( component-a component-u xt -- )
    _PRZ-TABLE _PRZ-SIZE RTAB-RESERVE ABORT" PREALIZE: no memory to register"
    _PRZ-TABLE RTAB-COUNT@ _PRZ-TABLE _PRZ-SIZE RTAB-INSERT >R
    R@ _PRZ-XT + ! R@ _PRZ-ID-U + ! R> _PRZ-ID-A + ! ;

\ PREALIZE-FIND ( component-a component-u -- xt | 0 )
\   The realize word the component COMPONENT names registered last, or 0.
: PREALIZE-FIND  ( component-a component-u -- xt | 0 )
    _PRZ-TABLE RTAB-COUNT@
    BEGIN DUP 0> WHILE
        1-
        DUP _PRZ-TABLE _PRZ-SIZE RTAB-NTH >R
        2 PICK 2 PICK R@ _PRZ-ID-A + @ R@ _PRZ-ID-U + @ STR-STR= IF
            DROP 2DROP R> _PRZ-XT + @ EXIT
        THEN
        R> DROP
    REPEAT
    DROP 2DROP 0 ;

\ =====================================================================
\  The request
\ =====================================================================
\  What enrollment gives a realize word.  Strings are enrollment's, lent
\  for the call; the owner copies what it keeps.

  0 CONSTANT _PRQ-ID           \ the Practice's identity, RID-SIZE bytes
  8 CONSTANT _PRQ-STORE        \ the place set of the component's stores
 16 CONSTANT _PRQ-NAME         \ the binding's name: address, length
 32 CONSTANT _PRQ-LABEL        \ the label a person reads
 48 CONSTANT _PRQ-OWNER        \ the owner the binding names
 64 CONSTANT _PRQ-IMPORT       \ the place the seed imports from, or 0
 72 CONSTANT _PRQ-PATH         \ the path in that place
 88 CONSTANT _PRQ-URL          \ the URL the seed names, or none
104 CONSTANT _PRQ-WHY          \ what a refusal says, which the owner sets
120 CONSTANT _PRQ-RECORD       \ the binding record enrollment checks, or 0
128 CONSTANT _PRQ-INDEX        \ the binding's index among its resources
136 CONSTANT _PRQ-LOCATOR      \ QLOC-SIZE bytes, which the owner fills
_PRQ-LOCATOR QLOC-SIZE + CONSTANT PRQ-SIZE

: PRQ.ID       ( request -- a ) _PRQ-ID + ;
: PRQ.STORE    ( request -- a ) _PRQ-STORE + ;
: PRQ.IMPORT   ( request -- a ) _PRQ-IMPORT + ;
: PRQ.LOCATOR  ( request -- locator ) _PRQ-LOCATOR + ;
: PRQ.RECORD   ( request -- a ) _PRQ-RECORD + ;
: PRQ.INDEX    ( request -- a ) _PRQ-INDEX + ;
: PRQ-NAME$    ( request -- a u ) _PRQ-NAME + 2@ ;
: PRQ-LABEL$   ( request -- a u ) _PRQ-LABEL + 2@ ;
: PRQ-OWNER$   ( request -- a u ) _PRQ-OWNER + 2@ ;
: PRQ-PATH$    ( request -- a u ) _PRQ-PATH + 2@ ;
: PRQ-URL$     ( request -- a u ) _PRQ-URL + 2@ ;
: PRQ-WHY$     ( request -- a u ) _PRQ-WHY + 2@ ;
: PRQ-NAME!    ( a u request -- ) _PRQ-NAME + 2! ;
: PRQ-LABEL!   ( a u request -- ) _PRQ-LABEL + 2! ;
: PRQ-OWNER!   ( a u request -- ) _PRQ-OWNER + 2! ;
: PRQ-PATH!    ( a u request -- ) _PRQ-PATH + 2! ;
: PRQ-URL!     ( a u request -- ) _PRQ-URL + 2! ;
\ What the owner's refusal says, a string that outlives the call.
: PRQ-WHY!     ( a u request -- ) _PRQ-WHY + 2! ;

\ PRQ-INIT ( request -- )
\   An empty request, its locator empty too.
: PRQ-INIT  ( request -- )
    DUP PRQ-SIZE 0 FILL PRQ.LOCATOR QLOC-INIT ;

VARIABLE _PRR-REQ

\ PRQ-ROLE? ( role-a role-u request -- flag )
\   Whether the Practice gives the request's binding the role ROLE: a
\   role of the binding record that names the binding.  A request with no
\   record takes no role.
: PRQ-ROLE?  ( role-a role-u request -- flag )
    _PRR-REQ !
    _PRR-REQ @ PRQ.RECORD @ 0= IF 2DROP 0 EXIT THEN
    0 BEGIN
        >R 2DUP R> _PRR-REQ @ PRQ.RECORD @ PBND-ROLE-NEXT    ( ra ru table index at' )
        DUP 0< IF DROP 2DROP 2DROP 0 EXIT THEN
        >R SWAP PBND-RESOURCES = SWAP _PRR-REQ @ PRQ.INDEX @ = AND IF
            R> DROP 2DROP -1 EXIT
        THEN
        R>
    AGAIN ;

\ PRQ-HOME ( request -- place | 0 )
\   The home of the component's stores, where the owner keeps its store.
: PRQ-HOME  ( request -- place | 0 )
    PRQ.STORE @ ?DUP IF PLSET-HOME ELSE 0 THEN ;
