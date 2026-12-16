\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =================================================================
\  state.f  —  Blockchain World State (Paged)
\ =================================================================
\  Megapad-64 / KDOS Forth      Prefix: ST-  / _ST-
\  Depends on: sha3.f smt.f tx.f fmt.f
\
\  Account-based world state with Sparse Merkle Tree commitment.
\  Accounts are stored in a **paged** XMEM-backed table sorted by
\  address (SHA3-256 of Ed25519 public key) for O(log n) binary-
\  search lookup.  State root is computed via the compact Patricia
\  SMT from smt.f.
\
\  Storage layout:
\    Page directory (_ST-PGDIR): _ST-MAX-PAGES × 8 bytes in RAM.
\      Each cell holds the XMEM address of a 256-entry page, or 0
\      if that page is not yet allocated.
\    Each page: 256 × 72 = 18432 bytes in XMEM, allocated on
\      demand.  A page of 256 entries preserves STARK trace
\      alignment (one page = one trace width).
\
\  Global index i  →  page = i >> 8,  slot = i AND 255.
\  No hard account ceiling — just allocate more pages.
\
\  Account entry layout (72 bytes):
\    +0   32 bytes   address      (SHA3-256 of Ed25519 public key)
\    +32   8 bytes   balance      (u64)
\    +40   8 bytes   nonce        (u64, incremented per send)
\    +48   8 bytes   staked-amt   (reserved — Phase 5 PoS)
\    +56   8 bytes   unstake-ht   (reserved — Phase 5 PoS)
\    +64   8 bytes   last-blk     (reserved — Phase 5 PoS)
\
\  Public API:
\   ST-INIT          ( -- flag )             allocate directory, init SMT
\   ST-DESTROY       ( -- )                  free all pages + SMT
\   ST-LOOKUP        ( addr -- entry | 0 )   find account by address
\   ST-CREATE        ( addr balance -- flag ) create new account
\   ST-BALANCE@      ( addr -- balance )      read balance (0 if missing)
\   ST-NONCE@        ( addr -- nonce )        read nonce (0 if missing)
\   ST-APPLY-TX      ( tx -- flag )           validate + apply tx
\   ST-VERIFY-TX     ( tx -- flag )           validate without applying
\   ST-ROOT          ( -- addr flag )         compute SMT root
\   ST-PROVE         ( addr proof buf-len -- proof-len flag )
\   ST-VERIFY-PROOF  ( key leaf proof len root -- flag )  verify proof
\   ST-ADDR-FROM-KEY ( pubkey addr -- )       SHA3-256 hash pubkey
\   ST-COUNT         ( -- n )                 number of active accounts
\   ST-ENTRY         ( idx -- addr )          raw entry by global index
\   ST-PRINT         ( -- )                   debug dump
\   ST-SNAPSHOT      ( dst -- )               copy the accounts by page
\   ST-RESTORE       ( src -- )               restore from snapshot
\   ST-SNAPSHOT-BYTES ( -- n )                bytes ST-SNAPSHOT writes now
\   ST-SNAPSHOT-LEN  ( src -- n )             a snapshot's bytes, 0 if none
\
\  Constants:
\   ST-MAX-ACCOUNTS  ( -- n )         _ST-MAX-PAGES × 256
\   ST-PAGE-ENTRIES  ( -- 256 )
\   ST-ENTRY-SIZE    ( -- 72 )
\   ST-ADDR-LEN      ( -- 32 )
\
\  *** CONVENTION: Inside DO..LOOP, never use R@ to access
\      values pushed before the loop.  Use a VARIABLE instead.
\
\  Not reentrant.
\ =================================================================

REQUIRE ../math/sha3.f
REQUIRE smt.f
REQUIRE tx.f
REQUIRE ../utils/fmt.f

PROVIDED akashic-state

\ =====================================================================
\  1. Constants
\ =====================================================================

 256 CONSTANT ST-PAGE-ENTRIES       \ entries per page — STARK aligned
  72 CONSTANT ST-ENTRY-SIZE         \ bytes per account entry
  32 CONSTANT ST-ADDR-LEN           \ address length (SHA3-256 output)

\ Page size in bytes: 256 × 72 = 18432
ST-PAGE-ENTRIES ST-ENTRY-SIZE * CONSTANT _ST-PAGE-BYTES

\ Maximum pages.  Each page = 256 accounts.
\ 256 pages = 65536 accounts (~4.6 MB XMEM).  Production minimum.
\ The paging system handles any value; XMEM-ALLOT returns 0 if full.
 256 CONSTANT _ST-MAX-PAGES

_ST-MAX-PAGES ST-PAGE-ENTRIES * CONSTANT ST-MAX-ACCOUNTS

\ Field offsets within account entry (72 bytes)
 0 CONSTANT _ST-OFF-ADDR
32 CONSTANT _ST-OFF-BAL
40 CONSTANT _ST-OFF-NONCE
48 CONSTANT _ST-OFF-STAKED        \ Phase 5 PoS — zeroed until then
56 CONSTANT _ST-OFF-UNSTAKE-H     \ Phase 5 PoS — zeroed until then
64 CONSTANT _ST-OFF-LAST-BLK      \ Phase 5 PoS — zeroed until then

\ =====================================================================
\  2. Storage
\ =====================================================================

\ Page directory: _ST-MAX-PAGES cells in RAM.
\ Each cell = 8 bytes (XMEM address of page, or 0 = unallocated).
CREATE _ST-PGDIR _ST-MAX-PAGES CELLS ALLOT

\ Number of active accounts (global count across all pages)
VARIABLE _ST-COUNT

\ SMT tree descriptor (64 bytes)
CREATE _ST-SMT 64 ALLOT

\ P14: Dirty flag — skip rebuild when state hasn't changed
VARIABLE _ST-DIRTY
-1 _ST-DIRTY !

\ Scratch buffers
CREATE _ST-HASH-A  32 ALLOT       \ sender address scratch
CREATE _ST-HASH-B  32 ALLOT       \ recipient address scratch
CREATE _ST-LEAF    32 ALLOT       \ SMT value scratch (hash of entry)

\ =====================================================================
\  3. Page management
\ =====================================================================

\ _ST-PG@ ( pg# -- xmem-addr | 0 )  Read page directory slot.
: _ST-PG@  ( pg# -- addr )
    CELLS _ST-PGDIR + @ ;

\ _ST-PG! ( xmem-addr pg# -- )  Write page directory slot.
: _ST-PG!  ( addr pg# -- )
    CELLS _ST-PGDIR + ! ;

\ _ST-PG-ALLOC ( pg# -- addr | 0 )  Allocate a new page.
\   Returns XMEM address of the new page, or 0 if XMEM full.
\   Zeroes the page.  Stores pointer in directory.
: _ST-PG-ALLOC  ( pg# -- addr )
    DUP _ST-PG@ ?DUP IF NIP EXIT THEN   \ already allocated
    _ST-PAGE-BYTES XMEM-ALLOT
    DUP 0= IF NIP EXIT THEN             \ XMEM exhausted
    DUP ROT _ST-PG!
    DUP _ST-PAGE-BYTES 0 FILL ;

\ _ST-PG-ENSURE ( pg# -- addr | 0 )
\   Return page base, allocating if needed.
: _ST-PG-ENSURE  ( pg# -- addr )
    DUP _ST-PG@ ?DUP IF NIP EXIT THEN
    _ST-PG-ALLOC ;

\ =====================================================================
\  4. Entry addressing (paged)
\ =====================================================================

\ _ST-ENTRY ( idx -- addr )
\   Global index → entry XMEM address.
\   Page = idx >> 8, slot = idx AND 255.
\   Allocates page on demand.  Returns 0 if allocation fails.
VARIABLE _st-ent-pg
VARIABLE _st-ent-slot

: _ST-ENTRY  ( idx -- addr )
    DUP 8 RSHIFT _st-ent-pg !
    255 AND _st-ent-slot !
    _st-ent-pg @ _ST-PG-ENSURE
    DUP 0= IF EXIT THEN
    _st-ent-slot @ ST-ENTRY-SIZE * + ;

\ _ST-ADDR-AT ( idx -- addr )  Address field (offset 0).
: _ST-ADDR-AT  ( idx -- addr )
    _ST-ENTRY ;

\ _ST-BAL-AT ( idx -- addr )  Balance field address.
: _ST-BAL-AT  ( idx -- addr )
    _ST-ENTRY _ST-OFF-BAL + ;

\ _ST-NONCE-AT ( idx -- addr )  Nonce field address.
: _ST-NONCE-AT  ( idx -- addr )
    _ST-ENTRY _ST-OFF-NONCE + ;

\ _ST-STAKED-AT ( idx -- addr )  Staked-amount field address.
: _ST-STAKED-AT  ( idx -- addr )
    _ST-ENTRY _ST-OFF-STAKED + ;

\ _ST-UNSTAKE-AT ( idx -- addr )  Unstake-height field address.
: _ST-UNSTAKE-AT  ( idx -- addr )
    _ST-ENTRY _ST-OFF-UNSTAKE-H + ;

\ _ST-LASTBLK-AT ( idx -- addr )  Last-block field address.
: _ST-LASTBLK-AT  ( idx -- addr )
    _ST-ENTRY _ST-OFF-LAST-BLK + ;

\ =====================================================================
\  5. Address comparison
\ =====================================================================

VARIABLE _ST-CMP-A
VARIABLE _ST-CMP-B

: _ST-ADDR-CMP  ( a b -- n )
    _ST-CMP-B !  _ST-CMP-A !
    ST-ADDR-LEN 0 ?DO
        _ST-CMP-A @ I + C@
        _ST-CMP-B @ I + C@
        2DUP < IF 2DROP -1 UNLOOP EXIT THEN
             > IF  1 UNLOOP EXIT THEN
    LOOP
    0 ;

\ =====================================================================
\  6. Binary search (global index across pages)
\ =====================================================================

VARIABLE _ST-BS-LO
VARIABLE _ST-BS-HI
VARIABLE _ST-BS-MID
VARIABLE _ST-BS-KEY

: _ST-BSEARCH  ( addr -- idx flag )
    _ST-BS-KEY !
    0 _ST-BS-LO !
    _ST-COUNT @ _ST-BS-HI !
    BEGIN
        _ST-BS-LO @ _ST-BS-HI @ <
    WHILE
        _ST-BS-LO @ _ST-BS-HI @ + 1 RSHIFT _ST-BS-MID !
        _ST-BS-KEY @ _ST-BS-MID @ _ST-ADDR-AT _ST-ADDR-CMP
        DUP 0= IF
            DROP _ST-BS-MID @ -1 EXIT
        THEN
        0< IF
            _ST-BS-MID @ _ST-BS-HI !
        ELSE
            _ST-BS-MID @ 1+ _ST-BS-LO !
        THEN
    REPEAT
    _ST-BS-LO @ 0 ;

\ =====================================================================
\  7. Cross-page shift-right
\ =====================================================================
\  _ST-SHIFT-RIGHT ( idx -- )
\    Move entries [idx..count-1] to [idx+1..count].
\    Works across page boundaries by copying one entry at a time
\    from count-1 down to idx.

VARIABLE _ST-SH-I
VARIABLE _ST-SH-IDX

: _ST-SHIFT-RIGHT  ( idx -- )
    _ST-SH-IDX !
    _ST-COUNT @ _ST-SH-IDX @ <= IF EXIT THEN
    \ Ensure the target page for the new last entry exists
    _ST-COUNT @ 8 RSHIFT _ST-PG-ENSURE DROP
    \ Copy backwards: entry[i] ← entry[i-1]  for i = count down to idx+1
    _ST-COUNT @ _ST-SH-I !
    BEGIN
        _ST-SH-I @ _ST-SH-IDX @ >
    WHILE
        _ST-SH-I @ 1- _ST-ENTRY
        _ST-SH-I @ _ST-ENTRY
        ST-ENTRY-SIZE CMOVE
        _ST-SH-I @ 1- _ST-SH-I !
    REPEAT ;

\ =====================================================================
\  8. SMT rebuild
\ =====================================================================

VARIABLE _st-rb-i   \ loop variable for rebuild — avoids R@-in-DO
VARIABLE _st-rb-ok  \ P13: error propagation flag

: _ST-REBUILD-TREE  ( -- flag )
    _ST-DIRTY @ 0= IF -1 EXIT THEN   \ P14: not dirty → skip rebuild
    _ST-SMT SMT-DESTROY
    _ST-SMT SMT-INIT DROP
    -1 _st-rb-ok !
    _ST-COUNT @ 0 ?DO
        I _ST-ENTRY ST-ENTRY-SIZE _ST-LEAF SHA3-256-HASH
        I _ST-ADDR-AT _ST-LEAF _ST-SMT SMT-INSERT 0= IF
            0 _st-rb-ok !  LEAVE
        THEN
    LOOP
    _st-rb-ok @ IF 0 _ST-DIRTY ! THEN
    _st-rb-ok @ ;

\ =====================================================================
\  9. ST-INIT — zero directory, init SMT
\ =====================================================================

: ST-INIT  ( -- flag )
    _ST-PGDIR _ST-MAX-PAGES CELLS 0 FILL
    0 _ST-COUNT !
    -1 _ST-DIRTY !
    _ST-SMT SMT-INIT ;

\ ST-DESTROY — free all pages + SMT
VARIABLE _st-destr-i   \ loop variable for destroy

: ST-DESTROY  ( -- )
    _ST-MAX-PAGES 0 ?DO
        I _ST-PG@ ?DUP IF
            _ST-PAGE-BYTES XMEM-FREE-BLOCK
            0 I _ST-PG!
        THEN
    LOOP
    _ST-SMT SMT-DESTROY
    0 _ST-COUNT ! ;

\ =====================================================================
\  10. ST-LOOKUP — find account by address
\ =====================================================================

: ST-LOOKUP  ( addr -- entry | 0 )
    _ST-BSEARCH IF
        _ST-ENTRY
    ELSE
        DROP 0
    THEN ;

\ =====================================================================
\  11. ST-ADDR-FROM-KEY — hash public key to account address
\ =====================================================================

VARIABLE _ST-AFK-DST

: ST-ADDR-FROM-KEY  ( pubkey addr -- )
    _ST-AFK-DST !
    ED25519-KEY-LEN _ST-AFK-DST @ SHA3-256-HASH ;

\ =====================================================================
\  12. ST-CREATE — create new account with initial balance
\ =====================================================================

VARIABLE _ST-CR-ADDR
VARIABLE _ST-CR-BAL
VARIABLE _ST-CR-IDX

: ST-CREATE  ( addr balance -- flag )
    _ST-CR-BAL !
    _ST-CR-ADDR !
    \ Check capacity (soft limit: max pages × 256)
    _ST-COUNT @ ST-MAX-ACCOUNTS >= IF 0 EXIT THEN
    \ Ensure page for potential new entry exists
    _ST-COUNT @ 8 RSHIFT _ST-MAX-PAGES >= IF 0 EXIT THEN
    \ Check for duplicate
    _ST-CR-ADDR @ _ST-BSEARCH IF
        DROP 0 EXIT
    THEN
    _ST-CR-IDX !
    \ Shift entries right (cross-page)
    _ST-CR-IDX @ _ST-SHIFT-RIGHT
    \ Zero the new slot
    _ST-CR-IDX @ _ST-ENTRY ST-ENTRY-SIZE 0 FILL
    \ Write address
    _ST-CR-ADDR @ _ST-CR-IDX @ _ST-ENTRY ST-ADDR-LEN CMOVE
    \ Write balance
    _ST-CR-BAL @ _ST-CR-IDX @ _ST-BAL-AT !
    \ Increment count
    _ST-COUNT @ 1+ _ST-COUNT !
    -1 _ST-DIRTY !
    -1 ;

\ =====================================================================
\  13. Public accessors
\ =====================================================================

: ST-COUNT  ( -- n )  _ST-COUNT @ ;

: ST-ENTRY  ( idx -- addr )  _ST-ENTRY ;

: ST-BALANCE@  ( addr -- balance )
    ST-LOOKUP DUP 0= IF EXIT THEN
    _ST-OFF-BAL + @ ;

: ST-NONCE@  ( addr -- nonce )
    ST-LOOKUP DUP 0= IF EXIT THEN
    _ST-OFF-NONCE + @ ;

: ST-STAKED@  ( addr -- amount )
    ST-LOOKUP DUP 0= IF EXIT THEN
    _ST-OFF-STAKED + @ ;

: ST-UNSTAKE-H@  ( addr -- height )
    ST-LOOKUP DUP 0= IF EXIT THEN
    _ST-OFF-UNSTAKE-H + @ ;

\ =====================================================================
\  14. ST-ROOT — compute and return 32-byte SMT root
\ =====================================================================

: ST-ROOT  ( -- addr flag )
    _ST-REBUILD-TREE 0= IF
        _ST-LEAF 32 0 FILL _ST-LEAF 0 EXIT
    THEN
    _ST-SMT SMT-ROOT -1 ;

\ =====================================================================
\  15. ST-VERIFY-TX — validate transaction against current state
\ =====================================================================

VARIABLE _ST-VT-TX
VARIABLE _ST-VT-SE

: ST-VERIFY-TX  ( tx -- flag )
    _ST-VT-TX !
    _ST-VT-TX @ TX-VERIFY 0= IF 0 EXIT THEN
    _ST-VT-TX @ TX-FROM@ ED25519-KEY-LEN _ST-HASH-A SHA3-256-HASH
    _ST-HASH-A ST-LOOKUP DUP 0= IF EXIT THEN
    _ST-VT-SE !
    _ST-VT-TX @ TX-NONCE@
    _ST-VT-SE @ _ST-OFF-NONCE + @ <> IF 0 EXIT THEN
    _ST-VT-SE @ _ST-OFF-BAL + @
    _ST-VT-TX @ TX-AMOUNT@ < IF 0 EXIT THEN
    -1 ;

\ =====================================================================
\  16. Staking extension + height tracking
\ =====================================================================

VARIABLE _ST-CUR-HEIGHT
0 _ST-CUR-HEIGHT !

VARIABLE _ST-LOCK-PERIOD
64 _ST-LOCK-PERIOD !

: ST-SET-HEIGHT  ( h -- )  _ST-CUR-HEIGHT ! ;

\ _ST-TX-EXT ( tx sender-idx -- flag )
\   data[0]=3: stake. Transfer tx-amount from balance → staked.
\   data[0]=4: unstake. Transfer staked → balance after lock period.
VARIABLE _st-ext-tx
VARIABLE _st-ext-si
VARIABLE _st-ext-amt

: _ST-TX-EXT  ( tx sender-idx -- flag )
    _st-ext-si !  _st-ext-tx !
    _st-ext-tx @ TX-DATA@ C@      ( type-byte )
    DUP 3 = IF
        \ ---- STAKE ----
        DROP
        _st-ext-tx @ TX-AMOUNT@ _st-ext-amt !
        \ Balance >= amount?
        _st-ext-si @ _ST-BAL-AT @ _st-ext-amt @ < IF 0 EXIT THEN
        \ Amount > 0?
        _st-ext-amt @ 0= IF 0 EXIT THEN
        \ Debit balance
        _st-ext-si @ _ST-BAL-AT DUP @ _st-ext-amt @ - SWAP !
        \ Credit staked
        _st-ext-si @ _ST-STAKED-AT DUP @ _st-ext-amt @ + SWAP !
        \ Record unstake height (current + lock period)
        _ST-CUR-HEIGHT @ _ST-LOCK-PERIOD @ +
        _st-ext-si @ _ST-UNSTAKE-AT !
        \ Record last-block
        _ST-CUR-HEIGHT @ _st-ext-si @ _ST-LASTBLK-AT !
        -1 EXIT
    THEN
    DUP 4 = IF
        \ ---- UNSTAKE ----
        DROP
        \ Must have staked amount > 0
        _st-ext-si @ _ST-STAKED-AT @ DUP 0= IF DROP 0 EXIT THEN
        _st-ext-amt !
        \ Lock period must have elapsed
        _ST-CUR-HEIGHT @
        _st-ext-si @ _ST-UNSTAKE-AT @ < IF 0 EXIT THEN
        \ Credit balance
        _st-ext-si @ _ST-BAL-AT DUP @ _st-ext-amt @ + SWAP !
        \ Zero staked fields
        0 _st-ext-si @ _ST-STAKED-AT !
        0 _st-ext-si @ _ST-UNSTAKE-AT !
        _ST-CUR-HEIGHT @ _st-ext-si @ _ST-LASTBLK-AT !
        -1 EXIT
    THEN
    \ Unknown extension type
    DROP 0 ;

VARIABLE _ST-TX-EXT-XT
' _ST-TX-EXT _ST-TX-EXT-XT !

\ =====================================================================
\  17. ST-APPLY-TX — validate and apply transaction to state
\ =====================================================================
\  ST-APPLY-TX verifies the signature and hands the transaction to
\  _ST-APPLY-VERIFIED, which makes every other check and applies it.
\  block.f calls _ST-APPLY-VERIFIED itself for a block's transactions,
\  whose signatures BLK-VERIFY has verified, so an append verifies each
\  signature once.

VARIABLE _ST-AT-TX
VARIABLE _ST-AT-S-IDX
VARIABLE _ST-AT-R-IDX
VARIABLE _ST-AT-AMT
VARIABLE _ST-AT-SELF
VARIABLE _ST-AT-R-NEW
VARIABLE _ST-AT-RBAL

\ _ST-APPLY-VERIFIED ( tx -- flag )
\   Everything ST-APPLY-TX checks and applies after the signature, for a
\   transaction whose signature the caller has verified with TX-VERIFY.
: _ST-APPLY-VERIFIED  ( tx -- flag )
    _ST-AT-TX !
    0 _ST-AT-R-NEW !

    \ 2. Hash sender pubkey -> address
    _ST-AT-TX @ TX-FROM@ ED25519-KEY-LEN _ST-HASH-A SHA3-256-HASH

    \ 3. Sender must exist
    _ST-HASH-A _ST-BSEARCH 0= IF DROP 0 EXIT THEN
    _ST-AT-S-IDX !

    \ 4. Nonce must match
    _ST-AT-TX @ TX-NONCE@
    _ST-AT-S-IDX @ _ST-NONCE-AT @ <> IF 0 EXIT THEN

    \ 4b. Extension dispatch for staking tx types
    _ST-AT-TX @ TX-DATA-LEN@ 1 >= IF
        _ST-AT-TX @ TX-DATA@ C@ 3 >= IF
            _ST-AT-TX @ _ST-AT-S-IDX @ _ST-TX-EXT-XT @ EXECUTE
            DUP IF
                _ST-AT-S-IDX @ _ST-NONCE-AT DUP @ 1+ SWAP !
                -1 _ST-DIRTY !
            THEN
            EXIT
        THEN
    THEN

    \ 5. Balance >= amount
    _ST-AT-TX @ TX-AMOUNT@ _ST-AT-AMT !
    _ST-AT-S-IDX @ _ST-BAL-AT @
    _ST-AT-AMT @ < IF 0 EXIT THEN

    \ 6. Hash recipient pubkey -> address
    _ST-AT-TX @ TX-TO@ ED25519-KEY-LEN _ST-HASH-B SHA3-256-HASH

    \ 7. Self-transfer?
    _ST-HASH-A _ST-HASH-B _ST-ADDR-CMP 0= _ST-AT-SELF !
    _ST-AT-SELF @ IF
        _ST-AT-S-IDX @ _ST-NONCE-AT DUP @ 1+ SWAP !
        -1 _ST-DIRTY !
        -1 EXIT
    THEN

    \ 8. Look up recipient
    _ST-HASH-B _ST-BSEARCH IF
        _ST-AT-R-IDX !
        \ 9. Check credit overflow
        _ST-AT-R-IDX @ _ST-BAL-AT @ _ST-AT-RBAL !
        _ST-AT-RBAL @ _ST-AT-AMT @ +
        _ST-AT-RBAL @ < IF 0 EXIT THEN
    ELSE
        _ST-AT-R-IDX !
        _ST-COUNT @ ST-MAX-ACCOUNTS >= IF 0 EXIT THEN
        _ST-COUNT @ 8 RSHIFT _ST-MAX-PAGES >= IF 0 EXIT THEN
        -1 _ST-AT-R-NEW !
    THEN

    \ --- All checks passed — apply mutations ---

    \ 10. Create recipient if new
    _ST-AT-R-NEW @ IF
        _ST-AT-R-IDX @ _ST-AT-S-IDX @ <= IF
            _ST-AT-S-IDX @ 1+ _ST-AT-S-IDX !
        THEN
        _ST-AT-R-IDX @ _ST-SHIFT-RIGHT
        _ST-AT-R-IDX @ _ST-ENTRY ST-ENTRY-SIZE 0 FILL
        _ST-HASH-B _ST-AT-R-IDX @ _ST-ENTRY ST-ADDR-LEN CMOVE
        _ST-COUNT @ 1+ _ST-COUNT !
    THEN

    \ 11. Debit sender
    _ST-AT-S-IDX @ _ST-BAL-AT DUP @ _ST-AT-AMT @ - SWAP !

    \ 12. Credit recipient
    _ST-AT-R-IDX @ _ST-BAL-AT DUP @ _ST-AT-AMT @ + SWAP !

    \ 13. Increment sender nonce
    _ST-AT-S-IDX @ _ST-NONCE-AT DUP @ 1+ SWAP !

    -1 _ST-DIRTY !
    -1 ;

: ST-APPLY-TX  ( tx -- flag )
    \ 1. Verify signature
    DUP TX-VERIFY 0= IF DROP 0 EXIT THEN
    _ST-APPLY-VERIFIED ;

\ =====================================================================
\  18. ST-PRINT — debug dump
\ =====================================================================

: ST-PRINT  ( -- )
    ." === State: " ST-COUNT . ." accounts ===" CR
    ST-COUNT 0 ?DO
        ."  [" I . ." ] addr="
        I _ST-ADDR-AT 8 FMT-.HEX ." .."
        ."  bal=" I _ST-BAL-AT @ .
        ."  n=" I _ST-NONCE-AT @ .
        CR
    LOOP ;

\ =====================================================================
\  19. ST-SNAPSHOT / ST-RESTORE — the accounts by page
\ =====================================================================
\  A snapshot holds the accounts and nothing of where they lie in memory,
\  so it restores into any state, in the session that took it or in a
\  later one that loads it from disk:
\    +0:  8 bytes — the account count
\    +8:  8 bytes — n, the pages the accounts fill: count / 256, rounded up
\    +16: n × _ST-PAGE-BYTES — pages 0 to n-1, in order
\  ST-SNAPSHOT-SIZE is the largest, every page full: 16 + _ST-MAX-PAGES
\  × _ST-PAGE-BYTES, 4,718,608 bytes at 256 pages.  ST-SNAPSHOT-BYTES is
\  the present state's.
\
\  A page, once allocated, stays with the state until ST-DESTROY.  A
\  restore to fewer accounts keeps the pages past them for the state to
\  grow into again, so undoing a block that added a page loses nothing,
\  and a restore allocates only pages the state has never had, as when
\  it loads a snapshot another session saved.

16 _ST-MAX-PAGES _ST-PAGE-BYTES * + CONSTANT ST-SNAPSHOT-SIZE

\ _ST-PAGES-FOR ( count -- n )  The pages count accounts fill.
: _ST-PAGES-FOR  ( count -- n )
    ST-PAGE-ENTRIES 1- + 8 RSHIFT ;

\ ST-SNAPSHOT-BYTES ( -- n )  The bytes ST-SNAPSHOT writes now.
: ST-SNAPSHOT-BYTES  ( -- n )
    _ST-COUNT @ _ST-PAGES-FOR _ST-PAGE-BYTES * 16 + ;

\ ST-SNAPSHOT-LEN ( src -- n )
\   The bytes the snapshot at src holds, by its header, or 0 when the
\   header is no snapshot's: more accounts than the state can hold, or a
\   page count that is not its accounts'.
: ST-SNAPSHOT-LEN  ( src -- n )
    DUP @ ST-MAX-ACCOUNTS U> IF DROP 0 EXIT THEN
    DUP @ _ST-PAGES-FOR                ( src n )
    SWAP 8 + @ OVER <> IF DROP 0 EXIT THEN
    _ST-PAGE-BYTES * 16 + ;

VARIABLE _st-snap-ptr
VARIABLE _st-snap-n

: ST-SNAPSHOT  ( dst -- )
    _st-snap-ptr !
    _ST-COUNT @ _st-snap-ptr @ !
    _ST-COUNT @ _ST-PAGES-FOR _st-snap-n !
    _st-snap-n @ _st-snap-ptr @ 8 + !
    _st-snap-n @ 0 ?DO
        I _ST-PG@
        _st-snap-ptr @ 16 + I _ST-PAGE-BYTES * +
        _ST-PAGE-BYTES CMOVE
    LOOP ;

\ ST-RESTORE ( src -- )
\   Make the accounts the snapshot's.  Each page the snapshot fills is
\   the state's own, allocated if the state lacks it, and the pages past
\   them stay as they are.  A snapshot from outside the session, as
\   PST-LOAD-STATE reads one, is checked with ST-SNAPSHOT-LEN first.
: ST-RESTORE  ( src -- )
    _st-snap-ptr !
    _st-snap-ptr @ 8 + @ _st-snap-n !
    _st-snap-n @ 0 ?DO
        _st-snap-ptr @ 16 + I _ST-PAGE-BYTES * +
        I _ST-PG-ENSURE
        _ST-PAGE-BYTES CMOVE
    LOOP
    _st-snap-ptr @ @ _ST-COUNT !
    -1 _ST-DIRTY ! ;                  \ the tree no longer describes the state

\ =====================================================================
\  20. ST-PROVE / ST-VERIFY-PROOF
\ =====================================================================

: ST-PROVE  ( addr proof buf-len -- proof-len flag )
    ROT                          \ proof buf-len addr
    _ST-REBUILD-TREE 0= IF
        2DROP DROP 0 0 EXIT
    THEN
    ROT ROT                      \ addr proof buf-len
    _ST-SMT SMT-PROVE ;

: ST-VERIFY-PROOF  ( key leaf proof len root -- flag )
    SMT-VERIFY ;

\ =====================================================================
\  21. Concurrency guard
\ =====================================================================

[DEFINED] GUARDED [IF] GUARDED [IF]
REQUIRE ../concurrency/guard.f
GUARD _st-guard

' ST-INIT           CONSTANT _st-init-xt
' ST-DESTROY        CONSTANT _st-dest-xt
' ST-LOOKUP         CONSTANT _st-lookup-xt
' ST-CREATE         CONSTANT _st-create-xt
' ST-BALANCE@       CONSTANT _st-bal-xt
' ST-NONCE@         CONSTANT _st-nonce-xt
' ST-STAKED@        CONSTANT _st-stk-xt
' ST-UNSTAKE-H@     CONSTANT _st-ush-xt
' ST-APPLY-TX       CONSTANT _st-apply-xt
' _ST-APPLY-VERIFIED CONSTANT _st-apply-verified-xt
' ST-VERIFY-TX      CONSTANT _st-verify-xt
' ST-ROOT           CONSTANT _st-root-xt
' ST-PROVE          CONSTANT _st-prove-xt
' ST-VERIFY-PROOF   CONSTANT _st-vfyp-xt
' ST-ADDR-FROM-KEY  CONSTANT _st-afk-xt
' ST-SET-HEIGHT     CONSTANT _st-seth-xt
' ST-SNAPSHOT       CONSTANT _st-snap-xt
' ST-RESTORE        CONSTANT _st-rest-xt

: ST-INIT           _st-init-xt    _st-guard WITH-GUARD ;
: ST-DESTROY        _st-dest-xt   _st-guard WITH-GUARD ;
: ST-LOOKUP         _st-lookup-xt  _st-guard WITH-GUARD ;
: ST-CREATE         _st-create-xt  _st-guard WITH-GUARD ;
: ST-BALANCE@       _st-bal-xt     _st-guard WITH-GUARD ;
: ST-NONCE@         _st-nonce-xt   _st-guard WITH-GUARD ;
: ST-STAKED@        _st-stk-xt    _st-guard WITH-GUARD ;
: ST-UNSTAKE-H@     _st-ush-xt    _st-guard WITH-GUARD ;
: ST-APPLY-TX       _st-apply-xt   _st-guard WITH-GUARD ;
\ block.f applies verified transactions through _ST-APPLY-VERIFIED, which
\ changes the state as ST-APPLY-TX does, so it takes the same guard.
: _ST-APPLY-VERIFIED _st-apply-verified-xt _st-guard WITH-GUARD ;
: ST-VERIFY-TX      _st-verify-xt  _st-guard WITH-GUARD ;
: ST-ROOT           _st-root-xt    _st-guard WITH-GUARD ;
: ST-PROVE          _st-prove-xt   _st-guard WITH-GUARD ;
: ST-VERIFY-PROOF   _st-vfyp-xt   _st-guard WITH-GUARD ;
: ST-ADDR-FROM-KEY  _st-afk-xt    _st-guard WITH-GUARD ;
: ST-SET-HEIGHT     _st-seth-xt   _st-guard WITH-GUARD ;
: ST-SNAPSHOT       _st-snap-xt    _st-guard WITH-GUARD ;
: ST-RESTORE        _st-rest-xt    _st-guard WITH-GUARD ;
[THEN] [THEN]

\ =====================================================================
\  Done.
\ =====================================================================
