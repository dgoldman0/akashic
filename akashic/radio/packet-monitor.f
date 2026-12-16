\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ A two-way packet monitor. Each instance owns its modem, sample histories
\ and working storage. A receive block can yield several packet observations.
\ Consume each observation before the next operation that publishes one.
REQUIRE ../signal/afsk1200-rx.f
REQUIRE ../signal/afsk1200-tx.f
REQUIRE ../signal/sample-history.f
REQUIRE ../net/packet-observe.f
REQUIRE ../audio/wav-source.f
REQUIRE ../audio/input.f
PROVIDED akashic-radio-packet-monitor

\ Heap allocations occupy the first eight cells so a failed open and a
\ normal close release exactly the buffers acquired by this instance.
: _PM.RX-DATA ( m -- a ) ;
: _PM.TX-DATA ( m -- a ) CELL+ ;
: _PM.RING ( m -- a ) 2 CELLS + ;
: _PM.RX-HISTORY ( m -- a ) 3 CELLS + ;
: _PM.TX-HISTORY ( m -- a ) 4 CELLS + ;
: _PM.RX-PCM ( m -- a ) 5 CELLS + ;
: _PM.TX-PCM ( m -- a ) 6 CELLS + ;
: _PM.OBS ( m -- a ) 7 CELLS + ;
: _PM.RATE ( m -- a ) 8 CELLS + ;
: _PM.ROOM ( m -- a ) 9 CELLS + ;
: _PM.FRAMES ( m -- a ) 10 CELLS + ;
: _PM.PORT ( m -- a ) 11 CELLS + ;
: _PM.SOURCE ( m -- a ) 12 CELLS + ;
: _PM.INPUT ( m -- a ) 13 CELLS + ;
: _PM.OFFSET ( m -- a ) 14 CELLS + ;
: _PM.SENDING ( m -- a ) 15 CELLS + ;
: _PM.LENGTH ( m -- a ) 16 CELLS + ;
: _PM.TX-FIRST ( m -- a ) 17 CELLS + ;
: _PM.RX ( m -- rx ) 18 CELLS + ;
: _PM.TX ( m -- tx ) _PM.RX AFSK-RX-SIZE + ;
: _PM.RSTREAM ( m -- stream ) _PM.TX AFSK-TX-SIZE + ;
: _PM.TSTREAM ( m -- stream ) _PM.RSTREAM SAMPLE-STREAM-SIZE + ;
: _PM.RBLOCK ( m -- block ) _PM.TSTREAM SAMPLE-STREAM-SIZE + ;
: _PM.TBLOCK ( m -- block ) _PM.RBLOCK SAMPLE-BLOCK-SIZE + ;
: _PM.FRAME ( m -- frame ) _PM.TBLOCK SAMPLE-BLOCK-SIZE + ;
0 _PM.FRAME FRAME-DESC-SIZE + CONSTANT _PM-SIZE

: PMON-FREE ( m -- )
    ?DUP IF 8 0 DO DUP I CELLS + @ ?DUP IF FREE THEN LOOP FREE THEN ;
: _PM-ALLOC ( bytes field -- )
    >R DUP 0> 0= IF -24 THROW THEN ALLOCATE THROW R> ! ;
: _PM-HISTORY ( frames field -- )
    OVER HISTORY-BYTES DUP 0= IF -24 THROW THEN
    2DUP SWAP _PM-ALLOC SWAP @ SWAP HISTORY-INIT THROW ;
: _PM-OPEN ( rate frame-room history-frames block-frames m -- )
    >R DUP 0> 0= OVER 0x3FFFFFFFFFFFFFFF U> OR IF -24 THROW THEN
    DUP R@ _PM.FRAMES ! 2* DUP R@ _PM.RX-PCM _PM-ALLOC R@ _PM.TX-PCM _PM-ALLOC
    DUP R@ _PM.RX-HISTORY _PM-HISTORY R@ _PM.TX-HISTORY _PM-HISTORY
    DUP R@ _PM.ROOM ! DUP R@ _PM.RX-DATA _PM-ALLOC DUP R@ _PM.TX-DATA _PM-ALLOC
    OBSERVATION-BYTES R@ _PM.OBS _PM-ALLOC
    DUP R@ _PM.RATE ! AFSK-RX-RING-BYTES DUP R@ _PM.RING _PM-ALLOC
    R@ _PM.RX-DATA @ R@ _PM.ROOM @ R@ _PM.RING @ 3 ROLL R@ _PM.RATE @ R> _PM.RX
    AFSK-RX-INIT THROW ;
: PMON-NEW ( rate frame-room history-frames block-frames -- m ior )
    _PM-SIZE ALLOCATE ?DUP IF >R DROP 2DROP 2DROP 0 R> EXIT THEN
    DUP >R _PM-SIZE 0 FILL R@ ['] _PM-OPEN CATCH ?DUP IF
        >R DROP 2DROP 2DROP R> R> PMON-FREE 0 SWAP EXIT THEN R> 0 ;
: PMON-ORIGIN! ( port source m -- ) >R R@ _PM.SOURCE ! R> _PM.PORT ! ;
: PMON-ORIGIN@ ( m -- port source ) DUP _PM.PORT @ SWAP _PM.SOURCE @ ;
: PMON-RATE@ ( m -- rate ) _PM.RATE @ ;
: PMON-RX-HISTORY ( m -- history ) _PM.RX-HISTORY @ ;
: PMON-TX-HISTORY ( m -- history ) _PM.TX-HISTORY @ ;

: _PM-OBSERVE ( direction m -- observation )
    >R R@ _PM.FRAME SWAP R@ _PM.OBS @ R@ _PM.ROOM @ OBSERVATION-BYTES
    PACKET-OBSERVE THROW DROP R> _PM.OBS @ ;
: _PM-EXTERNAL ( bytes n direction port source stamp m -- observation )
    DUP >R _PM.FRAME 4 ROLL >R FRAME-INIT THROW R> R> _PM-OBSERVE ;
: PMON-EXTERNAL ( bytes n direction port source stamp m -- observation ior )
    ['] _PM-EXTERNAL CATCH DUP IF >R DROP 2DROP 2DROP 2DROP 0 R> THEN ;

: PMON-RX-BEGIN ( block m -- ior )
    DUP _PM.INPUT @ IF 2DROP -29 EXIT THEN
    OVER SAMPLE-BLOCK-SIZE FRAME-RECORD? 0= IF 2DROP -24 EXIT THEN
    2DUP _PM.RATE @ SWAP SAMPLE.RATE @ <> IF 2DROP -24 EXIT THEN
    2DUP PMON-RX-HISTORY HISTORY-PUSH ?DUP IF >R 2DROP R> EXIT THEN
    0 OVER _PM.OFFSET ! _PM.INPUT ! 0 ;
: _PM-RX-OBS ( stamp m -- observation )
    >R R@ _PM.RX FRAME-BUFFER@ R@ _PM.PORT @ R@ _PM.SOURCE @ 4 ROLL
    R@ _PM.FRAME FRAME-INIT THROW
    R@ _PM.RX AFSK-RX-NEXT @ 1- R@ _PM.RX AFSK-RX-CLOCK @ R@ _PM.FRAME FRAME-SAMPLE!
    PACKET-RX R@ _PM-OBSERVE R> _PM.RX HDLC-RELEASE ;
: _PM-RX-NEXT ( stamp m -- observation-or-zero )
    >R R@ _PM.INPUT @ ?DUP 0= IF DROP R> DROP 0 EXIT THEN
    R@ _PM.OFFSET @ R@ _PM.RX AFSK-RX-BLOCK THROW
    R@ _PM.OFFSET +! R@ _PM.OFFSET @ R@ _PM.INPUT @ SAMPLE.FRAMES @ = IF 0 R@ _PM.INPUT ! THEN
    R@ _PM.RX FRAME-BUFFER-READY? IF R> _PM-RX-OBS ELSE DROP R> DROP 0 THEN ;
: PMON-RX-NEXT ( stamp m -- observation-or-zero ior )
    ['] _PM-RX-NEXT CATCH DUP IF >R 2DROP 0 R> THEN ;
: PMON-RX-ACTIVE? ( m -- flag ) _PM.INPUT @ 0<> ;
: PMON-TX-ACTIVE? ( m -- flag ) _PM.SENDING @ 0<> ;
: PMON-FRAME-ROOM@ ( m -- bytes ) _PM.ROOM @ ;
\ Received frames lost to a failed check, and frames longer than the room.
: PMON-RX-DISCARDS ( m -- failed oversize )
    _PM.RX DUP HDLC-RX-FAILED@ SWAP FRAME-BUFFER-OVERSIZE@ ;
: PMON-RX-CANCEL ( m -- )
    0 OVER _PM.INPUT ! _PM.RX AFSK-RX-RESET ;

\ A complete source block stays borrowed until RX-NEXT has consumed it.
\ Source clock identifiers and first sample indices survive gaps and replay.
: _PM-STREAM ( rate clock stream -- )
    >R 2DUP R@ SAMPLE.CLOCK @ = SWAP R@ SAMPLE.RATE @ = AND IF 2DROP R> DROP EXIT THEN
    SAMPLE-S16LE 1 SAMPLE-REAL 4 ROLL 4 ROLL R> SAMPLE-INIT THROW ;
: _PM-FEED ( pcm bytes first clock m -- )
    >R R@ _PM.INPUT @ IF -29 THROW THEN
    R@ _PM.RATE @ SWAP R@ _PM.RSTREAM _PM-STREAM
    R@ _PM.RSTREAM R@ _PM.RBLOCK SAMPLE-PUBLISH THROW R@ _PM.RBLOCK R> PMON-RX-BEGIN THROW ;
: PMON-FEED ( pcm bytes first clock m -- ior )
    ['] _PM-FEED CATCH DUP IF >R DROP 2DROP 2DROP R> THEN ;
: PMON-CAPTURE-BLOCK ( m -- block|0 ior )
    DUP _PM.INPUT @ IF DROP 0 -29 EXIT THEN >R
    R@ _PM.RX-PCM @ R@ _PM.FRAMES @ 2* R@ _PM.RSTREAM R@ _PM.RBLOCK AUDIO-IN-READ
    ?DUP IF 0 SWAP R> DROP ELSE R> _PM.RBLOCK 0 THEN ;
: PMON-CAPTURE ( m -- ior )
    DUP >R PMON-CAPTURE-BLOCK ?DUP IF NIP R> DROP ELSE R> PMON-RX-BEGIN THEN ;
: PMON-WAV-BLOCK ( reader m -- block|0 ior )
    DUP _PM.INPUT @ IF 2DROP 0 -29 EXIT THEN
    OVER WAV-READER-SIZE FRAME-RECORD? 0= IF 2DROP 0 -24 EXIT THEN
    OVER SAMPLE.ENCODING @ SAMPLE-S16LE <> 2 PICK SAMPLE.CHANNELS @ 1 <> OR IF 2DROP 0 -24 EXIT THEN
    2DUP _PM.RATE @ SWAP SAMPLE.RATE @ <> IF 2DROP 0 -24 EXIT THEN
    >R R@ _PM.RX-PCM @ R@ _PM.FRAMES @ 2* R@ _PM.RBLOCK 3 ROLL WAV-SOURCE-READ
    ?DUP IF NIP 0 SWAP ELSE IF R@ _PM.RBLOCK ELSE 0 THEN 0 THEN R> DROP ;
: PMON-WAV-READ ( reader m -- frames ior )
    DUP >R PMON-WAV-BLOCK ?DUP IF R> DROP EXIT THEN
    ?DUP IF DUP SAMPLE.FRAMES @ SWAP R> PMON-RX-BEGIN ELSE R> DROP 0 0 THEN ;

: _PM-DRAIN ( stamp xt context m -- )
    >R BEGIN 2 PICK R@ PMON-RX-NEXT THROW ?DUP WHILE
        OVER 3 PICK EXECUTE THROW
    REPEAT DROP 2DROP R> DROP ;
: PMON-DRAIN ( stamp xt context m -- ior )
    ['] _PM-DRAIN CATCH DUP IF >R 2DROP 2DROP R> THEN ;
: _PM-REPLAY ( reader stamp xt context m -- )
    >R BEGIN 3 PICK R@ PMON-WAV-READ THROW WHILE
        2 PICK 2 PICK 2 PICK R@ _PM-DRAIN
    REPEAT 2DROP 2DROP R> DROP ;
: PMON-REPLAY ( reader stamp xt context m -- ior )
    ['] _PM-REPLAY CATCH DUP IF >R DROP 2DROP 2DROP R> THEN ;

: _PM-START-MODEM ( lead trail amplitude m -- ior )
    >R R@ _PM.RATE @ SWAP R@ _PM.TX-DATA @ R@ _PM.LENGTH @
    2ROT 2ROT R> _PM.TX AFSK-TX-START ;
: _PM-TX-START ( data n lead trail amplitude first clock m -- )
    >R R@ _PM.SENDING @ IF -29 THROW THEN
    5 PICK R@ _PM.ROOM @ U> IF -18 THROW THEN
    6 PICK 6 PICK FRAME-SPAN? 0= IF -24 THROW THEN
    2 PICK 1- 32767 U< 0= IF -24 THROW THEN
    3 PICK 0> 5 PICK 0> AND 0= IF -24 THROW THEN
    R@ _PM.RATE @ SWAP R@ _PM.TSTREAM _PM-STREAM
    DUP R@ _PM.TSTREAM SAMPLE.NEXT @ U< IF -24 THROW THEN R@ _PM.TX-FIRST !
    3 PICK R@ _PM.LENGTH !
    4 ROLL R@ _PM.TX-DATA @ 5 ROLL MOVE
    R@ _PM-START-MODEM THROW
    -1 R> _PM.SENDING ! ;
: PMON-TX-START ( data n lead trail amplitude first clock m -- ior )
    ['] _PM-TX-START CATCH DUP IF >R 2DROP 2DROP 2DROP 2DROP R> THEN ;
: _PM-TX-NEXT ( stamp m -- block-or-zero observation-or-zero )
    >R R@ _PM.SENDING @ 0= IF DROP R> DROP 0 0 EXIT THEN
    R@ _PM.TX-PCM @ R@ _PM.FRAMES @ R@ _PM.TX AFSK-TX-READ
    DUP IF DUP 2* R@ _PM.TX-PCM @ SWAP R@ _PM.TX-FIRST @ R@ _PM.TSTREAM R@ _PM.TBLOCK SAMPLE-PUBLISH THROW
        DUP R@ _PM.TX-FIRST +! R@ _PM.TBLOCK R@ PMON-TX-HISTORY HISTORY-PUSH THROW R@ _PM.TBLOCK
    ELSE 0 THEN SWAP R@ _PM.FRAMES @ = IF NIP R> DROP 0 EXIT THEN
    SWAP R@ _PM.TX-DATA @ R@ _PM.LENGTH @ R@ _PM.PORT @ R@ _PM.SOURCE @ 4 ROLL
    R@ _PM.FRAME FRAME-INIT THROW R@ _PM.TX-FIRST @ 1- R@ _PM.TSTREAM SAMPLE.CLOCK @ R@ _PM.FRAME FRAME-SAMPLE!
    0 R@ _PM.SENDING ! PACKET-TX R> _PM-OBSERVE ;
: PMON-TX-NEXT ( stamp m -- block-or-zero observation-or-zero ior )
    ['] _PM-TX-NEXT CATCH DUP IF >R 2DROP 0 0 R> THEN ;
: PMON-TX-CANCEL ( m -- ) 0 SWAP _PM.SENDING ! ;

: _PM-RENDER ( stamp xt context m -- observation )
    DUP _PM.SENDING @ 0= IF -24 THROW THEN >R
    BEGIN 2 PICK R@ PMON-TX-NEXT THROW >R
        ?DUP IF OVER 3 PICK EXECUTE THROW THEN
        R> ?DUP
    UNTIL >R DROP 2DROP R> R> DROP ;
: PMON-RENDER ( stamp xt context m -- observation ior )
    ['] _PM-RENDER CATCH DUP IF >R 2DROP 2DROP 0 R> THEN ;
