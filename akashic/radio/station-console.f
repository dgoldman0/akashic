\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Inspect an APRS mailbox on the operator's text console. All reads use
\ the published delivery interface. Each detail view owns its decode scratch.
REQUIRE station-volume.f
REQUIRE station.f
REQUIRE packet-display.f
REQUIRE ../net/aprs/message.f
PROVIDED akashic-radio-station-console

: _SMC.MSG ( scratch -- message ) AX25-UI-SIZE + ;
: _SMC.CALL ( scratch -- addr ) _SMC.MSG APRS-MESSAGE-SIZE + ;
0 _SMC.CALL 6 + CONSTANT _SMC-SIZE

: _SMC-.STATE ( state -- )
    CASE DELIVERY-QUEUED OF ." queued" ENDOF DELIVERY-UNKNOWN OF ." unknown" ENDOF
        DELIVERY-SUBMITTED OF ." submitted" ENDOF DELIVERY-ACKED OF ." acknowledged" ENDOF
        DELIVERY-REJECTED OF ." rejected" ENDOF DELIVERY-EXPIRED OF ." expired" ENDOF
        DELIVERY-RECEIVED OF ." received" ENDOF DELIVERY-REFUSED OF ." refused" ENDOF
        PERSIST-S-CORRUPT THROW ENDCASE ;
: _SMC-.STATUS ( state attempts time expires -- )
    2SWAP SWAP _SMC-.STATE ."  attempts " U. SWAP ." time " U. ." expires " U. CR ;
: _SMC-.ATTEMPTS ( id mailbox count -- )
    0 ?DO 2DUP I 1+ SWAP DELIVERY-ATTEMPT THROW
        ." attempt " I 1+ U. DUP DELIVERY-UNKNOWN = >R _SMC-.STATE
        SWAP ."  started " U. R> IF DROP ELSE ." finished " U. THEN CR LOOP 2DROP ;
: _SMC-.ENVELOPE ( bytes n scratch -- )
    >R 2DUP R@ AX25-UI-DECODE THROW
    R@ AX25.INFO @ R@ AX25.LENGTH @ R@ _SMC.MSG APRS-MESSAGE-DECODE THROW
    R@ AX25.PATH @ AX25-ADDRESS-SIZE + R@ _SMC.CALL RADIO-.ADDRESS
    ."  > " R@ _SMC.MSG APRS.ADDRESS 2@ TYPE SPACE R@ _SMC.MSG APRS.BODY 2@ TYPE
    R> _SMC.MSG APRS.ID 2@ DUP IF ."  {" TYPE ELSE 2DROP THEN CR RADIO-.BYTES CR ;
: _SMC-SHOW ( id mailbox scratch -- )
    >R 2DUP DELIVERY-STATUS THROW 2 PICK >R 5 PICK U. _SMC-.STATUS
    2DUP DELIVERY-PAYLOAD THROW R> R> SWAP >R _SMC-.ENVELOPE R> _SMC-.ATTEMPTS ;
: SMB-SHOW ( id box -- status )
    SMB-DELIVERY _SMC-SIZE ALLOCATE ?DUP IF >R DROP 2DROP R> EXIT THEN
    DUP >R ['] _SMC-SHOW CATCH DUP IF >R DROP 2DROP R> THEN R> FREE ;
: _SMC-LIST ( mailbox next-xt -- )
    2>R 0 BEGIN 2R@ EXECUTE THROW DUP WHILE
        DUP U. DUP 2R@ DROP DELIVERY-STATUS THROW _SMC-.STATUS
    REPEAT DROP 2R> 2DROP ;
: _SMC-ROWS ( box next-xt -- status )
    SWAP SMB-DELIVERY SWAP ['] _SMC-LIST CATCH DUP IF >R 2DROP R> THEN ;
: SMB-INBOX. ( box -- status ) ['] DELIVERY-NEXT-IN _SMC-ROWS ;
: SMB-OUTBOX. ( box -- status ) ['] DELIVERY-NEXT-OUT _SMC-ROWS ;
: SMB-USAGE. ( box -- )
    SMB-DELIVERY DUP DELIVERY-USAGE 2SWAP SWAP ." page bytes " U. ." segment bytes " U.
    SWAP ." root reserve " U. ." volume allowance " U. CR
    DUP DELIVERY-REUSE@ SWAP ." retired pages " U. ." reusable pages " U.
    DELIVERY-REMOVED THROW SWAP ." removed " U. ." removed bytes " U. CR ;
: SMB-REMOVE ( id box -- status ) SMB-DELIVERY DELIVERY-REMOVE ;

\ The recommended policy for a station: finished sent messages go AGE
\ seconds after their last transition, received mail stays until the
\ operator removes it, and a full volume refuses new mail by withholding
\ the acknowledgement. Upkeep runs once a second with eight steps.
1 CONSTANT SMB-TIDY-SECONDS
8 CONSTANT SMB-TIDY-STEPS
: SMB-POLICY ( age box station -- ior )
    >R SMB-DELIVERY 0 SWAP DELIVERY-RETENTION! ?DUP IF R> DROP EXIT THEN
    SMB-TIDY-SECONDS SMB-TIDY-STEPS R> STATION-TIDY! ;
