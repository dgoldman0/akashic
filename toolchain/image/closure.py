#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Shared parser and resolver for Akashic Forth dependency markers.

KDOS recognizes line-leading uppercase ``REQUIRE`` and ``PROVIDED`` markers
separated by ASCII spaces.  Keeping that exact grammar here prevents packaging,
architecture checks, and direct dependency tests from inventing subtly different
graphs.

A component declares a module it loads after the boot, the first time it is
used, with a line-leading ``LATER-ROOT`` (``akashic/utils/later-root.f``), in
the same grammar: the image tool takes the later roots of a boot from the
modules the boot loads (:func:`later_roots`).
"""

from __future__ import annotations

import posixpath
import re
from collections.abc import Mapping
from dataclasses import dataclass
from pathlib import Path


REQUIRE_RE = re.compile(r"^ *REQUIRE +([^ \r\n]+)", re.MULTILINE)
PROVIDED_RE = re.compile(r"^ *PROVIDED +([^ \r\n]+)", re.MULTILINE)
MODULE_KEY_BYTES = 23
# A later root's declaration: LATER-ROOT, the name it defines, then the
# module's path from the module source's root, which begins with "/".
LATER_ROOT_RE = re.compile(r"^ *LATER-ROOT +[^ \r\n]+ +([^ \r\n]+)", re.MULTILINE)


@dataclass(frozen=True)
class DependencyMarker:
    requiring: str
    line: int
    raw: str
    normalized: str


def normalize_module(module: str, requiring: str | None = None) -> str:
    """Normalize a module token relative to its requiring source module."""
    if module.startswith("/"):
        normalized = posixpath.normpath(module.lstrip("/"))
    else:
        base = posixpath.dirname(requiring) if requiring else ""
        normalized = posixpath.normpath(posixpath.join(base, module))
    if normalized in {"", ".", ".."} or normalized.startswith("../"):
        raise ValueError(f"REQUIRE escapes Akashic source root: {module!r}")
    return normalized


def dependency_markers(text: str, requiring: str) -> tuple[DependencyMarker, ...]:
    """Return every REQUIRE occurrence, preserving its raw and normalized form."""
    return tuple(
        DependencyMarker(
            requiring=requiring,
            line=text.count("\n", 0, match.start()) + 1,
            raw=match.group(1),
            normalized=normalize_module(match.group(1), requiring),
        )
        for match in REQUIRE_RE.finditer(text)
    )


def module_key(module_id: str) -> bytes:
    """Return KDOS's exact bounded PROVIDED lookup key."""
    return module_id.encode("utf-8")[:MODULE_KEY_BYTES].ljust(
        MODULE_KEY_BYTES, b"\0"
    )


def _module_source_path(
    source_root: Path,
    module: str,
    external_modules: Mapping[str, Path] | None,
) -> Path:
    """Resolve one virtual module path without copying external sources."""
    if external_modules is not None and module in external_modules:
        return Path(external_modules[module])
    return source_root / module


def dependency_closure(
    source_root: Path,
    roots: tuple[str, ...],
    *,
    external_modules: Mapping[str, Path] | None = None,
) -> tuple[str, ...]:
    """Return the deterministic transitive REQUIRE closure for *roots*."""
    pending = [normalize_module(root) for root in reversed(roots)]
    seen: set[str] = set()

    while pending:
        module = pending.pop()
        if module in seen:
            continue
        host_path = _module_source_path(source_root, module, external_modules)
        if not host_path.is_file():
            raise FileNotFoundError(f"Missing Akashic module: {module}")
        seen.add(module)
        text = host_path.read_text(encoding="utf-8")
        dependencies = [
            marker.normalized for marker in dependency_markers(text, module)
        ]
        pending.extend(reversed(dependencies))

    return tuple(sorted(seen))


def later_root_markers(text: str, declaring: str) -> tuple[str, ...]:
    """Return the later roots a module's text declares, as module paths.

    A component loads its later root long after any load of its own has
    ended, from whatever directory the module source then has, so the path
    is named from the root; one without the leading "/" is refused rather
    than read from the declaring module's directory."""
    found = []
    for match in LATER_ROOT_RE.finditer(text):
        path = match.group(1)
        if not path.startswith("/"):
            raise ValueError(
                f"{declaring}: a later root is named from the module source's "
                f"root, with a leading /: {path!r}"
            )
        found.append(normalize_module(path))
    return tuple(found)


def later_roots(
    source_root: Path,
    roots: tuple[str, ...],
    *,
    external_modules: Mapping[str, Path] | None = None,
) -> tuple[str, ...]:
    """Return the later roots of a boot that loads *roots*.

    They are the later roots that the modules of the boot's closure declare,
    and those that a later root's own closure declares, each once, in the
    order the declaring modules sort, less any module the boot loads."""
    booted = set(
        dependency_closure(source_root, roots, external_modules=external_modules)
    )
    found: list[str] = []
    scanned: set[str] = set()
    pending = sorted(booted)
    while pending:
        module = pending.pop(0)
        if module in scanned:
            continue
        scanned.add(module)
        text = _module_source_path(source_root, module, external_modules).read_text(
            encoding="utf-8"
        )
        for later in later_root_markers(text, module):
            if later in booted or later in found:
                continue
            found.append(later)
            needs = dependency_closure(
                source_root, (later,), external_modules=external_modules
            )
            pending.extend(sorted(set(needs) - scanned))
    return tuple(found)


def dependency_order(
    source_root: Path,
    roots: tuple[str, ...],
    *,
    external_modules: Mapping[str, Path] | None = None,
) -> tuple[str, ...]:
    """Return dependencies before their requiring modules."""
    ordered: list[str] = []
    visited: set[str] = set()
    visiting: set[str] = set()

    def visit(module: str, requiring: str | None = None) -> None:
        normalized = normalize_module(module, requiring)
        if normalized in visited:
            return
        if normalized in visiting:
            raise RuntimeError(f"Cyclic linked REQUIRE dependency: {normalized}")
        host_path = _module_source_path(
            source_root, normalized, external_modules
        )
        if not host_path.is_file():
            raise FileNotFoundError(f"Missing Akashic module: {normalized}")
        visiting.add(normalized)
        text = host_path.read_text(encoding="utf-8")
        for marker in dependency_markers(text, normalized):
            visit(marker.raw, normalized)
        visiting.remove(normalized)
        visited.add(normalized)
        ordered.append(normalized)

    for root in roots:
        visit(root)
    return tuple(ordered)
