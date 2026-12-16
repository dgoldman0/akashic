\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  exact-version.f - An exact version of a resource, as values name it
\ =====================================================================
\  An operation's value names one exact version of a resource by three
\  fields: the resource, a semantic reference (resource.f); its domain
\  revision, a positive integer; and the SHA3-256 digest of its content,
\  64 lowercase hexadecimal digits.  A read of such a version, which a
\  capability marks with CAP-F-EXACT-READ, answers those three with the
\  version's text under content, and its title when it has one.  An
\  operation whose capability carries CAP-F-LINEAGE takes, under lineage,
\  a list of the exact versions its content derives from.
\
\  Library's document read and create speak this form, Pad's Post and
\  Streams' send name the version a person posts by it, and the Agent's
\  citations read it (tui/applets/agent/citations.f), so its keys and its
\  digest's reading are defined here once.
\ =====================================================================

PROVIDED akashic-interop-exact-version

REQUIRE ../math/sha3.f

: XVER-RESOURCE$  ( -- a u ) S" resource" ;
: XVER-REVISION$  ( -- a u ) S" domain_revision" ;
: XVER-DIGEST$    ( -- a u ) S" content_digest" ;
: XVER-CONTENT$   ( -- a u ) S" content" ;
: XVER-TITLE$     ( -- a u ) S" title" ;
: XVER-LINEAGE$   ( -- a u ) S" lineage" ;

\ Whether A U is a digest as an exact version gives it: 64 lowercase
\ hexadecimal digits.
: XVER-DIGEST-HEX?  ( a u -- flag )
    DUP SHA3-256-HEX-LEN <> IF 2DROP 0 EXIT THEN
    OVER + SWAP ?DO
        I C@ DUP [CHAR] 0 >= OVER [CHAR] 9 <= AND
        SWAP DUP [CHAR] a >= SWAP [CHAR] f <= AND OR
        0= IF UNLOOP 0 EXIT THEN
    LOOP -1 ;

VARIABLE _XVD-DIGEST
: _XVER-NIBBLE  ( c -- n )
    DUP [CHAR] a >= IF [CHAR] a - 10 + ELSE [CHAR] 0 - THEN ;

\ The digest the 64 lowercase hexadecimal digits A U give, into DIGEST,
\ and true; false, with DIGEST as it was, for anything else.
: XVER-DIGEST@  ( a u digest -- flag )
    _XVD-DIGEST !
    2DUP XVER-DIGEST-HEX? 0= IF 2DROP 0 EXIT THEN
    DROP
    SHA3-256-HEX-LEN 2/ 0 DO
        DUP I 2* + C@ _XVER-NIBBLE 4 LSHIFT
        OVER I 2* 1+ + C@ _XVER-NIBBLE OR
        _XVD-DIGEST @ I + C!
    LOOP
    DROP -1 ;
