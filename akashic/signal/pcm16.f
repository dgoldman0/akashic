\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Signed little-endian audio samples in integer PCM units.
PROVIDED akashic-pcm16
: PCM16-LE@ ( address -- sample ) W@ 32768 XOR 32768 - ;
