# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Execute JavaScript source inside a headless Akashic guest."""

from pathlib import Path
import contextlib
import decimal
import io
import json
import os
import random
import re
import struct

import pytest

from forth_snapshot import ForthSnapshot, program_output
from native_forth import NativeForth, SimulatorError, StackError


FIXTURES = Path(__file__).parent / "fixtures/test262"
CASE_LISTS = Path(__file__).parents[1] / "docs/javascript"
STRESS_STEPS = {
    "additions": 5_040_000_000,
    "string": 34_000_000,
    "properties": 512_000_000,
    "closures": 492_000_000,
    "recursion": 46_500_000,
}
OPERATOR_STEP_LIMITS = {
    "test/language/expressions/addition/bigint-arithmetic.js": 20_000_000,
    "test/language/expressions/multiplication/bigint-arithmetic.js": 20_000_000,
    "test/language/expressions/addition/bigint-toprimitive.js": 10_000_000,
    "test/language/expressions/multiplication/bigint-toprimitive.js": 10_000_000,
    "test/language/expressions/left-shift/S11.7.1_A4_T1.js": 43_000_000,
    "test/language/expressions/left-shift/S11.7.1_A4_T2.js": 43_000_000,
    "test/language/expressions/left-shift/S11.7.1_A4_T3.js": 43_000_000,
    "test/language/expressions/left-shift/S11.7.1_A4_T4.js": 43_000_000,
    "test/language/expressions/right-shift/S11.7.2_A4_T1.js": 43_000_000,
    "test/language/expressions/right-shift/S11.7.2_A4_T2.js": 43_000_000,
    "test/language/expressions/right-shift/S11.7.2_A4_T3.js": 43_000_000,
    "test/language/expressions/right-shift/S11.7.2_A4_T4.js": 43_000_000,
    "test/language/expressions/unsigned-right-shift/S11.7.3_A4_T1.js": 43_000_000,
    "test/language/expressions/unsigned-right-shift/S11.7.3_A4_T2.js": 43_000_000,
    "test/language/expressions/unsigned-right-shift/S11.7.3_A4_T3.js": 43_000_000,
    "test/language/expressions/unsigned-right-shift/S11.7.3_A4_T4.js": 43_000_000,
    # Loops over many operands that each call a Math function.
    "test/language/expressions/exponentiation/applying-the-exp-operator_A23.js": 13_000_000,
    "test/built-ins/Math/ceil/S15.8.2.6_A7.js": 63_000_000,
    "test/built-ins/Math/floor/S15.8.2.9_A7.js": 63_000_000,
    "test/built-ins/Math/max/S15.8.2.11_A2.js": 16_000_000,
    "test/built-ins/Math/min/S15.8.2.12_A2.js": 16_000_000,
    "test/built-ins/Math/pow/applying-the-exp-operator_A23.js": 13_000_000,
    "test/built-ins/Math/random/S15.8.2.14_A1.js": 19_000_000,
    "test/built-ins/Math/round/S15.8.2.15_A6.js": 66_000_000,
    # Builds a 10,000-unit string one unit at a time, copying it each time.
    "test/built-ins/String/prototype/repeat/repeat-string-n-times.js": 300_000_000,
    # Runs propertyHelper.js's attribute checks on six bound functions in about
    # 5M steps, so growth in compile work every file shares takes it over the
    # default.
    "test/built-ins/Function/prototype/bind/instance-name-non-string.js": 6_500_000,
    # Array methods over a few hundred elements or a sparse array-like, or many
    # sorts, at several thousand guest steps per element.
    "test/built-ins/Array/prototype/Symbol.unscopables/value.js": 9_000_000,
    "test/built-ins/Array/prototype/concat/Array.prototype.concat_spreadable-sparse-object.js": 190_000_000,
    "test/built-ins/Array/prototype/copyWithin/coerced-values-start-change-start.js": 70_000_000,
    "test/built-ins/Array/prototype/copyWithin/coerced-values-start-change-target.js": 70_000_000,
    "test/built-ins/Array/prototype/copyWithin/non-negative-out-of-bounds-target-and-start.js": 8_000_000,
    "test/built-ins/Array/prototype/flatMap/array-like-objects.js": 120_000_000,
    "test/built-ins/Array/prototype/join/number-elements.js": 63_000_000,
    "test/built-ins/Array/prototype/lastIndexOf/15.4.4.15-3-16.js": 29_000_000,
    "test/built-ins/Array/prototype/sort/S15.4.4.11_A2.1_T1.js": 9_000_000,
    "test/built-ins/Array/prototype/sort/S15.4.4.11_A2.1_T2.js": 12_000_000,
    "test/built-ins/Array/prototype/sort/S15.4.4.11_A2.2_T1.js": 10_000_000,
    "test/built-ins/Array/prototype/sort/S15.4.4.11_A2.2_T2.js": 14_000_000,
    "test/built-ins/Array/prototype/sort/precise-getter-appends-elements.js": 7_000_000,
    "test/built-ins/Array/prototype/sort/precise-getter-increases-length.js": 7_000_000,
    "test/built-ins/Array/prototype/sort/stability-513-elements.js": 280_000_000,
    "test/built-ins/Array/prototype/toSorted/comparefn-controls-sort.js": 11_000_000,
    "test/built-ins/Array/prototype/toSorted/comparefn-default.js": 7_000_000,
    # Defines and redefines a property for each ordered pair of nine NaN values.
    "test/built-ins/Object/internals/DefineOwnProperty/nan-equivalence-define-own-property-reconfigure.js": 19_000_000,
    # Checks the cause property of all seven error constructors four ways.
    "test/built-ins/NativeErrors/cause_property_native_error.js": 11_000_000,
    # Calls each Array.prototype method as a plain function, compiling the
    # library source of every one.
    "test/built-ins/Array/prototype/methods-called-as-functions.js": 19_800_000,
}


# The embedder gives each context its memory budget; these tests allow 12 MiB
# unless a check needs a smaller one. JS-AVAILABLE counts free XMEM: the
# untouched tail and every block on the free list.
PRELUDE = (
    "VARIABLE JA VARIABLE JB",
    "12582912 CONSTANT JBUDGET",
    ': JOPEN-WITH SWAP JS-OPEN ABORT" context allocation failed" SWAP ! ;',
    ": JOPEN JBUDGET SWAP JOPEN-WITH ;",
    ": JS-AVAILABLE XMEM-LIMIT @ XMEM-HERE @ - XMEM-FL @",
    "  BEGIN DUP WHILE DUP @ ROT + SWAP CELL+ @ REPEAT DROP ;",
    ": REPORT ROT U. SWAP . . CR ;",
)
TEST262_HOST = (
    ': JPRINT >R IF @ ELSE DROP 0 THEN R> JS>STRING JS-STRING-DATA ." js-print "',
    "  0 ?DO DUP I 2* + W@ U. LOOP DROP CR 0 ;",
    ': JERROR-NAME DUP >R JS-EXCEPTION JS-OBJECT <> ABORT" expected an Error object"',
    '  S" constructor" R@ _JS-NAMED@ S" name" R> _JS-NAMED@ JS-STRING-DATA ;',
)
COUNTER_FACTORY = "const counter = n => () => ++n; const next = counter(0);"


@pytest.fixture
def guest():
    # A case owns its allocator as well as its realm. Its step count is
    # reproducible when run alone or after a large allocation in another case.
    machine = NativeForth(
        ("javascript/engine.f",), external_size=16 << 20,
        prelude=PRELUDE + TEST262_HOST,
    ).shared()
    machine.interrupted = False
    return machine


def run(guest, lines, max_steps=5_000_000):
    output = guest.run([*lines, '." depth " DEPTH . CR'], max_steps).decode()
    if "?? " in output:
        guest.interrupted = True
    rows = [line.strip() for line in output.splitlines() if line.strip()]
    assert rows and rows[-1] == "depth 0", output
    return rows[:-1]


def script(source, context="JA"):
    return f'S" {source}" {context} @ JS-EVAL REPORT'


def evaluate_counted(guest, source, max_steps=5_000_000):
    """Evaluate SOURCE in context JA and return its guest steps, the REPORT
    line and the text it printed. The steps are those of JS-EVAL alone."""
    runtime = guest.runtime
    address = int(run(guest, [f"{len(source)} ALLOCATE THROW U. CR"])[0])
    try:
        runtime.memory.write_bytes(address, source)
        try:
            steps = runtime.evaluate(f"{address} {len(source)} JA @ JS-EVAL\n".encode(),
                                     source_name="program", step_budget=max_steps).semantic_steps
            runtime.evaluate(b"REPORT\n", source_name="report", step_budget=1_000_000)
        except (SimulatorError, StackError) as error:
            guest.interrupted = True
            tail = runtime.drain_uart_output().decode(errors="replace")[-2000:]
            raise AssertionError(f"{type(error).__name__}: {error}\n{tail}") from error
        *messages, result = [line.strip() for line in runtime.drain_uart_output().decode().splitlines()
                             if line.strip()]
        printed = []
        for message in messages:
            label, *units = message.split()
            assert label == "js-print", message
            printed.append(b"".join(int(unit).to_bytes(2, "little") for unit in units)
                           .decode("utf-16-le", errors="surrogatepass"))
        return steps, result, "".join(line + "\n" for line in printed)
    finally:
        if not guest.interrupted:
            run(guest, [f"{address} FREE"])


def evaluate_bytes(guest, source, max_steps=5_000_000):
    _, result, printed = evaluate_counted(guest, source, max_steps)
    print(printed, end="")
    return result


def evaluate_text(guest, source, max_steps=5_000_000):
    """Evaluate SOURCE, which must produce a string, and return its text."""
    payload, tag, status = map(int, evaluate_bytes(guest, source, max_steps).split())
    assert (tag, status) == (3, 0), (payload, tag, status)
    address, units = map(int, run(guest, [f"{payload} JS-STRING-DATA SWAP U. U. CR"])[0].split())
    return guest.runtime.memory.read_bytes(address, 2 * units).decode("utf-16-le", errors="surrogatepass")


def number(value):
    bits = int.from_bytes(struct.pack(">d", value), "big")
    return f"{bits} 1 0"


UNDEFINED = "0 0 0"
SYNTAX = "0 0 1"
REFERENCE = "0 0 2"
TYPE = "0 0 3"


def test_independent_contexts_and_closures_survive_their_creating_call(guest):
    rows = run(guest, [
        "JA JOPEN JB JOPEN",
        script(COUNTER_FACTORY), script(COUNTER_FACTORY, "JB"),
        script("next()"), script("next()"), script("next()", "JB"),
        "JA @ JS-CLOSE", script("next()", "JB"), "JB @ JS-CLOSE",
    ])
    assert rows == [UNDEFINED, UNDEFINED, *map(number, [1, 2, 1, 2])]


def test_counter_and_number_builtins_on_the_instruction_emulator():
    # The BIOS compiles the library on one emulated CPU, including the same
    # REQUIRE closure as the simulator. Read the answers from its UART.
    snapshot = ForthSnapshot(("javascript/engine.f",), prelude=PRELUDE, build_steps=180_000_000)
    lines = [
        ': NEXT-ANSWER S" next()" ROT JS-EVAL THROW DROP F64>S ." answer=" . CR ;',
        "JA JOPEN JB JOPEN",
        f'S" {COUNTER_FACTORY}" JA @ JS-EVAL THROW 2DROP',
        f'S" {COUNTER_FACTORY}" JB @ JS-EVAL THROW 2DROP',
        "JA @ NEXT-ANSWER JA @ NEXT-ANSWER JB @ NEXT-ANSWER",
        "JA @ JS-CLOSE JB @ NEXT-ANSWER",
        'S" isNaN(undefined) && +new Number(6) === 6 ? Number.MIN_VALUE : 0" '
        'JB @ JS-EVAL THROW DROP ." number-bits=" U. CR',
        'S" missing" JB @ JS-EVAL ." status=" . 2DROP CR JB @ JS-CLOSE',
    ]
    transcript = program_output(snapshot.run(lines, max_steps=5_000_000), lines)
    assert re.findall(r"answer=(\d+)", transcript) == ["1", "2", "1", "2"], transcript
    assert re.findall(r"number-bits=(\d+)", transcript) == ["1"], transcript
    assert re.findall(r"status=(\d+)", transcript) == ["2"], transcript


def test_multiple_closures_and_lexical_shadowing(guest):
    rows = run(guest, [
        "JA JOPEN", script("let n = 77; const make = (n) => () => ++n;"),
        script("const left = make(5); const right = make(10);"),
        script("left()"), script("right()"), script("left()"), script("n"),
        script("make(20)()"), "JA @ JS-CLOSE",
    ])
    assert rows == [UNDEFINED, UNDEFINED, *map(number, [6, 11, 7, 77, 21])]


def test_embedding_result_tags_and_empty_script(guest):
    rows = run(guest, [
        "JA JOPEN", "0 0 JA @ JS-EVAL REPORT",
        script("const id = n => n;"),
        'S" id" JA @ JS-EVAL THROW JS-FUNCTION = SWAP 0<> AND . CR',
        script("id + 1 === 'n => n1'"),
        'S" id(7)" JA @ JS-EVAL THROW DROP F64>S . CR',
        "JA @ JS-CLOSE",
    ])
    assert rows == [UNDEFINED, UNDEFINED, "-1", "1 4 0", "7"]


def test_parse_errors_have_no_effect_and_runtime_errors_preserve_prior_effects(guest):
    rows = run(guest, [
        "JA JOPEN", script("let count = 3;"), script("++count; let ghost = ;"),
        script("count"), script("ghost"), script("++count; let count = 9;"),
        script("count"), script("++count; missing"), script("count"),
        script("const fixed = 2;"), script("++fixed"), script("fixed"),
        script("later; let later = 4;"), script("later"),
        script("1()"), "JA @ JS-CLOSE",
    ])
    assert rows == [
        UNDEFINED, SYNTAX, number(3), REFERENCE, SYNTAX, number(3), REFERENCE,
        number(4), UNDEFINED, TYPE, number(2), REFERENCE, REFERENCE, TYPE,
    ]


def test_call_arguments_arithmetic_and_script_completion(guest):
    rows = run(guest, [
        "JA JOPEN", script("const diff = (a, b) => a - b;"),
        script("diff(9, 4)"), script("diff(9, 4, 999)"), script("diff(4)"),
        script("((a, b,) => b)(1, 7,)"), script("(() => undefined)()"),
        script("12; let x; ;"), script("x"), script("let y = x => x + 2; y(8)"),
        script("((x, x) => x)"), script("let class = 2;"), "JA @ JS-CLOSE",
    ])
    assert rows == [
        UNDEFINED, number(5), number(5), number(float("nan")), number(7),
        UNDEFINED, number(12), UNDEFINED, number(10), SYNTAX, SYNTAX,
    ]


def test_binary64_rounding_and_caller_floating_point_state(guest):
    rows = run(guest, [
        "JA JOPEN", "3 FPCSR!", script("9007199254740993 + 0.5"),
        "FPCSR@ . CR 0 FPCSR!", script(".1 + 2e-1"), script("-0"),
        script("0x2"), script("1e"), script("1e309"),
        script("++Infinity"), script("++undefined"), script("undefined"), "JA @ JS-CLOSE",
    ])
    assert rows == [
        number(2**53), "3", number(0.1 + 0.2), number(-0.0), number(2),
        SYNTAX, number(float("inf")), number(float("inf")), number(float("nan")), UNDEFINED,
    ]


def test_caller_can_overwrite_source_and_temporary_code_is_reclaimed(guest):
    # Feed a writable guest buffer, then destroy its contents before calling.
    # Each c() leaves its compiled script behind as garbage. A 64 KiB budget
    # lies below the 256 KiB allocation threshold, so the context collects
    # when a compilation or a run needs a block the budget refuses, and a
    # compilation that ran out starts again. The first collection comes within
    # the first 100 evaluations; after it the context's memory stays bounded,
    # so the second 100 leave XMEM-HERE, the top of the span KDOS has
    # allocated, no higher than the first 100 left it. Closing returns every
    # byte.
    rows = run(guest, [
        "JS-AVAILABLE 65536 JA JOPEN-WITH",
        "CREATE JS-SOURCE 96 ALLOT",
        'S" const keep = x => () => ++x; const c = keep(3);" TUCK JS-SOURCE SWAP CMOVE',
        "JS-SOURCE SWAP JA @ JS-EVAL REPORT JS-SOURCE 96 0 FILL", script("c()"),
        ': REPEAT-JS 100 0 DO S" c()" JA @ JS-EVAL THROW 2DROP LOOP ;',
        "REPEAT-JS XMEM-HERE @ REPEAT-JS XMEM-HERE @ >= . CR",
        script("c()"), "JA @ JS-CLOSE JS-AVAILABLE = . CR",
    ])
    assert rows == [UNDEFINED, number(4), "-1", number(205), "-1"]


def test_line_terminators_comments_and_heap_backed_nesting(guest):
    run(guest, ["JA JOPEN"])
    try:
        assert evaluate_bytes(guest, b"let x = 2 // first\nlet y = 3\nx + y") == number(5)
        assert evaluate_bytes(guest, b"let f = (n) /* gap */ =>\nn + 1; f(4)") == number(5)
        assert evaluate_bytes(guest, b"let g = n /*\r\n*/ => n;") == SYNTAX
        assert evaluate_bytes(guest, b"++x; /* unfinished") == SYNTAX
        assert evaluate_bytes(guest, b"(" * 160 + b"x" + b")" * 160) == number(2)
        names = ",".join(f"a{i}" for i in range(32))
        args = ",".join(map(str, range(32)))
        assert evaluate_bytes(guest, f"(({names}) => a31)({args})".encode()) == number(31)
    finally:
        run(guest, ["JA @ JS-CLOSE"])


def test_memory_failure_and_close_return_guest_storage(guest):
    rows = run(guest, [
        # Taking each entire free extent exhausts the allocator without
        # fragmenting the shared machine's heap for subsequent contexts.
        ": JS-HOLD-ALL 0 BEGIN XMEM-FL @ ?DUP WHILE",
        "  @ DUP XMEM-ALLOT? THROW TUCK ! TUCK CELL+ ! REPEAT ;",
        ": JS-RELEASE-HELD BEGIN DUP WHILE DUP CELL+ @ SWAP DUP @ XMEM-FREE-BLOCK REPEAT DROP ;",
        ": JS-EXHAUSTED XMEM-LIMIT @ >R XMEM-HERE @ XMEM-LIMIT !",
        "  JS-HOLD-ALL >R",
        "  JS-EVAL R> JS-RELEASE-HELD R> XMEM-LIMIT ! ;",
        "JS-AVAILABLE JA JOPEN",
        script("const f = n => () => ++n; const next = f(6);"),
        'S" const unfinished = 1;" JA @ JS-EXHAUSTED REPORT',
        script("unfinished"), script("next()"),
        "JA @ JS-CLOSE JS-AVAILABLE = . CR",
    ])
    assert rows == [UNDEFINED, "0 0 4", REFERENCE, number(7), "-1"]


def test_test262_const_without_initializer_is_a_parse_error(guest):
    path = FIXTURES / "test/language/statements/const/syntax/block-scope-syntax-const-declarations-without-initialiser.js"
    run(guest, ["JA JOPEN"])
    try:
        assert evaluate_bytes(guest, path.read_bytes()) == SYNTAX
        assert evaluate_bytes(guest, b"const x = 4; x") == number(4)
    finally:
        run(guest, ["JA @ JS-CLOSE"])


def test_hashbang_ends_at_the_first_line_terminator(guest):
    run(guest, ["JA JOPEN"])
    try:
        assert evaluate_bytes(guest, b"#! run with Akashic\n1 + 2") == number(3)
        assert evaluate_bytes(guest, b"\n#! too late\n1") == SYNTAX
    finally:
        run(guest, ["JA @ JS-CLOSE"])



# Ordinary runs guard every accepted group. AKASHIC_TEST262_GROUP picks one
# group, or a path prefix such as test/language/expressions/modulus/ that
# selects the matching files of every group.
TEST262_GROUPS = {
    "all": ("test262-starter.txt", "test262-operators.txt", "test262-language.txt", "test262-builtins.txt"),
    "starter": ("test262-starter.txt",),
    "number": ("test262-operators.txt",),
    "operators": ("test262-operators.txt",),
    "language": ("test262-language.txt",),
    "builtins": ("test262-builtins.txt",),
}
EXCLUSIONS = CASE_LISTS / "test262-exclusions.txt"


def listed_paths(listing):
    """A case list names files, or whole upstream directories ending in /."""
    for line in (CASE_LISTS / listing).read_text().splitlines():
        if not line or line.startswith("#"):
            continue
        if line.endswith("/"):
            yield from sorted(str(path.relative_to(FIXTURES)) for path in (FIXTURES / line).rglob("*.js")
                              if "_FIXTURE" not in path.name)
        else:
            yield line


def selected_paths(group):
    if group in TEST262_GROUPS:
        listings, prefix = TEST262_GROUPS[group], ""
    elif "/" in group:
        listings, prefix = TEST262_GROUPS["all"], group
    else:
        raise ValueError(f"Unknown Test262 group {group!r}. Choose {', '.join(TEST262_GROUPS)} or a path prefix.")
    paths = []
    for listing in listings:
        for path in listed_paths(listing):
            # The A4 series in both pinned directories covers binary64 arithmetic.
            if group == "number" and "_A4_" not in Path(path).name:
                continue
            if path.startswith(prefix) and path not in paths:
                paths.append(path)
    return paths


def metadata(source):
    """The flags, includes, features and negative expectation of a test file."""
    text = source.split(b"/*---", 1)[1].split(b"---*/", 1)[0].decode()

    def items(key):
        inline = re.search(rf"^{key}:\s*\[(.*?)\]", text, re.MULTILINE | re.DOTALL)
        if inline:
            return [item.strip() for item in inline[1].split(",") if item.strip()]
        block = re.search(rf"^{key}:\s*\n((?:[ \t]+-.*\n?)+)", text, re.MULTILINE)
        return [line.strip()[1:].strip() for line in block[1].splitlines()] if block else []

    negative = re.search(r"^negative:\s+phase: (\w+)\s+type: (\w+)", text, re.MULTILINE)
    assert bool(negative) == ("negative:" in text)
    return items("flags"), items("includes"), items("features"), negative


def exclusion_rules():
    """Each rule names what a test needs and the engine lacks.

    A rule matches a Test262 feature tag, a flag, an include, a path prefix
    or one file. Its reason follows the colon."""
    rules = []
    for line in EXCLUSIONS.read_text().splitlines():
        if not line or line.startswith("#"):
            continue
        rule, reason = line.split(": ", 1)
        kind, target = rule.split(" ", 1)
        assert kind in ("feature", "flag", "include", "path", "file") and reason.strip(), line
        rules.append((kind, target, reason))
    return rules


def exclusion(path, flags, includes, features, rules):
    for kind, target, reason in rules:
        if ((kind == "feature" and target in features) or (kind == "flag" and target in flags)
                or (kind == "include" and target in includes)
                or (kind == "path" and path.startswith(target)) or (kind == "file" and path == target)):
            return f"{kind} {target}: {reason}"
    return None


def selected_cases(group=None, excluded=None):
    """Every execution the group requires, apart from listed exclusions.

    EXCLUDED, when given, collects each excluded path with its rule."""
    rules = exclusion_rules()
    for path in selected_paths(group or os.environ.get("AKASHIC_TEST262_GROUP", "all")):
        source = (FIXTURES / path).read_bytes()
        flags, includes, features, negative = metadata(source)
        reason = exclusion(path, flags, includes, features, rules)
        if reason:
            if excluded is not None:
                excluded[path] = reason
            continue
        modes = ("ordinary", "strict")
        if "raw" in flags:
            modes = ("raw",)
        elif "noStrict" in flags:
            modes = ("ordinary",)
        elif "onlyStrict" in flags:
            modes = ("strict",)
        # A negative test names the error and the phase that reports it.
        expected = (None, 0) if not negative else (negative[2], {"parse": 1, "runtime": 2}[negative[1]])
        for mode in modes:
            yield pytest.param(path, mode, tuple(includes), expected, id=f"{path}-{mode}")


@pytest.fixture
def fresh_context(guest):
    run(guest, ["JA JOPEN"])
    try:
        open_test262_realm(guest)
        yield guest
    finally:
        if not guest.interrupted:
            run(guest, ["JA @ JS-CLOSE"])


def open_test262_realm(guest):
    run(guest, ["""' JPRINT S" print" JA @ JS-BIND-HOST THROW"""])
    assert evaluate_bytes(guest, b"$262 = { global: this };").split()[-1] == "0"


def load_harness(guest, names=("assert.js", "sta.js")):
    for name in names:
        result = evaluate_bytes(guest, (FIXTURES / "harness" / name).read_bytes(), 50_000_000)
        assert result.split()[-1] == "0", f"Test262 harness/{name} failed to initialize: {result}"


class RealmImages:
    """Machines whose realms are ready for Test262 executions.

    Every execution needs a fresh machine with a fresh realm, its host
    bindings and, outside raw mode, the harness. That state is the same each
    time, so it is built once per set of harness files, and each execution
    runs in a forked copy of this process: the child starts from a
    copy-on-write image of exactly that state and reports through a pipe.
    One child runs at a time. A few images stay loaded, the most recently
    used first.
    """

    KEEP = 4

    def __init__(self):
        self.images = {}
        self.failures = {}

    def image(self, harness):
        """The loaded machine for HARNESS; a failed build fails every later use."""
        if harness in self.failures:
            raise AssertionError(self.failures[harness])
        machine = self.images.pop(harness, None)
        if machine is None:
            try:
                machine = NativeForth(("javascript/engine.f",), external_size=16 << 20,
                                      prelude=PRELUDE + TEST262_HOST).shared()
                machine.interrupted = False
                run(machine, ["JA JOPEN"])
                open_test262_realm(machine)
                load_harness(machine, harness)
            except AssertionError as error:
                self.failures[harness] = f"realm image {harness} failed: {error}"[:4000]
                raise
            while len(self.images) >= self.KEEP:
                self.images.pop(next(iter(self.images)))
        self.images[harness] = machine
        return machine

    def execute(self, path, mode, includes, max_steps):
        """Run one execution; return its REPORT line, error phase, error name and output."""
        harness = () if mode == "raw" else ("assert.js", "sta.js", *includes)
        machine = self.image(harness)
        source = (FIXTURES / path).read_bytes()
        if mode == "strict":
            source = b'"use strict";\n' + source
        reader, writer = os.pipe()
        pid = os.fork()
        if pid == 0:
            os.close(reader)
            try:
                payload = json.dumps(self.child(machine, source, max_steps)).encode()
            except BaseException as error:  # reported to the parent, which fails the test
                payload = json.dumps({"failure": f"{type(error).__name__}: {error}"}).encode()
            while payload:
                payload = payload[os.write(writer, payload):]
            os._exit(0)
        os.close(writer)
        chunks = []
        while chunk := os.read(reader, 1 << 16):
            chunks.append(chunk)
        os.close(reader)
        os.waitpid(pid, 0)
        assert chunks, f"the execution of {path} ended without a report"
        report = json.loads(b"".join(chunks))
        assert "failure" not in report, f"{path}-{mode}: {report.get('failure')}"
        return report

    @staticmethod
    def child(machine, source, max_steps):
        steps, result, printed = evaluate_counted(machine, source, max_steps)
        phase = int(run(machine, ["JA @ JS-ERROR-PHASE . CR"])[0])
        name = None
        if int(result.split()[-1]) and phase:
            payload, tag = map(int, run(machine, ["JA @ JS-EXCEPTION SWAP U. . CR"])[0].split())
            name = f"tag {tag}"
            if tag == 6:
                address, units = map(int, run(machine, ["JA @ JERROR-NAME SWAP U. U. CR"])[0].split())
                name = machine.runtime.memory.read_bytes(address, 2 * units).decode("utf-16-le")
        return {"steps": steps, "result": result, "phase": phase, "name": name, "printed": printed}


@pytest.fixture(scope="module")
def realm_images():
    return RealmImages()


@pytest.mark.parametrize("path,mode,includes,expected", selected_cases())
def test_test262_script(realm_images, path, mode, includes, expected):
    report = realm_images.execute(path, mode, includes, OPERATOR_STEP_LIMITS.get(path, 5_000_000))
    print(report["printed"], end="")
    status = int(report["result"].split()[-1])
    detail = (f"{path}-{mode}: status {status} phase {report['phase']} name {report['name']}"
              f" steps {report['steps']} printed {report['printed'][-200:]!r}")
    if expected[0] is None:
        assert (status, report["phase"]) == (0, 0), detail
    else:
        assert status and (report["name"], report["phase"]) == expected, detail


def test_test262_exclusions_name_listed_files():
    """A file or path exclusion names something a case list selects, so a
    rule left behind after its feature lands shows up here."""
    listed = selected_paths("all")
    for kind, target, reason in exclusion_rules():
        if kind in ("file", "path"):
            assert any(path == target or (kind == "path" and path.startswith(target))
                       for path in listed), f"{kind} {target} selects no listed file"


def test_harness_assertions_and_script_modes(fresh_context, capsys):
    realm = fresh_context
    load_harness(realm)
    assert evaluate_bytes(realm, b'print("guest output"); $262.global === this') == "1 4 0"
    assert capsys.readouterr().out == "guest output\n"
    assert evaluate_bytes(realm, b"assert.sameValue(1, 1)") == UNDEFINED
    assert evaluate_bytes(realm, b"assert.sameValue(1, 2)") == "0 0 7"
    assert run(realm, ["JA @ JS-ERROR-PHASE . CR"]) == ["2"]
    assert evaluate_bytes(realm, b"""
        var caught = 0;
        try { assert.sameValue(1, 2); }
        catch (error) { if (error instanceof Test262Error && error.message.length > 0) caught = 1; }
        caught;
    """) == number(1)
    assert evaluate_bytes(realm, b"looseWrite = 7; globalThis.looseWrite") == number(7)
    assert evaluate_bytes(realm, b'"use strict"; strictWrite = 7;') == REFERENCE
    assert evaluate_bytes(realm, b"typeof strictWrite === 'undefined' ? 1 : 0") == number(1)


def test_array_updates_string_units_and_function_receivers(fresh_context):
    assert evaluate_bytes(fresh_context, """
        var letters = 'é𐐀';
        var a = [, letters];
        a[3] = 'tail';
        a.length = 2;
        var holder = {items: a, read: function() { return this.items[1]; }};
        holder.read()[1] === '\\uD801' && letters.length === 3
            && a[0] === undefined && a[3] === undefined && a.length === 2;
    """.encode()) == "1 4 0"
    assert evaluate_bytes(fresh_context, b"try { a.length = 1.5 } catch(e) { e instanceof RangeError }") == "1 4 0"
    assert evaluate_bytes(fresh_context, b"""
        var fact = function inner(n) { return n < 2 ? 1 : n * inner(n - 1); };
        fact(5) + (typeof inner === 'undefined' ? 1 : 0);
    """) == number(121)


def test_string_surrogate_units_and_nested_source(fresh_context):
    source = r"""
        var pair = '\ud83d\ude00', high = '\ud800', low = '\udfff';
        pair === '😀' && pair.length === 2 && high.length === 1 && low.length === 1 &&
        pair[0] === '\ud83d' && pair[1] === '\ude00' && high !== low &&
        eval("'😀'") === pair && eval("'\\ud800'") === high;
    """
    assert evaluate_bytes(fresh_context, source.encode()) == "1 4 0"


def test_number_constants_and_constructor(fresh_context):
    realm = fresh_context
    assert evaluate_bytes(realm, b"var Number; var isNaN; typeof Number === 'function' && isNaN()") == "1 4 0"
    for name, value in {
        "MAX_VALUE": float.fromhex("0x1.fffffffffffffp1023"),
        "MIN_VALUE": 2.0**-1074, "EPSILON": 2.0**-52,
        "MAX_SAFE_INTEGER": 2**53 - 1, "MIN_SAFE_INTEGER": -(2**53 - 1),
        "POSITIVE_INFINITY": float("inf"), "NEGATIVE_INFINITY": float("-inf"),
        "NaN": float("nan"),
    }.items():
        assert evaluate_bytes(realm, f"Number.{name}".encode()) == number(value), name
    assert evaluate_bytes(realm, b"""
        var box = new Number(-0);
        Number() === 0 && Number.isNaN(Number(undefined)) && !Number.isNaN(box)
          && typeof box === "object" && box instanceof Number && box.constructor === Number
          && 1 / box.valueOf() === -Infinity && Number.prototype.valueOf() === 0
          && (42).valueOf() === 42 && box.toString() === "0" && (7).toString(10.9) === "7"
          && Number.name === "Number" && Number.length === 1 && isNaN.length === 1;
    """) == "1 4 0"
    assert evaluate_bytes(realm, b"Number.MIN_VALUE = 7; Number.MIN_VALUE") == number(2.0**-1074)
    assert evaluate_bytes(realm, b'"use strict"; Number.MAX_VALUE = 0;') == TYPE
    assert evaluate_bytes(realm, b"new isNaN(0)") == TYPE
    assert evaluate_bytes(realm, b"try { (1).toString(1); } catch (e) { e instanceof RangeError }") == "1 4 0"
    assert evaluate_bytes(realm, b"var f = Number.prototype.valueOf; f()") == TYPE
    assert evaluate_bytes(realm, b"var plainValue = ({}).valueOf; plainValue()") == TYPE
    assert evaluate_bytes(realm, b"var saved = Number; Number = null; (new saved(4)).valueOf() + (2).valueOf()") == number(6)


def machin_half_pi():
    """pi/2 to 430 digits by Machin's formula, enough to reduce the largest
    double and keep 60 digits of what remains."""
    with decimal.localcontext() as context:
        context.prec = 430

        def arccot(n):
            term = total = decimal.Decimal(1) / n
            k, sign, limit = 1, 1, decimal.Decimal(10) ** -425
            while term > limit:
                term /= n * n
                k, sign = k + 2, -sign
                total += sign * term / k
            return total

        return 2 * (4 * arccot(5) - arccot(239))


def correctly_rounded_trigonometry(xs, half_pi):
    """sin, cos and tan of each binary64 in XS, correctly rounded: the decimal
    module holds each argument exactly, takes away the nearest multiple of
    pi/2 and sums the Taylor series of the remainder to 60 digits."""
    results = []
    for x in xs:
        with decimal.localcontext() as context:
            context.prec = 430
            exact = decimal.Decimal(x)
            quadrant = (exact / half_pi).to_integral_value(decimal.ROUND_HALF_EVEN)
            y = exact - quadrant * half_pi
            context.prec = 60
            series = []
            for total, k in ((+y, 1), (decimal.Decimal(1), 0)):
                term = total
                while True:
                    term = -term * y * y / ((k + 1) * (k + 2))
                    k += 2
                    if total + term == total:
                        break
                    total += term
                series.append(total)
            sine, cosine = [(series[0], series[1]), (series[1], -series[0]),
                            (-series[0], -series[1]), (-series[1], series[0])][int(quadrant) % 4]
            results.append((float(sine), float(cosine), float(sine / cosine)))
    return results


def double(bits):
    return struct.unpack("<d", struct.pack("<Q", bits))[0]


def test_sine_cosine_and_tangent_of_large_arguments(guest):
    # Past 2^20 pi/2 the reduction multiplies the argument by the bits of
    # 2/pi it needs, as fdlibm's __kernel_rem_pio2 does. Each result must lie
    # within one ulp of the correctly rounded value, the bound fdlibm keeps.
    # The arguments: the doubles nearest k pi/2 and two either side, from
    # small k to the largest double; 6381956970095103 * 2^797, which lies
    # within 2^-60 of a multiple of pi/2; the largest doubles; one double from
    # each binade from 2^20 up; and the edges of the reduction's ranges;
    # each with both signs.
    half_pi = machin_half_pi()
    xs = [6381956970095103 * 2.0**797]
    with decimal.localcontext() as context:
        context.prec = 430
        for k in [*range(1, 9), 2**20, 2**20 + 1, *(2**e // 3 * 2 + 1 for e in range(24, 1024, 37))]:
            bits = struct.unpack("<Q", struct.pack("<d", float(k * half_pi)))[0]
            xs += [double(bits + d) for d in range(-2, 3)]
    xs += [double(0x7FEFFFFFFFFFFFFF - i) for i in range(8)]
    rng = random.Random(20261206)
    xs += [double((e + 1023) << 52 | rng.getrandbits(52)) for e in range(20, 1024)]
    xs += [double(edge + d) for edge in (0x413921FB00000000, 0x413921FB54442D18) for d in (-1, 0, 1)]
    xs += [-x for x in xs]
    address = int(run(guest, [f"{8 * len(xs)} ALLOCATE THROW U. CR"])[0])
    results = int(run(guest, [f"{24 * len(xs)} ALLOCATE THROW U. CR"])[0])
    guest.runtime.memory.write_bytes(address, struct.pack(f"<{len(xs)}d", *xs))
    run(guest, [
        ": TRIG-EACH ( args out n -- ) 0 ?DO OVER I CELLS + @ DUP _JM-SIN 2 PICK I 3 * CELLS + !",
        "  DUP _JM-COS 2 PICK I 3 * 1+ CELLS + ! _JM-TAN OVER I 3 * 2 + CELLS + ! LOOP 2DROP ;",
        f"0 FPCSR! {address} {results} {len(xs)} TRIG-EACH",
    ], 100_000_000)
    got = struct.unpack(f"<{3 * len(xs)}q", guest.runtime.memory.read_bytes(results, 24 * len(xs)))
    run(guest, [f"{address} FREE {results} FREE"])

    def ordinal(bits):
        return bits if bits >= 0 else -(bits & (1 << 63) - 1)

    far = []
    for i, (x, expected) in enumerate(zip(xs, correctly_rounded_trigonometry(xs, half_pi))):
        for name, value, bits in zip(("sin", "cos", "tan"), expected, got[3 * i:3 * i + 3]):
            want = struct.unpack("<q", struct.pack("<d", value))[0]
            if abs(ordinal(bits) - ordinal(want)) > 1:
                far.append(f"{name}({x.hex()}) = {double(bits % 2**64).hex()}, want {value.hex()}")
    assert len(xs) == 2418 and not far, far[:10]


def test_string_numeric_grammar_and_nan_predicates(fresh_context):
    realm = fresh_context
    for literal, value in [
        ("''", 0), ("'\\uFEFF\\u2028-0\\u2009'", -0.0), ("'+.25e1'", 2.5),
        ("'+Infinity'", float("inf")), ("'-Infinity'", float("-inf")),
        ("'0b101'", 5), ("'0O17'", 15), ("'0x20000000000003'", 2**53 + 4),
        ("'0x20000000000001'", 2**53), ("'0x2000000000000101'", float(0x2000000000000101)),
        ("'0x1" + "0" * 256 + "'", float("inf")),
    ]:
        assert evaluate_bytes(realm, f"Number({literal})".encode()) == number(value), literal
    for literal in ("'inf'", "'inFiniTy'", "'1\\0'", "'0x'", "'-0x1'", "'0o8'",
                    "'0b12'", "'1_0'", "'\\u00851'", "'0x1" + "0" * 256 + "z'"):
        assert evaluate_bytes(realm, f"isNaN({literal})".encode()) == "1 4 0", literal
    assert evaluate_bytes(realm, b"""
        isNaN() && !isNaN(null) && !isNaN(true) && !isNaN(' 4 ')
          && isNaN('x') && !Number.isNaN('x') && Number.isNaN(NaN);
    """) == "1 4 0"


def test_numeric_conversion_runs_guest_methods_in_order(fresh_context):
    realm = fresh_context
    assert evaluate_bytes(realm, b"""
        var trace = '';
        var x = { valueOf: function() {
            trace += 'v';
            this.toString = function() { trace += 's'; return '12'; };
            return this;
        }};
        Number(x) === 12 && trace === 'vs' && !Number.isNaN(x) && trace === 'vs';
    """) == "1 4 0"
    assert evaluate_bytes(realm, b"""
        var b = new Number(4);
        b.valueOf = function() { return Number({valueOf: function() { return 5; }}); };
        var caught = false;
        try { isNaN({valueOf: function() { throw b; }}); }
        catch (e) { caught = e === b; }
        caught && b + 2 === 7 && 3 * b === 15 && +b === 5 && String(b) === '4'
          && b == 5 && '5' == b && b !== 5 && b != null && b != [] && b == b
          && isNaN({}) && Number({valueOf: null, toString: function() {return '8';}}) === 8;
    """) == "1 4 0"
    assert evaluate_bytes(realm, b"Number({valueOf: function(){return this;}, toString: 0})") == TYPE


def test_primitive_wrappers_keep_values_and_realm_prototypes(fresh_context):
    realm = fresh_context
    assert evaluate_bytes(realm, b"""
        var b = new Boolean(false), s = new String('ab');
        Object(b) === b && new Object(s) === s && Object(true) instanceof Boolean
          && Object(4) instanceof Number && Object('ab') instanceof String
          && b instanceof Object && Boolean(b) && !b.valueOf() && b.toString() === 'false'
          && s.length === 2 && s[1] === 'b' && s.valueOf() === 'ab'
          && 'xy'.toString() === 'xy' && Object(null).toString() === '[object Object]';
    """) == "1 4 0"
    assert evaluate_bytes(realm, b'"use strict"; s[0] = "x"') == TYPE
    assert evaluate_bytes(realm, b"var saved = String; String = null; 'xy'.constructor === saved") == "1 4 0"


def test_bigint_carries_products_and_primitive_conversions(fresh_context):
    realm = fresh_context
    x = (1 << 148) - 1
    y = (1 << 93) + 11
    wide = (1 << 4608) - 1
    for expression in (
        f"0x{wide:x}n + 1n === 0x{wide + 1:x}n && 1n - 0x{wide:x}n === -0x{wide - 1:x}n",
        f"-0x{wide:x}n * 3n === -0x{3 * wide:x}n",
        f"BigInt(-1.25e+20) === {-int(1.25e20)}n && BigInt(-1) === -1n",
        "try { BigInt(1.25); } catch (e) { e instanceof RangeError }",
        f"{x}n + 1n === {x + 1}n",
        f"-{x}n + {y}n === {y - x}n",
        f"-{x}n * -{y}n === {x * y}n",
        f"String(-{x}n * {y}n) === '{-x * y}'",
        f"Object({x}n).toString(16) === '{x:x}'",
        f"BigInt('  -{x}  ') === -{x}n",
        "0x100000000n === 0b1n + 0xffffffffn && BigInt('0o40') === 32n",
        "BigInt(4294967296) === 4294967296n && Number(0xffffffffffffffffn) === 18446744073709551616",
        "String(-0n) === '0' && !0n && typeof 1n === 'bigint'",
        "try { BigInt(0.5); } catch (e) { e instanceof RangeError }",
        "try { BigInt('0xZ'); } catch (e) { e instanceof SyntaxError }",
    ):
        assert evaluate_bytes(realm, expression.encode()) == "1 4 0", expression


def test_symbol_identity_property_keys_and_conversion_hints(fresh_context):
    realm = fresh_context
    assert evaluate_bytes(realm, b"""
        var a = Symbol('x'), b = Symbol('x'), trace = '';
        var key = { [Symbol.toPrimitive]: function(hint) { trace += hint; return a; } };
        var obj = { [key]: 2, x: 8, [b]: 3 };
        var n = { [Symbol.toPrimitive]: function(hint) { trace += hint; return 4; } };
        obj[key] + n === 6 && 2 * n === 8 && String(n) === '4'
          && trace === 'stringstringdefaultnumberstring' && obj[b] === 3 && obj.x === 8
          && a !== b && String(a) === 'Symbol(x)' && Object(a).valueOf() === a
          && typeof a === 'symbol' && Object(a) instanceof Symbol;
    """) == "1 4 0"
    assert evaluate_bytes(realm, b"try { new String(a); } catch (e) { e instanceof TypeError }") == "1 4 0"
    assert evaluate_bytes(realm, b"""
        function capture(x) { arguments[0] = 7; return () => arguments[0] + x; }
        function strict(x) { 'use strict'; x = 9; return arguments[0]; }
        function shadow(arguments) { return arguments; }
        capture(2)() === 14 && strict(4) === 4 && shadow(3) === 3;
    """) == "1 4 0"


def test_function_source_survives_its_input_buffer(fresh_context):
    realm = fresh_context
    source = "function kept /* é */ (x) { return () => x; }"
    assert evaluate_bytes(realm, source.encode()) == UNDEFINED
    assert evaluate_bytes(realm, f"String(kept) === '{source}' && kept(4).toString() === '() => x'".encode()) == "1 4 0"
    assert evaluate_bytes(realm, b"String(Number) === 'function Number() { [native code] }'") == "1 4 0"


def test_direct_indirect_and_nested_eval(fresh_context):
    realm = fresh_context
    assert evaluate_bytes(realm, b"""
        var x = 2, indirect = eval;
        function local(x) {
            eval('var fromEval = x + 1; let privateName = 9;');
            return fromEval + eval("eval('x')") + indirect('x');
        }
        local(5) === 13 && typeof privateName === 'undefined' && typeof fromEval === 'undefined'
          && eval(5) === 5 && eval('') === undefined;
    """) == "1 4 0"
    assert evaluate_bytes(realm, b"""
        'use strict';
        function local() { eval('var privateVar = 1;'); return typeof privateVar; }
        var seen = 0;
        try { eval('seen = 5; let ='); } catch (e) { if (e instanceof SyntaxError) seen += 1; }
        seen === 1 && local() === 'undefined' && eval("40\\u2028+\\u00a02") === 42;
    """) == "1 4 0"


def test_utc_date_conversion_and_time_clip(fresh_context):
    for instant, spelling in [
        ("0", "Thu Jan 01 1970 00:00:00"), ("-1", "Wed Dec 31 1969 23:59:59"),
        ("951782400000", "Tue Feb 29 2000 00:00:00"),
        ("-8640000000000000", "Tue Apr 20 -271821 00:00:00"),
        ("8640000000000000", "Sat Sep 13 275760 00:00:00"),
    ]:
        text = spelling + " GMT+0000 (Coordinated Universal Time)"
        source = f"var d = new Date({instant}); String(d) === '{text}' && +new Date(d) === {instant}"
        assert evaluate_bytes(fresh_context, source.encode()) == "1 4 0", instant
    assert evaluate_bytes(fresh_context, b"new Date(Infinity).toString() === 'Invalid Date' && isNaN(new Date(NaN))") == "1 4 0"
    assert evaluate_bytes(fresh_context, b"var d = new Date(2.5); d + 1 === d.toString() + '1' && d * 3 === 6") == "1 4 0"


def test_property_descriptors_inherited_accessors_and_exceptions(fresh_context):
    realm = fresh_context
    assert evaluate_bytes(realm, b"""
        var k = Symbol('key'), parent = {}, seen = '', receiver;
        function Child() {} Child.prototype = parent;
        var c = new Child(); c.saved = 4;
        Object.defineProperty(parent, k, {
            get: function() { seen += 'g'; receiver = this; return this.saved; },
            set: function(n) { seen += 's'; this.saved = n; }
        });
        var before = c[k]++, after = ++c[k];
        before === 4 && after === 6 && c.saved === 6 && seen === 'gsgs' && receiver === c;
    """) == "1 4 0"
    assert evaluate_bytes(realm, b"""
        var descriptor = {};
        Object.defineProperty(descriptor, 'value', { get: function() { return 11; } });
        Object.defineProperty(c, 'fixed', descriptor) === c && c.fixed === 11;
    """) == "1 4 0"
    assert evaluate_bytes(realm, b"try { Object.defineProperty(c, 'fixed', {value: 12}); } catch(e) { e instanceof TypeError }") == "1 4 0"
    assert evaluate_bytes(realm, b"try { Object.defineProperty(c, 'bad', {get: 1}); } catch(e) { e instanceof TypeError }") == "1 4 0"
    assert evaluate_bytes(realm, b"try { Object.defineProperty(Number, 'MAX_VALUE', {value: 1}); } catch(e) { e instanceof TypeError }") == "1 4 0"


def test_library_built_ins_and_intrinsics_are_out_of_user_reach(fresh_context):
    # Library functions compile on their first call in a context; @Name(...)
    # is a syntax error outside library source.
    assert evaluate_bytes(fresh_context, b"@ToObject(1)") == SYNTAX
    script = b"""
      var log = [];
      var o = Object.defineProperties({}, {a: {value: 1, enumerable: true}, b: {get: function () { return 2; }}});
      log[log.length] = Object.keys(o).length + ':' + o.b;
      var d = Object.getOwnPropertyDescriptor(o, 'a');
      log[log.length] = '' + d.value + d.writable + d.enumerable + d.configurable;
      log[log.length] = Object.prototype.toString.call([]) + Object.prototype.toString.call(null);
      var f = function (a, b) { return this.v + a + b; };
      log[log.length] = f.call({v: 1}, 2, 3) + '/' + f.apply({v: 10}, [1, 2]) + '/' + f.bind({v: 100}, 1)(2);
      log[log.length] = f.bind(null, 1).name + '/' + f.bind(null, 1).length;
      log[log.length] = Function('a', 'b', 'return a * b')(6, 7);
      var frozen = Object.freeze({x: 1});
      log[log.length] = Object.isFrozen(frozen) + '/' + Object.isExtensible(frozen);
      var a = [1, 2, 3, 4];
      Object.defineProperty(a, 2, {value: 3, configurable: false});
      a.length = 1;
      log[log.length] = a.length + '/' + a[2];
      log[log.length] = Object.getOwnPropertyNames(Object.keys).length + Object.keys.name;
      delete Object.keys.name;
      log[log.length] = Object.getOwnPropertyNames(Object.keys)[0] + '/' + typeof Object.keys.name;
      var e = 0; try { (function () { 'use strict'; Object.preventExtensions(o).z = 1; })(); } catch (x) { e = x instanceof TypeError; }
      log[log.length] = e;
      log[0] + ',' + log[1] + ',' + log[2] + ',' + log[3] + ',' + log[4] + ',' + log[5] + ',' + log[6] + ',' +
        log[7] + ',' + log[8] + ',' + log[9] + ',' + log[10];
    """
    text = evaluate_text(fresh_context, script, 30_000_000)
    assert text == ("1:2,1falsetruefalse,[object Array][object Null],6/13/103,bound f/1,42,"
                    "true/false,3/3,2keys,length/string,true")


def xmem_here(guest):
    return int(run(guest, ["XMEM-HERE @ U. CR"])[0])


# Each stress script's step ceiling is about 1.3 times the steps
# measure_javascript.py --stress counted for it. The machine has 16 MiB of
# extended memory, and XMEM-HERE shows how much fresh memory a script took.
def test_a_million_additions_take_no_fresh_memory(fresh_context):
    # A number fills one cell and a variable reference two operand cells, so
    # the loop's only garbage is each iteration's block environment.
    before = xmem_here(fresh_context)
    source = b"var sum = 0; for (var i = 0; i < 1000000; i++) { sum = sum + i; } sum"
    assert evaluate_bytes(fresh_context, source, STRESS_STEPS["additions"]) == number(499999500000)
    assert xmem_here(fresh_context) - before < 1 << 20


def test_a_long_string_build_reclaims_its_intermediate_strings(fresh_context):
    # The 4,000 strings it builds total about 32 MB, twice the machine's memory.
    before = xmem_here(fresh_context)
    source = b"var s = ''; for (var i = 0; i < 4000; i++) { s += 'ab'; } s.length === 8000 && s[7999] === 'b'"
    assert evaluate_bytes(fresh_context, source, STRESS_STEPS["string"]) == "1 4 0"
    assert xmem_here(fresh_context) - before < 4 << 20


def test_property_churn_and_a_large_object(fresh_context):
    # One object gains 2,000 properties, read back through its hash index,
    # and 20,000 short-lived objects each gain three.
    before = xmem_here(fresh_context)
    source = b"""
        var o = {};
        for (var i = 0; i < 2000; i++) { o['k' + i] = i; }
        var total = 0;
        for (var j = 0; j < 2000; j++) { total = total + o['k' + j]; }
        for (var c = 0; c < 20000; c++) { var p = {a: c, b: 1}; p.d = p.a + p.b; total = total + p.d; }
        total;
    """
    assert evaluate_bytes(fresh_context, source, STRESS_STEPS["properties"]) == number(202009000)
    assert xmem_here(fresh_context) - before < 2 << 20


def test_a_closure_heavy_loop_collects_its_environments(fresh_context):
    before = xmem_here(fresh_context)
    source = b"""
        var total = 0;
        for (var i = 0; i < 20000; i++) {
            var add = function (x) { return function (y) { return x + y; }; };
            total = total + add(i)(1);
        }
        total;
    """
    assert evaluate_bytes(fresh_context, source, STRESS_STEPS["closures"]) == number(200010000)
    assert xmem_here(fresh_context) - before < 1 << 20


def test_deep_recursion_ends_in_a_range_error(fresh_context):
    # Each call takes a frame and an activation until the 2 MiB budget is
    # spent, long before the machine's free memory runs out. The handler, or
    # JS-EVAL when none catches it, collects the abandoned activations before
    # it builds the RangeError, the stack arrays shrink back when the
    # evaluation ends, and the context stays usable.
    realm = fresh_context
    run(realm, ["JA @ JS-CLOSE 2097152 JA JOPEN-WITH"])
    open_test262_realm(realm)
    assert evaluate_bytes(realm, b"function down(n) { return down(n + 1) + 1; } var caught = false;") == UNDEFINED
    # S" keeps the source in a BIOS buffer, so between these evaluations only
    # the context takes memory from KDOS.
    recursion = [script("try { down(0); } catch (e) { caught = e instanceof RangeError; } caught;")]
    collected = ["JA @ _JS-COLLECT JA @ _JS-HELD @ U. JS-AVAILABLE U. CR"]
    before = xmem_here(realm)
    assert run(realm, recursion, STRESS_STEPS["recursion"]) == ["1 4 0"]
    # The context never holds more than its budget, and the frame blocks that
    # doubling leaves behind go to the pages of later activations, so the
    # first exhaustion takes about the budget in fresh memory; the check
    # allows twice that.
    here = xmem_here(realm)
    assert here - before < 4 << 20
    # The evaluation returns the 512 KiB frame block the recursion grew, so
    # once a collection has taken the garbage the context holds less than
    # that block. KDOS joins the returned block with the free blocks beside
    # it or gives it back to its tail, so each later exhaustion grows the
    # stack into the same memory: it leaves XMEM-HERE where the first left
    # it, and after a collection the context holds, and the machine has
    # free, what they did after the first.
    held_available = run(realm, collected)
    assert int(held_available[0].split()[0]) < 512 << 10
    for _ in range(2):
        assert run(realm, recursion, STRESS_STEPS["recursion"]) == ["1 4 0"]
        assert xmem_here(realm) == here
        assert run(realm, collected) == held_available
    assert evaluate_bytes(realm, b"down(0)", STRESS_STEPS["recursion"]) == "0 0 8"
    assert run(realm, ["JA @ JS-ERROR-PHASE . CR"]) == ["2"]
    address, units = map(int, run(realm, ["JA @ JERROR-NAME SWAP U. U. CR"])[0].split())
    assert realm.runtime.memory.read_bytes(address, 2 * units).decode("utf-16-le") == "RangeError"
    assert evaluate_bytes(realm, b"caught && 1 + 1") == number(2)


def test_a_budget_too_small_for_a_context_holds_nothing(guest):
    # One budget cannot cover the context record, another not its first
    # heap page; each open fails with JS-E-MEMORY and returns what it took.
    rows = run(guest, [
        "JS-AVAILABLE 64 JS-OPEN . . JS-AVAILABLE = . CR",
        "JS-AVAILABLE 8192 JS-OPEN . . JS-AVAILABLE = . CR",
    ])
    assert rows == ["4 0 -1", "4 0 -1"]


def test_an_allocation_over_the_budget_ends_only_its_evaluation(guest):
    # A string that doubles each time outgrows a 1 MiB budget: JS-EVAL
    # returns JS-E-MEMORY, the next evaluation runs normally, and closing
    # the context returns every byte it held.
    rows = run(guest, [
        "JS-AVAILABLE 1048576 JA JOPEN-WITH",
        script("var s = 'ab'; var rounds = 0; while (true) { s = s + s; rounds++; }"),
        script("rounds > 10 && s.length > 1000 ? 1 + 1 : 0"),
        "JA @ JS-CLOSE JS-AVAILABLE = . CR",
    ], 50_000_000)
    assert rows == ["0 0 4", number(2), "-1"]


def test_garbage_many_times_the_budget_collects_within_it(guest):
    # About 10 MB of short-lived objects and arrays pass through a 1 MiB
    # budget: the context collects once its allocations since the last
    # collection pass the threshold, and where the budget refuses a block, so
    # only live data counts against the budget.
    rows = run(guest, [
        "1048576 JA JOPEN-WITH",
        script("var t = 0; for (var i = 0; i < 20000; i++) { var p = {a: i, b: [i, i]}; t = t + p.b[1]; } t"),
        "JA @ _JS-HELD @ 1048576 > . CR JA @ JS-CLOSE",
    ], 2_000_000_000)
    assert rows == [number(199990000), "0"]


def test_a_block_the_budget_refuses_is_had_after_one_collection(guest):
    # A 128 KiB budget lies below the 256 KiB allocation threshold, so each
    # collection here runs where the budget refused a block: while strings,
    # objects, arrays and key lists are being built, with values the
    # interpreter holds only on the Forth stacks, and in eval's compilations,
    # which start again. The results show that nothing live was lost.
    rows = run(guest, [
        "131072 JA JOPEN-WITH",
        script("var t = 0; var s = ''; for (var i = 0; i < 600; i++) { var p = {a: i, b: [i, 'x' + i], c: {d: i}};"
               " s = (s + p.b[1]).slice(-40); t = t + p.c.d; } t === 179700 && s.length === 40 ? 1 : 0"),
        script("var keys = 0; for (var j = 0; j < 300; j++) { var o = {x: 1, y: 2, z: [j]}; keys = keys + Object.keys(o).length; } keys"),
        script("var u = 0; for (var k = 0; k < 200; k++) { u = u + eval('k + 1'); } u"),
        "JA @ _JS-HELD @ 131072 > . CR JA @ JS-CLOSE",
    ], 41_000_000)
    assert rows == [number(1), number(900), number(20100), "0"]


def test_host_receives_ordered_arguments_and_preserves_its_active_context(fresh_context):
    run(fresh_context, [
        ': JSECOND >R 2 <> ABORT" host argument count" CELL+ @',
        '  S" 1" R> JS-EVAL JS-E-ACTIVE <> ABORT" nested evaluation" 2DROP ;',
        """' JSECOND S" second" JA @ JS-BIND-HOST THROW""",
    ])
    assert evaluate_bytes(fresh_context, b"second(3, 7) + 1") == number(8)
    assert evaluate_bytes(fresh_context, b"1 + 2") == number(3)
