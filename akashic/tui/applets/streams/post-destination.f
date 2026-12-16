\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ post-destination.f - Streams' Bluesky destination, through the outbox
\ =====================================================================
\ One caller-owned owner posts exact versions of documents as the
\ signed-in Bluesky account, through Streams' outbox: the SR3 spool of
\ Streams' operational store, which the feed sources open and lend
\ (FEEDSRC-STORE@).
\
\ The destination's profile is the post lexicon's: plain text of at most
\ 300 characters, as text is counted (GR-TEXT-COUNT-WITH), and 3,000
\ bytes, whose links, mentions and tags the record carries as facets.
\ SEND takes a version, its resource, domain revision and content digest,
\ with its text; it checks that the text is that version's and within the
\ profile, and admits the post's envelope (AT-TEXT-POST-ENVELOPE!): when
\ it was made, its record key, minted then, the DIDs its mentions name,
\ and its text, so every attempt writes the same record under the same
\ key.  A version goes out once for an account: SEND of a version the
\ outbox holds answers that attempt, and when it failed, or whether it
\ arrived is not known, sends it again, the same bytes, while the
\ connector's retries last.  SPDEST-KEY names the post SEND took: the
\ version's key, which SPDEST-POST@ reads before and after admission.
\
\ A version with mentions waits in memory first, while TICK looks its
\ handles up, one at a time, while no post is under way: each through
\ com.atproto.identity.resolveHandle on an exchange the account lends
\ (resolve-handle.f), so the lookups reach only the account's own PDS,
\ each within the time a post's exchange has.  Once every handle
\ resolves, its envelope, with the DIDs, is admitted, for the account it
\ was sent as; signed in as another account by then, it waits for that
\ account again.  A handle that names no account, or a lookup with no
\ answer, fails the post before anything is admitted, naming the handle
\ (SPDEST-UNRESOLVED$, SPDEST-WHY); sending the version again looks its
\ handles up afresh.  Until admission the post is not durable: CLOSE
\ drops it, nothing of it has left, and SPDEST-POST@ then holds no such
\ post.
\
\ TICK carries the oldest queued post through the outbox's dispatcher
\ (operational-dispatch.f).  For each post the owner takes one block from
\ the heap, sized for the post's length: an XRPC exchange, to which the
\ account lends its signed-in session (account-service.f, ATAS-LEND), the
\ createRecord owner over it, and the post connector.  The outbox keeps
\ the record's URI and CID as the attempt's receipt.  The block goes back
\ once the attempt is terminal and its cell released.  While the account
\ is signed out, the post waits in the outbox.  When an attempt is
\ delivered, or whether it arrived cannot be known, the owner's recorder
\ hears of it, with the version and the receipt, so the document can
\ keep it; RECORD tells it again of a finished attempt.
\
\ The connector's record names the account's DID as its endpoint, so a
\ post queued for one account never leaves as another: a change of
\ account writes the connector's next revision, and the outbox marks the
\ other account's queued posts stale when they come up.
\
\ The attempt's origin is the document's resource id; its correlation id
\ is the version: the domain revision in eight little-endian bytes, then
\ the first 24 bytes of the content digest, which is the text's own
\ SHA3-256, so the whole digest comes back from the payload.
\
\ Memory: the owner's descriptor is the caller's; its working memory is
\ taken from the heap at OPEN and given back at CLOSE.  Calls are
\ serialized on the owning applet's thread.
\ =====================================================================

PROVIDED akashic-streams-postdest

REQUIRE destination.f
REQUIRE bluesky-destination.f
REQUIRE operational-dispatch.f
REQUIRE heap-cell.f
REQUIRE atproto-text-post-connector.f
REQUIRE ../../../atproto/account-service.f
REQUIRE ../../../atproto/resolve-handle.f
REQUIRE ../../../text/grapheme.f
REQUIRE ../../../math/random.f
REQUIRE ../../../utils/record-table.f

\ ---------------------------------------------------------------------
\ Vocabulary
\ ---------------------------------------------------------------------
\ The statuses, how a post goes, and why it failed before the outbox are
\ destination.f's, which every destination answers in.  The profile's
\ name, label and text are bluesky-destination.f's.

\ What a person sends from documents: the input the posting flow names.
0x646F6373 CONSTANT STREAMS-PROTOCOL-DOCUMENTS     \ "docs"
\ The outbox's payload: a post's envelope.
0x706F7374 CONSTANT STREAMS-MEDIA-BSKY-POST        \ "post"

\ The connector's declared behaviour: how long a post may take, and how
\ often one version may be sent again after it failed or its outcome was
\ not known.
10000 CONSTANT _SPD-CONNECT-MS
60000 CONSTANT _SPD-OPERATION-MS
30000 CONSTANT _SPD-IDLE-MS
3 CONSTANT _SPD-RETRIES
\ How long a post waits before asking the account again while it is
\ signed out, or the outbox again after it gave no work.
5000 CONSTANT _SPD-WAIT-MS

0x5453454453505453 CONSTANT _SPD-MAGIC  \ "STPSDEST"

0 CONSTANT _SPD-P-IDLE
1 CONSTANT _SPD-P-ACTIVE      \ an attempt is under way in the dispatcher
2 CONSTANT _SPD-P-RELEASE     \ terminal: its cell and session go back

\ ---------------------------------------------------------------------
\ The caller's descriptor
\ ---------------------------------------------------------------------

 0 CONSTANT _SPD-MAGIC-O
 8 CONSTANT _SPD-RT-O          \ the working memory while open, or 0
16 CONSTANT SPDEST-SIZE

: _SPD-RT  ( owner -- rt ) _SPD-RT-O + @ ;
: SPDEST-INIT  ( owner -- )
    DUP SPDEST-SIZE 0 FILL _SPD-MAGIC SWAP ! ;
: SPDEST-VALID?  ( owner -- flag ) DUP 0= IF EXIT THEN @ _SPD-MAGIC = ;
: SPDEST-OPEN?  ( owner -- flag )
    DUP SPDEST-VALID? IF _SPD-RT 0<> ELSE DROP 0 THEN ;

\ ---------------------------------------------------------------------
\ Working memory
\ ---------------------------------------------------------------------

: _SPD-ALIGN  ( u -- u' ) 7 + -8 AND ;
: _SPD-FIELD  ( offset size "name" -- offset' )
    OVER CONSTANT + _SPD-ALIGN ;

\ The longest envelope of a post with no mentions, which SEND builds in
\ the runtime; one with mentions is built on the heap in its length.
AT-TEXT-POST-ENVELOPE-HEADER BSKY-TEXT-RECORD-TEXT-MAX + CONSTANT _SPD-PLAIN-MAX
\ A scratch for hashing a name with a DID, a description, or a target.
DID-LENGTH-MAX 256 + _SPD-PLAIN-MAX MAX CONSTANT _SPD-SCRATCH-U
\ The receipt: the record's URI, then its CID.
ATURI-LENGTH-MAX AT-CID-TEXT-LENGTH + CONSTANT _SPD-RECEIPT-CAP

 0 CONSTANT _SPR-CLOCK-XT        ( holds: xt( context -- epoch-ms status ) )
 8 CONSTANT _SPR-RECORDER-XT     ( holds: xt( owner context -- ) )
16
8 _SPD-FIELD _SPR-SPOOL
8 _SPD-FIELD _SPR-WORK
8 _SPD-FIELD _SPR-READ-ONLY
8 _SPD-FIELD _SPR-ACCOUNT
8 _SPD-FIELD _SPR-CLOCK-CONTEXT
8 _SPD-FIELD _SPR-RECORDER-CONTEXT
8 _SPD-FIELD _SPR-OWNER
8 _SPD-FIELD _SPR-STORE-STATUS
8 _SPD-FIELD _SPR-PHASE
8 _SPD-FIELD _SPR-BOUND          \ the dispatcher is bound to current records
8 _SPD-FIELD _SPR-WAIT-UNTIL
8 _SPD-FIELD _SPR-AT             \ the post's block, or 0
8 _SPD-FIELD _SPR-AT-U
8 _SPD-FIELD _SPR-LENT           \ the account lent the block's exchange
8 _SPD-FIELD _SPR-ENVELOPE-U
8 _SPD-FIELD _SPR-RECEIPT-U      \ the receipt's URI bytes
8 _SPD-FIELD _SPR-CORRELATION-U  \ and its CID's
8 _SPD-FIELD _SPR-FIN-REVISION
8 _SPD-FIELD _SPR-FIN-OUTCOME    \ SPDEST-D-DELIVERED or -UNCERTAIN
8 _SPD-FIELD _SPR-ENVELOPE-A     \ the envelope admitted: the runtime's, or one on the heap
8 _SPD-FIELD _SPR-LOOK           \ the lookup's block, or 0
8 _SPD-FIELD _SPR-LOOK-LENT      \ the account lent the lookup's exchange
8 _SPD-FIELD _SPR-LOOK-POST      \ the post whose mentions are looked up, or 0
8 _SPD-FIELD _SPR-LOOK-DEADLINE
8 _SPD-FIELD _SPR-LOOK-START     \ the mention in hand: its "@", its end
8 _SPD-FIELD _SPR-LOOK-END
8 _SPD-FIELD _SPR-LOOK-WAIT      \ no lookup starts before this time
8 _SPD-FIELD _SPR-WHY            \ why the post POST@ read failed, or -1
8 _SPD-FIELD _SPR-UNRESOLVED-U
RTAB-SIZE _SPD-FIELD _SPR-PENDING   \ posts waiting for their lookups
TID-CLOCK-SIZE _SPD-FIELD _SPR-TID-CLOCK
RID-SIZE _SPD-FIELD _SPR-ATTEMPT-ID   \ the attempt SEND answered
RID-SIZE _SPD-FIELD _SPR-IDEMPOTENCY
RID-SIZE _SPD-FIELD _SPR-ENDPOINT     \ the endpoint id SEND or TICK found
RID-SIZE _SPD-FIELD _SPR-SEAL
RID-SIZE _SPD-FIELD _SPR-FIN-ATTEMPT
RID-SIZE _SPD-FIELD _SPR-FIN-RESOURCE
RID-SIZE _SPD-FIELD _SPR-FIN-DIGEST
RID-SIZE _SPD-FIELD _SPR-ID-SCRATCH
RID-SIZE _SPD-FIELD _SPR-FOUND        \ the attempt POST@ found
STREAMS-OPCONN-SIZE _SPD-FIELD _SPR-CONNECTOR
STREAMS-OPCONN-SIZE _SPD-FIELD _SPR-INPUT
STREAMS-OPCONN-SIZE _SPD-FIELD _SPR-STORED
STREAMS-OPFLOW-SIZE _SPD-FIELD _SPR-FLOW
STREAMS-OPFLOW-SIZE _SPD-FIELD _SPR-STORED-FLOW
STREAMS-OPDISPATCH-SIZE _SPD-FIELD _SPR-DISPATCH
STREAMS-EXECUTION-POOL-SIZE _SPD-FIELD _SPR-POOL
STREAMS-HEAP-CELL-TEMPLATE-SIZE _SPD-FIELD _SPR-TEMPLATE
STREAMS-CONNECTOR-SIZE _SPD-FIELD _SPR-INPUT-SCON
STREAMS-SPOOL-REQUEST-SIZE _SPD-FIELD _SPR-REQUEST
STREAMS-SPOOL-RESULT-SIZE _SPD-FIELD _SPR-RESULT
STREAMS-OPATT-SIZE _SPD-FIELD _SPR-ATTEMPT
STREAMS-OPRECEIPT-SIZE _SPD-FIELD _SPR-RECEIPT-RECORD
GR-CURSOR-SIZE _SPD-FIELD _SPR-CURSOR
_SPD-PLAIN-MAX _SPD-FIELD _SPR-ENVELOPE
BSKY-TEXT-RECORD-WORKSPACE-SIZE _SPD-FIELD _SPR-RECORD-WS
AT-HANDLE-LENGTH-MAX 1+ _SPD-FIELD _SPR-UNRESOLVED
_SPD-RECEIPT-CAP _SPD-FIELD _SPR-RECEIPT
_SPD-SCRATCH-U _SPD-FIELD _SPR-SCRATCH
CONSTANT _SPD-RT-SIZE

: _SPR.SPOOL            ( rt -- a ) _SPR-SPOOL + ;
: _SPR.WORK             ( rt -- a ) _SPR-WORK + ;
: _SPR.READ-ONLY        ( rt -- a ) _SPR-READ-ONLY + ;
: _SPR.ACCOUNT          ( rt -- a ) _SPR-ACCOUNT + ;
: _SPR.CLOCK-XT         ( rt -- a ) _SPR-CLOCK-XT + ;
: _SPR.CLOCK-CONTEXT    ( rt -- a ) _SPR-CLOCK-CONTEXT + ;
: _SPR.RECORDER-XT      ( rt -- a ) _SPR-RECORDER-XT + ;
: _SPR.RECORDER-CONTEXT ( rt -- a ) _SPR-RECORDER-CONTEXT + ;
: _SPR.OWNER            ( rt -- a ) _SPR-OWNER + ;
: _SPR.STORE-STATUS     ( rt -- a ) _SPR-STORE-STATUS + ;
: _SPR.PHASE            ( rt -- a ) _SPR-PHASE + ;
: _SPR.BOUND            ( rt -- a ) _SPR-BOUND + ;
: _SPR.WAIT-UNTIL       ( rt -- a ) _SPR-WAIT-UNTIL + ;
: _SPR.AT               ( rt -- a ) _SPR-AT + ;
: _SPR.AT-U             ( rt -- a ) _SPR-AT-U + ;
: _SPR.LENT             ( rt -- a ) _SPR-LENT + ;
: _SPR.ENVELOPE-U       ( rt -- a ) _SPR-ENVELOPE-U + ;
: _SPR.RECEIPT-U        ( rt -- a ) _SPR-RECEIPT-U + ;
: _SPR.CORRELATION-U    ( rt -- a ) _SPR-CORRELATION-U + ;
: _SPR.FIN-REVISION     ( rt -- a ) _SPR-FIN-REVISION + ;
: _SPR.FIN-OUTCOME      ( rt -- a ) _SPR-FIN-OUTCOME + ;
: _SPR.ENVELOPE-A       ( rt -- a ) _SPR-ENVELOPE-A + ;
: _SPR.LOOK             ( rt -- a ) _SPR-LOOK + ;
: _SPR.LOOK-LENT        ( rt -- a ) _SPR-LOOK-LENT + ;
: _SPR.LOOK-POST        ( rt -- a ) _SPR-LOOK-POST + ;
: _SPR.LOOK-DEADLINE    ( rt -- a ) _SPR-LOOK-DEADLINE + ;
: _SPR.LOOK-START       ( rt -- a ) _SPR-LOOK-START + ;
: _SPR.LOOK-END         ( rt -- a ) _SPR-LOOK-END + ;
: _SPR.LOOK-WAIT        ( rt -- a ) _SPR-LOOK-WAIT + ;
: _SPR.WHY              ( rt -- a ) _SPR-WHY + ;
: _SPR.UNRESOLVED-U     ( rt -- a ) _SPR-UNRESOLVED-U + ;
: _SPR.PENDING          ( rt -- a ) _SPR-PENDING + ;
: _SPR.FOUND            ( rt -- rid ) _SPR-FOUND + ;
: _SPR.RECORD-WS        ( rt -- a ) _SPR-RECORD-WS + ;
: _SPR.UNRESOLVED       ( rt -- a ) _SPR-UNRESOLVED + ;
: _SPR.TID-CLOCK        ( rt -- a ) _SPR-TID-CLOCK + ;
: _SPR.ATTEMPT-ID       ( rt -- rid ) _SPR-ATTEMPT-ID + ;
: _SPR.IDEMPOTENCY      ( rt -- rid ) _SPR-IDEMPOTENCY + ;
: _SPR.ENDPOINT         ( rt -- rid ) _SPR-ENDPOINT + ;
: _SPR.SEAL             ( rt -- rid ) _SPR-SEAL + ;
: _SPR.FIN-ATTEMPT      ( rt -- rid ) _SPR-FIN-ATTEMPT + ;
: _SPR.FIN-RESOURCE     ( rt -- rid ) _SPR-FIN-RESOURCE + ;
: _SPR.FIN-DIGEST       ( rt -- rid ) _SPR-FIN-DIGEST + ;
: _SPR.ID-SCRATCH       ( rt -- rid ) _SPR-ID-SCRATCH + ;
: _SPR.CONNECTOR        ( rt -- a ) _SPR-CONNECTOR + ;
: _SPR.INPUT            ( rt -- a ) _SPR-INPUT + ;
: _SPR.STORED           ( rt -- a ) _SPR-STORED + ;
: _SPR.FLOW             ( rt -- a ) _SPR-FLOW + ;
: _SPR.STORED-FLOW      ( rt -- a ) _SPR-STORED-FLOW + ;
: _SPR.DISPATCH         ( rt -- a ) _SPR-DISPATCH + ;
: _SPR.POOL             ( rt -- a ) _SPR-POOL + ;
: _SPR.TEMPLATE         ( rt -- a ) _SPR-TEMPLATE + ;
: _SPR.INPUT-SCON       ( rt -- a ) _SPR-INPUT-SCON + ;
: _SPR.REQUEST          ( rt -- a ) _SPR-REQUEST + ;
: _SPR.RESULT           ( rt -- a ) _SPR-RESULT + ;
: _SPR.ATTEMPT          ( rt -- a ) _SPR-ATTEMPT + ;
: _SPR.RECEIPT-RECORD   ( rt -- a ) _SPR-RECEIPT-RECORD + ;
: _SPR.CURSOR           ( rt -- a ) _SPR-CURSOR + ;
: _SPR.ENVELOPE         ( rt -- a ) _SPR-ENVELOPE + ;
: _SPR.RECEIPT          ( rt -- a ) _SPR-RECEIPT + ;
: _SPR.SCRATCH          ( rt -- a ) _SPR-SCRATCH + ;

: _SPD-SPOOL  ( rt -- spool work ) DUP _SPR.SPOOL @ SWAP _SPR.WORK @ ;

\ ---------------------------------------------------------------------
\ Identities: the connectors, the flow, and an account's endpoint
\ ---------------------------------------------------------------------

CREATE _SPD-INPUT-ID RID-SIZE ALLOT
CREATE _SPD-INPUT-ENDPOINT RID-SIZE ALLOT
CREATE _SPD-FLOW-ID RID-SIZE ALLOT
CREATE _SPD-ROUTE-ID RID-SIZE ALLOT
CREATE _SPD-TRANSFORM-ID RID-SIZE ALLOT

: _SPD-IDS  ( -- )
    S" akashic.streams.documents" _SPD-INPUT-ID SHA3-256-HASH
    S" akashic.streams.documents.endpoint" _SPD-INPUT-ENDPOINT SHA3-256-HASH
    S" akashic.streams.bluesky.post.flow" _SPD-FLOW-ID SHA3-256-HASH
    S" akashic.streams.bluesky.post.route" _SPD-ROUTE-ID SHA3-256-HASH
    S" akashic.streams.bluesky.post.envelope" _SPD-TRANSFORM-ID SHA3-256-HASH ;
_SPD-IDS

: _SPD-ENDPOINT-NAME$  ( -- a u ) S" akashic.streams.bluesky.account:" ;

\ The endpoint an account's DID names, and its seal, the DID's digest,
\ into the runtime.
: _SPD-ENDPOINT!  ( did-a did-u rt -- )
    >R
    2DUP R@ _SPR.SEAL SHA3-256-HASH
    _SPD-ENDPOINT-NAME$ R@ _SPR.SCRATCH SWAP MOVE
    TUCK R@ _SPR.SCRATCH _SPD-ENDPOINT-NAME$ NIP + SWAP MOVE
    R@ _SPR.SCRATCH SWAP _SPD-ENDPOINT-NAME$ NIP +
    R> _SPR.ENDPOINT SHA3-256-HASH ;

\ ---------------------------------------------------------------------
\ The records: the documents' input, the connector, the flow
\ ---------------------------------------------------------------------

: _SPD-STORE-FAIL  ( spool-status rt -- status )
    _SPR.STORE-STATUS ! SPDEST-S-STORE ;

\ Fields both connectors declare.
: _SPD-CONNECTOR-COMMON  ( now-ms connector -- )
    >R
    R@ SOPCONN.CONFIGURED-MS !
    1 R@ SOPCONN.PROFILE !
    STREAMS-OPCONN-ENDPOINT-PINNED R@ SOPCONN.ENDPOINT-POLICY !
    STREAMS-OPCONN-CREDENTIAL-NONE R@ SOPCONN.CREDENTIAL-POLICY !
    _SPD-CONNECT-MS R@ SOPCONN.CONNECT-TIMEOUT-MS !
    _SPD-OPERATION-MS R@ SOPCONN.OPERATION-TIMEOUT-MS !
    _SPD-IDLE-MS R@ SOPCONN.IDLE-TIMEOUT-MS !
    STREAMS-OPCONN-LIFECYCLE-ACTIVE R@ SOPCONN.LIFECYCLE !
    1 R> SOPCONN.ENABLED ! ;

\ The documents a person sends: an input with no queue of its own.
: _SPD-INPUT-RECORD  ( now-ms rt -- )
    _SPR.INPUT >R
    R@ STREAMS-OPCONN-INIT DROP
    R@ _SPD-CONNECTOR-COMMON
    _SPD-INPUT-ID R@ SOPCONN.CONNECTOR-ID RID-COPY
    _SPD-INPUT-ENDPOINT R@ SOPCONN.ENDPOINT-ID RID-COPY
    _SPD-INPUT-ENDPOINT R@ SOPCONN.ENDPOINT-SEAL RID-COPY
    1 R@ SOPCONN.REVISION !
    STREAMS-OPCONN-DIRECTION-INGRESS R@ SOPCONN.DIRECTION !
    STREAMS-PROTOCOL-DOCUMENTS R@ SOPCONN.PROTOCOL !
    R> DROP ;

\ The account's posting connector, at REVISION, for the endpoint the
\ runtime holds.
: _SPD-CONNECTOR-RECORD  ( now-ms revision rt -- )
    DUP _SPR.CONNECTOR >R
    R@ STREAMS-OPCONN-INIT DROP
    ROT R@ _SPD-CONNECTOR-COMMON
    SWAP R@ SOPCONN.REVISION !
    SPDEST-DESTINATION-ID R@ SOPCONN.CONNECTOR-ID RID-COPY
    DUP _SPR.ENDPOINT R@ SOPCONN.ENDPOINT-ID RID-COPY
    _SPR.SEAL R@ SOPCONN.ENDPOINT-SEAL RID-COPY
    STREAMS-OPCONN-DIRECTION-EGRESS R@ SOPCONN.DIRECTION !
    STREAMS-PROTOCOL-ATPROTO R@ SOPCONN.PROTOCOL !
    AT-TEXT-POST-ENVELOPE-MAX R@ SOPCONN.PAYLOAD-BYTE-LIMIT !
    _SPD-RETRIES R@ SOPCONN.RETRY-LIMIT !
    STREAMS-OPCONN-RECEIPT-BOUNDED R@ SOPCONN.RECEIPT-POLICY !
    _SPD-RECEIPT-CAP R@ SOPCONN.RECEIPT-BYTE-LIMIT !
    STREAMS-OPCONN-IDEMPOTENCY-EXACT R@ SOPCONN.IDEMPOTENCY-POLICY !
    R> DROP ;

\ The flow from the documents to the account, at REVISION.
: _SPD-FLOW-RECORD  ( now-ms revision rt -- )
    DUP _SPR.FLOW >R
    R@ STREAMS-OPFLOW-INIT DROP
    SWAP R@ SOPFLOW.REVISION !
    SWAP R@ SOPFLOW.CONFIGURED-MS !
    _SPD-FLOW-ID R@ SOPFLOW.FLOW-ID RID-COPY
    _SPD-INPUT-ID R@ SOPFLOW.INPUT-CONNECTOR-ID RID-COPY
    DUP _SPR.INPUT SOPCONN.REVISION @ R@ SOPFLOW.INPUT-CONNECTOR-REVISION !
    SPDEST-DESTINATION-ID R@ SOPFLOW.OUTPUT-CONNECTOR-ID RID-COPY
    _SPR.CONNECTOR SOPCONN.REVISION @ R@ SOPFLOW.OUTPUT-CONNECTOR-REVISION !
    _SPD-ROUTE-ID R@ SOPFLOW.ROUTE-ID RID-COPY
    1 R@ SOPFLOW.ROUTE-REVISION !
    _SPD-TRANSFORM-ID R@ SOPFLOW.TRANSFORM-ID RID-COPY
    1 R@ SOPFLOW.TRANSFORM-REVISION !
    AT-TEXT-POST-ENVELOPE-MAX R@ SOPFLOW.PAYLOAD-BYTE-LIMIT !
    AT-TEXT-POST-ENVELOPE-MAX R@ SOPFLOW.OUTPUT-BYTE-LIMIT !
    1 R@ SOPFLOW.IN-FLIGHT-LIMIT !
    1 R@ SOPFLOW.TRANSFORM-STEP-LIMIT !
    _SPD-OPERATION-MS R@ SOPFLOW.TIMEOUT-MS !
    STREAMS-OPFLOW-BACKPRESSURE-REFUSE R@ SOPFLOW.BACKPRESSURE-POLICY !
    STREAMS-OPFLOW-FAILURE-REVIEW R@ SOPFLOW.FAILURE-POLICY !
    STREAMS-OPFLOW-RETRY-CONNECTOR-EXACT R@ SOPFLOW.RETRY-POLICY !
    STREAMS-OPFLOW-LIFECYCLE-ACTIVE R@ SOPFLOW.LIFECYCLE !
    1 R@ SOPFLOW.ENABLED !
    R> DROP ;

\ Whether a stored connector declares what this one does, whatever its
\ revision, its time and its description.
: _SPD-CONNECTOR-SAME?  ( stored desired -- flag )
    2DUP SOPCONN.ENDPOINT-ID SWAP SOPCONN.ENDPOINT-ID RID=
    2 PICK SOPCONN.ENDPOINT-SEAL 2 PICK SOPCONN.ENDPOINT-SEAL RID= AND
    >R
    2DUP SOPCONN.DIRECTION @ SWAP SOPCONN.DIRECTION @ =
    2 PICK SOPCONN.PROTOCOL @ 2 PICK SOPCONN.PROTOCOL @ = AND
    2 PICK SOPCONN.PAYLOAD-BYTE-LIMIT @
        2 PICK SOPCONN.PAYLOAD-BYTE-LIMIT @ = AND
    2 PICK SOPCONN.RETRY-LIMIT @ 2 PICK SOPCONN.RETRY-LIMIT @ = AND
    2 PICK SOPCONN.OPERATION-TIMEOUT-MS @
        2 PICK SOPCONN.OPERATION-TIMEOUT-MS @ = AND
    2 PICK SOPCONN.RECEIPT-BYTE-LIMIT @
        2 PICK SOPCONN.RECEIPT-BYTE-LIMIT @ = AND
    2 PICK SOPCONN.IDEMPOTENCY-POLICY @
        2 PICK SOPCONN.IDEMPOTENCY-POLICY @ = AND
    2 PICK SOPCONN.LIFECYCLE @ 2 PICK SOPCONN.LIFECYCLE @ = AND
    2 PICK SOPCONN.ENABLED @ 2 PICK SOPCONN.ENABLED @ = AND
    R> AND NIP NIP ;

: _SPD-FLOW-SAME?  ( stored desired -- flag )
    2DUP SOPFLOW.INPUT-CONNECTOR-REVISION @
        SWAP SOPFLOW.INPUT-CONNECTOR-REVISION @ =
    2 PICK SOPFLOW.OUTPUT-CONNECTOR-REVISION @
        2 PICK SOPFLOW.OUTPUT-CONNECTOR-REVISION @ = AND
    2 PICK SOPFLOW.OUTPUT-BYTE-LIMIT @
        2 PICK SOPFLOW.OUTPUT-BYTE-LIMIT @ = AND
    2 PICK SOPFLOW.TIMEOUT-MS @ 2 PICK SOPFLOW.TIMEOUT-MS @ = AND
    2 PICK SOPFLOW.RETRY-POLICY @ 2 PICK SOPFLOW.RETRY-POLICY @ = AND
    2 PICK SOPFLOW.LIFECYCLE @ 2 PICK SOPFLOW.LIFECYCLE @ = AND
    NIP NIP ;

\ The documents' input, put once.
: _SPD-INPUT-CURRENT  ( now-ms rt -- status )
    >R
    _SPD-INPUT-ID R@ _SPR.INPUT R@ _SPD-SPOOL STREAMS-SPOOL-CONNECTOR@
    DUP STREAMS-SPOOL-S-NOT-FOUND <> IF
        NIP DUP IF R> _SPD-STORE-FAIL EXIT THEN R> DROP EXIT
    THEN DROP
    R@ _SPD-INPUT-RECORD
    R@ _SPR.INPUT STREAMS-OPCONN-SEAL IF R> DROP SPDEST-S-INVALID EXIT THEN
    R@ _SPR.INPUT 0 0 R@ _SPD-SPOOL STREAMS-SPOOL-CONNECTOR-PUT
    ?DUP IF R> _SPD-STORE-FAIL EXIT THEN
    R> DROP SPDEST-S-OK ;

\ The posting connector for the endpoint the runtime holds: the stored
\ one when it declares the same, else its next revision, written with its
\ description (the label, and the account's DID as its endpoint); the
\ record as the store keeps it.
VARIABLE _SPC-DA
VARIABLE _SPC-DU
VARIABLE _SPC-NOW

: _SPD-CONNECTOR-CURRENT  ( rt -- status )
    >R
    SPDEST-DESTINATION-ID R@ _SPR.STORED R@ _SPD-SPOOL STREAMS-SPOOL-CONNECTOR@
    DUP STREAMS-SPOOL-S-NOT-FOUND = IF
        DROP 1
    ELSE
        ?DUP IF R> _SPD-STORE-FAIL EXIT THEN
        R@ _SPR.STORED SOPCONN.REVISION @ 1+
    THEN
    _SPC-NOW @ SWAP R@ _SPD-CONNECTOR-RECORD
    R@ _SPR.CONNECTOR SOPCONN.REVISION @ 1 > IF
        R@ _SPR.STORED R@ _SPR.CONNECTOR _SPD-CONNECTOR-SAME? IF
            R@ _SPR.STORED R@ _SPR.CONNECTOR STREAMS-OPCONN-SIZE MOVE
            R> DROP SPDEST-S-OK EXIT
        THEN
    THEN
    R@ _SPR.CONNECTOR STREAMS-OPCONN-SEAL IF R> DROP SPDEST-S-INVALID EXIT THEN
    SPDEST-LABEL$ _SPC-DA @ _SPC-DU @ R@ _SPR.SCRATCH
        STREAMS-OPCONN-DESCRIPTION!
    R@ _SPR.CONNECTOR R@ _SPR.SCRATCH
        SPDEST-LABEL$ NIP _SPC-DU @ STREAMS-OPCONN-DESCRIPTION-SIZE
        R@ _SPD-SPOOL STREAMS-SPOOL-CONNECTOR-PUT
    ?DUP IF R> _SPD-STORE-FAIL EXIT THEN
    SPDEST-DESTINATION-ID R@ _SPR.CONNECTOR R@ _SPD-SPOOL STREAMS-SPOOL-CONNECTOR@
    ?DUP IF R> _SPD-STORE-FAIL EXIT THEN
    R> DROP SPDEST-S-OK ;

\ The flow, the stored one when it declares the same, else its next
\ revision.
: _SPD-FLOW-CURRENT  ( rt -- status )
    >R
    _SPD-FLOW-ID R@ _SPR.STORED-FLOW R@ _SPD-SPOOL STREAMS-SPOOL-FLOW@
    DUP STREAMS-SPOOL-S-NOT-FOUND = IF
        DROP 1
    ELSE
        ?DUP IF R> _SPD-STORE-FAIL EXIT THEN
        R@ _SPR.STORED-FLOW SOPFLOW.REVISION @ 1+
    THEN
    _SPC-NOW @ SWAP R@ _SPD-FLOW-RECORD
    R@ _SPR.FLOW SOPFLOW.REVISION @ 1 > IF
        R@ _SPR.STORED-FLOW R@ _SPR.FLOW _SPD-FLOW-SAME? IF
            R@ _SPR.STORED-FLOW R@ _SPR.FLOW STREAMS-OPFLOW-SIZE MOVE
            R> DROP SPDEST-S-OK EXIT
        THEN
    THEN
    R@ _SPR.FLOW STREAMS-OPFLOW-SEAL IF R> DROP SPDEST-S-INVALID EXIT THEN
    R@ _SPR.FLOW R@ _SPD-SPOOL STREAMS-SPOOL-FLOW-PUT
    ?DUP IF R> _SPD-STORE-FAIL EXIT THEN
    R> DROP SPDEST-S-OK ;

\ ---------------------------------------------------------------------
\ The dispatcher, its cells, and the receipt it keeps
\ ---------------------------------------------------------------------

\ A post's block on the heap: the exchange the account lends its session
\ to, the createRecord owner over it with its result, the post connector,
\ the createRecord target, the codec's workspace, the response arena, and
\ after them the request arena and the record's body, sized for the post.
0
AT-XRPC-EXCHANGE-SIZE _SPD-FIELD _SPA-EXCHANGE
AT-CREATE-RECORD-SIZE _SPD-FIELD _SPA-CREATE
AT-CREATE-RECORD-RESULT-SIZE _SPD-FIELD _SPA-RESULT
AT-TEXT-POST-CONNECTOR-SIZE _SPD-FIELD _SPA-POST
HTARGET-SIZE _SPD-FIELD _SPA-TARGET
AT-CREATE-RECORD-CODEC-WORKSPACE-SIZE _SPD-FIELD _SPA-WORKSPACE
_SPD-RECEIPT-CAP _SPD-FIELD _SPA-RESULT-BYTES
JOSE-JSON-MAX-DOCUMENT-BYTES _SPD-FIELD _SPA-RESPONSE
8 _SPD-FIELD _SPA-BODY-CAP
8 _SPD-FIELD _SPA-REQUEST-CAP
CONSTANT _SPA-FIXED

: _SPA.EXCHANGE     ( block -- a ) _SPA-EXCHANGE + ;
: _SPA.CREATE       ( block -- a ) _SPA-CREATE + ;
: _SPA.RESULT       ( block -- a ) _SPA-RESULT + ;
: _SPA.POST         ( block -- a ) _SPA-POST + ;
: _SPA.TARGET       ( block -- a ) _SPA-TARGET + ;
: _SPA.WORKSPACE    ( block -- a ) _SPA-WORKSPACE + ;
: _SPA.RESULT-BYTES ( block -- a ) _SPA-RESULT-BYTES + ;
: _SPA.RESPONSE     ( block -- a ) _SPA-RESPONSE + ;
: _SPA.BODY-CAP     ( block -- a ) _SPA-BODY-CAP + ;
: _SPA.REQUEST-CAP  ( block -- a ) _SPA-REQUEST-CAP + ;
: _SPA.REQUEST      ( block -- a ) _SPA-FIXED + ;
: _SPA.BODY         ( block -- a )
    DUP _SPA.REQUEST-CAP @ _SPD-ALIGN _SPA-FIXED + + ;

\ The most a createRecord body for an envelope of PAYLOAD-U bytes takes:
\ its record's largest encoding, the text and the mention list sharing
\ what follows the header, within the most the codec takes, in the codec's
\ frame.
: _SPD-BODY-CAP  ( payload-u -- bytes )
    AT-TEXT-POST-ENVELOPE-HEADER - 0 MAX
    DUP BSKY-TEXT-RECORD-TEXT-MAX MIN BSKY-TEXT-RECORD-MAX
    SWAP BSKY-TEXT-RECORD-MENTIONS-MAX +
    JOSE-JSON-MAX-DOCUMENT-BYTES MIN
    AT-CREATE-RECORD-BODY-MAX JOSE-JSON-MAX-DOCUMENT-BYTES - + ;

: _SPD-AT-NEW  ( payload-u rt -- status )
    >R
    _SPD-BODY-CAP DUP AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN +
    2DUP _SPD-ALIGN SWAP _SPD-ALIGN + _SPA-FIXED +
    DUP ALLOCATE IF 2DROP 2DROP R> DROP SPDEST-S-NOMEM EXIT THEN
    2DUP SWAP 0 FILL
    SWAP R@ _SPR.AT-U !
    DUP R@ _SPR.AT !
    TUCK _SPA.REQUEST-CAP !
    _SPA.BODY-CAP !
    0 R@ _SPR.LENT !
    R> DROP SPDEST-S-OK ;

\ Give the session back, then wipe and free the block.  False while the
\ exchange is still held.
: _SPD-AT-DONE  ( rt -- done? )
    >R
    R@ _SPR.AT @ 0= IF R> DROP -1 EXIT THEN
    R@ _SPR.LENT @ IF
        R@ _SPR.AT @ _SPA.EXCHANGE R@ _SPR.ACCOUNT @ ATAS-RETURN
        ATACCT-S-BUSY = IF R> DROP 0 EXIT THEN
        0 R@ _SPR.LENT !
    THEN
    R@ _SPR.AT @ DUP R@ _SPR.AT-U @ 0 FILL FREE
    0 R@ _SPR.AT ! 0 R@ _SPR.AT-U !
    R> DROP -1 ;

\ The receipt the source streams to the outbox: the URI, then the CID.
: _SPD-RECEIPT-SOURCE  ( offset destination requested-u rt -- actual-u status )
    >R
    2 PICK OVER + R@ _SPR.RECEIPT-U @ R@ _SPR.CORRELATION-U @ + > IF
        2DROP DROP R> DROP 0 PERSIST-S-CORRUPT EXIT
    THEN
    ROT R> _SPR.RECEIPT + -ROT
    DUP >R MOVE R> PERSIST-S-OK ;

\ The dispatcher's receipt hook: the connector's URI and CID.
: _SPD-RECEIPT  ( completion rt -- status )
    >R
    R@ _SPR.AT @ 0= IF DROP R> DROP -1 EXIT THEN
    R@ _SPR.AT @ _SPA.POST AT-TEXT-POST-CONNECTOR-URI@
    IF 2DROP DROP R> DROP -1 EXIT THEN
    DUP ATURI-LENGTH-MAX > OVER 0= OR IF 2DROP DROP R> DROP -1 EXIT THEN
    DUP R@ _SPR.RECEIPT-U !
    R@ _SPR.RECEIPT SWAP MOVE
    R@ _SPR.AT @ _SPA.POST AT-TEXT-POST-CONNECTOR-CID@
    IF 2DROP DROP R> DROP -1 EXIT THEN
    DUP AT-CID-TEXT-LENGTH > IF 2DROP DROP R> DROP -1 EXIT THEN
    DUP R@ _SPR.CORRELATION-U !
    R@ _SPR.RECEIPT R@ _SPR.RECEIPT-U @ + SWAP MOVE
    R@ _SPR.RECEIPT-U @ OVER SPOOLCOMP.REMOTE-RECEIPT-U !
    R@ _SPR.CORRELATION-U @ OVER SPOOLCOMP.REMOTE-CORRELATION-U !
    ['] _SPD-RECEIPT-SOURCE OVER SPOOLCOMP.SOURCE-XT !
    R@ OVER SPOOLCOMP.SOURCE-CONTEXT !
    R@ _SPR.RECEIPT R@ _SPR.RECEIPT-U @ R@ _SPR.CORRELATION-U @ +
        ROT SPOOLCOMP.REMOTE-DIGEST SHA3-256-HASH
    R> DROP 0 ;

\ A cell's ingress is never transformed: the outbox stages its egress.
: _SPD-TRANSFORM  ( ingress-event output-carrier context result -- )
    >R 2DROP DROP
    STREAMS-TRANSFORM-COMPLETION-FAILED R@ STRR.COMPLETION !
    0 R@ STRR.OUTPUT-U ! 0 R@ STRR.DETAIL ! -1 R> STRR.ERROR ! ;

\ The pool's cells, made from the template for the post in hand.
: _SPD-MAKE  ( request ingress egress rt -- flow status )
    >R ROT DROP
    R@ _SPR.AT @ 0= IF 2DROP R> DROP 0 STREAMS-FLOW-S-NOMEM EXIT THEN
    R> _SPR.TEMPLATE STREAMS-HEAP-CELL-MAKE ;

: _SPD-DISPOSE  ( flow rt -- error ) DROP STREAMS-HEAP-CELL-DISPOSE ;

\ Bind the dispatcher to the records in hand.
: _SPD-BIND  ( rt -- status )
    >R
    R@ _SPR.DISPATCH STREAMS-OPDISPATCH-INIT DROP
    R@ _SPD-SPOOL R@ _SPR.POOL R@ _SPR.FLOW R@ _SPR.CONNECTOR
        STREAMS-MEDIA-BSKY-POST R@ _SPR.DISPATCH STREAMS-OPDISPATCH-BIND
    IF R> DROP SPDEST-S-INVALID EXIT THEN
    ['] _SPD-RECEIPT R@ R@ _SPR.DISPATCH STREAMS-OPDISPATCH-RECEIPT!
    IF R> DROP SPDEST-S-INVALID EXIT THEN
    R@ _SPR.FLOW SOPFLOW.REVISION @ R@ _SPR.TEMPLATE SHCT.REVISION !
    -1 R@ _SPR.BOUND !
    R> DROP SPDEST-S-OK ;

\ The records for the account whose DID is DID-A DID-U, and the
\ dispatcher bound to them; nothing to do when they are current.
: _SPD-CONFIGURE  ( did-a did-u now-ms rt -- status )
    >R _SPC-NOW ! _SPC-DU ! _SPC-DA !
    _SPC-DU @ 0= _SPC-DU @ DID-LENGTH-MAX > OR IF
        R> DROP SPDEST-S-SIGNED-OUT EXIT
    THEN
    _SPC-DA @ _SPC-DU @ R@ _SPD-ENDPOINT!
    R@ _SPR.BOUND @ IF
        R@ _SPR.CONNECTOR SOPCONN.ENDPOINT-ID R@ _SPR.ENDPOINT RID= IF
            R> DROP SPDEST-S-OK EXIT
        THEN
    THEN
    R@ _SPR.PHASE @ _SPD-P-IDLE <> IF R> DROP SPDEST-S-STATE EXIT THEN
    R@ _SPR.READ-ONLY @ IF R> DROP SPDEST-S-READ-ONLY EXIT THEN
    0 R@ _SPR.BOUND !
    _SPC-NOW @ R@ _SPD-INPUT-CURRENT ?DUP IF R> DROP EXIT THEN
    R@ _SPD-CONNECTOR-CURRENT ?DUP IF R> DROP EXIT THEN
    R@ _SPD-FLOW-CURRENT ?DUP IF R> DROP EXIT THEN
    R> _SPD-BIND ;

\ ---------------------------------------------------------------------
\ Opening and closing
\ ---------------------------------------------------------------------

VARIABLE _SPO-O
VARIABLE _SPO-RT

\ SPDEST-OPEN ( spool work read-only? account clock-xt clock-context
\   recorder-xt recorder-context owner -- status )
\   Open on Streams' store, SPOOL and WORK, a folder only to read when
\   READ-ONLY?: posts go out as the account the account service ACCOUNT
\   lends; CLOCK-XT ( context -- epoch-ms status ) reads the wall clock,
\   and RECORDER-XT ( owner context -- ) hears of each finished post.
: SPDEST-OPEN
    DUP SPDEST-VALID? 0= IF
        2DROP 2DROP 2DROP 2DROP DROP SPDEST-S-INVALID EXIT
    THEN
    DUP _SPD-RT IF 2DROP 2DROP 2DROP 2DROP DROP SPDEST-S-STATE EXIT THEN
    _SPO-O !
    _SPD-RT-SIZE ALLOCATE IF
        DROP 2DROP 2DROP 2DROP 2DROP SPDEST-S-NOMEM EXIT
    THEN
    DUP _SPO-RT ! DUP _SPD-RT-SIZE 0 FILL
    >R
    R@ _SPR.RECORDER-CONTEXT ! R@ _SPR.RECORDER-XT !
    R@ _SPR.CLOCK-CONTEXT ! R@ _SPR.CLOCK-XT !
    R@ _SPR.ACCOUNT !
    0<> R@ _SPR.READ-ONLY !
    R@ _SPR.WORK ! R@ _SPR.SPOOL !
    _SPO-O @ R@ _SPR.OWNER !
    \ A record key's clock, its id drawn at random.
    R@ _SPR.ID-SCRATCH 2 RNG-BYTES
    R@ _SPR.ID-SCRATCH C@ R@ _SPR.ID-SCRATCH 1+ C@ 8 LSHIFT OR 1023 AND
        R@ _SPR.TID-CLOCK TID-CLOCK-INIT DROP
    \ The cells' input: the documents a person sends.
    R@ _SPR.INPUT-SCON STREAMS-CONNECTOR-INIT DROP
    _SPD-INPUT-ID R@ _SPR.INPUT-SCON SCON.ID RID-COPY
    _SPD-INPUT-ENDPOINT R@ _SPR.INPUT-SCON SCON.ENDPOINT-ID RID-COPY
    1 R@ _SPR.INPUT-SCON SCON.REVISION !
    STREAMS-CONNECTOR-DIRECTION-INPUT R@ _SPR.INPUT-SCON SCON.DIRECTION !
    STREAMS-PROTOCOL-DOCUMENTS R@ _SPR.INPUT-SCON SCON.PROTOCOL !
    R@ _SPR.INPUT-SCON STREAMS-CONNECTOR-SEAL DROP
    \ The template each post's cell is made from.
    R@ _SPR.TEMPLATE STREAMS-HEAP-CELL-TEMPLATE-INIT
    R@ _SPR.INPUT-SCON R@ _SPR.TEMPLATE SHCT.INPUT-CONNECTOR !
    ['] _SPD-TRANSFORM R@ _SPR.TEMPLATE SHCT.TRANSFORM-XT !
    _SPD-OPERATION-MS R@ _SPR.TEMPLATE SHCT.TIMEOUT-MS !
    STREAMS-MEDIA-BSKY-POST R@ _SPR.TEMPLATE SHCT.OUTPUT-MEDIA !
    AT-TEXT-POST-ENVELOPE-MAX R@ _SPR.TEMPLATE SHCT.MAX-EGRESS !
    _SPD-FLOW-ID R@ _SPR.TEMPLATE SHCT.FLOW-ID RID-COPY
    ['] _SPD-MAKE ['] _SPD-DISPOSE
        ['] STREAMS-HEAP-CELL-ALLOC ['] STREAMS-HEAP-CELL-FREE R@
        R@ _SPR.POOL STREAMS-EXECUTION-POOL-INIT DROP
    R@ _SPR.DISPATCH STREAMS-OPDISPATCH-INIT DROP
    _SPD-P-IDLE R@ _SPR.PHASE !
    R> _SPO-O @ _SPD-RT-O + !
    SPDEST-S-OK ;

\ ---------------------------------------------------------------------
\ What the outbox holds of a post
\ ---------------------------------------------------------------------

\ Eight little-endian bytes.
: _SPD-LE64!  ( value address -- )
    8 0 DO OVER 255 AND OVER I + C! SWAP 8 RSHIFT SWAP LOOP 2DROP ;
: _SPD-LE64@  ( address -- value )
    0 SWAP 8 0 DO DUP 7 I - + C@ ROT 8 LSHIFT OR SWAP LOOP DROP ;

\ How an attempt goes, as the owner tells it.
: _SPD-STATE>D  ( attempt -- d )
    DUP SOPATT.STATE @
    DUP STREAMS-OPATT-STATE-ACCEPTED = IF 2DROP SPDEST-D-QUEUED EXIT THEN
    STREAMS-OPATT-STATE-ACTIVE = IF DROP SPDEST-D-SENDING EXIT THEN
    SOPATT.EFFECT @
    DUP STREAMS-OPATT-EFFECT-APPLIED = IF DROP SPDEST-D-DELIVERED EXIT THEN
    STREAMS-OPATT-EFFECT-UNCERTAIN = IF SPDEST-D-UNCERTAIN ELSE SPDEST-D-FAILED THEN ;

: _SPD-ENVELOPE-SOURCE  ( offset destination requested-u rt -- actual-u status )
    >R
    2 PICK OVER + R@ _SPR.ENVELOPE-U @ > IF
        2DROP DROP R> DROP 0 PERSIST-S-CORRUPT EXIT
    THEN
    ROT R> _SPR.ENVELOPE-A @ + -ROT
    DUP >R MOVE R> PERSIST-S-OK ;

\ The envelope an attempt carries, read back onto the heap in its length.
VARIABLE _SPF-BUF
VARIABLE _SPF-U
: _SPD-ENVELOPE-SINK  ( offset payload-a payload-u rt -- status )
    DROP
    2 PICK OVER + _SPF-U @ > IF 2DROP DROP PERSIST-S-CORRUPT EXIT THEN
    ROT _SPF-BUF @ + SWAP MOVE PERSIST-S-OK ;

: _SPD-ENVELOPE-READ-FREE  ( -- )
    _SPF-BUF @ ?DUP IF DUP _SPF-U @ 0 FILL FREE THEN 0 _SPF-BUF ! 0 _SPF-U ! ;

: _SPD-RECEIPT-SINK  ( offset payload-a payload-u rt -- status )
    >R
    2 PICK OVER + _SPD-RECEIPT-CAP > IF
        2DROP DROP R> DROP PERSIST-S-CORRUPT EXIT
    THEN
    ROT R> _SPR.RECEIPT + SWAP MOVE PERSIST-S-OK ;

\ The receipt the outbox keeps for the attempt in the runtime's scratch,
\ into the receipt buffer; lengths of 0 when it keeps none.
: _SPD-RECEIPT-READ  ( rt -- status )
    >R
    0 R@ _SPR.RECEIPT-U ! 0 R@ _SPR.CORRELATION-U !
    R@ _SPR.ATTEMPT SOPATT.ATTEMPT-ID R@ _SPR.RECEIPT-RECORD
        R@ _SPD-SPOOL STREAMS-SPOOL-RECEIPT@
    DUP STREAMS-SPOOL-S-NOT-FOUND = IF DROP R> DROP SPDEST-S-OK EXIT THEN
    ?DUP IF R> _SPD-STORE-FAIL EXIT THEN
    R@ _SPR.RECEIPT-RECORD SOPRECEIPT.REMOTE-RECEIPT-U @
    R@ _SPR.RECEIPT-RECORD SOPRECEIPT.REMOTE-CORRELATION-U @
    2DUP + _SPD-RECEIPT-CAP > IF 2DROP R> DROP SPDEST-S-OK EXIT THEN
    R@ _SPR.CORRELATION-U ! R@ _SPR.RECEIPT-U !
    R@ _SPR.RECEIPT-U @ R@ _SPR.CORRELATION-U @ + 0= IF
        R> DROP SPDEST-S-OK EXIT
    THEN
    R@ _SPR.ATTEMPT SOPATT.ATTEMPT-ID ['] _SPD-RECEIPT-SINK R@
        R@ _SPD-SPOOL STREAMS-SPOOL-RECEIPT-STREAM
    ?DUP IF
        0 R@ _SPR.RECEIPT-U ! 0 R@ _SPR.CORRELATION-U !
        R> _SPD-STORE-FAIL EXIT
    THEN
    R> DROP SPDEST-S-OK ;

\ The finished attempt in the runtime's scratch, for the recorder: its
\ version, back from its envelope, its outcome and its receipt.
: _SPD-FINISHED!  ( rt -- status )
    >R
    R@ _SPR.ATTEMPT SOPATT.ATTEMPT-ID R@ _SPR.FIN-ATTEMPT RID-COPY
    R@ _SPR.ATTEMPT SOPATT.ORIGIN-ID R@ _SPR.FIN-RESOURCE RID-COPY
    R@ _SPR.ATTEMPT SOPATT.CORRELATION-ID _SPD-LE64@ R@ _SPR.FIN-REVISION !
    R@ _SPR.ATTEMPT SOPATT.PAYLOAD-U @
    DUP AT-TEXT-POST-ENVELOPE-HEADER < OVER AT-TEXT-POST-ENVELOPE-MAX > OR IF
        DROP STREAMS-SPOOL-S-CORRUPT R> _SPD-STORE-FAIL EXIT
    THEN
    DUP _SPF-U ! ALLOCATE IF DROP 0 _SPF-U ! R> DROP SPDEST-S-NOMEM EXIT THEN
    _SPF-BUF !
    R@ _SPR.ATTEMPT SOPATT.ATTEMPT-ID ['] _SPD-ENVELOPE-SINK R@
        R@ _SPD-SPOOL STREAMS-SPOOL-PAYLOAD-STREAM
    ?DUP IF _SPD-ENVELOPE-READ-FREE R> _SPD-STORE-FAIL EXIT THEN
    _SPF-BUF @ _SPF-U @ AT-TEXT-POST-ENVELOPE-PARTS IF
        2DROP 2DROP 2DROP _SPD-ENVELOPE-READ-FREE
        STREAMS-SPOOL-S-CORRUPT R> _SPD-STORE-FAIL EXIT
    THEN
    R@ _SPR.FIN-DIGEST SHA3-256-HASH 2DROP 2DROP
    _SPD-ENVELOPE-READ-FREE
    R@ _SPR.FIN-DIGEST 24
    R@ _SPR.ATTEMPT SOPATT.CORRELATION-ID 8 + 24 COMPARE IF
        STREAMS-SPOOL-S-CORRUPT R> _SPD-STORE-FAIL EXIT
    THEN
    R@ _SPD-RECEIPT-READ ?DUP IF R> DROP EXIT THEN
    \ Delivered with a receipt, failed, or whether it arrived is not known.
    R@ _SPR.ATTEMPT _SPD-STATE>D DUP SPDEST-D-FAILED = IF
        0 R@ _SPR.RECEIPT-U ! 0 R@ _SPR.CORRELATION-U !
    ELSE
        SPDEST-D-DELIVERED = R@ _SPR.RECEIPT-U @ 0> AND IF
            SPDEST-D-DELIVERED
        ELSE
            0 R@ _SPR.RECEIPT-U ! 0 R@ _SPR.CORRELATION-U !
            SPDEST-D-UNCERTAIN
        THEN
    THEN R@ _SPR.FIN-OUTCOME !
    R> DROP SPDEST-S-OK ;

\ Tell the recorder of the finished attempt in the runtime's scratch,
\ when it reached a terminal outcome (delivered, uncertain or failed).
: _SPD-HEARD  ( rt -- status )
    >R
    R@ _SPR.ATTEMPT _SPD-STATE>D
    DUP SPDEST-D-DELIVERED =
    OVER SPDEST-D-UNCERTAIN = OR
    SWAP SPDEST-D-FAILED = OR 0= IF
        R> DROP SPDEST-S-OK EXIT
    THEN
    R@ _SPD-FINISHED! ?DUP IF R> DROP EXIT THEN
    R@ _SPR.RECORDER-XT @ ?DUP IF
        R@ _SPR.OWNER @ R@ _SPR.RECORDER-CONTEXT @ ROT EXECUTE
    THEN
    R> DROP SPDEST-S-OK ;

\ ---------------------------------------------------------------------
\ Sending
\ ---------------------------------------------------------------------

VARIABLE _SPS-TA
VARIABLE _SPS-TU
VARIABLE _SPS-RES
VARIABLE _SPS-REV
VARIABLE _SPS-DIG
VARIABLE _SPS-NOW

\ The version's key: the account's endpoint, the resource, the domain
\ revision and the content digest.
: _SPD-IDEMPOTENCY!  ( rt -- )
    >R
    R@ _SPR.ENDPOINT R@ _SPR.SCRATCH RID-COPY
    _SPS-RES @ R@ _SPR.SCRATCH 32 + RID-COPY
    _SPS-REV @ R@ _SPR.SCRATCH 64 + _SPD-LE64!
    _SPS-DIG @ R@ _SPR.SCRATCH 72 + RID-COPY
    R@ _SPR.SCRATCH 104 R> _SPR.IDEMPOTENCY SHA3-256-HASH ;

\ The attempt the outbox holds for the version: -1 when it holds none,
\ else the version is answered, sent again when that is allowed.
: _SPD-ADMITTED  ( rt -- status | -1 )
    >R
    SPDEST-DESTINATION-ID R@ _SPR.IDEMPOTENCY R@ _SPR.ATTEMPT
        R@ _SPD-SPOOL STREAMS-SPOOL-ADMITTED@
    DUP STREAMS-SPOOL-S-NOT-FOUND = IF DROP R> DROP -1 EXIT THEN
    ?DUP IF R> _SPD-STORE-FAIL EXIT THEN
    R@ _SPR.ATTEMPT SOPATT.ATTEMPT-ID R@ _SPR.ATTEMPT-ID RID-COPY
    R@ _SPR.ATTEMPT SOPATT.STATE @
    DUP STREAMS-OPATT-STATE-FAILED-BEFORE =
    SWAP STREAMS-OPATT-STATE-INDETERMINATE = OR 0= IF
        R@ _SPR.ATTEMPT _SPD-STATE>D SPDEST-D-FAILED = IF
            R> DROP SPDEST-S-SPENT EXIT
        THEN
        R> DROP SPDEST-S-OK EXIT
    THEN
    \ It failed, or whether it arrived is not known: the same bytes again.
    R@ _SPR.ATTEMPT-ID R@ _SPR.ATTEMPT SOPATT.RECORD-REVISION @ _SPS-NOW @
        R@ _SPR.ATTEMPT R@ _SPD-SPOOL STREAMS-SPOOL-REQUEUE-SAFE
    DUP STREAMS-SPOOL-S-CONFLICT = OVER STREAMS-SPOOL-S-STALE = OR IF
        DROP R> DROP SPDEST-S-SPENT EXIT
    THEN
    ?DUP IF R> _SPD-STORE-FAIL EXIT THEN
    0 R@ _SPR.WAIT-UNTIL !
    R> DROP SPDEST-S-OK ;

\ A new post: its envelope, minted now, admitted to the outbox.
VARIABLE _SPQ      \ the request
VARIABLE _SPQ-RT

: _SPD-REQUEST!  ( -- )
    _SPQ-RT @ _SPR.REQUEST DUP _SPQ ! STREAMS-SPOOL-REQUEST-INIT DROP
    ['] _SPD-ENVELOPE-SOURCE _SPQ @ SPOOLREQ.SOURCE-XT !
    _SPQ-RT @ _SPQ @ SPOOLREQ.SOURCE-CONTEXT !
    _SPQ-RT @ _SPR.ENVELOPE-U @ _SPQ @ SPOOLREQ.PAYLOAD-U !
    _SPQ-RT @ _SPR.CONNECTOR SOPCONN.REVISION @
        _SPQ @ SPOOLREQ.CONNECTOR-REVISION !
    _SPQ-RT @ _SPR.FLOW SOPFLOW.REVISION @ _SPQ @ SPOOLREQ.FLOW-REVISION !
    STREAMS-PROTOCOL-ATPROTO _SPQ @ SPOOLREQ.PROTOCOL !
    _SPQ-RT @ _SPR.CONNECTOR SOPCONN.PROFILE @ _SPQ @ SPOOLREQ.PROFILE !
    STREAMS-MEDIA-BSKY-POST _SPQ @ SPOOLREQ.MEDIA !
    _SPS-NOW @ _SPQ @ SPOOLREQ.RECEIVED-MS !
    _SPS-NOW @ _SPQ @ SPOOLREQ.ACCEPTED-MS !
    STREAMS-OPATT-IDEMPOTENCY-EXACT _SPQ @ SPOOLREQ.IDEMPOTENCY-POLICY !
    \ The event: the version's key with the post's record key.
    _SPQ-RT @ _SPR.IDEMPOTENCY _SPQ-RT @ _SPR.SCRATCH RID-COPY
    _SPQ-RT @ _SPR.ID-SCRATCH _SPQ-RT @ _SPR.SCRATCH 32 + TID-LENGTH MOVE
    _SPQ-RT @ _SPR.SCRATCH 32 TID-LENGTH + _SPQ @ SPOOLREQ.EVENT-ID
        SHA3-256-HASH
    SPDEST-DESTINATION-ID _SPQ @ SPOOLREQ.CONNECTOR-ID RID-COPY
    _SPD-FLOW-ID _SPQ @ SPOOLREQ.FLOW-ID RID-COPY
    _SPS-REV @ _SPQ @ SPOOLREQ.CORRELATION-ID _SPD-LE64!
    _SPS-DIG @ _SPQ @ SPOOLREQ.CORRELATION-ID 8 + 24 MOVE
    _SPQ-RT @ _SPR.IDEMPOTENCY _SPQ @ SPOOLREQ.IDEMPOTENCY-ID RID-COPY
    _SPS-RES @ _SPQ @ SPOOLREQ.ORIGIN-ID RID-COPY
    _SPQ-RT @ _SPR.CONNECTOR SOPCONN.ENDPOINT-ID
        _SPQ @ SPOOLREQ.DESTINATION-ID RID-COPY
    _SPQ-RT @ _SPR.CONNECTOR SOPCONN.ENDPOINT-SEAL
        _SPQ @ SPOOLREQ.ENDPOINT-SEAL RID-COPY
    _SPQ-RT @ _SPR.ENVELOPE-A @ _SPQ-RT @ _SPR.ENVELOPE-U @
        _SPQ @ SPOOLREQ.PAYLOAD-DIGEST SHA3-256-HASH ;

\ The envelope at ENVELOPE-A, ENVELOPE-U bytes, admitted to the outbox as
\ the version _SPS- names, under the key IDEMPOTENCY and the record key
\ ID-SCRATCH.
: _SPD-ADMIT-ENVELOPE  ( rt -- status )
    >R
    R@ _SPQ-RT ! _SPD-REQUEST!
    R@ _SPR.REQUEST STREAMS-SPOOL-REQUEST-VALID? 0= IF
        R> DROP SPDEST-S-INVALID EXIT
    THEN
    R@ _SPR.REQUEST R@ _SPR.RESULT R@ _SPD-SPOOL STREAMS-SPOOL-ADMIT
    ?DUP IF R> _SPD-STORE-FAIL EXIT THEN
    R@ _SPR.RESULT SPOOLRESULT.ATTEMPT-ID R@ _SPR.ATTEMPT-ID RID-COPY
    0 R@ _SPR.WAIT-UNTIL !
    R> DROP SPDEST-S-OK ;

\ When a new post is made, and its record key, minted now into ID-SCRATCH.
: _SPD-MINT  ( rt -- created-ms status )
    >R
    R@ _SPR.CLOCK-CONTEXT @ R@ _SPR.CLOCK-XT @ EXECUTE IF
        R> DROP SPDEST-S-INVALID EXIT
    THEN
    DUP R@ _SPR.ID-SCRATCH TID-LENGTH R@ _SPR.TID-CLOCK TID-CLOCK-NEXT-MS
    IF R> DROP SPDEST-S-INVALID EXIT THEN
    R> DROP SPDEST-S-OK ;

\ A new post with no mentions: its envelope, in the runtime, admitted.
: _SPD-ADMIT  ( rt -- status )
    >R
    R@ _SPD-MINT ?DUP IF NIP R> DROP EXIT THEN
    R@ _SPR.ID-SCRATCH 0 0 _SPS-TA @ _SPS-TU @
        R@ _SPR.ENVELOPE _SPD-PLAIN-MAX AT-TEXT-POST-ENVELOPE!
    IF DROP R> DROP SPDEST-S-LIMIT EXIT THEN
    R@ _SPR.ENVELOPE-U ! R@ _SPR.ENVELOPE R@ _SPR.ENVELOPE-A !
    R> _SPD-ADMIT-ENVELOPE ;

\ ---------------------------------------------------------------------
\ Posts whose mentions are looked up
\ ---------------------------------------------------------------------
\ A post here waits in memory, on the heap: its version and text, when it
\ was made and its record key, minted as it was sent, the endpoint of the
\ account it was sent as, the DIDs its mentions resolved to so far, as
\ the record's mention list holds them, and, when it failed, why and the
\ handle.

0 CONSTANT _SPP-WAITING
1 CONSTANT _SPP-LOOKING
2 CONSTANT _SPP-FAILED

  0 CONSTANT _SPP-KEY
 32 CONSTANT _SPP-RESOURCE
 64 CONSTANT _SPP-REVISION
 72 CONSTANT _SPP-DIGEST
104 CONSTANT _SPP-CREATED
112 CONSTANT _SPP-RKEY
128 CONSTANT _SPP-ENDPOINT
160 CONSTANT _SPP-STATE
168 CONSTANT _SPP-FROM          \ where the next mention is looked for
176 CONSTANT _SPP-DIDS-U
184 CONSTANT _SPP-DIDS-CAP
192 CONSTANT _SPP-DIDS-A        \ the mention list so far, on the heap, or 0
200 CONSTANT _SPP-TEXT-U
208 CONSTANT _SPP-WHY
216 CONSTANT _SPP-UNRESOLVED-U
224 CONSTANT _SPP-UNRESOLVED    \ "@" and the handle that failed, or nothing
_SPP-UNRESOLVED AT-HANDLE-LENGTH-MAX 1+ + _SPD-ALIGN CONSTANT _SPP-TEXT

: _SPD-PENDING-N  ( rt -- n ) _SPR.PENDING RTAB-COUNT@ ;
: _SPD-PENDING-NTH  ( index rt -- post ) _SPR.PENDING 8 RTAB-NTH @ ;

\ The post waiting under KEY, or 0.
: _SPD-PENDING-FIND  ( key rt -- post | 0 )
    DUP _SPD-PENDING-N 0 ?DO
        I OVER _SPD-PENDING-NTH DUP _SPP-KEY + 3 PICK RID= IF
            NIP NIP UNLOOP EXIT
        THEN DROP
    LOOP 2DROP 0 ;

\ Wipes and frees POST.
: _SPD-POST-FREE  ( post -- )
    DUP _SPP-DIDS-A + @ ?DUP IF
        DUP 2 PICK _SPP-DIDS-CAP + @ 0 FILL FREE
    THEN
    DUP _SPP-TEXT OVER _SPP-TEXT-U + @ + 0 FILL FREE ;

\ Drops POST from the waiting posts, and frees it.
: _SPD-PENDING-DROP  ( post rt -- )
    DUP _SPD-PENDING-N 0 ?DO
        I OVER _SPD-PENDING-NTH 2 PICK = IF
            I SWAP _SPR.PENDING 8 RTAB-DELETE _SPD-POST-FREE UNLOOP EXIT
        THEN
    LOOP 2DROP ;

\ Every waiting post dropped, as the destination closes.
: _SPD-PENDING-FREE  ( rt -- )
    BEGIN DUP _SPD-PENDING-N WHILE
        0 OVER _SPD-PENDING-NTH _SPD-POST-FREE
        0 OVER _SPR.PENDING 8 RTAB-DELETE
    REPEAT
    _SPR.PENDING 8 RTAB-FREE ;

\ The version _SPS- names waits for its mentions' lookups; sent again
\ after its lookup failed, it is looked up again.
: _SPD-PEND  ( rt -- status )
    >R
    R@ _SPR.IDEMPOTENCY R@ _SPD-PENDING-FIND ?DUP IF
        DUP _SPP-STATE + @ _SPP-FAILED = IF
            _SPP-WAITING OVER _SPP-STATE + !
            0 OVER _SPP-FROM + ! 0 OVER _SPP-DIDS-U + ! 0 OVER _SPP-UNRESOLVED-U + !
            0 R@ _SPR.LOOK-WAIT !
        THEN
        DROP R> DROP SPDEST-S-OK EXIT
    THEN
    R@ _SPD-MINT ?DUP IF NIP R> DROP EXIT THEN          ( created )
    R@ _SPR.PENDING 8 RTAB-RESERVE IF DROP R> DROP SPDEST-S-NOMEM EXIT THEN
    _SPP-TEXT _SPS-TU @ + ALLOCATE IF 2DROP R> DROP SPDEST-S-NOMEM EXIT THEN
    DUP _SPP-TEXT 0 FILL
    TUCK _SPP-CREATED + !
    R@ _SPR.IDEMPOTENCY OVER _SPP-KEY + RID-COPY
    _SPS-RES @ OVER _SPP-RESOURCE + RID-COPY
    _SPS-REV @ OVER _SPP-REVISION + !
    _SPS-DIG @ OVER _SPP-DIGEST + RID-COPY
    R@ _SPR.ID-SCRATCH OVER _SPP-RKEY + TID-LENGTH MOVE
    R@ _SPR.ENDPOINT OVER _SPP-ENDPOINT + RID-COPY
    _SPS-TU @ OVER _SPP-TEXT-U + !
    _SPS-TA @ OVER _SPP-TEXT + _SPS-TU @ MOVE
    _SPP-WAITING OVER _SPP-STATE + !
    R@ _SPD-PENDING-N R@ _SPR.PENDING 8 RTAB-INSERT !
    0 R@ _SPR.LOOK-WAIT !
    R> DROP SPDEST-S-OK ;

\ SPDEST-SEND ( text-a text-u resource revision digest now-ms owner
\   -- status )
\   Post TEXT, the content of the version of RESOURCE (a resource id) at
\   domain REVISION whose content digest is DIGEST.  The attempt that
\   carries it is SPDEST-ATTEMPT's.
: SPDEST-SEND
    DUP SPDEST-OPEN? 0= IF 2DROP 2DROP 2DROP DROP SPDEST-S-STATE EXIT THEN
    _SPD-RT >R
    _SPS-NOW ! _SPS-DIG ! _SPS-REV ! _SPS-RES ! _SPS-TU ! _SPS-TA !
    R@ _SPR.READ-ONLY @ IF R> DROP SPDEST-S-READ-ONLY EXIT THEN
    _SPS-REV @ 0> 0= _SPS-RES @ RID-PRESENT? 0= OR IF
        R> DROP SPDEST-S-INVALID EXIT
    THEN
    \ The profile, which the destination holds to whatever offered it.
    _SPS-TU @ 0= _SPS-TU @ SPDEST-BYTES > OR IF R> DROP SPDEST-S-LIMIT EXIT THEN
    _SPS-TA @ _SPS-TU @ UTF8-VALID? 0= IF R> DROP SPDEST-S-LIMIT EXIT THEN
    _SPS-TA @ _SPS-TU @ R@ _SPR.CURSOR GR-TEXT-COUNT-WITH
        SPDEST-GRAPHEMES > IF R> DROP SPDEST-S-LIMIT EXIT THEN
    \ The text is the version's.
    _SPS-TA @ _SPS-TU @ R@ _SPR.ID-SCRATCH SHA3-256-HASH
    R@ _SPR.ID-SCRATCH _SPS-DIG @ RID= 0= IF R> DROP SPDEST-S-VERSION EXIT THEN
    \ The account it goes out as.
    R@ _SPR.ACCOUNT @ ?DUP 0= IF R> DROP SPDEST-S-SIGNED-OUT EXIT THEN
    ATAS-DID$ _SPS-NOW @ R@ _SPD-CONFIGURE ?DUP IF R> DROP EXIT THEN
    R@ _SPD-IDEMPOTENCY!
    R@ _SPD-ADMITTED DUP -1 <> IF R> DROP EXIT THEN DROP
    \ A post with mentions waits while its handles are looked up.
    0 _SPS-TA @ _SPS-TU @ R@ _SPR.RECORD-WS BSKY-TEXT-RECORD-MENTION IF
        2DROP R> _SPD-PEND EXIT
    THEN
    R> _SPD-ADMIT ;

: SPDEST-ATTEMPT  ( owner -- rid ) _SPD-RT _SPR.ATTEMPT-ID ;
\ The post SEND took, by its key, which SPDEST-POST@ reads.
: SPDEST-KEY  ( owner -- rid ) _SPD-RT _SPR.IDEMPOTENCY ;
\ Whether no post is under way.
: SPDEST-IDLE?  ( owner -- flag ) _SPD-RT _SPR.PHASE @ _SPD-P-IDLE = ;
: SPDEST-STORE-STATUS@  ( owner -- status ) _SPD-RT _SPR.STORE-STATUS @ ;

\ ---------------------------------------------------------------------
\ Carrying the oldest post out
\ ---------------------------------------------------------------------

: _SPD-WAIT  ( now-ms rt -- ) SWAP _SPD-WAIT-MS + SWAP _SPR.WAIT-UNTIL ! ;

\ The block's exchange, lent the account's session, and the records for
\ the account it is lent as.
: _SPD-LEND  ( now-ms rt -- status )
    >R
    R@ _SPR.AT @ DUP _SPA.REQUEST OVER _SPA.REQUEST-CAP @
    2 PICK _SPA.RESPONSE JOSE-JSON-MAX-DOCUMENT-BYTES
    4 PICK _SPA.EXCHANGE AT-XRPC-EXCHANGE-INIT NIP
    IF DROP R> DROP SPDEST-S-INVALID EXIT THEN
    R@ _SPR.ACCOUNT @ 0= IF DROP R> DROP SPDEST-S-SIGNED-OUT EXIT THEN
    R@ _SPR.AT @ _SPA.EXCHANGE R@ _SPR.ACCOUNT @ ATAS-LEND
    ?DUP IF NIP ATACCT-S-NOMEM = IF SPDEST-S-NOMEM ELSE SPDEST-S-SIGNED-OUT THEN
        R> DROP EXIT
    THEN
    -1 R@ _SPR.LENT !
    R@ _SPR.AT @ _SPA.EXCHANGE AT-XRPC-EXCHANGE-DID@
    IF 2DROP DROP R> DROP SPDEST-S-SIGNED-OUT EXIT THEN
    ROT R> _SPD-CONFIGURE ;

\ The block's createRecord owner and post connector, for the account's PDS.
: _SPD-PREPARE  ( rt -- status )
    >R
    R@ _SPR.AT @ _SPA.EXCHANGE AT-XRPC-EXCHANGE-RESOURCE@
    IF 2DROP R> DROP SPDEST-S-SIGNED-OUT EXIT THEN
    S" /xrpc/com.atproto.repo.createRecord" NIP OVER + _SPD-SCRATCH-U > IF
        2DROP R> DROP SPDEST-S-INVALID EXIT
    THEN
    TUCK R@ _SPR.SCRATCH SWAP MOVE
    S" /xrpc/com.atproto.repo.createRecord"
    2 PICK R@ _SPR.SCRATCH + SWAP MOVE
    S" /xrpc/com.atproto.repo.createRecord" NIP +
    R@ _SPR.AT @ _SPA.TARGET HTARGET-INIT
    R@ _SPR.SCRATCH SWAP R@ _SPR.AT @ _SPA.TARGET HTARGET-PARSE
    IF R> DROP SPDEST-S-INVALID EXIT THEN
    R@ _SPR.AT @ DUP _SPA.RESULT-BYTES _SPD-RECEIPT-CAP
    ROT _SPA.RESULT AT-CREATE-RECORD-RESULT-INIT
    IF R> DROP SPDEST-S-INVALID EXIT THEN
    R@ _SPR.AT @ >R
    R@ _SPA.EXCHANGE R@ _SPA.BODY R@ _SPA.BODY-CAP @
    R@ _SPA.WORKSPACE R@ _SPA.RESULT R> _SPA.CREATE AT-CREATE-RECORD-INIT
    IF R> DROP SPDEST-S-INVALID EXIT THEN
    SPDEST-DESTINATION-ID R@ _SPR.CONNECTOR SOPCONN.ENDPOINT-ID
    R@ _SPR.CONNECTOR SOPCONN.REVISION @
    R@ _SPR.CLOCK-CONTEXT @ R@ _SPR.CLOCK-XT @
    R@ _SPR.AT @ _SPA.TARGET R@ _SPR.AT @ _SPA.CREATE R@ _SPR.AT @ _SPA.POST
        AT-TEXT-POST-CONNECTOR-INIT
    IF R> DROP SPDEST-S-INVALID EXIT THEN
    R@ _SPR.AT @ _SPA.POST AT-TEXT-POST-CONNECTOR-CONNECTOR@
    IF DROP R> DROP SPDEST-S-INVALID EXIT THEN
    R@ _SPR.TEMPLATE SHCT.OUTPUT-CONNECTOR !
    R> DROP SPDEST-S-OK ;

\ Give the block back after a post that did not go out, and wait.
: _SPD-UNSTART  ( now-ms rt -- )
    DUP _SPD-AT-DONE DROP _SPD-WAIT ;

\ Start the oldest queued post, when there is one and the account lends
\ a session.
: _SPD-START  ( now-ms rt -- changed? )
    >R
    DUP R@ _SPR.WAIT-UNTIL @ - 0< IF DROP R> DROP 0 EXIT THEN
    R@ _SPR.AT @ IF
        R@ _SPD-AT-DONE 0= IF R> _SPD-WAIT 0 EXIT THEN
    THEN
    R@ _SPR.ATTEMPT R@ _SPD-SPOOL STREAMS-SPOOL-READY@
    DUP STREAMS-SPOOL-S-NOT-FOUND = IF 2DROP R> DROP 0 EXIT THEN
    ?DUP IF R@ _SPR.STORE-STATUS ! R> _SPD-WAIT 0 EXIT THEN
    R@ _SPR.ATTEMPT SOPATT.PAYLOAD-U @ R@ _SPD-AT-NEW IF
        R> _SPD-WAIT 0 EXIT
    THEN
    DUP R@ _SPD-LEND IF R> _SPD-UNSTART 0 EXIT THEN
    R@ _SPD-PREPARE IF R> _SPD-UNSTART 0 EXIT THEN
    DUP R@ _SPR.DISPATCH STREAMS-OPDISPATCH-DISPATCH
    DUP STREAMS-OPDISPATCH-S-PENDING = IF
        2DROP _SPD-P-ACTIVE R@ _SPR.PHASE ! R> DROP -1 EXIT
    THEN
    \ The post did not go out: stale for another account or revision, or
    \ the outbox had no work for it.
    STREAMS-OPDISPATCH-S-STALE = IF
        R> _SPD-UNSTART -1 EXIT
    THEN
    R> _SPD-UNSTART 0 ;

\ After the attempt's terminal truth: its cell back to the pool, the
\ session and the block given back, and the recorder told.
: _SPD-RELEASE  ( rt -- changed? )
    >R
    R@ _SPR.DISPATCH STREAMS-OPDISPATCH-STATE@
        STREAMS-OPDISPATCH-STATE-READY <> IF
        R@ _SPR.DISPATCH STREAMS-OPDISPATCH-RELEASE IF R> DROP 0 EXIT THEN
    THEN
    R@ _SPD-AT-DONE 0= IF R> DROP 0 EXIT THEN
    _SPD-P-IDLE R@ _SPR.PHASE !
    R@ _SPD-HEARD DROP
    R> DROP -1 ;

: _SPD-TERMINAL  ( rt -- changed? )
    >R
    R@ _SPR.DISPATCH STREAMS-OPDISPATCH-ATTEMPT@ ?DUP IF
        R@ _SPR.ATTEMPT STREAMS-OPATT-SIZE MOVE
    THEN
    _SPD-P-RELEASE R@ _SPR.PHASE !
    R> _SPD-RELEASE DROP -1 ;

: _SPD-POLL  ( now-ms rt -- changed? )
    >R
    R@ _SPR.DISPATCH STREAMS-OPDISPATCH-POLL
    DUP STREAMS-OPDISPATCH-S-TERMINAL =
    SWAP STREAMS-OPDISPATCH-S-CLEANUP = OR IF R> _SPD-TERMINAL EXIT THEN
    R> DROP 0 ;


\ ---------------------------------------------------------------------
\ Looking mentions up
\ ---------------------------------------------------------------------
\ One lookup at a time, while no post is under way.  Its block on the
\ heap holds an XRPC exchange, to which the account lends its session,
\ the lookup owner over it, its XIO operation, and the exchange's arenas:
\ the answer's, as long as the longest answer the owner reads.  A lookup
\ has the time a post's exchange has, _SPD-OPERATION-MS.

0
AT-XRPC-EXCHANGE-SIZE _SPD-FIELD _SPL-EXCHANGE
AT-RESOLVE-HANDLE-SIZE _SPD-FIELD _SPL-LOOKUP
XIO-OP-SIZE _SPD-FIELD _SPL-OP
AT-RESOLVE-HANDLE-ANSWER-MAX _SPD-FIELD _SPL-RESPONSE
AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN _SPD-FIELD _SPL-REQUEST
CONSTANT _SPL-SIZE

VARIABLE _SPLK-RT     \ the runtime, the post in hand and the time
VARIABLE _SPLK-P
VARIABLE _SPLK-NOW

: _SPD-LOOK-EXCHANGE  ( -- exchange ) _SPLK-RT @ _SPR.LOOK @ _SPL-EXCHANGE + ;
: _SPD-LOOK-OWNER  ( -- lookup ) _SPLK-RT @ _SPR.LOOK @ _SPL-LOOKUP + ;
: _SPD-LOOK-OP  ( -- op ) _SPLK-RT @ _SPR.LOOK @ _SPL-OP + ;

\ No lookup starts for a while.
: _SPD-LOOK-WAIT  ( -- ) _SPLK-NOW @ _SPD-WAIT-MS + _SPLK-RT @ _SPR.LOOK-WAIT ! ;

\ Give the lookup's session back, then wipe and free its block.  False
\ while the exchange is still held.
: _SPD-LOOK-DONE  ( -- done? )
    _SPLK-RT @ _SPR.LOOK @ 0= IF -1 EXIT THEN
    _SPD-LOOK-OP _SPD-LOOK-OWNER AT-RESOLVE-HANDLE-XIO-WIPE
    _SPLK-RT @ _SPR.LOOK-LENT @ IF
        _SPD-LOOK-EXCHANGE _SPLK-RT @ _SPR.ACCOUNT @ ATAS-RETURN
        ATACCT-S-BUSY = IF 0 EXIT THEN
        0 _SPLK-RT @ _SPR.LOOK-LENT !
    THEN
    _SPLK-RT @ _SPR.LOOK @ DUP _SPL-SIZE 0 FILL FREE
    0 _SPLK-RT @ _SPR.LOOK ! -1 ;

\ A block for the lookups, its exchange lent the account's session.
: _SPD-LOOK-NEW  ( -- status )
    _SPL-SIZE ALLOCATE IF DROP SPDEST-S-NOMEM EXIT THEN
    DUP _SPL-SIZE 0 FILL _SPLK-RT @ _SPR.LOOK !
    0 _SPLK-RT @ _SPR.LOOK-LENT !
    _SPLK-RT @ _SPR.LOOK @ DUP _SPL-REQUEST + AT-XRPC-EXCHANGE-REQUEST-CAPACITY-MIN
    2 PICK _SPL-RESPONSE + AT-RESOLVE-HANDLE-ANSWER-MAX
    4 PICK _SPL-EXCHANGE + AT-XRPC-EXCHANGE-INIT NIP
    IF _SPD-LOOK-DONE DROP SPDEST-S-INVALID EXIT THEN
    _SPD-LOOK-EXCHANGE _SPLK-RT @ _SPR.ACCOUNT @ ATAS-LEND ?DUP IF
        _SPD-LOOK-DONE DROP
        ATACCT-S-NOMEM = IF SPDEST-S-NOMEM ELSE SPDEST-S-SIGNED-OUT THEN EXIT
    THEN
    -1 _SPLK-RT @ _SPR.LOOK-LENT !
    _SPD-LOOK-EXCHANGE _SPD-LOOK-OWNER AT-RESOLVE-HANDLE-INIT
    IF _SPD-LOOK-DONE DROP SPDEST-S-INVALID EXIT THEN
    SPDEST-S-OK ;

\ The handle of the mention in hand, after its "@".
: _SPD-LOOK-HANDLE$  ( -- a u )
    _SPLK-P @ _SPP-TEXT + _SPLK-RT @ _SPR.LOOK-START @ 1+ +
    _SPLK-RT @ _SPR.LOOK-END @ _SPLK-RT @ _SPR.LOOK-START @ 1+ - ;

\ The lookups end, and their block goes back.
: _SPD-LOOK-END  ( -- )
    0 _SPLK-RT @ _SPR.LOOK-POST ! _SPD-LOOK-DONE DROP ;

\ The post fails before the outbox, for WHY, naming the mention in hand
\ when NAMED? is true.
: _SPD-POST-FAIL  ( why named? -- )
    0 _SPLK-P @ _SPP-UNRESOLVED-U + !
    IF
        [CHAR] @ _SPLK-P @ _SPP-UNRESOLVED + C!
        _SPD-LOOK-HANDLE$ AT-HANDLE-LENGTH-MAX MIN
        DUP 1+ _SPLK-P @ _SPP-UNRESOLVED-U + !
        _SPLK-P @ _SPP-UNRESOLVED + 1+ SWAP MOVE
    THEN
    _SPLK-P @ _SPP-WHY + !
    _SPP-FAILED _SPLK-P @ _SPP-STATE + !
    _SPD-LOOK-END ;

\ The post waits again, its handles to be looked up afresh.
: _SPD-LOOK-REWAIT  ( -- )
    _SPP-WAITING _SPLK-P @ _SPP-STATE + !
    0 _SPLK-P @ _SPP-FROM + ! 0 _SPLK-P @ _SPP-DIDS-U + !
    _SPD-LOOK-END _SPD-LOOK-WAIT ;

\ DID-A DID-U joins the post's mention list: two little-endian bytes of
\ its length, then the DID.  The list grows on the heap as it needs.
: _SPD-LOOK-KEEP  ( did-a did-u -- ior )
    _SPLK-P @ _SPP-DIDS-U + @ OVER + 2 + _SPLK-P @ _SPP-DIDS-CAP + @ > IF
        _SPLK-P @ _SPP-DIDS-U + @ OVER + 2 + 2* 64 MAX
        DUP ALLOCATE IF 2DROP 2DROP -1 EXIT THEN
        _SPLK-P @ _SPP-DIDS-A + @ ?DUP IF
            OVER _SPLK-P @ _SPP-DIDS-U + @ MOVE
            _SPLK-P @ _SPP-DIDS-A + @ _SPLK-P @ _SPP-DIDS-CAP + @ 0 FILL
            _SPLK-P @ _SPP-DIDS-A + @ FREE
        THEN
        _SPLK-P @ _SPP-DIDS-A + ! _SPLK-P @ _SPP-DIDS-CAP + !
    THEN
    _SPLK-P @ _SPP-DIDS-A + @ _SPLK-P @ _SPP-DIDS-U + @ +
    OVER 255 AND OVER C! OVER 8 RSHIFT 255 AND OVER 1+ C!
    2 + SWAP DUP >R MOVE R>
    2 + _SPLK-P @ _SPP-DIDS-U + +! 0 ;

\ Every mention resolved: the post's envelope, with its DIDs, on the heap
\ in its length, goes to the outbox, and the post stops waiting.  Its
\ records must be those of the account it was sent as: signed in as
\ another by now, it waits for that account again.
: _SPD-LOOK-ADMIT  ( -- )
    _SPLK-RT @ _SPR.ACCOUNT @ ?DUP 0= IF _SPD-LOOK-REWAIT EXIT THEN
    ATAS-DID$ _SPLK-NOW @ _SPLK-RT @ _SPD-CONFIGURE IF _SPD-LOOK-REWAIT EXIT THEN
    _SPLK-RT @ _SPR.ENDPOINT _SPLK-P @ _SPP-ENDPOINT + RID= 0= IF
        _SPD-LOOK-REWAIT EXIT
    THEN
    _SPLK-P @ _SPP-TEXT + _SPS-TA ! _SPLK-P @ _SPP-TEXT-U + @ _SPS-TU !
    _SPLK-P @ _SPP-RESOURCE + _SPS-RES ! _SPLK-P @ _SPP-REVISION + @ _SPS-REV !
    _SPLK-P @ _SPP-DIGEST + _SPS-DIG ! _SPLK-NOW @ _SPS-NOW !
    _SPLK-P @ _SPP-KEY + _SPLK-RT @ _SPR.IDEMPOTENCY RID-COPY
    _SPLK-P @ _SPP-RKEY + _SPLK-RT @ _SPR.ID-SCRATCH TID-LENGTH MOVE
    AT-TEXT-POST-ENVELOPE-HEADER _SPLK-P @ _SPP-DIDS-U + @ + _SPS-TU @ +
    DUP ALLOCATE IF 2DROP SPDEST-WHY-STORE 0 _SPD-POST-FAIL EXIT THEN
    _SPLK-RT @ _SPR.ENVELOPE-A ! _SPLK-RT @ _SPR.ENVELOPE-U !
    _SPLK-P @ _SPP-CREATED + @ _SPLK-RT @ _SPR.ID-SCRATCH
    _SPLK-P @ _SPP-DIDS-A + @ _SPLK-P @ _SPP-DIDS-U + @ _SPS-TA @ _SPS-TU @
    _SPLK-RT @ _SPR.ENVELOPE-A @ _SPLK-RT @ _SPR.ENVELOPE-U @ AT-TEXT-POST-ENVELOPE!
    NIP ?DUP 0= IF _SPLK-RT @ _SPD-ADMIT-ENVELOPE THEN
    _SPLK-RT @ _SPR.ENVELOPE-A @ _SPLK-RT @ _SPR.ENVELOPE-U @ 0 FILL
    _SPLK-RT @ _SPR.ENVELOPE-A @ FREE
    _SPLK-RT @ _SPR.ENVELOPE _SPLK-RT @ _SPR.ENVELOPE-A !
    IF SPDEST-WHY-STORE 0 _SPD-POST-FAIL EXIT THEN
    _SPD-LOOK-END
    _SPLK-P @ _SPLK-RT @ _SPD-PENDING-DROP ;

\ The post's next mention: its lookup prepared and started, or, with
\ none left, the post admitted.
: _SPD-LOOK-NEXT  ( -- )
    _SPLK-P @ _SPP-FROM + @ _SPLK-P @ _SPP-TEXT + _SPLK-P @ _SPP-TEXT-U + @
        _SPLK-RT @ _SPR.RECORD-WS BSKY-TEXT-RECORD-MENTION 0= IF
        _SPD-LOOK-ADMIT EXIT
    THEN
    DUP _SPLK-P @ _SPP-FROM + !
    _SPLK-RT @ _SPR.LOOK-END ! _SPLK-RT @ _SPR.LOOK-START !
    _SPLK-RT @ DUP _SPR.CLOCK-CONTEXT @ SWAP _SPR.CLOCK-XT @ EXECUTE IF
        DROP SPDEST-WHY-NO-ANSWER -1 _SPD-POST-FAIL EXIT
    THEN
    1000 / _SPD-LOOK-HANDLE$ _SPD-LOOK-OWNER AT-RESOLVE-HANDLE-PREPARE IF
        SPDEST-WHY-NO-ANSWER -1 _SPD-POST-FAIL EXIT
    THEN
    _SPD-LOOK-OP XIO-OP-INIT
    _SPD-LOOK-OP _SPD-LOOK-OWNER AT-RESOLVE-HANDLE-XIO-START
    XIO-STEP-PENDING <> IF SPDEST-WHY-NO-ANSWER -1 _SPD-POST-FAIL EXIT THEN
    _SPLK-NOW @ _SPD-OPERATION-MS + _SPLK-RT @ _SPR.LOOK-DEADLINE ! ;

\ The lookup in hand answered: its DID kept and the next mention asked,
\ or the post failed, naming the handle.
: _SPD-LOOK-ANSWER  ( -- )
    _SPD-LOOK-OWNER AT-RESOLVE-HANDLE-RESULT@
    DUP AT-RESOLVE-HANDLE-RESOLVED <> IF
        NIP NIP AT-RESOLVE-HANDLE-UNKNOWN = IF
            SPDEST-WHY-UNKNOWN
        ELSE
            SPDEST-WHY-NO-ANSWER
        THEN -1 _SPD-POST-FAIL EXIT
    THEN
    DROP _SPD-LOOK-KEEP IF SPDEST-WHY-STORE 0 _SPD-POST-FAIL EXIT THEN
    _SPD-LOOK-OP _SPD-LOOK-OWNER AT-RESOLVE-HANDLE-XIO-WIPE
    _SPD-LOOK-NEXT ;

\ The lookup in hand carried on; past its time with no answer, it is
\ cancelled and the post fails.  True when the lookup moved.
: _SPD-LOOK-POLL  ( -- changed? )
    _SPD-LOOK-OP _SPD-LOOK-OWNER AT-RESOLVE-HANDLE-XIO-POLL
    XIO-STEP-PENDING = IF
        _SPLK-NOW @ _SPLK-RT @ _SPR.LOOK-DEADLINE @ - 0< IF 0 EXIT THEN
        _SPD-LOOK-OP _SPD-LOOK-OWNER AT-RESOLVE-HANDLE-XIO-CANCEL
        SPDEST-WHY-NO-ANSWER -1 _SPD-POST-FAIL -1 EXIT
    THEN
    _SPD-LOOK-ANSWER -1 ;

\ Whether any post waits for its lookups.
: _SPD-ANY-WAITING?  ( -- flag )
    _SPLK-RT @ _SPD-PENDING-N 0 ?DO
        I _SPLK-RT @ _SPD-PENDING-NTH _SPP-STATE + @ _SPP-WAITING = IF
            UNLOOP -1 EXIT
        THEN
    LOOP 0 ;

\ The oldest post waiting for its lookups that was sent as the account
\ whose records are current, or 0.
: _SPD-WAITING-POST  ( -- post | 0 )
    _SPLK-RT @ _SPD-PENDING-N 0 ?DO
        I _SPLK-RT @ _SPD-PENDING-NTH
        DUP _SPP-STATE + @ _SPP-WAITING =
        OVER _SPP-ENDPOINT + _SPLK-RT @ _SPR.ENDPOINT RID= AND IF
            UNLOOP EXIT
        THEN DROP
    LOOP 0 ;

\ The waiting posts' lookups, one post at a time, for the account signed
\ in now: whether something changed, and whether a lookup holds the tick.
: _SPD-LOOK  ( now-ms rt -- changed? looking? )
    _SPLK-RT ! _SPLK-NOW !
    \ A block whose session was still held goes back first.
    _SPLK-RT @ _SPR.LOOK-POST @ 0= _SPLK-RT @ _SPR.LOOK @ 0<> AND IF
        _SPD-LOOK-DONE 0= IF 0 0 EXIT THEN
    THEN
    _SPLK-RT @ _SPR.LOOK-POST @ ?DUP IF _SPLK-P ! _SPD-LOOK-POLL -1 EXIT THEN
    _SPLK-NOW @ _SPLK-RT @ _SPR.LOOK-WAIT @ - 0< IF 0 0 EXIT THEN
    _SPD-ANY-WAITING? 0= IF 0 0 EXIT THEN
    _SPLK-RT @ _SPR.ACCOUNT @ ?DUP 0= IF _SPD-LOOK-WAIT 0 0 EXIT THEN
    ATAS-DID$ _SPLK-NOW @ _SPLK-RT @ _SPD-CONFIGURE IF _SPD-LOOK-WAIT 0 0 EXIT THEN
    _SPD-WAITING-POST ?DUP 0= IF _SPD-LOOK-WAIT 0 0 EXIT THEN
    _SPLK-P !
    _SPD-LOOK-NEW IF _SPD-LOOK-WAIT 0 0 EXIT THEN
    _SPP-LOOKING _SPLK-P @ _SPP-STATE + !
    0 _SPLK-P @ _SPP-FROM + ! 0 _SPLK-P @ _SPP-DIDS-U + !
    _SPLK-P @ _SPLK-RT @ _SPR.LOOK-POST !
    _SPD-LOOK-NEXT -1 -1 ;

\ The lookup under way cancelled and its block given back, as the
\ destination closes: false while its exchange is still held.
: _SPD-LOOK-CANCEL  ( rt -- done? )
    _SPLK-RT !
    _SPLK-RT @ _SPR.LOOK @ 0= IF -1 EXIT THEN
    _SPLK-RT @ _SPR.LOOK-POST @ IF
        _SPD-LOOK-OP _SPD-LOOK-OWNER AT-RESOLVE-HANDLE-XIO-CANCEL
        0 _SPLK-RT @ _SPR.LOOK-POST !
    THEN
    _SPD-LOOK-DONE ;

\ SPDEST-TICK ( now-ms owner -- changed? )
\   Carry the post under way on; else look up the oldest waiting post's
\   mentions; else start the oldest queued post.  True when a post
\   started, finished, was found stale, or a lookup moved.
: SPDEST-TICK  ( now-ms owner -- changed? )
    DUP SPDEST-OPEN? 0= IF 2DROP 0 EXIT THEN
    _SPD-RT
    DUP _SPR.PHASE @ _SPD-P-ACTIVE = IF _SPD-POLL EXIT THEN
    DUP _SPR.PHASE @ _SPD-P-RELEASE = IF NIP _SPD-RELEASE EXIT THEN
    2DUP _SPD-LOOK IF NIP NIP EXIT THEN
    >R _SPD-START R> OR ;

\ SPDEST-CLOSE ( now-ms owner -- status )
\   Cancel the post under way, give back what it holds, and close; STATE
\   while the cancelled post still cleans up, so the caller asks again.
: SPDEST-CLOSE  ( now-ms owner -- status )
    DUP SPDEST-OPEN? 0= IF 2DROP SPDEST-S-OK EXIT THEN
    DUP _SPD-RT >R
    R@ _SPR.PHASE @ _SPD-P-ACTIVE = IF
        OVER R@ _SPR.DISPATCH STREAMS-OPDISPATCH-CANCEL
        DUP STREAMS-OPDISPATCH-S-TERMINAL =
        SWAP STREAMS-OPDISPATCH-S-CLEANUP = OR IF
            R@ _SPD-TERMINAL DROP
        ELSE
            2DROP R> DROP SPDEST-S-STATE EXIT
        THEN
    THEN
    R@ _SPR.PHASE @ _SPD-P-RELEASE = IF
        R@ _SPD-RELEASE DROP
        R@ _SPR.PHASE @ _SPD-P-IDLE <> IF 2DROP R> DROP SPDEST-S-STATE EXIT THEN
    THEN
    R@ _SPD-LOOK-CANCEL 0= IF 2DROP R> DROP SPDEST-S-STATE EXIT THEN
    \ The posts still waiting for their lookups go: nothing of them left.
    R@ _SPD-PENDING-FREE
    R@ _SPD-AT-DONE DROP
    R@ _SPR.POOL STREAMS-EXECUTION-POOL-FINISH DROP
    R@ _SPD-RT-SIZE 0 FILL R> FREE
    0 SWAP _SPD-RT-O + ! DROP
    SPDEST-S-OK ;

\ ---------------------------------------------------------------------
\ Reading a post
\ ---------------------------------------------------------------------

\ SPDEST-POST@ ( key owner -- d status )
\   How the post SEND took under KEY goes: SPDEST-D-LOOKING while its
\   mentions are looked up; -FAILED when it failed before the outbox,
\   which SPDEST-WHY and SPDEST-UNRESOLVED$ then tell; else as its
\   attempt goes, which SPDEST-FOUND names, SPDEST-WHY then -1.
\   NOT-FOUND for a post the destination does not hold, as one CLOSE
\   dropped before admission.
: SPDEST-POST@  ( key owner -- d status )
    DUP SPDEST-OPEN? 0= IF 2DROP 0 SPDEST-S-STATE EXIT THEN
    _SPD-RT DUP _SPLK-RT !
    -1 OVER _SPR.WHY ! 0 OVER _SPR.UNRESOLVED-U !
    OVER SWAP _SPD-PENDING-FIND ?DUP IF
        NIP DUP _SPP-STATE + @ _SPP-FAILED <> IF
            DROP SPDEST-D-LOOKING SPDEST-S-OK EXIT
        THEN
        DUP _SPP-WHY + @ _SPLK-RT @ _SPR.WHY !
        DUP _SPP-UNRESOLVED-U + @ _SPLK-RT @ _SPR.UNRESOLVED-U !
        _SPP-UNRESOLVED + _SPLK-RT @ _SPR.UNRESOLVED
            _SPLK-RT @ _SPR.UNRESOLVED-U @ MOVE
        SPDEST-D-FAILED SPDEST-S-OK EXIT
    THEN
    SPDEST-DESTINATION-ID SWAP _SPLK-RT @ _SPR.ATTEMPT _SPLK-RT @ _SPD-SPOOL
        STREAMS-SPOOL-ADMITTED@
    DUP STREAMS-SPOOL-S-NOT-FOUND = IF DROP 0 SPDEST-S-NOT-FOUND EXIT THEN
    ?DUP IF _SPLK-RT @ _SPD-STORE-FAIL 0 SWAP EXIT THEN
    _SPLK-RT @ _SPR.ATTEMPT SOPATT.ATTEMPT-ID _SPLK-RT @ _SPR.FOUND RID-COPY
    _SPLK-RT @ _SPR.ATTEMPT _SPD-STATE>D SPDEST-S-OK ;

\ What SPDEST-POST@ read last: the attempt it found; why the post failed
\ before the outbox, an SPDEST-WHY- code, or -1; and "@" and the handle
\ whose lookup failed, or nothing.
: SPDEST-FOUND  ( owner -- rid ) _SPD-RT _SPR.FOUND ;
: SPDEST-WHY  ( owner -- why | -1 ) _SPD-RT _SPR.WHY @ ;
: SPDEST-UNRESOLVED$  ( owner -- a u )
    _SPD-RT DUP _SPR.UNRESOLVED SWAP _SPR.UNRESOLVED-U @ ;

\ SPDEST-DELIVERY@ ( attempt-id owner -- d status )
\   How the attempt ATTEMPT-ID goes: SPDEST-D-QUEUED to -FAILED.
: SPDEST-DELIVERY@  ( attempt-id owner -- d status )
    DUP SPDEST-OPEN? 0= IF 2DROP 0 SPDEST-S-STATE EXIT THEN
    _SPD-RT >R
    R@ _SPR.ATTEMPT R@ _SPD-SPOOL STREAMS-SPOOL-ATTEMPT@
    DUP STREAMS-SPOOL-S-NOT-FOUND = OVER STREAMS-SPOOL-S-ABSENT = OR IF
        DROP R> DROP 0 SPDEST-S-NOT-FOUND EXIT
    THEN
    ?DUP IF R> _SPD-STORE-FAIL 0 SWAP EXIT THEN
    R@ _SPR.ATTEMPT SOPATT.CONNECTOR-ID SPDEST-DESTINATION-ID RID= 0= IF
        R> DROP 0 SPDEST-S-NOT-FOUND EXIT
    THEN
    R> _SPR.ATTEMPT _SPD-STATE>D SPDEST-S-OK ;

\ SPDEST-FINISHED@ ( attempt-id owner -- status )
\   The finished attempt ATTEMPT-ID, delivered or uncertain, as the
\   SPDEST-F- words read it; SPDEST-S-STATE for a post not finished so.
: SPDEST-FINISHED@  ( attempt-id owner -- status )
    2DUP SPDEST-DELIVERY@ ?DUP IF NIP NIP NIP EXIT THEN
    DUP SPDEST-D-DELIVERED = SWAP SPDEST-D-UNCERTAIN = OR 0= IF
        2DROP SPDEST-S-STATE EXIT
    THEN
    NIP _SPD-RT _SPD-FINISHED! ;

\ SPDEST-RECORD ( attempt-id owner -- status )
\   Tell the recorder again of the finished attempt ATTEMPT-ID, delivered
\   or uncertain; a post not finished so is left as it is.
: SPDEST-RECORD  ( attempt-id owner -- status )
    2DUP SPDEST-DELIVERY@ ?DUP IF NIP NIP NIP EXIT THEN
    DROP NIP _SPD-RT _SPD-HEARD ;

\ The finished post the recorder hears of, while it hears.
: SPDEST-F-ATTEMPT   ( owner -- rid ) _SPD-RT _SPR.FIN-ATTEMPT ;
: SPDEST-F-RESOURCE  ( owner -- rid ) _SPD-RT _SPR.FIN-RESOURCE ;
: SPDEST-F-REVISION  ( owner -- revision ) _SPD-RT _SPR.FIN-REVISION @ ;
: SPDEST-F-DIGEST    ( owner -- digest ) _SPD-RT _SPR.FIN-DIGEST ;
: SPDEST-F-OUTCOME   ( owner -- d ) _SPD-RT _SPR.FIN-OUTCOME @ ;
: SPDEST-F-URI$      ( owner -- a u )
    _SPD-RT DUP _SPR.RECEIPT SWAP _SPR.RECEIPT-U @ ;
: SPDEST-F-CID$      ( owner -- a u )
    _SPD-RT DUP _SPR.RECEIPT OVER _SPR.RECEIPT-U @ +
    SWAP _SPR.CORRELATION-U @ ;

\ ---------------------------------------------------------------------
\ The record of entries Streams calls
\ ---------------------------------------------------------------------
\ Streams loads this module the first time a person sends a post or
\ reads a delivery, and calls the destination through this record
\ (destination.f), which it finds as SPDEST-ENTRIES once the load is done.

CREATE _SPD-ENTRIES SPDE-SIZE ALLOT
SPDEST-SIZE           _SPD-ENTRIES SPDE-OWNER-SIZE + !
' SPDEST-INIT         _SPD-ENTRIES SPDE-INIT + !
' SPDEST-OPEN         _SPD-ENTRIES SPDE-OPEN + !
' SPDEST-OPEN?        _SPD-ENTRIES SPDE-OPEN? + !
' SPDEST-TICK         _SPD-ENTRIES SPDE-TICK + !
' SPDEST-IDLE?        _SPD-ENTRIES SPDE-IDLE? + !
' SPDEST-CLOSE        _SPD-ENTRIES SPDE-CLOSE + !
' SPDEST-SEND         _SPD-ENTRIES SPDE-SEND + !
' SPDEST-KEY          _SPD-ENTRIES SPDE-KEY + !
' SPDEST-POST@        _SPD-ENTRIES SPDE-POST@ + !
' SPDEST-FOUND        _SPD-ENTRIES SPDE-FOUND + !
' SPDEST-WHY          _SPD-ENTRIES SPDE-WHY + !
' SPDEST-UNRESOLVED$  _SPD-ENTRIES SPDE-UNRESOLVED$ + !
' SPDEST-FINISHED@    _SPD-ENTRIES SPDE-FINISHED@ + !
' SPDEST-F-ATTEMPT    _SPD-ENTRIES SPDE-F-ATTEMPT + !
' SPDEST-F-RESOURCE   _SPD-ENTRIES SPDE-F-RESOURCE + !
' SPDEST-F-REVISION   _SPD-ENTRIES SPDE-F-REVISION + !
' SPDEST-F-DIGEST     _SPD-ENTRIES SPDE-F-DIGEST + !
' SPDEST-F-OUTCOME    _SPD-ENTRIES SPDE-F-OUTCOME + !
' SPDEST-F-URI$       _SPD-ENTRIES SPDE-F-URI$ + !
' SPDEST-F-CID$       _SPD-ENTRIES SPDE-F-CID$ + !
_SPD-ENTRIES SPDEST-ENTRIES !
