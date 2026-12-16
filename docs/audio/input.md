<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Reading live PCM

`audio/input.f` publishes complete MegaPad input blocks through Akashic's sample-stream interface. One reader owns a stream record of `SAMPLE-STREAM-SIZE` bytes, a block record of `SAMPLE-BLOCK-SIZE` bytes and a separate PCM window. The records are cell-aligned. Initialize the stream with `AUDIO-IN-INIT ( stream -- ior )` before its first read.

`AUDIO-IN-READ ( addr room stream block -- ior )` takes the oldest available capture block into the caller's window. The capacity is in bytes. On success the block describes interleaved signed 16-bit PCM, its actual channel count and rate, the source clock, the first sample index and the number of missed sample frames preceding the block. A changed clock starts a fresh sample sequence. Use the block before reusing either its PCM window or its description. The operation serializes access to the shared device registers.

| Result | Meaning |
| ---: | --- |
| 0 | A complete block is available. |
| 1 | The device queue is empty. |
| −18 | The block exceeds the supplied capacity. It can be retried. |
| −9 | The device rejected the destination memory span. |
| −21 | The input device is absent. |
| −24 | A record, buffer or device descriptor is invalid. |

`AUDIO-IN-STATUS` returns the board's presence, source-attached and block-ready bits. The Bell 202 packet receiver consumes the resulting block with `AFSK-RX-BLOCK`. Its existing clock and continuity checks discard a partial frame when the next block begins on another clock or beyond the expected sample. [Sample streams and packet framing](../communications/foundation.md) · [Packet modem](../communications/packet-radio.md)
