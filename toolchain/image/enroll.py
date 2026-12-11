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
so the guest refuses a bound place only on a volume the image lacks.  That boot runs PRACTICE-ENROLL over the default place set and prints
one outcome line, which the build reads; a refusal fails the build with the
guest's reason.  A user volume the build keeps goes through the same boot in
its update form, PRACTICE-REENROLL, which writes nothing while the head pins
the description's digest and the records the description reads into, and
otherwise publishes the head's next revision of the same identity.

The guest writes every record, and the build writes none of their bytes.
With the home on the user volume, the enrollment boot attaches that volume
where it lies.  With the home on the boot volume, the boot writes the
records onto its own boot volume, and the build carries each file that boot
added there into the image's boot volume as it is.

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

from diskutil import MP64FS, PARENT_ROOT  # noqa: E402  (megapad.py puts MegaPad on the path)

ENROLLMENT_MODULE = "runtime/practice-enroll.f"
# The line the enrollment's boot prints: PRACTICE, then what it did, or
# REFUSED and why (PENROLL-REPORT).
_OUTCOME = re.compile(r"^PRACTICE (ENROLLED|UPDATED|CURRENT|REFUSED)(?: (.*))?$")
# Seed bytes for the simulator's entropy model.
_ENTROPY_SEED_BYTES = 32


class EnrollmentError(RuntimeError):
    """A Practice the guest did not enroll, with the guest's reason."""


def enrollment_spec(
    description: str, *, user_volume: bool, update: bool, system_volume: bool = False
) -> image_build.ImageSpec:
    """The image that enrolls DESCRIPTION: its home on the user volume, with
    the shipping form's places, or on its own boot volume; in the update form
    when UPDATE asks.  With SYSTEM_VOLUME its boot reports the system volume,
    which it does not mount, as one of the image's volumes."""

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
        _forth_byte_buffer("_enroll-description", description),
        ": _enroll  ( -- )",
        f"    _enroll-description _enroll-description-u PLACES-DEFAULT {word}",
        "    PENROLL-REPORT ;",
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
    )
    return image_build.ImageSpec(
        roots=roots,
        resources=(),
        autoexec=autoexec,
        linked=True,
        include_large_sample=False,
    )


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
) -> tuple[str, dict[str, tuple[bytes, int, int]]]:
    """Enroll the Practice DESCRIPTION describes: into USER_VOLUME, the user
    volume's image, where it lies, or, without one, onto the enrollment
    boot's own boot volume; with UPDATE in the update form; SYSTEM_VOLUME
    says whether the image has a system volume, which a bound place may
    name.  Returns what the guest did, ENROLLED, UPDATED or CURRENT, and for
    a home on the boot volume the files the boot added there, by name, each
    with its MP64FS type and flags.  A description that is not UTF-8 text,
    or one the guest refuses, raises EnrollmentError with the reason."""

    try:
        text = description.decode("utf-8")
    except UnicodeDecodeError as error:
        raise EnrollmentError(
            f"the Practice's description is not UTF-8 text: {error}"
        ) from None
    spec = enrollment_spec(
        text, user_volume=user_volume is not None, update=update,
        system_volume=system_volume,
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
        did, why = _outcome(bytes(runtime.uart_output))
        if did == "REFUSED":
            raise EnrollmentError(why or "the guest refused the Practice")
        files: dict[str, tuple[bytes, int, int]] = {}
        if user_volume is None:
            volume = MP64FS.load(image)
            for entry in volume.list_files(parent=PARENT_ROOT):
                if entry.name not in before:
                    files[entry.name] = (
                        volume.read_file(entry.name), entry.ftype, entry.flags
                    )
    return did, files
