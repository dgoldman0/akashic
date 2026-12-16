#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Streams realizes the feed sources and the destination a Practice binds.

tui/applets/streams/realize.f runs in the native simulator over a RAM
volume, tv, whose root is the home of Streams' stores.  The suite checks
that the module registers Streams' realize word under its component,
org.akashic.streams; that a binding whose seed names a feed's URL becomes a
source in the sources' store of that home (feed-sources.f), labelled with
the binding's label, not set to refresh as Streams opens, under a connector
id drawn from the Practice's identity and the binding's name; that the word
answers the source's identity locator, of the owner org.akashic.streams;
that realizing the binding again finds the same source and leaves it as it
is, while another binding makes a source of its own; and that it refuses
another owner's resource, a seed that imports a file, a binding without a
URL and a URL the HTTP resource does not take, saying why and adding
nothing.  A binding that takes the role destination is Streams' Bluesky
destination: the word answers its identity locator, the same in every
Practice, writes nothing, and refuses a seed for it.
"""

from __future__ import annotations

import hashlib

import pytest

from native_forth import NativeForth
from test_daybook_automation_store import RAM_VFS

OK, REFUSED = 0, 1

PRELUDE = RAM_VFS + r"""
\ A request as enrollment makes it: the identity 32 bytes of 7, the set of
\ Streams' stores, whose home is the volume's root, and the binding.
CREATE RQ-RAW PRQ-SIZE 7 + ALLOT  RQ-RAW 7 + -8 AND CONSTANT RQ
CREATE PID 32 ALLOT  PID 32 7 FILL
VARIABLE T-SET
: T-SET-NEW  ( -- )
    S" tv" PLACES-VOLUME THROW >R S" tv-streams" S" /" PLACE-WRITABLE R> PLACES-DECLARE THROW
    PLSET-NEW THROW >R PLACE-WRITABLE SWAP R@ PLSET-GRANT THROW R@ PLSET-HOME! R> T-SET ! ;
T-SET-NEW
\ The binding's name is copied first, since SHA3-256-ADD refuses an
\ interpret-mode string, as enrollment's names never are.
CREATE T-NAME 64 ALLOT
: T-REQ  ( name-a name-u -- )
    RQ PRQ-INIT PID RQ PRQ.ID ! T-SET @ RQ PRQ.STORE !
    DUP >R T-NAME SWAP MOVE T-NAME R> RQ PRQ-NAME!
    S" News" RQ PRQ-LABEL! S" org.akashic.streams" RQ PRQ-OWNER! ;
\ The URL is copied too: Streams seals a source's record with its URL's
\ SHA3-256.
CREATE T-URL-BUF 128 ALLOT
: T-URL  ( a u -- ) DUP >R T-URL-BUF SWAP MOVE T-URL-BUF R> RQ PRQ-URL! ;
\ Realizes: the status and, refused, what it says.
: T-REALIZE  ( -- )
    RQ S" org.akashic.streams" PREALIZE-FIND EXECUTE DUP .
    PREALIZE-S-REFUSED = IF RQ PRQ-WHY$ TYPE THEN CR ;
\ The locator answered: its validity, owner, mode and identity.
: T-LOCATOR  ( -- )
    RQ PRQ.LOCATOR DUP QLOC-VALID? . DUP QLOC-OWNER$ TYPE SPACE DUP QLOC.MODE @ .
    QLOC.REF RREF.ID 32 0 DO DUP I + C@ . LOOP DROP CR ;
\ The store's sources: how many, then each one's label, URL and whether
\ it refreshes as Streams opens.
CREATE FS-RAW FEEDSRC-SIZE 7 + ALLOT  FS-RAW 7 + -8 AND CONSTANT FS
: T-SOURCES  ( -- )
    FS FEEDSRC-INIT S" /" TV @ 0 FS FEEDSRC-OPEN .
    FS FEEDSRC-COUNT@ DUP . 0 ?DO
        I FS FEEDSRC-SOURCE DUP FSRC-LABEL$ TYPE SPACE DUP FSRC-URL$ TYPE SPACE
        FSRC-REFRESH-ON-OPEN? .
    LOOP
    FS FEEDSRC-CLOSE . CR ;
\ A binding record whose resource 0, bluesky, takes the role destination,
\ and resource 1, world, the role feed; T-OF makes the request's binding
\ one of them, as enrollment names the binding it asks about.
CREATE BB-RAW PBB-SIZE 7 + ALLOT  BB-RAW 7 + -8 AND CONSTANT BB
CREATE BREF-RAW RREF-SIZE 7 + ALLOT  BREF-RAW 7 + -8 AND CONSTANT BREF
CREATE BLOC-RAW QLOC-SIZE 7 + ALLOT  BLOC-RAW 7 + -8 AND CONSTANT BLOC
VARIABLE BREC
: T-RECORD  ( -- )
    BB PBB-INIT  BREF RREF-INIT  BREF RREF.ID 32 9 FILL
    S" org.akashic.streams" BREF BLOC QLOC-IDENTITY! THROW
    S" bluesky" S" Bluesky" PBND-RESOURCES BB PBB-BINDING+ THROW DROP
    S" org.akashic.streams" BLOC 0 BB PBB-RESOURCE!
    S" world" S" World" PBND-RESOURCES BB PBB-BINDING+ THROW DROP
    S" org.akashic.streams" BLOC 1 BB PBB-RESOURCE!
    S" website" S" Website" PBND-RESOURCES BB PBB-BINDING+ THROW DROP
    S" org.akashic.streams" BLOC 2 BB PBB-RESOURCE!
    PBND-RESOURCES 0 S" destination" BB PBB-ROLE+ THROW
    PBND-RESOURCES 1 S" feed" BB PBB-ROLE+ THROW
    PBND-RESOURCES 2 S" destination" BB PBB-ROLE+ THROW
    PBND-RESOURCES 2 S" website" BB PBB-ROLE+ THROW
    BB PBB-BUILD THROW DROP BREC !  BB PBB-FREE ;
T-RECORD
: T-OF  ( index -- ) BREC @ RQ PRQ.RECORD ! RQ PRQ.INDEX ! ;
"""

SUITE = NativeForth(("tui/applets/streams/realize.f",),
                    prelude=tuple(PRELUDE.strip().splitlines()),
                    load_steps=6_000_000_000)


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def lines_of(forth, program: list[str], max_steps: int = 2_000_000_000) -> list[str]:
    output = forth.run(program, max_steps).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


def source_identity(name: bytes) -> list[int]:
    """The connector id Streams draws for binding NAME of the Practice
    whose identity is 32 bytes of 7."""

    return list(hashlib.sha3_256(
        bytes([7]) * 32 + b"org.akashic.streams.bound-source" + name).digest())


def test_the_module_registers_streams_realize_word(forth):
    assert lines_of(forth, ['S" org.akashic.streams" PREALIZE-FIND 0<> . CR']) == ["-1"]


def test_a_feeds_url_becomes_a_source_once(forth):
    rows = lines_of(forth, [
        'S" news" T-REQ S" https://example.test/news.xml" T-URL T-REALIZE T-LOCATOR T-SOURCES',
        # The same binding again, even with another URL, finds the source
        # it made and leaves it as the person keeps it.
        'S" news" T-REQ S" https://example.test/other.xml" T-URL T-REALIZE T-SOURCES',
        # Another binding makes a source of its own.
        'S" science" T-REQ S" https://example.test/science.xml" T-URL T-REALIZE T-SOURCES',
    ])
    assert rows[0] == f"{OK}"
    validity, owner, mode, *identity = rows[1].split()
    assert (validity, owner, mode) == ("-1", "org.akashic.streams", "1")
    assert [int(n) for n in identity] == source_identity(b"news")
    assert rows[2] == "0 1 News https://example.test/news.xml 0 0"
    assert rows[3] == f"{OK}"
    assert rows[4] == "0 1 News https://example.test/news.xml 0 0"
    assert rows[5] == f"{OK}"
    assert rows[6].startswith("0 2 ")
    assert "https://example.test/science.xml" in rows[6]


@pytest.mark.parametrize(
    ("setup", "said"),
    [
        ('S" ignored" T-REQ S" https://example.test/x.xml" T-URL S" org.akashic.library" RQ PRQ-OWNER!',
         "Streams realizes feed sources and destinations, whose owner is org.akashic.streams"),
        ('S" ignored" T-REQ S" https://example.test/x.xml" T-URL S" /x.xml" RQ PRQ-PATH! TV-PLACE RQ PRQ.IMPORT !',
         "a feed source's seed is its URL, not a file it imports"),
        ('S" ignored" T-REQ', "a feed source needs its URL, the binding's url key"),
        ('S" ignored" T-REQ S" http://example.test/plain" T-URL',
         "its URL is not one a feed source takes"),
    ],
)
def test_it_refuses_what_it_cannot_realize(forth, setup, said):
    before = lines_of(forth, ["T-SOURCES"])[0]
    rows = lines_of(forth, [f"{setup} T-REALIZE T-SOURCES"])
    assert rows[0] == f"{REFUSED} {said}"
    assert rows[1] == before


def test_a_destination_binding_is_the_bluesky_destination(forth):
    rows = lines_of(forth, [
        "T-SOURCES",
        'S" bluesky" T-REQ 0 T-OF T-REALIZE T-LOCATOR T-SOURCES',
        # A destination takes no seed.
        'S" bluesky" T-REQ 0 T-OF S" https://example.test/x.xml" T-URL T-REALIZE',
        # A feed's binding, which takes a role of its own, is still a source.
        'S" world" T-REQ 1 T-OF S" https://example.test/world.xml" T-URL T-REALIZE',
    ])
    before = rows[0]
    assert rows[1] == f"{OK}"
    validity, owner, mode, *identity = rows[2].split()
    assert (validity, owner, mode) == ("-1", "org.akashic.streams", "1")
    assert [int(n) for n in identity] == list(
        hashlib.sha3_256(b"akashic.streams.bluesky.post").digest())
    # It writes nothing: the store holds the sources it held.
    assert rows[3] == before
    assert rows[4] == f"{REFUSED} a destination takes no seed"
    assert rows[5] == f"{OK}"


def test_a_website_binding_is_the_website_destination(forth):
    rows = lines_of(forth, [
        "T-SOURCES",
        'S" website" T-REQ 2 T-OF T-REALIZE T-LOCATOR T-SOURCES',
        'S" website" T-REQ 2 T-OF S" https://example.test/x.xml" T-URL T-REALIZE',
    ])
    before = rows[0]
    assert rows[1] == f"{OK}"
    validity, owner, mode, *identity = rows[2].split()
    assert (validity, owner, mode) == ("-1", "org.akashic.streams", "1")
    assert [int(n) for n in identity] == list(
        hashlib.sha3_256(b"akashic.streams.site.publish").digest())
    assert rows[3] == before
    assert rows[4] == f"{REFUSED} a destination takes no seed"
