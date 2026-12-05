\ An APRS station attached to a KISS modem through an Akashic byte port.
\ The caller owns the mailbox and transport. Each instance owns its partial
\ reads, its pending reply, and one encoded transmission until handoff.
REQUIRE station.f
REQUIRE ../net/kiss.f
REQUIRE ../utils/datetime.f
PROVIDED akashic-radio-kiss-link

\ Maximum complete UI frame accepted by this AX.25 profile, including an
\ extended protocol identifier. A KISS data frame may escape every octet.
STATION-FRAME-MAX 1+ 2* 2 + CONSTANT _KST-WIRE-ROOM

: KST-STATION ( k -- station ) ;
: _KS.NIO ( k -- a ) STATION-SIZE + ;
: _KS.PORT ( k -- a ) _KS.NIO CELL+ ;
: _KS.SOURCE ( k -- a ) _KS.NIO 2 CELLS + ;
: _KS.ID ( k -- a ) _KS.NIO 3 CELLS + ;
: _KS.ATTEMPT ( k -- a ) _KS.NIO 4 CELLS + ;
: _KS.STATE ( k -- a ) _KS.NIO 5 CELLS + ;
: _KS.REPLY-N ( k -- a ) _KS.NIO 6 CELLS + ;
: _KS.LAST-REPLY ( k -- a ) _KS.NIO 7 CELLS + ;
: _KS.RX ( k -- rx ) _KS.NIO 8 CELLS + ;
: _KS.TX ( k -- tx ) _KS.RX KISS-RX-SIZE + ;
: _KS.INPUT ( k -- frame ) _KS.TX KISS-TX-SIZE + ;
: _KS.SLOT ( k -- frame ) _KS.INPUT FRAME-DESC-SIZE + ;
: _KS.QUEUE ( k -- queue ) _KS.SLOT FRAME-DESC-SIZE + ;
1 FRAME-PORT-BYTES CONSTANT _KST-QUEUE-ROOM
: _KS.PACKET ( k -- a ) _KS.QUEUE _KST-QUEUE-ROOM + ;
: _KS.WINDOW ( k -- a ) _KS.PACKET AX25-UI-MAX-BYTES + ;
: _KS.REPLY ( k -- a ) _KS.WINDOW AX25-UI-MAX-BYTES + ;
: _KS.WIRE ( k -- a ) _KS.REPLY STATION-FRAME-MAX + ;
0 _KS.WIRE _KST-WIRE-ROOM + CONSTANT _KST-SIZE

: _KST-DECODER ( k -- )
    >R R@ _KS.PACKET AX25-UI-MAX-BYTES R@ _KS.WINDOW AX25-UI-MAX-BYTES R> _KS.RX KISS-RX-INIT THROW ;
: _KST-OPEN ( path count port source duplicate-seconds mailbox lock# k -- )
    >R 4 PICK 16 U< 0= IF -24 THROW THEN
    1 R@ _KS.QUEUE _KST-QUEUE-ROOM FRAME-PORT-INIT THROW
    3 PICK R@ _KS.PORT ! 2 PICK R@ _KS.SOURCE !
    R@ _KST-DECODER R@ _KS.QUEUE -ROT
    R> KST-STATION STATION-OPEN THROW ;
: KST-NEW ( path count port source duplicate-seconds mailbox lock# -- k ior )
    _KST-SIZE ALLOCATE ?DUP IF >R 2DROP 2DROP 2DROP 2DROP 0 R> EXIT THEN
    DUP >R _KST-SIZE 0 FILL R@ ['] _KST-OPEN CATCH ?DUP IF
        >R 2DROP 2DROP 2DROP 2DROP R> R> FREE 0 SWAP EXIT THEN R> 0 ;

\ After an interrupted write the mailbox keeps its claimed attempt unknown.
\ A fresh connection starts on a delimiter and never carries an old suffix.
: KST-STOP-TX ( k -- ) 0 OVER _KS.STATE ! 0 SWAP _KS.REPLY-N ! ;
: KST-ATTACH ( open-byte-port-or-zero k -- ior )
    OVER IF OVER NET-IO-PORT-SIZE FRAME-RECORD? 0= IF 2DROP -24 EXIT THEN
        OVER NET-IO-PORT-SIZE 2 PICK _KST-SIZE FRAME-SEPARATE? 0= IF 2DROP -24 EXIT THEN
        OVER NIO.OPEN-STATE @ NIO-OPEN-STATE-OPEN <> IF 2DROP -24 EXIT THEN THEN
    DUP KST-STOP-TX DUP _KST-DECODER _KS.NIO ! 0 ;
: KST-FREE ( k -- ) ?DUP IF FREE THEN ;

: _KST-IN-FRAME ( stamp k -- ior )
    >R R@ _KS.RX FRAME-BUFFER@ R@ _KS.RX KISS.PORT @ R@ _KS.SOURCE @
    4 ROLL R> _KS.INPUT FRAME-INIT ;
: _KST-ARM ( stamp k -- ior )
    >R R@ _KS.REPLY STATION-FRAME-MAX R@ _KS.SLOT 3 ROLL R> KST-STATION STATION-OUTPUT! ;
: _KST-COLLECT ( reply? k -- ior )
    >R STATION-FRAME-MAX R@ _KS.QUEUE FRAME-TAKE
    DUP CHAN-WOULD-BLOCK = IF DROP 2DROP DROP R> DROP 0 EXIT THEN
    ?DUP IF >R 2DROP DROP R> R> DROP EXIT THEN
    NIP SWAP IF R@ _KS.REPLY-N ! ELSE DROP THEN R> DROP 0 ;
: _KST-ACCEPT ( now stamp reply? k -- id ior )
    >R SWAP DUP R@ _KST-IN-FRAME ?DUP IF >R 2DROP DROP 0 R> R> DROP EXIT THEN
    R@ _KST-ARM ?DUP IF >R 2DROP 0 R> R> DROP EXIT THEN
    SWAP R@ _KS.INPUT SWAP R@ KST-STATION STATION-RECEIVE
    R@ KST-STATION STATION-OUTPUT-CANCEL DROP
    ROT R> _KST-COLLECT OVER IF DROP ELSE NIP THEN ;
: KST-RECEIVE ( now stamp reply? k -- id nio-status ior )
    DUP _KS.NIO @ 0= IF 2DROP 2DROP 0 NIO-S-PENDING 0 EXIT THEN
    2DUP _KS.REPLY-N @ 0<> AND IF 2DROP 2DROP 0 NIO-S-PENDING 0 EXIT THEN
    DUP >R _KS.NIO @ R@ _KS.RX KISS-READ ?DUP IF
        >R DROP 2DROP 0 R> 0 R> DROP EXIT THEN
    R@ _KST-ACCEPT R> _KS.RX KISS-RELEASE NIO-S-OK SWAP ;

\ STATE 1 writes a reply, 2 writes a durable attempt, and 3 records its
\ completed handoff. A storage error in state 3 never retransmits the bytes.
: _KST-ENCODE ( raw n k -- )
    >R R@ _KS.PORT @ R@ _KS.WIRE _KST-WIRE-ROOM KISS-ENCODE THROW
    R@ _KS.WIRE SWAP R> _KS.TX KISS-TX-START THROW ;
: _KST-REPLY ( k -- )
    >R R@ _KS.REPLY R@ _KS.REPLY-N @ R@ _KST-ENCODE
    0 R@ _KS.REPLY-N ! -1 R@ _KS.LAST-REPLY ! 1 R> _KS.STATE ! ;
: _KST-CLAIM ( now k -- )
    >R -1 R@ KST-STATION STATION-PREPARE THROW
    2 PICK IF R@ _KST-ENCODE R@ _KS.ATTEMPT ! R@ _KS.ID !
        0 R@ _KS.LAST-REPLY ! 2 R@ _KS.STATE !
    ELSE 2DROP 2DROP THEN R> DROP ;
: _KST-FINISH ( now k -- )
    >R R@ _KS.ID @ R@ _KS.ATTEMPT @ ROT -1 R@ KST-STATION STATION-HANDOFF THROW
    0 R> _KS.STATE ! ;
: _KST-SEND ( now k -- nio-status )
    >R R@ _KS.NIO @ 0= IF DROP R> DROP NIO-S-PENDING EXIT THEN
    R@ _KS.STATE @ 0= IF
        R@ _KS.REPLY-N @ R@ _KS.LAST-REPLY @ 0= AND IF R@ _KST-REPLY ELSE
            DUP R@ _KST-CLAIM
            R@ _KS.STATE @ 0= R@ _KS.REPLY-N @ 0<> AND IF R@ _KST-REPLY THEN
        THEN
    THEN R@ _KS.STATE @ 0= IF DROP R> DROP NIO-S-PENDING EXIT THEN
    R@ _KS.STATE @ 3 <> IF
        R@ _KS.NIO @ R@ _KS.TX KISS-WRITE ?DUP IF NIP R> DROP EXIT THEN
        R@ _KS.STATE @ 1 = IF 0 R> _KS.STATE ! DROP NIO-S-OK EXIT THEN
        3 R@ _KS.STATE !
    THEN R> _KST-FINISH NIO-S-OK ;
: KST-SEND ( now k -- nio-status ior )
    ['] _KST-SEND CATCH DUP IF >R 2DROP NIO-S-FAILED R> THEN ;
: KST-EXPIRE ( now k -- id-or-zero ior )
    KST-STATION 0 SWAP STATION-PREPARE >R 2DROP DROP R> ;

\ Poll one input frame and one transmit opportunity. Read-only operation
\ drops pending reply bytes and services expiry without arming the modem.
: _KST-POLL ( now stamp transmit? k -- nio-status )
    >R DUP 0= IF R@ KST-STOP-TX THEN
    2 PICK 2 PICK 2 PICK R@ KST-RECEIVE THROW NIP
    DUP NIO-S-OK <> OVER NIO-S-PENDING <> AND IF >R DROP 2DROP R> R> DROP EXIT THEN
    SWAP R@ _KS.NIO @ 0<> AND IF 2 PICK R@ KST-SEND THROW
    ELSE 2 PICK R@ KST-EXPIRE THROW DROP NIO-S-PENDING THEN
    DUP NIO-S-PENDING = IF DROP ELSE NIP THEN >R 2DROP R> R> DROP ;
: KST-POLL-AT ( now stamp transmit? k -- nio-status ior )
    ['] _KST-POLL CATCH DUP IF >R 2DROP 2DROP NIO-S-FAILED R> THEN ;
: KST-POLL ( transmit? k -- nio-status ior )
    DT-CLOCK-VALID? 0= IF 2DROP NIO-S-FAILED -24 EXIT THEN
    DT-NOW-S MS@ 1000000 * 2SWAP KST-POLL-AT ;
