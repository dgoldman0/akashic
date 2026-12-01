\ Contracts for the object store: texts in files of their own and in
\ packs on a RAM volume, faults and listings there, and the policy,
\ folders and whole pack claims on the MP64FS boot volume.

PROVIDED akashic-persistence-object-store-contracts

VARIABLE _POBJ-fails
VARIABLE _POBJ-checks
VARIABLE _POBJ-depth
VARIABLE _POBJ-arena
VARIABLE _POBJ-vfs
VARIABLE _POBJ-ior
VARIABLE _POBJ-sink-bytes
VARIABLE _POBJ-sink-errors
VARIABLE _POBJ-sink-calls
VARIABLE _POBJ-source-fail
VARIABLE _POBJ-fault-point
VARIABLE _POBJ-mp-arena
VARIABLE _POBJ-mp-vfs
VARIABLE _POBJ-loose-min
VARIABLE _POBJ-pack-size
VARIABLE _POBJ-path-u
VARIABLE _POBJ-byte
VARIABLE _POBJ-fd
VARIABLE _POBJ-n
VARIABLE _POBJ-kinds

80000 CONSTANT _POBJ-LONG-U
50    CONSTANT _POBJ-SHORT-U

_POBJ-LONG-U XBUF _POBJ-long
256 XBUF _POBJ-short-a
256 XBUF _POBJ-short-b
OBJS-SIZE XBUF _POBJ-store
OBJS-SIZE XBUF _POBJ-scratch-store
OBJS-SIZE XBUF _POBJ-mp-store
OBJS-WORK-SIZE XBUF _POBJ-work
OBJS-WORK-SIZE XBUF _POBJ-work-2
OBJS-LOC-SIZE XBUF _POBJ-loc-long
OBJS-LOC-SIZE XBUF _POBJ-loc-a
OBJS-LOC-SIZE XBUF _POBJ-loc-b
OBJS-LOC-SIZE XBUF _POBJ-loc-copy
OBJS-LOC-SIZE XBUF _POBJ-loc-tmp
OBJS-LOC-SIZE XBUF _POBJ-loc-big
32 XBUF _POBJ-digest-long
32 XBUF _POBJ-digest-a
32 XBUF _POBJ-digest-b
32 XBUF _POBJ-digest-other
32 XBUF _POBJ-digest-read
OBJS-ENTRY-SIZE 8 * XBUF _POBJ-entries
VFS-STATFS-SIZE XBUF _POBJ-statfs
256 XBUF _POBJ-path
/BLOCK-DEVICE XBUF _POBJ-bd
/VOLUME XBUF _POBJ-volume

: _POBJ-assert  ( flag -- )
    1 _POBJ-checks +!
    0= IF
        1 _POBJ-fails +!
        ." PERSISTENCE OBJECTS ASSERT " _POBJ-checks @ . CR
    THEN ;

: _POBJ-stack  ( -- )
    DEPTH DUP _POBJ-depth @ <> IF
        ." PERSISTENCE OBJECTS STACK " _POBJ-depth @ . ." -> " DUP . CR .S CR
    THEN
    _POBJ-depth @ = _POBJ-assert ;

: _POBJ-status  ( actual expected -- )
    2DUP <> IF
        ." PERSISTENCE OBJECTS STATUS actual/expected " 2DUP SWAP . . CR
    THEN
    = _POBJ-assert ;

: _POBJ-bytes=  ( a b u -- flag )
    0 ?DO
        OVER I + C@ OVER I + C@ <> IF 2DROP 0 UNLOOP EXIT THEN
    LOOP
    2DROP -1 ;

\ A source over memory: CONTEXT is the text's first byte.  The text's
\ chunk numbered _POBJ-source-fail, counting from one, fails.
: _POBJ-source  ( logical destination-a exact-u context -- actual-u status )
    _POBJ-source-fail @ IF
        3 PICK OBJS-CHUNK-SIZE / 1+ _POBJ-source-fail @ = IF
            2DROP 2DROP 0 PERSIST-S-FAULT EXIT
        THEN
    THEN
    >R ROT R> + ROT ROT
    DUP >R MOVE R> PERSIST-S-OK ;

\ A sink that checks each delivered byte against the text at CONTEXT.
: _POBJ-sink  ( logical payload-a payload-u context -- status )
    1 _POBJ-sink-calls +!
    OVER _POBJ-sink-bytes +!
    3 PICK +
    SWAP _POBJ-bytes= 0= IF 1 _POBJ-sink-errors +! THEN
    DROP PERSIST-S-OK ;

: _POBJ-sink-reset  ( -- )
    0 _POBJ-sink-calls ! 0 _POBJ-sink-bytes ! 0 _POBJ-sink-errors ! ;

: _POBJ-fault  ( point ordinal context -- status )
    2DROP _POBJ-fault-point @ = IF PERSIST-S-FAULT ELSE PERSIST-S-OK THEN ;

\ "/objs/objects/<hex>" or a folder and a name, in _POBJ-path.
: _POBJ-path!  ( a u -- )
    DUP _POBJ-path-u ! _POBJ-path SWAP MOVE ;

: _POBJ-path+  ( a u -- )
    _POBJ-path _POBJ-path-u @ + SWAP DUP _POBJ-path-u +! MOVE ;

: _POBJ-path$  ( -- a u ) _POBJ-path _POBJ-path-u @ ;

: _POBJ-loose-path  ( digest -- a u )
    S" /objs/objects/" _POBJ-path!
    _POBJ-path _POBJ-path-u @ + SHA3-256->HEX _POBJ-path-u +!
    _POBJ-path$ ;

: _POBJ-present?  ( a u -- flag ) _POBJ-vfs @ VFS-RESOLVE? NIP 0= ;

\ Invert the byte at OFFSET of the file at A U.
: _POBJ-flip  ( a u offset -- )
    >R
    VFS-FF-READ VFS-FF-WRITE OR _POBJ-vfs @ VFS-OPEN?
    0= _POBJ-assert _POBJ-fd !
    0 _POBJ-byte !
    _POBJ-byte 1 R@ _POBJ-fd @ VFA-READ-RANGE? 0= _POBJ-assert
    _POBJ-byte C@ INVERT 255 AND _POBJ-byte C!
    R> _POBJ-fd @ VFS-SEEK? 0= _POBJ-assert
    _POBJ-byte 1 _POBJ-fd @ VFS-WRITE-EXACT 0= _POBJ-assert
    _POBJ-fd @ VFS-CLOSE? 0= _POBJ-assert ;

: _POBJ-read-long  ( offset u -- status )
    >R >R
    _POBJ-loc-long _POBJ-digest-long _POBJ-LONG-U R> R>
    ['] _POBJ-sink _POBJ-long _POBJ-store _POBJ-work OBJS-READ-RANGE ;

: _POBJ-verify-long  ( -- status )
    _POBJ-loc-long _POBJ-digest-long _POBJ-LONG-U
    _POBJ-store _POBJ-work OBJS-VERIFY ;

: _POBJ-setup  ( -- )
    16777216 A-XMEM ARENA-NEW DUP 0= _POBJ-assert DROP _POBJ-arena !
    _POBJ-arena @ VFS-RAM-BINDING 0 VFS-NEW _POBJ-ior ! _POBJ-vfs !
    _POBJ-ior @ 0= _POBJ-assert
    S" objs" _POBJ-vfs @ VFS-MKDIR 0= _POBJ-assert
    _POBJ-LONG-U 0 DO I 7 * I 13 RSHIFT + 255 AND _POBJ-long I + C! LOOP
    _POBJ-SHORT-U 0 DO I 3 * 65 + 255 AND _POBJ-short-a I + C! LOOP
    _POBJ-SHORT-U 0 DO I 5 * 66 + 255 AND _POBJ-short-b I + C! LOOP
    _POBJ-long _POBJ-LONG-U _POBJ-digest-long SHA3-256-HASH
    _POBJ-short-a _POBJ-SHORT-U _POBJ-digest-a SHA3-256-HASH
    _POBJ-short-b _POBJ-SHORT-U _POBJ-digest-b SHA3-256-HASH
    _POBJ-short-a _POBJ-SHORT-U 1- _POBJ-digest-other SHA3-256-HASH
    _POBJ-work OBJS-WORK-INIT PERSIST-S-OK _POBJ-status
    _POBJ-work-2 OBJS-WORK-INIT PERSIST-S-OK _POBJ-status
    0 OBJS-WORK-INIT PERSIST-S-INVALID _POBJ-status
    _POBJ-stack ;

: _POBJ-init-contracts  ( -- )
    \ A volume without STATFS has no inode table: every text loose.
    _POBJ-vfs @ _POBJ-statfs OBJS-VOLUME-POLICY PERSIST-S-OK _POBJ-status
    0= _POBJ-assert 0= _POBJ-assert
    \ Folders are absolute without a trailing separator; a store that
    \ packs texts needs a pack size.
    S" objs/objects" S" /objs/packs" 100 4096 _POBJ-vfs @
        _POBJ-scratch-store OBJS-INIT PERSIST-S-INVALID _POBJ-status
    S" /objs/objects/" S" /objs/packs" 100 4096 _POBJ-vfs @
        _POBJ-scratch-store OBJS-INIT PERSIST-S-INVALID _POBJ-status
    S" /objs/objects" S" /objs/packs" -2 4096 _POBJ-vfs @
        _POBJ-scratch-store OBJS-INIT PERSIST-S-INVALID _POBJ-status
    S" /objs/objects" S" /objs/packs" 100 0 _POBJ-vfs @
        _POBJ-scratch-store OBJS-INIT PERSIST-S-INVALID _POBJ-status
    S" /objs/objects" S" /objs/packs" 0 0 _POBJ-vfs @
        _POBJ-scratch-store OBJS-INIT PERSIST-S-OK _POBJ-status
    _POBJ-scratch-store OBJS-PACKS-USED? 0= _POBJ-assert
    _POBJ-scratch-store OBJS-LOOSE-USED? _POBJ-assert
    \ The store the RAM contracts use: texts of 100 bytes and more loose.
    S" /objs/objects" S" /objs/packs" 100 4096 _POBJ-vfs @
        _POBJ-store OBJS-INIT PERSIST-S-OK _POBJ-status
    _POBJ-store OBJS-SPARSE? 0= _POBJ-assert
    _POBJ-store _POBJ-work OBJS-PREPARE PERSIST-S-OK _POBJ-status
    _POBJ-store _POBJ-work OBJS-PREPARE PERSIST-S-OK _POBJ-status
    S" /objs/objects" _POBJ-present? _POBJ-assert
    S" /objs/packs" _POBJ-present? _POBJ-assert
    _POBJ-LONG-U _POBJ-store OBJS-LOOSE? _POBJ-assert
    _POBJ-SHORT-U _POBJ-store OBJS-LOOSE? 0= _POBJ-assert
    _POBJ-LONG-U OBJS-RECORD-BYTES 64 80000 + 12 + = _POBJ-assert
    0 OBJS-RECORD-BYTES 64 = _POBJ-assert
    _POBJ-stack ;

: _POBJ-loose-contracts  ( -- )
    _POBJ-LONG-U _POBJ-digest-long ['] _POBJ-source _POBJ-long 1
        _POBJ-loc-long _POBJ-store _POBJ-work OBJS-PUT-LOOSE
        PERSIST-S-OK _POBJ-status
    _POBJ-loc-long OBJS-LOC.KIND @ OBJS-LOOSE = _POBJ-assert
    _POBJ-loc-long OBJS-LOC.BYTES @ _POBJ-LONG-U OBJS-RECORD-BYTES =
        _POBJ-assert
    _POBJ-loc-long OBJS-LOC-VALID? _POBJ-assert
    S" /objs/objects/tmp-0000000000000001" _POBJ-present? 0= _POBJ-assert
    _POBJ-digest-long _POBJ-loose-path _POBJ-present? _POBJ-assert
    \ The whole text, in three checked chunks.
    _POBJ-sink-reset
    0 _POBJ-LONG-U _POBJ-read-long PERSIST-S-OK _POBJ-status
    _POBJ-sink-calls @ 3 = _POBJ-assert
    _POBJ-sink-bytes @ _POBJ-LONG-U = _POBJ-assert
    _POBJ-sink-errors @ 0= _POBJ-assert
    \ A range across the first chunk boundary.
    _POBJ-sink-reset
    32000 2000 _POBJ-read-long PERSIST-S-OK _POBJ-status
    _POBJ-sink-calls @ 2 = _POBJ-assert
    _POBJ-sink-bytes @ 2000 = _POBJ-assert
    _POBJ-sink-errors @ 0= _POBJ-assert
    \ The last bytes, and an empty range.
    _POBJ-sink-reset
    _POBJ-LONG-U 10 - 10 _POBJ-read-long PERSIST-S-OK _POBJ-status
    _POBJ-sink-bytes @ 10 = _POBJ-assert _POBJ-sink-errors @ 0= _POBJ-assert
    _POBJ-sink-reset
    5 0 _POBJ-read-long PERSIST-S-OK _POBJ-status
    _POBJ-sink-calls @ 0= _POBJ-assert
    79000 2000 _POBJ-read-long PERSIST-S-INVALID _POBJ-status
    -1 10 _POBJ-read-long PERSIST-S-INVALID _POBJ-status
    _POBJ-verify-long PERSIST-S-OK _POBJ-status
    \ A length the record does not hold.
    _POBJ-loc-long _POBJ-digest-long _POBJ-LONG-U 1-
        _POBJ-store _POBJ-work OBJS-VERIFY PERSIST-S-CORRUPT _POBJ-status
    \ A digest the text does not have: refused, nothing left behind.
    _POBJ-LONG-U _POBJ-digest-other ['] _POBJ-source _POBJ-long 2
        _POBJ-loc-tmp _POBJ-store _POBJ-work OBJS-PUT-LOOSE
        PERSIST-S-INVALID _POBJ-status
    S" /objs/objects/tmp-0000000000000002" _POBJ-present? 0= _POBJ-assert
    _POBJ-digest-other _POBJ-loose-path _POBJ-present? 0= _POBJ-assert
    \ A source that fails at its second chunk: nothing left behind.
    2 _POBJ-source-fail !
    _POBJ-LONG-U _POBJ-digest-long ['] _POBJ-source _POBJ-long 3
        _POBJ-loc-tmp _POBJ-store _POBJ-work OBJS-PUT-LOOSE
        PERSIST-S-FAULT _POBJ-status
    0 _POBJ-source-fail !
    S" /objs/objects/tmp-0000000000000003" _POBJ-present? 0= _POBJ-assert
    \ Writing a text again replaces its file with the same bytes.
    _POBJ-LONG-U _POBJ-digest-long ['] _POBJ-source _POBJ-long 4
        _POBJ-loc-tmp _POBJ-store _POBJ-work OBJS-PUT-LOOSE
        PERSIST-S-OK _POBJ-status
    _POBJ-verify-long PERSIST-S-OK _POBJ-status
    _POBJ-stack ;

: _POBJ-read-short  ( loc digest text -- status )
    >R _POBJ-SHORT-U 0 _POBJ-SHORT-U ['] _POBJ-sink R>
    _POBJ-store _POBJ-work OBJS-READ-RANGE ;

: _POBJ-pack-contracts  ( -- )
    1 4096 _POBJ-store _POBJ-work OBJS-PACK-CREATE PERSIST-S-OK _POBJ-status
    1 _POBJ-store _POBJ-work OBJS-PACK-BYTES PERSIST-S-OK _POBJ-status
        4096 = _POBJ-assert
    _POBJ-SHORT-U _POBJ-digest-a ['] _POBJ-source _POBJ-short-a 1 0
        _POBJ-loc-a _POBJ-store _POBJ-work OBJS-PUT-PACKED
        PERSIST-S-OK _POBJ-status
    _POBJ-loc-a OBJS-LOC.KIND @ OBJS-PACKED = _POBJ-assert
    _POBJ-loc-a OBJS-LOC.SEQ @ 1 = _POBJ-assert
    _POBJ-loc-a OBJS-LOC.OFFSET @ 0= _POBJ-assert
    _POBJ-loc-a OBJS-LOC.BYTES @ 118 = _POBJ-assert
    _POBJ-SHORT-U _POBJ-digest-b ['] _POBJ-source _POBJ-short-b 1 118
        _POBJ-loc-b _POBJ-store _POBJ-work OBJS-PUT-PACKED
        PERSIST-S-OK _POBJ-status
    _POBJ-loc-b OBJS-LOC.OFFSET @ 118 = _POBJ-assert
    \ A pack's records read in order, each by its header alone.
    1 0 _POBJ-digest-read _POBJ-store _POBJ-work OBJS-PACK-RECORD@
        PERSIST-S-OK _POBJ-status
    118 = _POBJ-assert _POBJ-SHORT-U = _POBJ-assert
    _POBJ-digest-read 32 _POBJ-digest-a 32 COMPARE 0= _POBJ-assert
    1 118 _POBJ-digest-read _POBJ-store _POBJ-work OBJS-PACK-RECORD@
        PERSIST-S-OK _POBJ-status
    118 = _POBJ-assert _POBJ-SHORT-U = _POBJ-assert
    _POBJ-digest-read 32 _POBJ-digest-b 32 COMPARE 0= _POBJ-assert
    \ Past the last record lie zeros, which no header reads from.
    1 236 _POBJ-digest-read _POBJ-store _POBJ-work OBJS-PACK-RECORD@
        PERSIST-S-CORRUPT _POBJ-status 2DROP
    _POBJ-sink-reset
    _POBJ-loc-a _POBJ-digest-a _POBJ-short-a _POBJ-read-short
        PERSIST-S-OK _POBJ-status
    _POBJ-loc-b _POBJ-digest-b _POBJ-short-b _POBJ-read-short
        PERSIST-S-OK _POBJ-status
    _POBJ-sink-bytes @ 100 = _POBJ-assert _POBJ-sink-errors @ 0= _POBJ-assert
    \ A record names its digest: another one does not read.
    _POBJ-loc-a _POBJ-digest-b _POBJ-short-a _POBJ-read-short
        PERSIST-S-CORRUPT _POBJ-status
    \ Without sparse files a record must end inside its pack, and any
    \ record must start inside it.
    _POBJ-SHORT-U _POBJ-digest-a ['] _POBJ-source _POBJ-short-a 1 4000
        _POBJ-loc-tmp _POBJ-store _POBJ-work OBJS-PUT-PACKED
        PERSIST-S-CAPACITY _POBJ-status
    _POBJ-SHORT-U _POBJ-digest-a ['] _POBJ-source _POBJ-short-a 1 5000
        _POBJ-loc-tmp _POBJ-store _POBJ-work OBJS-PUT-PACKED
        PERSIST-S-INVALID _POBJ-status
    1 _POBJ-store _POBJ-work OBJS-PACK-BYTES PERSIST-S-OK _POBJ-status
        4096 = _POBJ-assert
    \ A missing pack.
    _POBJ-SHORT-U _POBJ-digest-a ['] _POBJ-source _POBJ-short-a 9 0
        _POBJ-loc-tmp _POBJ-store _POBJ-work OBJS-PUT-PACKED
        PERSIST-S-ABSENT _POBJ-status
    \ A copy into a second pack reads back and checks its digest.
    2 4096 _POBJ-store _POBJ-work OBJS-PACK-CREATE PERSIST-S-OK _POBJ-status
    _POBJ-loc-b _POBJ-digest-b _POBJ-SHORT-U 2 0 _POBJ-loc-copy
        _POBJ-store _POBJ-work _POBJ-work-2 OBJS-COPY
        PERSIST-S-OK _POBJ-status
    _POBJ-loc-copy OBJS-LOC.SEQ @ 2 = _POBJ-assert
    _POBJ-loc-copy OBJS-LOC.OFFSET @ 0= _POBJ-assert
    _POBJ-loc-copy OBJS-LOC.BYTES @ 118 = _POBJ-assert
    _POBJ-sink-reset
    _POBJ-loc-copy _POBJ-digest-b _POBJ-short-b _POBJ-read-short
        PERSIST-S-OK _POBJ-status
    _POBJ-sink-errors @ 0= _POBJ-assert
    \ A long text does not fit a small pack; a copy needs two works.
    _POBJ-loc-long _POBJ-digest-long _POBJ-LONG-U 2 118 _POBJ-loc-tmp
        _POBJ-store _POBJ-work _POBJ-work-2 OBJS-COPY
        PERSIST-S-CAPACITY _POBJ-status
    _POBJ-loc-b _POBJ-digest-b _POBJ-SHORT-U 2 118 _POBJ-loc-tmp
        _POBJ-store _POBJ-work _POBJ-work OBJS-COPY
        PERSIST-S-INVALID _POBJ-status
    \ A pack sized to a long text holds it.
    3 _POBJ-LONG-U OBJS-RECORD-BYTES _POBJ-store _POBJ-work OBJS-PACK-CREATE
        PERSIST-S-OK _POBJ-status
    _POBJ-loc-long _POBJ-digest-long _POBJ-LONG-U 3 0 _POBJ-loc-big
        _POBJ-store _POBJ-work _POBJ-work-2 OBJS-COPY
        PERSIST-S-OK _POBJ-status
    _POBJ-loc-big _POBJ-digest-long _POBJ-LONG-U _POBJ-store _POBJ-work
        OBJS-VERIFY PERSIST-S-OK _POBJ-status
    _POBJ-sink-reset
    _POBJ-loc-big _POBJ-digest-long _POBJ-LONG-U 40000 1000 ['] _POBJ-sink
        _POBJ-long _POBJ-store _POBJ-work OBJS-READ-RANGE
        PERSIST-S-OK _POBJ-status
    _POBJ-sink-bytes @ 1000 = _POBJ-assert _POBJ-sink-errors @ 0= _POBJ-assert
    _POBJ-stack ;

: _POBJ-corrupt-contracts  ( -- )
    \ One changed byte in the second chunk: that chunk fails, the first
    \ still reads, and the whole text fails its digest.
    _POBJ-digest-long _POBJ-loose-path 64 40000 + _POBJ-flip
    _POBJ-sink-reset
    0 100 _POBJ-read-long PERSIST-S-OK _POBJ-status
    40000 10 _POBJ-read-long PERSIST-S-CORRUPT _POBJ-status
    0 _POBJ-LONG-U _POBJ-read-long PERSIST-S-CORRUPT _POBJ-status
    _POBJ-verify-long PERSIST-S-CORRUPT _POBJ-status
    _POBJ-digest-long _POBJ-loose-path 64 40000 + _POBJ-flip
    _POBJ-verify-long PERSIST-S-OK _POBJ-status
    \ A changed chunk CRC.
    _POBJ-digest-long _POBJ-loose-path 64 _POBJ-LONG-U + 5 + _POBJ-flip
    40000 10 _POBJ-read-long PERSIST-S-CORRUPT _POBJ-status
    _POBJ-digest-long _POBJ-loose-path 64 _POBJ-LONG-U + 5 + _POBJ-flip
    \ A changed header.
    _POBJ-digest-long _POBJ-loose-path 20 _POBJ-flip
    0 10 _POBJ-read-long PERSIST-S-CORRUPT _POBJ-status
    _POBJ-digest-long _POBJ-loose-path 20 _POBJ-flip
    _POBJ-verify-long PERSIST-S-OK _POBJ-status
    _POBJ-stack ;

: _POBJ-kind-count  ( kind count -- n )
    0 _POBJ-n !
    0 ?DO
        DUP _POBJ-entries I OBJS-ENTRY-SIZE * + OBJS-ENTRY.KIND @ = IF
            1 _POBJ-n +!
        THEN
    LOOP
    DROP _POBJ-n @ ;

: _POBJ-entry-of  ( kind count -- entry|0 )
    0 ?DO
        DUP _POBJ-entries I OBJS-ENTRY-SIZE * + OBJS-ENTRY.KIND @ = IF
            DROP _POBJ-entries I OBJS-ENTRY-SIZE * + UNLOOP EXIT
        THEN
    LOOP
    DROP 0 ;

: _POBJ-list  ( folder position capacity -- count status )
    >R _POBJ-entries R> _POBJ-store _POBJ-work OBJS-LIST ;

: _POBJ-fault-contracts  ( -- )
    ['] _POBJ-fault 0 _POBJ-store OBJS-FAULT-HOOK! PERSIST-S-OK _POBJ-status
    \ A crash once the text is synced leaves its temporary file.
    OBJS-FAULT-TEXT-SYNCED _POBJ-fault-point !
    _POBJ-LONG-U _POBJ-digest-long ['] _POBJ-source _POBJ-long 7
        _POBJ-loc-tmp _POBJ-store _POBJ-work OBJS-PUT-LOOSE
        PERSIST-S-FAULT _POBJ-status
    S" /objs/objects/tmp-0000000000000007" _POBJ-present? _POBJ-assert
    \ A crash once it has its name leaves the named file.
    _POBJ-digest-long _POBJ-store _POBJ-work OBJS-UNLINK-LOOSE
        PERSIST-S-OK _POBJ-status
    OBJS-FAULT-RENAMED _POBJ-fault-point !
    _POBJ-LONG-U _POBJ-digest-long ['] _POBJ-source _POBJ-long 8
        _POBJ-loc-tmp _POBJ-store _POBJ-work OBJS-PUT-LOOSE
        PERSIST-S-FAULT _POBJ-status
    S" /objs/objects/tmp-0000000000000008" _POBJ-present? 0= _POBJ-assert
    _POBJ-digest-long _POBJ-loose-path _POBJ-present? _POBJ-assert
    _POBJ-verify-long PERSIST-S-OK _POBJ-status
    \ A crash once a new pack has its size leaves the pack.
    OBJS-FAULT-PACK-CREATED _POBJ-fault-point !
    4 4096 _POBJ-store _POBJ-work OBJS-PACK-CREATE PERSIST-S-FAULT _POBJ-status
    4 _POBJ-store _POBJ-work OBJS-PACK-BYTES PERSIST-S-OK _POBJ-status
        4096 = _POBJ-assert
    0 _POBJ-fault-point !
    \ A name the store did not make.
    S" /objs/objects/notes" _POBJ-vfs @ VFS-CREATE 0<> _POBJ-assert
    \ The objects folder: the text, the leftover and the foreign name.
    OBJS-FOLDER-OBJECTS 0 8 _POBJ-list PERSIST-S-OK _POBJ-status
    DUP 3 = _POBJ-assert
    OBJS-E-LOOSE OVER _POBJ-kind-count 1 = _POBJ-assert
    OBJS-E-TMP OVER _POBJ-kind-count 1 = _POBJ-assert
    OBJS-E-FOREIGN OVER _POBJ-kind-count 1 = _POBJ-assert
    OBJS-E-LOOSE OVER _POBJ-entry-of
        DUP OBJS-ENTRY.DIGEST _POBJ-digest-long 32 _POBJ-bytes= _POBJ-assert
        DROP
    OBJS-E-TMP SWAP _POBJ-entry-of OBJS-ENTRY.SEQ @ 7 = _POBJ-assert
    \ In batches of one.
    OBJS-FOLDER-OBJECTS 0 1 _POBJ-list PERSIST-S-OK _POBJ-status 1 = _POBJ-assert
    OBJS-FOLDER-OBJECTS 2 1 _POBJ-list PERSIST-S-OK _POBJ-status 1 = _POBJ-assert
    OBJS-FOLDER-OBJECTS 3 1 _POBJ-list PERSIST-S-OK _POBJ-status 0= _POBJ-assert
    \ The packs folder: packs 1 to 4.
    OBJS-FOLDER-PACKS 0 8 _POBJ-list PERSIST-S-OK _POBJ-status
    DUP 4 = _POBJ-assert
    OBJS-E-PACK SWAP _POBJ-kind-count 4 = _POBJ-assert
    \ Removing the leftovers; a removal of what is gone succeeds.
    7 OBJS-FOLDER-OBJECTS _POBJ-store _POBJ-work OBJS-UNLINK-TMP
        PERSIST-S-OK _POBJ-status
    7 OBJS-FOLDER-OBJECTS _POBJ-store _POBJ-work OBJS-UNLINK-TMP
        PERSIST-S-OK _POBJ-status
    4 _POBJ-store _POBJ-work OBJS-UNLINK-PACK PERSIST-S-OK _POBJ-status
    OBJS-FOLDER-OBJECTS 0 8 _POBJ-list PERSIST-S-OK _POBJ-status
        2 = _POBJ-assert
    OBJS-FOLDER-PACKS 0 8 _POBJ-list PERSIST-S-OK _POBJ-status
        3 = _POBJ-assert
    \ A crash right after an unlink: the file is gone.
    OBJS-FAULT-REMOVED _POBJ-fault-point !
    3 _POBJ-store _POBJ-work OBJS-UNLINK-PACK PERSIST-S-FAULT _POBJ-status
    0 _POBJ-fault-point !
    3 _POBJ-store _POBJ-work OBJS-PACK-BYTES PERSIST-S-ABSENT _POBJ-status
        DROP
    0 0 _POBJ-store OBJS-FAULT-HOOK! PERSIST-S-OK _POBJ-status
    \ A missing text reads as corrupt.
    _POBJ-digest-long _POBJ-store _POBJ-work OBJS-UNLINK-LOOSE
        PERSIST-S-OK _POBJ-status
    0 10 _POBJ-read-long PERSIST-S-CORRUPT _POBJ-status
    _POBJ-digest-long _POBJ-store _POBJ-work OBJS-UNLINK-LOOSE
        PERSIST-S-OK _POBJ-status
    _POBJ-stack ;

: _POBJ-device-ok?  ( ior -- flag )
    ?DUP IF ." PERSISTENCE OBJECTS DEVICE " . CR 0 _POBJ-assert 0 EXIT THEN
    -1 ;

\ The MP64FS boot volume: names under 64 bytes, so every text goes to a
\ pack, cut at the volume's bytes / 64 and claimed whole.
: _POBJ-mp64fs-contracts  ( -- )
    \ KDOS reads a descriptor's fields before it checks its magic, so the
    \ buffers start zeroed.
    _POBJ-bd /BLOCK-DEVICE 0 FILL
    _POBJ-volume /VOLUME 0 FILL
    _POBJ-bd BD-OPEN _POBJ-device-ok? 0= IF EXIT THEN
    _POBJ-bd _POBJ-volume VOL-RAW _POBJ-device-ok? 0= IF EXIT THEN
    2097152 A-XMEM ARENA-NEW DUP 0= _POBJ-assert DROP _POBJ-mp-arena !
    _POBJ-mp-arena @ _POBJ-volume VMP-NEW
    _POBJ-device-ok? 0= IF DROP EXIT THEN
    _POBJ-mp-vfs !
    _POBJ-mp-vfs @ _POBJ-statfs OBJS-VOLUME-POLICY PERSIST-S-OK _POBJ-status
    _POBJ-pack-size ! _POBJ-loose-min !
    _POBJ-loose-min @ -1 = _POBJ-assert
    _POBJ-statfs VFS-STATFS-SIZE _POBJ-mp-vfs @ VFS-STATFS 0= _POBJ-assert
    _POBJ-statfs VSF.BLOCKS @ _POBJ-statfs VSF.FRSIZE @ * 64 /
        _POBJ-pack-size @ = _POBJ-assert
    _POBJ-statfs VSF.NAMEMAX @ 64 < _POBJ-assert
    S" objt" _POBJ-mp-vfs @ VFS-MKDIR 0= _POBJ-assert
    S" /objt/objects" S" /objt/packs" _POBJ-mp-vfs @ _POBJ-mp-store
        OBJS-INIT-VOLUME PERSIST-S-OK _POBJ-status
    _POBJ-mp-store OBJS-LOOSE-MIN@ _POBJ-loose-min @ = _POBJ-assert
    _POBJ-mp-store OBJS-PACK-SIZE@ _POBJ-pack-size @ = _POBJ-assert
    _POBJ-mp-store OBJS-SPARSE? 0= _POBJ-assert
    _POBJ-mp-store _POBJ-work OBJS-PREPARE PERSIST-S-OK _POBJ-status
    S" /objt/objects" _POBJ-mp-vfs @ VFS-RESOLVE? NIP 0<> _POBJ-assert
    S" /objt/packs" _POBJ-mp-vfs @ VFS-RESOLVE? NIP 0= _POBJ-assert
    _POBJ-LONG-U _POBJ-mp-store OBJS-LOOSE? 0= _POBJ-assert
    _POBJ-SHORT-U _POBJ-mp-store OBJS-LOOSE? 0= _POBJ-assert
    \ A pack has its whole size from its creation.
    1 _POBJ-pack-size @ _POBJ-mp-store _POBJ-work OBJS-PACK-CREATE
        PERSIST-S-OK _POBJ-status
    1 _POBJ-mp-store _POBJ-work OBJS-PACK-BYTES PERSIST-S-OK _POBJ-status
        _POBJ-pack-size @ = _POBJ-assert
    _POBJ-SHORT-U _POBJ-digest-a ['] _POBJ-source _POBJ-short-a 1 0
        _POBJ-loc-a _POBJ-mp-store _POBJ-work OBJS-PUT-PACKED
        PERSIST-S-OK _POBJ-status
    _POBJ-sink-reset
    _POBJ-loc-a _POBJ-digest-a _POBJ-SHORT-U 0 _POBJ-SHORT-U ['] _POBJ-sink
        _POBJ-short-a _POBJ-mp-store _POBJ-work OBJS-READ-RANGE
        PERSIST-S-OK _POBJ-status
    _POBJ-sink-errors @ 0= _POBJ-assert
    \ A text longer than the cut size gets a pack sized to it.
    2 _POBJ-LONG-U OBJS-RECORD-BYTES _POBJ-mp-store _POBJ-work
        OBJS-PACK-CREATE PERSIST-S-OK _POBJ-status
    _POBJ-LONG-U _POBJ-digest-long ['] _POBJ-source _POBJ-long 2 0
        _POBJ-loc-big _POBJ-mp-store _POBJ-work OBJS-PUT-PACKED
        PERSIST-S-OK _POBJ-status
    _POBJ-loc-big _POBJ-digest-long _POBJ-LONG-U _POBJ-mp-store _POBJ-work
        OBJS-VERIFY PERSIST-S-OK _POBJ-status
    OBJS-FOLDER-PACKS 0 _POBJ-entries 8 _POBJ-mp-store _POBJ-work OBJS-LIST
        PERSIST-S-OK _POBJ-status 2 = _POBJ-assert
    1 _POBJ-mp-store _POBJ-work OBJS-UNLINK-PACK PERSIST-S-OK _POBJ-status
    2 _POBJ-mp-store _POBJ-work OBJS-UNLINK-PACK PERSIST-S-OK _POBJ-status
    _POBJ-mp-vfs @ VFS-SYNC 0= _POBJ-assert
    _POBJ-mp-vfs @ VFS-DESTROY
    _POBJ-volume VOL-CLOSE 0= _POBJ-assert
    _POBJ-bd BD-CLOSE 0= _POBJ-assert
    _POBJ-stack ;

: _POBJ-phase  ( n -- ) ." PERSISTENCE OBJECTS PHASE " . CR ;

: _POBJ-run  ( -- )
    0 _POBJ-fails ! 0 _POBJ-checks ! DEPTH _POBJ-depth !
    0 _POBJ-source-fail ! 0 _POBJ-fault-point !
    1 _POBJ-phase _POBJ-setup
    2 _POBJ-phase _POBJ-init-contracts
    3 _POBJ-phase _POBJ-loose-contracts
    4 _POBJ-phase _POBJ-pack-contracts
    5 _POBJ-phase _POBJ-corrupt-contracts
    6 _POBJ-phase _POBJ-fault-contracts
    7 _POBJ-phase _POBJ-mp64fs-contracts
    _POBJ-vfs @ VFS-DESTROY
    _POBJ-stack
    _POBJ-fails @ 0= IF
        ." PERSISTENCE OBJECTS PASS " _POBJ-checks @ . CR
    ELSE
        ." PERSISTENCE OBJECTS FAIL " _POBJ-fails @ . ." /" _POBJ-checks @ . CR
    THEN ;
