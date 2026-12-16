# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Open the hosted guest for a packet-radio qualification."""
import os
from pathlib import Path

from akashic_path import AKASHIC_ROOT
from toolchain.guest import GuestSession


def Guest(*roots, prelude=(), booted=None):
    megapad = Path(os.environ.get("MEGAPAD_ROOT", AKASHIC_ROOT.parent / "megapad"))
    return GuestSession.open(AKASHIC_ROOT / "akashic", megapad, roots, prelude=prelude, booted=booted)
