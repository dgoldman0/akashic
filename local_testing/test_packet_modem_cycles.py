# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Measure MP64 guest cycles on one emulated core with the production JIT."""

import json
import os
from pathlib import Path
import re

from forth_snapshot import ForthSnapshot, printed_output


from packet_modem_profile import ROOTS, WORK, profile_setup


def test_instruction_cycle_cost_of_audio_blocks():
    sample_count = 48
    image = ForthSnapshot(ROOTS, prelude=profile_setup(), build_steps=250_000_000)
    measurements = {}
    for name, prepare, word in WORK:
        # Restore identical initial memory for each measurement. Dispatch and
        # checking the result inside the word are included in the interval.
        lines = [*prepare, f': t-measure PERF-CYCLES {word} PERF-CYCLES SWAP - ." cycle-count " . CR ;',
                 "t-measure"]
        output = printed_output(name, lines, image.run(lines, max_steps=5_000_000))
        match = re.search(r"cycle-count\s+(\d+)", output)
        assert match, output
        cycles = int(match[1])
        assert cycles > sample_count
        measurements[name] = dict(samples=sample_count, cycles=cycles, per_sample=cycles/sample_count)
    directory = os.environ.get("AKASHIC_RADIO_REPORT_DIR")
    if directory:
        Path(directory, "mp64-cycles.json").write_text(json.dumps(measurements, indent=2)+"\n")
