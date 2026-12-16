# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A frame's build leaves the data stack as it found it, frame after frame.

Each rich frame built afresh plans every document's menus (RUCP-BUILD),
writes every text collection's content (_RTHP-W-COLLECTION-CONTENT) and
stages the candidate's bank (_RTHP-STAGE-BANK).  A cell one of them leaves
behind stays on core 0's data stack for the rest of the session, and the
next frame leaves another.  The stack grows down through KDOS's dictionary
with nothing in its way, so the session fails far from the cause once the
stack reaches a word it needs.

So each check runs its step several times, as successive frames do, and
requires the stack to hold exactly the step's results each time.  The
steps are the production words.  The menus come from a real UIDL document
through the real menu snapshot; the text collection is packed by the real
STX1 packer; only the stage's callees, which have their own units, are
scripted.  There is no Desktop boot, terminal or worker.
"""

from __future__ import annotations

import re

import pytest

from native_forth import NativeForth
from test_rich_grid_fallback import COUNTERS, GridFallbackHarness
from test_rich_terminal_control_map import (
    MASK64, MegaForthRuntime, PRODUCER, ROOT, _definitions,
)


# --- Menus: RUCP-BUILD over a captured menu snapshot -----------------------

# A bar, two menus, four items, two with shortcuts, and a separator.
MENU = (
    "<uidl><menubar>"
    "<menu label=File>"
    '<item text="New File" key=Ctrl+N/>'
    "<item text=Save key=Ctrl+S/>"
    "<separator/>"
    "<item text=Quit/>"
    "</menu>"
    "<menu label=Help><item text=About/></menu>"
    "</menubar></uidl>"
)
MENU_RECORDS = 8
BUILDS = 4

MENU_PRELUDE = (
    "CREATE _TB 4096 ALLOT  VARIABLE _TL",
    ": TR  0 _TL ! ;",
    ": TC  ( c -- ) _TB _TL @ + C!  1 _TL +! ;",
    ": TA  ( -- addr u ) _TB _TL @ ;",
    "VARIABLE _RGN_SLOT",
    ": T-RGN  0 0 24 80 RGN-NEW _RGN_SLOT ! ;",
    "80 24 SCR-NEW SCR-USE",
    # Caller banks for one capture and one plan of up to T-MAX records,
    # with the work banks indexed by source index up to T-MAX.
    "64 CONSTANT T-MAX",
    ": T-ALIGNED  ( a -- a' )  7 + -8 AND ;",
    "CREATE _MW T-MAX UMSN-WORK-ENTRY-SIZE * 8 + ALLOT",
    "CREATE _MWT 1024 ALLOT",
    "CREATE _MR T-MAX UMSN-RECORD-SIZE * 8 + ALLOT",
    "CREATE _MT 1024 ALLOT",
    "CREATE _Q RUCP-REQUEST-SIZE 8 + ALLOT",
    "CREATE _LK T-MAX RUCP-LOOKUP-ENTRY-SIZE * 8 + ALLOT",
    "CREATE _O1 T-MAX 8 * 8 + ALLOT",
    "CREATE _O2 T-MAX 8 * 8 + ALLOT",
    "CREATE _PL RTE-CONTROL-PLAN-SIZE 8 + ALLOT",
    "CREATE _CT T-MAX RTE-CONTROL-SIZE * 8 + ALLOT",
    "CREATE _CR T-MAX RUCP-CORRELATION-SIZE * 8 + ALLOT",
    "VARIABLE T-COUNT  VARIABLE T-TEXT  VARIABLE T-HIGH  VARIABLE T-BEFORE",
    ": T-QA  ( -- q )  _Q T-ALIGNED ;",
    ": T-RECORDS  ( -- a )  _MR T-ALIGNED ;",
    # Capture the loaded document's menus as generation 1.
    ": T-CAPTURE  ( -- )",
    "    1 _MW T-ALIGNED T-MAX UMSN-WORK-ENTRY-SIZE * _MWT 1024",
    "    T-RECORDS T-MAX UMSN-RECORD-SIZE * _MT 1024 UMSN-CAPTURE",
    '    ." capture=" . T-TEXT ! T-COUNT ! ;',
    # The request the producer makes for one document: the whole surface,
    # no clip, and work banks up to the last record's source index.
    ": T-REQUEST  ( -- )",
    "    T-QA RUCP-REQUEST-CLEAR",
    "    77 1 2 1 100 T-QA RUCP-REQUEST-IDENTITY!",
    "    80 24 7 0 0 80 24 0 0 0 0 0 RTE-REGION-VISIBLE T-QA RUCP-REQUEST-REGION!",
    "    T-RECORDS T-COUNT @ UMSN-RECORD-SIZE * _MT T-TEXT @",
    "        T-QA RUCP-REQUEST-SOURCE!",
    "    T-RECORDS T-COUNT @ 1- UMSN-RECORD-SIZE * +",
    "        UMSN-RECORD-SOURCE-INDEX@ 1+ T-HIGH !",
    '    T-HIGH @ T-MAX > ABORT" source index past the work banks"',
    "    _LK T-ALIGNED T-HIGH @ RUCP-LOOKUP-ENTRY-SIZE *",
    "    _O1 T-ALIGNED T-HIGH @ 8 *  _O2 T-ALIGNED T-HIGH @ 8 *",
    "        T-QA RUCP-REQUEST-WORK!",
    "    _PL T-ALIGNED RTE-CONTROL-PLAN-SIZE",
    "    _CT T-ALIGNED T-COUNT @ RTE-CONTROL-SIZE *",
    "    _CR T-ALIGNED T-COUNT @ RUCP-CORRELATION-SIZE *",
    "        T-QA RUCP-REQUEST-OUTPUT! ;",
    # One build: the cells it left, its status, last ID and count, and the
    # stack's depth once its six results are taken.
    ": T-BUILD  ( -- )",
    "    DEPTH T-BEFORE !",
    "    T-QA RUCP-BUILD",
    '    ." left=" DEPTH T-BEFORE @ - .',
    '    ." status=" . ." last=" . DROP DROP DROP ." count=" .',
    '    ." depth=" DEPTH . CR ;',
)

MENU_SUITE = NativeForth(("tui/rich-terminal/uidl-control-planner.f",),
                         prelude=MENU_PRELUDE)


def _values(line: str) -> dict[str, int]:
    return {key: int(value) for key, value in re.findall(r"(\S+?)=(-?\d+)", line)}


def test_planning_menus_leaves_only_the_builds_results_build_after_build():
    program = ["T-RGN", "TR"]
    program += [f"{ord(ch)} TC" for ch in MENU]
    program += [
        "TA _RGN_SLOT @ UTUI-LOAD DROP",
        'T-CAPTURE ." records=" T-COUNT @ . CR',
        "T-REQUEST",
        '." start=" DEPTH . CR',
        *(["T-BUILD"] * BUILDS),
    ]
    raw = MENU_SUITE.run(program, 200_000_000)
    text = raw.decode(errors="replace")
    assert "??" not in text and "ABORT" not in text, text[-2000:]
    lines = text.splitlines()
    head = _values(next(line for line in lines if "records=" in line))
    assert head == {"capture": 0, "records": MENU_RECORDS}
    start = _values(next(line for line in lines if "start=" in line))["start"]
    builds = [_values(line) for line in lines if line.startswith("left=")]
    # Each build leaves its six results and nothing else, and once they are
    # taken the stack is back where it began.
    assert builds == [{"left": 6, "status": 0, "last": 100 + MENU_RECORDS - 1,
                       "count": MENU_RECORDS, "depth": start}] * BUILDS


# --- Text collections: the real content step and STX1 packer ---------------

# Room for the fixture's three-item STX1 content after the cursor.
CONTENT_ROOM = 1024
SENTINEL = 0x5E5E5E5E5E5E5E5E


@pytest.fixture(params=("python", "native"))
def content(request):
    return GridFallbackHarness(request.param, real_content=True)


def _text_area(h, text_bytes):
    h.setup((1, 1, 1), family="USCOL-F-TEXT-AREA", text_bytes=text_bytes)
    # The packer records the source's content epoch as the revision.
    h.field(h.producer, "_RTHP.SOURCE-CONTENT-EPOCH", 5)


def test_writing_a_text_collection_leaves_only_its_status_write_after_write(content):
    h = content
    start = COUNTERS["_RTHP-W-CONTENT-CURSOR"]
    results = []
    for _ in range(3):
        _text_area(h, CONTENT_ROOM)
        results.append(h.write())
        written = h.variable("_RTHP-W-CONTENT-U")
        assert written > 0
        assert h.variable("_RTHP-W-CONTENT-CURSOR") == start + written
        assert h.runtime.memory.read_bytes(h.text + start, 4) == b"STX1"
        h.guards()
    assert results == [(h.constant("RTE-S-OK"),)] * 3


def test_a_text_collection_without_room_leaves_the_callers_cells(content):
    h = content
    results = []
    for _ in range(3):
        # 128 bytes cannot hold the content after the cursor.
        _text_area(h, 128)
        results.append(h.results("_RTHP-W-WRITE-TEXT-COLLECTION", SENTINEL))
        # The refusal writes no text and moves no cursor; only the control
        # and correlation slots it reserved were cleared.
        after = h.snapshot()
        assert after["text"] == h.before["text"]
        assert after["counters"] == h.before["counters"]
        h.guards()
    assert results == [(SENTINEL, h.constant("RTE-S-CAPACITY"))] * 3


# --- The bank's stage: its own words, with scripted callees ----------------

# Each callee answers from a cell the test sets, and the two that take the
# producer record what they were given.
STAGE_SEAMS = {
    "_RTHP-C-FOLLOWS?": ": _RTHP-C-FOLLOWS? ( -- flag ) SB-FOLLOWS @ ;",
    "_RTHP-C-COPY?": ": _RTHP-C-COPY? ( producer -- flag ) SB-COPY-ASKED ! SB-COPY @ ;",
    "_RTHP-C-SH-KEEP": ": _RTHP-C-SH-KEEP ( flag -- ) DROP ;",
    "_RTHP-TARGET-CANDIDATE?":
        ": _RTHP-TARGET-CANDIDATE? ( producer -- flag ) SB-TARGET-ASKED ! SB-TARGET @ ;",
    "_RTHP-DELTA-CANDIDATE?": ": _RTHP-DELTA-CANDIDATE? ( producer -- flag ) DROP 0 ;",
    "_RTHP-D-SH-COMPARE": ": _RTHP-D-SH-COMPARE ( flag -- ) DROP ;",
    "FSHD-HELD": ": FSHD-HELD ( held? item stage -- ) 2DROP DROP ;",
}
STAGE_CELLS = ("SB-FOLLOWS", "SB-COPY", "SB-TARGET", "SB-COPY-ASKED", "SB-TARGET-ASKED")


class StageBankHarness:
    def __init__(self, backend):
        self.runtime = MegaForthRuntime(execution_backend=backend)
        self.definitions = _definitions(PRODUCER.read_text())
        screen = (ROOT / "akashic/tui/screen.f").read_text()
        for match in re.finditer(r"(?m)^\s*(\d+)\s+CONSTANT\s+(\S+)", screen):
            self.definitions[match[2]] = match[0]
        self.definitions["_RTHP-DIAG-C-WHY"] = "CREATE _RTHP-DIAG-C-WHY 16 CELLS ALLOT"
        for name in STAGE_CELLS:
            self.definitions[name] = f"VARIABLE {name}"
        self.definitions.update(STAGE_SEAMS)
        chunks, seen = [], set()

        def include(name):
            if name in seen:
                return
            seen.add(name)
            declaration = self.definitions[name]
            code = re.sub(r"\\[^\n]*|\([^)]*\)", "", declaration)
            for token in code.split():
                if token != name and token in self.definitions:
                    include(token)
            chunks.append(declaration)

        for name in (*STAGE_CELLS, "_RTHP-STAGE-BANK"):
            include(name)
        self.runtime.evaluate("\n".join(chunks).encode(), step_budget=3_000_000)
        word = self.runtime.define_created(
            "SB-PRODUCER", initial_body=bytes(self.constant("RTHP-SIZE") + 7))
        self.producer = (word.body_address + 7) & -8

    def constant(self, name):
        return int(self.definitions[name].split()[0], 0)

    def offset(self, name):
        match = re.search(r"\([^)]*\)\s*(?:(\d+)\s+\+)?\s*;", self.definitions[name])
        assert match, name
        return int(match[1] or 0)

    def variable(self, name, value=None):
        address = self.runtime.dictionary.find(name.encode()).body_address
        if value is None:
            return self.runtime.memory.read64(address)
        self.runtime.memory.write64(address, value & MASK64)

    def stage(self):
        """The cells _RTHP-STAGE-BANK leaves for the producer."""
        stack = self.runtime.main_context.data
        assert stack.snapshot() == ()
        stack.push(self.producer)
        self.runtime.execute("_RTHP-STAGE-BANK", step_budget=3_000_000)
        result = stack.snapshot()
        while stack.depth():
            stack.pop()
        assert self.runtime.main_context.returns.snapshot() == ()
        return result


@pytest.fixture(params=("python", "native"))
def stage(request):
    return StageBankHarness(request.param)


# Each route: whether the copy may be tried, the shadow check, the copy's
# and the target pack's answers, whether the shadow kept its copy, whether
# a bank is pending, and the stage's result.
ROUTES = {
    "full": (0, 0, 0, -1, 0, 0, ("SCB-S-OK", "_RTHP-STAGE-FULL")),
    "no-target": (0, 0, 0, 0, 0, 0, ("SCB-S-INVALID", "_RTHP-STAGE-NONE")),
    "copied": (-1, 0, -1, 0, 0, 0, ("SCB-S-OK", "_RTHP-STAGE-COPIED")),
    "copy-refused": (-1, 0, 0, -1, 0, 0, ("SCB-S-OK", "_RTHP-STAGE-FULL")),
    "shadow-pending": (-1, -1, -1, -1, 0, 1, ("SCB-S-OK", "_RTHP-STAGE-COPIED")),
    "shadow-compared": (-1, -1, -1, -1, -1, 1, ("SCB-S-OK", "_RTHP-STAGE-COPIED")),
    "shadow-nothing": (-1, -1, -1, -1, -1, 0, ("SCB-S-INVALID", "_RTHP-STAGE-NONE")),
    "shadow-refused": (-1, -1, 0, 0, 0, 0, ("SCB-S-INVALID", "_RTHP-STAGE-NONE")),
}


@pytest.mark.parametrize("route", ROUTES)
def test_staging_the_bank_takes_the_producer_and_leaves_two_results(stage, route):
    h = stage
    follows, shadow, copy, target, kept, pending, expected = ROUTES[route]
    for name, value in (("SB-FOLLOWS", follows), ("FSHD-ON", shadow),
                        ("SB-COPY", copy), ("SB-TARGET", target),
                        ("_RTHP-C-SH-KEPT", kept)):
        h.variable(name, value)
    h.runtime.memory.write64(h.producer + h.offset("_RTHP.TARGET-PENDING"), pending)
    status, route_name = expected
    results = []
    for _ in range(3):
        h.variable("SB-COPY-ASKED", 0)
        h.variable("SB-TARGET-ASKED", 0)
        results.append(h.stage())
        # Every route asks its callees about the producer it was given.
        asked = {h.variable("SB-COPY-ASKED"), h.variable("SB-TARGET-ASKED")} - {0}
        assert asked <= {h.producer}
    assert results == [(h.constant(status), h.constant(route_name))] * 3
