\ Contracts for staged mutations that reuse pages.  Repeated edits keep the
\ page file bounded.  A crash before each publication of a mutation that
\ spans several leaves a root that the warm reload and a cold open both
\ accept, without the document; cleaning up what the mutation left, and a
\ crash during that cleanup, leave accepted roots too, and the retry
\ succeeds.

PROVIDED akashic-library-stage-l12-contracts

VARIABLE _LS12-checks
VARIABLE _LS12-fails
VARIABLE _LS12-depth
VARIABLE _LS12-arena
VARIABLE _LS12-vfs
VARIABLE _LS12-ior
VARIABLE _LS12-armed
VARIABLE _LS12-syncs
VARIABLE _LS12-target
VARIABLE _LS12-g0
VARIABLE _LS12-publications
VARIABLE _LS12-rid
VARIABLE _LS12-k
VARIABLE _LS12-size0
VARIABLE _LS12-size2
VARIABLE _LS12-size6

CREATE _LS12-ops VFS-OPS-SIZE ALLOT
CREATE _LS12-binding VFS-BINDING-DESC-SIZE ALLOT
CREATE _LS12-identity PERSIST-IDENTITY-SIZE ALLOT
CREATE _LS12-bootstrap RID-SIZE ALLOT
LIBPA-RECORD-MAX PERSIST-RECORD-HEADER-SIZE + CONSTANT _LS12-buffer-u
8192 CONSTANT _LS12-audit-map-u

CREATE _LS12-store PSTORE-SIZE ALLOT
CREATE _LS12-pwork PSTORE-WORK-SIZE ALLOT
_LS12-buffer-u XBUF _LS12-buffer
CREATE _LS12-adapter LIBPA-SIZE ALLOT
CREATE _LS12-objects OBJS-SIZE ALLOT
LIBPA-INDEX-WORK-SIZE XBUF _LS12-work
_LS12-audit-map-u XBUF _LS12-audit-map
GUARD _LS12-guard

CREATE _LS12-store-c PSTORE-SIZE ALLOT
CREATE _LS12-pwork-c PSTORE-WORK-SIZE ALLOT
_LS12-buffer-u XBUF _LS12-buffer-c
CREATE _LS12-adapter-c LIBPA-SIZE ALLOT
LIBPA-INDEX-WORK-SIZE XBUF _LS12-work-c
_LS12-audit-map-u XBUF _LS12-audit-map-c
GUARD _LS12-guard-c

CREATE _LS12-draft LIBRARY-DOCUMENT-INITIAL-DRAFT-SIZE ALLOT
CREATE _LS12-entry LIB-ENTRY-SIZE ALLOT
CREATE _LS12-entry-out LIB-ENTRY-SIZE ALLOT
CREATE _LS12-entry-next LIB-ENTRY-SIZE ALLOT
CREATE _LS12-entry-read LIB-ENTRY-SIZE ALLOT
CREATE _LS12-content LIB-CONTENT-SIZE ALLOT
CREATE _LS12-content-next LIB-CONTENT-SIZE ALLOT
CREATE _LS12-current LIBPA-CONTENT-DESCRIPTOR-SIZE ALLOT
12 CONSTANT _LS12-text-u
CREATE _LS12-text _LS12-text-u ALLOT
\ A text of distinct words, so that its create spans several
\ transactions: "w000 w001 ...", five bytes a word.  Each byte adds search
\ postings, so the text is no longer than three publications need.
12 CONSTANT _LS12-words
_LS12-words 5 * CONSTANT _LS12-wide-u
CREATE _LS12-wide _LS12-wide-u ALLOT
CREATE _LS12-read-rid RID-SIZE ALLOT

: _LS12-assert  ( flag -- )
    1 _LS12-checks +!
    0= IF
        1 _LS12-fails +!
        ." LIBRARY STAGE L12 ASSERT " _LS12-checks @ . CR
    THEN ;

: _LS12-status  ( actual expected -- )
    2DUP <> IF
        ." LIBRARY STAGE L12 STATUS actual/expected "
        2DUP SWAP . . CR
    THEN
    = _LS12-assert ;

: _LS12-stack  ( -- )
    DEPTH _LS12-depth @ = DUP 0= IF
        ." LIBRARY STAGE L12 STACK " .S CR
    THEN
    _LS12-assert ;

\ The store fails the data sync of the TARGET-th commit after arming: that
\ commit has no effect, and the one before it is what a crash would leave.
: _LS12-fault  ( point ordinal context -- status )
    2DROP
    _LS12-armed @ 0= IF DROP PERSIST-S-OK EXIT THEN
    PERSIST-FAULT-DATA-SYNCED <> IF PERSIST-S-OK EXIT THEN
    1 _LS12-syncs +!
    _LS12-syncs @ _LS12-target @ = IF
        0 _LS12-armed ! PERSIST-S-FAULT
    ELSE
        PERSIST-S-OK
    THEN ;

: _LS12-arm  ( k -- ) _LS12-target ! 0 _LS12-syncs ! -1 _LS12-armed ! ;

: _LS12-pages  ( -- bytes )
    S" /ls12-pages" _LS12-vfs @ VFS-RESOLVE? IF DROP -1 EXIT THEN
    IN.SIZE-LO @ ;

: _LS12-paths  ( -- page-a page-u seg-a seg-u ra-a ra-u rb-a rb-u )
    S" /ls12-pages" S" /ls12-segment" S" /ls12-root-a" S" /ls12-root-b" ;

: _LS12-setup  ( -- )
    VFS-RAM-OPS _LS12-ops VFS-OPS-SIZE MOVE
    VFS-RAM-BINDING _LS12-binding VFS-BINDING-DESC-SIZE MOVE
    _LS12-ops _LS12-binding VB.OPS !
    67108864 A-XMEM ARENA-NEW DUP 0= _LS12-assert DROP _LS12-arena !
    _LS12-arena @ _LS12-binding 0 VFS-NEW _LS12-ior ! _LS12-vfs !
    _LS12-ior @ 0= _LS12-assert
    _LS12-identity PERSIST-IDENTITY-SIZE 0x5C FILL
    _LS12-bootstrap RID-SIZE 0xB3 FILL
    0 _LS12-armed !
    _LS12-paths _LS12-identity LIBPA-RECORD-MAX _LS12-vfs @ 0 0
    _LS12-guard ['] _LS12-fault 0 _LS12-store PSTORE-INIT
        PERSIST-S-OK _LS12-status
    _LS12-buffer _LS12-buffer-u _LS12-pwork
        PSTORE-WORK-INIT PERSIST-S-OK _LS12-status
    S" /ls12-objects" S" /ls12-packs" 16 4096 _LS12-vfs @ _LS12-objects
        OBJS-INIT PERSIST-S-OK _LS12-status
    _LS12-store _LS12-objects _LS12-adapter LIBPA-INIT
        LIBPA-S-OK _LS12-status
    _LS12-audit-map _LS12-audit-map-u _LS12-pwork _LS12-adapter _LS12-work
        LIBPA-INDEX-WORK-INIT LIBPA-S-OK _LS12-status
    _LS12-objects _LS12-work LIBPA-INDEX-OBJECTS-WORK OBJS-PREPARE
        PERSIST-S-OK _LS12-status
    _LS12-store _LS12-pwork PSTORE-PROVISION PERSIST-S-OK _LS12-status
    _LS12-adapter _LS12-work LIBPA-INDEX-OPEN LIBPA-S-ABSENT _LS12-status
    _LS12-bootstrap _LS12-adapter _LS12-work LIBPA-INDEX-PROVISION
        LIBPA-S-OK _LS12-status
    _LS12-stack ;

\ A second descriptor opens the same files from cold, as recovery does.
: _LS12-cold-open  ( -- status )
    _LS12-paths _LS12-identity LIBPA-RECORD-MAX _LS12-vfs @ 0 0
    _LS12-guard-c 0 0 _LS12-store-c PSTORE-INIT PERSIST-S-OK _LS12-status
    _LS12-buffer-c _LS12-buffer-u _LS12-pwork-c
        PSTORE-WORK-INIT PERSIST-S-OK _LS12-status
    _LS12-store-c _LS12-objects _LS12-adapter-c LIBPA-INIT
        LIBPA-S-OK _LS12-status
    _LS12-audit-map-c _LS12-audit-map-u _LS12-pwork-c _LS12-adapter-c _LS12-work-c
        LIBPA-INDEX-WORK-INIT LIBPA-S-OK _LS12-status
    _LS12-store-c _LS12-pwork-c PSTORE-PROVISION PERSIST-S-OK _LS12-status
    _LS12-adapter-c _LS12-work-c LIBPA-INDEX-OPEN ;

\ The cold open accepts the root and agrees with the warm view on whether
\ an unfinished mutation retains pages.
: _LS12-cold-agrees  ( -- )
    _LS12-cold-open LIBPA-S-OK _LS12-status
    _LS12-work-c _LIBPIX-MUTATION-ACTIVE?
        _LS12-work _LIBPIX-MUTATION-ACTIVE? = _LS12-assert ;

\ A 12-byte text that names RID and variant N.
: _LS12-text!  ( n rid -- )
    S" Kept r00 v00" _LS12-text SWAP MOVE
    100 MOD 10 /MOD 48 + _LS12-text 6 + C! 48 + _LS12-text 7 + C!
    100 MOD 10 /MOD 48 + _LS12-text 10 + C! 48 + _LS12-text 11 + C! ;

: _LS12-wide!  ( -- )
    _LS12-words 0 DO
        I 5 * _LS12-wide +
        119 OVER C!
        I 10 /MOD 10 /MOD
        48 + 3 PICK 1+ C!
        48 + 2 PICK 2 + C!
        48 + OVER 3 + C!
        32 SWAP 4 + C!
    LOOP ;

: _LS12-create  ( rid text-a text-u -- status )
    ROT DUP _LS12-rid !
    _LS12-draft LIBRARY-DOCUMENT-INITIAL-DRAFT-INIT
    _LS12-draft LSDID.OPERATION-KEY RID-CLEAR
    DUP 4096 + _LS12-draft LSDID.OPERATION-KEY !
    _LS12-draft LSDID.ID RID-CLEAR
    _LS12-draft LSDID.ID !
    LIB-KIND-MANAGED-DOCUMENT _LS12-draft LSDID.KIND !
    LIB-MEDIA-TEXT-PLAIN _LS12-draft LSDID.MEDIA !
    _LS12-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+
        _LS12-draft LSDID.MUTATION-SEQUENCE !
    _LS12-draft LSDID.CONTENT-U !
    _LS12-draft LSDID.CONTENT-A !
    S" s" DUP _LS12-draft LSDID.TITLE-U !
    _LS12-draft LSDID.TITLE SWAP MOVE
    0 0 _LS12-draft LIBRARY-DOCUMENT-INITIAL-DRAFT-FACTS!
        _LIBDV-S-OK _LS12-status
    _LS12-draft _LS12-entry _LS12-content
        LIBRARY-SERVICE-PREPARE-MANAGED-CREATE _LIBDV-S-OK _LS12-status
    _LS12-entry _LS12-content 0 0
    _LS12-work LIBPA-INDEX-LOGICAL-GENERATION@ _LS12-entry-out
    _LS12-adapter _LS12-work LIBPA-DOCUMENT-CREATE-EXACT ;

: _LS12-create-wide  ( rid -- status ) _LS12-wide _LS12-wide-u _LS12-create ;

: _LS12-create-short  ( rid -- status )
    0 OVER _LS12-text! _LS12-text _LS12-text-u _LS12-create ;

\ Whether document RID reads back, warm.
: _LS12-read  ( rid -- status )
    _LS12-read-rid RID-CLEAR _LS12-read-rid !
    _LS12-read-rid _LS12-entry-read _LS12-current
        _LS12-adapter _LS12-work LIBPA-DOCUMENT-READ ;

\ The wide create spans intermediate publications.
: _LS12-baseline  ( -- )
    _LS12-wide!
    _LS12-store PSTORE-GENERATION@ _LS12-g0 !
    2 _LS12-create-wide LIBPA-S-OK _LS12-status
    _LS12-store PSTORE-GENERATION@ _LS12-g0 @ - _LS12-publications !
    ." LIBRARY STAGE L12 PUBLICATIONS " _LS12-publications @ . CR
    _LS12-publications @ 2 > _LS12-assert
    _LS12-work _LIBPIX-MUTATION-ACTIVE? 0= _LS12-assert
    _LS12-stack ;

\ Replace the short document's text with variant N.
: _LS12-edit  ( n -- status )
    _LS12-rid @ _LS12-text!
    _LS12-entry-out _LS12-text _LS12-text-u
    _LS12-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+
    _LS12-entry-next _LS12-content-next
        LIBRARY-SERVICE-PREPARE-CONTENT-NEXT _LIBDV-S-OK _LS12-status
    _LS12-entry-next _LS12-content-next
    _LS12-work LIBPA-INDEX-LOGICAL-GENERATION@
    _LS12-entry-out LIBE.DOMAIN-REVISION @
    _LS12-entry _LS12-adapter _LS12-work
        LIBPA-DOCUMENT-CONTENT-REPLACE-EXACT
    DUP LIBPA-S-OK = IF
        _LS12-entry _LS12-entry-out LIB-ENTRY-SIZE MOVE
    THEN ;

\ Once the pages two edits retire pass the fence, later edits take them:
\ four more edits grow the page file less than the first two did.
: _LS12-bounded  ( -- )
    1 _LS12-create-short LIBPA-S-OK _LS12-status
    _LS12-pages _LS12-size0 !
    1 BEGIN DUP 7 < WHILE
        DUP _LS12-edit LIBPA-S-OK _LS12-status
        DUP 2 = IF _LS12-pages _LS12-size2 ! THEN
        1+
    REPEAT DROP
    _LS12-pages _LS12-size6 !
    ." LIBRARY STAGE L12 PAGES " _LS12-size0 @ . _LS12-size2 @ .
        _LS12-size6 @ . CR
    _LS12-size6 @ _LS12-size2 @ -
        _LS12-size2 @ _LS12-size0 @ - < _LS12-assert
    _LS12-stack ;

\ Fail the K-th commit of the wide create of document 10.  The document
\ is absent, and the roots the warm reload and a cold open accept agree.
\ Cleaning up what the attempt left publishes accepted roots as well.
\ After a crash at the final publication, which leaves the intermediate
\ roots' pages behind, a crash during the cleanup leaves an accepted root
\ too, and the cleanup then runs again.
: _LS12-crash-at  ( k -- )
    DUP _LS12-arm
    10 _LS12-create-wide LIBPA-S-FAULT _LS12-status
    _LS12-cold-agrees
    10 _LS12-read LIBPA-S-NOT-FOUND _LS12-status
    _LS12-publications @ = IF
        _LS12-work _LIBPIX-MUTATION-ACTIVE? _LS12-assert
        1 _LS12-arm
        _LS12-work _LIBPIX-MUTATION-CLEANUP LIBPA-S-FAULT _LS12-status
        0 _LS12-armed !
        _LS12-cold-agrees
        _LS12-work _LIBPIX-MUTATION-ACTIVE? _LS12-assert
    THEN
    _LS12-work _LIBPIX-MUTATION-CLEANUP LIBPA-S-OK _LS12-status
    _LS12-work _LIBPIX-MUTATION-ACTIVE? 0= _LS12-assert
    _LS12-stack ;

\ A crash at each publication of the wide create, and the retry.
: _LS12-crashes  ( -- )
    1 _LS12-k !
    BEGIN _LS12-k @ _LS12-publications @ <= WHILE
        _LS12-k @ _LS12-crash-at
        1 _LS12-k +!
    REPEAT
    10 _LS12-create-wide LIBPA-S-OK _LS12-status
    _LS12-work _LIBPIX-MUTATION-ACTIVE? 0= _LS12-assert
    10 _LS12-read LIBPA-S-OK _LS12-status
    _LS12-cold-agrees
    _LS12-stack ;

: _LS12-begin  ( -- )
    0 _LS12-checks ! 0 _LS12-fails ! DEPTH _LS12-depth !
    ." LIBRARY STAGE L12 SETUP" CR _LS12-setup ;

: _LS12-end  ( -- )
    _LS12-stack
    _LS12-fails @ IF
        ." LIBRARY STAGE L12 FAIL " _LS12-fails @ .
        ." /" _LS12-checks @ . CR
    ELSE
        ." LIBRARY STAGE L12 PASS " _LS12-checks @ . CR
    THEN ;

: _LS12-RUN-BOUNDED  ( -- )
    _LS12-begin
    ." LIBRARY STAGE L12 BOUNDED" CR _LS12-bounded
    _LS12-end ;

: _LS12-RUN-CRASHES  ( -- )
    _LS12-begin
    ." LIBRARY STAGE L12 BASELINE" CR _LS12-baseline
    ." LIBRARY STAGE L12 CRASHES" CR _LS12-crashes
    _LS12-end ;
