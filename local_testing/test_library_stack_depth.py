#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Library's refusals and its collection copy keep the caller's stack.

Uroko's checker found five words in Library whose result depth varies,
each a real defect: LIBPA-COLLECTION-COPY, which nothing calls yet, handed
MSPAN-OVERLAP? the wrong cells, so it took a cell of its caller's and
copied from the wrong place; the directory key refusals of
_LIBPIX-TOKEN-CLASS-ABSENT-STAGED and _LIBPIX-DIRECTORY-PUT-STAGED dropped
three cells where two were theirs; _LIBPIX-DOCUMENT-REPLACE-ARGS? kept a
content that does not pair with its entry under its refusal; and
_LCAP-DOCUMENT-ARGS kept the media type it could not read under its
refusal.  The app shell's stack check reports a cell left on its pass and
closes on a cell taken, so each would now fail a run or close Desk when a
request reached it.

Library runs in the native simulator over the store and resident of the
resident answers suite (test_library_resident_answers.py).  Each case runs
the word, or the operation that reaches it, over a cell of the caller's,
and requires its results alone above that cell.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth
from test_library_resident_answers import (
    PRELUDE as ANSWERS_PRELUDE,
    _capture,
    lines_of,
)


PRELUDE = ANSWERS_PRELUDE + r"""
CREATE COL2-RAW LIBPA-COLLECTION-SIZE 7 + ALLOT  COL2-RAW 7 + -8 AND CONSTANT COL2
CREATE IW-RAW LIBPA-INDEX-WORK-SIZE 7 + ALLOT  IW-RAW 7 + -8 AND CONSTANT IW
CREATE NC-RAW LIB-CONTENT-SIZE 7 + ALLOT  NC-RAW 7 + -8 AND CONSTANT NC
CREATE OUT-RAW LIB-ENTRY-SIZE 7 + ALLOT  OUT-RAW 7 + -8 AND CONSTANT OUT
CREATE RR-RAW LIBRARY-DOCUMENT-REPLACE-REQUEST-SIZE 7 + ALLOT  RR-RAW 7 + -8 AND CONSTANT RR
\ What a word left above the caller's cell 7: how many cells, the top
\ one, and the caller's cell.
: T-LEFT.  ( cell... -- ) ." cells=" . ." top=" . ." below=" . CR ;
: T-COPY  ( -- )
    COL2 LIBPA-COLLECTION-SIZE 0 FILL
    7 DEPTH >R COL COL2 LIBPA-COLLECTION-COPY DEPTH R> - T-LEFT.
    COL LIBPA-COLLECTION-SIZE COL2 LIBPA-COLLECTION-SIZE COMPARE ." differ=" . CR ;
\ A directory key for no identity, which its key builder refuses.
: T-ABSENT  ( -- )
    IW LIBPA-INDEX-WORK-SIZE 0 FILL
    7 DEPTH >R 0 1 IW _LIBPIX-TOKEN-CLASS-ABSENT-STAGED DEPTH R> - T-LEFT. ;
: T-PUT  ( -- )
    IW LIBPA-INDEX-WORK-SIZE 0 FILL
    7 DEPTH >R 0 1 IW _LIBPIX-DIRECTORY-PUT-STAGED DEPTH R> - T-LEFT. ;
\ A replace of the document in ENT with a content of the same identity at
\ a later domain revision, which does not pair with the entry.
: T-UNPAIRED  ( -- )
    NC LIB-CONTENT-INIT  ENT LIBE.ID NC LIBCT.ID RID-COPY
    ENT LIBE.DOMAIN-REVISION @ 1+ NC LIBCT.DOMAIN-REVISION !
    1 NC LIBCT.CONTENT-REVISION !
    ENT LIBE.KIND @ NC LIBCT.KIND !  ENT LIBE.MEDIA @ NC LIBCT.MEDIA !
    S" x" NC LIBCT.DATA-U ! NC LIBCT.DATA-A !
    NC LIB-CONTENT-DIGEST! ." digest=" . NC LIB-CONTENT-VALID? ." valid=" .
    RR LIBRARY-DOCUMENT-REPLACE-REQUEST-INIT  ENT RR LSDRR.NEXT !  NC RR LSDRR.CONTENT !
    T-GEN RR LSDRR.EXPECTED-LOGICAL !  ENT LIBE.DOMAIN-REVISION @ RR LSDRR.EXPECTED-DOMAIN !
    OUT RR LSDRR.RESULT !
    7 DEPTH >R RR T-SVC LIBRARY-SERVICE-REPLACE-CONTENT DEPTH R> - T-LEFT. ;
\ A create whose media type Library does not know.
: A-BAD-MEDIA  ( -- )
    5 A-MAP
    S" expected_logical_generation" A-KEY T-GEN SWAP CV-INT!
    S" title" A-KEY >R S" Odd" R> CV-STRING! THROW
    S" media_type" A-KEY >R S" image/unknown" R> CV-STRING! THROW
    S" content" A-KEY >R S" x" R> CV-STRING! THROW
    A-INTO ;
: T-BAD-MEDIA  ( -- )
    3 T-INVOKE A-BAD-MEDIA
    7 DEPTH >R LIBRARY-CAP-DOCUMENT-CREATE T-CALL DEPTH R> - T-LEFT. ;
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


def _orbits() -> str:
    return "DOC-ID 32 0 FILL " + " ".join(
        f"{byte} DOC-ID {index} + C!"
        for index, byte in enumerate(_capture(b"/seeds/orbits.md")))


def test_a_collection_copies_whole_and_leaves_its_status_alone(forth):
    rows = lines_of(forth, ["T-COLL . CR", "T-COPY", "LIBPA-S-OK . CR"])
    assert rows[0] == "0", rows
    ok = rows[3]
    assert rows[1] == f"cells=1 top={ok} below=7", rows
    assert rows[2] == "differ=0", rows


@pytest.mark.parametrize("word", ["T-ABSENT", "T-PUT"])
def test_a_directory_key_refusal_leaves_the_callers_cells(forth, word):
    rows = lines_of(forth, [word, "LIBPA-S-INVALID . CR"])
    assert rows[0] == f"cells=1 top={rows[1]} below=7", rows


def test_a_replace_whose_content_does_not_pair_is_refused_alone(forth):
    rows = lines_of(forth, [f"{_orbits()} T-READ . CR", "T-UNPAIRED",
                            "LIBRARY-SERVICE-S-INVALID . CR"])
    assert rows[0] == "0", rows
    assert rows[1].startswith("digest=0 valid=-1 cells=1 top="), rows
    assert rows[1] == f"digest=0 valid=-1 cells=1 top={rows[2]} below=7", rows


def test_a_create_with_an_unknown_media_type_is_refused_alone(forth):
    rows = lines_of(forth, ["T-BAD-MEDIA", "CBUS-S-INVALID . CR"])
    assert rows[0] == f"cells=1 top={rows[1]} below=7", rows
