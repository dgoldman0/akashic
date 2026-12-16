#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A packing run on the ext4 user volume.

The image tool's user volume builder makes a fresh 64 MiB ext4 user
volume with the pinned e2fsprogs, as it makes the shipping form's, beside
a boot image of the contract's own, and the guest mounts the volume
through utils/fs/user-volume.f, as Desk's boot does.  The builder's
--user-volume build composes the app shell's boot lines, which a contract
profile has none of, so the test calls the same volume builder itself.
The Library lives at the volume's root and takes its policy from the
volume's facts: texts from its 16 KiB per inode get files of their own,
and packs are cut at twice that while the Library is small.  One
document's eight revisions of 20,000 bytes leave seven old texts
waiting; packing runs pack them until no run is due, every version reads
back after the runs and again after the Library opens anew, and e2fsck
finds the volume clean.  A second boot mounts the volume again, opens the
Library from it and reads every version once more, and e2fsck finds it
clean again.  The runs' cost is printed in simulator steps and in the
bytes they wrote to the volume.

The guest's contract is local_testing/lib-pack-ext4.f, on the packing
contract's helpers in local_testing/lib-pack-l12.f.  Each boot runs in
MegaPad's native simulator within the budgets below.
"""

from __future__ import annotations

import gc
import os
import subprocess
import sys
import time
from pathlib import Path

import pytest

LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as tui  # noqa: E402
from test_user_volume import _replayed  # noqa: E402

PROFILE = "library-pack-ext4-contracts"
# A storage request's command: a write (shared/storage.py STORAGE_CMD_WRITE).
STORAGE_CMD_WRITE = 0x02
SECTOR_BYTES = 512
# The shipping form's user volume size (toolchain/image/build.py).
USER_VOLUME_MIB = 64
# Each phase's step budget; the runs take most of the first boot's steps.
PHASE_STEPS = 20_000_000_000
FAILURES = (
    "LIBRARY PACK L12 ASSERT",
    "LIBRARY PACK L12 STATUS",
    "LIBRARY PACK L12 STACK",
    " FAIL ",
    " ? (not found)",
    "dictionary full",
    "exception",
)

AUTOEXEC = """\\ autoexec.f
ENTER-USERLAND
REQUIRE persistence/store.f
REQUIRE tui/applets/library/persistence-adapter.f
REQUIRE utils/fs/vfs-replace.f
REQUIRE utils/fs/user-volume.f
REQUIRE local_testing/lib-pack-l12.f
REQUIRE local_testing/lib-pack-ext4.f
524288 USERVOL-MOUNT ." LIBRARY PACK EXT4 MOUNT " . CR
"""


def _profile() -> tui.Profile:
    return tui.Profile(
        # The packing contract's buffers take extended memory beside the
        # dictionary and the user volume's mount.
        default_ext_mem_mib=256,
        roots=(
            "persistence/store.f",
            "tui/applets/library/persistence-adapter.f",
            "utils/fs/vfs-replace.f",
            "utils/fs/user-volume.f",
        ),
        resources=(),
        autoexec=AUTOEXEC,
        ready_markers=("LIBRARY PACK EXT4 MOUNT",),
        stable_markers=("LIBRARY PACK EXT4 MOUNT",),
        failure_markers=FAILURES,
        initial_files=tuple(
            (f"local_testing/{name}", (LOCAL_TESTING / name).read_bytes())
            for name in ("lib-pack-l12.f", "lib-pack-ext4.f")
        ),
        linked=False,
        include_large_sample=False,
        # The ext4 driver's source with the Library's takes 2.8 MB.
        total_sectors=16384,
    )


def _uart(runtime) -> str:
    return bytes(runtime.uart_output).decode("utf-8", "replace")


def _phase(runtime, word: str, seen: int) -> tuple[int, str, int]:
    """Run WORD and return its steps, what it printed and the output's end."""

    result = runtime.evaluate(word.encode(), source_name=word, step_budget=PHASE_STEPS)
    text = _uart(runtime)
    printed = text[seen:]
    failed = [marker for marker in FAILURES if marker in printed]
    assert not failed and " PASS " in printed, f"{word}: {printed[-2000:]}"
    return result.semantic_steps, printed, len(text)


def _lines(printed: str, mark: str) -> list[str]:
    return [line.strip() for line in printed.splitlines() if mark in line]


def _e2fsck(image: Path) -> subprocess.CompletedProcess[str]:
    """The host's check of IMAGE as the next mount reads it, with the
    journal a sync leaves committed replayed into a copy."""
    _manifest, env, tools = tui._system_volume_toolchain()
    replayed = _replayed(image)
    try:
        return subprocess.run(
            [tools["e2fsck"]["path"], "-f", "-n", str(replayed)],
            env=env, text=True, capture_output=True, check=False,
        )
    finally:
        replayed.unlink()


def _sync(runtime) -> None:
    runtime.evaluate(b"USERVOL-VFS VFS-SYNC", source_name="sync", step_budget=PHASE_STEPS)
    stack = runtime.main_context.data.snapshot()
    runtime.main_context.data.clear()
    assert stack == (0,), stack


def run(directory: Path) -> dict[str, object]:
    """Both boots in DIRECTORY; the measurements."""

    tui.PROFILES[PROFILE] = _profile()
    # A contract profile binds no session entry, so the image is built as
    # the emulator's and booted in the simulator, with the user volume the
    # image tool makes beside it, where a boot attaches it.
    image = tui.build_image(PROFILE, directory / "pack.img")
    user = tui.user_image_path(image)
    tui._build_user_image(
        user, USER_VOLUME_MIB << 20, tui._system_volume_toolchain(), documents={},
    )
    profile = tui.PROFILES[PROFILE]
    found: dict[str, object] = {}

    runtime = tui._boot_in_simulator(image, profile)
    seen = len(_uart(runtime))
    assert "LIBRARY PACK EXT4 MOUNT 0" in _uart(runtime), _uart(runtime)[-2000:]
    found["first_steps"], printed, seen = _phase(runtime, "_LPX-FIRST", seen)
    found["first"] = _lines(printed, "POLICY")
    # Each run on its own, with the steps it took and the bytes it wrote.
    runs = []
    while True:
        observer = runtime.user_storage.observe()
        started = time.monotonic()
        steps, printed, seen = _phase(runtime, "_LPX-RUN", seen)
        seconds = round(time.monotonic() - started, 1)
        requests = observer.requests
        runtime.user_storage.stop_observing()
        if "LIBRARY PACK EXT4 NONE" in printed:
            break
        written = SECTOR_BYTES * sum(
            count for command, _lba, count in requests
            if command == STORAGE_CMD_WRITE
        )
        runs.append((steps, written, len(requests), seconds, _lines(printed, " RUN ")))
        assert len(runs) <= 8, runs
    assert runs
    found["runs"] = runs
    found["after_steps"], printed, seen = _phase(runtime, "_LPX-AFTER", seen)
    found["reopen_steps"], printed, seen = _phase(runtime, "_LPX-REOPEN", seen)
    _sync(runtime)
    del runtime
    gc.collect()
    checked = _e2fsck(user)
    assert checked.returncode == 0, checked.stdout + checked.stderr

    again = tui._boot_in_simulator(image, profile)
    seen = len(_uart(again))
    assert "LIBRARY PACK EXT4 MOUNT 0" in _uart(again), _uart(again)[-2000:]
    found["cold_steps"], printed, seen = _phase(again, "_LPX-COLD", seen)
    _sync(again)
    del again
    gc.collect()
    checked = _e2fsck(user)
    assert checked.returncode == 0, checked.stdout + checked.stderr
    return found


def test_a_packing_run_on_the_user_volume(tmp_path: Path) -> None:
    """Every version reads back after packing runs on ext4, after a reopen
    and after a second boot, and e2fsck passes the volume."""

    if not os.environ.get("AKASHIC_E2FSPROGS_TOOL_DIR"):
        pytest.skip("set AKASHIC_E2FSPROGS_TOOL_DIR to build user volumes")
    found = run(tmp_path)
    print(found)


def main() -> int:
    import tempfile

    with tempfile.TemporaryDirectory() as folder:
        found = run(Path(folder))
    for key, value in found.items():
        print(f"{key}: {value}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
