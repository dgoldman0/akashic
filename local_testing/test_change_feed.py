#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The change-feed contract, org.akashic.interop.change-feed.v1 (change-feed.f).

A change feed is an observation an owner publishes, listing what changed
in one resource it holds after a cursor.  CFEED-CHECK holds an answer to
the contract for the limit its request asked: a map of exactly changes,
next, end and gap, with at most that many changes, each a map with its
kind, a name by the place-name rule, its cursor at, the resource it
concerns and that resource's domain revision, beside any summary fields
of the owner's.  A cursor is an integer or a string.  Each answer that
breaks the contract is refused with the schema error that names how.

An owner builds its operation's schemas from the contract's fields: the
input's after, limit and wait beside its own scope key, a change's four
keys beside its summary fields, and the answer's map over its change.
Those schemas are valid, take what the plain JSON codec reads, and are
closed: an owner's own answer passes them, and a change with a field the
owner did not declare is refused there, while the contract's own check
takes any fields of the owner's.  CFEED-REQUEST reads a request's
cursor, limit and wait.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth


OK = 0
E_TYPE, E_MIN, E_LENGTH, E_MISSING, E_UNKNOWN = 1, 2, 4, 5, 6

PRELUDE = r"""
: N.  ( n -- ) NUM>STR TYPE SPACE ;
CREATE A CV-SIZE ALLOT  A CV-INIT
VARIABLE CL
\ An answer of N changes, next NX and end EN, its gap false, into A.
: ANS  ( n nx en -- )
    A CV-FREE 4 A CV-MAP! DROP
    S" end" 2 A CV-MAP-SLOT! DROP CV-INT!
    S" next" 1 A CV-MAP-SLOT! DROP CV-INT!
    S" gap" 3 A CV-MAP-SLOT! DROP 0 SWAP CV-BOOL!
    S" changes" 0 A CV-MAP-SLOT! DROP DUP CL ! CV-LIST! DROP ;
\ Change I of the answer: added at AT, revision REV, with a title.
: CHG  ( at rev i -- )
    CL @ CV-LIST-NTH >R
    5 R@ CV-MAP! DROP
    S" kind" 0 R@ CV-MAP-SLOT! DROP >R S" added" R> CV-STRING! DROP
    S" domain_revision" 3 R@ CV-MAP-SLOT! DROP CV-INT!
    S" at" 1 R@ CV-MAP-SLOT! DROP CV-INT!
    S" resource" 2 R@ CV-MAP-SLOT! DROP >R S" rref://org.test/1" R> CV-RESOURCE! DROP
    S" title" 4 R> CV-MAP-SLOT! DROP >R S" First" R> CV-STRING! DROP ;
\ Two changes after cursor 0, the feed ending at 5.
: BASE  ( -- ) 2 2 5 ANS  1 7 0 CHG  2 8 1 CHG ;
\ The value at key A U of the answer, or of change I.
: TOP  ( a u -- v ) A CV-MAP-FIND ;
: CH  ( a u i -- v ) CL @ CV-LIST-NTH CV-MAP-FIND ;
\ Value V made null, a string, an integer, true.
: >NULL  ( v -- ) DUP CV-FREE CV-NULL! ;
: >STR  ( a u v -- ) DUP CV-FREE CV-STRING! DROP ;
: >INT  ( n v -- ) DUP CV-FREE CV-INT! ;
: >TRUE  ( v -- ) DUP CV-FREE -1 SWAP CV-BOOL! ;
\ Change I's key J renamed to A U.
: RENAME  ( a u j i -- ) CL @ CV-LIST-NTH CV-MAP-NTH CV-MAP-KEY >STR ;

\ What breaks the answer, one word each.
: M-NONE  ( -- ) ;
: M-STRING-CURSORS  ( -- )
    S" k1" S" at" 0 CH >STR  S" k2" S" at" 1 CH >STR
    S" k2" S" next" TOP >STR  S" k5" S" end" TOP >STR ;
: M-OWNER-FIELD  ( -- ) S" summary" 4 0 RENAME ;
: M-NOT-MAP  ( -- ) A >NULL ;
: M-NO-GAP  ( -- )
    A CV-FREE 3 A CV-MAP! DROP
    S" changes" 0 A CV-MAP-SLOT! DROP 0 SWAP CV-LIST! DROP
    S" next" 1 A CV-MAP-SLOT! DROP 0 SWAP CV-INT!
    S" end" 2 A CV-MAP-SLOT! DROP 0 SWAP CV-INT! ;
: M-EXTRA  ( -- ) S" seal" 3 A CV-MAP-NTH CV-MAP-KEY >STR ;
: M-NEXT-NULL  ( -- ) S" next" TOP >NULL ;
: M-END-BOOL  ( -- ) S" end" TOP >TRUE ;
: M-GAP-INT  ( -- ) 1 S" gap" TOP >INT ;
: M-CHANGE-NULL  ( -- ) 1 CL @ CV-LIST-NTH >NULL ;
: M-NO-KIND  ( -- ) S" sort" 0 1 RENAME ;
: M-KIND-UPPER  ( -- ) S" Added" S" kind" 1 CH >STR ;
: M-KIND-INT  ( -- ) 3 S" kind" 0 CH >INT ;
: M-NO-AT  ( -- ) S" place" 1 0 RENAME ;
: M-AT-BOOL  ( -- ) S" at" 0 CH >TRUE ;
: M-NO-RESOURCE  ( -- ) S" thing" 2 0 RENAME ;
: M-RESOURCE-TEXT  ( -- ) S" rref://org.test/1" S" resource" 0 CH >STR ;
: M-NO-REVISION  ( -- ) S" version" 3 1 RENAME ;
: M-REVISION-0  ( -- ) 0 S" domain_revision" 1 CH >INT ;

\ An owner's schemas, built from the contract's fields: a change with a
\ title; an answer of at most 32 of them; an input that follows a
\ collection.
CREATE SC CS-SIZE ALLOT  CREATE SC-F CS-FIELD-SIZE 5 * ALLOT
CREATE SA CS-SIZE ALLOT  CREATE SA-L CS-SIZE ALLOT
CREATE SA-F CS-FIELD-SIZE CFEED-ANSWER-N * ALLOT
CREATE SI CS-SIZE ALLOT  CREATE SI-F CS-FIELD-SIZE 4 * ALLOT
CREATE S-T CS-SIZE ALLOT  CREATE S-R CS-SIZE ALLOT
: FIELD  ( a u schema field -- )
    >R R@ CS-FIELD-SIZE 0 FILL CSF-F-REQUIRED R@ CSF.FLAGS !
    R@ CSF.SCHEMA ! R@ CSF.KEY-U ! R> CSF.KEY-A ! ;
: MAP  ( fields n schema -- )
    >R R@ CS-INIT CV-T-MAP R@ CS-ALLOW! DUP R@ CS-MAX-LEN!
    R@ CS.FIELD-N ! R> CS.FIELDS ! ;
: OWNER  ( -- )
    128 S-T CSC-UTF8!  S-R CSC-SEMANTIC-RREF!
    SC-F CFEED-CHANGE-FIELDS  S" title" S-T SC-F 4 CS-FIELD-SIZE * + FIELD
    SC-F 5 SC MAP
    SC 32 SA-F SA-L SA CFEED-ANSWER-SCHEMA
    SI-F CFEED-INPUT-FIELDS  S" collection" S-R SI-F 3 CS-FIELD-SIZE * + FIELD
    SI-F 4 SI MAP ;
OWNER

\ A request following a collection: AFTER, or null for 0; LIMIT; WAIT.
CREATE Q CV-SIZE ALLOT  Q CV-INIT
: REQ  ( after limit wait -- )
    Q CV-FREE 4 Q CV-MAP! DROP
    S" wait" 2 Q CV-MAP-SLOT! DROP CV-BOOL!
    S" limit" 1 Q CV-MAP-SLOT! DROP CV-INT!
    S" after" 0 Q CV-MAP-SLOT! DROP OVER IF CV-INT! ELSE NIP CV-NULL! THEN
    S" collection" 3 Q CV-MAP-SLOT! DROP >R S" rref://org.test/c" R> CV-RESOURCE! DROP ;
\ What CFEED-REQUEST reads of Q: the cursor's integer or null, limit, wait.
: READ  ( -- )
    Q CFEED-REQUEST >R >R DUP IF CV-DATA@ N. ELSE DROP ." null " THEN
    R> N. R> N. ;
"""

SUITE = NativeForth(
    ("interop/change-feed.f", "interop/codecs/json-value.f"),
    prelude=tuple(PRELUDE.strip().splitlines()),
)


@pytest.fixture()
def forth():
    return SUITE.shared()


def run(forth, lines: list[str]) -> list[str]:
    output = forth.run(lines, 2_000_000_000).decode()
    assert "??" not in output, output[-2000:]
    return output.split()


def test_the_contract_id(forth):
    assert run(forth, ["CFEED-CONTRACT$ TYPE"]) == ["org.akashic.interop.change-feed.v1"]


@pytest.mark.parametrize(
    ("mutation", "limit", "status"),
    [
        ("M-NONE", 2, OK),
        ("M-NONE", 32, OK),
        # Cursors are the owner's: integers or strings.
        ("M-STRING-CURSORS", 2, OK),
        # A change may carry any summary field of the owner's.
        ("M-OWNER-FIELD", 2, OK),
        # More changes than the request asked for.
        ("M-NONE", 1, E_LENGTH),
        ("M-NONE", 0, E_LENGTH),
        # The answer's own keys: exactly changes, next, end and gap.
        ("M-NOT-MAP", 2, E_TYPE),
        ("M-NO-GAP", 2, E_MISSING),
        ("M-EXTRA", 2, E_UNKNOWN),
        ("M-NEXT-NULL", 2, E_TYPE),
        ("M-END-BOOL", 2, E_TYPE),
        ("M-GAP-INT", 2, E_TYPE),
        ("M-CHANGE-NULL", 2, E_TYPE),
        # A change's own keys.
        ("M-NO-KIND", 2, E_MISSING),
        ("M-KIND-UPPER", 2, E_TYPE),
        ("M-KIND-INT", 2, E_TYPE),
        ("M-NO-AT", 2, E_MISSING),
        ("M-AT-BOOL", 2, E_TYPE),
        ("M-NO-RESOURCE", 2, E_MISSING),
        ("M-RESOURCE-TEXT", 2, E_TYPE),
        ("M-NO-REVISION", 2, E_MISSING),
        ("M-REVISION-0", 2, E_MIN),
    ],
)
def test_an_answer_is_checked_against_the_contract(forth, mutation, limit, status):
    assert run(forth, [f"BASE {mutation} A {limit} CFEED-CHECK N."]) == [str(status)]


def test_a_probe_answers_where_the_feed_ends(forth):
    """Limit 0 asks where the feed ends: an answer with no change passes,
    and no answer at all is refused."""

    assert run(forth, ["0 0 5 ANS A 0 CFEED-CHECK N.", "0 0 CFEED-CHECK N."]) == [
        str(OK), str(E_TYPE),
    ]


def test_an_owners_schemas_are_built_from_the_contracts_fields(forth):
    """Valid, read by the plain JSON codec, and closed: the owner's own
    answer and request pass them, and a field it did not declare is
    refused there, which the contract's check takes."""

    rows = run(forth, [
        "SA CS-SCHEMA-VALIDATE N. SI CS-SCHEMA-VALIDATE N. SC CS-SCHEMA-VALIDATE N.",
        "SA IVJSON-SCHEMA-COMPATIBLE? N. SI IVJSON-SCHEMA-COMPATIBLE? N.",
        "BASE A SA CS-VALIDATE-DEEP N.",
        "BASE M-STRING-CURSORS A SA CS-VALIDATE-DEEP N.",
        "BASE M-OWNER-FIELD A SA CS-VALIDATE-DEEP N. A 2 CFEED-CHECK N.",
        "3 32 -1 REQ Q SI CS-VALIDATE-DEEP N.",
        "0 0 0 REQ Q SI CS-VALIDATE-DEEP N.",
    ])
    assert rows == [
        "0", "0", "0",
        "-1", "-1",
        "0",
        "0",
        str(E_UNKNOWN), "0",
        "0",
        "0",
    ]


def test_a_request_reads_as_its_cursor_limit_and_wait(forth):
    assert run(forth, ["3 32 -1 REQ READ", "0 0 0 REQ READ"]) == [
        "3", "32", "-1",
        "null", "0", "0",
    ]
