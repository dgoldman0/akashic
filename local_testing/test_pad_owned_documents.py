#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Pad edits a document another component keeps, and posts it (pad.f S11c).

The document's owner is the stand-in of doc_owner_fixture.py, given a
resource.replace here, published in an owner directory with a describe
word that answers the document's current version, as Library publishes
its documents' owner in Desk's.  Pad runs headless as a live instance
whose endpoint lends it that directory, the root Context, the resource
registry and the request bus, as Desk's Practice lends them, and takes
the intents it posts, as Desk's router would, for the suite to answer.

The suite checks that pad.document.edit opens the current version in a
tab of its own, named by its title, holding nothing of the owner's after
the read; that a destination's profile counts the text's characters as
UAX #29 segments text, and its bytes, and marks the text past either
limit with the error meaning; that a save replaces the document naming
the tab's version, takes a newer version whose text is the tab's (only
the document's facts moved), and refuses one whose text changed; and
that Post saves first, then asks for resource.send with the destination,
the exact version and its text, follows the delivery the owner names
until it is delivered, and says when the person refused the send.  A tab
closed with a request in flight leaves it to free itself, cancelled.  The
owner here lets no attachment go while the request bus dispatches, as
Desk's resource-owner pool refuses one, so an edit the bus runs leaves
the document's release to Pad's next tick or its service.  A host ticks
a child only while it has something to draw, so the work a tab leaves
pending asks for service, and Pad's service does it with no tick.
"""

from __future__ import annotations

import pytest

from doc_owner_fixture import DOC_OWNER
from native_forth import NativeForth


PRELUDE = DOC_OWNER + r"""
\ ---- The stand-in owner takes replaces of its one document ----
CREATE DOC-RO RCON-REPLACE-OPERANDS-SIZE ALLOT
CREATE DOC-RV RCON-REPLACE-VIEW-SIZE ALLOT
CREATE DOC-OLD QLOC-SIZE ALLOT
CREATE DOC-BUF 4096 ALLOT
VARIABLE DOC-REPLACES
\ Only the version the document now is can be replaced; the new text is
\ the next revision.
: DOC-REPLACE  ( request instance -- status )
    DROP >R 1 DOC-REPLACES +! R@ DOC-ASKER!
    R@ CBR.ARGS DOC-OWNER$ DOC-REF DOC-RO RCON-REPLACE-ARGS@ RCON-S-OK <> IF
        R> DROP CBUS-S-INVALID EXIT
    THEN
    DOC-RO RCONRO.LOCATOR DOC-LOC QLOC= 0= IF R> DROP CBUS-S-STALE-REVISION EXIT THEN
    DOC-LOC DOC-OLD QLOC-COPY DROP
    DOC-RO RCONRO-CONTENT$ DUP >R DOC-BUF SWAP CMOVE
    DOC-BUF R> DOC-REV @ 1+ DOC!
    DOC-RV RCON-REPLACE-VIEW-INIT
    DOC-OLD DOC-RV RCONRV.OLD-LOCATOR !
    DOC-LOC DOC-RV RCONRV.NEW-LOCATOR !
    DOC-DIGEST DOC-RV RCONRV.CONTENT-DIGEST !
    DOC-RV R> CBR.RESULT DOC-WS RCON-REPLACE-RESULT! DOC-STATUS ;
CREATE DOC-CAPS3 CAP-DESC 3 * ALLOT
DOC-CAPS DOC-CAPS3 CAP-DESC 2 * MOVE
' DOC-REPLACE CAP-F-NEEDS-TARGET DOC-CC RCON-CAP-CONFIG-INIT THROW
DOC-CC DOC-CAPS3 CAP-DESC 2 * + DOC-CW RCON-REPLACE-CAP! THROW
DOC-CAPS3 DOC-DESC COMP.CAPS-A !  3 DOC-DESC COMP.CAPS-N !
\ The owner lets no attachment go while the request bus dispatches, as
\ the resource-owner pool refuses a final release then.
: POOL-QUIET  ( token root -- status )
    2DROP CBUS-DISPATCHING? IF RACQ-S-RELEASE-FAILED ELSE RACQ-S-OK THEN ;
' POOL-QUIET DOC-ROOT RACQ.ROOT-QUIESCENT-XT !
\ XT run as the request bus runs a handler: its dispatch guard held, one
\ dispatch deep.
: AS-DISPATCHED  ( i*x xt -- j*x )
    1 _CBUS-DISPATCH-DEPTH +!  _CBUS-DISPATCH-GUARD WITH-GUARD
    -1 _CBUS-DISPATCH-DEPTH +! ;

\ ---- The owner directory, with the owner published in it ----
CREATE OWN ROWN-SIZE ALLOT  REG OWN ROWN-INIT
\ The document's current version, as Library's describe word answers.
: DOC-NOW  ( locator root result -- status )
    NIP SWAP QLOC.REF RREF.ID DOC-REF RREF.ID RID= 0= IF DROP 1 EXIT THEN
    DOC-LOC SWAP QLOC-COPY ;
DOC-OWNER$ DOC-ROOT ' RACQ-ATTACH DOC-INST OWN ROWN-PUBLISH THROW
DOC-OWNER$ ' DOC-NOW DOC-INST OWN ROWN-DESCRIBER! THROW

\ ---- Pad, a live instance whose endpoint lends it Desk's services ----
_PAD-COMP-SETUP
PAD-COMP-DESC CINST-NEW THROW CONSTANT PAD-INST
CREATE PEP IENDPOINT-SIZE ALLOT  PEP IENDPOINT-INIT
: T-SERVICE  ( id-a id-u caller context -- service | 0 )
    2DROP
    2DUP S" org.akashic.runtime.resource-owners" STR-STR= IF 2DROP OWN EXIT THEN
    2DUP S" org.akashic.runtime.context" STR-STR= IF 2DROP ROOT @ EXIT THEN
    2DUP S" org.akashic.runtime.resource-registry" STR-STR= IF 2DROP RRG EXIT THEN
    2DUP S" org.akashic.interop.request-bus" STR-STR= IF 2DROP BUS EXIT THEN
    2DROP 0 ;
\ The last intent Pad posted, which the suite answers as Desk's router
\ and the destination's owner would.
CREATE T-ID 32 ALLOT  VARIABLE T-ID-U  VARIABLE T-REQ
: T-INTENT  ( id-a id-u request context -- status )
    DROP T-REQ ! 32 MIN DUP T-ID-U ! T-ID SWAP CMOVE CBUS-S-OK ;
' T-SERVICE PEP IEND.SERVICE-XT !  ' T-INTENT PEP IEND.INTENT-XT !
PEP PAD-INST CINST.ENDPOINT !
: T-ID$  ( -- a u ) T-ID T-ID-U @ ;
\ Answers the last intent with STATUS: its callback runs.
: T-ANSWER  ( status -- )
    T-REQ @ CBR.STATUS ! T-REQ @ DUP CBR.COMPLETE-XT @ EXECUTE ;

\ A Pad over one untitled document, its editor 40 columns wide, asking
\ for no service.
: FRESH  ( -- )
    PAD-INST _PAD-ACTIVATE
    PAD-INST CINST-STATE _PAD-STATE-SIZE 0 FILL
    _PAD-INIT-BUF-TABLE _PAD-OUTPUT-INIT
    80 20 SCR-NEW SCR-USE
    0 0 10 40 RGN-NEW _PAD-DUMMY-BUF _PAD-DUMMY-CAP TXTA-NEW _PAD-TXTA !
    ['] _PAD-ON-CHANGE _PAD-TXTA @ TXTA-ON-CHANGE
    _PAD-BUF-OPEN DROP
    0 DOC-REPLACES ! 0 DOC-SNAPSHOTS ! 0 DOC-DESCRIBES ! 0 T-REQ ! 0 T-ID-U !
    0 PAD-INST CINST-SERVICE! ;
: TOAST$  ( -- a u ) _ASHELL-TOAST-MSG 2@ ;
: TEXT$  ( -- a u ) _PAD-TEXT-WHOLE _PAD-TEXT-DONE ;
: TAB-NAME$  ( -- a u ) _PAD-ACTIVE @ _PAD-BUF-LABEL ;
: MARK@  ( -- off ) _PAD-TXTA @ _TXTA-O-MARK-FROM + @ ;
: DOCB  ( -- block ) _PAD-ACTIVE-DOC ;
: TYPE-IN  ( a u -- ) _PAD-TXTA @ TXTA-INS-STR ;
\ Typing at the start of the text, or at its end.
: AT-START  ( -- ) 0 _PAD-TXTA @ TXTA-CURSOR! ;
: AT-END  ( -- ) 1000000 _PAD-TXTA @ TXTA-CURSOR! ;
CREATE TMP-LOC QLOC-SIZE ALLOT

\ ---- The texts ----
: HELLO$  ( -- a u ) S" Hello there" ;
: OTHER$  ( -- a u ) S" Somebody else's words" ;
\ e and a combining acute; a family of four joined by ZWJs; a CR LF; two
\ flags of two regional indicators each; then plain letters.
CREATE MIXED 64 ALLOT  VARIABLE MIXED-U
: M,  ( byte -- ) MIXED MIXED-U @ + C! 1 MIXED-U +! ;
: MIXED$  ( -- a u ) MIXED MIXED-U @ ;
0 MIXED-U !
CHAR e M, 0xCC M, 0x81 M,
0xF0 M, 0x9F M, 0x91 M, 0xA8 M,  0xE2 M, 0x80 M, 0x8D M,
0xF0 M, 0x9F M, 0x91 M, 0xA9 M,  0xE2 M, 0x80 M, 0x8D M,
0xF0 M, 0x9F M, 0x91 M, 0xA7 M,  0xE2 M, 0x80 M, 0x8D M,
0xF0 M, 0x9F M, 0x91 M, 0xA6 M,
13 M, 10 M,
0xF0 M, 0x9F M, 0x87 M, 0xAB M,  0xF0 M, 0x9F M, 0x87 M, 0xB7 M,
0xF0 M, 0x9F M, 0x87 M, 0xAE M,  0xF0 M, 0x9F M, 0x87 M, 0xB9 M,
CHAR a M, CHAR b M,

\ ---- An edit's request: the document, for a destination or none ----
CBR-NEW THROW CONSTANT EDIT-REQ
CREATE DEST-REF RREF-SIZE ALLOT  DEST-REF RREF-INIT  DEST-REF RREF.ID 32 9 FILL
CREATE DEST-LOC QLOC-SIZE ALLOT
S" org.akashic.test.destinations" DEST-REF DEST-LOC QLOC-IDENTITY! THROW
: SLOT  ( map key-a key-u index -- map child ) 3 PICK CV-MAP-SLOT! THROW ;
\ The edit, for a destination labelled Test that takes GMAX characters
\ and BMAX bytes, or, with GMAX 0, for none.
: EDIT-ARGS!  ( gmax bmax -- )
    EDIT-REQ CBR.ARGS DUP CV-FREE 2 OVER CV-MAP! THROW
    S" resource" 0 SLOT DOC-LOC SWAP QLOC-VALUE! THROW
    S" profile" 1 SLOT
    3 PICK 0= IF CV-NULL! DROP 2DROP EXIT THEN
    4 OVER CV-MAP! THROW
    S" label" 0 SLOT >R S" Test" R> CV-STRING! THROW
    S" destination" 1 SLOT DEST-LOC SWAP QLOC-VALUE! THROW
    S" graphemes" 2 SLOT 4 PICK SWAP CV-INT!
    S" bytes" 3 SLOT 3 PICK SWAP CV-INT!
    2DROP 2DROP ;
: EDIT  ( gmax bmax -- status )
    EDIT-ARGS! EDIT-REQ PAD-INST _PAD-CAP-EDIT-HANDLER ;
: EDIT-RUN  ( -- status ) EDIT-REQ PAD-INST _PAD-CAP-EDIT-HANDLER ;
\ The edit as the request bus dispatches it.
: EDIT-DISPATCHED  ( gmax bmax -- status ) EDIT-ARGS! ['] EDIT-RUN AS-DISPATCHED ;

\ ---- What a send asked for ----
: ARG  ( key-a key-u -- value ) T-REQ @ CBR.ARGS CV-MAP-FIND ;
CREATE HEXD 64 ALLOT
\ The answer of a send the owner took: its delivery, a locator of the
\ owner's naming the attempt.
CREATE DLV-REF RREF-SIZE ALLOT  DLV-REF RREF-INIT  DLV-REF RREF.ID 32 5 FILL
CREATE DLV-LOC QLOC-SIZE ALLOT
S" org.akashic.test.destinations" DLV-REF DLV-LOC QLOC-IDENTITY! THROW
: TOOK  ( -- )
    T-REQ @ CBR.RESULT DUP CV-FREE 1 OVER CV-MAP! THROW
    S" delivery" 0 SLOT DLV-LOC SWAP QLOC-VALUE! THROW DROP
    CBUS-S-OK T-ANSWER ;
\ The answer to a delivery.read: the delivery's STATE.
: STATE!  ( a u -- )
    T-REQ @ CBR.RESULT DUP CV-FREE 1 OVER CV-MAP! THROW
    S" state" 0 SLOT NIP CV-STRING! THROW
    CBUS-S-OK T-ANSWER ;
\ Or failed, for the owner's REASON.
: FAILED!  ( reason-a reason-u -- )
    T-REQ @ CBR.RESULT DUP CV-FREE 2 OVER CV-MAP! THROW
    S" state" 0 SLOT >R S" failed" R> CV-STRING! THROW
    S" reason" 1 SLOT NIP CV-STRING! THROW
    CBUS-S-OK T-ANSWER ;
"""

SUITE = NativeForth(
    ("tui/applets/pad/pad.f", "interop/authority.f"),
    prelude=tuple(PRELUDE.strip().splitlines()),
    external_size=32 << 20,
    load_steps=3_000_000_000,
)


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def run(forth, lines: list[str]) -> list[str]:
    output = forth.run(lines, 2_000_000_000).decode("latin-1")
    assert "??" not in output and "not found" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


def test_an_edit_opens_the_current_version_in_a_tab_of_its_own(forth):
    rows = run(forth, [
        "FRESH HELLO$ 1 DOC!",
        # No profile: a plain tab, named by the title, holding nothing of
        # the owner's after the read.
        "0 0 EDIT . DOCB 0<> . TEXT$ TYPE SPACE TAB-NAME$ TYPE CR",
        "DOC-HELD @ . DOC-SNAPSHOTS @ . DOCB _PDS.PROFILE @ . MARK@ . "
        "_PAD-BUF-CNT @ . DOCB _PDS.LOC QLOC.DOMAIN-REVISION @ . CR",
        # The same document again brings its tab forward.
        "0 0 EDIT . _PAD-BUF-CNT @ . DOC-SNAPSHOTS @ . CR",
        # pad.document.active names it by its semantic reference.
        "EDIT-REQ CBR.RESULT _PAD-ACTIVE-RESOURCE! . "
        "EDIT-REQ CBR.RESULT TMP-LOC IRES-RREF@ . TMP-LOC RREF.ID DOC-REF RREF.ID RID= . CR",
    ])
    assert rows == [
        "0 -1 Hello there Field notes",
        "0 1 0 -1 2 1",
        "0 2 1",
        "0 0 -1",
    ]


def test_an_edit_the_bus_dispatches_leaves_the_release_to_the_tick(forth):
    """Desk's request bus runs pad.document.edit within a dispatch, during
    which the owner lets no attachment go.  The tab opens with the text,
    and the document stays attached until Pad's next tick lets it go; a
    tab closed within a dispatch keeps its block until then too."""
    rows = run(forth, [
        "FRESH HELLO$ 1 DOC! DOC-HELD @ . 300 3000 EDIT-DISPATCHED . "
        "DOCB _PDS.ATTACHED @ . DOC-HELD @ . TEXT$ TYPE CR",
        "_PAD-DOC-TICK DOCB _PDS.ATTACHED @ . DOC-HELD @ . CR",
        "FRESH HELLO$ 2 DOC! 300 3000 EDIT-DISPATCHED . DOC-HELD @ . "
        "_PAD-ACTIVE @ ' _PAD-BUF-CLOSE AS-DISPATCHED "
        "DOC-HELD @ . _PAD-DOC-RETIRING @ 0<> . CR",
        "_PAD-DOC-TICK DOC-HELD @ . _PAD-DOC-RETIRING @ . CR",
    ])
    assert rows == [
        "0 0 -1 1 Hello there",
        "0 0",
        "0 1 1 -1",
        "0 0",
    ]


def test_pending_work_asks_for_service_which_does_it_with_no_tick(forth):
    """A host ticks a child only while it has something to draw, so the
    work a tab leaves pending asks for service, which does it while Pad
    has nothing else to do: the release an edit the bus ran left due, of
    an open tab or a closed one; the answer to a send, after which the
    service asks after the delivery; and the delivery's answers, asked
    after again when it is time, until the post is posted.  Pad then asks
    for no service, and the service leaves an instance that asks for none
    alone."""
    rows = run(forth, [
        # The release an edit the bus ran left due, made with no tick.
        "FRESH HELLO$ 1 DOC! PAD-INST CINST-SERVICE? . 300 3000 EDIT-DISPATCHED . "
        "DOCB _PDS.ATTACHED @ . DOC-HELD @ . PAD-INST CINST-SERVICE? . CR",
        "PAD-INST PAD-SERVICE-CB . DOCB _PDS.ATTACHED @ . DOC-HELD @ . "
        "PAD-INST CINST-SERVICE? . PAD-INST PAD-SERVICE-CB . CR",
        # A tab closed within the dispatch: its block waits for the service.
        "FRESH HELLO$ 2 DOC! 300 3000 EDIT-DISPATCHED . "
        "_PAD-ACTIVE @ ' _PAD-BUF-CLOSE AS-DISPATCHED "
        "DOC-HELD @ . _PAD-DOC-RETIRING @ 0<> . PAD-INST CINST-SERVICE? . CR",
        "PAD-INST PAD-SERVICE-CB . DOC-HELD @ . _PAD-DOC-RETIRING @ . "
        "PAD-INST CINST-SERVICE? . CR",
        # A post: the send's answer, then the delivery's, with no tick.
        "FRESH HELLO$ 1 DOC! 300 3000 EDIT . AT-START S\" Hi! \" TYPE-IN "
        "0 _PAD-DO-POST PAD-INST CINST-SERVICE? . T-ID$ TYPE CR",
        "TOOK PAD-INST PAD-SERVICE-CB . DOCB _PDS.PHASE @ . T-ID$ TYPE CR",
        "S\" sending\" STATE! PAD-INST PAD-SERVICE-CB . PAD-INST PAD-SERVICE-CB . "
        "PAD-INST CINST-SERVICE? . DOCB _PDS-NOTE$ TYPE CR",
        "0 DOCB _PDS.POLL-AT ! PAD-INST PAD-SERVICE-CB . DOCB _PDS.SEND-REQ @ 0<> . "
        "S\" delivered\" STATE! PAD-INST PAD-SERVICE-CB . "
        "DOCB _PDS-NOTE$ TYPE SPACE PAD-INST CINST-SERVICE? . CR",
    ])
    assert rows == [
        "0 0 -1 1 -1",
        "0 0 0 0 0",
        "0 1 -1 -1",
        "0 0 0 0",
        "0 -1 resource.send",
        "-1 2 delivery.read",
        "-1 0 -1 sending",
        "-1 -1 -1 posted 0",
    ]


def test_a_profile_counts_characters_and_marks_the_text_past_a_limit(forth):
    rows = run(forth, [
        "FRESH MIXED$ 1 DOC!",
        # Seven characters in 48 bytes: e and its accent, the family, CR LF,
        # two flags, a and b.
        "300 3000 EDIT . DOCB _PDS.COUNT @ . DOCB _PDS.BYTES @ . "
        "DOCB _PDS.LIMIT-AT @ . MARK@ . CR",
        # Five characters taken: the mark starts at the sixth, a, at byte
        # 46.
        "5 3000 EDIT . DOCB _PDS.LIMIT-AT @ . MARK@ . DOCB _PDS-LABEL$ TYPE CR",
        # 30 bytes taken: the CR LF ends at them, the first flag past them,
        # so the mark starts at the flag.
        "300 30 EDIT . DOCB _PDS.LIMIT-AT @ . MARK@ . CR",
        # Typed text past the limit is marked as it is typed.
        "FRESH HELLO$ 1 DOC! 12 3000 EDIT . MARK@ . "
        "AT-END S\" !!\" TYPE-IN DOCB _PDS.COUNT @ . MARK@ . CR",
    ])
    assert rows == [
        "0 7 48 -1 -1",
        "0 46 46 Test",
        "0 30 30",
        "0 -1 13 12",
    ]


def test_a_save_replaces_the_tabs_version_through_its_owner(forth):
    rows = run(forth, [
        "FRESH HELLO$ 1 DOC! 0 0 EDIT .",
        "AT-START S\" Well, \" TYPE-IN 0 _PAD-DO-SAVE DOC-REPLACES @ . DOC-REV @ . "
        "DOC-A @ DOC-U @ TYPE SPACE DOCB _PDS.LOC QLOC.DOMAIN-REVISION @ . "
        "_PAD-ACTIVE @ _PAD-BUF-ENTRY _PBE-DIRTY + @ . DOC-HELD @ . CR",
        # Only the document's facts moved: the save takes the newer version.
        "DOC-A @ DOC-U @ 5 DOC! AT-START S\" Oh. \" TYPE-IN 0 _PAD-DO-SAVE DOC-REPLACES @ . "
        "DOC-REV @ . DOCB _PDS.STALE @ . CR",
        # Its text changed elsewhere: refused, and said so.
        "OTHER$ 9 DOC! S\" x\" TYPE-IN 0 _PAD-DO-SAVE DOC-REPLACES @ . "
        "DOCB _PDS.STALE @ . TOAST$ TYPE CR",
    ])
    assert rows == [
        "0 1 2 Well, Hello there 2 0 0",
        "2 6 0",
        "2 -1 changed elsewhere; reload before saving",
    ]


def test_post_saves_then_asks_for_the_send_and_follows_the_delivery(forth):
    rows = run(forth, [
        "FRESH HELLO$ 1 DOC! 300 3000 EDIT . AT-START S\" Hi! \" TYPE-IN CR",
        # Post saves first, then asks for resource.send.
        "0 _PAD-DO-POST DOC-REPLACES @ . T-ID$ TYPE SPACE "
        "DOCB _PDS.PHASE @ . DOCB _PDS-NOTE$ TYPE CR",
        "T-REQ @ CBR.PRINCIPAL @ CPRINC-USER = . "
        "S\" destination\" ARG TMP-LOC QLOC-VALUE@ DROP "
        "S\" content\" ARG DUP CV-DATA@ SWAP CV-LEN@ TYPE SPACE "
        "S\" domain_revision\" ARG CV-DATA@ . "
        "S\" content_digest\" ARG DUP CV-DATA@ SWAP CV-LEN@ "
        "DOC-DIGEST HEXD SHA3-256->HEX HEXD SWAP COMPARE . CR",
        # The owner took it: the tab follows its delivery at once.
        "TOOK _PAD-DOC-TICK T-ID$ TYPE SPACE DOCB _PDS.PHASE @ . "
        "T-REQ @ CBR.ARGS TMP-LOC QLOC-VALUE@ . TMP-LOC DLV-LOC QLOC= . CR",
        "S\" sending\" STATE! _PAD-DOC-TICK DOCB _PDS.PHASE @ . "
        "DOCB _PDS.SEND-REQ @ . DOCB _PDS.POLL-AT @ MS@ > . CR",
        "0 DOCB _PDS.POLL-AT ! _PAD-DOC-TICK S\" delivered\" STATE! _PAD-DOC-TICK "
        "DOCB _PDS.PHASE @ . DOCB _PDS-NOTE$ TYPE CR",
    ])
    assert rows == [
        "0",
        "1 resource.send 1 in review",
        "-1 Hi! Hello there 2 0",
        "delivery.read 2 0 -1",
        "2 0 -1",
        "0 posted",
    ]


def test_a_post_says_the_owners_words_on_its_way_and_why_it_failed(forth):
    """A state on the way other than queued or sending the tab says in the
    owner's words, here while the post's mentions are looked up; a failure
    with the owner's reason, the tab says with it; and a delivery the owner
    does not hold, as a post dropped before it went out, was never sent."""
    rows = run(forth, [
        "FRESH HELLO$ 1 DOC! 300 3000 EDIT . AT-START S\" Hi! \" TYPE-IN "
        "0 _PAD-DO-POST TOOK _PAD-DOC-TICK CR",
        "S\" looking up mentions\" STATE! _PAD-DOC-TICK DOCB _PDS.PHASE @ . "
        "DOCB _PDS-NOTE$ TYPE CR",
        "0 DOCB _PDS.POLL-AT ! _PAD-DOC-TICK "
        "S\" @bob.example.com names no account\" FAILED! _PAD-DOC-TICK "
        "DOCB _PDS.PHASE @ . DOCB _PDS-NOTE$ TYPE CR",
        "0 _PAD-DO-POST TOOK _PAD-DOC-TICK CBUS-S-NOT-FOUND T-ANSWER _PAD-DOC-TICK "
        "DOCB _PDS.PHASE @ . DOCB _PDS-NOTE$ TYPE CR",
    ])
    assert rows == [
        "0",
        "2 looking up mentions",
        "0 not posted: @bob.example.com names no account",
        "0 not sent",
    ]


def test_post_is_refused_past_a_limit_and_says_when_the_person_refused(forth):
    rows = run(forth, [
        "FRESH HELLO$ 1 DOC! 5 3000 EDIT . 0 _PAD-DO-POST T-REQ @ . TOAST$ TYPE CR",
        "300 3000 EDIT . 0 _PAD-DO-POST CBUS-S-DENIED T-ANSWER _PAD-DOC-TICK "
        "DOCB _PDS.PHASE @ . DOCB _PDS-NOTE$ TYPE CR",
        # Closed with its request in flight: the request frees itself,
        # cancelled, when its holder completes it.
        "0 _PAD-DO-POST T-REQ @ DUP CBR-CANCEL-REQUESTED? . "
        "_PAD-ACTIVE @ _PAD-BUF-CLOSE DUP CBR-CANCEL-REQUESTED? . "
        "DUP CBR.COMPLETE-XT @ ' CBR-FREE = . CBR.COMPLETE-DATA @ . CR",
    ])
    assert rows == [
        "0 0 The text passes what the destination takes",
        "0 0 not sent",
        "0 -1 -1 0",
    ]


def test_unbounded_destination_profile_takes_zero_limits_and_posts(forth):
    rows = run(forth, [
        ": UNBOUNDED-EDIT  ( -- status )",
        "    EDIT-REQ CBR.ARGS DUP CV-FREE 2 OVER CV-MAP! THROW",
        '    S" resource" 0 SLOT DOC-LOC SWAP QLOC-VALUE! THROW',
        '    S" profile" 1 SLOT 4 OVER CV-MAP! THROW',
        '    S" label" 0 SLOT >R S" Website" R> CV-STRING! THROW',
        '    S" destination" 1 SLOT DEST-LOC SWAP QLOC-VALUE! THROW',
        '    S" graphemes" 2 SLOT 0 SWAP CV-INT!',
        '    S" bytes" 3 SLOT 0 SWAP CV-INT! 2DROP',
        "    EDIT-REQ PAD-INST _PAD-CAP-EDIT-HANDLER ;",
        "FRESH HELLO$ 1 DOC! UNBOUNDED-EDIT . DOCB _PDS.COUNT @ . "
        "DOCB _PDS.LIMIT-AT @ . MARK@ . CR",
        "0 _PAD-DO-POST T-ID$ TYPE SPACE DOCB _PDS.PHASE @ . CR",
        "TOOK _PAD-DOC-TICK S\" delivered\" STATE! _PAD-DOC-TICK "
        "DOCB _PDS.PHASE @ . DOCB _PDS-NOTE$ TYPE CR",
    ])
    assert rows == [
        "0 11 -1 -1",
        "resource.send 1",
        "0 posted",
    ]
