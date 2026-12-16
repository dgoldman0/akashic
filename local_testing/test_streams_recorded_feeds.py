# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Recorded feeds through the syndication codecs.

syndication-contracts decodes the recordings in fixtures/syndication/ with
the JSON Feed, RSS and Atom codecs into models sized to the document, in a
chunk arena within the caller's budget, and checks the arena, the XML
validator's growing tables, feeds past eight entries, a document past 128
KiB and the refusals.  Streams' feed connector refreshes such feeds into
its subscription checkpoints in test_streams_feed_connector.py, and the
captured-chain checks of test_web_roots.py prove the certificate path, so
the fetch path is proved offline everywhere but the network itself.
"""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

from contract_script import run_profile_smoke  # noqa: E402


@pytest.mark.parametrize("profile", [
    "syndication-contracts",
])
def test_contracts(profile: str, tmp_path: Path, monkeypatch) -> None:
    run_profile_smoke(profile, tmp_path, monkeypatch)
