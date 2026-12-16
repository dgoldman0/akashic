#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Streams' site route, serving a bound place read-only over the listener.

tui/applets/streams/site-route.f answers GET and HEAD with the files of
one place.  These checks serve the place `site`, the folder /site of a RAM
volume, through a place set that grants it read-only, on a listener over
memory ports (web_listener_harness.py).  The volume holds a folder beside
the site, /secret, which no request may reach, and symbolic links out of
the site and within it.

- a file goes with its exact bytes and length and the media type its name
  gives; HEAD sends the same header block with no body;
- a path ending in "/" serves that folder's index.html, a folder named
  without its slash is answered 301 to the slashed path, and a folder with
  no index.html, a missing file, or a query on a missing file 404;
- percent-encoded names are decoded, and a large file goes in many sends;
- no path leaves the place: "." and ".." segments, empty segments, and
  links that point out are answered 404, and an escape the parser refuses
  400, while a link that stays in the place serves its file;
- every method but GET and HEAD is answered 405 with Allow: GET, HEAD;
- SSITE-PLACE finds the place a binding with the role "site" names, and
  nothing without one;
- once its owner releases the route, the site is gone.
"""

from __future__ import annotations

import pytest

from web_listener_harness import Guest, body, get, header, status, suite


BIG = bytes(65 + index % 26 for index in range(3000))
CAFE = "café.txt".encode()

SITE = r"""
\ A RAM binding that also reads symbolic links, whose targets follow the
\ binding ids their entries were given.
CREATE _TC-OPS VFS-OPS-SIZE ALLOT
CREATE _TC-BINDING VFS-BINDING-DESC-SIZE ALLOT
VARIABLE _RL-BUF  VARIABLE _RL-CAP  VARIABLE _RL-TA  VARIABLE _RL-TU
: T-RL-RETURN  ( a u -- actual ior )  _RL-TU ! _RL-TA !
    _RL-CAP @ 0= IF _RL-TU @ 0 EXIT THEN
    _RL-TU @ _RL-CAP @ > IF 0 VFS-E-OVERFLOW EXIT THEN
    _RL-TA @ _RL-BUF @ _RL-TU @ MOVE _RL-TU @ 0 ;
: T-READLINK  ( buf cap inode vfs -- actual ior )
    DROP >R _RL-CAP ! _RL-BUF ! R> IN.BID @
    DUP 100 = IF DROP S" ../secret/key" T-RL-RETURN EXIT THEN
    DUP 101 = IF DROP S" /secret/key" T-RL-RETURN EXIT THEN
    DUP 102 = IF DROP S" about.html" T-RL-RETURN EXIT THEN
    DROP 0 VFS-E-CORRUPT ;
: T-LINK  ( name-a name-u bid parent vfs -- )
    >R >R >R VFS-T-SYMLINK R> 1 R> R> VFS-CACHE-DENTRY
    ?DUP IF THROW THEN DROP ;
VARIABLE VA  VARIABLE PV  VARIABLE D-SITE  VARIABLE SITE-SET  VARIABLE P-SITE
: T-VFS  ( binding -- vfs )
    524288 A-XMEM ARENA-NEW IF -1 THROW THEN
    SWAP 0 VFS-NEW ?DUP IF THROW THEN ;
\ A file named NAME in the current folder, holding DATA.
: T-FILE  ( data-a data-u name-a name-u -- )
    2DUP VA @ VFS-MKFILE? THROW DROP
    VFS-FF-WRITE VA @ VFS-OPEN? THROW >R
    R@ VFS-WRITE? THROW DROP R> VFS-CLOSE ;
CREATE BIG 3000 ALLOT
CREATE CAFE 99 C, 97 C, 102 C, 195 C, 169 C, 46 C, 116 C, 120 C, 116 C,
: T-VOLUME  ( -- )
    3000 0 DO I 26 MOD 65 + BIG I + C! LOOP
    VFS-RAM-OPS _TC-OPS VFS-OPS-SIZE MOVE
    VFS-RAM-BINDING _TC-BINDING VFS-BINDING-DESC-SIZE MOVE
    _TC-OPS _TC-BINDING VB.OPS !
    ['] T-READLINK _TC-OPS VFS-OP-READLINK CELLS + !
    _TC-BINDING VB.CAPS DUP @ VFS-CAP-READLINK OR SWAP !
    _TC-BINDING T-VFS VA !
    S" site" VA @ VFS-MKDIR THROW  S" secret" VA @ VFS-MKDIR THROW
    S" /secret" VA @ VFS-CD? THROW  S" hidden" S" key" T-FILE
    S" /site" VA @ VFS-CD? THROW
    S" <p>home</p>" S" index.html" T-FILE
    S" <p>about</p>" S" about.html" T-FILE
    S" <feed/>" S" feed.atom" T-FILE
    S" cafe" CAFE 9 T-FILE
    BIG 3000 S" big.bin" T-FILE
    S" empty.txt" VA @ VFS-MKFILE? THROW DROP
    S" docs" VA @ VFS-MKDIR THROW  S" sub" VA @ VFS-MKDIR THROW
    S" /site/docs" VA @ VFS-CD? THROW  S" <p>docs</p>" S" index.html" T-FILE
    S" /" VA @ VFS-CD? THROW
    S" out" 100 S" /site" VA @ VFS-RESOLVE VA @ T-LINK
    S" abs" 101 S" /site" VA @ VFS-RESOLVE VA @ T-LINK
    S" alias" 102 S" /site" VA @ VFS-RESOLVE VA @ T-LINK ;
: T-PLACES  ( -- )
    S" va" PLACES-VOLUME THROW PV !
    VA @ PV @ PVOL-ATTACH THROW
    S" site" S" /site" PLACE-READ-ONLY PV @ PLACES-DECLARE THROW D-SITE !
    PLSET-NEW THROW SITE-SET !
    PLACE-READ-ONLY D-SITE @ SITE-SET @ PLSET-GRANT THROW P-SITE ! ;
T-VOLUME T-PLACES
: SERVE  ( -- ) LSN P-SITE @ 7 1 SSITE-SERVE OK? ;

\ A binding record that binds the place site, with the role ROLE, and a
\ view that reads it.
CREATE BLD PBB-SIZE ALLOT
CREATE VIEW PBVIEW-SIZE ALLOT
: BINDINGS  ( role-a role-u -- view )
    BLD PBB-INIT
    S" site" S" Site" PBND-PLACES BLD PBB-BINDING+ OK? >R
    S" va" S" /site" PLACE-READ-ONLY 0 R@ BLD PBB-PLACE!
    PBND-PLACES R> 2SWAP BLD PBB-ROLE+ OK?
    BLD PBB-BUILD OK? DROP BLD PBB-FREE
    VIEW PBVIEW-INIT 0 VIEW PBVIEW-SET VIEW ;
"""

SUITE = suite(("tui/applets/streams/site-route.f",), SITE)


@pytest.fixture(scope="module")
def guest() -> Guest:
    machine = Guest(SUITE)
    machine.run(["SERVE"])
    return machine


def test_files_go_with_their_bytes_length_and_type(guest):
    reply = guest.exchange(get("/about.html"))
    assert status(reply) == 200, reply
    assert header(reply, "Content-Type") == "text/html; charset=utf-8"
    assert header(reply, "Content-Length") == "12"
    assert body(reply) == "<p>about</p>"
    assert header(guest.exchange(get("/feed.atom")), "Content-Type") == "application/atom+xml"
    empty = guest.exchange(get("/empty.txt"))
    assert status(empty) == 200 and header(empty, "Content-Length") == "0"
    assert body(empty) == ""
    assert body(guest.exchange(get("/about.html?view=1"))) == "<p>about</p>"


def test_head_sends_the_header_block_alone(guest):
    reply = guest.exchange(get("/about.html", "HEAD"))
    assert status(reply) == 200, reply
    assert header(reply, "Content-Length") == "12"
    assert reply.endswith("\r\n\r\n") and body(reply) == ""


def test_folders_serve_their_index_and_gain_their_slash(guest):
    assert body(guest.exchange(get("/"))) == "<p>home</p>"
    assert body(guest.exchange(get("/docs/"))) == "<p>docs</p>"
    moved = guest.exchange(get("/docs"))
    assert status(moved) == 301, moved
    assert header(moved, "Location") == "/docs/"
    assert header(moved, "Content-Length") == "0"
    assert header(guest.exchange(get("/sub?x=1")), "Location") == "/sub/"
    assert status(guest.exchange(get("/sub/"))) == 404
    assert status(guest.exchange(get("/missing.html"))) == 404
    assert status(guest.exchange(get("/missing.html?x=1"))) == 404


def test_encoded_names_and_large_files(guest):
    cafe = guest.exchange(get("/caf%C3%A9.txt"))
    assert status(cafe) == 200, cafe
    assert body(cafe) == "cafe"
    big = guest.exchange(get("/big.bin"), pumps=400)
    assert header(big, "Content-Type") == "application/octet-stream"
    assert header(big, "Content-Length") == str(len(BIG))
    assert body(big) == BIG.decode()


def test_no_path_leaves_the_place(guest):
    for path in (
        "/../secret/key",
        "/docs/../about.html",
        "/./about.html",
        "//about.html",
        "/docs//index.html",
        "/docs/..",
        "/out",
        "/abs",
    ):
        reply = guest.exchange(get(path))
        assert status(reply) == 404, (path, reply)
    # The parser refuses an escape that stands for a dot or a slash.
    assert status(guest.exchange(get("/%2E%2E/secret/key"))) == 400
    assert status(guest.exchange(get("/docs%2Findex.html"))) == 400
    # A link that stays in the place serves its file.
    assert body(guest.exchange(get("/alias"))) == "<p>about</p>"


def test_methods_that_would_change_the_site_are_refused(guest):
    for method in ("POST", "PUT", "DELETE", "PATCH", "OPTIONS"):
        reply = guest.exchange(get("/about.html", method))
        assert status(reply) == 405, (method, reply)
        assert header(reply, "Allow") == "GET, HEAD"
        assert header(reply, "Content-Length") == "0"
    # The site is as it was.
    assert body(guest.exchange(get("/about.html"))) == "<p>about</p>"


def test_the_site_role_names_the_place(guest):
    names = guest.text("site")
    other = guest.text("archive")
    output = guest.run([
        f"{names} BINDINGS SITE-SET @ SSITE-PLACE P-SITE @ = .",
        f"{other} BINDINGS SITE-SET @ SSITE-PLACE .",
        f"{names} BINDINGS 0 SSITE-PLACE .",
        "VIEW PBVIEW-INIT VIEW SITE-SET @ SSITE-PLACE . CR",
    ])
    assert output.split() == ["-1", "0", "0", "0"], output


def test_release_withdraws_the_site(guest):
    output = guest.run(["7 1 LSN HLSN-RELEASE-OWNER . 5 PUMP LSN HLSN-ROUTES@ . CR"])
    assert output.split() == ["0", "0"], output
    assert status(guest.exchange(get("/about.html"))) == 404
    guest.run(["SERVE"])
    assert body(guest.exchange(get("/about.html"))) == "<p>about</p>"
