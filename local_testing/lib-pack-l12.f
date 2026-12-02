\ Contracts for packing old loose texts as deltas.  Documents with several
\ revisions on a RAM volume leave their older texts in files of their own;
\ once those weigh a pack's size, a packing run writes them into a delta
\ pack over several upkeep steps.  Every version reads back the same
\ after it, a text named again while a run is under way leaves a dead
\ record, a restored packed text gets a file of its own, a fault at each
\ step of a run leaves only what the open sweep removes, a full volume's
\ reclaim deletes a delta pack whole and copies nothing, a run starts at
\ the weighted count, packs follow the volume's size, and a version
\ rebuilds in memory sized by it.

PROVIDED akashic-library-pack-l12-contracts

VARIABLE _LP12-checks
VARIABLE _LP12-fails
VARIABLE _LP12-depth
VARIABLE _LP12-arena
VARIABLE _LP12-vfs
VARIABLE _LP12-ior
VARIABLE _LP12-quota
VARIABLE _LP12-used
VARIABLE _LP12-ram-write
VARIABLE _LP12-ram-truncate
VARIABLE _LP12-ram-unlink
VARIABLE _LP12-ram-rename
VARIABLE _LP12-blocks
VARIABLE _LP12-files
VARIABLE _LP12-namemax
VARIABLE _LP12-u
VARIABLE _LP12-steps
VARIABLE _LP12-fault-point
VARIABLE _LP12-freed
VARIABLE _LP12-rounds
VARIABLE _LP12-seq
VARIABLE _LP12-dead
VARIABLE _LP12-path-u
VARIABLE _LP12-kept-n
VARIABLE _LP12-loose-min
VARIABLE _LP12-pack-size
VARIABLE _LP12-vrid
VARIABLE _LP12-seq-b

CREATE _LP12-ops VFS-OPS-SIZE ALLOT
CREATE _LP12-binding VFS-BINDING-DESC-SIZE ALLOT
CREATE _LP12-identity PERSIST-IDENTITY-SIZE ALLOT
CREATE _LP12-bootstrap RID-SIZE ALLOT
LIBPA-RECORD-MAX PERSIST-RECORD-HEADER-SIZE + CONSTANT _LP12-buffer-u
8192 CONSTANT _LP12-audit-map-u

CREATE _LP12-store PSTORE-SIZE ALLOT
CREATE _LP12-pwork PSTORE-WORK-SIZE ALLOT
_LP12-buffer-u XBUF _LP12-buffer
CREATE _LP12-adapter LIBPA-SIZE ALLOT
CREATE _LP12-objects OBJS-SIZE ALLOT
LIBPA-INDEX-WORK-SIZE XBUF _LP12-work
_LP12-audit-map-u XBUF _LP12-audit-map
OBJS-WORK-SIZE XBUF _LP12-source
GUARD _LP12-guard

CREATE _LP12-store-c PSTORE-SIZE ALLOT
CREATE _LP12-pwork-c PSTORE-WORK-SIZE ALLOT
_LP12-buffer-u XBUF _LP12-buffer-c
CREATE _LP12-adapter-c LIBPA-SIZE ALLOT
LIBPA-INDEX-WORK-SIZE XBUF _LP12-work-c
_LP12-audit-map-u XBUF _LP12-audit-map-c
GUARD _LP12-guard-c

CREATE _LP12-draft LIBRARY-DOCUMENT-INITIAL-DRAFT-SIZE ALLOT
CREATE _LP12-entry LIB-ENTRY-SIZE ALLOT
CREATE _LP12-entry-next LIB-ENTRY-SIZE ALLOT
CREATE _LP12-cur-a LIB-ENTRY-SIZE ALLOT
CREATE _LP12-cur-b LIB-ENTRY-SIZE ALLOT
CREATE _LP12-content LIB-CONTENT-SIZE ALLOT
CREATE _LP12-content-next LIB-CONTENT-SIZE ALLOT
CREATE _LP12-kept-d LIBPA-CONTENT-DESCRIPTOR-SIZE ALLOT
CREATE _LP12-facts LIBRARY-RETAINED-CONTENT-FACTS-SIZE ALLOT
CREATE _LP12-read-rid RID-SIZE ALLOT
CREATE _LP12-digest 32 ALLOT
CREATE _LP12-path 160 ALLOT
CREATE _LP12-statfs VFS-STATFS-SIZE ALLOT
5000 CONSTANT _LP12-text-max
_LP12-text-max XBUF _LP12-text
_LP12-text-max XBUF _LP12-got

: _LP12-assert  ( flag -- )
    1 _LP12-checks +!
    0= IF
        1 _LP12-fails +!
        ." LIBRARY PACK L12 ASSERT " _LP12-checks @ . CR
    THEN ;

: _LP12-status  ( actual expected -- )
    2DUP <> IF
        ." LIBRARY PACK L12 STATUS actual/expected "
        2DUP SWAP . . CR
    THEN
    = _LP12-assert ;

: _LP12-stack  ( -- )
    DEPTH _LP12-depth @ = DUP 0= IF
        ." LIBRARY PACK L12 STACK " .S CR
    THEN
    _LP12-assert ;

\ ---------------------------------------------------------------------
\ A RAM volume held to a quota, with the facts STATFS answers
\ ---------------------------------------------------------------------
\ The volume counts its files' space in whole blocks of 4,096 bytes, as
\ ext4 allocates it.  STATFS answers BLOCKS blocks of that size, FILES
\ inodes and names of NAMEMAX bytes, and the blocks the quota leaves.

4096 CONSTANT _LP12-BLOCK

: _LP12-blocks-of  ( size -- bytes )
    _LP12-BLOCK 1- + _LP12-BLOCK / _LP12-BLOCK * ;

: _LP12-room?  ( growth -- flag )
    DUP 0> 0= IF DROP -1 EXIT THEN
    _LP12-used @ + _LP12-quota @ <= ;

: _LP12-write  ( buf len off inode vfs -- actual ior )
    2 PICK 4 PICK + 2 PICK IN.SIZE-LO @ MAX _LP12-blocks-of
    2 PICK IN.SIZE-LO @ _LP12-blocks-of -
    DUP _LP12-room? 0= IF
        DROP 2DROP 2DROP DROP 0 VFS-E-NOSPC EXIT
    THEN
    >R _LP12-ram-write @ EXECUTE
    DUP 0= IF R@ _LP12-used +! THEN
    R> DROP ;

: _LP12-truncate  ( inode vfs -- ior )
    OVER IN.SIZE-LO @ _LP12-blocks-of _VTR-OLD-SIZE @ _LP12-blocks-of -
    DUP _LP12-room? 0= IF DROP 2DROP VFS-E-NOSPC EXIT THEN
    >R _LP12-ram-truncate @ EXECUTE
    DUP 0= IF R@ _LP12-used +! THEN
    R> DROP ;

: _LP12-unlink  ( inode vfs -- ior )
    OVER IN.SIZE-LO @ _LP12-blocks-of >R
    _LP12-ram-unlink @ EXECUTE
    DUP 0= IF R@ NEGATE _LP12-used +! THEN
    R> DROP ;

: _LP12-rename  ( new-a new-u inode new-parent victim flags vfs -- ior )
    2 PICK DUP IF IN.SIZE-LO @ _LP12-blocks-of THEN >R
    _LP12-ram-rename @ EXECUTE
    DUP 0= IF R@ NEGATE _LP12-used +! THEN
    R> DROP ;

: _LP12-statfs-op  ( buf bytes vfs -- ior )
    2DROP DUP VFS-STATFS-SIZE 0 FILL
    _LP12-BLOCK OVER VSF.BSIZE ! _LP12-BLOCK OVER VSF.FRSIZE !
    _LP12-blocks @ OVER VSF.BLOCKS !
    _LP12-blocks @ _LP12-BLOCK * _LP12-used @ - 0 MAX _LP12-BLOCK /
        2DUP SWAP VSF.BFREE ! OVER VSF.BAVAIL !
    _LP12-files @ OVER VSF.FILES ! _LP12-files @ OVER VSF.FFREE !
    _LP12-namemax @ SWAP VSF.NAMEMAX !
    0 ;

: _LP12-op!  ( xt op -- ) CELLS _LP12-ops + ! ;

: _LP12-volume  ( -- )
    VFS-RAM-OPS _LP12-ops VFS-OPS-SIZE MOVE
    VFS-RAM-BINDING _LP12-binding VFS-BINDING-DESC-SIZE MOVE
    _LP12-ops _LP12-binding VB.OPS !
    VFS-RAM-CAPS VFS-CAP-STATFS OR _LP12-binding VB.CAPS !
    VFS-RAM-OPS VFS-OP-WRITE CELLS + @ _LP12-ram-write !
    VFS-RAM-OPS VFS-OP-TRUNCATE CELLS + @ _LP12-ram-truncate !
    VFS-RAM-OPS VFS-OP-UNLINK CELLS + @ _LP12-ram-unlink !
    VFS-RAM-OPS VFS-OP-RENAME CELLS + @ _LP12-ram-rename !
    ['] _LP12-write VFS-OP-WRITE _LP12-op!
    ['] _LP12-truncate VFS-OP-TRUNCATE _LP12-op!
    ['] _LP12-unlink VFS-OP-UNLINK _LP12-op!
    ['] _LP12-rename VFS-OP-RENAME _LP12-op!
    ['] _LP12-statfs-op VFS-OP-STATFS _LP12-op!
    PERSIST-MAX-SIGNED _LP12-quota !
    0 _LP12-used !
    67108864 A-XMEM ARENA-NEW DUP 0= _LP12-assert DROP _LP12-arena !
    _LP12-arena @ _LP12-binding 0 VFS-NEW _LP12-ior ! _LP12-vfs !
    _LP12-ior @ 0= _LP12-assert ;

\ The volume is full: no byte more than its files hold.
: _LP12-full  ( -- ) _LP12-used @ _LP12-quota ! ;

\ ---------------------------------------------------------------------
\ The Library on it
\ ---------------------------------------------------------------------

: _LP12-paths  ( -- page-a page-u seg-a seg-u ra-a ra-u rb-a rb-u )
    S" /lp12-pages" S" /lp12-segment" S" /lp12-root-a" S" /lp12-root-b" ;

\ The objects store binds with LOOSE-MIN and PACK-SIZE as given, or, when
\ LOOSE-MIN is zero, with the policy the volume's STATFS gives.
: _LP12-objects-init  ( -- )
    _LP12-loose-min @ IF
        S" /lp12-objects" S" /lp12-packs"
        _LP12-loose-min @ _LP12-pack-size @ _LP12-vfs @ _LP12-objects
            OBJS-INIT PERSIST-S-OK _LP12-status
    ELSE
        S" /lp12-objects" S" /lp12-packs" _LP12-vfs @ _LP12-objects
            OBJS-INIT-VOLUME PERSIST-S-OK _LP12-status
    THEN ;

\ A Library whose texts are U bytes long, on a store bound as
\ _LP12-objects-init binds it.
: _LP12-setup  ( loose-min pack-size u -- )
    _LP12-u ! _LP12-pack-size ! _LP12-loose-min !
    _LP12-volume
    _LP12-identity PERSIST-IDENTITY-SIZE 0x5D FILL
    _LP12-bootstrap RID-SIZE 0xB4 FILL
    _LP12-paths _LP12-identity LIBPA-RECORD-MAX _LP12-vfs @ 0 0
    _LP12-guard 0 0 _LP12-store PSTORE-INIT PERSIST-S-OK _LP12-status
    _LP12-buffer _LP12-buffer-u _LP12-pwork
        PSTORE-WORK-INIT PERSIST-S-OK _LP12-status
    _LP12-objects-init
    _LP12-source OBJS-WORK-INIT PERSIST-S-OK _LP12-status
    _LP12-store _LP12-objects _LP12-adapter LIBPA-INIT
        LIBPA-S-OK _LP12-status
    _LP12-audit-map _LP12-audit-map-u _LP12-pwork _LP12-adapter _LP12-work
        LIBPA-INDEX-WORK-INIT LIBPA-S-OK _LP12-status
    _LP12-objects _LP12-work LIBPA-INDEX-OBJECTS-WORK OBJS-PREPARE
        PERSIST-S-OK _LP12-status
    _LP12-store _LP12-pwork PSTORE-PROVISION PERSIST-S-OK _LP12-status
    _LP12-adapter _LP12-work LIBPA-INDEX-OPEN LIBPA-S-ABSENT _LP12-status
    _LP12-bootstrap _LP12-adapter _LP12-work LIBPA-INDEX-PROVISION
        LIBPA-S-OK _LP12-status ;

\ A second descriptor opens the same files from cold, as recovery does,
\ and its audit checks every row, the waiting texts' weights included.
: _LP12-cold-open  ( -- status )
    _LP12-paths _LP12-identity LIBPA-RECORD-MAX _LP12-vfs @ 0 0
    _LP12-guard-c 0 0 _LP12-store-c PSTORE-INIT PERSIST-S-OK _LP12-status
    _LP12-buffer-c _LP12-buffer-u _LP12-pwork-c
        PSTORE-WORK-INIT PERSIST-S-OK _LP12-status
    _LP12-store-c _LP12-objects _LP12-adapter-c LIBPA-INIT
        LIBPA-S-OK _LP12-status
    _LP12-audit-map-c _LP12-audit-map-u _LP12-pwork-c _LP12-adapter-c
        _LP12-work-c LIBPA-INDEX-WORK-INIT LIBPA-S-OK _LP12-status
    _LP12-store-c _LP12-pwork-c PSTORE-PROVISION PERSIST-S-OK _LP12-status
    _LP12-adapter-c _LP12-work-c LIBPA-INDEX-OPEN ;

\ Variant N of document RID's text, U bytes: a header line naming both,
\ then lines that every variant shares.
: _LP12-text!  ( n rid -- )
    S" Pack r0 v000" _LP12-text SWAP MOVE
    10 MOD 48 + _LP12-text 6 + C!
    1000 MOD 10 /MOD 10 /MOD
    48 + _LP12-text 9 + C! 48 + _LP12-text 10 + C! 48 + _LP12-text 11 + C!
    10 _LP12-text 12 + C!
    13
    BEGIN DUP _LP12-u @ < WHILE
        S" the pack keeps old text"
        _LP12-u @ 3 PICK - MIN
        2 PICK _LP12-text + SWAP
        DUP >R MOVE R> +
        DUP _LP12-u @ < IF 10 OVER _LP12-text + C! 1+ THEN
    REPEAT
    DROP ;

\ Create document RID with variant 0; CUR takes its entry.
: _LP12-create  ( rid cur -- status )
    >R
    0 OVER _LP12-text!
    _LP12-draft LIBRARY-DOCUMENT-INITIAL-DRAFT-INIT
    _LP12-draft LSDID.OPERATION-KEY RID-CLEAR
    DUP 4096 + _LP12-draft LSDID.OPERATION-KEY !
    _LP12-draft LSDID.ID RID-CLEAR
    _LP12-draft LSDID.ID !
    LIB-KIND-MANAGED-DOCUMENT _LP12-draft LSDID.KIND !
    LIB-MEDIA-TEXT-PLAIN _LP12-draft LSDID.MEDIA !
    _LP12-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+
        _LP12-draft LSDID.MUTATION-SEQUENCE !
    _LP12-u @ _LP12-draft LSDID.CONTENT-U !
    _LP12-text _LP12-draft LSDID.CONTENT-A !
    S" p" DUP _LP12-draft LSDID.TITLE-U !
    _LP12-draft LSDID.TITLE SWAP MOVE
    0 0 _LP12-draft LIBRARY-DOCUMENT-INITIAL-DRAFT-FACTS!
        _LIBDV-S-OK _LP12-status
    _LP12-draft _LP12-entry-next _LP12-content
        LIBRARY-SERVICE-PREPARE-MANAGED-CREATE _LIBDV-S-OK _LP12-status
    _LP12-entry-next _LP12-content 0 0
    _LP12-work LIBPA-INDEX-LOGICAL-GENERATION@ _LP12-entry
    _LP12-adapter _LP12-work LIBPA-DOCUMENT-CREATE-EXACT
    DUP LIBPA-S-OK = IF _LP12-entry R@ LIB-ENTRY-SIZE MOVE THEN
    R> DROP ;

\ Replace the text of the document CUR holds with variant N of RID's.
: _LP12-edit  ( n rid cur -- status )
    >R
    _LP12-text!
    R@ _LP12-text _LP12-u @
    _LP12-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+
    _LP12-entry-next _LP12-content-next
        LIBRARY-SERVICE-PREPARE-CONTENT-NEXT _LIBDV-S-OK _LP12-status
    _LP12-entry-next _LP12-content-next
    _LP12-work LIBPA-INDEX-LOGICAL-GENERATION@
    R@ LIBE.DOMAIN-REVISION @
    _LP12-entry _LP12-adapter _LP12-work
        LIBPA-DOCUMENT-CONTENT-REPLACE-EXACT
    DUP LIBPA-S-OK = IF _LP12-entry R@ LIB-ENTRY-SIZE MOVE THEN
    R> DROP ;

\ Variants FROM to TO-1 of RID's text, one edit each.
: _LP12-edits  ( to from rid cur -- )
    2SWAP ?DO
        I 2 PICK 2 PICK _LP12-edit LIBPA-S-OK _LP12-status
    LOOP
    2DROP ;

\ Restore kept revision DOMAIN of the document CUR holds.
: _LP12-restore  ( domain cur -- status )
    >R
    R@ LIBE.ID OVER _LP12-kept-d _LP12-adapter _LP12-work
        LIBPA-HISTORY-READ LIBPA-S-OK _LP12-status
    _LP12-kept-d _LP12-facts _LIBPA-DESCRIPTOR>RETAINED-FACTS
        LIBPA-S-OK _LP12-status
    R@ _LP12-facts _LP12-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+
    _LP12-entry-next
        LIBRARY-SERVICE-PREPARE-RETAINED-RESTORE _LIBDV-S-OK _LP12-status
    _LP12-entry-next SWAP
    _LP12-work LIBPA-INDEX-LOGICAL-GENERATION@
    R@ LIBE.DOMAIN-REVISION @
    _LP12-entry _LP12-adapter _LP12-work
        LIBPA-DOCUMENT-RESTORE-RETAINED-EXACT
    DUP LIBPA-S-OK = IF _LP12-entry R@ LIB-ENTRY-SIZE MOVE THEN
    R> DROP ;

: _LP12-sink  ( logical-offset payload-a payload-u context -- status )
    DROP ROT _LP12-got + SWAP MOVE PERSIST-S-OK ;

\ Kept revision DOMAIN of document RID, whose descriptor KEPT-D takes:
\ its status.
: _LP12-kept  ( domain rid -- status )
    _LP12-read-rid RID-CLEAR _LP12-read-rid !
    _LP12-read-rid SWAP _LP12-kept-d _LP12-adapter _LP12-work
        LIBPA-HISTORY-READ ;

\ The text KEPT-D names reads back as variant N of RID's.
: _LP12-reads?  ( n rid -- )
    _LP12-text!
    _LP12-got _LP12-u @ 0 FILL
    _LP12-kept-d 0 _LP12-u @ ['] _LP12-sink 0
        _LP12-adapter _LP12-work LIBPA-CONTENT-RANGE LIBPA-S-OK _LP12-status
    _LP12-got _LP12-u @ _LP12-text _LP12-u @ COMPARE 0= _LP12-assert ;

\ Kept revision DOMAIN of RID reads back as variant N.
: _LP12-version?  ( n domain rid -- )
    DUP >R _LP12-kept LIBPA-S-OK _LP12-status R> _LP12-reads? ;

\ Revisions FROM to TO-1 of RID are variants 0 to TO-FROM-1, as edits
\ made them: revision D holds variant D-1.
: _LP12-versions?  ( to from rid -- )
    _LP12-vrid !
    ?DO I 1- I _LP12-vrid @ _LP12-version? LOOP ;

\ The objects row of the text KEPT-D names, published.
: _LP12-row  ( -- )
    _LP12-kept-d _LIBPAC.DIGEST _LP12-work _LIBPIX-OBJECT-ROW@
        LIBPA-S-OK _LP12-status ;

: _LP12-row-kind  ( -- kind )
    _LP12-row _LP12-work _LIBPIX.OBJECT-ROW OBJS-LOC.KIND @ ;

\ Whether the text KEPT-D names has a file of its own.
: _LP12-loose-file?  ( -- flag )
    S" /lp12-objects/" DUP _LP12-path-u ! _LP12-path SWAP MOVE
    _LP12-kept-d _LIBPAC.DIGEST _LP12-path _LP12-path-u @ + SHA3-256->HEX
        _LP12-path-u +!
    _LP12-path _LP12-path-u @ _LP12-vfs @ VFS-RESOLVE? NIP 0= ;

\ Pack SEQ's row, published, into the work's PACK-ROW.
: _LP12-pack-row  ( seq -- )
    _LP12-work _LIBPIX-PACK-ROW@ LIBPA-S-OK _LP12-status ;

: _LP12-pack-field  ( offset -- value ) _LP12-work _LIBPIX.PACK-ROW + @ ;

\ Whether pack SEQ has a file.
: _LP12-pack-file?  ( seq -- flag )
    _LP12-objects _LP12-source OBJS-PACK-BYTES NIP PERSIST-S-OK = ;

\ Step packing until a run ends or a step answers other than OK.  STEPS
\ counts the steps.
: _LP12-pack-run  ( -- status )
    0 _LP12-steps !
    BEGIN
        _LP12-adapter _LP12-work LIBPA-PACK-STEP
        1 _LP12-steps +!
        DUP LIBPA-S-OK <> IF EXIT THEN
        _LP12-work _LIBPIX.PK-STATE @ 0= IF EXIT THEN
        DROP
    AGAIN ;

: _LP12-leftovers  ( -- n )
    _LP12-adapter _LP12-work LIBPA-OBJECTS-LEFTOVERS LIBPA-S-OK _LP12-status ;

: _LP12-begin  ( -- )
    0 _LP12-checks ! 0 _LP12-fails ! DEPTH _LP12-depth !
    0 _LP12-rounds ! 0 _LP12-freed ! 0 _LP12-fault-point !
    16384 _LP12-blocks ! 16384 _LP12-files ! 255 _LP12-namemax ! ;

: _LP12-end  ( -- )
    _LP12-stack
    _LP12-fails @ IF
        ." LIBRARY PACK L12 FAIL " _LP12-fails @ .
        ." /" _LP12-checks @ . CR
    ELSE
        ." LIBRARY PACK L12 PASS " _LP12-checks @ . CR
    THEN ;

\ ---------------------------------------------------------------------
\ Versions before and after a run
\ ---------------------------------------------------------------------
\ 397-byte texts get files of their own from 64 bytes and weigh 465
\ bytes each; packs are cut at 4,096 bytes, so nine waiting texts start a
\ run, and each step takes one text.

397 CONSTANT _LP12-SHORT-U

\ Documents 1 and 2 with six revisions each: ten kept revisions wait.
: _LP12-two-documents  ( -- )
    1 _LP12-cur-a _LP12-create LIBPA-S-OK _LP12-status
    2 _LP12-cur-b _LP12-create LIBPA-S-OK _LP12-status
    6 1 DO
        I 1 _LP12-cur-a _LP12-edit LIBPA-S-OK _LP12-status
        I 2 _LP12-cur-b _LP12-edit LIBPA-S-OK _LP12-status
    LOOP ;

: _LP12-RUN-VERSIONS  ( -- )
    _LP12-begin
    64 4096 _LP12-SHORT-U _LP12-setup
    _LP12-two-documents
    _LP12-work LIBPA-LOOSE-AGED@ 10 _LP12-SHORT-U OBJS-RECORD-BYTES * =
        _LP12-assert
    _LP12-work LIBPA-PACK-DUE? _LP12-assert
    7 1 1 _LP12-versions? 7 1 2 _LP12-versions?
    \ The first step starts a run and writes one text into the
    \ temporary pack.
    _LP12-adapter _LP12-work LIBPA-PACK-STEP LIBPA-S-OK _LP12-status
    _LP12-work _LIBPIX.PK-STATE @ 0<> _LP12-assert
    _LP12-work _LIBPIX.PK-LIST-N @ 9 = _LP12-assert
    S" /lp12-packs/tmp-0000000000000000" _LP12-vfs @ VFS-RESOLVE? NIP 0=
        _LP12-assert
    \ Between steps, a restore names document 1's newest waiting text, the
    \ one written first, again: its record goes dead, and the deltas taken
    \ from it still read.
    5 _LP12-cur-a _LP12-restore LIBPA-S-OK _LP12-status
    _LP12-pack-run LIBPA-S-OK _LP12-status
    _LP12-steps @ 7 >= _LP12-assert
    _LP12-work _LIBPIX.PK-SEQ @ DUP _LP12-seq ! _LP12-pack-row
    _LIBPAK-STATE _LP12-pack-field _LIBPAK-DELTA = _LP12-assert
    _LIBPAK-DEAD _LP12-pack-field DUP _LP12-dead !
        _LP12-SHORT-U OBJS-RECORD-BYTES = _LP12-assert
    _LIBPAK-LENGTH _LP12-pack-field 4096 <= _LP12-assert
    _LIBPAK-LENGTH _LP12-pack-field _LP12-dead @ > _LP12-assert
    _LP12-seq @ _LP12-pack-file? _LP12-assert
    \ Every version reads back the same; the restore added revision 7.
    7 1 1 _LP12-versions? 7 1 2 _LP12-versions?
    4 7 1 _LP12-version?
    \ The packed texts' files went; the restored one keeps its own.
    1 1 _LP12-kept LIBPA-S-OK _LP12-status
    _LP12-row-kind OBJS-PACKED = _LP12-assert
    _LP12-loose-file? 0= _LP12-assert
    5 1 _LP12-kept LIBPA-S-OK _LP12-status
    _LP12-row-kind OBJS-LOOSE = _LP12-assert
    _LP12-loose-file? _LP12-assert
    \ Two texts wait still, the newest kept revision of each document.
    _LP12-work LIBPA-LOOSE-AGED@ 2 _LP12-SHORT-U OBJS-RECORD-BYTES * =
        _LP12-assert
    _LP12-work LIBPA-PACK-DUE? 0= _LP12-assert
    \ The oldest version rebuilds through three deltas in memory sized by
    \ it.
    0 1 2 _LP12-version?
    _LP12-work LIBPA-INDEX-OBJECTS-WORK OBJS-REBUILD-PEAK@
        DUP _LP12-SHORT-U > _LP12-assert _LP12-SHORT-U 3 * < _LP12-assert
    \ A restore of a packed revision gives its text a file of its own and
    \ leaves its record dead.
    2 _LP12-cur-a _LP12-restore LIBPA-S-OK _LP12-status
    2 1 _LP12-kept LIBPA-S-OK _LP12-status
    _LP12-row-kind OBJS-LOOSE = _LP12-assert
    _LP12-loose-file? _LP12-assert
    1 8 1 _LP12-version?
    _LP12-seq @ _LP12-pack-row
    _LIBPAK-DEAD _LP12-pack-field _LP12-dead @ > _LP12-assert
    7 1 1 _LP12-versions?
    _LP12-adapter _LP12-work LIBPA-OBJECTS-LEFTOVERS LIBPA-S-OK _LP12-status
        0= _LP12-assert
    _LP12-cold-open LIBPA-S-OK _LP12-status
    _LP12-end ;

\ ---------------------------------------------------------------------
\ Faults during a run
\ ---------------------------------------------------------------------

: _LP12-fault  ( point ordinal context -- status )
    2DROP _LP12-fault-point @ = IF PERSIST-S-FAULT ELSE PERSIST-S-OK THEN ;

\ A run meets a fault at POINT: it gives up or its settle stops, the open
\ sweep removes what it left, and every version still reads.
: _LP12-fault-at  ( point -- )
    _LP12-fault-point !
    ['] _LP12-fault 0 _LP12-objects OBJS-FAULT-HOOK! PERSIST-S-OK _LP12-status
    _LP12-pack-run LIBPA-S-FAULT _LP12-status
    0 _LP12-fault-point !
    0 0 _LP12-objects OBJS-FAULT-HOOK! PERSIST-S-OK _LP12-status
    _LP12-work _LIBPIX.PK-STATE @ 0= _LP12-assert
    _LP12-adapter _LP12-work LIBPA-OBJECTS-SWEEP LIBPA-S-OK _LP12-status
    _LP12-leftovers 0= _LP12-assert
    11 1 1 _LP12-versions?
    _LP12-stack ;

: _LP12-RUN-FAULTS  ( -- )
    _LP12-begin
    64 4096 _LP12-SHORT-U _LP12-setup
    1 _LP12-cur-a _LP12-create LIBPA-S-OK _LP12-status
    11 1 1 _LP12-cur-a _LP12-edits
    _LP12-work LIBPA-PACK-DUE? _LP12-assert
    OBJS-FAULT-PACK-CREATED _LP12-fault-at
    OBJS-FAULT-TEXT-WRITTEN _LP12-fault-at
    OBJS-FAULT-TEXT-SYNCED _LP12-fault-at
    OBJS-FAULT-RENAMED _LP12-fault-at
    \ None of those runs committed: every text still waits.
    _LP12-work LIBPA-PACK-DUE? _LP12-assert
    \ A fault in the settle after the commit: the texts are packed and the
    \ sweep removes the files the settle left.
    OBJS-FAULT-REMOVED _LP12-fault-at
    _LP12-work LIBPA-PACK-DUE? 0= _LP12-assert
    1 1 _LP12-kept LIBPA-S-OK _LP12-status
    _LP12-row-kind OBJS-PACKED = _LP12-assert
    _LP12-loose-file? 0= _LP12-assert
    _LP12-cold-open LIBPA-S-OK _LP12-status
    _LP12-end ;

\ ---------------------------------------------------------------------
\ A pack let go, and a full volume
\ ---------------------------------------------------------------------

\ The document ENTRY holds goes: its revisions and their texts.
: _LP12-tombstone  ( cur -- )
    >R
    R@ _LP12-work LIBPA-INDEX-MUTATION-SEQUENCE@ 1+ _LP12-entry-next
        LIBRARY-SERVICE-PREPARE-TOMBSTONE-NEXT _LIBDV-S-OK _LP12-status
    _LP12-entry-next _LP12-work LIBPA-INDEX-LOGICAL-GENERATION@
    R@ LIBE.DOMAIN-REVISION @
    _LP12-entry _LP12-adapter _LP12-work
        LIBPA-DOCUMENT-TOMBSTONE-EXACT LIBPA-S-OK _LP12-status
    _LP12-entry R> LIB-ENTRY-SIZE MOVE ;

\ Packs are cut at 2,048 bytes, so five waiting texts start a run.
\ Documents 1 and 2 have five kept revisions each, packed by a run each;
\ three more edits leave document 2 three loose kept revisions.  Document
\ 1 goes: its pack goes whole and document 2's versions all read from
\ theirs.  Then on a full volume the reclaim deletes document 2's kept
\ revisions, oldest first, and its pack goes whole too: nothing is
\ copied, no spare is made, and the save runs on the space freed.
: _LP12-RUN-FULL  ( -- )
    _LP12-begin
    64 2048 _LP12-SHORT-U _LP12-setup
    1 _LP12-cur-a _LP12-create LIBPA-S-OK _LP12-status
    6 1 1 _LP12-cur-a _LP12-edits
    _LP12-pack-run LIBPA-S-OK _LP12-status
    _LP12-work _LIBPIX.PK-SEQ @ _LP12-seq !
    2 _LP12-cur-b _LP12-create LIBPA-S-OK _LP12-status
    6 1 2 _LP12-cur-b _LP12-edits
    _LP12-pack-run LIBPA-S-OK _LP12-status
    _LP12-work _LIBPIX.PK-SEQ @ DUP _LP12-seq @ > _LP12-assert
        _LP12-seq-b !
    _LP12-seq @ _LP12-pack-file? _LP12-assert
    _LP12-seq-b @ _LP12-pack-file? _LP12-assert
    9 6 2 _LP12-cur-b _LP12-edits
    _LP12-cur-a _LP12-tombstone
    _LP12-adapter _LP12-work LIBPA-OBJECTS-SETTLE LIBPA-S-OK _LP12-status
    _LP12-seq @ _LP12-pack-file? 0= _LP12-assert
    _LP12-seq-b @ _LP12-pack-file? _LP12-assert
    10 1 2 _LP12-versions?
    _LP12-full
    9 2 _LP12-cur-b _LP12-edit LIBPA-S-NO-SPACE _LP12-status
    BEGIN
        9 2 _LP12-cur-b _LP12-edit DUP LIBPA-S-NO-SPACE =
        _LP12-rounds @ 16 < AND
    WHILE
        DROP
        _LP12-source _LP12-adapter _LP12-work LIBPA-SPACE-RECLAIM
            LIBPA-S-OK _LP12-status _LP12-freed +!
        1 _LP12-rounds +!
    REPEAT
    LIBPA-S-OK _LP12-status
    ." LIBRARY PACK L12 ROUNDS " _LP12-rounds @ . _LP12-freed @ . CR
    _LP12-seq-b @ _LP12-pack-file? 0= _LP12-assert
    _LP12-freed @ 0> _LP12-assert
    _LP12-work _LIBPIX.SPARE-PACK @ 0= _LP12-assert
    _LP12-work _LIBPIX.YOUNGEST-PACK @ 0= _LP12-assert
    _LP12-work _LIBPIX.DRAIN-PACK @ 0= _LP12-assert
    8 9 2 _LP12-version?
    9 10 2 _LP12-version?
    1 2 _LP12-kept LIBPA-S-NOT-FOUND _LP12-status
    _LP12-adapter _LP12-work LIBPA-OBJECTS-LEFTOVERS LIBPA-S-OK _LP12-status
        0= _LP12-assert
    _LP12-cold-open LIBPA-S-OK _LP12-status
    _LP12-end ;

\ ---------------------------------------------------------------------
\ The weighted count and the volume's size
\ ---------------------------------------------------------------------
\ A 2 MiB volume with 512 inodes: texts from 4,096 bytes get files of
\ their own and packs are cut at 32,768 bytes.  4,957-byte texts weigh
\ 5,025 bytes, so seven waiting texts start a run.

4957 CONSTANT _LP12-LONG-U

: _LP12-RUN-POLICY  ( -- )
    _LP12-begin
    512 _LP12-blocks ! 512 _LP12-files !
    0 0 _LP12-LONG-U _LP12-setup
    _LP12-objects OBJS-LOOSE-MIN@ 4096 = _LP12-assert
    _LP12-objects OBJS-PACK-SIZE@ 32768 = _LP12-assert
    1 _LP12-cur-a _LP12-create LIBPA-S-OK _LP12-status
    7 1 1 _LP12-cur-a _LP12-edits
    _LP12-work LIBPA-LOOSE-AGED@ 6 _LP12-LONG-U OBJS-RECORD-BYTES * =
        _LP12-assert
    _LP12-work LIBPA-PACK-DUE? 0= _LP12-assert
    _LP12-adapter _LP12-work LIBPA-PACK-STEP LIBPA-S-NOT-FOUND _LP12-status
    7 1 _LP12-cur-a _LP12-edit LIBPA-S-OK _LP12-status
    _LP12-work LIBPA-PACK-DUE? _LP12-assert
    _LP12-pack-run LIBPA-S-OK _LP12-status
    _LP12-work _LIBPIX.PK-SEQ @ _LP12-pack-row
    _LIBPAK-LENGTH _LP12-pack-field 32768 <= _LP12-assert
    9 1 1 _LP12-versions?
    _LP12-work LIBPA-PACK-DUE? 0= _LP12-assert
    \ A volume with less than a pack's size free starts no run.
    15 8 1 _LP12-cur-a _LP12-edits
    _LP12-work LIBPA-PACK-DUE? _LP12-assert
    _LP12-used @ _LP12-BLOCK / 4 + _LP12-blocks !
    _LP12-adapter _LP12-work LIBPA-PACK-STEP LIBPA-S-NOT-FOUND _LP12-status
    _LP12-work _LIBPIX.PK-STATE @ 0= _LP12-assert
    512 _LP12-blocks !
    _LP12-pack-run LIBPA-S-OK _LP12-status
    16 1 1 _LP12-versions?
    _LP12-cold-open LIBPA-S-OK _LP12-status
    \ A volume four times the size cuts packs four times as large; one
    \ whose names hold fewer than 64 bytes, as MP64FS's do, gives no text
    \ a file of its own, so no run ever starts there.
    2048 _LP12-blocks ! 2048 _LP12-files !
    _LP12-vfs @ _LP12-statfs OBJS-VOLUME-POLICY PERSIST-S-OK _LP12-status
    131072 = _LP12-assert 4096 = _LP12-assert
    23 _LP12-namemax !
    _LP12-vfs @ _LP12-statfs OBJS-VOLUME-POLICY PERSIST-S-OK _LP12-status
    131072 = _LP12-assert -1 = _LP12-assert
    _LP12-end ;
