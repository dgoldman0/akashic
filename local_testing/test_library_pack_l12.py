#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Contracts for packing old loose texts as deltas: every version reads
back the same after a run, faults during a run leave only what the open
sweep removes, a full volume's reclaim deletes a delta pack whole, a run
starts at the weighted count, packs are cut at the size the Library's
texts and the volume give at each open with the spare following it, and
on a volume like MP64FS the packs use up the free bytes no later than
the free entries.  Each part runs on a machine of its own within the
usual budget."""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402


PROFILE = "library-pack-l12-contracts"
IMAGE = Path(tempfile.gettempdir()) / "akashic-library-pack-l12-contracts.img"
ENTRIES = {"versions": "_LP12-RUN-VERSIONS", "faults": "_LP12-RUN-FAULTS",
           "full": "_LP12-RUN-FULL", "policy": "_LP12-RUN-POLICY",
           "bound": "_LP12-RUN-BOUND"}


def autoexec(entry: str) -> str:
    return (
        "\\ autoexec.f\n"
        "ENTER-USERLAND\n"
        "REQUIRE persistence/store.f\n"
        "REQUIRE tui/applets/library/persistence-adapter.f\n"
        "REQUIRE utils/fs/vfs-replace.f\n"
        "REQUIRE local_testing/lib-pack-l12.f\n"
        f"{ENTRIES[entry]}\n"
    )


def main() -> int:
    parser = argparse.ArgumentParser()
    # Wall-clock guard only; the step budget bounds the run.
    parser.add_argument("--timeout", type=float, default=400.0)
    parser.add_argument("--entry", choices=sorted(ENTRIES),
                        default="versions")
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
        ready_markers=("LIBRARY PACK L12 PASS",),
        stable_markers=("LIBRARY PACK L12 PASS",),
        failure_markers=(
            "LIBRARY PACK L12 FAIL",
            "LIBRARY PACK L12 ASSERT",
            "LIBRARY PACK L12 STACK",
            "DRIVER THROW",
            " ? (not found)",
            "dictionary full",
            "exception",
        ),
        initial_files=(
            (
                "local_testing/lib-pack-l12.f",
                (LOCAL_TESTING / "lib-pack-l12.f").read_bytes(),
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


def test_versions(tmp_path: Path, monkeypatch) -> None:
    """Every version reads back the same after a packing run."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "versions")


def test_faults(tmp_path: Path, monkeypatch) -> None:
    """Faults during a run leave only what the open sweep removes."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "faults")


def test_full(tmp_path: Path, monkeypatch) -> None:
    """On a full volume the reclaim deletes a delta pack whole."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "full")


def test_policy(tmp_path: Path, monkeypatch) -> None:
    """Packs are cut at the policy's size, which each open may change."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "policy")


def test_bound(tmp_path: Path, monkeypatch) -> None:
    """Packs use up a nearly full MP64FS-like table's bytes first."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "bound")


if __name__ == "__main__":
    raise SystemExit(main())
