#!/usr/bin/env python3
"""tui/applets/desk/account-surface.f: Desk's sheet for the Bluesky account.

The suite drives the sheet's list over a view it fills itself, as Desk's
account part fills it from the owner, without a screen: the rows each
phase shows and offers, the reason a signed-out account last stopped,
Desk's own among them, the
browser link cut at the list's width and never broken at its punctuation,
the account's handle and the session's end, the selection moving among
the actions only, Enter choosing one, Escape choosing none, and the box
growing with what the sheet shows.  The overlay's drawing and Desk's
prompts run in Desk's journeys.
"""

from __future__ import annotations

from pathlib import Path

import pytest

from native_forth import NativeForth


LOCAL_TESTING = Path(__file__).resolve().parent

PRELUDE = r"""
CREATE KS-RAW _ACS-SIZE 7 + ALLOT  KS-RAW 7 + -8 AND CONSTANT KS
CREATE KI COMP-INST ALLOT  KI COMP-INST 0 FILL  KS KI CINST.STATE !
CREATE KV ACSV-SIZE ALLOT
VARIABLE KRGN
100 40 SCR-NEW SCR-USE
: LINK$  ( -- a u )
    S" https://bsky.social/oauth/authorize?client_id=http%3A%2F%2Flocalhost&request_uri=urn%3Aietf%3Aparams%3Aoauth%3Arequest_uri%3Areq-0123456789abcdef" ;
: HANDLE$  ( -- a u ) S" alice.example.com" ;
\ The sheet over a fresh view in PHASE, with its list, as Desk binds it:
\ a list 64 cells wide, whose text takes 62.
: SHEET  ( phase -- )
    KS _ACS.LIST @ ?DUP IF LST-FREE THEN
    KS _ACS-SIZE 0 FILL  KV ACSV-SIZE 0 FILL  KV ACSV.PHASE !
    KRGN @ 0= IF 0 0 12 64 RGN-NEW KRGN ! THEN
    KRGN @ ['] _ACS-KEY ['] _ACS-FIELD LST-NEW
    ['] _ACS-OPENED OVER LST-ON-OPEN  LST-UNTRUSTED OVER LST-MODE!
    _ACS-COLUMNS 1 2 PICK LST-COLUMNS!
    KS OVER LST-CONTEXT!  KS _ACS.LIST !  KRGN @ KS _ACS.LIST-RGN !
    KV 0 KI ACS-BIND ;
\ The view moved, as Desk's part tells the sheet; activation follows it.
: MOVED  ( -- ) KI ACS-REFRESH KI _ACS-ACTIVATE ;
\ The list's rows as it shows them, then its first action's row and the
\ row selected.
: ROWS.  ( -- )
    KS _ACS.LIST @ LST-COUNT 0 ?DO
        I 0 KS _ACS.LIST @ _ACS-FIELD TYPE ." |" CR
    LOOP
    KS _ACS.LIST @ DUP LST-COUNT . KS _ACS.FIRST @ .
    DUP LST-COUNT IF LST-SELECTED . ELSE DROP THEN CR ;
CREATE EV 24 ALLOT
: PRESS  ( code -- )
    KEY-T-SPECIAL EV ! EV 8 + ! 0 EV 16 + ! EV KI _ACS-EVENT . ;
: CHOSEN.  ( -- ) KI ACS-SERVICE . KI ACS-CHOSEN . CR ;
"""

SUITE = NativeForth(
    ("tui/applets/desk/account-surface.f",),
    prelude=tuple(PRELUDE.strip().splitlines()),
)


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared(cols=100, rows=40)


def run(forth, lines: list[str], max_steps: int = 500_000_000) -> list[str]:
    output = forth.run(lines, max_steps).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.rstrip() for line in output.replace("\r", "").split("\n")
            if line.strip()]


def test_signed_out_offers_sign_in_and_says_why_it_stopped(forth):
    rows = run(forth, [
        "ATACCT-SIGNED-OUT SHEET ROWS.",
        "ATACCT-R-NETWORK KV ACSV.REASON ! MOVED ROWS.",
    ])
    assert rows == [
        "Sign in|",
        "1 0 0",
        "The last attempt stopped:|",
        "The network failed, or the server did not answer in time.|",
        "|",
        "Sign in|",
        "4 3 3",
    ]


def test_desks_refusals_say_why_no_attempt_went_out(forth):
    # Desk refuses an attempt itself while its network service is not
    # running or the machine's network has no way out; the sheet gives that
    # as the last attempt's reason, at once.
    rows = run(forth, [
        "ATACCT-SIGNED-OUT SHEET ACS-R-NO-SERVICE KV ACSV.REASON ! MOVED ROWS.",
        "ACS-R-NO-ROUTE KV ACSV.REASON ! MOVED ROWS.",
    ])
    assert rows == [
        "The last attempt stopped:|",
        "Desk's network service is not running.|",
        "|",
        "Sign in|",
        "4 3 3",
        "The last attempt stopped:|",
        "This machine is not connected to the internet.|",
        "|",
        "Sign in|",
        "4 3 3",
    ]


def test_steps_under_way_offer_cancel_and_signing_out_nothing(forth):
    rows = run(forth, [
        "ATACCT-FINDING SHEET ROWS.",
        "ATACCT-FINISHING KV ACSV.PHASE ! MOVED ROWS.",
        "ATACCT-SIGNING-OUT KV ACSV.PHASE ! MOVED ROWS.",
    ])
    assert rows == ["Cancel|", "1 0 0", "Cancel|", "1 0 0", "0 0"]


def test_waiting_shows_the_whole_link_cut_at_the_width(forth):
    rows = run(forth, [
        "ATACCT-WAITING SHEET LINK$ KV ACSV.LINK-U ! KV ACSV.LINK-A ! MOVED ROWS.",
    ])
    link = (
        "https://bsky.social/oauth/authorize?client_id=http%3A%2F%2Flocalhost"
        "&request_uri=urn%3Aietf%3Aparams%3Aoauth%3Arequest_uri%3Areq-0123456789abcdef"
    )
    cut = [link[i:i + 62] for i in range(0, len(link), 62)]
    assert rows == [
        "Open this link in a browser, sign in, and approve|",
        "http://localhost:|",
        "|",
        *(f"{part}|" for part in cut),
        "|",
        "The browser then shows a page that does not load. Copy its|",
        "whole address, then choose Paste.|",
        "|",
        "Paste the address from the browser|",
        "Make a new link|",
        "Cancel|",
        "13 10 10",
    ]
    assert "".join(row[:-1] for row in rows[3:6]) == link


def test_signed_in_names_the_account_and_the_session_end(forth):
    rows = run(forth, [
        "ATACCT-SIGNED-IN SHEET HANDLE$ KV ACSV.HANDLE-U ! KV ACSV.HANDLE-A !",
        "1797586200000 KV ACSV.END-MS ! MOVED ROWS.",
    ])
    assert rows == [
        "Signed in as @alice.example.com until 18 Dec.|",
        "|",
        "Check the session now|",
        "Sign out|",
        "4 2 2",
    ]


def test_keys_move_among_the_actions_and_enter_chooses(forth):
    rows = run(forth, [
        "ATACCT-WAITING SHEET LINK$ KV ACSV.LINK-U ! KV ACSV.LINK-A ! MOVED",
        # Up from the first action stays on it; Down three times stops on
        # the last; Up comes back one.
        "KEY-UP PRESS KS _ACS.LIST @ LST-SELECTED . CR",
        "KEY-DOWN PRESS KEY-DOWN PRESS KEY-DOWN PRESS KS _ACS.LIST @ LST-SELECTED . CR",
        "KEY-UP PRESS KS _ACS.LIST @ LST-SELECTED . CR CHOSEN.",
        # Enter chooses Make a new link, and the sheet says to close.
        "KEY-ENTER PRESS CR CHOSEN.",
        # A key the sheet does not take goes on to the list.
        "KEY-HOME PRESS CR",
        # An OPEN on a text row chooses nothing; on Cancel's, Cancel.
        "ATACCT-WAITING SHEET LINK$ KV ACSV.LINK-U ! KV ACSV.LINK-A ! MOVED",
        "3 KS _ACS.LIST @ _ACS-OPENED CHOSEN. 12 KS _ACS.LIST @ _ACS-OPENED CHOSEN.",
    ])
    assert rows == [
        "-1 10", "-1 -1 -1 12", "-1 11", "0 0", "-1", "-1 3", "0",
        "0 0", "-1 4",
    ]


def test_escape_closes_choosing_nothing(forth):
    rows = run(forth, ["ATACCT-SIGNED-IN SHEET KEY-ESC PRESS CR CHOSEN."])
    assert rows == ["-1", "-1 0"]


def test_the_box_grows_with_the_link(forth):
    rows = run(forth, [
        # Signed out at a 100-column screen: a 76-column box around the
        # status, the hint and one row, centred.
        "ATACCT-SIGNED-OUT SHEET ACS-DESC ACS-BOX . . . . CR",
        "ACS-HEIGHT-CHANGED? . CR",
        # The link arrives: the sheet needs more rows than its box has.
        "ATACCT-WAITING KV ACSV.PHASE ! LINK$ KV ACSV.LINK-U ! KV ACSV.LINK-A !",
        "ACS-HEIGHT-CHANGED? . CR",
        "ACS-DESC ACS-BOX . . . . CR ACS-HEIGHT-CHANGED? . CR",
    ])
    assert rows == ["76 5 12 17", "0", "-1", "76 16 12 11", "0"]
