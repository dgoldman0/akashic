# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Compare Akashic signed integer operations on the guest with Python integers."""

import operator
import struct

import pytest

from native_forth import NativeForth


def execute(machine, expression):
    transcript = machine.run([expression, '." depth " DEPTH . CR'], 1_000_000).decode()
    lines = [line.strip() for line in transcript.splitlines() if line.strip()]
    assert lines and lines[-1] == "depth 0", (expression, transcript)
    return [int(s) for line in lines[:-1] for s in line.split()]


@pytest.fixture(scope="module")
def guest():
    machine = NativeForth(("numeric/bigint.f",), external_size=4 << 20,
                          prelude=tuple(f"CREATE {name} 165 NBI-BYTES ALLOT" for name in ("BA", "BB", "BZ"))).shared()
    addrs = dict(zip(("BA", "BB", "BZ"), execute(machine, "BA U. BB U. BZ U. CR")))
    for address in addrs.values():
        machine.runtime.memory.write_bytes(address, bytes([0xa5]) * (166 * 8))
    return machine, addrs


def store(guest, name, value):
    machine, addrs = guest
    count = (abs(value).bit_length() + 31) // 32
    raw = struct.pack("<q", -count if value < 0 else count)
    raw += b"".join(struct.pack("<Q", abs(value) >> (i * 32) & 0xffffffff) for i in range(count))
    machine.runtime.memory.write_bytes(addrs[name], raw)


def read(guest, name):
    machine, addrs = guest
    memory = machine.runtime.memory
    addr = addrs[name]
    count, = struct.unpack("<q", memory.read_bytes(addr, 8))
    assert abs(count) <= 165
    digits = struct.unpack(f"<{abs(count)}Q", memory.read_bytes(addr + 8, abs(count) * 8))
    assert all(d <= 0xffffffff for d in digits) and (not digits or digits[-1])
    magnitude = sum(d << (32 * i) for i, d in enumerate(digits))
    return -magnitude if count < 0 else magnitude


def test_signed_arithmetic_and_comparison(guest):
    machine, _ = guest
    for x, y in [(0, 0), (1, 0), (2**32 - 1, 1), (2**96 + 1, 2**96 - 1),
                 (2**64 + 3, 2**65 - 1), (2**5000 + 2**64 - 1, 2**97 + 33)]:
        for a, b in ((x, y), (-x, y), (x, -y), (-x, -y), (y, -x)):
            store(guest, "BA", a)
            store(guest, "BB", b)
            assert execute(machine, "BA BB NBI-CMP . CR") == [(a > b) - (a < b)]
            for word, op in (("ADD", operator.add), ("SUB", operator.sub), ("MUL", operator.mul)):
                assert execute(machine, f"BA BB BZ 165 NBI-{word}? . CR") == [-1]
                assert read(guest, "BZ") == op(a, b), (word, a, b)
            assert (read(guest, "BA"), read(guest, "BB")) == (a, b)


def test_exact_fit_aliases_and_refusals(guest):
    machine, addrs = guest
    mask = 2**32 - 1
    for a, b, capacity, result in [(mask - 1, 1, 1, mask), (mask, 1, 2, mask + 1),
                                     (mask, -mask, 0, 0), (1, -mask, 1, 1 - mask)]:
        for dst in ("BA", "BB", "BZ"):
            store(guest, "BA", a)
            store(guest, "BB", b)
            assert execute(machine, f"BA BB {dst} {capacity} NBI-ADD? . CR") == [-1]
            assert read(guest, dst) == result
    store(guest, "BA", 2**64 - 1)
    assert execute(machine, "BA BA BA 3 NBI-ADD? . CR") == [-1]
    assert read(guest, "BA") == 2 * (2**64 - 1)
    store(guest, "BA", 2**64 - 1)
    store(guest, "BB", 2)
    for expression in ("BA BB BZ 2 NBI-ADD?", "BA BB BZ 2 NBI-MUL?",
                       "BA BB BA 3 NBI-MUL?", "BA BB BA CELL+ 3 NBI-SUB?",
                       "BA BA CELL+ 2 NBI-COPY?", "BA BZ 1 NBI-COPY?",
                       "2 1 BA 2 NBI-MULADD?", "32 BA 2 NBI-SHL?", "-1 BA 3 NBI-SHL?",
                       "0x100000000 0 BA 2 NBI-MULADD?", "1 -8 1 NBI-U!"):
        memory = machine.runtime.memory
        before = [memory.read_bytes(addr, 166 * 8) for addr in addrs.values()]
        assert execute(machine, expression + " . CR") == [0], expression
        assert [memory.read_bytes(addr, 166 * 8) for addr in addrs.values()] == before, expression
    assert execute(machine, "BA BZ 2 NBI-COPY? . BZ NBI-NEGATE! BZ BZ 2 NBI-COPY? . CR") == [-1, -1]
    assert read(guest, "BZ") == 1 - 2**64
    store(guest, "BA", 2**64 - 2)
    tail = memory.read_bytes(addrs["BZ"] + 24, 16)
    assert execute(machine, "1 BB 1 NBI-U! . BA BB BZ 2 NBI-ADD? . CR") == [-1, -1]
    assert read(guest, "BZ") == 2**64 - 1
    assert memory.read_bytes(addrs["BZ"] + 24, 16) == tail
    assert execute(machine, "0 NBI-BYTES . -1 NBI-BYTES . 0x1000000000000000 NBI-BYTES . CR") == [8, 0, 0]


def test_scalar_conversion_shift_and_division(guest):
    machine, _ = guest
    for x in (0, 1, 2**32 - 1, 2**32, 2**64 - 1):
        assert execute(machine, f"0x{x:x} BA 2 NBI-U! . CR") == [-1]
        assert read(guest, "BA") == x
    for a in (0, -1, 2**95 - 9, -(2**128 + 5)):
        for shift in (0, 1, 31, 32, 65, 151):
            store(guest, "BA", a)
            target = a << shift
            cap = (abs(target).bit_length() + 31) // 32
            assert execute(machine, f"{shift} BA {cap} NBI-SHL? . BA NBI-BITS . CR") == [-1, abs(target).bit_length()]
            assert read(guest, "BA") == target
            execute(machine, "BA NBI-HALVE!")
            assert read(guest, "BA") == (abs(target) // 2) * (-1 if a < 0 else 1)
        for divisor in (1, 10, 10**9, 2**31, 2**31 + 1, 2**32 - 1):
            store(guest, "BA", a)
            q, r = divmod(abs(a), divisor)
            sign = -1 if a < 0 else 1
            assert execute(machine, f"{divisor} BA NBI-DIVMOD? SWAP . . CR") == [sign * r, -1]
            assert read(guest, "BA") == q * sign
    for divisor in (0, 2**32):
        store(guest, "BA", 123)
        assert execute(machine, f"{divisor} BA NBI-DIVMOD? . . CR") == [0, 0]
        assert read(guest, "BA") == 123
    for a, k, c in [(2**64 - 1, 0, 0), (2**95 - 3, 0, 7), (2**64 - 1, 2**32 - 1, 2**32 - 1)]:
        store(guest, "BA", a)
        assert execute(machine, f"{k} {c} BA 4 NBI-MULADD? . CR") == [-1]
        assert read(guest, "BA") == a * k + c
    store(guest, "BA", -7)
    assert execute(machine, "3 2 BA 4 NBI-MULADD? . CR") == [0]
    assert read(guest, "BA") == -7
