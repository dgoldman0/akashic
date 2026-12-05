\ Service an APRS station through clocked audio capture and managed playback.
\ The caller lends one idle, exclusive monitor and an open durable mailbox.
REQUIRE station-link.f
REQUIRE packet-monitor.f
REQUIRE ../audio/output.f
REQUIRE ../utils/datetime.f
REQUIRE ../utils/byte-buffer.f
PROVIDED akashic-radio-audio-station

: AST-STATION ( link -- station ) ;
: _AS.MON ( l -- a ) STATION-LINK-SIZE + ;
: _AS.LEAD ( l -- a ) _AS.MON CELL+ ;
: _AS.TRAIL ( l -- a ) _AS.MON 2 CELLS + ;
: _AS.PEAK ( l -- a ) _AS.MON 3 CELLS + ;
: _AS.CLOCK ( l -- a ) _AS.MON 4 CELLS + ;
: _AS.STAMP ( l -- a ) _AS.MON 5 CELLS + ;
: _AS.NOW ( l -- a ) _AS.MON 6 CELLS + ;
: _AS.ENABLED ( l -- a ) _AS.MON 7 CELLS + ;
: _AS.READY ( l -- a ) _AS.MON 8 CELLS + ;
: _AS.PCM ( l -- buffer ) _AS.MON 9 CELLS + ;
: _AS.SECOND ( l -- a ) _AS.PCM BBUF-SIZE + ;
: _AS.GEN ( l -- a ) _AS.SECOND CELL+ ;
: _AS.ONLINE ( l -- a ) _AS.SECOND 2 CELLS + ;
: _AS.DROPS ( l -- a ) _AS.SECOND 3 CELLS + ;
: _AS.REASON ( l -- a ) _AS.SECOND 4 CELLS + ;
0 _AS.REASON CELL+ CONSTANT _AST-SIZE
: AST-MONITOR ( l -- monitor ) _AS.MON @ ;
: AST-DISCARDS ( l -- count last-reason ) DUP _AS.DROPS @ SWAP _AS.REASON @ ;

: AST-MODEM! ( lead-flags trailing-flags amplitude tx-clock l -- ior )
    >R R@ _LK.STATE @ IF 2DROP 2DROP R> DROP -29 EXIT THEN
    3 PICK 0> 3 PICK 0> AND 2 PICK 1 32768 WITHIN AND 0= IF 2DROP 2DROP R> DROP -24 EXIT THEN
    R@ _AS.CLOCK ! R@ _AS.PEAK ! R@ _AS.TRAIL ! R> _AS.LEAD ! 0 ;
: _AST-START ( raw n l -- )
    >R R@ _AS.LEAD @ R@ _AS.TRAIL @ R@ _AS.PEAK @
    R@ AST-MONITOR PMON-TX-HISTORY DUP HISTORY.CLOCK @ R@ _AS.CLOCK @ =
    IF HISTORY.END @ ELSE DROP 0 THEN R@ _AS.CLOCK @ R@ AST-MONITOR PMON-TX-START THROW
    0 R@ _AS.PCM RTAB.COUNT ! 0 R> _AS.READY ! ;
: _AST-BLOCK ( block l -- )
    >R DUP SAMPLE.DATA @ SWAP SAMPLE.BYTES @
    DUP AUDIO-OUT-MAX-BYTES R@ _AS.PCM RTAB-COUNT@ - U> IF -18 THROW THEN R> _AS.PCM BBUF-APPEND ;
: _AST-WRITE ( now l -- nio-status )
    >R R@ _LINK-CLAIM-LIVE? 0= IF
        R@ AST-MONITOR PMON-TX-CANCEL 0 R@ _AS.READY ! 0 R@ _AS.PCM RTAB.COUNT !
        R> DROP NIO-S-PENDING EXIT THEN R@ _AS.READY @ 0= IF
        R@ _AS.STAMP @ R@ AST-MONITOR PMON-TX-NEXT THROW
        SWAP ?DUP IF R@ _AST-BLOCK THEN 0= IF R> DROP NIO-S-PENDING EXIT THEN
        -1 R@ _AS.READY !
    THEN
    R@ _AS.PCM BBUF$ 2/ R@ AST-MONITOR PMON-RATE@ 1 0 AUDIO-OUT-TRY-PLAY-S16
    DUP AUDIO-OUT-S-BUSY = IF DROP R> DROP NIO-S-PENDING EXIT THEN
    ?DUP IF NEGATE 256 - THROW THEN 0 R> _AS.READY ! NIO-S-OK ;

: _AST-OPEN ( path count port source duplicate-seconds mailbox lock# monitor l -- )
    >R DUP 0= IF -24 THROW THEN
    DUP PMON-RX-ACTIVE? OVER PMON-TX-ACTIVE? OR IF -29 THROW THEN
    DUP PMON-FRAME-ROOM@ STATION-FRAME-MAX U< IF -18 THROW THEN
    DUP PMON-RATE@ 8000 192001 WITHIN 0= IF -24 THROW THEN
    R@ _AS.MON ! ['] _AST-START ['] _AST-WRITE R@ _LINK-WRITER!
    12 3 12000 1 R@ AST-MODEM! THROW R@ _LINK-OPEN
    R@ STATION-ORIGIN@ R@ AST-MONITOR PMON-ORIGIN! -1 R> _AS.SECOND ! ;
: AST-NEW ( path count port source duplicate-seconds mailbox lock# monitor -- link ior )
    _AST-SIZE ALLOCATE ?DUP IF >R DROP 2DROP 2DROP 2DROP 2DROP 0 R> EXIT THEN
    DUP >R _AST-SIZE 0 FILL R@ ['] _AST-OPEN CATCH ?DUP IF
        >R DROP 2DROP 2DROP 2DROP 2DROP R> R> FREE 0 SWAP EXIT THEN R> 0 ;
: _AST-ABANDON ( l -- )
    DUP AST-MONITOR PMON-TX-CANCEL
    DUP _LK.STATE @ _LINK-CONFIRMING <> IF 0 OVER _LK.STATE ! THEN
    0 OVER _AS.READY ! 0 SWAP _AS.PCM RTAB.COUNT ! ;
: AST-STOP-TX ( l -- ) DUP _AST-ABANDON _LINK-CANCEL ;
: AST-FREE ( l -- )
    ?DUP IF DUP AST-STOP-TX DUP AST-MONITOR PMON-RX-CANCEL DUP _AS.PCM BBUF-FREE FREE THEN ;

: _AST-DELIVER ( obs l -- ior )
    >R R@ _AS.NOW @ R@ _AS.STAMP @ R@ _AS.ENABLED @ R@ _LINK-RECEIVE NIP
    DUP -24 = OVER PERSIST-S-CONFLICT = OR IF R@ _AS.REASON ! 1 R@ _AS.DROPS +! 0 THEN R> DROP ;
: _AST-RECEIVE ( l -- nio-status )
    >R R@ AST-MONITOR PMON-RX-ACTIVE? 0= IF
        R@ AST-MONITOR PMON-CAPTURE DUP 1 = IF DROP R> DROP NIO-S-PENDING EXIT THEN
        DUP -21 = IF DROP R> DROP NIO-S-PENDING EXIT THEN THROW
    THEN R@ _AS.STAMP @ ['] _AST-DELIVER R@ R> AST-MONITOR PMON-DRAIN THROW NIO-S-OK ;

\ Durable deadlines use whole seconds. A new store generation wakes an idle
\ sender immediately, including a message queued in the same second.
: _AST-WORK? ( online? l -- flag )
    >R R@ _AS.ONLINE @ OVER <> SWAP R@ _AS.ONLINE !
    R@ _AS.NOW @ DUP R@ _AS.SECOND @ <> ROT OR SWAP R@ _AS.SECOND !
    R@ STATION-GENERATION@ DUP R@ _AS.GEN @ <> ROT OR SWAP R@ _AS.GEN !
    R@ _LK.STATE @ 0<> OR R> _LK.HEAD @ 0<> OR ;
: _AST-SERVICE ( l -- nio-status )
    >R R@ _AS.ENABLED @ AUDIO-OUT-SINK? AND DUP R@ _AST-WORK? 0= IF DROP R> DROP NIO-S-PENDING EXIT THEN
    IF R@ _AS.NOW @ R@ ['] _LINK-SEND CATCH ?DUP IF
        >R 2DROP R>
        R@ _AST-ABANDON THROW THEN
    ELSE R@ _LK.STATE @ IF R@ _AST-ABANDON THEN
        R@ _AS.NOW @ R@ _LINK-EXPIRE THROW DROP NIO-S-PENDING THEN R> DROP ;
: _AST-POLL ( unix-seconds stamp-ns transmit? l -- nio-status )
    >R 2 PICK 0< IF -24 THROW THEN 0<> DUP R@ _AS.ENABLED !
    0= IF R@ AST-STOP-TX THEN R@ _AS.STAMP ! R@ _AS.NOW !
    R@ _AST-RECEIVE R> _AST-SERVICE DUP NIO-S-PENDING = IF DROP ELSE NIP THEN ;
: AST-POLL-AT ( unix-seconds stamp-ns transmit? l -- nio-status ior )
    ['] _AST-POLL CATCH DUP IF >R 2DROP 2DROP NIO-S-FAILED R> THEN ;
: AST-POLL ( transmit? l -- nio-status ior )
    DT-CLOCK-VALID? 0= IF 2DROP NIO-S-FAILED -24 EXIT THEN
    DT-NOW-S MS@ 1000000 * 2SWAP AST-POLL-AT ;

\ The predicate takes the caller's context and returns true to continue.
\ The calling KDOS task yields between polls and owns its termination policy.
: _AST-RUN ( transmit? continue-xt context l -- )
    >R OVER 0= IF -24 THROW THEN
    BEGIN DUP 2 PICK EXECUTE WHILE
        2 PICK R@ AST-POLL NIP THROW YIELD?
    REPEAT DROP 2DROP R> DROP ;
: AST-RUN ( transmit? continue-xt context l -- ior )
    ['] _AST-RUN CATCH DUP IF >R 2DROP 2DROP R> THEN ;
