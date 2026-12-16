\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Contracts for the Library's texts in the object store: a text two
\ documents share, texts let go and settled, crash leftovers and the open
\ sweep, a foreign name, rows that disagree, and a missing text.

PROVIDED akashic-library-objects-l12-contracts

VARIABLE _LO12-checks
VARIABLE _LO12-fails
VARIABLE _LO12-depth
VARIABLE _LO12-arena
VARIABLE _LO12-vfs
VARIABLE _LO12-ior
VARIABLE _LO12-fault-point
VARIABLE _LO12-n
VARIABLE _LO12-path-u
VARIABLE _LO12-sink-u

CREATE _LO12-ops VFS-OPS-SIZE ALLOT
CREATE _LO12-binding VFS-BINDING-DESC-SIZE ALLOT
CREATE _LO12-identity PERSIST-IDENTITY-SIZE ALLOT
CREATE _LO12-bootstrap RID-SIZE ALLOT
CREATE _LO12-store PSTORE-SIZE ALLOT
CREATE _LO12-pwork PSTORE-WORK-SIZE ALLOT
LIBPA-RECORD-MAX PERSIST-RECORD-HEADER-SIZE + CONSTANT _LO12-buffer-u
_LO12-buffer-u XBUF _LO12-buffer
CREATE _LO12-adapter LIBPA-SIZE ALLOT
CREATE _LO12-objects OBJS-SIZE ALLOT
LIBPA-INDEX-WORK-SIZE XBUF _LO12-work
8192 CONSTANT _LO12-audit-map-capacity
_LO12-audit-map-capacity XBUF _LO12-audit-map
GUARD _LO12-guard

CREATE _LO12-draft LIBRARY-DOCUMENT-INITIAL-DRAFT-SIZE ALLOT
CREATE _LO12-entry LIB-ENTRY-SIZE ALLOT
CREATE _LO12-entry-a LIB-ENTRY-SIZE ALLOT
CREATE _LO12-entry-b LIB-ENTRY-SIZE ALLOT
CREATE _LO12-entry-next LIB-ENTRY-SIZE ALLOT
CREATE _LO12-entry-out LIB-ENTRY-SIZE ALLOT
CREATE _LO12-content LIB-CONTENT-SIZE ALLOT
CREATE _LO12-current LIBPA-CONTENT-DESCRIPTOR-SIZE ALLOT
CREATE _LO12-digest 32 ALLOT
CREATE _LO12-digest-b 32 ALLOT
CREATE _LO12-content-next LIB-CONTENT-SIZE ALLOT
CREATE _LO12-path 160 ALLOT
CREATE _LO12-sink-buffer 128 ALLOT
OBJS-ENTRY-SIZE 8 * XBUF _LO12-entries

: _LO12-assert  ( flag -- )
    1 _LO12-checks +!
    0= IF
        1 _LO12-fails +!
        ." LIBRARY OBJECTS L12 ASSERT " _LO12-checks @ . CR
    THEN ;

: _LO12-status  ( actual expected -- )
    2DUP <> IF
        ." LIBRARY OBJECTS L12 STATUS actual/expected "
        2DUP SWAP . . CR
    THEN
    = _LO12-assert ;

: _LO12-stack  ( -- )
    DEPTH _LO12-depth @ = DUP 0= IF
        ." LIBRARY OBJECTS L12 STACK " .S CR
    THEN
    _LO12-assert ;

\ Texts of 16 bytes and more get files of their own; shorter ones go to
\ packs of 4096 bytes.  Every save writes a search posting per 1-3-byte
\ substring of its text and title, so the texts and the title stay short.
: _LO12-long$  ( -- a u )
    S" Shared text one!" ;
: _LO12-other$  ( -- a u )
    S" Crash text, two." ;
: _LO12-third$  ( -- a u )
    S" Rows that differ" ;
: _LO12-first$  ( -- a u )
    S" Cut short first." ;
: _LO12-second$  ( -- a u )
    S" Cut short later." ;

: _LO12-setup  ( -- )
    VFS-RAM-OPS _LO12-ops VFS-OPS-SIZE MOVE
    VFS-RAM-BINDING _LO12-binding VFS-BINDING-DESC-SIZE MOVE
    _LO12-ops _LO12-binding VB.OPS !
    67108864 A-XMEM ARENA-NEW DUP 0= _LO12-assert DROP _LO12-arena !
    _LO12-arena @ _LO12-binding 0 VFS-NEW _LO12-ior ! _LO12-vfs !
    _LO12-ior @ 0= _LO12-assert
    _LO12-identity PERSIST-IDENTITY-SIZE 0x6F FILL
    _LO12-bootstrap RID-SIZE 0xA7 FILL
    S" /lo12-pages" S" /lo12-segment" S" /lo12-root-a" S" /lo12-root-b"
    _LO12-identity LIBPA-RECORD-MAX _LO12-vfs @ 0 0
    _LO12-guard 0 0 _LO12-store PSTORE-INIT PERSIST-S-OK _LO12-status
    _LO12-buffer _LO12-buffer-u _LO12-pwork
        PSTORE-WORK-INIT PERSIST-S-OK _LO12-status
    S" /lo12-objects" S" /lo12-packs" 16 4096 _LO12-vfs @ _LO12-objects
        OBJS-INIT PERSIST-S-OK _LO12-status
    _LO12-store _LO12-objects _LO12-adapter LIBPA-INIT
        LIBPA-S-OK _LO12-status
    _LO12-audit-map _LO12-audit-map-capacity
        _LO12-pwork _LO12-adapter _LO12-work
        LIBPA-INDEX-WORK-INIT LIBPA-S-OK _LO12-status
    _LO12-objects _LO12-work LIBPA-INDEX-OBJECTS-WORK OBJS-PREPARE
        PERSIST-S-OK _LO12-status
    _LO12-store _LO12-pwork PSTORE-PROVISION PERSIST-S-OK _LO12-status
    _LO12-adapter _LO12-work LIBPA-INDEX-OPEN LIBPA-S-ABSENT _LO12-status
    _LO12-bootstrap _LO12-adapter _LO12-work LIBPA-INDEX-PROVISION
        LIBPA-S-OK _LO12-status
    _LO12-stack ;

\ A managed document with TEXT, its RID and operation key named by bytes.
: _LO12-draft!  ( text-a text-u rid-byte operation-byte -- )
    _LO12-draft LIBRARY-DOCUMENT-INITIAL-DRAFT-INIT
    _LO12-draft LSDID.OPERATION-KEY RID-CLEAR
    _LO12-draft LSDID.OPERATION-KEY !
    _LO12-draft LSDID.ID RID-CLEAR
    _LO12-draft LSDID.ID !
    LIB-KIND-MANAGED-DOCUMENT _LO12-draft LSDID.KIND !
    LIB-MEDIA-TEXT-PLAIN _LO12-draft LSDID.MEDIA !
    _LO12-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+
        _LO12-draft LSDID.MUTATION-SEQUENCE !
    _LO12-draft LSDID.CONTENT-U ! _LO12-draft LSDID.CONTENT-A !
    S" o" DUP _LO12-draft LSDID.TITLE-U !
    _LO12-draft LSDID.TITLE SWAP MOVE
    0 0 _LO12-draft LIBRARY-DOCUMENT-INITIAL-DRAFT-FACTS!
        _LIBDV-S-OK _LO12-status
    _LO12-draft _LO12-entry _LO12-content
        LIBRARY-SERVICE-PREPARE-MANAGED-CREATE _LIBDV-S-OK _LO12-status ;

: _LO12-create  ( text-a text-u rid-byte operation-byte -- status )
    _LO12-draft!
    _LO12-entry _LO12-content 0 0
    _LO12-work LIBPA-INDEX-LOGICAL-GENERATION@ _LO12-entry-out
        _LO12-adapter _LO12-work LIBPA-DOCUMENT-CREATE-EXACT ;

: _LO12-tombstone  ( entry -- )
    >R
    R@ _LO12-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+ _LO12-entry-next
        LIBRARY-SERVICE-PREPARE-TOMBSTONE-NEXT _LIBDV-S-OK _LO12-status
    _LO12-entry-next _LO12-work LIBPA-INDEX-LOGICAL-GENERATION@
    R@ LIBE.DOMAIN-REVISION @
    _LO12-entry-out _LO12-adapter _LO12-work
        LIBPA-DOCUMENT-TOMBSTONE-EXACT LIBPA-S-OK _LO12-status
    _LO12-entry-out R> LIB-ENTRY-SIZE MOVE ;

\ Replace the content of the document ENTRY-OUT holds with TEXT.
: _LO12-replace  ( text-a text-u -- )
    >R >R
    _LO12-entry-out R> R>
    _LO12-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+
    _LO12-entry-next _LO12-content-next
        LIBRARY-SERVICE-PREPARE-CONTENT-NEXT _LIBDV-S-OK _LO12-status
    _LO12-entry-next _LO12-content-next
    _LO12-work LIBPA-INDEX-LOGICAL-GENERATION@
    _LO12-entry-out LIBE.DOMAIN-REVISION @
    _LO12-entry _LO12-adapter _LO12-work
        LIBPA-DOCUMENT-CONTENT-REPLACE-EXACT LIBPA-S-OK _LO12-status
    _LO12-entry _LO12-entry-out LIB-ENTRY-SIZE MOVE ;

\ The reference count of DIGEST's objects row, -1 when there is none.
: _LO12-count  ( digest -- count )
    _LO12-work _LIBPIX-OBJECT-ROW@
    DUP LIBPA-S-NOT-FOUND = IF DROP -1 EXIT THEN
    LIBPA-S-OK _LO12-status
    _LO12-work _LIBPIX.OBJECT-ROW _LIBPAO-COUNT + @ ;

: _LO12-loose-path  ( digest -- a u )
    S" /lo12-objects/" DUP _LO12-path-u ! _LO12-path SWAP MOVE
    _LO12-path _LO12-path-u @ + SHA3-256->HEX _LO12-path-u +!
    _LO12-path _LO12-path-u @ ;

: _LO12-present?  ( a u -- flag ) _LO12-vfs @ VFS-RESOLVE? NIP 0= ;

: _LO12-pending-count  ( -- n )
    0 _LO12-n !
    _LO12-work _LIBPIX-PENDING-CURSOR LIBPA-S-OK _LO12-status
    BEGIN _LO12-work _LIBPIX-PENDING-NEXT DUP LIBPA-S-OK = WHILE
        DROP 2DROP 2DROP 1 _LO12-n +!
    REPEAT
    LIBPA-S-NOT-FOUND _LO12-status 2DROP 2DROP
    _LO12-n @ ;

\ The entries of FOLDER of KIND, from one listing of at most eight.
: _LO12-listed  ( kind folder -- n )
    0 _LO12-entries 8 _LO12-objects _LO12-work LIBPA-INDEX-OBJECTS-WORK
        OBJS-LIST PERSIST-S-OK _LO12-status
    0 _LO12-n !
    0 ?DO
        DUP _LO12-entries I OBJS-ENTRY-SIZE * + OBJS-ENTRY.KIND @ = IF
            1 _LO12-n +!
        THEN
    LOOP
    DROP _LO12-n @ ;

: _LO12-sweep  ( -- status ) _LO12-adapter _LO12-work LIBPA-OBJECTS-SWEEP ;

\ Two documents keep one text in one file.  The first tombstone keeps it
\ for the second; the last lets it go to the pending list, and a settle
\ unlinks it once its own commit is durable.
: _LO12-shared-text  ( -- )
    _LO12-long$ 0x41 0x51 _LO12-create LIBPA-S-OK _LO12-status
    _LO12-entry-out _LO12-entry-a LIB-ENTRY-SIZE MOVE
    _LO12-content LIBCT.DIGEST _LO12-digest 32 MOVE
    _LO12-long$ 0x42 0x52 _LO12-create LIBPA-S-OK _LO12-status
    _LO12-entry-out _LO12-entry-b LIB-ENTRY-SIZE MOVE
    _LO12-digest _LO12-count 2 = _LO12-assert
    _LO12-digest _LO12-loose-path _LO12-present? _LO12-assert
    OBJS-E-LOOSE OBJS-FOLDER-OBJECTS _LO12-listed 1 = _LO12-assert
    _LO12-entry-a _LO12-tombstone
    _LO12-digest _LO12-count 1 = _LO12-assert
    _LO12-digest _LO12-loose-path _LO12-present? _LO12-assert
    _LO12-pending-count 0= _LO12-assert
    _LO12-entry-b _LO12-tombstone
    _LO12-digest _LO12-count -1 = _LO12-assert
    _LO12-pending-count 1 = _LO12-assert
    _LO12-digest _LO12-loose-path _LO12-present? _LO12-assert
    _LO12-adapter _LO12-work LIBPA-OBJECTS-SETTLE LIBPA-S-OK _LO12-status
    _LO12-pending-count 0= _LO12-assert
    _LO12-digest _LO12-loose-path _LO12-present? 0= _LO12-assert
    OBJS-E-LOOSE OBJS-FOLDER-OBJECTS _LO12-listed 0= _LO12-assert
    \ A settle with nothing pending changes nothing.
    _LO12-adapter _LO12-work LIBPA-OBJECTS-SETTLE LIBPA-S-OK _LO12-status
    _LO12-stack ;

: _LO12-fault  ( point ordinal context -- status )
    2DROP _LO12-fault-point @ = IF PERSIST-S-FAULT ELSE PERSIST-S-OK THEN ;

\ Crashes leave a named file no row names, a temporary file and a pack
\ no row names; the sweep removes all three, and the saves then succeed.
: _LO12-leftovers  ( -- )
    ['] _LO12-fault 0 _LO12-objects OBJS-FAULT-HOOK! PERSIST-S-OK _LO12-status
    OBJS-FAULT-RENAMED _LO12-fault-point !
    _LO12-other$ 0x43 0x53 _LO12-create LIBPA-S-FAULT _LO12-status
    _LO12-content LIBCT.DIGEST _LO12-digest 32 MOVE
    _LO12-digest _LO12-loose-path _LO12-present? _LO12-assert
    _LO12-digest _LO12-count -1 = _LO12-assert
    OBJS-FAULT-TEXT-SYNCED _LO12-fault-point !
    _LO12-other$ 0x43 0x53 _LO12-create LIBPA-S-FAULT _LO12-status
    OBJS-E-TMP OBJS-FOLDER-OBJECTS _LO12-listed 1 = _LO12-assert
    OBJS-FAULT-PACK-CREATED _LO12-fault-point !
    S" short" 0x44 0x54 _LO12-create LIBPA-S-FAULT _LO12-status
    OBJS-E-PACK OBJS-FOLDER-PACKS _LO12-listed 1 = _LO12-assert
    0 _LO12-fault-point !
    0 0 _LO12-objects OBJS-FAULT-HOOK! PERSIST-S-OK _LO12-status
    _LO12-sweep LIBPA-S-OK _LO12-status
    OBJS-E-TMP OBJS-FOLDER-OBJECTS _LO12-listed 0= _LO12-assert
    _LO12-digest _LO12-loose-path _LO12-present? 0= _LO12-assert
    OBJS-E-PACK OBJS-FOLDER-PACKS _LO12-listed 0= _LO12-assert
    _LO12-other$ 0x43 0x53 _LO12-create LIBPA-S-OK _LO12-status
    _LO12-digest _LO12-count 1 = _LO12-assert
    S" short" 0x44 0x54 _LO12-create LIBPA-S-OK _LO12-status
    OBJS-E-PACK OBJS-FOLDER-PACKS _LO12-listed 2 = _LO12-assert
    \ A sweep with nothing left over keeps every file.
    _LO12-sweep LIBPA-S-OK _LO12-status
    _LO12-digest _LO12-loose-path _LO12-present? _LO12-assert
    OBJS-E-PACK OBJS-FOLDER-PACKS _LO12-listed 2 = _LO12-assert
    _LO12-stack ;

\ A name the store did not make fails the sweep.
: _LO12-foreign  ( -- )
    S" /lo12-objects/notes" _LO12-vfs @ VFS-CREATE 0<> _LO12-assert
    _LO12-sweep LIBPA-S-CORRUPT _LO12-status
    S" /lo12-objects/notes" _LO12-vfs @ VFS-RM 0= _LO12-assert
    _LO12-sweep LIBPA-S-OK _LO12-status
    _LO12-stack ;

\ Publish TEXT's objects row with reference COUNT, outside any mutation.
: _LO12-count!  ( count digest -- )
    DUP _LO12-work _LIBPIX-OBJECT-ROW@ LIBPA-S-OK _LO12-status
    SWAP _LO12-work _LIBPIX.OBJECT-ROW _LIBPAO-COUNT + !
    _LO12-adapter _LO12-work LIBPA-INDEX-BEGIN LIBPA-S-OK _LO12-status
    _LO12-work _LIBPIX.KEY0 LIBPI-OBJECT-KEY LIB-S-OK _LO12-status
    _LO12-work _LIBPIX.KEY0 LIBPI-OBJECT-KEY-SIZE
    _LO12-work _LIBPIX.OBJECT-ROW LIBPA-OBJECT-ROW-SIZE
    _LIBPIX-OBJECTS _LO12-work _LIBPIX-PUT LIBPA-S-OK _LO12-status
    1 _LO12-work _LIBPIX.PHYSICAL-ONLY-N !
    _LO12-adapter _LO12-work LIBPA-INDEX-COMMIT LIBPA-S-OK _LO12-status ;

\ An objects row whose count disagrees with its references fails the
\ sweep's check before it removes anything; set right, it passes.
: _LO12-disagreement  ( -- )
    _LO12-third$ 0x45 0x55 _LO12-create LIBPA-S-OK _LO12-status
    _LO12-content LIBCT.DIGEST _LO12-digest 32 MOVE
    2 _LO12-digest _LO12-count!
    _LO12-sweep LIBPA-S-CORRUPT _LO12-status
    _LO12-digest _LO12-loose-path _LO12-present? _LO12-assert
    1 _LO12-digest _LO12-count!
    _LO12-sweep LIBPA-S-OK _LO12-status
    _LO12-stack ;

: _LO12-sink  ( logical-offset payload-a payload-u context -- status )
    DROP NIP DUP _LO12-sink-u +! 2DROP PERSIST-S-OK ;

\ A text whose file is gone reads as corrupt.
: _LO12-missing  ( -- )
    _LO12-entry-out LIBE.ID _LO12-entry _LO12-current
        _LO12-adapter _LO12-work LIBPA-DOCUMENT-READ LIBPA-S-OK _LO12-status
    0 _LO12-sink-u !
    _LO12-current 0 ['] _LO12-sink 0 _LO12-adapter _LO12-work
        LIBPA-CONTENT-STREAM LIBPA-S-OK _LO12-status
    _LO12-sink-u @ _LO12-third$ NIP = _LO12-assert
    _LO12-current _LIBPAC.DIGEST _LO12-objects
        _LO12-work LIBPA-INDEX-OBJECTS-WORK OBJS-UNLINK-LOOSE
        PERSIST-S-OK _LO12-status
    _LO12-current 0 ['] _LO12-sink 0 _LO12-adapter _LO12-work
        LIBPA-CONTENT-STREAM LIBPA-S-CORRUPT _LO12-status
    _LO12-stack ;

\ A settle cut short after its commit: the first file goes, the fault
\ stops the second, and the sweep removes the file no row names.
: _LO12-settle-cut  ( -- )
    _LO12-first$ 0x47 0x57 _LO12-create LIBPA-S-OK _LO12-status
    _LO12-content LIBCT.DIGEST _LO12-digest 32 MOVE
    _LO12-second$ _LO12-replace
    _LO12-content-next LIBCT.DIGEST _LO12-digest-b 32 MOVE
    _LO12-digest _LO12-count 1 = _LO12-assert
    _LO12-digest-b _LO12-count 1 = _LO12-assert
    _LO12-entry-out _LO12-tombstone
    _LO12-pending-count 2 = _LO12-assert
    ['] _LO12-fault 0 _LO12-objects OBJS-FAULT-HOOK! PERSIST-S-OK _LO12-status
    OBJS-FAULT-REMOVED _LO12-fault-point !
    _LO12-adapter _LO12-work LIBPA-OBJECTS-SETTLE LIBPA-S-FAULT _LO12-status
    0 _LO12-fault-point !
    0 0 _LO12-objects OBJS-FAULT-HOOK! PERSIST-S-OK _LO12-status
    _LO12-pending-count 0= _LO12-assert
    _LO12-digest _LO12-count -1 = _LO12-assert
    _LO12-digest-b _LO12-count -1 = _LO12-assert
    _LO12-digest _LO12-loose-path _LO12-present?
    _LO12-digest-b _LO12-loose-path _LO12-present? + -1 = _LO12-assert
    _LO12-sweep LIBPA-S-OK _LO12-status
    _LO12-digest _LO12-loose-path _LO12-present? 0= _LO12-assert
    _LO12-digest-b _LO12-loose-path _LO12-present? 0= _LO12-assert
    _LO12-stack ;

: _LO12-RUN  ( -- )
    0 _LO12-checks ! 0 _LO12-fails ! DEPTH _LO12-depth !
    0 _LO12-fault-point !
    ." LIBRARY OBJECTS L12 PHASE 1" CR _LO12-setup
    ." LIBRARY OBJECTS L12 PHASE 2" CR _LO12-shared-text
    ." LIBRARY OBJECTS L12 PHASE 3" CR _LO12-leftovers
    ." LIBRARY OBJECTS L12 PHASE 4" CR _LO12-foreign
    ." LIBRARY OBJECTS L12 PHASE 5" CR _LO12-disagreement
    ." LIBRARY OBJECTS L12 PHASE 6" CR _LO12-missing
    ." LIBRARY OBJECTS L12 PHASE 7" CR _LO12-settle-cut
    _LO12-stack
    _LO12-fails @ IF
        ." LIBRARY OBJECTS L12 FAIL " _LO12-fails @ .
        ." /" _LO12-checks @ . CR
    ELSE
        ." LIBRARY OBJECTS L12 PASS " _LO12-checks @ . CR
    THEN ;
