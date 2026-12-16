\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  akashic/utils/clipboard.f — Clipboard History for KDOS
\ =====================================================================
\
\  A general-purpose clipboard that keeps every copy while memory
\  allows.  Each entry's bytes live in their own XMEM (extended memory)
\  block, keeping precious Bank 0 heap / dictionary space free, and the
\  entries' descriptors in a table on the heap that grows with them.
\
\  Entries are indexed most-recent-first: entry 0 is the latest copy,
\  entry 1 the copy before it, and so on.  When a copy finds no memory
\  for its bytes or its descriptor, the oldest entries go, one at a time,
\  until it fits; a copy that memory cannot hold even with the history
\  empty is refused.  Every entry's bytes are wiped before they are
\  freed, since a copy may hold a passphrase or a key.
\
\  Clipboard content is untyped bytes — the caller decides semantics.
\  Zero-copy paste: CLIP-PASTE returns a direct XMEM pointer, valid
\  until that entry is dropped, cleared, or freed to make room.
\
\  Entry descriptor (3 cells = 24 bytes), in a record table, oldest
\  first:
\    +0   addr     XMEM pointer to content (or 0 if empty)
\    +8   len      Content length in bytes
\    +16  cap      Allocated capacity in bytes (XMEM block size)
\
\  Capacities are rounded up to 64-byte boundaries (XMEM tile
\  alignment), 64 bytes at least.
\
\  Prefix: CLIP-  (public API)
\          _CLIP- (internal helpers)
\
\  Load with:   REQUIRE clipboard.f
\  Dependencies: XMEM-ALLOT?, XMEM-FREE-BLOCK (KDOS §1.14),
\                record-table.f

PROVIDED akashic-clipboard

REQUIRE record-table.f

\ =====================================================================
\  1. The history
\ =====================================================================

24 CONSTANT _CLIP-SLOT-SZ             \ bytes per entry descriptor

\ The entries, oldest first: a record table the module keeps.
CREATE _CLIP-SLOTS RTAB-SIZE ALLOT
_CLIP-SLOTS RTAB-SIZE 0 FILL

\ =====================================================================
\  2. Internal helpers
\ =====================================================================

\ _CLIP-SLOT ( physical-idx -- slot-addr )
\   The descriptor of table entry INDEX, oldest first.
: _CLIP-SLOT  ( idx -- addr )
    _CLIP-SLOTS _CLIP-SLOT-SZ RTAB-NTH ;

\ _CLIP-PHYS ( logical -- physical )
\   A logical index (0 = most recent) as a table index.
: _CLIP-PHYS  ( logical -- physical )
    _CLIP-SLOTS RTAB-COUNT@ 1- SWAP - ;

\ Slot field accessors — each returns the address of the field
\ within a slot, suitable for @ or !.

\ _CLIP-S-ADDR ( slot -- addr-field )   XMEM content pointer
: _CLIP-S-ADDR  ( slot -- a )  ;
\ _CLIP-S-LEN  ( slot -- len-field )    content length
: _CLIP-S-LEN   ( slot -- a )  8 + ;
\ _CLIP-S-CAP  ( slot -- cap-field )    allocated capacity
: _CLIP-S-CAP   ( slot -- a )  16 + ;

\ _CLIP-FREE-SLOT ( slot-addr -- )
\   Wipe and free the XMEM block of a slot (if any) and zero its fields.
: _CLIP-FREE-SLOT  ( slot -- )
    DUP @ ?DUP IF                      \ has a buffer?
        DUP 2 PICK _CLIP-S-CAP @ 0 FILL
        OVER _CLIP-S-CAP @ XMEM-FREE-BLOCK
    THEN
    0 OVER !  0 OVER 8 + !  0 SWAP 16 + ! ;

\ _CLIP-MIN-CAP ( len -- cap )
\   Compute minimum allocation capacity.  Round up to the next
\   64-byte boundary (XMEM tile alignment).  Minimum 64.
: _CLIP-MIN-CAP  ( len -- cap )
    63 + -64 AND
    DUP 64 < IF DROP 64 THEN ;

\ _CLIP-SHED ( -- flag )
\   Frees the oldest entry to give its memory to a new copy; false when
\   the history is empty.
: _CLIP-SHED  ( -- flag )
    _CLIP-SLOTS RTAB-COUNT@ 0= IF 0 EXIT THEN
    0 _CLIP-SLOT _CLIP-FREE-SLOT
    0 _CLIP-SLOTS _CLIP-SLOT-SZ RTAB-DELETE -1 ;

\ =====================================================================
\  3. Public API — Core Operations
\ =====================================================================

\ CLIP-INIT ( -- )
\   Reset the clipboard to empty, wiping and freeing every entry and
\   the table.
: CLIP-INIT  ( -- )
    _CLIP-SLOTS RTAB-COUNT@ 0 ?DO
        I _CLIP-SLOT _CLIP-FREE-SLOT
    LOOP
    _CLIP-SLOTS _CLIP-SLOT-SZ RTAB-FREE ;

\ CLIP-COUNT ( -- n )
\   Number of entries held.
: CLIP-COUNT  ( -- n )
    _CLIP-SLOTS RTAB-COUNT@ ;

\ CLIP-EMPTY? ( -- flag )
\   True if the clipboard has no entries.
: CLIP-EMPTY?  ( -- flag )
    CLIP-COUNT 0= ;

\ -----------------------------------------------------------------
\  CLIP-COPY — add a new entry
\ -----------------------------------------------------------------

\ Scratch variables for CLIP-COPY (Core-0 single-threaded pattern)
VARIABLE _CLIP-SRC                     \ source address
VARIABLE _CLIP-LEN                     \ source length
VARIABLE _CLIP-NEW                     \ the new entry's XMEM block
VARIABLE _CLIP-NEWCAP                  \ and its capacity

\ _CLIP-TAKE-BLOCK ( -- flag )
\   An XMEM block for _CLIP-LEN bytes in _CLIP-NEW, freeing the oldest
\   entries while memory refuses it; none for an empty copy.  False when
\   even an empty history leaves no room.
: _CLIP-TAKE-BLOCK  ( -- flag )
    0 _CLIP-NEW !  0 _CLIP-NEWCAP !
    _CLIP-LEN @ 0= IF -1 EXIT THEN
    _CLIP-LEN @ _CLIP-MIN-CAP _CLIP-NEWCAP !
    BEGIN
        _CLIP-NEWCAP @ XMEM-ALLOT? 0= IF _CLIP-NEW ! -1 EXIT THEN
        DROP _CLIP-SHED 0=
    UNTIL 0 ;

\ _CLIP-TAKE-SLOT ( -- flag )
\   Room in the table for one more entry, freeing the oldest entries
\   while memory refuses it.
: _CLIP-TAKE-SLOT  ( -- flag )
    BEGIN
        _CLIP-SLOTS _CLIP-SLOT-SZ RTAB-RESERVE 0= IF -1 EXIT THEN
        _CLIP-SHED 0=
    UNTIL 0 ;

\ CLIP-COPY ( addr len -- ior )
\   Add a copy of the LEN bytes at ADDR as the most recent entry.  When
\   memory refuses the copy, the oldest entries are freed until it fits.
\   Returns 0 on success, -1 when memory cannot hold the copy even with
\   the history empty.  Zero-length copies are allowed (stores an empty
\   entry).
: CLIP-COPY  ( addr len -- ior )
    _CLIP-LEN !  _CLIP-SRC !
    _CLIP-TAKE-BLOCK 0= IF -1 EXIT THEN
    _CLIP-TAKE-SLOT 0= IF
        _CLIP-NEW @ ?DUP IF _CLIP-NEWCAP @ XMEM-FREE-BLOCK THEN
        -1 EXIT
    THEN
    _CLIP-NEW @ ?DUP IF _CLIP-SRC @ SWAP _CLIP-LEN @ CMOVE THEN
    _CLIP-SLOTS RTAB-COUNT@ _CLIP-SLOTS _CLIP-SLOT-SZ RTAB-INSERT
    _CLIP-NEW @ OVER !
    _CLIP-LEN @ OVER _CLIP-S-LEN !
    _CLIP-NEWCAP @ SWAP _CLIP-S-CAP !
    0 ;

\ =====================================================================
\  4. Public API — Paste / Query
\ =====================================================================

\ CLIP-PASTE ( -- addr len )
\   Return the most recent clipboard entry (logical entry 0).
\   Returns 0 0 if the clipboard is empty.
\   The returned XMEM pointer is valid until that entry is dropped,
\   cleared, or freed to make room for a later copy.
: CLIP-PASTE  ( -- addr len )
    CLIP-EMPTY? IF 0 0 EXIT THEN
    0 _CLIP-PHYS _CLIP-SLOT
    DUP @  SWAP _CLIP-S-LEN @ ;

\ CLIP-PASTE-N ( n -- addr len )
\   Return the Nth most recent entry (0 = most recent).
\   Returns 0 0 if n >= CLIP-COUNT.
: CLIP-PASTE-N  ( n -- addr len )
    DUP 0< OVER CLIP-COUNT >= OR IF DROP 0 0 EXIT THEN
    _CLIP-PHYS _CLIP-SLOT
    DUP @  SWAP _CLIP-S-LEN @ ;

\ CLIP-LEN ( -- n )
\   Length of the most recent entry in bytes.  0 if empty.
: CLIP-LEN  ( -- n )
    CLIP-EMPTY? IF 0 EXIT THEN
    0 _CLIP-PHYS _CLIP-SLOT _CLIP-S-LEN @ ;

\ CLIP-DROP ( -- )
\   Discard the most recent entry, wiping and freeing its XMEM block.
\   No-op if empty.
: CLIP-DROP  ( -- )
    CLIP-EMPTY? IF EXIT THEN
    0 _CLIP-PHYS DUP _CLIP-SLOT _CLIP-FREE-SLOT
    _CLIP-SLOTS _CLIP-SLOT-SZ RTAB-DELETE ;

\ =====================================================================
\  5. Public API — Lifecycle
\ =====================================================================

\ CLIP-CLEAR ( -- )
\   Free all XMEM entries and reset the clipboard to empty.
: CLIP-CLEAR  ( -- )
    CLIP-INIT ;

\ CLIP-DESTROY ( -- )
\   Teardown — free all XMEM entries.  Call on application exit.
: CLIP-DESTROY  ( -- )
    CLIP-INIT ;

\ =====================================================================
\  6. Diagnostics
\ =====================================================================

\ .CLIP ( -- )
\   Print the clipboard's entries to the console, newest first.
: .CLIP  ( -- )
    ." Clipboard: count=" CLIP-COUNT . CR
    CLIP-COUNT 0 ?DO
        ."   [" I . ." ] "
        I _CLIP-PHYS _CLIP-SLOT
        ." addr=" DUP @ .
        ." len="  DUP _CLIP-S-LEN @ .
        ." cap="  _CLIP-S-CAP @ . CR
    LOOP ;
