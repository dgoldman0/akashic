#!/usr/bin/env python3
"""A facet entry's scope: the terms that narrow an operation to bindings.

interop/capability-facet.f runs in the native simulator.  The suite writes
two scoped entries with the scope writer: one for an operation whose input
is one resource, narrowed to two places, work and site; and one whose input
is a map, narrowed by its collection to one exact bound resource, whose
domain revision and digest keys the term names, and by its items, a list,
to two bound resources.  It checks that the facet's checks take the scope
area and refuse a span that does not parse; that the matcher allows an
operand inside the scope and refuses one outside it (another place, a path
that climbs out of the place, another resource, the wrong exact state, an
empty list or one element outside); which keys the scope fills; and that
filling writes the collection, its exact state and the items, so that the
filled arguments are allowed.  A third facet narrows an operation whose
input is a map holding a file's locator under resource, as File Explorer's
fexplorer.file.text takes it, to one place.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth

PRELUDE = r"""
\ Schemas: a resource, an integer, a string, a list of resources, and a map
\ of the four as the second operation's input.
CREATE S-RES CS-SIZE ALLOT  CREATE S-INT CS-SIZE ALLOT  CREATE S-STR CS-SIZE ALLOT
CREATE S-LIST CS-SIZE ALLOT  CREATE S-MAP CS-SIZE ALLOT
CREATE S-FIELDS 4 CS-FIELD-SIZE * ALLOT
: K-VALUE  ( -- a u ) S" value" ;
: K-COL  ( -- a u ) S" collection" ;
: K-REV  ( -- a u ) S" collection_domain_revision" ;
: K-DIG  ( -- a u ) S" request_digest" ;
: K-ITEMS  ( -- a u ) S" items" ;
: F!  ( key-a key-u schema index -- )
    CS-FIELD-SIZE * S-FIELDS + >R R@ CSF.SCHEMA ! R@ CSF.KEY-U ! R@ CSF.KEY-A !
    CSF-F-REQUIRED R> CSF.FLAGS ! ;
: T-SCHEMAS  ( -- )
    S-RES CS-INIT CV-T-RESOURCE S-RES CS-ALLOW!
    S-INT CS-INIT CV-T-INT S-INT CS-ALLOW!
    S-STR CS-INIT CV-T-STRING S-STR CS-ALLOW!
    S-LIST CS-INIT CV-T-LIST S-LIST CS-ALLOW! S-RES S-LIST CS.ITEM !
    K-COL S-RES 0 F! K-REV S-INT 1 F! K-DIG S-STR 2 F! K-ITEMS S-LIST 3 F!
    S-MAP CS-INIT CV-T-MAP S-MAP CS-ALLOW! S-FIELDS S-MAP CS.FIELDS ! 4 S-MAP CS.FIELD-N ! ;
T-SCHEMAS
\ Three bound resources of the owner org.test.owner: C, exact at revision 7
\ with a digest of bytes 171; I1 and I2, identity locators.
CREATE R-RAW RREF-SIZE 7 + ALLOT  R-RAW 7 + -8 AND CONSTANT R
CREATE LC-RAW QLOC-SIZE 7 + ALLOT  LC-RAW 7 + -8 AND CONSTANT LC
CREATE L1-RAW QLOC-SIZE 7 + ALLOT  L1-RAW 7 + -8 AND CONSTANT L1
CREATE L2-RAW QLOC-SIZE 7 + ALLOT  L2-RAW 7 + -8 AND CONSTANT L2
CREATE DG 32 ALLOT  DG 32 171 FILL
: T-OWNER  ( -- a u ) S" org.test.owner" ;
: T-REF  ( byte -- ) R RREF-INIT R RREF.ID 32 ROT FILL ;
: T-LOCATORS  ( -- )
    3 T-REF T-OWNER R 7 DG QLOC-DK-SEMANTIC-STATE S" p" LC QLOC-EXACT! THROW
    4 T-REF T-OWNER R L1 QLOC-IDENTITY! THROW
    5 T-REF T-OWNER R L2 QLOC-IDENTITY! THROW ;
T-LOCATORS
\ The scope: span 0 for the first entry, span 1 for the second.
CREATE W-RAW CFSW-SIZE 7 + ALLOT  W-RAW 7 + -8 AND CONSTANT W
VARIABLE AT0  VARIABLE U0  VARIABLE AT1  VARIABLE U1
: T-WRITE  ( -- )
    W CFSW-INIT
    W CFSW-SPAN-BEGIN
    K-VALUE 0 0 0 0 W CFSW-TERM-BEGIN
    S" work" S" Work" W CFSW-PLACE+  S" site" S" Site" W CFSW-PLACE+
    W CFSW-SPAN-END U0 ! AT0 !
    W CFSW-SPAN-BEGIN
    K-COL K-REV K-DIG W CFSW-TERM-BEGIN  LC S" Corpus" W CFSW-RESOURCE+
    K-ITEMS 0 0 0 0 W CFSW-TERM-BEGIN
    L1 S" One" W CFSW-RESOURCE+  L2 S" Two" W CFSW-RESOURCE+
    W CFSW-SPAN-END U1 ! AT1 ! ;
T-WRITE
VARIABLE F
: T-FACET  ( -- )
    2 W CFSW-BYTES NIP CFACET-SCOPED-BYTES ALLOCATE THROW F !
    2 W CFSW-BYTES NIP F @ CFACET-SCOPED-INIT
    F @ CFACET.ID 32 1 FILL  F @ CFACET.PRACTICE-ID 32 2 FILL
    1 F @ CFACET.EPOCH !  1 F @ CFACET.CONTEXT-ID !  1 F @ CFACET.CONTEXT-GEN !
    1 F @ CFACET.REVISION !
    W CFSW-BYTES F @ CFACET-SCOPE SWAP MOVE
    1 1 CAP-E-NAVIGATE CFENTRY-F-VISIBLE CFENTRY-F-INVOKE OR 64 S" test.open" F @ CFACET-ADD THROW
    AT0 @ 0 F @ CFACET-NTH CFENTRY.SCOPE-AT !  U0 @ 0 F @ CFACET-NTH CFENTRY.SCOPE-U !
    1 1 CAP-E-OBSERVE CFENTRY-F-VISIBLE CFENTRY-F-INVOKE OR 64 S" test.read" F @ CFACET-ADD THROW
    AT1 @ 1 F @ CFACET-NTH CFENTRY.SCOPE-AT !  U1 @ 1 F @ CFACET-NTH CFENTRY.SCOPE-U ! ;
T-FACET
: E0  ( -- entry ) 0 F @ CFACET-NTH ;
: E1  ( -- entry ) 1 F @ CFACET-NTH ;
\ Arguments: A, built by the words below.
CREATE A-RAW CV-SIZE 7 + ALLOT  A-RAW 7 + -8 AND CONSTANT A
A CV-INIT
: A-TEXT  ( a u -- ) A CV-RESOURCE! THROW ;
: OPEN?  ( -- flag ) A S-RES E0 F @ CFENTRY-SCOPE-ALLOWS? ;
: READ?  ( -- flag ) A S-MAP E1 F @ CFENTRY-SCOPE-ALLOWS? ;
\ A map of the four operands as given: the collection's reference byte (0
\ for none), the revision, a digest byte for the hex text, and the items'
\ reference bytes, -1 for an empty list.
VARIABLE AN
: A-REF  ( byte value -- ) >R T-REF R R> IRES-RREF! THROW ;
: A-HEX  ( byte value -- ) >R DG 32 ROT FILL DG _CFM-HEX! _CFM-HEX 64 R> CV-STRING! THROW
    DG 32 171 FILL ;
: A-READ  ( col rev hexbyte i1 i2 -- )
    A CV-FREE 4 A CV-MAP! THROW
    K-ITEMS 3 A CV-MAP-SLOT! THROW >R
    OVER -1 = IF 2DROP 0 R@ CV-LIST! THROW ELSE
        2 R@ CV-LIST! THROW 1 R@ CV-LIST-NTH A-REF 0 R@ CV-LIST-NTH A-REF
    THEN R> DROP
    K-DIG 2 A CV-MAP-SLOT! THROW A-HEX
    K-REV 1 A CV-MAP-SLOT! THROW CV-INT!
    K-COL 0 A CV-MAP-SLOT! THROW A-REF ;
"""

SUITE = NativeForth(("interop/capability-facet.f",),
                    prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def numbers(forth, program: list[str]) -> list[list[int]]:
    output = forth.run(program, 2_000_000_000).decode("latin-1")
    assert "??" not in output, output[-3000:]
    lines = [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]
    return [[int(token) for token in line.split()] for line in lines]


def test_the_facet_holds_its_scope_area_and_checks_each_span(forth):
    rows = numbers(forth, [
        "F @ CFACET-VALID? . F @ CFACET.ABI @ . F @ CFACET-CAPACITY . "
        "F @ CFACET.SCOPE-U @ W CFSW-BYTES NIP = . CR",
        "E0 F @ CFENTRY-SCOPE NIP . E1 F @ CFENTRY-SCOPE NIP . CR",
        # A span whose term claims a value it does not hold, then mended.
        ": T-SPOIL  ( -- ) F @ CFACET-SCOPE AT0 @ + 8 + 24 + DUP @ >R 3 OVER ! "
        "F @ CFACET-VALID? . R> SWAP ! F @ CFACET-VALID? . ; T-SPOIL CR",
        # A span past the scope area.
        "U1 @ 8 + E1 CFENTRY.SCOPE-U ! F @ CFACET-VALID? . U1 @ E1 CFENTRY.SCOPE-U ! CR",
    ])
    assert rows[0] == [-1, 4, 2, -1]
    assert rows[1] == [1, 2]
    assert rows[2] == [0, -1]
    assert rows[3] == [0]


@pytest.mark.parametrize(
    ("operand", "allowed"),
    [
        ('S" vfs://work/notes/a.txt"', -1),
        ('S" vfs://site/"', -1),
        ('S" vfs://other/a.txt"', 0),
        ('S" vfs://work/../outside.txt"', 0),
        ('S" vfs://work/a/../../b"', 0),
        ('S" vfs://work"', 0),
    ],
)
def test_a_place_term_holds_the_locators_of_its_places(forth, operand, allowed):
    rows = numbers(forth, [f": T-ARG {operand} A-TEXT ; T-ARG OPEN? . CR"])
    assert rows[0] == [allowed]


@pytest.mark.parametrize(
    ("args", "allowed"),
    [
        ("3 7 171 4 5", -1),        # inside: the collection at its state
        ("3 7 171 -1 0", 0),        # an empty list of items
        ("3 7 171 4 6", 0),         # an item outside
        ("9 7 171 4 5", 0),         # another collection
        ("3 8 171 4 5", 0),         # another revision
        ("3 7 170 4 5", 0),         # another digest
    ],
)
def test_resource_terms_hold_their_resources_and_exact_state(forth, args, allowed):
    rows = numbers(forth, [f"{args} A-READ READ? . CR"])
    assert rows[0] == [allowed]


def test_the_scope_fills_what_it_determines(forth):
    rows = numbers(forth, [
        # The open's places are the caller's to choose; the read's
        # collection, its exact state and its items are filled.
        "K-VALUE S-RES E0 F @ CFENTRY-SCOPE-FILLS? . "
        "K-COL S-MAP E1 F @ CFENTRY-SCOPE-FILLS? . K-REV S-MAP E1 F @ CFENTRY-SCOPE-FILLS? . "
        "K-DIG S-MAP E1 F @ CFENTRY-SCOPE-FILLS? . K-ITEMS S-MAP E1 F @ CFENTRY-SCOPE-FILLS? . "
        "S\" after\" S-MAP E1 F @ CFENTRY-SCOPE-FILLS? . CR",
        # Arguments with none of the four: filled whole, then allowed.
        "A CV-FREE 0 A CV-MAP! THROW A S-MAP E1 F @ CFENTRY-SCOPE-FILL . "
        "A CV-LEN@ . A S-MAP CS-VALIDATE . READ? . CR",
        # Wrong state given: the fill writes the bound state over it.
        "3 8 170 4 6 A-READ A S-MAP E1 F @ CFENTRY-SCOPE-FILL . READ? . CR",
    ])
    assert rows[0] == [0, -1, -1, -1, -1, 0]
    assert rows[1] == [0, 4, 0, -1]
    assert rows[2] == [0, -1]


def test_a_place_term_narrows_a_files_locator_in_a_map(forth):
    """An operation whose input is { resource }, a file's locator, as
    fexplorer.file.text takes it: a place term on resource allows a file
    of the bound place and refuses one of another place or one that climbs
    out of it, and leaves the locator to the caller."""

    rows = numbers(forth, [
        "CREATE S-FT CS-SIZE ALLOT  CREATE S-FT-FIELD CS-FIELD-SIZE ALLOT",
        ": K-RES  ( -- a u ) S\" resource\" ;",
        "S-FT-FIELD CS-FIELD-SIZE 0 FILL  K-RES S-FT-FIELD CSF.KEY-U ! S-FT-FIELD CSF.KEY-A !",
        "S-RES S-FT-FIELD CSF.SCHEMA !  CSF-F-REQUIRED S-FT-FIELD CSF.FLAGS !",
        "S-FT CS-INIT CV-T-MAP S-FT CS-ALLOW! S-FT-FIELD S-FT CS.FIELDS ! 1 S-FT CS.FIELD-N !",
        "CREATE W2-RAW CFSW-SIZE 7 + ALLOT  W2-RAW 7 + -8 AND CONSTANT W2",
        "VARIABLE AT2  VARIABLE U2  VARIABLE F2",
        # Inside a definition, so that each string keeps its own bytes.
        ": T-W2  W2 CFSW-INIT W2 CFSW-SPAN-BEGIN K-RES 0 0 0 0 W2 CFSW-TERM-BEGIN",
        "    S\" documents\" S\" Documents\" W2 CFSW-PLACE+ W2 CFSW-SPAN-END U2 ! AT2 ! ; T-W2",
        "1 W2 CFSW-BYTES NIP CFACET-SCOPED-BYTES ALLOCATE THROW F2 !",
        "1 W2 CFSW-BYTES NIP F2 @ CFACET-SCOPED-INIT",
        "F2 @ CFACET.ID 32 3 FILL  F2 @ CFACET.PRACTICE-ID 32 2 FILL",
        "1 F2 @ CFACET.EPOCH !  1 F2 @ CFACET.CONTEXT-ID !  1 F2 @ CFACET.CONTEXT-GEN !",
        "1 F2 @ CFACET.REVISION !  W2 CFSW-BYTES F2 @ CFACET-SCOPE SWAP MOVE",
        "1 1 CAP-E-OBSERVE CFENTRY-F-VISIBLE CFENTRY-F-INVOKE OR 64 "
        "S\" fexplorer.file.text\" F2 @ CFACET-ADD THROW",
        "AT2 @ 0 F2 @ CFACET-NTH CFENTRY.SCOPE-AT !  U2 @ 0 F2 @ CFACET-NTH CFENTRY.SCOPE-U !",
        ": FILE?  ( a u -- flag ) A CV-FREE 1 A CV-MAP! THROW K-RES 0 A CV-MAP-SLOT! THROW "
        "CV-RESOURCE! THROW A S-FT 0 F2 @ CFACET-NTH F2 @ CFENTRY-SCOPE-ALLOWS? ;",
        "F2 @ CFACET-VALID? . CR",
        ": T-FILES  S\" vfs://documents/notes.md\" FILE? . S\" vfs://documents/a/b.pdf\" FILE? . "
        "S\" vfs://work/notes.md\" FILE? . S\" vfs://documents/../x.md\" FILE? . ; T-FILES CR",
        "K-RES S-FT 0 F2 @ CFACET-NTH F2 @ CFENTRY-SCOPE-FILLS? . CR",
    ])
    assert rows[0] == [-1]
    assert rows[1] == [-1, -1, 0, 0]
    assert rows[2] == [0]
