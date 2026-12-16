\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Internal transactional index for one caller-owned delivery service.
\ One COW tree holds message, correlation, deadline and attempt keys. Each
\ write transaction hands the pages it leaves unreachable to reclaim.f,
\ which reissues a page once both root slots have passed its generation,
\ so the page file follows the live tree rather than every past version.
REQUIRE ../../persistence/btree.f
REQUIRE ../../persistence/reclaim.f
PROVIDED akashic-delivery-index

( kind: delivery-action xt( delivery -- ) )
( kind: delivery-equal xt( previous: span incoming: span context -- same: flag ) )

: _DI.STORE ( d -- a ) ;
: _DI.WORK ( d -- a ) CELL+ ;
: _DI.LIMIT ( d -- a ) 2 CELLS + ;
: _DI.ACTION ( d -- holds: delivery-action ) 3 CELLS + ;
: _DI.DIRTY ( d -- a ) 4 CELLS + ;
: _DI.ID ( d -- a ) 5 CELLS + ;
: _DI.NOW ( d -- a ) 6 CELLS + ;
: _DI.UNTIL ( d -- a ) 7 CELLS + ;
: _DI.INTERVAL ( d -- a ) 8 CELLS + ;
: _DI.KEY$ ( d -- pair ) 9 CELLS + ;
: _DI.DATA$ ( d -- pair ) 11 CELLS + ;
: _DI.COMPARE ( d -- holds: delivery-equal ) 13 CELLS + ;
: _DI.EVENT ( d -- a ) 14 CELLS + ;
: _DI.NUMBER ( d -- a ) 15 CELLS + ;
: _DI.KEY ( d -- a ) 16 CELLS + ;
: _DI.ROW ( d -- a ) _DI.KEY PBTREE-KEY-MAX + ;
: _DI.LOG ( d -- a ) _DI.ROW PBTREE-VALUE-MAX + ;
: _DI.CONTEXT ( d -- a ) _DI.LOG 3 CELLS + ;
: _DI.NEXT ( d -- a ) _DI.CONTEXT CELL+ ;
: _DI.TREE ( d -- tree ) _DI.NEXT PBTREE-ROOT-SIZE + ;
: _DI.BTW ( d -- work ) _DI.TREE PBTREE-SIZE + ;
: _DI.CURSOR ( d -- cursor ) _DI.BTW PBTREE-WORK-SIZE + ;
: _DI.PAGE ( d -- page ) _DI.CURSOR PBTREE-CURSOR-SIZE + ;
: _DI.OLD ( d -- a ) _DI.PAGE PERSIST-PAGE-PAYLOAD-SIZE + ;
: _DI.APP ( d -- a ) _DI.OLD CELL+ ;
: _DI.FUTURE ( d -- a ) _DI.OLD 2 CELLS + ;
: _DI.BASE ( d -- a ) _DI.OLD 3 CELLS + ;
: _DI.REOPEN ( d -- a ) _DI.OLD 4 CELLS + ;
: _DI.UNAUDITED ( d -- a ) _DI.OLD 5 CELLS + ;
: _DI.STEPS ( d -- a ) _DI.OLD 6 CELLS + ;
: _DI.RECLAIM ( d -- reclaim ) _DI.OLD 7 CELLS + ;
: _DI.RCW ( d -- work ) _DI.RECLAIM RECLAIM-SIZE + ;
: _DI.RCA ( d -- audit ) _DI.RCW RECLAIM-WORK-SIZE + ;
: _DI.PBA ( d -- audit ) _DI.RCA RECLAIM-AUDIT-WORK-SIZE + ;
: _DI.SNAP ( d -- root ) _DI.PBA PBTREE-AUDIT-WORK-SIZE + ;
: _DI.LEASE ( d -- a ) _DI.SNAP PERSIST-ROOT-VALUE-SIZE + ;
: _DI.SENT-AGE ( d -- a ) _DI.LEASE PBTREE-VALUE-MAX + ;
: _DI.INBOX-LIMIT ( d -- a ) _DI.SENT-AGE CELL+ ;
0 _DI.INBOX-LIMIT CELL+ CONSTANT DELIVERY-SIZE

\ The root page holds a schema tag, the last identity, the two mailbox
\ counts, the tree root, the reclaim state, and the count and segment bytes
\ of removed entries, whose records stay until the segment is compacted.
0x444c565259303032 CONSTANT _DI-TAG
: _DI.LAST ( d -- a ) _DI.PAGE CELL+ ;
: _DI.INBOX ( d -- a ) _DI.PAGE 2 CELLS + ;
: _DI.OUTBOX ( d -- a ) _DI.PAGE 3 CELLS + ;
: _DI.ROOT ( d -- root ) _DI.PAGE 4 CELLS + ;
: _DI.RSTATE ( d -- a ) _DI.ROOT PBTREE-ROOT-SIZE + ;
: _DI.REMOVED ( d -- a ) _DI.RSTATE RECLAIM-STATE-SIZE + ;
: _DI.REMOVED-BYTES ( d -- a ) _DI.REMOVED CELL+ ;
: _DI-PAIR ( d -- store work ) DUP _DI.STORE @ SWAP _DI.WORK @ ;
: _DI-TREE-WORK ( d -- tree work ) DUP _DI.TREE SWAP _DI.BTW ;
: _DI-GET ( key n d -- value n status )
    DUP _DI.ROOT SWAP _DI-TREE-WORK PBTREE-GET-TX ;
: _DI-CHANGED ( d -- )
    DUP _DI.NEXT OVER _DI.ROOT PBTREE-ROOT-SIZE MOVE -1 SWAP _DI.DIRTY ! ;

\ Before each tree mutation the reclaim ledgers must hold its worst case:
\ the pages it can issue, retire and discard, plus what this commit adds
\ later (the old root page, a maintenance step and finalization). Pages
\ allocated meanwhile keep those later retirement slots free.
PBTREE-RETIREMENT-MAX 1+ RECLAIM-STEP-RETIREMENT-MAX + RECLAIM-FINALIZE-RETIREMENT-MAX +
    CONSTANT _DI-LATER-RETIRED
: _DI-MUTATION-ROOM ( d -- )
    _DI-LATER-RETIRED OVER _DI.FUTURE ! >R PBTREE-ALLOCATION-MAX 1+ _DI-LATER-RETIRED
    PBTREE-MUTATION-PAGE-MAX R> _DI.RCW RECLAIM-TX-ROOM? 0= IF PERSIST-S-CAPACITY THROW THEN ;
: _DI-RELEASE ( d -- )
    DUP _DI.BTW PBTREE-RETIRED-PAGES$ DUP IF ROT _DI.RCW RECLAIM-RELEASE-BATCH THROW
    ELSE 2DROP DROP THEN ;
: _DI-PUT ( key n value n d -- )
    >R R@ _DI-MUTATION-ROOM
    R@ _DI.ROOT R@ _DI.NEXT R@ _DI-TREE-WORK PBTREE-PUT THROW R@ _DI-RELEASE R> _DI-CHANGED ;
: _DI-DELETE ( key n d -- )
    >R R@ _DI-MUTATION-ROOM
    R@ _DI.ROOT R@ _DI.NEXT R@ _DI-TREE-WORK PBTREE-DELETE THROW R@ _DI-RELEASE R> _DI-CHANGED ;

\ Check remaining physical space by subtraction, including both root slots.
: _DI-ROOM? ( pages segment-tail d -- flag )
    _DI.LIMIT @ SWAP - DUP 2 PROOT-RECORD-SIZE * < IF 2DROP 0 EXIT THEN
    2 PROOT-RECORD-SIZE * - PERSIST-PAGE-SIZE / U> 0= ;
\ A commit can still add its root page, one maintenance bucket and eight
\ finalization buckets (persistence/reclaim.f), each at the high-water mark.
10 CONSTANT _DI-COMMIT-PAGES
\ Prefer a fenced reusable page. A page at the high-water mark must leave
\ room in the volume for the rest of the commit.
: _DI-ALLOCATE ( d store work -- page status )
    2 PICK _DI.FUTURE @ 3 PICK _DI.RCW 3 PICK 3 PICK RECLAIM-ALLOCATE-PROTECTED
    ?DUP IF >R >R 2DROP DROP R> R> EXIT THEN
    SWAP PSTORE-PROPOSED-ROOT@ 2DUP PROOTV.PAGE-COUNT @ U< IF DROP NIP NIP 0 EXIT THEN
    DUP PROOTV.PAGE-COUNT @ 1+ _DI-COMMIT-PAGES + SWAP PROOTV.SEGMENT-TAIL @ 4 PICK _DI-ROOM?
    >R NIP NIP R> IF 0 ELSE PERSIST-S-CAPACITY THEN ;

: _DI-LOAD ( d -- )
    >R R@ _DI.STORE @ PSTORE-CURRENT-ROOT@ PROOTV.APPLICATION-ROOT @ DUP R@ _DI.OLD !
    DUP -1 = IF
        DROP R@ _DI.PAGE PERSIST-PAGE-PAYLOAD-SIZE 0 FILL _DI-TAG R@ _DI.PAGE !
        R@ _DI.RSTATE RECLAIM-STATE-SIZE RECLAIM-STATE-INIT THROW
        R@ _DI.TREE R> _DI.ROOT PBTREE-ROOT-INIT THROW EXIT
    THEN R@ _DI-PAIR PSTORE-READ-PAGE-TX THROW
    R@ _DI.WORK @ PSTORE-PAGE-PAYLOAD$ R@ _DI.PAGE SWAP MOVE
    R@ _DI.PAGE @ _DI-TAG <> IF PERSIST-S-CORRUPT THROW THEN
    R@ _DI.ROOT R@ _DI.TREE PBTREE-ROOT-VALID? 0= IF PERSIST-S-CORRUPT THROW THEN
    R@ _DI.ROOT PBTREE-ROOT-GENERATION@ R@ _DI.STORE @ PSTORE-GENERATION@ <>
    IF PERSIST-S-CORRUPT THROW THEN
    R@ _DI.INBOX @ R@ _DI.OUTBOX @ OR R@ _DI.REMOVED @ OR 0< IF PERSIST-S-CORRUPT THROW THEN
    R@ _DI.INBOX @ R@ _DI.OUTBOX @ + R@ _DI.REMOVED @ + R> _DI.LAST @ <> IF PERSIST-S-CORRUPT THROW THEN ;

\ Retire the replaced root page, run one maintenance step, claim the new
\ root page with a placeholder so finalization cannot also choose it, then
\ write the root with the reclaim state that finalization exports.
: _DI-SAVE ( d -- )
    >R R@ _DI.OLD @ 0< 0= IF R@ _DI.OLD 1 R@ _DI.RCW RECLAIM-RETIRE-BATCH THROW THEN
    R@ _DI.STEPS @ BEGIN DUP WHILE RECLAIM-MAX-BATCH R@ _DI.RCW RECLAIM-STEP THROW DROP 1- REPEAT DROP
    RECLAIM-FINALIZE-RETIREMENT-MAX R@ _DI.FUTURE !
    R@ R@ _DI-PAIR _DI-ALLOCATE THROW R@ _DI.APP !
    R@ _DI.PAGE PERSIST-PAGE-PAYLOAD-SIZE R@ _DI.APP @ R@ _DI-PAIR PSTORE-WRITE-PAGE-TX THROW
    R@ _DI.RCW RECLAIM-FINALIZE THROW
    R@ _DI.RSTATE RECLAIM-STATE-SIZE R@ _DI.RCW RECLAIM-STATE! THROW
    R@ _DI.PAGE PERSIST-PAGE-PAYLOAD-SIZE R@ _DI.APP @ R@ _DI-PAIR PSTORE-WRITE-PAGE-TX THROW
    R@ _DI.APP @ R> _DI-PAIR PSTORE-APPLICATION-ROOT! THROW ;

: _DI-RUN ( d -- )
    DUP _DI-LOAD DUP DUP _DI.ACTION @ EXECUTE
    DUP _DI.DIRTY @ IF _DI-SAVE ELSE DROP THEN ;
: _DI-FIRST ( status other -- status ) OVER IF DROP ELSE NIP THEN ;
: _DI-BEGIN ( write? d -- status )
    >R IF
        R@ _DI-PAIR PSTORE-BEGIN ?DUP IF R> DROP EXIT THEN
        R@ _DI.STORE @ PSTORE-GENERATION@ R@ _DI.BASE !
        R@ _DI-PAIR R@ _DI.RECLAIM R@ _DI.RCW RECLAIM-TX-BEGIN
        DUP IF R@ _DI-PAIR PSTORE-ABORT DROP THEN
    ELSE R@ _DI-PAIR PSTORE-BEGIN-READ THEN R> DROP ;
\ The store's proposal ends before the reclaim proposal it pairs with.
: _DI-ABORT ( write? d -- status )
    SWAP >R DUP _DI-PAIR PSTORE-ABORT SWAP R> IF _DI.RCW RECLAIM-ABORT _DI-FIRST ELSE DROP THEN ;
\ Adopt the reclaim state only when the store reached exactly the next
\ generation. An uncertain publication leaves both to be reopened.
: _DI-COMMIT ( d -- status )
    >R R@ _DI-PAIR PSTORE-COMMIT R@ _DI.STORE @ PSTORE-GENERATION@ R@ _DI.BASE @ -
    DUP 1 = IF DROP R@ _DI.RCW R@ _DI.RECLAIM RECLAIM-ADOPT ?DUP 0= IF R> DROP EXIT THEN _DI-FIRST -1
    ELSE 0<> THEN R@ _DI.REOPEN ! R> _DI.RCW RECLAIM-ABORT DROP ;
: _DI-TX ( action: delivery-action write? d -- status )
    >R SWAP R@ _DI.ACTION ! 0 R@ _DI.DIRTY ! 1 R@ _DI.STEPS !
    DUP R@ _DI-BEGIN ?DUP IF NIP R> DROP EXIT THEN
    R@ ['] _DI-RUN CATCH ?DUP IF NIP SWAP R> _DI-ABORT _DI-FIRST EXIT THEN
    R@ _DI.DIRTY @ IF DROP R> _DI-COMMIT ELSE R> _DI-ABORT THEN ;

\ Cold reclaim authority: an audit of both root slots proves the stored
\ reclaim state before its pages may be reused (persistence/storage.md).
: _DI-AUDIT-NODE ( page height d -- status ) NIP _DI.RCA RECLAIM-AUDIT-APPLICATION-PAGE ;
: _DI-AUDIT-ROOT ( generation d -- )
    >R R@ _DI.SNAP PROOTV.APPLICATION-ROOT @ DUP 0< IF
        R@ _DI.RCA RECLAIM-AUDIT-APPLICATION-ROOT! THROW DROP
        R@ _DI.RSTATE RECLAIM-STATE-SIZE RECLAIM-STATE-INIT THROW
        R@ _DI.RSTATE RECLAIM-STATE-SIZE R@ _DI.RCA RECLAIM-AUDIT-STATE! THROW
        R> _DI.RCA RECLAIM-AUDIT-APPLICATION-COMPLETE THROW EXIT
    THEN DUP R@ _DI-PAIR PSTORE-READ-PAGE-SNAPSHOT-TX THROW
    R@ _DI.WORK @ PSTORE-PAGE-PAYLOAD$ DUP PERSIST-PAGE-PAYLOAD-SIZE <> IF PERSIST-S-CORRUPT THROW THEN
    R@ _DI.PAGE SWAP MOVE R@ _DI.PAGE @ _DI-TAG <> IF PERSIST-S-CORRUPT THROW THEN
    R@ _DI.RCA RECLAIM-AUDIT-APPLICATION-ROOT! THROW
    R@ _DI.RSTATE RECLAIM-STATE-SIZE R@ _DI.RCA RECLAIM-AUDIT-STATE! THROW
    R@ _DI.ROOT SWAP R@ _DI.SNAP PROOTV.PAGE-COUNT @ R@ _DI.SNAP PROOTV.DATA-BANK @
    ['] _DI-AUDIT-NODE R@ R@ _DI.TREE R@ _DI.PBA PBTREE-AUDIT-SNAPSHOT-TX THROW 2DROP
    R> _DI.RCA RECLAIM-AUDIT-APPLICATION-COMPLETE THROW ;
: _DI-ENUMERATE ( root generation slot audit d -- status )
    >R 2DROP SWAP R@ _DI.SNAP PERSIST-ROOT-VALUE-SIZE MOVE
    R@ ['] _DI-AUDIT-ROOT CATCH DUP IF NIP NIP THEN R> DROP ;
: _DI-SLOT-PAGES ( slot d -- pages )
    >R R@ _DI.SNAP R@ _DI-PAIR PSTORE-ROOT-SLOT@ NIP
    DUP 0= IF DROP R> _DI.SNAP PROOTV.PAGE-COUNT @ EXIT THEN
    DUP PERSIST-S-ABSENT = OVER PERSIST-S-CORRUPT = OR IF DROP R> DROP 0 EXIT THEN
    R> DROP THROW ;
: _DI-AUDIT-BODY ( d -- )
    >R GPAIR-SLOT-A R@ _DI-SLOT-PAGES GPAIR-SLOT-B R@ _DI-SLOT-PAGES MAX
    RECLAIM-AUDIT-MAP-BYTES? THROW DUP ALLOCATE THROW TUCK SWAP
    ['] _DI-ENUMERATE R@ R@ _DI.RECLAIM R@ _DI-PAIR R@ _DI.RCA RECLAIM-AUDIT-CURRENT
    SWAP FREE R> DROP THROW ;
: _DI-AUDIT ( d -- status )
    >R R@ _DI-PAIR PSTORE-BEGIN-READ ?DUP IF R> DROP EXIT THEN
    R@ ['] _DI-AUDIT-BODY CATCH DUP IF NIP THEN R> _DI-PAIR PSTORE-ABORT _DI-FIRST ;

\ Bind the reclaim state of the published root. A stored mailbox is
\ audited before its first write, so reading never pays for the audit.
: _DI-BIND ( d -- )
    >R R@ _DI.RSTATE RECLAIM-STATE-SIZE R@ _DI.STORE @ R@ _DI.RECLAIM RECLAIM-OPEN THROW
    R@ _DI.OLD @ 0< 0= R> _DI.UNAUDITED ! ;
: _DI-ATTACH ( d -- status )
    >R -1 R@ _DI.REOPEN ! ['] _DI-BIND 0 R@ _DI-TX DUP 0= IF 0 R@ _DI.REOPEN ! THEN R> DROP ;
: _DI-READY ( write? d -- status )
    DUP _DI.REOPEN @ IF DUP _DI-ATTACH ?DUP IF NIP NIP EXIT THEN THEN
    SWAP 0= OVER _DI.UNAUDITED @ 0= OR IF DROP 0 EXIT THEN
    DUP _DI-AUDIT DUP IF NIP EXIT THEN 0 ROT _DI.UNAUDITED ! ;
: _DI-TRANSACT ( action: delivery-action write? d -- status )
    2DUP _DI-READY ?DUP IF NIP NIP NIP EXIT THEN _DI-TX ;

: _DI-NOOP ( d -- ) DROP ;

\ Each commit advances reclamation by one step, which rotates or promotes
\ one bucket of retired pages. Small commits retire pages faster than one
\ step a commit reclaims them, so a station adds maintenance commits when
\ idle. One commit takes at most the steps whose retirements fit its
\ ledger beside the replaced root page and finalization.
RECLAIM-RETIRED-MAX 1- RECLAIM-FINALIZE-RETIREMENT-MAX - RECLAIM-STEP-RETIREMENT-MAX /
    CONSTANT DELIVERY-STEPS-MAX
: _DI-MAINTAIN ( d -- )
    >R R@ _DI.ROOT R@ _DI.NEXT R@ _DI.TREE PBTREE-ROOT-ADVANCE THROW
    R@ _DI.NUMBER @ R@ _DI.STEPS ! R> _DI-CHANGED ;
: DELIVERY-OPEN ( store work volume-bytes d -- status )
    DUP DELIVERY-SIZE MSPAN-NONWRAPPING? 0= IF 2DROP 2DROP PERSIST-S-INVALID EXIT THEN
    DUP 7 AND IF 2DROP 2DROP PERSIST-S-INVALID EXIT THEN
    >R DUP 0< IF DROP 2DROP R> DROP PERSIST-S-INVALID EXIT THEN
    R@ DELIVERY-SIZE 4 PICK PSTORE-SPAN-DISJOINT?
    R@ DELIVERY-SIZE 4 PICK PSTORE-WORK-SPAN-DISJOINT? AND 0= IF
        DROP 2DROP R> DROP PERSIST-S-INVALID EXIT THEN
    R@ _DI.LIMIT ! R@ _DI.WORK ! R@ _DI.STORE !
    _DI-TAG ['] _DI-ALLOCATE R@ R@ _DI.STORE @ R@ _DI.TREE PBTREE-INIT
    ?DUP IF R> DROP EXIT THEN R@ _DI.WORK @ R@ _DI.BTW PBTREE-WORK-INIT
    ?DUP IF R> DROP EXIT THEN R@ _DI.RECLAIM RECLAIM-INIT ?DUP IF R> DROP EXIT THEN
    R@ _DI.RCW RECLAIM-WORK-INIT ?DUP IF R> DROP EXIT THEN
    R@ _DI.RCA RECLAIM-AUDIT-WORK-INIT ?DUP IF R> DROP EXIT THEN
    R@ _DI.WORK @ R@ _DI.PBA PBTREE-AUDIT-WORK-INIT ?DUP IF R> DROP EXIT THEN
    -1 R@ _DI.SENT-AGE ! 0 R@ _DI.INBOX-LIMIT ! R> _DI-ATTACH ;
