<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Realizing bound resources at enrollment (2026-12-12)

Release plan Part 5b, slice B4: enrollment asks the owner of each resource a
Practice binds to realize it (`docs/runtime/practice-realize.md`), and
Daybook's realize word gives the Practice's calendar its sample day.

## What the enrollment boot costs

`measure_enroll_t.py` (session T's notes, `t-working-files`) enrolls on a fresh
64 MiB user volume and again in the update form, through the image tool's
own `enroll()`, and counts the guest steps of the enrollment boot's script
(`autoexec_semantic_steps` of MegaPad's image bootstrap), which host load
does not change. The trees are Akashic c8e63a18d, before B4, and the B4
worktree on it. The B4 boots load Daybook's realize module, as a Desktop
image's enrollment boot does.

| Practice | Form | c8e63a18d | B4 |
|---|---|---:|---:|
| The Desktop's development Practice | fresh volume, ENROLLED | 52,057,796 | 52,085,923 |
| The same | update, CURRENT | 23,208,034 | 23,378,772 |
| Desk with Daybook's, the calendar bound with its sample day | fresh volume, ENROLLED | | 63,946,440 |
| The same | update, CURRENT | | 23,769,895 |

Loading the realize module and the record's checks cost 28,127 steps on a
fresh volume (0.05 percent) and 170,738 in the update form (0.7 percent).
Realizing the calendar, which derives the home of Daybook's stores, reads the
sample day from the documents place and writes Daybook's document through a
checked replacement on the ext4 user volume, costs 11.86 million steps. The
update keeps the calendar's locator and asks no owner, so it stays within
0.4 million steps of the Desktop's.

Each boot took 2.4 to 2.7 s of wall time, 0.3 s of it the enrollment image's
build. These ran in lock slot 2 while another session's test run held slot
1, so the times show the order of magnitude, seconds, and are not timing
figures.

## Where the sample day comes from

Before B4 the boot of Desk with Daybook wrote the sample day into Daybook's
home before Desk started, through a seed of the harness. Now the profile's
Practice binds Daybook's document as its calendar, and in the shipping form
the binding's seed imports the image's sample `daybook.md` from the documents
place, so the realize word writes it once, at enrollment, in the folder the
activation gives Daybook's stores (`/records/org.akashic.daybook/daybook.md`).
`test_desk_records_seed.py` runs that enrollment over the shipping form's
places and reads the document, and `test_image_configuration.py` builds a
configuration whose Practice binds the calendar with a seed from a folder of
the user volume and reads the document from the volume after replaying its
journal. In the linked form Daybook's home is the one place, which holds the
image's sample, so the binding imports nothing and the realize word writes
nothing.
