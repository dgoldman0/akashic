#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Upkeep contracts for the Library service: compaction in steps once the
segment holds as many dead bytes as live ones, and merges of the search
index's waiting runs that keep the logical generation."""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402


PROFILE = "library-upkeep-l12-contracts"
IMAGE = Path(tempfile.gettempdir()) / "akashic-library-upkeep-l12-contracts.img"
ENTRIES = {"upkeep": "_LU12-RUN", "texts": "_LU12-RUN-TEXTS"}
MARKERS = {"upkeep": "LIBRARY UPKEEP L12", "texts": "LIBRARY TEXTS L12"}


def autoexec(entry: str) -> str:
    return (
        "\\ autoexec.f\n"
        "ENTER-USERLAND\n"
        "REQUIRE tui/applets/library/service.f\n"
        "REQUIRE local_testing/lib-repo-l12-test.f\n"
        "REQUIRE local_testing/lib-service-l12-test.f\n"
        "REQUIRE local_testing/lib-upkeep-l12.f\n"
        f"{ENTRIES[entry]}\n"
        "0 0xFFFFFF0000000006 C!\n"
    )

def main() -> int:
    parser = argparse.ArgumentParser()
    # Wall-clock guard only; the step budget bounds the run.
    parser.add_argument("--timeout", type=float, default=400.0)
    parser.add_argument("--entry", choices=sorted(ENTRIES), default="upkeep")
    args = parser.parse_args()

    harness.PROFILES[PROFILE] = harness.Profile(
        # The fixture's RAM volume takes a 64 MiB arena.  KDOS gives half
        # the machine's extended memory to the dictionary, so a 128 MiB
        # machine leaves about 62 MiB for everything else.
        default_ext_mem_mib=256,
        roots=("tui/applets/library/service.f",),
        resources=(),
        autoexec=autoexec(args.entry),
        ready_markers=(f"{MARKERS[args.entry]} PASS",),
        stable_markers=(f"{MARKERS[args.entry]} PASS",),
        failure_markers=(
            "LIBRARY UPKEEP L12 FAIL",
            "LIBRARY TEXTS L12 FAIL",
            "LIBRARY SERVICE L12 STATUS",
            "LIBRARY SERVICE L12 ASSERT",
            "LIBRARY SERVICE L12 STACK",
            "LIBRARY REPOSITORY L12 ASSERT",
            "LIBRARY REPOSITORY L12 STACK",
            "DRIVER THROW",
            "dictionary full",
            "exception",
            "? (not found)",
        ),
        initial_files=(
            (
                "local_testing/lib-repo-l12-test.f",
                (LOCAL_TESTING / "lib-repo-l12-test.f").read_bytes(),
            ),
            (
                "local_testing/lib-service-l12-test.f",
                (LOCAL_TESTING / "lib-service-l12-test.f").read_bytes(),
            ),
            (
                "local_testing/lib-upkeep-l12.f",
                (LOCAL_TESTING / "lib-upkeep-l12.f").read_bytes(),
            ),
        ),
        linked=True,
        include_large_sample=False,
        total_sectors=8192,
    )
    image = harness.build_image(PROFILE, IMAGE)
    ok = harness.smoke(
        PROFILE,
        image,
        cols=128,
        rows=42,
        max_steps=10_000_000_000,
        timeout=args.timeout,
    )
    return 0 if ok else 1



def test_upkeep(tmp_path: Path, monkeypatch) -> None:
    """Upkeep compacts in steps once the dead bytes reach the live ones."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "upkeep")


def test_texts(tmp_path: Path, monkeypatch) -> None:
    """Inspection and raw export cover the text files and read back."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "texts")


if __name__ == "__main__":
    raise SystemExit(main())
