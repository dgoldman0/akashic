#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Static contracts for how Desk hosts scheduled runs.

Desk opens the schedule broker, lends its client to the sources of
scheduled work the Practice's policy names, and registers a resident's
handler of an action only for the component the policy names for it; the
Agent's resident registers its dispatcher for Agent runs and lends the
dispatcher to the Agent's lens alone.  Desk ticks the residents and then
the broker, shows the schedule screens through its one screen slot with
the broker's clock and the source's labels, asks before closing while a
run is in flight, and closes the broker before the residents go.
"""

from __future__ import annotations

import re
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[1]
DESK = REPO_ROOT / "akashic" / "tui" / "applets" / "desk" / "desk.f"
SURFACE = REPO_ROOT / "akashic" / "tui" / "applets" / "desk" / "schedule-surface.f"
AGENT_RESIDENT = REPO_ROOT / "akashic" / "tui" / "applets" / "agent" / "resident.f"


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


def test_desk_opens_the_broker_and_hosts_no_dispatcher() -> None:
    source = _source()
    assert "SBRK-SIZE CMP-FIELD: _DESK-BROKER" in source
    for word in ("ADISP", "ARUNTIME", "ATOOLG", "DSAG", "schedule-agent.f"):
        assert word not in source, word
    init = _definition(source, "_DESK-SCHEDULES-INIT")
    assert "SBRK-INIT" in init
    assert "DBSVC" not in source
    interop = _definition(source, "_DESK-INTEROP-INIT")
    _in_order(interop, "_DESK-SCHEDULES-INIT", "_DESK-SERVICE-TABLE-SETUP")


def test_a_residents_handler_is_registered_as_the_policy_allows() -> None:
    source = _source()
    make = _definition(source, "_DESK-RESIDENT-MAKE")
    assert "['] _DESK-RESIDENT-HANDLER R> RACT.HANDLER-XT !" in make
    hook = _definition(source, "_DESK-RESIDENT-HANDLER")
    _in_order(hook, "_DESK-BROKER SBRK-VALID?", "RACT.INSTANCE @ CINST-DESC",
              "_DESK-BROKER SBRK-HANDLER-", "_DESK-POLICY-HANDLER?",
              "SDSP-S-REFUSED", "_DESK-BROKER SBRK-HANDLER+")
    policy = _definition(source, "_DESK-POLICY-HANDLER?")
    _in_order(policy, "DESK-PRACTICE-POLICY", "PPOL-HANDLERS",
              "PPOL-HANDLER.ACTION", "PPOL-HANDLER.COMPONENT")
    resident = _source(AGENT_RESIDENT)
    _in_order(_definition(resident, "_AGRS-DISPATCH-OPEN"), "ADISP-INIT",
              "ADISP-HANDLER-INIT", "SACT-AGENT-RUN", "RES-HANDLER!")
    _in_order(_definition(resident, "_AGRS-CLOSE"), "SACT-AGENT-RUN 0",
              "RES-HANDLER!", "ADISP-FINI", "ARUNTIME-FREE")


def test_scheduled_runs_follow_the_residents_each_tick() -> None:
    tick = _definition(_source(), "DESK-TICK-CB")
    _in_order(tick, "_DESK-RESIDENTS-TICK", "_DESK-BROKER SBRK-TICK",
              "_DESK-SCREENS-TICK", "_DESK-HOST AHOST-TICK")
    resident_tick = _definition(_source(AGENT_RESIDENT), "_AGRS-TICK")
    _in_order(resident_tick, "ARUNTIME-PUMP", "ADISP-PUMP")


def test_desk_closes_the_broker_before_the_residents() -> None:
    source = _source()
    fini = _definition(source, "_DESK-SCHEDULES-FINI")
    assert "_DESK-BROKER SBRK-FINI" in fini
    quiesced = _definition(source, "_DESK-INTEROP-FINI-QUIESCED")
    _in_order(quiesced, "_DESK-SCHEDULES-FINI", "_DESK-RESIDENTS-CLOSE",
              "_DESK-BUS @ ?DUP IF CBUS-FREE")


def test_the_brokers_client_goes_to_the_policys_sources() -> None:
    source = _source()
    setup = _definition(source, "_DESK-SERVICE-TABLE-SETUP")
    _in_order(setup, "_DESK-SCHEDULE-CLIENT$ _DESK-OWN",
              "['] _DESK-SBRK-CLIENT@", "_DESK-LENDING-SETUP")
    sources = _definition(source, "_DESK-LEND-SOURCES")
    _in_order(sources, "DESK-PRACTICE-POLICY", "PPOL-SOURCES",
              "_DESK-SCHEDULE-CLIENT$", "_DESK-LEND+")


def test_the_dispatcher_goes_to_the_agent_alone() -> None:
    # The Agent's resident exports it to its own component, with no flag
    # that would share it; Desk's registry names none of the Agent's ids.
    resident = _source(AGENT_RESIDENT)
    assert re.search(
        r"_AGRS-DISPATCH\$ ' _AGRS-DISPATCH@ 0 4 _AGRS-EXPORTS RES-EXPORT!", resident
    )
    assert "ADISP-VALID?" in _definition(resident, "_AGRS-DISPATCH@")
    assert "org.akashic.agent" not in _source()


def test_the_schedule_screens_share_desks_screen_slot() -> None:
    source = _source()
    surface = _source(SURFACE)
    assert "LST-NEW" in surface
    for word in ("APT1", "PT-", "RICH", "DRW-"):
        assert not re.search(rf"(?<![\w-]){re.escape(word)}", surface), word

    service = _definition(source, "_DESK-SCREEN-SERVICE")
    _in_order(service, "SBXS-OVERLAY?", "SBXS-SERVICE", "SBRK-NOW SWAP SCHS-SERVICE")
    tick = _definition(source, "_DESK-SCREENS-TICK")
    _in_order(tick, "_DESK-SCREEN-ID @ IF _DESK-SCREEN-SERVICE EXIT THEN",
              "SBOX-CAPABILITY-ASK", "SBRK-ASKING")
    assert "PRM-ACTIVE?" in tick
    box = _definition(source, "_DESK-OVERLAY-BOX")
    assert "SCHS-OVERLAY? IF SCHS-BOX" in box

    shortcut = _definition(source, "_DESK-SHORTCUT?")
    assert re.search(
        r"112\s+_DESK-ALT\?\s+IF\s+DROP\s+_DESK-SHOW-SCHEDULE-PERMISSIONS", shortcut
    )
    assert re.search(r"113\s+_DESK-ALT\?\s+IF\s+DROP\s+ASHELL-QUIT", shortcut)
    permissions = _definition(source, "_DESK-SHOW-SCHEDULE-PERMISSIONS")
    assert "_DESK-BROKER ['] SBRK-LABEL _DESK-BROKER" in permissions


def test_a_close_asks_first_while_a_run_is_in_flight() -> None:
    source = _source()
    close = _definition(source, "DESK-REQUEST-CLOSE-CB")
    _in_order(close, "_DESK-SHUTDOWN-ARMED @ 0 _DESK-SHUTDOWN-ARMED !",
              "_DESK-BROKER SBRK-ACTIVE?", "_DESK-SHOW-SHUTDOWN-QUESTION APP-CLOSE-D-DEFER",
              "AHOST-REQUEST-CLOSE-ALL")
    confirmed = _definition(source, "_DESK-SHUTDOWN-CONFIRMED")
    _in_order(confirmed, "-1 _DESK-SHUTDOWN-ARMED !", "ASHELL-QUIT")
    question = _definition(source, "_DESK-SHOW-SHUTDOWN-QUESTION")
    assert "['] _DESK-SHUTDOWN-CONFIRMED" in question
    assert "SCHS-SHUTDOWN-BIND" in question
