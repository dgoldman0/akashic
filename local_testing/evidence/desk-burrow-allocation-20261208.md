<!-- SPDX-FileCopyrightText: 2026 Daniel Goldman -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Memory the burrow journey does not give back: what the 8,448 bytes are

Date: 2026-12-08. Akashic agent-desk at 7743ba567, MegaPad e7c491cc, the
native simulator through Checkpoint 4's product journey
(`test_desk_library_burrow.py --product`), with its checked-in step
ceilings and wall-clock guard.

## Question

Checkpoint 4's journey runs all eight Agent calls, both Streams views and
both Library views, and Desk closes; its last check then finds the memory
available 8,448 bytes short of what it was before the composition
(`_C4-POST-RUN-CHECKS`, `_C4-AVAILABLE` against `_C4-AVAILABLE-BASELINE`).
The same shortfall shows on 950dfb5b7, before this branch. The question
was which blocks those are, which code keeps them, and why.

## Probes

Debug copies only, not part of the suite. A first finder walked the heap
after Desk returned and printed the first bytes of each block that had
been free at the baseline and was not free then: six blocks, spanning 144,
80, 4,112, 2,496, 752 and 864 bytes. A second copy of KDOS stored each
block's allocation serial and caller chain in a 56-byte prefix and dumped
the live blocks of those spans at each tool result; it named the callers
of the first two and of the 4,112-byte block, but its cost, on a host
running other work at 6.0 to 6.6 million guest steps a second, took the
journey past its 600-second guard before Desk closed.

The probe that answered keeps KDOS's 8-byte prefix. Its `ALLOCATE` logs,
once the fixture has taken its baseline, each block whose span is one of
the missing ones, with its serial and the thirteen return addresses above
`ALLOCATE`'s, and its `FREE` clears a logged block's entry; after Desk
returns, the fixture prints every logged block still allocated, its
callers by dictionary name, its first bytes, and, for a 4 KiB block, the
type and references of each vnode slot. It also prints the origin
place's VFS counters (open files, vnodes, dentries, cache bytes) at the
baseline and at the end. Two runs reached Desk's return inside the
guard, with 4.19 and 4.22 billion guest steps in 590 and 598 of its 600
seconds; a third, at 6.3 million steps a second, ran out of it at the
Library view after the eighth call. The journey alone needs most of its
guard on this host while other work runs.

## The six blocks

| Bytes | What holds them | Allocated by | Kept because |
|---|---|---|---|
| 144 | Desk's built-ins table (`_DESK-BUILTINS`): three rows of descriptor and flags 0x17 | `DESK-QUEUE-LAUNCH`, which the fixture calls after its baseline | Desk keeps its built-ins for a later `DESK-RUN` in the same boot |
| 80 | Desk's startup queue (`_DESK-PENDING`): three descriptors | `DESK-QUEUE-LAUNCH`, the same | `DESK-INIT-CB` empties the queue and keeps its room for the next boot's queue, so that a Desk run measured from after the composition gives back what it took (d0c3c4622) |
| 4,112 | a vnode page of the boot volume's entry cache | `_VFS-INODE-ALLOC` growing the vnode slab, for the marker file a checked replacement creates (`_VREPL-WRITE-MARKER`) during Desk's init | the cache keeps entries for the files the run wrote |
| 2,496 | the scalar map of the text cursor every list counts wrapping fields through (`_LST-TLN`) | `_TLN-MAP-FIT?` from `TLINES-COUNT` in `_LST-FIELD-ROWS` | module scratch, never freed |
| 752 | the Agent review's room for exact values shown with U+00B7 for spaces (`_AGRV-SB-A`), last grown for a `streams.burrow` operand | `_AGRV-SB-FIT?` from `_AGRV-SHOWN`, in `_AG-REVIEW-ASK` | module scratch, kept between reviews and after the Agent closes |
| 864 | the style map every list draws through (`_LST-SM-A`): bytes 5 and 7, the field meanings of a Streams card | `_LST-STYLE-FIELD` from `_LST-DRAW-CARD` | module scratch, kept after the last list goes |

The boot volume's counters show what the 4,112 bytes hold: 18 cached
entries and no open file at the baseline, 42 cached entries and no open
file after Desk returns, and the cache's bytes from 28,672 to 32,768. All
21 slots of the new vnode page hold a file or directory with one dentry
reference and no open reference. A vnode page holds 21 vnodes, so the 24
entries the run left cached took one more page.

## What changed

Three of the blocks are product code keeping memory after the work that
needed it ended, and now give it back:

- The Agent's review frees its room for the shown copies once the
  review's dialog has its own copies (`_AGRV-SB-RELEASE` at the end of
  `_AG-REVIEW-ASK`); the room serves only while the dialog's paragraphs
  are built.
- `LST-FREE` gives back the room every list's draw shares, the style map
  and the text cursor's buffers; the next draw of any list takes what it
  needs again. `DLG-FREE` and `DOCV-FREE` do the same for the text cursors
  that dialogs and document views share, which this journey did not leave
  holding memory but which keep it the same way.

With the change, the same probe on the journey finds the memory 4,336
bytes short after Desk returns (4.28 billion guest steps in 534 seconds),
and of the logged spans only the vnode page is still allocated.

The other three are state kept for the boot, 4,336 bytes in all. The
built-ins table and the startup queue's room are composition, which the
fixture makes after its baseline, while `test_desk_recovery.py` composes
the queue before its own baseline for this reason. Freeing the queue's
room in `DESK-INIT-CB` makes that test find 80 bytes more free after Desk
returns than at its baseline (run 20261208-225050.718-f2a6, which ran
with that change), so the room stays. The vnode page is the
boot volume's cache holding entries for files the run wrote. The witness
now leaves them out (next section). `desk.f`'s description of the startup
table now says that it keeps its room, as the code always did.

## How the witness counts the boot's state

The fixture now composes the boot's state before its baseline, as
`test_desk_recovery.py` does: it queues the three launches, so Desk's
built-ins table and the startup queue's room exist when the baseline is
taken, beside the machine's trust. The boot volume's entry cache is the
one holder whose growth the run causes and the boot keeps: the fixture
notes the origin place's VFS at its baseline and, at the end, adds back
the heap spans that cache holds beyond what it held then, summed over its
dentry and vnode pages, its name chunks, and both indexes' directories and
segments. Each block's span is the total `ALLOCATE` keeps in the cell
before it, rounded to the heap's 16-byte spans; `VFS-CACHE-BYTES` alone
would count 4,096 bytes for a page whose block spans 4,112.

With that, both journeys pass their final witness: Checkpoint 4 in 558.5
seconds and the capstone in 698.5 seconds, each with a peak of about 350
MiB (test run 20261209-061002.807-6683, Akashic 223107a17).
