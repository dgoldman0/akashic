\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Build the standard 44-byte RIFF header for an already packed PCM16 stream.
REQUIRE ../utils/uint-range.f
PROVIDED akashic-wav-pcm16-header

44 CONSTANT WAV16-HEADER-SIZE
: WAV16-HEADER! ( frames rate channels dest room -- )
    DUP WAV16-HEADER-SIZE U< IF -18 THROW THEN 2DUP URANGE-VALID? 0= IF -24 THROW THEN DROP >R
    DUP 1- 32767 U< 0= IF -24 THROW THEN DUP R@ 22 + W! 2*
    OVER 1- 0xFFFFFFFF U< 0= IF -24 THROW THEN
    2DUP * DUP 0xFFFFFFFF U> IF -18 THROW THEN R@ 28 + L!
    SWAP R@ 24 + L! DUP R@ 32 + W! OVER 0xFFFFFFFF U> IF -18 THROW THEN
    * DUP 0xFFFFFFDB U> IF -18 THROW THEN DUP R@ 40 + L! 36 + R@ 4 + L!
    0x46464952 R@ L! 0x45564157 R@ 8 + L! 0x20746D66 R@ 12 + L!
    16 R@ 16 + L! 1 R@ 20 + W! 16 R@ 34 + W! 0x61746164 R> 36 + L! ;
