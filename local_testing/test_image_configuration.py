"""Configurations for the image tool (toolchain/image/configuration.py): the
reader's checks, the [practice] tables it hands to the guest as the file
holds them, the Desktop it composes, and a build into volumes and a session
manifest whose user volume holds the configuration's Practice.  The tests
import the tool, never the harness."""

from __future__ import annotations

import json
import os
import stat
import sys
import tomllib
from pathlib import Path

import pytest

from akashic_path import AKASHIC_ROOT  # noqa: E402  (also puts the root on the path)

from toolchain.image import configuration as config  # noqa: E402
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
documents = "akashic:assets/samples/desktop"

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
    assert desktop.documents == AKASHIC_ROOT / "assets" / "samples" / "desktop"
    assert not desktop.keep_source and not desktop.network and not desktop.local_access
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
    assert pad.entries == ("org.akashic.pad",) and pad.offers == ()
    assert pad.providers == () and pad.documents is None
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


def test_documents_resolve_in_a_component_or_beside_the_file(tmp_path):
    beside = tmp_path / "mine"
    beside.mkdir()
    (beside / "note.txt").write_bytes(b"mine\n")
    local = _read(tmp_path, MINIMAL + '[volumes.user]\ndocuments = "mine"\n')
    assert local.documents == beside
    assert config.documents(local) == {"note.txt": b"mine\n"}
    _refused(tmp_path, MINIMAL + '[volumes.user]\ndocuments = "absent"\n', "is not a folder")
    _refused(tmp_path, MINIMAL + '[volumes.user]\ndocuments = "lm2:samples"\n', "names no component")
    (beside / "folder").mkdir()
    with pytest.raises(config.ConfigurationError, match="holds a folder"):
        config.documents(local)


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


def test_the_command_line_checks_a_file(tmp_path, capsys):
    path = tmp_path / "configuration.toml"
    path.write_text(MINIMAL, encoding="utf-8")
    assert main(["check", str(path)]) == 0
    checked = json.loads(capsys.readouterr().out)
    assert checked["entries"] == ["org.akashic.pad"]
    assert checked["sha256"] == config.read(path).sha256
    assert checked["documents_sha256"] == config._digest({})
    path.write_text(MINIMAL + "[sound]\n", encoding="utf-8")
    assert main(["check", str(path)]) == 1
    assert "unknown table sound" in capsys.readouterr().err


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


@pytest.mark.skipif(not PINNED, reason="needs the pinned e2fsprogs in AKASHIC_E2FSPROGS_TOOL_DIR")
def test_a_configuration_builds_its_volumes_and_manifest(tmp_path, capsys):
    documents = tmp_path / "documents"
    documents.mkdir()
    (documents / "note.txt").write_bytes(b"a note\n")
    path = tmp_path / "configuration.toml"
    path.write_text(
        MINIMAL
        + '[volumes.user]\nsize-mib = 16\ndocuments = "documents"\n'
        + "[network]\nenabled = true\nlocal-access = true\n"
        + "[viewer]\ncols = 120\n",
        encoding="utf-8",
    )
    built_from = tmp_path / "built-from.json"
    built_from.write_text(json.dumps({"components": {"akashic": "0" * 40}}))
    image = tmp_path / "machine" / "machine.img"
    assert main(["build", str(path), str(image), "--built-from", str(built_from)]) == 0
    # The new user volume holds the configuration's Practice, which the
    # guest enrolled; a rebuild that keeps the volume finds it current, and
    # one whose description changed brings it to the new one.
    assert "  Practice: enrolled on the user volume" in capsys.readouterr().out
    assert main(["build", str(path), str(image)]) == 0
    assert "  Practice: current on the user volume" in capsys.readouterr().out
    path.write_text(path.read_text() + '[[practice.lend]]\nservice = "s"\ncomponent = "c"\n')
    assert main(["build", str(path), str(image)]) == 0
    assert "  Practice: updated on the user volume" in capsys.readouterr().out
    # A description the guest refuses fails the build with its reason, and
    # leaves the kept volume as it was.
    path.write_text(path.read_text() + '[[practice.lend]]\nservce = "s"\n')
    assert main(["build", str(path), str(image)]) == 1
    assert "practice.lend[1].servce: not a key of this table" in capsys.readouterr().err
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
    assert manifest["network"] == {"enabled": True, "local_access": True}
    assert manifest["storage"]["user"] == "machine-user.img"
    assert manifest["built_from"]["components"] == {"akashic": "0" * 40}
    assert manifest["built_from"]["configuration"]["sha256"] == config.read(path).sha256
    checked = config.summary(config.read(path))
    assert manifest["built_from"]["configuration"]["documents_sha256"] == checked["documents_sha256"]
    assert user_image_path(image).stat().st_size == 16 << 20

    from diskutil import MP64FS

    settings = MP64FS(bytearray(settings_image_path(image).read_bytes()))
    text = settings.read_file("system.toml").decode()
    assert tomllib.loads(text)["desk"]["network"]["local-access"] is True
    # With its network on, the machine brings its card's link up at boot.
    autoexec = MP64FS(bytearray(image.read_bytes())).read_file("autoexec.f").decode()
    assert f"REQUIRE networking.f\n{MEGAPAD_NETWORKING_LINK_LINE}\n" in autoexec
