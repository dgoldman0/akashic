# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The findings ratchet: Uroko's checker over the plain library.

The checker (``toolchain/language``, described in
``docs/language/checker.md``) runs over every library module with GUARDED
undefined, as its measurement's main figures do, and its results must match
the baseline in ``language_checker_counts.json``.

The categories that mean defects are held by name: the inferred effects
that mismatch their comments, the definitions not inferred because their
result depth varies, their loop changes the stack depth or they misuse the
return stack, and every type of finding.  The baseline lists each such
definition as its module and word.  A name the checker reports that the
list lacks fails the test, whether a change made a new defect or renamed a
word that holds one, and so does a listed name that has left its category,
until the baseline drops it.  A name kept on purpose carries a one-line
reason: a path that ends in THROW, declared alternatives the checker cannot
route, or an effect that varies by design.  A real defect carries none and
leaves the list when its fix lands.  Review rejects a commit that adds a
name.

The other categories are counted.  A count that grows is a regression; a
count that falls is a gain, which the baseline records so that it holds.
Either way the baseline changes in the same commit as the change that
moves it, written by::

    python3 -m toolchain.language.measure --groups library --no-strict \\
        --ratchet local_testing/language_checker_counts.json

which keeps the reasons of the names that stay.
"""

from __future__ import annotations

import json
from pathlib import Path

import pytest

from akashic_path import AKASHIC_ROOT  # noqa: E402  (also puts the root on the path)

from toolchain.language.measure import build, ratchet_counts, ratchet_names  # noqa: E402
from toolchain.language.vocabulary import megapad_root  # noqa: E402

BASELINE = Path(__file__).with_name("language_checker_counts.json")
MEGAPAD_ROOT = megapad_root(Path(__file__).absolute().parents[1])
REWRITE = (".  Rewrite local_testing/language_checker_counts.json in the commit that"
           " moves them (see this file's docstring).")


@pytest.fixture(scope="module")
def measured():
    if not (MEGAPAD_ROOT / "kdos.f").is_file():
        pytest.skip("MegaPad checkout not found; set MEGAPAD_ROOT")
    baseline = json.loads(BASELINE.read_text(encoding="utf-8"))
    return baseline, build(AKASHIC_ROOT, MEGAPAD_ROOT, [], ["library"])


def test_the_checkers_counts_over_the_library_do_not_move_unrecorded(measured):
    baseline, checker = measured
    listed = baseline["counts"]
    counts = ratchet_counts(checker)
    grew = {name: (listed.get(name, 0), number) for name, number in counts.items()
            if number > listed.get(name, 0)}
    fell = {name: (number, counts.get(name, 0)) for name, number in listed.items()
            if counts.get(name, 0) < number}
    message = []
    if grew:
        message.append("grew, from the baseline to now: " + ", ".join(
            f"{name} {was} -> {now}" for name, (was, now) in sorted(grew.items())))
    if fell:
        message.append("fell, which the baseline must record: " + ", ".join(
            f"{name} {was} -> {now}" for name, (was, now) in sorted(fell.items())))
    assert not message, "; ".join(message) + REWRITE


def test_the_checkers_defects_over_the_library_are_the_listed_names(measured):
    baseline, checker = measured
    listed = baseline["names"]
    names = ratchet_names(checker)
    message = []
    for category in sorted(set(listed) | set(names)):
        now = set(names.get(category, ()))
        before = set(listed.get(category, {}))
        if now - before:
            message.append(f"new in {category!r}, a defect or a renamed word that holds one: "
                           + ", ".join(sorted(now - before)))
        if before - now:
            message.append(f"gone from {category!r}, which the baseline must drop: "
                           + ", ".join(sorted(before - now)))
    assert not message, "; ".join(message) + REWRITE


def test_each_reason_for_keeping_a_name_is_one_line():
    listed = json.loads(BASELINE.read_text(encoding="utf-8"))["names"]
    long = [name for entries in listed.values() for name, reason in entries.items()
            if "\n" in reason]
    assert not long
