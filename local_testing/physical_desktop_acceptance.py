#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Run the canonical physical Desktop journey under resource and source guards.

The supervisor starts one fresh process group running
`akashic_tui.py accept --backend simulator` with the native semantic executor;
--backend hybrid runs the same journey in MegaPad's hybrid mode instead.
It stops the group at the 900-second watchdog or at 3.5 GiB aggregate RSS. It
binds the run to clean Akashic and MegaPad trees, the viewer font, and the
native extension, and rejects source changes made during the run. The journey
itself is the unmodified canonical one in `rich_terminal_desktop_acceptance.py`.
This creates its own server and window; it never attaches to an existing viewer.

With --applet NAME it instead runs Desk holding only that applet, with the
applet's journey from `rich_terminal_applet_journeys.py`, to check work on
one applet before the canonical journey runs across all of them.  That is a
development check, so the trees need not be clean; their state, including a
digest of uncommitted changes, is recorded and must not change during the run.

With --cores N the simulated machine has N full cores, as many as MegaPad's
simulator admits, where the profile's machine has one; the hybrid backend
runs one, and akashic_tui refuses any other shape.  Desk lends its
sandbox jobs to the other cores (tui/applets/desk/desk.f's
SBOX-JOB-OTHER-CORES), and the run's final-guest-diagnostics.json records
each core's state and semantic steps from the server's status.

With --terminal-link-pace BYTES_PER_SECOND:FRAME_US the hosted terminal takes
the guest's bytes no faster than that rate, as a real serial link would, so a
run can see frames keep going while a picture uploads.

With --screen-profile the simulator also records what each PRESENT carries
and the guest words each step runs under, in the evidence's screen-profile
directory, which local_testing/screen_change_profile.py reads.  With --shadow-check
the image turns on the shadow check of the rich frame's shortcuts at boot
(tui/rich-terminal/frame-shadow.f): each shortcut also runs its full path
and compares, and the run fails on any difference, or when the check was
not on after all.  With --every-frame-checks the image turns every check
on at boot, once Desk has loaded (tui/check-mode.f), and the run fails when
they were not on after all.  With --safe-mode it boots in safe mode, and
with --settings-safe-mode the settings disk's system settings ask for it;
either way the run fails when the guest did not report safe mode for that
reason, or no frame showed the notice that says so.  Without either, it
fails when the guest reports safe mode on.

The image is the Desktop's shipping form unless --linked asks for the
linked form.  The shipping form is three parts, each an option of its own:
the modules in their token forms (--token-modules) on an ext4 system volume
(--system-volume), and the user volume with the shipping form's places
(--user-volume).  The build needs the pinned e2fsprogs that
AKASHIC_E2FSPROGS_TOOL_DIR names.  With --linked the modules are linked
chunks on the boot volume, with one place over it, and each of the three
options adds its part to that form.

With --system-volume the Desktop's modules are plain files on an ext4 system
volume, built beside the boot image and attached as the third storage unit,
and the boot mounts that volume and loads them from it
(utils/fs/system-volume.f).  The journey is the same one.

With --user-volume the build also writes a fresh ext4 user volume of
--user-volume-mib MiB (64 by default) beside the boot image, attached as the
fourth storage unit, and the boot mounts it and declares the shipping form's
places: documents and records on it, records the home, and a read-only origin
(utils/fs/user-volume.f).  Every sample the journeys work with is a
document there.  The canonical journey and File Explorer's and Pad's follow
those places, and the latter two work across them.  Once the run ends, the
pinned e2fsck replays the user volume's journal into a copy of its image, as
the next mount would, and must then pass the copy without changing it, and
after a journey that passed, each file the journey leaves on the volume must
hold the bytes it should
(rich_terminal_desktop_acceptance.DESKTOP_USER_VOLUME_FILES and
rich_terminal_applet_journeys.USER_VOLUME_FILES), as the pinned debugfs
reads them; the record of these checks is user-volume-check.json beside the
evidence.

With --token-modules the image is first built and booted from source in the
simulator, which records what the interpreter does with each source file,
and the Desktop then loads those files from their token forms (MegaPad's
docs/token-modules-proposal-2026-11-11.md).  A system volume then holds
token files and no source; --keep-module-source writes each module's source
beside its token file as well.  The journey is the same one.

With --through-command FANTASY_ENGINE the journey runs on a configuration
that fantasy-engine ships, the Desktop unless --configuration names another
that has a journey (COMMAND_JOURNEYS), built and served by the
fantasy-engine command of that checkout: the child makes a configuration of
its own from the shipped one, with the journey's terminal size, runs it
with `run --no-viewer --debug-access`, and drives the configuration's
journey on the socket the command names.  With --journey-build the command
builds it as a journey drives it (`run --journey`): the Agent runs the
scripted provider in place of the configuration's providers, and Streams
and Desk's Bluesky account reach recorded networks
(toolchain/image/journey.py), so a journey needs neither a network nor a
key.
The command builds the shipping form, so the form's options and the other
build and server options do not apply.  In release mode, the default, the
command builds from the components at the commits its lock file records
(--components, or the checkout's components.toml), and the child runs this
journey from the assembled Akashic, so the evidence is bound to the lock
file's digest and the commits the session manifest records, and no git
runs.  With --workspace DIR the command uses that workspace's checkouts as
they stand, which must be committed, and the evidence binds them as the
ordinary journey does.  The configuration's folder, user volume included,
is in the artifact's data folder, and the user volume is checked as above.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import resource
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import tomllib

WATCHDOG_SECONDS = 900
RSS_STOP_BYTES = 3584 * 1024**2  # Aggregate processes; below the 4 GiB gate.
KIND = "canonical-physical-desktop-acceptance"
APPLET_KIND = "physical-desk-single-applet-check"
# A single applet's journey is short.  Its own timeout ends a stalled run
# well inside the outer watchdog, so the runner still writes its diagnostics.
APPLET_TIMEOUT_SECONDS = 300
APPLETS = ("pad", "fexp", "daybook", "streams", "agent", "soundlab", "observatory",
           "folio", "library", "small-terminal", "photo", "damaged", "sandbox",
           "keyring", "account", "account-signin", "paste")
# The configurations fantasy-engine ships that a journey runs on through
# the command, each with the harness profile whose journey it drives.  The
# journey copies the configuration under a name of its own, the shipped
# name with "-journey", so that its terminal takes the journey's size.
COMMAND_JOURNEYS = {
    "desktop": "desktop-apt1",
    "everyday": "desktop-apt1-everyday",
    "publishing": "desktop-apt1-publishing",
    "study": "desktop-apt1-study",
    "workshop": "desktop-apt1-workshop",
}
COMMAND_SHIPPED = "desktop"


def command_configuration(shipped: str) -> str:
    """The name of the journey's own copy of the configuration SHIPPED."""

    return f"{shipped}-journey"
COMPONENTS = ("megapad", "akashic", "lm1")
# What the command prints once its server answers.
COMMAND_SERVING = re.compile(r"^Serving (?P<name>\S+) on (?P<socket>.+); Ctrl\+C stops it$")
COMMAND_WEB_LISTENER = re.compile(r"^(?P<name>\S+)'s web listener is at (?P<url>http://\S+)$")
# How long the command may take to build the configuration and serve it.
COMMAND_SERVE_SECONDS = 300


def write_json(path: Path, value) -> None:
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n")
    temporary.replace(path)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024**2), b""):
            digest.update(chunk)
    return digest.hexdigest()


def git_binding(root: Path, *, clean: bool = True) -> dict:
    """ROOT's revision, and for a development check its uncommitted state."""

    def git(*arguments):
        return subprocess.check_output(["git", "-C", str(root), *arguments], text=True)
    status = git("status", "--porcelain")
    if status and clean:
        raise RuntimeError(f"commit measured sources before acceptance: {root}\n{status}")
    binding = {"root": str(root), "head": git("rev-parse", "HEAD").strip(),
               "tree": git("rev-parse", "HEAD^{tree}").strip(), "status": status}
    if status:
        changes = hashlib.sha256(git("diff", "HEAD", "--binary").encode())
        for line in status.splitlines():
            if line.startswith("?? "):
                path = root / line[3:]
                changes.update(line.encode())
                if path.is_file():
                    changes.update(path.read_bytes())
        binding["uncommitted_sha256"] = changes.hexdigest()
    return binding


def owned_rss(group: int) -> int:
    """Bound the whole new process group, conservatively counting shared pages."""
    total = 0
    page_size = os.sysconf("SC_PAGE_SIZE")
    for directory in Path("/proc").iterdir():
        if not directory.name.isdecimal():
            continue
        try:
            fields = (directory / "stat").read_text().rsplit(")", 1)[1].split()
            if int(fields[2]) == group or int(directory.name) == os.getpid():
                total += int((directory / "statm").read_text().split()[1]) * page_size
        except (OSError, ValueError, IndexError):
            continue
    return total


def stop_group(process) -> None:
    try:
        os.killpg(process.pid, signal.SIGTERM)
    except ProcessLookupError:
        return
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        process.poll()
        try:
            os.killpg(process.pid, 0)
        except ProcessLookupError:
            return
        time.sleep(0.05)
    try:
        os.killpg(process.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    process.wait(timeout=10)


def child(args) -> int:
    resource.setrlimit(resource.RLIMIT_AS, (RSS_STOP_BYTES, RSS_STOP_BYTES))
    sys.path[:0] = [str(args.megapad_root), str(args.akashic_root / "local_testing")]
    import akashic_tui as tui
    import _megaforth_native as extension
    from rich_terminal.font_set import discover_fallback_fonts, discover_style_fonts

    if tui.DESKTOP_ACCEPTANCE_TIMEOUT != WATCHDOG_SECONDS:
        raise RuntimeError("review the changed canonical watchdog before using this launcher")
    if args.through_command is not None:
        return command_child(args, tui)
    clean = args.applet is None
    profile = "desktop-apt1" if clean else f"desktop-apt1-{args.applet}"
    bindings = {"akashic": git_binding(args.akashic_root, clean=clean),
                "megapad": git_binding(args.megapad_root, clean=clean)}
    extension_path = Path(extension.__file__).resolve()
    write_json(args.artifact / "bindings.json", {
        "kind": KIND if clean else APPLET_KIND, **bindings, "profile": profile,
        "backend": args.backend,
        "executor": "native", "launcher_sha256": sha256(Path(__file__)),
        "font": str(args.font), "font_sha256": sha256(args.font),
        "fallback_fonts": [{"path": str(path), "sha256": sha256(path)}
                           for path in discover_fallback_fonts()],
        "style_fonts": {name: {"path": str(path), "sha256": sha256(path)}
                        for name, path in discover_style_fonts(args.font).items()},
        "native_extension": str(extension_path), "native_sha256": sha256(extension_path),
        "full_cores": args.cores,
        "socket": str(args.socket), "font_size": 18, "action_delay_seconds": 0.75,
        "hold_seconds": 10, "watchdog_seconds": WATCHDOG_SECONDS,
        "terminal_link_pace": args.terminal_link_pace,
        "screen_profile": args.screen_profile,
        "shadow_check": args.shadow_check,
        "every_frame_checks": args.every_frame_checks,
        "safe_mode": args.safe_mode,
        "settings_safe_mode": args.settings_safe_mode,
        "linked": args.linked,
        "system_volume": args.system_volume,
        "token_modules": args.token_modules,
        "keep_module_source": args.keep_module_source,
        "user_volume": args.user_volume,
        "user_volume_mib": args.user_volume_mib,
    })
    sys.argv = [str(args.akashic_root / "local_testing/akashic_tui.py"),
                "accept", "--profile", profile, "--backend", args.backend,
                "--output", str(args.artifact / "desktop.img"),
                "--artifact-root", str(args.artifact / "evidence"),
                "--socket", str(args.socket),
                "--timeout", str(WATCHDOG_SECONDS if clean else APPLET_TIMEOUT_SECONDS),
                "--font", str(args.font), "--font-size", "18", "--action-delay", "0.75",
                "--hold-seconds", "10"]
    if args.cores is not None:
        sys.argv += ["--cores", str(args.cores)]
    if args.terminal_link_pace is not None:
        sys.argv += ["--terminal-link-pace", args.terminal_link_pace]
    if args.screen_profile:
        sys.argv.append("--screen-profile")
    if args.shadow_check:
        sys.argv.append("--shadow-check")
    if args.every_frame_checks:
        sys.argv.append("--every-frame-checks")
    if args.safe_mode:
        sys.argv.append("--safe-mode")
    if args.settings_safe_mode:
        sys.argv.append("--settings-safe-mode")
    if args.linked:
        sys.argv.append("--linked")
    if args.system_volume:
        sys.argv.append("--system-volume")
    if args.token_modules:
        sys.argv.append("--token-modules")
    if args.keep_module_source:
        sys.argv.append("--keep-module-source")
    if args.user_volume:
        sys.argv += ["--user-volume", "--user-volume-mib", str(args.user_volume_mib)]
    result = tui.main()
    after = {"akashic": git_binding(args.akashic_root, clean=clean),
             "megapad": git_binding(args.megapad_root, clean=clean)}
    if after != bindings:
        raise RuntimeError("paired source revisions changed during physical acceptance")
    if args.user_volume:
        expected = user_volume_expected(args.applet, tui) if result == 0 else {}
        problems, record = user_volume_problems(
            tui.user_image_path(args.artifact / "desktop.img"), expected,
            tui._system_volume_toolchain(),
        )
        write_json(args.artifact / "user-volume-check.json", record)
        for problem in problems:
            print(f"User volume: {problem}", flush=True)
        if not problems:
            print("User volume: e2fsck passes it once its journal is replayed"
                  + ("; every file the journey leaves holds what it should "
                     f"({len(expected)} checked)" if result == 0 else ""), flush=True)
        elif result == 0:
            result = 1
    return result


def user_volume_expected(applet: str | None, tui) -> dict[str, bytes | None]:
    """What the journey of APPLET leaves on the user volume, as
    rich_terminal_applet_journeys.USER_VOLUME_FILES names it, or the
    canonical journey when APPLET is None, as
    rich_terminal_desktop_acceptance.DESKTOP_USER_VOLUME_FILES names it, or
    Everyday's when APPLET is "everyday", as rich_terminal_everyday_journey
    .EVERYDAY_USER_VOLUME_FILES names it: each path on the volume, with the
    bytes of the file the image ships ("shipped"), the sample document
    every image carries ("document") or any of the Desktop's samples the
    volume is built with ("sample") that it must hold, and any bytes the
    journey added at its end, or None where nothing may be.  TUI is the image builder's module,
    akashic_tui."""

    from rich_terminal_applet_journeys import USER_VOLUME_FILES
    from rich_terminal_desktop_acceptance import DESKTOP_USER_VOLUME_FILES
    from rich_terminal_everyday_journey import EVERYDAY_USER_VOLUME_FILES
    from rich_terminal_publishing_journey import PUBLISHING_USER_VOLUME_FILES
    from rich_terminal_study_journey import STUDY_USER_VOLUME_FILES
    from rich_terminal_workshop_journey import WORKSHOP_USER_VOLUME_FILES

    files = (
        DESKTOP_USER_VOLUME_FILES if applet is None
        else EVERYDAY_USER_VOLUME_FILES if applet == "everyday"
        else PUBLISHING_USER_VOLUME_FILES if applet == "publishing"
        else STUDY_USER_VOLUME_FILES if applet == "study"
        else WORKSHOP_USER_VOLUME_FILES if applet == "workshop"
        else USER_VOLUME_FILES.get(applet, {})
    )
    folder = tui.USER_VOLUME_DOCUMENTS[1]
    expected: dict[str, bytes | None] = {}
    for path, source in files.items():
        content = None
        if source is not None:
            kind, name, *added = source
            content = (
                (tui.SOURCE_ROOT / name).read_bytes() if kind == "shipped"
                else tui.SAMPLE_FILES[name] if kind == "document"
                else tui._desktop_sample(name)
            ) + b"".join(added)
        expected[f"{folder}/{path}"] = content
    return expected


def command_journey_files(configuration: str) -> str | None:
    """The key user_volume_expected takes for the journey of the shipped
    CONFIGURATION: the canonical journey's for the Desktop, else the
    configuration's own."""

    return None if configuration == COMMAND_SHIPPED else configuration


def user_volume_problems(image: Path, expected: dict[str, bytes | None],
                         toolchain) -> tuple[list[str], dict]:
    """Check the user volume's IMAGE on the host once its run has ended, as
    the next mount sees it.  The machine is stopped with the volume still
    mounted, and its journal may hold committed transactions the driver has
    not yet written home, as a mounted Linux volume's does.  The pinned
    e2fsck replays them into a copy beside the image, as a remount does,
    and must then pass the copy without changing it, and each path of
    EXPECTED must hold its bytes there, or be gone where it maps to None,
    as the pinned debugfs reads it.  The record keeps where the journal
    started and whether it needed recovery.  TOOLCHAIN is akashic_tui's
    pinned e2fsprogs, (manifest, environment, tools).  Returns what failed
    and the record of every check."""

    _manifest, environment, tools = toolchain

    def run(*argv: str) -> subprocess.CompletedProcess:
        return subprocess.run(argv, env=environment, capture_output=True, check=False)

    def complaints(stderr: bytes) -> list[str]:
        # debugfs names itself on stderr first, and reports a command that
        # failed there while it still exits zero.
        return [line for line in stderr.decode(errors="replace").splitlines()
                if line.strip() and not line.startswith("debugfs ")]

    problems: list[str] = []
    header = run(tools["dumpe2fs"]["path"], "-h", str(image)).stdout.decode(errors="replace")
    fields = dict(line.split(":", 1) for line in header.splitlines() if ":" in line)
    record: dict = {"image": str(image), "image_bytes": image.stat().st_size,
                    "journal": {
                        "start": fields.get("Journal start", "").strip(),
                        "needs_recovery": "needs_recovery" in fields.get(
                            "Filesystem features", ""),
                    },
                    "paths": {}}
    replayed = image.with_name(f"{image.stem}-replayed{image.suffix}")
    shutil.copyfile(image, replayed)
    try:
        replay = run(tools["e2fsck"]["path"], "-E", "journal_only", "-y", str(replayed))
        output = (replay.stdout + replay.stderr).decode(errors="replace")
        record["replay"] = {"returncode": replay.returncode, "output": output}
        if replay.returncode not in (0, 1):
            problems.append(f"e2fsck's journal replay answered {replay.returncode}: "
                            + " | ".join(output.strip().splitlines()[-6:]))
        checked = run(tools["e2fsck"]["path"], "-f", "-n", str(replayed))
        output = (checked.stdout + checked.stderr).decode(errors="replace")
        record["e2fsck"] = {"returncode": checked.returncode, "output": output}
        if checked.returncode != 0:
            problems.append(f"e2fsck -f -n answered {checked.returncode}: "
                            + " | ".join(output.strip().splitlines()[-6:]))
        for path, content in expected.items():
            read = run(tools["debugfs"]["path"], "-R", f"cat {path}", str(replayed))
            missing = complaints(read.stderr)
            entry = {"expected": "absent" if content is None
                     else hashlib.sha256(content).hexdigest(),
                     "found": "absent" if missing else hashlib.sha256(read.stdout).hexdigest(),
                     "bytes": None if missing else len(read.stdout),
                     "debugfs": missing}
            record["paths"][path] = entry
            if content is None:
                if not missing:
                    problems.append(f"{path} is still there")
                elif not all("File not found" in line for line in missing):
                    problems.append(f"debugfs could not look {path} up: {missing}")
            elif missing:
                problems.append(f"{path} cannot be read: {missing}")
            elif read.stdout != content:
                problems.append(f"{path} holds {len(read.stdout)} bytes that differ from "
                                f"the {len(content)} it should")
    finally:
        replayed.unlink(missing_ok=True)
    record["problems"] = problems
    return problems, record


def fantasy_engine(*arguments: str) -> list[str]:
    """The fantasy-engine command with ARGUMENTS, run from its checkout."""

    return [sys.executable, "-m", "fantasy_engine.command", *arguments]


def command_sources(args) -> list[str]:
    """The options that tell ARGS's command where the components come from:
    the workspace in development mode, or else the lock file, and where it
    keeps the assembled components."""

    sources = []
    if args.workspace is not None:
        sources += ["--workspace", str(args.workspace)]
    elif args.components is not None:
        sources += ["--components", str(args.components)]
    if args.cache_dir is not None:
        sources += ["--cache-dir", str(args.cache_dir)]
    return sources


def command_trees(args) -> dict[str, Path]:
    """The component trees the command builds and serves from: in
    development mode the workspace's checkouts, and in release mode the
    components at the lock file's commits, which `fantasy-engine prepare`
    assembles, builds and names."""

    if args.workspace is not None:
        return {name: args.workspace / name for name in COMPONENTS}
    prepared = subprocess.run(fantasy_engine("prepare", *command_sources(args)),
                              cwd=args.through_command, capture_output=True, text=True,
                              check=False)
    if prepared.returncode != 0:
        raise RuntimeError("fantasy-engine prepare failed:\n"
                           + (prepared.stdout + prepared.stderr).strip())
    trees = {}
    for line in prepared.stdout.splitlines():
        name, separator, path = line.partition(": ")
        if separator and name in COMPONENTS:
            trees[name] = Path(path)
    if set(trees) != set(COMPONENTS):
        raise RuntimeError(f"fantasy-engine prepare named no tree for "
                           f"{', '.join(sorted(set(COMPONENTS) - set(trees)))}")
    return trees


def with_journey_geometry(text: str, cols: int, rows: int) -> str:
    """A configuration's TEXT with its viewer's terminal COLS by ROWS and
    everything else as written: its [viewer] table, wherever it stands,
    gives way to one at the end with the new size and the font size the
    file gave."""

    data = tomllib.loads(text)
    viewer = dict(data.get("viewer", {}))
    if not all(isinstance(value, int) and not isinstance(value, bool)
               for value in viewer.values()):
        raise ValueError("the configuration's [viewer] holds a value that is not a whole number")
    kept, inside = [], False
    for line in text.splitlines(keepends=True):
        header = re.match(r"\s*\[\[?\s*([^\]\s]+)\s*\]\]?\s*(#.*)?$", line)
        if header:
            inside = header.group(1) == "viewer"
        if not inside:
            kept.append(line)
    viewer.update(cols=cols, rows=rows)
    result = ("".join(kept).rstrip("\n") + "\n\n[viewer]\n"
              + "".join(f"{key} = {value}\n" for key, value in viewer.items()))
    changed = tomllib.loads(result)
    if ({key: value for key, value in changed.items() if key != "viewer"}
            != {key: value for key, value in data.items() if key != "viewer"}
            or changed["viewer"] != viewer):
        raise ValueError("the configuration could not take the journey's terminal size")
    return result


def session_manifest(folder: Path) -> Path:
    """The session manifest the image tool wrote in a configuration's FOLDER."""

    found = sorted(folder.glob("*-session.json"))
    if len(found) != 1:
        raise RuntimeError(f"{folder} holds {len(found)} session manifests, not one")
    return found[0]


def command_binding(args, folder: Path) -> dict:
    """What a run through the command is bound to: the commits and the
    configuration's digests the session manifest records, which the command
    took from its sources.  In release mode they are the lock file's, whose
    digest joins them, and no git runs; in development mode the workspace's
    checkouts are bound as the ordinary journey binds them."""

    built_from = json.loads(session_manifest(folder).read_text())["built_from"]
    if args.workspace is None:
        lock = args.components or args.through_command / "components.toml"
        return {"mode": "release", "built_from": built_from,
                "lock_file": {"path": str(lock), "sha256": sha256(lock)}}
    return {"mode": "development", "built_from": built_from,
            **{name: git_binding(args.workspace / name) for name in COMPONENTS}}


def serving_socket(log: Path, process, deadline: float, name: str) -> Path:
    """The socket the command's run in PROCESS says, in LOG, that it
    serves the configuration NAME on, once it says so."""

    while True:
        for line in log.read_text(errors="replace").splitlines():
            match = COMMAND_SERVING.match(line)
            if match and match["name"] == name:
                return Path(match["socket"])
        if process.poll() is not None:
            raise RuntimeError(f"the command stopped before it served "
                               f"(status {process.returncode}); see {log}")
        if time.monotonic() > deadline:
            raise RuntimeError(f"the command did not serve within {COMMAND_SERVE_SECONDS} s")
        time.sleep(0.25)


def serving_web_url(log: Path, name: str) -> str | None:
    """The forwarded web listener URL the command logged for NAME before
    serving, or None when the configuration forwards no port."""

    for line in log.read_text(errors="replace").splitlines():
        match = COMMAND_WEB_LISTENER.match(line)
        if match and match["name"] == name:
            return match["url"]
    return None


def stop_command(process) -> None:
    """Stop the command's run as Ctrl+C would; it stops its server."""

    if process.poll() is None:
        process.send_signal(signal.SIGINT)
        try:
            process.wait(timeout=60)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


def command_child(args, tui) -> int:
    """The journey of the configuration fantasy-engine ships that ARGS
    names, the canonical journey on the Desktop, which the command of ARGS
    builds, for a journey when ARGS asks, and serves: a configuration of
    its own from the shipped one with the journey's terminal, served with
    debugging access, driven by the harness's accept on the socket the
    command names, and checked afterwards as the ordinary journey checks
    its user volume."""

    import _megaforth_native as extension
    from rich_terminal.font_set import discover_fallback_fonts, discover_style_fonts

    data = args.artifact / "data"
    name = command_configuration(args.configuration)
    profile = COMMAND_JOURNEYS[args.configuration]
    journey = ("--journey",) if args.journey_build else ()
    made = subprocess.run(
        fantasy_engine("new", name, args.configuration, *command_sources(args),
                       "--data-dir", str(data)),
        cwd=args.through_command, capture_output=True, text=True, check=False)
    if made.returncode != 0:
        raise RuntimeError("fantasy-engine new failed:\n" + (made.stdout + made.stderr).strip())
    configuration = Path(made.stdout.strip().splitlines()[-1].split(": ", 1)[1])
    configured = with_journey_geometry(
        configuration.read_text(encoding="utf-8"), *tui.acceptance_geometry(profile))
    configuration.write_text(configured, encoding="utf-8")
    font_size = (tomllib.loads(configured)["viewer"]["font-size"]
                 if args.configuration == "workshop" else 18)
    folder = configuration.parent
    log = args.artifact / "command.log"
    with log.open("w") as stream:
        run = subprocess.Popen(
            fantasy_engine("run", name, "--no-viewer", "--debug-access", *journey,
                           *command_sources(args), "--data-dir", str(data)),
            cwd=args.through_command, stdout=stream, stderr=subprocess.STDOUT)
    try:
        socket_path = serving_socket(log, run, time.monotonic() + COMMAND_SERVE_SECONDS, name)
        web_url = serving_web_url(log, name)
        bindings = command_binding(args, folder)
        if bool(bindings["built_from"].get("journey")) != args.journey_build:
            raise RuntimeError("the command's build does not say it was built "
                               + ("for a journey" if args.journey_build else "for use"))
        extension_path = Path(extension.__file__).resolve()
        write_json(args.artifact / "bindings.json", {
            "kind": KIND, **bindings, "profile": profile,
            "through_command": str(args.through_command),
            "shipped_configuration": args.configuration,
            "journey_build": args.journey_build,
            "configuration": str(configuration),
            "trees": {"akashic": str(args.akashic_root), "megapad": str(args.megapad_root)},
            "backend": "simulator", "executor": "native",
            "launcher_sha256": sha256(Path(__file__)),
            "font": str(args.font), "font_sha256": sha256(args.font),
            "fallback_fonts": [{"path": str(path), "sha256": sha256(path)}
                               for path in discover_fallback_fonts()],
            "style_fonts": {name: {"path": str(path), "sha256": sha256(path)}
                            for name, path in discover_style_fonts(args.font).items()},
            "native_extension": str(extension_path), "native_sha256": sha256(extension_path),
            "socket": str(socket_path),
            **({"web_url": web_url} if web_url is not None else {}),
            "font_size": font_size, "action_delay_seconds": 0.75,
            "hold_seconds": 10, "watchdog_seconds": WATCHDOG_SECONDS,
        })
        sys.argv = [str(args.akashic_root / "local_testing/akashic_tui.py"),
                    "accept", "--profile", profile, "--attach",
                    "--backend", "simulator", "--socket", str(socket_path),
                    *(["--web-url", web_url] if web_url is not None else []),
                    "--artifact-root", str(args.artifact / "evidence"),
                    "--timeout", str(WATCHDOG_SECONDS),
                    "--font", str(args.font), "--font-size", str(font_size), "--action-delay", "0.75",
                    "--hold-seconds", "10"]
        result = tui.main()
    finally:
        stop_command(run)
    if command_binding(args, folder) != bindings:
        raise RuntimeError("what the run was bound to changed during physical acceptance")
    built = json.loads(session_manifest(folder).read_text())
    expected = (user_volume_expected(command_journey_files(args.configuration), tui)
                if result == 0 else {})
    problems, record = user_volume_problems(
        folder / built["storage"]["user"], expected, tui._system_volume_toolchain())
    write_json(args.artifact / "user-volume-check.json", record)
    for problem in problems:
        print(f"User volume: {problem}", flush=True)
    if not problems:
        print("User volume: e2fsck passes it once its journal is replayed"
              + ("; every file the journey leaves holds what it should "
                 f"({len(expected)} checked)" if result == 0 else ""), flush=True)
    elif result == 0:
        result = 1
    return result


def supervise(args) -> int:
    launcher = Path(__file__).resolve()
    if args.through_command is not None:
        if args.workspace is not None:
            for name in COMPONENTS:
                git_binding(args.workspace / name)
        trees = command_trees(args)
        args.akashic_root, args.megapad_root = trees["akashic"], trees["megapad"]
        # The journey and its checks come from the Akashic the command runs.
        launcher = args.akashic_root / "local_testing" / Path(__file__).name
    else:
        for root in (args.akashic_root, args.megapad_root):
            git_binding(root, clean=args.applet is None)
    if not args.font.is_file():
        raise ValueError("--font must name an existing physical viewer font")
    if os.environ.get("SDL_VIDEODRIVER", "").lower() in ("dummy", "offscreen"):
        raise ValueError("physical capture cannot use dummy/offscreen SDL; select the real display")
    args.output_parent.mkdir(parents=True, exist_ok=True)
    artifact = Path(tempfile.mkdtemp(prefix="physical-desktop-", dir=args.output_parent))
    socket_root = Path(tempfile.mkdtemp(prefix="rich-physical-desktop-"))
    command = [sys.executable, str(launcher), "--child",
               "--akashic-root", str(args.akashic_root), "--megapad-root", str(args.megapad_root),
               "--font", str(args.font), "--artifact", str(artifact),
               "--socket", str(socket_root / "session.sock"), "--backend", args.backend]
    if args.through_command is not None:
        command += ["--through-command", str(args.through_command), *command_sources(args),
                    "--configuration", args.configuration]
        if args.journey_build:
            command.append("--journey-build")
    if args.applet is not None:
        command += ["--applet", args.applet]
    if args.cores is not None:
        command += ["--cores", str(args.cores)]
    if args.terminal_link_pace is not None:
        command += ["--terminal-link-pace", args.terminal_link_pace]
    if args.screen_profile:
        command.append("--screen-profile")
    if args.shadow_check:
        command.append("--shadow-check")
    if args.every_frame_checks:
        command.append("--every-frame-checks")
    if args.safe_mode:
        command.append("--safe-mode")
    if args.settings_safe_mode:
        command.append("--settings-safe-mode")
    if args.linked:
        command.append("--linked")
    if args.system_volume:
        command.append("--system-volume")
    if args.token_modules:
        command.append("--token-modules")
    if args.keep_module_source:
        command.append("--keep-module-source")
    if args.user_volume:
        command += ["--user-volume", "--user-volume-mib", str(args.user_volume_mib)]
    kind = KIND if args.applet is None else f"{APPLET_KIND}: {args.applet}"
    if args.through_command is not None:
        kind += (f", the {args.configuration} configuration fantasy-engine ships, "
                 + ("built for a journey and " if args.journey_build else "built and ")
                 + "served through the command "
                 + ("from the workspace" if args.workspace is not None
                    else "from the lock file's commits"))
    if args.backend != "simulator":
        kind += f" ({args.backend})"
    if args.cores is not None:
        kind += f", {args.cores} full core{'' if args.cores == 1 else 's'}"
    if args.terminal_link_pace is not None:
        kind += f", paced link {args.terminal_link_pace}"
    if args.screen_profile:
        kind += ", screen profile"
    if args.shadow_check:
        kind += ", shadow check"
    if args.every_frame_checks:
        kind += ", every-frame checks"
    if args.safe_mode:
        kind += ", safe mode"
    if args.settings_safe_mode:
        kind += ", safe mode from the system settings"
    if args.system_volume:
        kind += ", modules from the system volume"
    if args.token_modules:
        kind += ", modules from their token forms"
    if args.keep_module_source:
        kind += ", their source beside them"
    if args.user_volume:
        kind += f", a {args.user_volume_mib} MiB user volume"
    environment = dict(os.environ, MEGAPAD_ROOT=str(args.megapad_root),
                       MEGAFORTH_EXECUTOR="native")
    environment.pop("MEGAFORTH_NATIVE_PROFILE", None)
    started = time.monotonic()
    peak = 0
    stop_reason = None
    print(f"{kind}\nArtifacts: {artifact}\nSocket: {socket_root / 'session.sock'}", flush=True)
    with (artifact / "run.log").open("w") as log:
        process = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT,
                                   env=environment, start_new_session=True)
        try:
            while process.poll() is None:
                peak = max(peak, owned_rss(process.pid))
                if peak >= RSS_STOP_BYTES:
                    stop_reason = "aggregate_rss_limit"
                    break
                if time.monotonic() - started >= WATCHDOG_SECONDS:
                    stop_reason = "900_second_outer_watchdog"
                    break
                time.sleep(0.25)
        finally:
            stop_group(process)
    write_json(artifact / "supervisor.json", {
        "kind": kind, "returncode": process.returncode, "stop_reason": stop_reason,
        "elapsed_seconds": time.monotonic() - started, "peak_aggregate_rss_bytes": peak,
        "rss_stop_bytes": RSS_STOP_BYTES, "watchdog_seconds": WATCHDOG_SECONDS,
        "socket_directory": str(socket_root),
        "note": "One canonical client/server process group, no test workers; outer budget includes image build.",
    })
    passed = process.returncode == 0 and stop_reason is None
    if passed and args.shadow_check and not shadow_check_was_on(artifact):
        print("Shadow check: asked for, but the guest did not report it on", flush=True)
        passed = False
    if passed and args.every_frame_checks and not every_frame_checks_were_on(artifact):
        print("Every-frame checks: asked for, but the guest did not report them on",
              flush=True)
        passed = False
    expected_reason = (
        "boot" if args.safe_mode else "config" if args.settings_safe_mode else None
    )
    mismatch = (
        safe_mode_mismatch(safe_mode_reason(artifact), expected_reason) if passed else None
    )
    if mismatch is not None:
        print(f"Safe mode: {mismatch}", flush=True)
        passed = False
    return 0 if passed else 1


def shadow_check_was_on(artifact: Path) -> bool:
    """Whether the run's final guest diagnostics show the shadow check on."""

    try:
        diagnostics = json.loads(
            (artifact / "evidence" / "final-guest-diagnostics.json").read_text()
        )
    except (OSError, ValueError):
        return False
    record = diagnostics.get("shadow_check") or {}
    return bool(record.get("on")) and not record.get("unavailable")


def every_frame_checks_were_on(artifact: Path) -> bool:
    """Whether the run's final guest diagnostics show every-frame checks on."""

    try:
        diagnostics = json.loads(
            (artifact / "evidence" / "final-guest-diagnostics.json").read_text()
        )
    except (OSError, ValueError):
        return False
    record = diagnostics.get("check_mode") or {}
    return bool(record.get("every_frame")) and not record.get("unavailable")


def safe_mode_reason(artifact: Path) -> str | None:
    """Why the run's final guest diagnostics show safe mode on, or None."""

    try:
        diagnostics = json.loads(
            (artifact / "evidence" / "final-guest-diagnostics.json").read_text()
        )
    except (OSError, ValueError):
        return None
    return (diagnostics.get("check_mode") or {}).get("safe_mode")


def safe_mode_mismatch(reason: str | None, expected: str | None) -> str | None:
    """How the guest's safe mode, REASON as its diagnostics name it, differs
    from what the run asked for, or None.  The guest must report safe mode
    for the EXPECTED reason, "boot" or "config", or report it off when none
    was asked for: a run in normal mode that ends in safe mode met an
    anomaly, or settings that ask for it, and measured safe mode."""

    if reason == expected:
        return None
    if expected is None:
        return f"not asked for, but the guest reported it on ({reason})"
    if reason is None:
        return f"asked for ({expected}), but the guest did not report it"
    return f"asked for ({expected}), but the guest reported it for {reason}"


def parse_arguments(argv: list[str] | None = None) -> argparse.Namespace:
    """ARGV, or the command line, parsed, with its paths resolved and the
    image's form settled.  Every profile this runs builds the shipping form
    unless it is asked for the linked one (akashic_tui.SHIPPING_FORM_PROFILES),
    so without --linked the three options of that form are all on.  Through
    the command the configuration settles the form and the server, so none
    of those options may be given, and the trees come from the command."""

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--akashic-root", type=Path,
                        help="the Akashic checkout (needed unless --through-command)")
    parser.add_argument("--megapad-root", type=Path,
                        help="the MegaPad checkout (needed unless --through-command)")
    parser.add_argument("--font", required=True, type=Path)
    parser.add_argument("--output-parent", type=Path)
    parser.add_argument("--through-command", type=Path, metavar="FANTASY_ENGINE",
                        help="run the journey on a configuration fantasy-engine ships, "
                             "built and served by the command of this fantasy-engine "
                             "checkout")
    parser.add_argument("--configuration", choices=tuple(COMMAND_JOURNEYS),
                        default=COMMAND_SHIPPED,
                        help="with --through-command, the shipped configuration the "
                             "journey runs on (default: the Desktop)")
    parser.add_argument("--journey-build", action="store_true",
                        help="with --through-command, have the command build it as a "
                             "journey drives it: the Agent's scripted provider and "
                             "recorded networks in place of the real ones")
    parser.add_argument("--workspace", type=Path, metavar="DIR",
                        help="with --through-command, development mode: the command "
                             "uses this workspace's committed checkouts")
    parser.add_argument("--components", type=Path, metavar="FILE",
                        help="with --through-command in release mode, the lock file "
                             "(default: the checkout's components.toml)")
    parser.add_argument("--cache-dir", type=Path, metavar="DIR",
                        help="with --through-command, where the command keeps the "
                             "assembled components (default: the command's own)")
    parser.add_argument("--applet", choices=APPLETS,
                        help="run Desk with only this applet, the small-terminal "
                             "check of Desk with Pad, the photo or damaged-picture "
                             "check of Desk with File Explorer, or the sandbox "
                             "check of Desk with the Agent and Probe, as a "
                             "development check")
    parser.add_argument("--backend", choices=("simulator", "hybrid"), default="simulator",
                        help="semantic backend: the simulator, or MegaPad's hybrid mode")
    parser.add_argument("--cores", type=int, default=None,
                        help="full cores of the simulated machine (default: "
                             "the profile's, one); the hybrid backend runs one")
    parser.add_argument("--terminal-link-pace", metavar="BYTES_PER_SECOND:FRAME_US",
                        help="pace the link to the hosted terminal, for testing")
    parser.add_argument("--shadow-check", action="store_true",
                        help="turn on the shadow check of the rich frame's "
                             "shortcuts at boot, and fail on any difference")
    parser.add_argument("--every-frame-checks", action="store_true",
                        help="run every check on every frame instead of "
                             "normal mode")
    parser.add_argument("--safe-mode", action="store_true",
                        help="boot in safe mode: every frame takes the full "
                             "path, with every check")
    parser.add_argument("--settings-safe-mode", action="store_true",
                        help="build the settings disk with Desk's system "
                             "settings asking for safe mode")
    parser.add_argument("--linked", action="store_true",
                        help="build the linked form: the Desktop's modules "
                             "in linked chunks on the boot volume, with one "
                             "place over it.  Without it the Desktop builds "
                             "the shipping form, --system-volume "
                             "--token-modules --user-volume; with it those "
                             "options add their parts to the linked form")
    parser.add_argument("--system-volume", action="store_true",
                        help="put the Desktop's modules on an ext4 system "
                             "volume as plain files and load them from it "
                             "(needs AKASHIC_E2FSPROGS_TOOL_DIR; part of the "
                             "shipping form)")
    parser.add_argument("--token-modules", action="store_true",
                        help="load the Desktop's source from its token "
                             "forms, recorded from a source boot of the "
                             "simulator when the image is built; a system "
                             "volume then holds no source (part of the "
                             "shipping form)")
    parser.add_argument("--keep-module-source", action="store_true",
                        help="with --token-modules and --system-volume, "
                             "write each module's source on the system "
                             "volume as well, beside its token file")
    parser.add_argument("--user-volume", action="store_true",
                        help="build a fresh ext4 user volume beside the boot "
                             "image, attached as the fourth storage unit, "
                             "and declare the shipping form's places on it "
                             "(part of the shipping form)")
    parser.add_argument("--user-volume-mib", type=int, default=64,
                        help="the user volume's size in MiB (default: 64)")
    parser.add_argument("--screen-profile", action="store_true",
                        help="record what each PRESENT carries and the guest words each "
                             "step runs under, in the evidence's screen-profile "
                             "directory (local_testing/screen_change_profile.py)")
    parser.add_argument("--child", action="store_true", help=argparse.SUPPRESS)
    parser.add_argument("--artifact", type=Path, help=argparse.SUPPRESS)
    parser.add_argument("--socket", type=Path, help=argparse.SUPPRESS)
    args = parser.parse_args(argv)
    for name in ("akashic_root", "megapad_root", "font", "output_parent", "artifact", "socket",
                 "through_command", "workspace", "components", "cache_dir"):
        value = getattr(args, name)
        if value is not None:
            setattr(args, name, value.expanduser().resolve())
    if args.child:
        if args.artifact is None or args.socket is None:
            parser.error("internal child requires --artifact and --socket")
    elif args.output_parent is None:
        parser.error("--output-parent is required")
    if args.cores is not None and args.cores < 1:
        parser.error("--cores must be positive")
    if args.through_command is None:
        given = [option for option, value in (("--workspace", args.workspace),
                                              ("--components", args.components),
                                              ("--cache-dir", args.cache_dir),
                                              ("--journey-build", args.journey_build),
                                              ("--configuration",
                                               args.configuration != COMMAND_SHIPPED))
                 if value]
        if given:
            parser.error(f"{', '.join(given)} need --through-command")
        if args.akashic_root is None or args.megapad_root is None:
            parser.error("--akashic-root and --megapad-root are needed, unless the "
                         "journey runs --through-command")
    else:
        given = [option for option, value in (
            ("--applet", args.applet), ("--backend", args.backend != "simulator"),
            ("--cores", args.cores), ("--terminal-link-pace", args.terminal_link_pace),
            ("--shadow-check", args.shadow_check),
            ("--every-frame-checks", args.every_frame_checks),
            ("--safe-mode", args.safe_mode), ("--settings-safe-mode", args.settings_safe_mode),
            ("--linked", args.linked), ("--system-volume", args.system_volume),
            ("--token-modules", args.token_modules),
            ("--keep-module-source", args.keep_module_source),
            ("--user-volume", args.user_volume),
            ("--user-volume-mib", args.user_volume_mib != 64),
            ("--screen-profile", args.screen_profile),
        ) if value not in (None, False)]
        if given:
            parser.error(f"{', '.join(given)} belong to the build or the server, which "
                         "the configuration and the command settle --through-command")
        if args.workspace is not None and args.components is not None:
            parser.error("--components names the lock file of release mode, which "
                         "--workspace replaces")
        if not args.child and (args.akashic_root or args.megapad_root):
            parser.error("--through-command takes the trees the command builds from")
        return args
    if not args.linked:
        args.system_volume = args.token_modules = args.user_volume = True
    return args


def main() -> int:
    args = parse_arguments()
    return child(args) if args.child else supervise(args)


if __name__ == "__main__":
    raise SystemExit(main())
