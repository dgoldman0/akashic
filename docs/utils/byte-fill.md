<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Uniform byte spans

`akashic/utils/byte-fill.f` answers whether every byte of a span holds one
value. It is the one definition behind the zero checks of the persistence
layer, the ext4 driver and Streams' spool, and behind the whole bytes of a
bitset range test.

| Word | Stack effect | Meaning |
|---|---|---|
| `BYTES-FILLED?` | `( address length byte -- flag )` | Every byte of the span equals `byte`; an empty span, or a length of zero or less, answers true. |

The word answers through `COMPARE`, the system's string comparison, which the
BIOS runs as one machine-code loop: a span holds `byte` throughout when its
first byte does and the span compares equal to itself one byte on, every byte
then equal to the one after it. Its answer is that of a loop that reads each
byte in turn. It reads the span and owns nothing. Whether an address may be
zero or a span may wrap stays with the caller, as for
[`memory-span.f`](memory-span.md).
