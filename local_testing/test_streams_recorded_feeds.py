"""Recorded feeds through the codecs, Streams' decoder and its manual refresh.

Runs four deterministic contracts that only the harness's command line
ran before, over the recorded feeds in fixtures/syndication/:

- syndication-contracts decodes the recordings with the JSON Feed, RSS and
  Atom codecs into models sized to the document, in a chunk arena within
  the caller's budget, and checks the arena, the XML validator's growing
  tables, feeds past eight entries, a document past 128 KiB and the
  refusals.
- streams-syndec-contracts decodes the JSON Feed, RSS and Atom recordings
  and a twelve-item page through Streams' decoder, and rejects the
  malformed ones while the preceding result stays.
- streams-manual-refresh-contracts refreshes a source from the Streams
  applet inside Desk, with the recorded JSON Feed pumped through Desk's
  external-I/O service, and checks the refusals, the durable accept, the
  applet after a relaunch and recovery.
- streams-refresh-owner-contracts runs the configured refresh owner's
  twenty cases over its durable checkpoint: first success, unchanged,
  failures of each kind, cancellation, release, boot recovery and a
  blocked store.  It takes about two minutes on the emulator, around the
  harness's 120 s default, so its profile allows 300.

With test_streams_syndication_http.py, which admits a source through the
configured provider's open policy, and the captured-chain checks of
test_web_roots.py, these prove the fetch path offline everywhere but the
network itself.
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
    "streams-syndec-contracts",
    "streams-manual-refresh-contracts",
    "streams-refresh-owner-contracts",
])
def test_contracts(profile: str, tmp_path: Path, monkeypatch) -> None:
    run_profile_smoke(profile, tmp_path, monkeypatch)
