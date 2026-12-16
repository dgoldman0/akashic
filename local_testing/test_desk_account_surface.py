#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""tui/applets/desk/account-surface.f: Desk's sheet for the Bluesky account.

The suite drives the sheet's list over a view it fills itself, as Desk's
account part fills it from the owner, without a screen: the rows each
phase shows and offers, the reason a signed-out account last stopped,
Desk's own among them, the
browser link cut at the list's width and never broken at its punctuation,
the account's handle, or its DID, and the session's end, a saved session
opening and why it waits, why a signed-in account's last check stopped,
what the account's server did when the person signed out,
the selection moving among
the actions only, Enter choosing one, Escape choosing none, and the box
growing with what the sheet shows.  The sheet is also painted from its own
UIDL document, as Desk opens it, and MegaPad's viewer marks the link on the
painted screen and copies it, byte for byte.  Desk's placing of the overlay
and its prompts run in Desk's journeys.
"""

from __future__ import annotations

from pathlib import Path

import pytest

from native_forth import NativeForth

from display import ATTR_CONTINUATION
from session_viewer import CellSelection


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
: DID$  ( -- a u ) S" did:plc:abcdefghijklmnopqrstuvwx" ;
\ The sheet over a fresh view in PHASE, with its list, as Desk binds it:
\ a list 64 cells wide, whose text takes all 64.
: SHEET  ( phase -- )
    KS _ACS.LIST @ ?DUP IF LST-FREE THEN
    KS _ACS-SIZE 0 FILL  KV ACSV-SIZE 0 FILL  KV ACSV.PHASE !
    KRGN @ 0= IF 0 0 12 64 RGN-NEW KRGN ! THEN
    KRGN @ ['] _ACS-KEY ['] _ACS-FIELD LST-NEW
    ['] _ACS-OPENED OVER LST-ON-OPEN  ['] _ACS-ROW-FLAGS OVER LST-ROW-FLAGS!
    LST-UNTRUSTED OVER LST-MODE!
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
\ A link of the length bsky.social's are, for the painted sheet.
: LINK2$  ( -- a u )
    S" https://bsky.social/oauth/authorize?client_id=http%3A%2F%2Flocalhost%3Fscope%3Datproto%2520transition%253Ageneric&request_uri=urn%3Aietf%3Aparams%3Aoauth%3Arequest_uri%3Areq-0123456789abcdef0123456789abcdef" ;
\ The sheet waiting on LINK2$, painted as Desk opens it: its own UIDL
\ document laid out in the box ACS-BOX gives, its list bound, then each
\ screen row's code points, -1 for a wide character's second cell.
VARIABLE PBOX
: CELLS.  ( -- )
    SCR-H 0 DO
        SCR-W 0 DO
            J I SCR-GET DUP CELL-ATTRS@ CELL-A-CONT AND IF DROP -1 ELSE CELL-CP@ THEN .
        LOOP CR
    LOOP ;
: PAINTED  ( -- )
    KS _ACS.LIST @ ?DUP IF LST-FREE THEN
    KS _ACS-SIZE 0 FILL  KV ACSV-SIZE 0 FILL  ATACCT-WAITING KV ACSV.PHASE !
    LINK2$ KV ACSV.LINK-U ! KV ACSV.LINK-A !
    KV KS _ACS.VIEW !  KS _ACS-CURRENT !
    ACS-DESC ACS-BOX RGN-NEW PBOX !
    _ACS-UIDL PBOX @ UTUI-LOAD DROP
    KI _ACS-INIT  KV 0 KI ACS-BIND  UTUI-PAINT CELLS.
    KI _ACS-SHUTDOWN ;
: PRESS  ( code -- )
    KEY-T-SPECIAL EV ! EV 8 + ! 0 EV 16 + ! EV KI _ACS-EVENT . ;
: CHOSEN.  ( -- ) KI ACS-SERVICE . KI ACS-CHOSEN . CR ;
\ A left press at ROW, column 3, handed to the list as Desk's host would.
CREATE MEV 24 ALLOT
: CLICK  ( row -- )
    16 LSHIFT 3 OR MEV 16 + !  KEY-MOUSE-LEFT MEV 8 + !  KEY-T-MOUSE MEV !
    MEV KS _ACS.LIST @ WDG-HANDLE . ;
: SELECTED.  ( -- ) KS _ACS.LIST @ LST-SELECTED . CR ;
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


def test_after_signing_out_says_what_the_server_did(forth):
    # Signing out asks the account's server to end the session; the sheet
    # then says what the server did, as it is, not as an attempt that
    # stopped, and offers a sign-in again.
    rows = run(forth, [
        "ATACCT-SIGNED-OUT SHEET ATACCT-R-OUT-REVOKED KV ACSV.REASON ! MOVED ROWS.",
        "ATACCT-R-OUT-REFUSED KV ACSV.REASON ! MOVED ROWS.",
        "ATACCT-R-OUT-UNANSWERED KV ACSV.REASON ! MOVED ROWS.",
        "ATACCT-R-OUT-NO-ENDPOINT KV ACSV.REASON ! MOVED ROWS.",
        "ATACCT-R-OUT-UNASKED KV ACSV.REASON ! MOVED ROWS.",
    ])
    said = (
        ("Signed out. The account's server accepted the request to end",
         "the session."),
        ("Signed out on this machine. The account's server refused the",
         "request to end the session."),
        ("Signed out on this machine. The account's server did not answer",
         "the request to end the session."),
        ("Signed out on this machine. The account's server offers no way",
         "to end the session from here."),
        ("Signed out on this machine. The account's server was not asked",
         "to end the session."),
    )
    assert rows == [
        row
        for first, second in said
        for row in (f"{first}|", f"{second}|", "|", "Sign in|", "4 3 3")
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
    cut = [link[i:i + 64] for i in range(0, len(link), 64)]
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


def test_opening_names_the_saved_account_and_why_it_waits(forth):
    rows = run(forth, [
        "ATACCT-OPENING SHEET HANDLE$ KV ACSV.HANDLE-U ! KV ACSV.HANDLE-A !",
        "1797586200000 KV ACSV.END-MS ! ATACCT-R-LOCKED KV ACSV.REASON !",
        "MOVED ROWS. KS _ACS-VIEW-PHASE _ACS-PHASE$ TYPE CR",
    ])
    assert rows == [
        "Signed in as @alice.example.com until 18 Dec.|",
        "The keyring is locked.|",
        "|",
        "Check the session now|",
        "Sign out|",
        "5 3 3",
        "Opening the saved session",
    ]


def test_signed_in_names_a_did_and_says_why_the_last_check_stopped(forth):
    rows = run(forth, [
        "ATACCT-SIGNED-IN SHEET DID$ KV ACSV.DID-U ! KV ACSV.DID-A !",
        "1797586200000 KV ACSV.END-MS ! ATACCT-R-NETWORK KV ACSV.REASON !",
        "MOVED ROWS.",
    ])
    assert rows == [
        "Signed in as did:plc:abcdefghijklmnopqrstuvwx until 18 Dec.|",
        "The network failed, or the server did not answer in time.|",
        "|",
        "Check the session now|",
        "Sign out|",
        "5 3 3",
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


def test_the_text_rows_never_take_the_highlight(forth):
    rows = run(forth, [
        "ATACCT-WAITING SHEET LINK$ KV ACSV.LINK-U ! KV ACSV.LINK-A ! MOVED",
        # A plain press on the link's rows and on the prose is taken, and
        # the highlight stays on the first action, row 10.
        "4 CLICK SELECTED. 0 CLICK SELECTED.",
        # Home and PgUp pass over the text rows too.
        "KEY-DOWN PRESS CR KEY-HOME KS _ACS.LIST @ _LST-KEYS . SELECTED.",
        # A press on an action selects it, and a second press opens it.
        "11 CLICK SELECTED. 11 CLICK CR CHOSEN.",
    ])
    assert rows == ["-1 10", "-1 10", "-1", "-1 10", "-1 11", "-1", "-1 3"]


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
    assert rows == ["76 5 12 17", "0", "-1", "76 15 12 12", "0"]


LINK2 = (
    "https://bsky.social/oauth/authorize?client_id=http%3A%2F%2Flocalhost"
    "%3Fscope%3Datproto%2520transition%253Ageneric&request_uri=urn%3Aietf"
    "%3Aparams%3Aoauth%3Arequest_uri%3Areq-0123456789abcdef0123456789abcdef"
)


def test_the_painted_link_copies_whole_through_the_viewer(forth):
    # The sheet painted from its own document, in the box Desk gives it on
    # a 100-column screen: inside the dialog's frame the link's rows fill
    # the list from frame to frame, and only its last row is shorter.
    lines = run(forth, ["PAINTED"])
    grid = [
        [(" " if cp == 0 else "" if cp < 0 else chr(cp), 7, 0,
          ATTR_CONTINUATION if cp < 0 else 0) for cp in map(int, line.split())]
        for line in lines
    ]
    assert len(grid) == 40 and all(len(row) == 100 for row in grid)
    text = ["".join(cell[0] or " " for cell in row) for row in grid]
    top = next(i for i, row in enumerate(text) if "Bluesky" in row and "\u250c" in row)
    left = text[top].index("\u250c") + 1
    right = text[top].index("\u2510") - 1
    assert right - left + 1 == 74
    first = next(i for i, row in enumerate(text) if row[left:].startswith("https://"))
    cut = [LINK2[i:i + 74] for i in range(0, len(LINK2), 74)]
    assert [text[first + i][left:left + 74].rstrip() for i in range(len(cut))] == cut
    assert len(cut) == 3 and len(cut[-1]) < 74
    last = (left + len(cut[-1]) - 1, first + len(cut) - 1)
    # A drag from the link's first character to its last, either way,
    # copies the link byte for byte, as does a double click anywhere on it.
    for start, end in (((left, first), last), (last, (left, first))):
        selection = CellSelection()
        selection.press(grid, start, 0.0)
        selection.drag(end)
        selection.release()
        assert selection.columns == (left, right)
        assert selection.text(grid) == LINK2
    for cell in ((left + 40, first + 1), last):
        selection = CellSelection()
        for now in (5.0, 5.2):
            selection.press(grid, cell, now)
            selection.release()
        assert selection.text(grid) == LINK2
    # The whole sheet's text: the status and the prose keep their line
    # breaks, and the link is one line of it.
    selection = CellSelection()
    selection.press(grid, (left, top + 1), 0.0)
    selection.drag((right, first + 8))
    selection.release()
    copied = selection.text(grid).split("\n")
    assert copied[:4] == ["Waiting for the browser", "Up/Down choose  Enter select  Esc close",
                          "Open this link in a browser, sign in, and approve http://localhost:",
                          ""]
    assert copied[4] == LINK2
    assert copied[5:8] == [
        "", "The browser then shows a page that does not load. Copy its whole address,",
        "then choose Paste."]
