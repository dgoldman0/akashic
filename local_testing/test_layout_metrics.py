# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Negotiated LAYOUT_METRICS adaptation across screen, UIDL, list, and Desk."""

from __future__ import annotations

import sys

from native_forth import NativeForth
import test_desk_host_characterization as characterization


PRELUDE = (
    "CREATE _LM-XML 4096 ALLOT  VARIABLE _LM-XL",
    ": LMX0 0 _LM-XL ! ;",
    ": LMXC ( c -- ) _LM-XML _LM-XL @ + C!  1 _LM-XL +! ;",
    ": LMX+ ( a u -- ) _LM-XML _LM-XL @ + SWAP DUP _LM-XL +! CMOVE ;",
    "80 24 SCR-NEW SCR-USE",
)

SUITE = NativeForth(
    (
        "tui/uidl-tui.f",
        "tui/uidl-status-field-snapshot.f",
        "tui/widgets/list.f",
        "tui/shell-snapshot.f",
        "tui/rich-terminal/shell-planner.f",
    ),
    prelude=PRELUDE,
)


def _xml_lines(xml: str) -> list[str]:
    lines = ["LMX0"]
    parts = xml.split('"')
    for idx, part in enumerate(parts):
        for off in range(0, len(part), 55):
            chunk = part[off : off + 55]
            lines.append(f'S" {chunk}" LMX+')
        if idx + 1 < len(parts):
            lines.append("34 LMXC")
    return lines


def _run(lines, max_steps=80_000_000):
    raw = SUITE.run(lines, max_steps)
    return "".join(chr(b) if (0x20 <= b < 0x7F or b in (10, 13, 9)) else "" for b in raw)


def test_screen_layout_metrics_defaults_clamping_and_generation():
    out = _run([
        ': T-LM',
        '  ." [DEF " SCR-MIN-CONTROL-ROWS . SCR-LIST-ROW-HEIGHT .',
        '  SCR-PANE-INSET-L . SCR-PANE-INSET-T . SCR-PANE-INSET-R . SCR-PANE-INSET-B .',
        '  SCR-PANE-GAP-COLS . SCR-PANE-GAP-ROWS . SCR-LAYOUT-GEN@ . ." ]" CR',
        '  1 1 0 0 0 0 1 1 SCR-LAYOUT-METRICS! ." [SAME " . SCR-LAYOUT-GEN@ . ." ]" CR',
        '  2 2 3 0 0 1 3 2 SCR-LAYOUT-METRICS! ." [CONS " . SCR-LAYOUT-GEN@ .',
        '  SCR-MIN-CONTROL-ROWS . SCR-LIST-ROW-HEIGHT .',
        '  SCR-PANE-INSET-L . SCR-PANE-INSET-B . SCR-PANE-GAP-COLS . SCR-PANE-GAP-ROWS . ." ]" CR',
        '  99 0 -5 20 0 0 99 -1 SCR-LAYOUT-METRICS! ." [CLMP " .',
        '  SCR-MIN-CONTROL-ROWS . SCR-LIST-ROW-HEIGHT .',
        '  SCR-PANE-INSET-L . SCR-PANE-INSET-T . SCR-PANE-GAP-COLS . SCR-PANE-GAP-ROWS . ." ]" CR',
        '  SCR-LAYOUT-RESET ." [RST " SCR-MIN-CONTROL-ROWS . SCR-PANE-GAP-COLS . ." ]" CR ;',
        'T-LM',
    ])
    assert "[DEF 1 1 0 0 0 0 1 1 0 ]" in out, out
    assert "[SAME 0 0 ]" in out, out
    assert "[CONS -1 1 2 2 3 1 3 2 ]" in out, out
    assert "[CLMP -1 8 1 0 16 16 0 ]" in out, out
    assert "[RST 1 1 ]" in out, out


def test_uidl_menubar_status_and_tabs_adapt_to_min_control_rows():
    xml = (
        '<uidl>'
        '<region arrange="stack">'
        '  <menubar id="mb">'
        '    <menu id="m1" label="File"><item id="i1" text="New" do="new"/></menu>'
        '  </menubar>'
        '  <tabs id="tb">'
        '    <tab id="t1" label="One"><region id="p1"><label text="A"/></region></tab>'
        '    <tab id="t2" label="Two"><region id="p2"><label text="B"/></region></tab>'
        '  </tabs>'
        '  <status id="sb"><label id="sl" text="Ready"/></status>'
        '</region>'
        '</uidl>'
    )
    lines = _xml_lines(xml) + [
        "VARIABLE _R",
        "0 0 24 80 RGN-NEW _R !",
        ": _SC-RH ( a u -- row h ) UIDL-BY-ID _UTUI-SIDECAR DUP _UTUI-SC-ROW@ SWAP _UTUI-SC-H@ ;",
        ": T-UIDL",
        "  SCR-LAYOUT-RESET",
        "  _LM-XML _LM-XL @ _R @ UTUI-LOAD DROP",
        '  ." [D1 " S" mb" _SC-RH . . S" m1" _SC-RH . . S" p1" _SC-RH . . S" sb" _SC-RH . . S" sl" _SC-RH . . ." ]" CR',
        "  2 2 3 0 0 1 3 2 SCR-LAYOUT-METRICS! DROP",
        "  UTUI-RELAYOUT",
        '  ." [C2 " S" mb" _SC-RH . . S" m1" _SC-RH . . S" p1" _SC-RH . . S" sb" _SC-RH . . S" sl" _SC-RH . . ." ]" CR',
        '  S" sl" UIDL-BY-ID _UTUI-STATUS-LABEL? ." [SLOK " . ." ]" CR',
        '  S" m1" UIDL-BY-ID _UTUI-MENU-OPEN! UTUI-RELAYOUT',
        '  ." [OPEN " S" m1" _SC-RH . . ." ]" CR',
        "  SCR-LAYOUT-RESET ;",
        "T-UIDL",
    ]
    out = _run(lines)
    # Default (m=1): mb=(row=0,h=1), m1=(row=0,h=1), p1=(row=3,h=20), sb=(row=23,h=1), sl=(row=23,h=1)
    assert "[D1 1 0 1 0 20 3 1 23 1 23 ]" in out, out
    # Console (m=2): mb=(row=0,h=2), m1=(row=0,h=2), tabs starts row=2 h=20 -> p1=(row=5,h=17), sb=(row=22,h=2), sl=(row=22,h=2)
    assert "[C2 2 0 2 0 17 5 2 22 2 22 ]" in out, out
    # 2-row status label still admitted as semantic STATUS_FIELD
    assert "[SLOK -1 ]" in out, out
    # Open menu dropdown starts at menubar row + menubar height (0 + 2 = 2)
    assert "[OPEN 3 2 ]" in out, out


def test_list_widget_honors_list_row_height_and_clamps_small_bodies():
    out = _run([
        "VARIABLE _L1  VARIABLE _L2",
        "CREATE _EV 24 ALLOT",
        ": _LK ( idx w -- key ) DROP 1+ ;",
        ': _LF ( idx col w -- a u ) 2DROP DROP S" Row" ;',
        ": _LCLICK ( row w -- ) >R 16 LSHIFT KEY-MOUSE-LEFT _EV 8 + ! KEY-T-MOUSE _EV ! _EV 16 + ! _EV R> WDG-HANDLE DROP ;",
        ": T-LIST",
        "  SCR-LAYOUT-RESET",
        "  0 0 6 40 RGN-NEW ['] _LK ['] _LF LST-NEW _L1 !",
        "  10 _L1 @ LST-ROWS!",
        '  ." [L1 " 0 _L1 @ _LST-ROWS . _L1 @ _LST-UNIFORM . _L1 @ _LST-SHOWN . ." ]" CR',
        "  2 2 3 0 0 1 3 2 SCR-LAYOUT-METRICS! DROP",
        '  ." [L2 " 0 _L1 @ _LST-ROWS . _L1 @ _LST-UNIFORM . _L1 @ _LST-SHOWN . ." ]" CR',
        "  3 _L1 @ _LCLICK  _L1 @ LST-SELECTED",
        "  4 _L1 @ _LCLICK  _L1 @ LST-SELECTED",
        '  ." [SEL " . . ." ]" CR',
        r"  \ 1-row utility list clamps row height to body height (1)",
        "  0 0 1 40 RGN-NEW ['] _LK ['] _LF LST-NEW _L2 !",
        "  3 _L2 @ LST-ROWS!",
        '  ." [L1R " 0 _L2 @ _LST-ROWS . _L2 @ _LST-SHOWN . ." ]" CR',
        "  SCR-LAYOUT-RESET ;",
        "T-LIST",
    ])
    assert "[L1 1 1 6 ]" in out, out
    assert "[L2 2 2 3 ]" in out, out
    # Click row 3 -> item 1; click row 4 -> item 2 (printed LIFO: item 2 then item 1)
    assert "[SEL 2 1 ]" in out, out
    assert "[L1R 1 1 ]" in out, out


def test_shell_snapshot_and_planner_validate_multi_row_taskbar_and_inset_pane():
    out = _run([
        "CREATE _SHM-RAW 4103 ALLOT",
        ": _SHM ( -- a ) _SHM-RAW 7 + -8 AND ;",
        "VARIABLE _E",
        ": T-SHM",
        "  4096 4 _SHM SHM-INIT DROP",
        "  80 _SHM SHM.WIDTH !  24 _SHM SHM.HEIGHT !",
        "  1 _SHM SHM.OWNER-ID !  1 _SHM SHM.OWNER-GEN !  1 _SHM SHM.EPOCH !",
        "  _SHM SHM-APPEND _E !",
        "  SHM-K-PANE _E @ SHME.KIND !  1 _E @ SHME.KEY !  1 _E @ SHME.IDENTITY !  1 _E @ SHME.ACTION !",
        "  1 _E @ SHME.OWNER-ID !  1 _E @ SHME.OWNER-GEN !  SHM-F-SELECTED _E @ SHME.FLAGS !",
        "  0 _E @ SHME.ROW !  0 _E @ SHME.COL !  22 _E @ SHME.HEIGHT !  80 _E @ SHME.WIDTH !",
        "  0 _E @ SHME.CONTENT-ROW !  3 _E @ SHME.CONTENT-COL !  21 _E @ SHME.CONTENT-H !  77 _E @ SHME.CONTENT-W !",
        '  S" Pad" DUP _E @ SHME.TITLE-U ! _SHM SHM-COPY$ DROP _E @ SHME.TITLE-OFF !',
        "  _SHM SHM-APPEND _E !",
        "  SHM-K-TASK _E @ SHME.KIND !  1 _E @ SHME.KEY !  1 _E @ SHME.IDENTITY !  1 _E @ SHME.ACTION !",
        "  1 _E @ SHME.OWNER-ID !  1 _E @ SHME.OWNER-GEN !  SHM-F-SELECTED _E @ SHME.FLAGS !",
        "  22 _E @ SHME.ROW !  0 _E @ SHME.COL !  2 _E @ SHME.HEIGHT !  5 _E @ SHME.WIDTH !",
        '  S" [Pad]" DUP _E @ SHME.LABEL-U ! _SHM SHM-COPY$ DROP _E @ SHME.LABEL-OFF !',
        '  S" Pad" DUP _E @ SHME.TITLE-U ! _SHM SHM-COPY$ DROP _E @ SHME.TITLE-OFF !',
        "  5 _SHM SHM.END-COL !",
        "  _SHM SHM.USED @ _SHM SHM.CAPACITY !",
        "  _SHM SHM-SEAL",
        '  ." [VAL " _SHM DUP SHM.USED @ SHSN-FROZEN-VALIDATE . ." ]" CR',
        '  ." [BND " SHM-K-TASK _SHM DUP SHM.USED @ RSHPL-BAND-BOUNDS . . . . . ." ]" CR ;',
        "T-SHM",
    ])
    # SHSN-S-OK = 0; RSHPL-BAND-BOUNDS -> ( row=22 col=0 h=2 w=5 status=0 )
    assert "[VAL 0 ]" in out, out
    assert "[BND 0 5 2 0 22 ]" in out, out


DESK_METRICS_CASE = r'''
: _dh-layout-metrics-case ( -- )
    \ Default 100x32 2-pane Desk: tile 0 inner width 49, outer width 50, taskbar row 31 h 1
    _dh-desk @ DESK-PAINT-CB
    _DESK-HOST AHOST-SHELL-MODEL@ DUP _dh-model ! 0<> _dh-assert
    SHM-K-PANE _dh-aid @ _dh-shell-find DUP SHME.CONTENT-W @ 49 = _dh-assert
    SHME.WIDTH @ 50 = _dh-assert

    \ Switch to Console layout metrics: min_ctrl=2, list_row=2, inset=(3,0,0,1), gap=(3,2)
    2 2 3 0 0 1 3 2 SCR-LAYOUT-METRICS! _dh-assert
    _dh-desk @ DESK-PAINT-CB
    _DESK-HOST AHOST-SHELL-MODEL@ DUP _dh-model ! 0<> _dh-assert

    \ On 100x(SCR-H) with gap_c=3, tb_h=2: usable H=SCR-H-2, tile widths=(100-3)/2=48 and 49
    \ Tile 0 outer=(0,0,H,48), inner=(0,3,H-1,45); Tile 1 outer=(0,51,H,49), inner=(0,54,H-1,46)
    SHM-K-PANE _dh-aid @ _dh-shell-find DUP 0<> _dh-assert
    DUP SHME.ROW @ 0 = _dh-assert
    DUP SHME.COL @ 0 = _dh-assert
    DUP SHME.HEIGHT @ SCR-H 2 - = _dh-assert
    DUP SHME.WIDTH @ 48 = _dh-assert
    DUP SHME.CONTENT-ROW @ 0 = _dh-assert
    DUP SHME.CONTENT-COL @ 3 = _dh-assert
    DUP SHME.CONTENT-H @ SCR-H 3 - = _dh-assert
    SHME.CONTENT-W @ 45 = _dh-assert

    SHM-K-PANE _dh-bid @ _dh-shell-find DUP 0<> _dh-assert
    DUP SHME.ROW @ 0 = _dh-assert
    DUP SHME.COL @ 51 = _dh-assert
    DUP SHME.HEIGHT @ SCR-H 2 - = _dh-assert
    DUP SHME.WIDTH @ 49 = _dh-assert
    DUP SHME.CONTENT-ROW @ 0 = _dh-assert
    DUP SHME.CONTENT-COL @ 54 = _dh-assert
    DUP SHME.CONTENT-H @ SCR-H 3 - = _dh-assert
    SHME.CONTENT-W @ 46 = _dh-assert

    \ Taskbar entries at row SCR-H-2, height 2; clicks on either row hit!
    SHM-K-TASK _dh-aid @ _dh-shell-find DUP 0<> _dh-assert
    DUP SHME.ROW @ SCR-H 2 - = _dh-assert
    DUP SHME.HEIGHT @ 2 = _dh-assert
    DUP SHME.COL @ >R
    SCR-H 2 - R@ _dh-model @ SHM-HIT OVER = _dh-assert
    SCR-H 1- R> _dh-model @ SHM-HIT = _dh-assert

    \ Reset back to compact defaults and confirm original 49/50 layout returns!
    SCR-LAYOUT-RESET
    _dh-desk @ DESK-PAINT-CB
    _DESK-HOST AHOST-SHELL-MODEL@ _dh-model !
    SHM-K-PANE _dh-aid @ _dh-shell-find DUP SHME.CONTENT-W @ 49 = _dh-assert
    SHME.WIDTH @ 50 = _dh-assert ;
'''


def test_real_desk_adapts_tile_insets_gaps_and_multi_row_taskbar(tmp_path, monkeypatch):
    import test_desk_shell_model as shell_test

    source = characterization.AUTOEXEC
    source = source.replace("    _dh-failure-cases\n", "")
    source = source.replace(
        "    _dh-bs @ _SL-RGN @ 0= _dh-assert",
        "    _dh-bs @ _SL-RGN @ 0<> _dh-assert\n"
        "    _dh-bs @ 0 _DESK-HOST AHOST-PRESENTED? 0= _dh-assert",
    )
    source = source.replace(
        ": _dh-layout-cases",
        shell_test.SHELL_CASES + "\n" + DESK_METRICS_CASE + "\n: _dh-layout-cases",
    )
    marker = "    _dh-sentinels-stable? _dh-assert _dh-isolation\n\n    _dh-aid @ APP-CLOSE-R-WINDOW"
    assert marker in source
    source = source.replace(marker, "    _dh-layout-metrics-case\n" + marker)
    monkeypatch.setattr(characterization, "AUTOEXEC", source)
    monkeypatch.setattr(characterization, "IMAGE", tmp_path / "desk-layout-metrics.img")
    monkeypatch.setattr(sys, "argv", ["test_layout_metrics", "--timeout", "90"])
    assert characterization.main() == 0
