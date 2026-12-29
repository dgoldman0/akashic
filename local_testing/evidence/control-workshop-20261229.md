<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Control in Workshop, 2026-12-29

Control can receive a file through Desk, operate on it by selection
and pass a result from one applet to another by number. This checks
decision 47 in Part 7b of the Fantasy Engine release plan. The
[Control guide](../../docs/tui/applets/control/control.md) describes
the operations.

## From Pad to Control and File Explorer

The physical driver ran Workshop through the Fantasy Engine command
with the workspace checkouts and the journey build. It used Akashic
`7975b96c9`, Fantasy Engine `dc050032`, MegaPad `807f4d97` and LM1
`440c1b3b`. The viewer acknowledged 41 milestones. Each of the 40
scripted inputs followed the displayed frame to which it belonged.

Pad entered `pad-task.f` once, in its Save As prompt. Its inspection
command sent the saved locator to Desk. Control received and selected
`vfs://workspace/pad-task.f` as result `#16`. Building produced
`pad-task.ft` and left the source selected. Loading used that token
file. The task evaluating the cube of five on LM-1 returned status
zero and the value 125. Inspection left that output visible above
the word, engine, state and issue number.

Control called `pad.document.active` and received the file again
as `#44`. It asked File Explorer to reveal the file. The details table
selected `pad-task.f` and the status bar showed `Workspace/pad-task.f`.
The sidebar retained its earlier highlight on Reference. The command
`:call fexplorer.file.text #44` then returned both source lines at
`#54` and `#55`. These numbers identify rows in this run only.

The replayed user volume passed `e2fsck`. The Workshop driver has
no expected paths in its volume check. A separate read with the pinned
`debugfs` matched the two source lines and their final newlines, 57
bytes in all, and found a 138-byte token file beginning with `MFTOKEN1`.
The journey also checked the read-only library refusal and the result
`-1 4` from the sliding puzzle example.

Two full 3080 × 1764 pixel frames were inspected and kept locally
beside this note. Git excludes the images. The hashes are of the PNG
files.

| Local frame | Display offer | SHA-256 |
| --- | --- | --- |
| `control-inspected-20261229.png` | 41 | `d8c0c59ba0ee306c8a7f5bb61d83eaa6683f7c52c5fb691e9d09219553930d1c` |
| `control-received-text-20261229.png` | 57 | `9545869a1fa11aed31cd5c0de97f8f4d7523591f3ebbc1c229add98363bff11f` |

## Regression coverage

Akashic `aa716d94b` added the existing Workshop launch option to the
driver test. The single-applet Pad journey passed 24 milestones and
the canonical Desktop passed 55 with this checkout and MegaPad
`807f4d97`. All three journeys used the native simulator with token
modules on the system volume and a writable user volume. All checked
the initial and final CELL snapshots and passed the filesystem check
after journal replay.

The live Control test covered numbered calls, schema validation,
withdrawn grants, closed instances, slot reuse, a request needing
approval, cancellation, deferred completion after close and a session
without languages. Closing run `20261229-180149.383-e281` on Akashic
`aa716d94b` and `fantasy-engine dc050032` passed the image configuration
and architecture inventory units and both repositories' licence checks.
The test tool reused 13 passes with matching inputs. The table gives
their source runs. Each used LM1 `440c1b3b` and MegaPad `807f4d97`
except for the image tool, which used MegaPad `b41edf88+changes`.

| Units | Run | Akashic | Fantasy Engine |
| --- | --- | --- | --- |
| Image tool | `20261229-171226.917-58b7` | `9d6e8435+changes` | `d4289df1+changes` |
| Pad contracts, document creation, memory and owned documents | `20261229-174820.198-b77b` | `84252c59+changes` | `b0e74437` |
| Packaging, system image check and Desktop acceptance driver | `20261229-175007.481-be07` | `84252c59+changes` | `b0e74437` |
| Menu snapshot | `20261229-175225.907-c580` | `84252c59+changes` | `b0e74437+changes` |
| Control | `20261229-175847.741-d789` | `ce57371f+changes` | `1e0849b0+changes` |
| Retained interface and shipped configurations | `20261229-175923.120-d9e4` | `7975b96c` | `dc050032` |
| Applet journey driver | `20261229-180129.554-e0ab` | `7975b96c+changes` | `dc050032` |
