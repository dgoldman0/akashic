\ Upkeep contracts for the Library service.  Each content replace leaves
\ the document's record dead in the segment; once the dead bytes reach the
\ live ones, LIBRARY-SERVICE-MAINTAIN compacts in steps, one call a step,
\ and the segment keeps no dead bytes.  While no compaction is due it
\ merges the search index's waiting runs, a step a call.  The repository
\ and service fixtures are the service contracts'.

PROVIDED akashic-library-upkeep-l12-contracts

VARIABLE _LU12-steps
VARIABLE _LU12-tail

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
    \ left.
    _LR12-work-a LIBRARY-REPOSITORY-SEARCH-PENDING@ 0> _LS12-assert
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
