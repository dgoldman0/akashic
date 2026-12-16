#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The runner of a Practice's scripts in a linked Desk on the emulator.

A Practice names the runner's resident, its place in scheduled work and
the view of its scripts, binds Daybook's document as inbox (realized at
enrollment) and the folders notes and away, and declares one script,
scripted, the development script that asks for the calls the change
starting its run lists.  A test owner, an entry lens, answers three
operations: test.feed.changes, a change feed over inbox that follows the
change-feed contract (interop/change-feed.f), with schemas built from the
contract's fields, and holds a request open until a change commits;
test.feed.note, a change narrowed to notes, which counts the notes it
makes and answers a repeated invocation as a replay with no effect; and
test.feed.count, which it holds while asked to, as an owner holds an
observation it answers later.

As Desk runs, the runner asks for the script's approval, which the person
refuses and then grants when the runner asks again.  Its trigger's watch
asks the feed where it ends, then holds a wait.  Each change the test
owner commits becomes a waiting run, recorded before the broker sees it,
and runs to its end through the broker: a note made, its notice said; a
call outside its scope refused at the grant and read by the script; a run
out of its changes; a step that traps; an answer outside the contract; an
operation the script does not hold.  Run again repeats a run's call,
which the owner answers as a replay; Run now runs by hand; a change made
while the script is disabled runs once it is enabled; more changes than
the backlog hold the trigger until the person skips to now; revoking
the permission closes the watch, and the scripts screen, opened through
Desk, asks for the approval again; a run whose call its owner holds
stops when the person asks; a call naming an operand its scope fills is
refused by the scope, and the script, told so, stops; Desk's shutdown
cutting off a run that made a change leaves it indeterminate; and an
answer outside the change-feed contract, from an owner that states no
answer schema, blocks the watch with no run recorded, and the notice says
the script stopped following the inbox.  The scripts screen's view shows each script,
trigger and run in its own words with the actions each offers, and opens
a run to its calls; Desk's status field reads [Practice: script] while the
script waits for approval.  Desk's teardown returns the stack, heap and
extended memory it found, but for the pages the boot volume's cache
keeps.
"""

from __future__ import annotations

from pathlib import Path
import sys

import pytest

LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402

PROFILE = "desk-script-runner"
COLS, ROWS = 100, 32
MAX_STEPS = 4_000_000_000
TIMEOUT = 600.0

PRACTICE = b"""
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

[[practice.binding]]
name = "inbox"
label = "Inbox"
owner = "org.akashic.daybook"
component = "org.akashic.daybook"

[[practice.binding]]
name = "notes"
label = "Notes"
volume = "boot"
folder = "/notes"
access = "writable"

[[practice.binding]]
name = "away"
label = "Away"
volume = "boot"
folder = "/away"
access = "writable"

[[practice.entry]]
component = "test.scripts.owner"

[[practice.operation]]
component = "test.scripts.owner"
operation = "test.feed.changes"
effects = ["observe"]
scripts = ["scripted"]

[[practice.operation.scope]]
key = "source"
bindings = ["inbox"]

[[practice.operation]]
component = "test.scripts.owner"
operation = "test.feed.note"
effects = ["mutate", "persist"]
scripts = ["scripted"]

[[practice.operation.scope]]
key = "place"
bindings = ["notes"]

[[practice.operation]]
component = "test.scripts.owner"
operation = "test.feed.count"
effects = ["observe"]
scripts = ["scripted"]
scope = "any"

[[practice.script]]
name = "scripted"
label = "Scripted"
engine = "native"
code = "org.akashic.script.devtools.scripted"
steps = 5
calls = 4
changes = 2
time-ms = 60000
disclosure = 4096
backlog = 3
run-now = true

[[practice.script.trigger]]
feed = "test.feed.changes"
component = "test.scripts.owner"
binding = "inbox"
kinds = ["added"]
"""

AUTOEXEC = r'''\ autoexec.f - The runner of a Practice's scripts, headless
ENTER-USERLAND
REQUIRE tui/applets/desk/desk.f
REQUIRE runtime/scripts/resident.f
REQUIRE scripts/devtools/scripted.f
." SR-REQUIRE" CR

VARIABLE _rt-fails
VARIABLE _rt-checks
VARIABLE _rt-diag-xt   \ says how the runner stands, once it is there
\ Count a check; report its number, and how the runner stands, when FLAG
\ is false.
: _rt-check  ( flag n -- )
    1 _rt-checks +!
    SWAP IF DROP EXIT THEN
    1 _rt-fails +! ." SCRIPT RUNNER ASSERT " . CR
    _rt-diag-xt @ ?DUP IF EXECUTE THEN ;
\ The same for a check the cases after it need: they stop when it fails.
: _rt-must  ( flag n -- ) OVER >R _rt-check R> 0= IF 7000 THROW THEN ;

\ Extended memory free: the unclaimed tail and every block on the free list.
VARIABLE _rt-xfree
VARIABLE _rt-xwalk
: _rt-xmem-available  ( -- u )
    0 _rt-xfree ! 0 _rt-xwalk ! XMEM-FL @
    BEGIN DUP _rt-xwalk @ 4096 < AND WHILE
        DUP @ _rt-xfree +! 8 + @
        1 _rt-xwalk +!
    REPEAT
    0= 999 _rt-check
    XMEM-FREE _rt-xfree @ + ;
: _rt-cache-bytes  ( -- u ) PLACES-DEFAULT PLSET-HOME PLACE-VFS V.CACHE-BYTES @ ;
: _rt-page-cost  ( -- u )
    _rt-xmem-available 4096 ALLOCATE THROW _rt-xmem-available ROT SWAP - SWAP FREE ;

\ ---------------------------------------------------------------------
\  The test owner, test.scripts.owner, an entry lens
\ ---------------------------------------------------------------------

\ Its changes, a map each, as the change-feed contract has a change:
\ { kind, at, resource, domain_revision, plan, note }; at is the change's
\ place, from 1, which is also the revision of the inbox the change
\ concerns, and each answer names the inbox its request follows.
24 CONSTANT _to-max
CREATE _to-chg _to-max CV-SIZE * ALLOT  _to-chg _to-max CV-SIZE * 0 FILL
VARIABLE _to-n
: _to-chg@  ( i -- cv ) CV-SIZE * _to-chg + ;
\ The notes it made, and the invocations it answered.
VARIABLE _to-notes
CREATE _to-seen 32 32 * ALLOT  VARIABLE _to-seen-n
\ The request it holds, the cursor and limit it holds it for, its instance.
VARIABLE _to-held  VARIABLE _to-held-after  VARIABLE _to-held-limit
VARIABLE _to-inst
VARIABLE _to-hold-count  VARIABLE _to-count-held

\ The feed's answer to request RQ after AFTER for at most LIMIT changes,
\ into its result: { changes, next, end, gap }, each change naming the
\ inbox the request follows as the resource it concerns.
\ With _to-bad set, its changes name no resource, outside the contract.
VARIABLE _to-rq
VARIABLE _to-bad
: _to-answer  ( after limit request -- )
    _to-rq !
    _to-n @ 2 PICK - 0 MAX MIN                       ( after k )
    _to-rq @ CBR.RESULT CV-FREE 4 _to-rq @ CBR.RESULT CV-MAP! DROP
    CFEED-CHANGES$ 0 _to-rq @ CBR.RESULT CV-MAP-SLOT! DROP    ( after k list )
    OVER OVER CV-LIST! DROP
    OVER 0 ?DO
        2 PICK I + _to-chg@ I 2 PICK CV-LIST-NTH TUCK CV-COPY DROP   ( after k list c )
        _to-bad @ IF
            DROP
        ELSE
            S" source" _to-rq @ CBR.ARGS CV-MAP-FIND SWAP
            XVER-RESOURCE$ ROT CV-MAP-FIND CV-COPY DROP
        THEN
    LOOP
    DROP                                             ( after k )
    CFEED-NEXT$ 1 _to-rq @ CBR.RESULT CV-MAP-SLOT! DROP >R + R> CV-INT!
    CFEED-END$ 2 _to-rq @ CBR.RESULT CV-MAP-SLOT! DROP _to-n @ SWAP CV-INT!
    CFEED-GAP$ 3 _to-rq @ CBR.RESULT CV-MAP-SLOT! DROP 0 SWAP CV-BOOL! ;

\ test.feed.changes: the changes after the request's cursor, as many as
\ its limit; with none and wait true, the request is held until one comes.
: _to-changes  ( request instance -- status )
    _to-inst !
    DUP CBR.ARGS CFEED-REQUEST >R >R
    DUP IF DUP CV-TYPE@ CV-T-INT = IF CV-DATA@ ELSE DROP 0 THEN THEN
    R> R>                                        ( request after limit wait )
    OVER 0= IF DROP ROT _to-answer CBUS-S-OK EXIT THEN
    2 PICK _to-n @ < IF DROP ROT _to-answer CBUS-S-OK EXIT THEN
    IF
        _to-held-limit ! _to-held-after ! _to-held ! CBUS-S-ACCEPTED EXIT
    THEN
    ROT _to-answer CBUS-S-OK ;

\ Completes the request held, when a change after its cursor has come.
: _to-wake  ( -- )
    _to-held @ ?DUP 0= IF EXIT THEN
    _to-held-after @ _to-n @ < 0= IF DROP EXIT THEN
    0 _to-held !
    _to-held-after @ _to-held-limit @ 2 PICK _to-answer
    CBUS-S-OK SWAP _to-inst @ CBUS-COMPLETE-DEFERRED DROP ;

\ Completes the feed request held as cancelled, and the count held.
: _to-give-up  ( instance -- )
    _to-held @ ?DUP 0= IF DROP EXIT THEN
    0 _to-held ! CBUS-S-CANCELLED SWAP ROT CBUS-COMPLETE-DEFERRED DROP ;
: _to-give-up-count  ( instance -- )
    _to-count-held @ ?DUP 0= IF DROP EXIT THEN
    0 _to-count-held ! CBUS-S-CANCELLED SWAP ROT CBUS-COMPLETE-DEFERRED DROP ;
\ The lens's tick: a request held whose asker gave it up completes as
\ cancelled; the lens gives up both as it closes.
: _to-tick  ( instance -- )
    _to-count-held @ DUP IF CBR-CANCEL-REQUESTED? THEN IF DUP _to-give-up-count THEN
    _to-held @ DUP IF CBR-CANCEL-REQUESTED? THEN IF _to-give-up ELSE DROP THEN ;
: _to-shutdown  ( instance -- ) DUP _to-give-up-count _to-give-up ;

\ Whether the request's invocation was answered before; the owner
\ remembers it when not.
: _to-seen?  ( request -- flag )
    CBR.INVOCATION-ID
    _to-seen-n @ 0 ?DO
        DUP I 32 * _to-seen + RID= IF DROP -1 UNLOOP EXIT THEN
    LOOP
    _to-seen-n @ 32 * _to-seen + 32 MOVE 1 _to-seen-n +! 0 ;

: _to-count!  ( request -- )
    DUP CBR.RESULT CV-FREE 1 OVER CBR.RESULT CV-MAP! DROP
    S" count" 0 3 ROLL CBR.RESULT CV-MAP-SLOT! DROP _to-notes @ SWAP CV-INT! ;

\ test.feed.note: one more note, or a replay with no effect.
: _to-note  ( request instance -- status )
    DROP DUP _to-seen? IF _to-count! CBUS-S-NO-EFFECT EXIT THEN
    1 _to-notes +! _to-count! CBUS-S-OK ;

\ test.feed.count: how many notes there are; held while _to-hold-count
\ says so, as an owner holds an observation it answers later.
: _to-count  ( request instance -- status )
    DROP _to-hold-count @ IF _to-count-held ! CBUS-S-ACCEPTED EXIT THEN
    _to-count! CBUS-S-OK ;

\ The owner's schemas, built as the change-feed contract has an owner
\ build them: the feed's input, { after, limit, wait, source }, its
\ source the resource the scope fills; its answer, whose changes carry
\ the contract's keys and the owner's plan and note; and the note's
\ input, { text, place }.
CREATE _ts-res CS-SIZE ALLOT  CREATE _ts-any CS-SIZE ALLOT
CREATE _ts-str CS-SIZE ALLOT
CREATE _ts-feed CS-SIZE ALLOT  CREATE _ts-feed-f CS-FIELD-SIZE 4 * ALLOT
CREATE _ts-chg CS-SIZE ALLOT  CREATE _ts-chg-f CS-FIELD-SIZE 6 * ALLOT
CREATE _ts-ans CS-SIZE ALLOT  CREATE _ts-ans-l CS-SIZE ALLOT
CREATE _ts-ans-f CS-FIELD-SIZE CFEED-ANSWER-N * ALLOT
CREATE _ts-note CS-SIZE ALLOT  CREATE _ts-note-f CS-FIELD-SIZE 2 * ALLOT
: _ts-field  ( key-a key-u schema required? field -- )
    >R R@ CS-FIELD-SIZE 0 FILL IF CSF-F-REQUIRED R@ CSF.FLAGS ! THEN
    R@ CSF.SCHEMA ! R@ CSF.KEY-U ! R> CSF.KEY-A ! ;
: _ts-map  ( fields n schema -- )
    >R R@ CS-INIT CV-T-MAP R@ CS-ALLOW! DUP R@ CS-MAX-LEN!
    R@ CS.FIELD-N ! R> CS.FIELDS ! ;
: _ts-schemas  ( -- )
    _ts-res CS-INIT CV-T-RESOURCE _ts-res CS-ALLOW! IRES-VFS-URI-MAX _ts-res CS-MAX-LEN!
    _ts-any CS-INIT CS-VALID-TYPE-MASK _ts-any CS-ALLOW-MASK!
    _ts-str CS-INIT CV-T-STRING _ts-str CS-ALLOW! 256 _ts-str CS-MAX-LEN!
    _ts-feed-f CFEED-INPUT-FIELDS
    S" source" _ts-res -1 _ts-feed-f CS-FIELD-SIZE 3 * + _ts-field
    _ts-feed-f 4 _ts-feed _ts-map
    _ts-chg-f CFEED-CHANGE-FIELDS
    S" plan" _ts-any -1 _ts-chg-f CS-FIELD-SIZE 4 * + _ts-field
    S" note" _ts-str -1 _ts-chg-f CS-FIELD-SIZE 5 * + _ts-field
    _ts-chg-f 6 _ts-chg _ts-map
    _ts-chg CV-MAX-CONTAINER-LEN _ts-ans-f _ts-ans-l _ts-ans CFEED-ANSWER-SCHEMA
    S" text" _ts-str -1 _ts-note-f _ts-field
    S" place" _ts-str -1 _ts-note-f CS-FIELD-SIZE + _ts-field
    _ts-note-f 2 _ts-note _ts-map ;
_ts-schemas

CREATE _to-caps CAP-DESC 3 * ALLOT
: _to-cap  ( i -- cap ) CAP-DESC * _to-caps + ;
: _to-cap!  ( title-a title-u id-a id-u schema effects bound xt i -- )
    _to-cap DUP CAP-DESC-INIT >R R@ CAP.HANDLER-XT ! R@ CAP.MAX-RESULT ! R@ CAP.EFFECTS !
    R@ CAP.IN-SCHEMA ! R@ CAP.ID-U ! R@ CAP.ID-A ! R@ CAP.TITLE-U ! R@ CAP.TITLE-A !
    CAP-K-RESOURCE R> CAP.KIND ! ;
CREATE _to-comp COMP-DESC ALLOT  CREATE _to-app APP-DESC ALLOT
: _to-init  ( instance -- ) DROP ;
: _to-owner  ( -- )
    S" Follows the inbox." S" test.feed.changes" _ts-feed CAP-E-OBSERVE CAP-RESULT-ANY
        ['] _to-changes 0 _to-cap!
    _ts-ans 0 _to-cap CAP.OUT-SCHEMA !
    S" Makes a note." S" test.feed.note" _ts-note CAP-E-MUTATE CAP-E-PERSIST OR 64
        ['] _to-note 1 _to-cap!
    S" Counts the notes." S" test.feed.count" 0 CAP-E-OBSERVE 64 ['] _to-count 2 _to-cap!
    _to-comp COMP-DESC-INIT
    S" test.scripts.owner" _to-comp COMP.ID-U ! _to-comp COMP.ID-A !
    0 _to-cap _to-comp COMP.CAPS-A ! 3 _to-comp COMP.CAPS-N !
    _to-app APP-DESC-INIT _to-comp _to-app APP.COMP-DESC !
    ['] _to-init _to-app APP.INIT-XT ! ['] _to-tick _to-app APP.TICK-XT !
    APP-F-TICK-WHEN-CLEAN _to-app APP.FLAGS !
    ['] _to-shutdown _to-app APP.SHUTDOWN-XT !
    S" <uidl><region><label id=owner text=O/></region></uidl>"
        _to-app APP.UIDL-U ! _to-app APP.UIDL-A ! ;
_to-owner
_to-app ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN
PSCRIPTS-COMPONENT DESK-QUEUE-COMPONENT

\ ---------------------------------------------------------------------
\  Changes the test owner commits
\ ---------------------------------------------------------------------

VARIABLE _tb-c      \ the change being built
VARIABLE _tb-plan   \ its plan
VARIABLE _tb-i      \ the plan's next entry
VARIABLE _tb-e
VARIABLE _tb-ta  VARIABLE _tb-tu  VARIABLE _tb-pa  VARIABLE _tb-pu  VARIABLE _tb-stop

\ Begins a change of N plan entries with NOTE.  The resource it concerns
\ is the inbox an answer names.
: _tb-begin  ( n note-a note-u -- )
    _to-n @ _to-chg@ DUP _tb-c ! DUP CV-FREE 6 SWAP CV-MAP! DROP
    S" note" 5 _tb-c @ CV-MAP-SLOT! DROP CV-STRING! DROP
    CFEED-KIND$ 0 _tb-c @ CV-MAP-SLOT! DROP >R S" added" R> CV-STRING! DROP
    CFEED-AT$ 1 _tb-c @ CV-MAP-SLOT! DROP _to-n @ 1+ SWAP CV-INT!
    XVER-RESOURCE$ 2 _tb-c @ CV-MAP-SLOT! DROP CV-NULL!
    XVER-REVISION$ 3 _tb-c @ CV-MAP-SLOT! DROP _to-n @ 1+ SWAP CV-INT!
    S" plan" 4 _tb-c @ CV-MAP-SLOT! DROP DUP _tb-plan ! CV-LIST! DROP
    0 _tb-i ! ;
: _tb-entry  ( -- cv ) _tb-i @ _tb-plan @ CV-LIST-NTH 1 _tb-i +! ;
\ A plan entry that notes TEXT at PLACE; with STOP? true the run stops
\ once the call is refused.
: _tb-note  ( text-a text-u place-a place-u stop? -- )
    _tb-stop ! _tb-pu ! _tb-pa ! _tb-tu ! _tb-ta !
    _tb-entry _tb-e !
    _tb-stop @ IF 3 ELSE 2 THEN _tb-e @ CV-MAP! DROP
    S" operation" 0 _tb-e @ CV-MAP-SLOT! DROP 1 SWAP CV-INT!
    S" input" 1 _tb-e @ CV-MAP-SLOT! DROP
    2 OVER CV-MAP! DROP
    S" text" 0 3 PICK CV-MAP-SLOT! DROP _tb-ta @ _tb-tu @ ROT CV-STRING! DROP
    S" place" 1 3 ROLL CV-MAP-SLOT! DROP _tb-pa @ _tb-pu @ ROT CV-STRING! DROP
    _tb-stop @ IF S" stop" 2 _tb-e @ CV-MAP-SLOT! DROP -1 SWAP CV-BOOL! THEN ;
\ A plan entry that asks for the feed, naming the source its scope
\ fills; the run stops once the call is refused.
: _tb-source  ( -- )
    _tb-entry _tb-e !
    3 _tb-e @ CV-MAP! DROP
    S" operation" 0 _tb-e @ CV-MAP-SLOT! DROP 0 SWAP CV-INT!
    S" input" 1 _tb-e @ CV-MAP-SLOT! DROP 1 OVER CV-MAP! DROP
    S" source" 0 3 ROLL CV-MAP-SLOT! DROP >R S" elsewhere" R> CV-STRING! DROP
    S" stop" 2 _tb-e @ CV-MAP-SLOT! DROP -1 SWAP CV-BOOL! ;
\ A plan entry { KEY: true }.
: _tb-flag  ( key-a key-u -- )
    _tb-entry DUP >R 1 SWAP CV-MAP! DROP 0 R> CV-MAP-SLOT! DROP -1 SWAP CV-BOOL! ;
\ A plan entry that asks for operation OP with no input.
: _tb-op  ( op -- )
    _tb-entry DUP >R 1 SWAP CV-MAP! DROP S" operation" 0 R> CV-MAP-SLOT! DROP CV-INT! ;
\ Commits the change: a request held wakes.
: _tb-end  ( -- ) 1 _to-n +! _to-wake ;

\ ---------------------------------------------------------------------
\  Driving Desk
\ ---------------------------------------------------------------------

VARIABLE _rt-desk
: _rt-tick  ( n -- ) 0 ?DO _rt-desk @ DESK-TICK-CB LOOP ;

\ The runner, the resident's state.
: _rt-runner  ( -- runner | 0 )
    _DESK-RESIDENT-COUNT 0 ?DO
        I _DESK-RESIDENT DUP _DRS-RECORD + @ PSCRIPTS-RESIDENT = IF
            _DRS-STATE + @ UNLOOP EXIT
        THEN
        DROP
    LOOP
    0 ;
: _rt-store  ( -- store ) _rt-runner PSRN-STORE ;
: _rt-runs  ( -- n ) _rt-store PSST-RUN-COUNT@ ;
: _rt-last  ( -- run ) _rt-runs 1- _rt-store PSST-RUN-NTH ;
\ Ticks until run count N has its last run ended, at most 400 ticks.
: _rt-ended  ( n -- flag )
    400 0 DO
        _rt-runs OVER >= IF _rt-last PSST-R.PHASE @ PSST-ENDED = IF DROP -1 UNLOOP EXIT THEN THEN
        1 _rt-tick
    LOOP
    DROP 0 ;
\ Ticks until the owner holds a request, at most 200 ticks.
: _rt-held  ( -- flag )
    200 0 DO _to-held @ IF -1 UNLOOP EXIT THEN 1 _rt-tick LOOP 0 ;
\ Ticks until the owner holds a count, at most 200 ticks.
: _rt-count-held  ( -- flag )
    200 0 DO _to-count-held @ IF -1 UNLOOP EXIT THEN 1 _rt-tick LOOP 0 ;
: _rt-toast$  ( -- a u ) _ASHELL-TOAST-MSG 2@ ;
: _rt-approval  ( -- approval why ) 0 _rt-runner PSRN-APPROVAL ;
\ Call 0 of the last run's log: operation, status and flags.
: _rt-log0  ( -- op status flags ) 0 _rt-last PSST-LOG@ ;
\ The value of Desk's status field, as Desk would paint it now.
: _rt-status$  ( -- a u ) _DESK-STATUS-VALUE _DSF-VA @ _DSF-VU @ ;
\ The scripts screen's view, its row I's text and its row I's actions.
: _rt-view  ( -- view ) _DESK-SCRIPTS-VIEW ;
: _rt-row$  ( i -- a u ) _rt-view PSCV-ROW ;
: _rt-acts  ( i -- mask ) _rt-view PSCV-ACTIONS ;
\ The open screen's state.
: _rt-screen  ( -- s ) _DESK-SCREEN-SLOT _SL-INST @ CINST-STATE ;
: _rt-said$  ( -- a u ) _rt-screen DUP _SCRS.STATUS-A @ SWAP _SCRS.STATUS-U @ ;

\ How the runner stands: the script's approval and why, the services it
\ holds, its store, its watch, its last run, the owner's feed and notes,
\ the Contexts lent and the last notice.
: _rt-diag  ( -- )
    _rt-runner 0= IF ." SCRIPT RUNNER STATE no runner" CR EXIT THEN
    ." SCRIPT RUNNER STATE approval " _rt-approval SWAP . .
    ." policy " _rt-runner _PSRN.POLICY @ 0<> . ." client " _rt-runner _PSRN.CLIENT @ 0<> .
    ." handled " _rt-runner _PSRN.HANDLED @ .
    ." store " _rt-store PSST-STATE@ . _rt-store PSST-REASON@ .
    ." watch " _rt-runner _PSRN-WCOUNT DUP . IF 0 _rt-runner _PSRN-WNTH _PSRW.STATE @ . THEN
    ." phase " _rt-runner _PSRN.R-PHASE @ .
    ." runs " _rt-runs DUP . IF
        ." last " _rt-last PSST-R.PHASE @ . _rt-last PSST-R.OUTCOME @ .
        _rt-last PSST-R.REASON @ . _rt-last PSST-R.STEPS @ . _rt-last PSST-R.CALLS @ .
        _rt-last PSST-R.CHANGES @ . _rt-last PSST-LOG-N .
        _rt-last PSST-LOG-N IF ." log0 " _rt-log0 . . . THEN
    THEN
    ." held " _to-held @ 0<> . _to-held-after @ . ." n " _to-n @ . ." notes " _to-notes @ .
    ." lent " _DESK-BROKER SBRK-LENT . CR
    ." SCRIPT RUNNER TOAST " _rt-toast$ TYPE CR ;
' _rt-diag _rt-diag-xt !

\ ---------------------------------------------------------------------
\  The cases
\ ---------------------------------------------------------------------

VARIABLE _rt-ask
: _rt-approve-cases  ( -- )
    _rt-runner 0<> 1 _rt-must
    _DESK-RESIDENTS-SHORT @ 0= 2 _rt-check
    5 _rt-tick
    _DESK-BROKER SBRK-ASKING SWAP DUP _rt-ask ! 0<> 3 _rt-must
    DUP SDSP-TITLE$ S" Scripted" STR-STR= 4 _rt-check
    SDSP-TRIGGER$ S" When Inbox reports added; by hand" STR-STR= 5 _rt-check
    _rt-toast$ S" 1 script waits for your approval" STR-STR= 6 _rt-check
    _rt-approval DROP PSRN-A-ASKING = 7 _rt-check
    _rt-status$ S" script" STR-STR= 17 _rt-check
    \ Refused, the script waits; asked again, it is granted.
    _rt-ask @ 0 SBRK-NOW _DESK-BROKER SBRK-ANSWER 0= 8 _rt-check
    3 _rt-tick
    _rt-approval PSRN-R-REFUSED = SWAP PSRN-A-NEEDED = AND 9 _rt-check
    0 _rt-runner PSRN-APPROVE 0= 10 _rt-check
    _DESK-BROKER SBRK-ASKING DROP DUP _rt-ask ! 0<> 11 _rt-must
    _rt-ask @ -1 SBRK-NOW _DESK-BROKER SBRK-ANSWER 0= 12 _rt-check
    \ The watch asks where the feed ends, then holds a wait.
    _rt-held 13 _rt-must
    _rt-approval DROP PSRN-A-APPROVED = 14 _rt-check
    _rt-status$ S" script" STR-STR= 0= 18 _rt-check
    _to-held-after @ 0= 15 _rt-check
    _DESK-BROKER SBRK-LENT 1 = 16 _rt-check ;

: _rt-run-cases  ( -- )
    \ A change that makes a note: the run completes, with its notice.
    1 S" Noted a" _tb-begin S" a" S" vfs://notes/a" 0 _tb-note _tb-end
    1 _rt-ended 20 _rt-must
    _to-notes @ 1 = 21 _rt-check
    _rt-last PSST-R.OUTCOME @ SACT-O-COMPLETED = 22 _rt-check
    _rt-last PSST-R.CHANGES @ 1 = 23 _rt-check
    _rt-log0 PSST-LF-CHANGE = SWAP CBUS-S-OK = AND SWAP 1 = AND 24 _rt-check
    _rt-toast$ S" Scripted: Noted a" STR-STR= 25 _rt-check
    _rt-last PSST-R.NOTE BSLOT$ S" Noted a" STR-STR= 26 _rt-check
    _rt-last PSST-R.KIND @ SDSP-K-ON-TIME = 27 _rt-check
    _rt-held 28 _rt-must
    _DESK-BROKER SBRK-LENT 1 = 29 _rt-check
    \ A note outside its scope: the grant refuses it, and the script,
    \ told so, stops.
    1 S" Stopped" _tb-begin S" b" S" vfs://away/b" -1 _tb-note _tb-end
    2 _rt-ended 30 _rt-must
    _to-notes @ 1 = 31 _rt-check
    _rt-last PSST-R.OUTCOME @ SACT-O-COMPLETED = 32 _rt-check
    _rt-log0 DROP CBUS-S-DENIED = SWAP 1 = AND 33 _rt-check
    _rt-last PSST-R.CHANGES @ 0= 34 _rt-check
    \ Three notes, when the script may make two: it runs out.
    3 S" Three" _tb-begin S" c1" S" vfs://notes/c1" 0 _tb-note
    S" c2" S" vfs://notes/c2" 0 _tb-note S" c3" S" vfs://notes/c3" 0 _tb-note _tb-end
    3 _rt-ended 35 _rt-must
    _to-notes @ 3 = 36 _rt-check
    _rt-last PSST-R.OUTCOME @ SACT-O-EXPIRED = _rt-last PSST-R.REASON @ SACT-R-CHANGES = AND
        37 _rt-check
    _rt-toast$ S" Scripted stopped: ran out: out of changes" STR-STR= 38 _rt-check
    \ A step that traps.
    1 S" Trap" _tb-begin S" trap" _tb-flag _tb-end
    4 _rt-ended 40 _rt-must
    _rt-last PSST-R.OUTCOME @ SACT-O-FAILED = _rt-last PSST-R.REASON @ SACT-R-TRAPPED = AND
        41 _rt-check
    \ An answer outside the contract.
    1 S" Invalid" _tb-begin S" invalid" _tb-flag _tb-end
    5 _rt-ended 42 _rt-must
    _rt-last PSST-R.REASON @ SACT-R-STEP-INVALID = 43 _rt-check
    \ An operation it does not hold.
    1 S" Unheld" _tb-begin 7 _tb-op _tb-end
    6 _rt-ended 44 _rt-must
    _rt-last PSST-R.REASON @ SACT-R-STEP-INVALID = 45 _rt-check
    _rt-last PSST-R.CALLS @ 0= 46 _rt-check
    _DESK-BROKER SBRK-LENT 1 = 47 _rt-check ;

\ What the scripts screen's view shows after the runs, and a run opened.
VARIABLE _rt-rev
: _rt-view-cases  ( -- )
    _rt-view 0<> 110 _rt-must
    _rt-view PSCV-ROWS 8 = 111 _rt-check
    0 _rt-row$ S" Scripted: approved" STR-STR= 112 _rt-check
    1 _rt-row$ S"   When Inbox reports added: 0 waiting" STR-STR= 113 _rt-check
    2 _rt-row$ S"   #6 failed: its step answered an invalid value" STR-STR= 114 _rt-check
    7 _rt-row$ S"   #1 completed - Noted a" STR-STR= 115 _rt-check
    0 _rt-acts PSCV-A-DISABLE PSCV-A-RUN-NOW OR = 116 _rt-check
    1 _rt-acts 0= 117 _rt-check
    2 _rt-acts PSCV-A-OPEN PSCV-A-RUN-AGAIN OR = 118 _rt-check
    7 _rt-acts PSCV-A-OPEN = 119 _rt-check
    _rt-view PSCV-ATTENTION? 0= 120 _rt-check
    \ Run #1 opened shows its call, and Back returns to the list.
    _rt-view PSCV-REVISION _rt-rev !
    PSCV-A-OPEN 7 _rt-view PSCV-ACT PSCV-S-OK = 121 _rt-check
    _rt-view PSCV-REVISION _rt-rev @ <> 122 _rt-check
    _rt-view PSCV-ROWS 2 = 123 _rt-check
    0 _rt-row$ S" Run #1: completed - Noted a" STR-STR= 124 _rt-check
    1 _rt-row$ S"   1. test.feed.note within Notes: ok, a change" STR-STR= 125 _rt-check
    0 _rt-acts PSCV-A-BACK = 126 _rt-check
    PSCV-A-RUN-AGAIN 0 _rt-view PSCV-ACT PSCV-S-NOT-NOW = 127 _rt-check
    PSCV-A-BACK 1 _rt-view PSCV-ACT PSCV-S-OK = 128 _rt-check
    _rt-view PSCV-ROWS 8 = 129 _rt-check ;

: _rt-hand-cases  ( -- )
    \ The first run again: its call repeats its invocation, and the owner
    \ answers a replay with no effect.
    0 _rt-store PSST-RUN-NTH PSST-R.SERIAL @ _rt-runner PSRN-RUN-AGAIN 0= 50 _rt-check
    7 _rt-ended 51 _rt-must
    _to-notes @ 3 = 52 _rt-check
    _rt-last PSST-R.OUTCOME @ SACT-O-COMPLETED = 53 _rt-check
    _rt-log0 DROP CBUS-S-NO-EFFECT = SWAP 1 = AND 54 _rt-check
    _rt-last PSST-R.KIND @ SDSP-K-MANUAL = 55 _rt-check
    _rt-last PSST-R.IDENTITY 0 _rt-store PSST-RUN-NTH PSST-R.IDENTITY RID= 56 _rt-check
    \ By hand: the script is done at once.
    0 _rt-runner PSRN-RUN-NOW 0= 57 _rt-check
    8 _rt-ended 58 _rt-must
    _rt-last PSST-R.OUTCOME @ SACT-O-COMPLETED = _rt-last PSST-R.CALLS @ 0= AND 59 _rt-check ;

: _rt-state-cases  ( -- )
    \ Disabled, the watch closes; a change made meanwhile runs once the
    \ script is enabled.
    0 0 _rt-runner PSRN-ENABLE 0= 60 _rt-check
    5 _rt-tick
    _to-held @ 0= 61 _rt-check
    _DESK-BROKER SBRK-LENT 0= 62 _rt-check
    1 S" Noted d" _tb-begin S" d" S" vfs://notes/d" 0 _tb-note _tb-end
    20 _rt-tick _rt-runs 8 = 63 _rt-check
    -1 0 _rt-runner PSRN-ENABLE 0= 64 _rt-check
    9 _rt-ended 65 _rt-must
    _to-notes @ 4 = 66 _rt-check
    \ More changes than the backlog: three are taken and the trigger
    \ holds; skipping to now leaves the other two.
    0 0 _rt-runner PSRN-ENABLE DROP 5 _rt-tick
    5 0 DO 0 S" Plain" _tb-begin _tb-end LOOP
    -1 0 _rt-runner PSRN-ENABLE DROP
    12 _rt-ended 67 _rt-must
    _rt-runs 12 = 68 _rt-check
    _rt-toast$ S" Scripted: more changes wait than its backlog; see its scripts screen"
        STR-STR= 69 _rt-check
    20 _rt-tick _rt-runs 12 = 70 _rt-check
    0 _rt-runner PSRN-SKIP 0= 71 _rt-check
    _rt-held 72 _rt-must
    _to-held-after @ 12 = 73 _rt-check
    20 _rt-tick _rt-runs 12 = 74 _rt-check
    \ Revoked, the watch closes and a change runs no more.
    0 _DESK-BROKER SBRK-STORE SPERM-NTH SPERM-P.RID _DESK-BROKER SBRK-REVOKE 0= 75 _rt-check
    10 _rt-tick
    _rt-approval SACT-R-REVOKED = SWAP PSRN-A-NEEDED = AND 76 _rt-check
    _to-held @ 0= 77 _rt-check
    _DESK-BROKER SBRK-LENT 0= 78 _rt-check
    1 S" Late" _tb-begin _tb-end
    20 _rt-tick _rt-runs 12 = 79 _rt-check
    \ Approved again, the watch follows from where it was, and still
    \ holds a wait when Desk closes.
    _rt-status$ S" script" STR-STR= 0= 87 _rt-check
    \ Through the scripts screen: A on the script's row asks again.
    _DESK-SHOW-SCRIPTS
    _DESK-SCREEN-ID @ 0<> 80 _rt-must
    _rt-screen _SCRS-ROWS _rt-view PSCV-ROWS = 88 _rt-check
    0 _rt-screen _SCRS-ACTIONS PSCV-A-APPROVE AND 0<> 89 _rt-check
    0 0 _rt-screen _SCRS.LIST @ _SCRS-FIELD S" Scripted: its permission was revoked" STR-STR=
        94 _rt-check
    [CHAR] d _SCRS-KEY-ACTION PSCV-A-DISABLE PSCV-A-ENABLE OR = 90 _rt-check
    PSCV-A-APPROVE _rt-screen _SCRS.ACTION ! 0 _rt-screen _SCRS.ROW !
    _DESK-SCREEN-SERVICE
    _rt-said$ S" Asked: answer the approval to allow it" STR-STR= 91 _rt-check
    _rt-status$ S" script" STR-STR= 92 _rt-check
    -1 _rt-screen _SCRS.DONE ! _DESK-SCREEN-SERVICE 2 _rt-tick
    _DESK-SCREEN-SLOT 0= IF -1 ELSE _DESK-SCREEN-SLOT _SL-DESC @ SCRS-OVERLAY? 0= THEN
        93 _rt-check
    _DESK-BROKER SBRK-ASKING DROP DUP _rt-ask ! 0<> 81 _rt-must
    _rt-ask @ -1 SBRK-NOW _DESK-BROKER SBRK-ANSWER 0= 82 _rt-check
    13 _rt-ended 83 _rt-must
    _rt-held 84 _rt-must
    _to-held-after @ 13 = 85 _rt-check
    _DESK-BROKER SBRK-LENT 1 = 86 _rt-check
    \ A run whose call its owner holds stops when the person asks, from
    \ the scripts view: it ends cancelled by the person, the owner gives
    \ the call up, and the run's Context goes back to the broker.
    -1 _to-hold-count !
    1 S" Counted" _tb-begin 2 _tb-op _tb-end
    _rt-count-held 130 _rt-must
    _rt-runner _PSRN.R-PHASE @ _PSRN-P-CALL = 131 _rt-check
    0 _rt-acts PSCV-A-STOP AND 0<> 132 _rt-check
    _DESK-BROKER SBRK-LENT 2 = 133 _rt-check
    PSCV-A-STOP 0 _rt-view PSCV-ACT PSCV-S-OK = 134 _rt-check
    14 _rt-ended 135 _rt-must
    _rt-last PSST-R.OUTCOME @ SACT-O-CANCELLED = _rt-last PSST-R.REASON @ SACT-R-USER = AND
        136 _rt-check
    20 _rt-tick
    _to-count-held @ 0= 137 _rt-check
    _rt-runner _PSRN.R-PHASE @ _PSRN-P-IDLE = 138 _rt-check
    _DESK-BROKER SBRK-LENT 1 = 139 _rt-check
    0 _to-hold-count !
    \ A call that names an operand its scope fills: the scope refuses it
    \ before it is sent, the log takes the refusal, and the script, told
    \ so, stops.
    1 S" Named" _tb-begin _tb-source _tb-end
    15 _rt-ended 146 _rt-must
    _rt-last PSST-R.OUTCOME @ SACT-O-COMPLETED = 147 _rt-check
    _rt-log0 DROP CBUS-S-DENIED = SWAP 0= AND 148 _rt-check
    _rt-last PSST-R.CALLS @ 1 = _rt-last PSST-R.CHANGES @ 0= AND 149 _rt-check
    \ Desk's shutdown cuts off a run after it made a change, while its next
    \ call waits with its owner: the run ends indeterminate, as one found
    \ unfinished when the runner opens does, and the owner gives the call
    \ up.
    -1 _to-hold-count !
    2 S" Cut" _tb-begin S" e" S" vfs://notes/e" 0 _tb-note 2 _tb-op _tb-end
    _rt-count-held 150 _rt-must
    _rt-last PSST-R.CHANGES @ 1 = 151 _rt-check
    _rt-runner _PSRN.R-KEY SACT-R-SHUTDOWN _rt-runner _PSRN-CANCEL DROP
    _rt-last PSST-R.OUTCOME @ SACT-O-INDETERMINATE =
        _rt-last PSST-R.REASON @ SACT-R-INTERRUPTED = AND 152 _rt-check
    20 _rt-tick
    _to-count-held @ 0= 153 _rt-check
    _rt-runner _PSRN.R-PHASE @ _PSRN-P-IDLE = 154 _rt-check
    0 _to-hold-count !
    \ An answer outside the change-feed contract: an owner that states no
    \ answer schema of its own answers a change naming no resource, and
    \ the runner blocks the watch rather than read it, recording no run.
    _rt-held 140 _rt-must
    -1 _to-bad !  0 0 _to-cap CAP.OUT-SCHEMA !
    1 S" Unnamed" _tb-begin _tb-end
    20 _rt-tick
    _rt-runs 16 = 141 _rt-check
    0 _rt-runner _PSRN-WNTH DUP _PSRW.STATE @ PSRN-W-BLOCKED =
        SWAP _PSRW.WHY @ PSRN-R-FEED = AND 142 _rt-check
    _DESK-BROKER SBRK-LENT 0= 143 _rt-check
    1 _rt-row$ S"   When Inbox reports added: 0 waiting; blocked: its feed answered what it cannot read"
        STR-STR= 144 _rt-check
    _rt-toast$ S" Script Scripted stopped following Inbox; see its scripts screen" STR-STR=
        145 _rt-check ;

: _rt-cases  ( -- )
    DESK-RECOVERY? 0= 0 _rt-check
    _rt-approve-cases
    _rt-run-cases
    _rt-view-cases
    _rt-hand-cases
    _rt-state-cases ;

: _rt-driver  ( -- ) _rt-desk @ DESK-INIT-CB _rt-cases ;
: _rt-desk-init  ( desk-instance -- )
    _rt-desk !
    ['] _rt-driver CATCH ?DUP IF
        1 _rt-fails +! ." SCRIPT RUNNER DRIVER THROW " . CR
    THEN
    ASHELL-QUIT ;

_DESK-FILL-DESC
' _rt-desk-init DESK-DESC APP.INIT-XT !

\ The boot declares notes and away as Desk's activation does, before the
\ baseline, so the run is measured on what it takes and gives back itself.
: _rt-declare  ( name-a name-u folder-a folder-u access label-a label-u -- )
    2>R S" boot" PLACES-VOLUME ABORT" SCRIPT RUNNER FAIL volume"
    PLACES-DECLARE ABORT" SCRIPT RUNNER FAIL declare"
    2R> ROT PLACE-LABEL! ABORT" SCRIPT RUNNER FAIL label" ;
: _rt-places  ( -- )
    S" notes" S" /notes" PLACE-WRITABLE S" Notes" _rt-declare
    S" away" S" /away" PLACE-WRITABLE S" Away" _rt-declare ;
_rt-places

\ The machine's trust, composed before the baseline as a boot composition
\ composes it.
: _rt-machine-trust  ( -- )
    PLACES-DEFAULT DUP 0= ABORT" SCRIPT RUNNER FAIL no places"
    PLSET-ORIGIN DUP 0= ABORT" SCRIPT RUNNER FAIL no origin"
    WEB-ROOTS-REGISTER MTRUST-S-OK <> ABORT" SCRIPT RUNNER FAIL root set"
    MTRUST-FREEZE MTRUST-S-OK <> ABORT" SCRIPT RUNNER FAIL machine trust" ;
_rt-machine-trust

\ Runs Desk, and checks that its teardown gave back the stack depth, heap
\ and extended memory it found, but for the cache's new pages.
VARIABLE _rt-depth  VARIABLE _rt-heap  VARIABLE _rt-xmem  VARIABLE _rt-cache
VARIABLE _rt-page
_rt-page-cost _rt-page !
: _rt-shell-run  ( -- ) DESK-DESC ASHELL-RUN ;
: _rt-desk-run  ( -- )
    DEPTH _rt-depth ! HEAP-FREE-BYTES _rt-heap !
    _rt-cache-bytes _rt-cache ! _rt-xmem-available _rt-xmem !
    ['] _rt-shell-run CATCH ?DUP IF
        1 _rt-fails +! ." SCRIPT RUNNER SHELL THROW " . CR
    THEN
    \ The test owner's changes are the test's, and the development script
    \ keeps its last answer until its next step.
    _to-max 0 DO I _to-chg@ CV-FREE LOOP  _SSCR-OUT CV-FREE
    DEPTH _rt-depth @ = 100 _rt-check
    HEAP-FREE-BYTES DUP _rt-heap @ <> IF
        ." SCRIPT RUNNER HEAP " DUP . ." expected " _rt-heap @ . CR
    THEN
    _rt-heap @ = 101 _rt-check
    _rt-cache-bytes _rt-cache @ - 4096 / _rt-page @ * _rt-xmem @ SWAP - _rt-xmem !
    _rt-xmem-available DUP _rt-xmem @ <> IF
        ." SCRIPT RUNNER XMEM " DUP . ." expected " _rt-xmem @ . CR
    THEN
    _rt-xmem @ = 102 _rt-check ;
: _rt-report  ( -- )
    _rt-fails @ 0= IF
        ." SCRIPT RUNNER PASS " _rt-checks @ .
    ELSE
        ." SCRIPT RUNNER FAIL " _rt-fails @ .
    THEN CR ;
_rt-desk-run
_rt-report
'''


def test_the_script_runner_in_a_linked_desk(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(harness, "OUTPUT_ROOT", tmp_path)
    monkeypatch.setitem(harness.PROFILES, PROFILE, harness.Profile(
        # The runner, the development script, whose module the enrollment
        # boot loads so the Practice's script names a registered code id,
        # and Daybook's realize module, which realizes the inbox.
        roots=("tui/applets/desk/desk.f", "runtime/scripts/resident.f",
               "scripts/devtools/scripted.f", "tui/applets/daybook/realize.f"),
        resources=(),
        autoexec=AUTOEXEC,
        practice=PRACTICE,
        ready_markers=("SCRIPT RUNNER PASS",),
        stable_markers=("SCRIPT RUNNER PASS",),
        failure_markers=(
            "SCRIPT RUNNER FAIL",
            "SCRIPT RUNNER ASSERT",
            "SCRIPT RUNNER DRIVER THROW",
            "SCRIPT RUNNER SHELL THROW",
            # The heap's own refusal of a free, which ends at the prompt.
            "XMEM-FREE:",
        ),
        linked=True,
        include_large_sample=False,
        total_sectors=16384,
    ))
    image = harness.build_image(PROFILE, tmp_path / "desk-script-runner.img")
    assert harness.smoke(
        PROFILE,
        image,
        cols=COLS,
        rows=ROWS,
        max_steps=MAX_STEPS,
        timeout=TIMEOUT,
    )
