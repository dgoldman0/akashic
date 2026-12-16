#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A Library collection's change feed, library.collection.changes.

Library runs in the native simulator over the RAM volume of the realize
suite (test_library_realize.py): Library's realize word makes a store in
the home holding the collection "corpus" of two captures, and Library's
resident opens over it as Desk opens it, so each handler runs with the
resident's instance as its target (test_library_resident_answers.py).

The feed follows the change-feed contract (interop/change-feed.f): each
member added to the collection or removed from it is a change, numbered
from 1 in the order the changes committed, and a change's number is its
cursor.  The suite checks that the collection's two first members are its
first two changes; that a probe, a limit of 0, answers where the feed ends
with no change; that a page answers as many changes as its limit asks,
and the cursor to follow from; that a cursor past the last change, a
cursor that is a string and a collection Library does not hold are each
refused; that every answer passes the contract's check and the
operation's own answer schema; that a request that waits while nothing
follows its cursor is held, costs the resident's tick no call over the
store while nothing commits, and completes with the next change once a
document is created into the collection; that a held request its asker
cancels completes as cancelled at the next tick, and one still held when
the resident closes completes as cancelled; that replacing the collection's
members records each member it loses as a removal, with the member's
exact version and the collection's revision with the change; and that a
change at its longest, a removal whose numbers have 19 digits, takes the
320 bytes of compact JSON the operation's largest result counts for each
of its 32 changes.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth
from test_library_resident_answers import PRELUDE as RESIDENT_PRELUDE

PRELUDE = RESIDENT_PRELUDE + r"""
\ The feed's request, apart from RQ1, so a create can run while it waits.
VARIABLE RQ2  CBR-NEW THROW RQ2 !
VARIABLE FS  VARIABLE FA  VARIABLE FL  VARIABLE FW
\ The collection the feed names: the realized one, or with CB nonzero one
\ whose identity is 32 bytes of CB; with FT set its cursor is a string.
VARIABLE CB  0 CB !  VARIABLE FT  0 FT !
: F-KEY  ( key-a key-u -- value ) FS @ RQ2 @ CBR.ARGS CV-MAP-SLOT! THROW 1 FS +! ;
\ The operands: AFTER, -1 for null; LIMIT; WAIT?.
: F-ARGS  ( after limit wait? -- )
    FW ! FL ! FA !
    0 RQ2 @ CBR.FLAGS !  RQ2 @ CBR.RESULT CV-FREE
    RQ2 @ CBR.ARGS DUP CV-FREE 4 SWAP CV-MAP! THROW 0 FS !
    S" collection" F-KEY REF1 RREF-INIT
    CB @ IF
        REF1 RREF.ID 32 CB @ FILL
    ELSE
        RQ PRQ.LOCATOR QLOC.REF RREF.ID REF1 RREF.ID RID-COPY
    THEN
    REF1 SWAP IRES-RREF! THROW
    S" after" F-KEY FT @ IF
        S" 1" ROT CV-STRING! THROW
    ELSE
        FA @ 0< IF CV-NULL! ELSE FA @ SWAP CV-INT! THEN
    THEN
    S" limit" F-KEY FL @ SWAP CV-INT!
    S" wait" F-KEY FW @ SWAP CV-BOOL! ;
: F-CALL  ( -- status ) RQ2 @ FI LIBRARY-CAP-COLLECTION-CHANGES CAP.HANDLER-XT @ EXECUTE ;
\ The request bus keeps a request its handler accepted as deferred.
: F-DEFER  ( -- ) CBUS-S-ACCEPTED RQ2 @ CBR.STATUS ! RQ2 @ CBR-LIFECYCLE-DEFER ;
\ The calls over the store since K-BEGIN, each one whole check.
VARIABLE K1
: K-BEGIN  ( -- ) LIBRARY-REPOSITORY-CHECKS @ K1 ! ;
: K.  ( -- ) LIBRARY-REPOSITORY-CHECKS @ K1 @ - . ;
-1 1 RSHIFT CONSTANT MAXN
: F-FIELD  ( key-a key-u -- value ) RQ2 @ CBR.RESULT CV-MAP-FIND ;
\ The answer: its count of changes, each change's kind, cursor, domain
\ revision and collection revision, then next, end and gap.
: F.  ( -- )
    S" changes" F-FIELD DUP CV-LEN@ DUP . 0 ?DO
        I OVER CV-LIST-NTH
        S" kind" 2 PICK CV-MAP-FIND DUP CV-DATA@ SWAP CV-LEN@ TYPE SPACE
        S" at" 2 PICK CV-MAP-FIND CV-DATA@ .
        S" domain_revision" 2 PICK CV-MAP-FIND CV-DATA@ .
        S" collection_domain_revision" ROT CV-MAP-FIND CV-DATA@ .
    LOOP DROP
    S" next" F-FIELD CV-DATA@ . S" end" F-FIELD CV-DATA@ . S" gap" F-FIELD CV-DATA@ . CR ;
\ Change I of the answer.
: F-NTH  ( i -- change ) S" changes" F-FIELD CV-LIST-NTH ;
\ Whether change I names the member at DOC-ID, with its content digest.
CREATE F-REF-RAW RREF-SIZE 7 + ALLOT  F-REF-RAW 7 + -8 AND CONSTANT F-REF
: F-MEMBER?  ( i -- flag )
    F-NTH S" resource" ROT CV-MAP-FIND F-REF IRES-RREF@ DROP F-REF RREF.ID DOC-ID RID= ;
: F-DIGEST?  ( i -- flag )
    F-NTH S" content_digest" ROT CV-MAP-FIND
    ENT LIBE.CONTENT-DIGEST HEXB SHA3-256->HEX DROP
    DUP CV-DATA@ SWAP CV-LEN@ HEXB SHA3-256-HEX-LEN STR-STR= ;
\ The change of the first two that names the member at DOC-ID.
: F-WHICH  ( -- i ) 0 F-MEMBER? IF 0 ELSE 1 THEN ;
\ Whether the answer passes the contract's check for LIMIT and the
\ operation's answer schema, and fits its largest result as plain JSON.
CREATE F-JSON 16384 ALLOT
: F-CHECKED.  ( limit -- )
    RQ2 @ CBR.RESULT SWAP CFEED-CHECK .
    RQ2 @ CBR.RESULT LIBRARY-CAP-COLLECTION-CHANGES CAP.OUT-SCHEMA @ CS-VALIDATE-DEEP .
    RQ2 @ CBR.RESULT F-JSON 16384 IVJSON-ENCODE .
    LIBRARY-CAP-COLLECTION-CHANGES CAP.MAX-RESULT @ > 0= . CR ;
: F-HELD  ( -- n ) ST @ _LBR.WORK @ LIBRARY-CAPABILITY-WORK-HELD-N ;
: F-TICK  ( -- ) T-RT ST @ _LBR.WORK @ LIBRARY-FEEDS-TICK ;
: F-STATUS  ( -- status ) RQ2 @ CBR.STATUS @ ;
\ The collection's revision now, after T-COLL.
: C-REV  ( -- n ) COL LIBPAC.REVISION @ ;
: C-END  ( -- n ) COL LIBPAC.CHANGES @ ;
\ Replaces the collection's members with the one at DOC-ID.
CREATE NX-RAW LIBPA-COLLECTION-SIZE 7 + ALLOT  NX-RAW 7 + -8 AND CONSTANT NX
CREATE NR-RAW LIBPA-COLLECTION-SIZE 7 + ALLOT  NR-RAW 7 + -8 AND CONSTANT NR
CREATE WR-RAW LIBRARY-COLLECTION-WRITE-REQUEST-SIZE 7 + ALLOT  WR-RAW 7 + -8 AND CONSTANT WR
: T-KEEP-ONE  ( -- status )
    T-COLL DROP
    COL NX LIBPA-COLLECTION-SIZE MOVE
    C-REV 1+ NX LIBC.REVISION !  1 NX LIBC.MEMBER-N !
    T-SVC NIP LIBRARY-SERVICE-NEXT-MUTATION@ NX LIBC.MUTATION-SEQUENCE !
    WR LIBRARY-COLLECTION-WRITE-REQUEST-INIT
    NX WR LSCWR.COLLECTION !  DOC-ID WR LSCWR.MEMBERS !  1 WR LSCWR.MEMBER-N !
    T-GEN WR LSCWR.EXPECTED-LOGICAL !  C-REV WR LSCWR.EXPECTED-REVISION !
    NR WR LSCWR.RESULT !
    WR T-SVC LIBRARY-SERVICE-REPLACE-COLLECTION ;
\ Change I at its longest: a removal, its numbers of 19 digits, as plain
\ JSON, its length.
: F-LONGEST  ( i -- u )
    F-NTH >R
    MAXN S" at" R@ CV-MAP-FIND CV.DATA !
    MAXN S" domain_revision" R@ CV-MAP-FIND CV.DATA !
    MAXN S" collection_domain_revision" R@ CV-MAP-FIND CV.DATA !
    S" removed" S" kind" R@ CV-MAP-FIND CV-STRING! THROW
    R> F-JSON 16384 IVJSON-ENCODE THROW ;
\ The answer with no change at its longest, its cursors of 19 digits.
: F-EMPTY-LONGEST  ( -- u )
    MAXN S" next" F-FIELD CV.DATA !  MAXN S" end" F-FIELD CV.DATA !
    RQ2 @ CBR.RESULT F-JSON 16384 IVJSON-ENCODE THROW ;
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


def _capture(path: bytes) -> list[int]:
    from test_library_realize import CAPTURE, derived
    return derived(CAPTURE, b"corpus", path)


def _doc_id(path: bytes) -> str:
    return ("DOC-ID 32 0 FILL " +
            " ".join(f"{byte} DOC-ID {index} + C!" for index, byte in enumerate(_capture(path))))


def test_the_first_members_are_the_first_changes(forth):
    rows = lines_of(forth, [
        "T-COLL DROP C-REV . C-END . CR",
        # A probe answers where the feed ends, with no change.
        f"-1 0 0 F-ARGS F-CALL {status('OK')} = . F.",
        "0 F-CHECKED.",
        "F-EMPTY-LONGEST . CR",
        # A page answers both changes, oldest first.
        f"-1 32 0 F-ARGS F-CALL {status('OK')} = . F.",
        "32 F-CHECKED.",
        f"{_doc_id(b'/seeds/orbits.md')} T-READ . 0 F-MEMBER? 1 F-MEMBER? OR . F-WHICH F-DIGEST? . CR",
        f"{_doc_id(b'/seeds/moons.txt')} T-READ . 0 F-MEMBER? 1 F-MEMBER? OR . F-WHICH F-DIGEST? . CR",
        # A limit of one answers the first, and the cursor follows it.
        f"-1 1 0 F-ARGS F-CALL {status('OK')} = . F.",
        f"1 32 -1 F-ARGS F-CALL {status('OK')} = . F.",
    ])
    revision, end = (int(n) for n in rows[0].split())
    assert end == 2
    assert rows[1] == f"-1 0 0 {end} 0"
    assert rows[2] == "0 0 0 -1"
    # The answer's own bytes at their longest: with 32 changes of 320
    # bytes (test_removed_members_are_changes) and 31 commas between them,
    # the operation's largest result.
    assert rows[3] == "79"
    assert 79 + 32 * 320 + 31 == 10_350
    first, second = rows[4].split()[2:6], rows[4].split()[6:10]
    assert rows[4].split()[:2] == ["-1", "2"]
    assert first[:2] == ["added", "1"] and second[:2] == ["added", "2"]
    # Each capture is at its first revision, and the collection's revision
    # with its last change is its revision now.
    assert first[2] == second[2] == "1"
    assert int(first[3]) <= int(second[3]) == revision
    assert rows[4].split()[10:] == ["2", "2", "0"]
    assert rows[5] == "0 0 0 -1"
    assert rows[6] == "0 -1 -1"
    assert rows[7] == "0 -1 -1"
    assert rows[8].split()[:3] == ["-1", "1", "added"]
    assert rows[8].split()[-3:] == ["1", "2", "0"]
    # From 1, the second change, answered at once although the request
    # waits.
    assert rows[9].split()[:4] == ["-1", "1", "added", "2"]
    assert rows[9].split()[-3:] == ["2", "2", "0"]


@pytest.mark.parametrize(("operands", "refusal"), [
    ("C-END 1+ 32 0 F-ARGS", "INVALID"),
    ("-1 FT ! 0 32 0 F-ARGS 0 FT !", "INVALID"),
    ("7 CB ! -1 32 0 F-ARGS 0 CB !", "NOT-FOUND"),
], ids=("cursor-past-the-end", "string-cursor", "collection-not-held"))
def test_a_request_outside_the_feed_is_refused(forth, operands, refusal):
    rows = lines_of(forth, [
        f"T-COLL DROP {operands} F-CALL {status(refusal)} = . F-HELD . CR",
    ])
    assert rows == ["-1 0"]


def test_a_waiting_request_is_held_until_a_change_commits(forth):
    rows = lines_of(forth, [
        "T-COLL DROP C-END . CR",
        f"C-END 32 -1 F-ARGS F-CALL {status('ACCEPTED')} = . F-DEFER F-HELD . CR",
        # Nothing commits: the tick leaves it, with no call over the store.
        f"K-BEGIN F-TICK K. F-HELD . F-STATUS {status('OK')} = . RQ2 @ CBR-DEFERRED? . CR",
        ': T-NEXT  S" Third summary" S" Rings." 5 A-DOC A-INTO ; '
        f"7 T-INVOKE T-NEXT LIBRARY-CAP-DOCUMENT-CREATE T-CALL {status('OK')} = . R-DOC CR",
        "T-COLL DROP C-REV . C-END . CR",
        # The resident's tick answers it again, and it completes.
        f"K-BEGIN ST @ LIBRARY-RESIDENT RES-TICK DROP K. F-HELD . "
        f"F-STATUS {status('OK')} = . RQ2 @ CBR-DEFERRED? . CR",
        "F.",
        "32 F-CHECKED.",
        "T-READ . 0 F-MEMBER? . 0 F-DIGEST? . CR",
    ])
    end = int(rows[0])
    assert rows[1] == "-1 1"
    assert rows[2] == "0 1 0 -1"
    assert rows[3] == "-1"
    revision, new_end = (int(n) for n in rows[4].split())
    assert new_end == end + 1
    # One call over the store answered it, besides any upkeep the tick took.
    calls, held, ok, deferred = rows[5].split()
    assert int(calls) >= 1 and (held, ok, deferred) == ("0", "-1", "0")
    assert rows[6].split() == ["1", "added", str(new_end), "1", str(revision),
                               str(new_end), str(new_end), "0"]
    assert rows[7] == "0 0 0 -1"
    assert rows[8] == "0 -1 -1"


def test_a_cancelled_request_completes_as_cancelled(forth):
    rows = lines_of(forth, [
        f"T-COLL DROP C-END 32 -1 F-ARGS F-CALL {status('ACCEPTED')} = . F-DEFER F-HELD . CR",
        "RQ2 @ CBR.FLAGS @ CBR-F-CANCELLED OR RQ2 @ CBR.FLAGS ! "
        f"F-TICK F-HELD . F-STATUS {status('CANCELLED')} = . CR",
    ])
    assert rows == ["-1 1", "0 -1"]


def test_removed_members_are_changes(forth):
    rows = lines_of(forth, [
        "T-COLL DROP C-END . COL LIBPAC.MEMBER-N @ . CR",
        f"{_doc_id(b'/seeds/orbits.md')} T-KEEP-ONE . NR LIBPAC.REVISION @ . "
        "NR LIBPAC.CHANGES @ . NR LIBPAC.MEMBER-N @ . CR",
        f"T-COLL DROP C-REV C-END - . C-END 3 - 32 0 F-ARGS F-CALL {status('OK')} = . F.",
        "32 F-CHECKED.",
        # Neither removal names the member the collection keeps.
        "0 F-MEMBER? . 1 F-MEMBER? . 2 F-MEMBER? . CR",
        "2 F-LONGEST . CR",
    ])
    end, members = (int(n) for n in rows[0].split())
    assert members == 3
    status_, revision, new_end, kept = (int(n) for n in rows[1].split())
    assert (status_, new_end, kept) == (0, end + 2, 1)
    answer = rows[2].split()
    assert answer[1:3] == ["-1", "3"]
    # The change before them, then the two removals, at the collection's
    # new revision.
    assert answer[3:5] == ["added", str(end)]
    assert answer[7:9] == ["removed", str(end + 1)]
    assert answer[10] == str(revision)
    assert answer[11:13] == ["removed", str(end + 2)]
    assert answer[14] == str(revision)
    assert answer[15:] == [str(end + 2), str(end + 2), "0"]
    assert rows[3] == "0 0 0 -1"
    assert rows[4] == "0 0 0"
    # A change at its longest, as the operation's largest result counts it.
    assert rows[5] == "320"


def test_a_request_held_as_the_resident_closes_completes_as_cancelled(forth):
    rows = lines_of(forth, [
        f"T-COLL DROP C-END 32 -1 F-ARGS F-CALL {status('ACCEPTED')} = . F-DEFER F-HELD . CR",
        f"T-RESIDENT-CLOSE F-STATUS {status('CANCELLED')} = . RQ2 @ CBR-DEFERRED? . CR",
        "T-RESIDENT",
    ])
    assert rows == ["-1 1", "-1 0", "0"]
