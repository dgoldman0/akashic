#!/usr/bin/env python3
"""Desk loads the binding record the Practice's head pins.

A linked Desk starts over a Practice whose description binds one place:
the documents place of the image's form, which every development image's
Practice binds (documents_binding), here the boot volume's one place.  The
driver checks, once Desk has started, that Desk holds the binding record,
that the record binds that place with the documents role, and that the
status field warns of nothing.  It then removes the record's slot from the
home, as a damaged volume would lose it, has Desk load the records again as
its next start would, and checks that Desk then holds no binding record,
that its status field reads [Practice: binding], and that the policy and
the manifest are still Desk's.  Desk's teardown returns the stack depth,
heap and extended memory it found.  Machine trust is composed first, as a
boot composition composes it, since KDOS keeps the global root set for the
boot.
"""

from __future__ import annotations

from pathlib import Path
import sys

import pytest

LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402

PROFILE = "desk-bindings"
COLS, ROWS = 100, 32
MAX_STEPS = 12_000_000_000
TIMEOUT = 480.0

# No rules and no lens: the build adds the documents place's binding.
PRACTICE = harness.practice_description((), rules=b"")

AUTOEXEC = r'''\ autoexec.f - Desk loads the Practice's bindings
ENTER-USERLAND
REQUIRE tui/applets/desk/desk.f
." DB-REQUIRE" CR

VARIABLE _db-fails
VARIABLE _db-checks
\ Count a check; report its number when FLAG is false.
: _db-check  ( flag n -- )
    1 _db-checks +!
    SWAP IF DROP EXIT THEN
    1 _db-fails +! ." DESK BINDINGS ASSERT " . CR ;

\ Extended memory free: the unclaimed tail and every block on the free list.
VARIABLE _db-xfree
VARIABLE _db-xwalk
: _db-xmem-available  ( -- u )
    0 _db-xfree ! 0 _db-xwalk ! XMEM-FL @
    BEGIN DUP _db-xwalk @ 4096 < AND WHILE
        DUP @ _db-xfree +! 8 + @
        1 _db-xwalk +!
    REPEAT
    0= 30 _db-check
    XMEM-FREE _db-xfree @ + ;

\ The place that holds the head.
: _db-home  ( -- place ) _DESK-PRACTICE-ACTIVATION PACT-STORE PHEADVFS.PLACE @ ;

VARIABLE _db-desk
: _db-cases  ( -- )
    DESK-RECOVERY? 0= 1 _db-check
    DESK-PRACTICE-BINDINGS 0<> 2 _db-check
    DESK-PRACTICE-BINDINGS IF
        \ The documents place of the boot volume's form, bound by name.
        S" files" DESK-PRACTICE-BINDINGS PBND-FIND
        0= 3 _db-check PBND-PLACES = 4 _db-check
        PBND-ROLE-DOCUMENTS$ 0 DESK-PRACTICE-BINDINGS PBND-ROLE-NEXT
        1 = 5 _db-check 0= 6 _db-check PBND-PLACES = 7 _db-check
        0 PBND-PLACES DESK-PRACTICE-BINDINGS PBND-ENTRY
        DUP PBND-P.VOLUME DESK-PRACTICE-BINDINGS PBND-STR S" boot" STR-STR= 8 _db-check
        PBND-P.ACCESS @ PLACE-WRITABLE = 9 _db-check
    THEN
    _DESK-STATUS-VALUE _DSF-VISIBLE? 0= 10 _db-check
    \ The record's slot is lost: Desk holds none at its next load and says
    \ so; the policy and the manifest are still its own.
    S" /practice-bindings-a.bin" _db-home PLACE-RM 0= 11 _db-check
    _DESK-PRACTICE-BINDINGS PRECVFS-CLOSE _DESK-BINDINGS-LOAD
    _DESK-BINDINGS-STATUS @ PRECVFS-S-MISSING = 12 _db-check
    DESK-PRACTICE-BINDINGS 0= 13 _db-check
    _DESK-STATUS-VALUE
    _DSF-LA @ _DSF-LU @ S" Practice" STR-STR= 14 _db-check
    _DSF-VA @ _DSF-VU @ S" binding" STR-STR= 15 _db-check
    DESK-PRACTICE-POLICY 0<> 16 _db-check
    DESK-PRACTICE-MANIFEST 0<> 17 _db-check ;
: _db-driver  ( -- )
    _db-desk @ DESK-INIT-CB
    _db-cases ;
: _db-desk-init  ( desk-instance -- )
    _db-desk !
    ['] _db-driver CATCH ?DUP IF
        1 _db-fails +! ." DESK BINDINGS DRIVER THROW " . CR
    THEN
    ASHELL-QUIT ;

_DESK-FILL-DESC
' _db-desk-init DESK-DESC APP.INIT-XT !

\ The machine's trust, composed before the baseline as a boot composition
\ composes it: the global root set read from the origin, then the freeze.
: _db-machine-trust  ( -- )
    PLACES-DEFAULT DUP 0= ABORT" DESK BINDINGS FAIL no places"
    PLSET-ORIGIN DUP 0= ABORT" DESK BINDINGS FAIL no origin"
    WEB-ROOTS-REGISTER MTRUST-S-OK <> ABORT" DESK BINDINGS FAIL root set"
    MTRUST-FREEZE MTRUST-S-OK <> ABORT" DESK BINDINGS FAIL machine trust" ;
_db-machine-trust

VARIABLE _db-depth
VARIABLE _db-heap
VARIABLE _db-xmem
: _db-shell-run  ( -- ) DESK-DESC ASHELL-RUN ;
DEPTH _db-depth !
HEAP-FREE-BYTES _db-heap !
_db-xmem-available _db-xmem !
' _db-shell-run CATCH ?DUP IF
    1 _db-fails +! ." DESK BINDINGS SHELL THROW " . CR
THEN
DEPTH _db-depth @ = 20 _db-check
HEAP-FREE-BYTES DUP _db-heap @ <> IF
    ." DESK BINDINGS HEAP " DUP . ." expected " _db-heap @ . CR
THEN
_db-heap @ = 21 _db-check
_db-xmem-available DUP _db-xmem @ <> IF
    ." DESK BINDINGS XMEM " DUP . ." expected " _db-xmem @ . CR
THEN
_db-xmem @ = 22 _db-check

_db-fails @ 0= IF
    ." DESK BINDINGS PASS " _db-checks @ .
ELSE
    ." DESK BINDINGS FAIL " _db-fails @ .
THEN CR
'''


def test_desk_loads_the_binding_record_and_says_when_it_is_lost(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(harness, "OUTPUT_ROOT", tmp_path)
    monkeypatch.setitem(harness.PROFILES, PROFILE, harness.Profile(
        roots=("tui/applets/desk/desk.f",),
        resources=(),
        autoexec=AUTOEXEC,
        practice=PRACTICE,
        ready_markers=("DESK BINDINGS PASS",),
        stable_markers=("DESK BINDINGS PASS",),
        failure_markers=(
            "DESK BINDINGS FAIL",
            "DESK BINDINGS ASSERT",
            "DESK BINDINGS DRIVER THROW",
            "DESK BINDINGS SHELL THROW",
        ),
        linked=True,
        include_large_sample=False,
        total_sectors=16384,
    ))
    image = harness.build_image(PROFILE, tmp_path / "desk-bindings.img")
    assert harness.smoke(
        PROFILE,
        image,
        cols=COLS,
        rows=ROWS,
        max_steps=MAX_STEPS,
        timeout=TIMEOUT,
    )
