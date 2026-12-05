\ Replay a recording from the caller's mounted filesystem. File and reader
\ state belongs to this call. The monitor and consumer belong to the caller.
REQUIRE packet-monitor.f
REQUIRE ../media/vfs-source.f
REQUIRE packet-display.f
PROVIDED akashic-radio-monitor-file

: _PMF.SOURCE ( f -- source ) WAV-READER-SIZE + ;
: _PMF.CLOCK ( f -- a ) _PMF.SOURCE MEDSRC-VFS-SIZE + ;
: _PMF.CONSUMER ( f -- a ) _PMF.CLOCK CELL+ ;
: _PMF.CONTEXT ( f -- a ) _PMF.CLOCK 2 CELLS + ;
: _PMF.MONITOR ( f -- a ) _PMF.CLOCK 3 CELLS + ;
0 _PMF.MONITOR CELL+ CONSTANT _PMF-SIZE

: _PMF-PLAY ( path len vfs clock xt context monitor f -- )
    >R R@ _PMF.MONITOR ! R@ _PMF.CONTEXT ! R@ _PMF.CONSUMER ! R@ _PMF.CLOCK !
    R@ _PMF.SOURCE MEDSRC-VFS-OPEN THROW
    R@ _PMF.SOURCE R@ _PMF.CLOCK @ R@ WAV-SOURCE-OPEN THROW
    R@ MS@ 1000000 * R@ _PMF.CONSUMER @ R@ _PMF.CONTEXT @ R@ _PMF.MONITOR @ PMON-REPLAY THROW
    R> DROP ;
: PMON-REPLAY-FILE ( path len vfs clock xt context monitor -- ior )
    _PMF-SIZE ALLOCATE ?DUP IF >R 2DROP 2DROP 2DROP 2DROP R> EXIT THEN
    DUP >R _PMF-SIZE 0 FILL R@ ['] _PMF-PLAY CATCH DUP IF
        >R 2DROP 2DROP 2DROP 2DROP R> THEN
    R@ _PMF.SOURCE MEDSRC-RELEASE R> FREE ;

: _PMF-.OBS ( obs ui -- ior )
    >R DUP OBS.DIRECTION @ PACKET-TX = IF ." TX " ELSE ." RX " THEN
    DUP FRAME.DATA @ OVER FRAME.LENGTH @ R@ AX25-UI-DECODE 0= IF
        R@ AX25.PATH @ AX25-ADDRESS-SIZE + R@ AX25-UI-SIZE + RADIO-.ADDRESS
        ."  > " R@ AX25.PATH @ R@ AX25-UI-SIZE + RADIO-.ADDRESS SPACE
    THEN ." port " DUP FRAME.PORT @ U.
    DUP FRAME.SAMPLED? @ IF ." clock " DUP FRAME.SAMPLE-CLOCK @ U.
        ." sample " DUP FRAME.SAMPLE-INDEX @ U. THEN
    DUP FRAME.DATA @ SWAP FRAME.LENGTH @ RADIO-.BYTES CR R> DROP 0 ;
: PMON-INSPECT-FILE ( path len vfs clock monitor -- ior )
    AX25-UI-SIZE 6 + ALLOCATE ?DUP IF >R 2DROP 2DROP 2DROP R> EXIT THEN
    >R ['] _PMF-.OBS R@ ROT PMON-REPLAY-FILE R> FREE ;
