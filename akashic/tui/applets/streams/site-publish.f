\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  streams/site-publish.f - Streams' static-site publishing destination
\ =====================================================================
\  Publishes exact versions of Library drafts to the website a Practice
\  binds: the post's HTML page under /posts/<slug>.html, the post index
\  at /index.html, an Atom 1.0 feed at /feed.xml, and a JSON Feed 1.1
\  document at /feed.json.  A manifest of published posts and deliveries
\  lives in Streams' home folder (/site-posts.json), never on the public
\  site, so republishing a document keeps its slug and original
\  published timestamp, and restarting Streams remembers every post and
\  delivery.
\
\  Markdown drafts are parsed through Akashic's CommonMark reader
\  (markup/markdown.f, media/document.f).  If the Practice binds a
\  "templates" place containing /post.html or /index.html, Streams
\  expands those templates with {{title}}, {{site_title}}, {{date}},
\  {{datetime}}, {{body}}, {{root}}, {{posts}}, {{feed_xml}}, and
\  {{feed_json}}; absent templates fall back to built-in defaults.
\
\  Feed and entry identifiers use origin-independent URNs
\  (urn:akashic:site:<hex> and urn:akashic:post:<hex>) so moving the
\  forwarded host port keeps every feed and entry id unchanged while
\  links follow the live listener's authority (HLSN-AUTHORITY$).
\
\  This module is a later root (utils/later-root.f): streams.f loads it
\  on first use and calls it through SWDEST-ENTRIES (site-destination.f).
\ =====================================================================

PROVIDED akashic-streams-site-publish

REQUIRE destination.f
REQUIRE site-destination.f
REQUIRE ../../../web/http-listener.f
REQUIRE ../../../syndication/atom-writer.f
REQUIRE ../../../syndication/json-feed-writer.f
REQUIRE ../../../markup/markdown.f
REQUIRE ../../../utils/memory-source-heap.f
REQUIRE ../../../utils/fs/place-replace.f
REQUIRE ../../../utils/record-table.f
REQUIRE ../../../utils/json.f
REQUIRE ../../../utils/datetime.f
REQUIRE ../../../text/utf8.f
REQUIRE ../../../math/sha3.f
REQUIRE ../../../utils/string.f
REQUIRE ../../../interop/exact-version.f

0x5453454457535453 CONSTANT _SWD-MAGIC     \ "STSWDEST"
240 CONSTANT _SW-SUMMARY-MAX
80  CONSTANT _SW-FALLBACK-TITLE-MAX
64  CONSTANT _SW-SLUG-CAP
32  CONSTANT _SW-CONT-MAX
32  CONSTANT _SW-TIME-CAP

\ ---------------------------------------------------------------------
\  Growable heap byte buffer
\ ---------------------------------------------------------------------

 0 CONSTANT _SWB-A
 8 CONSTANT _SWB-CAP
16 CONSTANT _SWB-U
24 CONSTANT _SWB-ERR
32 CONSTANT _SWB-SIZE

: _SWB-INIT  ( b -- ) _SWB-SIZE 0 FILL ;

: _SWB-FREE  ( b -- )
    DUP _SWB-A + @ DUP IF FREE ELSE DROP THEN
    _SWB-SIZE 0 FILL ;

: _SWB-RESET  ( b -- )
    0 OVER _SWB-U + !  0 SWAP _SWB-ERR + ! ;

: _SWB-OK?  ( b -- flag ) _SWB-ERR + @ 0= ;

: _SWB-TEXT$  ( b -- a u )
    DUP _SWB-A + @ SWAP _SWB-U + @ ;

VARIABLE _SWBG-B
VARIABLE _SWBG-NEW

: _SWB-GROW  ( need b -- ok? )
    _SWBG-B !
    _SWBG-B @ _SWB-ERR + @ IF DROP 0 EXIT THEN
    DUP _SWBG-B @ _SWB-CAP + @ U> 0= IF DROP -1 EXIT THEN
    _SWBG-B @ _SWB-CAP + @ 2* MAX 256 MAX
    DUP ALLOCATE IF
        2DROP -1 _SWBG-B @ _SWB-ERR + ! 0 EXIT
    THEN
    _SWBG-NEW !
    _SWBG-B @ _SWB-A + @ DUP IF
        DUP _SWBG-NEW @ _SWBG-B @ _SWB-U + @ MOVE
        FREE
    ELSE
        DROP
    THEN
    _SWBG-NEW @ _SWBG-B @ _SWB-A + !
    _SWBG-B @ _SWB-CAP + !
    -1 ;

: _SWB-PUT  ( a u b -- )
    >R
    DUP 0= IF 2DROP R> DROP EXIT THEN
    DUP R@ _SWB-U + @ + R@ _SWB-GROW 0= IF 2DROP R> DROP EXIT THEN
    TUCK R@ _SWB-A + @ R@ _SWB-U + @ + SWAP MOVE
    R> _SWB-U + +! ;

: _SWB-PUTC  ( c b -- )
    >R
    R@ _SWB-U + @ 1+ R@ _SWB-GROW 0= IF DROP R> DROP EXIT THEN
    R@ _SWB-A + @ R@ _SWB-U + @ + C!
    1 R> _SWB-U + +! ;

\ Append UTF-8 text A U with HTML entity escaping.
VARIABLE _SWBH-B
: _SWB-HTML  ( a u b -- )
    _SWBH-B !
    0 ?DO
        DUP I + C@
        CASE
            [CHAR] & OF S" &amp;" _SWBH-B @ _SWB-PUT ENDOF
            [CHAR] < OF S" &lt;" _SWBH-B @ _SWB-PUT ENDOF
            [CHAR] > OF S" &gt;" _SWBH-B @ _SWB-PUT ENDOF
            [CHAR] " OF S" &quot;" _SWBH-B @ _SWB-PUT ENDOF
            [CHAR] ' OF S" &#39;" _SWBH-B @ _SWB-PUT ENDOF
            DUP _SWBH-B @ _SWB-PUTC
        ENDCASE
    LOOP
    DROP ;

\ Heap string copy helpers.
: _SW-DUP$  ( a u -- copy-a u ok? )
    DUP 0= IF 2DROP 0 0 -1 EXIT THEN
    DUP ALLOCATE IF DROP 2DROP 0 0 0 EXIT THEN
    DUP >R SWAP DUP >R MOVE R> R> SWAP -1 ;

: _SW-FREE$  ( a-slot u-slot -- )
    0 SWAP !  DUP @ DUP IF FREE ELSE DROP THEN  0 SWAP ! ;

\ ---------------------------------------------------------------------
\  Caller descriptor and runtime records
\ ---------------------------------------------------------------------

 0 CONSTANT _SWD-MAGIC-O
 8 CONSTANT _SWD-RT-O
16 CONSTANT SWDEST-SIZE

: _SWD-RT  ( owner -- rt ) _SWD-RT-O + @ ;
: SWDEST-INIT  ( owner -- ) DUP SWDEST-SIZE 0 FILL _SWD-MAGIC SWAP ! ;
: SWDEST-VALID?  ( owner -- flag )
    DUP 0= IF EXIT THEN @ _SWD-MAGIC = ;
: SWDEST-OPEN?  ( owner -- flag )
    DUP SWDEST-VALID? IF _SWD-RT 0<> ELSE DROP 0 THEN ;

\ Post record in runtime's posts table.
: _SW-ALIGN  ( u -- u' ) 7 + -8 AND ;
: _SW-FIELD  ( off size "name" -- off' ) OVER CONSTANT + _SW-ALIGN ;

0
RID-SIZE         _SW-FIELD _SWP-RES
8                _SW-FIELD _SWP-REV
RID-SIZE         _SW-FIELD _SWP-DIG
RID-SIZE         _SW-FIELD _SWP-KEY
SHA3-256-HEX-LEN _SW-FIELD _SWP-CID
_SW-TIME-CAP     _SW-FIELD _SWP-PUB
8                _SW-FIELD _SWP-PUB-U
_SW-TIME-CAP     _SW-FIELD _SWP-UPD
8                _SW-FIELD _SWP-UPD-U
8                _SW-FIELD _SWP-SLUG-A
8                _SW-FIELD _SWP-SLUG-U
8                _SW-FIELD _SWP-TITLE-A
8                _SW-FIELD _SWP-TITLE-U
8                _SW-FIELD _SWP-SUM-A
8                _SW-FIELD _SWP-SUM-U
8                _SW-FIELD _SWP-BODY-A
8                _SW-FIELD _SWP-BODY-U
8                _SW-FIELD _SWP-URI-A
8                _SW-FIELD _SWP-URI-U
CONSTANT _SWP-SIZE

: _SWP-SLUG$   ( p -- a u ) DUP _SWP-SLUG-A + @ SWAP _SWP-SLUG-U + @ ;
: _SWP-TITLE$  ( p -- a u ) DUP _SWP-TITLE-A + @ SWAP _SWP-TITLE-U + @ ;
: _SWP-SUM$    ( p -- a u ) DUP _SWP-SUM-A + @ SWAP _SWP-SUM-U + @ ;
: _SWP-BODY$   ( p -- a u ) DUP _SWP-BODY-A + @ SWAP _SWP-BODY-U + @ ;
: _SWP-URI$    ( p -- a u ) DUP _SWP-URI-A + @ SWAP _SWP-URI-U + @ ;
: _SWP-PUB$    ( p -- a u ) DUP _SWP-PUB + SWAP _SWP-PUB-U + @ ;
: _SWP-UPD$    ( p -- a u ) DUP _SWP-UPD + SWAP _SWP-UPD-U + @ ;

: _SWP-FREE-FIELDS  ( p -- )
    DUP _SWP-SLUG-A + OVER _SWP-SLUG-U + _SW-FREE$
    DUP _SWP-TITLE-A + OVER _SWP-TITLE-U + _SW-FREE$
    DUP _SWP-SUM-A + OVER _SWP-SUM-U + _SW-FREE$
    DUP _SWP-BODY-A + OVER _SWP-BODY-U + _SW-FREE$
    DUP _SWP-URI-A + SWAP _SWP-URI-U + _SW-FREE$ ;

\ Delivery record in runtime's deliveries table.
0
RID-SIZE         _SW-FIELD _SWDL-KEY
RID-SIZE         _SW-FIELD _SWDL-RES
8                _SW-FIELD _SWDL-REV
RID-SIZE         _SW-FIELD _SWDL-DIG
SHA3-256-HEX-LEN _SW-FIELD _SWDL-CID
8                _SW-FIELD _SWDL-URI-A
8                _SW-FIELD _SWDL-URI-U
CONSTANT _SWDL-SIZE

: _SWDL-URI$  ( d -- a u ) DUP _SWDL-URI-A + @ SWAP _SWDL-URI-U + @ ;

: _SWDL-FREE-FIELDS  ( d -- )
    DUP _SWDL-URI-A + SWAP _SWDL-URI-U + _SW-FREE$ ;

\ Runtime record allocated on OPEN and freed on CLOSE.
 0 CONSTANT _SWR-CLOCK-XT       ( holds: swde-clock )
 8 CONSTANT _SWR-REC-XT         ( holds: swde-recorder )
16
8                _SW-FIELD _SWR-HOME
8                _SW-FIELD _SWR-SITE
8                _SW-FIELD _SWR-TPL
8                _SW-FIELD _SWR-LISTENER
8                _SW-FIELD _SWR-RO
8                _SW-FIELD _SWR-TITLE-A
8                _SW-FIELD _SWR-TITLE-U
8                _SW-FIELD _SWR-CLOCK-CTX
8                _SW-FIELD _SWR-REC-CTX
8                _SW-FIELD _SWR-OWNER
RID-SIZE         _SW-FIELD _SWR-SITE-ID
RTAB-SIZE        _SW-FIELD _SWR-POSTS
RTAB-SIZE        _SW-FIELD _SWR-DELIVS
RID-SIZE         _SW-FIELD _SWR-LAST-KEY
RID-SIZE         _SW-FIELD _SWR-F-ATT
RID-SIZE         _SW-FIELD _SWR-F-RES
8                _SW-FIELD _SWR-F-REV
RID-SIZE         _SW-FIELD _SWR-F-DIG
8                _SW-FIELD _SWR-F-OUT
8                _SW-FIELD _SWR-F-URI-A
8                _SW-FIELD _SWR-F-URI-U
SHA3-256-HEX-LEN _SW-FIELD _SWR-F-CID
VREPL-SIZE       _SW-FIELD _SWR-VREPL
CARENA-SIZE      _SW-FIELD _SWR-CARENA
CONSTANT _SWR-SIZE

VARIABLE _SW-R      \ current runtime during serialized calls

: _SWR-POST-N    ( rt -- n ) _SWR-POSTS + RTAB-COUNT@ ;
: _SWR-POST-NTH  ( i rt -- p ) _SWR-POSTS + _SWP-SIZE RTAB-NTH ;
: _SWR-DL-N      ( rt -- n ) _SWR-DELIVS + RTAB-COUNT@ ;
: _SWR-DL-NTH    ( i rt -- d ) _SWR-DELIVS + _SWDL-SIZE RTAB-NTH ;

: _SWR-TITLE$  ( rt -- a u )
    DUP _SWR-TITLE-U + @ IF
        DUP _SWR-TITLE-A + @ SWAP _SWR-TITLE-U + @
    ELSE
        DROP SWDEST-LABEL$
    THEN ;

: _SWR-CLEAR-TABLES  ( rt -- )
    DUP _SWR-POST-N 0 ?DO
        I OVER _SWR-POST-NTH _SWP-FREE-FIELDS
    LOOP
    DUP _SWR-POSTS + _SWP-SIZE RTAB-FREE
    DUP _SWR-DL-N 0 ?DO
        I OVER _SWR-DL-NTH _SWDL-FREE-FIELDS
    LOOP
    _SWR-DELIVS + _SWDL-SIZE RTAB-FREE ;

\ ---------------------------------------------------------------------
\  Place I/O helpers (read whole file, atomic replace)
\ ---------------------------------------------------------------------

VARIABLE _SWF-FD
VARIABLE _SWF-SZ
VARIABLE _SWF-BUF

\ Read file PATH in PLACE into a fresh heap buffer.
\ Returns ( a u 0 ) on success, ( 0 0 ior ) on error (including absent).
: _SW-READ-FILE  ( path-a path-u place -- a u ior )
    >R VFS-FF-READ R> PLACE-OPEN DUP IF NIP 0 0 ROT EXIT THEN
    DROP _SWF-FD !
    _SWF-FD @ VFS-SIZE _SWF-SZ !
    _SWF-SZ @ 0= IF
        _SWF-FD @ VFS-CLOSE? DROP  0 0 0 EXIT
    THEN
    _SWF-SZ @ ALLOCATE IF
        DROP _SWF-FD @ VFS-CLOSE? DROP  0 0 VFS-E-NOMEM EXIT
    THEN
    _SWF-BUF !
    _SWF-BUF @ _SWF-SZ @ _SWF-FD @ VFS-READ?
    _SWF-FD @ VFS-CLOSE? DROP
    DUP IF
        NIP _SWF-BUF @ FREE 0 0 ROT EXIT
    THEN
    DROP
    _SWF-BUF @ SWAP 0 ;

\ Atomically write DATA LEN to PATH in PLACE using rt's VREPL.
: _SW-WRITE-FILE  ( data len path-a path-u place rt -- ior )
    _SWR-VREPL + >R
    -1 R@ PLACE-VREPL! DUP IF
        >R 2DROP R> R> DROP EXIT
    THEN
    DROP
    R> VREPL-REPLACE ;

\ ---------------------------------------------------------------------
\  Markdown -> HTML, title and summary extraction
\ ---------------------------------------------------------------------

CREATE _SWMD-MEDSRC-RAW MEDSRC-SIZE 7 + ALLOT
_SWMD-MEDSRC-RAW 7 + -8 AND CONSTANT _SWMD-MEDSRC
CREATE _SWMD-MSRC-RAW   MSRC-SIZE 7 + ALLOT
_SWMD-MSRC-RAW 7 + -8 AND CONSTANT _SWMD-MSRC
VARIABLE _SWMD-DOC
VARIABLE _SWMD-TITLE-B
VARIABLE _SWMD-SUM-B
VARIABLE _SWMD-BODY-B
VARIABLE _SWMD-GOT-TITLE
VARIABLE _SWMD-GOT-SUM
VARIABLE _SWMD-SKIP-FIRST

\ Container stack tracking open <blockquote>, <ul><li>, <ol><li>.
CREATE _SWMD-CKIND _SW-CONT-MAX CELLS ALLOT
VARIABLE _SWMD-CDEPTH

: _SWMD-CLOSE-ONE  ( kind -- )
    CASE
        DOC-C-QUOTE    OF S" </blockquote>" _SWMD-BODY-B @ _SWB-PUT
                          10 _SWMD-BODY-B @ _SWB-PUTC ENDOF
        DOC-C-BULLET   OF S" </li></ul>" _SWMD-BODY-B @ _SWB-PUT
                          10 _SWMD-BODY-B @ _SWB-PUTC ENDOF
        DOC-C-NUMBERED OF S" </li></ol>" _SWMD-BODY-B @ _SWB-PUT
                          10 _SWMD-BODY-B @ _SWB-PUTC ENDOF
    ENDCASE ;

: _SWMD-OPEN-ONE  ( kind -- )
    CASE
        DOC-C-QUOTE    OF S" <blockquote>" _SWMD-BODY-B @ _SWB-PUT
                          10 _SWMD-BODY-B @ _SWB-PUTC ENDOF
        DOC-C-BULLET   OF S" <ul><li>" _SWMD-BODY-B @ _SWB-PUT
                          10 _SWMD-BODY-B @ _SWB-PUTC ENDOF
        DOC-C-NUMBERED OF S" <ol><li>" _SWMD-BODY-B @ _SWB-PUT
                          10 _SWMD-BODY-B @ _SWB-PUTC ENDOF
    ENDCASE ;

: _SWMD-CLOSE-TO  ( depth -- )
    BEGIN _SWMD-CDEPTH @ OVER > WHILE
        _SWMD-CDEPTH @ 1- DUP _SWMD-CDEPTH !
        CELLS _SWMD-CKIND + @ _SWMD-CLOSE-ONE
    REPEAT
    DROP ;

VARIABLE _SWMC-FIRST
VARIABLE _SWMC-CNT
VARIABLE _SWMC-COMMON
VARIABLE _SWMC-KEEP

: _SWMD-SYNC-CONTAINERS  ( block -- )
    _SWMD-DOC @ DOC-CONTAINERS _SW-CONT-MAX MIN _SWMC-CNT ! _SWMC-FIRST !
    _SWMD-CDEPTH @ _SWMC-CNT @ MIN _SWMC-COMMON !
    0 _SWMC-KEEP !
    _SWMC-COMMON @ 0 ?DO
        _SWMC-FIRST @ I CNT-SIZE * +
        DUP CNT-KIND@ I CELLS _SWMD-CKIND + @ <> IF
            DROP LEAVE
        THEN
        CNT-START? IF
            \ Same list kind starting a new item: close deeper, emit </li><li>.
            I 1+ _SWMD-CLOSE-TO
            I CELLS _SWMD-CKIND + @
            DUP DOC-C-BULLET = SWAP DOC-C-NUMBERED = OR IF
                S" </li>" _SWMD-BODY-B @ _SWB-PUT
                10 _SWMD-BODY-B @ _SWB-PUTC
                S" <li>" _SWMD-BODY-B @ _SWB-PUT
                10 _SWMD-BODY-B @ _SWB-PUTC
                I 1+ _SWMC-KEEP !
            ELSE
                I _SWMC-KEEP !
            THEN
            LEAVE
        THEN
        I 1+ _SWMC-KEEP !
    LOOP
    _SWMC-KEEP @ _SWMD-CLOSE-TO
    _SWMC-CNT @ _SWMC-KEEP @ ?DO
        _SWMC-FIRST @ I CNT-SIZE * + CNT-KIND@
        DUP _SWMD-CDEPTH @ CELLS _SWMD-CKIND + !
        1 _SWMD-CDEPTH +!
        _SWMD-OPEN-ONE
    LOOP ;

\ Safe URL check for href/src attributes: allows relative paths (no colon
\ before first '/') and http:, https:, mailto: schemes.
: _SW-LOWER  ( c -- c' )
    DUP [CHAR] A >= OVER [CHAR] Z <= AND IF 32 + THEN ;

: _SW-PREFIX-CI?  ( a u pfx-a pfx-u -- flag )
    2 PICK OVER < IF 2DROP 2DROP 0 EXIT THEN
    0 ?DO
        2 PICK I + C@ _SW-LOWER
        OVER I + C@ _SW-LOWER <> IF
            DROP 2DROP 0 UNLOOP EXIT
        THEN
    LOOP
    DROP 2DROP -1 ;

: _SW-SAFE-URL?  ( a u -- flag )
    DUP 0= IF 2DROP 0 EXIT THEN
    2DUP S" http:" _SW-PREFIX-CI? IF 2DROP -1 EXIT THEN
    2DUP S" https:" _SW-PREFIX-CI? IF 2DROP -1 EXIT THEN
    2DUP S" mailto:" _SW-PREFIX-CI? IF 2DROP -1 EXIT THEN
    \ Relative URL: safe if no ':' appears before first '/', '?', or '#'.
    0 ?DO
        DUP I + C@
        DUP [CHAR] : = IF 2DROP 0 UNLOOP EXIT THEN
        DUP [CHAR] / = OVER [CHAR] ? = OR SWAP [CHAR] # = OR IF
            DROP -1 UNLOOP EXIT
        THEN
    LOOP
    DROP -1 ;

\ Find link index containing byte offset OFF, or -1.
VARIABLE _SWML-C
VARIABLE _SWML-O
: _SWMD-FIND-LINK  ( off content -- start end target-a target-u found? )
    _SWML-C ! _SWML-O !
    _SWML-C @ DCT-LINK-COUNT 0 ?DO
        I _SWML-C @ DCT-LINK@
        3 PICK _SWML-O @ > 0=  3 PICK _SWML-O @ > AND IF
            -1 UNLOOP EXIT
        THEN
        2DROP 2DROP
    LOOP
    0 0 0 0 0 ;

\ Render inline text with emphasis, strong, code, and links.
VARIABLE _SWMI-C
VARIABLE _SWMI-TA
VARIABLE _SWMI-TU
VARIABLE _SWMI-MAP
VARIABLE _SWMI-I
VARIABLE _SWMI-END
VARIABLE _SWMI-M

: _SWMD-OPEN-STYLE  ( meaning -- )
    CASE
        TSTY-EMPHASIS OF S" <em>" _SWMD-BODY-B @ _SWB-PUT ENDOF
        TSTY-STRONG   OF S" <strong>" _SWMD-BODY-B @ _SWB-PUT ENDOF
        TSTY-CODE     OF S" <code>" _SWMD-BODY-B @ _SWB-PUT ENDOF
    ENDCASE ;

: _SWMD-CLOSE-STYLE  ( meaning -- )
    CASE
        TSTY-EMPHASIS OF S" </em>" _SWMD-BODY-B @ _SWB-PUT ENDOF
        TSTY-STRONG   OF S" </strong>" _SWMD-BODY-B @ _SWB-PUT ENDOF
        TSTY-CODE     OF S" </code>" _SWMD-BODY-B @ _SWB-PUT ENDOF
    ENDCASE ;

: _SWMD-EMIT-INLINE  ( content -- )
    DUP _SWMI-C !
    DUP DCT-TEXT _SWMI-TU ! _SWMI-TA !
    DCT-MAP _SWMI-MAP !
    0 _SWMI-I !
    BEGIN _SWMI-I @ _SWMI-TU @ < WHILE
        _SWMI-MAP @ _SWMI-I @ + C@ _SWMI-M !
        _SWMI-M @ TSTY-LINK = IF
            _SWMI-I @ _SWMI-C @ _SWMD-FIND-LINK IF
                ( start end target-a target-u )
                2>R NIP _SWMI-END !
                _SWMI-END @ _SWMI-TU @ MIN _SWMI-END !
                _SWMI-END @ _SWMI-I @ <= IF
                    2R> 2DROP _SWMI-I @ 1+ _SWMI-END !
                    _SWMI-TA @ _SWMI-I @ + 1 _SWMD-BODY-B @ _SWB-HTML
                ELSE
                    2R@ _SW-SAFE-URL? IF
                        S" <a href=" _SWMD-BODY-B @ _SWB-PUT
                        34 _SWMD-BODY-B @ _SWB-PUTC
                        2R> _SWMD-BODY-B @ _SWB-HTML
                        34 _SWMD-BODY-B @ _SWB-PUTC
                        [CHAR] > _SWMD-BODY-B @ _SWB-PUTC
                        _SWMI-TA @ _SWMI-I @ + _SWMI-END @ _SWMI-I @ -
                            _SWMD-BODY-B @ _SWB-HTML
                        S" </a>" _SWMD-BODY-B @ _SWB-PUT
                    ELSE
                        2R> 2DROP
                        _SWMI-TA @ _SWMI-I @ + _SWMI-END @ _SWMI-I @ -
                            _SWMD-BODY-B @ _SWB-HTML
                    THEN
                THEN
                _SWMI-END @ _SWMI-I !
            ELSE
                2DROP 2DROP
                _SWMI-TA @ _SWMI-I @ + 1 _SWMD-BODY-B @ _SWB-HTML
                1 _SWMI-I +!
            THEN
        ELSE
            _SWMI-I @ 1+ _SWMI-END !
            BEGIN
                _SWMI-END @ _SWMI-TU @ < IF
                    _SWMI-MAP @ _SWMI-END @ + C@ _SWMI-M @ =
                ELSE 0 THEN
            WHILE
                1 _SWMI-END +!
            REPEAT
            _SWMI-M @ _SWMD-OPEN-STYLE
            _SWMI-TA @ _SWMI-I @ + _SWMI-END @ _SWMI-I @ -
                _SWMD-BODY-B @ _SWB-HTML
            _SWMI-M @ _SWMD-CLOSE-STYLE
            _SWMI-END @ _SWMI-I !
        THEN
    REPEAT ;

\ Truncate UTF-8 span to at most MAX bytes on a UTF-8 scalar boundary.
VARIABLE _SWUC-A
VARIABLE _SWUC-U
VARIABLE _SWUC-MAX
VARIABLE _SWUC-I
: _SW-UTF8-FIT  ( a u max -- a u' )
    _SWUC-MAX ! _SWUC-U ! _SWUC-A !
    _SWUC-U @ _SWUC-MAX @ <= IF _SWUC-A @ _SWUC-U @ EXIT THEN
    0 _SWUC-I !
    BEGIN _SWUC-I @ _SWUC-U @ < WHILE
        _SWUC-A @ _SWUC-I @ + _SWUC-U @ _SWUC-I @ - UTF8-UNIT-BYTES
        DUP 1 < IF DROP 1 THEN
        _SWUC-I @ OVER + _SWUC-MAX @ > IF
            DROP _SWUC-A @ _SWUC-I @ EXIT
        THEN
        _SWUC-I +!
    REPEAT
    _SWUC-A @ _SWUC-I @ ;

\ Copy first non-empty line up to MAX bytes for fallback title.
: _SW-FIRST-LINE  ( a u -- a' u' )
    BEGIN DUP 0> WHILE
        OVER C@ DUP 10 = SWAP 13 = OR IF 1 /STRING ELSE
            0 >R
            BEGIN R@ OVER < WHILE
                OVER R@ + C@ DUP 10 = SWAP 13 = OR IF
                    DROP R> STR-TRIM EXIT
                THEN
                R> 1+ >R
            REPEAT
            DROP R> STR-TRIM EXIT
        THEN
    REPEAT ;

VARIABLE _SWMB-I
VARIABLE _SWMB-BLK
VARIABLE _SWMB-CNT
VARIABLE _SWMB-LV

: _SWMD-HEADING-TAG  ( level close? -- )
    >R 1 MAX 6 MIN _SWMB-LV !
    [CHAR] < _SWMD-BODY-B @ _SWB-PUTC
    R> IF [CHAR] / _SWMD-BODY-B @ _SWB-PUTC THEN
    [CHAR] h _SWMD-BODY-B @ _SWB-PUTC
    [CHAR] 0 _SWMB-LV @ + _SWMD-BODY-B @ _SWB-PUTC
    [CHAR] > _SWMD-BODY-B @ _SWB-PUTC ;

: _SWMD-EMIT-BLOCK  ( content -- )
    DUP _SWMB-CNT !
    DCT-KIND@ CASE
        DOC-B-PARAGRAPH OF
            _SWMD-GOT-SUM @ 0= IF
                _SWMB-CNT @ DCT-TEXT STR-TRIM
                DUP IF
                    _SW-SUMMARY-MAX _SW-UTF8-FIT _SWMD-SUM-B @ _SWB-PUT
                    -1 _SWMD-GOT-SUM !
                ELSE
                    2DROP
                THEN
            THEN
            S" <p>" _SWMD-BODY-B @ _SWB-PUT
            _SWMB-CNT @ _SWMD-EMIT-INLINE
            S" </p>" _SWMD-BODY-B @ _SWB-PUT
            10 _SWMD-BODY-B @ _SWB-PUTC
        ENDOF
        DOC-B-HEADING OF
            _SWMB-CNT @ DCT-LEVEL@ 0 _SWMD-HEADING-TAG
            _SWMB-CNT @ _SWMD-EMIT-INLINE
            _SWMB-CNT @ DCT-LEVEL@ -1 _SWMD-HEADING-TAG
            10 _SWMD-BODY-B @ _SWB-PUTC
        ENDOF
        DOC-B-CODE OF
            S" <pre><code>" _SWMD-BODY-B @ _SWB-PUT
            _SWMB-CNT @ DCT-TEXT _SWMD-BODY-B @ _SWB-HTML
            S" </code></pre>" _SWMD-BODY-B @ _SWB-PUT
            10 _SWMD-BODY-B @ _SWB-PUTC
        ENDOF
        DOC-B-RULE OF
            S" <hr>" _SWMD-BODY-B @ _SWB-PUT
            10 _SWMD-BODY-B @ _SWB-PUTC
        ENDOF
        DOC-B-FIGURE OF
            S" <figure>" _SWMD-BODY-B @ _SWB-PUT
            _SWMB-CNT @ DCT-FIGURE 2DUP _SW-SAFE-URL? IF
                S" <img src=" _SWMD-BODY-B @ _SWB-PUT
                34 _SWMD-BODY-B @ _SWB-PUTC
                _SWMD-BODY-B @ _SWB-HTML
                34 _SWMD-BODY-B @ _SWB-PUTC
                S"  alt=" _SWMD-BODY-B @ _SWB-PUT
                34 _SWMD-BODY-B @ _SWB-PUTC
                _SWMB-CNT @ DCT-TEXT _SWMD-BODY-B @ _SWB-HTML
                34 _SWMD-BODY-B @ _SWB-PUTC
                [CHAR] > _SWMD-BODY-B @ _SWB-PUTC
            ELSE
                2DROP
            THEN
            _SWMB-CNT @ DCT-TEXT DUP IF
                S" <figcaption>" _SWMD-BODY-B @ _SWB-PUT
                _SWMD-BODY-B @ _SWB-HTML
                S" </figcaption>" _SWMD-BODY-B @ _SWB-PUT
            ELSE
                2DROP
            THEN
            S" </figure>" _SWMD-BODY-B @ _SWB-PUT
            10 _SWMD-BODY-B @ _SWB-PUTC
        ENDOF
    ENDCASE ;

\ Render UTF-8 Markdown TEXT into title, summary, and body growable buffers.
: _SWMD-RENDER  ( text-a text-u title-b sum-b body-b -- ok? )
    _SWMD-BODY-B ! _SWMD-SUM-B ! _SWMD-TITLE-B !
    0 _SWMD-GOT-TITLE ! 0 _SWMD-GOT-SUM ! 0 _SWMD-SKIP-FIRST !
    0 _SWMD-CDEPTH !
    2DUP _SWMD-MEDSRC MEDSRC-MEMORY
    _SWMD-MSRC MSRC-HEAP-INIT
    DOC-SIZE ALLOCATE IF DROP 2DROP 0 EXIT THEN _SWMD-DOC !
    _SWMD-MEDSRC MD-READER _SWMD-MSRC _SWMD-DOC @ DOC-OPEN IF
        _SWMD-DOC @ FREE 0 _SWMD-DOC ! 2DROP 0 EXIT
    THEN
    \ Leading H1 heading becomes the post's title and is omitted from body.
    _SWMD-DOC @ DOC-COUNT 0> IF
        0 _SWMD-DOC @ DOC-BLOCK DUP BLK-KIND@ DOC-B-HEADING =
        SWAP BLK-LEVEL@ 1 = AND IF
            0 _SWMD-DOC @ DOC-CONTENT 0= IF
                DCT-TEXT STR-TRIM DUP IF
                    _SWMD-TITLE-B @ _SWB-PUT
                    -1 _SWMD-GOT-TITLE !
                    -1 _SWMD-SKIP-FIRST !
                ELSE
                    2DROP
                THEN
            ELSE
                DROP
            THEN
        THEN
    THEN
    \ Render all remaining blocks.
    _SWMD-DOC @ DOC-COUNT 0 ?DO
        I _SWMD-SKIP-FIRST @ IF 0= ELSE DROP 0 THEN 0= IF
            I _SWMD-DOC @ DOC-BLOCK _SWMB-BLK !
            I _SWMD-DOC @ DOC-CONTENT IF
                DROP
                _SWMD-DOC @ DOC-CLOSE _SWMD-DOC @ FREE 0 _SWMD-DOC !
                2DROP 0 UNLOOP EXIT
            THEN
            _SWMB-BLK @ _SWMD-SYNC-CONTAINERS
            _SWMD-EMIT-BLOCK
            I I _SWMD-DOC @ DOC-KEEP
        THEN
    LOOP
    0 _SWMD-CLOSE-TO
    _SWMD-DOC @ DOC-CLOSE
    _SWMD-DOC @ FREE 0 _SWMD-DOC !
    \ Fallback title if no leading H1 was found.
    _SWMD-GOT-TITLE @ 0= IF
        _SW-FIRST-LINE _SW-FALLBACK-TITLE-MAX _SW-UTF8-FIT
        DUP IF _SWMD-TITLE-B @ _SWB-PUT ELSE 2DROP S" Untitled" _SWMD-TITLE-B @ _SWB-PUT THEN
    ELSE
        2DROP
    THEN
    _SWMD-TITLE-B @ _SWB-OK?
    _SWMD-SUM-B @ _SWB-OK? AND
    _SWMD-BODY-B @ _SWB-OK? AND ;

\ ---------------------------------------------------------------------
\  Slug generation and collision deduplication
\ ---------------------------------------------------------------------

CREATE _SWSG-BASE _SW-SLUG-CAP ALLOT
VARIABLE _SWSG-BASE-U
CREATE _SWSG-TRY  _SW-SLUG-CAP 16 + ALLOT
VARIABLE _SWSG-TRY-U
VARIABLE _SWSG-DASH
VARIABLE _SWSG-LIM

: _SWSG-ASCII-ALNUM?  ( c -- flag )
    DUP [CHAR] a >= OVER [CHAR] z <= AND >R
    DUP [CHAR] 0 >= SWAP [CHAR] 9 <= AND R> OR ;

: _SWSG-BUILD-BASE  ( title-a title-u limit -- )
    _SW-SLUG-CAP MIN 8 MAX _SWSG-LIM !
    0 _SWSG-BASE-U !  0 _SWSG-DASH !
    0 ?DO
        _SWSG-BASE-U @ _SWSG-LIM @ >= IF LEAVE THEN
        DUP I + C@ _SW-LOWER
        DUP _SWSG-ASCII-ALNUM? IF
            _SWSG-BASE _SWSG-BASE-U @ + C!
            1 _SWSG-BASE-U +!
            -1 _SWSG-DASH !
        ELSE
            DROP
            _SWSG-DASH @ IF
                [CHAR] - _SWSG-BASE _SWSG-BASE-U @ + C!
                1 _SWSG-BASE-U +!
                0 _SWSG-DASH !
            THEN
        THEN
    LOOP
    DROP
    BEGIN
        _SWSG-BASE-U @ 0> IF
            _SWSG-BASE _SWSG-BASE-U @ 1- + C@ [CHAR] - =
        ELSE 0 THEN
    WHILE
        -1 _SWSG-BASE-U +!
    REPEAT
    _SWSG-BASE-U @ 0= IF
        S" post" _SWSG-BASE SWAP DUP _SWSG-BASE-U ! MOVE
    THEN ;

VARIABLE _SWSU-RT
: _SWSG-USED?  ( slug-a slug-u rt -- flag )
    _SWSU-RT !
    _SWSU-RT @ _SWR-POST-N 0 ?DO
        2DUP I _SWSU-RT @ _SWR-POST-NTH _SWP-SLUG$ STR-STR= IF
            2DROP -1 UNLOOP EXIT
        THEN
    LOOP
    2DROP 0 ;

: _SWSG-CANDIDATE  ( n -- a u )
    DUP 1 = IF DROP _SWSG-BASE _SWSG-BASE-U @ EXIT THEN
    NUM>STR                                         ( na nu )
    _SWSG-BASE-U @ _SWSG-LIM @ OVER - 1- MIN 1 MAX  ( na nu keep )
    >R _SWSG-BASE _SWSG-TRY R@ MOVE
    [CHAR] - _SWSG-TRY R@ + C!
    R> 1+ >R                                        ( na nu  R: pos )
    TUCK _SWSG-TRY R@ + SWAP MOVE
    R> + _SWSG-TRY SWAP ;

\ Make a unique slug for TITLE under RT (respecting site's name limit).
: _SWSG-UNIQUE  ( title-a title-u rt -- slug-a slug-u )
    >R
    R@ _SWR-SITE + @ PLACE-NAME-LIMIT 5 - _SW-SLUG-CAP MIN 8 MAX
    _SWSG-BUILD-BASE
    1 BEGIN
        DUP _SWSG-CANDIDATE 2DUP R@ _SWSG-USED?
    WHILE
        2DROP 1+
    REPEAT
    ROT DROP R> DROP ;

\ ---------------------------------------------------------------------
\  Origin and URL building
\ ---------------------------------------------------------------------

CREATE _SWO-BUF 320 ALLOT
VARIABLE _SWO-U

: _SWO-RESET  ( -- ) 0 _SWO-U ! ;
: _SWO+  ( a u -- )
    320 _SWO-U @ - MIN 0 MAX
    TUCK _SWO-BUF _SWO-U @ + SWAP MOVE _SWO-U +! ;

\ Write "http://<authority>" if listener is open, else empty.
: _SW-ORIGIN+  ( rt -- )
    _SWR-LISTENER + @ HLSN-AUTHORITY$
    DUP IF S" http://" _SWO+ _SWO+ ELSE 2DROP THEN ;

: _SW-HOME-URL$  ( rt -- a u )
    _SWO-RESET _SW-ORIGIN+ S" /" _SWO+ _SWO-BUF _SWO-U @ ;

: _SW-FEED-XML-URL$  ( rt -- a u )
    _SWO-RESET _SW-ORIGIN+ S" /feed.xml" _SWO+ _SWO-BUF _SWO-U @ ;

: _SW-FEED-JSON-URL$  ( rt -- a u )
    _SWO-RESET _SW-ORIGIN+ S" /feed.json" _SWO+ _SWO-BUF _SWO-U @ ;

: _SW-POST-URL$  ( slug-a slug-u rt -- a u )
    _SWO-RESET _SW-ORIGIN+ S" /posts/" _SWO+ _SWO+ S" .html" _SWO+
    _SWO-BUF _SWO-U @ ;

: _SW-POST-PATH$  ( slug-a slug-u -- a u )
    _SWO-RESET S" /posts/" _SWO+ _SWO+ S" .html" _SWO+
    _SWO-BUF _SWO-U @ ;

\ Origin-independent URNs for Atom & JSON Feed identifiers.
CREATE _SWU-BUF 96 ALLOT
CREATE _SWU-HEX SHA3-256-HEX-LEN ALLOT
VARIABLE _SWU-U

: _SW-SITE-URN$  ( rt -- a u )
    0 _SWU-U !
    S" urn:akashic:site:" _SWU-BUF SWAP DUP _SWU-U ! MOVE
    _SWR-SITE-ID + _SWU-HEX SHA3-256->HEX DROP
    _SWU-HEX _SWU-BUF _SWU-U @ + SHA3-256-HEX-LEN MOVE
    SHA3-256-HEX-LEN _SWU-U +!
    _SWU-BUF _SWU-U @ ;

: _SW-POST-URN$  ( resource -- a u )
    0 _SWU-U !
    S" urn:akashic:post:" _SWU-BUF SWAP DUP _SWU-U ! MOVE
    _SWU-HEX SHA3-256->HEX DROP
    _SWU-HEX _SWU-BUF _SWU-U @ + SHA3-256-HEX-LEN MOVE
    SHA3-256-HEX-LEN _SWU-U +!
    _SWU-BUF _SWU-U @ ;

\ ---------------------------------------------------------------------
\  Default templates and growable {{ name }} expander
\ ---------------------------------------------------------------------

: _SW-DEFAULT-POST-TPL  ( b -- )
    >R
    S" <!DOCTYPE html>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <html lang=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" en" R@ _SWB-PUT 34 R@ _SWB-PUTC [CHAR] > R@ _SWB-PUTC 10 R@ _SWB-PUTC
    S" <head>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <meta charset=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" utf-8" R@ _SWB-PUT 34 R@ _SWB-PUTC [CHAR] > R@ _SWB-PUTC 10 R@ _SWB-PUTC
    S" <title>{{title}} - {{site_title}}</title>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <link rel=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" stylesheet" R@ _SWB-PUT 34 R@ _SWB-PUTC
        S"  href=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" {{root}}style.css" R@ _SWB-PUT 34 R@ _SWB-PUTC [CHAR] > R@ _SWB-PUTC 10 R@ _SWB-PUTC
    S" <link rel=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" alternate" R@ _SWB-PUT 34 R@ _SWB-PUTC
        S"  type=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" application/atom+xml" R@ _SWB-PUT 34 R@ _SWB-PUTC
        S"  href=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" {{root}}feed.xml" R@ _SWB-PUT 34 R@ _SWB-PUTC [CHAR] > R@ _SWB-PUTC 10 R@ _SWB-PUTC
    S" <link rel=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" alternate" R@ _SWB-PUT 34 R@ _SWB-PUTC
        S"  type=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" application/feed+json" R@ _SWB-PUT 34 R@ _SWB-PUTC
        S"  href=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" {{root}}feed.json" R@ _SWB-PUT 34 R@ _SWB-PUTC [CHAR] > R@ _SWB-PUTC 10 R@ _SWB-PUTC
    S" </head>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <body>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <header>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <p class=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" site" R@ _SWB-PUT 34 R@ _SWB-PUTC [CHAR] > R@ _SWB-PUTC
    S" <a href=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" {{root}}index.html" R@ _SWB-PUT 34 R@ _SWB-PUTC S" >Posts</a> · " R@ _SWB-PUT
    S" <a href=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" {{root}}about.html" R@ _SWB-PUT 34 R@ _SWB-PUTC S" >About</a></p>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" </header>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <main>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <article>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <h1>{{title}}</h1>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <p class=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" date" R@ _SWB-PUT 34 R@ _SWB-PUTC S" ><time datetime=" R@ _SWB-PUT
        34 R@ _SWB-PUTC S" {{datetime}}" R@ _SWB-PUT 34 R@ _SWB-PUTC S" >{{date}}</time></p>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" {{body}}" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" </article>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" </main>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" </body>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" </html>" R@ _SWB-PUT 10 R> _SWB-PUTC ;

: _SW-DEFAULT-INDEX-TPL  ( b -- )
    >R
    S" <!DOCTYPE html>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <html lang=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" en" R@ _SWB-PUT 34 R@ _SWB-PUTC [CHAR] > R@ _SWB-PUTC 10 R@ _SWB-PUTC
    S" <head>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <meta charset=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" utf-8" R@ _SWB-PUT 34 R@ _SWB-PUTC [CHAR] > R@ _SWB-PUTC 10 R@ _SWB-PUTC
    S" <title>{{site_title}}</title>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <link rel=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" stylesheet" R@ _SWB-PUT 34 R@ _SWB-PUTC
        S"  href=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" style.css" R@ _SWB-PUT 34 R@ _SWB-PUTC [CHAR] > R@ _SWB-PUTC 10 R@ _SWB-PUTC
    S" <link rel=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" alternate" R@ _SWB-PUT 34 R@ _SWB-PUTC
        S"  type=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" application/atom+xml" R@ _SWB-PUT 34 R@ _SWB-PUTC
        S"  href=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" {{feed_xml}}" R@ _SWB-PUT 34 R@ _SWB-PUTC [CHAR] > R@ _SWB-PUTC 10 R@ _SWB-PUTC
    S" <link rel=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" alternate" R@ _SWB-PUT 34 R@ _SWB-PUTC
        S"  type=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" application/feed+json" R@ _SWB-PUT 34 R@ _SWB-PUTC
        S"  href=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" {{feed_json}}" R@ _SWB-PUT 34 R@ _SWB-PUTC [CHAR] > R@ _SWB-PUTC 10 R@ _SWB-PUTC
    S" </head>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <body>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <header>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <p class=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" site" R@ _SWB-PUT 34 R@ _SWB-PUTC [CHAR] > R@ _SWB-PUTC
    S" <a href=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" index.html" R@ _SWB-PUT 34 R@ _SWB-PUTC S" >Posts</a> · " R@ _SWB-PUT
    S" <a href=" R@ _SWB-PUT 34 R@ _SWB-PUTC S" about.html" R@ _SWB-PUT 34 R@ _SWB-PUTC S" >About</a></p>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" </header>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <main>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" <h1>{{site_title}}</h1>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" {{posts}}" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" </main>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" </body>" R@ _SWB-PUT 10 R@ _SWB-PUTC
    S" </html>" R@ _SWB-PUT 10 R> _SWB-PUTC ;

\ Template expansion context (borrowed spans during a single expand).
VARIABLE _SWT-TITLE-A   VARIABLE _SWT-TITLE-U
VARIABLE _SWT-STITLE-A  VARIABLE _SWT-STITLE-U
VARIABLE _SWT-DATE-A    VARIABLE _SWT-DATE-U
VARIABLE _SWT-DT-A      VARIABLE _SWT-DT-U
VARIABLE _SWT-BODY-A    VARIABLE _SWT-BODY-U
VARIABLE _SWT-POSTS-A   VARIABLE _SWT-POSTS-U
VARIABLE _SWT-OUT

VARIABLE _SWTF-C
: _SWT-FIND2  ( a u c -- off | -1 )
    _SWTF-C !
    DUP 2 < IF 2DROP -1 EXIT THEN
    1- 0 ?DO
        DUP I + C@ _SWTF-C @ = OVER I + 1+ C@ _SWTF-C @ = AND IF
            DROP I UNLOOP EXIT
        THEN
    LOOP
    DROP -1 ;

: _SWT-SUBST  ( name-a name-u -- )
    STR-TRIM
    2DUP S" title" STR-STR= IF 2DROP _SWT-TITLE-A @ _SWT-TITLE-U @ _SWT-OUT @ _SWB-HTML EXIT THEN
    2DUP S" site_title" STR-STR= IF 2DROP _SWT-STITLE-A @ _SWT-STITLE-U @ _SWT-OUT @ _SWB-HTML EXIT THEN
    2DUP S" date" STR-STR= IF 2DROP _SWT-DATE-A @ _SWT-DATE-U @ _SWT-OUT @ _SWB-HTML EXIT THEN
    2DUP S" datetime" STR-STR= IF 2DROP _SWT-DT-A @ _SWT-DT-U @ _SWT-OUT @ _SWB-HTML EXIT THEN
    2DUP S" body" STR-STR= IF 2DROP _SWT-BODY-A @ _SWT-BODY-U @ _SWT-OUT @ _SWB-PUT EXIT THEN
    2DUP S" posts" STR-STR= IF 2DROP _SWT-POSTS-A @ _SWT-POSTS-U @ _SWT-OUT @ _SWB-PUT EXIT THEN
    2DUP S" root" STR-STR= IF 2DROP S" ../" _SWT-OUT @ _SWB-PUT EXIT THEN
    2DUP S" feed_xml" STR-STR= IF 2DROP S" feed.xml" _SWT-OUT @ _SWB-PUT EXIT THEN
    2DUP S" feed_json" STR-STR= IF 2DROP S" feed.json" _SWT-OUT @ _SWB-PUT EXIT THEN
    2DROP ;

: _SWT-EXPAND  ( tpl-a tpl-u out-b -- )
    _SWT-OUT !
    BEGIN DUP 0> WHILE
        2DUP 123 _SWT-FIND2
        DUP 0< IF
            DROP _SWT-OUT @ _SWB-PUT 0 0
        ELSE
            >R
            OVER R@ _SWT-OUT @ _SWB-PUT
            R> 2 + /STRING
            2DUP 125 _SWT-FIND2
            DUP 0< IF
                DROP
                S" {{" _SWT-OUT @ _SWB-PUT
                _SWT-OUT @ _SWB-PUT 0 0
            ELSE
                >R
                OVER R@ _SWT-SUBST
                R> 2 + /STRING
            THEN
        THEN
    REPEAT
    2DROP ;

\ Load template PATH from templates place into TPL-B, or run FALLBACK-XT.
( kind: swt-fallback xt( b -- ) )
VARIABLE _SWTL-FB  ( holds: swt-fallback )
VARIABLE _SWTL-B
: _SWT-FETCH  ( path-a path-u fallback-xt: swt-fallback tpl-b rt -- )
    >R _SWTL-B ! _SWTL-FB !
    _SWTL-B @ _SWB-RESET
    R> _SWR-TPL + @ DUP IF
        _SW-READ-FILE 0= IF
            DUP IF
                2DUP UTF8-VALID? IF
                    OVER >R _SWTL-B @ _SWB-PUT R> FREE EXIT
                THEN
            THEN
            DROP DUP IF FREE ELSE DROP THEN
        ELSE
            2DROP
        THEN
    ELSE
        DROP 2DROP
    THEN
    _SWTL-B @ _SWTL-FB @ EXECUTE ;

\ ---------------------------------------------------------------------
\  Index list HTML rendering
\ ---------------------------------------------------------------------

VARIABLE _SWPL-OUT
VARIABLE _SWPL-RT
VARIABLE _SWPL-P

: _SW-BUILD-POST-LIST  ( out-b rt -- )
    _SWPL-RT ! _SWPL-OUT !
    _SWPL-OUT @ _SWB-RESET
    _SWPL-RT @ _SWR-POST-N 0 ?DO
        I _SWPL-RT @ _SWR-POST-NTH _SWPL-P !
        S" <article>" _SWPL-OUT @ _SWB-PUT 10 _SWPL-OUT @ _SWB-PUTC
        S" <h2><a href=" _SWPL-OUT @ _SWB-PUT 34 _SWPL-OUT @ _SWB-PUTC
        S" posts/" _SWPL-OUT @ _SWB-PUT
        _SWPL-P @ _SWP-SLUG$ _SWPL-OUT @ _SWB-HTML
        S" .html" _SWPL-OUT @ _SWB-PUT 34 _SWPL-OUT @ _SWB-PUTC
        [CHAR] > _SWPL-OUT @ _SWB-PUTC
        _SWPL-P @ _SWP-TITLE$ _SWPL-OUT @ _SWB-HTML
        S" </a></h2>" _SWPL-OUT @ _SWB-PUT 10 _SWPL-OUT @ _SWB-PUTC
        S" <p class=" _SWPL-OUT @ _SWB-PUT 34 _SWPL-OUT @ _SWB-PUTC
        S" date" _SWPL-OUT @ _SWB-PUT 34 _SWPL-OUT @ _SWB-PUTC
        S" ><time datetime=" _SWPL-OUT @ _SWB-PUT 34 _SWPL-OUT @ _SWB-PUTC
        _SWPL-P @ _SWP-PUB$ _SWPL-OUT @ _SWB-HTML
        34 _SWPL-OUT @ _SWB-PUTC [CHAR] > _SWPL-OUT @ _SWB-PUTC
        _SWPL-P @ _SWP-PUB$ 10 MIN _SWPL-OUT @ _SWB-HTML
        S" </time></p>" _SWPL-OUT @ _SWB-PUT 10 _SWPL-OUT @ _SWB-PUTC
        _SWPL-P @ _SWP-SUM$ DUP IF
            S" <p>" _SWPL-OUT @ _SWB-PUT
            _SWPL-OUT @ _SWB-HTML
            S" </p>" _SWPL-OUT @ _SWB-PUT 10 _SWPL-OUT @ _SWB-PUTC
        ELSE
            2DROP
        THEN
        S" </article>" _SWPL-OUT @ _SWB-PUT 10 _SWPL-OUT @ _SWB-PUTC
    LOOP ;

\ ---------------------------------------------------------------------
\  Atom (feed.xml) and JSON Feed 1.1 (feed.json) generation
\ ---------------------------------------------------------------------

VARIABLE _SWFA-RT
VARIABLE _SWFA-FEED
VARIABLE _SWFA-ENT
VARIABLE _SWFA-P
VARIABLE _SWFA-BUF
VARIABLE _SWFA-LEN

: _SW-LATEST-UPDATED$  ( rt -- a u )
    DUP _SWR-POST-N 0= IF DROP S" 1970-01-01T00:00:00Z" EXIT THEN
    0 OVER _SWR-POST-NTH _SWP-UPD$
    2 PICK _SWR-POST-N 1 ?DO
        I 3 PICK _SWR-POST-NTH _SWP-UPD$
        2OVER 2OVER COMPARE 0< IF
            2SWAP 2DROP
        ELSE
            2DROP
        THEN
    LOOP
    ROT DROP ;

: _SW-ATOM-BUILD  ( rt -- feed status )
    _SWFA-RT !
    CARENA-HEAP-FREE 2 / CARENA-CHUNK MAX CARENA-CHUNK
        _SWFA-RT @ _SWR-CARENA + CARENA-INIT
    _SWFA-RT @ _SWR-CARENA + ATOM-FEED-NEW DUP IF EXIT THEN DROP
    _SWFA-FEED !
    _SWFA-RT @ _SW-SITE-URN$ _SWFA-FEED @ ATOM-FEED-ID! DUP IF 0 SWAP EXIT THEN DROP
    _SWFA-RT @ _SWR-TITLE$ ATOM-TEXT-TEXT _SWFA-FEED @ ATOM-FEED-TITLE!
        DUP IF 0 SWAP EXIT THEN DROP
    _SWFA-RT @ _SW-LATEST-UPDATED$ _SWFA-FEED @ ATOM-FEED-UPDATED!
        DUP IF 0 SWAP EXIT THEN DROP
    _SWFA-FEED @ ATOM-FEED-AUTHOR+ DUP IF NIP 0 SWAP EXIT THEN DROP
    S" Author" ROT ATOM-PERSON-NAME! DUP IF 0 SWAP EXIT THEN DROP
    \ Home alternate link.
    _SWFA-FEED @ ATOM-FEED-LINK+ DUP IF NIP 0 SWAP EXIT THEN DROP >R
    S" alternate" R@ ATOM-LINK-REL! DUP IF R> DROP 0 SWAP EXIT THEN DROP
    S" text/html" R@ ATOM-LINK-TYPE! DUP IF R> DROP 0 SWAP EXIT THEN DROP
    _SWFA-RT @ _SW-HOME-URL$ R> ATOM-LINK-HREF! DUP IF 0 SWAP EXIT THEN DROP
    \ Self link.
    _SWFA-FEED @ ATOM-FEED-LINK+ DUP IF NIP 0 SWAP EXIT THEN DROP >R
    S" self" R@ ATOM-LINK-REL! DUP IF R> DROP 0 SWAP EXIT THEN DROP
    S" application/atom+xml" R@ ATOM-LINK-TYPE! DUP IF R> DROP 0 SWAP EXIT THEN DROP
    _SWFA-RT @ _SW-FEED-XML-URL$ R> ATOM-LINK-HREF! DUP IF 0 SWAP EXIT THEN DROP
    \ Entries, newest first.
    _SWFA-RT @ _SWR-POST-N 0 ?DO
        I _SWFA-RT @ _SWR-POST-NTH _SWFA-P !
        _SWFA-FEED @ ATOM-FEED-ENTRY+ DUP IF NIP 0 SWAP UNLOOP EXIT THEN DROP
        _SWFA-ENT !
        _SWFA-P @ _SWP-RES + _SW-POST-URN$ _SWFA-ENT @ ATOM-ENTRY-ID!
            DUP IF 0 SWAP UNLOOP EXIT THEN DROP
        _SWFA-P @ _SWP-TITLE$ ATOM-TEXT-TEXT _SWFA-ENT @ ATOM-ENTRY-TITLE!
            DUP IF 0 SWAP UNLOOP EXIT THEN DROP
        _SWFA-P @ _SWP-UPD$ _SWFA-ENT @ ATOM-ENTRY-UPDATED!
            DUP IF 0 SWAP UNLOOP EXIT THEN DROP
        _SWFA-P @ _SWP-PUB$ _SWFA-ENT @ ATOM-ENTRY-PUBLISHED!
            DUP IF 0 SWAP UNLOOP EXIT THEN DROP
        _SWFA-P @ _SWP-SUM$ DUP IF
            ATOM-TEXT-TEXT _SWFA-ENT @ ATOM-ENTRY-SUMMARY!
            DUP IF 0 SWAP UNLOOP EXIT THEN DROP
        ELSE
            2DROP
        THEN
        _SWFA-P @ _SWP-BODY$ S" html" _SWFA-ENT @ ATOM-ENTRY-CONTENT!
            DUP IF 0 SWAP UNLOOP EXIT THEN DROP
        _SWFA-ENT @ ATOM-ENTRY-LINK+ DUP IF NIP 0 SWAP UNLOOP EXIT THEN DROP >R
        S" alternate" R@ ATOM-LINK-REL! DUP IF R> DROP 0 SWAP UNLOOP EXIT THEN DROP
        S" text/html" R@ ATOM-LINK-TYPE! DUP IF R> DROP 0 SWAP UNLOOP EXIT THEN DROP
        _SWFA-P @ _SWP-SLUG$ _SWFA-RT @ _SW-POST-URL$ R> ATOM-LINK-HREF!
            DUP IF 0 SWAP UNLOOP EXIT THEN DROP
    LOOP
    _SWFA-FEED @ SYN-S-OK ;

\ Build and encode Atom feed into a fresh heap buffer ( a u status ).
: _SW-ENCODE-ATOM  ( rt -- a u status )
    DUP _SW-ATOM-BUILD DUP IF
        >R 2DROP _SWFA-RT @ _SWR-CARENA + CARENA-FREE 0 0 R> EXIT
    THEN
    DROP _SWFA-FEED !
    _SWFA-FEED @ 0 0 ATOM-FEED-ENCODE
    DUP SYN-S-CAPACITY <> OVER SYN-S-OK <> AND IF
        NIP SWAP _SWR-CARENA + CARENA-FREE 0 0 ROT EXIT
    THEN
    DROP _SWFA-LEN !
    _SWFA-LEN @ 1 MAX ALLOCATE IF
        DROP _SWR-CARENA + CARENA-FREE 0 0 SYN-S-CAPACITY EXIT
    THEN
    _SWFA-BUF !
    _SWFA-FEED @ _SWFA-BUF @ _SWFA-LEN @ ATOM-FEED-ENCODE
    ROT _SWR-CARENA + CARENA-FREE
    DUP IF
        NIP _SWFA-BUF @ FREE 0 0 ROT EXIT
    THEN
    DROP _SWFA-BUF @ SWAP SYN-S-OK ;

: _SW-JSON-FEED-BUILD  ( rt -- feed status )
    _SWFA-RT !
    CARENA-HEAP-FREE 2 / CARENA-CHUNK MAX CARENA-CHUNK
        _SWFA-RT @ _SWR-CARENA + CARENA-INIT
    SYN-VERSION-JSON-FEED-1_1 _SWFA-RT @ _SWR-CARENA + JSON-FEED-NEW
        DUP IF EXIT THEN DROP
    _SWFA-FEED !
    _SWFA-RT @ _SWR-TITLE$ _SWFA-FEED @ SYN-FEED-TITLE!
        DUP IF 0 SWAP EXIT THEN DROP
    _SWFA-RT @ _SW-HOME-URL$ _SWFA-FEED @ SYN-FEED-HOME-URL!
        DUP IF 0 SWAP EXIT THEN DROP
    _SWFA-RT @ _SW-FEED-JSON-URL$ _SWFA-FEED @ SYN-FEED-FEED-URL!
        DUP IF 0 SWAP EXIT THEN DROP
    _SWFA-FEED @ SYN-FEED-AUTHOR+ DUP IF NIP 0 SWAP EXIT THEN DROP
    S" Author" ROT SYN-AUTHOR-NAME! DUP IF 0 SWAP EXIT THEN DROP
    _SWFA-RT @ _SWR-POST-N 0 ?DO
        I _SWFA-RT @ _SWR-POST-NTH _SWFA-P !
        _SWFA-FEED @ SYN-FEED-ENTRY+ DUP IF NIP 0 SWAP UNLOOP EXIT THEN DROP
        _SWFA-ENT !
        _SWFA-P @ _SWP-RES + _SW-POST-URN$ _SWFA-ENT @ SYN-ENTRY-ID!
            DUP IF 0 SWAP UNLOOP EXIT THEN DROP
        _SWFA-P @ _SWP-SLUG$ _SWFA-RT @ _SW-POST-URL$ _SWFA-ENT @ SYN-ENTRY-URL!
            DUP IF 0 SWAP UNLOOP EXIT THEN DROP
        _SWFA-P @ _SWP-TITLE$ _SWFA-ENT @ SYN-ENTRY-TITLE!
            DUP IF 0 SWAP UNLOOP EXIT THEN DROP
        _SWFA-P @ _SWP-SUM$ DUP IF
            _SWFA-ENT @ SYN-ENTRY-SUMMARY! DUP IF 0 SWAP UNLOOP EXIT THEN DROP
        ELSE
            2DROP
        THEN
        _SWFA-P @ _SWP-PUB$ _SWFA-ENT @ SYN-ENTRY-PUBLISHED!
            DUP IF 0 SWAP UNLOOP EXIT THEN DROP
        _SWFA-P @ _SWP-UPD$ _SWFA-ENT @ SYN-ENTRY-MODIFIED!
            DUP IF 0 SWAP UNLOOP EXIT THEN DROP
        _SWFA-P @ _SWP-BODY$ _SWFA-ENT @ SYN-ENTRY-CONTENT-HTML!
            DUP IF 0 SWAP UNLOOP EXIT THEN DROP
    LOOP
    _SWFA-FEED @ SYN-S-OK ;

\ Build and encode JSON Feed 1.1 into a fresh heap buffer ( a u status ).
: _SW-ENCODE-JFEED  ( rt -- a u status )
    DUP _SW-JSON-FEED-BUILD DUP IF
        >R 2DROP _SWFA-RT @ _SWR-CARENA + CARENA-FREE 0 0 R> EXIT
    THEN
    DROP _SWFA-FEED !
    _SWFA-FEED @ 0 0 JSON-FEED-ENCODE
    DUP SYN-S-CAPACITY <> OVER SYN-S-OK <> AND IF
        NIP SWAP _SWR-CARENA + CARENA-FREE 0 0 ROT EXIT
    THEN
    DROP _SWFA-LEN !
    _SWFA-LEN @ 1 MAX ALLOCATE IF
        DROP _SWR-CARENA + CARENA-FREE 0 0 SYN-S-CAPACITY EXIT
    THEN
    _SWFA-BUF !
    _SWFA-FEED @ _SWFA-BUF @ _SWFA-LEN @ JSON-FEED-ENCODE
    ROT _SWR-CARENA + CARENA-FREE
    DUP IF
        NIP _SWFA-BUF @ FREE 0 0 ROT EXIT
    THEN
    DROP _SWFA-BUF @ SWAP SYN-S-OK ;

\ ---------------------------------------------------------------------
\  Manifest JSON serialization and loading (/site-posts.json)
\ ---------------------------------------------------------------------

: _SW-MANIFEST-PATH$  ( -- a u ) S" /site-posts.json" ;

CREATE _SWM-HEX SHA3-256-HEX-LEN ALLOT
VARIABLE _SWM-RT
VARIABLE _SWM-P
VARIABLE _SWM-D

: _SWM-KV-RID  ( k-a k-u rid -- )
    _SWM-HEX SHA3-256->HEX DROP
    _SWM-HEX SHA3-256-HEX-LEN JSON-KV-STR ;

: _SWM-WRITE-BODY  ( -- )
    JSON-{
    S" version" 1 JSON-KV-NUM
    S" site_id" _SWM-RT @ _SWR-SITE-ID + _SWM-KV-RID
    S" posts" JSON-KEY: JSON-[
    _SWM-RT @ _SWR-POST-N 0 ?DO
        I _SWM-RT @ _SWR-POST-NTH _SWM-P !
        JSON-{
        S" resource" _SWM-P @ _SWP-RES + _SWM-KV-RID
        S" revision" _SWM-P @ _SWP-REV + @ JSON-KV-NUM
        S" digest" _SWM-P @ _SWP-DIG + _SWM-KV-RID
        S" key" _SWM-P @ _SWP-KEY + _SWM-KV-RID
        S" cid" _SWM-P @ _SWP-CID + SHA3-256-HEX-LEN JSON-KV-STR
        S" published" _SWM-P @ _SWP-PUB$ JSON-KV-STR
        S" updated" _SWM-P @ _SWP-UPD$ JSON-KV-STR
        S" slug" _SWM-P @ _SWP-SLUG$ JSON-KV-ESTR
        S" title" _SWM-P @ _SWP-TITLE$ JSON-KV-ESTR
        S" summary" _SWM-P @ _SWP-SUM$ JSON-KV-ESTR
        S" uri" _SWM-P @ _SWP-URI$ JSON-KV-ESTR
        S" body_html" _SWM-P @ _SWP-BODY$ JSON-KV-ESTR
        JSON-}
    LOOP
    JSON-]
    S" deliveries" JSON-KEY: JSON-[
    _SWM-RT @ _SWR-DL-N 0 ?DO
        I _SWM-RT @ _SWR-DL-NTH _SWM-D !
        JSON-{
        S" key" _SWM-D @ _SWDL-KEY + _SWM-KV-RID
        S" resource" _SWM-D @ _SWDL-RES + _SWM-KV-RID
        S" revision" _SWM-D @ _SWDL-REV + @ JSON-KV-NUM
        S" digest" _SWM-D @ _SWDL-DIG + _SWM-KV-RID
        S" cid" _SWM-D @ _SWDL-CID + SHA3-256-HEX-LEN JSON-KV-STR
        S" uri" _SWM-D @ _SWDL-URI$ JSON-KV-ESTR
        JSON-}
    LOOP
    JSON-]
    JSON-} ;

VARIABLE _SWME-BUF
VARIABLE _SWME-LEN

: _SWM-ENCODE-IN  ( -- a u ok? )
    JSON-BUILD-RESET 0 0 JSON-SET-OUTPUT _SWM-WRITE-BODY
    JSON-OUTPUT-NEED _SWME-LEN !
    _SWME-LEN @ 1 MAX ALLOCATE IF
        DROP JSON-BUILD-RESET 0 0 0 EXIT
    THEN
    _SWME-BUF !
    JSON-BUILD-RESET _SWME-BUF @ _SWME-LEN @ JSON-SET-OUTPUT _SWM-WRITE-BODY
    JSON-OUTPUT-OK? 0= IF
        _SWME-BUF @ FREE JSON-BUILD-RESET 0 0 0 EXIT
    THEN
    JSON-OUTPUT-RESULT JSON-BUILD-RESET -1 ;

: _SW-ENCODE-MANIFEST  ( rt -- a u ok? )
    _SWM-RT !
    ['] _SWM-ENCODE-IN JSON-WITH-BUILDER ;

\ JSON manifest parser helpers.
\ Unescape a JSON string value into a freshly allocated heap string.
: _SWJ-UNESC-HEAP  ( val-a val-u -- a u ok? )
    2DUP JSON-STRING? 0= IF 2DROP 0 0 0 EXIT THEN
    JSON-GET-STRING
    DUP 0= IF 2DROP 0 0 -1 EXIT THEN
    DUP ALLOCATE IF DROP 2DROP 0 0 0 EXIT THEN >R
    2DUP R@ OVER JSON-UNESCAPE-CHECKED IF
        DROP R> FREE 2DROP 0 0 0 EXIT
    THEN
    NIP NIP R> SWAP -1 ;

: _SWJ-STR-FIELD  ( obj-a obj-u k-a k-u -- a u ok? )
    JSON-FIELD IF 2DROP DROP 0 0 0 EXIT THEN
    0= IF 2DROP 0 0 0 EXIT THEN
    _SWJ-UNESC-HEAP ;

: _SWJ-RID-FIELD  ( obj-a obj-u k-a k-u dest -- ok? )
    >R JSON-FIELD IF 2DROP DROP R> DROP 0 EXIT THEN
    0= IF 2DROP R> DROP 0 EXIT THEN
    2DUP JSON-STRING? 0= IF 2DROP R> DROP 0 EXIT THEN
    JSON-GET-STRING R> XVER-DIGEST@ ;

: _SWJ-NUM-FIELD  ( obj-a obj-u k-a k-u -- n ok? )
    JSON-FIELD IF 2DROP DROP 0 0 EXIT THEN
    0= IF 2DROP 0 0 EXIT THEN
    2DUP JSON-NUMBER? 0= IF 2DROP 0 0 EXIT THEN
    JSON-CLEAR-ERR JSON-GET-NUMBER JSON-OK? ;

: _SWJ-FIXED-STR  ( obj-a obj-u k-a k-u dest cap -- len ok? )
    >R >R JSON-FIELD IF 2DROP DROP R> R> 2DROP 0 0 EXIT THEN
    0= IF 2DROP R> R> 2DROP 0 0 EXIT THEN
    2DUP JSON-STRING? 0= IF 2DROP R> R> 2DROP 0 0 EXIT THEN
    JSON-GET-STRING R> R> JSON-UNESCAPE-CHECKED IF DROP 0 0 EXIT THEN
    -1 ;

VARIABLE _SWJP-OA
VARIABLE _SWJP-OU
VARIABLE _SWJP-P

: _SW-PARSE-POST  ( obj-a obj-u rt -- ok? )
    >R _SWJP-OU ! _SWJP-OA !
    R@ _SWR-POSTS + _SWP-SIZE RTAB-RESERVE IF R> DROP 0 EXIT THEN
    R@ _SWR-POST-N R> _SWR-POSTS + _SWP-SIZE RTAB-INSERT _SWJP-P !
    _SWJP-P @ _SWP-SIZE 0 FILL
    _SWJP-OA @ _SWJP-OU @ S" resource" _SWJP-P @ _SWP-RES + _SWJ-RID-FIELD 0= IF 0 EXIT THEN
    _SWJP-OA @ _SWJP-OU @ S" revision" _SWJ-NUM-FIELD 0= IF DROP 0 EXIT THEN
        _SWJP-P @ _SWP-REV + !
    _SWJP-OA @ _SWJP-OU @ S" digest" _SWJP-P @ _SWP-DIG + _SWJ-RID-FIELD 0= IF 0 EXIT THEN
    _SWJP-OA @ _SWJP-OU @ S" key" _SWJP-P @ _SWP-KEY + _SWJ-RID-FIELD 0= IF 0 EXIT THEN
    _SWJP-OA @ _SWJP-OU @ S" cid" _SWJP-P @ _SWP-CID + SHA3-256-HEX-LEN _SWJ-FIXED-STR
        0= IF DROP 0 EXIT THEN SHA3-256-HEX-LEN <> IF 0 EXIT THEN
    _SWJP-OA @ _SWJP-OU @ S" published" _SWJP-P @ _SWP-PUB + _SW-TIME-CAP _SWJ-FIXED-STR
        0= IF DROP 0 EXIT THEN _SWJP-P @ _SWP-PUB-U + !
    _SWJP-OA @ _SWJP-OU @ S" updated" _SWJP-P @ _SWP-UPD + _SW-TIME-CAP _SWJ-FIXED-STR
        0= IF DROP 0 EXIT THEN _SWJP-P @ _SWP-UPD-U + !
    _SWJP-OA @ _SWJP-OU @ S" slug" _SWJ-STR-FIELD 0= IF 2DROP 0 EXIT THEN
        _SWJP-P @ _SWP-SLUG-U + ! _SWJP-P @ _SWP-SLUG-A + !
    _SWJP-OA @ _SWJP-OU @ S" title" _SWJ-STR-FIELD 0= IF 2DROP 0 EXIT THEN
        _SWJP-P @ _SWP-TITLE-U + ! _SWJP-P @ _SWP-TITLE-A + !
    _SWJP-OA @ _SWJP-OU @ S" summary" _SWJ-STR-FIELD 0= IF 2DROP 0 EXIT THEN
        _SWJP-P @ _SWP-SUM-U + ! _SWJP-P @ _SWP-SUM-A + !
    _SWJP-OA @ _SWJP-OU @ S" uri" _SWJ-STR-FIELD 0= IF 2DROP 0 EXIT THEN
        _SWJP-P @ _SWP-URI-U + ! _SWJP-P @ _SWP-URI-A + !
    _SWJP-OA @ _SWJP-OU @ S" body_html" _SWJ-STR-FIELD 0= IF 2DROP 0 EXIT THEN
        _SWJP-P @ _SWP-BODY-U + ! _SWJP-P @ _SWP-BODY-A + !
    -1 ;

: _SW-PARSE-DELIV  ( obj-a obj-u rt -- ok? )
    >R _SWJP-OU ! _SWJP-OA !
    R@ _SWR-DELIVS + _SWDL-SIZE RTAB-RESERVE IF R> DROP 0 EXIT THEN
    R@ _SWR-DL-N R> _SWR-DELIVS + _SWDL-SIZE RTAB-INSERT _SWJP-P !
    _SWJP-P @ _SWDL-SIZE 0 FILL
    _SWJP-OA @ _SWJP-OU @ S" key" _SWJP-P @ _SWDL-KEY + _SWJ-RID-FIELD 0= IF 0 EXIT THEN
    _SWJP-OA @ _SWJP-OU @ S" resource" _SWJP-P @ _SWDL-RES + _SWJ-RID-FIELD 0= IF 0 EXIT THEN
    _SWJP-OA @ _SWJP-OU @ S" revision" _SWJ-NUM-FIELD 0= IF DROP 0 EXIT THEN
        _SWJP-P @ _SWDL-REV + !
    _SWJP-OA @ _SWJP-OU @ S" digest" _SWJP-P @ _SWDL-DIG + _SWJ-RID-FIELD 0= IF 0 EXIT THEN
    _SWJP-OA @ _SWJP-OU @ S" cid" _SWJP-P @ _SWDL-CID + SHA3-256-HEX-LEN _SWJ-FIXED-STR
        0= IF DROP 0 EXIT THEN SHA3-256-HEX-LEN <> IF 0 EXIT THEN
    _SWJP-OA @ _SWJP-OU @ S" uri" _SWJ-STR-FIELD 0= IF 2DROP 0 EXIT THEN
        _SWJP-P @ _SWDL-URI-U + ! _SWJP-P @ _SWDL-URI-A + !
    -1 ;

VARIABLE _SWJL-A
VARIABLE _SWJL-U
VARIABLE _SWJL-RT
VARIABLE _SWJL-CA
VARIABLE _SWJL-CU
VARIABLE _SWJL-N

: _SW-LOAD-MANIFEST  ( rt -- status )
    DUP _SWJL-RT !
    DUP _SWR-CLEAR-TABLES
    _SWR-HOME + @ DUP 0= IF DROP SPDEST-S-OK EXIT THEN
    >R _SW-MANIFEST-PATH$ R> _SW-READ-FILE
    DUP IF
        DUP VFS-E-NOENT = IF DROP 2DROP SPDEST-S-OK EXIT THEN
        DROP 2DROP SPDEST-S-STORE EXIT
    THEN
    DROP _SWJL-U ! _SWJL-A !
    _SWJL-U @ 0= IF
        _SWJL-A @ DUP IF FREE ELSE DROP THEN SPDEST-S-OK EXIT
    THEN
    _SWJL-A @ _SWJL-U @ JSON-VALID? 0= IF
        _SWJL-A @ FREE SPDEST-S-STORE EXIT
    THEN
    _SWJL-A @ _SWJL-U @ S" version" _SWJ-NUM-FIELD 0= IF
        DROP _SWJL-A @ FREE SPDEST-S-STORE EXIT
    THEN
    1 <> IF _SWJL-A @ FREE SPDEST-S-STORE EXIT THEN
    \ Adopt stored site_id so feed URNs stay stable across sessions.
    _SWJL-A @ _SWJL-U @ S" site_id" _SWJL-RT @ _SWR-SITE-ID + _SWJ-RID-FIELD DROP
    \ Parse posts array.
    _SWJL-A @ _SWJL-U @ S" posts" JSON-FIELD IF
        2DROP DROP _SWJL-A @ FREE _SWJL-RT @ _SWR-CLEAR-TABLES SPDEST-S-STORE EXIT
    THEN
    IF
        2DUP JSON-ARRAY? 0= IF
            2DROP _SWJL-A @ FREE _SWJL-RT @ _SWR-CLEAR-TABLES SPDEST-S-STORE EXIT
        THEN
        JSON-ENTER 2DUP _SWJL-CU ! _SWJL-CA !
        JSON-COUNT _SWJL-N !
        _SWJL-N @ 0 ?DO
            _SWJL-CA @ _SWJL-CU @ JSON-VALUE-SPAN
            _SWJL-RT @ _SW-PARSE-POST 0= IF
                _SWJL-A @ FREE _SWJL-RT @ _SWR-CLEAR-TABLES SPDEST-S-STORE UNLOOP EXIT
            THEN
            _SWJL-CA @ _SWJL-CU @ JSON-NEXT DROP _SWJL-CU ! _SWJL-CA !
        LOOP
    ELSE
        2DROP
    THEN
    \ Parse deliveries array.
    _SWJL-A @ _SWJL-U @ S" deliveries" JSON-FIELD IF
        2DROP DROP _SWJL-A @ FREE _SWJL-RT @ _SWR-CLEAR-TABLES SPDEST-S-STORE EXIT
    THEN
    IF
        2DUP JSON-ARRAY? 0= IF
            2DROP _SWJL-A @ FREE _SWJL-RT @ _SWR-CLEAR-TABLES SPDEST-S-STORE EXIT
        THEN
        JSON-ENTER 2DUP _SWJL-CU ! _SWJL-CA !
        JSON-COUNT _SWJL-N !
        _SWJL-N @ 0 ?DO
            _SWJL-CA @ _SWJL-CU @ JSON-VALUE-SPAN
            _SWJL-RT @ _SW-PARSE-DELIV 0= IF
                _SWJL-A @ FREE _SWJL-RT @ _SWR-CLEAR-TABLES SPDEST-S-STORE UNLOOP EXIT
            THEN
            _SWJL-CA @ _SWJL-CU @ JSON-NEXT DROP _SWJL-CU ! _SWJL-CA !
        LOOP
    ELSE
        2DROP
    THEN
    _SWJL-A @ FREE
    SPDEST-S-OK ;

\ ---------------------------------------------------------------------
\  Finding posts and deliveries
\ ---------------------------------------------------------------------

: _SW-FIND-POST  ( resource rt -- index | -1 )
    DUP _SWR-POST-N 0 ?DO
        OVER I 2 PICK _SWR-POST-NTH _SWP-RES + RID= IF
            2DROP I UNLOOP EXIT
        THEN
    LOOP
    2DROP -1 ;

: _SW-FIND-DELIV  ( key rt -- d | 0 )
    DUP _SWR-DL-N 0 ?DO
        OVER I 2 PICK _SWR-DL-NTH DUP _SWDL-KEY + ROT RID= IF
            NIP NIP UNLOOP EXIT
        THEN
        DROP
    LOOP
    2DROP 0 ;

\ Load delivery D into rt's finished-post fields.
: _SW-LOAD-FOUND  ( d rt -- status )
    >R
    DUP _SWDL-KEY + R@ _SWR-F-ATT + RID-COPY
    DUP _SWDL-RES + R@ _SWR-F-RES + RID-COPY
    DUP _SWDL-REV + @ R@ _SWR-F-REV + !
    DUP _SWDL-DIG + R@ _SWR-F-DIG + RID-COPY
    SPDEST-D-DELIVERED R@ _SWR-F-OUT + !
    DUP _SWDL-CID + R@ _SWR-F-CID + SHA3-256-HEX-LEN MOVE
    R@ _SWR-F-URI-A + R@ _SWR-F-URI-U + _SW-FREE$
    _SWDL-URI$ _SW-DUP$ 0= IF 2DROP R> DROP SPDEST-S-NOMEM EXIT THEN
    R@ _SWR-F-URI-U + ! R> _SWR-F-URI-A + !
    SPDEST-S-OK ;

\ Deterministic delivery key: SHA3-256(tag || resource || rev-le64 || digest).
CREATE _SWK-REV 8 ALLOT
: _SW-DELIVERY-KEY  ( resource revision digest dest -- )
    >R
    SHA3-256-BEGIN
    S" akashic.streams.site.delivery" SHA3-256-ADD
    ROT RID-SIZE SHA3-256-ADD
    SWAP _SWK-REV ! _SWK-REV 8 SHA3-256-ADD
    RID-SIZE SHA3-256-ADD
    R> SHA3-256-END ;

\ ---------------------------------------------------------------------
\  Publishing one exact version
\ ---------------------------------------------------------------------

CREATE _SWPB-DIG   SHA3-256-LEN ALLOT
CREATE _SWPB-KEY   RID-SIZE ALLOT
CREATE _SWPB-CID   SHA3-256-LEN ALLOT
CREATE _SWPB-CIDH  SHA3-256-HEX-LEN ALLOT
CREATE _SWPB-DT    _SW-TIME-CAP ALLOT
VARIABLE _SWPB-DT-U
CREATE _SWPB-DATE  16 ALLOT
VARIABLE _SWPB-DATE-U

CREATE _SWPB-TITLE-B _SWB-SIZE ALLOT
CREATE _SWPB-SUM-B   _SWB-SIZE ALLOT
CREATE _SWPB-BODY-B  _SWB-SIZE ALLOT
CREATE _SWPB-TPL-B   _SWB-SIZE ALLOT
CREATE _SWPB-HTML-B  _SWB-SIZE ALLOT
CREATE _SWPB-LIST-B  _SWB-SIZE ALLOT
CREATE _SWPB-IDX-B   _SWB-SIZE ALLOT

VARIABLE _SWPB-RT
VARIABLE _SWPB-TA
VARIABLE _SWPB-TU
VARIABLE _SWPB-RES
VARIABLE _SWPB-REV
VARIABLE _SWPB-DIG-ARG
VARIABLE _SWPB-NOW
VARIABLE _SWPB-ATOM-A  VARIABLE _SWPB-ATOM-U
VARIABLE _SWPB-JF-A    VARIABLE _SWPB-JF-U
VARIABLE _SWPB-MAN-A   VARIABLE _SWPB-MAN-U
VARIABLE _SWPB-SLUG-A  VARIABLE _SWPB-SLUG-U
VARIABLE _SWPB-URI-A   VARIABLE _SWPB-URI-U
VARIABLE _SWPB-P
VARIABLE _SWPB-D

: _SWPB-INIT-BUFS  ( -- )
    _SWPB-TITLE-B _SWB-INIT _SWPB-SUM-B _SWB-INIT _SWPB-BODY-B _SWB-INIT
    _SWPB-TPL-B _SWB-INIT _SWPB-HTML-B _SWB-INIT _SWPB-LIST-B _SWB-INIT
    _SWPB-IDX-B _SWB-INIT
    0 _SWPB-ATOM-A ! 0 _SWPB-ATOM-U !
    0 _SWPB-JF-A ! 0 _SWPB-JF-U !
    0 _SWPB-MAN-A ! 0 _SWPB-MAN-U !
    0 _SWPB-SLUG-A ! 0 _SWPB-SLUG-U !
    0 _SWPB-URI-A ! 0 _SWPB-URI-U ! ;

: _SWPB-FREE-BUFS  ( -- )
    _SWPB-TITLE-B _SWB-FREE _SWPB-SUM-B _SWB-FREE _SWPB-BODY-B _SWB-FREE
    _SWPB-TPL-B _SWB-FREE _SWPB-HTML-B _SWB-FREE _SWPB-LIST-B _SWB-FREE
    _SWPB-IDX-B _SWB-FREE
    _SWPB-ATOM-A @ DUP IF FREE ELSE DROP THEN 0 _SWPB-ATOM-A !
    _SWPB-JF-A @ DUP IF FREE ELSE DROP THEN 0 _SWPB-JF-A !
    _SWPB-MAN-A @ DUP IF FREE ELSE DROP THEN 0 _SWPB-MAN-A !
    _SWPB-SLUG-A _SWPB-SLUG-U _SW-FREE$
    _SWPB-URI-A _SWPB-URI-U _SW-FREE$ ;

: _SWPB-FORMAT-TIME  ( now-ms -- )
    DUP 0> IF
        1000 /
        DUP _SWPB-DT _SW-TIME-CAP DT-RFC3339-UTC-S IF
            DROP DROP S" 1970-01-01T00:00:00Z" _SWPB-DT SWAP DUP _SWPB-DT-U ! MOVE
            S" 1970-01-01" _SWPB-DATE SWAP DUP _SWPB-DATE-U ! MOVE
            EXIT
        THEN
        _SWPB-DT-U !
        _SWPB-DATE 16 DT-DATE-S IF
            DROP S" 1970-01-01" _SWPB-DATE SWAP DUP _SWPB-DATE-U ! MOVE
            EXIT
        THEN
        _SWPB-DATE-U !
    ELSE
        DROP
        S" 1970-01-01T00:00:00Z" _SWPB-DT SWAP DUP _SWPB-DT-U ! MOVE
        S" 1970-01-01" _SWPB-DATE SWAP DUP _SWPB-DATE-U ! MOVE
    THEN ;

: _SWPB-TIME-MS  ( rt -- ms )
    DUP _SWR-CLOCK-XT + @ DUP IF
        SWAP _SWR-CLOCK-CTX + @ SWAP EXECUTE
        IF DROP 0 THEN
    ELSE
        2DROP 0
    THEN ;

: _SWPB-RENDER-POST-HTML  ( -- ok? )
    S" /post.html" ['] _SW-DEFAULT-POST-TPL _SWPB-TPL-B _SWPB-RT @ _SWT-FETCH
    _SWPB-TPL-B _SWB-OK? 0= IF 0 EXIT THEN
    _SWPB-TITLE-B _SWB-TEXT$ _SWT-TITLE-U ! _SWT-TITLE-A !
    _SWPB-RT @ _SWR-TITLE$ _SWT-STITLE-U ! _SWT-STITLE-A !
    _SWPB-DATE _SWPB-DATE-U @ _SWT-DATE-U ! _SWT-DATE-A !
    _SWPB-DT _SWPB-DT-U @ _SWT-DT-U ! _SWT-DT-A !
    _SWPB-BODY-B _SWB-TEXT$ _SWT-BODY-U ! _SWT-BODY-A !
    0 _SWT-POSTS-A ! 0 _SWT-POSTS-U !
    _SWPB-TPL-B _SWB-TEXT$ _SWPB-HTML-B _SWT-EXPAND
    _SWPB-HTML-B _SWB-OK? ;

: _SWPB-RENDER-INDEX-HTML  ( -- ok? )
    _SWPB-LIST-B _SWPB-RT @ _SW-BUILD-POST-LIST
    _SWPB-LIST-B _SWB-OK? 0= IF 0 EXIT THEN
    S" /index.html" ['] _SW-DEFAULT-INDEX-TPL _SWPB-TPL-B _SWPB-RT @ _SWT-FETCH
    _SWPB-TPL-B _SWB-OK? 0= IF 0 EXIT THEN
    _SWPB-RT @ _SWR-TITLE$ 2DUP _SWT-TITLE-U ! _SWT-TITLE-A !
        _SWT-STITLE-U ! _SWT-STITLE-A !
    _SWPB-DATE _SWPB-DATE-U @ _SWT-DATE-U ! _SWT-DATE-A !
    _SWPB-DT _SWPB-DT-U @ _SWT-DT-U ! _SWT-DT-A !
    0 _SWT-BODY-A ! 0 _SWT-BODY-U !
    _SWPB-LIST-B _SWB-TEXT$ _SWT-POSTS-U ! _SWT-POSTS-A !
    _SWPB-TPL-B _SWB-TEXT$ _SWPB-IDX-B _SWT-EXPAND
    _SWPB-IDX-B _SWB-OK? ;

\ Insert or update the post record in rt's posts table, and add delivery record.
: _SWPB-UPDATE-TABLES  ( -- ok? )
    _SWPB-RES @ _SWPB-RT @ _SW-FIND-POST
    DUP 0< IF
        DROP
        _SWPB-RT @ _SWR-POSTS + _SWP-SIZE RTAB-RESERVE IF 0 EXIT THEN
        \ Insert at index 0 so newest posts come first.
        0 _SWPB-RT @ _SWR-POSTS + _SWP-SIZE RTAB-INSERT _SWPB-P !
        _SWPB-P @ _SWP-SIZE 0 FILL
        _SWPB-RES @ _SWPB-P @ _SWP-RES + RID-COPY
        _SWPB-DT _SWPB-P @ _SWP-PUB + _SWPB-DT-U @ MOVE
        _SWPB-DT-U @ _SWPB-P @ _SWP-PUB-U + !
        _SWPB-SLUG-A @ _SWPB-SLUG-U @ _SW-DUP$ 0= IF 2DROP 0 EXIT THEN
        _SWPB-P @ _SWP-SLUG-U + ! _SWPB-P @ _SWP-SLUG-A + !
    ELSE
        _SWPB-RT @ _SWR-POST-NTH _SWPB-P !
        _SWPB-P @ _SWP-TITLE-A + _SWPB-P @ _SWP-TITLE-U + _SW-FREE$
        _SWPB-P @ _SWP-SUM-A + _SWPB-P @ _SWP-SUM-U + _SW-FREE$
        _SWPB-P @ _SWP-BODY-A + _SWPB-P @ _SWP-BODY-U + _SW-FREE$
        _SWPB-P @ _SWP-URI-A + _SWPB-P @ _SWP-URI-U + _SW-FREE$
    THEN
    _SWPB-REV @ _SWPB-P @ _SWP-REV + !
    _SWPB-DIG-ARG @ _SWPB-P @ _SWP-DIG + RID-COPY
    _SWPB-KEY _SWPB-P @ _SWP-KEY + RID-COPY
    _SWPB-CIDH _SWPB-P @ _SWP-CID + SHA3-256-HEX-LEN MOVE
    _SWPB-DT _SWPB-P @ _SWP-UPD + _SWPB-DT-U @ MOVE
    _SWPB-DT-U @ _SWPB-P @ _SWP-UPD-U + !
    _SWPB-TITLE-B _SWB-TEXT$ _SW-DUP$ 0= IF 2DROP 0 EXIT THEN
    _SWPB-P @ _SWP-TITLE-U + ! _SWPB-P @ _SWP-TITLE-A + !
    _SWPB-SUM-B _SWB-TEXT$ _SW-DUP$ 0= IF 2DROP 0 EXIT THEN
    _SWPB-P @ _SWP-SUM-U + ! _SWPB-P @ _SWP-SUM-A + !
    _SWPB-BODY-B _SWB-TEXT$ _SW-DUP$ 0= IF 2DROP 0 EXIT THEN
    _SWPB-P @ _SWP-BODY-U + ! _SWPB-P @ _SWP-BODY-A + !
    _SWPB-URI-A @ _SWPB-URI-U @ _SW-DUP$ 0= IF 2DROP 0 EXIT THEN
    _SWPB-P @ _SWP-URI-U + ! _SWPB-P @ _SWP-URI-A + !
    \ Add delivery record.
    _SWPB-RT @ _SWR-DELIVS + _SWDL-SIZE RTAB-RESERVE IF 0 EXIT THEN
    _SWPB-RT @ _SWR-DL-N _SWPB-RT @ _SWR-DELIVS + _SWDL-SIZE RTAB-INSERT _SWPB-D !
    _SWPB-D @ _SWDL-SIZE 0 FILL
    _SWPB-KEY _SWPB-D @ _SWDL-KEY + RID-COPY
    _SWPB-RES @ _SWPB-D @ _SWDL-RES + RID-COPY
    _SWPB-REV @ _SWPB-D @ _SWDL-REV + !
    _SWPB-DIG-ARG @ _SWPB-D @ _SWDL-DIG + RID-COPY
    _SWPB-CIDH _SWPB-D @ _SWDL-CID + SHA3-256-HEX-LEN MOVE
    _SWPB-URI-A @ _SWPB-URI-U @ _SW-DUP$ 0= IF 2DROP 0 EXIT THEN
    _SWPB-D @ _SWDL-URI-U + ! _SWPB-D @ _SWDL-URI-A + !
    -1 ;

: _SWPB-WRITE-ALL  ( -- ok? )
    S" /posts" _SWPB-RT @ _SWR-SITE + @ PLACE-MKDIR
    DUP 0<> OVER VFS-E-EXISTS <> AND IF DROP 0 EXIT THEN DROP
    \ 1. Post HTML page.
    _SWPB-HTML-B _SWB-TEXT$
    _SWPB-SLUG-A @ _SWPB-SLUG-U @ _SW-POST-PATH$
    _SWPB-RT @ _SWR-SITE + @ _SWPB-RT @ _SW-WRITE-FILE IF 0 EXIT THEN
    \ 2. Site index.
    _SWPB-IDX-B _SWB-TEXT$
    S" /index.html" _SWPB-RT @ _SWR-SITE + @ _SWPB-RT @ _SW-WRITE-FILE IF 0 EXIT THEN
    \ 3. Atom feed.
    _SWPB-ATOM-A @ _SWPB-ATOM-U @
    S" /feed.xml" _SWPB-RT @ _SWR-SITE + @ _SWPB-RT @ _SW-WRITE-FILE IF 0 EXIT THEN
    \ 4. JSON Feed.
    _SWPB-JF-A @ _SWPB-JF-U @
    S" /feed.json" _SWPB-RT @ _SWR-SITE + @ _SWPB-RT @ _SW-WRITE-FILE IF 0 EXIT THEN
    \ 5. Manifest in Streams' home folder (if home is provided).
    _SWPB-RT @ _SWR-HOME + @ DUP IF
        >R _SWPB-MAN-A @ _SWPB-MAN-U @ _SW-MANIFEST-PATH$ R>
            _SWPB-RT @ _SW-WRITE-FILE IF 0 EXIT THEN
    ELSE
        DROP
    THEN
    -1 ;

\ ---------------------------------------------------------------------
\  Public API
\ ---------------------------------------------------------------------

: SWDEST-OPEN  ( cfg owner -- status )
    DUP SWDEST-VALID? 0= IF 2DROP SPDEST-S-INVALID EXIT THEN
    DUP SWDEST-OPEN? IF 2DROP SPDEST-S-STATE EXIT THEN
    OVER 0= IF 2DROP SPDEST-S-INVALID EXIT THEN
    OVER SWDC.SITE @ 0= IF 2DROP SPDEST-S-INVALID EXIT THEN
    >R
    _SWR-SIZE ALLOCATE IF DROP DROP R> DROP SPDEST-S-NOMEM EXIT THEN
    DUP _SWR-SIZE 0 FILL
    DUP _SW-R !
    R@ OVER _SWR-OWNER + !
    OVER SWDC.HOME @ OVER _SWR-HOME + !
    OVER SWDC.SITE @ OVER _SWR-SITE + !
    OVER SWDC.TEMPLATES @ OVER _SWR-TPL + !
    OVER SWDC.LISTENER @ OVER _SWR-LISTENER + !
    OVER SWDC.READ-ONLY @ 0<> OVER _SWR-RO + !
    OVER SWDC.CLOCK-XT @ OVER _SWR-CLOCK-XT + !
    OVER SWDC.CLOCK-CTX @ OVER _SWR-CLOCK-CTX + !
    OVER SWDC.RECORDER-XT @ OVER _SWR-REC-XT + !
    OVER SWDC.RECORDER-CTX @ OVER _SWR-REC-CTX + !
    OVER SWDC.SITE-ID @ DUP IF
        OVER _SWR-SITE-ID + RID-COPY
    ELSE
        DROP S" akashic.streams.site.default" 2 PICK _SWR-SITE-ID + SHA3-256-HASH
    THEN
    OVER SWDC.TITLE-U @ IF
        OVER SWDC.TITLE-A @ 2 PICK SWDC.TITLE-U @ _SW-DUP$ 0= IF
            2DROP FREE DROP R> DROP SPDEST-S-NOMEM EXIT
        THEN
        2 PICK _SWR-TITLE-U + ! OVER _SWR-TITLE-A + !
    THEN
    NIP                                             ( rt  R: owner )
    DUP _SW-LOAD-MANIFEST DUP IF
        >R
        DUP _SWR-TITLE-A + OVER _SWR-TITLE-U + _SW-FREE$
        DUP _SWR-CLEAR-TABLES
        FREE R> R> DROP EXIT
    THEN
    DROP
    R> _SWD-RT-O + !
    SPDEST-S-OK ;

: SWDEST-CLOSE  ( owner -- )
    DUP SWDEST-OPEN? 0= IF DROP EXIT THEN
    DUP _SWD-RT >R
    0 SWAP _SWD-RT-O + !
    R@ _SWR-VREPL + VREPL-VALID? IF R@ _SWR-VREPL + VREPL-FINI DROP THEN
    R@ _SWR-CARENA + CARENA-FREE
    R@ _SWR-TITLE-A + R@ _SWR-TITLE-U + _SW-FREE$
    R@ _SWR-F-URI-A + R@ _SWR-F-URI-U + _SW-FREE$
    R@ _SWR-CLEAR-TABLES
    R> DUP _SWR-SIZE 0 FILL FREE ;

: SWDEST-PUBLISH  ( text-a text-u resource revision digest now-ms owner -- status )
    DUP SWDEST-OPEN? 0= IF DROP 2DROP 2DROP 2DROP SPDEST-S-STATE EXIT THEN
    _SWD-RT _SWPB-RT !
    _SWPB-NOW ! _SWPB-DIG-ARG ! _SWPB-REV ! _SWPB-RES ! _SWPB-TU ! _SWPB-TA !
    _SWPB-RT @ _SWR-RO + @ IF SPDEST-S-READ-ONLY EXIT THEN
    _SWPB-RT @ _SWR-SITE + @ PLACE-WRITABLE? 0= IF SPDEST-S-READ-ONLY EXIT THEN
    _SWPB-RT @ _SWR-HOME + @ DUP IF
        PLACE-WRITABLE? 0= IF SPDEST-S-READ-ONLY EXIT THEN
    ELSE
        DROP
    THEN
    _SWPB-TU @ 0= IF SPDEST-S-LIMIT EXIT THEN
    _SWPB-TA @ _SWPB-TU @ UTF8-VALID? 0= IF SPDEST-S-LIMIT EXIT THEN
    _SWPB-RES @ 0= _SWPB-DIG-ARG @ 0= OR _SWPB-REV @ 1 < OR IF
        SPDEST-S-INVALID EXIT
    THEN
    _SWPB-TA @ _SWPB-TU @ _SWPB-DIG SHA3-256-HASH
    _SWPB-DIG _SWPB-DIG-ARG @ RID= 0= IF SPDEST-S-VERSION EXIT THEN
    _SWPB-RES @ _SWPB-REV @ _SWPB-DIG-ARG @ _SWPB-KEY _SW-DELIVERY-KEY
    \ Exact version already published: idempotent replay.
    _SWPB-KEY _SWPB-RT @ _SW-FIND-DELIV DUP IF
        _SWPB-KEY _SWPB-RT @ _SWR-LAST-KEY + RID-COPY
        _SWPB-RT @ _SW-LOAD-FOUND EXIT
    THEN
    DROP
    _SWPB-INIT-BUFS
    \ Timestamp from argument or wall clock.
    _SWPB-NOW @ DUP 0> 0= IF DROP _SWPB-RT @ _SWPB-TIME-MS THEN
    _SWPB-FORMAT-TIME
    \ Render Markdown into title, summary, and HTML body.
    _SWPB-TA @ _SWPB-TU @ _SWPB-TITLE-B _SWPB-SUM-B _SWPB-BODY-B _SWMD-RENDER 0= IF
        _SWPB-FREE-BUFS SPDEST-S-NOMEM EXIT
    THEN
    \ Reuse slug if document was published before; otherwise generate unique slug.
    _SWPB-RES @ _SWPB-RT @ _SW-FIND-POST DUP 0< IF
        DROP _SWPB-TITLE-B _SWB-TEXT$ _SWPB-RT @ _SWSG-UNIQUE
    ELSE
        _SWPB-RT @ _SWR-POST-NTH _SWP-SLUG$
    THEN
    _SW-DUP$ 0= IF 2DROP _SWPB-FREE-BUFS SPDEST-S-NOMEM EXIT THEN
    _SWPB-SLUG-U ! _SWPB-SLUG-A !
    \ Compute public URL for this post.
    _SWPB-SLUG-A @ _SWPB-SLUG-U @ _SWPB-RT @ _SW-POST-URL$
    _SW-DUP$ 0= IF 2DROP _SWPB-FREE-BUFS SPDEST-S-NOMEM EXIT THEN
    _SWPB-URI-U ! _SWPB-URI-A !
    \ Render post HTML and hash it for the delivery receipt cid.
    _SWPB-RENDER-POST-HTML 0= IF _SWPB-FREE-BUFS SPDEST-S-NOMEM EXIT THEN
    _SWPB-HTML-B _SWB-TEXT$ _SWPB-CID SHA3-256-HASH
    _SWPB-CID _SWPB-CIDH SHA3-256->HEX DROP
    \ Update in-memory post & delivery tables so index, feeds, and manifest include it.
    _SWPB-UPDATE-TABLES 0= IF
        _SWPB-RT @ _SW-LOAD-MANIFEST DROP
        _SWPB-FREE-BUFS SPDEST-S-NOMEM EXIT
    THEN
    \ Render index.html, feed.xml, feed.json, and manifest JSON.
    _SWPB-RENDER-INDEX-HTML 0= IF
        _SWPB-RT @ _SW-LOAD-MANIFEST DROP
        _SWPB-FREE-BUFS SPDEST-S-NOMEM EXIT
    THEN
    _SWPB-RT @ _SW-ENCODE-ATOM IF
        2DROP _SWPB-RT @ _SW-LOAD-MANIFEST DROP
        _SWPB-FREE-BUFS SPDEST-S-NOMEM EXIT
    THEN
    _SWPB-ATOM-U ! _SWPB-ATOM-A !
    _SWPB-RT @ _SW-ENCODE-JFEED IF
        2DROP _SWPB-RT @ _SW-LOAD-MANIFEST DROP
        _SWPB-FREE-BUFS SPDEST-S-NOMEM EXIT
    THEN
    _SWPB-JF-U ! _SWPB-JF-A !
    _SWPB-RT @ _SW-ENCODE-MANIFEST 0= IF
        2DROP _SWPB-RT @ _SW-LOAD-MANIFEST DROP
        _SWPB-FREE-BUFS SPDEST-S-NOMEM EXIT
    THEN
    _SWPB-MAN-U ! _SWPB-MAN-A !
    \ Commit all files atomically.
    _SWPB-WRITE-ALL 0= IF
        _SWPB-RT @ _SW-LOAD-MANIFEST DROP
        _SWPB-FREE-BUFS SPDEST-S-STORE EXIT
    THEN
    _SWPB-KEY _SWPB-RT @ _SWR-LAST-KEY + RID-COPY
    _SWPB-D @ _SWPB-RT @ _SW-LOAD-FOUND DROP
    _SWPB-FREE-BUFS
    \ Notify recorder synchronously so Library records the delivery.
    _SWPB-RT @ _SWR-REC-XT + @ DUP IF
        _SWPB-RT @ _SWR-OWNER + @ _SWPB-RT @ _SWR-REC-CTX + @ ROT EXECUTE
    ELSE
        DROP
    THEN
    SPDEST-S-OK ;

: SWDEST-KEY  ( owner -- rid )
    _SWD-RT _SWR-LAST-KEY + ;

: SWDEST-POST@  ( key owner -- d status )
    DUP SWDEST-OPEN? 0= IF 2DROP 0 SPDEST-S-STATE EXIT THEN
    _SWD-RT _SW-FIND-DELIV DUP IF
        DROP SPDEST-D-DELIVERED SPDEST-S-OK
    ELSE
        DROP 0 SPDEST-S-NOT-FOUND
    THEN ;

: SWDEST-FINISHED@  ( key owner -- status )
    DUP SWDEST-OPEN? 0= IF 2DROP SPDEST-S-STATE EXIT THEN
    _SWD-RT DUP >R _SW-FIND-DELIV DUP IF
        R> _SW-LOAD-FOUND
    ELSE
        DROP R> DROP SPDEST-S-NOT-FOUND
    THEN ;

: SWDEST-F-ATTEMPT   ( owner -- rid ) _SWD-RT _SWR-F-ATT + ;
: SWDEST-F-RESOURCE  ( owner -- rid ) _SWD-RT _SWR-F-RES + ;
: SWDEST-F-REVISION  ( owner -- n )   _SWD-RT _SWR-F-REV + @ ;
: SWDEST-F-DIGEST    ( owner -- rid ) _SWD-RT _SWR-F-DIG + ;
: SWDEST-F-OUTCOME   ( owner -- d )   _SWD-RT _SWR-F-OUT + @ ;
: SWDEST-F-URI$      ( owner -- a u )
    _SWD-RT DUP _SWR-F-URI-A + @ SWAP _SWR-F-URI-U + @ ;
: SWDEST-F-CID$      ( owner -- a u )
    _SWD-RT _SWR-F-CID + SHA3-256-HEX-LEN ;

\ ---------------------------------------------------------------------
\  Entry table registration for streams.f
\ ---------------------------------------------------------------------

CREATE _SWDEST-ENTRY-TABLE SWDE-SIZE ALLOT
SWDEST-SIZE           _SWDEST-ENTRY-TABLE SWDE-OWNER-SIZE + !
' SWDEST-INIT         _SWDEST-ENTRY-TABLE SWDE-INIT + !
' SWDEST-OPEN         _SWDEST-ENTRY-TABLE SWDE-OPEN + !
' SWDEST-OPEN?        _SWDEST-ENTRY-TABLE SWDE-OPEN? + !
' SWDEST-CLOSE        _SWDEST-ENTRY-TABLE SWDE-CLOSE + !
' SWDEST-PUBLISH      _SWDEST-ENTRY-TABLE SWDE-PUBLISH + !
' SWDEST-KEY          _SWDEST-ENTRY-TABLE SWDE-KEY + !
' SWDEST-POST@        _SWDEST-ENTRY-TABLE SWDE-POST@ + !
' SWDEST-FINISHED@    _SWDEST-ENTRY-TABLE SWDE-FINISHED@ + !
' SWDEST-F-ATTEMPT    _SWDEST-ENTRY-TABLE SWDE-F-ATTEMPT + !
' SWDEST-F-RESOURCE   _SWDEST-ENTRY-TABLE SWDE-F-RESOURCE + !
' SWDEST-F-REVISION   _SWDEST-ENTRY-TABLE SWDE-F-REVISION + !
' SWDEST-F-DIGEST     _SWDEST-ENTRY-TABLE SWDE-F-DIGEST + !
' SWDEST-F-OUTCOME    _SWDEST-ENTRY-TABLE SWDE-F-OUTCOME + !
' SWDEST-F-URI$       _SWDEST-ENTRY-TABLE SWDE-F-URI$ + !
' SWDEST-F-CID$       _SWDEST-ENTRY-TABLE SWDE-F-CID$ + !
_SWDEST-ENTRY-TABLE SWDEST-ENTRIES !
