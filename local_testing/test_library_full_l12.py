#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Contracts for freeing space on a full volume: texts in files of their
own, whose oldest revisions go so that saves find room; texts in packs,
whose oldest pack drains into the spare and goes; and pages upkeep
retired, which a round gives back by publishing a generation of its own.
Each part runs on a machine of its own within the usual budget."""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402


PROFILE = "library-full-l12-contracts"
IMAGE = Path(tempfile.gettempdir()) / "akashic-library-full-l12-contracts.img"
ENTRIES = {"loose": "_LF12-RUN-LOOSE", "current": "_LF12-RUN-CURRENT",
           "packs": "_LF12-RUN-PACKS", "quiet": "_LF12-RUN-QUIET",
           "hook": "_LF12-RUN-HOOK"}


def autoexec(entry: str) -> str:
    return (
        "\\ autoexec.f\n"
        "ENTER-USERLAND\n"
        "REQUIRE persistence/store.f\n"
        "REQUIRE tui/applets/library/persistence-adapter.f\n"
        "REQUIRE utils/fs/vfs-replace.f\n"
        "REQUIRE local_testing/lib-full-l12.f\n"
        f"{ENTRIES[entry]}\n"
    )


def main() -> int:
    parser = argparse.ArgumentParser()
    # Wall-clock guard only; the step budget bounds the run.
    parser.add_argument("--timeout", type=float, default=400.0)
    parser.add_argument("--entry", choices=sorted(ENTRIES),
                        default="loose")
    args = parser.parse_args()

    harness.PROFILES[PROFILE] = harness.Profile(
        # The fixture's RAM volume takes a 64 MiB arena, which a 128 MiB
        # machine cannot spare beside the dictionary.
        default_ext_mem_mib=256,
        roots=(
            "persistence/store.f",
            "tui/applets/library/persistence-adapter.f",
            "utils/fs/vfs-replace.f",
        ),
        resources=(),
        autoexec=autoexec(args.entry),
        ready_markers=("LIBRARY FULL L12 PASS",),
        stable_markers=("LIBRARY FULL L12 PASS",),
        failure_markers=(
            "LIBRARY FULL L12 FAIL",
            "LIBRARY FULL L12 ASSERT",
            "LIBRARY FULL L12 STACK",
            "DRIVER THROW",
            " ? (not found)",
            "dictionary full",
            "exception",
        ),
        initial_files=(
            (
                "local_testing/lib-full-l12.f",
                (LOCAL_TESTING / "lib-full-l12.f").read_bytes(),
            ),
        ),
        linked=False,
        include_large_sample=False,
        total_sectors=8192,
    )
    image = harness.build_image(PROFILE, IMAGE)
    ok = harness.smoke(
        PROFILE,
        image,
        cols=120,
        rows=40,
        max_steps=10_000_000_000,
        timeout=args.timeout,
    )
    return 0 if ok else 1


def test_loose(tmp_path: Path, monkeypatch) -> None:
    """Old revisions in files of their own make room for saves."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "loose")


def test_current(tmp_path: Path, monkeypatch) -> None:
    """With only current revisions kept, a save gets NO-SPACE."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "current")


def test_packs(tmp_path: Path, monkeypatch) -> None:
    """The oldest pack drains into the spare and goes."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "packs")


def test_quiet(tmp_path: Path, monkeypatch) -> None:
    """With only pages upkeep retired to give back, a round publishes one
    empty generation, and a save on the full volume recovers."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "quiet")


def test_hook(tmp_path: Path, monkeypatch) -> None:
    """Another applet's save succeeds once the Library frees space."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "hook")


if __name__ == "__main__":
    raise SystemExit(main())
