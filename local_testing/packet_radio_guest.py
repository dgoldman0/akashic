"""Call the public packet-radio words on a freshly booted MegaPad guest."""

from native_forth import NativeForth, SOURCE_ROOT, load_sources, module_source


class Guest:
    def __init__(self, *roots, prelude=(), booted=None):
        program = NativeForth(roots, prelude=prelude, load_steps=5_000_000)
        if booted is None:
            self.machine = program.machine()
        else:
            self.machine = booted
            sources = [(module, module_source(SOURCE_ROOT/module)) for module in program.modules]
            if prelude:
                sources.append(("prelude", ("\n".join(prelude)+"\n").encode()))
            load_sources(booted, sources, program.load_steps)
        self.steps = 0

    def call(self, word, *args, results=1):
        stack = self.machine.main_context.data
        assert stack.depth() == 0, word
        for value in args:
            stack.push(value)
        self.steps += self.machine.execute(word, step_budget=1_000_000).semantic_steps
        assert stack.depth() == results, (word, stack.depth(), results)
        cells = [stack.pop() for _ in range(results)][::-1]
        signed = tuple(v if v < 1 << 63 else v - (1 << 64) for v in cells)
        return signed[0] if results == 1 else signed

    def reserve(self, size):
        addr, error = self.call("ALLOCATE", max(1, size), results=2)
        assert error == 0
        return addr

    def record(self, name):
        return self.reserve(self.call(name))

    def put(self, data):
        addr = self.reserve(len(data))
        self.machine.memory.write_bytes(addr, data)
        return addr

    def read(self, addr, length):
        return self.machine.memory.read_bytes(addr, length)
