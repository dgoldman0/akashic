# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Practice scripts the image tool ships: its catalog by code id.

A Practice may add scripts that act for its activity (release plan item
5f, docs/runtime/practice-script.md).  A native script is a Forth module in
an Akashic package that, when it loads, registers its step word under the
script's code id and a version (runtime/practice-script.f).  A Practice's
description names each of its scripts by that code id, the code key of a
[[practice.script]] row, and the image tool composes the module of each
script a description names from this catalog, as it composes an applet
from desk.py's: the image holds the module and its boot loads it before
Desk runs (configuration.py), and the image's enrollment boot loads the
script modules the image holds, so the guest's enrollment finds each code
id registered and writes the version its module registered into the
Practice's policy (enroll.py).  The tool reads nothing of a script's table
but its code id; the guest reads and checks the rest.

Every script in the catalog meets the strict bar of release plan decision
32 under Uroko's checker (check()): each of its module's words has its
stack effect worked out from its code all the way down, no effect
mismatches its stack comment, and its step word's effect is ( input --
output status ).  local_testing/test_practice_scripts.py holds the catalog
to it, as a test and a ratchet hold the rest of the library, until
MegaPad's uroko.f checks each definition as it closes on the machine.  The
bar proves the stack contract, not containment: a native script is trusted
code, as a native applet is (decision 40).

A script's module states its version when it registers, and the person's
approval names that version, so a module whose behaviour changes takes a
new one.  local_testing/practice_scripts.json holds each shipped script's
source digest for each of its versions, and the test fails a source that
changed under a version already recorded.
"""

from __future__ import annotations

from collections.abc import Iterable, Mapping
from dataclasses import dataclass
from pathlib import Path

from .megapad import AKASHIC_ROOT, SOURCE_ROOT

# The effect every script's step word has: one interop value in, one out,
# and a status.
STEP_EFFECT = "input -- output status"

# The runner of a Practice's scripts: a component of its own with a resident
# and no lens (runtime/scripts/resident.f).  An image whose Practice names
# scripts holds its module and installs its component in Desk with
# DESK-QUEUE-COMPONENT, so the manifest can run the resident.
RUNNER_MODULE = "runtime/scripts/resident.f"
RUNNER_COMPONENT = "PSCRIPTS-COMPONENT"


@dataclass(frozen=True)
class ShippedScript:
    """A native script the image tool can compose: the code id its module
    registers, the module, and its step word."""

    code: str
    module: str  # an Akashic module, such as scripts/devtools/done.f
    step: str  # the word its module registers as its step


# The scripts an image can hold, by code id.  The development scripts let
# checks of the mechanism run a script without a use of its own: one is done
# at once, whatever started it; one asks for the calls the change that
# started its run lists, in order; and one notes each capture added to the
# Library collection it follows in another collection, with lineage naming
# the exact version it read.
SHIPPED_SCRIPTS: dict[str, ShippedScript] = {
    script.code: script
    for script in (
        ShippedScript(
            "org.akashic.script.devtools.done",
            "scripts/devtools/done.f",
            "SCRIPT-DONE-STEP",
        ),
        ShippedScript(
            "org.akashic.script.devtools.scripted",
            "scripts/devtools/scripted.f",
            "SCRIPT-SCRIPTED-STEP",
        ),
        ShippedScript(
            "org.akashic.script.devtools.capture-note",
            "scripts/devtools/capture-note.f",
            "SCRIPT-CAPTURE-NOTE-STEP",
        ),
        ShippedScript(
            "org.akashic.script.delivery-draft",
            "scripts/delivery-draft.f",
            "SCRIPT-DELIVERY-DRAFT-STEP",
        ),
        ShippedScript(
            "org.akashic.script.study-concepts",
            "scripts/study-concepts.f",
            "SCRIPT-STUDY-CONCEPTS-STEP",
        ),
    )
}


class ScriptError(ValueError):
    """A Practice's scripts the image tool cannot compose."""


def codes(practice: Mapping[str, object]) -> tuple[str, ...]:
    """The code ids the [practice] table PRACTICE (as tomllib reads a
    configuration's [practice] tables) names in its [[practice.script]]
    rows, each once, in the order they first appear.  A row without a code,
    or whose code is not a string, names none: the guest's enrollment
    refuses it, naming the row."""

    rows = practice.get("script", [])
    if not isinstance(rows, list):
        return ()
    found: list[str] = []
    for row in rows:
        code = row.get("code") if isinstance(row, dict) else None
        if isinstance(code, str) and code not in found:
            found.append(code)
    return tuple(found)


def modules(named: Iterable[str]) -> tuple[str, ...]:
    """The modules of the shipped scripts whose code ids NAMED names, in
    that order, each once.  A code id the catalog lacks raises ScriptError,
    since no module could register it."""

    found: list[str] = []
    for code in named:
        script = SHIPPED_SCRIPTS.get(code)
        if script is None:
            raise ScriptError(
                f"no script the image tool ships registers the code {code!r} "
                f"(the scripts are {', '.join(sorted(SHIPPED_SCRIPTS)) or 'none'})"
            )
        if script.module not in found:
            found.append(script.module)
    return tuple(found)


def held(image_modules: Iterable[str]) -> tuple[str, ...]:
    """The shipped scripts' modules among IMAGE_MODULES, in the order they
    appear: the scripts an image holds, which its enrollment boot loads so
    that the guest finds their code ids registered."""

    shipped = {script.module for script in SHIPPED_SCRIPTS.values()}
    found: list[str] = []
    for module in image_modules:
        if module in shipped and module not in found:
            found.append(module)
    return tuple(found)


def check(script: ShippedScript, *, megapad: Path | None = None) -> list[str]:
    """What keeps SCRIPT from the strict bar: the checker's problems with its
    module, a line each, or none (toolchain/language/measure.py's
    module_problems, with its step word held to ( input -- output status ))."""

    from toolchain.language.measure import module_problems
    from toolchain.language.vocabulary import megapad_root

    return module_problems(
        SOURCE_ROOT,
        megapad if megapad is not None else megapad_root(AKASHIC_ROOT),
        script.module,
        {script.step: STEP_EFFECT},
    )
