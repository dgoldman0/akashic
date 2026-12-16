\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  byte-fill.f - Whether every byte of a span holds one value
\ =====================================================================
\  BYTES-FILLED? answers through COMPARE, the system's string comparison,
\  which the BIOS runs as one machine-code loop: a span holds BYTE
\  throughout when its first byte does and the span equals itself one
\  byte on, every byte then equal to the one after it.  An empty span
\  holds any byte.  The word reads the span and owns nothing; whether an
\  address or a length is admitted stays with its caller.
\
\  Public API:
\    BYTES-FILLED?  ( address length byte -- flag )
\ =====================================================================

PROVIDED akashic-byte-fill

: BYTES-FILLED?  ( address length byte -- flag )
    OVER 1 < IF DROP 2DROP -1 EXIT THEN
    2 PICK C@ <> IF 2DROP 0 EXIT THEN
    1- OVER 1+ OVER COMPARE 0= ;
