#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""OpenAI's Responses provider, bounded by memory alone.

The provider's event codec (providers/openai/event-codec.f) checks each
event as JSON at its own length and copies its text, arguments, output
item and error message into buffers that grow to what they hold, and the
provider keeps an HTTP error's body the same way.  These tests run turns
over the scripted transport double of test_anthropic_provider.py, with the
provider and runtime of test_openai_text_join.py: a reply whose deltas are
each 35,000 bytes and whose output item, 70,000 bytes of text, comes in an
event past the 64 KiB that JSON-VALID? checks, arrives whole, and its
reasoning item, as large, enters the model context; an error event's
1,000-byte message, and an HTTP error's 6,000-byte body, are shown whole.
Every fixture is synthetic, and no key is real.
"""

from __future__ import annotations

import json

import pytest

from test_anthropic_provider import conversation, context, queue, run, send, status
from test_openai_text_join import SUITE


IDLE, ERROR = 0, 4
PROVIDER_KIND = 4


@pytest.fixture()
def forth():
    return SUITE.shared()


def event(payload: dict) -> str:
    return f"event: {payload['type']}\ndata: {json.dumps(payload)}\n\n"


def stream(*events: str) -> bytes:
    data = "".join(events).encode()
    head = (f"HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\n"
            f"Content-Length: {len(data)}\r\nConnection: close\r\n\r\n")
    return head.encode() + data


def created() -> str:
    return event({"type": "response.created", "response": {"id": "resp_1"}})


def completed() -> str:
    return event({"type": "response.completed", "response": {"id": "resp_1"}})


def delta(piece: str) -> str:
    return event({"type": "response.output_text.delta", "response_id": "resp_1",
                  "output_index": 0, "delta": piece})


def message_done(words: str) -> str:
    return event({"type": "response.output_item.done", "response_id": "resp_1",
                  "output_index": 0, "item": {
                      "type": "message", "id": "msg_1", "role": "assistant",
                      "status": "completed", "content": [
                          {"type": "output_text", "text": words, "annotations": []}]}})


def reasoning_done(content: str) -> str:
    return event({"type": "response.output_item.done", "response_id": "resp_1",
                  "output_index": 0, "item": {
                      "type": "reasoning", "id": "rs_1", "summary": [],
                      "encrypted_content": content}})


def test_a_reply_past_the_old_buffers_arrives_whole(forth):
    first, second = "a" * 35_000, "b" * 35_000
    words = first + second
    sealed = "gAAAA" + "c" * 70_000
    reasoning, item = reasoning_done(sealed), message_done(words)
    assert len(reasoning) > 65_536 and len(item) > 65_536
    queue(forth, stream(created(), reasoning, delta(first), delta(second), item,
                        completed()))
    assert send(forth, "HELLO$") == 0
    assert status(forth) == IDLE
    assert [row for row in conversation(forth) if row[0] == 2][-1][2] == words
    # The reasoning item enters the model context as the API sent it.
    items = [row for row in context(forth) if row[0] == PROVIDER_KIND]
    assert [row[2] for row in items] == ["reasoning"]
    assert sealed in items[0][3]


def test_a_long_error_message_is_shown_whole(forth):
    words = "The model could not finish: " + "x" * 1_000
    queue(forth, stream(created(), event({
        "type": "response.failed", "response": {
            "id": "resp_1", "status": "failed",
            "error": {"code": "server_error", "message": words}}})))
    assert send(forth, "HELLO$") == 0
    assert status(forth) == ERROR
    assert any(words in row[2] for row in conversation(forth))


def test_a_long_http_error_body_is_shown_whole(forth):
    body = json.dumps({"error": {"type": "invalid_request_error",
                                 "message": "Bad request: " + "y" * 6_000}})
    data = body.encode()
    head = (f"HTTP/1.1 400 Bad Request\r\nContent-Type: application/json\r\n"
            f"Content-Length: {len(data)}\r\nConnection: close\r\n\r\n")
    queue(forth, head.encode() + data)
    assert send(forth, "HELLO$") == 0
    assert status(forth) == ERROR
    assert body in [row[2] for row in conversation(forth)]
