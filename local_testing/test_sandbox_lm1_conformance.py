# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Broader Akashic sandbox conformance suite against live LM-1 (Part 9c).

Boots ONE real Leviathan machine on the hosted MegaPad simulator with LM-1's
real C++ chiplet module (``lm1_chiplet.so``) and 92.6 KiB runtime image
(``lm1-runtime.bin`` / ``lm1.runtime_image``), activating all four chiplet
classes on port 0, and verifies:

1. All 40 golden scalar corpus cases from ``sandbox-vm-golden.f`` (SCALAR-A
   and SCALAR-B) run bit-for-bit identically on MegaPad's reference
   ``sandbox/vm.f`` and live on LM-1 via ``SBOX-CHIP-RUN-SCALAR`` (class,
   detail, aux, instruction usage, result count, and every result cell).
2. All 28 golden typed-value corpus cases from ``sandbox-vm-golden.f``
   (VALUE-A, VALUE-B, VALUE-C) run bit-for-bit identically on MegaPad's
   reference ``sandbox-host.f`` / ``sandbox/vm.f`` and live on LM-1 via
   ``SBOX-CHIP-RUN-TYPED`` (class, detail, aux, instruction/value-op/copy
   usage, and exact canonical ``value-codec.md`` output bytes).
3. Limit sweeps (instruction budget, data stack, call frames, loop frames,
   value-op budget, copy budget, output nodes, output bytes) match bit-for-bit
   between MegaPad's ``sandbox/vm.f`` and LM-1.
4. ``runtime/sandbox-job-service.f`` offloads verified pure sandbox jobs
   asynchronously to LM-1 (confirmed via ``SBOX-JOB-SERVICE-CHIPLET-RUNS@``),
   delivers valid sealed ``SBOX-VM-RESULT`` envelopes through ``POLL``,
   ``TICK``, ``RESULT-MEASURE``, and ``RESULT-TAKE``, handles ``CANCEL``,
   ``OWNER-DRAIN``, ``CLOSE``/``DRAIN``/``RELEASE``, passes
   ``SBOX-JOB-SERVICE-AUDIT``, and leaks zero heap bytes.
5. Leviathan Desk image composition (``toolchain/image/build.py``) stages
   MegaPad's ``chiplet.f`` and ``lm1-runtime.bin``, boots all four classes on
   port 0 when LM-1 is attached, and binds them through ``chiplet-bridge.f``.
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

from simulator.platform import Topology, create_address_space  # noqa: E402
from simulator.runtime import MegaForthRuntime  # noqa: E402

LIBRARY = lm1_chiplet.ensure_library()
RUNTIME_IMAGE = build_runtime_image()

_REPORT = re.compile(r"<(-?\d+) >")
_HOOK_IDS = iter(range(920_000, 1 << 30))

QUAL_PROFILE_LINES = tuple(
    line
    for line in (
        AKASHIC_ROOT / "local_testing" / "sandbox-qualification-profile.f"
    ).read_text(encoding="utf-8").splitlines()
)

ROOTS = (
    "runtime/sandbox-job-service.f",
    "runtime/sandbox-chiplet.f",
    "runtime/sandbox-build.f",
    "sandbox/profile-codec.f",
    "sandbox/compiler.f",
    "sandbox/verifier.f",
)


def _encode_null() -> bytes:
    return struct.pack("<BBHIQ", 0, 0, 0, 0, 0)


def _encode_bool(flag: bool) -> bytes:
    return struct.pack("<BBHIQq", 1, 0, 0, 0, 8, -1 if flag else 0)


def _encode_i64(val: int) -> bytes:
    return struct.pack("<BBHIQq", 2, 0, 0, 0, 8, val)


def _encode_bytes(data: bytes) -> bytes:
    return struct.pack("<BBHIQ", 3, 0, 0, 0, len(data)) + data


def _encode_utf8(s: str) -> bytes:
    b = s.encode("utf-8")
    return struct.pack("<BBHIQ", 4, 0, 0, 0, len(b)) + b


def _encode_list(items: list[bytes]) -> bytes:
    body = b"".join(items)
    return struct.pack("<BBHIQ", 5, 0, 0, len(items), len(body)) + body


def _encode_map(pairs: list[tuple[str, bytes]]) -> bytes:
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


def _fnv1a64(data: bytes) -> int:
    h = 0xCBF29CE484222325
    for b in data:
        h = ((h ^ b) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return h - (1 << 64) if h >= (1 << 63) else h


# 40 golden scalar cases from sandbox-vm-golden.f (SCALAR-A + SCALAR-B)
SCALAR_CASES: list[tuple[str, str, list[int], int, int]] = [
    # (name, source, args, mem_bytes, instr_budget)
    ("add", "FUNCTION add PARAMS 2 RESULTS 1 LOCALS 0 I64.ADD RETURN END ENTRY main add", [3, 4], 64, 100000),
    ("stack", "FUNCTION s PARAMS 0 RESULTS 12 LOCALS 0 1 2 SWAP 3 OVER ROT 4 5 NIP TUCK 6 7 2SWAP 8 9 2OVER 2DUP 2DROP DROP DUP RETURN END ENTRY main s", [], 64, 100000),
    ("arith", "FUNCTION a PARAMS 0 RESULTS 13 LOCALS 0 7 3 I64.ADD 7 3 I64.SUB -7 3 I64.MUL -7 2 I64.DIV.S -7 2 I64.REM.S -7 2 I64.DIVMOD.S 5 I64.NEG -9 I64.ABS 3 8 I64.MIN.S 3 8 I64.MAX.S 41 I64.INC 43 I64.DEC RETURN END ENTRY main a", [], 64, 100000),
    ("compare", "FUNCTION c PARAMS 0 RESULTS 13 LOCALS 0 1 1 I64.EQ -1 1 I64.NE -1 1 I64.LT.S -1 1 I64.LE.S -1 1 I64.GT.S -1 1 I64.GE.S -1 1 I64.LT.U -1 1 I64.LE.U -1 1 I64.GT.U -1 1 I64.GE.U 0 I64.ZERO? -5 I64.NEGATIVE? 0 I64.POSITIVE? RETURN END ENTRY main c", [], 64, 100000),
    ("bits", "FUNCTION b PARAMS 0 RESULTS 8 LOCALS 0 12 10 I64.AND 12 10 I64.OR 12 10 I64.XOR 12 I64.NOT 1 63 I64.SHL -1 1 I64.SHR.U 3 0 I64.SHL -1 63 I64.SHR.U RETURN END ENTRY main b", [], 64, 100000),
    ("edges", "FUNCTION e PARAMS 0 RESULTS 6 LOCALS 0 -9223372036854775808 I64.NEG -9223372036854775808 I64.ABS 9223372036854775807 I64.INC -9223372036854775808 I64.DEC 9223372036854775807 2 I64.MUL -9223372036854775808 -1 I64.ADD RETURN END ENTRY main e", [], 64, 100000),
    ("div0", "FUNCTION d PARAMS 0 RESULTS 1 LOCALS 0 7 0 I64.DIV.S RETURN END ENTRY main d", [], 64, 100000),
    ("rem0", "FUNCTION d PARAMS 0 RESULTS 1 LOCALS 0 7 0 I64.REM.S RETURN END ENTRY main d", [], 64, 100000),
    ("divmod0", "FUNCTION d PARAMS 0 RESULTS 2 LOCALS 0 7 0 I64.DIVMOD.S RETURN END ENTRY main d", [], 64, 100000),
    ("div-overflow", "FUNCTION d PARAMS 0 RESULTS 1 LOCALS 0 -9223372036854775808 -1 I64.DIV.S RETURN END ENTRY main d", [], 64, 100000),
    ("rem-overflow", "FUNCTION d PARAMS 0 RESULTS 1 LOCALS 0 -9223372036854775808 -1 I64.REM.S RETURN END ENTRY main d", [], 64, 100000),
    ("divmod-overflow", "FUNCTION d PARAMS 0 RESULTS 2 LOCALS 0 -9223372036854775808 -1 I64.DIVMOD.S RETURN END ENTRY main d", [], 64, 100000),
    ("shl-64", "FUNCTION s PARAMS 0 RESULTS 1 LOCALS 0 1 64 I64.SHL RETURN END ENTRY main s", [], 64, 100000),
    ("shl-negative", "FUNCTION s PARAMS 0 RESULTS 1 LOCALS 0 1 -1 I64.SHL RETURN END ENTRY main s", [], 64, 100000),
    ("shr-64", "FUNCTION s PARAMS 0 RESULTS 1 LOCALS 0 1 64 I64.SHR.U RETURN END ENTRY main s", [], 64, 100000),
    ("memory", "FUNCTION m PARAMS 0 RESULTS 5 LOCALS 0 MEM.SIZE 42 0 MEM.STORE8 0 MEM.LOAD8.U -2 8 MEM.STORE64 8 MEM.LOAD64 255 63 MEM.STORE8 63 MEM.LOAD8.U 9 MEM.LOAD8.U RETURN END ENTRY main m", [], 64, 100000),
    ("bulk", "FUNCTION m PARAMS 0 RESULTS 4 LOCALS 0 0 16 7 MEM.FILL 0 3 16 MEM.MOVE 3 0 16 MEM.MOVE 1 MEM.LOAD8.U 4 MEM.LOAD8.U 18 MEM.LOAD8.U 0 MEM.LOAD64 RETURN END ENTRY main m", [], 64, 100000),
    ("load-oob", "FUNCTION m PARAMS 0 RESULTS 1 LOCALS 0 64 MEM.LOAD8.U RETURN END ENTRY main m", [], 64, 100000),
    ("store-oob", "FUNCTION m PARAMS 0 RESULTS 0 LOCALS 0 1 -1 MEM.STORE8 RETURN END ENTRY main m", [], 64, 100000),
    ("load64-misaligned", "FUNCTION m PARAMS 0 RESULTS 1 LOCALS 0 4 MEM.LOAD64 RETURN END ENTRY main m", [], 64, 100000),
    ("store64-edge", "FUNCTION m PARAMS 0 RESULTS 0 LOCALS 0 1 64 MEM.STORE64 RETURN END ENTRY main m", [], 64, 100000),
    ("move-negative", "FUNCTION m PARAMS 0 RESULTS 0 LOCALS 0 0 8 -1 MEM.MOVE RETURN END ENTRY main m", [], 64, 100000),
    ("move-source-oob", "FUNCTION m PARAMS 0 RESULTS 0 LOCALS 0 60 0 8 MEM.MOVE RETURN END ENTRY main m", [], 64, 100000),
    ("move-destination-oob", "FUNCTION m PARAMS 0 RESULTS 0 LOCALS 0 0 60 8 MEM.MOVE RETURN END ENTRY main m", [], 64, 100000),
    ("fill-oob", "FUNCTION m PARAMS 0 RESULTS 0 LOCALS 0 60 8 1 MEM.FILL RETURN END ENTRY main m", [], 64, 100000),
    ("control-zero", "FUNCTION control PARAMS 1 RESULTS 1 LOCALS 0 DUP IF 10 I64.ADD ELSE 20 I64.ADD THEN RETURN END ENTRY main control", [0], 64, 100000),
    ("control-five", "FUNCTION control PARAMS 1 RESULTS 1 LOCALS 0 DUP IF 10 I64.ADD ELSE 20 I64.ADD THEN RETURN END ENTRY main control", [5], 64, 100000),
    ("while", "FUNCTION count PARAMS 0 RESULTS 1 LOCALS 1 0 LOCAL.SET 0 BEGIN LOCAL.GET 0 3 I64.LT.S WHILE LOCAL.GET 0 I64.INC LOCAL.SET 0 REPEAT LOCAL.GET 0 RETURN END ENTRY main count", [], 64, 100000),
    ("until", "FUNCTION u PARAMS 1 RESULTS 1 LOCALS 0 BEGIN I64.DEC DUP I64.ZERO? UNTIL 7 I64.ADD RETURN END ENTRY main u", [4], 64, 100000),
    ("loops", "FUNCTION loops PARAMS 0 RESULTS 1 LOCALS 1 0 LOCAL.SET 0 3 0 DO 2 0 DO R LOCAL.GET 0 I64.ADD LOCAL.SET 0 LOOP R LOCAL.GET 0 I64.ADD LOCAL.SET 0 LOOP LOCAL.GET 0 RETURN END ENTRY main loops", [], 64, 100000),
    ("plus-loop", "FUNCTION p PARAMS 0 RESULTS 2 LOCALS 1 0 10 0 DO R I64.ADD 3 +LOOP -10 0 DO R LOCAL.GET 0 I64.ADD LOCAL.SET 0 -4 +LOOP LOCAL.GET 0 RETURN END ENTRY main p", [], 64, 100000),
    ("zero-trip", "FUNCTION z PARAMS 0 RESULTS 1 LOCALS 0 5 5 5 DO I64.INC LOOP RETURN END ENTRY main z", [], 64, 100000),
    ("zero-step", "FUNCTION z PARAMS 0 RESULTS 0 LOCALS 0 5 0 DO 0 +LOOP RETURN END ENTRY main z", [], 64, 100000),
    ("loop-overflow", "FUNCTION z PARAMS 0 RESULTS 0 LOCALS 0 -9223372036854775808 9223372036854775806 DO 5 +LOOP RETURN END ENTRY main z", [], 64, 100000),
    ("locals", "FUNCTION l PARAMS 2 RESULTS 4 LOCALS 3 LOCAL.TEE 0 LOCAL.SET 1 5 LOCAL.TEE 2 LOCAL.GET 0 LOCAL.GET 1 I64.SUB LOCAL.GET 2 RETURN END ENTRY main l", [11, 31], 64, 100000),
    ("calls", "FUNCTION primary PARAMS 1 RESULTS 1 LOCALS 1 DUP LOCAL.SET 0 CALL helper LOCAL.GET 0 I64.ADD RETURN END FUNCTION helper PARAMS 1 RESULTS 1 LOCALS 2 5 LOCAL.SET 1 2 I64.MUL LOCAL.GET 1 I64.ADD RETURN END ENTRY main primary", [6], 64, 100000),
    ("recurse", "FUNCTION fact PARAMS 1 RESULTS 1 LOCALS 0 DUP 1 I64.LE.S IF DROP 1 RETURN THEN DUP I64.DEC CALL fact I64.MUL RETURN END ENTRY main fact", [5], 64, 100000),
    ("deep-stack", "FUNCTION deep PARAMS 0 RESULTS 1 LOCALS 0 1 2 3 4 5 6 7 8 9 10 I64.ADD I64.ADD I64.ADD I64.ADD I64.ADD I64.ADD I64.ADD I64.ADD I64.ADD RETURN END ENTRY main deep", [], 64, 100000),
    ("nested-loops", "FUNCTION n PARAMS 0 RESULTS 1 LOCALS 0 0 2 0 DO 2 0 DO 2 0 DO 2 0 DO I64.INC LOOP LOOP LOOP LOOP RETURN END ENTRY main n", [], 64, 100000),
    ("explicit-stop", "FUNCTION a PARAMS 0 RESULTS 1 LOCALS 0 1 2 I64.ADD DROP ABORT 513 END ENTRY main a", [], 64, 100000),
    ("spin", "FUNCTION spin PARAMS 0 RESULTS 0 LOCALS 0 BEGIN NOP AGAIN END ENTRY main spin", [], 64, 200),
    ("sum", "FUNCTION sum PARAMS 1 RESULTS 1 LOCALS 1 0 SWAP 0 DO R I64.ADD DUP 1 I64.AND IF 3 I64.MUL ELSE 1 I64.SHR.U THEN LOOP RETURN END ENTRY main sum", [9], 64, 100000),
]

_LIST_12 = _encode_list([_encode_i64(1), _encode_i64(2)])
_MAP_AB = _encode_map([("a", _encode_i64(1)), ("b", _encode_bool(True))])

# 28 golden typed-value cases from sandbox-vm-golden.f (VALUE-A + VALUE-B + VALUE-C)
VALUE_CASES: list[tuple[str, str, bytes]] = [
    ("v-echo-i64", "FUNCTION echo PARAMS 1 RESULTS 1 LOCALS 0 DUP V.TYPE DROP RETURN END ENTRY SIGNATURE 1 main echo", _encode_i64(41)),
    ("v-inc", "FUNCTION inc PARAMS 1 RESULTS 1 LOCALS 0 V.I64.GET 1 I64.ADD V.NEW.I64 RETURN END ENTRY SIGNATURE 1 main inc", _encode_i64(41)),
    ("v-inc-bool", "FUNCTION inc PARAMS 1 RESULTS 1 LOCALS 0 V.I64.GET 1 I64.ADD V.NEW.I64 RETURN END ENTRY SIGNATURE 1 main inc", _encode_bool(True)),
    ("v-bool", "FUNCTION b PARAMS 1 RESULTS 1 LOCALS 0 V.BOOL.GET I64.NOT V.NEW.BOOL RETURN END ENTRY SIGNATURE 1 main b", _encode_bool(True)),
    ("v-null", "FUNCTION n PARAMS 1 RESULTS 1 LOCALS 0 DROP V.NEW.NULL RETURN END ENTRY SIGNATURE 1 main n", _encode_null()),
    ("v-len-bytes", "FUNCTION l PARAMS 1 RESULTS 1 LOCALS 0 DUP V.TYPE SWAP V.LEN I64.ADD V.NEW.I64 RETURN END ENTRY SIGNATURE 1 main l", _encode_bytes(b"abc")),
    ("v-len-list", "FUNCTION l PARAMS 1 RESULTS 1 LOCALS 0 DUP V.TYPE SWAP V.LEN I64.ADD V.NEW.I64 RETURN END ENTRY SIGNATURE 1 main l", _LIST_12),
    ("v-len-map", "FUNCTION l PARAMS 1 RESULTS 1 LOCALS 0 DUP V.TYPE SWAP V.LEN I64.ADD V.NEW.I64 RETURN END ENTRY SIGNATURE 1 main l", _MAP_AB),
    ("v-list-get", "FUNCTION g PARAMS 1 RESULTS 1 LOCALS 0 1 SWAP V.LIST.GET RETURN END ENTRY SIGNATURE 1 main g", _LIST_12),
    ("v-list-range", "FUNCTION g PARAMS 1 RESULTS 1 LOCALS 0 5 SWAP V.LIST.GET RETURN END ENTRY SIGNATURE 1 main g", _LIST_12),
    ("v-map-key", "FUNCTION k PARAMS 1 RESULTS 1 LOCALS 0 1 SWAP V.MAP.KEY RETURN END ENTRY SIGNATURE 1 main k", _MAP_AB),
    ("v-map-value", "FUNCTION k PARAMS 1 RESULTS 1 LOCALS 0 0 SWAP V.MAP.VALUE RETURN END ENTRY SIGNATURE 1 main k", _MAP_AB),
    ("v-map-find", "FUNCTION f PARAMS 1 RESULTS 1 LOCALS 0 98 0 MEM.STORE8 0 1 ROT V.MAP.FIND IF RETURN THEN DROP V.NEW.NULL RETURN END ENTRY SIGNATURE 1 main f", _MAP_AB),
    ("v-map-miss", "FUNCTION f PARAMS 1 RESULTS 1 LOCALS 0 122 0 MEM.STORE8 0 1 ROT V.MAP.FIND IF RETURN THEN DROP V.NEW.NULL RETURN END ENTRY SIGNATURE 1 main f", _MAP_AB),
    ("v-blob", "FUNCTION c PARAMS 1 RESULTS 1 LOCALS 0 0 0 ROT 3 SWAP V.BLOB.COPY 0 3 V.NEW.BYTES RETURN END ENTRY SIGNATURE 1 main c", _encode_bytes(b"abc")),
    ("v-blob-type", "FUNCTION c PARAMS 1 RESULTS 1 LOCALS 0 0 0 ROT 3 SWAP V.BLOB.COPY 0 3 V.NEW.BYTES RETURN END ENTRY SIGNATURE 1 main c", _encode_i64(41)),
    ("v-blob-range", "FUNCTION c PARAMS 1 RESULTS 1 LOCALS 0 2 0 ROT 3 SWAP V.BLOB.COPY 0 3 V.NEW.BYTES RETURN END ENTRY SIGNATURE 1 main c", _encode_bytes(b"abc")),
    ("v-blob-oob", "FUNCTION c PARAMS 1 RESULTS 1 LOCALS 0 0 126 ROT 3 SWAP V.BLOB.COPY 0 3 V.NEW.BYTES RETURN END ENTRY SIGNATURE 1 main c", _encode_bytes(b"abc")),
    ("v-utf8", "FUNCTION u PARAMS 1 RESULTS 1 LOCALS 0 DROP 195 0 MEM.STORE8 169 1 MEM.STORE8 0 2 V.NEW.UTF8 RETURN END ENTRY SIGNATURE 1 main u", _encode_null()),
    ("v-utf8-invalid", "FUNCTION u PARAMS 1 RESULTS 1 LOCALS 0 DROP 255 0 MEM.STORE8 0 1 V.NEW.UTF8 RETURN END ENTRY SIGNATURE 1 main u", _encode_null()),
    ("v-new-list", "FUNCTION l PARAMS 1 RESULTS 1 LOCALS 0 DUP 0 MEM.STORE64 8 MEM.STORE64 0 2 V.NEW.LIST RETURN END ENTRY SIGNATURE 1 main l", _encode_i64(7)),
    ("v-new-map", "FUNCTION m PARAMS 1 RESULTS 1 LOCALS 0 97 64 MEM.STORE8 64 1 V.NEW.UTF8 0 MEM.STORE64 8 MEM.STORE64 0 1 V.NEW.MAP RETURN END ENTRY SIGNATURE 1 main m", _encode_i64(7)),
    ("v-map-duplicate", "FUNCTION m PARAMS 1 RESULTS 1 LOCALS 0 97 64 MEM.STORE8 64 1 V.NEW.UTF8 DUP 0 MEM.STORE64 16 MEM.STORE64 DUP 8 MEM.STORE64 24 MEM.STORE64 0 2 V.NEW.MAP RETURN END ENTRY SIGNATURE 1 main m", _encode_i64(7)),
    ("v-map-order", "FUNCTION m PARAMS 1 RESULTS 1 LOCALS 0 98 64 MEM.STORE8 97 65 MEM.STORE8 64 1 V.NEW.UTF8 0 MEM.STORE64 65 1 V.NEW.UTF8 16 MEM.STORE64 DUP 8 MEM.STORE64 24 MEM.STORE64 0 2 V.NEW.MAP RETURN END ENTRY SIGNATURE 1 main m", _encode_i64(7)),
    ("v-handle", "FUNCTION h PARAMS 1 RESULTS 1 LOCALS 0 DROP 12345 V.TYPE V.NEW.I64 RETURN END ENTRY SIGNATURE 1 main h", _encode_i64(7)),
    ("v-explicit-stop", "FUNCTION a PARAMS 1 RESULTS 1 LOCALS 0 DROP ABORT 77 END ENTRY SIGNATURE 1 main a", _encode_i64(7)),
    ("v-many", "FUNCTION m PARAMS 1 RESULTS 1 LOCALS 0 6 0 DO DROP R V.NEW.I64 LOOP RETURN END ENTRY SIGNATURE 1 main m", _encode_i64(7)),
    ("v-copy", "FUNCTION c PARAMS 1 RESULTS 1 LOCALS 0 DROP 0 40 7 MEM.FILL 0 40 V.NEW.BYTES RETURN END ENTRY SIGNATURE 1 main c", _encode_i64(7)),
]


class ConformanceMachine:
    """Hosted MegaPad simulator booted with LM-1's 92.6 KiB multi-class runtime."""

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

        source_root = AKASHIC_ROOT / "akashic"
        sources: list[tuple[str, bytes]] = [
            ("kdos.f", (MEGAPAD_ROOT / "kdos.f").read_bytes()),
            ("userland", b"ENTER-USERLAND\n"),
            ("chiplet.f", (MEGAPAD_ROOT / "chiplet.f").read_bytes()),
        ]
        for rel in dependency_order(source_root, ROOTS):
            sources.append((rel, module_source(source_root / rel)))
        sources.append(("qual-profile", ("\n".join(QUAL_PROFILE_LINES) + "\n").encode()))
        sources.append(("conformance-helpers", self._helper_forth().encode()))
        load_sources(runtime, sources, 1_500_000_000)

        self.memory = memory
        self.runtime = runtime

        img_len = len(RUNTIME_IMAGE)
        img_addr = self.run([f"{img_len} 64 + XMEM-ALLOT REPORT"])[0]
        img_aligned = (img_addr + 63) & ~63
        self.memory.write_bytes(img_aligned, RUNTIME_IMAGE)
        boot_out = self.run([
            "2000 CHIP-DEADLINE !",
            f"{img_aligned} {img_len} 0 CHIP-BOOT REPORT",
            "0 OBJ-START REPORT",
            "0 LSBOX-START REPORT",
            "0 LTASK-START REPORT",
            "TILE-SVC-POLL TILE-SVC-POLL TILE-SVC-POLL",
            "CHIPLET-BIND!",
            "CHIPLET-SANDBOX? REPORT",
        ])
        assert boot_out == [0, 0, 0, 0, -1], f"LM-1 boot failed: {boot_out}"

    @staticmethod
    def _helper_forth() -> str:
        return r"""
: REPORT ( x -- ) ." <" . ." >" ;
: _CF-ALIGN8 ( a -- a' ) 7 + -8 AND ;
2097152 ALLOCATE THROW CONSTANT _CF-ARENA
VARIABLE _CF-PTR
: _CF-RESET ( -- ) _CF-ARENA _CF-PTR ! ;
: _CF-ALLOC ( u -- a ) _CF-PTR @ 63 + -64 AND DUP ROT + 63 + -64 AND _CF-PTR ! ;
: _CF-AVAIL ( -- u )
    HEAP-FREE-BYTES XMEM-FREE +
    XMEM-FL @ BEGIN ?DUP WHILE DUP @ ROT + SWAP 8 + @ REPEAT ;

CREATE _CF-QUAL-R SBOX-PROFILE-SIZE 7 + ALLOT  _CF-QUAL-R _CF-ALIGN8 CONSTANT _CF-QUAL
CREATE _CF-PURE-R SBOX-PROFILE-SIZE 7 + ALLOT  _CF-PURE-R _CF-ALIGN8 CONSTANT _CF-PURE
CREATE _CF-LOAD-R SBOX-PROFILE-LOAD-WORKSPACE-SIZE 7 + ALLOT  _CF-LOAD-R _CF-ALIGN8 CONSTANT _CF-LOAD
_CF-QUAL _CF-LOAD SBOX-QUALIFICATION-INIT THROW
_CF-PURE _CF-LOAD SBOX-PROFILE-PURE-INIT THROW

_CF-RESET
16384 _CF-ALLOC CONSTANT _CF-SRC
16384 _CF-ALLOC CONSTANT _CF-ART
65536 _CF-ALLOC CONSTANT _CF-PLAN
65536 _CF-ALLOC CONSTANT _CF-CWORK
65536 _CF-ALLOC CONSTANT _CF-VWORK
131072 _CF-ALLOC CONSTANT _CF-INST
65536 _CF-ALLOC CONSTANT _CF-WORK
4096 _CF-ALLOC CONSTANT _CF-INP
4096 _CF-ALLOC CONSTANT _CF-RES-LOC
4096 _CF-ALLOC CONSTANT _CF-RES-LM1
CREATE _CF-BIND-R SBOX-BINDING-SIZE 7 + ALLOT  _CF-BIND-R _CF-ALIGN8 CONSTANT _CF-BIND
CREATE _CF-LIM-R SBOX-VM-LIMITS-SIZE 7 + ALLOT  _CF-LIM-R _CF-ALIGN8 CONSTANT _CF-LIM
CREATE _CF-VLIM-R SBOX-VALUE-LIMITS-SIZE 7 + ALLOT  _CF-VLIM-R _CF-ALIGN8 CONSTANT _CF-VLIM
CREATE _CF-SR-LOC-R _SVM-SCALAR-RESULT-SIZE 7 + ALLOT  _CF-SR-LOC-R _CF-ALIGN8 CONSTANT _CF-SR-LOC
CREATE _CF-SR-LM1-R _SVM-SCALAR-RESULT-SIZE 7 + ALLOT  _CF-SR-LM1-R _CF-ALIGN8 CONSTANT _CF-SR-LM1
CREATE _CF-ARGS-R 16 CELLS 7 + ALLOT  _CF-ARGS-R _CF-ALIGN8 CONSTANT _CF-ARGS
CREATE _CF-HOST-R SBOX-HOST-INVOCATION-SIZE 7 + ALLOT  _CF-HOST-R _CF-ALIGN8 CONSTANT _CF-HOST
VARIABLE _CF-PARENT
1 CTX-NEW THROW _CF-PARENT !
_CF-PARENT @ DUP CTX.FLAGS @ CTX-F-ACTIVE OR OVER CTX.FLAGS ! CTX-TOUCH

VARIABLE _CF-LIM-INSTR  VARIABLE _CF-LIM-VOPS  VARIABLE _CF-LIM-COPY
VARIABLE _CF-LIM-STACK  VARIABLE _CF-LIM-CALL  VARIABLE _CF-LIM-LOOP
VARIABLE _CF-LIM-ONOD   VARIABLE _CF-LIM-OBYT

: _CF-DEFAULTS ( -- )
    100000 _CF-LIM-INSTR !
    1000 _CF-LIM-VOPS !
    65536 _CF-LIM-COPY !
    64 _CF-LIM-STACK !
    16 _CF-LIM-CALL !
    16 _CF-LIM-LOOP !
    64 _CF-LIM-ONOD !
    4096 _CF-LIM-OBYT ! ;

: _CF-LIMIT! ( val field -- ) 8 * _CF-LIM + ! ;

: _CF-APPLY-LIMITS ( mem -- )
    _CF-LIM-INSTR @ SBOX-VM-LIMIT-INSTRUCTIONS _CF-LIMIT!
    _CF-LIM-VOPS @ SBOX-VM-LIMIT-VALUE-OPS _CF-LIMIT!
    _CF-LIM-COPY @ SBOX-VM-LIMIT-COPY-BYTES _CF-LIMIT!
    _CF-LIM-STACK @ SBOX-VM-LIMIT-DATA-STACK _CF-LIMIT!
    _CF-LIM-CALL @ SBOX-VM-LIMIT-CALL-FRAMES _CF-LIMIT!
    _CF-LIM-LOOP @ SBOX-VM-LIMIT-LOOP-FRAMES _CF-LIMIT!
    SBOX-VM-LIMIT-MEMORY-BYTES _CF-LIMIT!
    _CF-VLIM SBOX-VALUE-LIMITS-BEGIN THROW
    8 SBOX-VALUE-LIMIT-DEPTH _CF-VLIM SBOX-VALUE-LIMIT! THROW
    4096 SBOX-VALUE-LIMIT-BLOB-BYTES _CF-VLIM SBOX-VALUE-LIMIT! THROW
    64 SBOX-VALUE-LIMIT-LIST-COUNT _CF-VLIM SBOX-VALUE-LIMIT! THROW
    64 SBOX-VALUE-LIMIT-MAP-COUNT _CF-VLIM SBOX-VALUE-LIMIT! THROW
    64 SBOX-VALUE-LIMIT-INPUT-NODES _CF-VLIM SBOX-VALUE-LIMIT! THROW
    4096 SBOX-VALUE-LIMIT-INPUT-BYTES _CF-VLIM SBOX-VALUE-LIMIT! THROW
    _CF-LIM-ONOD @ SBOX-VALUE-LIMIT-OUTPUT-ARENA-NODES _CF-VLIM SBOX-VALUE-LIMIT! THROW
    _CF-LIM-OBYT @ SBOX-VALUE-LIMIT-OUTPUT-ARENA-BYTES _CF-VLIM SBOX-VALUE-LIMIT! THROW
    _CF-LIM-ONOD @ SBOX-VALUE-LIMIT-OUTPUT-RESULT-NODES _CF-VLIM SBOX-VALUE-LIMIT! THROW
    _CF-LIM-OBYT @ SBOX-VALUE-LIMIT-OUTPUT-RESULT-BYTES _CF-VLIM SBOX-VALUE-LIMIT! THROW
    _CF-VLIM SBOX-VALUE-LIMITS-SEAL THROW ;

VARIABLE _CFBP-PROF
VARIABLE _CFBP-MEM
VARIABLE _CFBP-AU
: _CF-BUILD-PLAN ( src-u profile mem -- )
    _CFBP-MEM ! _CFBP-PROF !
    _CF-SRC SWAP _CFBP-PROF @ _CFBP-MEM @ _CF-ART 16384 _CF-CWORK SBOX-COMPILE THROW
    _CFBP-AU !
    _CF-ART _CFBP-AU @ SBOX-PLAN-MEASURE THROW >R
    _CF-ART _CFBP-AU @ _CFBP-PROF @ _CF-PLAN R> _CF-VWORK SBOX-VERIFY THROW ;

: _CF-FNV ( addr len -- hash )
    0xCBF29CE484222325
    SWAP 0 ?DO OVER I + C@ XOR 0x100000001B3 * LOOP NIP ;

VARIABLE _CFR-N
: _CF-RUN-SCALAR-PAIR ( args-n mem -- )
    _CF-APPLY-LIMITS
    _CFR-N !
    _CF-PLAN _CF-BIND SBOX-BINDING-PURE-INIT THROW
    _CF-PLAN _CF-LIM SBOX-VM-INSTANCE-MEASURE THROW >R
    _CF-PLAN _CF-BIND 0 _CF-ARGS _CFR-N @ _CF-LIM _CF-INST R> _SVM-SCALAR-INIT THROW
    BEGIN _CF-INST SBOX-VM-RUN-STATE@ SBOX-VM-RUN-RUNNABLE = WHILE
        4096 _CF-INST SBOX-VM-RUN-SLICE DROP
    REPEAT
    _CF-SR-LOC _CF-INST _SVM-SCALAR-FINISH THROW
    _CF-INST SBOX-VM-RELEASE THROW
    _CF-BIND SBOX-BINDING-RELEASE THROW
    _CF-PLAN 0 _CF-LIM _CF-ARGS _CFR-N @ _CF-WORK 32768 _CF-SR-LM1 SBOX-CHIP-RUN-SCALAR REPORT
    _CF-SR-LOC _SVM-SCALAR-RESULT-CLASS@ REPORT
    _CF-SR-LM1 _SVM-SCALAR-RESULT-CLASS@ REPORT
    _CF-SR-LOC _SVM-SCALAR-RESULT-DETAIL@ REPORT
    _CF-SR-LM1 _SVM-SCALAR-RESULT-DETAIL@ REPORT
    _CF-SR-LOC _SVM-SCALAR-RESULT-AUX@ REPORT
    _CF-SR-LM1 _SVM-SCALAR-RESULT-AUX@ REPORT
    _CF-SR-LOC _SVM-SCALAR-RESULT-USAGE@ REPORT
    _CF-SR-LM1 _SVM-SCALAR-RESULT-USAGE@ REPORT
    _CF-SR-LOC _SVM-SCALAR-RESULT-COUNT@ DUP REPORT
    _CF-SR-LM1 _SVM-SCALAR-RESULT-COUNT@ REPORT
    0 ?DO
        I _CF-SR-LOC _SVM-SCALAR-RESULT-CELL@ 0= THROW REPORT
        I _CF-SR-LM1 _SVM-SCALAR-RESULT-CELL@ 0= THROW REPORT
    LOOP
    _CF-SR-LOC _SVM-SCALAR-RESULT-RELEASE THROW
    _CF-SR-LM1 _SVM-SCALAR-RESULT-RELEASE THROW ;

: _CF-RUN-TYPED-PAIR ( inp-u mem -- )
    _CF-APPLY-LIMITS
    >R
    _CF-HOST SBOX-HOST-INVOCATION-SIZE 0 FILL
    _CF-PARENT @ _CF-PLAN 0 _CF-INP R@ _CF-VLIM _CF-LIM _CF-HOST SBOX-HOST-INIT THROW
    BEGIN _CF-HOST SBOX-HOST-RUN-STATE@ SBOX-VM-RUN-RUNNABLE = WHILE
        4096 _CF-HOST SBOX-HOST-RUN-SLICE DROP
    REPEAT
    _CF-RES-LOC 4096 _CF-HOST SBOX-HOST-FINISH THROW
    _CF-HOST SBOX-HOST-RELEASE THROW
    _CF-PLAN 0 _CF-LIM _CF-VLIM _CF-INP R> _CF-WORK 32768 _CF-RES-LM1 4096
    SBOX-CHIP-RUN-TYPED REPORT
    _CF-RES-LOC SBOX-VM-RESULT-CLASS@ REPORT
    _CF-RES-LM1 SBOX-VM-RESULT-CLASS@ REPORT
    _CF-RES-LOC SBOX-VM-RESULT-DETAIL@ REPORT
    _CF-RES-LM1 SBOX-VM-RESULT-DETAIL@ REPORT
    _CF-RES-LOC SBOX-VM-RESULT-AUX@ REPORT
    _CF-RES-LM1 SBOX-VM-RESULT-AUX@ REPORT
    _CF-RES-LOC SBOX-VM-RESULT-USAGE@ REPORT
    _CF-RES-LM1 SBOX-VM-RESULT-USAGE@ REPORT
    _CF-RES-LOC SBOX-VM-RESULT-VALUE-OPS-USAGE@ REPORT
    _CF-RES-LM1 SBOX-VM-RESULT-VALUE-OPS-USAGE@ REPORT
    _CF-RES-LOC SBOX-VM-RESULT-COPY-USAGE@ REPORT
    _CF-RES-LM1 SBOX-VM-RESULT-COPY-USAGE@ REPORT
    _CF-RES-LOC SBOX-VM-RESULT-CANDIDATE@ IF DUP REPORT _CF-FNV REPORT ELSE 2DROP -1 REPORT 0 REPORT THEN
    _CF-RES-LM1 SBOX-VM-RESULT-CANDIDATE@ IF DUP REPORT _CF-FNV REPORT ELSE 2DROP -1 REPORT 0 REPORT THEN
    _CF-RES-LOC 4096 SBOX-VM-RESULT-RELEASE THROW
    _CF-RES-LM1 4096 SBOX-VM-RESULT-RELEASE THROW ;
"""

    def run(self, lines: list[str], steps: int = 800_000_000) -> list[int]:
        raw = _evaluate_program(self.runtime, lines, steps)
        text = raw.decode("latin-1", errors="replace")
        assert "??" not in text and "ABORT" not in text and "not found" not in text.lower(), (
            f"Forth execution failed:\n{text[-2000:]}"
        )
        return [int(v) for v in _REPORT.findall(text)]

    def stage_source(self, src: str) -> int:
        raw = src.encode("utf-8")
        self.memory.write_bytes(self.run(["_CF-SRC REPORT"])[0], raw)
        return len(raw)

    def stage_input(self, data: bytes) -> int:
        self.memory.write_bytes(self.run(["_CF-INP REPORT"])[0], data)
        return len(data)


@pytest.fixture(scope="module")
def machine():
    return ConformanceMachine()


def _assert_scalar_parity(name: str, out: list[int]) -> None:
    status = out[0]
    assert status == 0, f"{name}: SBOX-CHIP-RUN-SCALAR failed with status {status}"
    loc_cls, lm1_cls = out[1], out[2]
    loc_det, lm1_det = out[3], out[4]
    loc_aux, lm1_aux = out[5], out[6]
    loc_use, lm1_use = out[7], out[8]
    loc_cnt, lm1_cnt = out[9], out[10]
    assert (lm1_cls, lm1_det, lm1_aux, lm1_use, lm1_cnt) == (
        loc_cls, loc_det, loc_aux, loc_use, loc_cnt
    ), (
        f"{name}: scalar mismatch local={(loc_cls, loc_det, loc_aux, loc_use, loc_cnt)} "
        f"vs lm1={(lm1_cls, lm1_det, lm1_aux, lm1_use, lm1_cnt)}"
    )
    cells = out[11:]
    assert len(cells) == 2 * loc_cnt
    for i in range(loc_cnt):
        assert cells[2 * i + 1] == cells[2 * i], (
            f"{name}: scalar cell[{i}] local={cells[2*i]} vs lm1={cells[2*i+1]}"
        )


def _assert_typed_parity(name: str, out: list[int]) -> None:
    status = out[0]
    assert status == 0, f"{name}: SBOX-CHIP-RUN-TYPED failed with status {status}"
    loc_cls, lm1_cls = out[1], out[2]
    loc_det, lm1_det = out[3], out[4]
    loc_aux, lm1_aux = out[5], out[6]
    loc_ins, lm1_ins = out[7], out[8]
    loc_vop, lm1_vop = out[9], out[10]
    loc_cpy, lm1_cpy = out[11], out[12]
    loc_len, loc_h = out[13], out[14]
    lm1_len, lm1_h = out[15], out[16]
    assert (lm1_cls, lm1_det, lm1_aux, lm1_ins, lm1_vop, lm1_cpy, lm1_len, lm1_h) == (
        loc_cls, loc_det, loc_aux, loc_ins, loc_vop, loc_cpy, loc_len, loc_h
    ), (
        f"{name}: typed mismatch local="
        f"{(loc_cls, loc_det, loc_aux, loc_ins, loc_vop, loc_cpy, loc_len, loc_h)} "
        f"vs lm1={(lm1_cls, lm1_det, lm1_aux, lm1_ins, lm1_vop, lm1_cpy, lm1_len, lm1_h)}"
    )


def test_golden_scalar_corpus_parity_on_lm1(machine: ConformanceMachine) -> None:
    """All 42 golden scalar corpus cases from sandbox-vm-golden.f match
    bit-for-bit between MegaPad's sandbox/vm.f and live LM-1."""
    for name, src, args, mem_bytes, budget in SCALAR_CASES:
        src_u = machine.stage_source(src)
        lines = ["_CF-DEFAULTS", f"{budget} _CF-LIM-INSTR !"]
        for idx, val in enumerate(args):
            lines.append(f"{val} _CF-ARGS {idx * 8} + !")
        lines.append(f"{src_u} _CF-QUAL {mem_bytes} _CF-BUILD-PLAN")
        lines.append(f"{len(args)} {mem_bytes} _CF-RUN-SCALAR-PAIR")
        lines.append("_CF-PLAN SBOX-PLAN-RELEASE THROW")
        out = machine.run(lines)
        _assert_scalar_parity(name, out)


def test_golden_typed_value_corpus_parity_on_lm1(machine: ConformanceMachine) -> None:
    """All 28 golden typed-value corpus cases from sandbox-vm-golden.f match
    bit-for-bit between MegaPad's sandbox/vm.f and live LM-1."""
    for name, src, inp in VALUE_CASES:
        src_u = machine.stage_source(src)
        inp_u = machine.stage_input(inp)
        out = machine.run([
            "_CF-DEFAULTS",
            f"{src_u} _CF-PURE 128 _CF-BUILD-PLAN",
            f"{inp_u} 128 _CF-RUN-TYPED-PAIR",
            "_CF-PLAN SBOX-PLAN-RELEASE THROW",
        ])
        _assert_typed_parity(name, out)


def test_limit_sweeps_parity_on_lm1(machine: ConformanceMachine) -> None:
    """Instruction, data-stack, call-frame, loop-frame, value-op, copy, and
    output limit sweeps match bit-for-bit between MegaPad and live LM-1."""
    # 1) Scalar sweeps: instruction budget (sum), data stack (deep-stack),
    #    call frames (recurse), loop frames (nested-loops)
    scalar_sweeps = [
        ("sum-instr", dict(SCALAR_CASES_BY_NAME["sum"]), "_CF-LIM-INSTR", [1, 2, 5, 10, 20, 40, 80]),
        ("deep-stack", dict(SCALAR_CASES_BY_NAME["deep-stack"]), "_CF-LIM-STACK", [1, 2, 4, 8, 10, 12]),
        ("recurse-call", dict(SCALAR_CASES_BY_NAME["recurse"]), "_CF-LIM-CALL", [1, 2, 3, 4, 5, 6]),
        ("nested-loop", dict(SCALAR_CASES_BY_NAME["nested-loops"]), "_CF-LIM-LOOP", [0, 1, 2, 3, 4]),
    ]
    for sweep_name, case, var_name, values in scalar_sweeps:
        src_u = machine.stage_source(case["src"])
        args = case["args"]
        lines = [f"{src_u} _CF-QUAL 64 _CF-BUILD-PLAN"]
        for idx, val in enumerate(args):
            lines.append(f"{val} _CF-ARGS {idx * 8} + !")
        machine.run(lines)
        try:
            for lim in values:
                out = machine.run([
                    "_CF-DEFAULTS",
                    f"{lim} {var_name} !",
                    f"{len(args)} 64 _CF-RUN-SCALAR-PAIR",
                ])
                _assert_scalar_parity(f"{sweep_name}={lim}", out)
        finally:
            machine.run(["_CF-PLAN SBOX-PLAN-RELEASE THROW"])

    # 2) Typed-value sweeps: value-ops (v-many), copy-bytes (v-copy),
    #    output nodes (v-new-list), output bytes (v-copy)
    typed_sweeps = [
        ("v-many-vops", VALUE_BY_NAME["v-many"], "_CF-LIM-VOPS", [1, 2, 4, 6, 8]),
        ("v-copy-bytes", VALUE_BY_NAME["v-copy"], "_CF-LIM-COPY", [1, 10, 39, 40, 41]),
        ("v-list-onod", VALUE_BY_NAME["v-new-list"], "_CF-LIM-ONOD", [1, 2, 3, 4]),
        ("v-copy-obyt", VALUE_BY_NAME["v-copy"], "_CF-LIM-OBYT", [16, 40, 55, 56, 64]),
    ]
    for sweep_name, (src, inp), var_name, values in typed_sweeps:
        src_u = machine.stage_source(src)
        inp_u = machine.stage_input(inp)
        machine.run([f"{src_u} _CF-PURE 128 _CF-BUILD-PLAN"])
        try:
            for lim in values:
                out = machine.run([
                    "_CF-DEFAULTS",
                    f"{lim} {var_name} !",
                    f"{inp_u} 128 _CF-RUN-TYPED-PAIR",
                ])
                _assert_typed_parity(f"{sweep_name}={lim}", out)
        finally:
            machine.run(["_CF-PLAN SBOX-PLAN-RELEASE THROW"])


SCALAR_CASES_BY_NAME = {
    name: {"src": src, "args": args, "mem": mem, "budget": budget}
    for name, src, args, mem, budget in SCALAR_CASES
}
VALUE_BY_NAME = {name: (src, inp) for name, src, inp in VALUE_CASES}


def test_sandbox_job_service_offloads_to_lm1_and_audits_cleanly(
    machine: ConformanceMachine,
) -> None:
    """SBOX-JOB-SERVICE offloads verified pure typed plans asynchronously to
    LM-1, settles exact SBOX-VM-RESULT-VALID? envelopes via POLL/TICK, handles
    CANCEL, OWNER-DRAIN, CLOSE/DRAIN/RELEASE, passes AUDIT, and leaks 0 bytes."""
    inc_src, inc_inp = VALUE_BY_NAME["v-inc"]
    abort_src, abort_inp = VALUE_BY_NAME["v-explicit-stop"]
    src_u = machine.stage_source(inc_src)
    inp_u = machine.stage_input(inc_inp)
    expected_out = _encode_i64(42)

    out = machine.run([
        f"{src_u} _CF-PURE 128 _CF-BUILD-PLAN",
        # Build a sealed SBOX-LIMITS policy
        "CREATE _JSVC-POL-R SBOX-LIMITS-SIZE 7 + ALLOT",
        "_JSVC-POL-R _CF-ALIGN8 CONSTANT _JSVC-POL",
        "_JSVC-POL SBOX-LIMITS-BEGIN THROW",
        "100000 SBOX-LIMIT-INSTRUCTION-BUDGET _JSVC-POL SBOX-LIMIT-CAP THROW",
        "8192 SBOX-LIMIT-VALUE-OP-BUDGET _JSVC-POL SBOX-LIMIT-CAP THROW",
        "65536 SBOX-LIMIT-COPY-BUDGET _JSVC-POL SBOX-LIMIT-CAP THROW",
        "60000 SBOX-LIMIT-WALL-MS _JSVC-POL SBOX-LIMIT-CAP THROW",
        "16 SBOX-LIMIT-DEPTH _JSVC-POL SBOX-LIMIT-CAP THROW",
        "4096 SBOX-LIMIT-BLOB-BYTES _JSVC-POL SBOX-LIMIT-CAP THROW",
        "64 SBOX-LIMIT-LIST-COUNT _JSVC-POL SBOX-LIMIT-CAP THROW",
        "64 SBOX-LIMIT-MAP-COUNT _JSVC-POL SBOX-LIMIT-CAP THROW",
        "64 SBOX-LIMIT-INPUT-NODES _JSVC-POL SBOX-LIMIT-CAP THROW",
        "4096 SBOX-LIMIT-INPUT-BYTES _JSVC-POL SBOX-LIMIT-CAP THROW",
        "64 SBOX-LIMIT-OUTPUT-ARENA-NODES _JSVC-POL SBOX-LIMIT-CAP THROW",
        "4096 SBOX-LIMIT-OUTPUT-ARENA-BYTES _JSVC-POL SBOX-LIMIT-CAP THROW",
        "64 SBOX-LIMIT-OUTPUT-RESULT-NODES _JSVC-POL SBOX-LIMIT-CAP THROW",
        "4096 SBOX-LIMIT-OUTPUT-RESULT-BYTES _JSVC-POL SBOX-LIMIT-CAP THROW",
        "256 SBOX-LIMIT-DATA-STACK _JSVC-POL SBOX-LIMIT-CAP THROW",
        "64 SBOX-LIMIT-CALL-FRAMES _JSVC-POL SBOX-LIMIT-CAP THROW",
        "64 SBOX-LIMIT-LOOP-FRAMES _JSVC-POL SBOX-LIMIT-CAP THROW",
        "65536 SBOX-LIMIT-MEMORY-BYTES _JSVC-POL SBOX-LIMIT-CAP THROW",
        "_JSVC-POL SBOX-LIMITS-SEAL THROW",
        "4 SBOX-JOB-SERVICE-MEASURE THROW CONSTANT _JSVC-U",
        "_JSVC-U 8 + ALLOCATE THROW DUP CONSTANT _JSVC-RAW _CF-ALIGN8 CONSTANT _JSVC",
        "_JSVC _JSVC-U 0 FILL",
        # Baseline heap free bytes after service buffer allocation
        "_CF-AVAIL CONSTANT _JSVC-AV0",
        "_CF-PARENT @ _JSVC-POL 256 1000 0 77 4 _JSVC _JSVC-U SBOX-JOB-SERVICE-INIT REPORT",
        "_JSVC SBOX-JOB-SERVICE-AUDIT REPORT",
        "VARIABLE _JG1  VARIABLE _JA1  VARIABLE _JRU1",
        "VARIABLE _JG2  VARIABLE _JA2",
        ": _RUN-JSVC-TEST  ( inp-u -- )",
        "    >R",
        '    _CF-PLAN S" main" _CF-INP R@ 0 11 1 _JSVC SBOX-JOB-SUBMIT REPORT _JG1 ! _JA1 !',
        "    _JSVC SBOX-JOB-SERVICE-CHIPLET-RUNS@ REPORT",
        "    _JSVC SBOX-JOB-SERVICE-AUDIT REPORT",
        "    BEGIN _JA1 @ _JG1 @ 11 1 _JSVC SBOX-JOB-QUERY THROW DROP DROP SBOX-JOB-STATE-RUNNABLE = WHILE",
        "        _JSVC SBOX-JOB-SERVICE-TICK THROW",
        "    REPEAT",
        "    _JA1 @ _JG1 @ 11 1 _JSVC SBOX-JOB-QUERY REPORT DROP REPORT REPORT",
        "    _JSVC SBOX-JOB-SERVICE-AUDIT REPORT",
        "    _JA1 @ _JG1 @ 11 1 _JSVC SBOX-JOB-RESULT-MEASURE REPORT _JRU1 !",
        "    _CF-RES-LM1 4096 _JA1 @ _JG1 @ 11 1 _JSVC SBOX-JOB-RESULT-TAKE REPORT",
        "    _CF-RES-LM1 SBOX-VM-RESULT-VALID? REPORT",
        "    _CF-RES-LM1 SBOX-VM-RESULT-CLASS@ REPORT",
        "    _CF-RES-LM1 SBOX-VM-RESULT-CANDIDATE@ 0= THROW DUP REPORT _CF-FNV REPORT",
        "    _CF-RES-LM1 4096 SBOX-VM-RESULT-RELEASE THROW",
        '    _CF-PLAN S" main" _CF-INP R@ 0 11 1 _JSVC SBOX-JOB-SUBMIT REPORT _JG2 ! _JA2 !',
        "    _JA2 @ _JG2 @ 11 1 _JSVC SBOX-JOB-CANCEL REPORT",
        "    _JSVC SBOX-JOB-SERVICE-AUDIT REPORT",
        "    _JA2 @ _JG2 @ 11 1 _JSVC SBOX-JOB-RESULT-MEASURE REPORT DROP",
        "    _CF-RES-LM1 4096 _JA2 @ _JG2 @ 11 1 _JSVC SBOX-JOB-RESULT-TAKE REPORT",
        "    _CF-RES-LM1 SBOX-VM-RESULT-VALID? REPORT",
        "    _CF-RES-LM1 SBOX-VM-RESULT-CLASS@ REPORT",
        "    _CF-RES-LM1 SBOX-VM-RESULT-DETAIL@ REPORT",
        "    _CF-RES-LM1 4096 SBOX-VM-RESULT-RELEASE THROW",
        '    _CF-PLAN S" main" _CF-INP R@ 0 22 1 _JSVC SBOX-JOB-SUBMIT REPORT DROP DROP',
        '    _CF-PLAN S" main" _CF-INP R> 0 22 1 _JSVC SBOX-JOB-SUBMIT REPORT DROP DROP',
        "    22 1 _JSVC SBOX-JOB-OWNER-DRAIN REPORT",
        "    _JSVC SBOX-JOB-SERVICE-COUNT REPORT",
        "    _JSVC SBOX-JOB-SERVICE-CHIPLET-RUNS@ REPORT",
        "    _JSVC SBOX-JOB-SERVICE-AUDIT REPORT",
        "    _JSVC _JSVC-U SBOX-JOB-SERVICE-RELEASE REPORT",
        "    _CF-AVAIL _JSVC-AV0 - REPORT ;",
        f"{inp_u} _RUN-JSVC-TEST",
        "_JSVC-RAW FREE",
        "_CF-PLAN SBOX-PLAN-RELEASE THROW",
    ])
    expected_hash = _fnv1a64(expected_out)
    assert out == [
        0,   # INIT OK
        -1,  # AUDIT
        0,   # SUBMIT 1 OK
        1,   # CHIPLET-RUNS == 1 (offloaded to LM-1!)
        -1,  # AUDIT while in flight
        0, 2, 2,  # QUERY: status=0, run-state=COMPLETE(2), job-state=READY(2)
        -1,  # AUDIT when ready
        0,   # RESULT-MEASURE OK
        0,   # RESULT-TAKE OK
        -1,  # SBOX-VM-RESULT-VALID?
        0,   # CLASS-OK
        len(expected_out), expected_hash,
        0,   # SUBMIT 2 OK
        0,   # CANCEL OK
        -1,  # AUDIT after cancel
        0,   # RESULT-MEASURE cancelled OK
        0,   # RESULT-TAKE cancelled OK
        -1,  # SBOX-VM-RESULT-VALID?
        8,   # SBOX-VM-CLASS-CANCELLED
        1,   # SBOX-VM-CANCEL-CALLER
        0,   # SUBMIT 3 OK
        0,   # SUBMIT 4 OK
        0,   # OWNER-DRAIN OK
        0,   # COUNT == 0
        4,   # CHIPLET-RUNS == 4 total LM-1 offloads
        -1,  # AUDIT
        0,   # RELEASE OK
        0,   # heap delta == 0 bytes leaked!
    ], f"unexpected job-service LM-1 offload sequence: {out}"

    # Verify explicit abort job through job service as well
    asrc_u = machine.stage_source(abort_src)
    ainp_u = machine.stage_input(abort_inp)
    aout = machine.run([
        f"{asrc_u} _CF-PURE 128 _CF-BUILD-PLAN",
        "_JSVC-U 8 + ALLOCATE THROW DUP CONSTANT _JSVC2-RAW _CF-ALIGN8 CONSTANT _JSVC2",
        "_JSVC2 _JSVC-U 0 FILL",
        "_CF-PARENT @ _JSVC-POL 256 1000 0 78 4 _JSVC2 _JSVC-U SBOX-JOB-SERVICE-INIT THROW",
        "VARIABLE _JGA  VARIABLE _JAA",
        ": _RUN-JSVC-ABORT  ( inp-u -- )",
        "    >R",
        '    _CF-PLAN S" main" _CF-INP R> 0 33 1 _JSVC2 SBOX-JOB-SUBMIT THROW _JGA ! _JAA !',
        "    BEGIN _JAA @ _JGA @ 33 1 _JSVC2 SBOX-JOB-QUERY THROW DROP DROP SBOX-JOB-STATE-RUNNABLE = WHILE",
        "        _JSVC2 SBOX-JOB-SERVICE-POLL DROP",
        "    REPEAT",
        "    _CF-RES-LM1 4096 _JAA @ _JGA @ 33 1 _JSVC2 SBOX-JOB-RESULT-TAKE THROW",
        "    _CF-RES-LM1 SBOX-VM-RESULT-VALID? REPORT",
        "    _CF-RES-LM1 SBOX-VM-RESULT-CLASS@ REPORT",
        "    _CF-RES-LM1 SBOX-VM-RESULT-DETAIL@ REPORT",
        "    _CF-RES-LM1 SBOX-VM-RESULT-AUX@ REPORT",
        "    _JSVC2 SBOX-JOB-SERVICE-CHIPLET-RUNS@ REPORT",
        "    _CF-RES-LM1 4096 SBOX-VM-RESULT-RELEASE THROW ;",
        f"{ainp_u} _RUN-JSVC-ABORT",
        "_JSVC2 _JSVC-U SBOX-JOB-SERVICE-RELEASE THROW",
        "_JSVC2-RAW FREE",
        "_CF-PLAN SBOX-PLAN-RELEASE THROW",
    ])
    assert aout == [-1, 4, 20, 77, 1], f"unexpected abort job-service result: {aout}"


def test_leviathan_desk_boot_composition_loads_chiplet_and_boots_lm1(tmp_path: Path) -> None:
    """toolchain.image.build injects chiplet.f and lm1-runtime.bin for Desk
    compositions, and booting that real MP64FS image with lm1_chiplet.so brings
    up all four LM-1 chiplet classes and binds them via chiplet-bridge.f."""
    from diskutil import MP64FS
    from simulator.image_bootstrap import prepare_image_bootstrap
    from simulator.storage import HostedStorageService
    from toolchain.image.build import (
        LM1_RUNTIME_IMAGE_FILE,
        MEGAPAD_CHIPLET_MODULE,
        ImageSpec,
        build,
    )

    runtime_bin = LM1_ROOT / "chiplet" / "build" / LM1_RUNTIME_IMAGE_FILE
    if not runtime_bin.is_file():
        runtime_bin.parent.mkdir(parents=True, exist_ok=True)
        runtime_bin.write_bytes(RUNTIME_IMAGE)

    old_lm1_root = os.environ.get("LM1_ROOT")
    os.environ["LM1_ROOT"] = str(LM1_ROOT)
    try:
        spec = ImageSpec(
            roots=("runtime/chiplet-bridge.f",),
            resources=(),
            autoexec=(
                "ENTER-USERLAND\n"
                "REQUIRE runtime/chiplet-bridge.f\n"
                ": _boot-check-entry  ( -- )\n"
                '    ." <" CHIPLET-AVAILABLE? . ." >"\n'
                '    ." <" CHIPLET-MANAGED? . ." >"\n'
                '    ." <" CHIPLET-SANDBOX? . ." >"\n'
                '    ." <" CHIPLET-TASKS? . ." >"\n'
                '    ." <" CHIPLET-TILES? . ." >" CR ;\n'
                "_boot-check-entry\n"
            ),
            megapad_chiplet=True,
            include_large_sample=False,
            total_sectors=4096,
            session_entry="_boot-check-entry",
        )
        img_path = tmp_path / "leviathan-boot.img"
        build(spec, img_path, name="leviathan-boot-test", backend="simulator")
    finally:
        if old_lm1_root is None:
            os.environ.pop("LM1_ROOT", None)
        else:
            os.environ["LM1_ROOT"] = old_lm1_root

    fs = MP64FS.load(img_path)
    assert fs.find_file(MEGAPAD_CHIPLET_MODULE) is not None
    assert fs.find_file(LM1_RUNTIME_IMAGE_FILE) is not None
    autoexec = fs.read_file("autoexec.f").decode("utf-8")
    assert "REQUIRE chiplet.f" in autoexec
    assert "_boot-leviathan-chiplet" in autoexec

    memory = create_address_space(
        topology=Topology(full_cores=1),
        bank0_size=1 << 20,
        external_size=32 << 20,
        chiplet_ports=1,
    )
    now = [0]
    memory.mmio.rtc.bind_monotonic_clock(lambda: (now.__setitem__(0, now[0] + 20_000) or now[0]))
    storage = HostedStorageService(image_path=img_path)
    rt = MegaForthRuntime(memory=memory, storage=storage)
    cfg = f"runtime=1,mem=512K,heap_block=0x10000,region_bytes=0x400,hook_id={next(_HOOK_IDS)}"
    rt.chiplet_ports.attach_module(0, LIBRARY, cfg)
    rt.chiplet_ports.set_budget(0, 4096)
    prep = prepare_image_bootstrap(
        memory=memory,
        storage=storage,
        runtime=rt,
    )
    out_text = _evaluate_program(prep.runtime, ["_boot-check-entry"], 100_000_000).decode(
        "latin-1", errors="replace"
    )
    flags = [int(v) for v in _REPORT.findall(out_text)]
    assert flags == [-1, -1, -1, -1, -1], f"expected all 4 LM-1 classes up at boot, got {flags} ({out_text!r})"
