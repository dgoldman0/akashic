#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Score-guided Daybook day planner tests (Part 9f).

Verifies:
  1. Static UIDL neutrality and Plan menu / F5 shortcut presence.
  2. Lossless Markdown task hint parsing (duration, time preference,
     deadline, and topic hashing).
  3. SSEARCH-BEAM day planning over SSEARCH-KERNEL-LINEAR registered
     through chiplet-bridge.f: gap subtraction, non-greedy deadline
     scheduling, daypart preferences, overbooked bin-packing, and
     subject continuity.
  4. Deterministic on-machine preference learning via DBP-FEEDBACK
     (SSEARCH-LEARN-MARGIN-STEP) and DBP-RESET-WEIGHTS.
  5. Daybook applet integration: lazy planner init, sectioned list
     formatting, idempotent Apply Plan event creation, and zero leaked
     tile scorers after DAYBOOK-SHUTDOWN-CB.
"""

from __future__ import annotations

from pathlib import Path
import sys

import pytest

LOCAL_TESTING = Path(__file__).resolve().parent
AKASHIC_ROOT = LOCAL_TESTING.parent
sys.path.insert(0, str(LOCAL_TESTING))

from native_forth import NativeForth  # noqa: E402


PLANNER_F = AKASHIC_ROOT / "akashic/tui/applets/daybook/planner.f"
DAYBOOK_F = AKASHIC_ROOT / "akashic/tui/applets/daybook/daybook.f"
DAYBOOK_UIDL = AKASHIC_ROOT / "akashic/tui/applets/daybook/daybook.uidl"


def _fnv1a_lower(word: str) -> int:
    h = 0x811C9DC5
    for b in word.lower().encode("ascii"):
        h = ((h ^ b) * 0x01000193) & 0xFFFFFFFF
    return h


PLANNER_PRELUDE = r"""
VARIABLE _TP-RAW
VARIABLE _TP-P
: TP-OPEN  ( -- )
    DBP-MEASURE ALLOCATE THROW DUP _TP-RAW !
    DBP-MEASURE 101 1 DBP-INIT THROW _TP-P ! ;
: TP-CLOSE  ( -- )
    _TP-P @ ?DUP IF DBP-CLOSE 0 _TP-P ! THEN
    _TP-RAW @ ?DUP IF FREE 0 _TP-RAW ! THEN ;
: TP-DUMP-SLOTS  ( -- )
    ." SLOTS " _TP-P @ DBP-SLOT-COUNT .
    ." UNPL " _TP-P @ DBP-UNPLACED-COUNT .
    ." SCORE " _TP-P @ DBP-SCORE@ .
    ." ALT " _TP-P @ DBP-ALT-AVAILABLE? .
    ." ALTSCR " _TP-P @ DBP-ALT-SCORE@ .
    ." EXP " _TP-P @ DBP-EXPANSIONS@ . CR
    _TP-P @ DBP-SLOT-COUNT 0 ?DO
        I _TP-P @ DBP-SLOT@ 0= THROW >R
        ." S " SWAP . . R> . CR
    LOOP
    _TP-P @ DBP-UNPLACED-COUNT 0 ?DO
        I _TP-P @ DBP-UNPLACED@ 0= THROW
        ." U " SWAP . . CR
    LOOP ;
: TP-DUMP-WEIGHTS  ( -- )
    ." W"
    DBP-NUM-FEATURES 0 ?DO
        SPACE I _TP-P @ DBP-WEIGHT@ .
    LOOP CR ;
"""

PLANNER_SUITE = NativeForth(
    ("tui/applets/daybook/planner.f",),
    prelude=tuple(PLANNER_PRELUDE.strip().splitlines()),
)

DAYBOOK_SUITE = NativeForth(
    ("tui/applets/daybook/daybook.f",),
    prelude=(
        "VARIABLE _TD-INST",
        ": TD-SETUP  ( -- )",
        "    _DAYBOOK-COMP-SETUP",
        "    DAYBOOK-COMP-DESC CINST-NEW THROW _TD-INST !",
        "    _TD-INST @ _DB-ACTIVATE",
        "    0 _DB-AV-LIST ! 0 _DB-AV-RGN ! 0 _DB-AUTOMATIONS-SHOWN !",
        "    0 _DB-PLANNER-SHOWN ! 0 _DB-PLANNER ! 0 _DB-PL-RAW !",
        "    0 _DB-PL-LIST ! 0 _DB-PL-RGN ! 0 _DB-PL-ROW-N !",
        "    0 _DB-PROMPT ! 0 _DB-PROMPT-RGN ! 0 _DB-GRID-WIDGET !",
        "    0 _DB-GRID-RGN ! 0 _DB-AGENDA ! 0 _DB-AGENDA-RGN !",
        "    0 _DB-CH-LIST ! 0 _DB-CH-RGN ! 0 _DB-PE-TXTA ! 0 _DB-PE-RGN !",
        "    0 _DB-PE-BUF ! 0 _DB-DT-LIST ! 0 _DB-DT-RGN ! 0 _DB-PANEL-RGN !",
        "    0 _DB-E-BODY ! 0 _DB-E-SBAR ! 0 _DB-E-SBAR-DATE ! 0 _DB-E-SBAR-STATE !",
        "    _DB-RESOURCE-SESSION RSES-CLEAR",
        "    0 _DB-AV DBAV-INIT",
        "    0 _DB-DIRTY ! 0 _DB-SOURCE-BLOCKED ! 0 _DB-SAVE-STALE !",
        "    1783641600 DUP _DB-TODAY-CACHE ! _DB-SELECTED-DATE !",
        "    _DB-CLEAR ;",
    ),
)


@pytest.fixture(scope="module")
def planner_forth():
    return PLANNER_SUITE.shared()


@pytest.fixture(scope="module")
def daybook_forth():
    return DAYBOOK_SUITE.shared()


def _lines(forth, prog: list[str], max_steps: int = 2_000_000_000) -> list[str]:
    out = forth.run(prog, max_steps).decode("latin-1")
    assert "??" not in out, out[-3000:]
    assert "ABORT" not in out, out[-3000:]
    return [line.strip() for line in out.replace("\r", "").splitlines() if line.strip()]


def test_uidl_and_planner_sources_are_renderer_neutral() -> None:
    uidl = DAYBOOK_UIDL.read_text(encoding="utf-8")
    planner = PLANNER_F.read_text(encoding="utf-8")
    assert '<menu label=Plan>' in uidl
    assert '<item text="Plan Day" do=planner key=F5/>' in uidl
    assert '<action do=planner key=F5/>' in uidl
    for forbidden in (
        "rich-terminal.f",
        "RTAPT-",
        "UTUI-SEMANTIC-SET",
        "UTUI-SEMANTIC-TOUCH",
        "RET_CONTROL_COLLECTIONS",
    ):
        assert forbidden not in uidl
        assert forbidden not in planner


def test_task_hint_parsing(planner_forth) -> None:
    rows = _lines(
        planner_forth,
        [
            'S" Write summary" DBP-PARSE-TASK-HINTS . . . . CR',
            'S" Math review [45m] @11:30 @morning" DBP-PARSE-TASK-HINTS . . . . CR',
            'S" Lab notes [2H] @afternoon" DBP-PARSE-TASK-HINTS . . . . CR',
            'S" The physics problem set [90m] @evening" DBP-PARSE-TASK-HINTS . . . . CR',
            'S" Math exercises [1h]" DBP-PARSE-TASK-HINTS . . . . CR',
        ],
    )
    # Stack output order is: topic due pref dur (top to bottom printed by `. . . .`)
    def parse_row(line: str) -> tuple[int, int, int, int]:
        topic, due, pref, dur = (int(x) for x in line.split())
        return dur, pref, due, topic

    assert parse_row(rows[0]) == (30, 0, -1, _fnv1a_lower("write"))
    assert parse_row(rows[1]) == (45, 1, 11 * 60 + 30, _fnv1a_lower("math"))
    assert parse_row(rows[2]) == (120, 2, -1, _fnv1a_lower("lab"))
    assert parse_row(rows[3]) == (90, 3, -1, _fnv1a_lower("physics"))
    assert parse_row(rows[4]) == (60, 0, -1, _fnv1a_lower("math"))
    # Same topic hash for "Math review" and "Math exercises"
    assert parse_row(rows[1])[3] == parse_row(rows[4])[3]


def test_beam_search_deadline_rescue_and_gap_subtraction(planner_forth) -> None:
    """Task 0 has no deadline; Task 1 has @09:00 deadline; 09:00-11:00 is busy.

    A greedy scheduler would place Task 0 at 08:00 and force Task 1 past its
    09:00 deadline. SSEARCH-BEAM must keep both branches and place Task 1 at
    08:00 and Task 0 at 11:00.
    """
    rows = _lines(
        planner_forth,
        [
            "TP-OPEN",
            # Verify tile scorer registered through chiplet-bridge
            '." KID " _TP-P @ DBP-SCORER-KID@ . CHIPLET-SCORER-COUNT@ . CR',
            # Overlapping busy meetings: 09:00-10:30 and 10:00-11:00 -> merged 09:00-11:00
            "540 90 _TP-P @ DBP-ADD-BUSY 0= THROW",
            "600 60 _TP-P @ DBP-ADD-BUSY 0= THROW",
            # Out-of-workday event ignored cleanly
            "420 30 _TP-P @ DBP-ADD-BUSY 0= THROW",
            '10 S" Read chapter [60m]" _TP-P @ DBP-ADD-TASK 0= THROW',
            '11 S" Submit lab [60m] @09:00" _TP-P @ DBP-ADD-TASK 0= THROW',
            "_TP-P @ DBP-PLAN THROW",
            "TP-DUMP-SLOTS",
            "TP-CLOSE",
            '." AFTER " CHIPLET-SCORER-COUNT@ . CR',
        ],
    )
    kid_line = [r for r in rows if r.startswith("KID ")][0].split()
    assert int(kid_line[1]) >= 1
    assert int(kid_line[2]) == 1

    slots = [tuple(int(x) for x in r.split()[1:]) for r in rows if r.startswith("S ")]
    # Sorted by start minute: entry 11 (Submit lab @09:00) at 08:00 (480),
    # entry 10 (Read chapter) at 11:00 (660).
    assert slots == [(11, 480, 60), (10, 660, 60)], rows

    after_line = [r for r in rows if r.startswith("AFTER ")][0].split()
    assert int(after_line[1]) == 0


def test_overbooked_day_packs_more_tasks(planner_forth) -> None:
    """Only 08:00-09:00 (60m) is free; tasks are [60m], [30m], [30m].

    Beam search should skip the 60m task and schedule both 30m tasks to
    maximize Placed (2/3 vs 1/3).
    """
    rows = _lines(
        planner_forth,
        [
            "TP-OPEN",
            "540 660 _TP-P @ DBP-ADD-BUSY 0= THROW",
            '0 S" Deep refactor [60m]" _TP-P @ DBP-ADD-TASK 0= THROW',
            '1 S" Reply mail [30m]" _TP-P @ DBP-ADD-TASK 0= THROW',
            '2 S" Review notes [30m]" _TP-P @ DBP-ADD-TASK 0= THROW',
            "_TP-P @ DBP-PLAN THROW",
            "TP-DUMP-SLOTS",
            "TP-CLOSE",
        ],
    )
    slots = [tuple(int(x) for x in r.split()[1:]) for r in rows if r.startswith("S ")]
    unpl = [tuple(int(x) for x in r.split()[1:]) for r in rows if r.startswith("U ")]
    assert slots == [(1, 480, 30), (2, 510, 30)], rows
    assert unpl == [(0, 60)], rows


def test_preference_learning_and_weight_reset(planner_forth) -> None:
    """Default weights put @afternoon at 12:00 with compact morning as alt.

    Preferring the compact alternative via DBP-FEEDBACK shifts weights via
    SSEARCH-LEARN-MARGIN-STEP so re-planning chooses the compact morning
    schedule; DBP-RESET-WEIGHTS restores the shipped defaults and original plan.
    """
    rows = _lines(
        planner_forth,
        [
            "TP-OPEN",
            '0 S" Draft report [60m] @morning" _TP-P @ DBP-ADD-TASK 0= THROW',
            '1 S" Lab review [60m] @afternoon" _TP-P @ DBP-ADD-TASK 0= THROW',
            "_TP-P @ DBP-PLAN THROW",
            '." PHASE1" CR TP-DUMP-WEIGHTS TP-DUMP-SLOTS',
            # Learn preference for compact alternative
            '." FB " TRUE _TP-P @ DBP-FEEDBACK . CR',
            '." PHASE2" CR TP-DUMP-WEIGHTS',
            "_TP-P @ DBP-PLAN THROW",
            "TP-DUMP-SLOTS",
            # Reset weights and re-plan
            "_TP-P @ DBP-RESET-WEIGHTS",
            "_TP-P @ DBP-PLAN THROW",
            '." PHASE3" CR TP-DUMP-WEIGHTS TP-DUMP-SLOTS',
            "TP-CLOSE",
        ],
    )

    p1_idx = rows.index("PHASE1")
    p2_idx = rows.index("PHASE2")
    p3_idx = rows.index("PHASE3")

    p1_w = [int(x) for x in rows[p1_idx + 1].split()[1:]]
    assert p1_w == [32, 24, 20, 14, 16, 10]
    p1_meta = rows[p1_idx + 2].split()
    assert int(p1_meta[7]) == -1  # ALT available
    p1_slots = [tuple(int(x) for x in r.split()[1:]) for r in rows[p1_idx + 3:p2_idx] if r.startswith("S ")]
    # Default: Draft report at 08:00 (480), Lab review at 12:00 (720)
    assert p1_slots == [(0, 480, 60), (1, 720, 60)], rows

    # Verify exact linear dot-product parity against Python reference for Phase 1
    # Features for (08:00, 12:00): placed=16, ontime=16, pref=16, compact=8, cont=8, early=13
    expected_p1_score = 32 * 16 + 24 * 16 + 20 * 16 + 14 * 8 + 16 * 8 + 10 * 13
    assert int(p1_meta[5]) == expected_p1_score

    fb_line = [r for r in rows if r.startswith("FB ")][0].split()
    assert int(fb_line[1]) == -1  # updated? = TRUE

    p2_w = [int(x) for x in rows[p2_idx + 1].split()[1:]]
    assert p2_w != p1_w
    assert p2_w[2] < p1_w[2]  # Time pref decreased
    assert p2_w[3] > p1_w[3]  # Compact increased
    assert p2_w[5] > p1_w[5]  # Early increased

    p2_slots = [tuple(int(x) for x in r.split()[1:]) for r in rows[p2_idx + 2:p3_idx] if r.startswith("S ")]
    # After learning: compact morning schedule (08:00, 09:00) wins!
    assert p2_slots == [(0, 480, 60), (1, 540, 60)], rows

    p3_w = [int(x) for x in rows[p3_idx + 1].split()[1:]]
    assert p3_w == [32, 24, 20, 14, 16, 10]
    p3_slots = [tuple(int(x) for x in r.split()[1:]) for r in rows[p3_idx + 2:] if r.startswith("S ")]
    assert p3_slots == [(0, 480, 60), (1, 720, 60)], rows


def test_daybook_applet_planner_integration_and_teardown(daybook_forth) -> None:
    """Exercise Daybook's F5 planner rebuild, row formatting, Apply, and shutdown."""
    rows = _lines(
        daybook_forth,
        [
            "TD-SETUP",
            # Add fixed event 09:00-10:00 and two open tasks
            '_DB-K-EVENT 0 _DB-SELECTED-DATE @ 540 S" Standup [60m]" _DB-ADD DROP',
            '_DB-K-TASK  0 _DB-SELECTED-DATE @ -1  S" Draft outline [60m] @morning" _DB-ADD DROP',
            '_DB-K-TASK  0 _DB-SELECTED-DATE @ -1  S" Code review [60m] @afternoon" _DB-ADD DROP',
            # Rebuild planner lazily with a real LST widget so _DB-PL-FIELD runs end-to-end
            "0 0 20 72 RGN-NEW DUP _DB-PL-RGN !",
            "' _DB-PL-KEY ' _DB-PL-FIELD LST-NEW DUP _DB-PL-LIST !",
            "_TD-INST @ OVER LST-CONTEXT! DROP",
            "_DB-PL-REBUILD 0= THROW",
            '." SCORERS-LIVE " CHIPLET-SCORER-COUNT@ . _DB-PL-ROW-N @ . CR',
            ": _TD-ROWS  _DB-PL-ROW-N @ 0 ?DO",
            '    ." R " I . I 0 _DB-PL-LIST @ _DB-PL-FIELD TYPE ."  | " I 1 _DB-PL-LIST @ _DB-PL-FIELD TYPE CR',
            "  LOOP ;",
            "_TD-ROWS",
            '." BEFORE-EVENTS " _DB-K-EVENT _DB-KIND-COUNT . CR',
            ": _TD-APPLY-PASS",
            "  0 _DBP-AP-ADDED !",
            "  _DB-PLANNER @ DBP-SLOT-COUNT 0 ?DO",
            "    I _DB-PLANNER @ DBP-SLOT@ 0= THROW DROP _DBP-AP-START ! _DBP-AP-EIDX !",
            "    _DBP-AP-EIDX @ _DB-ENTRY DUP _DB-E-TEXT + _DBP-AP-TA ! _DB-E-TEXT-U + @ _DBP-AP-TU !",
            "    _DBP-AP-START @ _DBP-AP-TA @ _DBP-AP-TU @ _DB-PL-DUP-EVENT? 0= IF",
            "      _DB-K-EVENT 0 _DB-SELECTED-DATE @ _DBP-AP-START @ _DBP-AP-TA @ _DBP-AP-TU @ _DB-ADD 0< 0= IF 1 _DBP-AP-ADDED +! THEN",
            "    THEN",
            "  LOOP ;",
            "_TD-APPLY-PASS",
            '." APPLIED " _DBP-AP-ADDED @ . _DB-K-EVENT _DB-KIND-COUNT . CR',
            # Verify idempotence: second pass adds 0 duplicates
            "_TD-APPLY-PASS",
            '." DUP-ADDED " _DBP-AP-ADDED @ . CR',
            # Shutdown must cleanly unregister the tile scorer and free workspace
            "_TD-INST @ DAYBOOK-SHUTDOWN-CB",
            '." SCORERS-AFTER " CHIPLET-SCORER-COUNT@ . _DB-PLANNER @ . CR',
            "_TD-INST @ CINST-FREE",
        ],
    )
    live = [r for r in rows if r.startswith("SCORERS-LIVE ")][0].split()
    assert int(live[1]) == 1
    assert int(live[2]) == 10  # 1 header + 2 slots + 1 weights header + 6 weights = 10

    rendered = [r for r in rows if r.startswith("R ")]
    assert any("PROPOSED SCHEDULE" in r for r in rendered), rendered
    # With Standup 09:00-10:00, placing Draft outline @morning at 10:00-11:00
    # stays in morning while maximizing compactness before 12:00-13:00 afternoon.
    assert any("Draft outline [60m] @morning" in r and "10:00-11:00 (60m)" in r for r in rendered), rendered
    assert any("Code review [60m] @afternoon" in r and "12:00-13:00 (60m)" in r for r in rendered), rendered
    assert any("PLANNER WEIGHTS" in r for r in rendered), rendered
    assert any("Placed" in r and "w=32" in r for r in rendered), rendered

    before = [r for r in rows if r.startswith("BEFORE-EVENTS ")][0].split()
    assert int(before[1]) == 1

    applied = [r for r in rows if r.startswith("APPLIED ")][0].split()
    assert int(applied[1]) == 2
    assert int(applied[2]) == 3

    dup = [r for r in rows if r.startswith("DUP-ADDED ")][0].split()
    assert int(dup[1]) == 0

    after = [r for r in rows if r.startswith("SCORERS-AFTER ")][0].split()
    assert int(after[1]) == 0
    assert int(after[2]) == 0
