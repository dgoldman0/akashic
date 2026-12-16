#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Linked one-core qualification for SR3 subscription checkpoints."""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402


PROFILE = "streams-sr3-subscription-contracts"
IMAGE = (
    Path(tempfile.gettempdir())
    / "akashic-streams-sr3-subscription-contracts.img"
)
CONTRACT = LOCAL_TESTING / "streams-sr3-subs.f"

AUTOEXEC = r"""\ autoexec.f - bounded Streams SR3 subscription contracts
ENTER-USERLAND
REQUIRE tui/applets/streams/operational-subscription.f
REQUIRE local_testing/streams-sr3-subs.f
_SR3S-RUN
"""


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--timeout", type=float, default=180.0)
    args = parser.parse_args()

    harness.PROFILES[PROFILE] = harness.Profile(
        roots=("tui/applets/streams/operational-subscription.f",),
        resources=(),
        autoexec=AUTOEXEC,
        ready_markers=("STREAMS SR3 SUBSCRIPTION PASS",),
        stable_markers=("STREAMS SR3 SUBSCRIPTION PASS",),
        failure_markers=(
            "STREAMS SR3 SUBSCRIPTION FAIL",
            "STREAMS SR3 SUBSCRIPTION ASSERT",
            "STREAMS SR3 SUBSCRIPTION STACK",
            "STREAMS SR3 SUBSCRIPTION STATUS",
            "STREAMS SR3 SUBSCRIPTION AUDIT GEOMETRY",
            "DRIVER THROW",
            "BUS FAULT",
            "dictionary full",
            "exception",
            "(not found)",
        ),
        initial_files=(
            (
                "local_testing/streams-sr3-subs.f",
                harness._minify_forth(
                    CONTRACT.read_text(encoding="utf-8")
                ).encode("utf-8"),
            ),
        ),
        linked=True,
        link_chunk_bytes=192 * 1024,
        include_large_sample=False,
        total_sectors=8192,
    )
    image = harness.build_image(PROFILE, IMAGE)
    ok = harness.smoke(
        PROFILE,
        image,
        cols=128,
        rows=44,
        max_steps=5_000_000_000,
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
