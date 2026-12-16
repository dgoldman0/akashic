#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A choice of providers, switched from the Agent's run settings.

The Agent's runtime runs one provider port.  A choice (provider-choice.f)
is a provider source made of other sources, each under a label, whose
provider runs the one the user picks; the runtime switches it between
runs (ARUNTIME-PROVIDER!), and the run settings show the choice as their
first field.  These tests build the choice the Agent offers, Anthropic's
source and OpenAI's API-key source, with the Anthropic source's transport
replaced by the scripted double of test_anthropic_provider.py.  They check
that the choice's port carries the chosen provider's identity, account and
settings; that each provider keeps its own key across a switch; that a
switch waits for the active run; that a whole tool turn runs through the
choice, the turn's tools in each request, and replays after switching away
and back; and that the settings view shows the Provider field above the
chosen provider's own, and switches the provider from it.  No key is real.
"""

from __future__ import annotations

import json

import pytest

from native_forth import NativeForth
from test_anthropic_provider import (
    KEY, PRELUDE as PROVIDER_PRELUDE, http, message_start, queue, requests,
    send, status, stop, text, tool_turn,
)


ANTHROPIC_ID = "org.akashic.agent.anthropic"
OPENAI_ID = "org.akashic.agent.openai.responses"

# The provider test's prelude builds its provider on the double; this one
# keeps the double, the tool catalog and the helpers, and builds the choice.
assert "\nSTACK\n" in PROVIDER_PRELUDE
CHOICE_PRELUDE = PROVIDER_PRELUDE.replace("\nSTACK\n", "\n", 1) + r"""
VARIABLE ASRC  VARIABLE CH  VARIABLE CP  VARIABLE REV
\ The double takes the place of the TLS transport: a bare port with the
\ double's words, opening at once.
: DOUBLE!  ( port -- )
    DUP NIO-INIT >R ['] TX-OPEN R@ NIO.OPEN-XT ! ['] TX-SEND R@ NIO.SEND-XT !
    ['] TX-RECV R@ NIO.RECV-XT ! ['] TX-CLOSE R@ NIO.CLOSE-XT !
    ['] TX-CANCEL R> NIO.CANCEL-XT ! ;
: CHOICE-STACK  ( -- )
    APCH-SOURCE-NEW DROP CH !
    ANTHROPIC-SOURCE-NEW DROP ASRC !
    S" Anthropic" ASRC @ CH @ APCH-ADD DROP
    S" OpenAI" OPENAI-SOURCE-NEW DROP CH @ APCH-ADD DROP
    CH @ APSOURCE-PROVIDER-NEW DROP CP !
    ASRC @ ANTHROPIC-SOURCE-TRANSPORT KDOSTLS.PORT DOUBLE!
    CP @ ARUNTIME-NEW DROP RT !
    GATEWAY @ RT @ ARUNTIME-TOOL-GATEWAY! ;
CHOICE-STACK
: ID.  ( -- ) CP @ DUP APROV.ID-A @ SWAP APROV.ID-U @ TYPE CR ;
: SOURCES.  ( -- )
    RT @ ARUNTIME-MODEL-CONTEXT DUP ACTX.COUNT @ 0 ?DO
        I OVER ACTX-NTH DUP ACTXI.KIND @ ACTX-K-PROVIDER = IF
            ." source " ACTXI-SOURCE-TEXT TYPE CR
        ELSE DROP THEN
    LOOP DROP ;
: BUSY!  ( flag -- ) RT @ ARUNTIME.ACTIVE-RUN ! ;

\ The run settings view, drawn on a screen of its own.
80 24 SCR-NEW SCR-USE
VARIABLE PANEL
RT @ 0 0 20 80 RGN-NEW ARSP-NEW PANEL !
CREATE EV 24 ALLOT
: PRESS  ( code -- ) KEY-T-SPECIAL EV ! EV 8 + ! 0 EV 16 + ! EV PANEL @ WDG-HANDLE DROP ;
: SHOW  ( -- ) PANEL @ ARSP-SYNC DROP SCR-CLEAR RGN-ROOT PANEL @ WDG-DRAW ;
: ROW.  ( row -- )
    ." row " 80 0 DO
        DUP I SCR-GET CELL-CP@ DUP 32 127 WITHIN 0= IF DROP 32 THEN EMIT
    LOOP DROP CR ;
: SCREEN.  ( -- ) SHOW 20 0 DO I ROW. LOOP ;
"""

SUITE = NativeForth(
    ("tui/applets/agent/providers/anthropic/source.f",
     "tui/applets/agent/providers/openai/source.f",
     "tui/applets/agent/runtime.f",
     "tui/applets/agent/widgets/agent-settings.f"),
    system_modules=("networking.f",),
    prelude=tuple(CHOICE_PRELUDE.strip().splitlines()),
)


@pytest.fixture()
def forth():
    return SUITE.shared()


def run(forth, lines: list[str], max_steps: int = 4_000_000_000) -> list[str]:
    output = forth.run(lines, max_steps).decode("utf-8").replace("\r", "")
    assert "??" not in output, output[-3000:]
    return [line for line in output.split("\n") if line.strip()]


def offered(body: bytes) -> list[str]:
    """The names of the tools a request's BODY offers."""

    return [tool["name"] for tool in json.loads(body).get("tools", [])]


def screen(forth, *lines: str) -> list[str]:
    """The settings view's rows after LINES, without trailing spaces."""

    rows = [row[4:].rstrip() for row in run(forth, [*lines, "SCREEN."])
            if row.startswith("row ")]
    assert len(rows) == 20, rows
    return rows


def test_the_choice_runs_the_provider_chosen(forth):
    assert run(forth, [
        "ID.",
        "CP @ APROV-CHOICE CH @ = N. CR",
        "CP @ APROV-RUN-SETTINGS ASRC @ ANTHROPIC-SOURCE-CATALOG ANTMC.SETTINGS = N. CR",
        "CP @ APROV-AUTH ASRC @ ANTHROPIC-SOURCE-AUTH APIKEY-AUTH.PORT = N. CR",
        # The key the masked entry takes goes to the provider chosen.
        "KEY$ RT @ ARUNTIME-AUTH-SET N. RT @ ARUNTIME-AUTH-PRESENT? N. CR",
        "RT @ ARUNTIME.REVISION @ REV !",
        "1 RT @ ARUNTIME-PROVIDER! N. CR",
        "ID.",
        "RT @ ARUNTIME-RUN-SETTINGS N. RT @ ARUNTIME-AUTH-PRESENT? N. CR",
        "RT @ ARUNTIME.REVISION @ REV @ > N. CR",
        # Back to Anthropic, whose key stayed.
        "0 RT @ ARUNTIME-PROVIDER! N. RT @ ARUNTIME-AUTH-PRESENT? N. CR",
        "ID.",
        # No such provider; a run active; the same provider again.
        "2 RT @ ARUNTIME-PROVIDER! N. CR",
        "-1 BUSY! 1 RT @ ARUNTIME-PROVIDER! N. 0 BUSY! CR",
        "RT @ ARUNTIME.REVISION @ REV ! 0 RT @ ARUNTIME-PROVIDER! N.",
        "RT @ ARUNTIME.REVISION @ REV @ = N. CR",
        "ID.",
        # The providers the choice runs have none of their own.
        "CH @ APCH-CHOSEN DUP 0<> N. APROV-CHOICE N. CR",
    ]) == [
        ANTHROPIC_ID, "-1", "-1", "-1",
        "0-1",
        "0",
        OPENAI_ID,
        "00",
        "-1",
        "0-1",
        ANTHROPIC_ID,
        "3",      # ARSET-S-INVALID
        "4",      # ARSET-S-BUSY
        "0-1",
        ANTHROPIC_ID,
        "-10",
    ]


def test_a_turn_runs_through_the_choice_and_replays_after_a_switch(forth):
    run(forth, ["TX-RESET", "KEY$ RT @ ARUNTIME-AUTH-SET DROP"])
    name = tool_turn(forth)
    assert status(forth) == 0
    sent = requests(forth)
    assert len(sent) == 2
    # The turn's tools reach the provider chosen, in each request.
    assert [offered(body) for _, body in sent] == [[name], [name]]
    assert f"x-api-key: {KEY}".encode() in sent[0][0]
    assert b'"signature":"SIG-ONE-abc"' in sent[1][1]
    assert run(forth, ["SOURCES."]) == [f"source {ANTHROPIC_ID}"]

    # Away to OpenAI and back: the next turn sends the run back exactly.
    assert run(forth, ["1 RT @ ARUNTIME-PROVIDER! N. 0 RT @ ARUNTIME-PROVIDER! N. CR"]) == ["00"]
    queue(forth, http(message_start() + text(0, "You are welcome.") + stop("end_turn")))
    assert send(forth, "THANKS$") == 0
    assert status(forth) == 0
    third = requests(forth)[2][1]
    assert offered(third) == [name]
    assert b'"signature":"SIG-ONE-abc"' in third
    assert b'"signature":"SIG-TWO-def"' in third
    assert third.index(b"SIG-TWO-def") < third.index(b'"text":"Thanks"')


def test_the_settings_show_the_provider_first_and_switch_it(forth):
    run(forth, ["0 RT @ ARUNTIME-PROVIDER! DROP", "PANEL @ ARSP-SHOW"])
    rows = screen(forth)
    assert rows[0].strip() == "Run settings"
    assert rows[3].split() == ["Provider", "Anthropic"]
    assert rows[5].split()[:4] == ["Model", "Claude", "Opus", "5.5"]
    assert rows[7].split()[0] == "Reasoning"
    assert rows[9].split()[0] == "Speed"
    assert rows[11].split()[:3] == ["Verbosity", "Not", "supported"]
    assert rows[19].split() == ["Refresh", "catalog", "Close"]
    model_description = rows[14].strip()
    assert model_description

    # Up chooses the provider's field, whose description replaces the model's.
    rows = screen(forth, "KEY-UP PRESS")
    assert rows[14].strip() == (
        "The provider that runs the Agent; each keeps its own key and settings.")

    # Right moves it to OpenAI, which offers no run settings of its own.
    assert run(forth, ["KEY-RIGHT PRESS PANEL @ ARSP.LAST-STATUS @ N. CR", "ID."]) == [
        "0", OPENAI_ID]
    rows = screen(forth)
    assert rows[3].split() == ["Provider", "OpenAI"]
    assert rows[5].strip() == "This provider exposes no run settings."
    assert rows[6].strip().startswith("The provider that runs the Agent")
    assert rows[19].strip() == "Close"
    assert not any(row.split()[:1] == ["Model"] for row in rows)

    # Down has nowhere else to go; a run active refuses the switch.
    run(forth, ["KEY-DOWN PRESS"])
    assert run(forth, ["-1 BUSY! KEY-RIGHT PRESS PANEL @ ARSP.LAST-STATUS @ N. 0 BUSY! CR",
                       "ID."]) == ["4", OPENAI_ID]

    # Right again wraps back to Anthropic, its fields as they were.
    assert run(forth, ["KEY-RIGHT PRESS ID."]) == [ANTHROPIC_ID]
    rows = screen(forth)
    assert rows[3].split() == ["Provider", "Anthropic"]
    assert rows[5].split()[:4] == ["Model", "Claude", "Opus", "5.5"]
    assert rows[14].strip().startswith("The provider that runs the Agent")
    rows = screen(forth, "KEY-DOWN PRESS")
    assert rows[14].strip() == model_description
