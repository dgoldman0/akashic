#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Each remote provider offers its model exactly the turn's tools.

The runtime puts a turn's tool gateway on the turn (ATURN.TOOL-GATEWAY):
its own for a chat turn, and none for a run in a conversation of its own,
such as a scheduled run, which agent/dispatch.f starts with
ARUNTIME-RUN-START.  These tests run Anthropic's Messages provider and
OpenAI's Responses provider over the scripted transport double of
test_anthropic_provider.py, each on a runtime of its own with that test's
catalog of one capability, and read the requests they send.

A chat turn with the gateway sends the catalog with its first request and
with the continuation after the tool's result.  A turn without one sends
no tools and no tool choice, and a call its model makes anyway names no
tool on offer: each provider answers it with an error result of its own,
which the model reads, and the run goes on.  A run started with
ARUNTIME-RUN-START sends no tools while the chat's gateway is set; its
authority is compiled as Desk's broker compiles it (test_agent_dispatch.py).
A turn whose catalog gives two capabilities one wire name does not start,
and one of 101 capabilities, past the 64 the gateway's catalog once held,
is offered whole.  A result of 100,000 bytes, past the 4 KiB and 32 KiB
that once bounded a result, reaches the model whole, and so does a list of
4,096 numbers, the most a list holds, past the 64 children the JSON codec
once took.  Every fixture is synthetic, and no key is real.
"""

from __future__ import annotations

import json

import pytest

from native_forth import NativeForth
from test_agent_dispatch import AUTHORITY
from test_anthropic_provider import (
    DOUBLE, TURNS, conversation, http, message_start, queue, requests, run,
    send, status, stop, text, tool_use, wire_name,
)


PRELUDE = DOUBLE + r"""
\ Both providers on the double, with one key, each on a runtime of its
\ own that holds the catalog's gateway.  RT is the runtime the turn words
\ drive.
CREATE CRED CREDENTIAL-SIZE ALLOT
CREATE AUTH APIKEY-AUTH-SIZE ALLOT
CREATE A-CFG ANTHROPIC-CONFIG-SIZE ALLOT
CREATE O-CFG OPENAI-CONFIG-SIZE ALLOT
VARIABLE PRV  VARIABLE RT  VARIABLE A-RT  VARIABLE O-RT
: STACKS  ( -- )
    CRED CRED-INIT S" sk-test-0000" CRED CRED-SET DROP
    CRED AUTH APIKEY-AUTH-INIT DROP
    A-CFG ANTC-INIT A-CFG AUTH APIKEY-AUTH.PORT PORT ANTHROPIC-PROVIDER-NEW DROP
    ARUNTIME-NEW DROP A-RT !
    O-CFG OAIC-INIT O-CFG AUTH APIKEY-AUTH.PORT PORT OPENAI-PROVIDER-NEW DROP
    ARUNTIME-NEW DROP O-RT !
    GATEWAY @ A-RT @ ARUNTIME-TOOL-GATEWAY!
    GATEWAY @ O-RT @ ARUNTIME-TOOL-GATEWAY! ;
STACKS
: ANTHROPIC  ( -- ) A-RT @ RT ! ;
: OPENAI  ( -- ) O-RT @ RT ! ;
\ The chat turn's tools: the catalog's gateway, or none.
: TOOLS-ON  ( -- ) GATEWAY @ RT @ ARUNTIME-TOOL-GATEWAY! ;
: TOOLS-OFF  ( -- ) 0 RT @ ARUNTIME-TOOL-GATEWAY! ;
""" + TURNS + AUTHORITY + r"""
300000 A-TIME !  4096 A-DISC !
VARIABLE CV2
: NEWS$  ( -- a u ) S" Summarize the news." ;
\ Starts a run of NEWS$ in a conversation of its own, under authority as
\ Desk's broker compiles it, and lets it finish; then takes its end and
\ frees its conversation.
: ALONE  ( -- )
    AUTHORITY ACONV-NEW DROP CV2 !
    NEWS$ 0 0 5 0 CV2 @ AM @ RT @ ARUNTIME-RUN-START ." start " N. CR 0 AM !
    SETTLE
    ." ended " RT @ ARUNTIME-RUN-ENDED? N. CR
    RT @ ARUNTIME-RUN-TAKE ." took " N. ." :" N. CR ACONV-FREE ;

\ A second component with two capabilities whose ids differ only past
\ the 55 bytes a wire name keeps, and whose FNV-1a hashes are the same
\ (TWIN_IDS), so the two share one wire name.
: TWIN-A$  ( -- a u ) S" org.akashic.test.twin.ttttttttttttttttttttttttttttttttt.963065" ;
: TWIN-B$  ( -- a u ) S" org.akashic.test.twin.ttttttttttttttttttttttttttttttttt.1041300" ;
CREATE TWIN COMP-DESC ALLOT
CREATE TWIN-CAPS CAP-DESC 2 * ALLOT
VARIABLE TWIN-INST
: TWIN-CAP  ( index -- cap ) CAP-DESC * TWIN-CAPS + ;
: TWINS  ( -- )
    CAPABILITY 0 TWIN-CAP CAP-DESC CMOVE  CAPABILITY 1 TWIN-CAP CAP-DESC CMOVE
    TWIN-A$ 0 TWIN-CAP CAP.ID-U ! 0 TWIN-CAP CAP.ID-A !
    TWIN-B$ 1 TWIN-CAP CAP.ID-U ! 1 TWIN-CAP CAP.ID-A !
    COMPONENT TWIN COMP-DESC CMOVE
    S" org.akashic.test.twin" TWIN COMP.ID-U ! TWIN COMP.ID-A !
    0 TWIN-CAP TWIN COMP.CAPS-A ! 2 TWIN COMP.CAPS-N !
    TWIN REGISTRY @ CREG-TYPE+ ." type " N. CR
    TWIN CINST-NEW DROP TWIN-INST ! TWIN-INST @ REGISTRY @ CREG-INST+ ." inst " N. CR
    ." valid " GATEWAY @ ATOOLG-WIRE-NAMES-VALID? N. CR ;

\ Two components of fifty capabilities each, copies of the catalog's with
\ ids of their own, past the 64 the gateway's catalog once held.
50 CONSTANT HALF
VARIABLE MANY-CAPS  VARIABLE MANY-IDS  VARIABLE MANY-U
CREATE MANY-A COMP-DESC ALLOT  CREATE MANY-B COMP-DESC ALLOT
: MANY-CAP  ( i -- cap ) CAP-DESC * MANY-CAPS @ + ;
: MANY-ID  ( i -- a ) 32 * MANY-IDS @ + ;
: MANY-PREFIX$  ( -- a u ) S" org.akashic.test.many." ;
: MANY-COMP  ( desc first -- )
    >R COMPONENT OVER COMP-DESC CMOVE
    R@ MANY-CAP OVER COMP.CAPS-A ! HALF OVER COMP.CAPS-N !
    R> IF S" org.akashic.test.many-b" ELSE S" org.akashic.test.many-a" THEN
    ROT DUP >R COMP.ID-U ! R@ COMP.ID-A !
    R@ REGISTRY @ CREG-TYPE+ THROW
    R> CINST-NEW THROW REGISTRY @ CREG-INST+ THROW ;
: MANY  ( -- )
    HALF 2* CAP-DESC * ALLOCATE THROW MANY-CAPS !
    HALF 2* 32 * ALLOCATE THROW MANY-IDS !
    HALF 2* 0 DO
        CAPABILITY I MANY-CAP CAP-DESC CMOVE
        MANY-PREFIX$ I MANY-ID SWAP CMOVE
        I NUM>STR DUP MANY-U ! I MANY-ID MANY-PREFIX$ NIP + SWAP CMOVE
        I MANY-ID I MANY-CAP CAP.ID-A ! MANY-PREFIX$ NIP MANY-U @ + I MANY-CAP CAP.ID-U !
    LOOP
    MANY-A 0 MANY-COMP MANY-B HALF MANY-COMP
    ." tools " GATEWAY @ ATOOLG-REFRESH N. GATEWAY @ ATOOLG-TOOL-N N. CR ;

\ A capability whose result is BIG-U bytes of text, past the 4 KiB and
\ 32 KiB that once bounded a result on its way to the model; its output
\ schema takes a string of any length.
100000 CONSTANT BIG-U
VARIABLE BIG-TEXT  BIG-U ALLOCATE THROW BIG-TEXT !  BIG-TEXT @ BIG-U 114 FILL
CREATE BIG COMP-DESC ALLOT  CREATE BIG-CAP CAP-DESC ALLOT  CREATE BIG-OUT CS-SIZE ALLOT
: BIG-HANDLER  ( request instance -- status )
    DROP 1 HITS +!
    BIG-TEXT @ BIG-U ROT CBR.RESULT CV-STRING! IF CBUS-S-FAILED ELSE CBUS-S-OK THEN ;
: BIG-TOOL  ( -- )
    CAPABILITY BIG-CAP CAP-DESC CMOVE
    S" test.big.read" BIG-CAP CAP.ID-U ! BIG-CAP CAP.ID-A !
    ['] BIG-HANDLER BIG-CAP CAP.HANDLER-XT !
    BIG-OUT CS-INIT CV-T-STRING BIG-OUT CS-ALLOW! BIG-OUT BIG-CAP CAP.OUT-SCHEMA !
    COMPONENT BIG COMP-DESC CMOVE
    S" org.akashic.test.big" BIG COMP.ID-U ! BIG COMP.ID-A !
    BIG-CAP BIG COMP.CAPS-A ! 1 BIG COMP.CAPS-N !
    BIG REGISTRY @ CREG-TYPE+ THROW BIG CINST-NEW THROW REGISTRY @ CREG-INST+ THROW
    ." wire " BIG-CAP WIRE-NAME ATOOL-WIRE-NAME-CAPACITY ATOOL-WIRE-NAME DROP
    WIRE-NAME SWAP TYPE CR ;

\ A capability whose result is a list of NUMS-N numbers, the most a list
\ holds (CV-MAX-CONTAINER-LEN), past the 64 children the JSON codec once
\ took and turned to null.
CV-MAX-CONTAINER-LEN CONSTANT NUMS-N
CREATE NUMS COMP-DESC ALLOT  CREATE NUMS-CAP CAP-DESC ALLOT
CREATE NUMS-OUT CS-SIZE ALLOT  CREATE NUMS-ITEM CS-SIZE ALLOT
: NUMS-HANDLER  ( request instance -- status )
    DROP 1 HITS +!
    CBR.RESULT DUP NUMS-N SWAP CV-LIST! IF DROP CBUS-S-FAILED EXIT THEN
    NUMS-N 0 ?DO I OVER I SWAP CV-LIST-NTH CV-INT! LOOP DROP CBUS-S-OK ;
: NUMS-TOOL  ( -- )
    CAPABILITY NUMS-CAP CAP-DESC CMOVE
    S" test.nums.read" NUMS-CAP CAP.ID-U ! NUMS-CAP CAP.ID-A !
    ['] NUMS-HANDLER NUMS-CAP CAP.HANDLER-XT !
    NUMS-ITEM CS-INIT CV-T-INT NUMS-ITEM CS-ALLOW!
    NUMS-OUT CS-INIT CV-T-LIST NUMS-OUT CS-ALLOW! NUMS-N NUMS-OUT CS-MAX-LEN!
    NUMS-ITEM NUMS-OUT CS.ITEM !  NUMS-OUT NUMS-CAP CAP.OUT-SCHEMA !
    COMPONENT NUMS COMP-DESC CMOVE
    S" org.akashic.test.nums" NUMS COMP.ID-U ! NUMS COMP.ID-A !
    NUMS-CAP NUMS COMP.CAPS-A ! 1 NUMS COMP.CAPS-N !
    NUMS REGISTRY @ CREG-TYPE+ THROW NUMS CINST-NEW THROW REGISTRY @ CREG-INST+ THROW
    ." wire " NUMS-CAP WIRE-NAME ATOOL-WIRE-NAME-CAPACITY ATOOL-WIRE-NAME DROP
    WIRE-NAME SWAP TYPE CR ;
"""

SUITE = NativeForth(
    ("tui/applets/agent/providers/anthropic/messages.f",
     "tui/applets/agent/providers/openai/responses.f",
     "tui/applets/agent/runtime.f",
     "security/credential.f",
     "tui/applets/agent/auth/api-key.f"),
    prelude=tuple(PRELUDE.strip().splitlines()),
)

PROVIDERS = ("anthropic", "openai")
TWIN_IDS = (b"org.akashic.test.twin." + b"t" * 33 + b".963065",
            b"org.akashic.test.twin." + b"t" * 33 + b".1041300")


def fnv1a32(data: bytes) -> int:
    value = 2166136261
    for byte in data:
        value = ((value ^ byte) * 16777619) & 0xFFFFFFFF
    return value


@pytest.fixture()
def forth():
    return SUITE.shared()


def use(forth, provider: str) -> None:
    run(forth, [provider.upper()])


# OpenAI's Responses stream: a reply's text, and a function call.

def oai_event(payload: dict) -> str:
    return f"event: {payload['type']}\ndata: {json.dumps(payload)}\n\n"


def oai_response(*items: str) -> bytes:
    body = oai_event({"type": "response.created", "response": {"id": "resp_1"}})
    body += "".join(items)
    body += oai_event({"type": "response.completed", "response": {"id": "resp_1"}})
    data = body.encode()
    head = (f"HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\n"
            f"Content-Length: {len(data)}\r\nConnection: close\r\n\r\n")
    return head.encode() + data


def oai_text(piece: str) -> str:
    return oai_event({"type": "response.output_text.delta", "response_id": "resp_1",
                      "output_index": 0, "delta": piece})


def oai_call(name: str) -> str:
    return oai_event({"type": "response.output_item.done", "response_id": "resp_1",
                      "output_index": 0, "item": {
                          "type": "function_call", "id": "fc_1", "call_id": "call_1",
                          "name": name, "arguments": '{"value":"buy milk"}'}})


def reply(provider: str, words: str = "Done.") -> bytes:
    if provider == "anthropic":
        return http(message_start() + text(0, words) + stop("end_turn"))
    return oai_response(oai_text(words))


def call(provider: str, name: str) -> bytes:
    if provider == "anthropic":
        return http(message_start() + tool_use(0, "toolu_01", name, '{"value":"buy milk"}')
                    + stop("tool_use"))
    return oai_response(oai_call(name))


def bodies(forth) -> list[dict]:
    return [json.loads(body) for _, body in requests(forth)]


def offered(provider: str, body: dict) -> list[str]:
    """The names of the tools BODY offers; asserts that a body offering
    none carries no tool choice and no other tool setting."""

    if "tools" not in body:
        assert "tool_choice" not in body and "parallel_tool_calls" not in body, body
        return []
    if provider == "anthropic":
        assert body["tool_choice"] == {"type": "auto"}
    else:
        assert "tool_choice" not in body
        assert body["parallel_tool_calls"] is False
    return [tool["name"] for tool in body["tools"]]


def hits(forth) -> int:
    return int(run(forth, ["HITS @ N. CR"]).split()[-1])


@pytest.mark.parametrize("provider", PROVIDERS)
def test_a_chat_turn_offers_the_gateways_tools_in_every_request(forth, provider):
    use(forth, provider)
    name = wire_name(forth)
    queue(forth, call(provider, name), reply(provider))
    assert send(forth, "CAPTURE$") == 0
    assert status(forth) == 0
    first, second = bodies(forth)
    assert offered(provider, first) == [name]
    # The continuation after the tool's result offers them again.
    assert offered(provider, second) == [name]
    assert hits(forth) == 1


@pytest.mark.parametrize("provider", PROVIDERS)
def test_a_turn_without_a_gateway_offers_no_tools(forth, provider):
    use(forth, provider)
    run(forth, ["TOOLS-OFF"])
    queue(forth, reply(provider, "Hello."))
    assert send(forth, "HELLO$") == 0
    assert status(forth) == 0
    (body,) = bodies(forth)
    assert offered(provider, body) == []
    # The next turn with the gateway offers them again.
    run(forth, ["TOOLS-ON"])
    queue(forth, reply(provider, "Hello again."))
    assert send(forth, "HELLO$") == 0
    assert offered(provider, bodies(forth)[1]) == [wire_name(forth)]


def error_result(provider: str, body: dict) -> dict:
    """The error result the continuation BODY sends for the call."""

    if provider == "anthropic":
        (result,) = body["messages"][2]["content"]
        return {"id": result["tool_use_id"], "output": result["content"],
                "error": result.get("is_error", False)}
    (result,) = [item for item in body["input"]
                 if item.get("type") == "function_call_output"]
    return {"id": result["call_id"], "output": result["output"], "error": True}


@pytest.mark.parametrize("provider", PROVIDERS)
def test_a_call_without_a_gateway_names_no_tool_and_the_run_goes_on(forth, provider):
    use(forth, provider)
    run(forth, ["TOOLS-OFF"])
    queue(forth, call(provider, wire_name(forth)), reply(provider))
    assert send(forth, "CAPTURE$") == 0
    assert status(forth) == 0
    first, second = bodies(forth)
    assert offered(provider, first) == [] and offered(provider, second) == []
    assert error_result(provider, second) == {
        "id": "toolu_01" if provider == "anthropic" else "call_1",
        "output": "No tool of that name is available.", "error": True}
    assert hits(forth) == 0
    assert [row for row in conversation(forth) if row[0] == 2][-1][2].endswith("Done.")


@pytest.mark.parametrize("provider", PROVIDERS)
def test_a_run_in_its_own_conversation_offers_no_tools(forth, provider):
    use(forth, provider)
    queue(forth, reply(provider, "The news."))
    lines = run(forth, ["ALONE"]).split("\n")
    assert "start 0" in lines and "ended -1" in lines and "took 0:0" in lines, lines
    (body,) = bodies(forth)
    assert offered(provider, body) == []
    # The chat's gateway stayed, and its next turn offers it.
    queue(forth, reply(provider, "Hello."))
    assert send(forth, "HELLO$") == 0
    assert offered(provider, bodies(forth)[1]) == [wire_name(forth)]


@pytest.mark.parametrize("provider", PROVIDERS)
def test_a_catalog_with_a_shared_wire_name_does_not_start(forth, provider):
    first, second = TWIN_IDS
    assert first[:55] == second[:55] and fnv1a32(first) == fnv1a32(second)
    assert run(forth, ["TWIN-A$ TYPE CR", "TWIN-B$ TYPE CR"]).split() == [
        first.decode(), second.decode()]
    use(forth, provider)
    assert run(forth, ["TWINS"]).split("\n")[:3] == ["type 0", "inst 0", "valid 0"]
    assert send(forth, "CAPTURE$") == 7        # ANTR-S-TOOL, OAIR-S-TOOL
    assert run(forth, ["TX-OPENS @ N. CR"]).split()[-1] == "0"
    # Without the gateway the turn runs.
    run(forth, ["TOOLS-OFF", "ARUN-S-IDLE RT @ ARUNTIME.STATUS !"])
    queue(forth, reply(provider, "Hello."))
    assert send(forth, "HELLO$") == 0
    assert offered(provider, bodies(forth)[0]) == []


@pytest.mark.parametrize("provider", PROVIDERS)
def test_a_catalog_past_sixty_four_capabilities_is_offered_whole(forth, provider):
    use(forth, provider)
    assert run(forth, ["MANY"]).split("\n")[0] == "tools 0101"
    queue(forth, reply(provider, "Hello."))
    assert send(forth, "HELLO$") == 0
    names = offered(provider, bodies(forth)[0])
    assert len(names) == 101 and len(set(names)) == 101


@pytest.mark.parametrize("provider", PROVIDERS)
def test_a_result_past_the_old_buffers_reaches_the_model_whole(forth, provider):
    use(forth, provider)
    name = run(forth, ["BIG-TOOL"]).split("wire ")[1].split()[0]
    queue(forth, call(provider, name), reply(provider))
    assert send(forth, "CAPTURE$") == 0
    assert status(forth) == 0
    body = bodies(forth)[1]
    if provider == "anthropic":
        output = body["messages"][2]["content"][0]["content"]
    else:
        output = next(item for item in body["input"]
                      if item.get("type") == "function_call_output")["output"]
    assert output == '"' + "r" * 100_000 + '"'
    assert hits(forth) == 1


def tool_output(provider: str, body: dict) -> str:
    """The text of the one tool result the continuation BODY sends."""

    if provider == "anthropic":
        return body["messages"][2]["content"][0]["content"]
    return next(item for item in body["input"]
                if item.get("type") == "function_call_output")["output"]


@pytest.mark.parametrize("provider", PROVIDERS)
def test_a_list_of_the_formats_bound_reaches_the_model(forth, provider):
    use(forth, provider)
    name = run(forth, ["NUMS-TOOL"]).split("wire ")[1].split()[0]
    queue(forth, call(provider, name), reply(provider))
    assert send(forth, "CAPTURE$") == 0
    assert status(forth) == 0
    assert json.loads(tool_output(provider, bodies(forth)[1])) == list(range(4096))
    assert hits(forth) == 1

