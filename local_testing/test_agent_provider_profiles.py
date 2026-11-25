#!/usr/bin/env python3
"""The profiles that put the Anthropic provider in front of a person.

agent-providers-ui runs the Agent with a choice of providers, Anthropic
first and OpenAI second, which its run settings switch between.
anthropic-live runs one tool turn and a follow-up against the real API; it
is opt-in, needs a network card and an API key, and only a person runs it.
Its key comes from the environment of the smoke command, which writes it
into the buffer the guest names and into nothing else: these checks run no
machine, and cover how the command finds the key and hands it over.
"""

from __future__ import annotations

import pytest

import akashic_tui
from akashic_tui import PROFILES, dependency_closure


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
