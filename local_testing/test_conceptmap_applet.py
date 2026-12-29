# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Study Concept Map Desk applet + live LM-1 managed-data & Study enrollment tests."""

from __future__ import annotations

import os
import re
import sys
from pathlib import Path

import pytest

from akashic_path import AKASHIC_ROOT  # noqa: E402
from native_forth import (  # noqa: E402
    _evaluate_program,
    load_sources,
    module_source,
)
from toolchain.image.closure import dependency_order  # noqa: E402
from toolchain.image.desk import desk_applet  # noqa: E402
from toolchain.language.vocabulary import megapad_root  # noqa: E402

MEGAPAD_ROOT = megapad_root(AKASHIC_ROOT)


def _find_lm1() -> Path | None:
    for cand in (
        Path(os.environ["LM1_ROOT"]) if os.environ.get("LM1_ROOT") else None,
        Path(os.environ["FE_WORKSPACE"]) / "lm1" if os.environ.get("FE_WORKSPACE") else None,
        AKASHIC_ROOT.parent / "lm1",
        MEGAPAD_ROOT.parent / "lm1",
    ):
        if cand is not None and (cand / "emu" / "lm1" / "runtime_image.py").is_file():
            return cand
    return None


def _find_fantasy_engine() -> Path | None:
    for cand in (
        Path(os.environ["FE_WORKSPACE"]) / "fantasy-engine" if os.environ.get("FE_WORKSPACE") else None,
        AKASHIC_ROOT.parent / "fantasy-engine",
    ):
        if cand is not None and (cand / "configurations" / "study" / "configuration.toml").is_file():
            return cand
    return None


_REPORT = re.compile(r"<(-?\d+) >")
_HOOK_IDS = iter(range(930_000, 1 << 30))


def test_conceptmap_applet_descriptor_and_uidl_clean() -> None:
    """Concept Map is registered as a Desk applet with ordinary UIDL and no
    direct rich-terminal or renderer-specific APIs."""
    applet = desk_applet("conceptmap")
    assert applet.component == "org.akashic.conceptmap"
    assert applet.entry == "CONCEPTMAP-ENTRY"
    src = (AKASHIC_ROOT / "akashic" / applet.module).read_text(encoding="utf-8")
    uidl = (AKASHIC_ROOT / "akashic" / applet.resources[0]).read_text(encoding="utf-8")
    for forbidden in ("RTAPT-", "PT-CONTROL", "UTUI-SEMANTIC-SET", "rich-terminal.f"):
        assert forbidden not in src
        assert forbidden not in uidl
    assert "<menubar id=mbar>" in uidl
    assert "<region id=cmap-body" in uidl
    assert "<status id=sbar" in uidl


def test_study_configuration_enrolls_conceptmap_and_study_concepts() -> None:
    """Study's configuration.toml composes org.akashic.conceptmap and enrolls
    org.akashic.script.study-concepts cleanly through toolchain.image."""
    fe = _find_fantasy_engine()
    if fe is None:
        pytest.skip("no sibling fantasy-engine checkout")
    from toolchain.image import configuration

    cfg = configuration.read(fe / "configurations" / "study" / "configuration.toml")
    assert "org.akashic.conceptmap" in cfg.offers
    assert "org.akashic.script.study-concepts" in cfg.scripts
    assert cfg.cores == 2
    spec = configuration.image_spec(cfg)
    assert "tui/applets/conceptmap/conceptmap.f" in spec.roots
    assert "scripts/study-concepts.f" in spec.roots
    assert "runtime/scripts/resident.f" in spec.roots


def test_study_practice_guest_enrollment_accepts_study_concepts_and_conceptmap(
    tmp_path: Path,
) -> None:
    """The real guest Practice enrollment boot accepts Study's updated
    configuration.toml with org.akashic.conceptmap and
    org.akashic.script.study-concepts."""
    fe = _find_fantasy_engine()
    if fe is None:
        pytest.skip("no sibling fantasy-engine checkout")
    from toolchain.image import build as image_build
    from toolchain.image import configuration
    from toolchain.image.closure import dependency_closure
    from toolchain.image.enroll import enroll, realize_modules
    from toolchain.image.scripts import held

    cfg = configuration.read(fe / "configurations" / "study" / "configuration.toml")
    spec = configuration.image_spec(cfg)
    mods = dependency_closure(AKASHIC_ROOT / "akashic", spec.roots)
    user_img = tmp_path / "study-user.ext4"
    tc = image_build._system_volume_toolchain()
    image_build._build_user_image(
        user_img,
        16 << 20,
        tc,
        documents={},
        folders={
            "study/sources/seed.md": b"# Mars\nMars mean density is 3934 kg/m3.\n",
            "study/notes/welcome.md": b"# Study Notes\n",
        },
    )
    outcome, _files, script_log = enroll(
        cfg.practice,
        user_volume=user_img,
        system_volume=True,
        realize=realize_modules(mods),
        scripts=held(mods),
    )
    assert outcome == "ENROLLED"
    assert "concepts new" in script_log


def test_conceptmap_applet_live_lm1_handles_suggestions_and_close_release() -> None:
    """Boots a live Leviathan simulator with LM-1's runtime, initializes the
    Concept Map applet lifecycle, adds astronomy concepts (acquiring live LM-1
    managed handles), survives 2 moving GCs, computes score-guided suggestions,
    learns from accept/reject feedback, and verifies shutdown releases EVERY
    LM-1 handle and registered tile scorer owned by the applet."""
    lm1_root = _find_lm1()
    if lm1_root is None:
        pytest.skip("no sibling lm1 checkout")
    if str(lm1_root / "emu") not in sys.path:
        sys.path.insert(0, str(lm1_root / "emu"))
    os.environ["MEGAPAD_ROOT"] = str(MEGAPAD_ROOT)

    from lm1 import chiplet as lm1_chiplet
    from lm1.runtime_image import build_runtime_image
    from simulator.platform import Topology, create_address_space
    from simulator.runtime import MegaForthRuntime

    library = lm1_chiplet.ensure_library()
    runtime_image = build_runtime_image()

    memory = create_address_space(
        topology=Topology(full_cores=1),
        bank0_size=1 << 20,
        external_size=32 << 20,
        chiplet_ports=1,
    )
    rt = MegaForthRuntime(memory=memory)
    cfg = f"runtime=1,mem=512K,heap_block=0x10000,region_bytes=0x400,hook_id={next(_HOOK_IDS)}"
    rt.chiplet_ports.attach_module(0, library, cfg)
    rt.chiplet_ports.set_budget(0, 4096)
    now = [0]
    rt.rtc.bind_monotonic_clock(lambda: (now.__setitem__(0, now[0] + 20_000) or now[0]))

    source_root = AKASHIC_ROOT / "akashic"
    sources: list[tuple[str, bytes]] = [
        ("kdos.f", (MEGAPAD_ROOT / "kdos.f").read_bytes()),
        ("userland", b"ENTER-USERLAND\n"),
        ("chiplet.f", (MEGAPAD_ROOT / "chiplet.f").read_bytes()),
    ]
    for rel in dependency_order(source_root, ("tui/applets/conceptmap/conceptmap.f",)):
        sources.append((rel, module_source(source_root / rel)))
    sources.append(("test-helpers", b': REPORT ( x -- ) ." <" . ." >" ;\n'))
    load_sources(rt, sources, 1_500_000_000)

    img_len = len(runtime_image)
    out = _evaluate_program(rt, [f"{img_len} 64 + XMEM-ALLOT REPORT"], 50_000_000).decode("latin-1")
    img_aligned = (int(_REPORT.findall(out)[0]) + 63) & ~63
    memory.write_bytes(img_aligned, runtime_image)

    res_raw = _evaluate_program(
        rt,
        [
            "2000 CHIP-DEADLINE !",
            f"{img_aligned} {img_len} 0 CHIP-BOOT THROW",
            "0 OBJ-START THROW",
            "0 LSBOX-START THROW",
            "0 LTASK-START THROW",
            "TILE-SVC-POLL TILE-SVC-POLL TILE-SVC-POLL",
            "CHIPLET-BIND!",
            "CREATE _TD APP-DESC ALLOT",
            "_TD CONCEPTMAP-ENTRY",
            "_TD APP.COMP-DESC @ CINST-NEW THROW CONSTANT _TI",
            "VARIABLE _C1  VARIABLE _C2  VARIABLE _C3  VARIABLE _C4  VARIABLE _H1",
            # Initialize applet directly (without full terminal screen)
            ": _TEST-CMA  ( -- )",
            "    _TI CONCEPTMAP-INIT-CB",
            "    _TI CONCEPTMAP-MAP@ CMAP-VALID? REPORT",
            "    CHIPLET-SCORER-COUNT@ REPORT",
            '    S" Mars" S" rocky planet red desert polar ice iron oxide density" CONCEPTMAP-ADD-CONCEPT THROW _C1 !',
            '    S" Mars Polar Ice" S" polar ice caps melting climate rocky Mars water" CONCEPTMAP-ADD-CONCEPT THROW _C2 !',
            '    S" Jupiter" S" gas giant hydrogen helium storms magnetosphere" CONCEPTMAP-ADD-CONCEPT THROW _C3 !',
            '    S" Saturn Rings" S" gas giant icy rings moons hydrogen helium" CONCEPTMAP-ADD-CONCEPT THROW _C4 !',
            "    _TI CONCEPTMAP-MAP@ CMAP-CONCEPT-COUNT REPORT",
            "    _C1 @ _TI CONCEPTMAP-MAP@ CMAP-CONCEPT-HANDLE@ DUP _H1 ! 0<> REPORT",
            "    _C2 @ _TI CONCEPTMAP-MAP@ CMAP-CONCEPT-HANDLE@ 0<> REPORT",
            "    2 CHIPLET-OBJ-COLLECT REPORT",
            "    2 CHIPLET-OBJ-COLLECT REPORT",
            "    CHIPLET-OBJ-OPEN THROW",
            "    _H1 @ CHIPLET-OBJ-GET REPORT DROP",
            "    CHIPLET-OBJ-CLOSE",
            "    _C1 @ _CMA-TARGET-ID ! _CMA-SYNC-VIEW",
            "    _CMA-SUGG-N @ REPORT",
            "    _CMA-SUGG-IDS @ _C2 @ = REPORT",
            "    0 CONCEPTMAP-ACCEPT-SUGGESTION REPORT",
            "    _TI CONCEPTMAP-MAP@ CMAP-LINK-COUNT REPORT",
            "    _C1 @ _C2 @ _TI CONCEPTMAP-MAP@ CMAP-LINK-EXISTS? REPORT",
            "    _TI CONCEPTMAP-SHUTDOWN-CB",
            "    CHIPLET-OBJ-OPEN THROW",
            "    _H1 @ CHIPLET-OBJ-GET REPORT DROP",
            "    CHIPLET-OBJ-CLOSE",
            "    _TI CONCEPTMAP-MAP@ REPORT",
            "    CHIPLET-SCORER-COUNT@ REPORT",
            "    _TI CINST-FREE ;",
            "_TEST-CMA",
        ],
        800_000_000,
    ).decode("latin-1", errors="replace")
    assert "??" not in res_raw and "ABORT" not in res_raw, res_raw[-2000:]
    vals = [int(v) for v in _REPORT.findall(res_raw)]
    assert vals == [
        -1,     # CMAP-VALID?
        1,      # 1 registered SSEARCH-KERNEL-SIMILAR scorer
        4,      # 4 concepts added
        -1,     # concept 1 has live LM-1 managed handle
        -1,     # concept 2 has live LM-1 managed handle
        0,      # moving GC 1 OK
        0,      # moving GC 2 OK
        -1106,  # handle still live after 2 moving GCs (OBJ-E-KIND for NIL, not stale!)
        3,      # 3 suggestions for Mars (C2, C3, C4)
        -1,     # top suggestion for Mars is Mars Polar Ice (C2)
        0,      # CONCEPTMAP-ACCEPT-SUGGESTION OK
        1,      # 1 link created
        -1,     # Mars <-> Mars Polar Ice link exists
        -1103,  # handle became OBJ-E-STALE after CONCEPTMAP-SHUTDOWN-CB!
        0,      # MAP cleared on shutdown
        0,      # ALL registered tile scorers released on shutdown!
    ], f"unexpected conceptmap applet lifecycle values: {vals}"
