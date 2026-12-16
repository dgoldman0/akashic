<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Practice scripts in the policy: format 3 and enrollment (2026-12-13)

Release plan item 5f, slice S1: a Practice's policy declares its scripts,
the triggers that start them and the rows each holds (policy format 3,
`docs/runtime/practice-policy.md`); enrollment reads `[[practice.script]]`,
`[[practice.script.trigger]]` and the `scripts` key of operation rows, and
says on its outcome line which scripts a write made new, changed or
dropped (`docs/runtime/practice-enroll.md`); a native script's module
registers its step word with `runtime/practice-script.f`; and the image
tool composes the module of each script a Practice names from its catalog
of the scripts it ships, each of which meets the strict bar of decision 32
under Uroko's checker (`docs/runtime/practice-script.md`). No runner exists
yet, so no script runs; the records carry what the broker's script action
and the runner are to read. These figures were taken on Akashic 28b03b2ab
with S1's changes applied and MegaPad d3749d0b.

## What the format costs

Format 3 adds two counts to the header, 16 bytes; each member grows from
16 to 24 bytes, for its holder's kind; a script takes 120 bytes and its
name, label and code id in the string area, and a trigger row 48 bytes and
its binding and kind. The development Practice, with 26 operations, 4
presets, 60 memberships and no script, so grows by 16 + 60 x 8 = 496
bytes, which the guest's reader confirms: its policy reads into 4,731
bytes on 28b03b2ab and into 5,227 with S1 (`policy_size.py`, session Z's
notes).

## The enrollment boot

`measure_enroll_z.py` (session Z's notes) timed `enroll()` of the
Desktop's Practice, the development description with the documents
binding, on a fresh 64 MiB user volume, three times on each tree, with the
realize modules the image tool chooses for the canonical Desktop (Daybook's
and Streams'), holding both lock slots:

| Tree | Enrollment image | Guest steps | Wall time |
|---|---:|---:|---:|
| 28b03b2ab, before S1 | 117 modules | 56,873,073 to 56,873,975 | 3.07 to 3.28 s |
| S1 | 118 modules | 56,983,480 to 56,985,042 | 3.14 to 3.21 s |
| S1, the Practice with the development script, its feed row and the runner's rows | 119 modules | 57,272,506 to 57,273,540 | 2.95 to 3.05 s |

S1 adds the registry module to the enrollment image and about 110,000
steps, 0.2 percent, for the reader's notes and the holders' checks over 60
memberships; a script, its trigger and its module add about 290,000 more.
The wall times differ by less than they vary between repeats. The boot
with the script printed `PRACTICE ENROLLED scripts: done new`. A first try
of that boot without the runner among the sources of scheduled work was
refused, as the reader refuses it: `practice.script[0]: scripts need their
runner as a source in [practice.dispatch] sources
'org.akashic.practice.scripts'`.

## The checker's bar

`module_problems` (`toolchain/language/measure.py`) loads a module after
the base vocabulary and its REQUIRE closure in an ordinary and a strict
run. For `scripts/devtools/done.f`, whose closure holds the registry,
`interop/value.f` and what they require, the checker reads 3,291
definitions in each run, in about a second each; the module's own three
definitions are inferred in the strict run from their code all the way
down, with no mismatch or finding, and `SCRIPT-DONE-STEP` infers as
( x -- addr 0 ), the shape of ( input -- output status ).
`test_practice_scripts.py` also gives the checker a module that misses the
bar four ways and checks that it names each.

Across the library, the findings ratchet counts 48,028 definitions (47,938
before) and 46,863 inferred, and no count of findings, mismatches or
definitions not inferred moved. The refactor inventory counts 794 modules
and 2,969 edges (792 and 2,964 before): the registry and the development
script, under `scripts/`, an independent prefix whose modules may import
no applet.
