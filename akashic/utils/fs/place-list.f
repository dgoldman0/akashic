\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  place-list.f - The entries of a folder of a place
\ =====================================================================
\  Megapad-64 / KDOS Forth      Prefix: PLACE- / _PLL-
\
\  A store that keeps one file for each of its records finds them by
\  listing its folder.  PLACE-LIST walks the entries of the folder PATH
\  names in PLACE, in the volume's order, and calls XT with each entry's
\  name, its type (VFS-T-FILE, VFS-T-DIR, ...) and DATA, until XT answers
\  false.  The walk is one VFS transaction, so it sees the folder as it is
\  at one moment.  XT gets the name in the volume's memory, valid for the
\  call, and must not use the volume.  A folder that is not there lists
\  nothing.
\
\  Public API:
\    PLACE-LIST  ( path-a path-u place xt data -- ior )
\ =====================================================================

PROVIDED akashic-place-list

REQUIRE places.f

VARIABLE _PLL-XT  ( holds: xt( name-a name-u type data -- flag ) )
VARIABLE _PLL-DATA
VARIABLE _PLL-PLACE

: _PLL-BODY  ( path-a path-u -- ior )
    _PLL-PLACE @ PLACE-RESOLVE ?DUP IF
        NIP DUP VFS-IOR-REASON VFS-R-NOENT = IF DROP 0 THEN EXIT
    THEN
    DUP IN.TYPE @ VFS-T-DIR <> IF DROP VFS-E-NOTDIR EXIT THEN
    DUP _PLL-PLACE @ PLACE-VFS _VFS-ENSURE-CHILDREN? ?DUP IF NIP EXIT THEN
    IN.CHILD @
    BEGIN ?DUP WHILE
        DUP >R IN.NAME @ _VFS-STR-GET R@ IN.TYPE @
        _PLL-DATA @ _PLL-XT @ EXECUTE 0= IF R> DROP 0 EXIT THEN
        R> IN.SIBLING @
    REPEAT
    0 ;

\ PLACE-LIST ( path-a path-u place xt data -- ior )
\   Calls XT ( name-a name-u type data -- more? ) for each entry of the
\   folder PATH names in PLACE.  0, or why the folder cannot be listed.
: PLACE-LIST  ( path-a path-u place xt data -- ior )
    _PLL-DATA ! _PLL-XT ! _PLL-PLACE !
    ['] _PLL-BODY VFS-TRANSACTION ;
