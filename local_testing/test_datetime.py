#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Qualify the checked, state-free datetime replacement."""

from __future__ import annotations

import argparse
from datetime import date, timedelta
import re
import sys
import tempfile
from pathlib import Path


LOCAL_TESTING = Path(__file__).resolve().parent
ROOT = LOCAL_TESTING.parent
SOURCE = ROOT / "akashic" / "utils" / "datetime.f"
FIXTURE = LOCAL_TESTING / "datetime-test.f"
PROFILE = "checked-datetime"
IMAGE = Path(tempfile.gettempdir()) / "akashic-checked-datetime.img"
BOOT_MARKER = "DATETIME USERLAND READY"
BUNDLE_MARKER = "DATETIME BUNDLE READY"
PASS_MARKER = "DATETIME PASS"
MAX_PHASE_STEPS = 120_000_000
EXT_MEM_SIZE = 64 << 20
NUM_CORES = 1

sys.path.insert(0, str(LOCAL_TESTING))
from toolchain.image.closure import dependency_order  # noqa: E402


MODULES = dependency_order(ROOT / "akashic", ("utils/datetime.f",))


def _forth_code(source: str) -> str:
    return "\n".join(line.split("\\", 1)[0] for line in source.splitlines())


def _assert_physical_comments(path: Path, source: str) -> None:
    for line_number, line in enumerate(source.splitlines(), start=1):
        code = line.split("\\", 1)[0]
        if "(" in code:
            assert ")" in code.split("(", 1)[1], (
                "KDOS comments must close on their physical line: "
                f"{path}:{line_number}"
            )


def test_datetime_source_contract() -> None:
    source = SOURCE.read_text(encoding="utf-8")
    fixture = FIXTURE.read_text(encoding="utf-8")
    code = _forth_code(source)

    assert MODULES == ("utils/caller-span.f", "utils/datetime.f")
    assert re.findall(r"(?mi)^\s*REQUIRE\s+(\S+)", source) == [
        "caller-span.f"
    ]
    assert "PROVIDED akashic-datetime" in source
    assert not re.search(
        r"(?mi)^\s*(?:CREATE|VARIABLE|VALUE|DEFER|GUARD)\b", code
    )
    for word in (
        "DT-STATUS-VALID?",
        "DT-MONTH-DAYS",
        "DT-EPOCH-S>YMD",
        "DT-YMD>EPOCH-S",
        "DT-DATE-S",
        "DT-RFC3339-UTC-S",
        "DT-RFC3339?",
        "DT-RFC3339-ANY-CASE?",
        "DT-WEEKDAY",
        "DT-CLOCK-VALID?",
        "DT-NOW-MS",
        "DT-NOW-S",
    ):
        assert word in source
    for removed in (
        "DT-ISO8601",
        "DT-PARSE-ISO",
        "DT-EPOCH>YMD",
        "DT-YMD>EPOCH ",
        "DT-DATE ",
        "DT-TIME",
        "_DT-DIM@",
    ):
        assert removed not in source
    assert "CALLER-SPAN-STATUS" in source
    assert "DUP IF >R _DT-3DROP 0 R> EXIT THEN" in source

    tree = "\n".join(
        path.read_text(encoding="utf-8")
        for path in (ROOT / "akashic").rglob("*.f")
    )
    assert "DT-ISO8601" not in tree
    assert "DT-PARSE-ISO" not in tree
    assert "_DT-DIM@" not in tree
    assert "PROVIDED datetime-test" in fixture
    assert "9999-12-31T23:59:59Z" in fixture
    assert "DATETIME PASS" in fixture

    forbidden_line_parsers = re.compile(
        r"(?i)(?<![A-Za-z0-9_-])"
        r"(?:SOURCE|>IN|REFILL|PARSE|WORD|EVALUATE)"
        r"(?![A-Za-z0-9_-])"
    )
    for module in MODULES:
        module_source = (ROOT / "akashic" / module).read_text(
            encoding="utf-8"
        )
        assert not forbidden_line_parsers.search(_forth_code(module_source))
        _assert_physical_comments(ROOT / "akashic" / module, module_source)
    _assert_physical_comments(FIXTURE, fixture)


def test_signed_epoch_days_and_milliseconds():
    from native_forth import NativeForth

    forth = NativeForth(("utils/datetime.f",), external_size=4 << 20).shared()
    days = [-(1 << 63), -100_000_000, -719529, -719528, -719469, -719468,
            -146098, -146097, -146096, -1, 0, 1, 11016, 11017, 11018,
            146096, 146097, 146098, 100_000_000, (1 << 63) - 1]
    for year in (1, 4, 100, 400, 1900, 2000, 2100, 2400, 9999):
        for month, day in ((1, 1), (2, 28), (3, 1), (12, 31)):
            days.append((date(year, month, day) - date(1970, 1, 1)).days)
    expected = []
    program = []
    for n in days:
        era, offset = divmod(n, 146097)
        d = date(1970, 1, 1) + timedelta(days=offset)
        expected.append(f"{d.year + era * 400} {d.month} {d.day} {d.isoweekday()}")
        program.append(f"{n} DT-DAYS>YMD ROT . SWAP . . {n} DT-DAYS>WEEKDAY . CR")
    for ms in (-(1 << 63), -86400001, -86400000, -1, 0, 1, 86399999, 86400000, (1 << 63) - 1):
        days, remainder = divmod(ms, 86_400_000)
        expected.append(f"{remainder} {days}")
        program.append(f"{ms} DT-EPOCH-MS>DAY SWAP . . CR")
    program += ["0 DT-EPOCH-S>YMD . ROT . SWAP . . CR", "-1 DT-EPOCH-S>YMD . ROT . SWAP . . CR",
                "9999 12 31 DT-YMD>EPOCH-S . . CR", "253402300799 DT-WEEKDAY . . CR", "DEPTH . CR"]
    expected += ["0 1970 1 1", "4 0 0 0", "0 253402214400", "0 5", "0"]
    rows = forth.run(program, 500_000).decode().splitlines()
    assert [row.strip() for row in rows if row.strip()] == expected


# RFC 3339 date-times, with what DT-RFC3339? (T and Z upper case, as Atom
# asks) and DT-RFC3339-ANY-CASE? (the RFC's own grammar) answer.
RFC3339 = [
    ("1985-04-12T23:20:50.52Z", -1, -1),
    ("1996-12-19T16:39:57-08:00", -1, -1),
    ("1990-12-31T23:59:60Z", -1, -1),
    ("1937-01-01T12:00:27.87+00:20", -1, -1),
    ("0000-01-01T00:00:00Z", -1, -1),
    ("9999-12-31T23:59:59.999999999+23:59", -1, -1),
    ("2024-02-29T00:00:00Z", -1, -1),
    ("2000-02-29T00:00:00Z", -1, -1),
    ("1985-04-12t23:20:50z", 0, -1),
    ("1985-04-12T23:20:50z", 0, -1),
    ("1900-02-29T00:00:00Z", 0, 0),
    ("2026-02-30T00:00:00Z", 0, 0),
    ("2026-04-31T00:00:00Z", 0, 0),
    ("2026-13-01T00:00:00Z", 0, 0),
    ("2026-00-01T00:00:00Z", 0, 0),
    ("2026-01-00T00:00:00Z", 0, 0),
    ("2026-01-01T24:00:00Z", 0, 0),
    ("2026-01-01T23:60:00Z", 0, 0),
    ("2026-01-01T23:59:61Z", 0, 0),
    ("2026-01-01T00:00:00+24:00", 0, 0),
    ("2026-01-01T00:00:00+05:60", 0, 0),
    ("2026-01-01T00:00:00", 0, 0),
    ("2026-01-01T00:00:00.Z", 0, 0),
    ("2026-01-01T00:00:00+0500", 0, 0),
    ("2026-01-01 00:00:00Z", 0, 0),
    ("2026-1-01T00:00:00Z", 0, 0),
    ("2026-01-01T00:00:00Z ", 0, 0),
    ("26-01-01T00:00:00Z", 0, 0),
    ("", 0, 0),
]


def test_rfc3339_text():
    from native_forth import NativeForth

    forth = NativeForth(("utils/datetime.f",), external_size=4 << 20).shared()
    # The text goes in a defined word, as an interpreted string is moved
    # by the next one.
    program = []
    for index, (text, _, _) in enumerate(RFC3339):
        program.append(f': T{index} S" {text}" ;')
        program.append(f"T{index} DT-RFC3339? . T{index} DT-RFC3339-ANY-CASE? . CR")
    program.append("DEPTH . CR")
    rows = [row.split() for row in forth.run(program, 5_000_000).decode().splitlines()]
    rows = [row for row in rows if row]
    assert rows[-1] == ["0"]
    assert [(int(a), int(b)) for a, b in rows[:-1]] == [(a, b) for _, a, b in RFC3339]


def _autoexec() -> str:
    return "".join(
        (
            "\\ autoexec.f - focused datetime qualification\n",
            "ENTER-USERLAND\n",
            f'." {BOOT_MARKER}" CR TX-FLUSH\n',
            "KEY DROP\n",
            "REQUIRE utils/datetime.f\n",
            "REQUIRE local_testing/datetime-test.f\n",
            "DEPTH IF .\" DATETIME LOAD STACK FAIL\" CR TX-FLUSH THEN\n",
            f'." {BUNDLE_MARKER}" CR TX-FLUSH\n',
            "KEY DROP\n",
            "_DTT-RUN\n",
            "TX-FLUSH\n",
        )
    )


def _vertical(timeout: float) -> bool:
    import akashic_tui as harness

    harness.PROFILES[PROFILE] = harness.Profile(
        roots=("utils/datetime.f",),
        resources=(),
        autoexec=_autoexec(),
        ready_markers=(PASS_MARKER,),
        stable_markers=(PASS_MARKER,),
        failure_markers=(
            "DATETIME FAIL",
            "DATETIME ASSERT",
            "DATETIME LOAD STACK FAIL",
            "DRIVER THROW",
            "Branch offset overflow",
            "dictionary full",
            "exception",
            "Module not found",
            "Path component not found",
            "? (not found)",
            "(not found)",
        ),
        initial_files=(("local_testing/datetime-test.f", FIXTURE.read_bytes()),),
        linked=True,
        audited_link_line_bytes=harness.MEGAPAD_EVALUATE_SOURCE_MAX_BYTES,
        audited_initial_forth_line_bytes=(
            harness.MEGAPAD_EVALUATE_SOURCE_MAX_BYTES
        ),
        include_large_sample=False,
        total_sectors=2048,
    )
    image = harness.build_image(PROFILE, IMAGE)
    profile = harness.PROFILES[PROFILE]
    stages = (
        ("boot", BOOT_MARKER),
        ("bundle", BUNDLE_MARKER),
        ("contracts", PASS_MARKER),
    )

    with harness.MachineSession.from_bios(
        harness.MEGAPAD_ROOT / "bios.asm",
        storage_image=image,
        cols=120,
        rows=44,
        batch_steps=500_000,
        ext_mem_size=EXT_MEM_SIZE,
        num_cores=NUM_CORES,
    ) as machine:
        machine.boot()
        for index, (stage, marker) in enumerate(stages):
            if index:
                machine.clear_output()
                machine.send_text("x")
            report = machine.run(
                max_steps=MAX_PHASE_STEPS,
                wall_timeout_s=timeout,
                until_text=marker,
                text_scope="raw",
            )
            raw = machine.raw_text()
            failures = tuple(
                dict.fromkeys(
                    (
                        *harness._has_forth_error(raw),  # noqa: SLF001
                        *harness._matched_failure_markers(  # noqa: SLF001
                            profile, raw, machine.screen_text()
                        ),
                    )
                )
            )
            if marker not in raw or failures:
                print(f"DATETIME {stage}: FAIL")
                print(
                    f"  {report.steps:,} steps in {report.elapsed_s:.2f}s; "
                    f"stop={report.reason}"
                )
                for failure in failures:
                    print(f"  {failure}")
                print(f"  recent guest output:\n{raw[-5000:]}")
                return False
            print(
                f"DATETIME {stage}: PASS "
                f"({report.steps:,} steps, {report.elapsed_s:.2f}s)",
                flush=True,
            )
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--vertical", action="store_true", help="run the one-core emulator gate"
    )
    parser.add_argument("--timeout", type=float, default=120.0)
    args = parser.parse_args()

    test_datetime_source_contract()
    if not args.vertical:
        print("DATETIME STATIC PASS")
        return 0
    return 0 if _vertical(args.timeout) else 1


if __name__ == "__main__":
    raise SystemExit(main())
