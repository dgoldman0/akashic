\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ streams.f - feed sources and their events, beside the Bluesky page
\ =====================================================================
\ Streams keeps its user's feed sources in the SR3 store in its home's
\ folder (feed-sources.f): each is an input connector whose subscription
\ remembers what its feed last listed.  The Timeline shows the items of
\ every source's last refresh, newest first, marked New or Changed against
\ what the source listed before.  Refreshes run through Desk's external
\ I/O service one at a time, when the user asks or, for a source set to
\ refresh when Streams opens, as it opens; closing Streams cancels a fetch
\ under way.  The composition lends the HTTPS ports a fetch leases
\ (streams-online.f); the ordinary entry lends none, so its sources show
\ what they last held and do not refresh.
\
\ The public Bluesky author page, its local context and search keep
\ their own views until Bluesky authors become sources.  Streams starts
\ network work only when its user asks or set a source to refresh as
\ Streams opens, and never from an Observe surface.
\
\ Posts go out from Pad, to the Bluesky destination a Practice binds
\ (bluesky-destination.f).  Pad asks for resource.send with the
\ destination, an exact version of a document and its text; Desk reviews
\ it with the person; and on Send Streams' Bluesky destination
\ (post-destination.f) admits it into the outbox of the sources' store
\ and carries it out as the account Desk lends.  Streams then asks
\ Library to record the delivery on the document.  The destination is a
\ later root: Streams loads it the first time a person sends a post or
\ reads a delivery, so a system where nobody posts never loads it.
\ =====================================================================

PROVIDED akashic-tui-streams

REQUIRE ../../app-desc.f
REQUIRE ../../app-shell.f
REQUIRE ../../uidl-tui.f
REQUIRE ../../draw.f
REQUIRE ../../region.f
REQUIRE ../../keys.f
REQUIRE ../../widget.f
REQUIRE ../../widgets/prompt.f
REQUIRE ../../widgets/dialog.f
REQUIRE ../../widgets/list.f
REQUIRE ../../../utils/string.f
REQUIRE ../../../utils/memory-span.f
REQUIRE ../../../atproto/feed-model.f
REQUIRE ../../../text/utf8.f
REQUIRE ../../../text/syntax.f
REQUIRE ../../../runtime/state-layout.f
REQUIRE ../../../interop/capability.f
REQUIRE ../../../interop/request-bus.f
REQUIRE ../../../interop/endpoint.f
REQUIRE ../../../interop/place-resource.f
REQUIRE ../../../utils/fs/place-folder.f
REQUIRE ../../../interop/resource.f
REQUIRE ../../../interop/qualified-locator.f
REQUIRE ../../../interop/exact-version.f
REQUIRE ../../../interop/intent.f
REQUIRE ../../../runtime/practice-binding.f
REQUIRE ../../../atproto/handle.f
REQUIRE ../../../utils/record-table.f
REQUIRE ../../../interop/schema-common.f
REQUIRE ../../../net/external-io.f
REQUIRE ../../../math/random.f
REQUIRE ../../../math/sha3.f
REQUIRE ../../../utils/datetime.f
REQUIRE ../../../utils/later-root.f
REQUIRE public-provider.f
REQUIRE feed-sources.f
REQUIRE destination.f
REQUIRE bluesky-destination.f
REQUIRE site-destination.f
REQUIRE ../../../atproto/account-service.f
REQUIRE ../../../interop/change-feed.f
REQUIRE delivery-log.f
REQUIRE site-route.f

\ The Burrow extension is deliberately preloaded by Rabbit-capable product
\ profiles.  The canonical Desktop can still compile the ordinary Streams
\ applet without packaging that source closure, whose default-image admission
\ remains blocked by the immutable MP64FS reserve.
[DEFINED] STREAMS-BURROW-CAPABILITY-COUNT [IF]
    -1
[ELSE]
    0
[THEN]
CONSTANT _STM-BURROW-BUILD?

BFM-TEXT-CAP CONSTANT _STM-PROMPT-CAP
96 CONSTANT _STM-QUERY-CAP

\ The posts Streams asks the public provider for in a page: it requests
\ this many, and the feed capability declares the page's list to hold at
\ most this many.
8 CONSTANT STREAMS-PAGE-ITEMS

\ The bounds Streams' capabilities declare for a page's cursor and for a
\ post's times.  The feed model keeps a cursor and times of any length;
\ a longer one makes a capability's output fail its declared schema.
4096 CONSTANT _STM-CAP-CURSOR-MAX
64 CONSTANT _STM-CAP-DATETIME-MAX

\ A post's card: its author and time, its text, and whether it replies.
3 CONSTANT _STM-CARD-FIELDS
\ An event's card: its mark, source and time, its title, and its link.
3 CONSTANT _STM-EVENT-FIELDS
\ A source's card: its label, its kind and settings, its URL, its last
\ refresh, and its newest title.  Its check box says whether it is enabled.
5 CONSTANT _STM-SOURCE-FIELDS
\ A Burrow's card: the Burrow, its state, its collection, its scope, its
\ profile, its peers and services, and its cleanup and last result.
7 CONSTANT _STM-BURROW-FIELDS

0 CONSTANT _STM-PM-NONE
1 CONSTANT _STM-PM-SEARCH
2 CONSTANT _STM-PM-ACTOR
3 CONSTANT _STM-PM-SOURCE-URL
4 CONSTANT _STM-PM-SOURCE-LABEL

\ The views: the Bluesky page and a post's context, the Timeline of the
\ sources' events, the sources, the Burrows, and the drafts not posted.
0 CONSTANT _STM-V-BLUESKY
1 CONSTANT _STM-V-THREAD
2 CONSTANT _STM-V-TIMELINE
3 CONSTANT _STM-V-SOURCES
4 CONSTANT _STM-V-BURROW
5 CONSTANT _STM-V-DRAFTS

0 CONSTANT _STM-LIVE-OFFLINE
1 CONSTANT _STM-LIVE-NEEDS-ACTOR
2 CONSTANT _STM-LIVE-READY
3 CONSTANT _STM-LIVE-ACTIVE
4 CONSTANT _STM-LIVE-SUCCEEDED
5 CONSTANT _STM-LIVE-FAILED
6 CONSTANT _STM-LIVE-BUSY

0 CONSTANT _STM-SOURCE-NONE
1 CONSTANT _STM-SOURCE-INJECTED
2 CONSTANT _STM-SOURCE-PUBLIC
3 CONSTANT _STM-SOURCE-AUTHENTICATED

60000 CONSTANT _STM-REFRESH-TIMEOUT-MS
-4801 CONSTANT _STM-E-CLEANUP

VARIABLE _STM-CURRENT-STATE
VARIABLE _STM-CURRENT-INSTANCE
0 _STM-CURRENT-STATE ! 0 _STM-CURRENT-INSTANCE !

CMP-LAYOUT-BEGIN
_STM-CURRENT-STATE CMP-CELL: _STM-E-BODY
_STM-CURRENT-STATE CMP-CELL: _STM-E-SBAR
_STM-CURRENT-STATE CMP-CELL: _STM-E-SBAR-ACCOUNT
_STM-CURRENT-STATE CMP-CELL: _STM-E-SBAR-VIEW
_STM-CURRENT-STATE CMP-CELL: _STM-E-SBAR-STATE
_STM-CURRENT-STATE CMP-CELL: _STM-E-SBAR-BURROW
_STM-CURRENT-STATE 40 CMP-FIELD: _STM-PANEL
_STM-CURRENT-STATE CMP-CELL: _STM-PANEL-RGN
_STM-CURRENT-STATE CMP-CELL: _STM-PROMPT
_STM-CURRENT-STATE CMP-CELL: _STM-PROMPT-RGN
_STM-CURRENT-STATE CMP-CELL: _STM-PROMPT-MODE
_STM-CURRENT-STATE _STM-PROMPT-CAP CMP-FIELD: _STM-PROMPT-BUF
_STM-CURRENT-STATE CMP-CELL: _STM-VIEW
_STM-CURRENT-STATE CMP-CELL: _STM-SELECTED
_STM-CURRENT-STATE CMP-CELL: _STM-BLUESKY-LIST
_STM-CURRENT-STATE CMP-CELL: _STM-BLUESKY-RGN
_STM-CURRENT-STATE CMP-CELL: _STM-EVENTS-LIST
_STM-CURRENT-STATE CMP-CELL: _STM-EVENTS-RGN
_STM-CURRENT-STATE CMP-CELL: _STM-EVENT-SELECTED
_STM-CURRENT-STATE LST-COLUMN-SIZE _STM-EVENT-FIELDS * CMP-FIELD: _STM-EVENT-COLUMNS
_STM-CURRENT-STATE CMP-CELL: _STM-THREAD-LIST
_STM-CURRENT-STATE CMP-CELL: _STM-THREAD-RGN
_STM-CURRENT-STATE LST-COLUMN-SIZE _STM-CARD-FIELDS * CMP-FIELD: _STM-CARD-COLUMNS
_STM-CURRENT-STATE CMP-CELL: _STM-SOURCES-LIST
_STM-CURRENT-STATE CMP-CELL: _STM-SOURCES-RGN
_STM-CURRENT-STATE LST-COLUMN-SIZE _STM-SOURCE-FIELDS * CMP-FIELD: _STM-SOURCE-COLUMNS
_STM-CURRENT-STATE CMP-CELL: _STM-THREAD-ROOT-U
_STM-CURRENT-STATE BFM-URI-CAP CMP-FIELD: _STM-THREAD-ROOT-BUF
_STM-CURRENT-STATE _STM-QUERY-CAP CMP-FIELD: _STM-SEARCH-BUF
_STM-CURRENT-STATE CMP-CELL: _STM-SEARCH-U
_STM-CURRENT-STATE CMP-CELL: _STM-SEARCH-MATCH-N
\ The home's folder, which holds the sources' store: its instance and
\ volume path, bound once as the instance opens.
_STM-CURRENT-STATE CMP-CELL: _STM-FOLDER-VFS
_STM-CURRENT-STATE CMP-CELL: _STM-FOLDER-U
_STM-CURRENT-STATE VFS-PATH-MAX CMP-FIELD: _STM-FOLDER
\ The feed sources: their owner, how its store opened, the composition's
\ binding table and the binding lent to this instance, and whether the
\ sources can refresh.
_STM-CURRENT-STATE FEEDSRC-SIZE CMP-FIELD: _STM-FEEDS
_STM-CURRENT-STATE CMP-CELL: _STM-FEEDS-STATUS
_STM-CURRENT-STATE CMP-CELL: _STM-FEED-BINDING
_STM-CURRENT-STATE CMP-CELL: _STM-FEED-LEASE
_STM-CURRENT-STATE CMP-CELL: _STM-FEED-ONLINE
\ The web listener the site is served on, while it is.
_STM-CURRENT-STATE CMP-CELL: _STM-SITE-LISTENER
\ The Bluesky destination, which posts through the outbox of the sources'
\ store: its owner on the heap while it is open, or 0, and how far a load
\ of its module that a review asked for has come; the posts whose
\ delivery Library is yet to record; and what Streams asks of another
\ owner, one request at a time: the request, that it completed, what it
\ asks, and when to ask again.
_STM-CURRENT-STATE CMP-CELL: _STM-DEST-OWNER
_STM-CURRENT-STATE CMP-CELL: _STM-DEST-WANT
_STM-CURRENT-STATE CMP-CELL: _STM-SITE-DEST-OWNER
_STM-CURRENT-STATE CMP-CELL: _STM-SITE-DEST-WANT
_STM-CURRENT-STATE SWDC-SIZE CMP-FIELD: _STM-SITE-DEST-CFG
_STM-CURRENT-STATE CMP-CELL: _STM-NEW-KIND
_STM-CURRENT-STATE CMP-CELL: _STM-EDIT-KIND
_STM-CURRENT-STATE RTAB-SIZE CMP-FIELD: _STM-POSTED
_STM-CURRENT-STATE SDLOG-SIZE CMP-FIELD: _STM-DLOG
_STM-CURRENT-STATE RTAB-SIZE CMP-FIELD: _STM-FEED-HELD
_STM-CURRENT-STATE CMP-CELL: _STM-ASK-REQ
_STM-CURRENT-STATE CMP-CELL: _STM-ASK-DONE
_STM-CURRENT-STATE CMP-CELL: _STM-ASK-STEP
_STM-CURRENT-STATE CMP-CELL: _STM-ASK-AT
\ A capability's qualified locator, read or being written, and a
\ binding's, read to find the destination the Practice binds.
_STM-CURRENT-STATE QLOC-SIZE CMP-FIELD: _STM-CAP-LOC
_STM-CURRENT-STATE QLOC-SIZE CMP-FIELD: _STM-BOUND-LOC
\ What the person asked that is still to ask, the draft it names, the
\ generation a new draft is made at; and the drafts list: the
\ collection's state its pages are read at, the next page's cursor, its
\ rows, how it stands, its selection and its cards.
_STM-CURRENT-STATE CMP-CELL: _STM-WANT
_STM-CURRENT-STATE RID-SIZE CMP-FIELD: _STM-WANT-RID
_STM-CURRENT-STATE CMP-CELL: _STM-GENERATION
_STM-CURRENT-STATE CMP-CELL: _STM-COLLECTION-REV
_STM-CURRENT-STATE RID-SIZE CMP-FIELD: _STM-COLLECTION-SEAL
_STM-CURRENT-STATE CMP-CELL: _STM-AFTER
_STM-CURRENT-STATE RTAB-SIZE CMP-FIELD: _STM-DRAFTS
_STM-CURRENT-STATE CMP-CELL: _STM-DRAFTS-STATE
_STM-CURRENT-STATE CMP-CELL: _STM-DRAFT-SELECTED
_STM-CURRENT-STATE CMP-CELL: _STM-DRAFTS-LIST
_STM-CURRENT-STATE CMP-CELL: _STM-DRAFTS-RGN
_STM-CURRENT-STATE LST-COLUMN-SIZE 2 * CMP-FIELD: _STM-DRAFT-COLUMNS
\ A capability's resource reference, parsed or being written.
_STM-CURRENT-STATE RREF-SIZE CMP-FIELD: _STM-CAP-RREF
_STM-CURRENT-STATE CMP-CELL: _STM-SOURCE-SELECTED
_STM-CURRENT-STATE RID-SIZE CMP-FIELD: _STM-SOURCE-PENDING-RID
_STM-CURRENT-STATE CMP-CELL: _STM-SOURCE-PENDING-REVISION
_STM-CURRENT-STATE CMP-CELL: _STM-SOURCE-PENDING-ARMED
_STM-CURRENT-STATE BFM-FEED-SIZE CMP-FIELD: _STM-FEED
_STM-CURRENT-STATE CMP-CELL: _STM-FEED-READY
_STM-CURRENT-STATE CMP-CELL: _STM-FEED-STATUS
_STM-CURRENT-STATE CMP-CELL: _STM-FEED-SOURCE
_STM-CURRENT-STATE RID-SIZE CMP-FIELD: _STM-FEED-CONNECTOR-ID
_STM-CURRENT-STATE CMP-CELL: _STM-FEED-CONNECTOR-REVISION
_STM-CURRENT-STATE CMP-CELL: _STM-FEED-SEQUENCE
_STM-CURRENT-STATE CMP-CELL: _STM-XIO-SERVICE
_STM-CURRENT-STATE CMP-CELL: _STM-PUBLIC-FACTORY-XT
_STM-CURRENT-STATE CMP-CELL: _STM-PUBLIC-PROVIDER
_STM-CURRENT-STATE XIO-OP-SIZE CMP-FIELD: _STM-XIO-OP
_STM-CURRENT-STATE CMP-CELL: _STM-REQUEST-GENERATION
_STM-CURRENT-STATE CMP-CELL: _STM-LIVE-STATUS
_STM-CURRENT-STATE CMP-CELL: _STM-LIVE-ERROR
_STM-CURRENT-STATE CMP-CELL: _STM-ACTOR-U
_STM-CURRENT-STATE STREAMS-PUBLIC-ACTOR-CAPACITY CMP-FIELD: _STM-ACTOR-BUF
_STM-BURROW-BUILD? [IF]
\ Burrow product storage is supplied by the composition.  Streams owns the
\ activation-local manager and its UI scratch, while the declaration/replay
\ pools and graph provider remain borrowed for the whole activation.
_STM-CURRENT-STATE CMP-CELL: _STM-BURROW-ROWS
_STM-CURRENT-STATE CMP-CELL: _STM-BURROW-ROW-CAPACITY
_STM-CURRENT-STATE CMP-CELL: _STM-BURROW-REPLAYS
_STM-CURRENT-STATE CMP-CELL: _STM-BURROW-REPLAY-CAPACITY
_STM-CURRENT-STATE CMP-CELL: _STM-BURROW-PROVIDER
_STM-CURRENT-STATE CMP-CELL: _STM-BURROW-INIT-STATUS
_STM-CURRENT-STATE SRBMGR-SIZE CMP-FIELD: _STM-BURROW-MANAGER
_STM-CURRENT-STATE SRBMGR-PLAN-SIZE CMP-FIELD: _STM-BURROW-UI-PLAN
_STM-CURRENT-STATE RID-SIZE CMP-FIELD: _STM-BURROW-UI-INVOCATION
_STM-CURRENT-STATE RID-SIZE CMP-FIELD: _STM-BURROW-UI-DIGEST
_STM-CURRENT-STATE SHA3-256-HEX-LEN CMP-FIELD: _STM-BURROW-HEX
_STM-CURRENT-STATE CMP-CELL: _STM-BURROW-SELECTED
_STM-CURRENT-STATE CMP-CELL: _STM-BURROWS-LIST
_STM-CURRENT-STATE CMP-CELL: _STM-BURROWS-RGN
_STM-CURRENT-STATE LST-COLUMN-SIZE _STM-BURROW-FIELDS * CMP-FIELD: _STM-BURROW-COLUMNS
_STM-CURRENT-STATE CMP-CELL: _STM-BURROW-UI-SEQUENCE
[THEN]
CMP-LAYOUT-SIZE CONSTANT _STM-STATE-SIZE

: _STM-ACTIVATE  ( instance -- )
    DUP _STM-CURRENT-INSTANCE ! CINST-STATE _STM-CURRENT-STATE ! ;

: STREAMS-PUBLIC-FACTORY-STATE!  ( factory-xt state -- ior )
    DUP 0= IF 2DROP SPUB-S-INVALID EXIT THEN
    _STM-CURRENT-STATE @ >R
    _STM-CURRENT-STATE ! _STM-PUBLIC-FACTORY-XT !
    R> _STM-CURRENT-STATE ! SPUB-S-OK ;

\ A feed binding lends the sources' fetches their HTTPS ports.  The
\ composition (streams-online.f) gives Streams a table of four tokens that
\ stays unchanged while any instance runs:
\   NEW      ( -- context status )             a binding for one instance
\   BIND     ( target context -- port status )  the HTTP resource's bind
\   RELEASE  ( port context -- status )         and release callbacks
\   FREE     ( context -- status )             gives the binding back and
\                                               refuses while a fetch
\                                               holds its port
\ Status 0 is success.
( kind: feed-binding-new xt( -- context: addr status: n ) )
( kind: feed-binding-bind xt( target: addr context: addr -- port: addr status: n ) )
( kind: feed-binding-release xt( port: addr context: addr -- status: n ) )
( kind: feed-binding-free xt( context: addr -- status: n ) )
 0 CONSTANT STREAMS-FEED-BINDING-NEW  ( holds: feed-binding-new )
 8 CONSTANT STREAMS-FEED-BINDING-BIND  ( holds: feed-binding-bind )
16 CONSTANT STREAMS-FEED-BINDING-RELEASE  ( holds: feed-binding-release )
24 CONSTANT STREAMS-FEED-BINDING-FREE  ( holds: feed-binding-free )
32 CONSTANT STREAMS-FEED-BINDING-SIZE

: STREAMS-FEED-BINDING-STATE!  ( binding state -- status )
    DUP 0= IF 2DROP FEEDSRC-S-INVALID EXIT THEN
    _STM-CURRENT-STATE @ >R
    _STM-CURRENT-STATE ! _STM-FEED-BINDING !
    R> _STM-CURRENT-STATE ! FEEDSRC-S-OK ;

: _STM-OWNER-TOUCH  ( -- )
    _STM-CURRENT-INSTANCE @ ?DUP IF CINST-TOUCH THEN ;

\ The source and event cards changed in place, such as a card's last
\ refresh or an event's mark: their lists read them again (LST-REFRESH).
: _STM-FEED-CARDS-REFRESH  ( -- )
    _STM-SOURCES-LIST @ ?DUP IF LST-REFRESH THEN
    _STM-EVENTS-LIST @ ?DUP IF LST-REFRESH THEN ;

\ A change to the sources: their cards, and the instance's model.
: _STM-FEEDS-TOUCH  ( -- )
    _STM-FEED-CARDS-REFRESH _STM-OWNER-TOUCH ;

: _STM-SELECTED-OWNER!  ( index -- )
    DUP _STM-SELECTED @ <> IF
        _STM-SELECTED ! _STM-OWNER-TOUCH
    ELSE
        DROP
    THEN ;

: _STM-NONNEG  ( n -- n' )
    DUP 0< IF DROP 0 THEN ;

\ Streams keeps its store in its home's folder.  The instance binds that
\ folder once as it opens (utils/fs/place-folder.f), and the store opens
\ its files by paths composed under it.  A home that is missing or
\ unavailable, or whose folder does not bind, leaves _STM-FOLDER-VFS 0,
\ and the store then stays closed.
: _STM-HOME-BIND-BODY  ( -- )
    _STM-CURRENT-INSTANCE @ CINST-HOME DUP 0= IF DROP EXIT THEN
    _STM-FOLDER VFS-PATH-MAX PFOLDER-BIND IF 2DROP EXIT THEN
    _STM-FOLDER-U ! _STM-FOLDER-VFS ! ;

: _STM-HOME-BIND  ( -- )
    0 _STM-FOLDER-VFS ! 0 _STM-FOLDER-U !
    ['] _STM-HOME-BIND-BODY CATCH IF
        0 _STM-FOLDER-VFS ! 0 _STM-FOLDER-U !
    THEN ;

\ The store follows the home's access: on a read-only home it reads and
\ refuses every change itself.
: _STM-HOME-READ-ONLY?  ( -- flag )
    _STM-CURRENT-INSTANCE @ CINST-HOME DUP IF PLACE-WRITABLE? 0= THEN ;

\ ---------------------------------------------------------------------
\ Feed sources
\ ---------------------------------------------------------------------
\ The sources live in the SR3 store in the home's folder, kept by the feed
\ sources owner (feed-sources.f) in the instance's state; their events are
\ the items of their last refreshes.  A home that is missing or does not
\ bind leaves the owner closed: the views say so and every change is
\ refused.

\ The clock reading a change or a refresh records: the wall clock's
\ milliseconds once it is set, else 0, which leaves items first listed at
\ that reading in their feeds' order.
: _STM-NOW-MS  ( -- ms )
    DT-CLOCK-VALID? IF DT-NOW-MS ELSE 0 THEN ;

: _STM-FEEDS-OPEN?  ( -- flag )
    _STM-FEEDS FEEDSRC-STATE@ FEEDSRC-STATE-OPEN = ;

: _STM-SOURCE-COUNT  ( -- count )
    _STM-FEEDS-OPEN? IF _STM-FEEDS FEEDSRC-COUNT@ ELSE 0 THEN ;

: _STM-SOURCE-CLAMP  ( -- )
    _STM-SOURCE-COUNT DUP 0= IF DROP 0 _STM-SOURCE-SELECTED ! EXIT THEN
    1- _STM-SOURCE-SELECTED @ 0 MAX MIN _STM-SOURCE-SELECTED ! ;

: _STM-SOURCE-SELECTED@  ( -- source|0 )
    _STM-SOURCE-CLAMP _STM-SOURCE-COUNT 0= IF 0 EXIT THEN
    _STM-SOURCE-SELECTED @ _STM-FEEDS FEEDSRC-SOURCE ;

: _STM-EVENT-COUNT  ( -- count )
    _STM-FEEDS-OPEN? IF _STM-FEEDS FEEDSRC-EVENT-COUNT@ ELSE 0 THEN ;

: _STM-EVENT-CLAMP  ( -- )
    _STM-EVENT-COUNT DUP 0= IF DROP 0 _STM-EVENT-SELECTED ! EXIT THEN
    1- _STM-EVENT-SELECTED @ 0 MAX MIN _STM-EVENT-SELECTED ! ;

\ Event K, newest first: its source and its item, or 0 0.
: _STM-EVENT  ( k -- source|0 item|0 )
    _STM-FEEDS FEEDSRC-EVENT
    OVER 0< IF 2DROP 0 0 EXIT THEN
    SWAP _STM-FEEDS FEEDSRC-SOURCE SWAP ;

\ What the sources' store and refreshes are doing, for the status bar.
: _STM-FEEDS-STATUS$  ( -- addr len )
    _STM-FEEDS-OPEN? 0= IF
        _STM-FOLDER-VFS @ 0= IF S" Sources need a home folder" EXIT THEN
        S" Source storage unavailable; changes disabled" EXIT
    THEN
    _STM-FEEDS FEEDSRC-ACTIVE@ 0>= IF S" Refreshing a source" EXIT THEN
    _STM-FEEDS FEEDSRC-IDLE? 0= IF S" Refresh queued" EXIT THEN
    _STM-HOME-READ-ONLY? IF S" Sources read-only here" EXIT THEN
    _STM-FEED-ONLINE @ 0= IF
        S" Offline / sources show what they last held" EXIT
    THEN
    S" Sources ready / R refresh" ;

\ Tell the user why the sources refused a change or a refresh.
: _STM-FEEDS-REFUSAL  ( status -- )
    CASE
        FEEDSRC-S-INVALID OF S" Enter an HTTPS feed URL" ENDOF
        FEEDSRC-S-READ-ONLY OF S" Sources are read-only here" ENDOF
        FEEDSRC-S-STATE OF
            S" Sources are unavailable, or that source is refreshing"
        ENDOF
        FEEDSRC-S-NOMEM OF S" Not enough memory for that change" ENDOF
        FEEDSRC-S-STORE OF S" Source storage failed; nothing changed" ENDOF
        FEEDSRC-S-NOT-FOUND OF S" That source is gone" ENDOF
        FEEDSRC-S-OFFLINE OF S" Sources cannot refresh here" ENDOF
        FEEDSRC-S-DISABLED OF S" Enable the source to refresh it" ENDOF
        FEEDSRC-S-BUSY OF S" A refresh is still cleaning up" ENDOF
        S" The sources refused that" ROT
    ENDCASE
    2800 ASHELL-TOAST-WARNING ;

\ ---------------------------------------------------------------------
\ Caller-sized Burrow composition
\ ---------------------------------------------------------------------

_STM-BURROW-BUILD? [IF]

VARIABLE _STM-BC-ROWS
VARIABLE _STM-BC-ROW-CAPACITY
VARIABLE _STM-BC-ROW-BYTES
VARIABLE _STM-BC-REPLAYS
VARIABLE _STM-BC-REPLAY-CAPACITY
VARIABLE _STM-BC-REPLAY-BYTES
VARIABLE _STM-BC-PROVIDER
VARIABLE _STM-BC-STATE
VARIABLE _STM-BC-PREV-STATE

: _STM-BURROW-POOL-GEOMETRY?  ( address capacity row-bytes -- flag )
    >R
    DUP 0< IF 2DROP R> DROP 0 EXIT THEN
    DUP 0= IF
        DROP 0= R> 0= AND EXIT
    THEN
    R@ 0= IF 2DROP R> DROP 0 EXIT THEN
    OVER 0= IF 2DROP R> DROP 0 EXIT THEN
    OVER 7 AND IF 2DROP R> DROP 0 EXIT THEN
    DROP R> MSPAN-NONWRAPPING? ;

: _STM-BURROW-COMPOSITION-BODY  ( -- status )
    _STM-BC-STATE @ DUP 0= IF DROP SRBPROV-S-INVALID EXIT THEN
    DUP 7 AND IF DROP SRBPROV-S-INVALID EXIT THEN
    DUP _STM-STATE-SIZE MSPAN-NONWRAPPING? 0= IF
        DROP SRBPROV-S-INVALID EXIT
    THEN
    DROP
    _STM-BURROW-MANAGER SRBMGR-VALID? IF SRBPROV-S-STATE EXIT THEN
    _STM-BC-ROW-CAPACITY @ SRBMGR-DECLARATION-BYTES
        _STM-BC-ROW-BYTES !
    _STM-BC-ROWS @ _STM-BC-ROW-CAPACITY @ _STM-BC-ROW-BYTES @
        _STM-BURROW-POOL-GEOMETRY? 0= IF SRBPROV-S-INVALID EXIT THEN
    _STM-BC-REPLAY-CAPACITY @ SRBMGR-REPLAY-BYTES
        _STM-BC-REPLAY-BYTES !
    _STM-BC-REPLAYS @ _STM-BC-REPLAY-CAPACITY @ _STM-BC-REPLAY-BYTES @
        _STM-BURROW-POOL-GEOMETRY? 0= IF SRBPROV-S-INVALID EXIT THEN
    _STM-BC-PROVIDER @ ?DUP IF
        SRBPROV-VALID? 0= IF SRBPROV-S-INVALID EXIT THEN
    THEN
    _STM-BC-STATE @ _STM-STATE-SIZE
    _STM-BC-ROWS @ _STM-BC-ROW-BYTES @ MSPAN-OVERLAP? IF
        SRBPROV-S-INVALID EXIT
    THEN
    _STM-BC-STATE @ _STM-STATE-SIZE
    _STM-BC-REPLAYS @ _STM-BC-REPLAY-BYTES @ MSPAN-OVERLAP? IF
        SRBPROV-S-INVALID EXIT
    THEN
    _STM-BC-ROWS @ _STM-BC-ROW-BYTES @
    _STM-BC-REPLAYS @ _STM-BC-REPLAY-BYTES @ MSPAN-OVERLAP? IF
        SRBPROV-S-INVALID EXIT
    THEN
    _STM-BC-PROVIDER @ IF
        _STM-BC-STATE @ _STM-STATE-SIZE
        _STM-BC-PROVIDER @ SRBPROV-PROVIDER-SIZE MSPAN-OVERLAP? IF
            SRBPROV-S-INVALID EXIT
        THEN
        _STM-BC-ROWS @ _STM-BC-ROW-BYTES @
        _STM-BC-PROVIDER @ SRBPROV-PROVIDER-SIZE MSPAN-OVERLAP? IF
            SRBPROV-S-INVALID EXIT
        THEN
        _STM-BC-REPLAYS @ _STM-BC-REPLAY-BYTES @
        _STM-BC-PROVIDER @ SRBPROV-PROVIDER-SIZE MSPAN-OVERLAP? IF
            SRBPROV-S-INVALID EXIT
        THEN
    THEN
    _STM-BC-ROWS @ _STM-BURROW-ROWS !
    _STM-BC-ROW-CAPACITY @ _STM-BURROW-ROW-CAPACITY !
    _STM-BC-REPLAYS @ _STM-BURROW-REPLAYS !
    _STM-BC-REPLAY-CAPACITY @ _STM-BURROW-REPLAY-CAPACITY !
    _STM-BC-PROVIDER @ _STM-BURROW-PROVIDER !
    SRBPROV-S-NONE ;

: STREAMS-BURROW-COMPOSITION-STATE!
  ( rows row-cap replays replay-cap provider state -- status )
    _STM-BC-STATE ! _STM-BC-PROVIDER ! _STM-BC-REPLAY-CAPACITY !
    _STM-BC-REPLAYS ! _STM-BC-ROW-CAPACITY ! _STM-BC-ROWS !
    _STM-CURRENT-STATE @ _STM-BC-PREV-STATE !
    _STM-BC-STATE @ _STM-CURRENT-STATE !
    _STM-BURROW-COMPOSITION-BODY
    _STM-BC-PREV-STATE @ _STM-CURRENT-STATE ! ;

[ELSE]

: STREAMS-BURROW-COMPOSITION-STATE!
  ( rows row-cap replays replay-cap provider state -- status )
    2DROP 2DROP 2DROP 1 ;

[THEN]

\ ---------------------------------------------------------------------
\ Standalone helpers: a pending removal, the Bluesky page
\ ---------------------------------------------------------------------

: _STM-SOURCE-PENDING-WIPE  ( -- )
    _STM-SOURCE-PENDING-RID RID-SIZE 0 FILL
    0 _STM-SOURCE-PENDING-REVISION !
    0 _STM-SOURCE-PENDING-ARMED ! ;

\ The UI and capabilities only read the owned Bluesky timeline-page model.
: _STM-ITEM-COUNT  ( -- n )
    _STM-FEED-READY @ 0= IF 0 EXIT THEN
    _STM-FEED BFM.FEED.COUNT @ DUP 0< IF DROP 0 THEN ;
: _STM-ITEM  ( index -- item ) _STM-FEED BFM.FEED.ITEM ;
: _STM-URI  ( index -- addr len )
    DUP 0< OVER _STM-ITEM-COUNT >= OR IF DROP S" streams:item:unknown" EXIT THEN
    _STM-ITEM BFM.ITEM.URI ;

: _STM-AUTHOR  ( index -- addr len )
    DUP 0< OVER _STM-ITEM-COUNT >= OR IF DROP S" unknown" EXIT THEN
    _STM-ITEM BFM.ITEM.HANDLE ;

: _STM-TIME  ( index -- addr len )
    DUP 0< OVER _STM-ITEM-COUNT >= OR IF DROP S" --" EXIT THEN
    _STM-ITEM BFM.ITEM.CREATED ;

: _STM-TEXT  ( index -- addr len )
    DUP 0< OVER _STM-ITEM-COUNT >= OR IF DROP S" Missing feed item" EXIT THEN
    _STM-ITEM BFM.ITEM.TEXT ;

: _STM-ROOT-URI  ( index -- addr len )
    DUP 0< OVER _STM-ITEM-COUNT >= OR IF DROP 0 0 EXIT THEN
    DUP _STM-ITEM BFM.ITEM.ROOT-URI DUP IF ROT DROP EXIT THEN
    2DROP _STM-URI ;

VARIABLE _STM-ROOT-MATCH-A
VARIABLE _STM-ROOT-MATCH-U
VARIABLE _STM-CV-THREAD-ROOT-A
VARIABLE _STM-CV-THREAD-ROOT-U

: _STM-ROOT-MEMBER?  ( index root-a root-u -- flag )
    _STM-ROOT-MATCH-U ! _STM-ROOT-MATCH-A !
    DUP _STM-URI _STM-ROOT-MATCH-A @ _STM-ROOT-MATCH-U @ STR-STR= IF
        DROP -1 EXIT
    THEN
    _STM-ITEM BFM.ITEM.ROOT-URI
    _STM-ROOT-MATCH-A @ _STM-ROOT-MATCH-U @ STR-STR= ;

\ A new context starts its list afresh, at its first card.
: _STM-THREAD-RESET  ( -- )
    _STM-THREAD-LIST @ ?DUP IF 0 SWAP LST-ROWS! THEN ;

: _STM-THREAD-CLEAR  ( -- )
    _STM-THREAD-RESET 0 _STM-THREAD-ROOT-U !
    _STM-THREAD-ROOT-BUF BFM-URI-CAP 0 FILL ;

: _STM-THREAD-ROOT$  ( -- addr len )
    _STM-THREAD-ROOT-BUF _STM-THREAD-ROOT-U @ ;

: _STM-THREAD-MEMBER?  ( index -- flag )
    _STM-THREAD-ROOT$ _STM-ROOT-MEMBER? ;

: _STM-THREAD-ANCHOR!  ( index -- flag )
    _STM-ROOT-URI
    DUP 0= IF 2DROP _STM-THREAD-CLEAR 0 EXIT THEN
    DUP BFM-URI-CAP > IF 2DROP _STM-THREAD-CLEAR 0 EXIT THEN
    DUP _STM-THREAD-ROOT-U !
    _STM-THREAD-ROOT-BUF SWAP MOVE
    _STM-THREAD-ROOT-BUF _STM-THREAD-ROOT-U @ +
        BFM-URI-CAP _STM-THREAD-ROOT-U @ - 0 FILL
    _STM-THREAD-RESET -1 ;

VARIABLE _STM-THREAD-SCAN-N
VARIABLE _STM-THREAD-SCAN-WANTED
VARIABLE _STM-THREAD-SCAN-INDEX

: _STM-THREAD-COUNT  ( -- count )
    0 _STM-THREAD-SCAN-N !
    _STM-ITEM-COUNT 0 ?DO
        I _STM-THREAD-MEMBER? IF 1 _STM-THREAD-SCAN-N +! THEN
    LOOP
    _STM-THREAD-SCAN-N @ ;

: _STM-THREAD-NTH  ( ordinal -- index flag )
    DUP 0< IF DROP 0 0 EXIT THEN
    _STM-THREAD-SCAN-WANTED ! 0 _STM-THREAD-SCAN-N !
    _STM-ITEM-COUNT 0 ?DO
        I _STM-THREAD-MEMBER? IF
            _STM-THREAD-SCAN-N @ _STM-THREAD-SCAN-WANTED @ = IF
                I -1 UNLOOP EXIT
            THEN
            1 _STM-THREAD-SCAN-N +!
        THEN
    LOOP
    0 0 ;

: _STM-THREAD-POSITION  ( index -- ordinal flag )
    _STM-THREAD-SCAN-INDEX ! 0 _STM-THREAD-SCAN-N !
    _STM-ITEM-COUNT 0 ?DO
        I _STM-THREAD-MEMBER? IF
            I _STM-THREAD-SCAN-INDEX @ = IF
                _STM-THREAD-SCAN-N @ -1 UNLOOP EXIT
            THEN
            1 _STM-THREAD-SCAN-N +!
        THEN
    LOOP
    0 0 ;

VARIABLE _STM-MA
VARIABLE _STM-MU
VARIABLE _STM-MI
: _STM-MATCH?  ( index query-a query-u -- flag )
    _STM-MU ! _STM-MA ! _STM-MI !
    _STM-MI @ _STM-AUTHOR _STM-MA @ _STM-MU @ STR-STRI-CONTAINS
    _STM-MI @ _STM-TEXT _STM-MA @ _STM-MU @ STR-STRI-CONTAINS OR ;

VARIABLE _STM-QA
VARIABLE _STM-QU

: _STM-INDEX-FROM-URI  ( addr len -- index flag )
    _STM-ITEM-COUNT 0 ?DO
        2DUP I _STM-URI STR-STR= IF 2DROP I -1 UNLOOP EXIT THEN
    LOOP 2DROP 0 0 ;

_STM-BURROW-BUILD? [IF]

: _STM-BURROW-READY?  ( -- flag )
    _STM-BURROW-INIT-STATUS @ SRBPROV-S-NONE =
    _STM-BURROW-MANAGER SRBMGR-VALID? AND ;

: _STM-BURROW-COUNT  ( -- count )
    _STM-BURROW-READY? 0= IF 0 EXIT THEN
    _STM-BURROW-MANAGER SRBMGR-MANAGER-COUNT@
    DUP SRBPROV-S-NONE <> IF 2DROP 0 ELSE DROP THEN ;

: _STM-BURROW-CLAMP  ( -- )
    _STM-BURROW-COUNT DUP 0= IF
        DROP 0 _STM-BURROW-SELECTED ! EXIT
    THEN
    1- _STM-BURROW-SELECTED @ _STM-NONNEG MIN
        _STM-BURROW-SELECTED ! ;

: _STM-BURROW-SELECTED@  ( -- declaration|0 )
    _STM-BURROW-CLAMP
    _STM-BURROW-COUNT 0= IF 0 EXIT THEN
    _STM-BURROW-SELECTED @ _STM-BURROW-MANAGER SRBMGR-MANAGER-NTH ;

: _STM-BURROW-STATE$  ( state -- addr len )
    CASE
        SRBMGR-STATE-CONFIGURED OF S" configured" ENDOF
        SRBMGR-STATE-STARTING OF S" starting" ENDOF
        SRBMGR-STATE-RUNNING OF S" running" ENDOF
        SRBMGR-STATE-STOPPING OF S" stopping" ENDOF
        SRBMGR-STATE-STOPPED OF S" stopped" ENDOF
        SRBMGR-STATE-BLOCKED OF S" blocked" ENDOF
        S" invalid" ROT
    ENDCASE ;

: _STM-BURROW-STATUS$  ( -- addr len )
    _STM-BURROW-READY? 0= IF S" Burrow manager unavailable" EXIT THEN
    _STM-BURROW-SELECTED@ DUP 0= IF
        DROP S" No Burrows configured" EXIT
    THEN
    SRBMGR-DECL.STATE @ CASE
        SRBMGR-STATE-CONFIGURED OF S" Burrow configured" ENDOF
        SRBMGR-STATE-STARTING OF S" Burrow starting" ENDOF
        SRBMGR-STATE-RUNNING OF S" Burrow running" ENDOF
        SRBMGR-STATE-STOPPING OF S" Burrow cleanup pending" ENDOF
        SRBMGR-STATE-STOPPED OF S" Burrow stopped" ENDOF
        SRBMGR-STATE-BLOCKED OF S" Burrow cleanup blocked; retry stop" ENDOF
        S" Burrow state invalid" ROT
    ENDCASE ;

[ELSE]

: _STM-BURROW-READY?  ( -- flag ) 0 ;
: _STM-BURROW-COUNT  ( -- count ) 0 ;
: _STM-BURROW-CLAMP  ( -- ) ;
: _STM-BURROW-SELECTED@  ( -- declaration|0 ) 0 ;
: _STM-BURROW-STATUS$  ( -- address length )
    S" Burrow extension not installed" ;

[THEN]

: _STM-SET-VIEW-LABEL  ( -- )
    _STM-E-SBAR-VIEW @ ?DUP IF
        S" text"
        _STM-VIEW @ CASE
            _STM-V-BURROW OF S" Burrows" ENDOF
            _STM-V-SOURCES OF S" Sources" ENDOF
            _STM-V-DRAFTS OF S" Drafts" ENDOF
            _STM-V-THREAD OF S" Context" ENDOF
            _STM-V-BLUESKY OF S" Bluesky" ENDOF
            S" Timeline" ROT
        ENDCASE
        UTUI-SET-ATTR
    THEN ;

\ Whether the shown view lists posts: the Bluesky page or a context.
: _STM-POST-VIEW?  ( -- flag )
    _STM-VIEW @ DUP _STM-V-BLUESKY = SWAP _STM-V-THREAD = OR ;

: _STM-LIVE-AVAILABLE?  ( -- flag )
    _STM-XIO-SERVICE @ 0<> _STM-PUBLIC-PROVIDER @ 0<> AND ;

: _STM-ACTOR@  ( -- addr len )
    _STM-ACTOR-BUF _STM-ACTOR-U @ ;

: _STM-FEED-AUTH-CLEAR  ( -- )
    _STM-FEED-CONNECTOR-ID RID-CLEAR
    0 _STM-FEED-CONNECTOR-REVISION !
    0 _STM-FEED-SEQUENCE ! ;

: _STM-FEED-PROVENANCE$  ( -- addr len )
    _STM-FEED-SOURCE @ _STM-SOURCE-PUBLIC = IF
        S" public.api.bsky.app" EXIT
    THEN
    _STM-FEED-SOURCE @ _STM-SOURCE-AUTHENTICATED = IF
        S" PDS-authenticated / AppView proxy requested" EXIT
    THEN
    _STM-FEED-SOURCE @ _STM-SOURCE-INJECTED = IF
        S" injected" EXIT
    THEN
    S" none" ;

: _STM-LIVE-STATUS$  ( -- addr len )
    _STM-FEED-READY @
    _STM-FEED-SOURCE @ _STM-SOURCE-AUTHENTICATED = AND IF
        S" PDS-authenticated feed (AppView proxy requested)" EXIT
    THEN
    _STM-LIVE-STATUS @ _STM-LIVE-ACTIVE = IF
        S" Refreshing public feed" EXIT
    THEN
    _STM-LIVE-STATUS @ _STM-LIVE-FAILED = IF
        _STM-FEED-READY @ IF
            S" Refresh failed / retained feed kept"
        ELSE
            S" Public feed refresh failed"
        THEN EXIT
    THEN
    _STM-LIVE-STATUS @ _STM-LIVE-BUSY = IF
        S" External I/O is busy" EXIT
    THEN
    _STM-LIVE-AVAILABLE? 0= IF
        _STM-FEED-READY @ IF
            S" Offline / retained feed"
        ELSE
            S" Offline / no feed"
        THEN EXIT
    THEN
    _STM-ACTOR-U @ 0= IF S" Choose an actor with A" EXIT THEN
    _STM-FEED-READY @ IF
        _STM-FEED-SOURCE @ _STM-SOURCE-PUBLIC = IF
            S" Retained public page / R refresh"
        ELSE
            S" Retained feed / R refresh"
        THEN EXIT
    THEN
    S" Actor ready / R refresh" ;

: _STM-UPDATE-ACCOUNT  ( -- )
    _STM-E-SBAR-ACCOUNT @ ?DUP IF
        S" text"
        _STM-FEED-READY @
        _STM-FEED-SOURCE @ _STM-SOURCE-PUBLIC = AND
        _STM-ACTOR-U @ 0<> AND IF
            _STM-ACTOR@
        ELSE _STM-ACTOR-U @ IF
            _STM-ACTOR@
        ELSE
            _STM-LIVE-AVAILABLE? IF S" No actor" ELSE S" Offline" THEN
        THEN THEN
        UTUI-SET-ATTR
    THEN ;

: _STM-UPDATE-BURROW-STATUS  ( -- )
    _STM-E-SBAR-BURROW @ ?DUP IF
        S" text" _STM-BURROW-STATUS$ UTUI-SET-ATTR
    THEN ;

: _STM-UPDATE-STATUS  ( -- )
    _STM-SET-VIEW-LABEL _STM-UPDATE-ACCOUNT _STM-UPDATE-BURROW-STATUS
    _STM-E-SBAR-STATE @ ?DUP IF
        S" text"
        _STM-VIEW @ _STM-V-BURROW = IF
            _STM-BURROW-STATUS$
        ELSE _STM-POST-VIEW? 0= IF
            _STM-FEEDS-STATUS$
        ELSE
            _STM-LIVE-STATUS$
        THEN THEN
        UTUI-SET-ATTR
    THEN ;

: _STM-INVALIDATE  ( -- )
    _STM-PANEL WDG-DIRTY
    _STM-UPDATE-STATUS ;

_STM-BURROW-BUILD? [IF]

: _STM-BURROW-CAP-MANAGER@  ( instance -- manager|0 )
    DUP 0= IF DROP 0 EXIT THEN
    _STM-ACTIVATE
    _STM-BURROW-READY? IF _STM-BURROW-MANAGER ELSE 0 THEN ;

: _STM-BURROW-CAP-INVALIDATE  ( instance -- )
    DUP 0= IF DROP EXIT THEN
    _STM-ACTIVATE _STM-INVALIDATE ;

[THEN]

: _STM-SELECTION-VALID?  ( -- flag )
    _STM-ITEM-COUNT 0>
    _STM-SELECTED @ 0>= AND
    _STM-SELECTED @ _STM-ITEM-COUNT < AND ;

: _STM-OPEN-THREAD  ( -- )
    _STM-SELECTION-VALID? 0= IF
        S" No retained item is selected; context is unavailable"
        2200 ASHELL-TOAST-WARNING EXIT
    THEN
    _STM-SELECTED @ _STM-THREAD-ANCHOR! 0= IF
        S" Selected item has no usable context identity"
        2200 ASHELL-TOAST-WARNING EXIT
    THEN
    _STM-V-THREAD _STM-VIEW ! _STM-SET-VIEW-LABEL _STM-INVALIDATE ;
: _STM-OPEN-BLUESKY  ( -- )
    _STM-V-BLUESKY _STM-VIEW ! _STM-THREAD-CLEAR
    _STM-SET-VIEW-LABEL _STM-INVALIDATE ;

: _STM-OPEN-TIMELINE  ( -- )
    _STM-V-TIMELINE _STM-VIEW !
    _STM-EVENT-CLAMP
    _STM-SET-VIEW-LABEL _STM-INVALIDATE ;

: _STM-OPEN-SOURCES  ( -- )
    _STM-V-SOURCES _STM-VIEW !
    _STM-SOURCE-PENDING-WIPE _STM-SOURCE-CLAMP
    _STM-SET-VIEW-LABEL _STM-INVALIDATE ;

: _STM-OPEN-BURROWS  ( -- )
    _STM-V-BURROW _STM-VIEW !
    _STM-BURROW-CLAMP
    _STM-SET-VIEW-LABEL _STM-INVALIDATE ;

\ ---------------------------------------------------------------------
\ Posting, and drafts
\ ---------------------------------------------------------------------
\ Streams' Bluesky destination (post-destination.f) takes the posts a
\ person sends from Pad, after Desk's review, into the outbox of the
\ sources' store, and carries them out as the account Desk lends.  Streams
\ posts only where its Practice binds the destination, a resource binding
\ that takes the role destination.  What Streams needs of another owner
\ it asks through an intent, one request at a time, each the person's own
\ act: Library records each delivery on its document, until Library has
\ it; New post asks Library for its status and then for a new document in
\ the Practice's drafts collection, written for the destination, and asks
\ Pad to open it with the destination's profile; and the drafts view
\ reads the collection's documents written for the destination a page at
\ a time, lists those not yet posted, and opens one in Pad the same way.

: _STM-OWNER$  ( -- a u ) S" org.akashic.streams" ;
: _STM-DRAFTS-ROLE$  ( -- a u ) S" drafts" ;
\ How long Streams waits before asking Library again to record a
\ delivery, after Library did not answer.
30000 CONSTANT _STM-ASK-RETRY-MS

\ What the request in flight asks.
0 CONSTANT _STM-ASK-NONE
1 CONSTANT _STM-ASK-RECORD      \ Library records a delivery
2 CONSTANT _STM-ASK-STATUS      \ Library's status, for a new post
3 CONSTANT _STM-ASK-CREATE      \ Library makes the new post's draft
4 CONSTANT _STM-ASK-EDIT        \ Pad opens a draft for the destination
5 CONSTANT _STM-ASK-DESCRIBE    \ the drafts collection's state
6 CONSTANT _STM-ASK-FACTS       \ a page of the drafts collection

\ What the person asked that is still to ask.
0 CONSTANT _STM-W-NONE
1 CONSTANT _STM-W-NEW           \ a new post: Library's status first
2 CONSTANT _STM-W-CREATE        \ its draft, at the generation read
3 CONSTANT _STM-W-OPEN          \ the draft _STM-WANT-RID names, in Pad
4 CONSTANT _STM-W-DRAFTS        \ the drafts list, read again
5 CONSTANT _STM-W-PAGE          \ its next page, after _STM-AFTER

\ How the drafts list stands.
0 CONSTANT _STM-DL-NONE
1 CONSTANT _STM-DL-LOADING
2 CONSTANT _STM-DL-READY
3 CONSTANT _STM-DL-FAILED
4 CONSTANT _STM-DL-UNBOUND      \ the Practice binds no drafts collection
5 CONSTANT _STM-DL-NO-DESTINATION   \ nor the Bluesky destination

\ The binding record the Practice lends Streams, or 0.
: _STM-BINDINGS  ( -- record | 0 )
    S" org.akashic.practice.bindings" _STM-CURRENT-INSTANCE @ CINST-SERVICE
    DUP IF PBVIEW-RECORD THEN ;

\ Which destination kind a post, draft or send names.
1 CONSTANT _STM-DEST-BLUESKY
2 CONSTANT _STM-DEST-SITE

VARIABLE _SDB-RECORD
VARIABLE _SRP-SET
VARIABLE _SRP-REC

\ The place of Streams' place set that takes ROLE in the Practice's
\ bindings, or 0.
: _STM-ROLE-PLACE  ( role-a role-u -- place | 0 )
    _STM-CURRENT-INSTANCE @ CINST-PLACES DUP 0= IF DROP 2DROP 0 EXIT THEN _SRP-SET !
    _STM-BINDINGS DUP 0= IF DROP 2DROP 0 EXIT THEN _SRP-REC !
    0 _SRP-REC @ PBND-ROLE-NEXT DROP
    SWAP PBND-PLACES <> OVER 0< OR IF DROP 0 EXIT THEN
    PBND-PLACES _SRP-REC @ PBND-NAME$ _SRP-SET @ PLSET-FIND ;

\ Whether the Practice binds Streams' Bluesky destination: a resource
\ binding that takes the role destination and locates it.
: _STM-DESTINATION-BOUND?  ( -- flag )
    _STM-BINDINGS ?DUP 0= IF 0 EXIT THEN _SDB-RECORD !
    0 BEGIN
        >R SPDEST-ROLE$ R> _SDB-RECORD @ PBND-ROLE-NEXT     ( table index at' )
        DUP 0< IF DROP 2DROP 0 EXIT THEN
        ROT PBND-RESOURCES = IF                             ( index at' )
            SWAP _SDB-RECORD @ _STM-BOUND-LOC PBND-QLOC! QLOC-S-OK = IF
                _STM-BOUND-LOC QLOC-OWNER$ _STM-OWNER$ STR-STR=
                _STM-BOUND-LOC QLOC.REF RREF.ID SPDEST-DESTINATION-ID RID= AND
                IF DROP -1 EXIT THEN
            THEN
        ELSE
            NIP
        THEN
    AGAIN ;

\ Whether the Practice binds Streams' website destination and grants
\ Streams the site place.
: _STM-SITE-DEST-BOUND?  ( -- flag )
    SSITE-ROLE$ _STM-ROLE-PLACE 0= IF 0 EXIT THEN
    _STM-BINDINGS DUP 0= IF EXIT THEN _SDB-RECORD !
    0 BEGIN
        >R SWDEST-ROLE$ R> _SDB-RECORD @ PBND-ROLE-NEXT
        DUP 0< IF DROP 2DROP 0 EXIT THEN
        ROT PBND-RESOURCES = IF
            SWAP _SDB-RECORD @ _STM-BOUND-LOC PBND-QLOC! QLOC-S-OK = IF
                _STM-BOUND-LOC QLOC-OWNER$ _STM-OWNER$ STR-STR=
                _STM-BOUND-LOC QLOC.REF RREF.ID SWDEST-DESTINATION-ID RID= AND
                IF DROP -1 EXIT THEN
            THEN
        ELSE
            NIP
        THEN
    AGAIN ;

: _STM-ANY-DESTINATION-BOUND?  ( -- flag )
    _STM-DESTINATION-BOUND? _STM-SITE-DEST-BOUND? OR ;

\ The Practice's drafts collection, its locator into _STM-CAP-LOC: true
\ when the Practice binds one.
: _STM-DRAFTS-LOC  ( -- flag )
    _STM-BINDINGS ?DUP 0= IF 0 EXIT THEN
    >R _STM-DRAFTS-ROLE$ 0 R@ PBND-ROLE-NEXT DROP
    SWAP PBND-RESOURCES <> OVER 0< OR IF DROP R> DROP 0 EXIT THEN
    R> _STM-CAP-LOC PBND-QLOC! QLOC-S-OK = ;

\ --- The destination's entries ---

\ The destination's module is a later root, loaded the first time it is
\ needed (below), and Streams calls it through the record of entries the
\ module leaves as it loads (destination.f): each word here calls one
\ entry with the instance's owner, which is open whenever it is there.
: _STM-DEST  ( -- owner|0 ) _STM-DEST-OWNER @ ;
: _STM-DEST-INIT  ( owner -- ) SPDEST-ENTRIES @ SPDE-INIT + @ EXECUTE ;
: _STM-DEST-OPEN  ( spool work ro account clock cc rec rc owner -- status )
    SPDEST-ENTRIES @ SPDE-OPEN + @ EXECUTE ;
: _STM-DEST-TICK  ( now-ms -- changed? )
    _STM-DEST SPDEST-ENTRIES @ SPDE-TICK + @ EXECUTE ;
: _STM-DEST-IDLE?  ( -- flag ) _STM-DEST SPDEST-ENTRIES @ SPDE-IDLE? + @ EXECUTE ;
: _STM-DEST-CLOSE  ( now-ms -- status )
    _STM-DEST SPDEST-ENTRIES @ SPDE-CLOSE + @ EXECUTE ;
: _STM-DEST-SEND  ( text-a text-u resource revision digest now-ms -- status )
    _STM-DEST SPDEST-ENTRIES @ SPDE-SEND + @ EXECUTE ;
: _STM-DEST-KEY  ( -- rid ) _STM-DEST SPDEST-ENTRIES @ SPDE-KEY + @ EXECUTE ;
: _STM-DEST-POST@  ( key -- d status )
    _STM-DEST SPDEST-ENTRIES @ SPDE-POST@ + @ EXECUTE ;
: _STM-DEST-FOUND  ( -- rid ) _STM-DEST SPDEST-ENTRIES @ SPDE-FOUND + @ EXECUTE ;
: _STM-DEST-WHY  ( -- why ) _STM-DEST SPDEST-ENTRIES @ SPDE-WHY + @ EXECUTE ;
: _STM-DEST-UNRESOLVED$  ( -- a u )
    _STM-DEST SPDEST-ENTRIES @ SPDE-UNRESOLVED$ + @ EXECUTE ;
: _STM-DEST-FINISHED@  ( attempt-id -- status )
    _STM-DEST SPDEST-ENTRIES @ SPDE-FINISHED@ + @ EXECUTE ;
\ The finished post the destination read last, or tells its recorder of.
: _STM-DEST-F-ATTEMPT  ( owner -- rid ) SPDEST-ENTRIES @ SPDE-F-ATTEMPT + @ EXECUTE ;
: _STM-DEST-F-RESOURCE  ( -- rid )
    _STM-DEST SPDEST-ENTRIES @ SPDE-F-RESOURCE + @ EXECUTE ;
: _STM-DEST-F-REVISION  ( -- revision )
    _STM-DEST SPDEST-ENTRIES @ SPDE-F-REVISION + @ EXECUTE ;
: _STM-DEST-F-DIGEST  ( -- digest )
    _STM-DEST SPDEST-ENTRIES @ SPDE-F-DIGEST + @ EXECUTE ;
: _STM-DEST-F-OUTCOME  ( -- d )
    _STM-DEST SPDEST-ENTRIES @ SPDE-F-OUTCOME + @ EXECUTE ;
: _STM-DEST-F-URI$  ( -- a u ) _STM-DEST SPDEST-ENTRIES @ SPDE-F-URI$ + @ EXECUTE ;
: _STM-DEST-F-CID$  ( -- a u ) _STM-DEST SPDEST-ENTRIES @ SPDE-F-CID$ + @ EXECUTE ;

\ The website destination's entries (site-destination.f, site-publish.f).
: _STM-SITE-DEST  ( -- owner|0 ) _STM-SITE-DEST-OWNER @ ;
: _STM-SITE-DEST-INIT  ( owner -- ) SWDEST-ENTRIES @ SWDE-INIT + @ EXECUTE ;
: _STM-SITE-DEST-OPEN  ( cfg owner -- status )
    SWDEST-ENTRIES @ SWDE-OPEN + @ EXECUTE ;
: _STM-SITE-DEST-CLOSE  ( owner -- ) SWDEST-ENTRIES @ SWDE-CLOSE + @ EXECUTE ;
: _STM-SITE-DEST-PUBLISH  ( text-a text-u resource revision digest now-ms -- status )
    _STM-SITE-DEST SWDEST-ENTRIES @ SWDE-PUBLISH + @ EXECUTE ;
: _STM-SITE-DEST-KEY  ( -- rid ) _STM-SITE-DEST SWDEST-ENTRIES @ SWDE-KEY + @ EXECUTE ;
: _STM-SITE-DEST-POST@  ( key -- d status )
    _STM-SITE-DEST SWDEST-ENTRIES @ SWDE-POST@ + @ EXECUTE ;
: _STM-SITE-DEST-FINISHED@  ( key -- status )
    _STM-SITE-DEST SWDEST-ENTRIES @ SWDE-FINISHED@ + @ EXECUTE ;
: _STM-SITE-DEST-F-ATTEMPT  ( owner -- rid )
    SWDEST-ENTRIES @ SWDE-F-ATTEMPT + @ EXECUTE ;
: _STM-SITE-DEST-F-RESOURCE  ( -- rid )
    _STM-SITE-DEST SWDEST-ENTRIES @ SWDE-F-RESOURCE + @ EXECUTE ;
: _STM-SITE-DEST-F-REVISION  ( -- revision )
    _STM-SITE-DEST SWDEST-ENTRIES @ SWDE-F-REVISION + @ EXECUTE ;
: _STM-SITE-DEST-F-DIGEST  ( -- digest )
    _STM-SITE-DEST SWDEST-ENTRIES @ SWDE-F-DIGEST + @ EXECUTE ;
: _STM-SITE-DEST-F-OUTCOME  ( -- d )
    _STM-SITE-DEST SWDEST-ENTRIES @ SWDE-F-OUTCOME + @ EXECUTE ;
: _STM-SITE-DEST-F-URI$  ( -- a u )
    _STM-SITE-DEST SWDEST-ENTRIES @ SWDE-F-URI$ + @ EXECUTE ;
: _STM-SITE-DEST-F-CID$  ( -- a u )
    _STM-SITE-DEST SWDEST-ENTRIES @ SWDE-F-CID$ + @ EXECUTE ;

\ --- One request at a time ---

\ A request's completion: Streams reads it at its next tick.
: _STM-ASK-COMPLETE  ( request -- )
    CBR.COMPLETE-DATA @ ?DUP IF -1 SWAP ! THEN ;

\ Posts REQUEST for the intent ID-A ID-U, asking STEP: 0, or the router's
\ status when it gave the request back.
: _STM-ASK  ( id-a id-u request step -- status )
    _STM-ASK-STEP !
    CPRINC-USER OVER CBR.PRINCIPAL !
    ['] _STM-ASK-COMPLETE OVER CBR.COMPLETE-XT !
    _STM-ASK-DONE OVER CBR.COMPLETE-DATA !
    0 _STM-ASK-DONE !
    DUP _STM-ASK-REQ !
    _STM-CURRENT-INSTANCE @ CINST-POST-INTENT
    DUP IF
        _STM-ASK-REQ @ CBR-FREE 0 _STM-ASK-REQ !
        _STM-ASK-NONE _STM-ASK-STEP !
    THEN ;

\ The request in flight goes back to whoever holds it, and frees itself
\ when it completes.
: _STM-ASK-RELEASE  ( -- )
    _STM-ASK-REQ @ ?DUP IF
        _STM-ASK-DONE @ IF
            CBR-FREE
        ELSE
            ['] CBR-FREE OVER CBR.COMPLETE-XT !
            0 OVER CBR.COMPLETE-DATA !
            CBR-CANCEL
        THEN
    THEN
    0 _STM-ASK-REQ ! 0 _STM-ASK-DONE ! _STM-ASK-NONE _STM-ASK-STEP ! ;

\ Building a request's arguments: the map in _STA-V and its entries.
VARIABLE _STA-V
CREATE _STM-HEX SHA3-256-HEX-LEN ALLOT
: _STA-SLOT  ( key-a key-u index -- child | 0 )
    _STA-V @ CV-MAP-SLOT! IF DROP 0 THEN ;
\ RID as a resource reference.
: _STA-RREF!  ( rid value -- ior )
    >R _STM-CAP-RREF RREF-INIT _STM-CAP-RREF RREF.ID RID-COPY
    _STM-CAP-RREF R> IRES-RREF! ;
\ DIGEST as 64 hexadecimal digits.
: _STA-HEX!  ( digest value -- ior )
    >R _STM-HEX SHA3-256->HEX DROP _STM-HEX SHA3-256-HEX-LEN R> CV-STRING! ;
\ An identity locator of OWNER's resource RID.
: _STA-QLOC!  ( owner-a owner-u rid value -- ior )
    >R _STM-CAP-RREF RREF-INIT _STM-CAP-RREF RREF.ID RID-COPY
    _STM-CAP-RREF _STM-CAP-LOC QLOC-IDENTITY! IF R> DROP -1 EXIT THEN
    _STM-CAP-LOC R> QLOC-VALUE! ;

\ --- Deliveries Library records ---

 0 CONSTANT _STP-RID
RID-SIZE CONSTANT _STP-KIND
RID-SIZE 8 + CONSTANT _STP-SIZE

: _STM-POSTED-N  ( -- n ) _STM-POSTED RTAB-COUNT@ ;
: _STM-POSTED-NTH  ( index -- entry ) _STM-POSTED _STP-SIZE RTAB-NTH ;

\ ATTEMPT of destination KIND is a finished post Library is to record, once.
VARIABLE _STPA-KIND
: _STM-POSTED-ADD  ( attempt kind -- )
    _STPA-KIND !
    _STM-POSTED-N 0 ?DO
        DUP I _STM-POSTED-NTH _STP-RID + RID=
        I _STM-POSTED-NTH _STP-KIND + @ _STPA-KIND @ = AND IF
            DROP UNLOOP EXIT
        THEN
    LOOP
    _STM-POSTED _STP-SIZE RTAB-RESERVE IF DROP EXIT THEN
    _STM-POSTED-N _STM-POSTED _STP-SIZE RTAB-INSERT
    DUP >R _STP-RID + RID-COPY
    _STPA-KIND @ R> _STP-KIND + ! ;

: _STM-POSTED-DROP  ( -- )
    _STM-POSTED-N IF 0 _STM-POSTED _STP-SIZE RTAB-DELETE THEN ;

\ Map destination outcome SPDEST-D-* to delivery-log kind SDLOG-K-*.
: _STM-OUTCOME>SDLOG  ( d -- kind )
    DUP SPDEST-D-DELIVERED = IF DROP SDLOG-K-DELIVERED EXIT THEN
    SPDEST-D-FAILED = IF SDLOG-K-FAILED EXIT THEN
    SDLOG-K-INDETERMINATE ;

\ The destination's recorder: a post finished (delivered, failed, or
\ uncertain).  Every terminal delivery enters Streams' delivery log for
\ streams.delivery.query; delivered and uncertain deliveries also queue
\ for Library's library.document.record-delivery.
: _STM-POST-HEARD  ( owner context -- )
    DROP
    _STM-DEST IF
        SPDEST-DESTINATION-ID
        _STM-DEST-F-OUTCOME _STM-OUTCOME>SDLOG
        _STM-DEST-F-RESOURCE
        _STM-DEST-F-REVISION
        _STM-DEST-F-DIGEST
        _STM-DEST _STM-DEST-F-ATTEMPT
        _STM-DEST-F-URI$
        _STM-DLOG SDLOG-APPEND DROP
        _STM-DEST-F-OUTCOME DUP SPDEST-D-DELIVERED = SWAP SPDEST-D-UNCERTAIN = OR IF
            _STM-DEST-F-ATTEMPT _STM-DEST-BLUESKY _STM-POSTED-ADD EXIT
        THEN
    THEN
    DROP ;

: _STM-SITE-POST-HEARD  ( owner context -- )
    DROP
    _STM-SITE-DEST IF
        SWDEST-DESTINATION-ID
        _STM-SITE-DEST-F-OUTCOME _STM-OUTCOME>SDLOG
        _STM-SITE-DEST-F-RESOURCE
        _STM-SITE-DEST-F-REVISION
        _STM-SITE-DEST-F-DIGEST
        _STM-SITE-DEST _STM-SITE-DEST-F-ATTEMPT
        _STM-SITE-DEST-F-URI$
        _STM-DLOG SDLOG-APPEND DROP
        _STM-SITE-DEST-F-OUTCOME DUP SPDEST-D-DELIVERED = SWAP SPDEST-D-UNCERTAIN = OR IF
            _STM-SITE-DEST-F-ATTEMPT _STM-DEST-SITE _STM-POSTED-ADD EXIT
        THEN
    THEN
    DROP ;

\ The wall clock the destination stamps posts with.
: _STM-WALL-CLOCK  ( context -- epoch-ms status )
    DROP DT-CLOCK-VALID? IF DT-NOW-MS 0 ELSE 0 -1 THEN ;

\ The arguments that record the finished Bluesky post the destination read.
: _STM-RECORD-ARGS!  ( value -- ior )
    _STA-V !
    8 _STA-V @ CV-MAP! IF -1 EXIT THEN
    XVER-RESOURCE$ 0 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        _STM-DEST-F-RESOURCE SWAP _STA-RREF! IF -1 EXIT THEN
    XVER-REVISION$ 1 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        _STM-DEST-F-REVISION SWAP CV-INT!
    XVER-DIGEST$ 2 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        _STM-DEST-F-DIGEST SWAP _STA-HEX! IF -1 EXIT THEN
    S" attempt" 3 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        _STM-DEST _STM-DEST-F-ATTEMPT SWAP _STA-HEX! IF -1 EXIT THEN
    S" outcome" 4 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        >R _STM-DEST-F-OUTCOME SPDEST-D-DELIVERED = IF
            S" delivered"
        ELSE
            S" uncertain"
        THEN R> CV-STRING! IF -1 EXIT THEN
    S" destination" 5 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        >R SPDEST-PROFILE$ R> CV-STRING! IF -1 EXIT THEN
    S" uri" 6 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        >R _STM-DEST-F-URI$ R> CV-STRING! IF -1 EXIT THEN
    S" cid" 7 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        >R _STM-DEST-F-CID$ R> CV-STRING! IF -1 EXIT THEN
    0 ;

\ The arguments that record the finished Website publish.
: _STM-SITE-RECORD-ARGS!  ( value -- ior )
    _STA-V !
    8 _STA-V @ CV-MAP! IF -1 EXIT THEN
    XVER-RESOURCE$ 0 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        _STM-SITE-DEST-F-RESOURCE SWAP _STA-RREF! IF -1 EXIT THEN
    XVER-REVISION$ 1 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        _STM-SITE-DEST-F-REVISION SWAP CV-INT!
    XVER-DIGEST$ 2 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        _STM-SITE-DEST-F-DIGEST SWAP _STA-HEX! IF -1 EXIT THEN
    S" attempt" 3 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        _STM-SITE-DEST _STM-SITE-DEST-F-ATTEMPT SWAP _STA-HEX! IF -1 EXIT THEN
    S" outcome" 4 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        >R _STM-SITE-DEST-F-OUTCOME SPDEST-D-DELIVERED = IF
            S" delivered"
        ELSE
            S" uncertain"
        THEN R> CV-STRING! IF -1 EXIT THEN
    S" destination" 5 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        >R SWDEST-PROFILE$ R> CV-STRING! IF -1 EXIT THEN
    S" uri" 6 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        >R _STM-SITE-DEST-F-URI$ R> CV-STRING! IF -1 EXIT THEN
    S" cid" 7 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        >R _STM-SITE-DEST-F-CID$ R> CV-STRING! IF -1 EXIT THEN
    0 ;

\ Asks Library to record the first post it is yet to record; a post the
\ destination no longer holds as finished has nothing to record.
: _STM-RECORD-NEXT  ( -- )
    BEGIN _STM-POSTED-N WHILE
        0 _STM-POSTED-NTH _STP-KIND + @ _STM-DEST-SITE = IF
            _STM-SITE-DEST IF
                0 _STM-POSTED-NTH _STP-RID + _STM-SITE-DEST-FINISHED@ 0= IF
                    CBR-NEW IF DROP EXIT THEN
                    DUP CBR.ARGS _STM-SITE-RECORD-ARGS! IF CBR-FREE EXIT THEN
                    S" library.document.record-delivery" ROT
                        _STM-ASK-RECORD _STM-ASK
                    IF _STM-NOW-MS _STM-ASK-RETRY-MS + _STM-ASK-AT ! THEN
                    EXIT
                THEN
            THEN
        ELSE
            _STM-DEST IF
                0 _STM-POSTED-NTH _STP-RID + _STM-DEST-FINISHED@ 0= IF
                    CBR-NEW IF DROP EXIT THEN
                    DUP CBR.ARGS _STM-RECORD-ARGS! IF CBR-FREE EXIT THEN
                    S" library.document.record-delivery" ROT
                        _STM-ASK-RECORD _STM-ASK
                    IF _STM-NOW-MS _STM-ASK-RETRY-MS + _STM-ASK-AT ! THEN
                    EXIT
                THEN
            THEN
        THEN
        _STM-POSTED-DROP
    REPEAT ;

\ Library answered: the delivery is recorded, Library will not take it,
\ or Streams asks again after a while.
: _STM-RECORDED  ( request -- )
    CBR.STATUS @ CASE
        CBUS-S-OK OF _STM-POSTED-DROP ENDOF
        CBUS-S-NO-EFFECT OF _STM-POSTED-DROP ENDOF
        CBUS-S-INVALID OF _STM-POSTED-DROP ENDOF
        CBUS-S-NOT-FOUND OF _STM-POSTED-DROP ENDOF
        CBUS-S-DENIED OF _STM-POSTED-DROP ENDOF
        >R _STM-NOW-MS _STM-ASK-RETRY-MS + _STM-ASK-AT ! R>
    ENDCASE ;

\ --- New post ---

: _STM-NEW-FAILED  ( -- )
    S" A new post could not start; Library did not answer" 2600
        ASHELL-TOAST-WARNING ;

: _STM-NEW-STATUS  ( -- )
    _STM-NEW-KIND @ _STM-DEST-SITE = IF
        _STM-SITE-DEST-BOUND? 0= IF
            S" New website post needs a Website destination in this Practice" 2600
                ASHELL-TOAST-WARNING EXIT
        THEN
    ELSE
        _STM-DESTINATION-BOUND? IF
            _STM-DEST-BLUESKY _STM-NEW-KIND !
        ELSE _STM-SITE-DEST-BOUND? IF
            _STM-DEST-SITE _STM-NEW-KIND !
        ELSE
            S" New post needs a destination in this Practice" 2600
                ASHELL-TOAST-WARNING EXIT
        THEN THEN
    THEN
    _STM-DRAFTS-LOC 0= IF
        S" New post needs a drafts collection in this Practice" 2600
            ASHELL-TOAST-WARNING EXIT
    THEN
    _STM-NEW-KIND @ _STM-EDIT-KIND !
    CBR-NEW IF DROP _STM-NEW-FAILED EXIT THEN
    DUP CBR.ARGS CV-NULL!
    S" library.status" ROT _STM-ASK-STATUS _STM-ASK
    IF _STM-NEW-FAILED THEN ;

\ Library's status: its generation, at which the draft is made.
: _STM-NEW-STATUSED  ( request -- )
    DUP CBR.STATUS @ IF DROP _STM-NEW-FAILED EXIT THEN
    S" logical_generation" ROT CBR.RESULT CV-MAP-FIND ?DUP 0= IF
        _STM-NEW-FAILED EXIT
    THEN
    CV-DATA@ _STM-GENERATION ! _STM-W-CREATE _STM-WANT ! ;

: _STM-NEW-TITLE$  ( -- a u )
    _STM-NEW-KIND @ _STM-DEST-SITE = IF
        S" Website post"
    ELSE
        S" Bluesky post"
    THEN ;

: _STM-NEW-MEDIA$  ( -- a u )
    _STM-NEW-KIND @ _STM-DEST-SITE = IF
        S" text/markdown"
    ELSE
        S" text/plain"
    THEN ;

: _STM-NEW-PROFILE$  ( -- a u )
    _STM-NEW-KIND @ _STM-DEST-SITE = IF
        SWDEST-PROFILE$
    ELSE
        SPDEST-PROFILE$
    THEN ;

\ The arguments of the draft Library makes: empty text in the drafts
\ collection, written for the destination.
: _STM-CREATE-ARGS!  ( value -- ior )
    _STA-V !
    6 _STA-V @ CV-MAP! IF -1 EXIT THEN
    S" expected_logical_generation" 0 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        _STM-GENERATION @ SWAP CV-INT!
    S" title" 1 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        >R _STM-NEW-TITLE$ R> CV-STRING! IF -1 EXIT THEN
    S" media_type" 2 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        >R _STM-NEW-MEDIA$ R> CV-STRING! IF -1 EXIT THEN
    S" content" 3 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        >R _STM-HEX 0 R> CV-STRING! IF -1 EXIT THEN
    S" collection" 4 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        _STM-CAP-LOC QLOC.REF RREF.ID SWAP _STA-RREF! IF -1 EXIT THEN
    S" destination" 5 _STA-SLOT ?DUP 0= IF -1 EXIT THEN
        >R _STM-NEW-PROFILE$ R> CV-STRING! IF -1 EXIT THEN
    0 ;

: _STM-NEW-CREATE  ( -- )
    _STM-DRAFTS-LOC 0= IF _STM-NEW-FAILED EXIT THEN
    CBR-NEW IF DROP _STM-NEW-FAILED EXIT THEN
    DUP CBR.INVOCATION-ID RID-SIZE RNG-BYTES
    DUP CBR.ARGS _STM-CREATE-ARGS! IF CBR-FREE _STM-NEW-FAILED EXIT THEN
    S" library.document.create" ROT _STM-ASK-CREATE _STM-ASK
    IF _STM-NEW-FAILED THEN ;

\ Library made the draft: Pad opens it.
: _STM-NEW-CREATED  ( request -- )
    DUP CBR.STATUS @ IF DROP _STM-NEW-FAILED EXIT THEN
    XVER-RESOURCE$ ROT CBR.RESULT CV-MAP-FIND ?DUP 0= IF
        _STM-NEW-FAILED EXIT
    THEN
    _STM-CAP-RREF IRES-RREF@ IRES-S-OK <> IF _STM-NEW-FAILED EXIT THEN
    _STM-CAP-RREF RREF.ID _STM-WANT-RID RID-COPY
    _STM-W-OPEN _STM-WANT ! ;

\ --- A draft opened in Pad, with the destination's profile ---

\ The profile Pad holds the text to: the label, the destination's
\ locator, and the characters and bytes it takes (0 for unbounded).
: _STM-PROFILE!  ( value -- ior )
    >R 4 R@ CV-MAP! IF R> DROP -1 EXIT THEN
    _STM-EDIT-KIND @ _STM-DEST-SITE = IF
        S" label" 0 R@ CV-MAP-SLOT! IF DROP R> DROP -1 EXIT THEN
            >R SWDEST-LABEL$ R> CV-STRING! IF R> DROP -1 EXIT THEN
        S" destination" 1 R@ CV-MAP-SLOT! IF DROP R> DROP -1 EXIT THEN
            >R _STM-OWNER$ SWDEST-DESTINATION-ID R> _STA-QLOC!
            IF R> DROP -1 EXIT THEN
        S" graphemes" 2 R@ CV-MAP-SLOT! IF DROP R> DROP -1 EXIT THEN
            0 SWAP CV-INT!
        S" bytes" 3 R@ CV-MAP-SLOT! IF DROP R> DROP -1 EXIT THEN
            0 SWAP CV-INT!
    ELSE
        S" label" 0 R@ CV-MAP-SLOT! IF DROP R> DROP -1 EXIT THEN
            >R SPDEST-LABEL$ R> CV-STRING! IF R> DROP -1 EXIT THEN
        S" destination" 1 R@ CV-MAP-SLOT! IF DROP R> DROP -1 EXIT THEN
            >R _STM-OWNER$ SPDEST-DESTINATION-ID R> _STA-QLOC!
            IF R> DROP -1 EXIT THEN
        S" graphemes" 2 R@ CV-MAP-SLOT! IF DROP R> DROP -1 EXIT THEN
            SPDEST-GRAPHEMES SWAP CV-INT!
        S" bytes" 3 R@ CV-MAP-SLOT! IF DROP R> DROP -1 EXIT THEN
            SPDEST-BYTES SWAP CV-INT!
    THEN
    R> DROP 0 ;

: _STM-OPEN-FAILED  ( -- )
    S" Pad could not open the draft" 2600 ASHELL-TOAST-WARNING ;

\ Asks Pad to edit the draft _STM-WANT-RID names, Library's document.
: _STM-EDIT  ( -- )
    CBR-NEW IF DROP _STM-OPEN-FAILED EXIT THEN
    >R
    2 R@ CBR.ARGS CV-MAP! IF R> CBR-FREE _STM-OPEN-FAILED EXIT THEN
    S" resource" 0 R@ CBR.ARGS CV-MAP-SLOT! IF
        DROP R> CBR-FREE _STM-OPEN-FAILED EXIT
    THEN
    >R S" org.akashic.library" _STM-WANT-RID R> _STA-QLOC! IF
        R> CBR-FREE _STM-OPEN-FAILED EXIT
    THEN
    S" profile" 1 R@ CBR.ARGS CV-MAP-SLOT! IF
        DROP R> CBR-FREE _STM-OPEN-FAILED EXIT
    THEN
    _STM-PROFILE! IF R> CBR-FREE _STM-OPEN-FAILED EXIT THEN
    S" resource.edit" R> _STM-ASK-EDIT _STM-ASK
    IF _STM-OPEN-FAILED THEN ;

: _STM-EDITED  ( request -- )
    CBR.STATUS @ IF _STM-OPEN-FAILED THEN ;

\ --- The drafts list ---

\ A row: the draft's resource id, its title, a copy on the heap,
\ whether a post of it may have arrived, and which destination it is for.
 0 CONSTANT _SDR-RID
32 CONSTANT _SDR-TITLE-A
40 CONSTANT _SDR-TITLE-U
48 CONSTANT _SDR-UNCERTAIN
56 CONSTANT _SDR-KIND
64 CONSTANT _SDR-SIZE

: _STM-DRAFT-N  ( -- n ) _STM-DRAFTS RTAB-COUNT@ ;
: _STM-DRAFT-NTH  ( index -- row ) _STM-DRAFTS _SDR-SIZE RTAB-NTH ;

: _STM-DRAFTS-CLEAR  ( -- )
    _STM-DRAFT-N 0 ?DO
        I _STM-DRAFT-NTH _SDR-TITLE-A + @ ?DUP IF FREE THEN
    LOOP
    _STM-DRAFTS _SDR-SIZE RTAB-FREE
    _STM-AFTER @ ?DUP IF DUP CV-FREE FREE THEN 0 _STM-AFTER ! ;

: _STM-DRAFT-CLAMP  ( -- )
    _STM-DRAFT-N DUP 0= IF DROP 0 _STM-DRAFT-SELECTED ! EXIT THEN
    1- _STM-DRAFT-SELECTED @ 0 MAX MIN _STM-DRAFT-SELECTED ! ;

: _STM-DRAFTS-FAILED  ( -- ) _STM-DL-FAILED _STM-DRAFTS-STATE ! _STM-INVALIDATE ;

: _STM-DRAFTS-DESCRIBE  ( -- )
    _STM-DRAFTS-CLEAR
    _STM-ANY-DESTINATION-BOUND? 0= IF
        _STM-DL-NO-DESTINATION _STM-DRAFTS-STATE ! _STM-INVALIDATE EXIT
    THEN
    _STM-DRAFTS-LOC 0= IF
        _STM-DL-UNBOUND _STM-DRAFTS-STATE ! _STM-INVALIDATE EXIT
    THEN
    _STM-DL-LOADING _STM-DRAFTS-STATE !
    CBR-NEW IF DROP _STM-DRAFTS-FAILED EXIT THEN
    >R 1 R@ CBR.ARGS CV-MAP! IF R> CBR-FREE _STM-DRAFTS-FAILED EXIT THEN
    S" collection" 0 R@ CBR.ARGS CV-MAP-SLOT! IF
        DROP R> CBR-FREE _STM-DRAFTS-FAILED EXIT
    THEN
    _STM-CAP-LOC QLOC.REF RREF.ID SWAP _STA-RREF! IF
        R> CBR-FREE _STM-DRAFTS-FAILED EXIT
    THEN
    S" library.collection.describe" R> _STM-ASK-DESCRIBE _STM-ASK
    IF _STM-DRAFTS-FAILED THEN
    _STM-INVALIDATE ;

\ The collection's state: a page of it at that state.
: _STM-DRAFTS-DESCRIBED  ( request -- )
    DUP CBR.STATUS @ IF DROP _STM-DRAFTS-FAILED EXIT THEN
    CBR.RESULT >R
    S" collection_domain_revision" R@ CV-MAP-FIND ?DUP 0= IF
        R> DROP _STM-DRAFTS-FAILED EXIT
    THEN
    CV-DATA@ _STM-COLLECTION-REV !
    S" request_digest" R> CV-MAP-FIND ?DUP 0= IF _STM-DRAFTS-FAILED EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@ _STM-COLLECTION-SEAL XVER-DIGEST@ 0= IF
        _STM-DRAFTS-FAILED EXIT
    THEN
    _STM-W-PAGE _STM-WANT ! ;

: _STM-DRAFTS-PAGE  ( -- )
    _STM-DRAFTS-LOC 0= IF _STM-DRAFTS-FAILED EXIT THEN
    CBR-NEW IF DROP _STM-DRAFTS-FAILED EXIT THEN
    DUP CBR.ARGS _STA-V !
    5 _STA-V @ CV-MAP! IF CBR-FREE _STM-DRAFTS-FAILED EXIT THEN
    S" collection" 0 _STA-SLOT ?DUP 0= IF CBR-FREE _STM-DRAFTS-FAILED EXIT THEN
        _STM-CAP-LOC QLOC.REF RREF.ID SWAP _STA-RREF! IF
        CBR-FREE _STM-DRAFTS-FAILED EXIT
    THEN
    S" collection_domain_revision" 1 _STA-SLOT ?DUP 0= IF
        CBR-FREE _STM-DRAFTS-FAILED EXIT
    THEN
        _STM-COLLECTION-REV @ SWAP CV-INT!
    S" request_digest" 2 _STA-SLOT ?DUP 0= IF CBR-FREE _STM-DRAFTS-FAILED EXIT THEN
        _STM-COLLECTION-SEAL SWAP _STA-HEX! IF CBR-FREE _STM-DRAFTS-FAILED EXIT THEN
    S" after" 3 _STA-SLOT ?DUP 0= IF CBR-FREE _STM-DRAFTS-FAILED EXIT THEN
        _STM-AFTER @ ?DUP IF
            SWAP CV-COPY IF CBR-FREE _STM-DRAFTS-FAILED EXIT THEN
        ELSE
            CV-NULL!
        THEN
    \ A page as long as Library's query interface admits, 32 rows.
    S" limit" 4 _STA-SLOT ?DUP 0= IF CBR-FREE _STM-DRAFTS-FAILED EXIT THEN
        32 SWAP CV-INT!
    S" library.document.facts" ROT _STM-ASK-FACTS _STM-ASK
    IF _STM-DRAFTS-FAILED THEN ;

VARIABLE _SDA-DOC
VARIABLE _SDA-UNCERTAIN
VARIABLE _SDA-KIND

\ How a draft's posts went: true when one was delivered, and whether one
\ may have arrived into _SDA-UNCERTAIN.
: _STM-DRAFT-DELIVERED?  ( -- flag )
    0 _SDA-UNCERTAIN !
    S" deliveries" _SDA-DOC @ CV-MAP-FIND ?DUP 0= IF 0 EXIT THEN
    DUP CV-LEN@ 0 ?DO
        I OVER CV-LIST-NTH ?DUP IF
            S" outcome" ROT CV-MAP-FIND ?DUP IF
                DUP CV-DATA@ SWAP CV-LEN@
                2DUP S" delivered" STR-STR= IF
                    2DROP DROP -1 UNLOOP EXIT
                THEN
                S" uncertain" STR-STR= IF -1 _SDA-UNCERTAIN ! THEN
            THEN
        THEN
    LOOP
    DROP 0 ;

\ A document of a facts page joins the list when it is written for a
\ destination this Practice binds and none of its posts was delivered.
: _STM-DRAFT-ADD  ( document -- )
    _SDA-DOC !
    S" destination" _SDA-DOC @ CV-MAP-FIND ?DUP 0= IF EXIT THEN
    DUP CV-TYPE@ CV-T-STRING <> IF DROP EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@
    0 _SDA-KIND !
    2DUP SPDEST-PROFILE$ STR-STR= IF
        _STM-DESTINATION-BOUND? IF _STM-DEST-BLUESKY _SDA-KIND ! THEN
    ELSE 2DUP SWDEST-PROFILE$ STR-STR= IF
        _STM-SITE-DEST-BOUND? IF _STM-DEST-SITE _SDA-KIND ! THEN
    THEN THEN
    2DROP
    _SDA-KIND @ 0= IF EXIT THEN
    _STM-DRAFT-DELIVERED? IF EXIT THEN
    XVER-RESOURCE$ _SDA-DOC @ CV-MAP-FIND ?DUP 0= IF EXIT THEN
    _STM-CAP-RREF IRES-RREF@ IRES-S-OK <> IF EXIT THEN
    _STM-DRAFTS _SDR-SIZE RTAB-RESERVE IF EXIT THEN
    _STM-DRAFT-N _STM-DRAFTS _SDR-SIZE RTAB-INSERT
    DUP _SDR-SIZE 0 FILL
    _STM-CAP-RREF RREF.ID OVER _SDR-RID + RID-COPY
    _SDA-UNCERTAIN @ OVER _SDR-UNCERTAIN + !
    _SDA-KIND @ OVER _SDR-KIND + !
    S" title" _SDA-DOC @ CV-MAP-FIND ?DUP IF
        DUP CV-DATA@ SWAP CV-LEN@                    ( row a u )
        DUP ALLOCATE IF DROP 2DROP DROP EXIT THEN    ( row a u copy )
        >R TUCK R@ SWAP MOVE                          ( row u )
        OVER _SDR-TITLE-U + ! R> SWAP _SDR-TITLE-A + !
    ELSE
        DROP
    THEN ;

\ A page of the collection: its drafts join the list, and the next page,
\ when there is one, is asked for.
: _STM-DRAFTS-PAGED  ( request -- )
    DUP CBR.STATUS @ IF DROP _STM-DRAFTS-FAILED EXIT THEN
    CBR.RESULT >R
    S" documents" R@ CV-MAP-FIND ?DUP IF
        DUP CV-LEN@ 0 ?DO
            I OVER CV-LIST-NTH ?DUP IF _STM-DRAFT-ADD THEN
        LOOP
        DROP
    THEN
    _STM-AFTER @ ?DUP IF DUP CV-FREE FREE THEN 0 _STM-AFTER !
    S" next" R> CV-MAP-FIND ?DUP IF
        DUP CV-TYPE@ CV-T-NULL <> IF
            CV-SIZE ALLOCATE IF 2DROP _STM-DRAFTS-FAILED EXIT THEN
            DUP CV-INIT
            TUCK CV-COPY IF DUP CV-FREE FREE _STM-DRAFTS-FAILED EXIT THEN
            _STM-AFTER ! _STM-W-PAGE _STM-WANT ! EXIT
        THEN
        DROP
    THEN
    _STM-DRAFT-CLAMP
    _STM-DL-READY _STM-DRAFTS-STATE ! _STM-INVALIDATE ;

\ --- The destination, loaded the first time it is used ---

\ Streams' Bluesky destination, and what it needs that the boot does not
\ load, is a later root (utils/later-root.f).  Streams loads it the first
\ time a person sends a post or reads a delivery, through KDOS's module
\ loader as a boot's REQUIRE loads, and it stays loaded; each instance
\ then opens an owner of its own on its sources' store.  Desk's review
\ of a send asks Streams for its preview before the person can send, so
\ the preview asks for the load: a notice says that posting is loading,
\ it is painted, and the next tick loads.  A send or a read that comes
\ first loads at once.  A system that does not carry the module, or a
\ load that fails, gives a notice and refuses, and the next use tries
\ again.  A post an earlier run left waiting in the outbox has Streams
\ ask for the load as it opens, so that the post goes out without
\ waiting for the person's next one.
LATER-ROOT _STM-DESTINATION-ROOT /tui/applets/streams/post-destination.f
LATER-ROOT _STM-SITE-DEST-ROOT /tui/applets/streams/site-publish.f

: _STM-STORE-OPEN?  ( -- flag )
    _STM-FEEDS-OPEN? IF _STM-FEEDS FEEDSRC-STORE@ NIP NIP NIP 0= ELSE 0 THEN ;

VARIABLE _STMD-SPOOL
VARIABLE _STMD-WORK
VARIABLE _STMD-RO

\ Opens the instance's owner on the sources' store, as the account Desk
\ lends, once the destination's module has loaded: true when it is open.
: _STM-DEST-START  ( -- open? )
    _STM-DEST IF -1 EXIT THEN
    SPDEST-ENTRIES @ 0= IF 0 EXIT THEN
    _STM-FEEDS-OPEN? 0= IF 0 EXIT THEN
    _STM-FEEDS FEEDSRC-STORE@ IF DROP 2DROP 0 EXIT THEN
    _STMD-RO ! _STMD-WORK ! _STMD-SPOOL !
    SPDEST-ENTRIES @ SPDE-OWNER-SIZE + @ ALLOCATE IF DROP 0 EXIT THEN
    DUP _STM-DEST-INIT >R
    _STMD-SPOOL @ _STMD-WORK @ _STMD-RO @
    ATAS-ID$ _STM-CURRENT-INSTANCE @ CINST-SERVICE
    ['] _STM-WALL-CLOCK 0 ['] _STM-POST-HEARD 0 R@ _STM-DEST-OPEN IF
        R> FREE 0 EXIT
    THEN
    R> _STM-DEST-OWNER ! -1 ;

\ Closes the instance's owner and gives it back: false while the post it
\ cancelled still cleans up, so the caller asks again.
: _STM-DEST-STOP  ( -- detached? )
    _STM-DEST 0= IF -1 EXIT THEN
    _STM-NOW-MS _STM-DEST-CLOSE IF 0 EXIT THEN
    _STM-DEST FREE 0 _STM-DEST-OWNER ! -1 ;

: _STM-DEST-REFUSED  ( a u -- )  2600 ASHELL-TOAST-WARNING ;

\ The destination open for this instance, loading its module first when
\ no load has yet: true when it is open.
: _STM-DEST-READY?  ( -- open? )
    _STM-DEST IF -1 EXIT THEN
    SPDEST-ENTRIES @ 0= IF
        _STM-DESTINATION-ROOT LATER-CARRIED? 0= IF
            S" Bluesky posting is not part of this system" _STM-DEST-REFUSED 0 EXIT
        THEN
        _STM-DESTINATION-ROOT LATER-LOAD DROP
        SPDEST-ENTRIES @ 0= IF
            S" Bluesky posting could not be loaded" _STM-DEST-REFUSED 0 EXIT
        THEN
    THEN
    _STM-DEST-START ;

\ A review asks for the destination: until its module has loaded, a
\ notice says why the next moment pauses, and the tick after it is
\ painted loads it.  False when this system does not carry it.
: _STM-DEST-WANTED  ( -- carried? )
    SPDEST-ENTRIES @ IF -1 EXIT THEN
    _STM-DESTINATION-ROOT LATER-CARRIED? 0= IF
        S" Bluesky posting is not part of this system" _STM-DEST-REFUSED 0 EXIT
    THEN
    _STM-DEST-WANT @ 0= IF
        S" Loading Bluesky posting" 1600 ASHELL-TOAST
        1 _STM-DEST-WANT !
    THEN
    -1 ;

\ Whether the outbox holds a post waiting to go out.  Only a destination
\ queues posts in Streams' store, so a ready attempt is one of its posts.
CREATE _STM-WAITING STREAMS-OPATT-SIZE ALLOT
: _STM-POST-WAITING?  ( -- flag )
    _STM-FEEDS-OPEN? 0= IF 0 EXIT THEN
    _STM-FEEDS FEEDSRC-STORE@ IF DROP 2DROP 0 EXIT THEN
    DROP _STM-WAITING -ROT STREAMS-SPOOL-READY@ STREAMS-SPOOL-S-OK = ;

: _STM-DEST-WANT-TICK  ( -- )
    _STM-DEST-WANT @ 0= IF EXIT THEN
    _STM-DEST-WANT @ 1 = IF 2 _STM-DEST-WANT ! EXIT THEN
    0 _STM-DEST-WANT !
    _STM-DEST-READY? DROP ;

\ --- Website destination, loaded the first time it is used ---

VARIABLE _STMS-SITE

: _STM-SITE-DEST-START  ( -- open? )
    _STM-SITE-DEST IF -1 EXIT THEN
    SWDEST-ENTRIES @ 0= IF 0 EXIT THEN
    SSITE-ROLE$ _STM-ROLE-PLACE DUP 0= IF EXIT THEN _STMS-SITE !
    SWDEST-ENTRIES @ SWDE-OWNER-SIZE + @ ALLOCATE IF DROP 0 EXIT THEN
    DUP _STM-SITE-DEST-INIT >R
    _STM-SITE-DEST-CFG SWDC-INIT
    _STM-CURRENT-INSTANCE @ CINST-HOME _STM-SITE-DEST-CFG SWDC.HOME !
    _STMS-SITE @ _STM-SITE-DEST-CFG SWDC.SITE !
    _STMS-SITE @ PLACE-LABEL
        _STM-SITE-DEST-CFG SWDC.TITLE-U ! _STM-SITE-DEST-CFG SWDC.TITLE-A !
    SWDEST-TEMPLATES-ROLE$ _STM-ROLE-PLACE _STM-SITE-DEST-CFG SWDC.TEMPLATES !
    _STM-SITE-LISTENER @ _STM-SITE-DEST-CFG SWDC.LISTENER !
    _STM-HOME-READ-ONLY? _STM-SITE-DEST-CFG SWDC.READ-ONLY !
    ['] _STM-WALL-CLOCK _STM-SITE-DEST-CFG SWDC.CLOCK-XT !
    0 _STM-SITE-DEST-CFG SWDC.CLOCK-CTX !
    ['] _STM-SITE-POST-HEARD _STM-SITE-DEST-CFG SWDC.RECORDER-XT !
    0 _STM-SITE-DEST-CFG SWDC.RECORDER-CTX !
    0 _STM-SITE-DEST-CFG SWDC.SITE-ID !
    _STM-SITE-DEST-CFG R@ _STM-SITE-DEST-OPEN IF
        R> FREE 0 EXIT
    THEN
    R> _STM-SITE-DEST-OWNER ! -1 ;

: _STM-SITE-DEST-STOP  ( -- )
    _STM-SITE-DEST DUP 0= IF DROP EXIT THEN
    DUP _STM-SITE-DEST-CLOSE FREE
    0 _STM-SITE-DEST-OWNER ! ;

: _STM-SITE-DEST-READY?  ( -- open? )
    _STM-SITE-DEST IF -1 EXIT THEN
    SWDEST-ENTRIES @ 0= IF
        _STM-SITE-DEST-ROOT LATER-CARRIED? 0= IF
            S" Website publishing is not part of this system" _STM-DEST-REFUSED 0 EXIT
        THEN
        _STM-SITE-DEST-ROOT LATER-LOAD DROP
        SWDEST-ENTRIES @ 0= IF
            S" Website publishing could not be loaded" _STM-DEST-REFUSED 0 EXIT
        THEN
    THEN
    _STM-SITE-DEST-START ;

: _STM-SITE-DEST-WANTED  ( -- carried? )
    SWDEST-ENTRIES @ IF -1 EXIT THEN
    _STM-SITE-DEST-ROOT LATER-CARRIED? 0= IF
        S" Website publishing is not part of this system" _STM-DEST-REFUSED 0 EXIT
    THEN
    _STM-SITE-DEST-WANT @ 0= IF
        S" Loading website publishing" 1600 ASHELL-TOAST
        1 _STM-SITE-DEST-WANT !
    THEN
    -1 ;

: _STM-SITE-DEST-WANT-TICK  ( -- )
    _STM-SITE-DEST-WANT @ 0= IF EXIT THEN
    _STM-SITE-DEST-WANT @ 1 = IF 2 _STM-SITE-DEST-WANT ! EXIT THEN
    0 _STM-SITE-DEST-WANT !
    _STM-SITE-DEST-READY? DROP ;

\ --- Driving the requests ---

\ The completed request in flight, read by what it asked.
: _STM-ASK-READ  ( request -- )
    _STM-ASK-STEP @ CASE
        _STM-ASK-RECORD OF _STM-RECORDED ENDOF
        _STM-ASK-STATUS OF _STM-NEW-STATUSED ENDOF
        _STM-ASK-CREATE OF _STM-NEW-CREATED ENDOF
        _STM-ASK-EDIT OF _STM-EDITED ENDOF
        _STM-ASK-DESCRIBE OF _STM-DRAFTS-DESCRIBED ENDOF
        _STM-ASK-FACTS OF _STM-DRAFTS-PAGED ENDOF
        >R DROP R>
    ENDCASE ;

\ What the person asked, then the deliveries Library is to record.
: _STM-ASK-NEXT  ( -- )
    _STM-WANT @ _STM-W-NONE _STM-WANT ! CASE
        _STM-W-NEW OF _STM-NEW-STATUS ENDOF
        _STM-W-CREATE OF _STM-NEW-CREATE ENDOF
        _STM-W-OPEN OF _STM-EDIT ENDOF
        _STM-W-DRAFTS OF _STM-DRAFTS-DESCRIBE ENDOF
        _STM-W-PAGE OF _STM-DRAFTS-PAGE ENDOF
        >R _STM-NOW-MS _STM-ASK-AT @ - 0< 0= IF _STM-RECORD-NEXT THEN R>
    ENDCASE ;

DEFER _STM-DLOG-FEEDS-TICK   ( -- )
DEFER _STM-DLOG-FEEDS-CLOSE  ( -- )

\ Each tick loads the destination a review asked for, carries the post
\ under way on, wakes held delivery-feed waits, and reads a completed
\ request; with none in flight, Streams asks its next.
: _STM-POSTS-TICK  ( -- )
    _STM-DEST-WANT-TICK
    _STM-SITE-DEST-WANT-TICK
    _STM-DEST IF _STM-NOW-MS _STM-DEST-TICK DROP THEN
    _STM-DLOG-FEEDS-TICK
    _STM-ASK-REQ @ ?DUP IF
        _STM-ASK-DONE @ 0= IF DROP EXIT THEN
        _STM-ASK-READ
        _STM-ASK-REQ @ ?DUP IF CBR-FREE THEN
        0 _STM-ASK-REQ ! 0 _STM-ASK-DONE ! _STM-ASK-NONE _STM-ASK-STEP !
    THEN
    _STM-ASK-NEXT ;

\ What Streams asks and lists, from nothing; and the destinations on the
\ sources' store when their modules have loaded already, so the posts an
\ earlier instance queued go on.  Before its first load, a post an earlier
\ run left in the outbox asks for it.
: _STM-POSTS-OPEN  ( -- )
    0 _STM-DEST-OWNER ! 0 _STM-DEST-WANT !
    0 _STM-SITE-DEST-OWNER ! 0 _STM-SITE-DEST-WANT !
    0 _STM-NEW-KIND ! 0 _STM-EDIT-KIND !
    _STM-POSTED RTAB-SIZE 0 FILL _STM-DRAFTS RTAB-SIZE 0 FILL
    _STM-FEED-HELD RTAB-SIZE 0 FILL
    _STM-CURRENT-INSTANCE @ CINST-HOME _STM-DLOG SDLOG-OPEN DROP
    0 _STM-ASK-REQ ! 0 _STM-ASK-DONE ! 0 _STM-ASK-AT ! 0 _STM-AFTER !
    _STM-ASK-NONE _STM-ASK-STEP ! _STM-W-NONE _STM-WANT !
    _STM-DL-NONE _STM-DRAFTS-STATE ! 0 _STM-DRAFT-SELECTED !
    SWDEST-ENTRIES @ IF _STM-SITE-DEST-BOUND? IF _STM-SITE-DEST-START DROP THEN THEN
    _STM-DEST-START IF EXIT THEN
    SPDEST-ENTRIES @ IF EXIT THEN
    _STM-POST-WAITING? IF _STM-DEST-WANTED DROP THEN ;

\ Closes the destinations and gives back what Streams asked and listed;
\ false while the post it cancelled still cleans up.
: _STM-POSTS-RELEASE  ( -- detached? )
    _STM-DEST-STOP 0= IF 0 EXIT THEN
    _STM-SITE-DEST-STOP
    _STM-DLOG-FEEDS-CLOSE
    _STM-DLOG SDLOG-CLOSE
    _STM-ASK-RELEASE
    _STM-POSTED _STP-SIZE RTAB-FREE
    _STM-DRAFTS-CLEAR -1 ;

\ Whether no post is going out.
: _STM-POSTS-QUIESCE?  ( -- flag )
    _STM-DEST 0= IF -1 EXIT THEN _STM-DEST-IDLE? ;

\ --- The person's actions ---

: _STM-NEW-POST  ( -- )
    _STM-STORE-OPEN? 0= IF
        S" Posting needs Streams' store, which is not open" 2600
            ASHELL-TOAST-WARNING EXIT
    THEN
    0 _STM-NEW-KIND !
    _STM-W-NEW _STM-WANT ! ;

: _STM-NEW-SITE-POST  ( -- )
    _STM-STORE-OPEN? 0= IF
        S" Posting needs Streams' store, which is not open" 2600
            ASHELL-TOAST-WARNING EXIT
    THEN
    _STM-DEST-SITE _STM-NEW-KIND !
    _STM-W-NEW _STM-WANT ! ;

: _STM-OPEN-DRAFTS  ( -- )
    _STM-V-DRAFTS _STM-VIEW !
    _STM-W-DRAFTS _STM-WANT ! _STM-DL-LOADING _STM-DRAFTS-STATE !
    _STM-DRAFT-CLAMP _STM-SET-VIEW-LABEL _STM-INVALIDATE ;

\ The draft in row INDEX, opened in Pad.
: _STM-DRAFT-OPEN  ( index -- )
    DUP _STM-DRAFT-N < 0= IF DROP EXIT THEN
    _STM-DRAFT-NTH
    DUP _SDR-KIND + @ _STM-EDIT-KIND !
    _SDR-RID + _STM-WANT-RID RID-COPY
    _STM-W-OPEN _STM-WANT ! ;

\ ---------------------------------------------------------------------
\ Direct TUI
\ ---------------------------------------------------------------------

VARIABLE _STM-DW
VARIABLE _STM-DH
VARIABLE _STM-ROW

3 CONSTANT _STM-BLUESKY-FIRST-ROW
5 CONSTANT _STM-THREAD-FIRST-ROW

\ --- Cards ---
\ The timeline and the context view are card lists (list.f) over the
\ feed.  Streams' selection is the truth: the shown list follows it and
\ reports a new selection or an open back, and each list keeps its own
\ view.  A card is one post, its author and time, its text, and "reply"
\ when it replies; links in the text are marked as links.

\ A card's first line: the author, two spaces, and the time, which the
\ card shows to the length the capabilities declare for a time.
BFM-HANDLE-CAP 2 + _STM-CAP-DATETIME-MAX + CONSTANT _STM-CARD-HEAD-CAP
CREATE _STM-CARD-HEAD _STM-CARD-HEAD-CAP ALLOT
VARIABLE _STM-CARD-HEAD-U

: _STM-CARD-HEAD+  ( addr len -- )
    _STM-CARD-HEAD-CAP _STM-CARD-HEAD-U @ - MIN
    >R _STM-CARD-HEAD _STM-CARD-HEAD-U @ + R@ MOVE
    R> _STM-CARD-HEAD-U +! ;

: _STM-CARD-HEAD$  ( index -- addr len )
    0 _STM-CARD-HEAD-U !
    DUP _STM-AUTHOR _STM-CARD-HEAD+
    S"   " _STM-CARD-HEAD+
    _STM-TIME _STM-CARD-HEAD+
    _STM-CARD-HEAD _STM-CARD-HEAD-U @ ;

: _STM-REPLY$  ( index -- addr len )
    DUP 0< OVER _STM-ITEM-COUNT >= OR IF DROP 0 0 EXIT THEN
    _STM-ITEM BFM.ITEM.FLAGS @ BFM-F-REPLY AND IF S" reply" ELSE 0 0 THEN ;

\ The lists' callbacks may run while another instance is active.  A
\ timeline row is a feed index; a context row is the context's Nth post,
\ or -1 when there is none.
: _STM-CARD-INDEX  ( row list -- index )
    DUP LST-CONTEXT@ _STM-ACTIVATE
    _STM-THREAD-LIST @ <> IF EXIT THEN
    _STM-THREAD-NTH 0= IF DROP -1 THEN ;

: _STM-CARD-KEY  ( row list -- key )  DROP 1+ ;

: _STM-CARD-FIELD  ( row column list -- addr len )
    ROT SWAP _STM-CARD-INDEX SWAP              ( index column )
    DUP 0= IF DROP _STM-CARD-HEAD$ EXIT THEN
    1 = IF _STM-TEXT ELSE _STM-REPLY$ THEN ;

: _STM-CARD-STYLE  ( text-a text-u map row column list -- styled? )
    DROP NIP 1 = IF SYN-SCAN-URLS -1 ELSE 2DROP DROP 0 THEN ;

: _STM-CARD-SELECTED  ( row list -- )
    _STM-CARD-INDEX DUP 0< IF DROP EXIT THEN
    DUP _STM-SELECTED @ = IF DROP EXIT THEN
    _STM-SELECTED-OWNER! _STM-INVALIDATE ;

: _STM-CARD-OPENED  ( row list -- )
    NIP LST-CONTEXT@ _STM-ACTIVATE _STM-OPEN-THREAD ;

\ _STM-TEXT-COLUMNS ( columns n -- )   N unlabelled text columns.
: _STM-TEXT-COLUMNS  ( columns n -- )
    2DUP LST-COLUMN-SIZE * 0 FILL
    0 ?DO LST-TEXT-COLUMN OVER I LST-COLUMN-SIZE * + LST-COLUMN-KIND + ! LOOP
    DROP ;

: _STM-CARD-COLUMNS-INIT  ( -- )
    _STM-CARD-COLUMNS _STM-CARD-FIELDS _STM-TEXT-COLUMNS ;

\ _STM-CARDS-NEW ( rgn -- list )   A card list in RGN.
: _STM-CARDS-NEW  ( rgn -- list )
    ['] _STM-CARD-KEY ['] _STM-CARD-FIELD LST-NEW
    _STM-CURRENT-INSTANCE @ OVER LST-CONTEXT!
    _STM-CARD-COLUMNS _STM-CARD-FIELDS 2 PICK LST-COLUMNS!
    LST-CARDS LST-UNTRUSTED OR OVER LST-MODE!
    ['] _STM-CARD-STYLE OVER LST-STYLE!
    ['] _STM-CARD-SELECTED OVER LST-ON-SELECT
    ['] _STM-CARD-OPENED OVER LST-ON-OPEN ;

\ _STM-CARD-ROWS ( first-row -- rows )
\   The rows from FIRST-ROW down to the panel's last.
: _STM-CARD-ROWS  ( first-row -- rows )
    _STM-DH @ SWAP - _STM-NONNEG ;

VARIABLE _STM-CP-LIST

\ _STM-CARDS-PLACE ( first-row list -- resized? )
\   Place a list under its view's heading.
: _STM-CARDS-PLACE  ( first-row list -- resized? )
    _STM-CP-LIST !
    _STM-PANEL-RGN @ DUP RGN-ROW 2 PICK + SWAP RGN-COL
    ROT _STM-CARD-ROWS _STM-DW @                  ( row col h w )
    OVER _STM-CP-LIST @ WDG-REGION RGN-H <> >R
    _STM-CP-LIST @ WDG-REGION RGN-BOUNDS! R> ;

\ _STM-CARDS-ROWS ( count list -- changed? )
\   Give the list COUNT rows when it has another number, its view kept
\   where it was as far as the rows allow.
: _STM-CARDS-ROWS  ( count list -- changed? )
    2DUP LST-COUNT = IF 2DROP 0 EXIT THEN
    DUP LST-SCROLL-INFO DROP NIP >R
    TUCK LST-ROWS!
    R> SWAP LST-SCROLL-SET -1 ;

\ _STM-CARDS-FOLLOW ( row list changed? -- )
\   Select the selected post's ROW, and show it, when the list has another
\   selected or its place or rows CHANGED.  Otherwise the list keeps its
\   view, wherever its wheel has scrolled it.
: _STM-CARDS-FOLLOW  ( row list changed? -- )
    >R OVER 0< IF 2DROP R> DROP EXIT THEN
    2DUP LST-SELECTED = R> 0= AND IF 2DROP EXIT THEN
    LST-SELECT ;

\ A list draws in its place, in the panel's colours.
: _STM-DRAW-CARDS  ( list -- )
    ?DUP 0= IF EXIT THEN
    DUP LST-COUNT 0= IF DROP EXIT THEN
    253 234 0 DRW-STYLE! DRW-STYLE-SAVE
    _STM-PANEL-RGN @ WDG-DRAW-IN ;

: _STM-DRAW-BLUESKY  ( -- )
    _STM-ITEM-COUNT 0= IF
        244 234 0 DRW-STYLE!
        _STM-LIVE-AVAILABLE? IF
            S" No feed is loaded. Press A to choose a public actor."
        ELSE
            S" No feed is loaded. Streams is offline."
        THEN
        4 2 DRW-TEXT EXIT
    THEN
    _STM-BLUESKY-LIST @ _STM-DRAW-CARDS ;

: _STM-DRAW-THREAD  ( -- )
    244 234 0 DRW-STYLE! S" Retained timeline context (partial)" 3 2 DRW-TEXT
    S" root " 4 2 DRW-TEXT
    _STM-THREAD-ROOT$ 4 7 DRW-TEXT-UNTRUSTED
    _STM-THREAD-LIST @ _STM-DRAW-CARDS ;

3 CONSTANT _STM-SOURCE-FIRST-ROW
3 CONSTANT _STM-EVENT-FIRST-ROW
3 CONSTANT _STM-DRAFT-FIRST-ROW

\ One line of a card, composed for the list to draw or publish at once.
\ The list clips a line to its width, which no screen makes this long.
512 CONSTANT _STM-LINE-CAP
CREATE _STM-LINE _STM-LINE-CAP ALLOT
VARIABLE _STM-LINE-U

: _STM-LINE+  ( addr len -- )
    _STM-LINE-CAP _STM-LINE-U @ - MIN
    >R _STM-LINE _STM-LINE-U @ + R@ MOVE
    R> _STM-LINE-U +! ;
: _STM-LINE-NUM+  ( n -- )  NUM>STR _STM-LINE+ ;
: _STM-LINE$  ( -- addr len )  _STM-LINE _STM-LINE-U @ ;

\ --- Sources' cards ---

CREATE _STM-STAMP 24 ALLOT

\ A clock reading as "2026-12-03 22:15" (UTC), or 0 0 for none.
: _STM-STAMP$  ( epoch-ms -- addr len )
    DUP 0> 0= IF DROP 0 0 EXIT THEN
    1000 / _STM-STAMP 24 DT-RFC3339-UTC-S IF DROP 0 0 EXIT THEN
    DROP BL _STM-STAMP 10 + C! _STM-STAMP 16 ;

\ A source's kind and settings: a feed, its revision, and whether it
\ refreshes when Streams opens.
: _STM-SOURCE-KIND-LINE$  ( source -- addr len )
    0 _STM-LINE-U !
    S" feed  revision " _STM-LINE+
    DUP FSRC-REVISION _STM-LINE-NUM+
    FSRC-REFRESH-ON-OPEN? IF S"   refreshes when Streams opens" _STM-LINE+ THEN
    _STM-LINE$ ;

VARIABLE _STM-SC-NEW
VARIABLE _STM-SC-CHANGED

\ How many of the items a source's last content refresh listed are new,
\ and how many changed.
: _STM-SOURCE-MARKS  ( source -- new changed )
    0 _STM-SC-NEW ! 0 _STM-SC-CHANGED !
    FSRC.FEED @ ?DUP IF
        DUP FEEDC-ITEM-COUNT@ 0 ?DO
            I OVER FEEDC-ITEM FEEDC-ITEM.MARK @
            DUP FEEDC-MARK-NEW = IF 1 _STM-SC-NEW +! THEN
            FEEDC-MARK-CHANGED = IF 1 _STM-SC-CHANGED +! THEN
        LOOP
        DROP
    THEN
    _STM-SC-NEW @ _STM-SC-CHANGED @ ;

\ Why a fetch failed, from the HTTP resource's outcome.
: _STM-FETCH-FAILURE$  ( outcome -- addr len )
    CASE
        HRES-O-HTTP OF S" failed: the server refused the feed" ENDOF
        HRES-O-REDIRECT-LIMIT OF S" failed: too many redirects" ENDOF
        HRES-O-REDIRECT-LOOP OF S" failed: a redirect loop" ENDOF
        HRES-O-REDIRECT-INVALID OF S" failed: a bad redirect" ENDOF
        HRES-O-MEDIA OF S" failed: not a feed" ENDOF
        HRES-O-BODY-OVERFLOW OF S" failed: the feed is too large" ENDOF
        HRES-O-TRANSPORT OF S" failed: no connection" ENDOF
        HRES-O-CANCELLED OF S" cancelled" ENDOF
        HRES-O-TIMED-OUT OF S" failed: timed out" ENDOF
        S" failed: fetch error" ROT
    ENDCASE ;

VARIABLE _STM-SL-SOURCE

\ How a source's last refresh went: this session's, or else the one its
\ subscription holds.
: _STM-SOURCE-LAST-LINE$  ( index -- addr len )
    0 _STM-LINE-U !
    DUP _STM-FEEDS FEEDSRC-ACTIVE@ = IF DROP S" refreshing" EXIT THEN
    _STM-FEEDS FEEDSRC-SOURCE DUP 0= IF DROP 0 0 EXIT THEN
    _STM-SL-SOURCE !
    _STM-SL-SOURCE @ FSRC-PENDING? IF S" refresh queued" EXIT THEN
    _STM-SL-SOURCE @ FSRC.LAST-OUTCOME @
    DUP FEEDC-O-NONE = IF
        DROP _STM-SL-SOURCE @ FSRC.HEAD-PRESENT @ 0= IF
            S" never refreshed" EXIT
        THEN
        S" last refreshed " _STM-LINE+
        _STM-SL-SOURCE @ FSRC.COMMITTED-MS @ _STM-STAMP$ _STM-LINE+
        S"   " _STM-LINE+ _STM-SL-SOURCE @ FSRC.ITEM-COUNT @ _STM-LINE-NUM+
        S"  items" _STM-LINE+ _STM-LINE$ EXIT
    THEN
    DUP FEEDC-O-CONTENT = IF
        DROP S" refreshed  " _STM-LINE+
        _STM-SL-SOURCE @ FSRC.ITEM-COUNT @ _STM-LINE-NUM+ S"  items  " _STM-LINE+
        _STM-SL-SOURCE @ _STM-SOURCE-MARKS SWAP
        _STM-LINE-NUM+ S"  new  " _STM-LINE+
        _STM-LINE-NUM+ S"  changed" _STM-LINE+ _STM-LINE$ EXIT
    THEN
    DUP FEEDC-O-NOT-MODIFIED = IF DROP S" refreshed  unchanged" EXIT THEN
    DUP FEEDC-O-CAPACITY = IF
        DROP S" store full: needs " _STM-LINE+
        _STM-SL-SOURCE @ FSRC.LAST-DETAIL @ _STM-LINE-NUM+
        S"  bytes" _STM-LINE+ _STM-LINE$ EXIT
    THEN
    DUP FEEDC-O-MEMORY = IF DROP S" the feed is too large for memory" EXIT THEN
    DUP FEEDC-O-MEDIA = IF DROP S" failed: not a feed" EXIT THEN
    DUP FEEDC-O-DECODE = IF DROP S" failed: unreadable feed" EXIT THEN
    DUP FEEDC-O-STORE = IF DROP S" failed: the store refused it" EXIT THEN
    DUP FEEDC-O-HTTP = IF
        DROP _STM-SL-SOURCE @ FSRC.LAST-DETAIL @ _STM-FETCH-FAILURE$ EXIT
    THEN
    FEEDSRC-O-START = IF S" failed: could not start" EXIT THEN
    S" failed" ;

: _STM-SOURCE-LATEST-LINE$  ( source -- addr len )
    FSRC-TITLE$ DUP 0= IF 2DROP S" no items yet" EXIT THEN
    0 _STM-LINE-U ! S" latest " _STM-LINE+ _STM-LINE+ _STM-LINE$ ;

\ The source list's callbacks may run while another instance is active.
\ A row is the owner's Nth source, and its check box is its enabled flag;
\ checking it selects the source and asks the owner to switch it.
: _STM-SOURCE-FIELD  ( row column list -- addr len )
    LST-CONTEXT@ _STM-ACTIVATE
    OVER _STM-FEEDS FEEDSRC-SOURCE DUP 0= IF DROP 2DROP 0 0 EXIT THEN
    SWAP CASE
        0 OF NIP FSRC-LABEL$ ENDOF
        1 OF NIP _STM-SOURCE-KIND-LINE$ ENDOF
        2 OF NIP FSRC-URL$ ENDOF
        3 OF DROP _STM-SOURCE-LAST-LINE$ ENDOF
        >R NIP _STM-SOURCE-LATEST-LINE$ R>
    ENDCASE ;

: _STM-SOURCE-ROW-FLAGS  ( row list -- flags )
    LST-CONTEXT@ _STM-ACTIVATE
    _STM-FEEDS FEEDSRC-SOURCE DUP 0= IF EXIT THEN
    FSRC-ENABLED? IF
        LST-ROW-CHECKABLE LST-ROW-CHECKED OR
    ELSE
        LST-ROW-CHECKABLE
    THEN ;

: _STM-SOURCE-ROW-PICKED  ( row list -- )
    LST-CONTEXT@ _STM-ACTIVATE
    DUP _STM-SOURCE-SELECTED @ = IF DROP EXIT THEN
    _STM-SOURCE-SELECTED ! _STM-INVALIDATE ;

DEFER _STM-SOURCE-TOGGLE-D  ( -- )

: _STM-SOURCE-ROW-CHECKED  ( row list -- )
    LST-CONTEXT@ _STM-ACTIVATE
    _STM-SOURCE-SELECTED ! _STM-SOURCE-TOGGLE-D ;

\ _STM-SOURCE-CARDS-NEW ( rgn -- list )   The source cards in RGN.
: _STM-SOURCE-CARDS-NEW  ( rgn -- list )
    ['] _STM-CARD-KEY ['] _STM-SOURCE-FIELD LST-NEW
    _STM-CURRENT-INSTANCE @ OVER LST-CONTEXT!
    _STM-SOURCE-COLUMNS _STM-SOURCE-FIELDS 2 PICK LST-COLUMNS!
    LST-CARDS LST-UNTRUSTED OR OVER LST-MODE!
    ['] _STM-SOURCE-ROW-FLAGS OVER LST-ROW-FLAGS!
    ['] _STM-SOURCE-ROW-PICKED OVER LST-ON-SELECT
    ['] _STM-SOURCE-ROW-CHECKED OVER LST-ON-CHECK ;

: _STM-DRAW-SOURCES  ( -- )
    _STM-FEEDS-OPEN? 0= IF
        81 234 CELL-A-BOLD DRW-STYLE!
        S" Sources are unavailable." 3 2 DRW-TEXT
        244 234 0 DRW-STYLE!
        _STM-FEEDS-STATUS$ 5 4 DRW-TEXT EXIT
    THEN
    _STM-SOURCE-COUNT 0= IF
        244 234 0 DRW-STYLE!
        S" No sources configured. F adds a feed." 4 2 DRW-TEXT EXIT
    THEN
    _STM-SOURCES-LIST @ _STM-DRAW-CARDS ;

\ --- Events' cards ---
\ The Timeline is a card list of the events, newest first.  An event's
\ card is its mark and its source's label and time, its title, and its
\ link, marked as a link.

\ An item's mark as its card shows it: New, Changed, or nothing.
: _STM-MARK$  ( mark -- addr len )
    DUP FEEDC-MARK-NEW = IF DROP S" New" EXIT THEN
    FEEDC-MARK-CHANGED = IF S" Changed" ELSE 0 0 THEN ;

: _STM-EVENT-HEAD$  ( source item -- addr len )
    0 _STM-LINE-U !
    DUP FEEDC-ITEM.MARK @ _STM-MARK$
    DUP IF _STM-LINE+ S"   " _STM-LINE+ ELSE 2DROP THEN
    SWAP FSRC-LABEL$ _STM-LINE+
    FEEDC-ITEM.TIME$ DUP IF S"   " _STM-LINE+ _STM-LINE+ ELSE 2DROP THEN
    _STM-LINE$ ;

\ The events list's callbacks may run while another instance is active.
: _STM-EVENT-FIELD  ( row column list -- addr len )
    LST-CONTEXT@ _STM-ACTIVATE
    SWAP _STM-EVENT DUP 0= IF 2DROP DROP 0 0 EXIT THEN
    ROT CASE
        0 OF _STM-EVENT-HEAD$ ENDOF
        1 OF NIP FEEDC-ITEM.TITLE$ DUP 0= IF 2DROP S" (untitled)" THEN ENDOF
        >R NIP FEEDC-ITEM.LINK$ R>
    ENDCASE ;

: _STM-EVENT-STYLE  ( text-a text-u map row column list -- styled? )
    DROP NIP 2 = IF SYN-SCAN-URLS -1 ELSE 2DROP DROP 0 THEN ;

: _STM-EVENT-PICKED  ( row list -- )
    LST-CONTEXT@ _STM-ACTIVATE
    DUP _STM-EVENT-SELECTED @ = IF DROP EXIT THEN
    _STM-EVENT-SELECTED ! _STM-INVALIDATE ;

\ _STM-EVENT-CARDS-NEW ( rgn -- list )   The event cards in RGN.
: _STM-EVENT-CARDS-NEW  ( rgn -- list )
    ['] _STM-CARD-KEY ['] _STM-EVENT-FIELD LST-NEW
    _STM-CURRENT-INSTANCE @ OVER LST-CONTEXT!
    _STM-EVENT-COLUMNS _STM-EVENT-FIELDS 2 PICK LST-COLUMNS!
    LST-CARDS LST-UNTRUSTED OR OVER LST-MODE!
    ['] _STM-EVENT-STYLE OVER LST-STYLE!
    ['] _STM-EVENT-PICKED OVER LST-ON-SELECT ;

: _STM-DRAW-EVENTS  ( -- )
    _STM-EVENT-COUNT 0= IF
        244 234 0 DRW-STYLE!
        _STM-FEEDS-OPEN? 0= IF
            _STM-FEEDS-STATUS$
        ELSE _STM-SOURCE-COUNT 0= IF
            S" No sources yet. Press S, then F to add a feed."
        ELSE
            S" No items yet. Press R to refresh your sources."
        THEN THEN
        4 2 DRW-TEXT EXIT
    THEN
    _STM-EVENTS-LIST @ _STM-DRAW-CARDS ;

_STM-BURROW-BUILD? [IF]

3 CONSTANT _STM-BURROW-FIRST-ROW

: _STM-BURROW-PROVIDER-STATUS$  ( status -- addr len )
    CASE
        SRBPROV-S-NONE OF S" none" ENDOF
        SRBPROV-S-INVALID OF S" invalid" ENDOF
        SRBPROV-S-STATE OF S" state" ENDOF
        SRBPROV-S-BUSY OF S" busy" ENDOF
        SRBPROV-S-CAPACITY OF S" capacity" ENDOF
        SRBPROV-S-CONFLICT OF S" conflict" ENDOF
        SRBPROV-S-NOT-FOUND OF S" not-found" ENDOF
        SRBPROV-S-PENDING OF S" pending" ENDOF
        SRBPROV-S-DENIED OF S" denied" ENDOF
        SRBPROV-S-UNAVAILABLE OF S" unavailable" ENDOF
        SRBPROV-S-IO OF S" io" ENDOF
        SRBPROV-S-CORRUPT OF S" corrupt" ENDOF
        SRBPROV-S-FAULT OF S" fault" ENDOF
        S" invalid" ROT
    ENDCASE ;

: _STM-BURROW-PROVIDER-DETAIL$  ( detail -- addr len )
    CASE
        SRBPROV-D-NONE OF S" none" ENDOF
        SRBPROV-D-DECLARATION OF S" declaration" ENDOF
        SRBPROV-D-LIBRARY-BINDING OF S" library-binding" ENDOF
        SRBPROV-D-LIBRARY-DISPATCH OF S" library-dispatch" ENDOF
        SRBPROV-D-PROVIDER-ACQUIRE OF S" provider-acquire" ENDOF
        SRBPROV-D-ROUTER OF S" router" ENDOF
        SRBPROV-D-SERVER OF S" server" ENDOF
        SRBPROV-D-SUBSCRIPTION OF S" subscription" ENDOF
        SRBPROV-D-TRANSPORT OF S" transport" ENDOF
        SRBPROV-D-FACET-MOUNT OF S" facet-mount" ENDOF
        SRBPROV-D-BURROW-OPEN OF S" burrow-open" ENDOF
        SRBPROV-D-BURROW-PUMP OF S" burrow-pump" ENDOF
        SRBPROV-D-BURROW-FINALIZE OF S" burrow-finalize" ENDOF
        SRBPROV-D-PROVIDER-RELEASE OF S" provider-release" ENDOF
        SRBPROV-D-INVARIANT OF S" invariant" ENDOF
        S" invalid" ROT
    ENDCASE ;

: _STM-LINE-HEX+  ( digest -- )
    _STM-BURROW-HEX SHA3-256->HEX DROP
    _STM-BURROW-HEX SHA3-256-HEX-LEN _STM-LINE+ ;

\ A row is the manager's Nth Burrow.
: _STM-BURROW-FIELD  ( row column list -- addr len )
    LST-CONTEXT@ _STM-ACTIVATE
    SWAP _STM-BURROW-MANAGER SRBMGR-MANAGER-NTH
    DUP 0= IF 2DROP 0 0 EXIT THEN
    0 _STM-LINE-U !
    SWAP CASE
        0 OF S" burrow " _STM-LINE+ SRBMGR-DECL.BURROW _STM-LINE-HEX+ ENDOF
        1 OF
            S" state " _STM-LINE+
            DUP SRBMGR-DECL.STATE @ _STM-BURROW-STATE$ _STM-LINE+
            S"   revision " _STM-LINE+
            SRBMGR-DECL.DOMAIN-REVISION @ _STM-LINE-NUM+
            S"   epoch " _STM-LINE+
            _STM-BURROW-MANAGER SRBMGR.ACTIVATION-EPOCH @ _STM-LINE-NUM+
        ENDOF
        2 OF
            S" collection " _STM-LINE+
            SRBMGR-DECL.SPEC SRBPROV-SPEC.COLLECTION _STM-LINE-HEX+
        ENDOF
        3 OF
            S" scope revision " _STM-LINE+
            DUP SRBMGR-DECL.SPEC SRBPROV-SPEC.COLLECTION-REVISION @
                _STM-LINE-NUM+
            S"   digest " _STM-LINE+
            SRBMGR-DECL.SPEC SRBPROV-SPEC.REQUEST-DIGEST _STM-LINE-HEX+
        ENDOF
        4 OF
            DROP
            S" profile library-read-v1 / memory-duplex / deterministic-fixture"
                _STM-LINE+
        ENDOF
        5 OF
            S" peers " _STM-LINE+
            DUP SRBMGR-DECL.PEER-COUNT @ _STM-LINE-NUM+
            S"  / " _STM-LINE+
            DUP SRBMGR-DECL.SPEC SRBPROV-SPEC.PEER-CAPACITY @ _STM-LINE-NUM+
            S"   services " _STM-LINE+
            SRBMGR-DECL.SERVICE-COUNT @ _STM-LINE-NUM+
        ENDOF
        >R
            DUP SRBMGR-DECL.CLEANUP-PENDING @ IF
                S" cleanup pending"
            ELSE
                S" cleanup clear"
            THEN _STM-LINE+
            S"   last " _STM-LINE+
            DUP SRBMGR-DECL.LAST-STATUS @ _STM-BURROW-PROVIDER-STATUS$
                _STM-LINE+
            S"  / " _STM-LINE+
            SRBMGR-DECL.LAST-DETAIL @ _STM-BURROW-PROVIDER-DETAIL$ _STM-LINE+
        R>
    ENDCASE
    _STM-LINE$ ;

: _STM-BURROW-ROW-PICKED  ( row list -- )
    LST-CONTEXT@ _STM-ACTIVATE
    DUP _STM-BURROW-SELECTED @ = IF DROP EXIT THEN
    _STM-BURROW-SELECTED ! _STM-INVALIDATE ;

: _STM-BURROW-CARDS-NEW  ( -- )
    _STM-BURROW-COLUMNS _STM-BURROW-FIELDS _STM-TEXT-COLUMNS
    _STM-PANEL-RGN @ 0 0 1 1 RGN-SUB DUP _STM-BURROWS-RGN !
    ['] _STM-CARD-KEY ['] _STM-BURROW-FIELD LST-NEW
    _STM-CURRENT-INSTANCE @ OVER LST-CONTEXT!
    _STM-BURROW-COLUMNS _STM-BURROW-FIELDS 2 PICK LST-COLUMNS!
    LST-CARDS LST-UNTRUSTED OR OVER LST-MODE!
    ['] _STM-BURROW-ROW-PICKED OVER LST-ON-SELECT
    _STM-BURROWS-LIST ! ;

: _STM-BURROW-CARDS-FREE  ( -- )
    _STM-BURROWS-LIST @ ?DUP IF LST-FREE THEN
    _STM-BURROWS-RGN @ ?DUP IF RGN-FREE THEN
    0 _STM-BURROWS-LIST ! 0 _STM-BURROWS-RGN ! ;

: _STM-BURROW-CARDS  ( -- list|0 )  _STM-BURROWS-LIST @ ;

: _STM-BURROW-CARDS-SYNC  ( -- )
    _STM-BURROWS-LIST @ ?DUP 0= IF EXIT THEN
    _STM-BURROW-FIRST-ROW OVER _STM-CARDS-PLACE >R
    _STM-BURROW-COUNT OVER _STM-CARDS-ROWS R> OR >R
    _STM-BURROW-CLAMP
    _STM-BURROW-COUNT IF _STM-BURROW-SELECTED @ ELSE -1 THEN
    SWAP R> _STM-CARDS-FOLLOW ;

: _STM-DRAW-BURROWS  ( -- )
    _STM-BURROW-READY? 0= IF
        81 234 CELL-A-BOLD DRW-STYLE!
        S" Burrow lifecycle is unavailable for this activation."
            3 2 DRW-TEXT EXIT
    THEN
    _STM-BURROW-COUNT 0= IF
        244 234 0 DRW-STYLE!
        S" No Burrows configured. Reviewed creation is available through Desk."
            4 2 DRW-TEXT EXIT
    THEN
    _STM-BURROWS-LIST @ _STM-DRAW-CARDS ;

[ELSE]

: _STM-BURROW-CARDS-NEW  ( -- ) ;
: _STM-BURROW-CARDS-FREE  ( -- ) ;
: _STM-BURROW-CARDS  ( -- list|0 ) 0 ;
: _STM-BURROW-CARDS-SYNC  ( -- ) ;

: _STM-DRAW-BURROWS  ( -- )
    81 234 CELL-A-BOLD DRW-STYLE!
    S" Burrow extension is not installed in this image." 3 2 DRW-TEXT ;

[THEN]

\ --- The drafts' cards ---
\ The drafts view is a card list of the drafts written for Bluesky that
\ no post of has been delivered: a card's title, then whether a post of
\ it may have arrived.  Enter opens the draft in Pad.

: _STM-DRAFT-FIELD  ( row column list -- addr len )
    LST-CONTEXT@ _STM-ACTIVATE
    OVER _STM-DRAFT-N < 0= IF 2DROP 0 0 EXIT THEN
    SWAP _STM-DRAFT-NTH SWAP
    0= IF DUP _SDR-TITLE-A + @ SWAP _SDR-TITLE-U + @ EXIT THEN
    DUP _SDR-KIND + @ _STM-DEST-SITE = IF
        DROP S" Website - not published" EXIT
    THEN
    _SDR-UNCERTAIN + @ IF
        S" sent; whether it arrived is not known"
    ELSE
        S" not posted"
    THEN ;

: _STM-DRAFT-PICKED  ( row list -- )
    LST-CONTEXT@ _STM-ACTIVATE
    DUP _STM-DRAFT-SELECTED @ = IF DROP EXIT THEN
    _STM-DRAFT-SELECTED ! _STM-INVALIDATE ;

: _STM-DRAFT-OPENED  ( row list -- )
    LST-CONTEXT@ _STM-ACTIVATE _STM-DRAFT-OPEN ;

\ _STM-DRAFT-CARDS-NEW ( rgn -- list )   The drafts' cards in RGN.
: _STM-DRAFT-CARDS-NEW  ( rgn -- list )
    ['] _STM-CARD-KEY ['] _STM-DRAFT-FIELD LST-NEW
    _STM-CURRENT-INSTANCE @ OVER LST-CONTEXT!
    _STM-DRAFT-COLUMNS 2 2 PICK LST-COLUMNS!
    LST-CARDS LST-UNTRUSTED OR OVER LST-MODE!
    ['] _STM-DRAFT-PICKED OVER LST-ON-SELECT
    ['] _STM-DRAFT-OPENED OVER LST-ON-OPEN ;

: _STM-DRAW-DRAFTS  ( -- )
    _STM-DRAFTS-STATE @ CASE
        _STM-DL-UNBOUND OF
            244 234 0 DRW-STYLE!
            S" This Practice binds no drafts collection." 4 2 DRW-TEXT
        ENDOF
        _STM-DL-NO-DESTINATION OF
            244 234 0 DRW-STYLE!
            S" This Practice binds no destination." 4 2 DRW-TEXT
        ENDOF
        _STM-DL-FAILED OF
            81 234 CELL-A-BOLD DRW-STYLE!
            S" Library did not answer. R asks again." 4 2 DRW-TEXT
        ENDOF
        _STM-DL-READY OF
            _STM-DRAFT-N 0= IF
                244 234 0 DRW-STYLE!
                S" No drafts waiting to be posted. N starts a new post."
                    4 2 DRW-TEXT
            ELSE
                _STM-DRAFTS-LIST @ _STM-DRAW-CARDS
            THEN
        ENDOF
        >R 244 234 0 DRW-STYLE! S" Reading the drafts..." 4 2 DRW-TEXT R>
    ENDCASE ;

: _STM-DRAFTS-SYNC  ( -- )
    _STM-DRAFTS-LIST @ ?DUP 0= IF EXIT THEN
    _STM-DRAFT-FIRST-ROW OVER _STM-CARDS-PLACE >R
    _STM-DRAFT-N OVER _STM-CARDS-ROWS R> OR >R
    _STM-DRAFT-CLAMP
    _STM-DRAFT-N IF _STM-DRAFT-SELECTED @ ELSE -1 THEN
    SWAP R> _STM-CARDS-FOLLOW ;

\ _STM-CARDS-SYNC ( -- )
\   Bring the shown view's list up to the model: its place, its rows, and
\   the selected post, source or Burrow.  The other lists keep their views.
: _STM-CARDS-SYNC  ( -- )
    _STM-VIEW @ _STM-V-BLUESKY = IF
        _STM-BLUESKY-LIST @ ?DUP 0= IF EXIT THEN
        _STM-BLUESKY-FIRST-ROW OVER _STM-CARDS-PLACE >R
        _STM-ITEM-COUNT OVER _STM-CARDS-ROWS R> OR >R
        _STM-SELECTED @ SWAP R> _STM-CARDS-FOLLOW EXIT
    THEN
    _STM-VIEW @ _STM-V-THREAD = IF
        _STM-THREAD-LIST @ ?DUP 0= IF EXIT THEN
        _STM-THREAD-FIRST-ROW OVER _STM-CARDS-PLACE >R
        _STM-THREAD-COUNT OVER _STM-CARDS-ROWS R> OR >R
        _STM-SELECTED @ _STM-THREAD-POSITION 0= IF DROP -1 THEN
        SWAP R> _STM-CARDS-FOLLOW EXIT
    THEN
    _STM-VIEW @ _STM-V-TIMELINE = IF
        _STM-EVENTS-LIST @ ?DUP 0= IF EXIT THEN
        _STM-EVENT-FIRST-ROW OVER _STM-CARDS-PLACE >R
        _STM-EVENT-COUNT OVER _STM-CARDS-ROWS R> OR >R
        _STM-EVENT-CLAMP
        _STM-EVENT-COUNT IF _STM-EVENT-SELECTED @ ELSE -1 THEN
        SWAP R> _STM-CARDS-FOLLOW EXIT
    THEN
    _STM-VIEW @ _STM-V-DRAFTS = IF _STM-DRAFTS-SYNC EXIT THEN
    _STM-VIEW @ _STM-V-SOURCES = IF
        _STM-SOURCES-LIST @ ?DUP 0= IF EXIT THEN
        _STM-SOURCE-FIRST-ROW OVER _STM-CARDS-PLACE >R
        _STM-SOURCE-COUNT OVER _STM-CARDS-ROWS R> OR >R
        _STM-SOURCE-CLAMP
        _STM-SOURCE-COUNT IF _STM-SOURCE-SELECTED @ ELSE -1 THEN
        SWAP R> _STM-CARDS-FOLLOW EXIT
    THEN
    _STM-BURROW-CARDS-SYNC ;

\ _STM-CARDS-SHOWN ( -- list|0 )   The shown view's list, when it has cards.
: _STM-CARDS-SHOWN  ( -- list|0 )
    _STM-VIEW @ CASE
        _STM-V-BLUESKY OF _STM-BLUESKY-LIST @ ENDOF
        _STM-V-THREAD OF _STM-THREAD-LIST @ ENDOF
        _STM-V-TIMELINE OF _STM-EVENTS-LIST @ ENDOF
        _STM-V-SOURCES OF _STM-SOURCES-LIST @ ENDOF
        _STM-V-DRAFTS OF _STM-DRAFTS-LIST @ ENDOF
        _STM-V-BURROW OF _STM-BURROW-CARDS ENDOF
        >R 0 R>
    ENDCASE
    DUP IF DUP LST-COUNT 0= IF DROP 0 THEN THEN ;

: _STM-PANEL-DRAW  ( widget -- )
    DUP WDG-REGION RGN-W _STM-DW ! WDG-REGION RGN-H _STM-DH !
    _STM-CARDS-SYNC
    253 234 0 DRW-STYLE! 32 0 0 _STM-DH @ _STM-DW @ DRW-FILL-RECT
    255 24 CELL-A-BOLD DRW-STYLE! 32 0 0 1 _STM-DW @ DRW-FILL-RECT
    S" STREAMS" 0 2 DRW-TEXT
    244 234 0 DRW-STYLE!
    _STM-VIEW @ CASE
        _STM-V-BURROW OF
            S" arrows select | G start | X stop/retry | Esc timeline"
        ENDOF
        _STM-V-SOURCES OF
            S" F feed | R refresh | E toggle | O on open | N name | D remove | Esc timeline"
        ENDOF
        _STM-V-TIMELINE OF
            S" R refresh | arrows select | / search | S sources | B Bluesky | N new post | D drafts"
        ENDOF
        _STM-V-DRAFTS OF
            S" arrows select | Enter open in Pad | N new post | R read again | Esc timeline"
        ENDOF
        >R _STM-LIVE-AVAILABLE? IF
            S" A actor | I sign in | R refresh | arrows select | T thread | / search | N new post | Esc timeline"
        ELSE
            S" offline | I sign in | arrows select | T thread | / search | N new post | Esc timeline"
        THEN R>
    ENDCASE
    _STM-DW @ 4 - _STM-NONNEG MIN 1 2 DRW-TEXT
    _STM-VIEW @ CASE
        _STM-V-BURROW OF _STM-DRAW-BURROWS ENDOF
        _STM-V-SOURCES OF _STM-DRAW-SOURCES ENDOF
        _STM-V-DRAFTS OF _STM-DRAW-DRAFTS ENDOF
        _STM-V-TIMELINE OF _STM-DRAW-EVENTS ENDOF
        _STM-V-THREAD OF _STM-DRAW-THREAD ENDOF
        _STM-DRAW-BLUESKY
    ENDCASE
    DRW-STYLE-RESET ;

VARIABLE _STM-ACTOR-NEXT-A
VARIABLE _STM-ACTOR-NEXT-U
VARIABLE _STM-LIVE-CALL-STATUS

: _STM-LIVE-MARK  ( status error -- )
    _STM-LIVE-ERROR ! _STM-LIVE-STATUS !
    _STM-OWNER-TOUCH _STM-INVALIDATE ;

: _STM-ACTOR-STORE  ( addr len -- status )
    STR-TRIM _STM-ACTOR-NEXT-U ! _STM-ACTOR-NEXT-A !
    _STM-LIVE-AVAILABLE? 0= IF CBUS-S-NOT-FOUND EXIT THEN
    _STM-ACTOR-NEXT-U @ 0=
    _STM-ACTOR-NEXT-U @ STREAMS-PUBLIC-ACTOR-CAPACITY > OR IF
        CBUS-S-INVALID EXIT
    THEN
    _STM-ACTOR-NEXT-A @ _STM-ACTOR-NEXT-U @
        _STM-PUBLIC-PROVIDER @ SPUB-CONFIGURE
    DUP _STM-LIVE-CALL-STATUS ! SPUB-S-OK <> IF
        _STM-LIVE-CALL-STATUS @ SPUB-S-BUSY = IF
            CBUS-S-BUSY
        ELSE
            CBUS-S-INVALID
        THEN EXIT
    THEN
    _STM-ACTOR-NEXT-A @ _STM-ACTOR-BUF _STM-ACTOR-NEXT-U @ CMOVE
    _STM-ACTOR-BUF _STM-ACTOR-NEXT-U @ +
        STREAMS-PUBLIC-ACTOR-CAPACITY _STM-ACTOR-NEXT-U @ - 0 FILL
    _STM-ACTOR-NEXT-U @ _STM-ACTOR-U !
    CBUS-S-OK ;

: _STM-ACTOR!  ( addr len -- status )
    _STM-ACTOR-STORE DUP CBUS-S-OK = IF
        _STM-LIVE-READY 0 _STM-LIVE-MARK
    THEN ;

VARIABLE _STM-REFRESH-NEXT-GENERATION
VARIABLE _STM-REFRESH-A
VARIABLE _STM-REFRESH-U
VARIABLE _STM-REFRESH-SELECT-ACTOR
VARIABLE _STM-REFRESH-ROLLBACK-STATUS

: _STM-REFRESH-POISON  ( -- )
    _STM-PUBLIC-PROVIDER @ DUP SPUB-VALID? 0= IF DROP EXIT THEN
    DUP SPUB-CLEANUP-ERROR@ IF DROP EXIT THEN
    _STM-E-CLEANUP SWAP SPUB-POISON ;

: _STM-REFRESH-ROLLBACK  ( -- status )
    SPUB-S-OK _STM-REFRESH-ROLLBACK-STATUS !
    _STM-REFRESH-SELECT-ACTOR @ IF
        _STM-ACTOR-U @ IF
            _STM-ACTOR@ _STM-PUBLIC-PROVIDER @ SPUB-CONFIGURE
        ELSE
            _STM-PUBLIC-PROVIDER @ SPUB-DECONFIGURE
        THEN
        _STM-REFRESH-ROLLBACK-STATUS !
    THEN
    _STM-XIO-OP XIO-OP-INIT _STM-REFRESH-ROLLBACK-STATUS @ ;

: _STM-REFRESH-START-FOR  ( actor-a actor-u select-actor? -- status )
    _STM-REFRESH-SELECT-ACTOR ! _STM-REFRESH-U ! _STM-REFRESH-A !
    _STM-LIVE-AVAILABLE? 0= IF CBUS-S-NOT-FOUND EXIT THEN
    _STM-REFRESH-U @ 0=
    _STM-REFRESH-U @ 0> _STM-REFRESH-A @ 0= AND OR IF
        CBUS-S-INVALID EXIT
    THEN
    _STM-XIO-OP XIO-OP-VALID? 0= IF CBUS-S-FAILED EXIT THEN
    _STM-XIO-OP XIOO.STATE @ XIO-STATE-RESET <> IF
        CBUS-S-BUSY EXIT
    THEN
    _STM-XIO-SERVICE @ XIO-ACTIVE?
    _STM-XIO-SERVICE @ XIOS.RETAINED @ 0<> OR IF
        _STM-LIVE-BUSY XIO-S-BUSY _STM-LIVE-MARK CBUS-S-BUSY EXIT
    THEN
    _STM-REQUEST-GENERATION @ CV-CELL-MAX >= IF
        _STM-LIVE-FAILED XIO-S-STATE _STM-LIVE-MARK CBUS-S-FAILED EXIT
    THEN
    _STM-REQUEST-GENERATION @ 1+ _STM-REFRESH-NEXT-GENERATION !
    _STM-XIO-SERVICE @
    _STM-CURRENT-INSTANCE @ CINST.ID @
    _STM-CURRENT-INSTANCE @ CINST.GENERATION @
    _STM-REFRESH-NEXT-GENERATION @
    MS@ _STM-REFRESH-TIMEOUT-MS +
    _STM-PUBLIC-PROVIDER @
    ['] SPUB-XIO-START ['] SPUB-XIO-POLL
    ['] SPUB-XIO-CANCEL ['] SPUB-XIO-WIPE
    _STM-XIO-OP XIO-OP-CONFIGURE
    DUP _STM-LIVE-CALL-STATUS ! XIO-S-OK <> IF
        _STM-XIO-OP XIO-OP-INIT
        _STM-LIVE-FAILED _STM-LIVE-CALL-STATUS @ _STM-LIVE-MARK
        CBUS-S-FAILED EXIT
    THEN
    _STM-REFRESH-A @ _STM-REFRESH-U @
        _STM-PUBLIC-PROVIDER @ SPUB-CONFIGURE
    DUP _STM-LIVE-CALL-STATUS ! SPUB-S-OK <> IF
        _STM-REFRESH-ROLLBACK SPUB-S-OK <> IF
            _STM-REFRESH-POISON
            _STM-LIVE-FAILED _STM-E-CLEANUP _STM-LIVE-MARK
            CBUS-S-FAILED EXIT
        THEN
        _STM-REFRESH-SELECT-ACTOR @ 0= IF
            _STM-LIVE-FAILED _STM-LIVE-CALL-STATUS @ _STM-LIVE-MARK
        THEN
        _STM-LIVE-CALL-STATUS @ SPUB-S-BUSY = IF
            CBUS-S-BUSY
        ELSE
            CBUS-S-INVALID
        THEN EXIT
    THEN
    _STM-XIO-SERVICE @ _STM-XIO-OP XIO-SUBMIT
    DUP _STM-LIVE-CALL-STATUS ! XIO-S-OK <> IF
        _STM-REFRESH-ROLLBACK SPUB-S-OK <> IF
            _STM-REFRESH-POISON
            _STM-LIVE-FAILED _STM-E-CLEANUP _STM-LIVE-MARK
            CBUS-S-FAILED EXIT
        THEN
        _STM-LIVE-CALL-STATUS @ XIO-S-BUSY = IF
            _STM-LIVE-BUSY _STM-LIVE-CALL-STATUS @ _STM-LIVE-MARK
            CBUS-S-BUSY
        ELSE
            _STM-LIVE-FAILED _STM-LIVE-CALL-STATUS @ _STM-LIVE-MARK
            CBUS-S-FAILED
        THEN EXIT
    THEN
    \ The capability's proposed actor becomes selected only after Desk has
    \ accepted the operation; failed configure/submit paths preserve it.
    _STM-REFRESH-SELECT-ACTOR @ IF
        _STM-REFRESH-A @ _STM-ACTOR-BUF _STM-REFRESH-U @ CMOVE
        _STM-ACTOR-BUF _STM-REFRESH-U @ +
            STREAMS-PUBLIC-ACTOR-CAPACITY _STM-REFRESH-U @ - 0 FILL
        _STM-REFRESH-U @ _STM-ACTOR-U !
    THEN
    _STM-REFRESH-NEXT-GENERATION @ _STM-REQUEST-GENERATION !
    _STM-LIVE-ACTIVE 0 _STM-LIVE-MARK CBUS-S-OK ;

: _STM-REFRESH-START  ( -- status )
    _STM-ACTOR@ 0 _STM-REFRESH-START-FOR ;

VARIABLE _STM-SHOW-MODE
VARIABLE _STM-SHOW-LA
VARIABLE _STM-SHOW-LU
VARIABLE _STM-SHOW-IA
VARIABLE _STM-SHOW-IU

: _STM-SHOW-PROMPT  ( mode label-a label-u initial-a initial-u -- )
    _STM-SHOW-IU ! _STM-SHOW-IA ! _STM-SHOW-LU ! _STM-SHOW-LA !
    _STM-SHOW-MODE !
    _STM-PROMPT @ 0= IF
        S" Streams prompt is unavailable" 1800 ASHELL-TOAST-WARNING EXIT
    THEN
    _STM-SHOW-MODE @ _STM-PROMPT-MODE !
    _STM-SHOW-LA @ _STM-SHOW-LU @
    _STM-SHOW-IA @ _STM-SHOW-IU @ _STM-PROMPT @ PRM-SHOW ;

: _STM-SOURCE-ENSURE-MANAGEMENT-VIEW  ( -- )
    _STM-VIEW @ _STM-V-SOURCES <> IF _STM-OPEN-SOURCES THEN ;

\ Whether the sources take changes now; tells the user when they do not.
: _STM-SOURCE-CAN-CHANGE?  ( -- flag )
    _STM-FEEDS-OPEN? 0= IF FEEDSRC-S-STATE _STM-FEEDS-REFUSAL 0 EXIT THEN
    _STM-HOME-READ-ONLY? IF FEEDSRC-S-READ-ONLY _STM-FEEDS-REFUSAL 0 EXIT THEN
    -1 ;

: _STM-SOURCE-SELECTED-OR-SAY  ( -- source|0 )
    _STM-SOURCE-SELECTED@ DUP 0= IF
        S" No source is selected" 1800 ASHELL-TOAST-WARNING
    THEN ;

\ The host of URL, a new source's first label: the text after "https://"
\ up to its path, query or fragment, or else the whole URL.
: _STM-URL-HOST-END  ( addr len -- len' )
    DUP 0 ?DO
        OVER I + C@
        DUP [CHAR] / = OVER [CHAR] ? = OR SWAP [CHAR] # = OR IF
            2DROP I UNLOOP EXIT
        THEN
    LOOP
    NIP ;

: _STM-URL-HOST$  ( url-a url-u -- addr len )
    2DUP S" https://" STR-STARTSI? 0= IF EXIT THEN
    OVER 8 + OVER 8 - _STM-URL-HOST-END
    DUP 0= IF DROP EXIT THEN
    NIP SWAP 8 + SWAP ;

: _STM-BEGIN-SOURCE-ADD  ( -- )
    _STM-SOURCE-ENSURE-MANAGEMENT-VIEW
    _STM-SOURCE-CAN-CHANGE? 0= IF EXIT THEN
    _STM-PM-SOURCE-URL S" HTTPS feed URL:" 0 0 _STM-SHOW-PROMPT ;

VARIABLE _STM-SA-A
VARIABLE _STM-SA-U

\ Add a feed at URL, labelled with its host; a refresh is the user's.
: _STM-APPLY-SOURCE-ADD  ( addr len -- )
    STR-TRIM _STM-SA-U ! _STM-SA-A !
    _STM-SOURCE-CAN-CHANGE? 0= IF EXIT THEN
    _STM-SA-U @ 0= IF FEEDSRC-S-INVALID _STM-FEEDS-REFUSAL EXIT THEN
    _STM-SA-A @ _STM-SA-U @ _STM-URL-HOST$ _STM-SA-A @ _STM-SA-U @
        0 _STM-NOW-MS _STM-FEEDS FEEDSRC-ADD
    ?DUP IF NIP _STM-FEEDS-REFUSAL EXIT THEN
    _STM-SOURCE-SELECTED ! _STM-FEEDS-TOUCH
    S" Feed added; press R to refresh it" 2600 ASHELL-TOAST ;

: _STM-SOURCE-TOGGLE  ( -- )
    _STM-SOURCE-ENSURE-MANAGEMENT-VIEW
    _STM-SOURCE-CAN-CHANGE? 0= IF EXIT THEN
    _STM-SOURCE-SELECTED-OR-SAY ?DUP 0= IF EXIT THEN
    FSRC-ENABLED? 0= _STM-NOW-MS _STM-SOURCE-SELECTED @ _STM-FEEDS FEEDSRC-ENABLE!
    ?DUP IF _STM-FEEDS-REFUSAL _STM-INVALIDATE EXIT THEN
    _STM-SOURCE-SELECTED@ FSRC-ENABLED? IF
        S" Source enabled"
    ELSE
        S" Source disabled"
    THEN
    2000 ASHELL-TOAST _STM-FEEDS-TOUCH _STM-INVALIDATE ;
' _STM-SOURCE-TOGGLE IS _STM-SOURCE-TOGGLE-D

VARIABLE _STM-SE-LA
VARIABLE _STM-SE-LU
VARIABLE _STM-SE-ROO

\ Give the selected source LABEL and its refresh-on-open setting, at its
\ next revision, keeping its URL.
: _STM-SOURCE-EDIT  ( label-a label-u refresh-on-open? -- status )
    _STM-SE-ROO ! _STM-SE-LU ! _STM-SE-LA !
    _STM-SOURCE-SELECTED@ DUP 0= IF DROP FEEDSRC-S-NOT-FOUND EXIT THEN
    >R _STM-SE-LA @ _STM-SE-LU @ R> FSRC-URL$ _STM-SE-ROO @
    _STM-NOW-MS _STM-SOURCE-SELECTED @ _STM-FEEDS FEEDSRC-EDIT ;

: _STM-SOURCE-ON-OPEN-TOGGLE  ( -- )
    _STM-SOURCE-ENSURE-MANAGEMENT-VIEW
    _STM-SOURCE-CAN-CHANGE? 0= IF EXIT THEN
    _STM-SOURCE-SELECTED-OR-SAY ?DUP 0= IF EXIT THEN
    DUP FSRC-LABEL$ ROT FSRC-REFRESH-ON-OPEN? 0= _STM-SOURCE-EDIT
    ?DUP IF _STM-FEEDS-REFUSAL _STM-INVALIDATE EXIT THEN
    _STM-SOURCE-SELECTED@ FSRC-REFRESH-ON-OPEN? IF
        S" The source refreshes when Streams opens"
    ELSE
        S" The source refreshes when asked"
    THEN
    2400 ASHELL-TOAST _STM-FEEDS-TOUCH _STM-INVALIDATE ;

: _STM-BEGIN-SOURCE-RENAME  ( -- )
    _STM-SOURCE-ENSURE-MANAGEMENT-VIEW
    _STM-SOURCE-CAN-CHANGE? 0= IF EXIT THEN
    _STM-SOURCE-SELECTED-OR-SAY ?DUP 0= IF EXIT THEN
    >R _STM-PM-SOURCE-LABEL S" Source label:" R> FSRC-LABEL$
    _STM-SHOW-PROMPT ;

: _STM-APPLY-SOURCE-RENAME  ( addr len -- )
    STR-TRIM DUP 0= IF
        2DROP S" A source needs a label" 2200 ASHELL-TOAST-WARNING EXIT
    THEN
    _STM-SOURCE-CAN-CHANGE? 0= IF 2DROP EXIT THEN
    _STM-SOURCE-SELECTED-OR-SAY ?DUP 0= IF 2DROP EXIT THEN
    FSRC-REFRESH-ON-OPEN? _STM-SOURCE-EDIT
    ?DUP IF _STM-FEEDS-REFUSAL EXIT THEN
    _STM-FEEDS-TOUCH S" Source renamed" 1800 ASHELL-TOAST ;

\ Removing a source asks first.  The question is about the source
\ selected when it opened, at its revision then: a later selection does
\ not change which source goes, and one changed meanwhile stays.
: _STM-APPLY-SOURCE-REMOVE  ( -- )
    _STM-SOURCE-PENDING-ARMED @ 0= IF
        S" Source removal was not armed" 2000 ASHELL-TOAST-WARNING EXIT
    THEN
    _STM-SOURCE-PENDING-RID _STM-FEEDS FEEDSRC-FIND
    DUP 0< IF
        DROP _STM-SOURCE-PENDING-WIPE FEEDSRC-S-NOT-FOUND _STM-FEEDS-REFUSAL EXIT
    THEN
    DUP _STM-FEEDS FEEDSRC-SOURCE FSRC-REVISION
        _STM-SOURCE-PENDING-REVISION @ <> IF
        DROP _STM-SOURCE-PENDING-WIPE
        S" Selected source changed; it was kept" 2800 ASHELL-TOAST-WARNING EXIT
    THEN
    _STM-FEEDS FEEDSRC-REMOVE _STM-SOURCE-PENDING-WIPE
    ?DUP IF _STM-FEEDS-REFUSAL EXIT THEN
    _STM-SOURCE-CLAMP _STM-EVENT-CLAMP _STM-FEEDS-TOUCH
    S" Source removed" 2000 ASHELL-TOAST ;

: _STM-SOURCE-REMOVE-CONFIRMED  ( confirmed? context -- )
    DROP IF _STM-APPLY-SOURCE-REMOVE ELSE _STM-SOURCE-PENDING-WIPE THEN
    _STM-INVALIDATE ;

: _STM-BEGIN-SOURCE-REMOVE  ( -- )
    _STM-SOURCE-ENSURE-MANAGEMENT-VIEW
    _STM-SOURCE-PENDING-WIPE
    _STM-SOURCE-CAN-CHANGE? 0= IF EXIT THEN
    _STM-SOURCE-SELECTED-OR-SAY ?DUP 0= IF EXIT THEN
    DUP FSRC-ID _STM-SOURCE-PENDING-RID RID-COPY
    FSRC-REVISION _STM-SOURCE-PENDING-REVISION !
    -1 _STM-SOURCE-PENDING-ARMED !
    S" Remove the selected source and what it holds?" S" Remove"
        ['] _STM-SOURCE-REMOVE-CONFIRMED 0 DLG-CONFIRM 0= IF
        _STM-SOURCE-PENDING-WIPE
        S" The source was kept" 1800 ASHELL-TOAST
    THEN ;

: _STM-SOURCE-REFRESH-ACTION  ( -- )
    _STM-SOURCE-ENSURE-MANAGEMENT-VIEW
    _STM-SOURCE-SELECTED-OR-SAY 0= IF EXIT THEN
    _STM-SOURCE-SELECTED @ _STM-FEEDS FEEDSRC-REFRESH
    ?DUP IF _STM-FEEDS-REFUSAL _STM-INVALIDATE EXIT THEN
    _STM-FEED-CARDS-REFRESH
    S" Refresh queued" 1800 ASHELL-TOAST _STM-INVALIDATE ;

VARIABLE _STM-RA-COUNT
VARIABLE _STM-RA-STATUS

\ Queue a refresh of every enabled source.
: _STM-REFRESH-ALL-ACTION  ( -- )
    0 _STM-RA-COUNT ! FEEDSRC-S-DISABLED _STM-RA-STATUS !
    _STM-SOURCE-COUNT 0 ?DO
        I _STM-FEEDS FEEDSRC-SOURCE FSRC-ENABLED? IF
            I _STM-FEEDS FEEDSRC-REFRESH DUP _STM-RA-STATUS !
            0= IF 1 _STM-RA-COUNT +! THEN
        THEN
    LOOP
    _STM-RA-COUNT @ IF
        _STM-FEED-CARDS-REFRESH
        S" Refreshing your sources" 1800 ASHELL-TOAST _STM-INVALIDATE EXIT
    THEN
    _STM-SOURCE-COUNT 0= IF
        S" No sources yet. Press S, then F to add a feed."
        2400 ASHELL-TOAST-WARNING EXIT
    THEN
    _STM-RA-STATUS @ FEEDSRC-S-DISABLED = IF
        S" No source is enabled" 2400 ASHELL-TOAST-WARNING EXIT
    THEN
    _STM-RA-STATUS @ _STM-FEEDS-REFUSAL ;

VARIABLE _STM-SUB-A
VARIABLE _STM-SUB-U
VARIABLE _STM-SUB-MODE
VARIABLE _STM-SEARCH-FIRST
VARIABLE _STM-ACTOR-SET-STATUS

: _STM-SEARCH-CLEAR  ( -- )
    0 _STM-SEARCH-U ! 0 _STM-SEARCH-MATCH-N !
    _STM-SEARCH-BUF _STM-QUERY-CAP 0 FILL ;

\ Whether event K's title, link or body holds QUERY, ignoring case.
: _STM-EVENT-MATCH?  ( k query-a query-u -- flag )
    _STM-MU ! _STM-MA !
    _STM-EVENT NIP DUP 0= IF EXIT THEN
    DUP FEEDC-ITEM.TITLE$ _STM-MA @ _STM-MU @ STR-STRI-CONTAINS IF
        DROP -1 EXIT
    THEN
    DUP FEEDC-ITEM.LINK$ _STM-MA @ _STM-MU @ STR-STRI-CONTAINS IF
        DROP -1 EXIT
    THEN
    FEEDC-ITEM.BODY$ _STM-MA @ _STM-MU @ STR-STRI-CONTAINS ;

\ Select the first event the search buffer's query finds.
: _STM-SEARCH-EVENTS  ( -- )
    0 _STM-SEARCH-MATCH-N ! -1 _STM-SEARCH-FIRST !
    _STM-EVENT-COUNT 0 ?DO
        I _STM-SEARCH-BUF _STM-SEARCH-U @ _STM-EVENT-MATCH? IF
            _STM-SEARCH-FIRST @ 0< IF I _STM-SEARCH-FIRST ! THEN
            1 _STM-SEARCH-MATCH-N +!
        THEN
    LOOP
    _STM-SEARCH-MATCH-N @ 0= IF
        _STM-EVENT-COUNT 0= IF
            S" No items are available to search"
        ELSE
            S" No items match; selection unchanged"
        THEN
        2200 ASHELL-TOAST EXIT
    THEN
    _STM-SEARCH-FIRST @ _STM-EVENT-SELECTED !
    _STM-SEARCH-MATCH-N @ 1 = IF
        S" Found 1 item; selected it"
    ELSE
        S" Found items; selected the first"
    THEN
    1900 ASHELL-TOAST ;

: _STM-APPLY-SEARCH  ( addr len -- )
    STR-TRIM _STM-SUB-U ! _STM-SUB-A !
    _STM-SUB-U @ 0= IF
        _STM-SEARCH-CLEAR
        S" Search query is empty; selection unchanged" 2200 ASHELL-TOAST-WARNING
        EXIT
    THEN
    _STM-SUB-U @ _STM-QUERY-CAP > IF
        S" Search is limited to 96 UTF-8 bytes" 2200 ASHELL-TOAST-WARNING EXIT
    THEN
    _STM-SUB-A @ _STM-SUB-U @ UTF8-VALID? 0= IF
        S" Search query is not valid UTF-8" 2200 ASHELL-TOAST-WARNING EXIT
    THEN
    _STM-SUB-U @ _STM-SEARCH-U !
    _STM-SUB-A @ _STM-SEARCH-BUF _STM-SUB-U @ MOVE
    _STM-SEARCH-BUF _STM-SEARCH-U @ +
        _STM-QUERY-CAP _STM-SEARCH-U @ - 0 FILL
    _STM-VIEW @ _STM-V-TIMELINE = IF _STM-SEARCH-EVENTS EXIT THEN
    0 _STM-SEARCH-MATCH-N ! -1 _STM-SEARCH-FIRST !
    _STM-ITEM-COUNT 0 ?DO
        I _STM-SEARCH-BUF _STM-SEARCH-U @ _STM-MATCH? IF
            _STM-SEARCH-FIRST @ 0< IF I _STM-SEARCH-FIRST ! THEN
            1 _STM-SEARCH-MATCH-N +!
        THEN
    LOOP
    _STM-SEARCH-MATCH-N @ 0= IF
        _STM-ITEM-COUNT 0= IF
            S" No retained feed items are available to search"
        ELSE
            S" No retained items match; selection unchanged"
        THEN
        2200 ASHELL-TOAST EXIT
    THEN
    _STM-SEARCH-FIRST @ _STM-SELECTED-OWNER!
    _STM-V-BLUESKY _STM-VIEW ! _STM-THREAD-CLEAR
    _STM-SEARCH-MATCH-N @ 1 = IF
        S" Found 1 retained item; selected it"
    ELSE
        S" Found retained items; selected the first"
    THEN
    1900 ASHELL-TOAST ;

\ The prompt painted over the status bar's row and has just gone inactive.
\ The status bar repaints that whole row, or its cells would keep the
\ prompt's paint, in CELL and as foreground over the document.
: _STM-PROMPT-SUBMIT  ( prompt -- )
    _STM-E-SBAR @ ?DUP IF UIDL-MARK! THEN
    DUP PRM-GET-TEXT _STM-SUB-U ! _STM-SUB-A !
    _STM-PROMPT-MODE @ _STM-SUB-MODE !
    _STM-PM-NONE _STM-PROMPT-MODE !
    _STM-SUB-MODE @ CASE
        _STM-PM-SEARCH OF
            _STM-SUB-A @ _STM-SUB-U @ _STM-APPLY-SEARCH
        ENDOF
        _STM-PM-ACTOR OF
            _STM-SUB-A @ _STM-SUB-U @ _STM-ACTOR!
            DUP _STM-ACTOR-SET-STATUS ! CBUS-S-OK = IF
                S" Public actor selected; press R to refresh" 2400 ASHELL-TOAST
            ELSE
                _STM-ACTOR-SET-STATUS @ CBUS-S-BUSY = IF
                    S" Finish the active refresh before changing actor"
                ELSE
                    S" Enter a valid Bluesky handle or DID"
                THEN
                2400 ASHELL-TOAST-WARNING
            THEN
        ENDOF
        _STM-PM-SOURCE-URL OF
            _STM-SUB-A @ _STM-SUB-U @ _STM-APPLY-SOURCE-ADD
        ENDOF
        _STM-PM-SOURCE-LABEL OF
            _STM-SUB-A @ _STM-SUB-U @ _STM-APPLY-SOURCE-RENAME
        ENDOF
    ENDCASE
    _STM-SOURCE-PENDING-WIPE
    PRM-WIPE
    _STM-E-BODY @ ?DUP IF UTUI-FOCUS! THEN
    _STM-INVALIDATE ;

: _STM-PROMPT-CANCEL  ( prompt -- )
    _STM-E-SBAR @ ?DUP IF UIDL-MARK! THEN
    PRM-WIPE _STM-PM-NONE _STM-PROMPT-MODE !
    _STM-SOURCE-PENDING-WIPE
    _STM-E-BODY @ ?DUP IF UTUI-FOCUS! THEN
    _STM-INVALIDATE ;

: _STM-BEGIN-SEARCH  ( -- )
    _STM-PM-SEARCH
    _STM-VIEW @ _STM-V-TIMELINE = IF
        S" Search items:"
    ELSE
        S" Search retained posts:"
    THEN
    _STM-SEARCH-BUF _STM-SEARCH-U @ _STM-SHOW-PROMPT ;

\ Sign in asks Desk to show the Bluesky account's sheet, through the
\ account service Desk lends Streams; Desk holds the account.
: _STM-SIGN-IN  ( -- )
    ATAS-ID$ _STM-CURRENT-INSTANCE @ CINST-SERVICE ?DUP IF
        ATAS-OPEN
    ELSE
        S" Signing in to Bluesky needs Desk" 2600 ASHELL-TOAST-WARNING
    THEN ;

: _STM-BEGIN-ACTOR  ( -- )
    _STM-LIVE-AVAILABLE? 0= IF
        S" Public feeds require the Desk external-I/O service"
        2600 ASHELL-TOAST-WARNING EXIT
    THEN
    _STM-XIO-OP XIOO.STATE @ XIO-STATE-RESET <> IF
        S" Finish the active refresh before changing actor"
        2400 ASHELL-TOAST-WARNING EXIT
    THEN
    _STM-PM-ACTOR S" Bluesky handle or DID:"
    _STM-ACTOR@ _STM-SHOW-PROMPT ;

: _STM-PUBLIC-REFRESH-ACTION  ( -- )
    _STM-REFRESH-START
    DUP CBUS-S-OK = IF
        DROP S" Public feed refresh started" 2400 ASHELL-TOAST EXIT
    THEN
    DUP CBUS-S-NOT-FOUND = IF
        DROP S" Public feeds require the Desk external-I/O service"
        2400 ASHELL-TOAST-WARNING EXIT
    THEN
    DUP CBUS-S-INVALID = IF
        DROP S" Select a valid actor with A first" 2400 ASHELL-TOAST-WARNING EXIT
    THEN
    CBUS-S-BUSY = IF
        S" External I/O is already busy" 2400 ASHELL-TOAST-WARNING
    ELSE
        S" Public feed refresh could not start" 2400 ASHELL-TOAST-ERROR
    THEN ;

_STM-BURROW-BUILD? [IF]

CREATE _STM-BURROW-UI-NUL 0 C,
VARIABLE _STM-BUI-DECL
VARIABLE _STM-BUI-OP
VARIABLE _STM-BUI-STATUS
VARIABLE _STM-BUI-CHANGED

: _STM-BURROW-UI-DERIVE  ( declaration operation -- flag )
    _STM-BUI-OP ! _STM-BUI-DECL !
    _STM-BURROW-UI-SEQUENCE @ CV-CELL-MAX >= IF 0 EXIT THEN
    1 _STM-BURROW-UI-SEQUENCE +!
    SHA3-256-BEGIN
    _STM-BUI-OP @ SRBMGR-OP-START = IF
        S" akashic.streams.ui.burrow-start.invocation.v1"
    ELSE
        S" akashic.streams.ui.burrow-stop.invocation.v1"
    THEN
    SHA3-256-ADD
    _STM-BURROW-UI-NUL 1 SHA3-256-ADD
    _STM-BURROW-MANAGER SRBMGR.ACTIVATION-EPOCH 8 SHA3-256-ADD
    _STM-BURROW-UI-SEQUENCE 8 SHA3-256-ADD
    _STM-BUI-DECL @ SRBMGR-DECL.BURROW RID-SIZE SHA3-256-ADD
    _STM-BUI-DECL @ SRBMGR-DECL.DOMAIN-REVISION 8 SHA3-256-ADD
    _STM-BURROW-UI-INVOCATION SHA3-256-END
    SHA3-256-BEGIN
    S" akashic.streams.ui.burrow-args.v1" SHA3-256-ADD
    _STM-BURROW-UI-NUL 1 SHA3-256-ADD
    \ The direct UI operand is exactly burrow:R0 plus expected revision.
    _STM-BUI-DECL @ SRBMGR-DECL.BURROW RID-SIZE SHA3-256-ADD
    _STM-BUI-DECL @ SRBMGR-DECL.DOMAIN-REVISION 8 SHA3-256-ADD
    _STM-BURROW-UI-DIGEST SHA3-256-END
    _STM-BURROW-UI-INVOCATION RID-PRESENT?
    _STM-BURROW-UI-DIGEST RID-PRESENT? AND ;

: _STM-BURROW-UI-MUTATE  ( operation -- status )
    _STM-BUI-OP ! 0 _STM-BUI-CHANGED !
    _STM-BURROW-SELECTED@ DUP _STM-BUI-DECL ! 0= IF
        SRBPROV-S-NOT-FOUND EXIT
    THEN
    _STM-BUI-DECL @ _STM-BUI-OP @ _STM-BURROW-UI-DERIVE 0= IF
        SRBPROV-S-CAPACITY EXIT
    THEN
    _STM-BUI-DECL @ SRBMGR-DECL.BURROW
    _STM-BUI-DECL @ SRBMGR-DECL.DOMAIN-REVISION @
    _STM-BURROW-UI-INVOCATION 40 _STM-BURROW-UI-DIGEST
    _STM-BURROW-UI-PLAN _STM-BURROW-MANAGER
    _STM-BUI-OP @ SRBMGR-OP-START = IF
        SRBMGR-PLAN-START
    ELSE
        SRBMGR-PLAN-STOP
    THEN
    DUP SRBPROV-S-NONE <> IF EXIT THEN DROP
    _STM-BURROW-UI-PLAN _STM-BURROW-MANAGER SRBMGR-COMMIT
    _STM-BUI-STATUS ! _STM-BUI-CHANGED !
    _STM-BUI-STATUS @ SRBPROV-S-NONE = _STM-BUI-CHANGED @ AND IF
        _STM-OWNER-TOUCH _STM-INVALIDATE
    THEN
    _STM-BUI-STATUS @ ;

: _STM-BURROW-UI-RESULT  ( operation status -- )
    _STM-BUI-STATUS ! _STM-BUI-OP !
    _STM-BUI-STATUS @ SRBPROV-S-NONE = IF
        _STM-BUI-OP @ SRBMGR-OP-START = IF
            S" Burrow start accepted"
        ELSE
            S" Burrow stop or cleanup retry accepted"
        THEN
        2400 ASHELL-TOAST EXIT
    THEN
    _STM-BUI-STATUS @ SRBPROV-S-NOT-FOUND = IF
        S" No Burrow is selected" ASHELL-SEVERITY-WARNING
    ELSE _STM-BUI-STATUS @ SRBPROV-S-STATE = IF
        S" Selected Burrow is not in a compatible lifecycle state"
        ASHELL-SEVERITY-WARNING
    ELSE _STM-BUI-STATUS @ SRBPROV-S-CONFLICT = IF
        S" Selected Burrow changed; review its current state" ASHELL-SEVERITY-WARNING
    ELSE _STM-BUI-STATUS @ SRBPROV-S-CAPACITY = IF
        S" Burrow lifecycle storage is at capacity" ASHELL-SEVERITY-ERROR
    ELSE _STM-BUI-STATUS @ SRBPROV-S-BUSY = IF
        S" Burrow lifecycle is busy" ASHELL-SEVERITY-WARNING
    ELSE
        S" Burrow lifecycle action failed" ASHELL-SEVERITY-ERROR
    THEN THEN THEN THEN THEN
    >R 2800 R> ASHELL-NOTICE ;

: _STM-BURROW-START-ACTION  ( -- )
    SRBMGR-OP-START DUP _STM-BURROW-UI-MUTATE _STM-BURROW-UI-RESULT ;

: _STM-BURROW-STOP-ACTION  ( -- )
    SRBMGR-OP-STOP DUP _STM-BURROW-UI-MUTATE _STM-BURROW-UI-RESULT ;

[ELSE]

: _STM-BURROW-START-ACTION  ( -- )
    S" Burrow extension is not installed in this image" 2800 ASHELL-TOAST-WARNING ;

: _STM-BURROW-STOP-ACTION  ( -- )
    S" Burrow extension is not installed in this image" 2800 ASHELL-TOAST-WARNING ;

[THEN]

\ _STM-CARDS-EVENT? ( event list -- flag )
\   The shown list takes the keys that move through its cards, Space, which
\   checks a source's card, and pointer input over them, including a
\   renderer's item events, which arrive at its first cell.
: _STM-CARDS-EVENT?  ( event list -- flag )
    OVER @ KEY-T-CHAR = IF
        DROP DUP 16 + @ 0= SWAP 8 + @ BL = AND EXIT
    THEN
    OVER @ KEY-T-SPECIAL = IF
        DROP 8 + @
        DUP KEY-UP = OVER KEY-DOWN = OR OVER KEY-PGUP = OR
        OVER KEY-PGDN = OR OVER KEY-HOME = OR SWAP KEY-END = OR EXIT
    THEN
    OVER @ KEY-T-MOUSE <> IF 2DROP 0 EXIT THEN
    WDG-REGION >R 16 + @ DUP 16 RSHIFT SWAP 0xFFFF AND
    R@ RGN-COL - R@ RGN-W U<
    SWAP R@ RGN-ROW - R> RGN-H U< AND ;

: _STM-PANEL-HANDLE  ( event widget -- consumed? )
    DROP
    _STM-CARDS-SYNC
    _STM-CARDS-SHOWN ?DUP IF
        2DUP _STM-CARDS-EVENT? IF WDG-HANDLE EXIT THEN DROP
    THEN
    DUP @ KEY-T-SPECIAL = IF
        8 + @ CASE
            KEY-UP OF -1 EXIT ENDOF
            KEY-DOWN OF -1 EXIT ENDOF
            KEY-ENTER OF
                _STM-VIEW @ _STM-V-BURROW = IF
                    S" Use G to start or X to stop/retry cleanup"
                        2200 ASHELL-TOAST
                ELSE _STM-VIEW @ _STM-V-SOURCES = IF
                    _STM-SOURCE-TOGGLE
                ELSE _STM-VIEW @ _STM-V-DRAFTS = IF
                    _STM-DRAFT-SELECTED @ _STM-DRAFT-OPEN
                ELSE _STM-POST-VIEW? IF
                    _STM-OPEN-THREAD
                THEN THEN THEN THEN
                -1 EXIT
            ENDOF
            KEY-ESC OF
                _STM-VIEW @ _STM-V-THREAD = IF
                    _STM-OPEN-BLUESKY
                ELSE
                    _STM-OPEN-TIMELINE
                THEN
                -1 EXIT
            ENDOF
        ENDCASE 0 EXIT
    THEN
    DUP @ KEY-T-CHAR = IF
        DUP 16 + @ 0= IF
            8 + @
            _STM-VIEW @ _STM-V-BURROW = IF
                CASE
                    [CHAR] g OF _STM-BURROW-START-ACTION -1 EXIT ENDOF
                    [CHAR] G OF _STM-BURROW-START-ACTION -1 EXIT ENDOF
                    [CHAR] x OF _STM-BURROW-STOP-ACTION -1 EXIT ENDOF
                    [CHAR] X OF _STM-BURROW-STOP-ACTION -1 EXIT ENDOF
                ENDCASE
            ELSE _STM-VIEW @ _STM-V-SOURCES = IF
                CASE
                    [CHAR] f OF _STM-BEGIN-SOURCE-ADD -1 EXIT ENDOF
                    [CHAR] F OF _STM-BEGIN-SOURCE-ADD -1 EXIT ENDOF
                    [CHAR] e OF _STM-SOURCE-TOGGLE -1 EXIT ENDOF
                    [CHAR] E OF _STM-SOURCE-TOGGLE -1 EXIT ENDOF
                    [CHAR] r OF _STM-SOURCE-REFRESH-ACTION -1 EXIT ENDOF
                    [CHAR] R OF _STM-SOURCE-REFRESH-ACTION -1 EXIT ENDOF
                    [CHAR] o OF _STM-SOURCE-ON-OPEN-TOGGLE -1 EXIT ENDOF
                    [CHAR] O OF _STM-SOURCE-ON-OPEN-TOGGLE -1 EXIT ENDOF
                    [CHAR] n OF _STM-BEGIN-SOURCE-RENAME -1 EXIT ENDOF
                    [CHAR] N OF _STM-BEGIN-SOURCE-RENAME -1 EXIT ENDOF
                    [CHAR] d OF _STM-BEGIN-SOURCE-REMOVE -1 EXIT ENDOF
                    [CHAR] D OF _STM-BEGIN-SOURCE-REMOVE -1 EXIT ENDOF
                ENDCASE
            ELSE _STM-VIEW @ _STM-V-DRAFTS = IF
                CASE
                    [CHAR] n OF _STM-NEW-POST -1 EXIT ENDOF
                    [CHAR] N OF _STM-NEW-POST -1 EXIT ENDOF
                    [CHAR] w OF _STM-NEW-SITE-POST -1 EXIT ENDOF
                    [CHAR] W OF _STM-NEW-SITE-POST -1 EXIT ENDOF
                    [CHAR] r OF _STM-OPEN-DRAFTS -1 EXIT ENDOF
                    [CHAR] R OF _STM-OPEN-DRAFTS -1 EXIT ENDOF
                ENDCASE
            ELSE _STM-VIEW @ _STM-V-TIMELINE = IF
                CASE
                    [CHAR] r OF _STM-REFRESH-ALL-ACTION -1 EXIT ENDOF
                    [CHAR] R OF _STM-REFRESH-ALL-ACTION -1 EXIT ENDOF
                    [CHAR] / OF _STM-BEGIN-SEARCH -1 EXIT ENDOF
                    [CHAR] s OF _STM-OPEN-SOURCES -1 EXIT ENDOF
                    [CHAR] S OF _STM-OPEN-SOURCES -1 EXIT ENDOF
                    [CHAR] b OF _STM-OPEN-BLUESKY -1 EXIT ENDOF
                    [CHAR] B OF _STM-OPEN-BLUESKY -1 EXIT ENDOF
                    [CHAR] n OF _STM-NEW-POST -1 EXIT ENDOF
                    [CHAR] N OF _STM-NEW-POST -1 EXIT ENDOF
                    [CHAR] w OF _STM-NEW-SITE-POST -1 EXIT ENDOF
                    [CHAR] W OF _STM-NEW-SITE-POST -1 EXIT ENDOF
                    [CHAR] d OF _STM-OPEN-DRAFTS -1 EXIT ENDOF
                    [CHAR] D OF _STM-OPEN-DRAFTS -1 EXIT ENDOF
                ENDCASE
            ELSE
                CASE
                    [CHAR] t OF _STM-OPEN-THREAD -1 EXIT ENDOF
                    [CHAR] T OF _STM-OPEN-THREAD -1 EXIT ENDOF
                    [CHAR] / OF _STM-BEGIN-SEARCH -1 EXIT ENDOF
                    [CHAR] a OF _STM-BEGIN-ACTOR -1 EXIT ENDOF
                    [CHAR] A OF _STM-BEGIN-ACTOR -1 EXIT ENDOF
                    [CHAR] i OF _STM-SIGN-IN -1 EXIT ENDOF
                    [CHAR] I OF _STM-SIGN-IN -1 EXIT ENDOF
                    [CHAR] r OF _STM-PUBLIC-REFRESH-ACTION -1 EXIT ENDOF
                    [CHAR] R OF _STM-PUBLIC-REFRESH-ACTION -1 EXIT ENDOF
                    [CHAR] s OF _STM-OPEN-SOURCES -1 EXIT ENDOF
                    [CHAR] S OF _STM-OPEN-SOURCES -1 EXIT ENDOF
                    [CHAR] n OF _STM-NEW-POST -1 EXIT ENDOF
                    [CHAR] N OF _STM-NEW-POST -1 EXIT ENDOF
                ENDCASE
            THEN THEN THEN THEN
            0 EXIT
        THEN
    THEN DROP 0 ;

\ The panel and its two card lists, whose regions are placed each time
\ the panel draws.
: _STM-PANEL-INIT  ( rgn -- )
    DUP _STM-PANEL-RGN ! _STM-PANEL 33 ROT
    ['] _STM-PANEL-DRAW ['] _STM-PANEL-HANDLE WDG-INIT
    _STM-CARD-COLUMNS-INIT
    _STM-PANEL-RGN @ 0 0 1 1 RGN-SUB DUP _STM-BLUESKY-RGN !
        _STM-CARDS-NEW _STM-BLUESKY-LIST !
    _STM-PANEL-RGN @ 0 0 1 1 RGN-SUB DUP _STM-THREAD-RGN !
        _STM-CARDS-NEW _STM-THREAD-LIST !
    _STM-EVENT-COLUMNS _STM-EVENT-FIELDS _STM-TEXT-COLUMNS
    _STM-PANEL-RGN @ 0 0 1 1 RGN-SUB DUP _STM-EVENTS-RGN !
        _STM-EVENT-CARDS-NEW _STM-EVENTS-LIST !
    _STM-SOURCE-COLUMNS _STM-SOURCE-FIELDS _STM-TEXT-COLUMNS
    _STM-PANEL-RGN @ 0 0 1 1 RGN-SUB DUP _STM-SOURCES-RGN !
        _STM-SOURCE-CARDS-NEW _STM-SOURCES-LIST !
    _STM-DRAFT-COLUMNS 2 _STM-TEXT-COLUMNS
    _STM-PANEL-RGN @ 0 0 1 1 RGN-SUB DUP _STM-DRAFTS-RGN !
        _STM-DRAFT-CARDS-NEW _STM-DRAFTS-LIST !
    _STM-BURROW-CARDS-NEW ;

: _STM-PANEL-FREE  ( -- )
    _STM-BLUESKY-LIST @ ?DUP IF LST-FREE THEN
    _STM-BLUESKY-RGN @ ?DUP IF RGN-FREE THEN
    _STM-THREAD-LIST @ ?DUP IF LST-FREE THEN
    _STM-THREAD-RGN @ ?DUP IF RGN-FREE THEN
    _STM-EVENTS-LIST @ ?DUP IF LST-FREE THEN
    _STM-EVENTS-RGN @ ?DUP IF RGN-FREE THEN
    _STM-SOURCES-LIST @ ?DUP IF LST-FREE THEN
    _STM-SOURCES-RGN @ ?DUP IF RGN-FREE THEN
    _STM-DRAFTS-LIST @ ?DUP IF LST-FREE THEN
    _STM-DRAFTS-RGN @ ?DUP IF RGN-FREE THEN
    _STM-BURROW-CARDS-FREE
    _STM-PANEL-RGN @ ?DUP IF RGN-FREE THEN
    0 _STM-SOURCES-LIST ! 0 _STM-SOURCES-RGN !
    0 _STM-DRAFTS-LIST ! 0 _STM-DRAFTS-RGN !
    0 _STM-EVENTS-LIST ! 0 _STM-EVENTS-RGN !
    0 _STM-BLUESKY-LIST ! 0 _STM-BLUESKY-RGN !
    0 _STM-THREAD-LIST ! 0 _STM-THREAD-RGN ! 0 _STM-PANEL-RGN ! ;

: _STM-DO-QUIT  ( elem -- ) DROP ASHELL-QUIT ;
: _STM-DO-TIMELINE  ( elem -- ) DROP _STM-OPEN-TIMELINE ;
: _STM-DO-BLUESKY  ( elem -- ) DROP _STM-OPEN-BLUESKY ;
: _STM-DO-REFRESH-ALL  ( elem -- ) DROP _STM-REFRESH-ALL-ACTION ;
: _STM-DO-SOURCES  ( elem -- ) DROP _STM-OPEN-SOURCES ;
: _STM-DO-BURROWS  ( elem -- ) DROP _STM-OPEN-BURROWS ;
: _STM-DO-BURROW-START  ( elem -- )
    DROP _STM-BURROW-START-ACTION ;
: _STM-DO-BURROW-STOP  ( elem -- )
    DROP _STM-BURROW-STOP-ACTION ;
: _STM-DO-SOURCE-ADD  ( elem -- ) DROP _STM-BEGIN-SOURCE-ADD ;
: _STM-DO-SOURCE-ON-OPEN  ( elem -- ) DROP _STM-SOURCE-ON-OPEN-TOGGLE ;
: _STM-DO-SOURCE-RENAME  ( elem -- ) DROP _STM-BEGIN-SOURCE-RENAME ;
: _STM-DO-SOURCE-REFRESH  ( elem -- ) DROP _STM-SOURCE-REFRESH-ACTION ;
: _STM-DO-SOURCE-TOGGLE  ( elem -- ) DROP _STM-SOURCE-TOGGLE ;
: _STM-DO-SOURCE-REMOVE  ( elem -- ) DROP _STM-BEGIN-SOURCE-REMOVE ;
: _STM-DO-THREAD  ( elem -- ) DROP _STM-OPEN-THREAD ;
: _STM-DO-SEARCH  ( elem -- ) DROP _STM-BEGIN-SEARCH ;
: _STM-DO-NEW-POST  ( elem -- ) DROP _STM-NEW-POST ;
: _STM-DO-NEW-SITE-POST  ( elem -- ) DROP _STM-NEW-SITE-POST ;
: _STM-DO-DRAFTS  ( elem -- ) DROP _STM-OPEN-DRAFTS ;
: _STM-DO-ACTOR  ( elem -- ) DROP _STM-BEGIN-ACTOR ;
: _STM-DO-REFRESH  ( elem -- ) DROP _STM-PUBLIC-REFRESH-ACTION ;
: _STM-DO-SIGN-IN  ( elem -- ) DROP _STM-SIGN-IN ;

: _STM-DO-ABOUT  ( elem -- )
    DROP S" Streams - your feeds, their new items, and the Bluesky page"
    2600 ASHELL-TOAST ;

\ ---------------------------------------------------------------------
\ Lifecycle
\ ---------------------------------------------------------------------

VARIABLE _STM-LIVE-INIT-STATUS
VARIABLE _STM-XIO-RESET-STATUS

_STM-BURROW-BUILD? [IF]

: _STM-BURROW-INIT  ( -- status )
    0 _STM-BURROW-SELECTED ! 0 _STM-BURROWS-LIST ! 0 _STM-BURROWS-RGN !
    0 _STM-BURROW-UI-SEQUENCE !
    _STM-BURROW-UI-PLAN SRBMGR-PLAN-SIZE 0 FILL
    _STM-BURROW-UI-INVOCATION RID-SIZE 0 FILL
    _STM-BURROW-UI-DIGEST RID-SIZE 0 FILL
    _STM-BURROW-HEX SHA3-256-HEX-LEN 0 FILL
    _STM-BURROW-ROWS @ _STM-BURROW-ROW-CAPACITY @
    _STM-BURROW-REPLAYS @ _STM-BURROW-REPLAY-CAPACITY @
    _STM-CURRENT-INSTANCE @ CINST.ID @
    _STM-BURROW-PROVIDER @ _STM-BURROW-MANAGER SRBMGR-INIT
    DUP _STM-BURROW-INIT-STATUS ! ;

VARIABLE _STM-BURROW-TICK-CHANGED
VARIABLE _STM-BURROW-TICK-STATUS
VARIABLE _STM-BURROW-QUIESCE-CLEAN
VARIABLE _STM-BURROW-QUIESCE-CHANGED
VARIABLE _STM-BURROW-QUIESCE-STATUS

: _STM-BURROW-TICK  ( -- )
    _STM-BURROW-MANAGER SRBMGR-VALID? 0= IF EXIT THEN
    _STM-BURROW-MANAGER SRBMGR-TICK
    _STM-BURROW-TICK-STATUS ! _STM-BURROW-TICK-CHANGED !
    _STM-BURROW-TICK-CHANGED @ IF
        _STM-OWNER-TOUCH _STM-INVALIDATE
    THEN ;

: _STM-BURROW-QUIESCE?  ( -- clean? )
    0 _STM-BURROW-QUIESCE-CLEAN !
    0 _STM-BURROW-QUIESCE-CHANGED !
    SRBPROV-S-NONE _STM-BURROW-QUIESCE-STATUS !
    _STM-BURROW-MANAGER SRBMGR-VALID? 0= IF
        _STM-BURROW-MANAGER SRBMGR.MAGIC @ 0=
        _STM-BURROW-INIT-STATUS @ SRBPROV-S-NONE <> AND EXIT
    THEN
    _STM-BURROW-MANAGER SRBMGR-QUIESCE
    _STM-BURROW-QUIESCE-STATUS !
    _STM-BURROW-QUIESCE-CHANGED !
    _STM-BURROW-QUIESCE-CLEAN !
    _STM-BURROW-QUIESCE-CHANGED @ IF
        _STM-OWNER-TOUCH _STM-INVALIDATE
    THEN
    _STM-BURROW-QUIESCE-CLEAN @ ;

: _STM-BURROW-RELEASE  ( -- detached? )
    _STM-BURROW-MANAGER SRBMGR-VALID? 0= IF
        _STM-BURROW-MANAGER SRBMGR.MAGIC @ 0= EXIT
    THEN
    _STM-BURROW-MANAGER SRBMGR-FINI SRBPROV-S-NONE = DUP IF
        SRBPROV-S-UNAVAILABLE _STM-BURROW-INIT-STATUS !
        _STM-BURROW-UI-PLAN SRBMGR-PLAN-SIZE 0 FILL
        _STM-BURROW-UI-INVOCATION RID-SIZE 0 FILL
        _STM-BURROW-UI-DIGEST RID-SIZE 0 FILL
        _STM-BURROW-HEX SHA3-256-HEX-LEN 0 FILL
    THEN ;

[ELSE]

: _STM-BURROW-INIT  ( -- status ) 1 ;
: _STM-BURROW-TICK  ( -- ) ;
: _STM-BURROW-QUIESCE?  ( -- clean? ) -1 ;
: _STM-BURROW-RELEASE  ( -- detached? ) -1 ;

[THEN]

: _STM-LIVE-INIT  ( -- )
    0 _STM-XIO-SERVICE ! 0 _STM-PUBLIC-PROVIDER !
    0 _STM-REQUEST-GENERATION ! 0 _STM-LIVE-ERROR !
    0 _STM-ACTOR-U !
    _STM-ACTOR-BUF STREAMS-PUBLIC-ACTOR-CAPACITY 0 FILL
    _STM-XIO-OP XIO-OP-INIT
    S" org.akashic.net.external-io"
        _STM-CURRENT-INSTANCE @ CINST-SERVICE
    DUP _STM-XIO-SERVICE ! 0= IF
        _STM-LIVE-OFFLINE _STM-LIVE-STATUS ! EXIT
    THEN
    _STM-PUBLIC-FACTORY-XT @ DUP 0= IF
        DROP _STM-LIVE-OFFLINE _STM-LIVE-STATUS ! EXIT
    THEN
    EXECUTE _STM-LIVE-INIT-STATUS ! _STM-PUBLIC-PROVIDER !
    _STM-LIVE-INIT-STATUS @ SPUB-S-OK <>
    _STM-PUBLIC-PROVIDER @ SPUB-VALID? 0= OR IF
        _STM-PUBLIC-PROVIDER @ DUP SPUB-VALID? IF SPUB-FREE DROP ELSE DROP THEN
        0 _STM-PUBLIC-PROVIDER ! 0 _STM-XIO-SERVICE !
        _STM-LIVE-OFFLINE _STM-LIVE-STATUS !
        _STM-LIVE-INIT-STATUS @ _STM-LIVE-ERROR ! EXIT
    THEN
    _STM-LIVE-NEEDS-ACTOR _STM-LIVE-STATUS ! ;

: _STM-FEEDS-OPEN-BODY  ( -- )
    _STM-FOLDER _STM-FOLDER-U @ _STM-FOLDER-VFS @ _STM-HOME-READ-ONLY?
    _STM-FEEDS FEEDSRC-OPEN _STM-FEEDS-STATUS ! ;

\ Open the sources' store in the home's folder.  An exception while it
\ opens leaves the owner blocked; closing it still gives back what it
\ took.
: _STM-FEEDS-OPEN  ( -- )
    _STM-FEEDS FEEDSRC-INIT
    FEEDSRC-S-STATE _STM-FEEDS-STATUS !
    _STM-FOLDER-VFS @ 0= IF EXIT THEN
    ['] _STM-FEEDS-OPEN-BODY CATCH IF
        FEEDSRC-S-STORE _STM-FEEDS-STATUS !
    THEN ;

VARIABLE _STM-FO-SERVICE

\ The composition's binding: a new binding, and giving one back.
: _STM-FEED-BINDING-NEW  ( -- context status )
    _STM-FEED-BINDING @ STREAMS-FEED-BINDING-NEW + @ EXECUTE ;
: _STM-FEED-BINDING-FREE  ( context -- status )
    _STM-FEED-BINDING @ STREAMS-FEED-BINDING-FREE + @ EXECUTE ;

\ Lend the sources a binding and Desk's external I/O service, when the
\ composition installed a binding and Desk offers the service, and queue
\ the sources set to refresh as Streams opens.
: _STM-FEEDS-ONLINE  ( -- )
    0 _STM-FEED-ONLINE ! 0 _STM-FEED-LEASE !
    _STM-FEEDS-STATUS @ FEEDSRC-S-OK <> IF EXIT THEN
    _STM-FEED-BINDING @ 0= IF EXIT THEN
    S" org.akashic.net.external-io" _STM-CURRENT-INSTANCE @ CINST-SERVICE
    DUP _STM-FO-SERVICE ! 0= IF EXIT THEN
    _STM-FEED-BINDING-NEW IF DROP EXIT THEN
    _STM-FEED-LEASE !
    _STM-FEED-LEASE @
        _STM-FEED-BINDING @ STREAMS-FEED-BINDING-BIND + @
        _STM-FEED-BINDING @ STREAMS-FEED-BINDING-RELEASE + @
        _STM-FEEDS FEEDSRC-BINDING! DROP
    _STM-FO-SERVICE @
        _STM-CURRENT-INSTANCE @ CINST.ID @
        _STM-CURRENT-INSTANCE @ CINST.GENERATION @
        _STM-FEEDS FEEDSRC-SERVICE! DROP
    -1 _STM-FEED-ONLINE !
    _STM-FEEDS FEEDSRC-REFRESH-ON-OPEN DROP _STM-FEED-CARDS-REFRESH ;

\ Serve the place the Practice binds as the site on Desk's web listener,
\ when Desk lends Streams the listener and Streams' places hold the site.
: _STM-SITE-OPEN  ( -- )
    0 _STM-SITE-LISTENER !
    S" org.akashic.web.listener" _STM-CURRENT-INSTANCE @ CINST-SERVICE
    ?DUP 0= IF EXIT THEN
    S" org.akashic.practice.bindings" _STM-CURRENT-INSTANCE @ CINST-SERVICE
    _STM-CURRENT-INSTANCE @ CINST-PLACES SSITE-PLACE
    ?DUP 0= IF DROP EXIT THEN                       ( listener place )
    OVER SWAP
    _STM-CURRENT-INSTANCE @ CINST.ID @
    _STM-CURRENT-INSTANCE @ CINST.GENERATION @
    SSITE-SERVE SSITE-S-OK = IF _STM-SITE-LISTENER ! ELSE DROP THEN ;

\ Withdraw the site as Streams closes.
: _STM-SITE-CLOSE  ( -- )
    _STM-SITE-LISTENER @ ?DUP 0= IF EXIT THEN
    >R _STM-CURRENT-INSTANCE @ CINST.ID @
    _STM-CURRENT-INSTANCE @ CINST.GENERATION @
    R> HLSN-RELEASE-OWNER DROP 0 _STM-SITE-LISTENER ! ;

\ Advance the refreshes; a fetch that ended or started changes the views.
: _STM-FEEDS-TICK  ( -- )
    _STM-FEED-ONLINE @ 0= IF EXIT THEN
    _STM-NOW-MS _STM-FEEDS FEEDSRC-TICK IF
        _STM-EVENT-CLAMP _STM-SOURCE-CLAMP
        _STM-FEEDS-TOUCH _STM-INVALIDATE
    THEN ;

\ Stop refreshing as Streams closes: true once no fetch holds the
\ external I/O service.
: _STM-FEEDS-QUIESCE?  ( -- clean? )
    _STM-FEEDS FEEDSRC-CANCEL ;

\ Close the sources' store and give the binding back.  False while a
\ cancelled fetch still cleans up; the caller asks again.
: _STM-FEEDS-RELEASE  ( -- detached? )
    _STM-POSTS-RELEASE 0= IF 0 EXIT THEN
    _STM-FEEDS FEEDSRC-VALID? IF
        _STM-FEEDS FEEDSRC-CLOSE FEEDSRC-S-BUSY = IF 0 EXIT THEN
    THEN
    _STM-FEED-LEASE @ ?DUP IF
        _STM-FEED-BINDING-FREE IF 0 EXIT THEN
        0 _STM-FEED-LEASE !
    THEN
    0 _STM-FEED-ONLINE ! -1 ;

: _STM-XIO-RESET-TERMINAL  ( -- status )
    _STM-XIO-SERVICE @ 0= IF XIO-S-INVALID EXIT THEN
    _STM-XIO-SERVICE @ _STM-XIO-OP XIO-RESET
    DUP _STM-XIO-RESET-STATUS ! XIO-S-CALLBACK = IF
        _STM-XIO-SERVICE @ _STM-XIO-OP XIO-RESET DROP
    THEN
    _STM-XIO-RESET-STATUS @ ;

: _STM-XIO-SERVICE-REFERS?  ( -- flag )
    _STM-XIO-SERVICE @ DUP 0= IF DROP 0 EXIT THEN
    DUP XIO-SERVICE-VALID? 0= IF DROP 0 EXIT THEN
    DUP XIOS.ACTIVE @ _STM-XIO-OP =
    SWAP XIOS.RETAINED @ _STM-XIO-OP = OR ;

: _STM-XIO-OP-DETACHED?  ( -- flag )
    _STM-XIO-SERVICE-REFERS? IF 0 EXIT THEN
    _STM-PUBLIC-PROVIDER @ 0= IF -1 EXIT THEN
    _STM-XIO-OP XIO-OP-VALID? 0= IF 0 EXIT THEN
    _STM-XIO-OP XIOO.STATE @ XIO-STATE-RESET = ;

: _STM-PROVIDER-RELEASABLE?  ( -- flag )
    _STM-XIO-OP-DETACHED? 0= IF 0 EXIT THEN
    _STM-PUBLIC-PROVIDER @ DUP 0= IF DROP -1 EXIT THEN
    SPUB-RELEASABLE? ;

: _STM-LIVE-RELEASE  ( -- detached? )
    _STM-XIO-SERVICE @ ?DUP IF
        XIO-SERVICE-BOUND? IF
            _STM-XIO-OP XIO-OP-VALID? IF
                _STM-XIO-OP XIOO.STATE @ XIO-STATE-ACTIVE = IF
                    _STM-XIO-SERVICE @ _STM-XIO-OP XIO-CANCEL DROP
                THEN
                _STM-XIO-OP XIOO.STATE @ XIO-STATE-RESET <> IF
                    _STM-XIO-RESET-TERMINAL DROP
                THEN
            THEN
        THEN
    THEN
    _STM-PROVIDER-RELEASABLE? IF
        _STM-PUBLIC-PROVIDER @ ?DUP IF
            SPUB-FREE SPUB-S-OK <> IF 0 EXIT THEN
        THEN
        0 _STM-PUBLIC-PROVIDER ! 0 _STM-XIO-SERVICE !
        _STM-XIO-OP XIO-OP-SIZE 0 FILL
        0 _STM-ACTOR-U !
        _STM-ACTOR-BUF STREAMS-PUBLIC-ACTOR-CAPACITY 0 FILL
        -1
    ELSE
        0
    THEN
;

VARIABLE _STM-FINI-STATE
VARIABLE _STM-FINI-PREV-STATE

: _STM-STATE-FINI  ( state -- )
    _STM-FINI-STATE !
    _STM-CURRENT-STATE @ _STM-FINI-PREV-STATE !
    _STM-FINI-STATE @ _STM-CURRENT-STATE !
    _STM-BURROW-RELEASE 0= IF
        _STM-FINI-PREV-STATE @ _STM-CURRENT-STATE !
        _STM-E-CLEANUP THROW
    THEN
    _STM-FEEDS-RELEASE 0= IF
        _STM-FINI-PREV-STATE @ _STM-CURRENT-STATE !
        _STM-E-CLEANUP THROW
    THEN
    _STM-LIVE-RELEASE 0= IF
        _STM-FINI-PREV-STATE @ _STM-CURRENT-STATE !
        _STM-E-CLEANUP THROW
    THEN
    _STM-FINI-STATE @ _STM-STATE-SIZE 0 FILL
    _STM-FINI-PREV-STATE @ _STM-FINI-STATE @ = IF
        0 _STM-CURRENT-STATE ! 0 _STM-CURRENT-INSTANCE !
    ELSE
        _STM-FINI-PREV-STATE @ _STM-CURRENT-STATE !
        _STM-FINI-PREV-STATE @
        0= IF 0 _STM-CURRENT-INSTANCE ! THEN
    THEN ;

CREATE _STM-LOAD-SELECTED-URI BFM-URI-CAP ALLOT
VARIABLE _STM-LOAD-SELECTED-U
VARIABLE _STM-LOAD-SELECTED-I
VARIABLE _STM-LOAD-OLD-STATUS

: _STM-THREAD-RECONCILE  ( -- )
    _STM-VIEW @ _STM-V-THREAD <> IF EXIT THEN
    _STM-THREAD-ROOT-U @ 0= IF
        _STM-V-BLUESKY _STM-VIEW ! _STM-THREAD-CLEAR EXIT
    THEN
    _STM-THREAD-COUNT 0= IF
        _STM-V-BLUESKY _STM-VIEW ! _STM-THREAD-CLEAR EXIT
    THEN
    _STM-SELECTED @ _STM-THREAD-POSITION NIP IF EXIT THEN
    0 _STM-THREAD-NTH IF
        _STM-SELECTED !
    ELSE
        DROP _STM-V-BLUESKY _STM-VIEW ! _STM-THREAD-CLEAR
    THEN ;

: _STM-LOAD-FEED-JSON-CORE  ( json-a json-u -- status )
    _STM-FEED-STATUS @ _STM-LOAD-OLD-STATUS !
    0 _STM-LOAD-SELECTED-U ! _STM-SELECTED @ _STM-LOAD-SELECTED-I !
    _STM-FEED-READY @ _STM-ITEM-COUNT 0> AND IF
        _STM-SELECTED @ _STM-NONNEG _STM-ITEM-COUNT 1- MIN _STM-URI
        DUP _STM-LOAD-SELECTED-U !
        _STM-LOAD-SELECTED-URI SWAP CMOVE
    THEN
    _STM-FEED BFM-DECODE-FEED
    DUP _STM-FEED-STATUS !
    DUP BFM-S-OK = IF
        -1 _STM-FEED-READY !
        _STM-ITEM-COUNT 0= IF
            0 _STM-SELECTED !
        ELSE
            _STM-LOAD-SELECTED-U @ IF
                _STM-LOAD-SELECTED-URI _STM-LOAD-SELECTED-U @
                _STM-INDEX-FROM-URI IF
                    _STM-SELECTED !
                ELSE
                    DROP _STM-LOAD-SELECTED-I @
                    _STM-NONNEG _STM-ITEM-COUNT 1- MIN _STM-SELECTED !
                THEN
            ELSE
                _STM-LOAD-SELECTED-I @ _STM-NONNEG _STM-ITEM-COUNT 1- MIN
                    _STM-SELECTED !
            THEN
        THEN
        _STM-THREAD-RECONCILE
    THEN ;

: _STM-LIVE-HEALTHY-IDLE!  ( -- )
    _STM-LIVE-STATUS @ _STM-LIVE-ACTIVE = IF EXIT THEN
    0 _STM-LIVE-ERROR !
    _STM-LIVE-AVAILABLE? 0= IF
        _STM-LIVE-OFFLINE _STM-LIVE-STATUS ! EXIT
    THEN
    _STM-ACTOR-U @ IF _STM-LIVE-READY ELSE _STM-LIVE-NEEDS-ACTOR THEN
    _STM-LIVE-STATUS ! ;

: STREAMS-LOAD-FEED-JSON  ( json-a json-u instance -- status )
    _STM-ACTIVATE _STM-LOAD-FEED-JSON-CORE
    DUP BFM-S-OK = IF
        _STM-FEED-AUTH-CLEAR
        _STM-SOURCE-INJECTED _STM-FEED-SOURCE !
        _STM-LIVE-HEALTHY-IDLE!
        _STM-OWNER-TOUCH
    ELSE
        _STM-FEED-READY @
        _STM-LOAD-OLD-STATUS @ BFM-S-OK = AND IF _STM-OWNER-TOUCH THEN
    THEN
    _STM-E-BODY @ IF _STM-INVALIDATE THEN ;

VARIABLE _STM-AUTH-LOAD-A
VARIABLE _STM-AUTH-LOAD-U
VARIABLE _STM-AUTH-LOAD-CONNECTOR-ID
VARIABLE _STM-AUTH-LOAD-CONNECTOR-REVISION
VARIABLE _STM-AUTH-LOAD-SEQUENCE
VARIABLE _STM-AUTH-LOAD-INSTANCE

: _STM-AUTH-LOAD-CLEAR  ( -- )
    0 _STM-AUTH-LOAD-A ! 0 _STM-AUTH-LOAD-U !
    0 _STM-AUTH-LOAD-CONNECTOR-ID !
    0 _STM-AUTH-LOAD-CONNECTOR-REVISION !
    0 _STM-AUTH-LOAD-SEQUENCE ! 0 _STM-AUTH-LOAD-INSTANCE ! ;

: _STM-AUTH-LOAD-RETURN  ( status -- status )
    >R _STM-AUTH-LOAD-CLEAR R> ;

\ This is the private transactional commit half of the authenticated
\ connector composition.  The public admission boundary is
\ STREAMS-AT-AUTHOR-FEED-PRESENT in atproto-author-feed-present.f; callers
\ must not use this helper to manufacture provenance from arbitrary JSON.
: _STM-LOAD-AUTHOR-FEED-JSON
  ( json-a json-u connector-id connector-revision sequence instance -- status )
    _STM-AUTH-LOAD-CLEAR
    _STM-AUTH-LOAD-INSTANCE !
    _STM-AUTH-LOAD-SEQUENCE !
    _STM-AUTH-LOAD-CONNECTOR-REVISION !
    _STM-AUTH-LOAD-CONNECTOR-ID !
    _STM-AUTH-LOAD-U !
    _STM-AUTH-LOAD-A !
    _STM-AUTH-LOAD-INSTANCE @ 0=
    _STM-AUTH-LOAD-CONNECTOR-ID @ 0= OR
    _STM-AUTH-LOAD-CONNECTOR-REVISION @ 0> 0= OR
    _STM-AUTH-LOAD-SEQUENCE @ 0> 0= OR IF
        BFM-S-INVALID _STM-AUTH-LOAD-RETURN EXIT
    THEN
    _STM-AUTH-LOAD-CONNECTOR-ID @ RID-PRESENT? 0= IF
        BFM-S-INVALID _STM-AUTH-LOAD-RETURN EXIT
    THEN
    _STM-AUTH-LOAD-INSTANCE @ _STM-ACTIVATE
    \ Do not let an outstanding legacy public refresh overwrite an
    \ authenticated commit when its terminal result is consumed later.
    _STM-XIO-OP XIOO.STATE @ XIO-STATE-RESET <> IF
        BFM-S-INVALID _STM-AUTH-LOAD-RETURN EXIT
    THEN
    _STM-FEED-READY @
    _STM-FEED-SOURCE @ _STM-SOURCE-AUTHENTICATED = AND
    _STM-AUTH-LOAD-CONNECTOR-ID @ _STM-FEED-CONNECTOR-ID RID= AND IF
        _STM-AUTH-LOAD-CONNECTOR-REVISION @
            _STM-FEED-CONNECTOR-REVISION @ < IF
            BFM-S-INVALID _STM-AUTH-LOAD-RETURN EXIT
        THEN
        _STM-AUTH-LOAD-CONNECTOR-REVISION @
            _STM-FEED-CONNECTOR-REVISION @ =
        _STM-AUTH-LOAD-SEQUENCE @ _STM-FEED-SEQUENCE @ <= AND IF
            BFM-S-INVALID _STM-AUTH-LOAD-RETURN EXIT
        THEN
    THEN
    _STM-AUTH-LOAD-A @ _STM-AUTH-LOAD-U @
        _STM-LOAD-FEED-JSON-CORE
    DUP BFM-S-OK = IF
        _STM-AUTH-LOAD-CONNECTOR-ID @
            _STM-FEED-CONNECTOR-ID RID-COPY
        _STM-AUTH-LOAD-CONNECTOR-REVISION @
            _STM-FEED-CONNECTOR-REVISION !
        _STM-AUTH-LOAD-SEQUENCE @ _STM-FEED-SEQUENCE !
        _STM-SOURCE-AUTHENTICATED _STM-FEED-SOURCE !
        _STM-OWNER-TOUCH
    ELSE
        _STM-FEED-READY @
        _STM-LOAD-OLD-STATUS @ BFM-S-OK = AND IF
            _STM-OWNER-TOUCH
        THEN
    THEN
    _STM-E-BODY @ IF _STM-INVALIDATE THEN
    _STM-AUTH-LOAD-RETURN ;

VARIABLE _STM-TERMINAL-ERROR
VARIABLE _STM-DECODE-STATUS
VARIABLE _STM-TERMINAL-STATE

: _STM-XIO-EXACT?  ( -- flag )
    _STM-CURRENT-INSTANCE @ DUP 0= IF DROP 0 EXIT THEN
    DUP CINST.ID @ SWAP CINST.GENERATION @
    _STM-REQUEST-GENERATION @ _STM-XIO-OP XIO-OP-MATCH? ;

: _STM-XIO-SUCCESS-EXACT?  ( -- flag )
    _STM-XIO-EXACT? 0= IF 0 EXIT THEN
    _STM-XIO-SERVICE @ DUP 0= IF DROP 0 EXIT THEN
    XIOS.RETAINED @ _STM-XIO-OP =
    _STM-XIO-OP XIOO.RESULT @ _STM-PUBLIC-PROVIDER @ = AND
    0= IF 0 EXIT THEN
    _STM-PUBLIC-PROVIDER @ SPUB-RESULT-VALID? ;

: _STM-LIVE-CONSUME-TERMINAL  ( -- )
    _STM-XIO-OP XIO-OP-VALID? 0= IF EXIT THEN
    _STM-XIO-OP XIOO.STATE @ DUP XIO-STATE-RESET =
    OVER XIO-STATE-ACTIVE = OR IF DROP EXIT THEN
    _STM-TERMINAL-STATE !
    _STM-XIO-OP XIOO.ERROR @ _STM-TERMINAL-ERROR !
    _STM-XIO-EXACT? 0= IF
        _STM-LIVE-FAILED _STM-LIVE-STATUS !
        XIO-S-STATE _STM-LIVE-ERROR !
        _STM-XIO-RESET-TERMINAL XIO-S-OK <> IF
            XIO-S-CALLBACK _STM-LIVE-ERROR !
        THEN
        _STM-OWNER-TOUCH _STM-INVALIDATE EXIT
    THEN
    _STM-TERMINAL-STATE @ XIO-STATE-SUCCEEDED =
    _STM-XIO-SUCCESS-EXACT? AND IF
        _STM-PUBLIC-PROVIDER @ SPUB-BODY@
        _STM-LOAD-FEED-JSON-CORE
        DUP _STM-DECODE-STATUS ! BFM-S-OK = IF
            _STM-FEED-AUTH-CLEAR
            _STM-SOURCE-PUBLIC _STM-FEED-SOURCE !
            _STM-LIVE-SUCCEEDED _STM-LIVE-STATUS !
            0 _STM-LIVE-ERROR !
        ELSE
            _STM-LIVE-FAILED _STM-LIVE-STATUS !
            _STM-DECODE-STATUS @ _STM-LIVE-ERROR !
        THEN
    ELSE
        _STM-LIVE-FAILED _STM-LIVE-STATUS !
        _STM-TERMINAL-ERROR @ ?DUP 0= IF XIO-S-STATE THEN
        _STM-LIVE-ERROR !
    THEN
    _STM-XIO-RESET-TERMINAL XIO-S-OK <> IF
        _STM-LIVE-FAILED _STM-LIVE-STATUS !
        XIO-S-CALLBACK _STM-LIVE-ERROR !
    THEN
    _STM-OWNER-TOUCH _STM-INVALIDATE ;

: STREAMS-INIT-CB  ( instance -- )
    _STM-ACTIVATE
    0 _STM-PANEL-RGN ! 0 _STM-PROMPT ! 0 _STM-PROMPT-RGN !
    0 _STM-BLUESKY-LIST ! 0 _STM-BLUESKY-RGN !
    0 _STM-THREAD-LIST ! 0 _STM-THREAD-RGN !
    0 _STM-SOURCES-LIST ! 0 _STM-SOURCES-RGN !
    0 _STM-DRAFTS-LIST ! 0 _STM-DRAFTS-RGN !
    0 _STM-EVENTS-LIST ! 0 _STM-EVENTS-RGN !
    _STM-PM-NONE _STM-PROMPT-MODE !
    _STM-V-TIMELINE _STM-VIEW !
    0 _STM-SELECTED ! _STM-THREAD-CLEAR
    0 _STM-SOURCE-SELECTED ! 0 _STM-EVENT-SELECTED !
    _STM-BURROW-INIT DROP
    _STM-SOURCE-PENDING-WIPE
    0 _STM-SEARCH-U ! 0 _STM-SEARCH-MATCH-N !
    _STM-HOME-BIND
    _STM-FEEDS-OPEN
    _STM-SITE-OPEN
    _STM-POSTS-OPEN
    0 _STM-FEED-READY ! BFM-S-MISSING _STM-FEED-STATUS !
    _STM-SOURCE-NONE _STM-FEED-SOURCE !
    _STM-FEED-AUTH-CLEAR
    _STM-FEED BFM-FEED-INIT
    _STM-LIVE-INIT
    _STM-FEEDS-ONLINE
    S" streams-body" UTUI-BY-ID _STM-E-BODY !
    S" sbar" UTUI-BY-ID _STM-E-SBAR !
    S" sbar-account" UTUI-BY-ID _STM-E-SBAR-ACCOUNT !
    S" sbar-view" UTUI-BY-ID _STM-E-SBAR-VIEW !
    S" sbar-state" UTUI-BY-ID _STM-E-SBAR-STATE !
    S" sbar-burrow" UTUI-BY-ID _STM-E-SBAR-BURROW !
    _STM-E-SBAR @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW DUP _STM-PROMPT-RGN !
        _STM-PROMPT-BUF _STM-PROMPT-CAP PRM-NEW DUP _STM-PROMPT !
        ['] _STM-PROMPT-SUBMIT OVER PRM-ON-SUBMIT
        ['] _STM-PROMPT-CANCEL OVER PRM-ON-CANCEL
        15 23 ROT PRM-COLORS!
    THEN
    _STM-E-BODY @ ?DUP IF
        UTUI-ELEM-RGN RGN-NEW _STM-PANEL-INIT
        _STM-PANEL _STM-E-BODY @ UTUI-WIDGET-SET
        _STM-E-BODY @ UTUI-FOCUS!
    THEN
    S" quit" ['] _STM-DO-QUIT UTUI-DO!
    S" timeline" ['] _STM-DO-TIMELINE UTUI-DO!
    S" bluesky" ['] _STM-DO-BLUESKY UTUI-DO!
    S" refresh-all" ['] _STM-DO-REFRESH-ALL UTUI-DO!
    S" sources" ['] _STM-DO-SOURCES UTUI-DO!
    S" burrows" ['] _STM-DO-BURROWS UTUI-DO!
    S" burrow-start" ['] _STM-DO-BURROW-START UTUI-DO!
    S" burrow-stop" ['] _STM-DO-BURROW-STOP UTUI-DO!
    S" source-add-feed" ['] _STM-DO-SOURCE-ADD UTUI-DO!
    S" source-on-open" ['] _STM-DO-SOURCE-ON-OPEN UTUI-DO!
    S" source-rename" ['] _STM-DO-SOURCE-RENAME UTUI-DO!
    S" source-refresh" ['] _STM-DO-SOURCE-REFRESH UTUI-DO!
    S" source-toggle" ['] _STM-DO-SOURCE-TOGGLE UTUI-DO!
    S" source-remove" ['] _STM-DO-SOURCE-REMOVE UTUI-DO!
    S" thread" ['] _STM-DO-THREAD UTUI-DO!
    S" search" ['] _STM-DO-SEARCH UTUI-DO!
    S" new-post" ['] _STM-DO-NEW-POST UTUI-DO!
    S" new-site-post" ['] _STM-DO-NEW-SITE-POST UTUI-DO!
    S" drafts" ['] _STM-DO-DRAFTS UTUI-DO!
    S" actor" ['] _STM-DO-ACTOR UTUI-DO!
    S" sign-in" ['] _STM-DO-SIGN-IN UTUI-DO!
    S" refresh" ['] _STM-DO-REFRESH UTUI-DO!
    S" about" ['] _STM-DO-ABOUT UTUI-DO!
    _STM-UPDATE-STATUS ;

: STREAMS-EVENT-CB  ( event instance -- consumed? )
    _STM-ACTIVATE
    _STM-PROMPT @ ?DUP IF
        DUP PRM-ACTIVE? IF WDG-HANDLE EXIT THEN DROP
    THEN
    \ Pointer input is the prompt's or UIDL's; the panel gets it through UIDL.
    DUP @ KEY-T-MOUSE = IF DROP 0 EXIT THEN
    _UTUI-MENU-OPEN @ IF DROP 0 EXIT THEN _STM-PANEL WDG-HANDLE ;

: STREAMS-PAINT-CB  ( instance -- )
    _STM-ACTIVATE
    _STM-PROMPT @ ?DUP 0= IF EXIT THEN
    DUP PRM-ACTIVE? 0= IF DROP EXIT THEN DROP
    _STM-E-SBAR @ ?DUP IF
        UTUI-ELEM-RGN _STM-PROMPT @ PRM-SET-BOUNDS
    THEN
    _STM-PROMPT @ WDG-DRAW ;
: STREAMS-TICK-CB  ( instance -- )
    _STM-ACTIVATE
    _STM-BURROW-TICK _STM-FEEDS-TICK _STM-POSTS-TICK
    _STM-LIVE-CONSUME-TERMINAL ;

: STREAMS-REQUEST-CLOSE-CB  ( reason instance -- decision )
    SWAP DROP _STM-ACTIVATE
    _STM-PROMPT @ ?DUP IF
        PRM-ACTIVE? IF
            S" Finish or cancel the Streams prompt before closing"
            2400 ASHELL-TOAST-WARNING APP-CLOSE-D-CANCEL EXIT
        THEN
    THEN
    _STM-BURROW-QUIESCE? 0= IF
        S" Burrow cleanup is still retained; close was cancelled"
        3000 ASHELL-TOAST-WARNING APP-CLOSE-D-CANCEL EXIT
    THEN
    _STM-FEEDS-QUIESCE? 0= IF
        S" A source's fetch is still cleaning up; close was cancelled"
        3000 ASHELL-TOAST-WARNING APP-CLOSE-D-CANCEL EXIT
    THEN
    _STM-POSTS-QUIESCE? 0= IF
        S" A post is going out; close Streams once it has"
        3000 ASHELL-TOAST-WARNING APP-CLOSE-D-CANCEL EXIT
    THEN
    APP-CLOSE-D-ALLOW ;

VARIABLE _STM-SHUTDOWN-LIVE-OK
VARIABLE _STM-SHUTDOWN-FEEDS-OK
VARIABLE _STM-SHUTDOWN-BURROW-OK

: STREAMS-SHUTDOWN-CB  ( instance -- )
    _STM-ACTIVATE
    _STM-SITE-CLOSE
    _STM-BURROW-RELEASE _STM-SHUTDOWN-BURROW-OK !
    _STM-SHUTDOWN-BURROW-OK @ 0= IF _STM-E-CLEANUP THROW THEN
    _STM-FEEDS-RELEASE _STM-SHUTDOWN-FEEDS-OK !
    _STM-LIVE-RELEASE _STM-SHUTDOWN-LIVE-OK !
    _STM-E-BODY @ ?DUP IF 0 SWAP UTUI-WIDGET-SET THEN
    _STM-PROMPT @ ?DUP IF DUP PRM-WIPE PRM-FREE THEN
    _STM-PROMPT-RGN @ ?DUP IF RGN-FREE THEN
    _STM-PANEL-FREE
    _STM-FEED BFM-FEED-FREE
    _STM-LOAD-SELECTED-URI BFM-URI-CAP 0 FILL
    0 _STM-LOAD-SELECTED-U ! 0 _STM-LOAD-SELECTED-I !
    _STM-SOURCE-PENDING-WIPE
    0 _STM-ROOT-MATCH-A ! 0 _STM-ROOT-MATCH-U !
    0 _STM-CV-THREAD-ROOT-A ! 0 _STM-CV-THREAD-ROOT-U !
    _STM-SHUTDOWN-BURROW-OK @ 0=
    _STM-SHUTDOWN-FEEDS-OK @ 0= OR
    _STM-SHUTDOWN-LIVE-OK @ 0= OR IF _STM-E-CLEANUP THROW THEN ;

\ ---------------------------------------------------------------------
\ Capability surface
\ ---------------------------------------------------------------------

\ Capability values are closed typed graphs.  Provider text never becomes a
\ line protocol, so embedded newlines and field-looking text remain data.
CREATE _STM-NULL-SCHEMA CS-SIZE ALLOT
CREATE _STM-BOOL-SCHEMA CS-SIZE ALLOT
CREATE _STM-COUNT-SCHEMA CS-SIZE ALLOT
CREATE _STM-REVISION-SCHEMA CS-SIZE ALLOT
CREATE _STM-META-SCHEMA CS-SIZE ALLOT
CREATE _STM-CID-SCHEMA CS-SIZE ALLOT
CREATE _STM-DID-SCHEMA CS-SIZE ALLOT
CREATE _STM-HANDLE-SCHEMA CS-SIZE ALLOT
CREATE _STM-DISPLAY-SCHEMA CS-SIZE ALLOT
CREATE _STM-TEXT-SCHEMA CS-SIZE ALLOT
CREATE _STM-DATETIME-SCHEMA CS-SIZE ALLOT
CREATE _STM-CURSOR-SCHEMA CS-SIZE ALLOT
CREATE _STM-QUERY-SCHEMA CS-SIZE ALLOT
CREATE _STM-ACTOR-SCHEMA CS-SIZE ALLOT
CREATE _STM-RESOURCE-SCHEMA CS-SIZE ALLOT
CREATE _STM-NULLABLE-META-SCHEMA CS-SIZE ALLOT
CREATE _STM-NULLABLE-RESOURCE-SCHEMA CS-SIZE ALLOT

CREATE _STM-AUTHOR-SCHEMA CS-SIZE ALLOT
CREATE _STM-AUTHOR-FIELDS 3 CS-FIELD-SIZE * ALLOT
CREATE _STM-COUNTS-SCHEMA CS-SIZE ALLOT
CREATE _STM-COUNTS-FIELDS 3 CS-FIELD-SIZE * ALLOT
CREATE _STM-REPLY-SCHEMA CS-SIZE ALLOT
CREATE _STM-REPLY-FIELDS 2 CS-FIELD-SIZE * ALLOT
CREATE _STM-ITEM-SCHEMA CS-SIZE ALLOT
CREATE _STM-ITEM-FIELDS 11 CS-FIELD-SIZE * ALLOT
CREATE _STM-RESOURCE-LIST-SCHEMA CS-SIZE ALLOT
CREATE _STM-FEED-SCHEMA CS-SIZE ALLOT
CREATE _STM-FEED-FIELDS 7 CS-FIELD-SIZE * ALLOT
CREATE _STM-THREAD-SCHEMA CS-SIZE ALLOT
CREATE _STM-THREAD-FIELDS 5 CS-FIELD-SIZE * ALLOT
CREATE _STM-SEARCH-SCHEMA CS-SIZE ALLOT
CREATE _STM-SEARCH-FIELDS 3 CS-FIELD-SIZE * ALLOT
\ A post a person sends: the destination, the exact version and its text;
\ the delivery Streams answers; and how a delivery goes.
CREATE _STM-SEND-SCHEMA CS-SIZE ALLOT
CREATE _STM-SEND-FIELDS 5 CS-FIELD-SIZE * ALLOT
CREATE _STM-DIGEST-SCHEMA CS-SIZE ALLOT
CREATE _STM-POST-TEXT-SCHEMA CS-SIZE ALLOT
CREATE _STM-SENT-SCHEMA CS-SIZE ALLOT
CREATE _STM-SENT-FIELDS CS-FIELD-SIZE ALLOT
CREATE _STM-DELIVERY-SCHEMA CS-SIZE ALLOT
CREATE _STM-DELIVERY-FIELDS CS-FIELD-SIZE 3 * ALLOT
CREATE _STM-REASON-SCHEMA CS-SIZE ALLOT
CREATE _STM-UNRESOLVED-SCHEMA CS-SIZE ALLOT
CREATE _STM-REFRESH-ACK-SCHEMA CS-SIZE ALLOT
CREATE _STM-REFRESH-ACK-FIELDS 4 CS-FIELD-SIZE * ALLOT
\ Text whose length the store or the feed sets, and any whole number.
CREATE _STM-ANY-TEXT-SCHEMA CS-SIZE ALLOT
CREATE _STM-INT-SCHEMA CS-SIZE ALLOT
\ Connectors and events: resource lists with as many as the store holds.
CREATE _STM-CONNECTOR-LIST-SCHEMA CS-SIZE ALLOT
CREATE _STM-CONNECTOR-SCHEMA CS-SIZE ALLOT
CREATE _STM-CONNECTOR-FIELDS 12 CS-FIELD-SIZE * ALLOT
CREATE _STM-CONFIGURE-SCHEMA CS-SIZE ALLOT
CREATE _STM-CONFIGURE-FIELDS 4 CS-FIELD-SIZE * ALLOT
CREATE _STM-SET-ENABLED-SCHEMA CS-SIZE ALLOT
CREATE _STM-SET-ENABLED-FIELDS 2 CS-FIELD-SIZE * ALLOT
CREATE _STM-EVENT-LIST-SCHEMA CS-SIZE ALLOT
CREATE _STM-EVENT-SCHEMA CS-SIZE ALLOT
CREATE _STM-EVENT-FIELDS-SCHEMA 9 CS-FIELD-SIZE * ALLOT
CREATE _STM-EVENT-SEARCH-SCHEMA CS-SIZE ALLOT
CREATE _STM-EVENT-SEARCH-FIELDS 3 CS-FIELD-SIZE * ALLOT
CREATE _STM-SOURCES-QUERY-SCHEMA CS-SIZE ALLOT
CREATE _STM-SOURCES-QUERY-FIELDS CS-FIELD-SIZE ALLOT
CREATE _STM-NULLABLE-SOURCES-SCHEMA CS-SIZE ALLOT
CREATE _STM-EVENT-REF-SCHEMA CS-SIZE ALLOT
CREATE _STM-EVENT-REF-FIELDS 2 CS-FIELD-SIZE * ALLOT
\ Delivery change feed (streams.delivery.query, change-feed.f).
CREATE _STM-DELIV-URI-SCHEMA CS-SIZE ALLOT
CREATE _STM-DELIV-Q-IN-SCHEMA CS-SIZE ALLOT
CREATE _STM-DELIV-Q-IN-FIELDS CFEED-INPUT-N 1+ CS-FIELD-SIZE * ALLOT
CREATE _STM-DELIV-CHANGE-SCHEMA CS-SIZE ALLOT
CREATE _STM-DELIV-CHANGE-FIELDS CFEED-CHANGE-N 3 + CS-FIELD-SIZE * ALLOT
CREATE _STM-DELIV-Q-LIST-SCHEMA CS-SIZE ALLOT
CREATE _STM-DELIV-Q-OUT-SCHEMA CS-SIZE ALLOT
CREATE _STM-DELIV-Q-OUT-FIELDS CFEED-ANSWER-N CS-FIELD-SIZE * ALLOT

_STM-BURROW-BUILD? [IF] 21 [ELSE] 17 [THEN]
CONSTANT _STM-CAP-COUNT
CREATE STREAMS-CAPS _STM-CAP-COUNT CAP-DESC * ALLOT
: STREAMS-CAP-SELECTION STREAMS-CAPS ;
: STREAMS-CAP-ITEM STREAMS-CAPS CAP-DESC + ;
: STREAMS-CAP-THREAD STREAMS-CAPS CAP-DESC 2 * + ;
: STREAMS-CAP-FEED STREAMS-CAPS CAP-DESC 3 * + ;
: STREAMS-CAP-SEARCH STREAMS-CAPS CAP-DESC 4 * + ;
: STREAMS-CAP-DESTINATION-SEND STREAMS-CAPS CAP-DESC 5 * + ;
: STREAMS-CAP-DELIVERY-READ STREAMS-CAPS CAP-DESC 6 * + ;
: STREAMS-CAP-FEED-REFRESH STREAMS-CAPS CAP-DESC 7 * + ;
: STREAMS-CAP-CONNECTOR-QUERY STREAMS-CAPS CAP-DESC 8 * + ;
: STREAMS-CAP-CONNECTOR-READ STREAMS-CAPS CAP-DESC 9 * + ;
: STREAMS-CAP-CONNECTOR-CONFIGURE STREAMS-CAPS CAP-DESC 10 * + ;
: STREAMS-CAP-CONNECTOR-SET-ENABLED STREAMS-CAPS CAP-DESC 11 * + ;
: STREAMS-CAP-CONNECTOR-REFRESH STREAMS-CAPS CAP-DESC 12 * + ;
: STREAMS-CAP-EVENT-QUERY STREAMS-CAPS CAP-DESC 13 * + ;
: STREAMS-CAP-EVENT-READ STREAMS-CAPS CAP-DESC 14 * + ;
: STREAMS-CAP-EVENT-SEARCH STREAMS-CAPS CAP-DESC 15 * + ;
: STREAMS-CAP-DELIVERY-QUERY STREAMS-CAPS CAP-DESC 16 * + ;
_STM-BURROW-BUILD? [IF]
: STREAMS-CAP-BURROW-CREATE STREAMS-CAPS CAP-DESC 17 * + ;
: STREAMS-CAP-BURROW-STATUS STREAMS-CAPS CAP-DESC 18 * + ;
: STREAMS-CAP-BURROW-START STREAMS-CAPS CAP-DESC 19 * + ;
: STREAMS-CAP-BURROW-STOP STREAMS-CAPS CAP-DESC 20 * + ;
[THEN]

\ The intents Streams declares by its owner: a send to its destination,
\ and a read of how a delivery goes.
2 CONSTANT STREAMS-INTENT-COUNT
CREATE _STREAMS-INTENTS-RAW CINT-DESC-SIZE STREAMS-INTENT-COUNT * 7 + ALLOT
: STREAMS-INTENTS  ( -- intents ) _STREAMS-INTENTS-RAW 7 + -8 AND ;
: STREAMS-INTENT  ( index -- intent ) CINT-DESC-SIZE * STREAMS-INTENTS + ;

VARIABLE _STM-CAP-REQ
VARIABLE _STM-CAP-ARGS
VARIABLE _STM-CAP-A
VARIABLE _STM-CAP-U
VARIABLE _STM-CAP-I
VARIABLE _STM-CAP-EXPECTED

\ Transactional result construction.  Any allocation failure is remembered;
\ the outer value is then recursively freed rather than exposing a partial map.
VARIABLE _STM-CV-IOR
VARIABLE _STM-CV-INDEX
VARIABLE _STM-CV-DEST
VARIABLE _STM-CV-ITEM
VARIABLE _STM-CV-CHILD
VARIABLE _STM-CV-NEST
VARIABLE _STM-CV-LIST
VARIABLE _STM-CV-COUNT
VARIABLE _STM-CV-POS

: _STM-CV-BEGIN  ( -- ) 0 _STM-CV-IOR ! ;
: _STM-CV-FAIL!  ( ior -- )
    _STM-CV-IOR @ IF DROP ELSE _STM-CV-IOR ! THEN ;
: _STM-CV-MAP!  ( count value -- )
    _STM-CV-IOR @ IF 2DROP EXIT THEN
    CV-MAP! ?DUP IF _STM-CV-FAIL! THEN ;
: _STM-CV-LIST!  ( count value -- )
    _STM-CV-IOR @ IF 2DROP EXIT THEN
    CV-LIST! ?DUP IF _STM-CV-FAIL! THEN ;
: _STM-CV-SLOT  ( key-a key-u index map -- child | 0 )
    _STM-CV-IOR @ IF 2DROP 2DROP 0 EXIT THEN
    CV-MAP-SLOT! DUP IF
        _STM-CV-FAIL! DROP 0
    ELSE
        DROP
    THEN ;
: _STM-CV-STRING!  ( addr len value -- )
    _STM-CV-IOR @ IF 2DROP DROP EXIT THEN
    CV-STRING! ?DUP IF _STM-CV-FAIL! THEN ;
: _STM-CV-RESOURCE!  ( addr len value -- )
    _STM-CV-IOR @ IF 2DROP DROP EXIT THEN
    CV-RESOURCE! ?DUP IF _STM-CV-FAIL! THEN ;
: _STM-CV-INT!  ( n value -- )
    _STM-CV-IOR @ IF 2DROP EXIT THEN CV-INT! ;
: _STM-CV-BOOL!  ( flag value -- )
    _STM-CV-IOR @ IF 2DROP EXIT THEN CV-BOOL! ;
: _STM-CV-NULL!  ( value -- )
    _STM-CV-IOR @ IF DROP EXIT THEN CV-NULL! ;
: _STM-CV-FINISH  ( value -- status )
    _STM-CV-IOR @ IF CV-FREE CBUS-S-FAILED ELSE DROP CBUS-S-OK THEN ;

\ A connector or an event as a resource: an id at a revision.
: _STM-CV-RREF!  ( id revision value -- )
    _STM-CV-IOR @ IF 2DROP DROP EXIT THEN
    >R _STM-CAP-RREF RREF-INIT
    _STM-CAP-RREF RREF.REVISION ! _STM-CAP-RREF RREF.ID RID-COPY
    _STM-CAP-RREF R> IRES-RREF! ?DUP IF _STM-CV-FAIL! THEN ;

\ SOURCE's resource: its connector id at its revision.
: _STM-CV-CONNECTOR-RESOURCE!  ( source value -- )
    >R DUP FSRC-ID SWAP FSRC-REVISION R> _STM-CV-RREF! ;

\ An event's identity: the SHA3-256 of its source's connector id and its
\ item's identity, so two sources that list one item give two events.
CREATE _STM-EVENT-KEY RID-SIZE 2 * ALLOT
CREATE _STM-EVENT-HASH RID-SIZE ALLOT

: _STM-EVENT-ID!  ( source item destination -- )
    >R
    FEEDC-ITEM.IDENTITY _STM-EVENT-KEY RID-SIZE + RID-SIZE MOVE
    FSRC-ID _STM-EVENT-KEY RID-SIZE MOVE
    _STM-EVENT-KEY RID-SIZE 2 * R> SHA3-256-HASH ;

\ Event K's resource: its identity at its source's content refresh, so a
\ later content refresh makes the reference stale.
: _STM-CV-EVENT-RESOURCE!  ( k value -- )
    >R _STM-EVENT OVER 0= IF
        2DROP R> DROP IRES-S-INVALID _STM-CV-FAIL! EXIT
    THEN
    OVER SWAP _STM-EVENT-HASH _STM-EVENT-ID!
    _STM-EVENT-HASH SWAP FSRC.ORDER @ R> _STM-CV-RREF! ;

\ Event K's reference, as the event capabilities give and take one: a
\ map of the event's resource and its source's connector resource, so a
\ caller, and a Practice's scope, can tell which source the event came
\ from.
VARIABLE _STM-CV-REF
VARIABLE _STM-CV-REF-K
: _STM-CV-EVENT-REF!  ( k value -- )
    _STM-CV-REF ! _STM-CV-REF-K !
    2 _STM-CV-REF @ _STM-CV-MAP!
    _STM-CV-REF-K @ S" resource" 0 _STM-CV-REF @ _STM-CV-SLOT _STM-CV-EVENT-RESOURCE!
    _STM-CV-REF-K @ _STM-EVENT DROP DUP 0= IF
        DROP IRES-S-INVALID _STM-CV-FAIL! EXIT
    THEN
    S" source" 1 _STM-CV-REF @ _STM-CV-SLOT _STM-CV-CONNECTOR-RESOURCE! ;

\ The sources a query names, a list of connector resources, or 0 when it
\ names every source.  A handler sets it for the one query it answers.
VARIABLE _STM-CAP-SOURCES
VARIABLE _STM-CAP-SRC-ID

\ Whether the query names source INDEX.
: _STM-CAP-SOURCE?  ( index -- flag )
    _STM-CAP-SOURCES @ 0= IF DROP -1 EXIT THEN
    DUP 0< IF DROP 0 EXIT THEN
    _STM-FEEDS FEEDSRC-SOURCE DUP 0= IF EXIT THEN
    FSRC-ID _STM-CAP-SRC-ID !
    _STM-CAP-SOURCES @ CV-LEN@ 0 ?DO
        I _STM-CAP-SOURCES @ CV-LIST-NTH _STM-CAP-RREF IRES-RREF@ IRES-S-OK = IF
            _STM-CAP-RREF RREF.ID _STM-CAP-SRC-ID @ RID= IF -1 UNLOOP EXIT THEN
        THEN
    LOOP
    0 ;

\ What a source is doing: refreshing, queued, or idle.
: _STM-SOURCE-STATE$  ( index -- addr len )
    DUP _STM-FEEDS FEEDSRC-ACTIVE@ = IF DROP S" refreshing" EXIT THEN
    _STM-FEEDS FEEDSRC-SOURCE FSRC-PENDING? IF S" queued" ELSE S" idle" THEN ;

\ A refresh's outcome by name.
: _STM-OUTCOME$  ( outcome -- addr len )
    CASE
        FEEDC-O-NONE OF S" none" ENDOF
        FEEDC-O-CONTENT OF S" content" ENDOF
        FEEDC-O-NOT-MODIFIED OF S" not-modified" ENDOF
        FEEDC-O-HTTP OF S" fetch" ENDOF
        FEEDC-O-MEDIA OF S" media" ENDOF
        FEEDC-O-DECODE OF S" decode" ENDOF
        FEEDC-O-CAPACITY OF S" capacity" ENDOF
        FEEDC-O-STORE OF S" store" ENDOF
        FEEDC-O-MEMORY OF S" memory" ENDOF
        FEEDSRC-O-START OF S" start" ENDOF
        S" unknown" ROT
    ENDCASE ;

\ An item's mark by name.
: _STM-MARK-NAME$  ( mark -- addr len )
    DUP FEEDC-MARK-NEW = IF DROP S" new" EXIT THEN
    FEEDC-MARK-CHANGED = IF S" changed" ELSE S" seen" THEN ;

\ A connector's view: the source's fields, or what they will be once a
\ change commits, so that a change's result is built and checked before
\ the store commits and needs nothing after.  The view holds no URL: an
\ Observe reader learns a source's label, never its endpoint.
CREATE _STM-CVV-ID RID-SIZE ALLOT
VARIABLE _STM-CVV-REVISION
VARIABLE _STM-CVV-LABEL-A
VARIABLE _STM-CVV-LABEL-U
VARIABLE _STM-CVV-ENABLED
VARIABLE _STM-CVV-ON-OPEN
VARIABLE _STM-CVV-STATE-A
VARIABLE _STM-CVV-STATE-U
VARIABLE _STM-CVV-OUTCOME
VARIABLE _STM-CVV-DETAIL
VARIABLE _STM-CVV-REFRESHED
VARIABLE _STM-CVV-COUNT
VARIABLE _STM-CVV-TITLE-A
VARIABLE _STM-CVV-TITLE-U

: _STM-CVV-FROM  ( index -- )
    DUP _STM-SOURCE-STATE$ _STM-CVV-STATE-U ! _STM-CVV-STATE-A !
    _STM-FEEDS FEEDSRC-SOURCE >R
    R@ FSRC-ID _STM-CVV-ID RID-COPY
    R@ FSRC-REVISION _STM-CVV-REVISION !
    R@ FSRC-LABEL$ _STM-CVV-LABEL-U ! _STM-CVV-LABEL-A !
    R@ FSRC-ENABLED? _STM-CVV-ENABLED !
    R@ FSRC-REFRESH-ON-OPEN? _STM-CVV-ON-OPEN !
    R@ FSRC.LAST-OUTCOME @ _STM-CVV-OUTCOME !
    R@ FSRC.LAST-DETAIL @ _STM-CVV-DETAIL !
    R@ FSRC.COMMITTED-MS @ _STM-CVV-REFRESHED !
    R@ FSRC.ITEM-COUNT @ _STM-CVV-COUNT !
    R> FSRC-TITLE$ _STM-CVV-TITLE-U ! _STM-CVV-TITLE-A ! ;

\ The view of a new connector ID with LABEL, refreshing on open when ON-OPEN?.
: _STM-CVV-NEW  ( id label-a label-u on-open? -- )
    _STM-CVV-ON-OPEN ! _STM-CVV-LABEL-U ! _STM-CVV-LABEL-A !
    _STM-CVV-ID RID-COPY
    1 _STM-CVV-REVISION ! -1 _STM-CVV-ENABLED !
    S" idle" _STM-CVV-STATE-U ! _STM-CVV-STATE-A !
    FEEDC-O-NONE _STM-CVV-OUTCOME ! 0 _STM-CVV-DETAIL !
    0 _STM-CVV-REFRESHED ! 0 _STM-CVV-COUNT !
    0 _STM-CVV-TITLE-A ! 0 _STM-CVV-TITLE-U ! ;

: _STM-CV-TEXT-FIELD!  ( addr len key-a key-u index map -- )
    _STM-CV-SLOT _STM-CV-STRING! ;

: _STM-CV-CONNECTOR-VIEW!  ( value -- )
    _STM-CV-DEST !
    12 _STM-CV-DEST @ _STM-CV-MAP!
    _STM-CVV-ID _STM-CVV-REVISION @
        S" resource" 0 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-RREF!
    _STM-CVV-REVISION @
        S" revision" 1 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-INT!
    _STM-CVV-LABEL-A @ _STM-CVV-LABEL-U @
        S" label" 2 _STM-CV-DEST @ _STM-CV-TEXT-FIELD!
    S" feed" S" kind" 3 _STM-CV-DEST @ _STM-CV-TEXT-FIELD!
    _STM-CVV-ENABLED @
        S" enabled" 4 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-BOOL!
    _STM-CVV-ON-OPEN @
        S" refresh_on_open" 5 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-BOOL!
    _STM-CVV-STATE-A @ _STM-CVV-STATE-U @
        S" state" 6 _STM-CV-DEST @ _STM-CV-TEXT-FIELD!
    _STM-CVV-OUTCOME @ _STM-OUTCOME$
        S" last_outcome" 7 _STM-CV-DEST @ _STM-CV-TEXT-FIELD!
    _STM-CVV-DETAIL @
        S" last_detail" 8 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-INT!
    _STM-CVV-REFRESHED @
        S" refreshed_at_ms" 9 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-INT!
    _STM-CVV-COUNT @
        S" item_count" 10 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-INT!
    _STM-CVV-TITLE-A @ _STM-CVV-TITLE-U @
        S" latest_title" 11 _STM-CV-DEST @ _STM-CV-TEXT-FIELD! ;

\ The connector resources of the sources the query names, in the
\ store's order.
: _STM-CV-CONNECTOR-QUERY!  ( value -- )
    _STM-CV-LIST !
    0 _STM-CV-COUNT !
    _STM-SOURCE-COUNT 0 ?DO I _STM-CAP-SOURCE? IF 1 _STM-CV-COUNT +! THEN LOOP
    _STM-CV-COUNT @ _STM-CV-LIST @ _STM-CV-LIST!
    0 _STM-CV-POS !
    _STM-SOURCE-COUNT 0 ?DO
        _STM-CV-IOR @ IF LEAVE THEN
        I _STM-CAP-SOURCE? IF
            I _STM-FEEDS FEEDSRC-SOURCE
                _STM-CV-POS @ _STM-CV-LIST @ CV-LIST-NTH _STM-CV-CONNECTOR-RESOURCE!
            1 _STM-CV-POS +!
        THEN
    LOOP ;

VARIABLE _STM-CV-EV-SOURCE
VARIABLE _STM-CV-EV-ITEM

: _STM-CV-EVENT!  ( k value -- )
    _STM-CV-DEST ! DUP _STM-CV-INDEX !
    _STM-EVENT _STM-CV-EV-ITEM ! _STM-CV-EV-SOURCE !
    9 _STM-CV-DEST @ _STM-CV-MAP!
    _STM-CV-INDEX @
        S" resource" 0 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-EVENT-RESOURCE!
    _STM-CV-EV-SOURCE @
        S" source" 1 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-CONNECTOR-RESOURCE!
    _STM-CV-EV-SOURCE @ FSRC-LABEL$
        S" source_label" 2 _STM-CV-DEST @ _STM-CV-TEXT-FIELD!
    _STM-CV-EV-ITEM @ FEEDC-ITEM.MARK @ _STM-MARK-NAME$
        S" mark" 3 _STM-CV-DEST @ _STM-CV-TEXT-FIELD!
    _STM-CV-EV-ITEM @ FEEDC-ITEM.TITLE$
        S" title" 4 _STM-CV-DEST @ _STM-CV-TEXT-FIELD!
    _STM-CV-EV-ITEM @ FEEDC-ITEM.LINK$
        S" link" 5 _STM-CV-DEST @ _STM-CV-TEXT-FIELD!
    _STM-CV-EV-ITEM @ FEEDC-ITEM.TIME$
        S" published" 6 _STM-CV-DEST @ _STM-CV-TEXT-FIELD!
    _STM-CV-EV-ITEM @ FEEDC-ITEM.FIRST-MS @
        S" first_listed_ms" 7 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-INT!
    _STM-CV-EV-ITEM @ FEEDC-ITEM.BODY$
        S" body" 8 _STM-CV-DEST @ _STM-CV-TEXT-FIELD! ;

\ The references of the events of the sources the query names, newest
\ first.
: _STM-CV-EVENT-QUERY!  ( value -- )
    _STM-CV-LIST !
    0 _STM-CV-COUNT !
    _STM-EVENT-COUNT 0 ?DO
        I _STM-FEEDS FEEDSRC-EVENT DROP _STM-CAP-SOURCE? IF 1 _STM-CV-COUNT +! THEN
    LOOP
    _STM-CV-COUNT @ _STM-CV-LIST @ _STM-CV-LIST!
    0 _STM-CV-POS !
    _STM-EVENT-COUNT 0 ?DO
        _STM-CV-IOR @ IF LEAVE THEN
        I _STM-FEEDS FEEDSRC-EVENT DROP _STM-CAP-SOURCE? IF
            I _STM-CV-POS @ _STM-CV-LIST @ CV-LIST-NTH _STM-CV-EVENT-REF!
            1 _STM-CV-POS +!
        THEN
    LOOP ;

VARIABLE _STM-ES-N

: _STM-CV-EVENT-SEARCH!  ( query-a query-u value -- )
    _STM-CV-DEST ! _STM-QU ! _STM-QA !
    0 _STM-ES-N !
    _STM-EVENT-COUNT 0 ?DO
        I _STM-QA @ _STM-QU @ _STM-EVENT-MATCH? IF 1 _STM-ES-N +! THEN
    LOOP
    3 _STM-CV-DEST @ _STM-CV-MAP!
    _STM-QA @ _STM-QU @ S" query" 0 _STM-CV-DEST @ _STM-CV-TEXT-FIELD!
    S" latest-refresh" S" scope" 1 _STM-CV-DEST @ _STM-CV-TEXT-FIELD!
    S" items" 2 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-LIST !
    _STM-ES-N @ _STM-CV-LIST @ _STM-CV-LIST!
    0 _STM-CV-POS !
    _STM-EVENT-COUNT 0 ?DO
        _STM-CV-IOR @ IF LEAVE THEN
        I _STM-QA @ _STM-QU @ _STM-EVENT-MATCH? IF
            I _STM-CV-POS @ _STM-CV-LIST @ CV-LIST-NTH _STM-CV-EVENT-REF!
            1 _STM-CV-POS +!
        THEN
    LOOP ;

\ A connector's result is built and checked away from the caller's, so a
\ change that the store then refuses exposes nothing, and one it commits
\ needs no allocation after.
CREATE _STM-CAP-RESULT-CANDIDATE CV-SIZE ALLOT
_STM-CAP-RESULT-CANDIDATE CV-INIT

: _STM-CAP-RESULT-DISCARD  ( -- )
    _STM-CAP-RESULT-CANDIDATE CV-FREE ;

: _STM-CAP-RESULT-BUILD  ( -- status )
    _STM-CAP-RESULT-DISCARD
    _STM-CV-BEGIN
    _STM-CAP-RESULT-CANDIDATE _STM-CV-CONNECTOR-VIEW!
    _STM-CAP-RESULT-CANDIDATE _STM-CV-FINISH ?DUP IF EXIT THEN
    _STM-CAP-RESULT-CANDIDATE _STM-CONNECTOR-SCHEMA
        CS-VALIDATE-DEEP ?DUP IF
        DROP _STM-CAP-RESULT-DISCARD CBUS-S-FAILED EXIT
    THEN
    CBUS-S-OK ;

: _STM-CAP-RESULT-PUBLISH  ( result -- )
    DUP CV-FREE
    _STM-CAP-RESULT-CANDIDATE SWAP CV-SIZE CMOVE
    _STM-CAP-RESULT-CANDIDATE CV-INIT ;

: _STM-CV-ITEM!  ( index value -- )
    _STM-CV-IOR @ IF 2DROP EXIT THEN
    _STM-CV-DEST ! _STM-CV-INDEX !
    _STM-CV-INDEX @ _STM-ITEM DUP 0= IF
        DROP CV-E-RANGE _STM-CV-FAIL! EXIT
    THEN _STM-CV-ITEM !
    11 _STM-CV-DEST @ _STM-CV-MAP!

    S" resource" 0 _STM-CV-DEST @ _STM-CV-SLOT
        _STM-CV-CHILD !
    _STM-CV-ITEM @ BFM.ITEM.URI _STM-CV-CHILD @ _STM-CV-RESOURCE!
    S" provider" 1 _STM-CV-DEST @ _STM-CV-SLOT
        S" bluesky" ROT _STM-CV-STRING!
    S" provenance" 2 _STM-CV-DEST @ _STM-CV-SLOT
        _STM-FEED-PROVENANCE$ ROT _STM-CV-STRING!
    S" cid" 3 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-CHILD !
    _STM-CV-ITEM @ BFM.ITEM.CID _STM-CV-CHILD @ _STM-CV-STRING!

    S" author" 4 _STM-CV-DEST @ _STM-CV-SLOT DUP _STM-CV-CHILD !
    3 SWAP _STM-CV-MAP!
    S" did" 0 _STM-CV-CHILD @ _STM-CV-SLOT _STM-CV-NEST !
    _STM-CV-ITEM @ BFM.ITEM.DID _STM-CV-NEST @ _STM-CV-STRING!
    S" handle" 1 _STM-CV-CHILD @ _STM-CV-SLOT _STM-CV-NEST !
    _STM-CV-ITEM @ BFM.ITEM.HANDLE _STM-CV-NEST @ _STM-CV-STRING!
    S" display_name" 2 _STM-CV-CHILD @ _STM-CV-SLOT _STM-CV-NEST !
    _STM-CV-ITEM @ BFM.ITEM.DISPLAY _STM-CV-NEST @ _STM-CV-STRING!

    S" text" 5 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-CHILD !
    _STM-CV-ITEM @ BFM.ITEM.TEXT _STM-CV-CHILD @ _STM-CV-STRING!
    S" created_at" 6 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-CHILD !
    _STM-CV-ITEM @ BFM.ITEM.CREATED _STM-CV-CHILD @ _STM-CV-STRING!
    S" indexed_at" 7 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-CHILD !
    _STM-CV-ITEM @ BFM.ITEM.INDEXED _STM-CV-CHILD @ _STM-CV-STRING!

    S" counts" 8 _STM-CV-DEST @ _STM-CV-SLOT DUP _STM-CV-CHILD !
    3 SWAP _STM-CV-MAP!
    S" likes" 0 _STM-CV-CHILD @ _STM-CV-SLOT _STM-CV-NEST !
    _STM-CV-ITEM @ BFM.ITEM.LIKES @ _STM-CV-NEST @ _STM-CV-INT!
    S" reposts" 1 _STM-CV-CHILD @ _STM-CV-SLOT _STM-CV-NEST !
    _STM-CV-ITEM @ BFM.ITEM.REPOSTS @ _STM-CV-NEST @ _STM-CV-INT!
    S" replies" 2 _STM-CV-CHILD @ _STM-CV-SLOT _STM-CV-NEST !
    _STM-CV-ITEM @ BFM.ITEM.REPLIES @ _STM-CV-NEST @ _STM-CV-INT!

    S" reply" 9 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-CHILD !
    _STM-CV-ITEM @ BFM.ITEM.FLAGS @ BFM-F-REPLY AND IF
        2 _STM-CV-CHILD @ _STM-CV-MAP!
        S" root" 0 _STM-CV-CHILD @ _STM-CV-SLOT _STM-CV-NEST !
        _STM-CV-ITEM @ BFM.ITEM.ROOT-URI
            _STM-CV-NEST @ _STM-CV-RESOURCE!
        S" parent" 1 _STM-CV-CHILD @ _STM-CV-SLOT _STM-CV-NEST !
        _STM-CV-ITEM @ BFM.ITEM.PARENT-URI
            _STM-CV-NEST @ _STM-CV-RESOURCE!
    ELSE
        _STM-CV-CHILD @ _STM-CV-NULL!
    THEN

    S" reason" 10 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-CHILD !
    _STM-CV-ITEM @ BFM.ITEM.FLAGS @ BFM-F-PIN AND IF
        S" pin"
    ELSE
        _STM-CV-ITEM @ BFM.ITEM.FLAGS @ BFM-F-REPOST AND IF
            S" repost"
        ELSE
            S" none"
        THEN
    THEN
    _STM-CV-CHILD @ _STM-CV-STRING! ;

: _STM-CV-FEED-STATE  ( -- addr len )
    _STM-LIVE-STATUS @ _STM-LIVE-ACTIVE = IF
        S" refreshing" EXIT
    THEN
    _STM-FEED-READY @ IF
        _STM-FEED-STATUS @ BFM-S-OK <> IF
            S" retained-after-decode-error" EXIT
        THEN
        _STM-LIVE-STATUS @ _STM-LIVE-FAILED = IF
            S" retained-after-refresh-error" EXIT
        THEN
        _STM-FEED-SOURCE @ _STM-SOURCE-PUBLIC = IF
            S" public-retained" EXIT
        THEN
        _STM-FEED-SOURCE @ _STM-SOURCE-AUTHENTICATED = IF
            S" authenticated-retained" EXIT
        THEN
        _STM-FEED-SOURCE @ _STM-SOURCE-INJECTED = IF
            S" injected-retained" EXIT
        THEN
        S" retained" EXIT
    THEN
    S" unavailable" ;

: _STM-CV-FEED!  ( value -- )
    _STM-CV-DEST ! 7 _STM-CV-DEST @ _STM-CV-MAP!
    S" resource" 0 _STM-CV-DEST @ _STM-CV-SLOT
        S" streams:feed:home" ROT _STM-CV-RESOURCE!
    S" provider" 1 _STM-CV-DEST @ _STM-CV-SLOT
        S" bluesky" ROT _STM-CV-STRING!
    S" provenance" 2 _STM-CV-DEST @ _STM-CV-SLOT
        _STM-FEED-PROVENANCE$ ROT _STM-CV-STRING!
    S" state" 3 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-CHILD !
    _STM-CV-FEED-STATE _STM-CV-CHILD @ _STM-CV-STRING!
    S" cursor" 4 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-CHILD !
    _STM-FEED-READY @ _STM-FEED BFM.FEED.CURSOR-U @ 0> AND IF
        _STM-FEED BFM.FEED.CURSOR
            _STM-FEED BFM.FEED.CURSOR-U @
            _STM-CV-CHILD @ _STM-CV-STRING!
    ELSE
        _STM-CV-CHILD @ _STM-CV-NULL!
    THEN
    S" items" 5 _STM-CV-DEST @ _STM-CV-SLOT DUP _STM-CV-LIST !
    _STM-ITEM-COUNT SWAP _STM-CV-LIST!
    _STM-ITEM-COUNT 0 ?DO
        _STM-CV-IOR @ IF LEAVE THEN
        I _STM-URI I _STM-CV-LIST @ CV-LIST-NTH _STM-CV-RESOURCE!
    LOOP
    S" request_generation" 6 _STM-CV-DEST @ _STM-CV-SLOT
        _STM-REQUEST-GENERATION @ SWAP _STM-CV-INT! ;

VARIABLE _STM-CV-REFRESH-A
VARIABLE _STM-CV-REFRESH-U
VARIABLE _STM-CV-REFRESH-GENERATION

: _STM-CV-REFRESH-ACK!  ( actor-a actor-u generation value -- )
    _STM-CV-DEST ! _STM-CV-REFRESH-GENERATION !
    _STM-CV-REFRESH-U ! _STM-CV-REFRESH-A !
    4 _STM-CV-DEST @ _STM-CV-MAP!
    S" actor" 0 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-CHILD !
    _STM-CV-REFRESH-A @ _STM-CV-REFRESH-U @
        _STM-CV-CHILD @ _STM-CV-STRING!
    S" accepted" 1 _STM-CV-DEST @ _STM-CV-SLOT
        -1 SWAP _STM-CV-BOOL!
    S" request_generation" 2 _STM-CV-DEST @ _STM-CV-SLOT
        _STM-CV-REFRESH-GENERATION @ SWAP _STM-CV-INT!
    S" state" 3 _STM-CV-DEST @ _STM-CV-SLOT
        S" started" ROT _STM-CV-STRING! ;

CREATE _STM-REFRESH-RESULT-CANDIDATE CV-SIZE ALLOT
_STM-REFRESH-RESULT-CANDIDATE CV-INIT
VARIABLE _STM-REFRESH-RESULT-DEST

: _STM-REFRESH-RESULT-DISCARD  ( -- )
    _STM-REFRESH-RESULT-CANDIDATE CV-FREE ;

: _STM-REFRESH-RESULT-BUILD  ( actor-a actor-u generation -- status )
    _STM-REFRESH-RESULT-DISCARD
    _STM-CV-BEGIN
    _STM-REFRESH-RESULT-CANDIDATE _STM-CV-REFRESH-ACK!
    _STM-REFRESH-RESULT-CANDIDATE _STM-CV-FINISH ?DUP IF EXIT THEN
    _STM-REFRESH-RESULT-CANDIDATE _STM-REFRESH-ACK-SCHEMA
        CS-VALIDATE-DEEP ?DUP IF
        DROP _STM-REFRESH-RESULT-DISCARD CBUS-S-FAILED EXIT
    THEN
    CBUS-S-OK ;

: _STM-REFRESH-RESULT-PUBLISH  ( result -- )
    _STM-REFRESH-RESULT-DEST !
    _STM-REFRESH-RESULT-DEST @ CV-FREE
    _STM-REFRESH-RESULT-CANDIDATE
        _STM-REFRESH-RESULT-DEST @ CV-SIZE CMOVE
    _STM-REFRESH-RESULT-CANDIDATE CV-INIT ;

: _STM-CV-THREAD-SET-ROOT  ( index -- )
    _STM-ROOT-URI
    _STM-CV-THREAD-ROOT-U ! _STM-CV-THREAD-ROOT-A ! ;

: _STM-CV-THREAD-MEMBER?  ( index -- flag )
    _STM-CV-THREAD-ROOT-A @ _STM-CV-THREAD-ROOT-U @
    _STM-ROOT-MEMBER? ;

: _STM-RELATED-COUNT  ( -- count )
    0 _STM-CV-COUNT !
    _STM-ITEM-COUNT 0 ?DO
        I _STM-CV-THREAD-MEMBER? IF 1 _STM-CV-COUNT +! THEN
    LOOP
    _STM-CV-COUNT @ ;

: _STM-CV-THREAD!  ( focus-index value -- )
    _STM-CV-DEST ! DUP _STM-CV-INDEX ! _STM-CV-THREAD-SET-ROOT
    5 _STM-CV-DEST @ _STM-CV-MAP!
    S" focus" 0 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-CHILD !
    _STM-CV-INDEX @ _STM-URI _STM-CV-CHILD @ _STM-CV-RESOURCE!
    S" root" 1 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-CHILD !
    _STM-CV-THREAD-ROOT-A @ _STM-CV-THREAD-ROOT-U @
        _STM-CV-CHILD @ _STM-CV-RESOURCE!
    S" complete" 2 _STM-CV-DEST @ _STM-CV-SLOT
        0 SWAP _STM-CV-BOOL!
    S" provenance" 3 _STM-CV-DEST @ _STM-CV-SLOT
        _STM-FEED-PROVENANCE$ ROT _STM-CV-STRING!
    S" items" 4 _STM-CV-DEST @ _STM-CV-SLOT DUP _STM-CV-LIST !
    _STM-RELATED-COUNT SWAP _STM-CV-LIST!
    0 _STM-CV-POS !
    _STM-ITEM-COUNT 0 ?DO
        _STM-CV-IOR @ IF LEAVE THEN
        I _STM-CV-THREAD-MEMBER? IF
            I _STM-URI _STM-CV-POS @ _STM-CV-LIST @ CV-LIST-NTH
                _STM-CV-RESOURCE!
            1 _STM-CV-POS +!
        THEN
    LOOP ;

: _STM-SEARCH-COUNT  ( -- count )
    0 _STM-CV-COUNT !
    _STM-ITEM-COUNT 0 ?DO
        I _STM-QA @ _STM-QU @ _STM-MATCH? IF 1 _STM-CV-COUNT +! THEN
    LOOP
    _STM-CV-COUNT @ ;

: _STM-CV-SEARCH!  ( query-a query-u value -- )
    _STM-CV-DEST ! _STM-QU ! _STM-QA !
    3 _STM-CV-DEST @ _STM-CV-MAP!
    S" query" 0 _STM-CV-DEST @ _STM-CV-SLOT _STM-CV-CHILD !
    _STM-QA @ _STM-QU @ _STM-CV-CHILD @ _STM-CV-STRING!
    S" scope" 1 _STM-CV-DEST @ _STM-CV-SLOT
        S" retained" ROT _STM-CV-STRING!
    S" items" 2 _STM-CV-DEST @ _STM-CV-SLOT DUP _STM-CV-LIST !
    _STM-SEARCH-COUNT SWAP _STM-CV-LIST!
    0 _STM-CV-POS !
    _STM-ITEM-COUNT 0 ?DO
        _STM-CV-IOR @ IF LEAVE THEN
        I _STM-QA @ _STM-QU @ _STM-MATCH? IF
            I _STM-URI _STM-CV-POS @ _STM-CV-LIST @ CV-LIST-NTH
                _STM-CV-RESOURCE!
            1 _STM-CV-POS +!
        THEN
    LOOP ;


: _STM-CAP-SELECTION-H  ( request instance -- status )
    _STM-ACTIVATE _STM-CAP-REQ ! _STM-CV-BEGIN
    _STM-CAP-REQ @ CBR.RESULT DUP
    _STM-ITEM-COUNT 0= _STM-SELECTED @ 0< OR
    _STM-SELECTED @ _STM-ITEM-COUNT >= OR IF
        CV-NULL!
    ELSE
        _STM-SELECTED @ _STM-URI ROT CV-RESOURCE! ?DUP IF
            _STM-CV-FAIL!
        THEN
    THEN
    _STM-CV-FINISH ;

: _STM-CAP-ITEM-H  ( request instance -- status )
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    _STM-CAP-ARGS @ DUP CV-TYPE@ CV-T-RESOURCE <> IF
        DROP CBUS-S-INVALID EXIT
    THEN
    DUP CV-DATA@ SWAP CV-LEN@ _STM-INDEX-FROM-URI
    0= IF DROP CBUS-S-NOT-FOUND EXIT THEN _STM-CAP-I !
    _STM-CV-BEGIN
    _STM-CAP-I @ _STM-CAP-REQ @ CBR.RESULT _STM-CV-ITEM!
    _STM-CAP-REQ @ CBR.RESULT _STM-CV-FINISH ;

: _STM-CAP-THREAD-H  ( request instance -- status )
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    _STM-CAP-ARGS @ DUP CV-TYPE@ CV-T-RESOURCE <> IF
        DROP CBUS-S-INVALID EXIT
    THEN
    DUP CV-DATA@ SWAP CV-LEN@ _STM-INDEX-FROM-URI
    0= IF DROP CBUS-S-NOT-FOUND EXIT THEN _STM-CAP-I !
    _STM-CV-BEGIN
    _STM-CAP-I @ _STM-CAP-REQ @ CBR.RESULT _STM-CV-THREAD!
    _STM-CAP-REQ @ CBR.RESULT _STM-CV-FINISH ;

: _STM-CAP-FEED-H  ( request instance -- status )
    _STM-ACTIVATE _STM-CAP-REQ ! _STM-CV-BEGIN
    _STM-CAP-REQ @ CBR.RESULT DUP _STM-CV-FEED! _STM-CV-FINISH ;

: _STM-CAP-FEED-REFRESH-H  ( request instance -- status )
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    _STM-LIVE-AVAILABLE? 0= IF CBUS-S-NOT-FOUND EXIT THEN
    _STM-XIO-OP XIOO.STATE @ XIO-STATE-RESET <> IF CBUS-S-BUSY EXIT THEN
    _STM-XIO-SERVICE @ XIO-ACTIVE?
    _STM-XIO-SERVICE @ XIOS.RETAINED @ 0<> OR IF CBUS-S-BUSY EXIT THEN
    _STM-REQUEST-GENERATION @ CV-CELL-MAX >= IF CBUS-S-FAILED EXIT THEN
    _STM-CAP-ARGS @ DUP CV-TYPE@ CV-T-STRING <> IF
        DROP CBUS-S-INVALID EXIT
    THEN
    DUP CV-LEN@ DUP 0=
    OVER STREAMS-PUBLIC-ACTOR-CAPACITY > OR IF
        2DROP CBUS-S-INVALID EXIT
    THEN
    _STM-CAP-U ! CV-DATA@ _STM-CAP-A !
    _STM-CAP-A @ _STM-CAP-U @ STR-TRIM
    _STM-CAP-U ! _STM-CAP-A !
    _STM-CAP-U @ 0= IF CBUS-S-INVALID EXIT THEN
    _STM-CAP-A @ _STM-CAP-U @ UTF8-VALID? 0= IF CBUS-S-INVALID EXIT THEN
    _STM-CAP-A @ _STM-CAP-U @ _STM-REQUEST-GENERATION @ 1+
        _STM-REFRESH-RESULT-BUILD ?DUP IF EXIT THEN
    _STM-CAP-A @ _STM-CAP-U @ -1 _STM-REFRESH-START-FOR ?DUP IF
        _STM-REFRESH-RESULT-DISCARD EXIT
    THEN
    _STM-CAP-REQ @ CBR.RESULT _STM-REFRESH-RESULT-PUBLISH
    CBUS-S-OK ;

: _STM-CAP-SEARCH-H  ( request instance -- status )
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    _STM-CAP-ARGS @ DUP CV-TYPE@ CV-T-STRING <> IF
        DROP CBUS-S-INVALID EXIT
    THEN
    DUP CV-LEN@ DUP 0< OVER _STM-QUERY-CAP > OR IF
        2DROP CBUS-S-INVALID EXIT
    THEN
    _STM-CAP-U ! CV-DATA@ _STM-CAP-A !
    _STM-CAP-A @ _STM-CAP-U @ UTF8-VALID? 0= IF CBUS-S-INVALID EXIT THEN
    _STM-CV-BEGIN
    _STM-CAP-A @ _STM-CAP-U @ _STM-CAP-REQ @ CBR.RESULT
        _STM-CV-SEARCH!
    _STM-CAP-REQ @ CBR.RESULT _STM-CV-FINISH ;

\ A connector resource argument: the source it names at its revision.
\ Revision 0 names the current revision, which EXACT? refuses.
: _STM-CAP-CONNECTOR  ( value exact? -- index status )
    >R
    _STM-CAP-RREF IRES-RREF@ IRES-S-OK <> IF
        R> DROP -1 CBUS-S-INVALID EXIT
    THEN
    R> _STM-CAP-RREF RREF.REVISION @ 0= AND IF -1 CBUS-S-INVALID EXIT THEN
    _STM-CAP-RREF RREF.ID _STM-FEEDS FEEDSRC-FIND
    DUP 0< IF CBUS-S-NOT-FOUND EXIT THEN
    _STM-CAP-RREF RREF.REVISION @ ?DUP IF
        OVER _STM-FEEDS FEEDSRC-SOURCE FSRC-REVISION <> IF
            CBUS-S-STALE-REVISION EXIT
        THEN
    THEN
    CBUS-S-OK ;

\ An event resource argument: the event it names, at its source's content
\ refresh when its revision is not 0.
: _STM-CAP-EVENT  ( value -- k status )
    _STM-CAP-RREF IRES-RREF@ IRES-S-OK <> IF -1 CBUS-S-INVALID EXIT THEN
    _STM-EVENT-COUNT 0 ?DO
        I _STM-EVENT _STM-EVENT-HASH _STM-EVENT-ID!
        _STM-EVENT-HASH RID-SIZE _STM-CAP-RREF RREF.ID RID-SIZE COMPARE 0= IF
            I _STM-EVENT DROP FSRC.ORDER @
            _STM-CAP-RREF RREF.REVISION @ ?DUP IF
                <> IF I CBUS-S-STALE-REVISION UNLOOP EXIT THEN
            ELSE
                DROP
            THEN
            I CBUS-S-OK UNLOOP EXIT
        THEN
    LOOP
    -1 CBUS-S-NOT-FOUND ;

\ The sources a query's argument names under its key sources: every
\ source for null, else each connector resource of the list, a source
\ the store holds, at its current revision when its revision is not 0.
: _STM-CAP-SOURCES!  ( args -- status )
    0 _STM-CAP-SOURCES !
    DUP CV-TYPE@ CV-T-MAP <> IF DROP CBUS-S-INVALID EXIT THEN
    S" sources" ROT CV-MAP-FIND DUP 0= IF DROP CBUS-S-INVALID EXIT THEN
    DUP CV-TYPE@ CV-T-NULL = IF DROP CBUS-S-OK EXIT THEN
    DUP CV-TYPE@ CV-T-LIST <> IF DROP CBUS-S-INVALID EXIT THEN
    DUP CV-LEN@ 0 ?DO
        I OVER CV-LIST-NTH 0 _STM-CAP-CONNECTOR NIP
        ?DUP IF NIP UNLOOP EXIT THEN
    LOOP
    _STM-CAP-SOURCES ! CBUS-S-OK ;

: _STM-FEEDSRC>CBUS  ( feeds-status -- bus-status )
    CASE
        FEEDSRC-S-INVALID OF CBUS-S-INVALID ENDOF
        FEEDSRC-S-NOT-FOUND OF CBUS-S-NOT-FOUND ENDOF
        FEEDSRC-S-STATE OF CBUS-S-BUSY ENDOF
        FEEDSRC-S-BUSY OF CBUS-S-BUSY ENDOF
        FEEDSRC-S-READ-ONLY OF CBUS-S-DENIED ENDOF
        FEEDSRC-S-NOMEM OF CBUS-S-NOMEM ENDOF
        FEEDSRC-S-OFFLINE OF CBUS-S-NOT-FOUND ENDOF
        FEEDSRC-S-DISABLED OF CBUS-S-INVALID ENDOF
        CBUS-S-FAILED SWAP
    ENDCASE ;

\ List the sources the argument names under its key sources: every
\ source for null, or those of the list.
: _STM-CAP-CONNECTOR-QUERY-H  ( request instance -- status )
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    _STM-FEEDS-OPEN? 0= IF CBUS-S-FAILED EXIT THEN
    _STM-CAP-ARGS @ _STM-CAP-SOURCES! ?DUP IF EXIT THEN
    _STM-CV-BEGIN
    _STM-CAP-REQ @ CBR.RESULT DUP _STM-CV-CONNECTOR-QUERY! _STM-CV-FINISH
    0 _STM-CAP-SOURCES ! ;

: _STM-CAP-CONNECTOR-READ-H  ( request instance -- status )
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    _STM-FEEDS-OPEN? 0= IF CBUS-S-FAILED EXIT THEN
    _STM-CAP-ARGS @ 0 _STM-CAP-CONNECTOR ?DUP IF NIP EXIT THEN
    _STM-CVV-FROM
    _STM-CV-BEGIN
    _STM-CAP-REQ @ CBR.RESULT _STM-CV-CONNECTOR-VIEW!
    _STM-CAP-REQ @ CBR.RESULT _STM-CV-FINISH ;

VARIABLE _STM-CAP-INDEX
VARIABLE _STM-CM-ENABLED

\ A command's result, once its change committed: the candidate becomes the
\ request's result, and the views show the change.
: _STM-CAP-COMMITTED  ( -- status )
    _STM-CAP-REQ @ CBR.RESULT _STM-CAP-RESULT-PUBLISH
    _STM-FEED-CARDS-REFRESH _STM-INVALIDATE CBUS-S-OK ;

: _STM-CAP-SET-ENABLED-H  ( request instance -- status )
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    _STM-CAP-RESULT-DISCARD
    _STM-FEEDS-OPEN? 0= IF CBUS-S-FAILED EXIT THEN
    S" resource" _STM-CAP-ARGS @ CV-MAP-FIND DUP 0= IF
        DROP CBUS-S-INVALID EXIT
    THEN
    -1 _STM-CAP-CONNECTOR ?DUP IF NIP EXIT THEN _STM-CAP-INDEX !
    S" enabled" _STM-CAP-ARGS @ CV-MAP-FIND DUP 0= IF
        DROP CBUS-S-INVALID EXIT
    THEN
    DUP CV-TYPE@ CV-T-BOOL <> IF DROP CBUS-S-INVALID EXIT THEN
    CV-DATA@ 0<> _STM-CM-ENABLED !
    \ One command makes one change: asking for the source's current
    \ setting changes nothing, so the bus must not count it as a change.
    _STM-CAP-INDEX @ _STM-FEEDS FEEDSRC-SOURCE FSRC-ENABLED?
        _STM-CM-ENABLED @ = IF CBUS-S-INVALID EXIT THEN
    _STM-CAP-INDEX @ _STM-FEEDS FEEDSRC-ACTIVE@ = IF CBUS-S-BUSY EXIT THEN
    _STM-CAP-INDEX @ _STM-CVV-FROM
    1 _STM-CVV-REVISION +! _STM-CM-ENABLED @ _STM-CVV-ENABLED !
    _STM-CM-ENABLED @ 0= IF S" idle" _STM-CVV-STATE-U ! _STM-CVV-STATE-A ! THEN
    _STM-CAP-RESULT-BUILD ?DUP IF EXIT THEN
    _STM-CM-ENABLED @ _STM-NOW-MS _STM-CAP-INDEX @ _STM-FEEDS FEEDSRC-ENABLE!
    ?DUP IF _STM-CAP-RESULT-DISCARD _STM-FEEDSRC>CBUS EXIT THEN
    _STM-CAP-COMMITTED ;

VARIABLE _STM-CC-LA
VARIABLE _STM-CC-LU
VARIABLE _STM-CC-UA
VARIABLE _STM-CC-UU
VARIABLE _STM-CC-ON-OPEN
CREATE _STM-CC-ID RID-SIZE ALLOT

\ The string argument KEY, and whether it is one.
: _STM-CAP-ARG$  ( key-a key-u -- addr len ok? )
    _STM-CAP-ARGS @ CV-MAP-FIND
    DUP 0= IF 0 0 EXIT THEN
    DUP CV-TYPE@ CV-T-STRING <> IF DROP 0 0 0 EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@ -1 ;

: _STM-CAP-CONFIGURE-ADD  ( -- status )
    _STM-CC-ID RID-SIZE RNG-BYTES
    _STM-CC-ID RID-PRESENT? 0= IF 1 _STM-CC-ID C! THEN
    _STM-CC-ID _STM-CC-LA @ _STM-CC-LU @ _STM-CC-ON-OPEN @ _STM-CVV-NEW
    _STM-CAP-RESULT-BUILD ?DUP IF EXIT THEN
    _STM-CC-LA @ _STM-CC-LU @ _STM-CC-UA @ _STM-CC-UU @ _STM-CC-ON-OPEN @
        _STM-NOW-MS _STM-CC-ID _STM-FEEDS FEEDSRC-ADD-AS
    ?DUP IF NIP _STM-CAP-RESULT-DISCARD _STM-FEEDSRC>CBUS EXIT THEN
    DROP _STM-CAP-COMMITTED ;

: _STM-CAP-CONFIGURE-EDIT  ( index -- status )
    _STM-CAP-INDEX !
    _STM-CAP-INDEX @ _STM-FEEDS FEEDSRC-ACTIVE@ = IF CBUS-S-BUSY EXIT THEN
    _STM-CAP-INDEX @ _STM-CVV-FROM
    1 _STM-CVV-REVISION +!
    _STM-CC-LA @ _STM-CVV-LABEL-A ! _STM-CC-LU @ _STM-CVV-LABEL-U !
    _STM-CC-ON-OPEN @ _STM-CVV-ON-OPEN !
    _STM-CAP-RESULT-BUILD ?DUP IF EXIT THEN
    _STM-CC-LA @ _STM-CC-LU @ _STM-CC-UA @ _STM-CC-UU @ _STM-CC-ON-OPEN @
        _STM-NOW-MS _STM-CAP-INDEX @ _STM-FEEDS FEEDSRC-EDIT
    ?DUP IF _STM-CAP-RESULT-DISCARD _STM-FEEDSRC>CBUS EXIT THEN
    _STM-CAP-COMMITTED ;

\ Configure a connector: add one when RESOURCE is null, else give the
\ exact revision it names its next one.  The label names it to readers;
\ the URL is its feed's, which its record seals.
: _STM-CAP-CONFIGURE-H  ( request instance -- status )
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    _STM-CAP-RESULT-DISCARD
    _STM-FEEDS-OPEN? 0= IF CBUS-S-FAILED EXIT THEN
    S" label" _STM-CAP-ARG$ 0= IF 2DROP CBUS-S-INVALID EXIT THEN
    STR-TRIM _STM-CC-LU ! _STM-CC-LA !
    _STM-CC-LU @ 0= IF CBUS-S-INVALID EXIT THEN
    S" url" _STM-CAP-ARG$ 0= IF 2DROP CBUS-S-INVALID EXIT THEN
    STR-TRIM _STM-CC-UU ! _STM-CC-UA !
    S" refresh_on_open" _STM-CAP-ARGS @ CV-MAP-FIND DUP 0= IF
        DROP CBUS-S-INVALID EXIT
    THEN
    DUP CV-TYPE@ CV-T-BOOL <> IF DROP CBUS-S-INVALID EXIT THEN
    CV-DATA@ 0<> _STM-CC-ON-OPEN !
    S" resource" _STM-CAP-ARGS @ CV-MAP-FIND DUP 0= IF
        DROP CBUS-S-INVALID EXIT
    THEN
    DUP CV-TYPE@ CV-T-NULL = IF DROP _STM-CAP-CONFIGURE-ADD EXIT THEN
    -1 _STM-CAP-CONNECTOR ?DUP IF NIP EXIT THEN
    _STM-CAP-CONFIGURE-EDIT ;

\ Queue a refresh of the exact connector revision named.
: _STM-CAP-REFRESH-H  ( request instance -- status )
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    _STM-CAP-RESULT-DISCARD
    _STM-FEEDS-OPEN? 0= IF CBUS-S-FAILED EXIT THEN
    _STM-CAP-ARGS @ -1 _STM-CAP-CONNECTOR ?DUP IF NIP EXIT THEN
    _STM-CAP-INDEX !
    _STM-CAP-INDEX @ _STM-FEEDS FEEDSRC-SOURCE FSRC-ENABLED? 0= IF
        CBUS-S-INVALID EXIT
    THEN
    _STM-FEED-ONLINE @ 0= IF CBUS-S-NOT-FOUND EXIT THEN
    _STM-CAP-INDEX @ _STM-CVV-FROM
    _STM-CAP-INDEX @ _STM-FEEDS FEEDSRC-ACTIVE@ <> IF
        S" queued" _STM-CVV-STATE-U ! _STM-CVV-STATE-A !
    THEN
    _STM-CAP-RESULT-BUILD ?DUP IF EXIT THEN
    _STM-CAP-INDEX @ _STM-FEEDS FEEDSRC-REFRESH
    ?DUP IF _STM-CAP-RESULT-DISCARD _STM-FEEDSRC>CBUS EXIT THEN
    _STM-CAP-COMMITTED ;

\ List the references of the events of the sources the argument names,
\ newest first.
: _STM-CAP-EVENT-QUERY-H  ( request instance -- status )
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    _STM-FEEDS-OPEN? 0= IF CBUS-S-FAILED EXIT THEN
    _STM-CAP-ARGS @ _STM-CAP-SOURCES! ?DUP IF EXIT THEN
    _STM-CV-BEGIN
    _STM-CAP-REQ @ CBR.RESULT DUP _STM-CV-EVENT-QUERY! _STM-CV-FINISH
    0 _STM-CAP-SOURCES ! ;

\ Read the event a reference names: its resource and its source's
\ connector resource, which must be the source the event came from.
: _STM-CAP-EVENT-READ-H  ( request instance -- status )
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    _STM-FEEDS-OPEN? 0= IF CBUS-S-FAILED EXIT THEN
    S" source" _STM-CAP-ARGS @ CV-MAP-FIND DUP 0= IF DROP CBUS-S-INVALID EXIT THEN
    0 _STM-CAP-CONNECTOR ?DUP IF NIP EXIT THEN _STM-CAP-INDEX !
    S" resource" _STM-CAP-ARGS @ CV-MAP-FIND DUP 0= IF DROP CBUS-S-INVALID EXIT THEN
    _STM-CAP-EVENT ?DUP IF NIP EXIT THEN
    DUP _STM-FEEDS FEEDSRC-EVENT DROP _STM-CAP-INDEX @ <> IF
        DROP CBUS-S-NOT-FOUND EXIT
    THEN
    _STM-CV-BEGIN
    _STM-CAP-REQ @ CBR.RESULT _STM-CV-EVENT!
    _STM-CAP-REQ @ CBR.RESULT _STM-CV-FINISH ;

: _STM-CAP-EVENT-SEARCH-H  ( request instance -- status )
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    _STM-FEEDS-OPEN? 0= IF CBUS-S-FAILED EXIT THEN
    _STM-CAP-ARGS @ DUP CV-TYPE@ CV-T-STRING <> IF
        DROP CBUS-S-INVALID EXIT
    THEN
    DUP CV-LEN@ DUP 0< OVER _STM-QUERY-CAP > OR IF
        2DROP CBUS-S-INVALID EXIT
    THEN
    _STM-CAP-U ! CV-DATA@ _STM-CAP-A !
    _STM-CAP-A @ _STM-CAP-U @ UTF8-VALID? 0= IF CBUS-S-INVALID EXIT THEN
    _STM-CV-BEGIN
    _STM-CAP-A @ _STM-CAP-U @ _STM-CAP-REQ @ CBR.RESULT
        _STM-CV-EVENT-SEARCH!
    _STM-CAP-REQ @ CBR.RESULT _STM-CV-FINISH ;

\ --- Posting ---

CREATE _STM-CAP-DIGEST RID-SIZE ALLOT
\ A line built for an answer: "Post to Bluesky as @" and the longest
\ handle, for the review, or why a post failed, naming the longest
\ handle ("@" and " names no account").
20 AT-HANDLE-LENGTH-MAX + CONSTANT _STM-ACTION-CAP
CREATE _STM-ACTION-BUF _STM-ACTION-CAP ALLOT
VARIABLE _STM-ACTION-U

\ Which of Streams' destinations VALUE locates: _STM-DEST-BLUESKY,
\ _STM-DEST-SITE, or 0 for none.
: _STM-OUR-DESTINATION?  ( value -- kind )
    DUP 0= IF DROP 0 EXIT THEN
    _STM-CAP-LOC QLOC-VALUE@ QLOC-S-OK <> IF 0 EXIT THEN
    _STM-CAP-LOC QLOC-OWNER$ _STM-OWNER$ STR-STR= 0= IF 0 EXIT THEN
    _STM-CAP-LOC QLOC.REF RREF.ID SPDEST-DESTINATION-ID RID= IF
        _STM-DEST-BLUESKY EXIT
    THEN
    _STM-CAP-LOC QLOC.REF RREF.ID SWDEST-DESTINATION-ID RID= IF
        _STM-DEST-SITE EXIT
    THEN
    0 ;

\ What the destination refused, as the request's status.
: _STM-SEND-REFUSED  ( spdest-status -- bus-status )
    CASE
        SPDEST-S-LIMIT OF CBUS-S-INVALID ENDOF
        SPDEST-S-VERSION OF CBUS-S-INVALID ENDOF
        SPDEST-S-INVALID OF CBUS-S-INVALID ENDOF
        SPDEST-S-SIGNED-OUT OF CBUS-S-DENIED ENDOF
        SPDEST-S-READ-ONLY OF CBUS-S-DENIED ENDOF
        SPDEST-S-STATE OF CBUS-S-BUSY ENDOF
        SPDEST-S-NOMEM OF CBUS-S-NOMEM ENDOF
        >R CBUS-S-FAILED R>
    ENDCASE ;

VARIABLE _STM-SEND-KIND

\ streams.destination.send: the person's own post or publish of an exact
\ version, sent from Desk's review.  The destination holds the text to
\ its profile and to the version's digest, and answers its delivery.
\ A send whose review did not load the destination loads it first, and
\ one that cannot load it is refused, with a notice.
: _STM-CAP-SEND-H  ( request instance -- status )
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    _STM-CAP-REQ @ CBR.PRINCIPAL @ CPRINC-USER <> IF CBUS-S-DENIED EXIT THEN
    _STM-CAP-REQ @ CBR.FLAGS @ CBR-F-APPROVED AND 0= IF
        CBUS-S-NEEDS-APPROVAL EXIT
    THEN
    _STM-STORE-OPEN? 0= IF CBUS-S-FAILED EXIT THEN
    S" destination" _STM-CAP-ARGS @ CV-MAP-FIND _STM-OUR-DESTINATION?
    DUP 0= IF DROP CBUS-S-NOT-FOUND EXIT THEN _STM-SEND-KIND !
    _STM-SEND-KIND @ _STM-DEST-SITE = IF
        _STM-SITE-DEST-BOUND? 0= IF CBUS-S-DENIED EXIT THEN
    ELSE
        _STM-DESTINATION-BOUND? 0= IF CBUS-S-DENIED EXIT THEN
    THEN
    XVER-RESOURCE$ _STM-CAP-ARGS @ CV-MAP-FIND ?DUP 0= IF
        CBUS-S-INVALID EXIT
    THEN
    _STM-CAP-RREF IRES-RREF@ IRES-S-OK <> IF CBUS-S-INVALID EXIT THEN
    XVER-REVISION$ _STM-CAP-ARGS @ CV-MAP-FIND ?DUP 0= IF
        CBUS-S-INVALID EXIT
    THEN
    DUP CV-TYPE@ CV-T-INT <> IF DROP CBUS-S-INVALID EXIT THEN
    CV-DATA@ _STM-CAP-EXPECTED !
    XVER-DIGEST$ _STM-CAP-ARG$ 0= IF 2DROP CBUS-S-INVALID EXIT THEN
    _STM-CAP-DIGEST XVER-DIGEST@ 0= IF CBUS-S-INVALID EXIT THEN
    XVER-CONTENT$ _STM-CAP-ARG$ 0= IF 2DROP CBUS-S-INVALID EXIT THEN
    _STM-SEND-KIND @ _STM-DEST-SITE = IF
        _STM-SITE-DEST-READY? 0= IF 2DROP CBUS-S-FAILED EXIT THEN
        _STM-CAP-RREF RREF.ID _STM-CAP-EXPECTED @ _STM-CAP-DIGEST _STM-NOW-MS
            _STM-SITE-DEST-PUBLISH
        ?DUP IF _STM-SEND-REFUSED EXIT THEN
        _STM-CV-BEGIN
        1 _STM-CAP-REQ @ CBR.RESULT _STM-CV-MAP!
        S" delivery" 0 _STM-CAP-REQ @ CBR.RESULT _STM-CV-SLOT ?DUP IF
            >R _STM-OWNER$ _STM-SITE-DEST-KEY R> _STA-QLOC!
            ?DUP IF _STM-CV-FAIL! THEN
        THEN
        _STM-CAP-REQ @ CBR.RESULT _STM-CV-FINISH EXIT
    THEN
    _STM-DEST-READY? 0= IF 2DROP CBUS-S-FAILED EXIT THEN
    _STM-CAP-RREF RREF.ID _STM-CAP-EXPECTED @ _STM-CAP-DIGEST _STM-NOW-MS
        _STM-DEST-SEND
    ?DUP IF _STM-SEND-REFUSED EXIT THEN
    _STM-CV-BEGIN
    1 _STM-CAP-REQ @ CBR.RESULT _STM-CV-MAP!
    S" delivery" 0 _STM-CAP-REQ @ CBR.RESULT _STM-CV-SLOT ?DUP IF
        >R _STM-OWNER$ _STM-DEST-KEY R> _STA-QLOC!
        ?DUP IF _STM-CV-FAIL! THEN
    THEN
    _STM-CAP-REQ @ CBR.RESULT _STM-CV-FINISH ;

\ A u joins the line being built, within its room.
: _STM-LINE+  ( a u -- )
    _STM-ACTION-CAP _STM-ACTION-U @ - MIN 0 MAX
    TUCK _STM-ACTION-BUF _STM-ACTION-U @ + SWAP MOVE _STM-ACTION-U +! ;

\ The preview Desk's review shows: what the send would do, naming the
\ account or website it goes to, and the exact text.  It sends nothing,
\ and asks for the destination, so that its first load comes while the
\ person reads the review; a system that does not carry it shows no review.
: _STM-CAP-SEND-PREVIEW  ( request instance -- status )
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    S" destination" _STM-CAP-ARGS @ CV-MAP-FIND _STM-OUR-DESTINATION?
    DUP 0= IF DROP CBUS-S-NOT-FOUND EXIT THEN _STM-SEND-KIND !
    _STM-SEND-KIND @ _STM-DEST-SITE = IF
        _STM-SITE-DEST-BOUND? 0= IF CBUS-S-DENIED EXIT THEN
        SSITE-ROLE$ _STM-ROLE-PLACE PLACE-WRITABLE? 0= IF CBUS-S-DENIED EXIT THEN
        XVER-CONTENT$ _STM-CAP-ARG$ 0= IF 2DROP CBUS-S-INVALID EXIT THEN
        _STM-CAP-U ! _STM-CAP-A !
        _STM-SITE-DEST-WANTED 0= IF CBUS-S-FAILED EXIT THEN
        0 _STM-ACTION-U !
        S" Publish to Website" _STM-LINE+
        _STM-SITE-LISTENER @ HLSN-AUTHORITY$ DUP IF
            S"  (http://" _STM-LINE+ _STM-LINE+ S" )" _STM-LINE+
        ELSE
            2DROP
        THEN
    ELSE
        _STM-DESTINATION-BOUND? 0= IF CBUS-S-DENIED EXIT THEN
        XVER-CONTENT$ _STM-CAP-ARG$ 0= IF 2DROP CBUS-S-INVALID EXIT THEN
        _STM-CAP-U ! _STM-CAP-A !
        ATAS-ID$ _STM-CURRENT-INSTANCE @ CINST-SERVICE ?DUP 0= IF
            CBUS-S-DENIED EXIT
        THEN
        ATAS-HANDLE$ DUP 0= OVER AT-HANDLE-LENGTH-MAX > OR IF
            2DROP CBUS-S-DENIED EXIT
        THEN
        _STM-DEST-WANTED 0= IF 2DROP CBUS-S-FAILED EXIT THEN
        S" Post to Bluesky as @" _STM-ACTION-BUF SWAP DUP _STM-ACTION-U ! MOVE
        TUCK _STM-ACTION-BUF _STM-ACTION-U @ + SWAP MOVE
        _STM-ACTION-U +!
    THEN
    _STM-CV-BEGIN
    2 _STM-CAP-REQ @ CBR.RESULT _STM-CV-MAP!
    S" action" 0 _STM-CAP-REQ @ CBR.RESULT _STM-CV-SLOT ?DUP IF
        >R _STM-ACTION-BUF _STM-ACTION-U @ R> _STM-CV-STRING!
    THEN
    S" content" 1 _STM-CAP-REQ @ CBR.RESULT _STM-CV-SLOT ?DUP IF
        >R _STM-CAP-A @ _STM-CAP-U @ R> _STM-CV-STRING!
    THEN
    _STM-CAP-REQ @ CBR.RESULT _STM-CV-FINISH ;

: _STM-DELIVERY$  ( d -- a u )
    CASE
        SPDEST-D-QUEUED OF S" queued" ENDOF
        SPDEST-D-SENDING OF S" sending" ENDOF
        SPDEST-D-DELIVERED OF S" delivered" ENDOF
        SPDEST-D-UNCERTAIN OF S" uncertain" ENDOF
        SPDEST-D-LOOKING OF S" looking up mentions" ENDOF
        >R S" failed" R>
    ENDCASE ;

\ Why the post the destination read last failed before the outbox: the
\ handle that names no account, or had no answer, or that Streams could
\ not keep it.
: _STM-FAILED-REASON$  ( -- a u )
    0 _STM-ACTION-U !
    _STM-DEST-WHY CASE
        SPDEST-WHY-UNKNOWN OF
            _STM-DEST-UNRESOLVED$ _STM-LINE+
            S"  names no account" _STM-LINE+
        ENDOF
        SPDEST-WHY-NO-ANSWER OF
            S" no answer for " _STM-LINE+
            _STM-DEST-UNRESOLVED$ _STM-LINE+
        ENDOF
        >R S" Streams could not keep it" _STM-LINE+ R>
    ENDCASE
    _STM-ACTION-BUF _STM-ACTION-U @ ;

: _STM-DELIVERY-BSKY-REPLY  ( d -- status )
    DUP SPDEST-D-DELIVERED = OVER SPDEST-D-UNCERTAIN = OR IF
        _STM-DEST-FOUND _STM-DEST-BLUESKY _STM-POSTED-ADD
    THEN
    _STM-CV-BEGIN
    _STM-DEST-WHY 0< IF
        1
    ELSE
        _STM-DEST-UNRESOLVED$ NIP IF 3 ELSE 2 THEN
    THEN _STM-CAP-REQ @ CBR.RESULT _STM-CV-MAP!
    S" state" 0 _STM-CAP-REQ @ CBR.RESULT _STM-CV-SLOT ?DUP IF
        >R _STM-DELIVERY$ R> _STM-CV-STRING!
    ELSE
        DROP
    THEN
    _STM-DEST-WHY 0< 0= IF
        S" reason" 1 _STM-CAP-REQ @ CBR.RESULT _STM-CV-SLOT ?DUP IF
            >R _STM-FAILED-REASON$ R> _STM-CV-STRING!
        THEN
        _STM-DEST-UNRESOLVED$ NIP IF
            S" unresolved" 2 _STM-CAP-REQ @ CBR.RESULT _STM-CV-SLOT ?DUP IF
                >R _STM-DEST-UNRESOLVED$ R> _STM-CV-STRING!
            THEN
        THEN
    THEN
    _STM-CAP-REQ @ CBR.RESULT _STM-CV-FINISH ;

: _STM-DELIVERY-SITE-REPLY  ( d -- status )
    DUP SPDEST-D-DELIVERED = IF
        _STM-CAP-DIGEST _STM-DEST-SITE _STM-POSTED-ADD
    THEN
    _STM-CV-BEGIN
    1 _STM-CAP-REQ @ CBR.RESULT _STM-CV-MAP!
    S" state" 0 _STM-CAP-REQ @ CBR.RESULT _STM-CV-SLOT ?DUP IF
        >R _STM-DELIVERY$ R> _STM-CV-STRING!
    ELSE
        DROP
    THEN
    _STM-CAP-REQ @ CBR.RESULT _STM-CV-FINISH ;

\ delivery.read: how a post or website publish goes, by the key its send
\ answered.  Already-open destinations are queried first so checking a
\ Bluesky delivery does not load website publishing or vice versa; a
\ cold read loads only destinations bound by the Practice.
: _STM-CAP-DELIVERY-H  ( request instance -- status )
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    _STM-STORE-OPEN? 0= IF CBUS-S-FAILED EXIT THEN
    _STM-CAP-ARGS @ _STM-CAP-LOC QLOC-VALUE@ QLOC-S-OK <> IF
        CBUS-S-INVALID EXIT
    THEN
    _STM-CAP-LOC QLOC-OWNER$ _STM-OWNER$ STR-STR= 0= IF CBUS-S-NOT-FOUND EXIT THEN
    _STM-CAP-LOC QLOC.REF RREF.ID _STM-CAP-DIGEST RID-COPY
    \ 1. Check already-open Bluesky destination.
    _STM-DEST IF
        _STM-CAP-DIGEST _STM-DEST-POST@
        DUP SPDEST-S-OK = IF DROP _STM-DELIVERY-BSKY-REPLY EXIT THEN
        NIP SPDEST-S-NOT-FOUND <> IF CBUS-S-FAILED EXIT THEN
    THEN
    \ 2. Check already-open Website destination.
    _STM-SITE-DEST IF
        _STM-CAP-DIGEST _STM-SITE-DEST-POST@
        DUP SPDEST-S-OK = IF DROP _STM-DELIVERY-SITE-REPLY EXIT THEN
        NIP SPDEST-S-NOT-FOUND <> IF CBUS-S-FAILED EXIT THEN
    THEN
    \ 3. Cold lookup: load bound Website destination if not yet open.
    _STM-SITE-DEST 0= _STM-SITE-DEST-BOUND? AND IF
        _STM-SITE-DEST-READY? 0= IF CBUS-S-FAILED EXIT THEN
        _STM-CAP-DIGEST _STM-SITE-DEST-POST@
        DUP SPDEST-S-OK = IF DROP _STM-DELIVERY-SITE-REPLY EXIT THEN
        NIP SPDEST-S-NOT-FOUND <> IF CBUS-S-FAILED EXIT THEN
    THEN
    \ 4. Cold lookup: load bound Bluesky destination if not yet open.
    _STM-DEST 0= _STM-DESTINATION-BOUND? SPDEST-ENTRIES @ 0<> OR AND IF
        _STM-DEST-READY? 0= IF CBUS-S-FAILED EXIT THEN
        _STM-CAP-DIGEST _STM-DEST-POST@
        DUP SPDEST-S-OK = IF DROP _STM-DELIVERY-BSKY-REPLY EXIT THEN
        NIP SPDEST-S-NOT-FOUND <> IF CBUS-S-FAILED EXIT THEN
    THEN
    \ 5. Neither bound nor already loaded: try Bluesky for compatibility
    \    with direct harness tests that bind no Practice.
    _STM-DEST 0= _STM-SITE-DEST 0= AND IF
        _STM-DEST-READY? 0= IF CBUS-S-FAILED EXIT THEN
        _STM-CAP-DIGEST _STM-DEST-POST@
        DUP SPDEST-S-OK = IF DROP _STM-DELIVERY-BSKY-REPLY EXIT THEN
        NIP SPDEST-S-NOT-FOUND = IF CBUS-S-NOT-FOUND ELSE CBUS-S-FAILED THEN
        EXIT
    THEN
    CBUS-S-NOT-FOUND ;

\ ---------------------------------------------------------------------
\ Delivery change feed (streams.delivery.query)
\ ---------------------------------------------------------------------

 0 CONSTANT _SFH-REQ
 8 CONSTANT _SFH-INST
16 CONSTANT _SFH-GEN
24 CONSTANT _SFH-SIZE

: _STM-FEED-HELD-N  ( -- n ) _STM-FEED-HELD RTAB-COUNT@ ;
: _STM-FEED-HELD-NTH  ( i -- entry ) _STM-FEED-HELD _SFH-SIZE RTAB-NTH ;

VARIABLE _SFHH-REQ
VARIABLE _SFHH-INST
VARIABLE _SFHH-GEN
: _STM-FEED-HOLD  ( req inst gen -- ok? )
    _SFHH-GEN ! _SFHH-INST ! _SFHH-REQ !
    _STM-FEED-HELD _SFH-SIZE RTAB-RESERVE IF 0 EXIT THEN
    _STM-FEED-HELD-N _STM-FEED-HELD _SFH-SIZE RTAB-INSERT >R
    _SFHH-REQ @ R@ _SFH-REQ + !
    _SFHH-INST @ R@ _SFH-INST + !
    _SFHH-GEN @ R> _SFH-GEN + ! -1 ;

: _STM-FEED-UNHOLD  ( i -- )
    _STM-FEED-HELD _SFH-SIZE RTAB-DELETE ;

CREATE _STM-DF-ROWS SDLOG-PAGE-MAX SDLE-SIZE * ALLOT
VARIABLE _STM-DF-AFTER
VARIABLE _STM-DF-LIM
VARIABLE _STM-DF-WAIT
VARIABLE _STM-DF-N
VARIABLE _STM-DF-END
VARIABLE _STM-DF-GAP
VARIABLE _STM-DF-HOLD-INST
VARIABLE _STM-DF-ROW
VARIABLE _STM-DF-VAL
VARIABLE _STM-DF-LIST

: _STM-DF-ENCODE-CHANGE  ( row value -- )
    _STM-DF-VAL ! _STM-DF-ROW !
    CFEED-CHANGE-N 3 + _STM-DF-VAL @ _STM-CV-MAP!
    CFEED-KIND$ 0 _STM-DF-VAL @ _STM-CV-SLOT ?DUP IF
        >R _STM-DF-ROW @ SDLE.KIND + @ SDLOG-KIND$ R> _STM-CV-STRING!
    THEN
    CFEED-AT$ 1 _STM-DF-VAL @ _STM-CV-SLOT ?DUP IF
        _STM-DF-ROW @ SDLE.SEQ + @ SWAP _STM-CV-INT!
    THEN
    XVER-RESOURCE$ 2 _STM-DF-VAL @ _STM-CV-SLOT ?DUP IF
        _STM-DF-ROW @ SDLE.RESOURCE + SWAP _STA-RREF! ?DUP IF _STM-CV-FAIL! THEN
    THEN
    XVER-REVISION$ 3 _STM-DF-VAL @ _STM-CV-SLOT ?DUP IF
        _STM-DF-ROW @ SDLE.REVISION + @ SWAP _STM-CV-INT!
    THEN
    S" content_digest" 4 _STM-DF-VAL @ _STM-CV-SLOT ?DUP IF
        _STM-DF-ROW @ SDLE.DIGEST + SWAP _STA-HEX! ?DUP IF _STM-CV-FAIL! THEN
    THEN
    S" delivery" 5 _STM-DF-VAL @ _STM-CV-SLOT ?DUP IF
        _STM-DF-ROW @ SDLE.DELIVERY + SWAP _STA-RREF! ?DUP IF _STM-CV-FAIL! THEN
    THEN
    S" uri" 6 _STM-DF-VAL @ _STM-CV-SLOT ?DUP IF
        >R _STM-DF-ROW @ SDLE-URI$ R> _STM-CV-STRING!
    THEN ;

: _STM-DF-RESULT  ( -- status )
    _STM-CV-BEGIN
    CFEED-ANSWER-N _STM-CAP-REQ @ CBR.RESULT _STM-CV-MAP!
    CFEED-CHANGES$ 0 _STM-CAP-REQ @ CBR.RESULT _STM-CV-SLOT ?DUP IF
        DUP _STM-DF-LIST !
        _STM-DF-N @ SWAP _STM-CV-LIST!
        _STM-CV-IOR @ 0= IF
            _STM-DF-N @ 0 ?DO
                I SDLE-SIZE * _STM-DF-ROWS +
                I _STM-DF-LIST @ CV-LIST-NTH
                _STM-DF-ENCODE-CHANGE
            LOOP
        THEN
    THEN
    CFEED-NEXT$ 1 _STM-CAP-REQ @ CBR.RESULT _STM-CV-SLOT ?DUP IF
        _STM-DF-N @ ?DUP IF
            1- SDLE-SIZE * _STM-DF-ROWS + SDLE.SEQ + @
        ELSE
            _STM-DF-AFTER @
        THEN
        SWAP _STM-CV-INT!
    THEN
    CFEED-END$ 2 _STM-CAP-REQ @ CBR.RESULT _STM-CV-SLOT ?DUP IF
        _STM-DF-END @ SWAP _STM-CV-INT!
    THEN
    CFEED-GAP$ 3 _STM-CAP-REQ @ CBR.RESULT _STM-CV-SLOT ?DUP IF
        _STM-DF-GAP @ SWAP _STM-CV-BOOL!
    THEN
    _STM-CAP-REQ @ CBR.RESULT _STM-CV-FINISH ;

: _STM-DF-KNOWN-CONN?  ( rid -- flag )
    DUP SWDEST-DESTINATION-ID RID=
    SWAP SPDEST-DESTINATION-ID RID= OR ;

: _STM-CAP-DELIVERY-QUERY-BODY  ( -- status )
    _STM-DLOG SDLOG-OPEN? 0= IF CBUS-S-FAILED EXIT THEN
    S" connector" _STM-CAP-ARGS @ CV-MAP-FIND ?DUP 0= IF
        CBUS-S-INVALID EXIT
    THEN
    _STM-CAP-RREF IRES-RREF@ IRES-S-OK <> IF CBUS-S-INVALID EXIT THEN
    _STM-CAP-RREF RREF.ID _STM-DF-KNOWN-CONN? 0= IF CBUS-S-NOT-FOUND EXIT THEN
    _STM-CAP-ARGS @ CFEED-REQUEST _STM-DF-WAIT !
    0 MAX SDLOG-PAGE-MAX MIN _STM-DF-LIM !
    ?DUP IF
        DUP CV-TYPE@ CV-T-INT <> IF DROP CBUS-S-INVALID EXIT THEN
        CV-DATA@ DUP 0< IF DROP CBUS-S-INVALID EXIT THEN
    ELSE
        0
    THEN
    _STM-DF-AFTER !
    _STM-CAP-RREF RREF.ID _STM-DF-AFTER @ _STM-DF-LIM @
        _STM-DF-ROWS SDLOG-PAGE-MAX _STM-DLOG SDLOG-READ
    DUP SDLOG-S-OK <> IF
        DROP 2DROP DROP CBUS-S-INVALID EXIT
    THEN DROP
    _STM-DF-GAP ! _STM-DF-END ! _STM-DF-N !
    _STM-DF-N @ 0= _STM-DF-WAIT @ AND _STM-DF-LIM @ 0> AND _STM-DF-GAP @ 0= AND IF
        _STM-DF-HOLD-INST @ ?DUP IF
            _STM-CAP-REQ @ SWAP _STM-DLOG SDLOG-GEN@ _STM-FEED-HOLD 0= IF
                CBUS-S-NOMEM EXIT
            THEN
        THEN
        CBUS-S-ACCEPTED EXIT
    THEN
    _STM-DF-RESULT ;

: _STM-CAP-DELIVERY-QUERY-H  ( request instance -- status )
    DUP _STM-DF-HOLD-INST !
    _STM-ACTIVATE DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    _STM-CAP-DELIVERY-QUERY-BODY ;

VARIABLE _STM-DFT-G
VARIABLE _STM-DFT-I

: _STM-DF-COMPLETE  ( status -- )
    DUP CBUS-S-OK < OVER CBUS-S-NO-EFFECT > OR IF DROP CBUS-S-FAILED THEN
    _STM-DFT-I @ _STM-FEED-HELD-NTH
    DUP _SFH-REQ + @ SWAP _SFH-INST + @
    _STM-DFT-I @ _STM-FEED-UNHOLD
    CBUS-COMPLETE-DEFERRED DROP ;

: _STM-DF-ANSWER  ( -- )
    _STM-DFT-I @ _STM-FEED-HELD-NTH
    DUP _SFH-REQ + @ DUP CBR-ERROR-CLEAR
    DUP _STM-CAP-REQ ! CBR.ARGS _STM-CAP-ARGS !
    DROP 0 _STM-DF-HOLD-INST !
    _STM-CAP-DELIVERY-QUERY-BODY
    DUP CBUS-S-ACCEPTED = IF
        DROP _STM-DFT-G @ _STM-DFT-I @ _STM-FEED-HELD-NTH _SFH-GEN + !
    ELSE
        _STM-DF-COMPLETE
    THEN ;

:NONAME  ( -- )
    _STM-FEED-HELD-N 0= IF EXIT THEN
    _STM-DLOG SDLOG-GEN@ _STM-DFT-G !
    _STM-FEED-HELD-N
    BEGIN DUP WHILE
        1- DUP _STM-DFT-I !
        _STM-DFT-I @ _STM-FEED-HELD-NTH
        DUP _SFH-REQ + @ CBR-CANCEL-REQUESTED? IF
            DROP CBUS-S-CANCELLED _STM-DF-COMPLETE
        ELSE
            _SFH-GEN + @ _STM-DFT-G @ <> IF _STM-DF-ANSWER THEN
        THEN
    REPEAT
    DROP ;
IS _STM-DLOG-FEEDS-TICK

:NONAME  ( -- )
    BEGIN _STM-FEED-HELD-N DUP WHILE
        1- _STM-DFT-I ! CBUS-S-CANCELLED _STM-DF-COMPLETE
    REPEAT
    DROP
    _STM-FEED-HELD _SFH-SIZE RTAB-FREE ;
IS _STM-DLOG-FEEDS-CLOSE

\ A Streams capability, before its own fields.  Its results are pages,
\ items, drafts and connectors, with no bound of their own.
: _STM-CAP-COMMON  ( cap -- )
    DUP CAP-DESC-INIT CAP-F-NEEDS-TARGET OVER CAP.FLAGS !
    CAP-RESULT-ANY SWAP CAP.MAX-RESULT ! ;
VARIABLE _STM-MD-C
VARIABLE _STM-MD-K
VARIABLE _STM-MD-IA
VARIABLE _STM-MD-IU
VARIABLE _STM-MD-TA
VARIABLE _STM-MD-TU
VARIABLE _STM-MD-DA
VARIABLE _STM-MD-DU
: _STM-CAP-META  ( cap kind id-a id-u title-a title-u desc-a desc-u -- )
    _STM-MD-DU ! _STM-MD-DA ! _STM-MD-TU ! _STM-MD-TA !
    _STM-MD-IU ! _STM-MD-IA ! _STM-MD-K ! _STM-MD-C !
    _STM-MD-C @ _STM-CAP-COMMON
    _STM-MD-K @ _STM-MD-C @ CAP.KIND !
    _STM-MD-IA @ _STM-MD-C @ CAP.ID-A !
    _STM-MD-IU @ _STM-MD-C @ CAP.ID-U !
    _STM-MD-TA @ _STM-MD-C @ CAP.TITLE-A !
    _STM-MD-TU @ _STM-MD-C @ CAP.TITLE-U !
    _STM-MD-DA @ _STM-MD-C @ CAP.DESC-A !
    _STM-MD-DU @ _STM-MD-C @ CAP.DESC-U ! ;

VARIABLE _STM-SF-A
VARIABLE _STM-SF-U
VARIABLE _STM-SF-S
VARIABLE _STM-SF-F
VARIABLE _STM-SF-D
: _STM-SCHEMA-FIELD!  ( key-a key-u schema flags field -- )
    _STM-SF-D ! _STM-SF-F ! _STM-SF-S ! _STM-SF-U ! _STM-SF-A !
    _STM-SF-D @ CS-FIELD-SIZE 0 FILL
    _STM-SF-A @ _STM-SF-D @ CSF.KEY-A !
    _STM-SF-U @ _STM-SF-D @ CSF.KEY-U !
    _STM-SF-S @ _STM-SF-D @ CSF.SCHEMA !
    _STM-SF-F @ _STM-SF-D @ CSF.FLAGS ! ;

VARIABLE _STM-SM-F
VARIABLE _STM-SM-N
VARIABLE _STM-SM-S
: _STM-MAP-SCHEMA!  ( fields count schema -- )
    _STM-SM-S ! _STM-SM-N ! _STM-SM-F !
    _STM-SM-S @ CS-INIT CV-T-MAP _STM-SM-S @ CS-ALLOW!
    _STM-SM-N @ _STM-SM-S @ CS-MAX-LEN!
    _STM-SM-F @ _STM-SM-S @ CS.FIELDS !
    _STM-SM-N @ _STM-SM-S @ CS.FIELD-N ! ;

VARIABLE _STM-SS-N
VARIABLE _STM-SS-S
: _STM-STRING-SCHEMA!  ( max-len schema -- )
    CSC-UTF8! ;

: _STM-SCHEMA-SETUP  ( -- )
    _STM-NULL-SCHEMA CSC-NULL!
    _STM-BOOL-SCHEMA CSC-BOOL!
    _STM-COUNT-SCHEMA CSC-NONNEG-INT!
    \ This field historically admits zero, so it deliberately does not use
    \ the positive semantic-revision initializer.
    _STM-REVISION-SCHEMA CSC-NONNEG-INT!
    128 _STM-META-SCHEMA _STM-STRING-SCHEMA!
    _STM-ACTION-CAP _STM-REASON-SCHEMA _STM-STRING-SCHEMA!
    AT-HANDLE-LENGTH-MAX 1+ _STM-UNRESOLVED-SCHEMA _STM-STRING-SCHEMA!
    BFM-CID-CAP _STM-CID-SCHEMA _STM-STRING-SCHEMA!
    BFM-DID-CAP _STM-DID-SCHEMA _STM-STRING-SCHEMA!
    BFM-HANDLE-CAP _STM-HANDLE-SCHEMA _STM-STRING-SCHEMA!
    BFM-DISPLAY-CAP _STM-DISPLAY-SCHEMA _STM-STRING-SCHEMA!
    BFM-TEXT-CAP _STM-TEXT-SCHEMA _STM-STRING-SCHEMA!
    _STM-CAP-DATETIME-MAX _STM-DATETIME-SCHEMA _STM-STRING-SCHEMA!
    _STM-QUERY-CAP _STM-QUERY-SCHEMA _STM-STRING-SCHEMA!
    STREAMS-PUBLIC-ACTOR-CAPACITY
        _STM-ACTOR-SCHEMA _STM-STRING-SCHEMA!

    _STM-RESOURCE-SCHEMA CS-INIT
    CV-T-RESOURCE _STM-RESOURCE-SCHEMA CS-ALLOW!
    BFM-URI-CAP _STM-RESOURCE-SCHEMA CS-MAX-LEN!
    _STM-NULLABLE-RESOURCE-SCHEMA CS-INIT
    CV-T-NULL CS-TYPE-BIT CV-T-RESOURCE CS-TYPE-BIT OR
        _STM-NULLABLE-RESOURCE-SCHEMA CS-ALLOW-MASK!
    BFM-URI-CAP _STM-NULLABLE-RESOURCE-SCHEMA CS-MAX-LEN!
    _STM-CURSOR-SCHEMA CS-INIT
    CV-T-NULL CS-TYPE-BIT CV-T-STRING CS-TYPE-BIT OR
        _STM-CURSOR-SCHEMA CS-ALLOW-MASK!
    _STM-CAP-CURSOR-MAX _STM-CURSOR-SCHEMA CS-MAX-LEN!
    _STM-NULLABLE-META-SCHEMA CS-INIT
    CV-T-NULL CS-TYPE-BIT CV-T-STRING CS-TYPE-BIT OR
        _STM-NULLABLE-META-SCHEMA CS-ALLOW-MASK!
    128 _STM-NULLABLE-META-SCHEMA CS-MAX-LEN!

    S" did" _STM-DID-SCHEMA CSF-F-REQUIRED
        _STM-AUTHOR-FIELDS _STM-SCHEMA-FIELD!
    S" handle" _STM-HANDLE-SCHEMA CSF-F-REQUIRED
        _STM-AUTHOR-FIELDS CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    S" display_name" _STM-DISPLAY-SCHEMA CSF-F-REQUIRED
        _STM-AUTHOR-FIELDS CS-FIELD-SIZE 2 * + _STM-SCHEMA-FIELD!
    _STM-AUTHOR-FIELDS 3 _STM-AUTHOR-SCHEMA _STM-MAP-SCHEMA!

    S" likes" _STM-COUNT-SCHEMA CSF-F-REQUIRED
        _STM-COUNTS-FIELDS _STM-SCHEMA-FIELD!
    S" reposts" _STM-COUNT-SCHEMA CSF-F-REQUIRED
        _STM-COUNTS-FIELDS CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    S" replies" _STM-COUNT-SCHEMA CSF-F-REQUIRED
        _STM-COUNTS-FIELDS CS-FIELD-SIZE 2 * + _STM-SCHEMA-FIELD!
    _STM-COUNTS-FIELDS 3 _STM-COUNTS-SCHEMA _STM-MAP-SCHEMA!

    S" root" _STM-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-REPLY-FIELDS _STM-SCHEMA-FIELD!
    S" parent" _STM-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-REPLY-FIELDS CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    _STM-REPLY-SCHEMA CS-INIT
    CV-T-NULL CS-TYPE-BIT CV-T-MAP CS-TYPE-BIT OR
        _STM-REPLY-SCHEMA CS-ALLOW-MASK!
    2 _STM-REPLY-SCHEMA CS-MAX-LEN!
    _STM-REPLY-FIELDS _STM-REPLY-SCHEMA CS.FIELDS !
    2 _STM-REPLY-SCHEMA CS.FIELD-N !

    S" resource" _STM-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-ITEM-FIELDS _STM-SCHEMA-FIELD!
    S" provider" _STM-META-SCHEMA CSF-F-REQUIRED
        _STM-ITEM-FIELDS CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    S" provenance" _STM-META-SCHEMA CSF-F-REQUIRED
        _STM-ITEM-FIELDS CS-FIELD-SIZE 2 * + _STM-SCHEMA-FIELD!
    S" cid" _STM-CID-SCHEMA CSF-F-REQUIRED
        _STM-ITEM-FIELDS CS-FIELD-SIZE 3 * + _STM-SCHEMA-FIELD!
    S" author" _STM-AUTHOR-SCHEMA CSF-F-REQUIRED
        _STM-ITEM-FIELDS CS-FIELD-SIZE 4 * + _STM-SCHEMA-FIELD!
    S" text" _STM-TEXT-SCHEMA CSF-F-REQUIRED
        _STM-ITEM-FIELDS CS-FIELD-SIZE 5 * + _STM-SCHEMA-FIELD!
    S" created_at" _STM-DATETIME-SCHEMA CSF-F-REQUIRED
        _STM-ITEM-FIELDS CS-FIELD-SIZE 6 * + _STM-SCHEMA-FIELD!
    S" indexed_at" _STM-DATETIME-SCHEMA CSF-F-REQUIRED
        _STM-ITEM-FIELDS CS-FIELD-SIZE 7 * + _STM-SCHEMA-FIELD!
    S" counts" _STM-COUNTS-SCHEMA CSF-F-REQUIRED
        _STM-ITEM-FIELDS CS-FIELD-SIZE 8 * + _STM-SCHEMA-FIELD!
    S" reply" _STM-REPLY-SCHEMA CSF-F-REQUIRED
        _STM-ITEM-FIELDS CS-FIELD-SIZE 9 * + _STM-SCHEMA-FIELD!
    S" reason" _STM-META-SCHEMA CSF-F-REQUIRED
        _STM-ITEM-FIELDS CS-FIELD-SIZE 10 * + _STM-SCHEMA-FIELD!
    _STM-ITEM-FIELDS 11 _STM-ITEM-SCHEMA _STM-MAP-SCHEMA!
    _STM-RESOURCE-LIST-SCHEMA CS-INIT
    CV-T-LIST _STM-RESOURCE-LIST-SCHEMA CS-ALLOW!
    STREAMS-PAGE-ITEMS _STM-RESOURCE-LIST-SCHEMA CS-MAX-LEN!
    _STM-RESOURCE-SCHEMA _STM-RESOURCE-LIST-SCHEMA CS.ITEM !

    _STM-ANY-TEXT-SCHEMA CS-INIT
    CV-T-STRING _STM-ANY-TEXT-SCHEMA CS-ALLOW!
    _STM-INT-SCHEMA CS-INIT
    CV-T-INT _STM-INT-SCHEMA CS-ALLOW!

    \ The lists the queries take and answer hold at most what a value's
    \ list holds, so a provider's tool shows their bound.
    _STM-CONNECTOR-LIST-SCHEMA CS-INIT
    CV-T-LIST _STM-CONNECTOR-LIST-SCHEMA CS-ALLOW!
    CV-MAX-CONTAINER-LEN _STM-CONNECTOR-LIST-SCHEMA CS-MAX-LEN!
    _STM-RESOURCE-SCHEMA _STM-CONNECTOR-LIST-SCHEMA CS.ITEM !
    S" resource" _STM-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-EVENT-REF-FIELDS _STM-SCHEMA-FIELD!
    S" source" _STM-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-EVENT-REF-FIELDS CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    _STM-EVENT-REF-FIELDS 2 _STM-EVENT-REF-SCHEMA _STM-MAP-SCHEMA!
    _STM-EVENT-LIST-SCHEMA CS-INIT
    CV-T-LIST _STM-EVENT-LIST-SCHEMA CS-ALLOW!
    CV-MAX-CONTAINER-LEN _STM-EVENT-LIST-SCHEMA CS-MAX-LEN!
    _STM-EVENT-REF-SCHEMA _STM-EVENT-LIST-SCHEMA CS.ITEM !
    \ A query of sources or of events names the sources it asks about:
    \ a list of their connector resources, or null for every source.
    _STM-NULLABLE-SOURCES-SCHEMA CS-INIT
    CV-T-NULL CS-TYPE-BIT CV-T-LIST CS-TYPE-BIT OR
        _STM-NULLABLE-SOURCES-SCHEMA CS-ALLOW-MASK!
    CV-MAX-CONTAINER-LEN _STM-NULLABLE-SOURCES-SCHEMA CS-MAX-LEN!
    _STM-RESOURCE-SCHEMA _STM-NULLABLE-SOURCES-SCHEMA CS.ITEM !
    S" sources" _STM-NULLABLE-SOURCES-SCHEMA CSF-F-REQUIRED
        _STM-SOURCES-QUERY-FIELDS _STM-SCHEMA-FIELD!
    _STM-SOURCES-QUERY-FIELDS 1 _STM-SOURCES-QUERY-SCHEMA _STM-MAP-SCHEMA!

    S" resource" _STM-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-CONNECTOR-FIELDS _STM-SCHEMA-FIELD!
    S" revision" _STM-REVISION-SCHEMA CSF-F-REQUIRED
        _STM-CONNECTOR-FIELDS CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    S" label" _STM-ANY-TEXT-SCHEMA CSF-F-REQUIRED
        _STM-CONNECTOR-FIELDS CS-FIELD-SIZE 2 * + _STM-SCHEMA-FIELD!
    S" kind" _STM-META-SCHEMA CSF-F-REQUIRED
        _STM-CONNECTOR-FIELDS CS-FIELD-SIZE 3 * + _STM-SCHEMA-FIELD!
    S" enabled" _STM-BOOL-SCHEMA CSF-F-REQUIRED
        _STM-CONNECTOR-FIELDS CS-FIELD-SIZE 4 * + _STM-SCHEMA-FIELD!
    S" refresh_on_open" _STM-BOOL-SCHEMA CSF-F-REQUIRED
        _STM-CONNECTOR-FIELDS CS-FIELD-SIZE 5 * + _STM-SCHEMA-FIELD!
    S" state" _STM-META-SCHEMA CSF-F-REQUIRED
        _STM-CONNECTOR-FIELDS CS-FIELD-SIZE 6 * + _STM-SCHEMA-FIELD!
    S" last_outcome" _STM-META-SCHEMA CSF-F-REQUIRED
        _STM-CONNECTOR-FIELDS CS-FIELD-SIZE 7 * + _STM-SCHEMA-FIELD!
    S" last_detail" _STM-INT-SCHEMA CSF-F-REQUIRED
        _STM-CONNECTOR-FIELDS CS-FIELD-SIZE 8 * + _STM-SCHEMA-FIELD!
    S" refreshed_at_ms" _STM-COUNT-SCHEMA CSF-F-REQUIRED
        _STM-CONNECTOR-FIELDS CS-FIELD-SIZE 9 * + _STM-SCHEMA-FIELD!
    S" item_count" _STM-COUNT-SCHEMA CSF-F-REQUIRED
        _STM-CONNECTOR-FIELDS CS-FIELD-SIZE 10 * + _STM-SCHEMA-FIELD!
    S" latest_title" _STM-ANY-TEXT-SCHEMA CSF-F-REQUIRED
        _STM-CONNECTOR-FIELDS CS-FIELD-SIZE 11 * + _STM-SCHEMA-FIELD!
    _STM-CONNECTOR-FIELDS 12 _STM-CONNECTOR-SCHEMA _STM-MAP-SCHEMA!

    S" resource" _STM-NULLABLE-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-CONFIGURE-FIELDS _STM-SCHEMA-FIELD!
    S" label" _STM-ANY-TEXT-SCHEMA CSF-F-REQUIRED
        _STM-CONFIGURE-FIELDS CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    S" url" _STM-ANY-TEXT-SCHEMA CSF-F-REQUIRED
        _STM-CONFIGURE-FIELDS CS-FIELD-SIZE 2 * + _STM-SCHEMA-FIELD!
    S" refresh_on_open" _STM-BOOL-SCHEMA CSF-F-REQUIRED
        _STM-CONFIGURE-FIELDS CS-FIELD-SIZE 3 * + _STM-SCHEMA-FIELD!
    _STM-CONFIGURE-FIELDS 4 _STM-CONFIGURE-SCHEMA _STM-MAP-SCHEMA!

    S" resource" _STM-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-SET-ENABLED-FIELDS _STM-SCHEMA-FIELD!
    S" enabled" _STM-BOOL-SCHEMA CSF-F-REQUIRED
        _STM-SET-ENABLED-FIELDS CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    _STM-SET-ENABLED-FIELDS 2 _STM-SET-ENABLED-SCHEMA _STM-MAP-SCHEMA!

    S" resource" _STM-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-EVENT-FIELDS-SCHEMA _STM-SCHEMA-FIELD!
    S" source" _STM-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-EVENT-FIELDS-SCHEMA CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    S" source_label" _STM-ANY-TEXT-SCHEMA CSF-F-REQUIRED
        _STM-EVENT-FIELDS-SCHEMA CS-FIELD-SIZE 2 * + _STM-SCHEMA-FIELD!
    S" mark" _STM-META-SCHEMA CSF-F-REQUIRED
        _STM-EVENT-FIELDS-SCHEMA CS-FIELD-SIZE 3 * + _STM-SCHEMA-FIELD!
    S" title" _STM-ANY-TEXT-SCHEMA CSF-F-REQUIRED
        _STM-EVENT-FIELDS-SCHEMA CS-FIELD-SIZE 4 * + _STM-SCHEMA-FIELD!
    S" link" _STM-ANY-TEXT-SCHEMA CSF-F-REQUIRED
        _STM-EVENT-FIELDS-SCHEMA CS-FIELD-SIZE 5 * + _STM-SCHEMA-FIELD!
    S" published" _STM-ANY-TEXT-SCHEMA CSF-F-REQUIRED
        _STM-EVENT-FIELDS-SCHEMA CS-FIELD-SIZE 6 * + _STM-SCHEMA-FIELD!
    S" first_listed_ms" _STM-COUNT-SCHEMA CSF-F-REQUIRED
        _STM-EVENT-FIELDS-SCHEMA CS-FIELD-SIZE 7 * + _STM-SCHEMA-FIELD!
    S" body" _STM-ANY-TEXT-SCHEMA CSF-F-REQUIRED
        _STM-EVENT-FIELDS-SCHEMA CS-FIELD-SIZE 8 * + _STM-SCHEMA-FIELD!
    _STM-EVENT-FIELDS-SCHEMA 9 _STM-EVENT-SCHEMA _STM-MAP-SCHEMA!

    S" query" _STM-QUERY-SCHEMA CSF-F-REQUIRED
        _STM-EVENT-SEARCH-FIELDS _STM-SCHEMA-FIELD!
    S" scope" _STM-META-SCHEMA CSF-F-REQUIRED
        _STM-EVENT-SEARCH-FIELDS CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    S" items" _STM-EVENT-LIST-SCHEMA CSF-F-REQUIRED
        _STM-EVENT-SEARCH-FIELDS CS-FIELD-SIZE 2 * + _STM-SCHEMA-FIELD!
    _STM-EVENT-SEARCH-FIELDS 3 _STM-EVENT-SEARCH-SCHEMA _STM-MAP-SCHEMA!

    S" resource" _STM-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-FEED-FIELDS _STM-SCHEMA-FIELD!
    S" provider" _STM-META-SCHEMA CSF-F-REQUIRED
        _STM-FEED-FIELDS CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    S" provenance" _STM-META-SCHEMA CSF-F-REQUIRED
        _STM-FEED-FIELDS CS-FIELD-SIZE 2 * + _STM-SCHEMA-FIELD!
    S" state" _STM-META-SCHEMA CSF-F-REQUIRED
        _STM-FEED-FIELDS CS-FIELD-SIZE 3 * + _STM-SCHEMA-FIELD!
    S" cursor" _STM-CURSOR-SCHEMA CSF-F-REQUIRED
        _STM-FEED-FIELDS CS-FIELD-SIZE 4 * + _STM-SCHEMA-FIELD!
    S" items" _STM-RESOURCE-LIST-SCHEMA CSF-F-REQUIRED
        _STM-FEED-FIELDS CS-FIELD-SIZE 5 * + _STM-SCHEMA-FIELD!
    S" request_generation" _STM-REVISION-SCHEMA CSF-F-REQUIRED
        _STM-FEED-FIELDS CS-FIELD-SIZE 6 * + _STM-SCHEMA-FIELD!
    _STM-FEED-FIELDS 7 _STM-FEED-SCHEMA _STM-MAP-SCHEMA!

    S" focus" _STM-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-THREAD-FIELDS _STM-SCHEMA-FIELD!
    S" root" _STM-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-THREAD-FIELDS CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    S" complete" _STM-BOOL-SCHEMA CSF-F-REQUIRED
        _STM-THREAD-FIELDS CS-FIELD-SIZE 2 * + _STM-SCHEMA-FIELD!
    S" provenance" _STM-META-SCHEMA CSF-F-REQUIRED
        _STM-THREAD-FIELDS CS-FIELD-SIZE 3 * + _STM-SCHEMA-FIELD!
    S" items" _STM-RESOURCE-LIST-SCHEMA CSF-F-REQUIRED
        _STM-THREAD-FIELDS CS-FIELD-SIZE 4 * + _STM-SCHEMA-FIELD!
    _STM-THREAD-FIELDS 5 _STM-THREAD-SCHEMA _STM-MAP-SCHEMA!

    S" query" _STM-QUERY-SCHEMA CSF-F-REQUIRED
        _STM-SEARCH-FIELDS _STM-SCHEMA-FIELD!
    S" scope" _STM-META-SCHEMA CSF-F-REQUIRED
        _STM-SEARCH-FIELDS CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    S" items" _STM-RESOURCE-LIST-SCHEMA CSF-F-REQUIRED
        _STM-SEARCH-FIELDS CS-FIELD-SIZE 2 * + _STM-SCHEMA-FIELD!
    _STM-SEARCH-FIELDS 3 _STM-SEARCH-SCHEMA _STM-MAP-SCHEMA!

    \ A send: the destination's locator, the version by its resource,
    \ domain revision and content digest, and the version's text, which
    \ the destination's profile bounds.
    _STM-DIGEST-SCHEMA CS-INIT
    CV-T-STRING CS-TYPE-BIT _STM-DIGEST-SCHEMA CS-ALLOW-MASK!
    SHA3-256-HEX-LEN _STM-DIGEST-SCHEMA CS-MAX-LEN!
    SPDEST-BYTES _STM-POST-TEXT-SCHEMA _STM-STRING-SCHEMA!
    S" destination" QLOC-VALUE-SCHEMA CSF-F-REQUIRED
        _STM-SEND-FIELDS _STM-SCHEMA-FIELD!
    XVER-RESOURCE$ _STM-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-SEND-FIELDS CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    XVER-REVISION$ _STM-REVISION-SCHEMA CSF-F-REQUIRED
        _STM-SEND-FIELDS CS-FIELD-SIZE 2 * + _STM-SCHEMA-FIELD!
    XVER-DIGEST$ _STM-DIGEST-SCHEMA CSF-F-REQUIRED
        _STM-SEND-FIELDS CS-FIELD-SIZE 3 * + _STM-SCHEMA-FIELD!
    XVER-CONTENT$ _STM-POST-TEXT-SCHEMA CSF-F-REQUIRED
        _STM-SEND-FIELDS CS-FIELD-SIZE 4 * + _STM-SCHEMA-FIELD!
    _STM-SEND-FIELDS 5 _STM-SEND-SCHEMA _STM-MAP-SCHEMA!
    S" delivery" QLOC-VALUE-SCHEMA CSF-F-REQUIRED
        _STM-SENT-FIELDS _STM-SCHEMA-FIELD!
    _STM-SENT-FIELDS 1 _STM-SENT-SCHEMA _STM-MAP-SCHEMA!
    S" state" _STM-META-SCHEMA CSF-F-REQUIRED
        _STM-DELIVERY-FIELDS _STM-SCHEMA-FIELD!
    S" reason" _STM-REASON-SCHEMA 0
        _STM-DELIVERY-FIELDS CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    S" unresolved" _STM-UNRESOLVED-SCHEMA 0
        _STM-DELIVERY-FIELDS CS-FIELD-SIZE 2 * + _STM-SCHEMA-FIELD!
    _STM-DELIVERY-FIELDS 3 _STM-DELIVERY-SCHEMA _STM-MAP-SCHEMA!

    \ Delivery change feed (org.akashic.interop.change-feed.v1).
    SDLOG-URI-MAX _STM-DELIV-URI-SCHEMA _STM-STRING-SCHEMA!
    S" connector" _STM-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-DELIV-Q-IN-FIELDS _STM-SCHEMA-FIELD!
    _STM-DELIV-Q-IN-FIELDS CS-FIELD-SIZE + CFEED-INPUT-FIELDS
    _STM-DELIV-Q-IN-FIELDS CFEED-INPUT-N 1+ _STM-DELIV-Q-IN-SCHEMA
        _STM-MAP-SCHEMA!
    _STM-DELIV-CHANGE-FIELDS CFEED-CHANGE-FIELDS
    S" content_digest" _STM-DIGEST-SCHEMA CSF-F-REQUIRED
        _STM-DELIV-CHANGE-FIELDS CFEED-CHANGE-N CS-FIELD-SIZE * +
        _STM-SCHEMA-FIELD!
    S" delivery" _STM-RESOURCE-SCHEMA CSF-F-REQUIRED
        _STM-DELIV-CHANGE-FIELDS CFEED-CHANGE-N 1+ CS-FIELD-SIZE * +
        _STM-SCHEMA-FIELD!
    S" uri" _STM-DELIV-URI-SCHEMA CSF-F-REQUIRED
        _STM-DELIV-CHANGE-FIELDS CFEED-CHANGE-N 2 + CS-FIELD-SIZE * +
        _STM-SCHEMA-FIELD!
    _STM-DELIV-CHANGE-FIELDS CFEED-CHANGE-N 3 + _STM-DELIV-CHANGE-SCHEMA
        _STM-MAP-SCHEMA!
    _STM-DELIV-CHANGE-SCHEMA SDLOG-PAGE-MAX _STM-DELIV-Q-OUT-FIELDS
        _STM-DELIV-Q-LIST-SCHEMA _STM-DELIV-Q-OUT-SCHEMA CFEED-ANSWER-SCHEMA

    S" actor" _STM-ACTOR-SCHEMA CSF-F-REQUIRED
        _STM-REFRESH-ACK-FIELDS _STM-SCHEMA-FIELD!
    S" accepted" _STM-BOOL-SCHEMA CSF-F-REQUIRED
        _STM-REFRESH-ACK-FIELDS CS-FIELD-SIZE + _STM-SCHEMA-FIELD!
    S" request_generation" _STM-REVISION-SCHEMA CSF-F-REQUIRED
        _STM-REFRESH-ACK-FIELDS CS-FIELD-SIZE 2 * + _STM-SCHEMA-FIELD!
    S" state" _STM-META-SCHEMA CSF-F-REQUIRED
        _STM-REFRESH-ACK-FIELDS CS-FIELD-SIZE 3 * + _STM-SCHEMA-FIELD!
    _STM-REFRESH-ACK-FIELDS 4 _STM-REFRESH-ACK-SCHEMA
        _STM-MAP-SCHEMA! ;

_STM-BURROW-BUILD? [IF]

: _STM-BURROW-CAP-SETUP  ( -- )
    ['] _STM-BURROW-CAP-MANAGER@
    ['] _STM-BURROW-CAP-INVALIDATE
        STREAMS-BURROW-CAPABILITY-BIND
    STREAMS-BURROW-APPLET-CAPABILITIES-SETUP
    STREAMS-BURROW-APPLET-CAPABILITIES
        STREAMS-CAP-BURROW-CREATE
        STREAMS-BURROW-APPLET-CAPABILITY-COUNT CAP-DESC * MOVE ;

[ELSE]

: _STM-BURROW-CAP-SETUP  ( -- ) ;

[THEN]

: _STM-CAP-SETUP  ( -- )
    _STM-SCHEMA-SETUP

    STREAMS-CAP-SELECTION CAP-K-RESOURCE
    S" streams.selection.current" S" Current item" S" Read the selected retained item resource if present"
    _STM-CAP-META
    _STM-NULL-SCHEMA STREAMS-CAP-SELECTION CAP.IN-SCHEMA !
    _STM-NULLABLE-RESOURCE-SCHEMA STREAMS-CAP-SELECTION CAP.OUT-SCHEMA !
    CAP-E-OBSERVE STREAMS-CAP-SELECTION CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR CAP-F-CONTEXT-DEFAULT OR STREAMS-CAP-SELECTION CAP.FLAGS !
    ['] _STM-CAP-SELECTION-H STREAMS-CAP-SELECTION CAP.HANDLER-XT !

    STREAMS-CAP-ITEM CAP-K-RESOURCE
    S" streams.item.read" S" Read item" S" Read the canonical bounded map for an explicit retained item"
    _STM-CAP-META _STM-RESOURCE-SCHEMA STREAMS-CAP-ITEM CAP.IN-SCHEMA !
    _STM-ITEM-SCHEMA STREAMS-CAP-ITEM CAP.OUT-SCHEMA ! CAP-E-OBSERVE STREAMS-CAP-ITEM CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR STREAMS-CAP-ITEM CAP.FLAGS !
    ['] _STM-CAP-ITEM-H STREAMS-CAP-ITEM CAP.HANDLER-XT !

    STREAMS-CAP-THREAD CAP-K-RESOURCE
    S" streams.thread.read" S" Read context" S" Read ordered resources from the retained partial context of an explicit item"
    _STM-CAP-META _STM-RESOURCE-SCHEMA STREAMS-CAP-THREAD CAP.IN-SCHEMA !
    _STM-THREAD-SCHEMA STREAMS-CAP-THREAD CAP.OUT-SCHEMA ! CAP-E-OBSERVE STREAMS-CAP-THREAD CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR STREAMS-CAP-THREAD CAP.FLAGS !
    ['] _STM-CAP-THREAD-H STREAMS-CAP-THREAD CAP.HANDLER-XT !

    STREAMS-CAP-FEED CAP-K-RESOURCE
    S" streams.feed.read" S" Read feed" S" Read the bounded retained item-resource page and refresh state"
    _STM-CAP-META _STM-NULL-SCHEMA STREAMS-CAP-FEED CAP.IN-SCHEMA !
    _STM-FEED-SCHEMA STREAMS-CAP-FEED CAP.OUT-SCHEMA ! CAP-E-OBSERVE STREAMS-CAP-FEED CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR STREAMS-CAP-FEED CAP.FLAGS !
    ['] _STM-CAP-FEED-H STREAMS-CAP-FEED CAP.HANDLER-XT !

    STREAMS-CAP-SEARCH CAP-K-RESOURCE
    S" streams.search.local" S" Search retained feed" S" Find retained item resources by author and text"
    _STM-CAP-META _STM-QUERY-SCHEMA STREAMS-CAP-SEARCH CAP.IN-SCHEMA !
    _STM-SEARCH-SCHEMA STREAMS-CAP-SEARCH CAP.OUT-SCHEMA ! CAP-E-OBSERVE STREAMS-CAP-SEARCH CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR STREAMS-CAP-SEARCH CAP.FLAGS !
    ['] _STM-CAP-SEARCH-H STREAMS-CAP-SEARCH CAP.HANDLER-XT !

    STREAMS-CAP-DESTINATION-SEND CAP-K-COMMAND
    S" streams.destination.send" S" Send to destination"
        S" Send or publish an exact version of a document, which the person reviewed and approved, to a bound Streams destination"
    _STM-CAP-META
    _STM-SEND-SCHEMA STREAMS-CAP-DESTINATION-SEND CAP.IN-SCHEMA !
    _STM-SENT-SCHEMA STREAMS-CAP-DESTINATION-SEND CAP.OUT-SCHEMA !
    \ A post leaves the machine, and the outbox keeps it.
    CAP-E-EXTERNAL CAP-E-PERSIST OR
        STREAMS-CAP-DESTINATION-SEND CAP.EFFECTS !
    ['] _STM-CAP-SEND-H STREAMS-CAP-DESTINATION-SEND CAP.HANDLER-XT !
    ['] _STM-CAP-SEND-PREVIEW STREAMS-CAP-DESTINATION-SEND CAP.PREVIEW-XT !

    STREAMS-CAP-DELIVERY-READ CAP-K-RESOURCE
    S" streams.delivery.read" S" Read a post's delivery"
        S" Read how a post Streams took goes: looking up mentions, queued, sending, delivered, uncertain or failed, with why a post failed before the outbox"
    _STM-CAP-META
    QLOC-VALUE-SCHEMA STREAMS-CAP-DELIVERY-READ CAP.IN-SCHEMA !
    _STM-DELIVERY-SCHEMA STREAMS-CAP-DELIVERY-READ CAP.OUT-SCHEMA !
    CAP-E-OBSERVE STREAMS-CAP-DELIVERY-READ CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR
        STREAMS-CAP-DELIVERY-READ CAP.FLAGS !
    \ The longest answer: a post failed before the outbox, its state, its
    \ reason and the handle, the longest, as unresolved, in 65 bytes of
    \ keys, quotes and words.
    AT-HANDLE-LENGTH-MAX 2* 65 + STREAMS-CAP-DELIVERY-READ CAP.MAX-RESULT !
    ['] _STM-CAP-DELIVERY-H STREAMS-CAP-DELIVERY-READ CAP.HANDLER-XT !

    STREAMS-CAP-FEED-REFRESH CAP-K-COMMAND
    S" streams.feed.refresh" S" Refresh public feed"
        S" Start an explicit public Bluesky author-feed request and return only its start acknowledgement"
    _STM-CAP-META
    _STM-ACTOR-SCHEMA STREAMS-CAP-FEED-REFRESH CAP.IN-SCHEMA !
    _STM-REFRESH-ACK-SCHEMA STREAMS-CAP-FEED-REFRESH CAP.OUT-SCHEMA !
    CAP-E-EXTERNAL STREAMS-CAP-FEED-REFRESH CAP.EFFECTS !
    ['] _STM-CAP-FEED-REFRESH-H
        STREAMS-CAP-FEED-REFRESH CAP.HANDLER-XT !

    STREAMS-CAP-CONNECTOR-QUERY CAP-K-RESOURCE
    S" streams.connector.query" S" List sources"
        S" Return the connector resources of the feed sources it names under sources, every source for null, without fetching"
    _STM-CAP-META
    _STM-SOURCES-QUERY-SCHEMA STREAMS-CAP-CONNECTOR-QUERY CAP.IN-SCHEMA !
    _STM-CONNECTOR-LIST-SCHEMA STREAMS-CAP-CONNECTOR-QUERY CAP.OUT-SCHEMA !
    CAP-E-OBSERVE STREAMS-CAP-CONNECTOR-QUERY CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR
        STREAMS-CAP-CONNECTOR-QUERY CAP.FLAGS !
    ['] _STM-CAP-CONNECTOR-QUERY-H
        STREAMS-CAP-CONNECTOR-QUERY CAP.HANDLER-XT !

    STREAMS-CAP-CONNECTOR-READ CAP-K-RESOURCE
    S" streams.connector.read" S" Read source"
        S" Read a feed source's label, settings and last refresh, without its URL or a fetch"
    _STM-CAP-META
    _STM-RESOURCE-SCHEMA STREAMS-CAP-CONNECTOR-READ CAP.IN-SCHEMA !
    _STM-CONNECTOR-SCHEMA STREAMS-CAP-CONNECTOR-READ CAP.OUT-SCHEMA !
    CAP-E-OBSERVE STREAMS-CAP-CONNECTOR-READ CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR
        STREAMS-CAP-CONNECTOR-READ CAP.FLAGS !
    ['] _STM-CAP-CONNECTOR-READ-H
        STREAMS-CAP-CONNECTOR-READ CAP.HANDLER-XT !

    STREAMS-CAP-CONNECTOR-CONFIGURE CAP-K-COMMAND
    S" streams.connector.configure" S" Configure source"
        S" Add a feed source, or give an exact source revision a new label, URL or refresh-on-open setting"
    _STM-CAP-META
    _STM-CONFIGURE-SCHEMA STREAMS-CAP-CONNECTOR-CONFIGURE CAP.IN-SCHEMA !
    _STM-CONNECTOR-SCHEMA STREAMS-CAP-CONNECTOR-CONFIGURE CAP.OUT-SCHEMA !
    CAP-E-MUTATE CAP-E-PERSIST OR
        STREAMS-CAP-CONNECTOR-CONFIGURE CAP.EFFECTS !
    ['] _STM-CAP-CONFIGURE-H
        STREAMS-CAP-CONNECTOR-CONFIGURE CAP.HANDLER-XT !

    STREAMS-CAP-CONNECTOR-SET-ENABLED CAP-K-COMMAND
    S" streams.connector.set-enabled" S" Set source enabled"
        S" Enable or disable an exact feed source revision without fetching"
    _STM-CAP-META
    _STM-SET-ENABLED-SCHEMA STREAMS-CAP-CONNECTOR-SET-ENABLED CAP.IN-SCHEMA !
    _STM-CONNECTOR-SCHEMA STREAMS-CAP-CONNECTOR-SET-ENABLED CAP.OUT-SCHEMA !
    CAP-E-MUTATE CAP-E-PERSIST OR
        STREAMS-CAP-CONNECTOR-SET-ENABLED CAP.EFFECTS !
    ['] _STM-CAP-SET-ENABLED-H
        STREAMS-CAP-CONNECTOR-SET-ENABLED CAP.HANDLER-XT !

    STREAMS-CAP-CONNECTOR-REFRESH CAP-K-COMMAND
    S" streams.connector.refresh" S" Refresh source"
        S" Queue a fetch of an exact enabled feed source revision through Desk's external I/O"
    _STM-CAP-META
    _STM-RESOURCE-SCHEMA STREAMS-CAP-CONNECTOR-REFRESH CAP.IN-SCHEMA !
    _STM-CONNECTOR-SCHEMA STREAMS-CAP-CONNECTOR-REFRESH CAP.OUT-SCHEMA !
    CAP-E-PERSIST CAP-E-EXTERNAL OR
        STREAMS-CAP-CONNECTOR-REFRESH CAP.EFFECTS !
    ['] _STM-CAP-REFRESH-H
        STREAMS-CAP-CONNECTOR-REFRESH CAP.HANDLER-XT !

    STREAMS-CAP-EVENT-QUERY CAP-K-RESOURCE
    S" streams.event.query" S" List items"
        S" Return the event references, each an event and its source, of the last refresh of the sources it names under sources, every source for null, newest first"
    _STM-CAP-META
    _STM-SOURCES-QUERY-SCHEMA STREAMS-CAP-EVENT-QUERY CAP.IN-SCHEMA !
    _STM-EVENT-LIST-SCHEMA STREAMS-CAP-EVENT-QUERY CAP.OUT-SCHEMA !
    CAP-E-OBSERVE STREAMS-CAP-EVENT-QUERY CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR
        STREAMS-CAP-EVENT-QUERY CAP.FLAGS !
    ['] _STM-CAP-EVENT-QUERY-H
        STREAMS-CAP-EVENT-QUERY CAP.HANDLER-XT !

    STREAMS-CAP-EVENT-READ CAP-K-RESOURCE
    S" streams.event.read" S" Read item"
        S" Read an item from a source's last refresh, named by its event and its source: its mark, title, link, time and body"
    _STM-CAP-META
    _STM-EVENT-REF-SCHEMA STREAMS-CAP-EVENT-READ CAP.IN-SCHEMA !
    _STM-EVENT-SCHEMA STREAMS-CAP-EVENT-READ CAP.OUT-SCHEMA !
    CAP-E-OBSERVE STREAMS-CAP-EVENT-READ CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR
        STREAMS-CAP-EVENT-READ CAP.FLAGS !
    ['] _STM-CAP-EVENT-READ-H
        STREAMS-CAP-EVENT-READ CAP.HANDLER-XT !

    STREAMS-CAP-EVENT-SEARCH CAP-K-RESOURCE
    S" streams.event.search" S" Search items"
        S" Find items of the sources' last refreshes by title, link and body"
    _STM-CAP-META
    _STM-QUERY-SCHEMA STREAMS-CAP-EVENT-SEARCH CAP.IN-SCHEMA !
    _STM-EVENT-SEARCH-SCHEMA STREAMS-CAP-EVENT-SEARCH CAP.OUT-SCHEMA !
    CAP-E-OBSERVE STREAMS-CAP-EVENT-SEARCH CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR
        STREAMS-CAP-EVENT-SEARCH CAP.FLAGS !
    ['] _STM-CAP-EVENT-SEARCH-H
        STREAMS-CAP-EVENT-SEARCH CAP.HANDLER-XT !

    STREAMS-CAP-DELIVERY-QUERY CAP-K-RESOURCE
    S" streams.delivery.query" S" Follow destination deliveries"
        S" List finished deliveries of one bound destination after a cursor, and wait for the next"
    _STM-CAP-META
    _STM-DELIV-Q-IN-SCHEMA STREAMS-CAP-DELIVERY-QUERY CAP.IN-SCHEMA !
    _STM-DELIV-Q-OUT-SCHEMA STREAMS-CAP-DELIVERY-QUERY CAP.OUT-SCHEMA !
    CAP-E-OBSERVE STREAMS-CAP-DELIVERY-QUERY CAP.EFFECTS !
    CAP-F-IDEMPOTENT CAP-F-NEEDS-TARGET OR
        STREAMS-CAP-DELIVERY-QUERY CAP.FLAGS !
    \ Wrapper + 15 commas (94B) + 16 changes at worst case (393B + 256*6 escaped uri = 1929B).
    30958 STREAMS-CAP-DELIVERY-QUERY CAP.MAX-RESULT !
    ['] _STM-CAP-DELIVERY-QUERY-H
        STREAMS-CAP-DELIVERY-QUERY CAP.HANDLER-XT !
    _STM-BURROW-CAP-SETUP ;

CREATE _STREAMS-COMP-DESC-RAW COMP-DESC 7 + ALLOT

: STREAMS-COMP-DESC  ( -- desc )
    _STREAMS-COMP-DESC-RAW 7 + -8 AND ;

VARIABLE _STM-COMP-SETUP-DESC

\ Intent INDEX: ID for CAP, declared by Streams' owner.
: _STM-INTENT!  ( cap id-a id-u index -- )
    STREAMS-INTENT DUP CINT-DESC-INIT >R
    R@ CINTD.ID-U ! R@ CINTD.ID-A !
    _STM-OWNER$ R@ CINTD.OWNER-U ! R@ CINTD.OWNER-A !
    R> CINTD.CAP ! ;

: STREAMS-COMP-SETUP  ( comp-desc -- )
    _STM-COMP-SETUP-DESC !
    _STM-CAP-SETUP _STM-COMP-SETUP-DESC @ COMP-DESC-INIT
    \ Streams keeps its sources' store, and its outbox, in its home.
    PLACES-NEED-HOME _STM-COMP-SETUP-DESC @ COMP.PLACE-NEEDS !
    S" org.akashic.streams"
        _STM-COMP-SETUP-DESC @ COMP.ID-U !
        _STM-COMP-SETUP-DESC @ COMP.ID-A !
    S" 0.5.0"
        _STM-COMP-SETUP-DESC @ COMP.VERSION-U !
        _STM-COMP-SETUP-DESC @ COMP.VERSION-A !
    _STM-STATE-SIZE _STM-COMP-SETUP-DESC @ COMP.STATE-SIZE !
    ['] _STM-STATE-FINI
        _STM-COMP-SETUP-DESC @ COMP.STATE-FINI-XT !
    STREAMS-CAPS _STM-COMP-SETUP-DESC @ COMP.CAPS-A !
    _STM-CAP-COUNT _STM-COMP-SETUP-DESC @ COMP.CAPS-N !
    STREAMS-CAP-DESTINATION-SEND S" resource.send" 0 _STM-INTENT!
    STREAMS-CAP-DELIVERY-READ S" delivery.read" 1 _STM-INTENT!
    STREAMS-INTENTS _STM-COMP-SETUP-DESC @ COMP.INTENTS-A !
    STREAMS-INTENT-COUNT _STM-COMP-SETUP-DESC @ COMP.INTENTS-N ! ;

: _STREAMS-COMP-SETUP  ( -- )
    STREAMS-COMP-DESC STREAMS-COMP-SETUP ;

VARIABLE _STM-ENTRY-COMP
VARIABLE _STM-ENTRY-DESC

: STREAMS-ENTRY-WITH-COMP  ( comp-desc app-desc -- )
    _STM-ENTRY-DESC ! _STM-ENTRY-COMP !
    _STM-ENTRY-DESC @ APP-DESC-INIT
    _STM-ENTRY-COMP @ _STM-ENTRY-DESC @ APP.COMP-DESC !
    ['] STREAMS-INIT-CB _STM-ENTRY-DESC @ APP.INIT-XT !
    ['] STREAMS-EVENT-CB _STM-ENTRY-DESC @ APP.EVENT-XT !
    ['] STREAMS-TICK-CB _STM-ENTRY-DESC @ APP.TICK-XT !
    ['] STREAMS-PAINT-CB _STM-ENTRY-DESC @ APP.PAINT-XT !
    ['] STREAMS-SHUTDOWN-CB _STM-ENTRY-DESC @ APP.SHUTDOWN-XT !
    ['] _STM-ACTIVATE _STM-ENTRY-DESC @ APP.ACTIVATE-XT !
    ['] STREAMS-REQUEST-CLOSE-CB
        _STM-ENTRY-DESC @ APP.REQUEST-CLOSE-XT !
    APP-F-TICK-WHEN-CLEAN _STM-ENTRY-DESC @ APP.FLAGS !
    S" tui/applets/streams/streams.uidl"
        _STM-ENTRY-DESC @ APP.UIDL-FILE-U !
        _STM-ENTRY-DESC @ APP.UIDL-FILE-A !
    0 _STM-ENTRY-DESC @ APP.WIDTH !
    0 _STM-ENTRY-DESC @ APP.HEIGHT !
    S" Streams"
        _STM-ENTRY-DESC @ APP.TITLE-U !
        _STM-ENTRY-DESC @ APP.TITLE-A ! ;

: STREAMS-ENTRY  ( desc -- )
    _STREAMS-COMP-SETUP
    STREAMS-COMP-DESC SWAP STREAMS-ENTRY-WITH-COMP ;

CREATE STREAMS-DESC APP-DESC ALLOT
: STREAMS-RUN  ( -- ) STREAMS-DESC STREAMS-ENTRY STREAMS-DESC ASHELL-RUN ;
