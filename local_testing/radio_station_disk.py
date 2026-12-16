# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Device-side APRS operator on a caller-supplied MP64FS image for radio tests."""
import os
from pathlib import Path
import sys

from akashic_path import AKASHIC_ROOT
from radio_mail_volume import DurableGuest
from toolchain.guest import GuestSession


MEGAPAD = Path(os.environ.get("MEGAPAD_ROOT", AKASHIC_ROOT.parent / "megapad"))
if str(MEGAPAD) not in sys.path:
    sys.path.insert(0, str(MEGAPAD))
from diskutil import MP64FS, SECTOR_SIZE
from simulator.platform import create_address_space
from simulator.runtime import MegaForthRuntime
from simulator.storage import HostedStorageService


def make_disk(path, size_mib):
    image = MP64FS(total_sectors=size_mib * (1 << 20) // SECTOR_SIZE)
    image.format()
    with path.open("xb") as handle:
        handle.write(image.img)


class DiskStation(DurableGuest):
    def __init__(self, image, local=b"NOCALL", ssid=0, *, create=False, extra_roots=()):
        device = HostedStorageService(image_path=image)
        machine = MegaForthRuntime(memory=create_address_space(external_size=32 << 20, hbw_size=1 << 20),
                                   execution_backend="native", storage=device)
        for name, text in (("kdos.f", (MEGAPAD / "kdos.f").read_bytes()), ("userland", b"ENTER-USERLAND\n")):
            machine.evaluate(text, source_name=name, step_budget=5_000_000)
        roots = ("radio/kiss-station.f", "radio/station-console.f", "net/transports/serial-console.f",
                 "utils/fs/drivers/vfs-mp64fs.f", *extra_roots)
        self.g = g = GuestSession.open(AKASHIC_ROOT / "akashic", MEGAPAD, roots, booted=machine,
                                       prelude=("GUARD STATION-DISK-GUARD",))
        bd, vol = g.record("/BLOCK-DEVICE"), g.record("/VOLUME")
        g.call("FILL", bd, g.call("/BLOCK-DEVICE"), 0, results=0)
        g.call("FILL", vol, g.call("/VOLUME"), 0, results=0)
        assert g.call("BD-OPEN", bd) == 0
        assert g.call("VOL-RAW", bd, vol) == 0
        arena, err = g.call("ARENA-NEW", 256 << 10, g.call("A-XMEM"), results=2)
        assert err == 0
        self.vfs, err = g.call("VMP-NEW", arena, vol, results=2)
        assert err == 0
        self.box, err = self.durable_call("SMB-OPEN", self.vfs, image.stat().st_size,
                                          g.call("STATION-DISK-GUARD"), int(create), results=2)
        if err:
            raise ValueError(f"SMB-OPEN {err}")
        self.mail = g.call("SMB-DELIVERY", self.box)
        route = g.reserve(2 * g.call("AX25-ADDRESS-SIZE"))
        for offset, call, number, high in ((0, b"APRS", 0, 1), (7, local, ssid, 0)):
            assert g.call("AX25-ADDRESS!", *self.span(call), number, high, route + offset) == 0
        self.link, err = self.durable_call("KST-NEW", route, 2, 0, 0, 600, self.mail, 6, results=2)
        if err:
            raise ValueError(f"KST-NEW {err}")
        self.station = g.call("KST-STATION", self.link)
        self.serial = g.record("NET-IO-PORT-SIZE")
        assert g.call("SERIAL-CONSOLE-BIND", self.serial) == 0
        assert g.call("NIO-OPEN", self.serial) == 0
        assert g.call("KST-ATTACH", self.serial, self.link) == 0

    def tick(self, now, wire=b"", transmit=True):
        self.g.machine.inject_uart_input(wire)
        status, err = self.durable_call("KST-POLL-AT", now, 1000 * now, int(transmit), self.link, results=2)
        return self.g.machine.drain_uart_output(), status, err

    def console(self, word, *args):
        assert self.g.call("KST-ATTACH", 0, self.link) == 0
        try:
            if word == "SMB-USAGE.":
                self.g.call(word, self.box, results=0)
            else:
                assert self.durable_call(word, *args, self.box) == 0
            return self.g.machine.drain_uart_output().decode("ascii").splitlines()
        finally:
            assert self.g.call("KST-ATTACH", self.serial, self.link) == 0
