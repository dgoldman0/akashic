#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Structural chrome (SCROLLBAR and DIVIDER) across UIDL capture and APT-1.

Exercises:
1. UIDL-TUI direct chrome observation and uidl-chrome-snapshot.f on a real
   document containing <scroll> over <textarea>, <split ratio="30">, hidden
   <split ratio="100">, standalone <separator/>, and a menu <separator/>.
2. Real neutral engine + APT-1 provider + rich-terminal.f + host RetainedScene
   round-trip for SCROLLBAR and DIVIDER static objects: START define, DELTA
   replace (scroll offset + emphasis), hybrid preflight counts, and clean
   refusal when RetainedFeature.CHROME is not negotiated.
"""

from __future__ import annotations

import re
import struct

import pytest

from rich_terminal.retained_model import RetainedFeature
from rich_terminal.retained_scene import ChromeOrientation, DividerBody, ScrollbarBody
from rich_terminal.retained_view import (
    DividerDraw,
    ScrollbarDraw,
    project_composite_draw_plane,
)
from simulator.platform import create_address_space
from simulator.runtime import MegaForthRuntime
from test_rich_terminal_status_provider import MASK, ProviderHarness
from test_uidl_collection_snapshot import (
    AK,
    COLOR_ABI_STUBS,
    KDOS_PATH,
    STYLE_ABI_STUBS,
    _load_forth_lines,
)
from toolchain.image.closure import dependency_order


_STUBBED = {"css/css.f", "tui/color.f"}
_CLOSURE = dependency_order(AK, ("tui/uidl-chrome-snapshot.f",))
_COLOR_BEFORE = next(
    module
    for module in _CLOSURE[_CLOSURE.index("tui/color.f") + 1 :]
    if module not in _STUBBED
)


def _uidl_source() -> str:
    lines = []
    for module in _CLOSURE:
        if module in _STUBBED:
            continue
        if module == _COLOR_BEFORE:
            lines.extend(COLOR_ABI_STUBS)
        if module == "tui/uidl-tui.f":
            lines.extend(STYLE_ABI_STUBS)
        lines.extend(_load_forth_lines(AK / module))
    return "\n".join(lines) + "\n"


def _chrome_runtime() -> MegaForthRuntime:
    runtime = MegaForthRuntime(
        memory=create_address_space(external_size=64 << 20, hbw_size=1 << 20),
        execution_backend="native",
    )
    runtime.evaluate(KDOS_PATH.read_bytes(), source_name="kdos.f")
    runtime.evaluate(b"ENTER-USERLAND", source_name="chrome-userland")
    runtime.evaluate(
        _uidl_source().encode(),
        source_name="chrome-closure",
        step_budget=300_000_000,
    )
    runtime.drain_uart_output()
    return runtime


def _run_forth(runtime: MegaForthRuntime, lines: list[str]) -> str:
    runtime.drain_uart_output()
    runtime.evaluate(
        ("\n".join(lines) + "\n").encode(),
        source_name="chrome-probe",
        step_budget=80_000_000,
    )
    out = runtime.drain_uart_output().decode("utf-8", errors="replace")
    assert "??" not in out and "ABORT" not in out, out[-800:]
    return out


def _parse_rows(output: str) -> list[tuple[int, ...]]:
    rows = []
    for match in re.finditer(r"ROW=([^\r\n]+)", output):
        rows.append(tuple(int(tok) for tok in match.group(1).strip().split(",")))
    return rows


def test_uidl_chrome_snapshot_captures_scroll_split_and_standalone_separator() -> None:
    rt = _chrome_runtime()
    doc_bytes = (
        '<uidl><menubar>'
        '<menu label="File">'
        '<item label="New"/>'
        '<separator/>'
        '<item label="Quit"/>'
        '</menu></menubar>'
        '<split id="sp" ratio="30">'
        '<scroll id="sc"><textarea id="ta"/></scroll>'
        '<group arrange="stack">'
        '<label text="Top"/>'
        '<separator id="sep"/>'
        '<split id="hid" ratio="100"><label text="L"/><label text="R"/></split>'
        '</group>'
        '</split></uidl>'
    ).encode("utf-8")
    text_bytes = "\n".join(chr(ord("a") + i) for i in range(20)).encode("utf-8")
    doc_buf = rt.define_created("_CR-DOC", initial_body=doc_bytes)
    txt_buf = rt.define_created("_CR-TXT", initial_body=text_bytes)
    probe = [
        "VARIABLE _CR-SCR  VARIABLE _CR-RGN  VARIABLE _CR-CNT  VARIABLE _CR-ST",
        "VARIABLE _CR-TA-W",
        "CREATE _CR-BUF 8 UCHSN-DESCRIPTOR-SIZE * 7 + ALLOT",
        ": _CR-D  _CR-BUF 7 + -8 AND ;",
        ": _CR-DUMP  ( -- )",
        '  ." ST=" _CR-ST @ . ." CNT=" _CR-CNT @ . CR',
        "  _CR-CNT @ 0 ?DO",
        "    _CR-D I UCHSN-DESCRIPTOR-SIZE * + >R",
        '    ." ROW=" R@ UCHSN-KIND@ . ." ," R@ UCHSN-ROW@ . ." ,"',
        '    R@ UCHSN-COLUMN@ . ." ," R@ UCHSN-HEIGHT@ . ." ," R@ UCHSN-WIDTH@ . ." ,"',
        '    R@ UCHSN-FLAGS@ . ." ," R@ UCHSN-TOTAL@ . ." ," R@ UCHSN-OFFSET@ . ." ,"',
        '    R@ UCHSN-VISIBLE@ . CR',
        "    R> DROP",
        "  LOOP ;",
        "40 12 SCR-NEW _CR-SCR !",
        "_CR-SCR @ SCR-USE",
        "0 0 12 40 RGN-NEW _CR-RGN !",
        f"{doc_buf.body_address} {len(doc_bytes)} _CR-RGN @ UTUI-LOAD 0= IF -201 THROW THEN",
        'S" ta" UIDL-BY-ID UTUI-WIDGET@ _CR-TA-W !',
        f"{txt_buf.body_address} {len(text_bytes)} _CR-TA-W @ TXTA-SET-TEXT",
        "UTUI-PAINT",
        "_CR-D 8 UCHSN-DESCRIPTOR-SIZE * UCHSN-CAPTURE _CR-ST ! _CR-CNT !",
        "_CR-DUMP",
    ]
    out = _run_forth(rt, probe)
    assert "ST=0 " in out, out
    rows = _parse_rows(out)
    # Expect exactly 3 chrome items:
    # 1. split "sp" (vertical divider at col = 40 * 30 // 100 = 12, row=1, h=11, w=1, flags=0)
    # 2. scroll "sc" (vertical scrollbar at col = 11 (left pane w=12, rightmost col), row=1, h=11, w=1)
    # 3. standalone separator "sep" (horizontal divider at row=2, col=13, h=1, w=27, flags=1)
    # Neither menu <separator/> nor ratio="100" hidden split "hid" is captured.
    assert len(rows) == 3, (rows, out)
    by_kind = {}
    for row in rows:
        by_kind.setdefault(row[0], []).append(row)
    scrollbars = by_kind[1]
    dividers = by_kind[2]
    assert len(scrollbars) == 1
    assert len(dividers) == 2

    sb_kind, sb_r, sb_c, sb_h, sb_w, sb_flags, sb_tot, sb_off, sb_vis = scrollbars[0]
    assert (sb_kind, sb_r, sb_c, sb_h, sb_w) == (1, 1, 11, 11, 1)
    assert (sb_flags & 1) == 0  # vertical
    assert sb_tot == 20 and sb_off == 9 and sb_vis == 11

    v_div = [d for d in dividers if (d[5] & 1) == 0]
    h_div = [d for d in dividers if (d[5] & 1) == 1]
    assert len(v_div) == 1 and len(h_div) == 1
    assert v_div[0] == (2, 1, 12, 11, 1, 0, 0, 0, 0)
    assert h_div[0] == (2, 2, 13, 1, 27, 1, 0, 0, 0)

    # Scroll the textarea up to line 3 (caret moved into view) and focus it:
    # offset updates and emphasized bit sets.
    out2 = _run_forth(rt, [
        "6 3 -1 _CR-TA-W @ TXTA-VIEW!",
        'S" ta" UIDL-BY-ID UTUI-FOCUS!',
        "UTUI-PAINT",
        "_CR-D 8 UCHSN-DESCRIPTOR-SIZE * UCHSN-CAPTURE _CR-ST ! _CR-CNT !",
        "_CR-DUMP",
    ])
    rows2 = _parse_rows(out2)
    sb2 = [r for r in rows2 if r[0] == 1][0]
    assert sb2[5] == 2  # vertical + UCHSN-F-EMPHASIZED
    assert sb2[6] == 20 and sb2[7] == 3 and sb2[8] == 11

    # Capacity probe (0-byte buffer) reports count needed = 3 with UCHSN-S-CAPACITY (1).
    out3 = _run_forth(rt, [
        '0 0 UCHSN-CAPTURE ." CAP=" . ." NEED=" . CR',
    ])
    assert "CAP=1 NEED=3" in out3, out3


def _chrome_record(
    h: ProviderHarness,
    *,
    identity: int,
    kind: int,
    row: int,
    col: int,
    height: int,
    width: int,
    flags: int = 0,
    total: int = 0,
    offset: int = 0,
    visible: int = 0,
    region: int = 1,
) -> int:
    # 26 native cells (208 bytes): matches RTE-STATIC / RTAPT-STATIC layout.
    fields = [0] * 26
    fields[0] = 1  # owner
    fields[1] = 1  # generation
    fields[2] = identity
    fields[3] = kind  # 3=SCROLLBAR, 4=DIVIDER
    fields[4] = MASK  # visible = -1
    fields[5] = 0  # z
    fields[6] = region
    fields[7] = 0  # parent
    fields[8] = row
    fields[9] = col
    fields[10] = height
    fields[11] = width
    fields[12] = 2  # root-height
    fields[13] = 20  # root-width
    fields[14] = flags  # +112 CHROME-FLAGS
    fields[15] = total  # +120 SCROLL-TOTAL
    fields[16] = offset  # +128 SCROLL-OFFSET
    fields[21] = visible  # +168 SCROLL-VISIBLE
    return h.allocate(struct.pack("<26Q", *(v & MASK for v in fields)))


@pytest.mark.parametrize("backend", ("python", "native"))
def test_provider_chrome_start_delta_and_host_projection(backend: str) -> None:
    h = ProviderHarness(
        backend,
        features=(
            RetainedFeature.CORE
            | RetainedFeature.STATUS_FIELDS
            | RetainedFeature.CHROME
        ),
    )
    try:
        sb = _chrome_record(
            h, identity=1, kind=3, row=0, col=19, height=2, width=1,
            flags=0, total=20, offset=3, visible=2,
        )
        div = _chrome_record(
            h, identity=2, kind=4, row=0, col=10, height=2, width=1,
            flags=0,
        )
        # Hybrid preflight admits both chrome statics with zero text and exact counts.
        items = h.allocate(
            h.runtime.memory.read_bytes(sb, 208)
            + h.runtime.memory.read_bytes(div, 208)
        )
        plan = h.allocate(struct.pack(
            "<18Q", 1, 1, 20, 2, 1, 0, 0, 20, 2, 0, 0, 0, 0, 0, 1, items, 416, 0,
        ))
        hybrid = h.allocate(struct.pack(
            "<21Q", 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, plan, 0, 0, 0, 0, 0,
        ))
        out = h.allocate(bytes(520))
        assert h.call("RTE-HYBRID-PREFLIGHT", hybrid, out, h.facade)[0] == (0,)
        summary = struct.unpack("<65Q", h.runtime.memory.read_bytes(out, 520))
        assert summary[40] == 2  # STATIC-COUNT
        assert summary[63] == 1  # STATIC-SCROLLBARS (+504)
        assert summary[64] == 1  # STATIC-DIVIDERS (+512)

        # START define + publish through real PT -> host RetainedScene & RetainedView.
        h.begin("PT-RET-REPLACE-START")
        # Also exercise RTE-REGION-GROUND (bit 3 = 8) under CHROME.
        assert h.call(
            "RTE-REGION-DEFINE",
            1, 1, 2, 0, 0, 20, 2, 0, 0, 0, 0, -4, 9, h.facade,
        )[0] == (0,)
        assert h.call("RTE-STATIC-DEFINE", sb, h.facade)[0] == (0,)
        assert h.call("RTE-STATIC-DEFINE", div, h.facade)[0] == (0,)
        h.publish()
        owner = h.installed()
        assert owner.regions[2].ground is True
        assert isinstance(owner.objects[1].body, ScrollbarBody)
        assert owner.objects[1].body == ScrollbarBody(
            orientation=ChromeOrientation.VERTICAL,
            total=20,
            offset=3,
            visible=2,
            focused=False,
        )
        assert isinstance(owner.objects[2].body, DividerBody)
        assert owner.objects[2].body == DividerBody(
            orientation=ChromeOrientation.VERTICAL,
            emphasized=False,
        )

        _, plane = project_composite_draw_plane(h.driver.core.output_view)
        by_id = {r.region_id: r for r in plane.regions}
        assert by_id[2].ground is True
        draws = by_id[1].draws
        assert any(isinstance(d, ScrollbarDraw) and d.offset == 3 for d in draws)
        assert any(
            isinstance(d, DividerDraw)
            and d.orientation == ChromeOrientation.VERTICAL
            for d in draws
        )

        # Retained DELTA replace updates scrollbar offset + emphasis in place.
        sb_next = _chrome_record(
            h, identity=1, kind=3, row=0, col=19, height=2, width=1,
            flags=2, total=20, offset=9, visible=2,
        )
        h.begin("PT-RET-DELTA")
        assert h.call("RTE-STATIC-REPLACE", sb_next, h.facade)[0] == (0,)
        h.publish(reveal=False)
        owner = h.installed()
        assert owner.objects[1].body == ScrollbarBody(
            orientation=ChromeOrientation.VERTICAL,
            total=20,
            offset=9,
            visible=2,
            focused=True,
        )
    finally:
        h.close()


@pytest.mark.parametrize("backend", ("python", "native"))
def test_provider_chrome_refuses_cleanly_without_chrome_feature(backend: str) -> None:
    h = ProviderHarness(
        backend,
        features=RetainedFeature.CORE | RetainedFeature.STATUS_FIELDS,
    )
    try:
        sb = _chrome_record(
            h, identity=1, kind=3, row=0, col=19, height=2, width=1,
            flags=0, total=20, offset=0, visible=2,
        )
        items = h.allocate(h.runtime.memory.read_bytes(sb, 208))
        plan = h.allocate(struct.pack(
            "<18Q", 1, 1, 20, 2, 1, 0, 0, 20, 2, 0, 0, 0, 0, 0, 1, items, 208, 0,
        ))
        hybrid = h.allocate(struct.pack(
            "<21Q", 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, plan, 0, 0, 0, 0, 0,
        ))
        out = h.allocate(bytes(520))
        # RTE-S-UNAVAILABLE (2) when terminal lacks RetainedFeature.CHROME.
        assert h.call("RTE-HYBRID-PREFLIGHT", hybrid, out, h.facade)[0] == (2,)
        h.begin("PT-RET-REPLACE-START")
        assert h.call("RTE-STATIC-DEFINE", sb, h.facade)[0] == (2,)
        assert h.call(
            "RTE-REGION-DEFINE",
            1, 1, 2, 0, 0, 20, 2, 0, 0, 0, 0, -4, 9, h.facade,
        )[0] == (2,)
    finally:
        h.close()
