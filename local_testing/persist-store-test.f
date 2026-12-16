\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ RAM-VFS contracts for the neutral transactional persistence store.

PROVIDED akashic-persistence-store-contracts


VARIABLE _PSTC-fails
VARIABLE _PSTC-checks
VARIABLE _PSTC-depth
VARIABLE _PSTC-arena
VARIABLE _PSTC-vfs
VARIABLE _PSTC-ior
VARIABLE _PSTC-page-id
VARIABLE _PSTC-fault-at
VARIABLE _PSTC-old-generation
VARIABLE _PSTC-old-pages
VARIABLE _PSTC-seam-fault
VARIABLE _PSTC-old-release-xt
VARIABLE _PSTC-direct-generation
VARIABLE _PSTC-direct-slot

CREATE _PSTC-ops VFS-OPS-SIZE ALLOT
CREATE _PSTC-binding VFS-BINDING-DESC-SIZE ALLOT
CREATE _PSTC-stats-a PERSIST-STATS-SIZE ALLOT
CREATE _PSTC-stats-b PERSIST-STATS-SIZE ALLOT
CREATE _PSTC-cache-a PERSIST-PAGE-CACHE-SIZE ALLOT
CREATE _PSTC-cache-b PERSIST-PAGE-CACHE-SIZE ALLOT
CREATE _PSTC-cache-mem-a PERSIST-PAGE-CACHE-FRAME-SIZE 2 * ALLOT
CREATE _PSTC-cache-mem-b PERSIST-PAGE-CACHE-FRAME-SIZE 2 * ALLOT
CREATE _PSTC-store-a PSTORE-SIZE ALLOT
CREATE _PSTC-store-b PSTORE-SIZE ALLOT
CREATE _PSTC-work-a PSTORE-WORK-SIZE ALLOT
CREATE _PSTC-work-b PSTORE-WORK-SIZE ALLOT
CREATE _PSTC-record-buffer-a 512 ALLOT
CREATE _PSTC-record-buffer-b 512 ALLOT
CREATE _PSTC-record 256 ALLOT
CREATE _PSTC-record-2 256 ALLOT
CREATE _PSTC-ref PERSIST-REF-SIZE ALLOT
CREATE _PSTC-ref-2 PERSIST-REF-SIZE ALLOT
CREATE _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE ALLOT
CREATE _PSTC-identity PERSIST-IDENTITY-SIZE ALLOT
CREATE _PSTC-direct-root PROOT-FILE-SIZE ALLOT
CREATE _PSTC-direct-work PROOT-WORK-SIZE ALLOT
CREATE _PSTC-direct-value PERSIST-ROOT-VALUE-SIZE ALLOT
CREATE _PSTC-direct-loaded PERSIST-ROOT-VALUE-SIZE ALLOT
CREATE _PSTC-bank1-page-file PERSIST-PAGE-FILE-SIZE ALLOT
CREATE _PSTC-bank1-segment-file PSEG-FILE-SIZE ALLOT
CREATE _PSTC-bank1-page-work PERSIST-PAGE-WORK-SIZE ALLOT
CREATE _PSTC-bank1-segment-work PSEG-WORK-SIZE ALLOT
CREATE _PSTC-bank1-segment-buffer 512 ALLOT
CREATE _PSTC-bank1-ref PERSIST-REF-SIZE ALLOT
CREATE _PSTC-geometry-store PSTORE-SIZE ALLOT
CREATE _PSTC-geometry-work PSTORE-WORK-SIZE ALLOT
CREATE _PSTC-geometry-buffer 128 ALLOT
GUARD _PSTC-geometry-guard
CREATE _PSTC-single-store PSTORE-SIZE ALLOT
CREATE _PSTC-single-work PSTORE-WORK-SIZE ALLOT
CREATE _PSTC-single-buffer 256 ALLOT
CREATE _PSTC-single-identity PERSIST-IDENTITY-SIZE ALLOT
GUARD _PSTC-single-guard
CREATE _PSTC-tail-region
    PSTORE-SIZE PERSIST-PAGE-CACHE-FRAME-SIZE 2 * + ALLOT
_PSTC-tail-region CONSTANT _PSTC-tail-store
_PSTC-tail-region _PST-BANK1-PAGE-FILE + CONSTANT _PSTC-tail-cache-memory
CREATE _PSTC-tail-cache PERSIST-PAGE-CACHE-SIZE ALLOT
CREATE _PSTC-tail-page PERSIST-PAGE-FILE-SIZE ALLOT
CREATE _PSTC-tail-segment PSEG-FILE-SIZE ALLOT
CREATE _PSTC-tail-identity PERSIST-IDENTITY-SIZE ALLOT
GUARD _PSTC-tail-guard

CREATE _PSTC-alias-cache0 PERSIST-PAGE-CACHE-SIZE ALLOT
CREATE _PSTC-alias-cache1 PERSIST-PAGE-CACHE-SIZE ALLOT
CREATE _PSTC-alias-cache-memory
    PERSIST-PAGE-CACHE-FRAME-SIZE 3 * ALLOT
CREATE _PSTC-alias-page0 PERSIST-PAGE-FILE-SIZE ALLOT
CREATE _PSTC-alias-page1 PERSIST-PAGE-FILE-SIZE ALLOT
CREATE _PSTC-alias-segment0 PSEG-FILE-SIZE ALLOT
CREATE _PSTC-alias-segment1 PSEG-FILE-SIZE ALLOT
CREATE _PSTC-alias-root PROOT-FILE-SIZE ALLOT

CREATE _PSTC-span-cache1 PERSIST-PAGE-CACHE-SIZE ALLOT
CREATE _PSTC-span-cache-memory
    PERSIST-PAGE-CACHE-FRAME-SIZE 2 * ALLOT
CREATE _PSTC-span-page0 PERSIST-PAGE-FILE-SIZE ALLOT
CREATE _PSTC-span-page1 PERSIST-PAGE-FILE-SIZE ALLOT
CREATE _PSTC-span-segment0 PSEG-FILE-SIZE ALLOT
CREATE _PSTC-span-segment1 PSEG-FILE-SIZE ALLOT
CREATE _PSTC-span-root PROOT-FILE-SIZE ALLOT
CREATE _PSTC-span-root-before PROOT-FILE-SIZE ALLOT
CREATE _PSTC-store-i0 PSTORE-SIZE ALLOT
CREATE _PSTC-store-i1 PSTORE-SIZE ALLOT
CREATE _PSTC-store-i2 PSTORE-SIZE ALLOT
CREATE _PSTC-store-i3 PSTORE-SIZE ALLOT
CREATE _PSTC-work-i0 PSTORE-WORK-SIZE ALLOT
CREATE _PSTC-work-i1 PSTORE-WORK-SIZE ALLOT
CREATE _PSTC-work-i2 PSTORE-WORK-SIZE ALLOT
CREATE _PSTC-work-i3 PSTORE-WORK-SIZE ALLOT
CREATE _PSTC-buffer-i0 512 ALLOT
CREATE _PSTC-buffer-i1 512 ALLOT
CREATE _PSTC-buffer-i2 512 ALLOT
CREATE _PSTC-buffer-i3 512 ALLOT
CREATE _PSTC-identity-i0 PERSIST-IDENTITY-SIZE ALLOT
CREATE _PSTC-identity-i1 PERSIST-IDENTITY-SIZE ALLOT
CREATE _PSTC-identity-i2 PERSIST-IDENTITY-SIZE ALLOT
CREATE _PSTC-identity-i3 PERSIST-IDENTITY-SIZE ALLOT
GUARD _PSTC-guard-a
GUARD _PSTC-guard-b
GUARD _PSTC-guard-i0
GUARD _PSTC-guard-i1
GUARD _PSTC-guard-i2
GUARD _PSTC-guard-i3
CREATE _PSTC-ro-store PSTORE-SIZE ALLOT
CREATE _PSTC-ro-work PSTORE-WORK-SIZE ALLOT
CREATE _PSTC-ro-buffer 512 ALLOT
CREATE _PSTC-ro-identity PERSIST-IDENTITY-SIZE ALLOT
GUARD _PSTC-ro-guard
VARIABLE _PSTC-ro-size
VARIABLE _PSTC-ro-fd
VARIABLE _PSTC-ro-scratch

: _PSTC-assert  ( flag -- )
    1 _PSTC-checks +!
    0= IF 1 _PSTC-fails +! ." PERSISTENCE STORE ASSERT " _PSTC-checks @ . CR THEN ;

: _PSTC-stack  ( -- )
    DEPTH DUP _PSTC-depth @ <> IF
        ." PERSISTENCE STORE STACK " _PSTC-depth @ . ." -> " DUP . CR .S CR
    THEN
    _PSTC-depth @ = _PSTC-assert ;

: _PSTC-status  ( actual expected -- )
    2DUP <> IF
        ." PERSISTENCE STORE STATUS actual/expected " 2DUP SWAP . . CR
    THEN
    = _PSTC-assert _PSTC-stack ;

: _PSTC-fault  ( point ordinal context -- status )
    2DROP _PSTC-fault-at @ = IF PERSIST-S-FAULT ELSE PERSIST-S-OK THEN ;

: _PSTC-store-a-init  ( -- status )
    S" /pstore-pages" S" /pstore-segment"
    S" /pstore-root-a" S" /pstore-root-b"
    _PSTC-identity 256 _PSTC-vfs @ _PSTC-stats-a _PSTC-cache-a _PSTC-guard-a
    ['] _PSTC-fault 0 _PSTC-store-a PSTORE-INIT ;

: _PSTC-store-b-init  ( -- status )
    S" /pstore-pages" S" /pstore-segment"
    S" /pstore-root-a" S" /pstore-root-b"
    _PSTC-identity 256 _PSTC-vfs @ _PSTC-stats-b _PSTC-cache-b _PSTC-guard-b
    ['] _PSTC-fault 0 _PSTC-store-b PSTORE-INIT ;

: _PSTC-direct-root-init  ( -- )
    S" /pstore-bank-root-a" S" /pstore-bank-root-b"
    _PSTC-store-a PSTORE-PAGE-FILE@
    _PSTC-store-a PSTORE-SEGMENT-FILE@
    _PSTC-stats-a ['] _PSTC-fault 0 _PSTC-direct-root PROOT-INIT
        PERSIST-S-OK _PSTC-status
    _PSTC-bank1-page-file _PSTC-bank1-segment-file _PSTC-direct-root
        PROOT-BANK1-CONFIGURE PERSIST-S-OK _PSTC-status
    _PSTC-direct-work PROOT-WORK-INIT PERSIST-S-OK _PSTC-status ;

: _PSTC-direct-root-load  ( expected-status -- )
    >R
    _PSTC-direct-root-init
    _PSTC-direct-loaded _PSTC-direct-root _PSTC-direct-work PROOT-LOAD
    SWAP _PSTC-direct-generation !
    R> _PSTC-status ;

: _PSTC-store-i0-init  ( -- status )
    S" /i0-pages" S" /i0-segment" S" /i0-root-a" S" /i0-root-b"
    _PSTC-identity-i0 256 _PSTC-vfs @ 0 0 _PSTC-guard-i0
    ['] _PSTC-fault 0 _PSTC-store-i0 PSTORE-INIT ;

: _PSTC-store-i1-init  ( -- status )
    S" /i1-pages" S" /i1-segment" S" /i1-root-a" S" /i1-root-b"
    _PSTC-identity-i1 256 _PSTC-vfs @ 0 0 _PSTC-guard-i1
    ['] _PSTC-fault 0 _PSTC-store-i1 PSTORE-INIT ;

: _PSTC-store-i2-init  ( -- status )
    S" /i2-pages" S" /i2-segment" S" /i2-root-a" S" /i2-root-b"
    _PSTC-identity-i2 256 _PSTC-vfs @ 0 0 _PSTC-guard-i2
    ['] _PSTC-fault 0 _PSTC-store-i2 PSTORE-INIT ;

: _PSTC-store-i3-init  ( -- status )
    S" /i3-pages" S" /i3-segment" S" /i3-root-a" S" /i3-root-b"
    _PSTC-identity-i3 256 _PSTC-vfs @ 0 0 _PSTC-guard-i3
    ['] _PSTC-fault 0 _PSTC-store-i3 PSTORE-INIT ;

: _PSTC-store-i1-as-i0-init  ( -- status )
    S" /i0-pages" S" /i0-segment" S" /i0-root-a" S" /i0-root-b"
    _PSTC-identity-i0 256 _PSTC-vfs @ 0 0 _PSTC-guard-i1
    ['] _PSTC-fault 0 _PSTC-store-i1 PSTORE-INIT ;

: _PSTC-release-uncertain  ( cookie inode vfs -- ior )
    _PSTC-old-release-xt @ EXECUTE
    DUP IF EXIT THEN
    DROP -912 ;

: _PSTC-setup  ( -- )
    VFS-RAM-OPS _PSTC-ops VFS-OPS-SIZE MOVE
    VFS-RAM-BINDING _PSTC-binding VFS-BINDING-DESC-SIZE MOVE
    _PSTC-ops _PSTC-binding VB.OPS !
    4194304 A-XMEM ARENA-NEW DUP 0= _PSTC-assert DROP _PSTC-arena !
    _PSTC-arena @ _PSTC-binding 0 VFS-NEW _PSTC-ior ! _PSTC-vfs !
    _PSTC-ior @ 0= _PSTC-assert
    _PSTC-vfs @ 0<> _PSTC-assert
    _PSTC-stats-a PERSIST-STATS-INIT
    _PSTC-stats-b PERSIST-STATS-INIT
    _PSTC-cache-mem-a PERSIST-PAGE-CACHE-FRAME-SIZE 2 * 2 _PSTC-cache-a
        PPAGE-CACHE-INIT PERSIST-S-OK _PSTC-status
    _PSTC-cache-mem-b PERSIST-PAGE-CACHE-FRAME-SIZE 2 * 2 _PSTC-cache-b
        PPAGE-CACHE-INIT PERSIST-S-OK _PSTC-status
    S" /pstore-bank1-pages" _PSTC-vfs @ _PSTC-stats-a 0
        _PSTC-bank1-page-file PPAGE-FILE-INIT PERSIST-S-OK _PSTC-status
    S" /pstore-bank1-segment" 256 _PSTC-vfs @ _PSTC-stats-a
        _PSTC-bank1-segment-file PSEG-FILE-INIT PERSIST-S-OK _PSTC-status
    _PSTC-bank1-page-work PPAGE-WORK-INIT PERSIST-S-OK _PSTC-status
    _PSTC-bank1-segment-buffer 512 _PSTC-bank1-segment-work
        PSEG-WORK-INIT PERSIST-S-OK _PSTC-status
    _PSTC-identity PERSIST-IDENTITY-SIZE 61 FILL
    _PSTC-record 256 0 FILL
    S" exact neutral record" _PSTC-record SWAP MOVE
    _PSTC-record-2 256 0 FILL
    S" failed suffix record" _PSTC-record-2 SWAP MOVE
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 0 FILL
    _PSTC-identity-i0 PERSIST-IDENTITY-SIZE 1 FILL
    _PSTC-identity-i1 PERSIST-IDENTITY-SIZE 2 FILL
    _PSTC-identity-i2 PERSIST-IDENTITY-SIZE 3 FILL
    _PSTC-identity-i3 PERSIST-IDENTITY-SIZE 4 FILL
    _PSTC-single-identity PERSIST-IDENTITY-SIZE 5 FILL
    _PSTC-tail-identity PERSIST-IDENTITY-SIZE 6 FILL
    _PSTC-ref PERSIST-REF-INIT
    _PSTC-ref-2 PERSIST-REF-INIT
    _PSTC-bank1-ref PERSIST-REF-INIT ;

: _PSTC-single-bank-staging-reset  ( -- )
    S" /single-pages" S" /single-segment"
    S" /single-root-a" S" /single-root-b"
    _PSTC-single-identity 128 _PSTC-vfs @ 0 0 _PSTC-single-guard
    ['] _PSTC-fault 0 _PSTC-single-store PSTORE-INIT
        PERSIST-S-OK _PSTC-status
    _PSTC-single-buffer 256 _PSTC-single-work PSTORE-WORK-INIT
        PERSIST-S-OK _PSTC-status
    _PSTC-single-store _PSTC-single-work PSTORE-PROVISION
        PERSIST-S-OK _PSTC-status
    _PSTC-single-store _PSTC-single-work PSTORE-OPEN
        PERSIST-S-ABSENT _PSTC-status
    _PSTC-single-store _PSTC-single-work PSTORE-BEGIN
        PERSIST-S-OK _PSTC-status
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE
        _PSTC-single-store _PSTC-single-work PSTORE-APPEND-PAGE
        SWAP 0= SWAP PERSIST-S-OK = AND _PSTC-assert _PSTC-stack
    0 _PSTC-single-store _PSTC-single-work PSTORE-APPLICATION-ROOT!
        PERSIST-S-OK _PSTC-status
    _PSTC-single-store _PSTC-single-work PSTORE-COMMIT
        PERSIST-S-OK _PSTC-status
    PERSIST-DATA-BANK-1 _PSTC-single-store _PST.ROOT-FILE
        PROOT-BANK-CONFIGURED? 0= _PSTC-assert

    \ A missing optional bank must not fail after private roots are removed.
    _PSTC-single-store _PSTC-single-work PSTORE-STAGING-RESET
        PERSIST-S-OK _PSTC-status
    _PSTC-single-store PSTORE-VALID? _PSTC-assert
    _PSTC-single-store PSTORE-GENERATION@ 0= _PSTC-assert
    _PSTC-single-store _PSTC-single-work PSTORE-OPEN
        PERSIST-S-ABSENT _PSTC-status
    _PSTC-stack ;

: _PSTC-enclosing-tail-alias  ( -- )
    \ This valid cache backing starts exactly after inline PROOT.  PROOT's
    \ half-open boundary cannot see the overlap with PSTORE's three tail cells.
    _PSTC-tail-cache-memory PERSIST-PAGE-CACHE-FRAME-SIZE 2 * 2
        _PSTC-tail-cache PPAGE-CACHE-INIT PERSIST-S-OK _PSTC-status
    S" /tail-bank1-pages" _PSTC-vfs @ 0 _PSTC-tail-cache
        _PSTC-tail-page PPAGE-FILE-INIT PERSIST-S-OK _PSTC-status
    S" /tail-bank1-segment" 128 _PSTC-vfs @ 0 _PSTC-tail-segment
        PSEG-FILE-INIT PERSIST-S-OK _PSTC-status
    S" /tail-pages" S" /tail-segment"
    S" /tail-root-a" S" /tail-root-b"
    _PSTC-tail-identity 128 _PSTC-vfs @ 0 0 _PSTC-tail-guard
    ['] _PSTC-fault 0 _PSTC-tail-store PSTORE-INIT
        PERSIST-S-OK _PSTC-status
    _PSTC-tail-page PPAGE-FILE-VALID? _PSTC-assert
    _PSTC-tail-store PSTORE-VALID? _PSTC-assert

    _PSTC-tail-page _PSTC-tail-segment _PSTC-tail-store
        PSTORE-BANK1-CONFIGURE PERSIST-S-INVALID _PSTC-status
    _PSTC-tail-store PSTORE-VALID? _PSTC-assert
    _PSTC-tail-store _PST.BANK1-PAGE @ 0= _PSTC-assert
    _PSTC-tail-store _PST.BANK1-SEGMENT @ 0= _PSTC-assert
    PERSIST-DATA-BANK-1 _PSTC-tail-store _PST.ROOT-FILE
        PROOT-BANK-CONFIGURED? 0= _PSTC-assert
    _PSTC-tail-page PPAGE-FILE-VALID? _PSTC-assert
    _PSTC-stack ;

: _PSTC-cache-alias-contracts  ( -- )
    \ Independently valid page caches may not share any backing frames across
    \ the two configured banks.
    _PSTC-alias-cache-memory PERSIST-PAGE-CACHE-FRAME-SIZE 2 * 2
        _PSTC-alias-cache0 PPAGE-CACHE-INIT
        PERSIST-S-OK _PSTC-status
    _PSTC-alias-cache-memory PERSIST-PAGE-CACHE-FRAME-SIZE +
        PERSIST-PAGE-CACHE-FRAME-SIZE 2 * 2
        _PSTC-alias-cache1 PPAGE-CACHE-INIT
        PERSIST-S-OK _PSTC-status
    S" /alias-b0-page" _PSTC-vfs @ 0 _PSTC-alias-cache0
        _PSTC-alias-page0 PPAGE-FILE-INIT PERSIST-S-OK _PSTC-status
    S" /alias-b1-page" _PSTC-vfs @ 0 _PSTC-alias-cache1
        _PSTC-alias-page1 PPAGE-FILE-INIT PERSIST-S-OK _PSTC-status
    S" /alias-b0-segment" 64 _PSTC-vfs @ 0 _PSTC-alias-segment0
        PSEG-FILE-INIT PERSIST-S-OK _PSTC-status
    S" /alias-b1-segment" 64 _PSTC-vfs @ 0 _PSTC-alias-segment1
        PSEG-FILE-INIT PERSIST-S-OK _PSTC-status
    S" /alias-root-a" S" /alias-root-b"
        _PSTC-alias-page0 _PSTC-alias-segment0
        0 0 0 _PSTC-alias-root PROOT-INIT
        PERSIST-S-OK _PSTC-status
    _PSTC-alias-page1 _PSTC-alias-segment1 _PSTC-alias-root
        PROOT-BANK1-CONFIGURE PERSIST-S-INVALID _PSTC-status
    _PSTC-alias-root PROOT-VALID? _PSTC-assert

    \ The check is symmetric: a bank-zero descriptor is also forbidden from
    \ living inside bank one's cache backing.
    _PSTC-span-cache-memory PERSIST-PAGE-CACHE-FRAME-SIZE 2 * 2
        _PSTC-span-cache1 PPAGE-CACHE-INIT
        PERSIST-S-OK _PSTC-status
    S" /span-b1-page" _PSTC-vfs @ 0 _PSTC-span-cache1
        _PSTC-span-page1 PPAGE-FILE-INIT PERSIST-S-OK _PSTC-status
    S" /span-b0-page" _PSTC-vfs @ 0 0
        _PSTC-span-page0 PPAGE-FILE-INIT PERSIST-S-OK _PSTC-status
    S" /span-segment0" 64 _PSTC-vfs @ 0 _PSTC-span-segment0
        PSEG-FILE-INIT PERSIST-S-OK _PSTC-status
    S" /span-b0-segment" 64 _PSTC-vfs @ 0
        _PSTC-span-cache-memory 64 + PSEG-FILE-INIT
        PERSIST-S-OK _PSTC-status
    S" /span-b1-segment" 64 _PSTC-vfs @ 0 _PSTC-span-segment1
        PSEG-FILE-INIT PERSIST-S-OK _PSTC-status

    \ Standalone PROOT initialization must reject a segment descriptor inside
    \ its own page-cache frames before touching the destination descriptor.
    _PSTC-span-root PROOT-FILE-SIZE 0xA5 FILL
    _PSTC-span-root _PSTC-span-root-before PROOT-FILE-SIZE MOVE
    S" /span-self-root-a" S" /span-self-root-b"
        _PSTC-span-page1 _PSTC-span-cache-memory 64 +
        0 0 0 _PSTC-span-root PROOT-INIT
        PERSIST-S-INVALID _PSTC-status
    _PSTC-span-root _PSTC-span-root-before PROOT-FILE-SIZE
        _PSTORE-BYTES= _PSTC-assert

    \ The same unsafe pair must be rejected as bank one without changing a
    \ previously valid single-bank descriptor.
    S" /span-root-a" S" /span-root-b"
        _PSTC-span-page0 _PSTC-span-segment0
        0 0 0 _PSTC-span-root PROOT-INIT
        PERSIST-S-OK _PSTC-status
    _PSTC-span-root _PSTC-span-root-before PROOT-FILE-SIZE MOVE
    _PSTC-span-page1 _PSTC-span-cache-memory 64 + _PSTC-span-root
        PROOT-BANK1-CONFIGURE PERSIST-S-INVALID _PSTC-status
    _PSTC-span-root _PSTC-span-root-before PROOT-FILE-SIZE
        _PSTORE-BYTES= _PSTC-assert
    _PSTC-span-root PROOT-VALID? _PSTC-assert
    PERSIST-DATA-BANK-1 _PSTC-span-root
        PROOT-BANK-CONFIGURED? 0= _PSTC-assert

    \ Cross-bank symmetry remains enforced as well: bank zero's segment
    \ descriptor cannot live inside bank one's cache backing.
    S" /span-root-a" S" /span-root-b"
        _PSTC-span-page0 _PSTC-span-cache-memory 64 +
        0 0 0 _PSTC-span-root PROOT-INIT
        PERSIST-S-OK _PSTC-status
    _PSTC-span-page1 _PSTC-span-segment1 _PSTC-span-root
        PROOT-BANK1-CONFIGURE PERSIST-S-INVALID _PSTC-status
    _PSTC-span-root PROOT-VALID? _PSTC-assert
    _PSTC-stack ;

: _PSTC-first-commit  ( -- )
    _PSTC-store-a-init PERSIST-S-OK _PSTC-status
    _PSTC-bank1-page-file _PSTC-bank1-segment-file _PSTC-store-a
        PSTORE-BANK1-CONFIGURE PERSIST-S-OK _PSTC-status
    _PSTC-store-a PSTORE-EXPECTED-DATA-BANK@
        PERSIST-DATA-BANK-0 = _PSTC-assert
    _PSTC-store-a PSTORE-VALID? _PSTC-assert _PSTC-stack
    _PSTC-record-buffer-a 512 _PSTC-work-a PSTORE-WORK-INIT
        PERSIST-S-OK _PSTC-status
    _PSTC-work-a PSTORE-WORK-RECORD-BUFFER$
        SWAP _PSTC-record-buffer-a = SWAP 512 = AND _PSTC-assert _PSTC-stack
    _PSTC-store-a _PSTC-work-a PSTORE-PROVISION PERSIST-S-OK _PSTC-status
    _PSTC-store-a _PST.ROOT-FILE _PSTC-work-a _PSW.ROOT-WORK
        _PROOT-ROOT-WORK? _PSTC-assert _PSTC-stack
    _PSTC-work-a _PSW.PROPOSED
        _PSTC-store-a _PST.ROOT-FILE _PSTC-work-a _PSW.ROOT-WORK
        _PROOT-VALUE-DISJOINT? _PSTC-assert _PSTC-stack
    _PSTC-store-a _PSTC-work-a PSTORE-OPEN PERSIST-S-ABSENT _PSTC-status
    _PSTC-store-a PSTORE-GENERATION@ 0= _PSTC-assert
    _PSTC-store-a _PSTC-work-a PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-record 20 _PSTC-ref _PSTC-store-a _PSTC-work-a
        PSTORE-APPEND-RECORD PERSIST-S-OK _PSTC-status
    _PSTC-ref _PSTC-page PERSIST-REF-SIZE MOVE
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE _PSTC-store-a _PSTC-work-a
        PSTORE-APPEND-PAGE
        SWAP _PSTC-page-id ! PERSIST-S-OK _PSTC-status
    _PSTC-page-id @ 0= _PSTC-assert _PSTC-stack
    0 _PSTC-store-a _PSTC-work-a PSTORE-APPLICATION-ROOT!
        PERSIST-S-OK _PSTC-status
    _PSTC-store-a _PSTC-work-a PSTORE-COMMIT PERSIST-S-OK _PSTC-status
    _PSTC-store-a PSTORE-GENERATION@ 1 = _PSTC-assert
    _PSTC-store-a PSTORE-CURRENT-ROOT@ PROOTV.PAGE-COUNT @ 1 = _PSTC-assert
    _PSTC-store-a PSTORE-CURRENT-ROOT@ PROOTV.RECORD-COUNT @ 1 = _PSTC-assert
    _PSTC-stack ;

: _PSTC-data-bank-contract  ( -- )
    _PSTC-store-a PSTORE-CURRENT-ROOT@ PROOTV.DATA-BANK @
        PERSIST-DATA-BANK-0 = _PSTC-assert
    _PSTC-store-a PSTORE-CURRENT-ROOT@
        _PSTC-direct-value PERSIST-ROOT-VALUE-COPY
    PERSIST-DATA-BANK-0 _PSTC-direct-value PROOTV.DATA-BANK !
    _PSTC-direct-value PERSIST-ROOT-VALUE-VALID? _PSTC-assert
    PERSIST-DATA-BANK-1 _PSTC-direct-value PROOTV.DATA-BANK !
    _PSTC-direct-value PERSIST-ROOT-VALUE-VALID? _PSTC-assert
    2 _PSTC-direct-value PROOTV.DATA-BANK !
    _PSTC-direct-value PERSIST-ROOT-VALUE-VALID? 0= _PSTC-assert
    -1 _PSTC-direct-value PROOTV.DATA-BANK !
    _PSTC-direct-value PERSIST-ROOT-VALUE-VALID? 0= _PSTC-assert
    PERSIST-DATA-BANK-1 _PSTC-direct-value PROOTV.DATA-BANK !
    _PSTC-stack ;

: _PSTC-build-bank1-copy  ( -- )
    _PSTC-bank1-page-file _PSTC-bank1-page-work PPAGE-ENSURE
        PERSIST-S-OK _PSTC-status
    _PSTC-bank1-segment-file _PSTC-bank1-segment-work PSEG-ENSURE
        PERSIST-S-OK _PSTC-status
    _PSTC-record 20 1 0 _PSTC-bank1-ref
        _PSTC-bank1-segment-file _PSTC-bank1-segment-work PSEG-WRITE
        PERSIST-S-OK _PSTC-status
    _PSTC-bank1-ref _PSTC-ref PERSIST-REF-SIZE
        _PSTORE-BYTES= _PSTC-assert
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 0
        _PSTC-bank1-page-file _PSTC-bank1-page-work PPAGE-WRITE
        PERSIST-S-OK _PSTC-status
    _PSTC-bank1-page-file PPAGE-SYNC PERSIST-S-OK _PSTC-status
    _PSTC-bank1-segment-file PSEG-SYNC PERSIST-S-OK _PSTC-status
    _PSTC-stack ;

: _PSTC-direct-root-basics  ( -- )
    _PSTC-direct-root-init
    _PSTC-direct-root _PSTC-direct-work PROOT-MIRROR
        PERSIST-S-INVALID _PSTC-status
    _PSTC-direct-work PROOT-LAST-OUTCOME@
        GPAIR-W-NO-EFFECT = _PSTC-assert
    _PSTC-direct-loaded _PSTC-direct-root _PSTC-direct-work PROOT-LOAD
        SWAP 0= SWAP PERSIST-S-ABSENT = AND _PSTC-assert _PSTC-stack

    _PSTC-direct-value _PSTC-direct-root _PSTC-direct-work PROOT-PUBLISH
        PERSIST-S-OK _PSTC-status
    _PSTC-direct-work PROOT-GENERATION@ 1 = _PSTC-assert
    _PSTC-direct-work PROOT-LAST-OUTCOME@
        GPAIR-W-DURABLE = _PSTC-assert
    _PSTC-direct-work PROOT-ACTIVE-SLOT@ GPAIR-SLOT-A = _PSTC-assert
    GPAIR-SLOT-A _PSTC-direct-root PROOT-SLOT-GENERATION@ 1 =
        _PSTC-assert
    GPAIR-SLOT-A _PSTC-direct-root PROOT-SLOT-DATA-BANK@
        PERSIST-DATA-BANK-1 = _PSTC-assert
    GPAIR-SLOT-B _PSTC-direct-root PROOT-SLOT-GENERATION@ 0 =
        _PSTC-assert
    GPAIR-SLOT-B _PSTC-direct-root PROOT-SLOT-DATA-BANK@ -1 =
        _PSTC-assert

    _PSTC-direct-root _PSTC-direct-work PROOT-MIRROR
        PERSIST-S-OK _PSTC-status
    _PSTC-direct-work PROOT-LAST-OUTCOME@
        GPAIR-W-DURABLE = _PSTC-assert
    _PSTC-direct-work PROOT-GENERATION@ 1 = _PSTC-assert
    _PSTC-direct-work PROOT-ACTIVE-SLOT@ GPAIR-SLOT-A = _PSTC-assert
    GPAIR-SLOT-A _PSTC-direct-root PROOT-SLOT-GENERATION@ 1 =
        _PSTC-assert
    GPAIR-SLOT-B _PSTC-direct-root PROOT-SLOT-GENERATION@ 1 =
        _PSTC-assert
    GPAIR-SLOT-A _PSTC-direct-root PROOT-SLOT-DATA-BANK@
        PERSIST-DATA-BANK-1 = _PSTC-assert
    GPAIR-SLOT-B _PSTC-direct-root PROOT-SLOT-DATA-BANK@
        PERSIST-DATA-BANK-1 = _PSTC-assert

    _PSTC-direct-root _PSTC-direct-work PROOT-MIRROR
        PERSIST-S-OK _PSTC-status
    _PSTC-direct-work PROOT-LAST-OUTCOME@
        GPAIR-W-NO-EFFECT = _PSTC-assert
    PERSIST-S-OK _PSTC-direct-root-load
    _PSTC-direct-generation @ 1 = _PSTC-assert
    _PSTC-direct-loaded PROOTV.DATA-BANK @
        PERSIST-DATA-BANK-1 = _PSTC-assert
    GPAIR-SLOT-A _PSTC-direct-root PROOT-SLOT-GENERATION@ 1 =
        _PSTC-assert
    GPAIR-SLOT-B _PSTC-direct-root PROOT-SLOT-GENERATION@ 1 =
        _PSTC-assert
    _PSTC-direct-loaded PERSIST-ROOT-VALUE-SIZE
        _PSTC-direct-value PERSIST-ROOT-VALUE-SIZE
        COMPARE 0= _PSTC-assert
    _PSTC-stack ;

: _PSTC-active-bank-geometry  ( -- )
    \ Bank zero fits the caller's workspace, while the selected bank-one
    \ segment does not.  OPEN-ACTIVE must reject before installing bank one.
    S" /pstore-pages" S" /pstore-segment"
    S" /pstore-bank-root-a" S" /pstore-bank-root-b"
    _PSTC-identity 64 _PSTC-vfs @ 0 0 _PSTC-geometry-guard
    ['] _PSTC-fault 0 _PSTC-geometry-store PSTORE-INIT
        PERSIST-S-OK _PSTC-status
    _PSTC-bank1-page-file _PSTC-bank1-segment-file _PSTC-geometry-store
        PSTORE-BANK1-CONFIGURE PERSIST-S-OK _PSTC-status
    _PSTC-geometry-buffer 128 _PSTC-geometry-work PSTORE-WORK-INIT
        PERSIST-S-OK _PSTC-status
    _PSTC-geometry-store _PSTC-geometry-work PSTORE-OPEN-ACTIVE
        PERSIST-S-CAPACITY _PSTC-status
    _PSTC-geometry-store PSTORE-EXPECTED-DATA-BANK@
        PERSIST-DATA-BANK-0 = _PSTC-assert
    _PSTC-geometry-store PSTORE-GENERATION@ 0= _PSTC-assert
    _PSTC-geometry-store PSTORE-CURRENT-ROOT@ PROOTV.DATA-BANK @
        PERSIST-DATA-BANK-0 = _PSTC-assert
    _PSTC-geometry-store PSTORE-VALID? _PSTC-assert
    _PSTC-stack ;

: _PSTC-direct-mirror-maybe-at  ( point -- )
    _PSTC-seam-fault !
    _PSTC-direct-value _PSTC-direct-root _PSTC-direct-work PROOT-PUBLISH
        PERSIST-S-OK _PSTC-status
    _PSTC-direct-work PROOT-GENERATION@ _PSTC-direct-generation !
    _PSTC-direct-work PROOT-ACTIVE-SLOT@ _PSTC-direct-slot !
    _PSTC-seam-fault @ _PSTC-fault-at !
    _PSTC-direct-root _PSTC-direct-work PROOT-MIRROR
        PERSIST-S-FAULT _PSTC-status
    _PSTC-direct-work PROOT-LAST-OUTCOME@
        GPAIR-W-MAYBE = _PSTC-assert
    0 _PSTC-fault-at !
    _PSTC-direct-work PROOT-GENERATION@
        _PSTC-direct-generation @ = _PSTC-assert
    _PSTC-direct-work PROOT-ACTIVE-SLOT@
        _PSTC-direct-slot @ = _PSTC-assert
    _PSTC-direct-slot @ _PSTC-direct-root PROOT-SLOT-GENERATION@
        _PSTC-direct-generation @ = _PSTC-assert
    _PSTC-direct-slot @ _PSTC-direct-root PROOT-SLOT-DATA-BANK@
        PERSIST-DATA-BANK-1 = _PSTC-assert
    _PSTC-direct-slot @ GPAIR-SLOT-A = IF
        GPAIR-SLOT-B
    ELSE
        GPAIR-SLOT-A
    THEN
    _PSTC-direct-root PROOT-SLOT-GENERATION@
        _PSTC-direct-generation @ 1- = _PSTC-assert

    _PSTC-direct-generation @ _PSTC-old-generation !
    PERSIST-S-OK _PSTC-direct-root-load
    _PSTC-direct-generation @ _PSTC-old-generation @ = _PSTC-assert
    GPAIR-SLOT-A _PSTC-direct-root PROOT-SLOT-GENERATION@
        _PSTC-direct-generation @ = _PSTC-assert
    GPAIR-SLOT-B _PSTC-direct-root PROOT-SLOT-GENERATION@
        _PSTC-direct-generation @ = _PSTC-assert
    _PSTC-stack ;

: _PSTC-direct-mirror-faults  ( -- )
    PERSIST-FAULT-ROOT-WRITTEN _PSTC-direct-mirror-maybe-at
    PERSIST-FAULT-ROOT-SIZED _PSTC-direct-mirror-maybe-at
    PERSIST-FAULT-ROOT-SYNCED _PSTC-direct-mirror-maybe-at
    PERSIST-FAULT-ROOT-VERIFIED _PSTC-direct-mirror-maybe-at

    _PSTC-direct-value _PSTC-direct-root _PSTC-direct-work PROOT-PUBLISH
        PERSIST-S-OK _PSTC-status
    _PSTC-direct-work PROOT-GENERATION@ _PSTC-direct-generation !
    _PSTC-direct-work PROOT-ACTIVE-SLOT@ _PSTC-direct-slot !
    PERSIST-FAULT-ROOT-PUBLISHED _PSTC-fault-at !
    _PSTC-direct-root _PSTC-direct-work PROOT-MIRROR
        PERSIST-S-FAULT _PSTC-status
    0 _PSTC-fault-at !
    _PSTC-direct-work PROOT-LAST-OUTCOME@
        GPAIR-W-DURABLE = _PSTC-assert
    _PSTC-direct-work PROOT-GENERATION@
        _PSTC-direct-generation @ = _PSTC-assert
    _PSTC-direct-work PROOT-ACTIVE-SLOT@
        _PSTC-direct-slot @ = _PSTC-assert
    GPAIR-SLOT-A _PSTC-direct-root PROOT-SLOT-GENERATION@
        _PSTC-direct-generation @ = _PSTC-assert
    GPAIR-SLOT-B _PSTC-direct-root PROOT-SLOT-GENERATION@
        _PSTC-direct-generation @ = _PSTC-assert
    _PSTC-direct-root _PSTC-direct-work PROOT-MIRROR
        PERSIST-S-OK _PSTC-status
    _PSTC-direct-work PROOT-LAST-OUTCOME@
        GPAIR-W-NO-EFFECT = _PSTC-assert
    _PSTC-direct-generation @ _PSTC-old-generation !
    PERSIST-S-OK _PSTC-direct-root-load
    _PSTC-direct-generation @ _PSTC-old-generation @ = _PSTC-assert
    _PSTC-stack ;

: _PSTC-store-bank-zero-only  ( -- )
    _PSTC-store-a _PSTC-work-a PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    0 _PSTC-store-a _PSTC-work-a PSTORE-APPLICATION-ROOT!
        PERSIST-S-OK _PSTC-status
    PERSIST-DATA-BANK-1
        _PSTC-work-a PSTORE-PROPOSED-ROOT@ PROOTV.DATA-BANK !
    _PSTC-store-a _PSTC-work-a PSTORE-COMMIT
        PERSIST-S-CONFLICT _PSTC-status
    _PSTC-store-a PSTORE-CURRENT-ROOT@ PROOTV.DATA-BANK @
        PERSIST-DATA-BANK-0 = _PSTC-assert
    _PSTC-store-a PSTORE-VALID? _PSTC-assert
    _PSTC-stack ;

: _PSTC-span-boundaries  ( -- )
    _PSTC-store-a PSTORE-SIZE _PSTC-store-a
        PSTORE-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-store-a PSTORE-CURRENT-ROOT@ PERSIST-ROOT-VALUE-SIZE _PSTC-store-a
        PSTORE-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-vfs @ VFS-DESC-SIZE _PSTC-store-a
        PSTORE-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-stats-a PERSIST-STATS-SIZE _PSTC-store-a
        PSTORE-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-stats-a 8 + PERSIST-STATS-SIZE 8 - _PSTC-store-a
        PSTORE-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-cache-a PERSIST-PAGE-CACHE-SIZE _PSTC-store-a
        PSTORE-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-cache-mem-a PERSIST-PAGE-CACHE-FRAME-SIZE 2 * _PSTC-store-a
        PSTORE-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-guard-a PSTORE-SPIN-GUARD-SIZE _PSTC-store-a
        PSTORE-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-work-a PSTORE-WORK-SIZE _PSTC-store-a
        PSTORE-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-record-buffer-a 512 _PSTC-store-a
        PSTORE-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-record 20 _PSTC-store-a PSTORE-SPAN-DISJOINT? _PSTC-assert
    0 0 _PSTC-store-a PSTORE-SPAN-DISJOINT? _PSTC-assert
    0 1 _PSTC-store-a PSTORE-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-record 0 _PSTC-store-a PSTORE-SPAN-DISJOINT? _PSTC-assert
    _PSTC-record -1 _PSTC-store-a PSTORE-SPAN-DISJOINT? 0= _PSTC-assert
    -8 16 _PSTC-store-a PSTORE-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-work-a PSTORE-WORK-SIZE _PSTC-work-a
        PSTORE-WORK-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-record-buffer-a 512 _PSTC-work-a
        PSTORE-WORK-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-record-buffer-a 512 + 1 _PSTC-work-a
        PSTORE-WORK-SPAN-DISJOINT? _PSTC-assert
    0 0 _PSTC-work-a PSTORE-WORK-SPAN-DISJOINT? _PSTC-assert
    0 1 _PSTC-work-a PSTORE-WORK-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-record 0 _PSTC-work-a PSTORE-WORK-SPAN-DISJOINT? _PSTC-assert
    _PSTC-record -1 _PSTC-work-a
        PSTORE-WORK-SPAN-DISJOINT? 0= _PSTC-assert
    -8 16 _PSTC-work-a PSTORE-WORK-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-record 1 _PSTC-record
        PSTORE-WORK-SPAN-DISJOINT? 0= _PSTC-assert
    _PSTC-stack ;

: _PSTC-readback  ( -- )
    0 _PSTC-store-a _PSTC-work-a PSTORE-READ-PAGE PERSIST-S-OK _PSTC-status
    _PSTC-work-a PSTORE-PAGE-PAYLOAD$
        _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE COMPARE 0= _PSTC-assert _PSTC-stack
    _PSTC-ref _PSTC-store-a _PSTC-work-a PSTORE-READ-RECORD
        PERSIST-S-OK _PSTC-status
    _PSTC-work-a PSTORE-RECORD-PAYLOAD$
        DUP 20 = _PSTC-assert
        _PSTC-record 20 COMPARE 0= _PSTC-assert _PSTC-stack ;

: _PSTC-suffix-reconcile  ( -- )
    _PSTC-store-a _PSTC-work-a PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-record-2 20 _PSTC-ref-2 _PSTC-store-a _PSTC-work-a
        PSTORE-APPEND-RECORD PERSIST-S-OK _PSTC-status
    _PSTC-store-a _PSTC-work-a PSTORE-ABORT PERSIST-S-OK _PSTC-status
    _PSTC-store-a _PSTC-work-a PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-record 20 _PSTC-ref-2 _PSTC-store-a _PSTC-work-a
        PSTORE-APPEND-RECORD PERSIST-S-OK _PSTC-status
    _PSTC-store-a _PSTC-work-a PSTORE-ABORT PERSIST-S-OK _PSTC-status ;

: _PSTC-cold-open  ( -- )
    _PSTC-store-b-init PERSIST-S-OK _PSTC-status
    _PSTC-record-buffer-b 512 _PSTC-work-b PSTORE-WORK-INIT
        PERSIST-S-OK _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-PROVISION PERSIST-S-OK _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-OPEN PERSIST-S-OK _PSTC-status
    _PSTC-store-b PSTORE-GENERATION@ 1 = _PSTC-assert
    0 _PSTC-store-b _PSTC-work-b PSTORE-READ-PAGE PERSIST-S-OK _PSTC-status
    _PSTC-work-b PSTORE-PAGE-PAYLOAD$
        _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE COMPARE 0= _PSTC-assert _PSTC-stack ;

\ The segment file's length, which a reconciling begin truncates.
: _PSTC-ro-segment-size  ( -- bytes )
    _PSTC-store-b PSTORE-SEGMENT-FILE@ _PSTC-work-b _PSW.SEGMENT-WORK
        PSEG-FILE-SIZE? SWAP _PSTC-ro-scratch ! PERSIST-S-OK _PSTC-status
    _PSTC-ro-scratch @ ;

\ A read-only store reads its committed state, in a transaction too, and
\ changes nothing: provisioning, a staging reset, a transaction that may
\ stage and every staging word answer READ-ONLY, and a failed
\ transaction's suffix stays until a writable begin reconciles it.
: _PSTC-read-only  ( -- )
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-record-2 20 _PSTC-ref-2 _PSTC-store-b _PSTC-work-b
        PSTORE-APPEND-RECORD PERSIST-S-OK _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-ABORT PERSIST-S-OK _PSTC-status
    _PSTC-ro-segment-size _PSTC-ro-size !

    -1 _PSTC-store-b PSTORE-READ-ONLY! PERSIST-S-OK _PSTC-status
    _PSTC-store-b PSTORE-READ-ONLY? _PSTC-assert
    _PSTC-store-b _PSTC-work-b PSTORE-PROVISION
        PERSIST-S-READ-ONLY _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-STAGING-RESET
        PERSIST-S-READ-ONLY _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN
        PERSIST-S-READ-ONLY _PSTC-status
    _PSTC-store-b PSTORE-STATUS@ PERSIST-S-READ-ONLY _PSTC-status
    _PSTC-store-b PSTORE-GENERATION@ 1 = _PSTC-assert
    0 _PSTC-store-b _PSTC-work-b PSTORE-READ-PAGE PERSIST-S-OK _PSTC-status
    _PSTC-work-b PSTORE-PAGE-PAYLOAD$
        _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE COMPARE 0= _PSTC-assert
    _PSTC-ref _PSTC-store-b _PSTC-work-b PSTORE-READ-RECORD
        PERSIST-S-OK _PSTC-status
    _PSTC-work-b PSTORE-RECORD-PAYLOAD$ _PSTC-record 20 COMPARE 0=
        _PSTC-assert _PSTC-stack

    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN-READ PERSIST-S-OK _PSTC-status
    _PSTC-ro-segment-size _PSTC-ro-size @ = _PSTC-assert
    0 _PSTC-store-b _PSTC-work-b PSTORE-READ-PAGE-TX
        PERSIST-S-OK _PSTC-status
    _PSTC-ref _PSTC-store-b _PSTC-work-b PSTORE-READ-RECORD-TX
        PERSIST-S-OK _PSTC-status
    _PSTC-record 20 _PSTC-ref-2 _PSTC-store-b _PSTC-work-b
        PSTORE-APPEND-RECORD PERSIST-S-READ-ONLY _PSTC-status
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE _PSTC-store-b _PSTC-work-b
        PSTORE-APPEND-PAGE SWAP _PSTC-ro-scratch !
        PERSIST-S-READ-ONLY _PSTC-status
    _PSTC-ro-scratch @ -1 = _PSTC-assert
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 0 _PSTC-store-b _PSTC-work-b
        PSTORE-WRITE-PAGE-TX PERSIST-S-READ-ONLY _PSTC-status
    0 _PSTC-store-b _PSTC-work-b PSTORE-APPLICATION-ROOT!
        PERSIST-S-READ-ONLY _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-COMMIT
        PERSIST-S-READ-ONLY _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-TX-READY? _PSTC-assert
    _PSTC-store-b _PSTC-work-b PSTORE-ABORT PERSIST-S-OK _PSTC-status
    _PSTC-ro-segment-size _PSTC-ro-size @ = _PSTC-assert
    _PSTC-store-b PSTORE-GENERATION@ 1 = _PSTC-assert _PSTC-stack

    \ A reading transaction on a writable store reconciles nothing either;
    \ the next transaction that may stage does.
    0 _PSTC-store-b PSTORE-READ-ONLY! PERSIST-S-OK _PSTC-status
    _PSTC-store-b PSTORE-READ-ONLY? 0= _PSTC-assert
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN-READ PERSIST-S-OK _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-ABORT PERSIST-S-OK _PSTC-status
    _PSTC-ro-segment-size _PSTC-ro-size @ = _PSTC-assert
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-ro-segment-size _PSTC-ro-size @ < _PSTC-assert
    _PSTC-store-b _PSTC-work-b PSTORE-ABORT PERSIST-S-OK _PSTC-status

    \ A read-only store over files that do not exist finds no root and
    \ creates none of them.
    _PSTC-ro-identity PERSIST-IDENTITY-SIZE 7 FILL
    S" /ro-pages" S" /ro-segment" S" /ro-root-a" S" /ro-root-b"
    _PSTC-ro-identity 256 _PSTC-vfs @ 0 0 _PSTC-ro-guard
    ['] _PSTC-fault 0 _PSTC-ro-store PSTORE-INIT PERSIST-S-OK _PSTC-status
    _PSTC-ro-buffer 512 _PSTC-ro-work PSTORE-WORK-INIT
        PERSIST-S-OK _PSTC-status
    -1 _PSTC-ro-store PSTORE-READ-ONLY! PERSIST-S-OK _PSTC-status
    _PSTC-ro-store _PSTC-ro-work PSTORE-OPEN PERSIST-S-ABSENT _PSTC-status
    _PSTC-ro-store _PSTC-ro-work PSTORE-PROVISION
        PERSIST-S-READ-ONLY _PSTC-status
    _PSTC-ro-store _PSTC-ro-work PSTORE-BEGIN
        PERSIST-S-CONFLICT _PSTC-status
    S" /ro-pages" _PSTC-vfs @ VFS-OPEN DUP _PSTC-ro-fd ! 0= _PSTC-assert
    _PSTC-ro-fd @ ?DUP IF VFS-CLOSE THEN
    S" /ro-segment" _PSTC-vfs @ VFS-OPEN DUP _PSTC-ro-fd ! 0= _PSTC-assert
    _PSTC-ro-fd @ ?DUP IF VFS-CLOSE THEN
    _PSTC-stack ;

: _PSTC-tx-page-seams  ( -- )
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-TX-READY? _PSTC-assert _PSTC-stack
    _PSTC-store-a _PSTC-work-b PSTORE-TX-READY? 0= _PSTC-assert _PSTC-stack
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 55 FILL
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 1
        _PSTC-store-b _PSTC-work-b PSTORE-WRITE-PAGE-TX
        PERSIST-S-OK _PSTC-status
    _PSTC-work-b PSTORE-PROPOSED-ROOT@ PROOTV.PAGE-COUNT @ 2 = _PSTC-assert
    1 _PSTC-store-b _PSTC-work-b PSTORE-READ-PAGE-TX
        PERSIST-S-OK _PSTC-status
    _PSTC-work-b PSTORE-PAGE-PAYLOAD$ DROP C@ 55 = _PSTC-assert

    \ Rewriting the transaction-local slot does not grow the proposed bound.
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 66 FILL
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 1
        _PSTC-store-b _PSTC-work-b PSTORE-WRITE-PAGE-TX
        PERSIST-S-OK _PSTC-status
    _PSTC-work-b PSTORE-PROPOSED-ROOT@ PROOTV.PAGE-COUNT @ 2 = _PSTC-assert
    1 _PSTC-store-b _PSTC-work-b PSTORE-READ-PAGE-TX
        PERSIST-S-OK _PSTC-status
    _PSTC-work-b PSTORE-PAGE-PAYLOAD$ DROP C@ 66 = _PSTC-assert
    0 _PSTC-store-b _PSTC-work-b PSTORE-READ-PAGE-TX
        PERSIST-S-OK _PSTC-status
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 3
        _PSTC-store-b _PSTC-work-b PSTORE-WRITE-PAGE-TX
        PERSIST-S-NOT-FOUND _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-TX-READY? 0= _PSTC-assert _PSTC-stack
    _PSTC-store-b _PSTC-work-b PSTORE-ABORT PERSIST-S-OK _PSTC-status

    \ Abort leaves authority at one page; the next begin reconciles the suffix.
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-work-b PSTORE-PROPOSED-ROOT@ PROOTV.PAGE-COUNT @ 1 = _PSTC-assert
    1 _PSTC-store-b _PSTC-work-b PSTORE-READ-PAGE-TX
        PERSIST-S-NOT-FOUND _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-ABORT PERSIST-S-OK _PSTC-status ;

\ A layered failure can invalidate an otherwise ready proposal without doing
\ more I/O.  Commit must leave that poisoned transaction owned so only ABORT
\ can release it and the next BEGIN can reconcile any proposal suffix.
: _PSTC-layer-poison  ( -- )
    _PSTC-store-b PSTORE-GENERATION@ _PSTC-old-generation !
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-stats-b PSTAT.BYTES-WRITTEN @ _PSTC-old-pages !
    PERSIST-S-OK _PSTC-store-b _PSTC-work-b PSTORE-TX-POISON
        PERSIST-S-INVALID _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-TX-READY? _PSTC-assert _PSTC-stack
    PERSIST-S-CAPACITY _PSTC-store-b _PSTC-work-b PSTORE-TX-POISON
        PERSIST-S-CAPACITY _PSTC-status
    _PSTC-stats-b PSTAT.BYTES-WRITTEN @ _PSTC-old-pages @ = _PSTC-assert
    _PSTC-store-b _PSTC-work-b PSTORE-TX-READY? 0= _PSTC-assert
    _PSTC-store-b PSTORE-STATUS@ PERSIST-S-CAPACITY _PSTC-status
    _PSTC-work-b PSTORE-WORK-STATUS@ PERSIST-S-CAPACITY _PSTC-status
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE _PSTC-store-b _PSTC-work-b
        PSTORE-APPEND-PAGE
        SWAP -1 = SWAP PERSIST-S-BUSY = AND _PSTC-assert _PSTC-stack
    _PSTC-store-b _PSTC-work-b PSTORE-COMMIT
        PERSIST-S-CONFLICT _PSTC-status
    _PSTC-store-b PSTORE-STATUS@ PERSIST-S-CAPACITY _PSTC-status
    _PSTC-work-b PSTORE-WORK-STATUS@ PERSIST-S-CAPACITY _PSTC-status
    _PSTC-store-b PSTORE-GENERATION@ _PSTC-old-generation @ = _PSTC-assert
    _PSTC-stats-b PSTAT.BYTES-WRITTEN @ _PSTC-old-pages @ = _PSTC-assert
    _PSTC-store-b _PSTC-work-b PSTORE-ABORT PERSIST-S-OK _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-work-b PSTORE-PROPOSED-ROOT@ PROOTV.PAGE-COUNT @
        _PSTC-store-b PSTORE-CURRENT-ROOT@ PROOTV.PAGE-COUNT @ = _PSTC-assert
    _PSTC-store-b _PSTC-work-b PSTORE-ABORT PERSIST-S-OK _PSTC-status ;

: _PSTC-tx-rewrite-fault-at  ( point -- )
    _PSTC-seam-fault !
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 77 FILL
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 1
        _PSTC-store-b _PSTC-work-b PSTORE-WRITE-PAGE-TX
        PERSIST-S-OK _PSTC-status
    _PSTC-seam-fault @ _PSTC-fault-at !
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 88 FILL
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 1
        _PSTC-store-b _PSTC-work-b PSTORE-WRITE-PAGE-TX
        PERSIST-S-FAULT _PSTC-status
    0 _PSTC-fault-at !
    _PSTC-store-b _PSTC-work-b PSTORE-ABORT PERSIST-S-OK _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-work-b PSTORE-PROPOSED-ROOT@ PROOTV.PAGE-COUNT @ 1 = _PSTC-assert
    _PSTC-store-b _PSTC-work-b PSTORE-ABORT PERSIST-S-OK _PSTC-status ;

: _PSTC-tx-rewrite-faults  ( -- )
    PERSIST-FAULT-PAGE-WRITTEN _PSTC-tx-rewrite-fault-at
    PERSIST-FAULT-PAGE-VERIFIED _PSTC-tx-rewrite-fault-at ;

: _PSTC-segment-fault-at  ( point -- )
    _PSTC-fault-at !
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-record-2 20 _PSTC-ref-2 _PSTC-store-b _PSTC-work-b
        PSTORE-APPEND-RECORD PERSIST-S-FAULT _PSTC-status
    0 _PSTC-fault-at !
    _PSTC-store-b _PSTC-work-b PSTORE-ABORT PERSIST-S-OK _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-ABORT PERSIST-S-OK _PSTC-status ;

: _PSTC-page-fault-at  ( point -- )
    _PSTC-fault-at !
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 66 FILL
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE _PSTC-store-b _PSTC-work-b
        PSTORE-APPEND-PAGE
        SWAP -1 = SWAP PERSIST-S-FAULT = AND _PSTC-assert _PSTC-stack
    0 _PSTC-fault-at !
    _PSTC-store-b _PSTC-work-b PSTORE-ABORT PERSIST-S-OK _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-ABORT PERSIST-S-OK _PSTC-status ;

: _PSTC-mutation-faults  ( -- )
    PERSIST-FAULT-SEGMENT-WRITTEN _PSTC-segment-fault-at
    PERSIST-FAULT-SEGMENT-VERIFIED _PSTC-segment-fault-at
    PERSIST-FAULT-PAGE-WRITTEN _PSTC-page-fault-at
    PERSIST-FAULT-PAGE-VERIFIED _PSTC-page-fault-at ;

: _PSTC-root-durable-fault  ( -- )
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 77 FILL
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE _PSTC-store-b _PSTC-work-b
        PSTORE-APPEND-PAGE
        SWAP _PSTC-page-id ! PERSIST-S-OK _PSTC-status
    _PSTC-page-id @ 1 = _PSTC-assert
    1 _PSTC-store-b _PSTC-work-b PSTORE-APPLICATION-ROOT!
        PERSIST-S-OK _PSTC-status
    PERSIST-FAULT-ROOT-PUBLISHED _PSTC-fault-at !
    _PSTC-store-b _PSTC-work-b PSTORE-COMMIT PERSIST-S-FAULT _PSTC-status
    0 _PSTC-fault-at !
    _PSTC-store-b PSTORE-GENERATION@ 2 = _PSTC-assert
    _PSTC-store-b PSTORE-CURRENT-ROOT@ PROOTV.APPLICATION-ROOT @ 1 = _PSTC-assert
    1 _PSTC-store-b _PSTC-work-b PSTORE-READ-PAGE PERSIST-S-OK _PSTC-status
    _PSTC-stack ;

: _PSTC-data-sync-fault  ( -- )
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 88 FILL
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE _PSTC-store-b _PSTC-work-b
        PSTORE-APPEND-PAGE
        SWAP _PSTC-page-id ! PERSIST-S-OK _PSTC-status
    2 _PSTC-store-b _PSTC-work-b PSTORE-APPLICATION-ROOT!
        PERSIST-S-OK _PSTC-status
    PERSIST-FAULT-DATA-SYNCED _PSTC-fault-at !
    _PSTC-store-b _PSTC-work-b PSTORE-COMMIT PERSIST-S-FAULT _PSTC-status
    0 _PSTC-fault-at !
    _PSTC-store-b PSTORE-GENERATION@ 2 = _PSTC-assert
    _PSTC-store-b PSTORE-CURRENT-ROOT@ PROOTV.PAGE-COUNT @ 2 = _PSTC-assert
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-work-b PSTORE-PROPOSED-ROOT@ PROOTV.PAGE-COUNT @ 2 = _PSTC-assert
    _PSTC-store-b _PSTC-work-b PSTORE-ABORT PERSIST-S-OK _PSTC-status ;

: _PSTC-store-b-reopen  ( -- )
    _PSTC-store-b-init PERSIST-S-OK _PSTC-status
    _PSTC-record-buffer-b 512 _PSTC-work-b PSTORE-WORK-INIT
        PERSIST-S-OK _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-PROVISION PERSIST-S-OK _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-OPEN PERSIST-S-OK _PSTC-status ;

: _PSTC-root-maybe-fault-at  ( point -- )
    _PSTC-store-b PSTORE-GENERATION@ _PSTC-old-generation !
    _PSTC-store-b PSTORE-CURRENT-ROOT@ PROOTV.PAGE-COUNT @ _PSTC-old-pages !
    _PSTC-fault-at !
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 99 FILL
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE _PSTC-store-b _PSTC-work-b
        PSTORE-APPEND-PAGE
        SWAP _PSTC-page-id ! PERSIST-S-OK _PSTC-status
    _PSTC-page-id @ _PSTC-old-pages @ = _PSTC-assert _PSTC-stack
    _PSTC-page-id @ _PSTC-store-b _PSTC-work-b PSTORE-APPLICATION-ROOT!
        PERSIST-S-OK _PSTC-status
    _PSTC-store-b _PSTC-work-b PSTORE-COMMIT
        PERSIST-S-UNCERTAIN _PSTC-status
    _PSTC-store-b PSTORE-UNCERTAIN? _PSTC-assert _PSTC-stack
    _PSTC-store-b _PSTC-work-b PSTORE-BEGIN
        PERSIST-S-UNCERTAIN _PSTC-status
    0 _PSTC-fault-at !
    _PSTC-store-b-reopen
    _PSTC-store-b PSTORE-GENERATION@ _PSTC-old-generation @ = IF
        _PSTC-store-b PSTORE-CURRENT-ROOT@ PROOTV.PAGE-COUNT @
            _PSTC-old-pages @ = _PSTC-assert
    ELSE
        _PSTC-store-b PSTORE-GENERATION@
            _PSTC-old-generation @ 1+ = _PSTC-assert
        _PSTC-store-b PSTORE-CURRENT-ROOT@ PROOTV.PAGE-COUNT @
            _PSTC-old-pages @ 1+ = _PSTC-assert
    THEN
    _PSTC-stack ;

: _PSTC-root-maybe-faults  ( -- )
    PERSIST-FAULT-ROOT-WRITTEN _PSTC-root-maybe-fault-at
    PERSIST-FAULT-ROOT-SIZED _PSTC-root-maybe-fault-at
    PERSIST-FAULT-ROOT-SYNCED _PSTC-root-maybe-fault-at
    PERSIST-FAULT-ROOT-VERIFIED _PSTC-root-maybe-fault-at ;

: _PSTC-interleave-init  ( -- )
    _PSTC-store-i0-init PERSIST-S-OK _PSTC-status
    _PSTC-store-i1-init PERSIST-S-OK _PSTC-status
    _PSTC-store-i2-init PERSIST-S-OK _PSTC-status
    _PSTC-store-i3-init PERSIST-S-OK _PSTC-status
    _PSTC-buffer-i0 512 _PSTC-work-i0 PSTORE-WORK-INIT PERSIST-S-OK _PSTC-status
    _PSTC-buffer-i1 512 _PSTC-work-i1 PSTORE-WORK-INIT PERSIST-S-OK _PSTC-status
    _PSTC-buffer-i2 512 _PSTC-work-i2 PSTORE-WORK-INIT PERSIST-S-OK _PSTC-status
    _PSTC-buffer-i3 512 _PSTC-work-i3 PSTORE-WORK-INIT PERSIST-S-OK _PSTC-status
    _PSTC-store-i0 _PSTC-work-i0 PSTORE-PROVISION PERSIST-S-OK _PSTC-status
    _PSTC-store-i1 _PSTC-work-i1 PSTORE-PROVISION PERSIST-S-OK _PSTC-status
    _PSTC-store-i2 _PSTC-work-i2 PSTORE-PROVISION PERSIST-S-OK _PSTC-status
    _PSTC-store-i3 _PSTC-work-i3 PSTORE-PROVISION PERSIST-S-OK _PSTC-status
    _PSTC-store-i0 _PSTC-work-i0 PSTORE-OPEN PERSIST-S-ABSENT _PSTC-status
    _PSTC-store-i1 _PSTC-work-i1 PSTORE-OPEN PERSIST-S-ABSENT _PSTC-status
    _PSTC-store-i2 _PSTC-work-i2 PSTORE-OPEN PERSIST-S-ABSENT _PSTC-status
    _PSTC-store-i3 _PSTC-work-i3 PSTORE-OPEN PERSIST-S-ABSENT _PSTC-status ;

: _PSTC-interleave-page  ( byte store work -- )
    >R SWAP
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE ROT FILL
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 2 PICK R@
        PSTORE-APPEND-PAGE SWAP 0= SWAP PERSIST-S-OK = AND _PSTC-assert
    0 SWAP R> PSTORE-APPLICATION-ROOT! PERSIST-S-OK _PSTC-status ;

: _PSTC-interleave-read-byte  ( expected store work -- )
    >R SWAP _PSTC-page-id !
    0 SWAP R@ PSTORE-READ-PAGE PERSIST-S-OK _PSTC-status
    _PSTC-page-id @ R> PSTORE-PAGE-PAYLOAD$ DROP C@ =
        _PSTC-assert _PSTC-stack ;

: _PSTC-four-store-interleave  ( -- )
    _PSTC-interleave-init
    _PSTC-store-i0 _PSTC-work-i0 PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-store-i1 _PSTC-work-i1 PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-store-i2 _PSTC-work-i2 PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    _PSTC-store-i3 _PSTC-work-i3 PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    11 _PSTC-store-i0 _PSTC-work-i0 _PSTC-interleave-page
    22 _PSTC-store-i1 _PSTC-work-i1 _PSTC-interleave-page
    33 _PSTC-store-i2 _PSTC-work-i2 _PSTC-interleave-page
    44 _PSTC-store-i3 _PSTC-work-i3 _PSTC-interleave-page
    _PSTC-store-i3 _PSTC-work-i3 PSTORE-COMMIT PERSIST-S-OK _PSTC-status
    _PSTC-store-i1 _PSTC-work-i1 PSTORE-COMMIT PERSIST-S-OK _PSTC-status
    _PSTC-store-i0 _PSTC-work-i0 PSTORE-COMMIT PERSIST-S-OK _PSTC-status
    _PSTC-store-i2 _PSTC-work-i2 PSTORE-COMMIT PERSIST-S-OK _PSTC-status
    _PSTC-store-i0 PSTORE-GENERATION@ 1 = _PSTC-assert
    _PSTC-store-i1 PSTORE-GENERATION@ 1 = _PSTC-assert
    _PSTC-store-i2 PSTORE-GENERATION@ 1 = _PSTC-assert
    _PSTC-store-i3 PSTORE-GENERATION@ 1 = _PSTC-assert
    11 _PSTC-store-i0 _PSTC-work-i0 _PSTC-interleave-read-byte
    22 _PSTC-store-i1 _PSTC-work-i1 _PSTC-interleave-read-byte
    33 _PSTC-store-i2 _PSTC-work-i2 _PSTC-interleave-read-byte
    44 _PSTC-store-i3 _PSTC-work-i3 _PSTC-interleave-read-byte ;

\ A layered UNCERTAIN result has the same sticky meaning as uncertainty
\ discovered inside PSTORE.  Commit still refuses the owned proposal, while
\ abort releases it without pretending that durable state became certain.
: _PSTC-layer-uncertain  ( -- )
    _PSTC-store-i2 PSTORE-GENERATION@ _PSTC-old-generation !
    _PSTC-store-i2 _PSTC-work-i2 PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    PERSIST-S-UNCERTAIN _PSTC-store-i2 _PSTC-work-i2 PSTORE-TX-POISON
        PERSIST-S-UNCERTAIN _PSTC-status
    _PSTC-store-i2 PSTORE-UNCERTAIN? _PSTC-assert _PSTC-stack
    _PSTC-store-i2 PSTORE-STATUS@ PERSIST-S-UNCERTAIN _PSTC-status
    _PSTC-work-i2 PSTORE-WORK-STATUS@ PERSIST-S-UNCERTAIN _PSTC-status
    _PSTC-store-i2 _PSTC-work-i2 PSTORE-COMMIT
        PERSIST-S-CONFLICT _PSTC-status
    _PSTC-store-i2 PSTORE-STATUS@ PERSIST-S-UNCERTAIN _PSTC-status
    _PSTC-work-i2 PSTORE-WORK-STATUS@ PERSIST-S-UNCERTAIN _PSTC-status
    _PSTC-store-i2 PSTORE-GENERATION@ _PSTC-old-generation @ = _PSTC-assert
    _PSTC-store-i2 _PSTC-work-i2 PSTORE-ABORT
        PERSIST-S-UNCERTAIN _PSTC-status
    _PSTC-store-i2 PSTORE-STATUS@ PERSIST-S-UNCERTAIN _PSTC-status
    _PSTC-store-i2 _PSTC-work-i2 PSTORE-BEGIN
        PERSIST-S-UNCERTAIN _PSTC-status ;

\ Cleanup uncertainty returned by a nested page operation becomes sticky at
\ the store boundary.  A fresh descriptor can still recover solely from the
\ durable roots once the uncertain transaction has released its authority.
: _PSTC-cleanup-uncertain  ( -- )
    _PSTC-ops VFS-OP-RELEASE CELLS + @ _PSTC-old-release-xt !
    _PSTC-store-i0 _PSTC-work-i0 PSTORE-BEGIN PERSIST-S-OK _PSTC-status
    ['] _PSTC-release-uncertain
        _PSTC-ops VFS-OP-RELEASE CELLS + !
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 77 FILL
    _PSTC-page PERSIST-PAGE-PAYLOAD-SIZE 1
        _PSTC-store-i0 _PSTC-work-i0 PSTORE-WRITE-PAGE-TX
        PERSIST-S-UNCERTAIN _PSTC-status
    _PSTC-old-release-xt @ _PSTC-ops VFS-OP-RELEASE CELLS + !
    _PSTC-store-i0 PSTORE-UNCERTAIN? _PSTC-assert _PSTC-stack
    _PSTC-store-i0 PSTORE-STATUS@ PERSIST-S-UNCERTAIN _PSTC-status
    _PSTC-store-i0 _PSTC-work-i0 PSTORE-ABORT
        PERSIST-S-UNCERTAIN _PSTC-status
    _PSTC-store-i0 PSTORE-STATUS@ PERSIST-S-UNCERTAIN _PSTC-status
    _PSTC-store-i0 _PSTC-work-i0 PSTORE-BEGIN
        PERSIST-S-UNCERTAIN _PSTC-status
    0 _PSTC-store-i0 _PSTC-work-i0 PSTORE-READ-PAGE
        PERSIST-S-UNCERTAIN _PSTC-status

    _PSTC-store-i1-as-i0-init PERSIST-S-OK _PSTC-status
    _PSTC-buffer-i1 512 _PSTC-work-i1 PSTORE-WORK-INIT
        PERSIST-S-OK _PSTC-status
    _PSTC-store-i1 _PSTC-work-i1 PSTORE-PROVISION PERSIST-S-OK _PSTC-status
    _PSTC-store-i1 _PSTC-work-i1 PSTORE-OPEN PERSIST-S-OK _PSTC-status
    _PSTC-store-i1 PSTORE-GENERATION@ 1 = _PSTC-assert
    11 _PSTC-store-i1 _PSTC-work-i1 _PSTC-interleave-read-byte ;

: _PSTC-run  ( -- )
    0 _PSTC-fails ! 0 _PSTC-checks ! DEPTH _PSTC-depth ! 0 _PSTC-fault-at !
    _PSTC-setup
    _PSTC-single-bank-staging-reset
    _PSTC-enclosing-tail-alias
    _PSTC-cache-alias-contracts
    _PSTC-first-commit
    _PSTC-data-bank-contract
    _PSTC-build-bank1-copy
    _PSTC-direct-root-basics
    _PSTC-active-bank-geometry
    _PSTC-direct-mirror-faults
    _PSTC-store-bank-zero-only
    _PSTC-span-boundaries
    _PSTC-readback
    _PSTC-suffix-reconcile
    _PSTC-cold-open
    _PSTC-read-only
    _PSTC-tx-page-seams
    _PSTC-layer-poison
    _PSTC-tx-rewrite-faults
    _PSTC-mutation-faults
    _PSTC-root-durable-fault
    _PSTC-data-sync-fault
    _PSTC-root-maybe-faults
    _PSTC-four-store-interleave
    _PSTC-layer-uncertain
    _PSTC-cleanup-uncertain
    _PSTC-vfs @ VFS-DESTROY
    _PSTC-stack
    _PSTC-fails @ 0= IF
        ." PERSISTENCE STORE PASS " _PSTC-checks @ . CR
    ELSE
        ." PERSISTENCE STORE FAIL " _PSTC-fails @ . ." /" _PSTC-checks @ . CR
    THEN ;
