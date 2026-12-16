<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# What a Practice's enrollment costs, and what came off it (2026-12-13)

Everyday's enrollment boot took 445,202,954 guest steps on Akashic 1791d1a8e.
That is the boot a shipping-form build of Everyday runs to write the
Practice onto a fresh 64 MiB user volume, with Daybook's, Streams' and
Library's realize modules (fantasy-engine
`configurations/everyday/configuration.toml`). Almost none of those steps
were the owners' own work. For the empty Drafts collection, Library's realize
word spent 0.5 million of its 264 million steps itself. The rest went to the
words under it: the ext4 driver's work after each operation took 43 percent,
the persistence layer's checks and page handling 34 percent, and feeding the
CRC engine 18 percent. Each Library capture, the path every document a person
or the Agent writes takes, cost about 120 million steps for the same reasons.

Five changes took that cost down without weakening any check. The two that
make every store and ext4 operation cheaper also lower what a machine pays
for each Library write, Pad save and Streams refresh. One makes a machine's
first boot cheaper. Two take work off the host's builds. This note gives
their guest steps on MegaPad's simulator and their cycles on its emulator.

## How the figures were taken

Guest steps are the simulator's semantic steps, measured with
PYTHONHASHSEED=0 and the simulator's entropy model given a fixed seed.
Repeats then differ by about 1,400 steps in 445 million. A BIOS word such as
`COMPARE` counts as one step whatever its length, so steps overstate what
moving a loop into one saves on a device. The step figures are of the whole
enrollment boot, its module loading included (about 20.5 million).

Cycles are the emulator's, read by the guest's own `PERF-CYCLES` around the
enrollment word, in an enrollment whose Drafts collection imports one
capture: a text file of 50 bytes, `welcome.txt` from the desktop samples.
Its steps are given beside them.

The first three rows were measured on 1791d1a8e, the last three on 4286375d4,
the base of the commits. The two commits between them, Library's PDF import
(241f25ab6) and Pad's new-file operation (4286375d4), added about 14,000 steps
to the boot.

| Tree | Everyday's enrollment, steps | With one capture, steps | Enrollment word with one capture, cycles |
|---|---:|---:|---:|
| 1791d1a8e | 445,202,954 | 564,607,143 | 1,972,489,608 |
| with the checks through `COMPARE` | 322,290,486 | 407,188,833 | 1,570,248,798 |
| and the journal map's memo against a copy | 269,932,649 | 340,705,785 | 1,230,036,639 |
| 4286375d4 with those two | 269,946,997 | 340,726,387 | 1,230,047,725 |
| and the volume unmounted at enrollment | 272,260,704 | 343,331,755 | 1,242,813,902 |
| and Library's realize word as one call | 255,941,865 | 322,932,034 | 1,181,723,886 |

Everyday's enrollment boot fell 42.5 percent in steps, and the one-capture
enrollment word 40.1 percent in cycles. A capture now costs 67.0 million
steps, against 119.4 million.

## The checks answer through COMPARE

Every store and ext4 operation runs small checks. A page write compares the
4,032 bytes it reads back with the ones it wrote, and every store check
compares the store's file paths: Everyday's enrollment made 6,496 root
checks. Every check of the ext4 journal writer scans its checkpoint area for
zeros, 10,001 scans of 49.9 MB in that enrollment. Every reload of a mount
asks the bitset words whether the blocks its metadata claims are marked in
the bitmaps. Each check walked its span a byte, a cell or a bit at a time.

Each now answers through `COMPARE`, which the BIOS runs as one machine-code
loop: `utils/byte-fill.f`'s `BYTES-FILLED?` for the zero checks and for the
whole bytes of a bit range, and `COMPARE 0=` for the equality checks. Before
the change was committed, a scratch differential check ran in an enrollment
boot. It compared the ten words and `BYTES-FILLED?` with the loops they
replaced over every span and offset of patterned buffers and every bit range
of 20 starts and 100 lengths: 269,048 cases, with no difference. On the
emulator the change saved 20.4 percent of the one-capture enrollment word's
cycles, where it saved 27.9 percent of its steps.

## The journal map's memo is confirmed against a copy

Every reload of an ext4 mount checks the journal. The check keeps the map it
built before while every input of that build still holds, and the map and
its uniqueness table are among those inputs. The driver confirmed the two
tables with a CRC32C over them, about 96 KiB on the 64 MiB user volume, fed
to the CRC engine from a Forth loop: 0.34 million steps at each journal
check, 52 million in Everyday's enrollment.

The journal workspace now holds a copy of the two tables after them, filled
when the map is built. The check compares each table with its copy in one
`COMPARE`, which finds every changed byte where a 32-bit CRC can miss one.
The copy takes 98,304 bytes of the user volume's 512 KiB mount arena, which
held 194,704 bytes after the enrollment, so 231,280 remain free. On the
emulator this change saved more cycles than steps, 21.7 percent of the
one-capture enrollment word against 16.3 percent of its steps, since the CRC
loop cost more cycles a step than the work around it.

## The shipped user volume is clean

An enrollment boot with its home on the user volume wrote the Practice's
records through the ext4 driver's journal and stopped with them still there.
The volume a build shipped carried `needs_recovery`, and every machine
replayed the journal at its first mount. The enrollment boot now unmounts the
volume once it has printed its outcome, which writes the journal home, and a
boot that cannot unmount it fails the build.

On the emulator, a machine's first mount of Everyday's freshly enrolled user
volume was timed by the guest's `PERF-CYCLES` around the boot's mount word
(`_boot-user-volume`). It took 43,493,320 cycles with the journal left to
replay and 9,872,146 cycles with the volume unmounted at enrollment. The
saving is 33.6 million cycles, 77 percent of that mount, once on every
machine. One tree mounted both volumes, 1791d1a8e with the two checking
changes, so only the enrollment differed. Measured on 1791d1a8e, the replay
took 8.68 million steps, 642 read requests, 135 write requests and 7 flushes.
The work moves to the build: the unmount adds 2.31 million steps to Everyday's
enrollment boot and 12.8 million cycles to the one-capture enrollment word.

## A shipping-form build enrolls once

A build that records its modules' token forms first builds the image in
source form and boots it to record them. That recording build enrolled the
Practice on a scratch user volume of its own, and the build then enrolled
the volume it ships: two enrollment boots a build. The token forms do not
depend on the Practice. On 1791d1a8e, four recording boots of Everyday's
source image each recorded 411 token forms of 5,053,183 bytes, with no form
differing: two on the enrolled volume (89,825,237 boot steps each), one on a
volume never enrolled (81,143,312) and one on a volume enrolled under another
identity (89,825,237). The enrolled boots' extra 8.68 million steps were the
journal replay the clean volume now spares. Three harness profiles,
`desktop-apt1-daybook`, `desktop-apt1-agent` and
`desktop-daybook-reminders`, seed records at boot and activate the Practice
there, so their recording boot needs an enrolled volume, but not a second
enrollment.

The build now enrolls once, before it records, and the recording boot runs on
a private copy of the volume the image ships. The copy leaves the volume's
zero blocks as holes, so it writes only the blocks that hold data. Each
shipping-form build of Everyday saves one enrollment boot of 272.3 million
steps, with the enrollment image it builds; the device gains nothing.

## Library's realize word works over the store as one call

Each service operation of Library's realize word began a repository call of
its own, with a whole check of the repository's structure at its start, and
the store's close checked it again outside any call. Once the store is open,
the realize word now begins one call, as an upkeep look does, and the close
ends it. Realizing a binding whose collection is already there made 23 whole
checks, 13 of them the store's opening, and now makes 14. Everyday's
enrollment boot fell by 16.3 million steps and the one-capture enrollment
word by 61.1 million cycles, 4.9 percent. Only builds run the realize word,
on the host.

## Where the rest goes

After these changes the largest cost left in a new Library store is filling
its page pool, 45 pages written one ext4 operation each, and the driver's
work after every operation: it re-derives and re-authenticates the mount's
state, about 0.72 million steps a reload before these changes. Both are
device costs at every Library write.

## Checks

The two checking changes were first committed on 1791d1a8e and checked there
as plain pytest, outside the test tool. With the checks through `COMPARE`: the
four ext4 harness files on the simulator, `test_vfs_mp64fs.py`,
`test_akashic_tui_packaging.py`, the persistence suites, Streams' spool
suites, Library's and Streams' realize suites, `test_user_volume.py` and the
three ratchets, 1,176 passed and 1 skipped. With the journal map's copy: the
four ext4 harness files, `test_user_volume.py` and two ratchets, 899 passed
and 1 skipped, the skip being the legacy protocol case `test_vfs_ext4.py`
skips by design. The standing ext4 sample, the 25 cases of
`~/.cache/fantasy-engine/notes/ext4-sample-ids-20261115.txt` run on MegaPad's
emulator with `AKASHIC_EXT4_BACKEND=emulator`, passed on that tree in 130.7 s.
No file the sample reads changed after it, the ext4 driver, the bitset words,
`byte-fill.f` and the harness among them.

The work then moved onto 4286375d4 with the same code; the language checker
and the refactor inventory were measured again there. The test tool's
narrow runs checked the other three changes before their commits: run
20261213-200814.802-906f the clean volume (`test_image_configuration.py`,
`test_desk_scoped_authority.py` and `test_akashic_tui_packaging.py` passed),
and run 20261213-201031.152-9a06 the single enrollment and the realize call
together (18 units passed, among them the configuration, token-modules,
token-equivalence, packaging, user-volume and Library realize suites, and
`test_library_store_checks.py` at its first run on record). A shipping-form
build of `desktop-apt1-daybook`, whose boot seeds records, built one
enrollment image, recorded its token forms on the copy and shipped a user
volume that `dumpe2fs` finds without `needs_recovery` and `e2fsck -fn`
passes.

The closing run, 20261213-201958.127-cce2, checked the five commits together
on d45b5b423 with `--recorded --jobs 3 --memory 3.5` and
`test_library_store_checks` named. It ran 261 units: 260 passed, and
`megapad:tests/test_live_net.py` skipped all its tests, as it does without the
network. It skipped 800 units whose inputs matched passes on record, among
them the token-equivalence and store-checks suites, which matched the narrow
run 20261213-201031.152-9a06. The four ext4 harness files ran whole on the
simulator and passed: `test_vfs_ext4.py` in 404.0 s,
`test_vfs_ext4_user_volume.py`, `test_vfs_ext4_retained_orphan.py` and
`test_vfs_replace_ext4.py`. The run took 80.6 minutes of wall time, its units
together holding at most 3.2 GiB.

The journeys ran on d45b5b423 in the shipping form, in slot 2, while the
closing run held slot 1, so their times are not timing figures. Each passed,
and each build made one enrollment boot:

| Journey | Time, with its build | Peak resident memory |
|---|---:|---:|
| Desk with Library | 39.2 s | 899 MiB |
| Everyday through the fantasy-engine command (`--journey-build`) | 166.3 s | 871 MiB |
| The full physical Desktop | 134.8 s | 922 MiB |

Each journey's user volume passed the pinned `e2fsck` after its journal was
replayed, and the files the Everyday and Desktop journeys leave on it, one and
two, held what they should. Everyday's enrollment boot, which its journey
build runs once now, took 445,202,954 guest steps on 1791d1a8e and 255,941,865
with the five changes.