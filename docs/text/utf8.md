<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# akashic-utf8 — UTF-8 Codec

Decode and encode Unicode codepoints in the standard `( addr len )`
byte-buffer model used throughout Akashic.  Handles all valid UTF-8
sequences (1–4 bytes) and rejects overlong encodings, surrogates,
and out-of-range codepoints with U+FFFD replacement.

```forth
REQUIRE text/utf8.f
```

`PROVIDED akashic-utf8` — safe to include multiple times.

---

## Table of Contents

- [Design Principles](#design-principles)
- [Constants](#constants)
- [Decode](#decode)
- [Encode](#encode)
- [Length](#length)
- [Validation](#validation)
- [Nth Codepoint](#nth-codepoint)
- [Units and Text as Shown](#units-and-text-as-shown)
- [Error Handling](#error-handling)
- [Quick Reference](#quick-reference)

---

## Design Principles

| Principle | Implementation |
|-----------|---------------|
| **Standard buffer model** | All APIs use `( addr len )` byte buffers. |
| **Streaming decode** | `UTF8-DECODE` consumes one codepoint and returns the remaining buffer. |
| **Error recovery** | Each maximal subpart of ill-formed input produces one U+FFFD and is consumed — never gets stuck. |
| **Zero allocation** | No heap usage; static compatibility state or caller-owned state. |
| **Prefix convention** | Public: `UTF8-`. Internal: `_UTF8-`. |
| **Explicit reentrancy** | `UTF8-DECODE-WITH` is reentrant with distinct caller state; `UTF8-DECODE` retains shared compatibility state. |

---

## Constants

### UTF8-REPLACEMENT

```
( -- 65533 )
```

The Unicode replacement character U+FFFD.  Returned by `UTF8-DECODE`
for any invalid or undecodable byte sequence.

---

## Decode

### UTF8-DECODE

```
( addr len -- cp addr' len' )
```

Consume one UTF-8 character from the front of the buffer.  Returns
the decoded codepoint and the remaining buffer (address advanced,
length reduced).

- 1-byte (ASCII): `0x00`–`0x7F`
- 2-byte: `0xC2`–`0xDF` + 1 continuation
- 3-byte: `0xE0`–`0xEF` + 2 continuations
- 4-byte: `0xF0`–`0xF4` + 3 continuations

On ill-formed input (bare continuation, truncated sequence, overlong
encoding, surrogate, or out-of-range codepoint), returns
`UTF8-REPLACEMENT` (U+FFFD) and consumes one maximal subpart, as described
under [Error Handling](#error-handling).

```forth
\ Decode "Aé" (41 C3 A9)
CREATE buf  3 ALLOT
65 buf C!  195 buf 1 + C!  169 buf 2 + C!

buf 3 UTF8-DECODE    \ → 65 (addr+1) 2     — 'A'
     UTF8-DECODE     \ → 233 (addr+3) 0    — 'é'
2DROP
```

### UTF8-DECODE-WITH

```
( addr len state -- cp addr' len' )
```

Decode with `UTF8-DECODE-STATE-SIZE` bytes of aligned caller-owned state.
The result and invalid-sequence behavior are identical to `UTF8-DECODE`, but
distinct state makes the operation reentrant and avoids acquiring the UTF-8
module guard. The state is scratch for the duration of the call; callers must
not share one state block between concurrent operations or overlap it with the
source buffer.

---

## Encode

### UTF8-ENCODE

```
( cp buf -- buf' )
```

Write one codepoint as UTF-8 into `buf`.  The buffer must have at
least 4 bytes available.  Returns the address past the last byte
written.

```forth
CREATE out  4 ALLOT

233 out UTF8-ENCODE out -    \ → 2  (wrote C3 A9)
128512 out UTF8-ENCODE out - \ → 4  (wrote F0 9F 98 80)
```

---

## Length

### UTF8-LEN

```
( addr len -- n )
```

Count the number of codepoints in a UTF-8 buffer.  Invalid sequences
count as one codepoint each (the replacement character).

```forth
buf 6 UTF8-LEN   \ "Aé☺" → 3
```

---

## Validation

### UTF8-VALID?

```
( addr len -- flag )
```

Returns `-1` (true) if the entire buffer is valid UTF-8, or `0`
(false) if any byte sequence would produce a replacement character.
An empty buffer is considered valid.

```forth
buf 3 UTF8-VALID?    \ valid "Aé" → -1
bad 1 UTF8-VALID?    \ bare 0x80  → 0
```

### UTF8-DISPLAY-UNSAFE? / UTF8-DISPLAY-CP

```
UTF8-DISPLAY-UNSAFE?  ( cp -- flag )
UTF8-DISPLAY-CP       ( cp -- safe-cp )
```

Apply Akashic's terminal-cell presentation policy to one decoded codepoint.
C0/C1 controls, bidi formatting controls, zero-width space, BOM, interlinear
annotation controls, and Unicode tag controls are unsafe;
`UTF8-DISPLAY-CP` replaces them with U+FFFD. These words do not edit or
normalize a source buffer and are not substitutes for `UTF8-VALID?`.

This codec-level filter does not classify combining or wide glyphs. Fixed-cell
TUI code must use `CW-CELL-CP` from `text/cell-width.f`, which also rejects
width-0 and width-2 codepoints so physical terminal movement stays aligned
with the screen buffer.

---

## Nth Codepoint

### UTF8-NTH

```
( addr len n -- cp )
```

Return the nth codepoint (0-based) from the buffer.  Returns
`UTF8-REPLACEMENT` if `n` is past the end.

```forth
buf 6 0 UTF8-NTH   \ → 65   ('A')
buf 6 1 UTF8-NTH   \ → 233  ('é')
buf 6 2 UTF8-NTH   \ → 9786 ('☺')
buf 6 5 UTF8-NTH   \ → 65533 (U+FFFD, out of range)
```

---

## Units and Text as Shown

A unit is what `UTF8-DECODE` reads: one scalar, or one ill-formed part of a
sequence (see [Error Handling](#error-handling)), which a display shows as
U+FFFD. Text as a display shows it has one scalar for each unit: each
ill-formed unit, each C0 control but those the caller's `keep` mask names,
and DEL becomes U+FFFD, so it is valid UTF-8 without other controls.
`UTF8-KEEP-TAB` (1) keeps a TAB, as text areas and grids show it, and
`UTF8-KEEP-LF` (2) keeps a line feed, which separates the paragraphs of a
wrapping card field. The rich terminal's producers publish application
text this way, so a file that is not text still reaches a renderer as
valid text, and caret positions and style runs over it count units.

| Word | Stack | Meaning |
|------|-------|---------|
| `UTF8-UNIT-BYTES` | `( addr len -- n )` | The bytes of the text's first unit, 0 for empty text |
| `UTF8-SAFE-BYTES` | `( addr len keep -- n )` | The bytes of the text as shown |
| `UTF8-SAFE-COPY` | `( addr len keep dst -- )` | Write the text as shown at `dst` |
| `UTF8-KEEP-TAB` `UTF8-KEEP-LF` | `( -- mask )` | Controls a `keep` mask shows as they are |
| `UTF8-UNIT-INDEX` | `( addr len offset -- index boundary? )` | Units before byte `offset`, and whether `offset` starts a unit or ends the text |

---

## Error Handling

Ill-formed input decodes as `UTF8-REPLACEMENT` (U+FFFD = 65533), one
replacement per maximal subpart: a byte that cannot start a sequence is
one subpart, and so is the longest prefix of a sequence that could still
have become well-formed.  This is Unicode's recommended substitution
practice and the rule the shared text contract
(`docs/rich-terminal/APT-1-TEXT.md` Section 5) requires, so Akashic
produces the same replacements as Python's `errors="replace"`.  The
buffer always shrinks, so a loop over it never gets stuck.

Overlong forms, surrogates, and values past U+10FFFF are excluded by the
allowed range of the second byte (`E0` needs `A0`–`BF`, `ED` needs
`80`–`9F`, `F0` needs `90`–`BF`, `F4` needs `80`–`8F`), so they fail as
soon as they diverge from a well-formed sequence.

| Condition | Example | Result |
|-----------|---------|--------|
| Bare continuation byte | `80` | U+FFFD, consume 1 |
| Byte that never starts a sequence | `C0`, `C1`, `F5`–`FF` | U+FFFD, consume 1 |
| Truncated sequence | `E2 82` then `41` | U+FFFD for `E2 82`, then `A` |
| Overlong encoding | `E0 80 80` | three U+FFFD |
| Surrogate codepoint | `ED A0 80` (U+D800) | three U+FFFD |
| Out of range | `F4 90 80 80` | four U+FFFD |
| Empty buffer | `( 0 0 )` | U+FFFD, no advance |

---

## Quick Reference

| Word | Stack | Short |
|------|-------|-------|
| `UTF8-DECODE` | `( addr len -- cp addr' len' )` | Decode one codepoint |
| `UTF8-DECODE-WITH` | `( addr len state -- cp addr' len' )` | Decode with reentrant caller state |
| `UTF8-DECODE-STATE-SIZE` | `( -- 48 )` | Bytes required for decode state |
| `UTF8-ENCODE` | `( cp buf -- buf' )` | Encode one codepoint |
| `UTF8-LEN` | `( addr len -- n )` | Count codepoints |
| `UTF8-VALID?` | `( addr len -- flag )` | Check validity |
| `UTF8-DISPLAY-UNSAFE?` | `( cp -- flag )` | Detect terminal-unsafe display controls |
| `UTF8-DISPLAY-CP` | `( cp -- safe-cp )` | Replace terminal-unsafe controls with U+FFFD |
| `UTF8-NTH` | `( addr len n -- cp )` | Get nth codepoint |
| `UTF8-UNIT-BYTES` | `( addr len -- n )` | Bytes of the first unit |
| `UTF8-SAFE-BYTES` | `( addr len keep -- n )` | Bytes of the text as shown |
| `UTF8-SAFE-COPY` | `( addr len keep dst -- )` | Write the text as shown |
| `UTF8-KEEP-TAB` `UTF8-KEEP-LF` | `( -- mask )` | Kept controls |
| `UTF8-UNIT-INDEX` | `( addr len offset -- index boundary? )` | Units before a byte offset |
| `UTF8-REPLACEMENT` | `( -- 65533 )` | U+FFFD constant |

---

## Consumers

- `text/cell-width.f` — `UTF8-DECODE` for string width calculation
- `text/gap-buf.f` — `UTF8-ENCODE`, `_UTF8-SEQLEN`, `_UTF8-CONT?` for codepoint insert/delete
