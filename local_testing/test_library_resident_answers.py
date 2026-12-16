#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Library's resident answers Library's operations, and a created document
goes into a collection with its lineage.

Library runs in the native simulator over the RAM volume of the realize
suite (test_library_realize.py): Library's realize word makes a store in
the home holding the collection "corpus" of two captures, and Library's
resident opens over it as Desk opens it (test_library_resident.py).  Each
operation's handler runs with the resident's instance as its target, as
the request bus calls it once Desk has registered that instance, so the
handler works through the resident's runtime and capability work with no
lens open (capabilities.f, resident.f).

The suite checks library.status through the resident; a document created
into the collection with a lineage citing a capture's exact version: the
collection holds it at its next revision, the receipt gives that revision
and the collection's request seal under the keys a collection-scoped read
takes, library.document.query on the collection lists it after the
collection's two captures, and the document records one derived-from
fact; the same invocation again changes nothing; a create naming no
collection joins none, and its receipt gives no collection state; each refusal changes nothing: a collection Library does not
hold, a lineage entry whose digest or revision is not a version Library
holds, a document Library does not hold, and one version named twice;
library.collection.open, which only a lens can show, is refused by the
resident; a capability call checks the store's whole structure once;
and once the resident closes, its instance answers nothing.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth
from test_library_realize import PRELUDE as REALIZE_PRELUDE

PRELUDE = REALIZE_PRELUDE + r"""
LIBRARY-APPLET-CAPABILITIES-SETUP
CREATE FI COMP-INST ALLOT  FI COMP-INST 0 FILL
CREATE ACT-RAW RACT-SIZE 7 + ALLOT  ACT-RAW 7 + -8 AND CONSTANT ACT
VARIABLE ST
\ Opens the resident as Desk does, over an activation whose store set has
\ Library's home, with FI as its instance.
: T-RESIDENT  ( -- )
    ACT RACT-SIZE 0 FILL  T-SET @ ACT RACT.STORE !  FI ACT RACT.INSTANCE !
    LIBRARY-RESIDENT RES.STATE-SIZE @ DUP ALLOCATE THROW DUP ST ! SWAP 0 FILL
    ACT ST @ LIBRARY-RESIDENT RES-OPEN . CR ;
: T-RESIDENT-CLOSE  ( -- ) ST @ LIBRARY-RESIDENT RES-CLOSE ST @ FREE ;
: T-RT  ( -- runtime ) ST @ _LBR.RUNTIME @ ;
: T-SVC  ( -- service work ) T-RT LIBRARY-RUNTIME-SERVICE T-RT LIBRARY-RUNTIME-SERVICE-WORK ;
: T-GEN  ( -- generation ) T-RT LIBRARY-RUNTIME-SERVICE-WORK LIBRARY-SERVICE-LOGICAL-GENERATION@ ;
\ A request whose invocation is 32 bytes of BYTE.
VARIABLE RQ1  CBR-NEW THROW RQ1 !
VARIABLE AS
: T-INVOKE  ( byte -- ) RQ1 @ CBR.INVOCATION-ID 32 ROT FILL ;
: A-MAP  ( n -- ) RQ1 @ CBR.ARGS DUP CV-FREE CV-MAP! THROW 0 AS ! ;
: A-KEY  ( key-a key-u -- value ) AS @ RQ1 @ CBR.ARGS CV-MAP-SLOT! THROW 1 AS +! ;
\ Runs CAP's handler with the resident's instance as its target.
: T-CALL  ( cap -- status ) CAP.HANDLER-XT @ RQ1 @ FI ROT EXECUTE ;
: R-FIELD  ( key-a key-u -- value ) RQ1 @ CBR.RESULT CV-MAP-FIND ;
CREATE HEXB 64 ALLOT
CREATE REF1-RAW RREF-SIZE 7 + ALLOT  REF1-RAW 7 + -8 AND CONSTANT REF1
\ The collection the realize word made, into COL.
: T-COLL  ( -- status )
    RD LIBRARY-COLLECTION-READ-REQUEST-INIT
    RQ PRQ.LOCATOR QLOC.REF RREF.ID RD LSCRR.RID RID-COPY COL RD LSCRR.RESULT !
    RD T-SVC LIBRARY-SERVICE-READ-COLLECTION ;
: T-COLL.  ( -- ) T-COLL . COL LIBPAC.MEMBER-N @ . COL LIBPAC.REVISION @ . T-GEN . CR ;
\ The document DOC-ID names, its current version into ENT.
: T-READ  ( -- status )
    DQ LIBRARY-DOCUMENT-READ-REQUEST-INIT DOC-ID DQ LSDQR.RID RID-COPY
    ENT DQ LSDQR.ENTRY ! DSC DQ LSDQR.DESCRIPTOR !
    DQ T-SVC LIBRARY-SERVICE-READ-CURRENT ;
\ The create's operands: the generation now, TITLE, Markdown, CONTENT;
\ N slots in all.
: A-DOC  ( title-a title-u content-a content-u n -- )
    A-MAP
    S" expected_logical_generation" A-KEY T-GEN SWAP CV-INT!
    2SWAP S" title" A-KEY CV-STRING! THROW
    S" media_type" A-KEY >R S" text/markdown" R> CV-STRING! THROW
    S" content" A-KEY CV-STRING! THROW ;
\ The collection operand: the realized collection, or one with identity
\ 32 bytes of BYTE.
: A-INTO  ( -- )
    S" collection" A-KEY REF1 RREF-INIT
    RQ PRQ.LOCATOR QLOC.REF RREF.ID REF1 RREF.ID RID-COPY REF1 SWAP IRES-RREF! THROW ;
: A-INTO-OTHER  ( byte -- )
    S" collection" A-KEY REF1 RREF-INIT SWAP REF1 RREF.ID 32 ROT FILL
    REF1 SWAP IRES-RREF! THROW ;
\ The lineage operand of N entries, each citing the version in ENT, its
\ revision moved by DELTA.
VARIABLE LN  VARIABLE LI  VARIABLE LD
: L-BEGIN  ( n -- ) S" lineage" A-KEY DUP LN ! CV-LIST! THROW ;
: L-ITEM  ( index delta -- )
    LD ! LN @ CV-LIST-NTH LI !
    3 LI @ CV-MAP! THROW
    S" resource" 0 LI @ CV-MAP-SLOT! THROW
        REF1 RREF-INIT ENT LIBE.ID REF1 RREF.ID RID-COPY REF1 SWAP IRES-RREF! THROW
    S" domain_revision" 1 LI @ CV-MAP-SLOT! THROW
        ENT LIBE.DOMAIN-REVISION @ LD @ + SWAP CV-INT!
    S" content_digest" 2 LI @ CV-MAP-SLOT! THROW
        ENT LIBE.CONTENT-DIGEST HEXB SHA3-256->HEX DROP
        HEXB SHA3-256-HEX-LEN ROT CV-STRING! THROW ;
\ The query operands for the collection as T-COLL read it.
: A-QUERY  ( -- )
    5 A-MAP A-INTO
    S" collection_domain_revision" A-KEY COL LIBPAC.REVISION @ SWAP CV-INT!
    S" request_digest" A-KEY >R COL LIBPAC.REQUEST-SEAL HEXB SHA3-256->HEX DROP
        HEXB SHA3-256-HEX-LEN R> CV-STRING! THROW
    S" after" A-KEY CV-NULL!
    S" limit" A-KEY 32 SWAP CV-INT! ;
\ The titles the query answered, after their count.
: Q-TITLES.  ( -- )
    S" documents" R-FIELD DUP CV-LEN@ DUP . 0 ?DO
        I OVER CV-LIST-NTH S" title" ROT CV-MAP-FIND DUP CV-DATA@ SWAP CV-LEN@ TYPE SPACE
    LOOP DROP CR ;
\ The created document the answer names, as DOC-ID.
CREATE ENT-REF-RAW RREF-SIZE 7 + ALLOT  ENT-REF-RAW 7 + -8 AND CONSTANT ENT-REF
: R-DOC  ( -- ) S" resource" R-FIELD ENT-REF IRES-RREF@ DROP ENT-REF RREF.ID DOC-ID RID-COPY ;
\ The collection state the answer gives: its revision, 0 for none, and
\ whether its digest is the request seal of the collection in COL.
: R-COLL.  ( -- )
    S" collection_domain_revision" R-FIELD ?DUP IF CV-DATA@ ELSE 0 THEN .
    S" request_digest" R-FIELD ?DUP IF
        COL LIBPAC.REQUEST-SEAL HEXB SHA3-256->HEX DROP
        DUP CV-DATA@ SWAP CV-LEN@ HEXB SHA3-256-HEX-LEN STR-STR=
    ELSE 0 THEN . CR ;
"""

SUITE = NativeForth(("tui/applets/library/realize.f", "tui/applets/library/library.f"),
                    prelude=tuple(PRELUDE.strip().splitlines()),
                    load_steps=12_000_000_000)


@pytest.fixture(scope="module")
def forth():
    machine = SUITE.shared()
    rows = lines_of(machine, [
        'S" # Orbits Kepler." S" /seeds/orbits.md" T-WRITE',
        'S" Moons of Jupiter" S" /seeds/moons.txt" T-WRITE',
        'S" corpus" T-REQ S" /seeds" T-SEED T-REALIZE',
        "T-RESIDENT",
    ])
    assert rows == ["0", "0"], rows
    return machine


def lines_of(forth, program: list[str], max_steps: int = 20_000_000_000) -> list[str]:
    output = forth.run(program, max_steps).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


def status(name: str) -> str:
    return f"CBUS-S-{name}"


def test_the_resident_answers_library_status(forth):
    rows = lines_of(forth, [
        f"1 T-INVOKE 0 A-MAP LIBRARY-CAP-STATUS T-CALL {status('OK')} = .",
        'S" ready" R-FIELD CV-DATA@ . S" logical_generation" R-FIELD CV-DATA@ T-GEN = . CR',
    ])
    assert rows == ["-1 -1 -1"]


def test_a_document_goes_into_the_collection_with_its_lineage(forth):
    orbits = ("DOC-ID 32 0 FILL " +
              " ".join(f"{byte} DOC-ID {index} + C!"
                       for index, byte in enumerate(_capture(b"/seeds/orbits.md"))))
    rows = lines_of(forth, [
        "T-COLL.",
        f"{orbits} T-READ . CR",
        ': T-MAKE  S" Kepler summary" S" Orbits are ellipses." 6 A-DOC A-INTO 1 L-BEGIN 0 0 L-ITEM ; '
        f"2 T-INVOKE T-MAKE LIBRARY-CAP-DOCUMENT-CREATE T-CALL {status('OK')} = . CR",
        "T-COLL.",
        "R-COLL.",
        "R-DOC T-READ . ENT LIBE.LINEAGE-N @ . ENT LIBE.TITLE ENT LIBE.TITLE-U @ TYPE CR",
        "T-COLL DROP A-QUERY LIBRARY-CAP-DOCUMENT-QUERY T-CALL . Q-TITLES.",
        # The same invocation again changes nothing.
        f"{orbits} T-READ DROP 2 T-INVOKE T-MAKE LIBRARY-CAP-DOCUMENT-CREATE T-CALL "
        f"{status('NO-EFFECT')} = . CR",
        "T-COLL.",
    ])
    assert rows[0].split()[:3] == ["0", "2", "1"]
    generation = int(rows[0].split()[3])
    assert rows[1] == "0"
    assert rows[2] == "-1"
    # One more member at the next revision; the create and the addition
    # each advanced the logical generation.
    assert rows[3].split() == ["0", "3", "2", str(generation + 2)]
    # The receipt gives the collection's revision after the addition and
    # its request seal, the exact state a read of it takes next.
    assert rows[4] == "2 -1"
    assert rows[5] == "0 1 Kepler summary"
    # The query lists every text member of the collection, the captures
    # and then the new document, in the order of their creation.
    assert rows[6] == "0 3 moons.txt orbits.md Kepler summary"
    assert rows[7] == "-1"
    assert rows[8] == rows[3]


def test_a_create_naming_no_collection_joins_none(forth):
    rows = lines_of(forth, [
        "T-COLL.",
        ': T-LOOSE  S" Loose note" S" Not in a collection." 4 A-DOC ; '
        f"3 T-INVOKE T-LOOSE LIBRARY-CAP-DOCUMENT-CREATE T-CALL {status('OK')} = . CR",
        "T-COLL.",
        "R-COLL.",
    ])
    members, revision, generation = (int(n) for n in rows[0].split()[1:])
    assert rows[1] == "-1"
    assert rows[2].split() == ["0", str(members), str(revision), str(generation + 1)]
    assert rows[3] == "0 0"


def _capture(path: bytes) -> list[int]:
    from test_library_realize import CAPTURE, derived
    return derived(CAPTURE, b"corpus", path)


@pytest.mark.parametrize(("operands", "refusal"), [
    ("A-DOC 7 A-INTO-OTHER", "NOT-FOUND"),
    ("A-DOC A-INTO 1 L-BEGIN ENT LIBE.CONTENT-DIGEST DUP C@ 1 XOR SWAP C! 0 0 L-ITEM", "INVALID"),
    ("A-DOC A-INTO 1 L-BEGIN 0 1 L-ITEM", "INVALID"),
    ("A-DOC A-INTO 2 L-BEGIN 0 0 L-ITEM 1 0 L-ITEM", "INVALID"),
    ("A-DOC A-INTO 1 L-BEGIN ENT LIBE.ID 32 9 FILL 0 0 L-ITEM", "NOT-FOUND"),
], ids=("collection-not-held", "digest", "revision-ahead", "named-twice", "document-not-held"))
def test_each_refusal_changes_nothing(forth, operands, refusal):
    orbits = ("DOC-ID 32 0 FILL " +
              " ".join(f"{byte} DOC-ID {index} + C!"
                       for index, byte in enumerate(_capture(b"/seeds/orbits.md"))))
    slots = 6 if "A-INTO" in operands and "L-BEGIN" in operands else 5
    rows = lines_of(forth, [
        "T-COLL.",
        f"{orbits} T-READ DROP",
        f': T-BAD  S" Refused" S" Nothing." {slots} {operands} ; '
        f"4 T-INVOKE T-BAD LIBRARY-CAP-DOCUMENT-CREATE T-CALL {status(refusal)} = . CR",
        "T-COLL.",
    ])
    assert rows[1] == "-1", rows
    assert rows[2] == rows[0]


def test_the_resident_shows_no_collection(forth):
    rows = lines_of(forth, [
        ': T-OPEN-ARGS  RQ PRQ.LOCATOR RQ1 @ CBR.ARGS DUP CV-FREE QLOC-VALUE! THROW ; '
        f"T-OPEN-ARGS LIBRARY-CAP-COLLECTION-OPEN T-CALL {status('NO-HANDLER')} = . CR",
    ])
    assert rows == ["-1"]


def test_library_declares_resource_open_on_its_collections(forth):
    rows = lines_of(forth, [
        "_LIBRARY-APPLET-COMP-SETUP LIBRARY-APPLET-COMP-DESC COMP.INTENTS-N @ . "
        "LIBRARY-APPLET-INTENTS DUP CINTD.ID-A @ OVER CINTD.ID-U @ TYPE SPACE "
        "DUP CINTD.OWNER-A @ OVER CINTD.OWNER-U @ TYPE SPACE "
        "DUP CINTD.KIND-A @ OVER CINTD.KIND-U @ TYPE SPACE "
        "CINTD.CAP @ LIBRARY-CAP-COLLECTION-OPEN = . CR",
        "LIBRARY-RESIDENT RES-ANSWERS? . CR",
    ])
    assert rows == ["6 resource.open org.akashic.library collection -1", "-1"]


def test_library_declares_the_operations_another_applet_asks_of_it(forth):
    """Each operation another applet asks of Library through Desk is an
    intent of its own id, declared by Library's owner and no kind."""
    rows = lines_of(forth, [
        ": T-INTENTS  6 1 DO I LIBRARY-APPLET-INTENT "
        "DUP CINTD.ID-A @ OVER CINTD.ID-U @ TYPE SPACE "
        "DUP CINTD.OWNER-A @ OVER CINTD.OWNER-U @ TYPE SPACE "
        "DUP CINTD.KIND-U @ . "
        "DUP CINTD.ID-A @ OVER CINTD.ID-U @ ROT CINTD.CAP @ DUP CAP.ID-A @ SWAP CAP.ID-U @ STR-STR= . CR LOOP ; "
        "_LIBRARY-APPLET-COMP-SETUP T-INTENTS",
    ])
    assert rows == [
        "library.document.create org.akashic.library 0 -1",
        "library.document.facts org.akashic.library 0 -1",
        "library.document.record-delivery org.akashic.library 0 -1",
        "library.collection.describe org.akashic.library 0 -1",
        "library.status org.akashic.library 0 -1",
    ]


def test_a_capability_call_checks_the_store_once(forth):
    """However many of Library's words a handler reaches, the call checks
    the store's whole structure once (LIBRARY-REPOSITORY-CHECKS)."""

    rows = lines_of(forth, [
        "VARIABLE K0 : K-BEGIN  LIBRARY-REPOSITORY-CHECKS @ K0 ! ; "
        ": K.  LIBRARY-REPOSITORY-CHECKS @ K0 @ - . ;",
        ': T-MORE  S" Second summary" S" Moons are many." 5 A-DOC A-INTO ; '
        "6 T-INVOKE T-MORE K-BEGIN LIBRARY-CAP-DOCUMENT-CREATE T-CALL . K. CR",
        "T-COLL DROP A-QUERY K-BEGIN LIBRARY-CAP-DOCUMENT-QUERY T-CALL . K. CR",
    ])
    assert rows == ["0 1", "0 1"]


def test_a_closed_resident_answers_nothing(forth):
    rows = lines_of(forth, [
        "T-RESIDENT-CLOSE FI LIBRARY-RESIDENT-CONTEXT . . CR",
        f"5 T-INVOKE 0 A-MAP LIBRARY-CAP-STATUS T-CALL {status('BUSY')} = . CR",
    ])
    assert rows == ["0 0", "-1"]
