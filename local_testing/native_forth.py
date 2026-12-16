#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Run focused Forth programs on the native runtime over KDOS and a closure.

Each run builds a fresh machine: KDOS, the roots' REQUIRE closure in
canonical load order, an optional prelude, then the program.  Nothing
carries over from one run to the next.  The closure is resolved from the
modules' own ``REQUIRE`` markers, so a suite names only its roots.

A suite whose closure takes too long to load for every check can instead
load one machine with :meth:`NativeForth.shared` and run each check in it.
Its checks must then reset any state they rely on.

A suite may also carry the later roots its closure declares
(akashic/utils/later-root.f) on a system volume, as an image's system
volume carries them, so that a component loads one through KDOS's own
module loader the first time it is used (:func:`later_volume`).
"""

from __future__ import annotations

import os
import sys
import tempfile
import time
from pathlib import Path

from akashic_path import AKASHIC_ROOT
from toolchain.image.closure import dependency_closure, dependency_order, later_roots


SOURCE_ROOT = AKASHIC_ROOT / "akashic"
PROJECT_ROOT = AKASHIC_ROOT.parent
MEGAPAD_ROOT = Path(os.environ.get("MEGAPAD_ROOT", PROJECT_ROOT / "megapad"))

sys.path.insert(0, str(MEGAPAD_ROOT))

from simulator.errors import SimulatorError  # noqa: E402
from simulator.platform import create_address_space  # noqa: E402
from simulator.runtime import MegaForthRuntime  # noqa: E402
from simulator.stacks import StackError  # noqa: E402
from simulator.storage import HostedStorageService  # noqa: E402


def module_source(path: Path, *, provided: bool = False) -> bytes:
    """Return a module's text without its REQUIRE markers, and without its
    PROVIDED marker unless PROVIDED keeps it, so that the boot registers
    the module's name as a boot's REQUIRE would."""

    markers = ("REQUIRE ",) if provided else ("REQUIRE ", "PROVIDED ")
    kept = [
        line for line in path.read_text(encoding="utf-8").splitlines()
        if not line.lstrip().startswith(markers)
    ]
    return ("\n".join(kept) + "\n").encode()


# What a machine that carries its later roots loads beside its closure, and
# how its boot mounts the system volume and loads modules from it, as an
# image's boot does (toolchain/image/build.py).
SYSTEM_VOLUME_MODULE = "utils/fs/system-volume.f"
SYSTEM_VOLUME_BOOT = (
    "524288 A-XMEM ARENA-NEW THROW SYSVOL-MOUNT THROW\n"
    "SYSVOL-SOURCE MODULE-SOURCE!\n"
)


def later_volume(roots: tuple[str, ...]) -> bytes:
    """A system volume for a boot of ROOTS that carries its later roots.

    The image tool writes it as it writes an image's system volume: an ext4
    volume that holds each module of the boot's closure and of its later
    roots' closures at its module path, as source.  A boot that registers
    the names of the modules it loads (module_source's PROVIDED) loads a
    later root through the volume's module source and finds what the boot
    loaded already loaded.  It needs the e2fsprogs an image's build does."""

    from toolchain.image import build as image_build

    carried = dependency_closure(SOURCE_ROOT, roots + later_roots(SOURCE_ROOT, roots))
    with tempfile.TemporaryDirectory(prefix="native-forth-later-") as scratch:
        target = Path(scratch) / "system.img"
        image_build._build_system_image(
            carried, target, image_build._system_volume_toolchain()
        )
        return target.read_bytes()


def load_sources(
    runtime: MegaForthRuntime,
    sources: list[tuple[str, bytes]],
    steps: int,
) -> int:
    """Evaluate SOURCES, pairs of a name and its text, on RUNTIME in order
    within STEPS, and return the steps they took.

    A source that fails ends the load with its name, the error and the
    output so far.  What the sources printed is discarded.
    """

    remaining = steps
    for name, source in sources:
        try:
            result = runtime.evaluate(source, source_name=name,
                                      step_budget=remaining)
        except (SimulatorError, StackError) as error:
            tail = runtime.uart_output.decode("utf-8", errors="replace")[-2000:]
            raise AssertionError(f"loading {name} failed: {error}\n{tail}") from error
        remaining -= result.semantic_steps
    runtime.drain_uart_output()
    return steps - remaining


def _evaluate_program(runtime: MegaForthRuntime, lines: list[str], max_steps: int) -> bytes:
    """Run ``lines`` and return the bytes printed, then any error's message.

    A runtime error ends the program; its message follows the output, so a
    check that looks for the program's results fails and shows why.
    """

    error_text = b""
    try:
        runtime.evaluate(("\n".join(lines) + "\n").encode(),
                         source_name="program", step_budget=max_steps)
    except (SimulatorError, StackError) as error:
        error_text = f"\n?? {type(error).__name__}: {error}\n".encode()
    return runtime.drain_uart_output() + error_text


class NativeForth:
    """One suite's roots, prelude and machine.

    ``system_modules`` are MegaPad system modules loaded after
    ENTER-USERLAND, as a boot that selects them loads them.  ``prelude``
    lines run after the closure in every machine; suites use them for
    shared fixtures.  ``replace`` maps a closure module to lines loaded in
    its place, for a suite that stands in for one dependency.  ``load_steps``
    bounds everything loaded before the program.  With ``live_clock``, MS@
    follows host time, as the emulator's clock followed its cycles;
    otherwise it stays at zero.  ``external_size`` defaults to the canonical
    128 MiB of XMEM, the Desktop's arrangement.  With ``carry_later`` the
    machine's system volume carries the later roots the closure declares
    (:func:`later_volume`): the boot registers the names of the modules it
    loads, loads the system volume's driver beside them, mounts the volume
    and loads modules from it.
    """

    def __init__(
        self,
        roots: tuple[str, ...],
        *,
        system_modules: tuple[str, ...] = (),
        prelude: tuple[str, ...] = (),
        replace: dict[str, tuple[str, ...]] | None = None,
        external_size: int = 128 << 20,
        load_steps: int = 800_000_000,
        live_clock: bool = False,
        carry_later: bool = False,
    ) -> None:
        self.roots = roots
        self.system_modules = system_modules
        self.prelude = prelude
        self.replace = dict(replace or {})
        self.external_size = external_size
        self.load_steps = load_steps
        self.live_clock = live_clock
        self.carry_later = carry_later
        self._later_volume: bytes | None = None

    @property
    def modules(self) -> tuple[str, ...]:
        roots = self.roots + ((SYSTEM_VOLUME_MODULE,) if self.carry_later else ())
        return dependency_order(SOURCE_ROOT, roots)

    def machine(self, *, cols: int = 80, rows: int = 24) -> MegaForthRuntime:
        """Return a fresh machine with KDOS, the closure and the prelude."""

        system = None
        if self.carry_later:
            if self._later_volume is None:
                self._later_volume = later_volume(self.roots)
            system = HostedStorageService(self._later_volume, write_protected=True)
        runtime = MegaForthRuntime(
            memory=create_address_space(
                external_size=self.external_size, hbw_size=1 << 20,
            ),
            execution_backend="native",
            system_storage=system,
        )
        if self.live_clock:
            runtime.rtc.bind_monotonic_clock(time.monotonic_ns)
        runtime.set_terminal_geometry(cols, rows)
        runtime.consume_terminal_resized()
        sources = [("kdos.f", (MEGAPAD_ROOT / "kdos.f").read_bytes()),
                   ("userland", b"ENTER-USERLAND\n")]
        sources += [(name, (MEGAPAD_ROOT / name).read_bytes())
                    for name in self.system_modules]
        for module in self.modules:
            if module in self.replace:
                source = ("\n".join(self.replace[module]) + "\n").encode()
            else:
                source = module_source(SOURCE_ROOT / module, provided=self.carry_later)
            sources.append((module, source))
        if self.carry_later:
            sources.append(("system volume", SYSTEM_VOLUME_BOOT.encode()))
        if self.prelude:
            sources.append(("prelude", ("\n".join(self.prelude) + "\n").encode()))
        load_sources(runtime, sources, self.load_steps)
        return runtime

    def run(
        self,
        lines: list[str],
        max_steps: int,
        *,
        cols: int = 80,
        rows: int = 24,
        keys: bytes = b"",
        host_resize: tuple[int, int] | None = None,
    ) -> bytes:
        """Run ``lines`` on a fresh machine and return the bytes it printed.

        ``keys`` are queued as terminal input before the program starts.
        ``host_resize`` resizes the terminal from the host side first, which
        sets the guest's RESIZED flag.
        """

        runtime = self.machine(cols=cols, rows=rows)
        if host_resize is not None:
            runtime.set_terminal_geometry(*host_resize)
        if keys:
            runtime.inject_uart_input(keys)
        return _evaluate_program(runtime, lines, max_steps)

    def shared(self, *, cols: int = 80, rows: int = 24) -> SharedMachine:
        """Load one machine that runs every check of a suite in turn."""

        return SharedMachine(self.machine(cols=cols, rows=rows))


class SharedMachine:
    """One loaded machine; each run starts with empty stacks."""

    def __init__(self, runtime: MegaForthRuntime) -> None:
        self.runtime = runtime

    def run(self, lines: list[str], max_steps: int) -> bytes:
        context = self.runtime.main_context
        context.data.clear()
        context.returns.clear()
        return _evaluate_program(self.runtime, lines, max_steps)
