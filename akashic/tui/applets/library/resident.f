\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  library/resident.f - Library's resident: its store and its owner
\ =====================================================================
\  While Desk runs, Library's resident holds Library's store and
\  publishes its documents' owner, org.akashic.library, whether or not
\  Library's lens is open, so a locator naming that owner can be read,
\  and a collection the Practice binds described, while the lens is
\  closed.  Desk opens it when the Practice's manifest names Library
\  (runtime/resident.f), after its own services and before any lens.
\
\  OPEN allocates an owner runtime (owner-runtime.f) and opens it over
\  the home of Library's stores; a home without a store yet stays so
\  until the lens makes one on first use.  When the store's graph opens,
\  it publishes the owner from its instance (owner-publish.f).  TICK takes
\  the store's upkeep as the owner runtime paces it
\  (LIBRARY-RUNTIME-UPKEEP), as the lens does when it holds the store
\  itself.  CLOSE withdraws the owner, closes the store and gives the
\  runtime back.
\
\  It lends its runtime to Library's own lens as LIBRARY-RUNTIME-SERVICE$,
\  which the lens works through instead of opening the store again, so
\  the store's files have one owner at a time.
\
\  It answers Library's operations itself (RES-F-ANSWERS), so an Agent's
\  run reads and writes Library with the lens closed: Desk registers its
\  instance, and a request that reaches it runs Library's handler over
\  the resident's runtime and a capability work of its own, which OPEN
\  allocates (capabilities.f, LIBRARY-RESIDENT-CONTEXT).  Desk opens at
\  most one Library resident, the store's one holder.  A change feed's
\  request it holds waits in that work: TICK looks at those requests
\  before the store's upkeep, and CLOSE completes them as cancelled
\  first, through the words capabilities.f, which loads after it, sets
\  (LIBRARY-RESIDENT-FEEDS!).
\ =====================================================================

PROVIDED akashic-tui-library-resident

REQUIRE ../../../runtime/resident.f
REQUIRE ../../../utils/fs/places.f
REQUIRE owner-runtime.f
REQUIRE owner-publish.f
REQUIRE capability-work.f

\ The resident's state.
 0 CONSTANT _LBR-ACTIVATION
 8 CONSTANT _LBR-RUNTIME        \ the owner runtime, or 0
16 CONSTANT _LBR-ROOT           \ the published owner's root, or 0
24 CONSTANT _LBR-OWNERS         \ the directory it is published in
32 CONSTANT _LBR-WORK           \ the capability work it answers with
40 CONSTANT _LBR-SIZE

: _LBR.ACTIVATION  ( state -- a ) _LBR-ACTIVATION + ;
: _LBR.RUNTIME     ( state -- a ) _LBR-RUNTIME + ;
: _LBR.ROOT        ( state -- a ) _LBR-ROOT + ;
: _LBR.OWNERS      ( state -- a ) _LBR-OWNERS + ;
: _LBR.WORK        ( state -- a ) _LBR-WORK + ;

\ The open resident's state, or 0.
VARIABLE _LBR-LIVE
0 _LBR-LIVE !

\ What looks at the change feeds' requests the resident holds each tick,
\ and what completes them as it closes, or 0 until they are set.
VARIABLE _LBR-FEEDS-TICK-XT   ( holds: xt( runtime work -- ) )
VARIABLE _LBR-FEEDS-CLOSE-XT  ( holds: xt( work -- ) )
0 _LBR-FEEDS-TICK-XT !  0 _LBR-FEEDS-CLOSE-XT !

\ LIBRARY-RESIDENT-FEEDS! ( tick-xt close-xt -- )
: LIBRARY-RESIDENT-FEEDS!  ( tick-xt close-xt -- )
    _LBR-FEEDS-CLOSE-XT ! _LBR-FEEDS-TICK-XT ! ;

\ The resident's instance, through whose endpoint it looks services up.
: _LBR-INSTANCE  ( state -- instance ) _LBR.ACTIVATION @ RACT.INSTANCE @ ;

\ The home of Library's stores, which keeps the store.
: _LBR-HOME  ( state -- place | 0 )
    _LBR.ACTIVATION @ RACT.STORE @ ?DUP IF PLSET-HOME ELSE 0 THEN ;

\ Its capability work, given back.
: _LBR-WORK-GIVE  ( state -- )
    DUP _LBR.WORK @ ?DUP IF
        DUP LIBRARY-CAPABILITY-WORK-FINI DROP
        DUP LIBRARY-CAPABILITY-WORK-SIZE 0 FILL
        LIBRARY-CAPABILITY-WORK-SIZE XMEM-FREE-BLOCK
    THEN
    0 SWAP _LBR.WORK ! ;

\ Its capability work, made; false when memory refused it.
: _LBR-WORK-TAKE  ( state -- ok? )
    LIBRARY-CAPABILITY-WORK-SIZE XMEM-ALLOT? IF 2DROP 0 EXIT THEN
    DUP LIBRARY-CAPABILITY-WORK-INIT IF
        LIBRARY-CAPABILITY-WORK-SIZE XMEM-FREE-BLOCK DROP 0 EXIT
    THEN
    SWAP _LBR.WORK ! -1 ;

\ Opens the store and publishes the owner; a store it cannot open stays
\ as its runtime says, and the lens shows that status.  Memory that
\ refuses its runtime or its capability work refuses the open.
: _LBR-OPEN  ( activation state -- status )
    TUCK _LBR.ACTIVATION !
    DUP _LBR-WORK-TAKE 0= IF DROP -1 EXIT THEN
    LIBRARY-RUNTIME-SIZE XMEM-ALLOT? IF DROP _LBR-WORK-GIVE -1 EXIT THEN
    DUP LIBRARY-RUNTIME-SIZE 0 FILL OVER _LBR.RUNTIME !
    DUP _LBR-HOME OVER _LBR.RUNTIME @ LIBRARY-RUNTIME-OPEN DROP
    DUP _LBR.RUNTIME @ LIBRARY-RUNTIME-OPEN? IF
        DUP _LBR.RUNTIME @ LIBRARY-RUNTIME-SERVICE
        OVER _LBR-INSTANCE LIBRARY-OWNER-PUBLISH
        2 PICK _LBR.OWNERS ! OVER _LBR.ROOT !
    THEN
    _LBR-LIVE ! 0 ;

\ The change feeds' requests the resident holds, looked at first
\ (LIBRARY-FEEDS-TICK), then the store's upkeep, while it is loaded.  A
\ step the store refuses waits for the next look; what refused it shows
\ in the lens's status once the lens next works through the store.
: _LBR-TICK  ( state -- changed? )
    _LBR-FEEDS-TICK-XT @ IF
        DUP _LBR.WORK @ IF
            DUP _LBR.RUNTIME @ OVER _LBR.WORK @ _LBR-FEEDS-TICK-XT @ EXECUTE
        THEN
    THEN
    _LBR.RUNTIME @ ?DUP IF LIBRARY-RUNTIME-UPKEEP DROP THEN 0 ;

: _LBR-CLOSE  ( state -- )
    DUP _LBR-LIVE @ = IF 0 _LBR-LIVE ! THEN
    _LBR-FEEDS-CLOSE-XT @ IF
        DUP _LBR.WORK @ IF DUP _LBR.WORK @ _LBR-FEEDS-CLOSE-XT @ EXECUTE THEN
    THEN
    DUP _LBR-WORK-GIVE
    >R
    R@ _LBR.ROOT @ R@ _LBR.OWNERS @ R@ _LBR-INSTANCE LIBRARY-OWNER-WITHDRAW
    0 R@ _LBR.ROOT ! 0 R@ _LBR.OWNERS !
    R@ _LBR.RUNTIME @ ?DUP IF
        DUP LIBRARY-RUNTIME-CLOSE
        DUP LIBRARY-RUNTIME-SIZE 0 FILL LIBRARY-RUNTIME-SIZE XMEM-FREE-BLOCK
    THEN
    0 R> _LBR.RUNTIME ! ;

\ The runtime, lent to Library's own lens.
: _LBR-RUNTIME@  ( caller state -- runtime | 0 ) NIP _LBR.RUNTIME @ ;

\ LIBRARY-RESIDENT-CONTEXT ( instance -- runtime work | 0 0 )
\   The owner runtime and capability work through which the open
\   resident answers a request, when INSTANCE is its instance.
: LIBRARY-RESIDENT-CONTEXT  ( instance -- runtime work | 0 0 )
    _LBR-LIVE @ ?DUP 0= IF DROP 0 0 EXIT THEN
    TUCK _LBR-INSTANCE <> IF DROP 0 0 EXIT THEN
    DUP _LBR.RUNTIME @ SWAP _LBR.WORK @
    OVER 0= OVER 0= OR IF 2DROP 0 0 THEN ;

CREATE _LBR-EXPORTS RES-EXPORT-SIZE ALLOT
LIBRARY-RUNTIME-SERVICE$ ' _LBR-RUNTIME@ 0 0 _LBR-EXPORTS RES-EXPORT!

CREATE LIBRARY-RESIDENT RES-SIZE ALLOT
_LBR-SIZE ' _LBR-OPEN ' _LBR-TICK ' _LBR-CLOSE LIBRARY-RESIDENT RES-INIT
RES-F-ANSWERS LIBRARY-RESIDENT RES.FLAGS !
_LBR-EXPORTS LIBRARY-RESIDENT RES.EXPORTS-A !
1 LIBRARY-RESIDENT RES.EXPORTS-N !
