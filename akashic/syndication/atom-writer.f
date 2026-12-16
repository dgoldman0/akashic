\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ atom-writer.f - Atom 1.0 documents written from the Atom model
\ =====================================================================
\ ATOM-FEED-ENCODE writes the feed record ATOM-FEED-DECODE reads into
\ (atom.f) as an Atom 1.0 document (RFC 4287), and the words before it
\ build such a record from nothing.  A document it writes decodes back
\ through ATOM-FEED-DECODE to the model it was written from, and any XML
\ reader parses it: the markup builder (markup/xml.f) escapes markup, and
\ white space at either end of a value goes as character references,
\ since the reader trims the ends of every value.
\
\ The writer checks the whole model before it writes a byte, and refuses
\ what an Atom feed cannot carry:
\   SYN-S-MISSING      a required element is absent: a feed's or an
\                      entry's id, title or updated; an author for the
\                      feed or for every entry; an entry's content or else
\                      an alternate link; the summary an entry needs when
\                      its content is out of line or in Base64.
\   SYN-S-UNSUPPORTED  XHTML text or content, which the reader refuses.
\   SYN-S-INVALID      text that is not UTF-8 or holds a character XML
\                      1.0 does not allow; an id that is not an absolute
\                      IRI; a date that is not an RFC 3339 date-time with
\                      upper-case T and Z; a link, URI or source that is
\                      no IRI reference; a type that is no media type, or
\                      is composite; content whose type and kind disagree,
\                      or binary content not in Base64; two entries with
\                      one id; two alternate links with one type and
\                      language; a kind the model does not define.
\
\ Output goes into the caller's memory, bounded only by its size.  A
\ document that does not fit answers SYN-S-CAPACITY with the bytes a
\ destination needs to hold it, and leaves the first bytes written; 0 0
\ as the destination measures a document.  The writer keeps module state,
\ as the decoders do: callers write on one context.
\ =====================================================================

PROVIDED akashic-atom-writer

REQUIRE atom.f
REQUIRE ../markup/xml.f
REQUIRE ../net/media-type.f
REQUIRE ../net/uri.f
REQUIRE ../utils/datetime.f

\ ---------------------------------------------------------------------
\ Building a model.  ATOM-FEED-NEW names the arena in SYN-ARENA, as a
\ decode does, and each word below copies its text into that arena; a
\ record a word adds starts zeroed, every text and list empty.  Like
\ decoding, building is non-reentrant.
\ ---------------------------------------------------------------------

\ A new, empty feed record carved from ARENA.
: ATOM-FEED-NEW  ( arena -- feed status )
    DUP 0= IF DROP 0 SYN-S-INVALID EXIT THEN
    SYN-ARENA ! ATOM-FEED-SIZE SYN-ALLOT ;

: ATOM-FEED-ID!  ( a u feed -- status )  _ATOM-FEED-ID + SYN-STR-COPY ;
: ATOM-FEED-UPDATED!  ( a u feed -- status )
    _ATOM-FEED-UPDATED + SYN-STR-COPY ;
: ATOM-FEED-LANG!  ( a u feed -- status )  _ATOM-FEED-LANG + SYN-STR-COPY ;

\ The feed's title, subtitle or rights: its text and KIND, ATOM-TEXT-TEXT
\ or ATOM-TEXT-HTML.
: ATOM-FEED-TITLE!  ( a u kind feed -- status )
    TUCK ATOM.FEED.TITLE-KIND ! _ATOM-FEED-TITLE + SYN-STR-COPY ;
: ATOM-FEED-SUBTITLE!  ( a u kind feed -- status )
    TUCK ATOM.FEED.SUBTITLE-KIND ! _ATOM-FEED-SUBTITLE + SYN-STR-COPY ;
: ATOM-FEED-RIGHTS!  ( a u kind feed -- status )
    TUCK ATOM.FEED.RIGHTS-KIND ! _ATOM-FEED-RIGHTS + SYN-STR-COPY ;

\ A link a builder adds starts with rel "alternate", which the reader
\ records for a link that names no rel.
: _AW-LINK-DEFAULT  ( link status -- link status )
    DUP IF EXIT THEN DROP
    S" alternate" 2 PICK _ATOM-LINK-REL + SYN-STR-COPY ;

: ATOM-FEED-AUTHOR+  ( feed -- person status )
    _ATOM-FEED-PERSONS + ATOM-PERSON-SIZE _ATOM-NEW ;
: ATOM-FEED-LINK+  ( feed -- link status )
    _ATOM-FEED-LINKS + ATOM-LINK-SIZE _ATOM-NEW _AW-LINK-DEFAULT ;
: ATOM-FEED-CATEGORY+  ( feed -- category status )
    _ATOM-FEED-CATEGORIES + ATOM-CATEGORY-SIZE _ATOM-NEW ;

\ A new entry at the end of the feed.  ATOM.FEED.ENTRY then finds it in
\ the list, since the decode's table no longer covers every entry.
: ATOM-FEED-ENTRY+  ( feed -- entry status )
    DUP _ATOM-FEED-ENTRIES + ATOM-ENTRY-SIZE _ATOM-NEW
    ROT 0 SWAP _ATOM-FEED-TABLE + ! ;

: ATOM-ENTRY-ID!  ( a u entry -- status )  _ATOM-ENTRY-ID + SYN-STR-COPY ;
: ATOM-ENTRY-UPDATED!  ( a u entry -- status )
    _ATOM-ENTRY-UPDATED + SYN-STR-COPY ;
: ATOM-ENTRY-PUBLISHED!  ( a u entry -- status )
    _ATOM-ENTRY-PUBLISHED + SYN-STR-COPY ;
: ATOM-ENTRY-TITLE!  ( a u kind entry -- status )
    TUCK ATOM.ENTRY.TITLE-KIND ! _ATOM-ENTRY-TITLE + SYN-STR-COPY ;
: ATOM-ENTRY-SUMMARY!  ( a u kind entry -- status )
    TUCK ATOM.ENTRY.SUMMARY-KIND ! _ATOM-ENTRY-SUMMARY + SYN-STR-COPY ;

\ The kind the reader gives content of type TYPE: text when the type is
\ empty or "text", HTML for "html", XHTML for "xhtml", media otherwise.
: _AW-TYPE-KIND  ( type-a type-u -- kind )
    DUP 0= IF 2DROP ATOM-TEXT-TEXT EXIT THEN
    2DUP S" text" STR-STR= IF 2DROP ATOM-TEXT-TEXT EXIT THEN
    2DUP S" html" STR-STR= IF 2DROP ATOM-TEXT-HTML EXIT THEN
    S" xhtml" STR-STR= IF ATOM-TEXT-XHTML ELSE ATOM-TEXT-MEDIA THEN ;

\ The entry's inline content: its text and the value of its type
\ attribute, empty for none.  Its kind follows from the type as the
\ reader takes it.
: ATOM-ENTRY-CONTENT!  ( a u type-a type-u entry -- status )
    >R 2DUP R@ _ATOM-ENTRY-CONTENT-TYPE + SYN-STR-COPY ?DUP IF
        >R 2DROP 2DROP R> R> DROP EXIT
    THEN
    _AW-TYPE-KIND R@ ATOM.ENTRY.CONTENT-KIND !
    R> _ATOM-ENTRY-CONTENT + SYN-STR-COPY ;

\ The entry's content out of line, at the IRI reference SRC, with the
\ media type TYPE, empty for none.
: ATOM-ENTRY-CONTENT-SRC!  ( src-a src-u type-a type-u entry -- status )
    >R R@ _ATOM-ENTRY-CONTENT-TYPE + SYN-STR-COPY ?DUP IF
        >R 2DROP R> R> DROP EXIT
    THEN
    ATOM-TEXT-MEDIA R@ ATOM.ENTRY.CONTENT-KIND !
    R> _ATOM-ENTRY-CONTENT-SRC + SYN-STR-COPY ;

: ATOM-ENTRY-AUTHOR+  ( entry -- person status )
    _ATOM-ENTRY-PERSONS + ATOM-PERSON-SIZE _ATOM-NEW ;
: ATOM-ENTRY-LINK+  ( entry -- link status )
    _ATOM-ENTRY-LINKS + ATOM-LINK-SIZE _ATOM-NEW _AW-LINK-DEFAULT ;
: ATOM-ENTRY-CATEGORY+  ( entry -- category status )
    _ATOM-ENTRY-CATEGORIES + ATOM-CATEGORY-SIZE _ATOM-NEW ;

: ATOM-PERSON-NAME!  ( a u person -- status )
    _ATOM-PERSON-NAME + SYN-STR-COPY ;
: ATOM-PERSON-EMAIL!  ( a u person -- status )
    _ATOM-PERSON-EMAIL + SYN-STR-COPY ;
: ATOM-PERSON-URI!  ( a u person -- status )
    _ATOM-PERSON-URI + SYN-STR-COPY ;

: ATOM-LINK-REL!  ( a u link -- status )  _ATOM-LINK-REL + SYN-STR-COPY ;
: ATOM-LINK-HREF!  ( a u link -- status )  _ATOM-LINK-HREF + SYN-STR-COPY ;
: ATOM-LINK-TYPE!  ( a u link -- status )  _ATOM-LINK-TYPE + SYN-STR-COPY ;
: ATOM-LINK-HREFLANG!  ( a u link -- status )
    _ATOM-LINK-HREFLANG + SYN-STR-COPY ;
: ATOM-LINK-TITLE!  ( a u link -- status )
    _ATOM-LINK-TITLE + SYN-STR-COPY ;
: ATOM-LINK-LENGTH!  ( a u link -- status )
    _ATOM-LINK-LENGTH + SYN-STR-COPY ;

: ATOM-CATEGORY-TERM!  ( a u category -- status )
    _ATOM-CAT-TERM + SYN-STR-COPY ;
: ATOM-CATEGORY-SCHEME!  ( a u category -- status )
    _ATOM-CAT-SCHEME + SYN-STR-COPY ;
: ATOM-CATEGORY-LABEL!  ( a u category -- status )
    _ATOM-CAT-LABEL + SYN-STR-COPY ;

\ ---------------------------------------------------------------------
\ Checks of the model's values, each answering SYN-S-OK or the refusal.
\ ---------------------------------------------------------------------

\ Text XML can carry: UTF-8 holding only characters XML 1.0 allows.
: _AW-CHECK-TEXT  ( a u -- status )
    SX-XML-CHARS-VALID? IF SYN-S-OK ELSE SYN-S-INVALID THEN ;

\ An id: a required absolute IRI.
: _AW-CHECK-ID  ( a u -- status )
    DUP 0= IF 2DROP SYN-S-MISSING EXIT THEN
    2DUP _AW-CHECK-TEXT ?DUP IF NIP NIP EXIT THEN
    URI-IRI? IF SYN-S-OK ELSE SYN-S-INVALID THEN ;

\ A required date, and an optional one, empty when absent.
: _AW-CHECK-DATE  ( a u -- status )
    DUP 0= IF 2DROP SYN-S-MISSING EXIT THEN
    DT-RFC3339? IF SYN-S-OK ELSE SYN-S-INVALID THEN ;
: _AW-CHECK-DATE?  ( a u -- status )
    DUP 0= IF 2DROP SYN-S-OK EXIT THEN _AW-CHECK-DATE ;

\ An IRI reference; an empty one names the document it stands in.
: _AW-CHECK-REF  ( a u -- status )
    2DUP _AW-CHECK-TEXT ?DUP IF NIP NIP EXIT THEN
    URI-IRI-REFERENCE? IF SYN-S-OK ELSE SYN-S-INVALID THEN ;

\ An absolute IRI, or nothing.
: _AW-CHECK-IRI?  ( a u -- status )
    DUP 0= IF 2DROP SYN-S-OK EXIT THEN
    2DUP _AW-CHECK-TEXT ?DUP IF NIP NIP EXIT THEN
    URI-IRI? IF SYN-S-OK ELSE SYN-S-INVALID THEN ;

\ A rel: a name, or an IRI when it holds a colon.
: _AW-CHECK-REL  ( a u -- status )
    DUP 0= IF 2DROP SYN-S-INVALID EXIT THEN
    2DUP _AW-CHECK-TEXT ?DUP IF NIP NIP EXIT THEN
    2DUP 58 STR-INDEX 0< IF
        URI-IRI-REFERENCE? IF SYN-S-OK ELSE SYN-S-INVALID THEN EXIT
    THEN
    URI-IRI? IF SYN-S-OK ELSE SYN-S-INVALID THEN ;

: _AW-ALNUM?  ( c -- flag )  DUP 48 58 WITHIN SWAP 32 OR 97 123 WITHIN OR ;

VARIABLE _AW-LN

\ A language tag, or nothing: subtags of one to eight letters or digits
\ joined by hyphens, the first beginning with a letter (BCP 47's shape).
: _AW-CHECK-LANG?  ( a u -- status )
    DUP 0= IF 2DROP SYN-S-OK EXIT THEN
    OVER C@ 32 OR 97 123 WITHIN 0= IF 2DROP SYN-S-INVALID EXIT THEN
    0 _AW-LN !
    OVER + SWAP ?DO
        I C@ 45 = IF
            _AW-LN @ 0= IF SYN-S-INVALID UNLOOP EXIT THEN 0 _AW-LN !
        ELSE
            I C@ _AW-ALNUM? 0= IF SYN-S-INVALID UNLOOP EXIT THEN
            1 _AW-LN +! _AW-LN @ 8 > IF SYN-S-INVALID UNLOOP EXIT THEN
        THEN
    LOOP
    _AW-LN @ IF SYN-S-OK ELSE SYN-S-INVALID THEN ;

\ Decimal digits, or nothing: a link's length in octets.
: _AW-CHECK-DIGITS?  ( a u -- status )
    OVER + SWAP ?DO
        I C@ 48 58 WITHIN 0= IF SYN-S-INVALID UNLOOP EXIT THEN
    LOOP SYN-S-OK ;

\ An e-mail address, or nothing: no space or control, and an @ with
\ text on each side.
: _AW-CHECK-EMAIL?  ( a u -- status )
    DUP 0= IF 2DROP SYN-S-OK EXIT THEN
    2DUP _AW-CHECK-TEXT ?DUP IF NIP NIP EXIT THEN
    2DUP 64 STR-INDEX DUP 1 < IF DROP 2DROP SYN-S-INVALID EXIT THEN
    OVER 1- = IF 2DROP SYN-S-INVALID EXIT THEN
    OVER + SWAP ?DO
        I C@ 33 < IF SYN-S-INVALID UNLOOP EXIT THEN
    LOOP SYN-S-OK ;

\ Media types parse into this model (net/media-type.f).
CREATE _AW-MTYPE MTYPE-SIZE ALLOT

\ A media type, parsed into _AW-MTYPE.
: _AW-PARSE-MEDIA  ( a u -- status )
    _AW-MTYPE MTYPE-INIT
    2DUP _AW-CHECK-TEXT ?DUP IF NIP NIP EXIT THEN
    _AW-MTYPE MTYPE-PARSE MTYPE-S-OK = IF SYN-S-OK ELSE SYN-S-INVALID THEN ;

\ A media type, or nothing.
: _AW-CHECK-MEDIA?  ( a u -- status )
    DUP 0= IF 2DROP SYN-S-OK EXIT THEN _AW-PARSE-MEDIA ;

\ Whether the parsed media type's top-level type is A U.
: _AW-MEDIA-TYPE?  ( a u -- flag )  _AW-MTYPE MTYPE-TYPE$ STR-STRI= ;

\ RFC 4287 4.1.3: a composite type (multipart, message) may not be used;
\ an XML type ends in /xml or +xml; a text type begins text/.
: _AW-MEDIA-COMPOSITE?  ( -- flag )
    S" multipart" _AW-MEDIA-TYPE? S" message" _AW-MEDIA-TYPE? OR ;
: _AW-MEDIA-XML?  ( -- flag )
    _AW-MTYPE MTYPE-SUBTYPE$ 2DUP S" xml" STR-STRI= IF 2DROP -1 EXIT THEN
    DUP 4 < IF 2DROP 0 EXIT THEN
    + 4 - 4 S" +xml" STR-STRI= ;
: _AW-MEDIA-TEXT?  ( -- flag )  S" text" _AW-MEDIA-TYPE? ;

VARIABLE _AW-B64-N
VARIABLE _AW-B64-PAD

\ Whether A U is Base64 (RFC 3548 section 3), its lines split by line
\ feeds, as RFC 4287 4.1.3.3 asks of content of a binary media type.
: _AW-BASE64?  ( a u -- flag )
    0 _AW-B64-N ! 0 _AW-B64-PAD !
    OVER + SWAP ?DO
        I C@ DUP 10 = IF
            DROP
        ELSE DUP 61 = IF
            DROP 1 _AW-B64-PAD +! 1 _AW-B64-N +!
        ELSE
            _AW-B64-PAD @ IF DROP 0 UNLOOP EXIT THEN
            DUP 48 58 WITHIN OVER 32 OR 97 123 WITHIN OR
            OVER 43 = OR SWAP 47 = OR 0= IF 0 UNLOOP EXIT THEN
            1 _AW-B64-N +!
        THEN THEN
    LOOP
    _AW-B64-N @ 4 MOD 0= _AW-B64-PAD @ 3 < AND ;

\ A text construct's kind: text or HTML.  XHTML is refused as the reader
\ refuses it.
: _AW-CHECK-KIND  ( kind -- status )
    DUP ATOM-TEXT-TEXT = OVER ATOM-TEXT-HTML = OR IF DROP SYN-S-OK EXIT THEN
    ATOM-TEXT-XHTML = IF SYN-S-UNSUPPORTED ELSE SYN-S-INVALID THEN ;

\ A required text construct, and an optional one, whose kind 0 means
\ absent and then holds no text.
: _AW-CHECK-CONSTRUCT  ( a u kind -- status )
    DUP 0= IF DROP 2DROP SYN-S-MISSING EXIT THEN
    _AW-CHECK-KIND ?DUP IF NIP NIP EXIT THEN
    _AW-CHECK-TEXT ;
: _AW-CHECK-CONSTRUCT?  ( a u kind -- status )
    DUP 0= IF DROP NIP IF SYN-S-INVALID ELSE SYN-S-OK THEN EXIT THEN
    _AW-CHECK-CONSTRUCT ;

: _AW-CHECK-PERSON  ( person -- status )
    DUP ATOM.PERSON.NAME _AW-CHECK-TEXT ?DUP IF NIP EXIT THEN
    DUP ATOM.PERSON.EMAIL _AW-CHECK-EMAIL? ?DUP IF NIP EXIT THEN
    ATOM.PERSON.URI _AW-CHECK-REF ;

: _AW-CHECK-LINK  ( link -- status )
    DUP ATOM.LINK.REL _AW-CHECK-REL ?DUP IF NIP EXIT THEN
    DUP ATOM.LINK.HREF _AW-CHECK-REF ?DUP IF NIP EXIT THEN
    DUP ATOM.LINK.TYPE _AW-CHECK-MEDIA? ?DUP IF NIP EXIT THEN
    DUP ATOM.LINK.HREFLANG _AW-CHECK-LANG? ?DUP IF NIP EXIT THEN
    DUP ATOM.LINK.TITLE _AW-CHECK-TEXT ?DUP IF NIP EXIT THEN
    ATOM.LINK.LENGTH _AW-CHECK-DIGITS? ;

: _AW-CHECK-CATEGORY  ( category -- status )
    DUP ATOM.CATEGORY.TERM _AW-CHECK-TEXT ?DUP IF NIP EXIT THEN
    DUP ATOM.CATEGORY.SCHEME _AW-CHECK-IRI? ?DUP IF NIP EXIT THEN
    ATOM.CATEGORY.LABEL _AW-CHECK-TEXT ;

\ SYN-S-OK when CHECK accepts every item of LIST, else the first
\ refusal.
: _AW-CHECK-EACH  ( list check: xt( item -- status ) -- status )
    SWAP @ BEGIN ?DUP WHILE
        2DUP SWAP EXECUTE ?DUP IF NIP NIP EXIT THEN
        @
    REPEAT DROP SYN-S-OK ;

: _AW-ALTERNATE?  ( link -- flag )  ATOM.LINK.REL S" alternate" STR-STR= ;

\ Whether LINK and OTHER are both alternate links with one type and one
\ language, which RFC 4287 allows a feed or entry only once.
: _AW-SAME-ALTERNATE?  ( link other -- flag )
    OVER _AW-ALTERNATE? 0= IF 2DROP 0 EXIT THEN
    DUP _AW-ALTERNATE? 0= IF 2DROP 0 EXIT THEN
    OVER ATOM.LINK.TYPE 2 PICK ATOM.LINK.TYPE STR-STRI= 0= IF
        2DROP 0 EXIT
    THEN
    ATOM.LINK.HREFLANG ROT ATOM.LINK.HREFLANG STR-STRI= ;

: _AW-CHECK-ALTERNATES  ( list -- status )
    @ BEGIN ?DUP WHILE
        DUP @ BEGIN ?DUP WHILE
            2DUP _AW-SAME-ALTERNATE? IF 2DROP SYN-S-INVALID EXIT THEN
            @
        REPEAT
        @
    REPEAT SYN-S-OK ;

: _AW-HAS-ALTERNATE?  ( list -- flag )
    @ BEGIN ?DUP WHILE
        DUP _AW-ALTERNATE? IF DROP -1 EXIT THEN @
    REPEAT 0 ;

\ Content out of line: no text, a source, and a media type or none.
: _AW-CHECK-OUT-OF-LINE  ( entry -- status )
    DUP ATOM.ENTRY.CONTENT-KIND @ ATOM-TEXT-MEDIA <> IF
        DROP SYN-S-INVALID EXIT
    THEN
    DUP ATOM.ENTRY.CONTENT NIP IF DROP SYN-S-INVALID EXIT THEN
    DUP ATOM.ENTRY.CONTENT-SRC _AW-CHECK-REF ?DUP IF NIP EXIT THEN
    ATOM.ENTRY.CONTENT-TYPE DUP 0= IF 2DROP SYN-S-OK EXIT THEN
    2DUP _AW-TYPE-KIND ATOM-TEXT-MEDIA <> IF 2DROP SYN-S-INVALID EXIT THEN
    _AW-PARSE-MEDIA ?DUP IF EXIT THEN
    _AW-MEDIA-COMPOSITE? IF SYN-S-INVALID ELSE SYN-S-OK THEN ;

\ Inline content of a media type: text for a text or XML type, Base64
\ for any other.
: _AW-CHECK-INLINE-MEDIA  ( entry -- status )
    DUP ATOM.ENTRY.CONTENT-TYPE _AW-PARSE-MEDIA ?DUP IF NIP EXIT THEN
    _AW-MEDIA-COMPOSITE? IF DROP SYN-S-INVALID EXIT THEN
    _AW-MEDIA-TEXT? _AW-MEDIA-XML? OR IF DROP SYN-S-OK EXIT THEN
    ATOM.ENTRY.CONTENT _AW-BASE64? IF SYN-S-OK ELSE SYN-S-INVALID THEN ;

\ The entry's content: none, inline, or out of line, its kind the one its
\ type gives.
: _AW-CHECK-CONTENT  ( entry -- status )
    DUP ATOM.ENTRY.CONTENT-KIND @ 0= IF
        DUP ATOM.ENTRY.CONTENT NIP
        OVER ATOM.ENTRY.CONTENT-TYPE NIP OR
        SWAP ATOM.ENTRY.CONTENT-SRC NIP OR
        IF SYN-S-INVALID ELSE SYN-S-OK THEN EXIT
    THEN
    DUP ATOM.ENTRY.CONTENT-TYPE _AW-TYPE-KIND ATOM-TEXT-XHTML = IF
        DROP SYN-S-UNSUPPORTED EXIT
    THEN
    DUP ATOM.ENTRY.CONTENT _AW-CHECK-TEXT ?DUP IF NIP EXIT THEN
    DUP ATOM.ENTRY.CONTENT-SRC NIP IF _AW-CHECK-OUT-OF-LINE EXIT THEN
    DUP ATOM.ENTRY.CONTENT-KIND @
    OVER ATOM.ENTRY.CONTENT-TYPE _AW-TYPE-KIND <> IF
        DROP SYN-S-INVALID EXIT
    THEN
    DUP ATOM.ENTRY.CONTENT-KIND @ ATOM-TEXT-MEDIA = IF
        _AW-CHECK-INLINE-MEDIA EXIT
    THEN
    DROP SYN-S-OK ;

\ Whether RFC 4287 asks for the entry's summary: content out of line, or
\ inline in Base64.  Its content has passed _AW-CHECK-CONTENT.
: _AW-NEEDS-SUMMARY?  ( entry -- flag )
    DUP ATOM.ENTRY.CONTENT-SRC NIP IF DROP -1 EXIT THEN
    DUP ATOM.ENTRY.CONTENT-KIND @ ATOM-TEXT-MEDIA <> IF DROP 0 EXIT THEN
    ATOM.ENTRY.CONTENT-TYPE _AW-PARSE-MEDIA IF 0 EXIT THEN
    _AW-MEDIA-TEXT? _AW-MEDIA-XML? OR 0= ;

: _AW-CHECK-ENTRY  ( entry -- status )
    DUP ATOM.ENTRY.ID _AW-CHECK-ID ?DUP IF NIP EXIT THEN
    DUP ATOM.ENTRY.TITLE 2 PICK ATOM.ENTRY.TITLE-KIND @
        _AW-CHECK-CONSTRUCT ?DUP IF NIP EXIT THEN
    DUP ATOM.ENTRY.UPDATED _AW-CHECK-DATE ?DUP IF NIP EXIT THEN
    DUP ATOM.ENTRY.PUBLISHED _AW-CHECK-DATE? ?DUP IF NIP EXIT THEN
    DUP ATOM.ENTRY.SUMMARY 2 PICK ATOM.ENTRY.SUMMARY-KIND @
        _AW-CHECK-CONSTRUCT? ?DUP IF NIP EXIT THEN
    DUP _ATOM-ENTRY-PERSONS + ['] _AW-CHECK-PERSON _AW-CHECK-EACH
        ?DUP IF NIP EXIT THEN
    DUP _ATOM-ENTRY-LINKS + ['] _AW-CHECK-LINK _AW-CHECK-EACH
        ?DUP IF NIP EXIT THEN
    DUP _ATOM-ENTRY-LINKS + _AW-CHECK-ALTERNATES ?DUP IF NIP EXIT THEN
    DUP _ATOM-ENTRY-CATEGORIES + ['] _AW-CHECK-CATEGORY _AW-CHECK-EACH
        ?DUP IF NIP EXIT THEN
    DUP _AW-CHECK-CONTENT ?DUP IF NIP EXIT THEN
    DUP ATOM.ENTRY.CONTENT-KIND @ 0= IF
        DUP _ATOM-ENTRY-LINKS + _AW-HAS-ALTERNATE? 0= IF
            DROP SYN-S-MISSING EXIT
        THEN
    THEN
    DUP _AW-NEEDS-SUMMARY? IF
        DUP ATOM.ENTRY.SUMMARY-KIND @ 0= IF DROP SYN-S-MISSING EXIT THEN
    THEN
    DROP SYN-S-OK ;

VARIABLE _AW-ID-A
VARIABLE _AW-ID-U

\ SYN-S-INVALID when two entries of LIST share an id, as the reader
\ refuses them.
: _AW-CHECK-IDS  ( list -- status )
    @ BEGIN ?DUP WHILE
        DUP ATOM.ENTRY.ID _AW-ID-U ! _AW-ID-A !
        DUP @ BEGIN ?DUP WHILE
            DUP ATOM.ENTRY.ID _AW-ID-A @ _AW-ID-U @ STR-STR= IF
                2DROP SYN-S-INVALID EXIT
            THEN
            @
        REPEAT
        @
    REPEAT SYN-S-OK ;

: _AW-EVERY-ENTRY-AUTHORED?  ( list -- flag )
    @ BEGIN ?DUP WHILE
        DUP ATOM.ENTRY.PERSON-COUNT @ 0= IF DROP 0 EXIT THEN @
    REPEAT -1 ;

: _AW-CHECK-FEED  ( feed -- status )
    DUP ATOM.FEED.ID _AW-CHECK-ID ?DUP IF NIP EXIT THEN
    DUP ATOM.FEED.TITLE 2 PICK ATOM.FEED.TITLE-KIND @
        _AW-CHECK-CONSTRUCT ?DUP IF NIP EXIT THEN
    DUP ATOM.FEED.UPDATED _AW-CHECK-DATE ?DUP IF NIP EXIT THEN
    DUP ATOM.FEED.SUBTITLE 2 PICK ATOM.FEED.SUBTITLE-KIND @
        _AW-CHECK-CONSTRUCT? ?DUP IF NIP EXIT THEN
    DUP ATOM.FEED.RIGHTS 2 PICK ATOM.FEED.RIGHTS-KIND @
        _AW-CHECK-CONSTRUCT? ?DUP IF NIP EXIT THEN
    DUP ATOM.FEED.LANG _AW-CHECK-LANG? ?DUP IF NIP EXIT THEN
    DUP _ATOM-FEED-PERSONS + ['] _AW-CHECK-PERSON _AW-CHECK-EACH
        ?DUP IF NIP EXIT THEN
    DUP _ATOM-FEED-LINKS + ['] _AW-CHECK-LINK _AW-CHECK-EACH
        ?DUP IF NIP EXIT THEN
    DUP _ATOM-FEED-LINKS + _AW-CHECK-ALTERNATES ?DUP IF NIP EXIT THEN
    DUP _ATOM-FEED-CATEGORIES + ['] _AW-CHECK-CATEGORY _AW-CHECK-EACH
        ?DUP IF NIP EXIT THEN
    DUP _ATOM-FEED-ENTRIES + ['] _AW-CHECK-ENTRY _AW-CHECK-EACH
        ?DUP IF NIP EXIT THEN
    DUP _ATOM-FEED-ENTRIES + _AW-CHECK-IDS ?DUP IF NIP EXIT THEN
    DUP ATOM.FEED.PERSON-COUNT @ 0= IF
        DUP _ATOM-FEED-ENTRIES + _AW-EVERY-ENTRY-AUTHORED? 0= IF
            DROP SYN-S-MISSING EXIT
        THEN
    THEN
    DROP SYN-S-OK ;

\ ---------------------------------------------------------------------
\ Writing, through the markup builder's output.
\ ---------------------------------------------------------------------

\ A line feed, then two spaces for each level of nesting.
CREATE _AW-LINE-BYTES 10 C, 32 C, 32 C, 32 C, 32 C, 32 C, 32 C, 32 C, 32 C,
: _AW-LINE  ( level -- )  2* 1+ _AW-LINE-BYTES SWAP XML-RAW! ;

: _AW-WS?  ( c -- flag )  DUP 32 = OVER 9 = OR OVER 10 = OR SWAP 13 = OR ;

VARIABLE _AW-VA
VARIABLE _AW-VU
VARIABLE _AW-VATTR
VARIABLE _AW-VTRAIL

\ A U as character data, or as a double-quoted attribute value when
\ ATTR? is true.  White space at either end goes as character
\ references, so a reader that trims the ends of a value keeps it.
: _AW-VALUE  ( a u attr? -- )
    _AW-VATTR ! _AW-VU ! _AW-VA !
    BEGIN _AW-VU @ IF _AW-VA @ C@ _AW-WS? ELSE 0 THEN WHILE
        _AW-VA @ C@ XML-CHAR-REF!  1 _AW-VA +!  -1 _AW-VU +!
    REPEAT
    0 _AW-VTRAIL !
    BEGIN
        _AW-VTRAIL @ _AW-VU @ < IF
            _AW-VA @ _AW-VU @ + _AW-VTRAIL @ - 1- C@ _AW-WS?
        ELSE 0 THEN
    WHILE 1 _AW-VTRAIL +! REPEAT
    _AW-VA @ _AW-VU @ _AW-VTRAIL @ -
    _AW-VATTR @ IF XML-ATTR-TEXT! ELSE XML-TEXT! THEN
    _AW-VA @ _AW-VU @ + _AW-VTRAIL @ -
    _AW-VTRAIL @ 0 ?DO DUP I + C@ XML-CHAR-REF! LOOP DROP ;

\ The equals sign and quote that open an attribute's value; the quote
\ alone closes it.
CREATE _AW-EQ-QUOTE 61 C, 34 C,

\ NAME="VALUE" in the start tag being written.
: _AW-ATTR  ( value-a value-u name-a name-u -- )
    _AW-LINE-BYTES 1+ 1 XML-RAW!  XML-RAW!  _AW-EQ-QUOTE 2 XML-RAW!
    -1 _AW-VALUE  _AW-EQ-QUOTE 1+ 1 XML-RAW! ;

\ The same, for an optional value, written only when it is not empty.
: _AW-ATTR?  ( value-a value-u name-a name-u -- )
    2 PICK IF _AW-ATTR ELSE 2DROP 2DROP THEN ;

\ <NAME>TEXT</NAME> on a line of its own at LEVEL.
: _AW-TEXT-ELEMENT  ( a u name-a name-u level -- )
    _AW-LINE 2DUP XML-< XML-> 2SWAP 0 _AW-VALUE XML-</ ;

\ The same for an optional element, written only when its text is not
\ empty.
: _AW-TEXT-ELEMENT?  ( a u name-a name-u level -- )
    3 PICK IF _AW-TEXT-ELEMENT ELSE DROP 2DROP 2DROP THEN ;

\ A text construct: type="html" for HTML, no type for text.
: _AW-TEXT-CONSTRUCT  ( a u kind name-a name-u level -- )
    _AW-LINE 2DUP XML-<
    ROT ATOM-TEXT-HTML = IF S" html" S" type" _AW-ATTR THEN
    XML-> 2SWAP 0 _AW-VALUE XML-</ ;

: _AW-PERSON  ( person level -- )
    >R
    R@ _AW-LINE S" author" XML-< XML->
    DUP ATOM.PERSON.NAME S" name" R@ 1+ _AW-TEXT-ELEMENT
    DUP ATOM.PERSON.EMAIL S" email" R@ 1+ _AW-TEXT-ELEMENT?
    ATOM.PERSON.URI S" uri" R@ 1+ _AW-TEXT-ELEMENT?
    R> _AW-LINE S" author" XML-</ ;

: _AW-LINK  ( link level -- )
    _AW-LINE S" link" XML-<
    DUP ATOM.LINK.REL S" rel" _AW-ATTR
    DUP ATOM.LINK.HREF S" href" _AW-ATTR
    DUP ATOM.LINK.TYPE S" type" _AW-ATTR?
    DUP ATOM.LINK.HREFLANG S" hreflang" _AW-ATTR?
    DUP ATOM.LINK.TITLE S" title" _AW-ATTR?
    ATOM.LINK.LENGTH S" length" _AW-ATTR?
    XML-/> ;

: _AW-CATEGORY  ( category level -- )
    _AW-LINE S" category" XML-<
    DUP ATOM.CATEGORY.TERM S" term" _AW-ATTR
    DUP ATOM.CATEGORY.SCHEME S" scheme" _AW-ATTR?
    ATOM.CATEGORY.LABEL S" label" _AW-ATTR?
    XML-/> ;

: _AW-PERSONS  ( list level -- )
    SWAP @ BEGIN ?DUP WHILE 2DUP SWAP _AW-PERSON @ REPEAT DROP ;
: _AW-LINKS  ( list level -- )
    SWAP @ BEGIN ?DUP WHILE 2DUP SWAP _AW-LINK @ REPEAT DROP ;
: _AW-CATEGORIES  ( list level -- )
    SWAP @ BEGIN ?DUP WHILE 2DUP SWAP _AW-CATEGORY @ REPEAT DROP ;

\ The entry's content: its type when the model names one, then a source
\ or its text.
: _AW-CONTENT  ( entry -- )
    2 _AW-LINE S" content" XML-<
    DUP ATOM.ENTRY.CONTENT-TYPE S" type" _AW-ATTR?
    DUP ATOM.ENTRY.CONTENT-SRC DUP IF
        S" src" _AW-ATTR DROP XML-/> EXIT
    THEN 2DROP
    XML-> ATOM.ENTRY.CONTENT 0 _AW-VALUE S" content" XML-</ ;

: _AW-ENTRY  ( entry -- )
    1 _AW-LINE S" entry" XML-< XML->
    DUP ATOM.ENTRY.ID S" id" 2 _AW-TEXT-ELEMENT
    DUP ATOM.ENTRY.TITLE 2 PICK ATOM.ENTRY.TITLE-KIND @
        S" title" 2 _AW-TEXT-CONSTRUCT
    DUP ATOM.ENTRY.UPDATED S" updated" 2 _AW-TEXT-ELEMENT
    DUP ATOM.ENTRY.PUBLISHED S" published" 2 _AW-TEXT-ELEMENT?
    DUP _ATOM-ENTRY-PERSONS + 2 _AW-PERSONS
    DUP _ATOM-ENTRY-LINKS + 2 _AW-LINKS
    DUP _ATOM-ENTRY-CATEGORIES + 2 _AW-CATEGORIES
    DUP ATOM.ENTRY.SUMMARY-KIND @ IF
        DUP ATOM.ENTRY.SUMMARY 2 PICK ATOM.ENTRY.SUMMARY-KIND @
            S" summary" 2 _AW-TEXT-CONSTRUCT
    THEN
    DUP ATOM.ENTRY.CONTENT-KIND @ IF DUP _AW-CONTENT THEN
    DROP 1 _AW-LINE S" entry" XML-</ ;

: _AW-WRITE  ( feed -- )
    S" xml" S" version='1.0' encoding='utf-8'" XML-PI!
    0 _AW-LINE S" feed" XML-<
    S" http://www.w3.org/2005/Atom" S" xmlns" _AW-ATTR
    DUP ATOM.FEED.LANG S" xml:lang" _AW-ATTR?
    XML->
    DUP ATOM.FEED.ID S" id" 1 _AW-TEXT-ELEMENT
    DUP ATOM.FEED.TITLE 2 PICK ATOM.FEED.TITLE-KIND @
        S" title" 1 _AW-TEXT-CONSTRUCT
    DUP ATOM.FEED.SUBTITLE-KIND @ IF
        DUP ATOM.FEED.SUBTITLE 2 PICK ATOM.FEED.SUBTITLE-KIND @
            S" subtitle" 1 _AW-TEXT-CONSTRUCT
    THEN
    DUP ATOM.FEED.UPDATED S" updated" 1 _AW-TEXT-ELEMENT
    DUP ATOM.FEED.RIGHTS-KIND @ IF
        DUP ATOM.FEED.RIGHTS 2 PICK ATOM.FEED.RIGHTS-KIND @
            S" rights" 1 _AW-TEXT-CONSTRUCT
    THEN
    DUP _ATOM-FEED-PERSONS + 1 _AW-PERSONS
    DUP _ATOM-FEED-LINKS + 1 _AW-LINKS
    DUP _ATOM-FEED-CATEGORIES + 1 _AW-CATEGORIES
    _ATOM-FEED-ENTRIES + @ BEGIN ?DUP WHILE DUP _AW-ENTRY @ REPEAT
    0 _AW-LINE S" feed" XML-</ 0 _AW-LINE ;

\ Write FEED as an Atom 1.0 document into the DEST-U bytes at DEST-A.
\ SYN-S-OK gives the bytes written; SYN-S-CAPACITY the bytes the whole
\ document needs, the destination holding its first bytes; any other
\ status refuses the model with a count of 0 and writes nothing.  The
\ destination must lie apart from the model's arena.
: ATOM-FEED-ENCODE  ( feed dest-a dest-u -- count status )
    DUP 0< IF 2DROP DROP 0 SYN-S-INVALID EXIT THEN
    DUP IF
        OVER 0= IF 2DROP DROP 0 SYN-S-INVALID EXIT THEN
        2DUP MSPAN-NONWRAPPING? 0= IF 2DROP DROP 0 SYN-S-INVALID EXIT THEN
    THEN
    2 PICK 0= IF 2DROP DROP 0 SYN-S-INVALID EXIT THEN
    2 PICK _AW-CHECK-FEED ?DUP IF >R 2DROP DROP 0 R> EXIT THEN
    XML-SET-OUTPUT _AW-WRITE
    XML-OUTPUT-NEED XML-OUTPUT-OK? IF SYN-S-OK ELSE SYN-S-CAPACITY THEN
    0 0 XML-SET-OUTPUT ;
