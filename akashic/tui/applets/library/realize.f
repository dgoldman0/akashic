\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  library/realize.f - Library realizes a collection for a Practice
\ =====================================================================
\  A Practice may bind a Library collection: a resource of the owner
\  org.akashic.library, which the component org.akashic.library.applet
\  runs.  Enrollment asks this realize word to realize it
\  (runtime/practice-realize.f).  It opens Library's store in the home of
\  Library's stores (owner-runtime.f), making the store when the home
\  holds none, and looks for the collection the binding names, whose
\  identity is drawn from the Practice's identity and the binding's name,
\  so the binding finds the same collection each time.
\
\  When the store holds no such collection, the word makes it, titled
\  with the binding's label, with what the seed imports as its members.
\  The seed's locator names a file, or a folder whose files, those
\  directly in it, are taken in the order of their names; each becomes a
\  capture whose origin is that file, made through the service's own
\  import, so Library's format keeps its one writer.  A file must be
\  UTF-8 text: a .md file is Markdown, a .csv file CSV, any other plain
\  text, and its name is the capture's title.  A PDF, a file that starts
\  %PDF- (media/kind.f), becomes a capture of its text instead, read by
\  Akashic's PDF reader with each page's start a line "[page LABEL]"
\  (media/document-text.f): plain text whose origin is the PDF file,
\  flagged as the file's text (LIB-VFS-F-TEXT), with the file's size and
\  digest, so a citation names an exact capture revision and a page while
\  the PDF itself stays in its place.  Each capture's identity is
\  drawn from the binding and the file's path, so an enrollment that
\  stopped part of the way finds the captures it made.  A collection
\  already there is the person's and stays as it is.  The answer is the
\  collection's identity locator.
\
\  The image tool puts this module into an image's enrollment boot when
\  the image holds Library's package; Desk's image itself does not load
\  it.
\ =====================================================================

PROVIDED akashic-tui-library-realize

REQUIRE ../../../runtime/practice-realize.f
REQUIRE ../../../runtime/resource-ref.f
REQUIRE ../../../utils/fs/places.f
REQUIRE ../../../text/utf8.f
REQUIRE ../../../math/sha3.f
REQUIRE ../../../utils/memory-source-heap.f
REQUIRE ../../../media/kind.f
REQUIRE ../../../media/source.f
REQUIRE ../../../media/document-text.f
REQUIRE ../../../pdf/document.f
REQUIRE owner-runtime.f
REQUIRE collection-values.f
REQUIRE document-values.f
REQUIRE projection-adapter.f

\ The component Library's descriptor names (library.f), whose realize
\ word this is.
: _LBZ-COMPONENT$  ( -- a u ) S" org.akashic.library.applet" ;

VARIABLE _LBZ-REQ
VARIABLE _LBZ-RT           \ the owner runtime, or 0
VARIABLE _LBZ-NAMES        \ the seed folder's file names: a block, or 0
VARIABLE _LBZ-NAME-N
VARIABLE _LBZ-MEMBERS      \ the captures' identities, RID-SIZE each, or 0
VARIABLE _LBZ-MEMBER-N
VARIABLE _LBZ-BUF          \ the file being imported, or 0
VARIABLE _LBZ-LEN
VARIABLE _LBZ-TEXT?        \ whether the capture is the file's text: a PDF's
VARIABLE _LBZ-TEXT         \ that text, or 0
VARIABLE _LBZ-TEXT-CAP     \ and its block's size
VARIABLE _LBZ-TEXT-LEN
VARIABLE _LBZ-CA           \ the capture's content: the file, or its text
VARIABLE _LBZ-CU
VARIABLE _LBZ-FD
VARIABLE _LBZ-NA           \ the file's name: its title
VARIABLE _LBZ-NU
VARIABLE _LBZ-PU           \ the file's path in the import place
CREATE _LBZ-PATH VFS-PATH-MAX ALLOT
CREATE _LBZ-COLLECTION-ID RID-SIZE ALLOT
CREATE _LBZ-KEY RID-SIZE ALLOT

: _LBZ-ALIGNED  ( raw -- a ) 7 + -8 AND ;
CREATE _LBZ-READ-RAW LIBRARY-COLLECTION-READ-REQUEST-SIZE 7 + ALLOT
CREATE _LBZ-COLLECTION-RAW LIBPA-COLLECTION-SIZE 7 + ALLOT
CREATE _LBZ-NEW-RAW LIBPA-COLLECTION-SIZE 7 + ALLOT
CREATE _LBZ-CDRAFT-RAW LIBRARY-COLLECTION-INITIAL-DRAFT-SIZE 7 + ALLOT
CREATE _LBZ-CWRITE-RAW LIBRARY-COLLECTION-WRITE-REQUEST-SIZE 7 + ALLOT
CREATE _LBZ-ORIGIN-RAW LIB-ORIGIN-SIZE 7 + ALLOT
LIB-METADATA-FACT-HEADER-SIZE LIB-ORIGIN-SIZE + CONSTANT _LBZ-FACTS-U
CREATE _LBZ-FACTS-RAW _LBZ-FACTS-U 7 + ALLOT
CREATE _LBZ-DRAFT-RAW LIBRARY-DOCUMENT-INITIAL-DRAFT-SIZE 7 + ALLOT
CREATE _LBZ-ENTRY-RAW LIB-ENTRY-SIZE 7 + ALLOT
CREATE _LBZ-CONTENT-RAW LIB-CONTENT-SIZE 7 + ALLOT
CREATE _LBZ-RESULT-RAW LIB-ENTRY-SIZE 7 + ALLOT
CREATE _LBZ-CREATE-RAW LIBRARY-DOCUMENT-CREATE-REQUEST-SIZE 7 + ALLOT
CREATE _LBZ-REF-RAW RREF-SIZE 7 + ALLOT
: _LBZ-READ        ( -- request )    _LBZ-READ-RAW _LBZ-ALIGNED ;
: _LBZ-COLLECTION  ( -- collection ) _LBZ-COLLECTION-RAW _LBZ-ALIGNED ;
: _LBZ-NEW         ( -- collection ) _LBZ-NEW-RAW _LBZ-ALIGNED ;
: _LBZ-CDRAFT      ( -- draft )      _LBZ-CDRAFT-RAW _LBZ-ALIGNED ;
: _LBZ-CWRITE      ( -- request )    _LBZ-CWRITE-RAW _LBZ-ALIGNED ;
: _LBZ-ORIGIN      ( -- origin )     _LBZ-ORIGIN-RAW _LBZ-ALIGNED ;
: _LBZ-FACTS       ( -- facts )      _LBZ-FACTS-RAW _LBZ-ALIGNED ;
: _LBZ-DRAFT       ( -- draft )      _LBZ-DRAFT-RAW _LBZ-ALIGNED ;
: _LBZ-ENTRY       ( -- entry )      _LBZ-ENTRY-RAW _LBZ-ALIGNED ;
: _LBZ-CONTENT     ( -- content )    _LBZ-CONTENT-RAW _LBZ-ALIGNED ;
: _LBZ-RESULT      ( -- entry )      _LBZ-RESULT-RAW _LBZ-ALIGNED ;
: _LBZ-CREATE      ( -- request )    _LBZ-CREATE-RAW _LBZ-ALIGNED ;
: _LBZ-REF         ( -- ref )        _LBZ-REF-RAW _LBZ-ALIGNED ;

: _LBZ-SERVICE  ( -- service ) _LBZ-RT @ LIBRARY-RUNTIME-SERVICE ;
: _LBZ-WORK     ( -- work )    _LBZ-RT @ LIBRARY-RUNTIME-SERVICE-WORK ;

\ Refuses the request, saying WHY.
: _LBZ-REFUSE  ( why-a why-u -- status )
    _LBZ-REQ @ PRQ-WHY! PREALIZE-S-REFUSED ;

\ What a service status means for the request.
: _LBZ-STATUS  ( service-status -- status )
    CASE
        LIBRARY-SERVICE-S-OK OF PREALIZE-S-OK ENDOF
        LIBRARY-SERVICE-S-CAPACITY OF PREALIZE-S-NOMEM ENDOF
        LIBRARY-SERVICE-S-READ-ONLY OF
            S" the home of Library's stores is read-only" _LBZ-REFUSE ENDOF
        LIBRARY-SERVICE-S-NO-SPACE OF
            S" the volume has no room for Library's store" _LBZ-REFUSE ENDOF
        LIBRARY-SERVICE-S-CORRUPT OF S" Library's store is damaged" _LBZ-REFUSE ENDOF
        LIBRARY-SERVICE-S-FORMAT OF
            S" Library's store is in a format this Library does not read" _LBZ-REFUSE ENDOF
        LIBRARY-SERVICE-S-IDEMPOTENCY-MISMATCH OF
            S" another request already made what this binding names" _LBZ-REFUSE ENDOF
        >R PREALIZE-S-IO R>
    ENDCASE ;

\ DEST, an identity drawn from the Practice's identity, TAG, the
\ binding's name and PATH, a file's path in the import place, or none.
\ A binding's name holds no slash and a path starts with one, so the
\ name and the path cannot run into each other.
: _LBZ-DERIVE  ( path-a path-u tag-a tag-u dest -- )
    >R 2>R
    SHA3-256-BEGIN
    _LBZ-REQ @ PRQ.ID @ RID-SIZE SHA3-256-ADD
    2R> SHA3-256-ADD
    _LBZ-REQ @ PRQ-NAME$ SHA3-256-ADD
    DUP IF SHA3-256-ADD ELSE 2DROP THEN
    R> SHA3-256-END ;

\ ---------------------------------------------------------------------
\  The store
\ ---------------------------------------------------------------------

: _LBZ-RT-FREE  ( -- )
    _LBZ-RT @ ?DUP IF
        DUP LIBRARY-RUNTIME-CLOSE
        DUP LIBRARY-RUNTIME-SIZE 0 FILL LIBRARY-RUNTIME-SIZE XMEM-FREE-BLOCK
    THEN
    0 _LBZ-RT ! ;

\ Opens the store in HOME, making it when the home holds none.
: _LBZ-STORE  ( home -- status )
    LIBRARY-RUNTIME-SIZE XMEM-ALLOT? IF 2DROP PREALIZE-S-NOMEM EXIT THEN
    DUP LIBRARY-RUNTIME-SIZE 0 FILL _LBZ-RT !
    _LBZ-RT @ LIBRARY-RUNTIME-OPEN
    DUP LIBRARY-SERVICE-S-ABSENT = IF DROP _LBZ-RT @ LIBRARY-RUNTIME-MAKE THEN
    _LBZ-STATUS ;

\ Whether the store holds the collection, read into _LBZ-COLLECTION.
: _LBZ-FOUND?  ( -- found? status )
    _LBZ-READ LIBRARY-COLLECTION-READ-REQUEST-INIT
    _LBZ-COLLECTION-ID _LBZ-READ LSCRR.RID RID-COPY
    _LBZ-COLLECTION _LBZ-READ LSCRR.RESULT !
    _LBZ-READ _LBZ-SERVICE _LBZ-WORK LIBRARY-SERVICE-READ-COLLECTION
    DUP LIBRARY-SERVICE-S-OK = IF DROP -1 PREALIZE-S-OK EXIT THEN
    DUP LIBRARY-SERVICE-S-NOT-FOUND = IF DROP 0 PREALIZE-S-OK EXIT THEN
    0 SWAP _LBZ-STATUS ;

\ ---------------------------------------------------------------------
\  The seed's files
\ ---------------------------------------------------------------------
\  A folder's file names are copied into one block, a (name-a name-u)
\  pair for each, then the names, and sorted, so the captures are made
\  in the same order on every machine.

VARIABLE _LBZ-DIR
VARIABLE _LBZ-BYTES
VARIABLE _LBZ-AT

: _LBZ-NAME@  ( i -- a u ) 16 * _LBZ-NAMES @ + 2@ ;
: _LBZ-NAME!  ( a u i -- ) 16 * _LBZ-NAMES @ + 2! ;

\ Whether file name I sorts after name J.
: _LBZ-AFTER?  ( i j -- flag ) >R _LBZ-NAME@ R> _LBZ-NAME@ COMPARE 0> ;

: _LBZ-SORT  ( -- )
    _LBZ-NAME-N @ 1 ?DO
        I
        BEGIN DUP 0> WHILE
            DUP 1- OVER _LBZ-AFTER? 0= IF DROP 0 ELSE
                DUP _LBZ-NAME@ 2 PICK 1- _LBZ-NAME@ 4 PICK _LBZ-NAME!
                2 PICK 1- _LBZ-NAME! 1-
            THEN
        REPEAT
        DROP
    LOOP ;

\ Copies the names of the files directly in the folder DIR, an inode of
\ the import place.
: _LBZ-LIST  ( dir -- status )
    DUP _LBZ-DIR !
    DUP DUP D.OWNER @ _VFS-ENSURE-CHILDREN? IF
        DROP S" its seed's folder cannot be listed" _LBZ-REFUSE EXIT
    THEN
    0 _LBZ-NAME-N ! 0 _LBZ-BYTES !
    IN.CHILD @
    BEGIN ?DUP WHILE
        DUP IN.TYPE @ VFS-T-FILE = IF
            1 _LBZ-NAME-N +! DUP IN.NAME @ _VFS-STR-GET NIP _LBZ-BYTES +!
        THEN
        IN.SIBLING @
    REPEAT
    _LBZ-NAME-N @ 0= IF PREALIZE-S-OK EXIT THEN
    _LBZ-NAME-N @ 16 * _LBZ-BYTES @ + ALLOCATE IF DROP PREALIZE-S-NOMEM EXIT THEN
    _LBZ-NAMES !
    _LBZ-NAME-N @ 16 * _LBZ-NAMES @ + _LBZ-AT !
    0 _LBZ-DIR @ IN.CHILD @
    BEGIN ?DUP WHILE
        DUP IN.TYPE @ VFS-T-FILE = IF
            DUP IN.NAME @ _VFS-STR-GET                ( i in a u )
            TUCK _LBZ-AT @ SWAP CMOVE                 ( i in u )
            _LBZ-AT @ OVER 4 PICK _LBZ-NAME!
            _LBZ-AT +! SWAP 1+ SWAP
        THEN
        IN.SIBLING @
    REPEAT
    DROP _LBZ-SORT PREALIZE-S-OK ;

\ The path of file name A U in the seed's folder, in _LBZ-PATH.
: _LBZ-JOIN  ( a u -- status )
    _LBZ-REQ @ PRQ-PATH$                              ( a u pa pu )
    DUP 0> IF 2DUP + 1- C@ [CHAR] / = IF 1- THEN THEN
    2 PICK OVER + 1+ VFS-PATH-MAX > IF
        2DROP 2DROP S" a path in its seed's folder is too long" _LBZ-REFUSE EXIT
    THEN
    DUP _LBZ-PU ! _LBZ-PATH SWAP CMOVE
    [CHAR] / _LBZ-PATH _LBZ-PU @ + C! 1 _LBZ-PU +!
    DUP >R _LBZ-PATH _LBZ-PU @ + SWAP CMOVE R> _LBZ-PU +!
    PREALIZE-S-OK ;

\ ---------------------------------------------------------------------
\  A PDF's text
\ ---------------------------------------------------------------------
\  The PDF reader takes its working memory from the heap through a
\  memory source, and reads the file's bytes, already in memory, through
\  a media source.  Its text grows into _LBZ-TEXT, the block doubling as
\  it fills; memory is its only bound, as a capture's content has none.

CREATE _LBZ-MSRC-RAW MSRC-SIZE 7 + ALLOT
_LBZ-MSRC-RAW 7 + -8 AND CONSTANT _LBZ-MSRC
_LBZ-MSRC MSRC-HEAP-INIT
CREATE _LBZ-SRC-RAW MEDSRC-SIZE 7 + ALLOT
_LBZ-SRC-RAW 7 + -8 AND CONSTANT _LBZ-SRC

\ The appending word's answer when memory runs out.
-1 CONSTANT _LBZ-E-NOMEM

\ Room for NEED bytes of text.
: _LBZ-ROOM  ( need -- ior )
    DUP _LBZ-TEXT-CAP @ > 0= IF DROP 0 EXIT THEN
    _LBZ-TEXT-CAP @ 2* 4096 MAX MAX
    DUP ALLOCATE IF 2DROP _LBZ-E-NOMEM EXIT THEN    ( cap new )
    _LBZ-TEXT @ ?DUP IF
        DUP 2 PICK _LBZ-TEXT-LEN @ CMOVE FREE
    THEN
    _LBZ-TEXT ! _LBZ-TEXT-CAP !  0 ;

\ Appends one piece of the PDF's text (DOC-TEXT-EACH).
: _LBZ-APPEND  ( a u context -- ior )
    DROP DUP _LBZ-TEXT-LEN @ + _LBZ-ROOM ?DUP IF NIP NIP EXIT THEN
    _LBZ-TEXT @ _LBZ-TEXT-LEN @ + SWAP DUP _LBZ-TEXT-LEN +! CMOVE  0 ;

: _LBZ-TEXT-FREE  ( -- )
    _LBZ-TEXT @ ?DUP IF FREE THEN
    0 _LBZ-TEXT ! 0 _LBZ-TEXT-CAP ! 0 _LBZ-TEXT-LEN ! ;

\ The text of the PDF in _LBZ-BUF, which becomes the capture's content.
: _LBZ-PDF-TEXT  ( -- status )
    _LBZ-TEXT-FREE
    _LBZ-BUF @ _LBZ-LEN @ _LBZ-SRC MEDSRC-MEMORY
    _LBZ-SRC PDF-DOC-READER _LBZ-MSRC ['] _LBZ-APPEND 0 DOC-TEXT-EACH
    _LBZ-SRC MEDSRC-RELEASE
    CASE
        DOC-S-OK OF PREALIZE-S-OK ENDOF
        DOC-S-LOCKED OF S" a PDF of its seed needs a password" _LBZ-REFUSE ENDOF
        DOC-S-MEMORY OF PREALIZE-S-NOMEM ENDOF
        _LBZ-E-NOMEM OF PREALIZE-S-NOMEM ENDOF
        >R S" a PDF of its seed cannot be read" _LBZ-REFUSE R>
    ENDCASE
    ?DUP IF EXIT THEN
    _LBZ-TEXT-LEN @ 0= IF S" a PDF of its seed holds no text" _LBZ-REFUSE EXIT THEN
    _LBZ-TEXT @ _LBZ-TEXT-LEN @ UTF8-VALID? 0= IF
        S" a PDF of its seed gives text that is not UTF-8" _LBZ-REFUSE EXIT
    THEN
    _LBZ-TEXT @ _LBZ-CA !  _LBZ-TEXT-LEN @ _LBZ-CU !  -1 _LBZ-TEXT? !
    PREALIZE-S-OK ;

\ ---------------------------------------------------------------------
\  A file
\ ---------------------------------------------------------------------

\ Reads the file at _LBZ-PATH whole into _LBZ-BUF and _LBZ-LEN; the
\ capture's content is the file, or a PDF's text.
: _LBZ-READ-FILE  ( -- status )
    0 _LBZ-TEXT? !
    _LBZ-PATH _LBZ-PU @ VFS-FF-READ _LBZ-REQ @ PRQ.IMPORT @ PLACE-OPEN IF
        DROP S" a file of its seed cannot be read" _LBZ-REFUSE EXIT
    THEN
    _LBZ-FD !
    _LBZ-FD @ VFS-SIZE DUP _LBZ-LEN !
    0= IF _LBZ-FD @ VFS-CLOSE S" a file of its seed is empty" _LBZ-REFUSE EXIT THEN
    _LBZ-LEN @ ALLOCATE IF DROP _LBZ-FD @ VFS-CLOSE PREALIZE-S-NOMEM EXIT THEN
    _LBZ-BUF !
    _LBZ-BUF @ _LBZ-LEN @ _LBZ-FD @ VFS-READ-EXACT
    _LBZ-FD @ VFS-CLOSE
    IF S" a file of its seed cannot be read" _LBZ-REFUSE EXIT THEN
    _LBZ-BUF @ _LBZ-LEN @ MEDIA-SNIFF-BYTES MIN _LBZ-NA @ _LBZ-NU @ MEDIA-KIND
    MEDIA-K-PDF = IF _LBZ-PDF-TEXT EXIT THEN
    _LBZ-BUF @ _LBZ-LEN @ UTF8-VALID? 0= IF
        S" a file of its seed is not UTF-8 text" _LBZ-REFUSE EXIT
    THEN
    _LBZ-BUF @ _LBZ-CA !  _LBZ-LEN @ _LBZ-CU !
    PREALIZE-S-OK ;

: _LBZ-BUF-FREE  ( -- )
    _LBZ-BUF @ ?DUP IF FREE THEN 0 _LBZ-BUF !
    _LBZ-TEXT-FREE ;

\ The media type a file's name says: Markdown, CSV, or plain text; a
\ PDF's text is plain text.
: _LBZ-MEDIA  ( -- media )
    _LBZ-TEXT? @ IF LIB-MEDIA-TEXT-PLAIN EXIT THEN
    _LBZ-NA @ _LBZ-NU @
    2DUP S" .md" STR-ENDS? IF 2DROP LIB-MEDIA-TEXT-MARKDOWN EXIT THEN
    S" .csv" STR-ENDS? IF LIB-MEDIA-TEXT-CSV EXIT THEN
    LIB-MEDIA-TEXT-PLAIN ;

\ The capture's origin: the file, as /<place>/<path>, with its bytes'
\ size and digest; flagged as the file's text when the capture is a
\ PDF's text rather than a snapshot of the bytes.
: _LBZ-ORIGIN!  ( -- status )
    _LBZ-ORIGIN LIB-ORIGIN-INIT
    LIB-ORIGIN-VFS-SNAPSHOT _LBZ-ORIGIN LIBO.KIND !
    _LBZ-TEXT? @ IF LIB-VFS-F-TEXT _LBZ-ORIGIN LIBO.VFS LIBV.FLAGS ! THEN
    _LBZ-REQ @ PRQ.IMPORT @ PLACE-NAME                ( na nu )
    DUP _LBZ-PU @ + 1+ LIB-VFS-PATH-MAX > IF
        2DROP S" a path in its seed is too long for a capture's origin" _LBZ-REFUSE EXIT
    THEN
    [CHAR] / _LBZ-ORIGIN LIBO.VFS LIBV.PATH C!
    DUP >R _LBZ-ORIGIN LIBO.VFS LIBV.PATH 1+ SWAP CMOVE
    _LBZ-PATH _LBZ-ORIGIN LIBO.VFS LIBV.PATH 1+ R@ + _LBZ-PU @ CMOVE
    R> 1+ _LBZ-PU @ + _LBZ-ORIGIN LIBO.VFS LIBV.PATH-U !
    _LBZ-LEN @ _LBZ-ORIGIN LIBO.VFS LIBV.CONTENT-U !
    _LBZ-BUF @ _LBZ-LEN @ _LBZ-ORIGIN LIBO.VFS LIBV.CONTENT-DIGEST SHA3-256-HASH
    QLOC-DK-PROJECTION-CONTENT _LBZ-ORIGIN LIBO.VFS LIBV.DIGEST-KIND !
    _LBZ-FACTS _LBZ-FACTS-U 0 FILL
    LIB-METADATA-FACT-ORIGIN _LBZ-FACTS LIBMF.KIND !
    LIB-ORIGIN-SIZE _LBZ-FACTS LIBMF.PAYLOAD-U !
    _LBZ-ORIGIN _LBZ-FACTS LIBMF.PAYLOAD LIB-ORIGIN-SIZE MOVE
    PREALIZE-S-OK ;

\ Imports the file read into _LBZ-BUF, named _LBZ-NA _LBZ-NU, at the
\ path in _LBZ-PATH, as a capture of _LBZ-CA _LBZ-CU; its identity goes
\ into the members.
: _LBZ-CAPTURE  ( -- status )
    _LBZ-NU @ LIB-TITLE-MAX > IF
        S" a file name of its seed is longer than a title's 128 bytes" _LBZ-REFUSE EXIT
    THEN
    _LBZ-ORIGIN! ?DUP IF EXIT THEN
    _LBZ-DRAFT LIBRARY-DOCUMENT-INITIAL-DRAFT-INIT
    _LBZ-PATH _LBZ-PU @ S" akashic.library.realize.capture-resource.v1"
        _LBZ-DRAFT LSDID.ID _LBZ-DERIVE
    _LBZ-PATH _LBZ-PU @ S" akashic.library.realize.capture-operation.v1"
        _LBZ-DRAFT LSDID.OPERATION-KEY _LBZ-DERIVE
    LIB-KIND-CAPTURE _LBZ-DRAFT LSDID.KIND !
    _LBZ-MEDIA _LBZ-DRAFT LSDID.MEDIA !
    _LBZ-WORK LIBRARY-SERVICE-NEXT-MUTATION@ DUP 0< IF
        DROP LIBRARY-SERVICE-S-CONFLICT _LBZ-STATUS EXIT
    THEN
    _LBZ-DRAFT LSDID.MUTATION-SEQUENCE !
    _LBZ-CA @ _LBZ-DRAFT LSDID.CONTENT-A ! _LBZ-CU @ _LBZ-DRAFT LSDID.CONTENT-U !
    _LBZ-NU @ _LBZ-DRAFT LSDID.TITLE-U !
    _LBZ-NA @ _LBZ-DRAFT LSDID.TITLE _LBZ-NU @ CMOVE
    _LBZ-FACTS _LBZ-FACTS-U _LBZ-DRAFT LIBRARY-DOCUMENT-INITIAL-DRAFT-FACTS!
        ?DUP IF _LBZ-STATUS EXIT THEN
    _LBZ-DRAFT _LBZ-ENTRY _LBZ-CONTENT LIBRARY-SERVICE-PREPARE-CAPTURE-IMPORT
        ?DUP IF _LBZ-STATUS EXIT THEN
    _LBZ-CREATE LIBRARY-DOCUMENT-CREATE-REQUEST-INIT
    _LBZ-ENTRY _LBZ-CREATE LSDCR.ENTRY !
    _LBZ-CONTENT _LBZ-CREATE LSDCR.CONTENT !
    _LBZ-DRAFT LSDID.FACTS-A @ _LBZ-CREATE LSDCR.FACTS-A !
    _LBZ-DRAFT LSDID.FACTS-U @ _LBZ-CREATE LSDCR.FACTS-U !
    _LBZ-WORK LIBRARY-SERVICE-LOGICAL-GENERATION@ _LBZ-CREATE LSDCR.EXPECTED-LOGICAL !
    _LBZ-RESULT _LBZ-CREATE LSDCR.RESULT !
    _LBZ-CREATE _LBZ-SERVICE _LBZ-WORK LIBRARY-SERVICE-IMPORT-CAPTURE
        ?DUP IF _LBZ-STATUS EXIT THEN
    _LBZ-RESULT LIBE.ID _LBZ-MEMBERS @ _LBZ-MEMBER-N @ RID-SIZE * + RID-COPY
    1 _LBZ-MEMBER-N +!
    PREALIZE-S-OK ;

\ Reads and imports the file at _LBZ-PATH named A U.
: _LBZ-ONE  ( a u -- status )
    _LBZ-NU ! _LBZ-NA !
    _LBZ-READ-FILE ?DUP IF _LBZ-BUF-FREE EXIT THEN
    _LBZ-CAPTURE _LBZ-BUF-FREE ;

\ Whether the member identity at I sorts after the one at J.
: _LBZ-MEMBER  ( i -- rid ) RID-SIZE * _LBZ-MEMBERS @ + ;
: _LBZ-M-AFTER?  ( i j -- flag )
    >R _LBZ-MEMBER RID-SIZE R> _LBZ-MEMBER RID-SIZE COMPARE 0> ;

\ Sorts the members' identities, the order a collection keeps them in.
: _LBZ-MEMBERS-SORT  ( -- )
    _LBZ-MEMBER-N @ 1 ?DO
        I
        BEGIN DUP 0> WHILE
            DUP 1- OVER _LBZ-M-AFTER? 0= IF DROP 0 ELSE
                DUP _LBZ-MEMBER _LBZ-KEY RID-COPY
                DUP 1- _LBZ-MEMBER OVER _LBZ-MEMBER RID-COPY
                _LBZ-KEY OVER 1- _LBZ-MEMBER RID-COPY 1-
            THEN
        REPEAT
        DROP
    LOOP ;

\ Imports what the seed names, the members of the new collection.
: _LBZ-SEED  ( -- status )
    0 _LBZ-MEMBER-N !
    _LBZ-REQ @ PRQ-PATH$ NIP 0= IF PREALIZE-S-OK EXIT THEN
    _LBZ-REQ @ PRQ.IMPORT @ 0= IF S" its seed's place cannot be read" _LBZ-REFUSE EXIT THEN
    _LBZ-REQ @ PRQ-PATH$ _LBZ-REQ @ PRQ.IMPORT @ PLACE-RESOLVE IF
        DROP S" its seed is not in its place" _LBZ-REFUSE EXIT
    THEN
    DUP IN.TYPE @ VFS-T-DIR = IF
        _LBZ-LIST ?DUP IF EXIT THEN
        _LBZ-NAME-N @ 0= IF PREALIZE-S-OK EXIT THEN
        _LBZ-NAME-N @ RID-SIZE * ALLOCATE IF DROP PREALIZE-S-NOMEM EXIT THEN
        _LBZ-MEMBERS !
        _LBZ-NAME-N @ 0 ?DO
            I _LBZ-NAME@ _LBZ-JOIN ?DUP IF UNLOOP EXIT THEN
            I _LBZ-NAME@ _LBZ-ONE ?DUP IF UNLOOP EXIT THEN
        LOOP
        _LBZ-MEMBERS-SORT PREALIZE-S-OK EXIT
    THEN
    IN.TYPE @ VFS-T-FILE <> IF S" its seed is not a file or a folder" _LBZ-REFUSE EXIT THEN
    RID-SIZE ALLOCATE IF DROP PREALIZE-S-NOMEM EXIT THEN _LBZ-MEMBERS !
    _LBZ-REQ @ PRQ-PATH$ DUP VFS-PATH-MAX > IF
        2DROP S" its seed's path is too long" _LBZ-REFUSE EXIT
    THEN
    DUP _LBZ-PU ! _LBZ-PATH SWAP CMOVE
    \ The file's name: what follows the path's last slash.
    _LBZ-PU @ BEGIN DUP 0> WHILE
        DUP 1- _LBZ-PATH + C@ [CHAR] / = IF
            _LBZ-PATH OVER + _LBZ-PU @ ROT - _LBZ-ONE EXIT
        THEN
        1-
    REPEAT
    DROP _LBZ-PATH _LBZ-PU @ _LBZ-ONE ;

\ ---------------------------------------------------------------------
\  The collection
\ ---------------------------------------------------------------------

\ Makes the collection, titled with the binding's label, with the
\ captures as its members.
: _LBZ-MAKE  ( -- status )
    _LBZ-CDRAFT LIBRARY-COLLECTION-INITIAL-DRAFT-INIT
    _LBZ-COLLECTION-ID _LBZ-CDRAFT LSCID.ID RID-COPY
    0 0 S" akashic.library.realize.collection-operation.v1"
        _LBZ-CDRAFT LSCID.OPERATION-KEY _LBZ-DERIVE
    _LBZ-WORK LIBRARY-SERVICE-NEXT-MUTATION@ DUP 0< IF
        DROP LIBRARY-SERVICE-S-CONFLICT _LBZ-STATUS EXIT
    THEN
    _LBZ-CDRAFT LSCID.MUTATION-SEQUENCE !
    _LBZ-MEMBERS @ _LBZ-CDRAFT LSCID.MEMBERS-A !
    _LBZ-MEMBER-N @ _LBZ-CDRAFT LSCID.MEMBER-N !
    _LBZ-REQ @ PRQ-LABEL$ DUP _LBZ-CDRAFT LSCID.TITLE-U !
    _LBZ-CDRAFT LSCID.TITLE SWAP CMOVE
    _LBZ-CDRAFT _LBZ-NEW LIBRARY-SERVICE-PREPARE-COLLECTION-CREATE
        ?DUP IF _LBZ-STATUS EXIT THEN
    _LBZ-CWRITE LIBRARY-COLLECTION-WRITE-REQUEST-INIT
    _LBZ-NEW _LBZ-CWRITE LSCWR.COLLECTION !
    _LBZ-MEMBERS @ _LBZ-CWRITE LSCWR.MEMBERS !
    _LBZ-MEMBER-N @ _LBZ-CWRITE LSCWR.MEMBER-N !
    _LBZ-WORK LIBRARY-SERVICE-LOGICAL-GENERATION@ _LBZ-CWRITE LSCWR.EXPECTED-LOGICAL !
    0 _LBZ-CWRITE LSCWR.EXPECTED-REVISION !
    _LBZ-COLLECTION _LBZ-CWRITE LSCWR.RESULT !
    _LBZ-CWRITE _LBZ-SERVICE _LBZ-WORK LIBRARY-SERVICE-CREATE-COLLECTION
    _LBZ-STATUS ;

\ Finds the collection, or makes it with the seed's captures.
: _LBZ-COLLECTION!  ( -- status )
    0 0 S" akashic.library.realize.collection-resource.v1"
        _LBZ-COLLECTION-ID _LBZ-DERIVE
    _LBZ-FOUND? ?DUP IF NIP EXIT THEN
    IF PREALIZE-S-OK EXIT THEN
    _LBZ-SEED ?DUP IF EXIT THEN
    _LBZ-MAKE ;

: _LBZ-FREE  ( -- )
    _LBZ-RT-FREE _LBZ-BUF-FREE
    _LBZ-NAMES @ ?DUP IF FREE THEN 0 _LBZ-NAMES ! 0 _LBZ-NAME-N !
    _LBZ-MEMBERS @ ?DUP IF FREE THEN 0 _LBZ-MEMBERS ! 0 _LBZ-MEMBER-N ! ;

\ LIBRARY-REALIZE ( request -- status )
\   Realizes the collection the request's binding names.
: LIBRARY-REALIZE  ( request -- status )
    _LBZ-REQ !
    0 _LBZ-RT ! 0 _LBZ-BUF ! 0 _LBZ-NAMES ! 0 _LBZ-MEMBERS !
    0 _LBZ-TEXT ! 0 _LBZ-TEXT-CAP ! 0 _LBZ-TEXT-LEN !
    _LBZ-REQ @ PRQ-OWNER$ LIBRARY-PROJECTION-OWNER$ STR-STR= 0= IF
        S" Library realizes collections, whose owner is org.akashic.library" _LBZ-REFUSE EXIT
    THEN
    _LBZ-REQ @ PRQ-URL$ NIP IF
        S" a collection's seed is a file or a folder it imports, not a URL" _LBZ-REFUSE EXIT
    THEN
    _LBZ-REQ @ PRQ-LABEL$ NIP LIB-COLLECTION-TITLE-MAX > IF
        S" its label is longer than a collection title's 64 bytes" _LBZ-REFUSE EXIT
    THEN
    _LBZ-REQ @ PRQ-HOME ?DUP 0= IF S" Library's stores have no home" _LBZ-REFUSE EXIT THEN
    _LBZ-STORE ?DUP IF _LBZ-FREE EXIT THEN
    \ The work over the open store is one call over its repository, which
    \ checks the repository whole once.  _LBZ-FREE's close zero-fills the
    \ runtime, the repository's work with it, which ends the call.
    _LBZ-RT @ LIBRARY-RUNTIME-REPOSITORY-WORK LIBRARY-REPOSITORY-CALL-BEGIN
    _LBZ-COLLECTION! ?DUP IF _LBZ-FREE EXIT THEN
    _LBZ-FREE
    _LBZ-REF RREF-INIT
    _LBZ-COLLECTION-ID _LBZ-REF RREF.ID RID-COPY
    LIBRARY-PROJECTION-OWNER$ _LBZ-REF _LBZ-REQ @ PRQ.LOCATOR QLOC-IDENTITY!
    IF S" its locator cannot be made" _LBZ-REFUSE ELSE PREALIZE-S-OK THEN ;

_LBZ-COMPONENT$ ' LIBRARY-REALIZE PREALIZE-REGISTER
