#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Streams' website publishing destination (P6.7): static HTML, feeds, templates, and Streams wiring.

Part 1 tests tui/applets/streams/site-publish.f directly on a RAM VFS with
home, site, and templates places plus an open web/http-listener.f (through
web_listener_harness.py so site-route.f serves the published files over HTTP/1.1):
- CommonMark Markdown renders to HTML with headings, paragraphs, emphasis,
  strong, code spans, code blocks, quotes, lists, horizontal rules, HTML
  escaping, safe http/https/relative links, and javascript: link stripping;
- posts write atomically to /posts/<slug>.html, /index.html, /feed.xml (Atom),
  and /feed.json (JSON Feed 1.1) in the site place, while /site-posts.json
  stays in the home place (absent from the public site);
- both feeds decode cleanly in Akashic's own decoders AND Python's XML/JSON
  parsers, with origin-independent urn:akashic: IDs that stay unchanged when
  the listener authority moves from 127.0.0.1:8080 to 127.0.0.1:9090;
- site-route.f serves the published index, post, Atom feed, and JSON Feed over
  HTTP/1.1 with 200 OK and their matching media types;
- republishing updates the same slug and keeps the original published date,
  colliding titles for distinct documents receive -2 suffixes, resending an
  exact version is idempotent, and reopening reloads /site-posts.json;
- custom /post.html and /index.html templates from the templates place
  override the built-in defaults;
- empty text, invalid UTF-8, digest mismatch, read-only places, and closed
  owners are refused without corrupting the site.

Part 2 tests Streams' integration with site-publish.f as a LATER-ROOT loaded
on first use from a system volume (NativeForth carry_later=True): preview,
two-tick lazy load without loading post-destination.f, approved send,
Library delivery recording, delivery.read without loading post-destination.f,
New Website Post, and Drafts view opening a Website draft in Pad with 0/0 limits.
"""

from __future__ import annotations

import hashlib
import json
import xml.etree.ElementTree as ET

import pytest

from native_forth import NativeForth
from web_listener_harness import Guest, body, get, header, status, suite as web_suite


DIRECT_PRELUDE = r"""
\ A 4 MiB RAM volume with /home, /site, /templates, /ro-site.
VARIABLE TV
VARIABLE T-VOL
VARIABLE P-HOME
VARIABLE P-SITE
VARIABLE P-TPL
VARIABLE P-ROSITE
VARIABLE T-SET
: T-SETUP  ( -- )
    4194304 A-XMEM ARENA-NEW THROW VFS-RAM-BINDING 0 VFS-NEW THROW TV !
    S" home" TV @ VFS-MKDIR THROW
    S" site" TV @ VFS-MKDIR THROW
    S" templates" TV @ VFS-MKDIR THROW
    S" ro-site" TV @ VFS-MKDIR THROW
    S" tv" PLACES-VOLUME THROW T-VOL !
    TV @ T-VOL @ PVOL-ATTACH THROW
    PLSET-NEW THROW T-SET !
    S" home" S" /home" PLACE-WRITABLE T-VOL @ PLACES-DECLARE THROW
        PLACE-WRITABLE SWAP T-SET @ PLSET-GRANT THROW P-HOME !
    S" site" S" /site" PLACE-WRITABLE T-VOL @ PLACES-DECLARE THROW
        PLACE-WRITABLE SWAP T-SET @ PLSET-GRANT THROW P-SITE !
    S" templates" S" /templates" PLACE-WRITABLE T-VOL @ PLACES-DECLARE THROW
        PLACE-WRITABLE SWAP T-SET @ PLSET-GRANT THROW P-TPL !
    S" rosite" S" /ro-site" PLACE-READ-ONLY T-VOL @ PLACES-DECLARE THROW
        PLACE-READ-ONLY SWAP T-SET @ PLSET-GRANT THROW P-ROSITE ! ;
T-SETUP

\ Reopen web_listener_harness's LSN with a chosen authority.
: LSN-OPEN-FOR  ( a u -- )
    LSN HLSN-OPEN? IF LSN HLSN-FINI THEN
    CONFIG HLSN-CONFIG-INIT
    ['] ACCEPT-PORT CONFIG HLSNC.ACCEPT-XT !
    ['] RELEASE-PORT CONFIG HLSNC.RELEASE-XT !
    1024 CONFIG HLSNC.HEAD-U ! 256 CONFIG HLSNC.RX-U !
    512 CONFIG HLSNC.REPLY-U ! 64 CONFIG HLSNC.SEND-U !
    CONFIG HLSNC.AUTHORITY-U ! CONFIG HLSNC.AUTHORITY-A !
    CONFIG LSN HLSN-INIT OK? 0 RELEASED ! ;

\ Clock & recorder hooks.
VARIABLE T-NOW-MS  1765823400000 T-NOW-MS !   \ 2025-12-15T18:30:00Z
: T-CLOCK  ( ctx -- ms status ) DROP T-NOW-MS @ 0 ;

VARIABLE T-HEARD
CREATE T-REC-ATT RID-SIZE ALLOT
CREATE T-REC-RES RID-SIZE ALLOT
VARIABLE T-REC-REV
CREATE T-REC-URI 256 ALLOT
VARIABLE T-REC-URI-U
CREATE T-REC-CID 64 ALLOT
: T-RECORD  ( owner ctx -- )
    DROP
    1 T-HEARD +!
    DUP SWDEST-F-ATTEMPT T-REC-ATT RID-COPY
    DUP SWDEST-F-RESOURCE T-REC-RES RID-COPY
    DUP SWDEST-F-REVISION T-REC-REV !
    DUP SWDEST-F-URI$ 256 MIN TUCK T-REC-URI SWAP MOVE T-REC-URI-U !
    SWDEST-F-CID$ DROP T-REC-CID 64 MOVE ;

CREATE T-SITE-ID RID-SIZE ALLOT
: T-INIT-ID  ( -- )
    S" 127.0.0.1:8080" LSN-OPEN-FOR
    S" test.site.identity" T-SITE-ID SHA3-256-HASH ;
T-INIT-ID

CREATE T-CFG-RAW SWDC-SIZE 7 + ALLOT  T-CFG-RAW 7 + -8 AND CONSTANT T-CFG
CREATE T-OWN-RAW SWDEST-SIZE 7 + ALLOT  T-OWN-RAW 7 + -8 AND CONSTANT T-OWN

: T-OPEN-WITH  ( tpl-place site-place ro? -- status )
    T-OWN SWDEST-OPEN? IF T-OWN SWDEST-CLOSE THEN
    T-OWN SWDEST-INIT
    T-CFG SWDC-INIT
    P-HOME @ T-CFG SWDC.HOME !
    T-CFG SWDC.READ-ONLY !
    T-CFG SWDC.SITE !
    T-CFG SWDC.TEMPLATES !
    LSN T-CFG SWDC.LISTENER !
    S" Fantasy Site" T-CFG SWDC.TITLE-U ! T-CFG SWDC.TITLE-A !
    ['] T-CLOCK T-CFG SWDC.CLOCK-XT !
    ['] T-RECORD T-CFG SWDC.RECORDER-XT !
    T-SITE-ID T-CFG SWDC.SITE-ID !
    T-CFG T-OWN SWDEST-OPEN ;

\ Write a file into a place for template tests (defined below T-DOC).
CREATE T-VREPL-RAW VREPL-SIZE 7 + ALLOT  T-VREPL-RAW 7 + -8 AND CONSTANT T-VREPL

\ Read a file from a place and print its bytes delimited by markers.
CREATE T-RBUF 32768 ALLOT
: SHOW-FILE  ( path-a path-u place -- )
    >R VFS-FF-READ R> PLACE-OPEN DUP IF
        NIP ." ERR " . CR EXIT
    THEN
    DROP >R
    T-RBUF 32768 R@ VFS-READ?
    R> VFS-CLOSE? DROP
    IF DROP ." READERR" CR EXIT THEN
    ." BEGIN" CR
    T-RBUF SWAP TYPE CR
    ." END" CR ;

\ Helper to publish a string buffer under doc-byte B and revision REV.
CREATE T-RES RID-SIZE ALLOT
CREATE T-DIG SHA3-256-LEN ALLOT
CREATE T-DOC 8192 ALLOT
VARIABLE T-DOC-U
: DOC-RESET  ( -- ) 0 T-DOC-U ! ;
: DOC+  ( a u -- ) T-DOC T-DOC-U @ + SWAP DUP T-DOC-U +! MOVE ;
: DOC-NL  ( -- ) 10 T-DOC T-DOC-U @ + C! 1 T-DOC-U +! ;
: PUT-DOC  ( path-a path-u place -- )
    -1 T-VREPL PLACE-VREPL! THROW
    T-DOC T-DOC-U @ T-VREPL VREPL-REPLACE THROW ;
: T-PUB  ( doc-byte rev -- status )
    >R T-RES RID-SIZE ROT FILL
    T-DOC T-DOC-U @ T-DIG SHA3-256-HASH
    T-DOC T-DOC-U @ T-RES R> T-DIG T-NOW-MS @ T-OWN SWDEST-PUBLISH ;

\ Decode /feed.xml and /feed.json with Akashic's own decoders.
CREATE T-ARENA-RAW CARENA-SIZE 7 + ALLOT  T-ARENA-RAW 7 + -8 AND CONSTANT T-ARENA
: CHECK-ATOM-DECODE  ( -- )
    S" /feed.xml" VFS-FF-READ P-SITE @ PLACE-OPEN THROW >R
    T-RBUF 32768 R@ VFS-READ? R> VFS-CLOSE? DROP THROW
    CARENA-HEAP-FREE 2 / CARENA-CHUNK MAX CARENA-CHUNK T-ARENA CARENA-INIT
    T-RBUF SWAP T-ARENA ATOM-FEED-DECODE .
    DUP ATOM.FEED.ID TYPE SPACE
    ATOM.FEED.COUNT @ . CR
    T-ARENA CARENA-FREE ;

: CHECK-JFEED-DECODE  ( -- )
    S" /feed.json" VFS-FF-READ P-SITE @ PLACE-OPEN THROW >R
    T-RBUF 32768 R@ VFS-READ? R> VFS-CLOSE? DROP THROW
    CARENA-HEAP-FREE 2 / CARENA-CHUNK MAX CARENA-CHUNK T-ARENA CARENA-INIT
    T-RBUF SWAP T-ARENA JSON-FEED-DECODE .
    DUP SYN.FEED.TITLE TYPE SPACE
    SYN.FEED.COUNT @ . CR
    T-ARENA CARENA-FREE ;
"""

DIRECT_SUITE = web_suite(
    ("tui/applets/streams/site-publish.f", "tui/applets/streams/site-route.f"),
    DIRECT_PRELUDE,
)


@pytest.fixture(scope="module")
def direct_guest() -> Guest:
    return Guest(DIRECT_SUITE)


def extract_block(output: str, index: int = 0) -> str:
    parts = output.replace("\r", "").split("BEGIN\n")
    assert len(parts) > index + 1, output
    body_text, _ = parts[index + 1].split("\nEND\n", 1)
    return body_text


def test_markdown_publish_feeds_republish_slug_dedup_reload_and_http_serve(direct_guest):
    out = direct_guest.run([
        "0 P-SITE @ 0 T-OPEN-WITH . CR",
        # Publish Post 1 (doc 1, rev 1) with rich Markdown, HTML escaping, and unsafe link.
        "DOC-RESET",
        'S" # A computer designed whole" DOC+ DOC-NL DOC-NL',
        'S" First paragraph with **bold**, *italic*, `code`, & <tag>." DOC+ DOC-NL DOC-NL',
        'S" See [docs](https://example.test/docs) and [bad](javascript:alert(1))." DOC+ DOC-NL DOC-NL',
        'S" ## Details" DOC+ DOC-NL DOC-NL',
        'S" > A quoted thought." DOC+ DOC-NL DOC-NL',
        'S" - one" DOC+ DOC-NL',
        'S" - two" DOC+ DOC-NL DOC-NL',
        'S" ```" DOC+ DOC-NL S" 1 2 + ." DOC+ DOC-NL S" ```" DOC+ DOC-NL DOC-NL',
        'S" ---" DOC+ DOC-NL',
        "1 1 T-PUB . T-HEARD @ . T-REC-URI T-REC-URI-U @ TYPE CR",
        # Idempotent resend of exact same version does not fire recorder twice.
        "1 1 T-PUB . T-HEARD @ . CR",
        'S" /posts/a-computer-designed-whole.html" P-SITE @ SHOW-FILE',
        'S" /index.html" P-SITE @ SHOW-FILE',
        'S" /feed.xml" P-SITE @ SHOW-FILE',
        'S" /feed.json" P-SITE @ SHOW-FILE',
        # Manifest stays in home place, NOT in public site place.
        'S" /site-posts.json" P-SITE @ SHOW-FILE',
        'S" /site-posts.json" P-HOME @ SHOW-FILE',
        "CHECK-ATOM-DECODE",
        "CHECK-JFEED-DECODE",
    ])
    lines = [ln.strip() for ln in out.replace("\r", "").split("\n") if ln.strip()]
    assert lines[0] == "0"
    assert lines[1] == "0 1 http://127.0.0.1:8080/posts/a-computer-designed-whole.html"
    assert lines[2] == "0 1"

    post_html = extract_block(out, 0)
    assert "<title>A computer designed whole - Fantasy Site</title>" in post_html
    assert "<h1>A computer designed whole</h1>" in post_html
    assert post_html.count("<h1>") == 1
    assert "<strong>bold</strong>" in post_html
    assert "<em>italic</em>" in post_html
    assert "<code>code</code>" in post_html
    assert "&amp; &lt;tag&gt;" in post_html
    assert '<a href="https://example.test/docs">docs</a>' in post_html
    assert "javascript:" not in post_html
    assert "<h2>Details</h2>" in post_html
    assert "<blockquote>" in post_html
    assert "<ul><li>" in post_html and "</li></ul>" in post_html
    assert "<pre><code>1 2 + .</code></pre>" in post_html
    assert "<hr>" in post_html

    index_html = extract_block(out, 1)
    assert '<a href="posts/a-computer-designed-whole.html">A computer designed whole</a>' in index_html
    assert 'href="feed.xml"' in index_html
    assert 'href="feed.json"' in index_html

    atom_xml = extract_block(out, 2)
    ns = {"a": "http://www.w3.org/2005/Atom"}
    root = ET.fromstring(atom_xml)
    site_id_hex = hashlib.sha3_256(b"test.site.identity").hexdigest()
    doc1_hex = (bytes([1]) * 32).hex()
    assert root.findtext("a:id", namespaces=ns) == f"urn:akashic:site:{site_id_hex}"
    assert root.findtext("a:title", namespaces=ns) == "Fantasy Site"
    entries = root.findall("a:entry", namespaces=ns)
    assert len(entries) == 1
    assert entries[0].findtext("a:id", namespaces=ns) == f"urn:akashic:post:{doc1_hex}"
    assert entries[0].findtext("a:title", namespaces=ns) == "A computer designed whole"
    assert entries[0].find("a:link", namespaces=ns).attrib["href"] == (
        "http://127.0.0.1:8080/posts/a-computer-designed-whole.html"
    )
    assert "<strong>bold</strong>" in (entries[0].findtext("a:content", namespaces=ns) or "")

    jfeed = json.loads(extract_block(out, 3))
    assert jfeed["version"] == "https://jsonfeed.org/version/1.1"
    assert jfeed["title"] == "Fantasy Site"
    assert jfeed["home_page_url"] == "http://127.0.0.1:8080/"
    assert jfeed["feed_url"] == "http://127.0.0.1:8080/feed.json"
    assert len(jfeed["items"]) == 1
    assert jfeed["items"][0]["id"] == f"urn:akashic:post:{doc1_hex}"
    assert jfeed["items"][0]["url"] == (
        "http://127.0.0.1:8080/posts/a-computer-designed-whole.html"
    )

    # /site-posts.json is absent from /site (ERR ...) and valid JSON in /home.
    assert "ERR " in out
    manifest = json.loads(extract_block(out, 4))
    assert manifest["version"] == 1
    assert len(manifest["posts"]) == 1
    assert len(manifest["deliveries"]) == 1
    assert f"0 urn:akashic:site:{site_id_hex} 1" in lines
    assert "0 Fantasy Site 1" in lines

    # Serve the published site place through site-route.f over HTTP/1.1.
    direct_guest.run(["LSN P-SITE @ 7 1 SSITE-SERVE OK?"])
    h = "127.0.0.1:8080"
    r_idx = direct_guest.exchange(get("/", host=h))
    assert status(r_idx) == 200
    assert "text/html" in (header(r_idx, "Content-Type") or "")
    assert body(r_idx) == index_html
    r_post = direct_guest.exchange(get("/posts/a-computer-designed-whole.html", host=h))
    assert status(r_post) == 200
    assert "text/html" in (header(r_post, "Content-Type") or "")
    assert body(r_post) == post_html
    r_xml = direct_guest.exchange(get("/feed.xml", host=h))
    assert status(r_xml) == 200
    assert body(r_xml) == atom_xml
    r_json = direct_guest.exchange(get("/feed.json", host=h))
    assert status(r_json) == 200
    assert "json" in (header(r_json, "Content-Type") or "")
    assert json.loads(body(r_json)) == jfeed
    # Private manifest is NOT served on the public site.
    assert status(direct_guest.exchange(get("/site-posts.json", host=h))) == 404

    # Move listener port -> 9090, republish doc 1 rev 2, publish colliding doc 2 rev 1,
    # then close & reopen and verify persistence + all three delivery keys.
    out2 = direct_guest.run([
        "CREATE KEY1 RID-SIZE ALLOT  T-OWN SWDEST-KEY KEY1 RID-COPY",
        'S" 127.0.0.1:9090" LSN-OPEN-FOR',
        "1765910000000 T-NOW-MS !",   # next day
        "DOC-RESET",
        'S" # A computer designed whole" DOC+ DOC-NL DOC-NL',
        'S" Updated body paragraph." DOC+ DOC-NL',
        "1 2 T-PUB . T-REC-URI T-REC-URI-U @ TYPE CR",
        "CREATE KEY2 RID-SIZE ALLOT  T-OWN SWDEST-KEY KEY2 RID-COPY",
        # Distinct document (doc 2) with identical title gets slug -2.
        "DOC-RESET",
        'S" # A computer designed whole" DOC+ DOC-NL DOC-NL',
        'S" Second distinct post." DOC+ DOC-NL',
        "2 1 T-PUB . T-REC-URI T-REC-URI-U @ TYPE CR",
        "CREATE KEY3 RID-SIZE ALLOT  T-OWN SWDEST-KEY KEY3 RID-COPY",
        # Reopen from /home/site-posts.json and verify all three keys resolve.
        "0 P-SITE @ 0 T-OPEN-WITH .",
        "KEY1 T-OWN SWDEST-POST@ . .",
        "KEY2 T-OWN SWDEST-POST@ . .",
        "KEY3 T-OWN SWDEST-POST@ . . CR",
        'S" /feed.xml" P-SITE @ SHOW-FILE',
        'S" /feed.json" P-SITE @ SHOW-FILE',
        "CHECK-ATOM-DECODE",
        "CHECK-JFEED-DECODE",
    ])
    lines2 = [ln.strip() for ln in out2.replace("\r", "").split("\n") if ln.strip()]
    assert lines2[0] == "0 http://127.0.0.1:9090/posts/a-computer-designed-whole.html"
    assert lines2[1] == "0 http://127.0.0.1:9090/posts/a-computer-designed-whole-2.html"
    assert lines2[2] == "0 0 2 0 2 0 2"   # open=0, three keys all (status=0, state=DELIVERED=2)

    atom2 = ET.fromstring(extract_block(out2, 0))
    assert atom2.findtext("a:id", namespaces=ns) == f"urn:akashic:site:{site_id_hex}"
    entries2 = atom2.findall("a:entry", namespaces=ns)
    assert len(entries2) == 2
    doc2_hex = (bytes([2]) * 32).hex()
    # Newest first: doc 2 at index 0, doc 1 at index 1.
    assert entries2[0].findtext("a:id", namespaces=ns) == f"urn:akashic:post:{doc2_hex}"
    assert entries2[1].findtext("a:id", namespaces=ns) == f"urn:akashic:post:{doc1_hex}"
    # Doc 1 kept its original published date and advanced its updated date.
    assert entries2[1].findtext("a:published", namespaces=ns) == "2025-12-15T18:30:00Z"
    assert entries2[1].findtext("a:updated", namespaces=ns) != "2025-12-15T18:30:00Z"
    # Links moved cleanly to port 9090.
    assert entries2[1].find("a:link", namespaces=ns).attrib["href"] == (
        "http://127.0.0.1:9090/posts/a-computer-designed-whole.html"
    )
    assert f"0 urn:akashic:site:{site_id_hex} 2" in lines2
    assert "0 Fantasy Site 2" in lines2


def test_custom_templates_and_refusals(direct_guest):
    out = direct_guest.run([
        'DOC-RESET S" <custom-post>{{title}}|{{root}}|{{body}}</custom-post>" DOC+',
        'S" /post.html" P-TPL @ PUT-DOC',
        'DOC-RESET S" <custom-index>{{site_title}}|{{feed_xml}}|{{posts}}</custom-index>" DOC+',
        'S" /index.html" P-TPL @ PUT-DOC',
        "P-TPL @ P-SITE @ 0 T-OPEN-WITH . CR",
        "DOC-RESET",
        'S" # Templated Post" DOC+ DOC-NL DOC-NL S" Hello template." DOC+ DOC-NL',
        "3 1 T-PUB . CR",
        'S" /posts/templated-post.html" P-SITE @ SHOW-FILE',
        'S" /index.html" P-SITE @ SHOW-FILE',
        # Refusals: empty text (LIMIT=4), bad digest (VERSION=5), invalid UTF-8 (LIMIT=4),
        # unknown key (NOT-FOUND=10), read-only site (READ-ONLY=8), closed owner (STATE=2).
        "0 0 T-RES 1 T-DIG 1000 T-OWN SWDEST-PUBLISH .",
        'DOC-RESET S" hi" DOC+ T-DOC T-DOC-U @ T-RES 1 T-DIG 1000 T-OWN SWDEST-PUBLISH .',
        "CREATE BADUTF 2 ALLOT  0xFF BADUTF C!  0xFE BADUTF 1+ C!",
        "BADUTF 2 T-RES 1 T-DIG 1000 T-OWN SWDEST-PUBLISH .",
        "CREATE NOKEY RID-SIZE ALLOT  NOKEY RID-SIZE 9 FILL",
        "NOKEY T-OWN SWDEST-POST@ . DROP",
        "0 P-ROSITE @ 0 T-OPEN-WITH .",
        'DOC-RESET S" # RO" DOC+ 4 1 T-PUB .',
        "T-OWN SWDEST-CLOSE 4 1 T-PUB . CR",
    ])
    lines = [ln.strip() for ln in out.replace("\r", "").split("\n") if ln.strip()]
    assert lines[0] == "0"
    assert lines[1] == "0"
    post_html = extract_block(out, 0)
    assert post_html == "<custom-post>Templated Post|../|<p>Hello template.</p>\n</custom-post>"
    index_html = extract_block(out, 1)
    assert index_html.startswith("<custom-index>Fantasy Site|feed.xml|<article>")
    assert "posts/templated-post.html" in index_html
    assert lines[-1] == "4 5 4 10 0 8 2"


# ---- Part 2: Streams wiring with LATER-ROOT lazy load ----

STREAMS_PRELUDE = r"""
\ RAM volume with /home (Streams home) and /site (public site).
VARIABLE VA
: T-VOLUME  ( -- )
    16777216 A-XMEM ARENA-NEW IF -1 THROW THEN
    VFS-RAM-BINDING 0 VFS-NEW ?DUP IF THROW THEN VA !
    S" home" VA @ VFS-MKDIR THROW
    S" site" VA @ VFS-MKDIR THROW ;
T-VOLUME

VARIABLE PVA  VARIABLE D-HOME  VARIABLE D-SITE  VARIABLE T-SET  VARIABLE P-SITE
: T-PLACES  ( -- )
    S" va" PLACES-VOLUME THROW PVA !  VA @ PVA @ PVOL-ATTACH THROW
    S" home" S" /home" PLACE-WRITABLE PVA @ PLACES-DECLARE THROW D-HOME !
    S" site" S" /site" PLACE-WRITABLE PVA @ PLACES-DECLARE THROW D-SITE !
    S" My Site" D-SITE @ PLACE-LABEL! THROW
    PLSET-NEW THROW T-SET !
    PLACE-WRITABLE D-HOME @ T-SET @ PLSET-GRANT THROW T-SET @ PLSET-HOME!
    PLACE-WRITABLE D-SITE @ T-SET @ PLSET-GRANT THROW P-SITE ! ;
T-PLACES
1765823400000 EPOCH!

\ Practice bindings: site place, drafts collection, and Website destination (no Bluesky).
CREATE BB-RAW PBB-SIZE 7 + ALLOT  BB-RAW 7 + -8 AND CONSTANT BB
CREATE COL-REF RREF-SIZE ALLOT  COL-REF RREF-INIT  COL-REF RREF.ID 32 55 FILL
CREATE COL-LOC QLOC-SIZE ALLOT
S" org.akashic.library" COL-REF COL-LOC QLOC-IDENTITY! THROW
CREATE SITE-REF RREF-SIZE ALLOT  SITE-REF RREF-INIT
SWDEST-DESTINATION-ID SITE-REF RREF.ID RID-COPY
CREATE SITE-LOC QLOC-SIZE ALLOT
S" org.akashic.streams" SITE-REF SITE-LOC QLOC-IDENTITY! THROW

CREATE BVW-RAW PBVIEW-SIZE 7 + ALLOT  BVW-RAW 7 + -8 AND CONSTANT BVW
BVW PBVIEW-INIT
: BUILD-PRACTICE  ( -- )
    BB PBB-INIT
    S" site" S" My Site" PBND-PLACES BB PBB-BINDING+ THROW DROP
    S" va" S" /site" PLACE-WRITABLE 0 0 BB PBB-PLACE!
    PBND-PLACES 0 S" site" BB PBB-ROLE+ THROW
    S" drafts" S" Drafts" PBND-RESOURCES BB PBB-BINDING+ THROW DROP
    S" org.akashic.library" COL-LOC 0 BB PBB-RESOURCE!
    PBND-RESOURCES 0 S" drafts" BB PBB-ROLE+ THROW
    S" website" S" Website" PBND-RESOURCES BB PBB-BINDING+ THROW DROP
    S" org.akashic.streams" SITE-LOC 1 BB PBB-RESOURCE!
    PBND-RESOURCES 1 S" destination" BB PBB-ROLE+ THROW
    PBND-RESOURCES 1 S" website" BB PBB-ROLE+ THROW
    BB PBB-BUILD THROW DROP 0 BVW PBVIEW-SET  BB PBB-FREE ;
BUILD-PRACTICE

\ Stub HTTP listener with authority 127.0.0.1:8080.
: _S-ACC  ( ctx -- port ior ) DROP 0 1 ;
: _S-REL  ( port ctx -- ) 2DROP ;
: _S-POLL ( ctx -- ) DROP ;
CREATE LCFG HLSN-CONFIG-SIZE ALLOT
CREATE LSN  HLSN-SIZE ALLOT
: LSN-SETUP  ( -- )
    LCFG HLSN-CONFIG-INIT
    S" 127.0.0.1:8080" LCFG HLSNC.AUTHORITY-U ! LCFG HLSNC.AUTHORITY-A !
    ['] _S-ACC LCFG HLSNC.ACCEPT-XT !
    ['] _S-REL LCFG HLSNC.RELEASE-XT !
    ['] _S-POLL LCFG HLSNC.POLL-XT !
    256 LCFG HLSNC.HEAD-U ! 256 LCFG HLSNC.REPLY-U !
    256 LCFG HLSNC.RX-U ! 256 LCFG HLSNC.SEND-U !
    LCFG LSN HLSN-INIT THROW ;
LSN-SETUP

\ Live Streams instance whose endpoint lends Desk's services.
_STREAMS-COMP-SETUP
STREAMS-COMP-DESC CINST-NEW THROW CONSTANT SI
CREATE SEP IENDPOINT-SIZE ALLOT  SEP IENDPOINT-INIT
: T-SERVICE  ( id-a id-u caller context -- service | 0 )
    2DROP
    2DUP S" org.akashic.practice.bindings" STR-STR= IF 2DROP BVW EXIT THEN
    2DUP S" org.akashic.fs.places" STR-STR= IF 2DROP T-SET @ EXIT THEN
    2DUP S" org.akashic.web.listener" STR-STR= IF 2DROP LSN EXIT THEN
    2DROP 0 ;

CREATE T-ID 64 ALLOT  VARIABLE T-ID-U  VARIABLE T-REQ  VARIABLE T-ASKED
0 T-REQ !  0 T-ASKED !
: T-INTENT  ( id-a id-u request context -- status )
    DROP T-REQ ! 64 MIN DUP T-ID-U ! T-ID SWAP CMOVE
    1 T-ASKED +! CBUS-S-OK ;
' T-SERVICE SEP IEND.SERVICE-XT !  ' T-INTENT SEP IEND.INTENT-XT !
SEP SI CINST.ENDPOINT !

: T-ID$  ( -- a u ) T-ID T-ID-U @ ;
: ARGS   ( -- value ) T-REQ @ CBR.ARGS ;
: RES    ( -- value ) T-REQ @ CBR.RESULT ;
: T-ANSWER  ( status -- )
    T-REQ @ CBR.STATUS ! T-REQ @ DUP CBR.COMPLETE-XT @ EXECUTE ;
: TICK   ( -- ) SI _STM-ACTIVATE _STM-POSTS-TICK ;
: TOAST$ ( -- a u ) _ASHELL-TOAST-MSG 2@ ;

80 24 SCR-NEW SCR-USE
: T-UP  ( -- )
    SI _STM-ACTIVATE
    0 0 24 80 RGN-NEW _STM-PANEL-INIT
    _STM-HOME-BIND _STM-FEEDS-OPEN _STM-SITE-OPEN _STM-POSTS-OPEN ;

\ Value helpers.
: SLOT  ( map k-a k-u idx -- map child ) 3 PICK CV-MAP-SLOT! THROW ;
: S.    ( k-a k-u map -- ) CV-MAP-FIND DUP CV-DATA@ SWAP CV-LEN@ TYPE SPACE ;
: N.    ( k-a k-u map -- ) CV-MAP-FIND CV-DATA@ . ;
: PROF. ( -- )
    S" profile" ARGS CV-MAP-FIND >R
    S" label" R@ S. S" graphemes" R@ N. S" bytes" R> N. CR ;

CREATE DOC-REF RREF-SIZE ALLOT
CREATE DOC-DIG SHA3-256-LEN ALLOT
CREATE DOC-HEX SHA3-256-HEX-LEN ALLOT
: SITE-TEXT$  ( -- a u ) S" # First site post" ;
: MAKE-SEND-REQ  ( approved? -- req )
    >R CBR-NEW THROW >R
    CPRINC-USER R@ CBR.PRINCIPAL !
    R> R> IF CBR-F-APPROVED OVER CBR.FLAGS ! THEN >R
    DOC-REF RREF-INIT DOC-REF RREF.ID 32 42 FILL
    SITE-TEXT$ DOC-DIG SHA3-256-HASH
    DOC-DIG DOC-HEX SHA3-256->HEX DROP
    5 R@ CBR.ARGS CV-MAP! THROW R@ CBR.ARGS
    S" destination" 0 SLOT SITE-LOC SWAP QLOC-VALUE! THROW
    XVER-RESOURCE$ 1 SLOT DOC-REF SWAP IRES-RREF! THROW
    XVER-REVISION$ 2 SLOT 1 SWAP CV-INT!
    XVER-DIGEST$ 3 SLOT >R DOC-HEX SHA3-256-HEX-LEN R> CV-STRING! THROW
    XVER-CONTENT$ 4 SLOT >R SITE-TEXT$ R> CV-STRING! THROW
    DROP R> ;

\ Drafts-page answers (a Website draft, a Notes doc with null destination, and a published draft).
CREATE SEAL 32 ALLOT  SEAL 32 7 FILL
CREATE ROW-REF RREF-SIZE ALLOT
VARIABLE PG-LIST
: DESCRIBED-ANSWER  ( -- )
    3 RES CV-MAP! THROW RES
    S" collection_domain_revision" 0 SLOT 1 SWAP CV-INT!
    S" request_digest" 1 SLOT >R
        SEAL DOC-HEX SHA3-256->HEX DROP DOC-HEX 64 R> CV-STRING! THROW
    S" title" 2 SLOT >R S" Drafts" R> CV-STRING! THROW DROP
    CBUS-S-OK T-ANSWER ;

VARIABLE RW-ID  VARIABLE RW-TA  VARIABLE RW-TU  VARIABLE RW-KIND  VARIABLE RW-DELIV
: ROW!  ( index -- )
    PG-LIST @ CV-LIST-NTH >R
    5 R@ CV-MAP! THROW R@
    S" resource" 0 SLOT >R
        ROW-REF RREF-INIT ROW-REF RREF.ID 32 RW-ID @ FILL
        ROW-REF R> IRES-RREF! THROW
    S" domain_revision" 1 SLOT 1 SWAP CV-INT!
    S" title" 2 SLOT >R RW-TA @ RW-TU @ R> CV-STRING! THROW
    S" destination" 3 SLOT
        RW-KIND @ IF >R SWDEST-PROFILE$ R> CV-STRING! THROW ELSE CV-NULL! THEN
    S" deliveries" 4 SLOT
        RW-DELIV @ IF
            1 OVER CV-LIST! THROW
            0 SWAP CV-LIST-NTH >R 1 R@ CV-MAP! THROW R@
            S" outcome" 0 SLOT >R S" delivered" R> CV-STRING! THROW
            DROP R> DROP
        ELSE
            0 SWAP CV-LIST! THROW
        THEN
    DROP R> DROP ;
: ROW  ( id title-a title-u site? delivered? index -- )
    >R RW-DELIV ! RW-KIND ! RW-TU ! RW-TA ! RW-ID ! R> ROW! ;
: SITE-DRAFTS-PAGE  ( -- )
    2 RES CV-MAP! THROW RES
    S" documents" 0 SLOT 3 OVER CV-LIST! THROW PG-LIST !
    81 S" Hello Site Draft" -1 0 0 ROW
    82 S" Private Note" 0 0 1 ROW
    83 S" Already Published" -1 -1 2 ROW
    S" next" 1 SLOT CV-NULL! DROP
    CBUS-S-OK T-ANSWER ;
"""

STREAMS_FIRST_USE = NativeForth(
    ("tui/applets/streams/streams.f",),
    system_modules=("networking.f",),
    prelude=tuple(STREAMS_PRELUDE.strip().splitlines()),
    carry_later=True,
)


def test_streams_applet_lazy_loads_website_destination_publishes_and_lists_drafts():
    output = STREAMS_FIRST_USE.run([
        "T-UP",
        # At boot neither later-root destination is loaded.
        "SWDEST-ENTRIES @ . SPDEST-ENTRIES @ . CR",
        # Preview asks for lazy load and names the website + listener authority.
        "0 MAKE-SEND-REQ DUP SI _STM-CAP-SEND-PREVIEW .",
        'S" action" 2 PICK CBR.RESULT S. CBR-FREE TOAST$ TYPE CR',
        # Two ticks load site-publish.f while Bluesky stays unloaded.
        "TICK TICK SWDEST-ENTRIES @ 0<> . SPDEST-ENTRIES @ . CR",
        # Approved send publishes and returns delivery locator.
        "-1 MAKE-SEND-REQ DUP SI _STM-CAP-SEND-H .",
        "CREATE DELIV-LOC QLOC-SIZE ALLOT",
        'S" delivery" 2 PICK CBR.RESULT CV-MAP-FIND DELIV-LOC QLOC-VALUE@ .',
        "CBR-FREE CR",
        # Published file exists in /site.
        'S" /posts/first-site-post.html" VFS-FF-READ P-SITE @ PLACE-OPEN DUP . SWAP IF DROP ELSE VFS-CLOSE? DROP THEN CR',
        # Tick asks Library to record the website delivery.
        "TICK T-ASKED @ . T-ID$ TYPE SPACE",
        'S" destination" ARGS S.',
        'S" outcome" ARGS S.',
        'S" uri" ARGS S.',
        'S" cid" ARGS CV-MAP-FIND CV-LEN@ . CR',
        # Answer record-delivery, then read delivery via delivery.read without loading Bluesky.
        "CBUS-S-OK T-ANSWER TICK",
        "CBR-NEW THROW DUP CBR.ARGS DELIV-LOC SWAP QLOC-VALUE! THROW",
        "DUP SI _STM-CAP-DELIVERY-H .",
        'S" state" 2 PICK CBR.RESULT S. CBR-FREE',
        "SPDEST-ENTRIES @ . CR",
        # Following a delivered post re-offers record-delivery to Library; answer it.
        "TICK CBUS-S-OK T-ANSWER TICK",
        # New Website Post asks Library for status, creates markdown draft for website,
        # and opens it in Pad with 0/0 unbounded limits.
        "SI _STM-ACTIVATE _STM-NEW-SITE-POST TICK",
        "T-ID$ TYPE CR",
        "1 RES CV-MAP! THROW RES",
        'S" logical_generation" 0 SLOT 9 SWAP CV-INT! DROP',
        "CBUS-S-OK T-ANSWER TICK",
        "T-ID$ TYPE SPACE",
        'S" title" ARGS S.',
        'S" media_type" ARGS S.',
        'S" destination" ARGS S. CR',
        "1 RES CV-MAP! THROW RES",
        "XVER-RESOURCE$ 0 SLOT DOC-REF SWAP IRES-RREF! THROW DROP",
        "CBUS-S-OK T-ANSWER TICK",
        "T-ID$ TYPE SPACE PROF.",
        "CBUS-S-OK T-ANSWER TICK",
        # Drafts view lists Website drafts, skips Notes & delivered drafts, and opens in Pad with 0/0.
        "_STM-OPEN-DRAFTS TICK T-ID$ TYPE CR",
        "DESCRIBED-ANSWER TICK T-ID$ TYPE CR",
        "SITE-DRAFTS-PAGE TICK _STM-DRAFT-N .",
        "0 _STM-DRAFT-NTH DUP _SDR-RID + C@ . DUP _SDR-TITLE-A + @ SWAP _SDR-TITLE-U + @ TYPE CR",
        "0 _STM-DRAFT-OPEN TICK T-ID$ TYPE SPACE PROF.",
    ], 4_000_000_000).decode("utf-8", errors="replace")
    assert "??" not in output and "not found" not in output, output[-3000:]
    rows = [ln.strip() for ln in output.replace("\r", "").split("\n") if ln.strip()]
    assert rows == [
        "0 0",
        "0 Publish to Website (http://127.0.0.1:8080) Loading website publishing",
        "-1 0",
        "0 0",
        "0",
        "1 library.document.record-delivery org.akashic.streams/site.publish "
        "delivered http://127.0.0.1:8080/posts/first-site-post.html 64",
        "0 delivered 0",
        "library.status",
        "library.document.create Website post text/markdown org.akashic.streams/site.publish",
        "resource.edit Website 0 0",
        "library.collection.describe",
        "library.document.facts",
        "1 81 Hello Site Draft",
        "resource.edit Website 0 0",
    ]
