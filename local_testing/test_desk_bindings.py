#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Desk loads the binding record the Practice's head pins and takes its places.

A linked Desk starts over a Practice whose description binds two places and
a resource: work, a folder of the boot volume, which names its own writer,
a test component; the documents place of the image's form, which every
development image's Practice binds (documents_binding), here the boot
volume's one place, files; and Daybook's document as the calendar, which
Daybook's realize word realizes at enrollment (the image holds a module of
Daybook's package, so its enrollment boot loads Daybook's realize module).
Enrollment made work's folder, which the build carried onto the image's
boot volume; the boot removes it, as a folder removed from outside the
machine.  The driver checks, once Desk has started, that Desk holds the
binding record and its activation took both places: files as the boot's own
place, and work with its folder made again, so the status field reads
[Practice: binding].  An instance of the component work names is given work
to write and nothing else; one that needs the documents place is given
files, its documents place, and not work.  Two entry lenses open on work:
Desk sends the first, whose component maps resource.open to a capability of
its own, vfs://work/, which the capability records once Desk's bus runs;
the second maps nothing, and Desk counts it with the lenses that did not
open.  A third entry lens opens on the calendar: Desk sends it the locator
Daybook's realize word answered, an identity locator of the owner
org.akashic.daybook naming the document that Daybook's resident names from
the Practice's identity.  A lens reads the bindings view Desk lends every
component: the record and work's state.  However a lens opens it opens on
its row's binding: an offered lens on work, which the driver opens through
its catalog row as the launcher opens it, gets vfs://work/ too, and so does
the first entry lens once the driver has closed it and opened it again,
while Desk still counts only the lens that maps nothing.  The driver then
removes the record's slot from the home, as a damaged volume would lose it,
has Desk load the records again as its next start would, and checks that
Desk then holds no binding record and no bound place, that the view is
empty, that it still says [Practice: binding], and that the policy and the
manifest are still Desk's.  Desk says work's folder in a notice, and the
lens that did not open on work in another.  Desk's teardown returns the
stack depth, heap and extended memory it found, but for the pages the boot
volume's cache keeps of the entries the run looked up, which last the
mount.  Machine trust is composed first, as a boot composition composes it,
since KDOS keeps the global root set for the boot.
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

# No rules: a place of its own, which only the test's writer writes and
# its lens reads, and two entry lenses on it; the build adds the documents
# place's binding after them.
PRACTICE = harness.practice_description((), rules=b"""
[[practice.binding]]
name = "work"
label = "Work"
volume = "boot"
folder = "/work"
access = "writable"
writers = ["test.desk.bindings.writer"]
readers = ["test.desk.bindings.lens", "test.desk.bindings.offered"]

[[practice.entry]]
component = "test.desk.bindings.lens"
binding = "work"

[[practice.entry]]
component = "test.desk.bindings.blind"
binding = "work"

[[practice.offer]]
component = "test.desk.bindings.offered"
binding = "work"

[[practice.binding]]
name = "calendar"
label = "Calendar"
owner = "org.akashic.daybook"
component = "org.akashic.daybook"

[[practice.entry]]
component = "test.desk.bindings.reader"
binding = "calendar"
""")

AUTOEXEC = r'''\ autoexec.f - Desk loads the Practice's bindings
ENTER-USERLAND
REQUIRE tui/applets/desk/desk.f
REQUIRE tui/applets/daybook/document-name.f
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

\ The bytes the boot volume's cache holds, which grows a page at a time as
\ lookups meet new entries and keeps its pages for the mount; and what one
\ such page costs of extended memory, block header included.
: _db-cache-bytes  ( -- u ) PLACES-DEFAULT PLSET-HOME PLACE-VFS V.CACHE-BYTES @ ;
: _db-page-cost  ( -- u )
    _db-xmem-available 4096 ALLOCATE THROW _db-xmem-available ROT SWAP - SWAP FREE ;

\ The place that holds the head.
: _db-home  ( -- place ) _DESK-PRACTICE-ACTIVATION PACT-STORE PHEADVFS.PLACE @ ;

\ Two components: the writer work names, and one that writes the
\ documents place.  Descriptors on cell boundaries.
CREATE _db-desc-raw COMP-DESC 2 * 7 + ALLOT
: _db-desc  ( n -- desc ) COMP-DESC * _db-desc-raw 7 + -8 AND + ;
: _db-components  ( -- )
    0 _db-desc COMP-DESC-INIT
    S" test.desk.bindings.writer" 0 _db-desc COMP.ID-U ! 0 _db-desc COMP.ID-A !
    1 _db-desc COMP-DESC-INIT
    S" test.desk.bindings.paper" 1 _db-desc COMP.ID-U ! 1 _db-desc COMP.ID-A !
    PLACES-NEED-DOCUMENTS 1 _db-desc COMP.PLACE-NEEDS ! ;
_db-components
\ Two lenses: one whose component maps resource.open to a capability that
\ records the place and path it is asked to open, one that maps nothing.
VARIABLE _db-opened
CREATE _db-path 64 ALLOT  VARIABLE _db-path-u
CREATE _db-res-schema CS-SIZE ALLOT
CREATE _db-cap CAP-DESC ALLOT
CREATE _db-intent CINT-DESC-SIZE ALLOT
CREATE _db-lens-comp COMP-DESC ALLOT   CREATE _db-lens APP-DESC ALLOT
CREATE _db-blind-comp COMP-DESC ALLOT  CREATE _db-blind APP-DESC ALLOT
\ A third lens, whose resource.open takes a qualified locator and records
\ whether it is the calendar's: Daybook's document, as Daybook's resident
\ names it from the Practice's identity.
VARIABLE _db-read
CREATE _db-rcap CAP-DESC ALLOT
CREATE _db-rintent CINT-DESC-SIZE ALLOT
CREATE _db-reader-comp COMP-DESC ALLOT  CREATE _db-reader APP-DESC ALLOT
CREATE _db-loc-raw QLOC-SIZE 7 + ALLOT
: _db-loc  ( -- locator ) _db-loc-raw 7 + -8 AND ;
CREATE _db-rid RID-SIZE ALLOT
: _db-reader-open  ( request instance -- status )
    DROP CBR.ARGS _db-loc QLOC-VALUE@ IF CBUS-S-INVALID EXIT THEN
    _db-loc QLOC-OWNER$ DAYBOOK-OWNER$ STR-STR=
    _db-loc QLOC.MODE @ QLOC-M-IDENTITY = AND
    _DESK-PRACTICE-ACTIVATION PACT-HEAD PHEAD.ID _db-rid DAYBOOK-DOCUMENT-RID
    _db-loc QLOC.REF RREF.ID _db-rid RID= AND _db-read !
    CBUS-S-OK ;
: _db-lens-open  ( request instance -- status )
    CINST-PLACES >R CBR.ARGS R> IRES-PLACE@ ?DUP IF
        DROP 2DROP DROP CBUS-S-INVALID EXIT
    THEN
    PLACE-NAME S" work" STR-STR= _db-opened !
    64 MIN DUP _db-path-u ! _db-path SWAP MOVE
    CBUS-S-OK ;
: _db-init  ( instance -- ) DROP ;
: _db-applet  ( id-a id-u comp app -- )
    >R >R R@ COMP-DESC-INIT R@ COMP.ID-U ! R@ COMP.ID-A !
    R> R@ APP-DESC-INIT R@ APP.COMP-DESC !
    ['] _db-init R@ APP.INIT-XT !
    S" <uidl><region><label id=lens text=L/></region></uidl>"
        R@ APP.UIDL-U ! R> APP.UIDL-A ! ;
: _db-lenses  ( -- )
    _db-res-schema CS-INIT
    CV-T-RESOURCE _db-res-schema CS-ALLOW!
    IRES-VFS-URI-MAX _db-res-schema CS-MAX-LEN!
    _db-cap CAP-DESC-INIT
    CAP-K-COMMAND _db-cap CAP.KIND !
    S" test.lens.open" _db-cap CAP.ID-U ! _db-cap CAP.ID-A !
    _db-res-schema _db-cap CAP.IN-SCHEMA !
    CAP-E-NAVIGATE _db-cap CAP.EFFECTS !
    CAP-F-NEEDS-TARGET _db-cap CAP.FLAGS !
    ['] _db-lens-open _db-cap CAP.HANDLER-XT !
    _db-intent CINT-DESC-INIT
    S" resource.open" _db-intent CINTD.ID-U ! _db-intent CINTD.ID-A !
    _db-cap _db-intent CINTD.CAP !
    S" test.desk.bindings.lens" _db-lens-comp _db-lens _db-applet
    _db-cap _db-lens-comp COMP.CAPS-A ! 1 _db-lens-comp COMP.CAPS-N !
    _db-intent _db-lens-comp COMP.INTENTS-A ! 1 _db-lens-comp COMP.INTENTS-N !
    S" test.desk.bindings.blind" _db-blind-comp _db-blind _db-applet
    _db-rcap CAP-DESC-INIT
    CAP-K-COMMAND _db-rcap CAP.KIND !
    S" test.reader.open" _db-rcap CAP.ID-U ! _db-rcap CAP.ID-A !
    QLOC-VALUE-SCHEMA _db-rcap CAP.IN-SCHEMA !
    CAP-E-NAVIGATE _db-rcap CAP.EFFECTS !
    CAP-F-NEEDS-TARGET _db-rcap CAP.FLAGS !
    ['] _db-reader-open _db-rcap CAP.HANDLER-XT !
    _db-rintent CINT-DESC-INIT
    S" resource.open" _db-rintent CINTD.ID-U ! _db-rintent CINTD.ID-A !
    _db-rcap _db-rintent CINTD.CAP !
    S" test.desk.bindings.reader" _db-reader-comp _db-reader _db-applet
    _db-rcap _db-reader-comp COMP.CAPS-A ! 1 _db-reader-comp COMP.CAPS-N !
    _db-rintent _db-reader-comp COMP.INTENTS-A ! 1 _db-reader-comp COMP.INTENTS-N ! ;
_db-lenses
\ An offered lens on work, whose resource.open records whether it opened
\ on work.
VARIABLE _db-offered
CREATE _db-ocap CAP-DESC ALLOT
CREATE _db-ointent CINT-DESC-SIZE ALLOT
CREATE _db-offered-comp COMP-DESC ALLOT  CREATE _db-offered-app APP-DESC ALLOT
: _db-offered-open  ( request instance -- status )
    CINST-PLACES >R CBR.ARGS R> IRES-PLACE@ ?DUP IF
        DROP 2DROP DROP CBUS-S-INVALID EXIT
    THEN
    PLACE-NAME S" work" STR-STR= _db-offered ! 2DROP CBUS-S-OK ;
: _db-offered-lens  ( -- )
    _db-ocap CAP-DESC-INIT
    CAP-K-COMMAND _db-ocap CAP.KIND !
    S" test.offered.open" _db-ocap CAP.ID-U ! _db-ocap CAP.ID-A !
    _db-res-schema _db-ocap CAP.IN-SCHEMA !
    CAP-E-NAVIGATE _db-ocap CAP.EFFECTS !
    CAP-F-NEEDS-TARGET _db-ocap CAP.FLAGS !
    ['] _db-offered-open _db-ocap CAP.HANDLER-XT !
    _db-ointent CINT-DESC-INIT
    S" resource.open" _db-ointent CINTD.ID-U ! _db-ointent CINTD.ID-A !
    _db-ocap _db-ointent CINTD.CAP !
    S" test.desk.bindings.offered" _db-offered-comp _db-offered-app _db-applet
    _db-ocap _db-offered-comp COMP.CAPS-A ! 1 _db-offered-comp COMP.CAPS-N !
    _db-ointent _db-offered-comp COMP.INTENTS-A ! 1 _db-offered-comp COMP.INTENTS-N ! ;
_db-offered-lens
_db-offered-app ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN
\ The catalog row of the component ID names, and an open of it as the
\ launcher and the taskbar open their rows.
: _db-row  ( id-a id-u -- entry ) _DESK-CATALOG @ ACAT-FIND-ID ;
: _db-open  ( id-a id-u -- status ) _db-row _DESK-OPEN-CATALOG-ENTRY ;
_db-lens ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN
_db-blind ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN
_db-reader ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN
\ The lens's live instance.
: _db-lens-inst  ( -- instance )
    S" test.desk.bindings.lens" _DESK-REGISTRY @ CREG-TYPE-FIND
    _DESK-REGISTRY @ CREG-INST-BY-DESC ;
VARIABLE _db-view

\ The places Desk's activation gives a new instance of component N, which
\ _db-done gives back.
VARIABLE _db-inst
: _db-places  ( n -- set )
    _db-desc CINST-NEW THROW DUP _db-inst ! _DESK-PRACTICE-ACTIVATION PACT-PLACES ;
: _db-done  ( -- )
    _db-inst @ _DESK-PRACTICE-ACTIVATION PACT-PLACES-RELEASE _db-inst @ CINST-FREE ;
\ Whether SET holds the place NAME, and can write it.
: _db-writes?  ( name-a name-u set -- flag )
    PLSET-FIND ?DUP IF PLACE-WRITABLE? ELSE 0 THEN ;

VARIABLE _db-desk
: _db-cases  ( -- )
    DESK-RECOVERY? 0= 1 _db-check
    DESK-PRACTICE-BINDINGS 0<> 2 _db-check
    DESK-PRACTICE-BINDINGS IF
        \ The documents place of the boot volume's form, bound by name
        \ after the description's own binding.
        S" files" DESK-PRACTICE-BINDINGS PBND-FIND
        1 = 3 _db-check PBND-PLACES = 4 _db-check
        PBND-ROLE-DOCUMENTS$ 0 DESK-PRACTICE-BINDINGS PBND-ROLE-NEXT
        1 = 5 _db-check 1 = 6 _db-check PBND-PLACES = 7 _db-check
        1 PBND-PLACES DESK-PRACTICE-BINDINGS PBND-ENTRY
        DUP PBND-P.VOLUME DESK-PRACTICE-BINDINGS PBND-STR S" boot" STR-STR= 8 _db-check
        PBND-P.ACCESS @ PLACE-WRITABLE = 9 _db-check
    THEN
    \ The activation took both: files is the boot's own place; work's
    \ folder was missing and is made again, which Desk warns of.
    _DESK-PRACTICE-ACTIVATION PACT-BINDINGS DESK-PRACTICE-BINDINGS = 23 _db-check
    1 _DESK-PRACTICE-ACTIVATION PACT-BOUND
    PBND-STATE-F-BOOT = 24 _db-check 0= 25 _db-check 0<> 26 _db-check
    0 _DESK-PRACTICE-ACTIVATION PACT-BOUND
    PBND-STATE-F-MADE = 27 _db-check 0= 28 _db-check 0<> 29 _db-check
    S" /work" _db-home PLACE-RESOLVE NIP 0= 31 _db-check
    _DESK-PRACTICE-ACTIVATION PACT-BINDINGS-SHORT 1 = 32 _db-check
    _DESK-STATUS-VALUE _DSF-VA @ _DSF-VU @ S" binding" STR-STR= 10 _db-check
    \ The last notice is the blind lens's; the one Desk gave work's folder
    \ when the Practice activated reads, said again:
    _ASHELL-TOAST-MSG 2@ _DESK-LENS-REFUSED$ STR-STR= 50 _db-check
    _DESK-SAY-BINDINGS _ASHELL-TOAST-MSG 2@
    S" Bound place Work: its folder was missing and is made again, empty."
    STR-STR= 51 _db-check
    \ work's writer writes it, and reads files only as the origin, which
    \ the boot volume's one place is too; the component that writes
    \ documents writes files, its documents place, and is not given work.
    0 _db-places DUP S" work" ROT _db-writes? 33 _db-check
    DUP S" files" ROT _db-writes? 0= 34 _db-check
    PLSET-ORIGIN PLACE-NAME S" files" STR-STR= 35 _db-check _db-done
    1 _db-places DUP S" work" ROT PLSET-FIND 0= 36 _db-check
    DUP S" files" ROT _db-writes? 37 _db-check
    PLSET-DOCUMENTS PLACE-NAME S" files" STR-STR= 38 _db-check _db-done
    \ The three lenses opened; the one that maps nothing is counted at once,
    \ the second opens work's folder and the third the calendar once Desk's
    \ bus runs.
    DESK-SLOT-COUNT 3 = 40 _db-check
    _DESK-LENSES-SHORT @ 1 = 41 _db-check
    16 _DESK-BUS @ CBUS-PUMP DROP
    _db-opened @ 42 _db-check
    _db-path _db-path-u @ S" /" STR-STR= 43 _db-check
    _DESK-LENSES-SHORT @ 1 = 44 _db-check
    _db-read @ 52 _db-check
    \ The calendar is the record's one resource, which the view gives no
    \ state of its own.
    S" calendar" DESK-PRACTICE-BINDINGS PBND-FIND 0= 53 _db-check PBND-RESOURCES = 54 _db-check
    \ The bindings view, as a component looks it up: the record, and
    \ work's state, its folder made again.
    S" org.akashic.practice.bindings" _db-lens-inst CINST-SERVICE
    DUP _db-view ! PBVIEW-VALID? 45 _db-check
    _db-view @ PBVIEW-RECORD DESK-PRACTICE-BINDINGS = 46 _db-check
    PBND-PLACES 0 _db-view @ PBVIEW-STATE
    PBND-STATE-F-MADE = 47 _db-check 0= 48 _db-check
    PBND-RESOURCES 0 _db-view @ PBVIEW-STATE 0= 55 _db-check 0= 56 _db-check
    \ However a lens opens, it opens on its row's binding: the offered lens
    \ from an open of its catalog row, as the launcher opens it, and the
    \ entry lens on work closed and opened again.
    S" test.desk.bindings.offered" _db-open 0= 57 _db-check
    DESK-SLOT-COUNT 4 = 58 _db-check
    16 _DESK-BUS @ CBUS-PUMP DROP
    _db-offered @ 59 _db-check
    S" test.desk.bindings.lens" _db-row ACE.SLOT @ DESK-CLOSE-ID
    DESK-SLOT-COUNT 3 = 60 _db-check
    0 _db-opened ! 0 _db-path-u !
    S" test.desk.bindings.lens" _db-open 0= 61 _db-check
    16 _DESK-BUS @ CBUS-PUMP DROP
    _db-opened @ 62 _db-check
    _db-path _db-path-u @ S" /" STR-STR= 63 _db-check
    \ Both took their bindings: only the blind lens is short.
    _DESK-LENSES-SHORT @ 1 = 64 _db-check
    \ The record's slot is lost: Desk holds none at its next load and says
    \ so; the policy and the manifest are still its own.
    S" /practice-bindings-a.bin" _db-home PLACE-RM 0= 11 _db-check
    _DESK-PRACTICE-BINDINGS PRECVFS-CLOSE _DESK-BINDINGS-LOAD
    _DESK-BINDINGS-STATUS @ PRECVFS-S-MISSING = 12 _db-check
    DESK-PRACTICE-BINDINGS 0= 13 _db-check
    _DESK-PRACTICE-ACTIVATION PACT-BINDINGS 0= 39 _db-check
    _db-view @ PBVIEW-RECORD 0= 49 _db-check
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

\ A declaration lasts the boot, so the boot declares work as Desk's
\ activation does, labelled as the binding labels it, before the baseline:
\ the activation finds it again, as a second Desk run in one boot finds
\ the places its first declared, and Desk's run is measured on what it
\ takes and gives back itself.
: _db-declare  ( -- )
    S" boot" PLACES-VOLUME ABORT" DESK BINDINGS FAIL volume"
    >R S" work" S" /work" PLACE-WRITABLE R> PLACES-DECLARE
    ABORT" DESK BINDINGS FAIL declare"
    S" Work" ROT PLACE-LABEL! ABORT" DESK BINDINGS FAIL label" ;
_db-declare

\ Enrollment made work's folder, which the build carried onto the boot
\ volume; the boot removes it, as a folder removed from outside the
\ machine, so that Desk's activation makes it again.
: _db-unmake  ( -- )
    S" /work" PLACES-DEFAULT PLSET-HOME PLACE-VFS VFS-RM
    ABORT" DESK BINDINGS FAIL work's folder was not carried" ;
_db-unmake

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
VARIABLE _db-cache
VARIABLE _db-page
_db-page-cost _db-page !
: _db-shell-run  ( -- ) DESK-DESC ASHELL-RUN ;
DEPTH _db-depth !
HEAP-FREE-BYTES _db-heap !
_db-cache-bytes _db-cache !
_db-xmem-available _db-xmem !
' _db-shell-run CATCH ?DUP IF
    1 _db-fails +! ." DESK BINDINGS SHELL THROW " . CR
THEN
DEPTH _db-depth @ = 20 _db-check
HEAP-FREE-BYTES DUP _db-heap @ <> IF
    ." DESK BINDINGS HEAP " DUP . ." expected " _db-heap @ . CR
THEN
_db-heap @ = 21 _db-check
\ The cache's new pages stay with the mount.
_db-cache-bytes _db-cache @ - 4096 / _db-page @ * _db-xmem @ SWAP - _db-xmem !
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
        # Daybook's realize module, which the enrollment boot then loads,
        # and with it the module of the document's names the reader lens
        # checks against.
        roots=("tui/applets/desk/desk.f", "tui/applets/daybook/realize.f"),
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
