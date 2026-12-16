\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\ feed-model.f - app.bsky feed page model, sized to its content
\ =====================================================================
\ Decodes and validates the subset of app.bsky.feed.defs#feedViewPost
\ retained by the text-first Streams UI.  This is not a complete Lexicon,
\ label, or moderation validator.  Every retained string is copied and
\ unescaped into the feed's own memory; no pointer into the HTTP response
\ survives decoding.
\
\ A feed record owns one decoded page: its items, its cursor, and two
\ chunk arenas (utils/chunk-arena.f).  BFM-DECODE-FEED reads a response
\ into the stage arena, within a half of the heap's free bytes, and makes
\ it the page only when the whole response decoded, so a failed decode
\ leaves the page before it in place.  A page holds as many items as the
\ response carries and each string is as long as its text; past the
\ budget the decode answers BFM-S-CAPACITY.  The Lexicon's own bounds on
\ the strings retained stay as checks.  BFM-FEED-INIT readies memory that
\ holds no page, and BFM-FEED-FREE gives a page's memory back.
\ =====================================================================

PROVIDED akashic-atproto-feed-model

REQUIRE ../utils/json.f
REQUIRE ../utils/string.f
REQUIRE ../utils/memory-span.f
REQUIRE ../utils/chunk-arena.f
REQUIRE ../text/utf8.f
REQUIRE tid.f

0 CONSTANT BFM-S-OK
1 CONSTANT BFM-S-INVALID
2 CONSTANT BFM-S-CAPACITY
3 CONSTANT BFM-S-MISSING
4 CONSTANT BFM-S-TYPE

\ The bounds the formats set on the strings retained, kept as checks.
3072 CONSTANT BFM-URI-CAP      \ an at:// post URI, from its DID, NSID, rkey
128  CONSTANT BFM-CID-CAP      \ a CID string
2048 CONSTANT BFM-DID-CAP      \ a DID, at most 2 KiB
256  CONSTANT BFM-HANDLE-CAP   \ a handle, a domain name
640  CONSTANT BFM-DISPLAY-CAP  \ an actor's displayName, maxLength 640
3000 CONSTANT BFM-TEXT-CAP     \ an app.bsky.feed.post's text, maxLength 3000

\ A string whose format sets no bound; only the decode's budget bounds it.
0x7FFFFFFFFFFFFFFF CONSTANT _BFM-UNBOUNDED

\ An item: its flags and counts, then the strings it retains, each a span
\ field (utils/chunk-arena.f) naming bytes in the page's arena.
  0 CONSTANT _BFI-FLAGS
  8 CONSTANT _BFI-LIKES
 16 CONSTANT _BFI-REPOSTS
 24 CONSTANT _BFI-REPLIES
 32 CONSTANT _BFI-URI
 48 CONSTANT _BFI-CID
 64 CONSTANT _BFI-DID
 80 CONSTANT _BFI-HANDLE
 96 CONSTANT _BFI-DISPLAY
112 CONSTANT _BFI-TEXT
128 CONSTANT _BFI-CREATED
144 CONSTANT _BFI-INDEXED
160 CONSTANT _BFI-ROOT-URI
176 CONSTANT _BFI-PARENT-URI
192 CONSTANT BFM-ITEM-SIZE

1 CONSTANT BFM-F-REPLY
2 CONSTANT BFM-F-REPOST
4 CONSTANT BFM-F-PIN

\ A feed record: the page's item array and count, its cursor, the arena
\ that holds them and the stage arena a decode fills.
 0 CONSTANT _BFF-ITEMS
 8 CONSTANT _BFF-COUNT
16 CONSTANT _BFF-CURSOR
32 CONSTANT _BFF-ARENA
_BFF-ARENA CARENA-SIZE + CONSTANT _BFF-STAGE
_BFF-STAGE CARENA-SIZE + CONSTANT BFM-FEED-SIZE

: BFM.FEED.COUNT  ( feed -- a ) _BFF-COUNT + ;
: BFM.FEED.CURSOR  ( feed -- a ) _BFF-CURSOR + @ ;
: BFM.FEED.CURSOR-U  ( feed -- a ) _BFF-CURSOR + 8 + ;

: BFM.FEED.ITEM  ( index feed -- item | 0 )
    >R
    DUP 0< OVER R@ BFM.FEED.COUNT @ >= OR IF DROP R> DROP 0 EXIT THEN
    BFM-ITEM-SIZE * R> _BFF-ITEMS + @ + ;

: BFM.ITEM.FLAGS  ( item -- a ) _BFI-FLAGS + ;
: BFM.ITEM.LIKES  ( item -- a ) _BFI-LIKES + ;
: BFM.ITEM.REPOSTS  ( item -- a ) _BFI-REPOSTS + ;
: BFM.ITEM.REPLIES  ( item -- a ) _BFI-REPLIES + ;
: BFM.ITEM.URI  ( item -- a u ) _BFI-URI + CARENA-SPAN@ ;
: BFM.ITEM.CID  ( item -- a u ) _BFI-CID + CARENA-SPAN@ ;
: BFM.ITEM.DID  ( item -- a u ) _BFI-DID + CARENA-SPAN@ ;
: BFM.ITEM.HANDLE  ( item -- a u ) _BFI-HANDLE + CARENA-SPAN@ ;
: BFM.ITEM.DISPLAY  ( item -- a u ) _BFI-DISPLAY + CARENA-SPAN@ ;
: BFM.ITEM.TEXT  ( item -- a u ) _BFI-TEXT + CARENA-SPAN@ ;
: BFM.ITEM.CREATED  ( item -- a u ) _BFI-CREATED + CARENA-SPAN@ ;
: BFM.ITEM.INDEXED  ( item -- a u ) _BFI-INDEXED + CARENA-SPAN@ ;
: BFM.ITEM.ROOT-URI  ( item -- a u ) _BFI-ROOT-URI + CARENA-SPAN@ ;
: BFM.ITEM.PARENT-URI  ( item -- a u ) _BFI-PARENT-URI + CARENA-SPAN@ ;

\ Ready FEED, memory that holds no page, as an empty page.
: BFM-FEED-INIT  ( feed -- )
    DUP BFM-FEED-SIZE 0 FILL
    DUP _BFF-ARENA + 0 CARENA-CHUNK ROT CARENA-INIT
    _BFF-STAGE + 0 CARENA-CHUNK ROT CARENA-INIT ;

\ Give FEED's page back to the heap and leave it an empty page.
: BFM-FEED-FREE  ( feed -- )
    DUP _BFF-ARENA + CARENA-FREE
    DUP _BFF-STAGE + CARENA-FREE
    BFM-FEED-INIT ;

VARIABLE _BFM-OA
VARIABLE _BFM-OU
VARIABLE _BFM-KA
VARIABLE _BFM-KU
VARIABLE _BFM-VA
VARIABLE _BFM-VU
VARIABLE _BFM-FOUND
VARIABLE _BFM-IOR

: _BFM-FIELD  ( object-a object-u key-a key-u -- value-a value-u found status )
    _BFM-KU ! _BFM-KA ! _BFM-OU ! _BFM-OA !
    _BFM-OA @ _BFM-OU @ _BFM-KA @ _BFM-KU @ JSON-FIELD
    _BFM-IOR ! _BFM-FOUND ! _BFM-VU ! _BFM-VA !
    _BFM-IOR @ IF 0 0 0 BFM-S-INVALID EXIT THEN
    _BFM-VA @ _BFM-VU @ _BFM-FOUND @ BFM-S-OK ;

\ The arena of the decode under way.
VARIABLE _BFM-STAGE-ARENA

: _BFM-ALLOT  ( u -- a status )
    _BFM-STAGE-ARENA @ CARENA-ALLOT IF DROP 0 BFM-S-CAPACITY ELSE BFM-S-OK THEN ;

VARIABLE _BFM-SA
VARIABLE _BFM-SU
VARIABLE _BFM-SD
VARIABLE _BFM-SMAX
VARIABLE _BFM-SFIELD

: _BFM-UNESCAPE-CALL  ( -- len ior )
    _BFM-SA @ _BFM-SU @ _BFM-SD @ _BFM-SU @
    JSON-UNESCAPE-CHECKED ;

\ A JSON string value, unescaped into the stage arena and named in FIELD.
\ An escape never yields more bytes than it spells, so the value's own
\ length holds it, and what is left over goes back to the arena.  Longer
\ than MAX, its format's bound, it is refused as capacity.
: _BFM-COPY-STRING  ( value-a value-u max field -- status )
    _BFM-SFIELD ! _BFM-SMAX ! _BFM-SU ! _BFM-SA !
    0 0 _BFM-SFIELD @ CARENA-SPAN!
    _BFM-SA @ _BFM-SU @ JSON-STRING? 0= IF BFM-S-TYPE EXIT THEN
    _BFM-SA @ _BFM-SU @ JSON-GET-STRING _BFM-SU ! _BFM-SA !
    _BFM-SU @ _BFM-ALLOT ?DUP IF NIP EXIT THEN _BFM-SD !
    ['] _BFM-UNESCAPE-CALL CATCH ?DUP IF DROP BFM-S-INVALID EXIT THEN
    ?DUP IF 2DROP BFM-S-INVALID EXIT THEN
    DUP _BFM-SMAX @ > IF DROP BFM-S-CAPACITY EXIT THEN
    DUP _BFM-SD @ SWAP UTF8-VALID? 0= IF DROP BFM-S-INVALID EXIT THEN
    _BFM-SD @ _BFM-SU @ 2 PICK _BFM-STAGE-ARENA @ CARENA-TRIM
    _BFM-SD @ SWAP _BFM-SFIELD @ CARENA-SPAN! BFM-S-OK ;

VARIABLE _BFM-ROA
VARIABLE _BFM-ROU
VARIABLE _BFM-RKA
VARIABLE _BFM-RKU
VARIABLE _BFM-RMAX
VARIABLE _BFM-RFIELD

: _BFM-REQUIRED-STRING  ( object-a object-u key-a key-u max field -- status )
    _BFM-RFIELD ! _BFM-RMAX !
    _BFM-RKU ! _BFM-RKA ! _BFM-ROU ! _BFM-ROA !
    _BFM-ROA @ _BFM-ROU @ _BFM-RKA @ _BFM-RKU @ _BFM-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF 2DROP BFM-S-MISSING EXIT THEN
    _BFM-RMAX @ _BFM-RFIELD @ _BFM-COPY-STRING ;

VARIABLE _BFM-OOA
VARIABLE _BFM-OOU
VARIABLE _BFM-OKA
VARIABLE _BFM-OKU
VARIABLE _BFM-OMAX
VARIABLE _BFM-OFIELD

: _BFM-OPTIONAL-STRING  ( object-a object-u key-a key-u max field -- status )
    _BFM-OFIELD ! _BFM-OMAX !
    _BFM-OKU ! _BFM-OKA ! _BFM-OOU ! _BFM-OOA !
    0 0 _BFM-OFIELD @ CARENA-SPAN!
    _BFM-OOA @ _BFM-OOU @ _BFM-OKA @ _BFM-OKU @ _BFM-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF 2DROP BFM-S-OK EXIT THEN
    _BFM-OMAX @ _BFM-OFIELD @ _BFM-COPY-STRING ;

VARIABLE _BFM-NOA
VARIABLE _BFM-NOU
VARIABLE _BFM-NKA
VARIABLE _BFM-NKU
VARIABLE _BFM-ND
VARIABLE _BFM-NACC
VARIABLE _BFM-NDIGIT

: _BFM-PARSE-UINT  ( addr len -- n status )
    DUP 0= IF 2DROP 0 BFM-S-INVALID EXIT THEN
    0 _BFM-NACC !
    0 ?DO
        DUP I + C@ DUP 48 < OVER 57 > OR IF
            2DROP 0 BFM-S-INVALID UNLOOP EXIT
        THEN
        48 - _BFM-NDIGIT !
        _BFM-NACC @ 0x7FFFFFFFFFFFFFFF _BFM-NDIGIT @ - 10 / > IF
            DROP 0 BFM-S-CAPACITY UNLOOP EXIT
        THEN
        _BFM-NACC @ 10 * _BFM-NDIGIT @ + _BFM-NACC !
    LOOP
    DROP _BFM-NACC @ BFM-S-OK ;

: _BFM-OPTIONAL-NUMBER  ( object-a object-u key-a key-u destination -- status )
    _BFM-ND ! _BFM-NKU ! _BFM-NKA ! _BFM-NOU ! _BFM-NOA !
    0 _BFM-ND @ !
    _BFM-NOA @ _BFM-NOU @ _BFM-NKA @ _BFM-NKU @ _BFM-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF 2DROP BFM-S-OK EXIT THEN
    2DUP JSON-NUMBER? 0= IF 2DROP BFM-S-TYPE EXIT THEN
    JSON-VALUE-SPAN _BFM-PARSE-UINT DUP IF NIP EXIT THEN
    DROP _BFM-ND @ ! BFM-S-OK ;

VARIABLE _BFM-IA
VARIABLE _BFM-IU
VARIABLE _BFM-ITEM
VARIABLE _BFM-POST-A
VARIABLE _BFM-POST-U
VARIABLE _BFM-AUTH-A
VARIABLE _BFM-AUTH-U
VARIABLE _BFM-REC-A
VARIABLE _BFM-REC-U

: _BFM-OBJECT-FIELD  ( object-a object-u key-a key-u -- value-a value-u status )
    _BFM-FIELD DUP IF >R 2DROP DROP 0 0 R> EXIT THEN DROP
    0= IF 2DROP 0 0 BFM-S-MISSING EXIT THEN
    2DUP JSON-OBJECT? 0= IF 2DROP 0 0 BFM-S-TYPE EXIT THEN
    BFM-S-OK ;

VARIABLE _BFM-L-OA
VARIABLE _BFM-L-OU
VARIABLE _BFM-L-KA
VARIABLE _BFM-L-KU
VARIABLE _BFM-L-EA
VARIABLE _BFM-L-EU

\ The literals compared ($type and reason types) are shorter than this;
\ a longer value cannot equal one.
128 CONSTANT _BFM-LITERAL-CAP
CREATE _BFM-LITERAL CARENA-SPAN-SIZE ALLOT

: _BFM-COPY-LITERAL  ( value-a value-u -- status )
    _BFM-LITERAL-CAP _BFM-LITERAL _BFM-COPY-STRING ;

: _BFM-REQUIRED-LITERAL
    ( object-a object-u key-a key-u expected-a expected-u -- status )
    _BFM-L-EU ! _BFM-L-EA ! _BFM-L-KU ! _BFM-L-KA !
    _BFM-L-OU ! _BFM-L-OA !
    _BFM-L-OA @ _BFM-L-OU @ _BFM-L-KA @ _BFM-L-KU @ _BFM-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF 2DROP BFM-S-MISSING EXIT THEN
    _BFM-COPY-LITERAL ?DUP IF EXIT THEN
    _BFM-LITERAL CARENA-SPAN@ _BFM-L-EA @ _BFM-L-EU @ STR-STR=
    IF BFM-S-OK ELSE BFM-S-INVALID THEN ;

VARIABLE _BFM-ID-A
VARIABLE _BFM-ID-U

: _BFM-NO-CONTROL?  ( addr len -- flag )
    _BFM-ID-U ! _BFM-ID-A !
    _BFM-ID-U @ 0= IF 0 EXIT THEN
    _BFM-ID-U @ 0 ?DO
        _BFM-ID-A @ I + C@ DUP 32 <= SWAP 127 = OR IF
            0 UNLOOP EXIT
        THEN
    LOOP
    -1 ;

VARIABLE _BFM-PU-A
VARIABLE _BFM-PU-U
VARIABLE _BFM-PU-SLASH

VARIABLE _BFM-DID-A
VARIABLE _BFM-DID-U
VARIABLE _BFM-DID-METHOD-END

: _BFM-DID-ID-CHAR?  ( char -- flag )
    DUP [CHAR] A >= OVER [CHAR] Z <= AND >R
    DUP [CHAR] a >= OVER [CHAR] z <= AND R> OR >R
    DUP [CHAR] 0 >= OVER [CHAR] 9 <= AND R> OR >R
    DUP [CHAR] . = OVER [CHAR] _ = OR
    OVER [CHAR] : = OR OVER [CHAR] % = OR
    SWAP [CHAR] - = OR R> OR ;

: _BFM-DID-END-CHAR?  ( char -- flag )
    DUP [CHAR] A >= OVER [CHAR] Z <= AND >R
    DUP [CHAR] a >= OVER [CHAR] z <= AND R> OR >R
    DUP [CHAR] 0 >= OVER [CHAR] 9 <= AND R> OR >R
    DUP [CHAR] . = OVER [CHAR] _ = OR
    SWAP [CHAR] - = OR R> OR ;

\ Generic Lexicon DID syntax.  Method support/resolution is a separate
\ application concern; feed identity only needs a normalized syntactic DID.
: _BFM-DID?  ( addr len -- flag )
    _BFM-DID-U ! _BFM-DID-A !
    _BFM-DID-U @ 7 < _BFM-DID-U @ BFM-DID-CAP > OR IF 0 EXIT THEN
    _BFM-DID-A @ _BFM-DID-U @ S" did:" STR-STARTS? 0= IF 0 EXIT THEN
    -1 _BFM-DID-METHOD-END !
    _BFM-DID-U @ 4 ?DO
        _BFM-DID-A @ I + C@ [CHAR] : = IF
            I _BFM-DID-METHOD-END ! LEAVE
        THEN
    LOOP
    _BFM-DID-METHOD-END @ 4 <= IF 0 EXIT THEN
    _BFM-DID-METHOD-END @ 1+ _BFM-DID-U @ >= IF 0 EXIT THEN
    _BFM-DID-METHOD-END @ 4 ?DO
        _BFM-DID-A @ I + C@ DUP [CHAR] a < SWAP [CHAR] z > OR IF
            0 UNLOOP EXIT
        THEN
    LOOP
    _BFM-DID-U @ _BFM-DID-METHOD-END @ 1+ ?DO
        _BFM-DID-A @ I + C@ _BFM-DID-ID-CHAR? 0= IF
            0 UNLOOP EXIT
        THEN
    LOOP
    _BFM-DID-A @ _BFM-DID-U @ 1- + C@ _BFM-DID-END-CHAR? ;

: _BFM-POST-URI?  ( addr len -- flag )
    _BFM-PU-U ! _BFM-PU-A !
    _BFM-PU-A @ _BFM-PU-U @ _BFM-NO-CONTROL? 0= IF 0 EXIT THEN
    _BFM-PU-A @ _BFM-PU-U @ S" at://did:" STR-STARTS? 0= IF 0 EXIT THEN
    \ at:// + a non-empty did: authority + collection delimiter + rkey.
    _BFM-PU-U @ 31 < IF 0 EXIT THEN
    -1 _BFM-PU-SLASH !
    _BFM-PU-U @ 5 ?DO
        _BFM-PU-A @ I + C@ 47 = IF I _BFM-PU-SLASH ! LEAVE THEN
    LOOP
    _BFM-PU-SLASH @ 10 < IF 0 EXIT THEN
    _BFM-PU-A @ 5 + _BFM-PU-SLASH @ 5 - _BFM-DID? 0= IF 0 EXIT THEN
    _BFM-PU-A @ _BFM-PU-SLASH @ +
    _BFM-PU-U @ _BFM-PU-SLASH @ -
    S" /app.bsky.feed.post/" STR-STARTS? 0= IF 0 EXIT THEN
    _BFM-PU-SLASH @ 20 + _BFM-PU-U @ >= IF 0 EXIT THEN
    _BFM-PU-A @ _BFM-PU-SLASH @ 20 + +
    _BFM-PU-U @ _BFM-PU-SLASH @ 20 + - TID-VALID? ;

VARIABLE _BFM-AU-UA
VARIABLE _BFM-AU-UU
VARIABLE _BFM-AU-DA
VARIABLE _BFM-AU-DU

: _BFM-POST-URI-AUTHOR?  ( uri-a uri-u did-a did-u -- flag )
    _BFM-AU-DU ! _BFM-AU-DA ! _BFM-AU-UU ! _BFM-AU-UA !
    _BFM-AU-UA @ _BFM-AU-UU @ _BFM-POST-URI? 0= IF 0 EXIT THEN
    _BFM-AU-DA @ _BFM-AU-DU @ _BFM-NO-CONTROL? 0= IF 0 EXIT THEN
    _BFM-AU-DA @ _BFM-AU-DU @ S" did:" STR-STARTS? 0= IF 0 EXIT THEN
    _BFM-AU-UU @ 5 _BFM-AU-DU @ + 20 + <= IF 0 EXIT THEN
    _BFM-AU-UA @ 5 + _BFM-AU-DU @
    _BFM-AU-DA @ _BFM-AU-DU @ STR-STR= 0= IF 0 EXIT THEN
    _BFM-AU-UA @ 5 + _BFM-AU-DU @ +
    _BFM-AU-UU @ 5 - _BFM-AU-DU @ -
    S" /app.bsky.feed.post/" STR-STARTS? ;

VARIABLE _BFM-RF-OA
VARIABLE _BFM-RF-OU
VARIABLE _BFM-RF-KA
VARIABLE _BFM-RF-KU
VARIABLE _BFM-RF-FIELD
VARIABLE _BFM-RF-A
VARIABLE _BFM-RF-U

\ The post URI in the object at KEY, a strong reference, into FIELD.
: _BFM-REQUIRED-REF-URI  ( object-a object-u key-a key-u field -- status )
    _BFM-RF-FIELD !
    _BFM-RF-KU ! _BFM-RF-KA ! _BFM-RF-OU ! _BFM-RF-OA !
    _BFM-RF-OA @ _BFM-RF-OU @ _BFM-RF-KA @ _BFM-RF-KU @
    _BFM-OBJECT-FIELD DUP IF >R 2DROP R> EXIT THEN
    DROP _BFM-RF-U ! _BFM-RF-A !
    _BFM-RF-A @ _BFM-RF-U @ S" uri" BFM-URI-CAP _BFM-RF-FIELD @
    _BFM-REQUIRED-STRING ?DUP IF EXIT THEN
    _BFM-RF-FIELD @ CARENA-SPAN@ _BFM-POST-URI?
    IF BFM-S-OK ELSE BFM-S-INVALID THEN ;

VARIABLE _BFM-REPLY-A
VARIABLE _BFM-REPLY-U
VARIABLE _BFM-REASON-A
VARIABLE _BFM-REASON-U

: _BFM-DECODE-REPLY  ( item-json-a item-json-u item -- status )
    _BFM-ITEM ! _BFM-IU ! _BFM-IA !
    _BFM-IA @ _BFM-IU @ S" reply" _BFM-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF 2DROP BFM-S-OK EXIT THEN
    2DUP JSON-OBJECT? 0= IF 2DROP BFM-S-TYPE EXIT THEN
    _BFM-REPLY-U ! _BFM-REPLY-A !
    _BFM-REPLY-A @ _BFM-REPLY-U @ S" root"
        _BFM-ITEM @ _BFI-ROOT-URI + _BFM-REQUIRED-REF-URI ?DUP IF EXIT THEN
    _BFM-REPLY-A @ _BFM-REPLY-U @ S" parent"
        _BFM-ITEM @ _BFI-PARENT-URI + _BFM-REQUIRED-REF-URI ?DUP IF EXIT THEN
    BFM-F-REPLY _BFM-ITEM @ BFM.ITEM.FLAGS +!
    BFM-S-OK ;

: _BFM-DECODE-REASON  ( item-json-a item-json-u item -- status )
    _BFM-ITEM ! _BFM-IU ! _BFM-IA !
    _BFM-IA @ _BFM-IU @ S" reason" _BFM-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF 2DROP BFM-S-OK EXIT THEN
    2DUP JSON-OBJECT? 0= IF 2DROP BFM-S-TYPE EXIT THEN
    _BFM-REASON-U ! _BFM-REASON-A !
    _BFM-REASON-A @ _BFM-REASON-U @ S" $type" _BFM-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF 2DROP BFM-S-MISSING EXIT THEN
    _BFM-COPY-LITERAL ?DUP IF EXIT THEN
    _BFM-LITERAL CARENA-SPAN@
    S" app.bsky.feed.defs#reasonRepost" STR-STR= IF
        BFM-F-REPOST _BFM-ITEM @ BFM.ITEM.FLAGS +! BFM-S-OK EXIT
    THEN
    _BFM-LITERAL CARENA-SPAN@
    S" app.bsky.feed.defs#reasonPin" STR-STR= IF
        BFM-F-PIN _BFM-ITEM @ BFM.ITEM.FLAGS +! BFM-S-OK EXIT
    THEN
    BFM-S-INVALID ;

\ Decode one feedViewPost into ITEM, zeroed memory in the stage arena.
: _BFM-DECODE-ITEM  ( item-json-a item-json-u item -- status )
    _BFM-ITEM ! _BFM-IU ! _BFM-IA !
    _BFM-IA @ _BFM-IU @ JSON-OBJECT? 0= IF BFM-S-TYPE EXIT THEN
    _BFM-IA @ _BFM-IU @ S" post" _BFM-OBJECT-FIELD
    DUP IF >R 2DROP R> EXIT THEN DROP _BFM-POST-U ! _BFM-POST-A !
    _BFM-POST-A @ _BFM-POST-U @ S" author" _BFM-OBJECT-FIELD
    DUP IF >R 2DROP R> EXIT THEN DROP _BFM-AUTH-U ! _BFM-AUTH-A !
    _BFM-POST-A @ _BFM-POST-U @ S" record" _BFM-OBJECT-FIELD
    DUP IF >R 2DROP R> EXIT THEN DROP _BFM-REC-U ! _BFM-REC-A !

    _BFM-POST-A @ _BFM-POST-U @ S" uri" BFM-URI-CAP _BFM-ITEM @ _BFI-URI +
        _BFM-REQUIRED-STRING ?DUP IF EXIT THEN
    _BFM-POST-A @ _BFM-POST-U @ S" cid" BFM-CID-CAP _BFM-ITEM @ _BFI-CID +
        _BFM-REQUIRED-STRING ?DUP IF EXIT THEN
    _BFM-AUTH-A @ _BFM-AUTH-U @ S" did" BFM-DID-CAP _BFM-ITEM @ _BFI-DID +
        _BFM-REQUIRED-STRING ?DUP IF EXIT THEN
    _BFM-AUTH-A @ _BFM-AUTH-U @ S" handle"
        BFM-HANDLE-CAP _BFM-ITEM @ _BFI-HANDLE +
        _BFM-REQUIRED-STRING ?DUP IF EXIT THEN
    _BFM-AUTH-A @ _BFM-AUTH-U @ S" displayName"
        BFM-DISPLAY-CAP _BFM-ITEM @ _BFI-DISPLAY +
        _BFM-OPTIONAL-STRING ?DUP IF EXIT THEN
    _BFM-REC-A @ _BFM-REC-U @ S" $type" S" app.bsky.feed.post"
        _BFM-REQUIRED-LITERAL ?DUP IF EXIT THEN
    _BFM-REC-A @ _BFM-REC-U @ S" text" BFM-TEXT-CAP _BFM-ITEM @ _BFI-TEXT +
        _BFM-REQUIRED-STRING ?DUP IF EXIT THEN
    _BFM-REC-A @ _BFM-REC-U @ S" createdAt"
        _BFM-UNBOUNDED _BFM-ITEM @ _BFI-CREATED +
        _BFM-REQUIRED-STRING ?DUP IF EXIT THEN
    _BFM-POST-A @ _BFM-POST-U @ S" indexedAt"
        _BFM-UNBOUNDED _BFM-ITEM @ _BFI-INDEXED +
        _BFM-REQUIRED-STRING ?DUP IF EXIT THEN
    _BFM-ITEM @ BFM.ITEM.URI _BFM-ITEM @ BFM.ITEM.DID
        _BFM-POST-URI-AUTHOR? 0= IF BFM-S-INVALID EXIT THEN
    _BFM-POST-A @ _BFM-POST-U @ S" likeCount"
        _BFM-ITEM @ BFM.ITEM.LIKES _BFM-OPTIONAL-NUMBER ?DUP IF EXIT THEN
    _BFM-POST-A @ _BFM-POST-U @ S" repostCount"
        _BFM-ITEM @ BFM.ITEM.REPOSTS _BFM-OPTIONAL-NUMBER ?DUP IF EXIT THEN
    _BFM-POST-A @ _BFM-POST-U @ S" replyCount"
        _BFM-ITEM @ BFM.ITEM.REPLIES _BFM-OPTIONAL-NUMBER ?DUP IF EXIT THEN

    _BFM-IA @ _BFM-IU @ _BFM-ITEM @ _BFM-DECODE-REPLY ?DUP IF EXIT THEN
    _BFM-IA @ _BFM-IU @ _BFM-ITEM @ _BFM-DECODE-REASON ?DUP IF EXIT THEN
    BFM-S-OK ;

\ The number of values in the JSON array at ARRAY.
: _BFM-ARRAY-COUNT  ( array-a array-u -- n )
    JSON-ENTER JSON-SKIP-WS 0 >R
    BEGIN
        DUP 0> IF OVER C@ 93 <> ELSE 0 THEN
    WHILE
        R> 1+ >R JSON-NEXT DROP
    REPEAT
    2DROP R> ;

VARIABLE _BFM-DA
VARIABLE _BFM-DU
VARIABLE _BFM-FEED-A
VARIABLE _BFM-FEED-U
VARIABLE _BFM-CUR-A
VARIABLE _BFM-CUR-U
VARIABLE _BFM-I
VARIABLE _BFM-NEW-ITEMS
VARIABLE _BFM-NEW-COUNT
CREATE _BFM-NEW-CURSOR CARENA-SPAN-SIZE ALLOT

\ Decode the response into the stage arena: an item for each value of its
\ feed array, and its cursor.
: _BFM-DECODE-INTO  ( json-a json-u -- status )
    _BFM-DU ! _BFM-DA !
    0 _BFM-NEW-ITEMS ! 0 _BFM-NEW-COUNT ! 0 0 _BFM-NEW-CURSOR CARENA-SPAN!
    _BFM-DA @ _BFM-DU @ DUP JSON-VALID-LIMIT?
    0= IF BFM-S-INVALID EXIT THEN
    _BFM-DA @ _BFM-DU @ JSON-OBJECT? 0= IF BFM-S-TYPE EXIT THEN
    _BFM-DA @ _BFM-DU @ S" feed" _BFM-FIELD
    DUP IF >R 2DROP DROP R> EXIT THEN DROP
    0= IF 2DROP BFM-S-MISSING EXIT THEN
    2DUP JSON-ARRAY? 0= IF 2DROP BFM-S-TYPE EXIT THEN
    _BFM-FEED-U ! _BFM-FEED-A !
    _BFM-FEED-A @ _BFM-FEED-U @ _BFM-ARRAY-COUNT _BFM-NEW-COUNT !
    _BFM-NEW-COUNT @ BFM-ITEM-SIZE * _BFM-ALLOT ?DUP IF NIP EXIT THEN
    _BFM-NEW-ITEMS !
    _BFM-FEED-A @ _BFM-FEED-U @ JSON-ENTER JSON-SKIP-WS
        _BFM-CUR-U ! _BFM-CUR-A !
    0 _BFM-I !
    BEGIN _BFM-I @ _BFM-NEW-COUNT @ < WHILE
        _BFM-CUR-A @ _BFM-CUR-U @ JSON-VALUE-SPAN
        _BFM-I @ BFM-ITEM-SIZE * _BFM-NEW-ITEMS @ + _BFM-DECODE-ITEM
        ?DUP IF EXIT THEN
        1 _BFM-I +!
        _BFM-CUR-A @ _BFM-CUR-U @ JSON-NEXT DROP
        _BFM-CUR-U ! _BFM-CUR-A !
    REPEAT
    _BFM-DA @ _BFM-DU @ S" cursor" _BFM-UNBOUNDED _BFM-NEW-CURSOR
        _BFM-OPTIONAL-STRING ;

\ A decode may take up to a half of the heap's free bytes, leaving the
\ rest to the system, as Streams' syndication decoder does.
2 CONSTANT _BFM-BUDGET-SHARE

VARIABLE _BFM-OWNER

\ The stage holds a whole page: it becomes FEED's, and the page before it
\ goes back to the heap.
: _BFM-ADOPT  ( feed -- )
    >R
    R@ _BFF-ARENA + CARENA-FREE
    R@ _BFF-STAGE + R@ _BFF-ARENA + CARENA-SIZE MOVE
    0 CARENA-CHUNK R@ _BFF-STAGE + CARENA-INIT
    _BFM-NEW-ITEMS @ R@ _BFF-ITEMS + !
    _BFM-NEW-COUNT @ R@ BFM.FEED.COUNT !
    _BFM-NEW-CURSOR CARENA-SPAN@ R> _BFF-CURSOR + CARENA-SPAN! ;

\ Decode the getAuthorFeed or getTimeline response at JSON into FEED's
\ page.  A response that is not a whole valid page, or that the budget
\ cannot hold, leaves the page before it.
: BFM-DECODE-FEED  ( json-a json-u feed -- status )
    DUP 0= IF DROP 2DROP BFM-S-INVALID EXIT THEN
    _BFM-OWNER !
    DUP 0< IF 2DROP BFM-S-INVALID EXIT THEN
    OVER 0= IF 2DROP BFM-S-INVALID EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP BFM-S-INVALID EXIT THEN
    2DUP _BFM-OWNER @ BFM-FEED-SIZE MSPAN-OVERLAP? IF
        2DROP BFM-S-INVALID EXIT
    THEN
    _BFM-OWNER @ _BFF-STAGE + DUP _BFM-STAGE-ARENA ! DUP CARENA-FREE
        CARENA-HEAP-FREE _BFM-BUDGET-SHARE / CARENA-CHUNK ROT CARENA-INIT
    _BFM-DECODE-INTO ?DUP IF
        _BFM-STAGE-ARENA @ CARENA-FREE EXIT
    THEN
    _BFM-OWNER @ _BFM-ADOPT BFM-S-OK ;

\ The ordinary applet path invokes the decoder only on its owner context.
\ GUARDED builds additionally serialize calls to this module, but the legacy
\ JSON/string helpers are themselves build-option guarded; live asynchronous
\ transport must therefore return bytes to an owner-committed decode rather
\ than invoking this global-scratch adapter concurrently.
[DEFINED] GUARDED [IF] GUARDED [IF]
REQUIRE ../concurrency/guard.f
GUARD _bfm-guard
' BFM-DECODE-FEED CONSTANT _bfm-decode-feed-xt
: BFM-DECODE-FEED  _bfm-decode-feed-xt _bfm-guard WITH-GUARD ;
[THEN] [THEN]
