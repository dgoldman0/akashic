\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ An APRS station attached to a KISS modem through an Akashic byte port.
\ The caller owns the mailbox and transport. Each instance owns its partial
\ reads, its pending reply, and one encoded transmission until handoff.
REQUIRE station-link.f
REQUIRE ../net/kiss.f
REQUIRE ../utils/datetime.f
PROVIDED akashic-radio-kiss-link

\ Maximum complete UI frame accepted by this AX.25 profile, including an
\ extended protocol identifier. A KISS data frame may escape every octet.
STATION-FRAME-MAX 1+ 2* 2 + CONSTANT _KST-WIRE-ROOM

: KST-STATION ( k -- station ) ;
: _KS.NIO ( k -- a ) STATION-LINK-SIZE + ;
: _KS.PORT ( k -- a ) _KS.NIO CELL+ ;
: _KS.SOURCE ( k -- a ) _KS.NIO 2 CELLS + ;
: _KS.RX ( k -- rx ) _KS.NIO 3 CELLS + ;
: _KS.TX ( k -- tx ) _KS.RX KISS-RX-SIZE + ;
: _KS.INPUT ( k -- frame ) _KS.TX KISS-TX-SIZE + ;
: _KS.PACKET ( k -- a ) _KS.INPUT FRAME-DESC-SIZE + ;
: _KS.WINDOW ( k -- a ) _KS.PACKET AX25-UI-MAX-BYTES + ;
: _KS.WIRE ( k -- a ) _KS.WINDOW AX25-UI-MAX-BYTES + ;
0 _KS.WIRE _KST-WIRE-ROOM + CONSTANT _KST-SIZE

: _KST-ENCODE ( raw n k -- )
    >R R@ _KS.PORT @ R@ _KS.WIRE _KST-WIRE-ROOM KISS-ENCODE THROW
    R@ _KS.WIRE SWAP R> _KS.TX KISS-TX-START THROW ;
: _KST-WRITE ( now k -- nio-status )
    >R R@ _KS.TX KISS-TX-REMAINING$ DROP R@ _KS.WIRE = IF
        R@ _LINK-CLAIM-LIVE? 0= IF R> DROP NIO-S-PENDING EXIT THEN ELSE DROP THEN
    R@ _KS.NIO @ R> _KS.TX KISS-WRITE ;
: _KST-DECODER ( k -- )
    >R R@ _KS.PACKET AX25-UI-MAX-BYTES R@ _KS.WINDOW AX25-UI-MAX-BYTES R> _KS.RX KISS-RX-INIT THROW ;
: _KST-OPEN ( path count port source duplicate-seconds mailbox lock# k -- )
    >R 4 PICK 16 U< 0= IF -24 THROW THEN
    4 PICK R@ _KS.PORT ! 3 PICK R@ _KS.SOURCE !
    ['] _KST-ENCODE ['] _KST-WRITE R@ _LINK-WRITER!
    R@ _KST-DECODER R> _LINK-OPEN ;
: KST-NEW ( path count port source duplicate-seconds mailbox lock# -- k ior )
    _KST-SIZE ALLOCATE ?DUP IF >R 2DROP 2DROP 2DROP 2DROP 0 R> EXIT THEN
    DUP >R _KST-SIZE 0 FILL R@ ['] _KST-OPEN CATCH ?DUP IF
        >R 2DROP 2DROP 2DROP 2DROP R> R> FREE 0 SWAP EXIT THEN R> 0 ;

\ After an interrupted write the mailbox keeps its claimed attempt unknown.
\ A fresh connection starts on a delimiter and never carries an old suffix.
: KST-STOP-TX ( k -- ) _LINK-CANCEL ;
: KST-ATTACH ( open-byte-port-or-zero k -- ior )
    OVER IF OVER NET-IO-PORT-SIZE FRAME-RECORD? 0= IF 2DROP -24 EXIT THEN
        OVER NET-IO-PORT-SIZE 2 PICK _KST-SIZE FRAME-SEPARATE? 0= IF 2DROP -24 EXIT THEN
        OVER NIO.OPEN-STATE @ NIO-OPEN-STATE-OPEN <> IF 2DROP -24 EXIT THEN THEN
    DUP KST-STOP-TX DUP _KST-DECODER _KS.NIO ! 0 ;
: KST-FREE ( k -- ) ?DUP IF DUP KST-STOP-TX FREE THEN ;
: KST-RX-DISCARDS ( k -- malformed oversize ) _KS.RX KISS-RX-DISCARDS ;

: _KST-IN-FRAME ( stamp k -- ior )
    >R R@ _KS.RX FRAME-BUFFER@ R@ _KS.RX KISS.PORT @ R@ _KS.SOURCE @
    4 ROLL R> _KS.INPUT FRAME-INIT ;
: _KST-ACCEPT ( now stamp reply? k -- id ior )
    >R OVER R@ _KST-IN-FRAME ?DUP IF >R DROP 2DROP 0 R> R> DROP EXIT THEN
    R@ _KS.INPUT 3 ROLL 3 ROLL 3 ROLL R> _LINK-RECEIVE ;
: KST-RECEIVE ( now stamp reply? k -- id nio-status ior )
    DUP _KS.NIO @ 0= IF 2DROP 2DROP 0 NIO-S-PENDING 0 EXIT THEN
    2DUP _LK.HEAD @ 0<> AND IF 2DROP 2DROP 0 NIO-S-PENDING 0 EXIT THEN
    DUP >R _KS.NIO @ R@ _KS.RX KISS-READ ?DUP IF
        >R DROP 2DROP 0 R> 0 R> DROP EXIT THEN
    R@ _KST-ACCEPT R> _KS.RX KISS-RELEASE NIO-S-OK SWAP ;

: KST-SEND ( now k -- nio-status ior )
    DUP _KS.NIO @ 0= IF 2DROP NIO-S-PENDING 0 EXIT THEN
    ['] _LINK-SEND CATCH DUP IF >R 2DROP NIO-S-FAILED R> THEN ;
: KST-EXPIRE ( now k -- id-or-zero ior ) _LINK-EXPIRE ;

\ Poll one input frame and one transmit opportunity. Read-only operation
\ drops pending reply bytes and services expiry without arming the modem.
: _KST-POLL ( now stamp transmit? k -- nio-status )
    >R DUP 0= IF R@ KST-STOP-TX THEN
    2 PICK 2 PICK 2 PICK R@ KST-RECEIVE THROW NIP
    DUP NIO-S-OK <> OVER NIO-S-PENDING <> AND IF >R DROP 2DROP R> R> DROP EXIT THEN
    SWAP R@ _KS.NIO @ 0<> AND IF 2 PICK R@ KST-SEND THROW
    ELSE 2 PICK R@ KST-EXPIRE THROW DROP NIO-S-PENDING THEN
    DUP NIO-S-PENDING = IF DROP ELSE NIP THEN
    DUP NIO-S-PENDING = IF 2 PICK R@ KST-STATION STATION-TIDY THROW THEN >R 2DROP R> R> DROP ;
: KST-POLL-AT ( now stamp transmit? k -- nio-status ior )
    ['] _KST-POLL CATCH DUP IF >R 2DROP 2DROP NIO-S-FAILED R> THEN ;
: KST-POLL ( transmit? k -- nio-status ior )
    DT-CLOCK-VALID? 0= IF 2DROP NIO-S-FAILED -24 EXIT THEN
    DT-NOW-S MS@ 1000000 * 2SWAP KST-POLL-AT ;
