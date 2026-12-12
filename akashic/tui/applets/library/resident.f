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
\ =====================================================================

PROVIDED akashic-tui-library-resident

REQUIRE ../../../runtime/resident.f
REQUIRE ../../../utils/fs/places.f
REQUIRE owner-runtime.f
REQUIRE owner-publish.f

\ The resident's state.
 0 CONSTANT _LBR-ACTIVATION
 8 CONSTANT _LBR-RUNTIME        \ the owner runtime, or 0
16 CONSTANT _LBR-ROOT           \ the published owner's root, or 0
24 CONSTANT _LBR-OWNERS         \ the directory it is published in
32 CONSTANT _LBR-SIZE

: _LBR.ACTIVATION  ( state -- a ) _LBR-ACTIVATION + ;
: _LBR.RUNTIME     ( state -- a ) _LBR-RUNTIME + ;
: _LBR.ROOT        ( state -- a ) _LBR-ROOT + ;
: _LBR.OWNERS      ( state -- a ) _LBR-OWNERS + ;

\ The resident's instance, through whose endpoint it looks services up.
: _LBR-INSTANCE  ( state -- instance ) _LBR.ACTIVATION @ RACT.INSTANCE @ ;

\ The home of Library's stores, which keeps the store.
: _LBR-HOME  ( state -- place | 0 )
    _LBR.ACTIVATION @ RACT.STORE @ ?DUP IF PLSET-HOME ELSE 0 THEN ;

\ Opens the store and publishes the owner; a store it cannot open stays
\ as its runtime says, and the lens shows that status.
: _LBR-OPEN  ( activation state -- status )
    TUCK _LBR.ACTIVATION !
    LIBRARY-RUNTIME-SIZE XMEM-ALLOT? IF 2DROP -1 EXIT THEN
    DUP LIBRARY-RUNTIME-SIZE 0 FILL OVER _LBR.RUNTIME !
    DUP _LBR-HOME OVER _LBR.RUNTIME @ LIBRARY-RUNTIME-OPEN DROP
    DUP _LBR.RUNTIME @ LIBRARY-RUNTIME-OPEN? IF
        DUP _LBR.RUNTIME @ LIBRARY-RUNTIME-SERVICE
        OVER _LBR-INSTANCE LIBRARY-OWNER-PUBLISH
        2 PICK _LBR.OWNERS ! OVER _LBR.ROOT !
    THEN
    DROP 0 ;

\ The store's upkeep, while it is loaded.  A step the store refuses
\ waits for the next look; what refused it shows in the lens's status
\ once the lens next works through the store.
: _LBR-TICK  ( state -- changed? )
    _LBR.RUNTIME @ ?DUP IF LIBRARY-RUNTIME-UPKEEP DROP THEN 0 ;

: _LBR-CLOSE  ( state -- )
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

CREATE _LBR-EXPORTS RES-EXPORT-SIZE ALLOT
LIBRARY-RUNTIME-SERVICE$ ' _LBR-RUNTIME@ 0 0 _LBR-EXPORTS RES-EXPORT!

CREATE LIBRARY-RESIDENT RES-SIZE ALLOT
_LBR-SIZE ' _LBR-OPEN ' _LBR-TICK ' _LBR-CLOSE LIBRARY-RESIDENT RES-INIT
_LBR-EXPORTS LIBRARY-RESIDENT RES.EXPORTS-A !
1 LIBRARY-RESIDENT RES.EXPORTS-N !
