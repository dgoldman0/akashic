\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ json-feed-writer.f - JSON Feed documents written from the JSON Feed model
\ =====================================================================
\ JSON-FEED-ENCODE writes the feed record JSON-FEED-DECODE reads into
\ (model.f) as a JSON Feed document of the record's version, 1 or 1.1,
\ and the words before it build such a record from nothing.  A document
\ it writes decodes back through JSON-FEED-DECODE to the model it was
\ written from, and any JSON reader parses it.  JSON's builder
\ (utils/json.f) writes the document and escapes its strings, so a string
\ may hold any Unicode text; version 1 writes the singular "author" its
\ format has, and version 1.1 the "authors" array.
\
\ The writer checks the whole model before it writes a byte, and refuses
\ what a JSON Feed cannot carry:
\   SYN-S-MISSING      an item's id or content, or an attachment's url or
\                      mime_type, is absent.
\   SYN-S-UNSUPPORTED  a version other than 1 and 1.1, or a feed or item
\                      of version 1 with more than one author.
\   SYN-S-INVALID      text that is not UTF-8; a URL that is no IRI
\                      reference; a date that is not an RFC 3339
\                      date-time; a mime_type that is no media type; an
\                      author with neither name, url nor avatar; a size
\                      below zero or a duration that is no non-negative
\                      JSON number; content or attachment fields their
\                      flags do not name; a feed_url equal to next_url;
\                      two items with one id.
\
\ Output goes into the caller's memory, bounded only by its size.  A
\ document that does not fit answers SYN-S-CAPACITY with the bytes a
\ destination needs to hold it, and leaves the first bytes written; 0 0
\ as the destination measures a document.  The writer holds JSON's
\ builder for the whole document and keeps module state, as the decoder
\ does: callers write on one context.
\ =====================================================================

PROVIDED akashic-json-feed-writer

REQUIRE json-feed.f
REQUIRE ../net/media-type.f
REQUIRE ../net/uri.f
REQUIRE ../utils/datetime.f

\ ---------------------------------------------------------------------
\ Building a model.  JSON-FEED-NEW names the arena in SYN-ARENA, as a
\ decode does, and each word below copies its text into that arena; a
\ record a word adds starts zeroed, every text and list empty.  Like
\ decoding, building is non-reentrant.
\ ---------------------------------------------------------------------

\ A new, empty feed record of VERSION (SYN-VERSION-JSON-FEED-1 or
\ SYN-VERSION-JSON-FEED-1_1), carved from ARENA.
: JSON-FEED-NEW  ( version arena -- feed status )
    DUP 0= IF 2DROP 0 SYN-S-INVALID EXIT THEN
    SYN-ARENA ! SYN-FEED-SIZE SYN-ALLOT ?DUP IF >R 2DROP 0 R> EXIT THEN
    TUCK SYN.FEED.VERSION ! SYN-S-OK ;

: SYN-FEED-TITLE!  ( a u feed -- status )  _SYN-FEED-TITLE + SYN-STR-COPY ;
: SYN-FEED-HOME-URL!  ( a u feed -- status )
    _SYN-FEED-HOME + SYN-STR-COPY ;
: SYN-FEED-FEED-URL!  ( a u feed -- status )  _SYN-FEED-URL + SYN-STR-COPY ;
: SYN-FEED-NEXT-URL!  ( a u feed -- status )
    _SYN-FEED-NEXT + SYN-STR-COPY ;
: SYN-FEED-DESCRIPTION!  ( a u feed -- status )
    _SYN-FEED-DESCRIPTION + SYN-STR-COPY ;

\ A zeroed record of SIZE bytes appended to the list at LIST.
: _JW-ADD  ( list size -- record status )
    SYN-ALLOT ?DUP IF >R 2DROP 0 R> EXIT THEN
    DUP ROT SYN-LIST-APPEND SYN-S-OK ;

: SYN-FEED-AUTHOR+  ( feed -- author status )
    _SYN-FEED-AUTHORS + SYN-AUTHOR-SIZE _JW-ADD ;

\ A new item at the end of the feed.  SYN.FEED.ENTRY then finds it in the
\ list, since the decode's table no longer covers every item.
: SYN-FEED-ENTRY+  ( feed -- entry status )
    DUP _SYN-FEED-ENTRIES + SYN-ENTRY-SIZE _JW-ADD
    ROT 0 SWAP _SYN-FEED-TABLE + ! ;

: SYN-ENTRY-ID!  ( a u entry -- status )  _SYN-ENTRY-ID + SYN-STR-COPY ;
: SYN-ENTRY-URL!  ( a u entry -- status )  _SYN-ENTRY-URL + SYN-STR-COPY ;
: SYN-ENTRY-TITLE!  ( a u entry -- status )
    _SYN-ENTRY-TITLE + SYN-STR-COPY ;
: SYN-ENTRY-SUMMARY!  ( a u entry -- status )
    _SYN-ENTRY-SUMMARY + SYN-STR-COPY ;
: SYN-ENTRY-PUBLISHED!  ( a u entry -- status )
    _SYN-ENTRY-PUBLISHED + SYN-STR-COPY ;
: SYN-ENTRY-MODIFIED!  ( a u entry -- status )
    _SYN-ENTRY-MODIFIED + SYN-STR-COPY ;

\ The item's content as text or as HTML; each names its representation
\ in the item's CONTENT-REP, as the decoder does for the field it read.
: _JW-CONTENT!  ( a u entry offset rep -- status )
    >R OVER >R + SYN-STR-COPY
    DUP 0= IF R@ SYN.ENTRY.CONTENT-REP DUP @ 2R@ DROP OR SWAP ! THEN
    R> R> 2DROP ;
: SYN-ENTRY-CONTENT-TEXT!  ( a u entry -- status )
    _SYN-ENTRY-CONTENT-TEXT SYN-CONTENT-TEXT _JW-CONTENT! ;
: SYN-ENTRY-CONTENT-HTML!  ( a u entry -- status )
    _SYN-ENTRY-CONTENT-HTML SYN-CONTENT-HTML _JW-CONTENT! ;

: SYN-ENTRY-AUTHOR+  ( entry -- author status )
    _SYN-ENTRY-AUTHORS + SYN-AUTHOR-SIZE _JW-ADD ;

\ A tag of TEXT at the end of the item's tags.
: SYN-ENTRY-TAG+  ( a u entry -- status )
    _SYN-ENTRY-TAGS + SYN-TAG-SIZE _JW-ADD ?DUP IF >R DROP 2DROP R> EXIT THEN
    _SYN-TAG-TEXT + SYN-STR-COPY ;

: SYN-ENTRY-ATTACHMENT+  ( entry -- attachment status )
    _SYN-ENTRY-ATTACHMENTS + SYN-ATTACHMENT-SIZE _JW-ADD ;

: SYN-AUTHOR-NAME!  ( a u author -- status )
    _SYN-AUTHOR-NAME + SYN-STR-COPY ;
: SYN-AUTHOR-URL!  ( a u author -- status )  _SYN-AUTHOR-URL + SYN-STR-COPY ;
: SYN-AUTHOR-AVATAR!  ( a u author -- status )
    _SYN-AUTHOR-AVATAR + SYN-STR-COPY ;

: SYN-ATTACHMENT-URL!  ( a u attachment -- status )
    _SYN-ATTACHMENT-URL + SYN-STR-COPY ;
: SYN-ATTACHMENT-MIME!  ( a u attachment -- status )
    _SYN-ATTACHMENT-MIME + SYN-STR-COPY ;
: SYN-ATTACHMENT-TITLE!  ( a u attachment -- status )
    _SYN-ATTACHMENT-TITLE + SYN-STR-COPY ;

\ The attachment's size in bytes, which names itself in its flags.
: SYN-ATTACHMENT-BYTES!  ( n attachment -- )
    TUCK SYN.ATTACHMENT.SIZE-IN-BYTES !
    SYN.ATTACHMENT.FLAGS DUP @ SYN-ATTACHMENT-HAS-SIZE OR SWAP ! ;

\ The attachment's duration in seconds as a JSON number's text, such as
\ 1800 or 92.5, which names itself in its flags.
: SYN-ATTACHMENT-DURATION!  ( a u attachment -- status )
    DUP >R _SYN-ATTACHMENT-DURATION + SYN-STR-COPY
    DUP 0= IF
        R@ SYN.ATTACHMENT.FLAGS DUP @ SYN-ATTACHMENT-HAS-DURATION OR SWAP !
    THEN
    R> DROP ;

\ ---------------------------------------------------------------------
\ Checks of the model's values, each answering SYN-S-OK or the refusal.
\ ---------------------------------------------------------------------

VARIABLE _JW-VERSION

: _JW-CHECK-TEXT  ( a u -- status )
    UTF8-VALID? IF SYN-S-OK ELSE SYN-S-INVALID THEN ;

\ A URL: nothing, or an IRI reference.
: _JW-CHECK-URL?  ( a u -- status )
    DUP 0= IF 2DROP SYN-S-OK EXIT THEN
    2DUP _JW-CHECK-TEXT ?DUP IF NIP NIP EXIT THEN
    URI-IRI-REFERENCE? IF SYN-S-OK ELSE SYN-S-INVALID THEN ;

\ A date: nothing, or an RFC 3339 date-time.
: _JW-CHECK-DATE?  ( a u -- status )
    DUP 0= IF 2DROP SYN-S-OK EXIT THEN
    DT-RFC3339-ANY-CASE? IF SYN-S-OK ELSE SYN-S-INVALID THEN ;

\ Media types parse into this model (net/media-type.f).
CREATE _JW-MTYPE MTYPE-SIZE ALLOT

\ A required media type.
: _JW-CHECK-MEDIA  ( a u -- status )
    DUP 0= IF 2DROP SYN-S-MISSING EXIT THEN
    2DUP _JW-CHECK-TEXT ?DUP IF NIP NIP EXIT THEN
    _JW-MTYPE MTYPE-INIT
    _JW-MTYPE MTYPE-PARSE MTYPE-S-OK = IF SYN-S-OK ELSE SYN-S-INVALID THEN ;

\ A duration: a JSON number, as JSON-FEED-DECODE keeps it, that is not
\ negative and stands alone, with no white space about it.
: _JW-CHECK-DURATION  ( a u -- status )
    DUP 0= IF 2DROP SYN-S-INVALID EXIT THEN
    OVER C@ 48 58 WITHIN 0= IF 2DROP SYN-S-INVALID EXIT THEN
    2DUP + 1- C@ 48 58 WITHIN 0= IF 2DROP SYN-S-INVALID EXIT THEN
    JSON-VALID? IF SYN-S-OK ELSE SYN-S-INVALID THEN ;

\ An author names itself by name, url or avatar, as the decoder asks.
: _JW-CHECK-AUTHOR  ( author -- status )
    DUP SYN.AUTHOR.NAME NIP OVER SYN.AUTHOR.URL NIP OR
    OVER SYN.AUTHOR.AVATAR NIP OR 0= IF DROP SYN-S-INVALID EXIT THEN
    DUP SYN.AUTHOR.NAME _JW-CHECK-TEXT ?DUP IF NIP EXIT THEN
    DUP SYN.AUTHOR.URL _JW-CHECK-URL? ?DUP IF NIP EXIT THEN
    SYN.AUTHOR.AVATAR _JW-CHECK-URL? ;

\ SYN-S-OK when CHECK accepts every item of LIST, else the first
\ refusal.
: _JW-CHECK-EACH  ( list check: xt( item -- status ) -- status )
    SWAP @ BEGIN ?DUP WHILE
        2DUP SWAP EXECUTE ?DUP IF NIP NIP EXIT THEN
        @
    REPEAT DROP SYN-S-OK ;

\ A list of authors: each one valid, and at most one in version 1.
: _JW-CHECK-AUTHORS  ( list -- status )
    DUP SYN-LIST.COUNT @ 1 > _JW-VERSION @ SYN-VERSION-JSON-FEED-1 = AND IF
        DROP SYN-S-UNSUPPORTED EXIT
    THEN
    ['] _JW-CHECK-AUTHOR _JW-CHECK-EACH ;

: _JW-CHECK-TAG  ( tag -- status )
    _SYN-TAG-TEXT + CARENA-SPAN@ _JW-CHECK-TEXT ;

: _JW-CHECK-ATTACHMENT  ( attachment -- status )
    DUP SYN.ATTACHMENT.URL DUP 0= IF 2DROP DROP SYN-S-MISSING EXIT THEN
    _JW-CHECK-URL? ?DUP IF NIP EXIT THEN
    DUP SYN.ATTACHMENT.MIME _JW-CHECK-MEDIA ?DUP IF NIP EXIT THEN
    DUP SYN.ATTACHMENT.TITLE _JW-CHECK-TEXT ?DUP IF NIP EXIT THEN
    DUP SYN.ATTACHMENT.FLAGS @
    SYN-ATTACHMENT-HAS-SIZE SYN-ATTACHMENT-HAS-DURATION OR INVERT AND IF
        DROP SYN-S-INVALID EXIT
    THEN
    DUP SYN.ATTACHMENT.FLAGS @ SYN-ATTACHMENT-HAS-SIZE AND IF
        DUP SYN.ATTACHMENT.SIZE-IN-BYTES @ 0< IF DROP SYN-S-INVALID EXIT THEN
    ELSE
        DUP SYN.ATTACHMENT.SIZE-IN-BYTES @ IF DROP SYN-S-INVALID EXIT THEN
    THEN
    DUP SYN.ATTACHMENT.FLAGS @ SYN-ATTACHMENT-HAS-DURATION AND IF
        SYN.ATTACHMENT.DURATION _JW-CHECK-DURATION
    ELSE
        SYN.ATTACHMENT.DURATION NIP IF SYN-S-INVALID ELSE SYN-S-OK THEN
    THEN ;

\ An item's content: text, HTML or both, each present exactly when its
\ representation is named.
: _JW-CHECK-CONTENT  ( entry -- status )
    DUP SYN.ENTRY.CONTENT-REP @ DUP 0= IF 2DROP SYN-S-MISSING EXIT THEN
    SYN-CONTENT-BOTH INVERT AND IF DROP SYN-S-INVALID EXIT THEN
    DUP SYN.ENTRY.CONTENT-REP @ SYN-CONTENT-TEXT AND 0=
    OVER SYN.ENTRY.CONTENT-TEXT NIP 0<> AND IF DROP SYN-S-INVALID EXIT THEN
    DUP SYN.ENTRY.CONTENT-REP @ SYN-CONTENT-HTML AND 0=
    OVER SYN.ENTRY.CONTENT-HTML NIP 0<> AND IF DROP SYN-S-INVALID EXIT THEN
    DUP SYN.ENTRY.CONTENT-TEXT _JW-CHECK-TEXT ?DUP IF NIP EXIT THEN
    SYN.ENTRY.CONTENT-HTML _JW-CHECK-TEXT ;

: _JW-CHECK-ENTRY  ( entry -- status )
    DUP SYN.ENTRY.ID DUP 0= IF 2DROP DROP SYN-S-MISSING EXIT THEN
    _JW-CHECK-TEXT ?DUP IF NIP EXIT THEN
    DUP SYN.ENTRY.URL _JW-CHECK-URL? ?DUP IF NIP EXIT THEN
    DUP SYN.ENTRY.TITLE _JW-CHECK-TEXT ?DUP IF NIP EXIT THEN
    DUP SYN.ENTRY.SUMMARY _JW-CHECK-TEXT ?DUP IF NIP EXIT THEN
    DUP _JW-CHECK-CONTENT ?DUP IF NIP EXIT THEN
    DUP SYN.ENTRY.PUBLISHED _JW-CHECK-DATE? ?DUP IF NIP EXIT THEN
    DUP SYN.ENTRY.MODIFIED _JW-CHECK-DATE? ?DUP IF NIP EXIT THEN
    DUP _SYN-ENTRY-AUTHORS + _JW-CHECK-AUTHORS ?DUP IF NIP EXIT THEN
    DUP _SYN-ENTRY-TAGS + ['] _JW-CHECK-TAG _JW-CHECK-EACH
        ?DUP IF NIP EXIT THEN
    _SYN-ENTRY-ATTACHMENTS + ['] _JW-CHECK-ATTACHMENT _JW-CHECK-EACH ;

VARIABLE _JW-ID-A
VARIABLE _JW-ID-U

\ SYN-S-INVALID when two items of LIST share an id, as the decoder
\ refuses them.
: _JW-CHECK-IDS  ( list -- status )
    @ BEGIN ?DUP WHILE
        DUP SYN.ENTRY.ID _JW-ID-U ! _JW-ID-A !
        DUP @ BEGIN ?DUP WHILE
            DUP SYN.ENTRY.ID _JW-ID-A @ _JW-ID-U @ STR-STR= IF
                2DROP SYN-S-INVALID EXIT
            THEN
            @
        REPEAT
        @
    REPEAT SYN-S-OK ;

: _JW-CHECK-FEED  ( feed -- status )
    DUP SYN.FEED.VERSION @ DUP _JW-VERSION !
    DUP SYN-VERSION-JSON-FEED-1 <> SWAP SYN-VERSION-JSON-FEED-1_1 <> AND IF
        DROP SYN-S-UNSUPPORTED EXIT
    THEN
    DUP SYN.FEED.TITLE _JW-CHECK-TEXT ?DUP IF NIP EXIT THEN
    DUP SYN.FEED.HOME-URL _JW-CHECK-URL? ?DUP IF NIP EXIT THEN
    DUP SYN.FEED.FEED-URL _JW-CHECK-URL? ?DUP IF NIP EXIT THEN
    DUP SYN.FEED.NEXT-URL _JW-CHECK-URL? ?DUP IF NIP EXIT THEN
    DUP SYN.FEED.FEED-URL NIP OVER SYN.FEED.NEXT-URL NIP 0<> AND IF
        DUP SYN.FEED.FEED-URL 2 PICK SYN.FEED.NEXT-URL STR-STR= IF
            DROP SYN-S-INVALID EXIT
        THEN
    THEN
    DUP SYN.FEED.DESCRIPTION _JW-CHECK-TEXT ?DUP IF NIP EXIT THEN
    DUP _SYN-FEED-AUTHORS + _JW-CHECK-AUTHORS ?DUP IF NIP EXIT THEN
    DUP _SYN-FEED-ENTRIES + ['] _JW-CHECK-ENTRY _JW-CHECK-EACH
        ?DUP IF NIP EXIT THEN
    _SYN-FEED-ENTRIES + _JW-CHECK-IDS ;

\ ---------------------------------------------------------------------
\ Writing, through JSON's builder.
\ ---------------------------------------------------------------------

\ "KEY": "VALUE", always, or only when the value is not empty.
: _JW-STR  ( a u key-a key-u -- )  2SWAP JSON-KV-ESTR ;
: _JW-STR?  ( a u key-a key-u -- )
    2 PICK IF _JW-STR ELSE 2DROP 2DROP THEN ;

: _JW-AUTHOR  ( author -- )
    JSON-{
    DUP SYN.AUTHOR.NAME S" name" _JW-STR?
    DUP SYN.AUTHOR.URL S" url" _JW-STR?
    SYN.AUTHOR.AVATAR S" avatar" _JW-STR?
    JSON-} ;

\ The authors of LIST, when it has any: the "author" object of version
\ 1, or the "authors" array of version 1.1.
: _JW-AUTHORS  ( list -- )
    DUP SYN-LIST.COUNT @ 0= IF DROP EXIT THEN
    _JW-VERSION @ SYN-VERSION-JSON-FEED-1 = IF
        @ S" author" JSON-KEY: _JW-AUTHOR EXIT
    THEN
    S" authors" JSON-KEY: JSON-[
    @ BEGIN ?DUP WHILE DUP _JW-AUTHOR @ REPEAT
    JSON-] ;

: _JW-TAGS  ( list -- )
    DUP SYN-LIST.COUNT @ 0= IF DROP EXIT THEN
    S" tags" JSON-KEY: JSON-[
    @ BEGIN ?DUP WHILE DUP _SYN-TAG-TEXT + CARENA-SPAN@ JSON-ESTR @ REPEAT
    JSON-] ;

: _JW-ATTACHMENT  ( attachment -- )
    JSON-{
    DUP SYN.ATTACHMENT.URL S" url" _JW-STR
    DUP SYN.ATTACHMENT.MIME S" mime_type" _JW-STR
    DUP SYN.ATTACHMENT.TITLE S" title" _JW-STR?
    DUP SYN.ATTACHMENT.FLAGS @ SYN-ATTACHMENT-HAS-SIZE AND IF
        DUP SYN.ATTACHMENT.SIZE-IN-BYTES @ S" size_in_bytes" ROT JSON-KV-NUM
    THEN
    DUP SYN.ATTACHMENT.FLAGS @ SYN-ATTACHMENT-HAS-DURATION AND IF
        DUP SYN.ATTACHMENT.DURATION S" duration_in_seconds" 2SWAP JSON-KV-RAW
    THEN
    DROP JSON-} ;

: _JW-ATTACHMENTS  ( list -- )
    DUP SYN-LIST.COUNT @ 0= IF DROP EXIT THEN
    S" attachments" JSON-KEY: JSON-[
    @ BEGIN ?DUP WHILE DUP _JW-ATTACHMENT @ REPEAT
    JSON-] ;

: _JW-ITEM  ( entry -- )
    JSON-{
    DUP SYN.ENTRY.ID S" id" _JW-STR
    DUP SYN.ENTRY.URL S" url" _JW-STR?
    DUP SYN.ENTRY.TITLE S" title" _JW-STR?
    DUP SYN.ENTRY.SUMMARY S" summary" _JW-STR?
    DUP SYN.ENTRY.CONTENT-REP @ SYN-CONTENT-TEXT AND IF
        DUP SYN.ENTRY.CONTENT-TEXT S" content_text" _JW-STR
    THEN
    DUP SYN.ENTRY.CONTENT-REP @ SYN-CONTENT-HTML AND IF
        DUP SYN.ENTRY.CONTENT-HTML S" content_html" _JW-STR
    THEN
    DUP SYN.ENTRY.PUBLISHED S" date_published" _JW-STR?
    DUP SYN.ENTRY.MODIFIED S" date_modified" _JW-STR?
    DUP _SYN-ENTRY-AUTHORS + _JW-AUTHORS
    DUP _SYN-ENTRY-TAGS + _JW-TAGS
    _SYN-ENTRY-ATTACHMENTS + _JW-ATTACHMENTS
    JSON-} ;

: _JW-VERSION$  ( -- a u )
    _JW-VERSION @ SYN-VERSION-JSON-FEED-1 = IF
        S" https://jsonfeed.org/version/1"
    ELSE
        S" https://jsonfeed.org/version/1.1"
    THEN ;

: _JW-WRITE  ( feed -- )
    JSON-{
    _JW-VERSION$ S" version" _JW-STR
    DUP SYN.FEED.TITLE S" title" _JW-STR
    DUP SYN.FEED.HOME-URL S" home_page_url" _JW-STR?
    DUP SYN.FEED.FEED-URL S" feed_url" _JW-STR?
    DUP SYN.FEED.DESCRIPTION S" description" _JW-STR?
    DUP SYN.FEED.NEXT-URL S" next_url" _JW-STR?
    DUP _SYN-FEED-AUTHORS + _JW-AUTHORS
    S" items" JSON-KEY: JSON-[
    _SYN-FEED-ENTRIES + @ BEGIN ?DUP WHILE DUP _JW-ITEM @ REPEAT
    JSON-]
    JSON-} ;

: _JSON-FEED-ENCODE  ( feed dest-a dest-u -- count status )
    2 PICK _JW-CHECK-FEED ?DUP IF >R 2DROP DROP 0 R> EXIT THEN
    JSON-BUILD-RESET JSON-SET-OUTPUT _JW-WRITE
    JSON-OUTPUT-NEED JSON-OUTPUT-OK? IF SYN-S-OK ELSE SYN-S-CAPACITY THEN
    JSON-BUILD-RESET ;

\ Write FEED as a JSON Feed document of its version into the DEST-U
\ bytes at DEST-A.  SYN-S-OK gives the bytes written; SYN-S-CAPACITY the
\ bytes the whole document needs, the destination holding its first
\ bytes; any other status refuses the model with a count of 0 and writes
\ nothing.  The destination must lie apart from the model's arena.
: JSON-FEED-ENCODE  ( feed dest-a dest-u -- count status )
    DUP 0< IF 2DROP DROP 0 SYN-S-INVALID EXIT THEN
    DUP IF
        OVER 0= IF 2DROP DROP 0 SYN-S-INVALID EXIT THEN
        2DUP MSPAN-NONWRAPPING? 0= IF 2DROP DROP 0 SYN-S-INVALID EXIT THEN
    THEN
    2 PICK 0= IF 2DROP DROP 0 SYN-S-INVALID EXIT THEN
    ['] _JSON-FEED-ENCODE JSON-WITH-BUILDER ;
