\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Console notation for an AX.25 address and the exact octets of a frame.
REQUIRE ../net/ax25-ui.f
PROVIDED akashic-radio-packet-display

: RADIO-.ADDRESS ( wire six-byte-scratch -- )
    >R R@ 6 AX25-ADDRESS@ THROW DROP SWAP R> SWAP TYPE
    ?DUP IF 45 EMIT DUP 10 >= IF 49 EMIT 10 - THEN 48 + EMIT THEN ;
: _RADIO-NIBBLE ( n -- char ) DUP 10 < IF 48 ELSE 55 THEN + ;
: RADIO-.BYTES ( data bytes -- )
    0 ?DO DUP I + C@ DUP 4 RSHIFT _RADIO-NIBBLE EMIT 15 AND _RADIO-NIBBLE EMIT SPACE LOOP DROP ;
