\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  tool-wire.f - Provider wire names for the Agent's tool catalog
\ =====================================================================
\  Remote model APIs name a function tool with 1 to 64 letters, digits,
\  underscores and hyphens.  A capability id can be longer and can hold
\  dots, so each provider sends the same projection: the id's first 55
\  bytes with every other byte made an underscore, an underscore, and
\  eight hexadecimal digits of the id's FNV-1a hash.  A call names the
\  tool by that wire name, and the gateway finds the capability again.
\ =====================================================================

PROVIDED akashic-agent-tool-wire

REQUIRE tool-gateway.f
REQUIRE ../../../utils/string.f

0 CONSTANT ATOOLW-S-OK
1 CONSTANT ATOOLW-S-INVALID
2 CONSTANT ATOOLW-S-CAPACITY

64 CONSTANT ATOOL-WIRE-NAME-CAPACITY

VARIABLE _ATW-HASH
VARIABLE _ATW-A
VARIABLE _ATW-U
VARIABLE _ATW-D
VARIABLE _ATW-DMAX
VARIABLE _ATW-BASE-U

: _ATW-HASH32  ( addr len -- hash )
    _ATW-U ! _ATW-A ! 2166136261 _ATW-HASH !
    _ATW-U @ 0 ?DO
        _ATW-HASH @ _ATW-A @ I + C@ XOR
        16777619 * 0xFFFFFFFF AND _ATW-HASH !
    LOOP
    _ATW-HASH @ ;

: _ATW-CHAR?  ( c -- flag )
    DUP 48 >= OVER 57 <= AND IF DROP -1 EXIT THEN
    DUP 65 >= OVER 90 <= AND IF DROP -1 EXIT THEN
    DUP 97 >= OVER 122 <= AND IF DROP -1 EXIT THEN
    DUP 45 = SWAP 95 = OR ;

: _ATW-HEX  ( nibble -- c )
    15 AND DUP 10 < IF 48 + ELSE 87 + THEN ;

\ The wire name of the capability id ID, written at DESTINATION: its
\ length and OK, or 0 and INVALID or CAPACITY.
: ATOOL-ID-WIRE-NAME  ( id-a id-u destination capacity -- length status )
    _ATW-DMAX ! _ATW-D ! _ATW-U ! _ATW-A !
    _ATW-D @ 0= IF 0 ATOOLW-S-INVALID EXIT THEN
    _ATW-U @ 0= IF 0 ATOOLW-S-INVALID EXIT THEN
    _ATW-U @ 55 MIN _ATW-BASE-U !
    _ATW-BASE-U @ 9 + _ATW-DMAX @ > IF 0 ATOOLW-S-CAPACITY EXIT THEN
    _ATW-BASE-U @ 0 ?DO
        _ATW-A @ I + C@ DUP _ATW-CHAR? 0= IF DROP 95 THEN
        _ATW-D @ I + C!
    LOOP
    95 _ATW-D @ _ATW-BASE-U @ + C!
    _ATW-A @ _ATW-U @ _ATW-HASH32 _ATW-HASH !
    8 0 DO
        _ATW-HASH @ 28 I 4 * - RSHIFT _ATW-HEX
        _ATW-D @ _ATW-BASE-U @ 1+ I + + C!
    LOOP
    _ATW-BASE-U @ 9 + ATOOLW-S-OK ;

VARIABLE _ATW-NAME-CAP
VARIABLE _ATW-NAME-D
VARIABLE _ATW-NAME-DMAX

\ The wire name of capability CAP.
: ATOOL-WIRE-NAME  ( cap destination capacity -- length status )
    _ATW-NAME-DMAX ! _ATW-NAME-D ! _ATW-NAME-CAP !
    _ATW-NAME-CAP @ 0= IF 0 ATOOLW-S-INVALID EXIT THEN
    _ATW-NAME-CAP @ CAP-ID _ATW-NAME-D @ _ATW-NAME-DMAX @
    ATOOL-ID-WIRE-NAME ;

CREATE _ATW-FIND-NAME ATOOL-WIRE-NAME-CAPACITY ALLOT
CREATE _ATW-CHECK-A ATOOL-WIRE-NAME-CAPACITY ALLOT
CREATE _ATW-CHECK-B ATOOL-WIRE-NAME-CAPACITY ALLOT
VARIABLE _ATW-FIND-A
VARIABLE _ATW-FIND-U
VARIABLE _ATW-FIND-G
VARIABLE _ATW-FIND-CAP
VARIABLE _ATW-CHECK-NA
VARIABLE _ATW-CHECK-NB
VARIABLE _ATW-CHECK-I
VARIABLE _ATW-CHECK-J

\ The capability in GATEWAY's catalog whose wire name is NAME, or 0.
: ATOOLG-WIRE-FIND  ( name-a name-u gateway -- cap | 0 )
    _ATW-FIND-G ! _ATW-FIND-U ! _ATW-FIND-A !
    _ATW-FIND-G @ 0= IF 0 EXIT THEN
    _ATW-FIND-G @ ATOOLG-REFRESH IF 0 EXIT THEN
    _ATW-FIND-G @ ATOOLG-TOOL-N 0 ?DO
        I _ATW-FIND-G @ ATOOLG-TOOL-NTH DUP _ATW-FIND-CAP !
        _ATW-FIND-NAME ATOOL-WIRE-NAME-CAPACITY ATOOL-WIRE-NAME
        DUP IF 2DROP ELSE
            DROP _ATW-FIND-NAME SWAP _ATW-FIND-A @ _ATW-FIND-U @
            STR-STR= IF _ATW-FIND-CAP @ UNLOOP EXIT THEN
        THEN
    LOOP
    0 ;

\ Whether every capability in GATEWAY's catalog has a wire name, and no
\ two share one.
: ATOOLG-WIRE-NAMES-VALID?  ( gateway -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP ATOOLG-REFRESH IF DROP 0 EXIT THEN
    0 _ATW-CHECK-I !
    BEGIN _ATW-CHECK-I @ OVER ATOOLG-TOOL-N < WHILE
        _ATW-CHECK-I @ OVER ATOOLG-TOOL-NTH
        _ATW-CHECK-A ATOOL-WIRE-NAME-CAPACITY ATOOL-WIRE-NAME
        DUP IF 2DROP DROP 0 EXIT THEN
        DROP _ATW-CHECK-NA !
        _ATW-CHECK-I @ 1+ _ATW-CHECK-J !
        BEGIN _ATW-CHECK-J @ OVER ATOOLG-TOOL-N < WHILE
            _ATW-CHECK-J @ OVER ATOOLG-TOOL-NTH
            _ATW-CHECK-B ATOOL-WIRE-NAME-CAPACITY ATOOL-WIRE-NAME
            DUP IF 2DROP DROP 0 EXIT THEN
            DROP _ATW-CHECK-NB !
            _ATW-CHECK-A _ATW-CHECK-NA @
            _ATW-CHECK-B _ATW-CHECK-NB @ STR-STR= IF
                DROP 0 EXIT
            THEN
            1 _ATW-CHECK-J +!
        REPEAT
        1 _ATW-CHECK-I +!
    REPEAT
    DROP -1 ;
