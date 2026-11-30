\ =====================================================================
\  app-catalog.f - Durable installed-applet catalog
\ =====================================================================
\  The catalog is machine state, not live component state.  It owns a
\  bounded, checksummed index at /app-catalog.bin and publishes changes
\  through VREPL.  Package code is resolved lazily through a caller-set
\  hook; this module never EVALUATEs a manifest field or loads an image.
\
\  Persistent mutations are staged in a complete candidate table.  The
\  live table is replaced only after VREPL reports a committed write.
\  Runtime-only descriptor, load-state, error, and slot fields are not
\  encoded.
\
\  Resolver hook:  ( entry context -- desc status )
\
\  Public API:
\    ACAT-NEW                 ( place -- catalog status )
\    ACAT-PLACE               ( catalog -- place )
\    ACAT-FREE                ( catalog -- )
\    ACAT-ACTIVATE            ( catalog -- status )
\    ACAT-RESOLVER!           ( xt context catalog -- )
\    ACAT-RELEASER!           ( xt context catalog -- )
\    ACAT-BIND-BUILTIN        ( desc default-flags catalog -- status )
\    ACAT-UPSERT-PACKAGE      ( ia iu ta tu va vu ma mu flags cat -- status )
\    ACAT-INSTALL-PACKAGE     ( ia iu ta tu va vu ma mu flags cat -- status )
\    ACAT-SET-FLAGS           ( flags entry catalog -- status )
\    ACAT-QUARANTINE          ( reason entry catalog -- status )
\    ACAT-RESOLVE             ( entry catalog -- desc status )
\    ACAT-ENCODE              ( buffer capacity catalog -- length status )
\    ACAT-DECODE              ( buffer length catalog -- status )
\    ACAT-COUNT / ACAT-NTH / ACAT-FIND-ID
\ =====================================================================

PROVIDED akashic-tui-app-catalog

REQUIRE app-desc.f
REQUIRE ../utils/fs/vfs-replace.f
REQUIRE ../utils/fs/place-replace.f
REQUIRE ../utils/string.f
REQUIRE ../text/utf8.f
REQUIRE ../math/crc.f

\ =====================================================================
\  Status and flag values
\ =====================================================================

0  CONSTANT ACAT-S-OK
1  CONSTANT ACAT-S-MISSING
2  CONSTANT ACAT-S-INVALID
3  CONSTANT ACAT-S-IO
4  CONSTANT ACAT-S-FULL
5  CONSTANT ACAT-S-DUPLICATE
6  CONSTANT ACAT-S-NOT-FOUND
7  CONSTANT ACAT-S-READONLY
8  CONSTANT ACAT-S-NO-RESOLVER
9  CONSTANT ACAT-S-RESOLVE
10 CONSTANT ACAT-S-INCOMPATIBLE
11 CONSTANT ACAT-S-QUARANTINED
12 CONSTANT ACAT-S-DISABLED
13 CONSTANT ACAT-S-RECOVERY
14 CONSTANT ACAT-S-BUSY
15 CONSTANT ACAT-S-NOMEM

1  CONSTANT ACAT-F-ENABLED
2  CONSTANT ACAT-F-PINNED
4  CONSTANT ACAT-F-AUTOSTART
8  CONSTANT ACAT-F-QUARANTINED
16 CONSTANT ACAT-F-BUILTIN
32 CONSTANT ACAT-F-PACKAGE
63 CONSTANT _ACAT-F-KNOWN
48 CONSTANT _ACAT-F-KIND

0 CONSTANT ACAT-R-UNBOUND
1 CONSTANT ACAT-R-AVAILABLE
2 CONSTANT ACAT-R-LOADED
3 CONSTANT ACAT-R-FAILED

1 CONSTANT _ACAT-D-F-ACTIVE
2 CONSTANT _ACAT-D-F-READONLY
4 CONSTANT _ACAT-D-F-RECOVERY

63  CONSTANT ACAT-ID-MAX
63  CONSTANT ACAT-TITLE-MAX
31  CONSTANT ACAT-VERSION-MAX
255 CONSTANT ACAT-PATH-MAX

\ =====================================================================
\  Version-one file and entry layouts
\ =====================================================================

0x414B434154303031 CONSTANT _ACAT-FILE-MAGIC  \ "AKCAT001"
1                  CONSTANT ACAT-FILE-VERSION
64                 CONSTANT _ACAT-HDR-SIZE

0  CONSTANT _ACH-MAGIC
8  CONSTANT _ACH-VERSION
16 CONSTANT _ACH-GENERATION
24 CONSTANT _ACH-COUNT
32 CONSTANT _ACH-CRC
40 CONSTANT _ACH-RESERVED

\ Persistent prefix of every runtime entry (464 bytes).
0   CONSTANT _ACE-FLAGS
8   CONSTANT _ACE-REASON
16  CONSTANT _ACE-ID-U
24  CONSTANT _ACE-TITLE-U
32  CONSTANT _ACE-VERSION-U
40  CONSTANT _ACE-MANIFEST-U
48  CONSTANT _ACE-ID
112 CONSTANT _ACE-TITLE
176 CONSTANT _ACE-VERSION
208 CONSTANT _ACE-MANIFEST
464 CONSTANT _ACE-PERSIST-SIZE

\ Runtime-only suffix.
464 CONSTANT _ACE-DESC
472 CONSTANT _ACE-STATE
480 CONSTANT _ACE-ERROR
488 CONSTANT _ACE-SLOT
496 CONSTANT ACAT-ENTRY-SIZE

\ The bytes a file of N rows takes.
: ACAT-FILE-BYTES  ( n -- bytes ) _ACE-PERSIST-SIZE * _ACAT-HDR-SIZE + ;

: ACE.FLAGS       ( e -- a ) _ACE-FLAGS + ;
: ACE.REASON      ( e -- a ) _ACE-REASON + ;
: ACE.ID-LEN      ( e -- a ) _ACE-ID-U + ;
: ACE.TITLE-LEN   ( e -- a ) _ACE-TITLE-U + ;
: ACE.VERSION-LEN ( e -- a ) _ACE-VERSION-U + ;
: ACE.MANIFEST-LEN ( e -- a ) _ACE-MANIFEST-U + ;
: ACE.ID          ( e -- a ) _ACE-ID + ;
: ACE.TITLE       ( e -- a ) _ACE-TITLE + ;
: ACE.VERSION     ( e -- a ) _ACE-VERSION + ;
: ACE.MANIFEST    ( e -- a ) _ACE-MANIFEST + ;
: ACE.DESC        ( e -- a ) _ACE-DESC + ;
: ACE.STATE       ( e -- a ) _ACE-STATE + ;
: ACE.ERROR       ( e -- a ) _ACE-ERROR + ;
: ACE.SLOT        ( e -- a ) _ACE-SLOT + ;

: ACE-ID$  ( e -- a u ) DUP ACE.ID SWAP ACE.ID-LEN @ ;
: ACE-TITLE$  ( e -- a u ) DUP ACE.TITLE SWAP ACE.TITLE-LEN @ ;
: ACE-VERSION$  ( e -- a u ) DUP ACE.VERSION SWAP ACE.VERSION-LEN @ ;
: ACE-MANIFEST$  ( e -- a u ) DUP ACE.MANIFEST SWAP ACE.MANIFEST-LEN @ ;

: ACE-ENABLED?  ( e -- flag ) ACE.FLAGS @ ACAT-F-ENABLED AND 0<> ;
: ACE-PINNED?  ( e -- flag ) ACE.FLAGS @ ACAT-F-PINNED AND 0<> ;
: ACE-AUTOSTART?  ( e -- flag )
    DUP ACE-ENABLED? SWAP DUP ACE.FLAGS @ ACAT-F-QUARANTINED AND 0= ROT AND
    SWAP ACE.FLAGS @ ACAT-F-AUTOSTART AND 0<> AND ;
: ACE-QUARANTINED?  ( e -- flag ) ACE.FLAGS @ ACAT-F-QUARANTINED AND 0<> ;
: ACE-BUILTIN?  ( e -- flag ) ACE.FLAGS @ ACAT-F-BUILTIN AND 0<> ;
: ACE-PACKAGE?  ( e -- flag ) ACE.FLAGS @ ACAT-F-PACKAGE AND 0<> ;

\ Catalog descriptor.  It owns live and candidate tables of the same room
\ and one codec buffer, all on the heap.  The tables double when a row
\ needs room, 8 rows at least, and the codec buffer takes the length of
\ the file it reads or writes, so only memory bounds the catalog.  An
\ entry's address holds until the next row is added.
0  CONSTANT _ACD-MAGIC
8  CONSTANT _ACD-PLACE
16 CONSTANT _ACD-FLAGS
24 CONSTANT _ACD-GENERATION
32 CONSTANT _ACD-COUNT
40 CONSTANT _ACD-RESOLVE-XT
48 CONSTANT _ACD-RESOLVE-CTX
56 CONSTANT _ACD-RELEASE-XT
64 CONSTANT _ACD-RELEASE-CTX
72 CONSTANT _ACD-LAST-STATUS
80 CONSTANT _ACD-REPLACE
_ACD-REPLACE VREPL-SIZE + CONSTANT _ACD-LIVE
_ACD-LIVE 8 +      CONSTANT _ACD-CANDIDATE
_ACD-CANDIDATE 8 + CONSTANT _ACD-ROOM
_ACD-ROOM 8 +      CONSTANT _ACD-IO
_ACD-IO 8 +        CONSTANT _ACD-IO-CAP
_ACD-IO-CAP 8 +    CONSTANT ACAT-SIZE

0x4143415444455343 CONSTANT _ACAT-DESC-MAGIC  \ "ACATDESC"

: ACAT.MAGIC       ( c -- a ) _ACD-MAGIC + ;
: ACAT.PLACE       ( c -- a ) _ACD-PLACE + ;
: ACAT.FLAGS       ( c -- a ) _ACD-FLAGS + ;
: ACAT.GENERATION  ( c -- a ) _ACD-GENERATION + ;
: ACAT.COUNT       ( c -- a ) _ACD-COUNT + ;
: ACAT.RESOLVE-XT  ( c -- a ) _ACD-RESOLVE-XT + ;
: ACAT.RESOLVE-CTX ( c -- a ) _ACD-RESOLVE-CTX + ;
: ACAT.RELEASE-XT  ( c -- a ) _ACD-RELEASE-XT + ;
: ACAT.RELEASE-CTX ( c -- a ) _ACD-RELEASE-CTX + ;
: ACAT.LAST-STATUS ( c -- a ) _ACD-LAST-STATUS + ;
: ACAT.REPLACE     ( c -- a ) _ACD-REPLACE + ;
: ACAT.LIVE        ( c -- table ) _ACD-LIVE + @ ;
: ACAT.CANDIDATE   ( c -- table ) _ACD-CANDIDATE + @ ;
: ACAT.ROOM        ( c -- a ) _ACD-ROOM + ;
: ACAT.IO          ( c -- buffer ) _ACD-IO + @ ;
: ACAT.IO-CAP      ( c -- a ) _ACD-IO-CAP + ;

\ The bytes each of the catalog's tables takes.
: _ACAT-TABLE-BYTES  ( c -- bytes ) ACAT.ROOM @ ACAT-ENTRY-SIZE * ;

VARIABLE _ACRM-CAT
VARIABLE _ACRM-N
VARIABLE _ACRM-LIVE
VARIABLE _ACRM-CAND

\ Wipes and frees a table or buffer at A of U bytes, if there is one.
: _ACAT-GIVE  ( a u -- ) OVER IF OVER SWAP 0 FILL FREE ELSE 2DROP THEN ;

\ Room for N rows in both tables.  Growing doubles the room, 8 rows at
\ least, or takes N when that is more, keeping the live rows; NOMEM
\ leaves the catalog as it was.
: _ACAT-ROOM  ( n c -- status )
    _ACRM-CAT ! _ACRM-N !
    _ACRM-N @ _ACRM-CAT @ ACAT.ROOM @ > 0= IF ACAT-S-OK EXIT THEN
    _ACRM-CAT @ ACAT.ROOM @ 2* 8 MAX _ACRM-N @ MAX _ACRM-N !
    _ACRM-N @ ACAT-ENTRY-SIZE * ALLOCATE IF DROP ACAT-S-NOMEM EXIT THEN
    _ACRM-LIVE !
    _ACRM-N @ ACAT-ENTRY-SIZE * ALLOCATE IF
        DROP _ACRM-LIVE @ FREE ACAT-S-NOMEM EXIT
    THEN _ACRM-CAND !
    _ACRM-LIVE @ _ACRM-N @ ACAT-ENTRY-SIZE * 0 FILL
    _ACRM-CAND @ _ACRM-N @ ACAT-ENTRY-SIZE * 0 FILL
    _ACRM-CAT @ ACAT.LIVE ?DUP IF
        _ACRM-LIVE @ _ACRM-CAT @ ACAT.COUNT @ ACAT-ENTRY-SIZE * CMOVE
    THEN
    _ACRM-CAT @ ACAT.LIVE _ACRM-CAT @ _ACAT-TABLE-BYTES _ACAT-GIVE
    _ACRM-CAT @ ACAT.CANDIDATE _ACRM-CAT @ _ACAT-TABLE-BYTES _ACAT-GIVE
    _ACRM-LIVE @ _ACRM-CAT @ _ACD-LIVE + !
    _ACRM-CAND @ _ACRM-CAT @ _ACD-CANDIDATE + !
    _ACRM-N @ _ACRM-CAT @ ACAT.ROOM !
    ACAT-S-OK ;

\ A codec buffer of U bytes at least, in place of a smaller one; it
\ doubles, or takes U when that is more.
: _ACAT-IO-ROOM  ( u c -- status )
    _ACRM-CAT ! _ACRM-N !
    _ACRM-N @ _ACRM-CAT @ ACAT.IO-CAP @ > 0= IF ACAT-S-OK EXIT THEN
    _ACRM-CAT @ ACAT.IO-CAP @ 2* _ACRM-N @ MAX _ACRM-N !
    _ACRM-N @ ALLOCATE IF DROP ACAT-S-NOMEM EXIT THEN _ACRM-LIVE !
    _ACRM-CAT @ ACAT.IO _ACRM-CAT @ ACAT.IO-CAP @ _ACAT-GIVE
    _ACRM-LIVE @ _ACRM-CAT @ _ACD-IO + !
    _ACRM-N @ _ACRM-CAT @ ACAT.IO-CAP !
    ACAT-S-OK ;

: ACAT-VALID?  ( c -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP ACAT.MAGIC @ _ACAT-DESC-MAGIC =
    SWAP ACAT.PLACE @ 0<> AND ;

: ACAT-READONLY?  ( c -- flag )
    ACAT.FLAGS @ _ACAT-D-F-READONLY AND 0<> ;

: ACAT-RECOVERY?  ( c -- flag )
    ACAT.FLAGS @ _ACAT-D-F-RECOVERY AND 0<> ;

: ACAT-COUNT  ( c -- n )
    DUP ACAT-VALID? 0= IF DROP 0 EXIT THEN ACAT.COUNT @ ;

: _ACAT-LIVE-ENTRY  ( index c -- entry )
    ACAT.LIVE SWAP ACAT-ENTRY-SIZE * + ;

: _ACAT-CAND-ENTRY  ( index c -- entry )
    ACAT.CANDIDATE SWAP ACAT-ENTRY-SIZE * + ;

: ACAT-NTH  ( index c -- entry | 0 )
    >R DUP 0< OVER R@ ACAT.COUNT @ >= OR IF DROP R> DROP 0 EXIT THEN
    R> _ACAT-LIVE-ENTRY ;

\ =====================================================================
\  Validation and copied strings
\ =====================================================================

: _ACAT-FLAGS-VALID?  ( flags -- flag )
    DUP _ACAT-F-KNOWN INVERT AND IF DROP 0 EXIT THEN
    _ACAT-F-KIND AND DUP ACAT-F-BUILTIN = SWAP ACAT-F-PACKAGE = OR ;

VARIABLE _ACZ-A
VARIABLE _ACZ-U

: _ACAT-ZERO?  ( a u -- flag )
    _ACZ-U ! _ACZ-A !
    _ACZ-U @ 0 ?DO
        _ACZ-A @ I + C@ IF 0 UNLOOP EXIT THEN
    LOOP -1 ;

VARIABLE _ACT-A
VARIABLE _ACT-U

: _ACAT-TEXT-VALID?  ( a u -- flag )
    _ACT-U ! _ACT-A !
    _ACT-U @ 0= IF -1 EXIT THEN
    _ACT-A @ _ACT-U @ UTF8-VALID? 0= IF 0 EXIT THEN
    _ACT-U @ 0 ?DO
        _ACT-A @ I + C@ 0= IF 0 UNLOOP EXIT THEN
    LOOP -1 ;

VARIABLE _ACPATH-A
VARIABLE _ACPATH-U
VARIABLE _ACPATH-START
VARIABLE _ACPATH-CH

: _ACAT-PATH-CHAR?  ( ch -- flag )
    _ACPATH-CH !
    _ACPATH-CH @ [CHAR] a >= _ACPATH-CH @ [CHAR] z <= AND
    _ACPATH-CH @ [CHAR] A >= _ACPATH-CH @ [CHAR] Z <= AND OR
    _ACPATH-CH @ [CHAR] 0 >= _ACPATH-CH @ [CHAR] 9 <= AND OR
    _ACPATH-CH @ [CHAR] . = OR _ACPATH-CH @ [CHAR] - = OR
    _ACPATH-CH @ [CHAR] _ = OR _ACPATH-CH @ [CHAR] / = OR ;

: _ACAT-PATH-COMPONENT?  ( end-offset -- flag )
    _ACPATH-START @ - DUP 0= OVER VFS-NAME-MAX > OR IF
        DROP 0 EXIT
    THEN
    DUP 1 = IF
        _ACPATH-A @ _ACPATH-START @ + C@ [CHAR] . = IF DROP 0 EXIT THEN
    THEN
    DUP 2 = IF
        _ACPATH-A @ _ACPATH-START @ + C@ [CHAR] . =
        _ACPATH-A @ _ACPATH-START @ + 1+ C@ [CHAR] . = AND IF
            DROP 0 EXIT
        THEN
    THEN
    DROP -1 ;

: _ACAT-MANIFEST-PATH-VALID?  ( a u -- flag )
    _ACPATH-U ! _ACPATH-A !
    _ACPATH-U @ 2 < _ACPATH-U @ ACAT-PATH-MAX > OR IF 0 EXIT THEN
    _ACPATH-A @ C@ [CHAR] / <> IF 0 EXIT THEN
    1 _ACPATH-START !
    _ACPATH-U @ 1 DO
        _ACPATH-A @ I + C@ DUP _ACAT-PATH-CHAR? 0= IF
            DROP 0 UNLOOP EXIT
        THEN
        [CHAR] / = IF
            I _ACAT-PATH-COMPONENT? 0= IF 0 UNLOOP EXIT THEN
            I 1+ _ACPATH-START !
        THEN
    LOOP
    _ACPATH-U @ _ACAT-PATH-COMPONENT? ;

VARIABLE _ACPZ-A
VARIABLE _ACPZ-U
VARIABLE _ACPZ-CAP

: _ACAT-PAD-ZERO?  ( field-a used capacity -- flag )
    _ACPZ-CAP ! _ACPZ-U ! _ACPZ-A !
    _ACPZ-A @ _ACPZ-U @ + _ACPZ-CAP @ _ACPZ-U @ - _ACAT-ZERO? ;

VARIABLE _ACEV-E

: _ACAT-PERSIST-VALID?  ( e -- flag )
    _ACEV-E !
    _ACEV-E @ ACE.FLAGS @ _ACAT-FLAGS-VALID? 0= IF 0 EXIT THEN
    _ACEV-E @ ACE.ID-LEN @ DUP 0= SWAP ACAT-ID-MAX > OR IF 0 EXIT THEN
    _ACEV-E @ ACE.TITLE-LEN @ ACAT-TITLE-MAX > IF 0 EXIT THEN
    _ACEV-E @ ACE.VERSION-LEN @ ACAT-VERSION-MAX > IF 0 EXIT THEN
    _ACEV-E @ ACE.MANIFEST-LEN @ ACAT-PATH-MAX > IF 0 EXIT THEN
    _ACEV-E @ ACE-BUILTIN? IF
        _ACEV-E @ ACE.MANIFEST-LEN @ IF 0 EXIT THEN
    ELSE
        _ACEV-E @ ACE.MANIFEST-LEN @ 0= IF 0 EXIT THEN
        _ACEV-E @ ACE-MANIFEST$ _ACAT-MANIFEST-PATH-VALID? 0= IF 0 EXIT THEN
    THEN
    _ACEV-E @ ACE-ID$ _ACAT-TEXT-VALID? 0= IF 0 EXIT THEN
    _ACEV-E @ ACE-TITLE$ _ACAT-TEXT-VALID? 0= IF 0 EXIT THEN
    _ACEV-E @ ACE-VERSION$ _ACAT-TEXT-VALID? 0= IF 0 EXIT THEN
    _ACEV-E @ ACE-MANIFEST$ _ACAT-TEXT-VALID? 0= IF 0 EXIT THEN
    _ACEV-E @ ACE.ID _ACEV-E @ ACE.ID-LEN @ 64 _ACAT-PAD-ZERO? 0= IF 0 EXIT THEN
    _ACEV-E @ ACE.TITLE _ACEV-E @ ACE.TITLE-LEN @ 64 _ACAT-PAD-ZERO? 0= IF 0 EXIT THEN
    _ACEV-E @ ACE.VERSION _ACEV-E @ ACE.VERSION-LEN @ 32 _ACAT-PAD-ZERO? 0= IF 0 EXIT THEN
    _ACEV-E @ ACE.MANIFEST _ACEV-E @ ACE.MANIFEST-LEN @ 256 _ACAT-PAD-ZERO? ;

VARIABLE _ACS-SRC-A
VARIABLE _ACS-SRC-U
VARIABLE _ACS-DST
VARIABLE _ACS-CAP

: _ACAT-COPY-STRING  ( src-a src-u dst cap -- flag )
    _ACS-CAP ! _ACS-DST ! _ACS-SRC-U ! _ACS-SRC-A !
    _ACS-SRC-U @ _ACS-CAP @ > IF 0 EXIT THEN
    _ACS-DST @ _ACS-CAP @ 0 FILL
    _ACS-SRC-U @ IF
        _ACS-SRC-A @ _ACS-DST @ _ACS-SRC-U @ CMOVE
    THEN -1 ;

VARIABLE _ACF-ID-A
VARIABLE _ACF-ID-U
VARIABLE _ACF-CAT

: ACAT-FIND-ID  ( id-a id-u c -- entry | 0 )
    _ACF-CAT ! _ACF-ID-U ! _ACF-ID-A !
    _ACF-CAT @ ACAT-VALID? 0= IF 0 EXIT THEN
    _ACF-CAT @ ACAT.COUNT @ 0 ?DO
        I _ACF-CAT @ _ACAT-LIVE-ENTRY DUP ACE-ID$
        _ACF-ID-A @ _ACF-ID-U @ STR-STR= IF UNLOOP EXIT THEN DROP
    LOOP 0 ;

VARIABLE _ACDUP-E
VARIABLE _ACDUP-N
VARIABLE _ACDUP-CAT

: _ACAT-CAND-DUPLICATE?  ( e prior-count cat -- flag )
    _ACDUP-CAT ! _ACDUP-N ! _ACDUP-E !
    _ACDUP-N @ 0 ?DO
        I _ACDUP-CAT @ _ACAT-CAND-ENTRY ACE-ID$
        _ACDUP-E @ ACE-ID$ STR-STR= IF -1 UNLOOP EXIT THEN
    LOOP 0 ;

\ Package descriptors returned by the resolver are owned through an explicit
\ companion hook.  Built-in descriptors never pass through these words.
VARIABLE _ACREL-DESC
VARIABLE _ACREL-CAT
VARIABLE _ACREL-ENTRY

: _ACAT-RELEASE-CALL  ( -- )
    _ACREL-DESC @ _ACREL-CAT @ ACAT.RELEASE-CTX @
    _ACREL-CAT @ ACAT.RELEASE-XT @ EXECUTE ;

: _ACAT-RELEASE-DESC  ( desc catalog -- )
    _ACREL-CAT ! _ACREL-DESC !
    _ACREL-DESC @ 0= IF EXIT THEN
    _ACREL-CAT @ ACAT.RELEASE-XT @ 0= IF EXIT THEN
    ['] _ACAT-RELEASE-CALL CATCH DROP ;

: _ACAT-RELEASE-ENTRY  ( entry catalog -- )
    _ACREL-CAT ! _ACREL-ENTRY !
    _ACREL-ENTRY @ ACE-PACKAGE? 0= IF EXIT THEN
    \ A live Desk slot still executes through its descriptor.  Proper Desk
    \ teardown closes every slot first; defensive misuse leaks rather than
    \ introducing a use-after-free.
    _ACREL-ENTRY @ ACE.SLOT @ IF EXIT THEN
    _ACREL-ENTRY @ ACE.DESC @ DUP 0= IF DROP EXIT THEN _ACREL-DESC !
    0 _ACREL-ENTRY @ ACE.DESC !
    ACAT-R-AVAILABLE _ACREL-ENTRY @ ACE.STATE !
    0 _ACREL-ENTRY @ ACE.ERROR !
    _ACREL-DESC @ _ACREL-CAT @ _ACAT-RELEASE-DESC ;

VARIABLE _ACRA-CAT

: _ACAT-RELEASE-ALL  ( catalog -- )
    _ACRA-CAT !
    _ACRA-CAT @ ACAT.COUNT @ 0 ?DO
        I _ACRA-CAT @ _ACAT-LIVE-ENTRY _ACRA-CAT @ _ACAT-RELEASE-ENTRY
    LOOP ;

: _ACAT-HAS-LIVE-SLOTS?  ( catalog -- flag )
    _ACRA-CAT !
    _ACRA-CAT @ ACAT.COUNT @ 0 ?DO
        I _ACRA-CAT @ _ACAT-LIVE-ENTRY ACE.SLOT @ IF -1 UNLOOP EXIT THEN
    LOOP 0 ;

: ACAT-RELEASER!  ( xt context catalog -- )
    >R R@ ACAT-VALID? IF
        R@ ACAT.RELEASE-CTX ! R> ACAT.RELEASE-XT !
    ELSE
        R> DROP 2DROP
    THEN ;

\ =====================================================================
\  Codec
\ =====================================================================

CREATE _ACAT-ZERO-CELL 8 ALLOT
_ACAT-ZERO-CELL 8 0 FILL

VARIABLE _ACCRC-A
VARIABLE _ACCRC-U

: _ACAT-CRC  ( a u -- crc )
    _ACCRC-U ! _ACCRC-A !
    CRC32-BEGIN
    _ACCRC-A @ 32 CRC32-ADD
    _ACAT-ZERO-CELL 8 CRC32-ADD
    _ACCRC-A @ 40 + _ACCRC-U @ 40 - CRC32-ADD
    CRC32-END ;

VARIABLE _ACENC-BASE
VARIABLE _ACENC-N
VARIABLE _ACENC-GEN
VARIABLE _ACENC-BUF
VARIABLE _ACENC-CAP
VARIABLE _ACENC-LEN
VARIABLE _ACENC-CAT

: _ACAT-ENCODE-BASE  ( base count generation buffer capacity -- length status )
    _ACENC-CAP ! _ACENC-BUF ! _ACENC-GEN ! _ACENC-N ! _ACENC-BASE !
    _ACENC-N @ 0< IF 0 ACAT-S-INVALID EXIT THEN
    _ACENC-N @ ACAT-FILE-BYTES DUP _ACENC-LEN !
    _ACENC-CAP @ > IF 0 ACAT-S-FULL EXIT THEN
    _ACENC-N @ 0 ?DO
        _ACENC-BASE @ I ACAT-ENTRY-SIZE * +
        _ACAT-PERSIST-VALID? 0= IF 0 ACAT-S-INVALID UNLOOP EXIT THEN
    LOOP
    _ACENC-BUF @ _ACENC-LEN @ 0 FILL
    _ACAT-FILE-MAGIC _ACENC-BUF @ _ACH-MAGIC + !
    ACAT-FILE-VERSION _ACENC-BUF @ _ACH-VERSION + !
    _ACENC-GEN @ _ACENC-BUF @ _ACH-GENERATION + !
    _ACENC-N @ _ACENC-BUF @ _ACH-COUNT + !
    _ACENC-N @ 0 ?DO
        _ACENC-BASE @ I ACAT-ENTRY-SIZE * +
        _ACENC-BUF @ _ACAT-HDR-SIZE + I _ACE-PERSIST-SIZE * +
        _ACE-PERSIST-SIZE CMOVE
    LOOP
    _ACENC-BUF @ _ACENC-LEN @ _ACAT-CRC
    _ACENC-BUF @ _ACH-CRC + !
    _ACENC-LEN @ ACAT-S-OK ;

: ACAT-ENCODE  ( buffer capacity c -- length status )
    DUP ACAT-VALID? 0= IF DROP 2DROP 0 ACAT-S-INVALID EXIT THEN
    _ACENC-CAT !
    _ACENC-CAP ! _ACENC-BUF !
    _ACENC-CAT @ ACAT.LIVE
    _ACENC-CAT @ ACAT.COUNT @
    _ACENC-CAT @ ACAT.GENERATION @
    _ACENC-BUF @ _ACENC-CAP @ _ACAT-ENCODE-BASE ;

VARIABLE _ACDEC-A
VARIABLE _ACDEC-U
VARIABLE _ACDEC-CAT
VARIABLE _ACDEC-N
VARIABLE _ACDEC-GEN
VARIABLE _ACDEC-E

: _ACAT-DECODE-CANDIDATE  ( a u c -- status )
    _ACDEC-CAT ! _ACDEC-U ! _ACDEC-A !
    _ACDEC-U @ _ACAT-HDR-SIZE < IF ACAT-S-INVALID EXIT THEN
    _ACDEC-A @ _ACH-MAGIC + @ _ACAT-FILE-MAGIC <> IF ACAT-S-INVALID EXIT THEN
    _ACDEC-A @ _ACH-VERSION + @ ACAT-FILE-VERSION <> IF ACAT-S-INVALID EXIT THEN
    _ACDEC-A @ _ACH-COUNT + @ DUP _ACDEC-N !
    DUP 0< SWAP _ACDEC-U @ _ACAT-HDR-SIZE - _ACE-PERSIST-SIZE / > OR IF
        ACAT-S-INVALID EXIT
    THEN
    _ACDEC-N @ ACAT-FILE-BYTES _ACDEC-U @ <> IF ACAT-S-INVALID EXIT THEN
    _ACDEC-A @ _ACH-RESERVED + 24 _ACAT-ZERO? 0= IF ACAT-S-INVALID EXIT THEN
    _ACDEC-A @ _ACDEC-U @ _ACAT-CRC
    _ACDEC-A @ _ACH-CRC + @ <> IF ACAT-S-INVALID EXIT THEN
    _ACDEC-A @ _ACH-GENERATION + @ _ACDEC-GEN !
    _ACDEC-N @ _ACDEC-CAT @ _ACAT-ROOM ?DUP IF EXIT THEN
    _ACDEC-CAT @ ACAT.CANDIDATE ?DUP IF
        _ACDEC-CAT @ _ACAT-TABLE-BYTES 0 FILL
    THEN
    _ACDEC-N @ 0 ?DO
        _ACDEC-A @ _ACAT-HDR-SIZE + I _ACE-PERSIST-SIZE * +
        I _ACDEC-CAT @ _ACAT-CAND-ENTRY DUP _ACDEC-E !
        _ACE-PERSIST-SIZE CMOVE
        _ACDEC-E @ _ACAT-PERSIST-VALID? 0= IF ACAT-S-INVALID UNLOOP EXIT THEN
        _ACDEC-E @ I _ACDEC-CAT @ _ACAT-CAND-DUPLICATE? IF
            ACAT-S-DUPLICATE UNLOOP EXIT
        THEN
        _ACDEC-E @ ACE-BUILTIN? IF ACAT-R-UNBOUND ELSE ACAT-R-AVAILABLE THEN
        _ACDEC-E @ ACE.STATE !
    LOOP
    ACAT-S-OK ;

\ The candidate table becomes the live one.
: _ACAT-CAND>LIVE  ( c -- )
    DUP ACAT.LIVE 0= IF DROP EXIT THEN
    DUP ACAT.CANDIDATE OVER ACAT.LIVE ROT _ACAT-TABLE-BYTES CMOVE ;

: ACAT-DECODE  ( a u c -- status )
    DUP ACAT-VALID? 0= IF DROP 2DROP ACAT-S-INVALID EXIT THEN
    DUP _ACDEC-CAT !
    _ACAT-DECODE-CANDIDATE DUP IF EXIT THEN DROP
    _ACDEC-CAT @ _ACAT-HAS-LIVE-SLOTS? IF ACAT-S-BUSY EXIT THEN
    _ACDEC-CAT @ _ACAT-RELEASE-ALL
    _ACDEC-CAT @ _ACAT-CAND>LIVE
    _ACDEC-N @ _ACDEC-CAT @ ACAT.COUNT !
    _ACDEC-GEN @ _ACDEC-CAT @ ACAT.GENERATION !
    ACAT-S-OK ;

\ =====================================================================
\  Allocation, activation, and recovery
\ =====================================================================

VARIABLE _ACN-PLACE
VARIABLE _ACN-CAT

: ACAT-NEW  ( place -- c status )
    DUP 0= IF DROP 0 ACAT-S-INVALID EXIT THEN _ACN-PLACE !
    ACAT-SIZE ALLOCATE DUP IF 2DROP 0 ACAT-S-NOMEM EXIT THEN
    DROP DUP _ACN-CAT ! ACAT-SIZE 0 FILL
    _ACAT-DESC-MAGIC _ACN-CAT @ ACAT.MAGIC !
    _ACN-PLACE @ _ACN-CAT @ ACAT.PLACE !
    \ A file the place cannot bind leaves the replacement unconfigured,
    \ and activation then reports recovery: the catalog serves built-ins
    \ and refuses to keep packages, rather than failing to exist.
    S" /app-catalog.bin" _ACN-PLACE @ DUP PLACE-WRITABLE?
        _ACN-CAT @ ACAT.REPLACE PLACE-VREPL! DROP
    _ACN-CAT @ ACAT-S-OK ;

\ ACAT-PLACE ( c -- place )
\   The place the catalog keeps its file in, where installed packages'
\   manifests and images are too.
: ACAT-PLACE  ( c -- place )  ACAT.PLACE @ ;

: ACAT-FREE  ( c -- )
    ?DUP IF
        DUP ACAT-VALID? IF DUP _ACAT-RELEASE-ALL THEN
        DUP ACAT.REPLACE VREPL-FINI DROP
        DUP ACAT.LIVE OVER _ACAT-TABLE-BYTES _ACAT-GIVE
        DUP ACAT.CANDIDATE OVER _ACAT-TABLE-BYTES _ACAT-GIVE
        DUP ACAT.IO OVER ACAT.IO-CAP @ _ACAT-GIVE
        DUP ACAT-SIZE 0 FILL FREE
    THEN ;

VARIABLE _ACA-CAT
VARIABLE _ACA-FD
VARIABLE _ACA-STATUS
VARIABLE _ACA-SIZE
VARIABLE _ACA-CLEAN-FAILED

: _ACAT-ACTIVATE-CLOSE  ( -- )
    _ACA-FD @ VFS-CLOSE ;

: _ACAT-ACTIVATE-OP  ( -- )
    _ACA-CAT @ ACAT.REPLACE VREPL-TARGET$
        _ACA-CAT @ ACAT.REPLACE VREPL.VFS @ VFS-OPEN
    DUP _ACA-FD ! 0= IF
        ACAT-S-MISSING _ACA-STATUS ! EXIT
    THEN
    _ACA-FD @ VFS-SIZE DUP _ACA-SIZE !
    _ACAT-HDR-SIZE < IF ACAT-S-INVALID _ACA-STATUS ! EXIT THEN
    _ACA-SIZE @ _ACA-CAT @ _ACAT-IO-ROOM ?DUP IF
        _ACA-STATUS ! EXIT
    THEN
    _ACA-CAT @ ACAT.IO _ACA-SIZE @ _ACA-FD @ VFS-READ-EXACT IF
        ACAT-S-IO _ACA-STATUS ! EXIT
    THEN
    _ACA-CAT @ ACAT.IO _ACA-SIZE @ _ACA-CAT @ ACAT-DECODE
    _ACA-STATUS ! ;

: _ACAT-ACTIVATE-CLEANUP  ( -- failed? )
    0 _ACA-CLEAN-FAILED !
    _ACA-FD @ ?DUP IF
        DROP ['] _ACAT-ACTIVATE-CLOSE CATCH IF -1 _ACA-CLEAN-FAILED ! THEN
        0 _ACA-FD !
    THEN _ACA-CLEAN-FAILED @ ;

: ACAT-ACTIVATE  ( c -- status )
    DUP ACAT-VALID? 0= IF DROP ACAT-S-INVALID EXIT THEN _ACA-CAT !
    _ACA-CAT @ ACAT.REPLACE VREPL-RECOVER DUP
    VREPL-S-OK = OVER VREPL-S-ROLLED-BACK = OR
    OVER VREPL-S-COMMITTED-CLEANUP = OR 0= IF
        DROP _ACAT-D-F-ACTIVE _ACAT-D-F-READONLY OR _ACAT-D-F-RECOVERY OR
        _ACA-CAT @ ACAT.FLAGS !
        ACAT-S-RECOVERY DUP _ACA-CAT @ ACAT.LAST-STATUS ! EXIT
    THEN DROP
    0 _ACA-FD ! ACAT-S-IO _ACA-STATUS !
    ['] _ACAT-ACTIVATE-OP CATCH IF ACAT-S-IO _ACA-STATUS ! THEN
    _ACAT-ACTIVATE-CLEANUP IF ACAT-S-IO _ACA-STATUS ! THEN
    _ACA-STATUS @ DUP ACAT-S-OK = SWAP ACAT-S-MISSING = OR IF
        \ A catalog over a place it cannot write, as in a Practice's
        \ recovery, serves what it holds and its built-ins and keeps
        \ nothing new.
        _ACAT-D-F-ACTIVE
        _ACA-CAT @ ACAT.PLACE @ PLACE-WRITABLE? 0= IF
            _ACAT-D-F-READONLY OR
        THEN
        _ACA-CAT @ ACAT.FLAGS !
    ELSE
        _ACAT-D-F-ACTIVE _ACAT-D-F-READONLY OR _ACAT-D-F-RECOVERY OR
        _ACA-CAT @ ACAT.FLAGS !
    THEN
    _ACA-STATUS @ DUP _ACA-CAT @ ACAT.LAST-STATUS ! ;

\ =====================================================================
\  Candidate commit and persistent mutations
\ =====================================================================

VARIABLE _ACC-CAT
VARIABLE _ACC-N
VARIABLE _ACC-LEN
VARIABLE _ACC-STATUS

: _ACAT-COPY-LIVE>CAND  ( c -- )
    DUP ACAT.LIVE 0= IF DROP EXIT THEN
    DUP ACAT.LIVE OVER ACAT.CANDIDATE ROT _ACAT-TABLE-BYTES CMOVE ;

: _ACAT-COMMIT-CANDIDATE  ( new-count c -- status )
    _ACC-CAT ! _ACC-N !
    _ACC-CAT @ ACAT-READONLY? IF ACAT-S-READONLY EXIT THEN
    _ACC-N @ ACAT-FILE-BYTES _ACC-CAT @ _ACAT-IO-ROOM ?DUP IF EXIT THEN
    _ACC-CAT @ ACAT.CANDIDATE _ACC-N @
    _ACC-CAT @ ACAT.GENERATION @ 1+
    _ACC-CAT @ ACAT.IO _ACC-CAT @ ACAT.IO-CAP @ _ACAT-ENCODE-BASE
    DUP IF NIP EXIT THEN DROP _ACC-LEN !
    _ACC-CAT @ ACAT.IO _ACC-LEN @ _ACC-CAT @ ACAT.REPLACE VREPL-REPLACE
    DUP VREPL-S-OK = OVER VREPL-S-COMMITTED-CLEANUP = OR IF
        DROP
        _ACC-CAT @ _ACAT-CAND>LIVE
        _ACC-N @ _ACC-CAT @ ACAT.COUNT !
        1 _ACC-CAT @ ACAT.GENERATION +!
        ACAT-S-OK DUP _ACC-CAT @ ACAT.LAST-STATUS ! EXIT
    THEN
    DUP VREPL-S-UNCERTAIN = IF
        _ACC-CAT @ ACAT.FLAGS DUP @
        _ACAT-D-F-READONLY _ACAT-D-F-RECOVERY OR OR SWAP !
        DROP ACAT-S-RECOVERY
    ELSE
        \ A catalog on a read-only place is refused by its replacement.
        VREPL-S-READ-ONLY = IF ACAT-S-READONLY ELSE ACAT-S-IO THEN
    THEN DUP _ACC-CAT @ ACAT.LAST-STATUS ! ;

VARIABLE _ACEI-E
VARIABLE _ACEI-CAT
VARIABLE _ACEI-OFF

: _ACAT-LIVE-INDEX  ( entry c -- index flag )
    _ACEI-CAT ! _ACEI-E !
    _ACEI-E @ _ACEI-CAT @ ACAT.LIVE - DUP _ACEI-OFF !
    DUP 0< IF DROP 0 0 EXIT THEN
    DUP ACAT-ENTRY-SIZE MOD IF DROP 0 0 EXIT THEN
    ACAT-ENTRY-SIZE / DUP _ACEI-CAT @ ACAT.COUNT @ < ;

VARIABLE _ACSF-FLAGS
VARIABLE _ACSF-E
VARIABLE _ACSF-CAT
VARIABLE _ACSF-IDX

: ACAT-SET-FLAGS  ( flags entry c -- status )
    _ACSF-CAT ! _ACSF-E ! _ACSF-FLAGS !
    _ACSF-CAT @ ACAT-VALID? 0= IF ACAT-S-INVALID EXIT THEN
    _ACSF-FLAGS @ _ACAT-FLAGS-VALID? 0= IF ACAT-S-INVALID EXIT THEN
    _ACSF-E @ _ACSF-CAT @ _ACAT-LIVE-INDEX 0= IF DROP ACAT-S-NOT-FOUND EXIT THEN
    DUP _ACSF-IDX ! DROP
    _ACSF-E @ ACE.FLAGS @ _ACAT-F-KIND AND
    _ACSF-FLAGS @ _ACAT-F-KIND AND <> IF ACAT-S-INCOMPATIBLE EXIT THEN
    _ACSF-CAT @ _ACAT-COPY-LIVE>CAND
    _ACSF-FLAGS @ _ACSF-IDX @ _ACSF-CAT @ _ACAT-CAND-ENTRY ACE.FLAGS !
    _ACSF-CAT @ ACAT.COUNT @ _ACSF-CAT @ _ACAT-COMMIT-CANDIDATE ;

VARIABLE _ACQ-REASON
VARIABLE _ACQ-E
VARIABLE _ACQ-CAT
VARIABLE _ACQ-IDX

: ACAT-QUARANTINE  ( reason entry c -- status )
    _ACQ-CAT ! _ACQ-E ! _ACQ-REASON !
    _ACQ-CAT @ ACAT-VALID? 0= IF ACAT-S-INVALID EXIT THEN
    _ACQ-E @ _ACQ-CAT @ _ACAT-LIVE-INDEX 0= IF DROP ACAT-S-NOT-FOUND EXIT THEN
    DUP _ACQ-IDX ! DROP
    _ACQ-CAT @ _ACAT-COPY-LIVE>CAND
    _ACQ-IDX @ _ACQ-CAT @ _ACAT-CAND-ENTRY DUP >R
    R@ ACE.FLAGS @ ACAT-F-QUARANTINED OR ACAT-F-ENABLED INVERT AND R@ ACE.FLAGS !
    _ACQ-REASON @ R> ACE.REASON !
    _ACQ-CAT @ ACAT.COUNT @ _ACQ-CAT @ _ACAT-COMMIT-CANDIDATE ;

\ =====================================================================
\  Built-in binding and package installation
\ =====================================================================

VARIABLE _ACB-DESC
VARIABLE _ACB-FLAGS
VARIABLE _ACB-CAT
VARIABLE _ACB-E
VARIABLE _ACB-ID-A
VARIABLE _ACB-ID-U

: _ACAT-FILL-CAND-BUILTIN  ( entry -- status )
    DUP ACAT-ENTRY-SIZE 0 FILL DUP >R DROP
    _ACB-FLAGS @ _ACAT-F-KIND INVERT AND ACAT-F-BUILTIN OR R@ ACE.FLAGS !
    _ACB-ID-A @ _ACB-ID-U @ R@ ACE.ID 64 _ACAT-COPY-STRING 0= IF
        R> DROP ACAT-S-INVALID EXIT
    THEN _ACB-ID-U @ R@ ACE.ID-LEN !
    _ACB-DESC @ APP.TITLE-A @ _ACB-DESC @ APP.TITLE-U @
    R@ ACE.TITLE 64 _ACAT-COPY-STRING 0= IF R> DROP ACAT-S-INVALID EXIT THEN
    _ACB-DESC @ APP.TITLE-U @ R@ ACE.TITLE-LEN !
    _ACB-DESC @ APP.COMP-DESC @ DUP COMP.VERSION-A @ SWAP COMP.VERSION-U @
    R@ ACE.VERSION 32 _ACAT-COPY-STRING 0= IF R> DROP ACAT-S-INVALID EXIT THEN
    _ACB-DESC @ APP.COMP-DESC @ COMP.VERSION-U @ R@ ACE.VERSION-LEN !
    ACAT-R-UNBOUND R> ACE.STATE ! ACAT-S-OK ;

: _ACAT-BIND-LIVE-BUILTIN  ( entry -- status )
    DUP ACE-BUILTIN? 0= IF DROP ACAT-S-INCOMPATIBLE EXIT THEN
    _ACB-DESC @ OVER ACE.DESC !
    ACAT-R-LOADED OVER ACE.STATE !
    0 OVER ACE.ERROR ! DROP ACAT-S-OK ;

: ACAT-BIND-BUILTIN  ( desc default-flags c -- status )
    _ACB-CAT ! _ACB-FLAGS ! _ACB-DESC !
    _ACB-CAT @ ACAT-VALID? 0= IF ACAT-S-INVALID EXIT THEN
    _ACB-DESC @ APP-DESC-VALID? 0= IF ACAT-S-INCOMPATIBLE EXIT THEN
    _ACB-DESC @ APP.COMP-DESC @ DUP COMP.ID-A @ SWAP COMP.ID-U @
    DUP 0= OVER ACAT-ID-MAX > OR IF 2DROP ACAT-S-INCOMPATIBLE EXIT THEN
    _ACB-ID-U ! _ACB-ID-A !
    _ACB-ID-A @ _ACB-ID-U @ _ACB-CAT @ ACAT-FIND-ID DUP IF
        _ACAT-BIND-LIVE-BUILTIN EXIT
    THEN DROP
    _ACB-CAT @ ACAT.COUNT @ 1+ _ACB-CAT @ _ACAT-ROOM ?DUP IF EXIT THEN
    _ACB-CAT @ _ACAT-COPY-LIVE>CAND
    _ACB-CAT @ ACAT.COUNT @ _ACB-CAT @ _ACAT-CAND-ENTRY
    _ACAT-FILL-CAND-BUILTIN DUP IF EXIT THEN DROP
    _ACB-CAT @ ACAT.COUNT @ 1+ _ACB-CAT @ _ACAT-COMMIT-CANDIDATE
    DUP IF EXIT THEN DROP
    _ACB-ID-A @ _ACB-ID-U @ _ACB-CAT @ ACAT-FIND-ID
    DUP 0= IF DROP ACAT-S-IO EXIT THEN _ACAT-BIND-LIVE-BUILTIN ;

VARIABLE _ACP-ID-A VARIABLE _ACP-ID-U
VARIABLE _ACP-T-A  VARIABLE _ACP-T-U
VARIABLE _ACP-V-A  VARIABLE _ACP-V-U
VARIABLE _ACP-M-A  VARIABLE _ACP-M-U
VARIABLE _ACP-FLAGS VARIABLE _ACP-CAT
VARIABLE _ACP-EXIST
VARIABLE _ACP-IDX
VARIABLE _ACP-OLD-FLAGS
VARIABLE _ACP-OLD-REASON
VARIABLE _ACP-OLD-DESC

: _ACAT-FILL-CAND-PACKAGE  ( entry -- status )
    DUP ACAT-ENTRY-SIZE 0 FILL DUP >R DROP
    _ACP-FLAGS @ _ACAT-F-KIND INVERT AND ACAT-F-PACKAGE OR R@ ACE.FLAGS !
    _ACP-ID-A @ _ACP-ID-U @ R@ ACE.ID 64 _ACAT-COPY-STRING 0= IF R> DROP ACAT-S-INVALID EXIT THEN
    _ACP-ID-U @ R@ ACE.ID-LEN !
    _ACP-T-A @ _ACP-T-U @ R@ ACE.TITLE 64 _ACAT-COPY-STRING 0= IF R> DROP ACAT-S-INVALID EXIT THEN
    _ACP-T-U @ R@ ACE.TITLE-LEN !
    _ACP-V-A @ _ACP-V-U @ R@ ACE.VERSION 32 _ACAT-COPY-STRING 0= IF R> DROP ACAT-S-INVALID EXIT THEN
    _ACP-V-U @ R@ ACE.VERSION-LEN !
    _ACP-M-A @ _ACP-M-U @ R@ ACE.MANIFEST 256 _ACAT-COPY-STRING 0= IF R> DROP ACAT-S-INVALID EXIT THEN
    _ACP-M-U @ R@ ACE.MANIFEST-LEN !
    ACAT-R-AVAILABLE R> ACE.STATE ! ACAT-S-OK ;

: ACAT-UPSERT-PACKAGE  ( ia iu ta tu va vu ma mu flags c -- status )
    _ACP-CAT ! _ACP-FLAGS ! _ACP-M-U ! _ACP-M-A !
    _ACP-V-U ! _ACP-V-A ! _ACP-T-U ! _ACP-T-A ! _ACP-ID-U ! _ACP-ID-A !
    _ACP-CAT @ ACAT-VALID? 0= IF ACAT-S-INVALID EXIT THEN
    _ACP-ID-U @ 0= _ACP-ID-U @ ACAT-ID-MAX > OR IF ACAT-S-INVALID EXIT THEN
    _ACP-T-U @ ACAT-TITLE-MAX > _ACP-V-U @ ACAT-VERSION-MAX > OR
    _ACP-M-U @ 0= OR _ACP-M-U @ ACAT-PATH-MAX > OR IF ACAT-S-INVALID EXIT THEN
    _ACP-FLAGS @ _ACAT-F-KIND INVERT AND ACAT-F-PACKAGE OR
    _ACAT-FLAGS-VALID? 0= IF ACAT-S-INVALID EXIT THEN
    _ACP-ID-A @ _ACP-ID-U @ _ACP-CAT @ ACAT-FIND-ID DUP _ACP-EXIST ! IF
        _ACP-EXIST @ ACE-PACKAGE? 0= IF ACAT-S-INCOMPATIBLE EXIT THEN
        _ACP-EXIST @ ACE.SLOT @ IF ACAT-S-BUSY EXIT THEN
        _ACP-EXIST @ _ACP-CAT @ _ACAT-LIVE-INDEX 0= IF
            DROP ACAT-S-NOT-FOUND EXIT
        THEN
        _ACP-IDX !
        \ Rebuild metadata without silently changing user policy.  Enabled,
        \ pinned, autostart, quarantine, and its reason survive an update.
        _ACP-EXIST @ ACE.FLAGS @ _ACP-OLD-FLAGS !
        _ACP-EXIST @ ACE.REASON @ _ACP-OLD-REASON !
        _ACP-EXIST @ ACE.DESC @ _ACP-OLD-DESC !
        _ACP-CAT @ _ACAT-COPY-LIVE>CAND
        _ACP-IDX @ _ACP-CAT @ _ACAT-CAND-ENTRY
        _ACAT-FILL-CAND-PACKAGE DUP IF EXIT THEN DROP
        _ACP-OLD-FLAGS @ _ACP-IDX @ _ACP-CAT @ _ACAT-CAND-ENTRY ACE.FLAGS !
        _ACP-OLD-REASON @ _ACP-IDX @ _ACP-CAT @ _ACAT-CAND-ENTRY ACE.REASON !
        _ACP-CAT @ ACAT.COUNT @ _ACP-CAT @ _ACAT-COMMIT-CANDIDATE
        DUP IF EXIT THEN DROP
        _ACP-OLD-DESC @ _ACP-CAT @ _ACAT-RELEASE-DESC
        ACAT-S-OK EXIT
    THEN
    _ACP-CAT @ ACAT.COUNT @ 1+ _ACP-CAT @ _ACAT-ROOM ?DUP IF EXIT THEN
    _ACP-CAT @ _ACAT-COPY-LIVE>CAND
    _ACP-CAT @ ACAT.COUNT @ _ACP-CAT @ _ACAT-CAND-ENTRY
    _ACAT-FILL-CAND-PACKAGE DUP IF EXIT THEN DROP
    _ACP-CAT @ ACAT.COUNT @ 1+ _ACP-CAT @ _ACAT-COMMIT-CANDIDATE ;

: ACAT-INSTALL-PACKAGE  ( ia iu ta tu va vu ma mu flags c -- status )
    ACAT-UPSERT-PACKAGE ;

\ =====================================================================
\  Lazy package resolution and runtime slot tracking
\ =====================================================================

: ACAT-RESOLVER!  ( xt context c -- )
    >R R@ ACAT-VALID? IF
        R@ ACAT.RESOLVE-CTX ! R> ACAT.RESOLVE-XT !
    ELSE
        R> DROP 2DROP
    THEN ;

VARIABLE _ACR-E
VARIABLE _ACR-CAT
VARIABLE _ACR-DESC
VARIABLE _ACR-STATUS

: _ACAT-RESOLVE-CALL  ( -- )
    _ACR-E @ _ACR-CAT @ ACAT.RESOLVE-CTX @
    _ACR-CAT @ ACAT.RESOLVE-XT @ EXECUTE
    _ACR-STATUS ! _ACR-DESC ! ;

: _ACAT-RESOLVE-DISCARD  ( -- )
    _ACR-DESC @ ?DUP IF
        _ACR-CAT @ _ACAT-RELEASE-DESC
        0 _ACR-DESC !
    THEN ;

: ACAT-RESOLVE  ( entry c -- desc status )
    _ACR-CAT ! _ACR-E !
    _ACR-CAT @ ACAT-VALID? 0= IF 0 ACAT-S-INVALID EXIT THEN
    _ACR-E @ _ACR-CAT @ _ACAT-LIVE-INDEX 0= IF DROP 0 ACAT-S-NOT-FOUND EXIT THEN DROP
    _ACR-E @ ACE-QUARANTINED? IF 0 ACAT-S-QUARANTINED EXIT THEN
    _ACR-E @ ACE-ENABLED? 0= IF 0 ACAT-S-DISABLED EXIT THEN
    _ACR-E @ ACE.DESC @ ?DUP IF ACAT-S-OK EXIT THEN
    _ACR-E @ ACE-BUILTIN? IF 0 ACAT-S-NOT-FOUND EXIT THEN
    _ACR-CAT @ ACAT.RESOLVE-XT @ 0= IF 0 ACAT-S-NO-RESOLVER EXIT THEN
    0 _ACR-DESC ! ACAT-S-RESOLVE _ACR-STATUS !
    ['] _ACAT-RESOLVE-CALL CATCH IF ACAT-S-RESOLVE _ACR-STATUS ! THEN
    _ACR-STATUS @ IF
        _ACAT-RESOLVE-DISCARD
        ACAT-R-FAILED _ACR-E @ ACE.STATE !
        _ACR-STATUS @ _ACR-E @ ACE.ERROR !
        0 _ACR-STATUS @ EXIT
    THEN
    _ACR-DESC @ APP-DESC-VALID? 0= IF
        _ACAT-RESOLVE-DISCARD
        ACAT-R-FAILED _ACR-E @ ACE.STATE !
        ACAT-S-INCOMPATIBLE _ACR-E @ ACE.ERROR !
        0 ACAT-S-INCOMPATIBLE EXIT
    THEN
    _ACR-DESC @ APP.COMP-DESC @ DUP COMP.ID-A @ SWAP COMP.ID-U @
    _ACR-E @ ACE-ID$ STR-STR= 0= IF
        _ACAT-RESOLVE-DISCARD
        ACAT-R-FAILED _ACR-E @ ACE.STATE !
        ACAT-S-INCOMPATIBLE _ACR-E @ ACE.ERROR !
        0 ACAT-S-INCOMPATIBLE EXIT
    THEN
    _ACR-DESC @ _ACR-E @ ACE.DESC !
    ACAT-R-LOADED _ACR-E @ ACE.STATE !
    0 _ACR-E @ ACE.ERROR !
    _ACR-DESC @ ACAT-S-OK ;

: ACAT-MARK-SLOT  ( slot-id entry c -- )
    >R R@ ACAT-VALID? 0= IF R> DROP 2DROP EXIT THEN
    DUP R@ _ACAT-LIVE-INDEX IF
        DROP ACE.SLOT !
    ELSE
        DROP 2DROP
    THEN R> DROP ;

VARIABLE _ACSC-ID
VARIABLE _ACSC-CAT

: ACAT-SLOT-CLOSED  ( slot-id c -- )
    _ACSC-CAT ! _ACSC-ID !
    _ACSC-CAT @ ACAT-VALID? 0= IF EXIT THEN
    _ACSC-CAT @ ACAT.COUNT @ 0 ?DO
        I _ACSC-CAT @ _ACAT-LIVE-ENTRY DUP ACE.SLOT @ _ACSC-ID @ = IF
            0 SWAP ACE.SLOT !
        ELSE DROP THEN
    LOOP ;

VARIABLE _ACPC-CAT
VARIABLE _ACPC-N

: ACAT-PINNED-COUNT  ( c -- n )
    DUP ACAT-VALID? 0= IF DROP 0 EXIT THEN _ACPC-CAT !
    0 _ACPC-N !
    _ACPC-CAT @ ACAT.COUNT @ 0 ?DO
        I _ACPC-CAT @ _ACAT-LIVE-ENTRY ACE-PINNED? IF 1 _ACPC-N +! THEN
    LOOP _ACPC-N @ ;
