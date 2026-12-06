# First Test262 milestone for Akashic

This milestone covers 11 upstream Test262 files for Akashic's headless JavaScript engine. The first file exercises the lexer's handling of a leading `#!` line in raw mode. The last program uses a loop, a branch, assignment and string conversion together. The paths in the case list are relative to Test262 revision `b0f0d0972a66d8d35665c16edba725889faef15b`. [Case list](test262-starter.txt) · [Upstream test tree](https://github.com/tc39/test262/tree/b0f0d0972a66d8d35665c16edba725889faef15b/test)

Run `20261204-181023.203-090c` passed Akashic's existing 11 regression tests on the tree committed as `f9b1a514`, using MegaPad `95d0c6a3`. They cover the embedding contract, including context isolation and memory recovery. One of them already exercises the missing `const` initializer from the proposed selection in ordinary Script mode. The milestone result and its required modes are recorded below. [Akashic regression tests](../../local_testing/test_javascript_engine.py)

## Runner requirements

1. Give each execution a fresh guest realm with the Test262 host bindings. Begin with the first file, which starts with a nonempty `#!` comment. Its `raw` flag calls for a single execution of its exact bytes, with no harness scripts or added directive. As a separate engine check, follow a leading `#!` line with `1 + 2` and require the result `3`. This proves evaluation resumes on the next line.
2. For the other ten files, load the pinned `harness/assert.js` and `harness/sta.js` into each realm as ordinary guest JavaScript. Bring up ordinary functions, `var` declarations, strings, property access, branches, loops and exceptions in Akashic's compiler and interpreter. Exercise those features through `JS-EVAL` as each becomes available. Check that `assert.sameValue(1, 1)` succeeds and that `assert.sameValue(1, 2)` throws `Test262Error`. Report a harness initialization failure separately from the outcome of the test file.
3. Run each of those ten files in ordinary Script mode and again with Test262's prescribed strict-mode directive. Preserve the fixture bytes and line endings when preparing the variants. Check the mode switch with an assignment to an undeclared name in a fresh realm. Ordinary mode creates a global property and strict mode raises `ReferenceError`. [Test262 execution rules](https://github.com/tc39/test262/blob/b0f0d0972a66d8d35665c16edba725889faef15b/INTERPRETING.md#test-execution)

## Language behavior under test

| Entries in the case list | What the source must do |
| --- | --- |
| 2–4. Declarations and calls | Reject `const x;` with a parse-time `SyntaxError`. Parse `let x = x + 1;` successfully, then raise `ReferenceError` when the initializer reads `x`. An expression-bodied arrow called with `1` returns `2`. |
| 5–6. Assignment and arithmetic | Accept a parenthesized identifier as an assignment target. Evaluate the operands of multiplication left to right. Starting from zero, assigning one on the left yields a product of one, while assigning it on the right yields zero. |
| 7–8. Strings and closures | The string escapes `\u0000` and `\0` produce the same single UTF-16 code unit. After the outer function returns, its inner function still reads the captured value `'inside'` while the global binding reads `'outside'`. |
| 9–11. Objects, arrays and a loop | When an object literal defines a property twice, reading it yields the second value, `20`. The array literal `[,]` has length one. A `for` loop appends successive numbers to a string, breaks at six and leaves `"012345"`. |

## Acceptance

Each file passes when the guest produces the specified completion in every required mode. For a negative file, the runner reads the guest exception's constructor name and checks the phase reported by the evaluator. A separate legal declaration exercises the successful path beside the missing-initializer case. The runner also checks that an assertion with unequal numbers throws a guest `Test262Error`, that strict mode rejects an undeclared write and that ordinary mode exposes that write on the global object.

## Recorded results

Run `20261204-190549.715-95c5` exercised the 11 files at the pinned revision on MegaPad `95d0c6a3`. The table gives each path below `test/language/` and its guest completion. “Normal” means the program finished with no uncaught exception. A parse or runtime error is the expected passing outcome for the two negative cases.

| Upstream file | Ordinary Script | Strict Script | Raw Script |
| --- | --- | --- | --- |
| `comments/hashbang/not-empty.js` | | | Normal |
| `statements/const/syntax/block-scope-syntax-const-declarations-without-initialiser.js` | Parse SyntaxError | Parse SyntaxError | |
| `statements/let/global-use-before-initialization-in-declaration-statement.js` | Runtime ReferenceError | Runtime ReferenceError | |
| `expressions/arrow-function/expression-body-implicit-return.js` | Normal | Normal | |
| `expressions/assignment/target-cover-id.js` | Normal | Normal | |
| `expressions/multiplication/S11.5.1_A2.4_T1.js` | Normal | Normal | |
| `literals/string/S7.8.4_A5.1_T2.js` | Normal | Normal | |
| `expressions/call/scope-lex-close.js` | Normal | Normal | |
| `expressions/object/11.1.5-2gs.js` | Normal | Normal | |
| `expressions/array/11.1.4-0.js` | Normal | Normal | |
| `statements/for/S12.6.3_A12.1_T1.js` | Normal | Normal | |

All 21 executions used the guest Forth compiler and bytecode interpreter through `JS-EVAL`. The test host installed `print` and `$262.global` in fresh contexts. The selected files use synchronous global scripts. Facilities for modules, asynchronous agents and cross-realm tests remain outside this milestone. The simulator uses the original upstream fixture and harness bytes from the [fixture directory](../../local_testing/fixtures/test262/). Only the strict variant prepends the required directive.

The same run passed the original 11 Akashic regressions, including the counter on the instruction emulator, and four additional host and language regression checks. From the fantasy-engine checkout, run the affected guest unit in the branch workspace with

```sh
AKASHIC_TEST262_GROUP=starter python3 -m fantasy_engine.testing run --workspace /dev/shm/akashic-javascript test_javascript_engine
```

Without the variable the unit runs every accepted group: this selection, the [operator milestone](test262-operators.md) and the [language directories](test262-language.md). Each execution still begins from a fresh machine and realm; the unit builds that state once and runs each execution in a forked copy of it, as the language milestone describes.
