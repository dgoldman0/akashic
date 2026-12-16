#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Fresh-image exact collection contracts for the L12 Library adapter."""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402


PROFILE = "library-collection-l12-contracts"
IMAGE = Path(tempfile.gettempdir()) / "akashic-library-collection-l12-contracts.img"
CONTRACT = LOCAL_TESTING / "lib-coll-l12-test.f"

AUTOEXEC = r"""\ autoexec.f
ENTER-USERLAND
REQUIRE tui/applets/library/persistence-adapter.f
REQUIRE local_testing/lib-coll-l12-test.f
_L12C-RUN
"""


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--timeout", type=float, default=120.0)
    args = parser.parse_args()

    harness.PROFILES[PROFILE] = harness.Profile(
        roots=("tui/applets/library/persistence-adapter.f",),
        resources=(),
        autoexec=AUTOEXEC,
        ready_markers=("LIBRARY COLLECTION L12 PASS",),
        stable_markers=("LIBRARY COLLECTION L12 PASS",),
        failure_markers=(
            "LIBRARY COLLECTION L12 FAIL",
            "LIBRARY COLLECTION L12 ASSERT",
            "DRIVER THROW",
            " ? (not found)",
            "dictionary full",
            "exception",
        ),
        initial_files=(
            ("local_testing/lib-coll-l12-test.f", CONTRACT.read_bytes()),
        ),
        linked=False,
        include_large_sample=False,
        total_sectors=4096,
    )
    image = harness.build_image(PROFILE, IMAGE)
    ok = harness.smoke(
        PROFILE,
        image,
        cols=120,
        rows=40,
        max_steps=12_000_000_000,
        timeout=args.timeout,
    )
    return 0 if ok else 1


def test_contracts(tmp_path: Path, monkeypatch) -> None:
    """The contracts as a test, so the test selection tool runs them."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch)


if __name__ == "__main__":
    raise SystemExit(main())
