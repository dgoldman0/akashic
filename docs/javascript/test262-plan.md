# First Test262 milestone for Akashic

This proposal selects 11 upstream Test262 files for Akashic's headless JavaScript engine. The first file can run without the upstream assertion library once the lexer recognizes a leading `#!` line. The last program uses a loop, a branch, assignment and string conversion together. The paths in the case list are relative to Test262 revision `b0f0d0972a66d8d35665c16edba725889faef15b`. [Case list](test262-starter.txt) · [Upstream test tree](https://github.com/tc39/test262/tree/b0f0d0972a66d8d35665c16edba725889faef15b/test)

Run `20261204-181023.203-090c` passed Akashic's existing 11 regression tests on the tree committed as `f9b1a514`, using MegaPad `95d0c6a3`. They cover the embedding contract, including context isolation and memory recovery. One of them already exercises the missing `const` initializer from the proposed selection in ordinary Script mode. Qualification of all 21 upstream executions described below is pending. [Akashic regression tests](../../local_testing/test_javascript_engine.py)

## Bring up the runner

1. Give each execution a fresh guest realm with the Test262 host bindings. Begin with the first file, which starts with a nonempty `#!` comment. Its `raw` flag calls for a single execution of its exact bytes, with no harness scripts or added directive. As a separate engine check, follow a leading `#!` line with `1 + 2` and require the result `3`. This proves evaluation resumes on the next line.
2. For the other ten files, load the pinned `harness/assert.js` and `harness/sta.js` into each realm as ordinary guest JavaScript. Bring up ordinary functions, `var` declarations, strings, property access, branches, loops and exceptions in Akashic's compiler and interpreter. Exercise those features through `JS-EVAL` as each becomes available. Check that `assert.sameValue(1, 1)` succeeds and that `assert.sameValue(1, 2)` throws `Test262Error`. Report a harness initialization failure separately from the outcome of the test file.
3. Run each of those ten files in ordinary Script mode and again with Test262's prescribed strict-mode directive. Preserve the fixture bytes and line endings when preparing the variants. Check the mode switch with an assignment to an undeclared name in a fresh realm. Ordinary mode creates a global property and strict mode raises `ReferenceError`. [Test262 execution rules](https://github.com/tc39/test262/blob/b0f0d0972a66d8d35665c16edba725889faef15b/INTERPRETING.md#test-execution)

## Language behavior to implement and verify

| Entries in the case list | What the source must do |
| --- | --- |
| 2–4. Declarations and calls | Reject `const x;` with a parse-time `SyntaxError`. Parse `let x = x + 1;` successfully, then raise `ReferenceError` when the initializer reads `x`. An expression-bodied arrow called with `1` returns `2`. |
| 5–6. Assignment and arithmetic | Accept a parenthesized identifier as an assignment target. Evaluate the operands of multiplication left to right. Starting from zero, assigning one on the left yields a product of one, while assigning it on the right yields zero. |
| 7–8. Strings and closures | The string escapes `\u0000` and `\0` produce the same single UTF-16 code unit. After the outer function returns, its inner function still reads the captured value `'inside'` while the global binding reads `'outside'`. |
| 9–11. Objects, arrays and a loop | When an object literal defines a property twice, reading it yields the second value, `20`. The array literal `[,]` has length one. A `for` loop appends successive numbers to a string, breaks at six and leaves `"012345"`. |

## Acceptance

Record the path, mode and guest result for each execution. Count a negative case only when the guest reports the specified exception at the specified phase. Compare the missing-initializer case with a legal declaration so that a parser rejecting every declaration cannot earn a pass. A file is complete when every required mode passes. The milestone closes at **11 files and 21 passing executions** on the native MegaPad simulator, alongside the existing project tests, including the two-context counter on the instruction emulator. Subsequent selections can widen coverage of each feature and take up modules and asynchronous execution as separate milestones.
