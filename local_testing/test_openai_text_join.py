#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""OpenAI's Responses provider shows a poll's text deltas as one event.

One read of a reply can hold more small text deltas than the runtime's
event queue holds, so the provider keeps the text a poll of the stream
brings and posts it as one text event, ahead of any other event that
follows it.  This runs a turn whose reply is 400 short deltas, read 4,096
bytes at a time over the scripted transport double of
test_anthropic_provider.py, and checks that the reply arrives whole and
the run ends.  The fixture is synthetic, and no key is real.
"""

from __future__ import annotations

import json

from native_forth import NativeForth
from test_anthropic_provider import DOUBLE, TURNS, conversation, queue, run, send, status


PRELUDE = DOUBLE + r"""
\ The provider, its API key and the runtime.
CREATE CRED CREDENTIAL-SIZE ALLOT
CREATE AUTH APIKEY-AUTH-SIZE ALLOT
CREATE CFG OPENAI-CONFIG-SIZE ALLOT
VARIABLE PRV  VARIABLE RT
: KEY$  ( -- a u ) S" sk-test-0000" ;
: STACK  ( -- )
    CFG OAIC-INIT CRED CRED-INIT KEY$ CRED CRED-SET DROP
    CRED AUTH APIKEY-AUTH-INIT DROP
    CFG AUTH APIKEY-AUTH.PORT PORT OPENAI-PROVIDER-NEW DROP PRV !
    PRV @ ARUNTIME-NEW DROP RT !
    GATEWAY @ RT @ ARUNTIME-TOOL-GATEWAY! ;
STACK
""" + TURNS

SUITE = NativeForth(
    ("tui/applets/agent/providers/openai/responses.f",
     "tui/applets/agent/runtime.f",
     "security/credential.f",
     "tui/applets/agent/auth/api-key.f"),
    prelude=tuple(PRELUDE.strip().splitlines()),
)


def event(payload: dict) -> str:
    return f"event: {payload['type']}\ndata: {json.dumps(payload)}\n\n"


def reply(*pieces: str) -> bytes:
    body = event({"type": "response.created", "response": {"id": "resp_1"}})
    for piece in pieces:
        body += event({"type": "response.output_text.delta", "response_id": "resp_1",
                       "output_index": 0, "delta": piece})
    body += event({"type": "response.completed", "response": {"id": "resp_1"}})
    data = body.encode()
    head = (f"HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\n"
            f"Content-Length: {len(data)}\r\nConnection: close\r\n\r\n")
    return head.encode() + data


def test_many_small_deltas_in_one_read_arrive_whole():
    forth = SUITE.shared()
    pieces = [f"w{index} " for index in range(400)]
    run(forth, ["4096 TX-CHUNK !"])
    queue(forth, reply(*pieces))
    assert send(forth, "HELLO$") == 0
    assert status(forth) == 0
    assert [row for row in conversation(forth) if row[0] == 2][-1][2] == "".join(pieces)
