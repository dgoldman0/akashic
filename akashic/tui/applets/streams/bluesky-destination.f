\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  streams/bluesky-destination.f - The names of Streams' Bluesky destination
\ =====================================================================
\  Streams posts to one Bluesky destination, the signed-in account's
\  posting connector (post-destination.f).  A Practice binds it as a
\  resource of the owner org.akashic.streams that takes the role
\  destination, which Streams' realize word answers with the
\  destination's locator (realize.f), and a document written for it
\  records its profile's name.  The destination, the realize word and the
\  applet share these names, so each is defined once here: the
\  destination's identity, the identity of its posting connector, which
\  is the same for every account while the connector's record names the
\  account it posts as; its profile's name and the text it takes; the
\  label a person reads; and the role a Practice gives its binding.
\
\  The destination itself loads the first time a person sends a post or
\  reads a delivery (streams.f), and leaves its record of entries here as
\  it loads (destination.f): SPDEST-ENTRIES holds it, or 0 until then.
\ =====================================================================

PROVIDED akashic-spdest-names

REQUIRE ../../../runtime/identity.f
REQUIRE ../../../math/sha3.f
REQUIRE ../../../atproto/bluesky-text-limits.f

: SPDEST-PROFILE$  ( -- a u ) S" org.akashic.streams/bluesky.post" ;
: SPDEST-LABEL$    ( -- a u ) S" Bluesky" ;
: SPDEST-ROLE$     ( -- a u ) S" destination" ;

\ The profile's text: plain text of at most 300 characters, as text is
\ counted, and 3,000 bytes, the post lexicon's bounds.
BSKY-TEXT-RECORD-GRAPHEME-MAX CONSTANT SPDEST-GRAPHEMES
BSKY-TEXT-RECORD-TEXT-MAX CONSTANT SPDEST-BYTES

CREATE _SPDN-ID RID-SIZE ALLOT
: _SPDN-ID!  ( -- ) S" akashic.streams.bluesky.post" _SPDN-ID SHA3-256-HASH ;
_SPDN-ID!

\ SPDEST-DESTINATION-ID ( -- rid )
\   The destination's resource id, which its locator names.
: SPDEST-DESTINATION-ID  ( -- rid ) _SPDN-ID ;

\ SPDEST-ENTRIES ( -- a )
\   A cell holding the destination's record of entries once its module
\   has loaded, or 0.
VARIABLE SPDEST-ENTRIES  0 SPDEST-ENTRIES !
