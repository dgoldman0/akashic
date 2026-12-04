\ =====================================================================
\ feed-connector.f - Streams input connector for RSS, Atom and JSON Feed
\ =====================================================================
\ One caller-owned instance fetches one configured feed over HTTPS through
\ the general HTTP resource exchange (net/http-resource.f), decodes it with
\ the syndication codecs, and remembers what it listed in its connector's
\ subscription checkpoint in the SR3 store (operational-subscription.f).
\
\ A refresh runs in three calls.  PREPARE reads the subscription's head:
\ the latest items, which the marks are made against, and the validators
\ and effective URI of the last content.  While the instance still holds
\ that content's items, the request offers the validators conditionally;
\ otherwise it asks for the whole feed, since a 304 would leave it nothing
\ to show.  The fetch then runs as an external I/O operation over the
\ resource (XIO-START, -POLL, -CANCEL, -WIPE).  COMMIT, called once the
\ operation has its result and before its owner takes it, turns the
\ result into the subscription's next publication: a 304 keeps the items
\ and records the refresh; a feed is decoded, its items identified and
\ fingerprinted, marked New, Changed or Seen against the latest items and
\ the departed rows, and committed with the items it no longer lists.  A
\ refresh that fails at any step leaves the subscription and the items as
\ they were.
\
\ The body grows to what the feed holds within the connector's byte limit,
\ or half the heap's free bytes when the user set none, and the decode
\ takes another such share.  The decoded model, the items and their
\ strings live in one chunk arena until the next content refresh or
\ RELEASE.  FEEDC-ITEM-EVENT builds an item's ingress event in the
\ caller's envelope, borrowing the item's content.
\
\ An item's identity is the SHA3-256 of its Atom id, RSS guid or JSON Feed
\ id, else its link, else its fingerprint.  Its fingerprint is the SHA3-256
\ of its title, summary, content, link, published and modified texts, each
\ preceded by its length, so no two different items share one.  A later
\ item that repeats an earlier identity is marked a duplicate and is not
\ listed.  An item's body is its content, else its summary, as the feed
\ carries it: text that the feed's format lets hold HTML markup.
\
\ The connector owns no transport: its caller's bind and release callbacks
\ lease a port for each hop, as the HTTP resource contract states.
\ Calls are serialized on the owning applet's thread: the codecs, the
\ resource and this module keep module scratch.
\ =====================================================================

PROVIDED akashic-streams-feedconn

REQUIRE ../../../net/http-resource.f
REQUIRE ../../../syndication/media.f
REQUIRE ../../../syndication/json-feed.f
REQUIRE ../../../syndication/rss.f
REQUIRE ../../../syndication/atom.f
REQUIRE ../../../utils/chunk-arena.f
REQUIRE ../../../math/sha3.f
REQUIRE flow-core.f
REQUIRE operational-subscription.f

0 CONSTANT FEEDC-S-OK
1 CONSTANT FEEDC-S-INVALID
2 CONSTANT FEEDC-S-STATE
3 CONSTANT FEEDC-S-NOMEM
4 CONSTANT FEEDC-S-FAILED

\ How the last refresh ended.
0 CONSTANT FEEDC-O-NONE
1 CONSTANT FEEDC-O-CONTENT
2 CONSTANT FEEDC-O-NOT-MODIFIED
3 CONSTANT FEEDC-O-HTTP        \ DETAIL: the HTTP resource's outcome
4 CONSTANT FEEDC-O-MEDIA
5 CONSTANT FEEDC-O-DECODE      \ DETAIL: the codec's status
6 CONSTANT FEEDC-O-CAPACITY    \ DETAIL: the bytes the store needed
7 CONSTANT FEEDC-O-STORE       \ DETAIL: the spool's status
8 CONSTANT FEEDC-O-MEMORY

\ An item's mark against what the subscription saw before.
0 CONSTANT FEEDC-MARK-NEW
1 CONSTANT FEEDC-MARK-CHANGED
2 CONSTANT FEEDC-MARK-SEEN
\ A later item that repeats an earlier item's identity is not listed.
3 CONSTANT FEEDC-MARK-DUPLICATE

0x73796E64 CONSTANT STREAMS-PROTOCOL-SYNDICATION  \ "synd"
\ An item's body as its feed carries it.
0x6974656D CONSTANT STREAMS-MEDIA-FEED-ITEM       \ "item"

0x464545444331 CONSTANT _FEEDC-MAGIC  \ "FEEDC1"

0 CONSTANT _FEEDC-STATE-IDLE
1 CONSTANT _FEEDC-STATE-PREPARED

\ ---------------------------------------------------------------------
\ Items
\ ---------------------------------------------------------------------

  0 CONSTANT _FIT-MARK
  8 CONSTANT _FIT-IDENTITY
 40 CONSTANT _FIT-FINGERPRINT
 72 CONSTANT _FIT-FIRST-MS
 80 CONSTANT _FIT-TITLE
 96 CONSTANT _FIT-LINK
112 CONSTANT _FIT-TIME
128 CONSTANT _FIT-BODY
144 CONSTANT _FIT-ORDER
152 CONSTANT FEEDC-ITEM-SIZE

: FEEDC-ITEM.MARK  ( item -- a ) _FIT-MARK + ;
: FEEDC-ITEM.IDENTITY  ( item -- a ) _FIT-IDENTITY + ;
: FEEDC-ITEM.FINGERPRINT  ( item -- a ) _FIT-FINGERPRINT + ;
: FEEDC-ITEM.FIRST-MS  ( item -- a ) _FIT-FIRST-MS + ;
: FEEDC-ITEM.TITLE$  ( item -- a u ) _FIT-TITLE + CARENA-SPAN@ ;
: FEEDC-ITEM.LINK$  ( item -- a u ) _FIT-LINK + CARENA-SPAN@ ;
: FEEDC-ITEM.TIME$  ( item -- a u ) _FIT-TIME + CARENA-SPAN@ ;
: FEEDC-ITEM.BODY$  ( item -- a u ) _FIT-BODY + CARENA-SPAN@ ;
\ Its position in the feed, from 0.
: FEEDC-ITEM.ORDER  ( item -- a ) _FIT-ORDER + ;

\ ---------------------------------------------------------------------
\ Instance
\ ---------------------------------------------------------------------

  0 CONSTANT _FC-MAGIC
  8 CONSTANT _FC-STATE
 16 CONSTANT _FC-OUTCOME
 24 CONSTANT _FC-DETAIL
 32 CONSTANT _FC-BYTE-LIMIT
 40 CONSTANT _FC-NOW
 48 CONSTANT _FC-RESOURCE
 56 CONSTANT _FC-LATEST-A
 64 CONSTANT _FC-LATEST-U
 72 CONSTANT _FC-CURSOR-A
 80 CONSTANT _FC-CURSOR-U
 88 CONSTANT _FC-ITEMS
 96 CONSTANT _FC-ITEM-COUNT
104 CONSTANT _FC-WORK-A
112 CONSTANT _FC-WORK-U
120 CONSTANT _FC-PRIOR-CONTENT-MS
128 CONSTANT _FC-HEAD-PRESENT
136 CONSTANT _FC-ITEMS-ORDER
144 CONSTANT _FC-ORDER
152 CONSTANT _FC-SPOOL
160 CONSTANT _FC-WORK
168 CONSTANT _FC-ITEMS-MS
176 CONSTANT _FC-CONNECTOR
_FC-CONNECTOR STREAMS-CONNECTOR-SIZE + CONSTANT _FC-SPEC
_FC-SPEC HRES-SPEC-SIZE + CONSTANT _FC-ARENA
_FC-ARENA CARENA-SIZE + CONSTANT _FC-COMMIT
_FC-COMMIT STREAMS-SPOOL-SUBSCRIPTION-SIZE + CONSTANT _FC-HEAD
_FC-HEAD STREAMS-OPCHECKPOINT-SIZE + CONSTANT _FC-VIEW
_FC-VIEW SYN-PROJECTION-SIZE + CONSTANT _FC-VALUE
_FC-VALUE STREAMS-OI-SEEN-VALUE-SIZE + CONSTANT _FC-CAPACITY
_FC-CAPACITY STREAMS-SPOOL-CAPACITY-SIZE + CONSTANT _FC-STAGE
_FC-STAGE CARENA-SIZE + CONSTANT FEED-CONNECTOR-SIZE

: FEEDC.MAGIC  ( connector -- a ) _FC-MAGIC + ;
: FEEDC.STATE  ( connector -- a ) _FC-STATE + ;
: FEEDC.OUTCOME  ( connector -- a ) _FC-OUTCOME + ;
: FEEDC.DETAIL  ( connector -- a ) _FC-DETAIL + ;
: FEEDC.BYTE-LIMIT  ( connector -- a ) _FC-BYTE-LIMIT + ;
: FEEDC.NOW  ( connector -- a ) _FC-NOW + ;
: FEEDC.RESOURCE  ( connector -- a ) _FC-RESOURCE + ;
: FEEDC.LATEST-A  ( connector -- a ) _FC-LATEST-A + ;
: FEEDC.LATEST-U  ( connector -- a ) _FC-LATEST-U + ;
: FEEDC.CURSOR-A  ( connector -- a ) _FC-CURSOR-A + ;
: FEEDC.CURSOR-U  ( connector -- a ) _FC-CURSOR-U + ;
: FEEDC.ITEMS  ( connector -- a ) _FC-ITEMS + ;
: FEEDC.ITEM-COUNT  ( connector -- a ) _FC-ITEM-COUNT + ;
: FEEDC.WORK-A  ( connector -- a ) _FC-WORK-A + ;
: FEEDC.WORK-U  ( connector -- a ) _FC-WORK-U + ;
: FEEDC.PRIOR-CONTENT-MS  ( connector -- a ) _FC-PRIOR-CONTENT-MS + ;
: FEEDC.HEAD-PRESENT  ( connector -- a ) _FC-HEAD-PRESENT + ;
\ The content refresh the items came from, 0 for none.
: FEEDC.ITEMS-ORDER  ( connector -- a ) _FC-ITEMS-ORDER + ;
\ The head's content refresh at PREPARE.
: FEEDC.ORDER  ( connector -- a ) _FC-ORDER + ;
: FEEDC.SPOOL  ( connector -- a ) _FC-SPOOL + ;
: FEEDC.SPOOL-WORK  ( connector -- a ) _FC-WORK + ;
\ When the items were received.
: FEEDC.ITEMS-MS  ( connector -- a ) _FC-ITEMS-MS + ;
: FEEDC.CONNECTOR  ( connector -- scon ) _FC-CONNECTOR + ;
: FEEDC.SPEC  ( connector -- spec ) _FC-SPEC + ;
: FEEDC.ARENA  ( connector -- arena ) _FC-ARENA + ;
: FEEDC.COMMIT  ( connector -- commit ) _FC-COMMIT + ;
: FEEDC.HEAD  ( connector -- head ) _FC-HEAD + ;
: FEEDC.VIEW  ( connector -- view ) _FC-VIEW + ;
: FEEDC.VALUE  ( connector -- value ) _FC-VALUE + ;
: FEEDC.CAPACITY  ( connector -- capacity ) _FC-CAPACITY + ;
\ The arena a refresh decodes into; it becomes the items' at its commit.
: FEEDC.STAGE  ( connector -- arena ) _FC-STAGE + ;

: FEEDC-VALID?  ( connector -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP FEED-CONNECTOR-SIZE MSPAN-NONWRAPPING? 0= IF DROP 0 EXIT THEN
    FEEDC.MAGIC @ _FEEDC-MAGIC = ;

: FEEDC-OUTCOME@  ( connector -- outcome detail )
    DUP FEEDC.OUTCOME @ SWAP FEEDC.DETAIL @ ;

: FEEDC-ITEM-COUNT@  ( connector -- count ) FEEDC.ITEM-COUNT @ ;

\ Item INDEX of the last content refresh, in feed order, or 0.
: FEEDC-ITEM  ( index connector -- item | 0 )
    2DUP FEEDC.ITEM-COUNT @ U< 0= IF 2DROP 0 EXIT THEN
    FEEDC.ITEMS @ SWAP FEEDC-ITEM-SIZE * + ;

: FEEDC-CONNECTOR@  ( connector -- scon ) FEEDC.CONNECTOR ;

\ The resource, for the caller's external I/O operation.
: FEEDC-RESOURCE@  ( connector -- resource ) FEEDC.RESOURCE @ ;

\ ---------------------------------------------------------------------
\ Memory
\ ---------------------------------------------------------------------

: _FEEDC-FREE-SPAN  ( a-field u-field -- )
    OVER @ ?DUP IF OVER @ 0 FILL OVER @ FREE THEN
    0 SWAP ! 0 SWAP ! ;

: _FEEDC-ALLOCATE  ( u -- a | 0 )
    DUP 0= IF EXIT THEN
    ALLOCATE IF DROP 0 THEN ;

\ Forget the items and the arena they and their strings live in.
: _FEEDC-FREE-ITEMS  ( connector -- )
    0 OVER FEEDC.ITEMS ! 0 OVER FEEDC.ITEM-COUNT !
    0 OVER FEEDC.ITEMS-ORDER ! 0 OVER FEEDC.ITEMS-MS !
    FEEDC.ARENA CARENA-FREE ;

: _FEEDC-FREE-PRIOR  ( connector -- )
    DUP FEEDC.LATEST-A OVER FEEDC.LATEST-U _FEEDC-FREE-SPAN
    DUP FEEDC.CURSOR-A OVER FEEDC.CURSOR-U _FEEDC-FREE-SPAN
    DUP FEEDC.WORK-A SWAP FEEDC.WORK-U _FEEDC-FREE-SPAN ;

\ ---------------------------------------------------------------------
\ Configuration
\ ---------------------------------------------------------------------

\ Feeds move, and a moved feed is still the feed the user chose: an
\ HTTPS redirect to another origin is admitted.  The resource has already
\ refused anything but HTTPS and a loop.
: _FEEDC-REDIRECT-AUTHORITY
  ( current-target candidate-target context -- policy-status )
    DROP 2DROP 0 ;

: _FEEDC-MEDIA-POLICY  ( media context -- media-status )
    DROP DUP SYN-MEDIA-FORMAT 0= IF DROP 1 EXIT THEN
    SYN-MEDIA-UTF8? IF 0 ELSE 2 THEN ;

\ Set up CONNECTOR as the input connector ID at ENDPOINT, of REVISION.
: FEEDC-INIT  ( id endpoint revision connector -- status )
    DUP 0= IF 2DROP 2DROP FEEDC-S-INVALID EXIT THEN
    DUP FEED-CONNECTOR-SIZE MSPAN-NONWRAPPING? 0= IF
        2DROP 2DROP FEEDC-S-INVALID EXIT
    THEN
    OVER 0> 0= IF 2DROP 2DROP FEEDC-S-INVALID EXIT THEN
    >R
    R@ FEED-CONNECTOR-SIZE 0 FILL
    R@ FEEDC.CONNECTOR STREAMS-CONNECTOR-INIT STREAMS-FLOW-S-OK <> IF
        DROP 2DROP R> DROP FEEDC-S-INVALID EXIT
    THEN
    R@ FEEDC.CONNECTOR SCON.REVISION !
    R@ FEEDC.CONNECTOR SCON.ENDPOINT-ID RID-COPY
    R@ FEEDC.CONNECTOR SCON.ID RID-COPY
    STREAMS-CONNECTOR-DIRECTION-INPUT R@ FEEDC.CONNECTOR SCON.DIRECTION !
    STREAMS-PROTOCOL-SYNDICATION R@ FEEDC.CONNECTOR SCON.PROTOCOL !
    R@ FEEDC.CONNECTOR STREAMS-CONNECTOR-SEAL STREAMS-FLOW-S-OK <> IF
        R> DROP FEEDC-S-INVALID EXIT
    THEN
    HTTP-RESOURCE-SIZE _FEEDC-ALLOCATE DUP 0= IF
        DROP R> DROP FEEDC-S-NOMEM EXIT
    THEN
    DUP HRES-INIT R@ FEEDC.RESOURCE !
    0 CARENA-CHUNK R@ FEEDC.ARENA CARENA-INIT
    0 CARENA-CHUNK R@ FEEDC.STAGE CARENA-INIT
    R@ FEEDC.SPEC HRES-SPEC-INIT
    _FEEDC-MAGIC R@ FEEDC.MAGIC !
    R> DROP FEEDC-S-OK ;

\ The feed's URL and the user's limit on a response, 0 for memory.
: FEEDC-TARGET!  ( url-a url-u byte-limit connector -- status )
    DUP FEEDC-VALID? 0= IF 2DROP 2DROP FEEDC-S-INVALID EXIT THEN
    OVER 0< IF 2DROP 2DROP FEEDC-S-INVALID EXIT THEN
    >R R@ FEEDC.BYTE-LIMIT !
    R@ FEEDC.SPEC HRES-SPEC-TARGET! IF R> DROP FEEDC-S-INVALID EXIT THEN
    SYN-MEDIA-ACCEPT$ R@ FEEDC.SPEC HRES-SPEC-ACCEPT! IF
        R> DROP FEEDC-S-INVALID EXIT
    THEN
    R@ ['] _FEEDC-MEDIA-POLICY R@ FEEDC.SPEC HRES-SPEC-MEDIA! IF
        R> DROP FEEDC-S-INVALID EXIT
    THEN
    R@ ['] _FEEDC-REDIRECT-AUTHORITY R@ FEEDC.SPEC
        HRES-SPEC-REDIRECT-AUTHORITY! IF
        R> DROP FEEDC-S-INVALID EXIT
    THEN
    R> DROP FEEDC-S-OK ;

\ The binding that leases a port for each hop, as the HTTP resource
\ contract describes it; it seals the request.
: FEEDC-BINDING!  ( context bind-xt release-xt connector -- status )
    DUP FEEDC-VALID? 0= IF 2DROP 2DROP FEEDC-S-INVALID EXIT THEN
    >R R@ FEEDC.SPEC HRES-SPEC-BINDING! IF
        R> DROP FEEDC-S-INVALID EXIT
    THEN
    R@ FEEDC.SPEC HRES-SPEC-SEAL IF R> DROP FEEDC-S-INVALID EXIT THEN
    R> DROP FEEDC-S-OK ;

\ Give back everything the connector holds.  Its last fetch must have
\ ended and been taken by its owner.
: FEEDC-RELEASE  ( connector -- status )
    DUP FEEDC-VALID? 0= IF DROP FEEDC-S-INVALID EXIT THEN
    DUP FEEDC.RESOURCE @ HRES-DECONFIGURE IF DROP FEEDC-S-STATE EXIT THEN
    DUP _FEEDC-FREE-ITEMS
    DUP _FEEDC-FREE-PRIOR
    DUP FEEDC.STAGE CARENA-FREE
    DUP FEEDC.RESOURCE @ DUP HTTP-RESOURCE-SIZE 0 FILL FREE
    FEED-CONNECTOR-SIZE 0 FILL FEEDC-S-OK ;

\ ---------------------------------------------------------------------
\ The resume cursor: the validators and the URI they came from
\ ---------------------------------------------------------------------
\ Three length-prefixed fields: the entity tag, the Last-Modified date and
\ the effective URI, each an 8-byte length and its bytes padded to a cell.

: _FEEDC-CELLS  ( u -- u' ) 7 + 7 INVERT AND ;

VARIABLE _FCC-A
VARIABLE _FCC-U

\ The next field of the cursor at _FCC-A/_FCC-U, or a flag of 0.
: _FEEDC-CURSOR-FIELD  ( -- a u flag )
    _FCC-U @ 8 < IF 0 0 0 EXIT THEN
    _FCC-A @ @ DUP 0< OVER _FCC-U @ 8 - > OR IF DROP 0 0 0 EXIT THEN
    _FCC-A @ 8 + SWAP
    DUP _FEEDC-CELLS 8 + DUP _FCC-U @ > IF DROP 2DROP 0 0 0 EXIT THEN
    DUP NEGATE _FCC-U +! _FCC-A +!
    -1 ;

\ The validators and URI of a cursor, or a flag of 0 for a cursor that
\ holds none of them.
: _FEEDC-CURSOR-PARSE
  ( cursor-a cursor-u -- etag-a etag-u date-a date-u uri-a uri-u flag )
    _FCC-U ! _FCC-A !
    _FEEDC-CURSOR-FIELD 0= IF 2DROP 0 0 0 0 0 0 0 EXIT THEN
    _FEEDC-CURSOR-FIELD 0= IF 2DROP 2DROP 0 0 0 0 0 0 0 EXIT THEN
    _FEEDC-CURSOR-FIELD 0= IF 2DROP 2DROP 2DROP 0 0 0 0 0 0 0 EXIT THEN
    _FCC-U @ 0= ;

VARIABLE _FCB-A

\ Append the field A U at _FCB-A.
: _FEEDC-CURSOR-PUT  ( a u -- )
    DUP _FCB-A @ ! 8 _FCB-A +!
    _FCB-A @ OVER _FEEDC-CELLS 0 FILL
    TUCK _FCB-A @ SWAP MOVE _FEEDC-CELLS _FCB-A +! ;

\ The bytes a cursor of fields of these lengths takes.
: _FEEDC-CURSOR-BYTES  ( etag-u date-u uri-u -- bytes )
    _FEEDC-CELLS SWAP _FEEDC-CELLS + SWAP _FEEDC-CELLS + 24 + ;

\ ---------------------------------------------------------------------
\ PREPARE: the subscription as it stands, and a conditional request
\ ---------------------------------------------------------------------

VARIABLE _FCP-C

\ Whether the instance holds the items of the head's content.
: _FEEDC-HOLDS-HEAD?  ( connector -- flag )
    DUP FEEDC.HEAD-PRESENT @ 0= IF DROP 0 EXIT THEN
    DUP FEEDC.ITEMS-ORDER @ SWAP FEEDC.ORDER @ = ;

\ Copy LENGTH bytes of the head's BLOB into new memory at A-FIELD.
: _FEEDC-BLOB-COPY  ( blob a-field u-field -- status )
    >R >R
    DUP PBLOB-TOTAL@ DUP 0< IF 2DROP R> R> 2DROP FEEDC-S-FAILED EXIT THEN
    DUP 0= IF 2DROP R> R> 2DROP FEEDC-S-OK EXIT THEN
    DUP _FEEDC-ALLOCATE DUP 0= IF
        DROP 2DROP R> R> 2DROP FEEDC-S-NOMEM EXIT
    THEN
    ( blob u a )
    DUP R> ! OVER R> !
    0 ROT ROT
    _FCP-C @ FEEDC.SPOOL @ _FCP-C @ FEEDC.SPOOL-WORK @
    STREAMS-SPOOL-SUBSCRIPTION-BLOB-READ
    STREAMS-SPOOL-S-OK = IF FEEDC-S-OK ELSE FEEDC-S-FAILED THEN ;

\ Read the subscription and, while the instance holds its last content's
\ items, make the request conditional on that content.  SPOOL and WORK
\ hold the connector's subscription; NOW is the refresh's clock reading.
: FEEDC-PREPARE  ( now-ms spool work connector -- status )
    DUP FEEDC-VALID? 0= IF 2DROP 2DROP FEEDC-S-INVALID EXIT THEN
    3 PICK 0< IF 2DROP 2DROP FEEDC-S-INVALID EXIT THEN
    DUP _FCP-C !
    DUP FEEDC.RESOURCE @ HRES-STATE@ HRES-STATE-ACTIVE = IF
        2DROP 2DROP FEEDC-S-STATE EXIT
    THEN
    TUCK FEEDC.SPOOL-WORK ! TUCK FEEDC.SPOOL ! FEEDC.NOW !
    _FCP-C @ _FEEDC-FREE-PRIOR
    _FCP-C @ FEEDC.STAGE CARENA-FREE
    0 _FCP-C @ FEEDC.HEAD-PRESENT !
    0 _FCP-C @ FEEDC.PRIOR-CONTENT-MS !
    0 _FCP-C @ FEEDC.ORDER !
    _FCP-C @ FEEDC.CONNECTOR SCON.ID _FCP-C @ FEEDC.HEAD
    _FCP-C @ FEEDC.SPOOL @ _FCP-C @ FEEDC.SPOOL-WORK @
    STREAMS-SPOOL-SUBSCRIPTION@
    DUP STREAMS-SPOOL-S-OK = IF
        DROP -1 _FCP-C @ FEEDC.HEAD-PRESENT !
        _FCP-C @ FEEDC.HEAD SOPCHECKPOINT.CONTENT-MS @
            _FCP-C @ FEEDC.PRIOR-CONTENT-MS !
        _FCP-C @ FEEDC.HEAD SOPCHECKPOINT.ORDER @
            _FCP-C @ FEEDC.ORDER !
        _FCP-C @ FEEDC.HEAD SOPCHECKPOINT.CURSOR-BLOB
        _FCP-C @ FEEDC.CURSOR-A _FCP-C @ FEEDC.CURSOR-U _FEEDC-BLOB-COPY
        ?DUP IF EXIT THEN
        _FCP-C @ FEEDC.HEAD SOPCHECKPOINT.LATEST-BLOB
        _FCP-C @ FEEDC.LATEST-A _FCP-C @ FEEDC.LATEST-U _FEEDC-BLOB-COPY
        ?DUP IF EXIT THEN
    ELSE
        STREAMS-SPOOL-S-NOT-FOUND <> IF FEEDC-S-FAILED EXIT THEN
    THEN
    _FCP-C @ FEEDC.RESOURCE @ HRES-STATE@ HRES-STATE-IDLE <> IF
        _FCP-C @ FEEDC.RESOURCE @ HRES-DECONFIGURE IF
            FEEDC-S-STATE EXIT
        THEN
    THEN
    _FCP-C @ FEEDC.SPEC 0
    _FCP-C @ FEEDC.BYTE-LIMIT @ STREAMS-OPCFG-TRANSFER-BOUND 1 MAX
    _FCP-C @ FEEDC.RESOURCE @ HRES-CONFIGURE IF FEEDC-S-STATE EXIT THEN
    _FCP-C @ FEEDC.CURSOR-A @ _FCP-C @ FEEDC.CURSOR-U @
        _FEEDC-CURSOR-PARSE 0= IF 2DROP 2DROP 2DROP 0 0 0 0 0 0 THEN
    4 PICK 3 PICK OR _FCP-C @ _FEEDC-HOLDS-HEAD? AND IF
        _FCP-C @ FEEDC.RESOURCE @ HRES-CONDITION! IF
            FEEDC-S-FAILED EXIT
        THEN
    ELSE
        2DROP 2DROP 2DROP
    THEN
    _FEEDC-STATE-PREPARED _FCP-C @ FEEDC.STATE !
    FEEDC-S-OK ;

\ ---------------------------------------------------------------------
\ The fetch, as an external I/O operation over the resource
\ ---------------------------------------------------------------------

: FEEDC-XIO-START  ( operation connector -- step-status )
    FEEDC.RESOURCE @ HRES-XIO-START ;
: FEEDC-XIO-POLL  ( operation connector -- step-status )
    FEEDC.RESOURCE @ HRES-XIO-POLL ;
: FEEDC-XIO-CANCEL  ( operation connector -- )
    FEEDC.RESOURCE @ HRES-XIO-CANCEL ;
: FEEDC-XIO-WIPE  ( operation connector -- )
    FEEDC.RESOURCE @ HRES-XIO-WIPE ;

\ ---------------------------------------------------------------------
\ COMMIT: the result as the subscription's next publication
\ ---------------------------------------------------------------------

VARIABLE _FCX-C
VARIABLE _FCX-N         \ items the feed lists
VARIABLE _FCX-M         \ distinct identities among them
VARIABLE _FCX-D         \ departures
VARIABLE _FCX-R         \ returns
VARIABLE _FCX-FEED
VARIABLE _FCX-FORMAT
VARIABLE _FCX-ITEMS     \ the new item table
VARIABLE _FCX-INDEX     \ item addresses, sorted by identity
VARIABLE _FCX-SCRATCH   \ the merge sort's second array
VARIABLE _FCX-LATEST
VARIABLE _FCX-DEPARTED
VARIABLE _FCX-RETURNED
VARIABLE _FCX-CURSOR
VARIABLE _FCX-CURSOR-U
VARIABLE _FCX-TITLE-A
VARIABLE _FCX-TITLE-U

: _FEEDC-OUTCOME!  ( outcome detail -- )
    _FCX-C @ FEEDC.DETAIL ! _FCX-C @ FEEDC.OUTCOME ! ;

: _FEEDC-FAIL  ( outcome detail -- status )
    _FEEDC-OUTCOME! FEEDC-S-FAILED ;

: _FEEDC-OLD-COUNT  ( -- n )
    _FCX-C @ FEEDC.LATEST-U @ STREAMS-OPLATEST-ENTRY-SIZE / ;

\ The decode, in the staging arena, of the body as FORMAT names it.
: _FEEDC-DECODE  ( body-a body-u format -- feed status )
    _FCX-C @ FEEDC.STAGE >R
    CASE
        SYN-FORMAT-JSON-FEED OF R> JSON-FEED-DECODE ENDOF
        SYN-FORMAT-ATOM-1 OF R> ATOM-FEED-DECODE ENDOF
        SYN-FORMAT-RSS-2 OF R> RSS-FEED-DECODE ENDOF
        >R 2DROP R> R> DROP 0 SYN-S-INVALID ROT
    ENDCASE ;

\ The feed's item count and item INDEX in its own model.
: _FEEDC-COUNT  ( -- n )
    _FCX-FEED @ _FCX-FORMAT @ CASE
        SYN-FORMAT-JSON-FEED OF SYN.FEED.COUNT @ ENDOF
        SYN-FORMAT-ATOM-1 OF ATOM.FEED.COUNT @ ENDOF
        SYN-FORMAT-RSS-2 OF RSS.FEED.COUNT @ ENDOF
        NIP 0 SWAP
    ENDCASE ;

: _FEEDC-PROJECT  ( index view -- status )
    SWAP _FCX-FEED @ _FCX-FORMAT @ CASE
        SYN-FORMAT-JSON-FEED OF SYN.FEED.ENTRY SWAP JSON-FEED-PROJECT-ITEM ENDOF
        SYN-FORMAT-ATOM-1 OF ATOM.FEED.ENTRY SWAP ATOM-FEED-PROJECT-ITEM ENDOF
        SYN-FORMAT-RSS-2 OF RSS.FEED.ITEM SWAP RSS-FEED-PROJECT-ITEM ENDOF
        >R 2DROP DROP R> SYN-S-INVALID SWAP
    ENDCASE ;

\ Decode the body: by its media type, or, for a generic XML type, as Atom
\ and else as RSS.
: _FEEDC-DECODE-BODY  ( -- status )
    _FCX-C @ FEEDC.STAGE CARENA-FREE
    _FCX-C @ FEEDC.BYTE-LIMIT @ STREAMS-OPCFG-TRANSFER-BOUND
        CARENA-CHUNK _FCX-C @ FEEDC.STAGE CARENA-INIT
    _FCX-C @ FEEDC.RESOURCE @ HRES-MEDIA@ 0= IF
        DROP FEEDC-O-MEDIA 0 _FEEDC-FAIL EXIT
    THEN
    SYN-MEDIA-FORMAT
    DUP SYN-FORMAT-XML = IF
        DROP
        _FCX-C @ FEEDC.RESOURCE @ HRES-BODY@ SYN-FORMAT-ATOM-1
            _FEEDC-DECODE
        DUP 0= IF DROP _FCX-FEED ! SYN-FORMAT-ATOM-1 _FCX-FORMAT !
            FEEDC-S-OK EXIT
        THEN
        2DROP
        _FCX-C @ FEEDC.STAGE CARENA-FREE
        _FCX-C @ FEEDC.BYTE-LIMIT @ STREAMS-OPCFG-TRANSFER-BOUND
            CARENA-CHUNK _FCX-C @ FEEDC.STAGE CARENA-INIT
        SYN-FORMAT-RSS-2
    THEN
    DUP _FCX-FORMAT !
    _FCX-C @ FEEDC.RESOURCE @ HRES-BODY@ ROT _FEEDC-DECODE
    DUP IF NIP FEEDC-O-DECODE SWAP _FEEDC-FAIL EXIT THEN
    DROP _FCX-FEED ! FEEDC-S-OK ;

\ ---------------------------------------------------------------------
\ Identity and fingerprint
\ ---------------------------------------------------------------------

CREATE _FCX-LENGTH 8 ALLOT

: _FEEDC-HASH-FIELD  ( a u -- )
    DUP _FCX-LENGTH ! _FCX-LENGTH 8 SHA3-256-ADD
    SHA3-256-ADD ;

\ The view's identity and fingerprint into ITEM.
: _FEEDC-IDENTIFY  ( item -- )
    >R
    SHA3-256-BEGIN
    _FCX-C @ FEEDC.VIEW SYN.PROJECTION.TITLE _FEEDC-HASH-FIELD
    _FCX-C @ FEEDC.VIEW SYN.PROJECTION.SUMMARY _FEEDC-HASH-FIELD
    _FCX-C @ FEEDC.VIEW SYN.PROJECTION.CONTENT _FEEDC-HASH-FIELD
    _FCX-C @ FEEDC.VIEW SYN.PROJECTION.URL _FEEDC-HASH-FIELD
    _FCX-C @ FEEDC.VIEW SYN.PROJECTION.PUBLISHED _FEEDC-HASH-FIELD
    _FCX-C @ FEEDC.VIEW SYN.PROJECTION.MODIFIED _FEEDC-HASH-FIELD
    R@ FEEDC-ITEM.FINGERPRINT SHA3-256-END
    _FCX-C @ FEEDC.VIEW SYN.PROJECTION.NATIVE-ID DUP 0= IF
        2DROP _FCX-C @ FEEDC.VIEW SYN.PROJECTION.URL
    THEN
    DUP 0= IF
        2DROP R@ FEEDC-ITEM.FINGERPRINT R@ FEEDC-ITEM.IDENTITY 32 MOVE
    ELSE
        R@ FEEDC-ITEM.IDENTITY SHA3-256-HASH
    THEN
    R> DROP ;

\ Item I of the feed, in the new table: its strings, identity and
\ fingerprint.
: _FEEDC-ITEM-FILL  ( i -- status )
    DUP FEEDC-ITEM-SIZE * _FCX-ITEMS @ + >R
    DUP R@ FEEDC-ITEM.ORDER !
    _FCX-C @ FEEDC.VIEW _FEEDC-PROJECT
    DUP IF R> DROP EXIT THEN DROP
    _FCX-C @ FEEDC.VIEW SYN.PROJECTION.TITLE R@ _FIT-TITLE + CARENA-SPAN!
    _FCX-C @ FEEDC.VIEW SYN.PROJECTION.URL R@ _FIT-LINK + CARENA-SPAN!
    _FCX-C @ FEEDC.VIEW SYN.PROJECTION.PUBLISHED DUP 0= IF
        2DROP _FCX-C @ FEEDC.VIEW SYN.PROJECTION.MODIFIED
    THEN R@ _FIT-TIME + CARENA-SPAN!
    _FCX-C @ FEEDC.VIEW SYN.PROJECTION.CONTENT DUP 0= IF
        2DROP _FCX-C @ FEEDC.VIEW SYN.PROJECTION.SUMMARY
    THEN R@ _FIT-BODY + CARENA-SPAN!
    R@ _FEEDC-IDENTIFY
    R> DROP SYN-S-OK ;

\ ---------------------------------------------------------------------
\ Sorting the items by identity: a stable bottom-up merge sort of their
\ addresses, so the first of two items sharing an identity comes first.
\ ---------------------------------------------------------------------

: _FEEDC-ID<=  ( item-a item-b -- flag )
    FEEDC-ITEM.IDENTITY 32 ROT FEEDC-ITEM.IDENTITY 32 COMPARE 0< 0= ;

VARIABLE _FMS-W
VARIABLE _FMS-I
VARIABLE _FMS-L
VARIABLE _FMS-M
VARIABLE _FMS-H
VARIABLE _FMS-A
VARIABLE _FMS-B
VARIABLE _FMS-K
VARIABLE _FMS-O

\ Merge SRC[L,M) and SRC[M,H) into DST[L,H).
: _FEEDC-MERGE  ( src dst -- )
    _FMS-B ! _FMS-A !
    _FMS-L @ _FMS-I ! _FMS-M @ _FMS-K ! _FMS-L @
    BEGIN DUP _FMS-H @ < WHILE
        _FMS-I @ _FMS-M @ < IF
            _FMS-K @ _FMS-H @ < IF
                _FMS-I @ CELLS _FMS-A @ + @
                _FMS-K @ CELLS _FMS-A @ + @ _FEEDC-ID<= 0=
            ELSE 0 THEN
        ELSE -1 THEN
        IF
            _FMS-K @ CELLS _FMS-A @ + @ 1 _FMS-K +!
        ELSE
            _FMS-I @ CELLS _FMS-A @ + @ 1 _FMS-I +!
        THEN
        OVER CELLS _FMS-B @ + !
        1+
    REPEAT DROP ;

\ Sort N item addresses in INDEX, with SCRATCH of the same size.
: _FEEDC-SORT  ( index scratch n -- )
    >R OVER _FMS-O ! 1 _FMS-W !
    BEGIN _FMS-W @ R@ < WHILE
        0 _FMS-L !
        BEGIN _FMS-L @ R@ < WHILE
            _FMS-L @ _FMS-W @ + R@ MIN _FMS-M !
            _FMS-M @ _FMS-W @ + R@ MIN _FMS-H !
            2DUP _FEEDC-MERGE
            _FMS-W @ 2* _FMS-L +!
        REPEAT
        SWAP
        _FMS-W @ 2* _FMS-W !
    REPEAT
    \ The last pass's output is now first: move it home if it is not.
    DROP DUP _FMS-O @ = IF DROP R> DROP EXIT THEN
    _FMS-O @ R> CELLS MOVE ;

\ ---------------------------------------------------------------------
\ Building the refresh: latest items, marks, departures and returns
\ ---------------------------------------------------------------------

: _FEEDC-INDEX@  ( k -- item ) CELLS _FCX-INDEX @ + @ ;

\ A bound on this response's cursor: its fields, and the prior cursor's
\ that a 304 keeps.
: _FEEDC-CURSOR-BOUND  ( -- bytes )
    _FCX-C @ FEEDC.RESOURCE @ HRES-ETAG@ DROP NIP
    _FCX-C @ FEEDC.RESOURCE @ HRES-LAST-MODIFIED@ DROP NIP
    _FCX-C @ FEEDC.RESOURCE @ HRES-EFFECTIVE-URI$ NIP
    _FEEDC-CURSOR-BYTES _FCX-C @ FEEDC.CURSOR-U @ + ;

\ The refresh's working memory: TABLE-BYTES of tables, then the cursor.
: _FEEDC-WORK  ( table-bytes -- status )
    DUP _FEEDC-CURSOR-BOUND +
    DUP _FCX-C @ FEEDC.WORK-U !
    _FEEDC-ALLOCATE DUP _FCX-C @ FEEDC.WORK-A !
    DUP 0= IF
        2DROP 0 _FCX-C @ FEEDC.WORK-U ! FEEDC-O-MEMORY 0 _FEEDC-FAIL EXIT
    THEN
    + _FCX-CURSOR ! FEEDC-S-OK ;

\ The tables of a content refresh, sized to it: the sort's two address
\ arrays, the latest table, the departures and the returns.
: _FEEDC-TABLES  ( -- status )
    _FCX-N @ CELLS 2*
    _FCX-N @ STREAMS-OPLATEST-ENTRY-SIZE * +
    _FEEDC-OLD-COUNT STREAMS-SPOOL-DEPARTED-ENTRY-SIZE * +
    _FCX-N @ STREAMS-SPOOL-RETURNED-ENTRY-SIZE * +
    _FEEDC-WORK ?DUP IF EXIT THEN
    _FCX-C @ FEEDC.WORK-A @
    DUP _FCX-INDEX ! _FCX-N @ CELLS +
    DUP _FCX-SCRATCH ! _FCX-N @ CELLS +
    DUP _FCX-LATEST ! _FCX-N @ STREAMS-OPLATEST-ENTRY-SIZE * +
    DUP _FCX-DEPARTED ! _FEEDC-OLD-COUNT STREAMS-SPOOL-DEPARTED-ENTRY-SIZE * +
    _FCX-RETURNED !
    FEEDC-S-OK ;

VARIABLE _FCB-NM

\ The resume cursor of this response: its validators and effective URI.
\ A 304 that leaves out a validator keeps the one it answered.
: _FEEDC-CURSOR-BUILD  ( not-modified? -- )
    _FCB-NM !
    _FCX-C @ FEEDC.CURSOR-A @ _FCX-C @ FEEDC.CURSOR-U @
        _FEEDC-CURSOR-PARSE 0= IF 2DROP 2DROP 2DROP 0 0 0 0 0 0 THEN
    2DROP
    _FCX-CURSOR @ _FCB-A !
    2SWAP
    _FCX-C @ FEEDC.RESOURCE @ HRES-ETAG@ IF
        2SWAP 2DROP
    ELSE
        2DROP _FCB-NM @ 0= IF 2DROP 0 0 THEN
    THEN _FEEDC-CURSOR-PUT
    _FCX-C @ FEEDC.RESOURCE @ HRES-LAST-MODIFIED@ IF
        2SWAP 2DROP
    ELSE
        2DROP _FCB-NM @ 0= IF 2DROP 0 0 THEN
    THEN _FEEDC-CURSOR-PUT
    _FCX-C @ FEEDC.RESOURCE @ HRES-EFFECTIVE-URI$ _FEEDC-CURSOR-PUT
    _FCB-A @ _FCX-CURSOR @ - _FCX-CURSOR-U ! ;

\ ITEM is new: first listed now.
: _FEEDC-MARK-NEW  ( item -- status )
    FEEDC-MARK-NEW OVER FEEDC-ITEM.MARK !
    _FCX-C @ FEEDC.NOW @ SWAP FEEDC-ITEM.FIRST-MS !
    FEEDC-S-OK ;

\ Mark ITEM against the prior latest items and the departed rows, take
\ its first-listed time, and note a return.  A subscription with no head
\ has no rows.
: _FEEDC-MARK  ( item -- status )
    >R
    R@ FEEDC-ITEM.IDENTITY
    _FCX-C @ FEEDC.LATEST-A @ _FEEDC-OLD-COUNT STREAMS-SPOOL-LATEST-ENTRY
    ?DUP IF
        DUP STREAMS-OPLATEST-FIRST-MS + @ R@ FEEDC-ITEM.FIRST-MS !
        STREAMS-OPLATEST-FINGERPRINT + 32
    ELSE
        _FCX-C @ FEEDC.HEAD-PRESENT @ 0= IF R> _FEEDC-MARK-NEW EXIT THEN
        _FCX-C @ FEEDC.CONNECTOR SCON.ID R@ FEEDC-ITEM.IDENTITY
        _FCX-C @ FEEDC.VALUE
        _FCX-C @ FEEDC.SPOOL @ _FCX-C @ FEEDC.SPOOL-WORK @
        STREAMS-SPOOL-DEPARTED@
        DUP STREAMS-SPOOL-S-NOT-FOUND = IF
            DROP R> _FEEDC-MARK-NEW EXIT
        THEN
        ?DUP IF R> DROP FEEDC-O-STORE SWAP _FEEDC-FAIL EXIT THEN
        R@ FEEDC-ITEM.IDENTITY
            _FCX-R @ STREAMS-SPOOL-RETURNED-ENTRY-SIZE * _FCX-RETURNED @ +
            32 MOVE
        1 _FCX-R +!
        _FCX-C @ FEEDC.VALUE STREAMS-OI-SEEN-VALUE-FIRST-MS@
            R@ FEEDC-ITEM.FIRST-MS !
        _FCX-C @ FEEDC.VALUE STREAMS-OI-SEEN-VALUE-FINGERPRINT 32
    THEN
    R@ FEEDC-ITEM.FINGERPRINT 32 COMPARE IF
        FEEDC-MARK-CHANGED
    ELSE
        FEEDC-MARK-SEEN
    THEN R@ FEEDC-ITEM.MARK !
    R> DROP FEEDC-S-OK ;

\ The latest table from the sorted items, the first of each identity;
\ a later item sharing an identity is dropped from the items.
: _FEEDC-LATEST-BUILD  ( -- status )
    0 _FCX-M ! 0 _FCX-R !
    0
    BEGIN DUP _FCX-N @ < WHILE
        DUP _FEEDC-INDEX@
        _FCX-M @ IF
            DUP FEEDC-ITEM.IDENTITY 32
            _FCX-M @ 1- STREAMS-OPLATEST-ENTRY-SIZE * _FCX-LATEST @ +
                STREAMS-OPLATEST-ITEM + 32 COMPARE 0=
        ELSE 0 THEN
        IF
            FEEDC-MARK-DUPLICATE SWAP FEEDC-ITEM.MARK !
        ELSE
            DUP _FEEDC-MARK DUP IF NIP NIP EXIT THEN DROP
            _FCX-M @ STREAMS-OPLATEST-ENTRY-SIZE * _FCX-LATEST @ + >R
            DUP FEEDC-ITEM.IDENTITY R@ STREAMS-OPLATEST-ITEM + 32 MOVE
            DUP FEEDC-ITEM.FINGERPRINT
                R@ STREAMS-OPLATEST-FINGERPRINT + 32 MOVE
            FEEDC-ITEM.FIRST-MS @ R> STREAMS-OPLATEST-FIRST-MS + !
            1 _FCX-M +!
        THEN
        1+
    REPEAT DROP
    FEEDC-S-OK ;

\ Prior latest items the new table no longer lists: their departures,
\ last listed by the prior content refresh.
: _FEEDC-DEPARTURES-BUILD  ( -- )
    0 _FCX-D !
    0
    BEGIN DUP _FEEDC-OLD-COUNT < WHILE
        DUP STREAMS-OPLATEST-ENTRY-SIZE * _FCX-C @ FEEDC.LATEST-A @ +
        DUP STREAMS-OPLATEST-ITEM + _FCX-LATEST @ _FCX-M @
            STREAMS-SPOOL-LATEST-FIND 0= IF
            _FCX-D @ STREAMS-SPOOL-DEPARTED-ENTRY-SIZE * _FCX-DEPARTED @ + >R
            DUP STREAMS-OPLATEST-ITEM + R@ STREAMS-SPOOL-DEPARTED-ITEM + 32 MOVE
            DUP STREAMS-OPLATEST-FINGERPRINT +
                R@ STREAMS-SPOOL-DEPARTED-FINGERPRINT + 32 MOVE
            DUP STREAMS-OPLATEST-FIRST-MS + @
                R@ STREAMS-SPOOL-DEPARTED-FIRST-MS + !
            _FCX-C @ FEEDC.PRIOR-CONTENT-MS @
                R@ STREAMS-SPOOL-DEPARTED-FIRST-MS + @ MAX
                R> STREAMS-SPOOL-DEPARTED-LAST-MS + !
            1 _FCX-D +!
        THEN
        DROP 1+
    REPEAT DROP ;

\ The newest item's title: the first item in the feed that has one.
: _FEEDC-TITLE  ( -- )
    0 _FCX-TITLE-A ! 0 _FCX-TITLE-U !
    0
    BEGIN DUP _FCX-N @ < WHILE
        DUP FEEDC-ITEM-SIZE * _FCX-ITEMS @ + FEEDC-ITEM.TITLE$
        DUP IF _FCX-TITLE-U ! _FCX-TITLE-A ! DROP EXIT THEN
        2DROP 1+
    REPEAT DROP ;

\ ---------------------------------------------------------------------
\ Publication
\ ---------------------------------------------------------------------

\ The commit descriptor of this refresh: its OUTCOME and cursor.
: _FEEDC-DESCRIBE  ( outcome -- status )
    _FCX-C @ FEEDC.COMMIT STREAMS-SPOOL-SUBSCRIPTION-INIT IF
        DROP FEEDC-O-STORE STREAMS-SPOOL-S-INVALID _FEEDC-FAIL EXIT
    THEN
    _FCX-C @ FEEDC.COMMIT >R
    R@ SPOOLSUB.OUTCOME !
    _FCX-C @ FEEDC.CONNECTOR SCON.ID R@ SPOOLSUB.CONNECTOR-ID RID-COPY
    _FCX-C @ FEEDC.CONNECTOR SCON.REVISION @ R@ SPOOLSUB.REVISION !
    _FCX-C @ FEEDC.NOW @ R@ SPOOLSUB.NOW-MS !
    _FCX-CURSOR @ R@ SPOOLSUB.CURSOR-A !
    _FCX-CURSOR-U @ R> SPOOLSUB.CURSOR-U !
    FEEDC-S-OK ;

\ Publish the descriptor.  A refusal for room names the bytes the store
\ needed, as its capacity report gives them.
: _FEEDC-PUBLISH  ( -- status )
    _FCX-C @ FEEDC.COMMIT
    _FCX-C @ FEEDC.SPOOL @ _FCX-C @ FEEDC.SPOOL-WORK @
    STREAMS-SPOOL-SUBSCRIPTION-COMMIT
    DUP STREAMS-SPOOL-S-OK = IF DROP FEEDC-S-OK EXIT THEN
    DUP STREAMS-SPOOL-S-FULL-BYTES <> IF FEEDC-O-STORE SWAP _FEEDC-FAIL EXIT THEN
    DROP
    _FCX-C @ FEEDC.CAPACITY
    _FCX-C @ FEEDC.SPOOL @ _FCX-C @ FEEDC.SPOOL-WORK @
    STREAMS-SPOOL-CAPACITY STREAMS-SPOOL-S-OK = IF
        _FCX-C @ FEEDC.CAPACITY SPOOLCAP.ROOM-NEEDED @
    ELSE
        0
    THEN
    FEEDC-O-CAPACITY SWAP _FEEDC-FAIL ;

\ A 304 to the conditional request: the items stay, and the refresh is
\ recorded with the validators it answered.
: _FEEDC-UNCHANGED  ( -- status )
    0 _FEEDC-WORK ?DUP IF EXIT THEN
    -1 _FEEDC-CURSOR-BUILD
    STREAMS-OPCHECKPOINT-OUTCOME-NOT-MODIFIED _FEEDC-DESCRIBE
    ?DUP IF EXIT THEN
    _FEEDC-PUBLISH ?DUP IF EXIT THEN
    FEEDC-O-NOT-MODIFIED 0 _FEEDC-OUTCOME!
    FEEDC-S-OK ;

\ The decoded feed's items, in feed order, into the new item table and
\ the identity index.
: _FEEDC-ITEMS-FILL  ( -- status )
    0
    BEGIN DUP _FCX-N @ < WHILE
        DUP _FEEDC-ITEM-FILL ?DUP IF
            NIP FEEDC-O-DECODE SWAP _FEEDC-FAIL EXIT
        THEN
        DUP FEEDC-ITEM-SIZE * _FCX-ITEMS @ +
            OVER CELLS _FCX-INDEX @ + !
        1+
    REPEAT DROP
    FEEDC-S-OK ;

\ The refresh's tables, as the commit descriptor's.
: _FEEDC-DESCRIBE-CONTENT  ( -- status )
    STREAMS-OPCHECKPOINT-OUTCOME-CONTENT _FEEDC-DESCRIBE
    ?DUP IF EXIT THEN
    _FCX-C @ FEEDC.COMMIT >R
    _FCX-TITLE-A @ R@ SPOOLSUB.TITLE-A !
    _FCX-TITLE-U @ R@ SPOOLSUB.TITLE-U !
    _FCX-LATEST @ R@ SPOOLSUB.LATEST-A !
    _FCX-M @ STREAMS-OPLATEST-ENTRY-SIZE * R@ SPOOLSUB.LATEST-U !
    _FCX-DEPARTED @ R@ SPOOLSUB.DEPARTED-A !
    _FCX-D @ R@ SPOOLSUB.DEPARTED-N !
    _FCX-RETURNED @ R@ SPOOLSUB.RETURNED-A !
    _FCX-R @ R> SPOOLSUB.RETURNED-N !
    FEEDC-S-OK ;

\ The published refresh's items replace the last ones: the staging arena
\ becomes the items'.
: _FEEDC-ADOPT  ( -- )
    _FCX-C @ _FEEDC-FREE-ITEMS
    _FCX-C @ FEEDC.STAGE _FCX-C @ FEEDC.ARENA CARENA-SIZE MOVE
    _FCX-C @ FEEDC.STAGE CARENA-SIZE 0 FILL
    _FCX-ITEMS @ _FCX-C @ FEEDC.ITEMS !
    _FCX-N @ _FCX-C @ FEEDC.ITEM-COUNT !
    _FCX-C @ FEEDC.COMMIT SPOOLSUB.ORDER @ _FCX-C @ FEEDC.ITEMS-ORDER !
    _FCX-C @ FEEDC.NOW @ _FCX-C @ FEEDC.ITEMS-MS ! ;

\ A feed: decode it, build the refresh and publish it.
: _FEEDC-CONTENT  ( -- status )
    _FEEDC-DECODE-BODY ?DUP IF EXIT THEN
    _FEEDC-COUNT _FCX-N !
    _FCX-N @ FEEDC-ITEM-SIZE * _FCX-C @ FEEDC.STAGE CARENA-ALLOT
    ?DUP IF NIP FEEDC-O-MEMORY SWAP _FEEDC-FAIL EXIT THEN
    _FCX-ITEMS !
    _FEEDC-TABLES ?DUP IF EXIT THEN
    _FEEDC-ITEMS-FILL ?DUP IF EXIT THEN
    _FCX-INDEX @ _FCX-SCRATCH @ _FCX-N @ _FEEDC-SORT
    _FEEDC-LATEST-BUILD ?DUP IF EXIT THEN
    _FEEDC-DEPARTURES-BUILD
    _FEEDC-TITLE
    0 _FEEDC-CURSOR-BUILD
    _FEEDC-DESCRIBE-CONTENT ?DUP IF EXIT THEN
    _FEEDC-PUBLISH ?DUP IF EXIT THEN
    _FEEDC-ADOPT
    FEEDC-O-CONTENT 0 _FEEDC-OUTCOME!
    FEEDC-S-OK ;

\ The resource's result: content, a 304, or a failure of the fetch.  A
\ result its owner already took is no longer there to commit.
: _FEEDC-DISPATCH  ( -- status )
    _FCX-C @ FEEDC.RESOURCE @ HRES-OUTCOME@
    _FCX-C @ FEEDC.RESOURCE @ HRES-STATE@ HRES-STATE-RESULT = IF
        DUP HRES-O-OK = IF DROP _FEEDC-CONTENT EXIT THEN
        DUP HRES-O-NOT-MODIFIED = IF DROP _FEEDC-UNCHANGED EXIT THEN
    ELSE
        DUP HRES-O-OK = OVER HRES-O-NOT-MODIFIED = OR IF
            DROP FEEDC-S-STATE EXIT
        THEN
    THEN
    DUP HRES-O-MEDIA = IF
        DROP FEEDC-O-MEDIA _FCX-C @ FEEDC.RESOURCE @ HRES-MEDIA-STATUS@
        _FEEDC-FAIL EXIT
    THEN
    FEEDC-O-HTTP SWAP _FEEDC-FAIL ;

\ Turn the fetch's result into the subscription's next publication.  Call
\ it once the operation has its result and before its owner takes it.
\ FEEDC-OUTCOME@ then tells how the refresh ended; the prior head's copies
\ and the working memory are given back whatever the end.
: FEEDC-COMMIT  ( connector -- status )
    DUP FEEDC-VALID? 0= IF DROP FEEDC-S-INVALID EXIT THEN
    DUP FEEDC.STATE @ _FEEDC-STATE-PREPARED <> IF
        DROP FEEDC-S-STATE EXIT
    THEN
    DUP FEEDC.RESOURCE @ HRES-STATE@ HRES-STATE-ACTIVE = IF
        DROP FEEDC-S-STATE EXIT
    THEN
    _FCX-C !
    _FEEDC-STATE-IDLE _FCX-C @ FEEDC.STATE !
    FEEDC-O-NONE 0 _FEEDC-OUTCOME!
    0 _FCX-N ! 0 _FCX-M ! 0 _FCX-D ! 0 _FCX-R !
    0 _FCX-CURSOR ! 0 _FCX-CURSOR-U !
    _FEEDC-DISPATCH
    _FCX-C @ _FEEDC-FREE-PRIOR
    _FCX-C @ FEEDC.STAGE CARENA-FREE ;

\ ---------------------------------------------------------------------
\ Items as ingress events
\ ---------------------------------------------------------------------

VARIABLE _FCE-C
VARIABLE _FCE-E
VARIABLE _FCE-I

\ Build item INDEX's ingress event in the caller's EVENT.  Its identity is
\ the item's version, the SHA3-256 of the connector, the item's identity
\ and its fingerprint, so a refresh that lists the item unchanged builds
\ the same event; its sequence is the item's place in the feed, its time
\ the refresh's, and it borrows the item's body.
\ The flow that admits it seals it.  It is valid while the items are; a
\ duplicate has none.
: FEEDC-ITEM-EVENT  ( index event connector -- status )
    DUP FEEDC-VALID? 0= IF DROP 2DROP FEEDC-S-INVALID EXIT THEN
    DUP _FCE-C ! SWAP _FCE-E !
    FEEDC-ITEM DUP 0= IF DROP FEEDC-S-INVALID EXIT THEN
    DUP _FCE-I !
    FEEDC-ITEM.MARK @ FEEDC-MARK-DUPLICATE = IF FEEDC-S-INVALID EXIT THEN
    _FCE-E @ STREAMS-EVENT-INIT STREAMS-FLOW-S-OK <> IF
        FEEDC-S-INVALID EXIT
    THEN
    SHA3-256-BEGIN
    _FCE-C @ FEEDC.CONNECTOR SCON.ID RID-SIZE SHA3-256-ADD
    _FCE-I @ FEEDC-ITEM.IDENTITY 32 SHA3-256-ADD
    _FCE-I @ FEEDC-ITEM.FINGERPRINT 32 SHA3-256-ADD
    _FCE-E @ SEVT.EVENT-ID SHA3-256-END
    _FCE-E @ SEVT.EVENT-ID _FCE-E @ SEVT.CORRELATION-ID RID-COPY
    _FCE-E @ SEVT.EVENT-ID _FCE-E @ SEVT.IDEMPOTENCY-ID RID-COPY
    STREAMS-MEDIA-FEED-ITEM _FCE-E @ SEVT.MEDIA !
    _FCE-I @ FEEDC-ITEM.ORDER @ _FCE-E @ SEVT.SEQUENCE !
    _FCE-C @ FEEDC.ITEMS-MS @ _FCE-E @ SEVT.RECEIVED-MS !
    _FCE-I @ FEEDC-ITEM.BODY$ _FCE-E @ STREAMS-EVENT-BORROW
    STREAMS-FLOW-S-OK = IF FEEDC-S-OK ELSE FEEDC-S-INVALID THEN ;
