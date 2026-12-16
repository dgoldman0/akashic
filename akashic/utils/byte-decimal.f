\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Append unsigned decimal digits without changing BASE or borrowing shared
\ formatting storage. The wide magnitude uses a low 32-bit limb.
REQUIRE byte-buffer.f
PROVIDED akashic-byte-decimal

: BBUF-MAGNITUDE ( low32 nonnegative-high b -- )
    >R 10 /MOD >R 32 LSHIFT OR 10 /MOD R>
    2DUP OR IF R@ RECURSE ELSE 2DROP THEN 48 + R> BBUF-BYTE ;
: BBUF-UDEC ( unsigned-cell b -- )
    >R DUP 0xFFFFFFFF AND SWAP 32 RSHIFT R> BBUF-MAGNITUDE ;
