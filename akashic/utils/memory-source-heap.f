\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  memory-source-heap.f -- the machine's heap as a memory source
\ =====================================================================
\
\  MSRC-HEAP-INIT makes a caller's record a memory source
\  (memory-source.f) over the machine's heap, ALLOCATE and FREE, with no
\  budget beyond the heap's own.  Each caller keeps its own record, so
\  what one holds counts apart from another's.  It is a module of its own
\  because memory-source.f names no allocator: some of that module's
\  callers run where KDOS's heap is not loaded.
\
\  Prefix: MSRC- (public), _MSRCH- (private)
\
\  Public API:
\    MSRC-HEAP-INIT  ( m -- )
\ =====================================================================

PROVIDED akashic-memory-source-heap

REQUIRE memory-source.f

: _MSRCH-ALLOC  ( bytes context -- addr|0 )  DROP ALLOCATE IF DROP 0 THEN ;
\ KDOS FREE returns nothing.
: _MSRCH-FREE  ( addr bytes context -- )  2DROP FREE ;

\ MSRC-HEAP-INIT ( m -- )   Make M a memory source over the machine's heap.
: MSRC-HEAP-INIT  ( m -- )
    >R ['] _MSRCH-ALLOC ['] _MSRCH-FREE 0 0 R> MSRC-INIT ;
