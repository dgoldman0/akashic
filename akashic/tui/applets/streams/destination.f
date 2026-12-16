\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ streams/destination.f - What Streams asks of a destination
\ =====================================================================
\ A destination posts what a person sends from documents, as Streams'
\ Bluesky destination (post-destination.f) posts to the signed-in
\ account.  Its module is a later root (utils/later-root.f): Streams
\ loads it the first time a person sends a post or reads a delivery, and
\ until then the boot holds none of it.  Streams therefore calls a
\ destination through a record of entries, which the destination's
\ module fills as it loads and leaves with the destination's names
\ module (bluesky-destination.f's SPDEST-ENTRIES), and reads the
\ answers in the vocabulary below, which every destination's entries
\ share.
\
\ The record's cells, in order.  The first holds the size of the
\ destination's owner, a caller-owned descriptor; every entry takes the
\ owner last.
\   SPDE-OWNER-SIZE   the owner's size in bytes
\   SPDE-INIT         ( owner -- )  make it, closed
\   SPDE-OPEN         ( spool work read-only? account clock-xt clock-context
\                       recorder-xt recorder-context owner -- status )
\   SPDE-OPEN?        ( owner -- flag )
\   SPDE-TICK         ( now-ms owner -- changed? )
\   SPDE-IDLE?        ( owner -- flag )  no post is under way
\   SPDE-CLOSE        ( now-ms owner -- status )  STATE while it cleans up
\   SPDE-SEND         ( text-a text-u resource revision digest now-ms owner
\                       -- status )
\   SPDE-KEY          ( owner -- rid )  the post SEND took
\   SPDE-POST@        ( key owner -- d status )
\   SPDE-FOUND        ( owner -- rid )  the attempt POST@ found
\   SPDE-WHY          ( owner -- why )  why it failed before the outbox, or -1
\   SPDE-UNRESOLVED$  ( owner -- a u )  "@" and the handle that did not resolve
\   SPDE-FINISHED@    ( attempt-id owner -- status )
\   SPDE-F-ATTEMPT .. SPDE-F-CID$  the finished post FINISHED@ read, or
\                     the recorder hears of: its attempt, resource,
\                     revision, digest, outcome, URI and CID
\ post-destination.f states what each does for the Bluesky destination.
\ =====================================================================

PROVIDED akashic-streams-dest

\ ---------------------------------------------------------------------
\ Vocabulary
\ ---------------------------------------------------------------------

 0 CONSTANT SPDEST-S-OK
 1 CONSTANT SPDEST-S-INVALID
 2 CONSTANT SPDEST-S-STATE       \ not open, or a post is under way
 3 CONSTANT SPDEST-S-SIGNED-OUT  \ no account to post as
 4 CONSTANT SPDEST-S-LIMIT       \ empty, or past the profile
 5 CONSTANT SPDEST-S-VERSION     \ the text is not the version's
 6 CONSTANT SPDEST-S-STORE       \ the outbox refused it
 7 CONSTANT SPDEST-S-NOMEM
 8 CONSTANT SPDEST-S-READ-ONLY
 9 CONSTANT SPDEST-S-SPENT       \ the version cannot be sent again
10 CONSTANT SPDEST-S-NOT-FOUND

\ How a post goes, as its owner tells it.
0 CONSTANT SPDEST-D-QUEUED
1 CONSTANT SPDEST-D-SENDING
2 CONSTANT SPDEST-D-DELIVERED
3 CONSTANT SPDEST-D-UNCERTAIN
4 CONSTANT SPDEST-D-FAILED
5 CONSTANT SPDEST-D-LOOKING    \ its mentions are being looked up

\ Why a post failed before the outbox took it.
0 CONSTANT SPDEST-WHY-UNKNOWN     \ a handle names no account
1 CONSTANT SPDEST-WHY-NO-ANSWER   \ a lookup had no answer, or none in time
2 CONSTANT SPDEST-WHY-STORE       \ no memory for it, or the outbox refused it

\ ---------------------------------------------------------------------
\ The record of entries
\ ---------------------------------------------------------------------

( kind: spde-init xt( owner -- ) )
( kind: spde-clock xt( context -- epoch-ms status ) )
( kind: spde-recorder xt( owner context -- ) )
( kind: spde-open xt( spool work ro account clock: spde-clock cc rec: spde-recorder rc owner -- status ) )
( kind: spde-flag xt( owner -- flag ) )
( kind: spde-step xt( now-ms owner -- n ) )
( kind: spde-send xt( text-a text-u resource revision digest now-ms owner -- status ) )
( kind: spde-rid xt( owner -- rid ) )
( kind: spde-post xt( key owner -- d status ) )
( kind: spde-n xt( owner -- n ) )
( kind: spde-text xt( owner -- a u ) )
( kind: spde-finished xt( attempt owner -- status ) )

  0 CONSTANT SPDE-OWNER-SIZE
  8 CONSTANT SPDE-INIT  ( holds: spde-init )
 16 CONSTANT SPDE-OPEN  ( holds: spde-open )
 24 CONSTANT SPDE-OPEN?  ( holds: spde-flag )
 32 CONSTANT SPDE-TICK  ( holds: spde-step )
 40 CONSTANT SPDE-IDLE?  ( holds: spde-flag )
 48 CONSTANT SPDE-CLOSE  ( holds: spde-step )
 56 CONSTANT SPDE-SEND  ( holds: spde-send )
 64 CONSTANT SPDE-KEY  ( holds: spde-rid )
 72 CONSTANT SPDE-POST@  ( holds: spde-post )
 80 CONSTANT SPDE-FOUND  ( holds: spde-rid )
 88 CONSTANT SPDE-WHY  ( holds: spde-n )
 96 CONSTANT SPDE-UNRESOLVED$  ( holds: spde-text )
104 CONSTANT SPDE-FINISHED@  ( holds: spde-finished )
112 CONSTANT SPDE-F-ATTEMPT  ( holds: spde-rid )
120 CONSTANT SPDE-F-RESOURCE  ( holds: spde-rid )
128 CONSTANT SPDE-F-REVISION  ( holds: spde-n )
136 CONSTANT SPDE-F-DIGEST  ( holds: spde-rid )
144 CONSTANT SPDE-F-OUTCOME  ( holds: spde-n )
152 CONSTANT SPDE-F-URI$  ( holds: spde-text )
160 CONSTANT SPDE-F-CID$  ( holds: spde-text )
168 CONSTANT SPDE-SIZE
