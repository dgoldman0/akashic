\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Upkeep contracts for the Library service.  Each content replace leaves
\ the document's record dead in the segment; once the dead bytes reach the
\ live ones, LIBRARY-SERVICE-MAINTAIN compacts in steps, one call a step,
\ and the segment keeps no dead bytes.  While no compaction is due it
\ merges the search index's waiting runs, a step a call, and keeps the
\ logical generation a client holds, so the client's next replace is not
\ refused for upkeep it did not ask for.  The repository and service
\ fixtures are the service contracts'.

PROVIDED akashic-library-upkeep-l12-contracts

VARIABLE _LU12-steps
VARIABLE _LU12-tail
VARIABLE _LU12-generation

: _LU12-index  ( -- index-work ) _LR12-work-a LIBRARY-REPOSITORY-INDEX-WORK@ ;

: _LU12-due?  ( -- flag )
    _LR12-repository-a _LR12-work-a LIBRARY-REPOSITORY-COMPACTION-DUE? ;

: _LU12-tail@  ( -- bytes )
    _LR12-repository-a LIBRARY-REPOSITORY-STORE@ PSTORE-CURRENT-ROOT@
    PROOTV.SEGMENT-TAIL @ ;

\ Replace the managed document's text with "upkeep N".
: _LU12-replace  ( n -- )
    _LS12-content-bytes 64 0 FILL
    S" upkeep 0" _LS12-content-bytes SWAP MOVE
    48 + _LS12-content-bytes 7 + C!
    _LS12-result-entry
    _LS12-content-bytes 8
    _LS12-work LIBRARY-SERVICE-NEXT-MUTATION@
    _LS12-replace-next _LS12-replace-content-value
        LIBRARY-SERVICE-PREPARE-CONTENT-NEXT
        LIBRARY-SERVICE-S-OK _LS12-status
    _LS12-replace-request LIBRARY-DOCUMENT-REPLACE-REQUEST-INIT
    _LS12-replace-next _LS12-replace-request LSDRR.NEXT !
    _LS12-replace-content-value _LS12-replace-request LSDRR.CONTENT !
    _LS12-work LIBRARY-SERVICE-LOGICAL-GENERATION@
        _LS12-replace-request LSDRR.EXPECTED-LOGICAL !
    _LS12-result-entry LIBE.DOMAIN-REVISION @
        _LS12-replace-request LSDRR.EXPECTED-DOMAIN !
    _LS12-replace-result _LS12-replace-request LSDRR.RESULT !
    _LS12-replace-request _LS12-service _LS12-work
        LIBRARY-SERVICE-REPLACE-CONTENT
        LIBRARY-SERVICE-S-OK _LS12-status
    _LS12-replace-result _LS12-result-entry LIB-ENTRY-SIZE MOVE ;

: _LU12-RUN  ( -- )
    0 _LS12-fails ! 0 _LS12-checks ! 0 _LR12-fails ! 0 _LR12-checks !
    DEPTH _LS12-depth ! DEPTH _LR12-depth !
    _LR12-runtime-init
    _LR12-repository-a-init
    _LS12-repository-ready
    _LS12-service-init
    _LS12-managed-create
    \ One document and its record: no compaction is due, and upkeep starts
    \ none.
    _LU12-index LIBPA-SEGMENT-DEAD@ 0= _LS12-assert
    _LU12-due? 0= _LS12-assert
    _LS12-service _LS12-work LIBRARY-SERVICE-MAINTAIN
        LIBRARY-SERVICE-S-OK _LS12-status
    _LS12-work LIBRARY-SERVICE-COMPACTION-STATE@
        PCOMPACT-STATE-BUILDING <> _LS12-assert
    \ Each replace leaves the record it replaced dead.
    1 _LU12-replace
    _LU12-index LIBPA-SEGMENT-DEAD@ 0> _LS12-assert
    2 _LU12-replace
    3 _LU12-replace
    _LU12-due? _LS12-assert
    _LU12-tail@ _LU12-tail !
    \ Upkeep compacts in steps until the compaction is cleaned up.
    0 _LU12-steps !
    BEGIN
        _LS12-service _LS12-work LIBRARY-SERVICE-MAINTAIN
            LIBRARY-SERVICE-S-OK _LS12-status
        1 _LU12-steps +!
        _LS12-work LIBRARY-SERVICE-COMPACTION-STATE@
            PCOMPACT-STATE-CLEANED =
        _LU12-steps @ 200 > OR
    UNTIL
    ." LIBRARY UPKEEP L12 STEPS " _LU12-steps @ . _LU12-tail @ . _LU12-tail@ . CR
    _LS12-work LIBRARY-SERVICE-COMPACTION-STATE@
        PCOMPACT-STATE-CLEANED = _LS12-assert
    _LU12-index LIBPA-SEGMENT-DEAD@ 0= _LS12-assert
    _LU12-tail@ _LU12-tail @ < _LS12-assert
    _LU12-due? 0= _LS12-assert
    \ With no compaction due, upkeep merges the waiting runs until none is
    \ left, and the logical generation stays where it was.
    _LR12-work-a LIBRARY-REPOSITORY-SEARCH-PENDING@ 0> _LS12-assert
    _LS12-work LIBRARY-SERVICE-LOGICAL-GENERATION@ _LU12-generation !
    0 _LU12-steps !
    BEGIN
        _LR12-work-a LIBRARY-REPOSITORY-SEARCH-PENDING@ 0>
        _LU12-steps @ 20 < AND
    WHILE
        _LS12-service _LS12-work LIBRARY-SERVICE-MAINTAIN
            LIBRARY-SERVICE-S-OK _LS12-status
        1 _LU12-steps +!
    REPEAT
    _LR12-work-a LIBRARY-REPOSITORY-SEARCH-PENDING@ 0= _LS12-assert
    _LS12-work LIBRARY-SERVICE-LOGICAL-GENERATION@
        _LU12-generation @ = _LS12-assert
    _LS12-work LIBRARY-SERVICE-COMPACTION-STATE@
        PCOMPACT-STATE-BUILDING <> _LS12-assert
    \ The document reads back after the compaction.
    _LS12-work LIBRARY-SERVICE-LOGICAL-GENERATION@ 0> _LS12-assert
    4 _LU12-replace
    _LS12-stack
    _LR12-finish
    _LR12-fails @ IF 1 _LS12-fails +! THEN
    _LS12-fails @ IF
        ." LIBRARY UPKEEP L12 FAIL " _LS12-fails @ . ." /" _LS12-checks @ . CR
    ELSE
        ." LIBRARY UPKEEP L12 PASS " _LS12-checks @ . CR
    THEN ;

\ ---------------------------------------------------------------------
\ Text files in inspection and raw export
\ ---------------------------------------------------------------------
\ The inspection counts the text files the published root names and seals
\ a digest over their names and lengths; raw export frames each after the
\ role files.  Read back, the frames give the sealed digest, ascending
\ names, and each file's bytes as the volume holds them.  A temporary file
\ the sweep would remove counts as a leftover.

LIBRARY-REPOSITORY-INSPECTION-SIZE XBUF _LU12-inspection
LIBRARY-REPOSITORY-INSPECTION-SIZE XBUF _LU12-inspection-b
CREATE _LU12-path 256 ALLOT
CREATE _LU12-previous 80 ALLOT
VARIABLE _LU12-path-u
VARIABLE _LU12-previous-u
VARIABLE _LU12-raw-a
VARIABLE _LU12-file-a
VARIABLE _LU12-at
VARIABLE _LU12-cell
VARIABLE _LU12-name-a
VARIABLE _LU12-name-u
VARIABLE _LU12-length
VARIABLE _LU12-frames
VARIABLE _LU12-sum
VARIABLE _LU12-ok
VARIABLE _LU12-fd
VARIABLE _LU12-written

: _LU12-repo  ( -- repository work ) _LR12-repository-a _LR12-work-a ;

: _LU12-inspect  ( inspection -- )
    >R R@ _LU12-repo LIBRARY-REPOSITORY-INSPECT
        LIBRARY-REPOSITORY-S-OK _LS12-status
    R> LIBRARY-REPOSITORY-INSPECTION-SEALED? _LS12-assert ;

\ The bytes of the role files, where the frames begin.
: _LU12-roles-u  ( inspection -- u )
    0 LIBRARY-REPOSITORY-EVIDENCE-COUNT 0 DO
        I 2 PICK LRI.OBJECT LRIO.BYTES @ +
    LOOP NIP ;

\ The cell at the read offset, moved out byte by byte.
: _LU12-cell@  ( -- n )
    _LU12-raw-a @ _LU12-at @ + _LU12-cell 8 MOVE
    8 _LU12-at +! _LU12-cell @ ;

: _LU12-same?  ( a b u -- flag )
    BEGIN DUP 0> WHILE
        2 PICK C@ 2 PICK C@ <> IF DROP 2DROP 0 EXIT THEN
        ROT 1+ ROT 1+ ROT 1-
    REPEAT
    DROP 2DROP -1 ;

\ Whether name A U sorts after the previous one.
: _LU12-after?  ( a u -- flag )
    _LU12-previous-u @ 0= IF 2DROP -1 EXIT THEN
    _LU12-previous _LU12-previous-u @ COMPARE 0> ;

\ FOLDER-SLOT's path, a separator and name A U.
: _LU12-path!  ( a u slot -- )
    _LR12-repository-a _LIBREPO-PATH$
    DUP _LU12-path-u ! _LU12-path SWAP MOVE
    [CHAR] / _LU12-path _LU12-path-u @ + C! 1 _LU12-path-u +!
    DUP >R _LU12-path _LU12-path-u @ + SWAP MOVE R> _LU12-path-u +! ;

\ Whether the volume's file at the path holds U bytes equal to A's.
: _LU12-file-same?  ( a u -- flag )
    _LU12-path _LU12-path-u @ VFS-FF-READ _LR12-vfs @ VFS-OPEN?
    IF DROP 2DROP 0 EXIT THEN _LU12-fd !
    _LU12-fd @ VFS-SIZE OVER <> IF
        _LU12-fd @ VFS-CLOSE? DROP 2DROP 0 EXIT
    THEN
    DUP 1 MAX ALLOCATE IF DROP _LU12-fd @ VFS-CLOSE? DROP 2DROP 0 EXIT THEN
    _LU12-file-a !
    _LU12-file-a @ OVER _LU12-fd @ VFS-READ-EXACT 0=
    _LU12-fd @ VFS-CLOSE? 0= AND IF
        _LU12-file-a @ SWAP _LU12-same?
    ELSE
        2DROP 0
    THEN
    _LU12-file-a @ FREE ;

\ Read the frames back: their count, bytes and digest match the inspection,
\ their names ascend, and each holds its file's bytes.
: _LU12-frames?  ( inspection -- flag )
    -1 _LU12-ok !
    DUP _LU12-roles-u _LU12-at !
    0 _LU12-frames ! 0 _LU12-sum ! 0 _LU12-previous-u !
    SHA3-256-BEGIN
    BEGIN _LU12-at @ OVER LRI.RAW-REQUIRED @ < WHILE
        _LU12-cell@ _LU12-name-u ! _LU12-cell 8 SHA3-256-ADD
        _LU12-raw-a @ _LU12-at @ + _LU12-name-a !
        _LU12-name-a @ _LU12-name-u @ SHA3-256-ADD
        _LU12-name-u @ _LU12-at +!
        _LU12-cell@ _LU12-length ! _LU12-cell 8 SHA3-256-ADD
        _LU12-name-a @ _LU12-name-u @ _LU12-after? 0= IF 0 _LU12-ok ! THEN
        _LU12-name-a @ _LU12-previous _LU12-name-u @ 80 MIN MOVE
        _LU12-name-u @ _LU12-previous-u !
        _LU12-name-a @ _LU12-name-u @
        _LU12-name-u @ OBJS-LOOSE-NAME-U = IF
            _LIBREPO-P-OBJECTS
        ELSE
            _LIBREPO-P-PACKS
        THEN
        _LU12-path!
        _LU12-raw-a @ _LU12-at @ + _LU12-length @ _LU12-file-same?
            0= IF 0 _LU12-ok ! THEN
        _LU12-length @ _LU12-at +!
        _LU12-length @ _LU12-sum +!
        1 _LU12-frames +!
    REPEAT
    DUP LRI.TEXT-DIGEST SHA3-256-END-COMPARE 0= IF 0 _LU12-ok ! THEN
    _LU12-at @ OVER LRI.RAW-REQUIRED @ <> IF 0 _LU12-ok ! THEN
    _LU12-frames @ OVER LRI.TEXT-COUNT @ <> IF 0 _LU12-ok ! THEN
    _LU12-sum @ SWAP LRI.TEXT-BYTES @ <> IF 0 _LU12-ok ! THEN
    _LU12-ok @ ;

\ Raw export into a buffer of the size the inspection gives.
: _LU12-export  ( inspection -- )
    >R
    R@ LRI.RAW-REQUIRED @ 0> _LS12-assert
    R@ LRI.RAW-REQUIRED @ ALLOCATE 0= _LS12-assert _LU12-raw-a !
    _LU12-raw-a @ R@ LRI.RAW-REQUIRED @ R@ _LU12-repo
        LIBRARY-REPOSITORY-RAW-EXPORT
    SWAP _LU12-written ! LIBRARY-REPOSITORY-S-OK _LS12-status
    _LU12-written @ R> LRI.RAW-REQUIRED @ = _LS12-assert ;

: _LU12-leftover-path  ( -- a u )
    S" tmp-00000000000000ff" _LIBREPO-P-OBJECTS _LU12-path!
    _LU12-path _LU12-path-u @ ;

: _LU12-RUN-TEXTS  ( -- )
    0 _LS12-fails ! 0 _LS12-checks ! 0 _LR12-fails ! 0 _LR12-checks !
    DEPTH _LS12-depth ! DEPTH _LR12-depth !
    _LR12-runtime-init
    _LR12-repository-a-init
    _LS12-repository-ready
    _LS12-service-init
    _LS12-managed-create
    1 _LU12-replace
    \ Both revisions' texts are files of their own on a volume without a
    \ policy, and nothing is left over.
    _LU12-inspection _LU12-inspect
    _LU12-inspection LRI.TEXT-COUNT @ 2 = _LS12-assert
    _LU12-inspection LRI.LEFTOVERS @ 0= _LS12-assert
    _LU12-inspection LRI.TEXT-BYTES @ 0> _LS12-assert
    _LU12-inspection LRI.TEXT-RAW @
        _LU12-inspection LRI.TEXT-BYTES @
        _LU12-inspection LRI.TEXT-COUNT @ OBJS-LOOSE-NAME-U 16 + * + =
        _LS12-assert
    _LU12-inspection _LU12-export
    _LU12-inspection _LU12-frames? _LS12-assert
    _LU12-raw-a @ FREE
    ." LIBRARY TEXTS L12 FILES " _LU12-inspection LRI.TEXT-COUNT @ .
        _LU12-inspection LRI.TEXT-BYTES @ .
        _LU12-inspection LRI.RAW-REQUIRED @ . CR
    \ A temporary file counts as a leftover and changes the seal; removed,
    \ the inspection seals as before.
    _LU12-leftover-path _LR12-vfs @ VFS-CREATE 0<> _LS12-assert
    _LU12-inspection-b _LU12-inspect
    _LU12-inspection-b LRI.LEFTOVERS @ 1 = _LS12-assert
    _LU12-inspection-b LRI.TEXT-COUNT @ 2 = _LS12-assert
    _LU12-inspection LRI.SEAL _LU12-inspection-b LRI.SEAL
        SHA3-256-COMPARE 0= _LS12-assert
    _LU12-leftover-path _LR12-vfs @ VFS-RM 0= _LS12-assert
    _LU12-inspection-b _LU12-inspect
    _LU12-inspection-b LRI.LEFTOVERS @ 0= _LS12-assert
    _LU12-inspection LRI.SEAL _LU12-inspection-b LRI.SEAL
        SHA3-256-COMPARE _LS12-assert
    _LS12-stack
    _LR12-finish
    _LR12-fails @ IF 1 _LS12-fails +! THEN
    _LS12-fails @ IF
        ." LIBRARY TEXTS L12 FAIL " _LS12-fails @ . ." /" _LS12-checks @ . CR
    ELSE
        ." LIBRARY TEXTS L12 PASS " _LS12-checks @ . CR
    THEN ;
