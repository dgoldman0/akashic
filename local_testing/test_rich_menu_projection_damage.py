# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Execute production claim-rectangle capture and ACK-based projection damage words."""

import re
import struct

import pytest

from test_rich_terminal_control_map import _definitions, MegaForthRuntime, ROOT


PRODUCER = ROOT / "akashic/tui/rich-terminal/hybrid-screen-producer.f"
MASK64 = (1 << 64) - 1


class DamageHarness:
    def __init__(self, backend, source=None, extra_words=()):
        self.runtime = MegaForthRuntime(execution_backend=backend)
        self.definitions = _definitions(PRODUCER.read_text() if source is None else source)
        ledger = (ROOT / "akashic/tui/rich-terminal/uidl-claim-ledger.f").read_text()
        for match in re.finditer(r"(?ms)^: (\S+)(?=\s).*?;\s*$", ledger):
            self.definitions[match[1]] = match[0]
        for match in re.finditer(r"(?m)^\s*(\d+)\s+CONSTANT\s+(\S+)", ledger):
            self.definitions[match[2]] = match[0]
        for relative in ("uidl-hybrid-adapter.f", "residual-glyph-planner.f"):
            text = (ROOT / "akashic/tui/rich-terminal" / relative).read_text()
            for match in re.finditer(r"(?ms)^: (\S+)(?=\s).*?;\s*$", text):
                self.definitions[match[1]] = match[0]
            for match in re.finditer(r"(?m)^\s*(\d+)\s+CONSTANT\s+(\S+)", text):
                self.definitions[match[2]] = match[0]
        chunks, seen = [], set()

        def include(name):
            if name in seen:
                return
            seen.add(name)
            declaration = self.definitions[name]
            code = re.sub(r"\\[^\n]*", "", declaration)
            code = re.sub(r"\([^)]*\)", "", code)
            for token in code.split():
                if token != name and token in self.definitions:
                    include(token)
            chunks.append(declaration)

        for name in ("_RTHP-RD-MARK-CELL-DAMAGE?",
                     "_RTHP-RD-MARK-PROJECTION-DAMAGE?",
                     "_RTHP-RD-MARK-CURRENT-CLAIMS?", "_RTHP-PK-LAYOUT?",
                     "_RTHP-PACKED-BANK?", "_RTHP-U-CLONE?",
                     "_RTHP-RD-SCAN-ACTIVE-ROW?", "_RTHP-RD-COPY-ACTIVE-ROW?",
                     *extra_words):
            include(name)
        self.runtime.evaluate("\n".join(chunks).encode(), step_budget=3_000_000)
        self.serial = 0

    def allocate(self, data):
        self.serial += 1
        word = self.runtime.define_created(f"DAMAGE-{self.serial}", initial_body=bytes(len(data) + 7))
        address = (word.body_address + 7) & -8
        self.runtime.memory.write_bytes(address, data)
        return address

    def variable(self, name, value):
        word = self.runtime.dictionary.find(name.encode())
        self.runtime.memory.write64(word.body_address, value)

    def offset(self, name):
        match = re.search(r"\([^)]*\)\s*(?:(\d+)\s+\+)?\s*;", self.definitions[name])
        assert match, name
        return int(match[1] or 0)

    def field(self, base, name, value):
        self.runtime.memory.write64(base + self.offset(name), value)

    def constant(self, name):
        return int(self.definitions[name].split()[0], 0)

    def value(self, name):
        return self.runtime.memory.read64(self.runtime.dictionary.find(name.encode()).body_address)

    def results(self, name, *inputs):
        assert self.runtime.main_context.data.depth() == 0
        for value in inputs:
            self.runtime.main_context.data.push(value)
        self.runtime.execute(name, step_budget=3_000_000)
        result = self.runtime.main_context.data.snapshot()
        while self.runtime.main_context.data.depth():
            self.runtime.main_context.data.pop()
        assert self.runtime.main_context.returns.snapshot() == ()
        return result

    def call(self, name, *inputs):
        result = self.results(name, *inputs)
        assert len(result) == 1
        return result[0] == MASK64

    def claims(self, ranges):
        return self.allocate(b"".join(struct.pack("<10Q", 1, 1, 1, i, 0, 0,
                                                   lo & MASK64, 0, hi & MASK64, 4)
                                      for i, (lo, hi) in enumerate(ranges)))


@pytest.fixture(params=("python", "native"))
def harness(request):
    return DamageHarness(request.param)


def test_closed_menu_and_residue_only_changes_survive_clean_cell_damage(harness):
    """A menu the frame on screen showed and the current claims lack plans
    its rows again, though CELL is clean.  A row whose residue alone changed
    where no menu's claim lies keeps its runs, since the runs read the
    residue only under the menus' claims."""
    memory = harness.runtime.memory
    rows = 8
    producer = harness.allocate(bytes(harness.constant("RTHP-SIZE")))
    adapter = (ROOT / "akashic/tui/rich-terminal/uidl-hybrid-adapter.f").read_text()
    match = re.search(r"(?m)^(\d+) CONSTANT RUHA-DOCUMENT-SIZE", adapter)
    assert match
    directory_size = int(match[1])
    header = harness.constant("_RTHP-TARGET-BANK-HEADER-SIZE")
    # No controls or glyphs: the claims follow the one directory slot, and
    # the one there is a menu's.
    bank = harness.allocate(bytes(header + directory_size)
                            + struct.pack("<10Q", 0, 0, 0, 0, 0, 0, 1, 0, 3, 4))
    harness.field(bank, "_RTHP-TB.DOCUMENT-COUNT", 1)
    harness.field(bank, "_RTHP-TB.CLAIMS", 1)
    harness.field(bank, "_RTHP-TB.MENU-CLAIMS", 1)
    damage = harness.allocate(bytes(rows))
    cell_damage = harness.allocate(bytes(rows))
    residue_damage = harness.allocate(bytes((0, 0, 0, 0, 0, 1, 0, 0)))
    harness.field(producer, "_RTHP.ARENA-A", bank)
    harness.field(producer, "_RTHP.ARENA-U", header + directory_size + 80)
    harness.field(producer, "_RTHP.ROW-DAMAGE-A", damage)
    for name, value in (("_RTHP-RD-P", producer), ("_RTHP-RD-BANK", bank),
                        ("_RTHP-RD-ROWS", rows), ("_RTHP-RD-COLS", 4),
                        ("_RTHP-RD-CELL-DAMAGE-A", cell_damage),
                        ("_RTHP-RD-CELL-DAMAGE-U", rows),
                        ("_RTHP-RD-PROJECTION-DAMAGE-A", residue_damage),
                        ("_RTHP-RD-PROJECTION-DAMAGE-U", rows)):
        harness.variable(name, value)
    for name in ("_RTHP-RD-MARK-CELL-DAMAGE?", "_RTHP-RD-MARK-PROJECTION-DAMAGE?",
                 "_RTHP-RD-MARK-CURRENT-CLAIMS?"):
        assert harness.call(name)
    assert memory.read_bytes(damage, rows) == bytes((0, 255, 255, 0, 0, 0, 0, 0))



def test_cell_damage_under_claims_alone_plans_no_row(harness):
    """A row the CELL paint changed is planned again only where a cell no
    claim covers changed, since the runs read nothing under a claim."""
    memory = harness.runtime.memory
    rows, cols = 4, 8
    producer = harness.allocate(bytes(harness.constant("RTHP-SIZE")))
    # One claim, over row 1 from column 2 up to column 6.
    claim = struct.pack("<10Q", 1, 1, 1, 0, 0, 0, 1, 2, 2, 6)
    arena = harness.allocate(claim)
    for name, value in (("_RTHP.ARENA-A", arena), ("_RTHP.ARENA-U", len(claim)),
                        ("_RTHP.CLAIMS-A", arena), ("_RTHP.CLAIMS-U", len(claim)),
                        ("_RTHP.CLAIMS-USED", len(claim))):
        harness.field(producer, name, value)
    front = b"".join(struct.pack("<Q", 0x20 + i) for i in range(rows * cols))
    back = bytearray(front)

    def write(row, col, value):
        back[(row * cols + col) * 8:(row * cols + col + 1) * 8] = struct.pack("<Q", value)

    write(1, 3, 0x41)
    write(1, 4, 0x42)  # under the claim
    write(2, 0, 0x43)  # under none; row 3 is written with what it held
    front_a, back_a = harness.allocate(front), harness.allocate(bytes(back))
    damage = harness.allocate(bytes(rows))
    harness.field(producer, "_RTHP.ROW-DAMAGE-A", damage)
    for name, value in (("_RTHP-RD-P", producer), ("_RTHP-RD-ROWS", rows),
                        ("_RTHP-RD-COLS", cols), ("_RTHP-RD-FRONT", front_a),
                        ("_RTHP-RD-BACK", back_a),
                        ("_RTHP-RD-CELL-DAMAGE-A", harness.allocate(bytes((0, 255, 255, 255)))),
                        ("_RTHP-RD-CELL-DAMAGE-U", rows)):
        harness.variable(name, value)
    assert harness.call("_RTHP-RD-MARK-CELL-DAMAGE?")
    assert memory.read_bytes(damage, rows) == bytes((0, 0, 255, 0))
    # A change beside the claim, on its row, is one the runs read.
    memory.write64(back_a + (1 * cols + 7) * 8, 0x44)
    assert harness.call("_RTHP-RD-MARK-CELL-DAMAGE?")
    assert memory.read_bytes(damage, rows) == bytes((0, 255, 255, 0))
    # Changes under two claims of one row, and none between them, are swept
    # span by span and leave the row clean.
    memory.write64(back_a + (1 * cols + 7) * 8, 0x20 + 1 * cols + 7)
    two = (struct.pack("<10Q", 1, 1, 1, 0, 0, 0, 1, 2, 2, 4)
           + struct.pack("<10Q", 1, 1, 1, 1, 0, 0, 1, 5, 2, 7))
    arena = harness.allocate(two)
    for name, value in (("_RTHP.ARENA-A", arena), ("_RTHP.ARENA-U", len(two)),
                        ("_RTHP.CLAIMS-A", arena), ("_RTHP.CLAIMS-U", len(two)),
                        ("_RTHP.CLAIMS-USED", len(two))):
        harness.field(producer, name, value)
    memory.write64(back_a + (1 * cols + 4) * 8, 0x20 + 1 * cols + 4)
    memory.write64(back_a + (1 * cols + 6) * 8, 0x45)
    assert harness.call("_RTHP-RD-MARK-CELL-DAMAGE?")
    assert memory.read_bytes(damage, rows) == bytes((0, 0, 255, 0))


def test_residue_damage_counts_only_under_a_menu_claim(harness):
    """The runs read the preserved residue only under the menus' claims: a
    row whose residue changed is planned again where a menu's claim covers
    it, and not elsewhere."""
    memory = harness.runtime.memory
    rows = 6
    producer = harness.allocate(bytes(harness.constant("RTHP-SIZE")))
    # A menu's claim over rows 1 and 2, then another claim over row 4.
    claims = (struct.pack("<10Q", 1, 1, 1, 0, 0, 0, 1, 0, 3, 8)
              + struct.pack("<10Q", 1, 1, 1, 1, 0, 0, 4, 0, 5, 8))
    arena = harness.allocate(claims)
    for name, value in (("_RTHP.ARENA-A", arena), ("_RTHP.ARENA-U", len(claims)),
                        ("_RTHP.CLAIMS-A", arena), ("_RTHP.CLAIMS-U", len(claims)),
                        ("_RTHP.CLAIMS-USED", len(claims)), ("_RTHP.MENU-CLAIMS", 1)):
        harness.field(producer, name, value)
    damage = harness.allocate(bytes(rows))
    harness.field(producer, "_RTHP.ROW-DAMAGE-A", damage)
    for name, value in (("_RTHP-RD-P", producer), ("_RTHP-RD-ROWS", rows),
                        ("_RTHP-RD-COLS", 8),
                        ("_RTHP-RD-PROJECTION-DAMAGE-A",
                         harness.allocate(bytes((0, 0, 1, 0, 1, 1)))),
                        ("_RTHP-RD-PROJECTION-DAMAGE-U", rows)):
        harness.variable(name, value)
    assert harness.call("_RTHP-RD-MARK-PROJECTION-DAMAGE?")
    assert memory.read_bytes(damage, rows) == bytes((0, 0, 255, 0, 0, 0))
    # More menus than claims cannot be read.
    harness.field(producer, "_RTHP.MENU-CLAIMS", 3)
    assert not harness.call("_RTHP-RD-MARK-PROJECTION-DAMAGE?")

def _bounded_target_producer(harness):
    producer = harness.allocate(bytes(harness.constant("RTHP-SIZE")))
    for name, value in (("_RTHP.MAX-COLS", 3), ("_RTHP.MAX-ROWS", 9),
                        ("_RTHP.MAX-DOCUMENTS", 2), ("_RTHP.MAX-CONTROLS", 2),
                        ("_RTHP.MAX-RECORDS", 2), ("_RTHP.MAX-TEXT", 13),
                        ("_RTHP.SOURCE-TEXT-U", 13)):
        harness.field(producer, name, value)
    bank_bytes, valid = harness.results("_RTHP-TARGET-BANK-BYTES?", producer)
    assert valid == MASK64
    return producer, bank_bytes


def test_full_packed_target_fills_its_exact_capacity(harness):
    memory = harness.runtime.memory
    producer, bank_bytes = _bounded_target_producer(harness)
    header = harness.constant("_RTHP-TARGET-BANK-HEADER-SIZE")
    entry = harness.constant("_RTHP-TARGET-ENTRY-SIZE")
    expected = (header + 2 * entry + 2 * harness.constant("RTE-CONTROL-SIZE")
                + 2 * harness.constant("RUCP-CORRELATION-SIZE") + 16
                + 27 * harness.constant("RTE-GLYPH-RUN-PLAN-ITEM-SIZE")
                + 27 * harness.constant("RGRP-TEXT-REF-SIZE") + 112
                + 2 * harness.constant("RUHA-DOCUMENT-SIZE")
                + 2 * harness.constant("RUCL-CLAIM-SIZE"))
    assert bank_bytes == expected
    storage = harness.allocate(b"LEFTGUAR" + bytes(bank_bytes) + b"RIGHTGUA")
    bank = storage + 8
    harness.field(producer, "_RTHP.ARENA-A", bank)
    harness.field(producer, "_RTHP.ARENA-U", bank_bytes)
    for name, value in (("_RTHP-TB.COLS", 3), ("_RTHP-TB.ROWS", 9),
                        ("_RTHP-TB.COUNT", 2), ("_RTHP-TB.CONTROL-COUNT", 2),
                        ("_RTHP-TB.MENU-CONTROL-COUNT", 2),
                        ("_RTHP-TB.DOCUMENT-COUNT", 2),
                        ("_RTHP-TB.CLAIMS", 2),
                        ("_RTHP-TB.MENU-CLAIMS", 1),
                        ("_RTHP-TB.GLYPH-SLOT-COUNT", 27),
                        ("_RTHP-TB.SOURCE-TEXT-USED", 13),
                        ("_RTHP-TB.MENU-TEXT-USED", 13),
                        ("_RTHP-TB.GLYPH-TEXT-USED", 108)):
        harness.field(bank, name, value)
    harness.variable("_RTHP-PK-P", producer)
    harness.variable("_RTHP-PK-BANK", bank)
    assert harness.call("_RTHP-PK-LAYOUT?")
    assert harness.value("_RTHP-PK-CLAIMS-A") == bank + bank_bytes - 160
    assert harness.value("_RTHP-PK-CLAIMS-U") == 160
    assert harness.value("_RTHP-PK-CURSOR") == bank + bank_bytes
    packed_bytes = harness.value("_RTHP-PK-TOTAL")
    assert packed_bytes == bank_bytes - header - 2 * entry
    harness.field(bank, "_RTHP-TB.VALID", harness.constant("_RTHP-TARGET-VALID-MAGIC"))
    harness.field(bank, "_RTHP-TB.PACKED-BYTES", packed_bytes)
    assert harness.call("_RTHP-PACKED-BANK?", bank, producer)

    # A packed size the layout does not give cannot be admitted, nor more
    # menus than claims, nor an otherwise full target whose caller arena
    # is one byte short.
    harness.field(bank, "_RTHP-TB.PACKED-BYTES", packed_bytes - 16)
    assert not harness.call("_RTHP-PACKED-BANK?", bank, producer)
    harness.field(bank, "_RTHP-TB.PACKED-BYTES", packed_bytes)
    harness.field(bank, "_RTHP-TB.MENU-CLAIMS", 3)
    assert not harness.call("_RTHP-PACKED-BANK?", bank, producer)
    harness.field(bank, "_RTHP-TB.MENU-CLAIMS", 1)
    harness.field(producer, "_RTHP.ARENA-U", bank_bytes - 1)
    assert not harness.call("_RTHP-PACKED-BANK?", bank, producer)
    assert memory.read_bytes(storage, 8) == b"LEFTGUAR"
    assert memory.read_bytes(bank + bank_bytes, 8) == b"RIGHTGUA"


def test_unchanged_clone_preserves_claims_and_their_packed_extent(harness):
    memory = harness.runtime.memory
    producer, bank_bytes = _bounded_target_producer(harness)
    header = harness.constant("_RTHP-TARGET-BANK-HEADER-SIZE")
    directory = harness.constant("RUHA-DOCUMENT-SIZE")
    packed_bytes = directory + 2 * 80  # A menu's claim, then another.
    copy_bytes = header + packed_bytes
    storage = harness.allocate(b"LEFTGUAR" + bytes(bank_bytes)
                               + b"MIDGUARD" + b"?" * bank_bytes + b"RIGHTGUA")
    active, pending = storage + 8, storage + 16 + bank_bytes
    arena_bytes = 2 * bank_bytes + 8
    for name, value in (("_RTHP.ARENA-A", active), ("_RTHP.ARENA-U", arena_bytes),
                        ("_RTHP.TARGET0-A", active), ("_RTHP.TARGET1-A", pending),
                        ("_RTHP.TARGET-ACTIVE", active)):
        harness.field(producer, name, value)
    for name, value in (("_RTHP-TB.COLS", 3), ("_RTHP-TB.ROWS", 9),
                        ("_RTHP-TB.DOCUMENT-COUNT", 1),
                        ("_RTHP-TB.CLAIMS", 2),
                        ("_RTHP-TB.MENU-CLAIMS", 1),
                        ("_RTHP-TB.PACKED-BYTES", packed_bytes),
                        ("_RTHP-TB.VALID", harness.constant("_RTHP-TARGET-VALID-MAGIC")),
                        ("_RTHP-TB.DRAW", 7), ("_RTHP-TB.SOURCE-GEN", 9),
                        ("_RTHP-TB.CONTENT-EPOCH", 11)):
        harness.field(active, name, value)
    memory.write_bytes(active + header, b"D" * directory)
    rects = (struct.pack("<10Q", 1, 9, 1, 0, 0, 0, 0, 0, 1, 3)
             + struct.pack("<10Q", 1, 9, 1, 1, 0, 0, 2, 1, 5, 2))
    memory.write_bytes(active + header + directory, rects)
    assert harness.call("_RTHP-PACKED-BANK?", active, producer)
    original = memory.read_bytes(active, bank_bytes)
    for name, value in (("_RTHP-U-P", producer), ("_RTHP-U-ACTIVE", active),
                        ("_RTHP-U-DRAW", 8), ("_RTHP-U-SOURCE-GEN", 10),
                        ("_RTHP-U-CONTENT-EPOCH", 12)):
        harness.variable(name, value)
    assert harness.call("_RTHP-U-CLONE?")
    expected = bytearray(original[:copy_bytes])
    for name, value in (("_RTHP-TB.VALID", 0), ("_RTHP-TB.DRAW", 8),
                        ("_RTHP-TB.SOURCE-GEN", 10), ("_RTHP-TB.CONTENT-EPOCH", 12)):
        struct.pack_into("<Q", expected, harness.offset(name), value)
    assert memory.read_bytes(pending, copy_bytes) == expected
    assert memory.read_bytes(pending + header + directory, 160) == rects
    assert memory.read_bytes(pending + copy_bytes, bank_bytes - copy_bytes) == b"?" * (bank_bytes - copy_bytes)
    assert memory.read_bytes(active, bank_bytes) == original
    assert memory.read_bytes(storage, 8) == b"LEFTGUAR"
    assert memory.read_bytes(active + bank_bytes, 8) == b"MIDGUARD"
    assert memory.read_bytes(pending + bank_bytes, 8) == b"RIGHTGUA"

    before = memory.read_bytes(pending, bank_bytes)
    harness.field(producer, "_RTHP.ARENA-U", arena_bytes - 1)
    assert not harness.call("_RTHP-U-CLONE?")
    assert memory.read_bytes(pending, bank_bytes) == before


def _residual_row(h, spans, *, same=True, dirty=0):
    """An ACK row with holes occupied by ordinary semantic widgets."""
    producer = h.allocate(bytes(h.constant("RTHP-SIZE")))
    bank = h.allocate(bytes(h.constant("_RTHP-TARGET-BANK-HEADER-SIZE")))
    item_size = h.constant("RTE-GLYPH-RUN-PLAN-ITEM-SIZE")
    items = h.allocate(bytes(item_size * len(spans)))
    refs = h.allocate(bytes(16 * len(spans)))
    text = b"".join(bytes((65 + i,)) * width for i, (_col, width) in enumerate(spans))
    text_a = h.allocate(text)
    cursor = 0
    for i, (col, width) in enumerate(spans):
        item = items + i * item_size
        for name, value in (("ROW", 0), ("COL", col), ("HEIGHT", 1), ("WIDTH", width),
                            ("VISIBLE", MASK64), ("TEXT-CAPACITY", width)):
            h.field(item, "_RTE-LPI." + name, value)
        h.runtime.memory.write_bytes(refs + i * 16, struct.pack("<QQ", cursor, width))
        cursor += width
    damage = h.allocate(b"LEFTGUAR" + bytes((dirty,)) + b"RIGHTGUA") + 8
    h.field(producer, "_RTHP.ROW-DAMAGE-A", damage)
    h.field(bank, "_RTHP-TB.GLYPH-SLOT-COUNT", len(spans))
    h.field(bank, "_RTHP-TB.GLYPH-TEXT-USED", len(text))
    for name, value in (("_RTHP-RD-P", producer), ("_RTHP-RD-BANK", bank),
                        ("_RTHP-RD-ACTIVE-ITEMS", items), ("_RTHP-RD-ACTIVE-REFS", refs),
                        ("_RTHP-RD-ACTIVE-TEXT", text_a), ("_RTHP-RD-COLS", 12),
                        ("_RTHP-RD-ROWS", 1), ("_RTHP-RD-ROW", 0),
                        ("_RTHP-RD-ACTIVE-I", 0),
                        ("_RTHP-RD-PROJECTION-SAME", MASK64 if same else 0)):
        h.variable(name, value)
    return producer, bank, damage, items, refs, text_a, text


@pytest.mark.parametrize("spans", (((2, 10),), ((0, 2), (8, 4)), ((0, 8),), ()))
@pytest.mark.parametrize("same", (False, True))
def test_acknowledged_claim_gaps_are_reused_with_their_row(harness, spans, same):
    """A row's gaps stay with it: rectangles that came or went mark their
    own rows before any row is scanned, whatever else changed."""
    h = harness
    _producer, _bank, damage, *_ = _residual_row(h, spans, same=same)
    assert h.call("_RTHP-RD-SCAN-ACTIVE-ROW?")
    assert h.runtime.memory.read_bytes(damage, 1) == bytes((0,))
    assert h.value("_RTHP-RD-ROW-FIRST") == 0
    assert h.value("_RTHP-RD-ROW-LIMIT") == len(spans)
    assert h.runtime.memory.read_bytes(damage - 8, 8) == b"LEFTGUAR"
    assert h.runtime.memory.read_bytes(damage + 1, 8) == b"RIGHTGUA"


@pytest.mark.parametrize("dirty", (1, 255))
def test_identical_coverage_keeps_cell_and_residue_damage(harness, dirty):
    h = harness
    _producer, _bank, damage, *_ = _residual_row(h, ((0, 2), (8, 4)), dirty=dirty)
    assert h.call("_RTHP-RD-SCAN-ACTIVE-ROW?")
    assert h.runtime.memory.read_bytes(damage, 1) == bytes((dirty,))


@pytest.mark.parametrize("field,value", (("ROW", MASK64), ("COL", MASK64),
                                        ("HEIGHT", 2), ("WIDTH", 0), ("WIDTH", 13)))
def test_identical_coverage_still_rejects_invalid_ack_geometry(harness, field, value):
    h = harness
    _producer, _bank, _damage, items, *_ = _residual_row(h, ((2, 5),))
    h.field(items, "_RTE-LPI." + field, value)
    assert not h.call("_RTHP-RD-SCAN-ACTIVE-ROW?")


def test_identical_coverage_rejects_overlapping_residual_runs(harness):
    h = harness
    _residual_row(h, ((0, 5), (4, 3)))
    assert not h.call("_RTHP-RD-SCAN-ACTIVE-ROW?")


def test_clean_gapped_row_copies_exact_payload_and_rebases_references(harness):
    h = harness
    producer, bank, damage, items, refs, text_a, text = _residual_row(h, ((0, 2), (8, 4)))
    item_size = h.constant("RTE-GLYPH-RUN-PLAN-ITEM-SIZE")
    outputs = []
    for name, size in (("ITEMS", 2 * item_size), ("REFS", 32), ("TEXT", len(text))):
        pointer = h.allocate(b"LEFTGUAR" + bytes(size) + b"RIGHTGUA") + 8
        h.field(producer, "_RTHP.GLYPH-" + name + "-A", pointer)
        h.field(producer, "_RTHP.GLYPH-" + name + "-U", size)
        outputs.append((pointer, size))
    for name, value in (("_RTHP-W-GLYPH-FIRST", 10), ("_RTHP-RD-ITEM-CAP", 2),
                        ("_RTHP-RD-REF-CAP", 2), ("_RTHP-RD-OUT-COUNT", 0),
                        ("_RTHP-RD-OUT-TEXT", 0)):
        h.variable(name, value)
    before = h.runtime.memory.read_bytes(items, 2 * item_size)
    assert h.call("_RTHP-RD-SCAN-ACTIVE-ROW?")
    assert h.runtime.memory.read_bytes(damage, 1) == b"\0"
    assert h.call("_RTHP-RD-COPY-ACTIVE-ROW?")
    expected = bytearray(before)
    for i in range(2):
        struct.pack_into("<Q", expected, i * item_size + h.offset("_RTE-LPI.OBJECT"), 10 + i)
    assert h.runtime.memory.read_bytes(outputs[0][0], 2 * item_size) == expected
    assert h.runtime.memory.read_bytes(outputs[1][0], 32) == struct.pack("<4Q", 0, 2, 2, 4)
    assert h.runtime.memory.read_bytes(outputs[2][0], len(text)) == text
    assert h.runtime.memory.read_bytes(items, 2 * item_size) == before
    assert h.runtime.memory.read_bytes(text_a, len(text)) == text
    for pointer, size in outputs:
        assert h.runtime.memory.read_bytes(pointer - 8, 8) == b"LEFTGUAR"
        assert h.runtime.memory.read_bytes(pointer + size, 8) == b"RIGHTGUA"


def _rect_claims(h, rects):
    return h.allocate(b"".join(struct.pack("<10Q", 1, 1, 1, i, 0, 0, row0, col0, row1, col1)
                               for i, (row0, col0, row1, col1) in enumerate(rects)))


def _claim_damage(h, menus, current, acked_menus, acked, rows=8, cols=12):
    """Mark the rows the current claims, menus first, damage against the
    acknowledged rectangles, menus' first."""
    memory = h.runtime.memory
    claims = list(menus) + list(current)
    claims_a = _rect_claims(h, claims)
    claim_bytes = 80 * len(claims)
    producer = h.allocate(bytes(h.constant("RTHP-SIZE")))
    damage = h.allocate(b"LEFTGUAR" + bytes(rows) + b"RIGHTGUA") + 8
    for name, value in (("_RTHP.CLAIMS-A", claims_a), ("_RTHP.CLAIMS-U", claim_bytes),
                        ("_RTHP.CLAIMS-USED", claim_bytes), ("_RTHP.MENU-CLAIMS", len(menus)),
                        ("_RTHP.ARENA-A", claims_a), ("_RTHP.ARENA-U", claim_bytes),
                        ("_RTHP.ROW-DAMAGE-A", damage)):
        h.field(producer, name, value)
    bank = h.allocate(bytes(h.constant("_RTHP-TARGET-BANK-HEADER-SIZE") + 4096))
    h.field(bank, "_RTHP-TB.CLAIMS", len(acked_menus) + len(acked))
    h.field(bank, "_RTHP-TB.MENU-CLAIMS", len(acked_menus))
    claims_b, = h.results("_RTHP-PACK-CLAIMS-A", bank)
    memory.write_bytes(claims_b, b"".join(struct.pack("<10Q", 1, 1, 1, i, 0, 0, *rect)
                                          for i, rect in enumerate(list(acked_menus) + list(acked))))
    for name, value in (("_RTHP-RD-P", producer), ("_RTHP-RD-BANK", bank),
                        ("_RTHP-RD-ROWS", rows), ("_RTHP-RD-COLS", cols)):
        h.variable(name, value)
    assert h.call("_RTHP-RD-MARK-CURRENT-CLAIMS?")
    assert memory.read_bytes(damage - 8, 8) == b"LEFTGUAR"
    assert memory.read_bytes(damage + rows, 8) == b"RIGHTGUA"
    return [byte != 0 for byte in memory.read_bytes(damage, rows)]


MENU = (0, 0, 1, 12)
STAYS_A, STAYS_B = (1, 0, 2, 4), (2, 5, 4, 9)
WENT, CAME = (4, 0, 5, 3), (6, 1, 7, 3)


def test_only_rows_whose_claim_rectangles_came_or_went_are_damaged(harness):
    """Rectangles both projections have, even in another order, cover the same
    cells in both, so their rows keep the acknowledged runs, a menu's as any
    other's.  Only the rows of rectangles that came or went are planned
    again."""
    damaged = _claim_damage(harness, [MENU], [STAYS_B, STAYS_A, CAME],
                            [MENU], [STAYS_A, STAYS_B, WENT])
    assert damaged == [False, False, False, False, True, False, True, False]


def test_an_identical_projection_damages_no_rows(harness):
    damaged = _claim_damage(harness, [MENU], [STAYS_A, STAYS_B],
                            [MENU], [STAYS_A, STAYS_B])
    assert damaged == [False] * 8


def test_a_menu_that_opens_closes_or_moves_damages_its_rows(harness):
    """A menu's rows are planned again when it opens, closes or moves along
    its row, and when a claim of the same bounds becomes, or stops being,
    a menu's, since a menu's claim shows the underlay."""
    dropdown = (1, 2, 4, 6)
    # A dropdown opens under the menubar.
    assert _claim_damage(harness, [MENU, dropdown], [], [MENU], []) == \
        [False, True, True, True, False, False, False, False]
    # It closes again.
    assert _claim_damage(harness, [MENU], [], [MENU, dropdown], []) == \
        [False, True, True, True, False, False, False, False]
    # The menubar moves along its row.
    assert _claim_damage(harness, [(0, 2, 1, 12)], [], [MENU], []) == \
        [True] + [False] * 7
    # A semantic root with the menubar's bounds replaces it.
    assert _claim_damage(harness, [], [MENU], [MENU], []) == [True] + [False] * 7
