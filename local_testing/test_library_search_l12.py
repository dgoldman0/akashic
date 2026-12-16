#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Contracts for the Library's search index: the candidates of terms of
every length, the same with the documents' runs waiting and merged, edits
whose removed pieces take effect at once, pages turned both ways, merges
that keep the logical generation, and merge steps that fail at their
publication and then go on.  Each part runs on a machine of its own within
the usual budget."""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402


PROFILE = "library-search-l12-contracts"
IMAGE = Path(tempfile.gettempdir()) / "akashic-library-search-l12-contracts.img"
ENTRIES = {"queries": "_LSE-RUN-QUERIES", "crashes": "_LSE-RUN-CRASHES"}


def autoexec(entry: str) -> str:
    return (
        "\\ autoexec.f\n"
        "ENTER-USERLAND\n"
        "REQUIRE persistence/store.f\n"
        "REQUIRE tui/applets/library/persistence-adapter.f\n"
        "REQUIRE local_testing/lib-search-l12.f\n"
        f"{ENTRIES[entry]}\n"
    )


def main() -> int:
    parser = argparse.ArgumentParser()
    # Wall-clock guard only; the step budget bounds the run.
    parser.add_argument("--timeout", type=float, default=400.0)
    parser.add_argument("--entry", choices=sorted(ENTRIES),
                        default="queries")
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
        ready_markers=("LIBRARY SEARCH L12 PASS",),
        stable_markers=("LIBRARY SEARCH L12 PASS",),
        failure_markers=(
            "LIBRARY SEARCH L12 FAIL",
            "LIBRARY SEARCH L12 ASSERT",
            "LIBRARY SEARCH L12 STACK",
            "DRIVER THROW",
            " ? (not found)",
            "dictionary full",
            "exception",
        ),
        initial_files=(
            (
                "local_testing/lib-search-l12.f",
                (LOCAL_TESTING / "lib-search-l12.f").read_bytes(),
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


def test_queries(tmp_path: Path, monkeypatch) -> None:
    """Terms of every length, waiting and merged, edits and pages."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "queries")


def test_crashes(tmp_path: Path, monkeypatch) -> None:
    """A merge step that fails at its publication, then goes on."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch,
                "--entry", "crashes")


if __name__ == "__main__":
    raise SystemExit(main())
