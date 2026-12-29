# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Tests for search/scored-search.f and search/sliding-puzzle.f (Part 9f).

Verifies:
  1. Zero findings, zero mismatches, and 100% inference under Akashic's
     language checker for both scored-search.f and sliding-puzzle.f.
  2. Bit-for-bit parity of all three MegaPad tile-engine scoring kernels
     (SSEARCH-KERNEL-LINEAR, SSEARCH-KERNEL-NET2, SSEARCH-KERNEL-SIMILAR)
     against exact Python integer references across randomized signed/unsigned
     8-bit inputs, edge cases, short groups (< 64), exact groups (64),
     multi-group batches (> 64), multi-tile feature rows, and ReLU clamping.
  3. Deterministic on-machine preference learning via SSEARCH-LEARN-STEP and
     SSEARCH-LEARN-MARGIN-STEP.
  4. SSEARCH-RANK deterministic tie-breaking and top-k selection over
     multi-group batches (both row features and indexed similarity).
  5. SSEARCH-BEAM and SSEARCH-BEST-FIRST on synthetic trees/graphs (tie-break,
     deduplication, cost re-discovery, budget/empty/capacity/cancel/failure)
     and end-to-end on the 3x3 sliding-tile 8-puzzle solver (optimal path
     verification against exact Python BFS and cross-run determinism).
"""

from __future__ import annotations

from collections import deque
import random
import re
import struct

import pytest

from akashic_path import AKASHIC_ROOT  # noqa: E402
from native_forth import NativeForth  # noqa: E402
from toolchain.language.measure import _module_run  # noqa: E402
from toolchain.language.vocabulary import megapad_root  # noqa: E402

MEGAPAD_ROOT = megapad_root(AKASHIC_ROOT)

PRELUDE = (
    # Reusable 1 MiB XMEM bump arena for test buffers so Bank 0 dictionary
    # never grows across tests in the shared machine.
    "1048576 ALLOCATE THROW CONSTANT _TA-BASE",
    "VARIABLE _TA-PTR",
    ": _TA-RESET  ( -- ) _TA-BASE _TA-PTR ! ;",
    ": _TA-ALLOC  ( u -- addr ) _TA-PTR @ _SS-ALIGN64 DUP ROT + _SS-ALIGN64 _TA-PTR ! ;",
    "_TA-RESET",
)

SUITE = NativeForth(("search/sliding-puzzle.f",), prelude=PRELUDE)


@pytest.fixture(scope="module")
def machine():
    return SUITE.shared()


def _run_ints(machine, lines: list[str], steps: int = 300_000_000) -> list[int]:
    raw = machine.run(lines, steps)
    text = "".join(chr(b) if 0x20 <= b < 0x7F or b == 10 else "" for b in raw)
    assert "??" not in text and "ABORT" not in text and "not found" not in text.lower(), (
        f"Forth execution failed:\n{text[-2000:]}"
    )
    return [int(tok) for tok in text.split() if re.fullmatch(r"-?\d+", tok)]


def _to_i32(val: int) -> int:
    val &= 0xFFFFFFFF
    return val - 0x100000000 if val & 0x80000000 else val


def _to_i8(b: int) -> int:
    b &= 0xFF
    return b - 256 if b & 0x80 else b


def _emit_bytes_into(buf_expr: str, data: bytes) -> list[str]:
    """Emit Forth lines that populate BUF_EXPR with DATA using 64-bit ! where possible."""
    lines: list[str] = []
    n = len(data)
    i = 0
    chunk: list[str] = []
    while i + 8 <= n:
        q = int.from_bytes(data[i : i + 8], "little", signed=True)
        chunk.append(f"{q} {buf_expr} {i} + !")
        i += 8
        if len(chunk) >= 6:
            lines.append(" ".join(chunk))
            chunk = []
    while i < n:
        chunk.append(f"{data[i]} {buf_expr} {i} + C!")
        i += 1
    if chunk:
        lines.append(" ".join(chunk))
    return lines


def _ref_linear(
    rows: list[bytes], weights: bytes, bias: int, signed: bool
) -> list[int]:
    """Exact Python integer reference for SSEARCH-KERNEL-LINEAR."""
    out: list[int] = []
    for row in rows:
        total = 0
        if signed:
            for xb, wb in zip(row, weights):
                total += _to_i8(xb) * _to_i8(wb)
        else:
            for xb, wb in zip(row, weights):
                total += xb * wb
        out.append(_to_i32(total + bias))
    rem = len(out) % 64
    if rem:
        out.extend([0] * (64 - rem))
    return out


def _ref_net2(
    rows: list[bytes],
    n_in: int,
    n_hid: int,
    w1: bytes,
    b1: list[int],
    shift1: int,
    w2: bytes,
    b2: int,
) -> list[int]:
    """Exact Python integer reference for SSEARCH-KERNEL-NET2."""
    out: list[int] = []
    for row in rows:
        h: list[int] = []
        for j in range(n_hid):
            acc = _to_i32(b1[j])
            base = j * n_in
            for i in range(n_in):
                acc = _to_i32(acc + _to_i8(row[i]) * _to_i8(w1[base + i]))
            shifted = acc >> shift1
            hj = 0 if shifted <= 0 else min(127, shifted)
            h.append(hj)
        score = _to_i32(b2)
        for j in range(n_hid):
            score = _to_i32(score + h[j] * _to_i8(w2[j]))
        out.append(score)
    rem = len(out) % 64
    if rem:
        out.extend([0] * (64 - rem))
    return out


def _ref_similar(
    table: list[bytes], query: bytes, indices: list[int], signed: bool
) -> list[int]:
    """Exact Python integer reference for SSEARCH-KERNEL-SIMILAR."""
    out: list[int] = []
    for idx in indices:
        vec = table[idx]
        total = 0
        if signed:
            for vb, qb in zip(vec, query):
                total += _to_i8(vb) * _to_i8(qb)
        else:
            for vb, qb in zip(vec, query):
                total += vb * qb
        out.append(_to_i32(total))
    rem = len(out) % 64
    if rem:
        out.extend([0] * (64 - rem))
    return out


# ---------------------------------------------------------------------------
# 1. Language checker hygiene
# ---------------------------------------------------------------------------


@pytest.mark.parametrize(
    "module",
    ["akashic/search/scored-search.f", "akashic/search/sliding-puzzle.f"],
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
# 2. Kernel bit-for-bit parity tests (LINEAR, NET2, SIMILAR)
# ---------------------------------------------------------------------------


@pytest.mark.parametrize(
    "seed,count,row_tiles,signed,bias,unaligned",
    [
        (101, 7, 1, True, -12345, False),     # short group < 64, signed, negative bias
        (102, 64, 1, True, 999, False),       # exact single group
        (103, 135, 1, True, -7, False),       # multi-group > 64 (3 groups, tail=7)
        (104, 19, 2, True, 50000, True),      # multi-tile row_tiles=2 + unaligned buffers
        (105, 70, 1, False, -500, False),     # unsigned 8-bit multi-group
    ],
)
def test_linear_kernel_bit_exact_parity(
    machine, seed: int, count: int, row_tiles: int, signed: bool, bias: int, unaligned: bool
):
    rng = random.Random(seed)
    row_bytes = row_tiles * 64
    rows: list[bytes] = []
    for c in range(count):
        if c == 0:
            rows.append(bytes([0x80, 0x7F, 0x00, 0xFF] * (row_bytes // 4)))
        elif c == 1:
            rows.append(bytes([0x7F, 0x80, 0xFF, 0x01] * (row_bytes // 4)))
        else:
            rows.append(bytes(rng.randrange(256) for _ in range(row_bytes)))
    weights = bytes(rng.randrange(256) for _ in range(row_bytes))
    expected = _ref_linear(rows, weights, bias, signed)
    n_images = (count + 63) // 64
    mode = "SSEARCH-MODE-S8" if signed else "SSEARCH-MODE-U8"
    offset = 7 if unaligned else 0

    lines = [
        "_TA-RESET  CHIPLET-SCORER-RESET",
        f"{count * row_bytes + 64} _TA-ALLOC {offset} + VALUE _TL-IN",
        f"{row_bytes + 64} _TA-ALLOC {offset} + VALUE _TL-W",
        f"{n_images * 256 + 64} _TA-ALLOC {offset} + VALUE _TL-OUT",
        "SSEARCH-LINEAR-SIZE _TA-ALLOC VALUE _TL-P",
        "SSEARCH-SCORER-SIZE _TA-ALLOC VALUE _TL-S",
        "0 VALUE _TL-KID",
    ]
    lines += _emit_bytes_into("_TL-IN", b"".join(rows))
    lines += _emit_bytes_into("_TL-W", weights)
    lines += [
        f"_TL-W {row_tiles} {bias} {mode} _TL-P SSEARCH-LINEAR-INIT .",
        "' SSEARCH-KERNEL-LINEAR _TL-P _TL-P SSEARCH-LINEAR-FLAGS 50 1 CHIPLET-SCORER-REGISTER . TO _TL-KID",
        "_TL-KID _TL-P SSEARCH-LINEAR-FLAGS _TL-S SSEARCH-SCORER-FROM-KID .",
        f"_TL-OUT {n_images * 256} 0xAA FILL",
        f"_TL-IN {count} _TL-OUT _TL-S SSEARCH-SCORE-BATCH . .",
        f": _TL-DUMP  {n_images * 64} 0 DO _TL-OUT I SSEARCH-SCORE@ . LOOP ;",
        "_TL-DUMP",
        "50 1 CHIPLET-OWNER-RELEASE .",
    ]
    ints = _run_ints(machine, lines)
    assert ints[:5] == [0, 0, 0, 0, n_images], f"setup/run statuses: {ints[:5]}"
    assert ints[-1] == 0
    assert ints[5:-1] == expected


@pytest.mark.parametrize(
    "seed,count,n_in,n_hid,shift1,b2",
    [
        (201, 19, 16, 8, 3, -42),     # short group, n_in < 64
        (202, 64, 64, 12, 4, 1000),   # exact single group, n_in = 64
        (203, 75, 64, 6, 2, -9999),   # multi-group > 64 (2 images, tail=11)
        (204, 9, 128, 4, 5, 77),      # multi-tile n_in = 128 (row_tiles=2)
        (205, 11, 32, 6, 0, 0),       # shift1=0 -> heavy ReLU clamping at 127
        (206, 5, 16, 0, 0, -321),     # n_hid=0 edge case -> pure b2
    ],
)
def test_net2_kernel_bit_exact_parity(
    machine, seed: int, count: int, n_in: int, n_hid: int, shift1: int, b2: int
):
    rng = random.Random(seed)
    row_tiles = (n_in + 63) // 64
    row_bytes = row_tiles * 64
    rows: list[bytes] = []
    for c in range(count):
        if c == 0:
            row = bytearray([0x7F if (i % 2 == 0) else 0x80 for i in range(n_in)])
            row.extend(b"\x00" * (row_bytes - n_in))
            rows.append(bytes(row))
        else:
            row = bytearray(rng.randrange(256) for _ in range(n_in))
            row.extend(b"\x00" * (row_bytes - n_in))
            rows.append(bytes(row))
    w1 = bytes(rng.randrange(256) for _ in range(n_hid * n_in))
    b1 = [rng.randint(-4000, 4000) for _ in range(n_hid)]
    b1_bytes = b"".join(struct.pack("<i", v) for v in b1)
    w2 = bytes(rng.randrange(256) for _ in range(n_hid))
    expected = _ref_net2(rows, n_in, n_hid, w1, b1, shift1, w2, b2)
    n_images = (count + 63) // 64
    scratch_bytes = (n_in + n_hid) * 64 + 320

    lines = [
        "_TA-RESET  CHIPLET-SCORER-RESET",
        f"{count * row_bytes + 64} _TA-ALLOC VALUE _TN-IN",
        f"{n_images * 256 + 64} _TA-ALLOC VALUE _TN-OUT",
        f"{max(len(w1), 64)} _TA-ALLOC VALUE _TN-W1",
        f"{max(len(b1_bytes), 64)} _TA-ALLOC VALUE _TN-B1",
        f"{max(len(w2), 64)} _TA-ALLOC VALUE _TN-W2",
        f"{scratch_bytes} _TA-ALLOC VALUE _TN-SCR",
        "SSEARCH-NET2-SIZE _TA-ALLOC VALUE _TN-P",
        "SSEARCH-SCORER-SIZE _TA-ALLOC VALUE _TN-S",
        "0 VALUE _TN-KID",
    ]
    lines += _emit_bytes_into("_TN-IN", b"".join(rows))
    if w1:
        lines += _emit_bytes_into("_TN-W1", w1)
    if b1_bytes:
        lines += _emit_bytes_into("_TN-B1", b1_bytes)
    if w2:
        lines += _emit_bytes_into("_TN-W2", w2)
    lines += [
        f"{n_in} {n_hid} _TN-W1 _TN-B1 {shift1} _TN-W2 {b2} _TN-SCR {scratch_bytes} _TN-P SSEARCH-NET2-INIT .",
        "' SSEARCH-KERNEL-NET2 _TN-P _TN-P SSEARCH-NET2-FLAGS 51 1 CHIPLET-SCORER-REGISTER . TO _TN-KID",
        "_TN-KID _TN-P SSEARCH-NET2-FLAGS _TN-S SSEARCH-SCORER-FROM-KID .",
        f"_TN-OUT {n_images * 256} 0x55 FILL",
        f"_TN-IN {count} _TN-OUT _TN-S SSEARCH-SCORE-BATCH . .",
        f": _TN-DUMP  {n_images * 64} 0 DO _TN-OUT I SSEARCH-SCORE@ . LOOP ;",
        "_TN-DUMP",
        "51 1 CHIPLET-OWNER-RELEASE .",
    ]
    ints = _run_ints(machine, lines)
    assert ints[:5] == [0, 0, 0, 0, n_images], f"setup/run statuses: {ints[:5]}"
    assert ints[-1] == 0
    assert ints[5:-1] == expected


@pytest.mark.parametrize(
    "seed,table_n,row_tiles,count,signed",
    [
        (301, 20, 1, 13, True),    # short group, signed
        (302, 24, 1, 70, True),    # multi-group > 64, indexed stride 8 bytes!
        (303, 12, 2, 17, False),   # multi-tile row_tiles=2, unsigned
    ],
)
def test_similar_kernel_bit_exact_parity_and_bounds(
    machine, seed: int, table_n: int, row_tiles: int, count: int, signed: bool
):
    rng = random.Random(seed)
    row_bytes = row_tiles * 64
    table = [bytes(rng.randrange(256) for _ in range(row_bytes)) for _ in range(table_n)]
    query = bytes(rng.randrange(256) for _ in range(row_bytes))
    indices = [rng.randrange(table_n) for _ in range(count)]
    expected = _ref_similar(table, query, indices, signed)
    n_images = (count + 63) // 64
    mode = "SSEARCH-MODE-S8" if signed else "SSEARCH-MODE-U8"

    lines = [
        "_TA-RESET  CHIPLET-SCORER-RESET",
        f"{table_n * row_bytes + 64} _TA-ALLOC VALUE _TS-TAB",
        f"{row_bytes + 64} _TA-ALLOC VALUE _TS-Q",
        f"{count * 8 + 64} _TA-ALLOC VALUE _TS-IDX",
        f"{n_images * 256 + 64} _TA-ALLOC VALUE _TS-OUT",
        "SSEARCH-SIMILAR-SIZE _TA-ALLOC VALUE _TS-P",
        "SSEARCH-SCORER-SIZE _TA-ALLOC VALUE _TS-S",
        "64 _TA-ALLOC VALUE _TS-BAD",
        "0 VALUE _TS-KID",
    ]
    lines += _emit_bytes_into("_TS-TAB", b"".join(table))
    lines += _emit_bytes_into("_TS-Q", query)
    idx_bytes = b"".join(struct.pack("<Q", idx) for idx in indices)
    lines += _emit_bytes_into("_TS-IDX", idx_bytes)
    lines += [
        f"_TS-TAB {table_n} {row_tiles} _TS-Q {mode} _TS-P SSEARCH-SIMILAR-INIT .",
        "' SSEARCH-KERNEL-SIMILAR _TS-P _TS-P SSEARCH-SIMILAR-FLAGS 52 1 CHIPLET-SCORER-REGISTER . TO _TS-KID",
        "_TS-KID _TS-P SSEARCH-SIMILAR-FLAGS _TS-S SSEARCH-SCORER-FROM-KID .",
        f"_TS-OUT {n_images * 256} 0xCC FILL",
        f"_TS-IDX {count} _TS-OUT _TS-S SSEARCH-SCORE-BATCH . .",
        f": _TS-DUMP  {n_images * 64} 0 DO _TS-OUT I SSEARCH-SCORE@ . LOOP ;",
        "_TS-DUMP",
        f"{table_n} _TS-BAD !",
        "_TS-BAD 1 _TS-P _TS-OUT SSEARCH-KERNEL-SIMILAR .",
        "52 1 CHIPLET-OWNER-RELEASE .",
    ]
    ints = _run_ints(machine, lines)
    assert ints[:5] == [0, 0, 0, 0, n_images], f"setup/run statuses: {ints[:5]}"
    assert ints[-2] == 7  # SSEARCH-S-INVALID on out-of-bounds index
    assert ints[-1] == 0
    assert ints[5:-2] == expected


# ---------------------------------------------------------------------------
# 3. Deterministic preference learning (SSEARCH-LEARN-STEP)
# ---------------------------------------------------------------------------


def test_learn_step_flips_preference_deterministically(machine):
    ints = _run_ints(machine, [
        "_TA-RESET",
        "64 _TA-ALLOC VALUE _LN-W1  64 _TA-ALLOC VALUE _LN-W2",
        "64 _TA-ALLOC VALUE _LN-A   64 _TA-ALLOC VALUE _LN-B",
        "256 _TA-ALLOC VALUE _LN-OUT",
        "SSEARCH-LINEAR-SIZE _TA-ALLOC VALUE _LN-P1",
        "SSEARCH-LINEAR-SIZE _TA-ALLOC VALUE _LN-P2",
        ": _LN-INIT-W  ( w -- ) DUP 64 0 FILL  -6 0xFF AND OVER C!  6 SWAP 1+ C! ;",
        "_LN-A 64 0 FILL  4 _LN-A C!  1 _LN-A 1+ C!",
        "_LN-B 64 0 FILL  1 _LN-B C!  4 _LN-B 1+ C!",
        "_LN-W1 _LN-INIT-W  _LN-W2 _LN-INIT-W",
        "_LN-W1 1 0 SSEARCH-MODE-S8 _LN-P1 SSEARCH-LINEAR-INIT .",
        "_LN-W2 1 0 SSEARCH-MODE-S8 _LN-P2 SSEARCH-LINEAR-INIT .",
        "_LN-A 1 _LN-P1 _LN-OUT SSEARCH-KERNEL-LINEAR DROP _LN-OUT 0 SSEARCH-SCORE@ .",
        "_LN-B 1 _LN-P1 _LN-OUT SSEARCH-KERNEL-LINEAR DROP _LN-OUT 0 SSEARCH-SCORE@ .",
        ": _LN-TRAIN  ( p -- steps ) 0 BEGIN _LN-A _LN-B 1 4 PICK SSEARCH-LEARN-STEP WHILE 1+ REPEAT NIP ;",
        "_LN-P1 _LN-TRAIN .",
        "_LN-P2 _LN-TRAIN .",
        ": _LN-EQ?  TRUE 64 0 DO _LN-W1 I + C@ _LN-W2 I + C@ <> IF DROP FALSE LEAVE THEN LOOP ;",
        "_LN-EQ? .",
        "_LN-A 1 _LN-P1 _LN-OUT SSEARCH-KERNEL-LINEAR DROP _LN-OUT 0 SSEARCH-SCORE@ .",
        "_LN-B 1 _LN-P1 _LN-OUT SSEARCH-KERNEL-LINEAR DROP _LN-OUT 0 SSEARCH-SCORE@ .",
        "_LN-A _LN-B 1 _LN-P1 SSEARCH-LEARN-STEP .",
        # Margin step requires s_pos - s_neg > 40 -> triggers extra update(s) until margin met
        ": _LN-TRAIN-M  ( p -- steps ) 0 BEGIN _LN-A _LN-B 1 40 5 PICK SSEARCH-LEARN-MARGIN-STEP WHILE 1+ REPEAT NIP ;",
        "_LN-P1 _LN-TRAIN-M .",
        "_LN-A 1 _LN-P1 _LN-OUT SSEARCH-KERNEL-LINEAR DROP _LN-OUT 0 SSEARCH-SCORE@ .",
        "_LN-B 1 _LN-P1 _LN-OUT SSEARCH-KERNEL-LINEAR DROP _LN-OUT 0 SSEARCH-SCORE@ .",
    ])
    assert ints[0:2] == [0, 0]
    s_a_before, s_b_before = ints[2], ints[3]
    steps1, steps2, weights_eq = ints[4], ints[5], ints[6]
    s_a_after, s_b_after, extra = ints[7], ints[8], ints[9]
    m_steps, s_a_m, s_b_m = ints[10], ints[11], ints[12]
    assert s_a_before == -18 and s_b_before == 18
    assert steps1 > 0 and steps1 == steps2
    assert weights_eq == -1
    assert s_a_after > s_b_after
    assert extra == 0
    assert m_steps > 0
    assert s_a_m - s_b_m > 40


# ---------------------------------------------------------------------------
# 4. SSEARCH-RANK determinism & tie-breaking
# ---------------------------------------------------------------------------


def test_rank_tie_breaking_and_multigroup_topk(machine):
    rng = random.Random(404)
    n = 150
    k = 12
    vals = [rng.choice([-10, -5, 0, 5, 5, 10, 10, 10, 15, 15]) for _ in range(n)]
    vals[0] = 15
    vals[149] = 15
    vals[77] = 20
    vals[3] = 20
    expected_order = sorted(range(n), key=lambda i: (-vals[i], i))[:k]
    expected_scores = [vals[i] for i in expected_order]

    lines = [
        "_TA-RESET",
        f"{n * 8} _TA-ALLOC VALUE _RK-STATES",
        "64 _TA-ALLOC VALUE _RK-W",
        "_RK-W 64 0 FILL  1 _RK-W C!",
        "SSEARCH-LINEAR-SIZE _TA-ALLOC VALUE _RK-LP",
        "SSEARCH-SCORER-SIZE _TA-ALLOC VALUE _RK-SC",
        "SSEARCH-PROBLEM-SIZE _TA-ALLOC VALUE _RK-PR",
        f"{k * 8} _TA-ALLOC VALUE _RK-OI  {k * 8} _TA-ALLOC VALUE _RK-OS",
        ": _RK-FEAT  ( state row ctx -- ) DROP SWAP 0xFF AND SWAP C! ;",
        "_RK-W 1 0 SSEARCH-MODE-S8 _RK-LP SSEARCH-LINEAR-INIT .",
        "' SSEARCH-KERNEL-LINEAR _RK-LP _RK-LP SSEARCH-LINEAR-FLAGS _RK-SC SSEARCH-SCORER-FROM-XT .",
        "_RK-PR SSEARCH-PROBLEM-INIT",
        "' _RK-FEAT _RK-PR SSEARCH-PROBLEM.FEATURES!",
        "0 0 64 64 SSEARCH-WS-BYTES VALUE _RK-WS-SZ",
        "_RK-WS-SZ _TA-ALLOC VALUE _RK-WS-BUF",
        "0 VALUE _RK-WS",
        "_RK-WS-BUF _RK-WS-SZ 0 0 64 64 SSEARCH-WS-INIT . TO _RK-WS",
    ]
    state_bytes = b"".join(struct.pack("<q", v) for v in vals)
    lines += _emit_bytes_into("_RK-STATES", state_bytes)
    lines += [
        f"_RK-STATES {n} _RK-PR _RK-SC {k} _RK-OI _RK-OS _RK-WS SSEARCH-RANK . .",
        f": _RK-DUMP-I  {k} 0 DO _RK-OI I 8 * + @ . LOOP ;",
        f": _RK-DUMP-S  {k} 0 DO _RK-OS I 8 * + @ . LOOP ;",
        "_RK-DUMP-I _RK-DUMP-S",
        "_RK-STATES 150 _RK-PR _RK-SC 0 _RK-OI _RK-OS _RK-WS SSEARCH-RANK . .",
        "_RK-STATES 0   _RK-PR _RK-SC 5 _RK-OI _RK-OS _RK-WS SSEARCH-RANK . .",
    ]
    ints = _run_ints(machine, lines)
    assert ints[:5] == [0, 0, 0, 0, k]
    assert ints[5 : 5 + k] == expected_order
    assert ints[5 + k : 5 + 2 * k] == expected_scores
    assert ints[5 + 2 * k :] == [0, 0, 0, 0]


def test_rank_with_indexed_similarity_kernel(machine):
    rng = random.Random(405)
    table_n = 30
    n_cands = 80
    k = 10
    table = [bytes(rng.randrange(256) for _ in range(64)) for _ in range(table_n)]
    query = bytes(rng.randrange(256) for _ in range(64))
    cand_ids = [rng.randrange(table_n) for _ in range(n_cands)]
    scores = _ref_similar(table, query, cand_ids, signed=True)[:n_cands]
    expected_order = sorted(range(n_cands), key=lambda i: (-scores[i], i))[:k]
    expected_scores = [scores[i] for i in expected_order]

    lines = [
        "_TA-RESET  CHIPLET-SCORER-RESET",
        f"{table_n * 64} _TA-ALLOC VALUE _RI-TAB",
        "64 _TA-ALLOC VALUE _RI-Q",
        f"{n_cands * 8} _TA-ALLOC VALUE _RI-STATES",
        "SSEARCH-SIMILAR-SIZE _TA-ALLOC VALUE _RI-SP",
        "SSEARCH-SCORER-SIZE _TA-ALLOC VALUE _RI-SC",
        "SSEARCH-PROBLEM-SIZE _TA-ALLOC VALUE _RI-PR",
        f"{k * 8} _TA-ALLOC VALUE _RI-OI  {k * 8} _TA-ALLOC VALUE _RI-OS",
        "0 VALUE _RI-KID",
        ": _RI-INDEX  ( state ctx -- idx ) DROP 0 OR ;",
        "0 0 64 8 SSEARCH-WS-BYTES VALUE _RI-WS-SZ",
        "_RI-WS-SZ _TA-ALLOC VALUE _RI-WS-BUF  0 VALUE _RI-WS",
        "_RI-WS-BUF _RI-WS-SZ 0 0 64 8 SSEARCH-WS-INIT . TO _RI-WS",
    ]
    lines += _emit_bytes_into("_RI-TAB", b"".join(table))
    lines += _emit_bytes_into("_RI-Q", query)
    lines += _emit_bytes_into(
        "_RI-STATES", b"".join(struct.pack("<Q", idx) for idx in cand_ids)
    )
    lines += [
        f"_RI-TAB {table_n} 1 _RI-Q SSEARCH-MODE-S8 _RI-SP SSEARCH-SIMILAR-INIT .",
        "' SSEARCH-KERNEL-SIMILAR _RI-SP _RI-SP SSEARCH-SIMILAR-FLAGS 60 1 CHIPLET-SCORER-REGISTER . TO _RI-KID",
        "_RI-KID _RI-SP SSEARCH-SIMILAR-FLAGS _RI-SC SSEARCH-SCORER-FROM-KID .",
        "_RI-PR SSEARCH-PROBLEM-INIT",
        "' _RI-INDEX _RI-PR SSEARCH-PROBLEM.INDEX!",
        f"_RI-STATES {n_cands} _RI-PR _RI-SC {k} _RI-OI _RI-OS _RI-WS SSEARCH-RANK . .",
        f": _RI-DUMP-I  {k} 0 DO _RI-OI I 8 * + @ . LOOP ;",
        f": _RI-DUMP-S  {k} 0 DO _RI-OS I 8 * + @ . LOOP ;",
        "_RI-DUMP-I _RI-DUMP-S",
        "60 1 CHIPLET-OWNER-RELEASE .",
    ]
    ints = _run_ints(machine, lines)
    assert ints[:6] == [0, 0, 0, 0, 0, k]
    assert ints[6 : 6 + k] == expected_order
    assert ints[6 + k : 6 + 2 * k] == expected_scores
    assert ints[-1] == 0


# ---------------------------------------------------------------------------
# 5. Synthetic tree/graph tests for BEAM & BEST-FIRST
# ---------------------------------------------------------------------------


def test_synthetic_beam_and_best_first_tie_break_dedup_and_statuses(machine):
    ints = _run_ints(machine, [
        "_TA-RESET",
        "64 _TA-ALLOC VALUE _SY-W  _SY-W 64 0 FILL  1 _SY-W C!",
        "SSEARCH-LINEAR-SIZE _TA-ALLOC VALUE _SY-LP",
        "SSEARCH-SCORER-SIZE _TA-ALLOC VALUE _SY-SC",
        "SSEARCH-PROBLEM-SIZE _TA-ALLOC VALUE _SY-PR",
        "SSEARCH-BUDGET-SIZE _TA-ALLOC VALUE _SY-BG",
        "SSEARCH-RESULT-SIZE _TA-ALLOC VALUE _SY-RS",
        "64 _TA-ALLOC VALUE _SY-PATH",
        "VARIABLE _SY-CANCEL",
        ": _SY-EXP  ( st buf max ctx -- n )",
        "    DROP DROP",
        "    OVER 0 = IF 1 OVER ! 2 OVER 8 + ! 3 SWAP 16 + ! DROP 3 EXIT THEN",
        "    OVER 1 = IF 4 OVER ! 5 SWAP 8 + ! DROP 2 EXIT THEN",
        "    OVER 2 = IF 4 SWAP ! DROP 1 EXIT THEN",
        "    2DROP 0 ;",
        ": _SY-FEAT  ( st row ctx -- )",
        "    DROP SWAP",
        "    DUP 5 = IF DROP 20 SWAP C! EXIT THEN",
        "    DUP 1 >= OVER 4 <= AND IF DROP 10 SWAP C! EXIT THEN",
        "    DROP 0 SWAP C! ;",
        ": _SY-GOAL  ( st ctx -- flag ) DROP 5 = ;",
        ": _SY-KEY   ( st ctx -- key ) DROP 0 OR ;",
        ": _SY-CANC  ( ctx -- flag ) DROP _SY-CANCEL @ ;",
        "_SY-W 1 0 SSEARCH-MODE-S8 _SY-LP SSEARCH-LINEAR-INIT .",
        "' SSEARCH-KERNEL-LINEAR _SY-LP _SY-LP SSEARCH-LINEAR-FLAGS _SY-SC SSEARCH-SCORER-FROM-XT .",
        "_SY-PR SSEARCH-PROBLEM-INIT",
        "' _SY-EXP  _SY-PR SSEARCH-PROBLEM.EXPAND!",
        "' _SY-FEAT _SY-PR SSEARCH-PROBLEM.FEATURES!",
        "' _SY-GOAL _SY-PR SSEARCH-PROBLEM.GOAL!",
        "' _SY-KEY  _SY-PR SSEARCH-PROBLEM.KEY!",
        "' _SY-CANC _SY-PR SSEARCH-PROBLEM.CANCEL!",
        "64 8 64 64 SSEARCH-WS-BYTES VALUE _SY-WS-SZ",
        "_SY-WS-SZ _TA-ALLOC VALUE _SY-WS-BUF  0 VALUE _SY-WS",
        "_SY-WS-BUF _SY-WS-SZ 64 8 64 64 SSEARCH-WS-INIT . TO _SY-WS",
        "0 _SY-CANCEL !",
        "20 0 1 1 _SY-BG SSEARCH-BUDGET-INIT",
        "0 _SY-PR _SY-SC _SY-BG _SY-WS _SY-RS SSEARCH-BEST-FIRST .",
        "_SY-RS SSEARCH-RES.STATE@ . _SY-RS SSEARCH-RES.SCORE@ . _SY-RS SSEARCH-RES.DEPTH@ .",
        "_SY-RS SSEARCH-RES.NODE@ _SY-WS _SY-PATH 8 SSEARCH-EXTRACT-PATH . .",
        "_SY-PATH @ . _SY-PATH 8 + @ . _SY-PATH 16 + @ .",
        "20 4 1 1 _SY-BG SSEARCH-BUDGET-INIT",
        "0 _SY-PR _SY-SC _SY-BG _SY-WS _SY-RS SSEARCH-BEAM .",
        "_SY-RS SSEARCH-RES.STATE@ . _SY-RS SSEARCH-RES.SCORE@ . _SY-RS SSEARCH-RES.DEPTH@ .",
        "1 0 1 1 _SY-BG SSEARCH-BUDGET-INIT",
        "0 _SY-PR _SY-SC _SY-BG _SY-WS _SY-RS SSEARCH-BEST-FIRST .",
        "TRUE _SY-CANCEL !",
        "20 0 1 1 _SY-BG SSEARCH-BUDGET-INIT",
        "0 _SY-PR _SY-SC _SY-BG _SY-WS _SY-RS SSEARCH-BEST-FIRST .",
        "0 _SY-CANCEL !",
        "0 _SY-PR SSEARCH-PROBLEM.GOAL!",
        "50 0 1 1 _SY-BG SSEARCH-BUDGET-INIT",
        "0 _SY-PR _SY-SC _SY-BG _SY-WS _SY-RS SSEARCH-BEST-FIRST .",
        "_SY-RS SSEARCH-RES.GENERATED@ .",
    ])
    assert ints == [
        0, 0, 0,          # linear init, scorer init, ws init
        2,                # BEST-FIRST -> SSEARCH-S-GOAL (2)
        5, 20, 2,         # state=5, score=20, depth=2
        0, 3,             # EXTRACT-PATH: status=0, len=3
        0, 1, 5,          # path = [0, 1, 5]
        2,                # BEAM (w=1) -> SSEARCH-S-GOAL (2)
        5, 20, 2,         # state=5, score=20, depth=2
        1,                # SSEARCH-S-BUDGET (1)
        4,                # SSEARCH-S-CANCELLED (4)
        3,                # SSEARCH-S-EMPTY (3)
        6,                # 6 unique nodes generated (duplicate 4 deduplicated!)
    ]


# ---------------------------------------------------------------------------
# 6. End-to-end 3x3 sliding-tile 8-puzzle solver (BEST-FIRST & BEAM)
# ---------------------------------------------------------------------------


def _pack_board(board: tuple[int, ...]) -> int:
    val = 0
    for pos, tile in enumerate(board):
        val |= (tile & 0xF) << (4 * pos)
    return val


def _unpack_board(state: int) -> tuple[int, ...]:
    return tuple((state >> (4 * pos)) & 0xF for pos in range(9))


GOAL_BOARD = (1, 2, 3, 4, 5, 6, 7, 8, 0)


def _bfs_optimal_depth(start: tuple[int, ...]) -> int:
    """Exact Python BFS oracle for 8-puzzle shortest solution length."""
    if start == GOAL_BOARD:
        return 0
    seen = {start}
    q = deque([(start, 0)])
    while q:
        board, d = q.popleft()
        b = board.index(0)
        r, c = divmod(b, 3)
        for dr, dc in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            nr, nc = r + dr, c + dc
            if 0 <= nr < 3 and 0 <= nc < 3:
                nb = nr * 3 + nc
                nxt = list(board)
                nxt[b], nxt[nb] = nxt[nb], nxt[b]
                t = tuple(nxt)
                if t == GOAL_BOARD:
                    return d + 1
                if t not in seen:
                    seen.add(t)
                    q.append((t, d + 1))
    raise ValueError("unsolvable 8-puzzle")


def _verify_puzzle_path(start: tuple[int, ...], states: list[int]) -> None:
    assert len(states) >= 1
    assert _unpack_board(states[0]) == start
    assert _unpack_board(states[-1]) == GOAL_BOARD
    for a, b in zip(states, states[1:]):
        ba = _unpack_board(a)
        bb = _unpack_board(b)
        p0 = ba.index(0)
        p1 = bb.index(0)
        r0, c0 = divmod(p0, 3)
        r1, c1 = divmod(p1, 3)
        assert abs(r0 - r1) + abs(c0 - c1) == 1, f"non-adjacent blank move: {ba} -> {bb}"
        swapped = list(ba)
        swapped[p0], swapped[p1] = swapped[p1], swapped[p0]
        assert tuple(swapped) == bb, f"invalid tile transition: {ba} -> {bb}"


PUZZLE_CASES = [
    # Depth 0 (already goal)
    (1, 2, 3, 4, 5, 6, 7, 8, 0),
    # Depth 4
    (1, 2, 3, 5, 0, 6, 4, 7, 8),
    # Depth 8
    (1, 3, 0, 4, 2, 5, 7, 8, 6),
    # Depth 12 (non-trivial 8-puzzle requiring real heuristic-guided search)
    (1, 2, 3, 7, 4, 6, 0, 5, 8),
]


@pytest.mark.parametrize("board", PUZZLE_CASES)
def test_sliding_puzzle_best_first_optimal_and_deterministic(machine, board: tuple[int, ...]):
    opt_depth = _bfs_optimal_depth(board)
    packed = _pack_board(board)

    def run_once(batch_size: int) -> tuple[list[int], list[int]]:
        lines = [
            "_TA-RESET  CHIPLET-SCORER-RESET",
            "2048 8 64 64 SSEARCH-WS-BYTES VALUE _PZ-SZ",
            "_PZ-SZ _TA-ALLOC VALUE _PZ-BUF  0 VALUE _PZ-WS",
            "SSEARCH-RESULT-SIZE _TA-ALLOC VALUE _PZ-RES",
            "512 _TA-ALLOC VALUE _PZ-PATH",
            "_PZ-BUF _PZ-SZ 2048 8 64 64 SSEARCH-WS-INIT . TO _PZ-WS",
            f"{packed} 1500 {batch_size} _PZ-WS _PZ-RES PUZZLE-SOLVE-BEST-FIRST .",
            "_PZ-RES SSEARCH-RES.STATE@ .",
            "_PZ-RES SSEARCH-RES.SCORE@ .",
            "_PZ-RES SSEARCH-RES.COST@ .",
            "_PZ-RES SSEARCH-RES.DEPTH@ .",
            "_PZ-RES SSEARCH-RES.EXPANSIONS@ .",
            "_PZ-RES SSEARCH-RES.GENERATED@ .",
            "_PZ-RES SSEARCH-RES.BATCHES@ .",
            "CHIPLET-SCORER-COUNT@ .",
            "0 VALUE _PZ-PLEN",
            "_PZ-RES SSEARCH-RES.NODE@ _PZ-WS _PZ-PATH 64 SSEARCH-EXTRACT-PATH . DUP TO _PZ-PLEN .",
            ": _PZ-DUMP  _PZ-PLEN 0 DO _PZ-PATH I 8 * + @ . LOOP ;",
            "_PZ-DUMP",
        ]
        ints = _run_ints(machine, lines)
        return ints[:12], ints[12:]

    meta1, path1 = run_once(batch_size=1)
    meta2, path2 = run_once(batch_size=1)

    # Exact cross-run determinism
    assert meta1 == meta2
    assert path1 == path2

    ws_st, status, best_state, score, cost, depth, exps, gen, batches, sc_cnt, p_st, plen = meta1
    assert ws_st == 0
    assert status == 2  # SSEARCH-S-GOAL
    assert best_state == _pack_board(GOAL_BOARD)
    assert score == 0
    assert cost == opt_depth
    assert depth == opt_depth
    assert sc_cnt == 0  # scorer cleanly unregistered
    assert p_st == 0
    assert plen == opt_depth + 1
    assert len(path1) == plen
    _verify_puzzle_path(board, path1)

    # Also verify batched Best-First (batch_size=4) finds a valid solution cleanly
    meta_b4, path_b4 = run_once(batch_size=4)
    assert meta_b4[1] == 2  # SSEARCH-S-GOAL
    assert meta_b4[2] == _pack_board(GOAL_BOARD)
    assert meta_b4[9] == 0  # scorer unregistered
    _verify_puzzle_path(board, path_b4)


def test_sliding_puzzle_beam_solves_and_is_deterministic(machine):
    board = (1, 3, 0, 4, 2, 5, 7, 8, 6)
    packed = _pack_board(board)

    def run_beam() -> tuple[list[int], list[int]]:
        lines = [
            "_TA-RESET  CHIPLET-SCORER-RESET",
            "2048 8 64 64 SSEARCH-WS-BYTES VALUE _PB-SZ",
            "_PB-SZ _TA-ALLOC VALUE _PB-BUF  0 VALUE _PB-WS",
            "SSEARCH-RESULT-SIZE _TA-ALLOC VALUE _PB-RES",
            "512 _TA-ALLOC VALUE _PB-PATH",
            "_PB-BUF _PB-SZ 2048 8 64 64 SSEARCH-WS-INIT . TO _PB-WS",
            f"{packed} 16 16 1500 _PB-WS _PB-RES PUZZLE-SOLVE-BEAM .",
            "_PB-RES SSEARCH-RES.STATE@ .",
            "_PB-RES SSEARCH-RES.SCORE@ .",
            "_PB-RES SSEARCH-RES.DEPTH@ .",
            "_PB-RES SSEARCH-RES.EXPANSIONS@ .",
            "_PB-RES SSEARCH-RES.GENERATED@ .",
            "CHIPLET-SCORER-COUNT@ .",
            "0 VALUE _PB-PLEN",
            "_PB-RES SSEARCH-RES.NODE@ _PB-WS _PB-PATH 64 SSEARCH-EXTRACT-PATH . DUP TO _PB-PLEN .",
            ": _PB-DUMP  _PB-PLEN 0 DO _PB-PATH I 8 * + @ . LOOP ;",
            "_PB-DUMP",
        ]
        ints = _run_ints(machine, lines)
        return ints[:10], ints[10:]

    m1, p1 = run_beam()
    m2, p2 = run_beam()
    assert m1 == m2
    assert p1 == p2
    assert m1[0] == 0
    assert m1[1] == 2  # SSEARCH-S-GOAL
    assert m1[2] == _pack_board(GOAL_BOARD)
    assert m1[3] == 0  # score == 0
    assert m1[7] == 0  # scorer unregistered
    assert m1[8] == 0  # path extract OK
    assert len(p1) == m1[9]
    _verify_puzzle_path(board, p1)
