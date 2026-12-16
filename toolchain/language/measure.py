# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Measure the checker on Akashic's Forth.

Run from the Akashic checkout::

    python3 -m toolchain.language.measure --json report.json
    python3 -m toolchain.language.measure --groups library --placement lm1.txt

The run loads MegaPad's BIOS dictionary, KDOS, ``uroko.f`` and the system
modules as the base vocabulary, then every library file under ``akashic/`` in sorted order,
following each REQUIRE where it appears, then the Forth test drivers and
examples.  It reports how many colon definitions have an inferred effect,
how those compare with their stack comments, why the rest could not be
inferred, what the kind, span, token and return-stack checks found, and how
many declarations the source carries.

A second, strict run trusts no stack comment (release plan decision 32's
rule for placing a word on LM1) and counts the definitions whose effect it
works out from code all the way down.  ``--placement`` lists them.
"""

from __future__ import annotations

import argparse
import collections
import json
import re
import subprocess
import time
from pathlib import Path

from .checker import Checker, Record, Word
from .effects import Effect, uncounted_text
from .vocabulary import BASE_MODULES, megapad_root

PROPAGATED = "calls a word whose effect is unknown"

# The checker reads a comment that counts cells in words, such as
# "( eight-values -- )", as a count.  One that names a group of cells in
# words, such as "( geometry-fields status -- flag )" or "( -- same )",
# cannot match cell for cell however right it is.
_PROSE_RE = re.compile(
    r"(?<![a-z])(one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|"
    r"thirteen|fourteen|fifteen|sixteen|twenty|values|arguments|args|same|twice|"
    r"fields|results|cells)(?![a-z])"
)


def mismatch_kind(record: Record) -> str:
    text = uncounted_text((record.word.declared_text or "").lower())
    if _PROSE_RE.search(text):
        return "comment names cells in words"
    return "other"


def tracked_forth(root: Path, pattern: str) -> list[str]:
    listed = subprocess.run(
        ["git", "-C", str(root), "ls-files", "-z", "--", pattern],
        check=True, capture_output=True,
    ).stdout.decode("utf-8")
    return sorted(name for name in listed.split("\0") if name.endswith(".f"))


def _dependency_markers(root: Path):
    """KDOS's REQUIRE rule, from the image tool's closure."""
    from toolchain.image.closure import dependency_markers

    return dependency_markers


class Modules:
    """Each module's REQUIRE closure, in the order KDOS would load it.

    KDOS loads a module's REQUIREs where they appear, depth first, and
    loads each module once, so a module's dictionary holds the base
    vocabulary, then its closure in that order, then its own words.
    """

    def __init__(self, root: Path) -> None:
        self.root = root
        self.markers = _dependency_markers(root)
        self.texts: dict[str, str | None] = {}
        self.orders: dict[str, tuple[str, ...]] = {}
        self.missing: list[tuple[str, str]] = []

    def text(self, module: str) -> str | None:
        if module not in self.texts:
            path = self.root / module
            self.texts[module] = (path.read_text(encoding="utf-8", errors="replace")
                                  if path.is_file() else None)
        return self.texts[module]

    def requires(self, module: str) -> list[str]:
        text = self.text(module)
        if text is None:
            return []
        found = []
        try:
            markers = self.markers(text, module)
        except ValueError:
            return []
        for marker in markers:
            if self.text(marker.normalized) is None:
                self.missing.append((marker.normalized, module))
                continue
            found.append(marker.normalized)
        return found

    def order(self, module: str, visiting: frozenset = frozenset()) -> tuple[str, ...]:
        """The modules loaded before ``module``'s own text, in load order."""
        if module in self.orders:
            return self.orders[module]
        result: list[str] = []
        seen: set[str] = set()
        for dependency in self.requires(module):
            if dependency in visiting or dependency == module:
                continue  # a cycle: KDOS's PROVIDED guard stops it
            for item in self.order(dependency, visiting | {module}) + (dependency,):
                if item not in seen and item != module:
                    seen.add(item)
                    result.append(item)
        self.orders[module] = tuple(result)
        return self.orders[module]


def build(root: Path, megapad: Path, defines: list[str], groups: list[str],
          strict: bool = False) -> Checker:
    checker = Checker(strict=strict)
    checker.load_bios(megapad)
    checker.load_base(megapad, BASE_MODULES)
    for text in defines:
        checker.load_text(text, "(defines)")
    base_words = dict(checker.words)
    modules = Modules(root)
    exports: dict[str, dict] = {}

    def load(module: str, group: str) -> None:
        if module in exports:
            return
        exports[module] = {}  # a placeholder that breaks REQUIRE cycles
        order = modules.order(module)
        for dependency in order:
            load(dependency, group)
        visible = dict(base_words)
        for dependency in order:
            visible.update(exports.get(dependency, {}))
        text = modules.text(module)
        defined = checker.begin_module(visible, group_of(module, group))
        if text is not None:
            checker.load_text(text, module)
        exports[module] = defined

    checker.missing = modules.missing  # type: ignore[attr-defined]
    patterns = {
        "library": ["akashic/*.f"],
        "tests": ["local_testing/*.f", "examples/*.f"],
    }
    for group in groups:
        for pattern in patterns[group]:
            for module in tracked_forth(root, pattern):
                load(module, group)
    return checker


def group_of(module: str, requested: str) -> str:
    """Library modules count as library wherever they are first reached."""
    return "library" if module.startswith("akashic/") else requested


def effect_text(effect: Effect | None) -> str:
    if effect is None:
        return "-"
    if effect.variable:
        return "( variable )"

    def names(slots):
        out = []
        for slot in slots:
            if slot.passthrough is not None:
                out.append(f"in{slot.passthrough}")
            elif slot.const is not None:
                out.append(str(slot.const))
            else:
                out.append(slot.kind)
        return " ".join(out)

    ins = names(effect.inputs)
    alts = " | ".join(names(alt) for alt in effect.alts) if effect.alts else "never returns"
    return f"( {ins} -- {alts} )".replace("(  --", "( --").replace("--  )", "-- )")


def finding_type(finding) -> str:
    """The type a finding is counted and listed under."""
    key = finding.category
    if finding.category in ("kind", "managed rule", "return stack", "span"):
        key = f"{finding.category}: {finding.detail.split(':')[0]}"
        if finding.category == "return stack":
            key = f"return stack: {finding.detail}"
    if finding.category == "declaration":
        key = "declaration: " + re.sub(r"'[^']*'", "'…'", finding.detail.split(": ", 1)[-1])
    return key


def summarize(checker: Checker, group: str, examples: int) -> dict:
    records = [r for r in checker.records if r.group == group]
    total = len(records)
    inferred = [r for r in records if r.status == "inferred"]
    failed = [r for r in records if r.status == "failed"]
    comparison = collections.Counter(r.comparison for r in inferred)
    declared_only = collections.Counter(
        r.comparison for r in records if r.status == "failed"
    )
    direct = collections.Counter()
    roots = collections.Counter()
    category_examples: dict[str, list] = collections.defaultdict(list)
    root_examples: dict[str, list] = collections.defaultdict(list)
    for record in failed:
        failure = record.failure
        assert failure is not None
        if failure.category == PROPAGATED:
            roots[failure.root[0]] += 1
            if len(root_examples[failure.root[0]]) < examples:
                root_examples[failure.root[0]].append(_where(record, failure.line, failure.detail))
        else:
            direct[failure.category] += 1
            if len(category_examples[failure.category]) < examples:
                category_examples[failure.category].append(
                    _where(record, failure.line, failure.detail))
    detail_counts: dict[str, collections.Counter] = collections.defaultdict(collections.Counter)
    for record in failed:
        failure = record.failure
        if failure.category in ("undefined word", "BIOS word without a documented effect",
                                "computed PICK or ROLL depth", "EXECUTE of an unknown xt",
                                "CATCH of an unknown xt", "calls a word with a variable effect",
                                "deferred word without a declared effect"):
            detail_counts[failure.category][failure.detail.split(" (through")[0]] += 1
    mismatches = [r for r in inferred if r.comparison == "mismatch"]
    mismatch_kinds = collections.Counter(mismatch_kind(r) for r in mismatches)
    mismatch_examples = [
        {
            **_where(r, r.word.line, mismatch_kind(r)),
            "comment": f"( {r.word.declared_text} )",
            "inferred": effect_text(r.word.inferred),
        }
        for r in mismatches if mismatch_kind(r) == "other"
    ][: examples * 4]
    findings = collections.Counter()
    finding_examples: dict[str, list] = collections.defaultdict(list)
    for finding in checker.findings:
        if finding.group != group:
            continue
        key = finding_type(finding)
        findings[key] += 1
        if len(finding_examples[key]) < examples:
            finding_examples[key].append({
                "module": finding.module, "line": finding.line,
                "word": finding.word, "detail": finding.detail,
            })
    relying = sum(1 for r in inferred if r.relies_on_declared)
    typed_slots = [word for slot_group, word in checker.typed_slots if slot_group == group]
    declarations = {
        "definitions with declared kinds": sum(1 for r in records if r.declared_items),
        "declared items in stack comments": sum(r.declared_items for r in records),
        "typed slots": len(typed_slots),
        "typed slots holding tokens": sum(1 for w in typed_slots
                                          if w.holds is not None and w.holds.effect is not None),
        "kinds declared": sum(1 for kind_group, _ in checker.declared_kinds
                              if kind_group == group),
        "effects named": sum(1 for effect_group, _ in checker.named_effects
                             if effect_group == group),
        "calls through a declared token effect": sum(r.declared_tokens for r in records),
        "such calls by source": dict(sum((collections.Counter(r.declared_token_sources)
                                          for r in records), collections.Counter())),
        "definitions making such calls": sum(1 for r in records if r.declared_tokens),
        "token stores checked against a slot": sum(r.typed_stores_checked for r in records),
        "token stores of unknown tokens": sum(r.typed_stores_unchecked for r in records),
    }
    commented = sum(1 for r in records if r.word.declared is not None)
    preceding = sum(1 for r in records
                    if r.word.declared_reason == "comment on a preceding line")
    return {
        "definitions": total,
        "inferred": len(inferred),
        "failed": len(failed),
        "with a stack comment": commented,
        "comment on a preceding line": preceding,
        "comparison of inferred effects": dict(comparison.most_common()),
        "mismatches by comment form": dict(mismatch_kinds.most_common()),
        "comments of failed definitions": dict(declared_only.most_common()),
        "inferred relying on a comment-only callee": relying,
        "declarations": declarations,
        "failure categories": dict(direct.most_common()),
        "failure examples": category_examples,
        "propagated failures by root cause": dict(roots.most_common()),
        "propagated examples": root_examples,
        "failure details": {k: dict(v.most_common(15)) for k, v in detail_counts.items()},
        "mismatch examples": mismatch_examples,
        "findings": dict(findings.most_common()),
        "finding examples": finding_examples,
    }


# The categories whose definitions are defects unless a reason says
# otherwise: effects that mismatch their comments, definitions whose depth
# varies at their end or around a loop or that misuse the return stack, and
# the findings.  The ratchet lists their definitions by name and counts the
# rest.
NAMED_FAILURES = ("result depth varies", "loop changes the stack depth", "return stack misuse")


def is_named_category(category: str) -> bool:
    """Whether the ratchet lists a category's definitions by name."""
    return (category == "mismatch" or category.startswith("finding: ")
            or category in {f"not inferred: {failure}" for failure in NAMED_FAILURES})


def ratchet_counts(checker: Checker, group: str = "library") -> dict[str, int]:
    """The counts the findings ratchet holds for one group.

    They are the definitions not inferred, in all and by the category of
    their own failure, with those that fail through a callee counted
    together, for the categories the ratchet does not list by name
    (ratchet_names).  None of them should grow, and each fall is recorded,
    so the baseline keeps every gain.
    """
    part = summarize(checker, group, 0)
    counts = {"not inferred": part["failed"]}
    for category, number in part["failure categories"].items():
        counts[f"not inferred: {category}"] = number
    propagated = sum(part["propagated failures by root cause"].values())
    if propagated:
        counts["not inferred: through a callee that fails"] = propagated
    return dict(sorted((category, number) for category, number in counts.items()
                       if not is_named_category(category)))


def ratchet_names(checker: Checker, group: str = "library") -> dict[str, list[str]]:
    """The definitions the findings ratchet lists, by category.

    Each is named by its module and word, as "akashic/net/http.f
    HTTP-DNS-LOOKUP", for the inferred effects that mismatch their
    comments, the definitions not inferred for a depth that varies or a
    return stack misused, and each type of finding.  A name that occurs
    again in its category, as two findings in one word do, is numbered:
    "... _WV-DRAW-ENVELOPE #2".
    """
    found: dict[str, list[str]] = collections.defaultdict(list)
    for record in checker.records:
        if record.group != group:
            continue
        name = f"{record.word.module} {record.word.name}"
        if record.status == "inferred" and record.comparison == "mismatch":
            found["mismatch"].append(name)
        elif record.status == "failed" and record.failure.category in NAMED_FAILURES:
            found[f"not inferred: {record.failure.category}"].append(name)
    for finding in checker.findings:
        if finding.group == group:
            found[f"finding: {finding_type(finding)}"].append(
                f"{finding.module} {finding.word or '(top level)'}")
    listed = {}
    for category, names in sorted(found.items()):
        seen: collections.Counter = collections.Counter()
        numbered = []
        for name in sorted(names):
            seen[name] += 1
            numbered.append(name if seen[name] == 1 else f"{name} #{seen[name]}")
        listed[category] = numbered
    return listed


def ratchet_baseline(checker: Checker, megapad: Path, group: str = "library",
                     previous: dict | None = None) -> dict:
    """The ratchet's baseline file: the counts and the names, with what
    they were measured on.  A name keeps the reason PREVIOUS, the baseline
    before, gives it; a new name has none."""
    part = summarize(checker, group, 0)
    revision = subprocess.run(["git", "-C", str(megapad), "rev-parse", "HEAD"],
                              capture_output=True, text=True).stdout.strip()
    reasons = {(category, name): reason
               for category, entries in ((previous or {}).get("names") or {}).items()
               for name, reason in entries.items()}
    return {
        "measured": f"Akashic's {group} group, with GUARDED undefined, on MegaPad "
                    f"{revision or 'of unknown revision'}",
        "definitions": part["definitions"],
        "inferred": part["inferred"],
        "counts": ratchet_counts(checker, group),
        "names": {category: {name: reasons.get((category, name), "") for name in names}
                  for category, names in ratchet_names(checker, group).items()},
    }


def sample(checker: Checker, root: Path, group: str, category: str, count: int,
           seed: int) -> str:
    """A fixed random sample of one category's definitions, with their source.

    The category is a comparison ("mismatch"), a failure category, or a
    finding category such as "kind" or "span".
    """
    import random

    chosen = []
    for record in checker.records:
        if record.group != group:
            continue
        failure = record.failure.category if record.failure else None
        kinds = {f.category for f in record.findings}
        if category == "mismatch other":
            if record.comparison == "mismatch" and mismatch_kind(record) == "other":
                chosen.append(record)
        elif category in (record.comparison, failure) or category in kinds:
            chosen.append(record)
    picked = random.Random(seed).sample(chosen, min(count, len(chosen)))
    out = [f"{category}: {len(chosen)} definitions, {len(picked)} sampled (seed {seed})"]
    for record in sorted(picked, key=lambda r: (r.word.module, r.word.line)):
        word = record.word
        lines = (root / word.module).read_text(encoding="utf-8").split("\n")
        verdict = f"{record.status}, {record.comparison}"
        if record.failure:
            verdict += f"; {record.failure.category}: {record.failure.detail} (line {record.failure.line})"
        out.append(f"\n--- {word.module}:{word.line} {word.name}: {verdict}")
        out.append(f"    inferred {effect_text(word.inferred)}")
        for finding in record.findings:
            out.append(f"    finding at {finding.line}: {finding.category}: {finding.detail}")
        for number in range(word.line, (word.end_line or word.line) + 1):
            out.append(f"{number:6} {lines[number - 1]}")
    return "\n".join(out)


def placement(strict: Checker, group: str, examples: int) -> tuple[dict, list[Record]]:
    """Decision 32's rule, measured on a strict run.

    A definition qualifies when the strict run infers its effect and no
    definition at or below it runs a token whose effect only a declaration
    states: a token read from a typed slot, a typed token input or a
    deferred word.  The second count also admits those declared effects,
    which every store the checker sees is compared with.
    """
    records = [r for r in strict.records if r.group == group]
    total = len(records)
    inferred = [r for r in records if r.status == "inferred"]
    memo: dict[int, bool] = {}
    qualifying = [r for r in inferred if _code_all_the_way_down(r.word, memo)]
    failed = collections.Counter()
    roots = collections.Counter()
    for record in records:
        if record.status != "failed":
            continue
        failure = record.failure
        if failure.category == PROPAGATED:
            roots[failure.root[0]] += 1
        else:
            failed[failure.category] += 1
    by_area = collections.Counter(_area(r.word.module) for r in qualifying)
    totals = collections.Counter(_area(r.word.module) for r in records)
    resting = [r for r in inferred if r.word.record is not None and r.declared_tokens]
    summary = {
        "definitions": total,
        "inferred in the strict run": len(inferred),
        "qualify for LM1": len(qualifying),
        "share qualifying": round(100 * len(qualifying) / max(total, 1), 1),
        "share inferred in the strict run": round(100 * len(inferred) / max(total, 1), 1),
        "inferred, making a declared token call themselves": len(resting),
        "failure categories": dict(failed.most_common()),
        "propagated failures by root cause": dict(roots.most_common()),
        "qualifying by area": {area: [by_area[area], totals[area]]
                               for area, _ in totals.most_common()},
    }
    return summary, qualifying


def _area(module: str) -> str:
    parts = module.split("/")
    return parts[1] if len(parts) > 2 else module


def _code_all_the_way_down(word: Word, memo: dict) -> bool:
    """Whether a strict-run effect rests on code at and below this word.

    Base words count, since their effects are given.  A source word counts
    when the strict run inferred it, it ran no token whose effect only a
    declaration states, and every word its analysis ran counts in turn: the
    words it calls, the known tokens it executes, and the words it inlines.
    A word that runs a token it is given is inlined at each call site, and
    what its body runs there is recorded with the caller, so it counts as
    code.  Naming a token without running it leaves the effect unchanged.
    """
    key = id(word)
    if key in memo:
        return memo[key]
    if word.origin != "source":
        return True
    if word.kind == "defer":
        return False  # whatever token IS stored last runs
    if word.kind != "colon" or word.higher_order:
        return True  # data words have exact effects; inlined words count at the caller
    memo[key] = True  # a word that calls itself does not undo its own result
    record = word.record
    result = word.inferred is not None and (record is None or record.declared_tokens == 0)
    if result and record is not None:
        for callee in record.ran.values():
            if callee is not word and not _code_all_the_way_down(callee, memo):
                result = False
                break
    memo[key] = result
    return result


def _module_run(root: Path, megapad: Path, module: str, strict: bool):
    """A checker that loaded MODULE after the base vocabulary and its
    REQUIRE closure, as an image loads it; the closure's modules that
    are not there; and the words the module's top level names that are
    not defined."""
    checker = Checker(strict=strict)
    checker.load_bios(megapad)
    checker.load_base(megapad, BASE_MODULES)
    base_words = dict(checker.words)
    modules = Modules(root)
    exports: dict[str, dict] = {}
    undefined: dict[str, int] = {}

    def load(name: str) -> None:
        if name in exports:
            return
        exports[name] = {}  # a placeholder that breaks REQUIRE cycles
        order = modules.order(name)
        for dependency in order:
            load(dependency)
        visible = dict(base_words)
        for dependency in order:
            visible.update(exports.get(dependency, {}))
        before = dict(checker.top_undefined)
        defined = checker.begin_module(visible, "module" if name == module else "library")
        checker.load_text(modules.text(name) or "", name)
        if name == module:
            undefined.update({token: count - before.get(token, 0)
                              for token, count in checker.top_undefined.items()
                              if count > before.get(token, 0)})
        exports[name] = defined

    load(module)
    return checker, list(modules.missing), undefined


def module_problems(root: Path, megapad: Path, module: str,
                    effects: dict[str, str] | None = None) -> list[str]:
    """What keeps one module from decision 32's strict bar, a line each.

    MODULE, an Akashic module path such as ``scripts/devtools/done.f``
    under ROOT, the folder of Akashic's modules, loads after the base
    vocabulary and its REQUIRE closure, as an image loads it, in an
    ordinary run and a strict one.  Each of its own colon definitions
    must have its effect worked out from its code all the way down (the
    strict run infers it, and it rests on no word or token whose effect
    only a declaration states), match its stack comment, and carry no
    finding; the module's top level must name no word its closure lacks;
    and each word EFFECTS names must be one of the module's definitions
    whose inferred effect has the shape of the stack comment given for
    it, such as ``input -- output status``.  An empty list says the
    module meets the bar.  The bar proves a module's stack contracts, not
    what its code may reach.
    """
    from .effects import parse_effect

    if not (root / module).is_file():
        return [f"{module}: no such module"]
    plain, missing, undefined = _module_run(root, megapad, module, strict=False)
    strict_run, _missing, _undefined = _module_run(root, megapad, module, strict=True)
    problems = [f"{requiring} requires {name}, which is not there"
                for name, requiring in missing]
    problems += [f"{module}: its top level names {token}, which is not defined"
                 for token in sorted(undefined)]
    memo: dict[int, bool] = {}
    strict_records = {record.word.name.upper(): record
                      for record in strict_run.records if record.word.module == module}
    for record in (r for r in plain.records if r.word.module == module):
        name = record.word.name
        where = f"{module}:{record.word.line} {name}"
        if record.comparison == "mismatch":
            comment = (record.word.declared_text or "").strip()
            if not comment.startswith("("):
                comment = f"( {comment} )"
            problems.append(f"{where}: its effect {effect_text(record.word.inferred)} "
                            f"mismatches its comment {comment}")
        problems += [f"{where}: {finding.category}: {finding.detail}"
                     for finding in record.findings]
        strict_record = strict_records.get(name.upper())
        if strict_record is None or strict_record.status != "inferred":
            failure = strict_record.failure if strict_record is not None else None
            detail = f"{failure.category}: {failure.detail}" if failure else "not analyzed"
            problems.append(f"{where}: the strict run does not work out its effect ({detail})")
        elif not _code_all_the_way_down(strict_record.word, memo):
            problems.append(f"{where}: its effect rests on a word or token whose effect "
                            "only a declaration states")
    for word, comment in (effects or {}).items():
        record = strict_records.get(word.upper())
        wanted = parse_effect(f" {comment} ").effect
        if record is None:
            problems.append(f"{module}: defines no word {word}")
        elif (record.word.inferred is None or wanted is None
              or record.word.inferred.shape() != wanted.shape()):
            problems.append(f"{module}: {word} has the effect "
                            f"{effect_text(record.word.inferred)}, not ( {comment} )")
    return problems


def _where(record: Record, line: int | None, detail: str) -> dict:
    return {"module": record.word.module, "line": line or record.word.line,
            "word": record.word.name, "detail": detail}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    here = Path(__file__).absolute().parents[2]
    parser.add_argument("--akashic", type=Path, default=here)
    parser.add_argument("--megapad", type=Path, default=megapad_root(here),
                        help="MegaPad checkout (default: MEGAPAD_ROOT, else beside Akashic)")
    parser.add_argument("--json", type=Path)
    parser.add_argument("--examples", type=int, default=6)
    parser.add_argument("--guarded", action="store_true",
                        help="define GUARDED as the test profiles do")
    parser.add_argument("--groups", default="library,tests")
    parser.add_argument("--sample", metavar="CATEGORY",
                        help="print a random sample of one category's definitions")
    parser.add_argument("--count", type=int, default=20)
    parser.add_argument("--seed", type=int, default=20261120)
    parser.add_argument("--strict", action="store_true",
                        help="with --sample, draw from the strict run")
    parser.add_argument("--placement", type=Path,
                        help="write the definitions that qualify for LM1, one per line")
    parser.add_argument("--no-strict", action="store_true", help="skip the strict run")
    parser.add_argument("--ratchet", type=Path, metavar="BASELINE",
                        help="write the findings ratchet's baseline of the plain library's counts and names")
    args = parser.parse_args(argv)
    defines = ["-1 CONSTANT GUARDED"] if args.guarded else []
    started = time.monotonic()
    groups = args.groups.split(",")
    if args.ratchet and (args.guarded or "library" not in groups):
        parser.error("--ratchet measures the plain library: include it and leave out --guarded")
    if args.sample:
        checker = build(args.akashic, args.megapad, defines, groups, strict=args.strict)
        print(sample(checker, args.akashic, groups[0], args.sample, args.count, args.seed))
        return 0
    checker = build(args.akashic, args.megapad, defines, groups)
    elapsed = time.monotonic() - started
    strict = None
    if not args.no_strict:
        strict = build(args.akashic, args.megapad, defines, groups, strict=True)
    report = {
        "seconds": round(elapsed, 1),
        "guarded": args.guarded,
        "unknown [IF] conditions": checker.unknown_conditions,
        "missing modules": [list(m) for m in checker.missing[:20]],
        "undefined at top level": dict(collections.Counter(checker.top_undefined).most_common(20)),
        "base": summarize(checker, "base", args.examples),
    }
    qualifying_lists = {}
    for group in groups:
        report[group] = summarize(checker, group, args.examples)
        if strict is not None:
            report[group]["placement"], qualifying_lists[group] = placement(
                strict, group, args.examples)
    report["seconds"] = round(time.monotonic() - started, 1)
    if args.placement and strict is not None:
        lines_out = [f"{r.word.module}:{r.word.line} {r.word.name}"
                     for group in groups for r in qualifying_lists[group]]
        args.placement.parent.mkdir(parents=True, exist_ok=True)
        args.placement.write_text("\n".join(lines_out) + "\n")
    if args.json:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(report, indent=1, default=str))
    if args.ratchet:
        previous = (json.loads(args.ratchet.read_text(encoding="utf-8"))
                    if args.ratchet.is_file() else None)
        args.ratchet.write_text(json.dumps(
            ratchet_baseline(checker, args.megapad, previous=previous),
            indent=1, ensure_ascii=False) + "\n")
    for group in groups:
        part = report[group]
        print(f"{group}: {part['definitions']} definitions, {part['inferred']} inferred "
              f"({100 * part['inferred'] / max(part['definitions'], 1):.1f}%), "
              f"{part['failed']} not inferred")
        print("  comparison:", part["comparison of inferred effects"])
        print("  failures:", part["failure categories"])
        print("  propagated roots:", part["propagated failures by root cause"])
        print("  findings:", part["findings"])
        print("  declarations:", part["declarations"])
        if "placement" in part:
            strict_part = part["placement"]
            print(f"  strict: {strict_part['inferred in the strict run']} inferred, "
                  f"{strict_part['qualify for LM1']} qualify for LM1 "
                  f"({strict_part['share qualifying']}%)")
    print(f"{report['seconds']:.1f} s")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
