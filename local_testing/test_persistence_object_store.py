#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Linked contracts for the object store: texts named by their digest.

The contracts run on a RAM volume, for files of their own, packs, copies,
damaged and missing records, injected crashes and folder listings, and on
the MP64FS boot volume, whose short names send every text to a pack that
is claimed whole when it is created.
"""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402


PROFILE = "persistence-object-store-contracts"
IMAGE = Path(tempfile.gettempdir()) / "akashic-persistence-object-store-contracts.img"
CONTRACT = LOCAL_TESTING / "persist-objs-test.f"

AUTOEXEC = r'''\ autoexec.f - object store contracts
ENTER-USERLAND
REQUIRE persistence/object-store.f
REQUIRE utils/fs/drivers/vfs-mp64fs.f
REQUIRE local_testing/persist-objs-test.f
_POBJ-run
'''


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--timeout", type=float, default=180.0)
    args = parser.parse_args()

    harness.PROFILES[PROFILE] = harness.Profile(
        roots=(
            "persistence/object-store.f",
            "utils/fs/drivers/vfs-mp64fs.f",
        ),
        resources=(),
        autoexec=AUTOEXEC,
        ready_markers=("PERSISTENCE OBJECTS PASS",),
        stable_markers=("PERSISTENCE OBJECTS PASS",),
        failure_markers=(
            "PERSISTENCE OBJECTS FAIL",
            "PERSISTENCE OBJECTS ASSERT",
            "PERSISTENCE OBJECTS STACK",
            "PERSISTENCE OBJECTS STATUS",
            "DRIVER THROW",
            "dictionary full",
            "exception",
        ),
        initial_files=(("local_testing/persist-objs-test.f", CONTRACT.read_bytes()),),
        linked=True,
        include_large_sample=False,
        total_sectors=8192,
    )
    image = harness.build_image(PROFILE, IMAGE)
    ok = harness.smoke(
        PROFILE,
        image,
        cols=128,
        rows=45,
        max_steps=15_000_000_000,
        timeout=args.timeout,
    )
    return 0 if ok else 1


def test_contracts(tmp_path: Path, monkeypatch) -> None:
    """The contracts as a test, so the test selection tool runs them."""
    from contract_script import run_as_test

    run_as_test(sys.modules[__name__], tmp_path, monkeypatch)


if __name__ == "__main__":
    raise SystemExit(main())
