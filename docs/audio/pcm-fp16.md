<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Signed PCM and normalized binary16 audio

Akashic stores normalized IEEE binary16 samples in 16-bit synthesis buffers. Audio codecs and device drivers share these scalar conversions at their integer PCM boundaries.

```forth
REQUIRE audio/pcm-fp16.f
```

## Convert a synthesis sample to signed PCM16

```forth
PCM-FP16>S16  ( fp16 -- s16 )
```

Interior samples use the exactly representable scale 32,768. Positive full scale maps to 32,767 and negative full scale maps to −32,768. Finite values outside that range and infinities saturate. NaN maps to silence.

## Convert signed PCM to a synthesis sample

```forth
PCM-S16>FP16  ( s16 -- fp16 )
PCM-S32>FP16  ( s32 -- fp16 )
```

Each word takes the low 16 or 32 bits as a signed two’s-complement sample. A raw little-endian load and a sign-extended value therefore give the same result. The scales are 2⁻¹⁵ and 2⁻³¹ respectively. A signed 24-bit sample can use the 32-bit word after an eight-bit left shift.

The conversion rounds directly to the nearest binary16 value, with ties to even. For PCM16 the two samples adjacent to zero become binary16 subnormals `0x0200` and `0x8200`. For PCM32 one binary16 subnormal step corresponds to 128 integer input steps. Positive inputs 64 and 65 therefore round to binary16 bit patterns `0x0000` and `0x0001`. Negative values that round to zero retain their sign.

The conversion returns a single sample. Programs that need the original integer values can replay complete frames directly into an integer buffer. [Bounded recording reader](../communications/foundation.md#read-a-recording-into-a-bounded-window)
