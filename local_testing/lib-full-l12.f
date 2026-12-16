\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Contracts for freeing space on a full volume.  The volume is the RAM
\ binding held to a quota: a write or truncate that would take its files
\ past QUOTA bytes answers VFS-E-NOSPC, and unlink, rename over a file and
\ truncate down give the bytes back.  With old revisions in files of their
\ own, a save on the full volume gets NO-SPACE, the reclaim's commits
\ succeed from the page pool alone, the oldest revisions go in age order
\ and read as gone, the save then succeeds, repeated saves keep the page
\ file from growing, and with only current revisions left the reclaim
\ answers NO-SPACE.  With texts in packs, the oldest pack, which holds a
\ current text, drains into the spare, goes, and a new spare takes its
\ place, and the drain keeps the logical generation.  With only the pages
\ upkeep retired left to give back, the round publishes an empty logical
\ generation and recovers, once.

PROVIDED akashic-library-full-l12-contracts

VARIABLE _LF12-checks
VARIABLE _LF12-fails
VARIABLE _LF12-depth
VARIABLE _LF12-arena
VARIABLE _LF12-vfs
VARIABLE _LF12-ior
VARIABLE _LF12-quota
VARIABLE _LF12-used
VARIABLE _LF12-ram-write
VARIABLE _LF12-ram-truncate
VARIABLE _LF12-ram-unlink
VARIABLE _LF12-ram-rename
VARIABLE _LF12-rid
VARIABLE _LF12-edits
VARIABLE _LF12-rounds
VARIABLE _LF12-freed
VARIABLE _LF12-pages0
VARIABLE _LF12-pack-a
VARIABLE _LF12-gen

CREATE _LF12-ops VFS-OPS-SIZE ALLOT
CREATE _LF12-binding VFS-BINDING-DESC-SIZE ALLOT
CREATE _LF12-identity PERSIST-IDENTITY-SIZE ALLOT
CREATE _LF12-bootstrap RID-SIZE ALLOT
LIBPA-RECORD-MAX PERSIST-RECORD-HEADER-SIZE + CONSTANT _LF12-buffer-u
8192 CONSTANT _LF12-audit-map-u

CREATE _LF12-store PSTORE-SIZE ALLOT
CREATE _LF12-pwork PSTORE-WORK-SIZE ALLOT
_LF12-buffer-u XBUF _LF12-buffer
CREATE _LF12-adapter LIBPA-SIZE ALLOT
CREATE _LF12-objects OBJS-SIZE ALLOT
LIBPA-INDEX-WORK-SIZE XBUF _LF12-work
_LF12-audit-map-u XBUF _LF12-audit-map
OBJS-WORK-SIZE XBUF _LF12-source
GUARD _LF12-guard

CREATE _LF12-store-c PSTORE-SIZE ALLOT
CREATE _LF12-pwork-c PSTORE-WORK-SIZE ALLOT
_LF12-buffer-u XBUF _LF12-buffer-c
CREATE _LF12-adapter-c LIBPA-SIZE ALLOT
LIBPA-INDEX-WORK-SIZE XBUF _LF12-work-c
_LF12-audit-map-u XBUF _LF12-audit-map-c
GUARD _LF12-guard-c

CREATE _LF12-draft LIBRARY-DOCUMENT-INITIAL-DRAFT-SIZE ALLOT
CREATE _LF12-entry LIB-ENTRY-SIZE ALLOT
CREATE _LF12-entry-out LIB-ENTRY-SIZE ALLOT
CREATE _LF12-entry-next LIB-ENTRY-SIZE ALLOT
CREATE _LF12-entry-read LIB-ENTRY-SIZE ALLOT
CREATE _LF12-content LIB-CONTENT-SIZE ALLOT
CREATE _LF12-content-next LIB-CONTENT-SIZE ALLOT
CREATE _LF12-current LIBPA-CONTENT-DESCRIPTOR-SIZE ALLOT
CREATE _LF12-kept-d LIBPA-CONTENT-DESCRIPTOR-SIZE ALLOT
12 CONSTANT _LF12-text-u
CREATE _LF12-text _LF12-text-u ALLOT
CREATE _LF12-got _LF12-text-u ALLOT
CREATE _LF12-read-rid RID-SIZE ALLOT

: _LF12-assert  ( flag -- )
    1 _LF12-checks +!
    0= IF
        1 _LF12-fails +!
        ." LIBRARY FULL L12 ASSERT " _LF12-checks @ . CR
    THEN ;

: _LF12-status  ( actual expected -- )
    2DUP <> IF
        ." LIBRARY FULL L12 STATUS actual/expected "
        2DUP SWAP . . CR
    THEN
    = _LF12-assert ;

: _LF12-stack  ( -- )
    DEPTH _LF12-depth @ = DUP 0= IF
        ." LIBRARY FULL L12 STACK " .S CR
    THEN
    _LF12-assert ;

\ ---------------------------------------------------------------------
\ A RAM volume held to a quota
\ ---------------------------------------------------------------------
\ The volume counts its files' space in whole blocks of 4,096 bytes, as
\ ext4 allocates it.

4096 CONSTANT _LF12-BLOCK

: _LF12-blocks  ( size -- bytes )
    _LF12-BLOCK 1- + _LF12-BLOCK / _LF12-BLOCK * ;

: _LF12-room?  ( growth -- flag )
    DUP 0> 0= IF DROP -1 EXIT THEN
    _LF12-used @ + _LF12-quota @ <= ;

: _LF12-write  ( buf len off inode vfs -- actual ior )
    2 PICK 4 PICK + 2 PICK IN.SIZE-LO @ MAX _LF12-blocks
    2 PICK IN.SIZE-LO @ _LF12-blocks -
    DUP _LF12-room? 0= IF
        DROP 2DROP 2DROP DROP 0 VFS-E-NOSPC EXIT
    THEN
    >R _LF12-ram-write @ EXECUTE
    DUP 0= IF R@ _LF12-used +! THEN
    R> DROP ;

: _LF12-truncate  ( inode vfs -- ior )
    OVER IN.SIZE-LO @ _LF12-blocks _VTR-OLD-SIZE @ _LF12-blocks -
    DUP _LF12-room? 0= IF DROP 2DROP VFS-E-NOSPC EXIT THEN
    >R _LF12-ram-truncate @ EXECUTE
    DUP 0= IF R@ _LF12-used +! THEN
    R> DROP ;

: _LF12-unlink  ( inode vfs -- ior )
    OVER IN.SIZE-LO @ _LF12-blocks >R
    _LF12-ram-unlink @ EXECUTE
    DUP 0= IF R@ NEGATE _LF12-used +! THEN
    R> DROP ;

: _LF12-rename  ( new-a new-u inode new-parent victim flags vfs -- ior )
    2 PICK DUP IF IN.SIZE-LO @ _LF12-blocks THEN >R
    _LF12-ram-rename @ EXECUTE
    DUP 0= IF R@ NEGATE _LF12-used +! THEN
    R> DROP ;

: _LF12-op!  ( xt op -- ) CELLS _LF12-ops + ! ;

: _LF12-volume  ( -- )
    VFS-RAM-OPS _LF12-ops VFS-OPS-SIZE MOVE
    VFS-RAM-BINDING _LF12-binding VFS-BINDING-DESC-SIZE MOVE
    _LF12-ops _LF12-binding VB.OPS !
    VFS-RAM-OPS VFS-OP-WRITE CELLS + @ _LF12-ram-write !
    VFS-RAM-OPS VFS-OP-TRUNCATE CELLS + @ _LF12-ram-truncate !
    VFS-RAM-OPS VFS-OP-UNLINK CELLS + @ _LF12-ram-unlink !
    VFS-RAM-OPS VFS-OP-RENAME CELLS + @ _LF12-ram-rename !
    ['] _LF12-write VFS-OP-WRITE _LF12-op!
    ['] _LF12-truncate VFS-OP-TRUNCATE _LF12-op!
    ['] _LF12-unlink VFS-OP-UNLINK _LF12-op!
    ['] _LF12-rename VFS-OP-RENAME _LF12-op!
    PERSIST-MAX-SIGNED _LF12-quota !
    0 _LF12-used !
    67108864 A-XMEM ARENA-NEW DUP 0= _LF12-assert DROP _LF12-arena !
    _LF12-arena @ _LF12-binding 0 VFS-NEW _LF12-ior ! _LF12-vfs !
    _LF12-ior @ 0= _LF12-assert ;

\ The volume is full: no byte more than its files hold.
: _LF12-full  ( -- ) _LF12-used @ _LF12-quota ! ;

\ ---------------------------------------------------------------------
\ The Library on it
\ ---------------------------------------------------------------------

: _LF12-paths  ( -- page-a page-u seg-a seg-u ra-a ra-u rb-a rb-u )
    S" /lf12-pages" S" /lf12-segment" S" /lf12-root-a" S" /lf12-root-b" ;

: _LF12-pages  ( -- bytes )
    S" /lf12-pages" _LF12-vfs @ VFS-RESOLVE? IF DROP -1 EXIT THEN
    IN.SIZE-LO @ ;

\ A Library whose texts from LOOSE-MIN bytes get files of their own and
\ whose packs are cut at PACK-SIZE.
: _LF12-setup  ( loose-min pack-size -- )
    _LF12-volume
    _LF12-identity PERSIST-IDENTITY-SIZE 0x5C FILL
    _LF12-bootstrap RID-SIZE 0xB3 FILL
    _LF12-paths _LF12-identity LIBPA-RECORD-MAX _LF12-vfs @ 0 0
    _LF12-guard 0 0 _LF12-store PSTORE-INIT PERSIST-S-OK _LF12-status
    _LF12-buffer _LF12-buffer-u _LF12-pwork
        PSTORE-WORK-INIT PERSIST-S-OK _LF12-status
    >R >R S" /lf12-objects" S" /lf12-packs" R> R> _LF12-vfs @ _LF12-objects
        OBJS-INIT PERSIST-S-OK _LF12-status
    _LF12-source OBJS-WORK-INIT PERSIST-S-OK _LF12-status
    _LF12-store _LF12-objects _LF12-adapter LIBPA-INIT
        LIBPA-S-OK _LF12-status
    _LF12-audit-map _LF12-audit-map-u _LF12-pwork _LF12-adapter _LF12-work
        LIBPA-INDEX-WORK-INIT LIBPA-S-OK _LF12-status
    _LF12-objects _LF12-work LIBPA-INDEX-OBJECTS-WORK OBJS-PREPARE
        PERSIST-S-OK _LF12-status
    _LF12-store _LF12-pwork PSTORE-PROVISION PERSIST-S-OK _LF12-status
    _LF12-adapter _LF12-work LIBPA-INDEX-OPEN LIBPA-S-ABSENT _LF12-status
    _LF12-bootstrap _LF12-adapter _LF12-work LIBPA-INDEX-PROVISION
        LIBPA-S-OK _LF12-status ;

\ A second descriptor opens the same files from cold, as recovery does.
: _LF12-cold-open  ( -- status )
    _LF12-paths _LF12-identity LIBPA-RECORD-MAX _LF12-vfs @ 0 0
    _LF12-guard-c 0 0 _LF12-store-c PSTORE-INIT PERSIST-S-OK _LF12-status
    _LF12-buffer-c _LF12-buffer-u _LF12-pwork-c
        PSTORE-WORK-INIT PERSIST-S-OK _LF12-status
    _LF12-store-c _LF12-objects _LF12-adapter-c LIBPA-INIT
        LIBPA-S-OK _LF12-status
    _LF12-audit-map-c _LF12-audit-map-u _LF12-pwork-c _LF12-adapter-c _LF12-work-c
        LIBPA-INDEX-WORK-INIT LIBPA-S-OK _LF12-status
    _LF12-store-c _LF12-pwork-c PSTORE-PROVISION PERSIST-S-OK _LF12-status
    _LF12-adapter-c _LF12-work-c LIBPA-INDEX-OPEN ;

\ A 12-byte text that names RID and variant N.  Each byte adds search
\ postings, so the texts are short.
: _LF12-text!  ( n rid -- )
    S" Full r0 v000" _LF12-text SWAP MOVE
    10 MOD 48 + _LF12-text 6 + C!
    1000 MOD 10 /MOD 10 /MOD
    48 + _LF12-text 9 + C! 48 + _LF12-text 10 + C! 48 + _LF12-text 11 + C! ;

: _LF12-create  ( rid -- status )
    DUP _LF12-rid ! 0 OVER _LF12-text!
    _LF12-draft LIBRARY-DOCUMENT-INITIAL-DRAFT-INIT
    _LF12-draft LSDID.OPERATION-KEY RID-CLEAR
    DUP 4096 + _LF12-draft LSDID.OPERATION-KEY !
    _LF12-draft LSDID.ID RID-CLEAR
    _LF12-draft LSDID.ID !
    LIB-KIND-MANAGED-DOCUMENT _LF12-draft LSDID.KIND !
    LIB-MEDIA-TEXT-PLAIN _LF12-draft LSDID.MEDIA !
    _LF12-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+
        _LF12-draft LSDID.MUTATION-SEQUENCE !
    _LF12-text-u _LF12-draft LSDID.CONTENT-U !
    _LF12-text _LF12-draft LSDID.CONTENT-A !
    S" f" DUP _LF12-draft LSDID.TITLE-U !
    _LF12-draft LSDID.TITLE SWAP MOVE
    0 0 _LF12-draft LIBRARY-DOCUMENT-INITIAL-DRAFT-FACTS!
        _LIBDV-S-OK _LF12-status
    _LF12-draft _LF12-entry _LF12-content
        LIBRARY-SERVICE-PREPARE-MANAGED-CREATE _LIBDV-S-OK _LF12-status
    _LF12-entry _LF12-content 0 0
    _LF12-work LIBPA-INDEX-LOGICAL-GENERATION@ _LF12-entry-out
    _LF12-adapter _LF12-work LIBPA-DOCUMENT-CREATE-EXACT ;

\ Replace the text of the document last created with variant N.
: _LF12-edit  ( n -- status )
    _LF12-rid @ _LF12-text!
    _LF12-entry-out _LF12-text _LF12-text-u
    _LF12-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+
    _LF12-entry-next _LF12-content-next
        LIBRARY-SERVICE-PREPARE-CONTENT-NEXT _LIBDV-S-OK _LF12-status
    _LF12-entry-next _LF12-content-next
    _LF12-work LIBPA-INDEX-LOGICAL-GENERATION@
    _LF12-entry-out LIBE.DOMAIN-REVISION @
    _LF12-entry _LF12-adapter _LF12-work
        LIBPA-DOCUMENT-CONTENT-REPLACE-EXACT
    DUP LIBPA-S-OK = IF
        _LF12-entry _LF12-entry-out LIB-ENTRY-SIZE MOVE
    THEN ;

: _LF12-reclaim  ( -- freed status )
    _LF12-source _LF12-adapter _LF12-work LIBPA-SPACE-RECLAIM ;

\ Edit with variant N on the full volume: each NO-SPACE frees space and
\ the edit runs again.  ROUNDS counts the reclaim's rounds.
: _LF12-edit-full  ( n -- status )
    BEGIN
        DUP _LF12-edit DUP LIBPA-S-NO-SPACE =
    WHILE
        DROP
        _LF12-reclaim DUP IF NIP NIP EXIT THEN DROP
        _LF12-freed +!
        1 _LF12-rounds +!
    REPEAT
    NIP ;

: _LF12-sink  ( logical-offset payload-a payload-u context -- status )
    DROP ROT _LF12-got + SWAP MOVE PERSIST-S-OK ;

\ The current revision of RID reads back as variant N.
: _LF12-reads?  ( n rid -- )
    _LF12-read-rid RID-CLEAR DUP _LF12-read-rid !
    _LF12-text!
    _LF12-read-rid _LF12-entry-read _LF12-current
        _LF12-adapter _LF12-work LIBPA-DOCUMENT-READ LIBPA-S-OK _LF12-status
    _LF12-got _LF12-text-u 0 FILL
    _LF12-current 0 _LF12-text-u ['] _LF12-sink 0
        _LF12-adapter _LF12-work LIBPA-CONTENT-RANGE LIBPA-S-OK _LF12-status
    _LF12-got _LF12-text-u _LF12-text _LF12-text-u COMPARE 0= _LF12-assert ;

\ Whether kept revision DOMAIN of RID reads; a pruned one is NOT-FOUND.
: _LF12-kept  ( domain rid -- status )
    _LF12-read-rid RID-CLEAR _LF12-read-rid !
    _LF12-read-rid SWAP _LF12-kept-d _LF12-adapter _LF12-work
        LIBPA-HISTORY-READ ;

: _LF12-begin  ( -- )
    0 _LF12-checks ! 0 _LF12-fails ! DEPTH _LF12-depth !
    0 _LF12-rounds ! 0 _LF12-freed ! ;

: _LF12-end  ( -- )
    _LF12-stack
    _LF12-fails @ IF
        ." LIBRARY FULL L12 FAIL " _LF12-fails @ .
        ." /" _LF12-checks @ . CR
    ELSE
        ." LIBRARY FULL L12 PASS " _LF12-checks @ . CR
    THEN ;

\ ---------------------------------------------------------------------
\ Texts in files of their own
\ ---------------------------------------------------------------------

\ Six kept revisions, each in a file of its own, on a full volume.
: _LF12-RUN-LOOSE  ( -- )
    _LF12-begin
    8 4096 _LF12-setup
    1 _LF12-create LIBPA-S-OK _LF12-status
    7 1 DO I _LF12-edit LIBPA-S-OK _LF12-status LOOP
    1 1 _LF12-kept LIBPA-S-OK _LF12-status
    _LF12-full
    _LF12-pages _LF12-pages0 !
    7 _LF12-edit LIBPA-S-NO-SPACE _LF12-status
    \ The reclaim's commits take pages from the pool alone: the page file
    \ cannot grow, yet the round frees the oldest revisions' files.
    _LF12-reclaim LIBPA-S-OK _LF12-status 0> _LF12-assert
    _LF12-pages _LF12-pages0 @ = _LF12-assert
    1 1 _LF12-kept LIBPA-S-NOT-FOUND _LF12-status
    \ Saves on the full volume then find room in the space it freed.
    7 _LF12-edit-full LIBPA-S-OK _LF12-status
    7 1 _LF12-reads?
    8 _LF12-edit-full LIBPA-S-OK _LF12-status
    8 1 _LF12-reads?
    ." LIBRARY FULL L12 ROUNDS " _LF12-rounds @ . _LF12-freed @ .
        _LF12-pages0 @ . _LF12-pages . CR
    _LF12-cold-open LIBPA-S-OK _LF12-status
    _LF12-end ;

\ With only the current revision kept, the reclaim frees nothing and a
\ save on the full volume answers NO-SPACE.
: _LF12-RUN-CURRENT  ( -- )
    _LF12-begin
    8 4096 _LF12-setup
    1 _LF12-create LIBPA-S-OK _LF12-status
    3 1 DO I _LF12-edit LIBPA-S-OK _LF12-status LOOP
    BEGIN _LF12-reclaim NIP DUP LIBPA-S-OK = WHILE DROP REPEAT
    LIBPA-S-NO-SPACE _LF12-status
    2 1 _LF12-kept LIBPA-S-NOT-FOUND _LF12-status
    _LF12-full
    3 _LF12-edit-full LIBPA-S-NO-SPACE _LF12-status
    2 1 _LF12-reads?
    _LF12-cold-open LIBPA-S-OK _LF12-status
    _LF12-end ;

\ ---------------------------------------------------------------------
\ Texts in packs
\ ---------------------------------------------------------------------

VARIABLE _LF12-walk-n
VARIABLE _LF12-walk-last

\ Walk the text files: packs only, in ascending sequence, the drained
\ pack not among them, each with a size.
: _LF12-walk  ( -- )
    0 _LF12-walk-n ! 0 _LF12-walk-last !
    0 0
    BEGIN
        _LF12-adapter _LF12-work LIBPA-TEXT-FILE-NEXT
        DUP LIBPA-S-OK =
    WHILE
        DROP
        OVER OBJS-PACKED = _LF12-assert
        DUP _LF12-walk-last @ > _LF12-assert
        DUP _LF12-pack-a @ <> _LF12-assert
        DUP _LF12-walk-last !
        2DUP _LF12-adapter _LF12-work LIBPA-TEXT-FILE-BYTES
            LIBPA-S-OK _LF12-status DROP
        1 _LF12-walk-n +!
    REPEAT
    LIBPA-S-NOT-FOUND _LF12-status 2DROP ;

\ Packs of 160 bytes hold two 80-byte records.  Document 1's text is the
\ first record of the oldest pack and stays current; document 2's
\ revisions fill the rest.
: _LF12-RUN-PACKS  ( -- )
    _LF12-begin
    -1 160 _LF12-setup
    1 _LF12-create LIBPA-S-OK _LF12-status
    _LF12-work _LIBPIX.YOUNGEST-PACK @ DUP _LF12-pack-a ! 0> _LF12-assert
    _LF12-work _LIBPIX.SPARE-PACK @ 0> _LF12-assert
    2 _LF12-create LIBPA-S-OK _LF12-status
    5 1 DO I _LF12-edit LIBPA-S-OK _LF12-status LOOP
    _LF12-work _LIBPIX.YOUNGEST-PACK @ _LF12-pack-a @ > _LF12-assert
    _LF12-full
    5 _LF12-edit LIBPA-S-NO-SPACE _LF12-status
    _LF12-work LIBPA-INDEX-LOGICAL-GENERATION@ _LF12-gen !
    \ Rounds of the reclaim delete document 2's kept revisions and drain
    \ the oldest pack, whose first record is document 1's current text.
    BEGIN
        _LF12-pack-a @ _LF12-objects _LF12-source OBJS-PACK-BYTES NIP
            PERSIST-S-OK =
        _LF12-rounds @ 8 < AND
    WHILE
        _LF12-reclaim LIBPA-S-OK _LF12-status _LF12-freed +!
        1 _LF12-rounds +!
    REPEAT
    ." LIBRARY FULL L12 ROUNDS " _LF12-rounds @ . _LF12-freed @ .
        _LF12-work LIBPA-INDEX-LOGICAL-GENERATION@ _LF12-gen @ - .
        _LF12-work _LIBPIX.QUIET-WAITING @ . CR
    \ The oldest pack drained: document 1's text moved into the spare,
    \ which became the youngest; the pack's file went, and a new spare
    \ took its space.
    _LF12-freed @ 0> _LF12-assert
    _LF12-pack-a @ _LF12-objects _LF12-source OBJS-PACK-BYTES
        PERSIST-S-OK <> _LF12-assert DROP
    _LF12-work _LIBPIX.SPARE-PACK @ 0> _LF12-assert
    _LF12-work _LIBPIX.DRAIN-PACK @ 0= _LF12-assert
    0 1 _LF12-reads?
    4 2 _LF12-reads?
    1 2 _LF12-kept LIBPA-S-NOT-FOUND _LF12-status
    \ Inspection walks the packs that remain, and nothing is left over.
    _LF12-walk _LF12-walk-n @ 2 >= _LF12-assert
    _LF12-adapter _LF12-work LIBPA-OBJECTS-LEFTOVERS
        LIBPA-S-OK _LF12-status 0= _LF12-assert
    _LF12-cold-open LIBPA-S-OK _LF12-status
    _LF12-end ;

\ ---------------------------------------------------------------------
\ Pages upkeep retired
\ ---------------------------------------------------------------------

CREATE _LF12-coll LIB-COLLECTION-SIZE ALLOT
CREATE _LF12-coll-out LIBPA-COLLECTION-SIZE ALLOT
VARIABLE _LF12-coll-n

\ A collection with no members, which only the index's pages hold.
: _LF12-collect  ( -- status )
    1 _LF12-coll-n +!
    _LF12-coll LIBPA-COLLECTION-INIT
    _LF12-coll LIBC.ID RID-CLEAR
    _LF12-coll-n @ 0x7000 + _LF12-coll LIBC.ID !
    _LF12-coll LIBC.OPERATION-KEY RID-CLEAR
    _LF12-coll-n @ 0x7100 + _LF12-coll LIBC.OPERATION-KEY !
    1 _LF12-coll LIBC.REVISION !
    _LF12-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+
    DUP _LF12-coll LIBC.MUTATION-SEQUENCE !
    _LF12-coll LIBC.CREATED-SEQUENCE !
    0 _LF12-coll LIBC.MEMBER-N !
    S" c" DUP _LF12-coll LIBC.TITLE-U ! _LF12-coll LIBC.TITLE SWAP MOVE
    _LF12-coll 0 0 LIBRARY-COLLECTION-REQUEST-SEAL! _LIBCV-S-OK _LF12-status
    _LF12-coll 0 0 _LF12-work LIBPA-INDEX-LOGICAL-GENERATION@
    _LF12-coll-out _LF12-adapter _LF12-work LIBPA-COLLECTION-CREATE-EXACT ;

\ Whether both root slots hold logical generation G.
: _LF12-slots?  ( g -- flag )
    DUP _LF12-work _LIBPIX.PUBLISHED-LOGICAL @ =
    SWAP _LF12-work _LIBPIX.OLDER-LOGICAL @ = AND ;

\ Only the current revision is kept and no pack waits for a drain, so the
\ pages the search merge's steps retired, which wait for the next logical
\ generation, are all a full volume's round can give back.  The round
\ publishes an empty generation and a fence commit, so both root slots
\ hold it, makes the pages reusable, and answers OK with no file freed;
\ the next round finds nothing waiting, answers NO-SPACE and keeps the
\ generation.  A save on the full volume then finds its pages without the
\ file growing, and what it retired a round lets go with a fence commit
\ alone, which keeps the generation the save published.
: _LF12-RUN-QUIET  ( -- )
    _LF12-begin
    8 4096 _LF12-setup
    1 _LF12-create LIBPA-S-OK _LF12-status
    4 1 DO I _LF12-edit LIBPA-S-OK _LF12-status LOOP
    BEGIN _LF12-reclaim NIP DUP LIBPA-S-OK = WHILE DROP REPEAT
    LIBPA-S-NO-SPACE _LF12-status
    1 1 _LF12-kept LIBPA-S-NOT-FOUND _LF12-status
    _LF12-work LIBPA-SEARCH-PENDING@ 0> _LF12-assert
    _LF12-work LIBPA-INDEX-LOGICAL-GENERATION@ _LF12-gen !
    BEGIN _LF12-work LIBPA-SEARCH-PENDING@ 0> WHILE
        _LF12-adapter _LF12-work LIBPA-SEARCH-MERGE-STEP
            LIBPA-S-OK _LF12-status
    REPEAT
    \ The merge kept the generation and noted the pages it retired.
    _LF12-work LIBPA-INDEX-LOGICAL-GENERATION@ _LF12-gen @ = _LF12-assert
    _LF12-work _LIBPIX.QUIET-WAITING @ _LF12-assert
    _LF12-full
    _LF12-pages _LF12-pages0 !
    _LF12-reclaim LIBPA-S-OK _LF12-status 0= _LF12-assert
    _LF12-work LIBPA-INDEX-LOGICAL-GENERATION@ _LF12-gen @ 1+ = _LF12-assert
    _LF12-gen @ 1+ _LF12-slots? _LF12-assert
    _LF12-work _LIBPIX.QUIET-WAITING @ 0= _LF12-assert
    _LF12-work _LIBPIX.RECLAIM RECLAIM-REUSABLE-COUNT@
        _LF12-work _LIBPIX-POOL-PAGES > _LF12-assert
    _LF12-reclaim LIBPA-S-NO-SPACE _LF12-status 0= _LF12-assert
    _LF12-work LIBPA-INDEX-LOGICAL-GENERATION@ _LF12-gen @ 1+ = _LF12-assert
    \ A save on the full volume finds its pages without the file growing.
    0 _LF12-coll-n !
    _LF12-collect LIBPA-S-OK _LF12-status
    _LF12-work LIBPA-INDEX-LOGICAL-GENERATION@ _LF12-gen @ 2 + = _LF12-assert
    _LF12-pages _LF12-pages0 @ = _LF12-assert
    _LF12-work LIBPA-INDEX-COLLECTION-COUNT@ 1 = _LF12-assert
    \ What the save retired waits for one more commit, which a round makes
    \ without a generation; then nothing waits.
    _LF12-reclaim LIBPA-S-OK _LF12-status 0= _LF12-assert
    _LF12-work LIBPA-INDEX-LOGICAL-GENERATION@ _LF12-gen @ 2 + = _LF12-assert
    _LF12-gen @ 2 + _LF12-slots? _LF12-assert
    _LF12-reclaim LIBPA-S-NO-SPACE _LF12-status 0= _LF12-assert
    _LF12-work LIBPA-INDEX-LOGICAL-GENERATION@ _LF12-gen @ 2 + = _LF12-assert
    _LF12-pages _LF12-pages0 @ = _LF12-assert
    _LF12-cold-open LIBPA-S-OK _LF12-status
    _LF12-end ;

\ ---------------------------------------------------------------------
\ Another save on the volume
\ ---------------------------------------------------------------------

CREATE _LF12-hook VFS-RECLAIM-HOOK-SIZE ALLOT
CREATE _LF12-repl VREPL-SIZE ALLOT
100 CONSTANT _LF12-other-u
CREATE _LF12-other _LF12-other-u ALLOT
VARIABLE _LF12-nospc

: _LF12-hook-run  ( context -- freed status )
    DROP _LF12-source _LF12-adapter _LF12-work LIBPA-SPACE-RECLAIM-FILES ;

\ A file another applet saves through a checked replacement finds the
\ volume full: the volume's reclaim runs the Library's hook, which frees
\ the oldest revisions, and the replacement runs again and succeeds.
: _LF12-RUN-HOOK  ( -- )
    _LF12-begin
    8 4096 _LF12-setup
    _LF12-hook ['] _LF12-hook-run 0 _LF12-vfs @ VFS-RECLAIM-REGISTER
    1 _LF12-create LIBPA-S-OK _LF12-status
    7 1 DO I _LF12-edit LIBPA-S-OK _LF12-status LOOP
    _LF12-vfs @ _LF12-repl VREPL-INIT VREPL-S-OK _LF12-status
    S" /other.txt" _LF12-repl VREPL-DERIVE-PATHS! VREPL-S-OK _LF12-status
    _LF12-other _LF12-other-u 0x41 FILL
    _LF12-full
    _LF12-vfs @ VFS-NOSPC-COUNT@ _LF12-nospc !
    _LF12-other _LF12-other-u _LF12-repl VREPL-REPLACE VREPL-S-OK _LF12-status
    _LF12-vfs @ VFS-NOSPC-COUNT@ _LF12-nospc @ > _LF12-assert
    S" /other.txt" _LF12-vfs @ VFS-RESOLVE? 0= _LF12-assert
        IN.SIZE-LO @ _LF12-other-u = _LF12-assert
    1 1 _LF12-kept LIBPA-S-NOT-FOUND _LF12-status
    6 1 _LF12-reads?
    _LF12-hook VFS-RECLAIM-UNREGISTER
    _LF12-repl VREPL-FINI DROP
    _LF12-end ;
