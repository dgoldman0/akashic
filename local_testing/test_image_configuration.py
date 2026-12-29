# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Configurations for the image tool (toolchain/image/configuration.py): the
reader's checks, the [practice] tables it hands to the guest as the file
holds them, the Desktop it composes, the script modules it composes from
its catalog of the scripts it ships, the realize and script modules its
enrollment boot loads, and a build into volumes and a session manifest
whose volumes hold the configuration's folders and whose user volume holds
the configuration's Practice, with a bound resource its owner realized and
a script whose version the policy names, which an update reports changed.
The tests import the tool, never the harness."""

from __future__ import annotations

import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

import pytest

from akashic_path import AKASHIC_ROOT  # noqa: E402  (also puts the root on the path)

from toolchain.image import build as build_module  # noqa: E402
from toolchain.image import configuration as config  # noqa: E402
from toolchain.image import enroll as enroll_module  # noqa: E402
from toolchain.image import scripts as script_catalog  # noqa: E402
from toolchain.image.__main__ import main  # noqa: E402
from toolchain.image.build import (  # noqa: E402
    MEGAPAD_NETWORKING_LINK_LINE,
    session_manifest_path,
    settings_image_path,
    user_image_path,
    with_settings_values,
)
from toolchain.image.desk import (  # noqa: E402
    DESK_APPLETS,
    DESK_SYSTEM_SETTINGS,
    desktop_autoexec,
    desktop_resources,
    desktop_roots,
)
from toolchain.image import journey as journey_module  # noqa: E402
from toolchain.image.megapad import SOURCE_ROOT  # noqa: E402

CANONICAL = """\
[configuration]
format = 1
title = "Desktop"
description = "Desk with Pad, File Explorer, Daybook, Grid and the Agent."

[[practice.entry]]
component = "org.akashic.pad"

[[practice.entry]]
component = "org.akashic.fexplorer"

[[practice.entry]]
component = "org.akashic.daybook"

[[practice.entry]]
component = "org.akashic.grid"

[[practice.entry]]
component = "org.akashic.agent"

[[practice.offer]]
component = "org.akashic.streams"

[agent]
providers = ["anthropic", "openai"]

[machine]
memory-mib = 384
cores = 1

[volumes.user]
size-mib = 64

[[volumes.user.folder]]
path = "/documents"
from = "akashic:assets/samples/desktop"

[volumes.system]
keep-source = false

[viewer]
cols = 160
rows = 48
font-size = 16

[network]
enabled = false

[desk.rich-terminal]
safe-mode = false
full-refresh-quiet-ms = 1000
full-refresh-interval-ms = 5000
"""
MINIMAL = """\
[configuration]
format = 1
title = "Pad"

[[practice.entry]]
component = "org.akashic.pad"
"""
SYSTEM_TOML = (SOURCE_ROOT / DESK_SYSTEM_SETTINGS).read_text(encoding="utf-8")
PINNED = os.environ.get("AKASHIC_E2FSPROGS_TOOL_DIR")


def _read(tmp_path: Path, text: str) -> config.Configuration:
    path = tmp_path / "configuration.toml"
    path.write_text(text, encoding="utf-8")
    return config.read(path)


def _refused(tmp_path: Path, text: str, message: str) -> None:
    with pytest.raises(config.ConfigurationError, match=message):
        _read(tmp_path, text)


def test_the_desktop_reads_as_written(tmp_path):
    desktop = _read(tmp_path, CANONICAL)
    assert desktop.title == "Desktop"
    assert desktop.entries == (
        "org.akashic.pad", "org.akashic.fexplorer", "org.akashic.daybook",
        "org.akashic.grid", "org.akashic.agent",
    )
    assert desktop.offers == ("org.akashic.streams",)
    assert desktop.providers == ("anthropic", "openai")
    assert (desktop.memory_mib, desktop.cores, desktop.user_mib) == (384, 1, 64)
    assert desktop.user_folders == (
        config.Folder("/documents", AKASHIC_ROOT / "assets" / "samples" / "desktop"),
    )
    assert desktop.system_folders == ()
    assert not desktop.keep_source and not desktop.network and not desktop.local_access
    assert desktop.forward_port is None
    assert dict(desktop.viewer) == {"cols": 160, "rows": 48, "font-size": 16}
    assert desktop.desk == {
        "rich-terminal": {
            "safe-mode": False,
            "full-refresh-quiet-ms": 1000,
            "full-refresh-interval-ms": 5000,
        }
    }


def test_left_out_values_take_their_defaults(tmp_path):
    pad = _read(tmp_path, MINIMAL)
    assert pad.entries == ("org.akashic.pad",) and pad.offers == () and pad.scripts == ()
    assert pad.providers == () and pad.user_folders == () and pad.system_folders == ()
    assert (pad.memory_mib, pad.cores) == (config.DEFAULT_MEMORY_MIB, config.DEFAULT_CORES)
    assert dict(pad.viewer) == config.DEFAULT_VIEWER
    assert pad.desk == {}


@pytest.mark.parametrize(
    ("extra", "message"),
    (
        ("[machine]\nmemroy-mib = 384\n", "unknown key machine.memroy-mib"),
        ("[sound]\nvolume = 3\n", "unknown table sound"),
        ("[volumes.user]\nsize = 64\n", "unknown key volumes.user.size"),
        ("[desk.rich-terminal]\nturbo = true\n", "unknown key desk.rich-terminal.turbo"),
        ("[desk.audio]\nlevel = 3\n", "unknown table desk.audio"),
        ("[desk.network]\nlocal-access = true\n", r"set through \[network\]"),
        ("[desk.web]\nlisten-port = 80\n", r"set through \[\[network.forward\]\]"),
    ),
)
def test_unknown_tables_and_keys_are_refused_by_name(tmp_path, extra, message):
    _refused(tmp_path, MINIMAL + extra, message)


PRACTICE = """\
[practice]
agent = "org.akashic.agent"
title = "the guest reads this, not the tool"

[[practice.entry]]
component = "org.akashic.pad"
tile = true

[[practice.resident]]
component = "org.akashic.agent"
roles = ["notice"]
"""


def test_the_practice_goes_to_the_guest_as_the_file_holds_it(tmp_path):
    """The reader takes the components of the lenses, whose applets the
    image holds, and hands the [practice] tables' text, every key in it, to
    the build: the guest's enrollment is their one reader and checker."""

    head = "[configuration]\nformat = 1\ntitle = \"Pad\"\n\n"
    tail = "\n[viewer]\ncols = 120\n"
    # Each table runs to the next header, the blank line before it too.
    configuration = _read(tmp_path, head + PRACTICE + tail)
    assert configuration.entries == ("org.akashic.pad",)
    assert configuration.practice == (PRACTICE + "\n").encode()
    assert config.image_spec(configuration).practice == configuration.practice
    # Tables that stand apart are each carried, with what lies between them
    # left out.
    split = head + PRACTICE + tail + '\n[[practice.lend]]\nservice = "s"\ncomponent = "c"\n'
    assert _read(tmp_path, split).practice == (
        PRACTICE + '\n[[practice.lend]]\nservice = "s"\ncomponent = "c"\n'
    ).encode()
    # A key of the practice table written outside its tables cannot be
    # carried as its own text.
    _refused(tmp_path, 'practice.agent = "a"\n' + MINIMAL,
             r"must stand as tables of their own")


@pytest.mark.parametrize(
    ("extra", "message"),
    (
        ("[machine]\ncores = \"2\"\n", "machine.cores must be a whole number"),
        ("[machine]\nmemory-mib = true\n", "machine.memory-mib must be a whole number"),
        ("[network]\nenabled = 1\n", "network.enabled must be a boolean"),
        ("[desk.rich-terminal]\nsafe-mode = 1\n", "desk.rich-terminal.safe-mode must be a boolean"),
        ("[desk.library]\npack-size-bytes = \"1 MiB\"\n",
         "desk.library.pack-size-bytes must be a whole number"),
        ("[machine]\ncores = 5\n", "machine.cores must be 1 to 4"),
        ("[volumes.user]\nsize-mib = 0\n", "volumes.user.size-mib must be above zero"),
    ),
)
def test_values_of_the_wrong_kind_are_refused(tmp_path, extra, message):
    _refused(tmp_path, MINIMAL + extra, message)


def test_the_file_names_its_format_and_title(tmp_path):
    _refused(tmp_path, MINIMAL.replace("format = 1", "format = 2"), "takes format 1")
    _refused(tmp_path, MINIMAL.replace('title = "Pad"\n', ""), "missing key configuration.title")


def test_the_practice_names_known_applets_once(tmp_path):
    _refused(tmp_path, MINIMAL.replace('"org.akashic.pad"', '"org.akashic.paint"'),
             "names no applet an image can hold: 'org.akashic.paint'")
    _refused(tmp_path, MINIMAL + '\n[[practice.entry]]\ncomponent = "org.akashic.pad"\n',
             "names twice: org.akashic.pad")
    _refused(tmp_path, MINIMAL + '\n[[practice.offer]]\ncomponent = "org.akashic.pad"\n',
             "names twice: org.akashic.pad")
    _refused(tmp_path, MINIMAL + '\n[[practice.offer]]\napplet = "pad"\n',
             r"missing key practice.offer\[0\].component")
    _refused(tmp_path, MINIMAL.replace("component", "applet"),
             r"missing key practice.entry\[0\].component")
    _refused(tmp_path, MINIMAL + '\n[practice]\noffer = ["org.akashic.streams"]\n',
             r"practice.offer\[0\] must be a table")
    _refused(
        tmp_path,
        "[configuration]\nformat = 1\ntitle = \"Empty\"\n",
        "practice opens no applet",
    )


def test_the_agent_needs_providers_there_are(tmp_path):
    with_agent = MINIMAL + '\n[[practice.entry]]\ncomponent = "org.akashic.agent"\n'
    _refused(tmp_path, with_agent, r"the Agent needs \[agent\] providers")
    _refused(tmp_path, with_agent + '[agent]\nproviders = []\n', r"needs \[agent\] providers")
    _refused(tmp_path, with_agent + '[agent]\nproviders = "openai"\n', "must be an array")
    _refused(tmp_path, with_agent + '[agent]\nproviders = ["openai", "codex"]\n',
             r"agent.providers\[1\] 'codex' is not one of anthropic, openai, scripted")
    _refused(tmp_path, with_agent + '[agent]\nproviders = ["openai", "openai"]\n',
             "names twice: openai")
    _refused(tmp_path, with_agent + '[agent]\nprovider = "scripted"\n', "unknown key agent.provider")
    assert _read(tmp_path, with_agent + '[agent]\nproviders = ["scripted"]\n').providers == (
        "scripted",)
    _refused(tmp_path, MINIMAL + '[agent]\nproviders = ["scripted"]\n', "practice does not name")


def test_local_access_needs_the_network(tmp_path):
    _refused(tmp_path, MINIMAL + "[network]\nlocal-access = true\n", "needs network.enabled")
    opened = _read(tmp_path, MINIMAL + "[network]\nenabled = true\nlocal-access = true\n")
    assert opened.network and opened.local_access


FORWARD = "[network]\nenabled = true\n\n[[network.forward]]\nguest-port = 80\n"


def test_a_forward_names_the_web_listener_s_port_alone(tmp_path):
    """[[network.forward]] names the guest port of the machine's one web
    listener, which a run forwards from a port of the host's 127.0.0.1 it
    takes then; the file names no host port, and needs the network."""
    assert _read(tmp_path, MINIMAL).forward_port is None
    served = _read(tmp_path, MINIMAL + FORWARD)
    assert served.network and served.forward_port == 80
    assert config.summary(served)["forward_port"] == 80
    _refused(tmp_path, MINIMAL + "[[network.forward]]\nguest-port = 80\n",
             "network.forward needs network.enabled")
    _refused(tmp_path, MINIMAL + FORWARD + "\n[[network.forward]]\nguest-port = 8080\n",
             "more than once: the machine has one web listener")
    _refused(tmp_path, MINIMAL + FORWARD.replace("guest-port = 80", "host-port = 8080"),
             "unknown key network.forward\\[0\\].host-port")
    _refused(tmp_path, MINIMAL + "[network]\nenabled = true\n[[network.forward]]\n",
             "missing key network.forward\\[0\\].guest-port")
    for port in ("0", "65536", "-80"):
        _refused(tmp_path, MINIMAL + FORWARD.replace("80", port), "guest-port must be 1 to 65535")
    _refused(tmp_path, MINIMAL + FORWARD.replace("80", '"80"'), "guest-port must be a whole number")
    _refused(tmp_path, MINIMAL + "[network]\nenabled = true\nforward = 80\n",
             "network.forward must be an array")


def _folder(volume: str, path: str, source: str) -> str:
    return f'[[volumes.{volume}.folder]]\npath = "{path}"\nfrom = "{source}"\n'


def test_folders_resolve_in_a_component_or_beside_the_file(tmp_path):
    """A volume's folders: each a folder of the volume, from its root, and
    the host folder its files come from, beside the configuration or in a
    component; a folder's files keep their paths below it."""

    beside = tmp_path / "mine"
    (beside / "deeper").mkdir(parents=True)
    (beside / "note.txt").write_bytes(b"mine\n")
    (beside / "deeper" / "more.txt").write_bytes(b"more\n")
    local = _read(
        tmp_path,
        MINIMAL + _folder("user", "/documents", "mine")
        + _folder("user", "/study/sources", "akashic:assets/samples/desktop")
        + _folder("system", "/workshop", "mine"),
    )
    assert local.user_folders == (
        config.Folder("/documents", beside),
        config.Folder("/study/sources", AKASHIC_ROOT / "assets" / "samples" / "desktop"),
    )
    assert local.system_folders == (config.Folder("/workshop", beside),)
    user = config.folder_files(local, "user")
    assert user["documents/note.txt"] == b"mine\n"
    assert user["documents/deeper/more.txt"] == b"more\n"
    assert "study/sources/daybook.md" in user
    assert config.folder_files(local, "system") == {
        "workshop/note.txt": b"mine\n", "workshop/deeper/more.txt": b"more\n",
    }
    # The digest the manifest records covers both volumes' folders.
    assert config.summary(local)["folders"]["system"] == [
        {"path": "/workshop", "from": str(beside)}
    ]
    _refused(tmp_path, MINIMAL + _folder("user", "/d", "absent"), "is not a folder")
    _refused(tmp_path, MINIMAL + _folder("user", "/d", "lm2:samples"), "names no component")
    for path in ("d", "/", "/a/../d", "/a//d", "/a d", "/d/"):
        _refused(tmp_path, MINIMAL + _folder("user", path, "mine"), "is not a folder of the volume")
    for path in ("/records", "/records/org.akashic.daybook"):
        _refused(tmp_path, MINIMAL + _folder("user", path, "mine"), "in the Practice's home")
    _refused(tmp_path, MINIMAL + _folder("user", "/d", "mine") + _folder("user", "/d", "mine"),
             "names a folder twice")
    _refused(tmp_path, MINIMAL + '[[volumes.user.folder]]\npath = "/d"\n',
             "missing key volumes.user.folder\\[0\\].from")
    _refused(tmp_path, MINIMAL + _folder("user", "/d", "mine") + 'size = 1\n',
             "unknown key volumes.user.folder\\[0\\].size")
    # The documents place's files are one folder of the user volume.
    _refused(tmp_path, MINIMAL + '[volumes.user]\ndocuments = "mine"\n',
             "unknown key volumes.user.documents")
    (beside / "a name").write_bytes(b"x")
    with pytest.raises(config.ConfigurationError, match="holds white space"):
        config.folder_files(local, "user")


def test_settings_are_rewritten_in_place(tmp_path):
    desktop = _read(tmp_path, CANONICAL)
    values = config.settings_values(desktop)[DESK_SYSTEM_SETTINGS]
    # The Desktop's values are the file's own, so its text is the file's.
    assert with_settings_values(SYSTEM_TOML, values) == SYSTEM_TOML

    opened = _read(
        tmp_path,
        CANONICAL.replace("enabled = false", "enabled = true\nlocal-access = true")
        .replace("safe-mode = false", "safe-mode = true"),
    )
    text = with_settings_values(SYSTEM_TOML, config.settings_values(opened)[DESK_SYSTEM_SETTINGS])
    changed = [
        (before, after)
        for before, after in zip(SYSTEM_TOML.splitlines(), text.splitlines())
        if before != after
    ]
    assert changed == [
        ("safe-mode = false", "safe-mode = true"),
        ("local-access = false", "local-access = true"),
    ]
    assert tomllib.loads(text)["desk"]["network"]["local-access"] is True
    with pytest.raises(ValueError, match="holds no desk.network.ports"):
        with_settings_values(SYSTEM_TOML, {"desk.network": {"ports": 3}})

    # A forward opens the web listener only once a run gives the host port
    # it forwards from: the listener's port is the forward's, and its
    # authority, a string the file holds quoted, the address a browser on
    # the host names.
    served = _read(tmp_path, CANONICAL.replace("enabled = false", "enabled = true\n\n"
                                               "[[network.forward]]\nguest-port = 8080"))
    built = with_settings_values(SYSTEM_TOML, config.settings_values(served)[DESK_SYSTEM_SETTINGS])
    assert tomllib.loads(built)["desk"]["web"] == {"listen-port": 0, "authority": ""}
    text = with_settings_values(
        SYSTEM_TOML, config.settings_values(served, host_port=41234)[DESK_SYSTEM_SETTINGS])
    assert tomllib.loads(text)["desk"]["web"] == {
        "listen-port": 8080, "authority": "127.0.0.1:41234",
    }
    with pytest.raises(config.ConfigurationError, match="1 to 65535, not 0"):
        config.settings_values(served, host_port=0)
    with pytest.raises(config.ConfigurationError, match="forwards no port"):
        config.settings_values(desktop, host_port=41234)


def test_a_run_writes_the_listener_s_address_into_the_settings_volume(tmp_path, capsys):
    """settings writes the settings volume beside an image as a build does,
    and with --host-port opens the web listener on the forward's port for
    the address a browser on the host names; the volume is the user's
    alone.  A configuration that forwards no port takes no host port."""
    from diskutil import MP64FS

    path = tmp_path / "configuration.toml"
    path.write_text(MINIMAL + FORWARD, encoding="utf-8")
    image = tmp_path / "machine" / "machine.img"
    image.parent.mkdir()

    def web() -> dict:
        settings = MP64FS(bytearray(settings_image_path(image).read_bytes()))
        return tomllib.loads(settings.read_file("system.toml").decode())["desk"]["web"]

    assert main(["settings", str(path), str(image), "--host-port", "41234"]) == 0
    assert web() == {"listen-port": 80, "authority": "127.0.0.1:41234"}
    assert stat.S_IMODE(settings_image_path(image).stat().st_mode) == 0o600
    assert main(["settings", str(path), str(image)]) == 0
    assert web() == {"listen-port": 0, "authority": ""}
    path.write_text(MINIMAL, encoding="utf-8")
    assert main(["settings", str(path), str(image), "--host-port", "41234"]) == 1
    assert "forwards no port" in capsys.readouterr().err


def test_settings_seed_host_time_zone_unless_configuration_pins_one(tmp_path, capsys):
    """[desk.clock] time-zone accepts a POSIX TZ string and refuses any
    malformed value.  settings --time-zone seeds the host's local zone into
    system.toml when the configuration does not pin one, and keeps a pinned
    zone untouched."""
    from diskutil import MP64FS
    from test_posix_tz import MALFORMED, SYNTHETIC

    for zone, _canonical in SYNTHETIC:
        assert config.is_posix_tz(zone), zone
    for zone in ("UTC0", "EST5EDT,M3.2.0,M11.1.0", "<+0530>-5:30", "<-05>5"):
        assert config.is_posix_tz(zone), zone
    for bad in (*MALFORMED, "America/New_York", "UTC", "EST5\u00e9"):
        assert not config.is_posix_tz(bad), bad

    _refused(tmp_path, MINIMAL + '[desk.clock]\ntime-zone = "America/New_York"\n',
             "POSIX TZ string")
    _refused(tmp_path, MINIMAL + '[desk.clock]\ntime-zone = "EST5EDT"\n',
             "POSIX TZ string")
    _refused(tmp_path, MINIMAL + "[desk.clock]\ntime-zone = 5\n",
             "must be a string")

    path = tmp_path / "configuration.toml"
    image = tmp_path / "machine" / "machine.img"
    image.parent.mkdir()

    def clock() -> dict:
        settings = MP64FS(bytearray(settings_image_path(image).read_bytes()))
        return tomllib.loads(settings.read_file("system.toml").decode())["desk"]["clock"]

    # Unpinned configuration takes --time-zone from the run.
    path.write_text(MINIMAL, encoding="utf-8")
    assert main(["settings", str(path), str(image),
                 "--time-zone", "EST5EDT,M3.2.0,M11.1.0"]) == 0
    assert clock() == {"time-zone": "EST5EDT,M3.2.0,M11.1.0"}
    assert main(["settings", str(path), str(image)]) == 0
    assert clock() == {"time-zone": ""}

    # A malformed --time-zone is refused.
    assert main(["settings", str(path), str(image), "--time-zone", "America/New_York"]) == 1
    assert "POSIX TZ string" in capsys.readouterr().err

    # A configuration that pins a zone keeps it even when the host passes another.
    path.write_text(MINIMAL + '[desk.clock]\ntime-zone = "JST-9"\n', encoding="utf-8")
    assert main(["settings", str(path), str(image),
                 "--time-zone", "EST5EDT,M3.2.0,M11.1.0"]) == 0
    assert clock() == {"time-zone": "JST-9"}

    # Explicit empty time-zone in configuration stays unpinned (takes host seed).
    path.write_text(MINIMAL + '[desk.clock]\ntime-zone = ""\n', encoding="utf-8")
    assert main(["settings", str(path), str(image), "--time-zone", "UTC0"]) == 0
    assert clock() == {"time-zone": "UTC0"}


def test_the_desktop_composes_desk_in_the_order_given(tmp_path):
    """The image holds the applets the lenses name, entries first; its boot
    installs them and opens none, since the Practice's manifest says what
    opens and what Desk offers."""

    spec = config.image_spec(_read(tmp_path, CANONICAL))
    providers = ("anthropic", "openai")
    assert spec.roots == desktop_roots(DESK_APPLETS, rich=True, providers=providers)
    assert spec.resources == desktop_resources(DESK_APPLETS)
    assert spec.autoexec == desktop_autoexec(DESK_APPLETS, rich=True, providers=providers)
    assert "DESK-QUEUE-LAUNCH" not in spec.autoexec
    assert spec.autoexec.count("ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN") == len(
        DESK_APPLETS)
    assert spec.settings_files == (DESK_SYSTEM_SETTINGS,)
    assert (spec.default_ext_mem_mib, spec.full_cores) == (384, 1)
    assert spec.session_entry == config.DESKTOP_SESSION_ENTRY
    # The boot loads none of the later roots, which their components name
    # for themselves.
    assert "desk-account.f" not in spec.autoexec
    assert "post-destination.f" not in spec.autoexec


# What only Streams' posting needs of the shipped Desktop's modules: the
# destination, its dispatcher, the post connector and its record, handle
# resolution, the XRPC exchange, and the DPoP, JOSE and P-256 modules the
# exchange signs with.
POSTING_ONLY = (
    "tui/applets/streams/post-destination.f",
    "tui/applets/streams/operational-dispatch.f",
    "tui/applets/streams/atproto-text-post-connector.f",
    "atproto/bluesky-text-record.f",
    "atproto/create-record.f",
    "atproto/resolve-handle.f",
    "atproto/xrpc-exchange.f",
    "security/oauth2/dpop-es256.f",
    "security/jose/jws-es256.f",
    "math/p256.f",
    "net/dns-txt.f",
)


def test_each_component_carries_its_own_later_roots(tmp_path):
    """A later root is its component's own declaration: Desk declares its
    Bluesky account part and Streams its Bluesky and Website destinations,
    and an image carries the later roots of what its configuration composes.
    The boot of a Desktop with Streams loads Streams' destination names but
    none of the destinations' own modules, which their later roots' closures
    hold; a Desktop without Streams carries Desk's later root alone."""

    spec = config.image_spec(_read(tmp_path, CANONICAL))
    later = build_module.later_roots(spec.roots)
    assert later == (
        "tui/applets/desk/desk-account.f",
        "tui/applets/streams/post-destination.f",
        "tui/applets/streams/site-publish.f",
    )
    boot = set(build_module.dependency_closure(spec.roots))
    carried = set(build_module.dependency_closure(spec.roots + later)) - boot
    assert "tui/applets/streams/streams.f" in boot
    assert "tui/applets/streams/bluesky-destination.f" in boot
    assert "tui/applets/streams/site-destination.f" in boot
    assert "tui/applets/streams/site-publish.f" not in boot
    assert "tui/applets/streams/site-publish.f" in carried
    for module in POSTING_ONLY:
        assert module not in boot, module
        assert module in carried, module
    # The journey's image runs the scripted Agent provider, so nothing else
    # in its boot loads the KDOS TLS transport either.
    journey = config.image_spec(_read(tmp_path, CANONICAL), journey=True)
    journey_boot = set(build_module.dependency_closure(journey.roots))
    assert "net/transports/kdos-tls.f" not in journey_boot
    assert "tui/applets/streams/post-destination.f" in (
        set(build_module.dependency_closure(
            journey.roots + build_module.later_roots(journey.roots))) - journey_boot
    )
    pad = config.image_spec(_read(tmp_path, MINIMAL))
    assert build_module.later_roots(pad.roots) == ("tui/applets/desk/desk-account.f",)


def test_networked_build_composes_online_streams_while_journey_stays_offline(tmp_path):
    """A real networked build composes Streams with streams-online.f so bound
    feeds reach the machine's network, without pulling posting-only modules
    into boot; offline and journey builds stay on streams.f."""

    networked = CANONICAL.replace("enabled = false", "enabled = true")
    live = config.image_spec(_read(tmp_path, networked))
    assert "tui/applets/streams/streams-online.f" in live.roots
    assert "_boot-streams-desc STREAMS-ONLINE-ENTRY" in live.autoexec
    live_boot = set(build_module.dependency_closure(live.roots))
    for module in POSTING_ONLY:
        assert module not in live_boot, module
    # Even with network enabled in the file, a journey build uses offline
    # Streams with its recorded feed binding and never boots kdos-tls.f.
    journey = config.image_spec(_read(tmp_path, networked), journey=True)
    assert "tui/applets/streams/streams-online.f" not in journey.roots
    assert "_boot-streams-desc STREAMS-ENTRY" in journey.autoexec
    assert "net/transports/kdos-tls.f" not in set(
        build_module.dependency_closure(journey.roots)
    )


def test_the_agent_offers_its_providers_as_a_choice(tmp_path):
    """Several providers boot as a choice of their sources, in order, under
    the labels the run settings show; one boots its own source; the
    harness's Desktop keeps the scripted provider."""

    roots = desktop_roots(DESK_APPLETS, rich=True, providers=("anthropic", "openai"))
    assert roots[-2:] == ("tui/applets/agent/providers/anthropic/source.f",
                          "tui/applets/agent/providers/openai/source.f")
    boot = desktop_autoexec(DESK_APPLETS, rich=True, providers=("anthropic", "openai"))
    assert "APCH-SOURCE-NEW" in boot and "R> AGENT-SOURCE! ;" in boot
    assert boot.index('S" Anthropic" ANTHROPIC-SOURCE-NEW') < boot.index(
        'S" OpenAI" OPENAI-SOURCE-NEW')
    assert "SCRIPTED-SOURCE-NEW" not in boot
    one = desktop_autoexec(DESK_APPLETS, rich=True, providers=("anthropic",))
    assert "    ANTHROPIC-SOURCE-NEW 0<> ABORT" in one and "APCH-SOURCE-NEW" not in one
    assert "SCRIPTED-SOURCE-NEW 0<> ABORT" in desktop_autoexec(DESK_APPLETS, rich=True)
    assert desktop_roots(DESK_APPLETS)[-1] == "tui/applets/agent/providers/devtools/scripted.f"


def test_a_journey_build_runs_the_scripted_provider_and_recorded_networks(tmp_path):
    """A build for a journey composes the configuration's image as written
    but for two things: the Agent runs the scripted provider in place of
    the configuration's, and Streams starts with the recorded feed binding
    lent, Desk's account the recorded network, from files of the origin.
    A configuration without Streams lends no network, and one without the
    Agent names no provider."""

    desktop = _read(tmp_path, CANONICAL)
    spec = config.image_spec(desktop, journey=True)
    applets, files = journey_module.journey_applets(DESK_APPLETS)
    assert spec.roots == desktop_roots(DESK_APPLETS, rich=True, providers=("scripted",))
    assert spec.autoexec == desktop_autoexec(applets, rich=True, providers=("scripted",))
    assert spec.resources == desktop_resources(DESK_APPLETS)
    assert spec.initial_files == files
    lent = journey_module.STREAMS_RECORDED_INIT + journey_module.ACCOUNT_RECORDED_INIT
    assert spec.autoexec.count(lent) == 1
    # The binding is lent once Streams' descriptor is filled, before Desk
    # takes it, and its init then runs the one the entry gave.
    assert (spec.autoexec.index("_boot-streams-desc STREAMS-ENTRY\n")
            < spec.autoexec.index(lent)
            < spec.autoexec.index("_boot-streams-desc ACAT-F-ENABLED"))
    assert "_boot-sr-prior @ EXECUTE" in lent
    assert [path for path, _data in files] == [
        journey_module.STREAMS_RECORDED_FEED,
        journey_module.STREAMS_RECORDED_MODULE,
        journey_module.ACCOUNT_RECORDED_MODULE,
    ]
    assert files[0][1] == journey_module.STREAMS_RECORDED_FEED_SOURCE.read_bytes()
    assert b"STREAMS-RECORDED-BIND" in files[1][1] and b"ACCOUNT-RECORDED-NET" in files[2][1]
    # Built for use, the image is the configuration's alone.
    used = config.image_spec(desktop)
    assert used.initial_files == () and "STREAMS-RECORDED-BIND" not in used.autoexec
    assert "SCRIPTED-SOURCE-NEW" not in used.autoexec
    # Without Streams nothing reaches a network to record, and without the
    # Agent there is no provider to replace.
    pad = config.image_spec(_read(tmp_path, MINIMAL), journey=True)
    assert pad.initial_files == () and "RECORDED" not in pad.autoexec
    assert pad.roots == config.image_spec(_read(tmp_path, MINIMAL)).roots


def test_the_command_line_builds_for_a_journey_when_asked(tmp_path, monkeypatch):
    built = []
    monkeypatch.setattr(
        "toolchain.image.__main__.build",
        lambda configuration, image, **options: built.append(options))
    path = tmp_path / "configuration.toml"
    path.write_text(MINIMAL, encoding="utf-8")
    assert main(["build", str(path), str(tmp_path / "machine.img"), "--journey"]) == 0
    assert main(["build", str(path), str(tmp_path / "machine.img")]) == 0
    assert [options["journey"] for options in built] == [True, False]


def test_the_command_line_checks_a_file(tmp_path, capsys):
    path = tmp_path / "configuration.toml"
    path.write_text(MINIMAL, encoding="utf-8")
    assert main(["check", str(path)]) == 0
    checked = json.loads(capsys.readouterr().out)
    assert checked["entries"] == ["org.akashic.pad"]
    assert checked["sha256"] == config.read(path).sha256
    assert checked["folders_sha256"] == config._digest({})
    path.write_text(MINIMAL + "[sound]\n", encoding="utf-8")
    assert main(["check", str(path)]) == 1
    assert "unknown table sound" in capsys.readouterr().err


# The script runner's rows and the development script, which follows a
# feed over the samples place that DAYBOOK_PRACTICE below binds.
SCRIPT_PRACTICE = """
[[practice.resident]]
component = "org.akashic.practice.scripts"
roles = ["notice"]

[practice.dispatch]
sources = ["org.akashic.practice.scripts"]

[[practice.dispatch.handler]]
action = "practice.script.run"
component = "org.akashic.practice.scripts"

[[practice.lend]]
service = "org.akashic.practice.scripts-view"
component = "org.akashic.practice.scripts"

[[practice.script]]
name = "done"
label = "Done at once"
engine = "native"
code = "org.akashic.script.devtools.done"
steps = 1
calls = 1
changes = 1
time-ms = 1000
disclosure = 1024
backlog = 1

[[practice.script.trigger]]
feed = "test.samples.changes"
component = "org.test.owner"
binding = "samples"
kinds = ["added"]

[[practice.operation]]
component = "org.test.owner"
operation = "test.samples.changes"
effects = ["observe"]
result = "any"
scripts = ["done"]

[[practice.operation.scope]]
key = "place"
bindings = ["samples"]
"""


def test_a_practices_scripts_come_from_the_tools_catalog(tmp_path):
    """The reader takes the code id of each script the Practice names, and
    nothing else of its table, refuses one the tool does not ship, and the
    Desktop it composes loads the script runner and each script's module
    before Desk runs, and installs the runner's component in Desk; a
    Practice without scripts holds neither."""

    configuration = _read(tmp_path, MINIMAL + SCRIPT_PRACTICE)
    assert configuration.scripts == ("org.akashic.script.devtools.done",)
    assert config.summary(configuration)["scripts"] == ["org.akashic.script.devtools.done"]
    spec = config.image_spec(configuration)
    assert spec.roots[-2:] == (script_catalog.RUNNER_MODULE, "scripts/devtools/done.f")
    closure = build_module.dependency_closure(spec.roots)
    assert "scripts/devtools/done.f" in closure
    assert "runtime/scripts/runner.f" in closure
    assert (spec.autoexec.index("REQUIRE runtime/scripts/resident.f\n")
            < spec.autoexec.index("REQUIRE scripts/devtools/done.f\n")
            < spec.autoexec.index(f"{script_catalog.RUNNER_COMPONENT} DESK-QUEUE-COMPONENT\n")
            < spec.autoexec.index("_boot-desktop-session-entry"))
    plain = config.image_spec(_read(tmp_path, MINIMAL))
    assert plain.roots == spec.roots[:-2]
    assert "DESK-QUEUE-COMPONENT" not in plain.autoexec
    _refused(tmp_path, MINIMAL + SCRIPT_PRACTICE.replace(
        "org.akashic.script.devtools.done", "org.example.script"),
        r"practice.script\[0\].code names no script the image tool ships: "
        r"'org.example.script' \(the scripts are org.akashic.script.delivery-draft, "
        r"org.akashic.script.devtools.capture-note, "
        r"org.akashic.script.devtools.done, org.akashic.script.devtools.scripted, "
        r"org.akashic.script.study-concepts\)")


def test_the_enrollment_boot_loads_the_realize_modules_of_the_images_packages(tmp_path):
    """Each package whose main module, the one named after its folder, an
    image holds brings its realize module into the enrollment boot, and
    only those; the tool reads nothing of the Practice to choose them."""

    desktop = config.image_spec(_read(tmp_path, CANONICAL))
    modules = build_module.dependency_closure(desktop.roots)
    # The Desktop holds Daybook's and Streams' packages.  Of Library's it
    # holds only the pack size setting Desk reads, so Library's realize
    # module stays out.
    assert "tui/applets/library/pack-size-setting.f" in modules
    assert "tui/applets/library/library.f" not in modules
    assert enroll_module.realize_modules(modules) == (
        "tui/applets/daybook/realize.f",
        "tui/applets/streams/realize.f",
    )
    assert enroll_module.realize_modules(("tui/applets/pad/pad.f", "utils/string.f")) == ()
    # Library's main module brings Library's realize module, wherever it
    # stands among the image's modules, and so does the realize module
    # itself, which a check of an owner's realization may name.
    assert enroll_module.realize_modules((
        "tui/applets/library/pack-size-setting.f",
        "utils/string.f",
        "tui/applets/library/library.f",
    )) == ("tui/applets/library/realize.f",)
    assert enroll_module.realize_modules((
        "tui/applets/daybook/document-name.f",
        "tui/applets/daybook/realize.f",
    )) == ("tui/applets/daybook/realize.f",)
    spec = enroll_module.enrollment_spec(
        "", user_volume=True, update=False, realize=("tui/applets/daybook/realize.f",),
        scripts=("scripts/devtools/done.f",),
    )
    assert spec.roots[-3:] == (enroll_module.ENROLLMENT_MODULE, "tui/applets/daybook/realize.f",
                               "scripts/devtools/done.f")
    assert (
        spec.autoexec.index(f"REQUIRE {enroll_module.ENROLLMENT_MODULE}\n")
        < spec.autoexec.index("REQUIRE tui/applets/daybook/realize.f\n")
        < spec.autoexec.index("REQUIRE scripts/devtools/done.f\n")
        < spec.autoexec.index("_enroll-description")
    )


def _host_tools(folder: Path, version: str) -> Path:
    """FOLDER holding stand-ins for each e2fsprogs tool the profile needs,
    each reporting VERSION and a library of the same version."""

    folder.mkdir()
    from toolchain.image.ext4 import load_manifest

    for name in load_manifest()["authorities"]["e2fsprogs"]["required_tools"]:
        tool = folder / name
        tool.write_text(
            f"#!/bin/sh\necho '{name} {version} (5-Feb-2023)'\n"
            f"echo '\tUsing EXT2FS Library version {version}'\n"
        )
        tool.chmod(0o755)
    return folder


def test_the_host_check_names_the_e2fsprogs_a_build_would_use(tmp_path, monkeypatch, capsys):
    from toolchain.image import build as image_build

    monkeypatch.delenv("AKASHIC_E2FSPROGS_TOOL_DIR", raising=False)
    monkeypatch.setattr(image_build, "HOST_TOOL_FOLDERS", ())
    current = _host_tools(tmp_path / "current", "1.47.0")
    monkeypatch.setenv("PATH", f"{tmp_path / 'nothing'}{os.pathsep}{current}")
    assert main(["host"]) == 0
    found = json.loads(capsys.readouterr().out)["e2fsprogs"]
    assert found["mke2fs"]["path"] == str(current / "mke2fs")
    assert found["mke2fs"]["version"].startswith("mke2fs 1.47.0")

    old = _host_tools(tmp_path / "old", "1.46.5")
    monkeypatch.setenv("PATH", str(old))
    assert main(["host"]) == 1
    assert "is not e2fsprogs 1.47.0 or later" in capsys.readouterr().err

    monkeypatch.setenv("PATH", str(tmp_path / "nothing"))
    assert main(["host"]) == 1
    assert "needs e2fsprogs 1.47.0 or later" in capsys.readouterr().err


def _ext4_file(image: Path, path: str) -> bytes:
    """The bytes of the file at PATH on the ext4 volume IMAGE as its next
    mount sees it: the pinned e2fsck replays the journal into a copy, as a
    mount replays it, and the pinned debugfs reads the copy."""

    _manifest, environment, tools = build_module._system_volume_toolchain()
    with tempfile.TemporaryDirectory(prefix="akashic-volume-read-") as scratch:
        copy = Path(scratch) / "volume.img"
        shutil.copyfile(image, copy)
        subprocess.run(
            [tools["e2fsck"]["path"], "-fy", str(copy)],
            env=environment, capture_output=True, check=False,
        )
        found = subprocess.run(
            [tools["debugfs"]["path"], "-R", f"cat {path}", str(copy)],
            env=environment, capture_output=True, check=True,
        )
    return found.stdout


# Daybook's sample day, a folder of the user volume that the Practice binds,
# and the calendar it binds, whose seed imports that day: Daybook's realize
# word writes it as Daybook's document when the build enrolls the Practice.
DAY = b"# Daybook\n\n- [ ] 2026-11-03 | Water the plants\n"
DAYBOOK_PRACTICE = """
[[practice.entry]]
component = "org.akashic.daybook"

[[practice.binding]]
name = "samples"
label = "Samples"
volume = "user"
folder = "/samples"
access = "read-only"

[[practice.binding]]
name = "calendar"
label = "Calendar"
owner = "org.akashic.daybook"
component = "org.akashic.daybook"
import = "vfs://samples/days/day.md"
"""


def test_a_volume_copy_writes_only_the_blocks_that_hold_data(tmp_path):
    """The copy of the user volume a build hands the boot that records its
    token forms holds the volume's bytes, readable by the user's account
    alone, and leaves its zero blocks holes, as the volume's free space is."""

    source = tmp_path / "volume.img"
    data = bytes(range(256)) * 16
    with open(source, "wb") as volume:
        volume.write(data)
        volume.seek(4 << 20)
        volume.write(data)
        volume.truncate(8 << 20)
    copy = build_module._copy_private(source, tmp_path / "copy.img")
    assert copy.read_bytes() == source.read_bytes()
    assert stat.S_IMODE(copy.stat().st_mode) == 0o600
    assert copy.stat().st_blocks * 512 < 1 << 20


@pytest.mark.skipif(not PINNED, reason="needs the pinned e2fsprogs in AKASHIC_E2FSPROGS_TOOL_DIR")
def test_a_configuration_builds_its_volumes_and_manifest(tmp_path, capsys, monkeypatch):
    documents = tmp_path / "documents"
    documents.mkdir()
    (documents / "note.txt").write_bytes(b"a note\n")
    (tmp_path / "samples" / "days").mkdir(parents=True)
    (tmp_path / "samples" / "days" / "day.md").write_bytes(DAY)
    (tmp_path / "notes").mkdir()
    (tmp_path / "notes" / "readme.txt").write_bytes(b"shipped notes\n")
    path = tmp_path / "configuration.toml"
    path.write_text(
        MINIMAL + DAYBOOK_PRACTICE + SCRIPT_PRACTICE
        + "[volumes.user]\nsize-mib = 16\n"
        + _folder("user", "/documents", "documents")
        + _folder("user", "/samples", "samples")
        + _folder("system", "/notes", "notes")
        + "[network]\nenabled = true\nlocal-access = true\n"
        + "[viewer]\ncols = 120\n",
        encoding="utf-8",
    )
    built_from = tmp_path / "built-from.json"
    built_from.write_text(json.dumps({"components": {"akashic": "0" * 40}}))
    image = tmp_path / "machine" / "machine.img"
    # The build enrolls the Practice once, on the user volume it ships; the
    # boot that records the token forms boots a copy of that volume.
    enrolled = []
    real_enroll = enroll_module.enroll

    def counted_enroll(description, **options):
        enrolled.append(options.get("user_volume"))
        return real_enroll(description, **options)

    monkeypatch.setattr(enroll_module, "enroll", counted_enroll)
    assert main(["build", str(path), str(image), "--built-from", str(built_from)]) == 0
    assert enrolled == [user_image_path(image)]
    # The new user volume holds the configuration's Practice, which the
    # guest enrolled, its script among the rest; a rebuild that keeps the
    # volume finds it current, and one whose description changed brings it
    # to the new one, saying when a script asks for approval again.
    assert "  Practice: enrolled on the user volume; scripts: done new\n" in (
        capsys.readouterr().out)
    # The enrollment boot unmounted the user volume, which wrote its journal
    # home: the volume needs no recovery, checks clean as it is, and holds
    # the records where a reader from outside finds them.
    user = user_image_path(image)
    _manifest, environment, tools = build_module._system_volume_toolchain()
    header = subprocess.run(
        [str(Path(tools["e2fsck"]["path"]).with_name("dumpe2fs")), "-h", str(user)],
        env=environment, capture_output=True, text=True, check=True,
    ).stdout
    assert "needs_recovery" not in header
    assert subprocess.run(
        [tools["e2fsck"]["path"], "-fn", str(user)], env=environment, capture_output=True,
    ).returncode == 0
    assert subprocess.run(
        [tools["debugfs"]["path"], "-R", "cat /records/org.akashic.daybook/daybook.md",
         str(user)], env=environment, capture_output=True, check=True,
    ).stdout == DAY
    # The volumes' folders, and Daybook's document written from the seed.
    assert _ext4_file(user, "/documents/note.txt") == b"a note\n"
    assert _ext4_file(user, "/samples/days/day.md") == DAY
    assert _ext4_file(user, "/records/org.akashic.daybook/daybook.md") == DAY
    assert _ext4_file(image.with_name("machine-system.img"), "/notes/readme.txt") == (
        b"shipped notes\n"
    )
    assert main(["build", str(path), str(image)]) == 0
    assert "  Practice: current on the user volume" in capsys.readouterr().out
    # A rebuild that keeps the volume records with a copy of it as it was and
    # brings the volume itself to the description: one enrollment boot.
    assert enrolled == [user_image_path(image)] * 2
    path.write_text(path.read_text() + '[[practice.lend]]\nservice = "s"\ncomponent = "c"\n')
    assert main(["build", str(path), str(image)]) == 0
    assert "  Practice: updated on the user volume\n" in capsys.readouterr().out
    path.write_text(path.read_text().replace("backlog = 1\n", "backlog = 2\n"))
    assert main(["build", str(path), str(image)]) == 0
    assert "  Practice: updated on the user volume; scripts: done changed\n" in (
        capsys.readouterr().out)
    # A description the guest refuses fails the build with its reason, and
    # leaves the kept volume as it was.
    path.write_text(path.read_text() + '[[practice.lend]]\nservce = "s"\n')
    assert main(["build", str(path), str(image)]) == 1
    assert "practice.lend[2].servce: not a key of this table" in capsys.readouterr().err
    path.write_text(path.read_text().replace('[[practice.lend]]\nservce = "s"\n', ""))
    assert main(["build", str(path), str(image), "--built-from", str(built_from)]) == 0
    assert "  Practice: current on the user volume" in capsys.readouterr().out

    for volume in (image, settings_image_path(image), user_image_path(image),
                   image.with_name("machine-system.img"), session_manifest_path(image)):
        assert stat.S_IMODE(volume.stat().st_mode) == 0o600, volume
    manifest = json.loads(session_manifest_path(image).read_text())
    assert manifest["title"] == "Pad"
    assert manifest["backend"] == "simulator"
    assert manifest["viewer"] == {"cols": 120, "rows": 48, "font_size": 16}
    assert manifest["network"] == {"enabled": True, "local_access": True, "forward_port": None}
    assert manifest["storage"]["user"] == "machine-user.img"
    assert manifest["built_from"]["components"] == {"akashic": "0" * 40}
    assert manifest["built_from"]["configuration"]["sha256"] == config.read(path).sha256
    checked = config.summary(config.read(path))
    assert manifest["built_from"]["configuration"]["folders_sha256"] == checked["folders_sha256"]
    assert user_image_path(image).stat().st_size == 16 << 20

    from diskutil import MP64FS

    settings = MP64FS(bytearray(settings_image_path(image).read_bytes()))
    text = settings.read_file("system.toml").decode()
    assert tomllib.loads(text)["desk"]["network"]["local-access"] is True
    # With its network on, the machine brings its card's link up at boot,
    # and its boot loads the Practice's script.
    autoexec = MP64FS(bytearray(image.read_bytes())).read_file("autoexec.f").decode()
    assert f"REQUIRE networking.f\n{MEGAPAD_NETWORKING_LINK_LINE}\n" in autoexec
    assert "REQUIRE scripts/devtools/done.f\n" in autoexec
