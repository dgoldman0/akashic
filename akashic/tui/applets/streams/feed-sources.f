\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ feed-sources.f - Streams' feed sources on the SR3 store
\ =====================================================================
\ One caller-owned owner keeps a user's feed sources in the SR3 store in
\ a folder of the caller's: each source is an ingress connector whose
\ record carries its label and URL as its description, and whose
\ subscription checkpoint remembers what the feed last listed.  OPEN
\ provisions the store when it is absent and lists the sources; the
\ cards that come of them need no fetch, since each holds its last
\ refresh's time and outcome and the newest title.
\
\ A refresh runs through the caller's external I/O service, one at a
\ time: queued sources start in turn as TICK finds the service free, each
\ through its own feed connector (feed-connector.f), which the owner makes
\ on the source's first refresh and keeps for its items.  A fetch that
\ succeeds commits before the service's owner takes the result; one that
\ fails, times out or is cancelled records its outcome, and the
\ subscription stays as it was.  The items of all sources' last content
\ refreshes are the events, newest first by when their subscription first
\ listed them.
\
\ The store follows its folder's access: a read-only folder lists and
\ refreshes nothing new into the store, and every change is refused.  The
\ audit span the store's cold open needs grows with the store.
\
\ The store is Streams' one operational store: the owner lends its open
\ spool to Streams' other connectors (FEEDSRC-STORE@), such as the
\ posting destination's outbox, which keep their own records in it and
\ let go of it before the owner closes.
\
\ Memory: the owner's descriptor is the caller's; the store's working
\ memory, the source table, the events and each source's connector are
\ taken from the heap as they are needed and given back at CLOSE.  Calls
\ are serialized on the owning applet's thread.
\ =====================================================================

PROVIDED akashic-streams-feedsrc

REQUIRE feed-connector.f
REQUIRE ../../../net/external-io.f
REQUIRE ../../../utils/fs/place-folder.f
REQUIRE ../../../utils/merge-sort.f
REQUIRE ../../../math/random.f

0 CONSTANT FEEDSRC-S-OK
1 CONSTANT FEEDSRC-S-INVALID
2 CONSTANT FEEDSRC-S-STATE       \ closed, blocked, or the source is fetching
3 CONSTANT FEEDSRC-S-NOMEM
4 CONSTANT FEEDSRC-S-STORE       \ FEEDSRC-STORE-STATUS@ names the spool's
5 CONSTANT FEEDSRC-S-NOT-FOUND
6 CONSTANT FEEDSRC-S-BUSY        \ a fetch's cleanup is still under way
7 CONSTANT FEEDSRC-S-OFFLINE     \ no port binding or external I/O service
8 CONSTANT FEEDSRC-S-READ-ONLY
9 CONSTANT FEEDSRC-S-DISABLED

0 CONSTANT FEEDSRC-STATE-CLOSED
1 CONSTANT FEEDSRC-STATE-OPEN
2 CONSTANT FEEDSRC-STATE-BLOCKED

0x5352434645454453 CONSTANT _FSRC-MAGIC  \ "SDEEFCRS"

\ A new source's declared behaviour: how long its fetch may take.
10000 CONSTANT _FSRC-CONNECT-MS
60000 CONSTANT _FSRC-OPERATION-MS
30000 CONSTANT _FSRC-IDLE-MS

\ ---------------------------------------------------------------------
\ A source
\ ---------------------------------------------------------------------

1 CONSTANT _FSRC-F-PENDING

  0 CONSTANT _FSE-FLAGS
  8 CONSTANT _FSE-RECORD
_FSE-RECORD STREAMS-OPCONN-SIZE + CONSTANT _FSE-DESCRIPTION-A
_FSE-DESCRIPTION-A  8 + CONSTANT _FSE-DESCRIPTION-U
_FSE-DESCRIPTION-U  8 + CONSTANT _FSE-HEAD-PRESENT
_FSE-HEAD-PRESENT   8 + CONSTANT _FSE-ORDER
_FSE-ORDER          8 + CONSTANT _FSE-COMMITTED-MS
_FSE-COMMITTED-MS   8 + CONSTANT _FSE-HEAD-OUTCOME
_FSE-HEAD-OUTCOME   8 + CONSTANT _FSE-ITEM-COUNT
_FSE-ITEM-COUNT     8 + CONSTANT _FSE-TITLE-A
_FSE-TITLE-A        8 + CONSTANT _FSE-TITLE-U
_FSE-TITLE-U        8 + CONSTANT _FSE-LAST-OUTCOME
_FSE-LAST-OUTCOME   8 + CONSTANT _FSE-LAST-DETAIL
_FSE-LAST-DETAIL    8 + CONSTANT _FSE-FEED
_FSE-FEED           8 + CONSTANT FEEDSRC-SOURCE-SIZE

: FSRC.FLAGS  ( source -- a ) _FSE-FLAGS + ;
\ The connector record as the store keeps it.
: FSRC.RECORD  ( source -- connector ) _FSE-RECORD + ;
: FSRC.DESCRIPTION-A  ( source -- a ) _FSE-DESCRIPTION-A + ;
: FSRC.DESCRIPTION-U  ( source -- a ) _FSE-DESCRIPTION-U + ;
\ The head of its subscription: whether it has one, its content refresh
\ number, when its last refresh committed and how it ended, its items.
: FSRC.HEAD-PRESENT  ( source -- a ) _FSE-HEAD-PRESENT + ;
: FSRC.ORDER  ( source -- a ) _FSE-ORDER + ;
: FSRC.COMMITTED-MS  ( source -- a ) _FSE-COMMITTED-MS + ;
: FSRC.HEAD-OUTCOME  ( source -- a ) _FSE-HEAD-OUTCOME + ;
: FSRC.ITEM-COUNT  ( source -- a ) _FSE-ITEM-COUNT + ;
: FSRC.TITLE-A  ( source -- a ) _FSE-TITLE-A + ;
: FSRC.TITLE-U  ( source -- a ) _FSE-TITLE-U + ;
\ How this session's last refresh of it ended: a FEEDC-O- outcome.
: FSRC.LAST-OUTCOME  ( source -- a ) _FSE-LAST-OUTCOME + ;
: FSRC.LAST-DETAIL  ( source -- a ) _FSE-LAST-DETAIL + ;
\ Its feed connector, which holds its items, or 0 before its first
\ refresh.
: FSRC.FEED  ( source -- a ) _FSE-FEED + ;

: FSRC-ID  ( source -- rid ) FSRC.RECORD SOPCONN.CONNECTOR-ID ;
: FSRC-REVISION  ( source -- revision ) FSRC.RECORD SOPCONN.REVISION @ ;
: FSRC-ENABLED?  ( source -- flag ) FSRC.RECORD SOPCONN.ENABLED @ 1 = ;
: FSRC-REFRESH-ON-OPEN?  ( source -- flag )
    FSRC.RECORD SOPCONN.FLAGS @ STREAMS-OPCONN-F-REFRESH-ON-OPEN AND 0<> ;
: FSRC-PENDING?  ( source -- flag ) FSRC.FLAGS @ _FSRC-F-PENDING AND 0<> ;

\ Its label and URL, from its description.
: FSRC-LABEL$  ( source -- a u )
    DUP FSRC.DESCRIPTION-A @ SWAP FSRC.DESCRIPTION-U @
    STREAMS-OPCONN-DESCRIPTION@ 0= IF 2DROP 2DROP 0 0 EXIT THEN
    2DROP ;
: FSRC-URL$  ( source -- a u )
    DUP FSRC.DESCRIPTION-A @ SWAP FSRC.DESCRIPTION-U @
    STREAMS-OPCONN-DESCRIPTION@ 0= IF 2DROP 2DROP 0 0 EXIT THEN
    2SWAP 2DROP ;
\ The newest item's title its subscription holds.
: FSRC-TITLE$  ( source -- a u ) DUP FSRC.TITLE-A @ SWAP FSRC.TITLE-U @ ;

\ ---------------------------------------------------------------------
\ The owner and its store's working memory
\ ---------------------------------------------------------------------

  0 CONSTANT _FSO-MAGIC
  8 CONSTANT _FSO-STATE
 16 CONSTANT _FSO-STORE-STATUS
 24 CONSTANT _FSO-READ-ONLY
 32 CONSTANT _FSO-RUNTIME
 40 CONSTANT _FSO-AUDIT-A
 48 CONSTANT _FSO-AUDIT-U
 56 CONSTANT _FSO-SOURCES
 64 CONSTANT _FSO-COUNT
 72 CONSTANT _FSO-CAPACITY
 80 CONSTANT _FSO-BIND-CONTEXT
 88 CONSTANT _FSO-BIND-XT
 96 CONSTANT _FSO-RELEASE-XT
104 CONSTANT _FSO-SERVICE
112 CONSTANT _FSO-OWNER-ID
120 CONSTANT _FSO-OWNER-GEN
128 CONSTANT _FSO-REQUEST-GEN
136 CONSTANT _FSO-ACTIVE
144 CONSTANT _FSO-EVENTS
152 CONSTANT _FSO-EVENT-COUNT
160 CONSTANT _FSO-OP
_FSO-OP XIO-OP-SIZE + CONSTANT FEEDSRC-SIZE

: FSO.MAGIC  ( owner -- a ) _FSO-MAGIC + ;
: FSO.STATE  ( owner -- a ) _FSO-STATE + ;
: FSO.STORE-STATUS  ( owner -- a ) _FSO-STORE-STATUS + ;
: FSO.READ-ONLY  ( owner -- a ) _FSO-READ-ONLY + ;
: FSO.RUNTIME  ( owner -- a ) _FSO-RUNTIME + ;
: FSO.AUDIT-A  ( owner -- a ) _FSO-AUDIT-A + ;
: FSO.AUDIT-U  ( owner -- a ) _FSO-AUDIT-U + ;
: FSO.SOURCES  ( owner -- a ) _FSO-SOURCES + ;
: FSO.COUNT  ( owner -- a ) _FSO-COUNT + ;
: FSO.CAPACITY  ( owner -- a ) _FSO-CAPACITY + ;
: FSO.BIND-CONTEXT  ( owner -- a ) _FSO-BIND-CONTEXT + ;
: FSO.BIND-XT  ( owner -- a ) _FSO-BIND-XT + ;
: FSO.RELEASE-XT  ( owner -- a ) _FSO-RELEASE-XT + ;
: FSO.SERVICE  ( owner -- a ) _FSO-SERVICE + ;
: FSO.OWNER-ID  ( owner -- a ) _FSO-OWNER-ID + ;
: FSO.OWNER-GEN  ( owner -- a ) _FSO-OWNER-GEN + ;
: FSO.REQUEST-GEN  ( owner -- a ) _FSO-REQUEST-GEN + ;
\ The source fetching, or -1.
: FSO.ACTIVE  ( owner -- a ) _FSO-ACTIVE + ;
: FSO.EVENTS  ( owner -- a ) _FSO-EVENTS + ;
: FSO.EVENT-COUNT  ( owner -- a ) _FSO-EVENT-COUNT + ;
: FSO.OP  ( owner -- operation ) _FSO-OP + ;

: _FSRC-CELLS  ( u -- u' ) 7 + -8 AND ;
PERSIST-PATH-MAX _FSRC-CELLS 8 + CONSTANT _FSR-PATH-SLOT

  0 CONSTANT _FSR-STORE
_FSR-STORE PSTORE-SIZE _FSRC-CELLS + CONSTANT _FSR-PSTORE-WORK
_FSR-PSTORE-WORK PSTORE-WORK-SIZE _FSRC-CELLS + CONSTANT _FSR-RECORD-BUFFER
_FSR-RECORD-BUFFER STREAMS-SPOOL-RECORD-BUFFER-MIN _FSRC-CELLS +
    CONSTANT _FSR-GUARD
_FSR-GUARD GUARD-SPIN-SIZE _FSRC-CELLS + CONSTANT _FSR-SPOOL
_FSR-SPOOL STREAMS-SPOOL-SIZE _FSRC-CELLS + CONSTANT _FSR-WORK
_FSR-WORK STREAMS-SPOOL-WORK-SIZE _FSRC-CELLS + CONSTANT _FSR-PATHS
_FSR-PATHS _FSR-PATH-SLOT 4 * + CONSTANT _FSR-IDENTITY
_FSR-IDENTITY PERSIST-IDENTITY-SIZE + CONSTANT _FSR-RECORD
_FSR-RECORD STREAMS-OPCONN-SIZE + CONSTANT _FSR-HEAD
_FSR-HEAD STREAMS-OPCHECKPOINT-SIZE + CONSTANT _FSR-SPEC
_FSR-SPEC HRES-SPEC-SIZE _FSRC-CELLS + CONSTANT _FSR-AFTER
_FSR-AFTER RID-SIZE + CONSTANT _FSRC-RUNTIME-SIZE

: _FSO-RT  ( owner -- runtime ) FSO.RUNTIME @ ;
: _FSO-STORE  ( owner -- store ) _FSO-RT _FSR-STORE + ;
: _FSO-PSTORE-WORK  ( owner -- work ) _FSO-RT _FSR-PSTORE-WORK + ;
: _FSO-SPOOL  ( owner -- spool ) _FSO-RT _FSR-SPOOL + ;
: _FSO-WORK  ( owner -- work ) _FSO-RT _FSR-WORK + ;
: _FSO-PATH  ( index owner -- slot ) _FSO-RT _FSR-PATHS + SWAP _FSR-PATH-SLOT * + ;
: _FSO-IDENTITY  ( owner -- identity ) _FSO-RT _FSR-IDENTITY + ;
: _FSO-RECORD  ( owner -- connector ) _FSO-RT _FSR-RECORD + ;
: _FSO-HEAD  ( owner -- checkpoint ) _FSO-RT _FSR-HEAD + ;
: _FSO-SPEC  ( owner -- spec ) _FSO-RT _FSR-SPEC + ;
: _FSO-AFTER  ( owner -- rid ) _FSO-RT _FSR-AFTER + ;

: FEEDSRC-VALID?  ( owner -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP FEEDSRC-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    FSO.MAGIC @ _FSRC-MAGIC = ;

: FEEDSRC-STATE@  ( owner -- state ) FSO.STATE @ ;
: FEEDSRC-STORE-STATUS@  ( owner -- status ) FSO.STORE-STATUS @ ;
: FEEDSRC-COUNT@  ( owner -- count ) FSO.COUNT @ ;
: FEEDSRC-ACTIVE@  ( owner -- index|-1 ) FSO.ACTIVE @ ;

\ The open store's spool and its work, and whether its folder is only to
\ read, for another connector of Streams; STATE while it is not open.
: FEEDSRC-STORE@  ( owner -- spool work read-only? status )
    DUP FSO.STATE @ FEEDSRC-STATE-OPEN <> IF
        DROP 0 0 0 FEEDSRC-S-STATE EXIT
    THEN
    DUP _FSO-SPOOL OVER _FSO-WORK ROT FSO.READ-ONLY @ FEEDSRC-S-OK ;

\ Source INDEX, or 0.
: FEEDSRC-SOURCE  ( index owner -- source|0 )
    2DUP FSO.COUNT @ U< 0= IF 2DROP 0 EXIT THEN
    FSO.SOURCES @ SWAP FEEDSRC-SOURCE-SIZE * + ;

\ The index of the source of connector RID, or -1.
: FEEDSRC-FIND  ( rid owner -- index|-1 )
    0
    BEGIN DUP 2 PICK FSO.COUNT @ < WHILE
        DUP 2 PICK FEEDSRC-SOURCE FSRC-ID 3 PICK RID= IF NIP NIP EXIT THEN
        1+
    REPEAT
    DROP 2DROP -1 ;

: _FSRC-ALLOCATE  ( u -- a|0 )
    DUP 0= IF EXIT THEN
    ALLOCATE IF DROP 0 THEN ;

\ Wipe and give back U bytes at the address in A-FIELD; zero both fields.
: _FSRC-FREE-SPAN  ( a-field u-field -- )
    OVER @ ?DUP IF OVER @ 0 FILL OVER @ FREE THEN
    0 SWAP ! 0 SWAP ! ;

: FEEDSRC-INIT  ( owner -- )
    DUP FEEDSRC-SIZE 0 FILL
    -1 OVER FSO.ACTIVE !
    _FSRC-MAGIC SWAP FSO.MAGIC ! ;

\ ---------------------------------------------------------------------
\ A source's parts: its description and title copies, its connector
\ ---------------------------------------------------------------------

: _FSRC-FEED-FREE  ( source -- )
    DUP FSRC.FEED @ ?DUP IF
        DUP FEEDC-RELEASE DROP DUP FEED-CONNECTOR-SIZE 0 FILL FREE
    THEN
    0 SWAP FSRC.FEED ! ;

: _FSRC-SOURCE-FREE  ( source -- )
    DUP FSRC.DESCRIPTION-A OVER FSRC.DESCRIPTION-U _FSRC-FREE-SPAN
    DUP FSRC.TITLE-A OVER FSRC.TITLE-U _FSRC-FREE-SPAN
    DUP _FSRC-FEED-FREE
    FEEDSRC-SOURCE-SIZE 0 FILL ;

VARIABLE _FSB-O

\ Copy LENGTH bytes of BLOB into new memory at A-FIELD and U-FIELD.
: _FSRC-BLOB-COPY  ( blob length a-field u-field -- status )
    >R >R
    DUP 0= IF 2DROP R> R> 2DROP FEEDSRC-S-OK EXIT THEN
    DUP _FSRC-ALLOCATE DUP 0= IF
        DROP 2DROP R> R> 2DROP FEEDSRC-S-NOMEM EXIT
    THEN
    ( blob u a )
    DUP R> ! OVER R> !
    0 ROT ROT
    _FSB-O @ _FSO-SPOOL _FSB-O @ _FSO-WORK STREAMS-SPOOL-BLOB-READ
    DUP IF _FSB-O @ FSO.STORE-STATUS ! FEEDSRC-S-STORE EXIT THEN ;

\ The head of SOURCE's subscription and its newest title.
: _FSRC-HEAD-LOAD  ( source owner -- status )
    _FSB-O !
    DUP FSRC.TITLE-A OVER FSRC.TITLE-U _FSRC-FREE-SPAN
    0 OVER FSRC.HEAD-PRESENT !
    DUP FSRC-ID _FSB-O @ _FSO-HEAD
    _FSB-O @ _FSO-SPOOL _FSB-O @ _FSO-WORK STREAMS-SPOOL-SUBSCRIPTION@
    DUP STREAMS-SPOOL-S-NOT-FOUND = IF 2DROP FEEDSRC-S-OK EXIT THEN
    ?DUP IF _FSB-O @ FSO.STORE-STATUS ! DROP FEEDSRC-S-STORE EXIT THEN
    -1 OVER FSRC.HEAD-PRESENT !
    _FSB-O @ _FSO-HEAD SOPCHECKPOINT.ORDER @ OVER FSRC.ORDER !
    _FSB-O @ _FSO-HEAD SOPCHECKPOINT.COMMITTED-MS @
        OVER FSRC.COMMITTED-MS !
    _FSB-O @ _FSO-HEAD SOPCHECKPOINT.OUTCOME @ OVER FSRC.HEAD-OUTCOME !
    _FSB-O @ _FSO-HEAD SOPCHECKPOINT.ITEM-COUNT @ OVER FSRC.ITEM-COUNT !
    _FSB-O @ _FSO-HEAD SOPCHECKPOINT.TITLE-BLOB
    _FSB-O @ _FSO-HEAD SOPCHECKPOINT.TITLE-U @
    ROT DUP FSRC.TITLE-A SWAP FSRC.TITLE-U _FSRC-BLOB-COPY ;

\ SOURCE's record from the owner's record buffer, its description copied
\ from the store, and its head.
: _FSRC-SOURCE-LOAD  ( source owner -- status )
    _FSB-O !
    DUP FSRC.DESCRIPTION-A OVER FSRC.DESCRIPTION-U _FSRC-FREE-SPAN
    _FSB-O @ _FSO-RECORD OVER FSRC.RECORD STREAMS-OPCONN-SIZE MOVE
    DUP FSRC.RECORD SOPCONN.DESCRIPTION-BLOB
    OVER FSRC.RECORD SOPCONN.DESCRIPTION-U @
    2 PICK FSRC.DESCRIPTION-A 3 PICK FSRC.DESCRIPTION-U _FSRC-BLOB-COPY
    ?DUP IF NIP EXIT THEN
    _FSB-O @ _FSRC-HEAD-LOAD ;

\ Room in the source table for one more.
: _FSRC-TABLE-ROOM  ( owner -- status )
    DUP FSO.COUNT @ OVER FSO.CAPACITY @ < IF DROP FEEDSRC-S-OK EXIT THEN
    DUP FSO.CAPACITY @ 2* 4 MAX
    DUP FEEDSRC-SOURCE-SIZE * _FSRC-ALLOCATE
    DUP 0= IF 2DROP DROP FEEDSRC-S-NOMEM EXIT THEN
    ( owner cap' a )
    2 PICK FSO.SOURCES @ ?DUP IF
        OVER 4 PICK FSO.COUNT @ FEEDSRC-SOURCE-SIZE * MOVE
        2 PICK FSO.SOURCES @ 3 PICK FSO.CAPACITY @ FEEDSRC-SOURCE-SIZE *
            0 FILL
        2 PICK FSO.SOURCES @ FREE
    THEN
    ( owner cap' a )
    OVER FEEDSRC-SOURCE-SIZE * OVER + 3 PICK FSO.COUNT @
        FEEDSRC-SOURCE-SIZE * 2 PICK + TUCK - 0 FILL
    2 PICK FSO.SOURCES !
    SWAP FSO.CAPACITY !
    FEEDSRC-S-OK ;

\ The table's slot INDEX, in use or not.
: _FSRC-SLOT  ( index owner -- source )
    FSO.SOURCES @ SWAP FEEDSRC-SOURCE-SIZE * + ;

\ A new source at the table's end, loaded from the owner's record buffer.
: _FSRC-APPEND  ( owner -- index status )
    DUP _FSRC-TABLE-ROOM ?DUP IF NIP -1 SWAP EXIT THEN
    DUP FSO.COUNT @ OVER _FSRC-SLOT
    DUP FEEDSRC-SOURCE-SIZE 0 FILL
    OVER _FSRC-SOURCE-LOAD
    ?DUP IF
        OVER FSO.COUNT @ ROT _FSRC-SLOT _FSRC-SOURCE-FREE -1 SWAP EXIT
    THEN
    DUP FSO.COUNT @ SWAP 1 SWAP FSO.COUNT +! FEEDSRC-S-OK ;

\ ---------------------------------------------------------------------
\ Events: the items of all sources' last content refreshes
\ ---------------------------------------------------------------------
\ An event cell packs its source's index and its item's index; the cells
\ sort newest first by when their subscriptions first listed the items.

32 CONSTANT _FSRC-EVENT-SHIFT

VARIABLE _FSV-O

: _FSRC-EVENT-ITEM  ( cell -- item|0 )
    DUP _FSRC-EVENT-SHIFT RSHIFT _FSV-O @ FEEDSRC-SOURCE
    DUP 0= IF NIP EXIT THEN
    FSRC.FEED @ DUP 0= IF NIP EXIT THEN
    SWAP 0xFFFFFFFF AND SWAP FEEDC-ITEM ;

\ Whether event A may come before event B: it was first listed no
\ earlier.
: _FSRC-EVENT-NEWER?  ( cell-a cell-b -- flag )
    _FSRC-EVENT-ITEM FEEDC-ITEM.FIRST-MS @
    SWAP _FSRC-EVENT-ITEM FEEDC-ITEM.FIRST-MS @ <= ;

: _FSRC-EVENTS-FREE  ( owner -- )
    DUP FSO.EVENTS @ ?DUP IF FREE THEN
    0 OVER FSO.EVENTS ! 0 SWAP FSO.EVENT-COUNT ! ;

\ Gather and order the events again, after a refresh or a removal.
: _FSRC-EVENTS-BUILD  ( owner -- status )
    DUP _FSV-O ! _FSRC-EVENTS-FREE
    0
    _FSV-O @ FSO.COUNT @ 0 ?DO
        I _FSV-O @ FEEDSRC-SOURCE FSRC.FEED @ ?DUP IF
            FEEDC-ITEM-COUNT@ +
        THEN
    LOOP
    DUP 0= IF DROP FEEDSRC-S-OK EXIT THEN
    DUP CELLS 2* _FSRC-ALLOCATE
    DUP 0= IF 2DROP FEEDSRC-S-NOMEM EXIT THEN
    _FSV-O @ FSO.EVENTS ! DROP
    0
    _FSV-O @ FSO.COUNT @ 0 ?DO
        I _FSV-O @ FEEDSRC-SOURCE FSRC.FEED @ ?DUP IF
            DUP FEEDC-ITEM-COUNT@ 0 ?DO
                I OVER FEEDC-ITEM FEEDC-ITEM.MARK @
                    FEEDC-MARK-DUPLICATE <> IF
                    J _FSRC-EVENT-SHIFT LSHIFT I OR
                    2 PICK CELLS _FSV-O @ FSO.EVENTS @ + !
                    SWAP 1+ SWAP
                THEN
            LOOP
            DROP
        THEN
    LOOP
    DUP _FSV-O @ FSO.EVENT-COUNT !
    _FSV-O @ FSO.EVENTS @ DUP 2 PICK CELLS + ROT
        ['] _FSRC-EVENT-NEWER? MSORT
    FEEDSRC-S-OK ;

: FEEDSRC-EVENT-COUNT@  ( owner -- count ) FSO.EVENT-COUNT @ ;

\ Event K, newest first: its source's index and its item, or -1 0.
: FEEDSRC-EVENT  ( k owner -- source-index|-1 item|0 )
    2DUP FSO.EVENT-COUNT @ U< 0= IF 2DROP -1 0 EXIT THEN
    DUP _FSV-O ! FSO.EVENTS @ SWAP CELLS + @
    DUP _FSRC-EVENT-SHIFT RSHIFT SWAP _FSRC-EVENT-ITEM ;

\ ---------------------------------------------------------------------
\ Opening and closing the store
\ ---------------------------------------------------------------------

: _FSRC-STORE-FAIL  ( spool-status owner -- status )
    TUCK FSO.STORE-STATUS !
    FEEDSRC-STATE-BLOCKED SWAP FSO.STATE !
    FEEDSRC-S-STORE ;

VARIABLE _FSP-FA
VARIABLE _FSP-FU
VARIABLE _FSP-VFS

\ Compose NAME under the folder into path slot INDEX.
: _FSRC-PATH!  ( name-a name-u index owner -- flag )
    _FSO-PATH >R
    _FSP-FA @ _FSP-FU @ R@ 8 + PERSIST-PATH-MAX PFOLDER-PATH
    IF DROP R> DROP 0 EXIT THEN
    R> ! -1 ;

: _FSRC-PATH$  ( index owner -- a u ) _FSO-PATH DUP 8 + SWAP @ ;

\ Give the work an audit span of BYTES, growing the owner's.
: _FSRC-AUDIT  ( bytes owner -- status )
    >R
    DUP R@ FSO.AUDIT-U @ > IF
        R@ FSO.AUDIT-A R@ FSO.AUDIT-U _FSRC-FREE-SPAN
        DUP _FSRC-ALLOCATE DUP 0= IF
            2DROP R> DROP FEEDSRC-S-NOMEM EXIT
        THEN
        R@ FSO.AUDIT-A ! R@ FSO.AUDIT-U !
    ELSE
        DROP
    THEN
    R@ FSO.AUDIT-A @ R@ FSO.AUDIT-U @
    R@ _FSO-PSTORE-WORK R@ _FSO-SPOOL R@ _FSO-WORK
    STREAMS-SPOOL-WORK-INIT
    DUP IF R> _FSRC-STORE-FAIL EXIT THEN
    R> DROP ;

\ Open the spool; on a refusal for the audit's room, give it the span the
\ store asks for and open again.
: _FSRC-SPOOL-OPEN  ( owner -- status )
    >R
    R@ _FSO-SPOOL R@ _FSO-WORK STREAMS-SPOOL-OPEN
    DUP STREAMS-SPOOL-S-CAPACITY = IF
        DROP R@ _FSO-WORK STREAMS-SPOOL-AUDIT-NEED@
        DUP IF NIP R> _FSRC-STORE-FAIL EXIT THEN DROP
        R@ _FSRC-AUDIT ?DUP IF R> DROP EXIT THEN
        R@ _FSO-SPOOL R@ _FSO-WORK STREAMS-SPOOL-OPEN
    THEN
    DUP STREAMS-SPOOL-S-ABSENT = IF
        DROP
        R@ FSO.READ-ONLY @ IF
            STREAMS-SPOOL-S-READ-ONLY R> _FSRC-STORE-FAIL EXIT
        THEN
        R@ _FSO-IDENTITY 0 0 0 R@ _FSO-SPOOL R@ _FSO-WORK
            STREAMS-SPOOL-PROVISION
    THEN
    DUP IF R> _FSRC-STORE-FAIL EXIT THEN
    DROP R> DROP FEEDSRC-S-OK ;

\ The sources: every ingress feed connector, in identity order.
: _FSRC-LOAD-SOURCES  ( owner -- status )
    >R
    R@ _FSO-AFTER RID-CLEAR
    BEGIN
        R@ _FSO-AFTER DUP RID-PRESENT? 0= IF DROP 0 THEN
        R@ _FSO-RECORD R@ _FSO-SPOOL R@ _FSO-WORK
        STREAMS-SPOOL-CONNECTOR-NEXT
        DUP STREAMS-SPOOL-S-NOT-FOUND = IF
            DROP R> DROP FEEDSRC-S-OK EXIT
        THEN
        ?DUP IF R> _FSRC-STORE-FAIL EXIT THEN
        R@ _FSO-RECORD SOPCONN.CONNECTOR-ID R@ _FSO-AFTER RID-COPY
        R@ _FSO-RECORD SOPCONN.DIRECTION @
            STREAMS-OPCONN-DIRECTION-INGRESS =
        R@ _FSO-RECORD SOPCONN.PROTOCOL @
            STREAMS-PROTOCOL-SYNDICATION = AND IF
            R@ _FSRC-APPEND NIP ?DUP IF R> DROP EXIT THEN
        THEN
    AGAIN ;

\ Open the store under FOLDER of VFS, a folder only to read when
\ READ-ONLY?, provisioning it when it is absent, and list the sources.
: FEEDSRC-OPEN  ( folder-a folder-u vfs read-only? owner -- status )
    DUP FEEDSRC-VALID? 0= IF 2DROP 2DROP DROP FEEDSRC-S-INVALID EXIT THEN
    DUP FSO.STATE @ FEEDSRC-STATE-OPEN = IF
        2DROP 2DROP DROP FEEDSRC-S-STATE EXIT
    THEN
    >R R@ FSO.READ-ONLY !
    ROT ROT _FSP-FU ! _FSP-FA !
    R@ _FSO-RT 0= IF
        _FSRC-RUNTIME-SIZE _FSRC-ALLOCATE DUP 0= IF
            2DROP R> DROP FEEDSRC-S-NOMEM EXIT
        THEN
        R@ FSO.RUNTIME !
    THEN
    R@ _FSO-RT _FSRC-RUNTIME-SIZE 0 FILL
    S" streams-ops-p" 0 R@ _FSRC-PATH!
    S" streams-ops-s" 1 R@ _FSRC-PATH! AND
    S" streams-ops-ra" 2 R@ _FSRC-PATH! AND
    S" streams-ops-rb" 3 R@ _FSRC-PATH! AND 0= IF
        DROP STREAMS-SPOOL-S-INVALID R> _FSRC-STORE-FAIL EXIT
    THEN
    S" akashic.streams.sources" R@ _FSO-IDENTITY SHA3-256-HASH
    _FSP-VFS !
    0 R@ _FSRC-PATH$ 1 R@ _FSRC-PATH$ 2 R@ _FSRC-PATH$ 3 R@ _FSRC-PATH$
    R@ _FSO-IDENTITY
    STREAMS-OPATT-SIZE PBLOB-CHUNK-SIZE MAX
    _FSP-VFS @ 0 0 R@ _FSO-RT _FSR-GUARD + 0 0 R@ _FSO-STORE PSTORE-INIT
    DUP IF R> _FSRC-STORE-FAIL EXIT THEN DROP
    R@ FSO.READ-ONLY @ IF
        -1 R@ _FSO-STORE PSTORE-READ-ONLY!
        DUP IF R> _FSRC-STORE-FAIL EXIT THEN DROP
    THEN
    R@ _FSO-RT _FSR-RECORD-BUFFER + STREAMS-SPOOL-RECORD-BUFFER-MIN
        R@ _FSO-PSTORE-WORK PSTORE-WORK-INIT
    DUP IF R> _FSRC-STORE-FAIL EXIT THEN DROP
    R@ _FSO-STORE R@ _FSO-PSTORE-WORK PSTORE-PROVISION
    DUP DUP 0<> SWAP PERSIST-S-READ-ONLY <> AND IF
        R> _FSRC-STORE-FAIL EXIT
    THEN DROP
    R@ _FSO-STORE R@ _FSO-SPOOL STREAMS-SPOOL-INIT
    DUP IF R> _FSRC-STORE-FAIL EXIT THEN DROP
    0 R@ _FSRC-AUDIT ?DUP IF R> DROP EXIT THEN
    R@ _FSRC-SPOOL-OPEN ?DUP IF R> DROP EXIT THEN
    FEEDSRC-STATE-OPEN R@ FSO.STATE !
    STREAMS-SPOOL-S-OK R@ FSO.STORE-STATUS !
    R@ _FSRC-LOAD-SOURCES ?DUP IF R> DROP EXIT THEN
    R> DROP FEEDSRC-S-OK ;

\ Give back everything the owner holds.  A fetch under way is cancelled
\ first; BUSY until its cleanup has run, so the caller asks again.
: FEEDSRC-CLOSE  ( owner -- status )
    DUP FEEDSRC-VALID? 0= IF DROP FEEDSRC-S-INVALID EXIT THEN
    >R
    R@ FSO.ACTIVE @ 0>= IF
        R@ FSO.OP XIOO.STATE @ XIO-STATE-ACTIVE = IF
            R@ FSO.SERVICE @ R@ FSO.OP XIO-CANCEL DROP
            R> DROP FEEDSRC-S-BUSY EXIT
        THEN
        R@ FSO.OP XIO-CLEANUP-PENDING? IF R> DROP FEEDSRC-S-BUSY EXIT THEN
        R@ FSO.SERVICE @ R@ FSO.OP XIO-RESET DROP
        -1 R@ FSO.ACTIVE !
    THEN
    R@ _FSRC-EVENTS-FREE
    R@ DUP FSO.COUNT @ 0 ?DO
        I OVER FEEDSRC-SOURCE _FSRC-SOURCE-FREE
    LOOP DROP
    R@ FSO.SOURCES @ ?DUP IF FREE THEN
    0 R@ FSO.SOURCES ! 0 R@ FSO.COUNT ! 0 R@ FSO.CAPACITY !
    R@ FSO.AUDIT-A R@ FSO.AUDIT-U _FSRC-FREE-SPAN
    R@ _FSO-RT ?DUP IF DUP _FSRC-RUNTIME-SIZE 0 FILL FREE THEN
    0 R@ FSO.RUNTIME !
    FEEDSRC-STATE-CLOSED R@ FSO.STATE !
    R> DROP FEEDSRC-S-OK ;

\ The port binding a source's fetches lease, as the HTTP resource
\ contract describes it, and the external I/O service they run on.
: FEEDSRC-BINDING!  ( context bind-xt release-xt owner -- status )
    DUP FEEDSRC-VALID? 0= IF 2DROP 2DROP FEEDSRC-S-INVALID EXIT THEN
    >R R@ FSO.RELEASE-XT ! R@ FSO.BIND-XT ! R@ FSO.BIND-CONTEXT !
    R> DROP FEEDSRC-S-OK ;

: FEEDSRC-SERVICE!  ( service owner-id owner-generation owner -- status )
    DUP FEEDSRC-VALID? 0= IF 2DROP 2DROP FEEDSRC-S-INVALID EXIT THEN
    >R R@ FSO.OWNER-GEN ! R@ FSO.OWNER-ID ! R@ FSO.SERVICE !
    R> DROP FEEDSRC-S-OK ;

\ ---------------------------------------------------------------------
\ Adding, changing and removing sources
\ ---------------------------------------------------------------------

VARIABLE _FSC-O
VARIABLE _FSC-LA
VARIABLE _FSC-LU
VARIABLE _FSC-UA
VARIABLE _FSC-UU
VARIABLE _FSC-DA
VARIABLE _FSC-DU

: _FSRC-CHANGE?  ( owner -- status )
    DUP FEEDSRC-VALID? 0= IF DROP FEEDSRC-S-INVALID EXIT THEN
    DUP FSO.STATE @ FEEDSRC-STATE-OPEN <> IF DROP FEEDSRC-S-STATE EXIT THEN
    FSO.READ-ONLY @ IF FEEDSRC-S-READ-ONLY EXIT THEN
    FEEDSRC-S-OK ;

\ The label and URL a source may take: a URL the HTTP resource admits.
: _FSRC-DESCRIBE  ( label-a label-u url-a url-u owner -- status )
    _FSC-O ! _FSC-UU ! _FSC-UA ! _FSC-LU ! _FSC-LA !
    _FSC-LU @ 0< _FSC-UU @ 0< OR IF FEEDSRC-S-INVALID EXIT THEN
    _FSC-O @ _FSO-SPEC HRES-SPEC-INIT
    _FSC-UA @ _FSC-UU @ _FSC-O @ _FSO-SPEC HRES-SPEC-TARGET! IF
        FEEDSRC-S-INVALID EXIT
    THEN
    _FSC-LU @ _FSC-UU @ STREAMS-OPCONN-DESCRIPTION-SIZE
    DUP _FSC-DU ! _FSRC-ALLOCATE DUP _FSC-DA !
    0= IF FEEDSRC-S-NOMEM EXIT THEN
    _FSC-LA @ _FSC-LU @ _FSC-UA @ _FSC-UU @ _FSC-DA @
        STREAMS-OPCONN-DESCRIPTION!
    FEEDSRC-S-OK ;

: _FSRC-DESCRIPTION-FREE  ( -- ) _FSC-DA _FSC-DU _FSRC-FREE-SPAN ;

\ Seal the owner's record buffer, with its endpoint seal the URL's, and
\ install it with the description.
: _FSRC-PUT  ( owner -- status )
    >R
    _FSC-UA @ _FSC-UU @ R@ _FSO-RECORD SOPCONN.ENDPOINT-SEAL SHA3-256-HASH
    R@ _FSO-RECORD STREAMS-OPCONN-SEAL IF
        R> DROP FEEDSRC-S-INVALID EXIT
    THEN
    R@ _FSO-RECORD _FSC-DA @ _FSC-DU @ R@ _FSO-SPOOL R@ _FSO-WORK
        STREAMS-SPOOL-CONNECTOR-PUT
    ?DUP IF R@ FSO.STORE-STATUS ! R> DROP FEEDSRC-S-STORE EXIT THEN
    \ The record as the store keeps it, with its description's blob.
    R@ _FSO-RECORD SOPCONN.CONNECTOR-ID R@ _FSO-AFTER RID-COPY
    R@ _FSO-AFTER R@ _FSO-RECORD R@ _FSO-SPOOL R@ _FSO-WORK
        STREAMS-SPOOL-CONNECTOR@
    ?DUP IF R@ FSO.STORE-STATUS ! R> DROP FEEDSRC-S-STORE EXIT THEN
    R> DROP FEEDSRC-S-OK ;

CREATE _FSC-ID RID-SIZE ALLOT
VARIABLE _FSC-IDP

\ Add a source with connector ID, a present id no source has: LABEL at
\ URL, refreshing whenever the owner opens when REFRESH-ON-OPEN?.  NOW is
\ the change's clock reading.
: FEEDSRC-ADD-AS
  ( label-a label-u url-a url-u refresh-on-open? now-ms id owner -- index status )
    DUP _FSRC-CHANGE? ?DUP IF
        >R 2DROP 2DROP 2DROP 2DROP -1 R> EXIT
    THEN
    >R _FSC-IDP !
    R@ _FSO-RECORD STREAMS-OPCONN-INIT DROP
    R@ _FSO-RECORD SOPCONN.CONFIGURED-MS !
    IF STREAMS-OPCONN-F-REFRESH-ON-OPEN R@ _FSO-RECORD SOPCONN.FLAGS ! THEN
    R@ _FSRC-DESCRIBE ?DUP IF -1 SWAP R> DROP EXIT THEN
    _FSC-IDP @ RID-PRESENT? 0=
    _FSC-IDP @ R@ FEEDSRC-FIND 0< 0= OR IF
        _FSRC-DESCRIPTION-FREE -1 FEEDSRC-S-INVALID R> DROP EXIT
    THEN
    _FSC-IDP @ R@ _FSO-RECORD SOPCONN.CONNECTOR-ID RID-COPY
    R@ _FSO-RECORD SOPCONN.CONNECTOR-ID
        R@ _FSO-RECORD SOPCONN.ENDPOINT-ID RID-COPY
    1 R@ _FSO-RECORD SOPCONN.REVISION !
    STREAMS-OPCONN-DIRECTION-INGRESS R@ _FSO-RECORD SOPCONN.DIRECTION !
    STREAMS-PROTOCOL-SYNDICATION R@ _FSO-RECORD SOPCONN.PROTOCOL !
    1 R@ _FSO-RECORD SOPCONN.PROFILE !
    _FSRC-CONNECT-MS R@ _FSO-RECORD SOPCONN.CONNECT-TIMEOUT-MS !
    _FSRC-OPERATION-MS R@ _FSO-RECORD SOPCONN.OPERATION-TIMEOUT-MS !
    _FSRC-IDLE-MS R@ _FSO-RECORD SOPCONN.IDLE-TIMEOUT-MS !
    STREAMS-OPCONN-LIFECYCLE-ACTIVE R@ _FSO-RECORD SOPCONN.LIFECYCLE !
    1 R@ _FSO-RECORD SOPCONN.ENABLED !
    R@ _FSRC-PUT
    _FSRC-DESCRIPTION-FREE
    ?DUP IF -1 SWAP R> DROP EXIT THEN
    R@ _FSRC-APPEND
    R> DROP ;

\ Add a source with a new random connector id.
: FEEDSRC-ADD
  ( label-a label-u url-a url-u refresh-on-open? now-ms owner -- index status )
    _FSC-ID RID-SIZE RNG-BYTES
    _FSC-ID RID-PRESENT? 0= IF 1 _FSC-ID C! THEN
    >R _FSC-ID R> FEEDSRC-ADD-AS ;

\ The owner's record buffer as source INDEX's next revision.
: _FSRC-NEXT-REVISION  ( now-ms index owner -- source|0 )
    TUCK FEEDSRC-SOURCE DUP 0= IF NIP NIP EXIT THEN
    DUP FSRC.RECORD 2 PICK _FSO-RECORD STREAMS-OPCONN-SIZE MOVE
    \ The store fills the description's fields; the record leaves them.
    OVER _FSO-RECORD SOPCONN.DESCRIPTION-DIGEST RID-SIZE 0 FILL
    0 2 PICK _FSO-RECORD SOPCONN.DESCRIPTION-U !
    OVER _FSO-RECORD SOPCONN.DESCRIPTION-BLOB PBLOB-SIZE 0 FILL
    1 2 PICK _FSO-RECORD SOPCONN.REVISION +!
    ROT 2 PICK _FSO-RECORD SOPCONN.CONFIGURED-MS !
    NIP ;

\ Change source INDEX's label, URL and refresh-on-open setting: its next
\ revision, which a fetch under way would not match.
: FEEDSRC-EDIT
  ( label-a label-u url-a url-u refresh-on-open? now-ms index owner -- status )
    DUP _FSRC-CHANGE? ?DUP IF >R 2DROP 2DROP 2DROP 2DROP R> EXIT THEN
    2DUP FSO.ACTIVE @ = IF 2DROP 2DROP 2DROP 2DROP FEEDSRC-S-STATE EXIT THEN
    DUP _FSC-O !
    _FSRC-NEXT-REVISION DUP 0= IF
        DROP 2DROP 2DROP DROP FEEDSRC-S-NOT-FOUND EXIT
    THEN
    SWAP IF STREAMS-OPCONN-F-REFRESH-ON-OPEN ELSE 0 THEN
        _FSC-O @ _FSO-RECORD SOPCONN.FLAGS !
    >R
    _FSC-O @ _FSRC-DESCRIBE ?DUP IF R> DROP EXIT THEN
    _FSC-O @ _FSRC-PUT _FSRC-DESCRIPTION-FREE
    ?DUP IF R> DROP EXIT THEN
    R> _FSC-O @ _FSRC-SOURCE-LOAD ;

\ Enable or disable source INDEX: its next revision.  A disabled source is
\ configured, not active, and its queued refresh is dropped.
: FEEDSRC-ENABLE!  ( enabled? now-ms index owner -- status )
    DUP _FSRC-CHANGE? ?DUP IF >R 2DROP 2DROP R> EXIT THEN
    2DUP FSO.ACTIVE @ = IF 2DROP 2DROP FEEDSRC-S-STATE EXIT THEN
    DUP _FSC-O !
    _FSRC-NEXT-REVISION DUP 0= IF 2DROP FEEDSRC-S-NOT-FOUND EXIT THEN
    SWAP IF
        STREAMS-OPCONN-LIFECYCLE-ACTIVE 1
    ELSE
        STREAMS-OPCONN-LIFECYCLE-CONFIGURED 0
        _FSRC-F-PENDING INVERT 3 PICK FSRC.FLAGS @ AND 3 PICK FSRC.FLAGS !
    THEN
    _FSC-O @ _FSO-RECORD SOPCONN.ENABLED !
    _FSC-O @ _FSO-RECORD SOPCONN.LIFECYCLE !
    \ The description stays the source's own.
    DUP FSRC.DESCRIPTION-A @ _FSC-DA ! DUP FSRC.DESCRIPTION-U @ _FSC-DU !
    DUP FSRC-URL$ _FSC-UU ! _FSC-UA !
    >R _FSC-O @ _FSRC-PUT
    0 _FSC-DA ! 0 _FSC-DU !
    ?DUP IF R> DROP EXIT THEN
    R> _FSC-O @ _FSRC-SOURCE-LOAD ;

\ Remove source INDEX, its subscription and its items.
: FEEDSRC-REMOVE  ( index owner -- status )
    DUP _FSRC-CHANGE? ?DUP IF NIP NIP EXIT THEN
    2DUP FSO.ACTIVE @ = IF 2DROP FEEDSRC-S-STATE EXIT THEN
    2DUP FEEDSRC-SOURCE DUP 0= IF DROP 2DROP FEEDSRC-S-NOT-FOUND EXIT THEN
    DUP FSRC-ID OVER FSRC-REVISION
    3 PICK _FSO-SPOOL 4 PICK _FSO-WORK STREAMS-SPOOL-CONNECTOR-REMOVE
    ?DUP IF NIP OVER FSO.STORE-STATUS ! 2DROP FEEDSRC-S-STORE EXIT THEN
    _FSRC-SOURCE-FREE
    >R
    R@ FSO.SOURCES @ OVER 1+ FEEDSRC-SOURCE-SIZE * +
    R@ FSO.SOURCES @ 2 PICK FEEDSRC-SOURCE-SIZE * +
    R@ FSO.COUNT @ 3 PICK - 1- FEEDSRC-SOURCE-SIZE *
    MOVE
    -1 R@ FSO.COUNT +!
    R@ FSO.COUNT @ R@ _FSRC-SLOT FEEDSRC-SOURCE-SIZE 0 FILL
    R@ FSO.ACTIVE @ < IF -1 R@ FSO.ACTIVE +! THEN
    R@ _FSRC-EVENTS-BUILD DROP
    R> DROP FEEDSRC-S-OK ;

\ ---------------------------------------------------------------------
\ Refreshing: one fetch at a time on the caller's external I/O service
\ ---------------------------------------------------------------------

\ The fetch could not start: DETAIL is the external I/O service's status.
9 CONSTANT FEEDSRC-O-START

: _FSRC-READY?  ( owner -- status )
    DUP FEEDSRC-VALID? 0= IF DROP FEEDSRC-S-INVALID EXIT THEN
    DUP FSO.STATE @ FEEDSRC-STATE-OPEN <> IF DROP FEEDSRC-S-STATE EXIT THEN
    DUP FSO.READ-ONLY @ IF DROP FEEDSRC-S-READ-ONLY EXIT THEN
    DUP FSO.SERVICE @ 0= SWAP FSO.BIND-XT @ 0= OR IF
        FEEDSRC-S-OFFLINE EXIT
    THEN
    FEEDSRC-S-OK ;

\ Queue a refresh of source INDEX.
: FEEDSRC-REFRESH  ( index owner -- status )
    DUP _FSRC-READY? ?DUP IF NIP NIP EXIT THEN
    FEEDSRC-SOURCE DUP 0= IF DROP FEEDSRC-S-NOT-FOUND EXIT THEN
    DUP FSRC-ENABLED? 0= IF DROP FEEDSRC-S-DISABLED EXIT THEN
    FSRC.FLAGS DUP @ _FSRC-F-PENDING OR SWAP !
    FEEDSRC-S-OK ;

\ Queue a refresh of every enabled source that refreshes when its owner
\ opens; the count queued.
: FEEDSRC-REFRESH-ON-OPEN  ( owner -- count )
    DUP _FSRC-READY? IF DROP 0 EXIT THEN
    0 SWAP
    DUP FSO.COUNT @ 0 ?DO
        I OVER FEEDSRC-SOURCE
        DUP FSRC-ENABLED? OVER FSRC-REFRESH-ON-OPEN? AND IF
            FSRC.FLAGS DUP @ _FSRC-F-PENDING OR SWAP !
            SWAP 1+ SWAP
        ELSE
            DROP
        THEN
    LOOP
    DROP ;

VARIABLE _FST-O
VARIABLE _FST-S
VARIABLE _FST-F

\ The first queued source, or -1.
: _FSRC-NEXT-PENDING  ( owner -- index|-1 )
    0
    BEGIN DUP 2 PICK FSO.COUNT @ < WHILE
        DUP 2 PICK FEEDSRC-SOURCE FSRC-PENDING? IF NIP EXIT THEN
        1+
    REPEAT
    2DROP -1 ;

\ The source's feed connector, of its current revision, URL and binding:
\ the one it has, or a new one when it has none or the source changed.
: _FSRC-FEED-READY  ( -- status )
    _FST-S @ FSRC.FEED @ ?DUP IF
        FEEDC-CONNECTOR@ SCON.REVISION @ _FST-S @ FSRC-REVISION = IF
            FEEDSRC-S-OK EXIT
        THEN
        _FST-S @ _FSRC-FEED-FREE
    THEN
    FEED-CONNECTOR-SIZE _FSRC-ALLOCATE DUP 0= IF
        DROP FEEDSRC-S-NOMEM EXIT
    THEN
    _FST-F !
    _FST-S @ FSRC-ID _FST-S @ FSRC.RECORD SOPCONN.ENDPOINT-ID
    _FST-S @ FSRC-REVISION _FST-F @ FEEDC-INIT IF
        _FST-F @ FREE FEEDSRC-S-INVALID EXIT
    THEN
    _FST-F @ _FST-S @ FSRC.FEED !
    _FST-S @ FSRC-URL$
    _FST-S @ FSRC.RECORD SOPCONN.RESPONSE-BYTE-LIMIT @
    _FST-F @ FEEDC-TARGET! IF
        _FST-S @ _FSRC-FEED-FREE FEEDSRC-S-INVALID EXIT
    THEN
    _FST-O @ FSO.BIND-CONTEXT @ _FST-O @ FSO.BIND-XT @
    _FST-O @ FSO.RELEASE-XT @ _FST-F @ FEEDC-BINDING! IF
        _FST-S @ _FSRC-FEED-FREE FEEDSRC-S-INVALID EXIT
    THEN
    FEEDSRC-S-OK ;

: _FSRC-LAST!  ( outcome detail -- )
    _FST-S @ FSRC.LAST-DETAIL ! _FST-S @ FSRC.LAST-OUTCOME ! ;

\ Start the first queued source's fetch, when the service is free.
: _FSRC-START  ( now-ms owner -- changed? )
    DUP _FST-O !
    DUP FSO.SERVICE @ XIO-ACTIVE?
    OVER FSO.SERVICE @ XIOS.RETAINED @ 0<> OR IF 2DROP 0 EXIT THEN
    DUP FSO.OP XIOO.STATE @ XIO-STATE-RESET <> IF 2DROP 0 EXIT THEN
    _FSRC-NEXT-PENDING DUP 0< IF 2DROP 0 EXIT THEN
    DUP _FST-O @ FEEDSRC-SOURCE _FST-S !
    _FSRC-F-PENDING INVERT _FST-S @ FSRC.FLAGS @ AND _FST-S @ FSRC.FLAGS !
    _FSRC-FEED-READY ?DUP IF
        NIP NIP FEEDC-O-MEMORY SWAP _FSRC-LAST! -1 EXIT
    THEN
    SWAP _FST-O @ _FSO-SPOOL _FST-O @ _FSO-WORK _FST-S @ FSRC.FEED @
        FEEDC-PREPARE
    ?DUP IF NIP FEEDC-O-STORE SWAP _FSRC-LAST! -1 EXIT THEN
    _FST-O @ FSO.OP XIO-OP-INIT
    1 _FST-O @ FSO.REQUEST-GEN +!
    _FST-O @ FSO.SERVICE @ _FST-O @ FSO.OWNER-ID @
    _FST-O @ FSO.OWNER-GEN @ _FST-O @ FSO.REQUEST-GEN @
    MS@ _FST-S @ FSRC.RECORD SOPCONN.OPERATION-TIMEOUT-MS @ +
    _FST-S @ FSRC.FEED @
    ['] FEEDC-XIO-START ['] FEEDC-XIO-POLL
    ['] FEEDC-XIO-CANCEL ['] FEEDC-XIO-WIPE
    _FST-O @ FSO.OP XIO-OP-CONFIGURE
    ?DUP 0= IF _FST-O @ FSO.SERVICE @ _FST-O @ FSO.OP XIO-SUBMIT THEN
    ?DUP IF
        _FST-O @ FSO.OP XIO-OP-INIT
        NIP FEEDSRC-O-START SWAP _FSRC-LAST! -1 EXIT
    THEN
    _FST-O @ FSO.ACTIVE !
    0 0 _FSRC-LAST! -1 ;

\ The fetch under way, once it has ended: commit its result before the
\ service's owner gives it up, take or reset the operation, and read the
\ subscription's head again.
: _FSRC-FINISH  ( owner -- changed? )
    DUP _FST-O !
    FSO.OP XIOO.STATE @
    DUP XIO-STATE-ACTIVE = IF DROP 0 EXIT THEN
    _FST-O @ FSO.OP XIO-CLEANUP-PENDING? IF DROP 0 EXIT THEN
    _FST-O @ FSO.ACTIVE @ _FST-O @ FEEDSRC-SOURCE _FST-S !
    _FST-S @ FSRC.FEED @ FEEDC-COMMIT DROP
    _FST-S @ FSRC.FEED @ FEEDC-OUTCOME@ _FSRC-LAST!
    XIO-STATE-SUCCEEDED = IF
        _FST-O @ FSO.SERVICE @ _FST-O @ FSO.OWNER-ID @
        _FST-O @ FSO.OWNER-GEN @ _FST-O @ FSO.REQUEST-GEN @
        _FST-O @ FSO.OP XIO-TAKE 2DROP
    THEN
    _FST-O @ FSO.OP XIOO.STATE @ XIO-STATE-RESET <> IF
        _FST-O @ FSO.SERVICE @ _FST-O @ FSO.OP XIO-RESET DROP
    THEN
    -1 _FST-O @ FSO.ACTIVE !
    _FST-S @ _FST-O @ _FSRC-HEAD-LOAD DROP
    _FST-O @ _FSRC-EVENTS-BUILD DROP
    -1 ;

\ Whether no fetch is under way and none is queued.
: FEEDSRC-IDLE?  ( owner -- flag )
    DUP FSO.ACTIVE @ 0>= IF DROP 0 EXIT THEN
    _FSRC-NEXT-PENDING 0< ;

\ Stop refreshing: forget the queue and cancel the fetch under way.  True
\ once no fetch holds the external I/O service; until its cleanup has run
\ the caller asks again.
: FEEDSRC-CANCEL  ( owner -- idle? )
    DUP FEEDSRC-VALID? 0= IF DROP -1 EXIT THEN
    DUP FSO.COUNT @ 0 ?DO
        I OVER FEEDSRC-SOURCE FSRC.FLAGS
        DUP @ _FSRC-F-PENDING INVERT AND SWAP !
    LOOP
    DUP FSO.ACTIVE @ 0< IF DROP -1 EXIT THEN
    DUP FSO.OP XIOO.STATE @ XIO-STATE-ACTIVE = IF
        DUP FSO.SERVICE @ OVER FSO.OP XIO-CANCEL DROP
    THEN
    DUP _FSRC-FINISH DROP
    FSO.ACTIVE @ 0< ;

\ Advance the refreshes: finish a fetch that has ended, or start the next
\ queued one.  NOW is the clock reading a starting refresh takes.
: FEEDSRC-TICK  ( now-ms owner -- changed? )
    DUP FEEDSRC-VALID? 0= IF 2DROP 0 EXIT THEN
    DUP FSO.STATE @ FEEDSRC-STATE-OPEN <> IF 2DROP 0 EXIT THEN
    DUP FSO.SERVICE @ 0= IF 2DROP 0 EXIT THEN
    DUP FSO.ACTIVE @ 0>= IF NIP _FSRC-FINISH EXIT THEN
    _FSRC-START ;
