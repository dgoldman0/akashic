# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Live end-to-end Leviathan cross-chip integration suite (Wave 2).

Boots ONE real Leviathan machine on the hosted MegaPad simulator with LM-1's
real C++ chiplet module (``lm1_chiplet.so``, ``runtime=1,mem=512K``) and LM-1's
real 92.6 KiB bootable Lisp runtime image (``lm1.runtime_image``) via
``CHIP-BOOT``, activating ALL FOUR chiplet function classes simultaneously on
port 0:

  - Class 1 (``OBJ-CLASS``): Managed Data + moving GC (``OBJ-START``)
  - Class 2 (``SANDBOX-CLASS``): Live Sandbox VM on LM-1 (``LSBOX-START``)
  - Class 3 (``TASK-CLASS``): Live Lisp / Uroko Tasks on LM-1 (``LTASK-START``)
  - Class 4 (``TILE-CLASS``): Live Borrowed Tile Work (``OP_ASK`` + ``OP_LEND``
    + ``CTL_LEND`` + ``TACC-RELAY`` into LM-1 SRAM)

With ZERO mocks in the execution path, verifies three full verticals:
  1. Part 9c: Real Akashic sandbox plans (typed, scalar, guest trap, budget
     exhaustion) compiled with ``sandbox/compiler.f`` + ``verifier.f`` run
     both locally on MegaPad's reference ``sandbox/vm.f`` and live on LM-1 via
     ``runtime/sandbox-chiplet.f`` -> ``chiplet-bridge.f`` -> ``LSBOX-RUN``
     with exact bit-for-bit parity on class, detail, aux, usage counters, and
     canonical value-codec output bytes.
  2. Part 9f: Two-engine live borrowed tile search — Akashic's real hardware
     tile-engine ``SSEARCH-KERNEL-LINEAR`` scorer is registered on MegaPad via
     ``CHIPLET-SCORER-REGISTER``, while an 8-puzzle best-first search runs live
     on LM-1 via ``CHIPLET-TASK-EVAL-LISP``, calling ``(tile-score)`` across
     the link so MegaPad's tile engine scores candidate batches and relays
     256-byte ``INT32`` score images via ``TACC-RELAY`` straight into LM-1's
     lent SRAM, reaching the exact same optimal goal & depth as MegaPad's local
     1-engine ``PUZZLE-SOLVE-BEST-FIRST``.
  3. Part 9d + 9f: Study's ``knowledge/concept-map.f`` allocates live LM-1
     managed-data handles on the shared heap, survives ``2 OBJ-COLLECT`` moving
     GC, ranks astronomy link suggestions via ``SSEARCH-KERNEL-SIMILAR`` +
     ``SSEARCH-RANK``, adapts via ``CMAP-FEEDBACK``, and releases all handles
     and scorers cleanly on ``CMAP-CLOSE``.
"""

from __future__ import annotations

import os
import re
import struct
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
from toolchain.language.vocabulary import megapad_root  # noqa: E402

MEGAPAD_ROOT = megapad_root(AKASHIC_ROOT)


def _find_lm1() -> Path | None:
    candidates = []
    if os.environ.get("LM1_ROOT"):
        candidates.append(Path(os.environ["LM1_ROOT"]))
    if os.environ.get("FE_WORKSPACE"):
        candidates.append(Path(os.environ["FE_WORKSPACE"]) / "lm1")
    candidates.extend([
        AKASHIC_ROOT.parent / "lm1",
        MEGAPAD_ROOT.parent / "lm1",
    ])
    for cand in candidates:
        if (cand / "emu" / "lm1" / "runtime_image.py").is_file():
            return cand
    return None


LM1_ROOT = _find_lm1()
if LM1_ROOT is None:
    pytest.skip("no sibling lm1 checkout with runtime_image.py", allow_module_level=True)

if str(LM1_ROOT / "emu") not in sys.path:
    sys.path.insert(0, str(LM1_ROOT / "emu"))
os.environ["MEGAPAD_ROOT"] = str(MEGAPAD_ROOT)

from lm1 import chiplet as lm1_chiplet  # noqa: E402
from lm1.runtime_image import build_runtime_image  # noqa: E402
from lm1.word import untag_fixnum  # noqa: E402

from simulator.platform import Topology, create_address_space  # noqa: E402
from simulator.runtime import MegaForthRuntime  # noqa: E402

LIBRARY = lm1_chiplet.ensure_library()
RUNTIME_IMAGE = build_runtime_image()

_REPORT = re.compile(r"<(-?\d+) >")
_HOOK_IDS = iter(range(910_000, 1 << 30))

QUAL_PROFILE_LINES = tuple(
    line
    for line in (
        AKASHIC_ROOT / "local_testing" / "sandbox-qualification-profile.f"
    ).read_text(encoding="utf-8").splitlines()
)

ROOTS = (
    "runtime/sandbox-chiplet.f",
    "sandbox/profile-codec.f",
    "sandbox/compiler.f",
    "sandbox/verifier.f",
    "search/sliding-puzzle.f",
    "knowledge/concept-map.f",
)


def _encode_i64(val: int) -> bytes:
    return struct.pack("<BBHIQq", 2, 0, 0, 0, 8, val)


def _encode_utf8(s: str) -> bytes:
    b = s.encode("utf-8")
    return struct.pack("<BBHIQ", 4, 0, 0, 0, len(b)) + b


def _encode_map(pairs: list[tuple[str, bytes]]) -> bytes:
    """Canonical value-codec.md MAP (keys sorted in strict ascending byte order)."""
    items = sorted(pairs, key=lambda kv: kv[0].encode("utf-8"))
    body = b"".join(_encode_utf8(k) + v for k, v in items)
    return struct.pack("<BBHIQ", 6, 0, 0, len(items), len(body)) + body


def _emit_bytes(buf_expr: str, data: bytes) -> list[str]:
    lines: list[str] = []
    i = 0
    chunk: list[str] = []
    while i + 8 <= len(data):
        q = int.from_bytes(data[i : i + 8], "little", signed=True)
        chunk.append(f"{q} {buf_expr} {i} + !")
        i += 8
        if len(chunk) >= 6:
            lines.append(" ".join(chunk))
            chunk = []
    while i < len(data):
        chunk.append(f"{data[i]} {buf_expr} {i} + C!")
        i += 1
    if chunk:
        lines.append(" ".join(chunk))
    return lines


class LeviathanLiveMachine:
    """Hosted MegaPad simulator booted with LM-1's real 92.6 KiB runtime image
    and Akashic's sandbox, search, and Study concept-map modules."""

    def __init__(self) -> None:
        self.hook_id = next(_HOOK_IDS)
        memory = create_address_space(
            topology=Topology(full_cores=1),
            bank0_size=1 << 20,
            external_size=32 << 20,
            chiplet_ports=1,
        )
        runtime = MegaForthRuntime(memory=memory)
        cfg = (
            f"runtime=1,mem=512K,heap_block=0x10000,region_bytes=0x400,"
            f"hook_id={self.hook_id}"
        )
        runtime.chiplet_ports.attach_module(0, LIBRARY, cfg)
        runtime.chiplet_ports.set_budget(0, 4096)

        now = [0]

        def monotonic_ns() -> int:
            now[0] += 20_000
            return now[0]

        runtime.rtc.bind_monotonic_clock(monotonic_ns)

        # Boot KDOS -> ENTER-USERLAND -> MegaPad chiplet.f -> Akashic closure
        source_root = AKASHIC_ROOT / "akashic"
        sources: list[tuple[str, bytes]] = [
            ("kdos.f", (MEGAPAD_ROOT / "kdos.f").read_bytes()),
            ("userland", b"ENTER-USERLAND\n"),
            ("chiplet.f", (MEGAPAD_ROOT / "chiplet.f").read_bytes()),
        ]
        for rel in dependency_order(source_root, ROOTS):
            sources.append((rel, module_source(source_root / rel)))
        sources.append(("qual-profile", ("\n".join(QUAL_PROFILE_LINES) + "\n").encode()))
        sources.append((
            "harness-setup",
            (
                ': REPORT ( x -- ) ." <" . ." >" ;\n'
                '1048576 ALLOCATE THROW CONSTANT _E2E-ARENA\n'
                'VARIABLE _E2E-PTR\n'
                ': _E2E-RESET ( -- ) _E2E-ARENA _E2E-PTR ! ;\n'
                ': _E2E-ALLOC ( u -- addr ) _E2E-PTR @ 63 + -64 AND DUP ROT + 63 + -64 AND _E2E-PTR ! ;\n'
                ': _E2E-HOST-DRAIN ( host -- ) BEGIN DUP SBOX-HOST-RUN-STATE@ SBOX-VM-RUN-RUNNABLE = WHILE 4096 OVER SBOX-HOST-RUN-SLICE DROP REPEAT DROP ;\n'
                '_E2E-RESET\n'
                'CHIPLET-BIND!\n'
            ).encode(),
        ))
        load_sources(runtime, sources, 1_500_000_000)

        self.memory = memory
        self.runtime = runtime

        # Stage LM-1's real 92.6 KiB runtime image in XMEM and CHIP-BOOT port 0
        img_len = len(RUNTIME_IMAGE)
        img_addr = self.run([f"{img_len} 64 + XMEM-ALLOT REPORT"])[0]
        img_aligned = (img_addr + 63) & ~63
        self.memory.write_bytes(img_aligned, RUNTIME_IMAGE)

        # Bring up ALL FOUR chiplet classes simultaneously on port 0!
        boot_out = self.run([
            "2000 CHIP-DEADLINE !",
            f"{img_aligned} {img_len} 0 CHIP-BOOT REPORT",
            "0 OBJ-START REPORT",
            "0 LSBOX-START REPORT",
            "0 LTASK-START REPORT",
            # Pump control queue a couple times for LM-1's OP_ASK(4) + OP_LEND(4)
            "TILE-SVC-POLL TILE-SVC-POLL TILE-SVC-POLL",
            "CHIPLET-AVAILABLE? REPORT",
            "CHIPLET-MANAGED? REPORT",
            "CHIPLET-SANDBOX? REPORT",
            "CHIPLET-TASKS? REPORT",
            "CHIPLET-TILES? REPORT",
        ])
        assert boot_out == [0, 0, 0, 0, -1, -1, -1, -1, -1], (
            f"all-4-classes Leviathan bring-up failed: {boot_out}"
        )

    def run(self, lines: list[str], steps: int = 800_000_000) -> list[int]:
        raw = _evaluate_program(self.runtime, lines, steps)
        text = raw.decode("latin-1", errors="replace")
        assert "??" not in text and "ABORT" not in text and "not found" not in text.lower(), (
            f"Forth execution failed:\n{text[-2000:]}"
        )
        return [int(v) for v in _REPORT.findall(text)]


@pytest.fixture(scope="module")
def leviathan():
    return LeviathanLiveMachine()


# ---------------------------------------------------------------------------
# Vertical 1 (Part 9c): Real Akashic Sandbox Plans — MegaPad vm.f vs Live LM-1
# ---------------------------------------------------------------------------


def test_live_sandbox_parity_megapad_vm_vs_lm1_chiplet(leviathan: LeviathanLiveMachine) -> None:
    """Compile & verify real Akashic sandbox programs (typed MAP/I64, scalar
    loop + memory, guest trap, instruction exhaustion), run each on MegaPad's
    reference vm.f AND live on LM-1's Class 2 engine, and verify bit-for-bit
    parity on class, detail, aux, usage counters, and canonical result bytes."""
    # 1) Typed-value program: helper sums 1..n (n=10 -> 55), entry reads
    #    MAP {"a": 10, "b": 7}, computes helper(a) + b = 62, returns I64(62).
    typed_ok_src = (
        "FUNCTION helper PARAMS 1 RESULTS 1 LOCALS 1 "
        "LOCAL.SET 0 0 LOCAL.GET 0 1 I64.ADD 1 DO R I64.ADD LOOP RETURN END "
        "FUNCTION run PARAMS 1 RESULTS 1 LOCALS 1 "
        "LOCAL.SET 0 "
        "0 LOCAL.GET 0 V.MAP.VALUE V.I64.GET CALL helper "
        "1 LOCAL.GET 0 V.MAP.VALUE V.I64.GET I64.ADD "
        "V.NEW.I64 RETURN END "
        "ENTRY SIGNATURE 1 run run"
    )
    typed_trap_src = (
        "FUNCTION divzero PARAMS 1 RESULTS 1 LOCALS 0 "
        "V.I64.GET 0 I64.DIV.S V.NEW.I64 RETURN END "
        "ENTRY SIGNATURE 1 divzero divzero"
    )
    typed_abort_src = (
        "FUNCTION bail PARAMS 1 RESULTS 1 LOCALS 0 "
        "DROP ABORT 77 END "
        "ENTRY SIGNATURE 1 bail bail"
    )
    typed_exhaust_src = (
        "FUNCTION spin PARAMS 1 RESULTS 1 LOCALS 0 "
        "V.I64.GET 0 SWAP 0 DO R I64.ADD LOOP V.NEW.I64 RETURN END "
        "ENTRY SIGNATURE 1 spin spin"
    )
    scalar_mem_src = (
        "FUNCTION mix PARAMS 2 RESULTS 1 LOCALS 0 "
        "SWAP 3 I64.MUL I64.ADD RETURN END "
        "FUNCTION compute PARAMS 2 RESULTS 1 LOCALS 0 "
        "CALL mix 0 MEM.STORE64 0 MEM.LOAD64 10 I64.ADD RETURN END "
        "ENTRY compute compute"
    )

    map_input = _encode_map([("a", _encode_i64(10)), ("b", _encode_i64(7))])  # helper(10)=55, +7=62
    i64_input_42 = _encode_i64(42)
    i64_input_500 = _encode_i64(500)

    def run_typed_parity(src: str, inp: bytes, instr_limit: int = 10000) -> tuple[list[int], bytes]:
        lines = [
            "_E2E-RESET",
            "SBOX-PROFILE-SIZE _E2E-ALLOC VALUE _P-PURE",
            "SBOX-PROFILE-LOAD-WORKSPACE-SIZE _E2E-ALLOC VALUE _P-LOAD",
            "_P-PURE _P-LOAD SBOX-PROFILE-PURE-INIT THROW",
            "65536 _E2E-ALLOC VALUE _CWK",
            "8192  _E2E-ALLOC VALUE _ART",
            "65536 _E2E-ALLOC VALUE _VWK",
            "16384 _E2E-ALLOC VALUE _PLAN",
            "32768 _E2E-ALLOC VALUE _WORK",
            "4096  _E2E-ALLOC VALUE _RES-LM1",
            "4096  _E2E-ALLOC VALUE _RES-MP",
            "4096  _E2E-ALLOC VALUE _INP",
            "4096  _E2E-ALLOC VALUE _SRC",
            "SBOX-VM-LIMITS-SIZE _E2E-ALLOC VALUE _VML",
            f"{instr_limit} _VML SBOX-VM-LIMIT-INSTRUCTIONS 8 * + !",
            "1000 _VML SBOX-VM-LIMIT-VALUE-OPS 8 * + !",
            "4096 _VML SBOX-VM-LIMIT-COPY-BYTES 8 * + !",
            "64   _VML SBOX-VM-LIMIT-DATA-STACK 8 * + !",
            "16   _VML SBOX-VM-LIMIT-CALL-FRAMES 8 * + !",
            "8    _VML SBOX-VM-LIMIT-LOOP-FRAMES 8 * + !",
            "256  _VML SBOX-VM-LIMIT-MEMORY-BYTES 8 * + !",
            "SBOX-VALUE-LIMITS-SIZE _E2E-ALLOC VALUE _VALL",
            "_VALL SBOX-VALUE-LIMITS-BEGIN THROW",
            "8    SBOX-VALUE-LIMIT-DEPTH               _VALL SBOX-VALUE-LIMIT! THROW",
            "1024 SBOX-VALUE-LIMIT-BLOB-BYTES          _VALL SBOX-VALUE-LIMIT! THROW",
            "64   SBOX-VALUE-LIMIT-LIST-COUNT          _VALL SBOX-VALUE-LIMIT! THROW",
            "64   SBOX-VALUE-LIMIT-MAP-COUNT           _VALL SBOX-VALUE-LIMIT! THROW",
            "128  SBOX-VALUE-LIMIT-INPUT-NODES         _VALL SBOX-VALUE-LIMIT! THROW",
            "4096 SBOX-VALUE-LIMIT-INPUT-BYTES         _VALL SBOX-VALUE-LIMIT! THROW",
            "128  SBOX-VALUE-LIMIT-OUTPUT-ARENA-NODES  _VALL SBOX-VALUE-LIMIT! THROW",
            "4096 SBOX-VALUE-LIMIT-OUTPUT-ARENA-BYTES  _VALL SBOX-VALUE-LIMIT! THROW",
            "64   SBOX-VALUE-LIMIT-OUTPUT-RESULT-NODES _VALL SBOX-VALUE-LIMIT! THROW",
            "2048 SBOX-VALUE-LIMIT-OUTPUT-RESULT-BYTES _VALL SBOX-VALUE-LIMIT! THROW",
            "_VALL SBOX-VALUE-LIMITS-SEAL THROW",
        ]
        lines += _emit_bytes("_SRC", src.encode("ascii"))
        lines += _emit_bytes("_INP", inp)
        lines += [
            f"_SRC {len(src)} _P-PURE 256 _ART 8192 _CWK SBOX-COMPILE THROW VALUE _AU",
            "_ART _AU SBOX-PLAN-MEASURE THROW VALUE _PU",
            "_ART _AU _P-PURE _PLAN _PU _VWK SBOX-VERIFY THROW",
            # Run 1: Live on LM-1 via SBOX-CHIP-RUN-TYPED!
            f"_PLAN 0 _VML _VALL _INP {len(inp)} _WORK 32768 _RES-LM1 4096 SBOX-CHIP-RUN-TYPED REPORT",
            "_RES-LM1 SBOX-VM-RESULT-VALID? REPORT",
            "_RES-LM1 SBOX-VM-RESULT-CLASS@ REPORT",
            "_RES-LM1 SBOX-VM-RESULT-DETAIL@ REPORT",
            "_RES-LM1 SBOX-VM-RESULT-AUX@ REPORT",
            "_RES-LM1 SBOX-VM-RESULT-USAGE@ REPORT",
            "_RES-LM1 SBOX-VM-RESULT-VALUE-OPS-USAGE@ REPORT",
            "_RES-LM1 SBOX-VM-RESULT-COPY-USAGE@ REPORT",
            "_RES-LM1 SBOX-VM-RESULT-CANDIDATE@ REPORT REPORT REPORT",
            # Run 2: Locally on MegaPad reference sandbox-host.f + sandbox/vm.f!
            "1 CTX-NEW THROW VALUE _HCTX",
            "CTX-F-ACTIVE _HCTX CTX.FLAGS !",
            "SBOX-HOST-INVOCATION-SIZE _E2E-ALLOC VALUE _HOST",
            "_HOST SBOX-HOST-INVOCATION-SIZE 0 FILL",
            f"_HCTX _PLAN 0 _INP {len(inp)} _VALL _VML _HOST SBOX-HOST-INIT THROW",
            "_HOST _E2E-HOST-DRAIN",
            "_RES-MP 4096 _HOST SBOX-HOST-FINISH THROW",
            "_HCTX CTX-FREE",
            "_RES-MP SBOX-VM-RESULT-VALID? REPORT",
            "_RES-MP SBOX-VM-RESULT-CLASS@ REPORT",
            "_RES-MP SBOX-VM-RESULT-DETAIL@ REPORT",
            "_RES-MP SBOX-VM-RESULT-AUX@ REPORT",
            "_RES-MP SBOX-VM-RESULT-USAGE@ REPORT",
            "_RES-MP SBOX-VM-RESULT-VALUE-OPS-USAGE@ REPORT",
            "_RES-MP SBOX-VM-RESULT-COPY-USAGE@ REPORT",
            "_RES-MP SBOX-VM-RESULT-CANDIDATE@ REPORT REPORT REPORT",
        ]
        out = leviathan.run(lines)
        assert out[0] == 0, f"SBOX-CHIP-RUN-TYPED failed with status={out[0]}"
        lm1_valid, lm1_cls, lm1_det, lm1_aux, lm1_iu, lm1_vu, lm1_cu, lm1_cf, lm1_cu_len, lm1_caddr = out[1:11]
        mp_valid, mp_cls, mp_det, mp_aux, mp_iu, mp_vu, mp_cu, mp_cf, mp_cu_len, mp_caddr = out[11:21]
        assert lm1_valid == -1 and mp_valid == -1
        assert lm1_cf == mp_cf
        assert (lm1_cls, lm1_det, lm1_aux) == (mp_cls, mp_det, mp_aux), (
            f"class/detail/aux mismatch: LM1={(lm1_cls, lm1_det, lm1_aux)} vs MP={(mp_cls, mp_det, mp_aux)}"
        )
        assert (lm1_iu, lm1_vu, lm1_cu) == (mp_iu, mp_vu, mp_cu), (
            f"usage mismatch: LM1={(lm1_iu, lm1_vu, lm1_cu)} vs MP={(mp_iu, mp_vu, mp_cu)}"
        )
        lm1_bytes = leviathan.memory.read_bytes(lm1_caddr, lm1_cu_len) if lm1_cf else b""
        mp_bytes = leviathan.memory.read_bytes(mp_caddr, mp_cu_len) if mp_cf else b""
        assert lm1_bytes == mp_bytes, f"canonical output bytes differ: {lm1_bytes!r} vs {mp_bytes!r}"
        return [lm1_cls, lm1_det, lm1_aux, lm1_iu, lm1_vu, lm1_cu], lm1_bytes

    # Case A: Typed MAP + loop + helper call -> OK, exact I64(62)
    meta_ok, payload_ok = run_typed_parity(typed_ok_src, map_input)
    assert meta_ok[0] == 0 and payload_ok == _encode_i64(62)

    # Case B: Divide by zero -> GUEST_TRAP (4), DETAIL = 8 (DIVIDE-BY-ZERO)
    meta_div, payload_div = run_typed_parity(typed_trap_src, i64_input_42)
    assert meta_div[0] == 4 and meta_div[1] == 8 and payload_div == b""

    # Case C: Explicit abort -> GUEST_TRAP (4), DETAIL = 20, AUX = 77
    meta_ab, payload_ab = run_typed_parity(typed_abort_src, i64_input_42)
    assert meta_ab[0] == 4 and meta_ab[1] == 20 and meta_ab[2] == 77 and payload_ab == b""

    # Case D: Instruction exhaustion -> RESOURCE_EXHAUSTED (5), DETAIL = 1
    meta_ex, payload_ex = run_typed_parity(typed_exhaust_src, i64_input_500, instr_limit=50)
    assert meta_ex[0] == 5 and meta_ex[1] == 1 and payload_ex == b""

    # Case E: Scalar qualification plan with linear memory & helper call (10, -7 -> 10*3 + -7 + 10 = 33)
    lines = [
        "_E2E-RESET",
        "SBOX-PROFILE-SIZE _E2E-ALLOC VALUE _P-QUAL",
        "SBOX-PROFILE-LOAD-WORKSPACE-SIZE _E2E-ALLOC VALUE _P-LOAD",
        "_P-QUAL _P-LOAD SBOX-QUALIFICATION-INIT THROW",
        "65536 _E2E-ALLOC VALUE _CWK",
        "8192  _E2E-ALLOC VALUE _ART",
        "65536 _E2E-ALLOC VALUE _VWK",
        "16384 _E2E-ALLOC VALUE _PLAN",
        "32768 _E2E-ALLOC VALUE _WORK",
        "256   _E2E-ALLOC VALUE _RES-LM1",
        "256   _E2E-ALLOC VALUE _RES-MP",
        "64    _E2E-ALLOC VALUE _ARGS",
        "4096  _E2E-ALLOC VALUE _SRC",
        "SBOX-VM-LIMITS-SIZE _E2E-ALLOC VALUE _VML",
        "10000 _VML SBOX-VM-LIMIT-INSTRUCTIONS 8 * + !",
        "1000  _VML SBOX-VM-LIMIT-VALUE-OPS 8 * + !",
        "4096  _VML SBOX-VM-LIMIT-COPY-BYTES 8 * + !",
        "64    _VML SBOX-VM-LIMIT-DATA-STACK 8 * + !",
        "16    _VML SBOX-VM-LIMIT-CALL-FRAMES 8 * + !",
        "8     _VML SBOX-VM-LIMIT-LOOP-FRAMES 8 * + !",
        "128   _VML SBOX-VM-LIMIT-MEMORY-BYTES 8 * + !",
        "10 _ARGS !  -7 _ARGS 8 + !",
    ]
    lines += _emit_bytes("_SRC", scalar_mem_src.encode("ascii"))
    lines += [
        f"_SRC {len(scalar_mem_src)} _P-QUAL 128 _ART 8192 _CWK SBOX-COMPILE THROW VALUE _AU",
        "_ART _AU SBOX-PLAN-MEASURE THROW VALUE _PU",
        "_ART _AU _P-QUAL _PLAN _PU _VWK SBOX-VERIFY THROW",
        "_PLAN 0 _VML _ARGS 2 _WORK 32768 _RES-LM1 SBOX-CHIP-RUN-SCALAR REPORT",
        "_RES-LM1 _SVM-SCALAR-RESULT-VALID? REPORT",
        "_RES-LM1 _SVM-SCALAR-RESULT-CLASS@ REPORT",
        "_RES-LM1 _SVM-SCALAR-RESULT-USAGE@ REPORT",
        "_RES-LM1 _SVM-SCALAR-RESULT-COUNT@ REPORT",
        "0 _RES-LM1 _SVM-SCALAR-RESULT-CELL@ DROP REPORT",
        # Reference MegaPad vm.f scalar run
        "SBOX-BINDING-SIZE _E2E-ALLOC VALUE _BIND",
        "_PLAN _BIND SBOX-BINDING-PURE-INIT THROW",
        "_PLAN _VML _SVM-MEASURE THROW VALUE _VMU",
        "_VMU _E2E-ALLOC VALUE _VM",
        "_PLAN _BIND 0 _ARGS 2 _VML _VM _VMU _SVM-SCALAR-INIT THROW",
        "10000 _VM SBOX-VM-RUN-SLICE DROP",
        "_RES-MP _VM _SVM-SCALAR-FINISH THROW",
        "_RES-MP _SVM-SCALAR-RESULT-VALID? REPORT",
        "_RES-MP _SVM-SCALAR-RESULT-CLASS@ REPORT",
        "_RES-MP _SVM-SCALAR-RESULT-USAGE@ REPORT",
        "_RES-MP _SVM-SCALAR-RESULT-COUNT@ REPORT",
        "0 _RES-MP _SVM-SCALAR-RESULT-CELL@ DROP REPORT",
    ]
    sout = leviathan.run(lines)
    assert sout[0] == 0
    assert sout[1:6] == sout[6:11] == [-1, 0, sout[3], 1, 33], (
        f"scalar parity mismatch: LM1={sout[1:6]} vs MP={sout[6:11]}"
    )


# ---------------------------------------------------------------------------
# Vertical 2 (Part 9f): Live Two-Engine Borrowed Tile Search (8-Puzzle)
# ---------------------------------------------------------------------------


LM1_PUZZLE_SEARCH_LISP = """
(defun swap-cells (st p1 p2)
  (let* ((s1 (* p1 4))
         (s2 (* p2 4))
         (v1 (bit-and (shr st s1) 15))
         (v2 (bit-and (shr st s2) 15))
         (st1 (bit-or (bit-xor st (shl v1 s1)) (shl v2 s1))))
    (bit-or (bit-xor st1 (shl v2 s2)) (shl v1 s2))))

(defun find-blank (st)
  (let ((i 0) (found 0))
    (while (< i 9)
      (if (= (bit-and (shr st (* i 4)) 15) 0)
        (progn (set! found i) (set! i 9))
        (set! i (+ i 1))))
    found))

(defun write-puzzle-row (st row-idx)
  (let ((base (* row-idx 64)) (p 0))
    (while (< p 9)
      (let ((tile (bit-and (shr st (* p 4)) 15)))
        (when (> tile 0)
          (let* ((tp (- tile 1))
                 (dr (- (/ p 3) (/ tp 3)))
                 (dc (- (mod p 3) (mod tp 3))))
            (when (< dr 0) (set! dr (- 0 dr)))
            (when (< dc 0) (set! dc (- 0 dc)))
            (tile-put-byte (+ base tp) (+ dr dc)))))
      (set! p (+ p 1)))))

(defun expand-state (st)
  (let* ((b (find-blank st))
         (r (/ b 3))
         (c (mod b 3))
         (out nil))
    (when (> r 0) (set! out (cons (swap-cells st b (- b 3)) out)))
    (when (< r 2) (set! out (cons (swap-cells st b (+ b 3)) out)))
    (when (> c 0) (set! out (cons (swap-cells st b (- b 1)) out)))
    (when (< c 2) (set! out (cons (swap-cells st b (+ b 1)) out)))
    out))

(defun seen-p (st lst)
  (let ((cur lst) (found nil))
    (while (consp cur)
      (if (= (car cur) st)
        (progn (set! found t) (set! cur nil))
        (set! cur (cdr cur))))
    found))

(defun insert-node (node front)
  (if (null front)
    (cons node nil)
    (if (> (car node) (car (car front)))
      (cons node front)
      (cons (car front) (insert-node node (cdr front))))))

(defun solve-puzzle-borrowed (root kid)
  (let ((goal 2271560481)
        (front (cons (cons 0 (cons root 0)) nil))
        (visited (cons root nil))
        (found-depth -1)
        (expansions 0))
    (if (= root goal)
      0
      (progn
        (while (and (consp front) (< expansions 60) (< found-depth 0))
          (let* ((top (car front))
                 (st (car (cdr top)))
                 (depth (cdr (cdr top))))
            (set! front (cdr front))
            (set! expansions (+ expansions 1))
            (tile-mem-clear 256)
            (let ((kids (expand-state st))
                  (cand nil)
                  (cnt 0))
              (while (consp kids)
                (let ((ch (car kids)))
                  (if (= ch goal)
                    (set! found-depth (+ depth 1))
                    (when (null (seen-p ch visited))
                      (set! visited (cons ch visited))
                      (write-puzzle-row ch cnt)
                      (set! cand (cons ch cand))
                      (set! cnt (+ cnt 1)))))
                (set! kids (cdr kids)))
              (when (and (< found-depth 0) (> cnt 0))
                (let ((imgs (tile-score kid cnt (* cnt 64))))
                  (if (> imgs 0)
                    (let ((rev nil) (p cand))
                      (while (consp p)
                        (set! rev (cons (car p) rev))
                        (set! p (cdr p)))
                      (let ((idx 0) (q rev))
                        (while (consp q)
                          (let ((pri (- (tile-get-i32 idx) (+ depth 1))))
                            (set! front (insert-node (cons pri (cons (car q) (+ depth 1))) front)))
                          (set! idx (+ idx 1))
                          (set! q (cdr q)))))
                    (set! found-depth -99)))))))
        found-depth))))
"""


def _pack_board(cells: list[int]) -> int:
    val = 0
    for i, c in enumerate(cells):
        val |= (c & 0xF) << (4 * i)
    return val


def test_live_two_engine_borrowed_tile_search_8puzzle_parity(
    leviathan: LeviathanLiveMachine,
) -> None:
    """Register Akashic's hardware tile-engine linear scorer on MegaPad, solve
    8-puzzle locally (1-engine) and live across both chips (search on LM-1,
    scoring on MegaPad tile engine via TACC-RELAY into LM-1 SRAM), and verify
    identical optimal solution depth."""
    # Start board 4 moves from goal [1,2,3,4,5,6,7,8,0]:
    # Move sequence from goal: blank 8->5->4->3->0
    # Goal: [1,2,3, 4,5,6, 7,8,0]
    # 8<->5: [1,2,3, 4,5,0, 7,8,6]
    # 5<->4: [1,2,3, 4,0,5, 7,8,6]
    # 4<->3: [1,2,3, 0,4,5, 7,8,6]
    # 3<->0: [0,2,3, 1,4,5, 7,8,6]
    start_4 = _pack_board([0, 2, 3, 1, 4, 5, 7, 8, 6])
    # 6 moves from goal: add 0<->1, 1<->2 -> [2,3,0, 1,4,5, 7,8,6]
    start_6 = _pack_board([2, 3, 0, 1, 4, 5, 7, 8, 6])

    lisp_bytes = LM1_PUZZLE_SEARCH_LISP.encode("ascii")

    # 1) Register Akashic's real SSEARCH-KERNEL-LINEAR scorer with PUZZLE-INIT-WEIGHTS
    #    on MegaPad via CHIPLET-SCORER-REGISTER (binds directly to chiplet.f TILE-SVC!)
    #    and solve start_4 & start_6 locally on MegaPad via PUZZLE-SOLVE-BEST-FIRST.
    setup_lines = [
        "_E2E-RESET",
        "64 _E2E-ALLOC VALUE _PZ-W",
        "_PZ-W PUZZLE-INIT-WEIGHTS",
        "SSEARCH-LINEAR-SIZE _E2E-ALLOC VALUE _PZ-LP",
        "_PZ-W 1 0 SSEARCH-MODE-S8 _PZ-LP SSEARCH-LINEAR-INIT THROW",
        "' SSEARCH-KERNEL-LINEAR _PZ-LP _PZ-LP SSEARCH-LINEAR-FLAGS 77 1 CHIPLET-SCORER-REGISTER THROW VALUE _PZ-KID",
        # Solve locally (1-engine MegaPad)
        "256 16 16 64 SSEARCH-WS-BYTES VALUE _PZ-WSU",
        "_PZ-WSU _E2E-ALLOC VALUE _PZ-WSB",
        "_PZ-WSB _PZ-WSU 256 16 16 64 SSEARCH-WS-INIT THROW VALUE _PZ-WS",
        "SSEARCH-RESULT-SIZE _E2E-ALLOC VALUE _PZ-R1",
        "SSEARCH-RESULT-SIZE _E2E-ALLOC VALUE _PZ-R2",
        f"{start_4} 200 16 _PZ-WS _PZ-R1 PUZZLE-SOLVE-BEST-FIRST REPORT",
        "_PZ-R1 SSEARCH-RES.DEPTH@ REPORT",
        "_PZ-R1 SSEARCH-RES.STATE@ REPORT",
        f"{start_6} 200 16 _PZ-WS _PZ-R2 PUZZLE-SOLVE-BEST-FIRST REPORT",
        "_PZ-R2 SSEARCH-RES.DEPTH@ REPORT",
        "_PZ-R2 SSEARCH-RES.STATE@ REPORT",
        "_PZ-KID REPORT",
        f"{len(lisp_bytes) + 64} _E2E-ALLOC VALUE _LISP-BUF",
        "_LISP-BUF REPORT",
    ]
    out = leviathan.run(setup_lines)
    st4_mp, d4_mp, goal4_mp = out[0:3]
    st6_mp, d6_mp, goal6_mp = out[3:6]
    kid, lisp_buf_addr = out[6:8]
    assert st4_mp == 2 and d4_mp == 4 and goal4_mp == 0x087654321
    assert st6_mp == 2 and d6_mp == 6 and goal6_mp == 0x087654321
    assert kid >= 1

    # Stage the LM-1 Lisp puzzle solver + verify (tile-ready?) live on LM-1
    leviathan.memory.write_bytes(lisp_buf_addr, lisp_bytes)
    tr_check = b"(tile-ready?)"
    tr_addr = lisp_buf_addr + len(lisp_bytes) + 16
    leviathan.memory.write_bytes(tr_addr, tr_check)
    tr_ior, tr_val = leviathan.run([
        f"{tr_addr} {len(tr_check)} 0 0 CHIPLET-TASK-EVAL-LISP REPORT REPORT"
    ])
    assert tr_ior == 0 and tr_val == 13  # LM-1 T == 13

    # 2) Run the exact same 8-puzzle search live on LM-1, borrowing MegaPad's
    #    hardware tile engine via (tile-score kid count in-len) -> TACC-RELAY!
    for start_state, expected_depth in ((start_4, d4_mp), (start_6, d6_mp)):
        args_addr = tr_addr + 64
        leviathan.memory.write_bytes(
            args_addr,
            struct.pack("<QQ", start_state << 1, kid << 1),
        )
        ior, tag = leviathan.run([
            f"{lisp_buf_addr} {len(lisp_bytes)} {args_addr} 2 LTASK-SUBMIT-LISP-ARGS REPORT REPORT"
        ])
        assert ior == 0 and tag > 0
        st, raw_depth, detail = leviathan.run([f"{tag} LTASK-AWAIT REPORT REPORT _LT-LAST-DETAIL @ REPORT"])
        assert st == 0, f"LM-1 borrowed-tile search failed: st={st}, raw={raw_depth}, detail={detail}"
        lm1_depth = untag_fixnum(raw_depth)
        assert lm1_depth == expected_depth, (
            f"2-engine LM-1 depth={lm1_depth} != 1-engine MegaPad depth={expected_depth}"
        )

    # Clean up registered scorer under owner (77, 1)
    assert leviathan.run(["77 1 CHIPLET-OWNER-RELEASE REPORT"]) == [0]


# ---------------------------------------------------------------------------
# Vertical 3 (Parts 9d + 9f): Study Concept Map + Live LM-1 Managed Data + GC
# ---------------------------------------------------------------------------


def test_live_study_concept_map_managed_data_moving_gc_and_similarity(
    leviathan: LeviathanLiveMachine,
) -> None:
    """Run Study's knowledge/concept-map.f on live LM-1 managed data (Class 1),
    verify real shared-heap handles survive full moving GC (2 OBJ-COLLECT),
    rank astronomy link suggestions via SSEARCH-KERNEL-SIMILAR, learn from user
    feedback, and cleanly release every handle & scorer on CMAP-CLOSE."""
    concepts = [
        ("Mars", "urn:study:mars", "mars red rocky planet crater iron oxide olympus mons phobos deimos terrestrial"),
        ("Phobos", "urn:study:phobos", "mars inner rocky moon stickney crater tidal orbit asteroid phobos"),
        ("Deimos", "urn:study:deimos", "mars outer rocky moon smooth regolith crater orbit phobos deimos"),
        ("Jupiter", "urn:study:jupiter", "jupiter gas giant great red spot magnetosphere europa ganymede io"),
        ("Europa", "urn:study:europa", "jupiter icy moon subsurface ocean lineae galilean europa"),
        ("Saturn", "urn:study:saturn", "saturn ringed gas giant cassini division titan enceladus hexagonal storm"),
    ]
    lines = [
        "_E2E-RESET",
        "16 32 CMAP-MEASURE VALUE _CM-U",
        "_CM-U _E2E-ALLOC VALUE _CM-BUF",
        "_CM-BUF _CM-U 16 32 88 1 CMAP-INIT THROW VALUE _CM",
        "256 _E2E-ALLOC VALUE _S-T",
        "256 _E2E-ALLOC VALUE _S-U",
        "512 _E2E-ALLOC VALUE _S-B",
        "64  _E2E-ALLOC VALUE _OUT-IDS",
        "64  _E2E-ALLOC VALUE _OUT-SC",
    ]
    for idx, (title, uri, body) in enumerate(concepts, start=1):
        lines += _emit_bytes("_S-T", title.encode("utf-8"))
        lines += _emit_bytes("_S-U", uri.encode("utf-8"))
        lines += _emit_bytes("_S-B", body.encode("utf-8"))
        lines.append(
            f"_S-T {len(title)} _S-U {len(uri)} {idx} _S-B {len(body)} _CM CMAP-CONCEPT-ADD THROW VALUE _C{idx}"
        )
    lines += [
        # Confirm real LM-1 managed-data handles were allocated on shared heap!
        "_C1 _CM CMAP-CONCEPT-HANDLE@ REPORT",
        "_C4 _CM CMAP-CONCEPT-HANDLE@ REPORT",
        # Add known links: Mars(1)-Phobos(2), Jupiter(4)-Europa(5)
        "_C1 _C2 1 10 -1 _CM CMAP-LINK-ADD THROW",
        "_C4 _C5 1 10 -1 _CM CMAP-LINK-ADD THROW",
        # Trigger full LM-1 moving GC (2 OBJ-COLLECT) while concept handles are live!
        "2 OBJ-COLLECT REPORT",
        # Suggest links for Mars(1): Deimos(3) shares mars/moon/orbit vocabulary -> should rank #1!
        "_C1 _OUT-IDS _OUT-SC 4 _CM CMAP-SUGGEST-LINKS THROW REPORT",
        "_OUT-IDS @ REPORT",
        "_OUT-IDS 8 + @ REPORT",
        # Apply preference feedback favoring Jupiter(4) over Deimos(3) for Mars(1)
        "_C1 _C4 _C3 _CM CMAP-FEEDBACK REPORT REPORT",
        # Cleanly close map (drops managed handles & unregisters similarity scorer)
        "_CM CMAP-CLOSE REPORT",
        # Trigger another moving GC & verify clean owner release with zero leaks
        "2 OBJ-COLLECT REPORT",
        "88 1 CHIPLET-OWNER-RELEASE REPORT",
    ]
    out = leviathan.run(lines)
    h1, h4, gc1, found, top1, top2, fb_st, fb_upd, close_st, gc2, rel_st = out
    assert h1 != 0 and h4 != 0, f"expected live LM-1 managed handles, got {(h1, h4)}"
    assert gc1 == 0
    assert found >= 2
    assert top1 == 3, f"expected Deimos(3) top-ranked for Mars(1), got top1={top1}, top2={top2}"
    assert fb_st == 0 and close_st == 0 and gc2 == 0 and rel_st == 0
