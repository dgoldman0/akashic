# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Call public Forth words on a hosted MegaPad and allocate their guest storage."""

from pathlib import Path
import sys

from .image.closure import dependency_order, PROVIDED_RE, REQUIRE_RE


class GuestSession:
    def __init__(self, machine, *, call_steps=1_000_000):
        self.machine = machine
        self.call_steps = call_steps
        self.steps = 0

    @classmethod
    def open(cls, source_root, megapad, roots, *, prelude=(), booted=None, load_steps=5_000_000):
        """Load a source closure into a new KDOS guest or an already booted machine."""
        megapad = Path(megapad)
        if str(megapad) not in sys.path:
            sys.path.insert(0, str(megapad))
        from simulator.platform import create_address_space
        from simulator.runtime import MegaForthRuntime

        if booted is None:
            machine = MegaForthRuntime(memory=create_address_space(external_size=32 << 20, hbw_size=1 << 20),
                                       execution_backend="native")
            sources = [("kdos.f", (megapad / "kdos.f").read_bytes()),
                       ("userland", b"ENTER-USERLAND\n")]
        else:
            machine, sources = booted, []
        for module in dependency_order(source_root, tuple(roots)):
            lines = (source_root / module).read_text(encoding="utf-8").splitlines()
            body = "\n".join(line for line in lines
                             if not REQUIRE_RE.match(line) and not PROVIDED_RE.match(line))
            sources.append((module, (body+"\n").encode()))
        if prelude:
            sources.append(("guest setup", ("\n".join(prelude)+"\n").encode()))
        for name, source in sources:
            result = machine.evaluate(source, source_name=name, step_budget=load_steps)
            load_steps -= result.semantic_steps
        machine.drain_uart_output()
        return cls(machine)

    def call(self, word, *args, results=1):
        stack = self.machine.main_context.data
        if stack.depth():
            raise RuntimeError(f"guest data stack is occupied before {word}")
        for value in args:
            stack.push(value)
        result = self.machine.execute(word, step_budget=self.call_steps)
        self.steps += result.semantic_steps
        if stack.depth() != results:
            raise RuntimeError(f"{word} returned {stack.depth()} cells, expected {results}")
        cells = [stack.pop() for _ in range(results)][::-1]
        signed = tuple(v if v < 1 << 63 else v - (1 << 64) for v in cells)
        return signed[0] if results == 1 else signed

    def reserve(self, size):
        if size < 0:
            raise ValueError("negative guest allocation")
        addr, error = self.call("ALLOCATE", max(1, size), results=2)
        if error:
            raise MemoryError(f"guest allocation of {size} bytes failed ({error})")
        return addr

    def record(self, size_word):
        return self.reserve(self.call(size_word))

    def put(self, data):
        addr = self.reserve(len(data))
        self.machine.memory.write_bytes(addr, data)
        return addr

    def read(self, addr, length):
        return self.machine.memory.read_bytes(addr, length)
