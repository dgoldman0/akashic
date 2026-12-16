\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  config-text.f - A provider configuration's text, sized to its value
\ =====================================================================
\  A configuration keeps each text whose length no format sets, such as
\  its request path, its model and its instructions, in a field of three
\  cells: the text's address, its length, and whether the text is the
\  field's own.  A field borrows text that outlives it, such as a literal
\  the dictionary keeps, and owns a copy of anything else, made when the
\  text is set, so only memory bounds it.  A configuration that holds
\  fields is copied with its fields given copies of their own
\  (CTEXT-DUP after the copy), and frees them with CTEXT-FREE.
\ =====================================================================

PROVIDED akashic-agent-config-text

24 CONSTANT CTEXT-SIZE

: CTEXT  ( field -- addr len ) DUP @ SWAP CELL+ @ ;

\ Gives back the field's own copy, wiped, and leaves it empty.
: CTEXT-FREE  ( field -- )
    DUP 2 CELLS + @ IF
        DUP @ ?DUP IF OVER CELL+ @ 0 FILL THEN DUP @ ?DUP IF FREE THEN
    THEN
    CTEXT-SIZE 0 FILL ;

\ The field borrows TEXT, which must outlive it and every copy.
: CTEXT-BORROW!  ( addr len field -- )
    DUP CTEXT-FREE >R R@ CELL+ ! R> ! ;

\ The field takes TEXT, an allocated buffer of exactly LEN bytes or more,
\ as its own; 0 0 leaves it empty.
: CTEXT-TAKE!  ( addr len field -- )
    DUP CTEXT-FREE >R R@ CELL+ ! DUP R@ ! 0<> R> 2 CELLS + ! ;

VARIABLE _CTX-A
VARIABLE _CTX-U
VARIABLE _CTX-F
VARIABLE _CTX-NEW

\ The field holds a copy of TEXT of its own; 0 when it does, -1 when memory
\ cannot hold the copy, which leaves the field as it was.  Empty text needs
\ no copy.
: CTEXT!  ( addr len field -- ior )
    _CTX-F ! _CTX-U ! _CTX-A !
    _CTX-U @ 0= IF 0 0 _CTX-F @ CTEXT-BORROW! 0 EXIT THEN
    _CTX-U @ ALLOCATE IF DROP -1 EXIT THEN _CTX-NEW !
    _CTX-A @ _CTX-NEW @ _CTX-U @ CMOVE
    _CTX-NEW @ _CTX-U @ _CTX-F @ CTEXT-TAKE! 0 ;

\ After a configuration's bytes were copied, gives the copy's field a copy
\ of its own of an owned text; borrowed text stays borrowed.  -1 when memory
\ cannot hold it, which leaves the field empty.
: CTEXT-DUP  ( field -- ior )
    DUP 2 CELLS + @ 0= IF DROP 0 EXIT THEN
    DUP CTEXT ROT DUP CTEXT-SIZE 0 FILL CTEXT! ;
