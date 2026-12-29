<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Control terminal and system browser, 2026-12-29

The [Control guide](../../docs/tui/applets/control/control.md) covers the
browser, command line and results. Part 7c of the Fantasy Engine release
plan checks that the field accepts input on focus, a saved file needs
no second path entry and the visible actions match the selection. The [earlier Workshop record](control-workshop-20261229.md)
covers the underlying requests and grants.

## First use in Workshop

The physical driver built Workshop through the Fantasy Engine command
with Akashic `49eed6cb5`, Fantasy Engine `770b74fe`, MegaPad `807f4d97`
and LM1 `440c1b3b`. It used the native simulator and the shipping layout
with system token modules and a separate writable user volume.

The first frame contained a sectioned browser, a history of cards and a
nonmodal text field with a placeholder. Control listed the four applets,
Workspace and Libraries. Only Pad and File Explorer had access to the
Reference binding. Immediately after focusing Control the driver typed
`6 7 * .` and clicked **Run**. The selected output was `42` and the
command field was empty again.

Pad saved `pad-task.f` and sent its locator. The driver clicked **Build**
and verified that the selected source kept its original identity and that
only one source card remained. The compiled file had its own reference.
Loading used that token file. Enter submitted `5 W' CUBE TASK AWAIT . .`
in the same field. Control displayed the raw output `0 125` and identified
LM-1 as the engine. Inspecting the task expanded its existing card with
the task number, issue and status. Its action changed to **Collapse**.

Tab completed the live operation name in `:call pad.document.active`.
When Pad replied, the selected file offered **Build**, **Load**, **Open**
and **Reveal**. This check catches the case where the preceding task
action survived until a later timer tick. The driver revealed the file,
recalled the last command with Up, restored the empty draft with Down and
passed the file reference to File Explorer. Both source lines appeared.

Opening Pad in the browser showed its operations with **Inspect** and
**Call**. **Get file from Pad** returned the file again. Opening Workspace
offered **Cancel input** while the field accepted a path. The driver
resolved `/hello-uroko.f`, verified the refusal to build in Libraries,
then loaded the puzzle example and obtained `-1 4`.

## Physical evidence and limits

The Workshop viewer acknowledged 45 milestones with 44 scripted inputs.
The canonical Desktop on the same Akashic and MegaPad revisions passed
55 milestones with 57 scripted inputs. Both drivers tied each input to
a displayed frame. The CELL checks covered the opening and closing
snapshots at display offers 1 and 89 in Workshop and 1 and 117 on the
Desktop. Neither run received manual input. Both supervisors returned
zero and both user volumes passed `e2fsck` after journal replay.

Workshop has no expected paths in the driver's volume check. A separate
read using the pinned `debugfs` matched all 57 source bytes including
the final newline and found a 138-byte `pad-task.ft` beginning with
`MFTOKEN1`. Two earlier attempts lost their supervisors and the launch
command exited with status 143. The cause was undetermined. Neither
attempt contributed to these results.

The visual review covered the command field, selection, file toolbar,
expanded task, Pad operations and the File Explorer reveal. The latter
selected `pad-task.f` in the details table and showed
`Workspace/pad-task.f` in the status bar, while its sidebar kept the
previous Reference highlight. These runs cover the simulator and its
physical viewer. They do not establish usability with a new user,
physical hardware behaviour or the layout at every window size.

Three full 3080 × 1764 pixel PNG files from the completed Workshop run
remain beside this record locally. Git excludes the screenshots.

| Local frame | Display offer | SHA-256 |
| --- | --- | --- |
| `control-terminal-welcome-20261229.png` | 3 | `fc862ec2953d573b0817b1cfc6f4384d972dfae229da33ad8ca15c9abbafb96c` |
| `control-terminal-file-20261229.png` | 31 | `a0d24ea4219af14803dd4d44bc9d46ee551c72f1b33840bf97a790b9927f488f` |
| `control-terminal-task-20261229.png` | 43 | `b442b3d6bea9f0e9054110b2088570ef93d0f49507c2958feeac60392b83813f` |

## Targeted checks

Run `20261229-185034.983-668f` used the Workshop revisions above. The
architecture inventory, image configuration and both licence units ran
and passed. Nine other units matched recorded passes. The table identifies
the source of each. All used LM1 `440c1b3b` and MegaPad `807f4d97`
except the image tool, which used MegaPad `b41edf88+changes`.

| Units | Recorded run | Akashic | Fantasy Engine |
| --- | --- | --- | --- |
| Control and retained interface | `20261229-184946.058-6372` | `786942d1+changes` | `5227628d` |
| Applet journey driver and configurations | `20261229-185015.406-64fb` | `786942d1+changes` | `5227628d+changes` |
| Desktop driver and packaging | `20261229-184650.659-5af3` | `786942d1` | `5227628d` |
| Menu snapshot | `20261229-184523.566-569b` | `18939dab+changes` | `5227628d` |
| System image check | `20261229-175007.481-be07` | `84252c59+changes` | `b0e74437` |
| Image tool | `20261229-171226.917-58b7` | `9d6e8435+changes` | `d4289df1+changes` |

The native Control unit exercised command completion and draft recovery
in a growing input widget, selection identity, changes to registry
membership, stale grants, component closure, cancellation, task slot
reuse and operation without the Workshop language provider.
