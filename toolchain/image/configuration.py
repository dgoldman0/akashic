# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Configurations: what a machine runs, in one TOML file.

A configuration names the Practice the machine starts with, with the lenses
Desk opens in tiles and offers on its launcher, the Agent's providers, the
machine's memory and full cores, the user and system volumes, the viewer's
size, the network, and values for Desk's system settings.  read() checks a
file and returns its Configuration, image_spec() gives the build
description, and build() builds the volumes and the session manifest a
server runs them from.  write_settings() writes the settings volume again
with the address a run forwards Desk's web listener from.  host() checks
what a build needs from the computer.
The format is described in docs/image/configuration.md.  The harness never
imports this module.

The [practice] tables describe the Practice.  The reader takes from them
only the components of its lenses, practice.entry and practice.offer, to
choose the applets whose modules the image holds, and the code ids of its
scripts, practice.script's code, to choose the script modules it holds
(scripts.py), and hands the tables' text as the file holds it to the
build, whose enrollment boot gives it to the guest (enroll.py): the
guest's Practice code is the one reader and checker of a Practice's
description, and writes its lenses into the Practice's manifest and its
scripts into its policy.
"""

from __future__ import annotations

import hashlib
import re
import tomllib
from collections.abc import Mapping
from dataclasses import dataclass, replace
from pathlib import Path

from . import build as image_build
from . import scripts as script_catalog
from .build import COLD_SOURCE_CODEC_STORED, USER_VOLUME_DEFAULT_MIB, ImageSpec
from .desk import (
    ADJACENT_DESK_APPLETS,
    AGENT_PROVIDERS,
    DESK_APPLETS,
    DESK_SYSTEM_SETTINGS,
    desktop_autoexec,
    desktop_resources,
    desktop_roots,
)
from .journey import JOURNEY_PROVIDERS, journey_applets
from .megapad import AKASHIC_ROOT, MEGAPAD_ROOT, SOURCE_ROOT
from .rich import (
    DESKTOP_APT1_EXT_MEM_MIB,
    DESKTOP_APT1_RICH_TERMINAL,
    DESKTOP_APT1_XMEM_RESERVE_BYTES,
)

# The format this reader takes, which every file names.
FORMAT = 1

# Bounds matching akashic/utils/posix-tz.f (IEEE Std 1003.1 §8.3 + RFC 8536).
_TZ_STRING_MAX = 128
_TZ_NAME_MAX = 16


def _tz_digits(text: str, pos: int, max_digits: int) -> tuple[int, int, int]:
    """Read up to MAX_DIGITS ASCII digits at POS: (value, count, next_pos)."""

    value = 0
    count = 0
    n = len(text)
    while pos < n and count < max_digits and "0" <= text[pos] <= "9":
        value = value * 10 + (ord(text[pos]) - 48)
        count += 1
        pos += 1
    return value, count, pos


def _tz_clock(text: str, pos: int, hour_digits: int, max_hour: int) -> int | None:
    """Parse hh[:mm[:ss]] bounded by MAX_HOUR hours, returning next pos or None."""

    hours, count, pos = _tz_digits(text, pos, hour_digits)
    if count == 0:
        return None
    seconds = hours * 3600
    if pos < len(text) and text[pos] == ":":
        minutes, mcount, pos = _tz_digits(text, pos + 1, 2)
        if mcount != 2 or minutes >= 60:
            return None
        seconds += minutes * 60
        if pos < len(text) and text[pos] == ":":
            secs, scount, pos = _tz_digits(text, pos + 1, 2)
            if scount != 2 or secs >= 60:
                return None
            seconds += secs
    if seconds > max_hour * 3600:
        return None
    return pos


def _tz_signed_clock(text: str, pos: int, hour_digits: int, max_hour: int) -> int | None:
    if pos < len(text) and text[pos] in "+-":
        pos += 1
    return _tz_clock(text, pos, hour_digits, max_hour)


def _tz_name(text: str, pos: int) -> int | None:
    """Parse an unquoted or <...> quoted TZ name (3..16 bytes)."""

    n = len(text)
    if pos >= n:
        return None
    if text[pos] == "<":
        pos += 1
        start = pos
        while pos < n and (
            ("A" <= text[pos] <= "Z")
            or ("a" <= text[pos] <= "z")
            or ("0" <= text[pos] <= "9")
            or text[pos] in "+-"
        ):
            pos += 1
        length = pos - start
        if not (3 <= length <= _TZ_NAME_MAX) or pos >= n or text[pos] != ">":
            return None
        return pos + 1
    start = pos
    while pos < n and (("A" <= text[pos] <= "Z") or ("a" <= text[pos] <= "z")):
        pos += 1
    length = pos - start
    if not (3 <= length <= _TZ_NAME_MAX):
        return None
    return pos


def _tz_date(text: str, pos: int) -> int | None:
    """Parse Jn, n, or Mm.w.d with optional /time rule."""

    n = len(text)
    if pos >= n:
        return None
    if text[pos] == "J":
        day, count, pos = _tz_digits(text, pos + 1, 3)
        if count == 0 or not (1 <= day <= 365):
            return None
    elif text[pos] == "M":
        month, count, pos = _tz_digits(text, pos + 1, 2)
        if count == 0 or not (1 <= month <= 12) or pos >= n or text[pos] != ".":
            return None
        week, count, pos = _tz_digits(text, pos + 1, 1)
        if count == 0 or not (1 <= week <= 5) or pos >= n or text[pos] != ".":
            return None
        wday, count, pos = _tz_digits(text, pos + 1, 1)
        if count == 0 or not (0 <= wday <= 6):
            return None
    else:
        day, count, pos = _tz_digits(text, pos, 3)
        if count == 0 or not (0 <= day <= 365):
            return None
    if pos < n and text[pos] == "/":
        pos = _tz_signed_clock(text, pos + 1, 3, 167)
        if pos is None:
            return None
    return pos


def is_posix_tz(text: str) -> bool:
    """Whether TEXT is a POSIX TZ string accepted by utils/posix-tz.f."""

    if not isinstance(text, str) or not (1 <= len(text) <= _TZ_STRING_MAX):
        return False
    if not text.isascii():
        return False
    pos = _tz_name(text, 0)
    if pos is None:
        return False
    pos = _tz_signed_clock(text, pos, 2, 24)
    if pos is None:
        return False
    if pos == len(text):
        return True
    pos = _tz_name(text, pos)
    if pos is None:
        return False
    if pos < len(text) and text[pos] != ",":
        pos = _tz_signed_clock(text, pos, 2, 24)
        if pos is None:
            return False
    if pos >= len(text) or text[pos] != ",":
        return False
    pos = _tz_date(text, pos + 1)
    if pos is None or pos >= len(text) or text[pos] != ",":
        return False
    pos = _tz_date(text, pos + 1)
    return pos == len(text)


class ConfigurationError(ValueError):
    """A configuration that cannot be built, with what is wrong and where."""


# The applets an image can hold, by the component a Practice's lens names.
APPLETS = {
    applet.component: applet for applet in (*DESK_APPLETS, *ADJACENT_DESK_APPLETS)
}
# The Agent's providers a configuration can name (desk.py's
# AGENT_PROVIDERS).
PROVIDERS = tuple(AGENT_PROVIDERS)

# Components a folder's source may name, and the folder each resolves in.
COMPONENT_ROOTS = {"akashic": AKASHIC_ROOT, "megapad": MEGAPAD_ROOT}

# Values a configuration may leave out.
DEFAULT_MEMORY_MIB = DESKTOP_APT1_EXT_MEM_MIB
DEFAULT_CORES = 1
DEFAULT_VIEWER = {"cols": 160, "rows": 48, "font-size": 16}

# The rich Desktop's boot volume: room for its linked modules and samples,
# with a mebibyte kept free for what Desk writes as it starts.
DESKTOP_TOTAL_SECTORS = 65536
DESKTOP_MINIMUM_FREE_BYTES = 1 << 20
DESKTOP_SESSION_ENTRY = "_boot-desktop-session-entry"

# Each table's keys and their types.  [desk.*] tables are Desk's system
# settings, checked against the file Akashic ships (_desk_settings).
_TABLES: dict[str, dict[str, type]] = {
    "configuration": {"format": int, "title": str, "description": str},
    "agent": {"providers": list},
    "control": {"session": str},
    "machine": {"memory-mib": int, "cores": int},
    "volumes": {"user": dict, "system": dict},
    "volumes.user": {"size-mib": int, "folder": list},
    "volumes.system": {
        "keep-source": bool,
        "all-shipped-libraries": bool,
        "folder": list,
    },
    "volumes.folder": {"path": str, "from": str},
    "viewer": {"cols": int, "rows": int, "font-size": int},
    "network": {"enabled": bool, "local-access": bool, "forward": list},
    "network.forward": {"guest-port": int},
}
# The tables a file may hold.
_TOP_TABLES = ("configuration", "practice", "agent", "control", "machine", "volumes",
               "viewer", "network", "desk")
_REQUIRED = {"configuration": ("format", "title"), "volumes.folder": ("path", "from"),
             "network.forward": ("guest-port",)}

# The one address of the host a forward listens on, which a browser there
# names: the run gives Desk's web listener this host and the port it took.
FORWARD_HOST = "127.0.0.1"
_TYPE_NAMES = {bool: "a boolean", int: "a whole number", str: "a string",
               list: "an array", dict: "a table"}


@dataclass(frozen=True)
class Folder:
    """A folder a volume starts with: PATH, a folder of the volume from its
    root, holds the files of SOURCE, a folder of the host, at the same
    paths below it."""

    path: str
    source: Path


@dataclass(frozen=True)
class Configuration:
    """A checked configuration file."""

    path: Path
    sha256: str  # of the file's bytes
    title: str
    description: str
    entries: tuple[str, ...]  # the components Desk opens in tiles, in order
    offers: tuple[str, ...]  # the components Desk offers on its launcher
    scripts: tuple[str, ...]  # the code ids of the Practice's scripts, in order
    practice: bytes  # the [practice] tables' text, as the file holds it
    providers: tuple[str, ...]  # the Agent's, in the order it offers them
    control_session: str | None
    memory_mib: int  # MegaPad's external memory
    cores: int  # full cores
    user_mib: int
    user_folders: tuple[Folder, ...]  # copied into a new user volume
    system_folders: tuple[Folder, ...]  # copied onto every build's system volume
    keep_source: bool  # module source beside the token forms
    all_shipped_libraries: bool  # stage all Part 1d shipped libraries read-only
    viewer: Mapping[str, int]  # cols, rows and font-size
    network: bool
    local_access: bool
    forward_port: int | None  # the web listener's port, which a run forwards
    desk: Mapping[str, Mapping[str, object]]  # {table: {key: value}}


def _typed(value: object, kind: type, where: str) -> object:
    # TOML's booleans are Python ints; a whole number must not be one.
    if kind is int and (isinstance(value, bool) or not isinstance(value, int)):
        raise ConfigurationError(f"{where} must be {_TYPE_NAMES[int]}")
    if not isinstance(value, kind):
        raise ConfigurationError(f"{where} must be {_TYPE_NAMES[kind]}")
    return value


def _table(data: Mapping[str, object], name: str) -> dict[str, object]:
    """The table NAME of DATA, each key known and typed, the required ones
    present; empty when absent."""

    keys = _TABLES[name]
    unknown = sorted(data.keys() - keys.keys())
    if unknown:
        raise ConfigurationError(
            "unknown key " + ", ".join(f"{name}.{key}" for key in unknown)
        )
    missing = [key for key in _REQUIRED.get(name, ()) if key not in data]
    if missing:
        raise ConfigurationError(
            "missing key " + ", ".join(f"{name}.{key}" for key in missing)
        )
    return {key: _typed(value, keys[key], f"{name}.{key}") for key, value in data.items()}


def _positive(value: int, where: str) -> int:
    if value <= 0:
        raise ConfigurationError(f"{where} must be above zero")
    return value


def _component(component: object, where: str) -> str:
    if not isinstance(component, str):
        raise ConfigurationError(f"{where} must be {_TYPE_NAMES[str]}")
    if component not in APPLETS:
        raise ConfigurationError(
            f"{where} names no applet an image can hold: {component!r} "
            f"(the components are {', '.join(sorted(APPLETS))})"
        )
    return component


def _source(value: str, folder: Path, where: str) -> Path:
    """The host folder VALUE names: COMPONENT:PATH inside that component, or
    a path relative to the configuration's FOLDER."""

    component, colon, rest = value.partition(":")
    if colon and component in COMPONENT_ROOTS:
        path = COMPONENT_ROOTS[component] / rest
    elif colon and "/" not in component:
        raise ConfigurationError(
            f"{where} names no component: {component!r} "
            f"(the components are {', '.join(sorted(COMPONENT_ROOTS))})"
        )
    else:
        path = folder / value
    if not path.is_dir():
        raise ConfigurationError(f"{where} is not a folder: {path}")
    return path


# The user volume's folder the shipping form's records place, the home,
# stands over: the Practice's own, which only the guest's code writes.
_USER_HOME = image_build.USER_VOLUME_RECORDS[1]


def _volume_path(value: str, where: str) -> str:
    """VALUE as a folder of a volume: a path from its root, each name of it
    neither empty, . nor .., holding no white space, and not the root."""

    names = value.split("/")
    if (
        not value.startswith("/")
        or value == "/"
        or any(name in ("", ".", "..") for name in names[1:])
        or any(character.isspace() for character in value)
    ):
        raise ConfigurationError(
            f"{where} is not a folder of the volume: a path from its root, "
            f"such as /study/sources, not {value!r}"
        )
    return value


def _folders(volume: str, raw: object, folder: Path) -> tuple[Folder, ...]:
    """The [[volumes.VOLUME.folder]] tables RAW holds, each a folder of the
    volume and the host folder its files come from, no folder twice, and on
    the user volume none in the Practice's home."""

    if not isinstance(raw, list):
        raise ConfigurationError(f"volumes.{volume}.folder must be [[volumes.{volume}.folder]] tables")
    found: list[Folder] = []
    for index, row in enumerate(raw):
        where = f"volumes.{volume}.folder[{index}]"
        if not isinstance(row, dict):
            raise ConfigurationError(f"{where} must be {_TYPE_NAMES[dict]}")
        unknown = sorted(row.keys() - _TABLES["volumes.folder"].keys())
        if unknown:
            raise ConfigurationError("unknown key " + ", ".join(f"{where}.{key}" for key in unknown))
        missing = [key for key in _REQUIRED["volumes.folder"] if key not in row]
        if missing:
            raise ConfigurationError("missing key " + ", ".join(f"{where}.{key}" for key in missing))
        path = _volume_path(_typed(row["path"], str, f"{where}.path"), f"{where}.path")
        if volume == "user" and (path == _USER_HOME or path.startswith(_USER_HOME + "/")):
            raise ConfigurationError(
                f"{where}.path is in the Practice's home, {_USER_HOME}, which only "
                "the machine's own code writes"
            )
        if any(seen.path == path for seen in found):
            raise ConfigurationError(f"{where}.path names a folder twice: {path}")
        source = _source(_typed(row["from"], str, f"{where}.from"), folder, f"{where}.from")
        found.append(Folder(path, source))
    return tuple(found)


def _desk_settings() -> dict[str, dict[str, object]]:
    """Desk's system settings as Akashic ships them, {table: {key: value}}."""

    with (SOURCE_ROOT / DESK_SYSTEM_SETTINGS).open("rb") as source:
        return tomllib.load(source)["desk"]


def _desk(data: object) -> dict[str, dict[str, object]]:
    """The [desk.*] tables' values, each table and key one that Desk's
    system settings hold, of the same type.  Local access and the web
    listener belong to [network], which writes them for Desk too."""

    if not isinstance(data, dict):
        raise ConfigurationError("desk must be a table of tables")
    shipped = _desk_settings()
    values: dict[str, dict[str, object]] = {}
    for table, keys in data.items():
        where = f"desk.{table}"
        if table == "network":
            raise ConfigurationError(
                "desk.network is set through [network]: local-access there "
                "opens the network and tells Desk"
            )
        if table == "web":
            raise ConfigurationError(
                "desk.web is set through [[network.forward]]: its guest-port is "
                "the web listener's port, and each run writes the address it "
                "forwards from"
            )
        if table not in shipped or not isinstance(keys, dict):
            raise ConfigurationError(f"unknown table {where}")
        unknown = sorted(keys.keys() - shipped[table].keys())
        if unknown:
            raise ConfigurationError(
                "unknown key " + ", ".join(f"{where}.{key}" for key in unknown)
            )
        values[table] = {
            key: _typed(value, type(shipped[table][key]), f"{where}.{key}")
            for key, value in keys.items()
        }
        if table == "clock" and values[table].get("time-zone"):
            zone = values[table]["time-zone"]
            if not is_posix_tz(zone):
                raise ConfigurationError(
                    f"{where}.time-zone must be a POSIX TZ string "
                    f"(such as EST5EDT,M3.2.0,M11.1.0 or UTC0), not {zone!r}"
                )
    return values


def _forward(raw: object) -> int | None:
    """The guest port the [[network.forward]] table RAW names, or None when
    there is none.  The machine has one web listener, Desk's, so a
    configuration forwards one port."""

    if not isinstance(raw, list):
        raise ConfigurationError("network.forward must be [[network.forward]] tables")
    if not raw:
        return None
    if len(raw) > 1:
        raise ConfigurationError(
            "network.forward is given more than once: the machine has one web "
            "listener, so a configuration forwards one port"
        )
    where = "network.forward[0]"
    row = raw[0]
    if not isinstance(row, dict):
        raise ConfigurationError(f"{where} must be {_TYPE_NAMES[dict]}")
    unknown = sorted(row.keys() - _TABLES["network.forward"].keys())
    if unknown:
        raise ConfigurationError("unknown key " + ", ".join(f"{where}.{key}" for key in unknown))
    missing = [key for key in _REQUIRED["network.forward"] if key not in row]
    if missing:
        raise ConfigurationError("missing key " + ", ".join(f"{where}.{key}" for key in missing))
    port = _typed(row["guest-port"], int, f"{where}.guest-port")
    if not 1 <= port <= 65535:
        raise ConfigurationError(f"{where}.guest-port must be 1 to 65535")
    return port


# A table header: [name] or [[name]], with a comment after it or none.
_HEADER = re.compile(r"^\s*\[(\[?)\s*([^\[\]]+?)\s*\](\]?)\s*(#.*)?$")


def _practice_text(text: str, data: Mapping[str, object]) -> str:
    """The text of TEXT's [practice] tables as the file holds them: each
    header whose name is practice or begins practice., with every line up to
    the next header.  The text must read as the same tables the whole file
    holds under practice, which it does unless a table is split across the
    file in a way only a whole reading joins."""

    kept: list[str] = []
    within = False
    for line in text.splitlines(keepends=True):
        header = _HEADER.match(line)
        if header and bool(header.group(1)) == bool(header.group(3)):
            name = header.group(2)
            within = name == "practice" or name.startswith("practice.")
        if within:
            kept.append(line)
    practice = "".join(kept)
    try:
        read_back = tomllib.loads(practice)
    except tomllib.TOMLDecodeError as error:
        raise ConfigurationError(
            f"the [practice] tables do not read on their own: {error}"
        ) from None
    expected = {"practice": data["practice"]} if "practice" in data else {}
    if read_back != expected:
        raise ConfigurationError(
            "the [practice] tables must stand as tables of their own, each "
            "headed [practice...] or [[practice...]]"
        )
    return practice


def read(path: Path) -> Configuration:
    """The configuration in the TOML file at PATH, checked."""

    path = Path(path).resolve()
    try:
        raw = path.read_bytes()
        data = tomllib.loads(raw.decode("utf-8"))
    except (OSError, UnicodeDecodeError, tomllib.TOMLDecodeError) as error:
        raise ConfigurationError(f"{path}: {error}") from error
    try:
        return _check(path, raw, data)
    except ConfigurationError as error:
        raise ConfigurationError(f"{path}: {error}") from None


def _lenses(practice: Mapping[str, object], kind: str) -> list[str]:
    """The components of the Practice's KIND lenses, entry or offer, each a
    component an applet the image can hold declares.  The guest checks the
    rest of each row."""

    raw = practice.get(kind, [])
    if not isinstance(raw, list):
        raise ConfigurationError(f"practice.{kind} must be [[practice.{kind}]] tables")
    components = []
    for index, lens in enumerate(raw):
        where = f"practice.{kind}[{index}]"
        if not isinstance(lens, dict):
            raise ConfigurationError(f"{where} must be {_TYPE_NAMES[dict]}")
        if "component" not in lens:
            raise ConfigurationError(f"missing key {where}.component")
        components.append(_component(lens["component"], f"{where}.component"))
    return components


def _scripts(practice: Mapping[str, object]) -> tuple[str, ...]:
    """The code ids the Practice's scripts name, each once, each one of the
    scripts the image tool ships (scripts.py), whose modules the image
    holds.  The guest checks the rest of each row, and refuses a row with
    no code."""

    raw = practice.get("script", [])
    if not isinstance(raw, list):
        raise ConfigurationError("practice.script must be [[practice.script]] tables")
    for index, row in enumerate(raw):
        code = row.get("code") if isinstance(row, dict) else None
        if isinstance(code, str) and code not in script_catalog.SHIPPED_SCRIPTS:
            raise ConfigurationError(
                f"practice.script[{index}].code names no script the image tool ships: "
                f"{code!r} (the scripts are {', '.join(sorted(script_catalog.SHIPPED_SCRIPTS))})"
            )
    return script_catalog.codes(practice)


def _check(path: Path, raw: bytes, data: dict[str, object]) -> Configuration:
    unknown = sorted(data.keys() - set(_TOP_TABLES))
    if unknown:
        raise ConfigurationError("unknown table " + ", ".join(unknown))
    for name in ("configuration", "practice", "agent", "control", "machine", "volumes",
                 "viewer", "network"):
        if name in data and not isinstance(data[name], dict):
            raise ConfigurationError(f"{name} must be {_TYPE_NAMES[dict]}")
    configuration = _table(data.get("configuration", {}), "configuration")
    if configuration["format"] != FORMAT:
        raise ConfigurationError(
            f"configuration.format is {configuration['format']}; this reader "
            f"takes format {FORMAT}"
        )

    entries = _lenses(data.get("practice", {}), "entry")
    offers = _lenses(data.get("practice", {}), "offer")
    scripts = _scripts(data.get("practice", {}))
    practice = _practice_text(raw.decode("utf-8"), data)
    named = entries + offers
    twice = sorted({name for name in named if named.count(name) > 1})
    if twice:
        raise ConfigurationError("practice names twice: " + ", ".join(twice))
    if not entries:
        raise ConfigurationError("practice opens no applet: add a [[practice.entry]]")

    control_session = _table(data.get("control", {}), "control").get("session")
    if control_session is not None:
        if control_session != "forth-uroko":
            raise ConfigurationError("control.session must be forth-uroko")
        if "org.akashic.control" not in named:
            raise ConfigurationError("control.session needs a Control entry or offer")

    agent = _table(data.get("agent", {}), "agent")
    providers = tuple(agent.get("providers", ()))
    if any(APPLETS[component].name == "agent" for component in named):
        if not providers:
            raise ConfigurationError("the Agent needs [agent] providers")
        for index, name in enumerate(providers):
            if name not in PROVIDERS:
                raise ConfigurationError(
                    f"agent.providers[{index}] {name!r} is not one of {', '.join(PROVIDERS)}"
                )
        twice = sorted({name for name in providers if providers.count(name) > 1})
        if twice:
            raise ConfigurationError("agent.providers names twice: " + ", ".join(twice))
    elif "agent" in data:
        raise ConfigurationError("[agent] is for the Agent, which practice does not name")

    machine = _table(data.get("machine", {}), "machine")
    memory_mib = _positive(machine.get("memory-mib", DEFAULT_MEMORY_MIB), "machine.memory-mib")
    cores = machine.get("cores", DEFAULT_CORES)
    if not 1 <= cores <= 4:
        raise ConfigurationError("machine.cores must be 1 to 4")

    volumes = _table(data.get("volumes", {}), "volumes")
    user = _table(volumes.get("user", {}), "volumes.user")
    system = _table(volumes.get("system", {}), "volumes.system")
    user_mib = _positive(user.get("size-mib", USER_VOLUME_DEFAULT_MIB), "volumes.user.size-mib")
    user_folders = _folders("user", user.get("folder", []), path.parent)
    system_folders = _folders("system", system.get("folder", []), path.parent)

    viewer = dict(DEFAULT_VIEWER)
    viewer.update(_table(data.get("viewer", {}), "viewer"))
    for key, value in viewer.items():
        _positive(value, f"viewer.{key}")

    network = _table(data.get("network", {}), "network")
    enabled = network.get("enabled", False)
    local_access = network.get("local-access", False)
    if local_access and not enabled:
        raise ConfigurationError("network.local-access needs network.enabled = true")
    forward_port = _forward(network.get("forward", []))
    if forward_port is not None and not enabled:
        raise ConfigurationError("network.forward needs network.enabled = true")

    return Configuration(
        path=path,
        sha256=hashlib.sha256(raw).hexdigest(),
        title=configuration["title"],
        description=configuration.get("description", ""),
        entries=tuple(entries),
        offers=tuple(offers),
        scripts=scripts,
        practice=practice.encode("utf-8"),
        providers=providers,
        control_session=control_session,
        memory_mib=memory_mib,
        cores=cores,
        user_mib=user_mib,
        user_folders=user_folders,
        system_folders=system_folders,
        keep_source=system.get("keep-source", False),
        all_shipped_libraries=system.get("all-shipped-libraries", False),
        viewer=viewer,
        network=enabled,
        local_access=local_access,
        forward_port=forward_port,
        desk=_desk(data.get("desk", {})),
    )


def summary(configuration: Configuration) -> dict[str, object]:
    """What CONFIGURATION says, as JSON-ready values, with the digests a
    build records in its manifest's built_from, so a caller can tell whether
    a build is current."""

    return {
        "path": str(configuration.path),
        "sha256": configuration.sha256,
        "folders_sha256": _digest(folder_files(configuration)),
        "title": configuration.title,
        "description": configuration.description,
        "entries": list(configuration.entries),
        "offers": list(configuration.offers),
        "scripts": list(configuration.scripts),
        "providers": list(configuration.providers),
        "control_session": configuration.control_session,
        "memory_mib": configuration.memory_mib,
        "cores": configuration.cores,
        "user_mib": configuration.user_mib,
        "folders": {
            volume: [{"path": seed.path, "from": str(seed.source)} for seed in seeds]
            for volume, seeds in (("user", configuration.user_folders),
                                  ("system", configuration.system_folders))
        },
        "keep_source": configuration.keep_source,
        "all_shipped_libraries": configuration.all_shipped_libraries,
        "viewer": dict(configuration.viewer),
        "network": configuration.network,
        "local_access": configuration.local_access,
        "forward_port": configuration.forward_port,
        "desk": {table: dict(keys) for table, keys in configuration.desk.items()},
    }


# Streams' online composition when a networked configuration is built for
# real use (not a journey): binds KDOS TLS leases for RSS/Atom feeds and the
# public Bluesky transport, while offline and journey builds keep streams.f.
STREAMS_ONLINE_MODULE = "tui/applets/streams/streams-online.f"
STREAMS_ONLINE_ENTRY = "STREAMS-ONLINE-ENTRY"


def online_applets(applets: tuple[DeskApplet, ...]) -> tuple[DeskApplet, ...]:
    """APPLETS for a real networked build: Streams uses its explicit online
    composition so bound feeds and public reads reach the machine's network."""

    return tuple(
        replace(applet, module=STREAMS_ONLINE_MODULE, entry=STREAMS_ONLINE_ENTRY)
        if applet.name == "streams"
        else applet
        for applet in applets
    )


def image_spec(configuration: Configuration, *, journey: bool = False) -> ImageSpec:
    """The rich Desktop that CONFIGURATION describes: Desk holding the
    applets its Practice's lenses name, entries first, which the Practice
    then opens in tiles, in order, and offers on the launcher, and the
    modules of the scripts its Practice names, which its boot loads before
    Desk runs.  The system volume carries the later roots its modules
    declare, such as Desk's Bluesky account part and, with Streams,
    Streams' Bluesky destination, which load the first time they are used,
    as in the Desktop's own image (build's later_roots).  For a JOURNEY its
    Agent runs the scripted provider, and Streams and Desk's Bluesky account
    reach recorded networks (journey.py)."""

    applets = (
        *(APPLETS[component] for component in configuration.entries),
        *(APPLETS[component] for component in configuration.offers),
    )
    if configuration.control_session == "forth-uroko":
        applets = tuple(
            replace(applet, module="tui/applets/control/forth.f", entry="CONTROL-FORTH-ENTRY")
            if applet.name == "control" else applet
            for applet in applets
        )
    providers = configuration.providers
    scripts = script_catalog.modules(configuration.scripts)
    initial_files: tuple[tuple[str, bytes], ...] = ()
    if journey:
        applets, initial_files = journey_applets(applets)
        providers = JOURNEY_PROVIDERS if providers else ()
    elif configuration.network:
        applets = online_applets(applets)
    return ImageSpec(
        roots=desktop_roots(applets, rich=True, providers=providers, scripts=scripts),
        resources=desktop_resources(applets),
        autoexec=desktop_autoexec(applets, rich=True, providers=providers, scripts=scripts),
        initial_files=initial_files,
        linked=True,
        cold_source_codec=COLD_SOURCE_CODEC_STORED,
        total_sectors=DESKTOP_TOTAL_SECTORS,
        minimum_free_bytes=DESKTOP_MINIMUM_FREE_BYTES,
        settings_files=(DESK_SYSTEM_SETTINGS,),
        practice=configuration.practice,
        rich_terminal=DESKTOP_APT1_RICH_TERMINAL,
        rich_boot_progress=True,
        default_ext_mem_mib=configuration.memory_mib,
        general_xmem_reserve_bytes=DESKTOP_APT1_XMEM_RESERVE_BYTES,
        session_entry=DESKTOP_SESSION_ENTRY,
        full_cores=configuration.cores,
    )


def _seed_files(seeds: tuple[Folder, ...], where: Path) -> dict[str, bytes]:
    """The files SEEDS start their folders with, by their paths on the
    volume from its root, without the leading slash: each regular file below
    each seed's source, at its path below the seed's folder."""

    found: dict[str, bytes] = {}
    for seed in seeds:
        for path in sorted(seed.source.rglob("*")):
            if not path.is_file():
                continue
            relative = path.relative_to(seed.source).as_posix()
            if any(character.isspace() for character in relative):
                raise ConfigurationError(
                    f"{where}: {seed.source} holds a file whose path holds white "
                    f"space, which a volume's writer does not take: {relative!r}"
                )
            target = f"{seed.path.strip('/')}/{relative}"
            if target in found:
                raise ConfigurationError(f"{where}: two folders give the file /{target}")
            found[target] = path.read_bytes()
    return found


def folder_files(configuration: Configuration, volume: str | None = None) -> dict[str, bytes]:
    """The files CONFIGURATION's folders start with on VOLUME, user or
    system, or on both when VOLUME is None, by their paths from the volume's
    root without the leading slash (system paths after user ones)."""

    seeds = {"user": configuration.user_folders, "system": configuration.system_folders}
    if volume is not None:
        return _seed_files(seeds[volume], configuration.path)
    return {
        **{f"user:{name}": data for name, data in _seed_files(seeds["user"], configuration.path).items()},
        **{f"system:{name}": data for name, data in _seed_files(seeds["system"], configuration.path).items()},
    }


def settings_values(
    configuration: Configuration,
    *,
    host_port: int | None = None,
    time_zone: str | None = None,
) -> dict[str, dict[str, dict[str, object]]]:
    """The values CONFIGURATION gives Desk's system settings, local access
    among them, by settings file and table.  With HOST_PORT, the port of the
    host's 127.0.0.1 a run forwards to the configuration's forwarded port,
    they open Desk's web listener on that port, for requests that name the
    address a browser on the host reaches it at; without it, as when the
    volumes are built, no listener opens, since only a run knows the
    address.  With TIME_ZONE, a POSIX TZ string from the host, they seed
    [desk.clock] time-zone unless the configuration already pinned one."""

    tables = {f"desk.{table}": dict(keys) for table, keys in configuration.desk.items()}
    tables["desk.network"] = {"local-access": configuration.local_access}
    if host_port is not None:
        if configuration.forward_port is None:
            raise ConfigurationError(
                f"{configuration.path} forwards no port, so a run gives it no host port"
            )
        if not 1 <= host_port <= 65535:
            raise ConfigurationError(f"a host port is 1 to 65535, not {host_port}")
        tables["desk.web"] = {
            "listen-port": configuration.forward_port,
            "authority": f"{FORWARD_HOST}:{host_port}",
        }
    if time_zone is not None:
        if not is_posix_tz(time_zone):
            raise ConfigurationError(
                f"time zone must be a POSIX TZ string, not {time_zone!r}"
            )
        if not tables.get("desk.clock", {}).get("time-zone"):
            tables.setdefault("desk.clock", {})["time-zone"] = time_zone
    return {DESK_SYSTEM_SETTINGS: tables}


def write_settings(configuration: Configuration, target: Path, *,
                   host_port: int | None = None,
                   time_zone: str | None = None) -> Path:
    """Write the settings volume of CONFIGURATION's machine, whose boot
    image is TARGET, as its build writes it, with HOST_PORT and TIME_ZONE
    as settings_values takes them: a run writes it before the machine
    starts, seeding the host's local time zone unless the configuration
    pins one and opening the web listener when the run forwards a port.
    The volume is the host's to write, since the machine never writes it."""

    return image_build._build_settings_image(
        image_spec(configuration), Path(target),
        values=settings_values(configuration, host_port=host_port, time_zone=time_zone),
    )


def _digest(files: Mapping[str, bytes]) -> str:
    identity = hashlib.sha256()
    for name in sorted(files):
        identity.update(f"{name}\0{hashlib.sha256(files[name]).hexdigest()}\n".encode())
    return identity.hexdigest()


def host() -> dict[str, object]:
    """What a build needs from this computer, as a build finds it: the
    e2fsprogs tools that make the ext4 volumes, each with its path and the
    version it reports.  Tools that are missing, older than the profile's
    minimum or not linked to their own library raise ConfigurationError
    saying so."""

    try:
        _manifest, _environment, tools = image_build._system_volume_toolchain()
    except RuntimeError as error:
        raise ConfigurationError(str(error)) from None
    return {
        "e2fsprogs": {
            name: {"path": found["path"], "version": found["version"]}
            for name, found in tools.items()
        }
    }


def build(
    configuration: Configuration,
    target: Path,
    *,
    fresh_user_volume: bool = False,
    built_from: Mapping[str, object] | None = None,
    journey: bool = False,
) -> Path:
    """Build CONFIGURATION's volumes, the boot image at TARGET and the
    others beside it, in the shipping form, with its session manifest.  A
    user volume that is there is kept unless FRESH_USER_VOLUME asks for a
    new one.  A new user volume gets the configuration's Practice, and a
    kept one is brought to it; the guest's refusal of the [practice] tables
    raises ConfigurationError with its reason.  BUILT_FROM, what the caller
    built from, such as its components' commits, goes into the manifest
    with the configuration's own digests.  A machine with its network on
    brings the link up at boot.  The build opens no web listener, since the
    address a run forwards it from is the run's to choose (write_settings).
    A build for a JOURNEY composes the image a journey drives (image_spec),
    and its manifest's built_from says so."""

    from .enroll import EnrollmentError

    user_files = folder_files(configuration, "user")
    system_files = folder_files(configuration, "system")
    try:
        return image_build.build(
            image_spec(configuration, journey=journey),
            target,
            name=configuration.title,
            backend="simulator",
            user_folders=user_files,
            system_folders=system_files,
            settings_values=settings_values(configuration),
            system_volume=True,
            token_modules=True,
            keep_module_source=configuration.keep_source,
            all_shipped_libraries=configuration.all_shipped_libraries,
            user_volume=True,
            user_volume_mib=configuration.user_mib,
            fresh_user_volume=fresh_user_volume,
            network=configuration.network,
            session_manifest=True,
            built_from={
                **(built_from or {}),
                "configuration": {
                    "path": str(configuration.path),
                    "sha256": configuration.sha256,
                    "folders_sha256": _digest(folder_files(configuration)),
                },
                **({"journey": True} if journey else {}),
            },
            session_facts={
                "title": configuration.title,
                "description": configuration.description,
                "viewer": {
                    "cols": configuration.viewer["cols"],
                    "rows": configuration.viewer["rows"],
                    "font_size": configuration.viewer["font-size"],
                },
                "network": {
                    "enabled": configuration.network,
                    "local_access": configuration.local_access,
                    "forward_port": configuration.forward_port,
                },
            },
        )
    except EnrollmentError as error:
        raise ConfigurationError(f"{configuration.path}: [practice]: {error}") from None
