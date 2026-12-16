\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ The dedicated station volume uses the same checked page file, segment
\ and publication roots across restarts. The caller lends its mounted
\ filesystem and spin guard and selects the volume allowance in bytes.
REQUIRE ../net/ax25-ui.f
REQUIRE ../net/delivery/mailbox.f
PROVIDED akashic-radio-station-volume

: SMB-DELIVERY ( box -- mailbox ) ;
: _SMB.STORE ( box -- store ) DELIVERY-SIZE + ;
: _SMB.WORK ( box -- work ) _SMB.STORE PSTORE-SIZE + ;
: _SMB.BUFFER ( box -- a ) _SMB.WORK PSTORE-WORK-SIZE + ;
AX25-UI-MAX-BYTES PERSIST-RECORD-HEADER-SIZE + 8 + CONSTANT _SMB-ROOM
0 _SMB.BUFFER _SMB-ROOM + CONSTANT _SMB-SIZE

: _SMB-CONFIG ( vfs guard box -- status )
    >R 2>R S" /mail.pages" S" /mail.segment" S" /mail.a" S" /mail.b"
    S" Akashic APRS station mailbox    " DROP AX25-UI-MAX-BYTES
    2R> 0 0 ROT 0 0 R> _SMB.STORE PSTORE-INIT ;
: _SMB-ROOT ( create? box -- status )
    >R DUP IF R@ _SMB.STORE R@ _SMB.WORK PSTORE-PROVISION ?DUP IF NIP R> DROP EXIT THEN THEN
    R@ _SMB.STORE R> _SMB.WORK PSTORE-OPEN
    SWAP IF DUP PERSIST-S-ABSENT = IF DROP PERSIST-S-OK THEN THEN ;
: _SMB-OPEN ( vfs quota guard create? box -- )
    >R 2 PICK 0> 0= IF PERSIST-S-INVALID THROW THEN
    R@ _SMB.BUFFER _SMB-ROOM R@ _SMB.WORK PSTORE-WORK-INIT THROW
    3 PICK 2 PICK R@ _SMB-CONFIG THROW R@ _SMB-ROOT THROW DROP NIP
    R@ _SMB.STORE R@ _SMB.WORK ROT R> SMB-DELIVERY DELIVERY-OPEN THROW ;
: SMB-OPEN ( mounted-vfs quota-bytes guard create? -- box status )
    _SMB-SIZE ALLOCATE ?DUP IF >R DROP 2DROP 2DROP 0 R> EXIT THEN
    DUP >R _SMB-SIZE 0 FILL R@ ['] _SMB-OPEN CATCH ?DUP IF
        >R DROP 2DROP 2DROP R> R> FREE 0 SWAP EXIT THEN R> 0 ;
: SMB-FREE ( box -- ) ?DUP IF FREE THEN ;
