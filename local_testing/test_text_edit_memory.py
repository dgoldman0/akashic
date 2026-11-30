#!/usr/bin/env python3
"""Text buffers bounded only by memory (gap-buf.f, undo.f, textarea.f).

A gap buffer once took its room from a caller's arena and aborted when the
arena ran out, and Pad gave each document 64 KiB of a 2 MiB arena.  Here a
buffer grows on the heap past 64 KiB, by inserts and by a whole text; an
insert, a replacement or a line index memory cannot hold is refused with
nothing changed; GB-ROOM takes a replacement's room ahead of it; and a
freed buffer gives back all it took.  The undo history refuses a record
memory cannot hold and keeps its stacks, a refused undo leaves the text
and the cursor as they were, and typing within a record's room takes no
memory.  A text area refuses a keystroke whose text or record memory
cannot hold, tells its refusal callback and not its change callback, and
takes the same keystroke once memory returns.  A selection's copy, once cut
at 1,024 bytes, comes back whole, or not at all when memory cannot hold it.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth


PRELUDE = r"""
: N.  ( n -- ) . ;
VARIABLE HOGS  VARIABLE GB  VARIABLE UD  VARIABLE BIG  VARIABLE XF  VARIABLE X0
CREATE SRC 512 ALLOT
\ Takes every block memory has, as a chain through each block's first cell.
: HOG  ( -- )
    0 HOGS !
    65536 BEGIN DUP 16 >= WHILE
        DUP ALLOCATE IF DROP 2/ ELSE HOGS @ OVER ! HOGS ! THEN
    REPEAT DROP ;
: UNHOG  ( -- ) BEGIN HOGS @ ?DUP WHILE DUP @ HOGS ! FREE REPEAT ;
\ The bytes extended memory has free, in its free list and its tail.
: XAVAIL  ( -- u )
    0 XF ! XMEM-FL @ BEGIN DUP WHILE DUP @ XF +! 8 + @ REPEAT DROP
    XMEM-FREE XF @ + ;
\ U bytes of text at A: lines of 63 letters, each ended by a newline.
: TEXT  ( a u -- )
    0 ?DO
        I 64 MOD 63 = IF 10 ELSE I 26 MOD 97 + THEN OVER I + C!
    LOOP DROP ;
\ U newlines at A.
: NLS  ( a u -- ) 10 FILL ;
\ Whether the buffer holds exactly the U bytes at A.
: SAME?  ( a u -- flag )
    DUP GB @ GB-LEN <> IF 2DROP 0 EXIT THEN
    DUP 1 MAX ALLOCATE DROP >R
    R@ GB @ GB-FLATTEN DROP
    R@ OVER COMPARE 0=  R> FREE ;
: BIG-TEXT  ( u -- ) DUP ALLOCATE DROP DUP BIG ! SWAP TEXT ;
: BIG-FREE  ( -- ) BIG @ FREE 0 BIG ! ;
\ Inserts N chunks of the big text, U bytes each, at the cursor.
: CHUNKS  ( n u -- refused )
    0 ROT 0 ?DO
        BIG @ I 3 PICK * + 2 PICK GB @ GB-INS GB-REFUSED? OR
    LOOP NIP ;

\ A text area over a gap buffer and its history.
VARIABLE W  VARIABLE CHANGES  VARIABLE REFUSALS
CREATE FLAT 1 ALLOT  CREATE EV 24 ALLOT
: ON-CHANGE  ( w -- ) DROP 1 CHANGES +! ;
: ON-REFUSE  ( w -- ) DROP 1 REFUSALS +! ;
: CHAR-KEY  ( cp -- )
    KEY-T-CHAR EV ! EV 8 + ! 0 EV 16 + ! EV W @ WDG-HANDLE DROP ;
: SPECIAL  ( code -- )
    KEY-T-SPECIAL EV ! EV 8 + ! 0 EV 16 + ! EV W @ WDG-HANDLE DROP ;
: TYPE-RUN  ( n -- ) 0 ?DO I 97 + CHAR-KEY LOOP ;
: AREA.  ( -- )
    W @ TXTA-LENGTH N. W @ TXTA-REFUSED? N. CHANGES @ N. REFUSALS @ N. ;
"""

SUITE = NativeForth(
    ("text/gap-buf.f", "text/undo.f", "tui/widgets/textarea.f"),
    prelude=tuple(PRELUDE.strip().splitlines()),
    external_size=8 << 20,
)


@pytest.fixture()
def forth():
    return SUITE.shared()


def run(forth, lines: list[str]) -> list[str]:
    output = forth.run(lines, 4_000_000_000).decode("latin-1")
    assert "??" not in output, output[-2000:]
    return output.split()


def text(size: int) -> bytes:
    return bytes(10 if i % 64 == 63 else 97 + i % 26 for i in range(size))


def lines_of(size: int) -> str:
    return str(text(size).count(b"\n") + 1)


def test_a_buffer_grows_past_the_old_bound(forth):
    # 300,000 bytes go in as a hundred inserts into a 16-byte buffer.
    assert run(forth, [
        "XAVAIL X0 ! 16 GB-NEW N. GB ! 300000 BIG-TEXT",
        "100 3000 CHUNKS N. BIG @ 300000 SAME? N. GB @ GB-LINES N.",
        "299999 GB @ GB-POS-LINE-COL DROP N. BIG-FREE",
    ]) == ["0", "0", "-1", lines_of(300_000), str(299_999 // 64)]
    # A whole text of 500,000 bytes replaces it, and the buffer gives back
    # all it took when freed.
    assert run(forth, [
        "500000 BIG-TEXT BIG @ 500000 GB @ GB-SET GB-REFUSED? N.",
        "BIG @ 500000 SAME? N. GB @ GB-LINES N. BIG-FREE",
        "GB @ GB-FREE XAVAIL X0 @ = N.",
    ]) == ["0", "-1", lines_of(500_000), "-1"]


def test_an_edit_memory_cannot_hold_changes_nothing(forth):
    # A full 16-byte buffer cannot grow while memory is taken.
    assert run(forth, [
        "16 GB-NEW DROP GB ! SRC 16 TEXT SRC 16 GB @ GB-INS 5 GB @ GB-MOVE!",
        "HOG SRC 8 GB @ GB-INS GB-REFUSED? UNHOG N.",
        "SRC 16 SAME? N. GB @ GB-CURSOR N. GB @ _GB-O-CAP + @ N.",
        # Once memory returns, the same insert goes in.
        "SRC 8 GB @ GB-INS GB-REFUSED? N. GB @ GB-LEN N. GB @ GB-FREE",
    ]) == ["-1", "-1", "5", "16", "0", "24"]
    # 300 newlines need a larger line index, which memory cannot give; the
    # text has room, so only the index refuses.
    assert run(forth, [
        "4096 GB-NEW DROP GB ! SRC 300 NLS",
        "HOG SRC 300 GB @ GB-INS GB-REFUSED? UNHOG N.",
        "GB @ GB-LEN N. GB @ GB-LINES N.",
        "SRC 300 GB @ GB-INS GB-REFUSED? N. GB @ GB-LINES N. GB @ GB-FREE",
    ]) == ["-1", "0", "1", "0", "301"]


def test_a_replacement_takes_its_room_ahead(forth):
    assert run(forth, [
        "16 GB-NEW DROP GB ! SRC 16 TEXT SRC 16 GB @ GB-SET 5000 BIG-TEXT",
        "HOG BIG @ 5000 GB @ GB-SET GB-REFUSED? UNHOG N. SRC 16 SAME? N.",
        # GB-ROOM keeps the text and makes the same replacement certain.
        "BIG @ 5000 GB @ GB-ROOM N. SRC 16 SAME? N.",
        "HOG BIG @ 5000 GB @ GB-SET GB-REFUSED? UNHOG N.",
        "BIG @ 5000 SAME? N. GB @ GB-LINES N. BIG-FREE GB @ GB-FREE",
    ]) == ["-1", "-1", "-1", "-1", "0", "-1", lines_of(5000)]


def test_the_history_refuses_a_record_and_keeps_its_stacks(forth):
    assert run(forth, [
        "16 GB-NEW DROP GB ! UNDO-NEW N. UD ! SRC 16 TEXT",
        "UNDO-T-INS 0 SRC 4 UD @ UNDO-PUSH N. SRC 4 GB @ GB-INS",
        "GB @ UD @ UNDO-UNDO N. GB @ GB-LEN N. UD @ UNDO-CAN-REDO? N.",
        # After an undo a new edit starts a record, which memory cannot hold.
        "HOG UNDO-T-INS 0 SRC 4 UD @ UNDO-PUSH UNHOG N.",
        "UD @ UNDO-CAN-UNDO? N. UD @ UNDO-CAN-REDO? N.",
    ]) == ["0", "-1", "-1", "0", "-1", "0", "0", "-1"]
    # Typing that continues a record within its room takes no memory.
    assert run(forth, [
        "UNDO-T-INS 0 SRC 1 UD @ UNDO-PUSH N.",
        "HOG UNDO-T-INS 1 SRC 1+ 1 UD @ UNDO-PUSH UNHOG N.",
        "UD @ UNDO-CAN-REDO? N. UD @ UNDO-FREE GB @ GB-FREE",
    ]) == ["-1", "-1", "0"]


def test_a_refused_undo_leaves_text_and_cursor(forth):
    # Delete 8 bytes of a full buffer with their record, fill the gap they
    # left without one, and the undo must grow the buffer to restore them.
    assert run(forth, [
        "16 GB-NEW DROP GB ! UNDO-NEW DROP UD ! SRC 16 TEXT",
        "SRC 16 GB @ GB-INS 0 GB @ GB-MOVE!",
        "UNDO-T-DEL 0 SRC 8 UD @ UNDO-PUSH N. 8 GB @ GB-DEL 2DROP",
        "SRC 8 GB @ GB-INS 3 GB @ GB-MOVE!",
        "HOG GB @ UD @ UNDO-UNDO UNHOG N.",
        "GB @ GB-LEN N. GB @ GB-CURSOR N. UD @ UNDO-CAN-UNDO? N.",
        "GB @ UD @ UNDO-UNDO N. GB @ GB-LEN N. UD @ UNDO-CAN-REDO? N.",
        "UD @ UNDO-FREE GB @ GB-FREE",
    ]) == ["-1", "0", "16", "3", "-1", "-1", "24", "-1"]


def test_a_text_area_refuses_a_keystroke_memory_cannot_hold(forth):
    assert run(forth, [
        "20 6 SCR-NEW SCR-USE 0 0 4 18 RGN-NEW FLAT 1 TXTA-NEW W !",
        "16 GB-NEW DROP GB ! UNDO-NEW DROP UD !",
        "GB @ W @ TXTA-BIND-GB UD @ W @ TXTA-BIND-UNDO W @ WDG-FOCUS-SET",
        "' ON-CHANGE W @ TXTA-ON-CHANGE ' ON-REFUSE W @ TXTA-ON-REFUSE",
        "0 CHANGES ! 0 REFUSALS ! 16 TYPE-RUN AREA.",
    ]) == ["16", "0", "16", "0"]
    # The buffer is full: a letter needs it to grow.
    assert run(forth, [
        "HOG 113 CHAR-KEY UNHOG AREA. W @ TXTA-CURSOR@ N.",
        "113 CHAR-KEY AREA.",
    ]) == ["16", "-1", "16", "1", "16", "17", "0", "17", "1"]
    # A newline starts a record of its own, which memory cannot hold; the
    # text had room, and the newline is taken out again.
    assert run(forth, [
        "HOG KEY-ENTER SPECIAL UNHOG AREA. W @ TXTA-CURSOR@ N. GB @ GB-LINES N.",
        # A backspace after typing starts a record too.
        "HOG KEY-BACKSPACE SPECIAL UNHOG AREA.",
        "KEY-BACKSPACE SPECIAL AREA.",
    ]) == ["17", "-1", "17", "2", "17", "1",
           "17", "-1", "17", "3",
           "16", "0", "18", "3"]


def test_a_selection_copies_whole(forth):
    # 5,000 bytes, past the 1,024 a selection's copy once held.
    assert run(forth, [
        "20 6 SCR-NEW SCR-USE 0 0 4 18 RGN-NEW FLAT 1 TXTA-NEW W !",
        "16 GB-NEW DROP GB ! GB @ W @ TXTA-BIND-GB",
        "5000 BIG-TEXT BIG @ 5000 W @ TXTA-SET-TEXT 0 5000 W @ TXTA-SELECT",
        "W @ TXTA-GET-SEL DUP N. BIG @ 5000 COMPARE N. BIG-FREE",
    ]) == ["5000", "0"]
    # A larger selection whose copy memory cannot hold gives nothing.
    assert run(forth, [
        "20000 BIG-TEXT BIG @ 20000 W @ TXTA-SET-TEXT 0 20000 W @ TXTA-SELECT",
        "HOG W @ TXTA-GET-SEL UNHOG N. N.",
        "W @ TXTA-GET-SEL DUP N. BIG @ 20000 COMPARE N. BIG-FREE",
    ]) == ["0", "0", "20000", "0"]
