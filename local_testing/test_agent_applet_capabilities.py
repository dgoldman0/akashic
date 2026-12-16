#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The observations Pad and File Explorer give the Agent, as a test.

The ``agent-applet-capabilities`` profile in akashic_tui.py boots Pad and File
Explorer and checks, in about 110 assertions, the descriptors of the
observations they export to the Agent (ids, effects, flags, result schemas)
and what their handlers answer: a document's or a selected file's whole text,
refusals of text that is not UTF-8, a path too long for File Explorer's
buffers refused rather than cut short, a failed read that leaves no
descriptor open, and a selection that follows a file replaced by a rename.
This file runs that profile with the limits ``akashic_tui.py smoke --profile
agent-applet-capabilities`` uses, so the test selection tool runs it whenever
Pad, File Explorer or a module they load changes.  The harness writes its
captures under ``OUTPUT_ROOT``, which this test points at its own temporary
folder.
"""

from __future__ import annotations

from pathlib import Path
import sys

import pytest

LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402

PROFILE_NAME = "agent-applet-capabilities"
# The smoke command's screen when none is named.
COLS, ROWS = 100, 32


def test_agent_applet_capabilities(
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
