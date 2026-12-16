#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Desk's service registry and its lending, as a test.

The ``desk-service-table-contracts`` profile in akashic_tui.py loads Desk and
checks, in about 150 assertions, the services Desk lends through its
interoperability endpoint: the fourteen production entries, getters that
answer at lookup time, the services that belong to a component going to its
trusted built-in (the Agent's to the Agent, Daybook's automations to
Daybook), Desk's own lent by rule (the resource owners to Library, the
Bluesky account to Streams), each refused to a component that only claims
the id, exact and unique ids, a registry that grows past the 24 entries the
fixed table held and removes an entry in place, lending rules that add a
component and outlive their entry, the status Desk shows without the
policy its Practice's head pins, a teardown that wipes and frees both, and
the sandbox policy Desk takes from its caller.  This file runs that profile with the limits ``akashic_tui.py smoke
--profile desk-service-table-contracts`` uses, so the test selection tool
runs it whenever Desk or a module it loads changes.  The harness writes its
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

PROFILE_NAME = "desk-service-table-contracts"
# The smoke command's screen when none is named.
COLS, ROWS = 100, 32


def test_desk_service_table_contracts(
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
