\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Sequential single-disk ZIP writer for stored members on a seekable file.
\ The caller owns the empty descriptor and file. ZIPW-END patches the local
\ CRC and sizes after the payload, and ZIPW-FINISH writes the directory.
REQUIRE ../utils/byte-buffer.f
REQUIRE ../utils/fs/vfs.f
REQUIRE ../math/crc.f
PROVIDED akashic-zip-stored-writer

: _ZW.DIR ( w -- b ) ;
: _ZW.FD ( w -- a ) BBUF-SIZE + ;
: _ZW.COUNT ( w -- a ) _ZW.FD CELL+ ;
: _ZW.START ( w -- a ) _ZW.FD 2 CELLS + ;
: _ZW.SIZE ( w -- a ) _ZW.FD 3 CELLS + ;
: _ZW.CRC ( w -- a ) _ZW.FD 4 CELLS + ;
: _ZW.ENTRY ( w -- a ) _ZW.FD 5 CELLS + ;
: _ZW.ACTIVE ( w -- a ) _ZW.FD 6 CELLS + ;
: _ZW.HEADER ( w -- a ) _ZW.FD 7 CELLS + ;
0 _ZW.HEADER 80 + CONSTANT ZIPW-SIZE

: ZIPW-INIT ( empty-fd w -- )
    OVER VFS-SIZE IF -24 THROW THEN
    DUP ZIPW-SIZE 0 FILL _ZW.FD ! ;
: ZIPW-FREE ( w -- ) BBUF-FREE ;
: _ZW-OUT ( a n w -- ) _ZW.FD @ VFS-WRITE-EXACT THROW ;
: _ZW-POS ( w -- n ) _ZW.FD @ VFS-TELL ;
: _ZW-ENTRY ( w -- a ) DUP @ SWAP _ZW.ENTRY @ + ;
: ZIPW-BEGIN ( name len w -- )
    >R R@ _ZW.ACTIVE @ IF -29 THROW THEN
    DUP 1- 65535 U< 0= IF -24 THROW THEN
    2DUP URANGE-VALID? 0= IF -24 THROW THEN
    R@ _ZW-POS R@ _ZW.START ! R@ RTAB-COUNT@ R@ _ZW.ENTRY !
    46 R@ BBUF-SPACE DUP 46 0 FILL
    0x02014B50 OVER L! 20 OVER 4 + W! 20 OVER 6 + W! 33 OVER 14 + W!
    OVER OVER 28 + W! R@ _ZW.START @ 0xFFFFFFFF MIN OVER 42 + L! DROP
    2DUP R@ BBUF-APPEND
    R@ _ZW.HEADER DUP 30 0 FILL
    0x04034B50 OVER L! 20 OVER 4 + W! 33 OVER 12 + W! OVER OVER 26 + W! 20 OVER 28 + W!
    30 R@ _ZW-OUT R@ _ZW-OUT
    \ Reserve a local extra field. Its body can hold both ZIP64 sizes if the
    \ streamed member crosses 4 GiB before its length becomes known.
    R@ _ZW.HEADER DUP 20 0 FILL 65535 OVER W! 16 OVER 2 + W! 20 R@ _ZW-OUT
    0 R@ _ZW.SIZE ! 0 R@ _ZW.CRC ! -1 R> _ZW.ACTIVE ! ;
: ZIPW-WRITE ( data bytes w -- )
    >R R@ _ZW.ACTIVE @ -1 <> IF -29 THROW THEN
    2DUP URANGE-VALID? 0= IF -24 THROW THEN
    DUP 0x7FFFFFFFFFFFFFFF R@ _ZW-POS - U> IF -18 THROW THEN
    2DUP R@ _ZW-OUT 2DUP R@ _ZW.CRC @ -ROT CRC32-UPDATE R@ _ZW.CRC !
    NIP R> _ZW.SIZE +! ;
: _ZW-CENTRAL64 ( w -- )
    >R R@ _ZW.SIZE @ 0xFFFFFFFF U< 0= IF 16 ELSE 0 THEN
    R@ _ZW.START @ 0xFFFFFFFF U< 0= IF 8 + THEN DUP 0= IF DROP R> DROP EXIT THEN
    DUP 4 + R@ _ZW-ENTRY 30 + W! DUP 4 + R@ BBUF-SPACE
    1 OVER W! 2DUP 2 + W! 4 + NIP
    R@ _ZW.SIZE @ 0xFFFFFFFF U< 0= IF R@ _ZW.SIZE @ OVER ! R@ _ZW.SIZE @ OVER 8 + ! 16 + THEN
    R@ _ZW.START @ 0xFFFFFFFF U< 0= IF R@ _ZW.START @ OVER ! THEN DROP
    45 R@ _ZW-ENTRY 6 + W! 45 R> _ZW-ENTRY 4 + W! ;
: _ZW-LOCAL64 ( w -- )
    >R R@ _ZW.HEADER 45 OVER W! R@ _ZW.START @ 4 + R@ _ZW.FD @ VFS-SEEK 2 R@ _ZW-OUT
    R@ _ZW.START @ 30 + R@ _ZW-ENTRY 28 + W@ + R@ _ZW.FD @ VFS-SEEK
    R@ _ZW.HEADER 1 OVER W! 16 OVER 2 + W! R@ _ZW.SIZE @ OVER 4 + !
    R@ _ZW.SIZE @ OVER 12 + ! 20 R> _ZW-OUT ;
: ZIPW-END ( w -- )
    DUP _ZW.ACTIVE @ -1 <> IF -29 THROW THEN >R R@ _ZW-POS
    R@ _ZW-ENTRY 16 + R@ _ZW.CRC @ OVER L!
    R@ _ZW.SIZE @ 0xFFFFFFFF MIN DUP 2 PICK 4 + L! OVER 8 + L!
    R@ _ZW.START @ 14 + R@ _ZW.FD @ VFS-SEEK 12 R@ _ZW-OUT
    R@ _ZW.SIZE @ 0xFFFFFFFF U< 0= IF R@ _ZW-LOCAL64 THEN
    R@ _ZW-CENTRAL64 R@ _ZW.FD @ VFS-SEEK
    1 R@ _ZW.COUNT +! 0 R> _ZW.ACTIVE ! ;
: _ZW-TAIL64 ( directory-offset w -- )
    >R R@ _ZW.HEADER DUP 76 0 FILL
    0x06064B50 OVER L! 44 OVER 4 + ! 45 OVER 12 + W! 45 OVER 14 + W!
    R@ _ZW.COUNT @ OVER 24 + ! R@ _ZW.COUNT @ OVER 32 + !
    R@ RTAB-COUNT@ OVER 40 + ! TUCK 48 + !
    0x07064B50 OVER 56 + L! R@ _ZW-POS OVER 64 + ! 1 OVER 72 + L! 76 R> _ZW-OUT ;
: ZIPW-FINISH ( w -- )
    DUP _ZW.ACTIVE @ IF -29 THROW THEN >R R@ _ZW-POS R@ BBUF$ R@ _ZW-OUT
    DUP 0xFFFFFFFF U< 0= R@ RTAB-COUNT@ 0xFFFFFFFF U< 0= OR
    R@ _ZW.COUNT @ 65535 U< 0= OR IF DUP R@ _ZW-TAIL64 THEN
    R@ _ZW.HEADER DUP 22 0 FILL 0x06054B50 OVER L!
    R@ _ZW.COUNT @ 65535 MIN DUP 2 PICK 8 + W! OVER 10 + W!
    R@ RTAB-COUNT@ 0xFFFFFFFF MIN OVER 12 + L! SWAP 0xFFFFFFFF MIN OVER 16 + L! 22 R@ _ZW-OUT
    1 R> _ZW.ACTIVE ! ;
