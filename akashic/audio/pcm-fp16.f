\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ pcm-fp16.f — Scalar conversion between Akashic FP16 audio and PCM16
\ Part of Akashic audio library for Megapad-64 / KDOS
\
\ Akashic synthesis represents normalized samples as IEEE FP16 bit
\ patterns stored in 16-bit PCM slots.  Device and file boundaries usually
\ require signed integer PCM16.  This module is the canonical conversion
\ policy shared by those boundaries without making format-neutral pcm.f
\ depend on floating-point math or making a device driver depend on WAV.
\
\ Load with: REQUIRE audio/pcm-fp16.f
\
\ Public API:
\   PCM-FP16>S16  ( fp16 -- s16 )  normalized FP16 to signed PCM16
\   PCM-S16>FP16  ( s16 -- fp16 )  signed/raw PCM16 to normalized FP16
\   PCM-S32>FP16  ( s32 -- fp16 )  signed/raw PCM32 to normalized FP16

REQUIRE ../math/fp16-ext.f
REQUIRE ../math/fp32.f

PROVIDED akashic-audio-pcm-fp16

: _PCM-FP16-NAN?  ( fp16 -- flag )
    DUP 0x7C00 AND 0x7C00 =
    SWAP 0x03FF AND 0<> AND ;

\ PCM-FP16>S16 — Convert normalized FP16 to signed integer PCM16.
\ NaN maps to silence.  Infinities and finite values outside [-1, +1]
\ saturate.  +1 maps to +32767; -1 maps to -32768.
: PCM-FP16>S16  ( fp16 -- s16 )
    DUP _PCM-FP16-NAN? IF DROP 0 EXIT THEN
    DUP FP16-POS-ONE FP16-GE IF DROP 32767 EXIT THEN
    DUP FP16-NEG-ONE FP16-LE IF DROP -32768 EXIT THEN
    \ 32768 is exactly representable in FP16; 32767 truncates to 32752 and
    \ introduces avoidable landmark error (for example 0.5 -> 16376).
    \ Endpoint branches above preserve the asymmetric PCM16 rails.
    32768 INT>FP16 FP16-MUL FP16>INT
    \ KDOS MIN/MAX are unsigned; use explicit signed comparisons here.
    DUP -32768 < IF DROP -32768 THEN
    DUP  32767 > IF DROP  32767 THEN ;

\ Round an unsigned magnitude after a right shift of at least one bit.
\ Including the retained low bit in the bias makes an exact tie even.
: _PCM-ROUND-SHIFT  ( magnitude shift -- rounded )
    >R DUP R@ RSHIFT 1 AND + 1 R@ 1- LSHIFT 1- + R> RSHIFT ;

: _PCM-MAG32>FP16  ( magnitude -- fp16 )
    \ PCM32 has 31 fractional bits. A binary16 subnormal has 24, so
    \ seven discarded bits suffice through the first normal binade.
    \ Each doubling above that binade adds a shift and one exponent field.
    DUP 18 RSHIFT 7 SWAP
    BEGIN DUP WHILE 1 RSHIFT SWAP 1+ SWAP REPEAT DROP
    DUP 7 - 10 LSHIFT >R _PCM-ROUND-SHIFT R> + ;

: PCM-S32>FP16  ( s32 -- fp16 )
    0xFFFFFFFF AND DUP 0x80000000 AND IF
        0x100000000 SWAP - _PCM-MAG32>FP16 0x8000 OR
    ELSE _PCM-MAG32>FP16 THEN ;

: PCM-S16>FP16  ( s16 -- fp16 )  16 LSHIFT PCM-S32>FP16 ;
