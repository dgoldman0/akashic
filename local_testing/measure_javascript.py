#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Count the guest steps Akashic's JavaScript engine takes.

A Test262 execution runs as test_javascript_engine runs it: in a forked
copy of a machine with 16 MiB of extended memory whose fresh realm has the
Test262 host bindings and the pinned harness loaded as guest JavaScript.
Its figure is the steps of the test file's own JS-EVAL.  Loading a realm
with the harness is reported once.

A stress script runs in a fresh realm without the harness.  Its figure is
the steps of its JS-EVAL, and the growth of XMEM-HERE across that
evaluation shows how much fresh memory it took from the allocator.

Usage:
  measure_javascript.py [--group starter|number|operators|language|all]
                        [--stress NAME[=COUNT] ...] [--json PATH]
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from native_forth import NativeForth, SimulatorError, StackError  # noqa: E402

FIXTURES = HERE / "fixtures/test262"
CASE_LISTS = HERE.parent / "docs/javascript"


# Each stress script takes its iteration count as N and leaves a value
# the caller can check.  The defaults are the sizes the unit checks.
STRESS = {
    "additions": (1_000_000, "var sum = 0; for (var i = 0; i < N; i++) { sum = sum + i; } sum"),
    "string": (4_000, "var s = ''; for (var i = 0; i < N; i++) { s += 'ab'; } s.length"),
    "properties": (2_000, "var o = {}; for (var i = 0; i < N; i++) { o['k' + i] = i; }"
                   " var t = 0; for (var j = 0; j < N; j++) { t = t + o['k' + j]; }"
                   " for (var c = 0; c < 10 * N; c++) { var p = {a: c, b: 1}; p.d = p.a + p.b; t = t + p.d; } t"),
    "closures": (20_000, "var total = 0; for (var i = 0; i < N; i++) {"
                 " var add = function (x) { return function (y) { return x + y; }; };"
                 " total = total + add(i)(1); } total"),
    "recursion": (0, "function down(n) { return down(n + 1) + 1; }"
                  " var caught = 0; try { down(0); } catch (e) { caught = e instanceof RangeError; } caught"),
}


def machine():
    import test_javascript_engine as tje
    return NativeForth(("javascript/engine.f",), external_size=16 << 20,
                       prelude=tje.PRELUDE + tje.TEST262_HOST).machine()


def forth(runtime, line: str, budget: int = 50_000_000):
    """Run LINE and return its steps, or None when it failed, and its output."""
    try:
        result = runtime.evaluate((line + "\n").encode(), source_name="measure",
                                  step_budget=budget)
        steps = result.semantic_steps
        error = ""
    except (SimulatorError, StackError) as exc:
        steps = None
        error = f" ?? {type(exc).__name__}: {exc}"
    return steps, runtime.drain_uart_output().decode(errors="replace") + error


def evaluate(runtime, source: bytes, budget: int):
    """Evaluate SOURCE in context JA; return steps and the REPORT line."""
    _, out = forth(runtime, f"{len(source)} ALLOCATE THROW U. CR")
    address = int(out.split()[0])
    runtime.memory.write_bytes(address, source)
    steps, out = forth(runtime, f"{address} {len(source)} JA @ JS-EVAL", budget)
    if steps is None:
        return None, out.strip()
    _, report = forth(runtime, "REPORT")
    forth(runtime, f"{address} FREE")
    return steps, report.strip()


# The unit gives the recursion check a 2 MiB budget; the others use JBUDGET.
STRESS_BUDGETS = {"recursion": 2 << 20}


def open_realm(runtime, harness: bool, budget: int | None = None) -> int:
    forth(runtime, f"{budget} JA JOPEN-WITH" if budget else "JA JOPEN")
    forth(runtime, """' JPRINT S" print" JA @ JS-BIND-HOST THROW""")
    total, _ = evaluate(runtime, b"$262 = { global: this };", 5_000_000)
    if harness:
        for name in ("assert", "sta"):
            steps, report = evaluate(runtime, (FIXTURES / f"harness/{name}.js").read_bytes(), 50_000_000)
            assert report.split()[-1] == "0", report
            total += steps
    return total


def measure_group(group: str) -> dict:
    """Each execution's steps, from the same forked realm images the unit uses."""
    import test_javascript_engine as tje
    images = tje.RealmImages()
    rows = {}
    for param in tje.selected_cases(group):
        path, mode, includes, expected = param.values
        report = images.execute(path, mode, includes, tje.OPERATOR_STEP_LIMITS.get(path, 5_000_000))
        status = int(report["result"].split()[-1])
        ok = status == 0 if expected[0] is None else (report["name"], report["phase"]) == expected
        rows[f"{path}-{mode}"] = {"steps": report["steps"], "status": status, "ok": ok}
        print(f"{report['steps']:>12} {status} {path}-{mode}", flush=True)
    runtime = machine()
    harness_steps = open_realm(runtime, True)
    passed = sum(1 for row in rows.values() if row["ok"])
    total = sum(row["steps"] for row in rows.values())
    print(f"{group}: {passed}/{len(rows)} executions as expected, "
          f"{total:,} case steps; a realm with the harness takes {harness_steps:,} steps to load")
    return {"executions": rows, "case_steps": total, "harness_steps": harness_steps}


def measure_stress(name: str, count: int | None) -> dict:
    default, template = STRESS[name]
    count = default if count is None else count
    runtime = machine()
    open_realm(runtime, False, STRESS_BUDGETS.get(name))
    _, before = forth(runtime, "XMEM-HERE @ U. CR")
    steps, report = evaluate(runtime, template.replace("N", str(count)).encode(), 10_000_000_000)
    _, after = forth(runtime, "XMEM-HERE @ U. CR")
    if steps is None or not after.split()[0].isdigit():
        print(f"{name} N={count}: failed: {report[-300:]}", flush=True)
        return {"count": count, "steps": None, "report": report[-400:]}
    grown = int(after.split()[0]) - int(before.split()[0])
    print(f"{name} N={count}: {steps if steps is not None else 'failed'} steps, "
          f"XMEM-HERE +{grown:,} bytes, {report[-160:]}", flush=True)
    return {"count": count, "steps": steps, "xmem_growth": grown, "report": report[-400:]}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--group", choices=("starter", "number", "operators", "language", "all"))
    parser.add_argument("--stress", action="append", default=[], metavar="NAME[=COUNT]")
    parser.add_argument("--json", type=Path)
    args = parser.parse_args()
    report = {}
    groups = ("starter", "operators", "language") if args.group == "all" else (args.group,) if args.group else ()
    for group in groups:
        report[group] = measure_group(group)
    for item in args.stress:
        name, _, count = item.partition("=")
        report[f"stress:{item}"] = measure_stress(name, int(count) if count else None)
    if args.json:
        args.json.write_text(json.dumps(report, indent=1) + "\n")


if __name__ == "__main__":
    main()
