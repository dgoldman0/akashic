#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The Codex model catalog is bounded by memory alone (model-catalog.f).

The catalog once held 16 models, 8 efforts and 4 tiers a model, a slug of
96 bytes, a description of 256, and a response of 512 KiB in a buffer of
its own.  Here one response, served by the scripted transport double of
test_anthropic_provider.py, lists 20 models, each with 10 efforts and 6
tiers, a slug of 120 bytes, a label of 150, a description of 400 with
escapes, and instructions of 30,000, about 640 KB in all; the bearer
token is 3,000 bytes, past the head buffer's first 1 KiB.  The catalog
takes every model whole, in the priority order the response gives,
selects its first and writes that model's instructions into the
configuration, and a second refresh replaces the first.  The fixture is
synthetic, and no token is real.
"""

from __future__ import annotations

import json

import pytest

from native_forth import NativeForth
from test_anthropic_provider import DOUBLE, queue, requests, run


# The transport double alone, without that test's tool catalog.
TRANSPORT = DOUBLE.split("\\ The tool catalog")[0]

PRELUDE = TRANSPORT + r"""
CREATE AUTH AGENT-PROVIDER-AUTH-SIZE ALLOT
CREATE CFG OPENAI-CONFIG-SIZE ALLOT
VARIABLE CAT
VARIABLE CB  VARIABLE CB-CTX
CREATE TOKEN 3000 ALLOT  TOKEN 3000 116 FILL
: WITH-ACCESS  ( callback callback-context context -- status )
    DROP CB-CTX ! CB ! TOKEN 3000 CB-CTX @ CB @ EXECUTE ;
: SETUP  ( -- )
    AUTH AAUTH-INIT AUTH AUTH AAUTH.CONTEXT !
    AAUTH-M-DEVICE AUTH AAUTH.METHODS !
    ['] WITH-ACCESS AUTH AAUTH.WITH-ACCESS-XT !
    S" account-fixture" AUTH AAUTH.ACCOUNT-ID CV-STRING! DROP
    AAUTH-STATE-READY AUTH AAUTH.STATE !
    CFG CODEX-CONFIG-INIT DROP
    CODEX-MODEL-CATALOG-SIZE ALLOCATE DROP CAT !
    AUTH PORT CAT @ CDMC-INIT N. CR
    CFG CAT @ CDMC-CONFIG! ;
SETUP
: ST  ( -- settings ) CAT @ CDMC.SETTINGS ;
: PUMP  ( -- status )
    ARSET-S-PENDING 20000 0 DO
        DROP ST ARSET-POLL DUP ARSET-S-PENDING <> IF LEAVE THEN
    LOOP ;
: REFRESH.  ( -- ) ST ARSET-REFRESH N. SPACE PUMP N. CR ;
: SHAPE.  ( -- )
    ST ARSET-MODEL-N N. SPACE
    ST ARSET-MODEL-N 0 ?DO
        I ST ARSET-MODEL-NTH DUP ARMODEL.EFFORTS-N @ N. ." /"
        DUP ARMODEL.TIERS-N @ N. ." /" DUP ARMODEL-ID NIP N. ." /"
        DUP ARMODEL-LABEL NIP N. ." /" ARMODEL-DESC NIP N. SPACE
    LOOP CR ;
: MODEL.  ( index -- ) ST ARSET-MODEL-NTH ARMODEL-ID TYPE CR ;
: CHOICES.  ( index -- )
    ST ARSET-MODEL-NTH DUP ARMODEL.EFFORTS-N @ 0 ?DO
        I OVER ARMODEL-EFFORT-NTH ARCH-ID TYPE SPACE
    LOOP
    DUP ARMODEL.TIERS-N @ 0 ?DO
        I OVER ARMODEL-TIER-NTH ARCH-LABEL TYPE SPACE
    LOOP DROP CR ;
: CONFIG.  ( -- )
    CFG OAIC-MODEL TYPE SPACE CFG OAIC-INSTRUCTIONS NIP N. SPACE
    CFG OAIC-INSTRUCTIONS DROP C@ N. CR ;
"""

SUITE = NativeForth(
    ("tui/applets/agent/providers/codex/model-catalog.f",),
    prelude=tuple(PRELUDE.strip().splitlines()),
)

MODELS, EFFORTS, TIERS = 20, 10, 6
INSTRUCTIONS = 30_000


def catalog(prefix: str) -> bytes:
    models = []
    for index in range(MODELS):
        slug = f"{prefix}-{index:02d}-" + "s" * (120 - len(prefix) - 4)
        models.append({
            "slug": slug,
            "display_name": "L" * 150,
            # Escapes: the description's text is shorter than its JSON.
            "description": "d\n" * 200,
            "visibility": "list",
            # Listed last first, so the catalog's sort shows.
            "priority": MODELS - index,
            "context_window": 200000,
            "use_responses_lite": False,
            "support_verbosity": True,
            "default_verbosity": "medium",
            "default_reasoning_summary": "auto",
            "base_instructions": chr(97 + index % 26) * INSTRUCTIONS,
            "default_reasoning_level": "e3",
            "supported_reasoning_levels": [
                {"effort": f"e{level}", "description": "x" * 40}
                for level in range(EFFORTS)],
            "service_tiers": [
                {"id": f"t{tier}", "name": f"Tier {tier}", "description": "y" * 40}
                for tier in range(TIERS)],
            "default_service_tier": None,
        })
    body = json.dumps({"models": models}).encode()
    head = (f"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n"
            f"Content-Length: {len(body)}\r\nConnection: close\r\n\r\n").encode()
    return head + body


@pytest.fixture()
def forth():
    return SUITE.shared()


def test_a_catalog_past_every_old_bound_is_taken_whole(forth):
    response = catalog("gpt")
    assert len(response) > 600_000
    queue(forth, response)
    assert run(forth, ["REFRESH."]).split() == ["1", "0"]
    shape = run(forth, ["SHAPE."]).split()
    assert shape[0] == str(MODELS)
    assert shape[1:] == [f"{EFFORTS}/{TIERS}/120/150/400"] * MODELS
    # The lowest priority first: the response listed it last.
    assert run(forth, ["0 MODEL."]).strip().startswith("gpt-19-")
    assert run(forth, ["0 CHOICES."]).split() == (
        [f"e{level}" for level in range(EFFORTS)]
        + [word for tier in range(TIERS) for word in ("Tier", str(tier))])
    # The first model is selected, and its instructions, its own copy,
    # are the configuration's.
    words = run(forth, ["CONFIG."]).split()
    assert words[0].startswith("gpt-19-")
    assert words[1:] == [str(INSTRUCTIONS), str(ord("t"))]
    # The head carried the whole token, past the first 1 KiB buffer.
    head, _ = requests(forth)[-1]
    assert b"Authorization: Bearer " + b"t" * 3000 in head


def test_a_second_refresh_replaces_the_first(forth):
    queue(forth, catalog("gpt"), catalog("next"))
    assert run(forth, ["REFRESH."]).split() == ["1", "0"]
    assert run(forth, ["REFRESH."]).split() == ["1", "0"]
    assert run(forth, ["0 MODEL."]).strip().startswith("next-19-")
    assert run(forth, ["SHAPE."]).split()[0] == str(MODELS)
