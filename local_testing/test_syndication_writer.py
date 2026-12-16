#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The Atom and JSON Feed writers, read back by Akashic's readers and by others.

syndication/atom-writer.f and json-feed-writer.f write the models the
readers read into.  These checks run on the native runtime:

- the recorded feeds of fixtures/syndication/ decode, write, decode again
  to a model equal field by field to the first, and write again to the
  same bytes; Python's XML and JSON readers find in the written document
  every value the recording holds, as the readers keep it;
- feeds built from nothing, with every field and every kind of content,
  hold strings that need escaping: markup characters, quotes, CR, tabs and
  line feeds, white space at either end, ]]>, controls and NUL for JSON,
  and text beyond the Basic Multilingual Plane.  Each string goes into
  guest memory from here; the guest builds and writes the feed, and both
  its own readers and Python's give back the exact strings;
- a feed lacking a required element is refused as missing, and input a
  feed cannot carry as invalid or unsupported, writing nothing;
- a destination too small answers capacity with the exact size the
  document needs, and that size then holds it;
- the markup builder the Atom writer writes through escapes attribute
  values and CR and counts bytes past its buffer, and the IRI screens the
  writers use accept and refuse as RFC 3987 says.

Every string is synthetic, and the recorded feeds are the project's own.
"""

from __future__ import annotations

import json
import re
import xml.etree.ElementTree as ET
from pathlib import Path

import pytest

from native_forth import NativeForth


FIXTURES = Path(__file__).resolve().parent / "fixtures" / "syndication"
ATOM_NS = "{http://www.w3.org/2005/Atom}"
XML_LANG = "{http://www.w3.org/XML/1998/namespace}lang"
OK, INVALID, CAPACITY, MISSING, TYPE, UNSUPPORTED = range(6)

PRELUDE = r"""
1048576 CONSTANT CAP
VARIABLE IN  VARIABLE OUT  VARIABLE OUT2  VARIABLE STR
: SETUP  ( -- )
    CAP ALLOCATE DROP IN !  CAP ALLOCATE DROP OUT !
    CAP ALLOCATE DROP OUT2 !  CAP ALLOCATE DROP STR ! ;
SETUP
CREATE A1 CARENA-SIZE ALLOT  CREATE A2 CARENA-SIZE ALLOT
0 CARENA-CHUNK A1 CARENA-INIT  0 CARENA-CHUNK A2 CARENA-INIT
\ ARENA emptied, with room for any feed the checks build.
: FRESH  ( arena -- arena ) DUP CARENA-FREE >R 8388608 CARENA-CHUNK R@ CARENA-INIT R> ;
VARIABLE F1  VARIABLE F2  VARIABLE N1  VARIABLE N2  VARIABLE R1  VARIABLE R2
: OK?  ( status -- ) IF ." SETFAIL" CR THEN ;
\ A record a builder added, kept in R1, its status checked.
: REC  ( record status -- ) OK? R1 ! ;

\ Field-by-field comparison of two models, so a round trip is judged by
\ the readers' own records.
VARIABLE EQ
: EQ!  ( flag -- ) 0= IF 0 EQ ! THEN ;
: SPAN=  ( r1 r2 off -- ) DUP >R + CARENA-SPAN@ ROT R> + CARENA-SPAN@ STR-STR= EQ! ;
: CELL=  ( r1 r2 off -- ) DUP >R + @ SWAP R> + @ = EQ! ;
: BOTH?  ( i1 i2 -- flag ) 0<> SWAP 0<> AND ;
\ The lists at OFF of R1 and R2 hold as many items, compared in order by
\ XT ( i1 i2 -- ).
: LIST=  ( r1 r2 off xt -- )
    >R TUCK + >R + R>
    2DUP SYN-LIST.COUNT @ SWAP SYN-LIST.COUNT @ = EQ!
    @ SWAP @ SWAP
    BEGIN 2DUP BOTH? WHILE 2DUP R@ EXECUTE @ SWAP @ SWAP REPEAT
    OR 0= EQ! R> DROP ;
: PERSON=  ( p1 p2 -- )
    2DUP _ATOM-PERSON-NAME SPAN= 2DUP _ATOM-PERSON-EMAIL SPAN= _ATOM-PERSON-URI SPAN= ;
: LINK=  ( l1 l2 -- )
    2DUP _ATOM-LINK-REL SPAN= 2DUP _ATOM-LINK-HREF SPAN= 2DUP _ATOM-LINK-TYPE SPAN=
    2DUP _ATOM-LINK-HREFLANG SPAN= 2DUP _ATOM-LINK-TITLE SPAN= _ATOM-LINK-LENGTH SPAN= ;
: CATEGORY=  ( c1 c2 -- )
    2DUP _ATOM-CAT-TERM SPAN= 2DUP _ATOM-CAT-SCHEME SPAN= _ATOM-CAT-LABEL SPAN= ;
: AENTRY=  ( e1 e2 -- )
    2DUP _ATOM-ENTRY-TITLE-KIND CELL= 2DUP _ATOM-ENTRY-SUMMARY-KIND CELL=
    2DUP _ATOM-ENTRY-CONTENT-KIND CELL= 2DUP _ATOM-ENTRY-ID SPAN=
    2DUP _ATOM-ENTRY-TITLE SPAN= 2DUP _ATOM-ENTRY-UPDATED SPAN=
    2DUP _ATOM-ENTRY-PUBLISHED SPAN= 2DUP _ATOM-ENTRY-SUMMARY SPAN=
    2DUP _ATOM-ENTRY-CONTENT SPAN= 2DUP _ATOM-ENTRY-CONTENT-TYPE SPAN=
    2DUP _ATOM-ENTRY-CONTENT-SRC SPAN=
    2DUP _ATOM-ENTRY-PERSONS ['] PERSON= LIST=
    2DUP _ATOM-ENTRY-LINKS ['] LINK= LIST=
    _ATOM-ENTRY-CATEGORIES ['] CATEGORY= LIST= ;
: AFEED=  ( f1 f2 -- flag )
    -1 EQ ! 2DUP BOTH? EQ!
    2DUP _ATOM-FEED-TITLE-KIND CELL= 2DUP _ATOM-FEED-SUBTITLE-KIND CELL=
    2DUP _ATOM-FEED-RIGHTS-KIND CELL= 2DUP _ATOM-FEED-ID SPAN=
    2DUP _ATOM-FEED-TITLE SPAN= 2DUP _ATOM-FEED-UPDATED SPAN=
    2DUP _ATOM-FEED-SUBTITLE SPAN= 2DUP _ATOM-FEED-RIGHTS SPAN=
    2DUP _ATOM-FEED-LANG SPAN=
    2DUP _ATOM-FEED-PERSONS ['] PERSON= LIST=
    2DUP _ATOM-FEED-LINKS ['] LINK= LIST=
    2DUP _ATOM-FEED-CATEGORIES ['] CATEGORY= LIST=
    _ATOM-FEED-ENTRIES ['] AENTRY= LIST= EQ @ ;
: AUTHOR=  ( a1 a2 -- )
    2DUP _SYN-AUTHOR-NAME SPAN= 2DUP _SYN-AUTHOR-URL SPAN= _SYN-AUTHOR-AVATAR SPAN= ;
: TAG=  ( t1 t2 -- ) _SYN-TAG-TEXT SPAN= ;
: ATTACHMENT=  ( a1 a2 -- )
    2DUP _SYN-ATTACHMENT-FLAGS CELL= 2DUP _SYN-ATTACHMENT-SIZE CELL=
    2DUP _SYN-ATTACHMENT-DURATION SPAN= 2DUP _SYN-ATTACHMENT-URL SPAN=
    2DUP _SYN-ATTACHMENT-MIME SPAN= _SYN-ATTACHMENT-TITLE SPAN= ;
: JENTRY=  ( e1 e2 -- )
    2DUP _SYN-ENTRY-CONTENT-REP CELL= 2DUP _SYN-ENTRY-ID SPAN=
    2DUP _SYN-ENTRY-URL SPAN= 2DUP _SYN-ENTRY-TITLE SPAN=
    2DUP _SYN-ENTRY-SUMMARY SPAN= 2DUP _SYN-ENTRY-CONTENT-TEXT SPAN=
    2DUP _SYN-ENTRY-CONTENT-HTML SPAN= 2DUP _SYN-ENTRY-PUBLISHED SPAN=
    2DUP _SYN-ENTRY-MODIFIED SPAN=
    2DUP _SYN-ENTRY-AUTHORS ['] AUTHOR= LIST=
    2DUP _SYN-ENTRY-TAGS ['] TAG= LIST=
    _SYN-ENTRY-ATTACHMENTS ['] ATTACHMENT= LIST= ;
: JFEED=  ( f1 f2 -- flag )
    -1 EQ ! 2DUP BOTH? EQ!
    2DUP _SYN-FEED-VERSION CELL= 2DUP _SYN-FEED-TITLE SPAN=
    2DUP _SYN-FEED-HOME SPAN= 2DUP _SYN-FEED-URL SPAN= 2DUP _SYN-FEED-NEXT SPAN=
    2DUP _SYN-FEED-DESCRIPTION SPAN=
    2DUP _SYN-FEED-AUTHORS ['] AUTHOR= LIST=
    _SYN-FEED-ENTRIES ['] JENTRY= LIST= EQ @ ;

\ A round trip of the model in F1: write it to OUT, decode that into a
\ fresh A2 as F2, compare the models, write F2 to OUT2 and compare bytes.
\ Prints "rt", the first write's status and count, the decode's status,
\ the models' equality, the second write's status, and whether its bytes
\ are the first's.
: ART  ( -- )
    F1 @ OUT @ CAP ATOM-FEED-ENCODE ." rt " . DUP N1 ! .
    OUT @ N1 @ A2 FRESH ATOM-FEED-DECODE DUP . DROP F2 !
    F1 @ F2 @ AFEED= .
    F2 @ OUT2 @ CAP ATOM-FEED-ENCODE DUP . DROP N2 !
    OUT @ N1 @ OUT2 @ N2 @ COMPARE 0= . CR ;
: JRT  ( -- )
    F1 @ OUT @ CAP JSON-FEED-ENCODE ." rt " . DUP N1 ! .
    OUT @ N1 @ A2 FRESH JSON-FEED-DECODE DUP . DROP F2 !
    F1 @ F2 @ JFEED= .
    F2 @ OUT2 @ CAP JSON-FEED-ENCODE DUP . DROP N2 !
    OUT @ N1 @ OUT2 @ N2 @ COMPARE 0= . CR ;
\ Decode the U-byte document at IN into F1, printing "decoded" and the
\ status.
: ADECODE  ( u -- ) IN @ SWAP A1 FRESH ATOM-FEED-DECODE ." decoded " DUP . CR DROP F1 ! ;
: JDECODE  ( u -- ) IN @ SWAP A1 FRESH JSON-FEED-DECODE ." decoded " DUP . CR DROP F1 ! ;

\ Whether the 4096 bytes of OUT from FROM still hold 0xA5.
: UNTOUCHED?  ( from -- flag )
    -1 SWAP DUP 4096 + SWAP ?DO OUT @ I + C@ 0xA5 <> IF DROP 0 LEAVE THEN LOOP ;
\ Write F1 with XT into the first U bytes of OUT, filled with 0xA5 first:
\ "wrote", the status, the count, and whether OUT is untouched past what
\ the writer may write, the count after a write and U when it did not fit.
VARIABLE WU
: WRITE-INTO  ( u xt -- )
    >R DUP WU ! OUT @ CAP 0xA5 FILL F1 @ OUT @ ROT R> EXECUTE
    ." wrote " DUP . OVER .
    SYN-S-CAPACITY = IF DROP WU @ THEN UNTOUCHED? . CR ;
: AW  ( u -- ) ['] ATOM-FEED-ENCODE WRITE-INTO ;
: JW  ( u -- ) ['] JSON-FEED-ENCODE WRITE-INTO ;

\ Strings a line needs beside another literal: an interpreted S" keeps
\ its text in one buffer, which the next interpreted S" overwrites.
: PNG64$  ( -- a u ) S" iVBORw0KGgo=" ;
: NOT64$  ( -- a u ) S" not base64!" ;
: OGG$  ( -- a u ) S" https://example.test/b.ogg" ;
: DIV$  ( -- a u ) S" <div/>" ;
: A$  ( -- a u ) S" a" ;

\ A minimal feed each writer accepts, built in A1 into F1, its entry in
\ R1: an Atom feed with an id, a title, an update time and an author, and
\ one entry with an id, a title, an update time and text; a JSON Feed 1.1
\ feed with a title and one item with an id and text.
: AMIN  ( -- )
    A1 FRESH ATOM-FEED-NEW OK? F1 !
    S" urn:example:feed" F1 @ ATOM-FEED-ID! OK?
    S" Feed" ATOM-TEXT-TEXT F1 @ ATOM-FEED-TITLE! OK?
    S" 2026-12-13T20:00:00Z" F1 @ ATOM-FEED-UPDATED! OK?
    F1 @ ATOM-FEED-AUTHOR+ REC S" Ada" R1 @ ATOM-PERSON-NAME! OK?
    F1 @ ATOM-FEED-ENTRY+ REC
    S" urn:example:entry:1" R1 @ ATOM-ENTRY-ID! OK?
    S" Entry" ATOM-TEXT-TEXT R1 @ ATOM-ENTRY-TITLE! OK?
    S" 2026-12-13T20:00:00Z" R1 @ ATOM-ENTRY-UPDATED! OK?
    S" Text" 0 0 R1 @ ATOM-ENTRY-CONTENT! OK? ;
: JMIN  ( -- )
    SYN-VERSION-JSON-FEED-1_1 A1 FRESH JSON-FEED-NEW OK? F1 !
    S" Feed" F1 @ SYN-FEED-TITLE! OK?
    F1 @ SYN-FEED-ENTRY+ REC
    S" item-1" R1 @ SYN-ENTRY-ID! OK?
    S" Text" R1 @ SYN-ENTRY-CONTENT-TEXT! OK? ;
"""

SUITE = NativeForth(
    ("syndication/atom-writer.f", "syndication/json-feed-writer.f"),
    prelude=tuple(PRELUDE.strip().splitlines()),
)


class Guest:
    """The suite's machine, the strings placed in its memory, and its output."""

    def __init__(self) -> None:
        self.forth = SUITE.shared()
        output = self.run(["IN @ . OUT @ . OUT2 @ . STR @ . CR"])
        self.in_a, self.out_a, self.out2_a, self.str_a = (
            int(value) for value in output.split()[:4]
        )
        self.cursor = 0

    def run(self, lines: list[str], max_steps: int = 2_000_000_000) -> str:
        output = self.forth.run(lines, max_steps).decode("utf-8", "replace")
        assert "??" not in output, output[-3000:]
        assert "SETFAIL" not in output, output[-3000:]
        return output.replace("\r", "")

    def text(self, value: str | bytes) -> str:
        """Place VALUE in guest memory and name it as ``addr len``."""

        data = value.encode() if isinstance(value, str) else value
        address = self.str_a + self.cursor
        self.forth.runtime.memory.write_bytes(address, data)
        self.cursor = (self.cursor + len(data) + 8) & ~7
        assert self.cursor < 1 << 20
        return f"{address} {len(data)}"

    def document(self, data: bytes) -> int:
        self.forth.runtime.memory.write_bytes(self.in_a, data)
        return len(data)

    def written(self, count: int) -> bytes:
        return bytes(self.forth.runtime.memory.read_bytes(self.out_a, count))


@pytest.fixture(scope="module")
def guest() -> Guest:
    return Guest()


ROUND_TRIP = re.compile(r"rt (-?\d+) (-?\d+) (-?\d+) (-?\d+) (-?\d+) (-?\d+)")
WROTE = re.compile(r"wrote (-?\d+) (-?\d+) (-?\d+)")


def round_trip(output: str) -> int:
    """The round trip's first count, once every step of it held."""

    match = ROUND_TRIP.search(output)
    assert match, output
    status, count, decoded, equal, again, same = (int(v) for v in match.groups())
    assert (status, decoded, equal, again, same) == (OK, OK, -1, OK, -1), output
    return count


def wrote(output: str) -> tuple[int, int, int]:
    match = WROTE.search(output)
    assert match, output
    return tuple(int(value) for value in match.groups())


# ---------------------------------------------------------------------
# What an outside reader finds: the model's values, as the readers keep
# them.  The reader trims XML white space from the ends of every value,
# records "alternate" for a link with no rel and text for a construct
# with no type.
# ---------------------------------------------------------------------

def _trim(value: str | None) -> str:
    return (value or "").strip(" \t\r\n")


def _construct(element: ET.Element | None):
    if element is None:
        return None
    return (element.get("type") or "text", _trim(element.text))


def _people(parent: ET.Element) -> list[tuple[str, str, str]]:
    return [
        tuple(_trim(person.findtext(ATOM_NS + name)) for name in ("name", "email", "uri"))
        for person in parent.findall(ATOM_NS + "author")
    ]


def _links(parent: ET.Element) -> list[tuple[str, ...]]:
    return [
        (_trim(link.get("rel")) or "alternate",)
        + tuple(_trim(link.get(name)) for name in ("href", "type", "hreflang", "title", "length"))
        for link in parent.findall(ATOM_NS + "link")
    ]


def _categories(parent: ET.Element) -> list[tuple[str, str, str]]:
    return [
        tuple(_trim(category.get(name)) for name in ("term", "scheme", "label"))
        for category in parent.findall(ATOM_NS + "category")
    ]


def atom_view(document: bytes) -> dict:
    root = ET.fromstring(document)
    assert root.tag == ATOM_NS + "feed"

    def entry(element: ET.Element) -> dict:
        content = element.find(ATOM_NS + "content")
        return {
            "id": _trim(element.findtext(ATOM_NS + "id")),
            "title": _construct(element.find(ATOM_NS + "title")),
            "updated": _trim(element.findtext(ATOM_NS + "updated")),
            "published": _trim(element.findtext(ATOM_NS + "published")),
            "summary": _construct(element.find(ATOM_NS + "summary")),
            "content": None if content is None else (
                content.get("type") or "", content.get("src") or "", _trim(content.text)),
            "authors": _people(element),
            "links": _links(element),
            "categories": _categories(element),
        }

    return {
        "lang": _trim(root.get(XML_LANG)),
        "id": _trim(root.findtext(ATOM_NS + "id")),
        "title": _construct(root.find(ATOM_NS + "title")),
        "subtitle": _construct(root.find(ATOM_NS + "subtitle")),
        "rights": _construct(root.find(ATOM_NS + "rights")),
        "updated": _trim(root.findtext(ATOM_NS + "updated")),
        "authors": _people(root),
        "links": _links(root),
        "categories": _categories(root),
        "entries": [entry(element) for element in root.findall(ATOM_NS + "entry")],
    }


def _json_authors(record: dict) -> list[tuple[str, str, str]]:
    authors = record["authors"] if "authors" in record else (
        [record["author"]] if "author" in record else [])
    return [tuple(author.get(key, "") for key in ("name", "url", "avatar")) for author in authors]


def json_view(document: bytes) -> dict:
    feed = json.loads(document)

    def item(record: dict) -> dict:
        return {
            "id": record["id"],
            **{key: record.get(key, "") for key in (
                "url", "title", "summary", "date_published", "date_modified")},
            "content_text": record.get("content_text"),
            "content_html": record.get("content_html"),
            "authors": _json_authors(record),
            "tags": record.get("tags", []),
            "attachments": [
                {key: attachment.get(key) for key in (
                    "url", "mime_type", "title", "size_in_bytes", "duration_in_seconds")}
                for attachment in record.get("attachments", [])
            ],
        }

    return {
        "version": feed["version"],
        **{key: feed.get(key, "") for key in (
            "title", "home_page_url", "feed_url", "next_url", "description")},
        "authors": _json_authors(feed),
        "items": [item(record) for record in feed["items"]],
    }


# ---------------------------------------------------------------------
# Recorded feeds
# ---------------------------------------------------------------------

@pytest.mark.parametrize("name", ["atom-base.xml", "atom-update.xml"])
def test_recorded_atom_feed_reads_back_exactly(guest, name):
    data = (FIXTURES / name).read_bytes()
    output = guest.run([f"{guest.document(data)} ADECODE", "ART"])
    assert "decoded 0" in output, output
    written = guest.written(round_trip(output))
    assert written.startswith(b"<?xml version='1.0' encoding='utf-8'?>\n<feed ")
    assert atom_view(written) == atom_view(data)


@pytest.mark.parametrize("name", ["jsonfeed-base.json", "jsonfeed-update.json"])
def test_recorded_json_feed_reads_back_exactly(guest, name):
    data = (FIXTURES / name).read_bytes()
    output = guest.run([f"{guest.document(data)} JDECODE", "JRT"])
    assert "decoded 0" in output, output
    written = guest.written(round_trip(output))
    assert json_view(written) == json_view(data)


# ---------------------------------------------------------------------
# Feeds built from nothing, with strings that need escaping
# ---------------------------------------------------------------------

TRICKY = {
    "title": '  <b>Tom & Jerry</b> "double" \'single\' ]]> end  ',
    "subtitle": "<p>Line one\r\nLine two\ttabbed</p>",
    # REUSE-IgnoreStart
    "rights": "\t© 2026 Ada\n",
    # REUSE-IgnoreEnd
    "name": "Zoë \U0001f6f0️ O'Neil",
    "uri": "https://example.test/~zo%C3%AB",
    "link_title": ' A "link"\ttitle\nwith\rbreaks ',
    "label": " Label & <more> ",
    "entry_title": "<em>Fraktur</em> \U0001d504\U0001d531\U0001d52c\U0001d52a",
    "summary": "Summary with\r\na CR and LF",
    "html": "<script>alert('x')</script> &amp; <p>café</p>",
    "plain": "plain\ntext <&>",
    "xml": "<note>a &lt; b</note>",
}


def test_built_atom_feed_carries_every_field_exactly(guest):
    t = {key: guest.text(value) for key, value in TRICKY.items()}
    lines = [
        "A1 FRESH ATOM-FEED-NEW OK? F1 !",
        'S" tag:example.test,2026:feed" F1 @ ATOM-FEED-ID! OK?',
        f"{t['title']} ATOM-TEXT-TEXT F1 @ ATOM-FEED-TITLE! OK?",
        f"{t['subtitle']} ATOM-TEXT-HTML F1 @ ATOM-FEED-SUBTITLE! OK?",
        f"{t['rights']} ATOM-TEXT-TEXT F1 @ ATOM-FEED-RIGHTS! OK?",
        'S" 2026-12-13T20:00:00.25-05:00" F1 @ ATOM-FEED-UPDATED! OK?',
        'S" en-GB" F1 @ ATOM-FEED-LANG! OK?',
        f"F1 @ ATOM-FEED-AUTHOR+ REC {t['name']} R1 @ ATOM-PERSON-NAME! OK?",
        'S" zoe@example.test" R1 @ ATOM-PERSON-EMAIL! OK?',
        f"{t['uri']} R1 @ ATOM-PERSON-URI! OK?",
        'F1 @ ATOM-FEED-LINK+ REC S" https://example.test/feed.atom" R1 @ ATOM-LINK-HREF! OK?',
        'S" self" R1 @ ATOM-LINK-REL! OK? S" application/atom+xml" R1 @ ATOM-LINK-TYPE! OK?',
        'F1 @ ATOM-FEED-LINK+ REC S" https://example.test/" R1 @ ATOM-LINK-HREF! OK?',
        'S" text/html" R1 @ ATOM-LINK-TYPE! OK? S" en-GB" R1 @ ATOM-LINK-HREFLANG! OK?',
        f"{t['link_title']} R1 @ ATOM-LINK-TITLE! OK?",
        'F1 @ ATOM-FEED-CATEGORY+ REC S" machines" R1 @ ATOM-CATEGORY-TERM! OK?',
        'S" https://example.test/terms" R1 @ ATOM-CATEGORY-SCHEME! OK?',
        f"{t['label']} R1 @ ATOM-CATEGORY-LABEL! OK?",
        # An HTML entry with a summary, a published time and a podcast link.
        'F1 @ ATOM-FEED-ENTRY+ REC S" urn:example:entry:html" R1 @ ATOM-ENTRY-ID! OK?',
        f"{t['entry_title']} ATOM-TEXT-HTML R1 @ ATOM-ENTRY-TITLE! OK?",
        'S" 2026-12-13T19:00:00Z" R1 @ ATOM-ENTRY-UPDATED! OK?',
        'S" 2026-12-12T08:30:00+01:00" R1 @ ATOM-ENTRY-PUBLISHED! OK?',
        f"{t['summary']} ATOM-TEXT-TEXT R1 @ ATOM-ENTRY-SUMMARY! OK?",
        f'{t["html"]} S" html" R1 @ ATOM-ENTRY-CONTENT! OK?',
        'R1 @ R2 ! R2 @ ATOM-ENTRY-LINK+ REC S" enclosure" R1 @ ATOM-LINK-REL! OK?',
        'S" https://example.test/a.ogg" R1 @ ATOM-LINK-HREF! OK? S" 2048" R1 @ ATOM-LINK-LENGTH! OK?',
        'R2 @ ATOM-ENTRY-CATEGORY+ REC S" html" R1 @ ATOM-CATEGORY-TERM! OK?',
        # Plain text of a text media type, with an author of its own.
        'F1 @ ATOM-FEED-ENTRY+ REC S" urn:example:entry:plain" R1 @ ATOM-ENTRY-ID! OK?',
        'S" Plain" ATOM-TEXT-TEXT R1 @ ATOM-ENTRY-TITLE! OK?',
        'S" 2026-12-13T18:00:00Z" R1 @ ATOM-ENTRY-UPDATED! OK?',
        f'{t["plain"]} S" text/plain; charset=utf-8" R1 @ ATOM-ENTRY-CONTENT! OK?',
        'R1 @ ATOM-ENTRY-AUTHOR+ REC S" Bea" R1 @ ATOM-PERSON-NAME! OK?',
        # Text of an XML media type.
        'F1 @ ATOM-FEED-ENTRY+ REC S" urn:example:entry:xml" R1 @ ATOM-ENTRY-ID! OK?',
        'S" XML" ATOM-TEXT-TEXT R1 @ ATOM-ENTRY-TITLE! OK?',
        'S" 2026-12-13T17:00:00Z" R1 @ ATOM-ENTRY-UPDATED! OK?',
        f'{t["xml"]} S" application/xml" R1 @ ATOM-ENTRY-CONTENT! OK?',
        # Binary content in Base64, which asks for a summary.
        'F1 @ ATOM-FEED-ENTRY+ REC S" urn:example:entry:png" R1 @ ATOM-ENTRY-ID! OK?',
        'S" Picture" ATOM-TEXT-TEXT R1 @ ATOM-ENTRY-TITLE! OK?',
        'S" 2026-12-13T16:00:00Z" R1 @ ATOM-ENTRY-UPDATED! OK?',
        'S" A picture" ATOM-TEXT-TEXT R1 @ ATOM-ENTRY-SUMMARY! OK?',
        'PNG64$ S" image/png" R1 @ ATOM-ENTRY-CONTENT! OK?',
        # Content out of line, which asks for a summary too.
        'F1 @ ATOM-FEED-ENTRY+ REC S" urn:example:entry:ogg" R1 @ ATOM-ENTRY-ID! OK?',
        'S" Sound" ATOM-TEXT-TEXT R1 @ ATOM-ENTRY-TITLE! OK?',
        'S" 2026-12-13T15:00:00Z" R1 @ ATOM-ENTRY-UPDATED! OK?',
        'S" A sound" ATOM-TEXT-TEXT R1 @ ATOM-ENTRY-SUMMARY! OK?',
        'OGG$ S" audio/ogg" R1 @ ATOM-ENTRY-CONTENT-SRC! OK?',
        # No content, and so an alternate link.
        'F1 @ ATOM-FEED-ENTRY+ REC S" urn:example:entry:link" R1 @ ATOM-ENTRY-ID! OK?',
        'S" Link only" ATOM-TEXT-TEXT R1 @ ATOM-ENTRY-TITLE! OK?',
        'S" 2026-12-13T14:00:00Z" R1 @ ATOM-ENTRY-UPDATED! OK?',
        'R1 @ ATOM-ENTRY-LINK+ REC S" https://example.test/elsewhere" R1 @ ATOM-LINK-HREF! OK?',
        "ART",
    ]
    output = guest.run(lines)
    written = guest.written(round_trip(output))
    root = ET.fromstring(written)
    assert root.get(XML_LANG) == "en-GB"
    assert root.findtext(ATOM_NS + "title") == TRICKY["title"]
    assert root.find(ATOM_NS + "title").get("type") is None
    assert root.findtext(ATOM_NS + "subtitle") == TRICKY["subtitle"]
    assert root.find(ATOM_NS + "subtitle").get("type") == "html"
    assert root.findtext(ATOM_NS + "rights") == TRICKY["rights"]
    assert root.findtext(ATOM_NS + "updated") == "2026-12-13T20:00:00.25-05:00"
    author = root.find(ATOM_NS + "author")
    assert author.findtext(ATOM_NS + "name") == TRICKY["name"]
    assert author.findtext(ATOM_NS + "uri") == TRICKY["uri"]
    links = root.findall(ATOM_NS + "link")
    assert links[0].attrib == {
        "rel": "self", "href": "https://example.test/feed.atom", "type": "application/atom+xml"}
    assert links[1].get("rel") == "alternate"
    assert links[1].get("title") == TRICKY["link_title"]
    category = root.find(ATOM_NS + "category")
    assert category.get("label") == TRICKY["label"]
    assert category.get("scheme") == "https://example.test/terms"
    entries = root.findall(ATOM_NS + "entry")
    assert [entry.findtext(ATOM_NS + "id") for entry in entries] == [
        "urn:example:entry:html", "urn:example:entry:plain", "urn:example:entry:xml",
        "urn:example:entry:png", "urn:example:entry:ogg", "urn:example:entry:link"]
    html, plain, xml_entry, png, ogg, link = entries
    assert html.findtext(ATOM_NS + "title") == TRICKY["entry_title"]
    assert html.findtext(ATOM_NS + "summary") == TRICKY["summary"]
    assert html.find(ATOM_NS + "content").get("type") == "html"
    assert html.findtext(ATOM_NS + "content") == TRICKY["html"]
    assert html.find(ATOM_NS + "link").attrib == {
        "rel": "enclosure", "href": "https://example.test/a.ogg", "length": "2048"}
    assert plain.findtext(ATOM_NS + "content") == TRICKY["plain"]
    assert plain.find(ATOM_NS + "content").get("type") == "text/plain; charset=utf-8"
    assert plain.find(ATOM_NS + "author").findtext(ATOM_NS + "name") == "Bea"
    assert xml_entry.findtext(ATOM_NS + "content") == TRICKY["xml"]
    assert png.findtext(ATOM_NS + "content") == "iVBORw0KGgo="
    assert ogg.find(ATOM_NS + "content").attrib == {
        "type": "audio/ogg", "src": "https://example.test/b.ogg"}
    assert ogg.find(ATOM_NS + "content").text is None
    assert link.find(ATOM_NS + "content") is None
    assert link.find(ATOM_NS + "link").get("rel") == "alternate"


JSON_TRICKY = {
    "title": 'Controls \x00\x01\x1f, "quotes", back\\slash, </script>',
    "description": "Line separator \U0001f6f0️ and \t tab",
    "text": "  text with\r\nCRLF and NUL \x00  ",
    "html": "<p>café &amp; \U0001d504</p>",
    "tag": "東京",
    "name": "Zoë",
}


def test_built_json_feed_carries_every_field_exactly(guest):
    t = {key: guest.text(value) for key, value in JSON_TRICKY.items()}
    lines = [
        "SYN-VERSION-JSON-FEED-1_1 A1 FRESH JSON-FEED-NEW OK? F1 !",
        f"{t['title']} F1 @ SYN-FEED-TITLE! OK?",
        'S" https://example.test/" F1 @ SYN-FEED-HOME-URL! OK?',
        'S" https://example.test/feed.json" F1 @ SYN-FEED-FEED-URL! OK?',
        'S" https://example.test/feed.json?page=2" F1 @ SYN-FEED-NEXT-URL! OK?',
        f"{t['description']} F1 @ SYN-FEED-DESCRIPTION! OK?",
        f"F1 @ SYN-FEED-AUTHOR+ REC {t['name']} R1 @ SYN-AUTHOR-NAME! OK?",
        'S" https://example.test/zoe" R1 @ SYN-AUTHOR-URL! OK?',
        'F1 @ SYN-FEED-AUTHOR+ REC S" https://example.test/a.png" R1 @ SYN-AUTHOR-AVATAR! OK?',
        'F1 @ SYN-FEED-ENTRY+ REC S" item:both" R1 @ SYN-ENTRY-ID! OK? R1 @ R2 !',
        'S" https://example.test/1" R2 @ SYN-ENTRY-URL! OK? S" Both" R2 @ SYN-ENTRY-TITLE! OK?',
        'S" A summary" R2 @ SYN-ENTRY-SUMMARY! OK?',
        f"{t['text']} R2 @ SYN-ENTRY-CONTENT-TEXT! OK?",
        f"{t['html']} R2 @ SYN-ENTRY-CONTENT-HTML! OK?",
        'S" 2026-12-13t20:00:00z" R2 @ SYN-ENTRY-PUBLISHED! OK?',
        'S" 2026-12-13T21:00:00.5+01:00" R2 @ SYN-ENTRY-MODIFIED! OK?',
        f"{t['tag']} R2 @ SYN-ENTRY-TAG+ OK? S\" second\" R2 @ SYN-ENTRY-TAG+ OK?",
        'R2 @ SYN-ENTRY-AUTHOR+ REC S" Bea" R1 @ SYN-AUTHOR-NAME! OK?',
        'R2 @ SYN-ENTRY-ATTACHMENT+ REC S" https://example.test/a.mp3" R1 @ SYN-ATTACHMENT-URL! OK?',
        'S" audio/mpeg" R1 @ SYN-ATTACHMENT-MIME! OK? S" Episode" R1 @ SYN-ATTACHMENT-TITLE! OK?',
        '89012345 R1 @ SYN-ATTACHMENT-BYTES! S" 1800.25" R1 @ SYN-ATTACHMENT-DURATION! OK?',
        'R2 @ SYN-ENTRY-ATTACHMENT+ REC S" https://example.test/b.ogg" R1 @ SYN-ATTACHMENT-URL! OK?',
        'S" audio/ogg" R1 @ SYN-ATTACHMENT-MIME! OK? 0 R1 @ SYN-ATTACHMENT-BYTES!',
        'F1 @ SYN-FEED-ENTRY+ REC S" item:html" R1 @ SYN-ENTRY-ID! OK?',
        'S" " R1 @ SYN-ENTRY-CONTENT-HTML! OK?',
        "JRT",
    ]
    output = guest.run(lines)
    written = guest.written(round_trip(output))
    feed = json.loads(written)
    assert feed["version"] == "https://jsonfeed.org/version/1.1"
    assert feed["title"] == JSON_TRICKY["title"]
    assert feed["description"] == JSON_TRICKY["description"]
    assert feed["next_url"] == "https://example.test/feed.json?page=2"
    assert feed["authors"] == [
        {"name": JSON_TRICKY["name"], "url": "https://example.test/zoe"},
        {"avatar": "https://example.test/a.png"},
    ]
    assert "author" not in feed
    both, html = feed["items"]
    assert both["content_text"] == JSON_TRICKY["text"]
    assert both["content_html"] == JSON_TRICKY["html"]
    assert both["date_published"] == "2026-12-13t20:00:00z"
    assert both["tags"] == [JSON_TRICKY["tag"], "second"]
    assert both["authors"] == [{"name": "Bea"}]
    assert both["attachments"] == [
        {"url": "https://example.test/a.mp3", "mime_type": "audio/mpeg", "title": "Episode",
         "size_in_bytes": 89012345, "duration_in_seconds": 1800.25},
        {"url": "https://example.test/b.ogg", "mime_type": "audio/ogg", "size_in_bytes": 0},
    ]
    assert html == {"id": "item:html", "content_html": ""}
    # The duration goes out as the exact number the model holds.
    assert b'"duration_in_seconds":1800.25' in written


def test_json_feed_version_one_writes_its_singular_author(guest):
    lines = [
        "SYN-VERSION-JSON-FEED-1 A1 FRESH JSON-FEED-NEW OK? F1 !",
        'S" Version one" F1 @ SYN-FEED-TITLE! OK?',
        'F1 @ SYN-FEED-AUTHOR+ REC S" Ada" R1 @ SYN-AUTHOR-NAME! OK?',
        'F1 @ SYN-FEED-ENTRY+ REC S" one" R1 @ SYN-ENTRY-ID! OK? R1 @ R2 !',
        'S" Text" R2 @ SYN-ENTRY-CONTENT-TEXT! OK?',
        'R2 @ SYN-ENTRY-AUTHOR+ REC S" https://example.test/bea" R1 @ SYN-AUTHOR-URL! OK?',
        "JRT",
    ]
    written = guest.written(round_trip(guest.run(lines)))
    feed = json.loads(written)
    assert feed["version"] == "https://jsonfeed.org/version/1"
    assert feed["author"] == {"name": "Ada"} and "authors" not in feed
    assert feed["items"][0]["author"] == {"url": "https://example.test/bea"}
    assert "authors" not in feed["items"][0]


# ---------------------------------------------------------------------
# What a feed cannot carry
# ---------------------------------------------------------------------

def test_minimal_feeds_are_written(guest):
    status, count, untouched = wrote(guest.run(["AMIN", f"{1 << 20} AW"]))
    assert (status, untouched) == (OK, -1) and count > 0
    status, count, untouched = wrote(guest.run(["JMIN", f"{1 << 20} JW"]))
    assert (status, untouched) == (OK, -1) and count > 0


ATOM_REFUSALS = {
    # Required elements.
    "feed id": ("0 0 F1 @ _ATOM-FEED-ID + CARENA-SPAN!", MISSING),
    "feed title": ("0 F1 @ ATOM.FEED.TITLE-KIND !", MISSING),
    "feed updated": ("0 0 F1 @ _ATOM-FEED-UPDATED + CARENA-SPAN!", MISSING),
    "entry id": ("0 0 R1 @ _ATOM-ENTRY-ID + CARENA-SPAN!", MISSING),
    "entry title": ("0 R1 @ ATOM.ENTRY.TITLE-KIND !", MISSING),
    "entry updated": ("0 0 R1 @ _ATOM-ENTRY-UPDATED + CARENA-SPAN!", MISSING),
    "an author": ("F1 @ _ATOM-FEED-PERSONS + SYN-LIST-SIZE 0 FILL", MISSING),
    "content or an alternate link": (
        "0 R1 @ ATOM.ENTRY.CONTENT-KIND ! 0 0 R1 @ _ATOM-ENTRY-CONTENT + CARENA-SPAN!",
        MISSING),
    "a summary for content out of line": (
        '0 0 R1 @ _ATOM-ENTRY-CONTENT + CARENA-SPAN! '
        'OGG$ S" audio/ogg" R1 @ ATOM-ENTRY-CONTENT-SRC! OK?',
        MISSING),
    "a summary for Base64 content": (
        'PNG64$ S" image/png" R1 @ ATOM-ENTRY-CONTENT! OK?', MISSING),
    # Text XML cannot carry, and XHTML.
    "a control character": ("{ctl} ATOM-TEXT-TEXT F1 @ ATOM-FEED-TITLE! OK?", INVALID),
    "a noncharacter": ("{nonchar} ATOM-TEXT-TEXT F1 @ ATOM-FEED-TITLE! OK?", INVALID),
    "bytes that are not UTF-8": ("{bad} ATOM-TEXT-TEXT F1 @ ATOM-FEED-TITLE! OK?", INVALID),
    "an XHTML title": ("ATOM-TEXT-XHTML F1 @ ATOM.FEED.TITLE-KIND !", UNSUPPORTED),
    "XHTML content": ('DIV$ S" xhtml" R1 @ ATOM-ENTRY-CONTENT! OK?', UNSUPPORTED),
    "a kind no model has": ("7 R1 @ ATOM.ENTRY.TITLE-KIND !", INVALID),
    # Ids, dates, IRIs, types and languages.
    "an id that is no IRI": ('S" not an iri" F1 @ ATOM-FEED-ID! OK?', INVALID),
    "a relative id": ('S" items/1" R1 @ ATOM-ENTRY-ID! OK?', INVALID),
    "month 13": ('S" 2026-13-01T00:00:00Z" F1 @ ATOM-FEED-UPDATED! OK?', INVALID),
    "February 30": ('S" 2026-02-30T00:00:00Z" R1 @ ATOM-ENTRY-UPDATED! OK?', INVALID),
    "a lower-case t": ('S" 2026-12-13t20:00:00Z" F1 @ ATOM-FEED-UPDATED! OK?', INVALID),
    "a date with a space": ('S" 2026-12-13 20:00:00Z" R1 @ ATOM-ENTRY-PUBLISHED! OK?', INVALID),
    "an empty rel": ('F1 @ ATOM-FEED-LINK+ REC S" x" R1 @ ATOM-LINK-HREF! OK? 0 0 R1 @ _ATOM-LINK-REL + CARENA-SPAN!', INVALID),
    "an href with a space": ('F1 @ ATOM-FEED-LINK+ REC S" a b" R1 @ ATOM-LINK-HREF! OK?', INVALID),
    "a link type that is no media type": (
        'F1 @ ATOM-FEED-LINK+ REC S" not a type" R1 @ ATOM-LINK-TYPE! OK?', INVALID),
    "a length that is no number": (
        'F1 @ ATOM-FEED-LINK+ REC S" 12a" R1 @ ATOM-LINK-LENGTH! OK?', INVALID),
    "a language with an underscore": ('S" en_GB" F1 @ ATOM-FEED-LANG! OK?', INVALID),
    "an e-mail address with no @": (
        'F1 @ ATOM-FEED-AUTHOR+ REC S" Bea" R1 @ ATOM-PERSON-NAME! OK? S" bea" R1 @ ATOM-PERSON-EMAIL! OK?',
        INVALID),
    "a relative category scheme": (
        'F1 @ ATOM-FEED-CATEGORY+ REC S" t" R1 @ ATOM-CATEGORY-TERM! OK? S" terms" R1 @ ATOM-CATEGORY-SCHEME! OK?',
        INVALID),
    # Content its kind and type cannot carry.
    "a composite type": ('A$ S" multipart/mixed" R1 @ ATOM-ENTRY-CONTENT! OK?', INVALID),
    "binary content not in Base64": (
        'S" A summary" ATOM-TEXT-TEXT R1 @ ATOM-ENTRY-SUMMARY! OK? '
        'NOT64$ S" image/png" R1 @ ATOM-ENTRY-CONTENT! OK?', INVALID),
    "text beside a source": (
        'S" A summary" ATOM-TEXT-TEXT R1 @ ATOM-ENTRY-SUMMARY! OK? '
        'OGG$ S" audio/ogg" R1 @ ATOM-ENTRY-CONTENT-SRC! OK?', INVALID),
    "a kind its type does not give": ("ATOM-TEXT-HTML R1 @ ATOM.ENTRY.CONTENT-KIND !", INVALID),
    # What the reader would refuse.
    "two entries with one id": (
        'F1 @ ATOM-FEED-ENTRY+ REC S" urn:example:entry:1" R1 @ ATOM-ENTRY-ID! OK? '
        'S" Again" ATOM-TEXT-TEXT R1 @ ATOM-ENTRY-TITLE! OK? '
        'S" 2026-12-13T20:00:00Z" R1 @ ATOM-ENTRY-UPDATED! OK? S" x" 0 0 R1 @ ATOM-ENTRY-CONTENT! OK?',
        INVALID),
    "two alternate links alike": (
        'F1 @ ATOM-FEED-LINK+ REC S" https://a.test/" R1 @ ATOM-LINK-HREF! OK? '
        'F1 @ ATOM-FEED-LINK+ REC S" https://b.test/" R1 @ ATOM-LINK-HREF! OK?', INVALID),
}

ATOM_ACCEPTED = {
    "a leap day": 'S" 2024-02-29T23:59:60Z" F1 @ ATOM-FEED-UPDATED! OK?',
    "authors on every entry instead": (
        "F1 @ _ATOM-FEED-PERSONS + SYN-LIST-SIZE 0 FILL "
        'R1 @ ATOM-ENTRY-AUTHOR+ REC S" Bea" R1 @ ATOM-PERSON-NAME! OK?'),
    "an alternate link instead of content": (
        "0 R1 @ ATOM.ENTRY.CONTENT-KIND ! 0 0 R1 @ _ATOM-ENTRY-CONTENT + CARENA-SPAN! "
        'R1 @ ATOM-ENTRY-LINK+ REC S" https://a.test/" R1 @ ATOM-LINK-HREF! OK?'),
    "alternate links in two languages": (
        'F1 @ ATOM-FEED-LINK+ REC S" https://a.test/" R1 @ ATOM-LINK-HREF! OK? '
        'S" en" R1 @ ATOM-LINK-HREFLANG! OK? '
        'F1 @ ATOM-FEED-LINK+ REC S" https://b.test/" R1 @ ATOM-LINK-HREF! OK? '
        'S" fr" R1 @ ATOM-LINK-HREFLANG! OK?'),
}


def _refusal_lines(guest: Guest, mutation: str) -> str:
    return mutation.format(
        ctl=guest.text("a\x01b"), nonchar=guest.text("a￾b"), bad=guest.text(b"a\xffb"))


@pytest.mark.parametrize("case", list(ATOM_REFUSALS))
def test_atom_writer_refuses_what_it_cannot_carry(guest, case):
    mutation, expected = ATOM_REFUSALS[case]
    output = guest.run(["AMIN", _refusal_lines(guest, mutation), f"{1 << 20} AW"])
    assert wrote(output) == (expected, 0, -1), (case, output)


@pytest.mark.parametrize("case", list(ATOM_ACCEPTED))
def test_atom_writer_accepts_what_atom_allows(guest, case):
    output = guest.run(["AMIN", ATOM_ACCEPTED[case], "ART"])
    round_trip(output)


JSON_REFUSALS = {
    "an item id": ("0 0 R1 @ _SYN-ENTRY-ID + CARENA-SPAN!", MISSING),
    "item content": (
        "0 R1 @ SYN.ENTRY.CONTENT-REP ! 0 0 R1 @ _SYN-ENTRY-CONTENT-TEXT + CARENA-SPAN!",
        MISSING),
    "an attachment url": (
        'R1 @ SYN-ENTRY-ATTACHMENT+ REC S" audio/ogg" R1 @ SYN-ATTACHMENT-MIME! OK?', MISSING),
    "an attachment type": (
        'R1 @ SYN-ENTRY-ATTACHMENT+ REC S" https://a.test/a" R1 @ SYN-ATTACHMENT-URL! OK?',
        MISSING),
    "version 2": ("2 F1 @ SYN.FEED.VERSION !", UNSUPPORTED),
    "two authors in version 1": (
        "SYN-VERSION-JSON-FEED-1 F1 @ SYN.FEED.VERSION ! "
        'F1 @ SYN-FEED-AUTHOR+ REC S" A" R1 @ SYN-AUTHOR-NAME! OK? '
        'F1 @ SYN-FEED-AUTHOR+ REC S" B" R1 @ SYN-AUTHOR-NAME! OK?', UNSUPPORTED),
    "bytes that are not UTF-8": ("{bad} F1 @ SYN-FEED-TITLE! OK?", INVALID),
    "an author with nothing": ("F1 @ SYN-FEED-AUTHOR+ REC", INVALID),
    "a size below zero": (
        'R1 @ SYN-ENTRY-ATTACHMENT+ REC S" https://a.test/a" R1 @ SYN-ATTACHMENT-URL! OK? '
        'S" audio/ogg" R1 @ SYN-ATTACHMENT-MIME! OK? -1 R1 @ SYN-ATTACHMENT-BYTES!', INVALID),
    "a duration below zero": ('{attachment} S" -1" R1 @ SYN-ATTACHMENT-DURATION! OK?', INVALID),
    "a duration with a bare point": ('{attachment} S" 1." R1 @ SYN-ATTACHMENT-DURATION! OK?', INVALID),
    "a duration with a leading zero": ('{attachment} S" 01" R1 @ SYN-ATTACHMENT-DURATION! OK?', INVALID),
    "a duration with a space": ('{attachment} S"  1" R1 @ SYN-ATTACHMENT-DURATION! OK?', INVALID),
    "an attachment type that is no media type": (
        'R1 @ SYN-ENTRY-ATTACHMENT+ REC S" https://a.test/a" R1 @ SYN-ATTACHMENT-URL! OK? '
        'S" audio" R1 @ SYN-ATTACHMENT-MIME! OK?', INVALID),
    "feed_url equal to next_url": (
        'S" https://a.test/f" F1 @ SYN-FEED-FEED-URL! OK? S" https://a.test/f" F1 @ SYN-FEED-NEXT-URL! OK?',
        INVALID),
    "two items with one id": (
        'F1 @ SYN-FEED-ENTRY+ REC S" item-1" R1 @ SYN-ENTRY-ID! OK? S" x" R1 @ SYN-ENTRY-CONTENT-TEXT! OK?',
        INVALID),
    "a date with no time": ('S" 2026-12-13" R1 @ SYN-ENTRY-PUBLISHED! OK?', INVALID),
    "a URL with a space": ('S" https://a.test/a b" R1 @ SYN-ENTRY-URL! OK?', INVALID),
    "text its flags do not name": (
        'S" <p>x</p>" R1 @ SYN-ENTRY-CONTENT-HTML! OK? SYN-CONTENT-HTML R1 @ SYN.ENTRY.CONTENT-REP !',
        INVALID),
}

ATTACHMENT = (
    'R1 @ SYN-ENTRY-ATTACHMENT+ REC S" https://a.test/a" R1 @ SYN-ATTACHMENT-URL! OK? '
    'S" audio/ogg" R1 @ SYN-ATTACHMENT-MIME! OK?')


@pytest.mark.parametrize("case", list(JSON_REFUSALS))
def test_json_feed_writer_refuses_what_it_cannot_carry(guest, case):
    mutation, expected = JSON_REFUSALS[case]
    lines = mutation.format(bad=guest.text(b"a\xffb"), attachment=ATTACHMENT)
    output = guest.run(["JMIN", lines, f"{1 << 20} JW"])
    assert wrote(output) == (expected, 0, -1), (case, output)


def test_json_feed_writer_accepts_an_exponent_duration(guest):
    output = guest.run(["JMIN", ATTACHMENT, 'S" 1.5e3" R1 @ SYN-ATTACHMENT-DURATION! OK?', "JRT"])
    written = guest.written(round_trip(output))
    assert b'"duration_in_seconds":1.5e3' in written


# ---------------------------------------------------------------------
# The caller's bound
# ---------------------------------------------------------------------

@pytest.mark.parametrize("build, write", [("AMIN", "AW"), ("JMIN", "JW")])
def test_capacity_names_the_exact_size(guest, build, write):
    status, need, untouched = wrote(guest.run([build, f"0 {write}"]))
    assert status == CAPACITY and need > 0 and untouched == -1
    whole = guest.run([build, f"{1 << 20} {write}"])
    assert wrote(whole) == (OK, need, -1)
    expected = guest.written(need)
    assert wrote(guest.run([build, f"{need - 1} {write}"])) == (CAPACITY, need, -1)
    assert wrote(guest.run([build, f"{need} {write}"])) == (OK, need, -1)
    assert guest.written(need) == expected


@pytest.mark.parametrize("word", ["ATOM-FEED-ENCODE", "JSON-FEED-ENCODE"])
def test_the_destination_and_feed_are_checked(guest, word):
    output = guest.run([
        f"0 OUT @ CAP {word} . . CR",
        f"AMIN F1 @ 0 16 {word} . . CR",
        f"F1 @ OUT @ -1 {word} . . CR",
        "DEPTH . CR",
    ])
    assert output.split() == ["1", "0", "1", "0", "1", "0", "0"], output


def test_a_feed_needs_an_arena(guest):
    output = guest.run([
        "0 ATOM-FEED-NEW . . CR",
        "SYN-VERSION-JSON-FEED-1_1 0 JSON-FEED-NEW . . CR",
        "DEPTH . CR",
    ])
    assert output.split() == ["1", "0", "1", "0", "0"], output


# ---------------------------------------------------------------------
# The markup builder and the IRI screens under the writers
# ---------------------------------------------------------------------

def test_markup_builder_escapes_values_and_counts_past_its_buffer(guest):
    value = guest.text("<&>\"\t\n\r'")
    text = guest.text("a\rb<]]>")
    output = guest.run([
        f"OUT @ 256 XML-SET-OUTPUT S\" e\" XML-< S\" v\" {value} XML-ATTR! XML->",
        f"{text} XML-TEXT! 128640 XML-CHAR-REF! S\" e\" XML-</",
        "XML-OUTPUT-OK? . XML-OUTPUT-NEED . CR",
    ])
    expected = b"<e v=\"&lt;&amp;&gt;&quot;&#9;&#10;&#13;'\">a&#13;b&lt;]]&gt;&#128640;</e>"
    assert output.split() == ["-1", str(len(expected))], output
    document = guest.written(len(expected))
    assert document == expected
    element = ET.fromstring(document)
    assert element.get("v") == "<&>\"\t\n\r'"
    assert element.text == "a\rb<]]>\U0001f680"
    # Past the buffer's end bytes are counted, not written; 0 0 measures.
    output = guest.run([
        "OUT @ 4 XML-SET-OUTPUT S\" 0123456789\" XML-RAW! XML-OUTPUT-OK? .",
        "XML-OUTPUT-NEED . XML-OUTPUT-RESULT NIP . CR",
        "0 0 XML-SET-OUTPUT S\" a<c\" XML-TEXT! XML-OUTPUT-OK? . XML-OUTPUT-NEED . CR",
    ])
    assert output.split() == ["0", "10", "4", "0", "6"], output
    assert guest.written(4) == b"0123"


IRIS = [
    ("urn:uuid:60a76c80-d399-11d9-b93c-0003939e0af6", -1, -1),
    ("tag:example.test,2026:feed", -1, -1),
    ("https://example.test/~zo%C3%AB?q=1#top", -1, -1),
    ("https://example.test/café", -1, -1),
    ("x:", -1, -1),
    ("items/1", 0, -1),
    ("", 0, -1),
    ("1http://example.test/", 0, -1),
    ("not an iri", 0, 0),
    ("https://example.test/a b", 0, 0),
    ("https://example.test/<a>", 0, 0),
    ('https://example.test/"q"', 0, 0),
    ("https://example.test/%zz", 0, 0),
    ("https://example.test/%4", 0, 0),
    ("https://example.test/\x7f", 0, 0),
]


def test_iri_screens(guest):
    lines = [
        f"{guest.text(value)} 2DUP URI-IRI? . URI-IRI-REFERENCE? . CR"
        for value, _, _ in IRIS
    ]
    rows = [line.split() for line in guest.run(lines).strip().split("\n")]
    assert [(int(a), int(b)) for a, b in rows] == [(a, b) for _, a, b in IRIS]
