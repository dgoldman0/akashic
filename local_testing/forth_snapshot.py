#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Build and reuse one KDOS snapshot of an Akashic module closure.

Focused tests load BIOS, KDOS, and a module closure once, keep the resulting
machine image, and then run each program from a copy of it.  The closure is
resolved from the modules' own ``REQUIRE`` markers, so a test names only its
roots.  It is compiled with the BIOS JIT on, as production KDOS compiles
autoexec modules; the prelude and test programs compile with it off.
"""

from __future__ import annotations

import os
import sys
import time
from pathlib import Path

from akashic_path import AKASHIC_ROOT
from toolchain.image.closure import dependency_order


SOURCE_ROOT = AKASHIC_ROOT / "akashic"
PROJECT_ROOT = AKASHIC_ROOT.parent
MEGAPAD_ROOT = Path(os.environ.get("MEGAPAD_ROOT", PROJECT_ROOT / "megapad"))

sys.path.insert(0, str(MEGAPAD_ROOT))

from asm import assemble  # noqa: E402
from emulator.system import MegapadSystem  # noqa: E402


_CPU_FIELDS = (
    "psel", "xsel", "spsel", "dssel",
    "ds_floor", "ds_top", "rs_floor", "rs_top", "stk_status",
    "pc", "flag_z", "flag_c", "flag_n", "flag_v",
    "flag_p", "flag_g", "flag_i", "flag_s", "d_reg", "q_out", "t_reg",
    "ivt_base", "ivec_id", "trap_addr", "halted", "idle", "cycle_count",
    "_ext_modifier",
)


def _assert_no_bios_stack_faults(system: MegapadSystem, labels: dict[str, int]) -> None:
    """Fail if any full core recorded a hardware stack fault in the BIOS table."""

    if not labels or "var_stack_fault_base" not in labels:
        return
    base = int(system.cpu.mem_read64(labels["var_stack_fault_base"]))
    if not base or base + 8 > len(system.cpu.mem):
        return
    num_full = int(system.cpu.mem_read64(base))
    for core in range(num_full):
        entry = base + 8 + core * 32
        if entry + 32 > len(system.cpu.mem):
            break
        count = int(system.cpu.mem_read64(entry))
        if count != 0:
            code = int(system.cpu.mem_read64(entry + 8))
            if code >= (1 << 63):
                code -= 1 << 64
            addr = int(system.cpu.mem_read64(entry + 16))
            pc = int(system.cpu.mem_read64(entry + 24))
            raise AssertionError(
                f"unexpected BIOS stack fault on core {core}: count={count}, "
                f"first_code={code}, first_addr=0x{addr:016x}, first_pc=0x{pc:016x}"
            )


def _source_lines(path: Path) -> list[str]:
    lines = []
    for line in path.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("\\"):
            continue
        if stripped.startswith("REQUIRE ") or stripped.startswith("PROVIDED "):
            continue
        lines.append(line)
    return lines


def module_source_lines(roots: tuple[str, ...]) -> list[str]:
    """The source lines of ROOTS and their REQUIRE closure, as KDOS loads them.

    ROOTS name modules under akashic/akashic.  Each module's dependencies come
    before it, so a suite that names the modules it tests also loads every
    module they come to require later.
    """

    lines = []
    for module in dependency_order(SOURCE_ROOT, roots):
        lines.extend(_source_lines(SOURCE_ROOT / module))
    return lines


def megapad_module_lines(name: str) -> list[str]:
    """The source lines of the MegaPad system module NAME, such as networking.f.

    A booted system loads its system modules right after ENTER-USERLAND, and
    Akashic's network modules build on networking.f, so a suite whose modules
    use it loads these lines there too.
    """

    return _source_lines(MEGAPAD_ROOT / name)


def _next_line(data: bytes, pos: int) -> bytes:
    end = data.find(b"\n", pos)
    return data[pos:end + 1] if end >= 0 else data[pos:]


# A machine that has stopped making progress, such as core 0 parked after an
# unhandled trap with console input it will never read, runs only a few
# instructions per batch.  That many such batches in a row is a stall.
_STALL_INSTRUCTIONS = 64
_STALL_BATCHES = 1_000


class MachineStalled(AssertionError):
    """The machine stopped making progress before its input was consumed."""


def _run_input(
    system: MegapadSystem,
    payload: bytes,
    max_steps: int,
    output: bytearray | None = None,
) -> int:
    pos = 0
    steps = 0
    quiet = 0
    while steps < max_steps:
        if system.cpu.halted:
            break
        if system.cpu.idle and not system.uart.has_rx_data:
            if pos >= len(payload):
                break
            chunk = _next_line(payload, pos)
            system.uart.inject_input(chunk)
            pos += len(chunk)
            quiet = 0
            continue
        executed = system.run_batch(min(100_000, max_steps - steps))
        steps += max(executed, 1)
        quiet = quiet + 1 if executed < _STALL_INSTRUCTIONS else 0
        if quiet >= _STALL_BATCHES:
            cpu = system.cpu
            tail = output.decode("utf-8", errors="replace")[-600:] if output else ""
            raise MachineStalled(
                f"machine stalled after {steps:,} steps with {len(payload) - pos:,} "
                f"input bytes unread: core 0 pc={cpu.pc:#x} idle={cpu.idle} "
                f"last vector={cpu.ivec_id}\n{tail}"
            )
    return steps


class ForthSnapshot:
    """One cached machine image with ``roots`` and their closure loaded.

    ``prelude`` lines run after the closure, as part of the image; tests use
    them to allocate fixtures once.  ``num_cores`` full cores are emulated on
    one host thread, whatever their number.
    """

    def __init__(
        self,
        roots: tuple[str, ...],
        *,
        prelude: tuple[str, ...] = (),
        num_cores: int = 1,
        ram_size: int = 1 << 20,
        ext_mem_size: int = 16 << 20,
        build_steps: int = 3_000_000_000,
    ) -> None:
        self.roots = roots
        self.prelude = prelude
        self.num_cores = num_cores
        self.ram_size = ram_size
        self.ext_mem_size = ext_mem_size
        self.build_steps = build_steps
        self._image = None
        self.last_steps = 0

    @property
    def modules(self) -> tuple[str, ...]:
        return dependency_order(SOURCE_ROOT, self.roots)

    def _new_system(self) -> tuple[MegapadSystem, bytearray]:
        system = MegapadSystem(
            ram_size=self.ram_size,
            ext_mem_size=self.ext_mem_size,
            num_cores=self.num_cores,
            worker_count=1,
        )
        output = bytearray()
        system.uart.on_tx = output.append
        return system, output

    def _build(self):
        started = time.perf_counter()
        labels: dict[str, int] = {}
        bios = assemble((MEGAPAD_ROOT / "bios.asm").read_text(), labels_out=labels)
        # Production KDOS compiles autoexec modules with the BIOS JIT on and
        # turns it off afterwards, so modules are compiled the same way here.
        source = _source_lines(MEGAPAD_ROOT / "kdos.f") + ["ENTER-USERLAND"]
        source += ["JIT-RESET", "JIT-ON"]
        for module in self.modules:
            source.extend(_source_lines(SOURCE_ROOT / module))
        source.append("JIT-OFF")
        source.extend(self.prelude)
        system, output = self._new_system()
        system.load_binary(0, bios)
        system.boot()
        steps = _run_input(
            system, ("\n".join(source) + "\n").encode(), self.build_steps, output,
        )
        text = output.decode("utf-8", errors="replace")
        errors = [
            line for line in text.splitlines()
            if "?" in line and ("not found" in line.lower() or "undefined" in line.lower())
        ]
        if errors:
            raise AssertionError("Forth compile errors:\n" + "\n".join(errors[-10:]))
        if not (system.cpu.idle and not system.uart.has_rx_data):
            raise AssertionError(f"snapshot build did not quiesce after {steps:,} steps")
        _assert_no_bios_stack_faults(system, labels)
        states = [
            {name: getattr(cpu, name) for name in _CPU_FIELDS} | {"regs": list(cpu.regs)}
            for cpu in system.cores
        ]
        self._image = (
            bios, labels, bytes(system.cpu.mem), bytes(system._ext_mem),
            bytes(system._hbw_mem), states,
        )
        print(
            f"snapshot {', '.join(self.roots)}: {steps:,} steps in "
            f"{time.perf_counter() - started:.2f}s"
        )

    def run(
        self,
        lines: list[str],
        max_steps: int = 2_000_000_000,
        *,
        setup=None,
        inspect=None,
        allow_stack_faults: bool = False,
    ) -> str:
        """Run ``lines`` from a fresh copy of the snapshot; return UART text.

        KDOS echoes each input line (after the first, with a ``> `` prompt).
        Use :func:`program_output` to keep only what the program printed.
        ``setup(system)`` runs after the image is restored and before the
        program, for example to write input data into memory.
        ``inspect(system)`` runs after the program, before the machine is
        discarded, for example to read results from memory.
        """

        if self._image is None:
            self._build()
        bios, labels, memory, ext_memory, hbw_memory, states = self._image
        system, output = self._new_system()
        system.load_binary(0, bios)
        system.boot()
        _run_input(system, b"", 5_000_000)
        system.cpu.mem[:len(memory)] = memory
        system._ext_mem[:len(ext_memory)] = ext_memory
        system._hbw_mem[:len(hbw_memory)] = hbw_memory
        for cpu, state in zip(system.cores, states):
            cpu.regs[:] = state["regs"]
            for name in _CPU_FIELDS:
                setattr(cpu, name, state[name])
        if setup is not None:
            setup(system)
        output.clear()
        payload = ("\n".join(lines) + "\nBYE\n").encode()
        self.last_steps = _run_input(system, payload, max_steps, output)
        if inspect is not None:
            inspect(system)
        if not allow_stack_faults:
            _assert_no_bios_stack_faults(system, labels)
        return output.decode("utf-8", errors="replace")


def program_output(output: str, lines: list[str], *, keep_cr: bool = False) -> str:
    """Drop KDOS's echo of the input lines and its ``ok`` acknowledgements.

    KDOS ends each line with CR LF, so the text normally drops every CR.  With
    KEEP_CR the text keeps them, for a check of output whose own lines must
    end in CR LF.
    """

    typed = {line.strip() for line in lines}
    kept = []
    text = output.split("\n") if keep_cr else output.replace("\r", "").splitlines()
    for line in text:
        stripped = line.strip()
        if line.startswith("> ") or stripped in typed or stripped == "ok":
            continue
        kept.append(line)
    return "\n".join(kept)


# The BIOS prints these when a line fails: an undefined or missing name, a
# compile-only word or a definition begun while compiling, a stack fault, a
# full dictionary, in Bank 0 or in KDOS's userland, EVALUATE nested too deep
# or fed too long a line, a branch out of range, too many LEAVEs, a
# misplaced quotation end, or a CPU fault.
KDOS_DIAGNOSTICS = (
    "? (not found)",
    "name expected",
    "dictionary name exceeds 127 bytes",
    "compile-only word",
    "nested definition",
    "IMMEDIATE after :NONAME",
    "unmatched ;]",
    "; inside [: ... ;]",
    "*** DATA STACK OVERFLOW",
    "*** DATA STACK UNDERFLOW",
    "*** RETURN STACK OVERFLOW",
    "*** RETURN STACK UNDERFLOW",
    "Dictionary full",
    "Userland dictionary full",
    "userland dictionary full",
    "dictionary overflow",
    "EVALUATE depth limit exceeded",
    "EVALUATE input exceeds 255 bytes",
    "Branch offset overflow",
    "Too many LEAVEs",
    "*** BUS FAULT",
    "*** PRIVILEGE FAULT",
    "*** ILLEGAL INSTRUCTION",
    "*** ALIGNMENT FAULT",
    "*** DIVIDE BY ZERO",
)


def failure_message(name: str, detail: str, output: str) -> str:
    """Name a failed check, what it expected and the transcript's last lines.

    The 20 lines keep KDOS's echo, so the failing input line can be found.
    """

    lines = output.replace("\r", "").strip().split("\n")
    got = "\n".join(f"        got:      {line!r}" for line in lines[-20:])
    return f"{name}\n        {detail}\n{got}"


def printed_output(
    name: str, lines: list[str], output: str, *, keep_cr: bool = False
) -> str:
    """What the program printed, failing the check if KDOS reported a line."""

    printed = program_output(output, lines, keep_cr=keep_cr)
    failed = [item for item in KDOS_DIAGNOSTICS if item in printed]
    assert not failed, failure_message(
        name, "KDOS reported: " + ", ".join(failed), output
    )
    return printed


def transcript_checks(run):
    """Bind the transcript checks to a suite's ``run(lines, **options)``.

    ``run`` answers the KDOS transcript of one program.  Every check reads
    only what the program printed, fails its test when KDOS reported a
    failed line, and raises an AssertionError built by ``failure_message``:

    - ``check(name, lines, expected=None, check_fn=None,
      not_expected=None)`` requires EXPECTED in the printed output, or
      CHECK_FN to accept it, and NOT_EXPECTED absent from it; an
      expectation that holds a CR, and a predicate given KEEP_CR, read the
      CRs printed;
    - ``check_fn(name, lines, predicate, desc="")`` requires PREDICATE to
      accept it;
    - ``check_emitted(name, lines, markers)`` requires each marker as a
      printed line of its own.

    Keyword options beyond these pass through to ``run``.
    """

    def check(
        name, forth_lines, expected=None, check_fn=None, not_expected=None,
        keep_cr=False, **options,
    ):
        output = run(forth_lines, **options)
        # Expected text that holds a CR is compared with the CRs printed, as
        # is the printed text a KEEP_CR predicate reads.
        keep_cr = keep_cr or any(
            isinstance(text, str) and "\r" in text
            for text in (expected, not_expected)
        )
        printed = printed_output(name, forth_lines, output, keep_cr=keep_cr)
        if check_fn is not None:
            assert check_fn(printed), failure_message(
                name, "the check's predicate refused the output", output
            )
        elif expected is not None:
            assert expected in printed, failure_message(
                name, f"expected: {expected!r}", output
            )
        if not_expected is not None:
            assert not_expected not in printed, failure_message(
                name, f"not expected: {not_expected!r}", output
            )

    def check_fn(name, forth_lines, predicate, desc="", **options):
        output = run(forth_lines, **options)
        assert predicate(printed_output(name, forth_lines, output)), (
            failure_message(name, desc, output)
        )

    def check_emitted(name, forth_lines, markers, **options):
        def emitted(printed):
            printed_lines = printed.split("\n")
            return all(marker in printed_lines for marker in markers)

        check_fn(
            name,
            forth_lines,
            emitted,
            "expected emitted markers: " + ", ".join(markers),
            **options,
        )

    return check, check_fn, check_emitted


def run_file_tests(path: str) -> None:
    """Run one test file under pytest, as running the file directly does."""

    import pytest

    raise SystemExit(
        pytest.main(["-q", "-p", "no:cacheprovider", path, *sys.argv[1:]])
    )
