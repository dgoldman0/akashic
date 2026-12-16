#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Daybook realizes its document for a Practice that binds it.

tui/applets/daybook/realize.f runs in the native simulator over a RAM
volume, tv, whose root is the home of Daybook's stores and holds a seed
folder.  The suite checks that the module registers Daybook's realize word
under its component, org.akashic.daybook; that the word answers the
document's identity locator, of the owner org.akashic.daybook, named from
the Practice's identity as Daybook's resident names it (the SHA3-256 of the
identity and org.akashic.resource.daybook); that a seed's file becomes the
document, written in the file Daybook's owner keeps it in, when the home
holds none, and that a document already there stays as it is; that with no
seed nothing is written; and that it refuses another owner's resource, a
seed file it cannot read, one longer than a day book's 32768 bytes and one
that is not UTF-8 text, saying why.
"""

from __future__ import annotations

import hashlib

import pytest

from native_forth import NativeForth
from test_daybook_automation_store import RAM_VFS

OK, REFUSED = 0, 1

PRELUDE = RAM_VFS + r"""
S" seeds" TV @ VFS-MKDIR DROP
\ A request as enrollment makes it: the identity 32 bytes of 7, the set of
\ Daybook's stores, whose home is the volume's root, and the binding.
CREATE RQ-RAW PRQ-SIZE 7 + ALLOT  RQ-RAW 7 + -8 AND CONSTANT RQ
CREATE PID 32 ALLOT  PID 32 7 FILL
\ The set of Daybook's stores: its home the volume's root.
VARIABLE T-SET
: T-SET-NEW  ( -- )
    S" tv" PLACES-VOLUME THROW >R S" tv-daybook" S" /" PLACE-WRITABLE R> PLACES-DECLARE THROW
    PLSET-NEW THROW >R PLACE-WRITABLE SWAP R@ PLSET-GRANT THROW R@ PLSET-HOME! R> T-SET ! ;
T-SET-NEW
: T-OWNER$  ( -- a u ) S" org.akashic.daybook" ;
: T-REQ  ( -- )
    RQ PRQ-INIT PID RQ PRQ.ID ! T-SET @ RQ PRQ.STORE !
    S" calendar" RQ PRQ-NAME! S" Calendar" RQ PRQ-LABEL! T-OWNER$ RQ PRQ-OWNER! ;
\ The seed's place: the volume's root, and a path in it.
: T-SEED  ( a u -- ) RQ PRQ-PATH! TV-PLACE RQ PRQ.IMPORT ! ;
\ Writes N bytes of the byte C to the file at A U.
: T-FILL  ( a u n c -- ) >R DUP TLEN ! TBUF SWAP R> FILL T-PUT-AT ;
\ Realizes: the status and, refused, what it says.
: T-REALIZE  ( -- )
    RQ S" org.akashic.daybook" PREALIZE-FIND EXECUTE DUP .
    PREALIZE-S-REFUSED = IF RQ PRQ-WHY$ TYPE THEN CR ;
\ The locator answered: its owner, its mode, and its resource's identity.
: T-LOCATOR  ( -- )
    RQ PRQ.LOCATOR DUP QLOC-VALID? . DUP QLOC-OWNER$ TYPE SPACE DUP QLOC.MODE @ .
    QLOC.REF RREF.ID 32 0 DO DUP I + C@ . LOOP DROP CR ;
\ The document's bytes, or -1 when the home holds none.
: T-DOCUMENT  ( -- )
    SDOC-PATH$ T-THERE? 0= IF -1 . CR EXIT THEN
    SDOC-PATH$ VFS-FF-READ TV @ VFS-OPEN? THROW
    DUP VFS-SIZE TLEN ! TBUF TLEN @ 2 PICK VFS-READ-EXACT THROW VFS-CLOSE
    TLEN @ . TBUF TLEN @ TYPE CR ;
"""

SUITE = NativeForth(("tui/applets/daybook/realize.f",),
                    prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def lines_of(forth, program: list[str], max_steps: int = 2_000_000_000) -> list[str]:
    output = forth.run(program, max_steps).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


def document_identity() -> list[int]:
    """The identity Daybook's resident gives the document of the Practice
    whose identity is 32 bytes of 7."""

    return list(hashlib.sha3_256(bytes([7]) * 32 + b"org.akashic.resource.daybook").digest())


def test_without_a_seed_it_answers_the_documents_locator(forth):
    rows = lines_of(forth, [
        "SDOC-PATH$ T-RM T-REQ T-REALIZE T-LOCATOR T-DOCUMENT",
    ])
    assert rows[0] == f"{OK}"
    owner_mode_identity = rows[1].split()
    assert owner_mode_identity[:3] == ["-1", "org.akashic.daybook", "1"]
    assert [int(n) for n in owner_mode_identity[3:]] == document_identity()
    assert rows[2] == "-1"


def test_a_seed_becomes_the_document_once(forth):
    day = "# Daybook\n\n- [ ] 2026-11-03 | Water the plants\n"
    rows = lines_of(forth, [
        'SDOC-PATH$ T-RM S" /seeds/day.md" T-RM',
        # The seed's file, written byte for byte from the test's text.
        *[f"{byte} TBUF {index} + C!" for index, byte in enumerate(day.encode())],
        f'{len(day.encode())} TLEN ! S" /seeds/day.md" T-PUT-AT',
        'T-REQ S" /seeds/day.md" T-SEED T-REALIZE T-DOCUMENT',
        # A document already there stays: the seed is sample content for a
        # new one.
        'S" /seeds/other.md" 5 65 T-FILL T-REQ S" /seeds/other.md" T-SEED T-REALIZE T-DOCUMENT',
    ])
    assert rows[0] == f"{OK}"
    assert rows[1] == f"{len(day.encode())} # Daybook"
    assert rows[2:4] == ["- [ ] 2026-11-03 | Water the plants", f"{OK}"]
    assert rows[4] == f"{len(day.encode())} # Daybook"


@pytest.mark.parametrize(
    ("setup", "said"),
    [
        ('T-REQ S" org.akashic.library" RQ PRQ-OWNER!',
         "Daybook realizes its document, whose owner is org.akashic.daybook"),
        ('T-REQ S" /seeds/absent.md" T-SEED', "its seed's file cannot be read"),
        ('S" /seeds/long.md" 32769 65 T-FILL T-REQ S" /seeds/long.md" T-SEED',
         "its seed's file is longer than a day book's 32768 bytes"),
        ('S" /seeds/bytes.md" 4 255 T-FILL T-REQ S" /seeds/bytes.md" T-SEED',
         "its seed's file is not UTF-8 text"),
    ],
)
def test_it_refuses_what_it_cannot_realize(forth, setup, said):
    rows = lines_of(forth, [f"SDOC-PATH$ T-RM {setup} T-REALIZE T-DOCUMENT"])
    assert rows[0] == f"{REFUSED} {said}"
    assert rows[1] == "-1"
