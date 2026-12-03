#!/usr/bin/env python3
"""The ext4 journal keeps committed transactions until a checkpoint.

Every mutating callback still commits its transaction before it returns.
The writer then keeps a generic transaction in the journal instead of
writing its metadata home: the next transaction is appended after the kept
one's sentinel, with its first block invalid until the rest of its body is
durable, and every read of the mount serves the newest committed image of a
home from the writer's overlay.  A checkpoint writes the overlay home once,
after proving that the log on the medium is exactly the kept one, at
EXT4-CHECKPOINT, VFS-SYNC, unmount, before an operation that may stage an
orphan-mode transaction, and when the log lacks room for another one.

The cases run on the 64 MiB fixture volume through test_vfs_replace_ext4.py's
machine, which records every block a run writes, with a writer arena four
times the least, so the log keeps several transactions.  They judge each
result by what the driver serves and by the pinned e2fsck and debugfs.  The
power-cut cases rebuild the medium as it stood after a chosen write and
mount it in a fresh machine, which replays every committed transaction the
journal holds.

A judged cut costs a mount with its replay and the host checks, 3 to 6
seconds.  An ordinary run cuts on either side of every write of a journal
block header (descriptors, revoke blocks, commits and journal supers) and
after every fourth write; AKASHIC_JOURNAL_LOG_CUT_STRIDE=1 in the
environment cuts after every write.
"""

from __future__ import annotations

import gc
import os
import subprocess
from pathlib import Path

import pytest

import test_vfs_ext4 as ext4
import test_vfs_replace_ext4 as rx
from test_vfs_ext4 import canonical_images, jbd2_toolchain  # noqa: F401
from test_vfs_replace_ext4 import document_volume  # noqa: F401

_BLOCK = 1024
_JBD2_MAGIC = b"\xc0\x3b\x39\x98"

CUT_STRIDE = int(os.environ.get("AKASHIC_JOURNAL_LOG_CUT_STRIDE", "4"))
if CUT_STRIDE < 1:
    raise RuntimeError("AKASHIC_JOURNAL_LOG_CUT_STRIDE must be 1 or more")

# The pattern seeds of the appends each case writes to /log.txt, 1 KiB each.
SEEDS = (11, 23, 37, 53)

# Words each case defines on its machine, one line each.  JL-UP mounts with
# the deferred checkpoint on, binds a 16/16/2 writer in four times its least
# arena and sets up the saves of /doc.txt and /new.txt; JL-LOG prints the transactions the writer keeps, its active
# overlay homes and the context's committed count.
_WORDS = (
    "VARIABLE JL-FD",
    (
        ": JL-ARENA 16 16 2 SVT-V @ EXT4-WRITER-WORKSPACE-BYTES? "
        "?DUP IF NIP EXIT THEN 4 * A-XMEM ARENA-NEW THROW SVT-WRITER ! 0 ;"
    ),
    (
        ": JL-BIND ['] SVT-NOW 0 SVT-V @ EXT4-BIND-WRITE-CLOCK? "
        "?DUP IF EXIT THEN JL-ARENA ?DUP IF EXIT THEN "
        "SVT-WRITER @ 16 16 2 SVT-V @ EXT4-BIND-WRITER-ARENA? ;"
    ),
    (
        ": JL-UP -1 _EXT4-DEFER-CHECKPOINT ! SVT-MOUNT "
        '?DUP IF ." [up " . ." ]" EXIT THEN JL-BIND '
        '?DUP IF ." [up " . ." ]" EXIT THEN SVT-INIT ." [up " . ." ]" ;'
    ),
    (
        ": JL-LOG SVT-V @ _EXT4-CTX DUP _EXT4-C.J.WRITER + @ "
        '." [log " DUP _EXT4-JWR.LOG-TX + @ . _EXT4-JWR.COV-ACTIVE + @ . '
        '_EXT4-C.J.COMMITTED + @ . ." ]" ;'
    ),
    ': JL-CP SVT-V @ EXT4-CHECKPOINT ." [cp " . ." ]" ;',
    (
        ': JL-MK S" log.txt" SVT-V @ VFS-MKFILE? '
        '." [mk " . DROP ." ]" ;'
    ),
    (
        ': JL-OPEN S" /log.txt" SVT-V @ VFS-OPEN DUP JL-FD ! '
        '." [open " 0<> . ." ]" ;'
    ),
    (
        ": JL-APPEND DUP >R SVT-FILL JL-FD @ VFS-SIZE JL-FD @ VFS-SEEK "
        'SVT-DATA R> JL-FD @ VFS-WRITE? ." [append " . . ." ]" ;'
    ),
    ': JL-CLOSE JL-FD @ VFS-CLOSE ." [close ]" ;',
)


@pytest.fixture(autouse=True)
def _collect_machines():
    """Free each test's machines before the next test builds its own."""
    yield
    gc.collect()


def _content(appends: int) -> bytes:
    """/log.txt after the first APPENDS appends."""
    return b"".join(rx.pattern(seed, _BLOCK) for seed in SEEDS[:appends])


def _machine(volume: bytes) -> rx.Machine:
    """A machine on VOLUME with the deferred checkpoint on and a writer
    whose log keeps several transactions."""
    machine = rx.Machine(bytearray(volume))
    for word in _WORDS:
        machine.line(word)
    assert machine.one("JL-UP", "up") == ["0"]
    return machine


def _log(machine: rx.Machine) -> list[int]:
    return [int(value) for value in machine.one("JL-LOG", "log")]


def _host_log(
    media, folder: Path, toolchain: dict[str, object]
) -> bytes | None:
    """/log.txt as the pinned debugfs reads it from MEDIA, once the pinned
    e2fsck has found the volume clean, or None when it is absent."""
    image = folder / "left.img"
    ext4._write_sparse_bytes(image, media)
    try:
        ext4._assert_e2fsck_clean(image, toolchain)
        return _host_file(image, toolchain)
    finally:
        image.unlink(missing_ok=True)


def _host_file(image: Path, toolchain: dict[str, object]) -> bytes | None:
    listed = subprocess.run(
        [str(toolchain["debugfs"]), "-R", "ls -p /", str(image)],
        env=toolchain["env"], capture_output=True, text=True, check=False,
    )
    assert listed.returncode == 0, listed.stdout + listed.stderr
    names = [row.split("/")[5] for row in listed.stdout.splitlines()
             if len(row.split("/")) >= 7]
    if "log.txt" not in names:
        return None
    return ext4._general_write_cat(image, "/log.txt", toolchain)


def _retain_bytes(overlay: int, cells: int) -> int:
    """The committed log's region for OVERLAY homes and CELLS binding
    cells, by the driver's layout: the active super and first-block images,
    the overlay's entries, half-full hash and images, and the cells."""
    slots = 2
    while slots // 2 < overlay:
        slots *= 2
    return 2 * _BLOCK + overlay * 24 + slots * 8 + overlay * _BLOCK + cells * 8


def test_least_workspace_holds_one_transaction_and_the_rest_is_the_log(
    document_volume: bytes,
) -> None:
    machine = _machine(document_volume)
    try:
        least = machine.one(
            "16 128 2 SVT-V @ EXT4-WRITER-WORKSPACE-BYTES? "
            "16 16 2 SVT-V @ EXT4-WRITER-WORKSPACE-BYTES? "
            "16 16 2 1024 _EXT4-JWR-MEASURE "
            "16 128 2 1024 _EXT4-JWR-MEASURE "
            '." [least " . . . . . . . . ." ]"', "least",
        )
        _, tables_128, _, tables_16, ior_16, least_16, ior_128, least_128 = (
            int(value) for value in least
        )
        # The least log is one transaction's overlay entries and record:
        # 16 metadata homes, and 5 + 2 x 16 + 2 binding cells.
        one = _retain_bytes(16, 39)
        assert one == 19_384
        assert (ior_16, ior_128) == (0, 0)
        assert (tables_16, tables_128) == (45_512, 164_680)
        assert (least_16, least_128) == (tables_16 + one, tables_128 + one)
        caps = machine.one(
            "SVT-V @ _EXT4-CTX _EXT4-C.J.WRITER + @ "
            "DUP _EXT4-JWR.TOTAL + @ SVT-WRITER @ A.SIZE @ "
            "2 PICK _EXT4-JWR.LOG-CAP + @ 3 PICK _EXT4-JWR.COV-CAP + @ "
            '." [caps " . . . . DROP ." ]"', "caps",
        )
        overlay, cells, arena, total = (int(value) for value in caps)
        # The writer takes its whole arena: past the least log, half of the
        # rest goes to overlay homes and half to binding cells.
        assert arena == 4 * least_16 and total == arena
        room = arena - tables_16
        expected = 16 + ((room - one) // 2) // (_BLOCK + 40)
        while _retain_bytes(expected, 39) > room:
            expected -= 1
        assert overlay == expected
        assert cells == 39 + (room - _retain_bytes(overlay, 39)) // 8
    finally:
        machine.close()


def _logged_run(machine: rx.Machine) -> None:
    """Create /log.txt and append three blocks, each kept in the log, then
    check the log is the four committed transactions it should be."""
    assert machine.one("JL-MK", "mk") == ["0"]
    assert _log(machine)[0] == 1
    assert machine.one("JL-OPEN", "open") == ["-1"]
    for kept, seed in enumerate(SEEDS[:3], start=2):
        flushes = machine.flushes
        assert machine.one(f"{seed} {_BLOCK} JL-APPEND", "append") == [
            "0", str(_BLOCK)
        ]
        # An appended transaction makes its body durable with its first
        # block invalid, then its first block and commit: two flushes.
        assert machine.flushes - flushes == 2
        log = _log(machine)
        assert log[0] == kept and log[2] == kept, log


def test_kept_transactions_serve_their_writes_until_one_checkpoint(
    document_volume: bytes,
    jbd2_toolchain: dict[str, object],
    tmp_path: Path,
) -> None:
    machine = _machine(document_volume)
    try:
        _logged_run(machine)
        expected = _content(3)
        # Every read serves the newest committed image of each home.
        assert machine.one('S" /log.txt" SVT-FILE', "file") == (
            rx._file_record(expected)
        )
        writes = len(machine.writes)
        assert machine.one("JL-CP", "cp") == ["0"]
        assert _log(machine) == [0, 0, 0]
        assert len(machine.writes) > writes
        assert machine.one('S" /log.txt" SVT-FILE', "file") == (
            rx._file_record(expected)
        )
        # A second checkpoint finds nothing kept and writes nothing.
        writes = len(machine.writes)
        assert machine.one("JL-CP", "cp") == ["0"]
        assert len(machine.writes) == writes
        # The next write starts a new log after the checkpoint.
        assert machine.one(f"{SEEDS[3]} {_BLOCK} JL-APPEND", "append") == [
            "0", str(_BLOCK)
        ]
        assert _log(machine)[0] == 1
        machine.one("JL-CLOSE", "close")
        assert machine.one("SVT-DOWN", "down") == ["0"]
        assert _host_log(machine.media, tmp_path, jbd2_toolchain) == (
            _content(4)
        )
    finally:
        machine.close()


def test_sync_checkpoints_the_kept_log_and_lands_the_journal(
    document_volume: bytes,
    jbd2_toolchain: dict[str, object],
    tmp_path: Path,
) -> None:
    machine = _machine(document_volume)
    try:
        _logged_run(machine)
        assert machine.one("SVT-SYNC", "sync") == ["0"]
        assert _log(machine) == [0, 0, 0]
        assert machine.one('S" /log.txt" SVT-FILE', "file") == (
            rx._file_record(_content(3))
        )
        # The medium alone holds the volume while the mount stays up.
        assert _host_log(machine.media, tmp_path, jbd2_toolchain) == (
            _content(3)
        )
        machine.one("JL-CLOSE", "close")
        assert machine.one("SVT-DOWN", "down") == ["0"]
    finally:
        machine.close()


def test_mount_replays_every_kept_transaction(
    document_volume: bytes,
    jbd2_toolchain: dict[str, object],
    tmp_path: Path,
) -> None:
    machine = _machine(document_volume)
    try:
        _logged_run(machine)
        left = bytes(machine.media)
    finally:
        machine.close()
    # The pinned e2fsck replays the four committed transactions the journal
    # holds and finds the volume clean.
    cut = tmp_path / "cut.img"
    replayed = tmp_path / "replayed.img"
    ext4._write_sparse_bytes(cut, left)
    ext4._recover_with_e2fsck(cut, replayed, jbd2_toolchain)
    assert _host_file(replayed, jbd2_toolchain) == _content(3)
    # So does the driver's mount.
    fresh = rx.Machine(bytearray(left))
    try:
        assert fresh.up() == [0, 0, 0]
        assert fresh.one('S" /log.txt" SVT-FILE', "file") == (
            rx._file_record(_content(3))
        )
        assert fresh.one("SVT-DOWN", "down") == ["0"]
        assert _host_log(fresh.media, tmp_path, jbd2_toolchain) == (
            _content(3)
        )
    finally:
        fresh.close()


def _recorded_log_run(volume: bytes) -> list[tuple[int, bytes, bytes]]:
    """Every write of: create /log.txt, three kept appends, a checkpoint,
    a fourth append that starts a new log, and a sync."""
    machine = _machine(volume)
    try:
        first = len(machine.writes)
        _logged_run(machine)
        assert machine.one("JL-CP", "cp") == ["0"]
        assert machine.one(f"{SEEDS[3]} {_BLOCK} JL-APPEND", "append") == [
            "0", str(_BLOCK)
        ]
        assert machine.one("SVT-SYNC", "sync") == ["0"]
        machine.one("JL-CLOSE", "close")
        return machine.writes[first:]
    finally:
        machine.close()


def _cut_points(writes: list[tuple[int, bytes, bytes]]) -> list[int]:
    """Before the first write, after the last, on either side of every
    write of a journal block header, and after every CUT_STRIDE-th write."""
    cuts = {0, len(writes)}
    for index, (_, _, left) in enumerate(writes):
        if left[:4] == _JBD2_MAGIC:
            cuts.update((index, index + 1))
    cuts.update(range(0, len(writes) + 1, CUT_STRIDE))
    return sorted(cuts)


def test_power_cut_across_kept_transactions_and_a_checkpoint(
    document_volume: bytes,
    jbd2_toolchain: dict[str, object],
    tmp_path: Path,
) -> None:
    writes = _recorded_log_run(document_volume)
    assert all(len(left) == _BLOCK for _, _, left in writes)
    medium = bytearray(document_volume)
    applied = 0
    commits = 0
    problems: list[str] = []
    for cut in _cut_points(writes):
        for offset, _, left in writes[applied:cut]:
            medium[offset : offset + len(left)] = left
            if rx._is_commit_block(left):
                commits += 1
        applied = cut
        # The first commit creates the file; each later one appends.
        expected = None if commits == 0 else _content(commits - 1)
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
                content = _host_log(machine.media, tmp_path, jbd2_toolchain)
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
    assert not problems, "\n".join(problems)


def test_a_removal_starts_from_an_empty_journal(
    document_volume: bytes,
    jbd2_toolchain: dict[str, object],
    tmp_path: Path,
) -> None:
    """A directory made while transactions are kept is removed after a
    checkpoint, so the freed directory block, which later data may take, is
    no home the journal can replay."""
    machine = _machine(document_volume)
    try:
        assert machine.one(
            'S" d" SVT-V @ VFS-MKDIR ." [mkdir " . ." ]"', "mkdir"
        ) == ["0"]
        assert _log(machine)[0] == 1
        assert machine.one(
            'S" d" SVT-V @ VFS-RM ." [rm " . ." ]"', "rm"
        ) == ["0"]
        # Whatever the removal kept, the directory's own transaction is home.
        assert _log(machine)[0] <= 1
        assert machine.one("JL-MK", "mk") == ["0"]
        assert machine.one("JL-OPEN", "open") == ["-1"]
        for seed in SEEDS[:2]:
            assert machine.one(f"{seed} {_BLOCK} JL-APPEND", "append") == [
                "0", str(_BLOCK)
            ]
        assert _log(machine)[0] >= 3
        left = bytes(machine.media)
    finally:
        machine.close()
    fresh = rx.Machine(bytearray(left))
    try:
        assert fresh.up() == [0, 0, 0]
        assert fresh.one('S" /log.txt" SVT-FILE', "file") == (
            rx._file_record(_content(2))
        )
        assert fresh.one('S" /d" SVT-FILE', "file") == ["absent"]
        assert fresh.one("SVT-DOWN", "down") == ["0"]
        assert _host_log(fresh.media, tmp_path, jbd2_toolchain) == (
            _content(2)
        )
    finally:
        fresh.close()


def test_a_save_by_rename_over_a_file_starts_from_an_empty_journal(
    document_volume: bytes,
    jbd2_toolchain: dict[str, object],
    tmp_path: Path,
) -> None:
    """The rename that publishes a save puts the old file in the orphan
    file, an orphan-mode transaction, so it checkpoints the kept log first
    and the save completes as it does without one."""
    machine = _machine(document_volume)
    try:
        assert machine.one("JL-MK", "mk") == ["0"]
        assert _log(machine)[0] == 1
        machine.line(f"{rx.NEW_SEED} 2048 SVT-FILL")
        assert machine.one("2048 SVT-DOC SVT-SAVE", "save") == ["0"]
        new = rx.pattern(rx.NEW_SEED, 2048)
        assert machine.one('S" /doc.txt" SVT-FILE', "file") == (
            rx._file_record(new)
        )
        assert machine.one("SVT-ORPHANS", "orphans") == ["0"]
        assert machine.one("SVT-DOWN", "down") == ["0"]
        files = rx._host_view(machine.media, tmp_path, jbd2_toolchain)
        assert files == {"doc.txt": new}
        assert _host_log(machine.media, tmp_path, jbd2_toolchain) == b""
    finally:
        machine.close()
