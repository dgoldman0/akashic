#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Contracts for the Library's texts in the object store: sharing, settling,
the open sweep, and the agreement of the text rows."""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402


PROFILE = "library-objects-l12-contracts"
IMAGE = Path(tempfile.gettempdir()) / "akashic-library-objects-l12-contracts.img"

AUTOEXEC = r"""\ autoexec.f
ENTER-USERLAND
REQUIRE persistence/store.f
REQUIRE tui/applets/library/persistence-adapter.f
REQUIRE local_testing/lib-objs-l12.f
_LO12-RUN
"""


def main() -> int:
    parser = argparse.ArgumentParser()
    # Wall-clock guard only; the step budget bounds the run.
    parser.add_argument("--timeout", type=float, default=400.0)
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
        autoexec=AUTOEXEC,
        ready_markers=("LIBRARY OBJECTS L12 PASS",),
        stable_markers=("LIBRARY OBJECTS L12 PASS",),
        failure_markers=(
            "LIBRARY OBJECTS L12 FAIL",
            "LIBRARY OBJECTS L12 ASSERT",
            "LIBRARY OBJECTS L12 STACK",
            "DRIVER THROW",
            " ? (not found)",
            "dictionary full",
            "exception",
        ),
        initial_files=(
            (
                "local_testing/lib-objs-l12.f",
                (LOCAL_TESTING / "lib-objs-l12.f").read_bytes(),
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


def test_contracts(tmp_path: Path, monkeypatch) -> None:
    """The contracts as a test, so the test selection tool runs them."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch)


if __name__ == "__main__":
    raise SystemExit(main())
