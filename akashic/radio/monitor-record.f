\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Record packet-triggered and explicit sample windows to a mounted volume.
\ A watch borrows its monitor exclusively. Pending windows own their packet
\ bytes. An interrupted write can be retried before another block enters history.
REQUIRE clip-file.f
REQUIRE ../audio/wav-file-source.f
REQUIRE ../utils/byte-decimal.f
PROVIDED akashic-radio-monitor-record

: _PW.HEAD ( w -- a ) ;
: _PW.TAIL ( w -- a ) CELL+ ;
: _PW.MON ( w -- a ) 2 CELLS + ;
: _PW.VFS ( w -- a ) 3 CELLS + ;
: _PW.BEFORE ( w -- a ) 4 CELLS + ;
: _PW.AFTER ( w -- a ) 5 CELLS + ;
: _PW.BLOCK ( w -- a ) 6 CELLS + ;
: _PW.EVENT ( w -- a ) 7 CELLS + ;
: _PW.COUNT ( w -- a ) 8 CELLS + ;
: _PW.STAMP ( w -- a ) 9 CELLS + ;
: _PW.DIR ( w -- b ) 10 CELLS + ;
: _PW.NAME ( w -- b ) _PW.DIR BBUF-SIZE + ;
: _PW.ONE ( w -- b ) _PW.NAME BBUF-SIZE + ;
0 _PW.ONE BBUF-SIZE + CONSTANT _PW-SIZE

\ First cell of every request is the link to its successor.
: _PQ.FIRST ( q -- a ) CELL+ ;
: _PQ.END ( q -- a ) 2 CELLS + ;
: _PQ.CLOCK ( q -- a ) 3 CELLS + ;
: _PQ.HAS ( q -- a ) 4 CELLS + ;
: _PQ.DATA ( q -- obs ) 5 CELLS + ;
: _PQ-OBS ( q -- obs|0 ) DUP _PQ.HAS @ IF _PQ.DATA ELSE DROP 0 THEN ;
: PWATCH-COUNT ( w -- files ) _PW.COUNT @ ;
: _PW-HISTORY ( w -- h ) _PW.MON @ PMON-RX-HISTORY ;
: _PW-INSERT ( q w -- )
    >R R@ _PW.TAIL @ ?DUP IF DUP _PQ.END @ 2 PICK _PQ.END @ U> 0= IF
        OVER SWAP ! R> _PW.TAIL ! EXIT THEN DROP THEN
    R@ _PW.HEAD BEGIN DUP @ ?DUP WHILE DUP _PQ.END @ 3 PICK _PQ.END @ U> IF DROP
        2DUP @ SWAP ! ! R> DROP EXIT THEN NIP REPEAT
    OVER SWAP ! R> _PW.TAIL ! ;
: _PW-QUEUE ( first end clock obs|0 w -- )
    >R 3 PICK 3 PICK U< 0= IF -24 THROW THEN
    DUP IF DUP FRAME.LENGTH @ OBSERVATION-BYTES DUP 0= IF -24 THROW THEN ELSE 0 THEN
    DUP 0x7FFFFFFFFFFFFFFF 0 _PQ.DATA - U> IF -18 THROW THEN
    _PQ.DATA ALLOCATE THROW DUP >R 0 SWAP !
    DUP IF DUP OBS.DIRECTION @ R@ _PQ.DATA 2 PICK FRAME.LENGTH @ OBSERVATION-BYTES
        PACKET-OBSERVE NIP ?DUP IF R> FREE THROW THEN -1 THEN
    R@ _PQ.HAS ! R@ _PQ.CLOCK ! R@ _PQ.END ! R@ _PQ.FIRST ! R> R> _PW-INSERT ;
: PWATCH-RANGE ( first end clock w -- ior )
    DUP _PW.ONE RTAB-COUNT@ IF 2DROP 2DROP -29 EXIT THEN
    0 SWAP ['] _PW-QUEUE CATCH DUP IF >R DROP 2DROP 2DROP R> THEN ;

: PWATCH-FREE ( w -- )
    ?DUP 0= IF EXIT THEN >R R@ _PW.MON @ ?DUP IF DUP PMON-RX-ACTIVE? IF PMON-RX-CANCEL ELSE DROP THEN THEN
    R@ _PW.HEAD @ BEGIN ?DUP WHILE DUP @ SWAP FREE REPEAT
    R@ _PW.DIR BBUF-FREE R@ _PW.NAME BBUF-FREE R@ _PW.ONE BBUF-FREE R> FREE ;
: _PW-INIT ( dir n vfs before after monitor w -- )
    >R DUP 0= IF -24 THROW THEN DUP PMON-RX-ACTIVE? IF -29 THROW THEN R@ _PW.MON !
    DUP 0< IF -24 THROW THEN R@ _PW.AFTER ! DUP 0> 0= IF -24 THROW THEN R@ _PW.BEFORE !
    DUP 0= IF -24 THROW THEN R@ _PW.VFS ! DUP 0> 0= IF -24 THROW THEN
    R@ _PW.DIR BBUF-APPEND R@ _PW.DIR BBUF$ + 1- C@ 47 <> IF 47 R@ _PW.DIR BBUF-BYTE THEN R> DROP ;
: PWATCH-NEW ( dir n vfs before after monitor -- w|0 ior )
    _PW-SIZE ALLOCATE ?DUP IF >R DROP 2DROP 2DROP 2DROP 0 R> EXIT THEN
    DUP >R _PW-SIZE 0 FILL R@ ['] _PW-INIT CATCH ?DUP IF >R DROP 2DROP 2DROP 2DROP R> R> PWATCH-FREE
        0 SWAP EXIT THEN R> 0 ;
: _PW-FIRST ( path n w -- )
    >R R@ _PW.HEAD @ R@ PWATCH-COUNT OR R@ _PW.ONE RTAB-COUNT@ OR IF -29 THROW THEN
    DUP 0> 0= IF -24 THROW THEN R> _PW.ONE BBUF-APPEND ;
: PWATCH-FIRST! ( path n w -- ior )
    ['] _PW-FIRST CATCH DUP IF >R DROP 2DROP R> THEN ;
: _PW-SUB0 ( u count -- u-count|0 ) 2DUP U< IF 2DROP 0 ELSE - THEN ;
: _PW-TRIGGER ( obs w -- )
    >R R@ _PW.ONE RTAB-COUNT@ IF
        R@ PWATCH-COUNT R@ _PW.HEAD @ OR IF DROP R> DROP EXIT THEN
        R@ _PW-HISTORY DUP HISTORY.END @ SWAP HISTORY.CAPACITY @ OVER SWAP _PW-SUB0 SWAP
    ELSE DUP FRAME.SAMPLE-INDEX @ 1+ DUP 0= IF -24 THROW THEN
        DUP R@ _PW.BEFORE @ _PW-SUB0 SWAP DUP R@ _PW.AFTER @ URANGE-VALID? 0= IF -24 THROW THEN
        R@ _PW.AFTER @ + THEN
    2 PICK FRAME.SAMPLE-CLOCK @ 3 ROLL R> _PW-QUEUE ;
: _PW-NAME ( q w -- a n )
    DUP _PW.ONE RTAB-COUNT@ IF NIP _PW.ONE BBUF$ EXIT THEN
    DUP _PW.NAME >R 0 R@ RTAB.COUNT ! _PW.DIR BBUF$ R@ BBUF-APPEND
    DUP _PQ.HAS @ IF S" rx-" ELSE S" window-" THEN R@ BBUF-APPEND
    DUP _PQ.CLOCK @ R@ BBUF-UDEC 45 R@ BBUF-BYTE
    DUP _PQ-OBS ?DUP IF NIP FRAME.SAMPLE-INDEX @ ELSE
        DUP _PQ.FIRST @ R@ BBUF-UDEC 45 R@ BBUF-BYTE _PQ.END @ THEN
    R@ BBUF-UDEC S" .pktclip" R@ BBUF-APPEND R> BBUF$ ;
: _PW-SAVE ( q w -- )
    >R DUP R@ _PW-NAME R@ _PW.VFS @ 3 ROLL
    DUP _PQ.FIRST @ OVER _PQ.END @ 2 PICK _PQ.CLOCK @ PACKET-RX 4 ROLL _PQ-OBS
    R@ _PW.MON @ PCLIP-SAVE-HISTORY THROW 1 R> _PW.COUNT +! ;

\ Mode 0 writes completed intervals, 1 closes the outgoing clock, 2 closes all.
: _PW-WRITE ( mode w -- )
    >R R@ _PW.HEAD BEGIN DUP @ ?DUP WHILE
        2 PICK 0= IF DUP _PQ.END @ R@ _PW-HISTORY HISTORY.END @ U> IF DROP 2DROP R> DROP EXIT THEN THEN
        2 PICK 2 = OVER _PQ.CLOCK @ R@ _PW-HISTORY HISTORY.CLOCK @ = OR IF
            DUP R@ _PW-SAVE DUP R@ _PW.TAIL @ = IF OVER DUP R@ _PW.HEAD = IF DROP 0 THEN R@ _PW.TAIL ! THEN
            DUP @ 2 PICK ! FREE
        ELSE NIP THEN
    REPEAT 2DROP R> DROP ;
: _PW-CONTINUE ( w -- )
    >R R@ _PW.BLOCK @ ?DUP IF
        DUP SAMPLE.CLOCK @ R@ _PW-HISTORY DUP HISTORY.RATE @ 0<> >R HISTORY.CLOCK @ <> R> AND IF 1 R@ _PW-WRITE THEN
        R@ _PW.MON @ PMON-RX-BEGIN THROW 0 R@ _PW.BLOCK ! THEN
    R@ _PW.EVENT @ R@ _PW.MON @ PMON-RX-ACTIVE? OR IF
        BEGIN R@ _PW.EVENT @ ?DUP 0= IF R@ _PW.STAMP @ R@ _PW.MON @ PMON-RX-NEXT THROW
            DUP R@ _PW.EVENT ! THEN ?DUP WHILE R@ _PW-TRIGGER 0 R@ _PW.EVENT ! REPEAT THEN
    R@ _PW.HEAD @ IF 0 R@ _PW-WRITE THEN R> DROP ;
: PWATCH-RESUME ( w -- ior )
    ['] _PW-CONTINUE CATCH DUP IF NIP THEN ;
: _PW-BLOCK ( block stamp w -- )
    >R R@ _PW-CONTINUE R@ _PW.STAMP ! R@ _PW.BLOCK ! R> _PW-CONTINUE ;
: PWATCH-BLOCK ( block stamp w -- ior )
    ['] _PW-BLOCK CATCH DUP IF >R DROP 2DROP R> THEN ;
: _PW-FLUSH ( w -- ) DUP _PW-CONTINUE 2 SWAP _PW-WRITE ;
: PWATCH-FLUSH ( w -- ior ) ['] _PW-FLUSH CATCH DUP IF NIP THEN ;
: _PW-CAPTURE ( stamp w -- taken? )
    >R R@ _PW-CONTINUE R@ _PW.MON @ PMON-CAPTURE-BLOCK DUP 1 = IF 2DROP DROP R> DROP 0 EXIT THEN
    THROW SWAP R@ _PW.STAMP ! R@ _PW.BLOCK ! R> _PW-CONTINUE -1 ;
: PWATCH-CAPTURE ( stamp w -- taken? ior )
    ['] _PW-CAPTURE CATCH DUP IF >R 2DROP 0 R> THEN ;
: _PW-WAV-STEP ( reader stamp w -- more? )
    >R R@ _PW-CONTINUE R@ _PW.STAMP ! R@ _PW.MON @ PMON-WAV-BLOCK THROW ?DUP IF
        R@ _PW.BLOCK ! R> _PW-CONTINUE -1 ELSE 2 R> _PW-WRITE 0 THEN ;
: PWATCH-WAV-STEP ( reader stamp w -- more? ior )
    ['] _PW-WAV-STEP CATCH DUP IF >R DROP 2DROP 0 R> THEN ;
: _PW-WAV ( reader w -- )
    BEGIN 2DUP MS@ 1000000 * SWAP _PW-WAV-STEP WHILE YIELD? REPEAT 2DROP ;
: PWATCH-WAV ( reader w -- ior )
    ['] _PW-WAV CATCH DUP IF >R 2DROP R> THEN ;

\ Generate the packet once. The transmit history retains its real clock even
\ when the operator requests a recording longer than the resident sample ring.
: _PW-TX-FIRST ( clock monitor -- first )
    PMON-TX-HISTORY DUP HISTORY.CLOCK @ ROT = IF HISTORY.END @ ELSE DROP 0 THEN ;
: _PW-RETAIN ( block context -- ior ) 2DROP 0 ;
: _PW-TRANSMIT ( path n vfs raw n lead trail amplitude clock m -- )
    DUP >R 2DUP _PW-TX-FIRST >R R@ -ROT PMON-TX-START THROW
    MS@ 1000000 * ['] _PW-RETAIN 0 2R@ DROP PMON-RENDER ?DUP IF
        NIP 2R@ DROP PMON-TX-CANCEL THROW THEN
    R> SWAP DUP FRAME.SAMPLE-INDEX @ 1+ OVER FRAME.SAMPLE-CLOCK @ PACKET-TX 3 ROLL
    R> PCLIP-SAVE-HISTORY THROW ;
: PMON-TRANSMIT-FILE ( path n vfs raw n lead trail amplitude clock m -- ior )
    ['] _PW-TRANSMIT CATCH DUP IF >R 2DROP 2DROP 2DROP 2DROP 2DROP R> THEN ;

: PWATCH-FILE ( path n vfs clock watch -- ior )
    >R WAV-VFS-OPEN ?DUP IF NIP R> DROP EXIT THEN
    DUP R> SWAP >R PWATCH-WAV R> WAV-VFS-CLOSE ;
: _PW-LISTEN ( continue-xt context watch -- )
    >R OVER 0= IF -24 THROW THEN BEGIN
        R@ _PW.ONE RTAB-COUNT@ 0<> R@ PWATCH-COUNT 0<> AND 0= IF DUP 2 PICK EXECUTE ELSE 0 THEN
    WHILE MS@ 1000000 * R@ _PW-CAPTURE DROP YIELD? REPEAT
    2DROP R> _PW-FLUSH ;
: PWATCH-LISTEN ( continue-xt context watch -- ior )
    ['] _PW-LISTEN CATCH DUP IF >R DROP 2DROP R> THEN ;
