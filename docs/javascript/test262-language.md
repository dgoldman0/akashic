# Test262 language directories in Akashic

This milestone runs 47 whole upstream directories of operator and statement tests at Test262 revision `b0f0d0972a66d8d35665c16edba725889faef15b`. They cover the operators and statements ordinary scripts use: arithmetic remainder and exponentiation, bitwise operators and shifts, prefix and postfix updates, compound and logical assignment, comma, `delete`, `in`, `void`, the conditional operator, optional chaining and nullish coalescing, the `continue`, labelled, `do`-`while`, `for`, `switch` and `try` statements, template literals and tagged templates, function expressions, declarations and arrow functions, object literals with computed property names, the `for`-`of` statement, the `arguments` object, array literals, calls and `new`, rest parameters, assignment, `var`, `let` and `const` declarations, `for`-`in` and destructuring. The case list names the directories, and the fixtures are the upstream files byte for byte. [Case list](test262-language.txt) · [Exclusions](test262-exclusions.txt)

## Accepted guest result

Run `20261206-020545.952-a3fc` passed every required execution of the 1,298 files the engine runs, 2,410 executions in all, together with the other milestones and the local and stress checks, on MegaPad `95d0c6a3`. The unit took 747.4 seconds and peaked at 228 MiB.

| Directory below `test/language/` | Files run | Files excluded | Executions |
| --- | ---: | ---: | ---: |
| `expressions/bitwise-and` | 26 | 4 | 51 |
| `expressions/bitwise-not` | 16 | 0 | 32 |
| `expressions/bitwise-or` | 26 | 4 | 51 |
| `expressions/bitwise-xor` | 26 | 4 | 51 |
| `expressions/coalesce` | 22 | 2 | 44 |
| `expressions/comma` | 5 | 1 | 10 |
| `expressions/compound-assignment` | 363 | 92 | 648 |
| `expressions/conditional` | 20 | 2 | 40 |
| `expressions/delete` | 59 | 10 | 86 |
| `expressions/exponentiation` | 43 | 1 | 86 |
| `expressions/in` | 15 | 21 | 28 |
| `expressions/left-shift` | 41 | 4 | 81 |
| `expressions/logical-assignment` | 57 | 24 | 90 |
| `expressions/modulus` | 36 | 4 | 71 |
| `expressions/optional-chaining` | 27 | 11 | 54 |
| `expressions/postfix-decrement` | 32 | 5 | 59 |
| `expressions/postfix-increment` | 33 | 5 | 60 |
| `expressions/prefix-decrement` | 29 | 5 | 52 |
| `expressions/prefix-increment` | 28 | 5 | 51 |
| `expressions/right-shift` | 33 | 4 | 65 |
| `expressions/unsigned-right-shift` | 44 | 1 | 87 |
| `expressions/void` | 9 | 0 | 18 |
| `expressions/template-literal` | 57 | 0 | 114 |
| `expressions/tagged-template` | 24 | 3 | 44 |
| `expressions/function` | 221 | 43 | 403 |
| `expressions/arrow-function` | 294 | 49 | 552 |
| `expressions/object` | 478 | 692 | 924 |
| `statements/continue` | 22 | 2 | 44 |
| `statements/do-while` | 32 | 4 | 63 |
| `statements/for` | 320 | 65 | 635 |
| `statements/labeled` | 11 | 13 | 18 |
| `statements/switch` | 61 | 50 | 120 |
| `statements/try` | 178 | 23 | 346 |
| `statements/function` | 380 | 71 | 668 |
| `computed-property-names` | 13 | 35 | 26 |
| `statements/for-of` | 559 | 192 | 1,079 |
| `arguments-object` | 96 | 167 | 135 |
| `expressions/array` | 50 | 2 | 100 |
| `expressions/call` | 81 | 11 | 158 |
| `expressions/new` | 56 | 3 | 112 |
| `rest-parameters` | 10 | 1 | 20 |
| `expressions/assignment` | 420 | 65 | 740 |
| `statements/variable` | 153 | 25 | 260 |
| `statements/let` | 122 | 23 | 242 |
| `statements/const` | 116 | 20 | 231 |
| `statements/for-in` | 102 | 17 | 178 |
| `destructuring` | 15 | 4 | 30 |

The other 1,789 files need something the engine does not have yet. Each one is excluded by a rule that names it: a Test262 feature tag the file declares, such as `generators` (749 files) or the class features (215), a flag such as `async`, or the file itself with its reason. Generators account for 756 files in all, async iteration for 318, classes for 315 and the `with` statement for 91, 42 use `yield` or `await` as identifiers in sloppy code, ten `arguments`-object files test `arguments.callee`, which the engine does not provide, and 26 test BigInt remainder, shifts or bitwise operators. Of the 38 that waited for the `Math`, `Object`, `Function`, `Array` and `String` built-ins, 36 now run; one waits for `JSON` and one for `parseInt`. A rule that names a file or path must still select a listed file, so a rule left behind after its feature lands fails the unit.

Twelve shift files that iterate over many operand pairs need between 32 and 36 million guest steps each. They run with budgets of their own, 47 million steps, beside the 5 million that every other execution keeps.

## How the runner executes a file

Each execution starts from a fresh machine with a fresh realm, the Test262 host bindings and, outside raw mode, the pinned harness, as the [first milestone](test262-plan.md) requires. Building that machine is the same work every time: loading KDOS and the engine takes 0.45 seconds and the harness 0.09 seconds of the 0.58 seconds an execution used to take. The unit therefore builds each image once and forks the test process for every execution. The child runs the file in a copy-on-write image of exactly that state and reports its result, guest steps and printed text through a pipe, and one child runs at a time. An execution now costs about 25 milliseconds, and its step count matches a run on a newly built machine. Harness files that a test lists under `includes` load in the child before the test.

## Reproducing the results

From the fantasy-engine checkout, run the language group alone with

```sh
AKASHIC_TEST262_GROUP=language python3 -m fantasy_engine.testing run --workspace /dev/shm/js-core test_javascript_engine
```

A path prefix such as `test/language/expressions/modulus/` in place of the group name selects the matching files of every group.
