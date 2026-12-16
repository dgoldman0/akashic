#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Streams' capability contracts, as a test.

The ``streams-contracts`` profile in akashic_tui.py boots Streams over a
recorded timeline and checks its capabilities through the request bus
(feed, thread and search with their schemas, and the declarations of
sending a post and reading its delivery), two instances whose models,
views and scroll tops stay their own, the timeline and thread views'
cards and selection, and what Streams frees as it closes. Its viewport checks read the lists' scroll figures in screen
rows, as LST-SCROLL-INFO gives them. This file runs that profile with the
limits ``akashic_tui.py smoke --profile streams-contracts`` uses, so the
test selection tool runs it whenever Streams or a module it loads changes.
The harness writes its captures under ``OUTPUT_ROOT``, which this test
points at its own temporary folder.
"""

from __future__ import annotations

from pathlib import Path
import sys

import pytest

LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402

PROFILE_NAME = "streams-contracts"
# The smoke command's screen when none is named.
COLS, ROWS = 100, 32


def test_streams_contracts(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(harness, "OUTPUT_ROOT", tmp_path)
    image = harness.build_image(PROFILE_NAME, tmp_path / f"{PROFILE_NAME}.img")
    max_steps, timeout = harness._smoke_limits(PROFILE_NAME, None, None)
    assert harness.smoke(
        PROFILE_NAME,
        image,
        cols=COLS,
        rows=ROWS,
        max_steps=max_steps,
        timeout=timeout,
    )
