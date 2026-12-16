\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Replay a recording from the caller's mounted filesystem. File and reader
\ state belongs to this call. The monitor and consumer belong to the caller.
REQUIRE packet-monitor.f
REQUIRE ../audio/wav-file-source.f
REQUIRE packet-display.f
PROVIDED akashic-radio-monitor-file

: PMON-REPLAY-FILE ( path len vfs clock xt context monitor -- ior )
    >R 2>R WAV-VFS-OPEN ?DUP IF NIP 2R> 2DROP R> DROP EXIT THEN
    MS@ 1000000 * 2R> R> 4 PICK >R PMON-REPLAY R> WAV-VFS-CLOSE ;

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
