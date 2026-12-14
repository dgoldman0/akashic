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
\  account it posts as; its profile's name; the label a person reads;
\  and the role a Practice gives its binding.
\ =====================================================================

PROVIDED akashic-spdest-names

REQUIRE ../../../runtime/identity.f
REQUIRE ../../../math/sha3.f

: SPDEST-PROFILE$  ( -- a u ) S" org.akashic.streams/bluesky.post" ;
: SPDEST-LABEL$    ( -- a u ) S" Bluesky" ;
: SPDEST-ROLE$     ( -- a u ) S" destination" ;

CREATE _SPDN-ID RID-SIZE ALLOT
: _SPDN-ID!  ( -- ) S" akashic.streams.bluesky.post" _SPDN-ID SHA3-256-HASH ;
_SPDN-ID!

\ SPDEST-DESTINATION-ID ( -- rid )
\   The destination's resource id, which its locator names.
: SPDEST-DESTINATION-ID  ( -- rid ) _SPDN-ID ;
