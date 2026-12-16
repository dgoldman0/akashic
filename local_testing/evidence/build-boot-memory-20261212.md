<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# The memory a build's in-process boots leave behind (2026-12-12)

The single-applet journey Desk with Daybook peaked at 890 MiB of aggregate
resident memory on Akashic c8e63a18d with MegaPad 1a0f2f51 (2026-12-12
03:38) and at 1,402 to 1,403 MiB on Akashic 776bf60e2 and 3113e6365 with
MegaPad 778937a3 (08:04), while the guest did the same work, about 411
million semantic steps on core 0. This note records how the cause was found
and what the fix changes.

## The runs

Every run below is the journey `physical_desktop_acceptance.py --applet
daybook --system-volume --token-modules --user-volume` (the shipping form)
under the test slot for heavy runs, on 2026-12-12, inside a sampler that read
each process's `/proc/PID/status` every 0.25 seconds and, at set times, the
mappings of every process over 200 MiB, with a sample of each large anonymous
mapping's pages.

| Akashic | MegaPad | Result | Peak | Journey child | Simulator | Steps on core 0 |
|---|---|---|---:|---:|---:|---:|
| desk-b6 661a4a036 | d3749d0b | PASS, 148.7 s | 1,406 MiB | 960 MiB | 424 MiB | 412,639,202 |
| c8e63a18d | d3749d0b | PASS, 147.9 s | 1,403 MiB | 957 MiB | 424 MiB | 411,239,086 |
| c8e63a18d | 1a0f2f51 | PASS, 148.9 s | 1,404 MiB | 959 MiB | 424 MiB | 412,487,240 |

The third run used the trees of the 890 MiB run and the same native library,
`_megaforth_native` with SHA-256 c0f1c9db…, built on 2026-12-06 and unchanged
since; the journey's processes load no other MegaPad library, so MegaPad's
RTL and emulator commits between 1a0f2f51 and d3749d0b, which changed the
emulator's accelerator, do not reach them. The rise therefore comes from
neither tree. Desk with the Agent on desk-b6 and d3749d0b peaked at 867 MiB
(PASS, 72.5 s), with the journey's child at 416 MiB.

## Where the memory is

The journey's child process builds the image and then runs the viewer. In
the Daybook runs it held about 700 MiB once the build finished and never gave
it back; in the Agent run it fell from 592 to 336 MiB at about 12 seconds.
Its large anonymous mappings were mostly zero pages in sizes of the disk
images (the 131 MiB system volume, the 64 MiB user volume, the 32 MiB boot
volume) and pages of guest memory.

A further Daybook run logged every full collection of the interpreter's
cycle collector in each process, and forced one in the child at 60 seconds.
The child ran full collections at 3.5 to 9.7 seconds, during the build, and
none after its last in-process boot. The forced collection freed 1,351,496
objects, among them two `MegaForthRuntime`, two `SparseAddressSpace`, two
`HostedPlatform` and eight storage services, and the child's resident memory
fell from 896 to 511 MiB.

## The cause

The image tool boots in its own process through MegaPad's simulator: once to
record the token forms of the modules (`_record_token_files`) and once to
enroll the Practice (`enroll.py`). A runtime, its address space, its platform
and its storage services refer to one another, and each storage service keeps
a whole copy of its disk image, read from the image file (MegaPad
`simulator/accel/storage_service_bindings.h`), so a finished boot holds about
228 MiB of images and the memory its guest touched. The interpreter frees
such a group only in a full collection, which its allocation counts schedule.
Whether one falls after the build's last boot decides whether the process
that built the image carries the boots into what it runs next. In the
journeys that is the viewer, and the aggregate figure moves by about 400 to
500 MiB with nothing in the guest changed: the Daybook journey's recorded
peaks since 2026-12-09 are 1,270, 1,356, 887, 863, 890, 1,403 and 1,403 MiB,
and the other journeys' figures move between two such levels in the same
way.

## The fix

`toolchain/image/build.py` gains `collect_finished_boot()`, a full collection,
which the build calls once it has taken the token forms from the recording
boot, and `enroll.py` calls once it has taken the enrollment boot's output.
`test_token_modules_build.py` asserts that no `MegaForthRuntime` is left,
live or as garbage, after a build that records token forms and enrolls a
Practice: without the fix the check finds two runtimes, and with it none.
A full collection costs 0.02 to 0.11 seconds in the logged build when it
frees little and 0.32 seconds when it freed two boots, against several
seconds for each boot.
