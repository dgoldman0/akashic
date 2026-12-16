\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ media.f - which syndication format a response's media type names
\ =====================================================================
\ JSON Feed publishers serve application/feed+json or the generic
\ application/json; Atom and RSS have their own registered types, and
\ many publishers serve either with a generic XML type.  A generic XML
\ type names no format, so the document decides: an Atom document's root
\ is <feed>, an RSS document's <rss>.  A charset, when given, must be
\ UTF-8, the encoding the codecs read.
\ =====================================================================

PROVIDED akashic-syndication-media

REQUIRE model.f
REQUIRE ../net/media-type.f
REQUIRE ../utils/string.f

\ A generic XML type: the document's root element decides.
-1 CONSTANT SYN-FORMAT-XML

: _SYNM-TYPE?  ( media type-a type-u subtype-a subtype-u -- flag )
    4 PICK MTYPE-SUBTYPE$ STR-STRI= >R
    ROT MTYPE-TYPE$ STR-STRI= R> AND ;

\ The format MEDIA names: SYN-FORMAT-JSON-FEED, -ATOM-1, -RSS-2, or
\ SYN-FORMAT-XML for a generic XML type, else 0.
: SYN-MEDIA-FORMAT  ( media -- format | 0 )
    DUP S" application" S" feed+json" _SYNM-TYPE? IF
        DROP SYN-FORMAT-JSON-FEED EXIT
    THEN
    DUP S" application" S" json" _SYNM-TYPE? IF
        DROP SYN-FORMAT-JSON-FEED EXIT
    THEN
    DUP S" application" S" atom+xml" _SYNM-TYPE? IF
        DROP SYN-FORMAT-ATOM-1 EXIT
    THEN
    DUP S" application" S" rss+xml" _SYNM-TYPE? IF
        DROP SYN-FORMAT-RSS-2 EXIT
    THEN
    DUP S" application" S" xml" _SYNM-TYPE? IF
        DROP SYN-FORMAT-XML EXIT
    THEN
    S" text" S" xml" _SYNM-TYPE? IF SYN-FORMAT-XML ELSE 0 THEN ;

\ Whether MEDIA's parameters allow the codecs to read the body: none, or
\ one charset of UTF-8.
: SYN-MEDIA-UTF8?  ( media -- flag )
    DUP MTYPE-PARAM-COUNT@ DUP 0= IF 2DROP -1 EXIT THEN
    1 <> IF DROP 0 EXIT THEN
    0 SWAP MTYPE-PARAM-NTH 0= IF 2DROP 2DROP 0 EXIT THEN
    2SWAP S" charset" STR-STRI= 0= IF 2DROP 0 EXIT THEN
    S" utf-8" STR-STRI= ;

\ The accept list a feed request sends.
: SYN-MEDIA-ACCEPT$  ( -- a u )
    S" application/feed+json, application/atom+xml, application/rss+xml, application/json;q=0.9, application/xml;q=0.8, text/xml;q=0.8" ;
