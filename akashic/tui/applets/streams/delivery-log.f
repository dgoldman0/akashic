\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  streams/delivery-log.f - Durable per-connector finished-delivery log
\ =====================================================================
\  Megapad-64 / KDOS Forth      Prefix: SDLOG- / SDLE- / _SDL-
\
\  Keeps a bounded per-connector tail of finished deliveries (delivered,
\  failed, indeterminate) in Streams' home place (/delivery-log.bin),
\  written atomically through vfs-replace.f with a CRC32C envelope.
\  streams.delivery.query serves this log by the change-feed contract
\  (interop/change-feed.f), so a Practice script watching a destination
\  learns of finished deliveries without forcing the destination's
\  later-root module to load at boot, and detects evicted history via
\  the contract's gap flag.
\ =====================================================================

PROVIDED akashic-streams-delivery-log

REQUIRE ../../../runtime/identity.f
REQUIRE ../../../math/crc.f
REQUIRE ../../../utils/record-table.f
REQUIRE ../../../utils/fs/places.f
REQUIRE ../../../utils/fs/place-replace.f
REQUIRE ../../../utils/fs/vfs-replace.f
REQUIRE ../../../text/utf8.f

\ Status codes.
0 CONSTANT SDLOG-S-OK
1 CONSTANT SDLOG-S-INVALID
2 CONSTANT SDLOG-S-NOMEM
3 CONSTANT SDLOG-S-IO
4 CONSTANT SDLOG-S-CORRUPT

\ Delivery change kinds (place-name strings in the feed).
1 CONSTANT SDLOG-K-DELIVERED
2 CONSTANT SDLOG-K-FAILED
3 CONSTANT SDLOG-K-INDETERMINATE

\ Bounded tail per connector, page bound per feed query, and receipt URI cap.
32 CONSTANT SDLOG-RETAIN
16 CONSTANT SDLOG-PAGE-MAX
256 CONSTANT SDLOG-URI-MAX

\ Entry record (384 bytes).
  0 CONSTANT SDLE.SEQ
  8 CONSTANT SDLE.KIND
 16 CONSTANT SDLE.RESOURCE
 48 CONSTANT SDLE.REVISION
 56 CONSTANT SDLE.DIGEST
 88 CONSTANT SDLE.DELIVERY
120 CONSTANT SDLE.URI-U
128 CONSTANT SDLE.URI
128 SDLOG-URI-MAX + CONSTANT SDLE-SIZE

: SDLE-URI$  ( entry -- a u )
    DUP SDLE.URI + SWAP SDLE.URI-U + @ ;

: SDLOG-KIND$  ( kind -- a u )
    CASE
        SDLOG-K-DELIVERED     OF S" delivered" ENDOF
        SDLOG-K-FAILED        OF S" failed" ENDOF
        SDLOG-K-INDETERMINATE OF S" indeterminate" ENDOF
        >R S" indeterminate" R>
    ENDCASE ;

\ Per-connector record inside the RTAB.
 0 CONSTANT _SDLC-RID
32 CONSTANT _SDLC-LAST
40 CONSTANT _SDLC-N
48 CONSTANT _SDLC-ENTRIES
56 CONSTANT _SDLC-SIZE

\ Caller-owned delivery-log record.
 0 CONSTANT _SDL-HOME
 8 CONSTANT _SDL-OPEN
16 CONSTANT _SDL-GEN
24 CONSTANT _SDL-CONNS
24 RTAB-SIZE + 7 + -8 AND CONSTANT _SDL-REPL
_SDL-REPL VREPL-SIZE + 7 + -8 AND CONSTANT SDLOG-SIZE

0x31474C44534B4121 CONSTANT _SDL-MAGIC
1 CONSTANT _SDL-FORMAT
32 CONSTANT _SDL-HDR-SIZE
64 CONSTANT _SDL-MAX-CONNS

: _SDL-PATH$  ( -- a u ) S" /delivery-log.bin" ;

: SDLOG-GEN@  ( log -- n ) _SDL-GEN + @ ;
: SDLOG-OPEN?  ( log -- flag ) _SDL-OPEN + @ 0<> ;

: _SDL-CONN-N  ( log -- n ) _SDL-CONNS + RTAB-COUNT@ ;
: _SDL-CONN-NTH  ( i log -- conn ) _SDL-CONNS + _SDLC-SIZE RTAB-NTH ;

: _SDL-ENTRY-NTH  ( i conn -- entry )
    _SDLC-ENTRIES + @ SWAP SDLE-SIZE * + ;

\ Find connector matching RID in LOG, or 0.
VARIABLE _SDLF-C
: _SDL-FIND  ( rid log -- conn | 0 )
    DUP _SDL-CONN-N 0 ?DO
        I OVER _SDL-CONN-NTH _SDLF-C !
        OVER _SDLF-C @ _SDLC-RID + RID= IF
            2DROP _SDLF-C @ UNLOOP EXIT
        THEN
    LOOP
    2DROP 0 ;

\ Ensure connector for RID exists in LOG (allocating its entry array);
\ returns conn status.
VARIABLE _SDLF-RID
VARIABLE _SDLF-LOG
: _SDL-ENSURE-CONN  ( rid log -- conn status )
    2DUP _SDL-FIND ?DUP IF NIP NIP SDLOG-S-OK EXIT THEN
    _SDLF-LOG ! _SDLF-RID !
    _SDLF-LOG @ _SDL-CONN-N _SDL-MAX-CONNS >= IF 0 SDLOG-S-NOMEM EXIT THEN
    SDLOG-RETAIN SDLE-SIZE * ALLOCATE IF DROP 0 SDLOG-S-NOMEM EXIT THEN
    DUP SDLOG-RETAIN SDLE-SIZE * 0 FILL >R
    _SDLF-LOG @ _SDL-CONNS + _SDLC-SIZE RTAB-RESERVE IF
        R> FREE 0 SDLOG-S-NOMEM EXIT
    THEN
    _SDLF-LOG @ _SDL-CONN-N _SDLF-LOG @ _SDL-CONNS + _SDLC-SIZE RTAB-INSERT
    DUP _SDLC-SIZE 0 FILL
    _SDLF-RID @ OVER _SDLC-RID + RID-COPY
    R> OVER _SDLC-ENTRIES + !
    SDLOG-S-OK ;

\ Free all connectors in LOG without touching _SDL-HOME or _SDL-GEN.
: _SDL-CLEAR-CONNS  ( log -- )
    DUP _SDL-CONN-N 0 ?DO
        I OVER _SDL-CONN-NTH _SDLC-ENTRIES + @ ?DUP IF FREE THEN
    LOOP
    _SDL-CONNS + _SDLC-SIZE RTAB-FREE ;

\ ---------------------------------------------------------------------
\ Serialization and atomic save (/delivery-log.bin)
\ ---------------------------------------------------------------------

: _SDL-PAYLOAD-BYTES  ( log -- u )
    8 SWAP
    DUP _SDL-CONN-N 0 ?DO
        I OVER _SDL-CONN-NTH _SDLC-N + @ SDLE-SIZE * 48 +
        ROT + SWAP
    LOOP
    DROP ;

VARIABLE _SDLW-LOG
VARIABLE _SDLW-BUF
VARIABLE _SDLW-POS
VARIABLE _SDLW-TOT
VARIABLE _SDLW-C

: _SDL-SAVE  ( log -- status )
    DUP _SDL-HOME + @ DUP 0= IF 2DROP SDLOG-S-OK EXIT THEN
    PLACE-WRITABLE? 0= IF DROP SDLOG-S-OK EXIT THEN
    _SDLW-LOG !
    _SDLW-LOG @ _SDL-PAYLOAD-BYTES DUP _SDL-HDR-SIZE + DUP _SDLW-TOT !
    ALLOCATE IF 2DROP SDLOG-S-NOMEM EXIT THEN
    _SDLW-BUF !
    _SDLW-BUF @ _SDLW-TOT @ 0 FILL
    \ Header fields (magic, format, payload-u); CRC written after payload.
    _SDL-MAGIC _SDLW-BUF @ !
    _SDL-FORMAT _SDLW-BUF @ 8 + !
    _SDLW-BUF @ 16 + !
    _SDLW-BUF @ _SDL-HDR-SIZE + _SDLW-POS !
    \ Connector count.
    _SDLW-LOG @ _SDL-CONN-N _SDLW-POS @ !
    8 _SDLW-POS +!
    _SDLW-LOG @ _SDL-CONN-N 0 ?DO
        I _SDLW-LOG @ _SDL-CONN-NTH _SDLW-C !
        _SDLW-C @ _SDLC-RID + _SDLW-POS @ RID-COPY
        _SDLW-C @ _SDLC-LAST + @ _SDLW-POS @ 32 + !
        _SDLW-C @ _SDLC-N + @ _SDLW-POS @ 40 + !
        48 _SDLW-POS +!
        _SDLW-C @ _SDLC-N + @ ?DUP IF
            SDLE-SIZE * _SDLW-C @ _SDLC-ENTRIES + @ _SDLW-POS @ 2 PICK MOVE
            _SDLW-POS +!
        THEN
    LOOP
    _SDLW-BUF @ _SDL-HDR-SIZE + _SDLW-BUF @ 16 + @ CRC32C
    _SDLW-BUF @ 24 + !
    _SDL-PATH$ _SDLW-LOG @ _SDL-HOME + @ -1 _SDLW-LOG @ _SDL-REPL + PLACE-VREPL!
    IF _SDLW-LOG @ _SDL-REPL + VREPL-FINI DROP _SDLW-BUF @ FREE SDLOG-S-IO EXIT THEN
    _SDLW-BUF @ _SDLW-TOT @ _SDLW-LOG @ _SDL-REPL +
    ['] VREPL-REPLACE CATCH IF 2DROP DROP VREPL-S-IO THEN
    _SDLW-LOG @ _SDL-REPL + VREPL-FINI DROP
    _SDLW-BUF @ FREE
    VREPL-S-OK = IF SDLOG-S-OK ELSE SDLOG-S-IO THEN ;

\ ---------------------------------------------------------------------
\ Deserialization on open
\ ---------------------------------------------------------------------

VARIABLE _SDLR-LOG
VARIABLE _SDLR-BUF
VARIABLE _SDLR-LEN
VARIABLE _SDLR-POS
VARIABLE _SDLR-END
VARIABLE _SDLR-FD
VARIABLE _SDLR-CN
VARIABLE _SDLR-LAST
VARIABLE _SDLR-N
VARIABLE _SDLR-CONN
VARIABLE _SDLR-PREV

: _SDL-KIND-VALID?  ( kind -- flag )
    DUP SDLOG-K-DELIVERED >= SWAP SDLOG-K-INDETERMINATE <= AND ;

: _SDL-ENTRY-VALID?  ( entry prev-seq last-seq -- flag )
    >R >R
    DUP SDLE.SEQ + @
    DUP R> <= IF 2DROP R> DROP 0 EXIT THEN
    R> > IF DROP 0 EXIT THEN
    DUP SDLE.KIND + @ _SDL-KIND-VALID? 0= IF DROP 0 EXIT THEN
    DUP SDLE.REVISION + @ 1 < IF DROP 0 EXIT THEN
    DUP SDLE.URI-U + @ DUP 0< OVER SDLOG-URI-MAX > OR IF 2DROP 0 EXIT THEN
    DUP IF OVER SDLE.URI + SWAP UTF8-VALID? 0= IF DROP 0 EXIT THEN ELSE DROP THEN
    DROP -1 ;

: _SDL-DECODE  ( buf len log -- status )
    _SDLR-LOG ! _SDLR-LEN ! _SDLR-BUF !
    _SDLR-LEN @ _SDL-HDR-SIZE 8 + < IF SDLOG-S-CORRUPT EXIT THEN
    _SDLR-BUF @ @ _SDL-MAGIC <> IF SDLOG-S-CORRUPT EXIT THEN
    _SDLR-BUF @ 8 + @ _SDL-FORMAT <> IF SDLOG-S-CORRUPT EXIT THEN
    _SDLR-BUF @ 16 + @ DUP _SDL-HDR-SIZE + _SDLR-LEN @ <> IF
        DROP SDLOG-S-CORRUPT EXIT
    THEN
    DUP _SDL-HDR-SIZE _SDLR-BUF @ + SWAP CRC32C
    _SDLR-BUF @ 24 + @ <> IF DROP SDLOG-S-CORRUPT EXIT THEN
    _SDLR-BUF @ _SDL-HDR-SIZE + DUP _SDLR-POS !
    SWAP + _SDLR-END !
    _SDLR-POS @ @ DUP 0< OVER _SDL-MAX-CONNS > OR IF
        DROP SDLOG-S-CORRUPT EXIT
    THEN
    _SDLR-CN ! 8 _SDLR-POS +!
    _SDLR-CN @ 0 ?DO
        _SDLR-END @ _SDLR-POS @ - 48 < IF
            _SDLR-LOG @ _SDL-CLEAR-CONNS SDLOG-S-CORRUPT UNLOOP EXIT
        THEN
        _SDLR-POS @ 32 + @ _SDLR-LAST !
        _SDLR-POS @ 40 + @ _SDLR-N !
        _SDLR-LAST @ 0< _SDLR-N @ 0< OR _SDLR-N @ SDLOG-RETAIN > OR
        _SDLR-N @ _SDLR-LAST @ > OR IF
            _SDLR-LOG @ _SDL-CLEAR-CONNS SDLOG-S-CORRUPT UNLOOP EXIT
        THEN
        _SDLR-END @ _SDLR-POS @ - 48 - _SDLR-N @ SDLE-SIZE * < IF
            _SDLR-LOG @ _SDL-CLEAR-CONNS SDLOG-S-CORRUPT UNLOOP EXIT
        THEN
        _SDLR-POS @ _SDLR-LOG @ _SDL-ENSURE-CONN ?DUP IF
            NIP _SDLR-LOG @ _SDL-CLEAR-CONNS UNLOOP EXIT
        THEN
        _SDLR-CONN !
        _SDLR-LAST @ _SDLR-CONN @ _SDLC-LAST + !
        _SDLR-N @ _SDLR-CONN @ _SDLC-N + !
        48 _SDLR-POS +!
        _SDLR-LAST @ _SDLR-N @ - _SDLR-PREV !
        _SDLR-N @ 0 ?DO
            _SDLR-POS @ _SDLR-PREV @ _SDLR-LAST @ _SDL-ENTRY-VALID? 0= IF
                _SDLR-LOG @ _SDL-CLEAR-CONNS SDLOG-S-CORRUPT UNLOOP UNLOOP EXIT
            THEN
            _SDLR-POS @ SDLE.SEQ + @ _SDLR-PREV !
            _SDLR-POS @ I _SDLR-CONN @ _SDL-ENTRY-NTH SDLE-SIZE MOVE
            SDLE-SIZE _SDLR-POS +!
        LOOP
    LOOP
    _SDLR-POS @ _SDLR-END @ <> IF
        _SDLR-LOG @ _SDL-CLEAR-CONNS SDLOG-S-CORRUPT EXIT
    THEN
    SDLOG-S-OK ;

\ ---------------------------------------------------------------------
\ Public lifecycle: SDLOG-INIT, SDLOG-OPEN, SDLOG-CLOSE
\ ---------------------------------------------------------------------

: SDLOG-INIT  ( log -- )
    SDLOG-SIZE 0 FILL ;

\ Opens LOG over HOME (a place, or 0 for in-memory only).
\ Recovers any interrupted replacement and loads /delivery-log.bin if present.
: SDLOG-OPEN  ( home log -- status )
    DUP SDLOG-INIT
    2DUP _SDL-HOME + !
    _SDLR-LOG !
    DUP 0= IF DROP -1 _SDLR-LOG @ _SDL-OPEN + ! SDLOG-S-OK EXIT THEN
    DUP PLACE-WRITABLE? IF
        _SDL-PATH$ _SDLR-LOG @ _SDL-HOME + @ -1 _SDLR-LOG @ _SDL-REPL + PLACE-VREPL! 0= IF
            _SDLR-LOG @ _SDL-REPL + VREPL-RECOVER DROP
        THEN
        _SDLR-LOG @ _SDL-REPL + VREPL-FINI DROP
    THEN
    _SDL-PATH$ VFS-FF-READ _SDLR-LOG @ _SDL-HOME + @ PLACE-OPEN IF
        DROP DROP -1 _SDLR-LOG @ _SDL-OPEN + ! SDLOG-S-OK EXIT
    THEN
    NIP _SDLR-FD !
    _SDLR-FD @ VFS-SIZE DUP 0< OVER 1048576 > OR IF
        DROP _SDLR-FD @ VFS-CLOSE? DROP SDLOG-S-CORRUPT EXIT
    THEN
    DUP 0= IF
        DROP _SDLR-FD @ VFS-CLOSE? DROP -1 _SDLR-LOG @ _SDL-OPEN + ! SDLOG-S-OK EXIT
    THEN
    DUP _SDLR-LEN ! ALLOCATE IF
        DROP _SDLR-FD @ VFS-CLOSE? DROP SDLOG-S-NOMEM EXIT
    THEN
    _SDLR-BUF !
    _SDLR-BUF @ _SDLR-LEN @ _SDLR-FD @ VFS-READ?
    _SDLR-FD @ VFS-CLOSE? DROP
    IF
        DROP _SDLR-BUF @ FREE SDLOG-S-IO EXIT
    THEN
    _SDLR-LEN @ <> IF
        _SDLR-BUF @ FREE SDLOG-S-IO EXIT
    THEN
    _SDLR-BUF @ _SDLR-LEN @ _SDLR-LOG @ _SDL-DECODE
    _SDLR-BUF @ FREE
    DUP SDLOG-S-OK = IF -1 _SDLR-LOG @ _SDL-OPEN + ! THEN ;

: SDLOG-CLOSE  ( log -- )
    DUP _SDL-CLEAR-CONNS
    DUP _SDL-REPL + VREPL-FINI DROP
    SDLOG-SIZE 0 FILL ;

\ ---------------------------------------------------------------------
\ Appending a finished delivery
\ ---------------------------------------------------------------------

VARIABLE _SDLA-LOG
VARIABLE _SDLA-CONN
VARIABLE _SDLA-KIND
VARIABLE _SDLA-RES
VARIABLE _SDLA-REV
VARIABLE _SDLA-DIG
VARIABLE _SDLA-DELIV
VARIABLE _SDLA-UA
VARIABLE _SDLA-UU

\ Whether CONN already holds an entry with delivery _SDLA-DELIV and _SDLA-KIND.
: _SDL-CONN-DUP?  ( conn -- flag )
    DUP _SDLC-N + @ 0 ?DO
        I OVER _SDL-ENTRY-NTH
        DUP SDLE.DELIVERY + _SDLA-DELIV @ RID=
        SWAP SDLE.KIND + @ _SDLA-KIND @ = AND IF
            DROP -1 UNLOOP EXIT
        THEN
    LOOP
    DROP 0 ;

\ SDLOG-APPEND ( connector-rid kind resource-rid revision digest
\                delivery-rid uri-a uri-u log -- status )
\   Records one terminal delivery for CONNECTOR-RID, deduplicating by
\   (delivery-rid, kind) within the retained tail.  Bumps LOG's
\   generation and atomically persists /delivery-log.bin when writable.
: SDLOG-APPEND  ( conn-rid kind res-rid rev dig deliv-rid uri-a uri-u log -- status )
    _SDLA-LOG ! _SDLA-UU ! _SDLA-UA ! _SDLA-DELIV !
    _SDLA-DIG ! _SDLA-REV ! _SDLA-RES ! _SDLA-KIND !
    _SDLA-LOG @ SDLOG-OPEN? 0= IF DROP SDLOG-S-INVALID EXIT THEN
    _SDLA-KIND @ _SDL-KIND-VALID? 0= IF DROP SDLOG-S-INVALID EXIT THEN
    _SDLA-REV @ 1 < IF DROP SDLOG-S-INVALID EXIT THEN
    _SDLA-UU @ DUP 0< OVER SDLOG-URI-MAX > OR IF 2DROP SDLOG-S-INVALID EXIT THEN
    IF _SDLA-UA @ _SDLA-UU @ UTF8-VALID? 0= IF DROP SDLOG-S-INVALID EXIT THEN THEN
    _SDLA-LOG @ _SDL-ENSURE-CONN ?DUP IF NIP EXIT THEN
    _SDLA-CONN !
    _SDLA-CONN @ _SDL-CONN-DUP? IF SDLOG-S-OK EXIT THEN
    \ Evict oldest if retained tail is full.
    _SDLA-CONN @ _SDLC-N + @ SDLOG-RETAIN >= IF
        1 _SDLA-CONN @ _SDL-ENTRY-NTH
        0 _SDLA-CONN @ _SDL-ENTRY-NTH
        SDLOG-RETAIN 1- SDLE-SIZE * MOVE
        SDLOG-RETAIN 1- _SDLA-CONN @ _SDLC-N + !
    THEN
    1 _SDLA-CONN @ _SDLC-LAST + +!
    _SDLA-CONN @ _SDLC-N + @ DUP 1+ _SDLA-CONN @ _SDLC-N + !
    _SDLA-CONN @ _SDL-ENTRY-NTH >R
    R@ SDLE-SIZE 0 FILL
    _SDLA-CONN @ _SDLC-LAST + @ R@ SDLE.SEQ + !
    _SDLA-KIND @ R@ SDLE.KIND + !
    _SDLA-RES @ R@ SDLE.RESOURCE + RID-COPY
    _SDLA-REV @ R@ SDLE.REVISION + !
    _SDLA-DIG @ R@ SDLE.DIGEST + SHA3-256-LEN MOVE
    _SDLA-DELIV @ R@ SDLE.DELIVERY + RID-COPY
    _SDLA-UU @ R@ SDLE.URI-U + !
    _SDLA-UU @ IF _SDLA-UA @ R@ SDLE.URI + _SDLA-UU @ MOVE THEN
    R> DROP
    1 _SDLA-LOG @ _SDL-GEN + +!
    _SDLA-LOG @ _SDL-SAVE ;

\ ---------------------------------------------------------------------
\ Reading a page after a cursor
\ ---------------------------------------------------------------------

VARIABLE _SDLQ-LOG
VARIABLE _SDLQ-MAX
VARIABLE _SDLQ-ROWS
VARIABLE _SDLQ-LIM
VARIABLE _SDLQ-AFTER
VARIABLE _SDLQ-CONN
VARIABLE _SDLQ-OUT
VARIABLE _SDLQ-END
VARIABLE _SDLQ-GAP

\ SDLOG-READ ( connector-rid after limit rows-buf max-rows log
\              -- count end gap? status )
\   Reads up to min(LIMIT, MAX-ROWS) entries for CONNECTOR-RID with
\   seq > AFTER (oldest first) into ROWS-BUF.  GAP? is true when entries
\   between AFTER and the oldest retained entry were evicted.  Refuses
\   AFTER < 0 or AFTER > END with SDLOG-S-INVALID.
: SDLOG-READ  ( conn-rid after limit rows max-rows log -- count end gap? status )
    _SDLQ-LOG ! _SDLQ-MAX ! _SDLQ-ROWS ! _SDLQ-LIM ! _SDLQ-AFTER !
    _SDLQ-LOG @ SDLOG-OPEN? 0= IF DROP 0 0 0 SDLOG-S-INVALID EXIT THEN
    _SDLQ-AFTER @ 0< _SDLQ-LIM @ 0< OR _SDLQ-MAX @ 0< OR IF
        DROP 0 0 0 SDLOG-S-INVALID EXIT
    THEN
    _SDLQ-LOG @ _SDL-FIND DUP 0= IF
        DROP _SDLQ-AFTER @ 0> IF 0 0 0 SDLOG-S-INVALID EXIT THEN
        0 0 0 SDLOG-S-OK EXIT
    THEN
    _SDLQ-CONN !
    _SDLQ-CONN @ _SDLC-LAST + @ _SDLQ-END !
    _SDLQ-AFTER @ _SDLQ-END @ > IF 0 0 0 SDLOG-S-INVALID EXIT THEN
    _SDLQ-AFTER @ _SDLQ-END @ _SDLQ-CONN @ _SDLC-N + @ - < _SDLQ-GAP !
    0 _SDLQ-OUT !
    _SDLQ-LIM @ _SDLQ-MAX @ MIN _SDLQ-LIM !
    _SDLQ-LIM @ 0> IF
        _SDLQ-CONN @ _SDLC-N + @ 0 ?DO
            _SDLQ-OUT @ _SDLQ-LIM @ >= IF LEAVE THEN
            I _SDLQ-CONN @ _SDL-ENTRY-NTH
            DUP SDLE.SEQ + @ _SDLQ-AFTER @ > IF
                _SDLQ-ROWS @ _SDLQ-OUT @ SDLE-SIZE * + SDLE-SIZE MOVE
                1 _SDLQ-OUT +!
            ELSE
                DROP
            THEN
        LOOP
    THEN
    _SDLQ-OUT @ _SDLQ-END @ _SDLQ-GAP @ SDLOG-S-OK ;
