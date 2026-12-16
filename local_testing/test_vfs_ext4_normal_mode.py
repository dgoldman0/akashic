#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""ext4's normal mode: callbacks fold into an open transaction that a sync
commits.

A mount starts in safe mode, where every mutating callback commits its
transaction before it returns.  Its owner may switch it to normal mode at
any time, and back.  In normal mode each callback stages and proves its own
transaction as before, then folds it into the mount's open transaction: its
data goes home without a flush and its metadata images and revokes join the
open transaction's.  FSYNC and SYNCFS commit the open transaction as one
JBD2 transaction and leave it in the journal, as Linux's fsync and syncfs
commit the running transaction; EXT4-CHECKPOINT commits it and writes the
journal home.  The instance then keeps VFS-CAP-ATOMIC-MUTATIONS and leaves
VFS-CAP-DURABLE-MUTATIONS out.  Safe mode also runs the checks that can
only find a bug, a device handing back other bytes than it was given, or
another writer, such as a checkpoint's reread of every home it wrote; one
that finds corruption latches safe mode for the rest of the session with
its reason, which a medium that misreads one block shows.

The cases run on the 64 MiB fixture volume through test_vfs_replace_ext4.py's
machine, which records every block a run writes, with a writer arena four
times the least, so the open transaction holds several callbacks.  They
judge each result by what the driver serves, by the flushes each step
takes, and by the pinned e2fsck and debugfs, which replay the journal into
a copy where it holds transactions.  The power-cut case rebuilds the medium
as it stood after a chosen write and mounts it in a fresh machine, which
replays every committed transaction the journal holds.

A judged cut costs a mount with its replay and the host checks, 3 to 6
seconds.  An ordinary run cuts on either side of every write of a journal
block header and after every fourth write;
AKASHIC_JOURNAL_LOG_CUT_STRIDE=1 in the environment cuts after every write.
"""

from __future__ import annotations

import gc
import subprocess
from pathlib import Path

import pytest

import test_vfs_ext4 as ext4
import test_vfs_ext4_journal_log as jl
import test_vfs_replace_ext4 as rx
from test_vfs_ext4 import (  # noqa: F401  (pytest fixtures)
    canonical_images,
    jbd2_toolchain,
)
from test_vfs_replace_ext4 import document_volume  # noqa: F401

_BLOCK = 1024
SEEDS = jl.SEEDS

# Words each case defines on its machine beside the journal log's, one line
# each.  NM-MODE prints the mode's ior, why it is latched and the mode;
# NM-OPEN the open transaction's active images and revokes and the
# transactions the journal keeps; NM-CAPS whether the instance claims
# durable and atomic mutations; NM-IHOME the inode-table block that holds
# /log.txt's inode.
_WORDS = (
    "VARIABLE NM-FD",
    ': NM-MODE SVT-V @ EXT4-SAFE-MODE? ." [mode " . . . ." ]" ;',
    ': NM-SAFE SVT-V @ EXT4-SET-SAFE-MODE? ." [safe " . ." ]" ;',
    ': NM-LATCH SVT-V @ _EXT4-LATCH-SAFE ." [latch " . ." ]" ;',
    ': NM-LEAVE SVT-V @ EXT4-LEAVE-SAFE-LATCH? ." [leave " . ." ]" ;',
    ': NM-BUSY VFS-E-BUSY ." [busy " . ." ]" ;',
    ': NM-CORRUPT VFS-E-CORRUPT ." [corrupt " . ." ]" ;',
    (
        ': NM-IHOME S" /log.txt" SVT-V @ VFS-RESOLVE IN.BID @ '
        'SVT-V @ _EXT4-CTX _EXT4-LOAD-INODE ." [ihome " . '
        '_EXT4-IR-BLOCK @ . ." ]" ;'
    ),
    (
        ': NM-WHY 0 EXT4-SAFE-WHY$ NIP EXT4-WHY-STATE 1+ 1 DO '
        'I EXT4-SAFE-WHY$ NIP 0<> AND LOOP ." [why " 0<> . ." ]" ;'
    ),
    (
        ": NM-OPEN SVT-V @ _EXT4-CTX _EXT4-C.J.WRITER + @ "
        '." [open " DUP _EXT4-JWR.OOV-ACTIVE + @ . '
        "DUP _EXT4-JWR.ORV-ACTIVE + @ . _EXT4-JWR.LOG-TX + @ . "
        '." ]" ;'
    ),
    (
        ': NM-CAPS SVT-V @ VFS-CAPS@ ." [caps " '
        "DUP VFS-CAP-DURABLE-MUTATIONS AND 0<> . "
        'VFS-CAP-ATOMIC-MUTATIONS AND 0<> . ." ]" ;'
    ),
    ': NM-FSYNC JL-FD @ VFS-FSYNC ." [fsync " . ." ]" ;',
    ': NM-TRUNC JL-FD @ VFS-TRUNCATE ." [trunc " . ." ]" ;',
    ': NM-MK2 S" new.txt" SVT-V @ VFS-MKFILE? ." [mk2 " . DROP ." ]" ;',
    (
        ': NM-OPEN2 S" /new.txt" SVT-V @ VFS-OPEN DUP NM-FD ! '
        '." [open2 " 0<> . ." ]" ;'
    ),
    (
        ": NM-APPEND2 DUP >R SVT-FILL NM-FD @ VFS-SIZE NM-FD @ VFS-SEEK "
        'SVT-DATA R> NM-FD @ VFS-WRITE? ." [append2 " . . ." ]" ;'
    ),
    ': NM-CLOSE2 NM-FD @ VFS-CLOSE ." [close2 ]" ;',
)


@pytest.fixture(autouse=True)
def _collect_machines():
    """Free each test's machines before the next test builds its own."""
    yield
    gc.collect()


def _machine(volume: bytes, *, normal: bool = True) -> rx.Machine:
    """A machine on VOLUME whose writer keeps several transactions, put in
    normal mode unless NORMAL is false."""
    machine = jl._machine(volume)
    for word in _WORDS:
        machine.line(word)
    if normal:
        assert machine.one("0 NM-SAFE", "safe") == ["0"]
    return machine


def _open(machine: rx.Machine) -> list[int]:
    return [int(value) for value in machine.one("NM-OPEN", "open")]


def _append(machine: rx.Machine, seed: int) -> None:
    assert machine.one(f"{seed} {_BLOCK} JL-APPEND", "append") == [
        "0", str(_BLOCK)
    ]


def _replayed(media, folder: Path, toolchain: dict[str, object]) -> Path:
    """MEDIA as the next mount sees it: the journal replayed into an image
    the pinned e2fsck then finds clean."""
    cut = folder / "left.img"
    replayed = folder / "replayed.img"
    replayed.unlink(missing_ok=True)
    ext4._write_sparse_bytes(cut, media)
    try:
        ext4._recover_with_e2fsck(cut, replayed, toolchain)
    finally:
        cut.unlink(missing_ok=True)
    return replayed


def _host_blocks(
    media, folder: Path, toolchain: dict[str, object], path: str
) -> list[int]:
    """The blocks the file at PATH maps once the journal is replayed."""
    image = _replayed(media, folder, toolchain)
    try:
        listed = subprocess.run(
            [str(toolchain["debugfs"]), "-R", f"blocks {path}", str(image)],
            env=toolchain["env"], capture_output=True, text=True, check=False,
        )
        assert listed.returncode == 0, listed.stdout + listed.stderr
        return [int(word) for word in listed.stdout.split()]
    finally:
        image.unlink(missing_ok=True)


def _host_log_replayed(
    media, folder: Path, toolchain: dict[str, object]
) -> bytes | None:
    image = _replayed(media, folder, toolchain)
    try:
        return jl._host_file(image, toolchain)
    finally:
        image.unlink(missing_ok=True)


def test_a_mount_starts_safe_and_normal_mode_defers_durability(
    document_volume: bytes,
) -> None:
    machine = _machine(document_volume, normal=False)
    try:
        assert machine.one("NM-MODE", "mode") == ["0", "0", "0"]
        assert machine.one("NM-CAPS", "caps") == ["-1", "-1"]
        assert machine.one("0 NM-SAFE", "safe") == ["0"]
        assert machine.one("NM-MODE", "mode") == ["0", "0", "1"]
        assert machine.one("NM-CAPS", "caps") == ["0", "-1"]
        assert machine.one("SVT-DOWN", "down") == ["0"]
    finally:
        machine.close()


def test_callbacks_fold_until_a_sync_commits_them_as_one(
    document_volume: bytes,
    jbd2_toolchain: dict[str, object],
    tmp_path: Path,
) -> None:
    machine = _machine(document_volume)
    try:
        assert machine.one("JL-MK", "mk") == ["0"]
        assert machine.one("JL-OPEN", "open") == ["-1"]
        opened = _open(machine)
        assert opened[0] > 0 and opened[2] == 0, opened
        flushes = machine.flushes
        for seed in SEEDS[:3]:
            _append(machine, seed)
        # Folding writes data home without a flush and commits nothing.
        assert machine.flushes == flushes
        assert _open(machine)[2] == 0
        # Every read serves the open transaction's state.
        assert machine.one('S" /log.txt" SVT-FILE', "file") == (
            rx._file_record(jl._content(3))
        )
        # A sync commits the open transaction as one; the first after an
        # empty journal takes five flushes.
        assert machine.one("SVT-SYNC", "sync") == ["0"]
        assert machine.flushes - flushes == 5
        assert _open(machine) == [0, 0, 1]
        assert _host_log_replayed(machine.media, tmp_path, jbd2_toolchain) == (
            jl._content(3)
        )
        # An FSYNC commits the next one, appended after it: two flushes.
        _append(machine, SEEDS[3])
        flushes = machine.flushes
        assert machine.one("NM-FSYNC", "fsync") == ["0"]
        assert machine.flushes - flushes == 2
        assert _open(machine) == [0, 0, 2]
        # A sync with nothing open writes nothing.
        writes = len(machine.writes)
        assert machine.one("SVT-SYNC", "sync") == ["0"]
        assert len(machine.writes) == writes
        machine.one("JL-CLOSE", "close")
        assert machine.one("SVT-DOWN", "down") == ["0"]
        assert jl._host_log(machine.media, tmp_path, jbd2_toolchain) == (
            jl._content(4)
        )
    finally:
        machine.close()


def test_a_checkpoint_commits_the_open_transaction_and_writes_it_home(
    document_volume: bytes,
    jbd2_toolchain: dict[str, object],
    tmp_path: Path,
) -> None:
    machine = _machine(document_volume)
    try:
        assert machine.one("JL-MK", "mk") == ["0"]
        assert machine.one("JL-OPEN", "open") == ["-1"]
        for seed in SEEDS[:2]:
            _append(machine, seed)
        assert _open(machine)[2] == 0
        assert machine.one("JL-CP", "cp") == ["0"]
        assert _open(machine) == [0, 0, 0]
        # The medium alone holds the volume: the journal keeps nothing.
        assert jl._host_log(machine.media, tmp_path, jbd2_toolchain) == (
            jl._content(2)
        )
        machine.one("JL-CLOSE", "close")
        assert machine.one("SVT-DOWN", "down") == ["0"]
    finally:
        machine.close()


def _recorded_normal_run(volume: bytes) -> list[tuple[int, bytes, bytes]]:
    """Every write of: create /log.txt and two appends, a sync that commits
    them, a third append that an FSYNC commits, and a fourth that nothing
    commits."""
    machine = _machine(volume)
    try:
        first = len(machine.writes)
        assert machine.one("JL-MK", "mk") == ["0"]
        assert machine.one("JL-OPEN", "open") == ["-1"]
        for seed in SEEDS[:2]:
            _append(machine, seed)
        assert machine.one("SVT-SYNC", "sync") == ["0"]
        _append(machine, SEEDS[2])
        assert machine.one("NM-FSYNC", "fsync") == ["0"]
        _append(machine, SEEDS[3])
        machine.one("JL-CLOSE", "close")
        assert _open(machine)[2] == 2
        return machine.writes[first:]
    finally:
        machine.close()


def test_a_power_cut_leaves_what_the_last_commit_holds(
    document_volume: bytes,
    jbd2_toolchain: dict[str, object],
    tmp_path: Path,
) -> None:
    writes = _recorded_normal_run(document_volume)
    assert all(len(left) == _BLOCK for _, _, left in writes)
    medium = bytearray(document_volume)
    applied = 0
    commits = 0
    problems: list[str] = []
    for cut in jl._cut_points(writes):
        for offset, _, left in writes[applied:cut]:
            medium[offset : offset + len(left)] = left
            if rx._is_commit_block(left):
                commits += 1
        applied = cut
        # The first commit holds the file with two appends, the second a
        # third; the fourth append never commits.
        expected = None if commits == 0 else jl._content(commits + 1)
        faults: list[str] = []
        machine = rx.Machine(bytearray(medium))
        try:
            up = machine.up()
            if up != [0, 0, 0]:
                faults.append(f"mount, bind, init returned {up}")
            else:
                served = machine.one('S" /log.txt" SVT-FILE', "file")
                if served != rx._file_record(expected):
                    faults.append(
                        f"driver serves {served}, expected "
                        f"{rx._file_record(expected)}"
                    )
                down = machine.one("SVT-DOWN", "down")
                if down != ["0"]:
                    faults.append(f"unmount returned {down}")
                content = jl._host_log(machine.media, tmp_path, jbd2_toolchain)
                if content != expected:
                    faults.append(
                        f"the medium holds {rx._file_record(content)}"
                    )
        except AssertionError as error:
            faults.append(f"journey or host check: {str(error)[-600:]}")
        finally:
            machine.close()
        problems += [f"after write {cut} of {len(writes)} ({commits} "
                     f"commits): {fault}" for fault in faults]
    assert commits == 2
    assert not problems, "\n".join(problems)


def test_a_block_the_open_transaction_freed_waits_for_its_commit(
    document_volume: bytes,
    jbd2_toolchain: dict[str, object],
    tmp_path: Path,
) -> None:
    """A truncate's freed blocks stay allocated in the committed state until
    the open transaction that freed them commits, so a write folded after it
    takes other blocks: its data reaches the medium at once, and a power cut
    before the commit would give the old file its blocks back."""
    machine = _machine(document_volume)
    try:
        assert machine.one("JL-MK", "mk") == ["0"]
        assert machine.one("JL-OPEN", "open") == ["-1"]
        for seed in SEEDS[:3]:
            _append(machine, seed)
        assert machine.one("SVT-SYNC", "sync") == ["0"]
        freed = _host_blocks(machine.media, tmp_path, jbd2_toolchain, "/log.txt")
        assert len(freed) == 3
        assert machine.one("0 NM-TRUNC", "trunc") == ["0"]
        machine.one("JL-CLOSE", "close")
        assert machine.one("NM-MK2", "mk2") == ["0"]
        assert machine.one("NM-OPEN2", "open2") == ["-1"]
        for seed in SEEDS[:3]:
            assert machine.one(f"{seed} {_BLOCK} NM-APPEND2", "append2") == [
                "0", str(_BLOCK)
            ]
        assert _open(machine)[2] == 1
        assert machine.one("SVT-SYNC", "sync") == ["0"]
        taken = _host_blocks(machine.media, tmp_path, jbd2_toolchain, "/new.txt")
        assert len(taken) == 3
        assert not set(freed) & set(taken), (freed, taken)
        assert _host_log_replayed(machine.media, tmp_path, jbd2_toolchain) == b""
        machine.one("NM-CLOSE2", "close2")
        assert machine.one("SVT-DOWN", "down") == ["0"]
    finally:
        machine.close()


def test_the_mode_changes_while_the_volume_is_mounted(
    document_volume: bytes,
    jbd2_toolchain: dict[str, object],
    tmp_path: Path,
) -> None:
    machine = _machine(document_volume)
    try:
        busy = machine.one("NM-BUSY", "busy")
        assert machine.one("JL-MK", "mk") == ["0"]
        assert machine.one("JL-OPEN", "open") == ["-1"]
        _append(machine, SEEDS[0])
        assert _open(machine)[2] == 0
        # Safe mode commits the open transaction first, then every callback.
        flushes = machine.flushes
        assert machine.one("-1 NM-SAFE", "safe") == ["0"]
        assert machine.flushes - flushes == 5
        assert _open(machine) == [0, 0, 1]
        assert machine.one("NM-MODE", "mode") == ["0", "0", "0"]
        assert machine.one("NM-CAPS", "caps") == ["-1", "-1"]
        flushes = machine.flushes
        _append(machine, SEEDS[1])
        assert machine.flushes - flushes == 2
        assert _open(machine) == [0, 0, 2]
        # Normal mode again folds.
        assert machine.one("0 NM-SAFE", "safe") == ["0"]
        assert machine.one("NM-CAPS", "caps") == ["0", "-1"]
        flushes = machine.flushes
        _append(machine, SEEDS[2])
        assert machine.flushes == flushes
        assert _open(machine)[2] == 2
        # A failed check latches safe mode after committing, keeping the
        # first reason; leaving it takes the override, and the reason stays.
        assert machine.one("7 NM-LATCH", "latch") == ["0"]
        assert _open(machine) == [0, 0, 3]
        assert machine.one("9 NM-LATCH", "latch") == ["0"]
        assert machine.one("NM-MODE", "mode") == ["0", "7", "2"]
        assert machine.one("0 NM-SAFE", "safe") == busy
        assert machine.one("-1 NM-SAFE", "safe") == ["0"]
        assert machine.one("NM-MODE", "mode") == ["0", "7", "2"]
        assert machine.one("NM-LEAVE", "leave") == ["0"]
        assert machine.one("NM-MODE", "mode") == ["0", "7", "1"]
        assert machine.one("NM-CAPS", "caps") == ["0", "-1"]
        _append(machine, SEEDS[3])
        machine.one("JL-CLOSE", "close")
        # Unmount commits the open transaction and writes everything home.
        assert machine.one("SVT-DOWN", "down") == ["0"]
        assert jl._host_log(machine.media, tmp_path, jbd2_toolchain) == (
            jl._content(4)
        )
    finally:
        machine.close()


def _misread_checkpoint(volume: bytes, *, normal: bool):
    """Create /log.txt, append to it and checkpoint, on a medium that hands
    back another last byte for the inode-table block holding /log.txt's
    inode after each write of it.  The checkpoint writes that block home;
    no reload reads it.  Returns what the checkpoint answered, the mode
    record, and whether the medium holds the changed byte."""
    machine = _machine(volume, normal=normal)
    try:
        # Every latch reason, and an unknown one, has words to say it.
        assert machine.one("NM-WHY", "why") == ["-1"]
        corrupt = machine.one("NM-CORRUPT", "corrupt")
        assert machine.one("JL-MK", "mk") == ["0"]
        assert machine.one("JL-OPEN", "open") == ["-1"]
        loaded, home = machine.one("NM-IHOME", "ihome")
        assert loaded == "0"
        offset = int(home) * _BLOCK
        machine.misread_home(offset)
        _append(machine, SEEDS[0])
        answered = machine.one("JL-CP", "cp")
        mode = machine.one("NM-MODE", "mode")
        written = [left for at, _, left in machine.writes if at == offset]
        changed = bool(written) and (
            machine.media[offset + _BLOCK - 1] != written[-1][_BLOCK - 1]
        )
        return answered, corrupt, mode, changed
    finally:
        machine.close()


def test_safe_mode_reads_each_home_back_and_latches_on_a_misread(
    document_volume: bytes,
) -> None:
    """Rereading a home after the checkpoint wrote it can only find a bug or
    a device that hands back other bytes than it was given, so safe mode
    alone runs it.  In safe mode the misread faults the checkpoint and
    latches safe mode, with the read-back as its reason; normal mode never
    reads the block back, and its checkpoint completes in normal mode."""
    answered, corrupt, mode, changed = _misread_checkpoint(
        document_volume, normal=False
    )
    assert changed
    assert answered == corrupt
    assert mode == ["0", "1", "2"]
    answered, _, mode, changed = _misread_checkpoint(
        document_volume, normal=True
    )
    assert changed
    assert answered == ["0"]
    assert mode == ["0", "0", "1"]


def test_a_save_publishes_by_rename_and_syncs(
    document_volume: bytes,
    jbd2_toolchain: dict[str, object],
    tmp_path: Path,
) -> None:
    """vfs-replace publishes by one rename on a binding with atomic
    mutations, and a sync after the rename makes the save durable: a fresh
    mount of the medium the saves leave finds both, and no companion."""
    machine = _machine(document_volume)
    try:
        machine.line(f"{rx.NEW_SEED} 2048 SVT-FILL")
        assert machine.one("2048 SVT-DOC SVT-SAVE", "save") == ["0"]
        assert machine.one("2048 SVT-NEW SVT-SAVE", "save") == ["0"]
        assert _open(machine)[:2] == [0, 0]
        new = rx.pattern(rx.NEW_SEED, 2048)
        for name in ("SVT-DOC", "SVT-NEW"):
            assert machine.one(f"{name} SVT-COMPANIONS", "companions") == (
                ["0"] * 3
            )
        left = bytes(machine.media)
    finally:
        machine.close()
    fresh = rx.Machine(bytearray(left))
    try:
        assert fresh.up() == [0, 0, 0]
        for path in ("/doc.txt", "/new.txt"):
            assert fresh.one(f'S" {path}" SVT-FILE', "file") == (
                rx._file_record(new)
            )
        assert fresh.one("SVT-DOWN", "down") == ["0"]
        files = rx._host_view(fresh.media, tmp_path, jbd2_toolchain)
        assert files == {"doc.txt": new, "new.txt": new}
    finally:
        fresh.close()
