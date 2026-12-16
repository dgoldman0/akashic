#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A run's scope reduces the tools its model sees, fills them, and is checked.

Each remote provider runs over the scripted transport double of
test_anthropic_provider.py, on a runtime whose Mandate factory compiles a
run's authority as Desk's authority service compiles one for a Practice
whose policy narrows operations to its bindings: a child of the Practice's
root Context, and a facet of three entries on one test instance, written
with the facet's scope writer (interop/capability-facet.f).  The bus holds
an authority, so every call needs the run's grant (interop/run-grant.f).

test.scope.find takes one resource, and its scope holds the places work
and site; test.scope.read takes a map of a collection, the collection's
domain revision and digest, and a query, and its scope holds one exact
bound resource, the Corpus, naming the revision and digest keys;
test.scope.note takes a string and has no scope.  The suite checks that
the request offers find as it is, with the places' labels in its
description, read with only its query left and the Corpus named, and note
unchanged; that a call of read with its query alone reaches the handler
with the collection, its revision and its digest filled; and that a call
of find outside work and site is refused by the grant, so its handler never
runs and the model reads the denied status, while one inside work runs.
Every fixture is synthetic, and no key is real.
"""

from __future__ import annotations

import json

import pytest

from native_forth import NativeForth
from test_agent_turn_tools import oai_event, oai_response, oai_text
from test_anthropic_provider import (
    DOUBLE, TURNS, http, message_start, queue, requests, run, send, status, stop,
    text, tool_use,
)


PRELUDE = DOUBLE + r"""
\ Both providers on the double, each on a runtime of its own with the
\ catalog's gateway.
CREATE CRED CREDENTIAL-SIZE ALLOT
CREATE AUTH APIKEY-AUTH-SIZE ALLOT
CREATE A-CFG ANTHROPIC-CONFIG-SIZE ALLOT
CREATE O-CFG OPENAI-CONFIG-SIZE ALLOT
VARIABLE RT  VARIABLE A-RT  VARIABLE O-RT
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
""" + TURNS + r"""
\ The scoped component: one instance with three capabilities.
CREATE S-RES CS-SIZE ALLOT  CREATE S-INT CS-SIZE ALLOT  CREATE S-STR CS-SIZE ALLOT
CREATE S-MAP CS-SIZE ALLOT  CREATE S-FIELDS 4 CS-FIELD-SIZE * ALLOT
CREATE S-SRC-LIST CS-SIZE ALLOT  CREATE S-SRC-MAP CS-SIZE ALLOT  CREATE S-SRC-FIELDS CS-FIELD-SIZE ALLOT
CREATE S-OUT CS-SIZE ALLOT
: K-COL  ( -- a u ) S" collection" ;
: K-REV  ( -- a u ) S" revision" ;
: K-DIG  ( -- a u ) S" digest" ;
: K-QUERY  ( -- a u ) S" query" ;
: K-SOURCES  ( -- a u ) S" sources" ;
: F!  ( key-a key-u schema index -- )
    CS-FIELD-SIZE * S-FIELDS + >R R@ CSF.SCHEMA ! R@ CSF.KEY-U ! R@ CSF.KEY-A !
    CSF-F-REQUIRED R> CSF.FLAGS ! ;
: SCHEMAS  ( -- )
    S-RES CS-INIT CV-T-RESOURCE S-RES CS-ALLOW! IRES-VFS-URI-MAX S-RES CS-MAX-LEN!
    S-INT CS-INIT CV-T-INT S-INT CS-ALLOW!
    S-STR CS-INIT CV-T-STRING S-STR CS-ALLOW! 256 S-STR CS-MAX-LEN!
    K-COL S-RES 0 F! K-REV S-INT 1 F! K-DIG S-STR 2 F! K-QUERY S-STR 3 F!
    S-MAP CS-INIT CV-T-MAP S-MAP CS-ALLOW! S-FIELDS S-MAP CS.FIELDS ! 4 S-MAP CS.FIELD-N !
    S-SRC-LIST CS-INIT CV-T-NULL CS-TYPE-BIT CV-T-LIST CS-TYPE-BIT OR S-SRC-LIST CS-ALLOW-MASK!
    CV-MAX-CONTAINER-LEN S-SRC-LIST CS-MAX-LEN!  S-RES S-SRC-LIST CS.ITEM !
    K-SOURCES S-SRC-FIELDS CSF.KEY-U ! S-SRC-FIELDS CSF.KEY-A !
    S-SRC-LIST S-SRC-FIELDS CSF.SCHEMA !  CSF-F-REQUIRED S-SRC-FIELDS CSF.FLAGS !
    S-SRC-MAP CS-INIT CV-T-MAP S-SRC-MAP CS-ALLOW! 1 S-SRC-MAP CS-MAX-LEN!
    S-SRC-FIELDS S-SRC-MAP CS.FIELDS ! 1 S-SRC-MAP CS.FIELD-N !
    S-OUT CS-INIT CV-T-STRING S-OUT CS-ALLOW! ;
SCHEMAS
\ What the handler was last given, as JSON.
CREATE SEEN 0 , 0 ,  VARIABLE SEEN-U
: SC-HANDLER  ( request instance -- status )
    DROP 1 HITS +!
    DUP CBR.ARGS SEEN IVJSON-ENCODE-GROWN IF DROP DROP CBUS-S-FAILED EXIT THEN SEEN-U !
    S" done" ROT CBR.RESULT CV-STRING! IF CBUS-S-FAILED ELSE CBUS-S-OK THEN ;
: SEEN.  ( -- ) ." seen " SEEN @ SEEN-U @ TYPE CR ;
CREATE SC COMP-DESC ALLOT  CREATE SC-CAPS CAP-DESC 5 * ALLOT  VARIABLE SC-INST
: SC-CAP  ( i -- cap ) CAP-DESC * SC-CAPS + ;
: FIND$  ( -- a u ) S" test.scope.find" ;
: READ$  ( -- a u ) S" test.scope.read" ;
: NOTE$  ( -- a u ) S" test.scope.note" ;
: PICK$  ( -- a u ) S" test.scope.pick" ;
: SOURCES$  ( -- a u ) S" test.scope.sources" ;
: SC-CAP!  ( id-a id-u desc-a desc-u schema i -- )
    SC-CAP DUP CAP-DESC-INIT >R R@ CAP.IN-SCHEMA ! R@ CAP.DESC-U ! R@ CAP.DESC-A !
    R@ CAP.ID-U ! R@ CAP.ID-A ! CAP-K-RESOURCE R@ CAP.KIND ! CAP-E-OBSERVE R@ CAP.EFFECTS !
    S-OUT R@ CAP.OUT-SCHEMA ! ['] SC-HANDLER R> CAP.HANDLER-XT ! ;
: SC-COMPONENT  ( -- )
    FIND$ S" Find a file." S-RES 0 SC-CAP!
    READ$ S" Read a collection." S-MAP 1 SC-CAP!
    NOTE$ S" Note a line." S-STR 2 SC-CAP!
    PICK$ S" Pick a collection." S-MAP 3 SC-CAP!
    SOURCES$ S" List sources." S-SRC-MAP 4 SC-CAP!
    SC COMP-DESC-INIT
    S" org.akashic.test.scope" SC COMP.ID-U ! SC COMP.ID-A !
    S" 1.0.0" SC COMP.VERSION-U ! SC COMP.VERSION-A !
    0 SC-CAP SC COMP.CAPS-A ! 5 SC COMP.CAPS-N !
    SC REGISTRY @ CREG-TYPE+ THROW
    SC CINST-NEW THROW DUP SC-INST ! REGISTRY @ CREG-INST+ THROW ;
SC-COMPONENT
\ Desk's Practice, bytes 4, its root Context at epoch 777, and the bus's
\ authority, which seals the run's grants.
CREATE HD-RAW PHEAD-SIZE 7 + ALLOT  HD-RAW 7 + -8 AND CONSTANT HD
CREATE MD-RAW MAND-SIZE 7 + ALLOT  MD-RAW 7 + -8 AND CONSTANT MD
CREATE SECRET 32 ALLOT  SECRET 32 7 FILL
VARIABLE ROOT  VARIABLE CHILD  VARIABLE TAB
HD PHEAD-INIT HD PHEAD.ID 32 4 FILL HD PHEAD.CURRENT-ROOT 32 9 FILL
777 CTX-NEW THROW ROOT !  HD ROOT @ CTX.PRACTICE !
777 SECRET AHT-NEW THROW TAB !  TAB @ BUS @ CBUS-AUTHORITY!
\ The Corpus: a bound resource of the owner org.test.owner, exact at
\ revision 7 with a digest of bytes 171.
CREATE R-RAW RREF-SIZE 7 + ALLOT  R-RAW 7 + -8 AND CONSTANT R
CREATE LC-RAW QLOC-SIZE 7 + ALLOT  LC-RAW 7 + -8 AND CONSTANT LC
CREATE R2-RAW RREF-SIZE 7 + ALLOT  R2-RAW 7 + -8 AND CONSTANT R2
CREATE LC2-RAW QLOC-SIZE 7 + ALLOT  LC2-RAW 7 + -8 AND CONSTANT LC2
CREATE DG 32 ALLOT  DG 32 171 FILL
: CORPUS  ( -- )
    R RREF-INIT R RREF.ID 32 3 FILL
    S" org.test.owner" R 7 DG QLOC-DK-SEMANTIC-STATE S" p" LC QLOC-EXACT! THROW
    R2 RREF-INIT R2 RREF.ID 32 4 FILL
    S" org.test.owner" R2 2 DG QLOC-DK-SEMANTIC-STATE S" p" LC2 QLOC-EXACT! THROW ;
CORPUS
\ The scopes, as the authority service writes them: find's value within
\ work and site; read's collection the Corpus, with its state's keys;
\ pick's collection within Corpus and Summaries (two choices, unfilled).
CREATE W-RAW CFSW-SIZE 7 + ALLOT  W-RAW 7 + -8 AND CONSTANT W
VARIABLE AT0  VARIABLE U0  VARIABLE AT1  VARIABLE U1  VARIABLE AT2  VARIABLE U2  VARIABLE AT3  VARIABLE U3  VARIABLE FS
: SPANS  ( -- )
    W CFSW-INIT W CFSW-SPAN-BEGIN
    S" value" 0 0 0 0 W CFSW-TERM-BEGIN
    S" work" S" Work" W CFSW-PLACE+  S" site" S" Site" W CFSW-PLACE+
    W CFSW-SPAN-END U0 ! AT0 !
    W CFSW-SPAN-BEGIN
    K-COL K-REV K-DIG W CFSW-TERM-BEGIN  LC S" Corpus" W CFSW-RESOURCE+
    W CFSW-SPAN-END U1 ! AT1 !
    W CFSW-SPAN-BEGIN
    K-COL K-REV K-DIG W CFSW-TERM-BEGIN
    LC S" Corpus" W CFSW-RESOURCE+  LC2 S" Summaries" W CFSW-RESOURCE+
    W CFSW-SPAN-END U2 ! AT2 !
    W CFSW-SPAN-BEGIN
    K-SOURCES 0 0 0 0 W CFSW-TERM-BEGIN
    LC S" Corpus" W CFSW-RESOURCE+  LC2 S" Summaries" W CFSW-RESOURCE+
    W CFSW-SPAN-END U3 ! AT3 ! ;
SPANS
: ENTRY+  ( op-a op-u -- )
    >R >R SC-INST @ CINST.ID @ SC-INST @ CINST.GENERATION @ CAP-E-OBSERVE
    CFENTRY-F-VISIBLE CFENTRY-F-INVOKE OR CFENTRY-F-AUTO-OBSERVE OR
    CFENTRY-F-DISCLOSE-RESULT OR 65536 R> R> FS @ CFACET-ADD THROW ;
: SPAN!  ( at u index -- ) FS @ CFACET-NTH TUCK CFENTRY.SCOPE-U ! CFENTRY.SCOPE-AT ! ;
\ The run's facet: five entries, with find, read, pick, and sources carrying
\ their scope spans; sources is a 1-field map whose only field is filled.
: FACET  ( -- )
    5 W CFSW-BYTES NIP CFACET-SCOPED-BYTES ALLOCATE THROW FS !
    5 W CFSW-BYTES NIP FS @ CFACET-SCOPED-INIT
    W CFSW-BYTES FS @ CFACET-SCOPE SWAP MOVE  W CFSW-FREE
    FS @ CFACET.ID 32 21 FILL  HD PHEAD.ID FS @ CFACET.PRACTICE-ID RID-COPY
    ROOT @ CTX.EPOCH @ FS @ CFACET.EPOCH !  1 FS @ CFACET.REVISION !
    1 FS @ CFACET.CONTEXT-ID !  1 FS @ CFACET.CONTEXT-GEN !
    FIND$ ENTRY+ AT0 @ U0 @ 0 SPAN!  READ$ ENTRY+ AT1 @ U1 @ 1 SPAN!
    NOTE$ ENTRY+  PICK$ ENTRY+ AT2 @ U2 @ 3 SPAN!
    SOURCES$ ENTRY+ AT3 @ U3 @ 4 SPAN! ;
FACET
\ A read-only Mandate for the Agent that may observe.
: MANDATE  ( -- )
    MD MAND-INIT MD MAND.ID 32 22 FILL
    HD PHEAD.ID MD MAND.PRACTICE-ID RID-COPY
    FS @ CFACET.ID MD MAND.INPUT-FACET-ID RID-COPY
    FS @ CFACET.ID MD MAND.DISCLOSURE-FACET-ID RID-COPY
    ROOT @ CTX.EPOCH @ MD MAND.ACTIVATION-EPOCH !
    CPRINC-AGENT MD MAND.PRINCIPAL !  CAP-E-OBSERVE MD MAND.EFFECTS !
    MAND-D-READ-ONLY MD MAND.DISPOSITION !  600000 MD MAND.TIME-BUDGET-MS !
    16 MD MAND.TOOL-BUDGET !  262144 MD MAND.DISCLOSURE-BUDGET ! ;
MANDATE
\ The runtimes' Mandate factory: each run gets a child of the root Context,
\ which it owns, and the facet and the Mandate bound to that child.
: FACTORY  ( run-id profile data -- run status )
    DROP 2DROP
    ROOT @ CTX-CHILD-NEW ?DUP IF NIP 0 SWAP EXIT THEN DUP CHILD !
    CTX.FLAGS DUP @ CTX-F-ACTIVE OR SWAP !
    CHILD @ CTX.ID @ DUP FS @ CFACET.CONTEXT-ID ! MD MAND.CONTEXT-ID !
    CHILD @ CTX.GENERATION @ DUP FS @ CFACET.CONTEXT-GEN ! MD MAND.CONTEXT-GENERATION !
    HD CHILD @ MD FS @ MRUN-NEW DUP IF CHILD @ CTX-FREE THEN ;
' FACTORY 0 A-RT @ ARUNTIME-MANDATE-FACTORY!
' FACTORY 0 O-RT @ ARUNTIME-MANDATE-FACTORY!
CREATE WIRE-NAME ATOOL-WIRE-NAME-CAPACITY ALLOT
: SC-WIRE.  ( i -- )
    ." wire " SC-CAP WIRE-NAME ATOOL-WIRE-NAME-CAPACITY ATOOL-WIRE-NAME DROP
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
CORPUS = "akashic:resource:" + "03" * 32
SUMMARIES = "akashic:resource:" + "04" * 32
DIGEST = "ab" * 32


@pytest.fixture()
def forth():
    return SUITE.shared()


def use(forth, provider: str) -> None:
    run(forth, [provider.upper()])


def wire(forth, index: int) -> str:
    return run(forth, [f"{index} SC-WIRE."]).split("wire ")[1].split()[0]


def call(provider: str, name: str, arguments: dict) -> bytes:
    if provider == "anthropic":
        return http(message_start() + tool_use(0, "toolu_01", name, json.dumps(arguments))
                    + stop("tool_use"))
    return oai_response(oai_event({
        "type": "response.output_item.done", "response_id": "resp_1", "output_index": 0,
        "item": {"type": "function_call", "id": "fc_1", "call_id": "call_1", "name": name,
                 "arguments": json.dumps(arguments)}}))


def reply(provider: str, words: str = "Done.") -> bytes:
    if provider == "anthropic":
        return http(message_start() + text(0, words) + stop("end_turn"))
    return oai_response(oai_text(words))


def bodies(forth) -> list[dict]:
    return [json.loads(body) for _, body in requests(forth)]


def tools(provider: str, body: dict) -> dict[str, tuple[str, dict]]:
    """Each offered tool's description and input schema, by name."""

    if provider == "anthropic":
        return {tool["name"]: (tool["description"], tool["input_schema"])
                for tool in body["tools"]}
    return {tool["name"]: (tool["description"], tool["parameters"]) for tool in body["tools"]}


def tool_output(provider: str, body: dict) -> str:
    if provider == "anthropic":
        return body["messages"][-1]["content"][0]["content"]
    return [item for item in body["input"]
            if item.get("type") == "function_call_output"][-1]["output"]


def seen(forth) -> dict | str:
    return json.loads(run(forth, ["SEEN."]).split("seen ", 1)[1].split("\n")[0])


def hits(forth) -> int:
    return int(run(forth, ["HITS @ N. CR"]).split()[-1])


@pytest.mark.parametrize("provider", PROVIDERS)
def test_scoped_tools_are_offered_reduced_and_filled(forth, provider):
    use(forth, provider)
    find, read, note, pick, sources = (wire(forth, index) for index in range(5))
    queue(forth, call(provider, read, {"query": "tides"}), reply(provider))
    assert send(forth, "HELLO$") == 0
    assert status(forth) == 0
    first, second = bodies(forth)
    offered = tools(provider, first)
    # Only the facet's five: the double's own tool is outside the run.
    assert sorted(offered) == sorted([find, read, note, pick, sources])
    description, schema = offered[read]
    assert description == "Read a collection. Within the Practice's bindings: Corpus."
    assert list(schema["properties"]) == ["query"] and schema["required"] == ["query"]
    description, schema = offered[find]
    assert description == (
        "Find a file. Within the Practice's bindings: Work, Site. "
        "Allowed resources: Work (vfs://work/), Site (vfs://site/)."
    )
    assert list(schema["properties"]) == ["value"]
    description, schema = offered[note]
    assert description == "Note a line." and list(schema["properties"]) == ["value"]
    # A multi-resource unfilled scope names its allowed canonical resource URIs.
    description, schema = offered[pick]
    assert description == (
        "Pick a collection. Within the Practice's bindings: Corpus, Summaries. "
        f"Allowed resources: Corpus ({CORPUS}?revision=0), "
        f"Summaries ({SUMMARIES}?revision=0)."
    )
    assert sorted(schema["properties"]) == ["collection", "query"]
    # A 1-field map whose only field is scope-filled reduces to a closed
    # no-arguments object schema that both providers accept and fill on call.
    description, schema = offered[sources]
    assert description == "List sources. Within the Practice's bindings: Corpus, Summaries."
    assert schema == {
        "type": "object",
        "properties": {},
        "required": [],
        "additionalProperties": False,
    }
    # The continuation offers the same reduced tools.
    assert tools(provider, second) == offered
    # The handler got the collection, its revision and its digest filled.
    assert seen(forth) == {"query": "tides", "collection": CORPUS + "?revision=0",
                           "revision": 7, "digest": DIGEST}
    assert tool_output(provider, second) == '"done"'
    assert hits(forth) == 1
    # Calling the 0-field reduced map with {} fills its scoped list field.
    queue(forth, call(provider, sources, {}), reply(provider))
    assert send(forth, "HELLO$") == 0
    assert status(forth) == 0
    assert seen(forth) == {"sources": [CORPUS + "?revision=0", SUMMARIES + "?revision=0"]}
    assert hits(forth) == 2


@pytest.mark.parametrize("provider", PROVIDERS)
def test_an_operand_outside_the_scope_is_refused(forth, provider):
    use(forth, provider)
    find = wire(forth, 0)
    before = hits(forth)
    queue(forth, call(provider, find, {"value": "vfs://other/a.txt"}), reply(provider))
    assert send(forth, "HELLO$") == 0
    assert status(forth) == 0
    # The grant refused the request, so its handler never ran, and the model
    # read the denied status and reason.
    assert hits(forth) == before
    assert json.loads(tool_output(provider, bodies(forth)[-1])) == {
        "ok": False,
        "status": 5,
        "error": "Denied by access scope or policy",
    }
    # A path that climbs out of work is outside too; one inside it runs.
    queue(forth, call(provider, find, {"value": "vfs://work/../a.txt"}), reply(provider))
    assert send(forth, "HELLO$") == 0
    assert hits(forth) == before
    queue(forth, call(provider, find, {"value": "vfs://work/notes/a.txt"}), reply(provider))
    assert send(forth, "HELLO$") == 0
    assert hits(forth) == before + 1
    assert seen(forth) == "vfs://work/notes/a.txt"
