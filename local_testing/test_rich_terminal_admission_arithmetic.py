# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Execute the hybrid admission's counts arithmetic on the production Forth.

_RTAPT-HAF-COUNTS-ARITHMETIC? adds up the operations, objects, text, copy
and wire bytes a candidate frame needs, refusing it when a sum or a
product would pass 64 bits.  A refusal must leave the flag alone on the
stack, as an acceptance does, since the app shell's loop checks that each
of its passes leaves the stack where it began.  The Python and native
semantic backends compile the unchanged word and the helpers it calls.
"""

from __future__ import annotations

import re

import pytest

from test_rich_terminal_grid_cells_admission import (  # noqa: E402
    MASK64,
    SENTINEL,
    SOURCES,
    MegaForthRuntime,
    _definitions,
)


WORD = "_RTAPT-HAF-COUNTS-ARITHMETIC?"
# The counts whose wire bytes the word multiplies out beneath a running total,
# and which no earlier 32-bit sum in the word bounds.
PRODUCTS = (
    "_RTAPT-HAF-READOUT-COUNT",
    "_RTAPT-HAF-PLOT-COUNT",
    "_RTAPT-HAF-POLYLINE-COUNT",
    "_RTAPT-HAF-METER-COUNT",
    "_RTAPT-HAF-STATUS-COUNT",
)


class CountsHarness:
    def __init__(self, backend: str):
        definitions = {}
        for source in SOURCES:
            definitions.update(_definitions(source.read_text()))
        chunks, included = [], set()

        def include(name):
            if name in included:
                return
            included.add(name)
            declaration = definitions[name]
            code = re.sub(r"\([^)]*\)", "", declaration)
            for token in code.split():
                if token != name and token in definitions:
                    include(token)
            chunks.append(declaration)

        include(WORD)
        self.variables = sorted(
            name for name in included if definitions[name].startswith("VARIABLE")
        )
        self.runtime = MegaForthRuntime(execution_backend=backend)
        self.runtime.evaluate("\n".join(chunks).encode(),
                              source_name="production-admission-counts.f",
                              step_budget=3_000_000)

    def run(self, **counts) -> tuple[int, ...]:
        """The word's results over a caller's cell, every count zero but
        COUNTS, which name variables without their _RTAPT-HAF- prefix."""

        for name in self.variables:
            word = self.runtime.find(name)
            self.runtime.memory.write64(word.body_address, 0)
        for name, value in counts.items():
            word = self.runtime.find("_RTAPT-HAF-" + name.replace("_", "-"))
            assert word is not None, name
            self.runtime.memory.write64(word.body_address, value & MASK64)
        data = self.runtime.main_context.data
        data.clear()
        data.push(SENTINEL)
        self.runtime.execute(WORD, step_budget=1_000_000)
        result = data.snapshot()
        data.clear()
        assert result[0] == SENTINEL, result
        assert self.runtime.main_context.returns.snapshot() == ()
        return result[1:]


@pytest.fixture(scope="module", params=("python", "native"))
def counts(request):
    return CountsHarness(request.param)


def test_a_frame_whose_sizes_fit_is_admitted_with_its_flag_alone(counts):
    assert counts.run(CONTROL_COUNT=3, GLYPH_COUNT=5, READOUT_COUNT=2) == (MASK64,)


@pytest.mark.parametrize("variable", PRODUCTS)
def test_a_product_past_64_bits_refuses_with_its_flag_alone(counts, variable):
    """A count whose wire bytes pass 64 bits refuses the frame, and the
    running total the product was to be added to goes with the refusal."""

    name = variable.removeprefix("_RTAPT-HAF-").replace("-", "_")
    assert counts.run(CONTROL_COUNT=1, **{name: 1 << 61}) == (0,)
