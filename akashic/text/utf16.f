\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ UTF-16 surrogate arithmetic. Callers own storage, byte order and the
\ handling of isolated code units. The two conversions take valid inputs.
PROVIDED akashic-utf16

: UTF16-HIGH?  ( unit -- flag )  0xD800 0xDC00 WITHIN ;
: UTF16-LOW?   ( unit -- flag )  0xDC00 0xE000 WITHIN ;
: UTF16-PAIR?  ( high low -- flag )  UTF16-LOW? SWAP UTF16-HIGH? AND ;

: UTF16-JOIN   ( high low -- scalar )
    0xDC00 - SWAP 0xD800 - 10 LSHIFT + 0x10000 + ;
: UTF16-SPLIT  ( supplementary-scalar -- high low )
    0x10000 - DUP 10 RSHIFT 0xD800 OR SWAP 0x3FF AND 0xDC00 OR ;
