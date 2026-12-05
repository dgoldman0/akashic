"""Execute JavaScript source inside a headless Akashic guest."""

from pathlib import Path
import os
import re
import struct

import pytest

from forth_snapshot import ForthSnapshot, program_output
from native_forth import NativeForth


FIXTURES = Path(__file__).parent / "fixtures/test262"
CASE_LISTS = Path(__file__).parents[1] / "docs/javascript"


PRELUDE = (
    "VARIABLE JA VARIABLE JB",
    ': JOPEN JS-OPEN ABORT" context allocation failed" SWAP ! ;',
    ": REPORT ROT U. SWAP . . CR ;",
)
TEST262_HOST = (
    ': JPRINT >R IF @ ELSE DROP 0 THEN R> JS>STRING JS-STRING-DATA ." js-print "',
    "  0 ?DO DUP I 2* + W@ U. LOOP DROP CR 0 ;",
    ': JERROR-NAME DUP >R JS-EXCEPTION JS-OBJECT <> ABORT" expected an Error object"',
    '  S" constructor" R@ _JS-NAMED@ S" name" R> _JS-NAMED@ JS-STRING-DATA ;',
)
COUNTER_FACTORY = "const counter = n => () => ++n; const next = counter(0);"


@pytest.fixture(scope="module")
def guest():
    return NativeForth(
        ("javascript/engine.f",),
        external_size=16 << 20,
        prelude=PRELUDE + TEST262_HOST,
    ).shared()


def run(guest, lines):
    output = guest.run([*lines, '." depth " DEPTH . CR'], 5_000_000).decode()
    rows = [line.strip() for line in output.splitlines() if line.strip()]
    assert rows and rows[-1] == "depth 0", output
    return rows[:-1]


def script(source, context="JA"):
    return f'S" {source}" {context} @ JS-EVAL REPORT'


def evaluate_bytes(guest, source):
    address = int(run(guest, [f"{len(source)} ALLOCATE THROW U. CR"])[0])
    try:
        guest.runtime.memory.write_bytes(address, source)
        *messages, result = run(guest, [f"{address} {len(source)} JA @ JS-EVAL REPORT"])
        for message in messages:
            label, *units = message.split()
            assert label == "js-print", message
            print(b"".join(int(unit).to_bytes(2, "little") for unit in units)
                  .decode("utf-16-le", errors="surrogatepass"))
        return result
    finally:
        run(guest, [f"{address} FREE"])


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


def test_counter_contract_on_the_instruction_emulator():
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
        'S" missing" JB @ JS-EVAL ." status=" . 2DROP CR JB @ JS-CLOSE',
    ]
    transcript = program_output(snapshot.run(lines, max_steps=5_000_000), lines)
    assert re.findall(r"answer=(\d+)", transcript) == ["1", "2", "1", "2"], transcript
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
        script("id + 1"),
        'S" id(7)" JA @ JS-EVAL THROW DROP F64>S . CR',
        "JA @ JS-CLOSE",
    ])
    assert rows == [UNDEFINED, UNDEFINED, "-1", "0 0 5", "7"]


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
        number(2**53), "3", number(0.1 + 0.2), number(-0.0), SYNTAX,
        SYNTAX, number(float("inf")), number(float("inf")), number(float("nan")), UNDEFINED,
    ]


def test_caller_can_overwrite_source_and_temporary_code_is_reclaimed(guest):
    # Feed a writable guest buffer, then destroy its contents before calling.
    rows = run(guest, [
        "JA JOPEN",
        "CREATE JS-SOURCE 96 ALLOT",
        'S" const keep = x => () => ++x; const c = keep(3);" TUCK JS-SOURCE SWAP CMOVE',
        "JS-SOURCE SWAP JA @ JS-EVAL REPORT JS-SOURCE 96 0 FILL", script("c()"),
        ': REPEAT-JS 100 0 DO S" c()" JA @ JS-EVAL THROW 2DROP LOOP ;',
        "REPEAT-JS XMEM-HERE @ REPEAT-JS XMEM-HERE @ = . CR",
        script("c()"), "JA @ JS-CLOSE",
    ])
    assert rows == [UNDEFINED, number(4), "-1", number(205)]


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
        ": JS-AVAILABLE XMEM-LIMIT @ XMEM-HERE @ - XMEM-FL @",
        "  BEGIN DUP WHILE DUP @ ROT + SWAP CELL+ @ REPEAT DROP ;",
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



def selected_cases():
    group = os.environ.get("AKASHIC_TEST262_GROUP", "starter")
    if group not in {"starter", "operators"}:
        raise ValueError(f"Unknown Test262 group {group!r}. Choose starter or operators.")
    selection = CASE_LISTS / f"test262-{group}.txt"
    for path in selection.read_text().splitlines():
        source = (FIXTURES / path).read_bytes()
        metadata = source.split(b"/*---", 1)[1].split(b"---*/", 1)[0]
        flags = re.search(rb"^flags: (.*)$", metadata, re.MULTILINE)
        assert b"includes:" not in metadata, f"additional harness files required by {path}"
        modes = ("ordinary", "strict")
        if flags:
            modes = {b"[raw]": ("raw",), b"[noStrict]": ("ordinary",),
                     b"[onlyStrict]": ("strict",)}[flags[1].strip()]
        negative = re.search(rb"^negative:\s+phase: (\w+)\s+type: (\w+)", metadata, re.MULTILINE)
        assert bool(negative) == (b"negative:" in metadata)
        expected = (0, 0) if not negative else (
            {b"SyntaxError": 1, b"ReferenceError": 2}[negative[2]],
            {b"parse": 1, b"runtime": 2}[negative[1]],
        )
        for mode in modes:
            yield pytest.param(path, mode, expected, id=f"{path}-{mode}")


@pytest.fixture
def fresh_context(guest):
    run(guest, ["JA JOPEN"])
    try:
        run(guest, ["""' JPRINT S" print" JA @ JS-BIND-HOST THROW"""])
        assert evaluate_bytes(guest, b"$262 = { global: this };").split()[-1] == "0"
        yield guest
    finally:
        run(guest, ["JA @ JS-CLOSE"])


def load_harness(guest):
    for name in ("assert", "sta"):
        result = evaluate_bytes(guest, (FIXTURES / f"harness/{name}.js").read_bytes())
        assert result.split()[-1] == "0", f"Test262 harness/{name}.js failed to initialize: {result}"


@pytest.fixture
def realm(fresh_context, mode):
    if mode != "raw":
        load_harness(fresh_context)
    return fresh_context


@pytest.mark.parametrize("path,mode,expected", selected_cases())
def test_test262_script(realm, path, mode, expected):
    source = (FIXTURES / path).read_bytes()
    if mode == "strict":
        source = b'"use strict";\n' + source
    result = evaluate_bytes(realm, source)
    phase = run(realm, ["JA @ JS-ERROR-PHASE . CR"])[0]
    assert (int(result.split()[-1]), int(phase)) == expected
    if expected[0]:
        span = run(realm, ["JA @ JERROR-NAME SWAP U. U. CR"])[0]
        address, units = map(int, span.split())
        name = realm.runtime.memory.read_bytes(address, 2 * units).decode("utf-16-le")
        assert name == {1: "SyntaxError", 2: "ReferenceError"}[expected[0]]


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


def test_host_receives_ordered_arguments_and_preserves_its_active_context(fresh_context):
    run(fresh_context, [
        ': JSECOND >R 2 <> ABORT" host argument count" CELL+ @',
        '  S" 1" R> JS-EVAL JS-E-ACTIVE <> ABORT" nested evaluation" 2DROP ;',
        """' JSECOND S" second" JA @ JS-BIND-HOST THROW""",
    ])
    assert evaluate_bytes(fresh_context, b"second(3, 7) + 1") == number(8)
    assert evaluate_bytes(fresh_context, b"1 + 2") == number(3)
