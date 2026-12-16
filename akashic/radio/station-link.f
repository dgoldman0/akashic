\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Common delivery and reply service for a station attached to a frame sink.
\ A transport copies each offered frame in START and advances it in WRITE.
\ A successful WRITE means the sink accepted the whole frame. A failed
\ confirmation is retried separately, without issuing another transmission.
REQUIRE station.f
REQUIRE ../net/io-port.f
PROVIDED akashic-radio-station-link

( kind: station-start xt( data bytes link -- ) )
( kind: station-write xt( now link -- nio-status ) )
: _LK.START ( l -- holds: station-start ) STATION-SIZE + ;
: _LK.WRITE ( l -- holds: station-write ) _LK.START CELL+ ;
: _LK.STATE ( l -- a ) _LK.START 2 CELLS + ;
: _LK.ID ( l -- a ) _LK.START 3 CELLS + ;
: _LK.ATTEMPT ( l -- a ) _LK.START 4 CELLS + ;
: _LK.HEAD ( l -- a ) _LK.START 5 CELLS + ;
: _LK.TAIL ( l -- a ) _LK.START 6 CELLS + ;
: _LK.LAST-REPLY ( l -- a ) _LK.START 7 CELLS + ;
: _LK.ACCEPTED ( l -- a ) _LK.START 8 CELLS + ;
: _LK.CHECK-GEN ( l -- a ) _LK.START 9 CELLS + ;
: _LK.EXPIRES ( l -- a ) _LK.START 10 CELLS + ;
: _LK.SLOT ( l -- frame ) _LK.START 11 CELLS + ;
: _LK.PORT ( l -- port ) _LK.SLOT FRAME-DESC-SIZE + ;
1 FRAME-PORT-BYTES CONSTANT _LINK-SLOT-BYTES
: _LK.BUFFER ( l -- a ) _LK.PORT _LINK-SLOT-BYTES + ;
\ The aligned end less the start field's address is a byte count, not an address, to the checker;
\ adding the station record in front gives the same value as the end itself.
0 _LK.BUFFER STATION-FRAME-MAX + 7 + -8 AND 0 _LK.START - STATION-SIZE + CONSTANT STATION-LINK-SIZE
1 CONSTANT _LINK-REPLYING
2 CONSTANT _LINK-SENDING
3 CONSTANT _LINK-CONFIRMING

: _LINK-OPEN ( path count port source duplicate-seconds mailbox lock# l -- )
    >R 1 R@ _LK.PORT _LINK-SLOT-BYTES FRAME-PORT-INIT THROW
    R@ _LK.PORT -ROT R> STATION-OPEN THROW ;
: _LINK-WRITER! ( start-xt write-xt l -- )
    >R R@ _LK.WRITE ! R> _LK.START ! ;

\ Replies accumulate in arrival order while a slower sink finishes a frame.
\ Each node owns its bytes so the station can reuse its one transfer slot.
: _LINK-APPEND ( data n l -- )
    >R DUP 2 CELLS + ALLOCATE THROW >R 0 R@ !
    DUP R@ CELL+ ! R@ 2 CELLS + SWAP MOVE R>
    R@ _LK.TAIL @ ?DUP IF OVER SWAP ! ELSE DUP R@ _LK.HEAD ! THEN R> _LK.TAIL ! ;
: _LINK-POP ( l -- )
    >R R@ _LK.HEAD @ DUP @ DUP R@ _LK.HEAD !
    0= IF 0 R@ _LK.TAIL ! THEN FREE R> DROP ;
: _LINK-CANCEL ( l -- )
    DUP _LK.STATE @ _LINK-CONFIRMING <> IF 0 OVER _LK.STATE ! THEN
    BEGIN DUP _LK.HEAD @ WHILE DUP _LINK-POP REPEAT DROP ;
: _LINK-COLLECT ( reply? l -- )
    >R STATION-FRAME-MAX R@ _LK.PORT FRAME-TAKE
    DUP CHAN-WOULD-BLOCK = IF DROP 2DROP DROP R> DROP EXIT THEN
    THROW ROT IF SWAP FRAME.DATA @ SWAP R> _LINK-APPEND ELSE 2DROP R> DROP THEN ;
: _LINK-ARM ( stamp l -- ior )
    >R R@ _LK.BUFFER STATION-FRAME-MAX R@ _LK.SLOT 3 ROLL R> STATION-OUTPUT! ;
: _LINK-RECEIVE ( frame now stamp reply? l -- id ior )
    >R SWAP R@ _LINK-ARM ?DUP IF >R DROP 2DROP 0 R> R> DROP EXIT THEN
    -ROT R@ STATION-RECEIVE R@ STATION-OUTPUT-CANCEL DROP
    ROT R> ['] _LINK-COLLECT CATCH DUP IF >R 2DROP R> THEN OVER IF DROP ELSE NIP THEN ;

: _LINK-START ( a n l -- ) DUP _LK.START @ EXECUTE ;
: _LINK-REPLY ( l -- )
    >R R@ _LK.HEAD @ DUP 2 CELLS + SWAP CELL+ @ R@ _LINK-START
    -1 R@ _LK.LAST-REPLY ! _LINK-REPLYING R> _LK.STATE ! ;
: _LINK-CLAIM ( now l -- )
    >R -1 R@ STATION-PREPARE THROW
    2 PICK IF R@ _LINK-START R@ _LK.ATTEMPT ! R@ _LK.ID !
        0 R@ _LK.EXPIRES ! 0 R@ _LK.LAST-REPLY ! _LINK-SENDING R@ _LK.STATE !
    ELSE 2DROP 2DROP THEN R> DROP ;
\ Before the first irreversible write, recheck when the mailbox changes or
\ the claim reaches its deadline. A valid claim needs no page read per poll.
: _LINK-CLAIM-LIVE? ( now l -- flag )
    >R R@ _LK.STATE @ _LINK-SENDING <> IF DROP R> DROP -1 EXIT THEN
    R@ STATION-GENERATION@ DUP R@ _LK.CHECK-GEN @ = 2 PICK R@ _LK.EXPIRES @ < AND IF
        2DROP R> DROP -1 EXIT THEN R@ _LK.CHECK-GEN !
    R@ _LK.ID @ R@ _LK.ATTEMPT @ ROT R@ STATION-CHECK-CLAIM THROW DUP R@ _LK.EXPIRES !
    0<> DUP 0= IF 0 R@ _LK.STATE ! THEN R> DROP ;
: _LINK-FINISH ( l -- )
    >R R@ _LK.ID @ R@ _LK.ATTEMPT @ R@ _LK.ACCEPTED @ -1 R@ STATION-HANDOFF THROW
    0 R> _LK.STATE ! ;
: _LINK-SEND ( now l -- nio-status )
    >R R@ _LK.STATE @ 0= IF
        R@ _LK.HEAD @ R@ _LK.LAST-REPLY @ 0= AND IF R@ _LINK-REPLY ELSE
            DUP R@ _LINK-CLAIM
            R@ _LK.STATE @ 0= R@ _LK.HEAD @ 0<> AND IF R@ _LINK-REPLY THEN
        THEN
    THEN R@ _LK.STATE @ 0= IF DROP R> DROP NIO-S-PENDING EXIT THEN
    R@ _LK.STATE @ _LINK-CONFIRMING <> IF
        DUP R@ DUP _LK.WRITE @ EXECUTE ?DUP IF NIP R> DROP EXIT THEN
        R@ _LK.STATE @ _LINK-REPLYING = IF R@ _LINK-POP 0 R> _LK.STATE ! DROP NIO-S-OK EXIT THEN
        DUP R@ _LK.ACCEPTED ! _LINK-CONFIRMING R@ _LK.STATE !
    THEN DROP R> _LINK-FINISH NIO-S-OK ;
: _LINK-EXPIRE ( now l -- id-or-zero ior )
    DUP _LK.STATE @ _LINK-CONFIRMING = IF
        NIP ['] _LINK-FINISH CATCH DUP IF NIP THEN 0 SWAP EXIT THEN
    0 SWAP STATION-PREPARE >R 2DROP DROP R> ;
