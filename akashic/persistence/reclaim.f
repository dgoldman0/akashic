\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  reclaim.f - Bounded two-root-fenced physical page reclamation
\ =====================================================================
\  The caller embeds the 128-byte state header in its application root.
\  Retired and reusable populations live in checked page buckets of at most
\  32 ids.  A persistent two-stack queue rotates one bucket per step, so no
\  operation scans or copies a corpus-proportional population.
\
\  A page retired by generation G becomes reusable only when both observed
\  atomic-root slots are nonzero and at least G.  Generation zero therefore
\  blocks reuse.  Descriptor and operation memory are entirely caller-owned.
\
\  By default G is the store's next physical generation and the fence the
\  smaller of the two slots' physical generations.  A caller whose root
\  carries its own generation can state both per transaction instead
\  (RECLAIM-TX-GENERATIONS!): the tag its retirements wait for and the
\  fence its two slots have reached, in its own space.  The state header
\  records which space its tags use, and a transaction in the other space
\  fails as a conflict.
\ =====================================================================

PROVIDED akashic-persist-reclaim

REQUIRE store.f

32 CONSTANT RECLAIM-MAX-BATCH
64 CONSTANT RECLAIM-RETIRED-MAX
128 CONSTANT RECLAIM-ALLOCATED-MAX
64 CONSTANT RECLAIM-DISCARD-MAX
128 CONSTANT RECLAIM-STATE-SIZE

\ Exact retirement-ledger effects for callers that budget a complete
\ transaction before beginning copy-on-write mutations.  STEP can retire one
\ consumed READY bucket and one maintenance source; one allocation can retire
\ one exhausted READY bucket; FINALIZE can consume at most four READY buckets
\ while materializing its bounded pending and discard metadata.
2 CONSTANT RECLAIM-STEP-RETIREMENT-MAX
1 CONSTANT RECLAIM-ALLOCATION-RETIREMENT-MAX
4 CONSTANT RECLAIM-FINALIZE-RETIREMENT-MAX

0x52434C4D53543031 CONSTANT _RECLAIM-STATE-MAGIC   \ "RCLMST01"
0x52434C4D42543031 CONSTANT _RECLAIM-BUCKET-MAGIC  \ "RCLMBT01"
0x52434C4D44453031 CONSTANT _RECLAIM-MAGIC         \ "RCLMDE01"
0x52434C4D574B3031 CONSTANT _RECLAIM-WORK-MAGIC    \ "RCLMWK01"

1 CONSTANT _RECLAIM-BUCKET-PENDING
2 CONSTANT _RECLAIM-BUCKET-READY

: _RECLAIM-DROP3  ( x1 x2 x3 -- ) 2DROP DROP ;
: _RECLAIM-DROP4  ( x1 x2 x3 x4 -- ) 2DROP 2DROP ;

: _RECLAIM-ADD?  ( nonnegative-a nonnegative-b -- sum flag )
    OVER 0< OVER 0< OR IF 2DROP 0 0 EXIT THEN
    2DUP + DUP 0< IF DROP 2DROP 0 0 EXIT THEN
    DUP 3 PICK U< IF DROP 2DROP 0 0 EXIT THEN
    >R 2DROP R> -1 ;

\ ---------------------------------------------------------------------
\ Persisted state header
\ ---------------------------------------------------------------------

  0 CONSTANT _RCS-MAGIC
  8 CONSTANT _RCS-IN-HEAD
 16 CONSTANT _RCS-OUT-HEAD
 24 CONSTANT _RCS-OUT-INDEX
 32 CONSTANT _RCS-ROTATE-SOURCE
 40 CONSTANT _RCS-ROTATE-BUILD
 48 CONSTANT _RCS-READY-HEAD
 56 CONSTANT _RCS-READY-INDEX
 64 CONSTANT _RCS-RETIRED-COUNT
 72 CONSTANT _RCS-REUSABLE-COUNT
 80 CONSTANT _RCS-ROTATING
 88 CONSTANT _RCS-SPACE
 96 CONSTANT _RCS-RESERVED

0 CONSTANT RECLAIM-SPACE-PHYSICAL
1 CONSTANT RECLAIM-SPACE-CALLER

: _RCS.MAGIC           ( state -- a ) _RCS-MAGIC + ;
: _RCS.IN-HEAD         ( state -- a ) _RCS-IN-HEAD + ;
: _RCS.OUT-HEAD        ( state -- a ) _RCS-OUT-HEAD + ;
: _RCS.OUT-INDEX       ( state -- a ) _RCS-OUT-INDEX + ;
: _RCS.ROTATE-SOURCE   ( state -- a ) _RCS-ROTATE-SOURCE + ;
: _RCS.ROTATE-BUILD    ( state -- a ) _RCS-ROTATE-BUILD + ;
: _RCS.READY-HEAD      ( state -- a ) _RCS-READY-HEAD + ;
: _RCS.READY-INDEX     ( state -- a ) _RCS-READY-INDEX + ;
: _RCS.RETIRED-COUNT   ( state -- a ) _RCS-RETIRED-COUNT + ;
: _RCS.REUSABLE-COUNT  ( state -- a ) _RCS-REUSABLE-COUNT + ;
: _RCS.ROTATING        ( state -- a ) _RCS-ROTATING + ;
: _RCS.SPACE           ( state -- a ) _RCS-SPACE + ;
: _RCS.RESERVED        ( state -- a ) _RCS-RESERVED + ;

: _RECLAIM-HEAD?  ( page-id|-1 -- flag ) -1 >= ;

: _RECLAIM-STATE-EMPTY  ( state -- )
    DUP RECLAIM-STATE-SIZE 0 FILL
    _RECLAIM-STATE-MAGIC OVER _RCS.MAGIC !
    -1 OVER _RCS.IN-HEAD !
    -1 OVER _RCS.OUT-HEAD !
    -1 OVER _RCS.ROTATE-SOURCE !
    -1 OVER _RCS.ROTATE-BUILD !
    -1 SWAP _RCS.READY-HEAD ! ;

: RECLAIM-STATE-VALID?  ( state-a state-u -- flag )
    RECLAIM-STATE-SIZE <> IF DROP 0 EXIT THEN
    DUP 0= IF DROP 0 EXIT THEN
    DUP RECLAIM-STATE-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP _RCS.MAGIC @ _RECLAIM-STATE-MAGIC <> IF DROP 0 EXIT THEN
    DUP _RCS.IN-HEAD @ _RECLAIM-HEAD? 0= IF DROP 0 EXIT THEN
    DUP _RCS.OUT-HEAD @ _RECLAIM-HEAD? 0= IF DROP 0 EXIT THEN
    DUP _RCS.ROTATE-SOURCE @ _RECLAIM-HEAD? 0= IF DROP 0 EXIT THEN
    DUP _RCS.ROTATE-BUILD @ _RECLAIM-HEAD? 0= IF DROP 0 EXIT THEN
    DUP _RCS.READY-HEAD @ _RECLAIM-HEAD? 0= IF DROP 0 EXIT THEN
    DUP _RCS.OUT-INDEX @ DUP 0< SWAP RECLAIM-MAX-BATCH >= OR IF
        DROP 0 EXIT
    THEN
    DUP _RCS.READY-INDEX @ DUP 0< SWAP RECLAIM-MAX-BATCH >= OR IF
        DROP 0 EXIT
    THEN
    DUP _RCS.RETIRED-COUNT @ 0< IF DROP 0 EXIT THEN
    DUP _RCS.REUSABLE-COUNT @ 0< IF DROP 0 EXIT THEN
    DUP _RCS.ROTATING @ DUP 0= SWAP -1 = OR 0= IF DROP 0 EXIT THEN
    DUP _RCS.OUT-HEAD @ -1 = IF
        DUP _RCS.OUT-INDEX @ IF DROP 0 EXIT THEN
    THEN
    DUP _RCS.READY-HEAD @ -1 = IF
        DUP _RCS.READY-INDEX @ IF DROP 0 EXIT THEN
        DUP _RCS.REUSABLE-COUNT @ IF DROP 0 EXIT THEN
    ELSE
        DUP _RCS.REUSABLE-COUNT @ 0> 0= IF DROP 0 EXIT THEN
    THEN
    DUP _RCS.ROTATING @ IF
        DUP _RCS.OUT-HEAD @ -1 <> IF DROP 0 EXIT THEN
        DUP _RCS.ROTATE-SOURCE @ 0< IF DROP 0 EXIT THEN
    ELSE
        DUP _RCS.ROTATE-SOURCE @ -1 <> IF DROP 0 EXIT THEN
        DUP _RCS.ROTATE-BUILD @ -1 <> IF DROP 0 EXIT THEN
    THEN
    DUP _RCS.SPACE @ DUP RECLAIM-SPACE-PHYSICAL =
        SWAP RECLAIM-SPACE-CALLER = OR 0= IF DROP 0 EXIT THEN
    _RCS.RESERVED 32 _PERSIST-ZERO? ;

: RECLAIM-STATE-INIT  ( state-a state-u -- status )
    RECLAIM-STATE-SIZE <> IF DROP PERSIST-S-INVALID EXIT THEN
    DUP 0= IF DROP PERSIST-S-INVALID EXIT THEN
    DUP RECLAIM-STATE-SIZE MSPAN-NONWRAPPING? 0= IF
        DROP PERSIST-S-INVALID EXIT
    THEN
    _RECLAIM-STATE-EMPTY PERSIST-S-OK ;

\ Compaction finalizers know the next shared authority generation before
\ publishing their application-root page.  Reclaim's serialized empty state
\ is intentionally generation-free; this entry point validates that exact
\ positive binding while producing the canonical empty state which
\ RECLAIM-OPEN will bind to the subsequently opened PSTORE generation.
: RECLAIM-EMPTY-STATE-FOR-GENERATION
  ( exact-generation state-a state-u -- status )
    2 PICK 0> 0= IF _RECLAIM-DROP3 PERSIST-S-INVALID EXIT THEN
    ROT DROP RECLAIM-STATE-INIT ;

\ ---------------------------------------------------------------------
\ Persistent bucket payload
\ ---------------------------------------------------------------------

  0 CONSTANT _RCB-MAGIC
  8 CONSTANT _RCB-KIND
 16 CONSTANT _RCB-GENERATION
 24 CONSTANT _RCB-COUNT
 32 CONSTANT _RCB-NEXT
 40 CONSTANT _RCB-NEXT-INDEX
 48 CONSTANT _RCB-RESERVED
 64 CONSTANT _RCB-ENTRIES
320 CONSTANT _RCB-TAIL

: _RCB.MAGIC       ( bucket -- a ) _RCB-MAGIC + ;
: _RCB.KIND        ( bucket -- a ) _RCB-KIND + ;
: _RCB.GENERATION  ( bucket -- a ) _RCB-GENERATION + ;
: _RCB.COUNT       ( bucket -- a ) _RCB-COUNT + ;
: _RCB.NEXT        ( bucket -- a ) _RCB-NEXT + ;
: _RCB.NEXT-INDEX  ( bucket -- a ) _RCB-NEXT-INDEX + ;
: _RCB.RESERVED    ( bucket -- a ) _RCB-RESERVED + ;
: _RCB.ENTRIES     ( bucket -- a ) _RCB-ENTRIES + ;
: _RCB.TAIL        ( bucket -- a ) _RCB-TAIL + ;
: _RCB.ENTRY       ( index bucket -- a ) _RCB.ENTRIES SWAP CELLS + ;

: _RECLAIM-BUCKET-VALID?  ( bucket proposed-count -- flag )
    DUP 0< IF 2DROP 0 EXIT THEN
    OVER 0= IF 2DROP 0 EXIT THEN
    OVER PERSIST-PAGE-PAYLOAD-SIZE MSPAN-NONWRAPPING? 0= IF
        2DROP 0 EXIT
    THEN
    OVER _RCB.MAGIC @ _RECLAIM-BUCKET-MAGIC <> IF 2DROP 0 EXIT THEN
    OVER _RCB.KIND @ DUP _RECLAIM-BUCKET-PENDING =
        SWAP _RECLAIM-BUCKET-READY = OR 0= IF 2DROP 0 EXIT THEN
    OVER _RCB.COUNT @ DUP 0> SWAP RECLAIM-MAX-BATCH <= AND 0= IF
        2DROP 0 EXIT
    THEN
    OVER _RCB.NEXT @ DUP -1 < IF DROP 2DROP 0 EXIT THEN
    DUP 0>= IF OVER >= IF 2DROP 0 EXIT THEN ELSE DROP THEN
    OVER _RCB.NEXT-INDEX @ DUP 0< SWAP RECLAIM-MAX-BATCH >= OR IF
        2DROP 0 EXIT
    THEN
    OVER _RCB.NEXT @ -1 = IF
        OVER _RCB.NEXT-INDEX @ IF 2DROP 0 EXIT THEN
    THEN
    OVER _RCB.KIND @ _RECLAIM-BUCKET-PENDING = IF
        OVER _RCB.GENERATION @ 0> 0= IF 2DROP 0 EXIT THEN
        OVER _RCB.NEXT-INDEX @ IF 2DROP 0 EXIT THEN
    ELSE
        OVER _RCB.GENERATION @ IF 2DROP 0 EXIT THEN
    THEN
    OVER _RCB.RESERVED 16 _PERSIST-ZERO? 0= IF 2DROP 0 EXIT THEN
    OVER _RCB.COUNT @ 0 ?DO
        I 2 PICK _RCB.ENTRY @ DUP 0< IF
            DROP 2DROP 0 UNLOOP EXIT
        THEN
        DUP 2 PICK >= IF DROP 2DROP 0 UNLOOP EXIT THEN
        I IF
            I 1- 3 PICK _RCB.ENTRY @ <= IF
                2DROP 0 UNLOOP EXIT
            THEN
        ELSE
            DROP
        THEN
    LOOP
    OVER _RCB.COUNT @ CELLS _RCB-ENTRIES +
    DUP >R 2 PICK + PERSIST-PAGE-PAYLOAD-SIZE R> - _PERSIST-ZERO?
    >R 2DROP R> ;

\ ---------------------------------------------------------------------
\ Runtime descriptor and operation workspace
\ ---------------------------------------------------------------------

0x52434C4D41553031 CONSTANT _RECLAIM-AUDIT-MAGIC  \ "RCLMAU01"

\ These audit header offsets are declared with the reclaim descriptor because
\ RECLAIM-VALID? must validate a live audit owner without recursively calling
\ the full audit-work validator.
  0 CONSTANT _RCA-MAGIC
  8 CONSTANT _RCA-SELF
 16 CONSTANT _RCA-BUSY
 64 CONSTANT _RCA-RECLAIM
792 CONSTANT _RCA-BUCKET
PERSIST-PAGE-PAYLOAD-SIZE _RCA-BUCKET + CONSTANT _RCA-ARENA-START
8 _RCA-ARENA-START + CONSTANT _RCA-ARENA-COUNT
8 _RCA-ARENA-COUNT + CONSTANT _RCA-CALLER-GENERATION
8 _RCA-CALLER-GENERATION + CONSTANT _RCA-CALLER-OLD-GENERATION
8 _RCA-CALLER-OLD-GENERATION + CONSTANT RECLAIM-AUDIT-WORK-SIZE

  0 CONSTANT _RCL-MAGIC
  8 CONSTANT _RCL-SELF
 16 CONSTANT _RCL-STORE
 24 CONSTANT _RCL-GENERATION
 32 CONSTANT _RCL-STATUS
 40 CONSTANT _RCL-ACTIVE-WORK
 48 CONSTANT _RCL-STATE
RECLAIM-STATE-SIZE _RCL-STATE + CONSTANT _RCL-AUDITED-GENERATION
8 _RCL-AUDITED-GENERATION + CONSTANT _RCL-AUDIT-WORK
8 _RCL-AUDIT-WORK + CONSTANT RECLAIM-SIZE

: _RCL.MAGIC       ( reclaim -- a ) _RCL-MAGIC + ;
: _RCL.SELF        ( reclaim -- a ) _RCL-SELF + ;
: _RCL.STORE       ( reclaim -- a ) _RCL-STORE + ;
: _RCL.GENERATION  ( reclaim -- a ) _RCL-GENERATION + ;
: _RCL.STATUS      ( reclaim -- a ) _RCL-STATUS + ;
: _RCL.ACTIVE-WORK ( reclaim -- a ) _RCL-ACTIVE-WORK + ;
: _RCL.STATE       ( reclaim -- state ) _RCL-STATE + ;
: _RCL.AUDITED-GENERATION  ( reclaim -- a ) _RCL-AUDITED-GENERATION + ;
: _RCL.AUDIT-WORK  ( reclaim -- a ) _RCL-AUDIT-WORK + ;

  0 CONSTANT _RCW-MAGIC
  8 CONSTANT _RCW-SELF
 16 CONSTANT _RCW-ACTIVE
 24 CONSTANT _RCW-FINALIZED
 32 CONSTANT _RCW-RECLAIM
 40 CONSTANT _RCW-STORE
 48 CONSTANT _RCW-PSTORE-WORK
 56 CONSTANT _RCW-STATUS
 64 CONSTANT _RCW-NEXT-GENERATION
 72 CONSTANT _RCW-RESULT
 80 CONSTANT _RCW-TEMP
 88 CONSTANT _RCW-STAGED-COUNT
 96 CONSTANT _RCW-REQUESTED
104 CONSTANT _RCW-BASE-PAGE-COUNT
112 CONSTANT _RCW-ALLOCATED-COUNT
120 CONSTANT _RCW-SOURCE
128 CONSTANT _RCW-MOVED
136 CONSTANT _RCW-DISCARD-COUNT
144 CONSTANT _RCW-PENDING-META
160 CONSTANT _RCW-DISCARD-META
176 CONSTANT _RCW-STATE
304 CONSTANT _RCW-STAGED
816 CONSTANT _RCW-ALLOCATED
1840 CONSTANT _RCW-DISCARDED
2352 CONSTANT _RCW-MOVE
2608 CONSTANT _RCW-BUCKET
6640 CONSTANT _RCW-OUTPUT
PERSIST-PAGE-PAYLOAD-SIZE _RCW-OUTPUT + CONSTANT _RCW-SAVED-STATE
RECLAIM-STATE-SIZE _RCW-SAVED-STATE + CONSTANT _RCW-TAG
8 _RCW-TAG + CONSTANT _RCW-FENCE
8 _RCW-FENCE + CONSTANT _RCW-CALLER
8 _RCW-CALLER + CONSTANT _RCW-FLOOR
8 _RCW-FLOOR + CONSTANT _RCW-REFILL
8 _RCW-REFILL + CONSTANT RECLAIM-WORK-SIZE

: _RCW.MAGIC            ( work -- a ) _RCW-MAGIC + ;
: _RCW.SELF             ( work -- a ) _RCW-SELF + ;
: _RCW.ACTIVE           ( work -- a ) _RCW-ACTIVE + ;
: _RCW.FINALIZED        ( work -- a ) _RCW-FINALIZED + ;
: _RCW.RECLAIM          ( work -- a ) _RCW-RECLAIM + ;
: _RCW.STORE            ( work -- a ) _RCW-STORE + ;
: _RCW.PSTORE-WORK      ( work -- a ) _RCW-PSTORE-WORK + ;
: _RCW.STATUS           ( work -- a ) _RCW-STATUS + ;
: _RCW.NEXT-GENERATION  ( work -- a ) _RCW-NEXT-GENERATION + ;
: _RCW.TAG              ( work -- a ) _RCW-TAG + ;
: _RCW.FENCE            ( work -- a ) _RCW-FENCE + ;
: _RCW.CALLER           ( work -- a ) _RCW-CALLER + ;
: _RCW.FLOOR            ( work -- a ) _RCW-FLOOR + ;
: _RCW.REFILL           ( work -- a ) _RCW-REFILL + ;

\ The generation this transaction's retirements wait for.
: _RCW-TAG@  ( work -- generation )
    DUP _RCW.CALLER @ IF _RCW.TAG @ ELSE _RCW.NEXT-GENERATION @ THEN ;
: _RCW.RESULT           ( work -- a ) _RCW-RESULT + ;
: _RCW.TEMP             ( work -- a ) _RCW-TEMP + ;
: _RCW.STAGED-COUNT     ( work -- a ) _RCW-STAGED-COUNT + ;
: _RCW.REQUESTED        ( work -- a ) _RCW-REQUESTED + ;
: _RCW.BASE-PAGE-COUNT  ( work -- a ) _RCW-BASE-PAGE-COUNT + ;
: _RCW.ALLOCATED-COUNT  ( work -- a ) _RCW-ALLOCATED-COUNT + ;
: _RCW.SOURCE           ( work -- a ) _RCW-SOURCE + ;
: _RCW.MOVED            ( work -- a ) _RCW-MOVED + ;
: _RCW.DISCARD-COUNT    ( work -- a ) _RCW-DISCARD-COUNT + ;
: _RCW.PENDING-META     ( work -- entries ) _RCW-PENDING-META + ;
: _RCW.DISCARD-META     ( work -- entries ) _RCW-DISCARD-META + ;
: _RCW.STATE            ( work -- state ) _RCW-STATE + ;
: _RCW.STAGED           ( work -- entries ) _RCW-STAGED + ;
: _RCW.ALLOCATED        ( work -- entries ) _RCW-ALLOCATED + ;
: _RCW.DISCARDED        ( work -- entries ) _RCW-DISCARDED + ;
: _RCW.MOVE             ( work -- entries ) _RCW-MOVE + ;
: _RCW.BUCKET           ( work -- payload ) _RCW-BUCKET + ;
: _RCW.OUTPUT           ( work -- payload ) _RCW-OUTPUT + ;
: _RCW.SAVED-STATE      ( work -- state ) _RCW-SAVED-STATE + ;
: _RCW.STAGED-ENTRY     ( index work -- a ) _RCW.STAGED SWAP CELLS + ;
: _RCW.ALLOCATED-ENTRY  ( index work -- a ) _RCW.ALLOCATED SWAP CELLS + ;
: _RCW.DISCARDED-ENTRY  ( index work -- a ) _RCW.DISCARDED SWAP CELLS + ;
: _RCW.MOVE-ENTRY       ( index work -- a ) _RCW.MOVE SWAP CELLS + ;
: _RCW.PENDING-META-ENTRY  ( index work -- a ) _RCW.PENDING-META SWAP CELLS + ;
: _RCW.DISCARD-META-ENTRY  ( index work -- a ) _RCW.DISCARD-META SWAP CELLS + ;

: _RCL-AUDIT-OWNER-VALID?  ( reclaim audit-work -- flag )
    DUP RECLAIM-AUDIT-WORK-SIZE MSPAN-NONWRAPPING? 0= IF
        2DROP 0 EXIT
    THEN
    DUP RECLAIM-AUDIT-WORK-SIZE 3 PICK RECLAIM-SIZE
        MSPAN-OVERLAP? IF
        2DROP 0 EXIT
    THEN
    DUP _RCA-MAGIC + @ _RECLAIM-AUDIT-MAGIC <> IF
        2DROP 0 EXIT
    THEN
    DUP _RCA-SELF + @ OVER <> IF 2DROP 0 EXIT THEN
    DUP _RCA-BUSY + @ -1 <> IF 2DROP 0 EXIT THEN
    DUP _RCA-RECLAIM + @ 2 PICK <> IF 2DROP 0 EXIT THEN
    2DROP -1 ;

: RECLAIM-VALID?  ( reclaim -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP RECLAIM-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP _RCL.MAGIC @ _RECLAIM-MAGIC <> IF DROP 0 EXIT THEN
    DUP _RCL.SELF @ OVER <> IF DROP 0 EXIT THEN
    DUP _RCL.STATUS @ PERSIST-STATUS? 0= IF DROP 0 EXIT THEN
    DUP _RCL.STATE RECLAIM-STATE-SIZE RECLAIM-STATE-VALID? 0= IF
        DROP 0 EXIT
    THEN
    DUP _RCL.GENERATION @ 0< IF DROP 0 EXIT THEN
    DUP _RCL.AUDITED-GENERATION @ DUP 0< IF
        2DROP 0 EXIT
    THEN
    OVER _RCL.GENERATION @ > IF DROP 0 EXIT THEN
    DUP _RCL.STORE @ ?DUP IF
        PSTORE-VALID? 0= IF DROP 0 EXIT THEN
    ELSE
        DUP _RCL.GENERATION @ IF DROP 0 EXIT THEN
        DUP _RCL.AUDITED-GENERATION @ IF DROP 0 EXIT THEN
    THEN
    DUP _RCL.ACTIVE-WORK @ 0<>
    OVER _RCL.AUDIT-WORK @ 0<> AND IF
        DROP 0 EXIT
    THEN
    DUP _RCL.ACTIVE-WORK @ ?DUP IF
        DUP RECLAIM-WORK-SIZE MSPAN-NONWRAPPING? 0= IF
            2DROP 0 EXIT
        THEN
        DUP _RCW.MAGIC @ _RECLAIM-WORK-MAGIC <> IF 2DROP 0 EXIT THEN
        DUP _RCW.SELF @ OVER <> IF 2DROP 0 EXIT THEN
        DUP _RCW.ACTIVE @ -1 <> IF 2DROP 0 EXIT THEN
        DUP _RCW.RECLAIM @ 2 PICK <> IF 2DROP 0 EXIT THEN
        DROP
    THEN
    DUP _RCL.AUDIT-WORK @ ?DUP IF
        2DUP _RCL-AUDIT-OWNER-VALID? 0= IF 2DROP 0 EXIT THEN
        DROP
    THEN
    DROP -1 ;

: RECLAIM-WORK-VALID?  ( work -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP RECLAIM-WORK-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    DUP _RCW.MAGIC @ _RECLAIM-WORK-MAGIC <> IF DROP 0 EXIT THEN
    DUP _RCW.SELF @ OVER <> IF DROP 0 EXIT THEN
    DUP _RCW.ACTIVE @ DUP 0= SWAP -1 = OR 0= IF DROP 0 EXIT THEN
    DUP _RCW.FINALIZED @ DUP 0= SWAP -1 = OR 0= IF DROP 0 EXIT THEN
    DUP _RCW.STATUS @ PERSIST-STATUS? 0= IF DROP 0 EXIT THEN
    DUP _RCW.STAGED-COUNT @ DUP 0< SWAP RECLAIM-RETIRED-MAX > OR IF
        DROP 0 EXIT
    THEN
    DUP _RCW.ALLOCATED-COUNT @ DUP 0< SWAP RECLAIM-ALLOCATED-MAX > OR IF
        DROP 0 EXIT
    THEN
    DUP _RCW.DISCARD-COUNT @ DUP 0< SWAP RECLAIM-DISCARD-MAX > OR IF
        DROP 0 EXIT
    THEN
    DUP _RCW.ACTIVE @ IF
        DUP _RCW.RECLAIM @ DUP RECLAIM-VALID? 0= IF 2DROP 0 EXIT THEN DROP
        DUP _RCW.STORE @ DUP PSTORE-VALID? 0= IF 2DROP 0 EXIT THEN DROP
        DUP _RCW.PSTORE-WORK @ DUP PSTORE-WORK-VALID? 0= IF
            2DROP 0 EXIT
        THEN DROP
        DUP _RCW.STATE RECLAIM-STATE-SIZE RECLAIM-STATE-VALID? 0= IF
            DROP 0 EXIT
        THEN
        DUP _RCW.NEXT-GENERATION @ 0> 0= IF DROP 0 EXIT THEN
        DUP _RCW.BASE-PAGE-COUNT @ 0< IF DROP 0 EXIT THEN
    THEN
    DROP -1 ;

: RECLAIM-INIT  ( reclaim -- status )
    DUP 0= IF DROP PERSIST-S-INVALID EXIT THEN
    DUP RECLAIM-SIZE MSPAN-NONWRAPPING? 0= IF
        DROP PERSIST-S-INVALID EXIT
    THEN
    DUP RECLAIM-SIZE 0 FILL
    _RECLAIM-MAGIC OVER _RCL.MAGIC !
    DUP OVER _RCL.SELF !
    PERSIST-S-OK OVER _RCL.STATUS !
    _RCL.STATE _RECLAIM-STATE-EMPTY
    PERSIST-S-OK ;

: RECLAIM-WORK-INIT  ( work -- status )
    DUP 0= IF DROP PERSIST-S-INVALID EXIT THEN
    DUP RECLAIM-WORK-SIZE MSPAN-NONWRAPPING? 0= IF
        DROP PERSIST-S-INVALID EXIT
    THEN
    DUP RECLAIM-WORK-SIZE 0 FILL
    _RECLAIM-WORK-MAGIC OVER _RCW.MAGIC !
    DUP OVER _RCW.SELF !
    PERSIST-S-INVALID SWAP _RCW.STATUS !
    PERSIST-S-OK ;

: _RECLAIM-STATE-BOUNDS?  ( state proposed-count -- flag )
    >R
    DUP _RCS.IN-HEAD @ DUP 0>= IF R@ >= IF DROP R> DROP 0 EXIT THEN ELSE DROP THEN
    DUP _RCS.OUT-HEAD @ DUP 0>= IF R@ >= IF DROP R> DROP 0 EXIT THEN ELSE DROP THEN
    DUP _RCS.ROTATE-SOURCE @ DUP 0>= IF
        R@ >= IF DROP R> DROP 0 EXIT THEN
    ELSE DROP THEN
    DUP _RCS.ROTATE-BUILD @ DUP 0>= IF
        R@ >= IF DROP R> DROP 0 EXIT THEN
    ELSE DROP THEN
    _RCS.READY-HEAD @ DUP 0>= IF R@ < ELSE DROP -1 THEN
    R> DROP ;

: _RECLAIM-STATE-CANONICAL-EMPTY?  ( state -- flag )
    DUP _RCS.MAGIC @ _RECLAIM-STATE-MAGIC =
    OVER _RCS.IN-HEAD @ -1 = AND
    OVER _RCS.OUT-HEAD @ -1 = AND
    OVER _RCS.OUT-INDEX @ 0= AND
    OVER _RCS.ROTATE-SOURCE @ -1 = AND
    OVER _RCS.ROTATE-BUILD @ -1 = AND
    OVER _RCS.READY-HEAD @ -1 = AND
    OVER _RCS.READY-INDEX @ 0= AND
    OVER _RCS.RETIRED-COUNT @ 0= AND
    OVER _RCS.REUSABLE-COUNT @ 0= AND
    OVER _RCS.ROTATING @ 0= AND
    OVER _RCS.SPACE @ DUP RECLAIM-SPACE-PHYSICAL =
        SWAP RECLAIM-SPACE-CALLER = OR AND
    SWAP _RCS.RESERVED 32 _PERSIST-ZERO? AND ;

: RECLAIM-OPEN  ( state-a state-u store reclaim -- status )
    >R
    R@ RECLAIM-VALID? 0= IF _RECLAIM-DROP3 R> DROP PERSIST-S-INVALID EXIT THEN
    R@ _RCL.ACTIVE-WORK @
    R@ _RCL.AUDIT-WORK @ OR IF
        _RECLAIM-DROP3 R> DROP PERSIST-S-BUSY EXIT
    THEN
    DUP PSTORE-VALID? 0= IF _RECLAIM-DROP3 R> DROP PERSIST-S-INVALID EXIT THEN
    2 PICK 2 PICK RECLAIM-STATE-VALID? 0= IF
        _RECLAIM-DROP3 R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    DUP PSTORE-CURRENT-ROOT@ PROOTV.PAGE-COUNT @
        3 PICK SWAP _RECLAIM-STATE-BOUNDS? 0= IF
        _RECLAIM-DROP3 R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    2 PICK 2 PICK R@ RECLAIM-SIZE MSPAN-OVERLAP? IF
        _RECLAIM-DROP3 R> DROP PERSIST-S-INVALID EXIT
    THEN
    2 PICK 2 PICK 2 PICK PSTORE-SPAN-DISJOINT? 0= IF
        _RECLAIM-DROP3 R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ RECLAIM-SIZE 2 PICK PSTORE-SPAN-DISJOINT? 0= IF
        _RECLAIM-DROP3 R> DROP PERSIST-S-INVALID EXIT
    THEN
    2 PICK R@ _RCL.STATE RECLAIM-STATE-SIZE MOVE
    DUP R@ _RCL.STORE !
    DUP PSTORE-GENERATION@ R@ _RCL.GENERATION !
    0 R@ _RCL.AUDITED-GENERATION !
    PERSIST-S-OK R@ _RCL.STATUS !
    _RECLAIM-DROP3 R> DROP PERSIST-S-OK ;

: RECLAIM-STORE@  ( reclaim -- store|0 )
    DUP RECLAIM-VALID? IF _RCL.STORE @ ELSE DROP 0 THEN ;

: RECLAIM-GENERATION@  ( reclaim -- generation|-1 )
    DUP RECLAIM-VALID? IF _RCL.GENERATION @ ELSE DROP -1 THEN ;

: RECLAIM-AUDITED-GENERATION@  ( reclaim -- generation|-1 )
    DUP RECLAIM-VALID? IF
        _RCL.AUDITED-GENERATION @
    ELSE
        DROP -1
    THEN ;

: RECLAIM-RETIRED-COUNT@  ( reclaim -- count|-1 )
    DUP RECLAIM-VALID? IF _RCL.STATE _RCS.RETIRED-COUNT @ ELSE DROP -1 THEN ;

: RECLAIM-WORK-REUSABLE@  ( reclaim-work -- count|-1 )
    DUP RECLAIM-WORK-VALID? IF _RCW.STATE _RCS.REUSABLE-COUNT @ ELSE DROP -1 THEN ;

\ The reusable pages this transaction's allocation leaves alone.
: RECLAIM-WORK-FLOOR@  ( reclaim-work -- count|-1 )
    DUP RECLAIM-WORK-VALID? IF _RCW.FLOOR @ ELSE DROP -1 THEN ;

\ The reusable pages this transaction's steps promote for later ones.
: RECLAIM-WORK-REFILL@  ( reclaim-work -- count|-1 )
    DUP RECLAIM-WORK-VALID? IF _RCW.REFILL @ ELSE DROP -1 THEN ;

\ Whether this transaction's next step would rotate pending buckets into
\ the queue promotion takes from, which no bucket waits in yet: pending
\ buckets wait, or a rotation is under way.  Promotion takes only from that
\ queue, so pages a fence has passed become reusable only after it.
: RECLAIM-ROTATION-DUE?  ( reclaim-work -- flag )
    DUP RECLAIM-WORK-VALID? 0= IF DROP 0 EXIT THEN
    _RCW.STATE
    DUP _RCS.OUT-HEAD @ -1 <> IF DROP 0 EXIT THEN
    DUP _RCS.ROTATING @ IF DROP -1 EXIT THEN
    _RCS.IN-HEAD @ -1 <> ;

: RECLAIM-REUSABLE-COUNT@  ( reclaim -- count|-1 )
    DUP RECLAIM-VALID? IF _RCL.STATE _RCS.REUSABLE-COUNT @ ELSE DROP -1 THEN ;

\ ---------------------------------------------------------------------
\ Complete cold-authority audit
\ ---------------------------------------------------------------------
\ The audit is deliberately caller-owned and transient.  One byte classifies
\ each physical page of the largest valid root-slot snapshot.  When both
\ slots name the same data bank, old-slot marks remain in the map while the
\ current slot is audited so fallback-live overlap can be checked exactly.
\ A slot in another bank is audited and classified independently, after
\ which the same map is cleared and reused for the current bank.

  1 CONSTANT _RCA-M-OLD-APP
  2 CONSTANT _RCA-M-OLD-META
  4 CONSTANT _RCA-M-OLD-PENDING
  8 CONSTANT _RCA-M-OLD-READY
 16 CONSTANT _RCA-M-CURRENT-APP
 32 CONSTANT _RCA-M-CURRENT-META
 64 CONSTANT _RCA-M-CURRENT-PENDING
128 CONSTANT _RCA-M-CURRENT-READY
 15 CONSTANT _RCA-M-OLD
240 CONSTANT _RCA-M-CURRENT
  3 CONSTANT _RCA-M-OLD-LIVE

1 CONSTANT _RCA-PHASE-OLD
2 CONSTANT _RCA-PHASE-CURRENT

0 CONSTANT _RCA-ORDER-NONE
1 CONSTANT _RCA-ORDER-DESCENDING
2 CONSTANT _RCA-ORDER-ASCENDING

 24 CONSTANT _RCA-STATUS
 32 CONSTANT _RCA-MAP
 40 CONSTANT _RCA-MAP-U
 48 CONSTANT _RCA-ENUMERATOR-XT
 56 CONSTANT _RCA-ENUMERATOR-CONTEXT
 72 CONSTANT _RCA-STORE
 80 CONSTANT _RCA-PSTORE-WORK
 88 CONSTANT _RCA-CALLBACK-STATUS
 96 CONSTANT _RCA-PHASE
104 CONSTANT _RCA-SLOT-GENERATION
112 CONSTANT _RCA-SLOT
120 CONSTANT _RCA-SLOT-PAGE-COUNT
128 CONSTANT _RCA-SLOT-BANK
136 CONSTANT _RCA-ROOT-SUBMITTED
144 CONSTANT _RCA-STATE-SUBMITTED
152 CONSTANT _RCA-COMPLETE
160 CONSTANT _RCA-OLD-GENERATION
168 CONSTANT _RCA-OLD-SAME-BANK
176 CONSTANT _RCA-CURRENT-PAGE-COUNT
184 CONSTANT _RCA-CURRENT-BANK
192 CONSTANT _RCA-MAX-PAGE-COUNT
200 CONSTANT _RCA-VALID-A
208 CONSTANT _RCA-VALID-B
216 CONSTANT _RCA-GENERATION-A
224 CONSTANT _RCA-GENERATION-B
232 CONSTANT _RCA-CURRENT-SLOT
240 CONSTANT _RCA-OLD-SLOT
248 CONSTANT _RCA-CHAIN-HEAD
256 CONSTANT _RCA-CHAIN-INDEX
264 CONSTANT _RCA-CHAIN-KIND
272 CONSTANT _RCA-CHAIN-MARK
280 CONSTANT _RCA-CHAIN-ORDER
288 CONSTANT _RCA-CHAIN-COUNT
296 CONSTANT _RCA-CHAIN-FIRST
304 CONSTANT _RCA-CHAIN-LAST
312 CONSTANT _RCA-CHAIN-PREV
320 CONSTANT _RCA-CHAIN-SEEN
328 CONSTANT _RCA-RETIRED-SUM
336 CONSTANT _RCA-REUSABLE-SUM
344 CONSTANT _RCA-BOUNDARY-A
352 CONSTANT _RCA-BOUNDARY-B
360 CONSTANT _RCA-BOUNDARY-A-SEEN
368 CONSTANT _RCA-BOUNDARY-B-SEEN
376 CONSTANT _RCA-STATE
504 CONSTANT _RCA-ROOT-A
600 CONSTANT _RCA-ROOT-B
696 CONSTANT _RCA-SLOT-ROOT
: _RCA.MAGIC             ( work -- a ) _RCA-MAGIC + ;
: _RCA.SELF              ( work -- a ) _RCA-SELF + ;
: _RCA.BUSY              ( work -- a ) _RCA-BUSY + ;
: _RCA.STATUS            ( work -- a ) _RCA-STATUS + ;
: _RCA.MAP               ( work -- a ) _RCA-MAP + ;
: _RCA.MAP-U             ( work -- a ) _RCA-MAP-U + ;
: _RCA.ENUMERATOR-XT     ( work -- a ) _RCA-ENUMERATOR-XT + ;
: _RCA.ENUMERATOR-CTX    ( work -- a ) _RCA-ENUMERATOR-CONTEXT + ;
: _RCA.RECLAIM           ( work -- a ) _RCA-RECLAIM + ;
: _RCA.STORE             ( work -- a ) _RCA-STORE + ;
: _RCA.PSTORE-WORK       ( work -- a ) _RCA-PSTORE-WORK + ;
: _RCA.CALLBACK-STATUS   ( work -- a ) _RCA-CALLBACK-STATUS + ;
: _RCA.PHASE             ( work -- a ) _RCA-PHASE + ;
: _RCA.SLOT-GENERATION   ( work -- a ) _RCA-SLOT-GENERATION + ;
: _RCA.SLOT              ( work -- a ) _RCA-SLOT + ;
: _RCA.SLOT-PAGE-COUNT   ( work -- a ) _RCA-SLOT-PAGE-COUNT + ;
: _RCA.SLOT-BANK         ( work -- a ) _RCA-SLOT-BANK + ;
: _RCA.ROOT-SUBMITTED    ( work -- a ) _RCA-ROOT-SUBMITTED + ;
: _RCA.STATE-SUBMITTED   ( work -- a ) _RCA-STATE-SUBMITTED + ;
: _RCA.COMPLETE          ( work -- a ) _RCA-COMPLETE + ;
: _RCA.OLD-GENERATION    ( work -- a ) _RCA-OLD-GENERATION + ;
: _RCA.OLD-SAME-BANK     ( work -- a ) _RCA-OLD-SAME-BANK + ;
: _RCA.CURRENT-PAGE-COUNT ( work -- a ) _RCA-CURRENT-PAGE-COUNT + ;
: _RCA.CURRENT-BANK      ( work -- a ) _RCA-CURRENT-BANK + ;
: _RCA.MAX-PAGE-COUNT    ( work -- a ) _RCA-MAX-PAGE-COUNT + ;
: _RCA.VALID-A           ( work -- a ) _RCA-VALID-A + ;
: _RCA.VALID-B           ( work -- a ) _RCA-VALID-B + ;
: _RCA.GENERATION-A      ( work -- a ) _RCA-GENERATION-A + ;
: _RCA.GENERATION-B      ( work -- a ) _RCA-GENERATION-B + ;
: _RCA.CURRENT-SLOT      ( work -- a ) _RCA-CURRENT-SLOT + ;
: _RCA.OLD-SLOT          ( work -- a ) _RCA-OLD-SLOT + ;
: _RCA.CHAIN-HEAD        ( work -- a ) _RCA-CHAIN-HEAD + ;
: _RCA.CHAIN-INDEX       ( work -- a ) _RCA-CHAIN-INDEX + ;
: _RCA.CHAIN-KIND        ( work -- a ) _RCA-CHAIN-KIND + ;
: _RCA.CHAIN-MARK        ( work -- a ) _RCA-CHAIN-MARK + ;
: _RCA.CHAIN-ORDER       ( work -- a ) _RCA-CHAIN-ORDER + ;
: _RCA.CHAIN-COUNT       ( work -- a ) _RCA-CHAIN-COUNT + ;
: _RCA.CHAIN-FIRST       ( work -- a ) _RCA-CHAIN-FIRST + ;
: _RCA.CHAIN-LAST        ( work -- a ) _RCA-CHAIN-LAST + ;
: _RCA.CHAIN-PREV        ( work -- a ) _RCA-CHAIN-PREV + ;
: _RCA.CHAIN-SEEN        ( work -- a ) _RCA-CHAIN-SEEN + ;
: _RCA.RETIRED-SUM       ( work -- a ) _RCA-RETIRED-SUM + ;
: _RCA.REUSABLE-SUM      ( work -- a ) _RCA-REUSABLE-SUM + ;
: _RCA.BOUNDARY-A        ( work -- a ) _RCA-BOUNDARY-A + ;
: _RCA.BOUNDARY-B        ( work -- a ) _RCA-BOUNDARY-B + ;
: _RCA.BOUNDARY-A-SEEN   ( work -- a ) _RCA-BOUNDARY-A-SEEN + ;
: _RCA.BOUNDARY-B-SEEN   ( work -- a ) _RCA-BOUNDARY-B-SEEN + ;
: _RCA.STATE             ( work -- state ) _RCA-STATE + ;
: _RCA.ROOT-A            ( work -- root ) _RCA-ROOT-A + ;
: _RCA.ROOT-B            ( work -- root ) _RCA-ROOT-B + ;
: _RCA.SLOT-ROOT         ( work -- root ) _RCA-SLOT-ROOT + ;
: _RCA.BUCKET            ( work -- payload ) _RCA-BUCKET + ;
: _RCA.ARENA-START       ( work -- a ) _RCA-ARENA-START + ;
: _RCA.ARENA-COUNT       ( work -- a ) _RCA-ARENA-COUNT + ;
: _RCA.CALLER-GENERATION ( work -- a ) _RCA-CALLER-GENERATION + ;
: _RCA.CALLER-OLD-GENERATION ( work -- a ) _RCA-CALLER-OLD-GENERATION + ;

\ Whether the submitted state's tags are in the caller's space.
: _RCA-CALLER-SPACE?  ( work -- flag )
    _RCA.STATE _RCS.SPACE @ RECLAIM-SPACE-CALLER = ;

\ The largest tag a pending bucket in the audited slot's state may carry: its
\ generation in the physical space; one past its caller generation in the
\ caller's space, whose commits tag their retirements with the generation
\ they lead to.  An unstated caller generation fails the bucket.
: _RCA-TAG-LIMIT  ( work -- generation )
    DUP _RCA-CALLER-SPACE? IF
        _RCA.CALLER-GENERATION @ DUP 0< IF EXIT THEN 1+ EXIT
    THEN
    _RCA.SLOT-GENERATION @ ;

\ Pending tags above this may still be named by the old slot.
: _RCA-OLD-TAG-FLOOR  ( work -- generation )
    DUP _RCA-CALLER-SPACE? IF
        _RCA.CALLER-OLD-GENERATION @
        DUP 0< IF DROP PERSIST-MAX-SIGNED THEN EXIT
    THEN
    _RCA.OLD-GENERATION @ ;

: _RCA-ARENA-BOUNDS?  ( first-page page-count audit-work -- flag )
    >R
    OVER 0< OVER 0< OR IF 2DROP R> DROP 0 EXIT THEN
    OVER R@ _RCA.SLOT-PAGE-COUNT @ > IF
        2DROP R> DROP 0 EXIT
    THEN
    R@ _RCA.SLOT-PAGE-COUNT @ 2 PICK -
    ROT DROP <=
    R> DROP ;

: _RECLAIM-STATUS?  ( status -- flag ) PERSIST-STATUS? ;

: RECLAIM-AUDIT-MAP-BYTES?  ( page-count -- bytes status )
    DUP 0< IF DROP 0 PERSIST-S-INVALID EXIT THEN
    PERSIST-S-OK ;

: RECLAIM-AUDIT-WORK-VALID?  ( work -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP RECLAIM-AUDIT-WORK-SIZE MSPAN-NONWRAPPING? 0= IF
        DROP 0 EXIT
    THEN
    DUP _RCA.MAGIC @ _RECLAIM-AUDIT-MAGIC <> IF DROP 0 EXIT THEN
    DUP _RCA.SELF @ OVER <> IF DROP 0 EXIT THEN
    DUP _RCA.BUSY @ DUP 0= SWAP -1 = OR 0= IF DROP 0 EXIT THEN
    DUP _RCA.STATUS @ _RECLAIM-STATUS? 0= IF DROP 0 EXIT THEN
    DUP _RCA.BUSY @ IF
        DUP _RCA.MAP-U @ 0< IF DROP 0 EXIT THEN
        DUP _RCA.MAP-U @ IF
            DUP _RCA.MAP @ 0= IF DROP 0 EXIT THEN
            DUP _RCA.MAP @ OVER _RCA.MAP-U @
                MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
        THEN
        DUP _RCA.ENUMERATOR-XT @ 0= IF DROP 0 EXIT THEN
        DUP _RCA.RECLAIM @ RECLAIM-VALID? 0= IF DROP 0 EXIT THEN
        DUP _RCA.STORE @ PSTORE-VALID? 0= IF DROP 0 EXIT THEN
        DUP _RCA.PSTORE-WORK @ PSTORE-WORK-VALID? 0= IF
            DROP 0 EXIT
        THEN
        DUP _RCA.PHASE @ DUP 0=
        SWAP DUP _RCA-PHASE-OLD =
        SWAP _RCA-PHASE-CURRENT = OR OR 0= IF DROP 0 EXIT THEN
        DUP _RCA.ARENA-START @ DUP -1 < IF 2DROP 0 EXIT THEN
        DUP -1 = IF
            DROP
            DUP _RCA.ARENA-COUNT @ IF DROP 0 EXIT THEN
        ELSE
            DROP
            DUP _RCA.ARENA-START @
            OVER _RCA.ARENA-COUNT @
            2 PICK _RCA-ARENA-BOUNDS? 0= IF DROP 0 EXIT THEN
        THEN
    THEN
    DROP -1 ;

: RECLAIM-AUDIT-WORK-INIT  ( work -- status )
    DUP 0= IF DROP PERSIST-S-INVALID EXIT THEN
    DUP RECLAIM-AUDIT-WORK-SIZE MSPAN-NONWRAPPING? 0= IF
        DROP PERSIST-S-INVALID EXIT
    THEN
    DUP RECLAIM-AUDIT-WORK-SIZE 0 FILL
    _RECLAIM-AUDIT-MAGIC OVER _RCA.MAGIC !
    DUP OVER _RCA.SELF !
    -1 OVER _RCA.ARENA-START !
    PERSIST-S-INVALID SWAP _RCA.STATUS !
    PERSIST-S-OK ;

: _RCA-CLEAR-MAP  ( work -- )
    DUP _RCA.MAP @ SWAP _RCA.MAP-U @ 0 FILL ;

: _RCA-PHASE-APP-MARK  ( work -- mark )
    _RCA.PHASE @ _RCA-PHASE-OLD = IF
        _RCA-M-OLD-APP
    ELSE
        _RCA-M-CURRENT-APP
    THEN ;

: _RCA-PHASE-META-MARK  ( work -- mark )
    _RCA.PHASE @ _RCA-PHASE-OLD = IF
        _RCA-M-OLD-META
    ELSE
        _RCA-M-CURRENT-META
    THEN ;

: _RCA-PHASE-PENDING-MARK  ( work -- mark )
    _RCA.PHASE @ _RCA-PHASE-OLD = IF
        _RCA-M-OLD-PENDING
    ELSE
        _RCA-M-CURRENT-PENDING
    THEN ;

: _RCA-PHASE-READY-MARK  ( work -- mark )
    _RCA.PHASE @ _RCA-PHASE-OLD = IF
        _RCA-M-OLD-READY
    ELSE
        _RCA-M-CURRENT-READY
    THEN ;

: _RCA-PHASE-MASK  ( work -- mask )
    _RCA.PHASE @ _RCA-PHASE-OLD = IF
        _RCA-M-OLD
    ELSE
        _RCA-M-CURRENT
    THEN ;

: _RCA-CURRENT-CROSS?  ( existing new-mark work -- flag )
    >R
    R@ _RCA.PHASE @ _RCA-PHASE-OLD = IF
        2DROP R> DROP -1 EXIT
    THEN
    OVER _RCA-M-OLD-LIVE AND 0= IF
        2DROP R> DROP -1 EXIT
    THEN
    DUP _RCA-M-CURRENT-APP = IF
        DROP _RCA-M-OLD-META AND 0= R> DROP EXIT
    THEN
    DUP _RCA-M-CURRENT-META = IF
        DROP _RCA-M-OLD-APP AND 0= R> DROP EXIT
    THEN
    DUP _RCA-M-CURRENT-PENDING = IF
        2DROP
        R@ _RCA.BUCKET _RCB.GENERATION @
        R@ _RCA-OLD-TAG-FLOOR >
        R> DROP EXIT
    THEN
    2DROP R> DROP 0 ;

: _RCA-MARK-UNIQUE  ( page-id mark work -- status )
    >R
    OVER 0< IF 2DROP R> DROP PERSIST-S-CORRUPT EXIT THEN
    OVER R@ _RCA.SLOT-PAGE-COUNT @ >= IF
        2DROP R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    OVER R@ _RCA.MAP @ + DUP C@
    DUP R@ _RCA-PHASE-MASK AND IF
        _RECLAIM-DROP4 R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    DUP 3 PICK R@ _RCA-CURRENT-CROSS? 0= IF
        _RECLAIM-DROP4 R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    2 PICK OR SWAP C!
    2DROP R> DROP PERSIST-S-OK ;

: _RCA-SUBMISSION-READY?  ( work -- flag )
    DUP RECLAIM-AUDIT-WORK-VALID? 0= IF DROP 0 EXIT THEN
    DUP _RCA.BUSY @ 0= IF DROP 0 EXIT THEN
    DUP _RCA.PHASE @ 0= IF DROP 0 EXIT THEN
    _RCA.COMPLETE @ 0= ;

: RECLAIM-AUDIT-APPLICATION-ROOT!
  ( application-root-page|-1 audit-work -- status )
    DUP _RCA-SUBMISSION-READY? 0= IF
        2DROP PERSIST-S-INVALID EXIT
    THEN
    DUP _RCA.ROOT-SUBMITTED @
    OVER _RCA.STATE-SUBMITTED @ OR IF
        2DROP PERSIST-S-INVALID EXIT
    THEN
    OVER OVER _RCA.SLOT-ROOT PROOTV.APPLICATION-ROOT @ <> IF
        2DROP PERSIST-S-INVALID EXIT
    THEN
    DUP _RCA.SLOT-PAGE-COUNT @ 0= IF
        OVER -1 <> IF 2DROP PERSIST-S-CORRUPT EXIT THEN
        NIP -1 SWAP _RCA.ROOT-SUBMITTED !
        PERSIST-S-OK EXIT
    THEN
    OVER 0< IF 2DROP PERSIST-S-CORRUPT EXIT THEN
    DUP >R _RCA-PHASE-APP-MARK R@
        _RCA-MARK-UNIQUE DUP IF R> DROP EXIT THEN DROP
    -1 R> _RCA.ROOT-SUBMITTED !
    PERSIST-S-OK ;

\ From inside its enumerator, a caller whose tags are in its own space states
\ the audited slot's generation in that space.
: RECLAIM-AUDIT-SLOT-GENERATION!  ( caller-generation audit-work -- status )
    DUP _RCA-SUBMISSION-READY? 0= IF 2DROP PERSIST-S-INVALID EXIT THEN
    OVER 0< IF 2DROP PERSIST-S-INVALID EXIT THEN
    2DUP _RCA.CALLER-GENERATION !
    DUP _RCA.PHASE @ _RCA-PHASE-OLD = IF
        _RCA.CALLER-OLD-GENERATION !
    ELSE
        2DROP
    THEN
    PERSIST-S-OK ;

: RECLAIM-AUDIT-STATE!
  ( state-a state-u audit-work -- status )
    DUP _RCA-SUBMISSION-READY? 0= IF
        _RECLAIM-DROP3 PERSIST-S-INVALID EXIT
    THEN
    DUP _RCA.ROOT-SUBMITTED @ -1 <>
    OVER _RCA.STATE-SUBMITTED @ OR IF
        _RECLAIM-DROP3 PERSIST-S-INVALID EXIT
    THEN
    1 PICK RECLAIM-STATE-SIZE <> IF
        _RECLAIM-DROP3 PERSIST-S-INVALID EXIT
    THEN
    2 PICK DUP 0= IF
        DROP _RECLAIM-DROP3 PERSIST-S-INVALID EXIT
    THEN
    RECLAIM-STATE-SIZE MSPAN-NONWRAPPING? 0= IF
        _RECLAIM-DROP3 PERSIST-S-INVALID EXIT
    THEN
    2 PICK RECLAIM-STATE-SIZE 2 PICK RECLAIM-AUDIT-WORK-SIZE
        MSPAN-OVERLAP? IF
        _RECLAIM-DROP3 PERSIST-S-INVALID EXIT
    THEN
    2 PICK 2 PICK RECLAIM-STATE-VALID? 0= IF
        _RECLAIM-DROP3 PERSIST-S-CORRUPT EXIT
    THEN
    2 PICK 1 PICK _RCA.SLOT-PAGE-COUNT @
        _RECLAIM-STATE-BOUNDS? 0= IF
        _RECLAIM-DROP3 PERSIST-S-CORRUPT EXIT
    THEN
    >R DROP R@ _RCA.STATE RECLAIM-STATE-SIZE MOVE
    -1 R@ _RCA.STATE-SUBMITTED !
    R> DROP PERSIST-S-OK ;

: RECLAIM-AUDIT-APPLICATION-PAGE  ( page-id audit-work -- status )
    DUP _RCA-SUBMISSION-READY? 0= IF
        2DROP PERSIST-S-INVALID EXIT
    THEN
    DUP _RCA.ROOT-SUBMITTED @ -1 <>
    OVER _RCA.STATE-SUBMITTED @ -1 <> OR IF
        2DROP PERSIST-S-INVALID EXIT
    THEN
    DUP >R _RCA-PHASE-APP-MARK R@ _RCA-MARK-UNIQUE
    R> DROP ;

\ A consumer may encounter a page through more than one application root
\ while auditing copy-on-write snapshots.  This assertion accepts only a page
\ already classified as application-owned in the current audit phase; it does
\ not make arbitrary duplicate submissions idempotent.
: RECLAIM-AUDIT-APPLICATION-PAGE-SHARED
  ( page-id audit-work -- status )
    DUP _RCA-SUBMISSION-READY? 0= IF
        2DROP PERSIST-S-INVALID EXIT
    THEN
    DUP _RCA.ROOT-SUBMITTED @ -1 <>
    OVER _RCA.STATE-SUBMITTED @ -1 <> OR IF
        2DROP PERSIST-S-INVALID EXIT
    THEN
    >R
    DUP 0< IF DROP R> DROP PERSIST-S-CORRUPT EXIT THEN
    DUP R@ _RCA.SLOT-PAGE-COUNT @ >= IF
        DROP R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCA.MAP @ + C@ R@ _RCA-PHASE-MASK AND
    R@ _RCA-PHASE-APP-MARK =
    R> DROP IF PERSIST-S-OK ELSE PERSIST-S-CORRUPT THEN ;

\ A consumer may conservatively retain one exact page interval as opaque
\ application-owned arena storage until compaction.  The interval is applied
\ only after the submitted reclaim state has classified its metadata and
\ ledgers; any neutral classification inside the interval is an ownership
\ collision and only an existing application mark may be shared.
: RECLAIM-AUDIT-APPLICATION-ARENA!
  ( first-page page-count audit-work -- status )
    >R
    R@ _RCA-SUBMISSION-READY? 0= IF
        2DROP R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _RCA.ROOT-SUBMITTED @ -1 <>
    R@ _RCA.STATE-SUBMITTED @ -1 <> OR
    R@ _RCA.ARENA-START @ -1 <> OR IF
        2DROP R> DROP PERSIST-S-INVALID EXIT
    THEN
    2DUP R@ _RCA-ARENA-BOUNDS? 0= IF
        2DROP R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    DUP R@ _RCA.ARENA-COUNT !
    OVER R@ _RCA.ARENA-START !
    2DROP R> DROP PERSIST-S-OK ;

: RECLAIM-AUDIT-APPLICATION-COMPLETE  ( audit-work -- status )
    DUP _RCA-SUBMISSION-READY? 0= IF
        DROP PERSIST-S-INVALID EXIT
    THEN
    DUP _RCA.ROOT-SUBMITTED @ -1 <>
    OVER _RCA.STATE-SUBMITTED @ -1 <> OR IF
        DROP PERSIST-S-INVALID EXIT
    THEN
    -1 SWAP _RCA.COMPLETE !
    PERSIST-S-OK ;

: _RCA-DURABLE-READ-STATUS  ( status -- status )
    DUP PERSIST-S-ABSENT =
    OVER PERSIST-S-NOT-FOUND = OR IF
        DROP PERSIST-S-CORRUPT
    THEN ;

: _RCA-READ-BUCKET  ( page-id work -- status )
    >R
    DUP 0< OVER R@ _RCA.SLOT-PAGE-COUNT @ >= OR IF
        DROP R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    DUP R@ _RCA.STORE @ R@ _RCA.PSTORE-WORK @
        PSTORE-READ-PAGE-SNAPSHOT-TX
    DUP IF
        NIP _RCA-DURABLE-READ-STATUS R> DROP EXIT
    THEN DROP
    R@ _RCA.PSTORE-WORK @ PSTORE-PAGE-PAYLOAD$
    DUP PERSIST-PAGE-PAYLOAD-SIZE <> IF
        2DROP DROP R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    DROP R@ _RCA.BUCKET PERSIST-PAGE-PAYLOAD-SIZE MOVE
    DROP
    R@ _RCA.BUCKET R@ _RCA.SLOT-PAGE-COUNT @
        _RECLAIM-BUCKET-VALID? 0= IF
        R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    R> DROP PERSIST-S-OK ;

: _RCA-CHAIN-GENERATION?  ( generation work -- flag )
    >R
    R@ _RCA.CHAIN-KIND @ _RECLAIM-BUCKET-PENDING = IF
        DUP 0> SWAP R@ _RCA-TAG-LIMIT <= AND
    ELSE
        0=
    THEN
    R> DROP ;

: _RCA-CHAIN-ORDER?  ( generation work -- flag )
    >R
    R@ _RCA.CHAIN-SEEN @ 0= IF DROP R> DROP -1 EXIT THEN
    R@ _RCA.CHAIN-ORDER @ DUP _RCA-ORDER-NONE = IF
        2DROP R> DROP -1 EXIT
    THEN
    _RCA-ORDER-DESCENDING = IF
        R@ _RCA.CHAIN-PREV @ <=
    ELSE
        R@ _RCA.CHAIN-PREV @ >=
    THEN
    R> DROP ;

: _RCA-CHAIN-NOTE-GENERATION  ( generation work -- )
    >R
    R@ _RCA.CHAIN-SEEN @ 0= IF
        DUP R@ _RCA.CHAIN-FIRST !
        -1 R@ _RCA.CHAIN-SEEN !
    THEN
    DUP R@ _RCA.CHAIN-LAST !
    R@ _RCA.CHAIN-PREV !
    R> DROP ;

: _RCA-CHAIN-ADD-ACTIVE  ( active-count work -- status )
    >R
    R@ _RCA.CHAIN-COUNT @ SWAP _RECLAIM-ADD? 0= IF
        DROP R> DROP PERSIST-S-CAPACITY EXIT
    THEN
    DUP R@ _RCA.SLOT-PAGE-COUNT @ > IF
        DROP R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCA.CHAIN-COUNT !
    R> DROP PERSIST-S-OK ;

: _RCA-MARK-BUCKET-ACTIVE  ( work -- status )
    DUP _RCA.BUCKET _RCB.COUNT @
    OVER _RCA.CHAIN-INDEX @ ?DO
        I 1 PICK _RCA.BUCKET _RCB.ENTRY @
        1 PICK _RCA.CHAIN-MARK @
        2 PICK _RCA-MARK-UNIQUE
        DUP IF NIP UNLOOP EXIT THEN DROP
    LOOP
    DROP PERSIST-S-OK ;

: _RCA-AUDIT-CHAIN  ( work -- status )
    >R
    0 R@ _RCA.CHAIN-COUNT !
    0 R@ _RCA.CHAIN-FIRST !
    0 R@ _RCA.CHAIN-LAST !
    0 R@ _RCA.CHAIN-PREV !
    0 R@ _RCA.CHAIN-SEEN !
    BEGIN
        R@ _RCA.CHAIN-HEAD @ -1 <>
    WHILE
        R@ _RCA.CHAIN-HEAD @ R@ _RCA-PHASE-META-MARK R@
            _RCA-MARK-UNIQUE
        DUP IF R> DROP EXIT THEN DROP
        R@ _RCA.CHAIN-HEAD @ R@ _RCA-READ-BUCKET
        DUP IF R> DROP EXIT THEN DROP
        R@ _RCA.BUCKET _RCB.KIND @
            R@ _RCA.CHAIN-KIND @ <> IF
            R> DROP PERSIST-S-CORRUPT EXIT
        THEN
        R@ _RCA.BUCKET _RCB.GENERATION @ DUP
            R@ _RCA-CHAIN-GENERATION? 0= IF
            DROP R> DROP PERSIST-S-CORRUPT EXIT
        THEN
        DUP R@ _RCA-CHAIN-ORDER? 0= IF
            DROP R> DROP PERSIST-S-CORRUPT EXIT
        THEN
        R@ _RCA-CHAIN-NOTE-GENERATION
        R@ _RCA.CHAIN-INDEX @ DUP
            R@ _RCA.BUCKET _RCB.COUNT @ >= IF
            DROP R> DROP PERSIST-S-CORRUPT EXIT
        THEN
        R@ _RCA.BUCKET _RCB.COUNT @ SWAP -
            R@ _RCA-CHAIN-ADD-ACTIVE
        DUP IF R> DROP EXIT THEN DROP
        R@ _RCA-MARK-BUCKET-ACTIVE
        DUP IF R> DROP EXIT THEN DROP
        R@ _RCA.BUCKET _RCB.NEXT @
            R@ _RCA.CHAIN-HEAD !
        R@ _RCA.BUCKET _RCB.NEXT-INDEX @
            R@ _RCA.CHAIN-INDEX !
    REPEAT
    R@ _RCA.CHAIN-INDEX @ IF
        R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    R> DROP PERSIST-S-OK ;

: _RCA-RUN-CHAIN
  ( head index kind mark order work -- status )
    >R
    R@ _RCA.CHAIN-ORDER !
    R@ _RCA.CHAIN-MARK !
    R@ _RCA.CHAIN-KIND !
    R@ _RCA.CHAIN-INDEX !
    R@ _RCA.CHAIN-HEAD !
    R> _RCA-AUDIT-CHAIN ;

: _RCA-ACCUMULATE-RETIRED  ( work -- status )
    >R
    R@ _RCA.RETIRED-SUM @
    R@ _RCA.CHAIN-COUNT @ _RECLAIM-ADD? 0= IF
        DROP R> DROP PERSIST-S-CAPACITY EXIT
    THEN
    R@ _RCA.RETIRED-SUM !
    R> DROP PERSIST-S-OK ;

\ Whether a bucket chain's generations come strictly before LATER's.  In
\ the physical space every commit tags its own generation; caller tags
\ repeat across the commits that lead to one caller generation.
: _RCA-BEFORE?  ( earlier later work -- flag )
    _RCA-CALLER-SPACE? IF <= ELSE < THEN ;

: _RCA-AUDIT-IN  ( work -- status )
    >R
    R@ _RCA.STATE _RCS.IN-HEAD @
    0
    _RECLAIM-BUCKET-PENDING
    R@ _RCA-PHASE-PENDING-MARK
    _RCA-ORDER-DESCENDING
    R@ _RCA-RUN-CHAIN
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA.CHAIN-SEEN @ R@ _RCA.BOUNDARY-A-SEEN !
    R@ _RCA.CHAIN-LAST @ R@ _RCA.BOUNDARY-A !
    R@ _RCA-ACCUMULATE-RETIRED
    R> DROP ;

: _RCA-AUDIT-NONROTATING-OUT  ( work -- status )
    >R
    R@ _RCA.STATE _RCS.OUT-HEAD @
    R@ _RCA.STATE _RCS.OUT-INDEX @
    _RECLAIM-BUCKET-PENDING
    R@ _RCA-PHASE-PENDING-MARK
    _RCA-ORDER-ASCENDING
    R@ _RCA-RUN-CHAIN
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA.CHAIN-SEEN @ IF
        R@ _RCA.BOUNDARY-A-SEEN @ IF
            R@ _RCA.CHAIN-LAST @
            R@ _RCA.BOUNDARY-A @ R@ _RCA-BEFORE? 0= IF
                R> DROP PERSIST-S-CORRUPT EXIT
            THEN
        THEN
    THEN
    R@ _RCA-ACCUMULATE-RETIRED
    R> DROP ;

: _RCA-AUDIT-ROTATING  ( work -- status )
    >R
    R@ _RCA.STATE _RCS.OUT-HEAD @ -1 <>
    R@ _RCA.STATE _RCS.OUT-INDEX @ OR IF
        R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCA.STATE _RCS.ROTATE-SOURCE @
    0
    _RECLAIM-BUCKET-PENDING
    R@ _RCA-PHASE-PENDING-MARK
    _RCA-ORDER-DESCENDING
    R@ _RCA-RUN-CHAIN
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA.CHAIN-SEEN @ 0= IF
        R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCA.CHAIN-FIRST @ R@ _RCA.BOUNDARY-B !
    R@ _RCA-ACCUMULATE-RETIRED
    DUP IF R> DROP EXIT THEN DROP

    R@ _RCA.STATE _RCS.ROTATE-BUILD @
    0
    _RECLAIM-BUCKET-PENDING
    R@ _RCA-PHASE-PENDING-MARK
    _RCA-ORDER-ASCENDING
    R@ _RCA-RUN-CHAIN
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA.CHAIN-SEEN @ 0= IF
        R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCA.BOUNDARY-B @
        R@ _RCA.CHAIN-FIRST @ > IF
        R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCA.BOUNDARY-A-SEEN @ IF
        R@ _RCA.CHAIN-LAST @
            R@ _RCA.BOUNDARY-A @ R@ _RCA-BEFORE? 0= IF
            R> DROP PERSIST-S-CORRUPT EXIT
        THEN
    THEN
    R@ _RCA-ACCUMULATE-RETIRED
    R> DROP ;

: _RCA-AUDIT-READY  ( work -- status )
    >R
    R@ _RCA.STATE _RCS.READY-HEAD @
    R@ _RCA.STATE _RCS.READY-INDEX @
    _RECLAIM-BUCKET-READY
    R@ _RCA-PHASE-READY-MARK
    _RCA-ORDER-NONE
    R@ _RCA-RUN-CHAIN
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA.CHAIN-COUNT @ R@ _RCA.REUSABLE-SUM !
    R> DROP PERSIST-S-OK ;

: _RCA-AUDIT-SUBMITTED-STATE  ( work -- status )
    >R
    0 R@ _RCA.RETIRED-SUM !
    0 R@ _RCA.REUSABLE-SUM !
    0 R@ _RCA.BOUNDARY-A-SEEN !
    0 R@ _RCA.BOUNDARY-B-SEEN !
    R@ _RCA-AUDIT-IN
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA.STATE _RCS.ROTATING @ IF
        R@ _RCA-AUDIT-ROTATING
    ELSE
        R@ _RCA-AUDIT-NONROTATING-OUT
    THEN
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA-AUDIT-READY
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA.RETIRED-SUM @
        R@ _RCA.STATE _RCS.RETIRED-COUNT @ <> IF
        R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCA.REUSABLE-SUM @
        R@ _RCA.STATE _RCS.REUSABLE-COUNT @ <> IF
        R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    R> DROP PERSIST-S-OK ;

: _RCA-ONE-BIT?  ( byte mask -- flag )
    AND DUP 0= IF DROP 0 EXIT THEN
    DUP 1- AND 0= ;

\ The current slot's arena is application storage it retains.  The older
\ slot's arena is storage that slot no longer names: its pages count as
\ retired there, so the current state may reuse them.
: _RCA-PHASE-ARENA-MARK  ( work -- mark )
    _RCA.PHASE @ _RCA-PHASE-OLD = IF
        _RCA-M-OLD-PENDING
    ELSE
        _RCA-M-CURRENT-APP
    THEN ;

: _RCA-AUDIT-ARENA  ( work -- status )
    >R
    R@ _RCA.ARENA-START @ -1 = IF
        R> DROP PERSIST-S-OK EXIT
    THEN
    R@ _RCA.ARENA-START @
    R@ _RCA.ARENA-COUNT @
    R@ _RCA-ARENA-BOUNDS? 0= IF
        R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    0 R@ _RCA.CHAIN-INDEX !
    BEGIN
        R@ _RCA.CHAIN-INDEX @ R@ _RCA.ARENA-COUNT @ <
    WHILE
        R@ _RCA.ARENA-START @ R@ _RCA.CHAIN-INDEX @ + DUP
        R@ _RCA.MAP @ + C@ R@ _RCA-PHASE-MASK AND
        DUP IF
            R@ _RCA-PHASE-APP-MARK <> IF
                DROP R> DROP PERSIST-S-CORRUPT EXIT
            THEN
            DROP
        ELSE
            DROP
            R@ _RCA-PHASE-ARENA-MARK R@ _RCA-MARK-UNIQUE
            DUP IF R> DROP EXIT THEN DROP
        THEN
        1 R@ _RCA.CHAIN-INDEX +!
    REPEAT
    R> DROP PERSIST-S-OK ;

: _RCA-CLASSIFY-OLD  ( work -- status )
    DUP _RCA.SLOT-PAGE-COUNT @ 0 ?DO
        DUP _RCA.MAP @ I + C@ _RCA-M-OLD _RCA-ONE-BIT? 0= IF
            DROP PERSIST-S-CORRUPT UNLOOP EXIT
        THEN
    LOOP
    DROP PERSIST-S-OK ;

: _RCA-CURRENT-OVERLAP?  ( byte -- flag )
    DUP _RCA-M-OLD-LIVE AND 0= IF DROP -1 EXIT THEN
    DUP _RCA-M-CURRENT-PENDING AND IF DROP -1 EXIT THEN
    DUP _RCA-M-OLD-APP AND IF
        _RCA-M-CURRENT-APP AND 0<> EXIT
    THEN
    DUP _RCA-M-OLD-META AND IF
        _RCA-M-CURRENT-META AND 0<> EXIT
    THEN
    DROP 0 ;

: _RCA-CLASSIFY-CURRENT  ( work -- status )
    DUP _RCA.SLOT-PAGE-COUNT @ 0 ?DO
        DUP _RCA.MAP @ I + C@ DUP
        _RCA-M-CURRENT _RCA-ONE-BIT? 0= IF
            2DROP PERSIST-S-CORRUPT UNLOOP EXIT
        THEN
        _RCA-CURRENT-OVERLAP? 0= IF
            DROP PERSIST-S-CORRUPT UNLOOP EXIT
        THEN
    LOOP
    DROP PERSIST-S-OK ;

: _RCA-BYTES=  ( a b u -- flag )
    DUP 0< IF DROP 2DROP 0 EXIT THEN
    0 ?DO
        2DUP I + C@ SWAP I + C@ <> IF
            2DROP 0 UNLOOP EXIT
        THEN
    LOOP
    2DROP -1 ;

: _RCA-EXPECTED-ROOT  ( slot work -- root )
    SWAP GPAIR-SLOT-A = IF _RCA.ROOT-A ELSE _RCA.ROOT-B THEN ;

: _RCA-EXPECTED-GENERATION  ( slot work -- generation )
    SWAP GPAIR-SLOT-A = IF
        _RCA.GENERATION-A
    ELSE
        _RCA.GENERATION-B
    THEN @ ;

: _RCA-REBIND-SLOT  ( slot work -- status )
    >R
    DUP R@ _RCA.SLOT-ROOT
    R@ _RCA.STORE @ R@ _RCA.PSTORE-WORK @ PSTORE-ROOT-SLOT@
    DUP IF
        >R 2DROP R>
        DUP PERSIST-S-ABSENT =
        OVER PERSIST-S-CORRUPT = OR
        OVER PERSIST-S-BUSY = OR IF
            DROP PERSIST-S-CONFLICT
        THEN
        R> DROP EXIT
    THEN DROP
    OVER R@ _RCA-EXPECTED-GENERATION <> IF
        DROP R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    DUP R@ _RCA-EXPECTED-ROOT
    R@ _RCA.SLOT-ROOT PERSIST-ROOT-VALUE-SIZE
        _RCA-BYTES= 0= IF
        DROP R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    DROP R> DROP PERSIST-S-OK ;

: _RCA-ENUMERATOR-BODY  ( work -- )
    >R
    R@ _RCA.SLOT-ROOT
    R@ _RCA.SLOT-GENERATION @
    R@ _RCA.SLOT @
    R@
    R@ _RCA.ENUMERATOR-CTX @
    R@ _RCA.ENUMERATOR-XT @ EXECUTE
    R@ _RCA.CALLBACK-STATUS !
    R> DROP ;

: _RCA-CALL-ENUMERATOR  ( work -- status )
    >R
    PERSIST-S-FAULT R@ _RCA.CALLBACK-STATUS !
    R@ ['] _RCA-ENUMERATOR-BODY CATCH
    DUP IF
        2DROP R> DROP PERSIST-S-FAULT EXIT
    THEN DROP
    R@ _RCA.CALLBACK-STATUS @ DUP _RECLAIM-STATUS? 0= IF
        DROP R> DROP PERSIST-S-FAULT EXIT
    THEN
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA.ROOT-SUBMITTED @ -1 <>
    R@ _RCA.STATE-SUBMITTED @ -1 <> OR
    R@ _RCA.COMPLETE @ -1 <> OR IF
        R> DROP PERSIST-S-FAULT EXIT
    THEN
    R> DROP PERSIST-S-OK ;

: _RCA-AUDIT-SLOT  ( slot work -- status )
    >R
    DUP R@ _RCA.SLOT !
    DUP R@ _RCA-REBIND-SLOT
    DUP IF NIP R> DROP EXIT THEN DROP
    DUP R@ _RCA-EXPECTED-GENERATION
        R@ _RCA.SLOT-GENERATION !
    R@ _RCA.SLOT-ROOT PROOTV.PAGE-COUNT @
        R@ _RCA.SLOT-PAGE-COUNT !
    R@ _RCA.SLOT-ROOT PROOTV.DATA-BANK @
        R@ _RCA.SLOT-BANK !
    0 R@ _RCA.ROOT-SUBMITTED !
    0 R@ _RCA.STATE-SUBMITTED !
    0 R@ _RCA.COMPLETE !
    -1 R@ _RCA.ARENA-START !
    0 R@ _RCA.ARENA-COUNT !
    DROP
    R@ _RCA-CALL-ENUMERATOR
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA.SLOT @ R@ _RCA-REBIND-SLOT
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA.PHASE @ _RCA-PHASE-CURRENT = IF
        R@ _RCA.STATE
        R@ _RCA.RECLAIM @ _RCL.STATE
        RECLAIM-STATE-SIZE _RCA-BYTES= 0= IF
            R> DROP PERSIST-S-CORRUPT EXIT
        THEN
    THEN
    R@ _RCA-AUDIT-SUBMITTED-STATE
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA-AUDIT-ARENA
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA.PHASE @ _RCA-PHASE-OLD = IF
        R> _RCA-CLASSIFY-OLD
    ELSE
        R> _RCA-CLASSIFY-CURRENT
    THEN ;

: _RCA-COLLECT-A  ( work -- status )
    >R
    0 R@ _RCA.VALID-A !
    0 R@ _RCA.GENERATION-A !
    GPAIR-SLOT-A R@ _RCA.ROOT-A
    R@ _RCA.STORE @ R@ _RCA.PSTORE-WORK @ PSTORE-ROOT-SLOT@
    DUP PERSIST-S-OK = IF
        DROP R@ _RCA.GENERATION-A !
        -1 R@ _RCA.VALID-A !
        R> DROP PERSIST-S-OK EXIT
    THEN
    DUP PERSIST-S-ABSENT =
    OVER PERSIST-S-CORRUPT = OR IF
        2DROP R> DROP PERSIST-S-OK EXIT
    THEN
    DUP PERSIST-S-BUSY = IF
        2DROP R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    NIP R> DROP ;

: _RCA-COLLECT-B  ( work -- status )
    >R
    0 R@ _RCA.VALID-B !
    0 R@ _RCA.GENERATION-B !
    GPAIR-SLOT-B R@ _RCA.ROOT-B
    R@ _RCA.STORE @ R@ _RCA.PSTORE-WORK @ PSTORE-ROOT-SLOT@
    DUP PERSIST-S-OK = IF
        DROP R@ _RCA.GENERATION-B !
        -1 R@ _RCA.VALID-B !
        R> DROP PERSIST-S-OK EXIT
    THEN
    DUP PERSIST-S-ABSENT =
    OVER PERSIST-S-CORRUPT = OR IF
        2DROP R> DROP PERSIST-S-OK EXIT
    THEN
    DUP PERSIST-S-BUSY = IF
        2DROP R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    NIP R> DROP ;

: _RCA-SLOT-VALID?  ( slot work -- flag )
    SWAP GPAIR-SLOT-A = IF _RCA.VALID-A ELSE _RCA.VALID-B THEN @ ;

: _RCA-SLOT-CURRENT?  ( slot work -- flag )
    >R
    DUP R@ _RCA-SLOT-VALID? 0= IF DROP R> DROP 0 EXIT THEN
    DUP R@ _RCA-EXPECTED-GENERATION
        R@ _RCA.STORE @ PSTORE-GENERATION@ <> IF
        DROP R> DROP 0 EXIT
    THEN
    R@ _RCA-EXPECTED-ROOT
    R@ _RCA.STORE @ PSTORE-CURRENT-ROOT@
    PERSIST-ROOT-VALUE-SIZE _RCA-BYTES=
    R> DROP ;

: _RCA-SLOT-PAGE-COUNT@  ( slot work -- count )
    _RCA-EXPECTED-ROOT PROOTV.PAGE-COUNT @ ;

: _RCA-SLOT-BANK@  ( slot work -- bank )
    _RCA-EXPECTED-ROOT PROOTV.DATA-BANK @ ;

: _RCA-SELECT-SLOTS  ( work -- status )
    >R
    -1 R@ _RCA.CURRENT-SLOT !
    -1 R@ _RCA.OLD-SLOT !
    0 R@ _RCA.OLD-SAME-BANK !
    GPAIR-SLOT-A R@ _RCA-SLOT-CURRENT? IF
        GPAIR-SLOT-A R@ _RCA.CURRENT-SLOT !
    ELSE
        GPAIR-SLOT-B R@ _RCA-SLOT-CURRENT? IF
            GPAIR-SLOT-B R@ _RCA.CURRENT-SLOT !
        ELSE
            R> DROP PERSIST-S-CONFLICT EXIT
        THEN
    THEN
    R@ _RCA.CURRENT-SLOT @ GPAIR-SLOT-A = IF
        GPAIR-SLOT-B
    ELSE
        GPAIR-SLOT-A
    THEN
    DUP R@ _RCA-SLOT-VALID? IF
        DUP R@ _RCA-SLOT-CURRENT? 0= IF
            DUP R@ _RCA-EXPECTED-GENERATION
                R@ _RCA.STORE @ PSTORE-GENERATION@ >= IF
                DROP R> DROP PERSIST-S-CONFLICT EXIT
            THEN
            DUP R@ _RCA.OLD-SLOT !
        THEN
    THEN
    DROP
    R@ _RCA.STORE @ PSTORE-CURRENT-ROOT@ DUP
        PROOTV.PAGE-COUNT @ R@ _RCA.CURRENT-PAGE-COUNT !
    PROOTV.DATA-BANK @ R@ _RCA.CURRENT-BANK !
    0 R@ _RCA.MAX-PAGE-COUNT !
    R@ _RCA.VALID-A @ IF
        R@ _RCA.ROOT-A PROOTV.PAGE-COUNT @
        R@ _RCA.MAX-PAGE-COUNT @ MAX
        R@ _RCA.MAX-PAGE-COUNT !
    THEN
    R@ _RCA.VALID-B @ IF
        R@ _RCA.ROOT-B PROOTV.PAGE-COUNT @
        R@ _RCA.MAX-PAGE-COUNT @ MAX
        R@ _RCA.MAX-PAGE-COUNT !
    THEN
    R@ _RCA.OLD-SLOT @ -1 <> IF
        R@ _RCA.OLD-SLOT @ R@ _RCA-EXPECTED-GENERATION
            R@ _RCA.OLD-GENERATION !
        R@ _RCA.OLD-SLOT @ R@ _RCA-SLOT-BANK@
            R@ _RCA.CURRENT-BANK @ = IF
            -1 R@ _RCA.OLD-SAME-BANK !
            R@ _RCA.OLD-SLOT @ R@ _RCA-SLOT-PAGE-COUNT@
                R@ _RCA.CURRENT-PAGE-COUNT @ > IF
                R> DROP PERSIST-S-CORRUPT EXIT
            THEN
        THEN
    ELSE
        0 R@ _RCA.OLD-GENERATION !
    THEN
    R> DROP PERSIST-S-OK ;

: _RCA-DROP7  ( x1 x2 x3 x4 x5 x6 x7 -- )
    2DROP 2DROP 2DROP DROP ;

: _RCA-DROP8  ( x1 x2 x3 x4 x5 x6 x7 x8 -- )
    2DROP 2DROP 2DROP 2DROP ;

: _RCA-ARGS-PREFLIGHT
  ( map-a map-u xt ctx reclaim store pstore-work audit-work -- status )
    >R
    R@ RECLAIM-AUDIT-WORK-VALID? 0= IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _RCA.BUSY @ IF
        _RCA-DROP7 R> DROP PERSIST-S-BUSY EXIT
    THEN
    4 PICK 0= IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    5 PICK 0< IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    5 PICK IF
        6 PICK DUP 0= IF
            DROP _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
        THEN
        6 PICK MSPAN-NONWRAPPING? 0= IF
            _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
        THEN
    THEN
    2 PICK RECLAIM-VALID? 0= IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    1 PICK PSTORE-VALID? 0= IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    DUP PSTORE-WORK-VALID? 0= IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    2 PICK _RCL.ACTIVE-WORK @ IF
        _RCA-DROP7 R> DROP PERSIST-S-BUSY EXIT
    THEN
    2 PICK _RCL.AUDIT-WORK @ IF
        _RCA-DROP7 R> DROP PERSIST-S-BUSY EXIT
    THEN
    2 PICK _RCL.STORE @ 2 PICK <> IF
        _RCA-DROP7 R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    2 PICK _RCL.GENERATION @ 2 PICK PSTORE-GENERATION@ <> IF
        _RCA-DROP7 R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    1 PICK 1 PICK PSTORE-TX-READY? 0= IF
        _RCA-DROP7 R> DROP PERSIST-S-BUSY EXIT
    THEN

    \ All five mutable authorities are pairwise disjoint before the audit
    \ work receives even its first argument binding.
    R@ RECLAIM-AUDIT-WORK-SIZE 4 PICK RECLAIM-SIZE
        MSPAN-OVERLAP? IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ RECLAIM-AUDIT-WORK-SIZE 3 PICK
        PSTORE-SPAN-DISJOINT? 0= IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ RECLAIM-AUDIT-WORK-SIZE 2 PICK
        PSTORE-WORK-SPAN-DISJOINT? 0= IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN

    6 PICK 6 PICK R@ RECLAIM-AUDIT-WORK-SIZE
        MSPAN-OVERLAP? IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    6 PICK 6 PICK 4 PICK RECLAIM-SIZE MSPAN-OVERLAP? IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    6 PICK 6 PICK 3 PICK PSTORE-SPAN-DISJOINT? 0= IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    6 PICK 6 PICK 2 PICK PSTORE-WORK-SPAN-DISJOINT? 0= IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN

    2 PICK RECLAIM-SIZE 3 PICK PSTORE-SPAN-DISJOINT? 0= IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    2 PICK RECLAIM-SIZE 2 PICK
        PSTORE-WORK-SPAN-DISJOINT? 0= IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    1 PICK PSTORE-SIZE 2 PICK PSTORE-WORK-SIZE
        MSPAN-OVERLAP? IF
        _RCA-DROP7 R> DROP PERSIST-S-INVALID EXIT
    THEN
    _RCA-DROP7 R> DROP PERSIST-S-OK ;

: _RCA-PREFLIGHT  ( work -- status )
    >R
    R@ _RCA.ENUMERATOR-XT @ 0= IF
        R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _RCA.RECLAIM @ RECLAIM-VALID? 0= IF
        R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _RCA.STORE @ PSTORE-VALID? 0= IF
        R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _RCA.PSTORE-WORK @ PSTORE-WORK-VALID? 0= IF
        R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _RCA.RECLAIM @ _RCL.ACTIVE-WORK @ IF
        R> DROP PERSIST-S-BUSY EXIT
    THEN
    R@ _RCA.RECLAIM @ _RCL.AUDIT-WORK @ IF
        R> DROP PERSIST-S-BUSY EXIT
    THEN
    R@ _RCA.RECLAIM @ _RCL.STORE @
        R@ _RCA.STORE @ <> IF
        R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    R@ _RCA.RECLAIM @ _RCL.GENERATION @
        R@ _RCA.STORE @ PSTORE-GENERATION@ <> IF
        R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    R@ _RCA.STORE @ R@ _RCA.PSTORE-WORK @
        PSTORE-TX-READY? 0= IF
        R> DROP PERSIST-S-BUSY EXIT
    THEN
    R@ _RCA.MAP-U @ 0< IF R> DROP PERSIST-S-INVALID EXIT THEN
    R@ _RCA.MAP-U @ IF
        R@ _RCA.MAP @ DUP 0= IF
            DROP R> DROP PERSIST-S-INVALID EXIT
        THEN
        R@ _RCA.MAP-U @ MSPAN-NONWRAPPING? 0= IF
            R> DROP PERSIST-S-INVALID EXIT
        THEN
    THEN
    R@ RECLAIM-AUDIT-WORK-SIZE
        R@ _RCA.RECLAIM @ RECLAIM-SIZE MSPAN-OVERLAP? IF
        R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ RECLAIM-AUDIT-WORK-SIZE R@ _RCA.STORE @
        PSTORE-SPAN-DISJOINT? 0= IF
        R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ RECLAIM-AUDIT-WORK-SIZE R@ _RCA.PSTORE-WORK @
        PSTORE-WORK-SPAN-DISJOINT? 0= IF
        R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _RCA.MAP @ R@ _RCA.MAP-U @ R@
        RECLAIM-AUDIT-WORK-SIZE MSPAN-OVERLAP? IF
        R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _RCA.MAP @ R@ _RCA.MAP-U @
        R@ _RCA.RECLAIM @ RECLAIM-SIZE MSPAN-OVERLAP? IF
        R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _RCA.MAP @ R@ _RCA.MAP-U @ R@ _RCA.STORE @
        PSTORE-SPAN-DISJOINT? 0= IF
        R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _RCA.MAP @ R@ _RCA.MAP-U @
        R@ _RCA.PSTORE-WORK @ PSTORE-WORK-SPAN-DISJOINT? 0= IF
        R> DROP PERSIST-S-INVALID EXIT
    THEN
    R> DROP PERSIST-S-OK ;

: _RCA-END  ( status work -- status )
    >R
    DUP _RECLAIM-STATUS? 0= IF DROP PERSIST-S-FAULT THEN
    DUP PERSIST-S-OK = IF
        R@ _RCA.STORE @ PSTORE-GENERATION@
        R@ _RCA.RECLAIM @ _RCL.AUDITED-GENERATION !
    THEN
    DUP R@ _RCA.STATUS !
    0 R@ _RCA.PHASE !
    R@ _RCA.RECLAIM @ DUP _RCL.AUDIT-WORK @ R@ = IF
        0 OVER _RCL.AUDIT-WORK !
    THEN
    DROP
    0 R@ _RCA.BUSY !
    R> DROP ;

: _RCA-RUN  ( work -- status )
    >R
    R@ _RCA-COLLECT-A
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA-COLLECT-B
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA-SELECT-SLOTS
    DUP IF R> DROP EXIT THEN DROP
    R@ _RCA.MAP-U @ R@ _RCA.MAX-PAGE-COUNT @ <> IF
        R> DROP PERSIST-S-CAPACITY EXIT
    THEN
    R@ _RCA-CLEAR-MAP
    R@ _RCA.OLD-SLOT @ -1 <> IF
        _RCA-PHASE-OLD R@ _RCA.PHASE !
        R@ _RCA.OLD-SLOT @ R@ _RCA-AUDIT-SLOT
        DUP IF R> DROP EXIT THEN DROP
        R@ _RCA.OLD-SAME-BANK @ 0= IF R@ _RCA-CLEAR-MAP THEN
    THEN
    _RCA-PHASE-CURRENT R@ _RCA.PHASE !
    R@ _RCA.CURRENT-SLOT @ R@ _RCA-AUDIT-SLOT
    R> DROP ;

: RECLAIM-AUDIT-CURRENT  ( map-a map-u xt ctx reclaim store pstore-work audit-work -- status )
    7 PICK 7 PICK 7 PICK 7 PICK 7 PICK 7 PICK 7 PICK 7 PICK
        _RCA-ARGS-PREFLIGHT
    DUP IF
        >R _RCA-DROP8 R> EXIT
    THEN
    DROP
    >R
    R@ _RCA.PSTORE-WORK !
    R@ _RCA.STORE !
    R@ _RCA.RECLAIM !
    R@ _RCA.ENUMERATOR-CTX !
    R@ _RCA.ENUMERATOR-XT !
    R@ _RCA.MAP-U !
    R@ _RCA.MAP !
    R@ _RCA-PREFLIGHT
    DUP IF
        DUP R@ _RCA.STATUS !
        R> DROP EXIT
    THEN
    DROP
    -1 R@ _RCA.BUSY !
    -1 R@ _RCA.CALLER-GENERATION !
    -1 R@ _RCA.CALLER-OLD-GENERATION !
    R@ R@ _RCA.RECLAIM @ _RCL.AUDIT-WORK !
    0 R@ _RCA.RECLAIM @ _RCL.AUDITED-GENERATION !
    PERSIST-S-OK R@ _RCA.STATUS !
    0 R@ _RCA.PHASE !
    R@ ['] _RCA-RUN CATCH
    DUP IF
        DROP DROP PERSIST-S-FAULT
    ELSE
        DROP
    THEN
    R> _RCA-END ;

\ Report whether an active transaction can absorb caller-supplied worst-case
\ ledger reservations without relying on private work-object offsets.  The
\ caller remains responsible for including allocator-side metadata effects
\ (for example a consumed ready bucket) in the retirement reservation.
: _RECLAIM-RESERVE-FITS?  ( reserve current maximum -- flag )
    >R
    OVER 0< IF 2DROP R> DROP 0 EXIT THEN
    DUP 0< IF 2DROP R> DROP 0 EXIT THEN
    DUP R@ > IF 2DROP R> DROP 0 EXIT THEN
    R> SWAP - <= ;

: RECLAIM-TX-ROOM?
  ( allocation-reserve retirement-reserve discard-reserve work -- flag )
    >R
    R@ RECLAIM-WORK-VALID? 0= IF
        _RECLAIM-DROP3 R> DROP 0 EXIT
    THEN
    R@ _RCW.ACTIVE @ -1 <>
    R@ _RCW.FINALIZED @ 0<> OR
    R@ _RCW.STATUS @ PERSIST-S-OK <> OR IF
        _RECLAIM-DROP3 R> DROP 0 EXIT
    THEN
    2 PICK R@ _RCW.ALLOCATED-COUNT @ RECLAIM-ALLOCATED-MAX
        _RECLAIM-RESERVE-FITS? 0= IF
        _RECLAIM-DROP3 R> DROP 0 EXIT
    THEN
    1 PICK R@ _RCW.STAGED-COUNT @ RECLAIM-RETIRED-MAX
        _RECLAIM-RESERVE-FITS? 0= IF
        _RECLAIM-DROP3 R> DROP 0 EXIT
    THEN
    DUP R@ _RCW.DISCARD-COUNT @ RECLAIM-DISCARD-MAX
        _RECLAIM-RESERVE-FITS? 0= IF
        _RECLAIM-DROP3 R> DROP 0 EXIT
    THEN
    _RECLAIM-DROP3 R> DROP -1 ;

: _RECLAIM-STORE-FENCE  ( store -- generation|0 )
    DUP PSTORE-ROOT-FILE@ DUP 0= IF 2DROP 0 EXIT THEN
    >R DROP
    GPAIR-SLOT-A R@ PROOT-SLOT-GENERATION@
    GPAIR-SLOT-B R> PROOT-SLOT-GENERATION@
    2DUP 0= SWAP 0= OR IF 2DROP 0 EXIT THEN
    MIN ;

: RECLAIM-FENCE@  ( reclaim -- generation|0 )
    DUP RECLAIM-VALID? 0= IF DROP 0 EXIT THEN
    _RCL.STORE @ ?DUP IF _RECLAIM-STORE-FENCE ELSE 0 THEN ;

\ The fence this transaction's step compares pending tags with.
: _RCW-FENCE@  ( work -- generation|0 )
    DUP _RCW.CALLER @ IF _RCW.FENCE @ EXIT THEN
    _RCW.STORE @ _RECLAIM-STORE-FENCE ;

\ Whether the working state's tag space matches this transaction's.
: _RCW-SPACE-OK?  ( work -- flag )
    DUP _RCW.STATE _RCS.SPACE @ RECLAIM-SPACE-CALLER =
    SWAP _RCW.CALLER @ 0<> = ;

: _RECLAIM-STATE-EMPTY?  ( state -- flag )
    DUP _RCS.IN-HEAD @ -1 =
    OVER _RCS.OUT-HEAD @ -1 = AND
    OVER _RCS.READY-HEAD @ -1 = AND
    OVER _RCS.ROTATE-SOURCE @ -1 = AND
    OVER _RCS.RETIRED-COUNT @ 0= AND
    SWAP _RCS.REUSABLE-COUNT @ 0= AND ;

: _RECLAIM-TX-ALIASES?  ( store pstore-work reclaim reclaim-work -- flag )
    >R
    R@ RECLAIM-WORK-SIZE 4 PICK PSTORE-SPAN-DISJOINT? 0= IF
        _RECLAIM-DROP3 R> DROP 0 EXIT
    THEN
    DUP RECLAIM-SIZE 4 PICK PSTORE-SPAN-DISJOINT? 0= IF
        _RECLAIM-DROP3 R> DROP 0 EXIT
    THEN
    1 PICK PSTORE-WORK-SIZE R@ RECLAIM-WORK-SIZE MSPAN-OVERLAP? IF
        _RECLAIM-DROP3 R> DROP 0 EXIT
    THEN
    DUP RECLAIM-SIZE R@ RECLAIM-WORK-SIZE MSPAN-OVERLAP? IF
        _RECLAIM-DROP3 R> DROP 0 EXIT
    THEN
    1 PICK PSTORE-WORK-SIZE 2 PICK RECLAIM-SIZE MSPAN-OVERLAP? IF
        _RECLAIM-DROP3 R> DROP 0 EXIT
    THEN
    _RECLAIM-DROP3 R> DROP -1 ;

: _RECLAIM-TX-ISSUED-COUNT  ( store pstore-work -- count status )
    >R
    DUP PSTORE-CURRENT-ROOT@ DUP 0= IF
        2DROP R> DROP -1 PERSIST-S-CONFLICT EXIT
    THEN
    PROOTV.PAGE-COUNT @
    R@ PSTORE-PROPOSED-ROOT@ DUP 0= IF
        DROP 2DROP R> DROP -1 PERSIST-S-BUSY EXIT
    THEN
    PROOTV.PAGE-COUNT @
    R> DROP ROT DROP
    2DUP > IF 2DROP -1 PERSIST-S-CONFLICT EXIT THEN
    SWAP -
    DUP RECLAIM-ALLOCATED-MAX > IF
        DROP -1 PERSIST-S-CAPACITY EXIT
    THEN
    PERSIST-S-OK ;

: _RCW-SEED-ISSUED  ( base count work -- )
    OVER OVER _RCW.ALLOCATED-COUNT !
    -ROT
    0 ?DO
        DUP I + I 3 PICK _RCW.ALLOCATED-ENTRY !
    LOOP
    2DROP ;

: RECLAIM-TX-BEGIN  ( store pstore-work reclaim reclaim-work -- status )
    >R
    2 PICK 2 PICK 2 PICK R@ _RECLAIM-TX-ALIASES? 0= IF
        _RECLAIM-DROP3 R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ RECLAIM-WORK-VALID? 0= IF
        _RECLAIM-DROP3 R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _RCW.ACTIVE @ IF _RECLAIM-DROP3 R> DROP PERSIST-S-BUSY EXIT THEN
    DUP RECLAIM-VALID? 0= IF _RECLAIM-DROP3 R> DROP PERSIST-S-INVALID EXIT THEN
    DUP _RCL.ACTIVE-WORK @ IF
        _RECLAIM-DROP3 R> DROP PERSIST-S-BUSY EXIT
    THEN
    DUP _RCL.AUDIT-WORK @ IF
        _RECLAIM-DROP3 R> DROP PERSIST-S-BUSY EXIT
    THEN
    2 PICK PSTORE-VALID? 0= IF _RECLAIM-DROP3 R> DROP PERSIST-S-INVALID EXIT THEN
    1 PICK PSTORE-WORK-VALID? 0= IF
        _RECLAIM-DROP3 R> DROP PERSIST-S-INVALID EXIT
    THEN
    2 PICK OVER _RCL.STORE @ <> IF
        _RECLAIM-DROP3 R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    2 PICK PSTORE-GENERATION@ OVER _RCL.GENERATION @ <> IF
        _RECLAIM-DROP3 R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    DUP _RCL.AUDITED-GENERATION @ OVER _RCL.GENERATION @ <> IF
        DUP _RCL.STATE _RECLAIM-STATE-CANONICAL-EMPTY? 0= IF
            _RECLAIM-DROP3 R> DROP PERSIST-S-CONFLICT EXIT
        THEN
    THEN
    2 PICK 2 PICK PSTORE-TX-READY? 0= IF
        _RECLAIM-DROP3 R> DROP PERSIST-S-BUSY EXIT
    THEN
    2 PICK PSTORE-GENERATION@ 1 _RECLAIM-ADD? 0= IF
        DROP _RECLAIM-DROP3 R> DROP PERSIST-S-CAPACITY EXIT
    THEN DROP
    2 PICK 2 PICK _RECLAIM-TX-ISSUED-COUNT
    DUP IF
        >R DROP _RECLAIM-DROP3 R> R> DROP EXIT
    THEN
    2DROP
    DUP R@ _RCW.RECLAIM !
    2 PICK R@ _RCW.STORE !
    1 PICK R@ _RCW.PSTORE-WORK !
    DUP _RCL.STATE R@ _RCW.STATE RECLAIM-STATE-SIZE MOVE
    2 PICK PSTORE-GENERATION@ 1 _RECLAIM-ADD? DROP
    R@ _RCW.NEXT-GENERATION !
    0 R@ _RCW.CALLER !
    0 R@ _RCW.TAG !
    0 R@ _RCW.FENCE !
    0 R@ _RCW.FLOOR !
    0 R@ _RCW.REFILL !
    2 PICK PSTORE-CURRENT-ROOT@ PROOTV.PAGE-COUNT @ DUP
        R@ _RCW.BASE-PAGE-COUNT !
    2 PICK PSTORE-PROPOSED-ROOT@ PROOTV.PAGE-COUNT @ OVER -
        R@ _RCW-SEED-ISSUED
    0 R@ _RCW.STAGED-COUNT !
    0 R@ _RCW.DISCARD-COUNT !
    0 R@ _RCW.FINALIZED !
    -1 R@ _RCW.ACTIVE !
    PERSIST-S-OK R@ _RCW.STATUS !
    R@ OVER _RCL.ACTIVE-WORK !
    _RECLAIM-DROP3 R> DROP PERSIST-S-OK ;

\ ---------------------------------------------------------------------
\ Transaction-local validation and checked bucket I/O
\ ---------------------------------------------------------------------

: _RCW-ACTIVE?  ( reclaim-work store pstore-work -- flag )
    >R
    OVER RECLAIM-WORK-VALID? 0= IF 2DROP R> DROP 0 EXIT THEN
    OVER _RCW.ACTIVE @ 0= IF 2DROP R> DROP 0 EXIT THEN
    OVER _RCW.FINALIZED @ IF 2DROP R> DROP 0 EXIT THEN
    OVER _RCW.STATUS @ PERSIST-S-OK <> IF 2DROP R> DROP 0 EXIT THEN
    OVER _RCW.RECLAIM @ _RCL.ACTIVE-WORK @ 2 PICK <> IF
        2DROP R> DROP 0 EXIT
    THEN
    OVER _RCW.STORE @ OVER <> IF 2DROP R> DROP 0 EXIT THEN
    OVER _RCW.PSTORE-WORK @ R@ <> IF 2DROP R> DROP 0 EXIT THEN
    DUP R@ PSTORE-TX-READY? >R 2DROP R> R> DROP ;

\ Once an operation has passed the active-owner gate, any local failure makes
\ the shared PSTORE proposal uncommittable as well as stopping reclaim work.
\ This is a memory-only handoff; callers retain the original layered status
\ and must abort PSTORE before releasing the reclaim owner.
: _RCW-SET-STATUS  ( status work -- status )
    >R
    DUP IF
        DUP R@ _RCW.STORE @ R@ _RCW.PSTORE-WORK @
            PSTORE-TX-POISON DROP
    THEN
    DUP R@ _RCW.STATUS !
    R> DROP ;

: _RCW-PROPOSED-PAGE-COUNT  ( work -- count|-1 )
    _RCW.PSTORE-WORK @ PSTORE-PROPOSED-ROOT@
    DUP IF PROOTV.PAGE-COUNT @ ELSE DROP -1 THEN ;

: _RCW-READ-BUCKET  ( page-id work -- status )
    >R
    DUP R@ _RCW.STORE @ R@ _RCW.PSTORE-WORK @ PSTORE-READ-PAGE-TX
    DUP IF NIP R> DROP EXIT THEN DROP
    R@ _RCW.PSTORE-WORK @ PSTORE-PAGE-PAYLOAD$
    DUP PERSIST-PAGE-PAYLOAD-SIZE <> IF
        2DROP DROP R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    DROP R@ _RCW.BUCKET PERSIST-PAGE-PAYLOAD-SIZE MOVE
    R@ _RCW.BUCKET R@ _RCW-PROPOSED-PAGE-COUNT
        _RECLAIM-BUCKET-VALID? 0= IF
        DROP R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    DROP R> DROP PERSIST-S-OK ;

: _RCW-WRITE-OUTPUT  ( page-id work -- status )
    >R
    R@ _RCW.OUTPUT PERSIST-PAGE-PAYLOAD-SIZE ROT
    R@ _RCW.STORE @ R@ _RCW.PSTORE-WORK @ PSTORE-WRITE-PAGE-TX
    R> DROP ;

: _RCW-STAGED-CONTAINS?  ( page-id work -- flag )
    DUP _RCW.STAGED-COUNT @ 0 ?DO
        OVER I 2 PICK _RCW.STAGED-ENTRY @ = IF
            2DROP -1 UNLOOP EXIT
        THEN
    LOOP
    2DROP 0 ;

: _RCW-ALLOCATED-CONTAINS?  ( page-id work -- flag )
    DUP _RCW.ALLOCATED-COUNT @ 0 ?DO
        OVER I 2 PICK _RCW.ALLOCATED-ENTRY @ = IF
            2DROP -1 UNLOOP EXIT
        THEN
    LOOP
    2DROP 0 ;

: _RCW-DISCARDED-CONTAINS?  ( page-id work -- flag )
    DUP _RCW.DISCARD-COUNT @ 0 ?DO
        OVER I 2 PICK _RCW.DISCARDED-ENTRY @ = IF
            2DROP -1 UNLOOP EXIT
        THEN
    LOOP
    2DROP 0 ;

: _RCW-STAGE-ID  ( page-id work -- status )
    >R
    DUP 0< IF DROP R> DROP PERSIST-S-INVALID EXIT THEN
    R@ _RCW.STAGED-COUNT @ RECLAIM-RETIRED-MAX >= IF
        DROP R> DROP PERSIST-S-CAPACITY EXIT
    THEN
    DUP R@ _RCW-STAGED-CONTAINS? IF
        DROP R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    DUP R@ _RCW.TEMP ! DROP
    R@ _RCW.STAGED-COUNT @ R@ _RCW.RESULT !
    R>                                      ( work )
    DUP _RCW.STAGED-COUNT @ 0 ?DO
        DUP _RCW.RESULT @ OVER _RCW.STAGED-COUNT @ = IF
            I OVER _RCW.STAGED-ENTRY @ OVER _RCW.TEMP @ > IF
                I OVER _RCW.RESULT !
            THEN
        THEN
    LOOP
    DUP _RCW.RESULT @ OVER _RCW.STAGED-ENTRY
    DUP CELL+
    2 PICK _RCW.STAGED-COUNT @ 3 PICK _RCW.RESULT @ - CELLS MOVE
    DUP _RCW.TEMP @ OVER _RCW.RESULT @ 2 PICK _RCW.STAGED-ENTRY !
    1 SWAP _RCW.STAGED-COUNT +!
    PERSIST-S-OK ;

: _RCW-RECORD-ALLOCATION  ( page-id work -- status )
    >R
    R@ _RCW.ALLOCATED-COUNT @ RECLAIM-ALLOCATED-MAX >= IF
        DROP R> DROP PERSIST-S-CAPACITY EXIT
    THEN
    DUP R@ _RCW-ALLOCATED-CONTAINS? IF
        DROP R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    R@ _RCW.ALLOCATED-COUNT @ R@ _RCW.ALLOCATED-ENTRY !
    1 R@ _RCW.ALLOCATED-COUNT +!
    R> DROP PERSIST-S-OK ;

: _RCW-CLAIM-END  ( page-id work status -- status )
    >R
    DUP R> SWAP _RCW-SET-STATUS
    >R 2DROP R> ;

\ Admit the current PSTORE high-water id into the consumer-issued allocation
\ ledger without choosing a reusable id.  This is the neutral bridge for
\ copy-on-write owners that must allocate hidden pages strictly above the
\ durable page range while still sharing the reclaimer's bounded transaction
\ accounting.  The caller must claim immediately before writing that id.
: RECLAIM-CLAIM-HIGH-WATER  ( page-id reclaim-work -- status )
    DUP RECLAIM-WORK-VALID? 0= IF
        2DROP PERSIST-S-INVALID EXIT
    THEN
    DUP DUP _RCW.STORE @ 2 PICK _RCW.PSTORE-WORK @
        _RCW-ACTIVE? 0= IF
        2DROP PERSIST-S-BUSY EXIT
    THEN
    OVER 0< IF PERSIST-S-INVALID _RCW-CLAIM-END EXIT THEN
    OVER OVER _RCW-PROPOSED-PAGE-COUNT <> IF
        PERSIST-S-CONFLICT _RCW-CLAIM-END EXIT
    THEN
    OVER OVER _RCW-RECORD-ALLOCATION
    _RCW-CLAIM-END ;

: _RCW-DISCARD-ID  ( page-id work -- status )
    >R
    R@ _RCW.DISCARD-COUNT @ RECLAIM-DISCARD-MAX >= IF
        DROP R> DROP PERSIST-S-CAPACITY EXIT
    THEN
    DUP R@ _RCW-DISCARDED-CONTAINS? IF
        DROP R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    DUP R@ _RCW.TEMP ! DROP
    R@ _RCW.DISCARD-COUNT @ R@ _RCW.RESULT !
    R>
    DUP _RCW.DISCARD-COUNT @ 0 ?DO
        DUP _RCW.RESULT @ OVER _RCW.DISCARD-COUNT @ = IF
            I OVER _RCW.DISCARDED-ENTRY @ OVER _RCW.TEMP @ > IF
                I OVER _RCW.RESULT !
            THEN
        THEN
    LOOP
    DUP _RCW.RESULT @ OVER _RCW.DISCARDED-ENTRY
    DUP CELL+
    2 PICK _RCW.DISCARD-COUNT @ 3 PICK _RCW.RESULT @ - CELLS MOVE
    DUP _RCW.TEMP @ OVER _RCW.RESULT @ 2 PICK _RCW.DISCARDED-ENTRY !
    1 SWAP _RCW.DISCARD-COUNT +!
    PERSIST-S-OK ;

: _RCW-OUTPUT-HEADER  ( kind generation count next work -- )
    >R
    R@ _RCW.OUTPUT PERSIST-PAGE-PAYLOAD-SIZE 0 FILL
    _RECLAIM-BUCKET-MAGIC R@ _RCW.OUTPUT _RCB.MAGIC !
    3 PICK R@ _RCW.OUTPUT _RCB.KIND !
    2 PICK R@ _RCW.OUTPUT _RCB.GENERATION !
    1 PICK R@ _RCW.OUTPUT _RCB.COUNT !
    DUP R@ _RCW.OUTPUT _RCB.NEXT !
    _RECLAIM-DROP4 R> DROP ;

: _RCW-MOVE>OUTPUT  ( count work -- )
    OVER 0 ?DO
        I OVER _RCW.MOVE-ENTRY @ I 2 PICK _RCW.OUTPUT _RCB.ENTRY !
    LOOP
    2DROP ;

: _RCW-RESERVE-BLOCKED  ( work -- page-id status )
    -1 OVER _RCW.REQUESTED !
    DROP -1 PERSIST-S-CAPACITY ;

\ The proposal's high-water id.  It is only physically claimed when its
\ consumer writes it and advances PSTORE's proposed page count; until then
\ it remains present in the issued ledger.  Refuse to hand that same
\ reservation to another consumer or to an internal metadata or
\ maintenance path.
: _RCW-HIGH-WATER-ID  ( work -- page-id status )
    DUP _RCW-PROPOSED-PAGE-COUNT DUP 0< IF
        2DROP -1 PERSIST-S-CONFLICT EXIT
    THEN
    DUP 2 PICK _RCW-ALLOCATED-CONTAINS? IF
        2DROP -1 PERSIST-S-CONFLICT EXIT
    THEN
    NIP PERSIST-S-OK ;

\ Select the next reusable id, or the high-water id when no more reusable
\ ids than the transaction's floor remain.  Reserve is the number of additional retire
\ slots the enclosing metadata operation still needs after this allocation.
\ REQUESTED retains that nonnegative reserve on every ordinary failure and is
\ changed to -1 only after a fully validated final READY entry is rejected
\ solely because retiring its bucket would invade the reserve.
: _RCW-ALLOCATE-ID  ( reserve work -- page-id status )
    >R
    DUP 0< IF DROP R> DROP -1 PERSIST-S-INVALID EXIT THEN
    DUP R@ _RCW.REQUESTED !
    R@ _RCW.STAGED-COUNT @ SWAP _RECLAIM-ADD? 0= IF
        DROP R> DROP -1 PERSIST-S-CAPACITY EXIT
    THEN
    DUP RECLAIM-RETIRED-MAX > IF
        DROP R> DROP -1 PERSIST-S-CAPACITY EXIT
    THEN
    DROP
    R@ _RCW.STATE _RCS.READY-HEAD @ DUP -1 = IF
        DROP
        R@ _RCW.STATE _RCS.READY-INDEX @ IF
            R> DROP -1 PERSIST-S-CORRUPT EXIT
        THEN
        R@ _RCW.STATE _RCS.REUSABLE-COUNT @ IF
            R> DROP -1 PERSIST-S-CORRUPT EXIT
        THEN
        R> _RCW-HIGH-WATER-ID EXIT
    THEN
    R@ _RCW.STATE _RCS.REUSABLE-COUNT @ R@ _RCW.FLOOR @ <= IF
        DROP R> _RCW-HIGH-WATER-ID EXIT
    THEN
    DUP R@ _RCW.TEMP !
    \ The bucket read takes the page id, failed or not.
    R@ _RCW-READ-BUCKET DUP IF
        -1 SWAP R> DROP EXIT
    THEN DROP
    R@ _RCW.BUCKET _RCB.KIND @ _RECLAIM-BUCKET-READY <> IF
        R> DROP -1 PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCW.STATE _RCS.READY-INDEX @ DUP
    R@ _RCW.BUCKET _RCB.COUNT @ >= IF
        DROP R> DROP -1 PERSIST-S-CORRUPT EXIT
    THEN
    DUP R@ _RCW.BUCKET _RCB.ENTRY @ R@ _RCW.RESULT !
    R@ _RCW.RESULT @ R@ _RCW.TEMP @ = IF
        DROP R> DROP -1 PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCW.RESULT @ R@ _RCW.BASE-PAGE-COUNT @ >= IF
        DROP R> DROP -1 PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCW.RESULT @ R@ _RCW-STAGED-CONTAINS? IF
        DROP R> DROP -1 PERSIST-S-CONFLICT EXIT
    THEN
    R@ _RCW.RESULT @ R@ _RCW-ALLOCATED-CONTAINS? IF
        DROP R> DROP -1 PERSIST-S-CONFLICT EXIT
    THEN
    R@ _RCW.STATE _RCS.REUSABLE-COUNT @ 0> 0= IF
        DROP R> DROP -1 PERSIST-S-CORRUPT EXIT
    THEN
    1+ R@ _RCW.BUCKET _RCB.COUNT @ = IF
        R@ _RCW.TEMP @ R@ _RCW-STAGED-CONTAINS? IF
            R> DROP -1 PERSIST-S-CORRUPT EXIT
        THEN
        R@ _RCW.STAGED-COUNT @ R@ _RCW.REQUESTED @ _RECLAIM-ADD?
        0= IF
            DROP R@ _RCW-RESERVE-BLOCKED R> DROP EXIT
        THEN
        1 _RECLAIM-ADD? 0= IF
            DROP R@ _RCW-RESERVE-BLOCKED R> DROP EXIT
        THEN
        RECLAIM-RETIRED-MAX > IF
            R@ _RCW-RESERVE-BLOCKED R> DROP EXIT
        THEN
    THEN
    -1 R@ _RCW.STATE _RCS.REUSABLE-COUNT +!
    R@ _RCW.STATE _RCS.READY-INDEX @ 1+
        R@ _RCW.BUCKET _RCB.COUNT @ = IF
        R@ _RCW.BUCKET _RCB.NEXT @ R@ _RCW.STATE _RCS.READY-HEAD !
        R@ _RCW.BUCKET _RCB.NEXT-INDEX @
            R@ _RCW.STATE _RCS.READY-INDEX !
        R@ _RCW.RESULT @
        R@ _RCW.TEMP @ R@ _RCW-STAGE-ID DUP IF
            >R DROP -1 R> R> DROP EXIT
        THEN DROP
    ELSE
        1 R@ _RCW.STATE _RCS.READY-INDEX +!
        R@ _RCW.RESULT @
    THEN
    PERSIST-S-OK R> DROP ;

: RECLAIM-ALLOCATE
  ( reclaim-context store pstore-work -- page-id status )
    >R
    OVER OVER R@ _RCW-ACTIVE? 0= IF
        2DROP R> DROP -1 PERSIST-S-BUSY EXIT
    THEN
    OVER _RCW.ALLOCATED-COUNT @ RECLAIM-ALLOCATED-MAX >= IF
        PERSIST-S-CAPACITY 2 PICK _RCW-SET-STATUS DROP
        2DROP R> DROP -1 PERSIST-S-CAPACITY EXIT
    THEN
    0 2 PICK _RCW-ALLOCATE-ID
    DUP 0= IF
        DROP DUP 3 PICK _RCW-RECORD-ALLOCATION
    THEN
    DUP 4 PICK _RCW-SET-STATUS DROP
    2SWAP 2DROP R> DROP ;

: _RCW-PROTECTED-END
  ( reserve reclaim-context store page-id status -- page-id status )
    DUP 4 PICK _RCW-SET-STATUS DROP
    2SWAP 2DROP ROT DROP ;

\ Allocate a consumer page while preserving an exact retirement-ledger
\ promise for later work in this transaction.  A non-final READY entry is
\ still preferred.  When consuming the final entry would itself retire that
\ READY bucket and exceed the promise, allocation instead reserves the exact
\ PSTORE high-water id without changing the READY cursor or staged ledger.
: RECLAIM-ALLOCATE-PROTECTED
  ( future-retirement-reserve reclaim-context store pstore-work -- page-id status )
    >R
    OVER OVER R@ _RCW-ACTIVE? 0= IF
        _RECLAIM-DROP3 R> DROP -1 PERSIST-S-BUSY EXIT
    THEN
    2 PICK DUP 0< SWAP RECLAIM-RETIRED-MAX > OR IF
        -1 PERSIST-S-INVALID _RCW-PROTECTED-END
        R> DROP EXIT
    THEN
    OVER _RCW.ALLOCATED-COUNT @ RECLAIM-ALLOCATED-MAX >= IF
        -1 PERSIST-S-CAPACITY _RCW-PROTECTED-END
        R> DROP EXIT
    THEN
    OVER _RCW.STAGED-COUNT @ 3 PICK _RECLAIM-ADD? 0= IF
        DROP -1 PERSIST-S-CAPACITY _RCW-PROTECTED-END
        R> DROP EXIT
    THEN
    DUP RECLAIM-RETIRED-MAX > IF
        DROP -1 PERSIST-S-CAPACITY _RCW-PROTECTED-END
        R> DROP EXIT
    THEN
    DROP
    2 PICK 2 PICK _RCW-ALLOCATE-ID
    DUP PERSIST-S-CAPACITY = IF
        3 PICK _RCW.REQUESTED @ -1 = IF
            2DROP
            OVER _RCW-HIGH-WATER-ID
        THEN
    THEN
    DUP 0= IF
        DROP DUP 3 PICK _RCW-RECORD-ALLOCATION
    THEN
    _RCW-PROTECTED-END R> DROP ;

: _RCW-RETIRE-SPAN?  ( page-ids-a count work -- flag )
    >R
    DUP 0= IF
        DROP 0= R> DROP EXIT
    THEN
    DUP 0< IF 2DROP R> DROP 0 EXIT THEN
    CELLS
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP R> DROP 0 EXIT THEN
    2DUP R@ RECLAIM-WORK-SIZE MSPAN-OVERLAP? IF
        2DROP R> DROP 0 EXIT
    THEN
    2DUP R@ _RCW.RECLAIM @ RECLAIM-SIZE MSPAN-OVERLAP? IF
        2DROP R> DROP 0 EXIT
    THEN
    R@ _RCW.STORE @ PSTORE-SPAN-DISJOINT? R> DROP ;

: _RCW-RETIRE-END  ( page-ids-a count work status -- status )
    >R DUP R> SWAP _RCW-SET-STATUS
    >R _RECLAIM-DROP3 R> ;

\ State this transaction's generations in the caller's space: TAG is what its
\ retirements wait for and FENCE what both of the caller's root slots have
\ reached.  Call it right after RECLAIM-TX-BEGIN.  An empty state takes the
\ caller's space; a state in the physical space with pages in it conflicts.
: RECLAIM-TX-GENERATIONS!  ( tag fence reclaim-work -- status )
    DUP RECLAIM-WORK-VALID? 0= IF _RECLAIM-DROP3 PERSIST-S-INVALID EXIT THEN
    DUP DUP _RCW.STORE @ 2 PICK _RCW.PSTORE-WORK @
        _RCW-ACTIVE? 0= IF _RECLAIM-DROP3 PERSIST-S-BUSY EXIT THEN
    DUP _RCW.STAGED-COUNT @ OVER _RCW.DISCARD-COUNT @ OR IF
        _RECLAIM-DROP3 PERSIST-S-CONFLICT EXIT
    THEN
    OVER 0< 3 PICK 0> 0= OR IF _RECLAIM-DROP3 PERSIST-S-INVALID EXIT THEN
    2 PICK 2 PICK <= IF _RECLAIM-DROP3 PERSIST-S-INVALID EXIT THEN
    DUP _RCW.STATE _RCS.SPACE @ RECLAIM-SPACE-CALLER <> IF
        DUP _RCW.STATE _RECLAIM-STATE-EMPTY? 0= IF
            _RECLAIM-DROP3 PERSIST-S-CONFLICT EXIT
        THEN
        RECLAIM-SPACE-CALLER OVER _RCW.STATE _RCS.SPACE !
    THEN
    >R R@ _RCW.FENCE ! R@ _RCW.TAG ! -1 R> _RCW.CALLER !
    PERSIST-S-OK ;

\ Keep PAGES reusable pages for the caller's later transactions.  While no
\ more than PAGES are reusable, allocation in this transaction, its own
\ bucket pages included, takes the high-water id, and a step promotes
\ until PAGES plus its requested count are reusable.  Each transaction
\ begins at zero, which lets allocation use every reusable page.
: RECLAIM-TX-FLOOR!  ( pages reclaim-work -- status )
    DUP RECLAIM-WORK-VALID? 0= IF 2DROP PERSIST-S-INVALID EXIT THEN
    DUP DUP _RCW.STORE @ 2 PICK _RCW.PSTORE-WORK @
        _RCW-ACTIVE? 0= IF 2DROP PERSIST-S-BUSY EXIT THEN
    OVER 0< IF 2DROP PERSIST-S-INVALID EXIT THEN
    OVER RECLAIM-MAX-BATCH _RECLAIM-ADD? NIP 0= IF
        2DROP PERSIST-S-INVALID EXIT
    THEN
    _RCW.FLOOR ! PERSIST-S-OK ;

\ Promote for PAGES reusable pages the caller's later transactions keep,
\ where this transaction's floor is lower: a step promotes until PAGES
\ plus its requested count are reusable, while allocation leaves only the
\ floor alone.  A transaction that may spend the pages kept for later ones
\ thus readies the pages that replace them as their fence passes.  Each
\ transaction begins at zero.
: RECLAIM-TX-REFILL!  ( pages reclaim-work -- status )
    DUP RECLAIM-WORK-VALID? 0= IF 2DROP PERSIST-S-INVALID EXIT THEN
    DUP DUP _RCW.STORE @ 2 PICK _RCW.PSTORE-WORK @
        _RCW-ACTIVE? 0= IF 2DROP PERSIST-S-BUSY EXIT THEN
    OVER 0< IF 2DROP PERSIST-S-INVALID EXIT THEN
    OVER RECLAIM-MAX-BATCH _RECLAIM-ADD? NIP 0= IF
        2DROP PERSIST-S-INVALID EXIT
    THEN
    _RCW.REFILL ! PERSIST-S-OK ;

: RECLAIM-RETIRE-BATCH  ( page-ids-a count reclaim-work -- status )
    DUP RECLAIM-WORK-VALID? 0= IF
        _RECLAIM-DROP3 PERSIST-S-INVALID EXIT
    THEN
    DUP DUP _RCW.STORE @ 2 PICK _RCW.PSTORE-WORK @
        _RCW-ACTIVE? 0= IF
        _RECLAIM-DROP3 PERSIST-S-BUSY EXIT
    THEN
    1 PICK DUP 0< SWAP RECLAIM-MAX-BATCH > OR IF
        PERSIST-S-INVALID _RCW-RETIRE-END EXIT
    THEN
    2 PICK 2 PICK 2 PICK _RCW-RETIRE-SPAN? 0= IF
        PERSIST-S-INVALID _RCW-RETIRE-END EXIT
    THEN
    DUP _RCW.STAGED-COUNT @ 2 PICK _RECLAIM-ADD? 0= IF
        DROP PERSIST-S-CAPACITY _RCW-RETIRE-END EXIT
    THEN
    RECLAIM-RETIRED-MAX > IF
        PERSIST-S-CAPACITY _RCW-RETIRE-END EXIT
    THEN
    1 PICK 0 ?DO
        I CELLS 3 PICK + @
        DUP 0< IF
            DROP PERSIST-S-INVALID _RCW-RETIRE-END UNLOOP EXIT
        THEN
        DUP 2 PICK _RCW.BASE-PAGE-COUNT @ >= IF
            DROP PERSIST-S-CONFLICT _RCW-RETIRE-END UNLOOP EXIT
        THEN
        DUP 2 PICK _RCW-ALLOCATED-CONTAINS? IF
            DROP PERSIST-S-CONFLICT _RCW-RETIRE-END UNLOOP EXIT
        THEN
        DUP 2 PICK _RCW-STAGED-CONTAINS? IF
            DROP PERSIST-S-CONFLICT _RCW-RETIRE-END UNLOOP EXIT
        THEN
        I 0 ?DO
            I CELLS 4 PICK + @ OVER = IF
                DROP PERSIST-S-CONFLICT _RCW-RETIRE-END
                UNLOOP UNLOOP EXIT
            THEN
        LOOP
        DROP
    LOOP
    1 PICK 0 ?DO
        I CELLS 3 PICK + @ 1 PICK _RCW-STAGE-ID
        DUP IF _RCW-RETIRE-END UNLOOP EXIT THEN DROP
    LOOP
    PERSIST-S-OK _RCW-RETIRE-END ;

: RECLAIM-DISCARD-BATCH  ( page-ids-a count reclaim-work -- status )
    DUP RECLAIM-WORK-VALID? 0= IF
        _RECLAIM-DROP3 PERSIST-S-INVALID EXIT
    THEN
    DUP DUP _RCW.STORE @ 2 PICK _RCW.PSTORE-WORK @
        _RCW-ACTIVE? 0= IF
        _RECLAIM-DROP3 PERSIST-S-BUSY EXIT
    THEN
    1 PICK DUP 0< SWAP RECLAIM-MAX-BATCH > OR IF
        PERSIST-S-INVALID _RCW-RETIRE-END EXIT
    THEN
    2 PICK 2 PICK 2 PICK _RCW-RETIRE-SPAN? 0= IF
        PERSIST-S-INVALID _RCW-RETIRE-END EXIT
    THEN
    DUP _RCW.DISCARD-COUNT @ 2 PICK _RECLAIM-ADD? 0= IF
        DROP PERSIST-S-CAPACITY _RCW-RETIRE-END EXIT
    THEN
    RECLAIM-DISCARD-MAX > IF
        PERSIST-S-CAPACITY _RCW-RETIRE-END EXIT
    THEN
    1 PICK 0 ?DO
        I CELLS 3 PICK + @
        DUP 0< IF
            DROP PERSIST-S-INVALID _RCW-RETIRE-END UNLOOP EXIT
        THEN
        DUP 2 PICK _RCW-PROPOSED-PAGE-COUNT >= IF
            DROP PERSIST-S-CONFLICT _RCW-RETIRE-END UNLOOP EXIT
        THEN
        DUP 2 PICK _RCW-ALLOCATED-CONTAINS? 0= IF
            DROP PERSIST-S-CONFLICT _RCW-RETIRE-END UNLOOP EXIT
        THEN
        DUP 2 PICK _RCW-DISCARDED-CONTAINS? IF
            DROP PERSIST-S-CONFLICT _RCW-RETIRE-END UNLOOP EXIT
        THEN
        I 0 ?DO
            I CELLS 4 PICK + @ OVER = IF
                DROP PERSIST-S-CONFLICT _RCW-RETIRE-END
                UNLOOP UNLOOP EXIT
            THEN
        LOOP
        DROP
    LOOP
    1 PICK 0 ?DO
        I CELLS 3 PICK + @ 1 PICK _RCW-DISCARD-ID
        DUP IF _RCW-RETIRE-END UNLOOP EXIT THEN DROP
    LOOP
    PERSIST-S-OK _RCW-RETIRE-END ;

: RECLAIM-FREE-BATCH  ( page-ids-a count reclaim-work -- status )
    DUP RECLAIM-WORK-VALID? 0= IF
        _RECLAIM-DROP3 PERSIST-S-INVALID EXIT
    THEN
    DUP DUP _RCW.STORE @ 2 PICK _RCW.PSTORE-WORK @
        _RCW-ACTIVE? 0= IF
        _RECLAIM-DROP3 PERSIST-S-BUSY EXIT
    THEN
    1 PICK DUP 0< SWAP RECLAIM-MAX-BATCH > OR IF
        PERSIST-S-INVALID _RCW-RETIRE-END EXIT
    THEN
    2 PICK 2 PICK 2 PICK _RCW-RETIRE-SPAN? 0= IF
        PERSIST-S-INVALID _RCW-RETIRE-END EXIT
    THEN
    DUP _RCW.DISCARD-COUNT @ 2 PICK _RECLAIM-ADD? 0= IF
        DROP PERSIST-S-CAPACITY _RCW-RETIRE-END EXIT
    THEN
    RECLAIM-DISCARD-MAX > IF
        PERSIST-S-CAPACITY _RCW-RETIRE-END EXIT
    THEN
    1 PICK 0 ?DO
        I CELLS 3 PICK + @
        DUP 0< IF
            DROP PERSIST-S-INVALID _RCW-RETIRE-END UNLOOP EXIT
        THEN
        DUP 2 PICK _RCW-PROPOSED-PAGE-COUNT >= IF
            DROP PERSIST-S-CONFLICT _RCW-RETIRE-END UNLOOP EXIT
        THEN
        DUP 2 PICK _RCW-STAGED-CONTAINS? IF
            DROP PERSIST-S-CONFLICT _RCW-RETIRE-END UNLOOP EXIT
        THEN
        DUP 2 PICK _RCW-DISCARDED-CONTAINS? IF
            DROP PERSIST-S-CONFLICT _RCW-RETIRE-END UNLOOP EXIT
        THEN
        I 0 ?DO
            I CELLS 4 PICK + @ OVER = IF
                DROP PERSIST-S-CONFLICT _RCW-RETIRE-END
                UNLOOP UNLOOP EXIT
            THEN
        LOOP
        DROP
    LOOP
    1 PICK 0 ?DO
        I CELLS 3 PICK + @ 1 PICK _RCW-DISCARD-ID
        DUP IF _RCW-RETIRE-END UNLOOP EXIT THEN DROP
    LOOP
    PERSIST-S-OK _RCW-RETIRE-END ;

\ Atomically classify an unreachable mixed path.  Pages issued by this
\ proposal become immediate discards; all other accepted ids must be below
\ the transaction's committed base and become two-root-fenced retirements.
: RECLAIM-RELEASE-BATCH  ( page-ids-a count reclaim-work -- status )
    DUP RECLAIM-WORK-VALID? 0= IF
        _RECLAIM-DROP3 PERSIST-S-INVALID EXIT
    THEN
    DUP DUP _RCW.STORE @ 2 PICK _RCW.PSTORE-WORK @
        _RCW-ACTIVE? 0= IF
        _RECLAIM-DROP3 PERSIST-S-BUSY EXIT
    THEN
    1 PICK DUP 0< SWAP RECLAIM-MAX-BATCH > OR IF
        PERSIST-S-INVALID _RCW-RETIRE-END EXIT
    THEN
    2 PICK 2 PICK 2 PICK _RCW-RETIRE-SPAN? 0= IF
        PERSIST-S-INVALID _RCW-RETIRE-END EXIT
    THEN
    0 OVER _RCW.SOURCE !
    0 OVER _RCW.MOVED !
    1 PICK 0 ?DO
        I CELLS 3 PICK + @
        DUP 0< IF
            DROP PERSIST-S-INVALID _RCW-RETIRE-END UNLOOP EXIT
        THEN
        DUP 2 PICK _RCW-PROPOSED-PAGE-COUNT >= IF
            DROP PERSIST-S-CONFLICT _RCW-RETIRE-END UNLOOP EXIT
        THEN
        DUP 2 PICK _RCW-ALLOCATED-CONTAINS? IF
            DUP 2 PICK _RCW-DISCARDED-CONTAINS? IF
                DROP PERSIST-S-CONFLICT _RCW-RETIRE-END UNLOOP EXIT
            THEN
            1 2 PICK _RCW.MOVED +!
        ELSE
            DUP 2 PICK _RCW.BASE-PAGE-COUNT @ >= IF
                DROP PERSIST-S-CONFLICT _RCW-RETIRE-END UNLOOP EXIT
            THEN
            DUP 2 PICK _RCW-STAGED-CONTAINS? IF
                DROP PERSIST-S-CONFLICT _RCW-RETIRE-END UNLOOP EXIT
            THEN
            1 2 PICK _RCW.SOURCE +!
        THEN
        I 0 ?DO
            I CELLS 4 PICK + @ OVER = IF
                DROP PERSIST-S-CONFLICT _RCW-RETIRE-END
                UNLOOP UNLOOP EXIT
            THEN
        LOOP
        DROP
    LOOP
    DUP _RCW.STAGED-COUNT @ OVER _RCW.SOURCE @ _RECLAIM-ADD? 0= IF
        DROP PERSIST-S-CAPACITY _RCW-RETIRE-END EXIT
    THEN
    RECLAIM-RETIRED-MAX > IF
        PERSIST-S-CAPACITY _RCW-RETIRE-END EXIT
    THEN
    DUP _RCW.DISCARD-COUNT @ OVER _RCW.MOVED @ _RECLAIM-ADD? 0= IF
        DROP PERSIST-S-CAPACITY _RCW-RETIRE-END EXIT
    THEN
    RECLAIM-DISCARD-MAX > IF
        PERSIST-S-CAPACITY _RCW-RETIRE-END EXIT
    THEN
    1 PICK 0 ?DO
        I CELLS 3 PICK + @
        DUP 2 PICK _RCW-ALLOCATED-CONTAINS? IF
            1 PICK _RCW-DISCARD-ID
        ELSE
            1 PICK _RCW-STAGE-ID
        THEN
        DUP IF _RCW-RETIRE-END UNLOOP EXIT THEN DROP
    LOOP
    PERSIST-S-OK _RCW-RETIRE-END ;

\ ---------------------------------------------------------------------
\ Incremental pending rotation and fence-bounded promotion
\ ---------------------------------------------------------------------

: _RCW-OUTPUT-CONTAINS?  ( page-id work -- flag )
    DUP _RCW.OUTPUT _RCB.COUNT @ 0 ?DO
        OVER I 2 PICK _RCW.OUTPUT _RCB.ENTRY @ = IF
            2DROP -1 UNLOOP EXIT
        THEN
    LOOP
    2DROP 0 ;

: _RCW-START-ROTATION  ( work -- )
    DUP _RCW.STATE _RCS.IN-HEAD @ OVER _RCW.STATE _RCS.ROTATE-SOURCE !
    -1 OVER _RCW.STATE _RCS.IN-HEAD !
    -1 OVER _RCW.STATE _RCS.ROTATE-BUILD !
    -1 SWAP _RCW.STATE _RCS.ROTATING ! ;

: _RCW-ROTATE-ONE  ( work -- moved status )
    >R
    R@ _RCW.STATE _RCS.ROTATE-SOURCE @ DUP 0< IF
        DROP R> DROP 0 PERSIST-S-CORRUPT EXIT
    THEN
    DUP R@ _RCW.SOURCE !
    R@ _RCW-READ-BUCKET DUP IF
        >R 0 R> R> DROP EXIT
    THEN DROP
    R@ _RCW.BUCKET _RCB.KIND @ _RECLAIM-BUCKET-PENDING <> IF
        R> DROP 0 PERSIST-S-CORRUPT EXIT
    THEN
    \ The allocator also uses BUCKET to inspect a reusable-id bucket.  Save
    \ the pending source before allocating so ready-backed metadata reuse
    \ cannot replace the payload that rotation is meant to copy.
    R@ _RCW.BUCKET R@ _RCW.OUTPUT PERSIST-PAGE-PAYLOAD-SIZE MOVE
    R@ _RCW.BUCKET _RCB.NEXT @ R@ _RCW.MOVED !
    R@ _RCW.SOURCE @ R@ _RCW-OUTPUT-CONTAINS? IF
        R> DROP 0 PERSIST-S-CORRUPT EXIT
    THEN
    1 R@ _RCW-ALLOCATE-ID
    DUP IF >R DROP 0 R> R> DROP EXIT THEN DROP
    DUP R@ _RCW.RESULT ! DROP
    R@ _RCW.RESULT @ R@ _RCW.SOURCE @ = IF
        R> DROP 0 PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCW.RESULT @ R@ _RCW-OUTPUT-CONTAINS? IF
        R> DROP 0 PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCW.STATE _RCS.ROTATE-BUILD @
        R@ _RCW.OUTPUT _RCB.NEXT !
    R@ _RCW.RESULT @ R@ _RCW-WRITE-OUTPUT DUP IF
        R> DROP 0 SWAP EXIT
    THEN DROP
    R@ _RCW.RESULT @ R@ _RCW.STATE _RCS.ROTATE-BUILD !
    R@ _RCW.MOVED @
        R@ _RCW.STATE _RCS.ROTATE-SOURCE !
    R@ _RCW.SOURCE @ R@ _RCW-STAGE-ID DUP IF
        R> DROP 0 SWAP EXIT
    THEN DROP
    R@ _RCW.STATE _RCS.ROTATE-SOURCE @ -1 = IF
        R@ _RCW.STATE _RCS.ROTATE-BUILD @
            R@ _RCW.STATE _RCS.OUT-HEAD !
        0 R@ _RCW.STATE _RCS.OUT-INDEX !
        -1 R@ _RCW.STATE _RCS.ROTATE-SOURCE !
        -1 R@ _RCW.STATE _RCS.ROTATE-BUILD !
        0 R@ _RCW.STATE _RCS.ROTATING !
    THEN
    R> DROP 0 PERSIST-S-OK ;

: _RCW-COPY-PROMOTION  ( work -- )
    DUP _RCW.MOVED @ 0 ?DO
        DUP _RCW.STATE _RCS.OUT-INDEX @ I +
        OVER _RCW.BUCKET _RCB.ENTRY @
        I 2 PICK _RCW.MOVE-ENTRY !
    LOOP
    DROP ;

: _RCW-PROMOTE  ( requested work -- moved status )
    >R
    R@ _RCW.STATE _RCS.READY-HEAD @ -1 = IF
        R@ _RCW.STATE _RCS.READY-INDEX @ IF
            DROP R> DROP 0 PERSIST-S-CORRUPT EXIT
        THEN
        R@ _RCW.STATE _RCS.REUSABLE-COUNT @ IF
            DROP R> DROP 0 PERSIST-S-CORRUPT EXIT
        THEN
    ELSE
        R@ _RCW.STATE _RCS.REUSABLE-COUNT @ 0> 0= IF
            DROP R> DROP 0 PERSIST-S-CORRUPT EXIT
        THEN
    THEN
    \ Treat requested, above the transaction's floor or the refill when
    \ that is higher, as a ready-population low-water as well as the
    \ maximum number of ids moved by this call.  A partial ready bucket
    \ must not stall maintenance while one new pending bucket is finalized
    \ per transaction.
    R@ _RCW.STATE _RCS.REUSABLE-COUNT @ OVER
        R@ _RCW.FLOOR @ R@ _RCW.REFILL @ MAX + >= IF
        DROP R> DROP 0 PERSIST-S-OK EXIT
    THEN
    R@ _RCW.STATE _RCS.OUT-HEAD @ DUP 0< IF
        DROP DROP R> DROP 0 PERSIST-S-OK EXIT
    THEN
    DUP R@ _RCW.SOURCE !
    R@ _RCW-READ-BUCKET DUP IF
        >R DROP 0 R> R> DROP EXIT
    THEN DROP
    R@ _RCW.BUCKET _RCB.KIND @ _RECLAIM-BUCKET-PENDING <> IF
        DROP R> DROP 0 PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCW-FENCE@ DUP 0= IF
        2DROP R> DROP 0 PERSIST-S-OK EXIT
    THEN
    R@ _RCW.BUCKET _RCB.GENERATION @ < IF
        DROP R> DROP 0 PERSIST-S-OK EXIT
    THEN
    R@ _RCW.STATE _RCS.OUT-INDEX @ DUP
        R@ _RCW.BUCKET _RCB.COUNT @ >= IF
        DROP DROP R> DROP 0 PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCW.BUCKET _RCB.COUNT @ SWAP - MIN
    DUP R@ _RCW.MOVED !
    R@ _RCW.STATE _RCS.RETIRED-COUNT @ OVER < IF
        DROP R> DROP 0 PERSIST-S-CORRUPT EXIT
    THEN
    DROP
    R@ _RCW-COPY-PROMOTION
    \ Allocation may inspect a ready bucket in the shared BUCKET scratch.
    \ Preserve the pending source until its count and next link are captured.
    R@ _RCW.BUCKET R@ _RCW.OUTPUT PERSIST-PAGE-PAYLOAD-SIZE MOVE
    R@ _RCW.SOURCE @ R@ _RCW-OUTPUT-CONTAINS? IF
        R> DROP 0 PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCW.STATE _RCS.OUT-INDEX @ R@ _RCW.MOVED @ +
        R@ _RCW.OUTPUT _RCB.COUNT @ = IF 1 ELSE 0 THEN
    R@ _RCW-ALLOCATE-ID
    DUP IF >R DROP 0 R> R> DROP EXIT THEN DROP
    DUP R@ _RCW.RESULT ! DROP
    R@ _RCW.RESULT @ R@ _RCW.SOURCE @ = IF
        R> DROP 0 PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCW.RESULT @ R@ _RCW-OUTPUT-CONTAINS? IF
        R> DROP 0 PERSIST-S-CORRUPT EXIT
    THEN
    R@ _RCW.OUTPUT _RCB.COUNT @ R@ _RCW.TEMP !
    R@ _RCW.OUTPUT _RCB.NEXT @ R@ _RCW.REQUESTED !
    _RECLAIM-BUCKET-READY 0 R@ _RCW.MOVED @
        R@ _RCW.STATE _RCS.READY-HEAD @ R@
        _RCW-OUTPUT-HEADER
    R@ _RCW.STATE _RCS.READY-INDEX @
        R@ _RCW.OUTPUT _RCB.NEXT-INDEX !
    R@ _RCW.MOVED @ R@ _RCW-MOVE>OUTPUT
    R@ _RCW.RESULT @ R@ _RCW-WRITE-OUTPUT DUP IF
        R> DROP 0 SWAP EXIT
    THEN DROP
    R@ _RCW.MOVED @ R@ _RCW.STATE _RCS.REUSABLE-COUNT @
        _RECLAIM-ADD? 0= IF
        DROP R> DROP 0 PERSIST-S-CAPACITY EXIT
    THEN
    R@ _RCW.STATE _RCS.REUSABLE-COUNT !
    R@ _RCW.MOVED @ NEGATE R@ _RCW.STATE _RCS.RETIRED-COUNT +!
    R@ _RCW.RESULT @ R@ _RCW.STATE _RCS.READY-HEAD !
    0 R@ _RCW.STATE _RCS.READY-INDEX !
    R@ _RCW.STATE _RCS.OUT-INDEX @ R@ _RCW.MOVED @ +
        R@ _RCW.TEMP @ = IF
        R@ _RCW.REQUESTED @ R@ _RCW.STATE _RCS.OUT-HEAD !
        0 R@ _RCW.STATE _RCS.OUT-INDEX !
        R@ _RCW.SOURCE @ R@ _RCW-STAGE-ID DUP IF
            R> DROP 0 SWAP EXIT
        THEN DROP
    ELSE
        R@ _RCW.MOVED @ R@ _RCW.STATE _RCS.OUT-INDEX +!
    THEN
    R@ _RCW.MOVED @ PERSIST-S-OK R> DROP ;

: _RCW-STEP-END  ( max-pages work moved status -- moved status )
    >R OVER R> SWAP _RCW-SET-STATUS
    2SWAP 2DROP ;

: RECLAIM-STEP  ( max-pages reclaim-work -- moved status )
    DUP RECLAIM-WORK-VALID? 0= IF
        2DROP 0 PERSIST-S-INVALID EXIT
    THEN
    DUP DUP _RCW.STORE @ 2 PICK _RCW.PSTORE-WORK @
        _RCW-ACTIVE? 0= IF
        2DROP 0 PERSIST-S-BUSY EXIT
    THEN
    DUP _RCW-SPACE-OK? 0= IF
        2DROP 0 PERSIST-S-CONFLICT EXIT
    THEN
    OVER DUP 0< SWAP RECLAIM-MAX-BATCH > OR IF
        0 PERSIST-S-INVALID _RCW-STEP-END EXIT
    THEN
    OVER 0= IF 0 PERSIST-S-OK _RCW-STEP-END EXIT THEN
    DUP _RCW.STATE _RCS.OUT-HEAD @ -1 = IF
        DUP _RCW.STATE _RCS.ROTATING @ 0= IF
            DUP _RCW.STATE _RCS.IN-HEAD @ -1 = IF
                0 PERSIST-S-OK _RCW-STEP-END EXIT
            THEN
            DUP _RCW-START-ROTATION
        THEN
        DUP _RCW-ROTATE-ONE
        _RCW-STEP-END EXIT
    THEN
    OVER OVER _RCW-PROMOTE
    _RCW-STEP-END ;

\ ---------------------------------------------------------------------
\ Proposal finalization, state export, adoption, and abort
\ ---------------------------------------------------------------------

: _RCW-FINAL-END  ( work status -- status )
    SWAP _RCW-SET-STATUS ;

: _RCW-RESTORE-STATE  ( work -- )
    DUP _RCW.SAVED-STATE OVER _RCW.STATE RECLAIM-STATE-SIZE MOVE DROP ;

: _RCW-METADATA-ID  ( reserve work -- page-id status )
    >R
    DUP R@ _RCW-ALLOCATE-ID
    DUP PERSIST-S-CAPACITY <> IF
        >R NIP R> R> DROP EXIT
    THEN
    R@ _RCW.REQUESTED @ -1 <> IF
        >R NIP R> R> DROP EXIT
    THEN
    2DROP DROP
    R@ _RCW-HIGH-WATER-ID
    R> DROP ;

: _RCW-DISCARD-CHUNKS  ( work -- count )
    _RCW.DISCARD-COUNT @ DUP 0= IF EXIT THEN
    RECLAIM-MAX-BATCH 1- + RECLAIM-MAX-BATCH / ;

: _RCW-DISCARD>OUTPUT  ( start count work -- )
    1 PICK 0 ?DO
        I 3 PICK + 1 PICK _RCW.DISCARDED-ENTRY @
        I 2 PICK _RCW.OUTPUT _RCB.ENTRY !
    LOOP
    _RECLAIM-DROP3 ;

: _RCW-BUILD-DISCARD-CHUNK  ( chunk work -- )
    >R
    RECLAIM-MAX-BATCH * DUP R@ _RCW.SOURCE !
    R@ _RCW.DISCARD-COUNT @ SWAP - RECLAIM-MAX-BATCH MIN
    DUP R@ _RCW.MOVED !
    DROP
    _RECLAIM-BUCKET-READY 0 R@ _RCW.MOVED @ -1 R@
        _RCW-OUTPUT-HEADER
    R@ _RCW.SOURCE @ R@ _RCW.MOVED @ R@ _RCW-DISCARD>OUTPUT
    R> DROP ;

: _RCW-PREPARE-DISCARDS  ( work -- status )
    DUP _RCW-DISCARD-CHUNKS 0 ?DO
        0 OVER _RCW-METADATA-ID
        DUP IF -ROT 2DROP UNLOOP EXIT THEN DROP
        DUP I 3 PICK _RCW.DISCARD-META-ENTRY ! DROP
        I OVER _RCW-BUILD-DISCARD-CHUNK
        I OVER _RCW.DISCARD-META-ENTRY @ OVER _RCW-WRITE-OUTPUT
        DUP IF NIP UNLOOP EXIT THEN DROP
    LOOP
    DROP PERSIST-S-OK ;

: _RCW-STAGED-RANGE>OUTPUT  ( start count work -- )
    1 PICK 0 ?DO
        I 3 PICK + 1 PICK _RCW.STAGED-ENTRY @
        I 2 PICK _RCW.OUTPUT _RCB.ENTRY !
    LOOP
    _RECLAIM-DROP3 ;

: _RCW-BUILD-PENDING-CHUNK  ( chunk work -- )
    >R
    RECLAIM-MAX-BATCH * DUP R@ _RCW.SOURCE !
    R@ _RCW.STAGED-COUNT @ SWAP - RECLAIM-MAX-BATCH MIN
    DUP R@ _RCW.MOVED ! DROP
    _RECLAIM-BUCKET-PENDING R@ _RCW-TAG@
        R@ _RCW.MOVED @ -1 R@ _RCW-OUTPUT-HEADER
    R@ _RCW.SOURCE @ R@ _RCW.MOVED @ R@ _RCW-STAGED-RANGE>OUTPUT
    R> DROP ;

: _RCW-PREPARE-PENDING  ( work -- status )
    DUP _RCW.STAGED-COUNT @ 0= IF DROP PERSIST-S-OK EXIT THEN
    0 OVER _RCW-METADATA-ID
    DUP IF >R DROP R> NIP EXIT THEN DROP
    DUP 0 3 PICK _RCW.PENDING-META-ENTRY ! DROP
    0 OVER _RCW-BUILD-PENDING-CHUNK
    0 OVER _RCW.PENDING-META-ENTRY @ OVER _RCW-WRITE-OUTPUT
    DUP IF NIP EXIT THEN DROP
    DUP _RCW.STAGED-COUNT @ RECLAIM-MAX-BATCH > IF
        0 OVER _RCW-METADATA-ID
        DUP IF >R DROP R> NIP EXIT THEN DROP
        DUP 1 3 PICK _RCW.PENDING-META-ENTRY ! DROP
        1 OVER _RCW-BUILD-PENDING-CHUNK
        1 OVER _RCW.PENDING-META-ENTRY @ OVER _RCW-WRITE-OUTPUT
        DUP IF NIP EXIT THEN DROP
    THEN
    DROP PERSIST-S-OK ;

: _RCW-LINK-PENDING  ( work -- status )
    DUP _RCW.STAGED-COUNT @ 0= IF DROP PERSIST-S-OK EXIT THEN
    DUP _RCW.STATE _RCS.RETIRED-COUNT @
        OVER _RCW.STAGED-COUNT @ _RECLAIM-ADD? 0= IF
        2DROP PERSIST-S-CAPACITY EXIT
    THEN
    OVER _RCW.TEMP !
    DUP _RCW.STATE _RCS.IN-HEAD @ OVER _RCW.REQUESTED !
    DUP _RCW.STAGED-COUNT @ RECLAIM-MAX-BATCH > IF
        1 OVER _RCW-BUILD-PENDING-CHUNK
        DUP _RCW.REQUESTED @ OVER _RCW.OUTPUT _RCB.NEXT !
        1 OVER _RCW.PENDING-META-ENTRY @ OVER _RCW-WRITE-OUTPUT
        DUP IF NIP EXIT THEN DROP
        0 OVER _RCW-BUILD-PENDING-CHUNK
        1 OVER _RCW.PENDING-META-ENTRY @ OVER _RCW.OUTPUT _RCB.NEXT !
    ELSE
        0 OVER _RCW-BUILD-PENDING-CHUNK
        DUP _RCW.REQUESTED @ OVER _RCW.OUTPUT _RCB.NEXT !
    THEN
    0 OVER _RCW.PENDING-META-ENTRY @ OVER _RCW-WRITE-OUTPUT
    DUP IF NIP EXIT THEN DROP
    0 OVER _RCW.PENDING-META-ENTRY @ OVER _RCW.STATE _RCS.IN-HEAD !
    DUP _RCW.TEMP @ OVER _RCW.STATE _RCS.RETIRED-COUNT !
    0 SWAP _RCW.STAGED-COUNT !
    PERSIST-S-OK ;

: _RCW-FINALIZE-PENDING  ( work -- status )
    DUP _RCW-PREPARE-PENDING
    DUP IF NIP EXIT THEN DROP
    _RCW-LINK-PENDING ;

: _RCW-LINK-DISCARDS  ( work -- status )
    DUP _RCW.DISCARD-COUNT @ 0= IF DROP PERSIST-S-OK EXIT THEN
    DUP _RCW.STATE _RCS.READY-HEAD @ OVER _RCW.REQUESTED !
    DUP _RCW.STATE _RCS.READY-INDEX @ OVER _RCW.RESULT !
    DUP _RCW-DISCARD-CHUNKS 2 = IF
        1 OVER _RCW-BUILD-DISCARD-CHUNK
        DUP _RCW.REQUESTED @ OVER _RCW.OUTPUT _RCB.NEXT !
        DUP _RCW.RESULT @ OVER _RCW.OUTPUT _RCB.NEXT-INDEX !
        1 OVER _RCW.DISCARD-META-ENTRY @ OVER _RCW-WRITE-OUTPUT
        DUP IF NIP EXIT THEN DROP
        0 OVER _RCW-BUILD-DISCARD-CHUNK
        1 OVER _RCW.DISCARD-META-ENTRY @ OVER _RCW.OUTPUT _RCB.NEXT !
        0 OVER _RCW.OUTPUT _RCB.NEXT-INDEX !
    ELSE
        0 OVER _RCW-BUILD-DISCARD-CHUNK
        DUP _RCW.REQUESTED @ OVER _RCW.OUTPUT _RCB.NEXT !
        DUP _RCW.RESULT @ OVER _RCW.OUTPUT _RCB.NEXT-INDEX !
    THEN
    0 OVER _RCW.DISCARD-META-ENTRY @ OVER _RCW-WRITE-OUTPUT
    DUP IF NIP EXIT THEN DROP
    0 OVER _RCW.DISCARD-META-ENTRY @ OVER _RCW.STATE _RCS.READY-HEAD !
    0 OVER _RCW.STATE _RCS.READY-INDEX !
    DUP _RCW.STATE _RCS.REUSABLE-COUNT @
        OVER _RCW.DISCARD-COUNT @ _RECLAIM-ADD? 0= IF
        2DROP PERSIST-S-CAPACITY EXIT
    THEN
    OVER _RCW.STATE _RCS.REUSABLE-COUNT !
    0 SWAP _RCW.DISCARD-COUNT !
    PERSIST-S-OK ;

: RECLAIM-FINALIZE  ( reclaim-work -- status )
    DUP RECLAIM-WORK-VALID? 0= IF
        DROP PERSIST-S-INVALID EXIT
    THEN
    DUP DUP _RCW.STORE @ 2 PICK _RCW.PSTORE-WORK @
        _RCW-ACTIVE? 0= IF
        DROP PERSIST-S-BUSY EXIT
    THEN
    DUP _RCW-SPACE-OK? 0= IF
        DROP PERSIST-S-CONFLICT EXIT
    THEN
    DUP _RCW.STATE OVER _RCW.SAVED-STATE RECLAIM-STATE-SIZE MOVE
    DUP _RCW-PREPARE-DISCARDS
    DUP IF OVER _RCW-RESTORE-STATE _RCW-FINAL-END EXIT THEN DROP
    DUP _RCW-FINALIZE-PENDING
    DUP IF OVER _RCW-RESTORE-STATE _RCW-FINAL-END EXIT THEN DROP
    DUP _RCW-LINK-DISCARDS
    DUP IF OVER _RCW-RESTORE-STATE _RCW-FINAL-END EXIT THEN DROP
    -1 OVER _RCW.FINALIZED !
    PERSIST-S-OK _RCW-FINAL-END ;

: RECLAIM-PROPOSED-STATE$  ( reclaim-work -- state-a state-u )
    DUP RECLAIM-WORK-VALID? 0= IF DROP 0 0 EXIT THEN
    DUP _RCW.ACTIVE @ OVER _RCW.FINALIZED @ AND 0= IF DROP 0 0 EXIT THEN
    DUP _RCW.STATUS @ PERSIST-S-OK <> IF DROP 0 0 EXIT THEN
    _RCW.STATE RECLAIM-STATE-SIZE ;

: RECLAIM-STATE$  ( reclaim -- state-a state-u )
    DUP RECLAIM-VALID? IF _RCL.STATE RECLAIM-STATE-SIZE ELSE DROP 0 0 THEN ;

: RECLAIM-STATE!  ( destination-a destination-u reclaim-work -- status )
    >R
    R@ RECLAIM-WORK-VALID? 0= IF
        2DROP R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ _RCW.ACTIVE @ R@ _RCW.FINALIZED @ AND 0= IF
        2DROP R> DROP PERSIST-S-BUSY EXIT
    THEN
    R@ _RCW.STATUS @ PERSIST-S-OK <> IF
        2DROP R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    DUP RECLAIM-STATE-SIZE <> IF
        2DROP R> DROP PERSIST-S-INVALID EXIT
    THEN
    OVER DUP 0= IF DROP 2DROP R> DROP PERSIST-S-INVALID EXIT THEN
    RECLAIM-STATE-SIZE MSPAN-NONWRAPPING? 0= IF
        2DROP R> DROP PERSIST-S-INVALID EXIT
    THEN
    OVER RECLAIM-STATE-SIZE R@ RECLAIM-WORK-SIZE MSPAN-OVERLAP? IF
        2DROP R> DROP PERSIST-S-INVALID EXIT
    THEN
    OVER RECLAIM-STATE-SIZE R@ _RCW.RECLAIM @ RECLAIM-SIZE
        MSPAN-OVERLAP? IF
        2DROP R> DROP PERSIST-S-INVALID EXIT
    THEN
    OVER RECLAIM-STATE-SIZE R@ _RCW.STORE @
        PSTORE-SPAN-DISJOINT? 0= IF
        2DROP R> DROP PERSIST-S-INVALID EXIT
    THEN
    DROP R@ _RCW.STATE SWAP RECLAIM-STATE-SIZE MOVE
    R> DROP PERSIST-S-OK ;

: _RCW-CLEAR  ( work -- )
    0 OVER _RCW.CALLER !
    0 OVER _RCW.TAG !
    0 OVER _RCW.FENCE !
    0 OVER _RCW.ACTIVE !
    0 OVER _RCW.FINALIZED !
    0 OVER _RCW.RECLAIM !
    0 OVER _RCW.STORE !
    0 OVER _RCW.PSTORE-WORK !
    0 OVER _RCW.NEXT-GENERATION !
    0 OVER _RCW.BASE-PAGE-COUNT !
    0 OVER _RCW.STAGED-COUNT !
    0 OVER _RCW.ALLOCATED-COUNT !
    0 OVER _RCW.DISCARD-COUNT !
    PERSIST-S-OK SWAP _RCW.STATUS ! ;

: RECLAIM-ADOPT  ( reclaim-work reclaim -- status )
    >R
    DUP RECLAIM-WORK-VALID? 0= IF
        DROP R> DROP PERSIST-S-INVALID EXIT
    THEN
    R@ RECLAIM-VALID? 0= IF DROP R> DROP PERSIST-S-INVALID EXIT THEN
    DUP _RCW.ACTIVE @ OVER _RCW.FINALIZED @ AND 0= IF
        DROP R> DROP PERSIST-S-BUSY EXIT
    THEN
    DUP _RCW.STATUS @ PERSIST-S-OK <> IF
        DROP R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    DUP _RCW.RECLAIM @ R@ <> IF
        DROP R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    R@ _RCL.ACTIVE-WORK @ OVER <> IF
        DROP R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    DUP _RCW.STORE @ R@ _RCL.STORE @ <> IF
        DROP R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    DUP _RCW.PSTORE-WORK @ PSTORE-PROPOSED-ROOT@ IF
        DROP R> DROP PERSIST-S-BUSY EXIT
    THEN
    DUP _RCW.STORE @ PSTORE-GENERATION@
        OVER _RCW.NEXT-GENERATION @ <> IF
        DROP R> DROP PERSIST-S-CONFLICT EXIT
    THEN
    DUP _RCW.STATE OVER _RCW.STORE @ PSTORE-CURRENT-ROOT@
        PROOTV.PAGE-COUNT @ _RECLAIM-STATE-BOUNDS? 0= IF
        DROP R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    DUP _RCW.STATE R@ _RCL.STATE RECLAIM-STATE-SIZE MOVE
    DUP _RCW.NEXT-GENERATION @ R@ _RCL.GENERATION !
    DUP _RCW.NEXT-GENERATION @ R@ _RCL.AUDITED-GENERATION !
    PERSIST-S-OK R@ _RCL.STATUS !
    0 R@ _RCL.ACTIVE-WORK !
    _RCW-CLEAR R> DROP PERSIST-S-OK ;

: RECLAIM-ABORT  ( reclaim-work -- status )
    DUP RECLAIM-WORK-VALID? 0= IF DROP PERSIST-S-INVALID EXIT THEN
    DUP _RCW.ACTIVE @ 0= IF DROP PERSIST-S-BUSY EXIT THEN
    DUP _RCW.RECLAIM @ _RCL.ACTIVE-WORK @ OVER <> IF
        DROP PERSIST-S-CONFLICT EXIT
    THEN
    DUP _RCW.PSTORE-WORK @ PSTORE-PROPOSED-ROOT@ IF
        DROP PERSIST-S-BUSY EXIT
    THEN
    DUP _RCW.RECLAIM @ 0 SWAP _RCL.ACTIVE-WORK !
    _RCW-CLEAR PERSIST-S-OK ;
