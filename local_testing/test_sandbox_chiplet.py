# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Tests for Class 2 sandbox chiplet bridge & wire codec (Part 9c).

Verifies:
  1. Zero findings, zero mismatches, and 100% inference under Akashic's
     language checker on runtime/chiplet-bridge.f and runtime/sandbox-chiplet.f.
  2. Standalone degradation of CHIPLET-SANDBOX? and CHIPLET-SBOX-* words
     when MegaPad's chiplet.f LSBOX-* ABI is absent, plus live dynamic
     CHIPLET-BIND! dispatch over mock LSBOX-* words.
  3. Exact frozen "SBXREQ01" request packing (all 22 64-bit LE header fields,
     decoded instruction bytes, initial memory, and typed/scalar inputs)
     for BOTH typed and scalar verified plans compiled with Akashic's real
     sandbox/compiler.f + verifier.f + plan.f.
  4. Exact "SBXRES01" response unpacking for typed OK, typed guest trap,
     and scalar OK responses sealing canonical SBOX-VM-RESULT-VALID? /
     _SVM-SCALAR-RESULT-VALID? envelopes, plus hostile/malformed rejection.
  5. End-to-end SBOX-CHIP-RUN-TYPED, SBOX-CHIP-RUN-SCALAR, and
     SBOX-CHIP-DISPATCH-TYPED (both local sandbox-host.f/vm.f fallback and
     live mock LSBOX-RUN chiplet execution yielding identical canonical
     value-codec output).
"""

from __future__ import annotations

import re
import struct

import pytest

from akashic_path import AKASHIC_ROOT  # noqa: E402
from native_forth import NativeForth, _evaluate_program  # noqa: E402
from toolchain.language.measure import _module_run  # noqa: E402
from toolchain.language.vocabulary import megapad_root  # noqa: E402

MEGAPAD_ROOT = megapad_root(AKASHIC_ROOT)

REQ_MAGIC = 0x5342585245513031  # "SBXREQ01"
RES_MAGIC = 0x5342585245533031  # "SBXRES01"

# Load scalar qualification profile helper inline from local_testing/.
QUAL_PROFILE_LINES = tuple(
    line
    for line in (
        AKASHIC_ROOT / "local_testing" / "sandbox-qualification-profile.f"
    ).read_text(encoding="utf-8").splitlines()
)

PRELUDE = QUAL_PROFILE_LINES + (
    "524288 ALLOCATE THROW CONSTANT _SC-ARENA",
    "VARIABLE _SC-PTR",
    ": _SC-RESET  ( -- ) _SC-ARENA _SC-PTR ! ;",
    ": _SC-ALLOC  ( u -- addr ) _SC-PTR @ 7 + -8 AND DUP ROT + 7 + -8 AND _SC-PTR ! ;",
    "_SC-RESET",
)

SUITE = NativeForth(
    (
        "runtime/sandbox-chiplet.f",
        "sandbox/profile-codec.f",
        "sandbox/compiler.f",
        "sandbox/verifier.f",
    ),
    prelude=PRELUDE,
)


@pytest.fixture(scope="module")
def machine():
    return SUITE.shared()


def _run_ints(machine, lines: list[str], steps: int = 400_000_000) -> list[int]:
    raw = machine.run(lines, steps)
    text = "".join(chr(b) if 0x20 <= b < 0x7F or b == 10 else "" for b in raw)
    assert "??" not in text and "ABORT" not in text and "not found" not in text.lower(), (
        f"Forth execution failed:\n{text[-2000:]}"
    )
    return [int(tok) for tok in text.split() if re.fullmatch(r"-?\d+", tok)]


def _encode_i64_value(val: int) -> bytes:
    """Canonical sandbox value-codec.md I64 occurrence (24 bytes)."""
    return struct.pack("<BBHIQq", 2, 0, 0, 0, 8, val)


def _make_sbxres01(
    *,
    cls: int = 0,
    detail: int = 0,
    aux: int = 0,
    instr_usage: int = 12,
    val_usage: int = 3,
    copy_usage: int = 0,
    result_count: int = 1,
    payload: bytes = b"",
    magic: int = RES_MAGIC,
    total_override: int | None = None,
    res0: int = 0,
    res1: int = 0,
) -> bytes:
    total = (96 + len(payload)) if total_override is None else total_override
    hdr = struct.pack(
        "<12Q",
        magic,
        total,
        cls,
        detail,
        aux,
        instr_usage,
        val_usage,
        copy_usage,
        len(payload),
        result_count,
        res0,
        res1,
    )
    return hdr + payload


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


def _setup_limits_lines(vm_lim: str, val_lim: str) -> list[str]:
    return [
        f"SBOX-VM-LIMITS-SIZE _SC-ALLOC VALUE {vm_lim}",
        f"10000 {vm_lim} SBOX-VM-LIMIT-INSTRUCTIONS 8 * + !",
        f"1000  {vm_lim} SBOX-VM-LIMIT-VALUE-OPS 8 * + !",
        f"4096  {vm_lim} SBOX-VM-LIMIT-COPY-BYTES 8 * + !",
        f"64    {vm_lim} SBOX-VM-LIMIT-DATA-STACK 8 * + !",
        f"16    {vm_lim} SBOX-VM-LIMIT-CALL-FRAMES 8 * + !",
        f"8     {vm_lim} SBOX-VM-LIMIT-LOOP-FRAMES 8 * + !",
        f"256   {vm_lim} SBOX-VM-LIMIT-MEMORY-BYTES 8 * + !",
        f"SBOX-VALUE-LIMITS-SIZE _SC-ALLOC VALUE {val_lim}",
        f"{val_lim} SBOX-VALUE-LIMITS-BEGIN THROW",
        f"8    SBOX-VALUE-LIMIT-DEPTH               {val_lim} SBOX-VALUE-LIMIT! THROW",
        f"1024 SBOX-VALUE-LIMIT-BLOB-BYTES          {val_lim} SBOX-VALUE-LIMIT! THROW",
        f"64   SBOX-VALUE-LIMIT-LIST-COUNT          {val_lim} SBOX-VALUE-LIMIT! THROW",
        f"64   SBOX-VALUE-LIMIT-MAP-COUNT           {val_lim} SBOX-VALUE-LIMIT! THROW",
        f"128  SBOX-VALUE-LIMIT-INPUT-NODES         {val_lim} SBOX-VALUE-LIMIT! THROW",
        f"4096 SBOX-VALUE-LIMIT-INPUT-BYTES         {val_lim} SBOX-VALUE-LIMIT! THROW",
        f"128  SBOX-VALUE-LIMIT-OUTPUT-ARENA-NODES  {val_lim} SBOX-VALUE-LIMIT! THROW",
        f"4096 SBOX-VALUE-LIMIT-OUTPUT-ARENA-BYTES  {val_lim} SBOX-VALUE-LIMIT! THROW",
        f"64   SBOX-VALUE-LIMIT-OUTPUT-RESULT-NODES {val_lim} SBOX-VALUE-LIMIT! THROW",
        f"2048 SBOX-VALUE-LIMIT-OUTPUT-RESULT-BYTES {val_lim} SBOX-VALUE-LIMIT! THROW",
        f"{val_lim} SBOX-VALUE-LIMITS-SEAL THROW",
    ]


# ---------------------------------------------------------------------------
# 1. Language checker hygiene
# ---------------------------------------------------------------------------


@pytest.mark.parametrize(
    "module",
    ["akashic/runtime/chiplet-bridge.f", "akashic/runtime/sandbox-chiplet.f"],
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


# ---------------------------------------------------------------------------
# 2. chiplet-bridge.f Class 2 sandbox wrappers: standalone + live mock LSBOX-*
# ---------------------------------------------------------------------------


def test_chiplet_bridge_sandbox_standalone_degradation(machine):
    ints = _run_ints(machine, [
        "CHIPLET-BIND!",
        "CHIPLET-SANDBOX? .",
        "0 0 0 CHIPLET-SBOX-SUBMIT . .",
        "1 0 0 CHIPLET-SBOX-POLL . . . . .",
        "1 0 0 CHIPLET-SBOX-AWAIT . . . .",
        "1 CHIPLET-SBOX-CANCEL .",
        "0 0 0 0 CHIPLET-SBOX-RUN . . . .",
    ])
    absent = -1201
    assert ints == [
        0,                            # CHIPLET-SANDBOX?
        absent, 0,                    # SUBMIT: ior, tag
        0, absent, 0, 0, 0,           # POLL: done?, status, detail, class, out-len
        absent, 0, 0, 0,              # AWAIT: status, detail, class, out-len
        absent,                       # CANCEL: ior
        absent, 0, 0, 0,              # RUN: ior, detail, class, out-len
    ]


def test_chiplet_bridge_sandbox_dynamic_rebind_mock_lsbox():
    """Simulate MegaPad chiplet.f exporting LSBOX-* and verify CHIPLET-BIND!
    routes every Class 2 wrapper cleanly."""
    fresh = SUITE.machine()
    lines = [
        "VARIABLE _MLS-READY  TRUE _MLS-READY !",
        ": LSBOX-READY?  ( -- flag ) _MLS-READY @ ;",
        ": LSBOX-SUBMIT  ( req-a req-u out-cap -- tag ior ) + + 700 + 0 ;",
        ": LSBOX-POLL    ( tag dst-a dst-cap -- out-len class detail status done? ) DROP DROP 10 + 0 0 0 TRUE ;",
        ": LSBOX-AWAIT   ( tag dst-a dst-cap -- out-len class detail status ) DROP DROP 20 + 4 8 0 ;",
        ": LSBOX-CANCEL  ( tag -- ior ) 55 = IF 0 ELSE -1205 THEN ;",
        ": LSBOX-RUN     ( req-a req-u dst-a dst-cap -- out-len class detail ior ) DROP DROP NIP 96 + 0 0 0 ;",
        "CHIPLET-BIND!",
        "CHIPLET-SANDBOX? .",
        "10 20 30 CHIPLET-SBOX-SUBMIT . .",
        "77 0 0 CHIPLET-SBOX-POLL . . . . .",
        "77 0 0 CHIPLET-SBOX-AWAIT . . . .",
        "55 CHIPLET-SBOX-CANCEL .",
        "100 32 200 512 CHIPLET-SBOX-RUN . . . .",
        "FALSE _MLS-READY !",
        "CHIPLET-SANDBOX? .",
        "10 20 30 CHIPLET-SBOX-SUBMIT . .",
    ]
    raw = _evaluate_program(fresh, lines, 200_000_000)
    text = "".join(chr(b) if 0x20 <= b < 0x7F or b == 10 else "" for b in raw)
    assert "??" not in text and "ABORT" not in text, text[-1500:]
    ints = [int(tok) for tok in text.split() if re.fullmatch(r"-?\d+", tok)]
    assert ints == [
        -1,                   # CHIPLET-SANDBOX?
        0, 760,               # SUBMIT: ior=0, tag=700+60
        -1, 0, 0, 0, 87,      # POLL: done=-1, status=0, detail=0, class=0, out-len=87
        0, 8, 4, 97,          # AWAIT: status=0, detail=8, class=4, out-len=97
        0,                    # CANCEL(55): 0
        0, 0, 0, 128,         # RUN: ior=0, detail=0, class=0, out-len=96+32
        0,                    # READY=FALSE -> CHIPLET-SANDBOX? = 0
        -1201, 0,             # degrades cleanly when LSBOX-READY? is false
    ]


# ---------------------------------------------------------------------------
# 3. Real compiler + verifier -> SBXREQ01 pack & SBXRES01 unpack (typed & scalar)
# ---------------------------------------------------------------------------


def test_pack_typed_and_scalar_verified_plans_exact_wire_layout(machine):
    # Typed program: helper function first, then main entry (so ENTRY_PC > 0!),
    # doubling an I64 typed value (V.I64.GET DUP I64.ADD V.NEW.I64).
    typed_src = (
        "FUNCTION dbl PARAMS 1 RESULTS 1 LOCALS 0 "
        "DUP I64.ADD RETURN END "
        "FUNCTION main PARAMS 1 RESULTS 1 LOCALS 1 "
        "V.I64.GET LOCAL.TEE 0 DROP LOCAL.GET 0 CALL dbl V.NEW.I64 RETURN END "
        "ENTRY SIGNATURE 1 main main"
    )
    # Scalar program: helper first, then entry taking 2 scalar args and returning 1.
    scalar_src = (
        "FUNCTION add1 PARAMS 1 RESULTS 1 LOCALS 0 "
        "1 I64.ADD RETURN END "
        "FUNCTION sum PARAMS 2 RESULTS 1 LOCALS 1 "
        "I64.ADD LOCAL.SET 0 LOCAL.GET 0 CALL add1 RETURN END "
        "ENTRY sum sum"
    )
    typed_in = _encode_i64_value(21)

    lines = [
        "_SC-RESET",
        "SBOX-PROFILE-SIZE _SC-ALLOC VALUE _TP-PURE",
        "SBOX-PROFILE-SIZE _SC-ALLOC VALUE _TP-QUAL",
        "SBOX-PROFILE-LOAD-WORKSPACE-SIZE _SC-ALLOC VALUE _TP-LOAD",
        "_TP-PURE _TP-LOAD SBOX-PROFILE-PURE-INIT THROW",
        "_TP-QUAL _TP-LOAD SBOX-QUALIFICATION-INIT THROW",
        "65536 _SC-ALLOC VALUE _TP-CWK",
        "8192  _SC-ALLOC VALUE _TP-ART1",
        "8192  _SC-ALLOC VALUE _TP-ART2",
        "65536 _SC-ALLOC VALUE _TP-VWK",
        "16384 _SC-ALLOC VALUE _TP-PLAN1",
        "16384 _SC-ALLOC VALUE _TP-PLAN2",
        "16384 _SC-ALLOC VALUE _TP-REQ1",
        "16384 _SC-ALLOC VALUE _TP-REQ2",
        "64    _SC-ALLOC VALUE _TP-TIN",
        "64    _SC-ALLOC VALUE _TP-SARG",
        "512   _SC-ALLOC VALUE _TP-SRC1",
        "512   _SC-ALLOC VALUE _TP-SRC2",
    ]
    lines += _setup_limits_lines("_TP-VML", "_TP-VALL")
    lines += _emit_bytes("_TP-TIN", typed_in)
    lines += _emit_bytes("_TP-SRC1", typed_src.encode("ascii"))
    lines += _emit_bytes("_TP-SRC2", scalar_src.encode("ascii"))
    lines += [
        "10 _TP-SARG !  31 _TP-SARG 8 + !",
        # Compile & verify typed plan with 64-byte guest memory
        f"_TP-SRC1 {len(typed_src)} _TP-PURE 64 _TP-ART1 8192 _TP-CWK SBOX-COMPILE THROW VALUE _TP-A1U",
        "_TP-ART1 _TP-A1U SBOX-PLAN-MEASURE THROW VALUE _TP-P1U",
        "_TP-ART1 _TP-A1U _TP-PURE _TP-PLAN1 _TP-P1U _TP-VWK SBOX-VERIFY THROW",
        # Measure & pack typed SBXREQ01
        f"_TP-PLAN1 {len(typed_in)} SBOX-CHIP-MEASURE-REQ THROW VALUE _TP-M1",
        f"_TP-PLAN1 0 _TP-VML _TP-VALL _TP-TIN {len(typed_in)} _TP-REQ1 16384 SBOX-CHIP-PACK-TYPED THROW VALUE _TP-R1U",
        # Compile & verify scalar plan with 128-byte guest memory
        f"_TP-SRC2 {len(scalar_src)} _TP-QUAL 128 _TP-ART2 8192 _TP-CWK SBOX-COMPILE THROW VALUE _TP-A2U",
        "_TP-ART2 _TP-A2U SBOX-PLAN-MEASURE THROW VALUE _TP-P2U",
        "_TP-ART2 _TP-A2U _TP-QUAL _TP-PLAN2 _TP-P2U _TP-VWK SBOX-VERIFY THROW",
        # Measure & pack scalar SBXREQ01 (2 scalar args = 16 bytes)
        "_TP-PLAN2 16 SBOX-CHIP-MEASURE-REQ THROW VALUE _TP-M2",
        "_TP-PLAN2 0 _TP-VML _TP-SARG 2 _TP-REQ2 16384 SBOX-CHIP-PACK-SCALAR THROW VALUE _TP-R2U",
        # Print addresses, sizes, and plan instruction counts for exact Python byte audit
        "_TP-M1 . _TP-R1U . _TP-REQ1 . _TP-PLAN1 SBOX-PLAN-INSTRUCTION-N@ . _TP-PLAN1 _SPLAN-DECODED .",
        "_TP-M2 . _TP-R2U . _TP-REQ2 . _TP-PLAN2 SBOX-PLAN-INSTRUCTION-N@ . _TP-PLAN2 _SPLAN-DECODED .",
        # Also verify capacity rejection when req-cap is 1 byte short
        f"_TP-PLAN1 0 _TP-VML _TP-VALL _TP-TIN {len(typed_in)} _TP-REQ1 _TP-R1U 1- SBOX-CHIP-PACK-TYPED . .",
        # And signature mismatch rejection (packing typed plan as scalar, scalar plan as typed)
        "_TP-PLAN1 0 _TP-VML _TP-SARG 1 _TP-REQ2 16384 SBOX-CHIP-PACK-SCALAR . .",
        f"_TP-PLAN2 0 _TP-VML _TP-VALL _TP-TIN {len(typed_in)} _TP-REQ1 16384 SBOX-CHIP-PACK-TYPED . .",
    ]
    ints = _run_ints(machine, lines)
    m1, r1u, req1_addr, n1, dec1_addr = ints[0:5]
    m2, r2u, req2_addr, n2, dec2_addr = ints[5:10]
    assert m1 == r1u
    assert m2 == r2u
    # Capacity rejection (3 = SBOX-CHIP-S-CAPACITY, req-len = 0)
    assert ints[10:12] == [3, 0]
    # Entry signature mismatch rejections (5 = SBOX-CHIP-S-ENTRY, req-len = 0)
    assert ints[12:14] == [5, 0]
    assert ints[14:16] == [5, 0]

    # Inspect exact typed SBXREQ01 bytes directly in guest memory
    req1 = machine.runtime.memory.read_bytes(req1_addr, r1u)
    dec1 = machine.runtime.memory.read_bytes(dec1_addr, n1 * 32)
    hdr1 = struct.unpack_from("<22Q", req1, 0)
    assert hdr1[0] == REQ_MAGIC
    assert hdr1[1] == 1          # FLAGS: bit 0 = typed
    assert hdr1[2] == 3          # ENTRY_PC: dbl has 3 instrs (DUP, I64.ADD, RETURN)
    assert hdr1[3] == 1          # ENTRY_LOCALS
    assert hdr1[4] == 1          # ENTRY_PARAMS
    assert hdr1[5] == 1          # ENTRY_RESULTS
    assert hdr1[6] == 10000      # LIMIT_INSTRUCTIONS
    assert hdr1[7] == 1000       # LIMIT_VALUE_OPS
    assert hdr1[8] == 4096       # LIMIT_COPY_BYTES
    assert hdr1[9] == 64         # LIMIT_DATA_STACK
    assert hdr1[10] == 16        # LIMIT_CALL_FRAMES
    assert hdr1[11] == 8         # LIMIT_LOOP_FRAMES
    assert hdr1[12] == 64        # LIMIT_MEMORY_BYTES == plan.MEMORY_U
    assert hdr1[13] == 64        # LIMIT_OUTPUT_NODES (min(128, 64))
    assert hdr1[14] == 2048      # LIMIT_OUTPUT_BYTES (min(4096, 2048))
    assert hdr1[15] == n1        # INSTR_COUNT
    assert hdr1[16] == 176       # INSTR_OFF
    assert hdr1[17] == 176 + n1 * 32  # INIT_MEM_OFF
    assert hdr1[18] == 0         # INIT_MEM_LEN
    assert hdr1[19] == 176 + n1 * 32  # INPUT_OFF (8-byte aligned)
    assert hdr1[20] == len(typed_in)  # INPUT_LEN
    assert hdr1[21] == 0         # reserved
    assert req1[hdr1[16] : hdr1[16] + n1 * 32] == dec1
    assert req1[hdr1[19] : hdr1[19] + hdr1[20]] == typed_in

    # Inspect exact scalar SBXREQ01 bytes directly in guest memory
    req2 = machine.runtime.memory.read_bytes(req2_addr, r2u)
    dec2 = machine.runtime.memory.read_bytes(dec2_addr, n2 * 32)
    hdr2 = struct.unpack_from("<22Q", req2, 0)
    assert hdr2[0] == REQ_MAGIC
    assert hdr2[1] == 0          # FLAGS: scalar
    assert hdr2[2] == 3          # ENTRY_PC: add1 has 3 instrs (LIT 1, I64.ADD, RETURN)
    assert hdr2[3] == 1          # ENTRY_LOCALS
    assert hdr2[4] == 2          # ENTRY_PARAMS
    assert hdr2[5] == 1          # ENTRY_RESULTS
    assert hdr2[12] == 128       # LIMIT_MEMORY_BYTES == plan.MEMORY_U
    assert hdr2[13] == 1         # LIMIT_OUTPUT_NODES (positive floor for LM-1)
    assert hdr2[14] == 64        # LIMIT_OUTPUT_BYTES (positive floor for LM-1)
    assert hdr2[15] == n2
    assert hdr2[16] == 176
    assert hdr2[20] == 16        # 2 * 8-byte scalar args
    assert hdr2[21] == 0
    assert req2[hdr2[16] : hdr2[16] + n2 * 32] == dec2
    assert struct.unpack_from("<2q", req2, hdr2[19]) == (10, 31)


def test_unpack_typed_and_scalar_responses_and_malformed_rejection(machine):
    ok_payload = _encode_i64_value(42)
    res_typed_ok = _make_sbxres01(
        cls=0, detail=0, aux=0, instr_usage=17, val_usage=2, copy_usage=8,
        result_count=1, payload=ok_payload,
    )
    res_typed_trap = _make_sbxres01(
        cls=4, detail=8, aux=0, instr_usage=9, val_usage=0, copy_usage=0,
        result_count=0, payload=b"",
    )
    res_scalar_ok = _make_sbxres01(
        cls=0, detail=0, aux=0, instr_usage=11, val_usage=0, copy_usage=0,
        result_count=2, payload=struct.pack("<2q", 42, -99),
    )
    res_bad_magic = _make_sbxres01(magic=0x1122334455667788, payload=ok_payload)
    res_bad_res0 = _make_sbxres01(res0=1, payload=ok_payload)
    res_bad_len = _make_sbxres01(total_override=128, payload=ok_payload)
    res_bad_ok_short = _make_sbxres01(cls=0, payload=b"\x00" * 4)
    res_bad_trap_payload = _make_sbxres01(cls=4, detail=8, payload=ok_payload)

    lines = [
        "_SC-RESET",
        "512 _SC-ALLOC VALUE _TU-R1",
        "512 _SC-ALLOC VALUE _TU-R2",
        "512 _SC-ALLOC VALUE _TU-R3",
        "512 _SC-ALLOC VALUE _TU-B1",
        "512 _SC-ALLOC VALUE _TU-B2",
        "512 _SC-ALLOC VALUE _TU-B3",
        "512 _SC-ALLOC VALUE _TU-B4",
        "512 _SC-ALLOC VALUE _TU-B5",
        "512 _SC-ALLOC VALUE _TU-DST1",
        "512 _SC-ALLOC VALUE _TU-DST",
        "512 _SC-ALLOC VALUE _TU-SDST",
    ]
    lines += _emit_bytes("_TU-R1", res_typed_ok)
    lines += _emit_bytes("_TU-R2", res_typed_trap)
    lines += _emit_bytes("_TU-R3", res_scalar_ok)
    lines += _emit_bytes("_TU-B1", res_bad_magic)
    lines += _emit_bytes("_TU-B2", res_bad_res0)
    lines += _emit_bytes("_TU-B3", res_bad_len)
    lines += _emit_bytes("_TU-B4", res_bad_ok_short)
    lines += _emit_bytes("_TU-B5", res_bad_trap_payload)
    lines += [
        # 1. Typed OK (dedicated destination buffer so later cases don't overwrite it)
        f"_TU-R1 {len(res_typed_ok)} _TU-DST1 512 SBOX-CHIP-UNPACK-RESULT .",
        "_TU-DST1 SBOX-VM-RESULT-VALID? .",
        "_TU-DST1 SBOX-VM-RESULT-CLASS@ .",
        "_TU-DST1 SBOX-VM-RESULT-DETAIL@ .",
        "_TU-DST1 SBOX-VM-RESULT-USAGE@ .",
        "_TU-DST1 SBOX-VM-RESULT-VALUE-OPS-USAGE@ .",
        "_TU-DST1 SBOX-VM-RESULT-COPY-USAGE@ .",
        "_TU-DST1 SBOX-VM-RESULT-CANDIDATE@ . . .",
        # 2. Typed Trap
        f"_TU-R2 {len(res_typed_trap)} _TU-DST 512 SBOX-CHIP-UNPACK-RESULT .",
        "_TU-DST SBOX-VM-RESULT-VALID? .",
        "_TU-DST SBOX-VM-RESULT-CLASS@ .",
        "_TU-DST SBOX-VM-RESULT-DETAIL@ .",
        "_TU-DST SBOX-VM-RESULT-USAGE@ .",
        # 3. Scalar OK (2 cells: 42, -99)
        f"_TU-R3 {len(res_scalar_ok)} _TU-SDST SBOX-CHIP-UNPACK-SCALAR .",
        "_TU-SDST _SVM-SCALAR-RESULT-VALID? .",
        "_TU-SDST _SVM-SCALAR-RESULT-CLASS@ .",
        "_TU-SDST _SVM-SCALAR-RESULT-USAGE@ .",
        "_TU-SDST _SVM-SCALAR-RESULT-COUNT@ .",
        "0 _TU-SDST _SVM-SCALAR-RESULT-CELL@ . .",
        "1 _TU-SDST _SVM-SCALAR-RESULT-CELL@ . .",
        # 4. Malformed & edge rejections
        f"_TU-B1 {len(res_bad_magic)} _TU-DST 512 SBOX-CHIP-UNPACK-RESULT .",
        f"_TU-B2 {len(res_bad_res0)} _TU-DST 512 SBOX-CHIP-UNPACK-RESULT .",
        f"_TU-B3 {len(res_bad_len)} _TU-DST 512 SBOX-CHIP-UNPACK-RESULT .",
        f"_TU-B4 {len(res_bad_ok_short)} _TU-DST 512 SBOX-CHIP-UNPACK-RESULT .",
        f"_TU-B5 {len(res_bad_trap_payload)} _TU-DST 512 SBOX-CHIP-UNPACK-RESULT .",
        # Capacity too small (96 + 24 = 120 > 110) -> SBOX-CHIP-S-CAPACITY (3)
        f"_TU-R1 {len(res_typed_ok)} _TU-DST 110 SBOX-CHIP-UNPACK-RESULT .",
        # Alias overlap -> SBOX-CHIP-S-ALIAS (4)
        f"_TU-R1 {len(res_typed_ok)} _TU-R1 512 SBOX-CHIP-UNPACK-RESULT .",
    ]
    ints = _run_ints(machine, lines)
    # 1. Typed OK
    assert ints[0:7] == [0, -1, 0, 0, 17, 2, 8]
    cand_flag, cand_len, cand_addr = ints[7:10]
    assert cand_flag == -1 and cand_len == len(ok_payload)
    assert machine.runtime.memory.read_bytes(cand_addr, cand_len) == ok_payload
    # 2. Typed Trap
    assert ints[10:15] == [0, -1, 4, 8, 9]
    # 3. Scalar OK
    assert ints[15:24] == [0, -1, 0, 11, 2, -1, 42, -1, -99]
    # 4. Rejections: 5 protocol (9), 1 capacity (3), 1 alias (4)
    assert ints[24:31] == [9, 9, 9, 9, 9, 3, 4]


# ---------------------------------------------------------------------------
# 4. End-to-end SBOX-CHIP-DISPATCH-TYPED: local vm.f fallback vs live mock LSBOX
# ---------------------------------------------------------------------------


def test_dispatch_typed_local_fallback_and_chiplet_parity():
    """Runs the exact same verified typed sandbox module via
    SBOX-CHIP-DISPATCH-TYPED:
      (a) with CHIPLET-SANDBOX? == FALSE -> falls back to sandbox-host.f / vm.f
      (b) with mock LSBOX-RUN bound -> packs SBXREQ01, runs chiplet, unpacks SBXRES01
    and asserts both produce SBOX-VM-RESULT-VALID? == TRUE with identical
    canonical value-codec output bytes for 21 * 2 = 42."""
    fresh = SUITE.machine()
    typed_src = (
        "FUNCTION main PARAMS 1 RESULTS 1 LOCALS 0 "
        "V.I64.GET DUP I64.ADD V.NEW.I64 RETURN END "
        "ENTRY SIGNATURE 1 main main"
    )
    in_bytes = _encode_i64_value(21)
    expected_out = _encode_i64_value(42)

    lines = [
        "_SC-RESET",
        "SBOX-PROFILE-SIZE _SC-ALLOC VALUE _TD-PROF",
        "SBOX-PROFILE-LOAD-WORKSPACE-SIZE _SC-ALLOC VALUE _TD-LOAD",
        "_TD-PROF _TD-LOAD SBOX-PROFILE-PURE-INIT THROW",
        "65536 _SC-ALLOC VALUE _TD-CWK",
        "8192  _SC-ALLOC VALUE _TD-ART",
        "65536 _SC-ALLOC VALUE _TD-VWK",
        "16384 _SC-ALLOC VALUE _TD-PLAN",
        "16384 _SC-ALLOC VALUE _TD-WORK",
        "1024  _SC-ALLOC VALUE _TD-RES-LOC",
        "1024  _SC-ALLOC VALUE _TD-RES-CHP",
        "64    _SC-ALLOC VALUE _TD-IN",
        "512   _SC-ALLOC VALUE _TD-SRC",
    ]
    lines += _setup_limits_lines("_TD-VML", "_TD-VALL")
    lines += _emit_bytes("_TD-IN", in_bytes)
    lines += _emit_bytes("_TD-SRC", typed_src.encode("ascii"))
    lines += [
        f"_TD-SRC {len(typed_src)} _TD-PROF 0 _TD-ART 8192 _TD-CWK SBOX-COMPILE THROW VALUE _TD-AU",
        "_TD-ART _TD-AU SBOX-PLAN-MEASURE THROW VALUE _TD-PU",
        "_TD-ART _TD-AU _TD-PROF _TD-PLAN _TD-PU _TD-VWK SBOX-VERIFY THROW",
        # Active parent context for local fallback
        "1 CTX-NEW THROW VALUE _TD-CTX",
        "CTX-F-ACTIVE _TD-CTX CTX.FLAGS !",
        # (a) Standalone: SBOX-CHIP-RUN-TYPED -> SBOX-CHIP-S-ABSENT (1)
        f"_TD-PLAN 0 _TD-VML _TD-VALL _TD-IN {len(in_bytes)} _TD-WORK 16384 _TD-RES-LOC 1024 SBOX-CHIP-RUN-TYPED .",
        # (a) SBOX-CHIP-DISPATCH-TYPED falls back to local sandbox-host.f + vm.f!
        f"_TD-CTX _TD-PLAN 0 _TD-VML _TD-VALL _TD-IN {len(in_bytes)} _TD-WORK 16384 _TD-RES-LOC 1024 SBOX-CHIP-DISPATCH-TYPED .",
        "_TD-RES-LOC SBOX-VM-RESULT-VALID? .",
        "_TD-RES-LOC SBOX-VM-RESULT-CLASS@ .",
        "_TD-RES-LOC SBOX-VM-RESULT-CANDIDATE@ . . .",
        # (b) Install mock LSBOX-RUN that inspects SBXREQ01 magic/input I64,
        # doubles the I64, and emits a valid SBXRES01!
        "VARIABLE _TD-CHIP-CALLS  0 _TD-CHIP-CALLS !",
        "VARIABLE _MR-REQ  VARIABLE _MR-DST  VARIABLE _MR-VAL",
        ": LSBOX-READY?  ( -- flag ) TRUE ;",
        ": LSBOX-RUN  ( req-a req-u dst-a dst-cap -- out-len class detail ior )",
        "    DROP _MR-DST ! DROP _MR-REQ !",
        "    1 _TD-CHIP-CALLS +!",
        "    _MR-REQ @ SBOX-BYTE-U64-LE@ SBOX-CHIP-REQ-MAGIC <> IF 0 0 0 -1206 EXIT THEN",
        "    _MR-REQ @ 152 + SBOX-BYTE-U64-LE@ _MR-REQ @ + 16 + SBOX-BYTE-U64-LE@ 2* _MR-VAL !",
        "    _MR-DST @ 120 0 FILL",
        "    SBOX-CHIP-RES-MAGIC _MR-DST @ 0  + SBOX-BYTE-U64-LE!",
        "    120                 _MR-DST @ 8  + SBOX-BYTE-U64-LE!",
        "    0                   _MR-DST @ 16 + SBOX-BYTE-U64-LE!",
        "    0                   _MR-DST @ 24 + SBOX-BYTE-U64-LE!",
        "    0                   _MR-DST @ 32 + SBOX-BYTE-U64-LE!",
        "    5                   _MR-DST @ 40 + SBOX-BYTE-U64-LE!",
        "    2                   _MR-DST @ 48 + SBOX-BYTE-U64-LE!",
        "    0                   _MR-DST @ 56 + SBOX-BYTE-U64-LE!",
        "    24                  _MR-DST @ 64 + SBOX-BYTE-U64-LE!",
        "    1                   _MR-DST @ 72 + SBOX-BYTE-U64-LE!",
        "    2 _MR-DST @ 96 + C!",
        "    8 _MR-DST @ 104 + SBOX-BYTE-U64-LE!",
        "    _MR-VAL @ _MR-DST @ 112 + SBOX-BYTE-U64-LE!",
        "    120 0 0 0 ;",
        "CHIPLET-BIND!",
        f"_TD-CTX _TD-PLAN 0 _TD-VML _TD-VALL _TD-IN {len(in_bytes)} _TD-WORK 16384 _TD-RES-CHP 1024 SBOX-CHIP-DISPATCH-TYPED .",
        "_TD-CHIP-CALLS @ .",
        "_TD-RES-CHP SBOX-VM-RESULT-VALID? .",
        "_TD-RES-CHP SBOX-VM-RESULT-CLASS@ .",
        "_TD-RES-CHP SBOX-VM-RESULT-CANDIDATE@ . . .",
        "_TD-CTX CTX-FREE",
    ]
    raw = _evaluate_program(fresh, lines, 400_000_000)
    text = "".join(chr(b) if 0x20 <= b < 0x7F or b == 10 else "" for b in raw)
    assert "??" not in text and "ABORT" not in text, text[-1500:]
    ints = [int(tok) for tok in text.split() if re.fullmatch(r"-?\d+", tok)]

    # Local fallback results
    assert ints[0] == 1       # RUN-TYPED -> SBOX-CHIP-S-ABSENT
    assert ints[1:4] == [0, -1, 0]  # DISPATCH-TYPED OK, VALID=-1, CLASS=0
    loc_flag, loc_len, loc_addr = ints[4:7]
    assert loc_flag == -1 and loc_len == len(expected_out)
    loc_bytes = fresh.memory.read_bytes(loc_addr, loc_len)
    assert loc_bytes == expected_out

    # Chiplet offload results
    assert ints[7:11] == [0, 1, -1, 0]  # DISPATCH OK, 1 chiplet call, VALID=-1, CLASS=0
    chp_flag, chp_len, chp_addr = ints[11:14]
    assert chp_flag == -1 and chp_len == len(expected_out)
    chp_bytes = fresh.memory.read_bytes(chp_addr, chp_len)
    assert chp_bytes == loc_bytes == expected_out


def test_run_scalar_absent_and_live_mock_chiplet():
    """Verify SBOX-CHIP-RUN-SCALAR returns SBOX-CHIP-S-ABSENT when unbound,
    and executes cleanly through mock LSBOX-RUN sealing a valid scalar result."""
    fresh = SUITE.machine()
    scalar_src = (
        "FUNCTION sum PARAMS 2 RESULTS 1 LOCALS 0 "
        "I64.ADD RETURN END "
        "ENTRY sum sum"
    )
    lines = [
        "_SC-RESET",
        "SBOX-PROFILE-SIZE _SC-ALLOC VALUE _TS-QUAL",
        "SBOX-PROFILE-LOAD-WORKSPACE-SIZE _SC-ALLOC VALUE _TS-LOAD",
        "_TS-QUAL _TS-LOAD SBOX-QUALIFICATION-INIT THROW",
        "65536 _SC-ALLOC VALUE _TS-CWK",
        "8192  _SC-ALLOC VALUE _TS-ART",
        "65536 _SC-ALLOC VALUE _TS-VWK",
        "16384 _SC-ALLOC VALUE _TS-PLAN",
        "16384 _SC-ALLOC VALUE _TS-WORK",
        "512   _SC-ALLOC VALUE _TS-SRES",
        "64    _SC-ALLOC VALUE _TS-ARGS",
        "512   _SC-ALLOC VALUE _TS-SRC",
    ]
    lines += _setup_limits_lines("_TS-VML", "_TS-VALL")
    lines += _emit_bytes("_TS-SRC", scalar_src.encode("ascii"))
    lines += [
        "17 _TS-ARGS !  25 _TS-ARGS 8 + !",
        f"_TS-SRC {len(scalar_src)} _TS-QUAL 0 _TS-ART 8192 _TS-CWK SBOX-COMPILE THROW VALUE _TS-AU",
        "_TS-ART _TS-AU SBOX-PLAN-MEASURE THROW VALUE _TS-PU",
        "_TS-ART _TS-AU _TS-QUAL _TS-PLAN _TS-PU _TS-VWK SBOX-VERIFY THROW",
        # Standalone: SBOX-CHIP-S-ABSENT (1)
        "_TS-PLAN 0 _TS-VML _TS-ARGS 2 _TS-WORK 16384 _TS-SRES SBOX-CHIP-RUN-SCALAR .",
        # Install mock LSBOX-RUN summing the two 64-bit scalar input args
        "VARIABLE _MS-REQ  VARIABLE _MS-DST  VARIABLE _MS-SUM",
        ": LSBOX-READY?  ( -- flag ) TRUE ;",
        ": LSBOX-RUN  ( req-a req-u dst-a dst-cap -- out-len class detail ior )",
        "    DROP _MS-DST ! DROP _MS-REQ !",
        "    _MS-REQ @ 152 + SBOX-BYTE-U64-LE@ _MS-REQ @ +",
        "    DUP SBOX-BYTE-U64-LE@ SWAP 8 + SBOX-BYTE-U64-LE@ + _MS-SUM !",
        "    _MS-DST @ 104 0 FILL",
        "    SBOX-CHIP-RES-MAGIC _MS-DST @ 0  + SBOX-BYTE-U64-LE!",
        "    104                 _MS-DST @ 8  + SBOX-BYTE-U64-LE!",
        "    0                   _MS-DST @ 16 + SBOX-BYTE-U64-LE!",
        "    0                   _MS-DST @ 24 + SBOX-BYTE-U64-LE!",
        "    0                   _MS-DST @ 32 + SBOX-BYTE-U64-LE!",
        "    4                   _MS-DST @ 40 + SBOX-BYTE-U64-LE!",
        "    0                   _MS-DST @ 48 + SBOX-BYTE-U64-LE!",
        "    0                   _MS-DST @ 56 + SBOX-BYTE-U64-LE!",
        "    8                   _MS-DST @ 64 + SBOX-BYTE-U64-LE!",
        "    1                   _MS-DST @ 72 + SBOX-BYTE-U64-LE!",
        "    _MS-SUM @           _MS-DST @ 96 + SBOX-BYTE-U64-LE!",
        "    104 0 0 0 ;",
        "CHIPLET-BIND!",
        "_TS-PLAN 0 _TS-VML _TS-ARGS 2 _TS-WORK 16384 _TS-SRES SBOX-CHIP-RUN-SCALAR .",
        "_TS-SRES _SVM-SCALAR-RESULT-VALID? .",
        "_TS-SRES _SVM-SCALAR-RESULT-CLASS@ .",
        "_TS-SRES _SVM-SCALAR-RESULT-COUNT@ .",
        "0 _TS-SRES _SVM-SCALAR-RESULT-CELL@ . .",
    ]
    raw = _evaluate_program(fresh, lines, 400_000_000)
    text = "".join(chr(b) if 0x20 <= b < 0x7F or b == 10 else "" for b in raw)
    assert "??" not in text and "ABORT" not in text, text[-1500:]
    ints = [int(tok) for tok in text.split() if re.fullmatch(r"-?\d+", tok)]
    assert ints == [1, 0, -1, 0, 1, -1, 42]
