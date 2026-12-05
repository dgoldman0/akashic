\ Internal transactional index for one caller-owned delivery service.
\ One COW tree holds message, correlation, deadline and attempt keys.
REQUIRE ../../persistence/btree.f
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
0 _DI.PAGE PERSIST-PAGE-PAYLOAD-SIZE + CONSTANT DELIVERY-SIZE

\ The page header consists of a schema tag, last identity and two mailbox counts.
0x444c565259303031 CONSTANT _DI-TAG
: _DI.LAST ( d -- a ) _DI.PAGE CELL+ ;
: _DI.INBOX ( d -- a ) _DI.PAGE 2 CELLS + ;
: _DI.OUTBOX ( d -- a ) _DI.PAGE 3 CELLS + ;
: _DI.ROOT ( d -- root ) _DI.PAGE 4 CELLS + ;
: _DI-PAIR ( d -- store work ) DUP _DI.STORE @ SWAP _DI.WORK @ ;
: _DI-TREE-WORK ( d -- tree work ) DUP _DI.TREE SWAP _DI.BTW ;
: _DI-GET ( key n d -- value n status )
    DUP _DI.ROOT SWAP _DI-TREE-WORK PBTREE-GET-TX ;
: _DI-CHANGED ( d -- )
    DUP _DI.NEXT OVER _DI.ROOT PBTREE-ROOT-SIZE MOVE -1 SWAP _DI.DIRTY ! ;
: _DI-PUT ( key n value n d -- )
    >R R@ _DI.ROOT R@ _DI.NEXT R@ _DI-TREE-WORK PBTREE-PUT THROW R> _DI-CHANGED ;
: _DI-DELETE ( key n d -- )
    >R R@ _DI.ROOT R@ _DI.NEXT R@ _DI-TREE-WORK PBTREE-DELETE THROW R> _DI-CHANGED ;

\ Check remaining physical space by subtraction, including both root slots.
: _DI-ROOM? ( pages segment-tail d -- flag )
    _DI.LIMIT @ SWAP - DUP 2 PROOT-RECORD-SIZE * < IF 2DROP 0 EXIT THEN
    2 PROOT-RECORD-SIZE * - PERSIST-PAGE-SIZE / U> 0= ;
: _DI-ALLOCATE ( d store work -- page status )
    PSTORE-PROPOSED-ROOT@ DUP PROOTV.PAGE-COUNT @ >R
    PROOTV.SEGMENT-TAIL @ NIP R@ 2 + SWAP ROT _DI-ROOM?
    IF R> 0 ELSE R> DROP -1 PERSIST-S-CAPACITY THEN ;

: _DI-LOAD ( d -- )
    >R R@ _DI.STORE @ PSTORE-CURRENT-ROOT@ PROOTV.APPLICATION-ROOT @
    DUP -1 = IF
        DROP R@ _DI.PAGE PERSIST-PAGE-PAYLOAD-SIZE 0 FILL _DI-TAG R@ _DI.PAGE !
        R@ _DI.TREE R> _DI.ROOT PBTREE-ROOT-INIT THROW EXIT
    THEN R@ _DI-PAIR PSTORE-READ-PAGE-TX THROW
    R@ _DI.WORK @ PSTORE-PAGE-PAYLOAD$ R@ _DI.PAGE SWAP MOVE
    R@ _DI.PAGE @ _DI-TAG <> IF PERSIST-S-CORRUPT THROW THEN
    R@ _DI.ROOT R@ _DI.TREE PBTREE-ROOT-VALID? 0= IF PERSIST-S-CORRUPT THROW THEN
    R@ _DI.ROOT PBTREE-ROOT-GENERATION@ R@ _DI.STORE @ PSTORE-GENERATION@ <>
    IF PERSIST-S-CORRUPT THROW THEN
    R@ _DI.INBOX @ R@ _DI.OUTBOX @ OR 0< IF PERSIST-S-CORRUPT THROW THEN
    R@ _DI.INBOX @ R@ _DI.OUTBOX @ + R> _DI.LAST @ <> IF PERSIST-S-CORRUPT THROW THEN ;

: _DI-SAVE ( d -- )
    >R R@ _DI.WORK @ PSTORE-PROPOSED-ROOT@ DUP PROOTV.PAGE-COUNT @ 1+
    SWAP PROOTV.SEGMENT-TAIL @ R@ _DI-ROOM? 0= IF PERSIST-S-CAPACITY THROW THEN
    R@ _DI.PAGE PERSIST-PAGE-PAYLOAD-SIZE R@ _DI-PAIR PSTORE-APPEND-PAGE THROW
    R> _DI-PAIR PSTORE-APPLICATION-ROOT! THROW ;

: _DI-RUN ( d -- )
    DUP _DI-LOAD DUP DUP _DI.ACTION @ EXECUTE
    DUP _DI.DIRTY @ IF _DI-SAVE ELSE DROP THEN ;
: _DI-TRANSACT ( action: delivery-action write? d -- status )
    >R SWAP R@ _DI.ACTION ! 0 R@ _DI.DIRTY !
    IF R@ _DI-PAIR PSTORE-BEGIN ELSE R@ _DI-PAIR PSTORE-BEGIN-READ THEN
    ?DUP IF R> DROP EXIT THEN
    R@ ['] _DI-RUN CATCH ?DUP IF
        NIP R> _DI-PAIR PSTORE-ABORT ?DUP IF NIP THEN EXIT
    THEN R@ _DI.DIRTY @ IF R> _DI-PAIR PSTORE-COMMIT ELSE R> _DI-PAIR PSTORE-ABORT THEN ;

: _DI-NOOP ( d -- ) DROP ;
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
    ?DUP IF R> DROP EXIT THEN ['] _DI-NOOP 0 R> _DI-TRANSACT ;
