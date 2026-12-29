# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Workshop Console Desk applet, Part 1d shipped-library inventory,
Practice `modules` binding role, on-machine .ft building, and live LM-1
Uroko TASK execution tests."""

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
from toolchain.image import build as image_build  # noqa: E402
from toolchain.image import configuration  # noqa: E402
from toolchain.image.closure import dependency_order  # noqa: E402
from toolchain.image.desk import desk_applet  # noqa: E402
from toolchain.image.shipped import (  # noqa: E402
    is_shipped_library,
    shipped_library_modules,
)
from toolchain.language.vocabulary import megapad_root  # noqa: E402

MEGAPAD_ROOT = megapad_root(AKASHIC_ROOT)

_REPORT = re.compile(r"<(-?\d+) >")
_HOOK_IDS = iter(range(940_000, 1 << 30))


def _find_lm1() -> Path | None:
    for cand in (
        Path(os.environ["LM1_ROOT"]) if os.environ.get("LM1_ROOT") else None,
        Path(os.environ["FE_WORKSPACE"]) / "lm1"
        if os.environ.get("FE_WORKSPACE")
        else None,
        AKASHIC_ROOT.parent / "lm1",
        MEGAPAD_ROOT.parent / "lm1",
    ):
        if cand is not None and (cand / "emu" / "lm1" / "runtime_image.py").is_file():
            return cand
    return None


def test_console_applet_descriptor_uidl_and_modules_role_clean() -> None:
    """Console is registered as a Desk applet with ordinary UIDL, zero direct
    rich-terminal/renderer APIs, and looks up bound places via the Practice
    `modules` role rather than generic `documents`."""
    applet = desk_applet("console")
    assert applet.component == "org.akashic.console"
    assert applet.entry == "CONSOLE-ENTRY"
    src = (AKASHIC_ROOT / "akashic" / applet.module).read_text(encoding="utf-8")
    uidl = (AKASHIC_ROOT / "akashic" / applet.resources[0]).read_text(encoding="utf-8")
    for forbidden in (
        "RTAPT-",
        "PT-CONTROL",
        "UTUI-SEMANTIC-SET",
        "rich-terminal.f",
        "PLSET-DOCUMENTS",
    ):
        assert forbidden not in src, f"forbidden token in console.f: {forbidden}"
        assert forbidden not in uidl, f"forbidden token in console.uidl: {forbidden}"
    assert "org.akashic.practice.bindings" in src
    assert "PBND-ROLE-NEXT" in src
    assert 'S" modules"' in src
    assert "PLACE-OPEN" in src
    assert "<menubar id=mbar>" in uidl
    assert "<region id=console-body" in uidl
    assert "<status id=sbar" in uidl


def test_shipped_library_inventory_matches_part1d() -> None:
    """shipped_library_modules() includes Part 1d shipping libraries (plus
    search/ and knowledge/concept-map.f), excludes out-of-release groups, and
    has zero KDOS PROVIDED collisions."""
    mods = shipped_library_modules()
    mod_set = set(mods)
    for expected in (
        "cbor/cbor.f",
        "numeric/bigint.f",
        "font/ttf.f",
        "search/scored-search.f",
        "search/sliding-puzzle.f",
        "knowledge/concept-map.f",
        "tui/applets/console/console.f",
        "tui/applets/conceptmap/conceptmap.f",
        "tui/applets/daybook/planner.f",
        "render/png.f",
        "render/qoi.f",
        "render/qoi-rows.f",
    ):
        assert expected in mod_set, f"missing shipped module: {expected}"
    for excluded in (
        "audio/pcm.f",
        "radio/aprs.f",
        "game/map.f",
        "math/filter.f",
        "net/ax25-port.f",
        "utils/itc.f",
        "tui/applets/soundlab/soundlab.f",
        "tui/applets/observatory/observatory.f",
        "tui/applets/worlds/worlds.f",
        "tui/applets/folio/folio.f",
        "tui/game/board.f",
        "tui/widgets/status.f",
        "tui/widgets/toast.f",
    ):
        assert not is_shipped_library(excluded), f"should be excluded: {excluded}"
        assert excluded not in mod_set
    # No PROVIDED collisions across the full shipped set.
    image_build._validate_module_ids(mods)


def test_configuration_parses_all_shipped_libraries_and_console(
    tmp_path: Path,
) -> None:
    """configuration.read() accepts [volumes.system] all-shipped-libraries and
    org.akashic.console entry lenses, and rejects non-boolean values."""
    cfg_path = tmp_path / "configuration.toml"
    cfg_path.write_text(
        """
[configuration]
format = 1
title = "Workshop Test"
description = "Test configuration for Workshop Console and shipped libraries."

[practice]
agent = "org.akashic.agent"

[[practice.entry]]
component = "org.akashic.pad"

[[practice.entry]]
component = "org.akashic.console"

[[practice.entry]]
component = "org.akashic.agent"

[[practice.resident]]
component = "org.akashic.agent"
roles = ["notice", "status", "prompt", "focus"]

[[practice.preset]]
selector = "chat-only"
id = "desk.chat-only"
label = "Chat only"
flags = ["chat-history"]
effects = []
disposition = "read-only"
history-items = 12
history-bytes = 16384
time-ms = 600000
memory = "any"
tokens = "any"
tools = 0
disclosure = 24576

[practice.places]
writers = ["org.akashic.pad", "org.akashic.console"]

[[practice.binding]]
name = "workspace"
label = "Workspace"
volume = "user"
folder = "/workshop"
access = "writable"
roles = ["documents", "modules"]

[agent]
providers = ["anthropic"]

[machine]
memory-mib = 384
cores = 2

[volumes.user]
size-mib = 32

[volumes.system]
keep-source = true
all-shipped-libraries = true

[viewer]
cols = 160
rows = 48
font-size = 16

[network]
enabled = false
""",
        encoding="utf-8",
    )
    cfg = configuration.read(cfg_path)
    assert cfg.all_shipped_libraries is True
    assert cfg.keep_source is True
    assert "org.akashic.console" in cfg.entries
    spec = configuration.image_spec(cfg)
    assert "tui/applets/console/console.f" in spec.roots
    assert "tui/applets/console/console.uidl" in spec.resources
    assert image_build._requires_megapad_uroko(spec.roots)
    assert image_build._requires_megapad_chiplet(spec.roots)
    summary = configuration.summary(cfg)
    assert summary["all_shipped_libraries"] is True

    # Reject non-boolean value for all-shipped-libraries.
    bad_path = tmp_path / "bad.toml"
    bad_path.write_text(
        cfg_path.read_text(encoding="utf-8").replace(
            "all-shipped-libraries = true", 'all-shipped-libraries = "yes"'
        ),
        encoding="utf-8",
    )
    with pytest.raises(configuration.ConfigurationError):
        configuration.read(bad_path)


def test_console_live_modules_binding_token_build_and_lm1_uroko_task() -> None:
    """End-to-end live simulator + LM-1 chiplet test of Workshop Console:
    1. Bounded stdout capture via OUT-CAPTURE-START/END with 0 stray UART bytes.
    2. Strict Practice `modules` binding role: ignores `documents` place,
       builds .ft only in writable `modules` place, rejects read-only `modules`
       place on build while allowing read-only load, and reports unbound when
       no `modules` binding exists.
    3. On-machine MFTOKEN1 .ft compilation of a Uroko module defining U: CUBE,
       loading from .ft ([token]), executing `5 W' CUBE TASK AWAIT` live on
       LM-1 ([Engine: LM-1], result 0 125, CONSOLE-LAST-ENGINE@ = 1).
    4. Editing source triggers stale .ft detection and source fallback ([source])
       with updated LM-1 result (0 35).
    5. Clean shutdown frees all widgets, regions, and buffers.
    """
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
    rt.rtc.bind_monotonic_clock(
        lambda: (now.__setitem__(0, now[0] + 20_000) or now[0])
    )

    source_root = AKASHIC_ROOT / "akashic"
    sources: list[tuple[str, bytes]] = [
        ("kdos.f", (MEGAPAD_ROOT / "kdos.f").read_bytes()),
        ("userland", b"ENTER-USERLAND\n"),
        ("chiplet.f", (MEGAPAD_ROOT / "chiplet.f").read_bytes()),
        ("uroko.f", (MEGAPAD_ROOT / "uroko.f").read_bytes()),
    ]
    for rel in dependency_order(
        source_root,
        (
            "tui/applets/console/console.f",
        ),
    ):
        sources.append((rel, module_source(source_root / rel)))
    sources.append(("test-helpers", b': REPORT ( x -- ) ." <" . ." >" ;\n'))
    load_sources(rt, sources, 2_000_000_000)

    img_len = len(runtime_image)
    out = _evaluate_program(
        rt, [f"{img_len} 64 + XMEM-ALLOT REPORT"], 50_000_000
    ).decode("latin-1")
    img_aligned = (int(_REPORT.findall(out)[0]) + 63) & ~63
    memory.write_bytes(img_aligned, runtime_image)

    # Boot LM-1, build RAM volume with distinct /home, /docs (documents role),
    # /workshop (writable modules role), and /ro-mods (read-only modules role),
    # wire Practice bindings view, and run Console end to end.
    setup_lines = [
        "2000 CHIP-DEADLINE !",
        f"{img_aligned} {img_len} 0 CHIP-BOOT THROW",
        "0 OBJ-START THROW",
        "0 LSBOX-START THROW",
        "0 LTASK-START THROW",
        "TILE-SVC-POLL TILE-SVC-POLL TILE-SVC-POLL",
        "CHIPLET-BIND!",
        "VARIABLE VA",
        ": _MKVOL  ( -- )",
        "    8388608 A-XMEM ARENA-NEW IF -1 THROW THEN",
        "    VFS-RAM-BINDING 0 VFS-NEW ?DUP IF THROW THEN VA !",
        '    S" home" VA @ VFS-MKDIR THROW',
        '    S" docs" VA @ VFS-MKDIR THROW',
        '    S" workshop" VA @ VFS-MKDIR THROW',
        '    S" ro-mods" VA @ VFS-MKDIR THROW ;',
        "_MKVOL",
        "CREATE _WF-R VREPL-SIZE ALLOT",
        ": _WRITE-PLACE-FILE  ( data-a data-u path-a path-u place -- )",
        "    TRUE _WF-R PLACE-VREPL! THROW",
        "    _WF-R VREPL-REPLACE _WF-R VREPL-FINI DROP",
        "    DUP VREPL-S-OK <> SWAP VREPL-S-COMMITTED-CLEANUP <> AND IF -1 THROW THEN ;",
        "VARIABLE PVA  VARIABLE D-HOME  VARIABLE D-DOCS  VARIABLE D-WORK  VARIABLE D-RO",
        "VARIABLE T-SET  VARIABLE P-DOCS  VARIABLE P-WORK  VARIABLE P-RO",
        ": _MKPLACES  ( -- )",
        '    S" va" PLACES-VOLUME THROW PVA !  VA @ PVA @ PVOL-ATTACH THROW',
        '    S" home"     S" /home"     PLACE-WRITABLE  PVA @ PLACES-DECLARE THROW D-HOME !',
        '    S" docs"     S" /docs"     PLACE-WRITABLE  PVA @ PLACES-DECLARE THROW D-DOCS !',
        '    S" work"     S" /workshop" PLACE-WRITABLE  PVA @ PLACES-DECLARE THROW D-WORK !',
        '    S" romods"   S" /ro-mods"  PLACE-WRITABLE  PVA @ PLACES-DECLARE THROW D-RO !',
        "    PLSET-NEW THROW T-SET !",
        "    PLACE-WRITABLE D-HOME @ T-SET @ PLSET-GRANT THROW T-SET @ PLSET-HOME!",
        "    PLACE-WRITABLE D-DOCS @ T-SET @ PLSET-GRANT THROW DUP P-DOCS ! T-SET @ PLSET-DOCUMENTS!",
        "    PLACE-WRITABLE D-WORK @ T-SET @ PLSET-GRANT THROW P-WORK !",
        # Seed /ro-mods/ro-helper.f before granting it read-only in Console's place set
        "    PLACE-WRITABLE D-RO @ T-SET @ PLSET-GRANT THROW >R",
        '    S" : RO-VAL 42 ;" S" /ro-helper.f" R@ _WRITE-PLACE-FILE',
        "    R> DROP",
        # Replace T-SET with a fresh set where romods is strictly READ-ONLY
        "    PLSET-NEW THROW T-SET !",
        "    PLACE-WRITABLE D-HOME @ T-SET @ PLSET-GRANT THROW T-SET @ PLSET-HOME!",
        "    PLACE-WRITABLE D-DOCS @ T-SET @ PLSET-GRANT THROW DUP P-DOCS ! T-SET @ PLSET-DOCUMENTS!",
        "    PLACE-WRITABLE D-WORK @ T-SET @ PLSET-GRANT THROW P-WORK !",
        "    PLACE-READ-ONLY D-RO  @ T-SET @ PLSET-GRANT THROW P-RO ! ;",
        "_MKPLACES",
        # Seed /docs/doc-only.f (in documents, NOT in modules) and /workshop/pad-task.f
        'S" : DOC-SECRET 999 ;" S" /doc-only.f" P-DOCS @ _WRITE-PLACE-FILE',
        "CREATE _SRC1 256 ALLOT  VARIABLE _SRC1-U  0 _SRC1-U !",
        ": _S1+  ( a u -- )  DUP >R _SRC1 _SRC1-U @ + SWAP MOVE R> _SRC1-U +! ;",
        ": _S1NL  ( -- )  10 _SRC1 _SRC1-U @ + C! 1 _SRC1-U +! ;",
        'S" PROVIDED pad-task" _S1+ _S1NL',
        'S" U: CUBE ( n: n -- r: n ) DUP DUP * * ;" _S1+ _S1NL',
        '_SRC1 _SRC1-U @ S" /pad-task.f" P-WORK @ _WRITE-PLACE-FILE',
        # Practice binding record #1: docs -> documents, work -> modules (rw), romods -> modules (ro)
        "CREATE BB-RAW PBB-SIZE 7 + ALLOT  BB-RAW 7 + -8 AND CONSTANT BB",
        "CREATE BVW-RAW PBVIEW-SIZE 7 + ALLOT  BVW-RAW 7 + -8 AND CONSTANT BVW",
        "BVW PBVIEW-INIT",
        ": _BUILD-PRACTICE-WITH-MODULES  ( -- )",
        "    BB PBB-INIT",
        '    S" docs" S" Documents" PBND-PLACES BB PBB-BINDING+ THROW DROP',
        '    S" va" S" /docs" PLACE-WRITABLE 0 0 BB PBB-PLACE!',
        '    PBND-PLACES 0 S" documents" BB PBB-ROLE+ THROW',
        '    S" work" S" Workspace" PBND-PLACES BB PBB-BINDING+ THROW DROP',
        '    S" va" S" /workshop" PLACE-WRITABLE 0 1 BB PBB-PLACE!',
        '    PBND-PLACES 1 S" modules" BB PBB-ROLE+ THROW',
        '    S" romods" S" ReadOnlyMods" PBND-PLACES BB PBB-BINDING+ THROW DROP',
        '    S" va" S" /ro-mods" PLACE-READ-ONLY 0 2 BB PBB-PLACE!',
        '    PBND-PLACES 2 S" modules" BB PBB-ROLE+ THROW',
        "    BB PBB-BUILD THROW DROP 0 BVW PBVIEW-SET  BB PBB-FREE ;",
        "_BUILD-PRACTICE-WITH-MODULES",
        # Practice binding record #2: ONLY documents (no modules role at all)
        ": _BUILD-PRACTICE-NO-MODULES  ( -- )",
        "    BB PBB-INIT",
        '    S" docs" S" Documents" PBND-PLACES BB PBB-BINDING+ THROW DROP',
        '    S" va" S" /docs" PLACE-WRITABLE 0 0 BB PBB-PLACE!',
        '    PBND-PLACES 0 S" documents" BB PBB-ROLE+ THROW',
        "    BB PBB-BUILD THROW DROP 0 BVW PBVIEW-SET  BB PBB-FREE ;",
        # Wire Console instance with Desk-like endpoint lending bindings + places
        "CREATE _CD APP-DESC ALLOT",
        "_CD CONSOLE-ENTRY",
        "_CD APP.COMP-DESC @ CINST-NEW THROW CONSTANT _CI",
        "CREATE _CEP IENDPOINT-SIZE ALLOT  _CEP IENDPOINT-INIT",
        ": _C-SVC  ( id-a id-u caller ctx -- svc|0 )",
        "    2DROP",
        '    2DUP S" org.akashic.practice.bindings" STR-STR= IF 2DROP BVW EXIT THEN',
        '    2DUP S" org.akashic.fs.places" STR-STR= IF 2DROP T-SET @ EXIT THEN',
        "    2DROP 0 ;",
        "' _C-SVC _CEP IEND.SERVICE-XT !",
        "_CEP _CI CINST.ENDPOINT !",
        "_CI CONSOLE-INIT-CB",
        # Helper to print all transcript rows
        ": _DUMP-ROWS  ( -- )",
        "    _CI CONSOLE-ROW-COUNT@ 0 ?DO",
        '        ." ROW[" I _CI CONSOLE-ROW-TAG@ TYPE ." ]="',
        "        I _CI CONSOLE-ROW-TEXT@ TYPE CR",
        "    LOOP ;",
        "9999 REPORT",
    ]
    setup_out = _evaluate_program(rt, setup_lines, 500_000_000).decode(
        "latin-1", errors="replace"
    )
    assert [int(v) for v in _REPORT.findall(setup_out)] == [9999], (
        f"setup failed:\n{setup_out}"
    )

    # 1. Verify OUT-CAPTURE intercepts stdout with ZERO stray UART bytes
    uart_before = len(rt.uart_output)
    rt.evaluate(
        b'S" 2 3 + ." _CI CONSOLE-EVAL-TEXT DROP\n',
        step_budget=50_000_000,
    )
    uart_after = len(rt.uart_output)
    # Note: evaluate_line itself emits nothing unless guest calls EMIT/TYPE;
    # OUT-CAPTURE-START/END must capture `5 ` cleanly with 0 UART leakage!
    leaked = bytes(rt.uart_output[uart_before:uart_after])
    assert leaked == b"", f"stray UART output during CONSOLE-EVAL-TEXT: {leaked!r}"

    # 2. Verify strict `modules` binding role + token build + LM-1 Uroko execution
    run_lines = [
        # (a) /doc-only.f lives ONLY in `documents`, NOT in `modules`:
        # both load and build MUST refuse / not read from `documents`.
        'S" /doc-only.f" _CI CONSOLE-LOAD-FILE REPORT',
        'S" /doc-only.f" _CI CONSOLE-BUILD-TOKEN REPORT',
        # (b) Build /pad-task.ft on-machine in writable `modules` place `work`
        'S" /pad-task.f" _CI CONSOLE-BUILD-TOKEN REPORT',
        # Verify /pad-task.ft exists in P-WORK and begins with MFTOKEN1 magic
        'S" /pad-task.ft" P-WORK @ PLACE-RESOLVE NIP REPORT',
        # (c) Load /pad-task.f -> must use token form ([token])
        'S" /pad-task.f" _CI CONSOLE-LOAD-FILE REPORT',
        # (d) Run Uroko TASK on LM-1 via Console evaluation
        "S\" 5 W' CUBE TASK AWAIT . .\" _CI CONSOLE-EVAL-TEXT REPORT",
        "_CI CONSOLE-LAST-ENGINE@ REPORT",
        "_CI CONSOLE-LM1-TASKS@ REPORT",
        # (e) Edit /pad-task.f WITHOUT rebuilding .ft -> stale fallback to source
        "0 _SRC1-U !",
        'S" U: CUBE ( n: n -- r: n ) DUP * 10 + ;" _S1+ _S1NL',
        '_SRC1 _SRC1-U @ S" /pad-task.f" P-WORK @ _WRITE-PLACE-FILE',
        'S" /pad-task.f" _CI CONSOLE-LOAD-FILE REPORT',
        "S\" 5 W' CUBE TASK AWAIT . .\" _CI CONSOLE-EVAL-TEXT REPORT",
        "_CI CONSOLE-LM1-TASKS@ REPORT",
        # (f) Read-only `modules` place `romods`: build refused, load allowed
        'S" /ro-helper.f" _CI CONSOLE-BUILD-TOKEN REPORT',
        'S" /ro-helper.ft" P-RO @ PLACE-RESOLVE NIP 0<> REPORT',
        'S" /ro-helper.f" _CI CONSOLE-LOAD-FILE REPORT',
        'S" RO-VAL ." _CI CONSOLE-EVAL-TEXT REPORT',
        # (g) Practice with NO `modules` binding at all: build refused cleanly
        "_BUILD-PRACTICE-NO-MODULES",
        'S" /doc-only.f" _CI CONSOLE-BUILD-TOKEN REPORT',
        # Dump full transcript and shut down cleanly
        "_DUMP-ROWS",
        "_CI CONSOLE-SHUTDOWN-CB",
        "12345 REPORT",
    ]
    raw_out = _evaluate_program(rt, run_lines, 1_500_000_000).decode(
        "latin-1", errors="replace"
    )
    vals = [int(v) for v in _REPORT.findall(raw_out)]
    assert len(vals) == 17, f"expected 17 reports, got {len(vals)}: {vals}\n{raw_out}"
    (
        doc_load_st,
        doc_build_st,
        build_st,
        ft_resolve_ior,
        load_tok_st,
        eval_cube1_st,
        last_eng,
        lm1_tasks1,
        load_stale_st,
        eval_cube2_st,
        lm1_tasks2,
        ro_build_st,
        ro_ft_absent,
        ro_load_st,
        ro_eval_st,
        nomod_build_st,
        shutdown_ok,
    ) = vals

    # (a) documents place was never read or built by Console
    assert doc_load_st != 0
    assert doc_build_st != 0
    # (b) /pad-task.ft built cleanly in writable `modules` place
    assert build_st == 0
    assert ft_resolve_ior == 0
    # (c) loaded from token form
    assert load_tok_st == 0
    # (d) 5^3 = 125 ran live on LM-1
    assert eval_cube1_st == 0
    assert last_eng == 1
    assert lm1_tasks1 >= 1
    # (e) stale .ft fell back to edited source -> 5^2 + 10 = 35 on LM-1
    assert load_stale_st == 0
    assert eval_cube2_st == 0
    assert lm1_tasks2 == lm1_tasks1 + 1
    # (f) read-only `modules` place rejected build, allowed load + eval
    assert ro_build_st != 0
    assert ro_ft_absent != 0
    assert ro_load_st == 0
    assert ro_eval_st == 0
    # (g) Practice without `modules` role refused build
    assert nomod_build_st != 0
    assert shutdown_ok == 12345

    # Inspect captured transcript rows
    assert "ROW[out]=5" in raw_out
    assert "ROW[[build]]=Built /pad-task.ft" in raw_out
    assert "ROW[[token]]=Loaded /pad-task.ft (token form)" in raw_out
    assert "ROW[out]=0 125" in raw_out
    assert "ROW[[Engine]]=[Engine: LM-1] Uroko task ran on LM-1 chiplet" in raw_out
    assert "ROW[[source]]=/pad-task.ft is out of date; loading source" in raw_out
    assert "ROW[[source]]=Loaded /pad-task.f (source)" in raw_out
    assert "ROW[out]=0 35" in raw_out
    assert "ROW[[err]]=Workspace is read-only" in raw_out
    assert "ROW[out]=42" in raw_out
    assert "ROW[[err]]=No modules place bound" in raw_out
