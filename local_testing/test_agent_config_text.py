#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A provider configuration's text is sized to its value (config-text.f).

The Anthropic and OpenAI configurations keep their request path, model and
system prompt or instructions in text fields that borrow a literal and own
a copy of anything else, so only memory bounds them.  These checks set a
system prompt and instructions of 40,000 bytes, past the 32 KiB the
configurations once held, and find them whole in the requests the
providers send; set a path and a model longer than the fixed fields were;
take a 253-byte host, the longest a DNS name may have, and refuse one byte
more; and copy a configuration, whose copy keeps text of its own after the
original changes.  The transport is the scripted double of
test_anthropic_provider.py, and no key is real.
"""

from __future__ import annotations

import json

from native_forth import NativeForth
from test_anthropic_provider import (
    DOUBLE, PROVIDER, TURNS, http, message_start, queue, requests, run, send, stop, text)
from test_openai_text_join import PRELUDE as OPENAI_PRELUDE, reply


TEXT = r"""
CREATE BIG 40000 ALLOT  BIG 40000 120 FILL
: BIG$  ( -- a u ) BIG 40000 ;
CREATE HOST 254 ALLOT  HOST 254 97 FILL
CREATE PATH 300 ALLOT  PATH 300 112 FILL  47 PATH C!
: MESSAGES$  ( -- a u ) S" /v1/messages" ;
: OPUS$  ( -- a u ) S" claude-opus-5-5" ;
: ANTHROPIC$  ( -- a u ) S" api.anthropic.com" ;
: RESPONSES$  ( -- a u ) S" /v1/responses" ;
: GPT$  ( -- a u ) S" gpt-5.5" ;
: OPENAI$  ( -- a u ) S" api.openai.com" ;
"""

ANTHROPIC = NativeForth(
    ("tui/applets/agent/providers/anthropic/messages.f",
     "tui/applets/agent/runtime.f",
     "tui/applets/agent/storage/thread-codec.f",
     "security/credential.f",
     "tui/applets/agent/auth/api-key.f"),
    prelude=tuple((DOUBLE + PROVIDER + TURNS + TEXT
                   + "CREATE COPY ANTHROPIC-CONFIG-SIZE ALLOT\n"
                   + ": THE  ( -- config ) PRV @ ANTHROPIC-PROVIDER-CONFIG ;\n"
                   ).strip().splitlines()),
)

OPENAI = NativeForth(
    ("tui/applets/agent/providers/openai/responses.f",
     "tui/applets/agent/runtime.f",
     "security/credential.f",
     "tui/applets/agent/auth/api-key.f"),
    prelude=tuple((OPENAI_PRELUDE + TEXT
                   + "CREATE COPY OPENAI-CONFIG-SIZE ALLOT\n"
                   + ": THE  ( -- config ) PRV @ OPENAI-PROVIDER-CONFIG ;\n"
                   ).strip().splitlines()),
)


def numbers(forth, line: str) -> list[int]:
    """The numbers LINE prints with N., one a word."""
    return [int(word) for word in run(forth, [line.replace(" N.", " N. SPACE") + " CR"]).split()]


def test_a_long_system_prompt_goes_out_whole():
    forth = ANTHROPIC.shared()
    assert numbers(forth, "BIG$ THE ANTC-SYSTEM! N.") == [0]
    queue(forth, http(message_start() + text(0, "Hi") + stop("end_turn")))
    assert send(forth, "HELLO$") == 0
    assert json.loads(requests(forth)[-1][1])["system"] == "x" * 40000


def test_anthropic_text_fits_its_value_and_copies_are_their_own():
    forth = ANTHROPIC.shared()
    assert numbers(forth, "BIG$ THE ANTC-SYSTEM! N.") == [0]
    # A host takes the 253 bytes a DNS name may have, and no more.
    assert numbers(forth, "HOST 253 THE ANTC-HOST! N. HOST 254 THE ANTC-HOST! N."
                          " THE ANTC-HOST NIP N.") == [0, 1, 253]
    assert numbers(forth, "PATH 300 THE ANTC-PATH! N. THE ANTC-PATH NIP N."
                          " BIG 200 THE ANTC-MODEL! N. THE ANTC-MODEL NIP N.") == [0, 300, 0, 200]
    # A copy has text of its own, which outlives the original's.
    assert numbers(forth, "THE COPY ANTC-COPY N. COPY ANTC-SYSTEM NIP N."
                          " COPY ANTC-SYSTEM DROP THE ANTC-SYSTEM DROP <> N.") == [0, 40000, -1]
    assert numbers(forth, "AGENT-INSTRUCTIONS$ THE ANTC-SYSTEM! N."
                          " COPY ANTC-SYSTEM NIP N. COPY ANTC-SYSTEM DROP C@ N."
                          " COPY ANTC-PATH NIP N. COPY ANTC-MODEL NIP N.") == [0, 40000, 120, 300, 200]
    assert numbers(forth, "COPY ANTC-FREE COPY ANTC-SYSTEM NIP N. COPY ANTC-MODEL NIP N.") == [0, 0]
    assert numbers(forth, "MESSAGES$ THE ANTC-PATH! N. OPUS$ THE ANTC-MODEL! N."
                          " ANTHROPIC$ THE ANTC-HOST! N.") == [0, 0, 0]


def test_long_instructions_go_out_whole():
    forth = OPENAI.shared()
    assert numbers(forth, "BIG$ THE OAIC-INSTRUCTIONS! N.") == [0]
    queue(forth, reply("Hi"))
    assert send(forth, "HELLO$") == 0
    assert json.loads(requests(forth)[-1][1])["instructions"] == "x" * 40000


def test_openai_text_fits_its_value_and_copies_are_their_own():
    forth = OPENAI.shared()
    assert numbers(forth, "BIG$ THE OAIC-INSTRUCTIONS! N.") == [0]
    assert numbers(forth, "HOST 253 THE OAIC-HOST! N. HOST 254 THE OAIC-HOST! N."
                          " THE OAIC-HOST NIP N.") == [0, 1, 253]
    assert numbers(forth, "PATH 300 THE OAIC-PATH! N. THE OAIC-PATH NIP N."
                          " BIG 200 THE OAIC-MODEL! N. THE OAIC-MODEL NIP N.") == [0, 300, 0, 200]
    assert numbers(forth, "THE COPY OAIC-COPY N. COPY OAIC-INSTRUCTIONS NIP N."
                          " COPY OAIC-INSTRUCTIONS DROP THE OAIC-INSTRUCTIONS DROP <> N.") == [0, 40000, -1]
    assert numbers(forth, "0 0 THE OAIC-INSTRUCTIONS! N."
                          " COPY OAIC-INSTRUCTIONS NIP N. COPY OAIC-INSTRUCTIONS DROP C@ N.") == [0, 40000, 120]
    assert numbers(forth, "COPY OAIC-FREE COPY OAIC-INSTRUCTIONS NIP N. COPY OAIC-PATH NIP N.") == [0, 0]
    assert numbers(forth, "RESPONSES$ THE OAIC-PATH! N. GPT$ THE OAIC-MODEL! N."
                          " OPENAI$ THE OAIC-HOST! N.") == [0, 0, 0]
