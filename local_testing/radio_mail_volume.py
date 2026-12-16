# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Mount Akashic's checked store on a guest RAM volume and cold-open its files."""
from packet_radio_guest import Guest


FILES = (b"/pages", b"/segment", b"/root-a", b"/root-b")
PRELUDE = (
    "GUARD MAIL-GUARD",
    ": MAIL-EQUAL DROP COMPARE 0= ;",
    ": MAIL-EQUAL-XT ['] MAIL-EQUAL ;",
    "VARIABLE MAIL-FAULT-POINT",
    ": MAIL-FAULT 2DROP MAIL-FAULT-POINT @ = IF PERSIST-S-FAULT ELSE 0 THEN ;",
    ": MAIL-FAULT-XT ['] MAIL-FAULT ;",
)


class DurableGuest:
    # A durable call's allowance, about 1.3 times the largest measured
    # (16.09 million steps, a station tidy of DELIVERY-STEPS-MAX steps).
    def durable_call(self, word, *args, results=1):
        previous = self.g.call_steps
        self.g.call_steps = 21_000_000
        try:
            return self.g.call(word, *args, results=results)
        finally:
            self.g.call_steps = previous

    def span(self, data):
        return self.g.put(data), len(data)


class MailVolume(DurableGuest):
    def __init__(self, *, files=None, limit=4 << 20, roots=(), record_size=512):
        self.g = g = Guest("net/delivery/mailbox.f", *roots, prelude=PRELUDE)
        arena, err = g.call("ARENA-NEW", 4 << 20, g.call("A-XMEM"), results=2)
        assert err == 0
        self.vfs, err = g.call("VFS-NEW", arena, g.call("VFS-RAM-BINDING"), 0, results=2)
        assert err == 0
        self.paths = [(g.put(p), len(p)) for p in FILES]
        for path, contents in (files or {}).items():
            a, n = self.paths[FILES.index(path)]
            assert g.call("VFS-CREATE", a, n, self.vfs)
            fd = g.call("VFS-OPEN", a, n, self.vfs)
            assert fd
            assert g.call("VFS-WRITE-EXACT", g.put(contents), len(contents), fd) == 0
            assert g.call("VFS-CLOSE?", fd) == 0
        self.store, self.work = g.record("PSTORE-SIZE"), g.record("PSTORE-WORK-SIZE")
        self.d = g.record("DELIVERY-SIZE")
        buffer = g.reserve(record_size + 128)
        assert g.call("PSTORE-WORK-INIT", buffer, record_size + 128, self.work) == 0
        paths = [v for pair in self.paths for v in pair]
        assert g.call("PSTORE-INIT", *paths, g.put(b"Akashic station mailbox".ljust(32, b" ")),
                      record_size, self.vfs, 0, 0, g.call("MAIL-GUARD"), g.call("MAIL-FAULT-XT"), 0, self.store) == 0
        assert g.call("PSTORE-PROVISION", self.store, self.work) == 0
        assert g.call("PSTORE-OPEN", self.store, self.work) == (0 if files else 1)
        assert g.call("DELIVERY-OPEN", self.store, self.work, limit, self.d) == 0

    def files(self):
        g = self.g
        result = {}
        for name, (a, n) in zip(FILES, self.paths):
            fd = g.call("VFS-OPEN", a, n, self.vfs)
            if fd:
                size = g.call("VFS-SIZE", fd)
                buf = g.reserve(size)
                assert g.call("VFS-READ-EXACT", buf, size, fd) == 0
                result[name] = g.read(buf, size)
                assert g.call("VFS-CLOSE?", fd) == 0
        return result

    def call(self, word, *args, results=1):
        return self.durable_call("DELIVERY-"+word, *args, self.d, results=results)
