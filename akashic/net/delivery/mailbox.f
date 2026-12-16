\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Durable inbox, outbox, due times and attempt receipts. The application
\ supplies an opaque correlation key and a complete immutable envelope.
REQUIRE index.f
PROVIDED akashic-delivery-mailbox

\ The longest correlation key: a lease row holds two cells before it.
PBTREE-KEY-MAX 2 CELLS - CONSTANT DELIVERY-KEY-MAX

0 CONSTANT DELIVERY-QUEUED
1 CONSTANT DELIVERY-UNKNOWN
2 CONSTANT DELIVERY-SUBMITTED
3 CONSTANT DELIVERY-ACKED
4 CONSTANT DELIVERY-REJECTED
5 CONSTANT DELIVERY-EXPIRED
6 CONSTANT DELIVERY-RECEIVED
7 CONSTANT DELIVERY-REFUSED

\ A message's 64-byte index value contains a checked segment reference and
\ five cells. Terminal rows keep the transition time in the deadline field.
: _DM.STATE ( d -- a ) _DI.ROW PERSIST-REF-SIZE + ;
: _DM.EXPIRY ( d -- a ) _DM.STATE CELL+ ;
: _DM.RETRY ( d -- a ) _DM.STATE 2 CELLS + ;
: _DM.DUE ( d -- a ) _DM.STATE 3 CELLS + ;
: _DM.ATTEMPTS ( d -- a ) _DM.STATE 4 CELLS + ;

\ The low nibble carries state. The upper bits count positively refused
\ handoffs, so a peer receipt can match any remaining possible submission.
: _DM-STATE@ ( d -- state ) _DM.STATE @ 15 AND ;
: _DM-STATE! ( state d -- ) _DM.STATE DUP @ -16 AND ROT OR SWAP ! ;

: _DM-PREFIX ( type d -- a ) _DI.KEY TUCK ! ;
: _DM-ROWKEY ( d -- a n )
    >R 1 R@ _DM-PREFIX R> _DI.ID @ BSWAP OVER CELL+ ! 2 CELLS ;
: _DM-LISTKEY ( type id d -- a n )
    >R SWAP R> _DM-PREFIX SWAP BSWAP OVER CELL+ ! 2 CELLS ;
: _DM-LIST ( type d -- )
    >R R@ _DI.ID @ R@ _DM-LISTKEY R@ _DI.ID 1 CELLS R> _DI-PUT ;
: _DM-DUEKEY ( d -- a n )
    >R 2 R@ _DM-PREFIX R@ _DM.DUE @ BSWAP OVER CELL+ !
    R> _DI.ID @ BSWAP OVER 2 CELLS + ! 3 CELLS ;
: _DM-EXPIRYKEY ( d -- a n )
    >R 7 R@ _DM-PREFIX R@ _DM.EXPIRY @ BSWAP OVER CELL+ !
    R> _DI.ID @ BSWAP OVER 2 CELLS + ! 3 CELLS ;
: _DM-PEERKEY ( type d -- a n )
    >R R@ _DM-PREFIX R> _DI.KEY$ 2@ >R OVER CELL+ R@ MOVE R> CELL+ ;
: _DM-LOGKEY ( d -- a n )
    >R 5 R@ _DM-PREFIX R@ _DI.ID @ BSWAP OVER CELL+ !
    R> _DI.NUMBER @ BSWAP OVER 2 CELLS + ! 3 CELLS ;
\ Finished outgoing messages in order of their final transition time.
: _DM-FINKEY ( d -- a n )
    >R 12 R@ _DM-PREFIX R@ _DM.DUE @ BSWAP OVER CELL+ !
    R> _DI.ID @ BSWAP OVER 2 CELLS + ! 3 CELLS ;
\ A binding (type 3 outgoing, 4 incoming) reserves a correlation key until
\ its lease ends: an outgoing number through expiry plus one retry, an
\ incoming key through the duplicate window. A lease row (type 10 or 11)
\ orders it by end time for pruning, followed by the same key bytes.
: _DM-LEASEROW ( type end d -- a n )
    >R SWAP 7 + R@ _DM-PREFIX SWAP BSWAP OVER CELL+ !
    R> _DI.KEY$ 2@ >R OVER 2 CELLS + R@ MOVE R> 2 CELLS + ;

: _DM-CHECK-LENGTH ( a n expected -- a )
    <> IF PERSIST-S-CORRUPT THROW THEN ;
: _DM-ROW! ( value n d -- )
    >R PBTREE-VALUE-MAX _DM-CHECK-LENGTH R@ _DI.ROW PBTREE-VALUE-MAX MOVE
    R@ _DI.ROW PERSIST-REF-VALID? 0= IF PERSIST-S-CORRUPT THROW THEN
    R@ _DM.STATE @ 4 RSHIFT R@ _DM.ATTEMPTS @ U>
    R> _DM-STATE@ 8 U< 0= OR IF PERSIST-S-CORRUPT THROW THEN ;
: _DM-READ ( d -- ) >R R@ _DM-ROWKEY R@ _DI-GET THROW R> _DM-ROW! ;
\ Whether the message row exists; an existing row is read and checked.
: _DM-READ? ( d -- flag )
    >R R@ _DM-ROWKEY R@ _DI-GET DUP PERSIST-S-NOT-FOUND = IF DROP 2DROP R> DROP 0 EXIT THEN
    THROW R> _DM-ROW! -1 ;
: _DM-WRITE ( d -- )
    >R R@ _DM-ROWKEY R@ _DI.ROW PBTREE-VALUE-MAX R> _DI-PUT ;
: _DM-SCHEDULE ( d -- ) >R R@ _DM-DUEKEY R@ _DI.ID 1 CELLS R> _DI-PUT ;
: _DM-UNSCHEDULE ( d -- ) DUP _DM-DUEKEY ROT _DI-DELETE ;
: _DM-PAYLOAD ( d -- a n )
    >R R@ _DI.ROW R@ _DI-PAIR PSTORE-READ-RECORD-TX THROW
    R> _DI.WORK @ PSTORE-RECORD-PAYLOAD$ ;
\ A binding's value holds the identity, the lease end and the payload
\ reference that a retry is compared with, read into the lease buffer.
2 CELLS PERSIST-REF-SIZE + CONSTANT _DM-LEASE-BYTES
: _DM-LEASE@ ( type d -- id | 0 )
    >R R@ _DM-PEERKEY R@ _DI-GET DUP PERSIST-S-NOT-FOUND = IF DROP 2DROP R> DROP 0 EXIT THEN
    THROW _DM-LEASE-BYTES _DM-CHECK-LENGTH R@ _DI.LEASE _DM-LEASE-BYTES MOVE
    R> _DI.LEASE @ DUP 0> 0= IF PERSIST-S-CORRUPT THROW THEN ;
: _DM-LEASE-END ( d -- end ) _DI.LEASE CELL+ @ ;
\ Bind the key to the current message until END, replacing an ended lease.
: _DM-LEASE! ( type end d -- )
    >R OVER R@ _DM-LEASE@ IF OVER R@ _DM-LEASE-END R@ _DM-LEASEROW R@ _DI-DELETE THEN
    R@ _DI.ID @ R@ _DI.LEASE ! DUP R@ _DI.LEASE CELL+ !
    R@ _DI.ROW R@ _DI.LEASE 2 CELLS + PERSIST-REF-SIZE MOVE
    2DUP R@ _DM-LEASEROW R@ _DI.ID 1 CELLS R@ _DI-PUT
    DROP R@ _DM-PEERKEY R@ _DI.LEASE _DM-LEASE-BYTES R> _DI-PUT ;
: _DM-ADD-TIME ( instant interval -- result )
    OVER PERSIST-MAX-SIGNED SWAP - OVER < IF 2DROP PERSIST-MAX-SIGNED ELSE + THEN ;

: _DM-NEW ( d -- )
    >R R@ _DI.LAST @ DUP PERSIST-MAX-SIGNED = IF PERSIST-S-CAPACITY THROW THEN
    1+ DUP R@ _DI.LAST ! R@ _DI.ID !
    R@ _DI.DATA$ 2@ NIP R@ _DI.STORE @ PSTORE-SEGMENT-FILE@ PSEG-MEASURE THROW
    R@ _DI.WORK @ PSTORE-PROPOSED-ROOT@ DUP PROOTV.PAGE-COUNT @ _DI-COMMIT-PAGES +
    SWAP PROOTV.SEGMENT-TAIL @ ROT _DM-ADD-TIME R@ _DI-ROOM? 0= IF PERSIST-S-CAPACITY THROW THEN
    R@ _DI.ROW PBTREE-VALUE-MAX 0 FILL
    R@ _DI.DATA$ 2@ DUP 0= IF NIP 0 SWAP THEN R@ _DI.ROW R@ _DI-PAIR PSTORE-APPEND-RECORD THROW
    R@ _DI.NOW @ R@ _DM.DUE ! R@ _DI.UNTIL @ R> _DM.EXPIRY ! ;

: _DM-QUEUE ( d -- )
    >R 3 R@ _DM-LEASE@ IF R@ _DM-LEASE-END R@ _DI.NOW @ > IF PERSIST-S-CONFLICT THROW THEN THEN
    R@ _DM-NEW R@ _DI.INTERVAL @ R@ _DM.RETRY !
    R@ _DM-WRITE 9 R@ _DM-LIST R@ _DM-SCHEDULE
    R@ _DM-EXPIRYKEY R@ _DI.ID 1 CELLS R@ _DI-PUT
    3 R@ _DM.EXPIRY @ R@ _DM.RETRY @ _DM-ADD-TIME R@ _DM-LEASE! 1 R> _DI.OUTBOX +! ;

\ A retry inside the duplicate window is compared with the first copy,
\ through the lease, which outlives an inbox entry the operator removed.
: _DM-RECEIVE ( d -- )
    >R R@ _DI.KEY$ 2@ NIP IF 4 R@ _DM-LEASE@ ?DUP IF
        R@ _DM-LEASE-END R@ _DI.NOW @ > IF
            R@ _DI.ID ! R@ _DI.LEASE 2 CELLS + R@ _DI-PAIR PSTORE-READ-RECORD-TX THROW
            R@ _DI.WORK @ PSTORE-RECORD-PAYLOAD$ R@ _DI.DATA$ 2@ R@ _DI.CONTEXT @ R@ _DI.COMPARE @ EXECUTE
            0= IF PERSIST-S-CONFLICT THROW THEN R> DROP EXIT
        THEN DROP
    THEN THEN
    R@ _DM-NEW DELIVERY-RECEIVED R@ _DM-STATE! R@ _DM-WRITE 8 R@ _DM-LIST
    R@ _DI.KEY$ 2@ NIP IF 4 R@ _DI.UNTIL @ R@ _DM-LEASE! THEN 1 R> _DI.INBOX +! ;

: _DM-INPUT? ( a n d -- flag )
    >R 2DUP MSPAN-NONWRAPPING? 0= IF 2DROP R> DROP 0 EXIT THEN
    OVER 0= OVER 0<> AND IF 2DROP R> DROP 0 EXIT THEN
    2DUP R@ DELIVERY-SIZE MSPAN-OVERLAP? IF 2DROP R> DROP 0 EXIT THEN
    2DUP R@ _DI.STORE @ PSTORE-SPAN-DISJOINT? 0= IF 2DROP R> DROP 0 EXIT THEN
    R> _DI.WORK @ PSTORE-WORK-SPAN-DISJOINT? ;
: DELIVERY-SEPARATE? ( a n d -- flag ) _DM-INPUT? ;
: _DM-ARGS? ( d -- flag )
    >R R@ _DI.KEY$ 2@ DUP DELIVERY-KEY-MAX U> IF 2DROP R> DROP 0 EXIT THEN
    R@ _DM-INPUT? R@ _DI.DATA$ 2@ R@ _DM-INPUT? AND
    R@ _DI.NOW @ 0< 0= AND R@ _DI.UNTIL @ R> _DI.NOW @ > AND ;
: _DM-RESULT ( status d -- id status )
    OVER IF DROP 0 SWAP ELSE _DI.ID @ SWAP THEN ;

: DELIVERY-QUEUE ( key n payload n now expires retry d -- id status )
    >R R@ _DI.INTERVAL ! R@ _DI.UNTIL ! R@ _DI.NOW ! R@ _DI.DATA$ 2! R@ _DI.KEY$ 2!
    R@ _DM-ARGS? R@ _DI.INTERVAL @ 0> AND R@ _DI.KEY$ 2@ NIP 0<> AND
    0= IF R> DROP 0 PERSIST-S-INVALID EXIT THEN
    ['] _DM-QUEUE -1 R@ _DI-TRANSACT R> _DM-RESULT ;

: DELIVERY-RECEIVE ( key n payload n now remember-until same: delivery-equal context d -- id status )
    >R R@ _DI.CONTEXT ! R@ _DI.COMPARE ! R@ _DI.UNTIL ! R@ _DI.NOW ! R@ _DI.DATA$ 2! R@ _DI.KEY$ 2!
    R@ _DM-ARGS? R@ _DI.COMPARE @ 0<> AND 0= IF R> DROP 0 PERSIST-S-INVALID EXIT THEN
    ['] _DM-RECEIVE -1 R@ _DI-TRANSACT R> _DM-RESULT ;

: _DM-BIND-OWNER ( d -- )
    >R 6 R@ _DM-PREFIX 1 CELLS R@ _DI-GET DUP PERSIST-S-NOT-FOUND = IF
        DROP 2DROP 6 R@ _DM-PREFIX 1 CELLS R@ _DI.DATA$ 2@ R> _DI-PUT EXIT
    THEN THROW R> _DI.DATA$ 2@ COMPARE IF PERSIST-S-CONFLICT THROW THEN ;
: DELIVERY-BIND-OWNER ( identity n d -- status )
    >R DUP 1- PBTREE-VALUE-MAX U< 0= IF 2DROP R> DROP PERSIST-S-INVALID EXIT THEN
    2DUP R@ _DM-INPUT? 0= IF 2DROP R> DROP PERSIST-S-INVALID EXIT THEN
    R@ _DI.DATA$ 2! ['] _DM-BIND-OWNER -1 R> _DI-TRANSACT ;

: _DM-END ( state d -- )
    >R R@ _DM-UNSCHEDULE R@ _DM-EXPIRYKEY R@ _DI-DELETE R@ _DM-STATE! R@ _DI.NOW @ R@ _DM.DUE !
    R@ _DM-FINKEY R@ _DI.ID 1 CELLS R@ _DI-PUT R> _DM-WRITE ;
: _DM-PENDING? ( d -- flag )
    _DM-STATE@ DUP DELIVERY-REFUSED = SWAP DELIVERY-ACKED U< OR ;

: _DM-CLAIM ( d -- )
    >R R@ _DM-READ 0 R@ _DI.NUMBER !
    R@ _DM-PENDING? 0= IF R> DROP EXIT THEN
    R@ _DI.NOW @ R@ _DM.EXPIRY @ >= IF DELIVERY-EXPIRED R> _DM-END EXIT THEN
    R@ _DI.EVENT @ 0= R@ _DI.NOW @ R@ _DM.DUE @ < OR IF R> DROP EXIT THEN
    R@ _DM-UNSCHEDULE R@ _DM.ATTEMPTS @ DUP -1 4 RSHIFT = IF PERSIST-S-CAPACITY THROW THEN
    1+ DUP R@ _DM.ATTEMPTS ! R@ _DI.NUMBER !
    R@ _DI.NOW @ R@ _DM.RETRY @ _DM-ADD-TIME R@ _DM.EXPIRY @ MIN R@ _DM.DUE !
    DELIVERY-UNKNOWN R@ _DM-STATE! R@ _DM-SCHEDULE R@ _DM-WRITE
    R@ _DI.LOG 3 CELLS 0 FILL R@ _DI.NOW @ R@ _DI.LOG !
    DELIVERY-UNKNOWN R@ _DI.LOG 2 CELLS + !
    R@ _DM-LOGKEY R@ _DI.LOG 3 CELLS R> _DI-PUT ;

: DELIVERY-CLAIM ( id now port-ready? d -- attempt-or-zero status )
    >R R@ _DI.EVENT ! DUP 0< IF 2DROP R> DROP 0 PERSIST-S-INVALID EXIT THEN
    R@ _DI.NOW ! R@ _DI.ID ! ['] _DM-CLAIM -1 R@ _DI-TRANSACT
    DUP IF 0 SWAP ELSE R@ _DI.NUMBER @ SWAP THEN R> DROP ;

: _DM-LOG@ ( d -- )
    >R R@ _DM-LOGKEY R@ _DI-GET THROW 3 CELLS _DM-CHECK-LENGTH R> _DI.LOG 3 CELLS MOVE ;
: _DM-FINISH-LOADED ( d -- )
    >R R@ _DI.LOG @ R@ _DI.NOW @ > IF PERSIST-S-INVALID THROW THEN
    R@ _DI.LOG 2 CELLS + @ DELIVERY-UNKNOWN <> IF
        R@ _DI.LOG 2 CELLS + @ R> _DI.EVENT @ <> IF PERSIST-S-CONFLICT THROW THEN EXIT
    THEN R@ _DI.NOW @ R@ _DI.LOG CELL+ ! R@ _DI.EVENT @ R@ _DI.LOG 2 CELLS + !
    R@ _DM-LOGKEY R@ _DI.LOG 3 CELLS R@ _DI-PUT
    R@ _DM-READ R@ _DI.EVENT @ DELIVERY-REFUSED = IF 16 R@ _DM.STATE +! THEN
    R@ _DI.NUMBER @ R@ _DM.ATTEMPTS @ = R@ _DM-STATE@ DELIVERY-UNKNOWN = AND
    IF R@ _DI.EVENT @ R@ _DM-STATE! ELSE
        R@ _DI.EVENT @ DELIVERY-REFUSED <> IF R> DROP EXIT THEN
    THEN R> _DM-WRITE ;

\ A message that retention removed after it finished has no attempt left
\ to record; its handoff changes nothing.
: _DM-FINISH ( d -- ) DUP _DM-READ? IF DUP _DM-LOG@ _DM-FINISH-LOADED ELSE DROP THEN ;
\ Revalidate a frame waiting for an audio device or another atomic sink.
\ An expired or superseded claim that never reached that sink can be closed
\ as locally refused. A prior peer settlement remains authoritative.
: _DM-CHECK-CLAIM ( d -- )
    >R R@ _DM-READ? 0= IF 0 R> _DI.UNTIL ! EXIT THEN
    R@ _DM-STATE@ DELIVERY-UNKNOWN = R@ _DM.ATTEMPTS @ R@ _DI.NUMBER @ = AND IF
        R@ _DI.NOW @ R@ _DM.EXPIRY @ < IF R@ _DM.EXPIRY @ R> _DI.UNTIL ! EXIT THEN
        DELIVERY-EXPIRED R@ _DM-END
    THEN R@ _DM-LOG@ R@ _DI.LOG 2 CELLS + @ DELIVERY-UNKNOWN = IF
        DELIVERY-REFUSED R@ _DI.EVENT ! R@ _DM-FINISH-LOADED THEN 0 R> _DI.UNTIL ! ;
: DELIVERY-CHECK-CLAIM ( id attempt now d -- expires-or-zero status )
    >R DUP 0< 2 PICK 0> 0= OR IF DROP 2DROP R> DROP 0 PERSIST-S-INVALID EXIT THEN
    R@ _DI.NOW ! R@ _DI.NUMBER ! R@ _DI.ID !
    ['] _DM-CHECK-CLAIM -1 R@ _DI-TRANSACT DUP IF 0 SWAP ELSE R@ _DI.UNTIL @ SWAP THEN R> DROP ;

: DELIVERY-HANDOFF ( id attempt now accepted? d -- status )
    >R IF DELIVERY-SUBMITTED ELSE DELIVERY-REFUSED THEN R@ _DI.EVENT !
    R@ _DI.NOW ! R@ _DI.NUMBER ! R@ _DI.ID ! ['] _DM-FINISH -1 R> _DI-TRANSACT ;

: _DM-SETTLE ( d -- )
    >R 3 R@ _DM-LEASE@ DUP R@ _DI.ID ! 0= IF R> DROP EXIT THEN
    R@ _DM-READ? 0= IF 0 R> _DI.ID ! EXIT THEN
    R@ _DM-STATE@ R@ _DI.EVENT @ = IF R> DROP EXIT THEN
    R@ _DM-PENDING? IF
        R@ _DI.NOW @ R@ _DM.EXPIRY @ >= IF DELIVERY-EXPIRED R@ _DM-END ELSE
            R@ _DM.ATTEMPTS @ R@ _DM.STATE @ 4 RSHIFT > IF R@ _DI.EVENT @ R> _DM-END EXIT THEN
        THEN
    THEN 0 R> _DI.ID ! ;
: DELIVERY-SETTLE ( key n now accepted? d -- id-or-zero status )
    >R IF DELIVERY-ACKED ELSE DELIVERY-REJECTED THEN R@ _DI.EVENT !
    DUP 0< IF DROP 2DROP R> DROP 0 PERSIST-S-INVALID EXIT THEN R@ _DI.NOW !
    DUP 1- DELIVERY-KEY-MAX U< 0= IF 2DROP R> DROP 0 PERSIST-S-INVALID EXIT THEN
    2DUP R@ _DM-INPUT? 0= IF 2DROP R> DROP 0 PERSIST-S-INVALID EXIT THEN R@ _DI.KEY$ 2!
    ['] _DM-SETTLE -1 R@ _DI-TRANSACT R> _DM-RESULT ;

: _DM-LOAD-DATA ( d -- ) DUP _DM-READ DUP _DM-PAYLOAD ROT _DI.DATA$ 2! ;
: DELIVERY-PAYLOAD ( id d -- a n status )
    >R R@ _DI.ID ! ['] _DM-LOAD-DATA 0 R@ _DI-TRANSACT ?DUP IF
        R> DROP 0 0 ROT EXIT THEN R> _DI.DATA$ 2@ 0 ;
: DELIVERY-STATUS ( id d -- state attempts deadline expires status )
    >R R@ _DI.ID ! ['] _DM-READ 0 R@ _DI-TRANSACT ?DUP IF
        R> DROP >R 0 0 0 0 R> EXIT THEN
    R@ _DM-STATE@ R@ _DM.ATTEMPTS @ R@ _DM.DUE @ R> _DM.EXPIRY @ 0 ;
: DELIVERY-ATTEMPT ( id number d -- started finished outcome status )
    >R R@ _DI.NUMBER ! R@ _DI.ID ! ['] _DM-LOG@ 0 R@ _DI-TRANSACT ?DUP IF
        R> DROP >R 0 0 0 R> EXIT THEN
    R@ _DI.LOG @ R@ _DI.LOG CELL+ @ R> _DI.LOG 2 CELLS + @ 0 ;
: DELIVERY-COUNTS ( d -- incoming outgoing status )
    >R ['] _DI-NOOP 0 R@ _DI-TRANSACT ?DUP IF R> DROP 0 0 ROT EXIT THEN
    R@ _DI.INBOX @ R> _DI.OUTBOX @ 0 ;

: DELIVERY-USAGE ( d -- page-bytes segment-bytes root-reserve limit )
    DUP _DI.STORE @ PSTORE-CURRENT-ROOT@ DUP PROOTV.PAGE-COUNT @ PERSIST-PAGE-SIZE *
    SWAP PROOTV.SEGMENT-TAIL @ 2 PROOT-RECORD-SIZE * 3 ROLL _DI.LIMIT @ ;
\ Pages waiting for both root slots to pass their retirement, and pages
\ ready for reuse. Both stay inside the page bytes that usage reports.
: DELIVERY-REUSE@ ( d -- retired reusable )
    _DI.RECLAIM DUP RECLAIM-RETIRED-COUNT@ SWAP RECLAIM-REUSABLE-COUNT@ ;
\ One maintenance commit of STEPS steps while retired pages wait for
\ reclamation, and no work when none do. The caller paces the commits.
: DELIVERY-MAINTAIN ( steps d -- retired status )
    >R DUP 1 DELIVERY-STEPS-MAX 1+ WITHIN 0= IF DROP R> DROP 0 PERSIST-S-INVALID EXIT THEN
    R@ DELIVERY-REUSE@ DROP 0= IF DROP R> DROP 0 0 EXIT THEN
    R@ _DI.NUMBER ! ['] _DI-MAINTAIN -1 R@ _DI-TRANSACT R> DELIVERY-REUSE@ DROP SWAP ;


: _DM-SEEK ( key n d -- key n value n status )
    >R R@ _DI.ROOT R@ _DI.TREE R@ _DI.CURSOR PBTREE-CURSOR-INIT THROW
    R@ _DI.ROOT R@ _DI.TREE R@ _DI.CURSOR R> _DI.BTW PBTREE-SEEK ;
: _DM-LIST-NEXT ( after-id type d -- id-or-zero )
    >R OVER 0< IF PERSIST-S-INVALID THROW THEN
    OVER PERSIST-MAX-SIGNED = IF 2DROP R> DROP 0 EXIT THEN
    ['] _DI-NOOP 0 R@ _DI-TRANSACT THROW
    TUCK SWAP 1+ R@ _DM-LISTKEY R> _DM-SEEK
    DUP PERSIST-S-NOT-FOUND = IF DROP 2DROP 2DROP DROP 0 EXIT THEN
    THROW 2DROP OVER @ 3 ROLL <> IF 2DROP 0 EXIT THEN
    2 CELLS _DM-CHECK-LENGTH CELL+ @ BSWAP ;
: _DM-NEXT ( after-id type d -- id-or-zero status )
    ['] _DM-LIST-NEXT CATCH DUP IF >R DROP 2DROP 0 R> THEN ;
: DELIVERY-NEXT-IN ( after-id d -- id-or-zero status ) 8 SWAP _DM-NEXT ;
: DELIVERY-NEXT-OUT ( after-id d -- id-or-zero status ) 9 SWAP _DM-NEXT ;

: _DM-EARLIEST ( now type d -- id-or-zero )
    >R ['] _DI-NOOP 0 R@ _DI-TRANSACT THROW
    DUP R@ _DM-PREFIX 1 CELLS R> _DM-SEEK DUP PERSIST-S-NOT-FOUND = IF DROP 2DROP 2DROP 2DROP 0 EXIT THEN
    THROW 2DROP OVER @ 3 ROLL <> IF 2DROP DROP 0 EXIT THEN
    3 CELLS _DM-CHECK-LENGTH DUP CELL+ @ BSWAP ROT > IF DROP 0 ELSE 2 CELLS + @ BSWAP THEN ;
: _DM-FIRST ( now type d -- id-or-zero status )
    2 PICK 0< IF DROP 2DROP 0 PERSIST-S-INVALID EXIT THEN
    ['] _DM-EARLIEST CATCH DUP IF >R DROP 2DROP 0 R> THEN ;
: DELIVERY-DUE ( now d -- id-or-zero status ) 2 SWAP _DM-FIRST ;
: DELIVERY-EXPIRING ( now d -- id-or-zero status ) 7 SWAP _DM-FIRST ;

\ The open store publishes a new generation after a durable mutation.
: DELIVERY-GENERATION@ ( d -- generation ) _DI.STORE @ PSTORE-GENERATION@ ;

\ Removing an entry deletes its row, list entry and attempt records: an
\ inbox entry at any time, a sent message once it finished. A binding's
\ lease outlives the entry, so a retry is still recognized; pruning drops
\ it when the lease ends. The segment keeps the record until compaction,
\ and the removed count and bytes report that space.
: _DM-DROP-LOGS ( d -- )
    >R R@ _DM.ATTEMPTS @ BEGIN DUP WHILE
        DUP R@ _DI.NUMBER ! R@ _DM-LOGKEY R@ _DI-DELETE 1-
    REPEAT DROP R> DROP ;
: _DM-DROP ( d -- )
    >R R@ _DM-STATE@ DUP DELIVERY-RECEIVED = IF DROP 8 -1 R@ _DI.INBOX +! ELSE
        DELIVERY-ACKED DELIVERY-RECEIVED WITHIN 0= IF PERSIST-S-CONFLICT THROW THEN
        R@ _DM-FINKEY R@ _DI-DELETE 9 -1 R@ _DI.OUTBOX +!
    THEN R@ _DI.ID @ R@ _DM-LISTKEY R@ _DI-DELETE R@ _DM-DROP-LOGS
    R@ _DM-ROWKEY R@ _DI-DELETE 1 R@ _DI.REMOVED +! R@ _DI.ROW PREF.SPAN @ R> _DI.REMOVED-BYTES +! ;
: _DM-REMOVE ( d -- ) DUP _DM-READ _DM-DROP ;
: DELIVERY-REMOVE ( id d -- status )
    >R DUP 0> 0= IF DROP R> DROP PERSIST-S-INVALID EXIT THEN
    R@ _DI.ID ! ['] _DM-REMOVE -1 R> _DI-TRANSACT ;
: DELIVERY-REMOVED ( d -- count bytes status )
    >R ['] _DI-NOOP 0 R@ _DI-TRANSACT ?DUP IF R> DROP 0 0 ROT EXIT THEN
    R@ _DI.REMOVED @ R> _DI.REMOVED-BYTES @ 0 ;

\ The caller owns the retention policy. SENT-AGE is the seconds after its
\ final transition when a finished sent message goes, or -1 to keep them.
\ INBOX-LIMIT is how many received messages stay, or 0 for no limit. An
\ opened mailbox keeps everything until the caller sets a policy.
: DELIVERY-RETENTION! ( sent-age inbox-limit d -- status )
    >R DUP 0< 2 PICK -1 < OR IF 2DROP R> DROP PERSIST-S-INVALID EXIT THEN
    R@ _DI.INBOX-LIMIT ! R> _DI.SENT-AGE ! 0 ;

\ Retention finds its next removal outside the write transaction, because
\ a tree cursor runs a read transaction of its own, then confirms and makes
\ it inside one. Operations on a descriptor are serialized, so the row found
\ is still the earliest when the write begins.
\ The first key of TYPE, copied to the key buffer with its length kept in
\ the key pair; false when there is none.
: _DM-HEAD-KEY ( type d -- flag )
    >R DUP R@ _DM-PREFIX 1 CELLS R@ _DM-SEEK DUP PERSIST-S-NOT-FOUND = IF
        DROP 2DROP 2DROP DROP R> DROP 0 EXIT THEN THROW 2DROP
    OVER @ 3 PICK <> IF 2DROP DROP R> DROP 0 EXIT THEN
    ROT DROP TUCK R@ _DI.KEY SWAP MOVE R@ _DI.KEY SWAP R> _DI.KEY$ 2! -1 ;
\ Whether the earliest lease of binding TYPE ended by now.
: _DM-LEASE-DUE? ( type d -- flag )
    >R 7 + R@ _DM-HEAD-KEY 0= IF R> DROP 0 EXIT THEN
    R@ _DI.KEY CELL+ @ BSWAP R> _DI.NOW @ > 0= ;
\ Whether the earliest finished sent message passed the sent age.
: _DM-SENT-DUE? ( d -- flag )
    >R R@ _DI.SENT-AGE @ 0< IF R> DROP 0 EXIT THEN
    12 R@ _DM-HEAD-KEY 0= IF R> DROP 0 EXIT THEN
    R@ _DI.KEY CELL+ @ BSWAP R@ _DI.SENT-AGE @ _DM-ADD-TIME R@ _DI.NOW @ > IF
        R> DROP 0 EXIT THEN
    R@ _DI.KEY 2 CELLS + @ BSWAP R> _DI.ID ! -1 ;
\ Whether more received messages remain than the limit; the oldest is due.
: _DM-INBOX-DUE? ( d -- flag )
    >R R@ _DI.INBOX-LIMIT @ ?DUP 0= IF R> DROP 0 EXIT THEN
    R@ _DI.INBOX @ < 0= IF R> DROP 0 EXIT THEN
    8 R@ _DM-HEAD-KEY 0= IF PERSIST-S-CORRUPT THROW THEN
    R@ _DI.KEY CELL+ @ BSWAP R> _DI.ID ! -1 ;
\ The removal due now: 1 an ended outgoing lease, 2 an ended incoming
\ lease, 3 an aged sent message, 4 the oldest received message beyond the
\ limit, or 0 for none.
: _DM-PRUNE-FIND ( d -- kind )
    3 OVER _DM-LEASE-DUE? IF DROP 1 EXIT THEN
    4 OVER _DM-LEASE-DUE? IF DROP 2 EXIT THEN
    DUP _DM-SENT-DUE? IF DROP 3 EXIT THEN
    _DM-INBOX-DUE? IF 4 ELSE 0 THEN ;
\ Drop the found lease row and the binding it orders: the binding's key is
\ the lease type less seven, then the correlation key.
: _DM-LEASE-DROP ( d -- )
    >R R@ _DI.KEY$ 2@ R@ _DI-GET DUP PERSIST-S-NOT-FOUND = IF
        DROP 2DROP R> DROP EXIT THEN THROW 2DROP
    R@ _DI.KEY$ 2@ R@ _DI-DELETE -1 R@ _DI.NUMBER !
    R@ _DI.KEY @ 7 - R@ _DI.KEY CELL+ !
    R@ _DI.KEY CELL+ R@ _DI.KEY$ @ 1 CELLS - R> _DI-DELETE ;
: _DM-PRUNE-APPLY ( d -- )
    0 OVER _DI.NUMBER ! DUP _DI.EVENT @ 3 < IF _DM-LEASE-DROP EXIT THEN
    DUP _DM-READ? IF -1 OVER _DI.NUMBER ! _DM-DROP ELSE DROP THEN ;
\ One retention commit: an ended lease, an aged sent message or the oldest
\ received message beyond the limit, in that order. REMOVED is zero when
\ nothing was due, and then nothing is written.
: DELIVERY-PRUNE ( now d -- removed status )
    >R DUP 0< IF DROP R> DROP 0 PERSIST-S-INVALID EXIT THEN R@ _DI.NOW !
    ['] _DI-NOOP 0 R@ _DI-TRANSACT ?DUP IF R> DROP 0 SWAP EXIT THEN
    R@ ['] _DM-PRUNE-FIND CATCH ?DUP IF NIP R> DROP 0 SWAP EXIT THEN
    ?DUP 0= IF R> DROP 0 0 EXIT THEN R@ _DI.EVENT !
    ['] _DM-PRUNE-APPLY -1 R@ _DI-TRANSACT DUP IF 0 SWAP ELSE R@ _DI.NUMBER @ 0<> 1 AND SWAP THEN
    R> DROP ;
