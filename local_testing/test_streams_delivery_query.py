#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Streams' delivery change feed (5f S6): delivery-log.f and streams.delivery.query.

Part 1 tests tui/applets/streams/delivery-log.f directly on a RAM VFS:
- per-connector monotone sequence numbers (Website vs Bluesky independent);
- deduplication of identical (connector, delivery-rid, kind);
- bounded retention (SDLOG-RETAIN = 32) with gap = true when after < end - 32
  and gap = false when after >= end - 32;
- invalid cursors (after < 0 or after > end) refused;
- atomic persistence to /delivery-log.bin + close/reopen round-trip and CRC32C
  corruption refusal.

Part 2 tests Streams' streams.delivery.query capability through CBUS with
carry_later=True:
- descriptor metadata (CAP-E-OBSERVE, CAP.MAX-RESULT = 30158);
- calling streams.delivery.query does NOT lazy-load site-publish.f or
  post-destination.f;
- probe (limit = 0), cursor paging, and refusals (unknown connector, after > end);
- held wait (wait = true -> CBUS-S-ACCEPTED) waking via CBUS-COMPLETE-DEFERRED
  when a Website publish commits, passing CFEED-CHECK with exact document
  resource, revision, digest, delivery locator, and published URI;
- cancellation of a held wait via CBR-CANCEL and cancellation on close;
- maximal 16-entry page with 256-byte URIs fits within CAP.MAX-RESULT and
  passes CFEED-CHECK.
"""

from __future__ import annotations

import json

import pytest

from native_forth import NativeForth


DIRECT_PRELUDE = r"""
VARIABLE TV
VARIABLE T-VOL
VARIABLE P-HOME
VARIABLE T-SET
: T-SETUP  ( -- )
    4194304 A-XMEM ARENA-NEW THROW VFS-RAM-BINDING 0 VFS-NEW THROW TV !
    S" home" TV @ VFS-MKDIR THROW
    S" tv" PLACES-VOLUME THROW T-VOL !
    TV @ T-VOL @ PVOL-ATTACH THROW
    PLSET-NEW THROW T-SET !
    S" home" S" /home" PLACE-WRITABLE T-VOL @ PLACES-DECLARE THROW
        PLACE-WRITABLE SWAP T-SET @ PLSET-GRANT THROW P-HOME ! ;
T-SETUP

CREATE T-LOG SDLOG-SIZE ALLOT
CREATE T-ROWS SDLOG-PAGE-MAX SDLE-SIZE * ALLOT
CREATE C-SITE RID-SIZE ALLOT   C-SITE RID-SIZE 0x11 FILL
CREATE C-BSKY RID-SIZE ALLOT   C-BSKY RID-SIZE 0x22 FILL
CREATE R-DOC  RID-SIZE ALLOT   R-DOC  RID-SIZE 0x33 FILL
CREATE R-DIG  RID-SIZE ALLOT   R-DIG  RID-SIZE 0x44 FILL
CREATE R-DEL  RID-SIZE ALLOT

: MAKE-DEL  ( n -- ) R-DEL RID-SIZE 0 FILL  R-DEL ! ;

: ADD-ONE  ( conn kind rev del-n uri-a uri-u -- status )
    2>R MAKE-DEL
    >R >R >R R> R> R-DOC R> R-DIG R-DEL 2R> T-LOG SDLOG-APPEND ;

: READ-N  ( conn after lim -- count end gap status )
    T-ROWS SDLOG-PAGE-MAX T-LOG SDLOG-READ ;

: SHOW-ROW  ( i -- )
    SDLE-SIZE * T-ROWS + >R
    R@ SDLE.SEQ + @ .
    R@ SDLE.KIND + @ SDLOG-KIND$ TYPE SPACE
    R@ SDLE.REVISION + @ .
    R> SDLE-URI$ TYPE CR ;
"""

DIRECT_SUITE = NativeForth(
    ("tui/applets/streams/delivery-log.f",),
    prelude=tuple(DIRECT_PRELUDE.strip().splitlines()),
)


STREAMS_PRELUDE = r"""
VARIABLE TV  VARIABLE T-VOL  VARIABLE P-HOME  VARIABLE P-SITE  VARIABLE T-SET
: T-SETUP  ( -- )
    16777216 A-XMEM ARENA-NEW THROW VFS-RAM-BINDING 0 VFS-NEW THROW TV !
    S" home" TV @ VFS-MKDIR THROW
    S" site" TV @ VFS-MKDIR THROW
    S" va" PLACES-VOLUME THROW T-VOL !
    TV @ T-VOL @ PVOL-ATTACH THROW
    PLSET-NEW THROW T-SET !
    S" home" S" /home" PLACE-WRITABLE T-VOL @ PLACES-DECLARE THROW
        PLACE-WRITABLE SWAP T-SET @ PLSET-GRANT THROW DUP P-HOME !
        T-SET @ PLSET-HOME!
    S" site" S" /site" PLACE-WRITABLE T-VOL @ PLACES-DECLARE THROW
        DUP S" My Site" ROT PLACE-LABEL! THROW
        PLACE-WRITABLE SWAP T-SET @ PLSET-GRANT THROW P-SITE ! ;
T-SETUP
1765823400000 EPOCH!

CREATE SITE-REF RREF-SIZE ALLOT
SITE-REF RREF-INIT SWDEST-DESTINATION-ID SITE-REF RREF.ID RID-COPY
CREATE SITE-LOC QLOC-SIZE ALLOT
S" org.akashic.streams" SITE-REF SITE-LOC QLOC-IDENTITY! THROW

CREATE BSKY-REF RREF-SIZE ALLOT
BSKY-REF RREF-INIT SPDEST-DESTINATION-ID BSKY-REF RREF.ID RID-COPY

CREATE BAD-REF RREF-SIZE ALLOT
BAD-REF RREF-INIT BAD-REF RREF.ID 32 0x99 FILL

CREATE COL-REF RREF-SIZE ALLOT
COL-REF RREF-INIT COL-REF RREF.ID 32 9 FILL
CREATE COL-LOC QLOC-SIZE ALLOT
S" org.akashic.library" COL-REF COL-LOC QLOC-IDENTITY! THROW

CREATE BB PBB-SIZE ALLOT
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

\ Real component registry and request bus so CBUS-COMPLETE-DEFERRED runs end to end.
CREG-NEW THROW CONSTANT REG
REG 0 CBUS-NEW THROW CONSTANT BUS

_STREAMS-COMP-SETUP
STREAMS-COMP-DESC REG CREG-TYPE+ THROW
STREAMS-COMP-DESC CINST-NEW THROW CONSTANT SI
SI REG CREG-INST+ THROW

CREATE SEP IENDPOINT-SIZE ALLOT  SEP IENDPOINT-INIT
: T-SERVICE  ( id-a id-u caller context -- service | 0 )
    2DROP
    2DUP S" org.akashic.practice.bindings" STR-STR= IF 2DROP BVW EXIT THEN
    2DUP S" org.akashic.fs.places" STR-STR= IF 2DROP T-SET @ EXIT THEN
    2DUP S" org.akashic.web.listener" STR-STR= IF 2DROP LSN EXIT THEN
    2DROP 0 ;
: T-INTENT  ( id-a id-u request context -- status )
    DROP CBR-FREE 2DROP CBUS-S-OK ;
' T-SERVICE SEP IEND.SERVICE-XT !  ' T-INTENT SEP IEND.INTENT-XT !
SEP SI CINST.ENDPOINT !

80 24 SCR-NEW SCR-USE
: T-UP  ( -- )
    SI _STM-ACTIVATE
    0 0 24 80 RGN-NEW _STM-PANEL-INIT
    _STM-HOME-BIND _STM-FEEDS-OPEN _STM-SITE-OPEN _STM-POSTS-OPEN ;
: T-TICK  ( -- ) SI _STM-ACTIVATE _STM-POSTS-TICK ;

\ Capture deferred completion on a posted request.
VARIABLE W-DONE
VARIABLE W-STATUS
VARIABLE W-REQ
: W-CB  ( req -- )
    DUP CBR.STATUS @ W-STATUS !
    DROP -1 W-DONE ! ;

: SLOT  ( map k-a k-u idx -- map child ) 3 PICK CV-MAP-SLOT! THROW ;

\ Build a streams.delivery.query request (after < 0 => null).
: MAKE-QREQ  ( ref after lim wait? -- req )
    >R >R >R >R
    CBR-NEW THROW >R
    CPRINC-USER R@ CBR.PRINCIPAL !
    SI CINST.ID @ R@ CBR.TARGET-ID !
    SI CINST.GENERATION @ R@ CBR.TARGET-GEN !
    STREAMS-CAP-DELIVERY-QUERY R@ CBR.CAP !
    ['] W-CB R@ CBR.COMPLETE-XT !
    4 R@ CBR.ARGS CV-MAP! THROW R@ CBR.ARGS
    S" connector" 0 SLOT R> R> SWAP >R SWAP IRES-RREF! THROW
    CFEED-AFTER$ 1 SLOT R> R> SWAP >R DUP 0< IF
        DROP CV-NULL!
    ELSE
        SWAP CV-INT!
    THEN
    CFEED-LIMIT$ 2 SLOT R> R> SWAP >R SWAP CV-INT!
    CFEED-WAIT$ 3 SLOT R> R> SWAP >R SWAP CV-BOOL!
    DROP R> ;

\ Post and pump once; prints post-status, W-DONE, W-STATUS.
: POST-Q  ( req -- )
    0 W-DONE ! -1 W-STATUS ! DUP W-REQ !
    BUS CBUS-POST . CR
    16 BUS CBUS-PUMP DROP ;

\ Compact JSON buffer large enough for a maximal 16-entry page.
32768 CONSTANT JCAP
CREATE JBUF JCAP ALLOT
: SHOW-JSON  ( val -- )
    JBUF JCAP IVJSON-ENCODE THROW JBUF SWAP TYPE CR ;
: CHECK-JSON-LEN  ( val -- len )
    JBUF JCAP IVJSON-ENCODE THROW ;

\ Publish a website post through streams.destination.send.
CREATE DOC-REF RREF-SIZE ALLOT
CREATE DOC-DIG SHA3-256-LEN ALLOT
CREATE DOC-HEX SHA3-256-HEX-LEN ALLOT
: SITE-TEXT$  ( -- a u ) S" # Feed test post" ;
: MAKE-SEND-REQ  ( -- req )
    CBR-NEW THROW >R
    CPRINC-USER R@ CBR.PRINCIPAL !
    CBR-F-APPROVED R@ CBR.FLAGS !
    DOC-REF RREF-INIT DOC-REF RREF.ID 32 0x55 FILL
    SITE-TEXT$ DOC-DIG SHA3-256-HASH
    DOC-DIG DOC-HEX SHA3-256->HEX DROP
    5 R@ CBR.ARGS CV-MAP! THROW R@ CBR.ARGS
    S" destination" 0 SLOT SITE-LOC SWAP QLOC-VALUE! THROW
    XVER-RESOURCE$ 1 SLOT DOC-REF SWAP IRES-RREF! THROW
    XVER-REVISION$ 2 SLOT 3 SWAP CV-INT!
    XVER-DIGEST$ 3 SLOT >R DOC-HEX SHA3-256-HEX-LEN R> CV-STRING! THROW
    XVER-CONTENT$ 4 SLOT >R SITE-TEXT$ R> CV-STRING! THROW
    DROP R> ;
"""

STREAMS_SUITE = NativeForth(
    ("tui/applets/streams/streams.f", "interop/codecs/json-value.f"),
    system_modules=("networking.f",),
    carry_later=True,
    prelude=tuple(STREAMS_PRELUDE.strip().splitlines()),
)


def _lines(suite, program: list[str], budget: int = 500_000_000) -> list[str]:
    out = suite.run(program, budget).decode("latin-1")
    assert "??" not in out, out[-3000:]
    return [line.strip() for line in out.replace("\r", "").split("\n") if line.strip()]


def test_delivery_log_tail_gap_dedup_and_persistence():
    """delivery-log.f keeps independent per-connector sequences, deduplicates
    repeated (delivery, kind), reports gap=true only when history was evicted,
    persists atomically to /delivery-log.bin, and rejects CRC tampering."""

    rows = _lines(DIRECT_SUITE, [
        "P-HOME @ T-LOG SDLOG-OPEN . T-LOG SDLOG-GEN@ . CR",
        # Empty connector: after=0 ok, after=1 invalid.
        "C-SITE 0 10 READ-N . . . . CR",
        "C-SITE 1 10 READ-N . . . . CR",
        # Append 2 site deliveries and 1 bsky delivery; duplicate site #1 is a no-op.
        "C-SITE SDLOG-K-DELIVERED 2 101 S\" http://127.0.0.1:8080/posts/a.html\" ADD-ONE . CR",
        "C-SITE SDLOG-K-DELIVERED 2 101 S\" http://127.0.0.1:8080/posts/a.html\" ADD-ONE . CR",
        "C-SITE SDLOG-K-FAILED    3 102 S\" \" ADD-ONE . CR",
        "C-BSKY SDLOG-K-INDETERMINATE 1 201 S\" \" ADD-ONE . CR",
        "T-LOG SDLOG-GEN@ . CR",
        "C-SITE 0 10 READ-N . . . . CR",
        "0 SHOW-ROW 1 SHOW-ROW",
        "C-BSKY 0 10 READ-N . . . . CR",
        "0 SHOW-ROW",
        # Close and reopen: persistence restores both connectors verbatim.
        "T-LOG SDLOG-CLOSE",
        "P-HOME @ T-LOG SDLOG-OPEN . CR",
        "C-SITE 0 10 READ-N . . . . CR",
        "0 SHOW-ROW 1 SHOW-ROW",
        "C-BSKY 0 10 READ-N . . . . CR",
        "0 SHOW-ROW",
        # Push 33 more site deliveries (total 35; retain 32 -> oldest is 4).
        ": FILL33  33 0 DO C-SITE SDLOG-K-DELIVERED 1 I 1000 + S\" http://127.0.0.1:8080/p\" ADD-ONE THROW LOOP ; FILL33",
        # after=0 -> gap=-1, end=35, first returned seq=4.
        "C-SITE 0 2 READ-N . . . . CR",
        "0 SHOW-ROW 1 SHOW-ROW",
        # after=3 -> gap=0 (oldest retained is 4, nothing missed after 3).
        "C-SITE 3 2 READ-N . . . . CR",
        # after=2 -> gap=-1 (seq 3 was evicted).
        "C-SITE 2 2 READ-N . . . . CR",
        # after=35 -> 0 rows, end=35, gap=0; after=36 -> invalid.
        "C-SITE 35 2 READ-N . . . . CR",
        "C-SITE 36 2 READ-N . . . . CR",
        # Reopen after 35 entries still keeps end=35 and gap semantics.
        "T-LOG SDLOG-CLOSE",
        "P-HOME @ T-LOG SDLOG-OPEN . CR",
        "C-SITE 2 1 READ-N . . . . CR",
        "T-LOG SDLOG-CLOSE",
    ])
    assert rows == [
        "0 0",
        "0 0 0 0",
        "1 0 0 0",
        "0",
        "0",
        "0",
        "0",
        "3",
        "0 0 2 2",
        "1 delivered 2 http://127.0.0.1:8080/posts/a.html",
        "2 failed 3",
        "0 0 1 1",
        "1 indeterminate 1",
        "0",
        "0 0 2 2",
        "1 delivered 2 http://127.0.0.1:8080/posts/a.html",
        "2 failed 3",
        "0 0 1 1",
        "1 indeterminate 1",
        "0 -1 35 2",
        "4 delivered 1 http://127.0.0.1:8080/p",
        "5 delivered 1 http://127.0.0.1:8080/p",
        "0 0 35 2",
        "0 -1 35 2",
        "0 0 35 0",
        "1 0 0 0",
        "0",
        "0 -1 35 1",
    ]

    # Tamper one byte in /delivery-log.bin -> SDLOG-OPEN refuses with SDLOG-S-CORRUPT (4).
    tamper = _lines(DIRECT_SUITE, [
        "P-HOME @ T-LOG SDLOG-OPEN THROW",
        "C-SITE SDLOG-K-DELIVERED 1 500 S\" http://127.0.0.1:8080/posts/x.html\" ADD-ONE THROW",
        "T-LOG SDLOG-CLOSE",
        "VARIABLE FD  CREATE B1 1 ALLOT",
        "S\" /delivery-log.bin\" VFS-FF-READ VFS-FF-WRITE OR P-HOME @ PLACE-OPEN THROW FD !",
        "32 FD @ VFS-SEEK",
        "B1 1 FD @ VFS-READ? THROW DROP",
        "B1 C@ 0xFF XOR B1 C!",
        "32 FD @ VFS-SEEK",
        "B1 1 FD @ VFS-WRITE? THROW DROP",
        "FD @ VFS-CLOSE? THROW",
        "P-HOME @ T-LOG SDLOG-OPEN . CR",
    ])
    assert tamper == ["4"]


def test_streams_delivery_query_feed_waits_lazy_load_and_bounds():
    """streams.delivery.query follows change-feed.f without lazy-loading either
    destination, holds waits until a Website publish commits, cancels held
    waits on request and on close, and fits a maximal 16-entry page inside
    CAP.MAX-RESULT."""

    rows = _lines(STREAMS_SUITE, [
        "T-UP",
        # Descriptor metadata and lazy-load untouched.
        "STREAMS-CAP-DELIVERY-QUERY CAP.EFFECTS @ . STREAMS-CAP-DELIVERY-QUERY CAP.MAX-RESULT @ . CR",
        "SWDEST-ENTRIES @ . SPDEST-ENTRIES @ . CR",
        # Probe (limit=0, after=null, wait=false) answers immediately and passes CFEED-CHECK.
        "SITE-REF -1 0 0 MAKE-QREQ POST-Q",
        "W-DONE @ . W-STATUS @ . W-REQ @ CBR.RESULT 0 CFEED-CHECK . CR",
        "W-REQ @ CBR.RESULT SHOW-JSON",
        "W-REQ @ CBR-FREE",
        # Still neither later root loaded.
        "SWDEST-ENTRIES @ . SPDEST-ENTRIES @ . CR",
        # Refusals: unknown connector -> CBUS-S-NOT-FOUND (2); after > end -> CBUS-S-INVALID (1).
        "BAD-REF -1 4 0 MAKE-QREQ POST-Q",
        "W-STATUS @ . CR W-REQ @ CBR-FREE",
        "SITE-REF 5 4 0 MAKE-QREQ POST-Q",
        "W-STATUS @ . CR W-REQ @ CBR-FREE",
        # Held wait (after=0, limit=16, wait=true) stays pending across idle ticks.
        "SITE-REF 0 16 -1 MAKE-QREQ POST-Q",
        "W-DONE @ . CR",
        "T-TICK W-DONE @ . CR",
        # Preview requests lazy-load of site-publish.f; two ticks load it; approved send publishes -> wakes the held wait!
        "MAKE-SEND-REQ DUP SI _STM-CAP-SEND-PREVIEW . CR CBR-FREE",
        "T-TICK T-TICK",
        "MAKE-SEND-REQ DUP SI _STM-CAP-SEND-H . CR CBR-FREE",
        "T-TICK",
        "W-DONE @ . W-STATUS @ . W-REQ @ CBR.RESULT 16 CFEED-CHECK . CR",
        "W-REQ @ CBR.RESULT SHOW-JSON",
        "W-REQ @ CBR-FREE",
        # Cancel a held wait via CBR-CANCEL -> completes CBUS-S-CANCELLED (7) on next tick.
        "SITE-REF 1 16 -1 MAKE-QREQ POST-Q",
        "W-DONE @ . CR",
        "W-REQ @ CBR-CANCEL",
        "T-TICK",
        "W-DONE @ . W-STATUS @ . CR",
        "W-REQ @ CBR-FREE",
        # Another held wait is cancelled when Streams closes (_STM-POSTS-RELEASE).
        "SITE-REF 1 16 -1 MAKE-QREQ POST-Q",
        "W-DONE @ . CR",
        "SI _STM-ACTIVATE _STM-POSTS-RELEASE . CR",
        "W-DONE @ . W-STATUS @ . CR",
        "W-REQ @ CBR-FREE",
    ])

    assert rows[0] == "1 30958"  # CAP-E-OBSERVE=1, CAP.MAX-RESULT=30958
    assert rows[1] == "0 0"  # neither later root loaded
    assert rows[2] == "0"  # CBUS-POST ok
    assert rows[3] == "-1 0 0"  # done, CBUS-S-OK, CFEED-CHECK=0
    probe = json.loads(rows[4])
    assert probe == {"changes": [], "next": 0, "end": 0, "gap": False}
    assert rows[5] == "0 0"  # probe loaded neither later root
    assert rows[6] == "0"  # post ok
    assert rows[7] == "2"  # unknown connector -> CBUS-S-NOT-FOUND
    assert rows[8] == "0"  # post ok
    assert rows[9] == "1"  # after > end -> CBUS-S-INVALID
    assert rows[10] == "0"  # wait posted
    assert rows[11] == "0"  # still held (not done)
    assert rows[12] == "0"  # still held after idle tick
    assert rows[13] == "0"  # preview ok (starts lazy load)
    assert rows[14] == "0"  # publish succeeded!
    assert rows[15] == "-1 0 0"  # held wait completed on tick with CBUS-S-OK and CFEED-CHECK=0!
    ans = json.loads(rows[16])
    assert ans["next"] == 1
    assert ans["end"] == 1
    assert ans["gap"] is False
    assert len(ans["changes"]) == 1
    ch = ans["changes"][0]
    assert ch["kind"] == "delivered"
    assert ch["at"] == 1
    assert ch["resource"] == "akashic:resource:" + ("55" * 32) + "?revision=0"
    assert ch["domain_revision"] == 3
    assert len(ch["content_digest"]) == 64
    assert ch["delivery"].startswith("akashic:resource:") and ch["delivery"].endswith("?revision=0")
    assert len(ch["delivery"]) == 92
    assert ch["uri"] == "http://127.0.0.1:8080/posts/feed-test-post.html"
    # Cancel held wait via CBR-CANCEL
    assert rows[17] == "0"
    assert rows[18] == "0"
    assert rows[19] == "-1 9"  # CBUS-S-CANCELLED = 9
    # Close cancels remaining held wait
    assert rows[20] == "0"
    assert rows[21] == "0"
    assert rows[22] == "-1"  # _STM-POSTS-RELEASE detached
    assert rows[23] == "-1 9"  # CBUS-S-CANCELLED = 9


def test_maximal_delivery_query_page_fits_declared_max_result():
    """A full 16-entry page of indeterminate changes with 256-byte worst-case
    JSON-escaped URIs (\\u0001 x 256) passes CFEED-CHECK and encodes within
    STREAMS-CAP-DELIVERY-QUERY CAP.MAX-RESULT."""

    rows = _lines(STREAMS_SUITE, [
        "T-UP",
        "CREATE BIG-URI 256 ALLOT  BIG-URI 256 1 FILL",
        "CREATE T-DR RID-SIZE ALLOT  T-DR RID-SIZE 0x77 FILL",
        "CREATE T-DD RID-SIZE ALLOT  T-DD RID-SIZE 0x88 FILL",
        "CREATE T-DL RID-SIZE ALLOT",
        ": ADD16  SI _STM-ACTIVATE 16 0 DO"
        "  T-DL RID-SIZE 0 FILL  I 1+ T-DL !"
        "  BSKY-REF RREF.ID SDLOG-K-INDETERMINATE T-DR 999999999 T-DD T-DL BIG-URI 256 _STM-DLOG SDLOG-APPEND THROW"
        " LOOP ; ADD16",
        "BSKY-REF 0 16 0 MAKE-QREQ POST-Q",
        "W-DONE @ . W-STATUS @ . W-REQ @ CBR.RESULT 16 CFEED-CHECK . CR",
        "W-REQ @ CBR.RESULT CHECK-JSON-LEN . STREAMS-CAP-DELIVERY-QUERY CAP.MAX-RESULT @ . CR",
        "W-REQ @ CBR-FREE",
    ])
    assert rows[0] == "0"
    assert rows[1] == "-1 0 0"
    encoded_len, max_result = map(int, rows[2].split())
    assert encoded_len > 4000
    assert encoded_len <= max_result
