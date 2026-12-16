#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Current-topology and nofollow contracts for the L12 Library repository."""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402


PROFILE = "library-repository-paths-l12-contracts"
IMAGE = Path(tempfile.gettempdir()) / "akashic-library-repository-paths-l12-contracts.img"
CONTRACT = LOCAL_TESTING / "lib-rpath-l12-test.f"

AUTOEXEC = r"""\ autoexec.f
ENTER-USERLAND
REQUIRE tui/applets/library/repository.f
REQUIRE local_testing/lib-rpath-l12-test.f
0 DROP
_LRP12-RUN
"""


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--timeout", type=float, default=180.0)
    args = parser.parse_args()

    harness.PROFILES[PROFILE] = harness.Profile(
        # The fixture's RAM volume takes a 64 MiB arena.  KDOS gives half
        # the machine's extended memory to the dictionary, so a 128 MiB
        # machine leaves about 62 MiB for everything else.
        default_ext_mem_mib=256,
        roots=("tui/applets/library/repository.f",),
        resources=(),
        autoexec=AUTOEXEC,
        ready_markers=("LIBRARY REPOSITORY PATHS L12 PASS",),
        stable_markers=("LIBRARY REPOSITORY PATHS L12 PASS",),
        failure_markers=(
            "LIBRARY REPOSITORY PATHS L12 FAIL",
            "LIBRARY REPOSITORY PATHS L12 ASSERT",
            "LIBRARY REPOSITORY PATHS L12 STACK",
            "DRIVER THROW",
            "dictionary full",
            "exception",
            "? (not found)",
        ),
        initial_files=(
            (f"local_testing/{CONTRACT.name}", CONTRACT.read_bytes()),
        ),
        linked=False,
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



def test_contracts(tmp_path: Path, monkeypatch) -> None:
    """The contracts as a test, so the test selection tool runs them."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch)


if __name__ == "__main__":
    raise SystemExit(main())
