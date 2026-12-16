\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  practice-activation.f - Generic validated Practice activation
\ =====================================================================
\  PACT owns activation-local state around a durable Practice head.  It
\  selects a semantically accepted generation of the head, which lives in
\  the home of the place set it is given, creates a fresh epoch and root
\  Context, and fails closed into a read-only recovery Context.
\
\  The set is what the activation's components see of storage.  Recovery,
\  a read-only Practice and a home that cannot be written narrow every
\  place of it to read-only.  A set with no usable home starts in
\  recovery: nothing falls back to another place.  PACT-PLACES answers
\  the set a component instance works in: the part of the activation's
\  set its descriptor says it needs (COMP.PLACE-NEEDS, PLSET-DERIVE),
\  made once for the instance and freed by PACT-PLACES-RELEASE or when
\  the activation ends.  A component's home in it is a folder of its own
\  inside the activation's home, named by the component's id, where that
\  home stands apart from the documents place.  PACT-STORE-PLACES answers
\  a set with that same home for stores that keep a component's records
\  on its behalf, as Desk's own stores do.  Ownership of a file
\  follows from these grants
\  (docs/utils/fs/places.md, "Who may write a file").
\
\  PACT-BIND takes the places the Practice's binding record binds
\  (runtime/practice-binding.f) into the activation: each is declared, or
\  found declared the same way, and held at its ceiling, read-only in a
\  read-only Practice; a writable folder removed from outside the
\  machine is made again, empty.  PACT-PLACES then gives an instance the
\  bound places the Practice's grants give its component, never more:
\  its declared needs grant nothing on a bound place.  A binding that
\  names one of the places the boot declared gives it the Practice's name
\  and roles, and who reads and writes it stays as needs say.  The place
\  with the documents role is where the instance's documents go.
\
\  The validator declares its trust level explicitly.  The built-in
\  validator is structural only: CRC plus PHEAD-VALID? is not authentication.
\  PACT-TRUST-AUTHENTICATED is meaningful only when the caller supplies a
\  validator backed by an external trust anchor and authenticated objects.
\
\  PACT never restores grants, invocation handles, queues, execution tokens,
\  leases, or runtime pointers from the durable head.
\ =====================================================================

PROVIDED akashic-runtime-pact

REQUIRE context.f
REQUIRE instance.f
REQUIRE vfs-practice-head.f
REQUIRE practice-binding.f
REQUIRE ../utils/fs/places.f

1414548289 CONSTANT PACT-MAGIC       \ "AKPT"
1          CONSTANT PACT-ABI-VERSION

0 CONSTANT PACT-S-OK
1 CONSTANT PACT-S-INVALID
2 CONSTANT PACT-S-NOMEM
3 CONSTANT PACT-S-RECOVERY

0 CONSTANT PACT-M-INACTIVE
1 CONSTANT PACT-M-ACTIVE
2 CONSTANT PACT-M-FALLBACK
3 CONSTANT PACT-M-RECOVERY

1 CONSTANT PACT-TRUST-STRUCTURAL
2 CONSTANT PACT-TRUST-AUTHENTICATED

1 CONSTANT PACT-F-PLACES-READONLY

  0 CONSTANT _PACT-MAGIC
  8 CONSTANT _PACT-ABI
 16 CONSTANT _PACT-SIZE
 24 CONSTANT _PACT-MODE
 32 CONSTANT _PACT-STATUS
 40 CONSTANT _PACT-TRUST
 48 CONSTANT _PACT-PLACES
 56 CONSTANT _PACT-EPOCH
 64 CONSTANT _PACT-OWNER-CORE
 72 CONSTANT _PACT-OWNER-TOKEN
 80 CONSTANT _PACT-VALIDATOR-XT
 88 CONSTANT _PACT-VALIDATOR-DATA
 96 CONSTANT _PACT-CONTEXT
104 CONSTANT _PACT-HEAD-GENERATION
112 CONSTANT _PACT-REJECTED-GENERATION
120 CONSTANT _PACT-FLAGS
128 CONSTANT _PACT-GRANTS
136 CONSTANT _PACT-BINDINGS
144 CONSTANT _PACT-BOUND
152 CONSTANT _PACT-BOUND-STATE
160 CONSTANT _PACT-VIEW
_PACT-VIEW PBVIEW-SIZE + CONSTANT _PACT-HEAD
_PACT-HEAD PHEAD-SIZE + CONSTANT _PACT-REJECTED-HEAD
_PACT-REJECTED-HEAD PHEAD-SIZE + CONSTANT _PACT-STORE
_PACT-STORE PHEADVFS-SIZE + CONSTANT PACT-SIZE

: PACT.MAGIC                ( pact -- a ) _PACT-MAGIC + ;
: PACT.ABI                  ( pact -- a ) _PACT-ABI + ;
: PACT.SIZE                 ( pact -- a ) _PACT-SIZE + ;
: PACT.MODE                 ( pact -- a ) _PACT-MODE + ;
: PACT.STATUS               ( pact -- a ) _PACT-STATUS + ;
: PACT.TRUST                ( pact -- a ) _PACT-TRUST + ;
: PACT.PLACES               ( pact -- a ) _PACT-PLACES + ;
: PACT.EPOCH                ( pact -- a ) _PACT-EPOCH + ;
: PACT.OWNER-CORE           ( pact -- a ) _PACT-OWNER-CORE + ;
: PACT.OWNER-TOKEN          ( pact -- a ) _PACT-OWNER-TOKEN + ;
: PACT.VALIDATOR-XT         ( pact -- a ) _PACT-VALIDATOR-XT + ;
: PACT.VALIDATOR-DATA       ( pact -- a ) _PACT-VALIDATOR-DATA + ;
: PACT.CONTEXT              ( pact -- a ) _PACT-CONTEXT + ;
: PACT.HEAD-GENERATION      ( pact -- a ) _PACT-HEAD-GENERATION + ;
: PACT.REJECTED-GENERATION  ( pact -- a ) _PACT-REJECTED-GENERATION + ;
: PACT.FLAGS                ( pact -- a ) _PACT-FLAGS + ;
: _PACT.GRANTS              ( pact -- a ) _PACT-GRANTS + ;
\ The binding record PACT-BIND took, which its caller keeps; the set of
\ the bound places the activation holds itself; and each place binding's
\ state.
: _PACT.BINDINGS            ( pact -- a ) _PACT-BINDINGS + ;
: _PACT.BOUND               ( pact -- a ) _PACT-BOUND + ;
: _PACT.BOUND-STATE         ( pact -- a ) _PACT-BOUND-STATE + ;
\ The bindings view (runtime/practice-binding.f, PBVIEW-*) of the record
\ the activation took, which Desk lends every component: empty until
\ PACT-BIND, and again after PACT-UNBIND.
: PACT-VIEW                 ( pact -- view ) _PACT-VIEW + ;
: PACT-HEAD                 ( pact -- head ) _PACT-HEAD + ;
: PACT-REJECTED-HEAD        ( pact -- head ) _PACT-REJECTED-HEAD + ;
: PACT-STORE                ( pact -- store ) _PACT-STORE + ;

: _PACT-STRUCTURAL-VALIDATOR  ( head data -- status )
    DROP DUP PHEAD-VALID? SWAP PHEAD.SIZE @ PHEAD-SIZE = AND IF
        PHEADVFS-S-OK
    ELSE
        PHEADVFS-S-INVALID
    THEN ;

: PACT-TRUST-VALID?  ( trust -- flag )
    DUP PACT-TRUST-STRUCTURAL = SWAP PACT-TRUST-AUTHENTICATED = OR ;

: PACT-INIT  ( pact -- )
    DUP PACT-SIZE 0 FILL
    DUP PACT-VIEW PBVIEW-INIT
    PACT-MAGIC OVER PACT.MAGIC !
    PACT-ABI-VERSION OVER PACT.ABI !
    PACT-SIZE OVER PACT.SIZE !
    PACT-M-INACTIVE OVER PACT.MODE !
    PACT-TRUST-STRUCTURAL OVER PACT.TRUST !
    ['] _PACT-STRUCTURAL-VALIDATOR SWAP PACT.VALIDATOR-XT ! ;

: PACT-VALID?  ( pact -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP PACT.MAGIC @ PACT-MAGIC =
    OVER PACT.ABI @ PACT-ABI-VERSION = AND
    OVER PACT.SIZE @ PACT-SIZE >= AND
    OVER PACT.VALIDATOR-XT @ 0<> AND
    SWAP PACT.TRUST @ PACT-TRUST-VALID? AND ;

: PACT-ACTIVE?  ( pact -- flag )
    DUP PACT-VALID? 0= IF DROP 0 EXIT THEN
    PACT.CONTEXT @ ?DUP IF
        DUP CTX-VALID? SWAP CTX.FLAGS @ CTX-F-ACTIVE AND 0<> AND
    ELSE
        0
    THEN ;

: PACT-RECOVERY?  ( pact -- flag )
    PACT.MODE @ PACT-M-RECOVERY = ;

: PACT-FALLBACK?  ( pact -- flag )
    PACT.MODE @ PACT-M-FALLBACK = ;

: PACT-READONLY?  ( pact -- flag )
    DUP PACT.CONTEXT @ ?DUP IF CTX-READONLY? NIP ELSE DROP 0 THEN ;

: PACT-AUTHENTICATED?  ( pact -- flag )
    DUP PACT.TRUST @ PACT-TRUST-AUTHENTICATED =
    OVER PACT-ACTIVE? AND
    SWAP PACT-RECOVERY? 0= AND ;

VARIABLE _PACT-VS-XT
VARIABLE _PACT-VS-DATA
VARIABLE _PACT-VS-TRUST
VARIABLE _PACT-VS-PACT

: PACT-VALIDATOR!  ( xt data trust pact -- status )
    _PACT-VS-PACT ! _PACT-VS-TRUST ! _PACT-VS-DATA ! _PACT-VS-XT !
    _PACT-VS-PACT @ PACT-VALID? 0= IF PACT-S-INVALID EXIT THEN
    _PACT-VS-PACT @ PACT-ACTIVE? IF PACT-S-INVALID EXIT THEN
    _PACT-VS-XT @ 0= _PACT-VS-TRUST @ PACT-TRUST-VALID? 0= OR IF
        PACT-S-INVALID EXIT
    THEN
    _PACT-VS-XT @ _PACT-VS-PACT @ PACT.VALIDATOR-XT !
    _PACT-VS-DATA @ _PACT-VS-PACT @ PACT.VALIDATOR-DATA !
    _PACT-VS-TRUST @ _PACT-VS-PACT @ PACT.TRUST !
    PACT-S-OK ;

\ A grant: the place set one component instance works in, made from the
\ activation's set (PACT-PLACES).  Grants are heap records listed on the
\ activation and found by the instance's ID, which no later instance
\ repeats.
: _PAG.NEXT  ( grant -- a ) ;
: _PAG.ID    ( grant -- a )  8 + ;
: _PAG.SET   ( grant -- a ) 16 + ;
24 CONSTANT _PAG-SIZE

\ Free every grant of the activation, with its set.
: _PACT-GRANTS-FREE  ( pact -- )
    DUP _PACT.GRANTS @  0 ROT _PACT.GRANTS !
    BEGIN ?DUP WHILE
        DUP _PAG.NEXT @ SWAP
        DUP _PAG.SET @ PLSET-FREE  FREE
    REPEAT ;

\ The activation keeps a state for each place binding
\ (runtime/practice-binding.f, PBND-STATE-*): its own grant of the place
\ or the boot's place the binding names, or 0; why it cannot be used; and
\ flags.

\ PACT-UNBIND ( pact -- )
\   Drop the bound places PACT-BIND took and their state, which a caller
\   does before it frees the binding record it gave; instances keep the
\   sets they were given.
: PACT-UNBIND  ( pact -- )
    DUP PACT-VIEW PBVIEW-INIT
    DUP _PACT.BOUND @ ?DUP IF PLSET-FREE THEN 0 OVER _PACT.BOUND !
    DUP _PACT.BOUND-STATE @ ?DUP IF FREE THEN 0 OVER _PACT.BOUND-STATE !
    0 SWAP _PACT.BINDINGS ! ;

: PACT-DEACTIVATE  ( pact -- )
    DUP 0= IF DROP EXIT THEN
    DUP _PACT-GRANTS-FREE
    DUP PACT-UNBIND
    DUP PACT.CONTEXT @ ?DUP IF CTX-FREE THEN
    0 OVER PACT.CONTEXT !
    0 OVER PACT.PLACES !
    0 OVER PACT.EPOCH !
    0 OVER PACT.OWNER-CORE !
    0 OVER PACT.OWNER-TOKEN !
    0 OVER PACT.HEAD-GENERATION !
    0 OVER PACT.REJECTED-GENERATION !
    0 OVER PACT.FLAGS !
    PACT-S-OK OVER PACT.STATUS !
    PACT-M-INACTIVE SWAP PACT.MODE ! ;

: _PACT-FRESH-EPOCH  ( -- epoch )
    RANDOM 0x7FFFFFFFFFFFFFFF AND 1 OR ;

: _PACT-FRESH-OWNER-TOKEN  ( -- token )
    RANDOM 1 OR ;

VARIABLE _PACT-A-SET
VARIABLE _PACT-A-HOME
VARIABLE _PACT-A-PACT
VARIABLE _PACT-A-LOAD-STATUS
VARIABLE _PACT-A-CONTEXT
VARIABLE _PACT-A-CTX-FLAGS

\ Narrow every place of the set to read-only.  The volumes under the
\ places stay as they are: the place words, a replacement bound in a
\ read-only place, and the persistence and snapshot stores marked from
\ their home's access each refuse changes themselves
\ (docs/utils/fs/places.md).
: _PACT-NARROW  ( -- )
    _PACT-A-SET @ PLSET-READ-ONLY!
    _PACT-A-PACT @ _PACT.GRANTS @
    BEGIN ?DUP WHILE
        DUP _PAG.SET @ PLSET-READ-ONLY!  _PAG.NEXT @
    REPEAT
    PACT-F-PLACES-READONLY _PACT-A-PACT @ PACT.FLAGS ! ;

: _PACT-ENTER-RECOVERY  ( -- )
    PACT-M-RECOVERY _PACT-A-PACT @ PACT.MODE !
    PACT-S-RECOVERY _PACT-A-PACT @ PACT.STATUS !
    CTX-F-ACTIVE CTX-F-READONLY OR CTX-F-RECOVERY OR
        _PACT-A-CTX-FLAGS !
    _PACT-NARROW ;

: _PACT-ENTER-ACCEPTED  ( -- )
    _PACT-A-PACT @ PACT-STORE PHEADVFS-FALLBACK? IF
        PACT-M-FALLBACK
    ELSE
        PACT-M-ACTIVE
    THEN _PACT-A-PACT @ PACT.MODE !
    PACT-S-OK _PACT-A-PACT @ PACT.STATUS !
    CTX-F-ACTIVE _PACT-A-CTX-FLAGS !
    _PACT-A-PACT @ PACT-HEAD PHEAD-READONLY?
    _PACT-A-HOME @ PLACE-WRITABLE? 0= OR IF
        _PACT-A-CTX-FLAGS @ CTX-F-READONLY OR _PACT-A-CTX-FLAGS !
        _PACT-NARROW
    THEN ;

\ The set's home when it can be used now, else 0.
: _PACT-USABLE-HOME  ( set -- place | 0 )
    PLSET-HOME DUP 0= IF EXIT THEN
    DUP PLACE-STATUS IF DROP 0 THEN ;

\ PACT-ACTIVATE ( set pact -- status )
\   Activate over the place set SET.  The Practice head is read from the
\   set's home.  A set whose home is absent or unavailable activates in
\   recovery without a head.
: PACT-ACTIVATE  ( set pact -- status )
    _PACT-A-PACT ! _PACT-A-SET !
    _PACT-A-PACT @ PACT-VALID? 0= _PACT-A-SET @ 0= OR IF
        PACT-S-INVALID EXIT
    THEN
    _PACT-A-PACT @ PACT-DEACTIVATE
    _PACT-A-SET @ _PACT-A-PACT @ PACT.PLACES !
    _PACT-A-SET @ _PACT-USABLE-HOME DUP _PACT-A-HOME ! IF
        _PACT-A-HOME @ _PACT-A-PACT @ PACT-STORE PHEADVFS-INIT
        PHEADVFS-S-OK <> IF
            PACT-S-INVALID _PACT-A-PACT @ PACT.STATUS !
            PACT-S-INVALID EXIT
        THEN
        _PACT-A-PACT @ PACT-HEAD
        _PACT-A-PACT @ PACT-REJECTED-HEAD
        _PACT-A-PACT @ PACT.VALIDATOR-XT @
        _PACT-A-PACT @ PACT.VALIDATOR-DATA @
        _PACT-A-PACT @ PACT-STORE PHEADVFS-LOAD-VALIDATED
        DUP _PACT-A-LOAD-STATUS !
        DUP PHEADVFS-S-OK <> SWAP PHEADVFS-S-RECOVERY <> AND IF
            PACT-S-INVALID _PACT-A-PACT @ PACT.STATUS !
            PACT-S-INVALID EXIT
        THEN
    ELSE
        PHEADVFS-S-RECOVERY _PACT-A-LOAD-STATUS !
    THEN

    _PACT-FRESH-EPOCH DUP _PACT-A-PACT @ PACT.EPOCH !
    CTX-NEW DUP IF
        2DROP PACT-S-NOMEM _PACT-A-PACT @ PACT.STATUS !
        PACT-S-NOMEM EXIT
    THEN
    DROP DUP _PACT-A-CONTEXT ! _PACT-A-PACT @ PACT.CONTEXT !
    COREID DUP _PACT-A-PACT @ PACT.OWNER-CORE !
        _PACT-A-CONTEXT @ CTX.OWNER-CORE !
    _PACT-FRESH-OWNER-TOKEN DUP _PACT-A-PACT @ PACT.OWNER-TOKEN !
        _PACT-A-CONTEXT @ CTX.OWNER-TOKEN !
    _PACT-A-PACT @ PACT-HEAD _PACT-A-CONTEXT @ CTX.PRACTICE !
    _PACT-A-SET @ _PACT-A-CONTEXT @ CTX.PLACES !
    _PACT-A-HOME @ IF
        _PACT-A-PACT @ PACT-STORE PHEADVFS.GENERATION @
            _PACT-A-PACT @ PACT.HEAD-GENERATION !
        _PACT-A-PACT @ PACT-STORE PHEADVFS.REJECTED-GENERATION @
            _PACT-A-PACT @ PACT.REJECTED-GENERATION !
    THEN

    _PACT-A-LOAD-STATUS @ PHEADVFS-S-RECOVERY = IF
        _PACT-ENTER-RECOVERY
    ELSE
        _PACT-ENTER-ACCEPTED
    THEN
    _PACT-A-CTX-FLAGS @ _PACT-A-CONTEXT @ CTX.FLAGS !
    _PACT-A-PACT @ PACT.STATUS @ ;

VARIABLE _PPL-INST
VARIABLE _PPL-PACT

\ The grant of the instance with ID on the activation, or 0.
: _PACT-GRANT-FIND  ( id pact -- grant | 0 )
    _PACT.GRANTS @
    BEGIN DUP WHILE
        2DUP _PAG.ID @ = IF NIP EXIT THEN
        _PAG.NEXT @
    REPEAT
    NIP ;

\ The places the instance's component says it needs.
: _PACT-NEEDS  ( instance -- needs )
    CINST-DESC DUP COMP-DESC-VALID? IF COMP.PLACE-NEEDS @ ELSE DROP 0 THEN ;

\ The folder of a component's own home in the home of SET: the
\ component's id ID, so each component keeps its records in a folder of
\ its own that no other component is given.  A home that is the documents
\ place too, as the linked build's one place is, stays shared, since a
\ folder per component there would sit among a person's documents.
: _PACT-SET-ID-FOLDER  ( id-a id-u set -- a u )
    DUP PLSET-HOME SWAP PLSET-DOCUMENTS = IF 2DROP 0 0 THEN ;

\ The same in the activation's home.
: _PACT-ID-FOLDER  ( id-a id-u pact -- a u )
    PACT.PLACES @ _PACT-SET-ID-FOLDER ;

\ The folder of the instance's own home: its component's id.
: _PACT-HOME-FOLDER  ( instance pact -- a u )
    >R CINST-DESC DUP COMP-DESC-VALID? IF
        DUP COMP.ID-A @ SWAP COMP.ID-U @
    ELSE DROP 0 0 THEN
    R> _PACT-ID-FOLDER ;

\ The state of place binding INDEX.
: _PACT-BOUND-STATE  ( index pact -- state )
    _PACT.BOUND-STATE @ SWAP PBND-STATE-SIZE * + ;

\ The binding record PACT-BIND took, or 0.
: PACT-BINDINGS  ( pact -- record | 0 ) _PACT.BINDINGS @ ;

\ The state of place binding INDEX of the record PACT-BIND took: the
\ place, or 0 when the binding is unavailable; its status, 0 or why the
\ place cannot be used; and its flags, PBND-STATE-F-*.
: PACT-BOUND  ( index pact -- place status flags )
    _PACT-BOUND-STATE DUP PBND-STATE.PLACE @ OVER PBND-STATE.STATUS @
    ROT PBND-STATE.FLAGS @ ;

\ How many places the Practice binds that cannot be used now, or whose
\ folder was missing and made again: what Desk says when it is not 0.
: PACT-BINDINGS-SHORT  ( pact -- n )
    DUP PACT-BINDINGS 0= IF DROP 0 EXIT THEN
    0 PBND-PLACES 2 PICK PACT-BINDINGS PBND-COUNT 0 ?DO
        I 2 PICK _PACT-BOUND-STATE
        DUP PBND-STATE.PLACE @ 0= OVER PBND-STATE.STATUS @ 0<> OR
        SWAP PBND-STATE.FLAGS @ PBND-STATE-F-MADE AND 0<> OR IF 1+ THEN
    LOOP
    NIP ;

VARIABLE _PBG-SET
VARIABLE _PBG-I

\ The id of the instance's component, or 0 0.
: _PACT-COMPONENT$  ( instance -- a u )
    CINST-DESC DUP COMP-DESC-VALID? IF
        DUP COMP.ID-A @ SWAP COMP.ID-U @
    ELSE DROP 0 0 THEN ;

\ Grants _PBG-SET bound place _PBG-I, held in STATE, at the access the
\ Practice gives the instance's component there, never wider than the
\ activation holds it.
: _PACT-GIVE  ( state -- ior )
    _PPL-INST @ _PACT-COMPONENT$ DUP 0= IF 2DROP DROP 0 EXIT THEN
    _PBG-I @ _PPL-PACT @ PACT-BINDINGS PBND-ACCESS    ( state access )
    DUP 0< IF 2DROP 0 EXIT THEN
    OVER PBND-STATE.PLACE @ PLACE-WRITABLE? 0= IF DROP PLACE-READ-ONLY THEN
    SWAP PBND-STATE.PLACE @ PLACE-DECL _PBG-SET @ PLSET-GRANT NIP ;

\ Marks the place of _PBG-SET that the Practice gives the documents role
\ as the set's documents place, when the set holds it.
: _PACT-MARK-DOCUMENTS  ( -- )
    PBND-ROLE-DOCUMENTS$ 0 _PPL-PACT @ PACT-BINDINGS PBND-ROLE-NEXT DROP
    SWAP PBND-PLACES <> IF DROP EXIT THEN
    PBND-PLACES _PPL-PACT @ PACT-BINDINGS PBND-NAME$ _PBG-SET @ PLSET-FIND
    ?DUP IF _PBG-SET @ PLSET-DOCUMENTS! THEN ;

\ Grants SET the bound places the Practice gives the instance
\ _PPL-INST's component, each at the access its grants say, and marks
\ the documents place.  The boot's own places, which a binding may name,
\ came from the needs already.
: _PACT-BOUND-GIVE  ( set -- ior )
    _PBG-SET !
    _PPL-PACT @ PACT-BINDINGS 0= IF 0 EXIT THEN
    PBND-PLACES _PPL-PACT @ PACT-BINDINGS PBND-COUNT 0 ?DO
        I _PPL-PACT @ _PACT-BOUND-STATE
        DUP PBND-STATE.PLACE @ 0<> OVER PBND-STATE.FLAGS @ PBND-STATE-F-BOOT AND 0= AND IF
            I _PBG-I ! _PACT-GIVE ?DUP IF UNLOOP EXIT THEN
        ELSE
            DROP
        THEN
    LOOP
    _PACT-MARK-DOCUMENTS 0 ;

\ PACT-PLACES ( instance pact -- set | 0 )
\   The place set the runtime instance INSTANCE works in under this
\   activation: the part of the activation's set its component's
\   descriptor says it needs, and the bound places the Practice gives its
\   component, made the first time the instance asks and kept for it
\   until PACT-PLACES-RELEASE or the activation ends.  0 when the
\   activation is not active, for no instance, or when the set cannot be
\   made.
: PACT-PLACES  ( instance pact -- set | 0 )
    DUP PACT-ACTIVE? 0= IF 2DROP 0 EXIT THEN
    _PPL-PACT ! DUP _PPL-INST ! 0= IF 0 EXIT THEN
    _PPL-INST @ CINST.ID @ _PPL-PACT @ _PACT-GRANT-FIND ?DUP IF
        _PAG.SET @ EXIT
    THEN
    _PPL-INST @ _PACT-NEEDS _PPL-INST @ _PPL-PACT @ _PACT-HOME-FOLDER
    _PPL-PACT @ PACT.PLACES @ PLSET-DERIVE
    IF DROP 0 EXIT THEN                                ( set )
    DUP _PACT-BOUND-GIVE IF PLSET-FREE 0 EXIT THEN
    _PAG-SIZE ALLOCATE IF DROP PLSET-FREE 0 EXIT THEN  ( set grant )
    TUCK _PAG.SET !
    _PPL-INST @ CINST.ID @ OVER _PAG.ID !
    _PPL-PACT @ _PACT.GRANTS @ OVER _PAG.NEXT !
    DUP _PPL-PACT @ _PACT.GRANTS !
    _PAG.SET @ ;

\ PACT-STORE-SET ( id-a id-u set -- set' | 0 )
\   The set an activation over SET gives the stores of the component with
\   id ID (PACT-STORE-PLACES), made from SET itself: its home is the
\   component's own folder in SET's home, made when it is missing and
\   that home is writable, or SET's home when that is the documents place
\   too; and the origin, read-only.  Enrollment, which writes a Practice
\   before any activation can read it, gives an owner's realize word this
\   set (runtime/practice-realize.f).  The set is the caller's, freed with
\   PLSET-FREE.  0 for an empty ID, or when the set cannot be made.
: PACT-STORE-SET  ( id-a id-u set -- set' | 0 )
    OVER 0= IF DROP 2DROP 0 EXIT THEN
    >R R@ _PACT-SET-ID-FOLDER
    PLACES-NEED-HOME ROT ROT R> PLSET-DERIVE
    IF DROP 0 THEN ;

\ PACT-STORE-PLACES ( id-a id-u pact -- set | 0 )
\   A set for stores that keep the records of the component with id ID
\   on its behalf, as Desk's own stores do.  Its home is the home
\   PACT-PLACES gives the component's instances, so a component's records
\   lie together whichever code writes them, and nothing else of the
\   activation's set is in it but the origin, read-only.  The set is the
\   caller's, freed with PLSET-FREE once its stores are closed.  0 when
\   the activation is not active, for an empty ID, or when the set cannot
\   be made.
: PACT-STORE-PLACES  ( id-a id-u pact -- set | 0 )
    DUP PACT-ACTIVE? 0= IF DROP 2DROP 0 EXIT THEN
    PACT.PLACES @ PACT-STORE-SET ;

VARIABLE _PPR-ID

\ PACT-PLACES-RELEASE ( instance pact -- )
\   Free the set PACT-PLACES made for INSTANCE, once the instance has
\   ended and nothing of it uses its places.
: PACT-PLACES-RELEASE  ( instance pact -- )
    OVER 0= OVER PACT-VALID? 0= OR IF 2DROP EXIT THEN
    SWAP CINST.ID @ _PPR-ID !
    _PACT.GRANTS                                   ( link )
    BEGIN DUP @ WHILE
        DUP @ _PAG.ID @ _PPR-ID @ = IF
            DUP @ DUP _PAG.NEXT @ ROT !               ( grant )
            DUP _PAG.SET @ PLSET-FREE  FREE  EXIT
        THEN
        @ _PAG.NEXT
    REPEAT
    DROP ;

VARIABLE _PBI-PACT
VARIABLE _PBI-RECORD
VARIABLE _PBI-I
VARIABLE _PBI-STATE
VARIABLE _PBI-ENTRY
VARIABLE _PBI-DECL

: _PBI-STR  ( field -- a u ) _PBI-RECORD @ PBND-STR ;
: _PBI-STATUS!  ( ior -- ) _PBI-STATE @ PBND-STATE.STATUS ! ;

\ Takes place binding _PBI-I of _PBI-RECORD into _PBI-PACT's activation.
: _PACT-BIND-PLACE  ( -- )
    _PBI-I @ _PBI-PACT @ _PACT-BOUND-STATE _PBI-STATE !
    _PBI-I @ PBND-PLACES _PBI-RECORD @ PBND-ENTRY _PBI-ENTRY !
    _PBI-ENTRY @ PBND-P.VOLUME _PBI-STR PLACES-VOLUME ?DUP IF
        _PBI-STATUS! DROP EXIT
    THEN
    >R _PBI-ENTRY @ PBND-E.NAME _PBI-STR _PBI-ENTRY @ PBND-P.FOLDER _PBI-STR
    _PBI-ENTRY @ PBND-P.ACCESS @ R> PLACES-DECLARE-SAME ?DUP IF
        _PBI-STATUS! DROP EXIT
    THEN
    DUP _PBI-DECL !
    _PBI-ENTRY @ PBND-E.LABEL _PBI-STR ROT PLACE-LABEL! DROP
    \ A place the boot declared, which the activation's set holds: the
    \ binding names it, and its holders stay as their needs say.
    _PBI-ENTRY @ PBND-E.NAME _PBI-STR _PBI-PACT @ PACT.PLACES @ PLSET-FIND
    ?DUP IF
        DUP _PBI-STATE @ PBND-STATE.PLACE !
        PBND-STATE-F-BOOT _PBI-STATE @ PBND-STATE.FLAGS !
        PLACE-STATUS _PBI-STATUS! EXIT
    THEN
    _PBI-ENTRY @ PBND-P.ACCESS @
    _PBI-PACT @ PACT-READONLY? IF DROP PLACE-READ-ONLY THEN
    _PBI-DECL @ _PBI-PACT @ _PACT.BOUND @ PLSET-GRANT ?DUP IF
        _PBI-STATUS! DROP EXIT
    THEN
    DUP _PBI-STATE @ PBND-STATE.PLACE !
    \ A writable folder removed from outside the machine is made again,
    \ empty, where its volume can be changed.
    DUP PLACE-STATUS VFS-IOR-REASON VFS-R-NOENT = IF
        DUP PLACE-FOLDER-MAKE 0= IF
            PBND-STATE-F-MADE _PBI-STATE @ PBND-STATE.FLAGS !
        THEN
    THEN
    PLACE-STATUS _PBI-STATUS! ;

\ PACT-BIND ( record pact -- status )
\   Takes into the active activation the places the binding record
\   RECORD binds, which its caller keeps for the activation: each is
\   declared over its volume's folder, or found declared the same way,
\   and held at its ceiling, read-only in a read-only Practice.  A place
\   whose volume is missing, or whose folder is absent, stays held and
\   says why; a writable folder missing on an attached, writable volume
\   is made again, empty.  A name declared otherwise leaves the binding
\   unavailable.  PACT-S-INVALID in recovery and for an inactive
\   activation; PACT-S-NOMEM when the state cannot be held.
: PACT-BIND  ( record pact -- status )
    DUP PACT-ACTIVE? 0= IF 2DROP PACT-S-INVALID EXIT THEN
    DUP PACT-RECOVERY? IF 2DROP PACT-S-INVALID EXIT THEN
    OVER 0= IF 2DROP PACT-S-INVALID EXIT THEN
    _PBI-PACT ! _PBI-RECORD !
    _PBI-PACT @ PACT-UNBIND
    PLSET-NEW IF DROP PACT-S-NOMEM EXIT THEN _PBI-PACT @ _PACT.BOUND !
    PBND-PLACES _PBI-RECORD @ PBND-COUNT PBND-STATE-SIZE * ?DUP IF
        DUP ALLOCATE IF 2DROP _PBI-PACT @ PACT-UNBIND PACT-S-NOMEM EXIT THEN
        TUCK SWAP 0 FILL _PBI-PACT @ _PACT.BOUND-STATE !
    THEN
    _PBI-RECORD @ _PBI-PACT @ _PACT.BINDINGS !
    PBND-PLACES _PBI-RECORD @ PBND-COUNT 0 ?DO
        I _PBI-I ! _PACT-BIND-PLACE
    LOOP
    _PBI-RECORD @ _PBI-PACT @ _PACT.BOUND-STATE @ _PBI-PACT @ PACT-VIEW PBVIEW-SET
    PACT-S-OK ;
