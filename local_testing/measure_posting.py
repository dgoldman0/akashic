#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""What posting adds, in guest steps, and the outbox's reclaim backlog.

Counts semantic steps on the MegaPad simulator, natively, in the machines
the posting suites build:

- Pad's counter as the person types: one key typed at the end of a tab
  opened for Bluesky, at texts of about 40, 150 and 280 characters, and of
  150 two-byte characters, against the same key in a tab opened for no
  destination; and the walk alone, _PAD-DOC-WALK, which each keystroke
  calls once and which takes one character step, GR-TEXT-LEN, for each
  character of the text;
- opening the review: Streams' preview of the longest post, and Desk's
  review screen bound, as Desk binds it, and its card list drawn once;
- a post into the outbox: the send of a post with no mention, which the
  outbox admits at once, and of one with a mention, which waits for its
  lookups, apart from building the request; and delivery.read;
- the outbox's reclaim backlog under its real commit pattern: rounds of a
  post admitted by the destination, activated and finished as delivered
  with its receipt, as the dispatcher does, which are the three commits a
  post makes, with the spool's retired and reusable pages and the page
  file's pages after each round.
- Pad's service, which a host runs on each pass while a tab's work is
  pending: whether Pad asks for service with nothing pending, the steps of
  the service called for an instance that asks for none (a host asks the
  instance first and does not call it), of a pass while a post's delivery
  is followed and its next question not yet due, of the pass that asks
  after the delivery, and of the pass that reads the answer.  The suite's
  Pad has no UIDL document, so the status row it updates after a reply is
  not drawn here.

A semantic step is one guest instruction or primitive the simulator
counts; the counts depend on the texts and the store, not on the host.
Posts going out over the network, and their lookups, run on the emulator
in test_at_bidirectional_vertical.py, whose stages print their own steps.

Usage: measure_posting.py OUT.json   (run from Akashic's local_testing)
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import test_desk_review_surface as review  # noqa: E402
import test_pad_owned_documents as pad  # noqa: E402
import test_streams_post_destination as dest  # noqa: E402
import test_streams_posting as posting  # noqa: E402

BUDGET = 20_000_000_000
ROUNDS = 20


def steps(machine, line: str) -> tuple[int, str]:
    runtime = machine.runtime
    result = runtime.evaluate((line + "\n").encode(), source_name="measure",
                              step_budget=BUDGET)
    out = runtime.drain_uart_output().decode("utf-8", "replace")
    assert "??" not in out, out[-2000:]
    return result.semantic_steps, out


def fill(machine, piece: str, count: int) -> None:
    """Types COUNT copies of PIECE at the tab's end, a line at a time."""
    done = 0
    while done < count:
        n = min(60, count - done)
        steps(machine, f'S" {piece * n}" TYPE-IN')
        done += n


def counter(report: dict) -> None:
    machine = pad.SUITE.shared()
    rows = []
    cases = (("bluesky", "300 3000", "x", 29), ("bluesky", "300 3000", "x", 139),
             ("bluesky", "300 3000", "x", 269), ("bluesky", "300 3000", "é", 139),
             ("none", "0 0", "x", 29), ("none", "0 0", "x", 139),
             ("none", "0 0", "x", 269), ("none", "0 0", "é", 139))
    for profile, limits, piece, count in cases:
        n, out = steps(machine, f"FRESH HELLO$ 1 DOC! {limits} EDIT . AT-END")
        assert out.strip() == "0", out
        fill(machine, piece, count)
        # A first keystroke, then the one measured.
        steps(machine, 'S" a" TYPE-IN')
        key, _ = steps(machine, 'S" a" TYPE-IN')
        row = {"profile": profile, "text": f"Hello there + {count} x {piece!r} + aa",
               "characters": 11 + count + 2, "keystroke": key}
        if profile == "bluesky":
            whole, _ = steps(machine, "_PAD-TEXT-WHOLE 2DROP _PAD-TEXT-DONE")
            walked, _ = steps(machine,
                              "_PAD-TEXT-WHOLE 300 3000 _PAD-DOC-WALK 2DROP _PAD-TEXT-DONE")
            _, out = steps(machine, "_PDW-N @ . DOCB _PDS.COUNT @ . DOCB _PDS.BYTES @ .")
            chars, count_shown, nbytes = (int(v) for v in out.split())
            row.update({"walk": walked - whole, "walk_calls": 1,
                        "character_steps": chars, "count_shown": count_shown,
                        "bytes": nbytes})
        rows.append(row)
    report["pad_counter"] = rows


def review_opening(report: dict) -> None:
    machine = posting.SUITE.shared()
    _, out = steps(machine, "T-UP OURS CPRINC-USER T-WHO ! CBR-F-APPROVED T-FLAGS !")
    assert out.strip() == "-1", out
    steps(machine, "CREATE LONGP 300 ALLOT  LONGP 300 CHAR x FILL")
    steps(machine, "LONGP 300 1 SEND-REQ CONSTANT RQ")
    samples = []
    for _ in range(3):
        n, _ = steps(machine, "RQ SI _STM-CAP-SEND-PREVIEW DROP")
        samples.append(n)
        steps(machine, "RQ CBR.RESULT CV-FREE")
    report["review_streams_preview_300_characters"] = samples

    screen = review.SUITE.shared()
    steps(screen, "80 24 SCR-NEW SCR-USE")
    steps(screen, "CREATE LONGR 300 ALLOT  LONGR 300 CHAR x FILL")
    steps(screen, "\n".join((
        ": SCREEN-ON-L  ( -- )",
        "    RS _RVS-SIZE 0 FILL",
        "    TITLE$ ACTION$ LONGR 300 0 RI RVS-BIND",
        "    0 0 8 60 RGN-NEW DUP RRGN !",
        "    ['] _RVS-KEY ['] _RVS-FIELD LST-NEW DUP RLIST !",
        "    LST-CARDS LST-UNTRUSTED OR OVER LST-MODE!",
        "    ['] _RVS-ROW OVER LST-ROW-FLAGS!",
        "    ['] _RVS-OPENED OVER LST-ON-OPEN",
        "    _RVS-COLUMNS 2 2 PICK LST-COLUMNS!",
        "    RS OVER LST-CONTEXT!  3 OVER LST-ROWS!  1 OVER LST-SELECT  RS _RVS.LIST ! ;",
    )))
    bind, draw = [], []
    for _ in range(3):
        n, _ = steps(screen, "SCREEN-ON-L")
        bind.append(n)
        n, _ = steps(screen, "RLIST @ WDG-DRAW")
        draw.append(n)
        steps(screen, "SCREEN-OFF")
    report["review_screen_bind"] = bind
    report["review_screen_first_draw"] = draw


def posting_costs(report: dict) -> None:
    machine = posting.SUITE.shared()
    _, out = steps(machine, "T-UP OURS CPRINC-USER T-WHO ! CBR-F-APPROVED T-FLAGS !")
    assert out.strip() == "-1", out
    # The first send writes the account's records; measure the ones after.
    steps(machine, "POST$ 1 SEND DROP CBR-FREE")
    request, admit, mention, read = [], [], [], []
    for revision in range(2, 5):
        n, _ = steps(machine, f"POST$ {revision} SEND-REQ CBR-FREE")
        request.append(n)
        n, out = steps(machine, f"POST$ {revision + 10} SEND . CBR-FREE")
        assert out.strip() == "0", out
        admit.append(n)
        n, out = steps(machine, f"POST-M$ {revision + 20} SEND . CBR-FREE")
        assert out.strip() == "0", out
        mention.append(n)
    steps(machine, "POST$ 2 SEND DROP DUP DELIVERY. CBR-FREE")
    steps(machine, "\n".join((
        ": FOLLOW-N  ( -- )",
        "    CBR-NEW THROW >R T-LOC2 R@ CBR.ARGS QLOC-VALUE! THROW",
        "    R@ SI _STM-CAP-DELIVERY-H DROP R> CBR-FREE ;",
    )))
    for _ in range(3):
        n, _ = steps(machine, "FOLLOW-N")
        read.append(n)
    report["send_request_built_by_the_suite"] = request
    report["send_no_mention_admitted"] = admit
    report["send_with_mention_kept_for_lookups"] = mention
    report["delivery_read_queued"] = read



def pad_service(report: dict) -> None:
    machine = pad.SUITE.shared()
    # Nothing pending: an edit and typing leave Pad asking for no service.
    _, out = steps(machine, 'FRESH HELLO$ 1 DOC! 300 3000 EDIT . AT-START S" Hi! " TYPE-IN '
                            "PAD-INST CINST-SERVICE? .")
    assert out.split() == ["0", "0"], out
    idle = [steps(machine, "PAD-INST PAD-SERVICE-CB DROP")[0] for _ in range(3)]
    # A post on its way: sent, the send answered, the delivery followed.
    _, out = steps(machine, '0 _PAD-DO-POST TOOK PAD-INST PAD-SERVICE-CB . '
                            'S" sending" STATE! PAD-INST PAD-SERVICE-CB . '
                            "PAD-INST CINST-SERVICE? .")
    assert out.split() == ["-1", "-1", "-1"], out
    waiting = [steps(machine, "PAD-INST PAD-SERVICE-CB DROP")[0] for _ in range(3)]
    # Its second up: the pass that asks after the delivery, then the pass
    # that reads the answer, delivered.
    steps(machine, "0 DOCB _PDS.POLL-AT !")
    asked, _ = steps(machine, "PAD-INST PAD-SERVICE-CB DROP")
    steps(machine, 'S" delivered" STATE!')
    read, _ = steps(machine, "PAD-INST PAD-SERVICE-CB DROP")
    _, out = steps(machine, "PAD-INST CINST-SERVICE? . DOCB _PDS-NOTE$ TYPE")
    assert out.split() == ["0", "posted"], out
    report["pad_service"] = {
        "asks_with_nothing_pending": False,
        "asks_once_posted": False,
        "called_for_an_instance_asking_for_none": idle,
        "pass_while_a_delivery_is_followed": waiting,
        "pass_that_asks_after_the_delivery": asked,
        "pass_that_reads_the_answer": read,
    }


RECEIPT = (b"at://did:plc:abcdefghijklmnopqrstuvwx/app.bsky.feed.post/3kuxxnvrfns2b"
           + b"bafyreiaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")
URI_U = 70


def reclaim(report: dict) -> None:
    machine = dest.SUITE.shared()
    _, out = steps(machine, "T-UP")
    assert "dest 0" in out, out
    steps(machine, "\n".join((
        # Records the spool reads and writes, on cell boundaries.
        "CREATE R-ATT-M STREAMS-OPATT-SIZE 8 + ALLOT  : R-ATT  R-ATT-M 7 + -8 AND ;",
        "CREATE R-COMP-M STREAMS-SPOOL-COMPLETION-SIZE 8 + ALLOT",
        ": R-COMP  R-COMP-M 7 + -8 AND ;",
        "CREATE R-AID-M RID-SIZE 8 + ALLOT  : R-AID  R-AID-M 7 + -8 AND ;",
        "CREATE R-DID-M RID-SIZE 8 + ALLOT  : R-DID  R-DID-M 7 + -8 AND ;",
        f"CREATE R-RCPT {len(RECEIPT)} ALLOT",
        # FEEDSRC-STORE@ ( owner -- spool work read-only? status )
        ": R-SPOOL  ( -- spool work ) T-FEEDS FEEDSRC-STORE@ 2DROP ;",
        ": R-SOURCE  ( offset destination requested-u context -- actual-u status )",
        "    DROP >R R-RCPT ROT + SWAP R@ MOVE R> PERSIST-S-OK ;",
        ": R-ADMIT  ( revision -- ) T-TEXT$ ROT T-SEND . T-DEST SPDEST-ATTEMPT R-AID RID-COPY ;",
        ": R-ACTIVATE  ( now -- ) >R R-AID 1 R> R-ATT R-SPOOL STREAMS-SPOOL-ACTIVATE . ;",
        ": R-FINISH  ( now -- )",
        "    R-COMP STREAMS-SPOOL-COMPLETION-INIT DROP",
        "    STREAMS-OPATT-STATE-DELIVERED R-COMP SPOOLCOMP.STATE !",
        "    STREAMS-OPATT-EFFECT-APPLIED R-COMP SPOOLCOMP.EFFECT !",
        "    STREAMS-OPATT-REASON-NONE R-COMP SPOOLCOMP.REASON !",
        # A delivered post's evidence, as the dispatcher writes it: the time it
        # was delivered and an identity of the delivery, unique to the attempt.
        "    DUP R-COMP SPOOLCOMP.FINISHED-MS ! R-COMP SPOOLCOMP.DELIVERED-MS !",
        "    R-AID R-DID RID-COPY R-DID C@ 1 XOR R-DID C!",
        "    R-DID R-COMP SPOOLCOMP.DELIVERY-ID RID-COPY",
        f"    {URI_U} R-COMP SPOOLCOMP.REMOTE-RECEIPT-U !",
        f"    {len(RECEIPT) - URI_U} R-COMP SPOOLCOMP.REMOTE-CORRELATION-U !",
        "    ['] R-SOURCE R-COMP SPOOLCOMP.SOURCE-XT ! 0 R-COMP SPOOLCOMP.SOURCE-CONTEXT !",
        f"    R-RCPT {len(RECEIPT)} R-COMP SPOOLCOMP.REMOTE-DIGEST SHA3-256-HASH",
        "    R-AID R-ATT SOPATT.RECORD-REVISION @ R-COMP R-ATT R-SPOOL",
        "        STREAMS-SPOOL-TERMINALIZE . ;",
        ": R-COUNTS  ( -- )",
        "    R-SPOOL NIP _SSPW.RECLAIM DUP RECLAIM-RETIRED-COUNT@ . RECLAIM-REUSABLE-COUNT@ .",
        "    R-SPOOL DROP _SSP-D.STORE @ PSTORE-CURRENT-ROOT@ PROOTV.PAGE-COUNT @ . ;",
    )))
    _, out = steps(machine, "R-RCPT .")
    machine.runtime.memory.write_bytes(int(out.split()[0]), RECEIPT)
    _, out = steps(machine, "R-COUNTS")
    report["reclaim_before"] = [int(v) for v in out.split()]
    rounds = []
    now = 2000
    for revision in range(1, ROUNDS + 1):
        n_admit, out_a = steps(machine, f"{revision} R-ADMIT")
        now += 10
        n_activate, out_b = steps(machine, f"{now} R-ACTIVATE")
        now += 10
        n_finish, out_c = steps(machine, f"{now} R-FINISH")
        assert (out_a.strip(), out_b.strip(), out_c.strip()) == ("0", "0", "0"), (
            out_a, out_b, out_c)
        _, out = steps(machine, "T-DEST SPDEST-ATTEMPT T-DEST SPDEST-DELIVERY@ . . R-COUNTS")
        status, delivery, retired, reusable, pages = (int(v) for v in out.split())
        assert (status, delivery) == (0, 2), out
        rounds.append({"round": revision, "admit": n_admit, "activate": n_activate,
                       "finish": n_finish, "retired": retired, "reusable": reusable,
                       "pages": pages})
    report["reclaim_rounds"] = rounds


def main() -> None:
    out_path = sys.argv[1]
    report: dict = {}
    # Each part's figures are kept as soon as it ends.
    for part in (counter, review_opening, posting_costs, pad_service, reclaim):
        part(report)
        with open(out_path, "w") as handle:
            json.dump(report, handle, indent=2)
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
