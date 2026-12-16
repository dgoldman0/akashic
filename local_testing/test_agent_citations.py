#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The Agent's citations come from the exact reads its run received.

The Agent's runtime runs the scripted provider in the native simulator
over the realize suite's RAM volume (test_library_realize.py), where
Library's realize word makes three collections: corpus, of a Markdown
file's capture and a PDF's text capture whose page lines mark its three
pages; summaries, empty; and private, of one capture.  Library's resident
opens over the store, its instance registered, so the bus brings each tool
call to Library's own handler, as Desk's does.  The bus holds an authority,
so every call needs the run's grant, and each run's authority is compiled
as Desk's authority service compiles Study's: library.document.query and
library.document.read within corpus and summaries, with the keys of their
exact state, and library.document.create within summaries, after review.

The suite checks that a run's exact reads reach the model numbered, each
as {"source":N,"result":...} whose bytes the run's disclosure counts; that
the corpus lists its captures for the run, and that a listing, which names
no exact version, reaches the model unnumbered and is no source; that
a reply citing [1] and a PDF capture's page [2, p. 2] gets a SOURCES card
naming each one's title, domain revision, page and resource from those
reads, and says of [3] that it names no source the run read and of
[2, p. 9] that its source marks no such page; that a read naming another
collection is refused by the scope, so nothing is read and a citation of
it names nothing; that a summary saved through library.document.create is
reviewed with its lineage filled with the exact versions its content
cites, commits once, and joins summaries with those derived-from facts;
that content citing a source the run never read is refused before review,
the transcript saying why and Library unchanged; that the create is shown
without its lineage, which a model cannot supply; and that a run's sources
are its own.  Every fixture is synthetic, and no key is real.
"""

from __future__ import annotations

import hashlib
import json
import re

import pytest

from akashic_path import AKASHIC_ROOT
from native_forth import NativeForth
from test_library_realize import CAPTURE, COLLECTION, PRELUDE as REALIZE_PRELUDE, derived

SAMPLE_PDF = AKASHIC_ROOT / "assets" / "samples" / "desktop" / "sample.pdf"
MOONS = b"# Moons\n\nThe Moon formed early, from a collision."
DIARY = b"Not for the corpus."

PRELUDE = REALIZE_PRELUDE + r"""
: N.  ( n -- ) NUM>STR TYPE ;
S" cite" TV @ VFS-MKDIR DROP
S" private" TV @ VFS-MKDIR DROP
\ Library, and its resident's instance in the registry, so the bus brings a
\ request there as Desk's does once it registered the instance.
_LIBRARY-APPLET-COMP-SETUP
VARIABLE REG  VARIABLE BUS  VARIABLE FI  VARIABLE TAB
CREG-NEW THROW REG !
LIBRARY-APPLET-COMP-DESC REG @ CREG-TYPE+ THROW
LIBRARY-APPLET-COMP-DESC CINST-NEW THROW DUP FI ! REG @ CREG-INST+ THROW
CREATE SECRET 32 ALLOT  SECRET 32 7 FILL
REG @ 0 CBUS-NEW THROW BUS !  777 SECRET AHT-NEW THROW TAB !  TAB @ BUS @ CBUS-AUTHORITY!
CREATE ACT-RAW RACT-SIZE 7 + ALLOT  ACT-RAW 7 + -8 AND CONSTANT ACT
VARIABLE ST
: T-RESIDENT  ( -- )
    ACT RACT-SIZE 0 FILL  T-SET @ ACT RACT.STORE !  FI @ ACT RACT.INSTANCE !
    LIBRARY-RESIDENT RES.STATE-SIZE @ DUP ALLOCATE THROW DUP ST ! SWAP 0 FILL
    ACT ST @ LIBRARY-RESIDENT RES-OPEN . CR ;
: T-RT  ( -- runtime ) ST @ _LBR.RUNTIME @ ;
: T-SVC  ( -- service work ) T-RT LIBRARY-RUNTIME-SERVICE T-RT LIBRARY-RUNTIME-SERVICE-WORK ;
: T-GEN  ( -- generation ) T-RT LIBRARY-RUNTIME-SERVICE-WORK LIBRARY-SERVICE-LOGICAL-GENERATION@ ;
\ The collections' identities, which the host writes.
CREATE CORPUS-ID 32 ALLOT  CREATE SUMMARIES-ID 32 ALLOT
CREATE CREF-RAW RREF-SIZE 7 + ALLOT  CREF-RAW 7 + -8 AND CONSTANT CREF
\ The collection whose identity is at ID: its member count and revision.
: T-READ-COLL  ( id -- )
    RD LIBRARY-COLLECTION-READ-REQUEST-INIT
    RD LSCRR.RID RID-COPY COL RD LSCRR.RESULT !
    RD T-SVC LIBRARY-SERVICE-READ-COLLECTION THROW ;
: T-COLL.  ( id -- ) T-READ-COLL COL LIBPAC.MEMBER-N @ N. SPACE COL LIBPAC.REVISION @ N. CR ;
\ The exact locator of the collection whose identity is at ID, into LOC.
: T-EXACT  ( id loc -- )
    >R DUP T-READ-COLL CREF RREF-INIT CREF RREF.ID RID-COPY
    S" org.akashic.library" CREF COL LIBPAC.REVISION @ COL LIBPAC.REQUEST-SEAL
    QLOC-DK-SEMANTIC-STATE S" org.akashic.library.collection-seal.v1" R> QLOC-EXACT! THROW ;
\ The document whose identity is DOC-ID: its title and its lineage's facts.
: T-DOC.  ( -- )
    DQ LIBRARY-DOCUMENT-READ-REQUEST-INIT DOC-ID DQ LSDQR.RID RID-COPY
    ENT DQ LSDQR.ENTRY ! DSC DQ LSDQR.DESCRIPTOR !
    DQ T-SVC LIBRARY-SERVICE-READ-CURRENT N. SPACE
    ENT LIBE.LINEAGE-N @ N. SPACE ENT LIBE-TITLE$ TYPE CR ;

\ The Agent: the scripted provider's runtime over a gateway of the
\ registry and the bus, its conversation stored on the volume.
VARIABLE RT  VARIABLE GW
SCRIPTED-PROVIDER-NEW THROW ARUNTIME-NEW THROW RT !
REG @ BUS @ 0 ATOOLG-NEW THROW GW !  GW @ RT @ ARUNTIME-TOOL-GATEWAY!
TV-PLACE AVFSSTORE-NEW THROW RT @ ARUNTIME-CONVERSATION-STORE! DROP

\ The Practice, bytes 4, its root Context at epoch 777, the bus authority's.
CREATE HD-RAW PHEAD-SIZE 7 + ALLOT  HD-RAW 7 + -8 AND CONSTANT HD
VARIABLE ROOT  VARIABLE CHILD
HD PHEAD-INIT HD PHEAD.ID 32 4 FILL HD PHEAD.CURRENT-ROOT 32 9 FILL
777 CTX-NEW THROW ROOT !  HD ROOT @ CTX.PRACTICE !
\ Each run's scopes, as Desk's authority service writes Study's: query and
\ read within corpus and summaries at their exact state now, with the keys
\ of that state; create within summaries.
CREATE LOC1-RAW QLOC-SIZE 7 + ALLOT  LOC1-RAW 7 + -8 AND CONSTANT LOC1
CREATE LOC2-RAW QLOC-SIZE 7 + ALLOT  LOC2-RAW 7 + -8 AND CONSTANT LOC2
CREATE W-RAW CFSW-SIZE 7 + ALLOT  W-RAW 7 + -8 AND CONSTANT W
VARIABLE QAT  VARIABLE QU  VARIABLE RAT  VARIABLE RU  VARIABLE CAT  VARIABLE CU
: K-COL  ( -- a u ) S" collection" ;
: K-REV  ( -- a u ) S" collection_domain_revision" ;
: K-DIG  ( -- a u ) S" request_digest" ;
: BOTH  ( -- ) LOC1 S" Corpus" W CFSW-RESOURCE+  LOC2 S" Summaries" W CFSW-RESOURCE+ ;
: SPANS  ( -- )
    CORPUS-ID LOC1 T-EXACT  SUMMARIES-ID LOC2 T-EXACT
    W CFSW-INIT
    W CFSW-SPAN-BEGIN K-COL K-REV K-DIG W CFSW-TERM-BEGIN BOTH W CFSW-SPAN-END QU ! QAT !
    W CFSW-SPAN-BEGIN K-COL K-REV K-DIG W CFSW-TERM-BEGIN BOTH W CFSW-SPAN-END RU ! RAT !
    W CFSW-SPAN-BEGIN K-COL 0 0 0 0 W CFSW-TERM-BEGIN LOC2 S" Summaries" W CFSW-RESOURCE+
    W CFSW-SPAN-END CU ! CAT ! ;
VARIABLE FS
: FL-OBSERVE  ( -- flags )
    CFENTRY-F-VISIBLE CFENTRY-F-INVOKE OR CFENTRY-F-AUTO-OBSERVE OR CFENTRY-F-DISCLOSE-RESULT OR ;
: FL-REVIEW  ( -- flags )
    CFENTRY-F-VISIBLE CFENTRY-F-INVOKE OR CFENTRY-F-REVIEW-COMMIT OR CFENTRY-F-DISCLOSE-RESULT OR ;
: ENTRY+  ( cap effects flags max -- )
    >R >R >R >R FI @ CINST.ID @ FI @ CINST.GENERATION @ R> R> R> R>
    3 ROLL CAP-ID FS @ CFACET-ADD THROW ;
: SPAN!  ( at u index -- ) FS @ CFACET-NTH TUCK CFENTRY.SCOPE-U ! CFENTRY.SCOPE-AT ! ;
: FACET  ( -- )
    SPANS
    3 W CFSW-BYTES NIP CFACET-SCOPED-BYTES ALLOCATE THROW FS !
    3 W CFSW-BYTES NIP FS @ CFACET-SCOPED-INIT
    W CFSW-BYTES FS @ CFACET-SCOPE SWAP MOVE  W CFSW-FREE
    FS @ CFACET.ID 32 21 FILL  HD PHEAD.ID FS @ CFACET.PRACTICE-ID RID-COPY
    ROOT @ CTX.EPOCH @ FS @ CFACET.EPOCH !  1 FS @ CFACET.REVISION !
    CHILD @ CTX.ID @ FS @ CFACET.CONTEXT-ID !  CHILD @ CTX.GENERATION @ FS @ CFACET.CONTEXT-GEN !
    LIBRARY-CAP-DOCUMENT-QUERY CAP-E-OBSERVE FL-OBSERVE CAP-RESULT-ANY ENTRY+  QAT @ QU @ 0 SPAN!
    LIBRARY-CAP-DOCUMENT-READ CAP-E-OBSERVE FL-OBSERVE CAP-RESULT-ANY ENTRY+  RAT @ RU @ 1 SPAN!
    LIBRARY-CAP-DOCUMENT-CREATE CAP-E-MUTATE CAP-E-PERSIST OR FL-REVIEW 490 ENTRY+
    CAT @ CU @ 2 SPAN! ;
CREATE MD-RAW MAND-SIZE 7 + ALLOT  MD-RAW 7 + -8 AND CONSTANT MD
\ The last run's record, which the suite holds to read what it disclosed.
VARIABLE LAST-RUN  0 LAST-RUN !
: KEEP  ( run -- )
    LAST-RUN @ ?DUP IF MRUN-RELEASE THEN
    DUP MRUN-RETAIN THROW LAST-RUN ! ;
: FACTORY  ( run-id profile data -- run status )
    DROP 2DROP
    ROOT @ CTX-CHILD-NEW ?DUP IF NIP 0 SWAP EXIT THEN DUP CHILD !
    CTX.FLAGS DUP @ CTX-F-ACTIVE OR SWAP !
    FACET
    MD MAND-INIT MD MAND.ID 32 22 FILL  HD PHEAD.ID MD MAND.PRACTICE-ID RID-COPY
    FS @ CFACET.ID MD MAND.INPUT-FACET-ID RID-COPY
    FS @ CFACET.ID MD MAND.DISCLOSURE-FACET-ID RID-COPY
    ROOT @ CTX.EPOCH @ MD MAND.ACTIVATION-EPOCH !  CPRINC-AGENT MD MAND.PRINCIPAL !
    CHILD @ CTX.ID @ MD MAND.CONTEXT-ID !  CHILD @ CTX.GENERATION @ MD MAND.CONTEXT-GENERATION !
    CAP-E-OBSERVE CAP-E-MUTATE OR CAP-E-PERSIST OR MD MAND.EFFECTS !
    MAND-D-COMMIT MD MAND.DISPOSITION !
    600000 MD MAND.TIME-BUDGET-MS !  16 MD MAND.TOOL-BUDGET !  262144 MD MAND.DISCLOSURE-BUDGET !
    HD CHILD @ MD FS @ MRUN-NEW  FS @ FREE
    DUP IF CHILD @ CTX-FREE ELSE OVER KEEP THEN ;
' FACTORY 0 RT @ ARUNTIME-MANDATE-FACTORY!

\ Turns.  The host writes a prompt at PB and its length in PU.
CREATE PB 8192 ALLOT  VARIABLE PU
: PUMP  ( -- ) 8 RT @ ARUNTIME-PUMP DROP 8 BUS @ CBUS-PUMP DROP ;
: PUMPS  ( n -- ) 0 ?DO PUMP LOOP ;
: REVIEW?  ( -- flag ) RT @ ARUNTIME.STATUS @ ARUN-S-APPROVAL = ;
: SETTLE  ( -- )
    6000 0 DO PUMP REVIEW? IF LEAVE THEN RT @ ARUNTIME-BUSY? 0= IF LEAVE THEN LOOP ;
: SEND  ( -- ) PB PU @ RT @ ARUNTIME-SEND ." send " N. CR SETTLE ;
: STATUS.  ( -- ) ." status " RT @ ARUNTIME.STATUS @ N. CR ;
\ The conversation's messages from INDEX on, each as
\ msg ROLE:STATE:FLAGS <<TEXT>>.
: CONV.  ( index -- )
    RT @ ARUNTIME.CONVERSATION @ DUP ACONV.COUNT @ ROT ?DO
        I OVER ACONV-NTH ." msg " DUP AMSG.ROLE @ N. ." :" DUP AMSG.STATE @ N.
        ." :" DUP AMSG.FLAGS @ N. ."  <<" AMSG-TEXT TYPE ." >>" CR
    LOOP DROP ;
: COUNT.  ( -- ) ." count " RT @ ARUNTIME.CONVERSATION @ ACONV.COUNT @ N. CR ;
\ What the call under review would send: its arguments as plain JSON, and
\ its typed canonical bytes, which the review shows.
CREATE JB 0 , 0 ,
: ARGS.  ( -- )
    ." args " GW @ ATOOLG.CALL DCALL-ARGS-VALUE JB IVJSON-ENCODE-GROWN THROW JB @ SWAP TYPE CR
    ." typed " GW @ ATOOLG.CALL DCALL-ARGS-BYTES THROW 2DUP TYPE CR DROP FREE ;
: USED.  ( -- ) ." used " LAST-RUN @ MRUN.DISCLOSURE-USED @ N. CR ;
: SOURCES.  ( -- ) ." sources " RT @ ARUNTIME-CITATIONS ACITE-N N. CR ;
"""

SUITE = NativeForth(
    ("tui/applets/library/realize.f", "tui/applets/library/library.f",
     "tui/applets/agent/runtime.f", "tui/applets/agent/providers/devtools/scripted.f",
     "tui/applets/agent/storage/vfs-conversation.f"),
    prelude=tuple(PRELUDE.strip().splitlines()),
    load_steps=16_000_000_000,
)

ROLE_USER, ROLE_ASSISTANT, ROLE_TOOL, ROLE_SYSTEM = 1, 2, 3, 4
STATE_COMPLETE, STATE_ERROR = 0, 4
FLAG_CITATIONS = 32


def resource(identity: list[int]) -> str:
    return "akashic:resource:" + bytes(identity).hex() + "?revision=0"


CORPUS = derived(COLLECTION, b"corpus")
SUMMARIES = derived(COLLECTION, b"summaries")
PRIVATE = derived(COLLECTION, b"private")
MOONS_ID = derived(CAPTURE, b"corpus", b"/cite/moons.md")
PDF_ID = derived(CAPTURE, b"corpus", b"/cite/sample.pdf")
DIARY_ID = derived(CAPTURE, b"private", b"/private/diary.md")


def lines_of(forth, program: list[str], max_steps: int = 40_000_000_000) -> list[str]:
    output = forth.run(program, max_steps).decode("utf-8", "replace")
    assert "??" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


def address(forth, word: str) -> int:
    return int(lines_of(forth, [f"{word} U. CR"])[0])


def put(forth, path: str, data: bytes) -> None:
    forth.runtime.memory.write_bytes(address(forth, "TBUF"), data)
    assert lines_of(forth, [f'{len(data)} TLEN ! S" {path}" T-PUT-AT TLEN @ . CR']) == [str(len(data))]


def forth_bytes(word: str, identity: list[int]) -> str:
    return " ".join(f"{byte} {word} {index} + C!" for index, byte in enumerate(identity))


@pytest.fixture(scope="module")
def forth():
    machine = SUITE.shared()
    put(machine, "/cite/moons.md", MOONS)
    put(machine, "/cite/sample.pdf", SAMPLE_PDF.read_bytes())
    put(machine, "/private/diary.md", DIARY)
    rows = lines_of(machine, [
        'S" corpus" T-REQ S" /cite" T-SEED T-REALIZE',
        'S" summaries" T-REQ T-REALIZE',
        'S" private" T-REQ S" /private" T-SEED T-REALIZE',
        "T-RESIDENT",
        forth_bytes("CORPUS-ID", CORPUS),
        forth_bytes("SUMMARIES-ID", SUMMARIES),
        "20 PUMPS STATUS.",
    ])
    assert rows == ["0", "0", "0", "0", "status 0"], rows
    return machine


def turn(forth, prompt: str) -> int:
    """Sends PROMPT and runs the turn until it ends or waits for review;
    the index of its first message."""

    first = int(lines_of(forth, ["COUNT."])[0].split()[1])
    data = prompt.encode()
    forth.runtime.memory.write_bytes(address(forth, "PB"), data)
    rows = lines_of(forth, [f"{len(data)} PU ! SEND"])
    assert rows == ["send 0"], rows
    return first


MESSAGE = re.compile(r"msg (\d+):(\d+):(\d+) <<(.*?)>>$", re.S)


def messages(forth, first: int) -> list[tuple[int, int, int, str]]:
    """The conversation's messages from FIRST: role, state, flags, text."""

    output = forth.run([f"{first} CONV."], 4_000_000_000).decode("utf-8", "replace")
    assert "??" not in output, output[-3000:]
    found = []
    for chunk in output.replace("\r", "").split("msg ")[1:]:
        match = MESSAGE.match("msg " + chunk.rstrip("\n"))
        assert match, chunk
        role, state, flags, text = match.groups()
        found.append((int(role), int(state), int(flags), text))
    return found


def tool_results(rows) -> list[dict]:
    """The JSON of each tool result the run received, in order."""

    results = []
    for role, _state, _flags, text in rows:
        if role == ROLE_TOOL and text.startswith("{"):
            results.append(json.loads(text))
    return results


def card(rows) -> list[str]:
    cards = [text for role, _state, flags, text in rows
             if role == ROLE_SYSTEM and flags & FLAG_CITATIONS]
    assert len(cards) == 1, rows
    return cards[0].split("\n")


def call(name: str, arguments: dict) -> str:
    return f"call {name} {json.dumps(arguments, separators=(',', ':'))}"


def read_call(collection: list[int], document: list[int], revision: int = 1) -> str:
    return call("library.document.read", {"collection": resource(collection),
                                          "resource": resource(document),
                                          "domain_revision": revision})


def test_a_cited_reply_names_the_exact_reads_and_a_pdf_page(forth):
    reply = "The Moon formed early [1]; the sample's second page [2, p. 2]; more [3] and [2, p. 9]."
    prompt = (read_call(CORPUS, MOONS_ID) + " then " + read_call(CORPUS, PDF_ID)
              + " then say " + reply)
    first = turn(forth, prompt)
    rows = messages(forth, first)
    results = tool_results(rows)
    # Each read reached the model numbered, its owner's result whole inside.
    assert [result["source"] for result in results] == [1, 2]
    moons, pdf = (result["result"] for result in results)
    assert moons["title"] == "moons.md" and moons["domain_revision"] == 1
    assert moons["content"] == MOONS.decode()
    assert moons["content_digest"] == hashlib.sha3_256(MOONS).hexdigest()
    assert pdf["title"] == "sample.pdf" and pdf["media_type"] == "text/plain"
    assert [line for line in pdf["content"].split("\n") if line.startswith("[page ")] == [
        "[page 1]", "[page 2]", "[page 3]"]
    assert pdf["content_digest"] == hashlib.sha3_256(pdf["content"].encode()).hexdigest()
    # The reply's citations resolve against those reads alone.
    assert rows[-1][0] == ROLE_SYSTEM and rows[-1][1] == STATE_COMPLETE
    assert card(rows) == [
        f"[1] moons.md, revision 1: {resource(MOONS_ID).split('?')[0]}",
        f"[2, p. 2] sample.pdf, revision 1, page 2: {resource(PDF_ID).split('?')[0]}",
        "[3] names no source this run read",
        "[2, p. 9] sample.pdf, revision 1, marks no page 9",
    ]
    assert reply in [text for role, _s, _f, text in rows if role == ROLE_ASSISTANT][0]
    # The run disclosed the prompt and each result as the model got it,
    # the source number's bytes counted with it.
    used = int(lines_of(forth, ["USED."])[0].split()[1])
    delivered = [text for role, _s, _f, text in rows if role == ROLE_TOOL and text.startswith("{")]
    assert used == len(prompt.encode()) + sum(len(text.encode()) for text in delivered)
    assert lines_of(forth, ["SOURCES."]) == ["sources 2"]


def test_the_corpus_lists_its_captures_and_a_listing_is_no_source(forth):
    first = turn(forth, call("library.document.query", {
        "collection": resource(CORPUS), "after": None, "limit": 8}) + " then say Listed [1].")
    rows = messages(forth, first)
    (listing,) = tool_results(rows)
    # The scope filled the corpus's exact state, and the run lists both
    # captures; a listing names no exact version it read, so it reaches the
    # model as it is, unnumbered, and nothing it lists can be cited.
    assert "source" not in listing
    assert sorted((row["title"], row["resource"], row["media_type"])
                  for row in listing["documents"]) == [
        ("moons.md", resource(MOONS_ID), "text/markdown"),
        ("sample.pdf", resource(PDF_ID), "text/plain"),
    ]
    assert card(rows) == ["[1] names no source this run read"]


def test_a_read_naming_another_collection_is_refused_and_cites_nothing(forth):
    first = turn(forth, read_call(PRIVATE, DIARY_ID) + " then say Private [1].")
    rows = messages(forth, first)
    # The grant refused the read: the model read the denied status, and
    # the run read nothing it could cite.
    assert [text for role, _s, _f, text in rows if role == ROLE_TOOL][1] == "Tool request was denied."
    assert tool_results(rows) == []
    assert card(rows) == ["[1] names no source this run read"]
    assert lines_of(forth, ["SOURCES."]) == ["sources 0"]


def test_a_reply_without_citations_gets_no_card(forth):
    first = turn(forth, read_call(CORPUS, MOONS_ID) + " then say Read it.")
    rows = messages(forth, first)
    assert [result["source"] for result in tool_results(rows)] == [1]
    assert not [text for role, _s, flags, text in rows if flags & FLAG_CITATIONS]


def test_a_summary_is_saved_once_with_the_lineage_its_citations_name(forth):
    generation = int(lines_of(forth, ["T-GEN N. CR"])[0])
    content = "Moons [1]. The second page [2, p. 2]."
    create = call("library.document.create", {
        "expected_logical_generation": generation, "title": "Summary of the subject",
        "media_type": "text/markdown", "content": content})
    first = turn(forth, read_call(CORPUS, MOONS_ID) + " then " + read_call(CORPUS, PDF_ID)
                 + " then " + create + " then say Saved [1].")
    rows = messages(forth, first)
    moons, pdf = (result["result"] for result in tool_results(rows))
    # The create waits for the person, its lineage filled with the exact
    # versions its content cites, and its collection with summaries.
    assert lines_of(forth, ["STATUS."]) == ["status 2"]
    review = lines_of(forth, ["ARGS."])
    args = json.loads(review[0].split("args ", 1)[1])
    assert args["collection"] == resource(SUMMARIES)
    assert args["content"] == content
    assert args["lineage"] == [
        {"resource": resource(MOONS_ID), "domain_revision": 1,
         "content_digest": moons["content_digest"]},
        {"resource": resource(PDF_ID), "domain_revision": 1,
         "content_digest": pdf["content_digest"]},
    ]
    # The review shows the lineage too: it is in the sealed bytes.
    assert moons["content_digest"] in review[1] and pdf["content_digest"] in review[1]
    assert lines_of(forth, [forth_bytes("DOC-ID", [0] * 32), "SUMMARIES-ID T-COLL."]) == ["0 1"]
    rows = lines_of(forth, ["-1 RT @ ARUNTIME-RESOLVE N. CR SETTLE STATUS.", "SUMMARIES-ID T-COLL."])
    assert rows == ["0", "status 0", "1 2"]
    after = messages(forth, first)
    created = [result for result in tool_results(after) if "operation_receipt" in result]
    assert len(created) == 1
    identity = bytes.fromhex(created[0]["resource"].split(":")[2].split("?")[0])
    # The summary holds two derived-from facts, one for each version cited.
    assert lines_of(forth, [forth_bytes("DOC-ID", list(identity)), "T-DOC."]) == [
        "0 2 Summary of the subject"]
    assert card(after) == [
        f"[1] moons.md, revision 1: {resource(MOONS_ID).split('?')[0]}",
        f"[2, p. 2] sample.pdf, revision 1, page 2: {resource(PDF_ID).split('?')[0]}",
    ]


def test_content_citing_an_unread_source_is_refused_before_review(forth):
    generation = int(lines_of(forth, ["T-GEN N. CR"])[0])
    create = call("library.document.create", {
        "expected_logical_generation": generation, "title": "Unfounded",
        "media_type": "text/markdown", "content": "Moons [1] and more [3]."})
    first = turn(forth, read_call(CORPUS, MOONS_ID) + " then " + create)
    rows = messages(forth, first)
    assert lines_of(forth, ["STATUS."]) == ["status 0"]
    # No review was asked: the transcript says why, and Library is as it was.
    assert (ROLE_SYSTEM, STATE_ERROR, 0,
            "The content cites [3], which names no source this run read.") in rows
    assert "Tool input was invalid." in [text for role, _s, _f, text in rows if role == ROLE_TOOL]
    assert lines_of(forth, ["T-GEN N. CR"]) == [str(generation)]
    assert lines_of(forth, ["SUMMARIES-ID T-COLL."])[0].split()[0] == "1"


def test_the_create_is_shown_without_its_lineage(forth):
    rows = lines_of(forth, [
        "LIBRARY-CAP-DOCUMENT-CREATE GW @ ATOOLG-CAP-SCHEMA DUP CS.FIELD-N @ N. SPACE",
        "LIBRARY-CAP-DOCUMENT-CREATE CAP.IN-SCHEMA @ <> N. CR",
        "LIBRARY-CAP-DOCUMENT-CREATE GW @ ATOOLG-CAP-DESC TYPE CR",
    ])
    # Library's create takes six fields besides its lineage; the tool shows
    # those six, in a schema of its own.
    assert rows[0] == "6 -1"
    assert rows[1].endswith(
        "Its lineage is no input: the run fills it with the exact sources the content cites as"
        " [N] or [N, p. LABEL], and a citation of anything this run did not read refuses the"
        " call.")
    # A lineage the model names itself is refused as it reads the input.
    create = call("library.document.create", {
        "expected_logical_generation": 0, "title": "T", "media_type": "text/plain",
        "content": "x", "lineage": []})
    rows = messages(forth, turn(forth, create))
    assert any(" The tool's input does not match its schema." in text
               for role, _s, _f, text in rows if role == ROLE_ASSISTANT)


def test_a_runs_sources_are_its_own(forth):
    turn(forth, read_call(CORPUS, MOONS_ID) + " then say [1]")
    assert lines_of(forth, ["SOURCES."]) == ["sources 1"]
    rows = messages(forth, turn(forth, "say [1] again"))
    assert lines_of(forth, ["SOURCES."]) == ["sources 0"]
    assert card(rows) == ["[1] names no source this run read"]
