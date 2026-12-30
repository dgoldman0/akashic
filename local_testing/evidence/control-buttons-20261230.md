<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Control buttons, browser and open menus, 2026-12-30

The [Control guide](../../docs/tui/applets/control/control.md) describes
how to run a command and act on a selection. The [previous menu
check](control-menus-20261230.md) recorded a change of texture on the
browser scrollbar while a menu crossed it. It also located toolbar
actions by looking for bracketed text.

## Interactions in Workshop

The viewer opened the shipping layout of 160 columns by 48 rows at a
16-pixel font size. The browser, cards and editable field remained
visible together. With `6 7 * .` in the field, selecting Pad showed
**5 operations** and **Show operations**. Selecting Workspace replaced
that preview with **Writable** and **Check path**. Ctrl+E returned to
the original command and **Run** produced `42`.

The viewer found each of these controls by identity on the displayed
frame, checked the hit at its center and sent the event against that
frame's acknowledgement.

| Display offer | Button | Result |
| --- | --- | --- |
| 11 | Run | The selected output card showed `42`. |
| 55 | Build | Control built the module from Pad's saved file and kept the source reference selected. |
| 91 | Show operations | Control listed Pad's five operations and offered Inspect and Call. |

The journey also loaded the module and ran CUBE on LM-1. Output read `0 125`
and the task card showed Complete. The journey inspected the task,
retrieved Pad's file, revealed it in File Explorer and requested
its text. It checked the refusal to write into a read-only library and
the result of loading and running the puzzle example.

## Display checks

The Terminal, Result and Help menus opened over the calculation. The
journey required both scrollbars and the dividers to keep their types
and bounds. All six toolbar buttons remained present. A separate pixel
comparison used the exposed area below the popups on the 1600 × 912
pixel screen. Both track strips and the central divider matched the
closed screen at rows 304 through 379, across columns 1010 through 1029
and 1590 through 1599. The action row matched across the tile at rows
380 through 398. The complete screenshots after Escape at offers 17,
21 and 25 matched offer 13 byte for byte.

In the first physical review, the link on a selected file was hard to
read. The foreground was `#64AAFA` on `#2A4B7A`. The final foreground
was `#A2CCFC`, giving a calculated sRGB luminance contrast of 5.27 to 1,
up from 3.63 to 1. These ratios use the solid foreground and background
colors. Antialiased edge pixels have intermediate colors. The selected
card still has a separate focus marker. The prompt now uses bright
lettering, and the introductory cards say where to find actions and how
to use Run.

## Physical verification

The first Workshop run used Akashic `bbc38a9f7` and MegaPad `01d4e16b6`.
Both final journeys used Akashic `54aea3c87`, MegaPad `7b50b0138`,
Fantasy Engine `b29c8861` and LM1 `440c1b3b0`. The Fantasy Engine command
built the shipping configurations for the journey. The native simulator
drove the X11 viewer with the default reference appearance.

Workshop passed 58 milestones with 57 scripted inputs. Its driver checks
the user filesystem without a list of expected paths. A separate read
with `debugfs` 1.47.4 matched the 57 bytes of `/workshop/pad-task.f`
including the final newline. The compiled `/workshop/pad-task.ft` held
138 bytes beginning with `MFTOKEN1`.

The standard Desktop passed 55 milestones with 57 scripted inputs at
280 columns by 84 rows and an 18-pixel font. The File Explorer
confirmation kept Delete and Cancel distinct, dimmed the file pane
and left the other tiles visible. Its journey verified both expected
files on the user volume.

Both supervisors returned zero. The initial and final CELL snapshots
were ready at display offers 1 and 117. Both journeys stayed rich after
the first retained frame. Neither received manual input. Both user
volumes passed `e2fsck` after journal replay. The results apply to
these configurations and sizes in the simulator. They do not qualify
physical terminals or other window sizes.

## Automated checks

Targeted run `20261230-092153.607-f77a` selected 44 units. It ran 15
and all passed. The other 29 matched recorded passes on the same inputs.
The run used Akashic `bbc38a9f+changes`, MegaPad `01d4e16b+changes`,
Fantasy Engine `b29c8861` and LM1 `440c1b3b`. The two working trees
held the revised first-use instructions and the selection colors
tested in the final journeys.

The new tests cover the button's clean label and CELL brackets, disabled
and hidden actions, focus, relabeling, storage refusal, dialog coexistence,
target lookup and stale identities. The viewer tests exercise hover,
press, focus, link contrast and row hit rectangles. A Workshop test rejects
a painted `[ Run ]`, a disabled or inactive button, the wrong tile, a short
slot and a Run button missing its default role.

The matching passes below all used LM1 `440c1b3b`. Fantasy Engine was
`1269ee90` for the first two runs and `b29c8861` for the rest.

| Matching units | Recorded run | Akashic | MegaPad |
| --- | --- | --- | --- |
| Forth chrome | `20261230-083603.601-6a26` | `b3e1bda8+changes` | `807f4d97+changes` |
| Semantic view | `20261230-083722.470-7163` | `a99f8850` | `c8d1b809` |
| Dialog model | `20261230-090318.998-bdfd` | `007ee5db+changes` | `c8d1b809` |
| Hybrid adapter | `20261230-090551.721-c624` | `007ee5db+changes` | `c8d1b809` |
| Simulator exception helper | `20261230-090807.092-ce0a` | `007ee5db+changes` | `c8d1b809+changes` |
| Control event input | `20261230-091148.339-d75f` | `007ee5db+changes` | `64525b28+changes` |
| Producer growth, field, dialog, status, adapter storage, dialog snapshot, root facts, chrome, hybrid producer and two structural checks | `20261230-091534.445-e2a6` | `007ee5db+changes` | `64525b28+changes` |
| Shell dialog region, projection reuse, dialog element and shell hosting | `20261230-091747.888-ea2c` | `007ee5db+changes` | `01d4e16b` |
| Menu damage, raster damage, semantic scene, dialog model and dialog wire | `20261230-091858.557-ee95` | `bbc38a9f` | `01d4e16b` |
| Control, retained architecture and menu snapshot | `20261230-092122.548-f5b3` | `bbc38a9f+changes` | `01d4e16b+changes` |

Each entry refers to the named passing units. The last run also exposed
a sampling mistake in the new link-color test. The test font puts its
single pixel at the start of the slot. The corrected test sampled that
pixel and the underline in the targeted run.

## Local Workshop screenshots

These full-size PNGs are kept next to this note in the checked workspace.
Git excludes screenshots. The display offer identifies the frame in
the final Workshop journey.

| Offer | Screenshot | SHA-256 |
| --- | --- | --- |
| 7 | `control-buttons-pad-20261230.png` | `1ca87b785f74be63ccf8cd1f37b32b162bf321f9933aea6bfe0b930c160615eb` |
| 13 | `control-buttons-answer-20261230.png` | `954b4ba7deba2089a0a80a293d78a66ce2bc9ca1aeae201783ca76897369b5d2` |
| 19 | `control-buttons-menu-20261230.png` | `29473c16a58079e1b623586d489aeb4f5bc3007f389d0b75036a562f2d29e584` |
| 55 | `control-buttons-file-20261230.png` | `6918572f3de8d430e5b5b0645de92bee016e43fc073e14355b4481e8467cb239` |
| 63 | `control-buttons-task-20261230.png` | `3670ea541c722c9c99f3ea42b4af0f5b45bfd9f8f9dc67dfe5b637262f78c71d` |
| 93 | `control-buttons-operations-20261230.png` | `b061938ba27df448ac2bf5abcc47a428f8526d948a00672ab5235e90b3c4fca8` |
