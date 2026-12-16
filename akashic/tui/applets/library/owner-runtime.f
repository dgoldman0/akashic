\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  owner-runtime.f - Library's store, opened in a home's folder
\ =====================================================================
\  The persistence graph one owner of Library's store works through: the
\  page caches and their memory, the repository's two guards, the
\  repository and its work, the service and its work, and the
\  repository's record, stage, compaction and audit buffers, in one block
\  the caller allocates, LIBRARY-RUNTIME-SIZE bytes of zeros.  It also
\  holds the volume path of the folder of the home it opened, which holds
\  the repository's own folder, whether the store is loaded, and when its
\  holder next looks for upkeep.
\
\  Three owners open one: Library's lens when no resident holds the
\  store, Library's resident (resident.f), which lends its runtime to the
\  lens, and Library's realize word (realize.f), when a Practice that
\  binds a collection is enrolled.  None of them names a file of the
\  store: the repository lays out its own (repository.f).
\
\  The two audit maps are cold-open working memory, not limits of the
\  stored format.
\
\  Public API:
\    LIBRARY-RUNTIME-SIZE             ( -- u )
\    LIBRARY-RUNTIME-OPEN             ( home runtime -- status )
\    LIBRARY-RUNTIME-LOAD             ( runtime -- status )
\    LIBRARY-RUNTIME-MAKE             ( runtime -- status )
\    LIBRARY-RUNTIME-ENSURE           ( runtime -- status )
\    LIBRARY-RUNTIME-CLOSE            ( runtime -- )
\    LIBRARY-RUNTIME-OPEN?            ( runtime -- flag )
\    LIBRARY-RUNTIME-READY?           ( runtime -- flag )
\    LIBRARY-RUNTIME-STATUS@          ( runtime -- status )
\    LIBRARY-RUNTIME-VFS              ( runtime -- vfs )
\    LIBRARY-RUNTIME-FOLDER$          ( runtime -- a u )
\    LIBRARY-RUNTIME-SERVICE          ( runtime -- service )
\    LIBRARY-RUNTIME-SERVICE-WORK     ( runtime -- work )
\    LIBRARY-RUNTIME-REPOSITORY       ( runtime -- repository )
\    LIBRARY-RUNTIME-REPOSITORY-WORK  ( runtime -- work )
\    LIBRARY-RUNTIME-UPKEEP           ( runtime -- status )
\    LIBRARY-UPKEEP-LOOK-MS           ( -- ms )
\    LIBRARY-BOOTSTRAP-ID!            ( destination -- )
\    LIBRARY-RUNTIME-SERVICE$         ( -- a u )
\ =====================================================================

PROVIDED akashic-tui-library-runtime

REQUIRE service.f
REQUIRE pack-size-setting.f
REQUIRE ../../../persistence/compaction.f
REQUIRE ../../../math/sha3.f
REQUIRE ../../../utils/fs/place-folder.f

8       CONSTANT _LOR-CACHE-SLOTS
65536   CONSTANT _LOR-COMPACTION-BUFFER-SIZE
1048576 CONSTANT _LOR-AUDIT-MAP-CAPACITY

PERSIST-PAGE-CACHE-FRAME-SIZE _LOR-CACHE-SLOTS *
    CONSTANT _LOR-CACHE-MEMORY-SIZE

  0 CONSTANT _LOR-CACHE-0
_LOR-CACHE-0 PERSIST-PAGE-CACHE-SIZE + CONSTANT _LOR-CACHE-1
_LOR-CACHE-1 PERSIST-PAGE-CACHE-SIZE + CONSTANT _LOR-BUILDER-CACHE-0
_LOR-BUILDER-CACHE-0 PERSIST-PAGE-CACHE-SIZE +
    CONSTANT _LOR-BUILDER-CACHE-1
_LOR-BUILDER-CACHE-1 PERSIST-PAGE-CACHE-SIZE +
    CONSTANT _LOR-CACHE-MEMORY-0
_LOR-CACHE-MEMORY-0 _LOR-CACHE-MEMORY-SIZE + CONSTANT _LOR-CACHE-MEMORY-1
_LOR-CACHE-MEMORY-1 _LOR-CACHE-MEMORY-SIZE +
    CONSTANT _LOR-BUILDER-CACHE-MEMORY-0
_LOR-BUILDER-CACHE-MEMORY-0 _LOR-CACHE-MEMORY-SIZE +
    CONSTANT _LOR-BUILDER-CACHE-MEMORY-1
_LOR-BUILDER-CACHE-MEMORY-1 _LOR-CACHE-MEMORY-SIZE + CONSTANT _LOR-GUARD
_LOR-GUARD GUARD-SPIN-SIZE + CONSTANT _LOR-BUILDER-GUARD
_LOR-BUILDER-GUARD GUARD-SPIN-SIZE + CONSTANT _LOR-REPOSITORY
_LOR-REPOSITORY LIBRARY-REPOSITORY-SIZE + CONSTANT _LOR-REPOSITORY-WORK
_LOR-REPOSITORY-WORK LIBRARY-REPOSITORY-WORK-SIZE + CONSTANT _LOR-SERVICE
_LOR-SERVICE LIBRARY-SERVICE-SIZE + CONSTANT _LOR-SERVICE-WORK
_LOR-SERVICE-WORK LIBRARY-SERVICE-WORK-SIZE + CONSTANT _LOR-RECORD
_LOR-RECORD LIBRARY-REPOSITORY-RECORD-BUFFER-MIN + CONSTANT _LOR-STAGE
_LOR-STAGE LIBRARY-REPOSITORY-STAGE-BUFFER-MIN + CONSTANT _LOR-BUILDER-RECORD
_LOR-BUILDER-RECORD LIBRARY-REPOSITORY-RECORD-BUFFER-MIN +
    CONSTANT _LOR-COMPACTION-BUFFER
_LOR-COMPACTION-BUFFER _LOR-COMPACTION-BUFFER-SIZE + CONSTANT _LOR-AUDIT-MAP
_LOR-AUDIT-MAP _LOR-AUDIT-MAP-CAPACITY + CONSTANT _LOR-BUILDER-AUDIT-MAP
_LOR-BUILDER-AUDIT-MAP _LOR-AUDIT-MAP-CAPACITY + CONSTANT _LOR-VFS
_LOR-VFS 8 + CONSTANT _LOR-FOLDER-U
_LOR-FOLDER-U 8 + CONSTANT _LOR-FOLDER
_LOR-FOLDER PERSIST-PATH-MAX 8 + -8 AND + CONSTANT _LOR-FLAGS
_LOR-FLAGS 8 + CONSTANT _LOR-STATUS
_LOR-STATUS 8 + CONSTANT _LOR-NEXT-LOOK     \ the MS@ reading the next look waits for
_LOR-NEXT-LOOK 8 + CONSTANT _LOR-UNDER-WAY  \ true while upkeep has steps to take
_LOR-UNDER-WAY 8 + CONSTANT LIBRARY-RUNTIME-SIZE

\ The service through which Library's resident lends its runtime to
\ Library's own lens (resident.f).
: LIBRARY-RUNTIME-SERVICE$  ( -- a u ) S" org.akashic.library.runtime" ;

\ The graph is made; the store is loaded.
1 CONSTANT _LOR-F-OPEN
2 CONSTANT _LOR-F-READY

: LIBRARY-RUNTIME-SERVICE  ( runtime -- service ) _LOR-SERVICE + ;
: LIBRARY-RUNTIME-SERVICE-WORK  ( runtime -- work ) _LOR-SERVICE-WORK + ;
: LIBRARY-RUNTIME-REPOSITORY  ( runtime -- repository ) _LOR-REPOSITORY + ;
: LIBRARY-RUNTIME-REPOSITORY-WORK  ( runtime -- work ) _LOR-REPOSITORY-WORK + ;
: LIBRARY-RUNTIME-STATUS@  ( runtime -- status ) _LOR-STATUS + @ ;
: LIBRARY-RUNTIME-VFS  ( runtime -- vfs ) _LOR-VFS + @ ;
: LIBRARY-RUNTIME-FOLDER$  ( runtime -- a u ) DUP _LOR-FOLDER + SWAP _LOR-FOLDER-U + @ ;
: LIBRARY-RUNTIME-OPEN?  ( runtime -- flag ) _LOR-FLAGS + @ _LOR-F-OPEN AND 0<> ;
: LIBRARY-RUNTIME-READY?  ( runtime -- flag ) _LOR-FLAGS + @ _LOR-F-READY AND 0<> ;

\ The logical generation the runtime's store last published or loaded,
\ read without a call over the store (LIBRARY-REPOSITORY-GENERATION-SEEN):
\ a holder of requests learns from it that something committed.
: LIBRARY-RUNTIME-GENERATION-SEEN  ( runtime -- generation|-1 )
    LIBRARY-RUNTIME-REPOSITORY-WORK LIBRARY-REPOSITORY-GENERATION-SEEN ;

\ Notes STATUS, and that the store is loaded when it is OK.
: _LOR-NOTE  ( status runtime -- status )
    2DUP _LOR-STATUS + !
    OVER LIBRARY-SERVICE-S-OK = IF
        _LOR-FLAGS + DUP @ _LOR-F-READY OR SWAP !
    ELSE
        _LOR-FLAGS + DUP @ _LOR-F-READY INVERT AND SWAP !
    THEN ;

\ LIBRARY-BOOTSTRAP-ID! ( destination -- )
\   The bootstrap identity a new store is made with, LIB-DIGEST-SIZE
\   bytes: a fixed development identity that makes first use the same
\   on every machine, until a machine Library bootstrap contract
\   replaces it.
: LIBRARY-BOOTSTRAP-ID!  ( destination -- )
    S" org.akashic.library.applet-probe.bootstrap" ROT SHA3-256-HASH ;

VARIABLE _LOR-RT

: _LOR-CACHE-INIT  ( memory-offset cache-offset -- status )
    _LOR-RT @ + >R _LOR-RT @ + _LOR-CACHE-MEMORY-SIZE _LOR-CACHE-SLOTS
    R> PPAGE-CACHE-INIT ;

\ Makes the graph over the folder the runtime holds.
: _LOR-MAKE-GRAPH  ( home -- status )
    _LOR-CACHE-MEMORY-0 _LOR-CACHE-0 _LOR-CACHE-INIT ?DUP IF NIP EXIT THEN
    _LOR-CACHE-MEMORY-1 _LOR-CACHE-1 _LOR-CACHE-INIT ?DUP IF NIP EXIT THEN
    _LOR-BUILDER-CACHE-MEMORY-0 _LOR-BUILDER-CACHE-0 _LOR-CACHE-INIT
        ?DUP IF NIP EXIT THEN
    _LOR-BUILDER-CACHE-MEMORY-1 _LOR-BUILDER-CACHE-1 _LOR-CACHE-INIT
        ?DUP IF NIP EXIT THEN
    _LOR-RT @ >R
    R@ _LOR-FOLDER + R@ _LOR-FOLDER-U + @ R@ _LOR-VFS + @
    R@ _LOR-CACHE-0 + R@ _LOR-CACHE-1 +
    R@ _LOR-BUILDER-CACHE-0 + R@ _LOR-BUILDER-CACHE-1 +
    R@ _LOR-GUARD + R@ _LOR-BUILDER-GUARD +
    0 0 R@ LIBRARY-RUNTIME-REPOSITORY LIBRARY-REPOSITORY-INIT
    ?DUP IF NIP R> DROP EXIT THEN
    \ The system settings may ask for a pack size; each open applies it.
    LIBRARY-PACK-SIZE-SETTING @ R@ LIBRARY-RUNTIME-REPOSITORY
        LIBRARY-REPOSITORY-PACK-SIZE! ?DUP IF NIP R> DROP EXIT THEN
    \ The repository follows the home's access: on a read-only home it
    \ reads and refuses every change itself.
    PLACE-WRITABLE? 0= R@ LIBRARY-RUNTIME-REPOSITORY
        LIBRARY-REPOSITORY-READ-ONLY! ?DUP IF R> DROP EXIT THEN
    R@ _LOR-RECORD + LIBRARY-REPOSITORY-RECORD-BUFFER-MIN
    R@ _LOR-STAGE + LIBRARY-REPOSITORY-STAGE-BUFFER-MIN
    R@ _LOR-BUILDER-RECORD + LIBRARY-REPOSITORY-RECORD-BUFFER-MIN
    R@ _LOR-COMPACTION-BUFFER + _LOR-COMPACTION-BUFFER-SIZE
    R@ _LOR-AUDIT-MAP + _LOR-AUDIT-MAP-CAPACITY
    R@ _LOR-BUILDER-AUDIT-MAP + _LOR-AUDIT-MAP-CAPACITY
    R@ LIBRARY-RUNTIME-REPOSITORY R@ LIBRARY-RUNTIME-REPOSITORY-WORK
        LIBRARY-REPOSITORY-WORK-INIT ?DUP IF R> DROP EXIT THEN
    R@ LIBRARY-RUNTIME-REPOSITORY R@ LIBRARY-RUNTIME-REPOSITORY-WORK
    R@ LIBRARY-RUNTIME-SERVICE LIBRARY-SERVICE-INIT ?DUP IF R> DROP EXIT THEN
    R@ LIBRARY-RUNTIME-SERVICE R@ LIBRARY-RUNTIME-SERVICE-WORK
        LIBRARY-SERVICE-WORK-INIT ?DUP IF R> DROP EXIT THEN
    R@ _LOR-FLAGS + DUP @ _LOR-F-OPEN OR SWAP !
    R> DROP LIBRARY-SERVICE-S-OK ;

\ LIBRARY-RUNTIME-CLOSE ( runtime -- )
\   Closes the service and the repository, and forgets the folder.
: LIBRARY-RUNTIME-CLOSE  ( runtime -- )
    >R
    R@ LIBRARY-RUNTIME-SERVICE LIBRARY-SERVICE-VALID?
    R@ LIBRARY-RUNTIME-SERVICE-WORK LIBRARY-SERVICE-WORK-VALID? AND IF
        R@ LIBRARY-RUNTIME-SERVICE R@ LIBRARY-RUNTIME-SERVICE-WORK
            LIBRARY-SERVICE-FINI DROP
    THEN
    R@ LIBRARY-RUNTIME-REPOSITORY LIBRARY-REPOSITORY-VALID?
    R@ LIBRARY-RUNTIME-REPOSITORY-WORK LIBRARY-REPOSITORY-WORK-VALID? AND IF
        R@ LIBRARY-RUNTIME-REPOSITORY R@ LIBRARY-RUNTIME-REPOSITORY-WORK
            LIBRARY-REPOSITORY-FINI DROP
    THEN
    0 R@ _LOR-FLAGS + ! LIBRARY-SERVICE-S-ABSENT R> _LOR-STATUS + ! ;

\ LIBRARY-RUNTIME-LOAD ( runtime -- status )
\   Loads the store again, an authoritative cold read of what it holds:
\   LIBRARY-SERVICE-S-OK, -ABSENT when there is none, or what refused it.
: LIBRARY-RUNTIME-LOAD  ( runtime -- status )
    DUP LIBRARY-RUNTIME-OPEN? 0= IF DROP LIBRARY-SERVICE-S-INVALID EXIT THEN
    >R R@ LIBRARY-RUNTIME-REPOSITORY R@ LIBRARY-RUNTIME-REPOSITORY-WORK
        LIBRARY-REPOSITORY-LOAD R> _LOR-NOTE ;

\ LIBRARY-RUNTIME-OPEN ( home runtime -- status )
\   Binds the folder of HOME, a place, makes the graph over it and loads
\   the store: LIBRARY-SERVICE-S-OK, -ABSENT when the home holds no store
\   yet, or what refused it.  A runtime open before is closed first.
: LIBRARY-RUNTIME-OPEN  ( home runtime -- status )
    DUP _LOR-RT ! LIBRARY-RUNTIME-CLOSE
    _LOR-RT @ LIBRARY-RUNTIME-SIZE 0 FILL
    DUP 0= IF DROP LIBRARY-SERVICE-S-IO _LOR-RT @ _LOR-NOTE EXIT THEN
    DUP _LOR-RT @ _LOR-FOLDER + PERSIST-PATH-MAX PFOLDER-BIND IF
        2DROP DROP LIBRARY-SERVICE-S-IO _LOR-RT @ _LOR-NOTE EXIT
    THEN
    _LOR-RT @ _LOR-FOLDER-U + ! _LOR-RT @ _LOR-VFS + !
    _LOR-MAKE-GRAPH ?DUP IF _LOR-RT @ _LOR-NOTE EXIT THEN
    _LOR-RT @ LIBRARY-RUNTIME-LOAD ;

CREATE _LOR-BOOTSTRAP-ID LIB-DIGEST-SIZE ALLOT

\ LIBRARY-RUNTIME-MAKE ( runtime -- status )
\   Makes the store the last load found absent: provisions it and
\   bootstraps it with Library's bootstrap identity.  A store already
\   loaded is left as it is, and one the last load refused for any other
\   reason is not made over: its status stands.
: LIBRARY-RUNTIME-MAKE  ( runtime -- status )
    DUP LIBRARY-RUNTIME-OPEN? 0= IF DROP LIBRARY-SERVICE-S-INVALID EXIT THEN
    DUP LIBRARY-RUNTIME-READY? IF DROP LIBRARY-SERVICE-S-OK EXIT THEN
    DUP LIBRARY-RUNTIME-STATUS@ LIBRARY-SERVICE-S-ABSENT <> IF
        LIBRARY-RUNTIME-STATUS@ EXIT
    THEN
    >R
    R@ LIBRARY-RUNTIME-REPOSITORY R@ LIBRARY-RUNTIME-REPOSITORY-WORK
        LIBRARY-REPOSITORY-PROVISION ?DUP IF R> _LOR-NOTE EXIT THEN
    _LOR-BOOTSTRAP-ID LIBRARY-BOOTSTRAP-ID!
    _LOR-BOOTSTRAP-ID R@ LIBRARY-RUNTIME-REPOSITORY R@ LIBRARY-RUNTIME-REPOSITORY-WORK
        LIBRARY-REPOSITORY-BOOTSTRAP R> _LOR-NOTE ;

\ LIBRARY-RUNTIME-ENSURE ( runtime -- status )
\   The store loaded, as an owner that writes to it needs it: one loaded
\   already stays, one not loaded is loaded, and one the home does not
\   hold yet is made.  A runtime that did not open answers why.
: LIBRARY-RUNTIME-ENSURE  ( runtime -- status )
    DUP LIBRARY-RUNTIME-READY? IF DROP LIBRARY-SERVICE-S-OK EXIT THEN
    DUP LIBRARY-RUNTIME-OPEN? 0= IF
        LIBRARY-RUNTIME-STATUS@ ?DUP 0= IF LIBRARY-SERVICE-S-INVALID THEN EXIT
    THEN
    DUP LIBRARY-RUNTIME-LOAD LIBRARY-SERVICE-S-ABSENT = IF
        LIBRARY-RUNTIME-MAKE EXIT
    THEN
    LIBRARY-RUNTIME-STATUS@ ;

\ How long a holder of the store waits between looks for upkeep while
\ none is under way.  A look runs the store's checks as one call, which
\ checks the store's structure once: about 3.7 million cycles, which at
\ each of Desk's 50 ms ticks would still keep a core busy.  One look every
\ five seconds costs a hundredth of that, and upkeep, compaction above
\ all, follows many changes, never one.
5000 CONSTANT LIBRARY-UPKEEP-LOOK-MS

\ Whether the store has upkeep to take at once: a compaction under way,
\ or search runs to merge, each of which a step takes forward.  A packing
\ step can find nothing it may pack yet, as on a volume without a pack's
\ room, so packing takes a step at each look instead.
: _LOR-UNDER-WAY?  ( runtime -- flag )
    DUP LIBRARY-RUNTIME-SERVICE-WORK LIBRARY-SERVICE-COMPACTION-STATE@
    DUP PCOMPACT-STATE-BUILDING PCOMPACT-STATE-MIRRORED 1+ WITHIN
    SWAP PCOMPACT-STATE-UNCERTAIN = OR
    SWAP LIBRARY-RUNTIME-REPOSITORY-WORK LIBRARY-REPOSITORY-SEARCH-PENDING@ 0> OR ;

\ LIBRARY-RUNTIME-UPKEEP ( runtime -- status )
\   The store's upkeep, as its holder's tick takes it: one step while
\   upkeep is under way, or when a look is due, at the first call and
\   every LIBRARY-UPKEEP-LOOK-MS milliseconds after; otherwise nothing.
\   The step's status, or LIBRARY-SERVICE-S-OK when no step was due or
\   the store is not loaded.  A step the store refuses waits for the
\   next look.
: _LOR-UPKEEP-STEP  ( runtime -- status )
    >R R@ LIBRARY-RUNTIME-SERVICE R@ LIBRARY-RUNTIME-SERVICE-WORK
        LIBRARY-SERVICE-MAINTAIN
    DUP IF 0 ELSE R@ _LOR-UNDER-WAY? THEN R@ _LOR-UNDER-WAY + !
    MS@ LIBRARY-UPKEEP-LOOK-MS + R> _LOR-NEXT-LOOK + ! ;

: LIBRARY-RUNTIME-UPKEEP  ( runtime -- status )
    DUP LIBRARY-RUNTIME-READY? 0= IF DROP LIBRARY-SERVICE-S-OK EXIT THEN
    DUP _LOR-UNDER-WAY + @ 0= IF
        MS@ OVER _LOR-NEXT-LOOK + @ - 0< IF DROP LIBRARY-SERVICE-S-OK EXIT THEN
    THEN
    \ The step, and the look at what remains under way after it, are one
    \ call over the store, which checks it whole once.
    DUP LIBRARY-RUNTIME-REPOSITORY-WORK DUP >R LIBRARY-REPOSITORY-CALL-BEGIN
    _LOR-UPKEEP-STEP R> LIBRARY-REPOSITORY-CALL-END ;
