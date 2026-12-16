#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A Practice script's authority, headless: Desk's compile and broker.

A linked Desk runs once over a Practice with one script, announce, and
the runner the description of a Practice with scripts names, which the
image does not hold.  The Practice binds work and away, writable folders
of the boot volume, and before the run the boot puts a file where away's
folder was, as a change made from outside the machine, so that binding
cannot be used.  A test component, an entry lens, answers four
operations: test.script.feed, an observation narrowed to work and away,
which both of the script's triggers follow, the first over work and the
second over away; test.script.away, an observation narrowed to away;
test.script.note, a change whose scope is any; and test.script.other, an
observation the preset practice-read holds and the script does not.

The run compiles the script's authority through Desk's compile, as the
broker asks for it.  A run's facet holds feed, narrowed to work, and
note, marked as committing within the approved permission, and leaves
away out, which Desk says in a notice worded for the script; other is
not the script's.  Feed's result bound is the one its owner states, and
note's row narrows its owner's.  Its Mandate carries the script's budgets: its time,
a tool budget of its calls, its disclosure, the effects its rows
compiled with and the commit disposition, under the agent principal;
the authority names Desk's instance as its caller; and the facet's and
the Mandate's ids derive from the Practice, the activation's epoch, the
script's RID and the run's dispatch key, the child Context and a tag,
which the run derives again.  The first trigger's watch holds feed
alone, observe only, narrowed to work, under a read-only Mandate that
lasts the activation; the second's binding cannot be used, so it has
nothing to watch.  A request whose operands differ from the policy's,
whose subject is not the script's RID, or that names another trigger is
refused, and a check alone compiles nothing.  Through Desk's broker the
script's approval is granted, its watch is lent and given back, a run of
it is blocked because no runner handles it, and what the script holds is
said in its capabilities' own words with the bindings it lies within.
Desk's teardown returns the stack depth, heap and extended memory it
found, but for the pages the boot volume's cache keeps, which last the
mount.
"""

from __future__ import annotations

from pathlib import Path
import sys

import pytest

LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402

PROFILE = "desk-script-authority"
COLS, ROWS = 100, 32
MAX_STEPS = 2_000_000_000
TIMEOUT = 300.0

PRACTICE = b"""
[[practice.preset]]
selector = "practice-read"
id = "test.practice-read"
label = "Practice read only"
flags = ["chat-history", "context-observe"]
effects = ["observe"]
disposition = "read-only"
history-items = 12
history-bytes = 4096
time-ms = 600000
memory = "any"
tokens = "any"
tools = 4
disclosure = 32768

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
name = "work"
label = "Work"
volume = "boot"
folder = "/work"
access = "writable"

[[practice.binding]]
name = "away"
label = "Away"
volume = "boot"
folder = "/away"
access = "writable"

[[practice.entry]]
component = "test.desk.script.tools"

[[practice.operation]]
component = "test.desk.script.tools"
operation = "test.script.feed"
effects = ["observe"]
result = "any"
scripts = ["announce"]

[[practice.operation.scope]]
key = "value"
bindings = ["work", "away"]

[[practice.operation]]
component = "test.desk.script.tools"
operation = "test.script.away"
effects = ["observe"]
result = "any"
scripts = ["announce"]

[[practice.operation.scope]]
key = "value"
bindings = ["away"]

[[practice.operation]]
component = "test.desk.script.tools"
operation = "test.script.note"
effects = ["mutate", "persist"]
result = 32
scripts = ["announce"]
scope = "any"

[[practice.operation]]
component = "test.desk.script.tools"
operation = "test.script.other"
effects = ["observe"]
result = "any"
presets = ["practice-read"]
scope = "any"

[[practice.script]]
name = "announce"
label = "Announce"
engine = "native"
code = "org.akashic.script.devtools.done"
steps = 4
calls = 3
changes = 1
time-ms = 120000
disclosure = 4096
backlog = 25

[[practice.script.trigger]]
feed = "test.script.feed"
component = "test.desk.script.tools"
binding = "work"
kinds = ["added"]

[[practice.script.trigger]]
feed = "test.script.feed"
component = "test.desk.script.tools"
binding = "away"
kinds = ["added"]
"""

AUTOEXEC = r'''\ autoexec.f - A Practice script's authority, headless
ENTER-USERLAND
REQUIRE tui/applets/desk/desk.f
." SA-REQUIRE" CR

VARIABLE _sa-fails
VARIABLE _sa-checks
\ Count a check; report its number when FLAG is false.
: _sa-check  ( flag n -- )
    1 _sa-checks +!
    SWAP IF DROP EXIT THEN
    1 _sa-fails +! ." SCRIPT AUTH ASSERT " . CR ;

\ Extended memory free: the unclaimed tail and every block on the free list.
VARIABLE _sa-xfree
VARIABLE _sa-xwalk
: _sa-xmem-available  ( -- u )
    0 _sa-xfree ! 0 _sa-xwalk ! XMEM-FL @
    BEGIN DUP _sa-xwalk @ 4096 < AND WHILE
        DUP @ _sa-xfree +! 8 + @
        1 _sa-xwalk +!
    REPEAT
    0= 99 _sa-check
    XMEM-FREE _sa-xfree @ + ;
: _sa-cache-bytes  ( -- u ) PLACES-DEFAULT PLSET-HOME PLACE-VFS V.CACHE-BYTES @ ;
: _sa-page-cost  ( -- u )
    _sa-xmem-available 4096 ALLOCATE THROW _sa-xmem-available ROT SWAP - SWAP FREE ;

\ The tools component, test.desk.script.tools, an entry lens: feed and
\ away take a resource, note and other a string.  Feed's results are at
\ most 300 bytes and note's 64, as their owner states; away's and
\ other's have no bound of their own.
CREATE _sa-res CS-SIZE ALLOT  CREATE _sa-str CS-SIZE ALLOT
: _sa-schemas  ( -- )
    _sa-res CS-INIT CV-T-RESOURCE _sa-res CS-ALLOW! IRES-VFS-URI-MAX _sa-res CS-MAX-LEN!
    _sa-str CS-INIT CV-T-STRING _sa-str CS-ALLOW! 256 _sa-str CS-MAX-LEN! ;
_sa-schemas
CREATE _sa-caps CAP-DESC 4 * ALLOT
: _sa-cap  ( i -- cap ) CAP-DESC * _sa-caps + ;
: _sa-handler  ( request instance -- status ) 2DROP CBUS-S-OK ;
: _sa-cap!  ( title-a title-u id-a id-u schema effects bound i -- )
    _sa-cap DUP CAP-DESC-INIT >R R@ CAP.MAX-RESULT ! R@ CAP.EFFECTS ! R@ CAP.IN-SCHEMA !
    R@ CAP.ID-U ! R@ CAP.ID-A ! R@ CAP.TITLE-U ! R@ CAP.TITLE-A !
    CAP-K-RESOURCE R@ CAP.KIND ! ['] _sa-handler R> CAP.HANDLER-XT ! ;
CREATE _sa-comp COMP-DESC ALLOT  CREATE _sa-app APP-DESC ALLOT
: _sa-init  ( instance -- ) DROP ;
: _sa-tools  ( -- )
    S" Follows what changes." S" test.script.feed" _sa-res CAP-E-OBSERVE 300 0 _sa-cap!
    S" Looks away." S" test.script.away" _sa-res CAP-E-OBSERVE CAP-RESULT-ANY 1 _sa-cap!
    S" Writes a note." S" test.script.note" _sa-str CAP-E-MUTATE CAP-E-PERSIST OR
        64 2 _sa-cap!
    S" Reads another thing." S" test.script.other" _sa-str CAP-E-OBSERVE
        CAP-RESULT-ANY 3 _sa-cap!
    _sa-comp COMP-DESC-INIT
    S" test.desk.script.tools" _sa-comp COMP.ID-U ! _sa-comp COMP.ID-A !
    0 _sa-cap _sa-comp COMP.CAPS-A ! 4 _sa-comp COMP.CAPS-N !
    _sa-app APP-DESC-INIT _sa-comp _sa-app APP.COMP-DESC !
    ['] _sa-init _sa-app APP.INIT-XT !
    S" <uidl><region><label id=tools text=T/></region></uidl>"
        _sa-app APP.UIDL-U ! _sa-app APP.UIDL-A ! ;
_sa-tools
_sa-app ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN
\ The tools' live instance.
: _sa-inst  ( -- instance )
    S" test.desk.script.tools" _DESK-REGISTRY @ CREG-TYPE-FIND
    _DESK-REGISTRY @ CREG-INST-BY-DESC ;

\ The script's index in the policy, its operands as the policy gives
\ them, and its RID, derived again from the Practice and its name.
VARIABLE _sa-script
CREATE _sa-ops-raw 1031 ALLOT  _sa-ops-raw 7 + -8 AND CONSTANT _sa-ops
VARIABLE _sa-ops-u
CREATE _sa-rid 32 ALLOT
: _sa-name$  ( -- a u ) S" announce" ;
: _sa-tag$  ( -- a u ) S" org.akashic.practice.script" ;
: _sa-rid!  ( -- )
    SHA3-256-BEGIN DESK-PRACTICE PHEAD.ID 32 SHA3-256-ADD _sa-tag$ SHA3-256-ADD
    _sa-name$ SHA3-256-ADD _sa-rid SHA3-256-END ;

\ The script's request in _sa-rq, as its runner asks: runner store bytes 3,
\ the script's RID, revision 1, trigger digest bytes 7, the policy's
\ operands; with an occurrence ID, in Desk's Practice, with its key.
CREATE _sa-rq-raw 2063 ALLOT  _sa-rq-raw 7 + -8 AND CONSTANT _sa-rq
: _sa-title$  ( -- a u ) S" Announce" ;
: _sa-when$  ( -- a u ) S" When work changes" ;
: _sa-digest!  ( -- )
    SACT-SCRIPT-RUN SACT-SCHEMA _sa-rq SDSP-OPERANDS$ _sa-rq SDSP-R.OPERANDS-DIGEST
    SACT-DIGEST ;
: _sa-ask  ( -- )
    _sa-title$ NIP _sa-when$ NIP _sa-ops-u @ SDSP-REQUEST-SIZE _sa-rq SDSP-REQUEST-INIT
    SACT-SCRIPT-RUN _sa-rq SDSP-R.ACTION ! SACT-SCHEMA _sa-rq SDSP-R.SCHEMA !
    _sa-rq SDSP-R.STORE 32 3 FILL _sa-rid _sa-rq SDSP-R.SCHEDULE RID-COPY
    1 _sa-rq SDSP-R.REVISION ! _sa-rq SDSP-R.TRIGGER-DIGEST 32 7 FILL
    _sa-title$ _sa-rq SDSP-TAIL+ _sa-when$ _sa-rq SDSP-TAIL+
    _sa-ops _sa-ops-u @ _sa-rq SDSP-TAIL+ _sa-digest! ;
CREATE _sa-perm 32 ALLOT  VARIABLE _sa-prev
: _sa-named  ( -- )
    _sa-perm _sa-rq SDSP-R.PERMISSION RID-COPY _sa-prev @ _sa-rq SDSP-R.PERMISSION-REVISION ! ;
: _sa-occ  ( id -- )
    _sa-ask DUP _sa-rq SDSP-R.OCCURRENCE ! SDSP-K-ON-TIME _sa-rq SDSP-R.KIND !
    DESK-PRACTICE PHEAD.ID _sa-rq SDSP-R.PRACTICE RID-COPY _sa-named
    _sa-rq SDSP-R.STORE _sa-rq SDSP-R.SCHEDULE ROT _sa-rq SDSP-R.KEY SDSP-KEY ;

\ An authority record, with a Mandate of its own, as the broker lends
\ Desk's compile one.
CREATE _sa-auth-raw SDSP-AUTHORITY-SIZE 7 + ALLOT  _sa-auth-raw 7 + -8 AND CONSTANT _sa-auth
CREATE _sa-mand-raw MAND-SIZE 7 + ALLOT  _sa-mand-raw 7 + -8 AND CONSTANT _sa-mand
: _sa-auth0  ( -- )
    _sa-auth SDSP-AUTHORITY-SIZE 0 FILL _sa-mand MAND-INIT _sa-mand _sa-auth SDSP-AUTH.MANDATE ! ;
VARIABLE _sa-desk
\ Desk's compile, as the broker calls it: trigger TRIGGER, or -1 for a run.
: _sa-compile  ( trigger -- outcome reason )
    _sa-auth0 _sa-rq SWAP _sa-auth _sa-desk @ _DESK-SCRIPT-COMPILE ;
: _sa-facet  ( -- facet ) _sa-auth SDSP-AUTH.FACET @ ;
: _sa-release  ( -- )
    _sa-auth SDSP-AUTH.FACET @ ?DUP IF FREE THEN
    _sa-auth SDSP-AUTH.CHILD @ ?DUP IF CTX-FREE THEN _sa-auth0 ;
\ The facet's entry for operation OP of the tools' instance, or 0.
: _sa-entry  ( op-a op-u -- entry | 0 )
    >R >R _sa-inst DUP CINST.ID @ SWAP CINST.GENERATION @ R> R> _sa-facet CFACET-FIND ;
\ The labels of the bindings an entry's scope lies within, run together.
CREATE _sa-labels 64 ALLOT  VARIABLE _sa-labels-u
: _sa-label+  ( a u -- )
    DUP >R _sa-labels _sa-labels-u @ + SWAP MOVE R> _sa-labels-u +! ;
: _sa-labels$  ( op-a op-u -- a u )
    0 _sa-labels-u ! _sa-entry >R ['] _sa-label+ R> _sa-facet CFENTRY-SCOPE-LABELS
    _sa-labels _sa-labels-u @ ;
: _sa-flags  ( op-a op-u -- flags ) _sa-entry ?DUP IF CFENTRY.FLAGS @ ELSE -1 THEN ;

\ The id TAG names, derived again: SHA3-256 of the Practice, the
\ activation's epoch, the script's RID, the run's key, the child
\ Context's identity, and the tag.
CREATE _sa-id 32 ALLOT
: _sa-id!  ( tag-a tag-u -- )
    SHA3-256-BEGIN
    DESK-PRACTICE PHEAD.ID 32 SHA3-256-ADD
    _DESK-PRACTICE-ACTIVATION PACT.EPOCH 8 SHA3-256-ADD
    _sa-rid 32 SHA3-256-ADD _sa-rq SDSP-R.KEY 32 SHA3-256-ADD
    _sa-auth SDSP-AUTH.CHILD @ CTX.ID 16 SHA3-256-ADD
    SHA3-256-ADD _sa-id SHA3-256-END ;

: _sa-toast$  ( -- a u ) _ASHELL-TOAST-MSG 2@ ;
: _sa-short$  ( -- a u )
    S" Binding away cannot be used, so script Announce runs without test.script.away." ;

\ A run's authority, through Desk's compile.
: _sa-run-cases  ( -- )
    1 _sa-occ 0 0 _ASHELL-TOAST-MSG 2!
    -1 _sa-compile OR 0= 10 _sa-check
    _sa-facet CFACET-VALID? 11 _sa-check
    _sa-facet CFACET.COUNT @ 2 = 12 _sa-check
    S" test.script.feed" _sa-entry 0<> 13 _sa-check
    S" test.script.note" _sa-entry 0<> 14 _sa-check
    S" test.script.away" _sa-entry 0= 15 _sa-check
    S" test.script.other" _sa-entry 0= 16 _sa-check
    _sa-toast$ _sa-short$ STR-STR= 17 _sa-check
    S" test.script.feed" _sa-labels$ S" Work" STR-STR= 18 _sa-check
    \ The change commits within the approved permission; the observation
    \ is the policy's own.
    S" test.script.note" _sa-flags PPOL-REVIEW-FLAGS CFENTRY-F-APPROVED OR = 19 _sa-check
    S" test.script.feed" _sa-flags PPOL-OBSERVE-FLAGS = 20 _sa-check
    \ Feed's result bound is its owner's; note's row narrows its owner's.
    S" test.script.feed" _sa-entry CFENTRY.MAX-RESULT @ 300 = 33 _sa-check
    S" test.script.note" _sa-entry CFENTRY.MAX-RESULT @ 32 = 34 _sa-check
    \ The Mandate: the script's budgets, under the agent principal.
    _sa-mand MAND.TOOL-BUDGET @ 3 = 21 _sa-check
    _sa-mand MAND.TIME-BUDGET-MS @ 120000 = 22 _sa-check
    _sa-mand MAND.DISCLOSURE-BUDGET @ 4096 = 23 _sa-check
    _sa-mand MAND.EFFECTS @ CAP-E-OBSERVE CAP-E-MUTATE OR CAP-E-PERSIST OR = 24 _sa-check
    _sa-mand MAND.DISPOSITION @ MAND-D-COMMIT = 25 _sa-check
    _sa-mand MAND.PRINCIPAL @ CPRINC-AGENT = 26 _sa-check
    _sa-mand MAND.MEMORY-BUDGET @ 0= 27 _sa-check
    _sa-mand MAND.INPUT-FACET-ID _sa-facet CFACET.ID RID= 28 _sa-check
    _sa-auth SDSP-AUTH.CALLER @ _sa-desk @ = 29 _sa-check
    _sa-auth SDSP-AUTH.CHILD @ CTX-VALID? 30 _sa-check
    S" desk.script.facet" _sa-id! _sa-id _sa-facet CFACET.ID RID= 31 _sa-check
    S" desk.script.mandate" _sa-id! _sa-id _sa-mand MAND.ID RID= 32 _sa-check
    _sa-release ;

\ The watch authorities, through Desk's compile.
: _sa-watch-cases  ( -- )
    _sa-ask 0 _sa-compile OR 0= 40 _sa-check
    _sa-facet CFACET.COUNT @ 1 = 41 _sa-check
    S" test.script.feed" _sa-labels$ S" Work" STR-STR= 42 _sa-check
    S" test.script.feed" _sa-flags PPOL-OBSERVE-FLAGS = 43 _sa-check
    S" test.script.feed" _sa-entry CFENTRY.MAX-RESULT @ 300 = 52 _sa-check
    _sa-mand MAND.EFFECTS @ CAP-E-OBSERVE = 44 _sa-check
    _sa-mand MAND.DISPOSITION @ MAND-D-READ-ONLY = 45 _sa-check
    _sa-mand MAND.TIME-BUDGET-MS @ 0= 46 _sa-check
    _sa-mand MAND.TOOL-BUDGET @ 0x7FFFFFFFFFFFFFFF = 47 _sa-check
    _sa-mand MAND.DISCLOSURE-BUDGET @ 0x7FFFFFFFFFFFFFFF = 48 _sa-check
    _sa-auth SDSP-AUTH.CALLER @ _sa-desk @ = 49 _sa-check
    _sa-release
    \ The second trigger follows away, which cannot be used.
    1 _sa-compile SACT-R-BINDING = SWAP SACT-O-BLOCKED = AND 50 _sa-check
    _sa-auth SDSP-AUTH.FACET @ 0= _sa-auth SDSP-AUTH.CHILD @ 0= AND 51 _sa-check ;

\ What Desk's compile refuses, and a check alone.
: _sa-refusal-cases  ( -- )
    \ Operands the policy does not give: the script has changed.
    _sa-ask 1 _sa-rq SDSP-OPERANDS$ DROP SACT-SR.CALLS +! _sa-digest!
    -1 _sa-compile SACT-R-CHANGED = SWAP SACT-O-BLOCKED = AND 60 _sa-check
    _sa-auth SDSP-AUTH.CHILD @ 0= 61 _sa-check
    \ A subject that is not the script's RID.
    _sa-ask 1 _sa-rq SDSP-R.SCHEDULE +!
    -1 _sa-compile SACT-R-INVALID = SWAP SACT-O-BLOCKED = AND 62 _sa-check
    \ A trigger that is not the script's.
    _sa-ask 2 _sa-compile SACT-R-INVALID = SWAP SACT-O-BLOCKED = AND 63 _sa-check
    \ A check alone compiles nothing.
    _sa-ask _sa-rq -1 0 _sa-desk @ _DESK-SCRIPT-COMPILE OR 0= 64 _sa-check ;

\ Through Desk's broker: the approval, the watch lent and given back, a
\ run no runner handles, and the script's operations in words.
: _sa-bc  ( -- client ) _DESK-BROKER SBRK-CLIENT ;
VARIABLE _sa-ask-id
CREATE _sa-rsp-raw 1031 ALLOT  _sa-rsp-raw 7 + -8 AND CONSTANT _sa-rsp
CREATE _sa-said 256 ALLOT  VARIABLE _sa-said-u
: _sa-said+  ( a u context -- )
    DROP DUP >R _sa-said _sa-said-u @ + SWAP MOVE R> _sa-said-u +! ;
: _sa-say  ( index -- kind )
    0 _sa-said-u ! _sa-rq SWAP ['] _sa-said+ 0 _DESK-BROKER SBRK-SAY-HELD ;
: _sa-said$  ( -- a u ) _sa-said _sa-said-u @ ;
: _sa-broker-cases  ( -- )
    _sa-ask _sa-rq _DESK-BROKER SBRK-VET SACT-R-RUNNER = 70 _sa-check
    _sa-rq _sa-bc SDSP-ASK SDSP-S-PENDING = 71 _sa-check _sa-ask-id !
    _sa-ask-id @ -1 SBRK-NOW _DESK-BROKER SBRK-ANSWER 0= 72 _sa-check
    256 _sa-rsp SDSP-RESPONSE-INIT
    _sa-ask-id @ _sa-rsp _sa-bc SDSP-ASKED SDSP-S-ALLOWED = 73 _sa-check
    _sa-rsp SDSP-P.PERMISSION _sa-perm RID-COPY _sa-rsp SDSP-P.PERMISSION-REVISION @ _sa-prev !
    _DESK-BROKER SBRK-STORE SPERM-COUNT@ 1 = 74 _sa-check
    0 _DESK-BROKER SBRK-STORE SPERM-NTH SPERM-P.OUTPUT @ 3 = 75 _sa-check
    \ The watch of the first trigger, lent until it is given back.
    _sa-ask _sa-named _sa-auth0
    _sa-rq 0 _sa-auth _sa-bc SDSP-WATCH SDSP-S-OK = SWAP SDSP-A-APPROVED = AND 76 _sa-check
    _DESK-BROKER SBRK-LENT 1 = 77 _sa-check
    _sa-facet CFACET.COUNT @ 1 = 78 _sa-check
    _sa-auth SDSP-AUTH.CHILD @ _sa-auth SDSP-AUTH.RELEASE-CX @
        _sa-auth SDSP-AUTH.RELEASE-XT @ EXECUTE
    _DESK-BROKER SBRK-LENT 0= 79 _sa-check
    _sa-auth0
    \ A run: no runner handles it, so it is blocked.
    1 _sa-occ 256 _sa-rsp SDSP-RESPONSE-INIT
    _sa-rq _sa-rsp _sa-bc SDSP-SUBMIT SDSP-S-ENDED = 80 _sa-check
    _sa-rsp SDSP-P.OUTCOME @ SACT-O-BLOCKED = 81 _sa-check
    _sa-rsp SDSP-P.REASON @ SACT-R-RUNNER = 82 _sa-check
    _DESK-BROKER SBRK-LENT 0= 83 _sa-check
    \ What the script holds, in the policy's order.
    _sa-ask
    0 _sa-say 1 = 84 _sa-check
    _sa-said$ S" Follows what changes. Within the Practice's bindings: Work, Away."
        STR-STR= 85 _sa-check
    1 _sa-say 1 = 86 _sa-check
    _sa-said$ S" Looks away. Within the Practice's bindings: Away." STR-STR= 87 _sa-check
    2 _sa-say 2 = 88 _sa-check
    _sa-said$ S" Writes a note." STR-STR= 89 _sa-check
    3 _sa-say 0= 90 _sa-check
    \ Revoked, the watch is refused.
    _sa-perm _DESK-BROKER SBRK-REVOKE 0= 91 _sa-check
    _sa-ask _sa-named _sa-auth0
    _sa-rq 0 _sa-auth _sa-bc SDSP-WATCH SDSP-S-OK = SWAP SDSP-A-WITHDRAWN = AND 92 _sa-check
    _sa-auth SDSP-AUTH.CHILD @ 0= 93 _sa-check ;

: _sa-cases  ( -- )
    DESK-RECOVERY? 0= 1 _sa-check
    _sa-inst 0<> 2 _sa-check
    DESK-PRACTICE-POLICY 0<> 3 _sa-check
    _sa-name$ DESK-PRACTICE-POLICY PPOL-SCRIPT-FIND DUP _sa-script ! 0= 4 _sa-check
    _sa-script @ DESK-PRACTICE-POLICY _sa-ops 1024 PPOL-SCRIPT-OPERANDS
        0= 5 _sa-check _sa-ops-u !
    _sa-rid! _sa-name$ DESK-PRACTICE PHEAD.ID -ROT _sa-labels PSCRIPT-RID
    _sa-labels _sa-rid RID= 6 _sa-check
    _sa-run-cases
    _sa-watch-cases
    _sa-refusal-cases
    _sa-broker-cases ;

: _sa-driver  ( -- ) _sa-desk @ DESK-INIT-CB _sa-cases ;
: _sa-desk-init  ( desk-instance -- )
    _sa-desk !
    ['] _sa-driver CATCH ?DUP IF
        1 _sa-fails +! ." SCRIPT AUTH DRIVER THROW " . CR
    THEN
    ASHELL-QUIT ;

_DESK-FILL-DESC
' _sa-desk-init DESK-DESC APP.INIT-XT !

\ The boot declares work and away as Desk's activation does, before the
\ baseline, so the run is measured on what it takes and gives back itself.
: _sa-declare  ( name-a name-u folder-a folder-u access label-a label-u -- )
    2>R S" boot" PLACES-VOLUME ABORT" SCRIPT AUTH FAIL volume"
    PLACES-DECLARE ABORT" SCRIPT AUTH FAIL declare"
    2R> ROT PLACE-LABEL! ABORT" SCRIPT AUTH FAIL label" ;
: _sa-places  ( -- )
    S" work" S" /work" PLACE-WRITABLE S" Work" _sa-declare
    S" away" S" /away" PLACE-WRITABLE S" Away" _sa-declare ;
_sa-places

\ Away's folder becomes a file, as a change made from outside the
\ machine: the activation cannot make a folder there.
: _sa-home  ( -- place ) PLACES-DEFAULT PLSET-HOME ;
: _sa-unmake  ( -- )
    S" /away" _sa-home PLACE-RM ABORT" SCRIPT AUTH FAIL away's folder was not carried"
    S" /away" _sa-home PLACE-CREATE NIP ABORT" SCRIPT AUTH FAIL away's file" ;
_sa-unmake

\ The machine's trust, composed before the baseline as a boot composition
\ composes it.
: _sa-machine-trust  ( -- )
    PLACES-DEFAULT DUP 0= ABORT" SCRIPT AUTH FAIL no places"
    PLSET-ORIGIN DUP 0= ABORT" SCRIPT AUTH FAIL no origin"
    WEB-ROOTS-REGISTER MTRUST-S-OK <> ABORT" SCRIPT AUTH FAIL root set"
    MTRUST-FREEZE MTRUST-S-OK <> ABORT" SCRIPT AUTH FAIL machine trust" ;
_sa-machine-trust

\ Runs Desk, and checks that its teardown gave back the stack depth, heap
\ and extended memory it found, but for the cache's new pages.
VARIABLE _sa-depth  VARIABLE _sa-heap  VARIABLE _sa-xmem  VARIABLE _sa-cache
VARIABLE _sa-page
_sa-page-cost _sa-page !
: _sa-shell-run  ( -- ) DESK-DESC ASHELL-RUN ;
: _sa-desk-run  ( -- )
    DEPTH _sa-depth ! HEAP-FREE-BYTES _sa-heap !
    _sa-cache-bytes _sa-cache ! _sa-xmem-available _sa-xmem !
    ['] _sa-shell-run CATCH ?DUP IF
        1 _sa-fails +! ." SCRIPT AUTH SHELL THROW " . CR
    THEN
    DEPTH _sa-depth @ = 100 _sa-check
    HEAP-FREE-BYTES DUP _sa-heap @ <> IF
        ." SCRIPT AUTH HEAP " DUP . ." expected " _sa-heap @ . CR
    THEN
    _sa-heap @ = 101 _sa-check
    _sa-cache-bytes _sa-cache @ - 4096 / _sa-page @ * _sa-xmem @ SWAP - _sa-xmem !
    _sa-xmem-available DUP _sa-xmem @ <> IF
        ." SCRIPT AUTH XMEM " DUP . ." expected " _sa-xmem @ . CR
    THEN
    _sa-xmem @ = 102 _sa-check ;
: _sa-report  ( -- )
    _sa-fails @ 0= IF
        ." SCRIPT AUTH PASS " _sa-checks @ .
    ELSE
        ." SCRIPT AUTH FAIL " _sa-fails @ .
    THEN CR ;
_sa-desk-run
_sa-report
'''


def test_a_scripts_authority_through_desks_compile(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(harness, "OUTPUT_ROOT", tmp_path)
    monkeypatch.setitem(harness.PROFILES, PROFILE, harness.Profile(
        # The development script's module, which the enrollment boot loads
        # so the Practice's script names a registered code id.
        roots=("tui/applets/desk/desk.f", "scripts/devtools/done.f"),
        resources=(),
        autoexec=AUTOEXEC,
        practice=PRACTICE,
        ready_markers=("SCRIPT AUTH PASS",),
        stable_markers=("SCRIPT AUTH PASS",),
        failure_markers=(
            "SCRIPT AUTH FAIL",
            "SCRIPT AUTH ASSERT",
            "SCRIPT AUTH DRIVER THROW",
            "SCRIPT AUTH SHELL THROW",
        ),
        linked=True,
        include_large_sample=False,
        total_sectors=16384,
    ))
    image = harness.build_image(PROFILE, tmp_path / "desk-script-authority.img")
    assert harness.smoke(
        PROFILE,
        image,
        cols=COLS,
        rows=ROWS,
        max_steps=MAX_STEPS,
        timeout=TIMEOUT,
    )
