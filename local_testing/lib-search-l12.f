\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Contracts for the Library's search index.  The candidates of a term are
\ the same whether its documents' runs wait or have merged into the
\ blocks: for a one-byte term, every document holding the byte; for a
\ two-byte term, every document holding the pair; for a longer term, every
\ document holding its trigrams.  An edit's removed pieces take effect at
\ once, a tombstone leaves nothing to find, and pages turn both ways
\ across waiting and merged documents.  A merge changes nothing a search
\ returns, so it keeps the logical generation a client holds.  A merge
\ step that fails at its publication leaves the roots the warm reload and
\ a cold open accept, and the merge goes on from the pair it had reached.

PROVIDED akashic-library-search-l12-contracts

VARIABLE _LSE-checks
VARIABLE _LSE-fails
VARIABLE _LSE-depth
VARIABLE _LSE-arena
VARIABLE _LSE-vfs
VARIABLE _LSE-ior
VARIABLE _LSE-armed
VARIABLE _LSE-syncs
VARIABLE _LSE-target
VARIABLE _LSE-steps
VARIABLE _LSE-expect-n
VARIABLE _LSE-generation

CREATE _LSE-ops VFS-OPS-SIZE ALLOT
CREATE _LSE-binding VFS-BINDING-DESC-SIZE ALLOT
CREATE _LSE-identity PERSIST-IDENTITY-SIZE ALLOT
CREATE _LSE-bootstrap RID-SIZE ALLOT
LIBPA-RECORD-MAX PERSIST-RECORD-HEADER-SIZE + CONSTANT _LSE-buffer-u
8192 CONSTANT _LSE-audit-map-u

CREATE _LSE-store PSTORE-SIZE ALLOT
CREATE _LSE-pwork PSTORE-WORK-SIZE ALLOT
_LSE-buffer-u XBUF _LSE-buffer
CREATE _LSE-adapter LIBPA-SIZE ALLOT
CREATE _LSE-objects OBJS-SIZE ALLOT
LIBPA-INDEX-WORK-SIZE XBUF _LSE-work
_LSE-audit-map-u XBUF _LSE-audit-map
GUARD _LSE-guard

CREATE _LSE-store-c PSTORE-SIZE ALLOT
CREATE _LSE-pwork-c PSTORE-WORK-SIZE ALLOT
_LSE-buffer-u XBUF _LSE-buffer-c
CREATE _LSE-adapter-c LIBPA-SIZE ALLOT
LIBPA-INDEX-WORK-SIZE XBUF _LSE-work-c
_LSE-audit-map-u XBUF _LSE-audit-map-c
GUARD _LSE-guard-c

CREATE _LSE-draft LIBRARY-DOCUMENT-INITIAL-DRAFT-SIZE ALLOT
CREATE _LSE-metadata LIBRARY-DOCUMENT-METADATA-SIZE ALLOT
CREATE _LSE-entry LIB-ENTRY-SIZE ALLOT
CREATE _LSE-entry-out LIB-ENTRY-SIZE ALLOT
CREATE _LSE-entry-next LIB-ENTRY-SIZE ALLOT
CREATE _LSE-content LIB-CONTENT-SIZE ALLOT
CREATE _LSE-content-next LIB-CONTENT-SIZE ALLOT
8 CONSTANT _LSE-rows-max
CREATE _LSE-rows LIBPA-RANGE-ROW-SIZE _LSE-rows-max * ALLOT
CREATE _LSE-cont LIBPA-CONTINUATION-SIZE ALLOT
\ Each document's entry as last saved, by number.
16 CONSTANT _LSE-docs-max
CREATE _LSE-entries LIB-ENTRY-SIZE _LSE-docs-max * ALLOT
CREATE _LSE-want _LSE-rows-max CELLS ALLOT

: _LSE-assert  ( flag -- )
    1 _LSE-checks +!
    0= IF
        1 _LSE-fails +!
        ." LIBRARY SEARCH L12 ASSERT " _LSE-checks @ . CR
    THEN ;

: _LSE-status  ( actual expected -- )
    2DUP <> IF
        ." LIBRARY SEARCH L12 STATUS actual/expected "
        2DUP SWAP . . CR
    THEN
    = _LSE-assert ;

: _LSE-stack  ( -- )
    DEPTH _LSE-depth @ = DUP 0= IF
        ." LIBRARY SEARCH L12 STACK " .S CR
    THEN
    _LSE-assert ;

\ The store fails the data sync of the TARGET-th commit after arming.
: _LSE-fault  ( point ordinal context -- status )
    2DROP
    _LSE-armed @ 0= IF DROP PERSIST-S-OK EXIT THEN
    PERSIST-FAULT-DATA-SYNCED <> IF PERSIST-S-OK EXIT THEN
    1 _LSE-syncs +!
    _LSE-syncs @ _LSE-target @ = IF
        0 _LSE-armed ! PERSIST-S-FAULT
    ELSE
        PERSIST-S-OK
    THEN ;

: _LSE-arm  ( k -- ) _LSE-target ! 0 _LSE-syncs ! -1 _LSE-armed ! ;

: _LSE-paths  ( -- page-a page-u seg-a seg-u ra-a ra-u rb-a rb-u )
    S" /lse-pages" S" /lse-segment" S" /lse-root-a" S" /lse-root-b" ;

: _LSE-setup  ( -- )
    VFS-RAM-OPS _LSE-ops VFS-OPS-SIZE MOVE
    VFS-RAM-BINDING _LSE-binding VFS-BINDING-DESC-SIZE MOVE
    _LSE-ops _LSE-binding VB.OPS !
    67108864 A-XMEM ARENA-NEW DUP 0= _LSE-assert DROP _LSE-arena !
    _LSE-arena @ _LSE-binding 0 VFS-NEW _LSE-ior ! _LSE-vfs !
    _LSE-ior @ 0= _LSE-assert
    _LSE-identity PERSIST-IDENTITY-SIZE 0x5D FILL
    _LSE-bootstrap RID-SIZE 0xB5 FILL
    0 _LSE-armed !
    _LSE-paths _LSE-identity LIBPA-RECORD-MAX _LSE-vfs @ 0 0
    _LSE-guard ['] _LSE-fault 0 _LSE-store PSTORE-INIT
        PERSIST-S-OK _LSE-status
    _LSE-buffer _LSE-buffer-u _LSE-pwork
        PSTORE-WORK-INIT PERSIST-S-OK _LSE-status
    S" /lse-objects" S" /lse-packs" 16 4096 _LSE-vfs @ _LSE-objects
        OBJS-INIT PERSIST-S-OK _LSE-status
    _LSE-store _LSE-objects _LSE-adapter LIBPA-INIT
        LIBPA-S-OK _LSE-status
    _LSE-audit-map _LSE-audit-map-u _LSE-pwork _LSE-adapter _LSE-work
        LIBPA-INDEX-WORK-INIT LIBPA-S-OK _LSE-status
    _LSE-objects _LSE-work LIBPA-INDEX-OBJECTS-WORK OBJS-PREPARE
        PERSIST-S-OK _LSE-status
    _LSE-store _LSE-pwork PSTORE-PROVISION PERSIST-S-OK _LSE-status
    _LSE-adapter _LSE-work LIBPA-INDEX-OPEN LIBPA-S-ABSENT _LSE-status
    _LSE-bootstrap _LSE-adapter _LSE-work LIBPA-INDEX-PROVISION
        LIBPA-S-OK _LSE-status
    _LSE-stack ;

\ A second descriptor opens the same files from cold, as recovery does.
: _LSE-cold-open  ( -- status )
    _LSE-paths _LSE-identity LIBPA-RECORD-MAX _LSE-vfs @ 0 0
    _LSE-guard-c 0 0 _LSE-store-c PSTORE-INIT PERSIST-S-OK _LSE-status
    _LSE-buffer-c _LSE-buffer-u _LSE-pwork-c
        PSTORE-WORK-INIT PERSIST-S-OK _LSE-status
    _LSE-store-c _LSE-objects _LSE-adapter-c LIBPA-INIT
        LIBPA-S-OK _LSE-status
    _LSE-audit-map-c _LSE-audit-map-u _LSE-pwork-c _LSE-adapter-c _LSE-work-c
        LIBPA-INDEX-WORK-INIT LIBPA-S-OK _LSE-status
    _LSE-store-c _LSE-pwork-c PSTORE-PROVISION PERSIST-S-OK _LSE-status
    _LSE-adapter-c _LSE-work-c LIBPA-INDEX-OPEN ;

: _LSE-entry#  ( n -- entry ) LIB-ENTRY-SIZE * _LSE-entries + ;

\ Create document N with TITLE and BODY.
: _LSE-create  ( title-a title-u body-a body-u n -- )
    >R
    _LSE-draft LIBRARY-DOCUMENT-INITIAL-DRAFT-INIT
    _LSE-draft LSDID.OPERATION-KEY RID-CLEAR
    R@ 4096 + _LSE-draft LSDID.OPERATION-KEY !
    _LSE-draft LSDID.ID RID-CLEAR
    R@ _LSE-draft LSDID.ID !
    LIB-KIND-MANAGED-DOCUMENT _LSE-draft LSDID.KIND !
    LIB-MEDIA-TEXT-PLAIN _LSE-draft LSDID.MEDIA !
    _LSE-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+
        _LSE-draft LSDID.MUTATION-SEQUENCE !
    _LSE-draft LSDID.CONTENT-U !
    _LSE-draft LSDID.CONTENT-A !
    DUP _LSE-draft LSDID.TITLE-U !
    _LSE-draft LSDID.TITLE SWAP MOVE
    0 0 _LSE-draft LIBRARY-DOCUMENT-INITIAL-DRAFT-FACTS!
        _LIBDV-S-OK _LSE-status
    _LSE-draft _LSE-entry _LSE-content
        LIBRARY-SERVICE-PREPARE-MANAGED-CREATE _LIBDV-S-OK _LSE-status
    _LSE-entry _LSE-content 0 0
    _LSE-work LIBPA-INDEX-LOGICAL-GENERATION@ _LSE-entry-out
    _LSE-adapter _LSE-work LIBPA-DOCUMENT-CREATE-EXACT
        LIBPA-S-OK _LSE-status
    _LSE-entry-out R> _LSE-entry# LIB-ENTRY-SIZE MOVE ;

\ Replace document N's body.
: _LSE-edit  ( body-a body-u n -- )
    >R
    R@ _LSE-entry# ROT ROT
    _LSE-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+
    _LSE-entry-next _LSE-content-next
        LIBRARY-SERVICE-PREPARE-CONTENT-NEXT _LIBDV-S-OK _LSE-status
    _LSE-entry-next _LSE-content-next
    _LSE-work LIBPA-INDEX-LOGICAL-GENERATION@
    R@ _LSE-entry# LIBE.DOMAIN-REVISION @
    _LSE-entry-out _LSE-adapter _LSE-work
        LIBPA-DOCUMENT-CONTENT-REPLACE-EXACT LIBPA-S-OK _LSE-status
    _LSE-entry-out R> _LSE-entry# LIB-ENTRY-SIZE MOVE ;

\ Retitle document N, keeping its body.
: _LSE-retitle  ( title-a title-u n -- )
    >R
    _LSE-metadata LIBRARY-DOCUMENT-METADATA-INIT
    LIBRARY-METADATA-INHERIT _LSE-metadata LIBDM.MODE !
    DUP _LSE-metadata LIBDM.TITLE-U !
    _LSE-metadata LIBDM.TITLE SWAP MOVE
    R@ _LSE-entry# _LSE-metadata
    _LSE-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+ _LSE-entry-next
        LIBRARY-SERVICE-PREPARE-METADATA-NEXT _LIBDV-S-OK _LSE-status
    _LSE-entry-next 0 -1
    _LSE-work LIBPA-INDEX-LOGICAL-GENERATION@
    R@ _LSE-entry# LIBE.DOMAIN-REVISION @
    _LSE-entry-out _LSE-adapter _LSE-work
        LIBPA-DOCUMENT-METADATA-REPLACE-EXACT LIBPA-S-OK _LSE-status
    _LSE-entry-out R> _LSE-entry# LIB-ENTRY-SIZE MOVE ;

: _LSE-tombstone  ( n -- )
    >R
    R@ _LSE-entry# _LSE-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+
    _LSE-entry-next
        LIBRARY-SERVICE-PREPARE-TOMBSTONE-NEXT _LIBDV-S-OK _LSE-status
    _LSE-entry-next
    _LSE-work LIBPA-INDEX-LOGICAL-GENERATION@
    R@ _LSE-entry# LIBE.DOMAIN-REVISION @
    _LSE-entry-out _LSE-adapter _LSE-work
        LIBPA-DOCUMENT-TOMBSTONE-EXACT LIBPA-S-OK _LSE-status
    _LSE-entry-out R> _LSE-entry# LIB-ENTRY-SIZE MOVE ;

\ The documents a page of TERM's candidates names, by number, in order,
\ against the N numbers given.
: _LSE-want!  ( n1 .. nk k -- )
    DUP _LSE-expect-n !
    BEGIN DUP 0> WHILE 1- TUCK CELLS _LSE-want + ! REPEAT DROP ;

: _LSE-rows-match?  ( count -- flag )
    DUP _LSE-expect-n @ <> IF
        ." LIBRARY SEARCH L12 COUNT actual/expected " . _LSE-expect-n @ . CR
        0 EXIT
    THEN
    0 ?DO
        _LSE-rows I LIBPA-RANGE-ROW-SIZE * + LIBPA-RANGE-ROW-RID@
        DUP 0= IF DROP 0 UNLOOP EXIT THEN
        @ _LSE-want I CELLS + @ <> IF
            ." LIBRARY SEARCH L12 ROW " I . CR 0 UNLOOP EXIT
        THEN
    LOOP
    -1 ;

\ The first page of TERM's candidates names exactly the documents wanted.
: _LSE-finds  ( term-a term-u n1 .. nk k -- )
    _LSE-want!
    >R >R LIBPA-RANGE-CANDIDATE R> R>
    _LSE-rows _LSE-rows-max _LSE-cont
    _LSE-adapter _LSE-work LIBPA-RANGE-FIRST
    LIBPA-S-OK _LSE-status
    _LSE-rows-match? _LSE-assert ;

\ The next page after, or before, the continuation.
: _LSE-turns  ( term-a term-u capacity before? n1 .. nk k -- )
    _LSE-want!
    >R >R >R >R LIBPA-RANGE-CANDIDATE R> R> _LSE-rows R> _LSE-cont
    _LSE-adapter _LSE-work R> IF LIBPA-RANGE-BEFORE ELSE LIBPA-RANGE-AFTER THEN
    LIBPA-S-OK _LSE-status
    _LSE-rows-match? _LSE-assert ;

: _LSE-page  ( term-a term-u capacity n1 .. nk k -- )
    _LSE-want!
    >R >R >R LIBPA-RANGE-CANDIDATE R> R> _LSE-rows R> _LSE-cont
    _LSE-adapter _LSE-work LIBPA-RANGE-FIRST
    LIBPA-S-OK _LSE-status
    _LSE-rows-match? _LSE-assert ;

: _LSE-pending  ( -- runs ) _LSE-work LIBPA-SEARCH-PENDING@ ;

: _LSE-logical  ( -- generation ) _LSE-work LIBPA-INDEX-LOGICAL-GENERATION@ ;

\ Merge until no run waits, as idle upkeep does; the logical generation
\ stays where it was.
: _LSE-merge-all  ( -- )
    _LSE-logical _LSE-generation !
    0 _LSE-steps !
    BEGIN _LSE-pending 0> _LSE-steps @ 200 < AND WHILE
        _LSE-adapter _LSE-work LIBPA-SEARCH-MERGE-STEP
            LIBPA-S-OK _LSE-status
        1 _LSE-steps +!
    REPEAT
    _LSE-pending 0= _LSE-assert
    _LSE-logical _LSE-generation @ = _LSE-assert
    ." LIBRARY SEARCH L12 MERGE STEPS " _LSE-steps @ . CR ;

: _LSE-documents  ( -- )
    S" Alpha note" S" the quick brown fox" 1 _LSE-create
    S" Beta" S" jumps over the lazy dog" 2 _LSE-create
    S" Gamma" S" fox and hound" 3 _LSE-create
    S" x" S" k" 4 _LSE-create
    S" ab" S" q" 5 _LSE-create
    S" Zeta" S" zeta zeta" 6 _LSE-create
    _LSE-stack ;

\ Every query length, short texts and titles.
: _LSE-first-queries  ( -- )
    S" q" 1 5 2 _LSE-finds
    S" z" 2 6 2 _LSE-finds
    S" x" 1 3 4 3 _LSE-finds
    S" fo" 1 3 2 _LSE-finds
    S" ab" 5 1 _LSE-finds
    S" fox" 1 3 2 _LSE-finds
    S" the" 1 2 2 _LSE-finds
    S" lazy dog" 2 1 _LSE-finds
    S" the quick brown fox" 1 1 _LSE-finds
    S" Alpha" 1 1 _LSE-finds
    S" zzz" 0 _LSE-finds
    S" k" 1 4 2 _LSE-finds
    _LSE-stack ;

\ An edit's removed pieces take effect at once; a retitle and a tombstone
\ too.
: _LSE-changes  ( -- )
    S" slow red cat" 1 _LSE-edit
    S" Beta2" 2 _LSE-retitle
    6 _LSE-tombstone
    _LSE-stack ;

: _LSE-changed-queries  ( -- )
    S" fox" 3 1 _LSE-finds
    S" q" 5 1 _LSE-finds
    S" cat" 1 1 _LSE-finds
    S" Beta2" 2 1 _LSE-finds
    S" a2" 2 1 _LSE-finds
    S" lazy" 2 1 _LSE-finds
    S" zeta" 0 _LSE-finds
    S" z" 2 1 _LSE-finds
    S" Alpha" 1 1 _LSE-finds
    _LSE-stack ;

\ Five documents share a word; three merge before the last two come.
: _LSE-paging  ( -- )
    S" p1" S" paging word" 7 _LSE-create
    S" p2" S" paging word" 8 _LSE-create
    S" p3" S" paging word" 9 _LSE-create
    _LSE-merge-all
    S" p4" S" paging word" 10 _LSE-create
    S" p5" S" paging word" 11 _LSE-create
    S" paging" 2 7 8 2 _LSE-page
    S" paging" 2 0 9 10 2 _LSE-turns
    S" paging" 2 0 11 1 _LSE-turns
    S" paging" 2 0 0 _LSE-turns
    S" paging" 2 7 8 2 _LSE-page
    S" paging" 2 0 9 10 2 _LSE-turns
    S" paging" 2 -1 7 8 2 _LSE-turns
    S" pa" 8 7 8 9 10 11 5 _LSE-page
    S" ag" 8 7 8 9 10 11 5 _LSE-page
    _LSE-stack ;

: _LSE-queries  ( -- )
    _LSE-documents
    _LSE-pending 6 = _LSE-assert
    ." LIBRARY SEARCH L12 PENDING" CR
    _LSE-first-queries
    _LSE-merge-all
    ." LIBRARY SEARCH L12 MERGED" CR
    _LSE-first-queries
    _LSE-changes
    _LSE-pending 3 = _LSE-assert
    ." LIBRARY SEARCH L12 CHANGED PENDING" CR
    _LSE-changed-queries
    _LSE-merge-all
    ." LIBRARY SEARCH L12 CHANGED MERGED" CR
    _LSE-changed-queries
    ." LIBRARY SEARCH L12 PAGING" CR
    _LSE-paging ;

\ ---------------------------------------------------------------------
\ Merge crashes
\ ---------------------------------------------------------------------

: _LSE-cold-agrees  ( -- )
    _LSE-cold-open LIBPA-S-OK _LSE-status
    _LSE-work-c LIBPA-SEARCH-PENDING@ _LSE-pending = _LSE-assert ;

\ Fail the merge step's K-th commit: the published merge row and blocks
\ stay as they were, warm and cold, the searches answer as before, and
\ the step then succeeds.
: _LSE-crash-step  ( k -- )
    _LSE-logical _LSE-generation !
    _LSE-arm
    _LSE-adapter _LSE-work LIBPA-SEARCH-MERGE-STEP LIBPA-S-FAULT _LSE-status
    0 _LSE-armed !
    _LSE-cold-agrees
    _LSE-adapter _LSE-work LIBPA-SEARCH-MERGE-STEP LIBPA-S-OK _LSE-status
    _LSE-logical _LSE-generation @ = _LSE-assert
    _LSE-stack ;

: _LSE-crashes  ( -- )
    S" a" S" one two three" 1 _LSE-create
    S" b" S" two three four" 2 _LSE-create
    S" c" S" three four five" 3 _LSE-create
    _LSE-merge-all
    S" one five six" 1 _LSE-edit
    S" b" S" seven eight" 4 _LSE-create
    S" four" 2 3 2 _LSE-finds
    S" six" 1 1 _LSE-finds
    1 _LSE-crash-step
    S" four" 2 3 2 _LSE-finds
    S" six" 1 1 _LSE-finds
    S" two" 2 1 _LSE-finds
    1 _LSE-crash-step
    _LSE-merge-all
    S" four" 2 3 2 _LSE-finds
    S" six" 1 1 _LSE-finds
    S" two" 2 1 _LSE-finds
    S" eight" 4 1 _LSE-finds
    _LSE-cold-agrees
    _LSE-stack ;

: _LSE-begin  ( -- )
    0 _LSE-checks ! 0 _LSE-fails ! DEPTH _LSE-depth !
    ." LIBRARY SEARCH L12 SETUP" CR _LSE-setup ;

: _LSE-end  ( -- )
    _LSE-stack
    _LSE-fails @ IF
        ." LIBRARY SEARCH L12 FAIL " _LSE-fails @ .
        ." /" _LSE-checks @ . CR
    ELSE
        ." LIBRARY SEARCH L12 PASS " _LSE-checks @ . CR
    THEN ;

: _LSE-RUN-QUERIES  ( -- )
    _LSE-begin _LSE-queries _LSE-end ;

: _LSE-RUN-CRASHES  ( -- )
    _LSE-begin
    ." LIBRARY SEARCH L12 CRASHES" CR _LSE-crashes
    _LSE-end ;
