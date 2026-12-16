#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Library checks its store's whole structure once a call.

Library runs in the native simulator over the store and resident of the
resident suite (test_library_resident.py): Library's realize word makes
the collection "corpus" of two captures, and Library's resident holds the
store.  A whole check of the repository's structure, which
LIBRARY-REPOSITORY-CHECKS counts, costs about 1.7 million cycles, and a
call used to make one at every accessor it reached: an idle upkeep look
made 12, a collection read 7 and a logical generation's read 2.

The suite checks that each call now checks the store once, and prints what
each cost in cycles: upkeep looks, a collection's create, a corpus query,
a collection read and a logical generation's read.  It checks that calls
nest, the inner one taking the outer one's check, and that the next call
checks the store again; that an operation that changes the structure, as
the read-only mark does, makes the next check within its call whole again;
that a call that throws ends all the same; and that what the store refuses
it still refuses: a structure damaged between two calls at the second's
start, one damaged within a call at the next call, and a blocked store at
the operation after the block, within a call that checked it.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth
from test_library_resident import PRELUDE as RESIDENT_PRELUDE

PRELUDE = RESIDENT_PRELUDE + r"""
VARIABLE K0  VARIABLE CY0
: M-BEGIN  ( -- ) LIBRARY-REPOSITORY-CHECKS @ K0 ! PERF-CYCLES CY0 ! ;
\ How many whole checks since M-BEGIN, then the cycles.
: M-END.  ( -- ) PERF-CYCLES CY0 @ - LIBRARY-REPOSITORY-CHECKS @ K0 @ - . . CR ;
: K.  ( -- ) LIBRARY-REPOSITORY-CHECKS @ K0 @ - . ;
: T-RT  ( -- runtime ) ST @ _LBR.RUNTIME @ ;
: T-RW  ( -- work ) T-RT LIBRARY-RUNTIME-REPOSITORY-WORK ;
: T-REPO  ( -- repository ) T-RT LIBRARY-RUNTIME-REPOSITORY ;
: T-SVC  ( -- service work ) T-RT LIBRARY-RUNTIME-SERVICE T-RT LIBRARY-RUNTIME-SERVICE-WORK ;
: T-GEN  ( -- generation ) T-RT LIBRARY-RUNTIME-SERVICE-WORK LIBRARY-SERVICE-LOGICAL-GENERATION@ ;
\ An upkeep look, due now.
: M-LOOK  ( -- ) 0 T-RT _LOR-NEXT-LOOK + ! M-BEGIN T-RT LIBRARY-RUNTIME-UPKEEP DROP M-END. ;
\ The collection the realize word made, into COL.
: T-COLL  ( -- status )
    RD LIBRARY-COLLECTION-READ-REQUEST-INIT
    RQ PRQ.LOCATOR QLOC.REF RREF.ID RD LSCRR.RID RID-COPY COL RD LSCRR.RESULT !
    RD T-SVC LIBRARY-SERVICE-READ-COLLECTION ;
\ A collection of no members, its identities 32 bytes of BYTE and BYTE+1,
\ prepared; the create is measured.
CREATE CD-RAW LIBRARY-COLLECTION-INITIAL-DRAFT-SIZE 7 + ALLOT  CD-RAW 7 + -8 AND CONSTANT CD
CREATE NC-RAW LIBPA-COLLECTION-SIZE 7 + ALLOT  NC-RAW 7 + -8 AND CONSTANT NC
CREATE NR-RAW LIBPA-COLLECTION-SIZE 7 + ALLOT  NR-RAW 7 + -8 AND CONSTANT NR
CREATE CW-RAW LIBRARY-COLLECTION-WRITE-REQUEST-SIZE 7 + ALLOT  CW-RAW 7 + -8 AND CONSTANT CW
: T-MAKE-COLL  ( byte -- )
    CD LIBRARY-COLLECTION-INITIAL-DRAFT-INIT
    DUP CD LSCID.ID 32 ROT FILL  1+ CD LSCID.OPERATION-KEY 32 ROT FILL
    T-RT LIBRARY-RUNTIME-SERVICE-WORK LIBRARY-SERVICE-NEXT-MUTATION@ CD LSCID.MUTATION-SEQUENCE !
    0 CD LSCID.MEMBERS-A ! 0 CD LSCID.MEMBER-N !
    S" Reading list" DUP CD LSCID.TITLE-U ! CD LSCID.TITLE SWAP MOVE
    CD NC LIBRARY-SERVICE-PREPARE-COLLECTION-CREATE THROW
    CW LIBRARY-COLLECTION-WRITE-REQUEST-INIT NC CW LSCWR.COLLECTION !
    T-GEN CW LSCWR.EXPECTED-LOGICAL ! NR CW LSCWR.RESULT !
    M-BEGIN CW T-SVC LIBRARY-SERVICE-CREATE-COLLECTION M-END. DROP ;
\ A page of the corpus, its active documents of every kind, measured.
CREATE QR-RAW LIBRARY-CORPUS-QUERY-REQUEST-SIZE 7 + ALLOT  QR-RAW 7 + -8 AND CONSTANT QR
CREATE QP-RAW LIBRARY-QUERY-PAGE-SIZE 7 + ALLOT  QP-RAW 7 + -8 AND CONSTANT QP
CREATE QROWS 8 LIBRARY-QUERY-SUMMARY-SIZE * 7 + ALLOT
: T-QUERY  ( -- )
    QR LIBRARY-CORPUS-QUERY-REQUEST-INIT
    QROWS 7 + -8 AND 8 QP LIBRARY-CORPUS-PAGE-INIT THROW
    M-BEGIN QR QP T-SVC LIBRARY-SERVICE-CORPUS-FIRST M-END. DROP ;
\ Two validity checks: as one call, whole and then from the first.
: T-TWO  ( -- ) T-RW LIBRARY-REPOSITORY-WORK-VALID? DROP T-REPO LIBRARY-REPOSITORY-VALID? DROP ;
\ The same with the read-only mark set as it was between them.
: T-MARKED  ( -- )
    T-RW LIBRARY-REPOSITORY-WORK-VALID? DROP
    0 T-REPO LIBRARY-REPOSITORY-READ-ONLY! DROP
    T-RW LIBRARY-REPOSITORY-WORK-VALID? DROP ;
\ Runs XT as one call over the store, as a caller brackets its words,
\ ending the call when XT throws, and the throw goes on.
: T-IN-CALL  ( xt -- )
    T-RW LIBRARY-REPOSITORY-CALL-BEGIN CATCH T-RW LIBRARY-REPOSITORY-CALL-END THROW ;
\ A logical generation's read, then one within a call of its own.
: T-NESTED  ( -- ) T-GEN DROP ['] T-GEN T-IN-CALL DROP ;
: T-THROW  ( -- ) T-RW LIBRARY-REPOSITORY-WORK-VALID? DROP 77 THROW ;
\ The calls under way over the pair, and whether they checked it.
: T-CALLS.  ( -- ) T-RW _LRW.CALLS @ . T-RW _LRW.CHECKED @ . CR ;
\ A byte of the path the store's first page file keeps, flipped as a
\ wild write would leave it, which the whole check sees and a read does
\ not; and flipped back.
: T-FLIP  ( -- ) T-REPO _LIBREPO-PAGES-0$ DROP DUP C@ 1 XOR SWAP C! ;
: T-WITHIN  ( -- a b ) T-GEN T-FLIP T-GEN ;
: T-BLOCKED  ( -- a b )
    T-COLL -1 T-REPO _LIBREPO-SET-BLOCKED T-COLL 0 T-REPO _LIBREPO-SET-BLOCKED ;
"""

SUITE = NativeForth(("tui/applets/library/realize.f", "tui/applets/library/resident.f"),
                    prelude=tuple(PRELUDE.strip().splitlines()),
                    load_steps=8_000_000_000)


def lines_of(forth, program: list[str], max_steps: int = 8_000_000_000) -> list[str]:
    output = forth.run(program, max_steps).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


@pytest.fixture(scope="module")
def forth():
    machine = SUITE.shared()
    rows = lines_of(machine, [
        'S" # Orbits Kepler." S" /seeds/orbits.md" T-WRITE',
        'S" Moons of Jupiter" S" /seeds/moons.txt" T-WRITE',
        'S" corpus" T-REQ S" /seeds" T-SEED T-REALIZE',
        "T-RESIDENT",
    ])
    assert rows == ["0", "0 -1 -1"], rows
    return machine


def test_each_call_checks_the_store_once(forth):
    rows = lines_of(forth, [
        # Upkeep looks: the store's first upkeep, then looks with none.
        "M-LOOK M-LOOK M-LOOK M-LOOK",
        "5 T-MAKE-COLL",
        "T-QUERY",
        "M-BEGIN T-COLL DROP M-END.",
        "M-BEGIN T-GEN DROP M-END.",
    ])
    print("whole checks and cycles: four upkeep looks, a collection's create,")
    print("a corpus query, a collection read, a logical generation's read")
    print("\n".join(rows))
    calls = [row.split() for row in rows]
    assert [checks for checks, _ in calls] == ["1"] * len(calls), rows
    assert all(int(cycles) > 0 for _, cycles in calls)


def test_calls_nest_and_the_next_call_checks_again(forth):
    rows = lines_of(forth, [
        "M-BEGIN ' T-TWO T-IN-CALL K. T-CALLS.",
        "M-BEGIN ' T-NESTED T-IN-CALL K. CR",
        "M-BEGIN T-TWO K. CR",
        "M-BEGIN ' T-TWO T-IN-CALL ' T-TWO T-IN-CALL K. CR",
        "M-BEGIN ' T-MARKED T-IN-CALL K. T-CALLS.",
        "M-BEGIN ' T-THROW ' T-IN-CALL CATCH . DROP K. T-CALLS.",
    ])
    # One call: one check, and no call under way after it.
    assert rows[0] == "1 0 0"
    # A call within a call takes the outer one's check.
    assert rows[1] == "1"
    # Outside any call, each check is whole.
    assert rows[2] == "2"
    # Two calls in turn: one check each.
    assert rows[3] == "2"
    # The read-only mark changes the structure: the next check is whole.
    assert rows[4] == "2 0 0"
    # A call that throws ends, and the throw goes on.
    assert rows[5] == "77 1 0 0"


def test_what_the_store_refuses_it_still_refuses(forth):
    rows = lines_of(forth, [
        # Damaged between calls: each call refuses it; set right, they read.
        "T-FLIP T-GEN . T-COLL LIBRARY-SERVICE-S-INVALID = . T-FLIP T-GEN 0< . CR",
        # Damaged within a call: the call's later read takes its check,
        # and the next call refuses it.
        "' T-WITHIN T-IN-CALL 0< SWAP 0< . . T-GEN . T-FLIP T-GEN 0< . CR",
        # Blocked within a call that checked the store: the operation after
        # the block is refused.
        "' T-BLOCKED T-IN-CALL SWAP . LIBRARY-SERVICE-S-CONFLICT = . CR",
    ])
    assert rows[0].split() == ["-1", "-1", "0"]
    assert rows[1].split() == ["0", "0", "-1", "0"]
    assert rows[2].split() == ["0", "-1"]
