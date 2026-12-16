#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Static contracts for how Desk shows a Practice's scripts.

Desk shows the scripts on Alt+T through the screen of
tui/applets/desk/script-surface.f, which reads the view the script runner's
resident lends under PSCRIPT-SCREEN$ (runtime/practice-script.f), so Desk
names no script and no runner: it requires neither the runner's modules
nor a script's.  The screen shares Desk's one screen slot and box, and an
ordinary list draws its rows.  Desk's status field reads [Practice: script]
when the view asks for the person's attention, after Desk's own warnings,
and Desk lends the runner the policy's script view by the policy's lending
rows alone.
"""

from __future__ import annotations

import re
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[1]
DESK = REPO_ROOT / "akashic" / "tui" / "applets" / "desk" / "desk.f"
SURFACE = REPO_ROOT / "akashic" / "tui" / "applets" / "desk" / "script-surface.f"


def _source(path: Path = DESK) -> str:
    return path.read_text(encoding="utf-8")


def _definition(source: str, word: str) -> str:
    match = re.search(
        rf"^:\s+{re.escape(word)}(?:\s|$).*?;\s*$",
        source,
        re.MULTILINE | re.DOTALL,
    )
    assert match is not None, word
    return match.group(0)


def _in_order(text: str, *parts: str) -> None:
    positions = [text.index(part) for part in parts]
    assert positions == sorted(positions), parts


def test_desk_names_no_runner_and_no_script() -> None:
    for source in (_source(), _source(SURFACE)):
        for word in ("runtime/scripts/", "scripts/devtools/", "PSRN-", "PSRV-", "PSST-"):
            assert word not in source, word
    assert "REQUIRE script-surface.f" in _source()
    assert "REQUIRE ../../../runtime/practice-script.f" in _source(SURFACE)


def test_the_screen_reads_the_runners_view_through_the_registry() -> None:
    source = _source()
    find = _definition(source, "_DESK-SCRIPTS-FIND")
    _in_order(find, "PSCRIPT-SCREEN$ _DESK-SERVICE-FIND", "_DSS-GET-XT", "PSCV-VALID?")
    # Desk finds the view once the residents open and forgets it before
    # they close, so painting the status field reads one cell.
    assert "_DESK-SCRIPTS @" in _definition(source, "_DESK-SCRIPTS-VIEW")
    assert "_DESK-SCRIPTS-FIND _DESK-SCRIPTS !" in _definition(source, "_DESK-RESIDENTS-OPEN")
    _in_order(_definition(source, "_DESK-RESIDENTS-CLOSE"), "0 _DESK-SCRIPTS !", "RES-CLOSE")
    show = _definition(source, "_DESK-SHOW-SCRIPTS")
    _in_order(show, "_DESK-SCRIPTS-VIEW 0= IF", "SCRS-DESC", "SCRS-BIND")
    surface = _source(SURFACE)
    assert "LST-NEW" in surface
    for word in ("APT1", "PT-", "RICH", "DRW-"):
        assert not re.search(rf"(?<![\w-]){re.escape(word)}", surface), word
    for word in ("PSCV-ROWS", "PSCV-ROW", "PSCV-ACTIONS", "PSCV-ACT", "PSCV-REVISION"):
        assert word in surface, word


def test_the_screen_shares_desks_screen_slot_and_alt_t_opens_it() -> None:
    source = _source()
    service = _definition(source, "_DESK-SCREEN-SERVICE")
    _in_order(service, "KIS-OVERLAY?", "SCRS-OVERLAY?",
              "SCRS-SERVICE IF _DESK-SCREEN-CLOSE THEN", "SBXS-OVERLAY?")
    assert "SCRS-OVERLAY? IF SCRS-BOX" in _definition(source, "_DESK-OVERLAY-BOX")
    shortcut = _definition(source, "_DESK-SHORTCUT?")
    assert re.search(r"116\s+_DESK-ALT\?\s+IF\s+DROP\s+_DESK-SHOW-SCRIPTS", shortcut)


def test_the_status_field_says_script_after_desks_own_warnings() -> None:
    status = _definition(_source(), "_DESK-STATUS-VALUE")
    _in_order(status, 'S" lens" _DSF-PRACTICE!', "_DESK-SCRIPTS-VIEW",
              "PSCV-ATTENTION?", 'S" script" _DSF-PRACTICE!', "RES-ROLE-STATUS")


def test_the_policys_script_view_is_desks_own_and_lent_by_rule() -> None:
    source = _source()
    setup = _definition(source, "_DESK-SERVICE-TABLE-SETUP")
    assert "PSCRIPT-VIEW$ _DESK-OWN ['] _DESK-SERVICE-SCRIPTS@" in setup
    getter = _definition(source, "_DESK-SERVICE-SCRIPTS@")
    _in_order(getter, "DESK-RECOVERY? IF 0 EXIT THEN", "DESK-PRACTICE-POLICY")
