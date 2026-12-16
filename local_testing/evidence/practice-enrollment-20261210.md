<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Practice enrollment at build: cost and records (2026-12-10)

Release plan Part 5c moved the writing of a Practice from every image's boot
to the build of the home it lives in: the image tool boots a small linked
image of runtime/practice-enroll.f's closure once in the simulator, and the
guest reads the description and writes the records (toolchain/image/enroll.py,
docs/runtime/practice-enroll.md). These are the figures taken while it was
built, on Akashic agent-desk 46999ee4c with the change applied and MegaPad
e7c491cc, on a host shared with other work.

## One enrollment boot

`measure_enroll.py` timed `enroll()` on a fresh 64 MiB user volume, the same
volume again in the update form, and a boot volume, with the development
description (8.8 KB of TOML):

| Case | Outcome | Wall time | Image build | Simulator boot |
|---|---|---:|---:|---:|
| user volume, fresh | ENROLLED | 2.9 s | 0.3 s | 2.5 s |
| user volume, same description | CURRENT | 2.6 s | 0.3 s | 2.2 s |
| user volume, changed description | UPDATED | 2.8 s | 0.3 s | 2.4 s |
| boot volume | ENROLLED, 4 files carried | 1.2 s | 0.1 s | 1.0 s |

The user volume's form links 58 modules in 11 chunks, the ext4 driver among
them; the boot volume's 44 in 4.

A build in the shipping form makes two of these boots: the token-recording
build makes a scratch user volume of its own, which is enrolled like any
fresh one, and the image's own volume is enrolled or brought to its
description. That is about 6 s more per shipping-form build and about 1.2 s
per linked build. A full run builds Desk images in perhaps a hundred places,
units and journeys together, so enrollment adds a few minutes to it.

## The records

The development description reads into the same policy (4,515 bytes) and
manifest (132 bytes) as the builder calls it replaced, byte for byte: the
SHA3-256 digests of the records PRACTICE-DEV-POLICY and PRACTICE-DEV-MANIFEST
made on 46999ee4c equal those PENROLL-READ makes from
toolchain/image/development-practice.toml. fantasy-engine's Desktop
configuration, whose [practice] tables hold the same rules, enrolls into
slots whose records are byte for byte the development description's.
