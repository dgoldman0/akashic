#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A Practice's binding record and its two slots.

runtime/practice-binding.f and runtime/vfs-practice-binding.f run in the
native simulator over a RAM filesystem.  The suite builds a record that
holds two bound places, one taking the Practice's default readers and
writers and one naming its own, a resource as its owner realized it, in
both of a qualified locator's modes, and roles; reads it back through the
accessors (a binding by name, the bindings that hold a role, the access a
component gets on each place, the resource's locator); checks that
PBND-VALID? refuses each way a record can break a rule and that a builder
refuses what a record may not hold, saying which entry; and that the
store accepts only the slot whose record the head's digest names.
Enrollment's reading and writing of bindings are test_practice_enroll.py's.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth
from test_daybook_automation_store import RAM_VFS

# Statuses: PBND-S-*, PRECVFS-S-*, QLOC-S-*.
B_OK, B_INVALID, B_NOMEM = range(3)
S_OK, S_INVALID, S_NONE, S_MISSING, S_IO, S_NOMEM = range(6)
Q_OK = 0

# Tables, accesses and flags.
PLACES, GRANTS, RESOURCES, ROLES = range(4)
READ_ONLY, WRITABLE = 0, 1
OWN = 1
MADE, BOOT = 1, 2

PRELUDE = RAM_VFS + r"""
VARIABLE R  VARIABLE RU
CREATE C-RAW 8199 ALLOT  C-RAW 7 + -8 AND CONSTANT C
CREATE PIN 32 ALLOT  CREATE PIN2 32 ALLOT
CREATE BS-RAW PRECVFS-SIZE 7 + ALLOT  BS-RAW 7 + -8 AND CONSTANT BS
CREATE BB-RAW PBB-SIZE 7 + ALLOT  BB-RAW 7 + -8 AND CONSTANT BB
CREATE REF-RAW RREF-SIZE 7 + ALLOT  REF-RAW 7 + -8 AND CONSTANT REF
CREATE LOC-RAW QLOC-SIZE 7 + ALLOT  LOC-RAW 7 + -8 AND CONSTANT LOC
CREATE LOC2-RAW QLOC-SIZE 7 + ALLOT  LOC2-RAW 7 + -8 AND CONSTANT LOC2
CREATE LOC3-RAW QLOC-SIZE 7 + ALLOT  LOC3-RAW 7 + -8 AND CONSTANT LOC3
CREATE DIGEST 32 ALLOT  DIGEST 32 7 FILL
CREATE VW-RAW PBVIEW-SIZE 7 + ALLOT  VW-RAW 7 + -8 AND CONSTANT VW
CREATE ST-RAW PBND-STATE-SIZE 2 * 7 + ALLOT  ST-RAW 7 + -8 AND CONSTANT ST
: T-FREE  ( -- ) R @ PBND-FREE 0 R ! 0 RU ! ;
\ Each table's count in R.
: T-COUNTS  ( -- ) 4 0 DO I R @ PBND-COUNT . LOOP ;
\ A resource's identity: 32 bytes of N.
: T-REF  ( n -- ) REF RREF-INIT REF RREF.ID 32 ROT FILL ;
\ An identity locator in LOC, of resource 5 of org.test.owner, and an
\ exact one in LOC2, of resource 6 at revision 3.
: T-LOCATORS  ( -- )
    5 T-REF S" org.test.owner" REF LOC QLOC-IDENTITY! .
    6 T-REF S" org.test.owner" REF 3 DIGEST QLOC-DK-SEMANTIC-STATE
        S" org.test.projection" LOC2 QLOC-EXACT! . ;
\ A record of two places, three grants, two resources and four roles, in
\ R and RU: docs (writable, the default's) and site (read-only, its own
\ list: the web server reads it); the default lets the editor write and
\ the viewer read; the corpus and a feed; docs is the documents place,
\ site and the feed are a site's, the corpus a corpus.
: T-FULL  ( -- status )
    T-FREE BB PBB-INIT T-LOCATORS
    S" docs" S" Documents" PBND-PLACES BB PBB-BINDING+ . .
    S" user" S" /documents" PLACE-WRITABLE 0 0 BB PBB-PLACE!
    S" site" S" Site" PBND-PLACES BB PBB-BINDING+ . .
    S" user" S" /site" PLACE-READ-ONLY PBND-PLACE-F-OWN 1 BB PBB-PLACE!
    PBND-DEFAULT S" org.test.editor" PLACE-WRITABLE BB PBB-GRANT+ .
    PBND-DEFAULT S" org.test.viewer" PLACE-READ-ONLY BB PBB-GRANT+ .
    1 S" org.test.web" PLACE-READ-ONLY BB PBB-GRANT+ .
    S" corpus" S" Sample subject" PBND-RESOURCES BB PBB-BINDING+ . .
    S" org.test.library" LOC 0 BB PBB-RESOURCE!
    S" feed" S" Feed" PBND-RESOURCES BB PBB-BINDING+ . .
    S" org.test.streams" LOC2 1 BB PBB-RESOURCE!
    PBND-PLACES 0 PBND-ROLE-DOCUMENTS$ BB PBB-ROLE+ .
    PBND-PLACES 1 S" site" BB PBB-ROLE+ .
    PBND-RESOURCES 0 S" corpus" BB PBB-ROLE+ .
    PBND-RESOURCES 1 S" site" BB PBB-ROLE+ .
    BB PBB-BUILD DUP >R IF 2DROP ELSE RU ! R ! THEN BB PBB-FREE R> ;
\ A copy of it in C, to break.
: T-COPY  ( -- ) R @ C RU @ MOVE ;
: C-VALID  ( -- ) C RU @ PBND-VALID? . ;
: C-NTH  ( index table -- entry ) C PBND-ENTRY ;
: C-COUNT  ( table -- a ) 8 * C 24 + + ;
\ Where the last refusal was.
: T-AT  ( -- ) PBND-REFUSED . . ;
: B-PATH-A  ( -- a u ) S" /practice-bindings-a.bin" ;
: B-PATH-B  ( -- a u ) S" /practice-bindings-b.bin" ;
: T-CLEAN  ( -- ) B-PATH-A T-RM B-PATH-B T-RM ;
: B-INIT  ( place -- status ) BS PBNDVFS-INIT ;
\ A slot's generation, or 0 when it is not there.
: B-GEN  ( a u -- n )
    2DUP T-THERE? 0= IF 2DROP 0 EXIT THEN
    VFS-FF-READ TV @ VFS-OPEN? THROW
    TBUF 32 2 PICK VFS-READ-EXACT THROW VFS-CLOSE TBUF 16 + @ ;
\ Flips a byte of a slot's record.
: B-DAMAGE  ( a u -- )
    2DUP VFS-FF-READ TV @ VFS-OPEN? THROW
    DUP VFS-SIZE TLEN ! TBUF TLEN @ 2 PICK VFS-READ-EXACT THROW VFS-CLOSE
    TBUF 40 + DUP C@ 1 XOR SWAP C!
    T-PUT-AT ;
\ A builder's outcome for a check that runs it, whose strings stay where
\ they are: the build's status and where the checks refused.
: T-B  ( -- ) BB PBB-BUILD DUP . IF 2DROP ELSE DROP PBND-FREE THEN T-AT BB PBB-FREE ;
\ One place, for a builder check to add to.
: T-ONE  ( -- )
    BB PBB-INIT S" docs" S" Documents" PBND-PLACES BB PBB-BINDING+ 2DROP
    S" user" S" /documents" PLACE-WRITABLE 0 0 BB PBB-PLACE! ;
\ A second place, W, over FOLDER on VOLUME.
: T-W  ( volume-a volume-u folder-a folder-u -- )
    S" w" S" W" PBND-PLACES BB PBB-BINDING+ 2DROP PLACE-WRITABLE 0 1 BB PBB-PLACE! ;
\ Builders a check runs, which borrow strings that stay where they are.
: T-B-NAME  ( -- )
    BB PBB-INIT S" Docs" S" D" PBND-PLACES BB PBB-BINDING+ 2DROP
    S" user" S" /d" PLACE-WRITABLE 0 0 BB PBB-PLACE! T-B ;
: T-B-FOLDER  ( -- ) T-ONE S" user" S" /a/../b" T-W T-B ;
: T-B-VOLUME  ( -- ) T-ONE S" User" S" /w" T-W T-B ;
: T-B-TWICE  ( -- )
    T-ONE S" docs" S" D" PBND-PLACES BB PBB-BINDING+ 2DROP
    S" user" S" /d" PLACE-WRITABLE 0 1 BB PBB-PLACE! T-B ;
: T-B-DOCUMENTS  ( -- )
    T-ONE S" user" S" /w" T-W
    PBND-PLACES 0 PBND-ROLE-DOCUMENTS$ BB PBB-ROLE+ DROP
    PBND-PLACES 1 PBND-ROLE-DOCUMENTS$ BB PBB-ROLE+ DROP T-B ;
: T-B-ROLE-TWICE  ( -- )
    T-ONE PBND-PLACES 0 S" a" BB PBB-ROLE+ DROP
    PBND-PLACES 0 S" a" BB PBB-ROLE+ DROP T-B ;
: T-B-ROLE-NAME  ( -- ) T-ONE PBND-PLACES 0 S" a b" BB PBB-ROLE+ DROP T-B ;
: T-B-TABLE  ( -- )
    BB PBB-INIT S" g" S" G" PBND-GRANTS BB PBB-BINDING+ . .
    BB PBB-BUILD . 2DROP BB PBB-FREE ;
"""

SUITE = NativeForth(("runtime/vfs-practice-binding.f",),
                    prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def lines_of(forth, program: list[str], max_steps: int = 2_000_000_000) -> list[str]:
    output = forth.run(program, max_steps).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


def numbers(forth, program: list[str]) -> list[list[int]]:
    return [[int(token) for token in line.split()] for line in lines_of(forth, program)]


def test_a_record_holds_places_grants_resources_and_roles(forth):
    rows = lines_of(forth, [
        "T-FULL . CR",
        "T-COUNTS RU @ R @ PBND-SIZE@ = . CR",
        "0 PBND-PLACES R @ PBND-NAME$ TYPE SPACE 0 PBND-PLACES R @ PBND-LABEL$ TYPE CR",
        "1 PBND-PLACES R @ PBND-ENTRY DUP PBND-P.VOLUME R @ PBND-STR TYPE SPACE "
        "DUP PBND-P.FOLDER R @ PBND-STR TYPE SPACE DUP PBND-P.ACCESS @ . "
        "PBND-P.FLAGS @ . CR",
        "1 PBND-RESOURCES R @ PBND-NAME$ TYPE SPACE "
        "1 PBND-RESOURCES R @ PBND-ENTRY DUP PBND-R.OWNER R @ PBND-STR TYPE SPACE "
        "PBND-R.COMPONENT R @ PBND-STR TYPE CR",
    ])
    # The two locators, then for each binding added its status and index,
    # for each grant and role its status, and last the build's status.
    assert rows[0].split() == (["0"] * 2 + ["0", "0", "0", "1"] + ["0"] * 3
                               + ["0", "0", "0", "1"] + ["0"] * 4 + [str(B_OK)])
    assert rows[1].split() == ["2", "3", "2", "4", "-1"]
    assert rows[2] == "docs Documents"
    assert rows[3] == f"user /site {READ_ONLY} {OWN}"
    assert rows[4] == "feed org.test.owner org.test.streams"


def test_a_binding_is_found_by_its_name_and_by_its_roles(forth):
    rows = numbers(forth, [
        "T-FULL DROP CR",
        'S" docs" R @ PBND-FIND . . S" site" R @ PBND-FIND . . '
        'S" corpus" R @ PBND-FIND . . S" feed" R @ PBND-FIND . . '
        'S" nothing" R @ PBND-FIND . . CR',
        # The bindings that hold the site role, in order, then none left.
        'S" site" 0 R @ PBND-ROLE-NEXT DUP . ROT . SWAP . '
        'S" site" ROT R @ PBND-ROLE-NEXT DUP . ROT . SWAP . '
        'S" site" ROT R @ PBND-ROLE-NEXT . . . CR',
        "PBND-ROLE-DOCUMENTS$ 0 R @ PBND-ROLE-NEXT . . . CR",
    ])
    # PBND-FIND answers ( table index ), printed index first.
    assert rows[1] == [0, PLACES, 1, PLACES, 0, RESOURCES, 1, RESOURCES, -1, -1]
    assert rows[2] == [2, PLACES, 1, 4, RESOURCES, 1, -1, -1, -1]
    assert rows[3] == [1, 0, PLACES]


def test_each_place_gives_the_access_its_grants_say(forth):
    rows = numbers(forth, [
        "T-FULL DROP CR",
        # docs takes the default: the editor writes, the viewer reads, the
        # web server gets nothing.
        'S" org.test.editor" 0 R @ PBND-ACCESS . S" org.test.viewer" 0 R @ PBND-ACCESS . '
        'S" org.test.web" 0 R @ PBND-ACCESS . CR',
        # site names its own list: only the web server reads it, and the
        # default's writer gets nothing there.
        'S" org.test.editor" 1 R @ PBND-ACCESS . S" org.test.viewer" 1 R @ PBND-ACCESS . '
        'S" org.test.web" 1 R @ PBND-ACCESS . CR',
    ])
    assert rows[1] == [WRITABLE, READ_ONLY, -1]
    assert rows[2] == [-1, -1, READ_ONLY]


def test_a_view_reads_the_record_and_each_bindings_state(forth):
    """The view Desk lends components: empty, it binds nothing; set, it
    reads the record and each place binding's status and flags, and a
    resource's state is none.  A binding the view does not hold, in an
    empty view, past its table's count or in a table that holds no
    bindings, answers VFS-E-INVALID."""

    rows = numbers(forth, [
        "T-FULL DROP VFS-E-INVALID . CR",
        "VW PBVIEW-INIT VW PBVIEW-VALID? . VW PBVIEW-RECORD . "
        "PBND-PLACES 0 VW PBVIEW-STATE . . 0 PBVIEW-VALID? . CR",
        "ST PBND-STATE-SIZE 2 * 0 FILL 7 ST PBND-STATE-SIZE + PBND-STATE.STATUS ! "
        "PBND-STATE-F-MADE ST PBND-STATE.FLAGS ! R @ ST VW PBVIEW-SET "
        "VW PBVIEW-RECORD R @ = . PBND-PLACES 0 VW PBVIEW-STATE . . "
        "PBND-PLACES 1 VW PBVIEW-STATE . . PBND-RESOURCES 0 VW PBVIEW-STATE . . CR",
        "PBND-PLACES 2 VW PBVIEW-STATE . . PBND-PLACES -1 VW PBVIEW-STATE . . "
        "PBND-RESOURCES 2 VW PBVIEW-STATE . . PBND-GRANTS 0 VW PBVIEW-STATE . . CR",
        # Resources by owner: both are org.test.owner's.
        'S" org.test.owner" 0 R @ PBND-OWNER-NEXT DUP . SWAP . '
        'S" org.test.owner" ROT R @ PBND-OWNER-NEXT DUP . SWAP . '
        'S" org.test.owner" ROT R @ PBND-OWNER-NEXT . . '
        'S" org.test.nobody" 0 R @ PBND-OWNER-NEXT . . CR',
    ])
    invalid = rows[0][-1]
    assert rows[1] == [-1, 0, 0, invalid, 0]
    # Flags then status: docs made again, site with reason 7, the corpus
    # none.
    assert rows[2] == [-1, MADE, 0, 0, 7, 0, 0]
    assert rows[3] == [0, invalid] * 4
    assert rows[4] == [1, 0, 2, 1, -1, -1, -1, -1]


def test_a_resource_gives_back_the_locator_its_owner_realized(forth):
    rows = numbers(forth, [
        "T-FULL DROP CR",
        "0 R @ LOC3 PBND-QLOC! . LOC LOC3 QLOC= . "
        "1 R @ LOC3 PBND-QLOC! . LOC2 LOC3 QLOC= . LOC LOC3 QLOC= . CR",
    ])
    assert rows[1] == [Q_OK, -1, Q_OK, -1, 0]


def test_the_record_is_checked_whole(forth):
    """Each change a record may not hold makes PBND-VALID? refuse it, and
    PBND-REFUSED says where: the table and the entry, or -1 -1 for the
    header and sizes."""

    breaks = [
        ("C @ 1+ C !", "-1 -1"),                                    # magic
        ("2 C 8 + !", "-1 -1"),                                     # format
        ("C 16 + DUP @ 8 + SWAP !", "-1 -1"),                       # size field
        ("1 PBND-PLACES C-COUNT +!", "-1 -1"),                      # counts
        ("0 0 PBND-PLACES C-NTH PBND-E.NAME 8 + !", "0 0"),         # empty name
        ("C _PBH-STRINGS + @ 0 PBND-PLACES C-NTH PBND-E.NAME !", "0 0"),  # past its area
        ("2 0 PBND-PLACES C-NTH PBND-P.ACCESS !", "0 0"),           # unknown access
        ("2 1 PBND-PLACES C-NTH PBND-P.FLAGS !", "0 1"),            # unknown flag
        # A grant for a place that takes the default list.
        ("0 2 PBND-GRANTS C-NTH PBND-G.PLACE !", "1 2"),
        # A grant on a place out of range.
        ("7 2 PBND-GRANTS C-NTH PBND-G.PLACE !", "1 2"),
        # A writer on a read-only place.
        ("PLACE-WRITABLE 2 PBND-GRANTS C-NTH PBND-G.ACCESS !", "1 2"),
        # A component given the default twice: the viewer's grant becomes
        # the editor's.
        ("0 PBND-GRANTS C-NTH PBND-G.COMPONENT 1 PBND-GRANTS C-NTH PBND-G.COMPONENT 16 MOVE",
         "1 1"),
        # A role for a binding that is not there, or of no binding's table.
        ("9 1 PBND-ROLES C-NTH PBND-O.INDEX !", "3 1"),
        ("PBND-GRANTS 1 PBND-ROLES C-NTH PBND-O.TABLE !", "3 1"),
        # The documents role on a resource.
        ("PBND-RESOURCES 0 PBND-ROLES C-NTH PBND-O.TABLE !", "3 0"),
        # A resource's identity locator with a revision, a projection, or no
        # identity; an exact one without its projection; an unknown mode.
        ("1 0 PBND-RESOURCES C-NTH 104 + !", "2 0"),
        ("1 PBND-RESOURCES C-NTH 152 + 0 PBND-RESOURCES C-NTH 152 + 16 MOVE", "2 0"),
        ("0 PBND-RESOURCES C-NTH 64 + 32 0 FILL", "2 0"),
        ("0 1 PBND-RESOURCES C-NTH 152 + 8 + !", "2 1"),
        ("7 0 PBND-RESOURCES C-NTH 96 + !", "2 0"),
        # A binding named as another is: the feed takes the place's name.
        ("0 PBND-PLACES C-NTH PBND-E.NAME 1 PBND-RESOURCES C-NTH PBND-E.NAME 16 MOVE", "2 1"),
    ]
    program = ["T-FULL DROP T-COPY C-VALID T-AT CR"]
    for change, _ in breaks:
        program.append(f"T-COPY {change} C-VALID T-AT CR")
    rows = lines_of(forth, program)
    assert rows[0].split()[-3:] == ["-1", "-1", "-1"]
    for (change, at), row in zip(breaks, rows[1:]):
        # PBND-REFUSED's index is printed first.
        index, table = at.split()[1], at.split()[0]
        assert row.split() == ["0", index, table], change
    assert len(rows) == len(breaks) + 1
    assert numbers(forth, ["T-COPY C RU @ 1- PBND-VALID? . CR"]) == [[0]]


def test_a_builder_refuses_what_a_record_may_not_hold(forth):
    rows = lines_of(forth, [
        # An empty builder makes an empty record, which binds nothing.
        "BB PBB-INIT BB PBB-BUILD . DUP . DROP DUP 0<> . PBND-FREE BB PBB-FREE CR",
        # A name that is not a place name; a folder with a step back; a
        # volume's name in capitals.
        "T-B-NAME CR",
        "T-B-FOLDER CR",
        "T-B-VOLUME CR",
        # Two bindings of one name; a second documents place.
        "T-B-TWICE CR",
        "T-B-DOCUMENTS CR",
        # A role given twice to one binding; a role that is not a name.
        "T-B-ROLE-TWICE CR",
        "T-B-ROLE-NAME CR",
        # A binding added to a table that holds none: refused, and the
        # build answers the builder's first refusal.
        "T-B-TABLE CR",
    ])
    assert rows[0].split() == [str(B_OK), "64", "-1"]
    assert rows[1].split() == [str(B_INVALID), "0", str(PLACES)]
    assert rows[2].split() == [str(B_INVALID), "1", str(PLACES)]
    assert rows[3].split() == [str(B_INVALID), "1", str(PLACES)]
    assert rows[4].split() == [str(B_INVALID), "1", str(PLACES)]
    assert rows[5].split() == [str(B_INVALID), "1", str(ROLES)]
    assert rows[6].split() == [str(B_INVALID), "1", str(ROLES)]
    assert rows[7].split() == [str(B_INVALID), "0", str(ROLES)]
    assert rows[8].split() == [str(B_INVALID), "-1", str(B_INVALID)]


def test_the_store_accepts_only_the_record_the_head_names(forth):
    rows = numbers(forth, [
        "T-CLEAN T-FULL DROP R @ PIN PBND-DIGEST CR",
        "TV-PLACE B-INIT . PIN BS PRECVFS-LOAD . BS PRECVFS-RECORD . CR",
        "R @ BS PRECVFS-SAVE . B-PATH-A B-GEN . B-PATH-B B-GEN . CR",
        "BS PRECVFS-CLOSE TV-PLACE B-INIT DROP PIN BS PRECVFS-LOAD . "
        "BS PRECVFS-RECORD RU @ R @ RU @ COMPARE . CR",
        # A zero pin names no record; another digest names none there.
        "PIN2 32 0 FILL PIN2 BS PRECVFS-LOAD . 7 PIN2 ! PIN2 BS PRECVFS-LOAD . CR",
        # Damage to the pinned slot leaves no record under its pin.
        "B-PATH-A B-DAMAGE PIN BS PRECVFS-LOAD . CR",
        "BS PRECVFS-CLOSE T-FREE T-CLEAN",
    ])
    assert rows[1:] == [
        [S_OK, S_MISSING, 0],
        [S_OK, 1, 0],
        [S_OK, 0],
        [S_NONE, S_MISSING],
        [S_MISSING],
    ]
