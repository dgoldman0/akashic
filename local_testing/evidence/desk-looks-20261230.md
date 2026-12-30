<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Desk appearances at Workshop and Desktop size, 2026-12-30

## Reading the screen

The [local comparison page](desk-looks-20261230/index.html) switches
between Reference, Flowing, Print and Console. Select the result, the
browser selection or the five-app Desktop and press **B** to switch
between versions. **Actual size** shows the original pixels. The Terminal
and File menu views show the final version alone. The previous menu
positions no longer open the same menu in every appearance.

Each window is 1,600 by 936 pixels. Desk occupies 160 columns by 48 rows
at 10 by 19 pixels per cell. A 24-pixel strip below Desk belongs to the
viewer. The host ran the normal session viewer against the native
simulator, using the 16-pixel DejaVu Sans Mono font, local UI fonts and
the SDL dummy video driver. A local capture script saved the displayed
surface after the viewer acknowledged its offer. Each appearance made a
fresh display claim with its own layout metrics. The applications came
from Fantasy Engine's Workshop and Desktop journey configurations with
the scripted provider and isolated user volumes.

The initial code was Akashic `1d1bd6be3` and MegaPad `7b50b013`. The
final comparison used the working files committed as Akashic `619405c70`
and MegaPad `e067743b`. The 32 PNG files and the page stay local under
`desk-looks-20261230/`. Its `SHA256SUMS` file lists all the captures
and has digest `5ee0dfff45518b30ca8a84eb951a5d6ea148d5b2af143994e6cb16f58282edb3`.
An offline Chromium check loaded every image, exercised both versions,
zoom and the keyboard shortcut, and checked the page width at 398,
1,024 and 1,440 pixels.

## What changed in the live viewer

In Workshop the comparison follows Alt+2, `6 7 * .` and Enter, then
Ctrl+G and Down. The command and `42` remain visible after selecting
**Command guide**. Its summary and **Show commands** replace the actions
above the transcript. **Command** brings focus back to the input and
**Run** submits it. The top row of each side now carries the actions for
that side. Pad and File Explorer both start on Workspace. Pad shows its
output pane when needed.

| Appearance | Observation in the first view | Final check |
| --- | --- | --- |
| Reference | Controls occupied 19 pixels and app titles were missing from the menus. | Controls have 38 pixels of layout height. Compact folders and files still use 19 pixels per row. |
| Flowing | The outlines of neighbouring controls touched and tab labels competed with the editor. | Rounded controls have separate edges. A list or tree item occupies two rows, including for paging and clicks. |
| Print | Dark lettering made the selected output hard to read against the blue. | The selected heading and result use paper-coloured type. The footer uses the same paper palette. |
| Console | Dark strips broke up the heading and prompt. Long menu rows could lose the final command. | The pane accent continues through the toolbar and command row. Pad's File menu shows Quit and its bottom edge. |

The ordinary Desktop check also covered the narrower panes of Pad, File
Explorer and Daybook above Grid and Agent. The app menu doubles as the
title when the names coincide. All task names fit in the dock at this
size. The live comparisons used eight retained regions in Workshop and
ten in Desktop. The separate supervised runs below check input against
the frame acknowledged by the physical viewer.

A direct RGB comparison used the captured windows, with the upper
left pixel at (0, 0) and the right and lower bounds excluded. In
Workshop, between browser selection and opening Terminal, all pixels
in the exposed strip (1420, 78) to (1600, 406) matched. In Desktop,
between the opening screen and File menu, the strip (464, 80) to
(505, 356) also matched. The neighbouring panes in (0, 0) to
(790, 912) in Workshop and (545, 0) to (1600, 912) in Desktop matched
as well. This held in all four appearances. The checks exclude the
popup and the focus changes in the toolbar or editor border.

## Physical viewer checks

Akashic `90a0a06f7` includes the Workshop preview check. The four
journeys used that clean checkout, MegaPad `e067743b9`, Fantasy Engine
`133ba2b56` and LM1 `440c1b3b0`. The supervised driver was
`local_testing/physical_desktop_acceptance.py`. Workshop and Desktop
ran through the Fantasy Engine command with the respective shipping
configurations built for journeys. Pad and File Explorer ran separately
in Desk with the default system volume, token modules and user volume.

The native simulator drove the X11 reference viewer. The supervised
viewer exercises the original one-row control geometry. The four
appearance comparisons above exercise the live viewer's negotiated
layout. Neither run qualifies a hardware display or touch input.

| Journey | Columns × rows | Font size | Checkpoints | Scripted inputs | Initial and final CELL offers | Verified files |
| --- | --- | --- | --- | --- | --- | --- |
| Workshop | 160 × 48 | 16 px | 57 | 56 | 1, 115 | 0 |
| Pad alone | 280 × 84 | 18 px | 24 | 23 | 1, 49 | 1 |
| File Explorer alone | 280 × 84 | 18 px | 71 | 70 | 1, 125 | 3 |
| Desktop | 280 × 84 | 18 px | 55 | 57 | 1, 117 | 2 |

Each supervisor completed successfully. All recorded frames had
retained content and each journey recorded zero manual input calls.
The initial and final CELL snapshots were ready. No run returned to
CELL after rich output began. All four user volumes passed `e2fsck`
after journal replay.

In Workshop, the preview showed Pad's five operations, then Workspace
and its write access. The command text survived the change of focus.
Display offer 13 showed `42`. Closing Terminal, Result and Help produced
byte-identical PNGs at offers 17, 21 and 25. At offer 55, Control had
received Pad's saved file and showed **Build**, **Load**, **Open** and
**Reveal**. Offer 63 showed `0 125` and the completed CUBE task on LM-1.
Offer 67 expanded its details. The Workshop verifier has no expected
file list. A separate read with `debugfs` found the 57-byte source
at `/workshop/pad-task.f` and the 138-byte module beginning with
`MFTOKEN1` at `/workshop/pad-task.ft`.

Pad alone exercised selection, styled text, a link, Save As and the
new file in its sidebar. File Explorer exercised rename, cancellation
of a delete, previews, cross-place operations, folder selection and
return from the Desk launcher.
On Desktop the File menu included the final command and its shortcut.
The View menu in File Explorer showed the active sort. Daybook showed
the mixed-script task beside the month grid. The run returned from a
document and picture in File Explorer to a link in Pad.

## Automated checks

The targeted run `20261230-100409.794-9595` selected 56 units.
It ran 38, with 37 passes and one failure, and reused 18 unchanged
passes. Its source identifiers were Akashic `1d1bd6be+changes`,
Fantasy Engine `133ba2b5`, LM1 `440c1b3b` and MegaPad `7b50b013+changes`.
This included the full and partial repaint comparisons, short menus,
contrast on selected styles, padded text hits, tab hover, the applets,
and Desk's layout and title checks.

The shutdown accounting check in `test_desk_shell_model.py` failed
again in isolation. It reported 49,832,608 free bytes of extended
memory against an expected 49,836,720. An isolated checkout of
Akashic `1d1bd6be3` reproduced the same 4,112-byte shortfall at the
same assertion, before these changes (baseline runs
`20261230-094516.745-4f9c` and `20261230-094632.405-552b`).
The cause remains open. The check and its expected value are unchanged.

The first supervised Workshop attempt waited at the Pad preview because
its check read residual glyphs. The live screen showed the expected
selection. The revised check requires the text in the retained status
field beside the live action. Run `20261230-100828.970-a437` passed
`test_rich_terminal_applet_journeys.py` on Akashic `619405c7+changes`,
Fantasy Engine `133ba2b5`, LM1 `440c1b3b` and MegaPad `e067743b`.
It reused `test_rich_terminal_desktop_acceptance.py` from
`20261230-100409.794-9595` with the source identifiers given above.

The 18 unchanged passes below are grouped by their recorded run. Unit
names omit the `test_` prefix and `.py` suffix. The first row is in
Akashic and the others are in MegaPad.

| Units | Source run | Akashic | Fantasy Engine | LM1 | MegaPad |
| --- | --- | --- | --- | --- | --- |
| `tui`, `layout_metrics`, `explorer`, `widget_pointer`, `semantic_item_views`, `uidl_collection_snapshot`, `widget_revisions`, `widget_change_words`, `widget_queries` | `20261230-095915.507-84b4` | `1d1bd6be+changes` | `133ba2b5` | `440c1b3b` | `7b50b013+changes` |
| `rich_terminal_layout_metrics` | `20261230-094954.824-6054` | `1d1bd6be+changes` | `133ba2b5` | `440c1b3b` | `7b50b013+changes` |
| `rich_terminal_chrome_forth` | `20261230-083603.601-6a26` | `b3e1bda8+changes` | `1269ee90` | `440c1b3b` | `807f4d97+changes` |
| `rich_terminal_control_event_input` | `20261230-091148.339-d75f` | `007ee5db+changes` | `b29c8861` | `440c1b3b` | `64525b28+changes` |
| `rich_terminal_semantic_view` | `20261230-083722.470-7163` | `a99f8850` | `1269ee90` | `440c1b3b` | `c8d1b809` |
| `final_raster_damage`, `rich_terminal_semantic_scene`, `rich_terminal_dialog_model`, `rich_terminal_dialog_wire`, `rich_menu_projection_damage` | `20261230-091858.557-ee95` | `bbc38a9f` | `b29c8861` | `440c1b3b` | `01d4e16b` |
