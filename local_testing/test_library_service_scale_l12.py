#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Disposable public-service scale contracts for L12 collection membership."""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402


PROFILE = "library-service-scale-l12-contracts"
IMAGE = Path(tempfile.gettempdir()) / "akashic-library-service-scale-l12-contracts.img"

# The wall-clock guard bounds the run while the step ceiling below bounds the
# work.  It was 600 s; the contracts take about 7.0 billion guest steps, 503
# to 528 s on a quiet host, and ran out of the guard at 6.61 billion steps
# while other programs held the host at 11.0 million steps a second, so it is
# 900 s, as the burrow journeys' guards are.
DEFAULT_TIMEOUT_SECONDS = 900.0

AUTOEXEC = r"""\ autoexec.f
ENTER-USERLAND
REQUIRE tui/applets/library/service.f
REQUIRE local_testing/lib-repo-l12-test.f
REQUIRE local_testing/lib-service-l12-test.f
REQUIRE local_testing/lib-svc-scale-l12.f
0 DROP
_LS12S-RUN
0 0xFFFFFF0000000006 C!
"""


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--timeout", type=float, default=DEFAULT_TIMEOUT_SECONDS)
    args = parser.parse_args()

    harness.PROFILES[PROFILE] = harness.Profile(
        # The fixture's RAM volume takes a 64 MiB arena.  KDOS gives half
        # the machine's extended memory to the dictionary, so a 128 MiB
        # machine leaves about 62 MiB for everything else.
        default_ext_mem_mib=256,
        roots=("tui/applets/library/service.f",),
        resources=(),
        autoexec=AUTOEXEC,
        ready_markers=("LIBRARY SERVICE SCALE L12 PASS",),
        stable_markers=("LIBRARY SERVICE SCALE L12 PASS",),
        failure_markers=(
            "LIBRARY SERVICE SCALE L12 FAIL",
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
                "local_testing/lib-svc-scale-l12.f",
                (LOCAL_TESTING / "lib-svc-scale-l12.f").read_bytes(),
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
