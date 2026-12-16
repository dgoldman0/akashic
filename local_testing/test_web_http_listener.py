#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The cooperative HTTP listener, its prefix routes and HEAD, over memory ports.

web/http-listener.f runs connections over a router built from the routes
owners register.  These checks run it on the native runtime over memory
ports (net/transports/memory-duplex.f): an acceptor here hands the
listener one server end at a time while the check writes the request to
the client end and reads what comes back.

- a request reaches its route, and a request for no route is answered 404,
  as is every request while no owner holds a route;
- a prefix route (HROUTER-ADD-PREFIX) owns every path its path begins, the
  longest prefix wins, an exact route beats a prefix route, and a route of
  method "*" takes any method only when no route of the method does;
- a request path no route may name, such as one with a lower-case or
  needless percent-encoding, is answered 400, a Host other than the
  listener's authority 421, and a well-formed percent-encoded path reaches
  its route;
- an authority that names the IPv4 loopback answers to both its names,
  127.0.0.1 and localhost, with the same port, and to no other;
- a response whose body is omitted (HRESP-OMIT-BODY) sends its header block
  with the body's Content-Length and never reads the body;
- releasing an owner cancels the live connections, the router is rebuilt
  without its routes once none is live, and each route's context goes to
  its free word exactly once;
- connections are independent: two run side by side, each to its end.
"""

from __future__ import annotations

import pytest

from web_listener_harness import Guest, body, get, replies, status, suite


ROUTES = r"""
\ The fixture route: its operation keeps the method and target it saw, and
\ its response body is that text, which SOURCE reads in pieces.  With
\ OMIT? set, the response omits its body as a HEAD answer does.
256 CONSTANT OP-U
VARIABLE STARTS  VARIABLE CLEANUPS  VARIABLE FREES  VARIABLE READS
VARIABLE OMIT?  VARIABLE CUR-OP  VARIABLE CUR-RESP
: OP.U  ( op -- a ) ;
: OP.TEXT  ( op -- a ) 8 + ;
: TEXT+  ( a u op -- )
    >R R@ OP.U @ OVER + OP-U 8 - > IF 2DROP R> DROP EXIT THEN
    R@ OP.TEXT R@ OP.U @ + SWAP DUP R> OP.U +! MOVE ;
: SOURCE  ( offset scratch requested op -- count source-status )
    1 READS +!
    >R ROT R@ OP.U @ OVER -
    ?DUP 0= IF 2DROP DROP R> DROP 0 HRESP-SOURCE-S-END EXIT THEN
    ROT MIN SWAP R> OP.TEXT + ROT 2 PICK MOVE HRESP-SOURCE-S-OK ;
: START  ( exchange op context -- outcome )
    DROP CUR-OP ! 1 STARTS +!
    DUP HCONN-BODY-DISCARD DROP
    DUP HCONN-REQUEST@ DUP WREQ-METHOD CUR-OP @ TEXT+
    S"  " CUR-OP @ TEXT+ WREQ-TARGET CUR-OP @ TEXT+
    HCONN-RESPONSE@ CUR-RESP !
    200 CUR-RESP @ HRESP-BEGIN OK?
    S" text/plain" CUR-RESP @ HRESP-CONTENT-TYPE OK?
    CUR-OP @ OP.U @ CUR-OP @ ['] SOURCE CUR-RESP @ HRESP-BODY-SOURCE OK?
    OMIT? @ IF CUR-RESP @ HRESP-OMIT-BODY OK? THEN
    CUR-RESP @ HRESP-SEAL OK? HROUTE-OUTCOME-RESPONSE ;
: POLL  ( exchange op context -- outcome ) 2DROP DROP HROUTE-OUTCOME-FAILED ;
: CANCEL  ( exchange op context -- outcome ) 2DROP DROP HROUTE-OUTCOME-CANCELLED ;
: CLEANUP  ( exchange op context -- error ) 2DROP DROP 1 CLEANUPS +! 0 ;
: FREE-CONTEXT  ( context -- ) DROP 1 FREES +! ;
CREATE ROUTE HLSN-ROUTE-SIZE ALLOT
\ Add a route for METHOD and PATH, a prefix route when PREFIX? is set, of
\ owner OWNER generation 1.
: ADD  ( method-a method-u path-a path-u prefix? owner -- status )
    ROUTE HLSN-ROUTE-INIT
    ROUTE HLSNR.OWNER-ID ! 1 ROUTE HLSNR.OWNER-GEN !
    IF HROUTE-F-PREFIX ROUTE HLSNR.FLAGS ! THEN
    ROUTE HLSNR.PATH-U ! ROUTE HLSNR.PATH-A !
    ROUTE HLSNR.METHOD-U ! ROUTE HLSNR.METHOD-A !
    OP-U ROUTE HLSNR.OPERATION !
    ['] START ROUTE HLSNR.START-XT ! ['] POLL ROUTE HLSNR.POLL-XT !
    ['] CANCEL ROUTE HLSNR.CANCEL-XT ! ['] CLEANUP ROUTE HLSNR.CLEANUP-XT !
    ['] FREE-CONTEXT ROUTE HLSNR.FREE-XT !
    ROUTE LSN HLSN-ROUTE-ADD ;
\ Open the listener again for the authority A U, its other settings kept.
: SETUP-FOR  ( a u -- )
    LSN HLSN-FINI
    CONFIG HLSNC.AUTHORITY-U ! CONFIG HLSNC.AUTHORITY-A !
    CONFIG LSN HLSN-INIT OK? ;
"""

SUITE = suite(("web/http-listener.f",), ROUTES)


class Listener(Guest):
    """The suite's machine, with the phrase that adds a fixture route."""

    def add(self, method: str, path: str, prefix: bool = False, owner: int = 1) -> str:
        """The phrase that adds a fixture route, leaving ADD's status."""
        flag = -1 if prefix else 0
        return f"{self.text(method)} {self.text(path)} {flag} {owner} ADD"


@pytest.fixture(scope="module")
def guest() -> Listener:
    return Listener(SUITE)


def fresh(guest: Listener) -> None:
    guest.run(["LSN HLSN-FINI SETUP 0 FREES ! 0 CLEANUPS ! 0 STARTS ! 0 OMIT? !"])


def test_no_route_is_not_found(guest):
    fresh(guest)
    assert status(guest.exchange(get("/anything"))) == 404


def test_routes_by_method_path_and_prefix(guest):
    fresh(guest)
    output = guest.run([
        guest.add("GET", "/about") + " OK?",
        guest.add("GET", "/docs/", prefix=True) + " OK?",
        guest.add("GET", "/docs/deep/", prefix=True) + " OK?",
        guest.add("*", "/", prefix=True) + " OK?",
        guest.add("GET", "/about") + " . LSN HLSN-ROUTES@ . CR",
    ])
    assert output.split() == ["4", "4"], output
    reply = guest.exchange(get("/about"))
    assert reply.startswith("HTTP/1.1 200 OK\r\n")
    assert "Content-Length: 10\r\n" in reply and "Connection: close\r\n" in reply
    assert body(reply) == "GET /about"
    assert body(guest.exchange(get("/docs/a.html"))) == "GET /docs/a.html"
    assert body(guest.exchange(get("/docs/deep/b?x=1"))) == "GET /docs/deep/b?x=1"
    # The any-method prefix route takes what no route of the method does.
    assert body(guest.exchange(get("/elsewhere", "POST"))) == "POST /elsewhere"
    assert body(guest.exchange(get("/about", "DELETE"))) == "DELETE /about"


def test_prefix_paths_end_in_a_slash_and_duplicates_are_refused(guest):
    fresh(guest)
    output = guest.run([
        guest.add("GET", "/nested", prefix=True, owner=2) + " . CR",
        guest.add("GET", "/x/", prefix=True, owner=2) + " . "
        + guest.add("GET", "/x/", prefix=True, owner=3) + " . CR",
        guest.add("G E", "/y", owner=2) + " . " + guest.add("GET", "y", owner=2) + " . CR",
    ])
    rows = [line.split() for line in output.strip().split("\n")]
    assert rows == [["1"], ["0", "4"], ["1", "1"]], output


def test_bad_request_paths_and_hosts(guest):
    fresh(guest)
    guest.run([guest.add("*", "/", prefix=True) + " OK?"])
    assert status(guest.exchange(get("/caf%c3%a9"))) == 400
    assert status(guest.exchange(get("/%41"))) == 400
    assert status(guest.exchange(get("/about", host="elsewhere.test"))) == 421
    assert status(guest.exchange(get("/caf%C3%A9"))) == 200


def test_a_loopback_authority_answers_to_both_its_names(guest):
    """A browser on the machine's host names a forwarded listener as
    127.0.0.1 or as localhost, and either reaches it with the same port.
    Any other name, port or address is still another authority."""
    fresh(guest)
    guest.run([f"{guest.text('127.0.0.1:41234')} SETUP-FOR",
               guest.add("*", "/", prefix=True) + " OK?"])
    for host in ("127.0.0.1:41234", "localhost:41234", "LocalHost:41234"):
        assert status(guest.exchange(get("/", host=host))) == 200, host
    for host in ("localhost:41235", "localhost", "127.0.0.1", "localhost:412345",
                 "localhost.test:41234", "127.0.0.10:41234", "[::1]:41234",
                 "site.test:41234", "local:41234"):
        assert status(guest.exchange(get("/", host=host))) == 421, host
    guest.run([f"{guest.text('localhost:8080')} SETUP-FOR",
               guest.add("*", "/", prefix=True) + " OK?"])
    assert status(guest.exchange(get("/", host="127.0.0.1:8080"))) == 200
    assert status(guest.exchange(get("/", host="127.0.0.1:8081"))) == 421
    # A name that is not the loopback's has no second name.
    fresh(guest)
    guest.run([guest.add("*", "/", prefix=True) + " OK?"])
    assert status(guest.exchange(get("/", host="localhost"))) == 421
    assert status(guest.exchange(get("/", host="site.test"))) == 200


def test_release_cancels_and_frees_each_context_once(guest):
    fresh(guest)
    partial = guest.text("GET /a HTTP/1.1\r\nHost: site.test\r\n")
    output = guest.run([
        guest.add("GET", "/a", owner=7) + " OK? "
        + guest.add("GET", "/b/", prefix=True, owner=7) + " OK?",
        guest.add("GET", "/c", owner=8) + " OK?",
        # A connection still reading its request when its owner goes.
        f"CONNECT {partial} SEND$ 3 PUMP LSN HLSN-LIVE@ . CR",
        "7 1 LSN HLSN-RELEASE-OWNER . LSN HLSN-ROUTES@ . CR",
        "50 PUMP LSN HLSN-LIVE@ . FREES @ . RELEASED @ . CR",
        "DISCONNECT",
        # Releasing an owner that holds no route cancels nothing.
        "9 1 LSN HLSN-RELEASE-OWNER . CR",
    ])
    rows = [line.split() for line in output.strip().split("\n")]
    assert rows == [["1"], ["0", "1"], ["0", "2", "1"], ["0"]], output
    assert status(guest.exchange(get("/a"))) == 404
    assert status(guest.exchange(get("/b/x"))) == 404
    assert body(guest.exchange(get("/c"))) == "GET /c"
    assert guest.run(["LSN HLSN-FINI FREES @ . CR"]).split() == ["3"]


def test_two_connections_run_side_by_side(guest):
    fresh(guest)
    first, second = guest.text(get("/one")), guest.text(get("/two"))
    output = guest.run([
        guest.add("GET", "/", prefix=True) + " OK? 1 PUMP",
        f"CONNECT CLIENT @ {first} SEND$ 1 PUMP",
        f"CONNECT CLIENT @ {second} SEND$ 1 PUMP LSN HLSN-LIVE@ .",
        "200 PUMP LSN HLSN-LIVE@ . CR",
        "CLIENT ! TAKE SHOW DISCONNECT CLIENT ! TAKE SHOW DISCONNECT",
    ])
    assert output.split("\n")[0].split() == ["2", "0"], output
    assert [body(reply) for reply in replies(output)] == ["GET /two", "GET /one"]


def test_head_omits_the_body_and_keeps_its_length(guest):
    fresh(guest)
    guest.run([guest.add("HEAD", "/", prefix=True) + " OK? -1 OMIT? ! 0 READS !"])
    reply = guest.exchange(get("/x", "HEAD"))
    assert reply.startswith("HTTP/1.1 200 OK\r\n"), reply
    assert reply.endswith("\r\n\r\n"), reply
    assert "Content-Length: 7\r\n" in reply
    assert guest.run(["READS @ . 0 OMIT? ! CR"]).split() == ["0"]


def test_authority_reports_the_listeners_copy_while_open(guest):
    fresh(guest)
    out = guest.run([
        "LSN HLSN-AUTHORITY$ TYPE CR",
        'S" 127.0.0.1:8080" SETUP-FOR LSN HLSN-AUTHORITY$ TYPE CR',
        "LSN HLSN-FINI LSN HLSN-AUTHORITY$ NIP . 0 HLSN-AUTHORITY$ NIP . CR",
    ])
    lines = [line.strip() for line in out.splitlines() if line.strip()]
    assert lines == ["site.test", "127.0.0.1:8080", "0 0"]
