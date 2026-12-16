<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# UTF-16 surrogate pairs

A supplementary Unicode scalar from U+10000 through U+10FFFF occupies two UTF-16 code units. The first unit is in the high-surrogate range U+D800 through U+DBFF, and the second in the low-surrogate range U+DC00 through U+DFFF. Load `text/utf16.f` to work with these units as integers.

| Word | Stack effect | Result |
|---|---|---|
| `UTF16-HIGH?` | `( unit -- flag )` | True for a high surrogate. |
| `UTF16-LOW?` | `( unit -- flag )` | True for a low surrogate. |
| `UTF16-PAIR?` | `( high low -- flag )` | True when both units are surrogates in the required order. |
| `UTF16-JOIN` | `( high low -- scalar )` | Decode a valid pair to its Unicode scalar. |
| `UTF16-SPLIT` | `( scalar -- high low )` | Encode a supplementary scalar as a pair. |

For example, `0x1F600 UTF16-SPLIT` produces `0xD83D 0xDE00`, and `UTF16-JOIN` converts that pair back to U+1F600. The caller reads and writes the units in its format’s byte order. The caller also decides how to handle isolated surrogates. JavaScript strings can contain an isolated code unit, the strict JSON decoder rejects unpaired escapes, and the PDF text-string reader emits the replacement character U+FFFD.
