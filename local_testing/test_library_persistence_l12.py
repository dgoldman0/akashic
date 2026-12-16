#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Focused successor contracts for the L12 Library persistence adapter."""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402


PROFILE = "library-persistence-l12-contracts"
IMAGE = Path(tempfile.gettempdir()) / "akashic-library-persistence-l12-contracts.img"

AUTOEXEC = r"""\ autoexec.f
ENTER-USERLAND
REQUIRE persistence/store.f
REQUIRE tui/applets/library/persistence-adapter.f
REQUIRE local_testing/lib-persist-l12-test.f
_L12P-RUN
"""


def main() -> int:
    parser = argparse.ArgumentParser()
    # Wall-clock guard only; the step budget bounds the run.  The contracts,
    # loaded from source, took about 193 s on this machine on 2026-11-22,
    # past the 120 s guard they had.
    parser.add_argument("--timeout", type=float, default=400.0)
    args = parser.parse_args()

    harness.PROFILES[PROFILE] = harness.Profile(
        roots=(
            "persistence/store.f",
            "tui/applets/library/persistence-adapter.f",
        ),
        resources=(),
        autoexec=AUTOEXEC,
        ready_markers=("LIBRARY PERSISTENCE L12 PASS",),
        stable_markers=("LIBRARY PERSISTENCE L12 PASS",),
        failure_markers=(
            "LIBRARY PERSISTENCE L12 FAIL",
            "LIBRARY PERSISTENCE L12 ASSERT",
            "LIBRARY PERSISTENCE L12 STACK",
            "DRIVER THROW",
            " ? (not found)",
            "dictionary full",
            "exception",
        ),
        initial_files=(
            (
                "local_testing/lib-persist-l12-test.f",
                (LOCAL_TESTING / "lib-persist-l12-test.f").read_bytes(),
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
