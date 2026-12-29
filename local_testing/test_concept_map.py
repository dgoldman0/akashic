# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Tests for Study concept map, link suggestions, & capture-propose script.

Verifies:
  1. Zero findings, zero mismatches, and 100% inference under Akashic's
     language checker on akashic/knowledge/concept-map.f and
     akashic/scripts/study-concepts.f, plus strict decision-32 bar
     (module_problems == []) on scripts/study-concepts.f.
  2. knowledge/concept-map.f:
     - Caller-bounded CMAP-MEASURE / CMAP-INIT lifecycle.
     - Concept CRUD, provenance storage, and deterministic 64-byte text
       vectorization (CMAP-VECTORIZE-TEXT).
     - Link graph CRUD, duplicate/self-loop prevention, degree, shared
       neighbors, and 2-hop reachability.
     - CMAP-SUGGEST-LINKS using registered SSEARCH-KERNEL-SIMILAR +
       SSEARCH-RANK on an astronomy concept graph (Mars, Phobos, Deimos,
       Jupiter, Europa, Saturn, Titan) verifying related moons/planets rank
       strictly above unrelated concepts and linked neighbors are excluded.
     - On-machine preference learning via CMAP-FEEDBACK
       (SSEARCH-LEARN-MARGIN-STEP) flipping link rank deterministically and
       CMAP-RESET-WEIGHTS restoring shipped weights.
     - Optional LM-1 managed-data handle acquisition inside short
       CHIPLET-OBJ-OPEN/CLOSE windows and clean CMAP-CLOSE release of both
       the registered scorer and all managed handles.
  3. scripts/study-concepts.f (Part 5f Slice 7):
     - PSCRIPT-FIND registration for org.akashic.script.study-concepts v1.
     - Step-function transitions: added/captured triggers ask for
       library.document.read; read results extract Markdown heading / title,
       deterministic slug key, summary, and exact provenance revision into
       a runner-compliant completion payload without mutating corpus;
       non-addition triggers, empty captures, and refused reads exit cleanly.
"""

from __future__ import annotations

import json
import re

import pytest

from akashic_path import AKASHIC_ROOT  # noqa: E402
from native_forth import NativeForth, _evaluate_program  # noqa: E402
from toolchain.language.measure import _module_run, module_problems  # noqa: E402
from toolchain.language.vocabulary import megapad_root  # noqa: E402

MEGAPAD_ROOT = megapad_root(AKASHIC_ROOT)

CMAP_PRELUDE = (
    "524288 ALLOCATE THROW CONSTANT _CMT-ARENA",
    "VARIABLE _CMT-PTR",
    ": _CMT-RESET  ( -- ) _CMT-ARENA _CMT-PTR ! ;",
    ": _CMT-ALLOC  ( u -- addr ) _CMT-PTR @ 63 + -64 AND DUP ROT + 63 + -64 AND _CMT-PTR ! ;",
    "_CMT-RESET",
)

CMAP_SUITE = NativeForth(("knowledge/concept-map.f",), prelude=CMAP_PRELUDE)

SCRIPT_SUITE = NativeForth(
    ("scripts/study-concepts.f", "interop/codecs/json-value.f"),
    prelude=(
        "CREATE T-IN CV-SIZE ALLOT  T-IN CV-INIT",
        "CREATE T-BUF 4096 ALLOT",
        "CREATE T-JSON 4096 ALLOT",
        ": T-SHOW  ( output -- ) T-BUF 4096 IVJSON-TYPED-ENCODE THROW T-BUF SWAP TYPE CR ;",
        ": T-READ  ( u -- ) T-IN CV-FREE T-JSON SWAP T-IN IVJSON-TYPED-DECODE THROW ;",
    ),
)


@pytest.fixture(scope="module")
def cmap_forth():
    return CMAP_SUITE.shared()


@pytest.fixture(scope="module")
def script_forth():
    return SCRIPT_SUITE.shared()


def _run_ints(machine, lines: list[str], steps: int = 300_000_000) -> list[int]:
    raw = machine.run(lines, steps)
    text = "".join(chr(b) if 0x20 <= b < 0x7F or b == 10 else "" for b in raw)
    assert "??" not in text and "ABORT" not in text and "not found" not in text.lower(), (
        f"Forth execution failed:\n{text[-2000:]}"
    )
    return [int(tok) for tok in text.split() if re.fullmatch(r"-?\d+", tok)]


def _run_lines(machine, lines: list[str], steps: int = 300_000_000) -> list[str]:
    raw = machine.run(lines, steps).decode("latin-1")
    assert "??" not in raw and "ABORT" not in raw, raw[-2000:]
    return [line.strip() for line in raw.replace("\r", "").split("\n") if line.strip()]


# ---------------------------------------------------------------------------
# 1. Language checker hygiene (normal + strict bar for study-concepts.f)
# ---------------------------------------------------------------------------


@pytest.mark.parametrize(
    "module",
    ["akashic/knowledge/concept-map.f", "akashic/scripts/study-concepts.f"],
)
def test_language_checker_zero_findings(module: str):
    checker, missing, undef = _module_run(AKASHIC_ROOT, MEGAPAD_ROOT, module, strict=False)
    assert missing == []
    assert undef == {}
    records = [r for r in checker.records if r.word.module == module]
    assert len(records) > 0
    failed = [(r.word.name, r.failure) for r in records if r.status != "inferred"]
    mismatches = [
        (r.word.name, r.comparison)
        for r in records
        if r.comparison not in ("match", "match with pass-through")
    ]
    findings = [f for f in checker.findings if f.module == module]
    assert failed == []
    assert mismatches == []
    assert findings == []


def test_study_concepts_script_meets_strict_decision32_bar():
    problems = module_problems(
        AKASHIC_ROOT / "akashic",
        MEGAPAD_ROOT,
        "scripts/study-concepts.f",
        {"SCRIPT-STUDY-CONCEPTS-STEP": "input -- output status"},
    )
    assert problems == []


# ---------------------------------------------------------------------------
# 2. concept-map.f: vectorization, graph ops, astronomy suggestions, learning
# ---------------------------------------------------------------------------


def test_concept_map_vectorization_is_deterministic_and_semantic(cmap_forth):
    lines = [
        "_CMT-RESET",
        "64 _CMT-ALLOC VALUE _V1",
        "64 _CMT-ALLOC VALUE _V2",
        "64 _CMT-ALLOC VALUE _V3",
        "64 _CMT-ALLOC VALUE _V4",
        'S" Mars fourth rocky planet red desert surface moons Phobos Deimos" _V1 CMAP-VECTORIZE-TEXT',
        'S" MARS Fourth Rocky Planet Red Desert Surface Moons Phobos Deimos" _V2 CMAP-VECTORIZE-TEXT',
        'S" Phobos inner rocky moon orbiting Mars red planet" _V3 CMAP-VECTORIZE-TEXT',
        'S" Saturn distant icy gas giant ringed outer planet" _V4 CMAP-VECTORIZE-TEXT',
        "_V1 64 _V2 64 COMPARE .",
        # Compute signed 8-bit dot products (_V1._V3 vs _V1._V4)
        ": _DOT64  ( a b -- s ) 0 64 0 DO 2 PICK I + C@ _SS-SEXT8 2 PICK I + C@ _SS-SEXT8 * + LOOP NIP NIP ;",
        "_V1 _V3 _DOT64 .",
        "_V1 _V4 _DOT64 .",
    ]
    ints = _run_ints(cmap_forth, lines)
    eq, dot_mars_phobos, dot_mars_saturn = ints
    assert eq == 0, "Case-insensitive vectorization must be identical"
    assert dot_mars_phobos > dot_mars_saturn > 0 or dot_mars_phobos > dot_mars_saturn, (
        f"Expected Mars-Phobos ({dot_mars_phobos}) > Mars-Saturn ({dot_mars_saturn})"
    )
    assert dot_mars_phobos > 20


def test_concept_map_astronomy_graph_and_scored_suggestions(cmap_forth):
    """Build an astronomy concept map (Mars, Phobos, Deimos, Jupiter, Europa,
    Saturn, Titan), link Mars-Deimos and Jupiter-Europa and Saturn-Titan,
    and verify CMAP-SUGGEST-LINKS ranks Phobos #1 for Mars (and Titan #1 for
    Saturn when unlinked) using registered SSEARCH-KERNEL-SIMILAR + SSEARCH-RANK."""
    lines = [
        "_CMT-RESET  CHIPLET-SCORER-RESET",
        "16 32 CMAP-MEASURE VALUE _CM-SZ",
        "_CM-SZ _CMT-ALLOC VALUE _CM-BUF",
        "64 _CMT-ALLOC VALUE _CM-OIDS",
        "64 _CMT-ALLOC VALUE _CM-OSCR",
        "0 VALUE _CM",
        # Invalid owner rejected; capacity too small rejected
        "_CM-BUF _CM-SZ 16 32 0 1 CMAP-INIT . .",
        "_CM-BUF 64 16 32 90 1 CMAP-INIT . .",
        # Valid init registers SSEARCH-KERNEL-SIMILAR under owner (90, 1)
        "_CM-BUF _CM-SZ 16 32 90 1 CMAP-INIT . TO _CM",
        "_CM CMAP-VALID? .",
        "CHIPLET-SCORER-COUNT@ .",
        "_CM CMAP-SIM-KID@ 0> .",
        # Add 7 astronomy concepts (IDs 1..7)
        'S" Mars"    S" doc://study/mars"    3 S" Mars rocky red planet with moons Phobos and Deimos"        _CM CMAP-CONCEPT-ADD . VALUE _ID-MARS',
        'S" Phobos"  S" doc://study/mars"    3 S" Phobos inner rocky moon orbiting Mars near Deimos"         _CM CMAP-CONCEPT-ADD . VALUE _ID-PHOBOS',
        'S" Deimos"  S" doc://study/mars"    3 S" Deimos small outer rocky moon orbiting Mars near Phobos"   _CM CMAP-CONCEPT-ADD . VALUE _ID-DEIMOS',
        'S" Jupiter" S" doc://study/jupiter" 5 S" Jupiter massive gas giant storms and Galilean moon Europa" _CM CMAP-CONCEPT-ADD . VALUE _ID-JUP',
        'S" Europa"  S" doc://study/jupiter" 5 S" Europa icy Galilean moon orbiting Jupiter subsurface ocean" _CM CMAP-CONCEPT-ADD . VALUE _ID-EUROPA',
        'S" Saturn"  S" doc://study/saturn"  7 S" Saturn bright rings gas giant orbited by hazy moon Titan"  _CM CMAP-CONCEPT-ADD . VALUE _ID-SATURN',
        'S" Titan"   S" doc://study/saturn"  7 S" Titan dense atmosphere nitrogen moon orbiting ringed Saturn" _CM CMAP-CONCEPT-ADD . VALUE _ID-TITAN',
        "_CM CMAP-CONCEPT-COUNT .",
        "_ID-SATURN _CM CMAP-CONCEPT-REV@ .",
        # Add links: Mars--Deimos, Deimos--Phobos (making Phobos 2-hop from Mars!), Jupiter--Europa
        "_ID-MARS _ID-DEIMOS CMAP-REL-ORBITS 10 TRUE _CM CMAP-LINK-ADD .",
        "_ID-DEIMOS _ID-PHOBOS CMAP-REL-RELATED 8 TRUE _CM CMAP-LINK-ADD .",
        "_ID-JUP _ID-EUROPA CMAP-REL-ORBITS 10 TRUE _CM CMAP-LINK-ADD .",
        # Duplicate link (both directions) & self-loop rejected
        "_ID-DEIMOS _ID-MARS CMAP-REL-ORBITS 10 TRUE _CM CMAP-LINK-ADD .",
        "_ID-MARS _ID-MARS CMAP-REL-RELATED 5 TRUE _CM CMAP-LINK-ADD .",
        # Graph queries
        "_ID-MARS _ID-DEIMOS _CM CMAP-LINK-EXISTS? .",
        "_ID-DEIMOS _ID-MARS _CM CMAP-LINK-EXISTS? .",
        "_ID-MARS _ID-PHOBOS _CM CMAP-LINK-EXISTS? .",
        "_ID-DEIMOS _CM CMAP-DEGREE .",
        "_ID-MARS _ID-PHOBOS _CM CMAP-SHARED-NEIGHBORS .",
        "_ID-MARS _ID-PHOBOS _CM CMAP-DISTANCE-2? .",
        "_ID-MARS _ID-SATURN _CM CMAP-DISTANCE-2? .",
        # Suggest top-4 links for Mars (Deimos excluded since already linked; Phobos MUST be #1!)
        "_ID-MARS _CM-OIDS _CM-OSCR 4 _CM CMAP-SUGGEST-LINKS . .",
        "_CM-OIDS 0 8 * + @ . _CM-OIDS 1 8 * + @ . _CM-OIDS 2 8 * + @ . _CM-OIDS 3 8 * + @ .",
        "_CM-OSCR 0 8 * + @ . _CM-OSCR 1 8 * + @ .",
        # Suggest top-3 links for Saturn (no links yet -> pure similarity + URI co-occurrence; Titan MUST be #1!)
        "_ID-SATURN _CM-OIDS _CM-OSCR 3 _CM CMAP-SUGGEST-LINKS . .",
        "_CM-OIDS 0 8 * + @ . _CM-OSCR 0 8 * + @ . _CM-OSCR 1 8 * + @ .",
        # Clean close unregisters scorer
        "_CM CMAP-CLOSE .",
        "_CM CMAP-VALID? .",
        "CHIPLET-SCORER-COUNT@ .",
    ]
    ints = _run_ints(cmap_forth, lines)
    # Init errors: owner(6), 0; capacity(2), 0
    assert ints[0:4] == [6, 0, 2, 0]
    # Valid init: status=0, valid=-1, scorer_count=1, sim_kid>0=-1
    assert ints[4:8] == [0, -1, 1, -1]
    # 7 concept adds OK, count=7, Saturn rev=7
    assert ints[8:17] == [0, 0, 0, 0, 0, 0, 0, 7, 7]
    # 3 links OK, dup=5, self=1
    assert ints[17:22] == [0, 0, 0, 5, 1]
    # Graph queries: Mars-Deimos=-1, Deimos-Mars=-1, Mars-Phobos=0, deg(Deimos)=2,
    # shared(Mars,Phobos)=1, dist2(Mars,Phobos)=-1, dist2(Mars,Saturn)=0
    assert ints[22:29] == [-1, -1, 0, 2, 1, -1, 0]
    # Mars suggestions: status=0, found=4; top ID == 2 (Phobos), Deimos (3) excluded
    assert ints[29:31] == [0, 4]
    mars_top_ids = ints[31:35]
    mars_s0, mars_s1 = ints[35:37]
    assert mars_top_ids[0] == 2, f"Expected Phobos (2) #1 for Mars, got {mars_top_ids}"
    assert 3 not in mars_top_ids, "Already-linked Deimos (3) must not be suggested"
    assert mars_s0 > mars_s1
    # Saturn suggestions: status=0, found=3; top ID == 7 (Titan)
    assert ints[37:39] == [0, 3]
    saturn_top_id, saturn_s0, saturn_s1 = ints[39:42]
    assert saturn_top_id == 7, f"Expected Titan (7) #1 for Saturn, got {saturn_top_id}"
    assert saturn_s0 > saturn_s1
    # Clean close: status=0, valid=0, scorer_count=0
    assert ints[42:45] == [0, 0, 0]


def test_concept_map_preference_learning_flips_rank_and_reset_restores(cmap_forth):
    """Construct a case where candidate B (high text similarity, different URI)
    initially beats candidate A (lower text similarity, same source URI), then
    apply CMAP-FEEDBACK preferring A over B, verifying A flips to #1 and
    CMAP-RESET-WEIGHTS restores the shipped weights and original order."""
    lines = [
        "_CMT-RESET  CHIPLET-SCORER-RESET",
        "8 16 CMAP-MEASURE VALUE _LF-SZ",
        "_LF-SZ _CMT-ALLOC VALUE _LF-BUF",
        "32 _CMT-ALLOC VALUE _LF-OIDS",
        "32 _CMT-ALLOC VALUE _LF-OSCR",
        "0 VALUE _LF",
        "_LF-BUF _LF-SZ 8 16 91 1 CMAP-INIT THROW TO _LF",
        # Concept 1 (target): "aurora magnetosphere solar wind plasma field"
        'S" Aurora" S" doc://study/solar" 1 S" aurora magnetosphere solar wind plasma field ions corona" _LF CMAP-CONCEPT-ADD THROW VALUE _C1',
        # Concept 2 (A - same URI, low word overlap -> f_cooccur=32, f_sim~0)
        'S" Magnetometer" S" doc://study/solar" 1 S" instrument coil compass needle calibration copper wire" _LF CMAP-CONCEPT-ADD THROW VALUE _C2',
        # Concept 3 (B - different URI, very high word overlap -> f_sim high, f_cooccur=0)
        'S" Solar Wind" S" doc://study/other" 2 S" aurora magnetosphere solar wind plasma field ions corona" _LF CMAP-CONCEPT-ADD THROW VALUE _C3',
        # Initial shipped weights: [20, 14, 10, 12]
        "0 _LF CMAP-WEIGHT@ . 1 _LF CMAP-WEIGHT@ . 2 _LF CMAP-WEIGHT@ . 3 _LF CMAP-WEIGHT@ .",
        # Before learning: _C3 (Solar Wind) outranks _C2 (Magnetometer)
        "_C1 _LF-OIDS _LF-OSCR 2 _LF CMAP-SUGGEST-LINKS THROW DROP",
        "_LF-OIDS @ . _LF-OIDS 8 + @ . _LF-OSCR @ . _LF-OSCR 8 + @ .",
        # Train preference: user accepts _C2 over _C3 for _C1
        "_C1 _C2 _C3 _LF CMAP-FEEDBACK . .",
        # After learning: _C2 now outranks _C3!
        "_C1 _LF-OIDS _LF-OSCR 2 _LF CMAP-SUGGEST-LINKS THROW DROP",
        "_LF-OIDS @ . _LF-OIDS 8 + @ . _LF-OSCR @ . _LF-OSCR 8 + @ .",
        # Reset weights restores [20, 14, 10, 12] and restores _C3 above _C2!
        "_LF CMAP-RESET-WEIGHTS .",
        "0 _LF CMAP-WEIGHT@ . 1 _LF CMAP-WEIGHT@ . 2 _LF CMAP-WEIGHT@ . 3 _LF CMAP-WEIGHT@ .",
        "_C1 _LF-OIDS _LF-OSCR 2 _LF CMAP-SUGGEST-LINKS THROW DROP",
        "_LF-OIDS @ . _LF-OIDS 8 + @ .",
        "_LF CMAP-CLOSE THROW",
    ]
    ints = _run_ints(cmap_forth, lines)
    assert ints[0:4] == [20, 14, 10, 12]
    before_id0, before_id1, before_s0, before_s1 = ints[4:8]
    assert (before_id0, before_id1) == (3, 2)
    assert before_s0 > before_s1
    fb_status, fb_updated = ints[8:10]
    assert fb_status == 0 and fb_updated == -1
    after_id0, after_id1, after_s0, after_s1 = ints[10:14]
    assert (after_id0, after_id1) == (2, 3), f"Expected flip to (2, 3), got {(after_id0, after_id1)}"
    assert after_s0 > after_s1
    assert ints[14] == 0  # CMAP-RESET-WEIGHTS OK
    assert ints[15:19] == [20, 14, 10, 12]
    assert ints[19:21] == [3, 2]  # Original ranking restored


def test_concept_map_managed_data_handles_lifecycle():
    """Verify optional LM-1 managed-data handles are acquired inside short
    CHIPLET-OBJ-OPEN/CLOSE windows when CHIPLET-MANAGED? is true, and dropped
    cleanly inside CMAP-CLOSE."""
    fresh = CMAP_SUITE.machine()
    lines = [
        "VARIABLE _MO-WIN  0 _MO-WIN !",
        "VARIABLE _MO-NEXT 100 _MO-NEXT !",
        "VARIABLE _MO-DROPS 0 _MO-DROPS !",
        "VARIABLE _MO-BAD-WIN 0 _MO-BAD-WIN !",
        ": OBJ-READY?  ( -- flag ) TRUE ;",
        ": OBJ-OPEN    ( -- ior ) 1 _MO-WIN +! 0 ;",
        ": OBJ-CLOSE   ( -- ) -1 _MO-WIN +! ;",
        ": OBJ-HANDLE  ( t id gen -- h ior ) DROP 2DROP _MO-WIN @ 0= IF 1 _MO-BAD-WIN +! THEN _MO-NEXT @ DUP 1+ _MO-NEXT ! 0 ;",
        ": OBJ-DROP    ( h -- ior ) DROP _MO-WIN @ 0= IF 1 _MO-BAD-WIN +! THEN 1 _MO-DROPS +! 0 ;",
        "CHIPLET-BIND!",
        "_CMT-RESET  CHIPLET-SCORER-RESET",
        "8 8 CMAP-MEASURE VALUE _MH-SZ",
        "_MH-SZ _CMT-ALLOC VALUE _MH-BUF",
        "0 VALUE _MH",
        "_MH-BUF _MH-SZ 8 8 92 1 CMAP-INIT THROW TO _MH",
        'S" Mars"   S" doc://m" 1 S" Mars red planet" _MH CMAP-CONCEPT-ADD THROW VALUE _M1',
        'S" Phobos" S" doc://m" 1 S" Phobos moon"     _MH CMAP-CONCEPT-ADD THROW VALUE _M2',
        "_M1 _MH CMAP-CONCEPT-HANDLE@ .",
        "_M2 _MH CMAP-CONCEPT-HANDLE@ .",
        "_MO-WIN @ .",
        "_MH CMAP-CLOSE THROW",
        "_MO-WIN @ . _MO-DROPS @ . _MO-BAD-WIN @ .",
        "CHIPLET-SCORER-COUNT@ .",
    ]
    raw = _evaluate_program(fresh, lines, 200_000_000)
    text = "".join(chr(b) if 0x20 <= b < 0x7F or b == 10 else "" for b in raw)
    assert "??" not in text and "ABORT" not in text, text[-1500:]
    ints = [int(tok) for tok in text.split() if re.fullmatch(r"-?\d+", tok)]
    assert ints == [
        100, 101,   # distinct handles acquired for concepts 1 and 2
        0,          # window cleanly closed after add
        0, 2, 0,    # window closed, 2 handles dropped, 0 calls outside open window
        0,          # scorer cleanly unregistered
    ]


# ---------------------------------------------------------------------------
# 3. scripts/study-concepts.f (Part 5f Slice 7)
# ---------------------------------------------------------------------------


def _s(text: str):
    return ["string", text]


def _i(num: int):
    return ["int", num]


def _r(text: str):
    return ["resource", text]


def _m(**entries):
    return ["map", entries]


NULL = ["null", None]
DOC_REF = "rref://org.akashic.library/study-capture-1"
CORPUS_REF = "rref://org.akashic.library/corpus"
DIGEST = "cd" * 32


def _step_study(forth, step_input) -> tuple[int, object]:
    data = json.dumps(step_input).encode("utf-8")
    addr = int(_run_lines(forth, ["T-JSON . CR"])[0])
    forth.runtime.memory.write_bytes(addr, data)
    row = _run_lines(forth, [f"{len(data)} T-READ T-IN SCRIPT-STUDY-CONCEPTS-STEP . T-SHOW"])[0]
    status, answer = row.split(" ", 1)
    return int(status), json.loads(answer)


def _study_input(state=NULL, result=NULL, kind="added", change=True, rev=7):
    trigger: dict[str, object] = {"kind": _s(kind)}
    if change:
        trigger["change"] = _m(
            kind=_s(kind),
            at=_i(3),
            resource=_r(DOC_REF),
            domain_revision=_i(rev),
        )
    return _m(trigger=["map", trigger], state=state, result=result, left=_m())


def _study_read_result(title: str, content: str, rev: int = 7):
    return _m(
        ok=["bool", True],
        value=_m(
            collection=_r(CORPUS_REF),
            collection_domain_revision=_i(3),
            request_digest=_s(DIGEST),
            resource=_r(DOC_REF),
            domain_revision=_i(rev),
            title=_s(title),
            media_type=_s("text/markdown"),
            content_bytes=_i(len(content.encode("utf-8"))),
            content_digest=_s(DIGEST),
            content=_s(content),
        ),
    )


def test_study_concepts_script_registration(script_forth):
    rows = _run_lines(script_forth, [
        'S" org.akashic.script.study-concepts" PSCRIPT-FIND',
        "' SCRIPT-STUDY-CONCEPTS-STEP = SWAP . . CR",
    ])
    version, exact_xt = (int(x) for x in rows[0].split())
    assert version == 1
    assert exact_xt == -1


def test_study_concepts_script_transitions_and_proposals(script_forth):
    allowed_keys = {"state", "call", "done", "note"}

    # Place 0: "added" and "captured" request library.document.read (row 1)
    for kind in ("added", "captured"):
        st, ans = _step_study(script_forth, _study_input(kind=kind, rev=7))
        assert st == 0
        assert ans[0] == "map" and set(ans[1].keys()) <= allowed_keys
        assert ans == _m(
            state=_m(place=_i(1)),
            call=_m(
                operation=_i(1),
                input=_m(resource=_r(DOC_REF), domain_revision=_i(7)),
            ),
        )

    # Non-addition triggers and run-now without change stop cleanly
    for inp in (
        _study_input(kind="removed"),
        _study_input(kind="updated"),
        _study_input(kind="run-now", change=False),
    ):
        st, ans = _step_study(script_forth, inp)
        assert (st, ans) == (0, _m(done=["bool", True], note=_s("Nothing to propose")))

    # Place 1: Markdown heading extracted with deterministic key, summary, and exact provenance
    md = "# Europa Subsurface Ocean\n\nTidal heating maintains a liquid ocean beneath Europa's icy crust.\n"
    st, ans = _step_study(
        script_forth,
        _study_input(state=_m(place=_i(1)), result=_study_read_result("Raw capture", md, rev=7)),
    )
    assert st == 0
    assert ans[0] == "map" and set(ans[1].keys()) <= allowed_keys
    assert "call" not in ans[1], "Read-only proposal script must never mutate corpus"
    assert ans == _m(
        done=["bool", True],
        note=_s("Propose concept: Europa Subsurface Ocean [europa-subsurface-ocean] (rev 7)"),
        state=_m(
            place=_i(2),
            title=_s("Europa Subsurface Ocean"),
            key=_s("europa-subsurface-ocean"),
            summary=_s("Tidal heating maintains a liquid ocean beneath Europa's icy crust."),
            resource=_r(DOC_REF),
            domain_revision=_i(7),
            content_digest=_s(DIGEST),
        ),
    )

    # Place 1: Non-heading capture falls back to document title
    plain = "Phobos orbits Mars closer than any other known planetary moon."
    st, ans = _step_study(
        script_forth,
        _study_input(state=_m(place=_i(1)), result=_study_read_result("Phobos Orbit!", plain, rev=12)),
    )
    assert st == 0
    assert ans[1]["done"] == ["bool", True]
    assert ans[1]["note"] == _s("Propose concept: Phobos Orbit! [phobos-orbit] (rev 12)")
    assert ans[1]["state"][1]["title"] == _s("Phobos Orbit!")
    assert ans[1]["state"][1]["key"] == _s("phobos-orbit")
    assert ans[1]["state"][1]["domain_revision"] == _i(12)

    # Place 1: Whitespace-only capture skipped cleanly
    st, ans = _step_study(
        script_forth,
        _study_input(state=_m(place=_i(1)), result=_study_read_result("Empty", "   \n\t\r\n  ", rev=9)),
    )
    assert (st, ans) == (0, _m(done=["bool", True], note=_s("Skipped empty capture")))

    # Place 1: Refused read stops cleanly
    refused = _m(ok=["bool", False], status=_s("denied"), error=_s("refused"))
    st, ans = _step_study(script_forth, _study_input(state=_m(place=_i(1)), result=refused))
    assert (st, ans) == (0, _m(done=["bool", True], note=_s("Could not read the capture")))
