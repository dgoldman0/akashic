#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Linked one-core qualification of the Streams applet over its feed sources."""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402


PROFILE = "streams-applet-contracts"
IMAGE = (
    Path(tempfile.gettempdir())
    / "akashic-streams-applet-contracts.img"
)
CONTRACT = LOCAL_TESTING / "streams-applet.f"
CONNECTOR_CONTRACT = LOCAL_TESTING / "streams-feedc.f"

AUTOEXEC = r"""\ autoexec.f - bounded Streams applet contracts
ENTER-USERLAND
REQUIRE tui/applets/streams/streams.f
REQUIRE local_testing/streams-applet.f
_SAC-RUN
"""


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--timeout", type=float, default=420.0)
    args = parser.parse_args()

    harness.PROFILES[PROFILE] = harness.Profile(
        roots=("tui/applets/streams/streams.f",),
        resources=(),
        autoexec=AUTOEXEC,
        ready_markers=("STREAMS APPLET PASS",),
        stable_markers=("STREAMS APPLET PASS",),
        failure_markers=(
            "STREAMS APPLET FAIL",
            "STREAMS APPLET ASSERT",
            "STREAMS APPLET STACK",
            "STREAMS APPLET STATUS",
            "STREAMS FEEDC ASSERT",
            "STREAMS FEEDC STACK",
            "STREAMS FEEDC STATUS",
            "STREAMS FEEDC RESPONSE CAPACITY",
            "DRIVER THROW",
            "BUS FAULT",
            "dictionary full",
            "exception",
            "(not found)",
        ),
        initial_files=(
            (
                "local_testing/streams-applet.f",
                harness._minify_forth(
                    CONTRACT.read_text(encoding="utf-8")
                ).encode("utf-8"),
            ),
            (
                "local_testing/streams-feedc.f",
                harness._minify_forth(
                    CONNECTOR_CONTRACT.read_text(encoding="utf-8")
                ).encode("utf-8"),
            ),
            ("rss-base.xml", harness.SYNDICATION_RSS_BASE_FIXTURE),
            ("rss-update.xml", harness.SYNDICATION_RSS_UPDATE_FIXTURE),
            ("atom-base.xml", harness.SYNDICATION_ATOM_BASE_FIXTURE),
            ("atom-update.xml", harness.SYNDICATION_ATOM_UPDATE_FIXTURE),
            (
                "jsonfeed-base.json",
                harness.SYNDICATION_JSON_FEED_BASE_FIXTURE,
            ),
            (
                "jsonfeed-update.json",
                harness.SYNDICATION_JSON_FEED_UPDATE_FIXTURE,
            ),
            ("malformed.xml", harness.SYNDICATION_XML_MALFORMED_FIXTURE),
        ),
        linked=True,
        link_chunk_bytes=192 * 1024,
        include_large_sample=False,
        total_sectors=16384,
    )
    image = harness.build_image(PROFILE, IMAGE)
    ok = harness.smoke(
        PROFILE,
        image,
        cols=128,
        rows=44,
        max_steps=8_000_000_000,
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
