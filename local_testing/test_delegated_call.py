#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A caller other than the Agent makes delegated calls through the shared path.

interop/delegated-call.f, with the run record (interop/mandate-run.f) and the
run's grants (interop/run-grant.f), runs in the native simulator.  A test
component offers six operations; a run's facet holds five of them: an
observation the run makes on its own, a change within an approved permission
(CFENTRY-F-APPROVED), a change that waits for review, an observation whose
collection, revision and digest a scope fills, and an observation whose
result may disclose four bytes.  The caller owns a call record of its own,
finds its targets itself and names each invocation itself, as the script
runner will.  The suite checks that an observation is granted, posted,
completed and measured against the run's budgets; that an approved change
commits without a review while a reviewed change waits for its approval and
completes or is denied; that the scope's read schema leaves the filled
operands out and the fill puts them back before the seal; that a result over
its bound is suppressed to null; that a call outside the facet, a call while
one is in flight and a call without an invocation are refused with the call
left idle and the budget whole; that an approved change still needs a
Mandate that may commit; that the facet admits the new flag only on a change
that commits after review and is neither destructive nor external; that
freeing the call gives the run back; and, in a second run, that a run's own
committed change moves its view of the collection it named to the state the
owner's result gives, so its listing after it is filled with that state,
while a change by anyone else leaves the view stale and the listing
refused; and that a call given up while its owner holds the request, as a
change feed holds a wait, is freed at once and leaves the request to free
itself when its owner completes it.  Every fixture is synthetic.
"""

from __future__ import annotations

import json

import pytest

from native_forth import NativeForth


PRELUDE = r"""
\ Schemas: a string, a resource, an integer, and a map of a collection, its
\ revision, its digest and a query.
CREATE S-STR CS-SIZE ALLOT  CREATE S-RES CS-SIZE ALLOT  CREATE S-INT CS-SIZE ALLOT
CREATE S-MAP CS-SIZE ALLOT  CREATE S-FIELDS 4 CS-FIELD-SIZE * ALLOT
CREATE S-MAKE CS-SIZE ALLOT  CREATE S-MAKE-FIELDS 2 CS-FIELD-SIZE * ALLOT
CREATE S-STATE CS-SIZE ALLOT
: K-COL  ( -- a u ) S" collection" ;
: K-REV  ( -- a u ) S" revision" ;
: K-DIG  ( -- a u ) S" digest" ;
: K-QUERY  ( -- a u ) S" query" ;
: F!  ( key-a key-u schema index -- )
    CS-FIELD-SIZE * S-FIELDS + >R R@ CSF.SCHEMA ! R@ CSF.KEY-U ! R@ CSF.KEY-A !
    CSF-F-REQUIRED R> CSF.FLAGS ! ;
: SCHEMAS  ( -- )
    S-STR CS-INIT CV-T-STRING S-STR CS-ALLOW! 256 S-STR CS-MAX-LEN!
    S-RES CS-INIT CV-T-RESOURCE S-RES CS-ALLOW! IRES-VFS-URI-MAX S-RES CS-MAX-LEN!
    S-INT CS-INIT CV-T-INT S-INT CS-ALLOW!
    K-COL S-RES 0 F! K-REV S-INT 1 F! K-DIG S-STR 2 F! K-QUERY S-STR 3 F!
    S-MAP CS-INIT CV-T-MAP S-MAP CS-ALLOW! S-FIELDS S-MAP CS.FIELDS ! 4 S-MAP CS.FIELD-N !
    \ A make's input: a collection and a note.
    S-FIELDS S-MAKE-FIELDS 2 CS-FIELD-SIZE * MOVE
    S-MAKE-FIELDS CS-FIELD-SIZE + S-FIELDS CS-FIELD-SIZE 3 * + SWAP CS-FIELD-SIZE MOVE
    S-MAKE CS-INIT CV-T-MAP S-MAKE CS-ALLOW! S-MAKE-FIELDS S-MAKE CS.FIELDS !
    2 S-MAKE CS.FIELD-N !
    \ A make's result: the collection's revision and digest.
    S-STATE CS-INIT CV-T-MAP S-STATE CS-ALLOW! S-FIELDS CS-FIELD-SIZE + S-STATE CS.FIELDS !
    2 S-STATE CS.FIELD-N ! ;
SCHEMAS
\ The owner: what its handler was last given, as JSON, and how often.
VARIABLE HITS  CREATE SEEN 0 , 0 ,  VARIABLE SEEN-U
: HANDLER  ( request instance -- status )
    DROP 1 HITS +!
    DUP CBR.ARGS SEEN IVJSON-ENCODE-GROWN IF DROP DROP CBUS-S-FAILED EXIT THEN SEEN-U !
    S" done" ROT CBR.RESULT CV-STRING! IF CBUS-S-FAILED ELSE CBUS-S-OK THEN ;
: SEEN.  ( -- ) SEEN @ SEEN-U @ TYPE CR ;
\ The Corpus's revision at its owner, which a make moves on and a list
\ checks.  A make answers the Corpus's new exact state, under the keys a
\ list takes, as Library's create into a collection does.
VARIABLE CORPUS-REV  7 CORPUS-REV !
VARIABLE MK-REQ
CREATE MK-DIGEST 32 ALLOT  MK-DIGEST 32 171 FILL
: MAKE-HANDLER  ( request instance -- status )
    DROP MK-REQ ! 1 CORPUS-REV +!
    2 MK-REQ @ CBR.RESULT CV-MAP! IF CBUS-S-FAILED EXIT THEN
    K-REV 0 MK-REQ @ CBR.RESULT CV-MAP-SLOT! IF DROP CBUS-S-FAILED EXIT THEN
    CORPUS-REV @ SWAP CV-INT!
    K-DIG 1 MK-REQ @ CBR.RESULT CV-MAP-SLOT! IF DROP CBUS-S-FAILED EXIT THEN
    >R MK-DIGEST _CFM-HEX! _CFM-HEX 64 R> CV-STRING! IF CBUS-S-FAILED EXIT THEN
    CBUS-S-OK ;
: LIST-HANDLER  ( request instance -- status )
    DROP MK-REQ !
    K-REV MK-REQ @ CBR.ARGS CV-MAP-FIND ?DUP 0= IF CBUS-S-INVALID EXIT THEN
    CV-DATA@ CORPUS-REV @ <> IF CBUS-S-STALE-REVISION EXIT THEN
    S" listed" MK-REQ @ CBR.RESULT CV-STRING! IF CBUS-S-FAILED ELSE CBUS-S-OK THEN ;
CREATE OC COMP-DESC ALLOT  CREATE OC-CAPS CAP-DESC 8 * ALLOT
VARIABLE REG  VARIABLE INST
: OCAP  ( i -- cap ) CAP-DESC * OC-CAPS + ;
: READ-CAP  ( -- cap ) 0 OCAP ;   : SAVE-CAP  ( -- cap ) 1 OCAP ;
: NOTE-CAP  ( -- cap ) 2 OCAP ;   : FIND-CAP  ( -- cap ) 3 OCAP ;
: PEEK-CAP  ( -- cap ) 4 OCAP ;   : DROP-CAP  ( -- cap ) 5 OCAP ;
: MAKE-CAP  ( -- cap ) 6 OCAP ;   : LIST-CAP  ( -- cap ) 7 OCAP ;
: OCAP!  ( id-a id-u schema effects kind i -- )
    OCAP DUP CAP-DESC-INIT >R R@ CAP.KIND ! R@ CAP.EFFECTS ! R@ CAP.IN-SCHEMA !
    R@ CAP.ID-U ! R@ CAP.ID-A !  S" Test." R@ CAP.DESC-U ! R@ CAP.DESC-A !
    S-STR R@ CAP.OUT-SCHEMA !  ['] HANDLER R> CAP.HANDLER-XT ! ;
: OWNER  ( -- )
    S" test.owner.read" S-STR CAP-E-OBSERVE CAP-K-RESOURCE 0 OCAP!
    S" test.owner.save" S-STR CAP-E-MUTATE CAP-K-COMMAND 1 OCAP!
    S" test.owner.note" S-STR CAP-E-MUTATE CAP-K-COMMAND 2 OCAP!
    S" test.owner.find" S-MAP CAP-E-OBSERVE CAP-K-RESOURCE 3 OCAP!
    S" test.owner.peek" S-STR CAP-E-OBSERVE CAP-K-RESOURCE 4 OCAP!
    S" test.owner.drop" S-STR CAP-E-MUTATE CAP-K-COMMAND 5 OCAP!
    S" test.owner.make" S-MAKE CAP-E-MUTATE CAP-K-COMMAND 6 OCAP!
    ['] MAKE-HANDLER MAKE-CAP CAP.HANDLER-XT !  S-STATE MAKE-CAP CAP.OUT-SCHEMA !
    S" test.owner.list" S-MAP CAP-E-OBSERVE CAP-K-RESOURCE 7 OCAP!
    ['] LIST-HANDLER LIST-CAP CAP.HANDLER-XT !
    OC COMP-DESC-INIT S" org.akashic.test.owner" OC COMP.ID-U ! OC COMP.ID-A !
    S" 1.0.0" OC COMP.VERSION-U ! OC COMP.VERSION-A !
    0 OCAP OC COMP.CAPS-A ! 8 OC COMP.CAPS-N !
    CREG-NEW THROW REG !  OC REG @ CREG-TYPE+ THROW
    OC CINST-NEW THROW DUP INST ! REG @ CREG-INST+ THROW ;
OWNER
\ The bus, whose authority seals each run's grants.
CREATE SECRET 32 ALLOT  SECRET 32 7 FILL
VARIABLE BUS  VARIABLE TAB
REG @ 0 CBUS-NEW THROW BUS !  777 SECRET AHT-NEW THROW TAB !  TAB @ BUS @ CBUS-AUTHORITY!
\ A Practice, bytes 4, its root Context at epoch 777, and the Corpus: a
\ bound resource exact at revision 7 with a digest of bytes 171.
CREATE HD-RAW PHEAD-SIZE 7 + ALLOT  HD-RAW 7 + -8 AND CONSTANT HD
VARIABLE ROOT
HD PHEAD-INIT HD PHEAD.ID 32 4 FILL HD PHEAD.CURRENT-ROOT 32 9 FILL
777 CTX-NEW THROW ROOT !  HD ROOT @ CTX.PRACTICE !
CREATE R-RAW RREF-SIZE 7 + ALLOT  R-RAW 7 + -8 AND CONSTANT R
CREATE LC-RAW QLOC-SIZE 7 + ALLOT  LC-RAW 7 + -8 AND CONSTANT LC
CREATE DG 32 ALLOT  DG 32 171 FILL
R RREF-INIT R RREF.ID 32 3 FILL
S" org.test.owner" R 7 DG QLOC-DK-SEMANTIC-STATE S" p" LC QLOC-EXACT! THROW
\ The find operation's scope: its collection the Corpus, with the keys of
\ its exact state.
CREATE W-RAW CFSW-SIZE 7 + ALLOT  W-RAW 7 + -8 AND CONSTANT W
VARIABLE SAT  VARIABLE SU
W CFSW-INIT W CFSW-SPAN-BEGIN
K-COL K-REV K-DIG W CFSW-TERM-BEGIN  LC S" Corpus" W CFSW-RESOURCE+
W CFSW-SPAN-END SU ! SAT !
: FL-OBSERVE  ( -- flags )
    CFENTRY-F-VISIBLE CFENTRY-F-INVOKE OR CFENTRY-F-AUTO-OBSERVE OR CFENTRY-F-DISCLOSE-RESULT OR ;
: FL-REVIEW  ( -- flags )
    CFENTRY-F-VISIBLE CFENTRY-F-INVOKE OR CFENTRY-F-REVIEW-COMMIT OR CFENTRY-F-DISCLOSE-RESULT OR ;
: FL-APPROVED  ( -- flags ) FL-REVIEW CFENTRY-F-APPROVED OR ;
\ A run of the facet and a Mandate of DISPOSITION, under a child Context
\ of its own.
CREATE MD-RAW MAND-SIZE 7 + ALLOT  MD-RAW 7 + -8 AND CONSTANT MD
VARIABLE FC  VARIABLE CHILD
: ENTRY+  ( cap effects flags max -- )
    >R >R >R >R INST @ CINST.ID @ INST @ CINST.GENERATION @ R> R> R> R>
    3 ROLL CAP-ID FC @ CFACET-ADD THROW ;
: FACET  ( -- )
    5 SU @ CFACET-SCOPED-BYTES ALLOCATE THROW FC !  5 SU @ FC @ CFACET-SCOPED-INIT
    W CFSW-BYTES FC @ CFACET-SCOPE SWAP MOVE
    FC @ CFACET.ID 32 21 FILL  HD PHEAD.ID FC @ CFACET.PRACTICE-ID RID-COPY
    ROOT @ CTX.EPOCH @ FC @ CFACET.EPOCH !  1 FC @ CFACET.REVISION !
    CHILD @ CTX.ID @ FC @ CFACET.CONTEXT-ID !  CHILD @ CTX.GENERATION @ FC @ CFACET.CONTEXT-GEN !
    READ-CAP CAP-E-OBSERVE FL-OBSERVE 1024 ENTRY+
    SAVE-CAP CAP-E-MUTATE FL-APPROVED 1024 ENTRY+
    NOTE-CAP CAP-E-MUTATE FL-REVIEW 1024 ENTRY+
    FIND-CAP CAP-E-OBSERVE FL-OBSERVE 1024 ENTRY+
    SAT @ 3 FC @ CFACET-NTH CFENTRY.SCOPE-AT !  SU @ 3 FC @ CFACET-NTH CFENTRY.SCOPE-U !
    PEEK-CAP CAP-E-OBSERVE FL-OBSERVE 4 ENTRY+ ;
: RUN-OF  ( disposition -- run )
    ROOT @ CTX-CHILD-NEW THROW DUP CHILD ! CTX.FLAGS DUP @ CTX-F-ACTIVE OR SWAP !
    FACET
    MD MAND-INIT MD MAND.ID 32 22 FILL  HD PHEAD.ID MD MAND.PRACTICE-ID RID-COPY
    FC @ CFACET.ID MD MAND.INPUT-FACET-ID RID-COPY
    FC @ CFACET.ID MD MAND.DISCLOSURE-FACET-ID RID-COPY
    ROOT @ CTX.EPOCH @ MD MAND.ACTIVATION-EPOCH !  CPRINC-AGENT MD MAND.PRINCIPAL !
    CHILD @ CTX.ID @ MD MAND.CONTEXT-ID !  CHILD @ CTX.GENERATION @ MD MAND.CONTEXT-GENERATION !
    CAP-E-OBSERVE CAP-E-MUTATE OR MD MAND.EFFECTS !  MD MAND.DISPOSITION !
    600000 MD MAND.TIME-BUDGET-MS !  16 MD MAND.TOOL-BUDGET !  4096 MD MAND.DISCLOSURE-BUDGET !
    HD CHILD @ MD FC @ MRUN-NEW THROW  FC @ FREE ;
VARIABLE RUN  VARIABLE RUN2
MAND-D-COMMIT RUN-OF RUN !  MAND-D-READ-ONLY RUN-OF RUN2 !
\ The caller's own call record, bound to the run, with no caller instance.
CREATE CALL-RAW DCALL-SIZE 7 + ALLOT  CALL-RAW 7 + -8 AND CONSTANT CALL
BUS @ 0 CALL DCALL-INIT  RUN @ CALL DCALL-MANDATE! THROW
\ Its arguments, and the invocation id it names each call by.
CREATE A-RAW CV-SIZE 7 + ALLOT  A-RAW 7 + -8 AND CONSTANT A  A CV-INIT
CREATE ID 32 ALLOT
: A-TEXT  ( a u -- ) A CV-FREE A CV-INIT A CV-STRING! THROW ;
: A-QUERY  ( a u -- )
    A CV-FREE A CV-INIT 1 A CV-MAP! THROW K-QUERY 0 A CV-MAP-SLOT! THROW CV-STRING! THROW ;
: GO  ( cap run-id byte -- status )
    ID 32 ROT FILL >R >R INST @ R> A R> ID CALL DCALL-CALL ;
: PUMP  ( -- ) 1 BUS @ CBUS-PUMP DROP ;
: STATE@  ( -- state ) CALL DCALL.STATE @ ;
: REQ  ( -- request ) CALL DCALL.REQUEST @ ;
: STATUS@  ( -- status ) REQ CBR.STATUS @ ;
: TOOLS@  ( -- n ) RUN @ MRUN.TOOLS-USED @ ;
: USED@  ( -- n ) RUN @ MRUN.DISCLOSURE-USED @ ;
: CLEAR.  ( -- ) CALL DCALL-CLEAR . ;
\ The find entry of the run's facet, and the schema its call is read with.
: E-FIND  ( -- entry )
    INST @ CINST.ID @ INST @ CINST.GENERATION @ FIND-CAP RUN @ MRUN.FACET CFACET-CAP-FIND ;
VARIABLE RS
\ A second run, whose facet holds a make within an approved permission,
\ narrowed by its collection to the Corpus with no state keys, and a
\ list narrowed to the Corpus with the keys of its exact state; with a
\ call record of its own.
CREATE W3-RAW CFSW-SIZE 7 + ALLOT  W3-RAW 7 + -8 AND CONSTANT W3
VARIABLE MAT  VARIABLE MU  VARIABLE LAT  VARIABLE LU  VARIABLE CHILD3
CREATE MD3-RAW MAND-SIZE 7 + ALLOT  MD3-RAW 7 + -8 AND CONSTANT MD3
W3 CFSW-INIT
W3 CFSW-SPAN-BEGIN K-COL 0 0 0 0 W3 CFSW-TERM-BEGIN LC S" Corpus" W3 CFSW-RESOURCE+
W3 CFSW-SPAN-END MU ! MAT !
W3 CFSW-SPAN-BEGIN K-COL K-REV K-DIG W3 CFSW-TERM-BEGIN LC S" Corpus" W3 CFSW-RESOURCE+
W3 CFSW-SPAN-END LU ! LAT !
: FACET3  ( -- )
    2 W3 CFSW-BYTES NIP CFACET-SCOPED-BYTES ALLOCATE THROW FC !
    2 W3 CFSW-BYTES NIP FC @ CFACET-SCOPED-INIT
    W3 CFSW-BYTES FC @ CFACET-SCOPE SWAP MOVE
    FC @ CFACET.ID 32 23 FILL  HD PHEAD.ID FC @ CFACET.PRACTICE-ID RID-COPY
    ROOT @ CTX.EPOCH @ FC @ CFACET.EPOCH !  1 FC @ CFACET.REVISION !
    CHILD3 @ CTX.ID @ FC @ CFACET.CONTEXT-ID !  CHILD3 @ CTX.GENERATION @ FC @ CFACET.CONTEXT-GEN !
    MAKE-CAP CAP-E-MUTATE FL-APPROVED 1024 ENTRY+
    MAT @ 0 FC @ CFACET-NTH CFENTRY.SCOPE-AT !  MU @ 0 FC @ CFACET-NTH CFENTRY.SCOPE-U !
    LIST-CAP CAP-E-OBSERVE FL-OBSERVE 1024 ENTRY+
    LAT @ 1 FC @ CFACET-NTH CFENTRY.SCOPE-AT !  LU @ 1 FC @ CFACET-NTH CFENTRY.SCOPE-U ! ;
: RUN3-OF  ( -- run )
    ROOT @ CTX-CHILD-NEW THROW DUP CHILD3 ! CTX.FLAGS DUP @ CTX-F-ACTIVE OR SWAP !
    FACET3
    MD3 MAND-INIT MD3 MAND.ID 32 24 FILL  HD PHEAD.ID MD3 MAND.PRACTICE-ID RID-COPY
    FC @ CFACET.ID MD3 MAND.INPUT-FACET-ID RID-COPY
    FC @ CFACET.ID MD3 MAND.DISCLOSURE-FACET-ID RID-COPY
    ROOT @ CTX.EPOCH @ MD3 MAND.ACTIVATION-EPOCH !  CPRINC-AGENT MD3 MAND.PRINCIPAL !
    CHILD3 @ CTX.ID @ MD3 MAND.CONTEXT-ID !  CHILD3 @ CTX.GENERATION @ MD3 MAND.CONTEXT-GENERATION !
    CAP-E-OBSERVE CAP-E-MUTATE OR MD3 MAND.EFFECTS !  MAND-D-COMMIT MD3 MAND.DISPOSITION !
    600000 MD3 MAND.TIME-BUDGET-MS !  16 MD3 MAND.TOOL-BUDGET !  4096 MD3 MAND.DISCLOSURE-BUDGET !
    HD CHILD3 @ MD3 FC @ MRUN-NEW THROW  FC @ FREE ;
VARIABLE RUN3  RUN3-OF RUN3 !
CREATE CALL3-RAW DCALL-SIZE 7 + ALLOT  CALL3-RAW 7 + -8 AND CONSTANT CALL3
BUS @ 0 CALL3 DCALL-INIT  RUN3 @ CALL3 DCALL-MANDATE! THROW
: GO3  ( cap run-id byte -- status )
    ID 32 ROT FILL >R >R INST @ R> A R> ID CALL3 DCALL-CALL ;
: STATUS3@  ( -- status ) CALL3 DCALL.REQUEST @ CBR.STATUS @ ;
: CLEAR3.  ( -- ) CALL3 DCALL-CLEAR . ;
\ The revision of the Corpus in the list's view, and the run's facet revision.
: LV.  ( -- )
    INST @ CINST.ID @ INST @ CINST.GENERATION @ LIST-CAP RUN3 @ MRUN.FACET CFACET-CAP-FIND
    RUN3 @ MRUN.FACET CFENTRY-SCOPE DROP _CFS-T-VALUES _CFS-V-REVISION@ .
    RUN3 @ MRUN.FACET CFACET.REVISION @ . ;
"""

SUITE = NativeForth(("interop/delegated-call.f",),
                    prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def lines(forth, program: list[str]) -> list[str]:
    output = forth.run(program, 2_000_000_000).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


def numbers(forth, program: list[str]) -> list[list[int]]:
    return [[int(token) for token in line.split()] for line in lines(forth, program)]


def test_an_observation_is_granted_posted_completed_and_measured(forth):
    rows = numbers(forth, [
        'S" saturn" A-TEXT READ-CAP 7 11 GO . STATE@ . TOOLS@ . CALL DCALL.RESULT-RESERVED @ . CR',
        "REQ CBR.PRINCIPAL @ CPRINC-AGENT = . REQ CBR.INVOCATION-ID ID RID= . "
        "REQ CBR.HANDLE IH-VALID? . CALL DCALL.RUN-ID @ . REQ CBR.CALLER-ID @ . CR",
        "REQ CBR.MANDATE-ID MD MAND.ID RID= . REQ CBR.TARGET-ID @ INST @ CINST.ID @ = . CR",
        "PUMP STATE@ . STATUS@ . HITS @ . USED@ . CALL DCALL.RESULT-RESERVED @ . CR",
        "CLEAR. STATE@ . REQ . CALL DCALL.RUN-ID @ . TOOLS@ . USED@ . CR",
    ])
    # Granted at once, with the facet's 1,024 result bytes reserved.
    assert rows[0] == [0, 1, 1, 1024]
    assert rows[1] == [-1, -1, -1, 7, 0]
    # The request names the run's Mandate, and the target the caller found.
    assert rows[2] == [-1, -1]
    # Completed: the result "done" is 6 bytes of JSON, the rest refunded.
    assert rows[3] == [3, 0, 1, 6, 0]
    assert rows[4] == [0, 0, 0, 0, 1, 6]
    assert lines(forth, ['S" saturn" A-TEXT READ-CAP 7 11 GO DROP PUMP '
                         "REQ CBR.RESULT DUP CV-DATA@ SWAP CV-LEN@ TYPE CR CLEAR. CR"]) == ["done", "0"]


def test_an_approved_change_commits_while_a_reviewed_change_waits(forth):
    rows = numbers(forth, [
        "HITS @ RS !",
        # Within an approved permission: granted at prep, never reviewed.
        'S" draft" A-TEXT SAVE-CAP 8 12 GO . STATE@ . REQ CBR.HANDLE IH-VALID? . CR',
        "PUMP STATE@ . STATUS@ . HITS @ RS @ - . CLEAR. CR",
        # Reviewed: it waits, ungranted, until the review approves it.
        "NOTE-CAP 9 13 GO . REQ CBR.HANDLE IH-VALID? . PUMP STATE@ . "
        "CALL DCALL-ARGS-REVIEWABLE? . HITS @ RS @ - . CR",
        "-1 CALL DCALL-RESOLVE . STATE@ . REQ CBR.HANDLE IH-VALID? . "
        "PUMP STATE@ . STATUS@ . HITS @ RS @ - . CLEAR. CR",
        # Denied: it completes as denied and the owner never sees it.
        "NOTE-CAP 9 14 GO . PUMP STATE@ . 0 CALL DCALL-RESOLVE . STATE@ . "
        "STATUS@ CBUS-S-DENIED = . HITS @ RS @ - . CLEAR. CR",
    ])
    assert rows[0] == [0, 1, -1]
    assert rows[1] == [3, 0, 1, 0]
    assert rows[2] == [0, 0, 2, -1, 1]
    assert rows[3] == [0, 1, -1, 3, 0, 2, 0]
    assert rows[4] == [0, 2, 0, 3, -1, 2, 0]


def test_the_scope_is_read_left_out_and_filled_before_the_seal(forth):
    out = lines(forth, [
        "S-MAP E-FIND RUN @ MRUN.FACET CFENTRY-SCOPE-SCHEMA DUP RS ! CS.FIELD-N @ . "
        "RS @ CS.FIELDS @ DUP CSF.KEY-A @ SWAP CSF.KEY-U @ TYPE CR",
        # The caller's arguments hold the query alone, and read against the
        # schema the scope leaves; the input schema itself still needs all four.
        'S" rings" A-QUERY A RS @ CS-VALIDATE-DEEP . A S-MAP CS-VALIDATE-DEEP 0<> . RS @ FREE CR',
        "S-STR E-FIND RUN @ MRUN.FACET CFENTRY-SCOPE-SCHEMA . CR",
        "FIND-CAP 10 15 GO . PUMP STATE@ . STATUS@ . CR",
        "SEEN. CLEAR. CR",
    ])
    assert out[0] == "1 query"
    assert out[1] == "0 -1"
    # An input that is not a map, which the scope does not fill: no new schema.
    assert out[2] == "0"
    assert out[3] == "0 3 0"
    # The owner got the collection, its revision and its digest filled.
    assert json.loads(out[4]) == {"query": "rings",
                                  "collection": "akashic:resource:" + "03" * 32 + "?revision=0",
                                  "revision": 7, "digest": "ab" * 32}


def test_a_result_over_its_bound_is_suppressed_to_null(forth):
    rows = numbers(forth, [
        "USED@ RS !",
        'S" glance" A-TEXT PEEK-CAP 11 16 GO . CALL DCALL.RESULT-RESERVED @ . PUMP STATE@ . STATUS@ . CR',
        "CALL DCALL.AUDIT-FLAGS @ DCALL-AF-SUPPRESSED AND 0<> . "
        "REQ CBR.RESULT CV-TYPE@ CV-T-NULL = . USED@ RS @ - . CLEAR. CR",
    ])
    assert rows[0] == [0, 4, 3, 0]
    assert rows[1] == [-1, -1, 4, 0]


def test_refused_calls_leave_the_call_idle_and_the_budget_whole(forth):
    rows = numbers(forth, [
        "TOOLS@ RS !",
        # An operation the facet does not hold.
        "DROP-CAP 12 17 GO CBUS-S-DENIED = . STATE@ . REQ . TOOLS@ RS @ - . "
        "CALL DCALL.RESULT-RESERVED @ . CR",
        # A second call while one is in flight, and a rebinding then.
        'S" saturn" A-TEXT READ-CAP 13 18 GO . READ-CAP 13 19 GO CBUS-S-BUSY = . '
        "RUN2 @ CALL DCALL-MANDATE! CBUS-S-BUSY = . PUMP CLEAR. CR",
        # No invocation, and no target.
        "INST @ READ-CAP A 1 0 CALL DCALL-CALL CBUS-S-INVALID = . "
        "INST @ 0 A 1 ID CALL DCALL-CALL CBUS-S-NO-HANDLER = . STATE@ . TOOLS@ RS @ - . CR",
    ])
    assert rows[0] == [-1, 0, 0, 0, 0]
    assert rows[1] == [0, -1, -1, 0]
    assert rows[2] == [-1, -1, 0, 1]


def test_an_approved_change_needs_a_mandate_that_may_commit(forth):
    rows = numbers(forth, [
        "RUN2 @ CALL DCALL-MANDATE! . HITS @ RS ! CR",
        'S" draft" A-TEXT SAVE-CAP 14 20 GO CBUS-S-DENIED = . STATE@ . REQ . '
        "RUN2 @ MRUN.TOOLS-USED @ . HITS @ RS @ - . CR",
        "RUN @ CALL DCALL-MANDATE! . CR",
    ])
    assert rows[0] == [0]
    assert rows[1] == [-1, 0, 0, 0, 0]
    assert rows[2] == [0]


def test_the_facet_admits_the_flag_only_on_a_change_after_review(forth):
    rows = numbers(forth, [
        "CFENTRY-F-APPROVED CFENTRY-FLAGS-MASK AND 0<> . CR",
        "VARIABLE SF  6 CFACET-BYTES ALLOCATE THROW SF !  6 SF @ CFACET-INIT",
        "SF @ CFACET.ID 32 1 FILL  SF @ CFACET.PRACTICE-ID 32 2 FILL  1 SF @ CFACET.EPOCH !",
        "1 SF @ CFACET.CONTEXT-ID !  1 SF @ CFACET.CONTEXT-GEN !  1 SF @ CFACET.REVISION !",
        ": SF+  ( effects flags op-a op-u -- status ) >R >R >R >R 1 1 R> R> 64 R> R> SF @ CFACET-ADD ;",
        'CAP-E-MUTATE FL-APPROVED S" a.save" SF+ .',
        'CAP-E-MUTATE CFENTRY-F-INVOKE CFENTRY-F-APPROVED OR S" b.save" SF+ .',
        'CAP-E-OBSERVE FL-APPROVED S" c.read" SF+ .',
        'CAP-E-MUTATE CAP-E-DESTRUCTIVE OR FL-APPROVED S" d.erase" SF+ .',
        'CAP-E-PERSIST CAP-E-EXTERNAL OR FL-APPROVED S" e.post" SF+ .',
        'CAP-E-NAVIGATE FL-APPROVED S" f.open" SF+ . CR',
        "SF @ CFACET.COUNT @ . SF @ CFACET-VALID? . 0 SF @ CFACET-NTH CFENTRY-VALID? . SF @ FREE CR",
    ])
    assert rows[0] == [-1]
    # Accepted on a change that commits after review; refused without the
    # review flag, on an observation, and on destructive or external effects.
    assert rows[1] == [0, 1, 1, 1, 1, 0]
    assert rows[2] == [2, -1, -1]


def test_freeing_the_call_gives_the_run_back(forth):
    rows = numbers(forth, [
        "RUN @ MRUN.REFS @ . CALL DCALL-FREE RUN @ MRUN.REFS @ . CALL DCALL.MANDATE-RUN @ . "
        "CALL DCALL.REQUEST @ . CR",
    ])
    assert rows[0] == [2, 1, 0, 0]


def test_a_runs_own_change_moves_its_view_and_another_does_not(forth):
    rows = numbers(forth, [
        # The list reads the Corpus at the run's frozen view, revision 7.
        'S" all" A-QUERY LIST-CAP 20 30 GO3 . PUMP STATUS3@ . LV. CLEAR3. CR',
        # The run's own make commits, and the state its result gives moves
        # the run's view of the Corpus.
        'S" note" A-QUERY MAKE-CAP 21 31 GO3 . PUMP STATUS3@ . CORPUS-REV @ . LV. CLEAR3. CR',
        # The list after it is filled with the state the make produced.
        'S" all" A-QUERY LIST-CAP 22 32 GO3 . PUMP STATUS3@ . CLEAR3. CR',
        # Someone else changes the Corpus: the view stays, and the list is
        # refused as stale.
        '1 CORPUS-REV +! S" all" A-QUERY LIST-CAP 23 33 GO3 . PUMP '
        "STATUS3@ CBUS-S-STALE-REVISION = . LV. CLEAR3. CR",
    ])
    assert rows == [
        [0, 0, 7, 1, 0],
        [0, 0, 8, 8, 2, 0],
        [0, 0, 0],
        [0, -1, 8, 2, 0],
    ]


def test_a_call_given_up_while_its_owner_holds_it_frees_itself(forth):
    """A holder that closes while the owner holds its request, as a change
    feed holds a wait, gives the call up: the request is cancelled and
    stops naming the call, its reservation is refunded, the call is freed
    and gives its run back, and the request frees itself once its owner
    completes it, so the heap comes back whole."""

    rows = numbers(forth, [
        "VARIABLE HELD  VARIABLE DU",
        ": HOLD-HANDLER  ( request instance -- status ) DROP HELD ! CBUS-S-ACCEPTED ;",
        "' HOLD-HANDLER LIST-CAP CAP.HANDLER-XT !  HEAP-FREE-BYTES RS !",
        "RUN3 @ MRUN.DISCLOSURE-USED @ DU !",
        'S" all" A-QUERY LIST-CAP 24 34 GO3 . PUMP CALL3 DCALL.STATE @ . HELD @ 0<> . '
        "CALL3 DCALL.RESULT-RESERVED @ 0> . RUN3 @ MRUN.REFS @ . CR",
        "CALL3 DCALL-ABANDON CALL3 DCALL.STATE @ . CALL3 DCALL.REQUEST @ . "
        "CALL3 DCALL.MANDATE-RUN @ . RUN3 @ MRUN.REFS @ . "
        "RUN3 @ MRUN.DISCLOSURE-USED @ DU @ - . HELD @ CBR-CANCEL-REQUESTED? . CR",
        "CBUS-S-CANCELLED HELD @ INST @ CBUS-COMPLETE-DEFERRED . A CV-FREE "
        "HEAP-FREE-BYTES RS @ - . CR",
        "' LIST-HANDLER LIST-CAP CAP.HANDLER-XT !  RUN3 @ CALL3 DCALL-MANDATE! . CR",
    ])
    assert rows[0] == [0, 1, -1, -1, 2]
    assert rows[1] == [0, 0, 0, 1, 0, -1]
    assert rows[2] == [0, 0]
    assert rows[3] == [0]
