<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# A document's buttons and dialog

`akashic/tui/uidl-dialog-snapshot.f` captures the visible, labeled actions
of the current UIDL document in element order. Each occupies its own
rectangle and contributes one [button record](dialog-model.md). The
record carries the clean label, enabled state, keyboard focus and default
role. A key binding with no label takes no space. Hidden actions and
actions outside the screen contribute no records.

The document may also show one [dialog widget](widgets/dialog.md) or a
`<dialog>` element. Its model follows the actions. The widget takes
precedence and supplies the layout from its last paint.

A dialog element is the document's own paint ([UIDL-TUI](uidl-tui.md#dialog-management)).
Its model is written as it paints: the title on the top edge two cells in,
its leading labels as the message, one line each on the rows under the top
edge inside the frame, and no buttons. Its revision is
`UTUI-DIALOG-REVISION`, which grows whenever a dialog is laid out or its
title or one of its labels is set. It is captured only when it is the one
dialog element shown, lies wholly on the screen with room for its frame
and title, its message lines are clean, start-aligned single-row labels,
and each of its later visible children is a mounted widget: its contents,
roots of their own that the descriptor counts. Anything else it held would
be painted text beneath it, so it stays painted text.

```forth
UDLSN-CAPTURE ( descriptors-a descriptors-u native-a native-u -- n used status )
UDLSN-FROZEN-VALIDATE ( descriptors-a descriptors-u native-a native-u -- status )
UDLSN-STORAGE-DISJOINT? ( address bytes -- flag )
```

Statuses are `UDLSN-S-OK=0`, `UDLSN-S-CAPACITY=1`, `UDLSN-S-UNAVAILABLE=2`
and `UDLSN-S-INVALID=3`. A dialog that has yet to paint, falls partly off
screen or lacks a complete description stays painted text. Other actions
remain eligible. CAPACITY means a bank too short for the entries. INVALID
covers malformed or aliased banks. A refused capture reports no bytes used,
and the caller publishes none of what it may have written.

The descriptor is 80 bytes of native cells:

| Offset | Field |
|---:|---|
| 0 | Source kind, `UDLSN-SOURCE-OVERLAY = 3` for a dialog widget, `UDLSN-SOURCE-ELEMENT = 4` for a dialog element, `UDLSN-SOURCE-ACTION = 5` for an action |
| 8 | A dialog widget's instance or a UIDL element's index plus one |
| 16 | Byte offset from the start of this document's native bank |
| 24 | Root row on the screen |
| 32 | Root column |
| 40 | Root height |
| 48 | Root width |
| 56 | Native entry bytes |
| 64 | Action depth or dialog content depth. Widget buttons paint at 255 and their dialog lies one level below |
| 72 | Number of independently captured children, zero for actions and dialog widgets |

Caller banks are aligned, disjoint from each other, from module scratch,
from the model's scratch and from UIDL authority; the widget checks that
the native bank lies apart from the dialog and its region.

Frozen validation walks the two banks together. The action keys must
increase strictly. The slot of each standalone button starts at its own
origin and matches the descriptor's size. A dialog must come last and
match its descriptor's identity and size. Offsets must be contiguous and
the last record must end exactly at the declared extent. Both banks may
be empty.

`local_testing/test_uidl_dialog_snapshot.py` captures a painted dialog,
refuses short, empty and aliased banks, leaves a cramped dialog to CELL,
refuses frozen slices their descriptor does not name, and checks that the
document's overlay is the painted dialog.
