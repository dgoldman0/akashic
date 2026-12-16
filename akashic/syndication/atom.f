\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ atom.f - Atom 1.0 codec and typed model, sized to content
\
\ The complete typed implementation is kept in this top-level syndication
\ package.  It has no Streams, TUI, Desk, VFS, Practice, or Agent dependency.
\ Records, strings and lists live in the decode's arena (model.f): each
\ field as long as its text, and persons, links, categories and entries
\ as many as the document holds.

PROVIDED akashic-syndication-atom

REQUIRE xml-common.f
REQUIRE ../utils/string.f

1 CONSTANT ATOM-TEXT-TEXT
2 CONSTANT ATOM-TEXT-HTML
3 CONSTANT ATOM-TEXT-XHTML
4 CONSTANT ATOM-TEXT-MEDIA

\ ---------------------------------------------------------------------
\ Person, link, and category constructs.  Each is a list item: its first
\ cell links the next.
\ ---------------------------------------------------------------------

 8 CONSTANT _ATOM-PERSON-NAME
24 CONSTANT _ATOM-PERSON-EMAIL
40 CONSTANT _ATOM-PERSON-URI
56 CONSTANT ATOM-PERSON-SIZE

: ATOM.PERSON.NAME   ( person -- a u ) _ATOM-PERSON-NAME + CARENA-SPAN@ ;
: ATOM.PERSON.EMAIL  ( person -- a u ) _ATOM-PERSON-EMAIL + CARENA-SPAN@ ;
: ATOM.PERSON.URI    ( person -- a u ) _ATOM-PERSON-URI + CARENA-SPAN@ ;

  8 CONSTANT _ATOM-LINK-REL
 24 CONSTANT _ATOM-LINK-HREF
 40 CONSTANT _ATOM-LINK-TYPE
 56 CONSTANT _ATOM-LINK-HREFLANG
 72 CONSTANT _ATOM-LINK-TITLE
 88 CONSTANT _ATOM-LINK-LENGTH
104 CONSTANT ATOM-LINK-SIZE

: ATOM.LINK.REL       ( link -- a u ) _ATOM-LINK-REL + CARENA-SPAN@ ;
: ATOM.LINK.HREF      ( link -- a u ) _ATOM-LINK-HREF + CARENA-SPAN@ ;
: ATOM.LINK.TYPE      ( link -- a u ) _ATOM-LINK-TYPE + CARENA-SPAN@ ;
: ATOM.LINK.HREFLANG  ( link -- a u ) _ATOM-LINK-HREFLANG + CARENA-SPAN@ ;
: ATOM.LINK.TITLE     ( link -- a u ) _ATOM-LINK-TITLE + CARENA-SPAN@ ;
: ATOM.LINK.LENGTH    ( link -- a u ) _ATOM-LINK-LENGTH + CARENA-SPAN@ ;

 8 CONSTANT _ATOM-CAT-TERM
24 CONSTANT _ATOM-CAT-SCHEME
40 CONSTANT _ATOM-CAT-LABEL
56 CONSTANT ATOM-CATEGORY-SIZE

: ATOM.CATEGORY.TERM    ( category -- a u ) _ATOM-CAT-TERM + CARENA-SPAN@ ;
: ATOM.CATEGORY.SCHEME  ( category -- a u ) _ATOM-CAT-SCHEME + CARENA-SPAN@ ;
: ATOM.CATEGORY.LABEL   ( category -- a u ) _ATOM-CAT-LABEL + CARENA-SPAN@ ;

\ ---------------------------------------------------------------------
\ Entry and feed.
\ ---------------------------------------------------------------------

  8 CONSTANT _ATOM-ENTRY-TITLE-KIND
 16 CONSTANT _ATOM-ENTRY-SUMMARY-KIND
 24 CONSTANT _ATOM-ENTRY-CONTENT-KIND
 32 CONSTANT _ATOM-ENTRY-ID
 48 CONSTANT _ATOM-ENTRY-TITLE
 64 CONSTANT _ATOM-ENTRY-UPDATED
 80 CONSTANT _ATOM-ENTRY-PUBLISHED
 96 CONSTANT _ATOM-ENTRY-SUMMARY
112 CONSTANT _ATOM-ENTRY-CONTENT
128 CONSTANT _ATOM-ENTRY-CONTENT-TYPE
144 CONSTANT _ATOM-ENTRY-CONTENT-SRC
160 CONSTANT _ATOM-ENTRY-PERSONS
184 CONSTANT _ATOM-ENTRY-LINKS
208 CONSTANT _ATOM-ENTRY-CATEGORIES
232 CONSTANT ATOM-ENTRY-SIZE

: ATOM.ENTRY.TITLE-KIND  ( entry -- a ) _ATOM-ENTRY-TITLE-KIND + ;
: ATOM.ENTRY.SUMMARY-KIND  ( entry -- a ) _ATOM-ENTRY-SUMMARY-KIND + ;
: ATOM.ENTRY.CONTENT-KIND  ( entry -- a ) _ATOM-ENTRY-CONTENT-KIND + ;
: ATOM.ENTRY.PERSON-COUNT  ( entry -- a )
    _ATOM-ENTRY-PERSONS + SYN-LIST.COUNT ;
: ATOM.ENTRY.LINK-COUNT  ( entry -- a ) _ATOM-ENTRY-LINKS + SYN-LIST.COUNT ;
: ATOM.ENTRY.CATEGORY-COUNT  ( entry -- a )
    _ATOM-ENTRY-CATEGORIES + SYN-LIST.COUNT ;
: ATOM.ENTRY.ID         ( entry -- a u ) _ATOM-ENTRY-ID + CARENA-SPAN@ ;
: ATOM.ENTRY.TITLE      ( entry -- a u ) _ATOM-ENTRY-TITLE + CARENA-SPAN@ ;
: ATOM.ENTRY.UPDATED    ( entry -- a u ) _ATOM-ENTRY-UPDATED + CARENA-SPAN@ ;
: ATOM.ENTRY.PUBLISHED  ( entry -- a u ) _ATOM-ENTRY-PUBLISHED + CARENA-SPAN@ ;
: ATOM.ENTRY.SUMMARY    ( entry -- a u ) _ATOM-ENTRY-SUMMARY + CARENA-SPAN@ ;
: ATOM.ENTRY.CONTENT    ( entry -- a u ) _ATOM-ENTRY-CONTENT + CARENA-SPAN@ ;
: ATOM.ENTRY.CONTENT-TYPE  ( entry -- a u )
    _ATOM-ENTRY-CONTENT-TYPE + CARENA-SPAN@ ;
: ATOM.ENTRY.CONTENT-SRC  ( entry -- a u )
    _ATOM-ENTRY-CONTENT-SRC + CARENA-SPAN@ ;

: ATOM.ENTRY.PERSON  ( index entry -- person | 0 )
    _ATOM-ENTRY-PERSONS + SYN-LIST-NTH ;
: ATOM.ENTRY.LINK  ( index entry -- link | 0 )
    _ATOM-ENTRY-LINKS + SYN-LIST-NTH ;
: ATOM.ENTRY.CATEGORY  ( index entry -- category | 0 )
    _ATOM-ENTRY-CATEGORIES + SYN-LIST-NTH ;

  0 CONSTANT _ATOM-FEED-TITLE-KIND
  8 CONSTANT _ATOM-FEED-SUBTITLE-KIND
 16 CONSTANT _ATOM-FEED-RIGHTS-KIND
 24 CONSTANT _ATOM-FEED-ID
 40 CONSTANT _ATOM-FEED-TITLE
 56 CONSTANT _ATOM-FEED-UPDATED
 72 CONSTANT _ATOM-FEED-SUBTITLE
 88 CONSTANT _ATOM-FEED-RIGHTS
104 CONSTANT _ATOM-FEED-LANG
120 CONSTANT _ATOM-FEED-PERSONS
144 CONSTANT _ATOM-FEED-LINKS
168 CONSTANT _ATOM-FEED-CATEGORIES
192 CONSTANT _ATOM-FEED-ENTRIES
216 CONSTANT _ATOM-FEED-TABLE
224 CONSTANT ATOM-FEED-SIZE

: ATOM.FEED.TITLE-KIND  ( feed -- a ) _ATOM-FEED-TITLE-KIND + ;
: ATOM.FEED.SUBTITLE-KIND  ( feed -- a ) _ATOM-FEED-SUBTITLE-KIND + ;
: ATOM.FEED.RIGHTS-KIND  ( feed -- a ) _ATOM-FEED-RIGHTS-KIND + ;
: ATOM.FEED.PERSON-COUNT  ( feed -- a ) _ATOM-FEED-PERSONS + SYN-LIST.COUNT ;
: ATOM.FEED.LINK-COUNT  ( feed -- a ) _ATOM-FEED-LINKS + SYN-LIST.COUNT ;
: ATOM.FEED.CATEGORY-COUNT  ( feed -- a )
    _ATOM-FEED-CATEGORIES + SYN-LIST.COUNT ;
: ATOM.FEED.COUNT  ( feed -- a ) _ATOM-FEED-ENTRIES + SYN-LIST.COUNT ;
: ATOM.FEED.ID        ( feed -- a u ) _ATOM-FEED-ID + CARENA-SPAN@ ;
: ATOM.FEED.TITLE     ( feed -- a u ) _ATOM-FEED-TITLE + CARENA-SPAN@ ;
: ATOM.FEED.UPDATED   ( feed -- a u ) _ATOM-FEED-UPDATED + CARENA-SPAN@ ;
: ATOM.FEED.SUBTITLE  ( feed -- a u ) _ATOM-FEED-SUBTITLE + CARENA-SPAN@ ;
: ATOM.FEED.RIGHTS    ( feed -- a u ) _ATOM-FEED-RIGHTS + CARENA-SPAN@ ;
: ATOM.FEED.LANG      ( feed -- a u ) _ATOM-FEED-LANG + CARENA-SPAN@ ;
: ATOM.FEED.PERSON  ( index feed -- person | 0 )
    _ATOM-FEED-PERSONS + SYN-LIST-NTH ;
: ATOM.FEED.LINK  ( index feed -- link | 0 )
    _ATOM-FEED-LINKS + SYN-LIST-NTH ;
: ATOM.FEED.CATEGORY  ( index feed -- category | 0 )
    _ATOM-FEED-CATEGORIES + SYN-LIST-NTH ;
\ Entry INDEX from the table a decode built, or from the list when the
\ feed was built or grown since (atom-writer.f), or 0.
: ATOM.FEED.ENTRY  ( index feed -- entry | 0 )
    DUP _ATOM-FEED-TABLE + @ ?DUP IF
        SWAP ATOM.FEED.COUNT @ SYN-TABLE-NTH EXIT
    THEN
    _ATOM-FEED-ENTRIES + SYN-LIST-NTH ;

\ ---------------------------------------------------------------------
\ Decoder helpers.
\ ---------------------------------------------------------------------

VARIABLE _ATOM-CUR-A
VARIABLE _ATOM-CUR-U
VARIABLE _ATOM-NA
VARIABLE _ATOM-NU
VARIABLE _ATOM-ELEM-A
VARIABLE _ATOM-ELEM-U
VARIABLE _ATOM-DEST
VARIABLE _ATOM-FLAGS
VARIABLE _ATOM-ENTRY
VARIABLE _ATOM-PERSON-CUR-A
VARIABLE _ATOM-PERSON-CUR-U
VARIABLE _ATOM-PERSON-FLAGS
VARIABLE _ATOM-ENTRY-CUR-A
VARIABLE _ATOM-ENTRY-CUR-U
VARIABLE _ATOM-ENTRY-FLAGS
VARIABLE _ATOM-TARGET
CREATE _ATOM-TMP CARENA-SPAN-SIZE ALLOT

: _ATOM-CHILD  ( cursor-a cursor-u -- child-a child-u name-a name-u flag status )
    BEGIN
        MU-SKIP-WS
        DUP 0= IF 2DROP 0 0 0 0 0 SYN-S-INVALID EXIT THEN
        2DUP MU-TAG-TYPE
        DUP MU-T-CLOSE = IF DROP 2DROP 0 0 0 0 0 SYN-S-OK EXIT THEN
        DUP MU-T-COMMENT = IF
            DROP MU-SKIP-COMMENT
        ELSE
            DUP MU-T-OPEN = OVER MU-T-SELF-CLOSE = OR 0= IF
                DROP 2DROP 0 0 0 0 0 SYN-S-INVALID EXIT
            THEN
            DROP 2DUP MU-GET-TAG-NAME _ATOM-NU ! _ATOM-NA ! 2DROP
            _ATOM-NA @ _ATOM-NU @ -1 SYN-S-OK EXIT
        THEN
    AGAIN ;

: _ATOM-ATTR  ( element-a element-u key-a key-u field -- found status )
    SX-ATTR-COPY ;

: _ATOM-OPTIONAL-ATTR  ( element-a element-u key-a key-u field -- status )
    _ATOM-ATTR DUP IF NIP EXIT THEN DROP DROP SYN-S-OK ;

: _ATOM-REQUIRED-ATTR  ( element-a element-u key-a key-u field -- status )
    _ATOM-ATTR DUP IF NIP EXIT THEN DROP
    IF SYN-S-OK ELSE SYN-S-MISSING THEN ;

\ The value _ATOM-ATTR last put in _ATOM-TMP.
: _ATOM-TMP$  ( -- a u ) _ATOM-TMP CARENA-SPAN@ ;

: _ATOM-ELEMENT-NS  ( element-a element-u -- status )
    S" xmlns" _ATOM-TMP _ATOM-ATTR
    DUP IF NIP EXIT THEN DROP
    0= IF SYN-S-OK EXIT THEN
    _ATOM-TMP$ S" http://www.w3.org/2005/Atom" STR-STR= IF
        SYN-S-OK
    ELSE
        SYN-S-UNSUPPORTED
    THEN ;

VARIABLE _ATOM-TEXT-D
VARIABLE _ATOM-TEXT-K

: _ATOM-TEXT-CONSTRUCT  ( element-a element-u field kind-cell -- status )
    _ATOM-TEXT-K ! _ATOM-TEXT-D !
    _ATOM-ELEM-U ! _ATOM-ELEM-A !
    _ATOM-ELEM-A @ _ATOM-ELEM-U @ S" type" _ATOM-TMP _ATOM-ATTR
    DUP IF NIP EXIT THEN DROP
    IF
        _ATOM-TMP$ S" text" STR-STR= IF ATOM-TEXT-TEXT
        ELSE _ATOM-TMP$ S" html" STR-STR= IF ATOM-TEXT-HTML
        ELSE _ATOM-TMP$ S" xhtml" STR-STR= IF ATOM-TEXT-XHTML
        ELSE SYN-S-UNSUPPORTED EXIT THEN THEN THEN
    ELSE
        ATOM-TEXT-TEXT
    THEN DUP _ATOM-TEXT-K @ !
    ATOM-TEXT-XHTML = IF SYN-S-UNSUPPORTED EXIT THEN
    _ATOM-ELEM-A @ _ATOM-ELEM-U @ _ATOM-TEXT-D @ SX-ELEMENT-TEXT ;

VARIABLE _ATOM-CONTENT-HAS-SRC

: _ATOM-EXTERNAL-CONTENT-EMPTY?  ( element-a element-u -- flag )
    2DUP MU-TAG-TYPE MU-T-SELF-CLOSE = IF 2DROP -1 EXIT THEN
    MU-INNER MU-SKIP-WS NIP 0= ;

: _ATOM-DECODE-PERSON  ( element-a element-u person -- status )
    _ATOM-TARGET ! _ATOM-ELEM-U ! _ATOM-ELEM-A ! 0 _ATOM-PERSON-FLAGS !
    _ATOM-ELEM-A @ _ATOM-ELEM-U @ MU-ENTER
        _ATOM-PERSON-CUR-U ! _ATOM-PERSON-CUR-A !
    BEGIN
        _ATOM-PERSON-CUR-A @ _ATOM-PERSON-CUR-U @ _ATOM-CHILD
        DUP IF >R 2DROP 2DROP DROP R> EXIT THEN DROP
        0= IF
            2DROP 2DROP
            _ATOM-PERSON-FLAGS @ 1 AND
                IF SYN-S-OK ELSE SYN-S-MISSING THEN EXIT
        THEN
        _ATOM-NU ! _ATOM-NA !
        _ATOM-PERSON-CUR-U ! _ATOM-PERSON-CUR-A !
        _ATOM-NA @ _ATOM-NU @ S" name" STR-STR= IF
            _ATOM-PERSON-CUR-A @ _ATOM-PERSON-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-PERSON-FLAGS @ 1 AND IF SYN-S-INVALID EXIT THEN
            _ATOM-PERSON-CUR-A @ _ATOM-PERSON-CUR-U @
                _ATOM-TARGET @ _ATOM-PERSON-NAME +
                SX-ELEMENT-TEXT ?DUP IF EXIT THEN 1 _ATOM-PERSON-FLAGS +!
        ELSE _ATOM-NA @ _ATOM-NU @ S" email" STR-STR= IF
            _ATOM-PERSON-CUR-A @ _ATOM-PERSON-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-PERSON-FLAGS @ 2 AND IF SYN-S-INVALID EXIT THEN
            _ATOM-PERSON-CUR-A @ _ATOM-PERSON-CUR-U @
                _ATOM-TARGET @ _ATOM-PERSON-EMAIL +
                SX-ELEMENT-TEXT ?DUP IF EXIT THEN 2 _ATOM-PERSON-FLAGS +!
        ELSE _ATOM-NA @ _ATOM-NU @ S" uri" STR-STR= IF
            _ATOM-PERSON-CUR-A @ _ATOM-PERSON-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-PERSON-FLAGS @ 4 AND IF SYN-S-INVALID EXIT THEN
            _ATOM-PERSON-CUR-A @ _ATOM-PERSON-CUR-U @
                _ATOM-TARGET @ _ATOM-PERSON-URI +
                SX-ELEMENT-TEXT ?DUP IF EXIT THEN 4 _ATOM-PERSON-FLAGS +!
        THEN THEN THEN
        _ATOM-PERSON-CUR-A @ _ATOM-PERSON-CUR-U @ MU-SKIP-ELEMENT
            _ATOM-PERSON-CUR-U ! _ATOM-PERSON-CUR-A !
    AGAIN ;

: _ATOM-DECODE-LINK  ( element-a element-u link -- status )
    _ATOM-TARGET ! _ATOM-ELEM-U ! _ATOM-ELEM-A !
    _ATOM-ELEM-A @ _ATOM-ELEM-U @ S" href"
        _ATOM-TARGET @ _ATOM-LINK-HREF + _ATOM-REQUIRED-ATTR
        ?DUP IF EXIT THEN
    _ATOM-ELEM-A @ _ATOM-ELEM-U @ S" rel"
        _ATOM-TARGET @ _ATOM-LINK-REL + _ATOM-ATTR
        DUP IF NIP EXIT THEN DROP
    0= IF S" alternate" _ATOM-TARGET @ _ATOM-LINK-REL + SX-COPY-XML-TEXT
        ?DUP IF EXIT THEN
    THEN
    _ATOM-ELEM-A @ _ATOM-ELEM-U @ S" type"
        _ATOM-TARGET @ _ATOM-LINK-TYPE + _ATOM-OPTIONAL-ATTR
        ?DUP IF EXIT THEN
    _ATOM-ELEM-A @ _ATOM-ELEM-U @ S" hreflang"
        _ATOM-TARGET @ _ATOM-LINK-HREFLANG + _ATOM-OPTIONAL-ATTR
        ?DUP IF EXIT THEN
    _ATOM-ELEM-A @ _ATOM-ELEM-U @ S" title"
        _ATOM-TARGET @ _ATOM-LINK-TITLE + _ATOM-OPTIONAL-ATTR
        ?DUP IF EXIT THEN
    _ATOM-ELEM-A @ _ATOM-ELEM-U @ S" length"
        _ATOM-TARGET @ _ATOM-LINK-LENGTH + _ATOM-OPTIONAL-ATTR ;

: _ATOM-DECODE-CATEGORY  ( element-a element-u category -- status )
    _ATOM-TARGET ! _ATOM-ELEM-U ! _ATOM-ELEM-A !
    _ATOM-ELEM-A @ _ATOM-ELEM-U @ S" term"
        _ATOM-TARGET @ _ATOM-CAT-TERM + _ATOM-REQUIRED-ATTR
        ?DUP IF EXIT THEN
    _ATOM-ELEM-A @ _ATOM-ELEM-U @ S" scheme"
        _ATOM-TARGET @ _ATOM-CAT-SCHEME + _ATOM-OPTIONAL-ATTR
        ?DUP IF EXIT THEN
    _ATOM-ELEM-A @ _ATOM-ELEM-U @ S" label"
        _ATOM-TARGET @ _ATOM-CAT-LABEL + _ATOM-OPTIONAL-ATTR ;

\ A new record of SIZE bytes appended to LIST, or 0 and the refusal.
: _ATOM-NEW  ( list size -- record status )
    SYN-ALLOT ?DUP IF >R 2DROP 0 R> EXIT THEN
    DUP ROT SYN-LIST-APPEND SYN-S-OK ;

: _ATOM-ADD-PERSON  ( element-a element-u list -- status )
    ATOM-PERSON-SIZE _ATOM-NEW ?DUP IF >R DROP 2DROP R> EXIT THEN
    _ATOM-DECODE-PERSON ;

: _ATOM-ADD-LINK  ( element-a element-u list -- status )
    ATOM-LINK-SIZE _ATOM-NEW ?DUP IF >R DROP 2DROP R> EXIT THEN
    _ATOM-DECODE-LINK ;

: _ATOM-ADD-CATEGORY  ( element-a element-u list -- status )
    ATOM-CATEGORY-SIZE _ATOM-NEW ?DUP IF >R DROP 2DROP R> EXIT THEN
    _ATOM-DECODE-CATEGORY ;

VARIABLE _ATOM-U-A
VARIABLE _ATOM-U-U

\ Whether ENTRY's id differs from the id of every entry LIST holds.
: _ATOM-ID-UNIQUE?  ( entry list -- flag )
    SWAP ATOM.ENTRY.ID _ATOM-U-U ! _ATOM-U-A !
    @
    BEGIN ?DUP WHILE
        DUP ATOM.ENTRY.ID _ATOM-U-A @ _ATOM-U-U @ STR-STR= IF
            DROP 0 EXIT
        THEN
        @
    REPEAT
    -1 ;

: _ATOM-DECODE-ENTRY  ( element-a element-u entry -- status )
    _ATOM-ENTRY ! 0 _ATOM-ENTRY-FLAGS !
    MU-ENTER _ATOM-ENTRY-CUR-U ! _ATOM-ENTRY-CUR-A !
    BEGIN
        _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @ _ATOM-CHILD
        DUP IF >R 2DROP 2DROP DROP R> EXIT THEN DROP
        0= IF
            2DROP 2DROP
            _ATOM-ENTRY-FLAGS @ 7 AND 7 =
                IF SYN-S-OK ELSE SYN-S-MISSING THEN EXIT
        THEN
        _ATOM-NU ! _ATOM-NA ! _ATOM-ENTRY-CUR-U ! _ATOM-ENTRY-CUR-A !
        _ATOM-NA @ _ATOM-NU @ S" id" STR-STR= IF
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-ENTRY-FLAGS @ 1 AND IF SYN-S-INVALID EXIT THEN
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @
                _ATOM-ENTRY @ _ATOM-ENTRY-ID +
                SX-ELEMENT-TEXT ?DUP IF EXIT THEN 1 _ATOM-ENTRY-FLAGS +!
        ELSE _ATOM-NA @ _ATOM-NU @ S" title" STR-STR= IF
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-ENTRY-FLAGS @ 2 AND IF SYN-S-INVALID EXIT THEN
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @
                _ATOM-ENTRY @ _ATOM-ENTRY-TITLE +
                _ATOM-ENTRY @ _ATOM-ENTRY-TITLE-KIND + _ATOM-TEXT-CONSTRUCT
                ?DUP IF EXIT THEN 2 _ATOM-ENTRY-FLAGS +!
        ELSE _ATOM-NA @ _ATOM-NU @ S" updated" STR-STR= IF
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-ENTRY-FLAGS @ 4 AND IF SYN-S-INVALID EXIT THEN
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @
                _ATOM-ENTRY @ _ATOM-ENTRY-UPDATED +
                SX-ELEMENT-TEXT ?DUP IF EXIT THEN 4 _ATOM-ENTRY-FLAGS +!
        ELSE _ATOM-NA @ _ATOM-NU @ S" published" STR-STR= IF
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-ENTRY-FLAGS @ 8 AND IF SYN-S-INVALID EXIT THEN
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @
                _ATOM-ENTRY @ _ATOM-ENTRY-PUBLISHED +
                SX-ELEMENT-TEXT ?DUP IF EXIT THEN 8 _ATOM-ENTRY-FLAGS +!
        ELSE _ATOM-NA @ _ATOM-NU @ S" summary" STR-STR= IF
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-ENTRY-FLAGS @ 16 AND IF SYN-S-INVALID EXIT THEN
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @
                _ATOM-ENTRY @ _ATOM-ENTRY-SUMMARY +
                _ATOM-ENTRY @ _ATOM-ENTRY-SUMMARY-KIND + _ATOM-TEXT-CONSTRUCT
                ?DUP IF EXIT THEN 16 _ATOM-ENTRY-FLAGS +!
        ELSE _ATOM-NA @ _ATOM-NU @ S" content" STR-STR= IF
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-ENTRY-FLAGS @ 32 AND IF SYN-S-INVALID EXIT THEN
            0 _ATOM-CONTENT-HAS-SRC !
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @ S" src"
                _ATOM-ENTRY @ _ATOM-ENTRY-CONTENT-SRC + _ATOM-ATTR
                DUP IF NIP EXIT THEN DROP
            IF
                _ATOM-ENTRY @ ATOM.ENTRY.CONTENT-SRC NIP 0= IF
                    SYN-S-INVALID EXIT
                THEN
                -1 _ATOM-CONTENT-HAS-SRC !
            THEN
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @ S" type"
                _ATOM-ENTRY @ _ATOM-ENTRY-CONTENT-TYPE + _ATOM-OPTIONAL-ATTR
                ?DUP IF EXIT THEN
            _ATOM-ENTRY @ ATOM.ENTRY.CONTENT-TYPE S" xhtml" STR-STR= IF
                SYN-S-UNSUPPORTED EXIT
            THEN
            _ATOM-CONTENT-HAS-SRC @ 0= IF
                _ATOM-ENTRY @ ATOM.ENTRY.CONTENT-TYPE DUP 0= IF
                    2DROP -1
                ELSE
                    2DUP S" text" STR-STR=
                    >R S" html" STR-STR= R> OR
                THEN
                IF
                _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @
                    _ATOM-ENTRY @ _ATOM-ENTRY-CONTENT +
                    _ATOM-ENTRY @ _ATOM-ENTRY-CONTENT-KIND +
                    _ATOM-TEXT-CONSTRUCT ?DUP IF EXIT THEN
                ELSE
                    ATOM-TEXT-MEDIA
                        _ATOM-ENTRY @ _ATOM-ENTRY-CONTENT-KIND + !
                    _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @
                        _ATOM-ENTRY @ _ATOM-ENTRY-CONTENT +
                        SX-ELEMENT-TEXT ?DUP IF EXIT THEN
                THEN
            ELSE
                _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @
                    _ATOM-EXTERNAL-CONTENT-EMPTY? 0= IF
                    SYN-S-INVALID EXIT
                THEN
                ATOM-TEXT-MEDIA _ATOM-ENTRY @ _ATOM-ENTRY-CONTENT-KIND + !
            THEN
            32 _ATOM-ENTRY-FLAGS +!
        ELSE _ATOM-NA @ _ATOM-NU @ S" author" STR-STR= IF
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @
                _ATOM-ENTRY @ _ATOM-ENTRY-PERSONS + _ATOM-ADD-PERSON
                ?DUP IF EXIT THEN
        ELSE _ATOM-NA @ _ATOM-NU @ S" link" STR-STR= IF
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @
                _ATOM-ENTRY @ _ATOM-ENTRY-LINKS + _ATOM-ADD-LINK
                ?DUP IF EXIT THEN
        ELSE _ATOM-NA @ _ATOM-NU @ S" category" STR-STR= IF
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @
                _ATOM-ENTRY @ _ATOM-ENTRY-CATEGORIES + _ATOM-ADD-CATEGORY
                ?DUP IF EXIT THEN
        THEN THEN THEN THEN THEN THEN THEN THEN THEN
        _ATOM-ENTRY-CUR-A @ _ATOM-ENTRY-CUR-U @ MU-SKIP-ELEMENT
            _ATOM-ENTRY-CUR-U ! _ATOM-ENTRY-CUR-A !
    AGAIN ;

VARIABLE _ATOM-ROOT-A
VARIABLE _ATOM-ROOT-U
VARIABLE _ATOM-IN-A
VARIABLE _ATOM-IN-U

: _ATOM-DECODE-INTO  ( document-a document-u feed -- status )
    _ATOM-DEST ! _ATOM-IN-U ! _ATOM-IN-A !
    _ATOM-IN-A @ _ATOM-IN-U @ SX-VALIDATE ?DUP IF EXIT THEN
    _ATOM-IN-A @ _ATOM-IN-U @ SX-ROOT
    DUP IF >R 2DROP R> EXIT THEN DROP
    _ATOM-ROOT-U ! _ATOM-ROOT-A !
    _ATOM-ROOT-A @ _ATOM-ROOT-U @ MU-GET-TAG-NAME
        _ATOM-NU ! _ATOM-NA ! 2DROP
    _ATOM-NA @ _ATOM-NU @ S" feed" STR-STR= 0= IF SYN-S-UNSUPPORTED EXIT THEN
    _ATOM-ROOT-A @ _ATOM-ROOT-U @ S" xmlns" _ATOM-TMP
        _ATOM-REQUIRED-ATTR ?DUP IF EXIT THEN
    _ATOM-TMP$ S" http://www.w3.org/2005/Atom" STR-STR= 0= IF
        SYN-S-UNSUPPORTED EXIT
    THEN
    _ATOM-ROOT-A @ _ATOM-ROOT-U @ S" xml:lang"
        _ATOM-DEST @ _ATOM-FEED-LANG + _ATOM-OPTIONAL-ATTR ?DUP IF EXIT THEN
    0 _ATOM-FLAGS !
    _ATOM-ROOT-A @ _ATOM-ROOT-U @ MU-ENTER _ATOM-CUR-U ! _ATOM-CUR-A !
    BEGIN
        _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-CHILD
        DUP IF >R 2DROP 2DROP DROP R> EXIT THEN DROP
        0= IF
            2DROP 2DROP
            _ATOM-FLAGS @ 7 AND 7 <> IF SYN-S-MISSING EXIT THEN
            _ATOM-DEST @ ATOM.FEED.PERSON-COUNT @ 0= IF
                _ATOM-DEST @ _ATOM-FEED-ENTRIES + @
                BEGIN ?DUP WHILE
                    DUP ATOM.ENTRY.PERSON-COUNT @ 0= IF
                        DROP SYN-S-MISSING EXIT
                    THEN
                    @
                REPEAT
            THEN
            _ATOM-DEST @ _ATOM-FEED-ENTRIES + SYN-LIST-TABLE
            ?DUP IF NIP EXIT THEN
            _ATOM-DEST @ _ATOM-FEED-TABLE + ! SYN-S-OK EXIT
        THEN
        _ATOM-NU ! _ATOM-NA ! _ATOM-CUR-U ! _ATOM-CUR-A !
        _ATOM-NA @ _ATOM-NU @ S" id" STR-STR= IF
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-FLAGS @ 1 AND IF SYN-S-INVALID EXIT THEN
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-DEST @ _ATOM-FEED-ID +
                SX-ELEMENT-TEXT ?DUP IF EXIT THEN 1 _ATOM-FLAGS +!
        ELSE _ATOM-NA @ _ATOM-NU @ S" title" STR-STR= IF
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-FLAGS @ 2 AND IF SYN-S-INVALID EXIT THEN
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-DEST @ _ATOM-FEED-TITLE +
                _ATOM-DEST @ _ATOM-FEED-TITLE-KIND + _ATOM-TEXT-CONSTRUCT
                ?DUP IF EXIT THEN 2 _ATOM-FLAGS +!
        ELSE _ATOM-NA @ _ATOM-NU @ S" updated" STR-STR= IF
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-FLAGS @ 4 AND IF SYN-S-INVALID EXIT THEN
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-DEST @ _ATOM-FEED-UPDATED +
                SX-ELEMENT-TEXT ?DUP IF EXIT THEN 4 _ATOM-FLAGS +!
        ELSE _ATOM-NA @ _ATOM-NU @ S" subtitle" STR-STR= IF
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-FLAGS @ 8 AND IF SYN-S-INVALID EXIT THEN
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-DEST @ _ATOM-FEED-SUBTITLE +
                _ATOM-DEST @ _ATOM-FEED-SUBTITLE-KIND +
                _ATOM-TEXT-CONSTRUCT ?DUP IF EXIT THEN
            8 _ATOM-FLAGS +!
        ELSE _ATOM-NA @ _ATOM-NU @ S" rights" STR-STR= IF
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-FLAGS @ 16 AND IF SYN-S-INVALID EXIT THEN
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-DEST @ _ATOM-FEED-RIGHTS +
                _ATOM-DEST @ _ATOM-FEED-RIGHTS-KIND +
                _ATOM-TEXT-CONSTRUCT ?DUP IF EXIT THEN
            16 _ATOM-FLAGS +!
        ELSE _ATOM-NA @ _ATOM-NU @ S" author" STR-STR= IF
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-DEST @ _ATOM-FEED-PERSONS +
                _ATOM-ADD-PERSON
                ?DUP IF EXIT THEN
        ELSE _ATOM-NA @ _ATOM-NU @ S" link" STR-STR= IF
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-DEST @ _ATOM-FEED-LINKS +
                _ATOM-ADD-LINK
                ?DUP IF EXIT THEN
        ELSE _ATOM-NA @ _ATOM-NU @ S" category" STR-STR= IF
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-DEST @ _ATOM-FEED-CATEGORIES +
                _ATOM-ADD-CATEGORY
                ?DUP IF EXIT THEN
        ELSE _ATOM-NA @ _ATOM-NU @ S" entry" STR-STR= IF
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-ELEMENT-NS
                ?DUP IF EXIT THEN
            ATOM-ENTRY-SIZE SYN-ALLOT ?DUP IF NIP EXIT THEN _ATOM-ENTRY !
            _ATOM-CUR-A @ _ATOM-CUR-U @ _ATOM-ENTRY @ _ATOM-DECODE-ENTRY
                ?DUP IF EXIT THEN
            _ATOM-ENTRY @ _ATOM-DEST @ _ATOM-FEED-ENTRIES + _ATOM-ID-UNIQUE?
            0= IF SYN-S-INVALID EXIT THEN
            _ATOM-ENTRY @ _ATOM-DEST @ _ATOM-FEED-ENTRIES + SYN-LIST-APPEND
        THEN THEN THEN THEN THEN THEN THEN THEN THEN
        _ATOM-CUR-A @ _ATOM-CUR-U @ MU-SKIP-ELEMENT
            _ATOM-CUR-U ! _ATOM-CUR-A !
    AGAIN ;

VARIABLE _ATOM-DOC-A
VARIABLE _ATOM-DOC-U

\ Decode the Atom 1.0 document at DOCUMENT into a feed record and what it
\ names, all taken from ARENA, a chunk arena within the budget the caller
\ set on it.  On a failure the arena holds part of a model the caller
\ frees.  The codec keeps module state: callers decode on one context.
: ATOM-FEED-DECODE  ( document-a document-u arena -- feed status )
    >R 2DUP R@ SYN-DECODE-ARGS? 0= IF
        2DROP R> DROP 0 SYN-S-INVALID EXIT
    THEN
    R> SYN-ARENA ! _ATOM-DOC-U ! _ATOM-DOC-A !
    ATOM-FEED-SIZE SYN-ALLOT ?DUP IF NIP 0 SWAP EXIT THEN
    DUP >R _ATOM-DOC-A @ _ATOM-DOC-U @ ROT _ATOM-DECODE-INTO
    ?DUP IF R> DROP 0 SWAP EXIT THEN
    R> SYN-S-OK ;

VARIABLE _ATOM-P-I
VARIABLE _ATOM-P-ENTRY
VARIABLE _ATOM-P-VIEW

: ATOM-FEED-PROJECT-ITEM  ( entry view -- status )
    _ATOM-P-VIEW ! _ATOM-P-ENTRY !
    _ATOM-P-ENTRY @ 0= _ATOM-P-VIEW @ 0= OR IF SYN-S-INVALID EXIT THEN
    _ATOM-P-VIEW @ SYN-PROJECTION-INIT
    SYN-FORMAT-ATOM-1 _ATOM-P-VIEW @ _SYN-PROJ-FORMAT + !
    _ATOM-P-ENTRY @ ATOM.ENTRY.ID
        _ATOM-P-VIEW @ _SYN-PROJ-ID-U + ! _ATOM-P-VIEW @ _SYN-PROJ-ID-A + !
    _ATOM-P-ENTRY @ ATOM.ENTRY.TITLE
        _ATOM-P-VIEW @ _SYN-PROJ-TITLE-U + !
        _ATOM-P-VIEW @ _SYN-PROJ-TITLE-A + !
    0 _ATOM-P-I !
    BEGIN _ATOM-P-I @ _ATOM-P-ENTRY @ ATOM.ENTRY.LINK-COUNT @ < WHILE
        _ATOM-P-I @ _ATOM-P-ENTRY @ ATOM.ENTRY.LINK DUP ATOM.LINK.REL
            S" alternate" STR-STR= IF
            ATOM.LINK.HREF _ATOM-P-VIEW @ _SYN-PROJ-URL-U + !
                _ATOM-P-VIEW @ _SYN-PROJ-URL-A + !
            _ATOM-P-ENTRY @ ATOM.ENTRY.LINK-COUNT @ _ATOM-P-I !
        ELSE DROP 1 _ATOM-P-I +! THEN
    REPEAT
    _ATOM-P-ENTRY @ ATOM.ENTRY.SUMMARY
        _ATOM-P-VIEW @ _SYN-PROJ-SUMMARY-U + !
        _ATOM-P-VIEW @ _SYN-PROJ-SUMMARY-A + !
    _ATOM-P-ENTRY @ ATOM.ENTRY.CONTENT
        _ATOM-P-VIEW @ _SYN-PROJ-CONTENT-U + !
        _ATOM-P-VIEW @ _SYN-PROJ-CONTENT-A + !
    _ATOM-P-ENTRY @ ATOM.ENTRY.PUBLISHED
        _ATOM-P-VIEW @ _SYN-PROJ-PUBLISHED-U + !
        _ATOM-P-VIEW @ _SYN-PROJ-PUBLISHED-A + !
    _ATOM-P-ENTRY @ ATOM.ENTRY.UPDATED
        _ATOM-P-VIEW @ _SYN-PROJ-MODIFIED-U + !
        _ATOM-P-VIEW @ _SYN-PROJ-MODIFIED-A + !
    SYN-S-OK ;
