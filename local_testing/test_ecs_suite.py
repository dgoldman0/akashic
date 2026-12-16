#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Test suite for the game library's ECS, components and systems
(game/ecs.f, game/components.f, game/systems.f).

Runs Forth test code through the Megapad-64 emulator and validates
correctness by parsing structured UART output.
"""
import os, sys, tempfile, re

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR   = os.path.abspath(os.path.join(SCRIPT_DIR, ".."))
EMU_DIR    = os.environ.get(
    "MEGAPAD_ROOT", os.path.abspath(os.path.join(ROOT_DIR, "..", "megapad"))
)
AK_DIR     = os.path.join(ROOT_DIR, "akashic")

sys.path.insert(0, EMU_DIR)
from asm import assemble
from emulator.system import MegapadSystem
from diskutil import MP64FS, FTYPE_FORTH

sys.path.insert(0, SCRIPT_DIR)
from forth_disk import MEMORY_LOG, kdos_diagnostics, module_disk_files  # noqa: E402

BIOS_PATH = os.path.join(EMU_DIR, "bios.asm")
KDOS_PATH = os.path.join(EMU_DIR, "kdos.f")

# ── Disk files (dependency order) ──────────────────────────────
# The modules the suite loads and their REQUIRE closure, each in its own
# directory on the disk, so the disk follows what the modules require.
DISK_FILES = module_disk_files((
    "text/utf8.f",
    "tui/ansi.f",
    "tui/keys.f",
    "tui/cell.f",
    "tui/screen.f",
    "tui/draw.f",
    "tui/box.f",
    "tui/region.f",
    "tui/widget.f",
    "tui/app-desc.f",
    "game/2d/collide.f",
    "game/ecs.f",
    "game/components.f",
    "game/systems.f",
))

# ── Forth test harness ─────────────────────────────────────────
FORTH_HARNESS = r"""\ =====================================================================
\  test_ecs_suite.f — Tests for game/ecs.f, components.f, systems.f
\ =====================================================================

\ ── Minimal test harness ─────────────────────────────────────

VARIABLE _T-PASS   0 _T-PASS !
VARIABLE _T-FAIL   0 _T-FAIL !
VARIABLE _T-NAME-A
VARIABLE _T-NAME-U

: T-NAME  _T-NAME-U ! _T-NAME-A ! ;

: T-ASSERT  ( actual expected -- )
    2DUP = IF
        2DROP
        _T-PASS @ 1+ _T-PASS !
        ." PASS: " _T-NAME-A @ _T-NAME-U @ TYPE CR
    ELSE
        ." FAIL: " _T-NAME-A @ _T-NAME-U @ TYPE
        ."  expected=" . ."  got=" . CR
        _T-FAIL @ 1+ _T-FAIL !
    THEN ;

: T-TRUE  ( flag -- )
    0<> IF
        _T-PASS @ 1+ _T-PASS !
        ." PASS: " _T-NAME-A @ _T-NAME-U @ TYPE CR
    ELSE
        ." FAIL: " _T-NAME-A @ _T-NAME-U @ TYPE ."  expected=TRUE got=FALSE" CR
        _T-FAIL @ 1+ _T-FAIL !
    THEN ;

: T-FALSE  ( flag -- )
    0= IF
        _T-PASS @ 1+ _T-PASS !
        ." PASS: " _T-NAME-A @ _T-NAME-U @ TYPE CR
    ELSE
        ." FAIL: " _T-NAME-A @ _T-NAME-U @ TYPE ."  expected=FALSE got=TRUE" CR
        _T-FAIL @ 1+ _T-FAIL !
    THEN ;

: T-SUMMARY
    CR ." === RESULTS ===" CR
    ." PASSED: " _T-PASS @ . CR
    ." FAILED: " _T-FAIL @ . CR
    _T-FAIL @ 0= IF ." ALL-TESTS-PASSED" CR THEN ;

""" + MEMORY_LOG + r"""
\ ── Load modules ──────────────────────────────────────────────

REQUIRE game/ecs.f
REQUIRE game/components.f
REQUIRE game/systems.f

." [MODULES LOADED]" CR

\ ══════════════════════════════════════════════════════════════
\  ECS Core Tests
\ ══════════════════════════════════════════════════════════════

\ Create a test ECS with 32 entity slots
32 ECS-NEW CONSTANT _TECS

S" ecs:new-returns-nonzero" T-NAME
_TECS 0<> T-TRUE

S" ecs:max-returns-32" T-NAME
_TECS ECS-MAX 32 T-ASSERT

S" ecs:initial-count-0" T-NAME
_TECS ECS-COUNT 0 T-ASSERT

\ ── Spawn / Kill / Alive ──────────────────────────────────────

_TECS ECS-SPAWN CONSTANT _TE0

S" ecs:spawn-returns-0" T-NAME
_TE0 0 T-ASSERT

S" ecs:spawn-alive" T-NAME
_TECS _TE0 ECS-ALIVE? T-TRUE

S" ecs:count-after-spawn" T-NAME
_TECS ECS-COUNT 1 T-ASSERT

_TECS ECS-SPAWN CONSTANT _TE1

S" ecs:second-spawn-returns-1" T-NAME
_TE1 1 T-ASSERT

S" ecs:count-is-2" T-NAME
_TECS ECS-COUNT 2 T-ASSERT

S" ecs:kill-clears-alive" T-NAME
_TECS _TE1 ECS-KILL
_TECS _TE1 ECS-ALIVE? T-FALSE

S" ecs:count-after-kill" T-NAME
_TECS ECS-COUNT 1 T-ASSERT

S" ecs:gen-increments" T-NAME
_TECS _TE1 ECS-GEN 1 T-ASSERT

\ Respawn in killed slot — generation should advance
_TECS ECS-SPAWN CONSTANT _TE1B

S" ecs:respawn-reuses-slot" T-NAME
_TE1B 1 T-ASSERT

S" ecs:respawn-gen" T-NAME
_TECS _TE1B ECS-GEN 2 T-ASSERT

S" ecs:e0-gen-still-1" T-NAME
_TECS _TE0 ECS-GEN 1 T-ASSERT

\ ── Component Registration ────────────────────────────────────

\ Use a fresh ECS for component tests
64 ECS-NEW CONSTANT _CECS

\ Register a 16-byte position component
_CECS 16 ECS-REG-COMP CONSTANT _CP-POS

S" ecs:reg-comp-returns-0" T-NAME
_CP-POS 0 T-ASSERT

\ Register an 8-byte tag component
_CECS 8 ECS-REG-COMP CONSTANT _CP-TAG

S" ecs:reg-comp-returns-1" T-NAME
_CP-TAG 1 T-ASSERT

\ ── Attach / Has? / Get / Detach ──────────────────────────────

_CECS ECS-SPAWN CONSTANT _CE0
_CECS ECS-SPAWN CONSTANT _CE1

S" ecs:has-before-attach" T-NAME
_CECS _CE0 _CP-POS ECS-HAS? T-FALSE

_CECS _CE0 _CP-POS ECS-ATTACH CONSTANT _CE0-POS

S" ecs:attach-returns-nonzero" T-NAME
_CE0-POS 0<> T-TRUE

S" ecs:has-after-attach" T-NAME
_CECS _CE0 _CP-POS ECS-HAS? T-TRUE

S" ecs:get-returns-same-addr" T-NAME
_CECS _CE0 _CP-POS ECS-GET _CE0-POS T-ASSERT

\ Write position data and read it back
42 _CE0-POS !
99 _CE0-POS 8 + !

S" ecs:pos-x-stored" T-NAME
_CE0-POS @ 42 T-ASSERT

S" ecs:pos-y-stored" T-NAME
_CE0-POS 8 + @ 99 T-ASSERT

\ Entity 1 shouldn't have pos
S" ecs:e1-no-pos" T-NAME
_CECS _CE1 _CP-POS ECS-HAS? T-FALSE

S" ecs:e1-get-returns-0" T-NAME
_CECS _CE1 _CP-POS ECS-GET 0 T-ASSERT

\ Attach tag to both entities
_CECS _CE0 _CP-TAG ECS-ATTACH CONSTANT _CE0-TAG
_CECS _CE1 _CP-TAG ECS-ATTACH CONSTANT _CE1-TAG
100 _CE0-TAG !
200 _CE1-TAG !

S" ecs:ce0-tag-stored" T-NAME
_CE0-TAG @ 100 T-ASSERT

S" ecs:ce1-tag-stored" T-NAME
_CE1-TAG @ 200 T-ASSERT

\ Different entities have different addresses
S" ecs:different-addrs" T-NAME
_CE0-TAG _CE1-TAG <> T-TRUE

\ Detach pos from entity 0
S" ecs:detach-removes" T-NAME
_CECS _CE0 _CP-POS ECS-DETACH
_CECS _CE0 _CP-POS ECS-HAS? T-FALSE

S" ecs:detach-get-returns-0" T-NAME
_CECS _CE0 _CP-POS ECS-GET 0 T-ASSERT

\ Tag still attached after pos detach
S" ecs:tag-survives-pos-detach" T-NAME
_CECS _CE0 _CP-TAG ECS-HAS? T-TRUE

\ Kill clears all components
S" ecs:kill-clears-comps" T-NAME
_CECS _CE0 ECS-KILL
_CECS _CE0 _CP-TAG ECS-HAS? T-FALSE

\ ── ECS-EACH iteration ────────────────────────────────────────

\ Fresh ECS for iteration tests
32 ECS-NEW CONSTANT _IECS
_IECS 8 ECS-REG-COMP CONSTANT _IC-VAL

\ Spawn 5 entities, attach component to 3 of them (0,2,4)
_IECS ECS-SPAWN CONSTANT _IE0
_IECS ECS-SPAWN CONSTANT _IE1
_IECS ECS-SPAWN CONSTANT _IE2
_IECS ECS-SPAWN CONSTANT _IE3
_IECS ECS-SPAWN CONSTANT _IE4

10 _IECS _IE0 _IC-VAL ECS-ATTACH !
\ _IE1 has no component
30 _IECS _IE2 _IC-VAL ECS-ATTACH !
\ _IE3 has no component
50 _IECS _IE4 _IC-VAL ECS-ATTACH !

VARIABLE _ITER-SUM   0 _ITER-SUM !
VARIABLE _ITER-CNT   0 _ITER-CNT !

: _ITER-CALLBACK  ( eid addr ctx -- )
    1000 <> IF 0 _ITER-SUM ! THEN          \ the context arrives unchanged
    @ _ITER-SUM @ + _ITER-SUM !
    DROP
    _ITER-CNT @ 1+ _ITER-CNT ! ;

_IECS _IC-VAL ' _ITER-CALLBACK 1000 ECS-EACH

S" ecs:each-count" T-NAME
_ITER-CNT @ 3 T-ASSERT

S" ecs:each-sum" T-NAME
_ITER-SUM @ 90 T-ASSERT

\ ── ECS-EACH2 iteration ──────────────────────────────────────

32 ECS-NEW CONSTANT _I2ECS
_I2ECS 16 ECS-REG-COMP CONSTANT _I2C-POS
_I2ECS  8 ECS-REG-COMP CONSTANT _I2C-TAG

_I2ECS ECS-SPAWN CONSTANT _I2E0
_I2ECS ECS-SPAWN CONSTANT _I2E1
_I2ECS ECS-SPAWN CONSTANT _I2E2

\ E0: has both POS and TAG
_I2ECS _I2E0 _I2C-POS ECS-ATTACH CONSTANT _I2E0-POS
5 _I2E0-POS !
_I2ECS _I2E0 _I2C-TAG ECS-ATTACH CONSTANT _I2E0-TAG
7 _I2E0-TAG !

\ E1: has only POS
_I2ECS _I2E1 _I2C-POS ECS-ATTACH CONSTANT _I2E1-POS
11 _I2E1-POS !

\ E2: has both POS and TAG
_I2ECS _I2E2 _I2C-POS ECS-ATTACH CONSTANT _I2E2-POS
13 _I2E2-POS !
_I2ECS _I2E2 _I2C-TAG ECS-ATTACH CONSTANT _I2E2-TAG
17 _I2E2-TAG !

VARIABLE _I2-SUM   0 _I2-SUM !
VARIABLE _I2-CNT   0 _I2-CNT !

: _I2-CALLBACK  ( eid pos-addr tag-addr ctx -- )
    DROP
    @ SWAP @ +
    _I2-SUM @ + _I2-SUM !
    DROP
    _I2-CNT @ 1+ _I2-CNT ! ;

_I2ECS _I2C-POS _I2C-TAG ' _I2-CALLBACK 0 ECS-EACH2

S" ecs:each2-count" T-NAME
_I2-CNT @ 2 T-ASSERT

S" ecs:each2-sum" T-NAME
\ E0: pos.x=5 + tag=7 = 12,  E2: pos.x=13 + tag=17 = 30 → total=42
_I2-SUM @ 42 T-ASSERT

\ The callback's addresses follow the components' order: c1's, then c2's.
VARIABLE _I2-ORDER  0 _I2-ORDER !
: _I2-ORDER-CB  ( eid pos-addr tag-addr ctx -- )
    DROP @ SWAP @ 10 * + _I2-ORDER +! DROP ;
_I2ECS _I2C-POS _I2C-TAG ' _I2-ORDER-CB 0 ECS-EACH2
S" ecs:each2-address-order" T-NAME
\ E0: 5*10+7 = 57, E2: 13*10+17 = 147
_I2-ORDER @ 204 T-ASSERT

\ ── Iteration nests ───────────────────────────────────────────
\ A callback iterates again over another component: three entities with
\ VAL and, for each, the two with TAG, so six pairs.
VARIABLE _NEST-OUTER  0 _NEST-OUTER !
VARIABLE _NEST-PAIRS  0 _NEST-PAIRS !
: _NEST-INNER  ( eid addr ctx -- )  DROP 2DROP 1 _NEST-PAIRS +! ;
: _NEST-OUTER-CB  ( eid addr ctx -- )
    1 _NEST-OUTER +!
    >R 2DROP R> _I2C-TAG ['] _NEST-INNER 0 ECS-EACH ;
_IECS _IC-VAL ' _NEST-OUTER-CB _I2ECS ECS-EACH
S" ecs:nested-each-outer-visits" T-NAME
_NEST-OUTER @ 3 T-ASSERT
S" ecs:nested-each-pairs" T-NAME
_NEST-PAIRS @ 6 T-ASSERT

\ Iterating the same ECS inside its own iteration
0 _NEST-OUTER !  0 _NEST-PAIRS !
: _NEST-SAME-CB  ( eid addr ctx -- )
    1 _NEST-OUTER +!
    >R 2DROP R> _IC-VAL ['] _NEST-INNER 0 ECS-EACH ;
_IECS _IC-VAL ' _NEST-SAME-CB _IECS ECS-EACH
S" ecs:nested-each-same-ecs" T-NAME
_NEST-OUTER @ 3 = _NEST-PAIRS @ 9 = AND T-TRUE

\ ── Attaching anew starts from zero ───────────────────────────
32 ECS-NEW CONSTANT _ZECS
_ZECS 16 ECS-REG-COMP CONSTANT _ZC
_ZECS ECS-SPAWN CONSTANT _ZE0
77 _ZECS _ZE0 _ZC ECS-ATTACH !
S" ecs:reattach-keeps-data" T-NAME
_ZECS _ZE0 _ZC ECS-ATTACH @ 77 T-ASSERT
_ZECS _ZE0 ECS-KILL
_ZECS ECS-SPAWN CONSTANT _ZE1
S" ecs:respawn-reuses-slot-for-zero-test" T-NAME
_ZE1 _ZE0 T-ASSERT
S" ecs:attach-after-kill-is-zeroed" T-NAME
_ZECS _ZE1 _ZC ECS-ATTACH DUP @ SWAP 8 + @ OR 0 T-ASSERT

\ ══════════════════════════════════════════════════════════════
\  Components Module Tests
\ ══════════════════════════════════════════════════════════════

S" comp:pos-size" T-NAME
C-POS-SZ 16 T-ASSERT

S" comp:vel-size" T-NAME
C-VEL-SZ 16 T-ASSERT

S" comp:spr-size" T-NAME
C-SPR-SZ 8 T-ASSERT

S" comp:hp-size" T-NAME
C-HP-SZ 16 T-ASSERT

S" comp:col-size" T-NAME
C-COL-SZ 8 T-ASSERT

S" comp:tmr-size" T-NAME
C-TMR-SZ 16 T-ASSERT

S" comp:tag-size" T-NAME
C-TAG-SZ 8 T-ASSERT

S" comp:ai-size" T-NAME
C-AI-SZ 8 T-ASSERT

\ Field offset tests
S" comp:pos-x-offset" T-NAME
C-POS.X 0 T-ASSERT

S" comp:pos-y-offset" T-NAME
C-POS.Y 8 T-ASSERT

S" comp:vel-dx-offset" T-NAME
C-VEL.DX 0 T-ASSERT

S" comp:vel-dy-offset" T-NAME
C-VEL.DY 8 T-ASSERT

S" comp:hp-cur-offset" T-NAME
C-HP.CUR 0 T-ASSERT

S" comp:hp-max-offset" T-NAME
C-HP.MAX 8 T-ASSERT

S" comp:tmr-ticks-offset" T-NAME
C-TMR.TICKS 0 T-ASSERT

S" comp:tmr-xt-offset" T-NAME
C-TMR.XT 8 T-ASSERT

\ ── COMPS-REG-ALL test ────────────────────────────────────────

16 ECS-NEW CONSTANT _CRECS
_CRECS COMPS-REG-ALL
CONSTANT _CR-AI
CONSTANT _CR-TAG
CONSTANT _CR-TMR
CONSTANT _CR-COL
CONSTANT _CR-HP
CONSTANT _CR-SPR
CONSTANT _CR-VEL
CONSTANT _CR-POS

S" comp:reg-all-pos-0" T-NAME
_CR-POS 0 T-ASSERT

S" comp:reg-all-vel-1" T-NAME
_CR-VEL 1 T-ASSERT

S" comp:reg-all-ai-7" T-NAME
_CR-AI 7 T-ASSERT

\ ══════════════════════════════════════════════════════════════
\  System Runner Tests
\ ══════════════════════════════════════════════════════════════

\ Create ECS + runner for system tests
32 ECS-NEW CONSTANT _SECS
_SECS SYSRUN-NEW CONSTANT _SRUN

S" sys:new-returns-nonzero" T-NAME
_SRUN 0<> T-TRUE

S" sys:initial-count-0" T-NAME
_SRUN SYSRUN-COUNT 0 T-ASSERT

\ ── Simple custom systems ─────────────────────────────────────

VARIABLE _SYS-A-COUNT   0 _SYS-A-COUNT !
VARIABLE _SYS-B-COUNT   0 _SYS-B-COUNT !
VARIABLE _SYS-ORDER

: _SYS-A  ( runner dt -- )
    2DROP
    _SYS-A-COUNT @ 1+ _SYS-A-COUNT !
    1 _SYS-ORDER @ 10 * + _SYS-ORDER ! ;

: _SYS-B  ( runner dt -- )
    2DROP
    _SYS-B-COUNT @ 1+ _SYS-B-COUNT !
    2 _SYS-ORDER @ 10 * + _SYS-ORDER ! ;

\ Add B at priority 200, then A at priority 100
\ A should run first despite being added second
_SRUN ' _SYS-B 200 SYSRUN-ADD CONSTANT _SYS-B-H
_SRUN ' _SYS-A 100 SYSRUN-ADD CONSTANT _SYS-A-H

S" sys:count-after-add" T-NAME
_SRUN SYSRUN-COUNT 2 T-ASSERT

\ Tick once
0 _SYS-ORDER !
_SRUN 1 SYSRUN-TICK

S" sys:a-ran" T-NAME
_SYS-A-COUNT @ 1 T-ASSERT

S" sys:b-ran" T-NAME
_SYS-B-COUNT @ 1 T-ASSERT

S" sys:order-a-then-b" T-NAME
\ A runs first → order = 1, then B → order = 1*10+2 = 12
_SYS-ORDER @ 12 T-ASSERT

\ ── Disable / Enable ──────────────────────────────────────────

0 _SYS-A-COUNT !
0 _SYS-B-COUNT !
_SRUN _SYS-A-H SYSRUN-DISABLE
_SRUN 1 SYSRUN-TICK

S" sys:disabled-skipped" T-NAME
_SYS-A-COUNT @ 0 T-ASSERT

S" sys:enabled-still-ran" T-NAME
_SYS-B-COUNT @ 1 T-ASSERT

_SRUN _SYS-A-H SYSRUN-ENABLE
0 _SYS-A-COUNT !
0 _SYS-B-COUNT !
_SRUN 1 SYSRUN-TICK

S" sys:re-enabled-runs" T-NAME
_SYS-A-COUNT @ 1 T-ASSERT

\ ── A system ticks another runner ─────────────────────────────
\ The outer runner's first system ticks an inner runner with step 5;
\ the outer runner's next system must still receive step 3.
_SECS SYSRUN-NEW CONSTANT _SRUN-IN
VARIABLE _SYS-IN-DT   0 _SYS-IN-DT !
VARIABLE _SYS-OUT-DT  0 _SYS-OUT-DT !
: _SYS-IN  ( runner dt -- )  _SYS-IN-DT ! DROP ;
: _SYS-NESTS  ( runner dt -- )  2DROP _SRUN-IN 5 SYSRUN-TICK ;
: _SYS-AFTER  ( runner dt -- )  _SYS-OUT-DT ! DROP ;
_SRUN-IN ' _SYS-IN 1 SYSRUN-ADD DROP
_SECS SYSRUN-NEW CONSTANT _SRUN-OUT
_SRUN-OUT ' _SYS-NESTS 1 SYSRUN-ADD DROP
_SRUN-OUT ' _SYS-AFTER 2 SYSRUN-ADD DROP
_SRUN-OUT 3 SYSRUN-TICK
S" sys:nested-tick-inner-step" T-NAME
_SYS-IN-DT @ 5 T-ASSERT
S" sys:nested-tick-outer-step" T-NAME
_SYS-OUT-DT @ 3 T-ASSERT

\ ── Tables grow as their creator registers ───────────────────
\ Twenty components in one ECS, the last one usable
8 ECS-NEW CONSTANT _GECS
: _GECS-REG20  ( -- last )  0 20 0 DO DROP _GECS 8 ECS-REG-COMP LOOP ;
_GECS-REG20 CONSTANT _GC20
_GECS ECS-SPAWN CONSTANT _GE0
S" ecs:twentieth-component-id" T-NAME
_GC20 19 T-ASSERT
S" ecs:twentieth-component-attaches" T-NAME
55 _GECS _GE0 _GC20 ECS-ATTACH !  _GECS _GE0 _GC20 ECS-GET @ 55 T-ASSERT
\ A component of size 0 marks entities without data
_GECS 0 ECS-REG-COMP CONSTANT _GMARK
_GECS _GE0 _GMARK ECS-ATTACH DROP
S" ecs:size-0-component-marks" T-NAME
_GECS _GE0 _GMARK ECS-HAS? T-TRUE

\ Twenty systems in one runner all run; a handle still names its
\ system after later additions of lower priority moved it.
VARIABLE _GSUM  0 _GSUM !
: _GSYS  ( runner dt -- )
    2DROP 1 _GSUM +! ;
_GECS SYSRUN-NEW CONSTANT _GRUN
_GRUN ' _GSYS 50 SYSRUN-ADD CONSTANT _GH-FIRST
: _GADD19  19 0 DO _GRUN ['] _GSYS 19 I - 3 * SYSRUN-ADD DROP LOOP ;
_GADD19
S" sys:twenty-systems" T-NAME
_GRUN SYSRUN-COUNT 20 T-ASSERT
_GRUN 1 SYSRUN-TICK
S" sys:twenty-systems-ran" T-NAME
_GSUM @ 20 T-ASSERT
_GRUN _GH-FIRST SYSRUN-DISABLE  0 _GSUM !  _GRUN 1 SYSRUN-TICK
S" sys:handle-names-its-system" T-NAME
_GSUM @ 19 T-ASSERT
\ The runner's context reaches its systems
_GRUN 1234 SYSRUN-CTX!
VARIABLE _GCTX  0 _GCTX !
: _GSYS-CTX  ( runner dt -- )  DROP SYSRUN-CTX _GCTX ! ;
_GRUN ' _GSYS-CTX 999 SYSRUN-ADD DROP
_GRUN 1 SYSRUN-TICK
S" sys:context-reaches-systems" T-NAME
_GCTX @ 1234 T-ASSERT

\ ── Two ECS instances with different layouts in one pass ─────
\ ECS A registers position then velocity; ECS B a tag, then
\ velocity, then position.  Runner A ticks runner B from a system, and
\ each runner's SYS-VELOCITY moves its own entity.
16 ECS-NEW CONSTANT _AECS
_AECS C-POS-SZ ECS-REG-COMP CONSTANT _AC-POS
_AECS C-VEL-SZ ECS-REG-COMP CONSTANT _AC-VEL
16 ECS-NEW CONSTANT _BECS
_BECS C-TAG-SZ ECS-REG-COMP DROP
_BECS C-VEL-SZ ECS-REG-COMP CONSTANT _BC-VEL
_BECS C-POS-SZ ECS-REG-COMP CONSTANT _BC-POS
_AECS ECS-SPAWN CONSTANT _AE
_BECS ECS-SPAWN CONSTANT _BE
1 _AECS _AE _AC-VEL ECS-ATTACH C-VEL.DX + !
_AECS _AE _AC-POS ECS-ATTACH DROP
2 _BECS _BE _BC-VEL ECS-ATTACH C-VEL.DY + !
_BECS _BE _BC-POS ECS-ATTACH DROP
_AECS SYSRUN-NEW CONSTANT _ARUN
_BECS SYSRUN-NEW CONSTANT _BRUN
_ARUN _AC-POS _AC-VEL -1 -1 SYSRUN-BIND
_BRUN _BC-POS _BC-VEL -1 -1 SYSRUN-BIND
_BRUN ' SYS-VELOCITY 1 SYSRUN-ADD DROP
: _TICK-B  ( runner dt -- )  NIP _BRUN SWAP SYSRUN-TICK ;
_ARUN ' SYS-VELOCITY 1 SYSRUN-ADD DROP
_ARUN ' _TICK-B 2 SYSRUN-ADD DROP
_ARUN 3 SYSRUN-TICK
S" sys:two-layouts-a-moved" T-NAME
_AECS _AE _AC-POS ECS-GET C-POS.X + @ 3 T-ASSERT
S" sys:two-layouts-b-moved" T-NAME
_BECS _BE _BC-POS ECS-GET C-POS.Y + @ 6 T-ASSERT
S" sys:two-layouts-b-tag-untouched" T-NAME
_BECS _BE _BC-POS ECS-GET C-POS.X + @ 0 T-ASSERT

\ ══════════════════════════════════════════════════════════════
\  Built-in System Tests: SYS-VELOCITY
\ ══════════════════════════════════════════════════════════════

64 ECS-NEW CONSTANT _VECS
_VECS C-POS-SZ ECS-REG-COMP CONSTANT _VC-POS
_VECS C-VEL-SZ ECS-REG-COMP CONSTANT _VC-VEL

_VECS SYSRUN-NEW CONSTANT _VRUN
_VRUN _VC-POS _VC-VEL -1 -1 SYSRUN-BIND

_VECS ECS-SPAWN CONSTANT _VE0

\ Attach position at (10, 20)
_VECS _VE0 _VC-POS ECS-ATTACH CONSTANT _VE0-P
10 _VE0-P C-POS.X + !
20 _VE0-P C-POS.Y + !

\ Attach velocity (3, -2)
_VECS _VE0 _VC-VEL ECS-ATTACH CONSTANT _VE0-V
3 _VE0-V C-VEL.DX + !
-2 _VE0-V C-VEL.DY + !

\ Run velocity system with dt=1
_VRUN 1 SYS-VELOCITY

S" vel:x-after-tick" T-NAME
_VE0-P C-POS.X + @ 13 T-ASSERT

S" vel:y-after-tick" T-NAME
_VE0-P C-POS.Y + @ 18 T-ASSERT

\ Run again with dt=5
_VRUN 5 SYS-VELOCITY

S" vel:x-after-5dt" T-NAME
_VE0-P C-POS.X + @ 28 T-ASSERT

S" vel:y-after-5dt" T-NAME
_VE0-P C-POS.Y + @ 8 T-ASSERT

\ ══════════════════════════════════════════════════════════════
\  Built-in System Tests: SYS-TIMER
\ ══════════════════════════════════════════════════════════════

64 ECS-NEW CONSTANT _TMECS
_TMECS C-TMR-SZ ECS-REG-COMP CONSTANT _TMC-TMR

_TMECS SYSRUN-NEW CONSTANT _TMRUN
_TMRUN -1 -1 -1 _TMC-TMR SYSRUN-BIND

_TMECS ECS-SPAWN CONSTANT _TMEID

VARIABLE _TMR-FIRED   0 _TMR-FIRED !
: _TMR-CALLBACK  ( eid -- ) DROP _TMR-FIRED @ 1+ _TMR-FIRED ! ;

_TMECS _TMEID _TMC-TMR ECS-ATTACH CONSTANT _TM-ADDR
3 _TM-ADDR C-TMR.TICKS + !
' _TMR-CALLBACK _TM-ADDR C-TMR.XT + !

\ Tick 1: ticks should go from 3 to 2
_TMRUN 1 SYS-TIMER

S" tmr:ticks-after-1" T-NAME
_TM-ADDR C-TMR.TICKS + @ 2 T-ASSERT

S" tmr:not-fired-yet" T-NAME
_TMR-FIRED @ 0 T-ASSERT

\ Tick 2: 2 → 1
_TMRUN 1 SYS-TIMER

S" tmr:ticks-after-2" T-NAME
_TM-ADDR C-TMR.TICKS + @ 1 T-ASSERT

\ Tick 3: 1 → 0, callback fires
_TMRUN 1 SYS-TIMER

S" tmr:ticks-after-3" T-NAME
_TM-ADDR C-TMR.TICKS + @ 0 T-ASSERT

S" tmr:callback-fired" T-NAME
_TMR-FIRED @ 1 T-ASSERT

\ ══════════════════════════════════════════════════════════════
\  Built-in System Tests: SYS-CULL-DEAD
\ ══════════════════════════════════════════════════════════════

32 ECS-NEW CONSTANT _HECS
_HECS C-HP-SZ ECS-REG-COMP CONSTANT _HC-HP
_HECS SYSRUN-NEW CONSTANT _HRUN
_HRUN -1 -1 _HC-HP -1 SYSRUN-BIND

_HECS ECS-SPAWN CONSTANT _HE0
_HECS ECS-SPAWN CONSTANT _HE1

\ E0: alive (hp=10), E1: dead (hp=0)
_HECS _HE0 _HC-HP ECS-ATTACH CONSTANT _HE0-HP
10 _HE0-HP C-HP.CUR + !
10 _HE0-HP C-HP.MAX + !

_HECS _HE1 _HC-HP ECS-ATTACH CONSTANT _HE1-HP
0 _HE1-HP C-HP.CUR + !
5 _HE1-HP C-HP.MAX + !

S" cull:both-alive-before" T-NAME
_HECS _HE0 ECS-ALIVE? _HECS _HE1 ECS-ALIVE? AND T-TRUE

_HRUN 0 SYS-CULL-DEAD

S" cull:healthy-survives" T-NAME
_HECS _HE0 ECS-ALIVE? T-TRUE

S" cull:zero-hp-killed" T-NAME
_HECS _HE1 ECS-ALIVE? T-FALSE

S" cull:count-after" T-NAME
_HECS ECS-COUNT 1 T-ASSERT

\ ══════════════════════════════════════════════════════════════
\  Teardown: KDOS's FREE returns nothing, so each FREE stands alone
\ ══════════════════════════════════════════════════════════════

\ An ECS with two components and three entities, built and freed inside
\ one memory log, with sentinels below the argument of each teardown.
-1 MLOG-HOLD  MLOG-START
8 ECS-NEW CONSTANT _TD-ECS
_TD-ECS 16 ECS-REG-COMP DROP
_TD-ECS 8 ECS-REG-COMP DROP
_TD-ECS ECS-SPAWN DROP  _TD-ECS ECS-SPAWN DROP  _TD-ECS ECS-SPAWN DROP
_TD-ECS SYSRUN-NEW CONSTANT _TD-RUN
: _TD-FREE-RUN  ( -- s1 s2 s3 gain )
    DEPTH >R  101 202 303 _TD-RUN SYSRUN-FREE  DEPTH R> - ;
: _TD-FREE-ECS  ( -- s1 s2 s3 gain )
    DEPTH >R  404 505 606 _TD-ECS ECS-FREE  DEPTH R> - ;
_TD-FREE-RUN
_TD-FREE-ECS
MLOG-STOP  0 MLOG-HOLD

S" teardown:ecs-free-leaves-callers-cells" T-NAME
3 T-ASSERT
S" teardown:ecs-free-sentinels-intact" T-NAME
606 = SWAP 505 = AND SWAP 404 = AND T-TRUE
S" teardown:sysrun-free-leaves-callers-cells" T-NAME
3 T-ASSERT
S" teardown:sysrun-free-sentinels-intact" T-NAME
303 = SWAP 202 = AND SWAP 101 = AND T-TRUE
S" teardown:every-block-freed-once" T-NAME
MLOG-BALANCED? T-TRUE
S" ecs:new-leaves-only-the-ecs" T-NAME
: _TD-NEW-GAIN  ( -- gain )  DEPTH >R  4 ECS-NEW  DEPTH R> -  SWAP ECS-FREE ;
_TD-NEW-GAIN 1 T-ASSERT

S" teardown:free-count" T-NAME
\ ECS: descriptor, alive, generations, component table, and the data
\ and attached bits of two components; runner: descriptor and entries
MLOG-FREES 10 T-ASSERT

\ ══════════════════════════════════════════════════════════════
\  Summary
\ ══════════════════════════════════════════════════════════════

T-SUMMARY
"""


AUTOEXEC_F = r"""\ autoexec.f
ENTER-USERLAND
LOAD test_ecs_suite.f
"""


def capture_uart(sys_obj):
    buf = bytearray()
    sys_obj.uart.on_tx = lambda b: buf.append(b)
    return buf


def uart_text(buf):
    return "".join(
        chr(b) if (0x20 <= b < 0x7F or b in (10, 13, 9, 27)) else ""
        for b in buf)


def run_until_idle(sys_obj, max_steps=800_000_000):
    steps = 0
    while steps < max_steps:
        if sys_obj.cpu.halted:
            break
        if sys_obj.cpu.idle and not sys_obj.uart.has_rx_data:
            break
        batch = sys_obj.run_batch(min(5_000_000, max_steps - steps))
        steps += max(batch, 1)
    return steps


def build_disk(img_path):
    fs = MP64FS(total_sectors=4096)
    fs.format()

    kdos_src = open(KDOS_PATH, "rb").read()
    fs.inject_file("kdos.f", kdos_src, ftype=FTYPE_FORTH, flags=0x02)

    dirs_made = set()
    for _, disk_dir, _ in DISK_FILES:
        parts = disk_dir.strip("/").split("/")
        for i in range(len(parts)):
            d = "/" + "/".join(parts[:i+1])
            if d not in dirs_made:
                fs.mkdir(d.lstrip("/"))
                dirs_made.add(d)

    for name, disk_dir, host_path in DISK_FILES:
        src = open(host_path, "rb").read()
        fs.inject_file(name, src, ftype=FTYPE_FORTH, path=disk_dir)

    test_src = FORTH_HARNESS.encode("utf-8")
    fs.inject_file("test_ecs_suite.f", test_src, ftype=FTYPE_FORTH)

    auto_src = AUTOEXEC_F.encode("utf-8")
    fs.inject_file("autoexec.f", auto_src, ftype=FTYPE_FORTH)

    fs.save(img_path)


def main():
    tmp = tempfile.NamedTemporaryFile(suffix=".img", delete=False)
    img_path = tmp.name
    tmp.close()

    try:
        build_disk(img_path)
        print("[*] Assembling BIOS...")
        with open(BIOS_PATH) as f:
            bios_code = assemble(f.read())
        sys_emu = MegapadSystem(ram_size=1024*1024,
                                ext_mem_size=16*(1 << 20),
                                storage_image=img_path)
        buf = capture_uart(sys_emu)
        sys_emu.load_binary(0, bios_code)
        sys_emu.boot()

        print("[*] Running test suite...")
        steps = run_until_idle(sys_emu)
        text = uart_text(buf)

        print(f"[*] Completed in {steps:,} steps\n")

        # Parse results
        pass_lines = re.findall(r'^PASS: (.+)$', text, re.MULTILINE)
        fail_lines = re.findall(r'^FAIL: (.+)$', text, re.MULTILINE)

        for p in pass_lines:
            print(f"  \u2713 {p}")
        for f_line in fail_lines:
            print(f"  \u2717 {f_line}")

        print()

        # Check for fatal errors (only after [MODULES LOADED])
        fatal = False
        diagnostics = kdos_diagnostics(text)
        if diagnostics:
            print(f"[!] KDOS reported: {', '.join(diagnostics)}")
            fatal = True
        test_section = text[text.find("[MODULES LOADED]"):] if "[MODULES LOADED]" in text else text
        for err_pat in ["ABORT", "STACK"]:
            if err_pat.lower() in test_section.lower():
                idx = test_section.lower().find(err_pat.lower())
                ctx = test_section[max(0, idx-120):idx+120]
                print(f"[!] Fatal: '{err_pat}' detected near: ...{ctx}...")
                fatal = True

        # Extract summary
        m_passed = re.search(r'PASSED:\s*(\d+)', text)
        m_failed = re.search(r'FAILED:\s*(\d+)', text)
        n_passed = int(m_passed.group(1)) if m_passed else 0
        n_failed = int(m_failed.group(1)) if m_failed else -1

        print(f"  Total: {n_passed} passed, {n_failed} failed")

        if "ALL-TESTS-PASSED" in text and not fatal:
            print("\n[\u2713] ALL TESTS PASSED")
            rc = 0
        else:
            print(f"\n[\u2717] TEST FAILURES")
            rc = 1

        if fatal or n_failed != 0:
            print("\n--- UART tail (last 2000 chars) ---")
            print(text[-2000:])

    finally:
        os.unlink(img_path)

    return rc


def test_suite() -> None:
    """The suite as a test, so the test selection tool runs it."""
    assert main() == 0


if __name__ == "__main__":
    sys.exit(main())
