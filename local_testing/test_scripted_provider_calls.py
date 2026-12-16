#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The scripted provider's named tool calls and its list of tools.

The scripted provider (tui/applets/agent/providers/devtools/scripted.f)
answers a prompt that begins "call NAME INPUT" by asking for the tool NAME
with INPUT, the rest of the prompt, a JSON object, read with the schema the
turn shows the tool with, as a real provider reads a model's input: a map
whose resource is a resource value, or null for a tool that takes no
input; an empty object when the prompt ends at the name.  An input the
schema refuses is said so and asks for nothing, and a tool the turn does
not offer is asked for with the text as given.  A named call's input may
hold any word, such as a resource, without its asking for another tool.  A
call followed by " then call NAME INPUT" asks for that next tool once the
first one's result comes back, in the same run, and the run finishes after
the last one's result.  A
prompt that begins "tools" is told the names of the tools the turn offers,
in the gateway's order, or that it offers none.  The suite runs the
provider on its own, over an event queue, and reads each event it posts:
its kind, name and data, one to a line.  A turn's tools come from a gateway
whose catalog holds two capabilities, as the tool gateway's catalog holds
them: Daybook's agenda, which takes no input, and File Explorer's file
text, which takes a map of a resource.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth

RUN_STARTED, TEXT, MESSAGE_DONE, TOOL_CALL, TOOL_RESULT, RUN_DONE = "3", "4", "5", "6", "7", "9"
GREETING = "Connected through Akashic's provider-neutral runtime. "
LOCATOR = "vfs://documents/sample.pdf"

PRELUDE = r"""
VARIABLE PRV  VARIABLE Q  VARIABLE CX
SCRIPTED-PROVIDER-NEW THROW PRV !  AEQ-NEW THROW Q !  ACTX-NEW THROW CX !
CREATE EV AGENT-EVENT-SIZE ALLOT  EV AEV-INIT
: CV$  ( value -- a u ) DUP CV-DATA@ SWAP CV-LEN@ ;
\ A tool call's data: text as it is; a map as map: and the type and text
\ of its resource; null as null.  Other events' data is text.
: DATA.  ( value -- )
    DUP CV-TYPE@ CV-T-MAP = IF
        ." map:" S" resource" ROT CV-MAP-FIND ?DUP IF DUP CV-TYPE@ . CV$ TYPE THEN EXIT
    THEN
    DUP CV-TYPE@ CV-T-NULL = IF DROP ." null" EXIT THEN
    CV$ TYPE ;
\ Every event the queue holds, each as kind|name|data on its own line.
: DRAIN  ( -- )
    BEGIN EV Q @ AEQ-POP WHILE
        EV AEV.KIND @ . ." |" EV AEV.NAME CV$ TYPE ." |"
        EV AEV.KIND @ AEV-TOOL-CALL = IF EV AEV.DATA DATA. ELSE EV AEV.DATA CV$ TYPE THEN CR
        EV AEV-FREE
    REPEAT ;
Q @ PRV @ APROV-CONNECT THROW DRAIN
\ The provider polled N times, then its events.
: POLLS  ( n -- ) 0 ?DO Q @ PRV @ APROV-POLL DROP LOOP DRAIN ;
\ A prompt in PB, with each ' written as a double quote.
CREATE PB 256 ALLOT  VARIABLE PU
: P!  ( a u -- )
    DUP PU ! PB SWAP MOVE
    PB PU @ 0 ?DO DUP I + C@ 39 = IF 34 OVER I + C! THEN LOOP DROP ;
\ A turn of the prompt in PB, with GATEWAY's tools or none, started.
CREATE TN AGENT-TURN-REQUEST-SIZE ALLOT  VARIABLE RUN  0 RUN !
: TURN  ( gateway -- )
    TN ATURN-INIT 1 TN ATURN.THREAD-ID ! 1 RUN +! RUN @ TN ATURN.RUN-ID !
    TN ATURN.TOOL-GATEWAY ! PB TN ATURN.PROMPT-A ! PU @ TN ATURN.PROMPT-U !
    CX @ TN ATURN.CONTEXT ! CX @ ACTX.COUNT @ TN ATURN.CONTEXT-N !
    CX @ ACTX.REVISION @ TN ATURN.CONTEXT-REVISION !
    TN Q @ PRV @ APROV-START THROW ;
: CANCEL  ( -- ) TN ATURN.RUN-ID @ Q @ PRV @ APROV-CANCEL DROP DRAIN ;
\ A gateway whose catalog holds two capabilities: the agenda, with no
\ input schema, and file text, whose input is a map of a resource.
: N1  ( -- a u ) S" daybook.agenda.markdown" ;
: N2  ( -- a u ) S" fexplorer.file.text" ;
: K-RES  ( -- a u ) S" resource" ;
CREATE S-RES CS-SIZE ALLOT  S-RES CS-INIT CV-T-RESOURCE S-RES CS-ALLOW!
CREATE S-FT CS-SIZE ALLOT  CREATE S-FT-FIELD CS-FIELD-SIZE ALLOT
S-FT-FIELD CS-FIELD-SIZE 0 FILL  K-RES S-FT-FIELD CSF.KEY-U ! S-FT-FIELD CSF.KEY-A !
S-RES S-FT-FIELD CSF.SCHEMA !  CSF-F-REQUIRED S-FT-FIELD CSF.FLAGS !
S-FT CS-INIT CV-T-MAP S-FT CS-ALLOW! 1 S-FT CS-MAX-LEN!
S-FT-FIELD S-FT CS.FIELDS ! 1 S-FT CS.FIELD-N !
CREATE CAP1 CAP-DESC ALLOT  CREATE CAP2 CAP-DESC ALLOT
CAP1 CAP-DESC-INIT N1 CAP1 CAP.ID-U ! CAP1 CAP.ID-A !
CAP2 CAP-DESC-INIT N2 CAP2 CAP.ID-U ! CAP2 CAP.ID-A !  S-FT CAP2 CAP.IN-SCHEMA !
CREATE GW AGENT-TOOL-GATEWAY-SIZE ALLOT  GW AGENT-TOOL-GATEWAY-SIZE 0 FILL
CREATE CAT 64 ALLOT  CAT 64 0 FILL  CAP1 CAT !  CAP2 CAT 32 + !
CAT GW ATOOLG.CATALOG !  2 GW ATOOLG.CATALOG-N !
\ A tool's result TEXT for the tool NAME of the turn's run, then the
\ provider polled N times.
CREATE RV-RAW CV-SIZE 7 + ALLOT  RV-RAW 7 + -8 AND CONSTANT RV  RV CV-INIT
: ANSWER  ( text-a text-u name-a name-u n -- )
    >R 2>R RV CV-FREE RV CV-INIT RV CV-STRING! THROW
    TN ATURN.RUN-ID @ 2R> RV CBUS-S-OK Q @ PRV @ APROV-TOOL-RESULT THROW R> POLLS ;
"""

SUITE = NativeForth(("tui/applets/agent/providers/devtools/scripted.f",),
                    prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def events(forth, lines: list[str]) -> list[tuple[str, ...]]:
    output = forth.run(lines, 2_000_000_000).decode("utf-8", "replace").replace("\r", "")
    assert "??" not in output, output[-2000:]
    rows = [line.split("|", 2) for line in output.split("\n") if line.count("|") >= 2]
    return [(kind.strip(), name, data) for kind, name, data in rows]


def started(rows, prompt):
    """The events every turn of PROMPT starts with."""

    assert [kind for kind, _name, _data in rows[:4]] == [RUN_STARTED, TEXT, TEXT, TEXT], rows
    assert rows[1][2] == GREETING and rows[2][2] == "You asked: " and rows[3][2] == prompt
    return rows[4:]


def test_a_named_call_asks_for_that_tool_with_its_input_read_by_its_schema(forth):
    prompt = f'call fexplorer.file.text {{"resource":"{LOCATOR}"}}'
    rows = events(forth, [
        f"S\" call fexplorer.file.text {{'resource':'{LOCATOR}'}}\" P! GW TURN 8 POLLS",
        "CANCEL",
    ])
    rest = started(rows, prompt)
    # The input is the map the schema reads, its resource a resource value
    # (CV-T-RESOURCE, 8); it names a resource, and asks for no other tool.
    assert rest[0] == (TOOL_CALL, "fexplorer.file.text", f"map:8 {LOCATOR}")
    assert len([row for row in rest if row[0] == TOOL_CALL]) == 1


def test_a_call_that_ends_at_the_name_gives_an_empty_input(forth):
    rows = events(forth, ["S\" call daybook.agenda.markdown\" P! GW TURN 8 POLLS", "CANCEL"])
    rest = started(rows, "call daybook.agenda.markdown")
    # A tool with no input schema reads an empty object as null.
    assert rest[0] == (TOOL_CALL, "daybook.agenda.markdown", "null")


def test_an_input_its_schema_refuses_asks_for_nothing(forth):
    rows = events(forth, ["S\" call fexplorer.file.text {'path':'x'}\" P! GW TURN 8 POLLS"])
    rest = started(rows, 'call fexplorer.file.text {"path":"x"}')
    assert rest == [
        (TEXT, "", " The tool's input does not match its schema."),
        (MESSAGE_DONE, "", ""),
        (RUN_DONE, "", ""),
    ]


def test_a_tool_the_turn_does_not_offer_is_asked_for_as_given(forth):
    rows = events(forth, ["S\" call streams.post.send {'text':'hi'}\" P! GW TURN 8 POLLS",
                          "CANCEL"])
    rest = started(rows, 'call streams.post.send {"text":"hi"}')
    assert rest[0] == (TOOL_CALL, "streams.post.send", '{"text":"hi"}')


def test_the_tools_the_turn_offers_are_named_in_the_gateways_order(forth):
    rows = events(forth, ["S\" tools\" P! GW TURN 8 POLLS"])
    rest = started(rows, "tools")
    assert rest == [
        (TEXT, "", " Tools offered: daybook.agenda.markdown, fexplorer.file.text."),
        (MESSAGE_DONE, "", ""),
        (RUN_DONE, "", ""),
    ]


def test_a_turn_with_no_tools_is_told_it_offers_none(forth):
    rows = events(forth, ["S\" tools please\" P! 0 TURN 8 POLLS"])
    rest = started(rows, "tools please")
    assert rest == [
        (TEXT, "", " Tools offered: none."),
        (MESSAGE_DONE, "", ""),
        (RUN_DONE, "", ""),
    ]


def test_tool_description_reports_offered_and_absent_tools(forth):
    rows = events(forth, ['S" tool daybook.agenda.markdown" P! GW TURN 8 POLLS'])
    rest = started(rows, "tool daybook.agenda.markdown")
    assert len(rest) == 3
    assert rest[0][0] == TEXT and rest[0][2].startswith(" Tool description: ")
    assert rest[1:] == [(MESSAGE_DONE, "", ""), (RUN_DONE, "", "")]
    rows = events(forth, ['S" tool streams.post.send" P! GW TURN 8 POLLS'])
    rest = started(rows, "tool streams.post.send")
    assert rest == [
        (TEXT, "", " Tool not offered."),
        (MESSAGE_DONE, "", ""),
        (RUN_DONE, "", ""),
    ]


def test_a_then_call_asks_for_the_next_tool_once_the_first_answers(forth):
    prompt = ("call daybook.agenda.markdown then call fexplorer.file.text "
              f'{{"resource":"{LOCATOR}"}}')
    rows = events(forth, [
        "S\" call daybook.agenda.markdown then call fexplorer.file.text "
        f"{{'resource':'{LOCATOR}'}}\" P! GW TURN 8 POLLS",
    ])
    rest = started(rows, prompt)
    # Only the first call is asked for until its result comes back.
    assert rest == [(TOOL_CALL, "daybook.agenda.markdown", "null")]
    rows = events(forth, ['S" agenda" N1 8 ANSWER'])
    assert rows == [
        (TOOL_RESULT, "", '"agenda"'),
        (TOOL_CALL, "fexplorer.file.text", f"map:8 {LOCATOR}"),
    ]
    rows = events(forth, ['S" text" N2 8 ANSWER'])
    assert rows == [(TOOL_RESULT, "", '"text"'), (MESSAGE_DONE, "", ""), (RUN_DONE, "", "")]
