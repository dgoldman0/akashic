#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""tui/applets/streams/post-destination.f: what the destination admits.

The suite opens Streams' store as Streams does, through the feed sources on
a RAM volume, and the destination on it with an account service that names
an account but lends no session, so nothing leaves: a version admitted is
queued, the same version again answers its attempt, and a new version is a
new post; a version with a mention waits in memory for its lookups, and
closing drops it; the profile, the version's digest, the account and the
store's access each refuse what they do not allow; the records the
destination writes name the account, and a reopened store keeps them.
Posts going out, their lookups, receipts, retries and outcomes run in
test_at_bidirectional_vertical.py over the authenticated transport.
"""

from __future__ import annotations

import pytest

from native_forth import NativeForth


PRELUDE = r"""
CREATE T-OPS VFS-OPS-SIZE ALLOT
CREATE T-BIND VFS-BINDING-DESC-SIZE ALLOT
VARIABLE T-VFS  VARIABLE T-ARENA  0 T-VFS !  0 T-ARENA !
: T-STATFS  ( buffer bytes vfs -- ior )
    2DROP DUP VFS-STATFS-SIZE 0 FILL 1 OVER VSF.BSIZE ! 1 OVER VSF.FRSIZE !
    1073741824 OVER VSF.BLOCKS ! 1073741824 OVER VSF.BFREE !
    1073741824 OVER VSF.BAVAIL ! VFS-NAME-MAX SWAP VSF.NAMEMAX ! 0 ;
\ A fresh RAM volume for each check, the last one's given back.
: T-VFS-UP  ( -- )
    T-VFS @ ?DUP IF VFS-DESTROY 0 T-VFS ! THEN
    T-ARENA @ ?DUP IF ARENA-DESTROY 0 T-ARENA ! THEN
    VFS-RAM-OPS T-OPS VFS-OPS-SIZE MOVE
    VFS-RAM-BINDING T-BIND VFS-BINDING-DESC-SIZE MOVE
    T-OPS T-BIND VB.OPS !  ['] T-STATFS T-OPS VFS-OP-STATFS CELLS + !
    T-BIND VB.CAPS @ VFS-CAP-STATFS OR T-BIND VB.CAPS !
    8388608 A-XMEM ARENA-NEW DROP T-ARENA !
    T-ARENA @ T-BIND 0 VFS-NEW DROP T-VFS ! ;
CREATE T-FEEDS FEEDSRC-SIZE ALLOT
CREATE T-ACCT ATAS-SIZE ALLOT
CREATE T-DEST SPDEST-SIZE ALLOT
VARIABLE T-LENDS  VARIABLE T-HEARD  VARIABLE T-SIGNED  -1 T-SIGNED !
VARIABLE T-WHO
: T-OPEN-XT  ( context -- ) DROP ;
: T-LEND  ( exchange context -- status ) 2DROP 1 T-LENDS +! ATACCT-S-SIGNED-OUT ;
: T-RETURN  ( exchange context -- status ) 2DROP ATACCT-S-OK ;
: T-HANDLE  ( context -- a u ) DROP S" alice.test" ;
: T-DID  ( context -- a u )
    DROP T-SIGNED @ 0= IF 0 0 EXIT THEN
    T-WHO @ IF S" did:plc:bbbbbbbbbbbbbbbbbbbbbbbb" ELSE S" did:plc:abcdefghijklmnopqrstuvwx" THEN ;
: T-CLOCK  ( context -- epoch-ms status ) DROP 1700000200123 0 ;
: T-RECORD  ( owner context -- ) 2DROP 1 T-HEARD +! ;
CREATE T-RES RID-SIZE ALLOT  T-RES RID-SIZE 0x41 FILL
CREATE T-DIG RID-SIZE ALLOT
CREATE T-ID RID-SIZE ALLOT
CREATE T-ID2 RID-SIZE ALLOT
CREATE T-REC STREAMS-OPCONN-SIZE ALLOT
CREATE T-ENDPOINT RID-SIZE ALLOT
: T-TEXT$  ( -- a u ) S" Hello #world from https://example.test/a" ;
: T-MENTION$  ( -- a u ) S" Hello @bob.example.com, see https://example.test/@x" ;
\ How the post under KEY goes, and why it failed before the outbox.
: T-POST.  ( key -- ) T-DEST SPDEST-POST@ . . T-DEST SPDEST-WHY . CR ;
: T-OPEN  ( read-only? -- )
    >R S" /" T-VFS @ R> T-FEEDS FEEDSRC-OPEN ." feeds " . CR
    T-FEEDS FEEDSRC-STORE@ DROP
    T-ACCT ['] T-CLOCK 0 ['] T-RECORD 0 T-DEST SPDEST-OPEN ." dest " . CR ;
: T-UP  ( -- )
    -1 T-SIGNED ! 0 T-WHO ! 0 T-LENDS ! 0 T-HEARD !
    T-VFS-UP T-FEEDS FEEDSRC-INIT
    ['] T-OPEN-XT 0 T-ACCT ATAS-INIT
    ['] T-LEND ['] T-RETURN ['] T-HANDLE ['] T-DID T-ACCT ATAS-LENDER!
    T-DEST SPDEST-INIT 0 T-OPEN ;
: T-DOWN  ( -- )
    0 T-DEST SPDEST-CLOSE . T-FEEDS FEEDSRC-CLOSE . CR ;
\ Send A U as version REVISION of the resource, at its own digest.
: T-SEND  ( a u revision -- status )
    >R 2DUP T-DIG SHA3-256-HASH T-RES R> T-DIG 1000 T-DEST SPDEST-SEND ;
: T-STATE.  ( id -- ) T-DEST SPDEST-DELIVERY@ . . CR ;
\ The posting connector's record as the store keeps it.
: T-CONNECTOR.  ( -- )
    S" akashic.streams.bluesky.post" T-ID2 SHA3-256-HASH
    T-ID2 T-REC T-FEEDS FEEDSRC-STORE@ DROP DROP STREAMS-SPOOL-CONNECTOR@ .
    T-REC SOPCONN.REVISION @ . T-REC SOPCONN.DIRECTION @ .
    T-REC SOPCONN.PAYLOAD-BYTE-LIMIT @ AT-TEXT-POST-ENVELOPE-MAX = .
    T-REC SOPCONN.RECEIPT-BYTE-LIMIT @ . CR ;
\ The endpoint the account with did DID-A DID-U names.
: T-ENDPOINT!  ( did-a did-u -- )
    S" akashic.streams.bluesky.account:" T-REC SWAP MOVE
    TUCK T-REC 32 + SWAP MOVE T-REC SWAP 32 + T-ENDPOINT SHA3-256-HASH ;
CREATE T-LONG 3001 ALLOT  T-LONG 3001 97 FILL
\ 301 characters of two bytes each.
CREATE T-WIDE 602 ALLOT
: T-WIDE!  ( -- ) 301 0 DO 0xC3 T-WIDE I 2* + C! 0xA9 T-WIDE I 2* 1+ + C! LOOP ;
T-WIDE!
CREATE T-BAD 2 ALLOT  0xC3 T-BAD C! 0x28 T-BAD 1+ C!
"""

SUITE = NativeForth(
    ("tui/applets/streams/post-destination.f", "tui/applets/streams/feed-sources.f"),
    system_modules=("networking.f",),
    prelude=tuple(PRELUDE.strip().splitlines()),
    load_steps=6_000_000_000,
)


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def run(forth, lines: list[str]) -> list[str]:
    output = forth.run(lines, 2_000_000_000).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.rstrip() for line in output.replace("\r", "").split("\n")
            if line.strip()]


def test_a_version_is_queued_once_and_a_new_version_is_a_new_post(forth):
    rows = run(forth, [
        "T-UP",
        "T-TEXT$ 1 T-SEND . T-DEST SPDEST-ATTEMPT T-ID RID-COPY CR",
        "T-ID T-STATE.",
        # The same version answers its attempt; nothing is lent or heard.
        "T-TEXT$ 1 T-SEND . T-DEST SPDEST-ATTEMPT T-ID RID= . T-HEARD @ . CR",
        # The next version of the same text is a post of its own.
        "T-TEXT$ 2 T-SEND . T-DEST SPDEST-ATTEMPT T-ID RID= . CR",
        "T-DOWN",
    ])
    assert rows == [
        "feeds 0", "dest 0",
        "0",
        "0 0",
        "0 -1 0",
        "0 0",
        "0 0",
    ]


def test_the_profile_the_version_and_the_arguments_refuse(forth):
    rows = run(forth, [
        "T-UP",
        # Empty, past 3,000 bytes, past 300 characters, not UTF-8.
        "T-TEXT$ DROP 0 1 T-SEND . T-LONG 3001 1 T-SEND . CR",
        "T-WIDE 602 1 T-SEND . T-WIDE 600 1 T-SEND . T-BAD 2 1 T-SEND . CR",
        # Text that is not the version's, and no revision.
        "T-TEXT$ T-RES 1 T-DIG 1000 T-DEST SPDEST-SEND . CR",
        "T-TEXT$ 0 T-SEND . CR",
        "T-DOWN",
    ])
    assert rows == [
        "feeds 0", "dest 0",
        f"{4} {4}",
        f"{4} 0 {4}",
        "5",
        "1",
        "0 0",
    ]


def test_a_queued_post_waits_while_the_account_lends_no_session(forth):
    rows = run(forth, [
        "T-UP",
        "T-TEXT$ 1 T-SEND . T-DEST SPDEST-ATTEMPT T-ID RID-COPY CR",
        # Each tick that finds the post asks the account; between, it waits.
        "2000 T-DEST SPDEST-TICK . T-LENDS @ . T-DEST SPDEST-IDLE? . CR",
        "3000 T-DEST SPDEST-TICK . T-LENDS @ . CR",
        "8000 T-DEST SPDEST-TICK . T-LENDS @ . CR",
        "T-ID T-STATE.",
        # Signed out, a version is refused before the outbox sees it.
        "0 T-SIGNED ! T-TEXT$ 5 T-SEND . CR",
        "T-DOWN",
    ])
    assert rows == [
        "feeds 0", "dest 0",
        "0",
        "0 1 -1",
        "0 1",
        "0 2",
        "0 0",
        "3",
        "0 0",
    ]


def test_the_records_name_the_account_and_a_reopened_store_keeps_them(forth):
    rows = run(forth, [
        "T-UP",
        "T-TEXT$ 1 T-SEND . CR",
        "T-CONNECTOR.",
        "S\" did:plc:abcdefghijklmnopqrstuvwx\" T-ENDPOINT!"
        " T-REC SOPCONN.ENDPOINT-ID T-ENDPOINT RID= . CR",
        # Closed and opened again, the records are adopted as they are.
        "T-DOWN 0 T-OPEN T-TEXT$ 2 T-SEND . CR",
        "T-CONNECTOR.",
        # Another account writes the connector's next revision.
        "-1 T-WHO ! T-TEXT$ 3 T-SEND . CR",
        "T-CONNECTOR.",
        "S\" did:plc:bbbbbbbbbbbbbbbbbbbbbbbb\" T-ENDPOINT!"
        " T-REC SOPCONN.ENDPOINT-ID T-ENDPOINT RID= . CR",
        "T-DOWN",
    ])
    assert rows == [
        "feeds 0", "dest 0",
        "0",
        f"0 1 2 -1 8251",
        "-1",
        "0 0", "feeds 0", "dest 0",
        "0",
        f"0 1 2 -1 8251",
        "0",
        f"0 2 2 -1 8251",
        "-1",
        "0 0",
    ]


def test_a_store_only_to_read_takes_no_post(forth):
    rows = run(forth, [
        "T-UP T-DOWN -1 T-OPEN",
        "T-TEXT$ 1 T-SEND . CR",
        "T-DOWN",
    ])
    assert rows == [
        "feeds 0", "dest 0", "0 0",
        "feeds 0", "dest 0",
        "8",
        "0 0",
    ]


def test_a_post_with_a_mention_waits_for_its_lookups_and_closing_drops_it(forth):
    """A version with no mention is admitted at once, and its key reads
    its attempt.  A version with a mention waits in memory while its
    handles are looked up, read by its key, even sent again; the account
    here lends no session, so the lookup waits.  Closing drops the waiting
    post: opened again, the destination holds no such post, while the
    outbox still holds the one it admitted."""
    rows = run(forth, [
        "T-UP",
        "T-TEXT$ 1 T-SEND . T-DEST SPDEST-KEY T-ID RID-COPY T-ID T-POST.",
        "T-DEST SPDEST-FOUND T-DEST SPDEST-ATTEMPT RID= . CR",
        "T-MENTION$ 2 T-SEND . T-DEST SPDEST-KEY T-ID2 RID-COPY T-ID2 T-POST.",
        "T-MENTION$ 2 T-SEND . T-DEST SPDEST-KEY T-ID2 RID= . T-ID2 T-POST.",
        # A tick asks the account to lend a session to the lookup, then to
        # the queued post; it lends none, so both wait.
        "2000 T-DEST SPDEST-TICK . T-LENDS @ . CR T-ID2 T-POST.",
        "T-DOWN 0 T-OPEN T-ID2 T-POST. T-ID T-POST.",
        "T-DOWN",
    ])
    assert rows == [
        "feeds 0", "dest 0",
        "0 0 0 -1",
        "-1",
        "0 0 5 -1",
        "0 -1 0 5 -1",
        "0 2",
        "0 5 -1",
        "0 0", "feeds 0", "dest 0",
        "10 0 -1",
        "0 0 -1",
        "0 0",
    ]
