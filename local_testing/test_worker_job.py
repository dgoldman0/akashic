#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Focused full-core tests for concurrency/worker-job.f.

This test uses the supported sibling MegaPad checkout rather than the removed
``local_testing/emu`` copy.  It boots four full cores so the worker trampoline
and publication boundary are exercised, not merely parsed on core 0.  Each
case also runs on MegaPad's simulator, on four full cores and, where it uses
core 1 alone, on two, and must print the same integers there: the simulator
runs its cores in rounds, so a job moves through each state on a worker as on
the emulator's lock-step cores.
"""

from __future__ import annotations

import os
from pathlib import Path
import re
import sys
import time


PROJECT_ROOT = Path(__file__).resolve().parents[2]
AKASHIC_ROOT = Path(__file__).resolve().parents[1]
MEGAPAD_ROOT = Path(os.environ.get("MEGAPAD_ROOT", PROJECT_ROOT / "megapad"))
sys.path.insert(0, str(MEGAPAD_ROOT))

from asm import assemble  # noqa: E402
from emulator.system import MegapadSystem  # noqa: E402
from forth_snapshot import (  # noqa: E402
    failure_message,
    printed_output,
    run_file_tests,
)


BIOS_PATH = MEGAPAD_ROOT / "bios.asm"
CLASS_F = AKASHIC_ROOT / "akashic" / "runtime" / "concurrency-class.f"
UINT_RANGE_F = AKASHIC_ROOT / "akashic" / "utils" / "uint-range.f"
MEMORY_SPAN_F = AKASHIC_ROOT / "akashic" / "utils" / "memory-span.f"
WORKER_F = AKASHIC_ROOT / "akashic" / "concurrency" / "worker-job.f"


def _forth_lines(path: Path) -> list[str]:
    source: list[str] = []
    for line in path.read_text().splitlines():
        # Coalesce complete colon definitions into one REPL submission.  A
        # backslash comment must be removed first or it would comment out the
        # rest of the coalesced definition.
        stripped = line.split("\\", 1)[0].strip()
        if not stripped or stripped.startswith("\\"):
            continue
        if stripped.startswith("REQUIRE ") or stripped.startswith("PROVIDED "):
            continue
        source.append(stripped)
    # Keep every submitted line below the BIOS input-buffer limit while
    # reducing the otherwise dominant prompt/idle round trips.  Colon
    # compilation is deliberately allowed to span these packed lines.
    lines: list[str] = []
    packed = ""
    for line in source:
        candidate = f"{packed} {line}" if packed else line
        if len(candidate) <= 180:
            packed = candidate
        else:
            lines.append(packed)
            packed = line
    if packed:
        lines.append(packed)
    return lines


def _next_line(data: bytes, pos: int) -> bytes:
    newline = data.find(b"\n", pos)
    return data[pos : newline + 1] if newline >= 0 else data[pos:]


def _capture_uart(system: MegapadSystem) -> bytearray:
    output = bytearray()
    system.uart.on_tx = output.append
    return output


def _uart_text(output: bytearray) -> str:
    return "".join(
        chr(value) if 0x20 <= value < 0x7F or value in (9, 10, 13) else ""
        for value in output
    )


_CPU_FIELDS = (
    "psel", "xsel", "spsel", "dssel",
    "ds_floor", "ds_top", "rs_floor", "rs_top", "stk_status",
    "pc", "flag_z", "flag_c", "flag_n",
    "flag_v", "flag_p", "flag_g", "flag_i", "flag_s", "d_reg",
    "q_out", "t_reg", "ivt_base", "ivec_id", "trap_addr", "halted",
    "idle", "cycle_count", "_ext_modifier",
)


def _save_cpu(cpu) -> dict:
    return {name: getattr(cpu, name) for name in _CPU_FIELDS} | {
        "regs": list(cpu.regs)
    }


def _restore_cpu(cpu, state: dict) -> None:
    cpu.regs[:] = state["regs"]
    for name in _CPU_FIELDS:
        setattr(cpu, name, state[name])


_snapshot: tuple[bytes, bytes, list[dict]] | None = None


def _kdos_contract() -> list[str]:
    """The KDOS primitives the library relies on, over the BIOS's multicore
    words, for both machines."""

    return [
        "VARIABLE CURRENT-TASK 0 CURRENT-TASK !",
        "1 CONSTANT T.READY",
        "2 CONSTANT T.RUNNING",
        "3 CONSTANT T.BLOCKED",
        ": T.STATUS! ! ;",
        ": YIELD? ;",
        ": LOCK BEGIN DUP SPIN@ 0<> WHILE REPEAT DROP ;",
        ": UNLOCK SPIN! ;",
        ": CORE-RUN WAKE-CORE ;",
        ": CORE-WAIT BEGIN DUP CORE-STATUS 0<> WHILE REPEAT DROP ;",
        "NCORES 4 MIN CONSTANT N-FULL-CORES",
        ": 0>= 0< INVERT ;",
        "CREATE _HANDLERS NCORES CELLS ALLOT _HANDLERS NCORES CELLS 0 FILL",
        ": HANDLER COREID CELLS _HANDLERS + ;",
        ": CATCH SP@ >R HANDLER @ >R RP@ HANDLER ! EXECUTE R> HANDLER ! R> DROP 0 ;",
        ": THROW ?DUP IF HANDLER @ RP! R> HANDLER ! R> SWAP >R SP! DROP R> THEN ;",
        "6 CONSTANT EVT-LOCK",
    ]


def _library_lines() -> list[str]:
    return (
        _forth_lines(CLASS_F)
        + _forth_lines(UINT_RANGE_F)
        + _forth_lines(MEMORY_SPAN_F)
        + _forth_lines(WORKER_F)
    )


def run_simulated(lines: list[str], cores: int) -> str:
    """Run LINES on MegaPad's simulator with CORES full cores, the library
    loaded over the same KDOS primitives, and return what it printed."""

    from simulator.platform import Topology, create_address_space
    from simulator.runtime import MegaForthRuntime

    memory = create_address_space(
        topology=Topology(full_cores=cores), bank0_size=1024 * 1024,
    )
    runtime = MegaForthRuntime(memory=memory)
    runtime.evaluate("\n".join(_kdos_contract() + _library_lines()).encode())
    runtime.drain_uart_output()
    runtime.evaluate("\n".join(lines).encode(), step_budget=50_000_000)
    return bytes(runtime.drain_uart_output()).decode("latin-1")


def build_snapshot() -> None:
    global _snapshot
    if _snapshot is not None:
        return
    print("[*] Building four-core worker-job snapshot ...")
    started = time.monotonic()
    bios = assemble(BIOS_PATH.read_text())
    system = MegapadSystem(ram_size=1024 * 1024, num_cores=4)
    output = _capture_uart(system)
    system.load_binary(0, bios)
    system.boot()
    # The contemporary monolithic KDOS source nearly fills the 1 MiB Forth
    # dictionary by itself.  This focused test loads the exact KDOS primitives
    # the library relies on over the real BIOS multicore words; production
    # image builds separately validate the complete REQUIRE closure.
    payload = "\n".join(_kdos_contract() + _library_lines()) + "\n"
    data = payload.encode()
    pos = 0
    steps = 0
    load_budget = 220_000_000
    while steps < load_budget:
        if system.cpu.halted:
            break
        if system.cpu.idle and not system.uart.has_rx_data:
            if pos >= len(data):
                break
            chunk = _next_line(data, pos)
            system.uart.inject_input(chunk)
            pos += len(chunk)
        ran = system.run_batch(min(100_000, load_budget - steps))
        steps += max(ran, 1)
    transcript = _uart_text(output)
    if not system.cpu.idle:
        raise RuntimeError(
            "worker-job load did not return to idle:\n" + transcript[-8000:]
        )
    errors = [
        line for line in transcript.splitlines()
        if "not found" in line.lower() or "stack underflow" in line.lower()
    ]
    if errors:
        raise RuntimeError(
            "worker-job snapshot failed:\n"
            + "\n".join(errors)
            + "\n--- transcript tail ---\n"
            + transcript[-12000:]
        )
    _snapshot = bios, bytes(system.cpu.mem), [_save_cpu(cpu) for cpu in system.cores]
    print(f"[*] Snapshot ready in {time.monotonic() - started:.1f}s")


def run_forth(lines: list[str], max_steps: int = 100_000_000) -> str:
    if _snapshot is None:
        build_snapshot()
    bios, memory, core_states = _snapshot
    system = MegapadSystem(ram_size=1024 * 1024, num_cores=4)
    output = _capture_uart(system)
    # Boot once before restoring the snapshot so accelerated MMIO/UART routing
    # is initialized on this fresh system object.
    system.load_binary(0, bios)
    system.boot()
    for _ in range(5_000_000):
        if system.cpu.idle and not system.uart.has_rx_data:
            break
        system.run_batch(10_000)
    system.cpu.mem[: len(memory)] = memory
    for cpu, state in zip(system.cores, core_states):
        _restore_cpu(cpu, state)
    tx_ring = system.cpu.regs[19]
    if 0 < tx_ring < len(memory):
        system.uart._tx_ring_base = tx_ring
    output.clear()

    data = ("\n".join(lines) + "\nBYE\n").encode()
    pos = 0
    steps = 0
    while steps < max_steps:
        if system.cpu.halted:
            break
        if system.cpu.idle and not system.uart.has_rx_data:
            if pos >= len(data):
                break
            chunk = _next_line(data, pos)
            system.uart.inject_input(chunk)
            pos += len(chunk)
        ran = system.run_batch(min(100_000, max_steps - steps))
        steps += max(ran, 1)
    transcript = _uart_text(output)
    if pos < len(data):
        raise RuntimeError(
            f"worker-job test input stalled at {pos}/{len(data)} bytes; "
            f"halted={system.cpu.halted} idle={system.cpu.idle}:\n{transcript[-4000:]}"
        )
    return transcript


def check(
    name: str, forth: list[str], expected: str, *, simulated_cores=(4, 2),
) -> None:
    """Require the integers the program printed to be EXPECTED, exactly, on
    the emulator and on the simulator with each of SIMULATED_CORES.

    Each printed line that ends in KDOS's ``ok`` and holds only integers adds
    its integers, in order.  The check fails when KDOS reported a failed line.
    The simulator prints no prompt, so there every integer it printed counts.
    """
    for cores in simulated_cores:
        said = run_simulated(forth, cores)
        printed = [field for field in said.split() if re.fullmatch(r"-?\d+", field)]
        actual = " ".join(printed) + (" " if printed else "")
        assert actual == expected, (
            f"{name} on {cores} simulated cores: expected the integers "
            f"{expected!r}, printed {actual!r}\n{said[-2000:]}"
        )
    output = run_forth(forth)
    printed = printed_output(name, forth, output)
    results: list[str] = []
    for raw in printed.splitlines():
        line = raw.strip()
        if not line.endswith("ok"):
            continue
        fields = line[:-2].strip().split()
        if fields and all(re.fullmatch(r"-?\d+", field) for field in fields):
            results.extend(fields)
    actual = " ".join(results) + (" " if results else "")
    assert actual == expected, failure_message(
        name, f"expected the integers {expected!r}, printed {actual!r}", output
    )


# One job's buffers, a worker word that adds one to its input, and the
# job record, which most checks start from.
JOB_SETUP = [
    "CREATE _WJ-IN 8 ALLOT",
    "CREATE _WJ-OUT 8 ALLOT",
    "CREATE _WJ-SCRATCH 8 ALLOT",
    "CREATE _WJ WJOB-SIZE ALLOT",
    ": _WJ-WORK  ( job -- )",
    "  DUP WJOB.IN-A @ @ 1+ OVER WJOB.OUT-A @ !",
    "  8 SWAP WJOB-OUTPUT-LEN! DROP 0 ;",
    "41 _WJ-IN ! 0 _WJ-OUT ! _WJ WJOB-INIT",
]


def test_execution_classes_separate_worker_and_owner_work():
    check(
        "execution classes separate worker and owner work",
        [
            "CCLASS-PURE CCLASS-WORKER? .",
            "CCLASS-SNAPSHOT-READ CCLASS-WORKER? .",
            "CCLASS-OWNER-COMMIT CCLASS-WORKER? .",
            "CCLASS-OWNER-COMMIT CCLASS-OWNER-ONLY? .",
        ],
        "-1 -1 0 -1 ",
    )


def test_worker_publishes_output_and_terminal_state():
    check(
        "worker publishes output and terminal state",
        JOB_SETUP + [
            "' _WJ-WORK _WJ-IN 8 _WJ-OUT 8 _WJ-SCRATCH 8",
            "  CCLASS-PURE 7 99 _WJ WJOB-PREPARE .",
            "1 _WJ WJOB-SUBMIT .",
            "123 .",
            "1 CORE-WAIT",
            "_WJ WJOB-POLL . .",
            "_WJ-OUT @ . _WJ WJOB.OUT-U @ .",
            "_WJ WJOB-REAP .",
        ],
        "0 0 123 0 3 42 8 0 ",
    )


def test_two_supervised_jobs_run_on_distinct_full_cores():
    check(
        "two supervised jobs run on distinct full cores",
        JOB_SETUP + [
            "CREATE _WJ-IN2 8 ALLOT CREATE _WJ-OUT2 8 ALLOT",
            "CREATE _WJ-SCRATCH2 8 ALLOT CREATE _WJ2 WJOB-SIZE ALLOT",
            "99 _WJ-IN2 ! _WJ2 WJOB-INIT",
            "' _WJ-WORK _WJ-IN 8 _WJ-OUT 8 _WJ-SCRATCH 8",
            "  CCLASS-PURE 8 101 _WJ WJOB-PREPARE .",
            "' _WJ-WORK _WJ-IN2 8 _WJ-OUT2 8 _WJ-SCRATCH2 8",
            "  CCLASS-PURE 9 102 _WJ2 WJOB-PREPARE .",
            "1 _WJ WJOB-SUBMIT . 2 _WJ2 WJOB-SUBMIT .",
            "1 CORE-WAIT 2 CORE-WAIT",
            "_WJ WJOB-POLL . . _WJ2 WJOB-POLL . .",
            "_WJ-OUT @ . _WJ-OUT2 @ .",
            "_WJ WJOB-REAP . _WJ2 WJOB-REAP .",
        ],
        "0 0 0 0 0 3 0 3 42 100 0 0 ",
        # Core 2 is the second job's: two cores do not have it.
        simulated_cores=(4,),
    )


def test_unsupported_class_and_core_fail_closed():
    check(
        "unsupported class and core fail closed",
        JOB_SETUP + [
            "' _WJ-WORK _WJ-IN 8 _WJ-OUT 8 _WJ-SCRATCH 8",
            "  CCLASS-OWNER-COMMIT 1 2 _WJ WJOB-PREPARE .",
            "_WJ WJOB-INIT",
            "' _WJ-WORK _WJ-IN 8 _WJ-OUT 8 _WJ-SCRATCH 8",
            "  CCLASS-PURE 1 2 _WJ WJOB-PREPARE .",
            "0 _WJ WJOB-SUBMIT .",
        ],
        "1 0 4 ",
    )


def test_invalid_generations_and_overlapping_spans_fail_closed():
    check(
        "invalid generations and overlapping spans fail closed",
        JOB_SETUP + [
            "' _WJ-WORK _WJ-IN 8 _WJ-OUT 8 _WJ-SCRATCH 8",
            "  CCLASS-PURE 0 2 _WJ WJOB-PREPARE .",
            "_WJ WJOB-INIT",
            "' _WJ-WORK _WJ-IN 8 _WJ-IN 8 _WJ-SCRATCH 8",
            "  CCLASS-PURE 1 2 _WJ WJOB-PREPARE .",
            "_WJ WJOB-INIT",
            "' _WJ-WORK -8 8 _WJ-OUT 8 _WJ-SCRATCH 8",
            "  CCLASS-PURE 1 2 _WJ WJOB-PREPARE .",
        ],
        "1 1 1 ",
    )


def test_worker_nonzero_result_becomes_failed_result():
    check(
        "worker nonzero result becomes failed result",
        JOB_SETUP + [
            ": _WJ-BOOM  DROP 73 ;",
            "' _WJ-BOOM _WJ-IN 8 _WJ-OUT 8 _WJ-SCRATCH 8",
            "  CCLASS-PURE 3 4 _WJ WJOB-PREPARE .",
            "1 _WJ WJOB-SUBMIT . 1 CORE-WAIT",
            "_WJ WJOB-POLL . . _WJ WJOB-REAP .",
        ],
        "0 0 73 4 0 ",
    )


def test_worker_throw_is_contained_on_its_core():
    check(
        "worker throw is contained on its core",
        JOB_SETUP + [
            ": _WJ-THROW  DROP 74 THROW ;",
            "' _WJ-THROW _WJ-IN 8 _WJ-OUT 8 _WJ-SCRATCH 8",
            "  CCLASS-PURE 4 5 _WJ WJOB-PREPARE .",
            "1 _WJ WJOB-SUBMIT . 1 CORE-WAIT",
            "_WJ WJOB-POLL . . _WJ WJOB-REAP .",
        ],
        "0 0 74 4 0 ",
    )


def test_cancelled_prepared_job_never_dispatches():
    check(
        "cancelled prepared job never dispatches",
        JOB_SETUP + [
            "' _WJ-WORK _WJ-IN 8 _WJ-OUT 8 _WJ-SCRATCH 8",
            "  CCLASS-PURE 5 6 _WJ WJOB-PREPARE .",
            "_WJ WJOB-CANCEL . _WJ WJOB-POLL . .",
            "_WJ WJOB-REAP .",
        ],
        "0 0 0 5 0 ",
    )


def test_finished_job_wakes_the_owner_core_it_names():
    check(
        "a finished job wakes the owner core it names",
        JOB_SETUP + [
            "' _WJ-WORK _WJ-IN 8 _WJ-OUT 8 _WJ-SCRATCH 8",
            "  CCLASS-PURE 6 7 _WJ WJOB-PREPARE .",
            "0 _WJ WJOB-NOTIFY! .",
            # One input line: between lines the BIOS key wait would itself
            # sleep and consume the wake-up.  The worker publishes SUCCEEDED
            # and then raises an IPI from core 1; the owner's next sleep ends
            # at once and consumes it.
            "1 _WJ WJOB-SUBMIT . 1 CORE-WAIT IPI-STATUS . _WJ WJOB-POLL . . "
            "MS@ 1000 + IDLE-UNTIL IPI-STATUS .",
            "_WJ WJOB-REAP .",
        ],
        "0 0 0 2 0 3 0 0 ",
    )


def test_job_without_an_owner_to_wake_sends_no_ipi():
    check(
        "a job without an owner to wake sends no IPI",
        JOB_SETUP + [
            "' _WJ-WORK _WJ-IN 8 _WJ-OUT 8 _WJ-SCRATCH 8",
            "  CCLASS-PURE 7 8 _WJ WJOB-PREPARE .",
            "-1 _WJ WJOB-NOTIFY! . N-FULL-CORES _WJ WJOB-NOTIFY! .",
            "1 _WJ WJOB-SUBMIT . 1 CORE-WAIT IPI-STATUS .",
            "0 _WJ WJOB-NOTIFY! . _WJ WJOB-REAP .",
        ],
        "0 4 4 0 0 2 0 ",
    )


def test_generation_and_caller_tag_reject_late_result():
    check(
        "generation and caller tag reject late result",
        JOB_SETUP + [
            "' _WJ-WORK _WJ-IN 8 _WJ-OUT 8 _WJ-SCRATCH 8",
            "  CCLASS-SNAPSHOT-READ 11 22 _WJ WJOB-PREPARE DROP",
            "11 22 _WJ WJOB-MATCH? .",
            "12 22 _WJ WJOB-MATCH? .",
            "11 23 _WJ WJOB-MATCH? .",
        ],
        "-1 0 0 ",
    )


if __name__ == "__main__":
    run_file_tests(__file__)
