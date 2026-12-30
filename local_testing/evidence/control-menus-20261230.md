<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Control menus and browser selection, 2026-12-30

The [Control guide](../../docs/tui/applets/control/control.md) covers the
browser and its actions. The [previous Workshop check](control-terminal-20261229.md)
exercised the terminal at 280 columns by 84 rows. It never opened a Control
menu. This check uses the 160 columns, 48 rows and 16-pixel font of the
shipped Workshop.

## Browser selection

With `6 7 * .` in the command field, one click on Pad showed **5 operations**
and **Show operations**. Selecting Workspace changed that row to **Writable**
and **Check path**. Both selections preserved the number of results, the
selected result's key and the complete draft. Ctrl+E restored the result
buttons and **Run** produced `42`. Later, clicking **Show operations**
listed Pad's five operations with **Inspect** and **Call**. Scrolling the
browser brought Workspace back into view after a file and task appeared.

## Menus over a live result

A dropdown covered the status fields Control had used as headings. The
[status overlap rule](../../docs/rich-terminal/STATUS-FIELDS-PRODUCER.md)
refuses a whole rich frame when a menu already owns part of a status
rectangle. Control now uses ordinary labels for the headings and keeps
the engine status in the footer. The overlap rule is unchanged.

The viewer opened Terminal, Result and Help in turn over `42`. It checked
the menu entries, shortcuts and their targets on each acknowledged open
frame, then closed the popup with Escape. All four menu bars, Pad's text
area and File Explorer's table remained in the rich projection. The PNGs
from display offers 13, 17, 21 and 25 were byte-identical. These show
the screen before the first menu and after each dismissal.

The first visual review found a clipped Refresh button and crowded text
beside Ctrl+W. The browser now has 22 columns in an 80-column tile. The
shared viewer accounts for the popup inset and the padding inside the
clickable row. A test with a fixed-width rectangle font measured a gap
of zero pixels before that correction and verified the eight-pixel gap
afterwards. The second review confirmed both complete buttons and the
space between the watch command and its shortcut.

The browser scrollbar still changes texture while a menu crosses it.
The shared producer leaves an overlapping track or divider to the
retained frame's text drawing. The stippled track returns to its usual
appearance on dismissal. The frame stays rich throughout.

## Physical checks

Both journeys ran through the Fantasy Engine command with its journey
build, the native simulator and the X11 viewer. The tested sources were
Akashic `a99f88504`, Fantasy Engine `1269ee90`, MegaPad `c8d1b809a` and
LM1 `440c1b3b0`. Workshop acknowledged 58 milestones and 57 scripted inputs.
The opening and closing CELL snapshots came from offers 1 and 117.
The filesystem check in the Workshop driver has no expected paths.
A separate read with the pinned `debugfs` matched all 57 bytes of
`/workshop/pad-task.f` and found a 138-byte `pad-task.ft` with the
`MFTOKEN1` header.

The standard Desktop at 280 columns by 84 rows with an 18-pixel font
acknowledged 55 milestones and 57 scripted inputs. The opening and
closing CELL snapshots came from offers 1 and 117. The driver verified
both expected files. An earlier launcher exited with status 143 and
left no supervisor record. The figures here come from a fresh run
supervised through a transient user service.

Both supervisors returned zero. Neither journey received manual input.
Both user volumes passed `e2fsck` after journal replay. These checks
cover the simulator and viewer at the two tested sizes. Hardware and
other window sizes remain unverified.

## Targeted tests

Run `20261230-083722.470-7163` used the four tested revisions above.
Seventeen units ran and passed. Eleven matched earlier passes on the
same inputs. Both earlier runs used LM1 `440c1b3b`.

| Matching units | Recorded run | Akashic | Fantasy Engine | MegaPad |
| --- | --- | --- | --- | --- |
| Control, applet journeys and Desktop driver | `20261230-083603.601-6a26` | `b3e1bda8+changes` | `1269ee90` | `807f4d97+changes` |
| Partial repaint, Forth chrome, compositor replay, clipping, semantic controls, Pygame view and viewer input | `20261230-083603.601-6a26` | `b3e1bda8+changes` | `1269ee90` | `807f4d97+changes` |
| UIDL retained architecture | `20261230-082819.642-5011` | `3c49f440+changes` | `270b397d` | `807f4d97` |

## Local Workshop frames

These 1600 × 912 pixel PNG files remain beside this note locally.
Git excludes the screenshots.

| Display offer | File | SHA-256 |
| --- | --- | --- |
| 7 | `control-pad-preview-20261230.png` | `f97dac5c3ffd051f2463e821168078167a87a87ce4d49f8d5f0dccc536e51e89` |
| 9 | `control-workspace-preview-20261230.png` | `82dd34451edb815693682ba04ecdd747e586e4a1e40ffabdf1b5401d7d4dbd5b` |
| 15 | `control-terminal-menu-20261230.png` | `4260094274bfa0b15452087f4213641ec5748b9ab87f097198a5e59e8ad6b332` |
| 19 | `control-result-menu-20261230.png` | `a6b3233979fe90e23e6cdc82a15995e83249bc0b90dc68e8f8ada06f7cb3abfb` |
| 23 | `control-help-menu-20261230.png` | `4ad0d0a5b7189c1cca899c43a08c29923766596f5d379af8f9a331551374eb66` |
| 25 | `control-closed-20261230.png` | `5cf0c4e4ad8957651fb2f4fec635f5062619afbf70481dfb2f4bcaedec63c488` |
| 93 | `control-pad-operations-20261230.png` | `5b13678a31ffb3970458aeef034a1fb85b8971d1b6908153e658454a8460b743` |
