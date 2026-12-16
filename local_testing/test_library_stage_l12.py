#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Contracts for staged Library mutations that reuse pages: a page file
that stays bounded under repeated edits, and a crash before each
publication of a mutation that spans several, with the cleanup and retry.
Each part runs on a machine of its own within the usual budget."""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402


PROFILE = "library-stage-l12-contracts"
IMAGE = Path(tempfile.gettempdir()) / "akashic-library-stage-l12-contracts.img"
ENTRIES = {"bounded": "_LS12-RUN-BOUNDED", "crashes": "_LS12-RUN-CRASHES"}


def autoexec(entry: str) -> str:
    return (
        "\\ autoexec.f\n"
        "ENTER-USERLAND\n"
        "REQUIRE persistence/store.f\n"
        "REQUIRE tui/applets/library/persistence-adapter.f\n"
        "REQUIRE local_testing/lib-stage-l12.f\n"
        f"{ENTRIES[entry]}\n"
    )


def main() -> int:
    parser = argparse.ArgumentParser()
    # Wall-clock guard only; the step budget bounds the run.
    parser.add_argument("--timeout", type=float, default=400.0)
    parser.add_argument("--entry", choices=sorted(ENTRIES),
                        default="bounded")
    args = parser.parse_args()

    harness.PROFILES[PROFILE] = harness.Profile(
        # The fixture's RAM volume takes a 64 MiB arena, which a 128 MiB
        # machine cannot spare beside the dictionary.
        default_ext_mem_mib=256,
        roots=(
            "persistence/store.f",
            "tui/applets/library/persistence-adapter.f",
        ),
        resources=(),
        autoexec=autoexec(args.entry),
        ready_markers=("LIBRARY STAGE L12 PASS",),
        stable_markers=("LIBRARY STAGE L12 PASS",),
        failure_markers=(
            "LIBRARY STAGE L12 FAIL",
            "LIBRARY STAGE L12 ASSERT",
            "LIBRARY STAGE L12 STACK",
            "DRIVER THROW",
            " ? (not found)",
            "dictionary full",
            "exception",
        ),
        initial_files=(
            (
                "local_testing/lib-stage-l12.f",
                (LOCAL_TESTING / "lib-stage-l12.f").read_bytes(),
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


def test_bounded(tmp_path: Path, monkeypatch) -> None:
    """Repeated edits reuse the pages earlier edits retired."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "bounded")


def test_crashes(tmp_path: Path, monkeypatch) -> None:
    """A crash at each publication, during cleanup, and the retry."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "crashes")


if __name__ == "__main__":
    raise SystemExit(main())
