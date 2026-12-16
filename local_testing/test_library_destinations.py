#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A Library document keeps the destination it is written for and the
deliveries of its versions.

Library runs in the native simulator over the RAM volume of the realize
suite, with its resident open over a store whose collection "corpus"
holds two captures, as in test_library_resident_answers.py; each
operation's handler runs with the resident's instance as its target.

The suite checks that a document created into the collection with a
destination keeps it as its destination fact, and that a name longer than
a title is refused; that library.collection.describe answers the
collection's domain revision, its request seal and its title; that
library.document.record-delivery records a delivery of the document's
version with its receipt, as the document's next domain revision with the
same content; that the same delivery again changes nothing, an uncertain
one under another attempt joins it in the facts' canonical order, and the
version whose bytes are current is still held once the deliveries have
moved the revision; that it refuses a delivery with no receipt URI, an
outcome it does not know, a version newer than the document, and a
document Library does not hold, each changing nothing; and that
library.document.facts pages the collection's documents, each with its
destination or null and its deliveries.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth
from test_library_resident_answers import PRELUDE as ANSWERS_PRELUDE, lines_of

DESTINATION = "org.akashic.streams/bluesky.post"

PRELUDE = ANSWERS_PRELUDE + r"""
\ A create into the collection whose destination is NAME.
: A-DEST-DOC  ( name-a name-u -- )
    >R >R S" Post one" S" Hello from MegaPad" 6 A-DOC A-INTO
    S" destination" A-KEY R> R> ROT CV-STRING! THROW ;
CREATE LONG-NAME 129 ALLOT  LONG-NAME 129 CHAR n FILL
\ The 64 hex digits of DIGEST under KEY.
: A-HEX  ( digest key-a key-u -- )
    A-KEY >R HEXB SHA3-256->HEX DROP HEXB SHA3-256-HEX-LEN R> CV-STRING! THROW ;
\ A delivery of the version ENT holds, its revision moved by DELTA, under
\ attempt 32 bytes of BYTE, with OUTCOME and the receipt URI and CID.
VARIABLE DELTA  CREATE ATT 32 ALLOT
VARIABLE DO-A  VARIABLE DO-U  VARIABLE DU-A  VARIABLE DU-U  VARIABLE DC-A  VARIABLE DC-U
: A-DEL  ( byte -- )
    ATT 32 ROT FILL
    8 A-MAP
    S" resource" A-KEY REF1 RREF-INIT DOC-ID REF1 RREF.ID RID-COPY REF1 SWAP IRES-RREF! THROW
    S" domain_revision" A-KEY ENT LIBE.DOMAIN-REVISION @ DELTA @ + SWAP CV-INT!
    ENT LIBE.CONTENT-DIGEST S" content_digest" A-HEX
    ATT S" attempt" A-HEX
    S" outcome" A-KEY DO-A @ DO-U @ ROT CV-STRING! THROW
    S" destination" A-KEY >R S" org.akashic.streams/bluesky.post" R> CV-STRING! THROW
    S" uri" A-KEY DU-A @ DU-U @ ROT CV-STRING! THROW
    S" cid" A-KEY DC-A @ DC-U @ ROT CV-STRING! THROW ;
CREATE URI1 64 ALLOT  CREATE CID1 64 ALLOT
S" at://did:plc:abcdefghijklmnopqrstuvwx/app.bsky.feed.post/3ke6km2rsns2l" DUP CONSTANT URI1-U URI1 SWAP CMOVE
S" bafyreia3k2gxm4r6f5ktb4ue2d6x6m5k3m5o2vqb5q3m2m5mjzt7c3q5b4" DUP CONSTANT CID1-U CID1 SWAP CMOVE
: DELIVERED  ( -- ) S" delivered" DO-U ! DO-A ! URI1 DU-A ! URI1-U DU-U ! CID1 DC-A ! CID1-U DC-U ! ;
: UNCERTAIN  ( -- ) S" uncertain" DO-U ! DO-A ! 0 DU-A ! 0 DU-U ! 0 DC-A ! 0 DC-U ! ;
\ Each row of the facts page: its title, its destination or -, and the
\ outcome of each of its deliveries.
: F-ROWS.  ( -- )
    S" documents" R-FIELD DUP CV-LEN@ DUP . 0 ?DO
        I OVER CV-LIST-NTH
        DUP S" title" ROT CV-MAP-FIND DUP CV-DATA@ SWAP CV-LEN@ TYPE ." |"
        DUP S" destination" ROT CV-MAP-FIND DUP CV-TYPE@ CV-T-NULL = IF
            DROP ." -"
        ELSE
            DUP CV-DATA@ SWAP CV-LEN@ TYPE
        THEN ." |"
        S" deliveries" ROT CV-MAP-FIND DUP CV-LEN@ 0 ?DO
            I OVER CV-LIST-NTH S" outcome" ROT CV-MAP-FIND
            DUP CV-DATA@ SWAP CV-LEN@ TYPE ." ,"
        LOOP DROP SPACE
    LOOP DROP CR ;
\ The answer's domain revision less the one ENT held.
: R-MOVED.  ( -- ) S" domain_revision" R-FIELD CV-DATA@ ENT LIBE.DOMAIN-REVISION @ - . ;
CREATE POST-ID 32 ALLOT
\ Describes the document DOC-ID names through a root over the resident's
\ service, as Library's owner publication carries one: the describe
\ word's status; whether the answer is exact, at the revision ENT holds,
\ with ENT's content digest under Library's projection contract.
CREATE DL-RAW QLOC-SIZE 7 + ALLOT  DL-RAW 7 + -8 AND CONSTANT DLOC
: T-DESCRIBE-DOC  ( -- )
    LIBRARY-PROJECTION-ROOT-SIZE ALLOCATE THROW DUP LIBRARY-PROJECTION-ROOT-SIZE 0 FILL ROOT !
    T-RT LIBRARY-RUNTIME-SERVICE ROOT @ LPR.SERVICE !
    T-RT LIBRARY-RUNTIME-SERVICE ROOT @ LPR.WORK LIBRARY-SERVICE-WORK-INIT DROP
    REF1 RREF-INIT DOC-ID REF1 RREF.ID RID-COPY
    S" org.akashic.library" REF1 DLOC QLOC-IDENTITY! DROP
    DLOC ROOT @ DESCRIBED LIBRARY-DESCRIBE .
    DESCRIBED QLOC.MODE @ QLOC-M-EXACT-DOMAIN = .
    DESCRIBED QLOC.DOMAIN-REVISION @ ENT LIBE.DOMAIN-REVISION @ = .
    DESCRIBED QLOC.STATE-DIGEST ENT LIBE.CONTENT-DIGEST RID= .
    DESCRIBED QLOC-PROJECTION$ TYPE
    ROOT @ LPR.WORK LIBRARY-SERVICE-WORK-FINI DROP ROOT @ FREE CR ;
: A-READ-REV  ( rev -- )
    >R 5 A-MAP A-INTO
    S" collection_domain_revision" A-KEY COL LIBPAC.REVISION @ SWAP CV-INT!
    S" request_digest" A-KEY >R COL LIBPAC.REQUEST-SEAL HEXB SHA3-256->HEX DROP
        HEXB SHA3-256-HEX-LEN R> CV-STRING! THROW
    S" resource" A-KEY REF1 RREF-INIT DOC-ID REF1 RREF.ID RID-COPY REF1 SWAP IRES-RREF! THROW
    S" domain_revision" A-KEY R> SWAP CV-INT! ;
"""

SUITE = NativeForth(("tui/applets/library/realize.f", "tui/applets/library/describe.f",
                     "tui/applets/library/library.f"),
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


def status(name: str) -> str:
    return f"CBUS-S-{name}"


def test_a_document_keeps_its_destination_and_its_deliveries(forth):
    rows = lines_of(forth, [
        # A name longer than a title is refused, and makes no document.
        f"1 T-INVOKE LONG-NAME 129 A-DEST-DOC LIBRARY-CAP-DOCUMENT-CREATE T-CALL {status('INVALID')} = . CR",
        f'2 T-INVOKE S" {DESTINATION}" A-DEST-DOC LIBRARY-CAP-DOCUMENT-CREATE T-CALL {status("OK")} = . CR',
        "R-DOC DOC-ID POST-ID 32 MOVE T-READ . ENT LIBE.METADATA-U @ 0> . CR",
        # The collection's exact state.
        f"3 T-INVOKE 1 A-MAP A-INTO LIBRARY-CAP-COLLECTION-DESCRIBE T-CALL {status('OK')} = .",
        "T-COLL DROP R-COLL. ",
        'S" collection_domain_revision" R-FIELD CV-DATA@ COL LIBPAC.REVISION @ = .',
        'S" title" R-FIELD DUP CV-DATA@ SWAP CV-LEN@ TYPE CR',
        # A delivery of the version, with its receipt: the next revision.
        f"0 DELTA ! DELIVERED 4 T-INVOKE 1 A-DEL LIBRARY-CAP-RECORD-DELIVERY T-CALL {status('OK')} = . R-MOVED. CR",
        # The same delivery again changes nothing.
        f"5 T-INVOKE 1 A-DEL LIBRARY-CAP-RECORD-DELIVERY T-CALL {status('NO-EFFECT')} = . R-MOVED. CR",
        # An uncertain one, under another attempt, still names the first
        # version, whose bytes are the current ones.
        f"UNCERTAIN 6 T-INVOKE 2 A-DEL LIBRARY-CAP-RECORD-DELIVERY T-CALL {status('OK')} = . R-MOVED. CR",
        # Refusals change nothing.
        f'DELIVERED 0 DU-U ! 7 T-INVOKE 3 A-DEL LIBRARY-CAP-RECORD-DELIVERY T-CALL {status("INVALID")} = . CR',
        f'DELIVERED S" maybe" DO-U ! DO-A ! 8 T-INVOKE 3 A-DEL LIBRARY-CAP-RECORD-DELIVERY T-CALL {status("INVALID")} = . CR',
        f"DELIVERED 9 DELTA ! 9 T-INVOKE 3 A-DEL LIBRARY-CAP-RECORD-DELIVERY T-CALL {status('INVALID')} = . CR",
        f"0 DELTA ! DOC-ID 32 7 FILL 10 T-INVOKE 3 A-DEL LIBRARY-CAP-RECORD-DELIVERY T-CALL {status('NOT-FOUND')} = . CR",
        # The facts page: the captures write for nothing; the document keeps
        # its destination and both deliveries, the first attempt first.
        f"T-COLL DROP A-QUERY 11 T-INVOKE LIBRARY-CAP-DOCUMENT-FACTS T-CALL {status('OK')} = . F-ROWS.",
    ])
    assert rows[0] == "-1"
    assert rows[1] == "-1"
    assert rows[2] == "0 -1"
    # describe: OK, then its revision and whether its digest is the
    # collection's request seal, as R-COLL. prints them; the revision is
    # the collection's; and its title, the binding's label.
    assert rows[3].split()[0] == "-1" and rows[3].split()[2] == "-1", rows[3]
    assert rows[4] == "-1 Sample subject"
    # The delivery is the next revision; the same one again changes
    # nothing; an uncertain one is the revision after.
    assert rows[5] == "-1 1"
    assert rows[6] == "-1 1"
    assert rows[7] == "-1 2"
    assert rows[8:12] == ["-1", "-1", "-1", "-1"]
    assert rows[12] == (f"-1 3 moons.txt|-| orbits.md|-| "
                        f"Post one|{DESTINATION}|delivered,uncertain,"), rows[12]


def test_the_describe_word_answers_a_documents_current_version(forth):
    rows = lines_of(forth, [
        "POST-ID DOC-ID 32 MOVE T-READ . CR",
        "T-DESCRIBE-DOC",
    ])
    assert rows == ["0", "0 -1 -1 -1 org.akashic.library.utf8-content.v1"]


def test_a_delivered_revision_stays_readable_and_citable_after_delivery_bumps_metadata(forth):
    """After library.document.record-delivery moves a document's domain_revision
    (here 1 -> 3) while keeping its content at content_domain_revision 1,
    library.document.read for domain_revision 1 still reads that exact version
    and library.document.create accepts domain_revision 1 in lineage, while a
    future revision (4) still conflicts."""
    rows = lines_of(forth, [
        "POST-ID DOC-ID 32 MOVE T-READ . ENT LIBE.DOMAIN-REVISION @ . CR",
        # Read domain_revision 1 (the delivered version, now behind metadata bumps).
        f"T-COLL DROP 1 A-READ-REV 20 T-INVOKE LIBRARY-CAP-DOCUMENT-READ T-CALL {status('OK')} = . "
        'S" domain_revision" R-FIELD CV-DATA@ . '
        'S" content" R-FIELD DUP CV-DATA@ SWAP CV-LEN@ TYPE CR',
        # A future revision (current + 1 = 4) still conflicts.
        f"T-COLL DROP 4 A-READ-REV 21 T-INVOKE LIBRARY-CAP-DOCUMENT-READ T-CALL {status('FAILED')} = . CR",
        # A derived document citing revision 1 (delta = -2 from current rev 3) succeeds.
        '22 T-INVOKE S" Bluesky: Post one" S" Announcement" 6 A-DOC A-INTO '
        f"1 L-BEGIN 0 -2 L-ITEM LIBRARY-CAP-DOCUMENT-CREATE T-CALL {status('OK')} = . CR",
    ])
    assert rows == [
        "0 3",
        "-1 1 Hello from MegaPad",
        "-1",
        "-1",
    ], rows
