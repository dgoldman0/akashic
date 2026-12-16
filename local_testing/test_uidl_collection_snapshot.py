#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Focused native oracle for generic UIDL collection freezing."""

from __future__ import annotations

import os
import re
import sys
from pathlib import Path


AKASHIC_ROOT = Path(__file__).resolve().parents[1]
PROJECT_ROOT = AKASHIC_ROOT.parent
MEGAPAD_ROOT = Path(os.environ.get("MEGAPAD_ROOT", PROJECT_ROOT / "megapad"))

sys.path.insert(0, str(MEGAPAD_ROOT))

from toolchain.image.closure import dependency_order  # noqa: E402
from simulator.platform import create_address_space  # noqa: E402
from simulator.runtime import MegaForthRuntime  # noqa: E402


KDOS_PATH = MEGAPAD_ROOT / "kdos.f"
AK = AKASHIC_ROOT / "akashic"
# The snapshot module's REQUIRE closure in canonical load order, minus the
# CSS and colour implementations this oracle replaces with STYLE_ABI_STUBS.
_STUBBED_MODULES = {"css/css.f", "tui/color.f"}
_CLOSURE = dependency_order(AK, ("tui/uidl-collection-snapshot.f",))
SOURCE_PATHS = [AK / module for module in _CLOSURE if module not in _STUBBED_MODULES]

# The colour stubs load where tui/color.f would, before its first user.
COLOR_ABI_STUBS = [
    ": TUI-RESOLVE-COLOR ( r g b -- index ) 3DROP 0 ;",
    ": TUI-PALETTE>RGBA ( index -- rgba ) DROP 0x000000FF ;",
]
COLOR_STUBS_BEFORE = next(
    AK / module
    for module in _CLOSURE[_CLOSURE.index("tui/color.f") + 1:]
    if module not in _STUBBED_MODULES
)

# This oracle has no style declarations.  UIDL-TUI still needs the style ABI
# while it compiles, but loading the complete CSS and colour implementations
# would make an unrelated subsystem dominate this focused collection test.
STYLE_ABI_STUBS = [
    ": CSS-DECL-FIND ( a u prop-a prop-u -- 0 0 false ) 2DROP 2DROP 0 0 0 ;",
    ": CSS-PARSE-NUMBER ( a u -- a u 0 0 0 false ) 0 0 0 0 ;",
    ": CSS-PARSE-UNIT ( a u -- a u 0 0 ) 0 0 ;",
    ": CSS-EXPAND-TRBL ( a u -- a u a u a u a u 1 ) 2DUP 2DUP 2DUP 1 ;",
    ": TUI-PARSE-COLOR ( a u -- 0 false ) 2DROP 0 0 ;",
]


def _load_forth_lines(path: Path) -> list[str]:
    lines = []
    for line in path.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("\\"):
            continue
        if stripped.startswith("REQUIRE ") or stripped.startswith("PROVIDED "):
            continue
        lines.append(line)
    return lines


def _closure_source() -> list[str]:
    source = []
    for path in SOURCE_PATHS:
        if path == COLOR_STUBS_BEFORE:
            source.extend(COLOR_ABI_STUBS)
        if path.name == "uidl-tui.f":
            source.extend(STYLE_ABI_STUBS)
        source.extend(_load_forth_lines(path))
    return source


def _run_forth(lines: list[str], max_steps: int = 250_000_000) -> str:
    """Load KDOS and the snapshot closure natively, then run LINES."""

    runtime = MegaForthRuntime(
        memory=create_address_space(external_size=128 << 20, hbw_size=1 << 20),
        execution_backend="native",
    )
    runtime.evaluate(KDOS_PATH.read_bytes(), source_name="kdos.f")
    runtime.evaluate(b"ENTER-USERLAND", source_name="collection-userland")
    runtime.evaluate(("\n".join(_closure_source()) + "\n").encode(),
                     source_name="collection-closure", step_budget=max_steps)
    runtime.drain_uart_output()
    try:
        runtime.evaluate(("\n".join(lines) + "\n").encode(),
                         source_name="collection-proof", step_budget=max_steps)
    except Exception as error:
        raise AssertionError(runtime.uart_output.decode(errors="replace")[-10000:]) from error
    return runtime.drain_uart_output().decode("utf-8", errors="replace")


def _oracle_program() -> list[str]:
    return [
        "VARIABLE _UC-FAILS", "VARIABLE _UC-CHECKS", "VARIABLE _UC-DEPTH",
        "VARIABLE _UC-SCR", "VARIABLE _UC-RGN",
        "VARIABLE _UC-EA", "VARIABLE _UC-EB", "VARIABLE _UC-EM",
        "VARIABLE _UC-WA", "VARIABLE _UC-WB", "VARIABLE _UC-WM",
        "VARIABLE _UC-MOUNT-RGN", "VARIABLE _UC-COUNT",
        "VARIABLE _UC-USED", "VARIABLE _UC-STATUS",
        "VARIABLE _UC-CAP-A", "VARIABLE _UC-CAP-U",
        "VARIABLE _UC-SAVED-INDEX",
        "VARIABLE _UC-ENTRY-A", "VARIABLE _UC-ENTRY-B",
        "VARIABLE _UC-ENTRY-U-A", "VARIABLE _UC-ENTRY-U-B",
        "VARIABLE _UC-FROZEN-USED",
        "CREATE _UC-NL 10 C,",
        "CREATE _UC-MOUNT-BUF 64 ALLOT",
        "CREATE _UC-BUILDER-MEM USCOL-BUILDER-SIZE 7 + ALLOT",
        "CREATE _UC-VALIDATION-MEM 256 7 + ALLOT",
        "CREATE _UC-WORK-MEM 896 7 + ALLOT",
        "CREATE _UC-DESCRIPTORS-MEM 2 UCSN-DESCRIPTOR-BANK-BYTES 7 + ALLOT",
        "CREATE _UC-NATIVE-MEM 2048 7 + ALLOT",
        "CREATE _UC-FROZEN-DESCRIPTORS-MEM 2 UCSN-DESCRIPTOR-BANK-BYTES 7 + ALLOT",
        "CREATE _UC-FROZEN-NATIVE-MEM 2048 7 + ALLOT",
        "CREATE _UC-SMALL-MEM 8 7 + ALLOT",
        ": _UC-BUILDER _UC-BUILDER-MEM 7 + -8 AND ;",
        ": _UC-VALIDATION _UC-VALIDATION-MEM 7 + -8 AND ;",
        ": _UC-WORK _UC-WORK-MEM 7 + -8 AND ;",
        ": _UC-DESCRIPTORS _UC-DESCRIPTORS-MEM 7 + -8 AND ;",
        ": _UC-NATIVE _UC-NATIVE-MEM 7 + -8 AND ;",
        ": _UC-FROZEN-DESCRIPTORS _UC-FROZEN-DESCRIPTORS-MEM 7 + -8 AND ;",
        ": _UC-FROZEN-NATIVE _UC-FROZEN-NATIVE-MEM 7 + -8 AND ;",
        ": _UC-SMALL _UC-SMALL-MEM 7 + -8 AND ;",
        ': _UC-ASSERT 1 _UC-CHECKS +! 0= IF 1 _UC-FAILS +! ." UCSN ASSERT " _UC-CHECKS @ . CR THEN ;',
        ": _UC-STACK DEPTH _UC-DEPTH @ = _UC-ASSERT ;",
        ": _UC-D0 _UC-DESCRIPTORS ;",
        ": _UC-D1 _UC-DESCRIPTORS UCSN-DESCRIPTOR-SIZE + ;",
        ": _UC-FD0 _UC-FROZEN-DESCRIPTORS ;",
        ": _UC-FD1 _UC-FROZEN-DESCRIPTORS UCSN-DESCRIPTOR-SIZE + ;",
        ": _UC-INDEX ( elem -- index )",
        "  UIDL-ELEM-INDEX? 0= IF DROP -1 THEN ;",
        ": _UC-CAPTURE ( native-a native-u -- )",
        "  _UC-CAP-U ! _UC-CAP-A !",
        "  _UC-BUILDER _UC-VALIDATION 256 _UC-WORK 896",
        "  _UC-DESCRIPTORS 2 UCSN-DESCRIPTOR-BANK-BYTES _UC-CAP-A @ _UC-CAP-U @ UCSN-CAPTURE",
        "  _UC-STATUS ! _UC-USED ! _UC-COUNT ! ;",
        ": _UC-FROZEN-RESET ( -- )",
        "  _UC-DESCRIPTORS _UC-FROZEN-DESCRIPTORS",
        "    2 UCSN-DESCRIPTOR-BANK-BYTES CMOVE",
        "  _UC-ENTRY-B @ _UC-FROZEN-NATIVE _UC-ENTRY-U-B @ CMOVE",
        "  _UC-ENTRY-A @ _UC-FROZEN-NATIVE _UC-ENTRY-U-B @ +",
        "    _UC-ENTRY-U-A @ CMOVE",
        "  _UC-ENTRY-U-B @ _UC-FD0 _UCSN-D.NATIVE-O !",
        "  0 _UC-FD1 _UCSN-D.NATIVE-O !",
        "  _UC-ENTRY-U-A @ _UC-ENTRY-U-B @ + _UC-FROZEN-USED ! ;",
        ": _UC-FROZEN-VALIDATE ( validation-a validation-u work-a work-u native-u -- status )",
        "  >R _UC-FROZEN-DESCRIPTORS 2 UCSN-DESCRIPTOR-BANK-BYTES",
        "  _UC-FROZEN-NATIVE R> UCSN-FROZEN-VALIDATE ;",
        "0 _UC-FAILS ! 0 _UC-CHECKS ! DEPTH _UC-DEPTH !",
        "80 24 SCR-NEW DUP _UC-SCR ! SCR-USE",
        "0 0 24 80 RGN-NEW _UC-RGN !",
        'S" <uidl><region arrange=flex><textarea id=a/><textarea id=b/><region id=mount/></region></uidl>" _UC-RGN @ UTUI-LOAD _UC-ASSERT',
        'S" a" UTUI-BY-ID DUP _UC-EA ! DUP 0<> _UC-ASSERT UTUI-WIDGET@ DUP _UC-WA ! 0<> _UC-ASSERT',
        'S" b" UTUI-BY-ID DUP _UC-EB ! DUP 0<> _UC-ASSERT UTUI-WIDGET@ DUP _UC-WB ! 0<> _UC-ASSERT',
        'S" mount" UTUI-BY-ID DUP _UC-EM ! DUP 0<> _UC-ASSERT DROP',
        'S" alpha one" _UC-WA @ TXTA-SET-TEXT',
        "_UC-NL 1 _UC-WA @ TXTA-INS-STR",
        'S" alpha two" _UC-WA @ TXTA-INS-STR',
        'S" beta two" _UC-WB @ TXTA-SET-TEXT',
        "0 2 _UC-WA @ TXTA-GUTTER!",
        "UTUI-PAINT",
        # Change focus after ordinary paint.  Capture can observe B as selected
        # only if the visitor seam resynchronizes canonical widget focus.
        "_UC-EB @ UTUI-FOCUS!",
        "2 40 4 20 RGN-NEW _UC-MOUNT-RGN !",
        "_UC-MOUNT-RGN @ _UC-MOUNT-BUF 64 TXTA-NEW _UC-WM !",
        'S" residual editor" _UC-WM @ TXTA-SET-TEXT',
        "_UC-WM @ _UC-EM @ UTUI-WIDGET-SET",
        "_UC-STACK",
        "_UC-NATIVE 2048 _UC-CAPTURE",
        "_UC-STACK",
        "_UC-STATUS @ UCSN-S-OK = _UC-ASSERT",
        "_UC-COUNT @ 2 = _UC-ASSERT",
        "_UC-USED @ 0> _UC-ASSERT",
        "_UC-D0 UCSN-DESCRIPTOR-SOURCE@ UCSN-SOURCE-UIDL = _UC-ASSERT",
        "_UC-D0 UCSN-DESCRIPTOR-SOURCE-INDEX@ _UC-EA @ _UC-INDEX = _UC-ASSERT",
        "_UC-D1 UCSN-DESCRIPTOR-SOURCE-INDEX@ _UC-EB @ _UC-INDEX = _UC-ASSERT",
        "_UC-D0 UCSN-DESCRIPTOR-SOURCE-GENERATION@ 0= _UC-ASSERT",
        "_UC-D1 UCSN-DESCRIPTOR-SOURCE-GENERATION@ 0= _UC-ASSERT",
        "_UC-D0 UCSN-DESCRIPTOR-ROOT-KEY@ 1 = _UC-ASSERT",
        "_UC-D1 UCSN-DESCRIPTOR-ROOT-KEY@ 1 = _UC-ASSERT",
        "_UC-D0 UCSN-DESCRIPTOR-NATIVE-OFFSET@ 0= _UC-ASSERT",
        "_UC-D1 UCSN-DESCRIPTOR-NATIVE-OFFSET@ 0> _UC-ASSERT",
        "_UC-D0 _UC-NATIVE UCSN-DESCRIPTOR-NATIVE DROP _UC-ENTRY-A !",
        "_UC-D1 _UC-NATIVE UCSN-DESCRIPTOR-NATIVE DROP _UC-ENTRY-B !",
        "_UC-ENTRY-A @ USCOL-ENTRY-FAMILY@ USCOL-F-TEXT-AREA = _UC-ASSERT",
        "_UC-ENTRY-B @ USCOL-ENTRY-FAMILY@ USCOL-F-TEXT-AREA = _UC-ASSERT",
        "_UC-ENTRY-A @ USCOL-TEXT-FIRST USCOL-ITEM-TEXT@ S\" alpha one\" STR-STR= _UC-ASSERT",
        "_UC-ENTRY-B @ USCOL-TEXT-FIRST USCOL-ITEM-TEXT@ S\" beta two\" STR-STR= _UC-ASSERT",
        "_UC-ENTRY-A @ USCOL-ROOT-STATE@ USCOL-STATE-SELECTED AND 0= _UC-ASSERT",
        "_UC-ENTRY-B @ USCOL-ROOT-STATE@ USCOL-STATE-SELECTED AND 0<> _UC-ASSERT",
        "_UC-D0 UCSN-DESCRIPTOR-COLUMN@ _UC-EA @ _UTUI-SIDECAR _UTUI-SC-COL@ 2 + = _UC-ASSERT",
        "_UC-D0 UCSN-DESCRIPTOR-WIDTH@ _UC-EA @ _UTUI-SIDECAR _UTUI-SC-W@ 2 - = _UC-ASSERT",
        "_UC-D0 UCSN-DESCRIPTOR-HEIGHT@ _UC-ENTRY-A @ USCOL-ROOT-HEIGHT@ = _UC-ASSERT",
        "_UC-ENTRY-A @ USCOL-TEXT-GUTTER@ 0= _UC-ASSERT",
        # Semantic line-number gutter stays inside the TEXT_AREA root bounds
        # and reports gutter_cols + reduced text viewport_columns.
        "0 4 _UC-WB @ TXTA-LINE-NUMBERS!",
        "_UC-NATIVE 2048 _UC-CAPTURE",
        "_UC-STATUS @ UCSN-S-OK = _UC-ASSERT",
        "_UC-D1 _UC-NATIVE UCSN-DESCRIPTOR-NATIVE DROP _UC-ENTRY-B !",
        "_UC-D1 UCSN-DESCRIPTOR-COLUMN@ _UC-EB @ _UTUI-SIDECAR _UTUI-SC-COL@ = _UC-ASSERT",
        "_UC-D1 UCSN-DESCRIPTOR-WIDTH@ _UC-EB @ _UTUI-SIDECAR _UTUI-SC-W@ = _UC-ASSERT",
        "_UC-ENTRY-B @ USCOL-TEXT-FLAGS@ USCOL-CONTENT-LINE-NUMBERS AND 0<> _UC-ASSERT",
        "_UC-ENTRY-B @ USCOL-TEXT-GUTTER@ 4 = _UC-ASSERT",
        "_UC-ENTRY-B @ USCOL-TEXT-VIEWPORT-COLUMNS@ _UC-EB @ _UTUI-SIDECAR _UTUI-SC-W@ 4 - = _UC-ASSERT",
        "0 0 _UC-WB @ TXTA-GUTTER!",
        "_UC-NATIVE 2048 _UC-CAPTURE",
        "_UC-STATUS @ UCSN-S-OK = _UC-ASSERT",
        "_UC-D0 _UC-NATIVE UCSN-DESCRIPTOR-NATIVE DROP _UC-ENTRY-A !",
        "_UC-D1 _UC-NATIVE UCSN-DESCRIPTOR-NATIVE DROP _UC-ENTRY-B !",
        "_UC-D0 UCSN-DESCRIPTOR-CLIP-ROW@ _UC-D0 UCSN-DESCRIPTOR-ROW@ = _UC-ASSERT",
        "_UC-D0 UCSN-DESCRIPTOR-CLIP-COLUMN@ _UC-D0 UCSN-DESCRIPTOR-COLUMN@ = _UC-ASSERT",
        "_UC-D0 UCSN-DESCRIPTOR-CLIP-HEIGHT@ _UC-D0 UCSN-DESCRIPTOR-HEIGHT@ = _UC-ASSERT",
        "_UC-D0 UCSN-DESCRIPTOR-CLIP-WIDTH@ _UC-D0 UCSN-DESCRIPTOR-WIDTH@ = _UC-ASSERT",
        "_UC-WORK @ 0= _UC-ASSERT _UC-WORK 895 + C@ 0= _UC-ASSERT",
        "_UC-BUILDER @ 0= _UC-ASSERT _UC-VALIDATION @ 0= _UC-ASSERT",
        # Relocate both frozen banks and deliberately reverse native visit
        # order while preserving canonical descriptor identity order.
        "_UC-D0 UCSN-DESCRIPTOR-ENTRY-BYTES@ _UC-ENTRY-U-A !",
        "_UC-D1 UCSN-DESCRIPTOR-ENTRY-BYTES@ _UC-ENTRY-U-B !",
        "2 UCSN-FROZEN-WORK-BYTES 16 = _UC-ASSERT",
        "0 UCSN-FROZEN-WORK-BYTES 0= _UC-ASSERT",
        "-1 UCSN-FROZEN-WORK-BYTES 0= _UC-ASSERT",
        "_UC-FROZEN-RESET",
        "_UC-VALIDATION 256 _UC-WORK 16 _UC-FROZEN-USED @",
        "  _UC-FROZEN-VALIDATE UCSN-S-OK = _UC-ASSERT",
        "_UC-FD0 UCSN-DESCRIPTOR-NATIVE-OFFSET@ _UC-ENTRY-U-B @ = _UC-ASSERT",
        "_UC-FD1 UCSN-DESCRIPTOR-NATIVE-OFFSET@ 0= _UC-ASSERT",
        "_UC-FD0 _UC-FROZEN-NATIVE UCSN-DESCRIPTOR-NATIVE DROP",
        "  USCOL-TEXT-FIRST USCOL-ITEM-TEXT@ S\" alpha one\" STR-STR= _UC-ASSERT",
        "_UC-FD1 _UC-FROZEN-NATIVE UCSN-DESCRIPTOR-NATIVE DROP",
        "  USCOL-TEXT-FIRST USCOL-ITEM-TEXT@ S\" beta two\" STR-STR= _UC-ASSERT",
        "_UC-VALIDATION @ 0= _UC-ASSERT _UC-VALIDATION 15 + C@ 0= _UC-ASSERT",
        "_UC-WORK @ 0= _UC-ASSERT _UC-WORK 15 + C@ 0= _UC-ASSERT",
        # The independent deep summary, descriptor domain checks, and exact
        # sorted coverage must each reject their own corruption class.
        "_UC-FD0 UCSN-DESCRIPTOR-SUMMARY DUP @ 1 XOR SWAP !",
        "_UC-VALIDATION 256 _UC-WORK 16 _UC-FROZEN-USED @",
        "  _UC-FROZEN-VALIDATE UCSN-S-INVALID = _UC-ASSERT",
        "_UC-FROZEN-RESET",
        "_UC-FROZEN-NATIVE DUP @ 1 XOR SWAP !",
        "_UC-VALIDATION 256 _UC-WORK 16 _UC-FROZEN-USED @",
        "  _UC-FROZEN-VALIDATE UCSN-S-INVALID = _UC-ASSERT",
        "_UC-FROZEN-RESET",
        "256 _UC-FD0 _UCSN-D.Z !",
        "_UC-VALIDATION 256 _UC-WORK 16 _UC-FROZEN-USED @",
        "  _UC-FROZEN-VALIDATE UCSN-S-INVALID = _UC-ASSERT",
        "_UC-FROZEN-RESET",
        "_UC-FD0 UCSN-DESCRIPTOR-SOURCE-INDEX@ _UC-FD1 _UCSN-D.INDEX !",
        "_UC-VALIDATION 256 _UC-WORK 16 _UC-FROZEN-USED @",
        "  _UC-FROZEN-VALIDATE UCSN-S-INVALID = _UC-ASSERT",
        "_UC-FROZEN-RESET",
        "_UC-FD0 UCSN-DESCRIPTOR-HEIGHT@ 1+",
        "  _UC-FD0 _UCSN-D.CLIP-HEIGHT !",
        "_UC-VALIDATION 256 _UC-WORK 16 _UC-FROZEN-USED @",
        "  _UC-FROZEN-VALIDATE UCSN-S-INVALID = _UC-ASSERT",
        "_UC-FROZEN-RESET",
        "_UC-VALIDATION 256 _UC-WORK 16 _UC-FROZEN-USED @ 8 +",
        "  _UC-FROZEN-VALIDATE UCSN-S-INVALID = _UC-ASSERT",
        "_UC-FROZEN-RESET",
        # Make both canonical descriptors independently valid references to
        # the same native entry. Deep validation passes; coverage rejects the
        # duplicate offset and uncovered second entry.
        "_UC-FD1 32 + _UC-FD0 32 + 72 CMOVE",
        "_UC-FD1 UCSN-DESCRIPTOR-SUMMARY",
        "  _UC-FD0 UCSN-DESCRIPTOR-SUMMARY USCOL-SUMMARY-SIZE CMOVE",
        "0 _UC-FD0 _UCSN-D.NATIVE-O !",
        "_UC-VALIDATION 256 _UC-WORK 16 _UC-FROZEN-USED @",
        "  _UC-FROZEN-VALIDATE UCSN-S-INVALID = _UC-ASSERT",
        "_UC-FROZEN-RESET",
        # Capacity and alias refusal happen without granting authority to
        # mutate the immutable descriptor/native slice.
        "_UC-VALIDATION 256 _UC-WORK 8 _UC-FROZEN-USED @",
        "  _UC-FROZEN-VALIDATE UCSN-S-CAPACITY = _UC-ASSERT",
        "_UC-FD0 UCSN-DESCRIPTOR-SOURCE@ _UC-SAVED-INDEX !",
        "_UC-VALIDATION 256 _UC-FROZEN-DESCRIPTORS 16",
        "  _UC-FROZEN-USED @ _UC-FROZEN-VALIDATE UCSN-S-INVALID = _UC-ASSERT",
        "_UC-FD0 UCSN-DESCRIPTOR-SOURCE@ _UC-SAVED-INDEX @ = _UC-ASSERT",
        "-1 8 _UC-WORK 16 _UC-FROZEN-USED @",
        "  _UC-FROZEN-VALIDATE UCSN-S-INVALID = _UC-ASSERT",
        "0 0 0 0 0 0 0 0 UCSN-FROZEN-VALIDATE UCSN-S-OK = _UC-ASSERT",
        "_UC-STACK",
        "_UC-D0 UCSN-DESCRIPTOR-SOURCE-INDEX@ _UC-SAVED-INDEX !",
        # Validation capacity is checked after the canonical producer has
        # copied a native prefix.  Refusal must scrub that touched prefix,
        # preserve the inactive descriptor bank, and clear all scratch.
        "_UC-NATIVE 2048 165 FILL",
        "_UC-BUILDER 0 0 _UC-WORK 896",
        "_UC-DESCRIPTORS 2 UCSN-DESCRIPTOR-BANK-BYTES _UC-NATIVE 2048 UCSN-CAPTURE",
        "_UC-STATUS ! _UC-USED ! _UC-COUNT !",
        "_UC-STACK",
        "_UC-STATUS @ UCSN-S-CAPACITY = _UC-ASSERT",
        "_UC-COUNT @ 0= _UC-ASSERT _UC-USED @ 0= _UC-ASSERT",
        "_UC-NATIVE C@ 0= _UC-ASSERT",
        "_UC-NATIVE 2047 + C@ 165 = _UC-ASSERT",
        "_UC-D0 UCSN-DESCRIPTOR-SOURCE-INDEX@ _UC-SAVED-INDEX @ = _UC-ASSERT",
        "_UC-WORK @ 0= _UC-ASSERT _UC-WORK 895 + C@ 0= _UC-ASSERT",
        "_UC-BUILDER @ 0= _UC-ASSERT",
        "_UC-SMALL 8 165 FILL",
        "_UC-SMALL 8 _UC-CAPTURE",
        "_UC-STACK",
        "_UC-STATUS @ UCSN-S-CAPACITY = _UC-ASSERT",
        "_UC-COUNT @ 0= _UC-ASSERT _UC-USED @ 0= _UC-ASSERT",
        "_UC-SMALL C@ 165 = _UC-ASSERT",
        "_UC-D0 UCSN-DESCRIPTOR-SOURCE-INDEX@ _UC-SAVED-INDEX @ = _UC-ASSERT",
        "_UC-WB @ _TXTA-O-BUF-A + @ 4096 _UC-CAPTURE",
        "_UC-STACK",
        "_UC-STATUS @ UCSN-S-INVALID = _UC-ASSERT",
        "_UC-COUNT @ 0= _UC-ASSERT _UC-USED @ 0= _UC-ASSERT",
        "_UC-WB @ _TXTA-O-BUF-A + @ C@ 98 = _UC-ASSERT",
        "_UC-WM @ WDG-HIDE",
        "_UC-MOUNT-BUF 64 _UC-CAPTURE",
        "_UC-STACK",
        "_UC-STATUS @ UCSN-S-INVALID = _UC-ASSERT",
        "_UC-MOUNT-BUF C@ 114 = _UC-ASSERT",
        "_UC-EM @ UTUI-WIDGET@ _UC-WM @ = _UC-ASSERT",
        "_UC-STACK",
        "UTUI-DETACH",
        "_UC-WM @ TXTA-FREE _UC-MOUNT-RGN @ RGN-FREE",
        "_UC-STACK",
        '_UC-FAILS @ 0= IF ." UCSN TEST PASS " ELSE ." UCSN TEST FAIL " THEN _UC-CHECKS @ . _UC-FAILS @ . CR',
    ]


def test_uidl_collection_snapshot_freezes_direct_textareas_and_rejects_aliases():
    program = _oracle_program()
    assert not any("style=" in line.lower() for line in program)
    output = _run_forth(program)
    summary = re.search(r"UCSN TEST PASS\s+(\d+)\s+0", output)
    assert summary, output[-10000:]
    assert int(summary.group(1)) >= 64


def _mounted_relation_program() -> list[str]:
    """Exercise mounted canonical identity at the ordinary draw boundary."""

    return [
        "VARIABLE _UM-FAILS", "VARIABLE _UM-CHECKS", "VARIABLE _UM-DEPTH",
        "VARIABLE _UM-HEAP",
        "VARIABLE _UM-SCR", "VARIABLE _UM-DOC-RGN", "VARIABLE _UM-MOUNT",
        "VARIABLE _UM-OTHER", "VARIABLE _UM-SOURCE",
        "VARIABLE _UM-PANEL-RGN", "VARIABLE _UM-OTHER-RGN",
        "VARIABLE _UM-A-RGN", "VARIABLE _UM-B-RGN",
        "VARIABLE _UM-A", "VARIABLE _UM-B", "VARIABLE _UM-CTX",
        "VARIABLE _UM-REVERSE", "VARIABLE _UM-OMIT-B", "VARIABLE _UM-STATUS",
        "VARIABLE _UM-KA", "VARIABLE _UM-KB", "VARIABLE _UM-KB2",
        "VARIABLE _UM-G0", "VARIABLE _UM-G1",
        "VARIABLE _UM-CSTATUS", "VARIABLE _UM-COUNT", "VARIABLE _UM-USED",
        "VARIABLE _UM-CAP-A", "VARIABLE _UM-CAP-U",
        "VARIABLE _UM-ENTRY-A", "VARIABLE _UM-ENTRY-B",
        "VARIABLE _UM-FIND-W", "VARIABLE _UM-FIND-R", "VARIABLE _UM-FIND-N",
        "CREATE _UM-PANEL-MEM WDG-HEADER-SIZE 7 + ALLOT",
        "_UM-PANEL-MEM 7 + -8 AND CONSTANT _UM-PANEL",
        "CREATE _UM-OTHER-MEM WDG-HEADER-SIZE 7 + ALLOT",
        "_UM-OTHER-MEM 7 + -8 AND CONSTANT _UM-OTHER-WDG",
        "CREATE _UM-A-BUF 64 ALLOT", "CREATE _UM-B-BUF 64 ALLOT",
        "CREATE _UM-BUILDER-MEM USCOL-BUILDER-SIZE 7 + ALLOT",
        "CREATE _UM-VALIDATION-MEM 256 7 + ALLOT",
        "CREATE _UM-WORK-MEM 1024 7 + ALLOT",
        "CREATE _UM-DESCRIPTORS-MEM 2 UCSN-DESCRIPTOR-BANK-BYTES 7 + ALLOT",
        "CREATE _UM-NATIVE-MEM 2048 7 + ALLOT",
        ': _UM-ASSERT 1 _UM-CHECKS +! 0= IF 1 _UM-FAILS +! ." MOUNT ASSERT " _UM-CHECKS @ . CR THEN ;',
        ": _UM-STACK DEPTH _UM-DEPTH @ = _UM-ASSERT ;",
        ": _UM-BUILDER _UM-BUILDER-MEM 7 + -8 AND ;",
        ": _UM-VALIDATION _UM-VALIDATION-MEM 7 + -8 AND ;",
        ": _UM-WORK _UM-WORK-MEM 7 + -8 AND ;",
        ": _UM-DESCRIPTORS _UM-DESCRIPTORS-MEM 7 + -8 AND ;",
        ": _UM-NATIVE _UM-NATIVE-MEM 7 + -8 AND ;",
        ": _UM-D0 _UM-DESCRIPTORS ;",
        ": _UM-D1 _UM-DESCRIPTORS UCSN-DESCRIPTOR-SIZE + ;",
        ": _UM-CAPTURE-AT ( native-a native-u -- )",
        "  _UM-CAP-U ! _UM-CAP-A !",
        "  _UM-BUILDER _UM-VALIDATION 256 _UM-WORK 1024",
        "  _UM-DESCRIPTORS 2 UCSN-DESCRIPTOR-BANK-BYTES",
        "  _UM-CAP-A @ _UM-CAP-U @ UCSN-CAPTURE",
        "  _UM-CSTATUS ! _UM-USED ! _UM-COUNT ! ;",
        ": _UM-CAPTURE _UM-NATIVE 2048 _UM-CAPTURE-AT ;",
        ": _UM-HANDLE ( event widget -- consumed? ) 2DROP 0 ;",
        ": _UM-OTHER-DRAW ( widget -- ) DROP ;",
        ": _UM-DRAW-A _UM-A @ WDG-DRAW ;",
        ": _UM-DRAW-B _UM-OMIT-B @ 0= IF _UM-B @ WDG-DRAW THEN ;",
        ": _UM-PANEL-DRAW ( widget -- )",
        "  DROP 35 0 0 DRW-CHAR",
        "  _UM-REVERSE @ IF _UM-DRAW-B _UM-DRAW-A",
        "  ELSE _UM-DRAW-A _UM-DRAW-B THEN ;",
        ": _UM-FULL-BODY UTUI-PAINT ;",
        ": _UM-PARTIAL-BODY 0 1 _UM-A @ TXTA-DRAW-ROWS ;",
        ": _UM-FULL _UM-MOUNT @ UIDL-DIRTY!",
        "  ['] _UM-FULL-BODY UTUI-DRAW-OBSERVE _UM-STATUS ! ;",
        ": _UM-PARTIAL ['] _UM-PARTIAL-BODY UTUI-DRAW-OBSERVE _UM-STATUS ! ;",
        ": _UM-RELATION ( widget -- relation|0 )",
        "  _UM-FIND-W ! _UTUI-MC-HEAD @ _UM-FIND-R ! _UTUI-MC-COUNT @ _UM-FIND-N !",
        "  BEGIN _UM-FIND-N @ WHILE",
        "    _UM-FIND-R @ DUP 0= IF DROP 0 EXIT THEN",
        "    DUP _UTUI-MCR-WIDGET@ _UM-FIND-W @ = IF EXIT THEN",
        "    _UTUI-MCR-NEXT@ _UM-FIND-R ! -1 _UM-FIND-N +!",
        "  REPEAT 0 ;",
        "0 _UM-FAILS ! 0 _UM-CHECKS ! DEPTH _UM-DEPTH !",
        "HEAP-FREE-BYTES _UM-HEAP !",
        "UCTX-ALLOC DUP _UM-CTX ! 0<> _UM-ASSERT",
        "_UM-CTX @ UCTX-CLEAR _UM-CTX @ UCTX-RESTORE",
        "80 24 SCR-NEW DUP _UM-SCR ! SCR-USE",
        "0 0 24 80 RGN-NEW _UM-DOC-RGN !",
        'S" <uidl arrange=stack><region id=mount/><region id=other/></uidl>" _UM-DOC-RGN @ UTUI-LOAD _UM-ASSERT',
        'S" mount" UTUI-BY-ID DUP _UM-MOUNT ! DUP 0<> _UM-ASSERT',
        "UIDL-ELEM-INDEX? _UM-ASSERT _UM-SOURCE !",
        'S" other" UTUI-BY-ID DUP _UM-OTHER ! 0<> _UM-ASSERT',
        "_UM-MOUNT @ UTUI-ELEM-RGN RGN-NEW _UM-PANEL-RGN !",
        "_UM-OTHER @ UTUI-ELEM-RGN RGN-NEW _UM-OTHER-RGN !",
        "_UM-PANEL-RGN @ 1 1 2 24 RGN-SUB _UM-A-RGN !",
        "_UM-PANEL-RGN @ 4 1 2 24 RGN-SUB _UM-B-RGN !",
        # Keep the complete canonical extents while clipping A at the panel's
        # right edge and B at its bottom edge through ordinary RGN ancestry.
        "_UM-PANEL-RGN @ RGN-ROW 1+",
        "_UM-PANEL-RGN @ RGN-COL _UM-PANEL-RGN @ RGN-W + 4 -",
        "2 12 _UM-A-RGN @ RGN-BOUNDS!",
        "_UM-PANEL-RGN @ RGN-ROW _UM-PANEL-RGN @ RGN-H + 1 -",
        "_UM-PANEL-RGN @ RGN-COL 1+ 3 24 _UM-B-RGN @ RGN-BOUNDS!",
        "_UM-A-RGN @ _UM-A-BUF 64 TXTA-NEW _UM-A !",
        "_UM-B-RGN @ _UM-B-BUF 64 TXTA-NEW _UM-B !",
        "_UM-A @ TXTA-INSTANCE@ DUP 0<> _UM-ASSERT",
        "_UM-B @ TXTA-INSTANCE@ DUP 0<> _UM-ASSERT <> _UM-ASSERT",
        'S" nested alpha" _UM-A @ TXTA-SET-TEXT',
        'S" nested beta" _UM-B @ TXTA-SET-TEXT',
        "_UM-PANEL WDG-T-CANVAS _UM-PANEL-RGN @ ' _UM-PANEL-DRAW ' _UM-HANDLE WDG-INIT",
        "_UM-OTHER-WDG WDG-T-CANVAS _UM-OTHER-RGN @ ' _UM-OTHER-DRAW ' _UM-HANDLE WDG-INIT",
        "_UM-PANEL _UM-MOUNT @ UTUI-WIDGET-SET",
        "_UM-OTHER-WDG _UM-OTHER @ UTUI-WIDGET-SET",
        "_UM-A @ TXTA-GENUINE? _UM-ASSERT",
        "_UM-SOURCE @ _UTUI-MC-SOURCE _UTUI-MCS-GENERATION@ _UTUI-MC-GENERATION-VALID? _UM-ASSERT",
        "_UM-PANEL _UTUI-MC-ROOT-SOURCE? _UTUI-MC-S-OK = _UM-ASSERT _UM-ASSERT",
        "-1 _UTUI-PROJ-ATTACHED ! 0 _UM-REVERSE ! 0 _UM-OMIT-B !",
        "_UM-FULL _UM-STACK",
        "_UM-A @ _UTUI-MC-ASSOCIATE _UTUI-MC-S-OK = _UM-ASSERT",
        "_UM-STATUS @ _UTUI-MC-S-OK = _UM-ASSERT",
        "_UTUI-MC-COUNT @ 2 = _UM-ASSERT",
        "_UM-A @ _UM-RELATION DUP 0<> _UM-ASSERT",
        "DUP _UTUI-MCR-INSTANCE@ _UM-A @ TXTA-INSTANCE@ = _UM-ASSERT",
        "DUP _UTUI-MCR-SOURCE@ _UM-SOURCE @ = _UM-ASSERT",
        "DUP _UTUI-MCR-ROOT-KEY@ DUP _UM-KA ! 0<> _UM-ASSERT",
        "_UTUI-MCR-GENERATION@ DUP _UM-G0 ! _UTUI-MC-GENERATION-VALID? _UM-ASSERT",
        "_UM-B @ _UM-RELATION DUP 0<> _UM-ASSERT",
        "DUP _UTUI-MCR-INSTANCE@ _UM-B @ TXTA-INSTANCE@ = _UM-ASSERT",
        "DUP _UTUI-MCR-SOURCE@ _UM-SOURCE @ = _UM-ASSERT",
        "DUP _UTUI-MCR-ROOT-KEY@ DUP _UM-KB ! _UM-KA @ U> _UM-ASSERT",
        "_UTUI-MCR-GENERATION@ _UM-G0 @ = _UM-ASSERT",
        "_UM-PANEL-RGN @ RGN-ROW _UM-PANEL-RGN @ RGN-COL SCR-GET CELL-CP@ 35 = _UM-ASSERT",
        # The generic snapshot now freezes both nested canonical textareas;
        # the custom panel canvas is still only ordinary CELL/residual paint.
        "_UM-CAPTURE _UM-STACK",
        "_UM-CSTATUS @ UCSN-S-OK = _UM-ASSERT",
        "_UM-COUNT @ 2 = _UM-ASSERT _UM-USED @ 0> _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-SOURCE-INDEX@ _UM-SOURCE @ = _UM-ASSERT",
        "_UM-D1 UCSN-DESCRIPTOR-SOURCE-INDEX@ _UM-SOURCE @ = _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-SOURCE-GENERATION@ _UM-G0 @ = _UM-ASSERT",
        "_UM-D1 UCSN-DESCRIPTOR-SOURCE-GENERATION@ _UM-G0 @ = _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-ROOT-KEY@ _UM-KA @ = _UM-ASSERT",
        "_UM-D1 UCSN-DESCRIPTOR-ROOT-KEY@ _UM-KB @ = _UM-ASSERT",
        "_UM-D0 _UM-NATIVE UCSN-DESCRIPTOR-NATIVE DROP _UM-ENTRY-A !",
        "_UM-D1 _UM-NATIVE UCSN-DESCRIPTOR-NATIVE DROP _UM-ENTRY-B !",
        "_UM-ENTRY-A @ USCOL-TEXT-FIRST USCOL-ITEM-TEXT@ S\" nested alpha\" STR-STR= _UM-ASSERT",
        "_UM-ENTRY-B @ USCOL-TEXT-FIRST USCOL-ITEM-TEXT@ S\" nested beta\" STR-STR= _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-ROW@ _UM-A-RGN @ RGN-ROW = _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-COLUMN@ _UM-A-RGN @ RGN-COL = _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-HEIGHT@ 2 = _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-WIDTH@ 12 = _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-CLIP-WIDTH@ 4 = _UM-ASSERT",
        "_UM-D1 UCSN-DESCRIPTOR-HEIGHT@ 3 = _UM-ASSERT",
        "_UM-D1 UCSN-DESCRIPTOR-CLIP-HEIGHT@ 1 = _UM-ASSERT",
        "_UM-PANEL-RGN @ RGN-ROW _UM-PANEL-RGN @ RGN-COL SCR-GET CELL-CP@ 35 = _UM-ASSERT",
        # Save/disown/restore must transfer, not duplicate, the heap ledger.
        "_UM-CTX @ UCTX-SAVE UCTX-LIVE-DISOWN",
        "0 UCTX-LIVE? _UM-ASSERT _UTUI-MC-HEAD @ 0= _UM-ASSERT",
        "_UTUI-MC-COUNT @ 0= _UM-ASSERT",
        "_UM-CTX @ UCTX-RESTORE _UM-CTX @ UCTX-LIVE? _UM-ASSERT",
        "_UTUI-MC-COUNT @ 2 = _UM-ASSERT _UM-CAPTURE",
        "_UM-CSTATUS @ UCSN-S-OK = _UM-ASSERT _UM-COUNT @ 2 = _UM-ASSERT _UM-STACK",
        # Draw order is not identity order.
        "-1 _UM-REVERSE ! _UM-FULL _UM-STATUS @ _UTUI-MC-S-OK = _UM-ASSERT",
        "_UM-A @ _UM-RELATION _UTUI-MCR-ROOT-KEY@ _UM-KA @ = _UM-ASSERT",
        "_UM-B @ _UM-RELATION _UTUI-MCR-ROOT-KEY@ _UM-KB @ = _UM-ASSERT",
        "_UTUI-MC-COUNT @ 2 = _UM-ASSERT _UM-STACK",
        # A real partial-row draw updates A without retiring unseen B.
        'S" alpha partial" _UM-A @ TXTA-SET-TEXT',
        "_UM-ENTRY-A @ USCOL-TEXT-FIRST USCOL-ITEM-TEXT@ S\" nested alpha\" STR-STR= _UM-ASSERT",
        "_UM-PARTIAL _UM-STATUS @ _UTUI-MC-S-OK = _UM-ASSERT",
        "_UTUI-MC-COUNT @ 2 = _UM-ASSERT",
        "_UM-A @ _UM-RELATION _UTUI-MCR-ROOT-KEY@ _UM-KA @ = _UM-ASSERT",
        "_UM-B @ _UM-RELATION _UTUI-MCR-ROOT-KEY@ _UM-KB @ = _UM-ASSERT",
        "_UM-CAPTURE _UM-CSTATUS @ UCSN-S-OK = _UM-ASSERT",
        "_UM-D0 _UM-NATIVE UCSN-DESCRIPTOR-NATIVE DROP _UM-ENTRY-A !",
        "_UM-ENTRY-A @ USCOL-TEXT-FIRST USCOL-ITEM-TEXT@ S\" alpha partial\" STR-STR= _UM-ASSERT _UM-STACK",
        # A complete scan retires an omitted child; reappearance gets a new key.
        "0 _UM-REVERSE ! -1 _UM-OMIT-B ! _UM-FULL",
        "_UM-STATUS @ _UTUI-MC-S-OK = _UM-ASSERT _UTUI-MC-COUNT @ 1 = _UM-ASSERT",
        "_UM-A @ _UM-RELATION _UTUI-MCR-ROOT-KEY@ _UM-KA @ = _UM-ASSERT",
        "_UM-B @ _UM-RELATION 0= _UM-ASSERT",
        "_UM-CAPTURE _UM-CSTATUS @ UCSN-S-OK = _UM-ASSERT",
        "_UM-COUNT @ 1 = _UM-ASSERT _UM-STACK",
        "0 _UM-OMIT-B ! _UM-FULL _UTUI-MC-COUNT @ 2 = _UM-ASSERT",
        "_UM-B @ _UM-RELATION DUP 0<> _UM-ASSERT",
        "DUP _UTUI-MCR-ROOT-KEY@ DUP _UM-KB2 ! _UM-KB @ U> _UM-ASSERT",
        "_UTUI-MCR-GENERATION@ _UM-G0 @ = _UM-ASSERT",
        "_UM-CAPTURE _UM-CSTATUS @ UCSN-S-OK = _UM-ASSERT",
        "_UM-COUNT @ 2 = _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-ROOT-KEY@ _UM-KA @ = _UM-ASSERT",
        "_UM-D1 UCSN-DESCRIPTOR-ROOT-KEY@ _UM-KB2 @ = _UM-ASSERT _UM-STACK",
        # Detach fences borrowed pointers immediately; reattach changes generation.
        "0 _UM-MOUNT @ UTUI-WIDGET-SET _UTUI-MC-COUNT @ 0= _UM-ASSERT",
        "_UM-PANEL _UM-MOUNT @ UTUI-WIDGET-SET _UM-FULL",
        "_UM-STATUS @ _UTUI-MC-S-OK = _UM-ASSERT _UTUI-MC-COUNT @ 2 = _UM-ASSERT",
        "_UM-A @ _UM-RELATION DUP _UTUI-MCR-GENERATION@ DUP _UM-G1 !",
        "_UM-G0 @ <> _UM-ASSERT _UTUI-MCR-ROOT-KEY@ 0<> _UM-ASSERT",
        "_UM-B @ _UM-RELATION _UTUI-MCR-GENERATION@ _UM-G1 @ = _UM-ASSERT",
        "_UM-CAPTURE _UM-CSTATUS @ UCSN-S-OK = _UM-ASSERT",
        "_UM-COUNT @ 2 = _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-SOURCE-GENERATION@ _UM-G1 @ = _UM-ASSERT",
        "_UM-D1 UCSN-DESCRIPTOR-SOURCE-GENERATION@ _UM-G1 @ = _UM-ASSERT",
        # Every caller bank is rejected before mutation when it aliases a
        # nested TXTA source, relation record, ancestor RGN, or live UCTX.
        "_UM-A-BUF 64 _UM-CAPTURE-AT",
        "_UM-CSTATUS @ UCSN-S-INVALID = _UM-ASSERT",
        "_UM-COUNT @ 0= _UM-ASSERT _UM-USED @ 0= _UM-ASSERT",
        "_UM-A-BUF C@ 97 = _UM-ASSERT",
        "_UTUI-MC-HEAD @ DUP _UM-FIND-R ! _UTUI-MC-REL-SIZE _UM-CAPTURE-AT",
        "_UM-CSTATUS @ UCSN-S-INVALID = _UM-ASSERT",
        "_UTUI-MC-HEAD @ _UM-FIND-R @ = _UM-ASSERT",
        "_UM-PANEL-RGN @ RGN-SIZE _UM-CAPTURE-AT",
        "_UM-CSTATUS @ UCSN-S-INVALID = _UM-ASSERT",
        "_UM-PANEL-RGN @ RGN-W 0> _UM-ASSERT",
        # Revalidation scans every caller-mounted widget while associating a
        # nested relation, including unrelated non-collection widget headers.
        "_UM-OTHER-WDG WDG-HEADER-SIZE _UM-CAPTURE-AT",
        "_UM-CSTATUS @ UCSN-S-INVALID = _UM-ASSERT",
        "_UM-OTHER-WDG WDG-TYPE WDG-T-CANVAS = _UM-ASSERT",
        "_UM-CTX @ 2048 _UM-CAPTURE-AT",
        "_UM-CSTATUS @ UCSN-S-INVALID = _UM-ASSERT",
        "_UM-CTX @ UCTX-LIVE? _UM-ASSERT",
        # Generation identity is equality-only: signed wrap values remain live.
        "-2 _UM-SOURCE @ _UTUI-MC-SOURCE _UTUI-MCS-GENERATION!",
        "_UM-A @ _UM-RELATION _UTUI-MCR-O-GENERATION + -2 SWAP !",
        "_UM-B @ _UM-RELATION _UTUI-MCR-O-GENERATION + -2 SWAP !",
        "_UM-CAPTURE _UM-CSTATUS @ UCSN-S-OK = _UM-ASSERT",
        "_UM-COUNT @ 2 = _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-SOURCE-GENERATION@ -2 = _UM-ASSERT",
        "_UM-D1 UCSN-DESCRIPTOR-SOURCE-GENERATION@ -2 = _UM-ASSERT",
        "_UM-G1 @ _UM-SOURCE @ _UTUI-MC-SOURCE _UTUI-MCS-GENERATION!",
        "_UM-A @ _UM-RELATION _UTUI-MCR-O-GENERATION + _UM-G1 @ SWAP !",
        "_UM-B @ _UM-RELATION _UTUI-MCR-O-GENERATION + _UM-G1 @ SWAP !",
        "_UM-CAPTURE _UM-CSTATUS @ UCSN-S-OK = _UM-ASSERT _UM-STACK",
        "0 _UTUI-PROJ-ATTACHED ! UTUI-DETACH",
        "_UM-CTX @ UCTX-SAVE UCTX-LIVE-DISOWN _UM-CTX @ UCTX-FREE",
        "_UM-A @ TXTA-FREE _UM-B @ TXTA-FREE",
        "_UM-A-RGN @ RGN-FREE _UM-B-RGN @ RGN-FREE",
        "_UM-PANEL-RGN @ RGN-FREE _UM-OTHER-RGN @ RGN-FREE",
        "_UM-DOC-RGN @ RGN-FREE _UM-SCR @ SCR-FREE",
        "HEAP-FREE-BYTES _UM-HEAP @ = _UM-ASSERT",
        "_UM-STACK",
        '_UM-FAILS @ 0= IF ." MOUNT RELATION PASS " ELSE ." MOUNT RELATION FAIL " THEN _UM-CHECKS @ . _UM-FAILS @ . CR',
    ]


def test_mounted_canonical_relations_follow_full_partial_and_uctx_lifecycle():
    output = _run_forth(_mounted_relation_program())
    summary = re.search(r"MOUNT RELATION PASS\s+(\d+)\s+0", output)
    assert summary, output[-10000:]
    assert int(summary.group(1)) >= 100


def _mixed_mounted_collection_program() -> list[str]:
    """Freeze one ordinary mounted TEXT_AREA and TEXT_GRID together."""

    return [
        "VARIABLE _MG-FAILS", "VARIABLE _MG-CHECKS", "VARIABLE _MG-DEPTH",
        "VARIABLE _MG-HEAP", "VARIABLE _MG-SCR", "VARIABLE _MG-DOC-RGN",
        "VARIABLE _MG-MOUNT", "VARIABLE _MG-SOURCE", "VARIABLE _MG-PANEL-RGN",
        "VARIABLE _MG-AREA-RGN", "VARIABLE _MG-GRID-RGN",
        "VARIABLE _MG-AREA", "VARIABLE _MG-GRID", "VARIABLE _MG-REVERSE",
        "VARIABLE _MG-STATUS", "VARIABLE _MG-MODEL-U",
        "VARIABLE _MG-CAP-A", "VARIABLE _MG-CAP-U",
        "VARIABLE _MG-CSTATUS", "VARIABLE _MG-COUNT", "VARIABLE _MG-USED",
        "VARIABLE _MG-REL-W", "VARIABLE _MG-REL-R", "VARIABLE _MG-REL-N",
        "VARIABLE _MG-KA", "VARIABLE _MG-KG",
        "VARIABLE _MG-ENTRY-A", "VARIABLE _MG-ENTRY-G",
        "CREATE _MG-PANEL-MEM WDG-HEADER-SIZE 7 + ALLOT",
        "_MG-PANEL-MEM 7 + -8 AND CONSTANT _MG-PANEL",
        "CREATE _MG-AREA-BUF 64 ALLOT",
        "CREATE _MG-MODEL-MEM 512 7 + ALLOT",
        "CREATE _MG-BUILDER-MEM USCOL-BUILDER-SIZE 7 + ALLOT",
        "CREATE _MG-VALIDATION-MEM 256 7 + ALLOT",
        "CREATE _MG-WORK-MEM 768 7 + ALLOT",
        "CREATE _MG-DESCRIPTORS-MEM 2 UCSN-DESCRIPTOR-BANK-BYTES 7 + ALLOT",
        "CREATE _MG-NATIVE-MEM 1024 7 + ALLOT",
        "CREATE _MG-SUMMARY-MEM USCOL-SUMMARY-SIZE 7 + ALLOT",
        ': _MG-ASSERT 1 _MG-CHECKS +! 0= IF 1 _MG-FAILS +! ." MIXED ASSERT " _MG-CHECKS @ . CR THEN ;',
        ": _MG-STACK DEPTH _MG-DEPTH @ = _MG-ASSERT ;",
        ": _MG-BUILDER _MG-BUILDER-MEM 7 + -8 AND ;",
        ": _MG-VALIDATION _MG-VALIDATION-MEM 7 + -8 AND ;",
        ": _MG-WORK _MG-WORK-MEM 7 + -8 AND ;",
        ": _MG-DESCRIPTORS _MG-DESCRIPTORS-MEM 7 + -8 AND ;",
        ": _MG-NATIVE _MG-NATIVE-MEM 7 + -8 AND ;",
        ": _MG-MODEL _MG-MODEL-MEM 7 + -8 AND ;",
        ": _MG-SUMMARY _MG-SUMMARY-MEM 7 + -8 AND ;",
        ": _MG-D0 _MG-DESCRIPTORS ;",
        ": _MG-D1 _MG-DESCRIPTORS UCSN-DESCRIPTOR-SIZE + ;",
        ": _MG-OK USCOL-S-OK = _MG-ASSERT ;",
        ": _MG-BUILD-GRID ( -- )",
        "  _MG-MODEL 512 _MG-BUILDER USCOL-BUILDER-INIT _MG-OK",
        "  USCOL-F-TEXT-GRID 700 0 0 2 12 3 _MG-BUILDER",
        "    USCOL-TEXT-BEGIN _MG-OK",
        "  USCOL-CONTENT-READ-ONLY 1 1 0 0 1 1 _MG-BUILDER",
        "    USCOL-TEXT-SHAPE _MG-OK",
        "  101 0 0 0 _MG-BUILDER USCOL-TEXT-POSITIONS _MG-OK",
        '  101 0 0 1 1 USCOL-ROLE-CONTENT USCOL-ITEM-CURRENT S" grid cell"',
        "    _MG-BUILDER USCOL-TEXT-ITEM _MG-OK",
        "  _MG-BUILDER USCOL-TEXT-END _MG-OK",
        "  _MG-BUILDER USCOL-BUILDER-FINISH",
        "    SWAP _MG-MODEL-U ! USCOL-S-OK = _MG-ASSERT ;",
        ": _MG-CAPTURE-AT ( native-a native-u -- )",
        "  _MG-CAP-U ! _MG-CAP-A !",
        "  _MG-BUILDER _MG-VALIDATION 256 _MG-WORK 768",
        "  _MG-DESCRIPTORS 2 UCSN-DESCRIPTOR-BANK-BYTES",
        "  _MG-CAP-A @ _MG-CAP-U @ UCSN-CAPTURE",
        "  _MG-CSTATUS ! _MG-USED ! _MG-COUNT ! ;",
        ": _MG-CAPTURE _MG-NATIVE 1024 _MG-CAPTURE-AT ;",
        ": _MG-HANDLE ( event widget -- consumed? ) 2DROP 0 ;",
        ": _MG-PANEL-DRAW ( widget -- )",
        "  DROP _MG-REVERSE @ IF _MG-GRID @ WDG-DRAW _MG-AREA @ WDG-DRAW",
        "  ELSE _MG-AREA @ WDG-DRAW _MG-GRID @ WDG-DRAW THEN ;",
        ": _MG-FULL-BODY UTUI-PAINT ;",
        ": _MG-FULL _MG-MOUNT @ UIDL-DIRTY!",
        "  ['] _MG-FULL-BODY UTUI-DRAW-OBSERVE _MG-STATUS ! ;",
        ": _MG-RELATION ( widget -- relation|0 )",
        "  _MG-REL-W ! _UTUI-MC-HEAD @ _MG-REL-R ! _UTUI-MC-COUNT @ _MG-REL-N !",
        "  BEGIN _MG-REL-N @ WHILE",
        "    _MG-REL-R @ DUP 0= IF DROP 0 EXIT THEN",
        "    DUP _UTUI-MCR-WIDGET@ _MG-REL-W @ = IF EXIT THEN",
        "    _UTUI-MCR-NEXT@ _MG-REL-R ! -1 _MG-REL-N +!",
        "  REPEAT 0 ;",
        "0 _MG-FAILS ! 0 _MG-CHECKS ! DEPTH _MG-DEPTH !",
        "HEAP-FREE-BYTES _MG-HEAP !",
        "80 24 SCR-NEW DUP _MG-SCR ! SCR-USE",
        "0 0 24 80 RGN-NEW _MG-DOC-RGN !",
        'S" <uidl><region id=mount/></uidl>" _MG-DOC-RGN @ UTUI-LOAD _MG-ASSERT',
        'S" mount" UTUI-BY-ID DUP _MG-MOUNT ! DUP 0<> _MG-ASSERT',
        "UIDL-ELEM-INDEX? _MG-ASSERT _MG-SOURCE !",
        "_MG-MOUNT @ UTUI-ELEM-RGN RGN-NEW _MG-PANEL-RGN !",
        "_MG-PANEL-RGN @ 0 0 2 16 RGN-SUB _MG-AREA-RGN !",
        "_MG-PANEL-RGN @ 3 0 2 12 RGN-SUB _MG-GRID-RGN !",
        "_MG-AREA-RGN @ _MG-AREA-BUF 64 TXTA-NEW _MG-AREA !",
        "_MG-GRID-RGN @ TGRID-NEW _MG-GRID !",
        "_MG-AREA @ TXTA-INSTANCE@ _MG-GRID @ TGRID-INSTANCE@ = _MG-ASSERT",
        'S" text area" _MG-AREA @ TXTA-SET-TEXT',
        "_MG-BUILD-GRID _MG-MODEL-U @ 0> _MG-ASSERT",
        "_MG-MODEL _MG-MODEL-U @ _MG-VALIDATION 256 _MG-SUMMARY _MG-GRID @",
        "  TGRID-BIND _MG-OK",
        "_MG-PANEL WDG-T-CANVAS _MG-PANEL-RGN @",
        "  ' _MG-PANEL-DRAW ' _MG-HANDLE WDG-INIT",
        "_MG-PANEL _MG-MOUNT @ UTUI-WIDGET-SET",
        "_MG-AREA @ _UTUI-MC-GENUINE-COLLECTION? _MG-ASSERT",
        "_MG-GRID @ _UTUI-MC-GENUINE-COLLECTION? _MG-ASSERT",
        "-1 _UTUI-PROJ-ATTACHED ! 0 _MG-REVERSE ! _MG-FULL _MG-STACK",
        "_MG-STATUS @ _UTUI-MC-S-OK = _MG-ASSERT",
        "_UTUI-MC-COUNT @ 2 = _MG-ASSERT",
        "_MG-AREA @ _MG-RELATION DUP 0<> _MG-ASSERT",
        "DUP _UTUI-MCR-KIND@ USCOL-F-TEXT-AREA = _MG-ASSERT",
        "DUP _UTUI-MCR-INSTANCE@ _MG-AREA @ TXTA-INSTANCE@ = _MG-ASSERT",
        "_UTUI-MCR-ROOT-KEY@ DUP _MG-KA ! 0<> _MG-ASSERT",
        "_MG-GRID @ _MG-RELATION DUP 0<> _MG-ASSERT",
        "DUP _UTUI-MCR-KIND@ USCOL-F-TEXT-GRID = _MG-ASSERT",
        "DUP _UTUI-MCR-INSTANCE@ _MG-GRID @ TGRID-INSTANCE@ = _MG-ASSERT",
        "_UTUI-MCR-ROOT-KEY@ DUP _MG-KG ! 0<> _MG-ASSERT",
        "_MG-KA @ _MG-KG @ <> _MG-ASSERT",
        "_MG-AREA @ _MG-RELATION _MG-GRID @ _MG-RELATION <> _MG-ASSERT",
        # Reversing ordinary child draw order must not cross-wire equal
        # per-family instance tokens or assign new semantic root keys.
        "-1 _MG-REVERSE ! _MG-FULL _MG-STATUS @ _UTUI-MC-S-OK = _MG-ASSERT",
        "_UTUI-MC-COUNT @ 2 = _MG-ASSERT",
        "_MG-AREA @ _MG-RELATION DUP _UTUI-MCR-KIND@",
        "  USCOL-F-TEXT-AREA = _MG-ASSERT _UTUI-MCR-ROOT-KEY@",
        "  _MG-KA @ = _MG-ASSERT",
        "_MG-GRID @ _MG-RELATION DUP _UTUI-MCR-KIND@",
        "  USCOL-F-TEXT-GRID = _MG-ASSERT _UTUI-MCR-ROOT-KEY@",
        "  _MG-KG @ = _MG-ASSERT",
        "_MG-STACK _MG-CAPTURE _MG-STACK",
        "_MG-CSTATUS @ UCSN-S-OK = _MG-ASSERT",
        "_MG-COUNT @ 2 = _MG-ASSERT _MG-USED @ 0> _MG-ASSERT",
        "_MG-D0 UCSN-DESCRIPTOR-FAMILY@ USCOL-F-TEXT-AREA = _MG-ASSERT",
        "_MG-D1 UCSN-DESCRIPTOR-FAMILY@ USCOL-F-TEXT-GRID = _MG-ASSERT",
        "_MG-D0 UCSN-DESCRIPTOR-ROOT-KEY@ _MG-KA @ = _MG-ASSERT",
        "_MG-D1 UCSN-DESCRIPTOR-ROOT-KEY@ _MG-KG @ = _MG-ASSERT",
        "_MG-D0 _MG-NATIVE UCSN-DESCRIPTOR-NATIVE DROP _MG-ENTRY-A !",
        "_MG-D1 _MG-NATIVE UCSN-DESCRIPTOR-NATIVE DROP _MG-ENTRY-G !",
        "_MG-ENTRY-A @ USCOL-TEXT-FIRST USCOL-ITEM-TEXT@",
        '  S" text area" STR-STR= _MG-ASSERT',
        "_MG-ENTRY-G @ USCOL-TEXT-FIRST USCOL-ITEM-TEXT@",
        '  S" grid cell" STR-STR= _MG-ASSERT',
        "_MG-ENTRY-G @ USCOL-ENTRY-KEY@ _MG-KG @ = _MG-ASSERT",
        "_MG-MODEL USCOL-ENTRY-KEY@ 700 = _MG-ASSERT _MG-STACK",
        # Every caller bank is rejected before mutation when it aliases the
        # grid module, the bound model, or the live widget descriptor.
        "_TGRID-W 8 _MG-CAPTURE-AT",
        "_MG-CSTATUS @ UCSN-S-INVALID = _MG-ASSERT _MG-COUNT @ 0= _MG-ASSERT",
        "_MG-MODEL _MG-MODEL-U @ _MG-CAPTURE-AT",
        "_MG-CSTATUS @ UCSN-S-INVALID = _MG-ASSERT",
        "_MG-MODEL USCOL-ENTRY-FAMILY@ USCOL-F-TEXT-GRID = _MG-ASSERT",
        "_MG-MODEL USCOL-ENTRY-KEY@ 700 = _MG-ASSERT",
        "_MG-GRID @ _TGRID-DESC-SIZE _MG-CAPTURE-AT",
        "_MG-CSTATUS @ UCSN-S-INVALID = _MG-ASSERT",
        "_MG-GRID @ TGRID-INSTANCE@ 0<> _MG-ASSERT _MG-STACK",
        "0 _MG-MOUNT @ UTUI-WIDGET-SET 0 _UTUI-PROJ-ATTACHED ! UTUI-DETACH",
        "_MG-AREA @ TXTA-FREE _MG-GRID @ TGRID-FREE",
        "_MG-AREA-RGN @ RGN-FREE _MG-GRID-RGN @ RGN-FREE",
        "_MG-PANEL-RGN @ RGN-FREE _MG-DOC-RGN @ RGN-FREE",
        "_MG-SCR @ SCR-FREE HEAP-FREE-BYTES _MG-HEAP @ = _MG-ASSERT",
        "_MG-STACK",
        '_MG-FAILS @ 0= IF ." MIXED COLLECTION PASS " ELSE ." MIXED COLLECTION FAIL " THEN _MG-CHECKS @ . _MG-FAILS @ . CR',
    ]


def test_mounted_textarea_and_textgrid_share_one_generic_collection_path():
    output = _run_forth(_mixed_mounted_collection_program())
    summary = re.search(r"MIXED COLLECTION PASS\s+(\d+)\s+0", output)
    assert summary, output[-10000:]
    assert int(summary.group(1)) >= 35


def _refused_root_program() -> list[str]:
    """Leave out only the root whose own widget cannot publish it."""

    return [
        "VARIABLE _RR-FAILS", "VARIABLE _RR-CHECKS", "VARIABLE _RR-DEPTH",
        "VARIABLE _RR-HEAP", "VARIABLE _RR-SCR", "VARIABLE _RR-DOC-RGN",
        "VARIABLE _RR-MOUNT", "VARIABLE _RR-PANEL-RGN",
        "VARIABLE _RR-AREA-RGN", "VARIABLE _RR-GRID-RGN",
        "VARIABLE _RR-AREA", "VARIABLE _RR-GRID",
        "VARIABLE _RR-STATUS", "VARIABLE _RR-MODEL-U", "VARIABLE _RR-SAVED",
        "VARIABLE _RR-CAP-U", "VARIABLE _RR-CSTATUS",
        "VARIABLE _RR-COUNT", "VARIABLE _RR-USED",
        "VARIABLE _RR-AREA-U", "VARIABLE _RR-GRID-U",
        "CREATE _RR-PANEL-MEM WDG-HEADER-SIZE 7 + ALLOT",
        "_RR-PANEL-MEM 7 + -8 AND CONSTANT _RR-PANEL",
        "CREATE _RR-AREA-BUF 64 ALLOT",
        "CREATE _RR-MODEL-MEM 512 7 + ALLOT",
        "CREATE _RR-BUILDER-MEM USCOL-BUILDER-SIZE 7 + ALLOT",
        "CREATE _RR-VALIDATION-MEM 256 7 + ALLOT",
        "CREATE _RR-WORK-MEM 768 7 + ALLOT",
        "CREATE _RR-DESCRIPTORS-MEM 2 UCSN-DESCRIPTOR-BANK-BYTES 7 + ALLOT",
        "CREATE _RR-NATIVE-MEM 1024 7 + ALLOT",
        "CREATE _RR-SUMMARY-MEM USCOL-SUMMARY-SIZE 7 + ALLOT",
        ': _RR-ASSERT 1 _RR-CHECKS +! 0= IF 1 _RR-FAILS +! ." REFUSED ASSERT " _RR-CHECKS @ . CR THEN ;',
        ": _RR-STACK DEPTH _RR-DEPTH @ = _RR-ASSERT ;",
        ": _RR-BUILDER _RR-BUILDER-MEM 7 + -8 AND ;",
        ": _RR-VALIDATION _RR-VALIDATION-MEM 7 + -8 AND ;",
        ": _RR-WORK _RR-WORK-MEM 7 + -8 AND ;",
        ": _RR-DESCRIPTORS _RR-DESCRIPTORS-MEM 7 + -8 AND ;",
        ": _RR-NATIVE _RR-NATIVE-MEM 7 + -8 AND ;",
        ": _RR-MODEL _RR-MODEL-MEM 7 + -8 AND ;",
        ": _RR-SUMMARY _RR-SUMMARY-MEM 7 + -8 AND ;",
        ": _RR-D0 _RR-DESCRIPTORS ;",
        ": _RR-D1 _RR-DESCRIPTORS UCSN-DESCRIPTOR-SIZE + ;",
        ": _RR-OK USCOL-S-OK = _RR-ASSERT ;",
        ": _RR-BUILD-GRID ( -- )",
        "  _RR-MODEL 512 _RR-BUILDER USCOL-BUILDER-INIT _RR-OK",
        "  USCOL-F-TEXT-GRID 700 0 0 2 12 3 _RR-BUILDER",
        "    USCOL-TEXT-BEGIN _RR-OK",
        "  USCOL-CONTENT-READ-ONLY 1 1 0 0 1 1 _RR-BUILDER",
        "    USCOL-TEXT-SHAPE _RR-OK",
        "  101 0 0 0 _RR-BUILDER USCOL-TEXT-POSITIONS _RR-OK",
        '  101 0 0 1 1 USCOL-ROLE-CONTENT USCOL-ITEM-CURRENT S" grid cell"',
        "    _RR-BUILDER USCOL-TEXT-ITEM _RR-OK",
        "  _RR-BUILDER USCOL-TEXT-END _RR-OK",
        "  _RR-BUILDER USCOL-BUILDER-FINISH",
        "    SWAP _RR-MODEL-U ! USCOL-S-OK = _RR-ASSERT ;",
        # The bound grid model is caller-owned.  One byte that is not UTF-8
        # makes the grid's copied entry fail deep validation.
        ": _RR-GRID-TEXT ( -- address ) _RR-MODEL USCOL-TEXT-FIRST USCOL-ITEM-TEXT@ DROP ;",
        ": _RR-BREAK-GRID _RR-GRID-TEXT DUP C@ _RR-SAVED ! 255 SWAP C! ;",
        ": _RR-MEND-GRID _RR-SAVED @ _RR-GRID-TEXT C! ;",
        # A gutter as wide as the text area leaves it no text column to show.
        ": _RR-GUTTER ( line# row width widget -- ) 2DROP 2DROP ;",
        ": _RR-HIDE-AREA ['] _RR-GUTTER 16 _RR-AREA @ TXTA-GUTTER! ;",
        ": _RR-SHOW-AREA 0 0 _RR-AREA @ TXTA-GUTTER! ;",
        ": _RR-CAPTURE-U ( native-u -- )",
        "  _RR-CAP-U ! _RR-NATIVE 1024 165 FILL",
        "  _RR-BUILDER _RR-VALIDATION 256 _RR-WORK 768",
        "  _RR-DESCRIPTORS 2 UCSN-DESCRIPTOR-BANK-BYTES",
        "  _RR-NATIVE _RR-CAP-U @ UCSN-CAPTURE",
        "  _RR-CSTATUS ! _RR-USED ! _RR-COUNT ! ;",
        ": _RR-CAPTURE 1024 _RR-CAPTURE-U ;",
        # Nothing of a refused root survives: every native byte past USED is
        # either the caller's untouched fill or cleared.
        ": _RR-TAIL-CLEAN? ( -- flag )",
        "  -1 1024 _RR-USED @ ?DO _RR-NATIVE I + C@ DUP 0= SWAP 165 = OR AND LOOP ;",
        ": _RR-FROZEN ( -- status )",
        "  _RR-VALIDATION 256 _RR-WORK 768",
        "  _RR-DESCRIPTORS _RR-COUNT @ UCSN-DESCRIPTOR-BANK-BYTES",
        "  _RR-NATIVE _RR-USED @ UCSN-FROZEN-VALIDATE ;",
        ": _RR-ONLY ( family -- )",
        "  _RR-CSTATUS @ UCSN-S-OK = _RR-ASSERT _RR-COUNT @ 1 = _RR-ASSERT",
        "  _RR-D0 UCSN-DESCRIPTOR-FAMILY@ = _RR-ASSERT",
        "  _RR-D0 UCSN-DESCRIPTOR-NATIVE-OFFSET@ 0= _RR-ASSERT",
        "  _RR-D0 UCSN-DESCRIPTOR-ENTRY-BYTES@ _RR-USED @ = _RR-ASSERT",
        "  _RR-TAIL-CLEAN? _RR-ASSERT _RR-FROZEN UCSN-S-OK = _RR-ASSERT ;",
        ": _RR-BOTH ( -- )",
        "  _RR-CSTATUS @ UCSN-S-OK = _RR-ASSERT _RR-COUNT @ 2 = _RR-ASSERT",
        "  _RR-D0 UCSN-DESCRIPTOR-FAMILY@ USCOL-F-TEXT-AREA = _RR-ASSERT",
        "  _RR-D1 UCSN-DESCRIPTOR-FAMILY@ USCOL-F-TEXT-GRID = _RR-ASSERT",
        "  _RR-FROZEN UCSN-S-OK = _RR-ASSERT ;",
        ": _RR-HANDLE ( event widget -- consumed? ) 2DROP 0 ;",
        ": _RR-PANEL-DRAW ( widget -- ) DROP _RR-AREA @ WDG-DRAW _RR-GRID @ WDG-DRAW ;",
        ": _RR-FULL-BODY UTUI-PAINT ;",
        ": _RR-FULL _RR-MOUNT @ UIDL-DIRTY!",
        "  ['] _RR-FULL-BODY UTUI-DRAW-OBSERVE _RR-STATUS ! ;",
        "0 _RR-FAILS ! 0 _RR-CHECKS ! DEPTH _RR-DEPTH !",
        "HEAP-FREE-BYTES _RR-HEAP !",
        "80 24 SCR-NEW DUP _RR-SCR ! SCR-USE",
        "0 0 24 80 RGN-NEW _RR-DOC-RGN !",
        'S" <uidl><region id=mount/></uidl>" _RR-DOC-RGN @ UTUI-LOAD _RR-ASSERT',
        'S" mount" UTUI-BY-ID DUP _RR-MOUNT ! 0<> _RR-ASSERT',
        "_RR-MOUNT @ UTUI-ELEM-RGN RGN-NEW _RR-PANEL-RGN !",
        "_RR-PANEL-RGN @ 0 0 2 16 RGN-SUB _RR-AREA-RGN !",
        "_RR-PANEL-RGN @ 3 0 2 12 RGN-SUB _RR-GRID-RGN !",
        "_RR-AREA-RGN @ _RR-AREA-BUF 64 TXTA-NEW _RR-AREA !",
        "_RR-GRID-RGN @ TGRID-NEW _RR-GRID !",
        'S" text area" _RR-AREA @ TXTA-SET-TEXT',
        "_RR-BUILD-GRID",
        "_RR-MODEL _RR-MODEL-U @ _RR-VALIDATION 256 _RR-SUMMARY _RR-GRID @",
        "  TGRID-BIND _RR-OK",
        "_RR-PANEL WDG-T-CANVAS _RR-PANEL-RGN @",
        "  ' _RR-PANEL-DRAW ' _RR-HANDLE WDG-INIT",
        "_RR-PANEL _RR-MOUNT @ UTUI-WIDGET-SET",
        "-1 _UTUI-PROJ-ATTACHED ! _RR-FULL _RR-STACK",
        "_RR-STATUS @ _UTUI-MC-S-OK = _RR-ASSERT _UTUI-MC-COUNT @ 2 = _RR-ASSERT",
        "_RR-CAPTURE _RR-BOTH",
        "_RR-D0 UCSN-DESCRIPTOR-ENTRY-BYTES@ _RR-AREA-U !",
        "_RR-D1 UCSN-DESCRIPTOR-ENTRY-BYTES@ _RR-GRID-U ! _RR-STACK",
        # A root whose own entry is refused is left out; its neighbour stays.
        "_RR-BREAK-GRID _RR-FULL _RR-CAPTURE USCOL-F-TEXT-AREA _RR-ONLY _RR-STACK",
        "_RR-MEND-GRID _RR-FULL _RR-CAPTURE _RR-BOTH _RR-STACK",
        # A root with nothing to show is left out the same way.
        "_RR-HIDE-AREA _RR-FULL _RR-CAPTURE USCOL-F-TEXT-GRID _RR-ONLY _RR-STACK",
        # With every root left out the snapshot is still whole, and empty.
        "_RR-BREAK-GRID _RR-FULL _RR-CAPTURE",
        "_RR-CSTATUS @ UCSN-S-OK = _RR-ASSERT _RR-COUNT @ 0= _RR-ASSERT",
        "_RR-USED @ 0= _RR-ASSERT _RR-TAIL-CLEAN? _RR-ASSERT _RR-STACK",
        "_RR-MEND-GRID _RR-SHOW-AREA _RR-FULL _RR-CAPTURE _RR-BOTH _RR-STACK",
        # Running out of the caller's native bank remains the snapshot's
        # refusal: it names no root that could be left out.
        "_RR-AREA-U @ _RR-GRID-U @ + 8 - _RR-CAPTURE-U",
        "_RR-CSTATUS @ UCSN-S-CAPACITY = _RR-ASSERT",
        "_RR-COUNT @ 0= _RR-ASSERT _RR-USED @ 0= _RR-ASSERT _RR-STACK",
        "0 _RR-MOUNT @ UTUI-WIDGET-SET 0 _UTUI-PROJ-ATTACHED ! UTUI-DETACH",
        "_RR-AREA @ TXTA-FREE _RR-GRID @ TGRID-FREE",
        "_RR-AREA-RGN @ RGN-FREE _RR-GRID-RGN @ RGN-FREE",
        "_RR-PANEL-RGN @ RGN-FREE _RR-DOC-RGN @ RGN-FREE",
        "_RR-SCR @ SCR-FREE HEAP-FREE-BYTES _RR-HEAP @ = _RR-ASSERT",
        "_RR-STACK",
        '_RR-FAILS @ 0= IF ." REFUSED ROOT PASS " ELSE ." REFUSED ROOT FAIL " THEN _RR-CHECKS @ . _RR-FAILS @ . CR',
    ]


def test_a_root_its_widget_cannot_publish_falls_back_alone():
    output = _run_forth(_refused_root_program())
    summary = re.search(r"REFUSED ROOT PASS\s+(\d+)\s+0", output)
    assert summary, output[-10000:]
    assert int(summary.group(1)) >= 40


def _tabset_collection_program() -> list[str]:
    """Freeze authored and caller-mounted TABSETs through ordinary UIDL."""

    return [
        "VARIABLE _AT-FAILS", "VARIABLE _AT-CHECKS", "VARIABLE _AT-DEPTH",
        "VARIABLE _AT-HEAP", "VARIABLE _AT-SCR", "VARIABLE _AT-DOC-RGN",
        "VARIABLE _AT-AUTH", "VARIABLE _AT-AUTH-0", "VARIABLE _AT-AUTH-1",
        "VARIABLE _AT-BAD-TYPE", "VARIABLE _AT-BAD-LABEL",
        "VARIABLE _AT-MOUNT", "VARIABLE _AT-AUTH-SOURCE",
        "VARIABLE _AT-MOUNT-SOURCE", "VARIABLE _AT-MOUNT-RGN",
        "VARIABLE _AT-WIDGET", "VARIABLE _AT-CONTENT-0",
        "VARIABLE _AT-CONTENT-1", "VARIABLE _AT-LABEL-A",
        "VARIABLE _AT-LABEL-U", "VARIABLE _AT-DRAW-STATUS",
        "VARIABLE _AT-CSTATUS", "VARIABLE _AT-COUNT", "VARIABLE _AT-USED",
        "VARIABLE _AT-CAP-A", "VARIABLE _AT-CAP-U",
        "VARIABLE _AT-REL-W", "VARIABLE _AT-REL-R", "VARIABLE _AT-REL-N",
        "VARIABLE _AT-MOUNT-KEY", "VARIABLE _AT-MOUNT-GENERATION",
        "VARIABLE _AT-ENTRY-A", "VARIABLE _AT-ENTRY-M",
        "VARIABLE _AT-A0", "VARIABLE _AT-A1", "VARIABLE _AT-M0",
        "VARIABLE _AT-M1",
        "CREATE _AT-BUILDER-MEM USCOL-BUILDER-SIZE 7 + ALLOT",
        "CREATE _AT-VALIDATION-MEM 256 7 + ALLOT",
        "CREATE _AT-WORK-MEM 1024 7 + ALLOT",
        "CREATE _AT-DESCRIPTORS-MEM 2 UCSN-DESCRIPTOR-BANK-BYTES 7 + ALLOT",
        "CREATE _AT-NATIVE-MEM 2048 7 + ALLOT",
        ': _AT-ASSERT 1 _AT-CHECKS +! 0= IF 1 _AT-FAILS +! ." TABSET ASSERT " _AT-CHECKS @ . CR THEN ;',
        ": _AT-STACK DEPTH _AT-DEPTH @ = _AT-ASSERT ;",
        ": _AT-BUILDER _AT-BUILDER-MEM 7 + -8 AND ;",
        ": _AT-VALIDATION _AT-VALIDATION-MEM 7 + -8 AND ;",
        ": _AT-WORK _AT-WORK-MEM 7 + -8 AND ;",
        ": _AT-DESCRIPTORS _AT-DESCRIPTORS-MEM 7 + -8 AND ;",
        ": _AT-NATIVE _AT-NATIVE-MEM 7 + -8 AND ;",
        ": _AT-D0 _AT-DESCRIPTORS ;",
        ": _AT-D1 _AT-DESCRIPTORS UCSN-DESCRIPTOR-SIZE + ;",
        # TAB-ADD borrows its label, and every interpreted S" reuses one
        # buffer, so the mounted labels are compiled strings that stay put.
        ': _AT-MOUNTED-ALPHA S" Mounted Alpha" ;',
        ': _AT-MOUNTED-BETA S" Mounted Beta" ;',
        ": _AT-INDEX ( elem -- index )",
        "  UIDL-ELEM-INDEX? 0= IF DROP -1 THEN ;",
        ": _AT-CAPTURE-AT ( native-a native-u -- )",
        "  _AT-CAP-U ! _AT-CAP-A !",
        "  _AT-BUILDER _AT-VALIDATION 256 _AT-WORK 1024",
        "  _AT-DESCRIPTORS 2 UCSN-DESCRIPTOR-BANK-BYTES",
        "  _AT-CAP-A @ _AT-CAP-U @ UCSN-CAPTURE",
        "  _AT-CSTATUS ! _AT-USED ! _AT-COUNT ! ;",
        ": _AT-CAPTURE _AT-NATIVE 2048 _AT-CAPTURE-AT ;",
        ": _AT-FULL-BODY UTUI-PAINT ;",
        ": _AT-FULL _AT-MOUNT @ UIDL-DIRTY!",
        "  ['] _AT-FULL-BODY UTUI-DRAW-OBSERVE _AT-DRAW-STATUS ! ;",
        ": _AT-RELATION ( widget -- relation|0 )",
        "  _AT-REL-W ! _UTUI-MC-HEAD @ _AT-REL-R !",
        "  _UTUI-MC-COUNT @ _AT-REL-N !",
        "  BEGIN _AT-REL-N @ WHILE",
        "    _AT-REL-R @ DUP 0= IF DROP 0 EXIT THEN",
        "    DUP _UTUI-MCR-WIDGET@ _AT-REL-W @ = IF EXIT THEN",
        "    _UTUI-MCR-NEXT@ _AT-REL-R ! -1 _AT-REL-N +!",
        "  REPEAT 0 ;",
        "0 _AT-FAILS ! 0 _AT-CHECKS ! DEPTH _AT-DEPTH !",
        "HEAP-FREE-BYTES _AT-HEAP !",
        "80 24 SCR-NEW DUP _AT-SCR ! SCR-USE",
        "0 0 24 80 RGN-NEW _AT-DOC-RGN !",
        # Side by side, every root is on screen. Stacked, the authored tabs
        # took the whole height and pushed the other three below it.
        'S" <uidl arrange=flex><tabs id=auth><tab id=auth-a label=Alpha key=Alt+A/><tab id=auth-b label=Beta key=Alt+B/></tabs><tabs id=bad-type><tab label=Good/><label text=oops/></tabs><tabs id=bad-label><tab/></tabs><region id=mount/></uidl>" _AT-DOC-RGN @ UTUI-LOAD _AT-ASSERT',
        'S" auth" UTUI-BY-ID DUP _AT-AUTH ! DUP 0<> _AT-ASSERT',
        "DUP _AT-INDEX DUP _AT-AUTH-SOURCE ! 0>= _AT-ASSERT DROP",
        'S" auth-a" UTUI-BY-ID DUP _AT-AUTH-0 ! 0<> _AT-ASSERT',
        'S" auth-b" UTUI-BY-ID DUP _AT-AUTH-1 ! 0<> _AT-ASSERT',
        'S" bad-type" UTUI-BY-ID DUP _AT-BAD-TYPE ! 0<> _AT-ASSERT',
        'S" bad-label" UTUI-BY-ID DUP _AT-BAD-LABEL ! 0<> _AT-ASSERT',
        'S" mount" UTUI-BY-ID DUP _AT-MOUNT ! DUP 0<> _AT-ASSERT',
        "DUP _AT-INDEX DUP _AT-MOUNT-SOURCE ! 0>= _AT-ASSERT DROP",
        "99 _AT-AUTH @ UTUI-TAB-SELECT",
        "_AT-AUTH @ _UTUI-TABS-ACTIVE@ 1 = _AT-ASSERT",
        "_AT-MOUNT @ UTUI-ELEM-RGN RGN-NEW _AT-MOUNT-RGN !",
        "_AT-MOUNT-RGN @ 2 TAB-NEW-CAP DUP _AT-WIDGET ! 0<> _AT-ASSERT",
        "_AT-MOUNTED-ALPHA 2DUP _AT-LABEL-U ! _AT-LABEL-A !",
        "  _AT-WIDGET @ TAB-ADD DUP _AT-CONTENT-0 ! 0<> _AT-ASSERT",
        "_AT-MOUNTED-BETA _AT-WIDGET @ TAB-ADD",
        "  DUP _AT-CONTENT-1 ! 0<> _AT-ASSERT",
        "1 _AT-WIDGET @ TAB-SELECT",
        "_AT-WIDGET @ _AT-MOUNT @ UTUI-WIDGET-SET",
        "-1 _UTUI-PROJ-ATTACHED ! _AT-FULL _AT-STACK",
        "_AT-DRAW-STATUS @ _UTUI-MC-S-OK = _AT-ASSERT",
        "_UTUI-MC-COUNT @ 1 = _AT-ASSERT",
        "_AT-WIDGET @ _AT-RELATION DUP 0<> _AT-ASSERT",
        "DUP _UTUI-MCR-KIND@ USCOL-F-TABSET = _AT-ASSERT",
        "DUP _UTUI-MCR-INSTANCE@ _AT-WIDGET @ TAB-INSTANCE@ = _AT-ASSERT",
        "DUP _UTUI-MCR-SOURCE@ _AT-MOUNT-SOURCE @ = _AT-ASSERT",
        "DUP _UTUI-MCR-ROOT-KEY@ DUP _AT-MOUNT-KEY ! 0<> _AT-ASSERT",
        "_UTUI-MCR-GENERATION@ DUP _AT-MOUNT-GENERATION !",
        "  _UTUI-MC-GENERATION-VALID? _AT-ASSERT",
        "_AT-CAPTURE _AT-STACK",
        "_AT-CSTATUS @ UCSN-S-OK = _AT-ASSERT",
        # The two malformed authored roots remain ordinary residual paint;
        # neither contributes a partial semantic TABSET.
        "_AT-COUNT @ 2 = _AT-ASSERT _AT-USED @ 0> _AT-ASSERT",
        "_AT-D0 UCSN-DESCRIPTOR-SOURCE-INDEX@",
        "  _AT-AUTH-SOURCE @ = _AT-ASSERT",
        "_AT-D1 UCSN-DESCRIPTOR-SOURCE-INDEX@",
        "  _AT-MOUNT-SOURCE @ = _AT-ASSERT",
        "_AT-D0 UCSN-DESCRIPTOR-SOURCE-GENERATION@ 0= _AT-ASSERT",
        "_AT-D0 UCSN-DESCRIPTOR-ROOT-KEY@ 1 = _AT-ASSERT",
        "_AT-D1 UCSN-DESCRIPTOR-SOURCE-GENERATION@",
        "  _AT-MOUNT-GENERATION @ = _AT-ASSERT",
        "_AT-D1 UCSN-DESCRIPTOR-ROOT-KEY@ _AT-MOUNT-KEY @ = _AT-ASSERT",
        "_AT-D0 UCSN-DESCRIPTOR-FAMILY@ USCOL-F-TABSET = _AT-ASSERT",
        "_AT-D1 UCSN-DESCRIPTOR-FAMILY@ USCOL-F-TABSET = _AT-ASSERT",
        "_AT-D0 UCSN-DESCRIPTOR-HEIGHT@ 2 = _AT-ASSERT",
        "_AT-D1 UCSN-DESCRIPTOR-HEIGHT@ 2 = _AT-ASSERT",
        "_AT-D0 UCSN-DESCRIPTOR-WIDTH@",
        "  _AT-AUTH @ _UTUI-SIDECAR _UTUI-SC-W@ = _AT-ASSERT",
        "_AT-D1 UCSN-DESCRIPTOR-WIDTH@ _AT-MOUNT-RGN @ RGN-W = _AT-ASSERT",
        "_AT-D0 _AT-NATIVE UCSN-DESCRIPTOR-NATIVE DROP _AT-ENTRY-A !",
        "_AT-D1 _AT-NATIVE UCSN-DESCRIPTOR-NATIVE DROP _AT-ENTRY-M !",
        "_AT-ENTRY-A @ USCOL-TABSET-COUNT@ 2 = _AT-ASSERT",
        "_AT-ENTRY-M @ USCOL-TABSET-COUNT@ 2 = _AT-ASSERT",
        "_AT-ENTRY-A @ USCOL-TABSET-FIRST DUP _AT-A0 !",
        "  USCOL-TAB-NEXT _AT-A1 !",
        "_AT-ENTRY-M @ USCOL-TABSET-FIRST DUP _AT-M0 !",
        "  USCOL-TAB-NEXT _AT-M1 !",
        "_AT-A0 @ USCOL-TAB-KEY@ _AT-AUTH-0 @ _AT-INDEX 1+ = _AT-ASSERT",
        "_AT-A1 @ USCOL-TAB-KEY@ _AT-AUTH-1 @ _AT-INDEX 1+ = _AT-ASSERT",
        "_AT-A0 @ USCOL-TAB-ORDER@ 0= _AT-ASSERT",
        "_AT-A1 @ USCOL-TAB-ORDER@ 1 = _AT-ASSERT",
        "_AT-A0 @ USCOL-TAB-STATE@ USCOL-STATE-SELECTED AND 0= _AT-ASSERT",
        "_AT-A1 @ USCOL-TAB-STATE@ USCOL-STATE-SELECTED AND 0<> _AT-ASSERT",
        '_AT-A0 @ USCOL-TAB-LABEL@ S" Alpha" STR-STR= _AT-ASSERT',
        '_AT-A1 @ USCOL-TAB-LABEL@ S" Beta" STR-STR= _AT-ASSERT',
        '_AT-A0 @ USCOL-TAB-SHORTCUT@ S" Alt+A" STR-STR= _AT-ASSERT',
        '_AT-A1 @ USCOL-TAB-SHORTCUT@ S" Alt+B" STR-STR= _AT-ASSERT',
        "_AT-M0 @ USCOL-TAB-KEY@ 0 _AT-WIDGET @ TAB-KEY@ = _AT-ASSERT",
        "_AT-M1 @ USCOL-TAB-KEY@ 1 _AT-WIDGET @ TAB-KEY@ = _AT-ASSERT",
        "_AT-M0 @ USCOL-TAB-ORDER@ 0= _AT-ASSERT",
        "_AT-M1 @ USCOL-TAB-ORDER@ 1 = _AT-ASSERT",
        "_AT-M0 @ USCOL-TAB-STATE@ USCOL-STATE-SELECTED AND 0= _AT-ASSERT",
        "_AT-M1 @ USCOL-TAB-STATE@ USCOL-STATE-SELECTED AND 0<> _AT-ASSERT",
        '_AT-M0 @ USCOL-TAB-LABEL@ S" Mounted Alpha" STR-STR= _AT-ASSERT',
        '_AT-M1 @ USCOL-TAB-LABEL@ S" Mounted Beta" STR-STR= _AT-ASSERT',
        "_AT-M0 @ USCOL-TAB-SHORTCUT-BYTES@ 0= _AT-ASSERT",
        "_AT-M1 @ USCOL-TAB-SHORTCUT-BYTES@ 0= _AT-ASSERT _AT-STACK",
        # Every inactive output bank remains caller-owned, but it may not
        # alias direct inline state or any live canonical widget authority.
        "_AT-AUTH @ _UTUI-SIDECAR _UTUI-SC-WPTR@ DUP @ 1 = _AT-ASSERT",
        "8 _AT-CAPTURE-AT",
        "_AT-CSTATUS @ UCSN-S-INVALID = _AT-ASSERT",
        "_AT-AUTH @ _UTUI-TABS-ACTIVE@ 1 = _AT-ASSERT",
        "_AT-WIDGET @ _TAB-O-TABS + @",
        "  _AT-WIDGET @ _TAB-O-ENTRY-BYTES + @ _AT-CAPTURE-AT",
        "_AT-CSTATUS @ UCSN-S-INVALID = _AT-ASSERT",
        "0 _AT-WIDGET @ TAB-KEY@ 0<> _AT-ASSERT",
        "_AT-LABEL-A @ _AT-LABEL-U @ _AT-CAPTURE-AT",
        "_AT-CSTATUS @ UCSN-S-INVALID = _AT-ASSERT",
        "_AT-LABEL-A @ C@ 77 = _AT-ASSERT _AT-STACK",
        "0 _AT-MOUNT @ UTUI-WIDGET-SET 0 _UTUI-PROJ-ATTACHED ! UTUI-DETACH",
        "_AT-WIDGET @ TAB-FREE",
        "_AT-CONTENT-0 @ RGN-FREE _AT-CONTENT-1 @ RGN-FREE",
        "_AT-MOUNT-RGN @ RGN-FREE _AT-DOC-RGN @ RGN-FREE",
        "_AT-SCR @ SCR-FREE HEAP-FREE-BYTES _AT-HEAP @ = _AT-ASSERT",
        "_AT-STACK",
        '_AT-FAILS @ 0= IF ." TABSET COLLECTION PASS " ELSE ." TABSET COLLECTION FAIL " THEN _AT-CHECKS @ . _AT-FAILS @ . CR',
    ]


def test_authored_and_mounted_tabs_share_generic_tabset_capture():
    output = _run_forth(_tabset_collection_program())
    summary = re.search(r"TABSET COLLECTION PASS\s+(\d+)\s+0", output)
    assert summary, output[-10000:]
    assert int(summary.group(1)) >= 55


def _media_collection_program() -> list[str]:
    """A <media> element is captured as the text area or document it shows,
    and only then."""

    import qoi_codec

    picture = qoi_codec.encode([[(8 * x, 12 * y, 7, 255) for x in range(30)] for y in range(20)])
    picture_bytes = " ".join(f"{byte} C," for byte in picture)
    markdown = b"# Notes\n\nSome *text* here.\n\n## List\n\n- one\n- two\n"
    markdown_bytes = " ".join(f"{byte} C," for byte in markdown)
    return [
        "VARIABLE _UM-FAILS", "VARIABLE _UM-CHECKS", "VARIABLE _UM-DEPTH",
        "VARIABLE _UM-RGN", "VARIABLE _UM-V",
        "VARIABLE _UM-EM", "VARIABLE _UM-ET", "VARIABLE _UM-WM", "VARIABLE _UM-EL",
        "VARIABLE _UM-COUNT", "VARIABLE _UM-USED", "VARIABLE _UM-STATUS",
        f"CREATE _UM-QOI {picture_bytes}",
        f"{len(picture)} CONSTANT _UM-QOI-U",
        f"CREATE _UM-MD {markdown_bytes}",
        f"{len(markdown)} CONSTANT _UM-MD-U",
        "VARIABLE _UM-BLOCK",
        # Compiled strings persist; an interpreted S" is overwritten by the next.
        ': _UM-NOTES S" hello media" ;',
        "CREATE _UM-BIN 0 C, 1 C, 2 C, 3 C,",
        "CREATE _UM-BUILDER-MEM USCOL-BUILDER-SIZE 7 + ALLOT",
        "CREATE _UM-VALIDATION-MEM 256 7 + ALLOT",
        "CREATE _UM-WORK-MEM 896 7 + ALLOT",
        "CREATE _UM-DESCRIPTORS-MEM 2 UCSN-DESCRIPTOR-BANK-BYTES 7 + ALLOT",
        "CREATE _UM-NATIVE-MEM 2048 7 + ALLOT",
        ": _UM-BUILDER _UM-BUILDER-MEM 7 + -8 AND ;",
        ": _UM-VALIDATION _UM-VALIDATION-MEM 7 + -8 AND ;",
        ": _UM-WORK _UM-WORK-MEM 7 + -8 AND ;",
        ": _UM-DESCRIPTORS _UM-DESCRIPTORS-MEM 7 + -8 AND ;",
        ": _UM-NATIVE _UM-NATIVE-MEM 7 + -8 AND ;",
        ': _UM-ASSERT 1 _UM-CHECKS +! 0= IF 1 _UM-FAILS +! ." MEDIA ASSERT " _UM-CHECKS @ . CR THEN ;',
        ": _UM-STACK DEPTH _UM-DEPTH @ = _UM-ASSERT ;",
        ": _UM-D0 _UM-DESCRIPTORS ;",
        ": _UM-D1 _UM-DESCRIPTORS UCSN-DESCRIPTOR-SIZE + ;",
        ": _UM-INDEX ( elem -- index ) UIDL-ELEM-INDEX? 0= IF DROP -1 THEN ;",
        ": _UM-CAPTURE ( native-a native-u -- )",
        "  >R >R _UM-BUILDER _UM-VALIDATION 256 _UM-WORK 896",
        "  _UM-DESCRIPTORS 2 UCSN-DESCRIPTOR-BANK-BYTES R> R> UCSN-CAPTURE",
        "  _UM-STATUS ! _UM-USED ! _UM-COUNT ! ;",
        ": _UM-ENTRY ( descriptor -- entry ) _UM-NATIVE UCSN-DESCRIPTOR-NATIVE DROP ;",
        ": _UM-PUT ( a u path-a path-u -- )",
        "  2DUP _UM-V @ VFS-CREATE 0= IF -101 THROW THEN",
        "  VFS-FF-WRITE _UM-V @ VFS-OPEN? ?DUP IF THROW THEN",
        "  DUP >R VFS-WRITE-EXACT IF -102 THROW THEN R> VFS-CLOSE ;",
        ": _UM-OPEN ( path-a path-u -- ior ) _UM-V @ _UM-WM @ MEDIA-OPEN-VFS",
        "  _UM-EM @ UIDL-DIRTY! ;",
        ": _UM-SERVICE ( -- passes ) 0 BEGIN UTUI-SERVICE WHILE 1+ REPEAT ;",
        "0 _UM-FAILS ! 0 _UM-CHECKS ! DEPTH _UM-DEPTH !",
        "80 24 SCR-NEW SCR-USE",
        "0 0 24 80 RGN-NEW _UM-RGN !",
        "524288 A-XMEM ARENA-NEW IF -1 THROW THEN",
        "VFS-RAM-BINDING 0 VFS-NEW ?DUP IF THROW THEN _UM-V !",
        '_UM-NOTES S" /notes.txt" _UM-PUT',
        '_UM-BIN 4 S" /data.bin" _UM-PUT',
        '_UM-QOI _UM-QOI-U S" /logo.qoi" _UM-PUT',
        '_UM-MD _UM-MD-U S" /notes.md" _UM-PUT',
        # An authored visual rep shows its file from the place the document
        # is read from: here a writable place over the volume's root.
        ': _UM-PLACE ( vfs -- place ) S" um" PLACES-VOLUME THROW TUCK PVOL-ATTACH THROW',
        '  >R S" um" S" /" PLACE-WRITABLE R> PLACES-DECLARE THROW',
        "  PLSET-NEW THROW >R PLACE-WRITABLE SWAP R> PLSET-GRANT THROW ;",
        "_UM-V @ _UM-PLACE UTUI-FILES!",
        'S" <uidl><region arrange=flex><media id=m/><textarea id=t/>'
        "<media id=logo><rep modality=visual src='/logo.qoi' text=Logo/></media>"
        '</region></uidl>" _UM-RGN @ UTUI-LOAD _UM-ASSERT',
        'S" m" UTUI-BY-ID DUP _UM-EM ! UTUI-WIDGET@ DUP _UM-WM ! 0<> _UM-ASSERT',
        "_UM-WM @ WDG-TYPE WDG-T-MEDIA = _UM-ASSERT",
        "_UM-WM @ MEDIA-VIEW@ MEDIA-V-NONE = _UM-ASSERT",
        'S" t" UTUI-BY-ID DUP _UM-ET ! UTUI-WIDGET@ S" beta" ROT TXTA-SET-TEXT',
        'S" logo" UTUI-BY-ID DUP _UM-EL ! UTUI-WIDGET@',
        "  DUP MEDIA-VIEW@ MEDIA-V-PICTURE = _UM-ASSERT",
        '  MEDIA-PICTURE@ _PICT-O-ALT-A + 2@ SWAP S" Logo" STR-STR= _UM-ASSERT',
        # Text: the media element's own text area is a TEXT_AREA collection.
        'S" /notes.txt" _UM-OPEN 0= _UM-ASSERT',
        "UTUI-PAINT _UM-STACK",
        "_UM-NATIVE 2048 _UM-CAPTURE",
        "_UM-STATUS @ UCSN-S-OK = _UM-ASSERT",
        "_UM-COUNT @ 2 = _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-SOURCE-INDEX@ _UM-EM @ _UM-INDEX = _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-SOURCE-GENERATION@ 0= _UM-ASSERT",
        "_UM-D0 _UM-ENTRY USCOL-ENTRY-FAMILY@ USCOL-F-TEXT-AREA = _UM-ASSERT",
        '_UM-D0 _UM-ENTRY USCOL-TEXT-FIRST USCOL-ITEM-TEXT@ S" hello media" STR-STR= _UM-ASSERT',
        "_UM-D1 UCSN-DESCRIPTOR-SOURCE-INDEX@ _UM-ET @ _UM-INDEX = _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-WIDTH@ _UM-EM @ _UTUI-SIDECAR _UTUI-SC-W@ = _UM-ASSERT",
        # A bank over the media descriptor, which leads to that text area,
        # is refused and the descriptor is untouched.
        "_UM-WM @ _MEDIA-DESC-SIZE _UM-CAPTURE",
        "_UM-STATUS @ UCSN-S-INVALID = _UM-ASSERT",
        "_UM-WM @ MEDIA-VIEW@ MEDIA-V-TEXT = _UM-ASSERT",
        "_UM-WM @ WDG-TYPE WDG-T-MEDIA = _UM-ASSERT",
        # A document: the media element's document view is a DOCUMENT
        # collection with the blocks it shows.
        'S" /notes.md" _UM-OPEN 0= _UM-ASSERT',
        "_UM-WM @ MEDIA-VIEW@ MEDIA-V-DOCUMENT = _UM-ASSERT",
        "UTUI-PAINT _UM-STACK",
        "_UM-NATIVE 2048 _UM-CAPTURE",
        "_UM-STATUS @ UCSN-S-OK = _UM-ASSERT",
        "_UM-COUNT @ 2 = _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-SOURCE-INDEX@ _UM-EM @ _UM-INDEX = _UM-ASSERT",
        "_UM-D0 _UM-ENTRY USCOL-ENTRY-FAMILY@ USCOL-F-DOCUMENT = _UM-ASSERT",
        "_UM-D0 _UM-ENTRY USCOL-DOC-BLOCK-COUNT@ 5 = _UM-ASSERT",
        "_UM-D0 _UM-ENTRY USCOL-DOC-FIRST-BLOCK _UM-BLOCK !",
        "_UM-BLOCK @ USCOL-BLOCK-KEY@ 1 = _UM-ASSERT",
        "_UM-BLOCK @ USCOL-BLOCK-KIND@ DOC-B-HEADING = _UM-ASSERT",
        "_UM-BLOCK @ USCOL-BLOCK-LEVEL@ 1 = _UM-ASSERT",
        '_UM-BLOCK @ USCOL-BLOCK-TEXT@ S" Notes" STR-STR= _UM-ASSERT',
        "_UM-D1 UCSN-DESCRIPTOR-SOURCE-INDEX@ _UM-ET @ _UM-INDEX = _UM-ASSERT",
        # Banks over the document view, its document, or a block's content
        # that the capture reads are refused.
        "_UM-WM @ MEDIA-DOCUMENT@ _DOCV-DESC-SIZE _UM-CAPTURE",
        "_UM-STATUS @ UCSN-S-INVALID = _UM-ASSERT",
        "_UM-WM @ MEDIA-DOCUMENT@ DOCV-DOCUMENT@ DOC-SIZE _UM-CAPTURE",
        "_UM-STATUS @ UCSN-S-INVALID = _UM-ASSERT",
        "0 _UM-WM @ MEDIA-DOCUMENT@ DOCV-DOCUMENT@ DOC-KEPT DUP 0<> _UM-ASSERT",
        "DUP _DCT.BYTES @ _UM-CAPTURE",
        "_UM-STATUS @ UCSN-S-INVALID = _UM-ASSERT",
        "_UM-WM @ MEDIA-VIEW@ MEDIA-V-DOCUMENT = _UM-ASSERT",
        "_UM-STACK",
        # Contents: the document's contents' tree is an ITEM_VIEW of its
        # entries, a TREE whose second entry is under the first; banks
        # over the tree, its open entries, the entries' next siblings, or
        # the document's contents are refused.
        "_UM-WM @ _MEDIA-SHOW-CONTENTS _UM-ASSERT",
        "_UM-WM @ MEDIA-VIEW@ MEDIA-V-CONTENTS = _UM-ASSERT",
        "_UM-EM @ UIDL-DIRTY! UTUI-PAINT _UM-STACK",
        "_UM-NATIVE 2048 _UM-CAPTURE",
        "_UM-STATUS @ UCSN-S-OK = _UM-ASSERT",
        "_UM-COUNT @ 2 = _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-SOURCE-INDEX@ _UM-EM @ _UM-INDEX = _UM-ASSERT",
        "_UM-D0 _UM-ENTRY USCOL-ENTRY-FAMILY@ USCOL-F-ITEM-VIEW = _UM-ASSERT",
        "_UM-D0 _UM-ENTRY USCOL-IV-ROLE@ USCOL-IV-TREE = _UM-ASSERT",
        "_UM-D0 _UM-ENTRY USCOL-IV-ITEM-COUNT@ 2 = _UM-ASSERT",
        "_UM-D0 _UM-ENTRY USCOL-IV-FIRST-ITEM _UM-BLOCK !",
        "_UM-BLOCK @ USCOL-VI-KEY@ 1 = _UM-ASSERT",
        "_UM-BLOCK @ USCOL-VI-PARENT@ 0= _UM-ASSERT",
        "_UM-BLOCK @ USCOL-VI-DEPTH@ 0= _UM-ASSERT",
        "_UM-BLOCK @ USCOL-VI-STATE@",
        "  USCOL-IV-SELECTED USCOL-IV-EXPANDABLE OR USCOL-IV-EXPANDED OR = _UM-ASSERT",
        '_UM-BLOCK @ USCOL-VI-FIRST-FIELD USCOL-FIELD-TEXT@ S" Notes" STR-STR= _UM-ASSERT',
        "_UM-BLOCK @ USCOL-VI-NEXT _UM-BLOCK !",
        "_UM-BLOCK @ USCOL-VI-KEY@ 2 = _UM-ASSERT",
        "_UM-BLOCK @ USCOL-VI-PARENT@ 1 = _UM-ASSERT",
        "_UM-BLOCK @ USCOL-VI-DEPTH@ 1 = _UM-ASSERT",
        "_UM-BLOCK @ USCOL-VI-STATE@ 0= _UM-ASSERT",
        '_UM-BLOCK @ USCOL-VI-FIRST-FIELD USCOL-FIELD-TEXT@ S" List" STR-STR= _UM-ASSERT',
        "_UM-D1 UCSN-DESCRIPTOR-SOURCE-INDEX@ _UM-ET @ _UM-INDEX = _UM-ASSERT",
        "_UM-WM @ MEDIA-CONTENTS@ _TREE-DESC-SZ _UM-CAPTURE",
        "_UM-STATUS @ UCSN-S-INVALID = _UM-ASSERT",
        "_UM-WM @ MEDIA-CONTENTS@ DUP _TREE-O-XA + @ SWAP _TREE-O-XCAP + @ CELLS",
        "  _UM-CAPTURE",
        "_UM-STATUS @ UCSN-S-INVALID = _UM-ASSERT",
        "_UM-WM @ _MEDIA-O-NEXT-A + @ _UM-WM @ _MEDIA-O-NEXT-N + @ CELLS _UM-CAPTURE",
        "_UM-STATUS @ UCSN-S-INVALID = _UM-ASSERT",
        "_UM-WM @ MEDIA-DOCUMENT@ DOCV-DOCUMENT@ DUP _DOC.ENTRIES-A @",
        "  SWAP _DOC.ENTRIES-CAP @ _UM-CAPTURE",
        "_UM-STATUS @ UCSN-S-INVALID = _UM-ASSERT",
        "_UM-WM @ MEDIA-VIEW@ MEDIA-V-CONTENTS = _UM-ASSERT",
        "_UM-STACK",
        # Facts are ordinary CELL paint: only the textarea is captured.
        'S" /data.bin" _UM-OPEN 0= _UM-ASSERT',
        "_UM-WM @ MEDIA-VIEW@ MEDIA-V-FACTS = _UM-ASSERT",
        "UTUI-PAINT _UM-NATIVE 2048 _UM-CAPTURE",
        "_UM-STATUS @ UCSN-S-OK = _UM-ASSERT _UM-COUNT @ 1 = _UM-ASSERT",
        "_UM-D0 UCSN-DESCRIPTOR-SOURCE-INDEX@ _UM-ET @ _UM-INDEX = _UM-ASSERT",
        # A picture decodes from the per-pass service once painted.  The
        # media widget counts the change and asks for a paint, and the paint
        # pass repaints its element, which nothing marks.
        'S" /logo.qoi" _UM-OPEN 0= _UM-ASSERT',
        # The authored logo has decoded since the first paint; this one
        # waits for its own.
        "_UM-SERVICE DROP",
        "UTUI-SERVICE 0= _UM-ASSERT",
        "UTUI-PAINT",
        "PICT-WORK? _UM-ASSERT",
        "_UM-EM @ UIDL-DIRTY? 0= _UM-ASSERT",
        "0 _UTUI-NEEDS-PAINT ! _UM-SERVICE 0> _UM-ASSERT",
        "PICT-WORK? 0= _UM-ASSERT",
        "_UM-EM @ UIDL-DIRTY? 0= _UM-ASSERT",
        "_UTUI-NEEDS-PAINT @ _UM-ASSERT _UM-EM @ _UTUI-WIDGET-MOVED? _UM-ASSERT",
        "_UM-WM @ MEDIA-PICTURE@ PICT-CELL-COPY@ PIC-STATE@ PIC-ST-READY = _UM-ASSERT",
        "UTUI-PAINT _UM-EM @ _UTUI-WIDGET-MOVED? 0= _UM-ASSERT",
        "_UM-NATIVE 2048 _UM-CAPTURE",
        "_UM-STATUS @ UCSN-S-OK = _UM-ASSERT _UM-COUNT @ 1 = _UM-ASSERT",
        "_UM-STACK",
        "UTUI-DETACH",
        "_UM-STACK",
        '_UM-FAILS @ 0= IF ." MEDIA COLLECTION PASS " ELSE ." MEDIA COLLECTION FAIL " THEN _UM-CHECKS @ . _UM-FAILS @ . CR',
    ]


def test_a_media_element_is_captured_as_the_view_it_shows():
    output = _run_forth(_media_collection_program())
    summary = re.search(r"MEDIA COLLECTION PASS\s+(\d+)\s+0", output)
    assert summary, output[-10000:]
    assert int(summary.group(1)) >= 81


def _ruha_constructor_program() -> list[str]:
    """Compile RUHA over the generic snapshots and exercise its construction."""

    # The constructor does not call host lifecycle machinery.  Minimal ABI
    # stubs keep this focused oracle below a full app-shell/Desk source load.
    host_stubs = [
        ": AHOST.HEAD ;",
        ": AHOST.UIDL-READY-XT ;",
        ": AHOST.UIDL-READY-CONTEXT 8 + ;",
        ": AHS.NEXT ;",
        ": AHS.ID 8 + ;",
        ": AHS.UCTX 16 + ;",
        ": AHS.HAS-UIDL 24 + ;",
        ": AHS.RGN 32 + ;",
        ": AHS.INST 40 + ;",
        ": AHS-CALLABLE? DROP -1 ;",
        ": AHS-VISIBLE? DROP -1 ;",
        ": AHS-OVERLAY? DROP 0 ;",
        ": AHOST-UIDL-READY! 2DROP DROP ;",
        "VARIABLE _RA-STUB-ACTIVE",
        ": ASHELL-CTX-SWITCH _RA-STUB-ACTIVE ! ;",
        ": ASHELL-ACTIVE-CTX _RA-STUB-ACTIVE @ ;",
    ]
    source = _load_forth_lines(AK / "runtime" / "instance.f") + host_stubs
    source += _load_forth_lines(AK / "tui" / "uidl-data-graphics-snapshot.f")
    source += _load_forth_lines(AK / "tui" / "uidl-menu-snapshot.f")
    source += _load_forth_lines(AK / "tui" / "uidl-status-field-snapshot.f")
    source += _load_forth_lines(AK / "tui" / "uidl-picture-snapshot.f")
    source += _load_forth_lines(AK / "tui" / "uidl-chrome-snapshot.f")
    source += _load_forth_lines(AK / "tui" / "uidl-field-snapshot.f")
    source += _load_forth_lines(AK / "tui" / "uidl-dialog-snapshot.f")
    source += _load_forth_lines(AK / "tui" / "uidl-root-facts.f")
    source += _load_forth_lines(AK / "tui" / "rich-terminal" / "frame-shadow.f")
    source += _load_forth_lines(AK / "tui" / "check-mode.f")
    source += _load_forth_lines(AK / "utils" / "memory-source.f")
    source += _load_forth_lines(
        AK / "tui" / "rich-terminal" / "uidl-hybrid-adapter.f"
    )
    source += [
        "VARIABLE _RA-FAILS", "VARIABLE _RA-CHECKS", "VARIABLE _RA-DEPTH",
        "VARIABLE _RA-CTX", "VARIABLE _RA-SCR", "VARIABLE _RA-RGN",
        "VARIABLE _RA-TEXTAREA", "VARIABLE _RA-STATUS",
        "VARIABLE _RA-SNAP", "VARIABLE _RA-SNAP1",
        "VARIABLE _RA-DIR-A", "VARIABLE _RA-DIR-U",
        "VARIABLE _RA-DESC-A", "VARIABLE _RA-DESC-U",
        "VARIABLE _RA-NATIVE-A", "VARIABLE _RA-NATIVE-U",
        "VARIABLE _RA-DESC1-A", "VARIABLE _RA-DESC1-U",
        "VARIABLE _RA-NATIVE1-A", "VARIABLE _RA-NATIVE1-U",
        "VARIABLE _RA-ENTRY",
        "CREATE _RA-COMP-DESC COMP-DESC ALLOT",
        "VARIABLE _RA-INSTANCE",
        "CREATE _RA-HOST 16 ALLOT",
        "CREATE _RA-SLOT 48 ALLOT",
        "CREATE _RA-RECORDS-MEM RUHA-RECORD-SIZE 7 + ALLOT",
        "CREATE _RA-CAPS-MEM RUHA-CAPACITY-COUNT CELLS 7 + ALLOT",
        "CREATE _RA-MEMORY-MEM MSRC-SIZE 7 + ALLOT",
        "CREATE _RA-ADAPTER-MEM RUHA-SIZE 7 + ALLOT",
        "CREATE _RA-ADAPTER2-MEM RUHA-SIZE 7 + ALLOT",
        "CREATE _RA-ADAPTER3-MEM RUHA-SIZE 7 + ALLOT",
        ": _RA-RECORDS _RA-RECORDS-MEM 7 + -8 AND ;",
        ": _RA-CAPS _RA-CAPS-MEM 7 + -8 AND ;",
        ": _RA-MEMORY _RA-MEMORY-MEM 7 + -8 AND ;",
        # Each bank takes the capacities the halves of the caller banks this
        # fixture once lent held, and every family has its bank.
        ": _RA-CAP! ( u index -- ) CELLS _RA-CAPS + ! ;",
        "UMSN-RECORD-SIZE 0 _RA-CAP! 64 1 _RA-CAP!",
        "UCSN-DESCRIPTOR-SIZE 2 _RA-CAP! 512 3 _RA-CAP!",
        "UDGSN-DESCRIPTOR-SIZE 4 _RA-CAP! 512 5 _RA-CAP!",
        "USFSN-DESCRIPTOR-SIZE 6 _RA-CAP! USF-HEADER-SIZE 7 _RA-CAP!",
        "UFLSN-DESCRIPTOR-SIZE 8 _RA-CAP! UFLD-HEADER-SIZE 9 _RA-CAP!",
        "UDLG-HEADER-SIZE 10 _RA-CAP!",
        # The memory source takes its blocks from the system heap; a budget of
        # what it holds now refuses any more.
        ": _RA-ALLOC ( bytes context -- addr|0 ) DROP ALLOCATE IF DROP 0 THEN ;",
        ": _RA-FREE ( addr bytes context -- ) 2DROP FREE ;",
        "' _RA-ALLOC ' _RA-FREE 0 0 _RA-MEMORY MSRC-INIT",
        ": _RA-NO-GROWTH ( -- ) _RA-MEMORY MSRC-HELD@ _RA-MEMORY MSRC.BUDGET ! ;",
        ": _RA-ADAPTER _RA-ADAPTER-MEM 7 + -8 AND ;",
        ": _RA-ADAPTER2 _RA-ADAPTER2-MEM 7 + -8 AND ;",
        ": _RA-ADAPTER3 _RA-ADAPTER3-MEM 7 + -8 AND ;",
        ': _RA-ASSERT 1 _RA-CHECKS +! 0= IF 1 _RA-FAILS +! ." RUHA ASSERT " _RA-CHECKS @ . CR THEN ;',
        ": _RA-STACK DEPTH _RA-DEPTH @ = _RA-ASSERT ;",
        ": _RA-INIT-ARGS _RA-RECORDS RUHA-RECORD-SIZE _RA-CAPS _RA-MEMORY ;",
        ": _RA-QUERY ( draw -- )",
        "  SCR-DRAW-COMPLETE",
        "  _RA-ADAPTER RUHA-SNAPSHOT-FOR@ _RA-STATUS ! _RA-SNAP !",
        "  _RA-SNAP @ RUHA-SNAPSHOT-DIRECTORY@ _RA-DIR-U ! _RA-DIR-A !",
        "  _RA-SNAP @ RUHA-SNAPSHOT-COLLECTION-DESCRIPTORS@",
        "    _RA-DESC-U ! _RA-DESC-A !",
        "  _RA-SNAP @ RUHA-SNAPSHOT-COLLECTION-NATIVE@",
        "    _RA-NATIVE-U ! _RA-NATIVE-A ! ;",
        ": _RA-FIRST-ENTRY ( -- entry )",
        "  _RA-DIR-A @ RUHA-DOCUMENT-COLLECTION-DESCRIPTOR-OFFSET@",
        "    _RA-DESC-A @ +",
        "  _RA-DIR-A @ RUHA-DOCUMENT-COLLECTION-NATIVE-OFFSET@",
        "    _RA-NATIVE-A @ + UCSN-DESCRIPTOR-NATIVE DROP ;",
        "0 _RA-FAILS ! 0 _RA-CHECKS ! DEPTH _RA-DEPTH !",
        "_RA-INIT-ARGS _RA-ADAPTER RUHA-INIT RUHA-S-OK = _RA-ASSERT",
        "_RA-STACK _RA-ADAPTER RUHA-VALID? _RA-ASSERT",
        "_RA-ADAPTER _RUHA-A.SNAP-SFIELD-DESCRIPTORS-A @ 0<> _RA-ASSERT",
        "_RA-ADAPTER _RUHA-A.SNAP-SFIELD-NATIVE-A @ 0<> _RA-ASSERT",
        "RUHA-DOCUMENT-SIZE 296 = _RA-ASSERT",
        "RUHA-SNAPSHOT-SIZE 240 = _RA-ASSERT",
        "RUHA-SIZE 1040 = _RA-ASSERT",
        # The builders lie in the block RUHA took, with the spans their
        # captures prove together with them.
        "_RA-ADAPTER _RUHA-A.COLLECTION-BUILDER _RA-ADAPTER _RUHA-A.BLOCK-A @",
        "  DUP _RA-ADAPTER _RUHA-A.BLOCK-U @ + WITHIN _RA-ASSERT",
        "_RA-ADAPTER _RUHA-A.DATA-GRAPHICS-BUILDER _RA-ADAPTER _RUHA-A.BLOCK-A @",
        "  DUP _RA-ADAPTER _RUHA-A.BLOCK-U @ + WITHIN _RA-ASSERT",
        "_RA-ADAPTER _RUHA-A.SNAP-DESCRIPTOR-BANK-U @ UCSN-DESCRIPTOR-SIZE = _RA-ASSERT",
        "_RA-ADAPTER _RUHA-A.SNAP-NATIVE-BANK-U @ 512 = _RA-ASSERT",
        # A corrupted high-bit half length must not pass by wrapping when
        # doubled back to the positive total length.
        "-1 1 RSHIFT 1+ 512 +",
        "  _RA-ADAPTER _RUHA-A.SNAP-NATIVE-BANK-U !",
        "_RA-ADAPTER RUHA-VALID? 0= _RA-ASSERT",
        "512 _RA-ADAPTER _RUHA-A.SNAP-NATIVE-BANK-U !",
        "_RA-ADAPTER RUHA-VALID? _RA-ASSERT",
        # Records that lie in RUHA's own module storage must fail before the
        # already valid adapter is cleared, and take nothing from the memory
        # source.
        "_RA-MEMORY MSRC-HELD@",
        "_RUHA-OWNED-START RUHA-RECORD-SIZE _RA-CAPS _RA-MEMORY",
        "_RA-ADAPTER2 RUHA-INIT RUHA-S-INVALID = _RA-ASSERT",
        "_RA-MEMORY MSRC-HELD@ = _RA-ASSERT",
        "_RA-ADAPTER RUHA-VALID? _RA-ASSERT _RA-STACK",
        # Exercise the complete generic capture seam with one ordinary UIDL
        # textarea.  The fake host supplies only the normal descriptor fields;
        # RUHA still attaches through the UIDL projection lifecycle.
        "_RA-ADAPTER RUHA-INSTALL RUHA-S-OK = _RA-ASSERT",
        "_RA-HOST 16 0 FILL _RA-SLOT 48 0 FILL",
        "_RA-SLOT _RA-HOST ! 77 _RA-SLOT AHS.ID !",
        "_RA-COMP-DESC COMP-DESC-INIT",
        "_RA-COMP-DESC CINST-NEW 0= _RA-ASSERT DUP _RA-INSTANCE ! _RA-SLOT AHS.INST !",
        "_RA-HOST _RA-ADAPTER RUHA-HOST-INIT RUHA-S-OK = _RA-ASSERT",
        "UCTX-ALLOC DUP _RA-CTX ! 0<> _RA-ASSERT",
        "_RA-CTX @ UCTX-CLEAR _RA-CTX @ UCTX-RESTORE",
        "_RA-CTX @ ASHELL-CTX-SWITCH",
        # Construction while a UCTX is live must reject records lent over it
        # before clearing either that authority or the already valid adapter.
        "_RA-CTX @ RUHA-RECORD-SIZE _RA-CAPS _RA-MEMORY",
        "_RA-ADAPTER3 RUHA-INIT RUHA-S-INVALID = _RA-ASSERT",
        "_RA-CTX @ UCTX-LIVE? _RA-ASSERT",
        "_RA-ADAPTER RUHA-VALID? _RA-ASSERT _RA-STACK",
        "80 24 SCR-NEW DUP _RA-SCR ! SCR-USE",
        "0 0 24 80 RGN-NEW _RA-RGN !",
        "_RA-CTX @ _RA-SLOT AHS.UCTX !",
        "-1 _RA-SLOT AHS.HAS-UIDL !",
        "_RA-RGN @ _RA-SLOT AHS.RGN !",
        'S" <uidl><textarea id=note/></uidl>" _RA-RGN @ UTUI-LOAD _RA-ASSERT',
        'S" note" UTUI-BY-ID UTUI-WIDGET@ DUP _RA-TEXTAREA ! 0<> _RA-ASSERT',
        'S" aggregate alpha" _RA-TEXTAREA @ TXTA-SET-TEXT',
        "_RA-HOST _RA-SLOT _RA-ADAPTER RUHA-AHOST-UIDL-READY",
        "  RUHA-S-OK = _RA-ASSERT",
        "UTUI-PAINT UTUI-DRAW-COMPLETE _RA-STACK",
        "1 _RA-QUERY _RA-STATUS @ RUHA-S-OK = _RA-ASSERT",
        "_RA-SNAP @ DUP _RA-SNAP1 ! RUHA-SNAPSHOT-GENERATION@ 1 = _RA-ASSERT",
        "_RA-SNAP @ RUHA-SNAPSHOT-DRAW-GENERATION@ 1 = _RA-ASSERT",
        "_RA-SNAP @ RUHA-SNAPSHOT-CONTENT-EPOCH@ 1 = _RA-ASSERT",
        "_RA-SNAP @ RUHA-SNAPSHOT-DOCUMENT-COUNT@ 1 = _RA-ASSERT",
        "_RA-DIR-U @ RUHA-DOCUMENT-SIZE = _RA-ASSERT",
        "_RA-SNAP @ RUHA-SNAPSHOT-RECORDS@ NIP 0= _RA-ASSERT",
        "_RA-SNAP @ RUHA-SNAPSHOT-TEXT@ NIP 0= _RA-ASSERT",
        "_RA-DESC-U @ UCSN-DESCRIPTOR-SIZE = _RA-ASSERT",
        "_RA-NATIVE-U @ 0> _RA-ASSERT",
        "_RA-DIR-A @ RUHA-DOCUMENT-RECORD-BYTES@ 0= _RA-ASSERT",
        "_RA-DIR-A @ RUHA-DOCUMENT-COLLECTION-DESCRIPTOR-OFFSET@ 0= _RA-ASSERT",
        "_RA-DIR-A @ RUHA-DOCUMENT-COLLECTION-DESCRIPTOR-BYTES@",
        "  UCSN-DESCRIPTOR-SIZE = _RA-ASSERT",
        "_RA-DIR-A @ RUHA-DOCUMENT-COLLECTION-NATIVE-OFFSET@ 0= _RA-ASSERT",
        "_RA-DESC-A @ _RA-DESC1-A ! _RA-DESC-U @ _RA-DESC1-U !",
        "_RA-NATIVE-A @ _RA-NATIVE1-A ! _RA-NATIVE-U @ _RA-NATIVE1-U !",
        "_RA-FIRST-ENTRY DUP _RA-ENTRY ! USCOL-ENTRY-FAMILY@",
        "  USCOL-F-TEXT-AREA = _RA-ASSERT",
        "_RA-ENTRY @ USCOL-TEXT-FIRST USCOL-ITEM-TEXT@",
        '  S" aggregate alpha" STR-STR= _RA-ASSERT',
        # A clean collection-bearing document crosses into the opposite RUHA
        # bank through the owning snapshot module's complete frozen proof.
        "2 _RA-QUERY _RA-STATUS @ RUHA-S-OK = _RA-ASSERT",
        "_RA-SNAP @ _RA-SNAP1 @ <> _RA-ASSERT",
        "_RA-SNAP @ RUHA-SNAPSHOT-GENERATION@ 2 = _RA-ASSERT",
        "_RA-SNAP @ RUHA-SNAPSHOT-CONTENT-EPOCH@ 1 = _RA-ASSERT",
        "_RA-DESC-U @ _RA-DESC1-U @ = _RA-ASSERT",
        "_RA-DESC-A @ _RA-DESC-U @ _RA-DESC1-A @ _RA-DESC1-U @",
        "  COMPARE 0= _RA-ASSERT",
        "_RA-NATIVE-U @ _RA-NATIVE1-U @ = _RA-ASSERT",
        "_RA-NATIVE-A @ _RA-NATIVE-U @ _RA-NATIVE1-A @ _RA-NATIVE1-U @",
        "  COMPARE 0= _RA-ASSERT",
        "_RA-FIRST-ENTRY USCOL-TEXT-FIRST USCOL-ITEM-TEXT@",
        '  S" aggregate alpha" STR-STR= _RA-ASSERT',
        # A normal subsequent paint dirties the same document and publishes
        # the new canonical editor value through the opposite aggregate bank.
        'S" aggregate beta" _RA-TEXTAREA @ TXTA-SET-TEXT',
        "UTUI-PAINT UTUI-DRAW-COMPLETE",
        "3 _RA-QUERY _RA-STATUS @ RUHA-S-OK = _RA-ASSERT",
        "_RA-SNAP @ RUHA-SNAPSHOT-GENERATION@ 3 = _RA-ASSERT",
        "_RA-SNAP @ RUHA-SNAPSHOT-CONTENT-EPOCH@ 3 = _RA-ASSERT",
        "_RA-FIRST-ENTRY USCOL-TEXT-FIRST USCOL-ITEM-TEXT@",
        '  S" aggregate beta" STR-STR= _RA-ASSERT _RA-STACK',
        '_RA-FAILS @ 0= IF ." RUHA CONSTRUCTOR PASS " ELSE ." RUHA CONSTRUCTOR FAIL " THEN _RA-CHECKS @ . _RA-FAILS @ . CR',
    ]
    return source


def test_ruha_constructor_takes_disjoint_records_and_its_own_storage():
    output = _run_forth(_ruha_constructor_program())
    summary = re.search(r"RUHA CONSTRUCTOR PASS\s+(\d+)\s+0", output)
    assert summary, output[-10000:]
    assert int(summary.group(1)) >= 35


def _ruha_growth_program() -> list[str]:
    """The constructor fixture with collection banks too small for its text
    area, so that the first build runs short of room."""

    lines = _ruha_constructor_program()
    start = lines.index("0 _RA-FAILS ! 0 _RA-CHECKS ! DEPTH _RA-DEPTH !")
    return lines[:start] + [
        "VARIABLE _RA-GROWTHS",
        "CREATE _RA-LONG 1000 ALLOT _RA-LONG 1000 65 FILL",
        ": _RA-ACTIVE ( -- snapshot )",
        "  _RA-ADAPTER _RUHA-A.ACTIVE-BANK @ _RA-ADAPTER _RUHA-SNAPSHOT-AT ;",
        ": _RA-IN-BLOCK? ( a -- flag )",
        "  _RA-ADAPTER _RUHA-A.BLOCK-A @ DUP _RA-ADAPTER _RUHA-A.BLOCK-U @ + WITHIN ;",
        "0 _RA-FAILS ! 0 _RA-CHECKS ! DEPTH _RA-DEPTH !",
        "8 3 _RA-CAP!",
        "_RA-INIT-ARGS _RA-ADAPTER RUHA-INIT RUHA-S-OK = _RA-ASSERT",
        "_RA-ADAPTER _RUHA-A.SNAP-NATIVE-BANK-U @ 8 = _RA-ASSERT",
        "_RA-ADAPTER RUHA-INSTALL RUHA-S-OK = _RA-ASSERT",
        "_RA-HOST 16 0 FILL _RA-SLOT 48 0 FILL",
        "_RA-SLOT _RA-HOST ! 77 _RA-SLOT AHS.ID !",
        "_RA-COMP-DESC COMP-DESC-INIT",
        "_RA-COMP-DESC CINST-NEW 0= _RA-ASSERT DUP _RA-INSTANCE ! _RA-SLOT AHS.INST !",
        "_RA-HOST _RA-ADAPTER RUHA-HOST-INIT RUHA-S-OK = _RA-ASSERT",
        "UCTX-ALLOC DUP _RA-CTX ! 0<> _RA-ASSERT",
        "_RA-CTX @ UCTX-CLEAR _RA-CTX @ UCTX-RESTORE",
        "_RA-CTX @ ASHELL-CTX-SWITCH",
        "80 24 SCR-NEW DUP _RA-SCR ! SCR-USE",
        "0 0 24 80 RGN-NEW _RA-RGN !",
        "_RA-CTX @ _RA-SLOT AHS.UCTX !",
        "-1 _RA-SLOT AHS.HAS-UIDL !",
        "_RA-RGN @ _RA-SLOT AHS.RGN !",
        'S" <uidl><textarea id=note/></uidl>" _RA-RGN @ UTUI-LOAD _RA-ASSERT',
        'S" note" UTUI-BY-ID UTUI-WIDGET@ DUP _RA-TEXTAREA ! 0<> _RA-ASSERT',
        'S" aggregate alpha" _RA-TEXTAREA @ TXTA-SET-TEXT',
        "_RA-HOST _RA-SLOT _RA-ADAPTER RUHA-AHOST-UIDL-READY",
        "  RUHA-S-OK = _RA-ASSERT",
        "UTUI-PAINT UTUI-DRAW-COMPLETE _RA-STACK",
        "_RUHA-DIAG-GROWTHS @ _RA-GROWTHS !",
        # The build runs short of collection room, grows and builds again.
        "1 _RA-QUERY _RA-STATUS @ RUHA-S-OK = _RA-ASSERT",
        "_RUHA-DIAG-GROWTHS @ _RA-GROWTHS @ > _RA-ASSERT",
        "_RA-ADAPTER _RUHA-A.SNAP-NATIVE-BANK-U @ 8 > _RA-ASSERT",
        "_RA-SNAP @ RUHA-SNAPSHOT-COLLECTION-COUNT@ 1 = _RA-ASSERT",
        "_RA-FIRST-ENTRY USCOL-TEXT-FIRST USCOL-ITEM-TEXT@",
        '  S" aggregate alpha" STR-STR= _RA-ASSERT',
        "_RA-RECORDS _RUHA-RECORD-DIRTY? 0= _RA-ASSERT",
        # The clean document crosses into the other bank, which holds it.
        "2 _RA-QUERY _RA-STATUS @ RUHA-S-OK = _RA-ASSERT",
        "_RA-FIRST-ENTRY USCOL-TEXT-FIRST USCOL-ITEM-TEXT@",
        '  S" aggregate alpha" STR-STR= _RA-ASSERT',
        # Growing again moves the snapshot on screen into the new block,
        # where it names its spans and reads as before.
        "RUHA-F-COLLECTIONS _RUHA-B-SHORT ! _RA-ADAPTER _RUHA-B-ADAPTER !",
        "_RA-ADAPTER _RUHA-A.BLOCK-A @ _RUHA-G-GROW? _RA-ASSERT",
        "  _RA-ADAPTER _RUHA-A.BLOCK-A @ <> _RA-ASSERT",
        "_RA-ACTIVE _RA-SNAP !",
        "_RA-SNAP @ RUHA-SNAPSHOT-DIRECTORY@ _RA-DIR-U ! _RA-DIR-A !",
        "_RA-SNAP @ RUHA-SNAPSHOT-COLLECTION-DESCRIPTORS@ _RA-DESC-U ! _RA-DESC-A !",
        "_RA-SNAP @ RUHA-SNAPSHOT-COLLECTION-NATIVE@ _RA-NATIVE-U ! _RA-NATIVE-A !",
        "_RA-DIR-A @ _RA-IN-BLOCK? _RA-ASSERT _RA-NATIVE-A @ _RA-IN-BLOCK? _RA-ASSERT",
        "_RA-FIRST-ENTRY USCOL-TEXT-FIRST USCOL-ITEM-TEXT@",
        '  S" aggregate alpha" STR-STR= _RA-ASSERT',
        # A memory source that refuses more leaves a document that no longer
        # fits to CELL, dirty for the next draw.
        "_RA-NO-GROWTH _RUHA-DIAG-GROWTHS @ _RA-GROWTHS !",
        "_RA-LONG 1000 _RA-TEXTAREA @ TXTA-SET-TEXT",
        "UTUI-PAINT UTUI-DRAW-COMPLETE",
        "3 _RA-QUERY _RA-STATUS @ RUHA-S-OK = _RA-ASSERT",
        "_RUHA-DIAG-GROWTHS @ _RA-GROWTHS @ = _RA-ASSERT",
        "_RA-SNAP @ RUHA-SNAPSHOT-COLLECTION-COUNT@ 0= _RA-ASSERT",
        "_RA-RECORDS _RUHA-RECORD-DIRTY? _RA-ASSERT _RA-STACK",
        '_RA-FAILS @ 0= IF ." RUHA GROWTH PASS " ELSE ." RUHA GROWTH FAIL " THEN _RA-CHECKS @ . _RA-FAILS @ . CR',
    ]


def test_ruha_storage_grows_to_what_a_build_needs():
    """A build that runs short of room grows RUHA's block from its memory
    source and builds again; growing moves the snapshot on screen with it;
    a memory source that refuses leaves the document to CELL."""
    output = _run_forth(_ruha_growth_program())
    summary = re.search(r"RUHA GROWTH PASS\s+(\d+)\s+0", output)
    assert summary, output[-10000:]
    assert int(summary.group(1)) >= 25


def _direct_tree_program() -> list[str]:
    source = r'''
VARIABLE _DT-FAILS VARIABLE _DT-CHECKS VARIABLE _DT-DOC VARIABLE _DT-TREE
VARIABLE _DT-COUNT VARIABLE _DT-USED VARIABLE _DT-STATUS VARIABLE _DT-ITEM
CREATE _DT-BS USCOL-BUILDER-SIZE 7 + ALLOT _DT-BS 7 + -8 AND CONSTANT _DT-B
CREATE _DT-VS 256 7 + ALLOT _DT-VS 7 + -8 AND CONSTANT _DT-VAL
CREATE _DT-WS 896 7 + ALLOT _DT-WS 7 + -8 AND CONSTANT _DT-WORK
CREATE _DT-DS 2 UCSN-DESCRIPTOR-BANK-BYTES 7 + ALLOT _DT-DS 7 + -8 AND CONSTANT _DT-D
CREATE _DT-NS 2048 7 + ALLOT _DT-NS 7 + -8 AND CONSTANT _DT-N
: _DT-ASSERT 1 _DT-CHECKS +! 0= IF 1 _DT-FAILS +! ." TREE SNAP ASSERT " _DT-CHECKS @ . CR THEN ;
: _DT-OK 0= _DT-ASSERT ;
0 _DT-FAILS ! 0 _DT-CHECKS !
40 12 SCR-NEW SCR-USE 0 0 12 40 RGN-NEW _DT-DOC !
S" <uidl arrange=stack><tree id=t label=Files><item label=Docs><item label=Notes/></item><item label=Archive/></tree></uidl>" _DT-DOC @ UTUI-LOAD _DT-ASSERT
S" t" UTUI-BY-ID DUP _DT-TREE ! 0<> _DT-ASSERT
_DT-TREE @ UTUI-WIDGET@ _DT-TREE @ TREE-EXPAND
UTUI-PAINT
_DT-B _DT-VAL 256 _DT-WORK 896 _DT-D 2 UCSN-DESCRIPTOR-BANK-BYTES _DT-N 2048 UCSN-CAPTURE _DT-STATUS ! _DT-USED ! _DT-COUNT !
_DT-STATUS @ UCSN-S-OK = _DT-ASSERT
_DT-COUNT @ 1 = _DT-ASSERT
_DT-D _DT-N UCSN-DESCRIPTOR-NATIVE DROP DUP USCOL-ENTRY-FAMILY@ USCOL-F-ITEM-VIEW = _DT-ASSERT
DUP USCOL-IV-ROLE@ USCOL-IV-TREE = _DT-ASSERT
DUP USCOL-IV-ITEM-COUNT@ 3 = _DT-ASSERT
USCOL-IV-FIRST-ITEM _DT-ITEM !
_DT-ITEM @ USCOL-VI-FIRST-FIELD USCOL-FIELD-TEXT@ S" Files" STR-STR= _DT-ASSERT
_DT-ITEM @ USCOL-VI-NEXT DUP _DT-ITEM ! USCOL-VI-FIRST-FIELD USCOL-FIELD-TEXT@ S" Docs" STR-STR= _DT-ASSERT
_DT-ITEM @ USCOL-VI-NEXT USCOL-VI-FIRST-FIELD USCOL-FIELD-TEXT@ S" Archive" STR-STR= _DT-ASSERT
_DT-VAL 256 _DT-WORK 256 _DT-D _DT-COUNT @ UCSN-DESCRIPTOR-BANK-BYTES _DT-N _DT-USED @ UCSN-FROZEN-VALIDATE _DT-OK
\ Aliasing the materialized tree descriptor is refused.
_DT-B _DT-VAL 256 _DT-WORK 896 _DT-D 2 UCSN-DESCRIPTOR-BANK-BYTES _DT-TREE @ UTUI-WIDGET@ _TREE-DESC-SZ UCSN-CAPTURE
UCSN-S-INVALID = _DT-ASSERT 0= _DT-ASSERT 0= _DT-ASSERT
_DT-FAILS @ 0= IF ." DIRECT TREE PASS " ELSE ." DIRECT TREE FAIL " THEN _DT-CHECKS @ . _DT-FAILS @ . CR
'''
    return [
        line for line in source.splitlines() if not line.lstrip().startswith("\\")
    ]


def test_direct_uidl_tree_captures_as_item_view_and_validates():
    output = _run_forth(_direct_tree_program())
    summary = re.search(r"DIRECT TREE PASS\s+(\d+)\s+0", output)
    assert summary, output[-10000:]
    assert int(summary.group(1)) >= 14
