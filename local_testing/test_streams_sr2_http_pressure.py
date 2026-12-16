#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Linked one-core qualification for the Streams SR2 HTTP pressure gate."""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402


PROFILE = "streams-sr2-http-pressure-contracts"
IMAGE = Path(tempfile.gettempdir()) / "akashic-streams-sr2-http-pressure-contracts.img"
CONTRACT = LOCAL_TESTING / "streams-sr2-pressure.f"

AUTOEXEC = r"""\ autoexec.f - bounded Streams SR2 HTTP pressure contracts
ENTER-USERLAND
REQUIRE tui/applets/streams/http-route.f
REQUIRE tui/applets/streams/heap-cell.f
REQUIRE local_testing/streams-sr2-pressure.f
_SR2P-RUN
"""


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--timeout", type=float, default=90.0)
    args = parser.parse_args()

    harness.PROFILES[PROFILE] = harness.Profile(
        roots=(
            "tui/applets/streams/http-route.f",
            "tui/applets/streams/heap-cell.f",
        ),
        resources=(),
        autoexec=AUTOEXEC,
        ready_markers=("STREAMS SR2 HTTP PRESSURE PASS",),
        stable_markers=("STREAMS SR2 HTTP PRESSURE PASS",),
        failure_markers=(
            "STREAMS SR2 HTTP PRESSURE FAIL",
            "STREAMS SR2 HTTP PRESSURE ASSERT",
            "STREAMS SR2 HTTP PRESSURE STACK",
            "DRIVER THROW",
            "dictionary full",
            "exception",
            "(not found)",
        ),
        initial_files=(
            (
                "local_testing/streams-sr2-pressure.f",
                harness._minify_forth(
                    CONTRACT.read_text(encoding="utf-8")
                ).encode("utf-8"),
            ),
        ),
        linked=True,
        include_large_sample=False,
        total_sectors=2048,
    )
    image = harness.build_image(PROFILE, IMAGE)
    ok = harness.smoke(
        PROFILE,
        image,
        cols=128,
        rows=42,
        max_steps=1_600_000_000,
        timeout=args.timeout,
        ext_mem_mib=128,
    )
    return 0 if ok else 1


def test_contracts(tmp_path: Path, monkeypatch) -> None:
    """The contracts as a test, so the test selection tool runs them."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch)


if __name__ == "__main__":
    raise SystemExit(main())
