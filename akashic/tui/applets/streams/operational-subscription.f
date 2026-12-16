\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ operational-subscription.f - Subscription checkpoints in the SR3 store
\ =====================================================================
\ An ingress connector's subscription remembers what its source listed.
\ Its head is the connector's checkpoint record: the resume cursor (for a
\ feed, the validators and the effective URI they came from), the newest
\ item's title, and a blob of the latest content refresh's items, each the
\ SHA3-256 of the item's identity, its fingerprint and when a refresh
\ first listed it, in increasing identity order.  An item a refresh no
\ longer lists becomes a departed-item row, keyed by the connector and the
\ identity, with its fingerprint and when refreshes first and last listed
\ it, so an item that comes back is recognized rather than new.
\
\ A refresh commits as one publication: its blobs, head and row changes
\ land together or not at all.  What one transaction's page budget cannot
\ take of the departures is written first, in transactions of their own;
\ until the head commits, the latest blob still lists those items and
\ shadows their rows, so a refresh that stops partway leaves the
\ subscription as it was.  Rows of items listed again are removed while
\ the budget allows and otherwise stay shadowed.
\
\ Each transaction keeps the room the volume needs to compact the store,
\ as admissions do.  When the volume needs room, departed rows are due,
\ the longest unseen first, and STREAMS-SPOOL-DEPARTED-CLEANUP removes
\ them; the rows of the latest refresh always stay.
\
\ This friend of operational-spool.f owns only the subscription meaning.
\ Every mutable byte is the caller's: the commit descriptor, its tables,
\ and the spool work.  A head's blobs are read with STREAMS-SPOOL-BLOB-READ.
\
\ Removing an ingress connector removes its subscription with it: the
\ departed rows first, in transactions the page budget sizes, then the
\ head, the configuration and its usage row together.  Until that last
\ transaction the head stands, so a removal that stops partway leaves a
\ smaller subscription that is still sound.
\
\ Public ABI:
\   STREAMS-SPOOL-SUBSCRIPTION-INIT     ( commit -- status )
\   STREAMS-SPOOL-SUBSCRIPTION-COMMIT   ( commit spool work -- status )
\   STREAMS-SPOOL-SUBSCRIPTION@  ( connector head-dest spool work -- status )
\   STREAMS-SPOOL-DEPARTED@
\     ( connector item value-dest spool work -- status )
\   STREAMS-SPOOL-DEPARTED-CLEANUP      ( spool work -- status )
\   STREAMS-SPOOL-CONNECTOR-REMOVE  ( connector revision spool work -- status )
\   STREAMS-SPOOL-LATEST-ENTRY  ( identity table count -- entry | 0 )
\   STREAMS-SPOOL-LATEST-FIND   ( identity table count -- flag )
\ =====================================================================

PROVIDED akashic-streams-opsub

REQUIRE operational-spool.f

\ ---------------------------------------------------------------------
\ Commit descriptor and table entries
\ ---------------------------------------------------------------------

0x53524F5353554231 CONSTANT _SSPS-MAGIC  \ "SROSSUB1"

  0 CONSTANT _SSPS-MAGIC-OFF
  8 CONSTANT _SSPS-REVISION-OFF
 16 CONSTANT _SSPS-NOW-OFF
 24 CONSTANT _SSPS-OUTCOME-OFF
 32 CONSTANT _SSPS-CURSOR-A-OFF
 40 CONSTANT _SSPS-CURSOR-U-OFF
 48 CONSTANT _SSPS-TITLE-A-OFF
 56 CONSTANT _SSPS-TITLE-U-OFF
 64 CONSTANT _SSPS-LATEST-A-OFF
 72 CONSTANT _SSPS-LATEST-U-OFF
 80 CONSTANT _SSPS-DEPARTED-A-OFF
 88 CONSTANT _SSPS-DEPARTED-N-OFF
 96 CONSTANT _SSPS-RETURNED-A-OFF
104 CONSTANT _SSPS-RETURNED-N-OFF
112 CONSTANT _SSPS-ORDER-OFF
120 CONSTANT _SSPS-CONNECTOR-OFF
152 CONSTANT STREAMS-SPOOL-SUBSCRIPTION-SIZE

: SPOOLSUB.MAGIC  ( commit -- a ) _SSPS-MAGIC-OFF + ;
\ The connector revision the refresh ran under.
: SPOOLSUB.REVISION  ( commit -- a ) _SSPS-REVISION-OFF + ;
: SPOOLSUB.NOW-MS  ( commit -- a ) _SSPS-NOW-OFF + ;
\ STREAMS-OPCHECKPOINT-OUTCOME-CONTENT or -NOT-MODIFIED.
: SPOOLSUB.OUTCOME  ( commit -- a ) _SSPS-OUTCOME-OFF + ;
: SPOOLSUB.CURSOR-A  ( commit -- a ) _SSPS-CURSOR-A-OFF + ;
: SPOOLSUB.CURSOR-U  ( commit -- a ) _SSPS-CURSOR-U-OFF + ;
: SPOOLSUB.TITLE-A  ( commit -- a ) _SSPS-TITLE-A-OFF + ;
: SPOOLSUB.TITLE-U  ( commit -- a ) _SSPS-TITLE-U-OFF + ;
\ The latest blob's bytes: STREAMS-OPLATEST-ENTRY-SIZE entries.
: SPOOLSUB.LATEST-A  ( commit -- a ) _SSPS-LATEST-A-OFF + ;
: SPOOLSUB.LATEST-U  ( commit -- a ) _SSPS-LATEST-U-OFF + ;
\ Items that leave the latest blob, STREAMS-SPOOL-DEPARTED-ENTRY-SIZE
\ each, and the identities of items that come back.
: SPOOLSUB.DEPARTED-A  ( commit -- a ) _SSPS-DEPARTED-A-OFF + ;
: SPOOLSUB.DEPARTED-N  ( commit -- a ) _SSPS-DEPARTED-N-OFF + ;
: SPOOLSUB.RETURNED-A  ( commit -- a ) _SSPS-RETURNED-A-OFF + ;
: SPOOLSUB.RETURNED-N  ( commit -- a ) _SSPS-RETURNED-N-OFF + ;
\ The content refresh number the commit published.
: SPOOLSUB.ORDER  ( commit -- a ) _SSPS-ORDER-OFF + ;
: SPOOLSUB.CONNECTOR-ID  ( commit -- rid ) _SSPS-CONNECTOR-OFF + ;

 0 CONSTANT STREAMS-SPOOL-DEPARTED-ITEM
32 CONSTANT STREAMS-SPOOL-DEPARTED-FINGERPRINT
64 CONSTANT STREAMS-SPOOL-DEPARTED-FIRST-MS
72 CONSTANT STREAMS-SPOOL-DEPARTED-LAST-MS
80 CONSTANT STREAMS-SPOOL-DEPARTED-ENTRY-SIZE

32 CONSTANT STREAMS-SPOOL-RETURNED-ENTRY-SIZE

: STREAMS-SPOOL-SUBSCRIPTION-INIT  ( commit -- status )
    DUP 0= IF DROP STREAMS-SPOOL-S-INVALID EXIT THEN
    DUP STREAMS-SPOOL-SUBSCRIPTION-SIZE MSPAN-NONWRAPPING? 0= IF
        DROP STREAMS-SPOOL-S-INVALID EXIT
    THEN
    DUP STREAMS-SPOOL-SUBSCRIPTION-SIZE 0 FILL
    _SSPS-MAGIC SWAP SPOOLSUB.MAGIC !
    STREAMS-SPOOL-S-OK ;

\ ---------------------------------------------------------------------
\ Table shapes
\ ---------------------------------------------------------------------

: _SSPS-NONZERO32?  ( address -- flag )
    32 0 ?DO
        DUP I + C@ IF DROP -1 UNLOOP EXIT THEN
    LOOP
    DROP 0 ;

: _SSPS-LATEST-ENTRY  ( index table -- entry )
    SWAP STREAMS-OPLATEST-ENTRY-SIZE * + ;

\ Whether a latest table names nonzero identities in strictly increasing
\ order, each first listed at a time that is not negative.
: _SSPS-LATEST-ORDERED?  ( table count -- flag )
    DUP 0= IF 2DROP -1 EXIT THEN
    0 ?DO
        I OVER _SSPS-LATEST-ENTRY
        DUP STREAMS-OPLATEST-ITEM + _SSPS-NONZERO32? 0= IF
            2DROP 0 UNLOOP EXIT
        THEN
        DUP STREAMS-OPLATEST-FIRST-MS + @ 0< IF
            2DROP 0 UNLOOP EXIT
        THEN
        I IF
            DUP STREAMS-OPLATEST-ENTRY-SIZE - 32 ROT 32 COMPARE
            0< 0= IF DROP 0 UNLOOP EXIT THEN
        ELSE
            DROP
        THEN
    LOOP
    DROP -1 ;

\ The entry of IDENTITY in a latest table of COUNT entries, or 0.
: STREAMS-SPOOL-LATEST-ENTRY  ( identity table count -- entry | 0 )
    0 SWAP
    BEGIN 2DUP < WHILE
        2DUP + 2/
        3 PICK OVER STREAMS-OPLATEST-ENTRY-SIZE * +
        DUP STREAMS-OPLATEST-ITEM + 32 7 PICK 32 COMPARE
        DUP 0= IF DROP NIP NIP NIP NIP NIP EXIT THEN
        0< IF
            DROP 1+ ROT DROP SWAP
        ELSE
            DROP NIP
        THEN
    REPEAT
    2DROP 2DROP 0 ;

\ Whether IDENTITY is in a latest table of COUNT entries.
: STREAMS-SPOOL-LATEST-FIND  ( identity table count -- flag )
    STREAMS-SPOOL-LATEST-ENTRY 0<> ;

\ Departures name items the new latest table no longer lists, first
\ listed no later than last listed.
: _SSPS-DEPARTED-SHAPE?  ( departed count latest latest-count -- flag )
    2SWAP
    DUP 0= IF 2DROP 2DROP -1 EXIT THEN
    0 ?DO
        DUP I STREAMS-SPOOL-DEPARTED-ENTRY-SIZE * +
        DUP STREAMS-SPOOL-DEPARTED-ITEM + _SSPS-NONZERO32? 0= IF
            DROP 2DROP DROP 0 UNLOOP EXIT
        THEN
        DUP STREAMS-SPOOL-DEPARTED-FIRST-MS + @
        OVER STREAMS-SPOOL-DEPARTED-LAST-MS + @
        OVER 0< ROT ROT > OR IF DROP 2DROP DROP 0 UNLOOP EXIT THEN
        STREAMS-SPOOL-DEPARTED-ITEM + 3 PICK 3 PICK
            STREAMS-SPOOL-LATEST-FIND IF
            2DROP DROP 0 UNLOOP EXIT
        THEN
    LOOP
    DROP 2DROP -1 ;

\ Returned identities are nonzero and listed by the new latest table.
: _SSPS-RETURNED-SHAPE?  ( returned count latest latest-count -- flag )
    2SWAP
    DUP 0= IF 2DROP 2DROP -1 EXIT THEN
    0 ?DO
        DUP I STREAMS-SPOOL-RETURNED-ENTRY-SIZE * +
        DUP _SSPS-NONZERO32? 0= IF
            DROP 2DROP DROP 0 UNLOOP EXIT
        THEN
        3 PICK 3 PICK STREAMS-SPOOL-LATEST-FIND 0= IF
            2DROP DROP 0 UNLOOP EXIT
        THEN
    LOOP
    DROP 2DROP -1 ;

\ A span the commit borrows: none, or caller memory apart from the spool.
: _SSPS-SPAN?  ( a u work -- flag )
    OVER 0< IF _SSP-DROP3 0 EXIT THEN
    OVER 0= IF _SSP-DROP3 -1 EXIT THEN
    _SSPW-SPAN-SAFE? ;

: _SSPS-COUNT-SPAN?  ( a count entry-size work -- flag )
    >R
    OVER 0< IF _SSP-DROP3 R> DROP 0 EXIT THEN
    OVER IF
        DUP _SSP-MAX-SIGNED SWAP / 2 PICK < IF
            _SSP-DROP3 R> DROP 0 EXIT
        THEN
    THEN
    * R> _SSPS-SPAN? ;

: _SSPS-COMMIT-SHAPE?  ( commit work -- flag )
    >R
    DUP 0= IF DROP R> DROP 0 EXIT THEN
    DUP STREAMS-SPOOL-SUBSCRIPTION-SIZE R@ _SSPW-SPAN-SAFE? 0= IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SPOOLSUB.MAGIC @ _SSPS-MAGIC <> IF DROP R> DROP 0 EXIT THEN
    DUP SPOOLSUB.CONNECTOR-ID RID-PRESENT? 0= IF DROP R> DROP 0 EXIT THEN
    DUP SPOOLSUB.REVISION @ 0> 0= IF DROP R> DROP 0 EXIT THEN
    DUP SPOOLSUB.NOW-MS @ 0< IF DROP R> DROP 0 EXIT THEN
    DUP SPOOLSUB.OUTCOME @ DUP STREAMS-OPCHECKPOINT-OUTCOME-CONTENT =
    SWAP STREAMS-OPCHECKPOINT-OUTCOME-NOT-MODIFIED = OR 0= IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SPOOLSUB.CURSOR-A @ OVER SPOOLSUB.CURSOR-U @ R@ _SSPS-SPAN?
        0= IF DROP R> DROP 0 EXIT THEN
    DUP SPOOLSUB.TITLE-A @ OVER SPOOLSUB.TITLE-U @ R@ _SSPS-SPAN?
        0= IF DROP R> DROP 0 EXIT THEN
    DUP SPOOLSUB.LATEST-U @ STREAMS-OPLATEST-ENTRY-SIZE MOD IF
        DROP R> DROP 0 EXIT
    THEN
    DUP SPOOLSUB.LATEST-A @ OVER SPOOLSUB.LATEST-U @ R@ _SSPS-SPAN?
        0= IF DROP R> DROP 0 EXIT THEN
    DUP SPOOLSUB.DEPARTED-A @ OVER SPOOLSUB.DEPARTED-N @
        STREAMS-SPOOL-DEPARTED-ENTRY-SIZE R@ _SSPS-COUNT-SPAN?
        0= IF DROP R> DROP 0 EXIT THEN
    DUP SPOOLSUB.RETURNED-A @ OVER SPOOLSUB.RETURNED-N @
        STREAMS-SPOOL-RETURNED-ENTRY-SIZE R@ _SSPS-COUNT-SPAN?
        0= IF DROP R> DROP 0 EXIT THEN
    \ A refresh the source answered "not modified" changes no items.
    DUP SPOOLSUB.OUTCOME @ STREAMS-OPCHECKPOINT-OUTCOME-NOT-MODIFIED = IF
        DUP SPOOLSUB.LATEST-U @ OVER SPOOLSUB.TITLE-U @ OR
        OVER SPOOLSUB.DEPARTED-N @ OR
        OVER SPOOLSUB.RETURNED-N @ OR IF DROP R> DROP 0 EXIT THEN
    THEN
    DUP SPOOLSUB.LATEST-A @
    OVER SPOOLSUB.LATEST-U @ STREAMS-OPLATEST-ENTRY-SIZE /
        _SSPS-LATEST-ORDERED? 0= IF DROP R> DROP 0 EXIT THEN
    DUP SPOOLSUB.DEPARTED-A @ OVER SPOOLSUB.DEPARTED-N @
    2 PICK SPOOLSUB.LATEST-A @
    3 PICK SPOOLSUB.LATEST-U @ STREAMS-OPLATEST-ENTRY-SIZE /
        _SSPS-DEPARTED-SHAPE? 0= IF DROP R> DROP 0 EXIT THEN
    DUP SPOOLSUB.RETURNED-A @ OVER SPOOLSUB.RETURNED-N @
    2 PICK SPOOLSUB.LATEST-A @
    3 PICK SPOOLSUB.LATEST-U @ STREAMS-OPLATEST-ENTRY-SIZE /
        _SSPS-RETURNED-SHAPE? 0= IF DROP R> DROP 0 EXIT THEN
    DROP R> DROP -1 ;

\ ---------------------------------------------------------------------
\ Transaction budget and room
\ ---------------------------------------------------------------------

: _SSPS.COMMIT  ( work -- commit ) _SSPW.RESULT @ ;

\ Room in this transaction's reclaim ledger for COUNT more row writes to
\ TREE, each a worst-case path copy, and for its closing root.
: _SSPS-ROWS-ROOM?  ( count tree work -- flag )
    >R
    R@ _SSPW-ROOT PBTREE-ROOT-HEIGHT@ OVER *
    RECLAIM-STEP-RETIREMENT-MAX +
    RECLAIM-ALLOCATION-RETIREMENT-MAX +
    RECLAIM-FINALIZE-RETIREMENT-MAX +
    DUP R@ _SSPW.FUTURE-RETIREMENT @ + RECLAIM-RETIRED-MAX > IF
        2DROP R> DROP 0 EXIT
    THEN
    SWAP PBTREE-MUTATION-PAGE-MAX * DUP 1+
    ROT ROT
    R@ _SSPW.RECLAIM-WORK RECLAIM-TX-ROOM?
    R> DROP ;

\ Declare one more row write to TREE before it retires its path.
: _SSPS-FUTURE+  ( tree work -- status )
    >R
    R@ _SSPW-ROOT PBTREE-ROOT-HEIGHT@
    R@ _SSPW.FUTURE-RETIREMENT @ +
    R> _SSPW-FUTURE-RETIREMENT! ;

\ Begin a transaction that keeps the volume's room: measure the volume.
: _SSPS-BEGIN  ( work -- status )
    >R
    R@ _SSPW-BEGIN DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW-MAINTAIN-RECLAIM
    DUP IF R@ _SSPW-ABORT-ACTIVE R> DROP EXIT THEN DROP
    RECLAIM-FINALIZE-RETIREMENT-MAX R@ _SSPW-FUTURE-RETIREMENT!
    DUP IF R@ _SSPW-ABORT-ACTIVE R> DROP EXIT THEN DROP
    -1 R@ _SSPW.ROOM-FREE !
    R@ _SSPW-VOLUME-FREE
    DUP IF NIP R@ _SSPW-ABORT-ACTIVE R> DROP EXIT THEN DROP
    DUP 0< IF DROP ELSE R@ _SSPW.ROOM-FREE ! THEN
    R> DROP STREAMS-SPOOL-S-OK ;

\ The connector the commit names: an active, enabled ingress connector of
\ exactly the commit's revision.
: _SSPS-AUTHORITY-TX  ( work -- status )
    >R
    R@ _SSPS.COMMIT SPOOLSUB.CONNECTOR-ID R@ _SSPW-LOOKUP-CONNECTOR-TX
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.CONNECTOR SOPCONN.DIRECTION @
        STREAMS-OPCONN-DIRECTION-INGRESS <> IF
        R> DROP STREAMS-SPOOL-S-CONFLICT EXIT
    THEN
    R@ _SSPW.CONNECTOR SOPCONN.REVISION @
        R@ _SSPS.COMMIT SPOOLSUB.REVISION @ <> IF
        R> DROP STREAMS-SPOOL-S-CONFLICT EXIT
    THEN
    R@ _SSPW.CONNECTOR SOPCONN.LIFECYCLE @
        STREAMS-OPCONN-LIFECYCLE-ACTIVE <> IF
        R> DROP STREAMS-SPOOL-S-CONFLICT EXIT
    THEN
    R@ _SSPW.CONNECTOR SOPCONN.ENABLED @ 1 <> IF
        R> DROP STREAMS-SPOOL-S-CONFLICT EXIT
    THEN
    R> DROP STREAMS-SPOOL-S-OK ;

: _SSPS-ADVANCE-ROOT  ( work -- )
    >R
    1 R@ _SSPW.CURRENT-ROOT SOPROOT.LOGICAL-GENERATION +!
    1 R@ _SSPW.CURRENT-ROOT SOPROOT.MUTATION-SEQUENCE +!
    R> DROP ;

\ ---------------------------------------------------------------------
\ Departed-item rows
\ ---------------------------------------------------------------------

: _SSPS-SEEN-KEY  ( item connector work -- status )
    _SSPW.KEY STREAMS-OI-SEEN-KEY _SSP-OI>STATUS ;

\ Write departure INDEX of the commit as its row; count a new row.
: _SSPS-DEPART-ONE  ( index work -- status )
    >R
    STREAMS-SPOOL-DEPARTED-ENTRY-SIZE * R@ _SSPS.COMMIT
        SPOOLSUB.DEPARTED-A @ +
    DUP STREAMS-SPOOL-DEPARTED-ITEM +
    R@ _SSPS.COMMIT SPOOLSUB.CONNECTOR-ID SWAP R@ _SSPW.KEY
        STREAMS-OI-SEEN-KEY _SSP-OI>STATUS
    DUP IF NIP R> DROP EXIT THEN DROP
    DUP STREAMS-SPOOL-DEPARTED-FINGERPRINT +
    OVER STREAMS-SPOOL-DEPARTED-FIRST-MS + @
    ROT STREAMS-SPOOL-DEPARTED-LAST-MS + @
    R@ _SSPW.VALUE STREAMS-OI-SEEN-VALUE _SSP-OI>STATUS
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.KEY STREAMS-OI-SEEN-KEY-SIZE
    STREAMS-OPROOT-TREE-SEEN R@ _SSPW-GET-TX
    DUP STREAMS-SPOOL-S-NOT-FOUND = IF
        DROP 2DROP 1 R@ _SSPW.CURRENT-ROOT SOPROOT.SEEN-COUNT +!
    ELSE
        DUP IF >R 2DROP R> R> DROP EXIT THEN DROP 2DROP
    THEN
    STREAMS-OPROOT-TREE-SEEN R@ _SSPS-FUTURE+
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.KEY STREAMS-OI-SEEN-KEY-SIZE
    R@ _SSPW.VALUE STREAMS-OI-SEEN-VALUE-SIZE
    STREAMS-OPROOT-TREE-SEEN R@ _SSPW-PUT
    R> DROP ;

\ Remove the row of returned identity INDEX, if the budget and the row
\ allow; a row left behind stays shadowed by the latest blob.
: _SSPS-RETURN-ONE  ( index work -- status )
    >R
    STREAMS-SPOOL-RETURNED-ENTRY-SIZE * R@ _SSPS.COMMIT
        SPOOLSUB.RETURNED-A @ +
    R@ _SSPS.COMMIT SPOOLSUB.CONNECTOR-ID SWAP R@ _SSPW.KEY
        STREAMS-OI-SEEN-KEY _SSP-OI>STATUS
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.KEY STREAMS-OI-SEEN-KEY-SIZE
    STREAMS-OPROOT-TREE-SEEN R@ _SSPW-GET-TX
    DUP STREAMS-SPOOL-S-NOT-FOUND = IF
        DROP 2DROP R> DROP STREAMS-SPOOL-S-OK EXIT
    THEN
    DUP IF >R 2DROP R> R> DROP EXIT THEN DROP 2DROP
    STREAMS-OPROOT-TREE-SEEN R@ _SSPS-FUTURE+
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.KEY STREAMS-OI-SEEN-KEY-SIZE
    STREAMS-OPROOT-TREE-SEEN R@ _SSPW-DELETE
    DUP IF R> DROP EXIT THEN DROP
    -1 R@ _SSPW.CURRENT-ROOT SOPROOT.SEEN-COUNT +!
    R> DROP STREAMS-SPOOL-S-OK ;

\ Write departures from the next one while the transaction can still take
\ one more and the head's row after it.
: _SSPS-DEPARTURES  ( work -- status )
    >R
    BEGIN
        R@ _SSPW.SCAN-ITEMS @
        R@ _SSPS.COMMIT SPOOLSUB.DEPARTED-N @ <
        2 STREAMS-OPROOT-TREE-SEEN R@ _SSPS-ROWS-ROOM? AND
    WHILE
        R@ _SSPW.SCAN-ITEMS @ R@ _SSPS-DEPART-ONE
        DUP IF R> DROP EXIT THEN DROP
        1 R@ _SSPW.SCAN-ITEMS +!
    REPEAT
    R> DROP STREAMS-SPOOL-S-OK ;

\ ---------------------------------------------------------------------
\ The head
\ ---------------------------------------------------------------------

\ The prior head into the work's record buffer: DISPOSITION 1 when there
\ is none.
: _SSPS-PRIOR-HEAD-TX  ( work -- status )
    >R
    R@ _SSPS.COMMIT SPOOLSUB.CONNECTOR-ID R@ _SSPW.KEY
        STREAMS-OI-CHECKPOINT-KEY _SSP-OI>STATUS
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.KEY STREAMS-OI-CHECKPOINT-KEY-SIZE
    STREAMS-OPROOT-TREE-CHECKPOINTS R@ _SSPW-GET-TX
    DUP STREAMS-SPOOL-S-NOT-FOUND = IF
        DROP 2DROP 1 R@ _SSPW.DISPOSITION !
        R> DROP STREAMS-SPOOL-S-OK EXIT
    THEN
    DUP IF >R 2DROP R> R> DROP EXIT THEN DROP
    R@ _SSPW-ROW-REF!
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.RECORD-REF R@ _SSPW-READ-REF-TX
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.RECORD R@ _SSPW-PAYLOAD>CHECKPOINT
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.RECORD SOPCHECKPOINT.CONNECTOR-ID
        R@ _SSPS.COMMIT SPOOLSUB.CONNECTOR-ID RID= 0= IF
        R> DROP STREAMS-SPOOL-S-CORRUPT EXIT
    THEN
    0 R@ _SSPW.DISPOSITION !
    R> DROP STREAMS-SPOOL-S-OK ;

\ The identity of content version ORDER of the commit's subscription.
: _SSPS-CHECKPOINT-ID  ( order destination work -- status )
    >R
    R@ _SSPW-HASH-INIT DUP IF >R 2DROP R> R> DROP EXIT THEN DROP
    R@ _SSPS.COMMIT SPOOLSUB.CONNECTOR-ID RID-SIZE
        R@ _SSPW.HASH SHA3-256-CONTEXT-UPDATE _SSP-S3CTX>STATUS
    DUP IF NIP NIP R> DROP EXIT THEN DROP
    SWAP R@ _SSPW.VALUE STREAMS-OI-NONNEGATIVE-U64-BE! _SSP-OI>STATUS
    DUP IF NIP R> DROP EXIT THEN DROP
    R@ _SSPW.VALUE STREAMS-OI-ORDER-SIZE
        R@ _SSPW.HASH SHA3-256-CONTEXT-UPDATE _SSP-S3CTX>STATUS
    DUP IF NIP R> DROP EXIT THEN DROP
    R@ _SSPW.HASH SHA3-256-CONTEXT-FINAL _SSP-S3CTX>STATUS
    R> DROP ;

\ A refresh the source answered "not modified": the prior head keeps its
\ order, identity, title and items, and takes the refresh's time and
\ cursor.
: _SSPS-HEAD-UNCHANGED  ( work -- status )
    >R
    R@ _SSPW.DISPOSITION @ IF R> DROP STREAMS-SPOOL-S-INVALID EXIT THEN
    R@ _SSPW.RECORD R@ _SSPW.ATTEMPT STREAMS-OPCHECKPOINT-SIZE MOVE
    R@ _SSPW.ATTEMPT SOPCHECKPOINT.RECORD-REVISION @ _SSP-MAX-SIGNED = IF
        R> DROP STREAMS-SPOOL-S-CAPACITY EXIT
    THEN
    1 R@ _SSPW.ATTEMPT SOPCHECKPOINT.RECORD-REVISION +!
    R@ _SSPS.COMMIT SPOOLSUB.NOW-MS @
    R@ _SSPW.ATTEMPT SOPCHECKPOINT.CONTENT-MS @ MAX
        R@ _SSPW.ATTEMPT SOPCHECKPOINT.COMMITTED-MS !
    STREAMS-OPCHECKPOINT-OUTCOME-NOT-MODIFIED
        R@ _SSPW.ATTEMPT SOPCHECKPOINT.OUTCOME !
    R> DROP STREAMS-SPOOL-S-OK ;

\ A refresh with content: the next order, its title and items.
: _SSPS-HEAD-CONTENT  ( work -- status )
    >R
    R@ _SSPW.ATTEMPT STREAMS-OPCHECKPOINT-INIT _SSP-OPREC>STATUS
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPS.COMMIT SPOOLSUB.CONNECTOR-ID
        R@ _SSPW.ATTEMPT SOPCHECKPOINT.CONNECTOR-ID RID-COPY
    R@ _SSPW.DISPOSITION @ IF
        1 R@ _SSPW.ATTEMPT SOPCHECKPOINT.ORDER !
        1 R@ _SSPW.ATTEMPT SOPCHECKPOINT.RECORD-REVISION !
    ELSE
        R@ _SSPW.RECORD SOPCHECKPOINT.ORDER @ _SSP-MAX-SIGNED =
        R@ _SSPW.RECORD SOPCHECKPOINT.RECORD-REVISION @
            _SSP-MAX-SIGNED = OR IF
            R> DROP STREAMS-SPOOL-S-CAPACITY EXIT
        THEN
        R@ _SSPW.RECORD SOPCHECKPOINT.ORDER @ 1+
            R@ _SSPW.ATTEMPT SOPCHECKPOINT.ORDER !
        R@ _SSPW.RECORD SOPCHECKPOINT.RECORD-REVISION @ 1+
            R@ _SSPW.ATTEMPT SOPCHECKPOINT.RECORD-REVISION !
        R@ _SSPW.RECORD SOPCHECKPOINT.CHECKPOINT-ID
            R@ _SSPW.ATTEMPT SOPCHECKPOINT.PRIOR-CHECKPOINT-ID RID-COPY
        STREAMS-OPCHECKPOINT-F-HAS-PRIOR
            R@ _SSPW.ATTEMPT SOPCHECKPOINT.FLAGS !
    THEN
    R@ _SSPW.ATTEMPT SOPCHECKPOINT.ORDER @
    R@ _SSPW.ATTEMPT SOPCHECKPOINT.CHECKPOINT-ID R@ _SSPS-CHECKPOINT-ID
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPS.COMMIT SPOOLSUB.NOW-MS @
    DUP R@ _SSPW.ATTEMPT SOPCHECKPOINT.CONTENT-MS !
        R@ _SSPW.ATTEMPT SOPCHECKPOINT.COMMITTED-MS !
    STREAMS-OPCHECKPOINT-OUTCOME-CONTENT
        R@ _SSPW.ATTEMPT SOPCHECKPOINT.OUTCOME !
    R@ _SSPS.COMMIT SPOOLSUB.LATEST-U @
    DUP R@ _SSPW.ATTEMPT SOPCHECKPOINT.LATEST-U !
    STREAMS-OPLATEST-ENTRY-SIZE /
        R@ _SSPW.ATTEMPT SOPCHECKPOINT.ITEM-COUNT !
    R@ _SSPS.COMMIT SPOOLSUB.TITLE-U @
        R@ _SSPW.ATTEMPT SOPCHECKPOINT.TITLE-U !
    R@ _SSPS.COMMIT SPOOLSUB.TITLE-A @
    R@ _SSPS.COMMIT SPOOLSUB.TITLE-U @
    R@ _SSPW.ATTEMPT SOPCHECKPOINT.TITLE-DIGEST R@ _SSPW-WRITE-SPAN-BLOB
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.BLOB R@ _SSPW.ATTEMPT SOPCHECKPOINT.TITLE-BLOB
        PBLOB-COPY _SSP-PERSIST>STATUS
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPS.COMMIT SPOOLSUB.LATEST-A @
    R@ _SSPS.COMMIT SPOOLSUB.LATEST-U @
    R@ _SSPW.ATTEMPT SOPCHECKPOINT.LATEST-DIGEST R@ _SSPW-WRITE-SPAN-BLOB
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.BLOB R@ _SSPW.ATTEMPT SOPCHECKPOINT.LATEST-BLOB
        PBLOB-COPY _SSP-PERSIST>STATUS
    R> DROP ;

\ The new head: its cursor, then sealed, appended, read back exactly and
\ indexed under its connector.
: _SSPS-HEAD-WRITE  ( work -- status )
    >R
    R@ _SSPS.COMMIT SPOOLSUB.OUTCOME @
        STREAMS-OPCHECKPOINT-OUTCOME-CONTENT = IF
        R@ _SSPS-HEAD-CONTENT
    ELSE
        R@ _SSPS-HEAD-UNCHANGED
    THEN
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPS.COMMIT SPOOLSUB.REVISION @
        R@ _SSPW.ATTEMPT SOPCHECKPOINT.CONNECTOR-REVISION !
    R@ _SSPS.COMMIT SPOOLSUB.CURSOR-U @
        R@ _SSPW.ATTEMPT SOPCHECKPOINT.CURSOR-U !
    R@ _SSPS.COMMIT SPOOLSUB.CURSOR-A @
    R@ _SSPS.COMMIT SPOOLSUB.CURSOR-U @
    R@ _SSPW.ATTEMPT SOPCHECKPOINT.CURSOR-DIGEST R@ _SSPW-WRITE-SPAN-BLOB
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.BLOB R@ _SSPW.ATTEMPT SOPCHECKPOINT.CURSOR-BLOB
        PBLOB-COPY _SSP-PERSIST>STATUS
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.ATTEMPT STREAMS-OPCHECKPOINT-SEAL _SSP-OPREC>STATUS
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.ATTEMPT STREAMS-OPCHECKPOINT-SIZE
    R@ _SSPW.RECORD-REF R@ _SSPW-APPEND
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.RECORD-REF R@ _SSPW-READ-REF-TX
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.RECORD R@ _SSPW-PAYLOAD>CHECKPOINT
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.ATTEMPT R@ _SSPW.RECORD STREAMS-OPCHECKPOINT-SIZE
        _SSP-BYTES= 0= IF R> DROP STREAMS-SPOOL-S-CORRUPT EXIT THEN
    R@ _SSPW.RECORD-REF R@ _SSPW.VALUE
        STREAMS-OI-ROW-VALUE _SSP-OI>STATUS
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPS.COMMIT SPOOLSUB.CONNECTOR-ID R@ _SSPW.KEY
        STREAMS-OI-CHECKPOINT-KEY _SSP-OI>STATUS
    DUP IF R> DROP EXIT THEN DROP
    STREAMS-OPROOT-TREE-CHECKPOINTS R@ _SSPS-FUTURE+
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.KEY STREAMS-OI-CHECKPOINT-KEY-SIZE
    R@ _SSPW.VALUE STREAMS-OI-ROW-VALUE-SIZE
    STREAMS-OPROOT-TREE-CHECKPOINTS R@ _SSPW-PUT
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.DISPOSITION @ IF
        1 R@ _SSPW.CURRENT-ROOT SOPROOT.CHECKPOINT-COUNT +!
    THEN
    R@ _SSPW.ATTEMPT SOPCHECKPOINT.ORDER @
        R@ _SSPS.COMMIT SPOOLSUB.ORDER !
    R> DROP STREAMS-SPOOL-S-OK ;

\ The bytes a refresh's blobs bring: past the room, it is refused before
\ it writes, with the bytes named.
: _SSPS-ROOM-PREFLIGHT  ( work -- status )
    >R
    R@ _SSPW.ROOM-FREE @ DUP 0< IF DROP R> DROP STREAMS-SPOOL-S-OK EXIT THEN
    R@ _SSPW-STORE-BYTES _SSP-ROOM
    R@ _SSPS.COMMIT SPOOLSUB.CURSOR-U @
    R@ _SSPS.COMMIT SPOOLSUB.TITLE-U @ +
    R@ _SSPS.COMMIT SPOOLSUB.LATEST-U @ +
    2DUP < IF
        NIP 0 R@ _SSPW-NEED!
        R> DROP STREAMS-SPOOL-S-FULL-BYTES EXIT
    THEN
    2DROP R> DROP STREAMS-SPOOL-S-OK ;

\ One transaction of the commit.  It writes departures while they fit
\ with the head's row after them.  If some remain, or the head's row no
\ longer fits, it publishes the departures alone and the next transaction
\ goes on; otherwise it writes the head, removes the returned rows the
\ budget allows, and publishes the refresh.
: _SSPS-COMMIT-TX  ( work -- done? status )
    >R
    R@ _SSPS-BEGIN DUP IF 0 SWAP R> DROP EXIT THEN DROP
    R@ _SSPS-AUTHORITY-TX
    DUP IF R@ _SSPW-ABORT-ACTIVE 0 SWAP R> DROP EXIT THEN DROP
    R@ _SSPW.SCAN-ITEMS @
    R@ _SSPS-DEPARTURES
    DUP IF NIP R@ _SSPW-ABORT-ACTIVE 0 SWAP R> DROP EXIT THEN DROP
    R@ _SSPW.SCAN-ITEMS @ R@ _SSPS.COMMIT SPOOLSUB.DEPARTED-N @ <
    1 STREAMS-OPROOT-TREE-CHECKPOINTS R@ _SSPS-ROWS-ROOM? 0= OR IF
        R@ _SSPW.SCAN-ITEMS @ = IF
            STREAMS-SPOOL-S-CAPACITY R@ _SSPW-ABORT-ACTIVE
            0 SWAP R> DROP EXIT
        THEN
        R@ _SSPS-ADVANCE-ROOT
        R@ _SSPW-PUBLISH 0 SWAP R> DROP EXIT
    THEN
    DROP
    R@ _SSPS-ROOM-PREFLIGHT
    DUP IF R@ _SSPW-ABORT-ACTIVE 0 SWAP R> DROP EXIT THEN DROP
    R@ _SSPS-PRIOR-HEAD-TX
    DUP IF R@ _SSPW-ABORT-ACTIVE 0 SWAP R> DROP EXIT THEN DROP
    R@ _SSPS-HEAD-WRITE
    DUP IF R@ _SSPW-ABORT-ACTIVE 0 SWAP R> DROP EXIT THEN DROP
    0
    BEGIN
        DUP R@ _SSPS.COMMIT SPOOLSUB.RETURNED-N @ <
        1 STREAMS-OPROOT-TREE-SEEN R@ _SSPS-ROWS-ROOM? AND
    WHILE
        DUP R@ _SSPS-RETURN-ONE
        DUP IF NIP R@ _SSPW-ABORT-ACTIVE 0 SWAP R> DROP EXIT THEN DROP
        1+
    REPEAT
    DROP
    R@ _SSPS-ADVANCE-ROOT
    R@ _SSPW-PUBLISH
    -1 SWAP R> DROP ;

: _SSPS-COMMIT-RUN  ( work -- status )
    >R
    R@ _SSPW-READY? 0= IF R> DROP STREAMS-SPOOL-S-BUSY EXIT THEN
    R@ _SSPW.AUTHORITY-PRESENT @ 0= IF
        R> DROP STREAMS-SPOOL-S-CONFLICT EXIT
    THEN
    0 R@ _SSPW.SCAN-ITEMS !
    BEGIN
        R@ _SSPS-COMMIT-TX
        DUP IF NIP R> DROP EXIT THEN DROP
    UNTIL
    \ A refresh that fits ends a need, as an admission that fits does.
    0 0 R@ _SSPW-NEED!
    R> DROP STREAMS-SPOOL-S-OK ;

\ Publish one refresh of a subscription.  On a room refusal the commit is
\ FULL-BYTES with the bytes it needed recorded, as an admission's are, and
\ the subscription is as it was.
: STREAMS-SPOOL-SUBSCRIPTION-COMMIT  ( commit spool work -- status )
    2DUP _SSP-BOUND? 0= IF _SSP-DROP3 STREAMS-SPOOL-S-INVALID EXIT THEN
    2 PICK OVER _SSPS-COMMIT-SHAPE? 0= IF
        _SSP-DROP3 STREAMS-SPOOL-S-INVALID EXIT
    THEN
    2DUP _SSPW-ENTER DUP IF >R _SSP-DROP3 R> EXIT THEN DROP
    >R DROP
    R@ _SSPW.RESULT !
    0 R@ _SSPW.REQUEST !
    R@ ['] _SSPS-COMMIT-RUN _SSPW-WORK-CATCH
    0 R@ _SSPW.RESULT !
    R@ _SSPW.SPOOL @ R@ _SSPW-LEAVE
    R> DROP ;

\ ---------------------------------------------------------------------
\ Reads
\ ---------------------------------------------------------------------

: _SSPS-HEAD-READ-RUN  ( work -- status )
    >R
    R@ _SSPW-READY? 0= IF R> DROP STREAMS-SPOOL-S-BUSY EXIT THEN
    R@ _SSPW.AUTHORITY-PRESENT @ 0= IF
        R> DROP STREAMS-SPOOL-S-NOT-FOUND EXIT
    THEN
    R@ _SSPW.ATTEMPT-ID R@ _SSPW.KEY
        STREAMS-OI-CHECKPOINT-KEY _SSP-OI>STATUS
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.KEY STREAMS-OI-CHECKPOINT-KEY-SIZE
    STREAMS-OPROOT-TREE-CHECKPOINTS R@ _SSPW-GET-CURRENT
    DUP IF >R 2DROP R> R> DROP EXIT THEN DROP
    R@ _SSPW-ROW-REF!
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.RECORD-REF R@ _SSPW-READ-REF-CURRENT
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.RESULT @ R@ _SSPW-PAYLOAD>CHECKPOINT
    R> DROP ;

\ The subscription checkpoint of CONNECTOR, or NOT-FOUND.
: STREAMS-SPOOL-SUBSCRIPTION@  ( connector destination spool work -- status )
    2DUP _SSP-BOUND? 0= IF _SSP-DROP4 STREAMS-SPOOL-S-INVALID EXIT THEN
    3 PICK RID-SIZE 2 PICK _SSPW-SPAN-SAFE?
    3 PICK STREAMS-OPCHECKPOINT-SIZE 3 PICK _SSPW-SPAN-SAFE? AND 0= IF
        _SSP-DROP4 STREAMS-SPOOL-S-INVALID EXIT
    THEN
    2DUP _SSPW-ENTER DUP IF >R _SSP-DROP4 R> EXIT THEN DROP
    >R DROP
    R@ _SSPW.RESULT !
    R@ _SSPW.ATTEMPT-ID RID-COPY
    R@ ['] _SSPS-HEAD-READ-RUN _SSPW-WORK-CATCH
    0 R@ _SSPW.RESULT !
    R@ _SSPW.SPOOL @ R@ _SSPW-LEAVE
    R> DROP ;

: _SSPS-DEPARTED-READ-RUN  ( work -- status )
    >R
    R@ _SSPW-READY? 0= IF R> DROP STREAMS-SPOOL-S-BUSY EXIT THEN
    R@ _SSPW.AUTHORITY-PRESENT @ 0= IF
        R> DROP STREAMS-SPOOL-S-NOT-FOUND EXIT
    THEN
    R@ _SSPW.KEY STREAMS-OI-SEEN-KEY-SIZE
    STREAMS-OPROOT-TREE-SEEN R@ _SSPW-GET-CURRENT
    DUP IF >R 2DROP R> R> DROP EXIT THEN DROP
    2DUP STREAMS-OI-SEEN-VALUE-VALID? 0= IF
        2DROP R> DROP STREAMS-SPOOL-S-CORRUPT EXIT
    THEN
    DROP R@ _SSPW.RESULT @ STREAMS-OI-SEEN-VALUE-SIZE MOVE
    R> DROP STREAMS-SPOOL-S-OK ;

\ The departed-item row of ITEM in CONNECTOR's subscription, its
\ STREAMS-OI-SEEN-VALUE-SIZE bytes, or NOT-FOUND.
: STREAMS-SPOOL-DEPARTED@
  ( connector item destination spool work -- status )
    2DUP _SSP-BOUND? 0= IF _SSP-DROP5 STREAMS-SPOOL-S-INVALID EXIT THEN
    2 PICK STREAMS-OI-SEEN-VALUE-SIZE 2 PICK _SSPW-SPAN-SAFE? 0= IF
        _SSP-DROP5 STREAMS-SPOOL-S-INVALID EXIT
    THEN
    2DUP _SSPW-ENTER DUP IF >R _SSP-DROP5 R> EXIT THEN DROP
    >R DROP
    R@ _SSPW.RESULT !
    R@ _SSPW.KEY STREAMS-OI-SEEN-KEY _SSP-OI>STATUS
    DUP 0= IF DROP R@ ['] _SSPS-DEPARTED-READ-RUN _SSPW-WORK-CATCH THEN
    0 R@ _SSPW.RESULT !
    R@ _SSPW.SPOOL @ R@ _SSPW-LEAVE
    R> DROP ;

\ ---------------------------------------------------------------------
\ Retiring departed rows when the volume needs room
\ ---------------------------------------------------------------------

\ One cleanup takes at most the keys the work's attempt buffer holds.
STREAMS-OPATT-SIZE 72 / CONSTANT _SSPS-CLEANUP-KEYS

: _SSPS-OLDEST-SEEN  ( work -- ms status )
    >R
    _SSP-MAX-SIGNED R@ _SSPW.TRANSITION-MS !
    STREAMS-OPROOT-TREE-SEEN R@ _SSPW-CURSOR-BEGIN
    DUP IF 0 SWAP R> DROP EXIT THEN DROP
    BEGIN
        STREAMS-OPROOT-TREE-SEEN R@ _SSPW-CURSOR-NEXT
        DUP STREAMS-SPOOL-S-NOT-FOUND = IF
            DROP _SSP-DROP4
            R@ _SSPW.TRANSITION-MS @ STREAMS-SPOOL-S-OK R> DROP EXIT
        THEN
        DUP IF >R _SSP-DROP4 0 R> R> DROP EXIT THEN DROP
        DROP STREAMS-OI-SEEN-VALUE-LAST-MS@ NIP NIP
        R@ _SSPW.TRANSITION-MS @ MIN R@ _SSPW.TRANSITION-MS !
    AGAIN ;

\ The keys of rows last listed at OLDEST-MS, into the attempt buffer.
: _SSPS-COLLECT-OLDEST  ( oldest-ms work -- count status )
    >R
    R@ _SSPW.TRANSITION-MS !
    0 R@ _SSPW.SCAN-ITEMS !
    STREAMS-OPROOT-TREE-SEEN R@ _SSPW-CURSOR-BEGIN
    DUP IF 0 SWAP R> DROP EXIT THEN DROP
    BEGIN
        R@ _SSPW.SCAN-ITEMS @ _SSPS-CLEANUP-KEYS <
    WHILE
        STREAMS-OPROOT-TREE-SEEN R@ _SSPW-CURSOR-NEXT
        DUP STREAMS-SPOOL-S-NOT-FOUND = IF
            DROP _SSP-DROP4
            R@ _SSPW.SCAN-ITEMS @ STREAMS-SPOOL-S-OK R> DROP EXIT
        THEN
        DUP IF >R _SSP-DROP4 0 R> R> DROP EXIT THEN DROP
        DROP STREAMS-OI-SEEN-VALUE-LAST-MS@
        R@ _SSPW.TRANSITION-MS @ = IF
            DROP R@ _SSPW.ATTEMPT R@ _SSPW.SCAN-ITEMS @ 72 * +
                STREAMS-OI-SEEN-KEY-SIZE MOVE
            1 R@ _SSPW.SCAN-ITEMS +!
        ELSE
            2DROP
        THEN
    REPEAT
    R@ _SSPW.SCAN-ITEMS @ STREAMS-SPOOL-S-OK R> DROP ;

\ Delete the first COUNT collected keys while the transaction can take
\ them; a transaction that cannot take the first refuses for capacity.
: _SSPS-DELETE-COLLECTED  ( count work -- status )
    >R
    0
    BEGIN
        2DUP >
        1 STREAMS-OPROOT-TREE-SEEN R@ _SSPS-ROWS-ROOM? AND
    WHILE
        STREAMS-OPROOT-TREE-SEEN R@ _SSPS-FUTURE+
        DUP IF NIP NIP R> DROP EXIT THEN DROP
        DUP 72 * R@ _SSPW.ATTEMPT + STREAMS-OI-SEEN-KEY-SIZE
        STREAMS-OPROOT-TREE-SEEN R@ _SSPW-DELETE
        DUP IF NIP NIP R> DROP EXIT THEN DROP
        -1 R@ _SSPW.CURRENT-ROOT SOPROOT.SEEN-COUNT +!
        1+
    REPEAT
    NIP
    0= IF STREAMS-SPOOL-S-CAPACITY ELSE STREAMS-SPOOL-S-OK THEN
    R> DROP ;

: _SSPS-CLEANUP-TX  ( count work -- status )
    >R
    R@ _SSPS-BEGIN DUP IF NIP R> DROP EXIT THEN DROP
    -1 R@ _SSPW.ROOM-FREE !
    R@ _SSPS-DELETE-COLLECTED
    DUP IF R@ _SSPW-ABORT-ACTIVE R> DROP EXIT THEN DROP
    R@ _SSPS-ADVANCE-ROOT
    R@ _SSPW-PUBLISH
    R> DROP ;

: _SSPS-CLEANUP-RUN  ( work -- status )
    >R
    R@ _SSPW-READY? 0= IF R> DROP STREAMS-SPOOL-S-BUSY EXIT THEN
    R@ _SSPW.AUTHORITY-PRESENT @ 0= IF
        R> DROP STREAMS-SPOOL-S-NOT-FOUND EXIT
    THEN
    R@ _SSPW-CLEANUP-PRESSURE? 0=
    R@ _SSPW.CURRENT-ROOT SOPROOT.SEEN-COUNT @ 0= OR IF
        R> DROP STREAMS-SPOOL-S-NOT-FOUND EXIT
    THEN
    R@ _SSPS-OLDEST-SEEN
    DUP IF NIP R> DROP EXIT THEN DROP
    R@ _SSPS-COLLECT-OLDEST
    DUP IF NIP R> DROP EXIT THEN DROP
    DUP 0= IF DROP R> DROP STREAMS-SPOOL-S-NOT-FOUND EXIT THEN
    R@ _SSPS-CLEANUP-TX
    R> DROP ;

\ While the volume needs room, remove a batch of the departed rows the
\ longest unseen: those last listed at the oldest time.  NOT-FOUND when
\ none is due; compaction then gives their room back.
: STREAMS-SPOOL-DEPARTED-CLEANUP  ( spool work -- status )
    2DUP _SSP-BOUND? 0= IF 2DROP STREAMS-SPOOL-S-INVALID EXIT THEN
    2DUP _SSPW-ENTER DUP IF NIP NIP EXIT THEN DROP
    NIP
    DUP ['] _SSPS-CLEANUP-RUN _SSPW-WORK-CATCH
    OVER _SSPW.SPOOL @ ROT _SSPW-LEAVE ;

\ ---------------------------------------------------------------------
\ Removing an ingress connector with its subscription
\ ---------------------------------------------------------------------

\ The connector the removal names, ATTEMPT-ID: an ingress connector of
\ exactly the expected revision.
: _SSPS-REMOVE-AUTHORITY-TX  ( work -- status )
    >R
    R@ _SSPW.ATTEMPT-ID R@ _SSPW-LOOKUP-CONNECTOR-TX
    DUP IF R> DROP EXIT THEN DROP
    R@ _SSPW.CONNECTOR SOPCONN.DIRECTION @
        STREAMS-OPCONN-DIRECTION-INGRESS <> IF
        R> DROP STREAMS-SPOOL-S-CONFLICT EXIT
    THEN
    R@ _SSPW.CONNECTOR SOPCONN.REVISION @
        R@ _SSPW.EXPECTED-REVISION @ <> IF
        R> DROP STREAMS-SPOOL-S-CONFLICT EXIT
    THEN
    R> DROP STREAMS-SPOOL-S-OK ;

\ Whether a flow names the connector, as its input or its output.
: _SSPS-CONNECTOR-IN-FLOW?  ( work -- flag status )
    >R
    STREAMS-OPROOT-TREE-FLOWS R@ _SSPW-CURSOR-BEGIN
    DUP IF 0 SWAP R> DROP EXIT THEN DROP
    BEGIN
        STREAMS-OPROOT-TREE-FLOWS R@ _SSPW-CURSOR-NEXT
        DUP STREAMS-SPOOL-S-NOT-FOUND = IF
            DROP _SSP-DROP4 0 STREAMS-SPOOL-S-OK R> DROP EXIT
        THEN
        DUP IF >R _SSP-DROP4 0 R> R> DROP EXIT THEN DROP
        2SWAP 2DROP R@ _SSPW-ROW-REF!
        DUP IF 0 SWAP R> DROP EXIT THEN DROP
        R@ _SSPW.RECORD-REF R@ _SSPW-READ-REF-CURRENT
        DUP IF 0 SWAP R> DROP EXIT THEN DROP
        R@ _SSPW.FLOW R@ _SSPW-PAYLOAD>FLOW
        DUP IF 0 SWAP R> DROP EXIT THEN DROP
        R@ _SSPW.FLOW SOPFLOW.INPUT-CONNECTOR-ID R@ _SSPW.ATTEMPT-ID RID=
        R@ _SSPW.FLOW SOPFLOW.OUTPUT-CONNECTOR-ID R@ _SSPW.ATTEMPT-ID RID=
        OR IF -1 STREAMS-SPOOL-S-OK R> DROP EXIT THEN
    AGAIN ;

\ The keys of up to _SSPS-CLEANUP-KEYS departed rows of the connector,
\ into the attempt buffer.
: _SSPS-COLLECT-CONNECTOR  ( work -- count status )
    >R
    0 R@ _SSPW.SCAN-ITEMS !
    STREAMS-OPROOT-TREE-SEEN R@ _SSPW-CURSOR-BEGIN
    DUP IF 0 SWAP R> DROP EXIT THEN DROP
    R@ _SSPW.ATTEMPT-ID R@ _SSPW.KEY
        STREAMS-OI-SEEN-CONNECTOR-PREFIX _SSP-OI>STATUS
    DUP IF 0 SWAP R> DROP EXIT THEN DROP
    R@ _SSPW.KEY STREAMS-OI-SEEN-CONNECTOR-PREFIX-SIZE
    STREAMS-OPROOT-TREE-SEEN R@ _SSPW-CURSOR-SEEK
    BEGIN
        DUP STREAMS-SPOOL-S-NOT-FOUND = IF
            DROP _SSP-DROP4
            R@ _SSPW.SCAN-ITEMS @ STREAMS-SPOOL-S-OK R> DROP EXIT
        THEN
        DUP IF >R _SSP-DROP4 0 R> R> DROP EXIT THEN DROP
        2DROP
        2DUP STREAMS-OI-SEEN-KEY-CONNECTOR@ DUP 0= IF
            DROP 2DROP 0 STREAMS-SPOOL-S-CORRUPT R> DROP EXIT
        THEN
        R@ _SSPW.ATTEMPT-ID RID= 0=
        R@ _SSPW.SCAN-ITEMS @ _SSPS-CLEANUP-KEYS >= OR IF
            2DROP R@ _SSPW.SCAN-ITEMS @ STREAMS-SPOOL-S-OK R> DROP EXIT
        THEN
        DROP R@ _SSPW.ATTEMPT R@ _SSPW.SCAN-ITEMS @ 72 * +
            STREAMS-OI-SEEN-KEY-SIZE MOVE
        1 R@ _SSPW.SCAN-ITEMS +!
        STREAMS-OPROOT-TREE-SEEN R@ _SSPW-CURSOR-NEXT
    AGAIN ;

: _SSPS-REMOVE-ROWS-TX  ( count work -- status )
    >R
    R@ _SSPS-BEGIN DUP IF NIP R> DROP EXIT THEN DROP
    -1 R@ _SSPW.ROOM-FREE !
    R@ _SSPS-REMOVE-AUTHORITY-TX
    DUP IF NIP R@ _SSPW-ABORT-ACTIVE R> DROP EXIT THEN DROP
    R@ _SSPS-DELETE-COLLECTED
    DUP IF R@ _SSPW-ABORT-ACTIVE R> DROP EXIT THEN DROP
    R@ _SSPS-ADVANCE-ROOT
    R@ _SSPW-PUBLISH
    R> DROP ;

\ Delete the row of KEY in TREE, which must be there, within the budget.
: _SSPS-DELETE-ROW  ( key-a key-u tree work -- status )
    >R
    1 OVER R@ _SSPS-ROWS-ROOM? 0= IF
        _SSP-DROP3 R> DROP STREAMS-SPOOL-S-CAPACITY EXIT
    THEN
    DUP R@ _SSPS-FUTURE+
    DUP IF >R _SSP-DROP3 R> R> DROP EXIT THEN DROP
    R@ _SSPW-DELETE
    R> DROP ;

\ The last transaction: the head, if the subscription has one, the
\ configuration and its usage row.
: _SSPS-REMOVE-FINAL-TX  ( work -- status )
    >R
    R@ _SSPS-BEGIN DUP IF R> DROP EXIT THEN DROP
    -1 R@ _SSPW.ROOM-FREE !
    R@ _SSPS-REMOVE-AUTHORITY-TX
    DUP IF R@ _SSPW-ABORT-ACTIVE R> DROP EXIT THEN DROP
    R@ _SSPW.ATTEMPT-ID R@ _SSPW.KEY
        STREAMS-OI-CHECKPOINT-KEY _SSP-OI>STATUS
    DUP IF R@ _SSPW-ABORT-ACTIVE R> DROP EXIT THEN DROP
    R@ _SSPW.KEY STREAMS-OI-CHECKPOINT-KEY-SIZE
    STREAMS-OPROOT-TREE-CHECKPOINTS R@ _SSPW-GET-TX
    DUP STREAMS-SPOOL-S-NOT-FOUND = IF
        DROP 2DROP
    ELSE
        DUP IF >R 2DROP R> R@ _SSPW-ABORT-ACTIVE R> DROP EXIT THEN
        DROP 2DROP
        R@ _SSPW.KEY STREAMS-OI-CHECKPOINT-KEY-SIZE
        STREAMS-OPROOT-TREE-CHECKPOINTS R@ _SSPS-DELETE-ROW
        DUP IF R@ _SSPW-ABORT-ACTIVE R> DROP EXIT THEN DROP
        -1 R@ _SSPW.CURRENT-ROOT SOPROOT.CHECKPOINT-COUNT +!
    THEN
    R@ _SSPW.ATTEMPT-ID R@ _SSPW-BUILD-CONNECTOR-USAGE-KEY
    DUP IF R@ _SSPW-ABORT-ACTIVE R> DROP EXIT THEN DROP
    R@ _SSPW.KEY STREAMS-OI-CONNECTOR-USAGE-KEY-SIZE
    STREAMS-OPROOT-TREE-USAGE R@ _SSPS-DELETE-ROW
    DUP IF R@ _SSPW-ABORT-ACTIVE R> DROP EXIT THEN DROP
    R@ _SSPW.ATTEMPT-ID R@ _SSPW.KEY
        STREAMS-OI-CONNECTOR-CONFIG-KEY _SSP-OI>STATUS
    DUP IF R@ _SSPW-ABORT-ACTIVE R> DROP EXIT THEN DROP
    R@ _SSPW.KEY STREAMS-OI-CONNECTOR-CONFIG-KEY-SIZE
    STREAMS-OPROOT-TREE-CONNECTORS R@ _SSPS-DELETE-ROW
    DUP IF R@ _SSPW-ABORT-ACTIVE R> DROP EXIT THEN DROP
    -1 R@ _SSPW.CURRENT-ROOT SOPROOT.CONNECTOR-COUNT +!
    R@ _SSPS-ADVANCE-ROOT
    R@ _SSPW-PUBLISH
    R> DROP ;

: _SSPS-REMOVE-RUN  ( work -- status )
    >R
    R@ _SSPW-READY? 0= IF R> DROP STREAMS-SPOOL-S-BUSY EXIT THEN
    R@ _SSPW.AUTHORITY-PRESENT @ 0= IF
        R> DROP STREAMS-SPOOL-S-CONFLICT EXIT
    THEN
    R@ _SSPS-CONNECTOR-IN-FLOW?
    DUP IF NIP R> DROP EXIT THEN DROP
    IF R> DROP STREAMS-SPOOL-S-CONFLICT EXIT THEN
    BEGIN
        R@ _SSPS-COLLECT-CONNECTOR
        DUP IF NIP R> DROP EXIT THEN DROP
        DUP
    WHILE
        R@ _SSPS-REMOVE-ROWS-TX
        DUP IF R> DROP EXIT THEN DROP
    REPEAT
    DROP
    R@ _SSPS-REMOVE-FINAL-TX
    R> DROP ;

\ Remove an ingress CONNECTOR of exactly REVISION, with its subscription.
\ A connector that a flow names, or an egress one, stays: CONFLICT.
: STREAMS-SPOOL-CONNECTOR-REMOVE  ( connector revision spool work -- status )
    2DUP _SSP-BOUND? 0= IF _SSP-DROP4 STREAMS-SPOOL-S-INVALID EXIT THEN
    3 PICK RID-PRESENT? 0= IF _SSP-DROP4 STREAMS-SPOOL-S-INVALID EXIT THEN
    2 PICK 0> 0= IF _SSP-DROP4 STREAMS-SPOOL-S-INVALID EXIT THEN
    2DUP _SSPW-ENTER DUP IF >R _SSP-DROP4 R> EXIT THEN DROP
    >R DROP
    R@ _SSPW.EXPECTED-REVISION !
    R@ _SSPW.ATTEMPT-ID RID-COPY
    R@ ['] _SSPS-REMOVE-RUN _SSPW-WORK-CATCH
    R@ _SSPW.SPOOL @ R@ _SSPW-LEAVE
    R> DROP ;

\ ---------------------------------------------------------------------
\ Compile-time geometry guards
\ ---------------------------------------------------------------------

: _SSPS-GEOMETRY-ABORT  ( -- )
    ." Streams subscription geometry mismatch" CR ABORT ;

STREAMS-OPCHECKPOINT-SIZE STREAMS-OPATT-SIZE > [IF]
    _SSPS-GEOMETRY-ABORT
[THEN]
STREAMS-OI-SEEN-KEY-SIZE 72 > [IF]
    _SSPS-GEOMETRY-ABORT
[THEN]
_SSPS-CLEANUP-KEYS 1 < [IF]
    _SSPS-GEOMETRY-ABORT
[THEN]
