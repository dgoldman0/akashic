\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Headless APRS endpoint. The caller serializes service and receive calls
\ and lends one owned descriptor and buffer for each outbound frame.
REQUIRE ../net/aprs/message.f
REQUIRE ../net/ax25-ui.f
REQUIRE ../net/frame-port.f
REQUIRE ../net/delivery/mailbox.f
PROVIDED akashic-radio-station

: _ST.MAIL ( s -- a ) ;
: _ST.PORT ( s -- a ) CELL+ ;
: _ST.SOURCE ( s -- a ) 2 CELLS + ;
: _ST.QUEUE ( s -- a ) 3 CELLS + ;
: _ST.WINDOW ( s -- a ) 4 CELLS + ;
: _ST.COUNT ( s -- a ) 5 CELLS + ;
: _ST.LOCAL-N ( s -- a ) 6 CELLS + ;
: _ST.NOW ( s -- a ) 7 CELLS + ;
: _ST.EXPIRES ( s -- a ) 8 CELLS + ;
: _ST.RETRY ( s -- a ) 9 CELLS + ;
: _ST.ID ( s -- a ) 10 CELLS + ;
: _ST.ATTEMPT ( s -- a ) 11 CELLS + ;
: _ST.BUFFER ( s -- pair ) 12 CELLS + ;
: _ST.SLOT ( s -- a ) 14 CELLS + ;
: _ST.STAMP ( s -- a ) 15 CELLS + ;
: _ST.RAW ( s -- pair ) 16 CELLS + ;
: _ST.SERIAL ( s -- a ) 18 CELLS + ;
: _ST.DISCARDS ( s -- a ) 19 CELLS + ;
: _ST.REASON ( s -- a ) 20 CELLS + ;
: _ST.TIDY-EVERY ( s -- a ) 21 CELLS + ;
: _ST.TIDY-STEPS ( s -- a ) 22 CELLS + ;
: _ST.TIDIED ( s -- a ) 23 CELLS + ;
: _ST.UI ( s -- ui ) 24 CELLS + ;
: _ST.OLD ( s -- ui ) _ST.UI AX25-UI-SIZE + ;
: _ST.MSG ( s -- msg ) _ST.OLD AX25-UI-SIZE + ;
: _ST.PATH ( s -- a ) _ST.MSG APRS-MESSAGE-SIZE + ;
: _ST.LOCAL ( s -- a ) _ST.PATH AX25-PATH-MAX AX25-ADDRESS-SIZE * + ;
: _ST.PEER ( s -- a ) _ST.LOCAL APRS-ADDRESS-MAX + ;
: _ST.KEY ( s -- a ) _ST.PEER APRS-ADDRESS-MAX + ;
: _ST.NUMBER ( s -- a ) _ST.KEY APRS-ADDRESS-MAX + APRS-ID-MAX + ;
: _ST.CALL ( s -- a ) _ST.NUMBER APRS-ID-MAX + ;
: _ST.INFO ( s -- a ) _ST.CALL AX25-ADDRESS-SIZE + ;
: _ST.WIRE ( s -- a ) _ST.INFO APRS-MESSAGE-MAX + ;
AX25-PATH-MAX AX25-ADDRESS-SIZE * 2 + APRS-MESSAGE-MAX + CONSTANT STATION-FRAME-MAX
0 _ST.WIRE STATION-FRAME-MAX + 7 + -8 AND CONSTANT STATION-SIZE

: _ST-NAME ( wire output -- n )
    >R R@ 6 AX25-ADDRESS@ THROW DROP DUP 0= IF DROP R> DROP EXIT THEN
    OVER R> + >R 45 R@ C! DUP 10 >= IF 49 R@ 1+ C! 10 - 48 + R> 2 + C! 3 +
    ELSE 48 + R> 1+ C! 2 + THEN ;
: _ST-LOCAL$ ( st -- a n ) DUP _ST.LOCAL SWAP _ST.LOCAL-N @ ;
: _ST-ROUTE ( info n st -- )
    >R R@ _ST.PATH R@ _ST.COUNT @ 3 240 2ROT R> _ST.UI AX25-UI! ;

: _ST-BIND-PATH ( path count delivery st -- local-length )
    SWAP >R >R 2DUP 3 240 0 0 R@ _ST.OLD AX25-UI!
    R@ _ST.OLD AX25-UI-BYTES 0= IF -24 THROW THEN
    DROP AX25-ADDRESS-SIZE + R@ _ST.PEER _ST-NAME
    DUP R> _ST.PEER SWAP R> DELIVERY-BIND-OWNER THROW ;
: _ST-OPEN ( path count port source output-port duplicate-seconds delivery st -- )
    >R R@ STATION-SIZE FRAME-RECORD? 0= IF -24 THROW THEN
    DUP DELIVERY-SIZE FRAME-RECORD? 0= IF -24 THROW THEN
    R@ STATION-SIZE 2 PICK DELIVERY-SEPARATE? 0= IF -24 THROW THEN
    5 PICK 2 AX25-PATH-MAX 1+ WITHIN 0= IF -24 THROW THEN
    6 PICK 6 PICK AX25-ADDRESS-SIZE * R@ STATION-SIZE FRAME-BUFFER-FITS? 0= IF -24 THROW THEN
    2 PICK 0= 2 PICK 0> 0= OR IF -24 THROW THEN
    6 PICK 6 PICK 2 PICK R@ _ST-BIND-PATH DUP R@ _ST.LOCAL-N !
    R@ _ST.PEER R@ _ST.LOCAL ROT MOVE
    R@ _ST.MAIL ! R@ _ST.WINDOW ! R@ _ST.QUEUE ! R@ _ST.SOURCE ! R@ _ST.PORT !
    DUP R@ _ST.COUNT ! AX25-ADDRESS-SIZE * R@ _ST.PATH SWAP MOVE 0 R@ _ST.SLOT !
    0 R@ _ST.DISCARDS ! 0 R@ _ST.REASON ! 0 R@ _ST.TIDY-EVERY ! -1 R> _ST.TIDIED ! ;
: STATION-OPEN ( path count port source output-port duplicate-seconds delivery st -- ior )
    ['] _ST-OPEN CATCH DUP IF >R 2DROP 2DROP 2DROP 2DROP R> THEN ;

: _ST-MEMORY? ( a n st -- flag )
    >R 2DUP R@ STATION-SIZE FRAME-BUFFER-FITS? 0= IF 2DROP R> DROP 0 EXIT THEN
    R> _ST.MAIL @ DELIVERY-SEPARATE? ;
: STATION-OUTPUT! ( data room frame arrival-ns st -- ior )
    >R R@ _ST.SLOT @ IF 2DROP 2DROP R> DROP PERSIST-S-BUSY EXIT THEN
    OVER FRAME-DESC-SIZE FRAME-RECORD? 0= IF 2DROP 2DROP R> DROP -24 EXIT THEN
    2OVER R@ _ST-MEMORY? 2 PICK FRAME-DESC-SIZE R@ _ST-MEMORY? AND
    0= IF 2DROP 2DROP R> DROP -24 EXIT THEN
    2OVER 3 PICK FRAME-DESC-SIZE FRAME-BUFFER-FITS? 0= IF 2DROP 2DROP R> DROP -24 EXIT THEN
    R@ _ST.STAMP ! R@ _ST.SLOT ! R> _ST.BUFFER 2! 0 ;
: STATION-OUTPUT-CANCEL ( st -- frame-or-zero )
    _ST.SLOT DUP @ 0 ROT ! ;

: STATION-OFFER ( wire n st -- ior )
    >R R@ _ST.SLOT @ 0= IF 2DROP R> DROP CHAN-WOULD-BLOCK EXIT THEN
    2DUP FRAME-SPAN? 0= IF 2DROP R> DROP -24 EXIT THEN
    DUP R@ _ST.BUFFER 2@ NIP U> IF 2DROP R> DROP CHAN-NEED-SPACE EXIT THEN
    TUCK R@ _ST.BUFFER 2@ DROP SWAP MOVE
    R@ _ST.BUFFER 2@ DROP SWAP R@ _ST.PORT @ R@ _ST.SOURCE @ R@ _ST.STAMP @
    R@ _ST.SLOT @ FRAME-INIT ?DUP IF R> DROP EXIT THEN
    R@ _ST.SLOT @ R@ _ST.QUEUE @ FRAME-OFFER DUP CHAN-OK = IF 0 R@ _ST.SLOT ! THEN
    R> DROP ;

: _ST-PACKET ( st -- wire n )
    >R R@ _ST.MSG R@ _ST.INFO APRS-MESSAGE-MAX APRS-MESSAGE-ENCODE THROW
    R@ _ST.INFO SWAP R@ _ST-ROUTE
    R@ _ST.UI R@ _ST.WIRE STATION-FRAME-MAX AX25-UI-ENCODE THROW R> _ST.WIRE SWAP ;
: _ST-KEY ( peer n id n st -- a n )
    >R DUP 0= IF 2DROP 2DROP R> DROP 0 0 EXIT THEN
    R@ _ST.KEY 9 32 FILL 2SWAP R@ _ST.KEY SWAP MOVE
    TUCK R@ _ST.KEY 9 + SWAP MOVE R> _ST.KEY SWAP 9 + ;

: _ST-SSID ( digits n -- ssid )
    DUP 1 = IF DROP C@ 48 - DUP 1 10 WITHIN 0= IF -24 THROW THEN EXIT THEN
    2 <> IF -24 THROW THEN DUP C@ 49 <> IF -24 THROW THEN
    1+ C@ 48 - DUP 6 U< 0= IF -24 THROW THEN 10 + ;
: _ST-CHECK-PEER ( st -- )
    >R R@ _ST.MSG APRS.ADDRESS 2@ 2DUP 45 SCAN DUP IF
        >R 1+ R@ 1- _ST-SSID R> SWAP >R - R>
    ELSE 2DROP 0 THEN 0 R> _ST.CALL AX25-ADDRESS! THROW ;

: _ST-QUEUE ( st -- id )
    >R R@ _ST-PACKET R@ _ST.RAW 2! R@ _ST-CHECK-PEER
    R@ _ST.MSG APRS.ADDRESS 2@ R@ _ST.MSG APRS.ID 2@ R@ _ST-KEY
    R@ _ST.RAW 2@ R@ _ST.NOW @ R@ _ST.EXPIRES @ R@ _ST.RETRY @
    R> _ST.MAIL @ DELIVERY-QUEUE THROW ;
: STATION-QUEUE ( peer n text n number n now expires retry st -- local-id ior )
    >R R@ _ST.RETRY ! R@ _ST.EXPIRES ! R@ _ST.NOW ! R@ _ST.MSG APRS.ID 2!
    R@ _ST.MSG APRS.BODY 2! R@ _ST.MSG APRS.ADDRESS 2! APRS-TEXT R@ _ST.MSG APRS.KIND !
    R> ['] _ST-QUEUE CATCH DUP IF >R DROP 0 R> THEN ;

\ Encode a five-digit base-36 APRS number without using the interpreter base.
60466176 CONSTANT _ST-NUMBER-SPACE
: _ST-NUMERIC-ID ( serial out -- )
    APRS-ID-MAX + APRS-ID-MAX 0 DO 1- >R 36 /MOD SWAP DUP 10 < IF 48 ELSE 55 THEN +
        R@ C! R> LOOP 2DROP ;
: _ST-AUTOQUEUE ( st -- id )
    >R R@ _ST.MAIL @ DELIVERY-COUNTS THROW + 1+ _ST-NUMBER-SPACE MOD R@ _ST.SERIAL !
    R@ _ST.NUMBER APRS-ID-MAX R@ _ST.MSG APRS.ID 2!
    R> _ST-NUMBER-SPACE 0 DO
        DUP _ST.SERIAL @ OVER _ST.NUMBER _ST-NUMERIC-ID
        DUP ['] _ST-QUEUE CATCH DUP 0= IF DROP NIP UNLOOP EXIT THEN
        NIP DUP PERSIST-S-CONFLICT <> IF THROW THEN DROP 1 OVER _ST.SERIAL +!
    LOOP DROP PERSIST-S-CAPACITY THROW ;
: STATION-QUEUE-TEXT ( peer n text n now expires retry st -- local-id ior )
    >R R@ _ST.RETRY ! R@ _ST.EXPIRES ! R@ _ST.NOW !
    R@ _ST.MSG APRS.BODY 2! R@ _ST.MSG APRS.ADDRESS 2! APRS-TEXT R@ _ST.MSG APRS.KIND !
    R> ['] _ST-AUTOQUEUE CATCH DUP IF >R DROP 0 R> THEN ;

: _ST-PREPARE ( now online? st -- )
    >R OVER R@ _ST.NOW ! 0 R@ _ST.ATTEMPT ! 0 0 R@ _ST.RAW 2!
    DUP IF OVER R@ _ST.MAIL @ DELIVERY-DUE ELSE OVER R@ _ST.MAIL @ DELIVERY-EXPIRING THEN
    THROW DUP R@ _ST.ID ! 0= IF 2DROP R> DROP EXIT THEN
    DUP IF R@ _ST.ID @ R@ _ST.MAIL @ DELIVERY-PAYLOAD THROW
        DUP STATION-FRAME-MAX U> IF PERSIST-S-CORRUPT THROW THEN
        TUCK R@ _ST.WIRE SWAP MOVE R@ _ST.WIRE SWAP R@ _ST.RAW 2!
    THEN R@ _ST.ID @ -ROT R@ _ST.MAIL @ DELIVERY-CLAIM THROW
    DUP R@ _ST.ATTEMPT ! 0= IF 0 0 R@ _ST.RAW 2! THEN R> DROP ;
: STATION-PREPARE ( now online? st -- id attempt wire n ior )
    DUP >R ['] _ST-PREPARE CATCH ?DUP IF >R DROP 2DROP 0 0 0 0 R> R> DROP EXIT THEN
    R@ _ST.ID @ R@ _ST.ATTEMPT @ R> _ST.RAW 2@ 0 ;
: STATION-CHECK-CLAIM ( id attempt now st -- expires-or-zero status ) _ST.MAIL @ DELIVERY-CHECK-CLAIM ;
: STATION-HANDOFF ( id attempt now accepted? st -- ior )
    _ST.MAIL @ DELIVERY-HANDOFF ;
: _ST-RECORD-OFFER ( port-status st -- ior )
    >R R@ _ST.ID @ R@ _ST.ATTEMPT @ R@ _ST.NOW @ 3 PICK CHAN-OK =
    R> STATION-HANDOFF ?DUP IF NIP THEN ;
: STATION-SERVICE ( now st -- id attempt ior )
    >R R@ _ST.SLOT @ 0<> R@ _ST.QUEUE @ CHAN-CLOSED? 0= AND R@ STATION-PREPARE
    ?DUP IF >R 2DROP R> R> DROP EXIT THEN
    2 PICK 0= IF 2DROP R> DROP 0 EXIT THEN
    R@ STATION-OFFER R> _ST-RECORD-OFFER ;

: _ST-SAME ( old n incoming n st -- flag )
    >R 2DROP R@ _ST.OLD AX25-UI-DECODE IF R> DROP 0 EXIT THEN
    R@ _ST.OLD DUP AX25.INFO @ SWAP AX25.LENGTH @
    R> _ST.UI DUP AX25.INFO @ SWAP AX25.LENGTH @ COMPARE 0= ;
: _ST-ACK ( peer n st -- ior )
    >R R@ _ST.MSG APRS.ADDRESS 2! 0 0 R@ _ST.MSG APRS.BODY 2!
    APRS-ACK R@ _ST.MSG APRS.KIND ! R@ _ST-PACKET R> STATION-OFFER ;
\ A shared channel carries frames this station cannot use: other AX.25
\ frame types, malformed APRS messages, and a sender's reuse of a live
\ number for different text. Each is counted, with its reason, and left
\ with the frame owner. Ordinary traffic for other stations is not counted.
: _ST-DISCARD ( reason st -- ) 1 OVER _ST.DISCARDS +! _ST.REASON ! ;
: STATION-DISCARDS ( st -- count last-reason ) DUP _ST.DISCARDS @ SWAP _ST.REASON @ ;
: _ST-INCOMING ( frame now st -- )
    >R DUP 0< IF -24 THROW THEN R@ _ST.NOW !
    DUP FRAME-DESC-SIZE FRAME-RECORD? 0= IF -24 THROW THEN
    DUP FRAME-DESC-SIZE R@ _ST-MEMORY? 0= IF -24 THROW THEN
    DUP FRAME.PORT @ R@ _ST.PORT @ <> IF DROP R> DROP EXIT THEN
    DUP FRAME.DATA @ SWAP FRAME.LENGTH @ 2DUP R@ _ST-MEMORY? 0= IF -24 THROW THEN
    2DUP R@ _ST.RAW 2!
    R@ _ST.UI AX25-UI-DECODE ?DUP IF R> _ST-DISCARD EXIT THEN
    R@ _ST.UI AX25.PID @ 240 <> IF R> DROP EXIT THEN
    R@ _ST.UI AX25.INFO @ R@ _ST.UI AX25.LENGTH @ DUP 0= IF 2DROP R> DROP EXIT THEN
    OVER C@ 58 <> IF 2DROP R> DROP EXIT THEN
    R@ _ST.MSG APRS-MESSAGE-DECODE ?DUP IF R> _ST-DISCARD EXIT THEN
    R@ _ST.MSG APRS.ADDRESS 2@ R@ _ST-LOCAL$ COMPARE IF R> DROP EXIT THEN
    R@ _ST.UI AX25.PATH @ AX25-ADDRESS-SIZE + R@ _ST.PEER _ST-NAME R@ _ST.PEER SWAP
    2DUP R@ _ST.MSG APRS.ID 2@ R@ _ST-KEY
    R@ _ST.MSG APRS.KIND @ APRS-TEXT <> IF
        2SWAP 2DROP R@ _ST.NOW @ R@ _ST.MSG APRS.KIND @ APRS-ACK =
        R@ _ST.MAIL @ DELIVERY-SETTLE THROW R> _ST.ID ! EXIT
    THEN R@ _ST.RAW 2@ R@ _ST.NOW @ DUP PERSIST-MAX-SIGNED OVER - R@ _ST.WINDOW @ MIN +
    ['] _ST-SAME R@ R@ _ST.MAIL @ DELIVERY-RECEIVE
    DUP PERSIST-S-CONFLICT = IF NIP >R 2DROP R> R> _ST-DISCARD EXIT THEN THROW R@ _ST.ID !
    R@ _ST.MSG APRS.ID 2@ NIP IF R> _ST-ACK THROW ELSE 2DROP R> DROP THEN ;
: STATION-RECEIVE ( frame now st -- local-id-or-zero ior )
    DUP >R 0 R@ _ST.ID ! ['] _ST-INCOMING CATCH DUP IF >R DROP 2DROP R> THEN
    R> _ST.ID @ SWAP ;

\ Upkeep paced by the caller: at most once every EVERY seconds (zero for
\ never), one retention commit and one maintenance commit of STEPS steps.
\ The links call it from their polls; it returns at once between turns.
: STATION-TIDY! ( every steps st -- ior )
    >R DUP 1 DELIVERY-STEPS-MAX 1+ WITHIN 0= 2 PICK 0< OR IF 2DROP R> DROP -24 EXIT THEN
    R@ _ST.TIDY-STEPS ! R@ _ST.TIDY-EVERY ! -1 R> _ST.TIDIED ! 0 ;
: STATION-TIDY ( now st -- ior )
    >R R@ _ST.TIDY-EVERY @ 0= IF DROP R> DROP 0 EXIT THEN
    R@ _ST.TIDIED @ DUP 0< IF DROP ELSE
        OVER SWAP - R@ _ST.TIDY-EVERY @ < IF DROP R> DROP 0 EXIT THEN THEN
    DUP R@ _ST.TIDIED ! R@ _ST.MAIL @ DELIVERY-PRUNE NIP ?DUP IF R> DROP EXIT THEN
    R@ _ST.TIDY-STEPS @ R> _ST.MAIL @ DELIVERY-MAINTAIN NIP ;

: STATION-GENERATION@ ( st -- generation ) _ST.MAIL @ DELIVERY-GENERATION@ ;
: STATION-ORIGIN@ ( st -- port source ) DUP _ST.PORT @ SWAP _ST.SOURCE @ ;
