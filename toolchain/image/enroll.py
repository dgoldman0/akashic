# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Enrollment: a Practice's records written by the guest's own Practice code.

An image whose spec names a Practice (ImageSpec.practice), a description
written as a configuration's [practice] tables are, gets its Practice when
the build makes the home the Practice lives in: the user volume, when the
build makes a fresh one, or the boot volume, which every build makes anew
(release plan Part 5c).  The build boots a small linked image of its own in
MegaPad's simulator, as the token-recording boot boots the image: the
closure of runtime/practice-enroll.f and the same place declarations the
image's own boot makes, with the description in its boot script byte for
byte.  It reports the system volume too when the image has one, unattached,
so the guest refuses a bound place only on a volume the image lacks.  That
boot runs PRACTICE-ENROLL over the default place set and prints one outcome
line, which the build reads; a refusal fails the build with the guest's
reason.  A Practice that binds a resource has its owner realize it in that
boot, through the realize word the owner's package registers
(runtime/practice-realize.f): the enrollment image holds the realize module,
<package>/realize.f, of each package whose main module, the one named after
its folder, the image holds (realize_modules), and the build reads nothing
of the Practice's description to choose them.  A Practice's scripts
register their step words as their modules load
(runtime/practice-script.f), so the enrollment image also holds each
script module the image holds (scripts.py's held()), and the guest refuses
a script whose code id no loaded module registered.  A user volume the
build keeps goes through the same boot in its update form,
PRACTICE-REENROLL, which writes nothing while the head pins the
description's digest and the records the description reads into, and
otherwise publishes the head's next revision of the same identity.  The
outcome line says which of the Practice's scripts a write made new,
changed or dropped, which the build reports.

The guest writes every record, and the build writes none of their bytes.
With the home on the user volume, the enrollment boot attaches that volume
where it lies, and unmounts it once it has printed its outcome: the unmount
writes the volume's journal home, so the volume the build keeps or ships is
clean, a machine's first boot replays nothing, and tools that read the
volume from outside find the records.  A boot that cannot unmount the volume
fails the build.  With the home on the boot volume, the boot writes the
records onto its own boot volume, and the build carries each file and
folder that boot added there into the image's boot volume as it is: a
folder a bound place names, made at enrollment, among them.

MegaPad's simulator models its entropy source deterministically unless it is
given a seed, so the enrollment boot seeds it from the host's random source:
each home's Practice then draws an identity of its own, as the guest's
ENTROPY-FILL does on a machine.
"""

from __future__ import annotations

import contextlib
import os
import re
import sys
import tempfile
from pathlib import Path

from . import build as image_build
from .forth import _forth_byte_buffer
from .megapad import SOURCE_ROOT

from diskutil import (  # noqa: E402  (megapad.py puts MegaPad on the path)
    BITS_PER_BMAP_SECTOR, DIR_SECTORS, FTYPE_DIR, MAX_TOTAL_SECTORS, MP64FS, PARENT_ROOT,
    SECTOR_SIZE,
)

ENROLLMENT_MODULE = "runtime/practice-enroll.f"
# The module of a package that realizes the resources its owners keep for
# a Practice that binds them.
REALIZE_MODULE_NAME = "realize.f"
# The line the enrollment's boot prints: PRACTICE, then what it did, with
# what a write did to the Practice's scripts after "scripts: ", or REFUSED
# and why (PENROLL-REPORT).
_OUTCOME = re.compile(r"^PRACTICE (ENROLLED|UPDATED|CURRENT|REFUSED)(?: (.*))?$")
_SCRIPTS = "scripts: "
# The line the enrollment boot prints once it has unmounted the user volume.
_UNMOUNTED = "PRACTICE VOLUME UNMOUNTED"
# The words that unmount it, run after the outcome line whatever it says, so
# a refused update leaves a kept volume clean too.
_UNMOUNT_LINES = (
    ": _enroll-unmount  ( -- )",
    "    USERVOL-VFS ?DUP 0= IF EXIT THEN",
    "    0 SWAP VFS-UNMOUNT ?DUP IF",
    '        ." PRACTICE VOLUME NOT UNMOUNTED ior=" . CR EXIT',
    "    THEN",
    f'    ." {_UNMOUNTED}" CR ;',
)
# Seed bytes for the simulator's entropy model.
_ENTROPY_SEED_BYTES = 32


class EnrollmentError(RuntimeError):
    """A Practice the guest did not enroll, with the guest's reason."""


def realize_modules(modules) -> tuple[str, ...]:
    """The realize modules of the packages MODULES hold: for each package
    whose main module or realize module is among MODULES, Akashic module
    paths, its realize.f when there is one, in the order they first appear.
    A package's main module is the one named after its folder,
    <folder>/<name>.f for a folder whose last name is NAME, such as
    tui/applets/library/library.f.  Another module of the package, such as
    a setting Desk reads, brings no realize module: the image then holds
    none of the package's own work.  An image that names a realize module
    itself, as a check of an owner's realization may, brings it."""

    found: list[str] = []
    for module in modules:
        folder, _slash, leaf = module.rpartition("/")
        main = folder.rpartition("/")[2] + ".f"
        if not folder or leaf not in (main, REALIZE_MODULE_NAME):
            continue
        candidate = f"{folder}/{REALIZE_MODULE_NAME}"
        if candidate not in found and (SOURCE_ROOT / candidate).is_file():
            found.append(candidate)
    return tuple(found)


# Room on the enrollment boot's own volume for the home a boot without the
# user volume writes there: four times the 253 KB a Practice that binds a
# Library collection writes, Library's store the most of it (measured
# 2026-12-13).  MP64FS cannot grow, so the volume is made with this room.
ENROLLMENT_HOME_BYTES = 1 << 20


def _enrollment_sectors(roots: tuple[str, ...], autoexec: str, home: bool) -> int:
    """The enrollment boot's own volume, sized from what it holds: KDOS, the
    autoexec and the closure of ROOTS linked in chunks, whose sources bound
    what the chunks take once comments go, each file rounded up to whole
    sectors; MP64FS's superblock, bitmap and directory; and, when HOME says
    the home lies on this volume, ENROLLMENT_HOME_BYTES for it."""

    modules = image_build.dependency_closure(roots)
    source = sum((image_build.SOURCE_ROOT / module).stat().st_size for module in modules)
    content = (image_build.MEGAPAD_ROOT / "kdos.f").stat().st_size + source
    content += len(autoexec.encode("utf-8"))
    if home:
        content += ENROLLMENT_HOME_BYTES
    files = source // image_build.LINK_CHUNK_BYTES + 3
    sectors = -(-content // SECTOR_SIZE) + files
    # The superblock and the directory, then the bitmap, a sector for each
    # 4096 sectors of the volume.
    sectors += 1 + DIR_SECTORS
    sectors += -(-sectors // BITS_PER_BMAP_SECTOR)
    if sectors > MAX_TOTAL_SECTORS:
        raise ValueError(
            f"an enrollment boot of {len(modules)} modules needs {sectors} sectors, "
            f"more than an MP64FS volume's {MAX_TOTAL_SECTORS}"
        )
    return sectors


def enrollment_spec(
    description: str,
    *,
    user_volume: bool,
    update: bool,
    system_volume: bool = False,
    realize: tuple[str, ...] = (),
    scripts: tuple[str, ...] = (),
) -> image_build.ImageSpec:
    """The image that enrolls DESCRIPTION: its home on the user volume, with
    the shipping form's places, or on its own boot volume; in the update form
    when UPDATE asks.  With SYSTEM_VOLUME its boot reports the system volume,
    which it does not mount, as one of the image's volumes.  REALIZE names
    the realize modules it loads (realize_modules), each of which registers
    its owners' realize word, and SCRIPTS the script modules (scripts.py's
    held()), each of which registers a script's step word."""

    places = (
        image_build._user_volume_boot_lines(False)
        if user_volume
        else image_build.PLACES_BOOT_LINES
    )
    if system_volume:
        places = (*places, 'S" system" PLACES-VOLUME NIP ABORT" PLACES FAIL volume"')
    word = "PRACTICE-REENROLL" if update else "PRACTICE-ENROLL"
    autoexec = "\n".join((
        "\\ autoexec.f - Practice enrollment",
        "ENTER-USERLAND",
        f"REQUIRE {image_build.MP64FS_VFS_PLATFORM_MODULE}",
        *places,
        f"REQUIRE {ENROLLMENT_MODULE}",
        *(f"REQUIRE {module}" for module in (*realize, *scripts)),
        _forth_byte_buffer("_enroll-description", description),
        *(_UNMOUNT_LINES if user_volume else ()),
        ": _enroll  ( -- )",
        f"    _enroll-description _enroll-description-u PLACES-DEFAULT {word}",
        "    PENROLL-REPORT" + (" _enroll-unmount ;" if user_volume else " ;"),
        "_enroll",
    )) + "\n"
    # The user volume's boot lines read its journal mode from the settings
    # disk before they mount it, so the settings disk's module is a root
    # beside the user volume's, as in the image's own boot.  The enrollment
    # boot attaches no settings disk, so the volume mounts in normal mode,
    # the mode a missing key means.
    roots = (
        image_build.MP64FS_VFS_PLATFORM_MODULE,
        *((image_build.SETTINGS_DISK_MODULE, image_build.USER_VOLUME_MODULE)
          if user_volume else ()),
        ENROLLMENT_MODULE,
        *realize,
        *scripts,
    )
    return image_build.ImageSpec(
        roots=roots,
        resources=(),
        autoexec=autoexec,
        linked=True,
        include_large_sample=False,
        total_sectors=_enrollment_sectors(roots, autoexec, not user_volume),
    )


def _added(volume: MP64FS, before: set[str]) -> dict[str, tuple[bytes | None, int, int]]:
    """What the enrollment boot added to VOLUME, whose root held BEFORE by
    name: each entry of the root not among them, and all a folder of them
    holds, by its path from the root, parents before what they hold, each
    with a file's bytes, or None for a folder, and its MP64FS type and
    flags."""

    added: dict[str, tuple[bytes | None, int, int]] = {}

    def walk(parent: int, prefix: str, new: bool) -> None:
        for entry in volume.list_files(parent=parent):
            if not new and entry.name in before:
                continue
            path = prefix + entry.name
            if entry.ftype == FTYPE_DIR:
                added[path] = (None, entry.ftype, entry.flags)
                slot, _found = volume.find_file(entry.name, parent=parent)
                walk(slot, path + "/", True)
            else:
                added[path] = (
                    volume.read_file(entry.name, parent=parent), entry.ftype, entry.flags
                )

    walk(PARENT_ROOT, "", False)
    return added


def _outcome(output: bytes) -> tuple[str, str]:
    """The enrollment's outcome line in OUTPUT: what it did and the rest of
    the line."""

    text = output.decode("utf-8", "replace").replace("\r", "")
    for line in reversed(text.split("\n")):
        match = _OUTCOME.match(line.strip())
        if match:
            return match.group(1), match.group(2) or ""
    raise EnrollmentError(
        "the enrollment boot printed no outcome; it ended with:\n" + text[-1200:]
    )


def enroll(
    description: bytes,
    *,
    user_volume: Path | None = None,
    update: bool = False,
    system_volume: bool = False,
    realize: tuple[str, ...] = (),
    scripts: tuple[str, ...] = (),
) -> tuple[str, dict[str, tuple[bytes | None, int, int]], str]:
    """Enroll the Practice DESCRIPTION describes: into USER_VOLUME, the user
    volume's image, where it lies, or, without one, onto the enrollment
    boot's own boot volume; with UPDATE in the update form; SYSTEM_VOLUME
    says whether the image has a system volume, which a bound place may
    name; REALIZE names the realize modules of the image's packages
    (realize_modules) and SCRIPTS the script modules the image holds.
    Returns what the guest did, ENROLLED, UPDATED or CURRENT; for a home on
    the boot volume what the boot added there (_added): each file and folder
    by its path from the root, a file with its bytes and a folder with None,
    each with its MP64FS type and flags; and what the write did to the
    Practice's scripts, such as "announce new", or "" for nothing
    (PENROLL-SCRIPTS$).  A description that is not UTF-8 text, or one the
    guest refuses, raises EnrollmentError with the reason."""

    try:
        text = description.decode("utf-8")
    except UnicodeDecodeError as error:
        raise EnrollmentError(
            f"the Practice's description is not UTF-8 text: {error}"
        ) from None
    spec = enrollment_spec(
        text, user_volume=user_volume is not None, update=update,
        system_volume=system_volume, realize=realize, scripts=scripts,
    )
    with tempfile.TemporaryDirectory(prefix="akashic-enrollment-") as scratch:
        image = Path(scratch) / "enrollment.img"
        with contextlib.redirect_stdout(sys.stderr):
            image_build.build(spec, image, name="Practice enrollment", backend="emulator")
        before = {entry.name for entry in MP64FS.load(image).list_files(parent=PARENT_ROOT)}
        runtime = image_build._boot_in_simulator(
            image,
            spec,
            entropy_seed=os.urandom(_ENTROPY_SEED_BYTES),
            user_image=user_volume,
        )
        output = bytes(runtime.uart_output)
        del runtime
        image_build.collect_finished_boot()
        did, rest = _outcome(output)
        if did == "REFUSED":
            raise EnrollmentError(rest or "the guest refused the Practice")
        if user_volume is not None and _UNMOUNTED not in output.decode("utf-8", "replace"):
            raise EnrollmentError(
                "the enrollment boot did not unmount the user volume; it ended with:\n"
                + output.decode("utf-8", "replace").replace("\r", "")[-600:]
            )
        files: dict[str, tuple[bytes | None, int, int]] = {}
        if user_volume is None:
            files = _added(MP64FS.load(image), before)
    return did, files, rest[len(_SCRIPTS):] if rest.startswith(_SCRIPTS) else ""
