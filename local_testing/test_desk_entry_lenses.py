#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Desk opens the entry lenses the Practice's manifest names.

A linked Desk starts over a Practice whose description names five lenses,
in this order: an entry lens of an installed applet, an offered lens, an
entry lens of a component the image does not hold, a second installed
entry lens, and an entry lens whose catalog row is disabled.  The boot
installs four of those applets as Desk's built-ins, and a fifth the
manifest does not name, pinned in the catalog.  The driver checks, once
Desk has started, that the two installed entry lenses opened, in the
manifest's order, and nothing else did; that Desk counts the two that did
not open and its status field reads [Practice: lens]; that the hotbar shows
the non-running offered lenses the catalog has rows for, in the manifest's
order, and then the catalog's own non-running pinned row (omitting open entry
lenses until they close, at which point they return in manifest order); and that
Desk's teardown returns the stack depth, heap and extended memory it found.
Machine trust is composed first, as a boot composition composes it, since
KDOS keeps the global root set for the boot.
"""

from __future__ import annotations

from pathlib import Path
import sys

import pytest

LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402

PROFILE = "desk-entry-lenses"
COLS, ROWS = 100, 32
MAX_STEPS = 12_000_000_000
TIMEOUT = 480.0

# The Practice: lenses only, no rules.
PRACTICE = harness.practice_description(
    (
        ("test.desk.lens.first", True),
        ("test.desk.lens.offered", False),
        ("test.desk.lens.absent", True),
        ("test.desk.lens.second", True),
        ("test.desk.lens.disabled", True),
    ),
    rules=b"",
)

AUTOEXEC = r'''\ autoexec.f - Desk opens the Practice's entry lenses
ENTER-USERLAND
REQUIRE tui/applets/desk/desk.f
." DL-REQUIRE" CR

VARIABLE _dl-fails
VARIABLE _dl-checks
\ Count a check; report its number when FLAG is false.
: _dl-check  ( flag n -- )
    1 _dl-checks +!
    SWAP IF DROP EXIT THEN
    1 _dl-fails +! ." DESK LENSES ASSERT " . CR ;

\ Extended memory free: the unclaimed tail and every block on the free list.
VARIABLE _dl-xfree
VARIABLE _dl-xwalk
: _dl-xmem-available  ( -- u )
    0 _dl-xfree ! 0 _dl-xwalk ! XMEM-FL @
    BEGIN DUP _dl-xwalk @ 4096 < AND WHILE
        DUP @ _dl-xfree +! 8 + @
        1 _dl-xwalk +!
    REPEAT
    0= 30 _dl-check
    XMEM-FREE _dl-xfree @ + ;

\ The order the applets opened in, a digit each.
VARIABLE _dl-opened
: _dl-note  ( digit -- ) _dl-opened @ 10 * + _dl-opened ! ;
: _dl-init-first  ( instance -- ) DROP 1 _dl-note ;
: _dl-init-second  ( instance -- ) DROP 2 _dl-note ;
: _dl-init-other  ( instance -- ) DROP 9 _dl-note ;

\ Fills COMP and APP as an applet of the component ID, whose INIT is XT.
VARIABLE _dl-comp
VARIABLE _dl-app
: _dl-applet  ( id-a id-u comp app xt -- )
    SWAP _dl-app ! SWAP _dl-comp !
    _dl-comp @ COMP-DESC-INIT
    ROT ROT _dl-comp @ COMP.ID-U ! _dl-comp @ COMP.ID-A !
    _dl-app @ APP-DESC-INIT
    _dl-comp @ _dl-app @ APP.COMP-DESC !
    _dl-app @ APP.INIT-XT !
    S" <uidl><region><label id=lens text=L/></region></uidl>"
        _dl-app @ APP.UIDL-U ! _dl-app @ APP.UIDL-A ! ;

CREATE _dl-first-comp COMP-DESC ALLOT     CREATE _dl-first APP-DESC ALLOT
CREATE _dl-offered-comp COMP-DESC ALLOT   CREATE _dl-offered APP-DESC ALLOT
CREATE _dl-second-comp COMP-DESC ALLOT    CREATE _dl-second APP-DESC ALLOT
CREATE _dl-disabled-comp COMP-DESC ALLOT  CREATE _dl-disabled APP-DESC ALLOT
CREATE _dl-pinned-comp COMP-DESC ALLOT    CREATE _dl-pinned APP-DESC ALLOT
: _dl-fill  ( -- )
    S" test.desk.lens.first" _dl-first-comp _dl-first ['] _dl-init-first _dl-applet
    S" test.desk.lens.offered" _dl-offered-comp _dl-offered ['] _dl-init-other _dl-applet
    S" test.desk.lens.second" _dl-second-comp _dl-second ['] _dl-init-second _dl-applet
    S" test.desk.lens.disabled" _dl-disabled-comp _dl-disabled ['] _dl-init-other _dl-applet
    S" test.desk.lens.pinned" _dl-pinned-comp _dl-pinned ['] _dl-init-other _dl-applet ;
_dl-fill

\ The image's built-ins: installed and enabled, one disabled in its row,
\ and one the manifest does not name, pinned in its row.
_dl-first ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN
_dl-offered ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN
_dl-second ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN
_dl-disabled ACAT-F-BUILTIN DESK-QUEUE-BUILTIN
_dl-pinned ACAT-F-ENABLED ACAT-F-PINNED OR ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN

\ The id of hotbar row N's catalog row.
: _dl-hotbar-id$  ( n -- a u )
    CELLS _DESK-HOTBAR-ROWS + @ _DESK-CATALOG @ ACAT-NTH ACE-ID$ ;

VARIABLE _dl-desk
: _dl-cases  ( -- )
    DESK-RECOVERY? 0= 1 _dl-check
    DESK-PRACTICE-MANIFEST 0<> 2 _dl-check
    \ The two installed entry lenses opened, in the manifest's order, and
    \ nothing else did.
    _dl-opened @ 12 = 3 _dl-check
    DESK-SLOT-COUNT 2 = 4 _dl-check
    \ The lens of a component the image does not hold and the one whose
    \ catalog row is disabled did not open; Desk counts them and says so.
    _DESK-LENSES-SHORT @ 2 = 5 _dl-check
    _DESK-STATUS-VALUE
    _DSF-LA @ _DSF-LU @ S" Practice" STR-STR= 6 _dl-check
    _DSF-VA @ _DSF-VU @ S" lens" STR-STR= 7 _dl-check
    \ The hotbar: the non-running offered lenses the catalog has rows for, in
    \ the manifest's order, then the catalog's own pinned row; the two open
    \ entry lenses are omitted while running as tasks.
    _DESK-HOTBAR-COLLECT
    _DESK-HOTBAR-N @ 3 = DUP 8 _dl-check IF
        0 _dl-hotbar-id$ S" test.desk.lens.offered" STR-STR= 9 _dl-check
        1 _dl-hotbar-id$ S" test.desk.lens.disabled" STR-STR= 10 _dl-check
        2 _dl-hotbar-id$ S" test.desk.lens.pinned" STR-STR= 11 _dl-check
    THEN
    \ Closing an open entry lens returns it to the hotbar in manifest order.
    S" test.desk.lens.first" _DESK-CATALOG @ ACAT-FIND-ID ACE.SLOT @
        DUP 0<> 12 _dl-check DESK-CLOSE-ID
    _DESK-HOTBAR-COLLECT
    _DESK-HOTBAR-N @ 4 = DUP 13 _dl-check IF
        0 _dl-hotbar-id$ S" test.desk.lens.first" STR-STR= 17 _dl-check
        1 _dl-hotbar-id$ S" test.desk.lens.offered" STR-STR= 18 _dl-check
        2 _dl-hotbar-id$ S" test.desk.lens.disabled" STR-STR= 19 _dl-check
        3 _dl-hotbar-id$ S" test.desk.lens.pinned" STR-STR= 23 _dl-check
    THEN
    S" test.desk.lens.first" _DESK-OFFERED? 14 _dl-check
    S" test.desk.lens.offered" _DESK-OFFERED? 15 _dl-check
    S" test.desk.lens.pinned" _DESK-OFFERED? 0= 16 _dl-check ;
: _dl-driver  ( -- )
    _dl-desk @ DESK-INIT-CB
    _dl-cases ;
: _dl-desk-init  ( desk-instance -- )
    _dl-desk !
    ['] _dl-driver CATCH ?DUP IF
        1 _dl-fails +! ." DESK LENSES DRIVER THROW " . CR
    THEN
    ASHELL-QUIT ;

_DESK-FILL-DESC
' _dl-desk-init DESK-DESC APP.INIT-XT !

\ The machine's trust, composed before the baseline as a boot composition
\ composes it: the global root set read from the origin, then the freeze.
: _dl-machine-trust  ( -- )
    PLACES-DEFAULT DUP 0= ABORT" DESK LENSES FAIL no places"
    PLSET-ORIGIN DUP 0= ABORT" DESK LENSES FAIL no origin"
    WEB-ROOTS-REGISTER MTRUST-S-OK <> ABORT" DESK LENSES FAIL root set"
    MTRUST-FREEZE MTRUST-S-OK <> ABORT" DESK LENSES FAIL machine trust" ;
_dl-machine-trust

VARIABLE _dl-depth
VARIABLE _dl-heap
VARIABLE _dl-xmem
: _dl-shell-run  ( -- ) DESK-DESC ASHELL-RUN ;
DEPTH _dl-depth !
HEAP-FREE-BYTES _dl-heap !
_dl-xmem-available _dl-xmem !
' _dl-shell-run CATCH ?DUP IF
    1 _dl-fails +! ." DESK LENSES SHELL THROW " . CR
THEN
DEPTH _dl-depth @ = 20 _dl-check
HEAP-FREE-BYTES DUP _dl-heap @ <> IF
    ." DESK LENSES HEAP " DUP . ." expected " _dl-heap @ . CR
THEN
_dl-heap @ = 21 _dl-check
_dl-xmem-available DUP _dl-xmem @ <> IF
    ." DESK LENSES XMEM " DUP . ." expected " _dl-xmem @ . CR
THEN
_dl-xmem @ = 22 _dl-check

_dl-fails @ 0= IF
    ." DESK LENSES PASS " _dl-checks @ .
ELSE
    ." DESK LENSES FAIL " _dl-fails @ .
THEN CR
'''


def test_desk_opens_the_entry_lenses_the_manifest_names(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(harness, "OUTPUT_ROOT", tmp_path)
    monkeypatch.setitem(harness.PROFILES, PROFILE, harness.Profile(
        roots=("tui/applets/desk/desk.f",),
        resources=(),
        autoexec=AUTOEXEC,
        practice=PRACTICE,
        ready_markers=("DESK LENSES PASS",),
        stable_markers=("DESK LENSES PASS",),
        failure_markers=(
            "DESK LENSES FAIL",
            "DESK LENSES ASSERT",
            "DESK LENSES DRIVER THROW",
            "DESK LENSES SHELL THROW",
        ),
        linked=True,
        include_large_sample=False,
        total_sectors=16384,
    ))
    image = harness.build_image(PROFILE, tmp_path / "desk-entry-lenses.img")
    assert harness.smoke(
        PROFILE,
        image,
        cols=COLS,
        rows=ROWS,
        max_steps=MAX_STEPS,
        timeout=TIMEOUT,
    )
