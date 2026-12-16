#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The Desktop's Agent hardening journey, as a test.

The ``desktop-agent-hardening`` profile in akashic_tui.py boots the Desktop
with a scripted provider that reports the facet each run receives, and its
journey drives the Agent through Desk: Practice assist, Practice read only
and Chat only chosen from the visible Access menu, each run's exact frozen
operation set, bounded history made only of the same run's turns, a local
write reviewed and approved and another denied, a capability outside the
facet refused, a run cancelled, chat with no tool target once Daybook is
closed, and the conversation and access preset kept when the Agent's lens
closes and opens again.  This file runs that profile with the limits
``akashic_tui.py smoke --profile desktop-agent-hardening`` uses, so the test
selection tool runs it whenever Desk, the Agent or a module they load
changes.  The harness writes its captures under ``OUTPUT_ROOT``, which this
test points at its own temporary folder.
"""

from __future__ import annotations

from pathlib import Path
import sys

import pytest

LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402

PROFILE_NAME = "desktop-agent-hardening"
# The smoke command's screen when none is named.
COLS, ROWS = 100, 32


def test_desktop_agent_hardening(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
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
