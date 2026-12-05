#!/usr/bin/env python3
"""Count the guest steps Akashic's JavaScript engine takes.

A Test262 execution runs as test_javascript_engine runs it: a fresh
machine with 16 MiB of extended memory, a fresh realm with the Test262 host
bindings and the pinned harness loaded as guest JavaScript.  Its figure is
the steps of the test file's own JS-EVAL.  Harness loading is reported
apart, summed over the selection.

A stress script runs in a fresh realm without the harness.  Its figure is
the steps of its JS-EVAL, and the growth of XMEM-HERE across that
evaluation shows how much fresh memory it took from the allocator.

Usage:
  measure_javascript.py [--group starter|number|operators|all]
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


def open_realm(runtime, harness: bool) -> int:
    forth(runtime, "JA JOPEN")
    forth(runtime, """' JPRINT S" print" JA @ JS-BIND-HOST THROW""")
    total, _ = evaluate(runtime, b"$262 = { global: this };", 5_000_000)
    if harness:
        for name in ("assert", "sta"):
            steps, report = evaluate(runtime, (FIXTURES / f"harness/{name}.js").read_bytes(), 50_000_000)
            assert report.split()[-1] == "0", report
            total += steps
    return total


def cases(group: str):
    os.environ["AKASHIC_TEST262_GROUP"] = group
    import test_javascript_engine as tje
    for param in tje.selected_cases():
        path, mode, expected = param.values
        yield path, mode, expected, tje.OPERATOR_STEP_LIMITS.get(path, 5_000_000)


def measure_group(group: str) -> dict:
    rows = {}
    harness_steps = 0
    for path, mode, expected, budget in cases(group):
        runtime = machine()
        harness_steps += open_realm(runtime, mode != "raw")
        source = (FIXTURES / path).read_bytes()
        if mode == "strict":
            source = b'"use strict";\n' + source
        steps, report = evaluate(runtime, source, budget)
        status = int(report.split()[-1]) if steps is not None else None
        rows[f"{path}-{mode}"] = {"steps": steps, "status": status,
                                  "expected": expected[0], "report": report[-120:]}
        print(f"{steps if steps is not None else 'failed':>12} {status} {path}-{mode}", flush=True)
    passed = sum(1 for row in rows.values() if row["status"] == row["expected"])
    total = sum(row["steps"] or 0 for row in rows.values())
    print(f"{group}: {passed}/{len(rows)} executions as expected, "
          f"{total:,} case steps, {harness_steps:,} realm and harness steps")
    return {"executions": rows, "case_steps": total, "harness_steps": harness_steps}


def measure_stress(name: str, count: int | None) -> dict:
    default, template = STRESS[name]
    count = default if count is None else count
    runtime = machine()
    open_realm(runtime, False)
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
    parser.add_argument("--group", choices=("starter", "number", "operators", "all"))
    parser.add_argument("--stress", action="append", default=[], metavar="NAME[=COUNT]")
    parser.add_argument("--json", type=Path)
    args = parser.parse_args()
    report = {}
    groups = ("starter", "operators") if args.group == "all" else (args.group,) if args.group else ()
    for group in groups:
        report[group] = measure_group(group)
    for item in args.stress:
        name, _, count = item.partition("=")
        report[f"stress:{item}"] = measure_stress(name, int(count) if count else None)
    if args.json:
        args.json.write_text(json.dumps(report, indent=1) + "\n")


if __name__ == "__main__":
    main()
