#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The profiles that put the Anthropic provider in front of a person.

agent-providers-ui runs the Agent with a choice of providers, Anthropic
first and OpenAI second, which its run settings switch between.
anthropic-live runs one tool turn and a follow-up against the real API; it
is opt-in, needs a network card and an API key, and only a person runs it.
Its key comes from the environment of the smoke command, which writes it
into the buffer the guest names and into nothing else, and it runs over
the user-mode network, slirp.  These checks run no emulator: they cover how
the command finds the key and hands it over, and that without a key it
stops before it builds an image or makes a network card.  The live check's
own words also run natively, short of anything that needs the key or the
network, so a mistake in them shows here rather than in a paid run.
"""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

import akashic_tui
from akashic_tui import PROFILES, dependency_closure
from native_forth import NativeForth


def test_the_provider_choice_profile_composes_both_sources() -> None:
    profile = PROFILES["agent-providers-ui"]
    closure = set(dependency_closure(profile.roots))
    assert {
        "tui/applets/agent/provider-choice.f",
        "tui/applets/agent/providers/anthropic/source.f",
        "tui/applets/agent/providers/openai/source.f",
        "tui/applets/agent/widgets/agent-settings.f",
    } <= closure
    boot = profile.autoexec
    assert boot.index('S" Anthropic" ANTHROPIC-SOURCE-NEW') < boot.index(
        'S" OpenAI" OPENAI-SOURCE-NEW')
    assert "_boot-choice @ AGENT-SOURCE!" in boot


def test_the_live_check_is_opt_in_and_holds_no_key() -> None:
    profile = PROFILES["anthropic-live"]
    assert profile.requires_network
    assert "ANTHROPIC LIVE PASS" in profile.ready_markers
    assert {"ANTHROPIC LIVE FAIL", "ANTHROPIC LIVE CHECK"} <= set(profile.failure_markers)
    assert "tui/applets/agent/providers/anthropic/source.f" in profile.roots
    # The guest asks for the key in memory and hands it to the runtime as
    # the Agent's masked entry does, then clears the buffer.
    assert "_alc-key _alc-key-u @ _alc-rt @ ARUNTIME-AUTH-SET" in profile.autoexec
    assert "sk-ant" not in profile.autoexec
    assert akashic_tui.ANTHROPIC_KEY_VARIABLE not in profile.autoexec


def _live_definitions() -> list[str]:
    """The live check's definitions: its program short of the lines that
    enter userland, load what the suite has loaded, set up the network and
    run the check."""
    lines = PROFILES["anthropic-live"].autoexec.splitlines()
    end = lines.index("10 64 0 2 IP-SET")
    return [line for line in lines[:end]
            if not line.startswith(("ENTER-USERLAND", "REQUIRE ", '." [akashic]'))]


# The boot volume's driver opens its disk as it loads, and the native machine
# has none; the check's own words name only the places layer, which loads
# ahead of the driver, so the driver's body is left out here.
LIVE = NativeForth(PROFILES["anthropic-live"].roots, system_modules=("networking.f",),
                   replace={"tui/platform/mp64fs-vfs.f": ()})


def test_the_live_check_judges_a_tool_turn_by_its_reply() -> None:
    """A turn that used a tool ends with the tool's result: the runtime opens
    the reply as the turn starts, so the call and result follow it.  The
    check reads the reply, the last assistant message, and keeps the last
    message for the error a failed run reports."""
    out = LIVE.shared().run(_live_definitions() + [
        "_alc-tools _alc-stack",
        "_alc-rt @ ARUNTIME.CONVERSATION @ CONSTANT _t-conv",
        ': _t+  ( role a u -- ) >R >R AMSG-S-COMPLETE 1 R> R> _t-conv ACONV-APPEND',
        '    IF ." APPEND FAIL" CR THEN DROP ;',
        'AROLE-USER S" Use the capture tool once" _t+',
        'AROLE-ASSISTANT S" It is recorded." _t+',
        'AROLE-TOOL S" daybook_task_capture" _t+',
        'AROLE-TOOL S" captured: buy milk" _t+',
        '." REPLY <" _alc-reply. ." >" CR',
        '." LAST <" _alc-last. ." >" CR',
        "_alc-transport.",
    ], 4_000_000_000).decode("utf-8").replace("\r", "")
    assert "??" not in out and "FAIL" not in out, out[-3000:]
    assert "REPLY <It is recorded.>" in out
    assert "LAST <captured: buy milk>" in out
    assert "ANTHROPIC LIVE TRANSPORT error " in out


@pytest.mark.parametrize("value", ["", "sk ant", "sk-ant-é", "sk-ant-\n"])
def test_the_live_check_refuses_what_is_no_key(monkeypatch, value) -> None:
    monkeypatch.setenv(akashic_tui.ANTHROPIC_KEY_VARIABLE, value)
    assert akashic_tui._anthropic_live_key() is None


class Memory:
    def __init__(self) -> None:
        self.writes: list[tuple[int, bytes]] = []

    def load_bytes(self, address: int, data: bytes) -> None:
        self.writes.append((address, bytes(data)))


def test_the_live_check_writes_the_key_where_the_guest_asks(monkeypatch) -> None:
    monkeypatch.setenv(akashic_tui.ANTHROPIC_KEY_VARIABLE, "sk-ant-test-0000")
    key = akashic_tui._anthropic_live_key()
    assert key == b"sk-ant-test-0000"
    memory = Memory()
    assert not akashic_tui._anthropic_live_hand_over(memory, "loading", key)
    assert memory.writes == []
    screen = "ANTHROPIC LIVE KEY AT 2541901 2542413 512 \n"
    assert akashic_tui._anthropic_live_hand_over(memory, screen, key)
    # The key first, then the length the guest waits on.
    assert memory.writes == [
        (2541901, b"sk-ant-test-0000"),
        (2542413, (16).to_bytes(8, "little")),
    ]
    with pytest.raises(ValueError, match="longer than"):
        akashic_tui._anthropic_live_hand_over(
            Memory(), "ANTHROPIC LIVE KEY AT 1 2 8", key)


def _never(*args, **kwargs):
    raise AssertionError("reached a step that needs the key")


def test_the_live_check_without_a_key_stops_before_it_builds(monkeypatch, capsys):
    monkeypatch.delenv(akashic_tui.ANTHROPIC_KEY_VARIABLE, raising=False)
    monkeypatch.setattr(akashic_tui, "build_image", _never)
    monkeypatch.setattr(akashic_tui, "smoke", _never)
    monkeypatch.setattr(sys, "argv", [
        "akashic_tui.py", "smoke", "--profile", "anthropic-live", "--nic", "slirp"])
    assert akashic_tui.main() == 1
    out = capsys.readouterr().out
    assert "Smoke anthropic-live: FAIL" in out and akashic_tui.ANTHROPIC_KEY_VARIABLE in out
    assert akashic_tui._anthropic_live_refusal("openai-source") is None


def test_the_live_smoke_without_a_key_makes_no_network_card(monkeypatch, capsys):
    import nic_backends

    monkeypatch.delenv(akashic_tui.ANTHROPIC_KEY_VARIABLE, raising=False)
    monkeypatch.setattr(nic_backends, "backend_from_spec", _never)
    assert akashic_tui.smoke("anthropic-live", Path("unbuilt.img"), cols=80, rows=24,
                             max_steps=1, timeout=1.0, nic="slirp") is False
    assert "set " + akashic_tui.ANTHROPIC_KEY_VARIABLE in capsys.readouterr().out


def test_the_live_check_takes_the_user_mode_network():
    from nic_backends import SlirpBackend, backend_from_spec

    # Making the backend opens nothing; the session starts it.
    assert isinstance(backend_from_spec("slirp"), SlirpBackend)
