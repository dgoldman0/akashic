\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Exclusive binary use of the guest console serial line. The caller chooses
\ this port only while the console is dedicated to the attached device.
REQUIRE ../io-port.f
REQUIRE ../../utils/uint-range.f
PROVIDED akashic-net-serial-console

: _NSC-STATUS ( port -- status )
    NIO.OPEN-STATE @ CASE
        NIO-OPEN-STATE-OPEN OF NIO-S-OK ENDOF
        NIO-OPEN-STATE-CANCELLED OF NIO-S-CANCELLED ENDOF
        NIO-S-FAILED SWAP
    ENDCASE ;

: _NSC-SEND ( data bytes port -- sent status )
    _NSC-STATUS ?DUP IF >R 2DROP 0 R> EXIT THEN
    2DUP URANGE-VALID? 0= IF 2DROP 0 NIO-S-FAILED EXIT THEN
    DUP >R OVER + SWAP ?DO I C@ EMIT LOOP TX-FLUSH R> NIO-S-OK ;

: _NSC-RECV ( data room port -- got status )
    _NSC-STATUS ?DUP IF >R 2DROP 0 R> EXIT THEN
    2DUP URANGE-VALID? 0= IF 2DROP 0 NIO-S-FAILED EXIT THEN
    OVER + OVER BEGIN 2DUP U> KEY? AND WHILE KEY OVER C! 1+ REPEAT
    NIP SWAP - NIO-S-OK ;

: SERIAL-CONSOLE-BIND ( port -- status )
    DUP 0= OVER 7 AND OR IF DROP NIO-S-FAILED EXIT THEN
    DUP NET-IO-PORT-SIZE URANGE-VALID? 0= IF DROP NIO-S-FAILED EXIT THEN
    DUP NIO-INIT DUP DUP NIO.CONTEXT !
    ['] _NSC-SEND OVER NIO.SEND-XT ! ['] _NSC-RECV SWAP NIO.RECV-XT ! NIO-S-OK ;
