# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Part 1d shipped Akashic library inventory for Workshop system volumes.

Matches Appendix A of fantasy-engine/dev/PLAN.md (with Part 9f search/ and
Part 5f knowledge/concept-map.f added as shipped).  Workshop binds all of
these libraries read-only on its system volume (both .f sources and .ft
token forms) whether or not Workshop's own applets load them at boot.
"""

from __future__ import annotations

from .megapad import SOURCE_ROOT

# Groups where every .f module under akashic/<group>/ ships in 0.1.0.
_FULL_SHIPPED_GROUPS = frozenset(
    {
        "atproto",
        "cbor",
        "concurrency",
        "css",
        "font",
        "interop",
        "liraq",
        "markup",
        "media",
        "numeric",
        "pdf",
        "persistence",
        "runtime",
        "sandbox",
        "scripts",
        "search",
        "security",
        "syndication",
        "text",
        "web",
    }
)

# Subset groups from Appendix A: explicit inclusions or exclusions.
_MATH_EXCLUDED = frozenset(
    {
        "math/filter.f",
        "math/fp-convert.f",
        "math/interp.f",
        "math/mat2d.f",
        "math/rect.f",
        "math/regression.f",
        "math/timeseries.f",
        "math/vec2.f",
    }
)
_NET_EXCLUDED = frozenset({"net/ax25-port.f"})
_UTILS_EXCLUDED = frozenset({"utils/itc.f"})
_RENDER_INCLUDED = frozenset(
    {
        "render/png.f",
        "render/qoi.f",
        "render/qoi-rows.f",
        "render/surface.f",
    }
)
_KNOWLEDGE_INCLUDED = frozenset({"knowledge/concept-map.f"})
_TUI_EXCLUDED_PREFIXES = (
    "tui/applets/soundlab/",
    "tui/applets/observatory/",
    "tui/applets/worlds/",
    "tui/applets/folio/",
    "tui/game/",
)
_TUI_EXCLUDED_FILES = frozenset(
    {
        "tui/widgets/status.f",
        "tui/widgets/toast.f",
        "tui/widgets/data-graphics.f",
    }
)


def is_shipped_library(relpath: str) -> bool:
    """Return whether RELPATH (relative to SOURCE_ROOT) ships in 0.1.0."""

    if not relpath.endswith(".f") or "/" not in relpath:
        return False
    group = relpath.split("/", 1)[0]
    if group in _FULL_SHIPPED_GROUPS:
        return True
    if group == "math":
        return relpath not in _MATH_EXCLUDED
    if group == "net":
        return relpath not in _NET_EXCLUDED
    if group == "utils":
        return relpath not in _UTILS_EXCLUDED
    if group == "render":
        return relpath in _RENDER_INCLUDED
    if group == "knowledge":
        return relpath in _KNOWLEDGE_INCLUDED
    if group == "tui":
        if relpath in _TUI_EXCLUDED_FILES:
            return False
        if any(relpath.startswith(prefix) for prefix in _TUI_EXCLUDED_PREFIXES):
            return False
        return True
    return False


def shipped_library_modules() -> tuple[str, ...]:
    """Return all Part 1d shipped .f module paths relative to SOURCE_ROOT."""

    found: list[str] = []
    for path in sorted(SOURCE_ROOT.rglob("*.f")):
        rel = path.relative_to(SOURCE_ROOT).as_posix()
        if is_shipped_library(rel):
            found.append(rel)
    return tuple(found)
