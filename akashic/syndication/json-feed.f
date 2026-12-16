\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ json-feed.f - strict reusable JSON Feed decoder
\ =====================================================================
\ Supported versions are exactly https://jsonfeed.org/version/1 and
\ https://jsonfeed.org/version/1.1.  Version 1's singular author and 1.1's
\ authors array are both admitted; when both are present, authors wins as
\ required by JSON Feed 1.1.  The codec retains the syndication fields
\ represented by model.f, each as long as its text and each list as long
\ as the document makes it, and ignores extension fields.  Attachment
\ size_in_bytes is a non-negative integer within the cell's range;
\ duration_in_seconds retains its exact non-negative JSON number lexeme.
\ No decoded field borrows storage from the input document: the decode
\ takes its memory from the chunk arena the caller gives, within the
\ budget the caller set on it.
\ No VFS, Desk, TUI, Streams, Practice, or Agent facility is referenced.
\ =====================================================================

PROVIDED akashic-json-feed

REQUIRE model.f
REQUIRE ../utils/json.f
REQUIRE ../utils/string.f
REQUIRE ../text/utf8.f

\ ---------------------------------------------------------------------
\ Duplicate-aware object and owned-string primitives.
\ ---------------------------------------------------------------------

VARIABLE _JF-OA
VARIABLE _JF-OU
VARIABLE _JF-KA
VARIABLE _JF-KU
VARIABLE _JF-VA
VARIABLE _JF-VU
VARIABLE _JF-FOUND
VARIABLE _JF-IOR

: _JF-FIELD  ( object-a object-u key-a key-u -- value-a value-u found status )
    _JF-KU ! _JF-KA ! _JF-OU ! _JF-OA !
    _JF-OA @ _JF-OU @ _JF-KA @ _JF-KU @ JSON-FIELD
    _JF-IOR ! _JF-FOUND ! _JF-VU ! _JF-VA !
    _JF-IOR @ IF 0 0 0 SYN-S-INVALID EXIT THEN
    _JF-VA @ _JF-VU @ _JF-FOUND @ SYN-S-OK ;

VARIABLE _JF-SA
VARIABLE _JF-SU
VARIABLE _JF-SD
VARIABLE _JF-SFIELD

: _JF-UNESCAPE-CALL  ( -- len ior )
    _JF-SA @ _JF-SU @ _JF-SD @ _JF-SU @
    JSON-UNESCAPE-CHECKED ;

\ A JSON string value, unescaped into the arena and named in FIELD.  An
\ escape never yields more bytes than it spells, so the value's own length
\ holds it; what it leaves over goes back to the arena.
: _JF-COPY-STRING  ( value-a value-u field -- status )
    _JF-SFIELD ! _JF-SU ! _JF-SA !
    0 0 _JF-SFIELD @ CARENA-SPAN!
    _JF-SA @ _JF-SU @ JSON-STRING? 0= IF SYN-S-TYPE EXIT THEN
    _JF-SA @ _JF-SU @ JSON-GET-STRING _JF-SU ! _JF-SA !
    _JF-SU @ SYN-ALLOT ?DUP IF NIP EXIT THEN _JF-SD !
    ['] _JF-UNESCAPE-CALL CATCH ?DUP IF
        DROP SYN-S-INVALID EXIT
    THEN
    ?DUP IF 2DROP SYN-S-INVALID EXIT THEN
    DUP _JF-SD @ SWAP UTF8-VALID? 0= IF
        DROP SYN-S-INVALID EXIT
    THEN
    _JF-SD @ _JF-SU @ 2 PICK SYN-ARENA @ CARENA-TRIM
    _JF-SD @ SWAP _JF-SFIELD @ CARENA-SPAN! SYN-S-OK ;

VARIABLE _JF-ROA
VARIABLE _JF-ROU
VARIABLE _JF-RKA
VARIABLE _JF-RKU
VARIABLE _JF-RFIELD

: _JF-REQUIRED-STRING
    ( object-a object-u key-a key-u field -- status )
    _JF-RFIELD ! _JF-RKU ! _JF-RKA ! _JF-ROU ! _JF-ROA !
    _JF-ROA @ _JF-ROU @ _JF-RKA @ _JF-RKU @ _JF-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF 2DROP SYN-S-MISSING EXIT THEN
    _JF-RFIELD @ _JF-COPY-STRING ;

: _JF-REQUIRED-NONEMPTY  ( object-a object-u key-a key-u field -- status )
    DUP >R _JF-REQUIRED-STRING ?DUP IF R> DROP EXIT THEN
    R> CARENA-SPAN@ NIP IF SYN-S-OK ELSE SYN-S-INVALID THEN ;

VARIABLE _JF-XOA
VARIABLE _JF-XOU
VARIABLE _JF-XKA
VARIABLE _JF-XKU
VARIABLE _JF-XFIELD

: _JF-OPTIONAL-STRING
    ( object-a object-u key-a key-u field -- status )
    _JF-XFIELD ! _JF-XKU ! _JF-XKA ! _JF-XOU ! _JF-XOA !
    0 0 _JF-XFIELD @ CARENA-SPAN!
    _JF-XOA @ _JF-XOU @ _JF-XKA @ _JF-XKU @ _JF-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF 2DROP SYN-S-OK EXIT THEN
    _JF-XFIELD @ _JF-COPY-STRING ;

VARIABLE _JF-NACC
VARIABLE _JF-NDIGIT

: _JF-PARSE-UINT  ( addr len -- n status )
    DUP 0= IF 2DROP 0 SYN-S-INVALID EXIT THEN
    0 _JF-NACC !
    0 ?DO
        DUP I + C@ DUP 48 < OVER 57 > OR IF
            2DROP 0 SYN-S-INVALID UNLOOP EXIT
        THEN
        48 - _JF-NDIGIT !
        _JF-NACC @ 0x7FFFFFFFFFFFFFFF _JF-NDIGIT @ - 10 / > IF
            DROP 0 SYN-S-CAPACITY UNLOOP EXIT
        THEN
        _JF-NACC @ 10 * _JF-NDIGIT @ + _JF-NACC !
    LOOP
    DROP _JF-NACC @ SYN-S-OK ;

\ ---------------------------------------------------------------------
\ Authors.  Each defined member uses JSON-FIELD, so escaped spellings and
\ repeated definitions cannot evade duplicate detection.
\ ---------------------------------------------------------------------

VARIABLE _JF-AUTH-OA
VARIABLE _JF-AUTH-OU
VARIABLE _JF-AUTH-DEST

\ One author object, into a new author record appended to LIST.
: _JF-DECODE-AUTHOR  ( object-a object-u list -- status )
    >R _JF-AUTH-OU ! _JF-AUTH-OA !
    _JF-AUTH-OA @ _JF-AUTH-OU @ JSON-OBJECT? 0= IF
        R> DROP SYN-S-TYPE EXIT
    THEN
    SYN-AUTHOR-SIZE SYN-ALLOT ?DUP IF NIP R> DROP EXIT THEN
    DUP _JF-AUTH-DEST ! R> SYN-LIST-APPEND
    _JF-AUTH-OA @ _JF-AUTH-OU @ S" name"
        _JF-AUTH-DEST @ _SYN-AUTHOR-NAME +
        _JF-OPTIONAL-STRING ?DUP IF EXIT THEN
    _JF-AUTH-OA @ _JF-AUTH-OU @ S" url"
        _JF-AUTH-DEST @ _SYN-AUTHOR-URL +
        _JF-OPTIONAL-STRING ?DUP IF EXIT THEN
    _JF-AUTH-OA @ _JF-AUTH-OU @ S" avatar"
        _JF-AUTH-DEST @ _SYN-AUTHOR-AVATAR +
        _JF-OPTIONAL-STRING ?DUP IF EXIT THEN
    _JF-AUTH-DEST @ SYN.AUTHOR.NAME NIP
    _JF-AUTH-DEST @ SYN.AUTHOR.URL NIP OR
    _JF-AUTH-DEST @ SYN.AUTHOR.AVATAR NIP OR
    IF SYN-S-OK ELSE SYN-S-INVALID THEN ;

VARIABLE _JF-AA
VARIABLE _JF-AU
VARIABLE _JF-ALIST
VARIABLE _JF-ACUR-A
VARIABLE _JF-ACUR-U

: _JF-DECODE-AUTHORS  ( array-a array-u list -- status )
    _JF-ALIST ! _JF-AU ! _JF-AA !
    _JF-ALIST @ SYN-LIST-SIZE 0 FILL
    _JF-AA @ _JF-AU @ JSON-ARRAY? 0= IF SYN-S-TYPE EXIT THEN
    _JF-AA @ _JF-AU @ JSON-ENTER _JF-ACUR-U ! _JF-ACUR-A !
    BEGIN
        _JF-ACUR-U @ 0> IF _JF-ACUR-A @ C@ 93 <> ELSE 0 THEN
    WHILE
        _JF-ACUR-A @ _JF-ACUR-U @ JSON-VALUE-SPAN
        _JF-ALIST @ _JF-DECODE-AUTHOR ?DUP IF EXIT THEN
        _JF-ACUR-A @ _JF-ACUR-U @ JSON-NEXT DROP
        _JF-ACUR-U ! _JF-ACUR-A !
    REPEAT
    SYN-S-OK ;

VARIABLE _JF-AS-OA
VARIABLE _JF-AS-OU
VARIABLE _JF-AS-LIST

: _JF-DECODE-AUTHOR-SET  ( object-a object-u list -- status )
    _JF-AS-LIST ! _JF-AS-OU ! _JF-AS-OA !
    _JF-AS-LIST @ SYN-LIST-SIZE 0 FILL

    \ Validate and retain the deprecated singular form first.
    _JF-AS-OA @ _JF-AS-OU @ S" author" _JF-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF
        2DROP
    ELSE
        _JF-AS-LIST @ _JF-DECODE-AUTHOR ?DUP IF EXIT THEN
    THEN

    \ The plural form, if present, is authoritative and replaces singular.
    _JF-AS-OA @ _JF-AS-OU @ S" authors" _JF-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF
        2DROP SYN-S-OK
    ELSE
        _JF-AS-LIST @ _JF-DECODE-AUTHORS
    THEN ;

\ ---------------------------------------------------------------------
\ Tags and attachments.
\ ---------------------------------------------------------------------

VARIABLE _JF-TA
VARIABLE _JF-TU
VARIABLE _JF-TENTRY
VARIABLE _JF-TCUR-A
VARIABLE _JF-TCUR-U
VARIABLE _JF-TSLOT

: _JF-DECODE-TAGS  ( array-a array-u entry -- status )
    _JF-TENTRY ! _JF-TU ! _JF-TA !
    _JF-TENTRY @ _SYN-ENTRY-TAGS + SYN-LIST-SIZE 0 FILL
    _JF-TA @ _JF-TU @ JSON-ARRAY? 0= IF SYN-S-TYPE EXIT THEN
    _JF-TA @ _JF-TU @ JSON-ENTER _JF-TCUR-U ! _JF-TCUR-A !
    BEGIN
        _JF-TCUR-U @ 0> IF _JF-TCUR-A @ C@ 93 <> ELSE 0 THEN
    WHILE
        SYN-TAG-SIZE SYN-ALLOT ?DUP IF NIP EXIT THEN
        DUP _JF-TSLOT ! _JF-TENTRY @ _SYN-ENTRY-TAGS + SYN-LIST-APPEND
        _JF-TCUR-A @ _JF-TCUR-U @ JSON-VALUE-SPAN
        _JF-TSLOT @ _SYN-TAG-TEXT +
        _JF-COPY-STRING ?DUP IF EXIT THEN
        _JF-TCUR-A @ _JF-TCUR-U @ JSON-NEXT DROP
        _JF-TCUR-U ! _JF-TCUR-A !
    REPEAT
    SYN-S-OK ;

VARIABLE _JF-AT-OA
VARIABLE _JF-AT-OU
VARIABLE _JF-AT-DEST

\ One attachment object, into a new record appended to LIST.
: _JF-DECODE-ATTACHMENT  ( object-a object-u list -- status )
    >R _JF-AT-OU ! _JF-AT-OA !
    _JF-AT-OA @ _JF-AT-OU @ JSON-OBJECT? 0= IF R> DROP SYN-S-TYPE EXIT THEN
    SYN-ATTACHMENT-SIZE SYN-ALLOT ?DUP IF NIP R> DROP EXIT THEN
    DUP _JF-AT-DEST ! R> SYN-LIST-APPEND
    _JF-AT-OA @ _JF-AT-OU @ S" url"
        _JF-AT-DEST @ _SYN-ATTACHMENT-URL +
        _JF-REQUIRED-NONEMPTY ?DUP IF EXIT THEN
    _JF-AT-OA @ _JF-AT-OU @ S" mime_type"
        _JF-AT-DEST @ _SYN-ATTACHMENT-MIME +
        _JF-REQUIRED-NONEMPTY ?DUP IF EXIT THEN
    _JF-AT-OA @ _JF-AT-OU @ S" title"
        _JF-AT-DEST @ _SYN-ATTACHMENT-TITLE +
        _JF-OPTIONAL-STRING ?DUP IF EXIT THEN

    _JF-AT-OA @ _JF-AT-OU @ S" size_in_bytes" _JF-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF
        2DROP
    ELSE
        2DUP JSON-NUMBER? 0= IF 2DROP SYN-S-TYPE EXIT THEN
        JSON-VALUE-SPAN _JF-PARSE-UINT DUP IF NIP EXIT THEN
        DROP _JF-AT-DEST @ SYN.ATTACHMENT.SIZE-IN-BYTES !
        SYN-ATTACHMENT-HAS-SIZE
            _JF-AT-DEST @ SYN.ATTACHMENT.FLAGS +!
    THEN

    _JF-AT-OA @ _JF-AT-OU @ S" duration_in_seconds" _JF-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF
        2DROP
    ELSE
        2DUP JSON-NUMBER? 0= IF 2DROP SYN-S-TYPE EXIT THEN
        JSON-VALUE-SPAN
        DUP 0= IF 2DROP SYN-S-INVALID EXIT THEN
        OVER C@ 45 = IF 2DROP SYN-S-INVALID EXIT THEN
        _JF-AT-DEST @ _SYN-ATTACHMENT-DURATION + SYN-STR-COPY
            ?DUP IF EXIT THEN
        SYN-ATTACHMENT-HAS-DURATION
            _JF-AT-DEST @ SYN.ATTACHMENT.FLAGS +!
    THEN
    SYN-S-OK ;

VARIABLE _JF-ATA
VARIABLE _JF-ATU
VARIABLE _JF-ATENTRY
VARIABLE _JF-ATCUR-A
VARIABLE _JF-ATCUR-U

: _JF-DECODE-ATTACHMENTS  ( array-a array-u entry -- status )
    _JF-ATENTRY ! _JF-ATU ! _JF-ATA !
    _JF-ATENTRY @ _SYN-ENTRY-ATTACHMENTS + SYN-LIST-SIZE 0 FILL
    _JF-ATA @ _JF-ATU @ JSON-ARRAY? 0= IF SYN-S-TYPE EXIT THEN
    _JF-ATA @ _JF-ATU @ JSON-ENTER _JF-ATCUR-U ! _JF-ATCUR-A !
    BEGIN
        _JF-ATCUR-U @ 0> IF _JF-ATCUR-A @ C@ 93 <> ELSE 0 THEN
    WHILE
        _JF-ATCUR-A @ _JF-ATCUR-U @ JSON-VALUE-SPAN
        _JF-ATENTRY @ _SYN-ENTRY-ATTACHMENTS +
        _JF-DECODE-ATTACHMENT ?DUP IF EXIT THEN
        _JF-ATCUR-A @ _JF-ATCUR-U @ JSON-NEXT DROP
        _JF-ATCUR-U ! _JF-ATCUR-A !
    REPEAT
    SYN-S-OK ;

\ ---------------------------------------------------------------------
\ Entry and feed decoding.
\ ---------------------------------------------------------------------

VARIABLE _JF-EA
VARIABLE _JF-EU
VARIABLE _JF-ENTRY

: _JF-DECODE-ENTRY  ( object-a object-u entry -- status )
    _JF-ENTRY ! _JF-EU ! _JF-EA !
    _JF-EA @ _JF-EU @ JSON-OBJECT? 0= IF SYN-S-TYPE EXIT THEN

    _JF-EA @ _JF-EU @ S" id" _JF-ENTRY @ _SYN-ENTRY-ID +
        _JF-REQUIRED-NONEMPTY ?DUP IF EXIT THEN
    _JF-EA @ _JF-EU @ S" url" _JF-ENTRY @ _SYN-ENTRY-URL +
        _JF-OPTIONAL-STRING ?DUP IF EXIT THEN
    _JF-EA @ _JF-EU @ S" title" _JF-ENTRY @ _SYN-ENTRY-TITLE +
        _JF-OPTIONAL-STRING ?DUP IF EXIT THEN
    _JF-EA @ _JF-EU @ S" summary" _JF-ENTRY @ _SYN-ENTRY-SUMMARY +
        _JF-OPTIONAL-STRING ?DUP IF EXIT THEN
    _JF-EA @ _JF-EU @ S" date_published" _JF-ENTRY @ _SYN-ENTRY-PUBLISHED +
        _JF-OPTIONAL-STRING ?DUP IF EXIT THEN
    _JF-EA @ _JF-EU @ S" date_modified" _JF-ENTRY @ _SYN-ENTRY-MODIFIED +
        _JF-OPTIONAL-STRING ?DUP IF EXIT THEN

    0 _JF-ENTRY @ SYN.ENTRY.CONTENT-REP !
    _JF-EA @ _JF-EU @ S" content_text" _JF-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF
        2DROP
    ELSE
        _JF-ENTRY @ _SYN-ENTRY-CONTENT-TEXT +
        _JF-COPY-STRING ?DUP IF EXIT THEN
        SYN-CONTENT-TEXT _JF-ENTRY @ SYN.ENTRY.CONTENT-REP +!
    THEN
    _JF-EA @ _JF-EU @ S" content_html" _JF-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF
        2DROP
    ELSE
        _JF-ENTRY @ _SYN-ENTRY-CONTENT-HTML +
        _JF-COPY-STRING ?DUP IF EXIT THEN
        SYN-CONTENT-HTML _JF-ENTRY @ SYN.ENTRY.CONTENT-REP +!
    THEN
    _JF-ENTRY @ SYN.ENTRY.CONTENT-REP @ SYN-CONTENT-NONE = IF
        SYN-S-MISSING EXIT
    THEN

    _JF-EA @ _JF-EU @ _JF-ENTRY @ _SYN-ENTRY-AUTHORS +
        _JF-DECODE-AUTHOR-SET ?DUP IF EXIT THEN

    _JF-EA @ _JF-EU @ S" tags" _JF-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF
        2DROP
    ELSE
        _JF-ENTRY @ _JF-DECODE-TAGS ?DUP IF EXIT THEN
    THEN

    _JF-EA @ _JF-EU @ S" attachments" _JF-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF
        2DROP SYN-S-OK
    ELSE
        _JF-ENTRY @ _JF-DECODE-ATTACHMENTS
    THEN ;

VARIABLE _JF-UQ-ID-A
VARIABLE _JF-UQ-ID-U

\ Whether ENTRY's id differs from the id of every entry LIST holds.
: _JF-ENTRY-ID-UNIQUE?  ( entry list -- flag )
    SWAP SYN.ENTRY.ID _JF-UQ-ID-U ! _JF-UQ-ID-A !
    @
    BEGIN ?DUP WHILE
        DUP SYN.ENTRY.ID _JF-UQ-ID-A @ _JF-UQ-ID-U @ STR-STR= IF
            DROP 0 EXIT
        THEN
        @
    REPEAT
    -1 ;

CREATE _JF-VERSION CARENA-SPAN-SIZE ALLOT

: _JF-DECODE-VERSION  ( object-a object-u feed -- status )
    >R S" version" _JF-FIELD
    DUP IF >R 2DROP DROP R> R> DROP EXIT THEN DROP
    0= IF 2DROP R> DROP SYN-S-MISSING EXIT THEN
    _JF-VERSION _JF-COPY-STRING
    ?DUP IF R> DROP EXIT THEN
    _JF-VERSION CARENA-SPAN@
    S" https://jsonfeed.org/version/1" STR-STR= IF
        SYN-VERSION-JSON-FEED-1 R> SYN.FEED.VERSION ! SYN-S-OK EXIT
    THEN
    _JF-VERSION CARENA-SPAN@
    S" https://jsonfeed.org/version/1.1" STR-STR= IF
        SYN-VERSION-JSON-FEED-1_1 R> SYN.FEED.VERSION ! SYN-S-OK EXIT
    THEN
    R> DROP SYN-S-UNSUPPORTED ;

VARIABLE _JF-DA
VARIABLE _JF-DU
VARIABLE _JF-DEST
VARIABLE _JF-ITEMS-A
VARIABLE _JF-ITEMS-U
VARIABLE _JF-CUR-A
VARIABLE _JF-CUR-U
VARIABLE _JF-NEW

: _JF-DECODE-INTO  ( json-a json-u feed -- status )
    _JF-DEST ! _JF-DU ! _JF-DA !
    _JF-DA @ _JF-DU @ DUP JSON-VALID-LIMIT?
    0= IF SYN-S-INVALID EXIT THEN
    _JF-DA @ _JF-DU @ JSON-OBJECT? 0= IF SYN-S-TYPE EXIT THEN

    _JF-DA @ _JF-DU @ _JF-DEST @ _JF-DECODE-VERSION ?DUP IF EXIT THEN
    _JF-DA @ _JF-DU @ S" title" _JF-DEST @ _SYN-FEED-TITLE +
        _JF-REQUIRED-STRING ?DUP IF EXIT THEN
    _JF-DA @ _JF-DU @ S" home_page_url" _JF-DEST @ _SYN-FEED-HOME +
        _JF-OPTIONAL-STRING ?DUP IF EXIT THEN
    _JF-DA @ _JF-DU @ S" feed_url" _JF-DEST @ _SYN-FEED-URL +
        _JF-OPTIONAL-STRING ?DUP IF EXIT THEN
    _JF-DA @ _JF-DU @ S" next_url" _JF-DEST @ _SYN-FEED-NEXT +
        _JF-OPTIONAL-STRING ?DUP IF EXIT THEN
    _JF-DA @ _JF-DU @ S" description" _JF-DEST @ _SYN-FEED-DESCRIPTION +
        _JF-OPTIONAL-STRING ?DUP IF EXIT THEN
    _JF-DA @ _JF-DU @ _JF-DEST @ _SYN-FEED-AUTHORS +
        _JF-DECODE-AUTHOR-SET ?DUP IF EXIT THEN

    _JF-DEST @ SYN.FEED.FEED-URL NIP 0<>
    _JF-DEST @ SYN.FEED.NEXT-URL NIP 0<> AND IF
        _JF-DEST @ SYN.FEED.FEED-URL
        _JF-DEST @ SYN.FEED.NEXT-URL STR-STR= IF
            SYN-S-INVALID EXIT
        THEN
    THEN

    _JF-DA @ _JF-DU @ S" items" _JF-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF 2DROP SYN-S-MISSING EXIT THEN
    2DUP JSON-ARRAY? 0= IF 2DROP SYN-S-TYPE EXIT THEN
    JSON-ENTER _JF-ITEMS-U ! _JF-ITEMS-A !
    _JF-ITEMS-A @ _JF-ITEMS-U @ JSON-SKIP-WS
        _JF-CUR-U ! _JF-CUR-A !
    BEGIN
        _JF-CUR-U @ 0> IF _JF-CUR-A @ C@ 93 <> ELSE 0 THEN
    WHILE
        SYN-ENTRY-SIZE SYN-ALLOT ?DUP IF NIP EXIT THEN _JF-NEW !
        _JF-CUR-A @ _JF-CUR-U @ JSON-VALUE-SPAN
        _JF-NEW @ _JF-DECODE-ENTRY ?DUP IF EXIT THEN
        _JF-NEW @ _JF-DEST @ _SYN-FEED-ENTRIES + _JF-ENTRY-ID-UNIQUE? 0= IF
            SYN-S-INVALID EXIT
        THEN
        _JF-NEW @ _JF-DEST @ _SYN-FEED-ENTRIES + SYN-LIST-APPEND
        _JF-CUR-A @ _JF-CUR-U @ JSON-NEXT DROP
        _JF-CUR-U ! _JF-CUR-A !
    REPEAT
    _JF-DEST @ _SYN-FEED-ENTRIES + SYN-LIST-TABLE ?DUP IF NIP EXIT THEN
    _JF-DEST @ _SYN-FEED-TABLE + ! SYN-S-OK ;

VARIABLE _JF-ARG-A
VARIABLE _JF-ARG-U

: _JSON-FEED-DECODE  ( json-a json-u arena -- feed status )
    SYN-ARENA ! _JF-ARG-U ! _JF-ARG-A !
    SYN-FEED-SIZE SYN-ALLOT ?DUP IF NIP 0 SWAP EXIT THEN
    DUP >R _JF-ARG-A @ _JF-ARG-U @ ROT _JF-DECODE-INTO
    ?DUP IF R> DROP 0 SWAP EXIT THEN
    R> SYN-S-OK ;

\ Decode the JSON Feed document at JSON-A JSON-U into a feed record and
\ what it names, all taken from ARENA, a chunk arena within the budget
\ the caller set on it.  On a failure the arena holds part of a model the
\ caller frees.  JSON navigation uses module scratch, so ordinary use must
\ decode on its owner context; GUARDED builds serialize callers as well.
[DEFINED] GUARDED [IF] GUARDED [IF]
REQUIRE ../concurrency/guard.f
GUARD _json-feed-guard
' _JSON-FEED-DECODE CONSTANT _json-feed-decode-xt
: JSON-FEED-DECODE  ( json-a json-u arena -- feed status )
    >R 2DUP R@ SYN-DECODE-ARGS? 0= IF
        2DROP R> DROP 0 SYN-S-INVALID EXIT
    THEN
    R> _json-feed-decode-xt _json-feed-guard WITH-GUARD ;
[THEN] [THEN]
[DEFINED] JSON-FEED-DECODE 0= [IF]
: JSON-FEED-DECODE  ( json-a json-u arena -- feed status )
    >R 2DUP R@ SYN-DECODE-ARGS? 0= IF
        2DROP R> DROP 0 SYN-S-INVALID EXIT
    THEN
    R> _JSON-FEED-DECODE ;
[THEN]

VARIABLE _JFP-ITEM
VARIABLE _JFP-VIEW

: JSON-FEED-PROJECT-ITEM  ( item view -- status )
    _JFP-VIEW ! _JFP-ITEM !
    _JFP-ITEM @ 0= _JFP-VIEW @ 0= OR IF SYN-S-INVALID EXIT THEN
    _JFP-VIEW @ SYN-PROJECTION-INIT
    SYN-FORMAT-JSON-FEED _JFP-VIEW @ _SYN-PROJ-FORMAT + !
    _JFP-ITEM @ SYN.ENTRY.ID
        _JFP-VIEW @ _SYN-PROJ-ID-U + ! _JFP-VIEW @ _SYN-PROJ-ID-A + !
    _JFP-ITEM @ SYN.ENTRY.TITLE
        _JFP-VIEW @ _SYN-PROJ-TITLE-U + ! _JFP-VIEW @ _SYN-PROJ-TITLE-A + !
    _JFP-ITEM @ SYN.ENTRY.URL
        _JFP-VIEW @ _SYN-PROJ-URL-U + ! _JFP-VIEW @ _SYN-PROJ-URL-A + !
    _JFP-ITEM @ SYN.ENTRY.SUMMARY
        _JFP-VIEW @ _SYN-PROJ-SUMMARY-U + ! _JFP-VIEW @ _SYN-PROJ-SUMMARY-A + !
    _JFP-ITEM @ SYN.ENTRY.CONTENT-TEXT DUP IF
        _JFP-VIEW @ _SYN-PROJ-CONTENT-U + !
        _JFP-VIEW @ _SYN-PROJ-CONTENT-A + !
    ELSE 2DROP
        _JFP-ITEM @ SYN.ENTRY.CONTENT-HTML
        _JFP-VIEW @ _SYN-PROJ-CONTENT-U + !
        _JFP-VIEW @ _SYN-PROJ-CONTENT-A + !
    THEN
    _JFP-ITEM @ SYN.ENTRY.PUBLISHED
        _JFP-VIEW @ _SYN-PROJ-PUBLISHED-U + !
        _JFP-VIEW @ _SYN-PROJ-PUBLISHED-A + !
    _JFP-ITEM @ SYN.ENTRY.MODIFIED
        _JFP-VIEW @ _SYN-PROJ-MODIFIED-U + !
        _JFP-VIEW @ _SYN-PROJ-MODIFIED-A + !
    SYN-S-OK ;
