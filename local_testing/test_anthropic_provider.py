#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The Anthropic provider running whole turns through the Agent's runtime.

A scripted transport double stands in for api.anthropic.com: each request
the provider opens is served the next canned HTTP response, written here
as server-sent events, and everything the provider sends is captured.  The
runtime runs each turn as the Agent does, with a tool catalog of one
capability and its gateway, approving whatever review asks for.

The checks follow a turn whose first response thinks, says a line and calls
the tool, and whose second, after the tool's result, thinks and answers:
the second request sends the first response's thinking block back byte for
byte, with its tool call and the result; the run's messages enter the model
context as one item; and the next turn sends that run back exactly before
its own prompt.  The conversation snapshot (storage/thread-codec.f) keeps
the item byte for byte, a signature far past 64 KiB included, in a
snapshot more than twice the 256 KiB the codec once allowed.  Other turns
cover several tool calls in one response, one of them to a tool that does
not exist; a fallback mid-response, which drops the declining model's
thinking; a refusal; an overloaded error in the stream; an HTTP 401 with
the API's error object, and an HTTP 400 whose object's message passes the
4 KiB the provider once kept of a body; a reply cut off at its token limit; a stream that
ends early; a stream sent in chunks, as the API sends it; and the request's
head, with its API key, version and betas.

The catalog and the source are checked apart: the models and efforts the
settings offer, a choice writing the configuration, server-side fallback
asked for only of the models that have it, a designation, and the source's
composition.  Every fixture is synthetic; none was recorded from
an account, and no key is real.
"""

from __future__ import annotations

import json
import re

import pytest

from native_forth import NativeForth


KEY = "sk-ant-test-0000"

# The transport double and the tool catalog, which any remote provider
# can run over (test_openai_text_join.py runs OpenAI's), then this
# provider, its key and the runtime, then the words that drive a turn.
DOUBLE = r"""
: N.  ( n -- ) NUM>STR TYPE ;

\ The transport double.  Each open serves the next queued response; what
\ the provider sends is captured, one record a request.
VARIABLE TX-RESP  VARIABLE TX-CAP  VARIABLE TX-RESP-U
CREATE TX-Q 64 CELLS ALLOT  VARIABLE TX-QN  VARIABLE TX-QI
VARIABLE TX-RA  VARIABLE TX-RU  VARIABLE TX-POS
VARIABLE TX-CAP-U  CREATE TX-REQ 64 CELLS ALLOT  VARIABLE TX-RN
VARIABLE TX-OPENS  VARIABLE TX-CANCELS  VARIABLE TX-CHUNK  509 TX-CHUNK !
4194304 CONSTANT TX-MAX
: TX-SLOT  ( index table -- a ) SWAP 2* CELLS + ;
: TX-RESET  ( -- )
    0 TX-QN ! 0 TX-QI ! 0 TX-CAP-U ! 0 TX-RN ! 0 TX-OPENS ! 0 TX-CANCELS !
    0 TX-RESP-U ! ;
: TX-PUSH  ( addr len -- ) TX-QN @ TX-Q TX-SLOT DUP >R CELL+ ! R> ! 1 TX-QN +! ;
: TX-OPEN  ( context -- status )
    DROP TX-QI @ TX-QN @ >= IF NIO-S-FAILED EXIT THEN
    TX-QI @ TX-Q TX-SLOT DUP @ TX-RA ! CELL+ @ TX-RU ! 0 TX-POS !
    1 TX-QI +! 1 TX-OPENS +!
    TX-RN @ TX-REQ TX-SLOT TX-CAP-U @ OVER ! CELL+ 0 SWAP ! 1 TX-RN +!
    NIO-S-OK ;
: TX-SEND  ( buffer length context -- count status )
    DROP TX-CAP-U @ OVER + TX-MAX > IF 2DROP 0 NIO-S-FAILED EXIT THEN
    DUP >R TX-CAP @ TX-CAP-U @ + SWAP CMOVE R@ TX-CAP-U +!
    R@ TX-RN @ 1- TX-REQ TX-SLOT CELL+ +!
    R> NIO-S-OK ;
: TX-RECV  ( buffer capacity context -- count status )
    DROP TX-RU @ TX-POS @ - MIN TX-CHUNK @ MIN
    DUP 0= IF 2DROP 0 NIO-S-EOF EXIT THEN
    >R TX-RA @ TX-POS @ + SWAP R@ CMOVE R@ TX-POS +! R> NIO-S-OK ;
: TX-CLOSE  ( context -- ) DROP ;
: TX-CANCEL  ( context -- ) DROP 1 TX-CANCELS +! ;
CREATE PORT NET-IO-PORT-SIZE ALLOT
: TX-INIT  ( -- )
    PORT NIO-INIT
    ['] TX-OPEN PORT NIO.OPEN-XT ! ['] TX-SEND PORT NIO.SEND-XT !
    ['] TX-RECV PORT NIO.RECV-XT ! ['] TX-CLOSE PORT NIO.CLOSE-XT !
    ['] TX-CANCEL PORT NIO.CANCEL-XT !
    TX-MAX ALLOCATE DROP TX-CAP ! TX-MAX ALLOCATE DROP TX-RESP ! TX-RESET ;
TX-INIT
\ Where the host writes the next response, and its queueing.
: TX-NEXT.  ( -- ) TX-RESP @ TX-RESP-U @ + N. CR ;
: TX-QUEUE  ( length -- ) TX-RESP @ TX-RESP-U @ + OVER TX-PUSH TX-RESP-U +! ;
: TX-REQS.  ( -- )
    ." reqs " TX-CAP @ N. TX-RN @ 0 ?DO
        SPACE I TX-REQ TX-SLOT DUP @ N. ." :" CELL+ @ N.
    LOOP CR ;

\ The tool catalog: daybook.task.capture takes a string and answers
\ "captured: " and it.  It declares no effect, so policy runs it without
\ review, which is the runtime's and the gateway's business, not the
\ provider's.
CREATE COMPONENT COMP-DESC ALLOT
CREATE CAPABILITY CAP-DESC ALLOT
CREATE SCHEMA CS-SIZE ALLOT
CREATE POLICY CPOLICY-SIZE ALLOT
VARIABLE REGISTRY  VARIABLE INSTANCE  VARIABLE BUS  VARIABLE GATEWAY
VARIABLE HITS
CREATE RESULT-TEXT 300 ALLOT
: HANDLER  ( request instance -- status )
    DROP 1 HITS +!
    DUP CBR.ARGS DUP CV-DATA@ SWAP CV-LEN@
    2DUP S" bad" STR-STR= IF
        2DROP >R S" Zone must be a POSIX TZ string" CBUS-S-INVALID R> CBR-ERROR!
        CBUS-S-INVALID EXIT
    THEN >R
    S" captured: " RESULT-TEXT SWAP CMOVE
    RESULT-TEXT 10 + R@ CMOVE
    RESULT-TEXT R> 10 + ROT CBR.RESULT CV-STRING! IF CBUS-S-FAILED ELSE CBUS-S-OK THEN ;
: TOOLS  ( -- )
    SCHEMA CS-INIT CV-T-STRING SCHEMA CS-ALLOW! 256 SCHEMA CS-MAX-LEN!
    COMPONENT COMP-DESC-INIT
    S" org.akashic.test.anthropic" COMPONENT COMP.ID-U ! COMPONENT COMP.ID-A !
    S" 1.0.0" COMPONENT COMP.VERSION-U ! COMPONENT COMP.VERSION-A !
    8 COMPONENT COMP.STATE-SIZE !
    CAPABILITY CAP-DESC-INIT CAP-K-COMMAND CAPABILITY CAP.KIND !
    S" daybook.task.capture" CAPABILITY CAP.ID-U ! CAPABILITY CAP.ID-A !
    S" Capture task" CAPABILITY CAP.TITLE-U ! CAPABILITY CAP.TITLE-A !
    S" Capture a task in Daybook" CAPABILITY CAP.DESC-U ! CAPABILITY CAP.DESC-A !
    SCHEMA CAPABILITY CAP.IN-SCHEMA ! SCHEMA CAPABILITY CAP.OUT-SCHEMA !
    ['] HANDLER CAPABILITY CAP.HANDLER-XT !
    CAPABILITY COMPONENT COMP.CAPS-A ! 1 COMPONENT COMP.CAPS-N !
    POLICY CPOLICY-INIT
    CREG-NEW DROP REGISTRY ! COMPONENT REGISTRY @ CREG-TYPE+ DROP
    COMPONENT CINST-NEW DROP INSTANCE ! INSTANCE @ REGISTRY @ CREG-INST+ DROP
    REGISTRY @ POLICY CBUS-NEW DROP BUS !
    REGISTRY @ BUS @ INSTANCE @ ATOOLG-NEW DROP GATEWAY ! ;
TOOLS
CREATE WIRE-NAME ATOOL-WIRE-NAME-CAPACITY ALLOT
: WIRE.  ( -- )
    ." wire " CAPABILITY WIRE-NAME ATOOL-WIRE-NAME-CAPACITY ATOOL-WIRE-NAME DROP
    WIRE-NAME SWAP TYPE CR ;

"""

PROVIDER = r"""
\ The provider, its API key and the runtime.
CREATE CRED CREDENTIAL-SIZE ALLOT
CREATE AUTH APIKEY-AUTH-SIZE ALLOT
CREATE CFG ANTHROPIC-CONFIG-SIZE ALLOT
VARIABLE PRV  VARIABLE RT
: KEY$  ( -- a u ) S" sk-ant-test-0000" ;
: STACK  ( -- )
    CFG ANTC-INIT CRED CRED-INIT KEY$ CRED CRED-SET DROP
    CRED AUTH APIKEY-AUTH-INIT DROP
    CFG AUTH APIKEY-AUTH.PORT PORT ANTHROPIC-PROVIDER-NEW DROP PRV !
    PRV @ ARUNTIME-NEW DROP RT !
    GATEWAY @ RT @ ARUNTIME-TOOL-GATEWAY! ;
STACK
"""

TURNS = r"""
: PUMP  ( -- )
    8 RT @ ARUNTIME-PUMP DROP 8 BUS @ CBUS-PUMP DROP
    RT @ ARUNTIME.STATUS @ ARUN-S-APPROVAL = IF -1 RT @ ARUNTIME-RESOLVE DROP THEN ;
: SETTLE  ( -- ) 20 0 DO PUMP LOOP 6000 0 DO PUMP RT @ ARUNTIME-BUSY? 0= IF LEAVE THEN LOOP ;
: SEND  ( a u -- ) RT @ ARUNTIME-SEND ." send " N. CR SETTLE ;
: STATUS.  ( -- ) ." status " RT @ ARUNTIME.STATUS @ N. CR ;
: CONV.  ( -- )
    RT @ ARUNTIME.CONVERSATION @ DUP ACONV.COUNT @ 0 ?DO
        I OVER ACONV-NTH ." msg " DUP AMSG.ROLE @ N. ." :" DUP AMSG.STATE @ N.
        ."  <<" AMSG-TEXT TYPE ." >>" CR
    LOOP DROP ;
: CTX.  ( -- )
    RT @ ARUNTIME-MODEL-CONTEXT DUP ACTX.COUNT @ 0 ?DO
        I OVER ACTX-NTH ." item " DUP ACTXI.KIND @ N. ." :" DUP ACTXI.RUN-ID @ N.
        ." :" DUP ACTXI-NAME-TEXT TYPE ."  <<" ACTXI-DATA-TEXT TYPE ." >>" CR
    LOOP DROP ;
: CAPTURE$  ( -- a u ) S" Please capture a milk task" ;
: THANKS$  ( -- a u ) S" Thanks" ;
: HELLO$  ( -- a u ) S" Hello" ;
"""

PRELUDE = DOUBLE + PROVIDER + TURNS

SUITE = NativeForth(
    ("tui/applets/agent/providers/anthropic/messages.f",
     "tui/applets/agent/runtime.f",
     "tui/applets/agent/storage/thread-codec.f",
     "security/credential.f",
     "tui/applets/agent/auth/api-key.f"),
    prelude=tuple(PRELUDE.strip().splitlines()),
)


@pytest.fixture()
def forth():
    return SUITE.shared()


def run(forth, lines: list[str], max_steps: int = 4_000_000_000) -> str:
    output = forth.run(lines, max_steps).decode("utf-8")
    assert "??" not in output, output[-3000:]
    return output.replace("\r", "")


def compact(value) -> str:
    return json.dumps(value, separators=(",", ":"))


def event(payload) -> str:
    return f"event: {payload['type']}\ndata: {compact(payload)}\n\n"


def message_start(model="claude-opus-5-5") -> str:
    return event({"type": "message_start", "message": {
        "id": "msg_01", "type": "message", "role": "assistant", "content": [],
        "model": model, "stop_reason": None, "stop_sequence": None,
        "usage": {"input_tokens": 30, "output_tokens": 1}}})


def thinking(index: int, signature: str, text: str = "") -> str:
    return (
        event({"type": "content_block_start", "index": index,
               "content_block": {"type": "thinking", "thinking": "", "signature": ""}})
        + event({"type": "content_block_delta", "index": index,
                 "delta": {"type": "thinking_delta", "thinking": text}})
        + "event: ping\ndata: {\"type\": \"ping\"}\n\n"
        + event({"type": "content_block_delta", "index": index,
                 "delta": {"type": "signature_delta", "signature": signature}})
        + event({"type": "content_block_stop", "index": index})
    )


def text(index: int, *pieces: str) -> str:
    out = event({"type": "content_block_start", "index": index,
                 "content_block": {"type": "text", "text": ""}})
    for piece in pieces:
        out += event({"type": "content_block_delta", "index": index,
                      "delta": {"type": "text_delta", "text": piece}})
    return out + event({"type": "content_block_stop", "index": index})


def tool_use(index: int, call_id: str, name: str, *pieces: str) -> str:
    out = event({"type": "content_block_start", "index": index, "content_block": {
        "type": "tool_use", "id": call_id, "name": name, "input": {}}})
    for piece in pieces:
        out += event({"type": "content_block_delta", "index": index,
                      "delta": {"type": "input_json_delta", "partial_json": piece}})
    return out + event({"type": "content_block_stop", "index": index})


def fallback(index: int) -> str:
    return (event({"type": "content_block_start", "index": index, "content_block": {
        "type": "fallback", "from": {"model": "claude-opus-5-5"},
        "to": {"model": "claude-opus-5"}, "trigger": {"type": "refusal", "category": "cyber"}}})
        + event({"type": "content_block_stop", "index": index}))


def stop(reason: str, details=None) -> str:
    delta = {"stop_reason": reason, "stop_sequence": None}
    if details is not None:
        delta["stop_details"] = details
    return (event({"type": "message_delta", "delta": delta, "usage": {"output_tokens": 9}})
            + event({"type": "message_stop"}))


def http(body: str, status: str = "200 OK",
         content_type: str = "text/event-stream") -> bytes:
    data = body.encode()
    head = (f"HTTP/1.1 {status}\r\nContent-Type: {content_type}\r\n"
            f"request-id: req_01\r\nContent-Length: {len(data)}\r\n"
            "Connection: close\r\n\r\n")
    return head.encode() + data


def http_chunked(body: str, size: int = 97) -> bytes:
    """BODY as the API streams it: chunked, in pieces of SIZE bytes that
    split events and lines anywhere."""

    data = body.encode()
    head = (b"HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\n"
            b"Transfer-Encoding: chunked\r\nConnection: close\r\n\r\n")
    chunks = b"".join(
        f"{len(data[at:at + size]):x}\r\n".encode() + data[at:at + size] + b"\r\n"
        for at in range(0, len(data), size))
    return head + chunks + b"0\r\n\r\n"


def queue(forth, *responses: bytes) -> None:
    for response in responses:
        address = int(run(forth, ["TX-NEXT."]).split()[0])
        forth.runtime.memory.write_bytes(address, response)
        run(forth, [f"{len(response)} TX-QUEUE"])


def requests(forth) -> list[tuple[bytes, bytes]]:
    """Each captured request's head and body."""

    line = run(forth, ["TX-REQS."]).strip().split("\n")[-1]
    _, base, *pairs = line.split()
    captured = []
    for pair in pairs:
        offset, length = (int(part) for part in pair.split(":"))
        raw = forth.runtime.memory.read_bytes(int(base) + offset, length)
        head, _, body = raw.partition(b"\r\n\r\n")
        captured.append((head, body))
    return captured


def wire_name(forth) -> str:
    return run(forth, ["WIRE."]).strip().split()[-1]


ITEM = re.compile(r"^item (\d+):(\d+):(\S*) <<(.*)>>$")
MESSAGE = re.compile(r"^msg (\d+):(\d+) <<(.*)>>$")


def context(forth) -> list[tuple[int, int, str, str]]:
    rows = []
    for line in run(forth, ["CTX."]).split("\n"):
        match = ITEM.match(line)
        if match:
            rows.append((int(match.group(1)), int(match.group(2)), match.group(3),
                         match.group(4)))
    return rows


def conversation(forth) -> list[tuple[int, int, str]]:
    rows = []
    for line in run(forth, ["CONV."]).split("\n"):
        match = MESSAGE.match(line)
        if match:
            rows.append((int(match.group(1)), int(match.group(2)), match.group(3)))
    return rows


def send(forth, word: str) -> int:
    output = run(forth, [f"{word} SEND"])
    return int(re.search(r"send (\d+)", output).group(1))


def status(forth) -> int:
    return int(run(forth, ["STATUS."]).split()[-1])


PROVIDER_KIND, MESSAGE_KIND, CALL_KIND, RESULT_KIND = 4, 1, 2, 3
IDLE, ERROR = 0, 4


def run_item(forth) -> dict:
    items = [row for row in context(forth) if row[0] == PROVIDER_KIND]
    assert items, context(forth)
    return json.loads(items[-1][3])


def tool_turn(forth, signature_one="SIG-ONE-abc", signature_two="SIG-TWO-def"):
    name = wire_name(forth)
    queue(forth,
          http(message_start() + thinking(0, signature_one)
               + text(1, "Let me ", "capture that.")
               + tool_use(2, "toolu_01", name, '{"value":', ' "buy milk"}')
               + stop("tool_use")),
          http(message_start() + thinking(0, signature_two)
               + text(1, "Captured.") + stop("end_turn")))
    assert send(forth, "CAPTURE$") == 0
    return name


def test_a_turn_with_a_tool_call_sends_its_thinking_back(forth):
    name = tool_turn(forth)
    assert status(forth) == IDLE
    sent = requests(forth)
    assert len(sent) == 2
    head, body = sent[0]
    lines = head.decode().split("\r\n")
    assert lines[0] == "POST /v1/messages HTTP/1.1"
    headers = dict(line.split(": ", 1) for line in lines[1:])
    assert headers["Host"] == "api.anthropic.com"
    assert headers["x-api-key"] == KEY
    assert headers["anthropic-version"] == "2026-10-21"
    assert headers["anthropic-beta"] == (
        "server-side-fallback-2026-07-01,thinking-binding-controls-2026-08-01")
    assert headers["Content-Type"] == "application/json"
    assert headers["Accept"] == "text/event-stream"
    assert int(headers["Content-Length"]) == len(body)
    first = json.loads(body)
    assert first["messages"] == [{"role": "user", "content": [
        {"type": "text", "text": "Please capture a milk task"}]}]
    assert first["tools"][0]["name"] == name

    second_raw = sent[1][1].decode()
    second = json.loads(second_raw)
    assistant = {"role": "assistant", "content": [
        {"type": "thinking", "thinking": "", "signature": "SIG-ONE-abc"},
        {"type": "text", "text": "Let me capture that."},
        {"type": "tool_use", "id": "toolu_01", "name": name, "input": {"value": "buy milk"}},
    ]}
    assert second["messages"][1] == assistant
    # The thinking block goes back exactly as it arrived.
    assert compact(assistant["content"][0]) in second_raw
    results = second["messages"][2]
    assert results["role"] == "user"
    assert results["content"] == [{"type": "tool_result", "tool_use_id": "toolu_01",
                                   "content": '"captured: buy milk"'}]
    assert second["messages"][-1]["role"] == "user"
    assert run(forth, ["HITS @ N. CR"]).split()[-1] == "1"

    record = run_item(forth)
    assert record["messages"][:3] == second["messages"]
    assert record["messages"][3] == {"role": "assistant", "content": [
        {"type": "thinking", "thinking": "", "signature": "SIG-TWO-def"},
        {"type": "text", "text": "Captured."}]}
    # Chronological transcript: pre-tool narration stays before its tool cards
    # and the post-tool reply lands in its own assistant bubble at the end.
    conv = conversation(forth)
    shown = [row for row in conv if row[0] == 2]
    assert [row[2] for row in shown] == ["Let me capture that.", "Captured."]
    assert conv[-1] == (2, 0, "Captured.")

    # The next turn sends the run back exactly, then its own prompt.
    queue(forth, http(message_start() + text(0, "You're welcome.") + stop("end_turn")))
    assert send(forth, "THANKS$") == 0
    assert status(forth) == IDLE
    third_raw = requests(forth)[2][1].decode()
    third = json.loads(third_raw)
    assert third["messages"][:4] == record["messages"]
    # The run goes back as the very text sent before, the tool call's input
    # as the model wrote it, space and all.
    sent_before = second_raw[second_raw.index('"messages":[') + 12:-2]
    assert '"input":{"value": "buy milk"}' in sent_before
    assert sent_before in third_raw
    assert compact(record["messages"][3]["content"][0]) in third_raw
    assert third["messages"][4] == {"role": "user", "content": [
        {"type": "text", "text": "Thanks"}]}
    assert len(third["messages"]) == 5


def test_tool_error_reason_and_chronological_placeholder(forth):
    """A tool handler's CBR-ERROR! message reaches the model in the error JSON,
    and a turn with no pre-tool text moves its assistant bubble to the end."""
    name = wire_name(forth)
    queue(forth,
          http(message_start()
               + tool_use(0, "toolu_err", name, '{"value":"bad"}')
               + stop("tool_use")),
          http(message_start() + text(0, "Got the error.") + stop("end_turn")))
    assert send(forth, "CAPTURE$") == 0
    assert status(forth) == IDLE
    sent = requests(forth)
    second = json.loads(sent[1][1].decode())
    tool_res = second["messages"][2]["content"][0]
    assert tool_res["is_error"] is True
    assert json.loads(tool_res["content"]) == {
        "ok": False,
        "status": 1,
        "error": "Zone must be a POSIX TZ string",
    }
    conv = conversation(forth)
    # YOU, TOOL call, TOOL error result, AGENT reply at the very end.
    assert [row[0] for row in conv] == [1, 3, 3, 2]
    assert conv[-1] == (2, 0, "Got the error.")


def test_the_snapshot_keeps_the_run_byte_for_byte(forth):
    # A signature far past the 64 KiB a JSON document may hold by default,
    # in one event far past the 64 KiB the SSE parser once held, in a
    # snapshot far past the 262,144 bytes the codec once allowed: the
    # snapshot is sized to what it holds, decodes, and encodes again to the
    # same bytes.
    long_signature = "Eq" + "A" * 600_000
    tool_turn(forth, signature_one=long_signature)
    assert status(forth) == IDLE
    before = [row for row in context(forth) if row[0] == PROVIDER_KIND][-1][3]
    assert long_signature in before
    output = run(forth, [
        "VARIABLE E-C VARIABLE E-U VARIABLE E-B VARIABLE BACK",
        ": SNAPSHOT  ( conversation -- addr len )",
        "    E-C ! E-C @ ATHREAD-ENCODE-SIZE ." + '" sized "' + " N. E-U !",
        "    E-U @ ALLOCATE ." + '" buffer "' + " N. E-B !",
        "    1 E-C @ E-B @ E-U @ ATHREAD-ENCODE ." + '" encoded "' + " N. CR E-B @ SWAP ;",
        ": AT.  ( addr len -- ) ." + '" at "' + " SWAP N. ." + '" :"' + " N. CR ;",
        ": ROUND  RT @ ARUNTIME.CONVERSATION @ SNAPSHOT 2DUP AT.",
        "    ATHREAD-DECODE ." + '" decoded "' + " N. DROP BACK ! CR BACK @ SNAPSHOT AT. ;",
        "ROUND",
        ": BACK-ITEM.  BACK @ ACONV.MODEL-CONTEXT @ DUP ACTX.COUNT @ 0 ?DO",
        "    I OVER ACTX-NTH DUP ACTXI.KIND @ 4 = IF",
        "    ." + '" back <<"' + " ACTXI-DATA-TEXT TYPE ." + '" >>"' + " CR",
        "    ELSE DROP THEN LOOP DROP ;",
        "BACK-ITEM.",
    ])
    assert output.count("sized 0") == 2 and output.count("buffer 0") == 2, output[-500:]
    assert output.count("encoded 0") == 2 and "decoded 0" in output, output[-500:]
    after = re.search(r"back <<(.*)>>", output).group(1)
    assert after == before
    first, again = (forth.runtime.memory.read_bytes(int(address), int(length))
                    for address, length in re.findall(r"at (\d+):(\d+)", output))
    assert len(first) > 2 * 262_144
    assert again == first


def test_several_calls_in_one_response(forth):
    name = wire_name(forth)
    queue(forth,
          http(message_start() + thinking(0, "SIG-A")
               + tool_use(1, "toolu_a", name, '{"value":"one"}')
               + tool_use(2, "toolu_b", "no_such_tool", '{"value":"two"}')
               + tool_use(3, "toolu_c", name, '{"value":', '"three"}')
               + stop("tool_use")),
          http(message_start() + text(0, "Done.") + stop("end_turn")))
    assert send(forth, "CAPTURE$") == 0
    assert status(forth) == IDLE
    second = json.loads(requests(forth)[1][1])
    results = second["messages"][2]["content"]
    assert [result["tool_use_id"] for result in results] == ["toolu_a", "toolu_b", "toolu_c"]
    assert results[0] == {"type": "tool_result", "tool_use_id": "toolu_a",
                          "content": '"captured: one"'}
    assert results[1] == {"type": "tool_result", "tool_use_id": "toolu_b",
                          "content": "No tool of that name is available.", "is_error": True}
    assert results[2]["content"] == '"captured: three"'
    assert len(second["messages"]) == 3
    assert run(forth, ["HITS @ N. CR"]).split()[-1] == "2"
    calls = [row for row in context(forth) if row[0] == CALL_KIND]
    assert [row[1] for row in calls] == [1, 1]


def test_a_tool_input_that_fails_its_schema_is_an_error_result(forth):
    name = wire_name(forth)
    queue(forth,
          http(message_start() + tool_use(0, "toolu_x", name, '{"value":7}')
               + stop("tool_use")),
          http(message_start() + text(0, "Sorry.") + stop("end_turn")))
    assert send(forth, "CAPTURE$") == 0
    second = json.loads(requests(forth)[1][1])
    assert second["messages"][2]["content"] == [{
        "type": "tool_result", "tool_use_id": "toolu_x",
        "content": "The tool's input does not match its schema.", "is_error": True}]
    assert run(forth, ["HITS @ N. CR"]).split()[-1] == "0"


def test_a_fallback_drops_the_declining_models_thinking(forth):
    queue(forth, http(message_start() + thinking(0, "SIG-DECLINED")
                      + text(1, "Hel") + fallback(2) + thinking(3, "SIG-SERVED")
                      + text(4, "lo") + stop("end_turn")))
    assert send(forth, "HELLO$") == 0
    assert status(forth) == IDLE
    record = run_item(forth)
    assert record["messages"][1]["content"] == [
        {"type": "text", "text": "Hel"},
        {"type": "fallback", "from": {"model": "claude-opus-5-5"},
         "to": {"model": "claude-opus-5"}, "trigger": {"type": "refusal", "category": "cyber"}},
        {"type": "thinking", "thinking": "", "signature": "SIG-SERVED"},
        {"type": "text", "text": "lo"},
    ]
    assert [row for row in conversation(forth) if row[0] == 2][-1][2] == "Hello"


def assert_failed(forth, message: str) -> None:
    assert status(forth) == ERROR
    texts = [row[2] for row in conversation(forth)]
    assert message in texts, texts
    # A failed run leaves nothing in the model context.
    assert context(forth) == []


def test_a_refusal_fails_the_run(forth):
    queue(forth, http(message_start() + text(0, "Part") + stop("refusal", {
        "type": "refusal", "category": "cyber",
        "explanation": "This request was declined because it could enable cyber harm."})))
    assert send(forth, "HELLO$") == 0
    assert_failed(forth, "Claude declined the request (cyber): "
                         "This request was declined because it could enable cyber harm.")


def test_an_error_event_fails_the_run(forth):
    queue(forth, http(message_start() + text(0, "Part")
                      + 'event: error\ndata: {"type": "error", "error": '
                        '{"type": "overloaded_error", "message": "Overloaded"}}\n\n'))
    assert send(forth, "HELLO$") == 0
    assert_failed(forth, "Anthropic overloaded_error: Overloaded")


def test_an_http_error_shows_the_apis_message(forth):
    body = compact({"type": "error", "error": {"type": "authentication_error",
                                               "message": "invalid x-api-key"},
                    "request_id": "req_01"})
    queue(forth, http(body, status="401 Unauthorized", content_type="application/json"))
    assert send(forth, "HELLO$") == 0
    assert_failed(forth, "Anthropic authentication_error: invalid x-api-key")
    # A body that is not the API's error object gives the status.
    queue(forth, http("<html>bad gateway</html>", status="502 Bad Gateway",
                      content_type="text/html"))
    assert send(forth, "HELLO$") == 0
    assert "Anthropic HTTP request failed with status 502" in [
        row[2] for row in conversation(forth)]


def test_a_long_http_error_body_shows_the_whole_message(forth):
    # A body far past the 4 KiB the provider once kept of it.
    words = "prompt is too long: " + "z" * 6_000
    body = compact({"type": "error", "error": {"type": "invalid_request_error",
                                               "message": words},
                    "request_id": "req_01"})
    queue(forth, http(body, status="400 Bad Request", content_type="application/json"))
    assert send(forth, "HELLO$") == 0
    assert_failed(forth, f"Anthropic invalid_request_error: {words}")


def test_a_reply_cut_off_at_its_limit_fails(forth):
    queue(forth, http(message_start() + text(0, "Long") + stop("max_tokens")))
    assert send(forth, "HELLO$") == 0
    assert_failed(forth, "Claude's reply reached its output limit before it finished")


def test_a_stream_that_ends_early_fails(forth):
    queue(forth, http(message_start() + text(0, "Half")))
    assert send(forth, "HELLO$") == 0
    assert_failed(forth, "Anthropic stream ended before its message did")


def test_many_small_deltas_in_one_read(forth):
    # Reads as large as the provider takes hold far more deltas than the
    # event queue holds; the runtime still sees all of the text, in order.
    pieces = [f"{index % 10}" for index in range(400)]
    run(forth, ["4096 TX-CHUNK !"])
    queue(forth, http(message_start() + text(0, *pieces) + stop("end_turn")))
    assert send(forth, "HELLO$") == 0
    assert status(forth) == IDLE
    assert [row for row in conversation(forth) if row[0] == 2][-1][2] == "".join(pieces)


def test_a_chunked_stream(forth):
    pieces = ["Chunked ", "replies ", "arrive ", "whole."]
    queue(forth, http_chunked(message_start() + thinking(0, "SIG-CHUNKED")
                              + text(1, *pieces) + stop("end_turn")))
    assert send(forth, "HELLO$") == 0
    assert status(forth) == IDLE
    assert [row for row in conversation(forth) if row[0] == 2][-1][2] == "".join(pieces)
    assert run_item(forth)["messages"][-1] == {"role": "assistant", "content": [
        {"type": "thinking", "thinking": "", "signature": "SIG-CHUNKED"},
        {"type": "text", "text": "".join(pieces)}]}


CATALOG_PRELUDE = r"""
: N.  ( n -- ) NUM>STR TYPE ;
VARIABLE SRC  VARIABLE PRV
CREATE COPY ANTHROPIC-CONFIG-SIZE ALLOT
CREATE DS AGENT-RUN-DESIGNATION-SIZE ALLOT
: ST  ( -- settings ) PRV @ APROV.RUN-SETTINGS @ ;
: CONFIG.  ( config -- ) DUP ANTC-MODEL TYPE SPACE ANTC-EFFORT TYPE CR ;
: SONNET$  ( -- a u ) S" claude-sonnet-5-5" ;
: GONE$  ( -- a u ) S" claude-opus-4-1" ;
: HIGH$  ( -- a u ) S" high" ;
: HAIKU$  ( -- a u ) S" claude-haiku-5-5" ;
: FALLBACK?.  ( config -- ) ANTC-F-FALLBACKS SWAP ANTC-FLAG? N. ;
: DES  ( model-a model-u effort-a effort-u -- )
    DS ARDES-INIT DS ARDES.EFFORT-U ! DS ARDES.EFFORT-A !
    DS ARDES.MODEL-U ! DS ARDES.MODEL-A ! ;
: SETUP  ( -- )
    ANTHROPIC-SOURCE-NEW ." source " N. SRC ! CR
    SRC @ APSOURCE-PROVIDER-NEW ." provider " N. PRV ! CR ;
SETUP
: MODELS.  ( -- )
    ST ARSET-MODEL-N 0 ?DO
        I ST ARSET-MODEL-NTH DUP ARMODEL-ID TYPE ."  / " ARMODEL-LABEL TYPE CR
    LOOP ;
: EFFORTS.  ( -- )
    0 ST ARSET-MODEL-NTH DUP ARMODEL.EFFORTS-N @ 0 ?DO
        I OVER ARMODEL-EFFORT-NTH ARCH-ID TYPE SPACE
    LOOP DROP CR ;
: FREED.  ( -- ) PRV @ APROV-FREE SRC @ APSOURCE-FREE ." freed" CR ;
: DESIGNATE.  ( -- ) DS COPY SRC @ ANTHROPIC-SOURCE-CATALOG ANTMC-DESIGNATE N. CR ;
"""

CATALOG = NativeForth(
    ("tui/applets/agent/providers/anthropic/source.f",),
    system_modules=("networking.f",),
    prelude=tuple(CATALOG_PRELUDE.strip().splitlines()),
)


def test_the_catalog_and_the_source():
    forth = CATALOG.shared()
    output = run(forth, [
        "SRC @ DUP APSOURCE.ID-A @ SWAP APSOURCE.ID-U @ TYPE CR",
        "PRV @ DUP APROV.ID-A @ SWAP APROV.ID-U @ TYPE CR",
        "SRC @ ANTHROPIC-SOURCE-CONFIG ANTC-HOST TYPE CR",
        "SRC @ ANTHROPIC-SOURCE-TRANSPORT KDOSTLS-HOST TYPE CR",
        "ST SRC @ ANTHROPIC-SOURCE-CATALOG ANTMC.SETTINGS = N. CR",
        "ST ARSET.STATE @ N. CR",
        "MODELS.",
        "EFFORTS.",
        "ST ARSET-SELECTED-MODEL ARMODEL-SELECTED-EFFORT ARCH-ID TYPE CR",
        "PRV @ ANTHROPIC-PROVIDER-CONFIG CONFIG.",
        # Choose Claude Sonnet 5.5, then the high effort.
        "1 ST ARSET-MODEL! N. CR PRV @ ANTHROPIC-PROVIDER-CONFIG CONFIG.",
        "2 ST ARSET-EFFORT! N. CR PRV @ ANTHROPIC-PROVIDER-CONFIG CONFIG.",
        "9 ST ARSET-EFFORT! N. -1 ST ARSET-TIER! N. 0 ST ARSET-TIER! N."
        " ARVERB-HIGH ST ARSET-VERBOSITY! N. CR",
        # A refresh or a cancellation keeps the choice.
        "ST ARSET-CANCEL N. ST ARSET-REFRESH N. ST ARSET.STATE @ N. CR",
        "PRV @ ANTHROPIC-PROVIDER-CONFIG CONFIG.",
        # A designation configures a copy; the selection stays as it was.
        "PRV @ ANTHROPIC-PROVIDER-CONFIG COPY ANTC-COPY DROP",
        "0 ST ARSET-MODEL! DROP",
        "SONNET$ HIGH$ DES DESIGNATE.",
        "COPY CONFIG. PRV @ ANTHROPIC-PROVIDER-CONFIG CONFIG.",
        "GONE$ HIGH$ DES DESIGNATE.",
        "SONNET$ 0 0 DES DESIGNATE.",
        "PRV @ APROV.CONTEXT @ ANTR-C.DESIGNATE-XT @ ' ANTMC-DESIGNATE = N. CR",
        # Server-side fallback follows the model: Claude Haiku 5.5 has none.
        "2 ST ARSET-MODEL! N. PRV @ ANTHROPIC-PROVIDER-CONFIG FALLBACK?."
        " 0 ST ARSET-MODEL! N. PRV @ ANTHROPIC-PROVIDER-CONFIG FALLBACK?. CR",
        "COPY ANTC-FREE PRV @ ANTHROPIC-PROVIDER-CONFIG COPY ANTC-COPY DROP",
        "HAIKU$ HIGH$ DES DESIGNATE. COPY FALLBACK?. CR",
        "COPY ANTC-FREE FREED.",
    ])
    lines = [line for line in output.strip().split("\n") if line]
    assert lines[:7] == [
        "org.akashic.agent.source.anthropic",
        "org.akashic.agent.anthropic",
        "api.anthropic.com",
        "api.anthropic.com",
        "-1",
        "2",
        "claude-opus-5-5 / Claude Opus 5.5",
    ]
    assert lines[7:9] == ["claude-sonnet-5-5 / Claude Sonnet 5.5",
                          "claude-haiku-5-5 / Claude Haiku 5.5"]
    assert lines[9].split() == ["low", "medium", "high", "xhigh", "max"]
    assert lines[10:12] == ["medium", "claude-opus-5-5 medium"]
    assert lines[12:16] == ["0", "claude-sonnet-5-5 medium", "0", "claude-sonnet-5-5 high"]
    assert lines[16] == "3022"   # INVALID, OK, UNSUPPORTED, UNSUPPORTED
    assert lines[17:19] == ["002", "claude-sonnet-5-5 high"]
    assert lines[19:22] == ["0", "claude-sonnet-5-5 high", "claude-opus-5-5 medium"]
    assert lines[22:24] == ["2", "2"]   # not in the catalog; no effort named
    assert lines[24:] == ["-1", "000-1", "0", "0", "freed"]
