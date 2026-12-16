\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  streams/realize.f - Streams realizes what a Practice binds of it
\ =====================================================================
\  A Practice may bind a feed it follows: a source of the owner
\  org.akashic.streams, which the component org.akashic.streams runs.
\  Enrollment asks this realize word to realize it
\  (runtime/practice-realize.f).  The source is one of the feed sources
\  in the sources' store of the home of Streams' stores (feed-sources.f),
\  under a connector id drawn from the Practice's identity and the
\  binding's name (STREAMS-BOUND-SOURCE-ID), so the binding finds the
\  same source each time.  The binding's seed is the feed's URL, its url
\  key: a new source takes that URL and the binding's label, and does not
\  refresh as Streams opens until the person says so.  A source already
\  there is the person's and stays as it is.  The answer is the source's
\  identity locator: the owner STREAMS-OWNER$ and the connector id, the
\  identity of the connector resource Streams' capabilities name.
\
\  A Practice may also bind the place its posts go: a binding that takes
\  the role destination and has no seed is Streams' Bluesky destination,
\  the signed-in account's posting connector (bluesky-destination.f).
\  Its records are written once an account posts, so the word writes
\  nothing and answers the destination's identity locator, the same in
\  every Practice.
\
\  The image tool puts this module into an image's enrollment boot when
\  the image holds Streams' package; Desk's image itself does not load
\  it.
\ =====================================================================

PROVIDED akashic-streams-realize

REQUIRE ../../../runtime/practice-realize.f
REQUIRE ../../../runtime/resource-ref.f
REQUIRE ../../../utils/datetime.f
REQUIRE ../../../utils/fs/place-folder.f
REQUIRE feed-sources.f
REQUIRE bluesky-destination.f
REQUIRE site-destination.f

\ The component Streams' descriptor names (streams.f), whose realize
\ word this is, and the owner a qualified locator of a source names.
: _SRZ-COMPONENT$  ( -- a u )  S" org.akashic.streams" ;
: STREAMS-OWNER$  ( -- a u )  S" org.akashic.streams" ;

\ STREAMS-BOUND-SOURCE-ID ( practice-id name-a name-u rid -- )
\   The connector id of the source a Practice's binding NAME realizes:
\   the SHA3-256 of the Practice's identity, RID-SIZE bytes at
\   PRACTICE-ID, the tag org.akashic.streams.bound-source and the
\   binding's name, at RID.
: STREAMS-BOUND-SOURCE-ID  ( practice-id name-a name-u rid -- )
    >R ROT SHA3-256-BEGIN RID-SIZE SHA3-256-ADD
    S" org.akashic.streams.bound-source" SHA3-256-ADD
    SHA3-256-ADD
    R> SHA3-256-END ;

VARIABLE _SRZ-REQ
VARIABLE _SRZ-VFS
VARIABLE _SRZ-FOLDER-U
CREATE _SRZ-FOLDER VFS-PATH-MAX ALLOT
CREATE _SRZ-ID RID-SIZE ALLOT
CREATE _SRZ-OWNER-RAW FEEDSRC-SIZE 7 + ALLOT
: _SRZ-OWNER  ( -- owner ) _SRZ-OWNER-RAW 7 + -8 AND ;
CREATE _SRZ-REF-RAW RREF-SIZE 7 + ALLOT
: _SRZ-REF  ( -- ref ) _SRZ-REF-RAW 7 + -8 AND ;

\ Refuses the request, saying WHY.
: _SRZ-REFUSE  ( why-a why-u -- status )
    _SRZ-REQ @ PRQ-WHY! PREALIZE-S-REFUSED ;

\ The clock reading a new source records: the wall clock's milliseconds
\ once it is set, else 0, as Streams records a change.
: _SRZ-NOW-MS  ( -- ms )  DT-CLOCK-VALID? IF DT-NOW-MS ELSE 0 THEN ;

\ What a feed source's status means for the request.
: _SRZ-STATUS  ( feedsrc-status -- status )
    CASE
        FEEDSRC-S-OK OF PREALIZE-S-OK ENDOF
        FEEDSRC-S-NOMEM OF PREALIZE-S-NOMEM ENDOF
        FEEDSRC-S-INVALID OF S" its URL is not one a feed source takes" _SRZ-REFUSE ENDOF
        FEEDSRC-S-READ-ONLY OF S" the home of Streams' stores is read-only" _SRZ-REFUSE ENDOF
        >R PREALIZE-S-IO R>
    ENDCASE ;

\ Adds the bound source unless the store holds it.
: _SRZ-FIND-OR-ADD  ( -- status )
    _SRZ-ID _SRZ-OWNER FEEDSRC-FIND 0< 0= IF PREALIZE-S-OK EXIT THEN
    _SRZ-REQ @ PRQ-LABEL$ _SRZ-REQ @ PRQ-URL$ 0 _SRZ-NOW-MS _SRZ-ID _SRZ-OWNER
        FEEDSRC-ADD-AS NIP _SRZ-STATUS ;

\ Opens the sources' store in the home's folder, finds or adds the
\ source, and closes the store again; no fetch runs, so the close ends.
: _SRZ-SOURCE  ( home -- status )
    _SRZ-FOLDER VFS-PATH-MAX PFOLDER-BIND IF
        2DROP S" the home of Streams' stores cannot be bound" _SRZ-REFUSE EXIT
    THEN
    _SRZ-FOLDER-U ! _SRZ-VFS !
    _SRZ-OWNER FEEDSRC-INIT
    _SRZ-FOLDER _SRZ-FOLDER-U @ _SRZ-VFS @ 0 _SRZ-OWNER FEEDSRC-OPEN
    ?DUP IF _SRZ-OWNER FEEDSRC-CLOSE DROP _SRZ-STATUS EXIT THEN
    _SRZ-FIND-OR-ADD
    _SRZ-OWNER FEEDSRC-CLOSE DUP FEEDSRC-S-OK <> IF
        NIP _SRZ-STATUS EXIT
    THEN
    DROP ;

\ The locator of resource RID, of Streams, as the request's answer.
: _SRZ-ANSWER  ( rid -- status )
    _SRZ-REF RREF-INIT _SRZ-REF RREF.ID RID-COPY
    STREAMS-OWNER$ _SRZ-REF _SRZ-REQ @ PRQ.LOCATOR QLOC-IDENTITY!
    IF S" its locator cannot be made" _SRZ-REFUSE ELSE PREALIZE-S-OK THEN ;

\ The Bluesky destination, which takes no seed.
: _SRZ-DESTINATION  ( -- status )
    _SRZ-REQ @ PRQ-PATH$ NIP _SRZ-REQ @ PRQ-URL$ NIP OR IF
        S" a destination takes no seed" _SRZ-REFUSE EXIT
    THEN
    SPDEST-DESTINATION-ID _SRZ-ANSWER ;

\ The website publishing destination, which takes no seed.
: _SRZ-SITE-DESTINATION  ( -- status )
    _SRZ-REQ @ PRQ-PATH$ NIP _SRZ-REQ @ PRQ-URL$ NIP OR IF
        S" a destination takes no seed" _SRZ-REFUSE EXIT
    THEN
    SWDEST-DESTINATION-ID _SRZ-ANSWER ;

\ STREAMS-REALIZE ( request -- status )
\   Realizes the feed source or the destination the request's binding
\   names.
: STREAMS-REALIZE  ( request -- status )
    _SRZ-REQ !
    _SRZ-REQ @ PRQ-OWNER$ STREAMS-OWNER$ STR-STR= 0= IF
        S" Streams realizes feed sources and destinations, whose owner is org.akashic.streams" _SRZ-REFUSE EXIT
    THEN
    SWDEST-ROLE$ _SRZ-REQ @ PRQ-ROLE? IF _SRZ-SITE-DESTINATION EXIT THEN
    SPDEST-ROLE$ _SRZ-REQ @ PRQ-ROLE? IF _SRZ-DESTINATION EXIT THEN
    _SRZ-REQ @ PRQ-PATH$ NIP IF
        S" a feed source's seed is its URL, not a file it imports" _SRZ-REFUSE EXIT
    THEN
    _SRZ-REQ @ PRQ-URL$ NIP 0= IF
        S" a feed source needs its URL, the binding's url key" _SRZ-REFUSE EXIT
    THEN
    _SRZ-REQ @ PRQ-HOME ?DUP 0= IF S" Streams' stores have no home" _SRZ-REFUSE EXIT THEN
    >R _SRZ-REQ @ PRQ.ID @ _SRZ-REQ @ PRQ-NAME$ _SRZ-ID STREAMS-BOUND-SOURCE-ID R>
    _SRZ-SOURCE ?DUP IF EXIT THEN
    _SRZ-ID _SRZ-ANSWER ;

_SRZ-COMPONENT$ ' STREAMS-REALIZE PREALIZE-REGISTER
