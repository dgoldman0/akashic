#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""interop/intent-locator.f: the selector a posted intent's locator gives.

The suite registers two resource.open handlers in a router, as Pad's and
Library's are: one that declares nothing, and one that declares the owner
org.test.library and the kind collection.  A selector naming the intent
alone finds both equally applicable, which is ambiguous; a selector made
from the request's locator names what that locator locates.  A VFS
locator names the kind file, so only the handler of anything takes it; a
qualified locator names its owner, so the declaring handler takes one of
its owner and is left out for another owner, whatever projects its
reference; a resource reference names the component of the live instance
the caller's resolver finds projecting it, so a reference another
component projects goes to the handler of anything, and one nothing
projects leaves the tie as it was.  A map that is no locator, as a send's
arguments are, names its owner by the locator under destination.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth

OK, AMBIGUOUS = 0, 3
PLAIN, OWNED = 0, 1

PRELUDE = r"""
CREATE T-CAPS 2 CAP-DESC * ALLOT
CREATE T-INTENTS 2 CINT-DESC-SIZE * ALLOT
CREATE T-COMPS 3 COMP-DESC * ALLOT
: T-CAP  ( i -- cap ) CAP-DESC * T-CAPS + ;
: T-INTENT  ( i -- intent ) CINT-DESC-SIZE * T-INTENTS + ;
: T-COMP  ( i -- comp ) COMP-DESC * T-COMPS + ;
VARIABLE T-ROUTER
CREATE T-SEL CINT-SELECTOR-SIZE ALLOT
CREATE T-ARGS-RAW CV-SIZE 7 + ALLOT  T-ARGS-RAW 7 + -8 AND CONSTANT T-ARGS
CREATE T-REF-RAW RREF-SIZE 7 + ALLOT  T-REF-RAW 7 + -8 AND CONSTANT T-REF
CREATE T-LOC-RAW QLOC-SIZE 7 + ALLOT  T-LOC-RAW 7 + -8 AND CONSTANT T-LOC
CREATE T-INST-RAW 64 ALLOT
T-ARGS CV-INIT
: T-HANDLER  ( i -- )
    DUP T-CAP CAP-DESC-INIT
    CAP-K-COMMAND OVER T-CAP CAP.KIND !
    S" test.open" 2 PICK T-CAP DUP >R CAP.ID-U ! R> CAP.ID-A !
    CAP-E-NAVIGATE OVER T-CAP CAP.EFFECTS !
    DUP T-INTENT CINT-DESC-INIT
    S" resource.open" 2 PICK T-INTENT DUP >R CINTD.ID-U ! R> CINTD.ID-A !
    DUP T-CAP OVER T-INTENT CINTD.CAP !
    DUP T-COMP COMP-DESC-INIT
    S" org.test.handler" 2 PICK T-COMP DUP >R COMP.ID-U ! R> COMP.ID-A !
    S" 1.0.0" 2 PICK T-COMP DUP >R COMP.VERSION-U ! R> COMP.VERSION-A !
    DUP T-CAP OVER T-COMP COMP.CAPS-A !  1 OVER T-COMP COMP.CAPS-N !
    DUP T-INTENT OVER T-COMP COMP.INTENTS-A !  1 SWAP T-COMP COMP.INTENTS-N ! ;
: T-SETUP  ( -- )
    0 T-HANDLER 1 T-HANDLER
    S" org.test.library" 1 T-INTENT DUP >R CINTD.OWNER-U ! R> CINTD.OWNER-A !
    S" collection" 1 T-INTENT DUP >R CINTD.KIND-U ! R> CINTD.KIND-A !
    \ The component that projects the live reference, as Daybook's document is.
    2 T-COMP COMP-DESC-INIT
    S" org.test.document" 2 T-COMP DUP >R COMP.ID-U ! R> COMP.ID-A !
    T-INST-RAW 64 0 FILL  2 T-COMP T-INST-RAW CINST.DESC !
    CINT-NEW THROW T-ROUTER !
    0 T-COMP T-ROUTER @ CINT-REGISTER-COMP THROW
    1 T-COMP T-ROUTER @ CINT-REGISTER-COMP THROW ;
T-SETUP
\ The resolver: reference identity bytes 5 are live, projected by the
\ instance above; nothing else is.
: T-LIVE  ( reference data -- instance | 0 )
    DROP RREF.ID C@ 5 = IF T-INST-RAW ELSE 0 THEN ;
\ The handler the router selects for the selector made from T-ARGS:
\ PLAIN 0, OWNED 1, or -1, with the negotiation's status.
: T-ROUTE  ( -- handler status )
    T-SEL CINT-SELECTOR-INIT
    S" resource.open" T-SEL CINTS.ID-U ! T-SEL CINTS.ID-A !
    T-ARGS ['] T-LIVE 0 T-SEL CINT-LOCATOR-SELECTOR
    T-SEL T-ROUTER @ CINT-RESOLVE-SELECTOR
    SWAP DUP 0= IF DROP -1 SWAP EXIT THEN
    CIE.COMP-DESC @ 1 T-COMP = IF 1 ELSE 0 THEN SWAP ;
: T-SEL-KIND$  ( -- a u ) T-SEL CINTS.KIND-A @ T-SEL CINTS.KIND-U @ ;
: T-SEL-OWNER$  ( -- a u ) T-SEL CINTS.OWNER-A @ T-SEL CINTS.OWNER-U @ ;
: A-REF  ( byte -- )
    T-REF RREF-INIT T-REF RREF.ID 32 ROT FILL T-REF T-ARGS IRES-RREF! THROW ;
"""

SUITE = NativeForth(("interop/intent-locator.f",),
                    prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def run(forth, lines: list[str]) -> list[str]:
    output = forth.run(lines, 2_000_000_000).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


def test_the_intent_alone_is_ambiguous_between_two_handlers(forth):
    lines = run(forth, [
        ": T-NONE  T-ARGS CV-FREE T-ROUTE . . ; T-NONE CR",
    ])
    assert lines[0].split() == [str(AMBIGUOUS), "-1"]


def test_a_files_locator_goes_to_the_handler_of_anything(forth):
    lines = run(forth, [
        ': T-VFS  S" vfs://documents/notes.md" T-ARGS CV-RESOURCE! THROW T-ROUTE . . ; T-VFS CR',
        "T-SEL-KIND$ TYPE CR",
    ])
    assert lines[0].split() == [str(OK), str(PLAIN)]
    assert lines[1] == "file"


@pytest.mark.parametrize(("owner", "handler", "status"), [
    ("org.test.library", OWNED, OK),
    ("org.test.other", PLAIN, OK),
])
@pytest.mark.parametrize("byte", (4, 5), ids=("unprojected", "projected"))
def test_a_qualified_locator_names_its_owner(forth, owner, handler, status, byte):
    """A locator of the declaring handler's owner goes to it, outranking the
    handler of anything; another owner's goes to the handler of anything.
    The selector names no kind, so a reference the resolver finds projected
    goes the same way."""

    lines = run(forth, [
        f': T-QLOC  T-REF RREF-INIT T-REF RREF.ID 32 {byte} FILL '
        f'S" {owner}" T-REF T-LOC QLOC-IDENTITY! THROW T-LOC T-ARGS QLOC-VALUE! THROW '
        f'T-ROUTE . . ; T-QLOC CR',
        "T-SEL-OWNER$ TYPE CR",
        "T-SEL-KIND$ NIP . CR",
    ])
    assert lines[0].split() == [str(status), str(handler)]
    assert lines[1] == owner
    assert lines[2] == "0"


def test_a_reference_names_the_component_that_projects_it(forth):
    """A reference the resolver finds projected names that component as the
    kind, which the declaring handler does not open; one nothing projects
    names nothing, so the tie stays."""

    lines = run(forth, [
        ": T-LIVE-REF  5 A-REF T-ROUTE . . ; T-LIVE-REF CR",
        "T-SEL-KIND$ TYPE CR",
        ": T-DEAD-REF  6 A-REF T-ROUTE . . ; T-DEAD-REF CR",
        "T-SEL-KIND$ NIP . CR",
    ])
    assert lines[0].split() == [str(OK), str(PLAIN)]
    assert lines[1] == "org.test.document"
    assert lines[2].split() == [str(AMBIGUOUS), "-1"]
    assert lines[3] == "0"


@pytest.mark.parametrize(("owner", "handler"), [
    ("org.test.library", OWNED),
    ("org.test.other", PLAIN),
])
def test_a_request_addressed_to_a_destination_names_its_owner(forth, owner, handler):
    """Arguments that are no locator, with a qualified locator under
    destination and content beside it, name the destination's owner."""

    lines = run(forth, [
        f': T-DEST  T-REF RREF-INIT T-REF RREF.ID 32 4 FILL '
        f'S" {owner}" T-REF T-LOC QLOC-IDENTITY! THROW T-ARGS CV-FREE 2 T-ARGS CV-MAP! THROW '
        f'S" destination" 0 T-ARGS CV-MAP-SLOT! THROW T-LOC SWAP QLOC-VALUE! THROW '
        f'S" content" 1 T-ARGS CV-MAP-SLOT! THROW >R S" Hello" R> CV-STRING! THROW '
        f'T-ROUTE . . ; T-DEST CR',
        "T-SEL-OWNER$ TYPE CR",
        # A map with neither names nothing: the tie stays.
        ': T-BARE  T-ARGS CV-FREE 1 T-ARGS CV-MAP! THROW '
        'S" content" 0 T-ARGS CV-MAP-SLOT! THROW >R S" Hi" R> CV-STRING! THROW '
        'T-ROUTE . . ; T-BARE CR',
    ])
    assert lines[0].split() == [str(OK), str(handler)]
    assert lines[1] == owner
    assert lines[2].split() == [str(AMBIGUOUS), "-1"]
