# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Desk's system settings, read from the settings disk.

The settings disk is MegaPad's second storage unit, whose medium is
write-protected.  tui/platform/settings-disk.f mounts it for one read, and
tui/desk-system-settings.f turns safe mode on, with the system settings as
its reason, when system.toml asks for it, and sets the times of the
occasional full refresh (tui/rich-terminal/frame-refresh.f).  These tests
run KDOS and the modules in the native simulator against real MP64FS
settings images.
"""
from __future__ import annotations

from pathlib import Path

import pytest

from toolchain.image.closure import dependency_order
from test_textarea import MEGAPAD_ROOT
from diskutil import FTYPE_TEXT, MP64FS
from simulator.platform import create_address_space
from simulator.runtime import MegaForthRuntime
from simulator.storage import HostedStorageService

ROOT = Path(__file__).resolve().parents[1]
SYSTEM_TOML = (ROOT / "akashic/tui/applets/desk/system.toml").read_text(encoding="utf-8")
CHK_WHY_CONFIG = 1


def _settings_image(files: dict[str, bytes], sectors: int = 64) -> bytes:
    fs = MP64FS(total_sectors=sectors)
    fs.format()
    for name, data in files.items():
        fs.inject_file(name, data, ftype=FTYPE_TEXT)
    return bytes(fs.img)


def _runtime(settings: bytes | None, *, boot_disk: bytes | None = None) -> MegaForthRuntime:
    """KDOS and Desk's system settings, with SETTINGS as the settings disk.
    With BOOT_DISK as the system disk, the boot disk's platform module
    mounts it first and makes it the current filesystem, as Desk's
    composition does."""

    runtime = MegaForthRuntime(
        memory=create_address_space(external_size=128 << 20),
        execution_backend="native",
        storage=None if boot_disk is None else HostedStorageService(boot_disk),
        settings_storage=(
            None if settings is None
            else HostedStorageService(settings, write_protected=True)
        ),
    )
    runtime.evaluate((MEGAPAD_ROOT / "kdos.f").read_bytes(), source_name="kdos.f")
    runtime.evaluate(b"ENTER-USERLAND", source_name="settings-init")
    roots = ("tui/desk-system-settings.f",)
    if boot_disk is not None:
        roots = ("tui/platform/mp64fs-vfs.f",) + roots
    for module in dependency_order(ROOT / "akashic", roots):
        text = (ROOT / "akashic" / module).read_text()
        text = "\n".join(line for line in text.splitlines()
                         if not line.strip().startswith(("REQUIRE ", "PROVIDED ")))
        runtime.evaluate(text.encode(), source_name=module, step_budget=40_000_000)
    runtime.drain_uart_output()
    return runtime


def _results(runtime: MegaForthRuntime, source: str) -> tuple[int, ...]:
    runtime.evaluate(source.encode(), source_name="settings-check", step_budget=40_000_000)
    stack = runtime.main_context.data.snapshot()
    runtime.main_context.data.clear()
    return stack


def _safe_mode(runtime: MegaForthRuntime) -> int:
    return _results(runtime, "DSET-APPLY CHK-SAFE-MODE @")[0]


def _local_access(runtime: MegaForthRuntime) -> int:
    return _results(runtime, "DSET-APPLY DSET-LOCAL-ACCESS @")[0]


def test_the_settings_ask_for_safe_mode_and_give_it_their_reason() -> None:
    asked = SYSTEM_TOML.replace("safe-mode = false\n", "safe-mode = true\n")
    assert asked != SYSTEM_TOML
    runtime = _runtime(_settings_image({"system.toml": asked.encode()}))
    assert _safe_mode(runtime) == CHK_WHY_CONFIG
    # Every check runs in safe mode.
    assert _results(runtime, "CHK-EVERY-FRAME?")[0] != 0


@pytest.mark.parametrize(
    "files",
    (
        {"system.toml": SYSTEM_TOML.encode()},
        {"other.toml": SYSTEM_TOML.replace("= false", "= true").encode()},
        {"system.toml": b"[desk.rich-terminal]\nsafe-mode = \"yes\"\n"},
        {"system.toml": b"[desk.rich-terminal\nsafe-mode = true\n"},
        {"system.toml": b""},
    ),
    ids=("off", "no-file", "not-a-boolean", "malformed", "empty"),
)
def test_settings_that_do_not_ask_leave_normal_mode(files) -> None:
    """The template, a disk without system.toml, a setting that is not a
    boolean, broken text and an empty file all ask for nothing: they are
    outside data, so none is an anomaly."""
    runtime = _runtime(_settings_image(files))
    assert _safe_mode(runtime) == 0
    assert _local_access(runtime) == 0
    assert _results(runtime, "CHK-DAMAGE-COUNT @")[0] == 0
    # A missing key or broken text leaves no TOML error for the next parse.
    assert _results(runtime, "TOML-ERR @ TOML-ABORT-ON-ERROR @") == (0, 0)


def _user_safe_mode(runtime: MegaForthRuntime) -> int:
    """What the boot's user volume line reads: [user-volume] safe-mode in
    system.toml, through the settings disk's SETDISK-BOOL?."""
    return _results(
        runtime,
        'S" system.toml" SETDISK-READ ?DUP 0= IF OVER >R '
        'S" user-volume.safe-mode" SETDISK-BOOL? R> FREE ELSE DROP 2DROP 0 THEN',
    )[0]


def test_the_settings_choose_the_user_volumes_journal_mode() -> None:
    """The template mounts the user volume in normal mode; true asks for
    safe mode, and the key asks nothing of Desk's own safe mode."""
    table = SYSTEM_TOML.split("[user-volume]", 1)
    assert len(table) == 2 and "safe-mode = false\n" in table[1]
    runtime = _runtime(_settings_image({"system.toml": SYSTEM_TOML.encode()}))
    assert _user_safe_mode(runtime) == 0
    asked = table[0] + "[user-volume]" + table[1].replace(
        "safe-mode = false\n", "safe-mode = true\n")
    runtime = _runtime(_settings_image({"system.toml": asked.encode()}))
    assert _user_safe_mode(runtime) != 0
    assert _safe_mode(runtime) == 0


def test_the_settings_say_whether_the_machine_may_reach_this_computer() -> None:
    """Local access, which the host's network refuses otherwise, is on only
    when system.toml says local-access = true; Desk then warns as it
    starts.  It asks nothing of safe mode."""
    allowed = SYSTEM_TOML.replace("local-access = false\n", "local-access = true\n")
    assert allowed != SYSTEM_TOML
    runtime = _runtime(_settings_image({"system.toml": allowed.encode()}))
    assert _local_access(runtime) != 0
    assert _safe_mode(runtime) == 0
    address, length = _results(runtime, "DSET-LOCAL-ACCESS-WARNING")
    warning = runtime.memory.read_bytes(address, length).decode()
    assert warning.startswith("Local access is on")
    assert "this computer and its local network" in warning


def _refresh_times(runtime: MegaForthRuntime) -> tuple[int, int]:
    return _results(runtime, "DSET-APPLY RFSH-QUIET-MS @ RFSH-INTERVAL-MS @")


def test_the_settings_set_the_full_refresh_s_times() -> None:
    # The template holds the defaults the module starts with.
    runtime = _runtime(_settings_image({"system.toml": SYSTEM_TOML.encode()}))
    assert _refresh_times(runtime) == (1000, 5000)
    changed = (SYSTEM_TOML.replace("full-refresh-quiet-ms = 1000", "full-refresh-quiet-ms = 250")
               .replace("full-refresh-interval-ms = 5000", "full-refresh-interval-ms = 30000"))
    assert changed != SYSTEM_TOML
    runtime = _runtime(_settings_image({"system.toml": changed.encode()}))
    assert _refresh_times(runtime) == (250, 30000)
    assert _safe_mode(runtime) == 0


@pytest.mark.parametrize(
    "text",
    (
        b"[desk.rich-terminal]\nsafe-mode = false\n",
        b"[desk.rich-terminal]\nfull-refresh-quiet-ms = 0\nfull-refresh-interval-ms = -5\n",
        b"[desk.rich-terminal]\nfull-refresh-quiet-ms = \"soon\"\nfull-refresh-interval-ms = true\n",
        b"[desk.rich-terminal\nfull-refresh-quiet-ms = 250\n",
    ),
    ids=("absent", "not-above-zero", "not-a-number", "malformed"),
)
def test_refresh_times_that_are_not_whole_milliseconds_keep_their_defaults(text) -> None:
    runtime = _runtime(_settings_image({"system.toml": text}))
    assert _refresh_times(runtime) == (1000, 5000)
    assert _results(runtime, "CHK-DAMAGE-COUNT @")[0] == 0
    assert _results(runtime, "TOML-ERR @ TOML-ABORT-ON-ERROR @") == (0, 0)


def _pack_size(runtime: MegaForthRuntime) -> tuple[int, bool]:
    size, valid = _results(
        runtime, "DSET-APPLY DSET-PACK-SIZE-BYTES @ DSET-PACK-SIZE-VALID @")
    return size, valid != 0


def test_the_settings_give_the_library_its_pack_size() -> None:
    """[desk.library] pack-size-bytes is read as Desk starts; Desk's
    composition gives it to the Library, whose controller gives it to the
    repository before each open.  The template's 0, a missing setting and
    broken text leave the size to the Library."""
    runtime = _runtime(_settings_image({"system.toml": SYSTEM_TOML.encode()}))
    assert _pack_size(runtime) == (0, True)
    asked = SYSTEM_TOML.replace("pack-size-bytes = 0\n", "pack-size-bytes = 1048576\n")
    assert asked != SYSTEM_TOML
    runtime = _runtime(_settings_image({"system.toml": asked.encode()}))
    assert _pack_size(runtime) == (1048576, True)
    assert _safe_mode(runtime) == 0
    for text in (b"[desk.rich-terminal]\nsafe-mode = false\n",
                 b"[desk.library\npack-size-bytes = 4096\n"):
        runtime = _runtime(_settings_image({"system.toml": text}))
        assert _pack_size(runtime) == (0, True)


@pytest.mark.parametrize(
    "text",
    (
        b"[desk.library]\npack-size-bytes = -4096\n",
        b"[desk.library]\npack-size-bytes = \"1 MiB\"\n",
        b"[desk.library]\npack-size-bytes = 1.5\n",
    ),
    ids=("negative", "a-string", "not-whole"),
)
def test_a_pack_size_that_is_not_whole_bytes_is_named_at_desk_s_start(text) -> None:
    """A pack size that is not a whole number of bytes leaves the size to
    the Library, and Desk's first frame says so (DSET-PACK-SIZE-VALID and
    DSET-PACK-SIZE-WARNING) rather than passing over it."""
    runtime = _runtime(_settings_image({"system.toml": text}))
    assert _pack_size(runtime) == (0, False)
    address, length = _results(runtime, "DSET-PACK-SIZE-WARNING")
    warning = runtime.memory.read_bytes(address, length).decode()
    assert warning.startswith("The Library's pack size setting")
    assert _results(runtime, "CHK-DAMAGE-COUNT @")[0] == 0
    assert _results(runtime, "TOML-ERR @ TOML-ABORT-ON-ERROR @") == (0, 0)


def _settle_quiet(runtime: MegaForthRuntime) -> int:
    return _results(runtime, "DSET-APPLY DSET-SETTLE-QUIET-MS @")[0]


def test_the_settings_set_how_long_desk_waits_to_settle_the_volumes() -> None:
    """[desk.volumes] settle-quiet-ms is read as Desk starts, and Desk's
    composition gives it to Desk.  The template holds Desk's own 2,000 ms;
    a setting that is missing, or is not a whole number of milliseconds
    above zero, reads 0, which keeps Desk's default."""
    runtime = _runtime(_settings_image({"system.toml": SYSTEM_TOML.encode()}))
    assert _settle_quiet(runtime) == 2000
    asked = SYSTEM_TOML.replace("settle-quiet-ms = 2000", "settle-quiet-ms = 750")
    assert asked != SYSTEM_TOML
    runtime = _runtime(_settings_image({"system.toml": asked.encode()}))
    assert _settle_quiet(runtime) == 750
    assert _safe_mode(runtime) == 0
    for text in (
        b"[desk.rich-terminal]\nsafe-mode = false\n",
        b"[desk.volumes]\nsettle-quiet-ms = 0\n",
        b"[desk.volumes]\nsettle-quiet-ms = \"soon\"\n",
        b"[desk.volumes\nsettle-quiet-ms = 750\n",
    ):
        runtime = _runtime(_settings_image({"system.toml": text}))
        assert _settle_quiet(runtime) == 0, text
        assert _results(runtime, "TOML-ERR @ TOML-ABORT-ON-ERROR @") == (0, 0)

def _web(runtime: MegaForthRuntime) -> tuple[int, bytes]:
    port, address, length = _results(runtime, "DSET-APPLY DSET-WEB-PORT @ DSET-WEB-AUTHORITY")
    return port, runtime.memory.read_bytes(address, length) if length else b""


def test_the_settings_name_the_web_listener_s_port_and_authority() -> None:
    """[desk.web] listen-port and authority are read as Desk starts, and
    Desk's composition gives them to Desk.  The template sets no port, so
    no listener runs; a port outside 1 to 65535, or one that is not a whole
    number, reads 0.  The authority is copied, and the next read replaces
    the copy, or clears it when the settings hold none."""
    runtime = _runtime(_settings_image({"system.toml": SYSTEM_TOML.encode()}))
    assert _web(runtime) == (0, b"")
    asked = SYSTEM_TOML.replace("listen-port = 0", "listen-port = 8080").replace(
        'authority = ""', 'authority = "127.0.0.1:41234"'
    )
    assert asked.count("8080") == 1 and asked.count("41234") == 1
    runtime = _runtime(_settings_image({"system.toml": asked.encode()}))
    assert _web(runtime) == (8080, b"127.0.0.1:41234")
    assert _web(runtime) == (8080, b"127.0.0.1:41234")
    assert _safe_mode(runtime) == 0
    for text in (
        b"[desk.web]\nlisten-port = 0\n",
        b"[desk.web]\nlisten-port = 65536\n",
        b"[desk.web]\nlisten-port = -80\n",
        b"[desk.web]\nlisten-port = \"80\"\n",
        b"[desk.web\nlisten-port = 80\n",
    ):
        runtime = _runtime(_settings_image({"system.toml": text}))
        assert _web(runtime)[0] == 0, text
        assert _results(runtime, "TOML-ERR @ TOML-ABORT-ON-ERROR @") == (0, 0)
    runtime = _runtime(_settings_image({"system.toml": b"[desk.web]\nlisten-port = 65535\nauthority = 7\n"}))
    assert _web(runtime) == (65535, b"")


def _start_warning(runtime: MegaForthRuntime) -> str:
    address, length = _results(runtime, "DSET-APPLY DSET-START-WARNING")
    return runtime.memory.read_bytes(address, length).decode() if length else ""


def test_desk_warns_at_every_start_while_its_listener_is_reachable() -> None:
    """While the settings open the web listener, a port and an authority,
    Desk's start warning says it is reachable from outside the machine at
    that authority; while local access is on it says so too, after the
    listener's sentence, since Desk shows one notice at a time.  A port
    with no authority opens no listener and warns of none here: Desk's own
    open says no listener runs.  Each read gives back the block the last
    one built."""
    local = "Local access is on: programs here can reach services on this computer and its local network."
    assert _start_warning(_runtime(_settings_image({"system.toml": SYSTEM_TOML.encode()}))) == ""
    served = SYSTEM_TOML.replace("listen-port = 0", "listen-port = 80").replace(
        'authority = ""', 'authority = "127.0.0.1:41234"')
    reach = "The web listener is reachable from outside the machine at 127.0.0.1:41234."
    runtime = _runtime(_settings_image({"system.toml": served.encode()}))
    assert _start_warning(runtime) == reach
    free = _results(runtime, "HEAP-FREE-BYTES")
    assert _start_warning(runtime) == reach
    assert _results(runtime, "HEAP-FREE-BYTES") == free
    both = served.replace("local-access = false\n", "local-access = true\n")
    assert _start_warning(_runtime(_settings_image({"system.toml": both.encode()}))) == (
        reach + " " + local)
    alone = SYSTEM_TOML.replace("local-access = false\n", "local-access = true\n")
    assert _start_warning(_runtime(_settings_image({"system.toml": alone.encode()}))) == local
    no_authority = SYSTEM_TOML.replace("listen-port = 0", "listen-port = 80")
    runtime = _runtime(_settings_image({"system.toml": no_authority.encode()}))
    assert _start_warning(runtime) == ""
    assert _results(runtime, "DSET-WEB-OPEN?") == (0,)
    # Settings that cannot be read warn of nothing.
    assert _start_warning(_runtime(None)) == ""


def test_without_a_settings_disk_desk_reads_nothing() -> None:
    runtime = _runtime(None)
    assert _results(runtime, "S\" system.toml\" SETDISK-READ NIP NIP")[0] != 0
    assert _safe_mode(runtime) == 0


def test_a_read_returns_the_file_whole_and_gives_back_what_it_took() -> None:
    """SETDISK-READ returns the file's bytes in a buffer the caller frees,
    and leaves the settings disk's volume and block device closed; the
    medium is never written.  The mount's extended memory comes back, and
    a read adds nothing to the dictionary."""
    image = _settings_image({"system.toml": SYSTEM_TOML.encode()})
    runtime = _runtime(image)
    here = _results(runtime, "HERE")
    buffer, length, ior = _results(runtime, "S\" system.toml\" SETDISK-READ")
    assert ior == 0
    assert runtime.memory.read_bytes(buffer, length) == SYSTEM_TOML.encode()
    assert _results(runtime, f"{buffer} FREE") == ()
    assert _results(runtime, "SETTINGS-VOLUME VOL-VALID? SETTINGS-BD BD-VALID?") == (0, 0)
    assert runtime.settings_storage.image_bytes == image
    # A second read mounts afresh in the extended memory the first gave
    # back: a mount arena kept would take fresh space past XMEM-HERE.
    extended = _results(runtime, "XMEM-HERE @")
    buffer, _length, ior = _results(runtime, "S\" system.toml\" SETDISK-READ")
    assert ior == 0
    assert _results(runtime, f"{buffer} FREE") == ()
    assert _results(runtime, "XMEM-HERE @") == extended
    assert _results(runtime, "HERE") == here


def test_an_empty_file_reads_as_no_bytes() -> None:
    runtime = _runtime(_settings_image({"system.toml": b""}))
    assert _results(runtime, "S\" system.toml\" SETDISK-READ") == (0, 0, 0)
    assert _results(runtime, "0 FREE") == ()


def test_the_boot_disk_s_filesystem_stays_attached() -> None:
    """Reading the settings mounts the settings disk on a filesystem of its
    own and destroys it after; the boot volume Desk attached first keeps
    its filesystem, which still resolves its root."""
    runtime = _runtime(
        _settings_image({"system.toml": SYSTEM_TOML.encode()}),
        boot_disk=_settings_image({}, sectors=2048),
    )
    boot_volume = 'S" boot" PLACES-VOLUME DROP PVOL-VFS'
    (boot,) = _results(runtime, boot_volume)
    assert boot != 0 and _results(runtime, "_MP64VFS-VFS @") == (boot,)
    assert _safe_mode(runtime) == 0
    assert _results(runtime, boot_volume) == (boot,)
    # The boot disk's filesystem still works.
    assert _results(runtime, "S\" /\" _MP64VFS-VFS @ VFS-RESOLVE? NIP") == (0,)


def _time_zone(runtime: MegaForthRuntime) -> tuple[str, bool]:
    address, length, valid = _results(
        runtime, "DSET-APPLY DSET-TIME-ZONE DSET-TIME-ZONE-VALID @")
    text = runtime.memory.read_bytes(address, length).decode() if length else ""
    return text, valid != 0


def test_the_settings_set_the_machine_s_local_time_zone() -> None:
    """[desk.clock] time-zone sets utils/system-tz.f as Desk starts.  Empty,
    absent, or broken TOML leaves UTC0 valid; a valid POSIX TZ string is
    compiled and stored canonically; a later DSET-APPLY without a zone
    resets cleanly back to UTC0."""
    runtime = _runtime(_settings_image({"system.toml": SYSTEM_TOML.encode()}))
    assert _time_zone(runtime) == ("UTC0", True)

    est = SYSTEM_TOML.replace('time-zone = ""\n', 'time-zone = "EST5EDT,M3.2.0,M11.1.0"\n')
    assert est != SYSTEM_TOML
    runtime = _runtime(_settings_image({"system.toml": est.encode()}))
    assert _time_zone(runtime) == ("EST5EDT,M3.2.0,M11.1.0", True)
    assert _safe_mode(runtime) == 0
    # 2026-12-16 02:00:00 UTC (1797386400) is 2026-12-15 21:00:00 EST (1797368400).
    assert _results(runtime, "1797386400 SYSTZ-UTC>LOCAL") == (1797368400, 0)
    # SYSTZ-SET is atomic: an invalid string leaves EST5EDT in place.
    assert _results(runtime, 'S" America/New_York" SYSTZ-SET')[0] != 0
    addr, length = _results(runtime, "SYSTZ-TEXT$")
    assert runtime.memory.read_bytes(addr, length).decode() == "EST5EDT,M3.2.0,M11.1.0"

    # Non-canonical offset (DST offset equal to std - 1h) canonicalizes cleanly.
    noncanon = SYSTEM_TOML.replace('time-zone = ""\n', 'time-zone = "EST5EDT4,0/0,J365/25"\n')
    runtime = _runtime(_settings_image({"system.toml": noncanon.encode()}))
    assert _time_zone(runtime) == ("EST5EDT,0/0,J365/25", True)

    # Absent key or broken TOML leaves UTC0 valid and leaves no TOML error.
    for text in (
        b"[desk.rich-terminal]\nsafe-mode = false\n",
        b'[desk.clock\ntime-zone = "EST5"\n',
    ):
        runtime = _runtime(_settings_image({"system.toml": text}))
        assert _time_zone(runtime) == ("UTC0", True)
        assert _results(runtime, "TOML-ERR @ TOML-ABORT-ON-ERROR @") == (0, 0)

    # Re-applying with no settings disk resets a previously set zone to UTC0.
    runtime = _runtime(None)
    assert _results(runtime, 'S" JST-9" SYSTZ-SET') == (0,)
    assert _time_zone(runtime) == ("UTC0", True)


@pytest.mark.parametrize(
    "text",
    (
        b'[desk.clock]\ntime-zone = "America/New_York"\n',
        b'[desk.clock]\ntime-zone = "EST"\n',
        b'[desk.clock]\ntime-zone = "EST5EDT"\n',
        b"[desk.clock]\ntime-zone = 5\n",
        b"[desk.clock]\ntime-zone = true\n",
    ),
    ids=("iana-name", "no-offset", "no-dst-rule", "integer", "boolean"),
)
def test_a_malformed_time_zone_falls_back_to_utc0_and_warns_at_start(text) -> None:
    """A [desk.clock] time-zone that is not a POSIX TZ string leaves UTC0
    active, marks DSET-TIME-ZONE-VALID false, and supplies a start warning."""
    runtime = _runtime(_settings_image({"system.toml": text}))
    assert _time_zone(runtime) == ("UTC0", False)
    address, length = _results(runtime, "DSET-TIME-ZONE-WARNING")
    warning = runtime.memory.read_bytes(address, length).decode()
    assert "POSIX TZ" in warning and "UTC0" in warning
    assert _results(runtime, "CHK-DAMAGE-COUNT @")[0] == 0
    assert _results(runtime, "TOML-ERR @ TOML-ABORT-ON-ERROR @") == (0, 0)

