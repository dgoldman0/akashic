#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A Practice's script over Library, in a linked Desk on the emulator.

The mechanism's own journey (release plan item 5f, design section 11.3).
A Practice binds two Library collections, Inbox and Notes, which Library's
realize word makes at enrollment, and declares one native script, Capture
note (scripts/devtools/capture-note.f): when a member is added to Inbox,
it reads the member, asks Library for its logical generation and creates
a short managed document in Notes, titled as the member is, which says "A
note on" its title and whose lineage names the exact version it read.  Its rows, in the policy's
order: Library's change feed over Inbox, library.collection.changes, which
its trigger follows; library.document.read over Inbox, with the keys of
Inbox's exact state; library.status; and library.document.create, whose
collection the scope fills with Notes.  The manifest runs the runner's
resident and Library's, which holds Library's store and answers Library's
operations with no Library lens open, and lends the runner the view of its
scripts.  The driver files captures into Inbox through Library's service,
as an import into a bound collection does: a capture imported, then added
to the collection.

Desk runs three times in one boot.  The first run checks the approval
screen and its refusal, then the approval; a capture filed into Inbox,
which Library's change feed carries to a run that makes one note in Notes;
a capture titled "Here: ", whose script asks for its note in Inbox, which
the run's scope refuses before the call is sent, so the run ends with no
change; Run again of the first run, whose create Library answers as a
replay with no effect; a capture filed while the script is disabled, which
runs once it is enabled, the watch's wait having been given up and
completed as cancelled by Library; revoking, after which a capture runs no
more until the script is approved again; and a capture whose run Desk
stops after its read, before any change: asked to close, Desk asks first
whether to shut down with a run in flight, and the person chooses Shut
down.  The second run finds that run cancelled as Desk shut down, offered
again, and runs it again; then Desk stops, the same way, another run once
its create has made the note.  The boot then
updates the Practice without Library's resident, so no one runs Library's
owner.  The third run finds the cut run indeterminate, and the watch
blocked: Inbox's binding cannot be used, which a notice says.  Library's
lens, opened then as the launcher opens it, holds the store itself and
answers Library's operations, so the runner sends the watch again, the
lens holds its wait and answers it once a capture is filed, and the run
makes its note; Desk stops with the wait held, which the lens completes as
cancelled as it closes.  Each run's
teardown returns the stack depth, heap and extended memory it found, but
for the pages the boot volume's cache keeps.  The first run also reports
what one change takes from its commit to the end of its run: Desk's ticks
and cycles, and the calls over Library's store.
"""

from __future__ import annotations

from pathlib import Path
import sys

import pytest

LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402
from toolchain.image.forth import _forth_byte_buffer  # noqa: E402

PROFILE = "desk-script-journey"
COLS, ROWS = 100, 32
# The three runs and the update between them took 4,710,021,867 steps and
# 356 s, beside a narrow run of the test tool (2026-12-14).
MAX_STEPS = 6_000_000_000
TIMEOUT = 900.0

RUNNER = """
[[practice.resident]]
component = "org.akashic.practice.scripts"
roles = ["notice"]

[practice.dispatch]
sources = ["org.akashic.practice.scripts"]

[[practice.dispatch.handler]]
action = "practice.script.run"
component = "org.akashic.practice.scripts"

[[practice.lend]]
service = "org.akashic.practice.scripts-view"
component = "org.akashic.practice.scripts"
"""

# Library's resident, which holds the store and answers Library's
# operations with no lens open.
LIBRARY_RESIDENT = """
[[practice.resident]]
component = "org.akashic.library.applet"
roles = []
"""

LIBRARY = """
[[practice.lend]]
service = "org.akashic.runtime.resource-owners"
component = "org.akashic.library.applet"

[[practice.publisher]]
owner = "org.akashic.library"
component = "org.akashic.library.applet"

[[practice.binding]]
name = "inbox"
label = "Inbox"
owner = "org.akashic.library"
component = "org.akashic.library.applet"

[[practice.binding]]
name = "notes"
label = "Notes"
owner = "org.akashic.library"
component = "org.akashic.library.applet"
"""

# The script's rows, in the order its step names them.
SCRIPT = """
[[practice.operation]]
component = "org.akashic.library.applet"
operation = "library.collection.changes"
effects = ["observe"]
scripts = ["capture-note"]

[[practice.operation.scope]]
key = "collection"
bindings = ["inbox"]

[[practice.operation]]
component = "org.akashic.library.applet"
operation = "library.document.read"
effects = ["observe"]
scripts = ["capture-note"]

[[practice.operation.scope]]
key = "collection"
bindings = ["inbox"]
revision = "collection_domain_revision"
digest = "request_digest"

[[practice.operation]]
component = "org.akashic.library.applet"
operation = "library.status"
effects = ["observe"]
scripts = ["capture-note"]
scope = "any"

[[practice.operation]]
component = "org.akashic.library.applet"
operation = "library.document.create"
effects = ["mutate", "persist"]
scripts = ["capture-note"]

[[practice.operation.scope]]
key = "collection"
bindings = ["notes"]

[[practice.script]]
name = "capture-note"
label = "Capture note"
engine = "native"
code = "org.akashic.script.devtools.capture-note"
steps = 6
calls = 4
changes = 1
time-ms = 60000
disclosure = 65536
backlog = 3

[[practice.script.trigger]]
feed = "library.collection.changes"
component = "org.akashic.library.applet"
binding = "inbox"
kinds = ["added"]
"""

PRACTICE = (RUNNER + LIBRARY_RESIDENT + LIBRARY + SCRIPT).encode()
# The update before the third run: the same Practice without Library's
# resident.
UNRUN = RUNNER + LIBRARY + SCRIPT

AUTOEXEC = r'''\ autoexec.f - A Practice's script over Library, headless
ENTER-USERLAND
REQUIRE tui/applets/desk/desk.f
REQUIRE runtime/scripts/resident.f
REQUIRE scripts/devtools/capture-note.f
REQUIRE runtime/practice-enroll.f
REQUIRE tui/applets/library/library.f
REQUIRE tui/applets/library/realize.f
." SJ-REQUIRE" CR

VARIABLE _sj-fails
VARIABLE _sj-checks
VARIABLE _sj-diag-xt   \ says how the runner stands, once it is there
\ Counts a check; reports its number, and how the runner stands, when
\ FLAG is false.
: _sj-check  ( flag n -- )
    1 _sj-checks +!
    SWAP IF DROP EXIT THEN
    1 _sj-fails +! ." SCRIPT JOURNEY ASSERT " . CR
    _sj-diag-xt @ ?DUP IF EXECUTE THEN ;
\ The same for a check the cases after it need: they stop when it fails.
: _sj-must  ( flag n -- ) OVER >R _sj-check R> 0= IF 7000 THROW THEN ;

\ Extended memory free: the unclaimed tail and every block on the free list.
VARIABLE _sj-xfree
VARIABLE _sj-xwalk
: _sj-xmem-available  ( -- u )
    0 _sj-xfree ! 0 _sj-xwalk ! XMEM-FL @
    BEGIN DUP _sj-xwalk @ 4096 < AND WHILE
        DUP @ _sj-xfree +! 8 + @
        1 _sj-xwalk +!
    REPEAT
    0= 999 _sj-check
    XMEM-FREE _sj-xfree @ + ;
: _sj-cache-bytes  ( -- u ) PLACES-DEFAULT PLSET-HOME PLACE-VFS V.CACHE-BYTES @ ;
: _sj-page-cost  ( -- u )
    _sj-xmem-available 4096 ALLOCATE THROW _sj-xmem-available ROT SWAP - SWAP FREE ;

\ Library, a built-in whose resident the Practice's manifest names; no
\ Library lens opens.  The runner's component.
CREATE _sj-library APP-DESC ALLOT
_sj-library LIBRARY-APPLET-ENTRY
_sj-library ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN
PSCRIPTS-COMPONENT DESK-QUEUE-COMPONENT

\ ---------------------------------------------------------------------
\  Driving Desk
\ ---------------------------------------------------------------------

VARIABLE _sj-desk
VARIABLE _sj-ticks
: _sj-tick  ( n -- ) 0 ?DO _sj-desk @ DESK-TICK-CB 1 _sj-ticks +! LOOP ;

\ The state of the resident RECORD opened, or 0.
: _sj-resident  ( record -- state | 0 )
    _DESK-RESIDENT-COUNT 0 ?DO
        I _DESK-RESIDENT DUP _DRS-RECORD + @ 2 PICK = IF
            _DRS-STATE + @ NIP UNLOOP EXIT
        THEN
        DROP
    LOOP
    DROP 0 ;
: _sj-runner  ( -- runner | 0 ) PSCRIPTS-RESIDENT _sj-resident ;
: _sj-lib  ( -- state | 0 ) LIBRARY-RESIDENT _sj-resident ;
: _sj-store  ( -- store ) _sj-runner PSRN-STORE ;
: _sj-runs  ( -- n ) _sj-store PSST-RUN-COUNT@ ;
: _sj-run  ( serial -- run ) 1- _sj-store PSST-RUN-NTH ;
: _sj-last  ( -- run ) _sj-runs _sj-run ;
\ Ticks until run count N has its last run ended, at most 400 ticks.
: _sj-ended  ( n -- flag )
    400 0 DO
        _sj-runs OVER >= IF _sj-last PSST-R.PHASE @ PSST-ENDED = IF DROP -1 UNLOOP EXIT THEN THEN
        1 _sj-tick
    LOOP
    DROP 0 ;
\ Whoever holds Library's store and answers its operations: the
\ resident, or the lens when no resident runs; its runtime and its
\ capability work, which holds the requests that wait.
VARIABLE _sj-rtv  VARIABLE _sj-workv
: _sj-use-resident  ( -- ok? )
    _sj-lib ?DUP 0= IF 0 EXIT THEN
    DUP _LBR.RUNTIME @ _sj-rtv ! _LBR.WORK @ _sj-workv ! -1 ;
: _sj-lens  ( -- instance | 0 )
    S" org.akashic.library.applet" _DESK-REGISTRY @ CREG-TYPE-FIND _DESK-LENS-BY-DESC ;
: _sj-use-lens  ( -- ok? )
    _sj-lens ?DUP 0= IF 0 EXIT THEN
    _LAPP-ACTIVATE _LAPP-OWNER@ _sj-rtv ! _LAPP-CAPABILITY-WORK _sj-workv !
    _sj-rtv @ 0<> _sj-workv @ 0<> AND ;
: _sj-lib-held  ( -- n ) _sj-workv @ LIBRARY-CAPABILITY-WORK-HELD-N ;
: _sj-watch  ( -- w ) 0 _sj-runner _PSRN-WNTH ;
\ Ticks until the watch's wait is with Library, at most 200 ticks.
: _sj-held  ( -- flag )
    200 0 DO
        _sj-watch _PSRW.STATE @ PSRN-W-HELD = _sj-lib-held 1 = AND IF -1 UNLOOP EXIT THEN
        1 _sj-tick
    LOOP
    0 ;
: _sj-toast$  ( -- a u ) _ASHELL-TOAST-MSG 2@ ;
: _sj-approval  ( -- approval why ) 0 _sj-runner PSRN-APPROVAL ;
\ Call K of the last run's log: operation, status and flags.
: _sj-log@  ( k -- op status flags ) _sj-last PSST-LOG@ ;
\ The scripts screen's view, its row I's text and its row I's actions.
: _sj-view  ( -- view ) _DESK-SCRIPTS-VIEW ;
: _sj-row$  ( i -- a u ) _sj-view PSCV-ROW ;
: _sj-acts  ( i -- mask ) _sj-view PSCV-ACTIONS ;

\ ---------------------------------------------------------------------
\  Library, through its resident
\ ---------------------------------------------------------------------

: _sj-rt  ( -- runtime ) _sj-rtv @ ;
: _sj-svc  ( -- service work ) _sj-rt LIBRARY-RUNTIME-SERVICE _sj-rt LIBRARY-RUNTIME-SERVICE-WORK ;
: _sj-gen  ( -- generation ) _sj-rt LIBRARY-RUNTIME-SERVICE-WORK LIBRARY-SERVICE-LOGICAL-GENERATION@ ;
: _sj-aligned  ( raw -- a ) 7 + -8 AND ;

\ The collections the record binds as Inbox and Notes.
CREATE _sj-loc-raw QLOC-SIZE 7 + ALLOT
: _sj-loc  ( -- locator ) _sj-loc-raw _sj-aligned ;
: _sj-locator  ( name-a name-u -- status )
    DESK-PRACTICE-BINDINGS ?DUP 0= IF 2DROP -1 EXIT THEN
    DUP >R PBND-FIND DUP 0< IF 2DROP R> DROP -1 EXIT THEN
    NIP R> _sj-loc PBND-QLOC! ;
CREATE _sj-inbox 32 ALLOT
CREATE _sj-notes 32 ALLOT
: _sj-bindings  ( -- ok? )
    S" inbox" _sj-locator IF 0 EXIT THEN _sj-loc QLOC.REF RREF.ID _sj-inbox RID-COPY
    S" notes" _sj-locator IF 0 EXIT THEN _sj-loc QLOC.REF RREF.ID _sj-notes RID-COPY
    -1 ;

\ A capture filed into Inbox, as an import into a bound collection files
\ one: a capture of a file, its one origin, imported through the service,
\ then added to the collection, each at the logical generation it read.
CREATE _sj-cd-raw LIBRARY-DOCUMENT-INITIAL-DRAFT-SIZE 7 + ALLOT
CREATE _sj-ce-raw LIB-ENTRY-SIZE 7 + ALLOT
CREATE _sj-cc-raw LIB-CONTENT-SIZE 7 + ALLOT
CREATE _sj-cr-raw LIB-ENTRY-SIZE 7 + ALLOT
CREATE _sj-cq-raw LIBRARY-DOCUMENT-CREATE-REQUEST-SIZE 7 + ALLOT
CREATE _sj-ca-raw LIBRARY-COLLECTION-ADD-REQUEST-SIZE 7 + ALLOT
CREATE _sj-cl-raw LIBPA-COLLECTION-SIZE 7 + ALLOT
CREATE _sj-co-raw LIB-ORIGIN-SIZE 7 + ALLOT
LIB-METADATA-FACT-HEADER-SIZE LIB-ORIGIN-SIZE + CONSTANT _sj-cf-u
CREATE _sj-cf-raw _sj-cf-u 7 + ALLOT
: _sj-cd  ( -- draft ) _sj-cd-raw _sj-aligned ;
: _sj-ce  ( -- entry ) _sj-ce-raw _sj-aligned ;
: _sj-cc  ( -- content ) _sj-cc-raw _sj-aligned ;
: _sj-cr  ( -- entry ) _sj-cr-raw _sj-aligned ;
: _sj-cq  ( -- request ) _sj-cq-raw _sj-aligned ;
: _sj-ca  ( -- request ) _sj-ca-raw _sj-aligned ;
: _sj-cl  ( -- collection ) _sj-cl-raw _sj-aligned ;
: _sj-co  ( -- origin ) _sj-co-raw _sj-aligned ;
: _sj-cf  ( -- facts ) _sj-cf-raw _sj-aligned ;
CREATE _sj-text 64 ALLOT
VARIABLE _sj-filed
: _sj-origin!  ( -- )
    _sj-co LIB-ORIGIN-INIT  LIB-ORIGIN-VFS-SNAPSHOT _sj-co LIBO.KIND !
    S" /inbox/filed.txt" DUP _sj-co LIBO.VFS LIBV.PATH-U ! _sj-co LIBO.VFS LIBV.PATH SWAP CMOVE
    _sj-cd LSDID-CONTENT$ DUP _sj-co LIBO.VFS LIBV.CONTENT-U !
    _sj-co LIBO.VFS LIBV.CONTENT-DIGEST SHA3-256-HASH
    QLOC-DK-PROJECTION-CONTENT _sj-co LIBO.VFS LIBV.DIGEST-KIND !
    _sj-cf _sj-cf-u 0 FILL  LIB-METADATA-FACT-ORIGIN _sj-cf LIBMF.KIND !
    LIB-ORIGIN-SIZE _sj-cf LIBMF.PAYLOAD-U !  _sj-co _sj-cf LIBMF.PAYLOAD LIB-ORIGIN-SIZE MOVE ;
: _sj-file  ( title-a title-u -- status )
    _sj-cd LIBRARY-DOCUMENT-INITIAL-DRAFT-INIT
    1 _sj-filed +!
    _sj-cd LSDID.ID 32 _sj-filed @ 64 + FILL
    _sj-cd LSDID.OPERATION-KEY 32 _sj-filed @ 128 + FILL
    LIB-KIND-CAPTURE _sj-cd LSDID.KIND !  LIB-MEDIA-TEXT-PLAIN _sj-cd LSDID.MEDIA !
    _sj-rt LIBRARY-RUNTIME-SERVICE-WORK LIBRARY-SERVICE-NEXT-MUTATION@
        _sj-cd LSDID.MUTATION-SEQUENCE !
    DUP _sj-cd LSDID.TITLE-U ! _sj-cd LSDID.TITLE SWAP CMOVE
    _sj-text 64 _sj-filed @ 48 + FILL
    _sj-text _sj-cd LSDID.CONTENT-A !  64 _sj-cd LSDID.CONTENT-U !
    _sj-origin!
    _sj-cf _sj-cf-u _sj-cd LIBRARY-DOCUMENT-INITIAL-DRAFT-FACTS! ?DUP IF EXIT THEN
    _sj-cd _sj-ce _sj-cc LIBRARY-SERVICE-PREPARE-CAPTURE-IMPORT ?DUP IF EXIT THEN
    _sj-cq LIBRARY-DOCUMENT-CREATE-REQUEST-INIT
    _sj-ce _sj-cq LSDCR.ENTRY !  _sj-cc _sj-cq LSDCR.CONTENT !
    _sj-cd LSDID.FACTS-A @ _sj-cq LSDCR.FACTS-A !  _sj-cd LSDID.FACTS-U @ _sj-cq LSDCR.FACTS-U !
    _sj-gen _sj-cq LSDCR.EXPECTED-LOGICAL !  _sj-cr _sj-cq LSDCR.RESULT !
    _sj-cq _sj-svc LIBRARY-SERVICE-IMPORT-CAPTURE ?DUP IF EXIT THEN
    _sj-ca LIBRARY-COLLECTION-ADD-REQUEST-INIT
    _sj-inbox _sj-ca LSCAR.COLLECTION RID-COPY
    _sj-cr LIBE.ID _sj-ca LSCAR.MEMBER RID-COPY
    _sj-gen _sj-ca LSCAR.EXPECTED-LOGICAL !  _sj-cl _sj-ca LSCAR.RESULT !
    _sj-ca _sj-svc LIBRARY-SERVICE-ADD-COLLECTION-MEMBER ;

\ Notes: how many members it has, and the one its last change added, read
\ into _sj-ent, whose title and lineage a note's check reads.
CREATE _sj-rd-raw LIBRARY-COLLECTION-READ-REQUEST-SIZE 7 + ALLOT
CREATE _sj-col-raw LIBPA-COLLECTION-SIZE 7 + ALLOT
CREATE _sj-col2-raw LIBPA-COLLECTION-SIZE 7 + ALLOT
CREATE _sj-chr-raw LIBRARY-CHANGES-REQUEST-SIZE 7 + ALLOT
CREATE _sj-row-raw LIBPA-CHANGE-ROW-SIZE 7 + ALLOT
CREATE _sj-dq-raw LIBRARY-DOCUMENT-READ-REQUEST-SIZE 7 + ALLOT
CREATE _sj-ent-raw LIB-ENTRY-SIZE 7 + ALLOT
CREATE _sj-dsc-raw LIBPA-CONTENT-DESCRIPTOR-SIZE 7 + ALLOT
: _sj-rd  ( -- request ) _sj-rd-raw _sj-aligned ;
: _sj-col  ( -- collection ) _sj-col-raw _sj-aligned ;
: _sj-col2  ( -- collection ) _sj-col2-raw _sj-aligned ;
: _sj-chr  ( -- request ) _sj-chr-raw _sj-aligned ;
: _sj-row  ( -- row ) _sj-row-raw _sj-aligned ;
: _sj-dq  ( -- request ) _sj-dq-raw _sj-aligned ;
: _sj-ent  ( -- entry ) _sj-ent-raw _sj-aligned ;
: _sj-dsc  ( -- descriptor ) _sj-dsc-raw _sj-aligned ;
: _sj-coll  ( rid -- status )
    _sj-rd LIBRARY-COLLECTION-READ-REQUEST-INIT
    _sj-rd LSCRR.RID RID-COPY _sj-col _sj-rd LSCRR.RESULT !
    _sj-rd _sj-svc LIBRARY-SERVICE-READ-COLLECTION ;
: _sj-notes-n  ( -- n ) _sj-notes _sj-coll IF -1 EXIT THEN _sj-col LIBPAC.MEMBER-N @ ;
: _sj-last-note  ( -- status )
    _sj-notes _sj-coll ?DUP IF EXIT THEN
    _sj-chr LIBRARY-CHANGES-REQUEST-INIT
    _sj-notes _sj-chr LSCHR.RID RID-COPY
    _sj-col LIBPAC.CHANGES @ 1- 0 MAX _sj-chr LSCHR.AFTER !
    _sj-row _sj-chr LSCHR.ROWS !  1 _sj-chr LSCHR.CAPACITY !
    _sj-col2 _sj-chr LSCHR.COLLECTION !
    _sj-chr _sj-svc LIBRARY-SERVICE-READ-CHANGES ?DUP IF EXIT THEN
    _sj-chr LSCHR.N @ 1 <> IF -1 EXIT THEN
    _sj-dq LIBRARY-DOCUMENT-READ-REQUEST-INIT
    _sj-row LIBPACH.MEMBER _sj-dq LSDQR.RID RID-COPY
    _sj-ent _sj-dq LSDQR.ENTRY !  _sj-dsc _sj-dq LSDQR.DESCRIPTOR !
    _sj-dq _sj-svc LIBRARY-SERVICE-READ-CURRENT ;
\ Whether the last note is titled A U, as the capture it notes is, its
\ lineage one exact version.
: _sj-noted?  ( a u -- flag )
    _sj-last-note IF 2DROP 0 EXIT THEN
    _sj-ent LIBE.TITLE _sj-ent LIBE.TITLE-U @ STR-STR=
    _sj-ent LIBE.LINEAGE-N @ 1 = AND ;

\ The person asks Desk to close while a run is in flight: Desk asks first,
\ whether to shut down anyway, and the person chooses Shut down.  N
\ numbers the two checks.
: _sj-shut-down  ( n -- )
    APP-CLOSE-R-QUIT _sj-desk @ DESK-REQUEST-CLOSE-CB APP-CLOSE-D-DEFER = OVER _sj-check
    _DESK-SCREEN-SLOT ?DUP IF _SL-DESC @ SCHS-SHUTDOWN-DESC = ELSE 0 THEN SWAP 1+ _sj-check
    _DESK-SHUTDOWN-CONFIRMED ;

\ How the runner stands: the script's approval and why, its watch, its last
\ run and log, Library's requests held, and the last notice.
: _sj-diag  ( -- )
    _sj-runner 0= IF ." SCRIPT JOURNEY STATE no runner" CR EXIT THEN
    ." SCRIPT JOURNEY STATE approval " _sj-approval SWAP . .
    ." watch " _sj-runner _PSRN-WCOUNT DUP . IF _sj-watch DUP _PSRW.STATE @ . _PSRW.WHY @ . THEN
    ." phase " _sj-runner _PSRN.R-PHASE @ .
    ." runs " _sj-runs DUP . IF
        ." last " _sj-last PSST-R.PHASE @ . _sj-last PSST-R.OUTCOME @ .
        _sj-last PSST-R.REASON @ . _sj-last PSST-R.STEPS @ . _sj-last PSST-R.CALLS @ .
        _sj-last PSST-R.CHANGES @ . _sj-last PSST-LOG-N DUP .
        0 ?DO ." log " I _sj-log@ . . . LOOP
    THEN
    _sj-workv @ IF ." held " _sj-lib-held . ." notes " _sj-notes-n . THEN
    ." lent " _DESK-BROKER SBRK-LENT . CR
    ." SCRIPT JOURNEY TOAST " _sj-toast$ TYPE CR ;
' _sj-diag _sj-diag-xt !

\ ---------------------------------------------------------------------
\  The first run
\ ---------------------------------------------------------------------

VARIABLE _sj-ask
: _sj-approve-cases  ( -- )
    _sj-runner 0<> 1 _sj-must
    _sj-use-resident 2 _sj-must
    _sj-bindings 3 _sj-must
    5 _sj-tick
    _DESK-BROKER SBRK-ASKING SWAP DUP _sj-ask ! 0<> 4 _sj-must
    DUP SDSP-TITLE$ S" Capture note" STR-STR= 5 _sj-check
    SDSP-TRIGGER$ S" When Inbox reports added" STR-STR= 6 _sj-check
    _sj-toast$ S" 1 script waits for your approval" STR-STR= 7 _sj-check
    _sj-approval DROP PSRN-A-ASKING = 8 _sj-check
    \ Refused, the script waits; asked again, it is granted.
    _sj-ask @ 0 SBRK-NOW _DESK-BROKER SBRK-ANSWER 0= 9 _sj-check
    3 _sj-tick
    _sj-approval PSRN-R-REFUSED = SWAP PSRN-A-NEEDED = AND 10 _sj-check
    _sj-lib-held 0= 11 _sj-check
    0 _sj-runner PSRN-APPROVE 0= 12 _sj-check
    _DESK-BROKER SBRK-ASKING DROP DUP _sj-ask ! 0<> 13 _sj-must
    _sj-ask @ -1 SBRK-NOW _DESK-BROKER SBRK-ANSWER 0= 14 _sj-check
    \ The watch asks Library where Inbox's changes end, then Library holds
    \ its wait.
    _sj-held 15 _sj-must
    _sj-approval DROP PSRN-A-APPROVED = 16 _sj-check
    _sj-runs 0= 17 _sj-check ;

\ What one change takes, from its commit to its run's end: Desk's ticks
\ and cycles to the run's start and to its end, and the calls over
\ Library's store.
VARIABLE _sj-c0  VARIABLE _sj-k0  VARIABLE _sj-t0
VARIABLE _sj-c1  VARIABLE _sj-k1  VARIABLE _sj-t1
: _sj-measure-begin  ( -- )
    PERF-CYCLES _sj-c0 ! LIBRARY-REPOSITORY-CHECKS @ _sj-k0 ! _sj-ticks @ _sj-t0 ! ;
: _sj-started  ( n -- flag )
    400 0 DO _sj-runs OVER >= IF DROP -1 UNLOOP EXIT THEN 1 _sj-tick LOOP DROP 0 ;
: _sj-measure-start  ( -- )
    PERF-CYCLES _sj-c1 ! LIBRARY-REPOSITORY-CHECKS @ _sj-k1 ! _sj-ticks @ _sj-t1 ! ;
\ The figures, kept for the report after the last run.
CREATE _sj-m 6 CELLS ALLOT
: _sj-measure-end  ( -- )
    _sj-t1 @ _sj-t0 @ - _sj-m !  _sj-c1 @ _sj-c0 @ - _sj-m CELL+ !
    _sj-k1 @ _sj-k0 @ - _sj-m 2 CELLS + !  _sj-ticks @ _sj-t1 @ - _sj-m 3 CELLS + !
    PERF-CYCLES _sj-c1 @ - _sj-m 4 CELLS + !
    LIBRARY-REPOSITORY-CHECKS @ _sj-k1 @ - _sj-m 5 CELLS + ! ;
: _sj-measure.  ( -- )
    ." SCRIPT JOURNEY MEASURE commit to start: ticks " _sj-m @ .
    ." cycles " _sj-m CELL+ @ . ." store calls " _sj-m 2 CELLS + @ .
    ." ; start to end: ticks " _sj-m 3 CELLS + @ .
    ." cycles " _sj-m 4 CELLS + @ . ." store calls " _sj-m 5 CELLS + @ . CR ;

: _sj-run-cases  ( -- )
    \ A capture filed in Inbox: Library's feed answers the wait it holds,
    \ and the run reads the capture, asks Library's state and notes it in
    \ Notes, its lineage the capture's exact version.
    S" Orbits" _sj-file 0= 20 _sj-must
    _sj-measure-begin
    1 _sj-started 21 _sj-must
    _sj-measure-start
    1 _sj-ended 22 _sj-must
    _sj-measure-end
    _sj-last PSST-R.OUTCOME @ SACT-O-COMPLETED = 23 _sj-check
    _sj-last PSST-R.CHANGES @ 1 = 24 _sj-check
    _sj-last PSST-R.CALLS @ 3 = 25 _sj-check
    0 _sj-log@ DROP CBUS-S-OK = SWAP 1 = AND 26 _sj-check
    2 _sj-log@ PSST-LF-CHANGE = SWAP CBUS-S-OK = AND SWAP 3 = AND 27 _sj-check
    _sj-notes-n 1 = 28 _sj-check
    S" Orbits" _sj-noted? 29 _sj-check
    _sj-last PSST-R.NOTE BSLOT$ S" Noted Orbits" STR-STR= 30 _sj-check
    _sj-toast$ S" Capture note: Noted Orbits" STR-STR= 31 _sj-check
    _sj-held 32 _sj-must
    \ A capture whose script asks for its note beside it, in Inbox: the
    \ run's scope fills the create's collection with Notes and refuses the
    \ call before it is sent, and the script, told so, ends with no change.
    S" Here: Moons" _sj-file 0= 33 _sj-must
    2 _sj-ended 34 _sj-must
    _sj-last PSST-R.OUTCOME @ SACT-O-COMPLETED = 35 _sj-check
    _sj-last PSST-R.CHANGES @ 0= 36 _sj-check
    2 _sj-log@ DROP CBUS-S-DENIED = SWAP 3 = AND 37 _sj-check
    _sj-notes-n 1 = 38 _sj-check
    _sj-last PSST-R.NOTE BSLOT$ S" Not noted: Here: Moons" STR-STR= 39 _sj-check
    _sj-held 40 _sj-must ;

: _sj-hand-cases  ( -- )
    \ The first run again: its calls repeat their invocations, and Library
    \ answers the create as a replay with no effect.
    1 _sj-run PSST-R.SERIAL @ _sj-runner PSRN-RUN-AGAIN 0= 41 _sj-check
    3 _sj-ended 42 _sj-must
    _sj-last PSST-R.OUTCOME @ SACT-O-COMPLETED = 43 _sj-check
    2 _sj-log@ DROP CBUS-S-NO-EFFECT = SWAP 3 = AND 44 _sj-check
    _sj-last PSST-R.KIND @ SDSP-K-MANUAL = 45 _sj-check
    _sj-last PSST-R.IDENTITY 1 _sj-run PSST-R.IDENTITY RID= 46 _sj-check
    _sj-notes-n 1 = 47 _sj-check
    _sj-held 48 _sj-must ;

: _sj-state-cases  ( -- )
    \ Disabled, the watch gives its wait up, and Library completes it as
    \ cancelled; a capture filed meanwhile runs once the script is enabled.
    0 0 _sj-runner PSRN-ENABLE 0= 50 _sj-check
    10 _sj-tick
    _sj-lib-held 0= 51 _sj-check
    S" Rings" _sj-file 0= 52 _sj-must
    20 _sj-tick _sj-runs 3 = 53 _sj-check
    -1 0 _sj-runner PSRN-ENABLE 0= 54 _sj-check
    4 _sj-ended 55 _sj-must
    _sj-notes-n 2 = 56 _sj-check
    S" Rings" _sj-noted? 57 _sj-check
    _sj-held 58 _sj-must
    \ Revoked, the watch closes and a capture runs no more.
    0 _DESK-BROKER SBRK-STORE SPERM-NTH SPERM-P.RID _DESK-BROKER SBRK-REVOKE 0= 60 _sj-check
    10 _sj-tick
    _sj-approval SACT-R-REVOKED = SWAP PSRN-A-NEEDED = AND 61 _sj-check
    _sj-lib-held 0= 62 _sj-check
    S" Late" _sj-file 0= 63 _sj-must
    20 _sj-tick _sj-runs 4 = 64 _sj-check
    \ Approved again, the watch follows on from where it was.
    0 _sj-runner PSRN-APPROVE 0= 65 _sj-check
    _DESK-BROKER SBRK-ASKING DROP DUP _sj-ask ! 0<> 66 _sj-must
    _sj-ask @ -1 SBRK-NOW _DESK-BROKER SBRK-ANSWER 0= 67 _sj-check
    5 _sj-ended 68 _sj-must
    S" Late" _sj-noted? 69 _sj-check
    _sj-notes-n 3 = 70 _sj-check
    _sj-held 71 _sj-must ;

\ A capture whose run Desk stops after its read, before any change.
: _sj-cut-early  ( -- )
    S" Cut early" _sj-file 0= 80 _sj-must
    6 _sj-started 81 _sj-must
    200 0 DO
        _sj-last PSST-R.CALLS @ 1 >= IF LEAVE THEN
        1 _sj-tick
    LOOP
    _sj-last PSST-R.CALLS @ 1 = 82 _sj-check
    _sj-last PSST-R.CHANGES @ 0= 83 _sj-check
    _sj-last PSST-R.PHASE @ PSST-STARTED = 84 _sj-check
    85 _sj-shut-down ;

: _sj-cases1  ( -- )
    DESK-RECOVERY? 0= 0 _sj-check
    _sj-approve-cases
    _sj-run-cases
    _sj-hand-cases
    _sj-state-cases
    _sj-cut-early ;

\ ---------------------------------------------------------------------
\  The second run
\ ---------------------------------------------------------------------

: _sj-cases2  ( -- )
    _sj-runner 0<> 101 _sj-must
    _sj-use-resident 102 _sj-must
    _sj-bindings 103 _sj-must
    \ The run Desk stopped before any change ended cancelled as Desk shut
    \ down, and is offered again.
    _sj-runs 6 = 104 _sj-check
    _sj-last PSST-R.OUTCOME @ SACT-O-CANCELLED =
        _sj-last PSST-R.REASON @ SACT-R-SHUTDOWN = AND 105 _sj-check
    2 _sj-row$ S"   #6 cancelled: Desk shut down" STR-STR= 106 _sj-check
    2 _sj-acts PSCV-A-RUN-AGAIN AND 0<> 107 _sj-check
    \ The approval stands, and the watch follows on from its cursor.
    _sj-held 108 _sj-must
    _sj-runs 6 = 109 _sj-check
    PSCV-A-RUN-AGAIN 2 _sj-view PSCV-ACT PSCV-S-OK = 110 _sj-check
    7 _sj-ended 111 _sj-must
    _sj-last PSST-R.OUTCOME @ SACT-O-COMPLETED = 112 _sj-check
    S" Cut early" _sj-noted? 113 _sj-check
    _sj-notes-n 4 = 114 _sj-check
    _sj-held 115 _sj-must
    \ A capture whose run Desk stops once its create has made the note.
    S" Cut late" _sj-file 0= 116 _sj-must
    8 _sj-started 117 _sj-must
    200 0 DO
        _sj-last PSST-R.CHANGES @ 1 >= IF LEAVE THEN
        1 _sj-tick
    LOOP
    _sj-last PSST-R.CHANGES @ 1 = 118 _sj-check
    _sj-last PSST-R.PHASE @ PSST-STARTED = 119 _sj-check
    _sj-notes-n 5 = 120 _sj-check
    121 _sj-shut-down ;

\ ---------------------------------------------------------------------
\  The third run
\ ---------------------------------------------------------------------

: _sj-cases3  ( -- )
    _sj-runner 0<> 201 _sj-must
    _sj-lib 0= 202 _sj-check
    _sj-bindings 210 _sj-must
    \ The run Desk stopped after its change is indeterminate.
    _sj-runs 8 = 203 _sj-check
    _sj-last PSST-R.OUTCOME @ SACT-O-INDETERMINATE =
        _sj-last PSST-R.REASON @ SACT-R-INTERRUPTED = AND 204 _sj-check
    2 _sj-row$ S"   #8 indeterminate: interrupted" STR-STR= 205 _sj-check
    \ No one runs Library's owner: Inbox's binding cannot be used, and the
    \ watch blocks with a notice that says so.
    200 0 DO _sj-watch _PSRW.STATE @ PSRN-W-BLOCKED = IF LEAVE THEN 1 _sj-tick LOOP
    _sj-watch _PSRW.STATE @ PSRN-W-BLOCKED = _sj-watch _PSRW.WHY @ SACT-R-BINDING = AND
        206 _sj-check
    1 _sj-row$ S"   When Inbox reports added: 0 waiting; blocked: a binding or its owner cannot be used"
        STR-STR= 207 _sj-check
    _sj-toast$ S" Binding Inbox cannot be used, so script Capture note does not run."
        STR-STR= 208 _sj-check
    _sj-runs 8 = 209 _sj-check
    \ Library's lens, opened as the launcher opens it, holds the store and
    \ answers Library's operations itself: the binding can be used again,
    \ the watch is sent again from its cursor, and the lens holds its wait
    \ and answers it once a capture is filed.  Desk then stops with the
    \ wait held, which the lens completes as cancelled as it closes.
    _sj-library DESK-TRY-LAUNCH NIP 0= 211 _sj-must
    _sj-use-lens 212 _sj-must
    _sj-held 213 _sj-must
    _sj-lib-held 1 = 214 _sj-check
    S" Lens" _sj-file 0= 215 _sj-must
    9 _sj-ended 216 _sj-must
    _sj-last PSST-R.OUTCOME @ SACT-O-COMPLETED = 217 _sj-check
    S" Lens" _sj-noted? 218 _sj-check
    _sj-notes-n 6 = 219 _sj-check
    _sj-held 220 _sj-must ;

VARIABLE _sj-session
: _sj-driver  ( -- )
    0 _sj-rtv ! 0 _sj-workv !
    _sj-desk @ DESK-INIT-CB
    _sj-session @ CASE
        1 OF _sj-cases1 ENDOF
        2 OF _sj-cases2 ENDOF
        3 OF _sj-cases3 ENDOF
    ENDCASE ;
: _sj-desk-init  ( desk-instance -- )
    _sj-desk !
    ['] _sj-driver CATCH ?DUP IF
        1 _sj-fails +! ." SCRIPT JOURNEY DRIVER THROW " . CR
    THEN
    ASHELL-QUIT ;

_DESK-FILL-DESC
' _sj-desk-init DESK-DESC APP.INIT-XT !

\ The machine's trust, composed before the baseline as a boot composition
\ composes it.
: _sj-machine-trust  ( -- )
    PLACES-DEFAULT DUP 0= ABORT" SCRIPT JOURNEY FAIL no places"
    PLSET-ORIGIN DUP 0= ABORT" SCRIPT JOURNEY FAIL no origin"
    WEB-ROOTS-REGISTER MTRUST-S-OK <> ABORT" SCRIPT JOURNEY FAIL root set"
    MTRUST-FREEZE MTRUST-S-OK <> ABORT" SCRIPT JOURNEY FAIL machine trust" ;
_sj-machine-trust

\ Runs Desk as run N, and checks that its teardown gave back the stack
\ depth, heap and extended memory it found, but for the cache's new pages.
VARIABLE _sj-depth  VARIABLE _sj-heap  VARIABLE _sj-xmem  VARIABLE _sj-cache
VARIABLE _sj-page
_sj-page-cost _sj-page !
: _sj-shell-run  ( -- ) DESK-DESC ASHELL-RUN ;
: _sj-desk-run  ( n -- )
    DUP _sj-session !
    DEPTH _sj-depth ! HEAP-FREE-BYTES _sj-heap !
    _sj-cache-bytes _sj-cache ! _sj-xmem-available _sj-xmem !
    ['] _sj-shell-run CATCH ?DUP IF
        1 _sj-fails +! ." SCRIPT JOURNEY SHELL THROW " . CR
    THEN
    \ The development script keeps its last answer until its next step.
    _SCN-OUT CV-FREE
    DEPTH _sj-depth @ = OVER 1000 * 1+ _sj-check
    HEAP-FREE-BYTES DUP _sj-heap @ <> IF
        ." SCRIPT JOURNEY HEAP " DUP . ." expected " _sj-heap @ . CR
    THEN
    _sj-heap @ = OVER 1000 * 2 + _sj-check
    _sj-cache-bytes _sj-cache @ - 4096 / _sj-page @ * _sj-xmem @ SWAP - _sj-xmem !
    _sj-xmem-available DUP _sj-xmem @ <> IF
        ." SCRIPT JOURNEY XMEM " DUP . ." expected " _sj-xmem @ . CR
    THEN
    _sj-xmem @ = SWAP 1000 * 3 + _sj-check ;

\ An update of the Practice in the guest, from description A U.
: _sj-update  ( a u n -- )
    >R PLACES-DEFAULT PRACTICE-REENROLL DUP PENROLL-S-OK = R> _sj-check
    DUP PENROLL-S-OK <> IF PENROLL-REPORT ELSE DROP THEN ;
'''

RUNS = r'''
1 _sj-desk-run
2 _sj-desk-run
_sj-unrun _sj-unrun-u 300 _sj-update
3 _sj-desk-run
_sj-measure.

_sj-fails @ 0= IF
    ." SCRIPT JOURNEY PASS " _sj-checks @ .
ELSE
    ." SCRIPT JOURNEY FAIL " _sj-fails @ .
THEN CR
'''


def test_a_practice_script_over_library_in_a_linked_desk(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    autoexec = AUTOEXEC + _forth_byte_buffer("_sj-unrun", UNRUN) + "\n" + RUNS
    monkeypatch.setattr(harness, "OUTPUT_ROOT", tmp_path)
    monkeypatch.setitem(harness.PROFILES, PROFILE, harness.Profile(
        # The runner and the capture-note script, whose module the
        # enrollment boot loads so the Practice's script names a registered
        # code id; Library and its realize module, which realizes Inbox and
        # Notes at enrollment and again at the update; and the Practice's
        # guest reader, which updates the Practice between runs.
        roots=("tui/applets/desk/desk.f", "runtime/scripts/resident.f",
               "scripts/devtools/capture-note.f", "runtime/practice-enroll.f",
               "tui/applets/library/library.f", "tui/applets/library/realize.f"),
        # Library's lens loads its UIDL as it opens.
        resources=("tui/applets/library/library.uidl",),
        autoexec=autoexec,
        practice=PRACTICE,
        ready_markers=("SCRIPT JOURNEY PASS",),
        stable_markers=("SCRIPT JOURNEY PASS",),
        failure_markers=(
            "SCRIPT JOURNEY FAIL",
            "SCRIPT JOURNEY ASSERT",
            "SCRIPT JOURNEY DRIVER THROW",
            "SCRIPT JOURNEY SHELL THROW",
            # The heap's own refusal of a free, which ends at the prompt.
            "XMEM-FREE:",
        ),
        linked=True,
        include_large_sample=False,
        total_sectors=16384,
    ))
    image = harness.build_image(PROFILE, tmp_path / "desk-script-journey.img")
    assert harness.smoke(
        PROFILE,
        image,
        cols=COLS,
        rows=ROWS,
        max_steps=MAX_STEPS,
        timeout=TIMEOUT,
    )
