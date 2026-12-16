#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The places a Practice binds, taken into its activation.

runtime/practice-activation.f and runtime/practice-binding.f run in the
native simulator over a RAM volume, tv.  The boot's own places stand as a
composition declares them: the origin over the volume's root, read-only;
docs over /docs, the documents place; and home over /home, the home, where
the Practice's head is saved.  The Practice's binding record binds five
places: docs, the boot's own, with the documents role; work over /work,
whose folder is missing, which takes the Practice's default readers and
writers; site over /site, read-only, which names its own list, the web
server alone reading it; far on a volume composition never reported; and
home over another folder than the boot's place of that name.  The default
list lets the editor write and the viewer read.

The suite checks how PACT-BIND takes each binding (the boot's place named,
the missing folder made again, the place on the missing volume held with
its reason, the conflicting name left unavailable) and how many Desk would
warn of; that PACT-PLACES gives each component the bound places the
Practice grants it and no others, whatever its needs, and marks the place
with the documents role as its documents place; that a read-only Practice
holds and gives its bound places read-only; that a second activation in
the same boot finds its own declarations again and returns the heap it
took; and that recovery binds nothing.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth
from test_daybook_automation_store import RAM_VFS

# VFS reasons (VFS-R-*), PACT-S-*, and the bound places' flags.  A home the
# activation cannot write makes a read-only Practice.
NOENT, EXISTS, READONLY, NOVOLUME = 2, 3, 7, 21
PACT_OK, PACT_INVALID = 0, 1
MADE, BOOT = 1, 2

PRELUDE = RAM_VFS + r"""
: R.  ( ior -- ) VFS-IOR-REASON . ;
S" docs" TV @ VFS-MKDIR DROP  S" home" TV @ VFS-MKDIR DROP
S" site" TV @ VFS-MKDIR DROP
\ The boot's own places over the RAM volume tv, and the activation's set.
VARIABLE D-ORIGIN  VARIABLE D-DOCS  VARIABLE D-HOME  VARIABLE SET
\ A new set of the boot's places, as composition grants them; a recovery
\ or a read-only Practice narrows the set it activates over in place.
: T-NEW-SET  ( -- )
    PLSET-NEW THROW SET !
    PLACE-READ-ONLY D-ORIGIN @ SET @ PLSET-GRANT THROW SET @ PLSET-ORIGIN!
    PLACE-WRITABLE D-DOCS @ SET @ PLSET-GRANT THROW SET @ PLSET-DOCUMENTS!
    PLACE-WRITABLE D-HOME @ SET @ PLSET-GRANT THROW SET @ PLSET-HOME! ;
\ The same with the home granted read-only, which makes a read-only
\ Practice of the head it holds.
: T-RO-SET  ( -- )
    PLSET-NEW THROW SET !
    PLACE-READ-ONLY D-ORIGIN @ SET @ PLSET-GRANT THROW SET @ PLSET-ORIGIN!
    PLACE-WRITABLE D-DOCS @ SET @ PLSET-GRANT THROW SET @ PLSET-DOCUMENTS!
    PLACE-READ-ONLY D-HOME @ SET @ PLSET-GRANT THROW SET @ PLSET-HOME! ;
: T-COMPOSE  ( -- )
    S" tv" PLACES-VOLUME THROW
    >R S" origin" S" /" PLACE-READ-ONLY R@ PLACES-DECLARE THROW D-ORIGIN !
    S" docs" S" /docs" PLACE-WRITABLE R@ PLACES-DECLARE THROW D-DOCS !
    S" home" S" /home" PLACE-WRITABLE R> PLACES-DECLARE THROW D-HOME !
    T-NEW-SET ;
T-COMPOSE
\ A Practice head in the home, read-only with PHEAD-F-READONLY in FLAGS;
\ T-NO-HEAD leaves the home without one.
CREATE HD-RAW PHEAD-SIZE 7 + ALLOT  HD-RAW 7 + -8 AND CONSTANT HD
CREATE HS-RAW PHEADVFS-SIZE 7 + ALLOT  HS-RAW 7 + -8 AND CONSTANT HS
: T-NO-HEAD  ( -- )
    S" /home/practice-head-a.bin" TV @ VFS-RM DROP
    S" /home/practice-head-b.bin" TV @ VFS-RM DROP ;
: T-HEAD  ( flags -- )
    T-NO-HEAD
    HD PHEAD-INIT HD PHEAD.FLAGS !
    HD PHEAD.ID 32 7 FILL HD PHEAD.CURRENT-ROOT 32 9 FILL
    SET @ PLSET-HOME HS PHEADVFS-INIT THROW HD HS PHEADVFS-SAVE DROP ;
CREATE PA-RAW PACT-SIZE 7 + ALLOT  PA-RAW 7 + -8 AND CONSTANT PA
: T-ACTIVATE  ( -- status ) PA PACT-INIT SET @ PA PACT-ACTIVATE ;
\ The binding record, in RB.
VARIABLE RB
CREATE BB-RAW PBB-SIZE 7 + ALLOT  BB-RAW 7 + -8 AND CONSTANT BB
: T-RECORD  ( -- status )
    RB @ PBND-FREE 0 RB !  BB PBB-INIT
    S" docs" S" Documents" PBND-PLACES BB PBB-BINDING+ THROW DROP
    S" tv" S" /docs" PLACE-WRITABLE 0 0 BB PBB-PLACE!
    S" work" S" Work" PBND-PLACES BB PBB-BINDING+ THROW DROP
    S" tv" S" /work" PLACE-WRITABLE 0 1 BB PBB-PLACE!
    S" site" S" Site" PBND-PLACES BB PBB-BINDING+ THROW DROP
    S" tv" S" /site" PLACE-READ-ONLY PBND-PLACE-F-OWN 2 BB PBB-PLACE!
    S" far" S" Far" PBND-PLACES BB PBB-BINDING+ THROW DROP
    S" nowhere" S" /x" PLACE-WRITABLE 0 3 BB PBB-PLACE!
    S" home" S" Elsewhere" PBND-PLACES BB PBB-BINDING+ THROW DROP
    S" tv" S" /other" PLACE-WRITABLE 0 4 BB PBB-PLACE!
    PBND-DEFAULT S" t.editor" PLACE-WRITABLE BB PBB-GRANT+ THROW
    PBND-DEFAULT S" t.viewer" PLACE-READ-ONLY BB PBB-GRANT+ THROW
    2 S" t.web" PLACE-READ-ONLY BB PBB-GRANT+ THROW
    PBND-PLACES 0 PBND-ROLE-DOCUMENTS$ BB PBB-ROLE+ THROW
    BB PBB-BUILD DUP >R IF 2DROP ELSE DROP RB ! THEN BB PBB-FREE R> ;
\ Components, on cell boundaries: the editor writes documents and lists
\ places, the viewer and the lister list them, the web server keeps a home.
CREATE CD-RAW COMP-DESC 4 * 7 + ALLOT
: CD  ( n -- desc ) COMP-DESC * CD-RAW 7 + -8 AND + ;
: T-COMP  ( id-a id-u needs n -- )
    CD >R R@ COMP-DESC-INIT R@ COMP.PLACE-NEEDS ! R@ COMP.ID-U ! R> COMP.ID-A ! ;
: T-COMPS  ( -- )
    S" t.editor" PLACES-NEED-DOCUMENTS PLACES-NEED-LIST OR 0 T-COMP
    S" t.viewer" PLACES-NEED-LIST 1 T-COMP
    S" t.web" PLACES-NEED-HOME 2 T-COMP
    S" t.lister" PLACES-NEED-LIST 3 T-COMP ;
T-COMPS
\ The set the activation gives a new instance of component N.
: T-SET  ( n -- set ) CD CINST-NEW THROW PA PACT-PLACES ;
\ The access SET gives the place named NAME: 1 writable, 0 read-only,
\ -1 when it does not hold it.
: T-HAS  ( name-a name-u set -- n )
    PLSET-FIND ?DUP 0= IF -1 EXIT THEN PLACE-WRITABLE? IF 1 ELSE 0 THEN ;
\ What component N's set holds of docs, work, site, far and the origin,
\ and the name of its documents place.
: T-SEES  ( n -- )
    T-SET >R S" docs" R@ T-HAS . S" work" R@ T-HAS . S" site" R@ T-HAS .
    S" far" R@ T-HAS . S" origin" R@ T-HAS .
    R> PLSET-DOCUMENTS ?DUP IF PLACE-NAME TYPE ELSE ." -" THEN SPACE ;
\ Place binding N's state: whether it has a place, its reason, its flags.
: T-STATE  ( n -- ) PA PACT-BOUND >R SWAP 0<> . R. R> . ;
: T-STATES  ( -- ) 5 0 DO I T-STATE LOOP ;
VARIABLE T-HEAP
"""

SUITE = NativeForth(("runtime/practice-activation.f",),
                    prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def lines_of(forth, program: list[str], max_steps: int = 4_000_000_000) -> list[str]:
    output = forth.run(program, max_steps).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


def test_the_activation_takes_each_bound_place_as_its_binding_says(forth):
    rows = lines_of(forth, [
        "T-RECORD . 0 T-HEAD T-ACTIVATE . RB @ PA PACT-BIND . RB @ PA PACT-BINDINGS = . CR",
        "T-STATES CR",
        "PA PACT-BINDINGS-SHORT . S\" /work\" TV @ VFS-RESOLVE 0<> . CR",
        "S\" work\" PA _PACT.BOUND @ PLSET-FIND PLACE-LABEL TYPE CR",
    ])
    assert rows[0].split() == ["0", str(PACT_OK), str(PACT_OK), "-1"]
    # docs names the boot's place; work's folder was made again; site is
    # there; far is held, its volume missing; home is declared otherwise.
    assert rows[1].split() == [
        "-1", "0", str(BOOT),
        "-1", "0", str(MADE),
        "-1", "0", "0",
        "-1", str(NOVOLUME), "0",
        "0", str(EXISTS), "0",
    ]
    assert rows[2].split() == ["3", "-1"]
    assert rows[3] == "Work"


def test_each_component_gets_the_bound_places_the_practice_grants_it(forth):
    rows = lines_of(forth, [
        "0 T-SEES CR",
        "1 T-SEES CR",
        "2 T-SEES CR",
        "3 T-SEES CR",
    ])
    # docs, work, site, far, origin, then the documents place.  The
    # editor writes the default's places; the viewer reads them; only the
    # web server reads site; the lister's needs give it no bound place.
    assert rows[0].split() == ["1", "1", "-1", "1", "0", "docs"]
    assert rows[1].split() == ["0", "0", "-1", "0", "0", "docs"]
    assert rows[2].split() == ["-1", "-1", "0", "-1", "0", "-"]
    assert rows[3].split() == ["0", "-1", "-1", "-1", "0", "docs"]


def test_a_read_only_practice_gives_its_bound_places_read_only(forth):
    rows = lines_of(forth, [
        "PA PACT-DEACTIVATE 0 T-HEAD T-RO-SET T-ACTIVATE . "
        "RB @ PA PACT-BIND . PA PACT-READONLY? . CR",
        "0 T-SEES CR",
        "1 T-STATE PA PACT-BINDINGS-SHORT . CR",
    ])
    assert rows[0].split() == [str(PACT_OK), str(PACT_OK), "-1"]
    assert rows[1].split() == ["0", "0", "-1", "0", "0", "docs"]
    # work's folder is there now; far and home stay unavailable.
    assert rows[2].split() == ["-1", "0", "0", "2"]


def test_a_second_activation_finds_its_declarations_and_frees_its_state(forth):
    rows = lines_of(forth, [
        "PA PACT-DEACTIVATE T-NEW-SET 0 T-HEAD HEAP-FREE-BYTES T-HEAP !",
        "T-ACTIVATE . RB @ PA PACT-BIND . T-STATES PA PACT-BINDINGS-SHORT . CR",
        "PA PACT-DEACTIVATE PA PACT-BINDINGS . HEAP-FREE-BYTES T-HEAP @ = . CR",
        "T-ACTIVATE DROP RB @ PA PACT-BIND DROP 0 T-SEES CR",
    ])
    assert rows[0].split() == [
        str(PACT_OK), str(PACT_OK),
        "-1", "0", str(BOOT), "-1", "0", "0", "-1", "0", "0",
        "-1", str(NOVOLUME), "0", "0", str(EXISTS), "0",
        "2",
    ]
    # The activation's state is freed with it; the declarations last the
    # boot, so the heap is back where it was.
    assert rows[1].split() == ["0", "-1"]
    assert rows[2].split() == ["1", "1", "-1", "1", "0", "docs"]


def test_recovery_binds_nothing(forth):
    rows = lines_of(forth, [
        "PA PACT-DEACTIVATE T-NO-HEAD T-ACTIVATE . PA PACT-RECOVERY? . RB @ PA PACT-BIND . "
        "PA PACT-BINDINGS . PA PACT-BINDINGS-SHORT . CR",
        "PA PACT-DEACTIVATE 0 T-HEAD",
    ])
    assert rows[0].split() == ["3", "-1", str(PACT_INVALID), "0", "0"]
