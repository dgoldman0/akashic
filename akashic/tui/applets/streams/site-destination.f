\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  streams/site-destination.f - The names of Streams' website destination
\ =====================================================================
\  Streams publishes exact versions of Library drafts to the website a
\  Practice binds: a place with the role "site" (site-route.f) and, when
\  present, a place with the role "templates" for the HTML templates
\  (post.html and index.html).  A Practice binds the destination as a
\  resource of the owner org.akashic.streams that takes the role
\  "website" (and "destination"), which Streams' realize word answers
\  with SWDEST-DESTINATION-ID (realize.f).  A document written for it
\  records SWDEST-PROFILE$ as its destination.
\
\  The publishing engine itself (site-publish.f) is a later root
\  (utils/later-root.f): Streams loads it the first time a person
\  publishes to the website or reads a website delivery, and until then
\  the boot holds none of it.  Streams calls it through the record of
\  entries SWDEST-ENTRIES holds once site-publish.f has loaded.
\ =====================================================================

PROVIDED akashic-swdest-names

REQUIRE ../../../runtime/identity.f
REQUIRE ../../../math/sha3.f

: SWDEST-PROFILE$        ( -- a u ) S" org.akashic.streams/site.publish" ;
: SWDEST-LABEL$          ( -- a u ) S" Website" ;
: SWDEST-ROLE$           ( -- a u ) S" website" ;
: SWDEST-TEMPLATES-ROLE$ ( -- a u ) S" templates" ;

CREATE _SWDN-ID RID-SIZE ALLOT
: _SWDN-ID!  ( -- ) S" akashic.streams.site.publish" _SWDN-ID SHA3-256-HASH ;
_SWDN-ID!

\ SWDEST-DESTINATION-ID ( -- rid )
\   The website destination's resource id, which its locator names.
: SWDEST-DESTINATION-ID  ( -- rid ) _SWDN-ID ;

\ ---------------------------------------------------------------------
\ Open configuration record (caller-owned)
\ ---------------------------------------------------------------------

( kind: swde-clock xt( context -- epoch-ms status ) )
( kind: swde-recorder xt( owner context -- ) )

  0 CONSTANT _SWDC-HOME
  8 CONSTANT _SWDC-SITE
 16 CONSTANT _SWDC-TEMPLATES
 24 CONSTANT _SWDC-LISTENER
 32 CONSTANT _SWDC-TITLE-A
 40 CONSTANT _SWDC-TITLE-U
 48 CONSTANT _SWDC-READ-ONLY
 56 CONSTANT _SWDC-CLOCK-XT      ( holds: swde-clock )
 64 CONSTANT _SWDC-CLOCK-CTX
 72 CONSTANT _SWDC-RECORDER-XT   ( holds: swde-recorder )
 80 CONSTANT _SWDC-RECORDER-CTX
 88 CONSTANT _SWDC-SITE-ID
 96 CONSTANT SWDC-SIZE

: SWDC.HOME          ( cfg -- a ) _SWDC-HOME + ;
: SWDC.SITE          ( cfg -- a ) _SWDC-SITE + ;
: SWDC.TEMPLATES     ( cfg -- a ) _SWDC-TEMPLATES + ;
: SWDC.LISTENER      ( cfg -- a ) _SWDC-LISTENER + ;
: SWDC.TITLE-A       ( cfg -- a ) _SWDC-TITLE-A + ;
: SWDC.TITLE-U       ( cfg -- a ) _SWDC-TITLE-U + ;
: SWDC.READ-ONLY     ( cfg -- a ) _SWDC-READ-ONLY + ;
: SWDC.CLOCK-XT      ( cfg -- a ) _SWDC-CLOCK-XT + ;
: SWDC.CLOCK-CTX     ( cfg -- a ) _SWDC-CLOCK-CTX + ;
: SWDC.RECORDER-XT   ( cfg -- a ) _SWDC-RECORDER-XT + ;
: SWDC.RECORDER-CTX  ( cfg -- a ) _SWDC-RECORDER-CTX + ;
: SWDC.SITE-ID       ( cfg -- a ) _SWDC-SITE-ID + ;

: SWDC-INIT  ( cfg -- ) SWDC-SIZE 0 FILL ;

\ ---------------------------------------------------------------------
\ The record of entries site-publish.f fills as it loads
\ ---------------------------------------------------------------------

( kind: swde-init xt( owner -- ) )
( kind: swde-open xt( cfg owner -- status ) )
( kind: swde-flag xt( owner -- flag ) )
( kind: swde-close xt( owner -- ) )
( kind: swde-publish xt( text-a text-u resource revision digest now-ms owner -- status ) )
( kind: swde-rid xt( owner -- rid ) )
( kind: swde-post xt( key owner -- d status ) )
( kind: swde-finished xt( key owner -- status ) )
( kind: swde-n xt( owner -- n ) )
( kind: swde-text xt( owner -- a u ) )

  0 CONSTANT SWDE-OWNER-SIZE
  8 CONSTANT SWDE-INIT        ( holds: swde-init )
 16 CONSTANT SWDE-OPEN        ( holds: swde-open )
 24 CONSTANT SWDE-OPEN?       ( holds: swde-flag )
 32 CONSTANT SWDE-CLOSE       ( holds: swde-close )
 40 CONSTANT SWDE-PUBLISH     ( holds: swde-publish )
 48 CONSTANT SWDE-KEY         ( holds: swde-rid )
 56 CONSTANT SWDE-POST@       ( holds: swde-post )
 64 CONSTANT SWDE-FINISHED@   ( holds: swde-finished )
 72 CONSTANT SWDE-F-ATTEMPT   ( holds: swde-rid )
 80 CONSTANT SWDE-F-RESOURCE  ( holds: swde-rid )
 88 CONSTANT SWDE-F-REVISION  ( holds: swde-n )
 96 CONSTANT SWDE-F-DIGEST    ( holds: swde-rid )
104 CONSTANT SWDE-F-OUTCOME   ( holds: swde-n )
112 CONSTANT SWDE-F-URI$      ( holds: swde-text )
120 CONSTANT SWDE-F-CID$      ( holds: swde-text )
128 CONSTANT SWDE-SIZE

\ SWDEST-ENTRIES ( -- a )
\   A cell holding the website destination's record of entries once
\   site-publish.f has loaded, or 0.
VARIABLE SWDEST-ENTRIES  0 SWDEST-ENTRIES !
