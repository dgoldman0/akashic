# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Grid's real model builder: typed display values, geometry, reuse and input."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "akashic/tui/applets/grid/grid.f").read_text()


def _word(name: str) -> str:
    match = re.search(rf"(?ms)^: {re.escape(name)}(?=\s).*?;\s*$", SOURCE)
    assert match, name
    return match.group()


def test_grid_draw_lifecycle_uses_canonical_model_and_keeps_existing_editor() -> None:
    assert "_GRID-DRAW-CELL" not in SOURCE
    assert "_GRID-TGRID-WIDGET @ ?DUP" in _word("_GRID-PANEL-DRAW")
    assert "WDG-DRAW-IN" in _word("_GRID-PANEL-DRAW")
    assert "TGRID-BIND" in _word("_GRID-TGRID-REBUILD")
    assert "_GRID-TGRID-DIRTY @" in _word("_GRID-TGRID-ENSURE")
    handle = _word("_GRID-PANEL-HANDLE")
    for operation in ("_GRID-BEGIN-EDIT", "_GRID-BEGIN-REPLACE", "_GRID-CLEAR-SELECTED", "_GRID-MOVE"):
        assert operation in handle
    assert "_GRID-TGRID-WIDGET @ WDG-HANDLE" in handle
    shutdown = _word("GRID-SHUTDOWN-CB")
    assert shutdown.index("TGRID-FREE") < shutdown.index("_GRID-TGRID-RGN @") < shutdown.index("_GRID-PANEL-RGN @")
    # The banks the widgets borrowed go back only after the widgets do.
    assert shutdown.index("TGRID-FREE") < shutdown.index("_GRID-TGRID-BANK-A _GRID-BLOCK-FREE")
    assert shutdown.index("FLD-FREE") < shutdown.index("_GRID-FBAR-BANK-A _GRID-BLOCK-FREE")
    for forbidden in ("RTAPT-", "PT-CONTROL", "UTUI-SEMANTIC-SET", "rich-terminal.f"):
        assert forbidden not in SOURCE


def _grid_runtime():
    """Load the complete applet, including its real state-layout words."""
    from toolchain.image.closure import dependency_order
    from test_textarea import MEGAPAD_ROOT
    from simulator.platform import create_address_space
    from simulator.runtime import MegaForthRuntime

    runtime = MegaForthRuntime(
        memory=create_address_space(external_size=128 << 20),
        execution_backend="native",
    )
    runtime.evaluate((MEGAPAD_ROOT / "kdos.f").read_bytes(), source_name="kdos.f")
    runtime.evaluate(b"ENTER-USERLAND", source_name="grid-source-load-init")
    modules = dependency_order(ROOT / "akashic", ("tui/applets/grid/grid.f",))
    for module in modules:
        source = (ROOT / "akashic" / module).read_text()
        source = "\n".join(line for line in source.splitlines()
                           if not line.strip().startswith(("REQUIRE ", "PROVIDED ")))
        runtime.evaluate(source.encode(), source_name=module)
    return runtime


def test_grid_canonical_model_preserves_geometry_values_and_selection() -> None:
    """The worksheet model's items, keys, geometry and selection, at the old
    sheet's corner and far past it, with a row header that widens."""
    runtime = _grid_runtime()
    runtime.drain_uart_output()
    runtime.evaluate(r"""
VARIABLE _G-FAILS VARIABLE _G-CHECKS VARIABLE _G-FIRST VARIABLE _G-CURSOR
VARIABLE _G-FIND-KEY
VARIABLE _G-R VARIABLE _G-C VARIABLE _G-V VARIABLE _G-S
CREATE _G-MOUSE 24 ALLOT
CREATE _G-MULTILINE 3 ALLOT
: _G-ASSERT 1 _G-CHECKS +! 0= IF 1 _G-FAILS +! ." SHEET ASSERT " _G-CHECKS @ . CR THEN ;
: _G-OK USCOL-S-OK = _G-ASSERT ;
: _G-FIND ( key -- item|0 )
    _G-FIND-KEY ! _GRID-TGRID-ACTIVE-A @ DUP USCOL-TEXT-FIRST _G-CURSOR !
    USCOL-TEXT-ITEM-COUNT@ 0 ?DO
        _G-CURSOR @ DUP USCOL-ITEM-KEY@ _G-FIND-KEY @ = IF UNLOOP EXIT THEN
        USCOL-ITEM-NEXT _G-CURSOR !
    LOOP 0 ;
\ A cell with its text and, as an evaluation would leave them, its value
\ and status.
: _G-CELL! ( a u value status row col -- )
    _G-C ! _G-R ! _G-S ! _G-V !
    _G-R @ _G-C @ _GRID-SET-CELL _GRID-L-S-OK = _G-ASSERT
    _G-R @ _G-C @ _GRID-CELL
    _G-V @ OVER _GC-VALUE + ! _G-S @ SWAP _GC-STATUS + ! ;
: _G-ROOM ( -- bytes )  \ the bytes the shown bank holds
    _GRID-TGRID-ACTIVE-A @ _GRID-TGRID-BANK-A @ = IF
        _GRID-TGRID-BANK-A ELSE _GRID-TGRID-BANK-B THEN 8 + @ ;
_GRID-STATE-SIZE ALLOCATE DROP DUP _GRID-CURRENT-STATE !
_GRID-STATE-SIZE 0 FILL
0 _G-FAILS ! 0 _G-CHECKS !
240 80 SCR-NEW SCR-USE
2 3 8 54 RGN-NEW _GRID-PANEL-INIT
_GRID-PANEL-RGN @ 1 0 1 1 RGN-SUB DUP _GRID-TGRID-RGN !
TGRID-NEW DUP _GRID-TGRID-WIDGET !
' _GRID-TGRID-SELECTED OVER TGRID-ON-SELECT
' _GRID-TGRID-SCROLLED OVER TGRID-ON-SCROLL
1 OVER TGRID-CELL-INSET! -1 SWAP TGRID-FILL-SELECTION!
S" Text" 0 _GRID-ST-TEXT 0 0 _G-CELL!
S" 17" 17 _GRID-ST-NUMBER 0 1 _G-CELL!
S" =B1*2" 34 _GRID-ST-FORMULA 0 2 _G-CELL!
S" =Z99" 0 _GRID-ST-ERROR 0 3 _G-CELL!
97 _G-MULTILINE C! 10 _G-MULTILINE 1+ C! 98 _G-MULTILINE 2 + C!
_G-MULTILINE 3 0 _GRID-ST-TEXT 0 4 _G-CELL!
-1 _GRID-TGRID-DIRTY !
_GRID-TGRID-ENSURE
DEPTH 0= _G-ASSERT
_GRID-CELL-W @ 10 = _G-ASSERT
_GRID-HDR-W @ 4 = _G-ASSERT
_GRID-VIS-COLS @ 5 = _G-ASSERT
_GRID-VIS-ROWS @ 6 = _G-ASSERT
_GRID-TGRID-RGN @ RGN-ROW 3 = _G-ASSERT
_GRID-TGRID-RGN @ RGN-COL 3 = _G-ASSERT
_GRID-TGRID-RGN @ RGN-H 7 = _G-ASSERT
_GRID-TGRID-RGN @ RGN-W 54 = _G-ASSERT
_GRID-TGRID-ACTIVE-A @ DUP _G-FIRST !
DUP USCOL-TEXT-ITEM-COUNT@ 42 = _G-ASSERT
DUP USCOL-TEXT-PRIMARY-KEY@ 0 0 _GRID-TGRID-CELL-KEY = _G-ASSERT
\ The sheet reaches as far as its cells or the view, whichever is further.
DUP USCOL-TEXT-ROWS@ 7 = _G-ASSERT
DUP USCOL-TEXT-COLUMNS@ 54 = _G-ASSERT
USCOL-TEXT-GRID-TYPED? _G-ASSERT
0 0 _GRID-TGRID-CELL-KEY _G-FIND DUP USCOL-ITEM-ROLE@ USCOL-ROLE-CONTENT = _G-ASSERT
DUP USCOL-ITEM-COLUMN@ 4 = _G-ASSERT
USCOL-ITEM-TEXT@ S" Text" STR-STR= _G-ASSERT
0 1 _GRID-TGRID-CELL-KEY _G-FIND DUP USCOL-ITEM-ROLE@ USCOL-ROLE-NUMBER = _G-ASSERT
USCOL-ITEM-TEXT@ S" 17" STR-STR= _G-ASSERT
0 2 _GRID-TGRID-CELL-KEY _G-FIND DUP USCOL-ITEM-ROLE@ USCOL-ROLE-FORMULA = _G-ASSERT
USCOL-ITEM-TEXT@ S" 34" STR-STR= _G-ASSERT
0 3 _GRID-TGRID-CELL-KEY _G-FIND DUP USCOL-ITEM-ROLE@ USCOL-ROLE-ERROR = _G-ASSERT
USCOL-ITEM-TEXT@ S" #ERR" STR-STR= _G-ASSERT
0 4 _GRID-TGRID-CELL-KEY _G-FIND USCOL-ITEM-TEXT@ 5 = _G-ASSERT
DUP C@ 97 = _G-ASSERT DUP 1+ C@ 0xEF = _G-ASSERT
4 + C@ 98 = _G-ASSERT
0 4 _GRID-SOURCE@ DROP 1+ C@ 10 = _G-ASSERT
0 1 _GRID-TGRID-KEY _G-FIND DUP USCOL-ITEM-COLUMN-SPAN@ 10 = _G-ASSERT
USCOL-ITEM-TEXT@ S"      A" STR-STR= _G-ASSERT
1 0 _GRID-TGRID-KEY _G-FIND DUP USCOL-ITEM-COLUMN-SPAN@ 4 = _G-ASSERT
USCOL-ITEM-TEXT@ S"   1" STR-STR= _G-ASSERT
253 233 0 DRW-STYLE! _GRID-TGRID-WIDGET @ WDG-DRAW
3 12 SCR-GET CELL-CP@ 65 = _G-ASSERT
4 5 SCR-GET CELL-CP@ 49 = _G-ASSERT
4 7 SCR-GET CELL-CP@ 84 = _G-ASSERT
4 24 SCR-GET CELL-CP@ 49 = _G-ASSERT
4 25 SCR-GET CELL-CP@ 55 = _G-ASSERT
4 34 SCR-GET CELL-CP@ 51 = _G-ASSERT
4 35 SCR-GET CELL-CP@ 52 = _G-ASSERT
4 37 SCR-GET CELL-CP@ 35 = _G-ASSERT
CELL-A-REVERSE 4 16 SCR-GET CELL-HAS-ATTR? _G-ASSERT
_GRID-TGRID-ENSURE
_GRID-TGRID-ACTIVE-A @ _G-FIRST @ = _G-ASSERT
0 _GRID-TGRID-DIRTY @ = _G-ASSERT
0 2 _GRID-TGRID-CELL-KEY _GRID-TGRID-WIDGET @ TGRID-SELECT! _G-OK
_GRID-SEL-COL @ 2 = _G-ASSERT
_GRID-SEL-ROW @ 0= _G-ASSERT
_GRID-TGRID-ENSURE
_GRID-TGRID-ACTIVE-A @ _G-FIRST @ <> _G-ASSERT
_GRID-TGRID-ACTIVE-A @ USCOL-TEXT-PRIMARY-KEY@ 0 2 _GRID-TGRID-CELL-KEY = _G-ASSERT
\ Whole-cell rich PLACE and ordinary absolute CELL pointer paths.
KEY-T-MOUSE _G-MOUSE ! KEY-MOUSE-TEXT-PLACE _G-MOUSE 8 + !
0 3 _GRID-TGRID-CELL-KEY KEY-MOUSE-TEXT-KEY ! 4 16 LSHIFT 38 OR _G-MOUSE 16 + !
_G-MOUSE _GRID-TGRID-WIDGET @ WDG-HANDLE _G-ASSERT
_GRID-SEL-COL @ 3 = _G-ASSERT
0 1 _GRID-TGRID-KEY KEY-MOUSE-TEXT-KEY !
_G-MOUSE _GRID-TGRID-WIDGET @ WDG-HANDLE 0= _G-ASSERT
KEY-MOUSE-LEFT _G-MOUSE 8 + ! 4 16 LSHIFT 18 OR _G-MOUSE 16 + !
_G-MOUSE _GRID-TGRID-WIDGET @ WDG-HANDLE _G-ASSERT
_GRID-SEL-COL @ 1 = _G-ASSERT
\ The old sheet's last cell is an ordinary one now.
63 _GRID-SEL-ROW ! 15 _GRID-SEL-COL ! -1 _GRID-TGRID-DIRTY !
_GRID-TGRID-ENSURE
_GRID-SCROLL-ROW @ 58 = _G-ASSERT
_GRID-SCROLL-COL @ 11 = _G-ASSERT
_GRID-TGRID-ACTIVE-A @ DUP USCOL-TEXT-VIEWPORT-ROW@ 58 = _G-ASSERT
USCOL-TEXT-VIEWPORT-COLUMN@ 110 = _G-ASSERT
63 15 _GRID-TGRID-CELL-KEY _G-FIND DUP USCOL-ITEM-ROW@ 64 = _G-ASSERT
DUP USCOL-ITEM-COLUMN@ 154 = _G-ASSERT
USCOL-ITEM-COLUMN-SPAN@ 10 = _G-ASSERT
59 0 _GRID-TGRID-KEY _G-FIND USCOL-ITEM-COLUMN@ 110 = _G-ASSERT
\ A larger panel keeps the view's origin, since the sheet has no end.
2 3 66 196 _GRID-PANEL-RGN @ RGN-BOUNDS!
_GRID-TGRID-ENSURE
_GRID-CELL-W @ 12 = _G-ASSERT
_GRID-VIS-COLS @ 16 = _G-ASSERT
_GRID-VIS-ROWS @ 64 = _G-ASSERT
_GRID-SCROLL-ROW @ 58 = _G-ASSERT
_GRID-SCROLL-COL @ 11 = _G-ASSERT
_GRID-TGRID-ACTIVE-A @ USCOL-TEXT-ITEM-COUNT@ 1105 = _G-ASSERT
_GRID-TGRID-ACTIVE-U @ _G-ROOM <= _G-ASSERT
63 15 _GRID-TGRID-CELL-KEY _G-FIND USCOL-ITEM-COLUMN@ 184 = _G-ASSERT
\ Far past it: the row header widens to the largest row number shown.
999999 _GRID-SEL-ROW ! 29 _GRID-SEL-COL ! -1 _GRID-TGRID-DIRTY !
S" far" 999999 29 _GRID-SET-CELL 0= _G-ASSERT
_GRID-RECALCULATE
_GRID-TGRID-ENSURE
_GRID-HDR-W @ 8 = _G-ASSERT
_GRID-VIS-COLS @ 15 = _G-ASSERT
_GRID-SCROLL-ROW @ 999936 = _G-ASSERT
_GRID-SCROLL-COL @ 15 = _G-ASSERT
_GRID-TGRID-ACTIVE-A @ DUP USCOL-TEXT-ROWS@ 1000001 = _G-ASSERT
USCOL-TEXT-VIEWPORT-COLUMN@ 180 = _G-ASSERT
999999 29 _GRID-TGRID-CELL-KEY _G-FIND DUP USCOL-ITEM-COLUMN@ 356 = _G-ASSERT
USCOL-ITEM-TEXT@ S" far" STR-STR= _G-ASSERT
1000000 0 _GRID-TGRID-KEY _G-FIND DUP USCOL-ITEM-COLUMN-SPAN@ 8 = _G-ASSERT
USCOL-ITEM-TEXT@ S" 1000000" STR-STR= _G-ASSERT
0 30 _GRID-TGRID-KEY _G-FIND USCOL-ITEM-TEXT@ S"      AD" STR-STR= _G-ASSERT
_GRID-TGRID-ACTIVE-A @ USCOL-TEXT-PRIMARY-KEY@
    999999 29 _GRID-TGRID-CELL-KEY = _G-ASSERT
DEPTH 0= _G-ASSERT
_GRID-TGRID-WIDGET @ TGRID-FREE
_GRID-TGRID-RGN @ RGN-FREE _GRID-PANEL-RGN @ RGN-FREE
_GRID-TGRID-BANK-A _GRID-BLOCK-FREE _GRID-TGRID-BANK-B _GRID-BLOCK-FREE
_GRID-TGRID-WORK _GRID-BLOCK-FREE _GRID-CLEAR-MODEL
_G-FAILS @ 0= IF ." GRID WORKSHEET PASS " ELSE ." GRID WORKSHEET FAIL " THEN _G-CHECKS @ . _G-FAILS @ . CR
""".encode(), source_name="grid-worksheet-checks", step_budget=400_000_000)
    output = runtime.drain_uart_output().decode(errors="replace")
    summary = re.search(r"GRID WORKSHEET PASS\s+(\d+)\s+0", output)
    assert summary, (output[-14000:], runtime.main_context.data.snapshot())
    assert int(summary.group(1)) >= 80
    assert runtime.main_context.data.snapshot() == ()
    assert runtime.main_context.returns.snapshot() == ()


def test_full_grid_dependency_closure_loads_in_source_runtime() -> None:
    runtime = _grid_runtime()
    for name in ("GRID-ENTRY", "GRID-INIT-CB", "_GRID-TGRID-REBUILD",
                 "_GRID-TGRID-ENSURE", "TGRID-CELL-INSET!", "TGRID-FILL-SELECTION!"):
        assert runtime.find(name) is not None, name
    assert runtime.main_context.data.snapshot() == ()
    assert runtime.main_context.returns.snapshot() == ()
    # The instance holds no sheet-sized storage: its cells, banks and I/O
    # buffer lie on the heap, sized to the sheet.  The banks alone took
    # over 400 KB of it when the sheet was a fixed 64 by 16.
    runtime.execute("_GRID-STATE-SIZE")
    assert runtime.main_context.data.pop() < 8192


def test_grid_panel_routes_typed_place_at_asymmetric_screen_coordinates() -> None:
    """Exercise the real panel guard before TGRID, at Desk's lower-left tile."""
    runtime = _grid_runtime()
    runtime.drain_uart_output()
    runtime.evaluate(r'''
VARIABLE _GP-FAILS VARIABLE _GP-CHECKS
CREATE _GP-EVENT 24 ALLOT
: _GP-ASSERT
    1 _GP-CHECKS +! 0= IF
        1 _GP-FAILS +! ." GRID POINTER ASSERT " _GP-CHECKS @ . CR
    THEN ;
: _GP-AT ( row column -- ) SWAP 16 LSHIFT OR _GP-EVENT 16 + ! ;
: _GP-HANDLE _GP-EVENT _GRID-PANEL WDG-HANDLE ;
_GRID-STATE-SIZE ALLOCATE DROP DUP _GRID-CURRENT-STATE !
_GRID-STATE-SIZE 0 FILL
240 84 SCR-NEW SCR-USE
43 0 38 88 RGN-NEW _GRID-PANEL-INIT
_GRID-PANEL-RGN @ 1 0 1 1 RGN-SUB DUP _GRID-TGRID-RGN !
TGRID-NEW DUP _GRID-TGRID-WIDGET !
' _GRID-TGRID-SELECTED OVER TGRID-ON-SELECT
1 OVER TGRID-CELL-INSET! -1 SWAP TGRID-FILL-SELECTION!
S" 3" 1 1 _GRID-SET-CELL DROP
1 1 _GRID-CELL _GRID-ST-NUMBER OVER _GC-STATUS + ! 3 SWAP _GC-VALUE + !
-1 _GRID-TGRID-DIRTY ! _GRID-TGRID-ENSURE
_GRID-TGRID-RGN @ RGN-ROW 44 = _GP-ASSERT
_GRID-TGRID-RGN @ RGN-COL 0= _GP-ASSERT
_GRID-TGRID-RGN @ RGN-H 37 = _GP-ASSERT
_GRID-TGRID-RGN @ RGN-W 88 = _GP-ASSERT
KEY-T-MOUSE _GP-EVENT ! KEY-MOUSE-TEXT-PLACE _GP-EVENT 8 + !
1 1 _GRID-TGRID-CELL-KEY KEY-MOUSE-TEXT-KEY ! 44 0 _GP-AT
_GP-EVENT _GRID-TGRID-POINTER? _GP-ASSERT
_GP-HANDLE _GP-ASSERT
_GRID-SEL-ROW @ 1 = _GP-ASSERT _GRID-SEL-COL @ 1 = _GP-ASSERT
_GRID-TGRID-DIRTY @ _GP-ASSERT
_GRID-TGRID-ENSURE
_GRID-TGRID-ACTIVE-A @ USCOL-TEXT-PRIMARY-KEY@ 1 1 _GRID-TGRID-CELL-KEY = _GP-ASSERT
0 0 _GRID-TGRID-CELL-KEY KEY-MOUSE-TEXT-KEY !
43 0 _GP-AT _GP-HANDLE 0= _GP-ASSERT
81 0 _GP-AT _GP-HANDLE 0= _GP-ASSERT
44 88 _GP-AT _GP-HANDLE 0= _GP-ASSERT
44 65535 _GP-AT _GP-HANDLE 0= _GP-ASSERT
44 0 _GP-AT 0 1 _GRID-TGRID-KEY KEY-MOUSE-TEXT-KEY !
_GP-HANDLE 0= _GP-ASSERT
_GRID-TGRID-WIDGET @ TGRID-SELECTED@ 1 1 _GRID-TGRID-CELL-KEY = _GP-ASSERT
KEY-MOUSE-LEFT _GP-EVENT 8 + !
44 4 _GP-AT _GP-HANDLE 0= _GP-ASSERT
45 0 _GP-AT _GP-HANDLE 0= _GP-ASSERT
45 4 _GP-AT _GP-HANDLE _GP-ASSERT
_GRID-TGRID-WIDGET @ TGRID-SELECTED@ 0 0 _GRID-TGRID-CELL-KEY = _GP-ASSERT
46 16 _GP-AT _GP-HANDLE _GP-ASSERT
_GRID-TGRID-WIDGET @ TGRID-SELECTED@ 1 1 _GRID-TGRID-CELL-KEY = _GP-ASSERT
DEPTH 0= _GP-ASSERT
_GP-FAILS @ 0= IF ." GRID POINTER PASS " ELSE ." GRID POINTER FAIL " THEN
_GP-CHECKS @ . _GP-FAILS @ . CR
'''.encode(), source_name="grid-panel-pointer-checks", step_budget=20_000_000)
    output = runtime.drain_uart_output().decode(errors="replace")
    assert re.search(r"GRID POINTER PASS\s+23\s+0", output), (
        output, runtime.main_context.data.snapshot())
    assert runtime.main_context.data.snapshot() == ()
    assert runtime.main_context.returns.snapshot() == ()


def test_grid_formula_bar_is_a_read_only_text_field() -> None:
    """The selected cell's name, and its source as a display shows it, in
    one read-only TEXT field across the panel's first row."""
    runtime = _grid_runtime()
    runtime.drain_uart_output()
    runtime.evaluate('''
VARIABLE _GF-FAILS VARIABLE _GF-CHECKS VARIABLE _GF-CELL VARIABLE _GF-REV
: _GF-ASSERT
    1 _GF-CHECKS +! 0= IF
        1 _GF-FAILS +! ." GRID FBAR ASSERT " _GF-CHECKS @ . CR
    THEN ;
: _GF-CP ( row col -- cp ) SCR-GET CELL-CP@ ;
: _GF-M ( -- model ) _GRID-FBAR-WIDGET @ FLD-MODEL@ DROP ;
CREATE _GF-TEXT 600 ALLOT
: _GF-SOURCE! ( byte index -- ) _GF-TEXT + C! ;
_GRID-STATE-SIZE ALLOCATE DROP DUP _GRID-CURRENT-STATE !
_GRID-STATE-SIZE 0 FILL
240 84 SCR-NEW SCR-USE
3 0 20 40 RGN-NEW _GRID-PANEL-INIT
_GRID-PANEL-RGN @ 0 0 1 1 RGN-SUB DUP _GRID-FBAR-RGN !
FLD-NEW _GRID-FBAR-WIDGET ! 253 236 0 _GRID-FBAR-WIDGET @ FLD-STYLE!
-1 _GRID-FBAR-DIRTY !
\\ B2 holds =A1, a TAB and 7.
61 0 _GF-SOURCE! 65 1 _GF-SOURCE! 49 2 _GF-SOURCE! 9 3 _GF-SOURCE! 55 4 _GF-SOURCE!
_GF-TEXT 5 1 1 _GRID-SET-CELL 0= _GF-ASSERT
1 _GRID-SEL-ROW ! 1 _GRID-SEL-COL !
_GRID-PANEL WDG-DRAW
_GRID-FBAR-WIDGET @ FLD-MODEL@ NIP 0<> _GF-ASSERT
_GF-M UFLD-KIND@ UFLD-K-TEXT = _GF-ASSERT
_GF-M UFLD-FLAGS@ UFLD-F-READ-ONLY = _GF-ASSERT
_GF-M UFLD-STATE@ UFLD-STATE-VISIBLE UFLD-STATE-ENABLED OR = _GF-ASSERT
_GF-M UFLD-WIDTH@ 34 = _GF-ASSERT
_GF-M UFLD-LABEL@ S" B2" COMPARE 0= _GF-ASSERT
_GF-M UFLD-TEXT@ S" =A1�7" COMPARE 0= _GF-ASSERT
_GF-M UFLD-VALUE-COLUMN@ 4 = _GF-ASSERT _GF-M UFLD-VALUE-WIDTH@ 30 = _GF-ASSERT
\\ CELL draws the name from column 1 and the source from column 4 (flush with column A).
3 1 _GF-CP 66 = _GF-ASSERT 3 2 _GF-CP 50 = _GF-ASSERT
3 4 _GF-CP 61 = _GF-ASSERT 3 7 _GF-CP 0xFFFD = _GF-ASSERT 3 8 _GF-CP 55 = _GF-ASSERT
\\ Another draw keeps the model; a move binds the next cell in a new
\\ revision.
_GF-M UFLD-REVISION@ _GF-REV ! _GRID-PANEL WDG-DRAW
_GF-M UFLD-REVISION@ _GF-REV @ = _GF-ASSERT
1 0 _GRID-MOVE _GRID-PANEL WDG-DRAW
_GF-M UFLD-REVISION@ _GF-REV @ > _GF-ASSERT
_GF-M UFLD-LABEL@ S" B3" COMPARE 0= _GF-ASSERT _GF-M UFLD-TEXT-BYTES@ 0= _GF-ASSERT
\\ Read-only, it takes no activation or adjustment.
_GRID-FBAR-WIDGET @ FLD-ACTIVATE 0= _GF-ASSERT
1 _GRID-FBAR-WIDGET @ FLD-ADJUST 0= _GF-ASSERT
\\ A long name moves the source over, and a long source takes a model of
\\ its size.
_GF-TEXT 600 120 FILL
_GF-TEXT 500 999999 26 _GRID-SET-CELL 0= _GF-ASSERT
999999 _GRID-SEL-ROW ! 26 _GRID-SEL-COL ! -1 _GRID-FBAR-DIRTY !
_GRID-PANEL WDG-DRAW
_GF-M UFLD-LABEL@ S" AA1000000" COMPARE 0= _GF-ASSERT
_GF-M UFLD-VALUE-COLUMN@ 11 = _GF-ASSERT _GF-M UFLD-VALUE-WIDTH@ 27 = _GF-ASSERT
_GF-M UFLD-TEXT-BYTES@ 500 = _GF-ASSERT
\\ A panel with no room for one cell of source shows no bar.
3 0 20 9 _GRID-PANEL-RGN @ RGN-BOUNDS! _GRID-PANEL WDG-DRAW
_GRID-FBAR-WIDGET @ FLD-MODEL@ NIP 0= _GF-ASSERT
DEPTH 0= _GF-ASSERT
_GF-FAILS @ 0= IF ." GRID FBAR PASS " ELSE ." GRID FBAR FAIL " THEN
_GF-CHECKS @ . _GF-FAILS @ . CR
'''.encode(), source_name="grid-formula-bar-checks", step_budget=60_000_000)
    output = runtime.drain_uart_output().decode(errors="replace")
    assert re.search(r"GRID FBAR PASS\s+28\s+0", output), (
        output, runtime.main_context.data.snapshot())
    assert runtime.main_context.data.snapshot() == ()
    assert runtime.main_context.returns.snapshot() == ()


def test_typing_on_a_cell_opens_its_editor_with_that_character() -> None:
    """A printable key on a selected cell opens the cell editor holding that
    character, and submitting the editor stores the cell."""
    runtime = _grid_runtime()
    runtime.drain_uart_output()
    runtime.evaluate(r'''
VARIABLE _GT-FAILS VARIABLE _GT-CHECKS
CREATE _GT-EVENT 24 ALLOT
: _GT-ASSERT
    1 _GT-CHECKS +! 0= IF
        1 _GT-FAILS +! ." GRID TYPE ASSERT " _GT-CHECKS @ . CR
    THEN ;
_GRID-STATE-SIZE ALLOCATE DROP DUP _GRID-CURRENT-STATE !
_GRID-STATE-SIZE 0 FILL
240 84 SCR-NEW SCR-USE
43 0 38 88 RGN-NEW _GRID-PANEL-INIT
82 0 1 88 RGN-NEW DUP _GRID-PROMPT-RGN !
0 0 PRM-NEW DUP _GRID-PROMPT ! DUP PRM-GROWS!
' _GRID-PROMPT-SUBMIT SWAP PRM-ON-SUBMIT
2 _GRID-SEL-ROW ! 1 _GRID-SEL-COL !
\ The key 7, with no modifier.
KEY-T-CHAR _GT-EVENT ! 55 _GT-EVENT 8 + ! 0 _GT-EVENT 16 + !
_GT-EVENT _GRID-PANEL WDG-HANDLE _GT-ASSERT
_GRID-PROMPT @ PRM-ACTIVE? _GT-ASSERT
_GRID-PROMPT-MODE @ _GRID-PRM-EDIT = _GT-ASSERT
_GRID-PROMPT @ PRM-GET-TEXT S" 7" COMPARE 0= _GT-ASSERT
_GRID-PROMPT @ _GRID-PROMPT-SUBMIT
_GRID-PROMPT-MODE @ _GRID-PRM-NONE = _GT-ASSERT
2 1 _GRID-SOURCE@ S" 7" COMPARE 0= _GT-ASSERT
DEPTH 0= _GT-ASSERT
_GT-FAILS @ 0= IF ." GRID TYPE PASS " ELSE ." GRID TYPE FAIL " THEN
_GT-CHECKS @ . _GT-FAILS @ . CR
'''.encode(), source_name="grid-typing-checks", step_budget=40_000_000)
    output = runtime.drain_uart_output().decode(errors="replace")
    assert re.search(r"GRID TYPE PASS\s+7\s+0", output), (
        output, runtime.main_context.data.snapshot())
    assert runtime.main_context.data.snapshot() == ()
    assert runtime.main_context.returns.snapshot() == ()
