<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Shared integer, calendar and UTF-16 checks, 4 December 2026

Akashic `1c2b3a1af79c` contains the integer library shared by JavaScript and floating-point decimal conversion (`f7f7b704`), signed Unix-day conversion (`8eb14dc6`), and UTF-16 pair handling in JavaScript, JSON and PDF (`1c2b3a1a`). The guest ran on MegaPad `95d0c6a32cdf`. The test selector came from fantasy-engine `36780570`, with LM1 at `800cf80c`.

## Guest checks

The starter selection passed all 11 Test262 files in their 21 required executions. The addition and multiplication selections passed all 88 files in 174 executions. Both selections passed the 26 local engine checks. The upstream revision was `b0f0d0972a66d8d35665c16edba725889faef15b`. The operator run used the checked-in limits and recorded its pass as `20261204-204818.169-b6b6` on `8eb14dc6` with the UTF-16 changes present. The starter selection ran on the committed tree in the closing run.

The integer tests compared guest results with Python across signs, carry and borrow boundaries, exact aliases, refused writes, and an operand of 5,001 bits. JavaScript performed arithmetic on a 4,608-bit literal. The 11 decimal-conversion checks passed on the instruction emulator, including binary32 and binary64 rounding, parsing, formatting and workspace limits. That file took 43.8 seconds. Its two previous recorded runs took 24.0 and 27.7 seconds. These are elapsed times from separate runs under normal machine load.

Closing run `20261204-210101.565-d9de` selected 20 affected files on `1c2b3a1a`. Twelve ran and passed, including Daybook recurrence, Agent schedules, JavaScript, and the architecture inventory. The other eight reused passing results with matching inputs. The Akashic revisions below identify their working trees at the time. The other three repository revisions were the same as in the closing run.

| Files with matching inputs | Passing run | Akashic at the time |
|---|---|---|
| Arbitrary-precision integers | `20261204-203656.398-9367` | `4e3c6197` with integer changes |
| Decimal conversion | `20261204-203338.305-883a` | `4e3c6197` with integer changes |
| POSIX time zones | `20261204-204400.401-a7f1` | `f7f7b704` with calendar changes |
| UTF-16, PDF character maps, PDF fonts | `20261204-204542.068-ad53` | `8eb14dc6` with UTF-16 changes |
| Linked strict JSON contracts | `20261204-204747.111-b4af` | `8eb14dc6` with UTF-16 changes |
| Sandbox architecture structure | `20261204-204630.102-b094` | `8eb14dc6` with UTF-16 changes |

## Physical Desk and Desktop journeys

The native simulator loaded token modules from the ext4 system volume and mounted a 64 MiB user volume. Each journey ran under the physical acceptance supervisor in its ordinary shipping configuration. The five successful journeys below completed their physical checks and passed the user-volume filesystem check.

| Journey | Captured frames | Scripted inputs | Elapsed seconds | Peak aggregate memory (MiB) |
|---|---:|---:|---:|---:|
| File Explorer | 72 | 71 | 184.3 | 1269 |
| Agent | 22 | 22 | 67.5 | 1252 |
| Pad | 24 | 23 | 69.5 | 1253 |
| Streams | 9 | 8 | 40.6 | 1252 |
| Full Desktop | 55 | 57 | 128.2 | 1304 |

The separate Daybook journey stopped when its task-entry prompt opened, at 15.2 seconds on `1c2b3a1a`. The same journey stopped at the same checkpoint after 16.7 seconds on the pre-extraction commit `4e3c6197460d`, using the same MegaPad revision. Both user volumes passed their filesystem checks. The viewer captured a calendar grid and the prompt field. The checkpoint also requires the agenda’s item view beneath the prompt. Both runs produced the same 22,168-byte physical frame listing, SHA-256 `3c1384632fe3a5e78a3cdecbe15ebcd822369b28089834be19b64c55f1de6d99`. [Daybook drawing list at the failed checkpoint](daybook-prompt-draws-20261204.txt)
