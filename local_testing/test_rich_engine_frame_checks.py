# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The calls every frame makes check the engine's state, and walk its ledgers
only with every-frame checks on (tui/check-mode.f).

The complete PT module and Akashic engine run against the real terminal
driver, as in the CELL-feed checks; no Desktop starts.
"""

import test_rich_terminal_cell_feed as cf

MASK64 = (1 << 64) - 1


def _top(harness, word, *inputs):
    return harness.call(word, *inputs)[0][-1]


def test_frame_calls_walk_the_ledgers_only_with_every_frame_checks():
    h = cf._FeedHarness(cf.SOURCE.read_bytes())
    memory = h.runtime.memory
    invalid = _top(h, "RTAPT-S-INVALID")
    switch = h.runtime.find("CHK-EVERY-FRAME").body_address
    owner = memory.read64(_top(h, "_RTAPT-E.OWNERS-A", h.engine))
    used = _top(h, "_RTAPT-O.RES-COUNT", owner)
    granted = memory.read64(_top(h, "_RTAPT-O.RESOURCES", owner))
    held = memory.read64(used)

    sound = _top(h, "RTAPT-LIMITS@", h.engine)
    assert sound != invalid
    assert _top(h, "RTAPT-VALID?", h.engine) == MASK64
    # An owner holding more resources than it was granted: a ledger that only
    # the engine writes is wrong, and nothing in the engine's state shows it.
    memory.write64(used, granted + 1)
    assert _top(h, "RTAPT-VALID?", h.engine) == 0
    # In normal mode, the switch's default, a frame's limits query checks the
    # engine's state only...
    assert _top(h, "RTAPT-LIMITS@", h.engine) == sound
    # ...and with every-frame checks on it walks the ledgers too.  Explicit
    # VALID? walks them in both modes.
    memory.write64(switch, MASK64)
    assert _top(h, "RTAPT-LIMITS@", h.engine) == invalid
    assert _top(h, "RTAPT-VALID?", h.engine) == 0
    memory.write64(switch, 0)
    # The frame's walk names the ledgers it found damaged (check-mode.f);
    # explicit VALID? is an audit of its own and names nothing.
    damage = h.runtime.find("CHK-DAMAGE-A").body_address
    length = h.runtime.find("CHK-DAMAGE-U").body_address
    count = h.runtime.find("CHK-DAMAGE-COUNT").body_address
    assert memory.read64(count) == 1
    assert memory.read_bytes(memory.read64(damage), memory.read64(length)) == (
        b"the APT-1 engine's ledgers")
    memory.write64(used, held)
    assert _top(h, "RTAPT-LIMITS@", h.engine) == sound
